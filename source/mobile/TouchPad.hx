package mobile;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.input.keyboard.FlxKey;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import openfl.display.BitmapData;
import openfl.display.CapsStyle;
import openfl.display.GradientType;
import openfl.display.JointStyle;
import openfl.display.Shape;
import openfl.geom.Matrix;

class TouchPad extends FlxSpriteGroup
{
	public static var current:TouchPad = null;
	private static var stack:Array<TouchPad> = [];

	private var buttons:Array<TouchButton> = [];
	private var justPressedMap:Map<String, Bool> = new Map();
	private var pressedMap:Map<String, Bool> = new Map();
	private var justReleasedMap:Map<String, Bool> = new Map();
	private var injectedFlxKeys:Map<Int, Bool> = new Map();
	private var skipNextJustPressed:Bool = true;
	private var _skipNextUpdate:Bool = false;
	private var _deactivated:Bool = false;
	private var _padAutoHideAlpha:Float = 1.0;

	public function new()
	{
		super();
		scrollFactor.set();

		buildButtons();

		stack.push(this);
		current = this;
	}

	private static inline final DPAD_SIZE:Int = 86;
	private static inline final ACTION_SIZE:Int = 92;
	private static inline final PAD_X:Int = 32;
	private static inline final PAD_BOTTOM:Int = 26;
	private static inline final DPAD_STEP:Int = 80;

	private var dpadHalo:FlxSprite;

	private function buildButtons()
	{
		var bottomDpadY:Float = FlxG.height - PAD_BOTTOM - DPAD_SIZE;
		var dpadCenterX = PAD_X + DPAD_STEP + DPAD_SIZE * 0.5;
		var dpadCenterY = bottomDpadY - DPAD_STEP + DPAD_SIZE * 0.5;

		// subtle MIUIX HyperOS frosted circular halo uniting the 4 directional buttons
		var haloDiam:Int = DPAD_SIZE + DPAD_STEP * 2 + 20;
		var haloBmp = new BitmapData(haloDiam, haloDiam, true, 0x00000000);
		var hShape = new Shape();
		var hr = haloDiam * 0.5;
		hShape.graphics.beginFill(0x0D1018, 0.34);
		hShape.graphics.drawCircle(hr, hr, hr - 2);
		hShape.graphics.endFill();
		hShape.graphics.lineStyle(1.2, 0xFFFFFF, 0.09);
		hShape.graphics.drawCircle(hr, hr, hr - 2);
		haloBmp.draw(hShape, null, null, null, null, true);

		dpadHalo = new FlxSprite(dpadCenterX - hr, dpadCenterY - hr, haloBmp);
		dpadHalo.scrollFactor.set();
		dpadHalo.antialiasing = ClientPrefs.data.antialiasing;
		add(dpadHalo);

		// left-side symmetric MIUIX D-Pad (HyperOS cobalt blue accent)
		addButton('ui_left', '<', PAD_X, bottomDpadY - DPAD_STEP, DPAD_SIZE, 0xFF277AF7, false);
		addButton('ui_down', 'v', PAD_X + DPAD_STEP, bottomDpadY, DPAD_SIZE, 0xFF277AF7, false);
		addButton('ui_up', '^', PAD_X + DPAD_STEP, bottomDpadY - DPAD_STEP * 2, DPAD_SIZE, 0xFF277AF7, false);
		addButton('ui_right', '>', PAD_X + DPAD_STEP * 2, bottomDpadY - DPAD_STEP, DPAD_SIZE, 0xFF277AF7, false);

		// right-side circular MIUIX glass action orbs: a (Accept) & b (Back)
		var rightX:Float = FlxG.width - (PAD_X + 2) - ACTION_SIZE;
		var bottomActionY:Float = FlxG.height - PAD_BOTTOM - ACTION_SIZE;
		addButton('accept', 'A', rightX, bottomActionY - 46, ACTION_SIZE, 0xFF23A55A, true);
		addButton('back', 'B', rightX - ACTION_SIZE - 22, bottomActionY, ACTION_SIZE, 0xFFE5484D, true);
	}

	public function setActionButtonsVisible(showAccept:Bool, showBack:Bool)
	{
		for (btn in buttons)
		{
			if (btn.action == 'accept')
			{
				btn.visible = btn.active = showAccept;
				justPressedMap.set('accept', false);
				pressedMap.set('accept', false);
				justReleasedMap.set('accept', false);
				if (!showAccept)
					releaseInjectedFlxKey(FlxKey.ENTER);
			}
			else if (btn.action == 'back')
			{
				btn.visible = btn.active = showBack;
				justPressedMap.set('back', false);
				pressedMap.set('back', false);
				justReleasedMap.set('back', false);
				if (!showBack)
					releaseInjectedFlxKey(FlxKey.ESCAPE);
			}
		}
	}

