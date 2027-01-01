package objects;

import openfl.display.BitmapData;
import openfl.geom.Matrix;
import flixel.graphics.FlxGraphic;

class HealthIcon extends FlxSprite
{
	public var sprTracker:FlxSprite;
	private var isPlayer:Bool = false;
	private var char:String = '';
	private var modDir:String = null;
	private var resolvedOverride:String = null;
	public var resolvedDiskPath:String = null;
	public var onlineIconLocked:Bool = false;

	public function new(char:String = 'face', isPlayer:Bool = false, ?allowGPU:Bool = true)
	{
		super();
		this.isPlayer = isPlayer;
		changeIcon(char, allowGPU);
		scrollFactor.set();
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if (animation != null && animation.exists('idle'))
		{
			var wantAnim:String = 'idle';
			if (animation.exists('losing') && states.PlayState.instance != null && states.PlayState.instance.healthBar != null)
			{
				var pct:Float = states.PlayState.instance.healthBar.percent;
				if (isPlayer ? (pct < 20) : (pct > 80))
					wantAnim = 'losing';
			}
			var curName:String = (animation.curAnim != null) ? animation.curAnim.name : null;
			if (curName == null || (curName != wantAnim && (curName == 'idle' || curName == 'losing')))
				animation.play(wantAnim, true);
		}

		if (sprTracker != null)
			setPosition(sprTracker.x + sprTracker.width + 12, sprTracker.y - 30);
	}

	static function resolveCodenameIconGraphic(cneKey:String):FlxGraphic
	{
		if (cneKey == null || cneKey.length == 0) return null;
		var noExt:String = haxe.io.Path.withoutExtension(cneKey);
		var xmlExists:Bool = backend.CNECompact.CneAssets.exists('$noExt.xml') #if sys || sys.FileSystem.exists('$noExt.xml') #end;
		var jsonExists:Bool = backend.CNECompact.CneAssets.exists('$noExt.json') #if sys || sys.FileSystem.exists('$noExt.json') #end;
		var txtExists:Bool = backend.CNECompact.CneAssets.exists('$noExt.txt') #if sys || sys.FileSystem.exists('$noExt.txt') #end;

		if (xmlExists || jsonExists || txtExists)
		{
			var atlasCacheKey = '__diskicon::cne_atlas::' + cneKey;
			var cachedAtlasGfx:FlxGraphic = Paths.currentTrackedAssets.get(atlasCacheKey);
			if (Paths.isGraphicValid(cachedAtlasGfx))
			{
				if (!Paths.localTrackedAssets.contains(atlasCacheKey))
					Paths.localTrackedAssets.push(atlasCacheKey);
				return cachedAtlasGfx;
			}

			var srcGfx:FlxGraphic = backend.CNECompact.CnePaths.getGraphic(cneKey);
			if (srcGfx != null)
			{
				var framesCol:flixel.graphics.frames.FlxAtlasFrames = null;
				if (xmlExists)
				{
					var xmlTxt:String = backend.CNECompact.CneAssets.getText('$noExt.xml');
					if (xmlTxt != null) framesCol = flixel.graphics.frames.FlxAtlasFrames.fromSparrow(srcGfx, xmlTxt);
				}
				else if (txtExists)
				{
					var packTxt:String = backend.CNECompact.CneAssets.getText('$noExt.txt');
					if (packTxt != null) framesCol = flixel.graphics.frames.FlxAtlasFrames.fromSpriteSheetPacker(srcGfx, packTxt);
				}
				else if (jsonExists)
				{
					var jsonTxt:String = backend.CNECompact.CneAssets.getText('$noExt.json');
					if (jsonTxt != null)
					{
						try { framesCol = flixel.graphics.frames.FlxAtlasFrames.fromTexturePackerJson(srcGfx, jsonTxt); } catch (_:Dynamic) { framesCol = null; }
						if (framesCol == null)
							try { framesCol = flixel.graphics.frames.FlxAtlasFrames.fromAseprite(srcGfx, jsonTxt); } catch (_:Dynamic) { framesCol = null; }
					}
				}

				if (framesCol != null && framesCol.frames != null && framesCol.frames.length > 0)
				{
					var preferPrefix:String = null;
					var dir:String = haxe.io.Path.directory(cneKey);
					var dataXmlPath:String = (dir != null && dir.length > 0) ? (dir + '/data.xml') : 'data.xml';
					var dataXmlTxt:String = backend.CNECompact.CneAssets.getText(dataXmlPath);
					if (dataXmlTxt != null)
					{
						try
						{
							var root = Xml.parse(dataXmlTxt).firstElement();
							if (root != null)
							{
								for (n in root.elementsNamed('anim'))
								{
									if (n.get('name') == 'neutral' && n.exists('anim'))
									{
										preferPrefix = n.get('anim');
										break;
									}
								}
							}
						}
						catch (_:Dynamic) {}
					}

					var chosen:flixel.graphics.frames.FlxFrame = null;
					for (pref in [preferPrefix, 'neutral', 'idle', '0000'])
					{
						if (pref == null || pref.length == 0) continue;
						for (fr in framesCol.frames)
						{
							if (fr != null && fr.name != null && StringTools.startsWith(fr.name, pref))
							{
								chosen = fr;
								break;
							}
						}
						if (chosen != null) break;
					}
					if (chosen == null) chosen = framesCol.frames[0];
					if (chosen != null)
					{
						try
						{
							var painted:BitmapData = chosen.paint();
							if (painted != null)
							{
								var bakedGfx:FlxGraphic = Paths.cacheBitmap(atlasCacheKey, null, painted, false, atlasCacheKey);
								if (Paths.isGraphicValid(bakedGfx))
								{
									if (!Paths.localTrackedAssets.contains(atlasCacheKey))
										Paths.localTrackedAssets.push(atlasCacheKey);
									return bakedGfx;
								}
							}
						}
						catch (_:Dynamic) {}
					}
				}
			}
		}

		return backend.CNECompact.CnePaths.getGraphic(cneKey);
	}

