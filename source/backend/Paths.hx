package backend;

import flixel.graphics.frames.FlxFrame.FlxFrameAngle;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.graphics.FlxGraphic;
import flixel.math.FlxRect;
import flixel.system.FlxAssets;

import openfl.display.BitmapData;
import openfl.display3D.textures.RectangleTexture;
import openfl.utils.AssetType;
import openfl.utils.Assets as OpenFlAssets;
import openfl.system.System;
import openfl.geom.Matrix;
import openfl.geom.Rectangle;

import lime.utils.Assets;
import flash.media.Sound;

import haxe.Json;

#if MODS_ALLOWED
import backend.Mods;
#end

@:access(openfl.display.BitmapData)
@:access(openfl.display3D.textures.TextureBase)
@:access(flixel.system.frontEnds.BitmapFrontEnd._cache)
@:access(flixel.sound.FlxSound)
class Paths
{
	inline public static var SOUND_EXT = #if web "mp3" #else "ogg" #end;
	inline public static var VIDEO_EXT = "mp4";

	public static function excludeAsset(key:String) {
		if (!dumpExclusions.contains(key))
			dumpExclusions.push(key);
	}

	public static var dumpExclusions:Array<String> = ['assets/shared/music/freakyMenu.$SOUND_EXT'];
	static var _graphicRescaleRatio:Map<String, Float> = new Map();
	static var _glMaxTexSize:Int = 0;

	public static function getHardwareMaxTextureSize():Int
	{
		if (_glMaxTexSize > 0) return _glMaxTexSize;
		var detected:Int = #if android 4096 #else 8192 #end;
		var ok = false;
		try
		{
			var v:Dynamic = lime.graphics.opengl.GL.getParameter(lime.graphics.opengl.GL.MAX_TEXTURE_SIZE);
			var parsed:Null<Int> = (v != null) ? Std.parseInt(Std.string(v)) : null;
			if (parsed != null && parsed >= 2048 && parsed <= 32768)
			{
				detected = parsed;
				ok = true;
			}
		}
		catch (_:Dynamic) {}
		if (ok) _glMaxTexSize = detected;
		return detected;
	}

	public static function getGraphicScaleRatio(g:FlxGraphic):Float
	{
		if (g == null || g.key == null) return 1.0;
		var r:Null<Float> = _graphicRescaleRatio.get(g.key);
		return (r != null && r > 0.01 && r < 0.999) ? r : 1.0;
	}

	static function scaleSparrowXmlIfNeeded(g:FlxGraphic, xmlSource:String):String
	{
		if (g == null || xmlSource == null) return xmlSource;
		var k:Float = getGraphicScaleRatio(g);
		if (k >= 0.999) return xmlSource;
		var raw:String = resolveAtlasTextSource(xmlSource);
		if (raw == null || raw.length == 0) return xmlSource;
		if (!raw.contains('<SubTexture') && OpenFlAssets.exists(raw, TEXT))
			raw = Assets.getText(raw);
		if (raw == null || !raw.contains('<SubTexture')) return xmlSource;
		try
		{
			var doc:Xml = Xml.parse(raw);
			var root:Xml = doc.firstElement();
			if (root == null) return raw;
			var maxW:Int = g.width;
			var maxH:Int = g.height;
			for (node in root.elementsNamed('SubTexture'))
			{
				inline function scaleAttr(attr:String, clampMax:Int, minVal:Int)
				{
					if (!node.exists(attr)) return;
					var parsed = Std.parseInt(node.get(attr));
					if (parsed == null) return;
					var scaled = Std.int(Math.round(parsed * k));
					if (clampMax > 0)
					{
						if (scaled < minVal) scaled = minVal;
						if (scaled > clampMax) scaled = clampMax;
					}
					node.set(attr, Std.string(scaled));
				}
				var sx:Int = node.exists('x') ? Std.int(Math.max(0, Math.min(maxW - 1, Math.floor((Std.parseInt(node.get('x')) != null ? Std.parseInt(node.get('x')) : 0) * k)))) : 0;
				var sy:Int = node.exists('y') ? Std.int(Math.max(0, Math.min(maxH - 1, Math.floor((Std.parseInt(node.get('y')) != null ? Std.parseInt(node.get('y')) : 0) * k)))) : 0;
				var sw:Int = node.exists('width') ? Std.int(Math.max(1, Math.min(maxW - sx, Math.round((Std.parseInt(node.get('width')) != null ? Std.parseInt(node.get('width')) : 1) * k)))) : 1;
				var sh:Int = node.exists('height') ? Std.int(Math.max(1, Math.min(maxH - sy, Math.round((Std.parseInt(node.get('height')) != null ? Std.parseInt(node.get('height')) : 1) * k)))) : 1;
				if (node.exists('x')) node.set('x', Std.string(sx));
				if (node.exists('y')) node.set('y', Std.string(sy));
				if (node.exists('width')) node.set('width', Std.string(sw));
				if (node.exists('height')) node.set('height', Std.string(sh));
				scaleAttr('frameX', 0, -99999);
				scaleAttr('frameY', 0, -99999);
				scaleAttr('frameWidth', 0, 1);
				scaleAttr('frameHeight', 0, 1);
			}
			return doc.toString();
		}
		catch (_:Dynamic)
		{
			return raw;
		}
	}

	static var _lastForcedGcTime:Float = 0.0;

	// haya I love you for the base cache dump I took to the max
	@:access(openfl.media.Sound)
	public static function clearUnusedMemory(forceGc:Bool = false)
	{
		// clear non local assets in the tracked assets list
		var freedCount = 0;
		for (key in currentTrackedAssets.keys())
		{
			// if it is not currently contained within the used local assets
			if (!localTrackedAssets.contains(key) && !dumpExclusions.contains(key))
			{
				destroyGraphic(currentTrackedAssets.get(key)); // get rid of the graphic
				currentTrackedAssets.remove(key); // and remove the key from local cache map
				_graphicRescaleRatio.remove(key);
				try { OpenFlAssets.cache.removeBitmapData(key); } catch (_:Dynamic) {}
				freedCount++;
			}
		}

		// also evict non-local sounds here previously only clearStoredMemory ran this before resetting
		// localTrackedAssets = [], so exiting PlayState -> OnlineRoomState leaked of song PCM AudioBuffers
		for (key in [for (k in currentTrackedSounds.keys()) k])
		{
			if (!localTrackedAssets.contains(key) && !dumpExclusions.contains(key))
			{
				var asset = currentTrackedSounds.get(key);
				if (asset != null)
				{
					if (!isSoundStillInUse(asset))
					{
						try
						{
							if (asset.__buffer != null)
							{
								disposeAudioBuffer(asset.__buffer);
								asset.__buffer = null;
							}
						}
						catch (_:Dynamic) {}
						try { asset.close(); } catch (_:Dynamic) {}
						try { OpenFlAssets.cache.removeSound(key); } catch (_:Dynamic) {}
						try { Assets.cache.clear(key); } catch (_:Dynamic) {}
						currentTrackedSounds.remove(key);
						freedCount++;
					}
				}
				else
				{
					currentTrackedSounds.remove(key);
				}
			}
		}
		evictUnusedStreamedSounds();
		prunePendingTextureStreams();
		clearPixelReadCache();
		_missingImageCache.clear();

		// Avoid stop-the-world GC hitches on light menu transitions where forceGc is false
		var lowRam:Bool = #if android mobile.StorageUtil.isLowRamDevice() #else false #end;
		var nowT:Float = haxe.Timer.stamp();
		if (forceGc || (lowRam && freedCount > 0) || freedCount >= 4 || (freedCount > 0 && (nowT - _lastForcedGcTime) >= 4.0))
		{
			_lastForcedGcTime = nowT;
			#if cpp
			if (forceGc || (lowRam && freedCount >= 2))
			{
				// two-pass collection: pass 1 runs finalizers, pass 2 reclaims backing memory
				cpp.vm.Gc.run(true);
				cpp.vm.Gc.run(true);
				cpp.vm.Gc.compact();
				if (forceGc)
					Native.trimProcessMemory();
			}
			else
			{
				cpp.vm.Gc.run(false);
			}
			#else
			System.gc();
			#end
		}
	}

	// define the locally tracked assets
	public static var localTrackedAssets:Array<String> = [];

	/**
	 * Safely unloads a single image asset from RAM/VRAM during gameplay (e.g. between heavy stage swaps).
	 * Only removes the graphic if it is not protected in dumpExclusions.
	 */
	public static function unloadImage(key:String):Bool
	{
		if (key == null || key.length == 0) return false;
		var norm:String = key.replace('\\', '/').trim();
		if (norm.toLowerCase().endsWith('.png')) norm = norm.substr(0, norm.length - 4);

		var candidates:Array<String> = [norm, 'images/$norm.png', 'images/$norm'];
		var freed:Bool = false;
		var keys:Array<String> = [for (k in currentTrackedAssets.keys()) k];
		for (k in keys)
		{
			if (dumpExclusions.contains(k)) continue;
			var kLow = k.toLowerCase().replace('\\', '/');
			var matched = false;
			for (c in candidates)
			{
				var cLow = c.toLowerCase();
				if (kLow == cLow || kLow.endsWith('/images/$cLow.png') || kLow.endsWith('/images/$cLow'))
				{
					matched = true;
					break;
				}
			}
			if (!matched) continue;
			var g:FlxGraphic = currentTrackedAssets.get(k);
			currentTrackedAssets.remove(k);
			localTrackedAssets.remove(k);
			_graphicRescaleRatio.remove(k);
			try { OpenFlAssets.cache.removeBitmapData(k); } catch (_:Dynamic) {}
			if (g != null) destroyGraphic(g);
			freed = true;
		}
		return freed;
	}

	@:access(openfl.media.Sound)
	@:access(flixel.sound.FlxSound)
	@:access(states.PlayState)
	static function isSoundStillInUse(asset:Sound):Bool
	{
		if (asset == null) return false;
		if (FlxG.sound.music != null && FlxG.sound.music._sound == asset) return true;
		if (states.FreeplayState.activePreviewSong != null && states.FreeplayState.activePreviewSong.soundObj == asset) return true;
		var ps = states.PlayState.instance;
		if (ps != null)
		{
			if (ps.inst != null && ps.inst._sound == asset) return true;
			if (ps.vocals != null && ps.vocals._sound == asset) return true;
			if (ps.opponentVocals != null && ps.opponentVocals._sound == asset) return true;
			if (ps.cne != null)
			{
				if (ps.cne.inst != null && ps.cne.inst._sound == asset) return true;
				if (ps.cne.vocals != null && ps.cne.vocals._sound == asset) return true;
				if (ps.cne.strumLines != null && ps.cne.strumLines.members != null)
				{
					for (sl in ps.cne.strumLines.members)
						if (sl != null && sl.vocals != null && sl.vocals._sound == asset) return true;
				}
			}
		}
		if (FlxG.sound.list != null && FlxG.sound.list.members != null)
		{
			for (s in FlxG.sound.list.members)
				if (s != null && s.exists && s._sound == asset) return true;
		}
		return false;
	}

	@:access(flixel.system.frontEnds.BitmapFrontEnd._cache)
	@:access(openfl.media.Sound)
	public static function clearStoredMemory()
	{
		clearPixelReadCache();
		var protected:Array<FlxGraphic> = [];
		for (g in currentTrackedAssets)
			if (g != null) protected.push(g);

		// clear anything not in the tracked assets list
		for (key in FlxG.bitmap._cache.keys())
		{
			if (!currentTrackedAssets.exists(key))
			{
				var gfx:FlxGraphic = FlxG.bitmap.get(key);
				if (gfx != null && !gfx.persist && !protected.contains(gfx))
					destroyGraphic(gfx);
			}
		}

		// clear all sounds that are cached
		for (key => asset in currentTrackedSounds)
		{
			if (!localTrackedAssets.contains(key) && !dumpExclusions.contains(key) && asset != null)
			{
				if (!isSoundStillInUse(asset))
				{
					try
					{
						if (asset.__buffer != null)
						{
							disposeAudioBuffer(asset.__buffer);
							asset.__buffer = null;
						}
					}
					catch (_:Dynamic) {}
					try { asset.close(); } catch (_:Dynamic) {}
				}
				try { OpenFlAssets.cache.removeSound(key); } catch (_:Dynamic) {}
				try { Assets.cache.clear(key); } catch (_:Dynamic) {}
				currentTrackedSounds.remove(key);
			}
		}
		evictUnusedStreamedSounds();
		prunePendingTextureStreams();
		// flags everything to be cleared out next unused memory clear
		localTrackedAssets = [];
		clearModPathCaches();
		#if !html5
		openfl.Assets.cache.clear("songs");
		openfl.Assets.cache.clear("assets/songs");
		#end
	}

	public static function freeGraphicsFromMemory()
	{
		var protectedGfx:Array<FlxGraphic> = [];
		function checkForGraphics(spr:Dynamic)
		{
			try
			{
				var grp:Array<Dynamic> = Reflect.getProperty(spr, 'members');
				if(grp != null)
				{
					//trace('is actually a group');
					for (member in grp)
					{
						checkForGraphics(member);
					}
					return;
				}
			}

			//trace('check...');
			try
			{
				var gfx:FlxGraphic = Reflect.getProperty(spr, 'graphic');
				if(gfx != null)
				{
					protectedGfx.push(gfx);
					//trace('gfx added to the list successfully!');
				}
			}
			//catch(haxe.Exception) {}
		}

		for (member in FlxG.state.members)
			checkForGraphics(member);

		if(FlxG.state.subState != null)
			for (member in FlxG.state.subState.members)
				checkForGraphics(member);

		for (key in currentTrackedAssets.keys())
		{
			// if it is not currently contained within the used local assets
			if (!dumpExclusions.contains(key))
			{
				var graphic:FlxGraphic = currentTrackedAssets.get(key);
				if(!protectedGfx.contains(graphic))
				{
					destroyGraphic(graphic); // get rid of the graphic
					currentTrackedAssets.remove(key); // and remove the key from local cache map
					//trace('deleted $key');
				}
			}
		}
	}

