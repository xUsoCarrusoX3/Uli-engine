package mobile;

import backend.ClientPrefs.AuxButtonConfig;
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

class TouchAuxButtons extends FlxSpriteGroup
{
	public static inline final BASE_SIZE:Int = 68;

	public static var current:TouchAuxButtons = null;
	private static var stack:Array<TouchAuxButtons> = [];

	private var buttons:Array<AuxTouchButton> = [];
	private var buttonNormKeys:Array<String> = [];
	private var buttonFlxKeys:Array<Int> = [];
	private var justPressedMap:Map<String, Bool> = new Map();
	private var pressedMap:Map<String, Bool> = new Map();
	private var justReleasedMap:Map<String, Bool> = new Map();
	private var injectedFlxKeys:Map<Int, Bool> = new Map();

	private var skipNextJustPressed:Bool = true;
	private var _skipNextUpdate:Bool = false;
	private var _deactivated:Bool = false;
	private var _padAutoHideAlpha:Float = 1.0;

	public var isPreviewOnly:Bool = false;

	public function new(previewOnly:Bool = false)
	{
		super();
		this.isPreviewOnly = previewOnly;
		scrollFactor.set();

		rebuildLayout();

		if (!previewOnly)
		{
			stack.push(this);
			current = this;
		}
	}

	public function rebuildLayout(?customList:Array<AuxButtonConfig>)
	{
		for (m in members)
		{
			if (m != null) m.destroy();
		}
		releaseAllInjectedFlxKeys();
		clear();
		buttons = [];
		buttonNormKeys = [];
		buttonFlxKeys = [];
		justPressedMap.clear();
		pressedMap.clear();
		justReleasedMap.clear();

		var list:Array<AuxButtonConfig> = (customList != null) ? customList : ClientPrefs.getAuxButtons();
		if (list == null || list.length == 0)
			return;

		var sw:Int = FlxG.width;
		var sh:Int = FlxG.height;
		for (cfg in list)
		{
			var btn = new AuxTouchButton(cfg, sw, sh);
			buttons.push(btn);
			var norm:String = TouchHitbox.normalizeExtraKeyName(cfg.key);
			buttonNormKeys.push(norm);
			buttonFlxKeys.push(TouchHitbox.mapKeyNameToFlxKey(cfg.key));
			justPressedMap.set(norm, false);
			pressedMap.set(norm, false);
			justReleasedMap.set(norm, false);
			add(btn);
		}
	}

	public function reposition()
	{
		var sw:Int = FlxG.width;
		var sh:Int = FlxG.height;
		for (btn in buttons)
		{
			if (btn != null)
				btn.repositionForScreen(sw, sh);
		}
	}

	public static function repositionAll()
	{
		for (inst in stack)
		{
			if (inst != null && inst.exists)
				inst.reposition();
		}
	}

	private inline function resolveValidCamera():FlxCamera
	{
		var cam:FlxCamera = (cameras != null && cameras.length > 0 && cameras[0] != null) ? cameras[0] : (camera != null ? camera : FlxG.camera);
		return (cam != null && cam.exists && cam.scroll != null) ? cam : null;
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (isPreviewOnly)
			return;
		if (_skipNextUpdate)
		{
			_skipNextUpdate = false;
			return;
		}
		pollTouch(false);
	}

