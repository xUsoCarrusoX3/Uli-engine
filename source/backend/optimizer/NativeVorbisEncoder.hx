package backend.optimizer;

import haxe.io.Bytes;
import lime.media.vorbis.VorbisFile;
import sys.FileSystem;
#if sys
import sys.thread.Mutex;
#end

#if cpp
@:build(backend.optimizer.OptimizerBuildMacro.attachNativeXml())
@:headerCode('
#include <string>
#include <string.h>
extern "C" {
	void* ulisegas_vorbis_open(const char* outPath, int channels, int sampleRate, float quality, int serialSeed);
	int ulisegas_vorbis_write_pcm16(void* handle, const unsigned char* pcmBytes, int byteCount);
	int ulisegas_vorbis_close(void* handle);
}
')
#end
class NativeVorbisEncoder
{
	#if sys
	static var _vorbisMutex:Mutex = new Mutex();
	static var _serialCounter:Int = 1;
	#end

	public static function inspectOgg(path:String):Null<{channels:Int, rate:Int, durationSec:Float, kbps:Float}>
	{
		if (path == null || !FileSystem.exists(path)) return null;
		#if sys _vorbisMutex.acquire(); #end
		try
		{
			NativePngOptimizer.acquireLimeCffiLock();
			var vf:VorbisFile = null;
			var info = null;
			var dur = 0.0;
			try
			{
				vf = VorbisFile.fromFile(path);
				if (vf != null)
				{
					info = vf.info();
					dur = vf.timeTotal();
					vf.clear();
				}
				NativePngOptimizer.releaseLimeCffiLock();
			}
			catch (innerErr:Dynamic)
			{
				if (vf != null) try vf.clear() catch (_:Dynamic) {}
				NativePngOptimizer.releaseLimeCffiLock();
				throw innerErr;
			}
			#if sys _vorbisMutex.release(); #end
			if (vf == null) return null;
			if (info == null || info.rate <= 0 || dur <= 0.01) return null;
			var fileSize:Int = FileSystem.stat(path).size;
			var kbps = (fileSize * 8.0) / (dur * 1000.0);
			return {
				channels: info.channels,
				rate: info.rate,
				durationSec: dur,
				kbps: kbps
			};
		}
		catch (_:Dynamic)
		{
			#if sys _vorbisMutex.release(); #end
			return null;
		}
	}

	public static function optimizeOggFile(
		path:String,
		quality:Float = 0.55,
		skipIfBelowKbps:Float = 170.0
	):{ok:Bool, origBytes:Int, newBytes:Int, replaced:Bool, skipped:Bool, error:String}
	{
		if (!FileSystem.exists(path))
			return {ok: false, origBytes: 0, newBytes: 0, replaced: false, skipped: false, error: 'Missing file'};

		var origBytes:Int = FileSystem.stat(path).size;
		#if cpp
		var meta = inspectOgg(path);
		if (meta == null)
			return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, skipped: true, error: 'Not a valid Vorbis OGG'};

		if (meta.channels < 1 || meta.channels > 2)
			return {ok: true, origBytes: origBytes, newBytes: origBytes, replaced: false, skipped: true, error: null};

		if (meta.kbps <= skipIfBelowKbps)
			return {ok: true, origBytes: origBytes, newBytes: origBytes, replaced: false, skipped: true, error: null};

		var vf:VorbisFile = null;
		var encPtr:cpp.RawPointer<cpp.Void> = null;
		var tmpPath = path + '.opt';
		var serialSeed = 1;
		var writeErr = 0;
		var closeErr = 0;
		var mutexHeld = false;

		inline function releaseVorbisLock()
		{
			#if sys
			if (mutexHeld)
			{
				mutexHeld = false;
				_vorbisMutex.release();
			}
			#end
		}

		// is not locked under concurrent decode/encode (concurrent Inst+Voices threads drop
		#if sys
		_vorbisMutex.acquire();
		mutexHeld = true;
		#end
		try
		{
			NativePngOptimizer.acquireLimeCffiLock();
			try
			{
				vf = VorbisFile.fromFile(path);
				NativePngOptimizer.releaseLimeCffiLock();
			}
			catch (openVorbisErr:Dynamic)
			{
				NativePngOptimizer.releaseLimeCffiLock();
				throw openVorbisErr;
			}
			#if sys
			serialSeed = _serialCounter++;
			#end
			if (vf == null)
			{
				releaseVorbisLock();
				return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, skipped: true, error: 'Failed to reopen VorbisFile'};
			}

			untyped __cpp__('
				std::string _natPath({1}.c_str());
				hx::EnterGCFreeZone();
				{0} = ulisegas_vorbis_open(_natPath.c_str(), {2}, {3}, (float){4}, {5});
				hx::ExitGCFreeZone();
			', encPtr, tmpPath, meta.channels, meta.rate, quality, serialSeed);
			if (encPtr == null)
			{
				NativePngOptimizer.acquireLimeCffiLock();
				try vf.clear() catch (_:Dynamic) {}
				NativePngOptimizer.releaseLimeCffiLock();
				vf = null;
				releaseVorbisLock();
				return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, skipped: false, error: 'vorbis_open failed'};
			}

			var pcmBuf:Bytes = Bytes.alloc(65536);
			var pcmData = pcmBuf.getData();
			var reads = 0;
			while (reads < 20000)
			{
				reads++;
				NativePngOptimizer.acquireLimeCffiLock();
				var got = 0;
				try
				{
					got = vf.read(pcmBuf, 0, 65536, false, 2, true);
					NativePngOptimizer.releaseLimeCffiLock();
				}
				catch (readErr:Dynamic)
				{
					NativePngOptimizer.releaseLimeCffiLock();
					throw readErr;
				}
				if (got <= 0) break;
				if (got > 65536) got = 65536;
				untyped __cpp__('
					unsigned char _natPcm[65536];
					memcpy(_natPcm, {2}->GetBase(), (size_t){3});
					hx::EnterGCFreeZone();
					{0} = ulisegas_vorbis_write_pcm16({1}, _natPcm, {3});
					hx::ExitGCFreeZone();
				', writeErr, encPtr, pcmData, got);
				if (writeErr != 0) break;
			}
			cpp.vm.Gc.enterGCFreeZone();
			closeErr = untyped __cpp__('ulisegas_vorbis_close({0})', encPtr);
			cpp.vm.Gc.exitGCFreeZone();
			encPtr = null;
			NativePngOptimizer.acquireLimeCffiLock();
			try vf.clear() catch (_:Dynamic) {}
			NativePngOptimizer.releaseLimeCffiLock();
			vf = null;
			releaseVorbisLock();

			if (writeErr != 0 || closeErr != 0 || !FileSystem.exists(tmpPath))
			{
				try if (FileSystem.exists(tmpPath)) FileSystem.deleteFile(tmpPath) catch (_:Dynamic) {}
				return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, skipped: false, error: 'Encode error ($writeErr/$closeErr)'};
			}

			var newBytes:Int = FileSystem.stat(tmpPath).size;
			if (newBytes > 0 && newBytes < origBytes)
			{
				var verify = inspectOgg(tmpPath);
				// verify encoded duration matches original within 25ms (prevents any silent frame-drop drift)
				if (verify != null && verify.durationSec > 0.01 && Math.abs(verify.durationSec - meta.durationSec) <= 0.025)
				{
					FileSystem.deleteFile(path);
					FileSystem.rename(tmpPath, path);
					return {ok: true, origBytes: origBytes, newBytes: newBytes, replaced: true, skipped: false, error: null};
				}
			}

			try if (FileSystem.exists(tmpPath)) FileSystem.deleteFile(tmpPath) catch (_:Dynamic) {}
			return {ok: true, origBytes: origBytes, newBytes: origBytes, replaced: false, skipped: true, error: null};
		}
		catch (e:Dynamic)
		{
			if (encPtr != null)
			{
				cpp.vm.Gc.enterGCFreeZone();
				untyped __cpp__('ulisegas_vorbis_close({0})', encPtr);
				cpp.vm.Gc.exitGCFreeZone();
				encPtr = null;
			}
			if (vf != null)
			{
				NativePngOptimizer.acquireLimeCffiLock();
				try vf.clear() catch (_:Dynamic) {}
				NativePngOptimizer.releaseLimeCffiLock();
				vf = null;
			}
			releaseVorbisLock();
			try if (FileSystem.exists(tmpPath)) FileSystem.deleteFile(tmpPath) catch (_:Dynamic) {}
			return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, skipped: false, error: 'Exception: $e'};
		}
		#else
		return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, skipped: true, error: 'Native C++ target required'};
		#end
	}
}
