package backend.ui;

import flixel.FlxG;
import flixel.input.gamepad.FlxGamepad;
import flixel.input.gamepad.FlxGamepadInputID;
import flixel.math.FlxMath;
import openfl.Lib;
import openfl.display.Sprite;

typedef GamepadUiRect =
{
	var x:Float;
	var y:Float;
	var w:Float;
	var h:Float;
}

class GamepadUiCursor
{
	public static var active:Bool = false;
	public static var x:Float = 640;
	public static var y:Float = 360;
	public static var justPressed:Bool = false;
	public static var pressed:Bool = false;
	public static var justReleased:Bool = false;
	public static var wheelDelta:Int = 0;

	static var _initialized:Bool = false;
	static var _widgets:Array<GamepadUiRect> = [];
	static var _prevWidgets:Array<GamepadUiRect> = [];
	static var _widgetCount:Int = 0;
	static var _prevWidgetCount:Int = 0;
	static var _overlay:Sprite = null;
	static var _lastMouseX:Float = -9999;
	static var _lastMouseY:Float = -9999;
	static var _scrollRepeatTimer:Float = 0;
	static var _dpadRepeatTimer:Float = 0;
	static var _dpadHeldDir:Int = -1;
	static var _wasPressed:Bool = false;

	public static function init()
	{
		if (_initialized) return;
		_initialized = true;
		x = FlxG.width * 0.5;
		y = FlxG.height * 0.5;
		FlxG.signals.preUpdate.add(onPreUpdate);
		FlxG.signals.postDraw.add(onPostDraw);
	}

	public static inline function isActive():Bool
		return active && _prevWidgetCount > 0;

	public static function registerWidget(rx:Float, ry:Float, rw:Float, rh:Float)
	{
		if (rw <= 2 || rh <= 2) return;
		if (_widgetCount < _widgets.length)
		{
			var r = _widgets[_widgetCount];
			r.x = rx;
			r.y = ry;
			r.w = rw;
			r.h = rh;
		}
		else
		{
			_widgets.push({x: rx, y: ry, w: rw, h: rh});
		}
		_widgetCount++;
	}

	static function ensureOverlay()
	{
		if (_overlay != null || Lib.current == null || Lib.current.stage == null) return;
		_overlay = new Sprite();
		_overlay.mouseEnabled = false;
		_overlay.mouseChildren = false;
		_overlay.visible = false;
		redrawCursorOverlay(false);
		Lib.current.stage.addChild(_overlay);
	}

	static var _lastDrawnPressed:Bool = false;

	static function redrawCursorOverlay(isDown:Bool)
	{
		if (_overlay == null) return;
		_lastDrawnPressed = isDown;
		var g = _overlay.graphics;
		g.clear();
		var outerR:Float = isDown ? 11.0 : 13.5;
		g.beginFill(0x050810, 0.55);
		g.drawCircle(0, 0, outerR + 3.0);
		g.endFill();
		g.lineStyle(2.6, isDown ? 0x5CC8FF : 0x2F81F7, 0.96);
		g.beginFill(0x2F81F7, isDown ? 0.36 : 0.16);
		g.drawCircle(0, 0, outerR);
		g.endFill();
		// bright center precision dot
		g.lineStyle();
		g.beginFill(0xFFFFFF, 0.98);
		g.drawCircle(0, 0, isDown ? 3.2 : 3.8);
		g.endFill();
	}