	inline static public function isBitmapDataValid(bitmap:BitmapData):Bool
	{
		if (bitmap == null || !bitmap.__isValid || bitmap.width <= 0 || bitmap.height <= 0)
			return false;
		var hasImagePixels:Bool = (bitmap.image != null && bitmap.image.data != null && bitmap.image.data.length > 0);
		var hasTexture:Bool = (bitmap.__texture != null && bitmap.__texture.__textureID != null);
		return hasImagePixels || hasTexture;
	}

	inline static public function isGraphicValid(graphic:FlxGraphic):Bool
	{
		if (graphic == null || graphic.isDestroyed || graphic.width <= 0 || graphic.height <= 0)
			return false;
		return isBitmapDataValid(graphic.bitmap);
	}

	static function isBitmapReferencedElsewhere(target:FlxGraphic, bmp:BitmapData):Bool
	{
		if (bmp == null) return false;
		for (g in currentTrackedAssets)
		{
			if (g != null && g != target && !g.isDestroyed && g.bitmap == bmp)
				return true;
		}
		if (FlxG.bitmap != null && FlxG.bitmap._cache != null)
		{
			for (g in FlxG.bitmap._cache)
			{
				if (g != null && g != target && !g.isDestroyed && g.bitmap == bmp)
					return true;
			}
		}
		return false;
	}

	@:access(openfl.display.BitmapData)
	public static function disposeBitmapData(bmp:BitmapData)
	{
		if (bmp == null) return;
		try
		{
			if (bmp.__texture != null)
			{
				bmp.__texture.dispose();
				bmp.__texture = null;
			}
			bmp.__surface = null;
			bmp.disposeImage();
			if (bmp.image != null)
			{
				bmp.image.data = null;
				bmp.image = null;
			}
			bmp.dispose();
			bmp.__isValid = false;
		}
		catch (_:Dynamic) {}
	}

	// Single-slot transient CPU readback cache for GPU-only BitmapData.getPixel/getPixel32 calls.
	// Decodes a disk PNG at most once per sprite for tight pixel loops and clears on state transitions.
	static var _pixelReadSrcBmp:BitmapData = null;
	static var _pixelReadCpuBmp:BitmapData = null;
	static var _pixelReadOwned:Bool = false;

	public static function clearPixelReadCache():Void
	{
		if (_pixelReadOwned && _pixelReadCpuBmp != null)
		{
			try { _pixelReadCpuBmp.dispose(); } catch (_:Dynamic) {}
		}
		_pixelReadSrcBmp = null;
		_pixelReadCpuBmp = null;
		_pixelReadOwned = false;
	}

	@:access(flixel.system.frontEnds.BitmapFrontEnd._cache)
	public static function findGraphicByBitmap(bmp:BitmapData):Null<FlxGraphic>
	{
		if (bmp == null) return null;
		for (g in currentTrackedAssets)
		{
			if (g != null && g.bitmap == bmp)
				return g;
		}
		if (FlxG.bitmap != null && FlxG.bitmap._cache != null)
		{
			for (g in FlxG.bitmap._cache)
			{
				if (g != null && g.bitmap == bmp)
					return g;
			}
		}
		return null;
	}

	public static function readBitmapPixel(bmp:BitmapData, x:Int, y:Int, includeAlpha:Bool = true, ?hintGraphic:FlxGraphic = null):Int
	{
		if (bmp == null || x < 0 || y < 0 || x >= bmp.width || y >= bmp.height)
			return 0;
		if (bmp.readable && bmp.image != null && bmp.image.data != null)
			return includeAlpha ? bmp.getPixel32(x, y) : bmp.getPixel(x, y);

		var cpu:BitmapData = null;
		if (_pixelReadSrcBmp == bmp && _pixelReadCpuBmp != null && _pixelReadCpuBmp.image != null && _pixelReadCpuBmp.image.data != null)
		{
			cpu = _pixelReadCpuBmp;
		}
		else
		{
			clearPixelReadCache();
			var gfx:FlxGraphic = (hintGraphic != null && hintGraphic.bitmap == bmp) ? hintGraphic : findGraphicByBitmap(bmp);
			if (gfx != null)
			{
				var res = objects.VSliceSustainTrail.resolveReadableBitmap(gfx);
				if (res.bmp != null && res.bmp.image != null && res.bmp.image.data != null)
				{
					_pixelReadSrcBmp = bmp;
					_pixelReadCpuBmp = res.bmp;
					_pixelReadOwned = res.owned;
					cpu = res.bmp;
				}
			}
		}
		if (cpu == null) return 0;

		var sx:Int = x;
		var sy:Int = y;
		if (cpu.width != bmp.width || cpu.height != bmp.height)
		{
			if (bmp.width <= 0 || bmp.height <= 0) return 0;
			sx = Std.int(Math.min(cpu.width - 1, Math.max(0, Math.floor((x / bmp.width) * cpu.width))));
			sy = Std.int(Math.min(cpu.height - 1, Math.max(0, Math.floor((y / bmp.height) * cpu.height))));
		}
		return includeAlpha ? cpu.getPixel32(sx, sy) : cpu.getPixel(sx, sy);
	}

	public static function runBenchPixelReadTest():Void
	{
		var total:Int = 0;
		var gpuOnly:Int = 0;
		var tested:Int = 0;
		for (k => g in currentTrackedAssets)
		{
			if (g == null || g.bitmap == null) continue;
			total++;
			var b:BitmapData = g.bitmap;
			if (!b.readable || b.image == null || b.image.data == null)
			{
				gpuOnly++;
				if (tested < 3)
				{
					tested++;
					var rawVal:Int = 0;
					var fallbackVal:Int = 0;
					var foundX:Int = Std.int(b.width * 0.5);
					var foundY:Int = Std.int(b.height * 0.5);
					var t0:Float = haxe.Timer.stamp();
					for (iy in 1...11)
					{
						var py:Int = Std.int((b.height * iy) / 11);
						for (ix in 1...11)
						{
							var px:Int = Std.int((b.width * ix) / 11);
							var v:Int = readBitmapPixel(b, px, py, true, g);
							if (((v >>> 24) & 0xFF) > 0)
							{
								foundX = px;
								foundY = py;
								fallbackVal = v;
								break;
							}
						}
						if (((fallbackVal >>> 24) & 0xFF) > 0) break;
					}
					var coldMs:Int = Std.int(Math.round((haxe.Timer.stamp() - t0) * 1000.0));
					rawVal = b.getPixel32(foundX, foundY);
					var t1:Float = haxe.Timer.stamp();
					var warmOk:Bool = true;
					for (_ in 0...100)
					{
						if (readBitmapPixel(b, foundX, foundY, true, g) != fallbackVal)
							warmOk = false;
					}
					var warmMs:Int = Std.int(Math.round((haxe.Timer.stamp() - t1) * 1000.0));
					clearPixelReadCache();
					var ok:Bool = (rawVal == 0 && ((fallbackVal >>> 24) & 0xFF) > 0 && warmOk);
					backend.DebugTrace.code('BENCH:PXTEST', 'key=$k size=${b.width}x${b.height} raw=$rawVal px=0x${StringTools.hex(fallbackVal, 8)} coldMs=$coldMs warm100Ms=$warmMs ok=$ok');
				}
			}
		}
		backend.DebugTrace.code('BENCH:PXSUMMARY', 'total=$total gpuOnly=$gpuOnly tested=$tested');
	}

	public static function destroyGraphic(graphic:FlxGraphic)
	{
		// free some gpu memory
		if (graphic != null)
		{
			if (graphic.bitmap != null && graphic.bitmap == _pixelReadSrcBmp)
				clearPixelReadCache();
			if (graphic.bitmap != null && isBitmapReferencedElsewhere(graphic, graphic.bitmap))
			{
				if (FlxG.bitmap != null && FlxG.bitmap._cache != null && graphic.key != null)
					FlxG.bitmap._cache.remove(graphic.key);
			}
			else
			{
				if (graphic.bitmap != null)
					disposeBitmapData(graphic.bitmap);
				FlxG.bitmap.remove(graphic);
				graphic.destroy();
			}
		}
	}

	static public var currentLevel:String;
	static public var bypassMods:Bool = false;
	static public function setCurrentLevel(name:String)
		currentLevel = name.toLowerCase();

