package backend;

import haxe.io.Bytes;

#if cpp
@:build(backend.optimizer.OptimizerBuildMacro.attachNativeXml())
@:headerCode('
#include <stdint.h>
extern "C" {
	int ulisegas_stb_probe(const unsigned char* srcData, int srcLen, int* outWidth, int* outHeight, int* outComp);
	uint64_t ulisegas_stb_decode_premul_rgba(const unsigned char* srcData, int srcLen, int minPixels, int maxDim, int* outWidth, int* outHeight, int* outComp);
	void ulisegas_stb_copy_chunk(uint64_t ptrVal, int byteOff, unsigned char* dst, int byteLen, int swizzleBGRA);
	void ulisegas_stb_free(uint64_t ptrVal);
	uint64_t ulisegas_ogg_decode_pcm(const unsigned char* srcData, int srcLen, int* outByteLen, int* outChannels, int* outSampleRate);
	void ulisegas_ogg_copy_pcm(uint64_t ptrVal, unsigned char* dst, int byteLen);
	void ulisegas_ogg_free(uint64_t ptrVal);
	uint64_t ulisegas_tmp_copy(const unsigned char* srcData, int srcLen);
	void ulisegas_tmp_free(uint64_t ptrVal);
}
')
#end
class NativeImageDecode
{
	#if cpp
	static var _freeMutex:sys.thread.Mutex = new sys.thread.Mutex();
	static var _freeQueue:Array<{ptr:cpp.UInt64, isOgg:Bool}> = [];
	static var _freeThreadStarted:Bool = false;

	static function enqueueFree(ptr:cpp.UInt64, isOgg:Bool):Void
	{
		if (ptr == 0) return;
		_freeMutex.acquire();
		_freeQueue.push({ptr: ptr, isOgg: isOgg});
		var needStart:Bool = !_freeThreadStarted;
		if (needStart) _freeThreadStarted = true;
		_freeMutex.release();
		if (needStart)
		{
			sys.thread.Thread.create(() -> {
				while (true)
				{
					var job:{ptr:cpp.UInt64, isOgg:Bool} = null;
					_freeMutex.acquire();
					if (_freeQueue.length > 0)
						job = _freeQueue.shift();
					_freeMutex.release();
					if (job != null)
					{
						if (job.isOgg)
							untyped __cpp__('{ ::hx::AutoGCFreeZone _gcfz; ulisegas_ogg_free({0}); }', job.ptr);
						else
							untyped __cpp__('{ ::hx::AutoGCFreeZone _gcfz; ulisegas_stb_free({0}); }', job.ptr);
					}
					else
					{
						Sys.sleep(0.008);
					}
				}
			});
		}
	}
	#end

	/**
	 * Pure C++ worker-safe PNG/JPEG decode + exact integer premultiply.
	 * Uses malloc/free via stb_image with ZERO liblime CFFI and ZERO hxcpp GC allocation,
	 * and runs inside hx::AutoGCFreeZone so Stop-The-World GC never stalls waiting for decode.
	 * Returns null when the image is smaller than minPixels, exceeds maxDim, or fails to decode.
	 */
	public static function decodeLargeOffThread(bytes:Bytes, minPixels:Int, maxDim:Int):Null<{ptr:cpp.UInt64, w:Int, h:Int, comp:Int}>
	{
		#if cpp
		if (bytes == null || bytes.length <= 8) return null;
		var srcData:haxe.io.BytesData = bytes.getData();
		var srcLen:Int = bytes.length;
		var w:Int = 0;
		var h:Int = 0;
		var comp:Int = 0;
		var ptr:cpp.UInt64 = untyped __cpp__(
			'[&]() -> uint64_t { uint64_t _tmp = ulisegas_tmp_copy((const unsigned char*){0}->GetBase(), {1}); if (!_tmp) return 0; ::hx::AutoGCFreeZone _gcfz; uint64_t _res = ulisegas_stb_decode_premul_rgba((const unsigned char*)(uintptr_t)_tmp, {1}, {2}, {3}, &{4}, &{5}, &{6}); ulisegas_tmp_free(_tmp); return _res; }()',
			srcData, srcLen, minPixels, maxDim, w, h, comp
		);
		if (ptr == 0 || w <= 0 || h <= 0)
			return null;
		return {ptr: ptr, w: w, h: h, comp: comp};
		#else
		return null;
		#end
	}

	public static function copyChunk(ptr:cpp.UInt64, byteOff:Int, dst:Bytes, byteLen:Int, swizzleBGRA:Bool):Void
	{
		#if cpp
		if (ptr == 0 || dst == null || byteLen <= 0 || byteOff < 0) return;
		var dstData:haxe.io.BytesData = dst.getData();
		var sw:Int = swizzleBGRA ? 1 : 0;
		untyped __cpp__(
			'ulisegas_stb_copy_chunk({0}, {1}, (unsigned char*){2}->GetBase(), {3}, {4})',
			ptr, byteOff, dstData, byteLen, sw
		);
		#end
	}

	public static function freePixels(ptr:cpp.UInt64):Void
	{
		#if cpp
		if (ptr == 0) return;
		untyped __cpp__('ulisegas_stb_free({0})', ptr);
		#end
	}

	/**
	 * Frees large native pixel buffers on a background daemon thread so Windows VirtualFree(MEM_RELEASE)
	 * never stalls the main render thread (saves 19-55ms per 4K-14K texture).
	 */
	public static function freePixelsAsync(ptr:cpp.UInt64):Void
	{
		#if cpp
		enqueueFree(ptr, false);
		#end
	}

	/**
	 * Pure C worker-safe OGG Vorbis decode via stb_vorbis (16-bit signed interleaved PCM).
	 * Uses malloc/free with ZERO liblime CFFI and ZERO hxcpp GC deadlock risk.
	 */
	public static function decodeOggOffThread(bytes:Bytes):Null<{ptr:cpp.UInt64, byteLen:Int, channels:Int, sampleRate:Int}>
	{
		#if cpp
		if (bytes == null || bytes.length < 32) return null;
		var srcData:haxe.io.BytesData = bytes.getData();
		var srcLen:Int = bytes.length;
		var byteLen:Int = 0;
		var ch:Int = 0;
		var sr:Int = 0;
		var ptr:cpp.UInt64 = untyped __cpp__(
			'[&]() -> uint64_t { uint64_t _tmp = ulisegas_tmp_copy((const unsigned char*){0}->GetBase(), {1}); if (!_tmp) return 0; ::hx::AutoGCFreeZone _gcfz; uint64_t _res = ulisegas_ogg_decode_pcm((const unsigned char*)(uintptr_t)_tmp, {1}, &{2}, &{3}, &{4}); ulisegas_tmp_free(_tmp); return _res; }()',
			srcData, srcLen, byteLen, ch, sr
		);
		if (ptr == 0 || byteLen <= 0 || ch <= 0 || sr <= 0)
			return null;
		return {ptr: ptr, byteLen: byteLen, channels: ch, sampleRate: sr};
		#else
		return null;
		#end
	}

	public static function copyPcm(ptr:cpp.UInt64, dst:Bytes, byteLen:Int):Void
	{
		#if cpp
		if (ptr == 0 || dst == null || byteLen <= 0) return;
		var dstData:haxe.io.BytesData = dst.getData();
		untyped __cpp__('ulisegas_ogg_copy_pcm({0}, (unsigned char*){1}->GetBase(), {2})', ptr, dstData, byteLen);
		#end
	}

	public static function freePcmAsync(ptr:cpp.UInt64):Void
	{
		#if cpp
		enqueueFree(ptr, true);
		#end
	}
}