	static function onPreUpdate()
	{
		// swap current frame's registered widgets into _prevWidgets for zero-GC spatial snapping
		var tmp = _prevWidgets;
		_prevWidgets = _widgets;
		_widgets = tmp;
		_prevWidgetCount = _widgetCount;
		_widgetCount = 0;

		justPressed = false;
		justReleased = false;
		wheelDelta = 0;

		if (_prevWidgetCount <= 0 || FlxG.gamepads == null || FlxG.gamepads.numActiveGamepads <= 0)
		{
			if (active)
			{
				active = false;
				pressed = false;
				_wasPressed = false;
			}
			if (_overlay != null) _overlay.visible = false;
			return;
		}

		#if FLX_TOUCH
		if (FlxG.touches != null && FlxG.touches.justStarted().length > 0)
		{
			active = false;
			pressed = false;
			_wasPressed = false;
			if (_overlay != null) _overlay.visible = false;
			return;
		}
		#end
		if (FlxG.mouse != null)
		{
			if (_lastMouseX > -9000 && (Math.abs(FlxG.mouse.screenX - _lastMouseX) > 3 || Math.abs(FlxG.mouse.screenY - _lastMouseY) > 3))
			{
				if (active)
				{
					active = false;
					pressed = false;
					_wasPressed = false;
				}
			}
			_lastMouseX = FlxG.mouse.screenX;
			_lastMouseY = FlxG.mouse.screenY;
		}

		var dt = Math.min(FlxG.elapsed > 0 ? FlxG.elapsed : (1.0 / 60.0), 0.05);
		var gp:FlxGamepad = FlxG.gamepads.lastActive;
		if (gp == null) gp = FlxG.gamepads.firstActive;
		if (gp == null)
		{
			if (_overlay != null) _overlay.visible = false;
			return;
		}

		// left analog stick smooth cursor movement
		var lx:Float = gp.analog.value.LEFT_STICK_X;
		var ly:Float = gp.analog.value.LEFT_STICK_Y;
		var mag = Math.sqrt(lx * lx + ly * ly);
		if (mag > 0.22)
		{
			if (!active)
			{
				active = true;
				x = FlxMath.bound(x, 8, FlxG.width - 8);
				y = FlxMath.bound(y, 8, FlxG.height - 8);
			}
			var norm = (mag - 0.22) / 0.78;
			var speed = 760.0 * norm * norm;
			x = FlxMath.bound(x + (lx / mag) * speed * dt, 4, FlxG.width - 4);
			y = FlxMath.bound(y + (ly / mag) * speed * dt, 4, FlxG.height - 4);
		}

		// d-Pad smart directional widget snapping (0=left, 1=down, 2=up, 3=right)
		var dirJust = -1;
		if (gp.justPressed.DPAD_LEFT) dirJust = 0;
		else if (gp.justPressed.DPAD_DOWN) dirJust = 1;
		else if (gp.justPressed.DPAD_UP) dirJust = 2;
		else if (gp.justPressed.DPAD_RIGHT) dirJust = 3;

		var dirHeld = -1;
		if (gp.pressed.DPAD_LEFT) dirHeld = 0;
		else if (gp.pressed.DPAD_DOWN) dirHeld = 1;
		else if (gp.pressed.DPAD_UP) dirHeld = 2;
		else if (gp.pressed.DPAD_RIGHT) dirHeld = 3;

		if (dirJust >= 0)
		{
			var wasActive:Bool = active;
			active = true;
			_dpadHeldDir = dirJust;
			_dpadRepeatTimer = 0.34;
			snapToWidget(dirJust, !wasActive);
		}
		else if (dirHeld >= 0 && dirHeld == _dpadHeldDir && active)
		{
			_dpadRepeatTimer -= dt;
			if (_dpadRepeatTimer <= 0)
			{
				_dpadRepeatTimer = 0.13;
				snapToWidget(dirHeld, false);
			}
		}
		else
		{
			_dpadHeldDir = -1;
		}

		// a button activates cursor (if not active yet, snap to nearest widget) and clicks
		var aNow:Bool = gp.pressed.A;
		if (gp.justPressed.A)
		{
			if (!active)
			{
				active = true;
				snapToWidget(-1, true);
			}
		}
		if (active)
		{
			justPressed = (!_wasPressed && aNow);
			justReleased = (_wasPressed && !aNow);
			pressed = aNow;
			_wasPressed = aNow;
		}
		else
		{
			pressed = false;
			_wasPressed = false;
		}

		// right analog stick Y or L1/R1 scroll support
		var ry:Float = gp.analog.value.RIGHT_STICK_Y;
		if (gp.justPressed.LEFT_SHOULDER)
			wheelDelta = 1;
		else if (gp.justPressed.RIGHT_SHOULDER)
			wheelDelta = -1;
		else if (Math.abs(ry) > 0.45)
		{
			_scrollRepeatTimer -= dt;
			if (_scrollRepeatTimer <= 0)
			{
				_scrollRepeatTimer = 0.14;
				wheelDelta = (ry < 0) ? 1 : -1;
			}
		}
		else
		{
			_scrollRepeatTimer = 0;
		}
	}

	static function snapToWidget(dir:Int, firstSnap:Bool)
	{
		if (_prevWidgetCount <= 0) return;

		var bestIdx = -1;
		var bestScore = 1e12;

		if (firstSnap || dir < 0)
		{
			// snap to nearest widget to current cursor (or top-leftmost primary widget)
			for (i in 0..._prevWidgetCount)
			{
				var r = _prevWidgets[i];
				var cx = r.x + r.w * 0.5;
				var cy = r.y + r.h * 0.5;
				var d:Float = (cx - x) * (cx - x) + (cy - y) * (cy - y);
				if (d < bestScore)
				{
					bestScore = d;
					bestIdx = i;
				}
			}
		}
		else
		{
			for (i in 0..._prevWidgetCount)
			{
				var r = _prevWidgets[i];
				var cx = r.x + r.w * 0.5;
				var cy = r.y + r.h * 0.5;
				if (x >= r.x && x <= r.x + r.w && y >= r.y && y <= r.y + r.h)
					continue;
				var dx:Float = cx - x;
				var dy:Float = cy - y;
				var primary:Float = switch (dir)
				{
					case 0: -dx;
					case 1: dy;
					case 2: -dy;
					default: dx;
				};
				if (primary <= 6.0) continue;
				var perp:Float = (dir == 0 || dir == 3) ? Math.abs(dy) : Math.abs(dx);
				var score = primary + perp * 2.4;
				if (score < bestScore)
				{
					bestScore = score;
					bestIdx = i;
				}
			}
		}

		if (bestIdx >= 0)
		{
			var target = _prevWidgets[bestIdx];
			x = FlxMath.bound(target.x + target.w * 0.5, 4, FlxG.width - 4);
			y = FlxMath.bound(target.y + target.h * 0.5, 4, FlxG.height - 4);
		}
	}

	static function onPostDraw()
	{
		if (!isActive())
		{
			if (_overlay != null) _overlay.visible = false;
			return;
		}
		ensureOverlay();
		if (_overlay == null || Lib.current == null || Lib.current.stage == null) return;

		if (_lastDrawnPressed != pressed)
			redrawCursorOverlay(pressed);

		// keep overlay on top of FlxGame & map Flixel game coordinates to OpenFL stage pixels
		var st = Lib.current.stage;
		if (st.getChildIndex(_overlay) != st.numChildren - 1)
			st.setChildIndex(_overlay, st.numChildren - 1);

		var sx:Float = (FlxG.game != null) ? (FlxG.game.x + x * FlxG.scaleMode.scale.x) : x;
		var sy:Float = (FlxG.game != null) ? (FlxG.game.y + y * FlxG.scaleMode.scale.y) : y;
		_overlay.x = sx;
		_overlay.y = sy;
		_overlay.visible = true;
	}
}
