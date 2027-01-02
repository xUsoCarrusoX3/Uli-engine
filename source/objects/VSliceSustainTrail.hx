package objects;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxFrame;
import flixel.graphics.tile.FlxDrawTrianglesItem.DrawData;
import flixel.math.FlxMath;
import flixel.util.FlxColor;
import openfl.display.BitmapData;
import openfl.geom.Matrix;
import openfl.geom.Point;
import openfl.geom.Rectangle;
import states.PlayState;

using StringTools;
using flixel.util.FlxColorTransformUtil;

class VSliceSustainTrail extends FlxSprite
{
	static final TRIANGLE_VERTEX_INDICES:Array<Int> = [
		0, 1, 2,
		1, 2, 3,
		4, 5, 6,
		5, 6, 7
	];

	static final COL_PREFIXES:Array<String> = ['purple', 'blue', 'green', 'red'];

	static var _bakedStripMeta:Map<String, {bottomClip:Float, endOffset:Float, laneColors:Array<Null<Int>>}> = new Map();
	static var _failedBakeKeys:Map<String, Bool> = new Map();

	public static function clearCache()
	{
		_bakedStripMeta.clear();
		_failedBakeKeys.clear();
	}

	public var strumTime:Float = 0;
	public var noteDirection:Int = 0;
	public var colorDirection:Int = 0;
	public var sustainLength(default, set):Float = 0;
	public var fullSustainLength:Float = 0;
	public var parentNote:Note = null;
	public var targetStrum:StrumNote = null;
	public var cover:VSliceHoldCover = null;
	public var mustPress:Bool = false;
	public var holdCoverTint:Null<Int> = null;

	public var hitNote:Bool = false;
	public var missedNote:Bool = false;
	public var droppedMidHold:Bool = false;
	public var isPixel:Bool = false;
	public var vsliceHoldRefScale:Float = 0.0;
	public var yOffset:Float = 0.0;
	var _inSetup:Bool = false;

	public var vertices:DrawData<Float> = new DrawData<Float>();
	public var indices:DrawData<Int> = new DrawData<Int>();
	public var uvtData:DrawData<Float> = new DrawData<Float>();

	var zoom:Float = 0.7;
	var _baseZoom:Float = 0.7;
	var endOffset:Float = 0.5;
	var bottomClip:Float = 0.9;
	var graphicWidth:Float = 0;
	var graphicHeight:Float = 0;
	var _scrollSpeed:Float = 1.0;
	var _offsetX:Float = 0;
	var _offsetY:Float = 0;
	var _usingCurvedRibbon:Bool = false;

	public function new()
	{
		super(0, 0);
		setIndices(TRIANGLE_VERTEX_INDICES);
		scrollFactor.set(0, 0);
		active = true;
	}

	static function isDefaultVanillaArrowRgb(headNote:Note):Bool
	{
		if (headNote == null || headNote.rgbShader == null || !headNote.rgbShader.enabled)
			return true;
		if (headNote.noteType != null && headNote.noteType.length > 0 && headNote.noteType == 'Hurt Note')
			return false;
		var colIdx:Int = backend.ManiaUtil.getColorIndex(headNote.mania, headNote.noteData);
		var defArr:Array<FlxColor> = PlayState.isPixelStage
			? (colIdx < backend.ClientPrefs.defaultData.arrowRGBPixel.length ? backend.ClientPrefs.defaultData.arrowRGBPixel[colIdx] : null)
			: (colIdx < backend.ClientPrefs.defaultData.arrowRGB.length ? backend.ClientPrefs.defaultData.arrowRGB[colIdx] : null);
		if (defArr == null || defArr.length < 3) return false;
		return headNote.rgbShader.r == defArr[0] && headNote.rgbShader.g == defArr[1] && headNote.rgbShader.b == defArr[2];
	}

	static function shouldUseCustomSustainStrip(headNote:Note):Bool
	{
		if (headNote == null) return false;
		if (headNote.texture != null && headNote.texture.trim().length > 0) return true;
		if (Note.hasModNoteSkinOverride()) return true;
		if (backend.ClientPrefs.data.noteSkin != backend.ClientPrefs.defaultData.noteSkin) return true;
		if (headNote.noteType == 'Hurt Note') return true;
		if (headNote.rgbShader != null && headNote.rgbShader.enabled && !isDefaultVanillaArrowRgb(headNote)) return true;
		return false;
	}

	static function isCloseToVanillaHoldColor(colDir:Int, c:Int):Bool
	{
		var r = ((c >> 16) & 0xFF) / 255.0;
		var g = ((c >> 8) & 0xFF) / 255.0;
		var b = (c & 0xFF) / 255.0;
		var maxC = Math.max(r, Math.max(g, b));
		var minC = Math.min(r, Math.min(g, b));
		var delta:Float = maxC - minC;
		var sat:Float = (maxC > 0.001) ? (delta / maxC) : 0.0;
		if (maxC < 0.30 || sat < 0.32) return false;

		var hue = 0.0;
		if (delta > 0.0001)
		{
			if (maxC == r) hue = 60.0 * (((g - b) / delta) % 6.0);
			else if (maxC == g) hue = 60.0 * (((b - r) / delta) + 2.0);
			else hue = 60.0 * (((r - g) / delta) + 4.0);
			if (hue < 0) hue += 360.0;
		}

		return switch (colDir % 4)
		{
			case 0: (hue >= 265.0 && hue <= 340.0); // purple / magenta
			case 1: (hue >= 165.0 && hue <= 240.0); // cyan / blue
			case 2: (hue >= 80.0 && hue <= 160.0);  // Lime / green
			case 3: (hue >= 342.0 || hue <= 22.0);  // red
			default: false;
		};
	}

