package backend;

import flixel.FlxBasic;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxObject;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.graphics.FlxGraphic;
import flixel.text.FlxText;
import flixel.ui.FlxBar;
import flixel.util.FlxAxes;
import flixel.util.FlxColor;
import openfl.display.BitmapData;
import openfl.filters.ShaderFilter;
import openfl.geom.Matrix;
import openfl.geom.Point;
import openfl.geom.Rectangle;
import shaders.AmbientGlassShader;
import shaders.ErrorHandledShader.ErrorHandledRuntimeShader;

@:access(flixel.FlxBasic)
class WidescreenUtil
{
	public static inline final BASE_WIDTH:Int = 1280;
	public static inline final BASE_HEIGHT:Int = 720;

	public static inline function isWide():Bool
	{
		return FlxG.width > BASE_WIDTH;
	}

	public static function isPlayStateFullHud():Bool
	{
		return false;
	}

	public static inline function getHudWidth():Int
	{
		return (FlxG.width > BASE_WIDTH && !isPlayStateFullHud()) ? BASE_WIDTH : FlxG.width;
	}

	public static inline function getHudOffsetX():Float
	{
		return (FlxG.width > BASE_WIDTH && !isPlayStateFullHud()) ? (FlxG.width - BASE_WIDTH) * 0.5 : 0.0;
	}

	public static function getCameraWidth(?cam:FlxCamera):Float
	{
		return (cam != null && cam.width > 0) ? cam.width : FlxG.width;
	}

	public static function getCameraHeight(?cam:FlxCamera):Float
	{
		return (cam != null && cam.height > 0) ? cam.height : FlxG.height;
	}

	static var _luaCenteredObjects:haxe.ds.ObjectMap<FlxObject, FlxAxes> = new haxe.ds.ObjectMap();
	static var _trackedCoverBgs:Array<FlxSprite> = [];
	static var _trackedFullScreenOverlays:Array<FlxSprite> = [];

	public static function clearScreenCenterTracking()
	{
		_luaCenteredObjects = new haxe.ds.ObjectMap();
		_trackedCoverBgs.resize(0);
		_trackedFullScreenOverlays.resize(0);
	}

	public static function fitAndTrackFullScreenOverlay(spr:FlxSprite)
	{
		if (spr == null) return;
		if (!_trackedFullScreenOverlays.contains(spr))
			_trackedFullScreenOverlays.push(spr);
		fitSingleFullScreenOverlay(spr);
	}

	static function fitSingleFullScreenOverlay(spr:FlxSprite)
	{
		if (spr == null || !spr.exists || spr.frameWidth <= 0 || spr.frameHeight <= 0) return;
		var curW:Float = Math.abs(spr.scale.x) * spr.frameWidth;
		var curH:Float = Math.abs(spr.scale.y) * spr.frameHeight;
		var targetLeft = Math.min(spr.x, 0.0);
		var targetTop = Math.min(spr.y, 0.0);
		var targetRight = Math.max(spr.x + curW, FlxG.width);
		var targetBottom = Math.max(spr.y + curH, FlxG.height);
		spr.x = targetLeft;
		spr.y = targetTop;
		var newW:Float = targetRight - targetLeft;
		var newH:Float = targetBottom - targetTop;
		if (newW > curW + 0.01 || newH > curH + 0.01)
		{
			spr.scale.set(newW / spr.frameWidth, newH / spr.frameHeight);
			spr.updateHitbox();
		}
	}

	public static function refitFullScreenOverlays()
	{
		var i:Int = _trackedFullScreenOverlays.length - 1;
		while (i >= 0)
		{
			var spr:FlxSprite = _trackedFullScreenOverlays[i];
			if (spr == null || !spr.exists || spr.graphic == null || spr.graphic.isDestroyed)
				_trackedFullScreenOverlays.splice(i, 1);
			else
				fitSingleFullScreenOverlay(spr);
			i--;
		}
	}

	public static function refitTrackedBackgrounds()
	{
		var i:Int = _trackedCoverBgs.length - 1;
		while (i >= 0)
		{
			var bg:FlxSprite = _trackedCoverBgs[i];
			if (bg == null || !bg.exists || bg.graphic == null || bg.graphic.isDestroyed)
			{
				_trackedCoverBgs.splice(i, 1);
			}
			else
			{
				var scale = Math.max(FlxG.width / bg.frameWidth, FlxG.height / bg.frameHeight);
				bg.scale.set(scale, scale);
				bg.updateHitbox();
				bg.screenCenter();
			}
			i--;
		}
	}

	public static function recenterOnCameraChange(obj:flixel.FlxBasic, targetCam:FlxCamera)
	{
		if (obj == null || targetCam == null || !Std.isOfType(obj, FlxObject))
			return;
		var flxObj:FlxObject = cast obj;
		if (!_luaCenteredObjects.exists(flxObj))
			return;
		var axes:FlxAxes = _luaCenteredObjects.get(flxObj);
		_luaCenteredObjects.remove(flxObj);
		var w:Float = getCameraWidth(targetCam);
		var h:Float = getCameraHeight(targetCam);
		if (axes.x)
			flxObj.x = (w - flxObj.width) * 0.5;
		if (axes.y)
			flxObj.y = (h - flxObj.height) * 0.5;
	}

	public static function screenCenterOnCamera(obj:FlxObject, axes:FlxAxes = XY)
	{
		if (obj == null)
			return;

		var hasExplicitCam:Bool = (obj._cameras != null && obj._cameras.length > 0 && obj._cameras[0] != null);
		var cam:FlxCamera = null;
		if (hasExplicitCam)
		{
			cam = obj._cameras[0];
		}
		else if (psychlua.CustomSubstate.instance != null
			&& psychlua.CustomSubstate.instance.cameras != null
			&& psychlua.CustomSubstate.instance.cameras.length > 0
			&& psychlua.CustomSubstate.instance.cameras[0] != null)
		{
			cam = psychlua.CustomSubstate.instance.cameras[0];
		}
		else
		{
			cam = (obj.cameras != null && obj.cameras.length > 0 && obj.cameras[0] != null) ? obj.cameras[0] : obj.camera;
		}
		var w:Float = getCameraWidth(cam);
		var h:Float = getCameraHeight(cam);

		if (axes.x)
			obj.x = (w - obj.width) * 0.5;
		if (axes.y)
			obj.y = (h - obj.height) * 0.5;

		// remember Lua objects centered while still on wide default camera so a subsequent
		// setObjectCamera(tag, 'camOther'/'camHUD') re-centers to 1280x720
		if (!hasExplicitCam && Math.abs(FlxG.width - 1280.0) > 2.0)
			_luaCenteredObjects.set(obj, axes);
		else
			_luaCenteredObjects.remove(obj);
	}

	public static function applyCoverShaderParams(shader:AmbientGlassShader, srcW:Float, srcH:Float, uMin:Float = 0.0, uMax:Float = 1.0, ?blurRadius:Float = 0.052, ?saturation:Float = 1.40, ?brightness:Float = 0.58)
	{
		if (shader == null)
			return;
		var uSpan = Math.max(0.001, uMax - uMin);
		var vMin = 0.0;
		var vSpan = 1.0;

		if (srcW > 0 && srcH > 0 && FlxG.height > 0)
		{
			var scrRatio = FlxG.width / FlxG.height;
			var srcRatio = srcW / srcH;
			if (srcRatio > scrRatio + 0.01)
			{
				// source wider than screen: horizontally center crop
				var keepFrac = scrRatio / srcRatio;
				var fullStart = (1.0 - keepFrac) * 0.5;
				uMin = fullStart + uMin * keepFrac;
				uSpan = uSpan * keepFrac;
			}
			else if (scrRatio > srcRatio + 0.01)
			{
				// screen wider than source (typical 20:9 vs 16:9): trim vertical cover slice
				vSpan = srcRatio / scrRatio;
				vMin = (1.0 - vSpan) * 0.5;
			}
		}

		shader.uUvRect.value = [uMin, vMin, uSpan, vSpan];
		shader.uBlurRadius.value = [blurRadius];
		shader.uSaturation.value = [saturation];
		shader.uBrightness.value = [brightness];
		shader.uEdgeVignette.value = [0.34];
	}

	public static function fitCoverBackground(bg:FlxSprite)
	{
		if (bg == null || bg.frameWidth <= 0 || bg.frameHeight <= 0)
			return;

		if (!_trackedCoverBgs.contains(bg))
			_trackedCoverBgs.push(bg);

		var scale = Math.max(FlxG.width / bg.frameWidth, FlxG.height / bg.frameHeight);
		bg.scale.set(scale, scale);
		bg.updateHitbox();
		bg.screenCenter();
	}

	public static function fitWithAmbientBlur(fg:FlxSprite, insertFn:FlxSprite->Void, ?cacheKey:String, ?ambientAlpha:Float = 0.96, ?ambientTint:FlxColor = 0xFFFFFFFF):FlxSprite
	{
		if (fg == null || fg.graphic == null || fg.frameWidth <= 0 || fg.frameHeight <= 0)
			return null;

		var screenRatio = FlxG.width / FlxG.height;
		var imgRatio = fg.frameWidth / fg.frameHeight;

		// preserve exact aspect ratio (contain) instead of horizontal stretching
		var containScale = Math.min(FlxG.width / fg.frameWidth, FlxG.height / fg.frameHeight);
		fg.scale.set(containScale, containScale);
		fg.updateHitbox();
		fg.screenCenter();

		if (screenRatio <= imgRatio + 0.015)
			return null;

		var ambient = createAmbientSprite(fg.graphic, cacheKey, ambientAlpha, ambientTint);
		if (ambient != null && insertFn != null)
			insertFn(ambient);
		return ambient;
	}

	public static function createAmbientSprite(sourceGraphic:FlxGraphic, ?cacheKey:String, ?alpha:Float = 0.96, ?tint:FlxColor = 0xFFFFFFFF):FlxSprite
	{
		if (sourceGraphic == null || sourceGraphic.bitmap == null || sourceGraphic.width <= 0 || sourceGraphic.height <= 0)
			return null;

		var key:String = (cacheKey != null ? cacheKey : sourceGraphic.key) + '_ambient_glass_v2';
		var blurGraphic:FlxGraphic = FlxG.bitmap.get(key);
		if (blurGraphic != null && (blurGraphic.bitmap == null || blurGraphic.isDestroyed))
		{
			FlxG.bitmap.remove(blurGraphic);
			blurGraphic = null;
		}

		if (blurGraphic == null)
		{
			var srcRes = objects.VSliceSustainTrail.resolveReadableBitmap(sourceGraphic);
			var blurredBmp = (srcRes.bmp != null) ? buildPyramidBlurBitmap(srcRes.bmp) : null;
			if (srcRes.owned && srcRes.bmp != null) try { srcRes.bmp.dispose(); } catch (_:Dynamic) {}
			if (blurredBmp == null)
				return null;
			blurGraphic = FlxG.bitmap.add(blurredBmp, false, key);
			if (blurGraphic == null)
				return null;
		}

		try
		{
			var spr = new FlxSprite().loadGraphic(blurGraphic);
			// set auto-destruction only after loadGraphic increments useCount, otherwise checkUseCount destroys it immediately at 0
			blurGraphic.persist = false;
			blurGraphic.destroyOnNoUse = true;

			if (spr.graphic == null || spr.frameWidth <= 0 || spr.frameHeight <= 0)
				return null;

			spr.antialiasing = true;
			spr.scrollFactor.set();
			spr.alpha = alpha;
			spr.color = tint;

			var coverScale = Math.max(FlxG.width / spr.width, FlxG.height / spr.height) * 1.04;
			spr.scale.set(coverScale, coverScale);
			spr.centerOrigin();
			spr.updateHitbox();
			spr.screenCenter();

			if (ClientPrefs.data == null || ClientPrefs.data.shaders)
			{
				var glassShader = new AmbientGlassShader();
				applyCoverShaderParams(glassShader, FlxG.width, FlxG.height, 0.0, 1.0, 0.0, 1.44, 0.62);
				spr.shader = glassShader;
			}
			return spr;
		}
		catch (_:Dynamic)
		{
			return null;
		}
	}

	public static function buildPyramidBlurBitmap(src:BitmapData):BitmapData
	{
		if (src == null || src.width <= 0 || src.height <= 0 || src.image == null || src.image.data == null)
			return null;
		if ((ClientPrefs.data != null && ClientPrefs.data.lowQuality) || mobile.StorageUtil.isUltraLowRamDevice())
			return null;

		try
		{
			// smooth downscale to 288x162 + wide separable gaussian-like passes
			var tier1 = resampleBitmap(src, 288, 162);
			var blurred1 = blurBitmapSeparable(tier1, 8, 2);
			tier1.dispose();
			if (blurred1 == null)
				return null;

			// downscale to 144x81, deep multi-pass frosted blur, then smooth upsample to 288x162
			var tier2 = resampleBitmap(blurred1, 144, 81);
			blurred1.dispose();
			var blurred2 = blurBitmapSeparable(tier2, 9, 3);
			tier2.dispose();
			if (blurred2 == null)
				return null;

			var upsampled = resampleBitmap(blurred2, 288, 162);
			blurred2.dispose();
			var finalBmp = blurBitmapSeparable(upsampled, 4, 2);
			upsampled.dispose();
			return finalBmp;
		}
		catch (_:Dynamic)
		{
			return null;
		}
	}

	static function resampleBitmap(src:BitmapData, targetW:Int, targetH:Int):BitmapData
	{
		var out = new BitmapData(targetW, targetH, false, 0xFF000000);
		var drawOk = false;
		try
		{
			var mat = new Matrix();
			mat.scale(targetW / src.width, targetH / src.height);
			out.draw(src, mat, null, null, null, true);
			drawOk = true;
		}
		catch (_:Dynamic)
		{
			drawOk = false;
		}

		if (drawOk && bitmapHasNonBlackPixels(src) && !bitmapHasNonBlackPixels(out))
			drawOk = false;

		if (!drawOk)
			resampleBitmapCPU(src, out);

		return out;
	}

	static function bitmapHasNonBlackPixels(bmp:BitmapData):Bool
	{
		if (bmp == null || bmp.width <= 0 || bmp.height <= 0 || bmp.image == null || bmp.image.data == null)
			return false;
		try
		{
			var xs:Array<Float> = [0.15, 0.35, 0.5, 0.65, 0.85];
			var ys:Array<Float> = [0.2, 0.5, 0.8];
			for (yf in ys)
			{
				for (xf in xs)
				{
					var px:Int = bmp.getPixel32(Std.int(bmp.width * xf), Std.int(bmp.height * yf));
					var a:Int = (px >>> 24) & 0xFF;
					if (a > 4 && ((px & 0x00FFFFFF) > 0x060606))
						return true;
				}
			}
		}
		catch (_:Dynamic) {}
		return false;
	}