	static function resolveVSliceAtlasIconGraphic(spec:String):FlxGraphic
	{
		#if sys
		if (spec == null || spec.length == 0) return null;
		var sepIdx:Int = spec.lastIndexOf('::');
		if (sepIdx <= 0) return null;
		var atlasNoExt:String = spec.substr(0, sepIdx);
		var prefix:String = spec.substr(sepIdx + 2);
		if (atlasNoExt.length == 0 || prefix.length == 0) return null;

		var cacheKey:String = '__diskicon::vslice_atlas::' + spec;
		var cached:FlxGraphic = Paths.currentTrackedAssets.get(cacheKey);
		if (Paths.isGraphicValid(cached))
		{
			if (!Paths.localTrackedAssets.contains(cacheKey))
				Paths.localTrackedAssets.push(cacheKey);
			return cached;
		}
		var pngPath:String = atlasNoExt + '.png';
		var xmlPath:String = atlasNoExt + '.xml';
		if (!sys.FileSystem.exists(pngPath) || !sys.FileSystem.exists(xmlPath))
			return null;
		try
		{
			var bmp:BitmapData = BitmapData.fromFile(pngPath);
			if (bmp == null) return null;
			var srcGfx:FlxGraphic = FlxGraphic.fromBitmapData(bmp, false, '__vs_icon_src::' + pngPath, false);
			var xmlTxt:String = sys.io.File.getContent(xmlPath);
			if (srcGfx == null || xmlTxt == null)
			{
				if (srcGfx != null) try { srcGfx.destroy(); } catch (_:Dynamic) {}
				else try { bmp.dispose(); } catch (_:Dynamic) {}
				return null;
			}
			var framesCol:flixel.graphics.frames.FlxAtlasFrames = flixel.graphics.frames.FlxAtlasFrames.fromSparrow(srcGfx, xmlTxt);
			var painted:BitmapData = null;
			if (framesCol != null && framesCol.frames != null && framesCol.frames.length > 0)
			{
				var chosen:flixel.graphics.frames.FlxFrame = null;
				for (fr in framesCol.frames)
				{
					if (fr != null && fr.name != null && StringTools.startsWith(fr.name, prefix))
					{
						chosen = fr;
						break;
					}
				}
				if (chosen == null) chosen = framesCol.frames[0];
				if (chosen != null)
					painted = chosen.paint();
			}
			try { srcGfx.destroy(); } catch (_:Dynamic) {}
			if (painted != null)
			{
				var bakedGfx:FlxGraphic = Paths.cacheBitmap(cacheKey, null, painted, false, cacheKey);
				if (Paths.isGraphicValid(bakedGfx))
				{
					if (!Paths.localTrackedAssets.contains(cacheKey))
						Paths.localTrackedAssets.push(cacheKey);
					return bakedGfx;
				}
				try { painted.dispose(); } catch (_:Dynamic) {}
			}
		}
		catch (_:Dynamic) {}
		#end
		return null;
	}