	static function findFrameByPrefixes(note:Note, prefixes:Array<String>):FlxFrame
	{
		if (note == null || note.frames == null || note.frames.frames == null) return null;
		for (pref in prefixes)
		{
			for (fr in note.frames.frames)
			{
				if (fr != null && fr.name != null && fr.name.startsWith(pref))
					return fr;
			}
		}
		return null;
	}

	static function sampleDominantColor(bmp:BitmapData, rx:Int, ry:Int, rw:Int, rh:Int):Null<Int>
	{
		if (bmp == null || bmp.image == null || bmp.image.data == null || rw <= 0 || rh <= 0)
			return null;
		var sumR:Float = 0;
		var sumG:Float = 0;
		var sumB:Float = 0;
		var weightSum:Float = 0;
		var x0 = Std.int(Math.max(0, rx));
		var y0 = Std.int(Math.max(0, ry));
		var x1 = Std.int(Math.min(bmp.width, rx + rw));
		var y1 = Std.int(Math.min(bmp.height, ry + rh));
		var stepX = Std.int(Math.max(1, Math.floor((x1 - x0) / 14)));
		var stepY = Std.int(Math.max(1, Math.floor((y1 - y0) / 14)));

		var py:Int = y0;
		while (py < y1)
		{
			var px:Int = x0;
			while (px < x1)
			{
				var c:Int = bmp.getPixel32(px, py);
				var a:Int = (c >>> 24) & 0xFF;
				if (a >= 120)
				{
					var r:Int = (c >> 16) & 0xFF;
					var g:Int = (c >> 8) & 0xFF;
					var b:Int = c & 0xFF;
					var maxC = Std.int(Math.max(r, Math.max(g, b)));
					var minC = Std.int(Math.min(r, Math.min(g, b)));
					// prefer interior pixels over black outlines
					var w:Float = (maxC < 30) ? 0.05 : (1.0 + ((maxC - minC) / 255.0) * 3.0);
					sumR += r * w;
					sumG += g * w;
					sumB += b * w;
					weightSum += w;
				}
				px += stepX;
			}
			py += stepY;
		}
		if (weightSum <= 0.001) return null;
		var fr = Std.int(Math.min(255, Math.max(0, Math.round(sumR / weightSum))));
		var fg = Std.int(Math.min(255, Math.max(0, Math.round(sumG / weightSum))));
		var fb = Std.int(Math.min(255, Math.max(0, Math.round(sumB / weightSum))));
		return FlxColor.fromRGB(fr, fg, fb, 255);
	}

	public static function resolveReadableBitmap(gfx:FlxGraphic):{bmp:BitmapData, owned:Bool}
	{
		if (gfx == null) return {bmp: null, owned: false};
		if (gfx.bitmap != null && gfx.bitmap.image != null && gfx.bitmap.image.data != null)
			return {bmp: gfx.bitmap, owned: false};
		var k:String = gfx.key;
		if (k != null && k.length > 0)
		{
			try
			{
				#if sys
				if (sys.FileSystem.exists(k) && !sys.FileSystem.isDirectory(k))
				{
					var directBmp = BitmapData.fromFile(k);
					if (directBmp != null && directBmp.image != null && directBmp.image.data != null)
						return {bmp: directBmp, owned: true};
				}
				#end
				var isBase:Bool = k.startsWith('__base__::');
				var isCne:Bool = k.startsWith('cne::');
				var sep:Int = k.lastIndexOf('::');
				var relKey:String = (sep >= 0) ? k.substr(sep + 2) : k;
				var resolvedPath:String = isCne ? backend.CNECompact.CneAssets.getPath(relKey, IMAGE) : Paths.getPath(relKey, IMAGE, null, !isBase);
				#if sys
				if (resolvedPath != null && sys.FileSystem.exists(resolvedPath) && !sys.FileSystem.isDirectory(resolvedPath))
				{
					var fb = BitmapData.fromFile(resolvedPath);
					if (fb != null && fb.image != null && fb.image.data != null)
						return {bmp: fb, owned: true};
				}
				#end
				if (resolvedPath != null && openfl.utils.Assets.exists(resolvedPath, IMAGE))
				{
					var ab = openfl.utils.Assets.getBitmapData(resolvedPath, false);
					if (ab != null && ab.image != null && ab.image.data != null)
						return {bmp: ab, owned: false};
				}
				if (openfl.utils.Assets.exists(k, IMAGE))
				{
					var kb = openfl.utils.Assets.getBitmapData(k, false);
					if (kb != null && kb.image != null && kb.image.data != null)
						return {bmp: kb, owned: false};
				}
			}
			catch (_:Dynamic) {}
		}
		return {bmp: null, owned: false};
	}