	static function resampleBitmapCPU(src:BitmapData, out:BitmapData)
	{
		if (src == null || out == null || src.image == null || src.image.data == null || src.width <= 0 || src.height <= 0 || out.width <= 0 || out.height <= 0)
			return;
		try
		{
			var sw:Int = src.width;
			var sh:Int = src.height;
			var dw:Int = out.width;
			var dh:Int = out.height;
			var scaleX = sw / dw;
			var scaleY = sh / dh;

			out.lock();
			for (y in 0...dh)
			{
				var sy = (y + 0.5) * scaleY - 0.5;
				if (sy < 0) sy = 0;
				var y0 = Std.int(sy);
				var y1:Int = (y0 + 1 < sh) ? (y0 + 1) : y0;
				var fy:Float = sy - y0;
				var ify = 1.0 - fy;

				for (x in 0...dw)
				{
					var sx = (x + 0.5) * scaleX - 0.5;
					if (sx < 0) sx = 0;
					var x0 = Std.int(sx);
					var x1:Int = (x0 + 1 < sw) ? (x0 + 1) : x0;
					var fx:Float = sx - x0;
					var ifx = 1.0 - fx;

					var p00:Int = src.getPixel32(x0, y0);
					var p10:Int = src.getPixel32(x1, y0);
					var p01:Int = src.getPixel32(x0, y1);
					var p11:Int = src.getPixel32(x1, y1);

					var w00:Float = ifx * ify * (((p00 >>> 24) & 0xFF) / 255.0);
					var w10:Float = fx * ify * (((p10 >>> 24) & 0xFF) / 255.0);
					var w01:Float = ifx * fy * (((p01 >>> 24) & 0xFF) / 255.0);
					var w11:Float = fx * fy * (((p11 >>> 24) & 0xFF) / 255.0);

					var r = Std.int(((p00 >> 16) & 0xFF) * w00 + ((p10 >> 16) & 0xFF) * w10 + ((p01 >> 16) & 0xFF) * w01 + ((p11 >> 16) & 0xFF) * w11);
					var g = Std.int(((p00 >> 8) & 0xFF) * w00 + ((p10 >> 8) & 0xFF) * w10 + ((p01 >> 8) & 0xFF) * w01 + ((p11 >> 8) & 0xFF) * w11);
					var b = Std.int((p00 & 0xFF) * w00 + (p10 & 0xFF) * w10 + (p01 & 0xFF) * w01 + (p11 & 0xFF) * w11);

					if (r > 255) r = 255; else if (r < 0) r = 0;
					if (g > 255) g = 255; else if (g < 0) g = 0;
					if (b > 255) b = 255; else if (b < 0) b = 0;

					out.setPixel32(x, y, 0xFF000000 | (r << 16) | (g << 8) | b);
				}
			}
			out.unlock();
		}
		catch (_:Dynamic) {}
	}

	static function blurBitmapSeparable(src:BitmapData, radius:Int, passes:Int):BitmapData
	{
		if (src == null || src.width <= 0 || src.height <= 0)
			return null;

		try
		{
			var targetW = src.width;
			var targetH = src.height;
			var out = src.clone();
			var rect = new Rectangle(0, 0, targetW, targetH);
			var vec = out.getVector(rect);
			var len = targetW * targetH;
			var srcR = new lime.utils.Int32Array(len);
			var srcG = new lime.utils.Int32Array(len);
			var srcB = new lime.utils.Int32Array(len);
			var tmpR = new lime.utils.Int32Array(len);
			var tmpG = new lime.utils.Int32Array(len);
			var tmpB = new lime.utils.Int32Array(len);

			for (i in 0...len)
			{
				var c:UInt = vec[i];
				srcR[i] = (c >> 16) & 0xFF;
				srcG[i] = (c >> 8) & 0xFF;
				srcB[i] = c & 0xFF;
			}

			var div:Int = radius * 2 + 1;
			for (_ in 0...passes)
			{
				for (y in 0...targetH)
				{
					var row = y * targetW;
					var sumR = 0, sumG = 0, sumB = 0;
					for (k in -radius...(radius + 1))
					{
						var cx = k < 0 ? 0 : (k >= targetW ? targetW - 1 : k);
						var idx = row + cx;
						sumR += srcR[idx];
						sumG += srcG[idx];
						sumB += srcB[idx];
					}
					for (x in 0...targetW)
					{
						var outIdx = row + x;
						tmpR[outIdx] = Std.int(sumR / div);
						tmpG[outIdx] = Std.int(sumG / div);
						tmpB[outIdx] = Std.int(sumB / div);

						var addX = x + radius + 1;
						if (addX >= targetW) addX = targetW - 1;
						var remX = x - radius;
						if (remX < 0) remX = 0;
						var addIdx = row + addX;
						var remIdx = row + remX;
						sumR += srcR[addIdx] - srcR[remIdx];
						sumG += srcG[addIdx] - srcG[remIdx];
						sumB += srcB[addIdx] - srcB[remIdx];
					}
				}

				for (x in 0...targetW)
				{
					var sumR = 0, sumG = 0, sumB = 0;
					for (k in -radius...(radius + 1))
					{
						var cy = k < 0 ? 0 : (k >= targetH ? targetH - 1 : k);
						var idx = cy * targetW + x;
						sumR += tmpR[idx];
						sumG += tmpG[idx];
						sumB += tmpB[idx];
					}
					for (y in 0...targetH)
					{
						var outIdx = y * targetW + x;
						srcR[outIdx] = Std.int(sumR / div);
						srcG[outIdx] = Std.int(sumG / div);
						srcB[outIdx] = Std.int(sumB / div);

						var addY = y + radius + 1;
						if (addY >= targetH) addY = targetH - 1;
						var remY = y - radius;
						if (remY < 0) remY = 0;
						var addIdx = addY * targetW + x;
						var remIdx = remY * targetW + x;
						sumR += tmpR[addIdx] - tmpR[remIdx];
						sumG += tmpG[addIdx] - tmpG[remIdx];
						sumB += tmpB[addIdx] - tmpB[remIdx];
					}
				}
			}

			for (i in 0...len)
				vec[i] = (0xFF << 24) | (srcR[i] << 16) | (srcG[i] << 8) | srcB[i];
			out.setVector(rect, vec);
			return out;
		}
		catch (_:Dynamic)
		{
			return null;
		}
	}
}

private typedef EdgePair =
{
	src:FlxSprite,
	targetEdgeCam:FlxCamera,
	leftFloor:FlxSprite,
	rightFloor:FlxSprite,
	leftWing:FlxSprite,
	rightWing:FlxSprite,
	leftShader:AmbientGlassShader,
	rightShader:AmbientGlassShader,
	lastGraphicKey:String,
	isAmbientArt:Bool
}

private typedef VideoWingPair =
{
	src:FlxSprite,
	targetEdgeCam:FlxCamera,
	leftFloor:FlxSprite,
	rightFloor:FlxSprite,
	leftWing:FlxSprite,
	rightWing:FlxSprite,
	leftShader:AmbientGlassShader,
	rightShader:AmbientGlassShader,
	lastGraphic:FlxGraphic
}

private typedef FilterWingPair =
{
	srcShader:ErrorHandledRuntimeShader,
	targetEdgeCam:FlxCamera,
	hudClone:ErrorHandledRuntimeShader,
	leftWing:FlxSprite,
	rightWing:FlxSprite,
	leftShader:ErrorHandledRuntimeShader,
	rightShader:ErrorHandledRuntimeShader
}

@:access(flixel.FlxBasic)
class FullscreenEdgeMirrors
{
	var camHUD:FlxCamera;
	var camEdgeHUD:FlxCamera;
	var camOther:FlxCamera;
	var camEdgeOther:FlxCamera;
	var edgeGroup:FlxTypedGroup<FlxSprite>;
	var pairs:Map<FlxSprite, EdgePair> = new Map();
	var videoPairs:Map<FlxSprite, VideoWingPair> = new Map();
	var filterPairs:Map<ErrorHandledRuntimeShader, FilterWingPair> = new Map();
	static inline var EDGE_NONE:Int = 0;
	static inline var EDGE_PARTIAL:Int = 1;
	static inline var EDGE_SOLID:Int = 2;

	var promotedVignettes:Map<FlxSprite, Bool> = new Map();
	var vignetteGraphicCache:Map<String, Bool> = new Map();
	var artworkBitmapCache:Map<String, Bool> = new Map();
	var solidGraphicCache:Map<String, Bool> = new Map();
	var sideEdgeCache:Map<String, Int> = new Map();
	var cachedAmbientBlurs:Map<String, BitmapData> = new Map();
	var cachedStrips:Map<String, {left:FlxGraphic, right:FlxGraphic}> = new Map();
	var ignoredObjects:Map<FlxBasic, Bool> = new Map();
	var _activeSprites:Map<FlxSprite, Bool> = new Map();
	var _activeVideos:Map<FlxSprite, Bool> = new Map();
	var _centeredGameVideos:Map<FlxSprite, Bool> = new Map();
	var _expandedGameOverlays:Map<FlxSprite, Bool> = new Map();
	var gameArtPairs:Map<FlxSprite, EdgePair> = new Map();
	var ownedGameWings:Map<FlxBasic, Bool> = new Map();
	var _activeGameArt:Map<FlxSprite, Bool> = new Map();
	var camGameVideoSceneLatched:Bool = false;
	var gameCenteredByVideo:Bool = false;
	var centeredGameCamRef:FlxCamera = null;

	public function new(camHUD:FlxCamera, camEdgeHUD:FlxCamera, camOther:FlxCamera, camEdgeOther:FlxCamera, edgeGroup:FlxTypedGroup<FlxSprite>, ?ignored:Array<FlxBasic>)
	{
		this.camHUD = camHUD;
		this.camEdgeHUD = camEdgeHUD;
		this.camOther = camOther;
		this.camEdgeOther = camEdgeOther;
		this.edgeGroup = edgeGroup;
		if (ignored != null)
		{
			for (obj in ignored)
				if (obj != null) ignoredObjects.set(obj, true);
		}
	}

	public function addIgnored(obj:FlxBasic)
	{
		if (obj != null) ignoredObjects.set(obj, true);
	}

	public function sync(members:Array<FlxBasic>, ?extraMembers:Array<FlxBasic>, ?extraDefaultCams:Array<FlxCamera>)
	{
		if (members == null || !WidescreenUtil.isWide())
		{
			if (gameCenteredByVideo && centeredGameCamRef != null)
			{
				centeredGameCamRef.x = 0.0;
				gameCenteredByVideo = false;
				camGameVideoSceneLatched = false;
			}
			return;
		}

		var offsetX:Float = WidescreenUtil.getHudOffsetX();
		// overlap 2px inward under the centered 1280px HUD/Other camera + 2px outward so odd/fractional
		// window widths (e.g. 1366x705 maximized Windows) never leave a 1px vertical seam on the right edge
		var leftW:Float = offsetX > 0 ? (offsetX + 2.0) : 0.0;
		var rightX = offsetX + WidescreenUtil.BASE_WIDTH - 2.0;
		var rightW:Float = (FlxG.width - (offsetX + WidescreenUtil.BASE_WIDTH)) > 0 ? (FlxG.width - rightX + 2.0) : 0.0;
		if (leftW <= 0 && rightW <= 0)
			return;

		syncCamGameWideVideos(members, offsetX);
		syncCameraFilters(leftW, rightX, rightW);

		_activeSprites.clear();
		_activeVideos.clear();

		inline function scanList(list:Array<FlxBasic>, defaultCams:Array<FlxCamera>)
		{
			if (list == null) return;
			for (member in list)
			{
				if (member == null || !member.exists || ignoredObjects.exists(member) || ownedGameWings.exists(member))
					continue;

				#if (hxvlc || VIDEOS_ALLOWED)
				if (Std.isOfType(member, objects.VideoSprite))
				{
					var vs:objects.VideoSprite = cast member;
					if (vs.videoSprite != null && vs.videoSprite.exists)
					{
						var vcams = (vs._cameras != null && vs._cameras.length > 0) ? vs._cameras : ((defaultCams != null && defaultCams.length > 0) ? defaultCams : vs.cameras);
						syncCandidateSprite(vs.videoSprite, vcams, _activeSprites, _activeVideos, leftW, rightX, rightW);
					}
					continue;
				}
				#end

				if (!Std.isOfType(member, FlxSprite))
					continue;

				syncCandidateSprite(cast member, defaultCams, _activeSprites, _activeVideos, leftW, rightX, rightW);
			}
		}

		scanList(members, null);
		if (extraMembers != null)
			scanList(extraMembers, extraDefaultCams);

		cleanupInactiveSprites(_activeSprites);
		cleanupInactiveVideos(_activeVideos);
	}

