package states;

import lime.app.Future;
import sys.thread.FixedThreadPool;
import haxe.Json;
import lime.utils.Assets;
import openfl.display.BitmapData;
import openfl.utils.AssetType;
import openfl.utils.Assets as OpenFlAssets;
import flixel.graphics.FlxGraphic;
import flixel.system.FlxAssets;
import flixel.FlxState;

import flash.media.Sound;

import backend.Song;
import backend.StageData;
import objects.Character;

import sys.thread.Thread;
import sys.thread.Mutex;

import objects.Note;
import objects.NoteSplash;

#if HSCRIPT_ALLOWED
import psychlua.HScript;
import crowplexus.iris.Iris;
import crowplexus.hscript.Expr.Error as IrisError;
import crowplexus.hscript.Printer;
#end

private typedef ActiveGpuUpload = {
	cacheKey:String,
	cneAssetId:String,
	bitmap:BitmapData,
	#if cpp
	nativePtr:cpp.UInt64,
	#end
	swizzleBGRA:Bool,
	workerDecodeMs:Float,
	tex:openfl.display3D.textures.RectangleTexture,
	ctx:openfl.display3D.Context3D,
	w:Int,
	h:Int,
	row:Int,
	phase:Int,
	chunkRows:Int,
	decodeMs:Float,
	premulMs:Float,
	uploadMs:Float,
	maxChunkMs:Float,
	chunks:Int,
	glErr:Int,
	fmt:Int,
	ifmt:Int,
	errChecked:Bool
}