	static function extractUprightFrameBitmap(srcBmp:BitmapData, fr:FlxFrame):BitmapData
	{
		if (srcBmp == null || fr == null || fr.frame == null) return null;
		var rx = Std.int(Math.round(fr.frame.x));
		var ry = Std.int(Math.round(fr.frame.y));
		var rw = Std.int(Math.round(fr.frame.width));
		var rh = Std.int(Math.round(fr.frame.height));
		if (rw <= 0 || rh <= 0) return null;

		var raw = new BitmapData(rw, rh, true, 0x00000000);
		raw.copyPixels(srcBmp, new Rectangle(rx, ry, rw, rh), new Point(0, 0));
		if (fr.angle == 0) return raw;

		var outW:Int = rh;
		var outH:Int = rw;
		var rot = new BitmapData(outW, outH, true, 0x00000000);
		var mat = new Matrix();
		if (fr.angle == 90 || fr.angle == -270)
		{
			mat.rotate(-Math.PI * 0.5);
			mat.translate(0, outH);
		}
		else
		{
			mat.rotate(Math.PI * 0.5);
			mat.translate(outW, 0);
		}
		rot.draw(raw, mat, null, null, null, true);
		raw.dispose();
		return rot;
	}

	static function getOrBakeCustomStrip(headNote:Note):Null<{graphic:FlxGraphic, bottomClip:Float, endOffset:Float, laneColors:Array<Null<Int>>}>
	{
		if (headNote == null || headNote.graphic == null) return null;

		var cacheKey:String = '__vslice_sustain2::' + headNote.graphic.key;
		if (_failedBakeKeys.exists(cacheKey)) return null;
		var existing:FlxGraphic = Paths.currentTrackedAssets.get(cacheKey);
		if (Paths.isGraphicValid(existing) && _bakedStripMeta.exists(cacheKey))
		{
			if (!Paths.localTrackedAssets.contains(cacheKey))
				Paths.localTrackedAssets.push(cacheKey);
			var m = _bakedStripMeta.get(cacheKey);
			return {graphic: existing, bottomClip: m.bottomClip, endOffset: m.endOffset, laneColors: m.laneColors};
		}

		var srcRes = resolveReadableBitmap(headNote.graphic);
		var srcBmp:BitmapData = srcRes.bmp;
		if (srcBmp == null) return null;

		var bodyBmps:Array<BitmapData> = [];
		var endBmps:Array<BitmapData> = [];
		var innerW = 0;
		var stripH = 0;
		var maxEndH = 0;
		var outBmp:BitmapData = null;

		try
		{
			for (d in 0...4)
			{
				var col:String = COL_PREFIXES[d];
				var bf:FlxFrame = findFrameByPrefixes(headNote, [col + ' hold piece']);
				var ef:FlxFrame = (d == 0)
					? findFrameByPrefixes(headNote, ['pruple end hold', 'purple hold end'])
					: findFrameByPrefixes(headNote, [col + ' hold end']);
				var bBmp:BitmapData = extractUprightFrameBitmap(srcBmp, bf);
				var eBmp:BitmapData = extractUprightFrameBitmap(srcBmp, ef);
				if (bBmp == null || eBmp == null)
				{
					if (bBmp != null) bBmp.dispose();
					if (eBmp != null) eBmp.dispose();
					for (b in bodyBmps) b.dispose();
					for (e in endBmps) e.dispose();
					if (srcRes.owned) try { srcBmp.dispose(); } catch (_:Dynamic) {}
					_failedBakeKeys.set(cacheKey, true);
					return null;
				}
				if (bBmp.width > innerW) innerW = bBmp.width;
				if (eBmp.width > innerW) innerW = eBmp.width;
				if (bBmp.height > stripH) stripH = bBmp.height;
				if (eBmp.height > stripH) stripH = eBmp.height;
				if (eBmp.height > maxEndH) maxEndH = eBmp.height;
				bodyBmps.push(bBmp);
				endBmps.push(eBmp);
			}
			if (srcRes.owned) try { srcBmp.dispose(); } catch (_:Dynamic) {}

			if (innerW <= 0 || stripH <= 0)
			{
				for (b in bodyBmps) b.dispose();
				for (e in endBmps) e.dispose();
				return null;
			}

			var colW:Int = innerW + 2;
			outBmp = new BitmapData(colW * 8, stripH, true, 0x00000000);
			var laneColors:Array<Null<Int>> = [];

			for (d in 0...4)
			{
				var bBmp = bodyBmps[d];
				var eBmp = endBmps[d];
				laneColors.push(sampleDominantColor(bBmp, 0, 0, bBmp.width, bBmp.height));

				// body column (d * 2): stretch to full stripH with 1px horizontal gutter
				var bodyMat = new Matrix();
				bodyMat.scale(1.0, stripH / bBmp.height);
				bodyMat.translate((d * 2) * colW + 1 + Math.floor((innerW - bBmp.width) * 0.5), 0);
				outBmp.draw(bBmp, bodyMat, null, null, null, true);
				bBmp.dispose();

				// end cap column (d * 2 + 1): place hold end at top (y = 0) centered in column
				outBmp.copyPixels(
					eBmp,
					new Rectangle(0, 0, eBmp.width, eBmp.height),
					new Point((d * 2 + 1) * colW + 1 + Math.floor((innerW - eBmp.width) * 0.5), 0)
				);
				eBmp.dispose();
			}

			var gfx:FlxGraphic = Paths.cacheBitmap(cacheKey, null, outBmp, false, cacheKey);
			if (!Paths.isGraphicValid(gfx))
			{
				try { outBmp.dispose(); } catch (_:Dynamic) {}
				_failedBakeKeys.set(cacheKey, true);
				return null;
			}
			outBmp = null;
			var effBottomClip:Float = Math.min(0.98, (maxEndH / stripH) * 0.96);
			var effEndOffset:Float = effBottomClip * 0.5;
			_bakedStripMeta.set(cacheKey, {bottomClip: effBottomClip, endOffset: effEndOffset, laneColors: laneColors});
			return {graphic: gfx, bottomClip: effBottomClip, endOffset: effEndOffset, laneColors: laneColors};
		}
		catch (_:Dynamic)
		{
			if (outBmp != null) try { outBmp.dispose(); } catch (_:Dynamic) {}
			for (b in bodyBmps) try { b.dispose(); } catch (_:Dynamic) {}
			for (e in endBmps) try { e.dispose(); } catch (_:Dynamic) {}
			if (srcRes.owned && srcBmp != null) try { srcBmp.dispose(); } catch (_:Dynamic) {}
			return null;
		}
	}