	function syncCandidateSprite(
		spr:FlxSprite,
		parentCameras:Array<FlxCamera>,
		activeSprites:Map<FlxSprite, Bool>,
		activeVideos:Map<FlxSprite, Bool>,
		leftW:Float,
		rightX:Float,
		rightW:Float
	)
	{
		if (spr == null || !spr.exists || Std.isOfType(spr, FlxText) || Std.isOfType(spr, FlxBar) || spr.graphic == null || spr.graphic.bitmap == null)
			return;

		// check _cameras (explicit assignment) before falling back to parentCameras
		// because FlxBasic's cameras getter returns FlxCamera._defaultCameras ([camGame]) whenever _cameras == null
		var cams = (spr._cameras != null && spr._cameras.length > 0)
			? spr._cameras
			: ((parentCameras != null && parentCameras.length > 0)
				? parentCameras
				: ((spr.cameras != null && spr.cameras.length > 0) ? spr.cameras : (spr.camera != null ? [spr.camera] : null)));
		var srcCam:FlxCamera = (cams != null && cams.length > 0) ? cams[0] : null;
		var edgeCam = getMatchingEdgeCameraFromList(cams);
		if (edgeCam == null)
			return;

		#if (hxvlc || VIDEOS_ALLOWED)
		if (Std.isOfType(spr, hxvlc.flixel.FlxVideoSprite) || Std.isOfType(spr, backend.VideoSpriteManager))
		{
			if (!isVideoWingCandidate(spr))
				return;
			if (srcCam != null && Std.isOfType(srcCam, WideHudCamera) && WidescreenUtil.isWide())
				normalizeWideHudVideoSprite(spr);
			activeVideos.set(spr, true);
			var vpair = videoPairs.get(spr);
			if (vpair == null)
			{
				vpair = createVideoPair(spr, edgeCam);
				if (vpair != null)
				{
					videoPairs.set(spr, vpair);
					bringFilterWingsToFront();
				}
			}
			if (vpair != null)
				updateVideoPair(vpair, edgeCam, leftW, rightX, rightW);
			return;
		}
		#end

		if (promotedVignettes.exists(spr))
		{
			var pVisW:Float = spr.frameWidth * Math.abs(spr.scale.x);
			var pVisH:Float = spr.frameHeight * Math.abs(spr.scale.y);
			var pWideHost:Bool = (cams != null && cams.length > 0 && Std.isOfType(cams[0], WideHudCamera));
			if (spr.frameWidth > 0 && spr.frameHeight > 0 && (pVisW < FlxG.width + 4 || pVisH < FlxG.height - 2))
			{
				var newW = Math.max(pVisW, FlxG.width + 24);
				var newH = Math.max(pVisH, FlxG.height + 4);
				spr.scale.x = (newW / spr.frameWidth) * (spr.scale.x < 0 ? -1 : 1);
				spr.scale.y = (newH / spr.frameHeight) * (spr.scale.y < 0 ? -1 : 1);
				spr.centerOrigin();
				spr.updateHitbox();
				spr.y = 0.0 + spr.offset.y - spr.origin.y * (1.0 - spr.scale.y);
				var pTargetLeft:Float = (pWideHost ? -WidescreenUtil.getHudOffsetX() : 0.0) - Math.max(0.0, (spr.width - FlxG.width) * 0.5);
				spr.x = pTargetLeft + spr.offset.x - spr.origin.x * (1.0 - spr.scale.x);
			}
			else if (pWideHost)
			{
				var pCurLeft:Float = spr.x - spr.offset.x + spr.origin.x * (1.0 - spr.scale.x);
				var pWantLeft:Float = -WidescreenUtil.getHudOffsetX() - Math.max(0.0, (pVisW - FlxG.width) * 0.5);
				if (Math.abs(pCurLeft - pWantLeft) > 2.0)
					spr.x = pWantLeft + spr.offset.x - spr.origin.x * (1.0 - spr.scale.x);
			}
			return;
		}

		if (srcCam != null && Std.isOfType(srcCam, WideHudCamera) && WidescreenUtil.isWide())
			normalizeWideHudVideoSprite(spr);

		var isMultiFrame:Bool = (spr.frames != null && spr.frames.frames.length > 1);
		var bounds = getSpriteScreenBounds(spr, srcCam);
		if (!isEdgeExtendCandidate(spr, bounds))
			return;

		// transparent-center full-screen vignettes AND full-screen animated overlays
		// must stretch natively across their host camera rather than sampling static atlas border strips
		if (isVignetteOverlaySprite(spr) || (isMultiFrame && isFullscreenAnimatedOverlay(spr)))
		{
			promotedVignettes.set(spr, true);
			var isWideHost:Bool = (cams != null && cams.length > 0 && Std.isOfType(cams[0], WideHudCamera));
			if (!isWideHost)
				spr.cameras = [edgeCam];
			var prevTop:Float = spr.y - spr.offset.y + spr.origin.y * (1.0 - spr.scale.y);
			var visW:Float = (spr.frameWidth > 0) ? (spr.frameWidth * Math.abs(spr.scale.x)) : spr.width;
			var visH:Float = (spr.frameHeight > 0) ? (spr.frameHeight * Math.abs(spr.scale.y)) : spr.height;
			var targetW = Math.max(visW, FlxG.width + 24);
			var targetH = Math.max(visH, FlxG.height + 4);
			if (spr.frameWidth > 0 && visW < targetW)
				spr.scale.x = (targetW / spr.frameWidth) * (spr.scale.x < 0 ? -1 : 1);
			if (spr.frameHeight > 0 && visH < targetH)
				spr.scale.y = (targetH / spr.frameHeight) * (spr.scale.y < 0 ? -1 : 1);
			spr.centerOrigin();
			spr.updateHitbox();
			// restore true visual top/left after updateHitbox changes offset.x/offset.y
			// (Otherwise sprites that called setGraphicSize + screenCenter without updateHitbox
			var targetScreenTop:Float = (prevTop >= -16 && prevTop <= 16) ? 0.0 : prevTop;
			spr.y = targetScreenTop + spr.offset.y - spr.origin.y * (1.0 - spr.scale.y);
			var targetVisLeft:Float = (isWideHost ? -WidescreenUtil.getHudOffsetX() : 0.0) - Math.max(0.0, (spr.width - FlxG.width) * 0.5);
			spr.x = targetVisLeft + spr.offset.x - spr.origin.x * (1.0 - spr.scale.x);
			// avoid duplicate wing overlap on WideHudCamera
			return;
		}

		// never slice EdgePairs from a multi-frame spritesheet atlas bitmap: non-fullscreen animated
		// popups/prompts (e.g. "Ready? WALLOP") would smear unrelated atlas frame pixels onto screen margins
		if (isMultiFrame)
			return;

		// , otherwise ambient-art floors paint black sidebars
		var edgeKey:String = getGraphicCacheKey(spr);
		var edgeClass:Int = classifySideEdges(edgeKey, spr.graphic.bitmap, spr.graphic);
		if (edgeClass == EDGE_NONE)
			return;

		activeSprites.set(spr, true);
		var pair = pairs.get(spr);
		if (pair == null)
		{
			pair = createPair(spr, edgeCam);
			if (pair != null)
			{
				pairs.set(spr, pair);
				bringFilterWingsToFront();
			}
		}
		if (pair != null)
			updatePair(pair, edgeCam, bounds, edgeKey, edgeClass);
	}

	function cleanupInactiveSprites(activeSprites:Map<FlxSprite, Bool>)
	{
		var toRemove:Array<FlxSprite> = [];
		for (spr => pair in pairs)
		{
			if (!activeSprites.exists(spr))
			{
				pair.leftFloor.visible = false;
				pair.rightFloor.visible = false;
				pair.leftWing.visible = false;
				pair.rightWing.visible = false;
				if (!spr.exists)
					toRemove.push(spr);
			}
		}
		for (spr in toRemove)
		{
			var pair = pairs.get(spr);
			if (pair != null)
			{
				for (w in [pair.leftFloor, pair.rightFloor, pair.leftWing, pair.rightWing])
				{
					edgeGroup.remove(w, true);
					w.destroy();
				}
				pairs.remove(spr);
			}
		}
	}

	function cleanupInactiveVideos(activeVideos:Map<FlxSprite, Bool>)
	{
		var toRemove:Array<FlxSprite> = [];
		for (spr => pair in videoPairs)
		{
			if (!activeVideos.exists(spr))
			{
				pair.leftFloor.visible = false;
				pair.rightFloor.visible = false;
				pair.leftWing.visible = false;
				pair.rightWing.visible = false;
				if (!spr.exists)
					toRemove.push(spr);
			}
		}
		for (spr in toRemove)
		{
			var pair = videoPairs.get(spr);
			if (pair != null)
			{
				for (w in [pair.leftFloor, pair.rightFloor, pair.leftWing, pair.rightWing])
				{
					edgeGroup.remove(w, true);
					w.destroy();
				}
				videoPairs.remove(spr);
			}
		}
	}

	function syncCamGameWideVideos(members:Array<FlxBasic>, offsetX:Float)
	{
		if (members == null || offsetX <= 0)
			return;
		var targetGameCam:FlxCamera = (states.PlayState.instance != null && states.PlayState.instance.camGame != null)
			? states.PlayState.instance.camGame
			: FlxG.camera;
		if (targetGameCam == null || Std.isOfType(targetGameCam, WideHudCamera))
			return;

		var hasCamGameVideo = false;
		var hasCamGameBackdrop = false;
		var soloCamGameVideos:Array<FlxSprite> = [];
		var gameOverlayCandidates:Array<FlxSprite> = [];

		for (m in members)
		{
			if (m == null || !m.exists || ignoredObjects.exists(m) || ownedGameWings.exists(m) || !Std.isOfType(m, FlxSprite))
				continue;
			var s:FlxSprite = cast m;
			var scams = (s._cameras != null && s._cameras.length > 0)
				? s._cameras
				: (s.cameras != null && s.cameras.length > 0 ? s.cameras : (s.camera != null ? [s.camera] : null));
			var sc:FlxCamera = (scams != null && scams.length > 0) ? scams[0] : targetGameCam;
			if (sc != targetGameCam || s.scrollFactor.x != 0 || s.scrollFactor.y != 0)
				continue;

			var sw = Math.max(s.width, s.frameWidth * Math.abs(s.scale.x));
			var sh = Math.max(s.height, s.frameHeight * Math.abs(s.scale.y));

			#if (hxvlc || VIDEOS_ALLOWED)
			if (Std.isOfType(s, hxvlc.flixel.FlxVideoSprite))
			{
				if (s.visible && (sw <= WidescreenUtil.BASE_WIDTH + 16 || s.frameWidth <= 1) && ((s.x >= -16 && s.x <= 16) || _centeredGameVideos.exists(s)))
				{
					hasCamGameVideo = true;
					soloCamGameVideos.push(s);
				}
				continue;
			}
			#end

			if (!Std.isOfType(s, FlxText) && !Std.isOfType(s, FlxBar))
			{
				if (s.visible && sw >= 1200 && sw <= WidescreenUtil.BASE_WIDTH + 16 && sh >= 680 && s.x >= -16 && s.x <= 16)
					hasCamGameBackdrop = true;
				if (!Std.isOfType(s, flixel.addons.display.FlxBackdrop) && !Std.isOfType(s, backend.VSliceModCompat.VSliceSprite))
					gameOverlayCandidates.push(s);
			}
		}

		// FMV / 1280x720 scenes on camGame (e.g. chimera) pair a FlxVideoSprite with 1280x720 scrollFactor(0,0)
		// backdrops & overlays; shifting camGame.x centers the entire 1280x720 scene in 20:9
		if (hasCamGameVideo && hasCamGameBackdrop)
			camGameVideoSceneLatched = true;

		if (camGameVideoSceneLatched && (hasCamGameVideo || hasCamGameBackdrop))
		{
			targetGameCam.x = offsetX;
			centeredGameCamRef = targetGameCam;
			gameCenteredByVideo = true;
			for (v in soloCamGameVideos)
			{
				if (_centeredGameVideos.exists(v))
				{
					v.x = 0.0;
					_centeredGameVideos.remove(v);
				}
			}
			_activeGameArt.clear();
			cleanupInactiveGameArt(_activeGameArt);
			return;
		}

		camGameVideoSceneLatched = false;
		if (gameCenteredByVideo)
		{
			targetGameCam.x = 0.0;
			gameCenteredByVideo = false;
		}

		// standalone 1280x720 FlxVideoSprite over a scrolling 20:9 stage: center only the video sprite
		for (v in soloCamGameVideos)
		{
			if (v.frameWidth > 1)
			{
				var vw = Math.max(v.width, v.frameWidth * Math.abs(v.scale.x));
				if (vw <= WidescreenUtil.BASE_WIDTH + 16)
				{
					v.x = (FlxG.width - vw) * 0.5;
					_centeredGameVideos.set(v, true);
				}
			}
		}

		// general 16:9 fixed camGame overlays/backdrops on ultrawide viewports (Psych, V-Slice, and CNE):
		// - uniform solid covers and transparent-center vignettes stretch cleanly across full width
		// - non-solid 16:9 artwork centers horizontally and receives z-ordered blurred ambient side wings
		_activeGameArt.clear();
		var ps:flixel.FlxState = states.PlayState.instance;
		var cz:Float = (targetGameCam.zoom > 0.25 && targetGameCam.zoom < 1.0) ? targetGameCam.zoom : 1.0;
		var halfSpanX:Float = (FlxG.width * 0.5 + 2.0) / cz;
		var wantFullLeft:Float = FlxG.width * 0.5 - halfSpanX;
		var wantFullW:Float = halfSpanX * 2.0;
		var halfSpanY:Float = (FlxG.height * 0.5 + 2.0) / cz;
		var wantFullTop:Float = FlxG.height * 0.5 - halfSpanY;
		var wantFullH:Float = halfSpanY * 2.0;

		for (s in gameOverlayCandidates)
		{
			if (!s.visible || s.alpha <= 0.005 || s.graphic == null || s.graphic.bitmap == null || s.frameWidth <= 0 || s.frameHeight <= 0)
				continue;
			if (s.frames != null && s.frames.frames.length > 1)
				continue;

			var visW:Float = s.frameWidth * Math.abs(s.scale.x);
			var visH:Float = s.frameHeight * Math.abs(s.scale.y);
			var visLeft:Float = s.x - s.offset.x + s.origin.x * (1.0 - s.scale.x);
			var visTop:Float = s.y - s.offset.y + s.origin.y * (1.0 - s.scale.y);
			var isTrackedArt:Bool = gameArtPairs.exists(s);
			var isExpanded:Bool = _expandedGameOverlays.exists(s);

			if (!isExpanded)
			{
				if (visW < 1200 || visW > WidescreenUtil.BASE_WIDTH + 16 || visH < 680 || visTop < -24 || visTop > 24)
					continue;
				var nearLeft:Bool = (visLeft >= -16 && visLeft <= 16);
				var nearCenter:Bool = (Math.abs(visLeft - offsetX) <= 24);
				if (!nearLeft && !nearCenter && !isTrackedArt)
					continue;
			}
			else if (visH < 680 || visTop < -halfSpanY - 24 || visTop > 24)
			{
				continue;
			}

			if (isUniformSolidGraphic(s))
			{
				if (visLeft > wantFullLeft + 1.0 || (visLeft + visW) < (wantFullLeft + wantFullW - 1.0))
				{
					var nsx:Float = wantFullW / s.frameWidth;
					if (s.scale.x < 0) nsx = -nsx;
					s.scale.x = nsx;
					s.x = wantFullLeft + s.offset.x - s.origin.x * (1.0 - s.scale.x);
					s.width = Math.abs(s.scale.x) * s.frameWidth;
				}
				if (cz < 1.0 && (visTop > wantFullTop + 1.0 || (visTop + visH) < (wantFullTop + wantFullH - 1.0)))
				{
					var nsy:Float = wantFullH / s.frameHeight;
					if (s.scale.y < 0) nsy = -nsy;
					s.scale.y = nsy;
					s.y = wantFullTop + s.offset.y - s.origin.y * (1.0 - s.scale.y);
					s.height = Math.abs(s.scale.y) * s.frameHeight;
				}
				_expandedGameOverlays.set(s, true);
				continue;
			}

			if (isVignetteOverlaySprite(s))
			{
				if (visLeft > wantFullLeft + 1.0 || (visLeft + visW) < (wantFullLeft + wantFullW - 1.0))
				{
					var vsx:Float = wantFullW / s.frameWidth;
					if (s.scale.x < 0) vsx = -vsx;
					s.scale.x = vsx;
					s.x = wantFullLeft + s.offset.x - s.origin.x * (1.0 - s.scale.x);
					s.width = Math.abs(s.scale.x) * s.frameWidth;
				}
				_expandedGameOverlays.set(s, true);
				continue;
			}

			var edgeKey:String = getGraphicCacheKey(s);
			var edgeClass:Int = classifySideEdges(edgeKey, s.graphic.bitmap, s.graphic);
			if (edgeClass == EDGE_NONE)
				continue;

			if (visLeft >= -16 && visLeft <= 16 && Math.abs(visLeft - offsetX) > 1.0)
			{
				s.x += (offsetX - visLeft);
				visLeft = offsetX;
			}

			var pair:EdgePair = gameArtPairs.get(s);
			if (pair == null && ps != null)
			{
				var insertIdx:Int = ps.members.indexOf(s);
				if (insertIdx < 0)
					continue;
				pair = createGameArtPair(ps, insertIdx, s, targetGameCam);
				if (pair != null)
					gameArtPairs.set(s, pair);
			}
			if (pair != null)
			{
				_activeGameArt.set(s, true);
				updateGameArtPair(pair, targetGameCam, visLeft, visTop, visW, visH, edgeKey, edgeClass);
			}
		}

		cleanupInactiveGameArt(_activeGameArt);
	}

	var _activeShadersScratch:Map<ErrorHandledRuntimeShader, Bool> = new Map();
	var _hudCloneToSrcScratch:Map<ErrorHandledRuntimeShader, ErrorHandledRuntimeShader> = new Map();
	var _camGameShadersScratch:Map<ErrorHandledRuntimeShader, Bool> = new Map();
	var _camConfigsScratch:Array<{cam:FlxCamera, edge:FlxCamera}> = [{cam: null, edge: null}, {cam: null, edge: null}];
	var wideOverlayPairs:Map<FlxSprite, {
		src:FlxSprite,
		edgeCam:FlxCamera,
		leftWing:FlxSprite,
		rightWing:FlxSprite,
		leftClip:flixel.math.FlxRect,
		rightClip:flixel.math.FlxRect,
		leftFrame:flixel.graphics.frames.FlxFrame,
		rightFrame:flixel.graphics.frames.FlxFrame
	}> = new Map();

