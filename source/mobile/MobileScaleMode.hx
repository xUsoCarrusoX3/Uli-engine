package mobile;

import flixel.FlxG;
import flixel.system.scaleModes.BaseScaleMode;

@:access(flixel.FlxG)
@:access(flixel.FlxCamera)
class MobileScaleMode extends BaseScaleMode
{
	public static var enableDesktopWidescreen:Bool = false;

	static inline final MAX_WIDE_RATIO:Float = 2.4;

	var _prevMeasureW:Int = 0;
	var _prevMeasureH:Int = 0;
	var _isLetterboxed:Bool = false;

	override public function onMeasure(Width:Int, Height:Int)
	{
		if (Width <= 0 || Height <= 0)
			return;

		_prevMeasureW = FlxG.width;
		_prevMeasureH = FlxG.height;

		var desktopLocked169:Bool = #if mobile false #else !enableDesktopWidescreen #end;
		var is169:Bool = desktopLocked169 || (ClientPrefs.data != null && ClientPrefs.data.wideScreen169);
		var targetRatio = FlxG.initialWidth / FlxG.initialHeight;
		var screenRatio = Width / Height;

		// never expand FlxG.height above initialHeight (720): every menu, WideHudCamera
		if (is169 || screenRatio < targetRatio - 0.01)
		{
			FlxG.width = FlxG.initialWidth;
			FlxG.height = FlxG.initialHeight;
			_isLetterboxed = (is169 && Math.abs(screenRatio - targetRatio) > 0.01) || (screenRatio < targetRatio - 0.01);
		}
		else if (Math.abs(screenRatio - targetRatio) <= 0.01)
		{
			// near-16:9 desktop/laptop resolutions (e.g. 1366x768): keep exact 1280x720
			FlxG.width = FlxG.initialWidth;
			FlxG.height = FlxG.initialHeight;
			_isLetterboxed = false;
		}
		else if (screenRatio <= MAX_WIDE_RATIO + 0.01)
		{
			// wider than 16:9 up to ultrawide (20:9 / 21:9): keep 720p height, expand width
			FlxG.height = FlxG.initialHeight;
			var w = Math.round(FlxG.initialHeight * screenRatio);
			if (w < FlxG.initialWidth) w = FlxG.initialWidth;
			FlxG.width = w;
			_isLetterboxed = false;
		}
		else
		{
			// beyond 2.4:1 (e.g. 32:9 or flat dragged slits): clamp logical width and pillarbox
			FlxG.height = FlxG.initialHeight;
			FlxG.width = Math.round(FlxG.initialHeight * MAX_WIDE_RATIO);
			_isLetterboxed = true;
		}

		updateGameSize(Width, Height);
		updateDeviceSize(Width, Height);
		updateScaleOffset();
		syncCameras();
		updateGamePosition();
	}

	override function updateGameSize(Width:Int, Height:Int)
	{
		if (_isLetterboxed)
		{
			var uniformScale = Math.min(Width / FlxG.width, Height / FlxG.height);
			var gw = Math.floor(FlxG.width * uniformScale);
			var gh = Math.floor(FlxG.height * uniformScale);
			// keep viewport dimensions even so camera half-extents (_scrollRect.x = -0.5 * gw)
			// land on exact integer pixels and never trigger half-pixel FBO offset rounding
			if (gw > 2 && (gw & 1) == 1) gw -= 1;
			if (gh > 2 && (gh & 1) == 1) gh -= 1;
			if (gw < 2) gw = 2;
			if (gh < 2) gh = 2;
			gameSize.set(gw, gh);
		}
		else
		{
			gameSize.set(Width, Height);
		}
	}

	function syncCameras()
	{
		// must run after updateScaleOffset so FlxCamera.updateScrollRect uses the updated
		// scale.x/y instead of the previous window size's scale. also pad non-PsychCamera
		inline function isFullscreenCam(cam:flixel.FlxCamera):Bool
		{
			if (cam.x != 0 || cam.y != 0)
				return false;
			if (cam.width == FlxG.width && cam.height == FlxG.height)
				return true;
			if (_prevMeasureW > 0 && _prevMeasureH > 0 && cam.width == _prevMeasureW && cam.height == _prevMeasureH)
				return true;
			if (cam.width >= FlxG.initialWidth && cam.height == FlxG.initialHeight)
				return true;
			return false;
		}

		inline function syncCam(cam:flixel.FlxCamera)
		{
			if (cam == null)
				return;
			if (Std.isOfType(cam, backend.WidescreenUtil.WideHudCamera))
			{
				var wideCam:backend.WidescreenUtil.WideHudCamera = cast cam;
				wideCam.onResize();
				return;
			}
			var fullCam:Bool = isFullscreenCam(cam);
			if (fullCam)
				cam.setSize(FlxG.width, FlxG.height);
			cam.updateFlashOffset();
			cam.updateScrollRect();
			cam.updateInternalSpritePositions();
			cam.updateFlashSpritePosition();
			if (fullCam && !Std.isOfType(cam, backend.PsychCamera) && cam._scrollRect != null && cam._scrollRect.scrollRect != null)
			{
				var r = cam._scrollRect.scrollRect;
				r.width = Math.ceil(r.width) + 4;
				r.height = Math.ceil(r.height) + 4;
				cam._scrollRect.scrollRect = r;
			}
		}

		if (FlxG.cameras != null && FlxG.cameras.list != null)
		{
			for (cam in FlxG.cameras.list)
				syncCam(cam);
		}
		else if (FlxG.camera != null)
		{
			syncCam(FlxG.camera);
		}
	}

	override function updateScaleOffset()
	{
		if (_isLetterboxed)
		{
			var s = Math.min(gameSize.x / FlxG.width, gameSize.y / FlxG.height);
			scale.set(s, s);
			// 1-2px wider/taller than FlxG.width * scale.x
			var exactW = Std.int(Math.max(2, Math.floor(FlxG.width * s)));
			var exactH = Std.int(Math.max(2, Math.floor(FlxG.height * s)));
			gameSize.set(exactW, exactH);
			offset.set(Math.floor((deviceSize.x - gameSize.x) * 0.5), Math.floor((deviceSize.y - gameSize.y) * 0.5));
		}
		else
		{
			scale.set(gameSize.x / FlxG.width, gameSize.y / FlxG.height);
			offset.set(0, 0);
		}
	}

	override function updateGamePosition()
	{
		if (FlxG.game == null)
			return;
		FlxG.game.x = offset.x;
		FlxG.game.y = offset.y;
		// Flixel keeps FlxG.game at unscaled (1, 1) while each FlxCamera applies FlxG.scaleMode.scale
		var sr = FlxG.game.scrollRect;
		if (sr == null)
			sr = new openfl.geom.Rectangle(0, 0, gameSize.x, gameSize.y);
		else
			sr.setTo(0, 0, gameSize.x, gameSize.y);
		FlxG.game.scrollRect = sr;
	}
}
