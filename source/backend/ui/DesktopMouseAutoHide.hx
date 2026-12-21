package backend.ui;

import backend.ClientPrefs;
import flixel.FlxG;
import flixel.tweens.FlxEase;
import openfl.display.BitmapData;
import openfl.ui.Mouse;

class DesktopMouseAutoHide
{
	public static inline final IDLE_HIDE_SEC:Float = 2.2;
	static inline final FADE_OUT_SEC:Float = 0.48;
	static inline final FADE_IN_SEC:Float = 0.24;

	static var _initialized:Bool = false;
	#if !mobile
	static var _customCursorBmp:BitmapData = null;
	static var _customCursorLoaded:Bool = false;
	static var _idleSec:Float = 0.0;
	static var _lastStamp:Float = -1.0;
	static var _lastX:Float = -99999.0;
	static var _lastY:Float = -99999.0;
	static var _wasMouseVisible:Bool = false;
	static var _animProgress:Float = 1.0; // 0.0 = fully hidden, 1.0 = fully shown
	static var _startProg:Float = 1.0;
	static var _targetProg:Float = 1.0;
	static var _tweenT:Float = 1.0;
	static var _tweenDur:Float = 0.28;
	static var _hiddenByIdle:Bool = false;
	static var _sysHidden:Bool = false;
	#end

	public static function initialize()
	{
		if (_initialized) return;
		_initialized = true;
		#if !mobile
		ensureCursorLoaded();
		FlxG.signals.preUpdate.add(onPreUpdate);
		FlxG.signals.postUpdate.add(onPostUpdate);
		FlxG.signals.preDraw.add(onPostUpdate);
		FlxG.signals.postStateSwitch.add(onPostStateSwitch);
		#end
	}

	public static function ensureCursorLoaded()
	{
		#if (!mobile && FLX_MOUSE)
		if (!_initialized)
		{
			initialize();
			return;
		}
		try
		{
			if (FlxG.mouse == null) return;
			if (FlxG.mouse.useSystemCursor)
				FlxG.mouse.useSystemCursor = false;

			if (_customCursorBmp == null || @:privateAccess !_customCursorBmp.__isValid || _customCursorBmp.width <= 0)
			{
				_customCursorBmp = null;
				var rawBytes = haxe.Resource.getBytes('uli_desktop_cursor');
				if (rawBytes != null && rawBytes.length > 0)
					_customCursorBmp = BitmapData.fromBytes(rawBytes);
				if (_customCursorBmp == null && openfl.utils.Assets.exists('assets/shared/images/ui/cursor.png', IMAGE))
					_customCursorBmp = openfl.utils.Assets.getBitmapData('assets/shared/images/ui/cursor.png', false);
			}

			var cur = FlxG.mouse.cursor;
			var needsLoad:Bool = !_customCursorLoaded
				|| cur == null
				|| cur.bitmapData == null
				|| @:privateAccess !cur.bitmapData.__isValid
				|| cur.bitmapData.width <= 0
				|| (_customCursorBmp != null && cur.bitmapData != _customCursorBmp);

			if (needsLoad)
			{
				if (_customCursorBmp != null)
				{
					FlxG.mouse.load(_customCursorBmp, 1.0, -2, -2);
					if (FlxG.mouse.cursor != null)
						FlxG.mouse.cursor.smoothing = true;
					_customCursorLoaded = true;
				}
				else
				{
					FlxG.mouse.load(null);
					_customCursorLoaded = false;
				}
			}
			else if (cur != null && !cur.smoothing)
			{
				cur.smoothing = true;
			}
		}
		catch (_:Dynamic) {}
		#end
	}

	#if !mobile
	static function onPostStateSwitch()
	{
		ensureCursorLoaded();
		_wasMouseVisible = (FlxG.mouse != null && FlxG.mouse.visible);
		if (_wasMouseVisible && !_hiddenByIdle)
		{
			_animProgress = 0.0;
			startTween(1.0, FADE_IN_SEC);
		}
		applyVisual();
	}

	static function startTween(target:Float, dur:Float)
	{
		if (_targetProg == target && _tweenT < 1.0) return;
		if (Math.abs(_animProgress - target) < 0.005 && _targetProg == target)
		{
			_animProgress = target;
			_tweenT = 1.0;
			return;
		}
		_startProg = _animProgress;
		_targetProg = target;
		_tweenT = 0.0;
		_tweenDur = dur > 0.01 ? dur : 0.24;
	}