	function syncCameraFilters(leftW:Float, rightX:Float, rightW:Float)
	{
		syncWideOverlayPairs(leftW, rightX, rightW);
		var hasPairs = false;
		for (_ in filterPairs) { hasPairs = true; break; }
		var hasHudF:Bool = (camHUD != null && camHUD.filters != null && camHUD.filters.length > 0 && !Std.isOfType(camHUD, WideHudCamera));
		var hasOtherF:Bool = (camOther != null && camOther.filters != null && camOther.filters.length > 0 && !Std.isOfType(camOther, WideHudCamera));
		if (!hasPairs && !hasHudF && !hasOtherF)
			return;

		var activeShaders = _activeShadersScratch;
		activeShaders.clear();
		var hudCloneToSrc = _hudCloneToSrcScratch;
		hudCloneToSrc.clear();
		for (src => fp in filterPairs)
		{
			if (fp.hudClone != null)
				hudCloneToSrc.set(fp.hudClone, src);
		}

		var camGameShaders = _camGameShadersScratch;
		camGameShaders.clear();
		if (FlxG.camera != null && FlxG.camera.filters != null)
		{
			for (gf in FlxG.camera.filters)
			{
				if (gf != null && Std.isOfType(gf, ShaderFilter))
				{
					var gsf:ShaderFilter = cast gf;
					if (gsf.shader != null && Std.isOfType(gsf.shader, ErrorHandledRuntimeShader))
						camGameShaders.set(cast gsf.shader, true);
				}
			}
		}

		var pad:Float = 64;
		var hudX0 = leftW / FlxG.width;
		var hudX1 = rightX / FlxG.width;

		var camConfigs = _camConfigsScratch;
		camConfigs[0].cam = camHUD;
		camConfigs[0].edge = camEdgeHUD;
		camConfigs[1].cam = camOther;
		camConfigs[1].edge = camEdgeOther;

		for (cfg in camConfigs)
		{
			if (cfg.cam == null || cfg.edge == null || cfg.cam.filters == null || cfg.cam.filters.length == 0 || Std.isOfType(cfg.cam, WideHudCamera))
				continue;

			for (filter in cfg.cam.filters)
			{
				if (filter == null || !Std.isOfType(filter, ShaderFilter))
					continue;
				var sf:ShaderFilter = cast filter;
				if (sf.shader == null || !Std.isOfType(sf.shader, ErrorHandledRuntimeShader))
					continue;
				var attachedShader:ErrorHandledRuntimeShader = cast sf.shader;
				var srcShader:ErrorHandledRuntimeShader = hudCloneToSrc.exists(attachedShader)
					? hudCloneToSrc.get(attachedShader)
					: attachedShader;
				if (!srcShader.isWideOverlayShader)
					continue;

				activeShaders.set(srcShader, true);

				var fp = filterPairs.get(srcShader);
				if (fp == null)
				{
					fp = createFilterPair(srcShader, cfg.edge);
					if (fp != null)
						filterPairs.set(srcShader, fp);
				}
				if (fp != null && srcShader != null && srcShader.isWideOverlayShader)
				{
					// if the exact same shader instance is also attached to fullscreen camGame
					// give camHUD/camOther a dedicated clone so camGame keeps [0, 1] while camHUD uses [hudX0, hudX1]
					var sharedWithGame:Bool = camGameShaders.exists(srcShader);
					if (sharedWithGame && sf.shader == srcShader)
					{
						if (fp.hudClone == null)
							fp.hudClone = srcShader.cloneForWideWing();
						sf.shader = fp.hudClone;
					}
					if (sf.shader == fp.hudClone && fp.hudClone != null)
					{
						fp.hudClone.syncUniformsFrom(srcShader);
						try fp.hudClone.setFloatArray('_uWideX', [hudX0, hudX1]) catch (_:Dynamic) {}
						try srcShader.setFloatArray('_uWideX', [0.0, 1.0]) catch (_:Dynamic) {}
					}
					else
					{
						try srcShader.setFloatArray('_uWideX', [hudX0, hudX1]) catch (_:Dynamic) {}
					}

					if (fp.targetEdgeCam != cfg.edge)
					{
						fp.targetEdgeCam = cfg.edge;
						fp.leftWing.cameras = [cfg.edge];
						fp.rightWing.cameras = [cfg.edge];
					}
					var vis = cfg.cam.visible && cfg.cam.alpha > 0.001;
					fp.leftWing.visible = vis && leftW > 0;
					fp.rightWing.visible = vis && rightW > 0;

					if (fp.leftWing.visible)
					{
						placeStretchedSprite(fp.leftWing, -pad, 0, leftW + pad, FlxG.height);
						fp.leftShader.syncUniformsFrom(srcShader);
						try fp.leftShader.setFloatArray('_uWideX', [-pad / FlxG.width, hudX0]) catch (_:Dynamic) {}
					}
					if (fp.rightWing.visible)
					{
						placeStretchedSprite(fp.rightWing, rightX, 0, rightW + pad, FlxG.height);
						fp.rightShader.syncUniformsFrom(srcShader);
						try fp.rightShader.setFloatArray('_uWideX', [hudX1, (FlxG.width + pad) / FlxG.width]) catch (_:Dynamic) {}
					}
				}
			}
		}

		var staleShaders:Array<ErrorHandledRuntimeShader> = [];
		for (s => fp in filterPairs)
		{
			if (!activeShaders.exists(s))
			{
				fp.leftWing.visible = false;
				fp.rightWing.visible = false;
				staleShaders.push(s);
			}
		}
		for (s in staleShaders)
		{
			var fp = filterPairs.get(s);
			if (fp != null)
			{
				edgeGroup.remove(fp.leftWing, true);
				edgeGroup.remove(fp.rightWing, true);
				fp.leftWing.destroy();
				fp.rightWing.destroy();
				filterPairs.remove(s);
			}
		}
	}

	static inline function placeStretchedSprite(spr:FlxSprite, x:Float, y:Float, w:Float, h:Float)
	{
		spr.setPosition(x, y);
		if (spr.frameWidth > 0 && spr.frameHeight > 0)
		{
			spr.scale.set(w / spr.frameWidth, h / spr.frameHeight);
			spr.centerOrigin();
			spr.updateHitbox();
		}
	}

	function ensureWideOverlayPair(spr:FlxSprite, edgeCam:FlxCamera)
	{
		if (spr == null || edgeCam == null)
			return;
		if (wideOverlayPairs.exists(spr))
		{
			var existing = wideOverlayPairs.get(spr);
			if (existing != null && existing.edgeCam != edgeCam)
			{
				existing.edgeCam = edgeCam;
				existing.leftWing.cameras = [edgeCam];
				existing.rightWing.cameras = [edgeCam];
			}
			return;
		}
		var lw = new FlxSprite();
		var rw = new FlxSprite();
		lw.scrollFactor.set();
		rw.scrollFactor.set();
		lw.origin.set(0, 0);
		rw.origin.set(0, 0);
		lw.cameras = [edgeCam];
		rw.cameras = [edgeCam];
		lw.visible = false;
		rw.visible = false;
		edgeGroup.add(lw);
		edgeGroup.add(rw);
		wideOverlayPairs.set(spr, {
			src: spr,
			edgeCam: edgeCam,
			leftWing: lw,
			rightWing: rw,
			leftClip: flixel.math.FlxRect.get(0, 0, 1, 1),
			rightClip: flixel.math.FlxRect.get(0, 0, 1, 1),
			leftFrame: null,
			rightFrame: null
		});
	}

	function syncWideOverlayPairs(leftW:Float, rightX:Float, rightW:Float)
	{
		var stale:Array<FlxSprite> = null;
		for (spr => pair in wideOverlayPairs)
		{
			if (spr == null || !spr.exists || !spr.alive || spr.graphic == null || spr.cameras == null || spr.cameras.length == 0 || !WidescreenUtil.isWide())
			{
				if (stale == null) stale = [];
				stale.push(spr);
				continue;
			}
			var srcCam = spr.cameras[0];
			var edgeCam = getMatchingEdgeCameraFromList(spr.cameras);
			if (edgeCam == null || spr.frame == null || !Std.isOfType(srcCam, WideHudCamera))
			{
				pair.leftWing.visible = false;
				pair.rightWing.visible = false;
				continue;
			}
			if (pair.edgeCam != edgeCam)
			{
				pair.edgeCam = edgeCam;
				pair.leftWing.cameras = [edgeCam];
				pair.rightWing.cameras = [edgeCam];
			}

			var vis = spr.visible && spr.alpha > 0.001 && srcCam.visible && srcCam.alpha > 0.001;
			if (!vis)
			{
				pair.leftWing.visible = false;
				pair.rightWing.visible = false;
				continue;
			}

			var bounds = getSpriteScreenBounds(spr, srcCam);
			var fw = Math.max(1.0, spr.frameWidth);
			var fh = Math.max(1.0, spr.frameHeight);
			if (bounds.width <= 1.0 || bounds.height <= 1.0)
			{
				pair.leftWing.visible = false;
				pair.rightWing.visible = false;
				continue;
			}

			var sy = bounds.height / fh;
			var fullSx = bounds.width / fw;
			for (wing in [pair.leftWing, pair.rightWing])
			{
				wing.alpha = spr.alpha;
				wing.color = spr.color;
				wing.blend = spr.blend;
				wing.antialiasing = spr.antialiasing;
				wing.flipX = spr.flipX;
				wing.flipY = spr.flipY;
				wing.offset.set(0, 0);
				wing.origin.set(0, 0);
			}

			var isUnrotated = (spr.frame.angle == flixel.graphics.frames.FlxFrame.FlxFrameAngle.ANGLE_0);
			if (isUnrotated)
			{
				if (leftW > 0.5)
				{
					var lx0 = Std.int(Math.max(0, Math.floor((0.0 - bounds.left) / fullSx)));
					var lx1 = Std.int(Math.min(fw, Math.ceil((leftW - bounds.left) / fullSx)));
					var lcw = Std.int(Math.max(1, lx1 - lx0));
					pair.leftClip.set(lx0, 0, lcw, fh);
					pair.leftFrame = spr.frame.clipTo(pair.leftClip, pair.leftFrame);
					if (pair.leftFrame.type != flixel.graphics.frames.FlxFrame.FlxFrameType.EMPTY && pair.leftFrame.frame != null && pair.leftFrame.frame.width > 0)
					{
						pair.leftFrame.offset.x = 0;
						pair.leftWing.frame = pair.leftFrame;
						pair.leftWing.setPosition(0, bounds.top);
						pair.leftWing.scale.set(leftW / pair.leftFrame.frame.width, sy);
						pair.leftWing.width = leftW;
						pair.leftWing.height = bounds.height;
						pair.leftWing.visible = true;
					}
					else
						pair.leftWing.visible = false;
				}
				else
					pair.leftWing.visible = false;

				if (rightW > 0.5)
				{
					var rx0 = Std.int(Math.max(0, Math.min(fw - 1, Math.floor((rightX - bounds.left) / fullSx))));
					var rx1 = Std.int(Math.min(fw, Math.ceil((FlxG.width - bounds.left) / fullSx)));
					var rcw = Std.int(Math.max(1, rx1 - rx0));
					pair.rightClip.set(rx0, 0, rcw, fh);
					pair.rightFrame = spr.frame.clipTo(pair.rightClip, pair.rightFrame);
					if (pair.rightFrame.type != flixel.graphics.frames.FlxFrame.FlxFrameType.EMPTY && pair.rightFrame.frame != null && pair.rightFrame.frame.width > 0)
					{
						pair.rightFrame.offset.x = 0;
						pair.rightWing.frame = pair.rightFrame;
						pair.rightWing.setPosition(rightX, bounds.top);
						pair.rightWing.scale.set(rightW / pair.rightFrame.frame.width, sy);
						pair.rightWing.width = rightW;
						pair.rightWing.height = bounds.height;
						pair.rightWing.visible = true;
					}
					else
						pair.rightWing.visible = false;
				}
				else
					pair.rightWing.visible = false;
			}
			else
			{
				pair.leftWing.frame = spr.frame;
				pair.rightWing.frame = spr.frame;
				placeStretchedSprite(pair.leftWing, 0, bounds.top, leftW, bounds.height);
				placeStretchedSprite(pair.rightWing, rightX, bounds.top, rightW, bounds.height);
				pair.leftWing.visible = (leftW > 0.5);
				pair.rightWing.visible = (rightW > 0.5);
			}
		}
		if (stale != null)
		{
			for (s in stale)
			{
				var pair = wideOverlayPairs.get(s);
				if (pair != null)
				{
					edgeGroup.remove(pair.leftWing, true);
					edgeGroup.remove(pair.rightWing, true);
					pair.leftWing.destroy();
					pair.rightWing.destroy();
					flixel.util.FlxDestroyUtil.put(pair.leftClip);
					flixel.util.FlxDestroyUtil.put(pair.rightClip);
					if (pair.leftFrame != null) pair.leftFrame.destroy();
					if (pair.rightFrame != null) pair.rightFrame.destroy();
					wideOverlayPairs.remove(s);
				}
			}
		}
	}

	function bringFilterWingsToFront()
	{
		for (_ => fp in filterPairs)
		{
			if (fp == null) continue;
			edgeGroup.remove(fp.leftWing, true);
			edgeGroup.remove(fp.rightWing, true);
			edgeGroup.add(fp.leftWing);
			edgeGroup.add(fp.rightWing);
		}
	}

	function createFilterPair(srcShader:ErrorHandledRuntimeShader, edgeCam:FlxCamera):FilterWingPair
	{
		try
		{
			var ls = srcShader.cloneForWideWing();
			var rs = srcShader.cloneForWideWing();
			var lw = new FlxSprite().makeGraphic(16, 1, 0x00000000, true);
			var rw = new FlxSprite().makeGraphic(16, 1, 0x00000000, true);
			lw.scrollFactor.set();
			rw.scrollFactor.set();
			lw.cameras = [edgeCam];
			rw.cameras = [edgeCam];
			lw.shader = ls;
			rw.shader = rs;
			edgeGroup.add(lw);
			edgeGroup.add(rw);
			return {
				srcShader: srcShader,
				targetEdgeCam: edgeCam,
				hudClone: null,
				leftWing: lw,
				rightWing: rw,
				leftShader: ls,
				rightShader: rs
			};
		}
		catch (_:Dynamic)
		{
			return null;
		}
	}

	inline function getMatchingEdgeCamera(spr:FlxSprite):FlxCamera
	{
		return getMatchingEdgeCameraFromList(spr.cameras);
	}

	inline function getMatchingEdgeCameraFromList(cams:Array<FlxCamera>):FlxCamera
	{
		if (cams == null || cams.length == 0)
			return null;
		var c = cams[0];
		if (c == camHUD && camEdgeHUD != null) return camEdgeHUD;
		if (c == camOther && camEdgeOther != null) return camEdgeOther;
		return null;
	}

	inline function isVideoWingCandidate(spr:FlxSprite):Bool
	{
		var w = Math.max(spr.width, spr.frameWidth * Math.abs(spr.scale.x));
		var h = Math.max(spr.height, spr.frameHeight * Math.abs(spr.scale.y));
		return w >= 480 && h >= 270;
	}