	public function reposition()
	{
		var bottomDpadY:Float = FlxG.height - PAD_BOTTOM - DPAD_SIZE;
		var dpadCenterX = PAD_X + DPAD_STEP + DPAD_SIZE * 0.5;
		var dpadCenterY = bottomDpadY - DPAD_STEP + DPAD_SIZE * 0.5;
		if (dpadHalo != null)
		{
			var hr = dpadHalo.width * 0.5;
			dpadHalo.setPosition(dpadCenterX - hr, dpadCenterY - hr);
		}

		var rightX:Float = FlxG.width - (PAD_X + 2) - ACTION_SIZE;
		var bottomActionY:Float = FlxG.height - PAD_BOTTOM - ACTION_SIZE;

		for (btn in buttons)
		{
			switch (btn.action)
			{
				case 'ui_left': btn.setLogicalPosition(PAD_X, bottomDpadY - DPAD_STEP);
				case 'ui_down': btn.setLogicalPosition(PAD_X + DPAD_STEP, bottomDpadY);
				case 'ui_up': btn.setLogicalPosition(PAD_X + DPAD_STEP, bottomDpadY - DPAD_STEP * 2);
				case 'ui_right': btn.setLogicalPosition(PAD_X + DPAD_STEP * 2, bottomDpadY - DPAD_STEP);
				case 'accept': btn.setLogicalPosition(rightX, bottomActionY - 46);
				case 'back': btn.setLogicalPosition(rightX - ACTION_SIZE - 22, bottomActionY);
			}
		}
	}

	public static function repositionAll()
	{
		for (tp in stack)
		{
			if (tp != null)
				tp.reposition();
		}
	}

	private function addButton(action:String, label:String, x:Float, y:Float, size:Int, color:FlxColor, isCircular:Bool = false)
	{
		var btn = new TouchButton(action, label, x, y, size, color, isCircular);
		buttons.push(btn);
		add(btn);
		justPressedMap.set(action, false);
		pressedMap.set(action, false);
		justReleasedMap.set(action, false);
	}

	private inline function resolveValidCamera():FlxCamera
	{
		var cam:FlxCamera = camera != null ? camera : FlxG.camera;
		return (cam != null && cam.exists && cam.scroll != null) ? cam : null;
	}

	private static inline function actionToFlxKey(action:String):FlxKey
	{
		return switch (action)
		{
			case 'ui_up': FlxKey.UP;
			case 'ui_down': FlxKey.DOWN;
			case 'ui_left': FlxKey.LEFT;
			case 'ui_right': FlxKey.RIGHT;
			case 'accept': FlxKey.ENTER;
			case 'back': FlxKey.ESCAPE;
			default: FlxKey.NONE;
		}
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (_skipNextUpdate)
		{
			_skipNextUpdate = false;
			return;
		}
		pollTouch(false);
	}