	static function getOrBakeCustomPixelStrip(headNote:Note):Null<{graphic:FlxGraphic, laneColors:Array<Null<Int>>}>
	{
		var skin:String = (headNote != null && headNote.texture != null && headNote.texture.trim().length > 0) ? headNote.texture.trim() : '';
		if (skin.length < 1)
		{
			skin = (PlayState.SONG != null && PlayState.SONG.arrowSkin != null && PlayState.SONG.arrowSkin.trim().length > 0)
				? PlayState.SONG.arrowSkin.trim()
				: Note.resolveModLegacyDefaultSkin();
			if (skin == null || skin.length < 1)
				skin = Note.defaultNoteSkin;
		}
		var postfix:String = (skin == 'NOTE_assets') ? '' : Note.getNoteSkinPostfix();
		var endsGfx:FlxGraphic = Paths.image('pixelUI/' + skin + 'ENDS' + postfix, null, false);
		if (endsGfx == null && postfix.length > 0)
			endsGfx = Paths.image('pixelUI/' + skin + 'ENDS', null, false);
		if (endsGfx == null)
			return null;

		var cacheKey:String = '__vslice_pxsustain::' + endsGfx.key;
		if (_failedBakeKeys.exists(cacheKey)) return null;
		var existing:FlxGraphic = Paths.currentTrackedAssets.get(cacheKey);
		if (Paths.isGraphicValid(existing) && _bakedStripMeta.exists(cacheKey))
		{
			if (!Paths.localTrackedAssets.contains(cacheKey))
				Paths.localTrackedAssets.push(cacheKey);
			return {graphic: existing, laneColors: _bakedStripMeta.get(cacheKey).laneColors};
		}

		var srcRes = resolveReadableBitmap(endsGfx);
		var src:BitmapData = srcRes.bmp;
		if (src == null) return null;

		var outBmp:BitmapData = null;
		try
		{
			var fw:Int = Std.int(Math.floor(src.width / 4));
			var fh:Int = Std.int(Math.floor(src.height / 2));
			if (fw <= 0 || fh <= 0)
			{
				if (srcRes.owned) try { src.dispose(); } catch (_:Dynamic) {}
				_failedBakeKeys.set(cacheKey, true);
				return null;
			}

			outBmp = new BitmapData(fw * 8, fh, true, 0x00000000);
			var laneColors:Array<Null<Int>> = [];
			for (d in 0...4)
			{
				laneColors.push(sampleDominantColor(src, d * fw, 0, fw, fh));
				outBmp.copyPixels(src, new Rectangle(d * fw, 0, fw, fh), new Point((d * 2) * fw, 0));
				outBmp.copyPixels(src, new Rectangle(d * fw, fh, fw, fh), new Point((d * 2 + 1) * fw, 0));
			}
			if (srcRes.owned) try { src.dispose(); } catch (_:Dynamic) {}
			var gfx:FlxGraphic = Paths.cacheBitmap(cacheKey, null, outBmp, false, cacheKey);
			if (!Paths.isGraphicValid(gfx))
			{
				try { outBmp.dispose(); } catch (_:Dynamic) {}
				_failedBakeKeys.set(cacheKey, true);
				return null;
			}
			outBmp = null;
			_bakedStripMeta.set(cacheKey, {bottomClip: 1.0, endOffset: 1.0, laneColors: laneColors});
			return {graphic: gfx, laneColors: laneColors};
		}
		catch (_:Dynamic)
		{
			if (outBmp != null) try { outBmp.dispose(); } catch (_:Dynamic) {}
			if (srcRes.owned && src != null) try { src.dispose(); } catch (_:Dynamic) {}
			return null;
		}
	}

	override public function loadGraphic(graphic:flixel.system.FlxAssets.FlxGraphicAsset, animated:Bool = false, frameWidth:Int = 0, frameHeight:Int = 0, unique:Bool = false, ?key:String):FlxSprite
	{
		super.loadGraphic(graphic, animated, frameWidth, frameHeight, unique, key);
		if (!_inSetup && this.graphic != null)
		{
			// V-Slice NoteKind scripts swap hold strip via hold.loadGraphic(...)
			shader = null;
			holdCoverTint = null;
			if (!isPixel)
			{
				endOffset = 0.5;
				bottomClip = 0.9;
			}
			graphicWidth = (this.graphic.width / 8.0) * zoom;
			triggerRedraw();
		}
		return this;
	}

