package mobile;

import flixel.group.FlxSpriteGroup;
import flixel.math.FlxMath;
import openfl.display.BitmapData;
import openfl.display.GradientType;
import openfl.display.Shape;
import openfl.geom.Matrix;

class TouchPillButton extends FlxSpriteGroup
{
	public var bg:FlxSprite;
	public var txt:FlxText;
	public var onClick:Void->Void;
	public var enabled:Bool = true;
	private var glowBg:FlxSprite;
	private var accentColor:Int;
	private var btnW:Int;
	private var btnH:Int;

	private static inline final SHADOW_PAD:Int = 4;

	public function new(x:Float, y:Float, w:Int, h:Int, text:String, onClick:Void->Void, ?bgColor:Int = 0xFF277AF7, ?fontSize:Int = 15)
	{
		super(x - SHADOW_PAD, y - SHADOW_PAD);
		scrollFactor.set();
		this.onClick = onClick;
		this.btnW = w;
		this.btnH = h;
		this.accentColor = bgColor & 0x00FFFFFF;
		var accent:Int = (this.accentColor == 0x1F273B || this.accentColor == 0) ? 0x277AF7 : this.accentColor;

		var shadowPad:Int = SHADOW_PAD;
		var cw:Int = w + shadowPad * 2;
		var ch:Int = h + shadowPad * 2;
		var pillR = h - 2.0;

		var bmp = new BitmapData(cw, ch, true, 0x00000000);
		var sh = new Shape();
		sh.graphics.beginFill(0x000000, 0.24);
		sh.graphics.drawRoundRect(shadowPad, shadowPad + 2.0, w, h, pillR + 2.0, pillR + 2.0);
		sh.graphics.endFill();

		// frosted HyperOS dark glass gradient
		var mat = new Matrix();
		mat.createGradientBox(w, h, Math.PI * 0.5, shadowPad, shadowPad);
		sh.graphics.beginGradientFill(GradientType.LINEAR, [0x2C3140, 0x171B25], [0.92, 0.93], [0, 255], mat);
		sh.graphics.drawRoundRect(shadowPad + 1.0, shadowPad + 1.0, w - 2.0, h - 2.0, pillR, pillR);
		sh.graphics.endFill();

		// specular white rim + subtle accent inner tint
		sh.graphics.lineStyle(1.4, 0xFFFFFF, 0.20);
		sh.graphics.drawRoundRect(shadowPad + 1.0, shadowPad + 1.0, w - 2.0, h - 2.0, pillR, pillR);
		sh.graphics.lineStyle(1.0, accent, 0.28);
		sh.graphics.drawRoundRect(shadowPad + 2.4, shadowPad + 2.4, w - 4.8, h - 4.8, pillR - 2.4, pillR - 2.4);
		bmp.draw(sh, null, null, null, null, true);

		bg = new FlxSprite(0, 0, bmp);
		bg.antialiasing = ClientPrefs.data.antialiasing;
		bg.scrollFactor.set();
		add(bg);

		var gBmp = new BitmapData(cw, ch, true, 0x00000000);
		var gSh = new Shape();
		gSh.graphics.beginFill(accent, 0.42);
		gSh.graphics.drawRoundRect(shadowPad + 1.0, shadowPad + 1.0, w - 2.0, h - 2.0, pillR, pillR);
		gSh.graphics.endFill();
		gSh.graphics.lineStyle(2.0, accent, 0.95);
		gSh.graphics.drawRoundRect(shadowPad + 1.0, shadowPad + 1.0, w - 2.0, h - 2.0, pillR, pillR);
		gBmp.draw(gSh, null, null, null, null, true);

		glowBg = new FlxSprite(0, 0, gBmp);
		glowBg.antialiasing = ClientPrefs.data.antialiasing;
		glowBg.alpha = 0;
		glowBg.scrollFactor.set();
		add(glowBg);

		txt = new FlxText(shadowPad + 8, shadowPad + Math.round((h - fontSize) * 0.5 - 3), w - 16, text, fontSize);
		txt.setFormat(Paths.resolveUiFontForText(text), fontSize, 0xFFF3F5FA, CENTER, FlxTextBorderStyle.SHADOW, 0xAA0A0D15);
		txt.bold = true;
		txt.shadowOffset.set(0, 1);
		txt.antialiasing = ClientPrefs.data.antialiasing;
		txt.scrollFactor.set();
		add(txt);
	}

	public function setLabel(text:String)
	{
		if (txt != null)
			txt.text = text;
	}

	private inline function containsScreenPoint(sx:Float, sy:Float):Bool
	{
		var extraPad = 4.0;
		return sx >= (x - extraPad) && sx <= (x + btnW + SHADOW_PAD * 2 + extraPad)
			&& sy >= (y - extraPad) && sy <= (y + btnH + SHADOW_PAD * 2 + extraPad);
	}

	public function overlapsPointer():Bool
	{
		if (!visible || !active || bg == null)
			return false;
		var cam = (cameras != null && cameras.length > 0 && cameras[0] != null && cameras[0].exists) ? cameras[0] : FlxG.camera;
		if (cam == null) return false;
		#if FLX_TOUCH
		for (touch in FlxG.touches.list)
		{
			if (!(touch.pressed || touch.justPressed)) continue;
			var sp = touch.getScreenPosition(cam);
			var hit = containsScreenPoint(sp.x, sp.y);
			sp.put();
			if (hit) return true;
		}
		#end
		var mp = FlxG.mouse.getScreenPosition(cam);
		var mHit = containsScreenPoint(mp.x, mp.y);
		mp.put();
		return mHit;
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (!visible || !active)
			return;

		var cam = (cameras != null && cameras.length > 0 && cameras[0] != null && cameras[0].exists) ? cameras[0] : FlxG.camera;
		var held = false;
		var justTapped = false;

		if (cam != null)
		{
			#if FLX_TOUCH
			for (touch in FlxG.touches.list)
			{
				if (!(touch.pressed || touch.justPressed)) continue;
				var sp = touch.getScreenPosition(cam);
				var hit = containsScreenPoint(sp.x, sp.y);
				sp.put();
				if (hit)
				{
					if (touch.pressed) held = true;
					if (touch.justPressed) justTapped = true;
				}
			}
			#end
			if (!held && !justTapped)
			{
				var mp = FlxG.mouse.getScreenPosition(cam);
				var mHit = containsScreenPoint(mp.x, mp.y);
				mp.put();
				if (mHit)
				{
					if (FlxG.mouse.pressed) held = true;
					if (FlxG.mouse.justPressed) justTapped = true;
				}
			}
		}

		var targetAlpha:Float = enabled ? 1.0 : 0.45;
		bg.alpha = FlxMath.lerp(bg.alpha, targetAlpha, 0.3);
		txt.alpha = FlxMath.lerp(txt.alpha, targetAlpha, 0.3);

		var targetScale:Float = (held && enabled) ? 0.94 : 1.0;
		var s = FlxMath.lerp(bg.scale.x, targetScale, 0.42);
		bg.scale.set(s, s);
		glowBg.scale.set(s, s);
		glowBg.alpha = FlxMath.lerp(glowBg.alpha, (held && enabled) ? 1.0 : 0.0, 0.4);
		txt.scale.set(s, s);

		if (justTapped && onClick != null)
		{
			mobile.MobileHaptic.vibrate(enabled ? 18 : 10, enabled ? 115 : 60);
			onClick();
		}
	}
}