	function normalizeWideHudVideoSprite(spr:FlxSprite)
	{
		if (spr == null || spr.frameWidth <= 0 || spr.frameHeight <= 0)
			return;
		var curW = Math.max(spr.width, spr.frameWidth * Math.abs(spr.scale.x));
		var curH = Math.max(spr.height, spr.frameHeight * Math.abs(spr.scale.y));
		if (curW >= FlxG.width - 12 && curW > WidescreenUtil.BASE_WIDTH + 10
			&& curH >= WidescreenUtil.BASE_HEIGHT - 40 && curH <= WidescreenUtil.BASE_HEIGHT + 40
			&& spr.x >= -12 && spr.x <= 12)
		{
			spr.setGraphicSize(WidescreenUtil.BASE_WIDTH, WidescreenUtil.BASE_HEIGHT);
			spr.updateHitbox();
			spr.setPosition(0, 0);
			return;
		}
		if (curW >= 480 && curW <= WidescreenUtil.BASE_WIDTH + 10)
		{
			var wrongCenterX = (FlxG.width - curW) * 0.5;
			var rightCenterX = (WidescreenUtil.BASE_WIDTH - curW) * 0.5;
			if (Math.abs(wrongCenterX - rightCenterX) > 8 && Math.abs(spr.x - wrongCenterX) <= 6)
				spr.x = rightCenterX;
		}
	}

	function isVignetteOverlaySprite(spr:FlxSprite):Bool
	{
		var w = Math.max(spr.width, spr.frameWidth * Math.abs(spr.scale.x));
		var h = Math.max(spr.height, spr.frameHeight * Math.abs(spr.scale.y));
		if (w < 1100 || h < 580 || spr.graphic == null || spr.graphic.bitmap == null)
			return false;
		var rx = 0;
		var ry = 0;
		var rw:Int = spr.graphic.bitmap.width;
		var rh:Int = spr.graphic.bitmap.height;
		if (spr.frame != null && spr.frame.frame != null && spr.frame.frame.width > 4 && spr.frame.frame.height > 4)
		{
			rx = Std.int(Math.max(0, spr.frame.frame.x));
			ry = Std.int(Math.max(0, spr.frame.frame.y));
			rw = Std.int(Math.min(spr.graphic.bitmap.width - rx, spr.frame.frame.width));
			rh = Std.int(Math.min(spr.graphic.bitmap.height - ry, spr.frame.frame.height));
		}
		var key = (spr.graphic.key != null ? spr.graphic.key : '') + '@' + rx + ',' + ry + ':' + rw + 'x' + rh;
		if (vignetteGraphicCache.exists(key))
			return vignetteGraphicCache.get(key);

		var bmp = spr.graphic.bitmap;
		var ownedBmp = false;
		if (bmp == null || bmp.image == null || bmp.image.data == null)
		{
			var resolved = objects.VSliceSustainTrail.resolveReadableBitmap(spr.graphic);
			bmp = resolved.bmp;
			ownedBmp = resolved.owned;
		}
		if (bmp == null || bmp.image == null || bmp.image.data == null)
			return false;
		var isVig = false;
		try
		{
			var transparentCount = 0;
			var sampleXs:Array<Float> = [0.50, 0.35, 0.65, 0.50, 0.50];
			var sampleYs:Array<Float> = [0.50, 0.50, 0.50, 0.35, 0.65];
			for (i in 0...5)
			{
				var sx:Int = rx + Std.int(rw * sampleXs[i]);
				var sy:Int = ry + Std.int(rh * sampleYs[i]);
				var sa:Int = (bmp.getPixel32(sx, sy) >>> 24) & 0xFF;
				if (sa < 48)
					transparentCount++;
			}
			if (transparentCount >= 4)
			{
				var tlPx:Int = bmp.getPixel32(rx, ry);
				var trPx:Int = bmp.getPixel32(rx + rw - 1, ry);
				var blPx:Int = bmp.getPixel32(rx, ry + rh - 1);
				var brPx:Int = bmp.getPixel32(rx + rw - 1, ry + rh - 1);
				var tlA:Int = (tlPx >>> 24) & 0xFF;
				var trA:Int = (trPx >>> 24) & 0xFF;
				var blA:Int = (blPx >>> 24) & 0xFF;
				var brA:Int = (brPx >>> 24) & 0xFF;
				if (tlA > 64 && trA > 64 && blA > 64 && brA > 64)
				{
					// bright fully opaque framed hardware/UI bezels (e.g. death toll's nintendo DS shell)
					// must not be stretched horizontally; route them to blurred ambient side wings instead
					var minCornerA = Std.int(Math.min(Math.min(tlA, trA), Math.min(blA, brA)));
					var avgLuma = 0.0;
					for (px in [tlPx, trPx, blPx, brPx])
					{
						var r:Int = (px >> 16) & 0xFF;
						var g:Int = (px >> 8) & 0xFF;
						var b:Int = px & 0xFF;
						avgLuma += (r * 0.299 + g * 0.587 + b * 0.114);
					}
					avgLuma *= 0.25;
					var isOpaqueFramedBezel = (minCornerA >= 245 && avgLuma > 55.0);
					if (!isOpaqueFramedBezel)
						isVig = true;
				}
			}
		}
		catch (_:Dynamic) {}
		if (ownedBmp && bmp != null)
			try { bmp.dispose(); } catch (_:Dynamic) {}

		vignetteGraphicCache.set(key, isVig);
		return isVig;
	}

	inline function isFullscreenAnimatedOverlay(spr:FlxSprite):Bool
	{
		var sx = Math.abs(spr.scale.x);
		var sy = Math.abs(spr.scale.y);
		var fw:Float = (spr.frame != null && spr.frame.frame != null && spr.frame.frame.width > 0) ? spr.frame.frame.width : spr.frameWidth;
		var fh:Float = (spr.frame != null && spr.frame.frame != null && spr.frame.frame.height > 0) ? spr.frame.frame.height : spr.frameHeight;
		var visW:Float = fw * sx;
		var visH:Float = fh * sy;
		if (visW < 1100 || visH < 600)
			return false;
		var leftEdge:Float = spr.x - spr.offset.x + spr.origin.x * (1.0 - spr.scale.x) + (spr.frame != null ? spr.frame.offset.x * sx : 0);
		var topEdge:Float = spr.y - spr.offset.y + spr.origin.y * (1.0 - spr.scale.y) + (spr.frame != null ? spr.frame.offset.y * sy : 0);
		return leftEdge <= 140 && (leftEdge + visW) >= (WidescreenUtil.BASE_WIDTH - 140)
			&& topEdge <= 100 && (topEdge + visH) >= (WidescreenUtil.BASE_HEIGHT - 100);
	}

	inline function getSpriteScreenBounds(spr:FlxSprite, srcCam:FlxCamera):{left:Float, top:Float, width:Float, height:Float}
	{
		var w = Math.max(spr.width, spr.frameWidth * Math.abs(spr.scale.x));
		var h = Math.max(spr.height, spr.frameHeight * Math.abs(spr.scale.y));
		var leftEdge:Float = spr.x - spr.offset.x + spr.origin.x * (1.0 - spr.scale.x);
		var topEdge:Float = spr.y - spr.offset.y + spr.origin.y * (1.0 - spr.scale.y);
		var camZoom:Float = (srcCam != null && srcCam.zoom > 0.01) ? srcCam.zoom : 1.0;
		var camW:Float = (srcCam != null && srcCam.width > 0) ? srcCam.width : WidescreenUtil.BASE_WIDTH;
		var camH:Float = (srcCam != null && srcCam.height > 0) ? srcCam.height : WidescreenUtil.BASE_HEIGHT;
		var isWideHud:Bool = (srcCam != null && Std.isOfType(srcCam, WideHudCamera));
		var hudOff:Float = isWideHud ? WidescreenUtil.getHudOffsetX() : 0.0;
		var camScrollX:Float = (srcCam != null && srcCam.scroll != null) ? srcCam.scroll.x * spr.scrollFactor.x : 0.0;
		var camScrollY:Float = (srcCam != null && srcCam.scroll != null) ? srcCam.scroll.y * spr.scrollFactor.y : 0.0;
		var camCenterWorldX = camScrollX + camW * 0.5;
		var camCenterWorldY = camScrollY + camH * 0.5;
		var camCenterScreenX:Float = hudOff + (srcCam != null ? srcCam.x : 0.0) + camW * 0.5;
		var camCenterScreenY:Float = (srcCam != null ? srcCam.y : 0.0) + camH * 0.5;

		return {
			left: camCenterScreenX + (leftEdge - camCenterWorldX) * camZoom,
			top: camCenterScreenY + (topEdge - camCenterWorldY) * camZoom,
			width: w * camZoom,
			height: h * camZoom
		};
	}

	inline function isEdgeExtendCandidate(spr:FlxSprite, bounds:{left:Float, top:Float, width:Float, height:Float}):Bool
	{
		var w:Float = bounds.width;
		var h:Float = bounds.height;
		if (w < 960)
			return false;
		var isWideCamHost:Bool = (spr.cameras != null && spr.cameras.length > 0 && Std.isOfType(spr.cameras[0], WideHudCamera));
		if (Std.isOfType(spr, backend.VSliceModCompat.VSliceSprite) && w >= FlxG.width - 2 && !isWideCamHost)
			return false;
		var hudOff:Float = WidescreenUtil.getHudOffsetX();
		var relLeft:Float = bounds.left - hudOff;
		var relRight:Float = relLeft + w;
		var topEdge:Float = bounds.top;
		// fullscreen overlays/vignettes/fades OR horizontal top/bottom cinematic bars
		if (h >= 420)
			return relLeft <= 200 && relRight >= (WidescreenUtil.BASE_WIDTH - 200);
		if (h >= 8 && relLeft <= 100 && relRight >= (WidescreenUtil.BASE_WIDTH - 100))
			return topEdge <= 40 || (topEdge + h) >= (WidescreenUtil.BASE_HEIGHT - 40);
		return false;
	}

	function createVideoPair(spr:FlxSprite, edgeCam:FlxCamera):VideoWingPair
	{
		var lf = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		var rf = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		var lw = new FlxSprite();
		var rw = new FlxSprite();
		var ls = new AmbientGlassShader();
		var rs = new AmbientGlassShader();

		for (s in [lf, rf, lw, rw])
		{
			s.scrollFactor.set();
			s.cameras = [edgeCam];
			edgeGroup.add(s);
		}
		lw.shader = ls;
		rw.shader = rs;
		return {
			src: spr,
			targetEdgeCam: edgeCam,
			leftFloor: lf,
			rightFloor: rf,
			leftWing: lw,
			rightWing: rw,
			leftShader: ls,
			rightShader: rs,
			lastGraphic: null
		};
	}

	function updateVideoPair(pair:VideoWingPair, edgeCam:FlxCamera, leftW:Float, rightX:Float, rightW:Float)
	{
		var src = pair.src;
		if (!src.visible || src.alpha <= 0.001 || src.graphic == null || src.graphic.width <= 0 || src.graphic.height <= 0)
		{
			pair.leftFloor.visible = false;
			pair.rightFloor.visible = false;
			pair.leftWing.visible = false;
			pair.rightWing.visible = false;
			return;
		}

		if (pair.targetEdgeCam != edgeCam)
		{
			pair.targetEdgeCam = edgeCam;
			for (s in [pair.leftFloor, pair.rightFloor, pair.leftWing, pair.rightWing])
				s.cameras = [edgeCam];
		}

		if (pair.lastGraphic != src.graphic)
		{
			pair.leftWing.loadGraphic(src.graphic);
			pair.rightWing.loadGraphic(src.graphic);
			pair.leftWing.shader = pair.leftShader;
			pair.rightWing.shader = pair.rightShader;
			pair.lastGraphic = src.graphic;
		}

		var pad:Float = 64;
		var marginFrac = leftW / FlxG.width;
		var vw:Float = src.graphic.width;
		var vh:Float = src.graphic.height;

		if (leftW > 0 && pair.leftWing.frameWidth > 0 && pair.leftWing.frameHeight > 0)
		{
			pair.leftFloor.visible = true;
			placeStretchedSprite(pair.leftFloor, -pad, -pad, leftW + pad, FlxG.height + pad * 2);
			pair.leftFloor.alpha = src.alpha;

			pair.leftWing.visible = true;
			placeStretchedSprite(pair.leftWing, -pad, 0, leftW + pad, FlxG.height);
			pair.leftWing.alpha = src.alpha;
			pair.leftWing.antialiasing = true;
			WidescreenUtil.applyCoverShaderParams(pair.leftShader, vw, vh, 0.0, marginFrac, 0.062, 1.46, 0.62);
		}
		else
		{
			pair.leftFloor.visible = false;
			pair.leftWing.visible = false;
		}

		if (rightW > 0 && pair.rightWing.frameWidth > 0 && pair.rightWing.frameHeight > 0)
		{
			pair.rightFloor.visible = true;
			placeStretchedSprite(pair.rightFloor, rightX, -pad, rightW + pad, FlxG.height + pad * 2);
			pair.rightFloor.alpha = src.alpha;

			pair.rightWing.visible = true;
			placeStretchedSprite(pair.rightWing, rightX, 0, rightW + pad, FlxG.height);
			pair.rightWing.alpha = src.alpha;
			pair.rightWing.antialiasing = true;
			WidescreenUtil.applyCoverShaderParams(pair.rightShader, vw, vh, 1.0 - marginFrac, 1.0, 0.062, 1.46, 0.62);
		}
		else
		{
			pair.rightFloor.visible = false;
			pair.rightWing.visible = false;
		}
	}

	static function ensureEdgeCamBefore(edgeCam:FlxCamera, hostCam:FlxCamera)
	{
		if (edgeCam == null || hostCam == null || FlxG.cameras == null || FlxG.cameras.list == null)
			return;
		var list = FlxG.cameras.list;
		var edgeIdx:Int = list.indexOf(edgeCam);
		var hostIdx:Int = list.indexOf(hostCam);
		if (edgeIdx < 0 || hostIdx < 0 || edgeIdx == hostIdx - 1)
			return;
		list.splice(edgeIdx, 1);
		hostIdx = list.indexOf(hostCam);
		if (hostIdx < 0)
			return;
		list.insert(hostIdx, edgeCam);
		for (i in 0...list.length)
			if (list[i] != null) list[i].ID = i;
		if (FlxG.game != null && edgeCam.flashSprite != null && hostCam.flashSprite != null
			&& FlxG.game.contains(edgeCam.flashSprite) && FlxG.game.contains(hostCam.flashSprite))
		{
			try
			{
				var targetChildIdx:Int = FlxG.game.getChildIndex(hostCam.flashSprite);
				var curChildIdx:Int = FlxG.game.getChildIndex(edgeCam.flashSprite);
				if (curChildIdx < targetChildIdx)
					targetChildIdx--;
				if (targetChildIdx >= 0 && targetChildIdx < FlxG.game.numChildren)
					FlxG.game.setChildIndex(edgeCam.flashSprite, targetChildIdx);
			}
			catch (_:Dynamic) {}
		}
	}

	public function syncCameras()
	{
		// recover camera z-order if a mod script removed/re-added camGame/camHUD/camOther
		// (e.g. camstrum.lua inserting a custom camera), stranding camEdgeHUD/camEdgeOther behind camGame
		ensureEdgeCamBefore(camEdgeHUD, camHUD);
		ensureEdgeCamBefore(camEdgeOther, camOther);

		// keep camEdgeHUD/camEdgeOther locked to 1.0 zoom & 0 angle/scroll so wings always stay flush against camHUD/camOther's fixed screen bounds
		if (camHUD != null && camEdgeHUD != null)
		{
			camEdgeHUD.zoom = 1.0;
			camEdgeHUD.alpha = camHUD.alpha;
			camEdgeHUD.visible = camHUD.visible;
			camEdgeHUD.angle = 0;
			camEdgeHUD.scroll.set(0, 0);
		}
		if (camOther != null && camEdgeOther != null)
		{
			camEdgeOther.zoom = 1.0;
			camEdgeOther.alpha = camOther.alpha;
			camEdgeOther.visible = camOther.visible;
			camEdgeOther.angle = 0;
			camEdgeOther.scroll.set(0, 0);
		}
	}