	public function pollTouch(fromParentUpdate:Bool = false)
	{
		if (fromParentUpdate)
			_skipNextUpdate = true;
		if (_deactivated || !exists)
		{
			releaseAllInjectedFlxKeys();
			return;
		}
		// auto-hide virtual TouchPad when the player uses a physical gamepad on mobile;
		// touching the screen immediately restores Controls.controllerMode = false and shows it again
		var padUsingController:Bool = (backend.Controls.instance != null && backend.Controls.instance.controllerMode);
		_padAutoHideAlpha = FlxMath.lerp(_padAutoHideAlpha, padUsingController ? 0.0 : 1.0, 0.28);
		if (_padAutoHideAlpha < 0.01) _padAutoHideAlpha = 0.0;
		else if (_padAutoHideAlpha > 0.99) _padAutoHideAlpha = 1.0;
		this.alpha = _padAutoHideAlpha;
		if (padUsingController)
		{
			for (btn in buttons)
			{
				if (btn != null)
				{
					justPressedMap.set(btn.action, false);
					pressedMap.set(btn.action, false);
					justReleasedMap.set(btn.action, false);
				}
			}
			releaseAllInjectedFlxKeys();
			return;
		}
		if (!visible || !active)
		{
			for (btn in buttons)
			{
				if (btn != null)
				{
					justPressedMap.set(btn.action, false);
					pressedMap.set(btn.action, false);
					justReleasedMap.set(btn.action, false);
				}
			}
			releaseAllInjectedFlxKeys();
			return;
		}

		var cam:FlxCamera = resolveValidCamera();
		var activeFlxKeys:Map<Int, Bool> = new Map();

		for (btn in buttons)
		{
			if (btn == null || !btn.exists || !btn.visible || !btn.active)
			{
				if (btn != null)
				{
					justPressedMap.set(btn.action, false);
					pressedMap.set(btn.action, false);
					justReleasedMap.set(btn.action, false);
				}
				continue;
			}
			var wasPressed = pressedMap.get(btn.action) == true;
			var isNowPressed = false;

			#if FLX_TOUCH
			if (cam != null)
			{
				for (touch in FlxG.touches.list)
				{
					if (!touch.pressed) continue;
					var sp = touch.getScreenPosition(cam);
					var hit = btn.containsScreenPoint(sp.x, sp.y);
					sp.put();
					if (hit)
					{
						isNowPressed = true;
						break;
					}
				}
			}
			#end

			if (skipNextJustPressed)
			{
				justPressedMap.set(btn.action, false);
				pressedMap.set(btn.action, isNowPressed);
				justReleasedMap.set(btn.action, false);
			}
			else
			{
				var justP = !wasPressed && isNowPressed;
				justPressedMap.set(btn.action, justP);
				pressedMap.set(btn.action, isNowPressed);
				justReleasedMap.set(btn.action, wasPressed && !isNowPressed);
				if (justP)
					mobile.MobileHaptic.vibrate(14, 90);
				if (isNowPressed)
				{
					var keyCode:Int = actionToFlxKey(btn.action);
					if (keyCode != FlxKey.NONE)
						activeFlxKeys.set(keyCode, true);
				}
			}
			btn.setVisualPressed(isNowPressed);
		}
		syncInjectedFlxKeys(activeFlxKeys);
		skipNextJustPressed = false;
	}

	private function syncInjectedFlxKeys(activeFlxKeys:Map<Int, Bool>)
	{
		for (code in activeFlxKeys.keys())
		{
			if (!injectedFlxKeys.exists(code))
			{
				injectedFlxKeys.set(code, true);
				setFlxKeyPressed(code, true);
			}
		}

		var toRelease:Array<Int> = [];
		for (code in injectedFlxKeys.keys())
		{
			if (!activeFlxKeys.exists(code))
				toRelease.push(code);
		}
		for (code in toRelease)
		{
			injectedFlxKeys.remove(code);
			setFlxKeyPressed(code, false);
		}
	}

	@:access(flixel.input.FlxKeyManager)
	private function setFlxKeyPressed(code:Int, down:Bool)
	{
		if (code == FlxKey.NONE || FlxG.keys == null)
			return;
		var key = FlxG.keys.getKey(code);
		if (key == null)
			return;

		if (down)
		{
			if (!key.pressed)
			{
				key.press();
				key.last = key.current;
			}
		}
		else
		{
			if (key.pressed)
			{
				key.release();
				key.last = key.current;
			}
		}
	}

	@:access(flixel.input.FlxKeyManager)
	private function releaseInjectedFlxKey(code:Int)
	{
		if (!injectedFlxKeys.exists(code))
			return;
		injectedFlxKeys.remove(code);
		if (FlxG.keys != null)
		{
			var key = FlxG.keys.getKey(code);
			if (key != null)
				key.reset();
		}
	}

	@:access(flixel.input.FlxKeyManager)
	public function releaseAllInjectedFlxKeys()
	{
		for (code in injectedFlxKeys.keys())
		{
			if (FlxG.keys != null)
			{
				var key = FlxG.keys.getKey(code);
				if (key != null)
					key.reset();
			}
		}
		injectedFlxKeys.clear();
	}

	public function isJustPressed(action:String):Bool
		return justPressedMap.get(action) == true;

	public function isPressed(action:String):Bool
		return pressedMap.get(action) == true;

	public function isJustReleased(action:String):Bool
		return justReleasedMap.get(action) == true;

	public function isPointerOver():Bool
	{
		if (_deactivated || !exists || !visible || !active)
			return false;

		var cam:FlxCamera = resolveValidCamera();
		if (cam == null)
			return false;

		for (btn in buttons)
		{
			if (btn == null || !btn.exists || !btn.visible || !btn.active)
				continue;
			#if FLX_TOUCH
			for (touch in FlxG.touches.list)
			{
				if (!(touch.pressed || touch.justPressed)) continue;
				var sp = touch.getScreenPosition(cam);
				var hit = btn.containsScreenPoint(sp.x, sp.y);
				sp.put();
				if (hit)
					return true;
			}
			#end
			var mp = FlxG.mouse.getScreenPosition(cam);
			var mHit = btn.containsScreenPoint(mp.x, mp.y);
			mp.put();
			if (mHit)
				return true;
		}
		return false;
	}