	public function setup(headNote:Note, strum:StrumNote, scrollSpeed:Float):Bool
	{
		_inSetup = true;
		revive();
		parentNote = headNote;
		targetStrum = strum;
		strumTime = headNote.strumTime;
		noteDirection = headNote.noteData;
		colorDirection = backend.ManiaUtil.getLaneAnimSet(headNote.mania, headNote.noteData).dir;
		mustPress = headNote.mustPress;
		fullSustainLength = headNote.sustainLength;
		_scrollSpeed = scrollSpeed;
		hitNote = false;
		missedNote = false;
		droppedMidHold = false;
		vsliceHoldRefScale = 0.0;
		yOffset = 0.0;
		cover = null;
		shader = null;
		color = 0xFFFFFFFF;
		holdCoverTint = null;
		restoreDefaultIndicesIfCurved();

		isPixel = PlayState.isPixelStage;
		var maniaRatio:Float = isPixel ? headNote.trackedScale : (headNote.trackedScale / 0.7);
		var wantCustom:Bool = shouldUseCustomSustainStrip(headNote);
		var useRgb:Bool = (headNote.rgbShader != null && headNote.rgbShader.enabled && headNote.rgbShader.parent != null);

		if (isPixel)
		{
			var loadedCustomPx = false;
			if (wantCustom)
			{
				var pxRes = getOrBakeCustomPixelStrip(headNote);
				if (pxRes != null)
				{
					loadGraphic(pxRes.graphic);
					loadedCustomPx = true;
					if (useRgb)
					{
						shader = headNote.rgbShader.parent.shader;
						if (!isDefaultVanillaArrowRgb(headNote))
							holdCoverTint = headNote.rgbShader.r;
					}
					else if (pxRes.laneColors != null && colorDirection < pxRes.laneColors.length)
					{
						var sampledPx:Null<Int> = pxRes.laneColors[colorDirection];
						if (sampledPx != null && !isCloseToVanillaHoldColor(colorDirection, sampledPx))
							holdCoverTint = sampledPx;
					}
				}
			}
			if (!loadedCustomPx)
			{
				if (wantCustom) { _inSetup = false; return false; } // fall back to psych's native sustain pieces rather than wrong vanilla colors
				loadGraphic(Paths.image('vslice/arrowEndsNew'));
			}
			endOffset = 1.0;
			bottomClip = 1.0;
			antialiasing = false;
			zoom = 6.0 * maniaRatio;
			_baseZoom = zoom;
			_offsetX = 2.0 * maniaRatio;
			_offsetY = 1.0 * maniaRatio;
		}
		else
		{
			var loadedCustom = false;
			if (backend.VSliceModCompat.isActive() && (headNote.texture == null || headNote.texture.trim().length == 0))
			{
				var vsStyle:Dynamic = null;
				var kindStyleId:String = (headNote.vsliceNoteStyleId != null && headNote.vsliceNoteStyleId.length > 0)
					? headNote.vsliceNoteStyleId : null;
				if (kindStyleId == null && headNote.noteType != null && headNote.noteType.length > 0)
				{
					var kmPre = backend.VSliceModCompat.getNoteKindMetadata(headNote.noteType);
					if (kmPre != null && kmPre.noteStyleId != null && kmPre.noteStyleId.length > 0)
						kindStyleId = kmPre.noteStyleId;
				}
				if (kindStyleId != null)
					vsStyle = backend.VSliceModCompat.getNoteStyleAssetsById(kindStyleId);
				if (vsStyle == null || vsStyle.holdAssetPath == null)
					vsStyle = backend.VSliceModCompat.getActiveNoteStyleAssets();
				if (vsStyle != null && vsStyle.holdAssetPath != null)
				{
					var vsHoldGfx = Paths.image(Std.string(vsStyle.holdAssetPath));
					if (vsHoldGfx != null)
					{
						loadGraphic(vsHoldGfx);
						endOffset = 0.5;
						bottomClip = 0.9;
						loadedCustom = true;
					}
				}
			}
			if (!loadedCustom && wantCustom)
			{
				var baked = getOrBakeCustomStrip(headNote);
				if (baked != null)
				{
					loadGraphic(baked.graphic);
					endOffset = baked.endOffset;
					bottomClip = baked.bottomClip;
					loadedCustom = true;
					if (useRgb)
					{
						shader = headNote.rgbShader.parent.shader;
						if (!isDefaultVanillaArrowRgb(headNote))
							holdCoverTint = headNote.rgbShader.r;
					}
					else if (baked.laneColors != null && colorDirection < baked.laneColors.length)
					{
						var sampled:Null<Int> = baked.laneColors[colorDirection];
						if (sampled != null && !isCloseToVanillaHoldColor(colorDirection, sampled))
							holdCoverTint = sampled;
					}
				}
			}
			if (!loadedCustom)
			{
				if (wantCustom) { _inSetup = false; return false; } // fall back to psych's native sustain pieces rather than wrong vanilla colors
				loadGraphic(Paths.image('vslice/NOTE_hold_assets'));
				endOffset = 0.5;
				bottomClip = 0.9;
			}
			antialiasing = backend.ClientPrefs.data.antialiasing;
			zoom = 0.7 * maniaRatio;
			_baseZoom = zoom;
			_offsetX = 0;
			_offsetY = 0;
		}

		scrollFactor.set(0, 0);
		flipY = (strum != null) ? strum.downScroll : PlayState.isEffectiveDownScroll();
		alpha = 1.0;
		visible = true;

		var headHasNoCustomTex:Bool = (headNote == null || headNote.texture == null || headNote.texture.trim().length == 0);
		if (headHasNoCustomTex && (states.PlayState.isVSliceActive() || backend.VSliceModCompat.isActive()))
		{
			var overrideStyleId:String = null;
			var fromNoteKind:Bool = false;
			if (headNote != null && headNote.vsliceNoteStyleId != null && headNote.vsliceNoteStyleId.length > 0)
			{
				overrideStyleId = headNote.vsliceNoteStyleId;
				fromNoteKind = true;
			}
			else if (headNote != null && headNote.noteType != null && headNote.noteType.length > 0)
			{
				var km = backend.VSliceModCompat.getNoteKindMetadata(headNote.noteType);
				if (km != null && km.noteStyleId != null && km.noteStyleId.length > 0)
				{
					overrideStyleId = km.noteStyleId;
					fromNoteKind = true;
				}
			}
			if (overrideStyleId == null && strum != null && strum.vsliceNoteStyleId != null && strum.vsliceNoteStyleId.length > 0)
				overrideStyleId = strum.vsliceNoteStyleId;
			if (overrideStyleId != null)
			{
				var allowOverride:Bool = !fromNoteKind || states.PlayState.isVSliceActive();
				if (!allowOverride)
				{
					var nsAssets = backend.VSliceModCompat.getNoteStyleAssetsById(overrideStyleId);
					allowOverride = (nsAssets != null && nsAssets.holdAssetPath != null);
				}
				if (allowOverride)
					applyVSliceNoteStyle(overrideStyleId);
			}
		}

		_inSetup = false;
		if (graphic != null)
		{
			graphicWidth = (graphic.width / 8.0) * zoom;
			this.sustainLength = fullSustainLength;
			return true;
		}
		return false;
	}