	function createPair(spr:FlxSprite, edgeCam:FlxCamera):EdgePair
	{
		var lf = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		var rf = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		var lw = new FlxSprite();
		var rw = new FlxSprite();
		var useShaders:Bool = (ClientPrefs.data == null || ClientPrefs.data.shaders);
		var ls = useShaders ? new AmbientGlassShader() : null;
		var rs = useShaders ? new AmbientGlassShader() : null;

		for (s in [lf, rf, lw, rw])
		{
			s.scrollFactor.set();
			s.cameras = [edgeCam];
			edgeGroup.add(s);
		}
		lf.visible = false;
		rf.visible = false;
		return {
			src: spr,
			targetEdgeCam: edgeCam,
			leftFloor: lf,
			rightFloor: rf,
			leftWing: lw,
			rightWing: rw,
			leftShader: ls,
			rightShader: rs,
			lastGraphicKey: null,
			isAmbientArt: false
		};
	}

	function isUniformSolidGraphic(spr:FlxSprite):Bool
	{
		if (spr == null || spr.graphic == null)
			return false;
		var key:String = getGraphicCacheKey(spr);
		if (solidGraphicCache.exists(key))
			return solidGraphicCache.get(key);

		var bmp = spr.graphic.bitmap;
		var ownedBmp = false;
		if (bmp == null || bmp.image == null || bmp.image.data == null)
		{
			var resolved = objects.VSliceSustainTrail.resolveReadableBitmap(spr.graphic);
			bmp = resolved.bmp;
			ownedBmp = resolved.owned;
		}
		if (bmp == null || bmp.width <= 0 || bmp.height <= 0 || bmp.image == null || bmp.image.data == null)
		{
			if (ownedBmp && bmp != null) try { bmp.dispose(); } catch (_:Dynamic) {}
			return false;
		}

		var solid = true;
		try
		{
			var w:Int = bmp.width;
			var h:Int = bmp.height;
			var p0:Int = bmp.getPixel32(0, 0);
			var a0:Int = (p0 >>> 24) & 0xFF;
			var r0:Int = (p0 >> 16) & 0xFF;
			var g0:Int = (p0 >> 8) & 0xFF;
			var b0:Int = p0 & 0xFF;
			if (a0 < 24)
			{
				solid = false;
			}
			else if (w <= 4 && h <= 4)
			{
				for (py in 0...h)
				{
					for (px in 0...w)
					{
						var p:Int = bmp.getPixel32(px, py);
						if (Math.abs(((p >>> 24) & 0xFF) - a0) > 4
							|| Math.abs(((p >> 16) & 0xFF) - r0) + Math.abs(((p >> 8) & 0xFF) - g0) + Math.abs((p & 0xFF) - b0) > 4)
						{
							solid = false;
							break;
						}
					}
					if (!solid) break;
				}
			}
			else
			{
				var xs:Array<Float> = [0.04, 0.25, 0.50, 0.75, 0.96];
				var ys:Array<Float> = [0.08, 0.50, 0.92];
				for (yf in ys)
				{
					for (xf in xs)
					{
						var p:Int = bmp.getPixel32(Std.int(w * xf), Std.int(h * yf));
						if (Math.abs(((p >>> 24) & 0xFF) - a0) > 4
							|| Math.abs(((p >> 16) & 0xFF) - r0) + Math.abs(((p >> 8) & 0xFF) - g0) + Math.abs((p & 0xFF) - b0) > 4)
						{
							solid = false;
							break;
						}
					}
					if (!solid) break;
				}
			}
		}
		catch (_:Dynamic)
		{
			solid = false;
		}
		if (ownedBmp && bmp != null) try { bmp.dispose(); } catch (_:Dynamic) {}

		solidGraphicCache.set(key, solid);
		return solid;
	}

	function createGameArtPair(state:flixel.FlxState, insertIdx:Int, spr:FlxSprite, cam:FlxCamera):EdgePair
	{
		var lf = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		var rf = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		var lw = new FlxSprite();
		var rw = new FlxSprite();
		var useShaders:Bool = (ClientPrefs.data == null || ClientPrefs.data.shaders);
		var ls = useShaders ? new AmbientGlassShader() : null;
		var rs = useShaders ? new AmbientGlassShader() : null;

		var idx:Int = insertIdx;
		for (s in [lf, rf, lw, rw])
		{
			s.scrollFactor.set(0, 0);
			s.cameras = [cam];
			s.visible = false;
			ownedGameWings.set(s, true);
			state.insert(idx, s);
			idx++;
		}
		return {
			src: spr,
			targetEdgeCam: cam,
			leftFloor: lf,
			rightFloor: rf,
			leftWing: lw,
			rightWing: rw,
			leftShader: ls,
			rightShader: rs,
			lastGraphicKey: null,
			isAmbientArt: false
		};
	}

	function updateGameArtPair(pair:EdgePair, cam:FlxCamera, visLeft:Float, visTop:Float, visW:Float, visH:Float, key:String, edgeClass:Int)
	{
		var src = pair.src;
		var lf = pair.leftFloor;
		var rf = pair.rightFloor;
		var lw = pair.leftWing;
		var rw = pair.rightWing;

		if (pair.targetEdgeCam != cam)
		{
			pair.targetEdgeCam = cam;
			for (s in [lf, rf, lw, rw])
				s.cameras = [cam];
		}

		var cz:Float = (cam.zoom > 0.25 && cam.zoom < 1.0) ? cam.zoom : 1.0;
		var pad:Float = (cz < 1.0) ? ((FlxG.width * 0.5 + 64.0) / cz - FlxG.width * 0.5) : 64.0;
		var effLeftW:Float = Math.max(0.0, visLeft);
		var effRightX:Float = visLeft + visW;
		var effRightW:Float = Math.max(0.0, FlxG.width - effRightX);

		var wantAmbientArt = (edgeClass == EDGE_SOLID && visH >= 420 && isRichArtworkBitmap(key, src.graphic.bitmap, src.graphic));
		var modeKey:String = key + (wantAmbientArt ? '#ambient' : '#strip');

		if (pair.lastGraphicKey != modeKey)
		{
			pair.isAmbientArt = wantAmbientArt;
			if (wantAmbientArt)
			{
				var blurBmp = getOrCreateAmbientBlur(key, src.graphic.bitmap, src.graphic);
				if (blurBmp != null)
				{
					lw.loadGraphic(blurBmp);
					rw.loadGraphic(blurBmp);
					lw.shader = pair.leftShader;
					rw.shader = pair.rightShader;
					pair.lastGraphicKey = modeKey;
				}
				else
				{
					pair.isAmbientArt = false;
				}
			}
			if (!pair.isAmbientArt)
			{
				var strips = getOrCreateStrips(key, src.graphic.bitmap, src.graphic);
				if (strips == null)
				{
					lf.visible = false;
					rf.visible = false;
					lw.visible = false;
					rw.visible = false;
					return;
				}
				lw.loadGraphic(strips.left);
				rw.loadGraphic(strips.right);
				lw.shader = null;
				rw.shader = null;
				pair.lastGraphicKey = modeKey;
			}
		}

		if (visH <= 0 || lw.frameHeight <= 0 || rw.frameHeight <= 0 || (effLeftW <= 0.5 && effRightW <= 0.5))
		{
			lf.visible = false;
			rf.visible = false;
			lw.visible = false;
			rw.visible = false;
			return;
		}

		if (pair.isAmbientArt)
		{
			var leftMarginFrac = Math.max(0.03, Math.min(0.45, effLeftW / FlxG.width));
			var rightMarginFrac = Math.max(0.03, Math.min(0.45, effRightW / FlxG.width));
			var bw:Float = src.graphic.width;
			var bh:Float = src.graphic.height;
			var seam:Float = 2.0;

			lf.visible = effLeftW > 0.5;
			lw.visible = effLeftW > 0.5;
			if (lw.visible)
			{
				placeStretchedSprite(lf, -pad, visTop - pad, effLeftW + pad + seam, visH + pad * 2);
				lf.alpha = src.alpha;

				placeStretchedSprite(lw, -pad, visTop, effLeftW + pad + seam, visH);
				lw.alpha = src.alpha;
				lw.color = src.color;
				lw.blend = src.blend;
				lw.antialiasing = true;
				if (pair.leftShader != null)
					WidescreenUtil.applyCoverShaderParams(pair.leftShader, bw, bh, 0.0, leftMarginFrac, 0.0, 1.45, 0.62);
			}

			rf.visible = effRightW > 0.5;
			rw.visible = effRightW > 0.5;
			if (rw.visible)
			{
				placeStretchedSprite(rf, effRightX - seam, visTop - pad, effRightW + pad + seam, visH + pad * 2);
				rf.alpha = src.alpha;

				placeStretchedSprite(rw, effRightX - seam, visTop, effRightW + pad + seam, visH);
				rw.alpha = src.alpha;
				rw.color = src.color;
				rw.blend = src.blend;
				rw.antialiasing = true;
				if (pair.rightShader != null)
					WidescreenUtil.applyCoverShaderParams(pair.rightShader, bw, bh, 1.0 - rightMarginFrac, 1.0, 0.0, 1.45, 0.62);
			}
		}
		else
		{
			lf.visible = false;
			rf.visible = false;
			var seam:Float = (edgeClass == EDGE_SOLID && src.alpha >= 0.99) ? 2.0 : 0.0;
			lw.visible = effLeftW > 0.5;
			if (lw.visible)
			{
				placeStretchedSprite(lw, -pad, visTop, effLeftW + pad + seam, visH);
				lw.alpha = src.alpha;
				lw.color = src.color;
				lw.blend = src.blend;
				lw.antialiasing = src.antialiasing;
			}
			rw.visible = effRightW > 0.5;
			if (rw.visible)
			{
				placeStretchedSprite(rw, effRightX - seam, visTop, effRightW + pad + seam, visH);
				rw.alpha = src.alpha;
				rw.color = src.color;
				rw.blend = src.blend;
				rw.antialiasing = src.antialiasing;
			}
		}
	}

	function cleanupInactiveGameArt(activeMap:Map<FlxSprite, Bool>)
	{
		var toRemove:Array<FlxSprite> = null;
		for (spr => pair in gameArtPairs)
		{
			if (!activeMap.exists(spr))
			{
				pair.leftFloor.visible = false;
				pair.rightFloor.visible = false;
				pair.leftWing.visible = false;
				pair.rightWing.visible = false;
				if (spr == null || !spr.exists)
				{
					if (toRemove == null) toRemove = [];
					toRemove.push(spr);
				}
			}
		}
		if (toRemove != null)
		{
			var ps:flixel.FlxState = states.PlayState.instance;
			for (spr in toRemove)
			{
				var pair = gameArtPairs.get(spr);
				if (pair != null)
				{
					for (w in [pair.leftFloor, pair.rightFloor, pair.leftWing, pair.rightWing])
					{
						ownedGameWings.remove(w);
						if (ps != null) ps.remove(w, true);
						w.destroy();
					}
					gameArtPairs.remove(spr);
				}
			}
		}
	}

	function isRichArtworkBitmap(key:String, bmp:BitmapData, ?gfx:FlxGraphic):Bool
	{
		if (artworkBitmapCache.exists(key))
			return artworkBitmapCache.get(key);
		var ownedBmp = false;
		if ((bmp == null || bmp.image == null || bmp.image.data == null) && gfx != null)
		{
			var resolved = objects.VSliceSustainTrail.resolveReadableBitmap(gfx);
			bmp = resolved.bmp;
			ownedBmp = resolved.owned;
		}
		if (bmp == null || bmp.width < 64 || bmp.height < 64 || bmp.image == null || bmp.image.data == null)
		{
			if (ownedBmp && bmp != null) try { bmp.dispose(); } catch (_:Dynamic) {}
			return false;
		}

		var isArt = false;
		try
		{
			var w:Int = bmp.width;
			var h:Int = bmp.height;
			var baseR = -1;
			var baseG = -1;
			var baseB = -1;
			var xs:Array<Float> = [0.04, 0.16, 0.33, 0.50, 0.67, 0.84, 0.96];
			var ys:Array<Float> = [0.12, 0.30, 0.50, 0.70, 0.88];
			for (yf in ys)
			{
				for (xf in xs)
				{
					var px:Int = bmp.getPixel32(Std.int(w * xf), Std.int(h * yf));
					var a:Int = (px >>> 24) & 0xFF;
					if (a < 32)
						continue;
					var r:Int = (px >> 16) & 0xFF;
					var g:Int = (px >> 8) & 0xFF;
					var b:Int = px & 0xFF;
					if (baseR < 0)
					{
						baseR = r;
						baseG = g;
						baseB = b;
					}
					else if (Math.abs(r - baseR) + Math.abs(g - baseG) + Math.abs(b - baseB) > 10)
					{
						isArt = true;
						break;
					}
				}
				if (isArt)
					break;
			}
		}
		catch (_:Dynamic) {}
		if (ownedBmp && bmp != null) try { bmp.dispose(); } catch (_:Dynamic) {}

		artworkBitmapCache.set(key, isArt);
		return isArt;
	}

	function getOrCreateAmbientBlur(key:String, bmp:BitmapData, ?gfx:FlxGraphic):BitmapData
	{
		if (cachedAmbientBlurs.exists(key))
			return cachedAmbientBlurs.get(key);
		var ownedBmp = false;
		if ((bmp == null || bmp.image == null || bmp.image.data == null) && gfx != null)
		{
			var resolved = objects.VSliceSustainTrail.resolveReadableBitmap(gfx);
			bmp = resolved.bmp;
			ownedBmp = resolved.owned;
		}
		if (bmp == null || bmp.width <= 0 || bmp.height <= 0)
		{
			if (ownedBmp && bmp != null) try { bmp.dispose(); } catch (_:Dynamic) {}
			return null;
		}

		var blurred = WidescreenUtil.buildPyramidBlurBitmap(bmp);
		if (ownedBmp && bmp != null) try { bmp.dispose(); } catch (_:Dynamic) {}
		if (blurred != null)
			cachedAmbientBlurs.set(key, blurred);
		return blurred;
	}

	inline function getGraphicCacheKey(spr:FlxSprite):String
	{
		var key = spr.graphic.key;
		if (key == null || key.length == 0)
			key = 'obj_' + Std.string(spr.graphic.width) + 'x' + Std.string(spr.graphic.height) + '_' + Std.string(Type.getClassName(Type.getClass(spr)));
		return key;
	}

