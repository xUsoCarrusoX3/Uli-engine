package backend.optimizer;

import haxe.crypto.Crc32;
import haxe.io.Bytes;
import haxe.io.BytesOutput;
import haxe.zip.Compress;
import lime.graphics.Image;
import sys.FileSystem;
import sys.io.File;

#if cpp
@:build(backend.optimizer.OptimizerBuildMacro.attachNativeXml())
@:headerCode('
#include <vector>
#include <string.h>
extern "C" int ulisegas_png_quantize_to_scanlines(
	const unsigned char* srcRgba, int srcW, int srcH,
	int dstW, int dstH, int maxColors, float maxMeanErr,
	const int* rectPairs, int numRects,
	unsigned char* outPaletteRgba,
	unsigned char* outScanlines
);
extern "C" int ulisegas_png_blit_rects_rgba(
	const unsigned char* srcRgba, int srcW, int srcH,
	int dstW, int dstH,
	const int* rectPairs, int numRects,
	unsigned char* outRgba
);
extern "C" int ulisegas_png_is_opaque(const unsigned char* srcRgba, int pixelCount);
extern "C" int ulisegas_png_build_lossless_scanlines(
	const unsigned char* srcRgba, int w, int h, int bpp,
	unsigned char* outScanlines
);
')
#end
class NativePngOptimizer
{
	#if sys
	static var _limeCffiMutex:sys.thread.Mutex = new sys.thread.Mutex();
	#end

	public static inline function acquireLimeCffiLock()
	{
		#if sys
		_limeCffiMutex.acquire();
		#end
	}

	public static inline function releaseLimeCffiLock()
	{
		#if sys
		_limeCffiMutex.release();
		#end
	}

	public static function loadLimeImageFromFile(path:String):Image
	{
		acquireLimeCffiLock();
		try
		{
			var loaded:Image = Image.fromFile(path);
			releaseLimeCffiLock();
			return loaded;
		}
		catch (e:Dynamic)
		{
			releaseLimeCffiLock();
			throw e;
		}
	}
	public static function readPngDimensions(path:String):Null<{w:Int, h:Int, colorType:Int}>
	{
		if (path == null || !FileSystem.exists(path)) return null;
		try
		{
			var inp = File.read(path, true);
			var hdr:Bytes = Bytes.alloc(26);
			var got:Int = inp.readBytes(hdr, 0, 26);
			inp.close();
			if (got < 26) return null;
			// PNG signature: 89 50 4E 47 0D 0A 1A 0A
			if (hdr.get(0) != 0x89 || hdr.get(1) != 0x50 || hdr.get(2) != 0x4E || hdr.get(3) != 0x47)
				return null;
			var w:Int = (hdr.get(16) << 24) | (hdr.get(17) << 16) | (hdr.get(18) << 8) | hdr.get(19);
			var h:Int = (hdr.get(20) << 24) | (hdr.get(21) << 16) | (hdr.get(22) << 8) | hdr.get(23);
			var colorType:Int = hdr.get(25);
			return {w: w, h: h, colorType: colorType};
		}
		catch (_:Dynamic)
		{
			return null;
		}
	}

	public static function optimizePngFile(
		path:String,
		dstW:Int = 0,
		dstH:Int = 0,
		maxColors:Int = 256,
		?rectPairs:Array<Int>,
		forceReplaceOnResize:Bool = false,
		maxMeanErr:Float = 6.0,
		zlibLevel:Int = 6
	):{ok:Bool, origBytes:Int, newBytes:Int, replaced:Bool, error:String}
	{
		if (!FileSystem.exists(path))
			return {ok: false, origBytes: 0, newBytes: 0, replaced: false, error: 'Missing file'};

		var origBytes:Int = FileSystem.stat(path).size;
		#if cpp
		// fast-path skip: if already an indexed PNG (colorType 3) and already ultra-compact
		// and not resizing or reducing colors below 256, skip decoding/re-encoding
		if (dstW <= 0 && dstH <= 0 && !forceReplaceOnResize && maxColors >= 256)
		{
			var hdr = readPngDimensions(path);
			if (hdr != null && hdr.colorType == 3 && hdr.w > 0 && hdr.h > 0 && origBytes <= Math.max(16384.0, hdr.w * hdr.h * 0.24))
				return {ok: true, origBytes: origBytes, newBytes: origBytes, replaced: false, error: null};
		}

		var img:Image = null;
		try
		{
			img = loadLimeImageFromFile(path);
		}
		catch (e:Dynamic)
		{
			return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, error: 'Decode error: $e'};
		}
		if (img == null || img.buffer == null || img.buffer.data == null || img.width <= 0 || img.height <= 0)
			return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, error: 'Empty image'};

		// convert to RGBA32 if needed
		if (img.format != lime.graphics.PixelFormat.RGBA32)
			img.format = lime.graphics.PixelFormat.RGBA32;

		var srcW:Int = img.width;
		var srcH:Int = img.height;
		if (srcW <= 0 || srcH <= 0 || srcW > 16384 || srcH > 16384 || (1.0 * srcW * srcH) > 134217728.0)
		{
			img = null;
			return {ok: true, origBytes: origBytes, newBytes: origBytes, replaced: false, error: null};
		}
		var outW:Int = (dstW > 0) ? dstW : srcW;
		var outH:Int = (dstH > 0) ? dstH : srcH;
		var resized = (outW != srcW || outH != srcH);

		var srcBytes:Bytes = img.buffer.data.buffer;
		if (srcBytes == null || (1.0 * srcBytes.length) < (4.0 * srcW * srcH))
			return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, error: 'Invalid RGBA buffer'};

		var palBuf:Bytes = Bytes.alloc(256 * 4);
		var scanlines:Bytes = Bytes.alloc(outH * (outW + 1));
		var numRects:Int = (rectPairs != null && rectPairs.length >= 8) ? Std.int(rectPairs.length / 8) : 0;

		var palCount:Int = callNativeQuantize(srcBytes, srcW, srcH, outW, outH, maxColors, maxMeanErr, rectPairs, numRects, palBuf, scanlines);
		img = null;

		var pngBytes:Bytes = null;
		if (palCount == -10)
		{
			// perceptual gate rejected 8-bit quantization (smooth glows/gradients/alpha fringe)
			// fall back to lossless adaptive-filtered RGB24 (if opaque) or RGBA32 compression
			if (!resized)
				pngBytes = encodeLosslessAdaptivePngBytes(srcBytes, outW, outH, Std.int(Math.max(zlibLevel, 7)));
			if (pngBytes == null || pngBytes.length < 32)
				return {ok: true, origBytes: origBytes, newBytes: origBytes, replaced: false, error: null};
		}
		else
		{
			if (palCount <= 0)
				return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, error: 'Quantize failed ($palCount)'};

			var bitDepth:Int = (palCount <= 2) ? 1 : (palCount <= 4) ? 2 : (palCount <= 16) ? 4 : 8;
			var rowBytes = Std.int((outW * bitDepth + 7) / 8);
			var scanLen:Int = outH * (rowBytes + 1);
			var packedScanlines:Bytes = (scanLen > 0 && scanLen < scanlines.length) ? scanlines.sub(0, scanLen) : scanlines;

			pngBytes = buildIndexedPngBytes(outW, outH, palBuf, palCount, packedScanlines, zlibLevel, bitDepth);
			if (pngBytes == null || pngBytes.length < 32)
				return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, error: 'PNG encode failed'};
		}

		var newBytes:Int = pngBytes.length;
		if (newBytes < origBytes || (resized && forceReplaceOnResize))
		{
			var tmpPath = path + '.opt';
			try
			{
				File.saveBytes(tmpPath, pngBytes);
				// verify PNG header before atomic replacement
				var check = readPngDimensions(tmpPath);
				if (check == null || check.w != outW || check.h != outH)
				{
					try FileSystem.deleteFile(tmpPath) catch (_:Dynamic) {}
					return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, error: 'Verification failed'};
				}
				FileSystem.deleteFile(path);
				FileSystem.rename(tmpPath, path);
				return {ok: true, origBytes: origBytes, newBytes: newBytes, replaced: true, error: null};
			}
			catch (e:Dynamic)
			{
				try if (FileSystem.exists(tmpPath)) FileSystem.deleteFile(tmpPath) catch (_:Dynamic) {}
				return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, error: 'Write failed: $e'};
			}
		}
		return {ok: true, origBytes: origBytes, newBytes: origBytes, replaced: false, error: null};
		#else
		return {ok: false, origBytes: origBytes, newBytes: origBytes, replaced: false, error: 'Native C++ target required'};
		#end
	}

	public static function encodeRepackedRectsToPngBytes(
		srcBytes:Bytes, srcW:Int, srcH:Int,
		dstW:Int, dstH:Int, rectPairs:Array<Int>,
		maxColors:Int = 256, maxMeanErr:Float = 6.2, zlibLevel:Int = 7
	):Bytes
	{
		if (srcBytes == null || srcW <= 0 || srcH <= 0 || dstW <= 0 || dstH <= 0)
			return null;
		var numRects:Int = (rectPairs != null && rectPairs.length >= 8) ? Std.int(rectPairs.length / 8) : 0;
		#if cpp
		if (numRects > 0)
		{
			var palBuf:Bytes = Bytes.alloc(256 * 4);
			var scanlines:Bytes = Bytes.alloc(dstH * (dstW + 1));
			var palCount:Int = callNativeQuantize(srcBytes, srcW, srcH, dstW, dstH, maxColors, maxMeanErr, rectPairs, numRects, palBuf, scanlines);
			if (palCount > 0)
			{
				var bitDepth:Int = (palCount <= 2) ? 1 : (palCount <= 4) ? 2 : (palCount <= 16) ? 4 : 8;
				var rowBytes = Std.int((dstW * bitDepth + 7) / 8);
				var scanLen:Int = dstH * (rowBytes + 1);
				var packedScanlines:Bytes = (scanLen > 0 && scanLen < scanlines.length) ? scanlines.sub(0, scanLen) : scanlines;
				var idxPng:Bytes = buildIndexedPngBytes(dstW, dstH, palBuf, palCount, packedScanlines, zlibLevel, bitDepth);
				if (idxPng != null && idxPng.length >= 32)
					return idxPng;
			}
			// lossless fallback when quantization would band
			var dstRgba:Bytes = Bytes.alloc(dstW * dstH * 4);
			if (callNativeBlitRectsRgba(srcBytes, srcW, srcH, dstW, dstH, rectPairs, numRects, dstRgba) > 0)
				return encodeLosslessAdaptivePngBytes(dstRgba, dstW, dstH, zlibLevel);
		}
		#end
		return null;
	}

	public static function encodeRgbaToPngBytes(
		rgbaBytes:Bytes, w:Int, h:Int,
		maxColors:Int = 256, maxMeanErr:Float = 6.2, zlibLevel:Int = 7
	):Bytes
	{
		if (rgbaBytes == null || w <= 0 || h <= 0 || rgbaBytes.length < w * h * 4)
			return null;
		#if cpp
		var palBuf:Bytes = Bytes.alloc(256 * 4);
		var scanlines:Bytes = Bytes.alloc(h * (w + 1));
		var palCount:Int = callNativeQuantize(rgbaBytes, w, h, w, h, maxColors, maxMeanErr, null, 0, palBuf, scanlines);
		if (palCount > 0)
		{
			var bitDepth:Int = (palCount <= 2) ? 1 : (palCount <= 4) ? 2 : (palCount <= 16) ? 4 : 8;
			var rowBytes = Std.int((w * bitDepth + 7) / 8);
			var scanLen:Int = h * (rowBytes + 1);
			var packedScanlines:Bytes = (scanLen > 0 && scanLen < scanlines.length) ? scanlines.sub(0, scanLen) : scanlines;
			var idxPng:Bytes = buildIndexedPngBytes(w, h, palBuf, palCount, packedScanlines, zlibLevel, bitDepth);
			if (idxPng != null && idxPng.length >= 32)
				return idxPng;
		}
		#end
		return encodeLosslessAdaptivePngBytes(rgbaBytes, w, h, zlibLevel);
	}

	public static function encodeLosslessAdaptivePngBytes(rgbaBytes:Bytes, w:Int, h:Int, zlibLevel:Int = 7):Bytes
	{
		if (rgbaBytes == null || w <= 0 || h <= 0 || (1.0 * rgbaBytes.length) < (4.0 * w * h))
			return null;
		#if cpp
		var maxScanBytes:Float = #if mobile 67108864.0 #else 134217728.0 #end;
		var isOpaqueFlag = 0;
		var pxCount:Int = w * h;
		var srcData = rgbaBytes.getData();
		untyped __cpp__('
			{0} = ulisegas_png_is_opaque((const unsigned char*){1}->GetBase(), {2});
		', isOpaqueFlag, srcData, pxCount);
		var bpp:Int = (isOpaqueFlag == 1) ? 3 : 4;
		var rowStride:Int = w * bpp;
		var totalScanBytes = 1.0 * h * (rowStride + 1);
		if (totalScanBytes > 0 && totalScanBytes <= maxScanBytes)
		{
			var scanLen = Std.int(totalScanBytes);
			var scanlines:Bytes = Bytes.alloc(scanLen);
			var scanData = scanlines.getData();
			var srcLen:Int = pxCount * 4;
			var okFlag = 0;
			untyped __cpp__('
				std::vector<unsigned char> _natSrc((size_t){4});
				memcpy(_natSrc.data(), {0}->GetBase(), (size_t){4});
				std::vector<unsigned char> _natScan((size_t){5}, 0);
				hx::EnterGCFreeZone();
				{6} = ulisegas_png_build_lossless_scanlines(_natSrc.data(), {1}, {2}, {3}, _natScan.data());
				hx::ExitGCFreeZone();
				if ({6} > 0) {
					memcpy({7}->GetBase(), _natScan.data(), (size_t){5});
				}
			', srcData, w, h, bpp, srcLen, scanLen, okFlag, scanData);
			if (okFlag > 0)
			{
				var out = new BytesOutput();
				for (b in [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) out.writeByte(b);
				var ihdr = new BytesOutput();
				writeBe32(ihdr, w);
				writeBe32(ihdr, h);
				ihdr.writeByte(8);
				ihdr.writeByte(bpp == 3 ? 2 : 6);
				ihdr.writeByte(0);
				ihdr.writeByte(0);
				ihdr.writeByte(0);
				writeChunk(out, 'IHDR', ihdr.getBytes());
				var lvl = Std.int(Math.max(1, Math.min(9, zlibLevel)));
				writeChunk(out, 'IDAT', Compress.run(scanlines, lvl));
				writeChunk(out, 'IEND', null);
				return out.getBytes();
			}
		}
		#end
		return buildRgba32PngBytes(rgbaBytes, w, h, zlibLevel);
	}

	static function buildRgba32PngBytes(rgbaBytes:Bytes, w:Int, h:Int, zlibLevel:Int = 6):Bytes
	{
		var out = new BytesOutput();
		for (b in [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) out.writeByte(b);

		var ihdr = new BytesOutput();
		writeBe32(ihdr, w);
		writeBe32(ihdr, h);
		ihdr.writeByte(8); // 8-bit per channel
		ihdr.writeByte(6); // RGBA truecolor
		ihdr.writeByte(0);
		ihdr.writeByte(0);
		ihdr.writeByte(0);
		writeChunk(out, 'IHDR', ihdr.getBytes());

		var rowStride:Int = w * 4;
		var scanlines = Bytes.alloc(h * (rowStride + 1));
		for (y in 0...h)
		{
			var dstOff:Int = y * (rowStride + 1);
			var rowOff:Int = y * rowStride;
			var prevRowOff:Int = (y - 1) * rowStride;
			scanlines.set(dstOff, 4);
			for (x in 0...rowStride)
			{
				var raw:Int = rgbaBytes.get(rowOff + x);
				var a:Int = (x >= 4) ? rgbaBytes.get(rowOff + x - 4) : 0;
				var b:Int = (y > 0) ? rgbaBytes.get(prevRowOff + x) : 0;
				var c:Int = (y > 0 && x >= 4) ? rgbaBytes.get(prevRowOff + x - 4) : 0;
				var p:Int = a + b - c;
				var pa:Int = p - a; if (pa < 0) pa = -pa;
				var pb:Int = p - b; if (pb < 0) pb = -pb;
				var pc:Int = p - c; if (pc < 0) pc = -pc;
				var pred:Int = (pa <= pb && pa <= pc) ? a : ((pb <= pc) ? b : c);
				scanlines.set(dstOff + 1 + x, (raw - pred) & 0xFF);
			}
		}
		var lvl = Std.int(Math.max(1, Math.min(9, zlibLevel)));
		var idat:Bytes = Compress.run(scanlines, lvl);
		writeChunk(out, 'IDAT', idat);
		writeChunk(out, 'IEND', null);
		return out.getBytes();
	}

	#if cpp
	static function callNativeQuantize(
		srcBytes:Bytes, srcW:Int, srcH:Int,
		dstW:Int, dstH:Int, maxColors:Int, maxMeanErr:Float,
		rectPairs:Array<Int>, numRects:Int,
		palBuf:Bytes, scanlines:Bytes
	):Int
	{
		var srcData = srcBytes.getData();
		var palData = palBuf.getData();
		var scanData = scanlines.getData();
		var srcLen:Int = srcW * srcH * 4;
		var scanLen:Int = dstH * (dstW + 1);
		if (srcLen <= 0 || scanLen <= 0 || srcBytes.length < srcLen || scanlines.length < scanLen || palBuf.length < 1024)
			return -1;
		var res = 0;
		// copy Haxe GC buffers onto native OS C++ heap before entering GC-free zone so
		// concurrent hxcpp GC compaction across worker threads can never move pointers mid-quantize
		if (rectPairs != null && numRects > 0 && rectPairs.length >= numRects * 8)
		{
			untyped __cpp__('
				std::vector<unsigned char> _natSrc((size_t){11});
				memcpy(_natSrc.data(), {0}->GetBase(), (size_t){11});
				std::vector<int> _natRects((size_t)({8} * 8));
				memcpy(_natRects.data(), {7}->GetBase(), (size_t)({8} * 8) * sizeof(int));
				std::vector<unsigned char> _natPal(1024, 0);
				std::vector<unsigned char> _natScan((size_t){12}, 0);
				hx::EnterGCFreeZone();
				{13} = ulisegas_png_quantize_to_scanlines(
					_natSrc.data(), {1}, {2}, {3}, {4}, {5}, (float){6},
					_natRects.data(), {8}, _natPal.data(), _natScan.data()
				);
				hx::ExitGCFreeZone();
				if ({13} > 0) {
					memcpy({9}->GetBase(), _natPal.data(), 1024);
					memcpy({10}->GetBase(), _natScan.data(), (size_t){12});
				}
			', srcData, srcW, srcH, dstW, dstH, maxColors, maxMeanErr, rectPairs, numRects, palData, scanData, srcLen, scanLen, res);
		}
		else
		{
			untyped __cpp__('
				std::vector<unsigned char> _natSrc((size_t){9});
				memcpy(_natSrc.data(), {0}->GetBase(), (size_t){9});
				std::vector<unsigned char> _natPal(1024, 0);
				std::vector<unsigned char> _natScan((size_t){10}, 0);
				hx::EnterGCFreeZone();
				{11} = ulisegas_png_quantize_to_scanlines(
					_natSrc.data(), {1}, {2}, {3}, {4}, {5}, (float){6},
					nullptr, 0, _natPal.data(), _natScan.data()
				);
				hx::ExitGCFreeZone();
				if ({11} > 0) {
					memcpy({7}->GetBase(), _natPal.data(), 1024);
					memcpy({8}->GetBase(), _natScan.data(), (size_t){10});
				}
			', srcData, srcW, srcH, dstW, dstH, maxColors, maxMeanErr, palData, scanData, srcLen, scanLen, res);
		}
		return res;
	}

	static function callNativeBlitRectsRgba(
		srcBytes:Bytes, srcW:Int, srcH:Int,
		dstW:Int, dstH:Int,
		rectPairs:Array<Int>, numRects:Int,
		outRgba:Bytes
	):Int
	{
		var srcData = srcBytes.getData();
		var outData = outRgba.getData();
		var srcLen:Int = srcW * srcH * 4;
		var outLen:Int = dstW * dstH * 4;
		if (srcLen <= 0 || outLen <= 0 || srcBytes.length < srcLen || outRgba.length < outLen || rectPairs == null || numRects <= 0 || rectPairs.length < numRects * 8)
			return -1;
		var res = 0;
		untyped __cpp__('
			std::vector<unsigned char> _natSrc((size_t){8});
			memcpy(_natSrc.data(), {0}->GetBase(), (size_t){8});
			std::vector<int> _natRects((size_t)({6} * 8));
			memcpy(_natRects.data(), {5}->GetBase(), (size_t)({6} * 8) * sizeof(int));
			std::vector<unsigned char> _natOut((size_t){9}, 0);
			hx::EnterGCFreeZone();
			{10} = ulisegas_png_blit_rects_rgba(
				_natSrc.data(), {1}, {2}, {3}, {4},
				_natRects.data(), {6}, _natOut.data()
			);
			hx::ExitGCFreeZone();
			if ({10} > 0) {
				memcpy({7}->GetBase(), _natOut.data(), (size_t){9});
			}
		', srcData, srcW, srcH, dstW, dstH, rectPairs, numRects, outData, srcLen, outLen, res);
		return res;
	}
	#end

	static function writeBe32(out:BytesOutput, v:Int)
	{
		out.writeByte((v >>> 24) & 0xFF);
		out.writeByte((v >>> 16) & 0xFF);
		out.writeByte((v >>> 8) & 0xFF);
		out.writeByte(v & 0xFF);
	}

	static function writeChunk(out:BytesOutput, tag:String, data:Bytes)
	{
		var len:Int = data != null ? data.length : 0;
		writeBe32(out, len);
		var chunkBuf = new BytesOutput();
		chunkBuf.writeString(tag);
		if (len > 0) chunkBuf.writeBytes(data, 0, len);
		var chunkBytes = chunkBuf.getBytes();
		out.writeBytes(chunkBytes, 0, chunkBytes.length);
		var crc:Int = Crc32.make(chunkBytes);
		writeBe32(out, crc);
	}

	static function buildIndexedPngBytes(w:Int, h:Int, palRgba:Bytes, palCount:Int, scanlines:Bytes, zlibLevel:Int = 6, bitDepth:Int = 8):Bytes
	{
		var out = new BytesOutput();
		// PNG signature
		for (b in [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) out.writeByte(b);

		// IHDR
		var ihdr = new BytesOutput();
		writeBe32(ihdr, w);
		writeBe32(ihdr, h);
		ihdr.writeByte(bitDepth); // 1, 2, 4, or 8-bit indexed depth
		ihdr.writeByte(3); // indexed color
		ihdr.writeByte(0); // compression
		ihdr.writeByte(0);
		ihdr.writeByte(0); // interlace
		writeChunk(out, 'IHDR', ihdr.getBytes());

		// PLTE + tRNS
		var plte = Bytes.alloc(palCount * 3);
		var lastNonOpaque = -1;
		for (i in 0...palCount)
		{
			plte.set(i * 3 + 0, palRgba.get(i * 4 + 0));
			plte.set(i * 3 + 1, palRgba.get(i * 4 + 1));
			plte.set(i * 3 + 2, palRgba.get(i * 4 + 2));
			if (palRgba.get(i * 4 + 3) < 255) lastNonOpaque = i;
		}
		writeChunk(out, 'PLTE', plte);

		if (lastNonOpaque >= 0)
		{
			var trns = Bytes.alloc(lastNonOpaque + 1);
			for (i in 0...(lastNonOpaque + 1))
				trns.set(i, palRgba.get(i * 4 + 3));
			writeChunk(out, 'tRNS', trns);
		}

		// IDAT compressed with hxcpp's built-in zlib
		var lvl = Std.int(Math.max(1, Math.min(9, zlibLevel)));
		var idat:Bytes = Compress.run(scanlines, lvl);
		writeChunk(out, 'IDAT', idat);
		writeChunk(out, 'IEND', null);
		return out.getBytes();
	}
}