	public function applyVSliceNoteStyle(styleId:String):Bool
	{
		if (styleId == null || styleId.trim().length == 0) return false;
		var meta = backend.VSliceModCompat.getFullNoteStyleMeta(styleId);
		if (meta == null || meta.holdAssetPath == null) return false;
		var holdPath = Std.string(meta.holdAssetPath);
		var gfx:FlxGraphic = Paths.image(holdPath, null, false);
		if (!Paths.isGraphicValid(gfx) && meta.holdIsPixel == true)
			gfx = Paths.image('pixelUI/NOTE_assetsENDS', null, false);
		if (!Paths.isGraphicValid(gfx)) return false;

		// support both V-Slice 8-slice horizontal hold strips (e.g. 56x6, 728x64) and Psych 4x2 ENDS grids
		if (gfx.width < gfx.height * 4)
		{
			var cacheKey = '__vslice_pxsustain::' + gfx.key;
			var existing:FlxGraphic = Paths.currentTrackedAssets.get(cacheKey);
			if (Paths.isGraphicValid(existing))
				gfx = existing;
			else
			{
				var srcRes = resolveReadableBitmap(gfx);
				var src:BitmapData = srcRes.bmp;
				if (src != null)
				{
					var fw = Std.int(Math.floor(src.width / 4));
					var fh = Std.int(Math.floor(src.height / 2));
					if (fw > 0 && fh > 0)
					{
						var outBmp = new BitmapData(fw * 8, fh, true, 0x00000000);
						for (d in 0...4)
						{
							outBmp.copyPixels(src, new Rectangle(d * fw, 0, fw, fh), new Point((d * 2) * fw, 0));
							outBmp.copyPixels(src, new Rectangle(d * fw, fh, fw, fh), new Point((d * 2 + 1) * fw, 0));
						}
						var baked = Paths.cacheBitmap(cacheKey, null, outBmp, false, cacheKey);
						if (Paths.isGraphicValid(baked)) gfx = baked;
						else try { outBmp.dispose(); } catch (_:Dynamic) {}
					}
					if (srcRes.owned) try { src.dispose(); } catch (_:Dynamic) {}
				}
			}
		}

		var prevSetup = _inSetup;
		_inSetup = true;
		super.loadGraphic(gfx);
		_inSetup = prevSetup;

		this.isPixel = (meta.holdIsPixel == true);
		this.antialiasing = !this.isPixel && ClientPrefs.data.antialiasing;
		var hs:Float = (meta.holdScale != null && meta.holdScale > 0) ? meta.holdScale : (this.isPixel ? 6.0 : 0.7);
		this.zoom = hs;
		this._baseZoom = hs;
		this.vsliceHoldRefScale = (meta.strumScale != null && meta.strumScale > 0) ? meta.strumScale : hs;
		this.endOffset = this.isPixel ? 1.0 : 0.5;
		this.bottomClip = this.isPixel ? 1.0 : 0.9;
		this.shader = null;
		this.holdCoverTint = null;
		if (graphic != null)
		{
			graphicWidth = (graphic.width / 8.0) * zoom;
			triggerRedraw();
			return true;
		}
		return false;
	}