	static function applyVisual()
	{
		if (FlxG.mouse == null) return;
		if (!FlxG.mouse.visible)
		{
			if (FlxG.mouse.cursorContainer != null)
			{
				FlxG.mouse.cursorContainer.alpha = 1.0;
				FlxG.mouse.cursorContainer.scaleX = 1.0;
				FlxG.mouse.cursorContainer.scaleY = 1.0;
				FlxG.mouse.cursorContainer.rotation = 0.0;
			}
			if (FlxG.mouse.cursor != null)
			{
				FlxG.mouse.cursor.alpha = 1.0;
				FlxG.mouse.cursor.y = -2.0;
			}
			_sysHidden = false;
			return;
		}

		if (FlxG.mouse.useSystemCursor)
		{
			var wantHide = (_hiddenByIdle && _animProgress <= 0.02);
			if (wantHide && !_sysHidden)
			{
				try Mouse.hide() catch (_:Dynamic) {}
				_sysHidden = true;
			}
			else if (!wantHide && _sysHidden)
			{
				try Mouse.show() catch (_:Dynamic) {}
				_sysHidden = false;
			}
			return;
		}

		var c = FlxG.mouse.cursorContainer;
		if (c == null) return;
		var cur = FlxG.mouse.cursor;
		var reduced:Bool = (ClientPrefs.data != null && ClientPrefs.data.reduceMotion);
		if (_animProgress <= 0.01 && _hiddenByIdle)
		{
			c.alpha = 0.0;
			c.scaleX = reduced ? 1.0 : 0.42;
			c.scaleY = reduced ? 1.0 : 0.42;
			c.rotation = reduced ? 0.0 : -18.0;
			c.visible = false;
			if (cur != null)
			{
				cur.alpha = 0.0;
				cur.y = reduced ? -2.0 : 4.0;
			}
		}
		else
		{
			var p:Float = _animProgress;
			var clampedAlpha = Math.max(0.0, Math.min(1.0, p));
			var sc:Float = reduced ? 1.0 : Math.max(0.42, 0.42 + 0.58 * p);
			var rot:Float = reduced ? 0.0 : (-18.0 * (1.0 - clampedAlpha));
			var slideY:Float = reduced ? 0.0 : (6.0 * (1.0 - clampedAlpha));
			c.visible = true;
			c.alpha = clampedAlpha;
			c.scaleX = sc;
			c.scaleY = sc;
			c.rotation = rot;
			if (cur != null)
			{
				cur.alpha = 1.0;
				cur.y = -2.0 + slideY;
			}
		}
	}

	static function onPreUpdate()
	{
		if (FlxG.mouse == null) return;
		ensureCursorLoaded();

		var isVis:Bool = FlxG.mouse.visible;
		if (!isVis)
		{
			_wasMouseVisible = false;
			_idleSec = 0.0;
			_hiddenByIdle = false;
			_animProgress = 1.0;
			_targetProg = 1.0;
			_tweenT = 1.0;
			applyVisual();
			return;
		}

		var nowStamp:Float = haxe.Timer.stamp();
		var dt:Float = (_lastStamp > 0.0) ? (nowStamp - _lastStamp) : FlxG.elapsed;
		_lastStamp = nowStamp;
		if (dt < 0.0 || dt > 0.25) dt = 0.016;

		var mx:Float = (FlxG.game != null) ? FlxG.game.mouseX : FlxG.mouse.screenX;
		var my:Float = (FlxG.game != null) ? FlxG.game.mouseY : FlxG.mouse.screenY;
		var firstSample = (_lastX < -90000.0);
		var moved = !firstSample && (Math.abs(mx - _lastX) + Math.abs(my - _lastY) >= 1.5);
		var interacted = FlxG.mouse.pressed
			|| FlxG.mouse.pressedRight
			|| FlxG.mouse.pressedMiddle
			|| FlxG.mouse.justPressed
			|| FlxG.mouse.justPressedRight
			|| FlxG.mouse.wheel != 0;

		_lastX = mx;
		_lastY = my;

		if (!_wasMouseVisible)
		{
			_wasMouseVisible = true;
			_idleSec = 0.0;
			_hiddenByIdle = false;
			_animProgress = 0.0;
			startTween(1.0, FADE_IN_SEC);
		}
		else if (moved || interacted)
		{
			_idleSec = 0.0;
			if (_hiddenByIdle || _targetProg < 0.99)
			{
				_hiddenByIdle = false;
				startTween(1.0, FADE_IN_SEC);
			}
		}
		else if (!GamepadUiCursor.isActive())
		{
			_idleSec += dt;
			if (!_hiddenByIdle && _idleSec >= IDLE_HIDE_SEC)
			{
				_hiddenByIdle = true;
				startTween(0.0, FADE_OUT_SEC);
			}
		}

		if (_tweenT < 1.0)
		{
			_tweenT = Math.min(1.0, _tweenT + dt / _tweenDur);
			var reduced:Bool = (ClientPrefs.data != null && ClientPrefs.data.reduceMotion);
			var eased:Float = reduced
				? FlxEase.sineInOut(_tweenT)
				: ((_targetProg > _startProg) ? FlxEase.backOut(_tweenT) : FlxEase.quartInOut(_tweenT));
			_animProgress = _startProg + (_targetProg - _startProg) * eased;
			if (_targetProg <= 0.01 && _animProgress < 0.0) _animProgress = 0.0;
		}

		applyVisual();
	}

	static function onPostUpdate()
	{
		// re-apply transform after state.update so any state calling FlxG.mouse.visible = true
		// never snaps cursorContainer visible/alpha 1.0 without the smooth tween
		applyVisual();
	}
	#end
}