	public static function getPath(file:String, ?type:AssetType = TEXT, ?parentfolder:String, ?modsAllowed:Bool = true):String
	{
		if (bypassMods) modsAllowed = false;
		if (modsAllowed && VSliceModCompat.isActive())
			file = VSliceModCompat.stripLibraryPrefix(file);

		#if MODS_ALLOWED
		if(modsAllowed)
		{
			var customFile:String = file;
			if (parentfolder != null) customFile = '$parentfolder/$file';

			var modded:String = modFolders(customFile);
			if(FileSystem.exists(modded)) return modded;
		}
		#end

		if (parentfolder != null)
			return getFolderPath(file, parentfolder);

		if (currentLevel != null && currentLevel != 'shared')
		{
			var levelPath = getFolderPath(file, currentLevel);
			if (#if sys FileSystem.exists(levelPath) || #end OpenFlAssets.exists(levelPath, type))
				return levelPath;
		}
		return getSharedPath(file);
	}

	inline static public function getFolderPath(file:String, folder = "shared")
	{
		#if android
		var extPath = mobile.StorageUtil.getAssetsDirectory() + '$folder/$file';
		if(FileSystem.exists(extPath)) return extPath;
		#end
		return 'assets/$folder/$file';
	}

	inline public static function getSharedPath(file:String = '')
	{
		#if android
		var extPath = mobile.StorageUtil.getAssetsDirectory() + 'shared/$file';
		if((file.length > 0 && FileSystem.exists(extPath)) || (file.length == 0 && FileSystem.exists(extPath + 'weeks'))) return extPath;
		#end
		return 'assets/shared/$file';
	}

	inline static public function txt(key:String, ?folder:String)
		return getPath('data/$key.txt', TEXT, folder, true);

	inline static public function xml(key:String, ?folder:String)
		return getPath('data/$key.xml', TEXT, folder, true);

	inline static public function json(key:String, ?folder:String)
		return getPath('data/$key.json', TEXT, folder, true);

	inline static public function shaderFragment(key:String, ?folder:String)
		return getPath('shaders/$key.frag', TEXT, folder, true);

	inline static public function shaderVertex(key:String, ?folder:String)
		return getPath('shaders/$key.vert', TEXT, folder, true);

	inline static public function lua(key:String, ?folder:String)
		return getPath('$key.lua', TEXT, folder, true);

	static public function video(key:String)
	{
		if (key == null) return 'assets/videos/.$VIDEO_EXT';
		var clean = key.trim().replace('\\', '/');
		#if sys
		if (clean.length > 0 && clean.indexOf('..') < 0 && FileSystem.exists(clean) && !FileSystem.isDirectory(clean))
			return clean;
		#end
		while (clean.startsWith('/')) clean = clean.substr(1);
		if (clean.toLowerCase().startsWith('videos/'))
			clean = clean.substr(7);

		var low = clean.toLowerCase();
		var explicitExt = '';
		var baseNoExt:String = clean;
		if (low.endsWith('.mp4') || low.endsWith('.mkv') || low.endsWith('.mov'))
		{
			explicitExt = clean.substr(clean.length - 3);
			baseNoExt = clean.substr(0, clean.length - 4);
		}
		else if (low.endsWith('.webm'))
		{
			explicitExt = clean.substr(clean.length - 4);
			baseNoExt = clean.substr(0, clean.length - 5);
		}

		var exts:Array<String> = explicitExt.length > 0 ? [explicitExt, VIDEO_EXT, 'webm', 'mkv', 'mov'] : [VIDEO_EXT, 'webm', 'mkv', 'mov'];

		#if MODS_ALLOWED
		for (ext in exts)
		{
			var file:String = modFolders('videos/' + baseNoExt + '.' + ext);
			if (FileSystem.exists(file)) return file;
			var nestedFile:String = modFolders('videos/videos/' + baseNoExt + '.' + ext);
			if (FileSystem.exists(nestedFile)) return nestedFile;
			if (baseNoExt.startsWith('gameplay/') || baseNoExt.startsWith('ui/'))
			{
				var direct08:String = modFolders(baseNoExt + '.' + ext);
				if (FileSystem.exists(direct08)) return direct08;
			}
		}
		#end
		#if android
		for (ext in exts)
		{
			var extVideo = mobile.StorageUtil.getAssetsDirectory() + 'videos/$baseNoExt.$ext';
			if (FileSystem.exists(extVideo)) return extVideo;
		}
		#end
		return 'assets/videos/$baseNoExt.${explicitExt.length > 0 ? explicitExt : VIDEO_EXT}';
	}

	inline static public function videos(key:String)
		return video(key);

	inline static public function sound(key:String, ?modsAllowed:Bool = true):Sound
		return returnSound('sounds/$key', modsAllowed);

	inline static public function music(key:String, ?modsAllowed:Bool = true):Sound
		return returnSound('music/$key', modsAllowed);

	inline static public function getInstPath(song:String, ?modsAllowed:Bool = true):String
		return getPath(Language.getFileTranslation('${formatToSongPath(song)}/Inst') + '.$SOUND_EXT', SOUND, 'songs', modsAllowed);

	private static function songPathAliases(song:String):Array<String>
	{
		var s:String = formatToSongPath(song);
		var list:Array<String> = [s];
		if (s == 'dad-battle') list.push('dadbattle');
		else if (s == 'dadbattle') list.push('dad-battle');
		else if (s == 'philly') list.push('philly-nice');
		else if (s == 'philly-nice') list.push('philly');
		if (VSliceModCompat.isActive())
		{
			var vsSlug:String = VSliceModCompat.resolveSongSlug(song);
			if (vsSlug != null && vsSlug.length > 0 && !list.contains(vsSlug))
				list.push(vsSlug);
		}
		return list;
	}

	private static function soundFileExists(path:String):Bool
	{
		if (path == null || path.length == 0) return false;
		#if sys
		if (FileSystem.exists(path)) return true;
		#end
		return OpenFlAssets.exists(path, SOUND);
	}

	static public function getInstPathForDifficulty(song:String, diff:String, ?modsAllowed:Bool = true):String
	{
		var d:String = (diff != null) ? formatToSongPath(diff) : '';
		var aliases:Array<String> = songPathAliases(song);
		var vt:String = (VSliceModCompat.activeVoiceTrack != null) ? VSliceModCompat.activeVoiceTrack.trim() : '';
		if (vt.length > 0 && vt.toLowerCase() != 'default')
		{
			if (modsAllowed && VSliceModCompat.activeVoiceTrackOverlayMod.length > 0)
			{
				var ovInst:String = VSliceModCompat.resolveInstPathForVoiceTrack(song, diff);
				if (ovInst != null && soundFileExists(ovInst)) return ovInst;
			}
			var vtl = vt.toLowerCase();
			for (cand in aliases)
			{
				var p1:String = getPath(Language.getFileTranslation('$cand/Inst-$vt') + '.$SOUND_EXT', SOUND, 'songs', modsAllowed);
				if (soundFileExists(p1)) return p1;
				if (vtl != vt)
				{
					var p2:String = getPath(Language.getFileTranslation('$cand/Inst-$vtl') + '.$SOUND_EXT', SOUND, 'songs', modsAllowed);
					if (soundFileExists(p2)) return p2;
				}
			}
		}
		if (d.length > 0 && d != 'normal' && d != 'easy' && d != 'hard')
		{
			var suffixes:Array<String> = [d];
			if (d == 'nightmare') suffixes.push('erect');

			for (suf in suffixes)
			{
				for (cand in aliases)
				{
					var p:String = getPath(Language.getFileTranslation('$cand/Inst-$suf') + '.$SOUND_EXT', SOUND, 'songs', modsAllowed);
					if (soundFileExists(p)) return p;
					#if MODS_ALLOWED
					if (modsAllowed)
					{
						var jPath:String = mods('juego original/songs/$cand/Inst-$suf.$SOUND_EXT');
						if (FileSystem.exists(jPath)) return jPath;
					}
					#end
				}
			}
		}

		for (cand in aliases)
		{
			var baseP:String = getPath(Language.getFileTranslation('$cand/Inst') + '.$SOUND_EXT', SOUND, 'songs', modsAllowed);
			if (soundFileExists(baseP)) return baseP;
			#if MODS_ALLOWED
			if (modsAllowed)
			{
				var jBase:String = mods('juego original/songs/$cand/Inst.$SOUND_EXT');
				if (FileSystem.exists(jBase)) return jBase;
			}
			#end
		}
		return getInstPath(song, modsAllowed);
	}

	inline static public function cacheSound(file:String, sound:Sound):Sound
	{
		if (file != null && sound != null)
		{
			currentTrackedSounds.set(file, sound);
			if (!localTrackedAssets.contains(file))
				localTrackedAssets.push(file);
		}
		return sound;
	}

	inline static public function inst(song:String, ?modsAllowed:Bool = true):Sound
		return returnSound('${formatToSongPath(song)}/Inst', 'songs', modsAllowed);

	private static function shouldUseVSliceAudioFallback():Bool
	{
		if (!VSliceModCompat.isActive()) return false;
		if (VSliceModCompat.activeVoiceTrackOverlayMod != null && VSliceModCompat.activeVoiceTrackOverlayMod.length > 0)
			return true;
		if (VSliceModCompat.activeSongSlug != null && VSliceModCompat.activeSongSlug.length > 0)
			return true;
		#if MODS_ALLOWED
		var curMod:String = Mods.currentModDirectory;
		if (curMod != null && curMod.length > 0 && (VSliceModCompat.hasVSliceLevels(curMod) || VSliceModCompat.isVSliceOnlyMod(curMod)))
			return true;
		#end
		return false;
	}

	static public function instForDifficulty(song:String, diff:String, ?modsAllowed:Bool = true):Sound
	{
		var d:String = (diff != null) ? formatToSongPath(diff) : '';
		var aliases:Array<String> = songPathAliases(song);
		var vt:String = (VSliceModCompat.activeVoiceTrack != null) ? VSliceModCompat.activeVoiceTrack.trim() : '';
		if (vt.length > 0 && vt.toLowerCase() != 'default')
		{
			if (modsAllowed && shouldUseVSliceAudioFallback())
			{
				var vsInst:Sound = VSliceModCompat.resolveAudio(song, true, null, diff);
				if (vsInst != null) return vsInst;
			}
			var vtl = vt.toLowerCase();
			for (cand in aliases)
			{
				var snd:Sound = returnSound('$cand/Inst-$vt', 'songs', modsAllowed, false);
				if (snd != null) return snd;
				if (vtl != vt)
				{
					snd = returnSound('$cand/Inst-$vtl', 'songs', modsAllowed, false);
					if (snd != null) return snd;
				}
			}
		}
		if (d.length > 0 && d != 'normal' && d != 'easy' && d != 'hard')
		{
			var suffixes:Array<String> = [d];
			if (d == 'nightmare') suffixes.push('erect');

			for (suf in suffixes)
			{
				for (cand in aliases)
				{
					var snd:Sound = returnSound('$cand/Inst-$suf', 'songs', modsAllowed, false);
					if (snd != null) return snd;
					snd = returnSound('$cand-$suf/Inst', 'songs', modsAllowed, false);
					if (snd != null) return snd;
					#if MODS_ALLOWED
					if (modsAllowed)
					{
						var prevDir:String = Mods.currentModDirectory;
						if (prevDir != 'juego original')
						{
							Mods.currentModDirectory = 'juego original';
							snd = returnSound('$cand/Inst-$suf', 'songs', true, false);
							if (snd == null) snd = returnSound('$cand-$suf/Inst', 'songs', true, false);
							Mods.currentModDirectory = prevDir;
							if (snd != null) return snd;
						}
					}
					#end
				}
			}
		}
		for (cand in aliases)
		{
			var snd:Sound = returnSound('$cand/Inst', 'songs', modsAllowed, false);
			if (snd != null) return snd;
		}
		if (modsAllowed && shouldUseVSliceAudioFallback())
		{
			var vsSnd:Sound = VSliceModCompat.resolveAudio(song, true, null, diff);
			if (vsSnd != null) return vsSnd;
		}
		return returnSound('${formatToSongPath(song)}/Inst', 'songs', modsAllowed, false);
	}

	inline static public function voices(song:String, postfix:String = null, ?modsAllowed:Bool = true):Sound
	{
		var songKey = '${formatToSongPath(song)}/Voices';
		if(postfix != null) songKey += '-' + postfix;
		//trace('songKey test: $songKey');
		return returnSound(songKey, 'songs', modsAllowed, false);
	}

	static public function voicesForDifficulty(song:String, postfix:String = null, diff:String = null, ?modsAllowed:Bool = true):Sound
	{
		var d:String = (diff != null) ? formatToSongPath(diff) : '';
		var aliases:Array<String> = songPathAliases(song);
		var vt:String = (VSliceModCompat.activeVoiceTrack != null) ? VSliceModCompat.activeVoiceTrack.trim() : '';
		if (vt.length > 0 && vt.toLowerCase() != 'default')
		{
			var vtl = vt.toLowerCase();
			if (modsAllowed && shouldUseVSliceAudioFallback())
			{
				var vsVt:Sound = VSliceModCompat.resolveAudio(song, false, postfix, diff);
				if (vsVt != null) return vsVt;
			}
			for (cand in aliases)
			{
				var p1:String = (postfix != null && postfix.length > 0) ? '$postfix-$vt' : vt;
				var snd:Sound = voices(cand, p1, modsAllowed);
				if (snd != null) return snd;
				if (vtl != vt)
				{
					var p2:String = (postfix != null && postfix.length > 0) ? '$postfix-$vtl' : vtl;
					snd = voices(cand, p2, modsAllowed);
					if (snd != null) return snd;
				}
			}
		}
		if (d.length > 0 && d != 'normal' && d != 'easy' && d != 'hard')
		{
			var suffixes:Array<String> = [d];
			if (d == 'nightmare') suffixes.push('erect');

			for (suf in suffixes)
			{
				var p:String = (postfix != null && postfix.length > 0) ? '$postfix-$suf' : suf;
				for (cand in aliases)
				{
					var snd:Sound = voices(cand, p, modsAllowed);
					if (snd != null) return snd;
					snd = voices('$cand-$suf', postfix, modsAllowed);
					if (snd != null) return snd;
					#if MODS_ALLOWED
					if (modsAllowed)
					{
						var prevDir:String = Mods.currentModDirectory;
						if (prevDir != 'juego original')
						{
							Mods.currentModDirectory = 'juego original';
							snd = voices(cand, p, true);
							if (snd == null) snd = voices('$cand-$suf', postfix, true);
							Mods.currentModDirectory = prevDir;
							if (snd != null) return snd;
						}
					}
					#end
				}
			}
		}
		for (cand in aliases)
		{
			var snd:Sound = voices(cand, postfix, modsAllowed);
			if (snd != null) return snd;
		}
		if (modsAllowed && shouldUseVSliceAudioFallback())
		{
			var vsSnd:Sound = VSliceModCompat.resolveAudio(song, false, postfix, diff);
			if (vsSnd != null) return vsSnd;
		}
		return voices(song, postfix, modsAllowed);
	}

	inline static public function soundRandom(key:String, min:Int, max:Int, ?modsAllowed:Bool = true)
		return sound(key + FlxG.random.int(min, max), modsAllowed);

	public static var currentTrackedAssets:Map<String, FlxGraphic> = [];
	static var _missingImageCache:Map<String, Bool> = new Map();
	#if MODS_ALLOWED
	static var _modRelPathCache:Map<String, String> = new Map();
	#if sys
	static var _modPathMutex:sys.thread.Mutex = new sys.thread.Mutex();
	#end
	#end

	public static function clearMissingImageCache()
	{
		_missingImageCache.clear();
	}

	public static function clearModPathCaches()
	{
		_missingImageCache.clear();
		#if MODS_ALLOWED
		#if sys
		_modPathMutex.acquire();
		_modRelPathCache.clear();
		_modPathMutex.release();
		#else
		_modRelPathCache.clear();
		#end
		#if (sys && !windows)
		_ciDirMutex.acquire();
		_ciDirCache.clear();
		_ciRootExistsCache.clear();
		_ciDirMutex.release();
		#end
		#end
		VSliceModCompat.clearPathCaches();
	}

	static public function image(key:String, ?parentFolder:String = null, ?allowGPU:Bool = true):FlxGraphic
	{
		var rawName:String = Language.getFileTranslation('images/$key');
		key = rawName + '.png';
		var cacheKey:String = key;
		var resolvedToBase = false;
		if (bypassMods)
		{
			resolvedToBase = true;
			#if MODS_ALLOWED
			if (Mods.getGlobalMods().length > 0 || resolveModRelativePathForFolder('', key) != null)
				cacheKey = '__base__::$key';
			#end
		}
		else
		{
			#if MODS_ALLOWED
			var hasCacheRoot:Bool = (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0);
			var hasCurMod:Bool = (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0);
			var overlayMod:String = (!hasCurMod && VSliceModCompat.activeVoiceTrackOverlayMod != null && VSliceModCompat.activeVoiceTrackOverlayMod.length > 0)
				? VSliceModCompat.activeVoiceTrackOverlayMod : '';
			var effectiveMod:String = hasCurMod ? Mods.currentModDirectory : overlayMod;
			if (hasCacheRoot || effectiveMod.length > 0)
			{
				var modOverridesImage:Bool = (resolveModRelativePath(key) != null
					|| resolveModRelativePath(rawName + '.jpg') != null
					|| resolveModRelativePath(rawName + '.astc') != null);
				if (!modOverridesImage && !rawName.toLowerCase().contains('icons/'))
				{
					if (resolveModRelativePath(rawName + '.xml') != null
						|| resolveModRelativePath(rawName + '.json') != null
						|| resolveModRelativePath(rawName + '.txt') != null)
						modOverridesImage = true;
				}
				if (modOverridesImage)
				{
					cacheKey = hasCacheRoot
						? '__cache__${Mods.onlineModCacheRoot}::${effectiveMod}::$key'
						: '${effectiveMod}::$key';
				}
				else
				{
					resolvedToBase = true;
					if (Mods.getGlobalMods().length > 0 || resolveModRelativePathForFolder('', key) != null)
						cacheKey = '__base__::$key';
				}
			}
			#end
		}
		var missKey:String = (parentFolder != null && parentFolder.length > 0) ? '$cacheKey::$parentFolder' : cacheKey;
		if (_missingImageCache.exists(missKey))
			return null;
		var bitmap:BitmapData = null;
		if (currentTrackedAssets.exists(cacheKey))
		{
			var existing:FlxGraphic = currentTrackedAssets.get(cacheKey);
			if (isGraphicValid(existing))
			{
				if (!localTrackedAssets.contains(cacheKey))
					localTrackedAssets.push(cacheKey);
				return existing;
			}
			currentTrackedAssets.remove(cacheKey);
			FlxG.bitmap.removeByKey(cacheKey);
		}
		var result:FlxGraphic = cacheBitmap(key, parentFolder, bitmap, allowGPU, cacheKey, resolvedToBase);
		if (result == null)
			_missingImageCache.set(missKey, true);
		return result;
	}

	public static function cacheBitmap(key:String, ?parentFolder:String = null, ?bitmap:BitmapData, ?allowGPU:Bool = true, ?cacheKey:String = null, ?ignoreMods:Bool = false):FlxGraphic
	{
		if (cacheKey == null) cacheKey = key;
		var lowK:String = (key != null ? key.toLowerCase() : '');
		var lowCK:String = (cacheKey != null ? cacheKey.toLowerCase() : '');
		if (lowK.contains('icons/') || lowCK.contains('icons/')
			|| lowK.contains('notecolormenu') || lowK.contains('palette')
			|| lowK.contains('alphabet') || lowK.contains('menuextend/')
			|| lowK.contains('note_assets') || lowK.contains('noteskins/')
			|| lowK.contains('pixelui/') || lowK.contains('vslice/')
			|| lowK.contains('healthbar') || lowK.contains('timebar'))
			allowGPU = false;
		if (bitmap == null)
		{
			var allowMods:Bool = !ignoreMods && !bypassMods;
			var file:String = getPath(key, IMAGE, parentFolder, allowMods);
			#if MODS_ALLOWED
			if (FileSystem.exists(file))
			{
				try { bitmap = BitmapData.fromFile(file); }
				catch (e:Dynamic) { trace('[Paths] Failed decoding bitmap from file: $file ($e)'); bitmap = null; }
			}
			else #end if (OpenFlAssets.exists(file, IMAGE))
			{
				try { bitmap = OpenFlAssets.getBitmapData(file, false); }
				catch (e:Dynamic) { trace('[Paths] Failed loading bitmap asset: $file ($e)'); bitmap = null; }
			}

			// If a mod image on disk failed to decode (corrupt file), fall back to base game asset
			#if MODS_ALLOWED
			if (bitmap == null && allowMods)
			{
				var baseImgFile:String = getPath(key, IMAGE, parentFolder, false);
				if (baseImgFile != file)
				{
					if (FileSystem.exists(baseImgFile))
					{
						try { bitmap = BitmapData.fromFile(baseImgFile); }
						catch (_:Dynamic) { bitmap = null; }
					}
					else if (OpenFlAssets.exists(baseImgFile, IMAGE))
					{
						try { bitmap = OpenFlAssets.getBitmapData(baseImgFile, false); }
						catch (_:Dynamic) { bitmap = null; }
					}
				}
			}
			#end

			// Transparent baseline-JPEG & mobile V-Slice ASTC fallback for artwork
			// while always keeping mod/base.png overrides at higher priority
			if (bitmap == null && key != null && key.toLowerCase().endsWith('.png'))
			{
				var jpgKey = key.substr(0, key.length - 4) + '.jpg';
				var jpgFile:String = getPath(jpgKey, IMAGE, parentFolder, allowMods);
				#if MODS_ALLOWED
				if (FileSystem.exists(jpgFile))
				{
					try { bitmap = BitmapData.fromFile(jpgFile); }
					catch (_:Dynamic) { bitmap = null; }
				}
				else #end if (OpenFlAssets.exists(jpgFile, IMAGE))
				{
					try { bitmap = OpenFlAssets.getBitmapData(jpgFile, false); }
					catch (_:Dynamic) { bitmap = null; }
				}

				#if MODS_ALLOWED
				if (bitmap == null)
				{
					var astcKey = key.substr(0, key.length - 4) + '.astc';
					var astcFile:String = getPath(astcKey, IMAGE, parentFolder, allowMods);
					if (FileSystem.exists(astcFile))
						bitmap = backend.AstcDecoder.decodeFileToBitmapData(astcFile);
				}
				#end
			}

			if (bitmap == null)
			{
				trace('Bitmap not found: $file | key: $key');
				return null;
			}
		}

		if (!isBitmapDataValid(bitmap))
		{
			trace('Invalid bitmap skipped for cache: $cacheKey');
			return null;
		}

		// hardware GL_MAX_TEXTURE_SIZE safety clamp only
		var targetMaxDim:Int = getHardwareMaxTextureSize();
		if ((bitmap.width > targetMaxDim || bitmap.height > targetMaxDim) && bitmap.width > 0 && bitmap.height > 0)
		{
			var maxSide = Math.max(bitmap.width, bitmap.height);
			var ratio = targetMaxDim / maxSide;
			var nw = Std.int(Math.max(4, Math.round(bitmap.width * ratio)));
			var nh = Std.int(Math.max(4, Math.round(bitmap.height * ratio)));
			try
			{
				var scaledBmp = new BitmapData(nw, nh, true, 0x00000000);
				var m = new Matrix();
				m.scale(nw / bitmap.width, nh / bitmap.height);
				scaledBmp.draw(bitmap, m, null, null, null, true);
				bitmap.disposeImage();
				bitmap.dispose();
				if (bitmap.image != null)
				{
					bitmap.image.data = null;
					bitmap.image = null;
				}
				bitmap = scaledBmp;
				_graphicRescaleRatio.set(cacheKey, ratio);
			}
			catch (e:Dynamic)
			{
				trace('[Paths] Texture clamp failed for $cacheKey: $e');
			}
		}
		else
		{
			_graphicRescaleRatio.remove(cacheKey);
		}

		// Keep small/normal textures CPU-readable for UI/icon/edge/bounds sampling,
		var forceGpuOnHugeSheet = false;
		var pixelArea:Int = bitmap.width * bitmap.height;
		#if android
		var lowRamForceGpuPx:Int = mobile.StorageUtil.isLowRamDevice() ? 524288 : 2097152;
		if (allowGPU && pixelArea < 262144)
			allowGPU = false;
		else if (allowGPU && pixelArea >= lowRamForceGpuPx)
			forceGpuOnHugeSheet = true;
		#else
		if (allowGPU && pixelArea >= 2097152)
			forceGpuOnHugeSheet = true;
		#end

		var skipStreamUi:Bool = (lowK.contains('note_assets') || lowK.contains('notesplashes') || lowK.contains('healthbar')
			|| lowK.contains('timebar') || lowK.contains('alphabet') || lowK.contains('icon-') || lowK.contains('/ui/')
			|| lowK.contains('spritemap'));
		var hasGpuContext:Bool = (FlxG.stage != null && FlxG.stage.context3D != null);
		var wantTextureStream:Bool = (!hasGpuContext
			&& ClientPrefs.data != null && ClientPrefs.data.textureStreaming
			&& allowGPU && !skipStreamUi && bitmap.image != null
			&& (bitmap.width >= 512 || bitmap.height >= 512)
			&& pixelArea <= 33554432);
		var streamedHdBitmap:BitmapData = null;
		var streamedUseGpu:Bool = (allowGPU && !lowK.contains('spritemap') && (ClientPrefs.data.cacheOnGPU || forceGpuOnHugeSheet || ClientPrefs.data.textureStreaming));

		if (wantTextureStream)
		{
			try
			{
				var smallW:Int = Std.int(Math.max(24, Math.round(bitmap.width / 8)));
				var smallH:Int = Std.int(Math.max(24, Math.round(bitmap.height / 8)));
				var tiny:BitmapData = new BitmapData(smallW, smallH, true, 0x00000000);
				var downM = new openfl.geom.Matrix();
				downM.scale(smallW / bitmap.width, smallH / bitmap.height);
				tiny.draw(bitmap, downM, null, null, null, true);

				var placeholder:BitmapData = new BitmapData(bitmap.width, bitmap.height, true, 0x00000000);
				var upM = new openfl.geom.Matrix();
				upM.scale(bitmap.width / smallW, bitmap.height / smallH);
				placeholder.draw(tiny, upM, null, null, null, true);
				tiny.dispose();

				streamedHdBitmap = bitmap;
				bitmap = placeholder;
			}
			catch (_:Dynamic)
			{
				streamedHdBitmap = null;
			}
		}

		if (streamedHdBitmap == null && streamedUseGpu && bitmap.image != null && FlxG.stage != null && FlxG.stage.context3D != null)
		{
			bitmap.lock();
			if (bitmap.__texture == null)
			{
				bitmap.image.premultiplied = true;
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
				// must remain false once CPU image is freed so OpenFL getSurface/Cairo hitTest never dereferences null image
				bitmap.readable = false;
				#if (cpp && android)
				_androidDisposedBmpBytes += (bitmap.width : Float) * (bitmap.height : Float) * 4.0;
				if (_androidDisposedBmpBytes >= 41943040.0)
				{
					_androidDisposedBmpBytes = 0.0;
					cpp.vm.Gc.run(true);
					backend.Native.trimProcessMemory();
				}
				#end
			}
		}

		var existingFlx:FlxGraphic = FlxG.bitmap.get(cacheKey);
		if (existingFlx != null && (!isGraphicValid(existingFlx) || (!currentTrackedAssets.exists(cacheKey) && existingFlx.bitmap != bitmap)))
			FlxG.bitmap.removeByKey(cacheKey);

		var graph:FlxGraphic = FlxGraphic.fromBitmapData(bitmap, false, cacheKey);
		if (!isGraphicValid(graph))
		{
			if (streamedHdBitmap != null) try { streamedHdBitmap.dispose(); } catch (_:Dynamic) {}
			FlxG.bitmap.removeByKey(cacheKey);
			return null;
		}
		graph.persist = true;
		graph.destroyOnNoUse = false;

		if (streamedHdBitmap != null)
		{
			_pendingTextureStreams.push({
				cacheKey: cacheKey,
				graphic: graph,
				hdBitmap: streamedHdBitmap,
				useGpu: streamedUseGpu,
				delay: 0.08 + Math.min(0.9, _pendingTextureStreams.length * 0.055)
			});
		}

		currentTrackedAssets.set(cacheKey, graph);
		if (!localTrackedAssets.contains(cacheKey))
			localTrackedAssets.push(cacheKey);
		return graph;
	}

	inline static public function readText(path:String):String
	{
		#if sys
		if (FileSystem.exists(path)) return File.getContent(path);
		#end
		if (OpenFlAssets.exists(path, TEXT) || OpenFlAssets.exists(path)) return Assets.getText(path);
		return null;
	}

	inline static public function anyExists(path:String, ?type:AssetType):Bool
	{
		#if sys
		if (FileSystem.exists(path)) return true;
		#end
		return OpenFlAssets.exists(path, type);
	}

	inline static public function getTextFromFile(key:String, ?ignoreMods:Bool = false):String
	{
		var path:String = getPath(key, TEXT, null, !ignoreMods);
		#if sys
		if (FileSystem.exists(path)) return File.getContent(path);
		#end
		return (OpenFlAssets.exists(path, TEXT)) ? Assets.getText(path) : null;
	}

	static var _cjkFontCache:Map<String, String> = new Map();
	static var _cjkFontMissing:Map<String, Bool> = new Map();

	public static function isCJKLanguage(?langOverride:String):Bool
	{
		var lang:String = langOverride;
		if (lang == null)
		{
			try
			{
				if (backend.ClientPrefs.data != null && backend.ClientPrefs.data.language != null)
					lang = backend.ClientPrefs.data.language;
			}
			catch (_:Dynamic) {}
		}
		if (lang == null) return false;
		var low = lang.toLowerCase();
		return low.startsWith('ja') || low.startsWith('zh');
	}

	public static function containsCJK(text:String):Bool
	{
		if (text == null || text.length == 0) return false;
		for (i in 0...text.length)
		{
			var code:Int = StringTools.fastCodeAt(text, i);
			if ((code >= 0x3000 && code <= 0x30FF)
				|| (code >= 0x31F0 && code <= 0x31FF)
				|| (code >= 0x3400 && code <= 0x4DBF)
				|| (code >= 0x4E00 && code <= 0x9FFF)
				|| (code >= 0xF900 && code <= 0xFAFF)
				|| (code >= 0xFF00 && code <= 0xFFEF))
				return true;
		}
		return false;
	}

	public static function resolveCJKFontPath(?langOverride:String):Null<String>
	{
		#if (!macro && sys)
		var lang:String = langOverride;
		if (lang == null)
		{
			try
			{
				if (backend.ClientPrefs.data != null && backend.ClientPrefs.data.language != null)
					lang = backend.ClientPrefs.data.language;
			}
			catch (_:Dynamic) {}
		}
		var group:String = (lang != null && lang.toLowerCase().startsWith('ja')) ? 'ja' : 'zh';
		if (_cjkFontCache.exists(group))
			return _cjkFontCache.get(group);
		if (_cjkFontMissing.exists(group))
			return null;

		var candidates:Array<String> = [];
		#if windows
		var winDir:String = Sys.getEnv('WINDIR');
		if (winDir == null || winDir.length == 0) winDir = 'C:\\Windows';
		var fontsDir = winDir + '\\Fonts\\';
		if (group == 'ja')
		{
			candidates = [
				fontsDir + 'YuGothM.ttc',
				fontsDir + 'YuGothR.ttc',
				fontsDir + 'meiryo.ttc',
				fontsDir + 'msyh.ttc',
				fontsDir + 'msgothic.ttc'
			];
		}
		else
		{
			candidates = [
				fontsDir + 'msyh.ttc',
				fontsDir + 'simhei.ttf',
				fontsDir + 'simsun.ttc',
				fontsDir + 'YuGothM.ttc'
			];
		}
		#elseif android
		if (group == 'ja')
		{
			candidates = [
				'/system/fonts/NotoSansCJK-Regular.ttc',
				'/system/fonts/NotoSansJP-Regular.otf',
				'/system/fonts/NotoSerifCJK-Regular.ttc',
				'/system/fonts/DroidSansFallback.ttf',
				'/system/fonts/MiSansVF.ttf',
				'/system/fonts/MiSans-Regular.ttf',
				'/system/fonts/NotoSansSC-Regular.otf'
			];
		}
		else
		{
			candidates = [
				'/system/fonts/NotoSansCJK-Regular.ttc',
				'/system/fonts/NotoSansSC-Regular.otf',
				'/system/fonts/NotoSansHans-Regular.otf',
				'/system/fonts/NotoSerifCJK-Regular.ttc',
				'/system/fonts/DroidSansFallback.ttf',
				'/system/fonts/MiSansVF.ttf',
				'/system/fonts/MiSans-Regular.ttf'
			];
		}
		#elseif mac
		candidates = [
			'/System/Library/Fonts/Hiragino Sans GB.ttc',
			'/System/Library/Fonts/PingFang.ttc',
			'/System/Library/Fonts/STHeiti Light.ttc',
			'/Library/Fonts/Arial Unicode.ttf'
		];
		#elseif linux
		candidates = [
			'/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc',
			'/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc',
			'/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc',
			'/usr/share/fonts/truetype/wqy/wqy-microhei.ttc'
		];
		#end

		for (cand in candidates)
		{
			try
			{
				if (FileSystem.exists(cand))
				{
					var f = openfl.text.Font.fromFile(cand);
					if (f != null)
					{
						openfl.text.Font.registerFont(f);
						_cjkFontCache.set(group, cand);
						return cand;
					}
				}
			}
			catch (_:Dynamic) {}
		}
		_cjkFontMissing.set(group, true);
		#end
		return null;
	}

	public static function resolveUiFontForText(?text:String, ?fallbackFont:String = '_sans', ?langOverride:String):String
	{
		if (isCJKLanguage(langOverride) || containsCJK(text))
		{
			var cjk:Null<String> = resolveCJKFontPath(langOverride);
			if (cjk != null) return cjk;
		}
		return fallbackFont;
	}

	static public function font(key:String):String
	{
		var folderKey:String = Language.getFileTranslation('fonts/$key');
		if (folderKey == '_sans' || folderKey == '_serif' || folderKey == '_typewriter')
			return resolveUiFontForText(null, folderKey);
		#if MODS_ALLOWED
		var file:String = modFolders(folderKey);
		if(FileSystem.exists(file)) return file;
		#end
		if (isCJKLanguage() && (key == 'vcr.ttf' || key == 'pixel-latin.ttf' || key == 'loadScreen.ttf' || key == 'loadScreenBold.ttf'))
		{
			var cjkFont:Null<String> = resolveCJKFontPath();
			if (cjkFont != null) return cjkFont;
		}
		#if android
		var extFont:String = mobile.StorageUtil.getAssetsDirectory() + folderKey;
		if(FileSystem.exists(extFont)) return extFont;
		#end
		return 'assets/$folderKey';
	}

	public static function fileExists(key:String, type:AssetType, ?ignoreMods:Bool = false, ?parentFolder:String = null)
	{
		#if MODS_ALLOWED
		if(!ignoreMods && !bypassMods)
		{
			var modKey:String = key;
			if(parentFolder == 'songs') modKey = 'songs/$key';

			var resolvedMod:String = resolveModRelativePath(modKey);
			if (resolvedMod != null)
				return true;
			if (type == IMAGE && modKey != null && modKey.toLowerCase().endsWith('.png'))
			{
				var astcMod:String = resolveModRelativePath(modKey.substr(0, modKey.length - 4) + '.astc');
				if (astcMod != null)
					return true;
			}
		}
		#end
		#if sys
		var assetPath:String = getPath(key, type, parentFolder, false);
		if (FileSystem.exists(assetPath))
			return true;
		return OpenFlAssets.exists(assetPath);
		#else
		return (OpenFlAssets.exists(getPath(key, type, parentFolder, false)));
		#end
	}

	static public function getAtlas(key:String, ?parentFolder:String = null, ?allowGPU:Bool = true):FlxAtlasFrames
	{
		var useMod = false;
		var imageLoaded:FlxGraphic = image(key, parentFolder, allowGPU);
		if (imageLoaded == null)
			return null;
		var cachedFrames:FlxAtlasFrames = FlxAtlasFrames.findFrame(imageLoaded);
		if (cachedFrames != null)
			return cachedFrames;

		#if MODS_ALLOWED
		if (!bypassMods)
		{
			var baseImgKey:String = Language.getFileTranslation('images/$key');
			var resolvedImg:String = getPath(baseImgKey + '.png', IMAGE, parentFolder, true);
			if (resolvedImg == null || !FileSystem.exists(resolvedImg))
			{
				var resolvedAstc:String = getPath(baseImgKey + '.astc', IMAGE, parentFolder, true);
				if (resolvedAstc != null && FileSystem.exists(resolvedAstc))
					resolvedImg = resolvedAstc;
			}
			if (resolvedImg != null && FileSystem.exists(resolvedImg))
			{
				var siblingXml = haxe.io.Path.withoutExtension(resolvedImg) + '.xml';
				if (FileSystem.exists(siblingXml))
					return FlxAtlasFrames.fromSparrow(imageLoaded, scaleSparrowXmlIfNeeded(imageLoaded, File.getContent(siblingXml)));
				var siblingJson = haxe.io.Path.withoutExtension(resolvedImg) + '.json';
				if (FileSystem.exists(siblingJson))
					return FlxAtlasFrames.fromTexturePackerJson(imageLoaded, File.getContent(siblingJson));
			}
		}
		#end

		var myXml:Dynamic = getPath('images/$key.xml', TEXT, parentFolder, true);
		if(OpenFlAssets.exists(myXml) #if MODS_ALLOWED || (FileSystem.exists(myXml) && (useMod = true)) #end )
		{
			#if MODS_ALLOWED
			return FlxAtlasFrames.fromSparrow(imageLoaded, scaleSparrowXmlIfNeeded(imageLoaded, (useMod ? File.getContent(myXml) : myXml)));
			#else
			return FlxAtlasFrames.fromSparrow(imageLoaded, scaleSparrowXmlIfNeeded(imageLoaded, myXml));
			#end
		}
		else
		{
			var myJson:Dynamic = getPath('images/$key.json', TEXT, parentFolder, true);
			if(OpenFlAssets.exists(myJson) #if MODS_ALLOWED || (FileSystem.exists(myJson) && (useMod = true)) #end )
			{
				#if MODS_ALLOWED
				return FlxAtlasFrames.fromTexturePackerJson(imageLoaded, (useMod ? File.getContent(myJson) : myJson));
				#else
				return FlxAtlasFrames.fromTexturePackerJson(imageLoaded, myJson);
				#end
			}
		}
		return getPackerAtlas(key, parentFolder);
	}
	
	static public function getMultiAtlas(keys:Array<String>, ?parentFolder:String = null, ?allowGPU:Bool = true):FlxAtlasFrames
	{
		
		var parentFrames:FlxAtlasFrames = Paths.getAtlas(keys[0].trim());
		if(keys.length > 1)
		{
			var original:FlxAtlasFrames = parentFrames;
			parentFrames = new FlxAtlasFrames(parentFrames.parent);
			parentFrames.addAtlas(original, true);
			for (i in 1...keys.length)
			{
				var extraFrames:FlxAtlasFrames = Paths.getAtlas(keys[i].trim(), parentFolder, allowGPU);
				if(extraFrames != null)
					parentFrames.addAtlas(extraFrames, true);
			}
		}
		return parentFrames;
	}

	static function resolveAtlasTextSource(path:String):String
	{
		#if sys
		if(path != null && FileSystem.exists(path))
			return File.getContent(path);
		#end
		return path;
	}

	static public function getSparrowAtlas(key:String, ?parentFolder:String = null, ?allowGPU:Bool = true):FlxAtlasFrames
	{
		if(key.contains('psychic')) trace(key, parentFolder, allowGPU);
		var imageLoaded:FlxGraphic = image(key, parentFolder, allowGPU);
		var cachedFrames:FlxAtlasFrames = (imageLoaded != null) ? FlxAtlasFrames.findFrame(imageLoaded) : null;
		if (cachedFrames != null)
			return cachedFrames;

		var xmlPath:String = null;
		#if MODS_ALLOWED
		if (!bypassMods)
		{
			// always prefer the exact sibling.xml right beside the loaded disk.png/.astc so mod/cache atlases never pair with mismatched base XML
			var baseImgKey:String = Language.getFileTranslation('images/$key');
			var resolvedImg:String = getPath(baseImgKey + '.png', IMAGE, parentFolder, true);
			if (resolvedImg == null || !FileSystem.exists(resolvedImg))
			{
				var resolvedAstc:String = getPath(baseImgKey + '.astc', IMAGE, parentFolder, true);
				if (resolvedAstc != null && FileSystem.exists(resolvedAstc))
					resolvedImg = resolvedAstc;
			}
			if (resolvedImg != null && FileSystem.exists(resolvedImg))
			{
				var siblingXml = haxe.io.Path.withoutExtension(resolvedImg) + '.xml';
				if (FileSystem.exists(siblingXml)) xmlPath = siblingXml;
			}
			if (xmlPath == null)
			{
				var modXml:String = modsXml(key);
				if(FileSystem.exists(modXml)) xmlPath = modXml;
			}
		}
		#end
		if(xmlPath == null) xmlPath = getPath(Language.getFileTranslation('images/$key') + '.xml', TEXT, parentFolder);

		return FlxAtlasFrames.fromSparrow(imageLoaded, scaleSparrowXmlIfNeeded(imageLoaded, resolveAtlasTextSource(xmlPath)));
	}

	static public function prebuildSparrowAtlas(cacheKey:String, xmlSource:String):Bool
	{
		if (cacheKey == null || xmlSource == null || xmlSource.length == 0) return false;
		var g:FlxGraphic = currentTrackedAssets.get(cacheKey);
		if (!isGraphicValid(g)) return false;
		if (FlxAtlasFrames.findFrame(g) != null) return true;
		if (!xmlSource.contains('<SubTexture')) return false;
		try
		{
			FlxAtlasFrames.fromSparrow(g, scaleSparrowXmlIfNeeded(g, xmlSource));
			return true;
		}
		catch (_:Dynamic)
		{
			return false;
		}
	}

	static public function getPackerAtlas(key:String, ?parentFolder:String = null, ?allowGPU:Bool = true):FlxAtlasFrames
	{
		var imageLoaded:FlxGraphic = image(key, parentFolder, allowGPU);
		var cachedFrames:FlxAtlasFrames = (imageLoaded != null) ? FlxAtlasFrames.findFrame(imageLoaded) : null;
		if (cachedFrames != null)
			return cachedFrames;

		var txtPath:String = null;
		#if MODS_ALLOWED
		if (!bypassMods)
		{
			var modTxt:String = modsTxt(key);
			if(FileSystem.exists(modTxt)) txtPath = modTxt;
		}
		#end
		if(txtPath == null) txtPath = getPath(Language.getFileTranslation('images/$key') + '.txt', TEXT, parentFolder);

		return FlxAtlasFrames.fromSpriteSheetPacker(imageLoaded, resolveAtlasTextSource(txtPath));
	}

	static public function getAsepriteAtlas(key:String, ?parentFolder:String = null, ?allowGPU:Bool = true):FlxAtlasFrames
	{
		var imageLoaded:FlxGraphic = image(key, parentFolder, allowGPU);
		var cachedFrames:FlxAtlasFrames = (imageLoaded != null) ? FlxAtlasFrames.findFrame(imageLoaded) : null;
		if (cachedFrames != null)
			return cachedFrames;

		var jsonPath:String = null;
		#if MODS_ALLOWED
		if (!bypassMods)
		{
			var modJson:String = modsImagesJson(key);
			if(FileSystem.exists(modJson)) jsonPath = modJson;
		}
		#end
		if(jsonPath == null) jsonPath = getPath(Language.getFileTranslation('images/$key') + '.json', TEXT, parentFolder);

		return FlxAtlasFrames.fromTexturePackerJson(imageLoaded, resolveAtlasTextSource(jsonPath));
	}

	static public function formatToSongPath(path:String):String {
		if (path == null) return '';
		var len:Int = path.length;
		if (len == 0) return '';
		var buf = new StringBuf();
		var hasNonAscii = false;
		for (i in 0...len)
		{
			var c:Int = StringTools.fastCodeAt(path, i);
			// invalidChars = [~&;:<>#\s] -> '-'
			if (c == 126 || c == 38 || c == 59 || c == 58 || c == 60 || c == 62 || c == 35 || c == 32 || c == 9 || c == 10 || c == 13 || c == 11 || c == 12)
				buf.addChar(45);
			// hideChars = [.,'"%?!] -> skip
			else if (c == 46 || c == 44 || c == 39 || c == 34 || c == 37 || c == 63 || c == 33)
				continue;
			// ASCII A-Z -> a-z
			else if (c >= 65 && c <= 90)
				buf.addChar(c + 32);
			else
			{
				if (c > 127) hasNonAscii = true;
				buf.addChar(c);
			}
		}
		var out:String = buf.toString();
		return hasNonAscii ? out.toLowerCase() : out;
	}

	public static var currentTrackedSounds:Map<String, Sound> = [];
	#if sys
	public static var _vorbisMutex:sys.thread.Mutex = new sys.thread.Mutex();
	#if (cpp && android)
	static var _androidDisposedBmpBytes:Float = 0.0;
	#end
	#end
	static var _streamedSounds:Array<{snd:Sound, pinBytes:haxe.io.Bytes}> = [];
	static var _pendingTextureStreams:Array<{cacheKey:String, graphic:FlxGraphic, hdBitmap:BitmapData, useGpu:Bool, delay:Float}> = [];
	static var _retiredStreamBitmaps:Array<{bmp:BitmapData, ttl:Int}> = [];

	public static function prunePendingTextureStreams()
	{
		if (_pendingTextureStreams.length == 0) return;
		var i = _pendingTextureStreams.length - 1;
		while (i >= 0)
		{
			var item = _pendingTextureStreams[i];
			var stillTracked:Bool = (item != null && item.graphic != null && !item.graphic.isDestroyed
				&& currentTrackedAssets.get(item.cacheKey) == item.graphic);
			if (!stillTracked)
			{
				if (item != null && item.hdBitmap != null)
					_retiredStreamBitmaps.push({bmp: item.hdBitmap, ttl: 4});
				_pendingTextureStreams.splice(i, 1);
			}
			i--;
		}
	}

	@:access(openfl.display.BitmapData)
	public static function updateTextureStreaming(elapsed:Float)
	{
		// Deferred safe disposal: never dispose a BitmapData/GL texture on the same frame sprites may draw it
		if (_retiredStreamBitmaps.length > 0)
		{
			var ri = _retiredStreamBitmaps.length - 1;
			while (ri >= 0)
			{
				var rItem = _retiredStreamBitmaps[ri];
				if (rItem == null || rItem.bmp == null)
				{
					_retiredStreamBitmaps.splice(ri, 1);
				}
				else
				{
					rItem.ttl--;
					if (rItem.ttl <= 0)
					{
						disposeBitmapData(rItem.bmp);
						_retiredStreamBitmaps.splice(ri, 1);
					}
				}
				ri--;
			}
		}

		if (_pendingTextureStreams.length == 0) return;
		// pause countdown while LoadingState is still preloading so textures upgrade cleanly after entering PlayState
		if (FlxG.state != null && Std.isOfType(FlxG.state, states.LoadingState)) return;
		var dt:Float = Math.min(0.05, Math.max(0.0, elapsed));
		var upgradedCount = 0;
		var i = _pendingTextureStreams.length - 1;
		while (i >= 0)
		{
			var item = _pendingTextureStreams[i];
			if (item == null || item.graphic == null || item.graphic.isDestroyed || item.hdBitmap == null)
			{
				if (item != null && item.hdBitmap != null)
					_retiredStreamBitmaps.push({bmp: item.hdBitmap, ttl: 4});
				_pendingTextureStreams.splice(i, 1);
				i--;
				continue;
			}
			item.delay -= dt;
			// Upgrade at most 1 texture per frame for silky progressive pop-in with zero frame spikes
			if (upgradedCount < 1 && item.delay <= 0)
			{
				upgradedCount++;
				var hd = item.hdBitmap;
				var oldBmp = item.graphic.bitmap;
				var uploadOk:Bool = (hd.width > 0 && hd.height > 0);
				if (uploadOk && item.useGpu && hd.image != null && FlxG.stage != null && FlxG.stage.context3D != null)
				{
					try
					{
						hd.lock();
						if (hd.__texture == null)
						{
							hd.image.premultiplied = true;
							hd.getTexture(FlxG.stage.context3D);
						}
						if (hd.__texture != null)
						{
							hd.__surface = null;
							hd.disposeImage();
							if (hd.image != null)
							{
								hd.image.data = null;
								hd.image = null;
							}
							hd.readable = false;
						}
						else
						{
							uploadOk = false;
						}
					}
					catch (_:Dynamic)
					{
						uploadOk = false;
					}
				}
				if (uploadOk)
				{
					try { item.graphic.bitmap = hd; } catch (_:Dynamic) { uploadOk = false; }
				}
				if (uploadOk && oldBmp != null && oldBmp != hd)
					_retiredStreamBitmaps.push({bmp: oldBmp, ttl: 4});
				else if (!uploadOk && hd != null && hd != oldBmp)
					_retiredStreamBitmaps.push({bmp: hd, ttl: 4});
				_pendingTextureStreams.splice(i, 1);
			}
			i--;
		}
	}

	public static inline function isAudioStreamingEnabled():Bool
	{
		#if (lime_cffi && lime_vorbis && !macro)
		if (ClientPrefs.data == null || !ClientPrefs.data.audioStreaming) return false;
		if (states.PlayState.chartingMode) return false;
		if (FlxG.state != null && Std.isOfType(FlxG.state, states.editors.ChartingState)) return false;
		return true;
		#else
		return false;
		#end
	}

	@:access(openfl.media.Sound)
	static function evictUnusedStreamedSounds()
	{
		if (_streamedSounds.length == 0) return;
		// Never free streamed OpenAL buffers mid-song inside PlayState
		if (FlxG.state != null && Std.isOfType(FlxG.state, states.PlayState)) return;
		var kept:Array<{snd:Sound, pinBytes:haxe.io.Bytes}> = [];
		for (entry in _streamedSounds)
		{
			if (entry == null || entry.snd == null) continue;
			if (isSoundStillInUse(entry.snd))
			{
				kept.push(entry);
				continue;
			}
			try
			{
				if (entry.snd.__buffer != null)
				{
					disposeAudioBuffer(entry.snd.__buffer);
					entry.snd.__buffer = null;
				}
			}
			catch (_:Dynamic) {}
			try { entry.snd.close(); } catch (_:Dynamic) {}
			entry.pinBytes = null;
		}
		_streamedSounds = kept;
	}

	@:access(openfl.media.Sound)
	public static function releaseStreamedSound(snd:Sound):Void
	{
		if (snd == null) return;
		var kept:Array<{snd:Sound, pinBytes:haxe.io.Bytes}> = [];
		for (entry in _streamedSounds)
		{
			if (entry == null || entry.snd == null) continue;
			if (entry.snd == snd) continue;
			kept.push(entry);
		}
		_streamedSounds = kept;
		try
		{
			if (snd.__buffer != null)
			{
				disposeAudioBuffer(snd.__buffer);
				snd.__buffer = null;
			}
		}
		catch (_:Dynamic) {}
		try { snd.close(); } catch (_:Dynamic) {}
	}

	public static function loadMusicStreamed(key:String, ?modsAllowed:Bool = true):Null<Sound>
	{
		var translatedKey = Language.getFileTranslation('music/$key') + '.$SOUND_EXT';
		var file:String = getPath(translatedKey, SOUND, null, modsAllowed);
		var streamed:Sound = tryLoadStreamedOggPath(file, true);
		#if MODS_ALLOWED
		if (streamed == null && modsAllowed && !bypassMods)
		{
			var baseFile:String = getPath(translatedKey, SOUND, null, false);
			if (baseFile != file)
				streamed = tryLoadStreamedOggPath(baseFile, true);
		}
		#end
		return streamed;
	}

	public static function tryLoadStreamedOggPath(file:String, forceStream:Bool = false):Null<Sound>
	{
		if (file == null || file.length == 0 || (!forceStream && !isAudioStreamingEnabled())) return null;
		if (!file.toLowerCase().endsWith('.ogg')) return null;
		#if (lime_cffi && lime_vorbis && !macro)
		var vf:lime.media.vorbis.VorbisFile = null;
		var pinnedBytes:haxe.io.Bytes = null;
		#if sys
		_vorbisMutex.acquire();
		#end
		var streamedSnd:Null<Sound> = null;
		try
		{
			#if sys
			if (FileSystem.exists(file) && !FileSystem.isDirectory(file))
			{
				var sz:Int = 0;
				try { sz = FileSystem.stat(file).size; } catch (_:Dynamic) { sz = 0; }
				// skip tiny OGG files (< 128 KB) so short stingers/SFX stay in PCM
				if (sz >= 131072)
					vf = lime.media.vorbis.VorbisFile.fromFile(file);
			}
			#end
			if (vf == null && OpenFlAssets.exists(file, SOUND))
			{
				var rawBytes:haxe.io.Bytes = OpenFlAssets.getBytes(file);
				if (rawBytes != null && rawBytes.length >= 131072)
				{
					vf = lime.media.vorbis.VorbisFile.fromBytes(rawBytes);
					if (vf != null) pinnedBytes = rawBytes;
				}
			}
			if (vf != null)
			{
				var info = vf.info();
				var totalSamples:Int = haxe.Int64.toInt(vf.pcmTotal());
				if (info != null && info.channels > 0 && info.rate > 0 && totalSamples > 0)
				{
					// verify first read succeeds cleanly (no initial OV_HOLE / chained-stream break)
					var probe = haxe.io.Bytes.alloc(4096);
					var probeRead:Int = vf.read(probe, 0, 4096, false, 2, true);
					if (probeRead > 0 && vf.pcmSeek(0) == 0)
					{
						var ab = lime.media.AudioBuffer.fromVorbisFile(vf);
						if (ab != null && ab.sampleRate > 0 && ab.channels > 0)
						{
							var snd = Sound.fromAudioBuffer(ab);
							if (snd != null)
							{
								streamedSnd = snd;
								vf = null; // ownership transferred to AudioBuffer
							}
							else
							{
								disposeAudioBuffer(ab);
								vf = null;
							}
						}
						else if (ab != null)
						{
							disposeAudioBuffer(ab);
							vf = null;
						}
					}
				}
			}
		}
		catch (e:Dynamic)
		{
			trace('[Paths] Streamed OGG open failed, falling back to PCM: $file ($e)');
			streamedSnd = null;
		}
		if (vf != null) try { vf.clear(); } catch (_:Dynamic) {}
		#if sys
		_vorbisMutex.release();
		#end
		if (streamedSnd != null)
		{
			_streamedSounds.push({snd: streamedSnd, pinBytes: pinnedBytes});
			var baseIdx:Int = file.lastIndexOf('/');
			var shortFile:String = (baseIdx >= 0) ? file.substr(baseIdx + 1) : file;
			backend.DebugTrace.code('SND:STREAM', 'file=$shortFile mem=${pinnedBytes != null ? pinnedBytes.length : 0}');
			return streamedSnd;
		}
		#end
		return null;
	}

	@:access(lime.media.AudioBuffer)
	public static function disposeAudioBuffer(ab:lime.media.AudioBuffer)
	{
		if (ab == null) return;
		#if (lime_cffi && !macro)
		if (ab.__srcBuffer != null)
		{
			try lime.media.openal.AL.deleteBuffer(ab.__srcBuffer) catch (_:Dynamic) {}
			ab.__srcBuffer = null;
		}
		#end
		#if (lime_vorbis && !macro)
		if (ab.__srcVorbisFile != null)
		{
			try ab.__srcVorbisFile.clear() catch (_:Dynamic) {}
			ab.__srcVorbisFile = null;
		}
		#end
		ab.data = null;
		try ab.dispose() catch (_:Dynamic) {}
	}

	#if (lime_cffi && lime_vorbis && !macro)
	static function decodeOggVorbisSafe(openFn:Void->lime.media.vorbis.VorbisFile):Null<lime.media.AudioBuffer>
	{
		#if sys
		_vorbisMutex.acquire();
		#end
		var vf:lime.media.vorbis.VorbisFile = null;
		var result:Null<lime.media.AudioBuffer> = null;
		try
		{
			vf = openFn();
			if (vf != null)
			{
				var info = vf.info();
				if (info != null && info.channels > 0 && info.rate > 0)
				{
					var out = new haxe.io.BytesBuffer();
					var scratch = haxe.io.Bytes.alloc(4096);
					while (true)
					{
						var n:Int = vf.read(scratch, 0, 4096, false, 2, true);
						if (n > 0)
							out.addBytes(scratch, 0, n);
						else if (n == 0)
							break;
						else if (n != -131) // OV_HOLE: skip packet gap and continue
							break;
					}
					vf.clear();
					vf = null;
					var pcm = out.getBytes();
					if (pcm != null && pcm.length > 0)
					{
						var ab = new lime.media.AudioBuffer();
						ab.channels = info.channels;
						ab.sampleRate = info.rate;
						ab.bitsPerSample = 16;
						ab.data = new lime.utils.UInt8Array(pcm);
						result = ab;
					}
				}
			}
		}
		catch (_:Dynamic) {}
		if (vf != null) try vf.clear() catch (_:Dynamic) {}
		#if sys
		_vorbisMutex.release();
		#end
		return result;
	}
	#end

	public static function safeAudioBufferFromBytes(bytes:haxe.io.Bytes):Null<lime.media.AudioBuffer>
	{
		if (bytes == null || bytes.length < 4) return null;
		var isOgg = (bytes.get(0) == 0x4F && bytes.get(1) == 0x67 && bytes.get(2) == 0x67 && bytes.get(3) == 0x53);
		#if (lime_cffi && lime_vorbis && !macro)
		if (isOgg)
			return decodeOggVorbisSafe(() -> lime.media.vorbis.VorbisFile.fromBytes(bytes));
		#end
		#if sys
		_vorbisMutex.acquire();
		#end
		var nativeAb:lime.media.AudioBuffer = null;
		try
		{
			nativeAb = lime.media.AudioBuffer.fromBytes(bytes);
		}
		catch (_:Dynamic) {}
		#if sys
		_vorbisMutex.release();
		#end
		if (nativeAb != null) return nativeAb;
		return null;
	}

	public static function safeAudioBufferFromFile(file:String):Null<lime.media.AudioBuffer>
	{
		if (file == null || file.length == 0) return null;
		#if sys
		if (!FileSystem.exists(file)) return null;
		var isOgg:Bool = file.toLowerCase().endsWith('.ogg');
		#if (lime_cffi && lime_vorbis && !macro)
		if (isOgg)
			return decodeOggVorbisSafe(() -> lime.media.vorbis.VorbisFile.fromFile(file));
		#end
		_vorbisMutex.acquire();
		var nativeAb:lime.media.AudioBuffer = null;
		try
		{
			nativeAb = lime.media.AudioBuffer.fromFile(file);
		}
		catch (_:Dynamic) {}
		_vorbisMutex.release();
		if (nativeAb != null) return nativeAb;
		return null;
		#else
		return null;
		#end
	}

	public static function safeSoundFromFile(file:String):Null<Sound>
	{
		if (file == null || file.length == 0) return null;
		#if sys
		if (!FileSystem.exists(file)) return null;
		try
		{
			if (file.toLowerCase().endsWith('.ogg'))
			{
				var ab = safeAudioBufferFromFile(file);
				if (ab != null)
				{
					var snd:Sound = Sound.fromAudioBuffer(ab);
					if (snd != null) return snd;
				}
				return null;
			}
			var snd:Sound = Sound.fromFile(file);
			if (snd != null) return snd;
		}
		catch (e:Dynamic)
		{
			trace('[Paths] Failed loading sound from file (corrupt or unsupported): $file ($e)');
		}
		#end
		return null;
	}

	public static function tryLoadSoundPath(file:String):Null<Sound>
	{
		if (file == null || file.length == 0) return null;
		#if sys
		if (FileSystem.exists(file))
			return safeSoundFromFile(file);
		#end
		if (OpenFlAssets.exists(file, SOUND))
		{
			try
			{
				#if (lime_cffi && lime_vorbis && !macro)
				if (file.toLowerCase().endsWith('.ogg'))
				{
					var rawBytes:haxe.io.Bytes = OpenFlAssets.getBytes(file);
					if (rawBytes != null)
					{
						var ab = safeAudioBufferFromBytes(rawBytes);
						if (ab != null)
						{
							var snd:Sound = Sound.fromAudioBuffer(ab);
							if (snd != null) return snd;
						}
					}
				}
				#end
				return OpenFlAssets.getSound(file, false);
			}
			catch (e:Dynamic)
			{
				trace('[Paths] Failed loading sound asset: $file ($e)');
			}
		}
		return null;
	}

	public static function returnSound(key:String, ?path:String, ?modsAllowed:Bool = true, ?beepOnNull:Bool = true)
	{
		var translatedKey = Language.getFileTranslation(key) + '.$SOUND_EXT';
		var file:String = getPath(translatedKey, SOUND, path, modsAllowed);

		// Opt-in Audio Streaming: open a dedicated VorbisFile stream for song tracks (never shared in currentTrackedSounds)
		if (path == 'songs' && isAudioStreamingEnabled())
		{
			var streamed:Sound = tryLoadStreamedOggPath(file);
			#if MODS_ALLOWED
			if (streamed == null && modsAllowed && !bypassMods)
			{
				var baseFile:String = getPath(translatedKey, SOUND, path, false);
				if (baseFile != file)
					streamed = tryLoadStreamedOggPath(baseFile);
			}
			#end
			if (streamed != null)
				return streamed;
		}

		//trace('precaching sound: $file');
		if(!currentTrackedSounds.exists(file) || currentTrackedSounds.get(file) == null)
		{
			var loadedSnd:Sound = tryLoadSoundPath(file);
			#if MODS_ALLOWED
			// if a mod audio file exists on disk but is corrupt/unreadable, fall back to the base game audio
			if (loadedSnd == null && modsAllowed && !bypassMods)
			{
				var baseFile:String = getPath(translatedKey, SOUND, path, false);
				if (baseFile != file)
				{
					loadedSnd = currentTrackedSounds.get(baseFile);
					if (loadedSnd == null)
						loadedSnd = tryLoadSoundPath(baseFile);
				}
			}
			#end
			if (loadedSnd != null)
			{
				currentTrackedSounds.set(file, loadedSnd);
			}
			else if(beepOnNull && !backend.VSliceModCompat.isActive())
			{
				trace('SOUND NOT FOUND OR UNREADABLE: $key, PATH: $path');
				FlxG.log.error('SOUND NOT FOUND OR UNREADABLE: $key, PATH: $path');
				return FlxAssets.getSound('flixel/sounds/beep');
			}
		}
		if (!localTrackedAssets.contains(file))
			localTrackedAssets.push(file);
		return currentTrackedSounds.get(file);
	}

	#if MODS_ALLOWED
	inline static public function mods(key:String = '')
		return mobile.StorageUtil.getModsDirectory() + key;

	inline static public function modsJson(key:String)
		return modFolders('data/' + key + '.json');

	inline static public function modsVideo(key:String)
		return modFolders('videos/' + key + '.' + VIDEO_EXT);

	inline static public function modsSounds(path:String, key:String)
		return modFolders(path + '/' + key + '.' + SOUND_EXT);

	inline static public function modsImages(key:String)
		return modFolders('images/' + key + '.png');

	inline static public function modsXml(key:String)
		return modFolders('images/' + key + '.xml');

	inline static public function modsTxt(key:String)
		return modFolders('images/' + key + '.txt');

	inline static public function modsImagesJson(key:String)
		return modFolders('images/' + key + '.json');

	static function checkModFileWithVSliceSubdirs(prefixDir:String, key:String):String
	{
		var direct:String = mods(prefixDir + key);
		if (FileSystem.exists(direct))
			return direct;

		if (VSliceModCompat.shouldScanVSliceAssets() && !key.startsWith('shared/') && !key.startsWith('preload/'))
		{
			var sharedPath:String = mods(prefixDir + 'shared/' + key);
			if (FileSystem.exists(sharedPath))
				return sharedPath;
			var preloadPath:String = mods(prefixDir + 'preload/' + key);
			if (FileSystem.exists(preloadPath))
				return preloadPath;
			if (key.startsWith('videos/') && !key.startsWith('videos/videos/'))
			{
				var nestedVidPath:String = mods(prefixDir + 'videos/' + key);
				if (FileSystem.exists(nestedVidPath))
					return nestedVidPath;
			}
			if (currentLevel != null && currentLevel.length > 0 && currentLevel != 'shared' && currentLevel != 'preload')
			{
				var lvlPath:String = mods(prefixDir + currentLevel + '/' + key);
				if (FileSystem.exists(lvlPath))
					return lvlPath;
			}
			if (key.startsWith('images/'))
			{
				for (wkLib in ['week1', 'week2', 'week3', 'week4', 'week5', 'week6', 'week7', 'weekend1'])
				{
					if (wkLib == currentLevel) continue;
					var wkPath:String = mods(prefixDir + wkLib + '/' + key);
					if (FileSystem.exists(wkPath))
						return wkPath;
				}
			}
			if (key.startsWith('images/gameplay/') || key.startsWith('images/ui/'))
			{
				var direct08:String = mods(prefixDir + key.substr(7));
				if (FileSystem.exists(direct08))
					return direct08;
			}
		}
		return null;
	}

	#if (sys && !windows)
	static var _ciDirCache:Map<String, Map<String, String>> = new Map();
	static var _ciRootExistsCache:Map<String, Bool> = new Map();
	static var _ciDirMutex:sys.thread.Mutex = new sys.thread.Mutex();

	public static function resolveCaseInsensitiveInRoot(rootDir:String, relKey:String):String
	{
		if (rootDir == null || relKey == null || relKey.length == 0) return null;
		var cur:String = rootDir.endsWith('/') ? rootDir.substr(0, rootDir.length - 1) : rootDir;
		var isDynamicCacheRoot = (cur.indexOf('modsCache') >= 0);

		_ciDirMutex.acquire();
		var rootKnown:Null<Bool> = _ciRootExistsCache.get(cur);
		_ciDirMutex.release();
		if (rootKnown == null)
		{
			var existsNow = FileSystem.exists(cur);
			if (!isDynamicCacheRoot || existsNow)
			{
				_ciDirMutex.acquire();
				_ciRootExistsCache.set(cur, existsNow);
				_ciDirMutex.release();
			}
			if (!existsNow) return null;
		}
		else if (!rootKnown)
		{
			return null;
		}

		var parts = relKey.replace('\\', '/').split('/');
		var totalParts:Int = parts.length;
		for (pi in 0...totalParts)
		{
			var part:String = parts[pi];
			if (part == null || part.length == 0) continue;

			_ciDirMutex.acquire();
			var dirMap:Map<String, String> = _ciDirCache.get(cur);
			var cachedMatch:String = (dirMap != null) ? dirMap.get(part.toLowerCase()) : null;
			_ciDirMutex.release();

			if (dirMap != null)
			{
				if (cachedMatch != null)
				{
					cur = cur + '/' + cachedMatch;
					continue;
				}
				if (!isDynamicCacheRoot)
					return null;
			}

			// directory not yet listed (or dynamic modsCache/ root receiving fresh downloads): list once and cache
			var freshMap = new Map<String, String>();
			var isDirOk = false;
			try
			{
				if (FileSystem.exists(cur) && FileSystem.isDirectory(cur))
				{
					isDirOk = true;
					for (entry in FileSystem.readDirectory(cur))
						freshMap.set(entry.toLowerCase(), entry);
				}
			}
			catch (_:Dynamic) {}

			if (!isDynamicCacheRoot || isDirOk)
			{
				_ciDirMutex.acquire();
				_ciDirCache.set(cur, freshMap);
				_ciDirMutex.release();
			}

			var matched:String = freshMap.get(part.toLowerCase());
			if (matched == null)
				return null;
			cur = cur + '/' + matched;
		}
		return cur;
	}
	#end

	public static function resolveModRelativePathForFolder(modDir:String, key:String, useOnlineState:Bool = true):String
	{
		if (key == null || key.length == 0) return null;
		var cacheRoot:String = (useOnlineState && Mods.onlineModCacheRoot != null) ? Mods.onlineModCacheRoot : '';
		var strictCache = (useOnlineState && Mods.onlineStrictCacheOnly);
		var inOnlineMatch = (useOnlineState && online.OnlineManager.isInMatch());
		var hasManifestFilter:Bool = (useOnlineState && Mods.onlineManifestAllowed != null);
		var cleanMod:String = (modDir != null) ? modDir : '';

		var memoKey:String = null;
		var syncActiveNow:Bool = #if sys (online.OnlineModSync.progress != null && online.OnlineModSync.progress.active) #else false #end;
		var canMemoOnline = inOnlineMatch && !syncActiveNow;
		if ((!hasManifestFilter && cacheRoot.length == 0) || canMemoOnline)
		{
			memoKey = '$cleanMod|$cacheRoot|${strictCache ? 1 : 0}|${inOnlineMatch ? 1 : 0}|${hasManifestFilter ? 1 : 0}|$key';
			#if sys
			_modPathMutex.acquire();
			var cachedRes:String = _modRelPathCache.get(memoKey);
			_modPathMutex.release();
			#else
			var cachedRes:String = _modRelPathCache.get(memoKey);
			#end
			if (cachedRes != null)
				return cachedRes.length > 0 ? cachedRes : null;
		}

		inline function storeAndReturn(val:String):String
		{
			if (memoKey != null)
			{
				var enc:String = (val != null) ? val : '';
				#if sys
				_modPathMutex.acquire();
				_modRelPathCache.set(memoKey, enc);
				_modPathMutex.release();
				#else
				_modRelPathCache.set(memoKey, enc);
				#end
			}
			return val;
		}

		if (hasManifestFilter && cleanMod.length > 0
			&& !Mods.isOnlineFileAllowed(key)
			&& !((key.startsWith('images/gameplay/') || key.startsWith('images/ui/')) && Mods.isOnlineFileAllowed(key.substr(7))))
			return storeAndReturn(null);

		if (cacheRoot.length > 0)
		{
			var directCache:String = cacheRoot + key;
			if (FileSystem.exists(directCache)) return storeAndReturn(directCache);
			if (VSliceModCompat.shouldScanVSliceAssets() && !key.startsWith('shared/') && !key.startsWith('preload/'))
			{
				var sharedCache = cacheRoot + 'shared/' + key;
				if (FileSystem.exists(sharedCache)) return storeAndReturn(sharedCache);
				var preloadCache = cacheRoot + 'preload/' + key;
				if (FileSystem.exists(preloadCache)) return storeAndReturn(preloadCache);
				if (key.startsWith('videos/') && !key.startsWith('videos/videos/'))
				{
					var nestedVidCache = cacheRoot + 'videos/' + key;
					if (FileSystem.exists(nestedVidCache)) return storeAndReturn(nestedVidCache);
				}
				if (key.startsWith('images/gameplay/') || key.startsWith('images/ui/'))
				{
					var directCache08 = cacheRoot + key.substr(7);
					if (FileSystem.exists(directCache08)) return storeAndReturn(directCache08);
				}
			}
			#if (sys && !windows)
			var ciCache:String = resolveCaseInsensitiveInRoot(cacheRoot, key);
			if (ciCache != null) return storeAndReturn(ciCache);
			if (VSliceModCompat.shouldScanVSliceAssets() && !key.startsWith('shared/') && !key.startsWith('preload/'))
			{
				var ciShared:String = resolveCaseInsensitiveInRoot(cacheRoot, 'shared/' + key);
				if (ciShared != null) return storeAndReturn(ciShared);
				var ciPreload:String = resolveCaseInsensitiveInRoot(cacheRoot, 'preload/' + key);
				if (ciPreload != null) return storeAndReturn(ciPreload);
				if (key.startsWith('videos/') && !key.startsWith('videos/videos/'))
				{
					var ciNestedVid:String = resolveCaseInsensitiveInRoot(cacheRoot, 'videos/' + key);
					if (ciNestedVid != null) return storeAndReturn(ciNestedVid);
				}
				if (key.startsWith('images/gameplay/') || key.startsWith('images/ui/'))
				{
					var ciCache08:String = resolveCaseInsensitiveInRoot(cacheRoot, key.substr(7));
					if (ciCache08 != null) return storeAndReturn(ciCache08);
				}
			}
			#end
			if (strictCache)
				return storeAndReturn(null);
		}

		if (cleanMod.length > 0)
		{
			if (hasManifestFilter && !Mods.isOnlineFileAllowed(key)) return storeAndReturn(null);
			#if (sys && !windows)
			var ciMod:String = resolveCaseInsensitiveInRoot(mods(cleanMod + '/'), key);
			if (ciMod != null) return storeAndReturn(ciMod);
			if (VSliceModCompat.shouldScanVSliceAssets() && !key.startsWith('shared/') && !key.startsWith('preload/'))
			{
				var ciModShared:String = resolveCaseInsensitiveInRoot(mods(cleanMod + '/'), 'shared/' + key);
				if (ciModShared != null) return storeAndReturn(ciModShared);
				var ciModPreload:String = resolveCaseInsensitiveInRoot(mods(cleanMod + '/'), 'preload/' + key);
				if (ciModPreload != null) return storeAndReturn(ciModPreload);
				if (currentLevel != null && currentLevel.length > 0 && currentLevel != 'shared' && currentLevel != 'preload')
				{
					var ciModLvl:String = resolveCaseInsensitiveInRoot(mods(cleanMod + '/'), currentLevel + '/' + key);
					if (ciModLvl != null) return storeAndReturn(ciModLvl);
				}
				if (key.startsWith('images/'))
				{
					for (wkLib in ['week1', 'week2', 'week3', 'week4', 'week5', 'week6', 'week7', 'weekend1'])
					{
						if (wkLib == currentLevel) continue;
						var ciModWk:String = resolveCaseInsensitiveInRoot(mods(cleanMod + '/'), wkLib + '/' + key);
						if (ciModWk != null) return storeAndReturn(ciModWk);
					}
				}
				if (key.startsWith('images/gameplay/') || key.startsWith('images/ui/'))
				{
					var ciMod08:String = resolveCaseInsensitiveInRoot(mods(cleanMod + '/'), key.substr(7));
					if (ciMod08 != null) return storeAndReturn(ciMod08);
				}
			}
			#else
			var hit:String = checkModFileWithVSliceSubdirs(cleanMod + '/', key);
			if (hit != null) return storeAndReturn(hit);
			#end
			if (!strictCache && !inOnlineMatch)
			{
				#if (sys && !windows)
				var ciRoot:String = resolveCaseInsensitiveInRoot(mods(''), key);
				if (ciRoot != null) return storeAndReturn(ciRoot);
				if (VSliceModCompat.shouldScanVSliceAssets() && !key.startsWith('shared/') && !key.startsWith('preload/'))
				{
					var ciRootShared:String = resolveCaseInsensitiveInRoot(mods(''), 'shared/' + key);
					if (ciRootShared != null) return storeAndReturn(ciRootShared);
					var ciRootPreload:String = resolveCaseInsensitiveInRoot(mods(''), 'preload/' + key);
					if (ciRootPreload != null) return storeAndReturn(ciRootPreload);
				}
				#else
				var rootHit:String = checkModFileWithVSliceSubdirs('', key);
				if (rootHit != null) return storeAndReturn(rootHit);
				#end
			}
			// active mod always checked first above. if missing, allow global mods only as fallback when allowed
			if (strictCache || !Mods.allowGlobalMods())
				return storeAndReturn(null);
		}

		if (strictCache || !Mods.allowGlobalMods())
			return storeAndReturn(null);

		for (mod in Mods.getGlobalMods())
		{
			#if (sys && !windows)
			var ciG:String = resolveCaseInsensitiveInRoot(mods(mod + '/'), key);
			if (ciG != null) return storeAndReturn(ciG);
			if (VSliceModCompat.shouldScanVSliceAssets() && !key.startsWith('shared/') && !key.startsWith('preload/'))
			{
				var ciGS:String = resolveCaseInsensitiveInRoot(mods(mod + '/'), 'shared/' + key);
				if (ciGS != null) return storeAndReturn(ciGS);
				var ciGP:String = resolveCaseInsensitiveInRoot(mods(mod + '/'), 'preload/' + key);
				if (ciGP != null) return storeAndReturn(ciGP);
			}
			#else
			var hit:String = checkModFileWithVSliceSubdirs(mod + '/', key);
			if (hit != null) return storeAndReturn(hit);
			#end
		}

		#if (sys && !windows)
		var ciTop:String = resolveCaseInsensitiveInRoot(mods(''), key);
		if (ciTop != null) return storeAndReturn(ciTop);
		if (VSliceModCompat.shouldScanVSliceAssets() && !key.startsWith('shared/') && !key.startsWith('preload/'))
		{
			var ciTopS:String = resolveCaseInsensitiveInRoot(mods(''), 'shared/' + key);
			if (ciTopS != null) return storeAndReturn(ciTopS);
			var ciTopP:String = resolveCaseInsensitiveInRoot(mods(''), 'preload/' + key);
			if (ciTopP != null) return storeAndReturn(ciTopP);
		}
		return storeAndReturn(null);
		#else
		return storeAndReturn(checkModFileWithVSliceSubdirs('', key));
		#end
	}

	static function resolveModRelativePath(key:String):String
	{
		var curMod:String = Mods.currentModDirectory;
		if ((curMod == null || curMod.length == 0)
			&& VSliceModCompat.activeVoiceTrackOverlayMod != null
			&& VSliceModCompat.activeVoiceTrackOverlayMod.length > 0)
		{
			var overlayHit:String = resolveModRelativePathForFolder(VSliceModCompat.activeVoiceTrackOverlayMod, key, true);
			if (overlayHit != null) return overlayHit;
		}
		var direct:String = resolveModRelativePathForFolder(curMod, key, true);
		if (direct != null) return direct;
		if ((Mods.onlineModCacheRoot == null || Mods.onlineModCacheRoot.length == 0) && !Mods.onlineStrictCacheOnly)
		{
			for (depMod in VSliceModCompat.getActiveDependencyMods())
			{
				var depHit:String = resolveModRelativePathForFolder(depMod, key, true);
				if (depHit != null) return depHit;
			}
		}
		return null;
	}

	static public function modFolders(key:String)
	{
		var resolved:String = resolveModRelativePath(key);
		return resolved != null ? resolved : mods(key);
	}
	#else
	inline static public function mods(key:String = ''):String
		return '';

	static public function modFolders(key:String):String
		return '';

	public static function resolveCaseInsensitiveInRoot(rootDir:String, relKey:String):String
		return null;

	public static function resolveModRelativePathForFolder(modDir:String, key:String, useOnlineState:Bool = true):String
		return null;
	#end

	#if flxanimate
	public static function loadAnimateAtlas(spr:FlxAnimate, folderOrImg:Dynamic, spriteJson:Dynamic = null, animationJson:Dynamic = null)
	{
		var changedAnimJson = false;
		var changedAtlasJson = false;
		var changedImage = false;
		
		if(spriteJson != null)
		{
			changedAtlasJson = true;
			spriteJson = readText(spriteJson);
		}

		if(animationJson != null) 
		{
			changedAnimJson = true;
			animationJson = readText(animationJson);
		}

		// is folder or image path
		if(Std.isOfType(folderOrImg, String))
		{
			var originalPath:String = folderOrImg;
			for (i in 0...10)
			{
				var st = '$i';
				if(i == 0) st = '';

				if(!changedAtlasJson)
				{
					spriteJson = getTextFromFile('images/$originalPath/spritemap$st.json');
					if(spriteJson != null)
					{
						//trace('found Sprite Json');
						changedImage = true;
						changedAtlasJson = true;
						folderOrImg = image('$originalPath/spritemap$st', null, false);
						break;
					}
				}
				else if(fileExists('images/$originalPath/spritemap$st.png', IMAGE))
				{
					//trace('found Sprite PNG');
					changedImage = true;
					folderOrImg = image('$originalPath/spritemap$st', null, false);
					break;
				}
			}

			if(!changedImage)
			{
				//trace('Changing folderOrImg to FlxGraphic');
				changedImage = true;
				folderOrImg = image(originalPath, null, false);
			}

			if(!changedAnimJson)
			{
				//trace('found Animation Json');
				changedAnimJson = true;
				animationJson = getTextFromFile('images/$originalPath/Animation.json');
			}
		}

		//trace(folderOrImg);
		//trace(spriteJson);
		//trace(animationJson);
		if(folderOrImg == null || spriteJson == null || animationJson == null)
		{
			trace('[Paths] Missing animate atlas resource(s) for loadAnimateAtlas');
			return;
		}
		spr.loadAtlasEx(folderOrImg, spriteJson, animationJson);
	}
	#end

	static var _customMenuMusicPath:String = '';
	static var _customMenuMusicSound:Sound = null;

	public static function getCustomMenuMusicDir():String
	{
		#if sys
		return mobile.StorageUtil.getModsDirectory() + 'CustomMusicMenu/';
		#else
		return '';
		#end
	}

	public static function isSafeMenuMusicName(name:String):Bool
	{
		if (name == null) return false;
		var s = name.trim();
		if (s.length == 0 || s.length > 128) return false;
		if (s.indexOf('..') >= 0 || s.indexOf('/') >= 0 || s.indexOf('\\') >= 0) return false;
		for (i in 0...s.length)
		{
			var c = s.charCodeAt(i);
			if (c < 32 || c == 127) return false;
		}
		return true;
	}

	public static function listMenuMusicOptions():Array<String>
	{
		var out:Array<String> = ['freakyMenu', 'None'];
		#if sys
		var dir = getCustomMenuMusicDir();
		if (dir.length > 0)
		{
			try
			{
				if (FileSystem.exists(dir) && FileSystem.isDirectory(dir))
				{
					var found:Array<String> = [];
					for (file in FileSystem.readDirectory(dir))
					{
						if (file == null || file.startsWith('.')) continue;
						var low = file.toLowerCase();
						if (!low.endsWith('.ogg') && !low.endsWith('.mp3')) continue;
						var full = dir + file;
						try { if (FileSystem.isDirectory(full)) continue; } catch (_:Dynamic) { continue; }
						var dot = file.lastIndexOf('.');
						if (dot <= 0) continue;
						var clean = file.substr(0, dot).trim();
						if (!isSafeMenuMusicName(clean) || clean == 'freakyMenu' || clean == 'None') continue;
						if (!found.contains(clean)) found.push(clean);
					}
					found.sort(function(a, b) return a.toLowerCase() < b.toLowerCase() ? -1 : (a.toLowerCase() > b.toLowerCase() ? 1 : 0));
					for (f in found) out.push(f);
				}
			}
			catch (_:Dynamic) {}
		}
		#end
		return out;
	}

	@:access(openfl.media.Sound)
	static function disposeCustomMenuMusic():Void
	{
		var s = _customMenuMusicSound;
		_customMenuMusicSound = null;
		_customMenuMusicPath = '';
		if (s == null) return;
		try
		{
			if (s.__buffer != null)
			{
				disposeAudioBuffer(s.__buffer);
				s.__buffer = null;
			}
		}
		catch (_:Dynamic) {}
		try { s.close(); } catch (_:Dynamic) {}
	}

	public static function playMenuMusic(volume:Float = 1.0, looped:Bool = true):Void
	{
		var chosen:String = (ClientPrefs.data != null && ClientPrefs.data.mainMenuMusic != null)
			? ClientPrefs.data.mainMenuMusic.trim()
			: 'freakyMenu';

		if (chosen == 'None')
		{
			if (FlxG.sound.music != null)
			{
				try { FlxG.sound.music.stop(); } catch (_:Dynamic) {}
				FlxG.sound.music.volume = 0;
			}
			disposeCustomMenuMusic();
			return;
		}

		#if sys
		if (chosen.length > 0 && chosen != 'freakyMenu' && isSafeMenuMusicName(chosen))
		{
			var dir = getCustomMenuMusicDir();
			var pickedPath = '';
			for (ext in ['.ogg', '.mp3'])
			{
				var cand = dir + chosen + ext;
				try
				{
					if (FileSystem.exists(cand) && !FileSystem.isDirectory(cand))
					{
						pickedPath = cand;
						break;
					}
				}
				catch (_:Dynamic) {}
			}
			if (pickedPath.length > 0)
			{
				if (_customMenuMusicPath != pickedPath || _customMenuMusicSound == null)
				{
					if (FlxG.sound.music != null && FlxG.sound.music._sound == _customMenuMusicSound)
					{
						try { FlxG.sound.music.stop(); } catch (_:Dynamic) {}
					}
					disposeCustomMenuMusic();
					try
					{
						var loaded = Sound.fromFile(pickedPath);
						if (loaded != null)
						{
							_customMenuMusicSound = loaded;
							_customMenuMusicPath = pickedPath;
						}
					}
					catch (e:Dynamic)
					{
						trace('[Paths] Failed loading custom menu music "$pickedPath": $e');
						disposeCustomMenuMusic();
					}
				}
				if (_customMenuMusicSound != null)
				{
					FlxG.sound.playMusic(_customMenuMusicSound, volume, looped);
					return;
				}
			}
		}
		#end

		if (_customMenuMusicSound != null)
		{
			if (FlxG.sound.music != null && FlxG.sound.music._sound == _customMenuMusicSound)
			{
				try { FlxG.sound.music.stop(); } catch (_:Dynamic) {}
			}
			disposeCustomMenuMusic();
		}
		FlxG.sound.playMusic(music('freakyMenu'), volume, looped);
	}
}