	static function resolveVSliceSparrowIconStrip(pngPath:String, xmlPath:String):FlxGraphic
	{
		#if sys
		if (pngPath == null || xmlPath == null || pngPath.length == 0 || xmlPath.length == 0) return null;
		if (!sys.FileSystem.exists(pngPath) || !sys.FileSystem.exists(xmlPath)) return null;
		var cacheKey:String = '__diskicon::vslice_sparrow_strip::' + pngPath;
		var cached:FlxGraphic = Paths.currentTrackedAssets.get(cacheKey);
		if (Paths.isGraphicValid(cached))
		{
			if (!Paths.localTrackedAssets.contains(cacheKey))
				Paths.localTrackedAssets.push(cacheKey);
			return cached;
		}
		try
		{
			var bmp:BitmapData = BitmapData.fromFile(pngPath);
			if (bmp == null) return null;
			var srcGfx:FlxGraphic = FlxGraphic.fromBitmapData(bmp, false, '__vs_sparrow_icon_src::' + pngPath, false);
			var xmlTxt:String = sys.io.File.getContent(xmlPath);
			if (srcGfx == null || xmlTxt == null)
			{
				if (srcGfx != null) try { srcGfx.destroy(); } catch (_:Dynamic) {}
				else try { bmp.dispose(); } catch (_:Dynamic) {}
				return null;
			}
			var framesCol:flixel.graphics.frames.FlxAtlasFrames = flixel.graphics.frames.FlxAtlasFrames.fromSparrow(srcGfx, xmlTxt);
			var idleFr:flixel.graphics.frames.FlxFrame = null;
			var loseFr:flixel.graphics.frames.FlxFrame = null;
			if (framesCol != null && framesCol.frames != null && framesCol.frames.length > 0)
			{
				for (pref in ['idle', 'normal', 'neutral', '0000'])
				{
					for (fr in framesCol.frames)
					{
						if (fr != null && fr.name != null && StringTools.startsWith(fr.name.toLowerCase(), pref))
						{
							idleFr = fr;
							break;
						}
					}
					if (idleFr != null) break;
				}
				if (idleFr == null) idleFr = framesCol.frames[0];
				for (pref in ['losing', 'lose', 'defeat'])
				{
					for (fr in framesCol.frames)
					{
						if (fr != null && fr.name != null && StringTools.startsWith(fr.name.toLowerCase(), pref))
						{
							loseFr = fr;
							break;
						}
					}
					if (loseFr != null) break;
				}
			}
			var idleBmp:BitmapData = (idleFr != null) ? idleFr.paint() : null;
			var loseBmp:BitmapData = (loseFr != null) ? loseFr.paint() : null;
			try { srcGfx.destroy(); } catch (_:Dynamic) {}
			if (idleBmp != null)
			{
				var slotSize:Int = 150;
				var stripW:Int = (loseBmp != null) ? (slotSize * 2) : slotSize;
				var strip:BitmapData = new BitmapData(stripW, slotSize, true, 0x00000000);
				inline function drawFit(src:BitmapData, slotX:Float)
				{
					if (src == null || src.width <= 0 || src.height <= 0) return;
					var sc:Float = Math.min(slotSize / src.width, slotSize / src.height);
					var m:Matrix = new Matrix();
					m.scale(sc, sc);
					m.translate(slotX + (slotSize - src.width * sc) * 0.5, (slotSize - src.height * sc) * 0.5);
					strip.draw(src, m, null, null, null, true);
				}
				drawFit(idleBmp, 0.0);
				if (loseBmp != null) drawFit(loseBmp, slotSize);
				try { idleBmp.dispose(); } catch (_:Dynamic) {}
				if (loseBmp != null) try { loseBmp.dispose(); } catch (_:Dynamic) {}
				var bakedGfx:FlxGraphic = Paths.cacheBitmap(cacheKey, null, strip, false, cacheKey);
				if (Paths.isGraphicValid(bakedGfx))
				{
					if (!Paths.localTrackedAssets.contains(cacheKey))
						Paths.localTrackedAssets.push(cacheKey);
					return bakedGfx;
				}
				try { strip.dispose(); } catch (_:Dynamic) {}
			}
			else if (loseBmp != null)
			{
				try { loseBmp.dispose(); } catch (_:Dynamic) {}
			}
		}
		catch (_:Dynamic) {}
		#end
		return null;
	}