	public static inline function isAnyPointerOver():Bool
	{
		return (current != null && current.exists && !current._deactivated && current.isPointerOver())
			|| mobile.TouchAuxButtons.isAnyPointerOver();
	}

	public function deactivate()
	{
		_deactivated = true;
		visible = false;
		active = false;
		releaseAllInjectedFlxKeys();
		stack.remove(this);
		while (stack.length > 0 && stack[stack.length - 1] == null)
			stack.pop();
		if (current == this)
		{
			current = stack.length > 0 ? stack[stack.length - 1] : null;
			if (current != null)
				current.skipNextJustPressed = true;
		}
	}

	override public function destroy()
	{
		deactivate();
		super.destroy();
	}
}

private class TouchButton extends FlxSpriteGroup
{
	public var action:String;
	private var bg:FlxSprite;
	private var glowBg:FlxSprite;
	private var iconSpr:FlxSprite;
	private var txt:FlxText;
	private var baseColor:FlxColor;
	private static inline final SHADOW_PAD:Int = 6;
	private var btnSize:Int;
	private var restTextColor:FlxColor;

	public function new(action:String, label:String, x:Float, y:Float, size:Int, color:FlxColor, isCircular:Bool = false)
	{
		super(x - SHADOW_PAD, y - SHADOW_PAD);
		scrollFactor.set();
		this.action = action;
		this.baseColor = color;
		this.btnSize = size;

		var shadowPad:Int = SHADOW_PAD;
		var canvasSize:Int = size + shadowPad * 2;
		var accentRgb:Int = color & 0x00FFFFFF;
		var innerX = shadowPad + 1.5;
		var innerY = shadowPad + 1.5;
		var innerW = size - 3.0;
		var radius = innerW * 0.88; // ultra-smooth MIUIX HyperOS continuous squircle
		var center = canvasSize * 0.5;
		var circleR = innerW * 0.5;

		// MIUIX HyperOS frosted dark-glass body with subtle ambient shadow + specular top rim
		var bmp = new BitmapData(canvasSize, canvasSize, true, 0x00000000);
		var shape = new Shape();

		shape.graphics.beginFill(0x000000, 0.24);
		if (isCircular)
			shape.graphics.drawCircle(center, center + 2.5, circleR + 2.2);
		else
			shape.graphics.drawRoundRect(innerX - 1.5, innerY + 1.0, innerW + 3.0, innerW + 3.0, radius + 3.0, radius + 3.0);
		shape.graphics.endFill();

		// frosted vertical HyperOS dark-glass fill
		var mat = new Matrix();
		mat.createGradientBox(innerW, innerW, Math.PI * 0.5, innerX, innerY);
		shape.graphics.beginGradientFill(GradientType.LINEAR, [0x2D3344, 0x1A1E2A, 0x131620], [0.88, 0.88, 0.90], [0, 128, 255], mat);
		if (isCircular)
			shape.graphics.drawCircle(center, center, circleR);
		else
			shape.graphics.drawRoundRect(innerX, innerY, innerW, innerW, radius, radius);
		shape.graphics.endFill();

		shape.graphics.lineStyle(1.6, isCircular ? accentRgb : 0xFFFFFF, isCircular ? 0.36 : 0.20);
		if (isCircular)
			shape.graphics.drawCircle(center, center, circleR - 0.5);
		else
			shape.graphics.drawRoundRect(innerX, innerY, innerW, innerW, radius, radius);

		if (isCircular)
		{
			shape.graphics.lineStyle(1.1, 0xFFFFFF, 0.16);
			shape.graphics.drawCircle(center, center, circleR - 2.1);
		}
		else
		{
			shape.graphics.lineStyle(1.0, accentRgb, 0.22);
			shape.graphics.drawRoundRect(innerX + 1.8, innerY + 1.8, innerW - 3.6, innerW - 3.6, radius - 2.4, radius - 2.4);
		}

		bmp.draw(shape, null, null, null, null, true);

		bg = new FlxSprite(0, 0, bmp);
		bg.antialiasing = ClientPrefs.data.antialiasing;
		bg.scrollFactor.set();
		add(bg);

		// HyperOS luminous accent glow overlay when pressed
		var glowBmp = new BitmapData(canvasSize, canvasSize, true, 0x00000000);
		var gShape = new Shape();
		gShape.graphics.beginFill(accentRgb, 0.42);
		if (isCircular)
			gShape.graphics.drawCircle(center, center, circleR);
		else
			gShape.graphics.drawRoundRect(innerX, innerY, innerW, innerW, radius, radius);
		gShape.graphics.endFill();
		gShape.graphics.lineStyle(2.4, accentRgb, 0.96);
		if (isCircular)
			gShape.graphics.drawCircle(center, center, circleR - 0.5);
		else
			gShape.graphics.drawRoundRect(innerX, innerY, innerW, innerW, radius, radius);
		glowBmp.draw(gShape, null, null, null, null, true);

		glowBg = new FlxSprite(0, 0, glowBmp);
		glowBg.antialiasing = ClientPrefs.data.antialiasing;
		glowBg.alpha = 0;
		glowBg.scrollFactor.set();
		add(glowBg);

		// MIUIX glyph: bold anti-aliased _sans for A/B, smooth rounded chevrons for D-Pad
		if (label == 'A' || label == 'B')
		{
			restTextColor = (label == 'A') ? 0xFF4CE08A : 0xFFFF7276;
			var fontSz = Std.int(Math.round(size * 0.41));
			txt = new FlxText(shadowPad, shadowPad + Math.round((size - fontSz) * 0.5 - 4), size, label, fontSz);
			txt.setFormat("_sans", fontSz, restTextColor, CENTER, FlxTextBorderStyle.SHADOW, 0xAA080B12);
			txt.bold = true;
			txt.shadowOffset.set(0, 2);
			txt.antialiasing = ClientPrefs.data.antialiasing;
			txt.scrollFactor.set();
			add(txt);
		}
		else
		{
			var iconBmp = new BitmapData(size, size, true, 0x00000000);
			var iShape = new Shape();
			var c = size * 0.5;
			var d = size * 0.165;

			iShape.graphics.lineStyle(6.8, 0x090C14, 0.42, true, null, CapsStyle.ROUND, JointStyle.ROUND);
			drawChevron(iShape, label, c, c + 1.5, d);

			// clean HyperOS white chevron
			iShape.graphics.lineStyle(4.6, 0xF3F5FA, 0.96, true, null, CapsStyle.ROUND, JointStyle.ROUND);
			drawChevron(iShape, label, c, c, d);

			iconBmp.draw(iShape, null, null, null, null, true);
			iconSpr = new FlxSprite(shadowPad, shadowPad, iconBmp);
			iconSpr.antialiasing = ClientPrefs.data.antialiasing;
			iconSpr.scrollFactor.set();
			add(iconSpr);
		}
	}

