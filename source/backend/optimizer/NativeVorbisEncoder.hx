package backend.optimizer;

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
	int ulisegas_vorbis_inspect(const char* path, int* outChannels, int* outRate, double* outDurationSec);
	int ulisegas_vorbis_transcode_ogg(const char* inPath, const char* outPath, float quality, int serialSeed);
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
		#if cpp
		var ch:Int = 0;
		var rate:Int = 0;
		var dur:Float = 0.0;
		var rc:Int = -1;
		untyped __cpp__('
			std::string _natPath({1}.c_str());
			int _ch = 0, _rate = 0;
			double _dur = 0.0;
			hx::EnterGCFreeZone();
			{0} = ulisegas_vorbis_inspect(_natPath.c_str(), &_ch, &_rate, &_dur);
			hx::ExitGCFreeZone();
			{2} = _ch; {3} = _rate; {4} = _dur;
		', rc, path, ch, rate, dur);
		if (rc != 0 || rate <= 0 || dur <= 0.01) return null;
		var fileSize:Int = 0;
		try { fileSize = FileSystem.stat(path).size; } catch (_:Dynamic) { return null; }
		var kbps = (fileSize * 8.0) / (dur * 1000.0);
		return {
			channels: ch,
			rate: rate,
			durationSec: dur,
			kbps: kbps
		};
		#else
		return null;
		#end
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

		var tmpPath = path + '.opt';
		var serialSeed = 1;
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

		// Keep concurrent transcodes serialized to bound CPU/RAM spikes on low-end devices.
		// Decoding runs purely via stb_vorbis in C++ (no lime.ndll CFFI / Bytes::Set null-ptr race).
		#if sys
		_vorbisMutex.acquire();
		mutexHeld = true;
		serialSeed = _serialCounter++;
		#end
		try
		{
			var tcErr:Int = -1;
			untyped __cpp__('
				std::string _inPath({1}.c_str());
				std::string _outPath({2}.c_str());
				hx::EnterGCFreeZone();
				{0} = ulisegas_vorbis_transcode_ogg(_inPath.c_str(), _outPath.c_str(), (float){3}, {4});
				hx::ExitGCFreeZone();
			', tcErr, path, tmpPath, quality, serialSeed);
			releaseVorbisLock();

			if (tcErr != 0 || !FileSystem.exists(tmpPath))
			{
				try if (FileSystem.exists(tmpPath)) FileSystem.deleteFile(tmpPath) catch (_:Dynamic) {}
				return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, skipped: false, error: 'Transcode error ($tcErr)'};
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
			releaseVorbisLock();
			try if (FileSystem.exists(tmpPath)) FileSystem.deleteFile(tmpPath) catch (_:Dynamic) {}
			return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, skipped: false, error: 'Exception: $e'};
		}
		#else
		return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, skipped: true, error: 'Native C++ target required'};
		#end
	}
}