	private var iconOffsets:Array<Float> = [0, 0];
	private var _inChangeIcon:Bool = false;

	override function set_frames(Frames:flixel.graphics.frames.FlxFramesCollection):flixel.graphics.frames.FlxFramesCollection
	{
		var res = super.set_frames(Frames);
		if (!_inChangeIcon && Frames != null)
		{
			// V-Slice character scripts replace frames directly (e.g. Sparrow atlas) — clear stale Psych iconOffsets
			iconOffsets[0] = 0;
			iconOffsets[1] = 0;
			if (offset != null) offset.set(0, 0);
		}
		return res;
	}

	public function getCurrentAnimation():String
	{
		return (animation != null && animation.curAnim != null) ? animation.curAnim.name : null;
	}

	public function changeIcon(char:String, ?allowGPU:Bool = true, ?preResolvedName:String = null) {
		if (onlineIconLocked) return;
		var curMod:String = (Mods.currentModDirectory != null) ? Mods.currentModDirectory : '';
		var needsGraphicReload:Bool = (this.graphic == null || this.graphic.isDestroyed || !Paths.isGraphicValid(this.graphic)
			|| (this.graphic.key != null && this.graphic.key.indexOf('flixel/images/logo/default') >= 0));
		if(needsGraphicReload || this.char != char || this.modDir != curMod || (preResolvedName != null && this.resolvedOverride != preResolvedName)) {
			_inChangeIcon = true;
			var name:String = preResolvedName;
			var graphic:FlxGraphic = null;
			var foundDiskPath:String = null;
			if (name != null && StringTools.startsWith(name, 'vslice_atlas::'))
			{
				graphic = resolveVSliceAtlasIconGraphic(name.substr(14));
			}
			else if (name != null && StringTools.startsWith(name, 'cne::'))
			{
				var cneKey = name.substr(5);
				graphic = resolveCodenameIconGraphic(cneKey);
				#if sys
				var cneDisk:String = backend.CNECompact.CneAssets.getPath(cneKey);
				if (cneDisk != null && sys.FileSystem.exists(cneDisk) && !sys.FileSystem.isDirectory(cneDisk))
					foundDiskPath = cneDisk;
				#end
			}
			else if (name != null && StringTools.startsWith(name, 'disk::'))
			{
				#if sys
				var diskPath = name.substr(6);
				if (diskPath.length > 0 && sys.FileSystem.exists(diskPath) && !sys.FileSystem.isDirectory(diskPath))
				{
					foundDiskPath = diskPath;
					var dKey = '__diskicon::' + diskPath;
					graphic = Paths.currentTrackedAssets.get(dKey);
					if (!Paths.isGraphicValid(graphic))
					{
						try
						{
							var bmp = BitmapData.fromFile(diskPath);
							if (bmp != null)
								graphic = Paths.cacheBitmap(dKey, null, bmp, false, dKey);
						}
						catch (_:Dynamic) {}
					}
					if (Paths.isGraphicValid(graphic) && !Paths.localTrackedAssets.contains(dKey))
						Paths.localTrackedAssets.push(dKey);
				}
				#end
			}
			else
			{
				var foundPsychIcon = true;
				if (name == null)
				{
					name = 'icons/' + char;
					if(!Paths.fileExists('images/' + name + '.png', IMAGE)) name = 'icons/icon-' + char; //Older versions of psych engine's support
					if(!Paths.fileExists('images/' + name + '.png', IMAGE)) foundPsychIcon = false;
				}
				else if (name == 'icons/icon-face' && char != 'face' && char != 'icon-face')
				{
					foundPsychIcon = false;
				}

				if (foundPsychIcon)
				{
					graphic = Paths.image(name, false);
					#if sys
					if (Paths.isGraphicValid(graphic) && graphic.key != null && graphic.key.indexOf('::') < 0
						&& !StringTools.startsWith(graphic.key, 'images/')
						&& sys.FileSystem.exists(graphic.key) && !sys.FileSystem.isDirectory(graphic.key))
						foundDiskPath = graphic.key;
					#end
				}

				if (!Paths.isGraphicValid(graphic) && curMod != null && curMod.length > 0)
				{
					var vsSpec:String = backend.VSliceModCompat.resolveVSliceScriptIconSpec(Paths.mods(curMod + '/'), char);
					if (vsSpec != null && StringTools.startsWith(vsSpec, 'vslice_atlas::'))
						graphic = resolveVSliceAtlasIconGraphic(vsSpec.substr(14));
					#if sys
					if (!Paths.isGraphicValid(graphic) && backend.VSliceModCompat.isActive())
					{
						var vsIcon08:String = backend.VSliceModCompat.findInActiveMods('gameplay/characters/' + char + '/icon-' + char + '.png');
						if (vsIcon08 != null && sys.FileSystem.exists(vsIcon08))
						{
							var vsXml08:String = haxe.io.Path.withoutExtension(vsIcon08) + '.xml';
							if (sys.FileSystem.exists(vsXml08))
								graphic = resolveVSliceSparrowIconStrip(vsIcon08, vsXml08);
							if (!Paths.isGraphicValid(graphic))
							{
								var dKey08:String = 'vs08_icon::' + vsIcon08;
								graphic = FlxG.bitmap.get(dKey08);
								if (!Paths.isGraphicValid(graphic))
								{
									try
									{
										var bmp08 = openfl.display.BitmapData.fromFile(vsIcon08);
										if (bmp08 != null)
											graphic = Paths.cacheBitmap(dKey08, null, bmp08, false, dKey08);
									}
									catch (_:Dynamic) {}
								}
								if (Paths.isGraphicValid(graphic) && !Paths.localTrackedAssets.contains(dKey08))
									Paths.localTrackedAssets.push(dKey08);
							}
						}
					}
					#end
				}
				if (!Paths.isGraphicValid(graphic) && backend.CNECompact.isActive() && backend.CNECompact.isCodenameModFolder(curMod))
				{
					var cneIconPath:String = backend.CNECompact.resolveIconDiskPath(curMod, char);
					if (cneIconPath != null)
					{
						graphic = resolveCodenameIconGraphic(cneIconPath);
						#if sys
						if (sys.FileSystem.exists(cneIconPath) && !sys.FileSystem.isDirectory(cneIconPath))
							foundDiskPath = cneIconPath;
						#end
					}
				}
			}
			if (foundDiskPath == null && preResolvedName != null && StringTools.startsWith(preResolvedName, 'cne::'))
				foundDiskPath = preResolvedName.substr(5);
			if (foundDiskPath != null)
			{
				var bakedIcon:FlxGraphic = backend.CNECompact.bakeCodenameIconGraphic(foundDiskPath, graphic);
				if (Paths.isGraphicValid(bakedIcon))
					graphic = bakedIcon;
			}
			if (!Paths.isGraphicValid(graphic))
			{
				foundDiskPath = null;
				graphic = Paths.image('icons/icon-face', false);
			}

			if (!Paths.isGraphicValid(graphic))
			{
				makeGraphic(300, 150, FlxColor.TRANSPARENT);
				loadGraphic(this.graphic, true, 150, 150);
				iconOffsets[0] = 0;
				iconOffsets[1] = 0;
				updateHitbox();
				animation.add(char, [0, 1], 0, false, isPlayer);
				animation.play(char);
				this.char = char;
				this.modDir = curMod;
				this.resolvedOverride = preResolvedName;
				this.resolvedDiskPath = null;
				antialiasing = false;
				_inChangeIcon = false;
				return;
			}

			var ratio = graphic.width / Math.max(1.0, graphic.height);
			var iSize:Float = (ratio >= 2.5) ? Math.round(ratio) : ((ratio >= 1.35) ? 2.0 : 1.0);
			var frameW = Std.int(Math.max(1, Math.floor(graphic.width / iSize)));
			var frameH = Std.int(Math.max(1, Math.floor(graphic.height)));

			var forcePixelNoAA = char.endsWith('-pixel') || char.endsWith('-angry') || ((frameW <= 75 && frameH <= 75) && frameW > 0 && frameH > 0);
			if (frameW > 175 || frameH > 175 || graphic.width > 2048 || graphic.height > 2048 || (frameW > 0 && frameH > 0 && frameW < 100 && frameH < 100))
			{
				var fitKey = '__iconfit::' + graphic.key;
				var fitGfx:FlxGraphic = Paths.currentTrackedAssets.get(fitKey);
				if (!Paths.isGraphicValid(fitGfx) && graphic.bitmap != null)
				{
					var srcBmp:BitmapData = graphic.bitmap;
					var tempSrc:BitmapData = null;
					#if sys
					if (srcBmp.image == null && foundDiskPath != null && sys.FileSystem.exists(foundDiskPath) && !sys.FileSystem.isDirectory(foundDiskPath))
					{
						try
						{
							var rawBytes = sys.io.File.getBytes(foundDiskPath);
							if (rawBytes != null)
							{
								tempSrc = BitmapData.fromBytes(rawBytes);
								if (tempSrc != null) srcBmp = tempSrc;
							}
						}
						catch (_:Dynamic) {}
					}
					#end
					if (srcBmp != null && srcBmp.image != null)
					{
						var isTinyPixel = (frameW < 100 && frameH < 100);
						var scale = 150.0 / Math.max(frameW, frameH);
						var newFrameW = Std.int(Math.max(1, Math.round(frameW * scale)));
						var newFrameH = Std.int(Math.max(1, Math.round(frameH * scale)));
						var count = Std.int(iSize);
						var resized = new BitmapData(newFrameW * count, newFrameH, true, 0);
						var mat = new Matrix();
						mat.scale((newFrameW * count) / srcBmp.width, newFrameH / srcBmp.height);
						resized.draw(srcBmp, mat, null, null, null, !isTinyPixel);
						fitGfx = Paths.cacheBitmap(fitKey, null, resized, false, fitKey);
					}
					if (tempSrc != null)
					{
						try { tempSrc.disposeImage(); tempSrc.dispose(); } catch (_:Dynamic) {}
					}
				}
				if (Paths.isGraphicValid(fitGfx))
				{
					if (!Paths.localTrackedAssets.contains(fitKey))
						Paths.localTrackedAssets.push(fitKey);
					graphic = fitGfx;
					iSize = Math.max(1, Math.round(graphic.width / graphic.height));
					frameW = Std.int(Math.max(1, Math.floor(graphic.width / iSize)));
					frameH = Std.int(Math.max(1, Math.floor(graphic.height)));
				}
			}

			loadGraphic(graphic, true, frameW, frameH);
			iconOffsets[0] = (width - 150) / iSize;
			iconOffsets[1] = (height - 150) / iSize;
			updateHitbox();

			if (frames != null && frames.frames != null && frames.frames.length > 0)
			{
				animation.add(char, [for(i in 0...frames.frames.length) i], 0, false, isPlayer);
				animation.play(char);
			}
			this.char = char;
			this.modDir = curMod;
			this.resolvedOverride = preResolvedName;
			this.resolvedDiskPath = foundDiskPath;

			if(forcePixelNoAA)
				antialiasing = false;
			else
				antialiasing = ClientPrefs.data.antialiasing;
			_inChangeIcon = false;
		}
	}