#if cpp
@:headerCode('
#include <iostream>
#include <thread>
')
#end
class LoadingState extends MusicBeatState
{
	public static var loaded:Int = 0;
	public static var loadMax:Int = 0;
	public static var decodedCount:Int = 0;
	public static var decodeTotal:Int = 0;

	static var _activeUpload:ActiveGpuUpload = null;
	static var _ldStartStamp:Float = 0.0;
	static var _ldLastFrameStamp:Float = 0.0;
	static var _ldFrameCount:Int = 0;
	static var _ldMaxFrameGapMs:Float = 0.0;
	static var _ldImagesCount:Int = 0;
	static var _ldSlicedCount:Int = 0;
	static var _ldFallbackCount:Int = 0;
	static var _ldTotalDecodeMs:Float = 0.0;
	static var _ldTotalWorkerDecodeMs:Float = 0.0;
	static var _ldTotalPremulMs:Float = 0.0;
	static var _ldTotalUploadMs:Float = 0.0;
	static var _ldSummaryLogged:Bool = false;
	static var _ldLastCheckMs:Float = 0.0;
	static var _ldLastCheckTag:String = 'none';
	static var _cachedMaxTexDim:Int = 0;
	static var _benchBudgetSec:Float = 0.0;
	static var _benchChunkBytes:Int = 2 * 1024 * 1024;
	public static var benchAutoExit:Bool = false;
	public static var benchPxTest:Bool = false;
	static var _nativeScratchBytes:haxe.io.Bytes = null;
	static var _nativeScratchView:lime.utils.UInt8Array = null;
	#if cpp
	static var requestedNativeBitmaps:Map<String, {ptr:cpp.UInt64, w:Int, h:Int, workerDecodeMs:Float, cneId:String}> = new Map();
	static var pendingNativeImages:Int = 0;
	static var activeNativeDecodes:Int = 0;
	static var _activeUploadBytes:Float = 0.0;
	static var _androidFreedSinceTrim:Float = 0.0;
	#end

	static inline function _ldRound1(v:Float):Float
		return Math.round(v * 10.0) / 10.0;

	static inline function getFrameUploadBudgetSec():Float
	{
		if (_benchBudgetSec > 0.0) return _benchBudgetSec;
		return 0.024;
	}

	static function canUseNativeOffThread(cacheKey:String, cneAssetId:String):Bool
	{
		#if cpp
		var lowK:String = (cacheKey != null) ? cacheKey.toLowerCase() : '';
		var cneLow:String = (cneAssetId != null) ? cneAssetId.toLowerCase() : '';
		if (lowK.contains('icons/') || lowK.contains('spritemap') || cneLow.contains('icons/') || cneLow.contains('game/notes/'))
			return false;
		return true;
		#else
		return false;
		#end
	}

	static function acquireNativeDecodeSlot(session:Int, isGiant:Bool = false):Bool
	{
		#if cpp
		var maxPending:Int = 1;
		var maxActive:Int = #if android 1 #else (isGiant ? 1 : 2) #end;
		while (session == loadSessionId)
		{
			mutex.acquire();
			var blockedByGiant:Bool = isGiant && (pendingNativeImages > 0 || activeNativeDecodes > 0 || _activeUploadBytes >= 33554432.0);
			var blockedByLargeUpload:Bool = #if android (_activeUploadBytes >= 67108864.0 && (pendingNativeImages > 0 || activeNativeDecodes > 0)) #else false #end;
			var ok:Bool = (!blockedByGiant && !blockedByLargeUpload && pendingNativeImages < maxPending && activeNativeDecodes < maxActive);
			if (ok) activeNativeDecodes++;
			mutex.release();
			if (ok) return true;
			Sys.sleep(0.004);
		}
		return false;
		#else
		return false;
		#end
	}

	static function releaseNativeDecodeSlot()
	{
		#if cpp
		mutex.acquire();
		if (activeNativeDecodes > 0) activeNativeDecodes--;
		mutex.release();
		#end
	}

	static function _clearPendingNativeBitmaps()
	{
		#if cpp
		mutex.acquire();
		var toFree:Array<cpp.UInt64> = [];
		for (item in requestedNativeBitmaps)
			if (item != null && item.ptr != 0) toFree.push(item.ptr);
		requestedNativeBitmaps.clear();
		pendingNativeImages = 0;
		var pcmToFree:Array<cpp.UInt64> = [];
		for (s in pendingMainSounds)
			if (s != null && s.pcmPtr != 0) pcmToFree.push(s.pcmPtr);
		mutex.release();
		for (p in toFree)
			backend.NativeImageDecode.freePixelsAsync(p);
		for (p in pcmToFree)
			backend.NativeImageDecode.freePcmAsync(p);
		#end
	}

	@:access(openfl.display.BitmapData)
	@:access(openfl.display3D.Context3D)
	static function createGpuOnlyBitmapData(w:Int, h:Int, tex:openfl.display3D.textures.RectangleTexture, ctx:openfl.display3D.Context3D):BitmapData
	{
		var bmp = new BitmapData(0, 0, true, 0);
		bmp.width = w;
		bmp.height = h;
		bmp.rect = new openfl.geom.Rectangle(0, 0, w, h);
		bmp.transparent = true;
		bmp.__textureWidth = w;
		bmp.__textureHeight = h;
		bmp.__textureContext = ctx.__context;
		bmp.__texture = tex;
		bmp.__textureVersion = 0;
		bmp.image = null;
		bmp.__surface = null;
		bmp.readable = false;
		bmp.__isValid = true;
		return bmp;
	}

	static function resetLoadingPerfTelemetry()
	{
		_ldStartStamp = haxe.Timer.stamp();
		_ldLastFrameStamp = _ldStartStamp;
		_ldFrameCount = 0;
		_ldMaxFrameGapMs = 0.0;
		_ldImagesCount = 0;
		_ldSlicedCount = 0;
		_ldFallbackCount = 0;
		_ldTotalDecodeMs = 0.0;
		_ldTotalWorkerDecodeMs = 0.0;
		_ldTotalPremulMs = 0.0;
		_ldTotalUploadMs = 0.0;
		_ldSummaryLogged = false;
		#if sys
		var bEnv:String = Sys.getEnv('ULI_LD_BUDGET_MS');
		if (bEnv != null && bEnv.trim().length > 0)
		{
			var v:Float = Std.parseFloat(bEnv.trim());
			_benchBudgetSec = (Math.isNaN(v) || v <= 0) ? 0.0 : (v / 1000.0);
		}
		else _benchBudgetSec = 0.0;
		var cEnv:String = Sys.getEnv('ULI_LD_CHUNK_KB');
		if (cEnv != null && cEnv.trim().length > 0)
		{
			var kb:Null<Int> = Std.parseInt(cEnv.trim());
			_benchChunkBytes = (kb != null && kb >= 128) ? (kb * 1024) : (2 * 1024 * 1024);
		}
		else _benchChunkBytes = 2 * 1024 * 1024;
		#end
		if (FlxG.stage != null && FlxG.stage.context3D != null)
			_cachedMaxTexDim = Paths.getHardwareMaxTextureSize();
	}

	static function logLoadingPerfSummary(reason:String)
	{
		if (_ldSummaryLogged) return;
		_ldSummaryLogged = true;
		var wallSec:Float = (_ldStartStamp > 0) ? Math.max(0.001, haxe.Timer.stamp() - _ldStartStamp) : 0.001;
		var avgFps:Float = _ldFrameCount / wallSec;
		var msg:String = 'reason=$reason imgs=$_ldImagesCount sliced=$_ldSlicedCount fallback=$_ldFallbackCount'
			+ ' mainDecode=${_ldRound1(_ldTotalDecodeMs)}ms workerDecode=${_ldRound1(_ldTotalWorkerDecodeMs)}ms'
			+ ' premul=${_ldRound1(_ldTotalPremulMs)}ms upload=${_ldRound1(_ldTotalUploadMs)}ms'
			+ ' maxFrameGap=${_ldRound1(_ldMaxFrameGapMs)}ms frames=$_ldFrameCount avgFps=${_ldRound1(avgFps)} wall=${_ldRound1(wallSec)}s';
		trace('[LD:SUMMARY] $msg');
		backend.DebugTrace.code('LD:SUMMARY', msg);
	}

	static function _disposeActiveUpload()
	{
		if (_activeUpload == null) return;
		var u = _activeUpload;
		_activeUpload = null;
		#if cpp
		mutex.acquire();
		_activeUploadBytes = 0.0;
		mutex.release();
		if (u.nativePtr != 0)
		{
			backend.NativeImageDecode.freePixelsAsync(u.nativePtr);
			u.nativePtr = 0;
		}
		#end
		try { if (u.tex != null) u.tex.dispose(); } catch (_:Dynamic) {}
		try
		{
			if (u.bitmap != null)
			{
				@:privateAccess
				{
					u.bitmap.__texture = null;
					u.bitmap.__surface = null;
				}
				u.bitmap.disposeImage();
				u.bitmap.dispose();
			}
		}
		catch (_:Dynamic) {}
	}

	#if cpp
	@:access(openfl.display3D.Context3D)
	@:access(openfl.display3D.textures.TextureBase)
	static function beginNativeSlicedUpload(cacheKey:String, cneAssetId:String, ptr:cpp.UInt64, w:Int, h:Int, workerDecodeMs:Float):Bool
	{
		if (ptr == 0 || w <= 0 || h <= 0 || FlxG.stage == null || FlxG.stage.context3D == null)
		{
			backend.NativeImageDecode.freePixels(ptr);
			return false;
		}
		var ctx = FlxG.stage.context3D;
		var tex:openfl.display3D.textures.RectangleTexture = null;
		try
		{
			var tAlloc0:Float = haxe.Timer.stamp();
			tex = ctx.createRectangleTexture(w, h, BGRA, false);
			var allocMs:Float = (haxe.Timer.stamp() - tAlloc0) * 1000.0;
			if (allocMs >= 10.0)
				backend.DebugTrace.code('LD:ALLOC', '$cacheKey ${w}x${h} ${_ldRound1(allocMs)}ms');
		}
		catch (e:Dynamic)
		{
			trace('[LD:UPLOAD_FALLBACK] key=$cacheKey ${w}x${h} nativeAllocErr=$e');
			backend.NativeImageDecode.freePixels(ptr);
			return false;
		}
		if (tex == null)
		{
			backend.NativeImageDecode.freePixels(ptr);
			return false;
		}
		var rowBytes:Int = w * 4;
		var chunkRows:Int = Std.int(Math.max(16, Math.min(256, Math.floor(_benchChunkBytes / rowBytes))));
		var needScratch:Int = chunkRows * rowBytes;
		if (_nativeScratchBytes == null || _nativeScratchBytes.length < needScratch)
		{
			_nativeScratchBytes = haxe.io.Bytes.alloc(Std.int(Math.max(needScratch, 2 * 1024 * 1024)));
			_nativeScratchView = lime.utils.UInt8Array.fromBytes(_nativeScratchBytes, 0, _nativeScratchBytes.length);
		}

		_activeUpload = {
			cacheKey: cacheKey,
			cneAssetId: cneAssetId,
			bitmap: null,
			nativePtr: ptr,
			swizzleBGRA: (tex.__format == 0x80E1),
			workerDecodeMs: workerDecodeMs,
			tex: tex,
			ctx: ctx,
			w: w,
			h: h,
			row: 0,
			phase: 1,
			chunkRows: chunkRows,
			decodeMs: 0.0,
			premulMs: 0.0,
			uploadMs: 0.0,
			maxChunkMs: 0.0,
			chunks: 0,
			glErr: 0,
			fmt: tex.__format,
			ifmt: tex.__internalFormat,
			errChecked: false
		};
		mutex.acquire();
		_activeUploadBytes = (w : Float) * (h : Float) * 4.0;
		mutex.release();
		return true;
	}
	#end

	@:access(openfl.display.BitmapData)
	@:access(openfl.display3D.Context3D)
	@:access(openfl.display3D.textures.TextureBase)
	static function beginSlicedUpload(cacheKey:String, cneAssetId:String, bitmap:BitmapData, decodeMs:Float):Bool
	{
		if (bitmap == null || bitmap.width <= 0 || bitmap.height <= 0) return false;
		var w:Int = bitmap.width;
		var h:Int = bitmap.height;
		if (w * h < 2097152) return false;

		var lowK:String = (cacheKey != null) ? cacheKey.toLowerCase() : '';
		var cneLow:String = (cneAssetId != null) ? cneAssetId.toLowerCase() : '';
		if (lowK.contains('icons/') || lowK.contains('spritemap') || cneLow.contains('icons/') || cneLow.contains('game/notes/'))
			return false;
		if (cneAssetId == null && ClientPrefs.data != null && !ClientPrefs.data.cacheOnGPU && !ClientPrefs.data.textureStreaming && w * h < 2097152)
			return false;

		var maxTex:Int = Paths.getHardwareMaxTextureSize();
		if (w > maxTex || h > maxTex) return false;

		if (bitmap.image == null || bitmap.image.data == null || bitmap.image.buffer == null) return false;
		if (bitmap.image.buffer.bitsPerPixel != 32 || bitmap.image.type != lime.graphics.ImageType.DATA) return false;
		if (FlxG.stage == null || FlxG.stage.context3D == null) return false;

		var ctx = FlxG.stage.context3D;
		var tex:openfl.display3D.textures.RectangleTexture = null;
		try
		{
			var tAlloc0:Float = haxe.Timer.stamp();
			tex = ctx.createRectangleTexture(w, h, BGRA, false);
			var allocMs:Float = (haxe.Timer.stamp() - tAlloc0) * 1000.0;
			if (allocMs >= 10.0)
				backend.DebugTrace.code('LD:ALLOC', '$cacheKey ${w}x${h} ${_ldRound1(allocMs)}ms');
		}
		catch (e:Dynamic)
		{
			trace('[LD:UPLOAD_FALLBACK] key=$cacheKey ${w}x${h} allocErr=$e');
			return false;
		}
		if (tex == null) return false;

		var needsPremul:Bool = (bitmap.image.transparent && !bitmap.image.premultiplied);
		var rowBytes:Int = w * 4;
		var chunkRows:Int = Std.int(Math.max(16, Math.min(256, Math.floor((2 * 1024 * 1024) / rowBytes))));

		_activeUpload = {
			cacheKey: cacheKey,
			cneAssetId: cneAssetId,
			bitmap: bitmap,
			#if cpp
			nativePtr: 0,
			#end
			swizzleBGRA: false,
			workerDecodeMs: 0.0,
			tex: tex,
			ctx: ctx,
			w: w,
			h: h,
			row: 0,
			phase: needsPremul ? 0 : 1,
			chunkRows: chunkRows,
			decodeMs: decodeMs,
			premulMs: 0.0,
			uploadMs: 0.0,
			maxChunkMs: 0.0,
			chunks: 0,
			glErr: 0,
			fmt: tex.__format,
			ifmt: tex.__internalFormat,
			errChecked: false
		};
		#if cpp
		mutex.acquire();
		_activeUploadBytes = (w : Float) * (h : Float) * 4.0;
		mutex.release();
		#end
		return true;
	}

	@:access(openfl.display.BitmapData)
	@:access(openfl.display3D.Context3D)
	@:access(openfl.display3D.textures.TextureBase)
	static function stepActiveUpload():Bool
	{
		var u = _activeUpload;
		if (u == null) return true;

		var frameStart:Float = haxe.Timer.stamp();
		var budgetSec:Float = getFrameUploadBudgetSec();
		var shortName:String = u.cacheKey;
		var sl:Int = shortName.lastIndexOf('/');
		if (sl >= 0) shortName = shortName.substr(sl + 1);

		if (u.phase == 0)
		{
			var img = u.bitmap.image;
			if (img == null || img.data == null)
			{
				u.phase = 1;
				u.row = 0;
			}
			else
			{
				var data:lime.utils.UInt8Array = img.data;
				var rowBytes:Int = u.w * 4;
				while (u.row < u.h)
				{
					var cStart:Float = haxe.Timer.stamp();
					var endRow:Int = u.row + u.chunkRows;
					if (endRow > u.h) endRow = u.h;
					var p:Int = u.row * rowBytes;
					var endByte:Int = endRow * rowBytes;
					while (p < endByte)
					{
						var a:Int = data[p + 3];
						if (a == 0)
						{
							data[p] = 0;
							data[p + 1] = 0;
							data[p + 2] = 0;
						}
						else if (a < 255)
						{
							var r:Int = data[p] * a + 128;
							var g:Int = data[p + 1] * a + 128;
							var b:Int = data[p + 2] * a + 128;
							data[p] = (r + (r >> 8)) >> 8;
							data[p + 1] = (g + (g >> 8)) >> 8;
							data[p + 2] = (b + (b >> 8)) >> 8;
						}
						p += 4;
					}
					u.row = endRow;
					u.premulMs += (haxe.Timer.stamp() - cStart) * 1000.0;
					lastLoadedAsset = 'premul $shortName ${Math.floor((u.row / u.h) * 100)}%';
					if ((haxe.Timer.stamp() - frameStart) >= budgetSec && u.row < u.h)
						return false;
				}
				if (img.buffer != null) img.buffer.premultiplied = true;
				u.row = 0;
				u.phase = 1;
				if ((haxe.Timer.stamp() - frameStart) >= budgetSec)
					return false;
			}
		}

		if (u.phase == 1)
		{
			var gl = u.ctx.gl;
			var rowBytes:Int = u.w * 4;
			#if cpp
			var isNative:Bool = (u.nativePtr != 0);
			#else
			var isNative:Bool = false;
			#end
			var data:lime.utils.UInt8Array = isNative ? null : u.bitmap.image.data;
			try
			{
				u.ctx.__bindGLTexture2D(u.tex.__textureID);
				gl.pixelStorei(gl.UNPACK_ALIGNMENT, 4);
				while (u.row < u.h)
				{
					var cStart:Float = haxe.Timer.stamp();
					var chunkH:Int = u.chunkRows;
					if (u.row + chunkH > u.h) chunkH = u.h - u.row;
					var byteOff:Int = u.row * rowBytes;
					var byteLen:Int = chunkH * rowBytes;
					var sub:lime.utils.UInt8Array = null;
					#if cpp
					if (isNative)
					{
						backend.NativeImageDecode.copyChunk(u.nativePtr, byteOff, _nativeScratchBytes, byteLen, u.swizzleBGRA);
						sub = _nativeScratchView;
					}
					else
					#end
					{
						sub = new lime.utils.UInt8Array(data.buffer, byteOff, byteLen);
					}
					if (!u.errChecked)
					{
						var preErr:Int = gl.getError();
						if (preErr != 0)
						{
							var drained:Array<String> = ['0x' + StringTools.hex(preErr)];
							var guard:Int = 0;
							while (guard < 4)
							{
								var nextErr:Int = gl.getError();
								if (nextErr == 0) break;
								drained.push('0x' + StringTools.hex(nextErr));
								guard++;
							}
							backend.DebugTrace.code('LD:PRE_GL_ERR', '$shortName stale=' + drained.join(','));
						}
					}
					gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, u.row, u.w, chunkH, u.fmt, gl.UNSIGNED_BYTE, sub);
					if (!u.errChecked)
					{
						u.errChecked = true;
						var err:Int = gl.getError();
						u.glErr = err;
						if (err != 0) throw 'glErr=0x' + StringTools.hex(err);
					}
					var cMs:Float = (haxe.Timer.stamp() - cStart) * 1000.0;
					u.uploadMs += cMs;
					if (cMs > u.maxChunkMs) u.maxChunkMs = cMs;
					u.chunks++;
					u.row += chunkH;
					lastLoadedAsset = 'gpu $shortName ${Math.floor((u.row / u.h) * 100)}%';
					if ((haxe.Timer.stamp() - frameStart) >= budgetSec && u.row < u.h)
					{
						u.ctx.__bindGLTexture2D(null);
						return false;
					}
				}
				u.ctx.__bindGLTexture2D(null);
				u.phase = 2;
			}
			catch (e:Dynamic)
			{
				try { u.ctx.__bindGLTexture2D(null); } catch (_:Dynamic) {}
				try { u.tex.dispose(); } catch (_:Dynamic) {}
				#if cpp
				if (isNative)
				{
					backend.NativeImageDecode.freePixelsAsync(u.nativePtr);
					u.nativePtr = 0;
				}
				#end
				_ldFallbackCount++;
				var fbMsg:String = '$shortName ${u.w}x${u.h} fmt=0x${StringTools.hex(u.fmt)} ifmt=0x${StringTools.hex(u.ifmt)} err=$e';
				trace('[LD:UPLOAD_FALLBACK] $fbMsg');
				backend.DebugTrace.code('LD:FB', fbMsg);
				if (u.bitmap != null)
				{
					u.bitmap.__texture = null;
					if (u.cneAssetId != null)
					{
						try
						{
							u.bitmap.lock();
							if (u.bitmap.__texture == null && u.bitmap.image != null)
							{
								u.bitmap.image.premultiplied = true;
								u.bitmap.getTexture(u.ctx);
							}
							if (u.bitmap.__texture != null)
							{
								u.bitmap.__surface = null;
								u.bitmap.disposeImage();
								if (u.bitmap.image != null) { u.bitmap.image.data = null; u.bitmap.image = null; }
								u.bitmap.readable = false;
							}
						}
						catch (_:Dynamic) {}
						backend.CNECompact.CneAssets.cacheExternalBitmap(u.cneAssetId, u.bitmap);
					}
					else
					{
						Paths.cacheBitmap(u.cacheKey, null, u.bitmap, !u.cacheKey.contains('icons/'), u.cacheKey);
						enqueueAtlasPrebuild(u.cacheKey);
					}
				}
				decodedCount++;
				lastLoadedAsset = 'texture $shortName';
				_activeUpload = null;
				#if cpp
				mutex.acquire();
				_activeUploadBytes = 0.0;
				mutex.release();
				#end
				return true;
			}
		}

		// phase 2: finalize GPU-backed BitmapData and register in cache
		var bmp:BitmapData = null;
		var uploadedRgbaBytes:Float = (u.w : Float) * (u.h : Float) * 4.0;
		#if (cpp && android)
		var shouldTrimNow:Bool = (_androidFreedSinceTrim + uploadedRgbaBytes >= 33554432.0);
		#end
		#if cpp
		var wasNative:Bool = (u.nativePtr != 0);
		if (wasNative)
		{
			#if android
			if (shouldTrimNow)
				backend.NativeImageDecode.freePixels(u.nativePtr);
			else
				backend.NativeImageDecode.freePixelsAsync(u.nativePtr);
			#else
			backend.NativeImageDecode.freePixelsAsync(u.nativePtr);
			#end
			u.nativePtr = 0;
			bmp = createGpuOnlyBitmapData(u.w, u.h, u.tex, u.ctx);
		}
		else
		#else
		var wasNative:Bool = false;
		#end
		{
			bmp = u.bitmap;
			bmp.__textureContext = u.ctx.__context;
			bmp.__texture = u.tex;
			bmp.__textureVersion = (bmp.image != null) ? bmp.image.version : 0;
			bmp.__textureWidth = u.w;
			bmp.__textureHeight = u.h;
			bmp.__surface = null;
			bmp.disposeImage();
			if (bmp.image != null)
			{
				bmp.image.data = null;
				bmp.image = null;
			}
			bmp.readable = false;
		}
		#if (cpp && android)
		_androidFreedSinceTrim += uploadedRgbaBytes;
		if (shouldTrimNow)
		{
			_androidFreedSinceTrim = 0.0;
			backend.Native.trimProcessMemory();
		}
		#end

		if (u.cneAssetId != null)
			backend.CNECompact.CneAssets.cacheExternalBitmap(u.cneAssetId, bmp);
		else
		{
			Paths.cacheBitmap(u.cacheKey, null, bmp, true, u.cacheKey);
			enqueueAtlasPrebuild(u.cacheKey);
		}

		_ldImagesCount++;
		_ldSlicedCount++;
		_ldTotalDecodeMs += u.decodeMs;
		_ldTotalWorkerDecodeMs += u.workerDecodeMs;
		_ldTotalPremulMs += u.premulMs;
		_ldTotalUploadMs += u.uploadMs;
		var modeStr:String = wasNative ? 'stb_sliced' : 'sliced';
		var texMsg:String = '$shortName ${u.w}x${u.h} path=$modeStr workerDec=${_ldRound1(u.workerDecodeMs)}ms mainDec=${_ldRound1(u.decodeMs)}ms premul=${_ldRound1(u.premulMs)}ms upload=${_ldRound1(u.uploadMs)}ms chunks=${u.chunks} maxChunk=${_ldRound1(u.maxChunkMs)}ms fmt=0x${StringTools.hex(u.fmt)} ifmt=0x${StringTools.hex(u.ifmt)} glErr=0x${StringTools.hex(u.glErr)}';
		trace('[LD:TEX] $texMsg');
		backend.DebugTrace.code('LD:TEX', texMsg);

		decodedCount++;
		lastLoadedAsset = 'texture $shortName';
		_activeUpload = null;
		#if cpp
		mutex.acquire();
		_activeUploadBytes = 0.0;
		mutex.release();
		#end
		return true;
	}

	public static inline function getTotalWorkUnits():Int
		return loadMax + decodeTotal;

	public static inline function getDoneWorkUnits():Int
		return loaded + decodedCount;

	static var originalBitmapKeys:Map<String, String> = [];
	static var requestedBitmapBytes:Map<String, {bytes:haxe.io.Bytes, image:lime.graphics.Image, file:String, isAsset:Bool}> = [];
	static var pendingDecodedImages:Int = 0;
	static var pendingMainSounds:Array<{file:String, baseFile:String, bytes:haxe.io.Bytes, cneId:String, label:String, #if cpp pcmPtr:cpp.UInt64, pcmLen:Int, pcmCh:Int, pcmRate:Int #end}> = [];
	static var pendingMainShaders:Array<{name:String, frag:String, vert:String}> = [];
	static var _pendingXmlByCacheKey:Map<String, String> = new Map();
	static var pendingMainAtlases:Array<{cacheKey:String, xml:String}> = [];
	static var _queuedShaderNames:Map<String, Bool> = new Map();
	static var _preExistingImageKeys:Map<String, Bool> = new Map();
	static var _preExistingSoundKeys:Map<String, Bool> = new Map();
	static var mutex:Mutex = new Mutex();
	static var threadPool:FixedThreadPool = null;
	static var loadSessionId:Int = 0;

	static function decodeImageOffThread(bytes:haxe.io.Bytes, session:Int):lime.graphics.Image
	{
		waitImageQueueSlot(session);
		return null;
	}

	static function waitImageQueueSlot(session:Int)
	{
		var maxPending:Int = #if android 2 #else 16 #end;
		var waited = 0;
		while (waited < 400)
		{
			if (session != loadSessionId) return;
			mutex.acquire();
			var curPending:Int = pendingDecodedImages;
			mutex.release();
			if (curPending < maxPending) break;
			Sys.sleep(0.004);
			waited++;
		}
	}

	static function waitPendingSoundsSlot(session:Int)
	{
		var maxPending:Int = #if android 3 #else 8 #end;
		var waited = 0;
		while (waited < 400)
		{
			if (session != loadSessionId) return;
			mutex.acquire();
			var curPending:Int = pendingMainSounds.length;
			mutex.release();
			if (curPending < maxPending) break;
			Sys.sleep(0.005);
			waited++;
		}
	}

	var silentNonIntrusive:Bool = false;
	var _silentElapsed:Float = 0.0;
	var _silentHintTxt:FlxText = null;
	function new(target:FlxState, stopMusic:Bool, silentNonIntrusive:Bool = false)
	{
		this.target = target;
		this.stopMusic = stopMusic;
		this.silentNonIntrusive = silentNonIntrusive;
		
		super();
	}

	inline static public function loadAndSwitchState(target:FlxState, stopMusic = false, intrusive:Bool = true)
		MusicBeatState.switchState(getNextState(target, stopMusic, intrusive));

	static var isFreeplayPreload:Bool = false;
	inline static public function loadFreeplay()
	{
		isFreeplayPreload = false;
		FreeplayState.clearedForFreeplay = false;
		MusicBeatState.switchState(new FreeplayState());
	}

	var freeplayMode:Bool = false;
	var freeplaySkipRequested:Bool = false;
	var freeplayQueue:Array<{filePath:String, key:String, cacheKey:String, bytes:haxe.io.Bytes, isAsset:Bool, label:String}> = [];
	var freeplayQueueMutex:Mutex = new Mutex();
	var freeplayThreadDone:Bool = false;
	var freeplayHintText:FlxText = null;
	var freeplayElapsed:Float = 0;
	
	var target:FlxState = null;
	var stopMusic:Bool = false;
	var dontUpdate:Bool = false;

	var barGroup:FlxSpriteGroup;
	var barBack:FlxSprite;
	var bar:FlxSprite;
	var barWidth:Int = 0;
	var intendedPercent:Float = 0;
	var curPercent:Float = 0;
	var stateChangeDelay:Float = 0;

	var modernMode:Bool = true;
	var usingDefaultVisuals:Bool = false;
	var loadSpinIcon:FlxSprite;
	var loadBarKnob:FlxSprite;
	var uliBgScrim:FlxSprite;
	var uliBarTrack:FlxSprite;
	var uliBarFill:FlxSprite;
	var uliBarShimmer:FlxSprite;
	var uliBarGlow:FlxSprite;
	var uliBarParticles:Array<FlxSprite> = null;
	var _partVx:Array<Float> = null;
	var _partVy:Array<Float> = null;
	var _partLife:Array<Float> = null;
	var _partMaxLife:Array<Float> = null;
	var _partScale:Array<Float> = null;
	var _partSpawnAccum:Float = 0.0;
	var _partCursor:Int = 0;
	var uliExitCurtain:FlxSprite;
	var _exitCurtainActive:Bool = false;
	var _exitCurtainDone:Bool = false;
	var _exitCurtainFrames:Int = 0;
	static var _pendingDefaultExitFade:Bool = false;
	public static function consumeDefaultExitFade():Bool
	{
		var v:Bool = _pendingDefaultExitFade;
		_pendingDefaultExitFade = false;
		return v;
	}
	var uliMicStand:FlxSprite;
	var uliRunner:FlxSprite;
	var uliBarW:Int = 0;
	var uliBarH:Int = 14;
	var _runnerBaseY:Float = 0.0;
	var _runnerTime:Float = 0.0;
	var _lastVisualStamp:Float = 0.0;
	var _shimmerPos:Float = 0.0;
	var _readyGraceTime:Float = 0.0;
	static var _runnerToggleInit:Bool = false;
	static var _nextRunnerIsGf:Bool = false;
	var loadPercentText:FlxText;
	var loadDetailText:FlxText;
	var loadHeaderText:FlxText;
	var loadTipText:FlxText;
	var cancelLoadBtn:flixel.group.FlxSpriteGroup;
	var _cancelShadow:FlxSprite;
	var _cancelBgNormal:FlxSprite;
	var _cancelBgHover:FlxSprite;
	var _cancelHoverAlpha:Float = 0.0;
	var _cancelWasHover:Bool = false;
	var cancelLoadIcon:FlxSprite;
	var cancelLoadHint:FlxText;
	static inline final CANCEL_SHADOW_PAD:Int = 16;
	var _cancelTriggered:Bool = false;
	var _cancelConfirmOpen:Bool = false;
	var _loadingBgSprite:FlxSprite = null;
	var _loadingOverlaySprites:Array<FlxSprite> = [];
	var _loadingAmbientSprite:FlxSprite = null;
	var _loadingBlackFloor:FlxSprite = null;
	var _loadingBgCacheKey:String = null;
	static var lastLoadedAsset:String = 'Preparing...';

	function hasModCustomLoadScreen():Bool
	{
		#if (MODS_ALLOWED && sys)
		if (Mods.currentModDirectory != null && Mods.currentModDirectory.trim().length > 0)
		{
			for (ext in ['png', 'jpg', 'jpeg'])
			{
				var modImg:String = Paths.modFolders('images/menuExtend/LoadingState/loadScreen.$ext');
				if (FileSystem.exists(modImg))
					return true;
			}
		}
		#end
		return false;
	}

	function resolveCodenameLoadScreen():Null<{bitmap:BitmapData, name:String}>
	{
		if (!backend.CNECompact.hasPendingSong()) return null;
		var modDir:String = backend.CNECompact.activeMod;
		if (modDir != null && modDir.length > 0)
			backend.CNECompact.ensureModMounted(modDir);
		backend.CNECompact.CnePaths.init();

		var cneMeta = backend.CNECompact.pendingChart.meta;
		var rawName:String = (cneMeta != null && cneMeta.name != null) ? cneMeta.name.trim() : '';
		var dispName:String = (cneMeta != null && cneMeta.displayName != null) ? cneMeta.displayName.trim() : '';
		var rawNorm = rawName.toLowerCase();
		var dispNorm = dispName.toLowerCase();
		var rawSlug = Paths.formatToSongPath(rawName);
		var dispSlug = Paths.formatToSongPath(dispName);

		var screenName:String = null;
		if (cneMeta != null)
		{
			var metaScreen:Dynamic = Reflect.field(cneMeta, 'loadingScreen');
			if (metaScreen == null && cneMeta.customValues != null)
				metaScreen = Reflect.field(cneMeta.customValues, 'loadingScreen');
			if (metaScreen != null)
			{
				var s:String = Std.string(metaScreen).trim();
				if (s.length > 0) screenName = s;
			}
		}

		// scan mounted Codename data/freeplaySongs.json
		if (screenName == null && backend.CNECompact.CneAssets.exists('data/freeplaySongs.json'))
		{
			try
			{
				var parsed:Dynamic = Json.parse(backend.CNECompact.CneAssets.getText('data/freeplaySongs.json'));
				var cats:Array<Dynamic> = (parsed != null && parsed.categories != null && Std.isOfType(parsed.categories, Array))
					? cast parsed.categories : null;
				if (cats != null)
				{
					for (cat in cats)
					{
						if (cat == null || cat.songs == null || !Std.isOfType(cat.songs, Array)) continue;
						var songsArr:Array<Dynamic> = cast cat.songs;
						for (song in songsArr)
						{
							if (song == null || song.name == null) continue;
							var sName = Std.string(song.name).trim();
							var sLow = sName.toLowerCase();
							var sSlug = Paths.formatToSongPath(sName);
							var matched = (rawNorm.length > 0 && (sLow == rawNorm || sSlug == rawSlug))
								|| (dispNorm.length > 0 && (sLow == dispNorm || sSlug == dispSlug));
							if (!matched) continue;

							var ls:Dynamic = Reflect.field(song, 'loadingScreen');
							if (ls != null)
							{
								var lsStr:String = Std.string(ls).trim();
								if (lsStr.length > 0)
								{
									screenName = lsStr;
									break;
								}
							}
						}
						if (screenName != null) break;
					}
				}
			}
			catch (_:Dynamic) {}
		}

		var candidates:Array<String> = [];
		if (screenName != null && screenName.length > 0)
			candidates.push(screenName);
		if (rawName.length > 0 && !candidates.contains(rawName))
			candidates.push(rawName);
		if (!candidates.contains('default'))
			candidates.push('default');

		for (key in candidates)
		{
			var cleanKey:String = key.startsWith('loading/') ? key : ('loading/' + key);
			var assetId:String = backend.CNECompact.CnePaths.image(cleanKey, null, false);
			if (assetId != null && backend.CNECompact.CneAssets.exists(assetId))
			{
				var bmp:BitmapData = backend.CNECompact.CneAssets.getBitmapData(assetId, false);
				if (bmp != null)
					return {bitmap: bmp, name: key};
			}
		}
		return null;
	}

	function resolveLoadingFont(preferBold:Bool = true):String
	{
		if (preferBold)
		{
			var boldFont = Paths.font('loadScreenBold.ttf');
			if (OpenFlAssets.exists(boldFont) #if sys || FileSystem.exists(boldFont) #end)
				return boldFont;
		}
		return Paths.font('loadScreen.ttf');
	}

	function createVerticalScrimBitmap():BitmapData
	{
		var h = 180;
		var bmp = new BitmapData(1, h, true, 0x00000000);
		for (y in 0...h)
		{
			var t = y / (h - 1);
			var a = Std.int(Math.round(108 + 86 * Math.pow(t, 1.35)));
			if (a > 255) a = 255;
			bmp.setPixel32(0, y, (a << 24) | 0x060810);
		}
		return bmp;
	}

	function createCapsuleTrackBitmap(w:Int, h:Int):BitmapData
	{
		var bmp = new BitmapData(w, h, true, 0x00000000);
		var shape = new openfl.display.Shape();
		var g = shape.graphics;
		g.beginFill(0x0A0E18, 0.78);
		g.lineStyle(1.5, 0xFFFFFF, 0.24);
		g.drawRoundRect(0.75, 0.75, w - 1.5, h - 1.5, h, h);
		g.endFill();
		bmp.draw(shape);
		return bmp;
	}

	function createCapsuleFillBitmap(w:Int, h:Int):BitmapData
	{
		var bmp = new BitmapData(w, h, true, 0x00000000);
		var shape = new openfl.display.Shape();
		var mat = new openfl.geom.Matrix();
		mat.createGradientBox(w, h, 0, 0, 0);
		var g = shape.graphics;
		g.beginGradientFill(openfl.display.GradientType.LINEAR, [0x46B8FF, 0x9CE2FF, 0xFFFFFF], [0.96, 0.98, 1.0], [0, 170, 255], mat);
		g.drawRoundRect(0, 0, w, h, h, h);
		g.endFill();
		bmp.draw(shape);
		return bmp;
	}

	function createBarGlowBitmap(h:Int):BitmapData
	{
		var w = 44;
		var gh:Int = h + 12;
		var bmp = new BitmapData(w, gh, true, 0x00000000);
		var shape = new openfl.display.Shape();
		var mat = new openfl.geom.Matrix();
		mat.createGradientBox(w, gh, 0, 0, 0);
		var g = shape.graphics;
		g.beginGradientFill(openfl.display.GradientType.RADIAL, [0xFFFFFF, 0x7AD8FF, 0x46B8FF], [0.75, 0.35, 0.0], [0, 120, 255], mat);
		g.drawEllipse(0, 0, w, gh);
		g.endFill();
		bmp.draw(shape);
		return bmp;
	}

	function createBarShimmerBitmap(h:Int):BitmapData
	{
		var w = 150;
		var bmp = new BitmapData(w, h, true, 0x00000000);
		var shape = new openfl.display.Shape();
		var mat = new openfl.geom.Matrix();
		mat.createGradientBox(w, h, 0, 0, 0);
		var g = shape.graphics;
		g.beginGradientFill(openfl.display.GradientType.LINEAR, [0xFFFFFF, 0xFFFFFF, 0xFFFFFF], [0.0, 0.55, 0.0], [0, 128, 255], mat);
		g.drawRoundRect(0, 0, w, h, h, h);
		g.endFill();
		bmp.draw(shape);
		return bmp;
	}

	function createSparkParticleBitmap():BitmapData
	{
		var sz = 8;
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var shape = new openfl.display.Shape();
		var mat = new openfl.geom.Matrix();
		mat.createGradientBox(sz, sz, 0, 0, 0);
		var g = shape.graphics;
		g.beginGradientFill(openfl.display.GradientType.RADIAL, [0xFFFFFF, 0xA8E8FF, 0x46B8FF], [1.0, 0.55, 0.0], [0, 125, 255], mat);
		g.drawCircle(sz * 0.5, sz * 0.5, sz * 0.5);
		g.endFill();
		bmp.draw(shape);
		return bmp;
	}

	#if HSCRIPT_ALLOWED
	var hscript:HScript;
	#end
	override function create()
	{
		_startedOnlineMatch = online.OnlineManager.isInMatch();
		if (silentNonIntrusive)
		{
			FlxTransitionableState.skipNextTransIn = true;
			FlxTransitionableState.skipNextTransOut = true;
			persistentUpdate = true;
			super.create();
			return;
		}
		freeplayMode = isFreeplayPreload;
		isFreeplayPreload = false;
		if (freeplayMode)
		{
			Paths.clearStoredMemory();
			Paths.clearUnusedMemory(true);
			FreeplayState.clearedForFreeplay = true;
		}
		persistentUpdate = true;
		modernMode = true;
		barGroup = new FlxSpriteGroup();
		add(barGroup);

		var barHeight = 10;
		barBack = new FlxSprite(0, FlxG.height - barHeight).makeGraphic(1, 1, FlxColor.BLACK);
		barBack.scale.set(FlxG.width, barHeight);
		barBack.updateHitbox();
		barBack.alpha = 0.45;
		barGroup.add(barBack);

		bar = new FlxSprite(0, FlxG.height - barHeight).makeGraphic(1, 1, FlxColor.WHITE);
		bar.scale.set(0, barHeight);
		bar.alpha = 0.75;
		bar.updateHitbox();
		barGroup.add(bar);
		barWidth = FlxG.width;

		loadBarKnob = new FlxSprite(0, FlxG.height - barHeight).makeGraphic(28, barHeight, FlxColor.WHITE);
		loadBarKnob.antialiasing = ClientPrefs.data.antialiasing;
		barGroup.add(loadBarKnob);

		#if HSCRIPT_ALLOWED
		if(Mods.currentModDirectory != null && Mods.currentModDirectory.trim().length > 0)
		{
			var scriptPath:String = Paths.modFolders('data/LoadingScreen.hx');
			if (!FileSystem.exists(scriptPath))
				scriptPath = Paths.modFolders('data/LoadingScreen.hxc');
			if (!FileSystem.exists(scriptPath))
				scriptPath = 'mods/${Mods.currentModDirectory}/data/LoadingScreen.hx'; //mods/My-Mod/data/LoadingScreen.hx
			if(FileSystem.exists(scriptPath))
			{
				try
				{
					hscript = new HScript(null, scriptPath);
					hscript.set('getLoaded', function() return loaded);
					hscript.set('getLoadMax', function() return loadMax);
					hscript.set('barBack', barBack);
					hscript.set('bar', bar);
	
					if(hscript.exists('onCreate'))
					{
						hscript.call('onCreate');
						collectScriptLoadingBg();
						trace('initialized hscript interp successfully: $scriptPath');
						return super.create();
					}
					else
					{
						trace('"$scriptPath" contains no \"onCreate" function, stopping script.');
					}
				}
				catch(e:IrisError)
				{
					var pos:HScriptInfos = cast {fileName: scriptPath, showLine: false};
					Iris.error(Printer.errorToString(e, false), pos);
					var hscript:HScript = cast (Iris.instances.get(scriptPath), HScript);
				}
				if(hscript != null) hscript.destroy();
				hscript = null;
			}
		}
		#end

		if (modernMode)
		{
			var isCodenameSong = Std.isOfType(target, states.PlayState) && backend.CNECompact.hasPendingSong();
			var hasPsychCustom:Bool = hasModCustomLoadScreen();
			var cneLoad = (isCodenameSong && !hasPsychCustom) ? resolveCodenameLoadScreen() : null;
			usingDefaultVisuals = !hasPsychCustom && (cneLoad == null);

			var blackFloor = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
			blackFloor.scale.set(FlxG.width, FlxG.height);
			blackFloor.updateHitbox();
			addBehindBar(blackFloor);
			_loadingBlackFloor = blackFloor;

			var bg = new FlxSprite();
			var bgCacheKey = 'loading_loadScreen';
			if (cneLoad != null && cneLoad.bitmap != null)
			{
				bg.loadGraphic(cneLoad.bitmap);
				bgCacheKey = 'cne_loading_' + cneLoad.name;
			}
			else
			{
				bg.loadGraphic(Paths.image('menuExtend/LoadingState/loadScreen'));
			}
			bg.antialiasing = ClientPrefs.data.antialiasing;
			_loadingAmbientSprite = backend.WidescreenUtil.fitWithAmbientBlur(bg, function(amb) addBehindBar(amb), bgCacheKey);
			addBehindBar(bg);
			_loadingBgSprite = bg;
			_loadingBgCacheKey = bgCacheKey;

			var cneMeta = isCodenameSong ? backend.CNECompact.pendingChart.meta : null;
			var songLabel:String = isCodenameSong
				? (cneMeta != null && cneMeta.displayName != null && cneMeta.displayName.length > 0 ? cneMeta.displayName : (cneMeta != null && cneMeta.name != null ? cneMeta.name : 'Codename Song'))
				: ((PlayState.SONG != null) ? PlayState.SONG.song : Language.getPhrase('loading_game_assets', 'Game Assets'));
			var diffLabel:String = isCodenameSong
				? (backend.CNECompact.difficulty != null ? backend.CNECompact.difficulty : '')
				: ((PlayState.SONG != null) ? Difficulty.getString() : '');

			if (usingDefaultVisuals)
			{
				// Darken default loading background with subtle top-to-bottom scrim for high contrast
				uliBgScrim = new FlxSprite(0, 0);
				uliBgScrim.pixels = createVerticalScrimBitmap();
				uliBgScrim.setGraphicSize(FlxG.width, FlxG.height);
				uliBgScrim.updateHitbox();
				addBehindBar(uliBgScrim);

				// Replace legacy flat strip with smooth rounded glowing capsule bar
				barBack.visible = false;
				bar.visible = false;
				loadBarKnob.visible = false;

				uliBarW = FlxG.width - 64;
				uliBarH = 14;
				var barX:Float = 32;
				var barY:Float = FlxG.height - 34;

				uliBarTrack = new FlxSprite(barX, barY);
				uliBarTrack.pixels = createCapsuleTrackBitmap(uliBarW, uliBarH);
				uliBarTrack.antialiasing = ClientPrefs.data.antialiasing;
				barGroup.add(uliBarTrack);

				uliBarFill = new FlxSprite(barX, barY);
				uliBarFill.pixels = createCapsuleFillBitmap(uliBarW, uliBarH);
				uliBarFill.antialiasing = ClientPrefs.data.antialiasing;
				uliBarFill.clipRect = new flixel.math.FlxRect(0, 0, 0, uliBarH);
				uliBarFill.visible = false;
				barGroup.add(uliBarFill);

				uliBarShimmer = new FlxSprite(barX, barY);
				uliBarShimmer.pixels = createBarShimmerBitmap(uliBarH);
				uliBarShimmer.antialiasing = ClientPrefs.data.antialiasing;
				uliBarShimmer.blend = ADD;
				uliBarShimmer.clipRect = new flixel.math.FlxRect(0, 0, 0, uliBarH);
				uliBarShimmer.visible = false;
				barGroup.add(uliBarShimmer);

				uliBarGlow = new FlxSprite(barX, barY - 6);
				uliBarGlow.pixels = createBarGlowBitmap(uliBarH);
				uliBarGlow.antialiasing = ClientPrefs.data.antialiasing;
				uliBarGlow.blend = ADD;
				uliBarGlow.visible = false;
				barGroup.add(uliBarGlow);

				var sparkBaseBmp:BitmapData = createSparkParticleBitmap();
				var partCount = 14;
				uliBarParticles = [];
				_partVx = [];
				_partVy = [];
				_partLife = [];
				_partMaxLife = [];
				_partScale = [];
				for (_ in 0...partCount)
				{
					var p = new FlxSprite(-100, -100);
					p.pixels = sparkBaseBmp.clone();
					p.antialiasing = ClientPrefs.data.antialiasing;
					p.blend = ADD;
					p.visible = false;
					barGroup.add(p);
					uliBarParticles.push(p);
					_partVx.push(0.0);
					_partVy.push(0.0);
					_partLife.push(0.0);
					_partMaxLife.push(0.0);
					_partScale.push(1.0);
				}
				sparkBaseBmp.dispose();

				_lastVisualStamp = haxe.Timer.stamp();
				_shimmerPos = -150.0;
				_readyGraceTime = 0.0;
				_partSpawnAccum = 0.0;
				_partCursor = 0;
				_exitCurtainActive = false;
				_exitCurtainDone = false;
				_exitCurtainFrames = 0;

				// Custom Uli Engine animated BF/GF runner + horizontal mic stand (bottom-right with clean margin)
				var runnerRightBound:Float = FlxG.width - 28;
				var runnerAtlas = Paths.getSparrowAtlas('menuExtend/LoadingState/uliLoadRunner');
				if (runnerAtlas != null)
				{
					if (!_runnerToggleInit)
					{
						_runnerToggleInit = true;
						_nextRunnerIsGf = FlxG.random.bool(50);
					}
					var useGf:Bool = _nextRunnerIsGf;
					_nextRunnerIsGf = !_nextRunnerIsGf;

					uliMicStand = new FlxSprite();
					uliMicStand.frames = runnerAtlas;
					uliMicStand.animation.addByPrefix('stand', 'uli_mic_stand', 1, false);
					uliMicStand.animation.play('stand');
					uliMicStand.antialiasing = ClientPrefs.data.antialiasing;
					uliMicStand.updateHitbox();
					uliMicStand.x = FlxG.width - uliMicStand.width - 36;
					uliMicStand.y = barY - uliMicStand.height - 14;

					uliRunner = new FlxSprite();
					uliRunner.frames = runnerAtlas;
					var runPrefix = useGf ? 'uli_gf_run' : 'uli_bf_run';
					uliRunner.animation.addByPrefix('run', runPrefix, 14, true);
					uliRunner.animation.play('run', true);
					uliRunner.antialiasing = ClientPrefs.data.antialiasing;
					uliRunner.updateHitbox();
					uliRunner.x = uliMicStand.x + (useGf ? 44 : 26);
					_runnerBaseY = uliMicStand.y + (useGf ? 39 : 36) - uliRunner.height;
					uliRunner.y = _runnerBaseY;

					runnerRightBound = uliMicStand.x - 18;
				}

				var boldFont:String = resolveLoadingFont(true);
				var pctW:Float = 178;
				var pctX:Float = runnerRightBound - pctW;
				var leftMaxW = Math.max(320, pctX - 48);

				loadHeaderText = new FlxText(28, 16, FlxG.width - 178, Language.getPhrase('loading_now_loading', 'NOW LOADING: {1}', [songLabel]) + (diffLabel.length > 0 ? ' [$diffLabel]' : ''), 25);
				loadHeaderText.setFormat(boldFont, 25, FlxColor.WHITE, LEFT, OUTLINE_FAST, 0xE6000000);
				loadHeaderText.borderSize = 2.5;
				loadHeaderText.antialiasing = ClientPrefs.data.antialiasing;
				addBehindBar(loadHeaderText);

				loadPercentText = new FlxText(pctX, barY - 46, pctW, '0.00%', 28);
				loadPercentText.setFormat(boldFont, 28, FlxColor.WHITE, RIGHT, OUTLINE_FAST, 0xE6000000);
				loadPercentText.borderSize = 2.5;
				loadPercentText.antialiasing = ClientPrefs.data.antialiasing;
				loadPercentText.drawFrame(true);
				loadPercentText.y = barY - 12 - loadPercentText.height;
				addBehindBar(loadPercentText);

				loadTipText = new FlxText(32, barY - 38, leftMaxW, '', 17);
				loadTipText.setFormat(boldFont, 17, 0xFFF2F6FF, LEFT, OUTLINE_FAST, 0xE6000000);
				loadTipText.borderSize = 2;
				loadTipText.antialiasing = ClientPrefs.data.antialiasing;
				loadTipText.text = Language.getPhrase('loading_tip_prefix', 'Tip: ') + backend.LoadingTips.getRandomTip();
				loadTipText.drawFrame(true);
				loadTipText.y = barY - 12 - loadTipText.height;
				addBehindBar(loadTipText);

				loadDetailText = new FlxText(32, loadTipText.y - 28, leftMaxW, Language.getPhrase('loading_preparing', 'Preparing assets...'), 18);
				loadDetailText.setFormat(boldFont, 18, 0xFFAEE0FF, LEFT, OUTLINE_FAST, 0xE6000000);
				loadDetailText.borderSize = 2;
				loadDetailText.antialiasing = ClientPrefs.data.antialiasing;
				loadDetailText.drawFrame(true);
				loadDetailText.y = loadTipText.y - 6 - loadDetailText.height;
				addBehindBar(loadDetailText);
			}
			else
			{
				// Active mod provides a custom loadScreen image: preserve original layout untouched
				loadHeaderText = new FlxText(16, 14, FlxG.width - 150, Language.getPhrase('loading_now_loading', 'NOW LOADING: {1}', [songLabel]) + (diffLabel.length > 0 ? ' [$diffLabel]' : ''), 22);
				loadHeaderText.setFormat(Paths.font('loadScreen.ttf'), 22, FlxColor.WHITE, LEFT, OUTLINE_FAST, FlxColor.BLACK);
				loadHeaderText.borderSize = 2;
				loadHeaderText.antialiasing = ClientPrefs.data.antialiasing;
				addBehindBar(loadHeaderText);

				loadPercentText = new FlxText(FlxG.width - 220, FlxG.height - 46, 206, '0.00%', 26);
				loadPercentText.setFormat(Paths.font('loadScreen.ttf'), 26, FlxColor.WHITE, RIGHT, OUTLINE_FAST, FlxColor.BLACK);
				loadPercentText.borderSize = 2;
				loadPercentText.antialiasing = ClientPrefs.data.antialiasing;
				addBehindBar(loadPercentText);

				loadDetailText = new FlxText(14, FlxG.height - 72, FlxG.width - 240, Language.getPhrase('loading_preparing', 'Preparing assets...'), 18);
				loadDetailText.setFormat(Paths.font('loadScreen.ttf'), 18, 0xFFD0E8FF, LEFT, OUTLINE_FAST, FlxColor.BLACK);
				loadDetailText.borderSize = 1.5;
				loadDetailText.antialiasing = ClientPrefs.data.antialiasing;
				addBehindBar(loadDetailText);

				loadTipText = new FlxText(14, FlxG.height - 42, FlxG.width - 240, '', 20);
				loadTipText.setFormat(Paths.font('loadScreen.ttf'), 20, FlxColor.WHITE, LEFT, OUTLINE_FAST, FlxColor.BLACK);
				loadTipText.borderSize = 1.5;
				loadTipText.antialiasing = ClientPrefs.data.antialiasing;
				loadTipText.text = Language.getPhrase('loading_tip_prefix', 'Tip: ') + backend.LoadingTips.getRandomTip();
				addBehindBar(loadTipText);
			}

			FlxG.camera.fade(FlxColor.BLACK, 0.2, true);
		}
		buildCancelLoadButton();
		if (modernMode && usingDefaultVisuals)
		{
			uliExitCurtain = new FlxSprite(0, 0).makeGraphic(1, 1, FlxColor.BLACK);
			uliExitCurtain.scale.set(FlxG.width, FlxG.height);
			uliExitCurtain.updateHitbox();
			uliExitCurtain.alpha = 0;
			uliExitCurtain.visible = false;
			add(uliExitCurtain);
			if (uliMicStand != null) add(uliMicStand);
			if (uliRunner != null) add(uliRunner);
		}
		super.create();
		resetLoadingPerfTelemetry();

		if (freeplayMode)
		{
			startFreeplayPreload();
			return;
		}

		if (stateChangeDelay <= 0 && checkLoaded())
		{
			dontUpdate = true;
			onLoad();
		}
	}

	function startFreeplayPreload()
	{
		if (modernMode && loadHeaderText != null)
			loadHeaderText.text = Language.getPhrase('loading_freeplay_header', 'NOW LOADING: FREEPLAY');

		var hintX:Float = usingDefaultVisuals ? 32 : 14;
		var hintY:Float = usingDefaultVisuals ? (FlxG.height - 132) : (FlxG.height - (modernMode ? 100 : 120));
		var hintFont:String = usingDefaultVisuals ? resolveLoadingFont(true) : Paths.font(modernMode ? 'loadScreen.ttf' : 'vcr.ttf');
		freeplayHintText = new FlxText(hintX, hintY, FlxG.width - hintX * 2,
			Language.getPhrase('loading_freeplay_hint', 'Presiona ENTER o toca la pantalla para modo asíncrono'), 17);
		freeplayHintText.setFormat(hintFont, 17, FlxColor.YELLOW, modernMode ? LEFT : CENTER, OUTLINE_FAST, FlxColor.BLACK);
		freeplayHintText.borderSize = 2;
		freeplayHintText.antialiasing = ClientPrefs.data.antialiasing;
		addBehindBar(freeplayHintText);

		#if MODS_ALLOWED
		Mods.pushGlobalMods();
		#end
		backend.WeekData.reloadWeekFiles(false);

		var tasks:Array<{filePath:String, key:String, cacheKey:String, label:String}> = [];
		var seenKeys:Map<String, Bool> = new Map();

		for (i in 0...backend.WeekData.weeksList.length)
		{
			var weekName:String = backend.WeekData.weeksList[i];
			var leWeek:backend.WeekData = backend.WeekData.weeksLoaded.get(weekName);
			if (leWeek == null) continue;
			if (FreeplayState.currentCategory != null && leWeek.category != FreeplayState.currentCategory) continue;
			if (!FreeplayState.matchesModFilter(leWeek, FreeplayState.currentModFilter)) continue;

			backend.WeekData.setDirectoryFromWeek(leWeek);
			var folder:String = Mods.currentModDirectory != null ? Mods.currentModDirectory : '';

			for (song in leWeek.songs)
			{
				var iconChar = Std.string(song[1]);
				if (iconChar == null || iconChar.length == 0) continue;

				var relIcon:String = Paths.fileExists('images/icons/' + iconChar + '.png', IMAGE)
					? ('images/icons/' + iconChar)
					: ('images/icons/icon-' + iconChar);
				var key = Language.getFileTranslation(relIcon) + '.png';
				var cacheKey:String = (folder.length > 0 && key.startsWith('images/icons/')) ? '$folder::$key' : key;
				if (seenKeys.exists(cacheKey)) continue;
				if (Paths.isGraphicValid(Paths.currentTrackedAssets.get(cacheKey)))
				{
					if (!Paths.localTrackedAssets.contains(cacheKey))
						Paths.localTrackedAssets.push(cacheKey);
					seenKeys.set(cacheKey, true);
					continue;
				}

				var filePath:String = Paths.getPath(key, IMAGE, null, true);
				if (!FileSystem.exists(filePath) && !OpenFlAssets.exists(filePath, IMAGE))
				{
					key = Language.getFileTranslation('images/icons/icon-face') + '.png';
					cacheKey = (folder.length > 0 && key.startsWith('images/icons/')) ? '$folder::$key' : key;
					if (seenKeys.exists(cacheKey)) continue;
					if (Paths.isGraphicValid(Paths.currentTrackedAssets.get(cacheKey)))
					{
						if (!Paths.localTrackedAssets.contains(cacheKey))
							Paths.localTrackedAssets.push(cacheKey);
						seenKeys.set(cacheKey, true);
						continue;
					}
					filePath = Paths.getPath(key, IMAGE, null, true);
				}

				seenKeys.set(cacheKey, true);
				tasks.push({filePath: filePath, key: key, cacheKey: cacheKey, label: iconChar});
			}
		}
		Mods.loadTopMod();

		loaded = 0;
		loadMax = tasks.length;
		initialThreadCompleted = true;

		if (loadMax == 0)
		{
			freeplayThreadDone = true;
			return;
		}

		Thread.create(function()
		{
			for (t in tasks)
			{
				if (freeplaySkipRequested) break;
				while (!freeplaySkipRequested)
				{
					freeplayQueueMutex.acquire();
					var qLen:Int = freeplayQueue.length;
					freeplayQueueMutex.release();
					if (qLen < 48) break;
					Sys.sleep(0.002);
				}
				if (freeplaySkipRequested) break;

				var bytes:haxe.io.Bytes = null;
				var isAsset = false;
				try
				{
					#if sys
					if (FileSystem.exists(t.filePath))
						bytes = sys.io.File.getBytes(t.filePath);
					else
					#end
					if (OpenFlAssets.exists(t.filePath, IMAGE))
						isAsset = true;
				}
				catch (_:Dynamic)
				{
					bytes = null;
				}

				if (freeplaySkipRequested)
				{
					bytes = null;
					break;
				}

				freeplayQueueMutex.acquire();
				freeplayQueue.push({filePath: t.filePath, key: t.key, cacheKey: t.cacheKey, bytes: bytes, isAsset: isAsset, label: t.label});
				freeplayQueueMutex.release();
			}
			freeplayThreadDone = true;
		});
	}

	function buildCancelLoadButton()
	{
		#if !android
		FlxG.mouse.visible = true;
		#end
		var isMob:Bool = #if mobile true #else false #end;
		var btnW:Int = isMob ? 116 : 164;
		var btnH:Int = isMob ? 40 : 42;
		var bx:Float = FlxG.width - btnW - 18;
		var by:Float = 14;

		// Soft multi-pass drop shadow behind the pill so it stays legible over bright or moving backgrounds
		var shW:Int = btnW + CANCEL_SHADOW_PAD * 2;
		var shH:Int = btnH + CANCEL_SHADOW_PAD * 2;
		var shBmp = new openfl.display.BitmapData(shW, shH, true, 0x00000000);
		var shShape = new openfl.display.Shape();
		var sg = shShape.graphics;
		for (layer in 0...6)
		{
			var sp:Float = (5 - layer) * 2.2;
			var a:Float = 0.05 + layer * 0.045;
			sg.beginFill(0x02040A, a);
			sg.drawRoundRect(CANCEL_SHADOW_PAD - sp, CANCEL_SHADOW_PAD + 3.0 - sp * 0.7, btnW + sp * 2.0, btnH + sp * 1.5, btnH + sp * 1.5, btnH + sp * 1.5);
			sg.endFill();
		}
		shBmp.draw(shShape, null, null, null, null, true);
		_cancelShadow = new FlxSprite(bx - CANCEL_SHADOW_PAD, by - CANCEL_SHADOW_PAD);
		_cancelShadow.loadGraphic(shBmp, false, 0, 0, true);
		try { shBmp.dispose(); } catch (_:Dynamic) {}
		_cancelShadow.antialiasing = true;
		_cancelShadow.scrollFactor.set();
		add(_cancelShadow);

		cancelLoadBtn = new flixel.group.FlxSpriteGroup(bx, by);
		cancelLoadBtn.scrollFactor.set();

		// High-contrast translucent dark glass (opaque enough to read cleanly over any loading screen)
		var normBmp = online.OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, btnW, btnH, btnH * 0.5, 0xD6121620, 0x7AFFFFFF, 1.2, 0.14);
		_cancelBgNormal = new FlxSprite(0, 0);
		_cancelBgNormal.loadGraphic(normBmp, false, 0, 0, true);
		try { normBmp.dispose(); } catch (_:Dynamic) {}
		_cancelBgNormal.antialiasing = true;
		cancelLoadBtn.add(_cancelBgNormal);

		var hovBmp = online.OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, btnW, btnH, btnH * 0.5, 0xE63D1921, 0xB8FF8A94, 1.25, 0.18);
		_cancelBgHover = new FlxSprite(0, 0);
		_cancelBgHover.loadGraphic(hovBmp, false, 0, 0, true);
		try { hovBmp.dispose(); } catch (_:Dynamic) {}
		_cancelBgHover.antialiasing = true;
		_cancelBgHover.alpha = 0;
		cancelLoadBtn.add(_cancelBgHover);

		// crisp 2x supersampled vector × icon
		var iconSz = 14;
		var xBmp = new openfl.display.BitmapData(iconSz * 2, iconSz * 2, true, 0x00000000);
		var xSh = new openfl.display.Shape();
		var xg = xSh.graphics;
		xg.lineStyle(3.4, 0xFFFFFFFF, 0.98, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
		xg.moveTo(5.5, 5.5);
		xg.lineTo(iconSz * 2 - 5.5, iconSz * 2 - 5.5);
		xg.moveTo(iconSz * 2 - 5.5, 5.5);
		xg.lineTo(5.5, iconSz * 2 - 5.5);
		xBmp.draw(xSh, null, null, null, null, true);
		cancelLoadIcon = new FlxSprite(isMob ? 18 : 22, (btnH - iconSz) * 0.5);
		cancelLoadIcon.loadGraphic(xBmp, false, 0, 0, true);
		try { xBmp.dispose(); } catch (_:Dynamic) {}
		cancelLoadIcon.setGraphicSize(iconSz, iconSz);
		cancelLoadIcon.updateHitbox();
		cancelLoadIcon.antialiasing = true;
		cancelLoadBtn.add(cancelLoadIcon);

		var label:String = Language.getPhrase('loading_cancel', 'Cancel');
		var labelTxt = new FlxText(isMob ? 38 : 44, (btnH - 21) * 0.5 - 1, isMob ? 64 : 62, label, 15);
		labelTxt.setFormat(Paths.font('loadScreenBold.ttf'), 15, 0xFFFFFFFF, LEFT);
		labelTxt.antialiasing = true;
		cancelLoadBtn.add(labelTxt);

		if (!isMob)
		{
			var keyW = 38;
			var keyH = 22;
			var keyX:Float = btnW - keyW - 14;
			var keyY:Float = (btnH - keyH) * 0.5;
			var keyBmp = new openfl.display.BitmapData(keyW, keyH, true, 0x00000000);
			var keySh = new openfl.display.Shape();
			var kg = keySh.graphics;
			kg.beginFill(0xFFFFFF, 0.18);
			kg.drawRoundRect(0.5, 0.5, keyW - 1, keyH - 1, 10, 10);
			kg.endFill();
			kg.lineStyle(1.0, 0xFFFFFF, 0.34);
			kg.drawRoundRect(0.5, 0.5, keyW - 1, keyH - 1, 10, 10);
			keyBmp.draw(keySh, null, null, null, null, true);
			var keyBg = new FlxSprite(keyX, keyY);
			keyBg.loadGraphic(keyBmp, false, 0, 0, true);
			try { keyBmp.dispose(); } catch (_:Dynamic) {}
			keyBg.antialiasing = true;
			cancelLoadBtn.add(keyBg);

			cancelLoadHint = new FlxText(keyX, keyY + 3, keyW, 'ESC', 10);
			cancelLoadHint.setFormat(Paths.font('loadScreen.ttf'), 10, 0xEAF0F8FF, CENTER);
			cancelLoadHint.antialiasing = true;
			cancelLoadBtn.add(cancelLoadHint);
		}

		add(cancelLoadBtn);
	}

	function requestCancelLoading()
	{
		if (transitioning || _cancelTriggered || _exitCurtainActive || _cancelConfirmOpen || subState != null) return;
		if (!online.OnlineManager.isInMatch())
		{
			cancelLoading();
			return;
		}
		if (_cancelBgHover != null) _cancelBgHover.alpha = 0;
		if (_cancelBgNormal != null) _cancelBgNormal.alpha = 1.0;
		_cancelHoverAlpha = 0.0;
		_cancelWasHover = false;
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
		Controls.suppressBack(0.22);
		_cancelConfirmOpen = true;
		openSubState(new online.substates.OnlineConfirmSubState(
			Language.getPhrase('loading_cancel_online_title', 'Cancel Match?'),
			Language.getPhrase('loading_cancel_online_body', 'The multiplayer match is still loading. If you leave now, you will return to the lobby and miss this song.'),
			Language.getPhrase('loading_cancel_online_confirm', 'Leave Match'),
			function(leave:Bool)
			{
				_cancelConfirmOpen = false;
				if (leave) cancelLoading();
			},
			Language.getPhrase('loading_cancel_online_stay', 'Keep Loading'),
			true
		));
	}

	function cancelLoading()
	{
		if (transitioning || _cancelTriggered || _exitCurtainActive) return;
		_pendingDefaultExitFade = false;
		_cancelTriggered = true;
		transitioning = true;
		dontUpdate = true;
		finishedLoading = true;
		freeplaySkipRequested = true;

		// invalidate active preload session so background threads abort without leaking RAM
		loadSessionId++;
		_disposeActiveUpload();
		_clearPendingNativeBitmaps();
		loaded = 0;
		loadMax = 0;
		decodedCount = 0;
		decodeTotal = 0;
		initialThreadCompleted = true;
		isIntrusive = false;
		mutex.acquire();
		requestedBitmapBytes.clear();
		pendingDecodedImages = 0;
		originalBitmapKeys.clear();
		codenameBitmapTargets.clear();
		pendingMainSounds = [];
		pendingMainShaders = [];
		_pendingXmlByCacheKey.clear();
		pendingMainAtlases = [];
		_queuedShaderNames.clear();
		_preExistingImageKeys.clear();
		_preExistingSoundKeys.clear();
		mutex.release();

		freeplayQueueMutex.acquire();
		freeplayQueue = [];
		freeplayQueueMutex.release();

		FlxG.sound.play(Paths.sound('cancelMenu'), 0.65);
		Controls.suppressBack(0.25);

		if (online.OnlineManager.isInMatch())
		{
			online.OnlineManager.exitMatchToLobby();
			if (online.OnlineManager.connected && online.OnlineManager.room != null)
				MusicBeatState.switchState(new online.states.OnlineRoomState());
			else
				MusicBeatState.switchState(new online.states.OnlineMenuState());
			return;
		}

		Paths.playMenuMusic();
		if (freeplayMode)
		{
			MusicBeatState.switchState(new MainMenuState());
		}
		else if (PlayState.isStoryMode)
		{
			PlayState.isStoryMode = false;
			MusicBeatState.switchState(new StoryMenuState());
		}
		else
		{
			MusicBeatState.switchState(new FreeplayState());
		}
	}

	function abortOnlineLoadingToLobby()
	{
		if (transitioning || _cancelTriggered) return;
		if (_cancelConfirmOpen || subState != null)
		{
			_cancelConfirmOpen = false;
			closeSubState();
		}
		_pendingDefaultExitFade = false;
		_cancelTriggered = true;
		transitioning = true;
		dontUpdate = true;
		finishedLoading = true;
		loadSessionId++;
		_disposeActiveUpload();
		_clearPendingNativeBitmaps();
		loaded = 0;
		loadMax = 0;
		decodedCount = 0;
		decodeTotal = 0;
		initialThreadCompleted = true;
		isIntrusive = false;
		mutex.acquire();
		requestedBitmapBytes.clear();
		pendingDecodedImages = 0;
		originalBitmapKeys.clear();
		codenameBitmapTargets.clear();
		pendingMainSounds = [];
		pendingMainShaders = [];
		_pendingXmlByCacheKey.clear();
		pendingMainAtlases = [];
		_queuedShaderNames.clear();
		_preExistingImageKeys.clear();
		_preExistingSoundKeys.clear();
		mutex.release();
		Paths.playMenuMusic();
		if (online.OnlineManager.connected && online.OnlineManager.room != null)
			MusicBeatState.switchState(new online.states.OnlineRoomState());
		else
			MusicBeatState.switchState(new online.states.OnlineMenuState());
	}

	function collectScriptLoadingBg()
	{
		_loadingOverlaySprites = [];
		for (m in members)
		{
			if (m == null || m == barGroup || !Std.isOfType(m, FlxSprite))
				continue;
			var spr:FlxSprite = cast m;
			if (spr.graphic == null || spr.frameWidth < 960 || spr.frameHeight < 540)
				continue;
			// skip 1x1 stretched solid backgrounds, but keep real scaled 16:9 artwork so it centers with ambient blur
			if (spr.frameWidth <= 16 || spr.frameHeight <= 16)
				continue;
			var alignedX = (Math.abs(spr.x) <= 8) || (Math.abs(spr.x - (FlxG.width - spr.width) * 0.5) <= 8);
			var alignedY = (Math.abs(spr.y) <= 8) || (Math.abs(spr.y - (FlxG.height - spr.height) * 0.5) <= 8);
			if (alignedX && alignedY)
			{
				if (_loadingBgSprite == null)
				{
					_loadingBgSprite = spr;
					_loadingBgCacheKey = 'hscript_loading_' + (spr.graphic.key != null ? spr.graphic.key : 'bg');
				}
				else
				{
					_loadingOverlaySprites.push(spr);
				}
			}
		}
		if (_loadingBgSprite != null)
		{
			if (_loadingBlackFloor == null)
			{
				_loadingBlackFloor = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
				var idx:Int = members.indexOf(_loadingBgSprite);
				insert(idx >= 0 ? idx : 0, _loadingBlackFloor);
			}
			refitLoadingWidescreen();
		}
	}

	function refitLoadingWidescreen()
	{
		if (_loadingBlackFloor != null)
		{
			_loadingBlackFloor.scale.set(FlxG.width, FlxG.height);
			_loadingBlackFloor.updateHitbox();
			_loadingBlackFloor.setPosition(0, 0);
		}
		var oldAmbient:FlxSprite = _loadingAmbientSprite;
		_loadingAmbientSprite = null;
		if (_loadingBgSprite != null && _loadingBgSprite.graphic != null)
		{
			_loadingAmbientSprite = backend.WidescreenUtil.fitWithAmbientBlur(_loadingBgSprite, function(amb) {
				var idx:Int = members.indexOf(_loadingBgSprite);
				insert(idx >= 0 ? idx : 0, amb);
			}, _loadingBgCacheKey);
		}
		if (oldAmbient != null)
		{
			remove(oldAmbient, true);
			oldAmbient.destroy();
		}
		for (ov in _loadingOverlaySprites)
		{
			if (ov != null && ov.graphic != null && ov.frameWidth > 0 && ov.frameHeight > 0)
			{
				var containScale = Math.min(FlxG.width / ov.frameWidth, FlxG.height / ov.frameHeight);
				ov.scale.set(containScale, containScale);
				ov.updateHitbox();
				ov.screenCenter();
			}
		}
	}

	override public function onResize(Width:Int, Height:Int)
	{
		super.onResize(Width, Height);
		refitLoadingWidescreen();
		if (uliBgScrim != null)
		{
			uliBgScrim.setGraphicSize(FlxG.width, FlxG.height);
			uliBgScrim.updateHitbox();
			uliBgScrim.setPosition(0, 0);
		}
		if (uliExitCurtain != null)
		{
			uliExitCurtain.scale.set(FlxG.width, FlxG.height);
			uliExitCurtain.updateHitbox();
			uliExitCurtain.setPosition(0, 0);
		}
		if (cancelLoadBtn != null)
		{
			var bx:Float = FlxG.width - cancelLoadBtn.width - 18;
			cancelLoadBtn.setPosition(bx, 14);
			if (_cancelShadow != null) _cancelShadow.setPosition(bx - CANCEL_SHADOW_PAD, 14 - CANCEL_SHADOW_PAD);
		}
		if (modernMode && usingDefaultVisuals)
		{
			uliBarW = FlxG.width - 64;
			var barX:Float = 32;
			var barY:Float = FlxG.height - 34;
			if (uliBarTrack != null)
			{
				uliBarTrack.setPosition(barX, barY);
				uliBarTrack.setGraphicSize(uliBarW, uliBarH);
				uliBarTrack.updateHitbox();
			}
			if (uliBarFill != null)
			{
				uliBarFill.setPosition(barX, barY);
				uliBarFill.setGraphicSize(uliBarW, uliBarH);
				uliBarFill.updateHitbox();
			}
			if (uliBarGlow != null)
			{
				uliBarGlow.setPosition(barX - 6, barY - 6);
				uliBarGlow.setGraphicSize(uliBarW + 12, uliBarH + 12);
				uliBarGlow.updateHitbox();
			}
			var runnerRightBound:Float = FlxG.width - 28;
			if (uliMicStand != null)
			{
				uliMicStand.x = FlxG.width - uliMicStand.width - 36;
				uliMicStand.y = barY - uliMicStand.height - 14;
				runnerRightBound = uliMicStand.x - 18;
				if (uliRunner != null)
				{
					uliRunner.x = uliMicStand.x + 35;
					_runnerBaseY = uliMicStand.y + 37 - uliRunner.height;
					uliRunner.y = _runnerBaseY;
				}
			}
			var pctX:Float = runnerRightBound - 178;
			var leftMaxW = Math.max(320, pctX - 48);
			if (loadHeaderText != null)
			{
				loadHeaderText.fieldWidth = FlxG.width - 178;
				loadHeaderText.setPosition(28, 16);
			}
			if (loadPercentText != null)
				loadPercentText.setPosition(pctX, barY - 12 - loadPercentText.height);
			if (loadTipText != null)
			{
				loadTipText.fieldWidth = leftMaxW;
				loadTipText.setPosition(32, barY - 12 - loadTipText.height);
			}
			if (loadDetailText != null && loadTipText != null)
			{
				loadDetailText.fieldWidth = leftMaxW;
				loadDetailText.setPosition(32, loadTipText.y - 6 - loadDetailText.height);
			}
			if (freeplayHintText != null)
			{
				freeplayHintText.fieldWidth = FlxG.width - 64;
				freeplayHintText.setPosition(32, FlxG.height - 132);
			}
		}
		else
		{
			if (barBack != null)
			{
				barBack.y = FlxG.height - 10;
				barBack.scale.set(FlxG.width, 10);
				barBack.updateHitbox();
			}
			if (bar != null)
			{
				barWidth = FlxG.width;
				bar.y = FlxG.height - 10;
			}
			if (loadBarKnob != null)
				loadBarKnob.y = FlxG.height - 10;
			if (loadHeaderText != null)
				loadHeaderText.fieldWidth = FlxG.width - 150;
			if (loadPercentText != null)
				loadPercentText.setPosition(FlxG.width - 220, FlxG.height - 46);
			if (loadDetailText != null)
			{
				loadDetailText.fieldWidth = FlxG.width - 240;
				loadDetailText.setPosition(14, FlxG.height - 72);
			}
			if (loadTipText != null)
			{
				loadTipText.fieldWidth = FlxG.width - 240;
				loadTipText.setPosition(14, FlxG.height - 42);
			}
			if (freeplayHintText != null)
			{
				freeplayHintText.fieldWidth = FlxG.width - 28;
				freeplayHintText.setPosition(14, FlxG.height - (modernMode ? 100 : 120));
			}
		}
	}

	function addBehindBar(obj:flixel.FlxBasic)
	{
		insert(members.indexOf(barGroup), obj);
	}

	var transitioning:Bool = false;
	var _startedOnlineMatch:Bool = false;
	var _readyFramesRendered:Int = 0;
	var _allAssetsReady:Bool = false;
	var _lastPercentStr:String = '';
	var _lastDetailStr:String = '';
	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (dontUpdate) return;
		if (_startedOnlineMatch && !online.OnlineManager.isInMatch())
		{
			abortOnlineLoadingToLobby();
			return;
		}

		if (silentNonIntrusive)
		{
			_silentElapsed += elapsed;
			if (_silentElapsed >= 0.35 && _silentHintTxt == null)
			{
				_silentHintTxt = new FlxText(FlxG.width - 210, FlxG.height - 38, 194, Language.getPhrase('loading_preparing', 'Loading...'), 16);
				_silentHintTxt.setFormat(Paths.font('vcr.ttf'), 16, 0xCCFFFFFF, RIGHT, FlxTextBorderStyle.OUTLINE, 0xCC000000);
				_silentHintTxt.scrollFactor.set();
				add(_silentHintTxt);
			}
			if (!transitioning && checkLoaded())
			{
				transitioning = true;
				onLoad();
			}
			return;
		}

		if (!transitioning)
		{
			if (subState == null && !_cancelConfirmOpen)
			{
				if (cancelLoadBtn != null && cancelLoadBtn.active && cancelLoadBtn.visible)
				{
					var hovCancel:Bool = FlxG.mouse.overlaps(cancelLoadBtn);
					var targetHovA:Float = hovCancel ? 1.0 : 0.0;
					_cancelHoverAlpha += (targetHovA - _cancelHoverAlpha) * Math.min(1.0, elapsed * 14.0);
					if (_cancelBgHover != null) _cancelBgHover.alpha = _cancelHoverAlpha;
					if (_cancelBgNormal != null) _cancelBgNormal.alpha = 1.0 - _cancelHoverAlpha * 0.65;
					if (hovCancel && FlxG.mouse.justPressed)
					{
						requestCancelLoading();
						return;
					}
					_cancelWasHover = hovCancel;
				}
				if (!Controls.isBackSuppressed() && (FlxG.keys.justPressed.ESCAPE || controls.BACK #if android || FlxG.android.justReleased.BACK #end))
				{
					requestCancelLoading();
					return;
				}
			}
			if (freeplayMode)
			{
				var clickedCancel:Bool = (cancelLoadBtn != null && FlxG.mouse.overlaps(cancelLoadBtn));
				if (FlxG.keys.justPressed.ENTER || controls.ACCEPT || (FlxG.mouse.justPressed && !clickedCancel))
				{
					freeplaySkipRequested = true;
					freeplayQueueMutex.acquire();
					freeplayQueue = [];
					freeplayQueueMutex.release();
					FreeplayState.preloadAllOnCreate = false;
					loaded = 0;
					loadMax = 0;
					decodedCount = 0;
					decodeTotal = 0;
					transitioning = true;
					finishedLoading = true;
					Paths.playMenuMusic();
					MusicBeatState.switchState(target);
					return;
				}

				var startT:Float = haxe.Timer.stamp();
				var processed = 0;
				while (processed < 6 && (haxe.Timer.stamp() - startT) < 0.006)
				{
					var item:{filePath:String, key:String, cacheKey:String, bytes:haxe.io.Bytes, isAsset:Bool, label:String} = null;
					freeplayQueueMutex.acquire();
					if (freeplayQueue.length > 0) item = freeplayQueue.shift();
					freeplayQueueMutex.release();

					if (item == null) break;
					var bmp:BitmapData = null;
					try
					{
						if (item.bytes != null)
							bmp = BitmapData.fromBytes(item.bytes);
						else if (item.isAsset && OpenFlAssets.exists(item.filePath, IMAGE))
							bmp = OpenFlAssets.getBitmapData(item.filePath, false);
					}
					catch (_:Dynamic)
					{
						bmp = null;
					}
					if (bmp != null)
						Paths.cacheBitmap(item.key, null, bmp, #if android false #else true #end, item.cacheKey);
					lastLoadedAsset = item.label;
					loaded++;
					processed++;
				}

				if ((loadMax == 0 && freeplayElapsed >= 0.25) || (loadMax > 0 && loaded >= loadMax && freeplayThreadDone))
				{
					FreeplayState.preloadAllOnCreate = true;
					Paths.playMenuMusic();
					onLoad();
					return;
				}
				freeplayElapsed += elapsed;
				intendedPercent = (loadMax > 0) ? Math.min(1, loaded / loadMax) : 1;
			}
			else
			{
				if (!_allAssetsReady && !finishedLoading)
				{
					var nowFrame:Float = haxe.Timer.stamp();
					if (_ldLastFrameStamp > 0)
					{
						var gapMs:Float = (nowFrame - _ldLastFrameStamp) * 1000.0;
						if (gapMs > _ldMaxFrameGapMs) _ldMaxFrameGapMs = gapMs;
						if (gapMs >= 20.0)
							backend.DebugTrace.code('LD:SLOW', '${_ldRound1(gapMs)}ms check=${_ldRound1(_ldLastCheckMs)}ms out=${_ldRound1(gapMs - _ldLastCheckMs)}ms tag=$_ldLastCheckTag after $lastLoadedAsset');
					}
					_ldLastFrameStamp = nowFrame;
					_ldFrameCount++;
					var chk0:Float = haxe.Timer.stamp();
					var readyNow:Bool = checkLoaded();
					_ldLastCheckMs = (haxe.Timer.stamp() - chk0) * 1000.0;
					if (readyNow)
					{
						_allAssetsReady = true;
						logLoadingPerfSummary('ready');
					}
				}

				var totalUnits:Int = getTotalWorkUnits();
				var doneUnits:Int = getDoneWorkUnits();
				intendedPercent = _allAssetsReady ? 1 : ((totalUnits > 0) ? Math.min(0.99, doneUnits / totalUnits) : 0);

				if (_allAssetsReady && !finishedLoading)
				{
					if (stateChangeDelay <= 0)
					{
						if (usingDefaultVisuals)
						{
							var nowReady:Float = haxe.Timer.stamp();
							var rDt:Float = (_lastVisualStamp > 0) ? FlxMath.bound(nowReady - _lastVisualStamp, 0.001, 0.08) : elapsed;
							_readyGraceTime += rDt;
							if (!_exitCurtainActive)
							{
								if (curPercent >= 0.992 || _readyGraceTime >= 0.28)
								{
									curPercent = 1;
									_exitCurtainActive = true;
									if (_cancelConfirmOpen || subState != null)
									{
										_cancelConfirmOpen = false;
										closeSubState();
									}
									if (cancelLoadBtn != null) cancelLoadBtn.active = false;
									if (_cancelShadow != null) _cancelShadow.visible = false;
									if (uliExitCurtain != null)
									{
										uliExitCurtain.visible = true;
										uliExitCurtain.alpha = 0;
										FlxTween.tween(uliExitCurtain, {alpha: 1}, 0.34, {
											ease: FlxEase.quadInOut,
											onComplete: function(_) { _exitCurtainDone = true; }
										});
									}
									else
									{
										_exitCurtainDone = true;
									}
								}
							}
							else if (_exitCurtainDone)
							{
								_exitCurtainFrames++;
								if (_exitCurtainFrames >= 2)
								{
									if (benchAutoExit && Sys.getEnv('ULI_BENCH_ENTER') != '1')
									{
										backend.DebugTrace.code('LD:BENCH_DONE', 'exit=0');
										#if sys Sys.exit(0); #end
									}
									_pendingDefaultExitFade = Std.isOfType(target, PlayState);
									transitioning = true;
									onLoad();
									return;
								}
							}
						}
						else
						{
							curPercent = 1;
							_readyFramesRendered++;
							if (_readyFramesRendered >= 3)
							{
								if (_cancelConfirmOpen || subState != null)
								{
									_cancelConfirmOpen = false;
									closeSubState();
								}
								if (benchAutoExit && Sys.getEnv('ULI_BENCH_ENTER') != '1')
								{
									backend.DebugTrace.code('LD:BENCH_DONE', 'exit=0');
									#if sys Sys.exit(0); #end
								}
								transitioning = true;
								onLoad();
								return;
							}
						}
					}
					else
					{
						stateChangeDelay = Math.max(0, stateChangeDelay - elapsed);
					}
				}
			}
		}

		var animDt = FlxMath.bound(elapsed, 0.001, 0.045);

		if (curPercent != intendedPercent)
		{
			if (Math.abs(curPercent - intendedPercent) < 0.001) curPercent = intendedPercent;
			else curPercent = FlxMath.lerp(intendedPercent, curPercent, Math.exp(-(usingDefaultVisuals ? animDt : elapsed) * (usingDefaultVisuals ? (_allAssetsReady ? 16.0 : 9.5) : 18)));

			bar.scale.x = barWidth * curPercent;
			bar.updateHitbox();
		}

		if (usingDefaultVisuals)
		{
			_runnerTime += animDt;
			if (uliBarFill != null && uliBarFill.clipRect != null)
			{
				var fillPx = Math.max(0, uliBarW * curPercent);
				uliBarFill.visible = (fillPx >= 1.5);
				if (uliBarFill.visible)
				{
					uliBarFill.clipRect.set(0, 0, fillPx, uliBarH);
					uliBarFill.clipRect = uliBarFill.clipRect;
				}
				if (uliBarShimmer != null && uliBarShimmer.clipRect != null)
				{
					if (fillPx >= 12.0)
					{
						var shimW:Float = uliBarShimmer.width;
						_shimmerPos += animDt * Math.max(320.0, fillPx * 1.15);
						if (_shimmerPos > fillPx + 40.0)
							_shimmerPos = -shimW;
						var sx:Float = uliBarFill.x + _shimmerPos;
						var clipLeft = Math.max(0.0, uliBarFill.x - sx);
						var clipRight = Math.min(shimW, (uliBarFill.x + fillPx) - sx);
						var clipW:Float = clipRight - clipLeft;
						if (clipW > 1.0)
						{
							uliBarShimmer.visible = true;
							uliBarShimmer.x = sx;
							uliBarShimmer.clipRect.set(clipLeft, 0, clipW, uliBarH);
							uliBarShimmer.clipRect = uliBarShimmer.clipRect;
						}
						else
							uliBarShimmer.visible = false;
					}
					else
						uliBarShimmer.visible = false;
				}
				if (uliBarGlow != null)
				{
					uliBarGlow.visible = (fillPx >= 8.0);
					uliBarGlow.x = uliBarFill.x + fillPx - uliBarGlow.width * 0.55;
					uliBarGlow.alpha = 0.78 + Math.sin(_runnerTime * 8.0) * 0.22;
				}
				if (uliBarParticles != null)
				{
					if (fillPx >= 10.0 && !_exitCurtainActive && curPercent < 0.998)
					{
						_partSpawnAccum += animDt;
						while (_partSpawnAccum >= 0.036)
						{
							_partSpawnAccum -= 0.036;
							var idx:Int = _partCursor;
							_partCursor = (_partCursor + 1) % uliBarParticles.length;
							var sp = uliBarParticles[idx];
							sp.x = uliBarFill.x + fillPx - FlxG.random.float(0.0, 12.0);
							sp.y = uliBarFill.y + FlxG.random.float(-1.0, uliBarH - 5.0);
							var sc:Float = FlxG.random.float(0.55, 1.15);
							sp.scale.set(sc, sc);
							sp.color = FlxG.random.bool(45) ? 0xFFFFFFFF : 0xFF7AD8FF;
							sp.alpha = 0.85;
							sp.visible = true;
							_partVx[idx] = -FlxG.random.float(18.0, 54.0);
							_partVy[idx] = -FlxG.random.float(16.0, 44.0);
							_partLife[idx] = 0.0;
							_partMaxLife[idx] = FlxG.random.float(0.32, 0.58);
							_partScale[idx] = sc;
						}
					}
					for (i in 0...uliBarParticles.length)
					{
						var sp = uliBarParticles[i];
						if (!sp.visible) continue;
						_partLife[i] += animDt;
						if (_partLife[i] >= _partMaxLife[i])
						{
							sp.visible = false;
							continue;
						}
						var t = _partLife[i] / _partMaxLife[i];
						sp.x += _partVx[i] * animDt;
						sp.y += _partVy[i] * animDt;
						_partVy[i] -= 12.0 * animDt;
						sp.alpha = (1.0 - t) * 0.85;
						var s:Float = _partScale[i] * (1.0 - t * 0.45);
						sp.scale.set(s, s);
					}
				}
			}
			if (uliRunner != null)
				uliRunner.y = _runnerBaseY + Math.sin(_runnerTime * 9.0) * 1.5;
		}

		#if HSCRIPT_ALLOWED
		if(hscript != null)
		{
			if(hscript.exists('onUpdate')) hscript.call('onUpdate', [elapsed]);
			return;
		}
		#end

		if (loadBarKnob != null && !usingDefaultVisuals)
			loadBarKnob.x = Math.max(0, (FlxG.width - loadBarKnob.width) * curPercent);
		if (loadPercentText != null)
		{
			var pct = Math.floor(curPercent * 10000) / 100;
			var pctStr:String = (pct % 1 == 0) ? (pct + '.00%') : (((pct * 10) % 1 == 0) ? (pct + '0%') : (pct + '%'));
			if (pctStr != _lastPercentStr)
			{
				_lastPercentStr = pctStr;
				loadPercentText.text = pctStr;
			}
		}
		if (loadDetailText != null)
		{
			var dispDone:Int = freeplayMode ? loaded : getDoneWorkUnits();
			var dispMax:Int = freeplayMode ? loadMax : getTotalWorkUnits();
			var detStr:String = _allAssetsReady
				? Language.getPhrase('loading_ready', 'Ready!')
				: ((dispMax > 0) ? Language.getPhrase('loading_assets_count', 'Assets: {1} / {2}', [dispDone, dispMax]) + ' ($lastLoadedAsset)' : Language.getPhrase('loading_preparing', 'Preparing assets...'));
			if (detStr != _lastDetailStr)
			{
				_lastDetailStr = detStr;
				loadDetailText.text = detStr;
				if (_allAssetsReady)
					backend.DebugTrace.code('LD:READY_100', detStr);
				if (usingDefaultVisuals && loadTipText != null)
				{
					loadDetailText.drawFrame(true);
					loadDetailText.y = loadTipText.y - 6 - loadDetailText.height;
				}
			}
		}
	}

	override function destroy()
	{
		backend.DebugTrace.code('LD:DESTROY_IN');
		loadSessionId++;
		freeplaySkipRequested = true;
		freeplayQueueMutex.acquire();
		freeplayQueue = [];
		freeplayQueueMutex.release();
		var oldPool = threadPool;
		threadPool = null;
		if (oldPool != null)
		{
			try oldPool.shutdown() catch (_:Dynamic) {}
		}
		#if cpp
		_nativeScratchBytes = null;
		_nativeScratchView = null;
		#end
		backend.DebugTrace.code('LD:DESTROY_OUT');
		#if HSCRIPT_ALLOWED
		if(hscript != null)
		{
			if(hscript.exists('onDestroy')) hscript.call('onDestroy');
			hscript.destroy();
		}
		hscript = null;
		#end
		super.destroy();
		// Return freed stbi_load staging arenas to OS right after song load
		// (prevents trapped Heap Free on Android bionic and Linux glibc arenas)
		#if (cpp && (android || linux))
		backend.Native.trimProcessMemory();
		#end
	}
	
	var finishedLoading:Bool = false;
	function onLoad()
	{
		if (_cancelTriggered) return;
		if (_startedOnlineMatch && !online.OnlineManager.isInMatch())
		{
			abortOnlineLoadingToLobby();
			return;
		}
		backend.DebugTrace.code('LD:ONLOAD_IN');
		_loaded();

		if (stopMusic && FlxG.sound.music != null)
			FlxG.sound.music.stop();

		transitioning = true;
		finishedLoading = true;

		FlxTransitionableState.skipNextTransIn = true;
		FlxTransitionableState.skipNextTransOut = true;
		#if (cpp && android)
		// reclaim LoadingState's temporary decode buffers before PlayState.create loads heavy Lua stage/character sheets
		cpp.vm.Gc.run(false);
		#end
		backend.DebugTrace.code('LD:SWITCH_TARGET');
		MusicBeatState.switchState(target);
	}

	static function _loaded()
	{
		_disposeActiveUpload();
		_clearPendingNativeBitmaps();
		loaded = 0;
		loadMax = 0;
		decodedCount = 0;
		decodeTotal = 0;
		initialThreadCompleted = true;
		isIntrusive = false;

		FlxTransitionableState.skipNextTransIn = true;
		FlxTransitionableState.skipNextTransOut = true;
		mutex.acquire();
		requestedBitmapBytes.clear();
		pendingDecodedImages = 0;
		originalBitmapKeys.clear();
		codenameBitmapTargets.clear();
		pendingMainSounds = [];
		pendingMainShaders = [];
		_pendingXmlByCacheKey.clear();
		pendingMainAtlases = [];
		_queuedShaderNames.clear();
		_preExistingImageKeys.clear();
		_preExistingSoundKeys.clear();
		mutex.release();
	}

	public static function checkLoaded():Bool
	{
		_ldLastCheckTag = 'idle';
		if (_activeUpload != null)
		{
			_ldLastCheckTag = 'step:' + _activeUpload.cacheKey;
			stepActiveUpload();
			return false;
		}

		#if cpp
		var natKey:String = null;
		var natItem:{ptr:cpp.UInt64, w:Int, h:Int, workerDecodeMs:Float, cneId:String} = null;
		mutex.acquire();
		for (k in requestedNativeBitmaps.keys())
		{
			natKey = k;
			natItem = requestedNativeBitmaps.get(k);
			requestedNativeBitmaps.remove(k);
			if (pendingNativeImages > 0) pendingNativeImages--;
			break;
		}
		mutex.release();
		if (natItem != null && natKey != null)
		{
			if (natItem.cneId != null && backend.CNECompact.CneAssets.hasCachedBitmap(natItem.cneId))
			{
				backend.NativeImageDecode.freePixelsAsync(natItem.ptr);
				decodedCount++;
			}
			else if (natItem.cneId == null && Paths.isGraphicValid(Paths.currentTrackedAssets.get(natKey)))
			{
				backend.NativeImageDecode.freePixelsAsync(natItem.ptr);
				if (!Paths.localTrackedAssets.contains(natKey)) Paths.localTrackedAssets.push(natKey);
				decodedCount++;
			}
			else if (beginNativeSlicedUpload(natKey, natItem.cneId, natItem.ptr, natItem.w, natItem.h, natItem.workerDecodeMs))
			{
				_ldLastCheckTag = 'begin:' + natKey;
				return false;
			}
			else
			{
				decodedCount++;
			}
		}
		#end

		var batch:Array<{cacheKey:String, bytes:haxe.io.Bytes, image:lime.graphics.Image, file:String, isAsset:Bool}> = [];
		mutex.acquire();
		var keys:Array<String> = [for (k in requestedBitmapBytes.keys()) k];
		for (k in keys)
		{
			var item = requestedBitmapBytes.get(k);
			var cacheKey:String = originalBitmapKeys.get(k);
			requestedBitmapBytes.remove(k);
			originalBitmapKeys.remove(k);
			if (item != null && cacheKey != null)
			{
				if ((item.image != null || item.bytes != null) && pendingDecodedImages > 0)
					pendingDecodedImages--;
				batch.push({cacheKey: cacheKey, bytes: item.bytes, image: item.image, file: item.file, isAsset: item.isAsset});
			}
		}
		mutex.release();

		var requeueRemaining = function(fromIdx:Int)
		{
			if (fromIdx >= batch.length) return;
			mutex.acquire();
			for (rem in fromIdx...batch.length)
			{
				var r = batch[rem];
				if (!requestedBitmapBytes.exists(r.cacheKey))
				{
					requestedBitmapBytes.set(r.cacheKey, {bytes: r.bytes, image: r.image, file: r.file, isAsset: r.isAsset});
					if (r.image != null || r.bytes != null) pendingDecodedImages++;
					originalBitmapKeys.set(r.cacheKey, r.cacheKey);
				}
			}
			mutex.release();
		};

		var startT:Float = haxe.Timer.stamp();
		var didImageWork:Bool = false;
		for (i in 0...batch.length)
		{
			didImageWork = true;
			var item = batch[i];
			_ldLastCheckTag = 'direct:' + item.cacheKey;
			var cneAssetId:String = null;
			mutex.acquire();
			cneAssetId = codenameBitmapTargets.get(item.cacheKey);
			mutex.release();

			var shortName:String = item.cacheKey;
			var slashIdx:Int = shortName.lastIndexOf('/');
			if (slashIdx >= 0) shortName = shortName.substr(slashIdx + 1);

			var startedSliced = false;
			if (cneAssetId != null)
			{
				if (!backend.CNECompact.CneAssets.hasCachedBitmap(cneAssetId))
				{
					var decStart:Float = haxe.Timer.stamp();
					var bitmap:BitmapData = null;
					try
					{
						if (item.image != null)
							bitmap = BitmapData.fromImage(item.image);
						else if (item.bytes != null)
							bitmap = BitmapData.fromBytes(item.bytes);
						else if (item.isAsset && OpenFlAssets.exists(item.file, IMAGE))
							bitmap = OpenFlAssets.getBitmapData(item.file, false);
					}
					catch (_:Dynamic)
					{
						bitmap = null;
					}
					var decodeMs:Float = (haxe.Timer.stamp() - decStart) * 1000.0;
					item.bytes = null;
					item.image = null;
					if (bitmap != null && beginSlicedUpload(item.cacheKey, cneAssetId, bitmap, decodeMs))
					{
						mutex.acquire();
						codenameBitmapTargets.remove(item.cacheKey);
						mutex.release();
						requeueRemaining(i + 1);
						stepActiveUpload();
						return false;
					}
					if (bitmap != null)
					{
						var upStart:Float = haxe.Timer.stamp();
						var premulMs:Float = 0.0;
						try
						{
							var cneLow = cneAssetId.toLowerCase();
							var keepCpuPixels = cneLow.contains('game/notes/') || cneLow.contains('icons/') || (bitmap.width * bitmap.height) < 262144;
							if (!keepCpuPixels && FlxG.stage != null && FlxG.stage.context3D != null)
							{
								@:privateAccess
								{
									bitmap.lock();
									if (bitmap.__texture == null && bitmap.image != null)
									{
										var pm0:Float = haxe.Timer.stamp();
										bitmap.image.premultiplied = true;
										premulMs = (haxe.Timer.stamp() - pm0) * 1000.0;
										bitmap.getTexture(FlxG.stage.context3D);
									}
									if (bitmap.__texture != null)
									{
										bitmap.__surface = null;
										bitmap.disposeImage();
										if (bitmap.image != null)
										{
											bitmap.image.data = null;
											bitmap.image = null;
										}
										bitmap.readable = false;
									}
								}
							}
						}
						catch (_:Dynamic) {}
						var uploadMs:Float = Math.max(0.0, (haxe.Timer.stamp() - upStart) * 1000.0 - premulMs);
						_ldImagesCount++;
						_ldTotalDecodeMs += decodeMs;
						_ldTotalPremulMs += premulMs;
						_ldTotalUploadMs += uploadMs;
						if (decodeMs + premulMs + uploadMs >= 8.0 || bitmap.width * bitmap.height >= 262144)
							trace('[LD:TEX] $shortName ${bitmap.width}x${bitmap.height} path=direct decode=${_ldRound1(decodeMs)}ms premul=${_ldRound1(premulMs)}ms upload=${_ldRound1(uploadMs)}ms');
						backend.CNECompact.CneAssets.cacheExternalBitmap(cneAssetId, bitmap);
					}
				}
				mutex.acquire();
				codenameBitmapTargets.remove(item.cacheKey);
				mutex.release();
			}
			else if (!Paths.isGraphicValid(Paths.currentTrackedAssets.get(item.cacheKey)))
			{
				var decStart:Float = haxe.Timer.stamp();
				var bitmap:BitmapData = null;
				try
				{
					if (item.image != null)
						bitmap = BitmapData.fromImage(item.image);
					else if (item.bytes != null)
						bitmap = BitmapData.fromBytes(item.bytes);
					else if (item.isAsset && OpenFlAssets.exists(item.file, IMAGE))
						bitmap = OpenFlAssets.getBitmapData(item.file, false);
				}
				catch (_:Dynamic)
				{
					bitmap = null;
				}
				var decodeMs:Float = (haxe.Timer.stamp() - decStart) * 1000.0;
				item.bytes = null;
				item.image = null;
				var allowGpuDecode = !item.cacheKey.contains('icons/');
				if (bitmap != null && allowGpuDecode && beginSlicedUpload(item.cacheKey, null, bitmap, decodeMs))
				{
					startedSliced = true;
					requeueRemaining(i + 1);
					stepActiveUpload();
					return false;
				}
				var upStart:Float = haxe.Timer.stamp();
				if (bitmap == null || Paths.cacheBitmap(item.cacheKey, null, bitmap, allowGpuDecode, item.cacheKey) == null)
					trace('failed to cache image ${item.cacheKey}');
				else
					enqueueAtlasPrebuild(item.cacheKey);
				var uploadMs:Float = (haxe.Timer.stamp() - upStart) * 1000.0;
				_ldImagesCount++;
				_ldTotalDecodeMs += decodeMs;
				_ldTotalUploadMs += uploadMs;
				if (bitmap != null && (decodeMs + uploadMs >= 8.0 || bitmap.width * bitmap.height >= 262144))
					trace('[LD:TEX] $shortName ${bitmap.width}x${bitmap.height} path=direct decode=${_ldRound1(decodeMs)}ms upload=${_ldRound1(uploadMs)}ms');
			}
			else
			{
				if (!Paths.localTrackedAssets.contains(item.cacheKey))
					Paths.localTrackedAssets.push(item.cacheKey);
			}
			if (!startedSliced)
			{
				item.bytes = null;
				item.image = null;
				decodedCount++;
				lastLoadedAsset = 'texture $shortName';
			}

			if ((haxe.Timer.stamp() - startT) >= getFrameUploadBudgetSec() && i + 1 < batch.length)
			{
				requeueRemaining(i + 1);
				return false;
			}
		}

		// drain audio decode jobs on the MAIN THREAD (only on frames with no image work and remaining budget)
		var soundBatch:Array<{file:String, baseFile:String, bytes:haxe.io.Bytes, cneId:String, label:String, #if cpp pcmPtr:cpp.UInt64, pcmLen:Int, pcmCh:Int, pcmRate:Int #end}> = [];
		if (!didImageWork && (haxe.Timer.stamp() - startT) < getFrameUploadBudgetSec())
		{
			mutex.acquire();
			var maxSoundsThisFrame:Int = 1;
			while (pendingMainSounds.length > 0 && soundBatch.length < maxSoundsThisFrame)
				soundBatch.push(pendingMainSounds.shift());
			mutex.release();
		}
		for (sJob in soundBatch)
		{
			if (sJob == null || sJob.file == null) continue;
			_ldLastCheckTag = 'snd:' + sJob.file;
			#if cpp
			var predecodedSnd:Sound = null;
			var hadPcm:Bool = (sJob.pcmPtr != 0 && sJob.pcmLen > 0 && sJob.pcmCh > 0 && sJob.pcmRate > 0);
			if (hadPcm)
			{
				var st0:Float = haxe.Timer.stamp();
				var cpMs:Float = 0.0;
				var abMs:Float = 0.0;
				try
				{
					var pcmBytes:haxe.io.Bytes = haxe.io.Bytes.alloc(sJob.pcmLen);
					backend.NativeImageDecode.copyPcm(sJob.pcmPtr, pcmBytes, sJob.pcmLen);
					cpMs = (haxe.Timer.stamp() - st0) * 1000.0;
					var st1:Float = haxe.Timer.stamp();
					var ab = new lime.media.AudioBuffer();
					ab.channels = sJob.pcmCh;
					ab.sampleRate = sJob.pcmRate;
					ab.bitsPerSample = 16;
					ab.data = lime.utils.UInt8Array.fromBytes(pcmBytes, 0, pcmBytes.length);
					predecodedSnd = Sound.fromAudioBuffer(ab);
					abMs = (haxe.Timer.stamp() - st1) * 1000.0;
				}
				catch (e:Dynamic)
				{
					predecodedSnd = null;
					backend.DebugTrace.code('LD:SND_ERR', '${sJob.file} err=$e');
				}
				if (cpMs + abMs >= 8.0 || predecodedSnd == null)
					backend.DebugTrace.code('LD:SND', '${sJob.file} stb_ok=${predecodedSnd != null} len=${sJob.pcmLen} copy=${_ldRound1(cpMs)}ms fromAb=${_ldRound1(abMs)}ms');
				backend.NativeImageDecode.freePcmAsync(sJob.pcmPtr);
				sJob.pcmPtr = 0;
			}
			else if (sJob.file != null && sJob.file.toLowerCase().endsWith('.ogg') && sJob.bytes != null && sJob.bytes.length >= 131072)
			{
				backend.DebugTrace.code('LD:SND', '${sJob.file} stb_miss=true bytes=${sJob.bytes.length}');
			}
			#end
			if (sJob.cneId != null)
			{
				if (!backend.CNECompact.CneAssets.hasCachedSound(sJob.cneId))
				{
					var cneSnd:Sound = #if cpp predecodedSnd #else null #end;
					try
					{
						if (cneSnd == null && sJob.bytes != null && sJob.bytes.length < 131072)
						{
							var ab = Paths.safeAudioBufferFromBytes(sJob.bytes);
							if (ab != null) cneSnd = Sound.fromAudioBuffer(ab);
						}
						if (cneSnd == null)
							cneSnd = Paths.tryLoadSoundPath(sJob.file);
					}
					catch (_:Dynamic) { cneSnd = null; }
					if (backend.CNECompact.CneAssets.isSoundValid(cneSnd))
						backend.CNECompact.CneAssets.cacheExternalSound(sJob.cneId, cneSnd);
				}
				sJob.bytes = null;
				lastLoadedAsset = 'sound ' + (sJob.label != null ? sJob.label : sJob.cneId);
				continue;
			}
			if (!Paths.currentTrackedSounds.exists(sJob.file) || Paths.currentTrackedSounds.get(sJob.file) == null)
			{
				var snd:Sound = #if cpp predecodedSnd #else null #end;
				if (snd == null && sJob.bytes != null && sJob.bytes.length < 131072)
				{
					try
					{
						var ab = Paths.safeAudioBufferFromBytes(sJob.bytes);
						if (ab != null) snd = Sound.fromAudioBuffer(ab);
					}
					catch (_:Dynamic) { snd = null; }
				}
				if (snd == null)
					snd = Paths.tryLoadSoundPath(sJob.file);
				if (snd == null && sJob.baseFile != null && sJob.baseFile != sJob.file)
				{
					snd = Paths.tryLoadSoundPath(sJob.baseFile);
				}
				if (snd != null)
					Paths.currentTrackedSounds.set(sJob.file, snd);
			}
			sJob.bytes = null;
			if (!Paths.localTrackedAssets.contains(sJob.file))
				Paths.localTrackedAssets.push(sJob.file);
			var sName:String = sJob.file;
			var sl:Int = sName.lastIndexOf('/');
			if (sl >= 0) sName = sName.substr(sl + 1);
			lastLoadedAsset = 'sound $sName';
		}

		// drain GPU shader precompilation on the MAIN GL THREAD (1 shader per frame when no image/sound work ran)
		var didShaderWork:Bool = false;
		if (!didImageWork && soundBatch.length == 0 && (haxe.Timer.stamp() - startT) < getFrameUploadBudgetSec())
		{
			var shJob:{name:String, frag:String, vert:String} = null;
			mutex.acquire();
			if (pendingMainShaders.length > 0)
				shJob = pendingMainShaders.shift();
			mutex.release();
			if (shJob != null)
			{
				didShaderWork = true;
				_ldLastCheckTag = 'shader:' + shJob.name;
				var shT0:Float = haxe.Timer.stamp();
				var shOk:Bool = shaders.ErrorHandledShader.ErrorHandledRuntimeShader.precompileGL(shJob.name, shJob.frag, shJob.vert);
				var shMs:Float = (haxe.Timer.stamp() - shT0) * 1000.0;
				if (shMs >= 1.0 || !shOk)
				{
					var shErr:String = !shOk ? (' err=' + shaders.ErrorHandledShader.ErrorHandledRuntimeShader.lastPrecompileErr.replace('\n', ' ').substr(0, 320)) : '';
					backend.DebugTrace.code('LD:SHADER', '${shJob.name} dt=${_ldRound1(shMs)}ms ok=$shOk$shErr');
				}
				lastLoadedAsset = 'shader ${shJob.name}';
			}
		}

		// pre-parse Sparrow XMLs into FlxAtlasFrames cache (1 atlas per frame) so PlayState char creation hits cache in 0ms
		if (!didImageWork && soundBatch.length == 0 && !didShaderWork && (haxe.Timer.stamp() - startT) < getFrameUploadBudgetSec())
		{
			var aJob:{cacheKey:String, xml:String} = null;
			mutex.acquire();
			if (pendingMainAtlases.length > 0)
				aJob = pendingMainAtlases.shift();
			mutex.release();
			if (aJob != null)
			{
				_ldLastCheckTag = 'atlas:' + aJob.cacheKey;
				Paths.prebuildSparrowAtlas(aJob.cacheKey, aJob.xml);
			}
		}

		mutex.acquire();
		var hasPendingBitmaps:Bool = requestedBitmapBytes.keys().hasNext();
		#if cpp
		var hasPendingNative:Bool = requestedNativeBitmaps.keys().hasNext();
		#else
		var hasPendingNative:Bool = false;
		#end
		var hasPendingSounds = (pendingMainSounds.length > 0);
		var hasPendingShaders = (pendingMainShaders.length > 0);
		var hasPendingAtlases = (pendingMainAtlases.length > 0);
		var isDone = (loaded >= loadMax && initialThreadCompleted && !hasPendingBitmaps && !hasPendingNative && !hasPendingSounds && !hasPendingShaders && !hasPendingAtlases && _activeUpload == null);
		mutex.release();
		return isDone;
	}

	public static function loadNextDirectory()
	{
		var directory = 'shared';
		var weekDir:String = StageData.forceNextDirectory;
		StageData.forceNextDirectory = null;

		if (weekDir != null && weekDir.length > 0 && weekDir != '') directory = weekDir;

		Paths.setCurrentLevel(directory);
		trace('Setting asset folder to ' + directory);
	}

	static var isIntrusive:Bool = false;
	static function getNextState(target:FlxState, stopMusic = false, intrusive:Bool = true):FlxState
	{
		#if !SHOW_LOADING_SCREEN
		intrusive = false;
		#end
		if (Std.isOfType(target, PlayState) && PlayState.instance != null
			&& (PlayState.instance.inOnGameOver || PlayState.instance.isDead || substates.GameOverSubstate.instance != null))
		{
			intrusive = false;
		}

		LoadingState.isIntrusive = intrusive;
		_ensurePool();
		loadNextDirectory();

		if(intrusive)
			return new LoadingState(target, stopMusic);
		
		if (stopMusic && FlxG.sound.music != null)
			FlxG.sound.music.stop();

		// if already loaded (e.g. GameOver retry), switch immediately without any extra state
		if (checkLoaded())
		{
			_loaded();
			return target;
		}
		// non-blocking fallback: pump OS frames via silent LoadingState instead of freezing main thread in Sys.sleep loop
		return new LoadingState(target, stopMusic, true);
	}

	static var imagesToPrepare:Array<String> = [];
	static var soundsToPrepare:Array<String> = [];
	static var musicToPrepare:Array<String> = [];
	static var songsToPrepare:Array<String> = [];
	public static function prepare(images:Array<String> = null, sounds:Array<String> = null, music:Array<String> = null)
	{
		mutex.acquire();
		if (images != null) imagesToPrepare = imagesToPrepare.concat(images);
		if (sounds != null) soundsToPrepare = soundsToPrepare.concat(sounds);
		if (music != null) musicToPrepare = musicToPrepare.concat(music);
		mutex.release();
	}

	static var initialThreadCompleted:Bool = true;
	static var dontPreloadDefaultVoices:Bool = false;
	static function _startPool()
	{
		if (threadPool != null)
		{
			try threadPool.shutdown() catch (_:Dynamic) {}
			threadPool = null;
		}
		_ensurePool();
	}

	static function _ensurePool()
	{
		if (threadPool != null) return;
		#if MULTITHREADED_LOADING
		var threadCount:Int = Std.int(Math.max(2, getCPUThreadsCount() - #if (DISCORD_ALLOWED && !android) 2 #else 1 #end));
		#if android
		if (mobile.StorageUtil.isUltraLowRamDevice())
			threadCount = Std.int(Math.min(threadCount, 2));
		else if (mobile.StorageUtil.isLowRamDevice())
			threadCount = Std.int(Math.min(threadCount, 3));
		#end
		#else
		var threadCount = 1;
		#end
		threadPool = new FixedThreadPool(threadCount);
	}

	static var codenameBitmapTargets:Map<String, String> = new Map();

	public static function prepareToCodenameSong(?intrusive:Bool = #if SHOW_LOADING_SCREEN true #else false #end):Void
	{
		loadSessionId++;
		_disposeActiveUpload();
		_clearPendingNativeBitmaps();
		if (FlxG.stage != null && FlxG.stage.context3D != null)
			_cachedMaxTexDim = Paths.getHardwareMaxTextureSize();
		var session:Int = loadSessionId;
		isIntrusive = intrusive;
		_ensurePool();
		loaded = 0;
		loadMax = 0;
		decodedCount = 0;
		decodeTotal = 0;
		imagesToPrepare = [];
		soundsToPrepare = [];
		musicToPrepare = [];
		songsToPrepare = [];
		mutex.acquire();
		requestedBitmapBytes.clear();
		pendingDecodedImages = 0;
		originalBitmapKeys.clear();
		codenameBitmapTargets.clear();
		pendingMainSounds = [];
		pendingMainShaders = [];
		_pendingXmlByCacheKey.clear();
		pendingMainAtlases = [];
		_queuedShaderNames.clear();
		_preExistingImageKeys.clear();
		_preExistingSoundKeys.clear();
		mutex.release();

		var chart = backend.CNECompact.pendingChart;
		var modDir:String = backend.CNECompact.activeMod;
		var diff:String = (backend.CNECompact.difficulty != null && backend.CNECompact.difficulty.length > 0)
			? backend.CNECompact.difficulty : 'normal';
		var variation:String = backend.CNECompact.variation;

		if (chart == null || chart.meta == null || chart.meta.name == null)
		{
			initialThreadCompleted = true;
			return;
		}

		if (modDir != null && modDir.length > 0)
			backend.CNECompact.ensureModMounted(modDir);
		backend.CNECompact.CnePaths.init();

		var notesOnly = ClientPrefs.data.notesOnly || (online.OnlineManager.isInMatch() && online.OnlineManager.isNotesOnlyMode());
		initialThreadCompleted = false;
		new Future<Bool>(() -> {
			var audioQueue:Array<{id:String, label:String}> = [];
			var audioSeen:Map<String, Bool> = new Map();
			var imageQueue:Array<{id:String, label:String}> = [];
			var imageSeen:Map<String, Bool> = new Map();
			var shaderWarm:Array<String> = [];

			inline function queueAudio(id:String, label:String)
			{
				if (id == null || id.length == 0 || audioSeen.exists(id)) return;
				if (backend.CNECompact.CneAssets.exists(id))
				{
					audioSeen.set(id, true);
					audioQueue.push({id: id, label: label});
				}
			}

			inline function queueImageKey(imgKey:String)
			{
				if (imgKey == null) return;
				var clean = imgKey.trim();
				if (clean.length == 0) return;
				var id:String = backend.CNECompact.CnePaths.image(clean, null, false);
				if (id == null || imageSeen.exists(id)) return;
				if (backend.CNECompact.CneAssets.exists(id))
				{
					imageSeen.set(id, true);
					var slashIdx = clean.lastIndexOf('/');
					var shortLbl = slashIdx >= 0 ? clean.substr(slashIdx + 1) : clean;
					imageQueue.push({id: id, label: shortLbl});
				}
			}

			var songName:String = chart.meta.name;
			if (!Paths.isAudioStreamingEnabled())
			{
				queueAudio(backend.CNECompact.CnePaths.inst(songName, diff, variation), 'Inst');
				if (chart.meta.needsVoices != false)
				{
					queueAudio(backend.CNECompact.CnePaths.voices(songName, diff, null, variation), 'Voices');
					if (chart.strumLines != null)
					{
						for (sl in chart.strumLines)
						{
							if (sl != null && sl.vocalsSuffix != null && sl.vocalsSuffix.length > 0)
								queueAudio(backend.CNECompact.CnePaths.voices(songName, diff, sl.vocalsSuffix, variation), 'Voices' + sl.vocalsSuffix);
						}
					}
				}
			}

			for (sKey in ['intro3', 'intro2', 'intro1', 'introGo'])
			{
				var sPath = backend.CNECompact.CnePaths.sound(sKey);
				if (sPath != null) queueAudio(sPath, sKey);
			}

			if (notesOnly)
			{
				queueImageKey('game/notes/default');
			}
			else
			{
			for (uiKey in ['game/notes/default', 'game/ready', 'game/set', 'game/go', 'game/healthBar'])
				queueImageKey(uiKey);

			// Discover initial & event-switched stages
			var stageName:String = (chart.stage != null && chart.stage.length > 0) ? chart.stage : 'stage';
			var stageNames:Array<String> = [stageName];
			if (chart.events != null)
			{
				for (ev in chart.events)
				{
					if (ev == null || ev.params == null || ev.name == null) continue;
					var evLow = ev.name.toLowerCase();
					if ((evLow == 'change stage' || evLow == 'stage change') && ev.params.length > 0 && Std.isOfType(ev.params[0], String))
					{
						var stName:String = cast(ev.params[0], String).trim();
						if (stName.length > 0 && !stageNames.contains(stName))
							stageNames.push(stName);
					}
				}
			}
			for (stageName in stageNames)
			{
				try
				{
					var stageXmlPath = backend.CNECompact.CnePaths.xml('stages/' + stageName);
					if (backend.CNECompact.CneAssets.exists(stageXmlPath))
					{
						var xmlRoot = Xml.parse(backend.CNECompact.CneAssets.getText(stageXmlPath)).firstElement();
						if (xmlRoot != null)
						{
							var folder:String = xmlRoot.exists('folder') ? xmlRoot.get('folder').trim() : '';
							if (folder.length > 0 && !folder.endsWith('/')) folder += '/';
							function scanStageEl(el:Xml)
							{
								if (el == null) return;
								for (child in el.elements())
								{
									var n = child.nodeName;
									if (n == 'high-memory' || n == 'low-memory')
										scanStageEl(child);
									else if ((n == 'sprite' || n == 'spr' || n == 'sparrow') && child.exists('sprite'))
										queueImageKey(folder + child.get('sprite'));
								}
							}
							scanStageEl(xmlRoot);
						}
					}
				}
				catch (_:Dynamic) {}
			}

			// Discover strumLine & event-switched characters
			var charNames:Array<String> = [];
			if (chart.strumLines != null)
			{
				for (sl in chart.strumLines)
				{
					if (sl == null || sl.characters == null) continue;
					for (ch in sl.characters)
						if (ch != null && ch.trim().length > 0 && !charNames.contains(ch.trim()))
							charNames.push(ch.trim());
				}
			}
			if (chart.events != null)
			{
				for (ev in chart.events)
				{
					if (ev == null || ev.params == null) continue;
					var evName:String = ev.name != null ? ev.name.toLowerCase() : '';
					if (evName == 'change character' || evName == 'change characters')
					{
						for (p in ev.params)
						{
							if (Std.isOfType(p, String))
							{
								for (part in cast(p, String).split(','))
								{
									var s = part.trim();
									if (s.length > 0 && !charNames.contains(s)) charNames.push(s);
								}
							}
						}
					}
				}
			}

			for (ch in charNames)
			{
				var queuedChar = false;
				try
				{
					var chXmlPath = backend.CNECompact.CnePaths.xml('characters/' + ch);
					if (backend.CNECompact.CneAssets.exists(chXmlPath))
					{
						var cEl = Xml.parse(backend.CNECompact.CneAssets.getText(chXmlPath)).firstElement();
						if (cEl != null)
						{
							var imgSprite:String = (cEl.exists('sprite') && cEl.get('sprite').trim().length > 0) ? cEl.get('sprite').trim() : ch;
							var iconName:String = (cEl.exists('icon') && cEl.get('icon').trim().length > 0) ? cEl.get('icon').trim() : ch;
							queueImageKey('characters/' + imgSprite);
							queueImageKey('characters/' + imgSprite + '/spritemap1');
							queueImageKey('characters/' + imgSprite + '/spritemap');
							queueImageKey('icons/' + iconName);
							queuedChar = true;
						}
					}
				}
				catch (_:Dynamic) {}
				if (!queuedChar)
				{
					queueImageKey('characters/' + ch);
					queueImageKey('icons/' + ch);
				}
			}

			// Discover images/sounds/shaders referenced in stage & song scripts
			inline function scanCodenameScript(code:String)
			{
				if (code == null || code.length == 0) return;
				var imgRe = ~/Paths\.(?:image|getFrames)\s*\(\s*['"]([^'"]+)['"]/g;
				var pos = 0;
				while (imgRe.matchSub(code, pos))
				{
					queueImageKey(imgRe.matched(1));
					var mp = imgRe.matchedPos();
					pos = mp.pos + mp.len;
				}
				var shRe = ~/new\s+(?:CustomShader|FunkinShader)\s*\(\s*['"]([^'"]+)['"]/g;
				pos = 0;
				while (shRe.matchSub(code, pos))
				{
					var shName = shRe.matched(1).trim();
					if (shName.length > 0 && !shaderWarm.contains(shName)) shaderWarm.push(shName);
					var mp = shRe.matchedPos();
					pos = mp.pos + mp.len;
				}
			}

			try
			{
				var scriptCandidates:Array<String> = [
					backend.CNECompact.CnePaths.script('data/stages/' + stageName),
					backend.CNECompact.CnePaths.script('data/global')
				];
				inline function addFolderScripts(folder:String)
				{
					for (id in backend.CNECompact.CnePaths.getFolderContent(folder, true, backend.CNECompact.CneAssetSource.MODS))
					{
						if (id == null) continue;
						var low = id.toLowerCase();
						if (low.endsWith('.hx') || low.endsWith('.hscript') || low.endsWith('.hsc') || low.endsWith('.hxs'))
							scriptCandidates.push(id);
					}
				}
				addFolderScripts('songs');
				addFolderScripts('songs/' + songName + '/scripts');
				addFolderScripts('data/scripts');
				var scannedScripts:Map<String, Bool> = new Map();
				for (scPath in scriptCandidates)
				{
					if (scPath == null || scannedScripts.exists(scPath)) continue;
					scannedScripts.set(scPath, true);
					if (backend.CNECompact.CneAssets.exists(scPath))
						scanCodenameScript(backend.CNECompact.CneAssets.getText(scPath));
				}
			}
			catch (_:Dynamic) {}

			if (ClientPrefs.data.shaders)
			{
				// Also discover all .frag shaders inside the Codename mod's shaders/ folder (catches dynamic shader names)
				try
				{
					var cneAdded:Int = 0;
					for (shFolder in ['shaders', 'songs/' + songName + '/shaders'])
					{
						for (id in backend.CNECompact.CnePaths.getFolderContent(shFolder, true, backend.CNECompact.CneAssetSource.MODS))
						{
							if (cneAdded >= 64) break;
							if (id == null) continue;
							var low = id.toLowerCase();
							if (low.endsWith('.frag'))
							{
								var rel:String = id.replace('\\', '/');
								var shIdx:Int = rel.toLowerCase().indexOf('shaders/');
								var subName:String = (shIdx >= 0) ? rel.substr(shIdx + 8) : haxe.io.Path.withoutDirectory(rel);
								subName = subName.substr(0, subName.length - 5);
								if (subName.length > 0 && !shaderWarm.contains(subName))
								{
									shaderWarm.push(subName);
									cneAdded++;
								}
							}
						}
					}
				}
				catch (_:Dynamic) {}

				for (shName in shaderWarm)
				{
					try
					{
						var fTxt:String = null;
						var vTxt:String = null;
						var fPath = backend.CNECompact.CnePaths.fragShader(shName);
						if (backend.CNECompact.CneAssets.exists(fPath))
						{
							fTxt = backend.CNECompact.CneAssets.getText(fPath);
							if (fTxt != null) shaders.ShaderCompat.transpileFragment(fTxt);
						}
						var vPath = backend.CNECompact.CnePaths.vertShader(shName);
						if (backend.CNECompact.CneAssets.exists(vPath))
						{
							vTxt = backend.CNECompact.CneAssets.getText(vPath);
							if (vTxt != null) shaders.ShaderCompat.transpileVertex(vTxt);
						}
						if (fTxt != null || vTxt != null)
							queueShaderPrecompile(shName, fTxt, vTxt);
					}
					catch (_:Dynamic) {}
				}
			}
			} // end !notesOnly

			if (session != loadSessionId) return true;

			loadMax = audioQueue.length + imageQueue.length;
			decodeTotal = imageQueue.length;

			if (loadMax == 0)
			{
				initialThreadCompleted = true;
				return true;
			}

			for (aItem in audioQueue)
			{
				var preResolvedDisk:String = null;
				#if sys
				try
				{
					var candPath = backend.CNECompact.CneAssets.getPath(aItem.id);
					if (candPath != null && FileSystem.exists(candPath) && !FileSystem.isDirectory(candPath))
						preResolvedDisk = candPath;
				}
				catch (_:Dynamic) {}
				#end
				threadPool.run(() -> {
					if (session != loadSessionId) return;
					try
					{
						#if sys
						if (preResolvedDisk != null)
						{
							waitPendingSoundsSlot(session);
							if (session != loadSessionId) return;
							var rawSndBytes:haxe.io.Bytes = null;
							try { rawSndBytes = sys.io.File.getBytes(preResolvedDisk); } catch (_:Dynamic) { rawSndBytes = null; }
							#if cpp
							var pcmPtr:cpp.UInt64 = 0;
							var pcmLen:Int = 0;
							var pcmCh:Int = 0;
							var pcmRate:Int = 0;
							if (!Paths.isAudioStreamingEnabled() && rawSndBytes != null && preResolvedDisk.toLowerCase().endsWith('.ogg'))
							{
								var dec = backend.NativeImageDecode.decodeOggOffThread(rawSndBytes);
								if (dec != null)
								{
									pcmPtr = dec.ptr;
									pcmLen = dec.byteLen;
									pcmCh = dec.channels;
									pcmRate = dec.sampleRate;
									rawSndBytes = null;
								}
							}
							var queued = false;
							mutex.acquire();
							if (session == loadSessionId)
							{
								pendingMainSounds.push({file: preResolvedDisk, baseFile: null, bytes: rawSndBytes, cneId: aItem.id, label: aItem.label, pcmPtr: pcmPtr, pcmLen: pcmLen, pcmCh: pcmCh, pcmRate: pcmRate});
								queued = true;
							}
							mutex.release();
							if (!queued && pcmPtr != 0) backend.NativeImageDecode.freePcmAsync(pcmPtr);
							#else
							mutex.acquire();
							if (session == loadSessionId)
								pendingMainSounds.push({file: preResolvedDisk, baseFile: null, bytes: rawSndBytes, cneId: aItem.id, label: aItem.label});
							mutex.release();
							#end
						}
						#end
					}
					catch (_:Dynamic) {}
					mutex.acquire();
					if (session == loadSessionId)
					{
						loaded++;
						lastLoadedAsset = 'sound ' + aItem.label;
					}
					mutex.release();
				});
			}

			for (iItem in imageQueue)
			{
				threadPool.run(() -> {
					if (session != loadSessionId) return;
					var decoded = false;
					try
					{
						var diskPath = backend.CNECompact.CneAssets.getPath(iItem.id);
						#if sys
						if (diskPath != null && FileSystem.exists(diskPath) && !FileSystem.isDirectory(diskPath))
						{
							waitImageQueueSlot(session);
							if (session != loadSessionId) return;
							var bytes = sys.io.File.getBytes(diskPath);
							var cKey = 'cne::' + iItem.id;
							var usedNative = false;
							#if cpp
							if (bytes != null && canUseNativeOffThread(cKey, iItem.id))
							{
								var probe = backend.NativeImageDecode.probeSize(bytes);
								var isGiant:Bool = (probe != null && (probe.w : Float) * (probe.h : Float) >= 16777216.0);
								if (acquireNativeDecodeSlot(session, isGiant))
								{
									var nat = null;
									var wt0:Float = haxe.Timer.stamp();
									var maxDim:Int = (_cachedMaxTexDim > 0) ? _cachedMaxTexDim : 8192;
									try { nat = backend.NativeImageDecode.decodeLargeOffThread(bytes, 131072, maxDim); }
									catch (_:Dynamic) { nat = null; }
									releaseNativeDecodeSlot();
									if (session != loadSessionId)
									{
										if (nat != null) backend.NativeImageDecode.freePixels(nat.ptr);
										return;
									}
									if (nat != null)
									{
										var wMs:Float = (haxe.Timer.stamp() - wt0) * 1000.0;
										bytes = null;
										mutex.acquire();
										if (session == loadSessionId)
										{
											requestedNativeBitmaps.set(cKey, {ptr: nat.ptr, w: nat.w, h: nat.h, workerDecodeMs: wMs, cneId: iItem.id});
											pendingNativeImages++;
											usedNative = true;
										}
										mutex.release();
										if (!usedNative) backend.NativeImageDecode.freePixels(nat.ptr);
									}
								}
							}
							#end
							if (!usedNative)
							{
								var decImg:lime.graphics.Image = null;
								mutex.acquire();
								if (session == loadSessionId)
								{
									requestedBitmapBytes.set(cKey, {bytes: bytes, image: decImg, file: diskPath, isAsset: false});
									if (decImg != null || bytes != null) pendingDecodedImages++;
									originalBitmapKeys.set(cKey, cKey);
									codenameBitmapTargets.set(cKey, iItem.id);
								}
								mutex.release();
							}
							decoded = true;
						}
						#end
						if (!decoded && OpenFlAssets.exists(iItem.id, IMAGE))
						{
							var cKey = 'cne::' + iItem.id;
							mutex.acquire();
							if (session == loadSessionId)
							{
								requestedBitmapBytes.set(cKey, {bytes: null, image: null, file: iItem.id, isAsset: true});
								originalBitmapKeys.set(cKey, cKey);
								codenameBitmapTargets.set(cKey, iItem.id);
							}
							mutex.release();
						}
					}
					catch (_:Dynamic) {}
					mutex.acquire();
					if (session == loadSessionId)
					{
						loaded++;
						lastLoadedAsset = 'image ' + iItem.label;
					}
					mutex.release();
				});
			}

			initialThreadCompleted = true;
			return true;
		}, isIntrusive)
		.onError((err:Dynamic) -> {
			trace('ERROR! while preparing Codename song: $err');
			initialThreadCompleted = true;
		});
	}

	static function safeReadTextOnWorker(path:String):String
	{
		if (path == null || path.length == 0) return null;
		#if sys
		try
		{
			if (FileSystem.exists(path) && !FileSystem.isDirectory(path))
				return File.getContent(path);
		}
		catch (_:Dynamic) {}
		#end
		// on Android, calling OpenFlAssets/lime.utils.Assets.getText from a background pthread triggers JNI SIGSEGV
		#if android
		return null;
		#else
		try { return Paths.readText(path); } catch (_:Dynamic) { return null; }
		#end
	}

	public static function prepareToSong(?intrusive:Bool = #if SHOW_LOADING_SCREEN true #else false #end)
	{
		loadSessionId++;
		_disposeActiveUpload();
		_clearPendingNativeBitmaps();
		if (FlxG.stage != null && FlxG.stage.context3D != null)
			_cachedMaxTexDim = Paths.getHardwareMaxTextureSize();
		var session:Int = loadSessionId;
		var snapModDir:String = (Mods.currentModDirectory != null) ? Mods.currentModDirectory : '';
		var snapOnlineMatch:Bool = online.OnlineManager.isInMatch();
		var notesOnly = ClientPrefs.data.notesOnly || (snapOnlineMatch && online.OnlineManager.isNotesOnlyMode());
		var snapOnlineSkins:Array<String> = [];
		if (!notesOnly && snapOnlineMatch && online.OnlineManager.matchAllowSkins)
		{
			for (op in online.OnlineManager.getActivePlayers())
			{
				if (op != null && op.skin != null && op.skin.trim().length > 0 && online.OnlineManager.shouldDisplayPlayerSkin(op.id))
				{
					var sk = op.skin.trim();
					if (!snapOnlineSkins.contains(sk)) snapOnlineSkins.push(sk);
				}
			}
		}
		else if (!notesOnly && !snapOnlineMatch && !PlayState.chartingMode)
		{
			var soloSk = online.OnlineManager.getSkin().trim();
			if (soloSk.length > 0) snapOnlineSkins.push(soloSk);
		}
		if (StageData.forceNextDirectory != null && StageData.forceNextDirectory.length > 0)
			Paths.setCurrentLevel(StageData.forceNextDirectory);
		LoadingState.isIntrusive = intrusive;

		if(PlayState.SONG == null)
		{
			imagesToPrepare = [];
			soundsToPrepare = [];
			musicToPrepare = [];
			songsToPrepare = [];
			mutex.acquire();
			requestedBitmapBytes.clear();
			originalBitmapKeys.clear();
			mutex.release();
			loaded = 0;
			loadMax = 0;
			decodedCount = 0;
			decodeTotal = 0;
			initialThreadCompleted = true;
			isIntrusive = false;
			return;
		}

		_startPool();
		_disposeActiveUpload();
		_clearPendingNativeBitmaps();
		imagesToPrepare = [];
		soundsToPrepare = [];
		musicToPrepare = [];
		songsToPrepare = [];
		mutex.acquire();
		requestedBitmapBytes.clear();
		pendingDecodedImages = 0;
		originalBitmapKeys.clear();
		codenameBitmapTargets.clear();
		pendingMainSounds = [];
		pendingMainShaders = [];
		_pendingXmlByCacheKey.clear();
		pendingMainAtlases = [];
		_queuedShaderNames.clear();
		_preExistingImageKeys = new Map();
		for (k in Paths.currentTrackedAssets.keys())
		{
			if (Paths.isGraphicValid(Paths.currentTrackedAssets.get(k)))
				_preExistingImageKeys.set(k, true);
		}
		_preExistingSoundKeys = new Map();
		for (k in Paths.currentTrackedSounds.keys())
		{
			if (Paths.currentTrackedSounds.get(k) != null)
				_preExistingSoundKeys.set(k, true);
		}
		mutex.release();
		loaded = 0;
		loadMax = 0;
		decodedCount = 0;
		decodeTotal = 0;

		initialThreadCompleted = false;
		var threadsCompleted = 0;
		var threadsMax = 0;
		function finishPrepare()
		{
			if (session != loadSessionId) return;
			clearInvalids();
			startThreads(snapModDir);
			initialThreadCompleted = true;
		}
		function completedThread()
		{
			mutex.acquire();
			threadsCompleted++;
			var allDone = (threadsCompleted == threadsMax);
			mutex.release();
			if (allDone)
				finishPrepare();
		}

		var song:SwagSong = PlayState.SONG;
		var folder = Paths.formatToSongPath(Song.loadedSongName);
		if (song.stage == null || song.stage.length < 1)
			song.stage = StageData.vanillaSongStage(folder);
		// resolve stageData & embedded preload.json on the MAIN THREAD so Android never calls JNI Assets.getText from a worker pthread
		var preloadedStageData:StageFile = StageData.getStageFile(song.stage);
		var preloadedJson:Dynamic = null;
		if (!notesOnly)
		try
		{
			var pPath:String = Paths.json('$folder/preload');
			#if MODS_ALLOWED
			var moddyFile:String = Paths.modsJson('$folder/preload');
			if (FileSystem.exists(moddyFile)) preloadedJson = Json.parse(File.getContent(moddyFile));
			else if (Paths.anyExists(pPath)) preloadedJson = Json.parse(Paths.readText(pPath));
			#else
			if (Assets.exists(pPath)) preloadedJson = Json.parse(Assets.getText(pPath));
			#end
		}
		catch (_:Dynamic) {}
		new Future<Bool>(() -> {
			// LOAD NOTE IMAGE
			var noteSkin:String = Note.defaultNoteSkin;
			if(PlayState.SONG.arrowSkin != null && PlayState.SONG.arrowSkin.length > 1) noteSkin = PlayState.SONG.arrowSkin;
	
			var customSkin:String = noteSkin + Note.getNoteSkinPostfix();
			if(Paths.fileExists('images/$customSkin.png', IMAGE)) noteSkin = customSkin;
			imagesToPrepare.push(noteSkin);
			//

			// LOAD NOTE SPLASH IMAGE
			if (!notesOnly || ClientPrefs.data.splashAlpha > 0)
			{
				var noteSplash:String = NoteSplash.defaultNoteSplash;
				if(PlayState.SONG.splashSkin != null && PlayState.SONG.splashSkin.length > 0) noteSplash = PlayState.SONG.splashSkin;
				else noteSplash += NoteSplash.getSplashSkinPostfix();
				imagesToPrepare.push(noteSplash);
			}

			// in notes only mode skip countdown/rating/combo sprites (keep only countdown audio cues)
			prepare(
				notesOnly ? [] : ['ready', 'set', 'go', 'sick', 'good', 'bad', 'shit', 'num0', 'num1', 'num2', 'num3', 'num4', 'num5', 'num6', 'num7', 'num8', 'num9'],
				['intro3', 'intro2', 'intro1', 'introGo']
			);

			try
			{
				var json:Dynamic = preloadedJson;

				if(json != null)
				{
					var imgs:Array<String> = [];
					var snds:Array<String> = [];
					var mscs:Array<String> = [];
					for (asset in Reflect.fields(json))
					{
						var filters:Int = Reflect.field(json, asset);
						var asset = asset.trim();

						if(filters < 0 || StageData.validateVisibility(filters))
						{
							if(asset.startsWith('images/'))
								imgs.push(asset.substr('images/'.length));
							else if(asset.startsWith('sounds/'))
								snds.push(asset.substr('sounds/'.length));
							else if(asset.startsWith('music/'))
								mscs.push(asset.substr('music/'.length));
						}
					}
					prepare(imgs, snds, mscs);
				}
			}
			catch(e:Dynamic) {}
			return true;
		}, isIntrusive)
		.then((_) -> new Future<Bool>(() -> {
			var stageData:StageFile = preloadedStageData;
			if (!notesOnly && stageData != null)
			{
				var imgs:Array<String> = [];
				var snds:Array<String> = [];
				var mscs:Array<String> = [];
				if(stageData.preload != null)
				{
					for (asset in Reflect.fields(stageData.preload))
					{
						var filters:Int = Reflect.field(stageData.preload, asset);
						var asset = asset.trim();

						if(filters < 0 || StageData.validateVisibility(filters))
						{
							if(asset.startsWith('images/'))
								imgs.push(asset.substr('images/'.length));
							else if(asset.startsWith('sounds/'))
								snds.push(asset.substr('sounds/'.length));
							else if(asset.startsWith('music/'))
								mscs.push(asset.substr('music/'.length));
						}
					}
				}
				
				if (stageData.objects != null)
				{
					for (sprite in stageData.objects)
					{
						if(sprite.type == 'sprite' || sprite.type == 'animatedSprite')
							if((sprite.filters < 0 || StageData.validateVisibility(sprite.filters)) && !imgs.contains(sprite.image))
								imgs.push(sprite.image);
					}
				}
				prepare(imgs, snds, mscs);
			}

			// discover dynamic heavy-song assets: chart/events.json, noteTypes, scripts, pixel UI, shaders, pause/hitsound
			var extraChars:Array<String> = [];
			var customEvents:Array<String> = [];
			var customNoteTypes:Array<String> = [];
			var shadersToWarm:Array<String> = [];
			var scriptImgs:Array<String> = ['alphabet'];
			var scriptSnds:Array<String> = [];
			var scriptMscs:Array<String> = [];

			if (ClientPrefs.data.hitsoundVolume > 0) scriptSnds.push('hitsound');
			if (!ClientPrefs.data.ghostTapping)
			{
				scriptSnds.push('missnote1');
				scriptSnds.push('missnote2');
				scriptSnds.push('missnote3');
			}
			// pauseMusic is now streamed on demand in PauseSubState (saves ~40-80 MB PCM on every song)

			if (stageData != null && stageData.isPixelStage == true)
			{
				var pxList:Array<String> = notesOnly
					? ['pixelUI/NOTE_assets', 'pixelUI/NOTE_assetsENDS']
					: ['pixelUI/ready-pixel', 'pixelUI/set-pixel', 'pixelUI/date-pixel', 'pixelUI/sick-pixel', 'pixelUI/good-pixel', 'pixelUI/bad-pixel', 'pixelUI/shit-pixel', 'pixelUI/NOTE_assets', 'pixelUI/NOTE_assetsENDS', 'pixelUI/noteSplashes'];
				if (notesOnly && ClientPrefs.data.splashAlpha > 0) pxList.push('pixelUI/noteSplashes');
				for (px in pxList)
					scriptImgs.push(px);
				if (!notesOnly)
					for (n in 0...10)
						scriptImgs.push('pixelUI/num$n-pixel');
			}

			collectChartAndEventsAssets(song, folder, extraChars, scriptSnds, customEvents, customNoteTypes);
			if (notesOnly)
			{
				extraChars = [];
				customEvents = [];
				for (nt in customNoteTypes)
				{
					scriptImgs.push(nt);
					scriptImgs.push('custom_notetypes/$nt');
				}
			}
			else
			{
			for (nt in customNoteTypes)
			{
				scriptImgs.push(nt);
				scriptImgs.push('custom_notetypes/$nt');
				collectScriptAssets('custom_notetypes/$nt', scriptImgs, scriptSnds, scriptMscs, extraChars, shadersToWarm);
			}
			for (ev in customEvents)
				collectScriptAssets('custom_events/$ev', scriptImgs, scriptSnds, scriptMscs, extraChars, shadersToWarm);

			if (song.stage != null && song.stage.length > 0)
				collectScriptAssets('stages/' + song.stage, scriptImgs, scriptSnds, scriptMscs, extraChars, shadersToWarm);

			if (song.stage == 'sserafim' || folder == 'spaghetti')
			{
				for (sImg in [
					'bg', 'floor', 'back-tables', 'back-stools', 'truck-stuff', 'truck-door', 'front-stool',
					'lights/back-light-color', 'lights/back-light-white', 'lights/truck-light1', 'lights/truck-light2',
					'dust/dustMid', 'dust/dustBack', 'cutscene/floor-cutscene', 'cutscene/counter-stretch',
					'cutscene/burger-cutscene', 'cutscene/gfGetUpBody', 'cutscene/yunjinIntro',
					'sserafim-lipsync-strip', 'sserafim-lipsync-yunjin-strip',
					'cutscene/gfGetUp/spritemap', 'cutscene/bfGetUp/spritemap',
					'characters/sserafim/yunjin/spritemap', 'characters/sserafim/chaewon/spritemap',
					'characters/sserafim/kazuha/spritemap', 'characters/sserafim/eunchae/spritemap',
					'characters/sserafim/sakura/spritemap'
				])
				{
					if (!scriptImgs.contains(sImg)) scriptImgs.push(sImg);
				}
				if (!snapOnlineMatch && !scriptImgs.contains('cutscene/cutsceneMain/spritemap'))
					scriptImgs.push('cutscene/cutsceneMain/spritemap');
				for (sChar in ['sserafim-yunjin', 'sserafim-chaewon', 'sserafim-eunchae'])
				{
					if (!extraChars.contains(sChar)) extraChars.push(sChar);
				}
				for (sh in ['sserafim', 'piso'])
				{
					if (!shadersToWarm.contains(sh)) shadersToWarm.push(sh);
				}
			}

			if (snapOnlineSkins.length > 0)
			{
				for (sk in snapOnlineSkins)
				{
					if (!extraChars.contains(sk)) extraChars.push(sk);
				}
			}

			collectScriptsInDirectory('data/$folder/', scriptImgs, scriptSnds, scriptMscs, extraChars, shadersToWarm);
			collectScriptsInDirectory('scripts/', scriptImgs, scriptSnds, scriptMscs, extraChars, shadersToWarm);
			warmShaderCache(shadersToWarm);
			} // end !notesOnly

			prepare(scriptImgs, scriptSnds, scriptMscs);

			var internalSongSlug:String = (song != null && song.song != null && song.song.trim().length > 0) ? Paths.formatToSongPath(song.song) : folder;
			var activeVtLd:String = (backend.VSliceModCompat.activeVoiceTrack != null) ? backend.VSliceModCompat.activeVoiceTrack.trim() : '';
			var activeVtLdLow:String = activeVtLd.toLowerCase();
			var hasVtLd:Bool = (activeVtLdLow.length > 0 && activeVtLdLow != 'default');
			var vtInstQueued = false;
			if (hasVtLd)
			{
				if (Paths.fileExists('$folder/Inst-$activeVtLd.${Paths.SOUND_EXT}', SOUND, false, 'songs'))
				{
					songsToPrepare.push('$folder/Inst-$activeVtLd');
					vtInstQueued = true;
				}
				else if (internalSongSlug.length > 0 && internalSongSlug != folder && Paths.fileExists('$internalSongSlug/Inst-$activeVtLd.${Paths.SOUND_EXT}', SOUND, false, 'songs'))
				{
					songsToPrepare.push('$internalSongSlug/Inst-$activeVtLd');
					vtInstQueued = true;
				}
				else if (activeVtLdLow != activeVtLd && Paths.fileExists('$folder/Inst-$activeVtLdLow.${Paths.SOUND_EXT}', SOUND, false, 'songs'))
				{
					songsToPrepare.push('$folder/Inst-$activeVtLdLow');
					vtInstQueued = true;
				}
			}
			if (!vtInstQueued)
			{
				songsToPrepare.push('$folder/Inst');
				if (internalSongSlug.length > 0 && internalSongSlug != folder)
					songsToPrepare.push('$internalSongSlug/Inst');
			}

			var player1:String = song.player1;
			var player2:String = song.player2;
			var gfVersion:String = song.gfVersion;
			var prefixVocals:String = song.needsVoices ? '$internalSongSlug/Voices' : null;
			if (gfVersion == null) gfVersion = 'gf';

			dontPreloadDefaultVoices = false;
			preloadCharacter(player1, prefixVocals, notesOnly);
			if (!dontPreloadDefaultVoices && prefixVocals != null)
			{
				var queuedVtVoices = false;
				if (hasVtLd)
				{
					var hasPVt:Bool = Paths.fileExists('$prefixVocals-Player-$activeVtLd.${Paths.SOUND_EXT}', SOUND, false, 'songs');
					var hasOVt:Bool = Paths.fileExists('$prefixVocals-Opponent-$activeVtLd.${Paths.SOUND_EXT}', SOUND, false, 'songs');
					var pKeyVt:String = hasPVt ? '$prefixVocals-Player-$activeVtLd' : ((activeVtLdLow != activeVtLd && Paths.fileExists('$prefixVocals-Player-$activeVtLdLow.${Paths.SOUND_EXT}', SOUND, false, 'songs')) ? '$prefixVocals-Player-$activeVtLdLow' : null);
					var oKeyVt:String = hasOVt ? '$prefixVocals-Opponent-$activeVtLd' : ((activeVtLdLow != activeVtLd && Paths.fileExists('$prefixVocals-Opponent-$activeVtLdLow.${Paths.SOUND_EXT}', SOUND, false, 'songs')) ? '$prefixVocals-Opponent-$activeVtLdLow' : null);
					if (pKeyVt != null) { songsToPrepare.push(pKeyVt); queuedVtVoices = true; }
					if (oKeyVt != null) { songsToPrepare.push(oKeyVt); queuedVtVoices = true; }
				}
				if (!queuedVtVoices)
				{
					var hasPlayerV:Bool = Paths.fileExists('$prefixVocals-Player.${Paths.SOUND_EXT}', SOUND, false, 'songs');
					var hasOppV:Bool = Paths.fileExists('$prefixVocals-Opponent.${Paths.SOUND_EXT}', SOUND, false, 'songs');
					if (hasPlayerV) songsToPrepare.push('$prefixVocals-Player');
					if (hasOppV) songsToPrepare.push('$prefixVocals-Opponent');
					if (!hasPlayerV && !hasOppV)
					{
						if (Paths.fileExists('$prefixVocals.${Paths.SOUND_EXT}', SOUND, false, 'songs'))
							songsToPrepare.push(prefixVocals);
						else if (internalSongSlug != folder && Paths.fileExists('$folder/Voices.${Paths.SOUND_EXT}', SOUND, false, 'songs'))
							songsToPrepare.push('$folder/Voices');
					}
				}
			}

			if (notesOnly)
			{
				if (player2 != null && player2 != player1)
					try { preloadCharacter(player2, prefixVocals, true); } catch (_:Dynamic) {}
				finishPrepare();
				return true;
			}

			var queuedChars:Array<String> = [player1];
			var preloadOpponent:Bool = (player2 != null && !queuedChars.contains(player2));
			if (preloadOpponent) queuedChars.push(player2);
			var preloadGF:Bool = (stageData == null || !stageData.hide_girlfriend) && gfVersion != null && !queuedChars.contains(gfVersion);
			if (preloadGF) queuedChars.push(gfVersion);

			var extraCharQueue:Array<String> = [];
			#if android
			var maxEagerExtraChars:Int = mobile.StorageUtil.isLowRamDevice() ? 4 : 10;
			#end
			for (ec in extraChars)
			{
				if (ec != null && ec.length > 0 && !queuedChars.contains(ec))
				{
					#if android
					if (extraCharQueue.length >= maxEagerExtraChars)
						continue;
					#end
					queuedChars.push(ec);
					extraCharQueue.push(ec);
				}
			}
			// Also preload bf-dead for instant GameOver response when entering via loading screen
			// Skip on low-RAM Android to save ~61 MB+ VRAM/RAM; GameOverSubstate loads it on demand.
			if (intrusive && !queuedChars.contains('bf-dead') #if android && !mobile.StorageUtil.isLowRamDevice() #end)
			{
				queuedChars.push('bf-dead');
				extraCharQueue.push('bf-dead');
			}

			#if android
			// on Android, run character JSON discovery sequentially inside this future to avoid concurrent VSlice/OpenFL pthread SIGSEGV
			if (preloadOpponent) try { preloadCharacter(player2, prefixVocals); } catch (_:Dynamic) {}
			if (preloadGF) try { preloadCharacter(gfVersion); } catch (_:Dynamic) {}
			for (extraChar in extraCharQueue)
				try { preloadCharacter(extraChar, prefixVocals); } catch (_:Dynamic) {}
			finishPrepare();
			#else
			mutex.acquire();
			if (preloadOpponent) threadsMax++;
			if (preloadGF) threadsMax++;
			threadsMax += extraCharQueue.length;
			var noExtraThreads = (threadsMax == 0);
			mutex.release();

			if (preloadOpponent)
			{
				threadPool.run(() -> {
					try { preloadCharacter(player2, prefixVocals); } catch (e:Dynamic) {}
					completedThread();
				});
			}
			if (preloadGF)
			{
				threadPool.run(() -> {
					try { preloadCharacter(gfVersion); } catch (e:Dynamic) {}
					completedThread();
				});
			}
			for (extraChar in extraCharQueue)
			{
				threadPool.run(() -> {
					try { preloadCharacter(extraChar, prefixVocals); } catch (e:Dynamic) {}
					completedThread();
				});
			}

			if (noExtraThreads)
				finishPrepare();
			#end
			return true;
		}, isIntrusive))
		.onError((err:Dynamic) -> {
			trace('ERROR! while preparing song: $err');
			finishPrepare();
		});
	}

	static function collectChartAndEventsAssets(song:SwagSong, folder:String, extraChars:Array<String>, snds:Array<String>, customEvents:Array<String>, noteTypes:Array<String>)
	{
		if (song == null) return;

		if (song.notes != null)
		{
			for (section in song.notes)
			{
				if (section == null || section.sectionNotes == null) continue;
				for (n in section.sectionNotes)
				{
					if (n != null && n.length > 3 && Std.isOfType(n[3], String))
					{
						var nt = Std.string(n[3]).trim();
						if (nt.length > 0 && !noteTypes.contains(nt))
							noteTypes.push(nt);
					}
				}
			}
		}

		inline function scanEventTuple(evName:String, val1:String, val2:String)
		{
			if (evName == null) return;
			switch (evName)
			{
				case 'Change Character':
					if (val2 != null && val2.trim().length > 0 && !extraChars.contains(val2.trim()))
						extraChars.push(val2.trim());
				case 'Play Sound':
					if (val1 != null && val1.trim().length > 0 && !snds.contains(val1.trim()))
						snds.push(val1.trim());
				default:
					if (evName.trim().length > 0 && !customEvents.contains(evName.trim()))
						customEvents.push(evName.trim());
			}
		}

		inline function scanEventsArray(evList:Dynamic)
		{
			if (evList == null || !Std.isOfType(evList, Array)) return;
			var arr:Array<Dynamic> = cast evList;
			for (ev in arr)
			{
				if (ev == null || !Std.isOfType(ev, Array)) continue;
				var evArr:Array<Dynamic> = cast ev;
				if (evArr.length < 2) continue;
				if (Std.isOfType(evArr[1], Array))
				{
					var inner:Array<Dynamic> = cast evArr[1];
					for (item in inner)
					{
						if (item == null || !Std.isOfType(item, Array)) continue;
						var itemArr:Array<Dynamic> = cast item;
						if (itemArr.length < 1) continue;
						scanEventTuple(
							Std.string(itemArr[0]),
							itemArr.length > 1 && itemArr[1] != null ? Std.string(itemArr[1]) : null,
							itemArr.length > 2 && itemArr[2] != null ? Std.string(itemArr[2]) : null
						);
					}
				}
				else if (Std.isOfType(evArr[1], String))
				{
					// Legacy flat event format: [time, eventName, val1, val2]
					scanEventTuple(
						Std.string(evArr[1]),
						evArr.length > 2 && evArr[2] != null ? Std.string(evArr[2]) : null,
						evArr.length > 3 && evArr[3] != null ? Std.string(evArr[3]) : null
					);
				}
			}
		}

		scanEventsArray(song.events);

		try
		{
			var evJsonRaw:String = null;
			#if MODS_ALLOWED
			var modEvPath:String = Paths.modsJson('$folder/events');
			if (FileSystem.exists(modEvPath))
				evJsonRaw = File.getContent(modEvPath);
			#end
			if (evJsonRaw == null)
			{
				var sharedEvPath:String = Paths.json('$folder/events');
				if (Paths.fileExists('data/$folder/events.json', TEXT))
					evJsonRaw = Paths.readText(sharedEvPath);
			}
			if (evJsonRaw != null && evJsonRaw.length > 0)
			{
				var parsed:Dynamic = Json.parse(evJsonRaw);
				var evData:Dynamic = (parsed != null && parsed.song != null) ? parsed.song : parsed;
				if (evData != null && evData.events != null)
					scanEventsArray(evData.events);
			}
		}
		catch (_:Dynamic) {}
	}

	static function collectScriptAssets(baseRelPath:String, imgs:Array<String>, snds:Array<String>, mscs:Array<String>, extraChars:Array<String>, shaders:Array<String>)
	{
		for (ext in ['.lua', '.hx'])
		{
			var rel = baseRelPath + ext;
			for (folder in Mods.directoriesWithFile(Paths.getSharedPath(), rel))
			{
				try
				{
					var content = safeReadTextOnWorker(folder);
					if (content != null)
						scanScriptText(content, imgs, snds, mscs, extraChars, shaders);
				}
				catch (_:Dynamic) {}
			}
			#if MODS_ALLOWED
			var modPath = Paths.modFolders(rel);
			if (FileSystem.exists(modPath))
			{
				try
				{
					scanScriptText(File.getContent(modPath), imgs, snds, mscs, extraChars, shaders);
				}
				catch (_:Dynamic) {}
			}
			#end
		}
	}

	static function collectScriptsInDirectory(relDir:String, imgs:Array<String>, snds:Array<String>, mscs:Array<String>, extraChars:Array<String>, shaders:Array<String>)
	{
		#if sys
		var curSongSlug:String = (PlayState.SONG != null && PlayState.SONG.song != null) ? Paths.formatToSongPath(PlayState.SONG.song) : '';
		for (folder in Mods.directoriesWithFile(Paths.getSharedPath(), relDir))
		{
			try
			{
				var probeDir:String = (folder.length > 1 && (folder.endsWith('/') || folder.endsWith('\\'))) ? folder.substr(0, folder.length - 1) : folder;
				if (!FileSystem.exists(probeDir) || !FileSystem.isDirectory(probeDir)) continue;
				for (file in Mods.readSortedDirectory(probeDir))
				{
					var low = file.toLowerCase();
					if (low == 'shop.lua' && curSongSlug != 'shop')
						continue;
					if (low.endsWith('.lua') || low.endsWith('.hx'))
					{
						try
						{
							var beforeN:Int = imgs.length;
							var fullP:String = probeDir + '/' + file;
							var content = File.getContent(fullP);
							scanScriptText(content, imgs, snds, mscs, extraChars, shaders);
							if (relDir.startsWith('data/'))
								backend.DebugTrace.code('LD:SCRIPT', '$file +${imgs.length - beforeN} imgs');
						}
						catch (e:Dynamic)
						{
							if (relDir.startsWith('data/'))
								backend.DebugTrace.code('LD:SCRIPT_ERR', '$file err=$e');
						}
					}
				}
			}
			catch (_:Dynamic) {}
		}
		#end
	}

	static function scanScriptText(code:String, imgs:Array<String>, snds:Array<String>, mscs:Array<String>, extraChars:Array<String>, shaders:Array<String>)
	{
		if (code == null || code.length == 0) return;

		inline function pushUnique(arr:Array<String>, val:String)
		{
			if (val == null) return;
			var clean = val.trim();
			if (clean.length > 0 && !arr.contains(clean))
				arr.push(clean);
		}

		// Two-arg sprite/graphic calls: makeLuaSprite('tag', 'img', ...), loadGraphic('obj', 'img'), etc.
		var twoArgImgRe = ~/(?:makeLuaSprite|makeAnimatedLuaSprite|loadGraphic|loadFrames)\s*\(\s*['"][^'"]+['"]\s*,\s*['"]([^'"]+)['"]/g;
		var pos = 0;
		while (twoArgImgRe.matchSub(code, pos))
		{
			pushUnique(imgs, twoArgImgRe.matched(1));
			var mp = twoArgImgRe.matchedPos();
			pos = mp.pos + mp.len;
		}

		// Single-arg image calls
		var oneArgImgRe = ~/(?:precacheImage|Paths\.image|Paths\.getSparrowAtlas|Paths\.getPackerAtlas|Paths\.getAtlas)\s*\(\s*['"]([^'"]+)['"]/g;
		pos = 0;
		while (oneArgImgRe.matchSub(code, pos))
		{
			pushUnique(imgs, oneArgImgRe.matched(1));
			var mp = oneArgImgRe.matchedPos();
			pos = mp.pos + mp.len;
		}

		// Sounds
		var sndRe = ~/(?:precacheSound|playSound|Paths\.sound)\s*\(\s*['"]([^'"]+)['"]/g;
		pos = 0;
		while (sndRe.matchSub(code, pos))
		{
			pushUnique(snds, sndRe.matched(1));
			var mp = sndRe.matchedPos();
			pos = mp.pos + mp.len;
		}

		// Music
		var mscRe = ~/(?:precacheMusic|playMusic|Paths\.music)\s*\(\s*['"]([^'"]+)['"]/g;
		pos = 0;
		while (mscRe.matchSub(code, pos))
		{
			pushUnique(mscs, mscRe.matched(1));
			var mp = mscRe.matchedPos();
			pos = mp.pos + mp.len;
		}

		// Extra characters via addCharacterToList('char', ...)
		var charRe = ~/addCharacterToList\s*\(\s*['"]([^'"]+)['"]/g;
		pos = 0;
		while (charRe.matchSub(code, pos))
		{
			pushUnique(extraChars, charRe.matched(1));
			var mp = charRe.matchedPos();
			pos = mp.pos + mp.len;
		}

		// Shaders: initLuaShader('name'), createRuntimeShader('name'), setSpriteShader('obj', 'name'), ScriptedFlxRuntimeShader.init('name'), Paths.shaderFragment('name')
		var sh1Re = ~/(?:initLuaShader|createRuntimeShader|ScriptedFlxRuntimeShader\.init|Paths\.shaderFragment)\s*\(\s*['"]([^'"]+)['"]/g;
		pos = 0;
		while (sh1Re.matchSub(code, pos))
		{
			pushUnique(shaders, sh1Re.matched(1));
			var mp = sh1Re.matchedPos();
			pos = mp.pos + mp.len;
		}
		var sh2Re = ~/setSpriteShader\s*\(\s*['"][^'"]+['"]\s*,\s*['"]([^'"]+)['"]/g;
		pos = 0;
		while (sh2Re.matchSub(code, pos))
		{
			pushUnique(shaders, sh2Re.matched(1));
			var mp = sh2Re.matchedPos();
			pos = mp.pos + mp.len;
		}

		// Inline GLSL shaders inside scripts (Lua [[...]], HScript/V-Slice "..." / '...')
		if (ClientPrefs.data.shaders && code.indexOf('void main') >= 0 && (code.indexOf('gl_FragColor') >= 0 || code.indexOf('flixel_texture2D') >= 0))
			extractInlineShadersFromCode('inline_script', code);
	}

	static function extractInlineShadersFromCode(srcLabel:String, code:String)
	{
		if (code == null || code.length == 0) return;
		var idx:Int = 0;
		inline function tryQueueGlsl(raw:String)
		{
			if (raw == null || raw.length < 40) return;
			if (raw.indexOf('void main') < 0 || (raw.indexOf('gl_FragColor') < 0 && raw.indexOf('flixel_texture2D') < 0)) return;
			var unesc:String = raw.replace('\\n', '\n').replace('\\r', '\r').replace('\\t', '\t').replace('\\"', '"').replace("\\'", "'");
			try { shaders.ShaderCompat.transpileFragment(unesc); } catch (_:Dynamic) {}
			idx++;
			var sig:String = haxe.crypto.Md5.encode(unesc).substr(0, 8);
			queueShaderPrecompile('${srcLabel}_inline_${sig}', unesc, null);
		}
		// Match Lua long strings [[ ... ]] or [=[ ... ]=]
		var luaLongRe = ~/\[(=*)\[([\s\S]*?)\]\1\]/g;
		var pos:Int = 0;
		while (luaLongRe.matchSub(code, pos))
		{
			tryQueueGlsl(luaLongRe.matched(2));
			var mp = luaLongRe.matchedPos();
			pos = mp.pos + mp.len;
		}
		// Match multi-line or escaped single/double-quoted GLSL literals in HScript/V-Slice
		var strRe = ~/(?:"((?:\\.|[^"\\]){40,})"|'((?:\\.|[^'\\]){40,})')/g;
		pos = 0;
		while (strRe.matchSub(code, pos))
		{
			var m:String = strRe.matched(1);
			if (m == null) m = strRe.matched(2);
			tryQueueGlsl(m);
			var mp = strRe.matchedPos();
			pos = mp.pos + mp.len;
		}
	}

	static function queueShaderPrecompile(name:String, frag:String, vert:String)
	{
		if (name == null || name.length == 0) return;
		if ((frag == null || frag.length == 0) && (vert == null || vert.length == 0)) return;
		var key:String = name.toLowerCase();
		mutex.acquire();
		if (!_queuedShaderNames.exists(key))
		{
			_queuedShaderNames.set(key, true);
			pendingMainShaders.push({name: name, frag: frag, vert: vert});
		}
		mutex.release();
	}

	static function warmShaderCache(shaderNames:Array<String>)
	{
		if (!ClientPrefs.data.shaders) return;
		var names:Array<String> = (shaderNames != null) ? shaderNames.copy() : [];
		var folders:Array<String> = Mods.directoriesWithFile(Paths.getSharedPath(), 'shaders/');
		#if (MODS_ALLOWED && sys)
		var modDir:String = Mods.currentModDirectory;
		if (modDir != null && modDir.length > 0)
		{
			var directCount:Int = 0;
			function scanFragDir(dir:String, depth:Int)
			{
				if (depth > 5 || directCount >= 64) return;
				try
				{
					for (entry in FileSystem.readDirectory(dir))
					{
						if (directCount >= 64) break;
						if (entry.startsWith('.')) continue;
						var full:String = dir + entry;
						if (FileSystem.isDirectory(full))
						{
							scanFragDir(full + '/', depth + 1);
						}
						else if (entry.toLowerCase().endsWith('.frag'))
						{
							var bn:String = entry.substr(0, entry.length - 5);
							var vPath:String = full.substr(0, full.length - 5) + '.vert';
							var frag:String = safeReadTextOnWorker(full);
							var vert:String = FileSystem.exists(vPath) ? safeReadTextOnWorker(vPath) : null;
							if (frag != null) shaders.ShaderCompat.transpileFragment(frag);
							if (vert != null) shaders.ShaderCompat.transpileVertex(vert);
							if (frag != null || vert != null)
							{
								queueShaderPrecompile(bn, frag, vert);
								directCount++;
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}

			var shaderModRoots:Array<String> = [];
			if (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0)
				shaderModRoots.push(Mods.onlineModCacheRoot.endsWith('/') ? Mods.onlineModCacheRoot.substr(0, Mods.onlineModCacheRoot.length - 1) : Mods.onlineModCacheRoot);
			if (!Mods.onlineStrictCacheOnly)
				shaderModRoots.push(Paths.mods(modDir));
			for (subSh in ['/shaders/', '/shared/shaders/', '/preload/shaders/'])
			{
				for (smRoot in shaderModRoots)
				{
					var localShaders:String = smRoot + subSh;
					if (FileSystem.exists(localShaders) && FileSystem.isDirectory(localShaders))
					{
						folders.remove(localShaders);
						folders.insert(0, localShaders);
						scanFragDir(localShaders, 0);
					}
				}
			}

			// Also scan V-Slice / HScript scripts/shaders/*.hxc for inline GLSL shaders
			var inlineCount:Int = 0;
			for (subSc in ['/scripts/shaders/', '/shared/scripts/shaders/', '/preload/scripts/shaders/'])
			for (smRoot in shaderModRoots)
			{
				var scDir:String = smRoot + subSc;
				if (!FileSystem.exists(scDir) || !FileSystem.isDirectory(scDir)) continue;
				try
				{
					for (entry in FileSystem.readDirectory(scDir))
					{
						if (inlineCount >= 32) break;
						var low:String = entry.toLowerCase();
						if (!low.endsWith('.hxc') && !low.endsWith('.hx')) continue;
						var full:String = scDir + entry;
						if (FileSystem.isDirectory(full)) continue;
						var txt:String = safeReadTextOnWorker(full);
						if (txt != null && txt.indexOf('void main') >= 0)
						{
							extractInlineShadersFromCode(haxe.io.Path.withoutExtension(entry), txt);
							inlineCount++;
						}
					}
				}
				catch (_:Dynamic) {}
			}
		}
		#end
		if (names.length == 0) return;
		for (name in names)
		{
			try
			{
				for (folder in folders)
				{
					var fragPath:String = states.PlayState.findShaderFile(folder, name, 'frag');
					var vertPath:String = states.PlayState.findShaderFile(folder, name, 'vert');
					var frag:String = (fragPath != null) ? safeReadTextOnWorker(fragPath) : null;
					var vert:String = (vertPath != null) ? safeReadTextOnWorker(vertPath) : null;
					if (frag != null)
						shaders.ShaderCompat.transpileFragment(frag);
					if (vert != null)
						shaders.ShaderCompat.transpileVertex(vert);
					if (frag != null || vert != null)
					{
						queueShaderPrecompile(name, frag, vert);
						break;
					}
				}
			}
			catch (_:Dynamic) {}
		}
	}

	public static function clearInvalids()
	{
		clearInvalidFrom(imagesToPrepare, 'images', '.png', IMAGE);
		clearInvalidFrom(soundsToPrepare, 'sounds', '.${Paths.SOUND_EXT}', SOUND);
		clearInvalidFrom(musicToPrepare, 'music', '.${Paths.SOUND_EXT}', SOUND);
		clearInvalidFrom(songsToPrepare, 'songs', '.${Paths.SOUND_EXT}', SOUND, 'songs');

		for (arr in [imagesToPrepare, soundsToPrepare, musicToPrepare, songsToPrepare])
		{
			while (arr.contains(null))
				arr.remove(null);

			var seen:Map<String, Bool> = new Map();
			var i = 0;
			while (i < arr.length)
			{
				if (seen.exists(arr[i]))
					arr.splice(i, 1);
				else
				{
					seen.set(arr[i], true);
					i++;
				}
			}
		}
	}

	static function clearInvalidFrom(arr:Array<String>, prefix:String, ext:String, type:AssetType, ?parentFolder:String = null)
	{
		for (folder in arr.copy())
		{
			var nam = folder.trim();
			if(nam.endsWith('/'))
			{
				for (subfolder in Mods.directoriesWithFile(Paths.getSharedPath(), '$prefix/$nam'))
				{
					for (file in FileSystem.readDirectory(subfolder))
					{
						if(file.endsWith(ext))
						{
							var toAdd:String = nam + haxe.io.Path.withoutExtension(file);
							if(!arr.contains(toAdd)) arr.push(toAdd);
						}
					}
				}

				//trace('Folder detected! ' + folder);
			}
		}

		var i = 0;
		while(i < arr.length)
		{

			var member:String = arr[i];
			var myKey = '$prefix/$member$ext';
			if(parentFolder == 'songs') myKey = '$member$ext';

			//trace('attempting on $prefix: $myKey');
			var doTrace = false;
			if(member.endsWith('/') || (!Paths.fileExists(myKey, type, false, parentFolder) && (doTrace = true)))
			{
				arr.remove(member);
				if(doTrace)
				{
					trace('Removed invalid $prefix: $member');
					if (prefix == 'images')
						backend.DebugTrace.code('LD:DROP', '$myKey mod=${Mods.currentModDirectory}');
				}
			}
			else i++;
		}
	}

	public static function startThreads(?modDir:String)
	{
		loadMax = imagesToPrepare.length + soundsToPrepare.length + musicToPrepare.length + songsToPrepare.length;
		loaded = 0;
		decodeTotal = imagesToPrepare.length;
		decodedCount = 0;
		backend.DebugTrace.code('LD:QUEUE', 'imgs=${imagesToPrepare.length} snds=${soundsToPrepare.length} mscs=${musicToPrepare.length} songs=${songsToPrepare.length} mod=$modDir');

		//then start threads
		_threadFunc(modDir);
	}

	static function _threadFunc(?modDir:String)
	{
		_ensurePool();
		for (sound in soundsToPrepare) initThread(() -> preloadSound('sounds/$sound', null, true, false), 'sound $sound');
		for (music in musicToPrepare) initThread(() -> preloadSound('music/$music', null, true, false), 'music $music');
		for (song in songsToPrepare) initThread(() -> preloadSound(song, 'songs', true, false), 'song $song');

		// for images, they get to have their own thread
		for (image in imagesToPrepare) initThread(() -> preloadGraphic(image, modDir), 'image $image');
	}

	static function initThread(func:Void->Dynamic, traceData:String)
	{
		// trace('scheduled $func in threadPool');
		var session:Int = loadSessionId;
		#if debug
		var threadSchedule = Sys.time();
		#end
		threadPool.run(() -> {
			if (session != loadSessionId) return;
			#if debug
			var threadStart = Sys.time();
			trace('$traceData took ${threadStart - threadSchedule}s to start preloading');
			#end

			try {
				if (func() != null) {
					#if debug
					var diff = Sys.time() - threadStart;
					trace('finished preloading $traceData in ${diff}s');
					#end
				} else trace('ERROR! fail on preloading $traceData ');
			}
			catch(e:Dynamic) {
				trace('ERROR! fail on preloading $traceData: $e');
			}
			mutex.acquire();
			if (session == loadSessionId)
			{
				loaded++;
				lastLoadedAsset = traceData;
			}
			mutex.release();
		});
	}

	inline private static function preloadCharacter(char:String, ?prefixVocals:String, vocalsOnly:Bool = false)
	{
		try
		{
			var path:String = Paths.getPath('characters/$char.json', TEXT);
			var character:Dynamic = null;
			var rawCharTxt:String = safeReadTextOnWorker(path);
			if (rawCharTxt != null && rawCharTxt.length > 0)
				character = Json.parse(rawCharTxt);
			else if (backend.VSliceModCompat.isActive())
			{
				mutex.acquire();
				try { character = backend.VSliceModCompat.tryLoadCharacterJson(char); } catch (_:Dynamic) { character = null; }
				mutex.release();
			}
			if (character == null) return;

			var imgs:Array<String> = [];
			var snds:Array<String> = [];

			var isAnimateAtlas = false;
			if (vocalsOnly)
			{
				// skip character spritesheets, spritemaps & health icons in notes only mode
			}
			else if (character.healthicon != null && Std.string(character.healthicon).length > 0)
			{
				var iconName = Std.string(character.healthicon);
				if (Paths.fileExists('images/icons/' + iconName + '.png', IMAGE))
					imgs.push('icons/' + iconName);
				else
					imgs.push('icons/icon-' + iconName);
			}
			var img:String = vocalsOnly ? null : character.image;
			if (img != null)
			{
			img = img.trim();
			#if flxanimate
			var animToFind:String = Paths.getPath('images/$img/Animation.json', TEXT);
			if (Paths.anyExists(animToFind, TEXT))
				isAnimateAtlas = true;
			#end

			if(!isAnimateAtlas)
			{
				var split:Array<String> = img.split(',');
				for (file in split)
				{
					imgs.push(file.trim());
				}
			}
			#if flxanimate
			else
			{
				for (i in 0...10)
				{
					var st = '$i';
					if(i == 0) st = '';
	
					if(Paths.fileExists('images/$img/spritemap$st.png', IMAGE))
					{
						//trace('found Sprite PNG');
						imgs.push('$img/spritemap$st');
						break;
					}
				}
			}
			#end
			} // end !vocalsOnly
	
			var hasCustomVocalsFile:Bool = false;
			if (prefixVocals != null && character.vocals_file != null && character.vocals_file.length > 0)
			{
				var customVocKey:String = prefixVocals + "-" + character.vocals_file;
				if (Paths.fileExists('$customVocKey.${Paths.SOUND_EXT}', SOUND, false, 'songs'))
				{
					snds.push(customVocKey);
					hasCustomVocalsFile = true;
				}
			}

			mutex.acquire();
			for (i in imgs)
				imagesToPrepare.push(i);
			for (s in snds)
				songsToPrepare.push(s);
			if (hasCustomVocalsFile && char == PlayState.SONG.player1)
				dontPreloadDefaultVoices = true;
			mutex.release();
		}
		catch(e:haxe.Exception)
		{
			trace(e.details());
		}
	}

	// locked sound loader: worker threads only do pure disk File.getBytes I/O and hand off
	// decoding to checkLoaded on the main thread so liblime CFFI never races hxcpp Stop-The-World GC
	static function preloadSound(key:String, ?path:String, ?modsAllowed:Bool = true, ?beepOnNull:Bool = true):Null<Sound>
	{
		var session:Int = loadSessionId;
		var translatedKey = Language.getFileTranslation(key) + '.${Paths.SOUND_EXT}';
		var file:String = Paths.getPath(translatedKey, SOUND, path, modsAllowed);

		// When audioStreaming is active, PlayState opens a dedicated VorbisFile stream for song/music OGG tracks;
		// skipping preload here avoids reading the whole OGG or caching a duplicate stream.
		if (Paths.isAudioStreamingEnabled() && (path == 'songs' || path == 'music') && file != null && file.toLowerCase().endsWith('.ogg'))
			return null;

		if (_preExistingSoundKeys.exists(file))
		{
			mutex.acquire();
			if (!Paths.localTrackedAssets.contains(file))
				Paths.localTrackedAssets.push(file);
			mutex.release();
			return null;
		}

		var baseFile:String = null;
		#if MODS_ALLOWED
		if (modsAllowed && !Paths.bypassMods)
		{
			var candBase:String = Paths.getPath(translatedKey, SOUND, path, false);
			if (candBase != file) baseFile = candBase;
		}
		#end

		waitPendingSoundsSlot(session);
		if (session != loadSessionId) return null;

		var rawBytes:haxe.io.Bytes = null;
		#if sys
		try
		{
			if (FileSystem.exists(file))
				rawBytes = sys.io.File.getBytes(file);
			else if (baseFile != null && FileSystem.exists(baseFile))
				rawBytes = sys.io.File.getBytes(baseFile);
		}
		catch (_:Dynamic) { rawBytes = null; }
		#end

		#if cpp
		var pcmPtr:cpp.UInt64 = 0;
		var pcmLen:Int = 0;
		var pcmCh:Int = 0;
		var pcmRate:Int = 0;
		var usedFile:String = (rawBytes != null && FileSystem.exists(file)) ? file : (baseFile != null ? baseFile : file);
		if (!Paths.isAudioStreamingEnabled() && rawBytes != null && usedFile != null && usedFile.toLowerCase().endsWith('.ogg'))
		{
			var dec = backend.NativeImageDecode.decodeOggOffThread(rawBytes);
			if (dec != null)
			{
				pcmPtr = dec.ptr;
				pcmLen = dec.byteLen;
				pcmCh = dec.channels;
				pcmRate = dec.sampleRate;
				rawBytes = null;
			}
		}
		var queued = false;
		mutex.acquire();
		if (session == loadSessionId)
		{
			pendingMainSounds.push({file: file, baseFile: baseFile, bytes: rawBytes, cneId: null, label: null, pcmPtr: pcmPtr, pcmLen: pcmLen, pcmCh: pcmCh, pcmRate: pcmRate});
			queued = true;
		}
		mutex.release();
		if (!queued && pcmPtr != 0) backend.NativeImageDecode.freePcmAsync(pcmPtr);
		#else
		mutex.acquire();
		if (session == loadSessionId)
			pendingMainSounds.push({file: file, baseFile: baseFile, bytes: rawBytes, cneId: null, label: null});
		mutex.release();
		#end
		return null;
	}

	static function enqueueAtlasPrebuild(cacheKey:String)
	{
		if (cacheKey == null) return;
		mutex.acquire();
		var xTxt:String = _pendingXmlByCacheKey.get(cacheKey);
		if (xTxt != null)
		{
			_pendingXmlByCacheKey.remove(cacheKey);
			pendingMainAtlases.push({cacheKey: cacheKey, xml: xTxt});
		}
		mutex.release();
	}

	static function preloadGraphic(key:String, ?modDir:String):Null<Bool>
	{
		try {
			var requestKey = 'images/$key';
			#if TRANSLATIONS_ALLOWED requestKey = Language.getFileTranslation(requestKey); #end
			if(requestKey.lastIndexOf('.') < 0) requestKey += '.png';
			var activeMod:String = (modDir != null) ? modDir : ((Mods.currentModDirectory != null) ? Mods.currentModDirectory : '');
			// match Paths.image cacheKey format 1:1 so preloaded mod/online textures achieve cache hit rate
			var cacheKey:String = requestKey;
			if (Paths.bypassMods)
				cacheKey = '__base__::$requestKey';
			else
			{
				#if MODS_ALLOWED
				if (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0)
					cacheKey = '__cache__${Mods.onlineModCacheRoot}::${activeMod}::$requestKey';
				else #end if (activeMod.length > 0)
					cacheKey = '$activeMod::$requestKey';
			}

			if (_preExistingImageKeys.exists(cacheKey))
			{
				mutex.acquire();
				if (!Paths.localTrackedAssets.contains(cacheKey))
					Paths.localTrackedAssets.push(cacheKey);
				decodedCount++;
				mutex.release();
				return true;
			}

			var file:String = Paths.getPath(requestKey, IMAGE);
			#if sys
			if (FileSystem.exists(file))
			{
				var session:Int = loadSessionId;
				if (!cacheKey.contains('icons/'))
				{
					var xmlSibling:String = haxe.io.Path.withoutExtension(file) + '.xml';
					if (FileSystem.exists(xmlSibling))
					{
						try
						{
							var xTxt:String = File.getContent(xmlSibling);
							if (xTxt != null && xTxt.contains('<SubTexture'))
							{
								mutex.acquire();
								if (session == loadSessionId)
									_pendingXmlByCacheKey.set(cacheKey, xTxt);
								mutex.release();
							}
						}
						catch (_:Dynamic) {}
					}
				}
				waitImageQueueSlot(session);
				if (session != loadSessionId) return null;
				var bytes:haxe.io.Bytes = sys.io.File.getBytes(file);
				var usedNative = false;
				#if cpp
				if (bytes != null && canUseNativeOffThread(cacheKey, null))
				{
					var probe = backend.NativeImageDecode.probeSize(bytes);
					var isGiant:Bool = (probe != null && (probe.w : Float) * (probe.h : Float) >= 16777216.0);
					if (acquireNativeDecodeSlot(session, isGiant))
					{
						var nat = null;
						var wt0:Float = haxe.Timer.stamp();
						var maxDim:Int = (_cachedMaxTexDim > 0) ? _cachedMaxTexDim : 8192;
						try { nat = backend.NativeImageDecode.decodeLargeOffThread(bytes, 131072, maxDim); }
						catch (_:Dynamic) { nat = null; }
						releaseNativeDecodeSlot();
						if (session != loadSessionId)
						{
							if (nat != null) backend.NativeImageDecode.freePixels(nat.ptr);
							return null;
						}
						if (nat != null)
						{
							var wMs:Float = (haxe.Timer.stamp() - wt0) * 1000.0;
							bytes = null;
							mutex.acquire();
							if (session == loadSessionId)
							{
								if (requestedNativeBitmaps.exists(cacheKey)) decodedCount++;
								requestedNativeBitmaps.set(cacheKey, {ptr: nat.ptr, w: nat.w, h: nat.h, workerDecodeMs: wMs, cneId: null});
								pendingNativeImages++;
								usedNative = true;
							}
							mutex.release();
							if (!usedNative) backend.NativeImageDecode.freePixels(nat.ptr);
							return true;
						}
					}
				}
				#end
				var decImg:lime.graphics.Image = null;
				mutex.acquire();
				if (session == loadSessionId)
				{
					if (requestedBitmapBytes.exists(cacheKey)) decodedCount++;
					requestedBitmapBytes.set(cacheKey, {bytes: bytes, image: decImg, file: file, isAsset: false});
					if (decImg != null || bytes != null) pendingDecodedImages++;
					originalBitmapKeys.set(cacheKey, cacheKey);
				}
				mutex.release();
				return true;
			}
			#end
			if (OpenFlAssets.exists(file, IMAGE))
			{
				mutex.acquire();
				if (requestedBitmapBytes.exists(cacheKey)) decodedCount++;
				requestedBitmapBytes.set(cacheKey, {bytes: null, image: null, file: file, isAsset: true});
				originalBitmapKeys.set(cacheKey, cacheKey);
				mutex.release();
				return true;
			}
			trace('no such image $key exists');
			backend.DebugTrace.code('LD:MISS', '$key file=$file mod=$activeMod');
		}
		catch(e:haxe.Exception)
		{
			trace('ERROR! fail on preloading image $key');
		}

		mutex.acquire();
		decodedCount++;
		mutex.release();
		return null;
	}
	
	#if cpp
	@:functionCode('
		return std::thread::hardware_concurrency();
    	')
	@:noCompletion
    	public static function getCPUThreadsCount():Int
    	{
        	return -1;
    	}
    	#end
}