	public function syncStrumScale(scaleRatio:Float)
	{
		if (graphic == null || !Math.isFinite(scaleRatio) || scaleRatio <= 0.05) return;
		var targetZoom:Float = _baseZoom * scaleRatio;
		if (Math.abs(targetZoom - zoom) > 0.001)
		{
			zoom = targetZoom;
			graphicWidth = (graphic.width / 8.0) * zoom;
			triggerRedraw();
		}
	}

	public function setIndices(arr:Array<Int>)
	{
		if (this.indices.length == arr.length)
		{
			for (i in 0...arr.length)
				this.indices[i] = arr[i];
		}
		else
		{
			this.indices = new DrawData<Int>(arr.length, false, arr);
		}
	}

	public static inline function sustainHeight(susLength:Float, scroll:Float):Float
	{
		return susLength * 0.45 * scroll;
	}

	public function setScrollSpeed(scroll:Float)
	{
		if (Math.abs(_scrollSpeed - scroll) > 0.0001)
		{
			_scrollSpeed = scroll;
			triggerRedraw();
		}
	}

	function set_sustainLength(s:Float):Float
	{
		if (s < 0.0) s = 0.0;
		this.sustainLength = s;
		triggerRedraw();
		return this.sustainLength;
	}

	public function triggerRedraw()
	{
		if (graphic == null) return;
		graphicHeight = sustainHeight(sustainLength, _scrollSpeed);
		updateClipping(strumTime);
		updateHitbox();
	}

	override public function updateHitbox()
	{
		width = graphicWidth;
		height = graphicHeight;
		offset.set(_offsetX, _offsetY);
		origin.set(width * 0.5, height * 0.5);
	}

	public function updateClipping(songTime:Float = 0)
	{
		if (graphic == null) return;

		var clipHeight = FlxMath.bound(sustainHeight(sustainLength - (songTime - strumTime), _scrollSpeed), 0, graphicHeight);
		if (clipHeight <= 0.1)
		{
			visible = false;
			return;
		}
		visible = true;

		var bottomHeight:Float = graphic.height * zoom * endOffset;
		var partHeight:Float = clipHeight - bottomHeight;

		// hold body vertices
		vertices[0] = 0.0;
		vertices[1] = flipY ? clipHeight : (graphicHeight - clipHeight);

		vertices[2] = graphicWidth;
		vertices[3] = vertices[1];

		vertices[4] = 0.0;
		vertices[5] = (partHeight > 0) ? (flipY ? bottomHeight : (vertices[1] + partHeight)) : vertices[1];

		vertices[6] = graphicWidth;
		vertices[7] = vertices[5];

		// hold body UVs (8 horizontal slices: [body, cap] x 4 directions)
		var u0 = 0.25 * (colorDirection % 4);
		var u1 = u0 + 0.125;
		var vTop = (-partHeight) / graphic.height / zoom;

		uvtData[0] = u0;
		uvtData[1] = vTop;
		uvtData[2] = u1;
		uvtData[3] = vTop;
		uvtData[4] = u0;
		uvtData[5] = 0.0;
		uvtData[6] = u1;
		uvtData[7] = 0.0;

		// end cap vertices
		vertices[8] = vertices[4];
		vertices[9] = vertices[5];
		vertices[10] = vertices[6];
		vertices[11] = vertices[7];

		vertices[12] = vertices[4];
		vertices[13] = flipY
			? (graphic.height * (-bottomClip + endOffset) * zoom)
			: (graphicHeight + graphic.height * (bottomClip - endOffset) * zoom);

		vertices[14] = vertices[6];
		vertices[15] = vertices[13];

		// end cap UVs
		var capU0 = u0 + 0.125;
		var capU1 = capU0 + 0.125;
		var capVTop:Float = (partHeight > 0) ? 0.0 : ((bottomHeight - clipHeight) / zoom / graphic.height);

		uvtData[8] = capU0;
		uvtData[9] = capVTop;
		uvtData[10] = capU1;
		uvtData[11] = capVTop;
		uvtData[12] = capU0;
		uvtData[13] = bottomClip;
		uvtData[14] = capU1;
		uvtData[15] = bottomClip;
	}

	public function restoreDefaultIndicesIfCurved()
	{
		if (!_usingCurvedRibbon) return;
		_usingCurvedRibbon = false;
		if (vertices == null) vertices = new DrawData<Float>(16, false);
		else vertices.length = 16;
		if (uvtData == null) uvtData = new DrawData<Float>(16, false);
		else uvtData.length = 16;
		setIndices(TRIANGLE_VERTEX_INDICES);
		triggerRedraw();
	}