	public inline function setLogicalPosition(lx:Float, ly:Float)
	{
		setPosition(lx - SHADOW_PAD, ly - SHADOW_PAD);
	}

	private static function drawChevron(s:Shape, dir:String, cx:Float, cy:Float, d:Float)
	{
		switch (dir)
		{
			case '<':
				s.graphics.moveTo(cx + d * 0.48, cy - d);
				s.graphics.lineTo(cx - d * 0.62, cy);
				s.graphics.lineTo(cx + d * 0.48, cy + d);
			case '>':
				s.graphics.moveTo(cx - d * 0.48, cy - d);
				s.graphics.lineTo(cx + d * 0.62, cy);
				s.graphics.lineTo(cx - d * 0.48, cy + d);
			case '^':
				s.graphics.moveTo(cx - d, cy + d * 0.48);
				s.graphics.lineTo(cx, cy - d * 0.62);
				s.graphics.lineTo(cx + d, cy + d * 0.48);
			case 'v':
				s.graphics.moveTo(cx - d, cy - d * 0.48);
				s.graphics.lineTo(cx, cy + d * 0.62);
				s.graphics.lineTo(cx + d, cy - d * 0.48);
		}
	}

	public inline function containsScreenPoint(sx:Float, sy:Float):Bool
	{
		var totalW:Float = btnSize + SHADOW_PAD * 2;
		return sx >= x && sx <= (x + totalW)
			&& sy >= y && sy <= (y + totalW);
	}

	public function setVisualPressed(pressed:Bool)
	{
		var targetScale:Float = pressed ? 0.90 : 1.0;
		var s = FlxMath.lerp(bg.scale.x, targetScale, 0.38);
		bg.scale.set(s, s);
		glowBg.scale.set(s, s);
		glowBg.alpha = FlxMath.lerp(glowBg.alpha, pressed ? 1.0 : 0.0, 0.38);
		if (iconSpr != null)
		{
			iconSpr.scale.set(s, s);
			iconSpr.alpha = pressed ? 1.0 : 0.90;
		}
		if (txt != null)
		{
			txt.scale.set(s, s);
			txt.color = pressed ? FlxColor.WHITE : restTextColor;
			txt.alpha = pressed ? 1.0 : 0.95;
		}
	}
}