	function classifySideEdges(key:String, bmp:BitmapData, ?gfx:FlxGraphic):Int
	{
		if (sideEdgeCache.exists(key))
			return sideEdgeCache.get(key);

		var ownedBmp = false;
		if ((bmp == null || bmp.image == null || bmp.image.data == null) && gfx != null)
		{
			var resolved = objects.VSliceSustainTrail.resolveReadableBitmap(gfx);
			bmp = resolved.bmp;
			ownedBmp = resolved.owned;
		}
		if (bmp == null || bmp.width <= 0 || bmp.height <= 0 || bmp.image == null || bmp.image.data == null)
		{
			if (ownedBmp && bmp != null) try { bmp.dispose(); } catch (_:Dynamic) {}
			return EDGE_NONE;
		}

		var w:Int = bmp.width;
		var h:Int = bmp.height;
		if (w <= 4 || h <= 4)
		{
			var smallRes:Int = EDGE_PARTIAL;
			try
			{
				var a:Int = (bmp.getPixel32(0, 0) >>> 24) & 0xFF;
				smallRes = a >= 8 ? EDGE_PARTIAL : EDGE_NONE;
			}
			catch (_:Dynamic) {}
			if (ownedBmp && bmp != null) try { bmp.dispose(); } catch (_:Dynamic) {}
			return smallRes;
		}

		var result:Int = EDGE_NONE;
		try
		{
			var bandOffset = Std.int(Math.min(w - 1, Math.max(2, Math.floor(w * 0.015))));
			var leftXs:Array<Int> = [0, Std.int(Math.min(2, w - 1)), bandOffset];
			var rightXs:Array<Int> = [w - 1, Std.int(Math.max(0, w - 3)), Std.int(Math.max(0, w - 1 - bandOffset))];
			var yFracs:Array<Float> = [0.02, 0.10, 0.20, 0.30, 0.40, 0.50, 0.60, 0.70, 0.80, 0.90, 0.98];

			var anyVisible = false;
			var leftOpaqueRows = 0;
			var rightOpaqueRows = 0;

			for (yf in yFracs)
			{
				var sy = Std.int(Math.min(h - 1, Math.max(0, Math.floor(h * yf))));
				var maxLeftA = 0;
				for (lx in leftXs)
				{
					var a:Int = (bmp.getPixel32(lx, sy) >>> 24) & 0xFF;
					if (a > maxLeftA) maxLeftA = a;
				}
				var maxRightA = 0;
				for (rx in rightXs)
				{
					var a:Int = (bmp.getPixel32(rx, sy) >>> 24) & 0xFF;
					if (a > maxRightA) maxRightA = a;
				}

				if (maxLeftA >= 24 || maxRightA >= 24)
					anyVisible = true;
				if (maxLeftA >= 200)
					leftOpaqueRows++;
				if (maxRightA >= 200)
					rightOpaqueRows++;
			}

			if (!anyVisible)
				result = EDGE_NONE;
			else if (leftOpaqueRows >= 9 && rightOpaqueRows >= 9)
				result = EDGE_SOLID;
			else
				result = EDGE_PARTIAL;
		}
		catch (_:Dynamic)
		{
			result = EDGE_PARTIAL;
		}
		if (ownedBmp && bmp != null) try { bmp.dispose(); } catch (_:Dynamic) {}

		sideEdgeCache.set(key, result);
		return result;
	}

	function updatePair(pair:EdgePair, edgeCam:FlxCamera, bounds:{left:Float, top:Float, width:Float, height:Float}, key:String, edgeClass:Int)
	{
		var src = pair.src;
		var lf = pair.leftFloor;
		var rf = pair.rightFloor;
		var lw = pair.leftWing;
		var rw = pair.rightWing;

		if (!src.visible || src.alpha <= 0.001)
		{
			lf.visible = false;
			rf.visible = false;
			lw.visible = false;
			rw.visible = false;
			return;
		}

		if (pair.targetEdgeCam != edgeCam)
		{
			pair.targetEdgeCam = edgeCam;
			for (s in [lf, rf, lw, rw])
				s.cameras = [edgeCam];
		}

		var srcH:Float = bounds.height;
		var srcTop:Float = bounds.top;
		var effLeftW = Math.max(0.0, Math.min(FlxG.width * 0.48, bounds.left));
		var effRightX = Math.max(FlxG.width * 0.52, Math.min(FlxG.width, bounds.left + bounds.width));
		var effRightW = Math.max(0.0, FlxG.width - effRightX);

		var wantAmbientArt = (edgeClass == EDGE_SOLID && srcH >= 420 && isRichArtworkBitmap(key, src.graphic.bitmap, src.graphic));
		var modeKey:String = key + (wantAmbientArt ? '#ambient' : '#strip');

		if (pair.lastGraphicKey != modeKey)
		{
			pair.isAmbientArt = wantAmbientArt;
			if (wantAmbientArt)
			{
				var blurBmp = getOrCreateAmbientBlur(key, src.graphic.bitmap, src.graphic);
				if (blurBmp != null)
				{
					lw.loadGraphic(blurBmp);
					rw.loadGraphic(blurBmp);
					lw.shader = pair.leftShader;
					rw.shader = pair.rightShader;
					pair.lastGraphicKey = modeKey;
				}
				else
				{
					pair.isAmbientArt = false;
				}
			}

			if (!pair.isAmbientArt)
			{
				var strips = getOrCreateStrips(key, src.graphic.bitmap, src.graphic);
				if (strips == null)
				{
					lf.visible = false;
					rf.visible = false;
					lw.visible = false;
					rw.visible = false;
					return;
				}
				lw.loadGraphic(strips.left);
				rw.loadGraphic(strips.right);
				lw.shader = null;
				rw.shader = null;
				pair.lastGraphicKey = modeKey;
			}
		}

		if (srcH <= 0 || lw.frameHeight <= 0 || rw.frameHeight <= 0 || (effLeftW <= 0 && effRightW <= 0))
		{
			lf.visible = false;
			rf.visible = false;
			lw.visible = false;
			rw.visible = false;
			return;
		}

		// slight 64px outer margin ensures even pulsed HUD zoom (>1.0) never exposes gaps at outer screen borders
		var pad:Float = 64;
		if (pair.isAmbientArt)
		{
			var leftMarginFrac = Math.max(0.03, Math.min(0.45, effLeftW / FlxG.width));
			var rightMarginFrac = Math.max(0.03, Math.min(0.45, effRightW / FlxG.width));
			var bw:Float = src.graphic.width;
			var bh:Float = src.graphic.height;
			// 2px tucked underneath the opaque foreground sprite eliminates subpixel seams under zoomed cameras
			var seam = 2.0;

			lf.visible = effLeftW > 0.5;
			lw.visible = effLeftW > 0.5;
			if (lw.visible)
			{
				placeStretchedSprite(lf, -pad, srcTop - pad, effLeftW + pad + seam, srcH + pad * 2);
				lf.alpha = src.alpha;

				placeStretchedSprite(lw, -pad, srcTop, effLeftW + pad + seam, srcH);
				lw.alpha = src.alpha;
				lw.color = src.color;
				lw.blend = src.blend;
				lw.antialiasing = true;
				if (pair.leftShader != null)
					WidescreenUtil.applyCoverShaderParams(pair.leftShader, bw, bh, 0.0, leftMarginFrac, 0.056, 1.45, 0.62);
			}

			rf.visible = effRightW > 0.5;
			rw.visible = effRightW > 0.5;
			if (rw.visible)
			{
				placeStretchedSprite(rf, effRightX - seam, srcTop - pad, effRightW + pad + seam, srcH + pad * 2);
				rf.alpha = src.alpha;

				placeStretchedSprite(rw, effRightX - seam, srcTop, effRightW + pad + seam, srcH);
				rw.alpha = src.alpha;
				rw.color = src.color;
				rw.blend = src.blend;
				rw.antialiasing = true;
				if (pair.rightShader != null)
					WidescreenUtil.applyCoverShaderParams(pair.rightShader, bw, bh, 1.0 - rightMarginFrac, 1.0, 0.056, 1.45, 0.62);
			}
		}
		else
		{
			lf.visible = false;
			rf.visible = false;
			// to avoid a double-blended overlap stripe
			var seam:Float = (edgeClass == EDGE_SOLID && src.alpha >= 0.99) ? 2.0 : 0.0;
			var crispBar = (srcH < 420 && Math.abs(srcH - lw.frameHeight) < 1.5);
			lw.visible = effLeftW > 0.5;
			if (lw.visible)
			{
				placeStretchedSprite(lw, -pad, srcTop, effLeftW + pad + seam, srcH);
				lw.alpha = src.alpha;
				lw.color = src.color;
				lw.blend = src.blend;
				lw.antialiasing = crispBar ? false : src.antialiasing;
			}

			rw.visible = effRightW > 0.5;
			if (rw.visible)
			{
				placeStretchedSprite(rw, effRightX - seam, srcTop, effRightW + pad + seam, srcH);
				rw.alpha = src.alpha;
				rw.color = src.color;
				rw.blend = src.blend;
				rw.antialiasing = crispBar ? false : src.antialiasing;
			}
		}
	}

	function getOrCreateStrips(key:String, bmp:BitmapData, ?gfx:FlxGraphic):{left:FlxGraphic, right:FlxGraphic}
	{
		if (cachedStrips.exists(key))
		{
			var cached = cachedStrips.get(key);
			if (cached != null && cached.left != null && cached.right != null && cached.left.bitmap != null && cached.right.bitmap != null)
				return cached;
			cachedStrips.remove(key);
		}
		var ownedBmp = false;
		if ((bmp == null || bmp.image == null || bmp.image.data == null) && gfx != null)
		{
			var resolved = objects.VSliceSustainTrail.resolveReadableBitmap(gfx);
			bmp = resolved.bmp;
			ownedBmp = resolved.owned;
		}
		if (bmp == null || bmp.width <= 0 || bmp.height <= 0 || bmp.image == null || bmp.image.data == null)
		{
			if (ownedBmp && bmp != null) try { bmp.dispose(); } catch (_:Dynamic) {}
			return null;
		}

		try
		{
			var w:Int = bmp.width;
			var h:Int = bmp.height;
			var leftBmp:BitmapData;
			var rightBmp:BitmapData;

			if (h < 420 && w >= 64)
			{
				// horizontal UI / cinematic bars: sample only the outermost 1-2px columns at full 1:1
				var sampleW = Std.int(Math.min(2, w));
				leftBmp = new BitmapData(1, h, true, 0x00000000);
				rightBmp = new BitmapData(1, h, true, 0x00000000);
				leftBmp.lock();
				rightBmp.lock();
				for (y in 0...h)
				{
					var la:Int = 0, lr:Int = 0, lg:Int = 0, lb:Int = 0;
					var ra:Int = 0, rr:Int = 0, rg:Int = 0, rb:Int = 0;
					for (dx in 0...sampleW)
					{
						var lpx:Int = bmp.getPixel32(dx, y);
						la += (lpx >>> 24) & 0xFF;
						lr += (lpx >> 16) & 0xFF;
						lg += (lpx >> 8) & 0xFF;
						lb += lpx & 0xFF;

						var rpx:Int = bmp.getPixel32(w - 1 - dx, y);
						ra += (rpx >>> 24) & 0xFF;
						rr += (rpx >> 16) & 0xFF;
						rg += (rpx >> 8) & 0xFF;
						rb += rpx & 0xFF;
					}
					var lCol:Int = (Std.int(la / sampleW) << 24) | (Std.int(lr / sampleW) << 16) | (Std.int(lg / sampleW) << 8) | Std.int(lb / sampleW);
					var rCol:Int = (Std.int(ra / sampleW) << 24) | (Std.int(rr / sampleW) << 16) | (Std.int(rg / sampleW) << 8) | Std.int(rb / sampleW);
					leftBmp.setPixel32(0, y, lCol);
					rightBmp.setPixel32(0, y, rCol);
				}
				leftBmp.unlock();
				rightBmp.unlock();
			}
			else
			{
				// fullscreen overlays/vignettes: downsample a narrow outer band into a 1x64 smooth gradient
				// strip so film grain/noise at 16:9 borders never stretches into visible horizontal scanlines
				var bandW = Std.int(Math.min(Math.max(1, Math.floor(w * 0.025)), w));
				var outH = Std.int(Math.min(64, h));

				var leftBand = new BitmapData(bandW, h, true, 0x00000000);
				leftBand.copyPixels(bmp, new Rectangle(0, 0, bandW, h), new Point(0, 0));
				leftBmp = new BitmapData(1, outH, true, 0x00000000);
				var lMat = new Matrix();
				lMat.scale(1 / bandW, outH / h);
				leftBmp.draw(leftBand, lMat, null, null, null, true);
				leftBand.dispose();

				var rightBand = new BitmapData(bandW, h, true, 0x00000000);
				rightBand.copyPixels(bmp, new Rectangle(w - bandW, 0, bandW, h), new Point(0, 0));
				rightBmp = new BitmapData(1, outH, true, 0x00000000);
				var rMat = new Matrix();
				rMat.scale(1 / bandW, outH / h);
				rightBmp.draw(rightBand, rMat, null, null, null, true);
				rightBand.dispose();
			}

			var leftGfx:FlxGraphic = FlxGraphic.fromBitmapData(leftBmp, false, '__wide_strip_L_' + key, false);
			var rightGfx:FlxGraphic = FlxGraphic.fromBitmapData(rightBmp, false, '__wide_strip_R_' + key, false);
			if (leftGfx == null || rightGfx == null)
			{
				try leftBmp.dispose() catch (_:Dynamic) {}
				try rightBmp.dispose() catch (_:Dynamic) {}
				if (ownedBmp && bmp != null) try { bmp.dispose(); } catch (_:Dynamic) {}
				return null;
			}
			leftGfx.persist = true;
			leftGfx.destroyOnNoUse = false;
			rightGfx.persist = true;
			rightGfx.destroyOnNoUse = false;

			var entry = {left: leftGfx, right: rightGfx};
			cachedStrips.set(key, entry);
			if (ownedBmp && bmp != null) try { bmp.dispose(); } catch (_:Dynamic) {}
			return entry;
		}
		catch (_:Dynamic)
		{
			if (ownedBmp && bmp != null) try { bmp.dispose(); } catch (_:Dynamic) {}
			return null;
		}
	}

	public function destroy()
	{
		if (gameCenteredByVideo && centeredGameCamRef != null)
		{
			centeredGameCamRef.x = 0.0;
			gameCenteredByVideo = false;
			camGameVideoSceneLatched = false;
		}
		_centeredGameVideos.clear();
		for (pair in pairs)
		{
			for (w in [pair.leftFloor, pair.rightFloor, pair.leftWing, pair.rightWing])
			{
				if (edgeGroup != null)
					edgeGroup.remove(w, true);
				w.destroy();
			}
		}
		pairs.clear();
		for (vpair in videoPairs)
		{
			for (w in [vpair.leftFloor, vpair.rightFloor, vpair.leftWing, vpair.rightWing])
			{
				if (edgeGroup != null)
					edgeGroup.remove(w, true);
				w.destroy();
			}
		}
		videoPairs.clear();
		for (fpair in filterPairs)
		{
			if (edgeGroup != null)
			{
				edgeGroup.remove(fpair.leftWing, true);
				edgeGroup.remove(fpair.rightWing, true);
			}
			fpair.leftWing.destroy();
			fpair.rightWing.destroy();
		}
		filterPairs.clear();
		var ps:flixel.FlxState = states.PlayState.instance;
		for (gpair in gameArtPairs)
		{
			for (w in [gpair.leftFloor, gpair.rightFloor, gpair.leftWing, gpair.rightWing])
			{
				ownedGameWings.remove(w);
				if (ps != null) ps.remove(w, true);
				w.destroy();
			}
		}
		gameArtPairs.clear();
		ownedGameWings.clear();
		_activeGameArt.clear();
		_expandedGameOverlays.clear();
		promotedVignettes.clear();
		vignetteGraphicCache.clear();
		artworkBitmapCache.clear();
		solidGraphicCache.clear();
		sideEdgeCache.clear();
		for (bmp in cachedAmbientBlurs)
		{
			try bmp.dispose() catch (_:Dynamic) {}
		}
		cachedAmbientBlurs.clear();
		for (entry in cachedStrips)
		{
			if (entry != null)
			{
				if (entry.left != null)
				{
					entry.left.persist = false;
					entry.left.destroyOnNoUse = true;
					try entry.left.destroy() catch (_:Dynamic) {}
				}
				if (entry.right != null)
				{
					entry.right.persist = false;
					entry.right.destroyOnNoUse = true;
					try entry.right.destroy() catch (_:Dynamic) {}
				}
			}
		}
		cachedStrips.clear();
	}
}