	public function pollTouch(fromParentUpdate:Bool = false)
	{
		if (isPreviewOnly)
			return;
		if (fromParentUpdate)
			_skipNextUpdate = true;

		if (_deactivated || !exists)
		{
			releaseAllInjectedFlxKeys();
			return;
		}

		#if mobile
		var padUsingController:Bool = (backend.Controls.instance != null && backend.Controls.instance.controllerMode);
		_padAutoHideAlpha = FlxMath.lerp(_padAutoHideAlpha, padUsingController ? 0.0 : 1.0, 0.28);
		if (_padAutoHideAlpha < 0.01) _padAutoHideAlpha = 0.0;
		else if (_padAutoHideAlpha > 0.99) _padAutoHideAlpha = 1.0;
		#else
		var padUsingController = false;
		_padAutoHideAlpha = 1.0;
		#end

		if (padUsingController || !visible || !active || online.OnlineInGameChat.isBlockingTouch())
		{
			for (norm in buttonNormKeys)
			{
				justPressedMap.set(norm, false);
				pressedMap.set(norm, false);
				justReleasedMap.set(norm, false);
			}
			for (btn in buttons)
			{
				if (btn != null)
					btn.setVisualPressed(false, _padAutoHideAlpha);
			}
			releaseAllInjectedFlxKeys();
			return;
		}

		var cam:FlxCamera = resolveValidCamera();
		var heldPerBtn:Array<Bool> = [for (_ in 0...buttons.length) false];

		if (cam != null)
		{
			#if FLX_TOUCH
			for (touch in FlxG.touches.list)
			{
				if (!touch.pressed) continue;
				var sp = touch.getScreenPosition(cam);
				if (!online.OnlineInGameChat.isPointOverChatButton(sp.x, sp.y))
				{
					// topmost button wins when two auxiliary buttons overlap
					var idx:Int = buttons.length - 1;
					while (idx >= 0)
					{
						var btn = buttons[idx];
						if (btn != null && btn.exists && btn.visible && btn.active && btn.containsScreenPoint(sp.x, sp.y))
						{
							heldPerBtn[idx] = true;
							break;
						}
						idx--;
					}
				}
				sp.put();
			}
			#end

			#if !mobile
			if (FlxG.mouse.pressed)
			{
				var mp = FlxG.mouse.getScreenPosition(cam);
				if (!online.OnlineInGameChat.isPointOverChatButton(mp.x, mp.y))
				{
					var idx:Int = buttons.length - 1;
					while (idx >= 0)
					{
						var btn = buttons[idx];
						if (btn != null && btn.exists && btn.visible && btn.active && btn.containsScreenPoint(mp.x, mp.y))
						{
							heldPerBtn[idx] = true;
							break;
						}
						idx--;
					}
				}
				mp.put();
			}
			#end
		}

		var activeFlxKeys:Map<Int, Bool> = new Map();
		var normHeld:Map<String, Bool> = new Map();

		for (i in 0...buttons.length)
		{
			var btn = buttons[i];
			var norm = buttonNormKeys[i];
			var isNow:Bool = heldPerBtn[i];
			if (!normHeld.exists(norm) || isNow)
				normHeld.set(norm, isNow);

			if (!skipNextJustPressed && isNow && i < buttonFlxKeys.length && buttonFlxKeys[i] != FlxKey.NONE)
				activeFlxKeys.set(buttonFlxKeys[i], true);

			if (btn != null)
				btn.setVisualPressed(isNow, _padAutoHideAlpha);
		}

		for (norm => isNow in normHeld)
		{
			var wasPressed = pressedMap.get(norm) == true;
			if (skipNextJustPressed)
			{
				justPressedMap.set(norm, false);
				pressedMap.set(norm, isNow);
				justReleasedMap.set(norm, false);
			}
			else
			{
				var justP = !wasPressed && isNow;
				justPressedMap.set(norm, justP);
				pressedMap.set(norm, isNow);
				justReleasedMap.set(norm, wasPressed && !isNow);
				if (justP)
					mobile.MobileHaptic.vibrate(14, 90);
			}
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
	public function releaseAllInjectedFlxKeys()
	{
		for (code in injectedFlxKeys.keys())
		{
			if (FlxG.keys != null)
			{
				var key = FlxG.keys.getKey(code);
				if (key != null && key.pressed)
					key.reset();
			}
		}
		injectedFlxKeys.clear();
	}

	public function isPointOver(sx:Float, sy:Float):Bool
	{
		if (_deactivated || isPreviewOnly || !exists || !visible || !active)
			return false;
		for (btn in buttons)
		{
			if (btn != null && btn.exists && btn.visible && btn.active && btn.containsScreenPoint(sx, sy))
				return true;
		}
		return false;
	}

	public function isPointerOver():Bool
	{
		if (_deactivated || isPreviewOnly || !exists || !visible || !active)
			return false;
		var cam:FlxCamera = resolveValidCamera();
		if (cam == null)
			return false;

		#if FLX_TOUCH
		for (touch in FlxG.touches.list)
		{
			if (!(touch.pressed || touch.justPressed)) continue;
			var sp = touch.getScreenPosition(cam);
			var hit = isPointOver(sp.x, sp.y);
			sp.put();
			if (hit) return true;
		}
		#end
		var mp = FlxG.mouse.getScreenPosition(cam);
		var mHit = isPointOver(mp.x, mp.y);
		mp.put();
		return mHit;
	}

	public static inline function isPointOverAny(sx:Float, sy:Float):Bool
	{
		return current != null && current.exists && !current._deactivated && current.isPointOver(sx, sy);
	}

	public static inline function isAnyPointerOver():Bool
	{
		return current != null && current.exists && !current._deactivated && current.isPointerOver();
	}

	public static inline function isFlxKeyHeld(code:Int):Bool
	{
		return current != null && current.exists && !current._deactivated && current.injectedFlxKeys.exists(code);
	}

	public static function checkKey(name:String, mode:Int):Bool
	{
		if (current == null || !current.exists || current._deactivated || name == null || name.length == 0)
			return false;
		var norm:String = TouchHitbox.normalizeExtraKeyName(name);
		return switch (mode)
		{
			case 0: current.justPressedMap.get(norm) == true;
			case 1: current.pressedMap.get(norm) == true;
			case 2: current.justReleasedMap.get(norm) == true;
			default: false;
		}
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

class AuxTouchButton extends FlxSpriteGroup
{
	private static inline final SHADOW_PAD:Int = 6;

	public var config:AuxButtonConfig;
	public var pixelSize:Int = TouchAuxButtons.BASE_SIZE;
	public var centerX:Float = 0;
	public var centerY:Float = 0;

	private var bg:FlxSprite;
	private var glowBg:FlxSprite;
	private var selectionRing:FlxSprite;
	private var iconSpr:FlxSprite;
	private var txt:FlxText;
	private var restTextColor:FlxColor = FlxColor.WHITE;
	private var isSelectedEditor:Bool = false;

	public function new(cfg:AuxButtonConfig, screenW:Int, screenH:Int)
	{
		super();
		scrollFactor.set();
		this.config = {
			key: cfg.key,
			x: cfg.x,
			y: cfg.y,
			scale: cfg.scale,
			alpha: cfg.alpha
		};
		rebuildVisual(screenW, screenH);
	}

	public function rebuildVisual(screenW:Int, screenH:Int)
	{
		for (m in members)
		{
			if (m != null) m.destroy();
		}
		clear();
		bg = null;
		glowBg = null;
		selectionRing = null;
		iconSpr = null;
		txt = null;

		pixelSize = Std.int(Math.max(32, Math.round(TouchAuxButtons.BASE_SIZE * config.scale)));
		var size:Int = pixelSize;
		var shadowPad:Int = SHADOW_PAD;
		var canvasSize:Int = size + shadowPad * 2;
		var norm:String = TouchHitbox.normalizeExtraKeyName(config.key);
		var isArrow = (norm == 'up' || norm == 'down' || norm == 'left' || norm == 'right');
		var isCircular = !isArrow;

		var accentColor:FlxColor = resolveAccentColor(norm);
		var accentRgb:Int = accentColor & 0x00FFFFFF;

		var innerX = shadowPad + 1.5;
		var innerY = shadowPad + 1.5;
		var innerW = size - 3.0;
		var radius = innerW * 0.72;
		var center = canvasSize * 0.5;
		var circleR = innerW * 0.5;

		// frosted dark-glass body
		var bmp = new BitmapData(canvasSize, canvasSize, true, 0x00000000);
		var shape = new Shape();

		shape.graphics.beginFill(0x000000, 0.28);
		if (isCircular)
			shape.graphics.drawCircle(center, center + 2.0, circleR + 2.0);
		else
			shape.graphics.drawRoundRect(innerX - 1.5, innerY + 1.0, innerW + 3.0, innerW + 3.0, radius + 2.0, radius + 2.0);
		shape.graphics.endFill();

		var mat = new Matrix();
		mat.createGradientBox(innerW, innerW, Math.PI * 0.5, innerX, innerY);
		shape.graphics.beginGradientFill(GradientType.LINEAR, [0x2A3246, 0x161B29, 0x101420], [0.48, 0.52, 0.56], [0, 128, 255], mat);
		if (isCircular)
			shape.graphics.drawCircle(center, center, circleR);
		else
			shape.graphics.drawRoundRect(innerX, innerY, innerW, innerW, radius, radius);
		shape.graphics.endFill();

		shape.graphics.lineStyle(1.4, isCircular ? accentRgb : 0xFFFFFF, isCircular ? 0.56 : 0.36);
		if (isCircular)
			shape.graphics.drawCircle(center, center, circleR - 0.6);
		else
			shape.graphics.drawRoundRect(innerX, innerY, innerW, innerW, radius, radius);

		if (isCircular)
		{
			shape.graphics.lineStyle(1.0, 0xFFFFFF, 0.16);
			shape.graphics.drawCircle(center, center, circleR - 2.2);
		}
		else
		{
			shape.graphics.lineStyle(1.2, accentRgb, 0.34);
			shape.graphics.drawRoundRect(innerX + 1.8, innerY + 1.8, innerW - 3.6, innerW - 3.6, Math.max(4, radius - 2.2), Math.max(4, radius - 2.2));
		}

		bmp.draw(shape, null, null, null, null, true);
		bg = new FlxSprite(0, 0, bmp);
		bg.antialiasing = ClientPrefs.data.antialiasing;
		bg.scrollFactor.set();
		add(bg);

		// luminous press glow
		var glowBmp = new BitmapData(canvasSize, canvasSize, true, 0x00000000);
		var gShape = new Shape();
		gShape.graphics.beginFill(accentRgb, 0.46);
		if (isCircular)
			gShape.graphics.drawCircle(center, center, circleR);
		else
			gShape.graphics.drawRoundRect(innerX, innerY, innerW, innerW, radius, radius);
		gShape.graphics.endFill();
		gShape.graphics.lineStyle(2.4, accentRgb, 0.96);
		if (isCircular)
			gShape.graphics.drawCircle(center, center, circleR - 0.6);
		else
			gShape.graphics.drawRoundRect(innerX, innerY, innerW, innerW, radius, radius);
		glowBmp.draw(gShape, null, null, null, null, true);

		glowBg = new FlxSprite(0, 0, glowBmp);
		glowBg.antialiasing = ClientPrefs.data.antialiasing;
		glowBg.alpha = 0;
		glowBg.scrollFactor.set();
		add(glowBg);

		// editor selection ring (hidden in gameplay)
		var ringBmp = new BitmapData(canvasSize, canvasSize, true, 0x00000000);
		var rShape = new Shape();
		rShape.graphics.lineStyle(3.0, 0x38BDF8, 1.0);
		if (isCircular)
			rShape.graphics.drawCircle(center, center, circleR + 2.5);
		else
			rShape.graphics.drawRoundRect(innerX - 2.5, innerY - 2.5, innerW + 5.0, innerW + 5.0, radius + 3.0, radius + 3.0);
		ringBmp.draw(rShape, null, null, null, null, true);

		selectionRing = new FlxSprite(0, 0, ringBmp);
		selectionRing.antialiasing = ClientPrefs.data.antialiasing;
		selectionRing.visible = isSelectedEditor;
		selectionRing.scrollFactor.set();
		add(selectionRing);

		if (isArrow)
		{
			var iconBmp = new BitmapData(size, size, true, 0x00000000);
			var iShape = new Shape();
			var c = size * 0.5;
			var d = size * 0.175;
			var dirGlyph:String = switch (norm)
			{
				case 'left': '<';
				case 'right': '>';
				case 'up': '^';
				default: 'v';
			};

			iShape.graphics.lineStyle(Math.max(3.6, size * 0.085), 0x090C14, 0.45, true, null, CapsStyle.ROUND, JointStyle.ROUND);
			drawChevron(iShape, dirGlyph, c, c + 1.2, d);
			iShape.graphics.lineStyle(Math.max(2.6, size * 0.062), 0xF3F5FA, 0.96, true, null, CapsStyle.ROUND, JointStyle.ROUND);
			drawChevron(iShape, dirGlyph, c, c, d);

			iconBmp.draw(iShape, null, null, null, null, true);
			iconSpr = new FlxSprite(shadowPad, shadowPad, iconBmp);
			iconSpr.antialiasing = ClientPrefs.data.antialiasing;
			iconSpr.scrollFactor.set();
			add(iconSpr);
		}
		else
		{
			var shortLabel:String = resolveShortLabel(config.key, norm);
			restTextColor = resolveTextColor(norm);
			var fontScale:Float = shortLabel.length <= 1 ? 0.42 : (shortLabel.length == 2 ? 0.34 : (shortLabel.length == 3 ? 0.27 : 0.22));
			var fontSz = Std.int(Math.max(10, Math.round(size * fontScale)));
			txt = new FlxText(shadowPad, 0, size, shortLabel, fontSz);
			txt.setFormat(Paths.resolveUiFontForText(shortLabel), fontSz, restTextColor, CENTER, FlxTextBorderStyle.SHADOW, 0xBB080B12);
			txt.bold = true;
			txt.shadowOffset.set(0, 1.5);
			txt.antialiasing = ClientPrefs.data.antialiasing;
			txt.scrollFactor.set();
			txt.y = shadowPad + Math.round((size - txt.height) * 0.5);
			add(txt);
		}

		repositionForScreen(screenW, screenH);
		applyRestAlpha(1.0);
	}

	public function repositionForScreen(screenW:Int, screenH:Int)
	{
		var half = pixelSize * 0.5;
		var minX:Float = half + 4;
		var maxX = Math.max(minX, screenW - half - 4);
		var minY:Float = half + 4;
		var maxY = Math.max(minY, screenH - half - 4);
		centerX = FlxMath.bound(config.x * screenW, minX, maxX);
		centerY = FlxMath.bound(config.y * screenH, minY, maxY);
		setPosition(centerX - half - SHADOW_PAD, centerY - half - SHADOW_PAD);
	}

	public function setCenterPixels(px:Float, py:Float, screenW:Int, screenH:Int)
	{
		var half = pixelSize * 0.5;
		centerX = FlxMath.bound(px, half + 4, Math.max(half + 4, screenW - half - 4));
		centerY = FlxMath.bound(py, half + 4, Math.max(half + 4, screenH - half - 4));
		config.x = centerX / Math.max(1, screenW);
		config.y = centerY / Math.max(1, screenH);
		setPosition(centerX - half - SHADOW_PAD, centerY - half - SHADOW_PAD);
	}

	public function setEditorSelected(sel:Bool)
	{
		isSelectedEditor = sel;
		if (selectionRing != null)
			selectionRing.visible = sel;
	}

	public function applyRestAlpha(multiplier:Float = 1.0)
	{
		var a = FlxMath.bound(config.alpha * multiplier, 0.0, 1.0);
		if (bg != null) bg.alpha = a;
		if (iconSpr != null) iconSpr.alpha = a * 0.96;
		if (txt != null) txt.alpha = a;
		if (selectionRing != null) selectionRing.alpha = isSelectedEditor ? 1.0 : 0.0;
	}

	public inline function containsScreenPoint(sx:Float, sy:Float, extraPad:Float = 4.0):Bool
	{
		var half = pixelSize * 0.5 + extraPad;
		return sx >= (centerX - half) && sx <= (centerX + half)
			&& sy >= (centerY - half) && sy <= (centerY + half);
	}

	public function setVisualPressed(pressed:Bool, globalMul:Float = 1.0)
	{
		var baseAlpha = FlxMath.bound(config.alpha * globalMul, 0.0, 1.0);
		var targetScale:Float = pressed ? 0.90 : 1.0;
		var s:Float = (bg != null) ? FlxMath.lerp(bg.scale.x, targetScale, 0.40) : 1.0;
		if (bg != null)
		{
			bg.scale.set(s, s);
			bg.alpha = pressed ? Math.min(1.0, baseAlpha + 0.18) : baseAlpha;
		}
		if (glowBg != null)
		{
			glowBg.scale.set(s, s);
			glowBg.alpha = FlxMath.lerp(glowBg.alpha, pressed ? Math.min(1.0, baseAlpha + 0.25) : 0.0, 0.40);
		}
		if (iconSpr != null)
		{
			iconSpr.scale.set(s, s);
			iconSpr.alpha = pressed ? Math.min(1.0, globalMul) : baseAlpha * 0.96;
		}
		if (txt != null)
		{
			txt.scale.set(s, s);
			txt.color = pressed ? FlxColor.WHITE : restTextColor;
			txt.alpha = pressed ? Math.min(1.0, globalMul) : baseAlpha;
		}
	}

	private static function resolveAccentColor(norm:String):FlxColor
	{
		return switch (norm)
		{
			case 'up' | 'down' | 'left' | 'right': 0xFF277AF7;
			case 'enter': 0xFF23A55A;
			case 'esc' | 'bckspc': 0xFFE5484D;
			case 'space': 0xFFF59E0B;
			case 'shift': 0xFF8B5CF6;
			case 'ctrl': 0xFF06B6D4;
			case 'alt': 0xFF14B8A6;
			case 'tab': 0xFF6366F1;
			default: 0xFF3B82F6;
		}
	}

	private static function resolveTextColor(norm:String):FlxColor
	{
		return switch (norm)
		{
			case 'enter': 0xFF4CE08A;
			case 'esc' | 'bckspc': 0xFFFF7276;
			case 'space': 0xFFFCD34D;
			case 'shift': 0xFFC4B5FD;
			case 'ctrl': 0xFF67E8F9;
			case 'alt': 0xFF5EEAD4;
			default: 0xFFF3F5FA;
		}
	}

	private static function resolveShortLabel(raw:String, norm:String):String
	{
		return switch (norm)
		{
			case 'enter': 'ENT';
			case 'esc': 'ESC';
			case 'space': 'SPC';
			case 'shift': 'SHF';
			case 'ctrl': 'CTL';
			case 'alt': 'ALT';
			case 'bckspc': 'BSP';
			case 'tab': 'TAB';
			case 'caps': 'CAP';
			case 'pgup': 'PGU';
			case 'pgdown': 'PGD';
			case 'prtscrn': 'PRT';
			default:
				var up:String = (raw != null ? raw.toUpperCase() : 'KEY');
				up.length > 4 ? up.substr(0, 4) : up;
		}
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
}