	public function applyCurvedRibbon(ptsX:Array<Float>, ptsY:Array<Float>, ptsHalfW:Array<Float>)
	{
		if (graphic == null || ptsX == null || ptsX.length < 2) return;
		var n:Int = ptsX.length;
		var segs:Int = n - 1;

		x = 0;
		y = 0;
		offset.set(0, 0);

		var neededVerts:Int = n * 4;
		if (vertices == null || vertices.length != neededVerts)
			vertices = new DrawData<Float>(neededVerts, false);
		if (uvtData == null || uvtData.length != neededVerts)
			uvtData = new DrawData<Float>(neededVerts, false);

		var neededIdx:Int = segs * 6;
		if (!_usingCurvedRibbon || indices == null || indices.length != neededIdx)
		{
			var idxArr:Array<Int> = [];
			for (s in 0...segs)
			{
				var v0:Int = s * 2;
				idxArr.push(v0);
				idxArr.push(v0 + 1);
				idxArr.push(v0 + 2);
				idxArr.push(v0 + 1);
				idxArr.push(v0 + 2);
				idxArr.push(v0 + 3);
			}
			setIndices(idxArr);
			_usingCurvedRibbon = true;
		}

		// keep all segments inside the lane's hold body UV slice (no seam tearing)
		var u0 = 0.25 * (colorDirection % 4) + 0.002;
		var u1 = u0 + 0.121;
		var totalLen = 0.0;
		var tileH = Math.max(16.0, graphic.height * zoom);

		for (i in 0...n)
		{
			if (i > 0)
			{
				var dx:Float = ptsX[i] - ptsX[i - 1];
				var dy:Float = ptsY[i] - ptsY[i - 1];
				totalLen += Math.sqrt(dx * dx + dy * dy);
			}
			var tx:Float = (i < segs) ? (ptsX[i + 1] - ptsX[i]) : (ptsX[i] - ptsX[i - 1]);
			var ty:Float = (i < segs) ? (ptsY[i + 1] - ptsY[i]) : (ptsY[i] - ptsY[i - 1]);
			var len = Math.sqrt(tx * tx + ty * ty);
			var nx:Float = (len > 0.0001) ? (-ty / len) : 1.0;
			var ny:Float = (len > 0.0001) ? (tx / len) : 0.0;
			var hw:Float = ptsHalfW[i];

			var base:Int = i * 4;
			vertices[base]     = ptsX[i] - nx * hw;
			vertices[base + 1] = ptsY[i] - ny * hw;
			vertices[base + 2] = ptsX[i] + nx * hw;
			vertices[base + 3] = ptsY[i] + ny * hw;

			var vCoord = totalLen / tileH;
			uvtData[base]     = u0;
			uvtData[base + 1] = vCoord;
			uvtData[base + 2] = u1;
			uvtData[base + 3] = vCoord;
		}
	}

	@:access(flixel.FlxCamera)
	override public function draw()
	{
		if (alpha <= 0 || !visible || graphic == null || vertices == null || vertices.length < 16) return;

		for (camera in cameras)
		{
			if (!camera.visible || !camera.exists) continue;
			getScreenPosition(_point, camera).subtract(offset.x, offset.y);
			var zoomOutTile:Bool = (FlxG.renderTile && camera.zoom < 1.0);
			var bx:Float = zoomOutTile ? Math.min(0.0, camera.viewMarginX) : 0.0;
			var by:Float = zoomOutTile ? Math.min(0.0, camera.viewMarginY) : 0.0;
			var bw:Float = zoomOutTile ? Math.max(camera.width, camera.viewWidth) : camera.width;
			var bh:Float = zoomOutTile ? Math.max(camera.height, camera.viewHeight) : camera.height;
			// Pre-cull off-screen trails before calling FlxDrawTrianglesItem.addTriangles:
			// in Flixel 5.6.1, addTriangles splices culled vertices while still appending
			// transform.alphaMultiplier into `alphas`, bleeding opponent middleScroll alpha
			// (0.35) onto subsequent player sustain trails.
			var vLen:Int = vertices.length;
			var minX:Float = _point.x + vertices[0];
			var maxX:Float = minX;
			var minY:Float = _point.y + vertices[1];
			var maxY:Float = minY;
			var vi:Int = 2;
			while (vi < vLen)
			{
				var vx:Float = _point.x + vertices[vi];
				var vy:Float = _point.y + vertices[vi + 1];
				if (vx < minX) minX = vx;
				else if (vx > maxX) maxX = vx;
				if (vy < minY) minY = vy;
				else if (vy > maxY) maxY = vy;
				vi += 2;
			}
			if (maxX <= bx + 0.01 || minX >= bx + bw - 0.01 || maxY <= by + 0.01 || minY >= by + bh - 0.01)
				continue;
			if (zoomOutTile)
			{
				// FlxCamera.drawTriangles uses (0, 0, width, height) for culling even when zoomed out (< 1.0)
				// which wrongly culls camGame trails on mods with zoomed-out stages like silly billy
				camera._bounds.set(bx, by, bw, bh);
				var isColored:Bool = (colorTransform != null && colorTransform.hasRGBMultipliers());
				var hasColorOffsets:Bool = (colorTransform != null && colorTransform.hasRGBAOffsets());
				var drawItem = camera.startTrianglesBatch(graphic, antialiasing, isColored, blend, hasColorOffsets, shader);
				drawItem.addTriangles(vertices, indices, uvtData, null, _point, camera._bounds, colorTransform);
			}
			else
			{
				camera.drawTriangles(graphic, vertices, indices, uvtData, null, _point, blend, true, antialiasing, colorTransform, shader);
			}
		}
	}

	override public function kill()
	{
		super.kill();
		visible = false;
		_cameras = null;
		parentNote = null;
		targetStrum = null;
		cover = null;
		shader = null;
		holdCoverTint = null;
		hitNote = false;
		missedNote = false;
		droppedMidHold = false;
		yOffset = 0.0;
		_inSetup = false;
		strumTime = 0;
		fullSustainLength = 0;
	}

	override public function destroy()
	{
		vertices = null;
		indices = null;
		uvtData = null;
		parentNote = null;
		targetStrum = null;
		cover = null;
		shader = null;
		super.destroy();
	}
}