@:access(flixel.FlxCamera)
class WideHudCamera extends PsychCamera
{
	var _preDrawAttached:Bool = false;

	public function new(X:Int = 0, Y:Int = 0, Width:Int = 0, Height:Int = 0, Zoom:Float = 0)
	{
		super(X, Y, Width, Height, Zoom);
		attachPreDrawFix();
	}

	function attachPreDrawFix()
	{
		if (!_preDrawAttached)
		{
			_preDrawAttached = true;
			FlxG.signals.preDraw.add(onPreDrawWideFix);
		}
	}

	override public function destroy()
	{
		if (_preDrawAttached)
		{
			_preDrawAttached = false;
			FlxG.signals.preDraw.remove(onPreDrawWideFix);
		}
		super.destroy();
	}

	function onPreDrawWideFix()
	{
		if (!exists || flashSprite == null || canvas == null)
			return;
		var wide:Bool = WidescreenUtil.isWide();
		var hudMargin:Float = wide ? Math.max(0.0, (FlxG.width - width) * 0.5) : 0.0;

		var sx:Float = FlxG.scaleMode.scale.x;
		var sy:Float = FlxG.scaleMode.scale.y;
		var expectedOffX:Float = (width * 0.5 * initialZoom + hudMargin) * sx;
		var expectedOffY = height * 0.5 * initialZoom * sy;
		var scriptClobberedOffset = Math.abs(_flashOffset.x - expectedOffX) > 1.5
			|| Math.abs(_flashOffset.y - expectedOffY) > 1.5;
		var scriptResetFlashX = wide && hudMargin > 0.0 && (_fxShakeDuration <= 0)
			&& Math.abs(flashSprite.x - (width * 0.5 * initialZoom * sx)) < 1.5
			&& Math.abs(x) < 1.5;

		if (scriptClobberedOffset || scriptResetFlashX)
		{
			updateFlashOffset();
			if (_fxShakeDuration <= 0)
			{
				flashSprite.x = expectedOffX + x * sx;
				flashSprite.y = expectedOffY + y * sy;
			}
			if (wide && hudMargin > 0.0)
			{
				if (canvas.transform != null && canvas.transform.matrix != null)
				{
					var patched = canvas.transform.matrix.clone();
					patched.tx += hudMargin * initialZoom * sx;
					canvas.transform.matrix = patched;
				}
				applyWideBounds();
				applyWideViewMargin();
			}
		}
		else if (wide && hudMargin > 0.0)
		{
			ensureWideCentered();
		}
	}

	override function updateFlashOffset()
	{
		var hudMargin:Float = WidescreenUtil.isWide() ? Math.max(0.0, (FlxG.width - width) * 0.5) : 0.0;
		_flashOffset.x = (width * 0.5 * initialZoom + hudMargin) * FlxG.scaleMode.scale.x;
		_flashOffset.y = height * 0.5 * FlxG.scaleMode.scale.y * initialZoom;
	}

	override public function onResize()
	{
		super.onResize();
		updateFlashOffset();
		updateScrollRect();
		updateInternalSpritePositions();
		updateFlashSpritePosition();
		ensureWideCentered();
	}

	public function ensureWideCentered()
	{
		if (flashSprite == null || canvas == null)
			return;
		if (!WidescreenUtil.isWide())
		{
			updateFlashOffset();
			if (_fxShakeDuration <= 0)
			{
				flashSprite.x = _flashOffset.x + x * FlxG.scaleMode.scale.x;
				flashSprite.y = _flashOffset.y + y * FlxG.scaleMode.scale.y;
			}
			super.updateScrollRect();
			updateInternalSpritePositions();
			calcMarginX();
			return;
		}
		var hudMargin = Math.max(0.0, (FlxG.width - width) * 0.5);
		if (hudMargin <= 0.0)
			return;
		updateFlashOffset();
		var sx:Float = FlxG.scaleMode.scale.x;
		var sy:Float = FlxG.scaleMode.scale.y;
		if (_fxShakeDuration <= 0)
		{
			var targetFlashX:Float = _flashOffset.x + x * sx;
			var targetFlashY:Float = _flashOffset.y + y * sy;
			var needsXFix = Math.abs(flashSprite.x - targetFlashX) > 0.5;
			var needsYFix = Math.abs(flashSprite.y - targetFlashY) > 0.5;
			var needsRectFix:Bool = (_scrollRect != null && _scrollRect.scrollRect != null
				&& Math.abs(_scrollRect.scrollRect.width - FlxG.width * initialZoom * sx) > 0.5);
			if (needsXFix)
				flashSprite.x = targetFlashX;
			if (needsYFix)
				flashSprite.y = targetFlashY;
			if (needsXFix || needsYFix || needsRectFix)
			{
				applyWideBounds();
				updateInternalSpritePositions();
			}
			applyWideViewMargin();
		}
	}

	override function updateScrollRect()
	{
		super.updateScrollRect();
		applyWideBounds();
		applyWideViewMargin();
	}

	override function set_zoom(Zoom:Float):Float
	{
		var res = super.set_zoom(Zoom);
		applyWideViewMargin();
		return res;
	}

	override function set_width(Value:Int):Int
	{
		var res = super.set_width(Value);
		updateFlashOffset();
		applyWideBounds();
		applyWideViewMargin();
		return res;
	}

	override function set_height(Value:Int):Int
	{
		var res = super.set_height(Value);
		updateFlashOffset();
		applyWideBounds();
		applyWideViewMargin();
		return res;
	}

	override function set_x(Value:Float):Float
	{
		var res = super.set_x(Value);
		if (_fxShakeDuration <= 0 && flashSprite != null && WidescreenUtil.isWide())
		{
			updateFlashOffset();
			flashSprite.x = _flashOffset.x + Value * FlxG.scaleMode.scale.x;
			applyWideViewMargin();
		}
		return res;
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		ensureWideCentered();
	}

	override function updateInternalSpritePositions()
	{
		super.updateInternalSpritePositions();
		if (canvas != null && WidescreenUtil.isWide())
		{
			var hudMargin = Math.max(0.0, (FlxG.width - width) * 0.5);
			if (hudMargin > 0.0)
			{
				var shift:Float = hudMargin * initialZoom * FlxG.scaleMode.scale.x;
				canvas.x += shift;
				#if FLX_DEBUG
				if (debugLayer != null) debugLayer.x += shift;
				#end
			}
		}
	}

	function applyWideBounds()
	{
		if (_scrollRect == null || _scrollRect.scrollRect == null)
			return;
		var hudMargin:Float = WidescreenUtil.isWide() ? Math.max(0.0, (FlxG.width - width) * 0.5) : 0.0;
		if (hudMargin > 0.0)
		{
			var sx:Float = initialZoom * FlxG.scaleMode.scale.x;
			var r = _scrollRect.scrollRect;
			r.x = 0;
			r.width = Math.ceil(FlxG.width * sx) + 4;
			_scrollRect.scrollRect = r;
			_scrollRect.x = (-0.5 * width - hudMargin) * sx;
		}
	}

	inline function applyWideViewMargin()
	{
		if (WidescreenUtil.isWide())
		{
			var hudMargin = Math.max(0.0, (FlxG.width - width) * 0.5);
			var effectiveScale = Math.max(0.05, scaleX);
			viewMarginX = (0.5 * width * (scaleX - initialZoom) / effectiveScale) - (hudMargin * initialZoom / effectiveScale);
		}
		else
		{
			calcMarginX();
		}
	}
}

@:access(flixel.FlxBasic)
class WideVideoWingManager
{
	var pairs:Map<FlxSprite, VideoWingPair> = new Map();
	var ownedSprites:Map<FlxBasic, Bool> = new Map();
	var _found:Array<FlxSprite> = [];
	var _active:Map<FlxSprite, Bool> = new Map();

	public function new() {}

	public function sync(state:flixel.FlxState)
	{
		#if (hxvlc || VIDEOS_ALLOWED)
		if (state == null || state.members == null || !WidescreenUtil.isWide())
			return;

		_found.resize(0);
		_active.clear();

		for (m in state.members)
		{
			if (m == null || !m.exists || ownedSprites.exists(m))
				continue;
			if (Std.isOfType(m, hxvlc.flixel.FlxVideoSprite) || Std.isOfType(m, backend.VideoSpriteManager))
				_found.push(cast m);
		}

		for (v in _found)
		{
			if (!v.visible || v.alpha <= 0.001 || v.graphic == null || v.graphic.bitmap == null || v.frameWidth <= 1 || v.frameHeight <= 1)
				continue;

			var cams = (v._cameras != null && v._cameras.length > 0)
				? v._cameras
				: ((v.cameras != null && v.cameras.length > 0) ? v.cameras : (v.camera != null ? [v.camera] : null));
			var srcCam:FlxCamera = (cams != null && cams.length > 0) ? cams[0] : FlxG.camera;
			if (srcCam == null || Std.isOfType(srcCam, WideHudCamera))
				continue;

			var camW:Float = (srcCam.width > 0) ? srcCam.width : FlxG.width;
			var camH:Float = (srcCam.height > 0) ? srcCam.height : FlxG.height;
			if (camW <= WidescreenUtil.BASE_WIDTH + 8)
				continue;

			var vw = Math.max(v.width, v.frameWidth * Math.abs(v.scale.x));
			var vh = Math.max(v.height, v.frameHeight * Math.abs(v.scale.y));
			if (vw < 480 || vh < 270 || vw >= camW - 12)
				continue;

			var tracked:Bool = pairs.exists(v);
			var nearLeft = (v.x >= -24 && v.x <= 24);
			var alreadyCentered = Math.abs(v.x - (camW - vw) * 0.5) <= 24;
			if (!tracked && !nearLeft && !alreadyCentered)
				continue;

			v.x = (camW - vw) * 0.5;
			if (vh < camH - 12 && (tracked || (v.y >= -24 && v.y <= 24)))
				v.y = (camH - vh) * 0.5;

			var leftW:Float = v.x > 0 ? (v.x + 2.0) : 0.0;
			var rightX = v.x + vw - 2.0;
			var rightW:Float = (camW - (v.x + vw)) > 0 ? (camW - rightX + 2.0) : 0.0;
			if (leftW <= 0 && rightW <= 0)
				continue;

			_active.set(v, true);
			var pair = pairs.get(v);
			if (pair == null)
			{
				pair = createPair(state, v, srcCam);
				if (pair != null)
					pairs.set(v, pair);
			}
			if (pair != null)
				updatePair(pair, srcCam, camW, camH, leftW, rightX, rightW);
		}

		var toRemove:Array<FlxSprite> = [];
		for (v => pair in pairs)
		{
			if (!_active.exists(v))
			{
				pair.leftFloor.visible = false;
				pair.rightFloor.visible = false;
				pair.leftWing.visible = false;
				pair.rightWing.visible = false;
				if (!v.exists)
					toRemove.push(v);
			}
		}
		for (v in toRemove)
		{
			var pair = pairs.get(v);
			if (pair != null)
			{
				for (s in [pair.leftFloor, pair.rightFloor, pair.leftWing, pair.rightWing])
				{
					ownedSprites.remove(s);
					state.remove(s, true);
					s.destroy();
				}
				pairs.remove(v);
			}
		}
		#end
	}

	function createPair(state:flixel.FlxState, src:FlxSprite, cam:FlxCamera):VideoWingPair
	{
		var lf = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		var rf = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		var lw = new FlxSprite();
		var rw = new FlxSprite();
		var ls = new AmbientGlassShader();
		var rs = new AmbientGlassShader();

		var insertIdx:Int = state.members.indexOf(src);
		if (insertIdx < 0) insertIdx = 0;

		for (s in [lf, rf, lw, rw])
		{
			s.scrollFactor.set();
			s.cameras = [cam];
			ownedSprites.set(s, true);
			state.insert(insertIdx, s);
			insertIdx++;
		}
		lw.shader = ls;
		rw.shader = rs;
		return {
			src: src,
			targetEdgeCam: cam,
			leftFloor: lf,
			rightFloor: rf,
			leftWing: lw,
			rightWing: rw,
			leftShader: ls,
			rightShader: rs,
			lastGraphic: null
		};
	}

	static inline function placeWing(spr:FlxSprite, x:Float, y:Float, w:Float, h:Float)
	{
		spr.setPosition(x, y);
		if (spr.frameWidth > 0 && spr.frameHeight > 0)
		{
			spr.scale.set(w / spr.frameWidth, h / spr.frameHeight);
			spr.centerOrigin();
			spr.updateHitbox();
		}
	}

	function updatePair(pair:VideoWingPair, cam:FlxCamera, camW:Float, camH:Float, leftW:Float, rightX:Float, rightW:Float)
	{
		var src = pair.src;
		if (pair.targetEdgeCam != cam)
		{
			pair.targetEdgeCam = cam;
			for (s in [pair.leftFloor, pair.rightFloor, pair.leftWing, pair.rightWing])
				s.cameras = [cam];
		}

		if (pair.lastGraphic != src.graphic)
		{
			pair.leftWing.loadGraphic(src.graphic);
			pair.rightWing.loadGraphic(src.graphic);
			pair.leftWing.shader = pair.leftShader;
			pair.rightWing.shader = pair.rightShader;
			pair.lastGraphic = src.graphic;
		}

		var pad:Float = 64;
		var marginFrac = leftW / camW;
		var vw:Float = src.graphic.width;
		var vh:Float = src.graphic.height;

		if (leftW > 0 && pair.leftWing.frameWidth > 0 && pair.leftWing.frameHeight > 0)
		{
			pair.leftFloor.visible = true;
			placeWing(pair.leftFloor, -pad, -pad, leftW + pad, camH + pad * 2);
			pair.leftFloor.alpha = src.alpha;

			pair.leftWing.visible = true;
			placeWing(pair.leftWing, -pad, 0, leftW + pad, camH);
			pair.leftWing.alpha = src.alpha;
			pair.leftWing.antialiasing = true;
			WidescreenUtil.applyCoverShaderParams(pair.leftShader, vw, vh, 0.0, marginFrac, 0.062, 1.46, 0.62);
		}
		else
		{
			pair.leftFloor.visible = false;
			pair.leftWing.visible = false;
		}

		if (rightW > 0 && pair.rightWing.frameWidth > 0 && pair.rightWing.frameHeight > 0)
		{
			pair.rightFloor.visible = true;
			placeWing(pair.rightFloor, rightX, -pad, rightW + pad, camH + pad * 2);
			pair.rightFloor.alpha = src.alpha;

			pair.rightWing.visible = true;
			placeWing(pair.rightWing, rightX, 0, rightW + pad, camH);
			pair.rightWing.alpha = src.alpha;
			pair.rightWing.antialiasing = true;
			WidescreenUtil.applyCoverShaderParams(pair.rightShader, vw, vh, 1.0 - marginFrac, 1.0, 0.062, 1.46, 0.62);
		}
		else
		{
			pair.rightFloor.visible = false;
			pair.rightWing.visible = false;
		}
	}

	public function destroy(?state:flixel.FlxState)
	{
		for (_ => pair in pairs)
		{
			for (s in [pair.leftFloor, pair.rightFloor, pair.leftWing, pair.rightWing])
			{
				ownedSprites.remove(s);
				if (state != null) state.remove(s, true);
				if (s != null) s.destroy();
			}
		}
		pairs.clear();
		ownedSprites.clear();
		_found.resize(0);
		_active.clear();
	}
}