	public static var POSITION_OFFSET:Float = 26;
	public var autoAdjustOffset:Bool = true;
	public var autoUpdate:Bool = true;
	public var bopEvery:Int = 4;
	public var shouldBop:Bool = true;
	public var playerId(get, never):Int;
	inline function get_playerId():Int return isPlayer ? 0 : 1;
	public var characterId(get, never):String;
	inline function get_characterId():String return char;
	public var vsliceIconOffset:Array<Float> = [0.0, 0.0];

	override function updateHitbox()
	{
		if (animation != null && animation.exists('idle'))
		{
			var savedOx:Float = (offset != null) ? offset.x : 0.0;
			var savedOy:Float = (offset != null) ? offset.y : 0.0;
			super.updateHitbox();
			if (offset != null) offset.set(savedOx, savedOy);
			return;
		}
		super.updateHitbox();
		if(autoAdjustOffset)
		{
			offset.x = iconOffsets[0] - vsliceIconOffset[0];
			offset.y = iconOffsets[1] - vsliceIconOffset[1];
		}
	}

	public function configure(data:Dynamic)
	{
		if (data == null) return;
		if (states.PlayState.instance != null
			&& ((this == states.PlayState.instance.iconP1 && states.PlayState.instance.isOnlineBfSkinLocked())
				|| (this == states.PlayState.instance.iconP2 && states.PlayState.instance.isOnlineDadSkinLocked())))
			return;
		var newId:String = null;
		if (Reflect.hasField(data, 'id') && Reflect.field(data, 'id') != null)
			newId = Std.string(Reflect.field(data, 'id'));
		if (newId != null && newId.length > 0)
			changeIcon(newId);
		if (Reflect.hasField(data, 'shouldBop') && Reflect.field(data, 'shouldBop') != null)
		{
			shouldBop = (Reflect.field(data, 'shouldBop') == true);
			if (!shouldBop) bopEvery = 0;
			else if (bopEvery <= 0) bopEvery = 4;
		}
		if (Reflect.hasField(data, 'scale') && Reflect.field(data, 'scale') != null)
		{
			var sc:Float = Std.parseFloat(Std.string(Reflect.field(data, 'scale')));
			if (!Math.isNaN(sc) && sc > 0)
			{
				scale.set(sc, sc);
				updateHitbox();
			}
		}
		if (Reflect.hasField(data, 'flipX') && Reflect.field(data, 'flipX') != null)
			flipX = (Reflect.field(data, 'flipX') == true);
		if (Reflect.hasField(data, 'isPixel') && Reflect.field(data, 'isPixel') != null)
			antialiasing = (Reflect.field(data, 'isPixel') == true) ? false : ClientPrefs.data.antialiasing;
		if (Reflect.hasField(data, 'offsets') && Std.isOfType(Reflect.field(data, 'offsets'), Array))
		{
			var offs:Array<Dynamic> = cast Reflect.field(data, 'offsets');
			if (offs.length >= 2)
			{
				var ox:Float = Std.parseFloat(Std.string(offs[0]));
				var oy:Float = Std.parseFloat(Std.string(offs[1]));
				vsliceIconOffset = [Math.isNaN(ox) ? 0.0 : ox, Math.isNaN(oy) ? 0.0 : oy];
				updateHitbox();
			}
		}
		else if (Reflect.hasField(data, 'offsetX') || Reflect.hasField(data, 'offsetY'))
		{
			var ox:Float = Reflect.hasField(data, 'offsetX') ? Std.parseFloat(Std.string(Reflect.field(data, 'offsetX'))) : vsliceIconOffset[0];
			var oy:Float = Reflect.hasField(data, 'offsetY') ? Std.parseFloat(Std.string(Reflect.field(data, 'offsetY'))) : vsliceIconOffset[1];
			vsliceIconOffset = [Math.isNaN(ox) ? 0.0 : ox, Math.isNaN(oy) ? 0.0 : oy];
			updateHitbox();
		}
	}

	public function updateHealthIcon(hp:Float)
	{
		if (animation == null || animation.curAnim == null) return;
		var maxFrame:Int = (animation.curAnim.numFrames > 0) ? (animation.curAnim.numFrames - 1) : 0;
		if (hp < 0.4 && maxFrame >= 1)
			animation.curAnim.curFrame = 1;
		else if (hp > 1.6 && maxFrame >= 2)
			animation.curAnim.curFrame = 2;
		else
			animation.curAnim.curFrame = 0;
	}

	public function getCharacter():String {
		return char;
	}
}
