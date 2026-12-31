package online;

import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixInputField;
import backend.ui.MiuixUI.MiuixSegmented;
import backend.ui.MiuixUI.MiuixStepper;
import backend.ui.MiuixUI.MiuixSwitch;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxSpriteGroup;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import openfl.display.BitmapData;
import openfl.display.GradientType;
import openfl.display.Shape;
import openfl.geom.Matrix;
import openfl.geom.Point;
import openfl.geom.Rectangle;

using StringTools;

class OnlineUiKit
{
	// official Miuix (HyperOS) dark surface hierarchy
	// dark: 0xFF000000 = full-screen root background
	public static var isDarkMode:Bool = true;
	public static var BG_CANVAS:Int = 0xFF000000;
	public static var BG_PANEL:Int = 0xD8121622;
	public static var BG_PANEL_SOLID:Int = 0xD8121622;
	public static var BG_CARD:Int = 0xC4161B29;
	public static var BG_CARD_HOVER:Int = 0xD4232A3E;
	public static var BG_INSET:Int = 0x22FFFFFF;
	public static var BG_GLASS_DOCK:Int = 0xCC101420;

	public static var BTN_SECONDARY:Int = 0x28FFFFFF;
	public static var BTN_SECONDARY_HOVER:Int = 0x3EFFFFFF;
	public static var BTN_SECONDARY_TXT:Int = 0xFFFFFFFF;

	public static var BORDER_SUBTLE:Int = 0x2CFFFFFF;
	public static var BORDER_STRONG:Int = 0x4EFFFFFF;
	public static var WINDOW_DIM:Int = 0x9E000000;

	public static var ACCENT_BLUE:Int = 0xFF277AF7;
	public static var ACCENT_BLUE_HOVER:Int = 0xFF3E8BFF;
	public static var ACCENT_BLUE_BG:Int = 0x2E3B82F6;
	public static var ACCENT_BLUE_TXT:Int = 0xFF60A5FA;

	public static var ACCENT_CYAN:Int = 0xFF3482FF;
	public static var ACCENT_CYAN_BG:Int = 0x2E3B82F6;

	public static var ACCENT_VIOLET:Int = 0xFF8B5CF6;
	public static var ACCENT_VIOLET_BG:Int = 0x308B5CF6;
	public static var ACCENT_VIOLET_TXT:Int = 0xFFC4B5FD;

	public static var ACCENT_GREEN:Int = 0xFF22C55E;
	public static var ACCENT_GREEN_HOVER:Int = 0xFF34D36E;
	public static var ACCENT_GREEN_BG:Int = 0x2A1F9D55;
	public static var ACCENT_GREEN_TXT:Int = 0xFF6EE7B7;

	public static var ACCENT_AMBER:Int = 0xFFF59E0B;
	public static var ACCENT_AMBER_BG:Int = 0x30F59E0B;
	public static var ACCENT_AMBER_TXT:Int = 0xFFFCD34D;

	public static var ACCENT_RED:Int = 0xFFF12522;
	public static var ACCENT_RED_BG:Int = 0x34DC2626;
	public static var ACCENT_RED_TXT:Int = 0xFFFFDAD6;

	public static var TXT_PRIMARY:Int = 0xFFF2F2F2;
	public static var TXT_SECONDARY:Int = 0xCCFFFFFF;
	public static var TXT_MUTED:Int = 0xFF9E9E9E;

	public static function applyTheme(dark:Bool)
	{
		isDarkMode = dark;
		if (dark)
		{
			BG_CANVAS = 0xFF000000;
			BG_PANEL = 0xD8121622;
			BG_PANEL_SOLID = 0xD8121622;
			BG_CARD = 0xC4161B29;
			BG_CARD_HOVER = 0xD4232A3E;
			BG_INSET = 0x22FFFFFF;
			BG_GLASS_DOCK = 0xCC101420;
			BTN_SECONDARY = 0x28FFFFFF;
			BTN_SECONDARY_HOVER = 0x3EFFFFFF;
			BTN_SECONDARY_TXT = 0xFFFFFFFF;
			BORDER_SUBTLE = 0x2CFFFFFF;
			BORDER_STRONG = 0x4EFFFFFF;
			WINDOW_DIM = 0x9E000000;
			ACCENT_BLUE = 0xFF277AF7;
			ACCENT_BLUE_HOVER = 0xFF3E8BFF;
			ACCENT_BLUE_BG = 0x2E3B82F6;
			ACCENT_BLUE_TXT = 0xFF60A5FA;
			ACCENT_CYAN = 0xFF4788FF;
			ACCENT_CYAN_BG = 0x2E3B82F6;
			ACCENT_VIOLET = 0xFF8B5CF6;
			ACCENT_VIOLET_BG = 0x308B5CF6;
			ACCENT_VIOLET_TXT = 0xFFC4B5FD;
			ACCENT_GREEN = 0xFF22C55E;
			ACCENT_GREEN_HOVER = 0xFF34D36E;
			ACCENT_GREEN_BG = 0x2A1F9D55;
			ACCENT_GREEN_TXT = 0xFF6EE7B7;
			ACCENT_AMBER = 0xFFF59E0B;
			ACCENT_AMBER_BG = 0x30F59E0B;
			ACCENT_AMBER_TXT = 0xFFFCD34D;
			ACCENT_RED = 0xFFF12522;
			ACCENT_RED_BG = 0x34DC2626;
			ACCENT_RED_TXT = 0xFFFFDAD6;
			TXT_PRIMARY = 0xFFF2F2F2;
			TXT_SECONDARY = 0xCCFFFFFF;
			TXT_MUTED = 0xFF9E9E9E;
		}
		else
		{
			BG_CANVAS = 0xFFF4F6FA;
			BG_PANEL = 0xFAFFFFFF;
			BG_PANEL_SOLID = 0xFFFFFFFF;
			BG_CARD = 0xFFFFFFFF;
			BG_CARD_HOVER = 0xFFE8ECF2;
			BG_INSET = 0xFFF2F4F8;
			BG_GLASS_DOCK = 0xFAFFFFFF;
			BTN_SECONDARY = 0xFFE6EAF0;
			BTN_SECONDARY_HOVER = 0xFFD9E1EC;
			BTN_SECONDARY_TXT = 0xFF1A1D24;
			BORDER_SUBTLE = 0xFFDDE2EA;
			BORDER_STRONG = 0xFFC5CDD8;
			WINDOW_DIM = 0x4D000000;
			ACCENT_BLUE = 0xFF3482FF;
			ACCENT_BLUE_HOVER = 0xFF4B91FF;
			ACCENT_BLUE_BG = 0xFFEAF2FF;
			ACCENT_BLUE_TXT = 0xFF3482FF;
			ACCENT_CYAN = 0xFF3482FF;
			ACCENT_CYAN_BG = 0xFFEAF2FF;
			ACCENT_VIOLET = 0xFF7C3AED;
			ACCENT_VIOLET_BG = 0xFFF3EEFF;
			ACCENT_VIOLET_TXT = 0xFF6D28D9;
			ACCENT_GREEN = 0xFF16A34A;
			ACCENT_GREEN_HOVER = 0xFF22C55E;
			ACCENT_GREEN_BG = 0xFFE6F7EC;
			ACCENT_GREEN_TXT = 0xFF15803D;
			ACCENT_AMBER = 0xFFD97706;
			ACCENT_AMBER_BG = 0xFFFEF3C7;
			ACCENT_AMBER_TXT = 0xFFB45309;
			ACCENT_RED = 0xFFE94634;
			ACCENT_RED_BG = 0xFFFCECE9;
			ACCENT_RED_TXT = 0xFFB91C1C;
			TXT_PRIMARY = 0xFF000000;
			TXT_SECONDARY = 0xCC000000;
			TXT_MUTED = 0xFF737373;
		}
	}

	static var _gfxCache:Map<String, FlxGraphic> = new Map();
	static var _gfxOrder:Array<String> = [];
	static inline final MAX_CACHED_GFX:Int = 80;

	public static function clearCache()
	{
		var remainingOrder:Array<String> = [];
		for (k in _gfxOrder)
		{
			var g = _gfxCache.get(k);
			if (g == null || g.isDestroyed)
			{
				_gfxCache.remove(k);
			}
			else if (g.useCount > 0)
			{
				// never destroy textures still bound to live widgets
				remainingOrder.push(k);
			}
			else
			{
				_gfxCache.remove(k);
				backend.Paths.destroyGraphic(g);
			}
		}
		_gfxOrder = remainingOrder;
		if (_blurRawBmp != null) { try { _blurRawBmp.dispose(); } catch (_:Dynamic) {} _blurRawBmp = null; }
	}

	public static function removeCachedGraphic(g:FlxGraphic):Void
	{
		if (g == null) return;
		if (!g.isDestroyed && g.useCount > 0) return;
		var key = g.key;
		if (key != null && _gfxCache.get(key) == g)
		{
			_gfxCache.remove(key);
			_gfxOrder.remove(key);
		}
		if (!g.isDestroyed)
		{
			g.persist = false;
			try { backend.Paths.destroyGraphic(g); } catch (_:Dynamic) {}
		}
	}

	public static function iconKeyForSkin(skin:String):String
	{
		if (skin == null || skin.trim().length == 0) return 'bf';
		var low = skin.trim().toLowerCase();
		if (low == 'pico' || low == 'pico-playable' || low == 'dad' || low == 'gf' || low == 'mom' || low == 'spooky' || low == 'monster' || low == 'senpai' || low == 'tankman' || low == 'darnell' || low == 'nene')
			return low == 'pico-playable' ? 'pico' : low;
		return 'bf';
	}

	static function storeGraphic(key:String, bmp:BitmapData):FlxGraphic
	{
		if (bmp == null || bmp.width <= 0 || bmp.height <= 0)
			return null;
		try
		{
			var stale = FlxG.bitmap.get(key);
			if (stale != null) backend.Paths.destroyGraphic(stale);
		}
		catch (_:Dynamic) {}
		var g = FlxGraphic.fromBitmapData(bmp, false, key, true);
		if (!backend.Paths.isGraphicValid(g))
		{
			g = FlxGraphic.fromBitmapData(bmp, true);
			try { bmp.dispose(); } catch (_:Dynamic) {}
			bmp = null;
		}
		if (g != null && backend.Paths.isGraphicValid(g))
		{
			g.persist = true;
			g.destroyOnNoUse = false;
			_gfxCache.set(key, g);
			_gfxOrder.remove(key);
			_gfxOrder.push(key);
			var maxBytes:Float = #if mobile 12 * 1024 * 1024 #else 28 * 1024 * 1024 #end;
			var totalBytes:Float = 0;
			for (ck in _gfxOrder)
			{
				var cg = _gfxCache.get(ck);
				if (cg != null && !cg.isDestroyed) totalBytes += (cg.width * cg.height * 4.0);
			}
			var scanIdx = 0;
			while ((_gfxOrder.length > MAX_CACHED_GFX || totalBytes > maxBytes) && scanIdx < _gfxOrder.length)
			{
				var candKey = _gfxOrder[scanIdx];
				var og = _gfxCache.get(candKey);
				if (og == null || og.isDestroyed)
				{
					_gfxOrder.splice(scanIdx, 1);
					_gfxCache.remove(candKey);
				}
				else if (candKey != key && og != g && og.useCount <= 0)
				{
					totalBytes -= (og.width * og.height * 4.0);
					_gfxOrder.splice(scanIdx, 1);
					_gfxCache.remove(candKey);
					backend.Paths.destroyGraphic(og);
				}
				else
				{
					scanIdx++;
				}
			}
			return g;
		}
		if (bmp != null)
		{
			try { bmp.dispose(); } catch (_:Dynamic) {}
		}
		return null;
	}

	public static inline function safeLoadGraphic(s:FlxSprite, g:FlxGraphic, fallbackW:Int = 2, fallbackH:Int = 2, fallbackCol:Int = 0x00000000):FlxSprite
	{
		if (s != null)
		{
			if (backend.Paths.isGraphicValid(g))
				s.loadGraphic(g);
			else
				s.makeGraphic(Std.int(Math.max(1, fallbackW)), Std.int(Math.max(1, fallbackH)), fallbackCol);
		}
		return s;
	}

	static function fetchCached(key:String):FlxGraphic
	{
		var existing = _gfxCache.get(key);
		if (backend.Paths.isGraphicValid(existing))
		{
			_gfxOrder.remove(key);
			_gfxOrder.push(key);
			return existing;
		}
		if (existing != null)
		{
			_gfxCache.remove(key);
			_gfxOrder.remove(key);
		}
		return null;
	}

	public static function getPanelGraphic(
		w:Int,
		h:Int,
		fillCol:Int,
		radius:Float,
		borderCol:Int = 0,
		borderWidth:Float = 0,
		topHighlight:Bool = false,
		leftAccentCol:Int = 0,
		leftAccentW:Int = 0
	):FlxGraphic
	{
		if (w < 2) w = 2;
		if (h < 2) h = 2;
		var key = 'ouik_p_${w}x${h}_${fillCol}_${Math.round(radius * 10)}_${borderCol}_${Math.round(borderWidth * 10)}_${topHighlight ? 1 : 0}_${leftAccentCol}_$leftAccentW';
		var hit = fetchCached(key);
		if (hit != null) return hit;

		var bmp = new BitmapData(w, h, true, 0x00000000);
		var sh = new Shape();
		var rr = Math.min(radius, Math.min(w, h) * 0.5);
		var halfB = borderWidth * 0.5;
		var rw = Math.max(1.0, w - borderWidth);
		var rh = Math.max(1.0, h - borderWidth);

		// continuous-corner squircle fill body
		sh.graphics.beginFill(fillCol & 0xFFFFFF, ((fillCol >>> 24) & 0xFF) / 255.0);
		MiuixUI.drawSquircleRect(sh.graphics, halfB, halfB, rw, rh, rr);
		sh.graphics.endFill();

		if (leftAccentCol != 0 && leftAccentW > 0)
		{
			var padY = Math.max(4.0, rr * 0.62);
			var barH = Math.max(4.0, h - padY * 2.0);
			sh.graphics.beginFill(leftAccentCol & 0xFFFFFF, ((leftAccentCol >>> 24) & 0xFF) / 255.0);
			sh.graphics.drawRoundRect(borderWidth + 2, padY, leftAccentW, barH, leftAccentW, leftAccentW);
			sh.graphics.endFill();
		}

		// artificial specular hairlines disabled for flat Miuix elevation
		if (false && topHighlight && w > 28)
		{
			var hlPad = Math.max(12.0, rr * 1.24);
			var hlW = w - hlPad * 2.0;
			if (hlW > 6.0)
			{
				sh.graphics.beginFill(0xFFFFFF, 0.11);
				sh.graphics.drawRect(hlPad, Math.max(1.0, borderWidth), hlW, 1.0);
				sh.graphics.endFill();
				if (h > 28)
				{
					sh.graphics.beginFill(0x000000, 0.24);
					sh.graphics.drawRect(hlPad, h - Math.max(2.0, borderWidth + 1.0), hlW, 1.0);
					sh.graphics.endFill();
				}
			}
		}

		if (borderWidth > 0 && borderCol != 0)
		{
			sh.graphics.lineStyle(borderWidth, borderCol & 0xFFFFFF, ((borderCol >>> 24) & 0xFF) / 255.0);
			MiuixUI.drawSquircleRect(sh.graphics, halfB, halfB, rw, rh, rr);
		}

		bmp.draw(sh, null, null, null, null, true);
		return storeGraphic(key, bmp);
	}

	public static function makeGlassPanel(
		x:Float,
		y:Float,
		w:Int,
		h:Int,
		fillCol:Int = -1,
		radius:Float = 16,
		borderCol:Int = -1,
		borderWidth:Float = 0.0,
		topHighlight:Bool = false,
		?cam:FlxCamera
	):FlxSprite
	{
		if (fillCol == -1) fillCol = BG_PANEL;
		if (borderCol == -1) borderCol = (borderWidth > 0 ? BORDER_SUBTLE : 0);
		var gfx = getPanelGraphic(w, h, fillCol, radius, borderCol, borderWidth, topHighlight);
		var s = new FlxSprite(x, y);
		if (gfx != null && backend.Paths.isGraphicValid(gfx))
			s.loadGraphic(gfx);
		else
			s.makeGraphic(Std.int(Math.max(2, w)), Std.int(Math.max(2, h)), fillCol);
		s.antialiasing = true;
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	/**
	 * Captures a tiny 160x90 (1/8x) downscaled backdrop of a stage FlxGroup using exact camera projection,
	 * applies a vibrancy boost (like iOS/HyperOS frosted glass) and 3-pass separable Gaussian-like blur.
	 * Runs once per stage load (~1ms), zero per-frame cost.
	 */
	// Reusable scratch buffers for zero-allocation separable box blur
	static var _blurR:haxe.ds.Vector<Float> = null;
	static var _blurG:haxe.ds.Vector<Float> = null;
	static var _blurB:haxe.ds.Vector<Float> = null;
	static var _blurRT:haxe.ds.Vector<Float> = null;
	static var _blurGT:haxe.ds.Vector<Float> = null;
	static var _blurBT:haxe.ds.Vector<Float> = null;
	static var _blurScratchCap:Int = 0;
	static var _blurRawBmp:BitmapData = null;

	static function drawBlurGroupRecursive(grp:flixel.group.FlxTypedGroup<flixel.FlxBasic>, cam:FlxCamera, fullW:Float, fullH:Float, sxRatio:Float, syRatio:Float, zoom:Float, raw:BitmapData, mat:Matrix, depth:Int):Bool
	{
		if (grp == null || grp.members == null || depth > 4) return false;
		var drew = false;
		for (m in grp.members)
		{
			if (m == null || !m.exists || !m.visible) continue;
			if (Std.isOfType(m, flixel.group.FlxSpriteGroup.FlxTypedSpriteGroup))
			{
				var sg:flixel.group.FlxSpriteGroup = cast m;
				if (sg.cameras != null && sg.cameras.length > 0 && sg.cameras.indexOf(cam) == -1) continue;
				if (drawBlurGroupRecursive(cast sg.group, cam, fullW, fullH, sxRatio, syRatio, zoom, raw, mat, depth + 1))
					drew = true;
				continue;
			}
			if (Std.isOfType(m, flixel.group.FlxGroup.FlxTypedGroup))
			{
				if (drawBlurGroupRecursive(cast m, cam, fullW, fullH, sxRatio, syRatio, zoom, raw, mat, depth + 1))
					drew = true;
				continue;
			}
			var spr = Std.downcast(m, FlxSprite);
			if (spr == null || spr.alpha <= 0.02) continue;
			if (spr.cameras != null && spr.cameras.length > 0 && spr.cameras.indexOf(cam) == -1) continue;
			var bmp:BitmapData = (spr.graphic != null && spr.graphic.bitmap != null) ? spr.graphic.bitmap : null;
			if (bmp == null || !bmp.readable || bmp.image == null || bmp.width <= 0 || bmp.height <= 0) continue;

			var sfX:Float = spr.scrollFactor != null ? spr.scrollFactor.x : 1.0;
			var sfY:Float = spr.scrollFactor != null ? spr.scrollFactor.y : 1.0;
			var scX:Float = spr.scale.x;
			var scY:Float = spr.scale.y;
			var wx:Float = spr.x - spr.offset.x + spr.origin.x * (1.0 - scX);
			var wy:Float = spr.y - spr.offset.y + spr.origin.y * (1.0 - scY);
			var screenX:Float = (wx - cam.scroll.x * sfX - fullW * 0.5) * zoom + fullW * 0.5;
			var screenY:Float = (wy - cam.scroll.y * sfY - fullH * 0.5) * zoom + fullH * 0.5;

			mat.identity();
			if (spr.flipX)
			{
				mat.scale(-1.0, 1.0);
				mat.translate(bmp.width, 0.0);
			}
			if (spr.flipY)
			{
				mat.scale(1.0, -1.0);
				mat.translate(0.0, bmp.height);
			}
			mat.scale(scX * zoom * sxRatio, scY * zoom * syRatio);
			mat.translate(screenX * sxRatio, screenY * syRatio);

			var ct:openfl.geom.ColorTransform = null;
			if (spr.alpha < 0.99 || spr.color != 0xFFFFFF)
			{
				var rMul:Float = ((spr.color >> 16) & 0xFF) / 255.0;
				var gMul:Float = ((spr.color >> 8) & 0xFF) / 255.0;
				var bMul:Float = (spr.color & 0xFF) / 255.0;
				ct = new openfl.geom.ColorTransform(rMul, gMul, bMul, spr.alpha);
			}
			// Crop to current animation frame when sprite is a spritesheet (prevents drawing entire atlas & fixes flipX!)
			if (spr.frame != null && spr.frame.frame != null && (spr.frame.frame.width < bmp.width || spr.frame.frame.height < bmp.height))
			{
				var fr = spr.frame.frame;
				var fMat = new Matrix();
				fMat.translate(-fr.x, -fr.y);
				if (spr.flipX)
				{
					fMat.scale(-1.0, 1.0);
					fMat.translate(fr.width, 0.0);
				}
				if (spr.flipY)
				{
					fMat.scale(1.0, -1.0);
					fMat.translate(0.0, fr.height);
				}
				fMat.scale(scX * zoom * sxRatio, scY * zoom * syRatio);
				fMat.translate(screenX * sxRatio, screenY * syRatio);
				var clip = new Rectangle(screenX * sxRatio, screenY * syRatio, fr.width * Math.abs(scX) * zoom * sxRatio, fr.height * Math.abs(scY) * zoom * syRatio);
				raw.draw(bmp, fMat, ct, null, clip, true);
			}
			else
			{
				raw.draw(bmp, mat, ct, null, null, true);
			}
			drew = true;
		}
		return drew;
	}

	public static function captureStageBackdropBlur(stageGroup:flixel.group.FlxGroup, cam:FlxCamera, bgCol:Int = 0xFF0A0D18, blurRadius:Int = 1, blurPasses:Int = 2, saturation:Float = 1.18, ?dstBmp:BitmapData):BitmapData
	{
		if ((backend.ClientPrefs.data != null && backend.ClientPrefs.data.lowQuality) || mobile.StorageUtil.isUltraLowRamDevice())
			return null;
		if (stageGroup == null || cam == null)
			return null;

		var bw:Int = 160;
		var bh:Int = 90;
		var fullW:Float = Math.max(1.0, FlxG.width);
		var fullH:Float = Math.max(1.0, FlxG.height);
		var sxRatio:Float = bw / fullW;
		var syRatio:Float = bh / fullH;
		var zoom:Float = (cam.zoom > 0.01) ? cam.zoom : 1.0;

		if (_blurRawBmp == null || _blurRawBmp.width != bw || _blurRawBmp.height != bh)
		{
			if (_blurRawBmp != null) try { _blurRawBmp.dispose(); } catch (_:Dynamic) {}
			_blurRawBmp = new BitmapData(bw, bh, false, bgCol | 0xFF000000);
		}
		else
		{
			_blurRawBmp.fillRect(_blurRawBmp.rect, bgCol | 0xFF000000);
		}

		var drawnAny = false;
		try
		{
			var mat = new Matrix();
			drawnAny = drawBlurGroupRecursive(cast stageGroup, cam, fullW, fullH, sxRatio, syRatio, zoom, _blurRawBmp, mat, 0);
		}
		catch (_:Dynamic) {}

		if (!drawnAny)
			return null;

		// 160x90 = 14.4k px (< 0.4ms on desktop CPP with reused buffers, 0 heap churn!)
		try
		{
			return fastSeparableFrostedBlur(_blurRawBmp, blurRadius, blurPasses, saturation, dstBmp);
		}
		catch (_:Dynamic)
		{
			return dstBmp;
		}
	}

	/**
	 * One-shot intense multi-camera state snapshot blur (used by frosted glass modals).
	 * Runs once when opening a modal (< 1.5ms on desktop CPP), zero per-frame cost.
	 */
	public static function captureStateBackdropBlur(state:flixel.FlxState, ?skipCam:FlxCamera, bgCol:Int = 0xFF080B14, blurRadius:Int = 6, blurPasses:Int = 4, saturation:Float = 1.32, ?dstBmp:BitmapData):BitmapData
	{
		if (state == null || mobile.StorageUtil.isUltraLowRamDevice())
			return null;

		var bw:Int = 160;
		var bh:Int = 90;
		var fullW:Float = Math.max(1.0, FlxG.width);
		var fullH:Float = Math.max(1.0, FlxG.height);
		var sxRatio:Float = bw / fullW;
		var syRatio:Float = bh / fullH;

		if (_blurRawBmp == null || _blurRawBmp.width != bw || _blurRawBmp.height != bh)
		{
			if (_blurRawBmp != null) try { _blurRawBmp.dispose(); } catch (_:Dynamic) {}
			_blurRawBmp = new BitmapData(bw, bh, false, bgCol | 0xFF000000);
		}
		else
		{
			_blurRawBmp.fillRect(_blurRawBmp.rect, bgCol | 0xFF000000);
		}

		var drawnAny = false;
		try
		{
			var mat = new Matrix();
			var cams = FlxG.cameras.list;
			for (c in cams)
			{
				if (c == null || c == skipCam || !c.exists || !c.visible || c.alpha <= 0.02) continue;
				var zoom:Float = (c.zoom > 0.01) ? c.zoom : 1.0;
				if (drawBlurGroupRecursive(cast state, c, fullW, fullH, sxRatio, syRatio, zoom, _blurRawBmp, mat, 0))
					drawnAny = true;
			}
		}
		catch (_:Dynamic) {}

		if (!drawnAny)
			return null;

		return fastSeparableFrostedBlur(_blurRawBmp, blurRadius, blurPasses, saturation, dstBmp);
	}

	/**
	 * Clips a blurred 160x90 backdrop bitmap into a rounded squircle shape with zero tint/border.
	 * Pair under a translucent frosted card so callers can tint sprite.color smoothly at zero CPU cost.
	 */
	public static function buildBlurredSliceBitmap(backdrop:BitmapData, x:Float, y:Float, w:Int, h:Int, radius:Float):BitmapData
	{
		if (backdrop == null || backdrop.width <= 0 || backdrop.height <= 0 || w <= 2 || h <= 2)
			return null;
		var bmp = new BitmapData(w, h, true, 0x00000000);
		var rr = Math.min(radius, Math.min(w, h) * 0.5);
		var sh = new Shape();
		var g = sh.graphics;
		var sx = backdrop.width / Math.max(1.0, FlxG.width);
		var sy = backdrop.height / Math.max(1.0, FlxG.height);
		var mat = new Matrix();
		mat.translate(-x * sx, -y * sy);
		mat.scale(1.0 / sx, 1.0 / sy);
		g.beginBitmapFill(backdrop, mat, false, true);
		MiuixUI.drawSquircleRect(g, 0, 0, w, h, rr);
		g.endFill();
		bmp.draw(sh, null, null, null, null, true);
		return bmp;
	}

	public static function fastSeparableFrostedBlur(src:BitmapData, radius:Int, passes:Int, saturation:Float, ?dstBmp:BitmapData):BitmapData
	{
		var w = src.width;
		var h = src.height;
		var n = w * h;

		if (_blurR == null || _blurScratchCap < n)
		{
			_blurR = new haxe.ds.Vector<Float>(n);
			_blurG = new haxe.ds.Vector<Float>(n);
			_blurB = new haxe.ds.Vector<Float>(n);
			_blurRT = new haxe.ds.Vector<Float>(n);
			_blurGT = new haxe.ds.Vector<Float>(n);
			_blurBT = new haxe.ds.Vector<Float>(n);
			_blurScratchCap = n;
		}
		var rArr = _blurR;
		var gArr = _blurG;
		var bArr = _blurB;
		var rTmp = _blurRT;
		var gTmp = _blurGT;
		var bTmp = _blurBT;

		// Endian-safe pixel read (works identically on Windows/Android/macOS/Linux; 160x90 = 14.4k px < 0.3ms)
		src.lock();
		var idx0 = 0;
		for (y in 0...h)
		{
			for (x in 0...w)
			{
				var c:Int = src.getPixel(x, y);
				rArr[idx0] = (c >> 16) & 0xFF;
				gArr[idx0] = (c >> 8) & 0xFF;
				bArr[idx0] = c & 0xFF;
				idx0++;
			}
		}
		src.unlock();

		var win = radius * 2 + 1;
		var inv = 1.0 / win;
		for (_p in 0...passes)
		{
			// Horizontal pass
			for (y in 0...h)
			{
				var row = y * w;
				var rs = 0.0; var gs = 0.0; var bs = 0.0;
				for (k in -radius...radius + 1)
				{
					var cx = k < 0 ? 0 : (k >= w ? w - 1 : k);
					var idx = row + cx;
					rs += rArr[idx]; gs += gArr[idx]; bs += bArr[idx];
				}
				for (x in 0...w)
				{
					var dst = row + x;
					rTmp[dst] = rs * inv; gTmp[dst] = gs * inv; bTmp[dst] = bs * inv;
					var xSub = x - radius; if (xSub < 0) xSub = 0;
					var xAdd = x + radius + 1; if (xAdd >= w) xAdd = w - 1;
					var iSub = row + xSub; var iAdd = row + xAdd;
					rs += rArr[iAdd] - rArr[iSub];
					gs += gArr[iAdd] - gArr[iSub];
					bs += bArr[iAdd] - bArr[iSub];
				}
			}
			// Vertical pass
			for (x in 0...w)
			{
				var rs = 0.0; var gs = 0.0; var bs = 0.0;
				for (k in -radius...radius + 1)
				{
					var cy = k < 0 ? 0 : (k >= h ? h - 1 : k);
					var idx = cy * w + x;
					rs += rTmp[idx]; gs += gTmp[idx]; bs += bTmp[idx];
				}
				for (y in 0...h)
				{
					var dst = y * w + x;
					rArr[dst] = rs * inv; gArr[dst] = gs * inv; bArr[dst] = bs * inv;
					var ySub = y - radius; if (ySub < 0) ySub = 0;
					var yAdd = y + radius + 1; if (yAdd >= h) yAdd = h - 1;
					var iSub = ySub * w + x; var iAdd = yAdd * w + x;
					rs += rTmp[iAdd] - rTmp[iSub];
					gs += gTmp[iAdd] - gTmp[iSub];
					bs += bTmp[iAdd] - bTmp[iSub];
				}
			}
		}

		var out:BitmapData = (dstBmp != null && dstBmp.readable && dstBmp.image != null && dstBmp.width == w && dstBmp.height == h)
			? dstBmp
			: new BitmapData(w, h, false, 0xFF000000);
		out.lock();
		var outIdx = 0;
		for (y in 0...h)
		{
			for (x in 0...w)
			{
				var r = rArr[outIdx];
				var g = gArr[outIdx];
				var b = bArr[outIdx];
				// iOS/HyperOS vibrancy boost so frosted glass keeps rich stage hue
				var lum = r * 0.2126 + g * 0.7152 + b * 0.0722;
				r = lum + (r - lum) * saturation;
				g = lum + (g - lum) * saturation;
				b = lum + (b - lum) * saturation;
				var ri = r < 0 ? 0 : (r > 255 ? 255 : Std.int(r));
				var gi = g < 0 ? 0 : (g > 255 ? 255 : Std.int(g));
				var bi = b < 0 ? 0 : (b > 255 ? 255 : Std.int(b));
				out.setPixel(x, y, (ri << 16) | (gi << 8) | bi);
				outIdx++;
			}
		}
		out.unlock();
		#if (lime && openfl)
		if (out == dstBmp)
		{
			@:privateAccess out.__surface = null;
			if (out.image != null)
			{
				out.image.dirty = true;
				out.image.version++;
			}
		}
		#end
		return out;
	}

	/**
	 * Builds a crisp iOS/HyperOS frosted glass rounded card bitmap sampled directly
	 * from the cached 160x90 blurred backdrop at screen-space (x, y, w, h).
	 */
	public static function buildFrostedCardBitmap(
		backdrop:BitmapData,
		x:Float,
		y:Float,
		w:Int,
		h:Int,
		radius:Float,
		tintCol:Int = 0x70121620,
		borderCol:Int = 0x4EFFFFFF,
		borderWidth:Float = 1.2,
		sheenAlpha:Float = 0.14,
		cardScale:Float = 1.0,
		?dstBmp:BitmapData
	):BitmapData
	{
		if (w <= 2 || h <= 2) return (dstBmp != null) ? dstBmp : new BitmapData(2, 2, true, 0x00000000);
		var reuseDst:Bool = (dstBmp != null && dstBmp.readable && dstBmp.image != null && dstBmp.width == w && dstBmp.height == h);
		var bmp:BitmapData = reuseDst
			? dstBmp
			: new BitmapData(w, h, true, 0x00000000);
		if (reuseDst)
		{
			bmp.fillRect(bmp.rect, 0x00000000);
			@:privateAccess bmp.__surface = null;
		}
		var rr = Math.min(radius, Math.min(w, h) * 0.5);
		var halfB = borderWidth * 0.5;
		var rw = Math.max(1.0, w - borderWidth);
		var rh = Math.max(1.0, h - borderWidth);

		var sh = new Shape();
		var g = sh.graphics;

		// 1. Sample creamy blurred backdrop inside rounded squircle path (supports live zoomed cardScale)
		if (backdrop != null && backdrop.width > 0 && backdrop.height > 0)
		{
			var sx = backdrop.width / Math.max(1.0, FlxG.width);
			var sy = backdrop.height / Math.max(1.0, FlxG.height);
			var cs = (cardScale > 0.05) ? cardScale : 1.0;
			var mat = new Matrix();
			mat.translate(-x * sx, -y * sy);
			mat.scale(1.0 / (sx * cs), 1.0 / (sy * cs));
			g.beginBitmapFill(backdrop, mat, false, true);
			MiuixUI.drawSquircleRect(g, halfB, halfB, rw, rh, rr);
			g.endFill();
		}

		// 2. Clean translucent Miuix glass tint (lets blurred stage colors glow through clearly!)
		var ta = ((tintCol >>> 24) & 0xFF) / 255.0;
		var hasRealBackdrop = (backdrop != null && backdrop.width > 0 && backdrop.height > 0);
		if (isDarkMode && !hasRealBackdrop)
		{
			g.beginFill(0xFFFFFF, 0.04);
			MiuixUI.drawSquircleRect(g, halfB, halfB, rw, rh, rr);
			g.endFill();
		}
		g.beginFill(tintCol & 0xFFFFFF, ta);
		MiuixUI.drawSquircleRect(g, halfB, halfB, rw, rh, rr);
		g.endFill();

		// 3. Soft vertical frosted glass sheen gradient (top-lit depth, no harsh banding)
		if (sheenAlpha > 0.005)
		{
			var gm = new Matrix();
			gm.createGradientBox(w, h, Math.PI * 0.5, 0, 0);
			g.beginGradientFill(GradientType.LINEAR, [0xFFFFFF, 0xFFFFFF, 0x000000], [sheenAlpha, sheenAlpha * 0.14, 0.06], [0, 118, 255], gm);
			MiuixUI.drawSquircleRect(g, halfB, halfB, rw, rh, rr);
			g.endFill();
		}

		// 4. Single clean uniform specular hairline border (crisp on all corners, no jagged Fresnel rings)
		if (borderWidth > 0 && borderCol != 0)
		{
			var ba = ((borderCol >>> 24) & 0xFF) / 255.0;
			g.lineStyle(borderWidth, borderCol & 0xFFFFFF, ba);
			MiuixUI.drawSquircleRect(g, halfB, halfB, rw, rh, rr);
		}

		bmp.draw(sh, null, null, null, null, true);
		#if (lime && openfl)
		if (reuseDst && bmp.image != null)
		{
			bmp.image.dirty = true;
			bmp.image.version++;
		}
		#end
		return bmp;
	}

	public static function tintColor(col:Int, amt:Float):Int
	{
		var a = (col >>> 24) & 0xFF;
		var r = (col >> 16) & 0xFF;
		var g = (col >> 8) & 0xFF;
		var b = col & 0xFF;
		r = Std.int(Math.min(255, r + (255 - r) * amt));
		g = Std.int(Math.min(255, g + (255 - g) * amt));
		b = Std.int(Math.min(255, b + (255 - b) * amt));
		return (a << 24) | (r << 16) | (g << 8) | b;
	}

	public static function shadeColor(col:Int, amt:Float):Int
	{
		var a = (col >>> 24) & 0xFF;
		var r = Std.int(((col >> 16) & 0xFF) * (1.0 - amt));
		var g = Std.int(((col >> 8) & 0xFF) * (1.0 - amt));
		var b = Std.int((col & 0xFF) * (1.0 - amt));
		return (a << 24) | (r << 16) | (g << 8) | b;
	}

	static function traceRoundVars(g:openfl.display.Graphics, x:Float, y:Float, w:Float, h:Float, rtl:Float, rtr:Float, rbr:Float, rbl:Float)
	{
		var hm = Math.min(w, h) * 0.5;
		rtl = Math.min(rtl, hm);
		rtr = Math.min(rtr, hm);
		rbr = Math.min(rbr, hm);
		rbl = Math.min(rbl, hm);
		g.moveTo(x + rtl, y);
		g.lineTo(x + w - rtr, y);
		if (rtr > 0) g.cubicCurveTo(x + w - rtr * 0.448, y, x + w, y + rtr * 0.448, x + w, y + rtr);
		g.lineTo(x + w, y + h - rbr);
		if (rbr > 0) g.cubicCurveTo(x + w, y + h - rbr * 0.448, x + w - rbr * 0.448, y + h, x + w - rbr, y + h);
		g.lineTo(x + rbl, y + h);
		if (rbl > 0) g.cubicCurveTo(x + rbl * 0.448, y + h, x, y + h - rbl * 0.448, x, y + h - rbl);
		g.lineTo(x, y + rtl);
		if (rtl > 0) g.cubicCurveTo(x, y + rtl * 0.448, x + rtl * 0.448, y, x + rtl, y);
	}

	static function traceClippedTopBand(g:openfl.display.Graphics, x:Float, y:Float, w:Float, bandH:Float, rr:Float)
	{
		if (bandH <= 0.5) return;
		if (bandH >= rr)
		{
			traceRoundVars(g, x, y, w, bandH, rr, rr, 0, 0);
			return;
		}
		var dy:Float = rr - bandH;
		var inset:Float = rr - Math.sqrt(Math.max(0.0, rr * rr - dy * dy));
		var aEnd:Float = Math.asin(-dy / rr); // between -PI/2 (at y) and 0 (at y + rr)
		g.moveTo(x + rr, y);
		g.lineTo(x + w - rr, y);
		var steps = 8;
		for (i in 1...steps + 1)
		{
			var a = -Math.PI * 0.5 + (aEnd - (-Math.PI * 0.5)) * (i / steps);
			g.lineTo(x + w - rr + Math.cos(a) * rr, y + rr + Math.sin(a) * rr);
		}
		g.lineTo(x + inset, y + bandH);
		for (i in 1...steps + 1)
		{
			var aL = Math.PI - aEnd + (Math.PI * 1.5 - (Math.PI - aEnd)) * (i / steps);
			g.lineTo(x + rr + Math.cos(aL) * rr, y + rr + Math.sin(aL) * rr);
		}
	}

	static function traceClippedBotBand(g:openfl.display.Graphics, x:Float, yBottom:Float, w:Float, bandH:Float, rr:Float)
	{
		if (bandH <= 0.5) return;
		if (bandH >= rr)
		{
			traceRoundVars(g, x, yBottom - bandH, w, bandH, 0, 0, rr, rr);
			return;
		}
		var dy:Float = rr - bandH;
		var inset:Float = rr - Math.sqrt(Math.max(0.0, rr * rr - dy * dy));
		var aStart:Float = Math.asin(dy / rr); // between 0 and PI/2
		var cy:Float = yBottom - rr;
		g.moveTo(x + inset, yBottom - bandH);
		g.lineTo(x + w - inset, yBottom - bandH);
		var steps = 8;
		for (i in 1...steps + 1)
		{
			var aR = aStart + (Math.PI * 0.5 - aStart) * (i / steps);
			g.lineTo(x + w - rr + Math.cos(aR) * rr, cy + Math.sin(aR) * rr);
		}
		g.lineTo(x + rr, yBottom);
		for (i in 1...steps + 1)
		{
			var aL = Math.PI * 0.5 + (Math.PI - aStart - Math.PI * 0.5) * (i / steps);
			g.lineTo(x + rr + Math.cos(aL) * rr, cy + Math.sin(aL) * rr);
		}
	}

	static function tracePoly(g:openfl.display.Graphics, pts:Array<Float>)
	{
		if (pts.length < 4) return;
		g.moveTo(pts[0], pts[1]);
		var i = 2;
		while (i < pts.length)
		{
			g.lineTo(pts[i], pts[i + 1]);
			i += 2;
		}
		g.lineTo(pts[0], pts[1]);
	}

	public static function getGamePanelGraphic(
		w:Int,
		h:Int,
		fillCol:Int,
		radius:Float = 18,
		strokeW:Float = 3.5,
		shadowDy:Int = 5,
		topSheen:Bool = true,
		bevelCol:Int = 0,
		headerBandH:Int = 0,
		headerBandCol:Int = 0
	):FlxGraphic
	{
		if (w < 4) w = 4;
		if (h < 4) h = 4;
		var key = 'ouik_gp3_${w}x${h}_${fillCol}_${Math.round(radius * 10)}_${Math.round(strokeW * 10)}_${shadowDy}_${topSheen ? 1 : 0}_${bevelCol}_${headerBandH}_${headerBandCol}';
		var hit = fetchCached(key);
		if (hit != null) return hit;

		var padX:Int = shadowDy > 0 ? 4 : 0;
		var bmpW:Int = w + padX;
		var bmpH:Int = h + shadowDy;
		var bmp = new BitmapData(bmpW, bmpH, true, 0x00000000);
		var sh = new Shape();
		var rr = Math.min(radius, Math.min(w, h) * 0.5);
		var halfB = strokeW * 0.5;
		var rw = Math.max(2.0, w - strokeW);
		var rh = Math.max(2.0, h - strokeW);
		var fillAlpha = ((fillCol >>> 24) & 0xFF) / 255.0;

		if (shadowDy > 0)
		{
			sh.graphics.beginFill(0x04050B, 0.92);
			traceRoundVars(sh.graphics, halfB + 3.5, halfB + shadowDy, rw, rh, rr, rr, rr, rr);
			sh.graphics.endFill();
		}

		sh.graphics.beginFill(fillCol & 0xFFFFFF, fillAlpha);
		traceRoundVars(sh.graphics, halfB, halfB, rw, rh, rr, rr, rr, rr);
		sh.graphics.endFill();

		if (headerBandH > 0 && headerBandCol != 0 && rh > headerBandH + 6)
		{
			var hbCol:Int = headerBandCol;
			var hbA = ((hbCol >>> 24) & 0xFF) / 255.0;
			sh.graphics.beginFill(hbCol & 0xFFFFFF, hbA);
			traceClippedTopBand(sh.graphics, halfB, halfB, rw, headerBandH, rr);
			sh.graphics.endFill();
		}
		else if (bevelCol != 0 && rh > 20)
		{
			// 3-band flat cartoon shading clipped to the outer rounded corners
			if (topSheen)
			{
				var topH = Math.max(8.0, Math.round(rh * 0.23));
				var topCol:Int = tintColor(fillCol, 0.20);
				sh.graphics.beginFill(topCol & 0xFFFFFF, fillAlpha);
				traceClippedTopBand(sh.graphics, halfB, halfB, rw, topH, rr);
				sh.graphics.endFill();
			}
			var bevH = Math.max(6.0, Math.round(rh * 0.16));
			sh.graphics.beginFill(bevelCol & 0xFFFFFF, ((bevelCol >>> 24) & 0xFF) / 255.0);
			traceClippedBotBand(sh.graphics, halfB, halfB + rh, rw, bevH, rr);
			sh.graphics.endFill();
		}

		if (strokeW > 0)
		{
			sh.graphics.lineStyle(strokeW, 0x07080F, 1.0);
			traceRoundVars(sh.graphics, halfB, halfB, rw, rh, rr, rr, rr, rr);
		}

		bmp.draw(sh, null, null, null, null, true);
		return storeGraphic(key, bmp);
	}

	public static function getFadeBandGraphic(w:Int, h:Int, peakAlpha:Float = 0.58, fadeEdgePx:Int = 28):FlxGraphic
	{
		if (w < 16) w = 16;
		if (h < 12) h = 12;
		var qw = Std.int(Math.ceil(w / 4.0) * 4);
		var qh = Std.int(Math.ceil(h / 2.0) * 2);
		var aKey = Math.round(Math.max(0.05, Math.min(1.0, peakAlpha)) * 100);
		var edge = Std.int(Math.max(6, Math.min(Math.floor(qw * 0.36), fadeEdgePx)));
		var key = 'ouik_fband_${qw}x${qh}_${aKey}_$edge';
		var hit = fetchCached(key);
		if (hit != null) return hit;

		var bmp = new BitmapData(qw, qh, true, 0x00000000);
		var sh = new Shape();
		var peak = aKey / 100.0;
		var rIn = Std.int(Math.max(1, Math.min(120, Math.round((edge / qw) * 255.0))));
		var rMidL = Std.int(Math.max(1, Math.round(rIn * 0.55)));
		var rOut:Int = 255 - rIn;
		var rMidR:Int = 255 - rMidL;
		var mat = new openfl.geom.Matrix();
		mat.createGradientBox(qw, qh, 0, 0, 0);
		sh.graphics.beginGradientFill(
			openfl.display.GradientType.LINEAR,
			[0x0A0C12, 0x0A0C12, 0x0A0C12, 0x0A0C12, 0x0A0C12, 0x0A0C12],
			[0.0, peak * 0.44, peak, peak, peak * 0.44, 0.0],
			[0, rMidL, rIn, rOut, rMidR, 255],
			mat
		);
		sh.graphics.drawRect(0, 0, qw, qh);
		sh.graphics.endFill();
		bmp.draw(sh, null, null, null, null, true);
		return storeGraphic(key, bmp);
	}

	public static function getTeamDotGraphic(diameter:Int = 6, color:Int = 0xFF60CAF0):FlxGraphic
	{
		var d = Std.int(Math.max(4, diameter));
		var rgb:Int = color & 0xFFFFFF;
		var key = 'ouik_tdot_${d}_$rgb';
		var hit = fetchCached(key);
		if (hit != null) return hit;

		var pad = 2;
		var sz:Int = d + pad * 2;
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var sh = new Shape();
		var c = sz * 0.5;
		sh.graphics.beginFill(0x06080F, 0.72);
		sh.graphics.drawCircle(c, c, d * 0.5 + 0.9);
		sh.graphics.endFill();
		sh.graphics.beginFill(rgb, 0.96);
		sh.graphics.drawCircle(c, c, d * 0.5);
		sh.graphics.endFill();
		bmp.draw(sh, null, null, null, null, true);
		return storeGraphic(key, bmp);
	}

	public static function getNameplateBandGraphic(w:Int, h:Int = 24, accentColor:Int = 0xFF60CAF0):FlxGraphic
	{
		if (w < 24) w = 24;
		if (h < 14) h = 14;
		var qw = Std.int(Math.ceil(w / 4.0) * 4);
		var qh = Std.int(Math.ceil(h / 2.0) * 2);
		var rgb:Int = accentColor & 0xFFFFFF;
		var key = 'ouik_npband_${qw}x${qh}_$rgb';
		var hit = fetchCached(key);
		if (hit != null) return hit;

		var bmp = new BitmapData(qw, qh, true, 0x00000000);
		var sh = new Shape();
		var edge = Math.max(10.0, Math.min(qw * 0.30, 24.0));
		var rIn = Std.int(Math.max(1, Math.min(115, Math.round((edge / qw) * 255.0))));
		var rMidL = Std.int(Math.max(1, Math.round(rIn * 0.55)));
		var rOut:Int = 255 - rIn;
		var rMidR:Int = 255 - rMidL;

		var mat = new openfl.geom.Matrix();
		mat.createGradientBox(qw, qh, 0, 0, 0);
		sh.graphics.beginGradientFill(
			openfl.display.GradientType.LINEAR,
			[0x090C14, 0x090C14, 0x090C14, 0x090C14, 0x090C14, 0x090C14],
			[0.0, 0.28, 0.58, 0.58, 0.28, 0.0],
			[0, rMidL, rIn, rOut, rMidR, 255],
			mat
		);
		sh.graphics.drawRect(0, 0, qw, qh);
		sh.graphics.endFill();

		// delicate bottom fading team accent line
		var lineEdge = Std.int(Math.min(118, Math.round(rIn * 1.15)));
		sh.graphics.beginGradientFill(
			openfl.display.GradientType.LINEAR,
			[rgb, rgb, rgb, rgb],
			[0.0, 0.85, 0.85, 0.0],
			[0, lineEdge, 255 - lineEdge, 255],
			mat
		);
		sh.graphics.drawRect(0, qh - 2, qw, 2);
		sh.graphics.endFill();

		bmp.draw(sh, null, null, null, null, true);
		return storeGraphic(key, bmp);
	}

	public static function getSlantedPanelGraphic(
		w:Int,
		h:Int,
		fillCol:Int,
		skewPx:Float = 12,
		strokeW:Float = 4.2,
		shadowDy:Int = 7,
		bevelCol:Int = 0
	):FlxGraphic
	{
		if (w < 16) w = 16;
		if (h < 16) h = 16;
		var skKey = Math.round(skewPx * 10);
		var key = 'ouik_sl_${w}x${h}_${fillCol}_${skKey}_${Math.round(strokeW * 10)}_${shadowDy}_$bevelCol';
		var hit = fetchCached(key);
		if (hit != null) return hit;

		var padX:Int = shadowDy > 0 ? 5 : 0;
		var bmpW:Int = w + padX;
		var bmpH:Int = h + shadowDy;
		var bmp = new BitmapData(bmpW, bmpH, true, 0x00000000);
		var sh = new Shape();

		var halfB = strokeW * 0.5;
		var rw = Math.max(8.0, w - strokeW);
		var rh = Math.max(8.0, h - strokeW);
		var sk = Math.min(skewPx, rw * 0.25);

		var lxT:Float = halfB + sk;
		var rxT:Float = halfB + rw;
		var rxB:Float = halfB + rw - sk;
		var lxB:Float = halfB;
		var yT:Float = halfB;
		var yB:Float = halfB + rh;

		inline function interpX(baseTop:Float, baseBot:Float, t:Float):Float
			return baseTop + (baseBot - baseTop) * t;

		// hard offset drop shadow
		if (shadowDy > 0)
		{
			var sDx = 4.5;
			var sDy:Float = shadowDy;
			sh.graphics.beginFill(0x04050B, 0.94);
			tracePoly(sh.graphics, [lxT + sDx, yT + sDy, rxT + sDx, yT + sDy, rxB + sDx, yB + sDy, lxB + sDx, yB + sDy]);
			sh.graphics.endFill();
		}

		// main body
		sh.graphics.beginFill(fillCol & 0xFFFFFF, 1.0);
		tracePoly(sh.graphics, [lxT, yT, rxT, yT, rxB, yB, lxB, yB]);
		sh.graphics.endFill();

		var t1 = 0.23;
		var y1:Float = yT + rh * t1;
		sh.graphics.beginFill(tintColor(fillCol, 0.20) & 0xFFFFFF, 1.0);
		tracePoly(sh.graphics, [lxT, yT, rxT, yT, interpX(rxT, rxB, t1), y1, interpX(lxT, lxB, t1), y1]);
		sh.graphics.endFill();

		// bottom bevel lip (16%)
		var t2 = 0.84;
		var y2:Float = yT + rh * t2;
		var bCol:Int = bevelCol != 0 ? bevelCol : shadeColor(fillCol, 0.28);
		sh.graphics.beginFill(bCol & 0xFFFFFF, 1.0);
		tracePoly(sh.graphics, [interpX(lxT, lxB, t2), y2, interpX(rxT, rxB, t2), y2, rxB, yB, lxB, yB]);
		sh.graphics.endFill();

		if (strokeW > 0)
		{
			sh.graphics.lineStyle(strokeW, 0x07080F, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
			tracePoly(sh.graphics, [lxT, yT, rxT, yT, rxB, yB, lxB, yB]);
		}

		bmp.draw(sh, null, null, null, null, true);
		return storeGraphic(key, bmp);
	}

	public static function makeSlantedGamePanel(
		x:Float,
		y:Float,
		w:Int,
		h:Int,
		fillCol:Int,
		skewPx:Float = 12,
		strokeW:Float = 4.2,
		shadowDy:Int = 7,
		bevelCol:Int = 0,
		?cam:FlxCamera
	):FlxSprite
	{
		var s = safeLoadGraphic(new FlxSprite(x, y), getSlantedPanelGraphic(w, h, fillCol, skewPx, strokeW, shadowDy, bevelCol), w, h, fillCol);
		s.antialiasing = true;
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	public static function makeGamePanel(
		x:Float,
		y:Float,
		w:Int,
		h:Int,
		fillCol:Int,
		radius:Float = 18,
		strokeW:Float = 3.5,
		shadowDy:Int = 5,
		topSheen:Bool = true,
		bevelCol:Int = 0,
		?cam:FlxCamera,
		headerBandH:Int = 0,
		headerBandCol:Int = 0
	):FlxSprite
	{
		var s = safeLoadGraphic(new FlxSprite(x, y), getGamePanelGraphic(w, h, fillCol, radius, strokeW, shadowDy, topSheen, bevelCol, headerBandH, headerBandCol), w, h, fillCol);
		s.antialiasing = true;
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	public static function makeCartoonTextSprite(
		x:Float,
		y:Float,
		w:Int,
		text:String,
		size:Int,
		color:Int = 0xFFFFFFFF,
		align:FlxTextAlign = LEFT,
		strokePx:Float = 2.6,
		shadowDy:Float = 2.0,
		useVcr:Bool = false,
		?cam:FlxCamera
	):FlxSprite
	{
		var tfAlign = switch (align)
		{
			case CENTER: openfl.text.TextFormatAlign.CENTER;
			case RIGHT: openfl.text.TextFormatAlign.RIGHT;
			default: openfl.text.TextFormatAlign.LEFT;
		};
		var g = MiuixUI.getCartoonTextGraphic(text, size, color, w, tfAlign, strokePx, shadowDy, useVcr);
		var s = new FlxSprite(x, y);
		applyCartoonTextSpriteGraphic(s, g, x, y, w, align);
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	static function applyCartoonTextSpriteGraphic(s:FlxSprite, g:FlxGraphic, x:Float, y:Float, w:Int, align:FlxTextAlign)
	{
		if (s == null || !backend.Paths.isGraphicValid(g)) return;
		s.loadGraphic(g);
		s.antialiasing = true;
		s.origin.set(0, 0);
		var natW = s.frameWidth * 0.5;
		var fitSc:Float = (w > 8 && natW > w) ? (0.5 * w / natW) : 0.5;
		s.scale.set(fitSc, fitSc);
		var visW:Float = s.frameWidth * fitSc;
		var visH:Float = s.frameHeight * fitSc;
		s.width = visW;
		s.height = visH;
		s.offset.set(0, 0);
		if (align == CENTER && w > 0)
			s.x = x + (w - visW) * 0.5;
		else if (align == RIGHT && w > 0)
			s.x = x + (w - visW);
		else
			s.x = x;
		s.y = y;
	}

	public static function setCartoonText(
		s:FlxSprite,
		x:Float,
		y:Float,
		w:Int,
		text:String,
		size:Int,
		color:Int = 0xFFFFFFFF,
		align:FlxTextAlign = LEFT,
		strokePx:Float = 2.6,
		shadowDy:Float = 2.0,
		useVcr:Bool = false
	)
	{
		if (s == null) return;
		var tfAlign = switch (align)
		{
			case CENTER: openfl.text.TextFormatAlign.CENTER;
			case RIGHT: openfl.text.TextFormatAlign.RIGHT;
			default: openfl.text.TextFormatAlign.LEFT;
		};
		var g = MiuixUI.getCartoonTextGraphic(text, size, color, w, tfAlign, strokePx, shadowDy, useVcr);
		applyCartoonTextSpriteGraphic(s, g, x, y, w, align);
	}

	public static function makeCartoonIconSprite(kind:String, cx:Float, cy:Float, size:Int, ?cam:FlxCamera):FlxSprite
	{
		var darkTag:Int = isDarkMode ? 1 : 0;
		var key = 'ouik_ico4x_${kind}_${size}_${darkTag}';
		var g = fetchCached(key);
		if (g == null)
		{
			var hi:Int = size * 2;
			var bmp = new BitmapData(hi, hi, true, 0x00000000);
			var sh = new Shape();
			var c = size * 0.5;
			if (kind == 'play')
			{
				// chunky glossy 3D blue rounded play triangle matching reference art
				var xL = size * 0.16;
				var xR = size * 0.87;
				var yT = size * 0.13;
				var yB = size * 0.87;
				var yM = size * 0.50;
				var r = size * 0.12;

				inline function drawPlayPoly(oy:Float, col:Int, outline:Float)
				{
					if (outline > 0)
						sh.graphics.lineStyle(outline, 0x07080F, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
					else
						sh.graphics.lineStyle(0, 0, 0);
					sh.graphics.beginFill(col, 1.0);
					sh.graphics.moveTo(xL + r * 0.85, yT + r * 0.22 + oy);
					sh.graphics.lineTo(xR - r * 0.90, yM - r * 0.42 + oy);
					sh.graphics.cubicCurveTo(xR, yM - r * 0.12 + oy, xR, yM + r * 0.12 + oy, xR - r * 0.90, yM + r * 0.42 + oy);
					sh.graphics.lineTo(xL + r * 0.85, yB - r * 0.22 + oy);
					sh.graphics.cubicCurveTo(xL + r * 0.15, yB + r * 0.08 + oy, xL, yB - r * 0.40 + oy, xL, yB - r * 0.95 + oy);
					sh.graphics.lineTo(xL, yT + r * 0.95 + oy);
					sh.graphics.cubicCurveTo(xL, yT + r * 0.40 + oy, xL + r * 0.15, yT - r * 0.08 + oy, xL + r * 0.85, yT + r * 0.22 + oy);
					sh.graphics.endFill();
				}

				// 3D dark blue bottom shell + outline
				drawPlayPoly(size * 0.035, 0x0060D4, 5.2);
				// upper bright blue face + outline
				drawPlayPoly(-size * 0.015, 0x169EFF, 4.4);

				// upper cel-highlight band
				sh.graphics.lineStyle(0, 0, 0);
				sh.graphics.beginFill(0x6CE2FF, 0.78);
				sh.graphics.moveTo(xL + size * 0.05, yT + size * 0.07);
				sh.graphics.lineTo(xR - size * 0.14, yM - size * 0.04);
				sh.graphics.lineTo(xL + size * 0.05, yM - size * 0.03);
				sh.graphics.lineTo(xL + size * 0.05, yT + size * 0.07);
				sh.graphics.endFill();

				// white specular sheen along top-left edge
				sh.graphics.lineStyle(Math.max(3.0, size * 0.042), 0xFFFFFF, 0.90, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
				sh.graphics.moveTo(xL + size * 0.075, yT + size * 0.19);
				sh.graphics.lineTo(xL + size * 0.075, yT + size * 0.36);
			}
			else if (kind == 'door')
			{
				// chunky cartoon green doorway matching reference art with contrast & shadow
				var dX = size * 0.22;
				var dY = size * 0.10;
				var dW = size * 0.56;
				var dH = size * 0.78;
				var fW = size * 0.09;
				var fH = size * 0.09;

				inline function drawDoorFrame(ox:Float, oy:Float, fill:Int, stroke:Float)
				{
					if (stroke > 0)
						sh.graphics.lineStyle(stroke, 0x07080F, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
					else
						sh.graphics.lineStyle(0, 0, 0);
					sh.graphics.beginFill(fill, 1.0);
					sh.graphics.moveTo(dX + ox, dY + 3 + oy);
					sh.graphics.lineTo(dX + dW + ox, dY + oy);
					sh.graphics.lineTo(dX + dW + ox, dY + dH - fH + oy);
					sh.graphics.lineTo(dX + dW + fW + ox, dY + dH - fH + oy);
					sh.graphics.lineTo(dX + dW + fW + ox, dY + dH + oy);
					sh.graphics.lineTo(dX - fW + ox, dY + dH + oy);
					sh.graphics.lineTo(dX - fW + ox, dY + dH - fH + oy);
					sh.graphics.lineTo(dX + ox, dY + dH - fH + oy);
					sh.graphics.lineTo(dX + ox, dY + 3 + oy);
					sh.graphics.endFill();
				}

				drawDoorFrame(size * 0.03, size * 0.04, 0x07080F, 0);
				// bright mint-emerald frame
				drawDoorFrame(0, 0, 0x62F5A2, 4.8);

				// deep contrasting inner door panel
				var inX = dX + size * 0.09;
				var inY = dY + size * 0.095;
				var inW = dW - size * 0.18;
				var inH = dH - size * 0.155;
				sh.graphics.lineStyle(3.4, 0x07080F, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
				sh.graphics.beginFill(0x118C48, 1.0);
				sh.graphics.drawRect(inX, inY, inW, inH);
				sh.graphics.endFill();

				// upper cel highlight band inside door
				sh.graphics.lineStyle(0, 0, 0);
				sh.graphics.beginFill(0x1CB862, 0.90);
				sh.graphics.drawRect(inX + 2, inY + 2, inW - 4, inH * 0.34);
				sh.graphics.endFill();

				// chunky circular golden-mint doorknob
				sh.graphics.lineStyle(3.0, 0x07080F, 1.0);
				sh.graphics.beginFill(0x88FFB8, 1.0);
				sh.graphics.drawCircle(inX + inW * 0.74, inY + inH * 0.56, size * 0.064);
				sh.graphics.endFill();
			}
			else if (kind == 'plus')
			{
				// single unbroken 12-corner rounded cross polygon (no seam overlaps)
				var arm = size * 0.36;
				var th = size * 0.125;
				var pts = [
					c - th, c - arm,
					c + th, c - arm,
					c + th, c - th,
					c + arm, c - th,
					c + arm, c + th,
					c + th, c + th,
					c + th, c + arm,
					c - th, c + arm,
					c - th, c + th,
					c - arm, c + th,
					c - arm, c - th,
					c - th, c - th
				];
				sh.graphics.lineStyle(5.2, 0x07080F, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
				sh.graphics.beginFill(0xFFFFFF, 1.0);
				tracePoly(sh.graphics, pts);
				sh.graphics.endFill();
			}
			else if (kind == 'lan')
			{
				var baseY = size * 0.74;
				for (radMult in [0.42, 0.28, 0.15])
				{
					sh.graphics.lineStyle(7.6, 0x07080F, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
					drawArcPath(sh.graphics, c, baseY, size * radMult, -Math.PI * 0.77, -Math.PI * 0.23);
				}
				for (radMult in [0.42, 0.28, 0.15])
				{
					sh.graphics.lineStyle(4.2, 0xFFFFFF, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
					drawArcPath(sh.graphics, c, baseY, size * radMult, -Math.PI * 0.77, -Math.PI * 0.23);
				}
				sh.graphics.lineStyle(2.8, 0x07080F, 1.0);
				sh.graphics.beginFill(0xFFE048, 1.0);
				sh.graphics.drawCircle(c, baseY + 3, size * 0.068);
				sh.graphics.endFill();
			}
			else if (kind == 'sliders')
			{
				var ys = [size * 0.27, size * 0.50, size * 0.73];
				var kx = [size * 0.34, size * 0.67, size * 0.42];
				var x0 = size * 0.15;
				var bw = size * 0.70;
				for (i in 0...3)
				{
					sh.graphics.lineStyle(2.8, 0x07080F, 1.0);
					sh.graphics.beginFill(0xFFFFFF, 1.0);
					sh.graphics.drawRoundRect(x0, ys[i] - 3.2, bw, 6.4, 6.4, 6.4);
					sh.graphics.endFill();
					sh.graphics.lineStyle(2.8, 0x07080F, 1.0);
					sh.graphics.beginFill(0xFFE048, 1.0);
					sh.graphics.drawCircle(kx[i], ys[i], size * 0.095);
					sh.graphics.endFill();
				}
			}
			else if (kind == 'eye' || kind == 'eye_off')
			{
				var xL = size * 0.12;
				var xR = size * 0.88;
				var arch = size * 0.36;
				sh.graphics.lineStyle(3.2, 0x07080F, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND, openfl.display.JointStyle.ROUND);
				sh.graphics.beginFill(0xFFFFFF, 1.0);
				sh.graphics.moveTo(xL, c);
				sh.graphics.curveTo(c, c - arch, xR, c);
				sh.graphics.curveTo(c, c + arch, xL, c);
				sh.graphics.endFill();

				// iris + pupil
				sh.graphics.lineStyle(2.0, 0x07080F, 1.0);
				sh.graphics.beginFill(0x38D2FF, 1.0);
				sh.graphics.drawCircle(c, c, size * 0.145);
				sh.graphics.endFill();
				sh.graphics.lineStyle();
				sh.graphics.beginFill(0x07080F, 1.0);
				sh.graphics.drawCircle(c, c, size * 0.068);
				sh.graphics.endFill();

				if (kind == 'eye_off')
				{
					// bold diagonal slash with dark halo so it reads clearly at small button sizes
					sh.graphics.lineStyle(6.4, 0x07080F, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
					sh.graphics.moveTo(size * 0.18, size * 0.82);
					sh.graphics.lineTo(size * 0.82, size * 0.18);
					sh.graphics.lineStyle(3.2, 0xFF5A64, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
					sh.graphics.moveTo(size * 0.18, size * 0.82);
					sh.graphics.lineTo(size * 0.82, size * 0.18);
				}
			}
			else if (kind == 'gear')
			{
				var cogCol:Int = TXT_PRIMARY & 0xFFFFFF;
				var coreCol:Int = BG_CARD & 0xFFFFFF;
				var rOuter = size * 0.34;
				var rInner = size * 0.25;
				sh.graphics.lineStyle(Math.max(2.2, size * 0.12), cogCol, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
				for (i in 0...8)
				{
					var ang = i * Math.PI * 0.25;
					sh.graphics.moveTo(c + Math.cos(ang) * (rInner - 1.5), c + Math.sin(ang) * (rInner - 1.5));
					sh.graphics.lineTo(c + Math.cos(ang) * (rOuter + 1.5), c + Math.sin(ang) * (rOuter + 1.5));
				}
				sh.graphics.lineStyle(Math.max(2.0, size * 0.105), cogCol, 1.0);
				sh.graphics.beginFill(coreCol, 1.0);
				sh.graphics.drawCircle(c, c, rInner);
				sh.graphics.endFill();
				sh.graphics.lineStyle();
				sh.graphics.beginFill(cogCol, 1.0);
				sh.graphics.drawCircle(c, c, size * 0.10);
				sh.graphics.endFill();
			}
			else if (kind == 'refresh')
			{
				var refCol:Int = TXT_PRIMARY & 0xFFFFFF;
				var rad = size * 0.32;
				var segs = 20;
				var aStart = 0.55;
				var aEnd = 5.45;
				sh.graphics.lineStyle(Math.max(2.0, size * 0.115), refCol, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
				for (i in 0...(segs + 1))
				{
					var t = i / segs;
					var ang:Float = aStart + (aEnd - aStart) * t;
					var px:Float = c + Math.cos(ang) * rad;
					var py:Float = c + Math.sin(ang) * rad;
					if (i == 0) sh.graphics.moveTo(px, py) else sh.graphics.lineTo(px, py);
				}
				// arrowhead at end of arc
				var ex:Float = c + Math.cos(aEnd) * rad;
				var ey:Float = c + Math.sin(aEnd) * rad;
				sh.graphics.lineStyle();
				sh.graphics.beginFill(refCol, 1.0);
				sh.graphics.moveTo(ex + size * 0.10, ey - size * 0.14);
				sh.graphics.lineTo(ex + size * 0.14, ey + size * 0.14);
				sh.graphics.lineTo(ex - size * 0.15, ey + size * 0.06);
				sh.graphics.lineTo(ex + size * 0.10, ey - size * 0.14);
				sh.graphics.endFill();
			}
			else if (kind == 'lock')
			{
				var lockCol:Int = ACCENT_AMBER_TXT & 0xFFFFFF;
				var bx = size * 0.22;
				var bw = size * 0.56;
				var by = size * 0.44;
				var bh = size * 0.44;
				sh.graphics.lineStyle(Math.max(1.8, size * 0.11), lockCol, 1.0, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
				var sx0 = c - bw * 0.28;
				var sx1 = c + bw * 0.28;
				sh.graphics.moveTo(sx0, by + 1);
				sh.graphics.lineTo(sx0, size * 0.30);
				sh.graphics.curveTo(c, size * 0.06, sx1, size * 0.30);
				sh.graphics.lineTo(sx1, by + 1);
				sh.graphics.lineStyle();
				sh.graphics.beginFill(lockCol, 1.0);
				sh.graphics.drawRoundRect(bx, by, bw, bh, size * 0.14, size * 0.14);
				sh.graphics.endFill();
			}
			var mat = new openfl.geom.Matrix();
			mat.scale(2.0, 2.0);
			bmp.draw(sh, mat, null, null, null, true);
			g = storeGraphic(key, bmp);
		}
		var s = safeLoadGraphic(new FlxSprite(cx - size * 0.5, cy - size * 0.5), g, size * 2, size * 2);
		s.antialiasing = true;
		s.origin.set(0, 0);
		s.scale.set(0.5, 0.5);
		s.width = size;
		s.height = size;
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	public static function makeAvatarRing(cx:Float, cy:Float, diameter:Int, ringCol:Int, fillCol:Int = 0xFF0E1220, ?cam:FlxCamera):FlxSprite
	{
		var key = 'ouik_ring3x_${diameter}_${ringCol}_$fillCol';
		var g = fetchCached(key);
		if (g == null)
		{
			var hi:Int = diameter * 2;
			var bmp = new BitmapData(hi, hi, true, 0x00000000);
			var sh = new Shape();
			var c = diameter * 0.5;
			var rOut = c - 2.0;
			sh.graphics.lineStyle(2.6, 0x07080F, 1.0);
			sh.graphics.beginFill(ringCol & 0xFFFFFF, 1.0);
			sh.graphics.drawCircle(c, c, rOut);
			sh.graphics.endFill();

			sh.graphics.lineStyle(1.8, 0x07080F, 1.0);
			sh.graphics.beginFill(fillCol & 0xFFFFFF, 1.0);
			sh.graphics.drawCircle(c, c, rOut - 3.6);
			sh.graphics.endFill();

			var mat = new openfl.geom.Matrix();
			mat.scale(2.0, 2.0);
			bmp.draw(sh, mat, null, null, null, true);
			g = storeGraphic(key, bmp);
		}
		var s = safeLoadGraphic(new FlxSprite(cx - diameter * 0.5, cy - diameter * 0.5), g, diameter * 2, diameter * 2);
		s.antialiasing = true;
		s.origin.set(0, 0);
		s.scale.set(0.5, 0.5);
		s.width = diameter;
		s.height = diameter;
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	static function drawArcPath(g:openfl.display.Graphics, cx:Float, cy:Float, r:Float, startAng:Float, endAng:Float)
	{
		var steps = 18;
		for (i in 0...steps + 1)
		{
			var a:Float = startAng + (endAng - startAng) * (i / steps);
			var px:Float = cx + Math.cos(a) * r;
			var py:Float = cy + Math.sin(a) * r;
			if (i == 0) g.moveTo(px, py) else g.lineTo(px, py);
		}
	}

	public static function makeAccentCard(
		x:Float,
		y:Float,
		w:Int,
		h:Int,
		accentCol:Int,
		fillCol:Int = -1,
		borderCol:Int = -1,
		radius:Float = 16,
		accentW:Int = 4,
		?cam:FlxCamera
	):FlxSprite
	{
		if (fillCol == -1) fillCol = BG_CARD;
		if (borderCol == -1) borderCol = isDarkMode ? 0 : BORDER_SUBTLE;
		var bw:Float = borderCol != 0 ? 1.0 : 0.0;
		var s = safeLoadGraphic(new FlxSprite(x, y), getPanelGraphic(w, h, fillCol, radius, borderCol, bw, false, accentCol, accentW), w, h, fillCol);
		s.antialiasing = true;
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	public static function makeVGradient(
		x:Float,
		y:Float,
		w:Int,
		h:Int,
		topCol:Int,
		botCol:Int,
		?cam:FlxCamera
	):FlxSprite
	{
		if (w < 1) w = 1;
		if (h < 2) h = 2;
		var key = 'ouik_vg_${h}_${topCol}_${botCol}';
		var g = fetchCached(key);
		if (g == null)
		{
			var bmp = new BitmapData(1, h, true, 0x00000000);
			var sh = new Shape();
			var mat = new Matrix();
			mat.createGradientBox(1, h, Math.PI * 0.5, 0, 0);
			var a1 = ((topCol >>> 24) & 0xFF) / 255.0;
			var a2 = ((botCol >>> 24) & 0xFF) / 255.0;
			sh.graphics.beginGradientFill(GradientType.LINEAR, [topCol & 0xFFFFFF, botCol & 0xFFFFFF], [a1, a2], [0, 255], mat);
			sh.graphics.drawRect(0, 0, 1, h);
			sh.graphics.endFill();
			bmp.draw(sh);
			g = storeGraphic(key, bmp);
		}
		var s = safeLoadGraphic(new FlxSprite(x, y), g, 1, h, topCol);
		s.antialiasing = true;
		s.origin.set(0, 0);
		s.scale.set(w, 1);
		s.updateHitbox();
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	public static function makeGlowOrb(x:Float, y:Float, size:Int, color:Int, alphaVal:Float = 0.24, ?cam:FlxCamera):FlxSprite
	{
		var rgb:Int = color & 0xFFFFFF;
		var key = 'ouik_orb_$rgb';
		var g = fetchCached(key);
		if (g == null)
		{
			var d = 64;
			var bmp = new BitmapData(d, d, true, 0x00000000);
			var sh = new Shape();
			var mat = new Matrix();
			mat.createGradientBox(d, d, 0, 0, 0);
			sh.graphics.beginGradientFill(GradientType.RADIAL, [rgb, rgb, rgb], [1.0, 0.35, 0.0], [0, 128, 255], mat);
			sh.graphics.drawCircle(d * 0.5, d * 0.5, d * 0.5);
			sh.graphics.endFill();
			bmp.draw(sh, null, null, null, null, true);
			g = storeGraphic(key, bmp);
		}
		var s = safeLoadGraphic(new FlxSprite(x, y), g, 64, 64);
		s.antialiasing = true;
		s.origin.set(0, 0);
		s.scale.set(size / 64.0, size / 64.0);
		s.updateHitbox();
		s.alpha = alphaVal;
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	public static function makeDot(x:Float, y:Float, diameter:Int, color:Int, ?cam:FlxCamera):FlxSprite
	{
		var hiD = Std.int(Math.max(4, diameter * 2));
		var key = 'ouik_dot2x_${hiD}_$color';
		var g = fetchCached(key);
		if (g == null)
		{
			g = storeGraphic(key, MiuixUI.makeCircleBitmap(hiD, color));
		}
		var s = safeLoadGraphic(new FlxSprite(x, y), g, hiD, hiD, color);
		s.antialiasing = true;
		s.origin.set(0, 0);
		s.scale.set(0.5, 0.5);
		s.width = diameter;
		s.height = diameter;
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	public static function makePill(
		x:Float,
		y:Float,
		w:Int,
		h:Int,
		label:String,
		bgCol:Int,
		borderCol:Int,
		textCol:Int,
		fontSize:Int = 10,
		?cam:FlxCamera
	):{bg:FlxSprite, txt:FlxText}
	{
		var bg = makeGlassPanel(x, y, w, h, bgCol, h * 0.5, borderCol, borderCol != 0 ? 1.0 : 0, false, cam);
		var ty:Float = y + Math.floor((h - fontSize - 4) * 0.5);
		var txt = MiuixUI.makeText(x + 4, ty, w - 8, label, fontSize, textCol, true, CENTER, cam);
		return {bg: bg, txt: txt};
	}

	public static function makeDivider(x:Float, y:Float, w:Int, col:Int = -1, ?cam:FlxCamera):FlxSprite
	{
		if (col == -1) col = BORDER_SUBTLE;
		var s = new FlxSprite(x, y).makeGraphic(1, 1, col);
		s.origin.set(0, 0);
		s.scale.set(w, 1);
		s.updateHitbox();
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	public static function styleGameButton(
		btn:backend.ui.MiuixUI.MiuixButton,
		fillCol:Int,
		hoverCol:Int,
		bevelCol:Int = 0,
		txtCol:Int = 0xFFFFFFFF,
		radius:Float = 13,
		strokeW:Float = 3.2,
		shadowDy:Int = 4
	):backend.ui.MiuixUI.MiuixButton
	{
		if (btn == null) return null;
		var nGfx = getGamePanelGraphic(btn.btnW, btn.btnH, fillCol, radius, strokeW, shadowDy, true, bevelCol);
		var hGfx = getGamePanelGraphic(btn.btnW, btn.btnH, hoverCol, radius, strokeW, shadowDy, true, bevelCol);
		btn.setGameGraphics(nGfx, hGfx, txtCol, true);
		return btn;
	}

	public static function styleModernButton(
		btn:backend.ui.MiuixUI.MiuixButton,
		fillCol:Int,
		hoverCol:Int,
		borderCol:Int = 0,
		txtCol:Int = -1,
		radius:Float = 14
	):backend.ui.MiuixUI.MiuixButton
	{
		if (btn == null) return null;
		if (txtCol == -1) txtCol = TXT_PRIMARY;
		btn.radius = radius;
		if (borderCol == 0)
		{
			btn.setColors(fillCol, hoverCol, txtCol);
			return btn;
		}
		var nGfx = getPanelGraphic(btn.btnW, btn.btnH, fillCol, radius, borderCol, 1.0, false);
		var hGfx = getPanelGraphic(btn.btnW, btn.btnH, hoverCol, radius, borderCol, 1.0, false);
		btn.setGameGraphics(nGfx, hGfx, txtCol, false);
		return btn;
	}

	public static inline function styleMiuixPrimary(btn:backend.ui.MiuixUI.MiuixButton, radius:Float = 14):backend.ui.MiuixUI.MiuixButton
		return styleModernButton(btn, ACCENT_BLUE, ACCENT_BLUE_HOVER, 0, 0xFFFFFFFF, radius);

	public static inline function styleMiuixSecondary(btn:backend.ui.MiuixUI.MiuixButton, radius:Float = 14):backend.ui.MiuixUI.MiuixButton
		return styleModernButton(btn, BTN_SECONDARY, BTN_SECONDARY_HOVER, isDarkMode ? 0x38FFFFFF : BORDER_SUBTLE, BTN_SECONDARY_TXT, radius);

	public static inline function styleMiuixTertiary(btn:backend.ui.MiuixUI.MiuixButton, radius:Float = 14):backend.ui.MiuixUI.MiuixButton
		return styleModernButton(btn, ACCENT_BLUE_BG, isDarkMode ? 0x4C3B82F6 : 0xFFD9E8FF, isDarkMode ? 0x6060A5FA : 0, ACCENT_BLUE_TXT, radius);

	public static inline function styleMiuixDanger(btn:backend.ui.MiuixUI.MiuixButton, radius:Float = 14):backend.ui.MiuixUI.MiuixButton
		return styleModernButton(btn, ACCENT_RED, isDarkMode ? 0xFFFF3B30 : 0xFFDC2626, 0, 0xFFFFFFFF, radius);

	public static inline function styleMiuixDangerSoft(btn:backend.ui.MiuixUI.MiuixButton, radius:Float = 14):backend.ui.MiuixUI.MiuixButton
		return styleModernButton(btn, ACCENT_RED_BG, isDarkMode ? 0x52DC2626 : 0xFFF8D7D2, isDarkMode ? 0x6CF87171 : 0, ACCENT_RED_TXT, radius);

	public static inline function styleMiuixSuccess(btn:backend.ui.MiuixUI.MiuixButton, radius:Float = 14):backend.ui.MiuixUI.MiuixButton
		return styleModernButton(btn, ACCENT_GREEN, ACCENT_GREEN_HOVER, 0, 0xFFFFFFFF, radius);

	public static inline function styleMiuixSurface(btn:backend.ui.MiuixUI.MiuixButton, radius:Float = 14):backend.ui.MiuixUI.MiuixButton
		return styleModernButton(btn, BG_CARD, BG_CARD_HOVER, BORDER_SUBTLE, TXT_PRIMARY, radius);

	public static function makeCenteredCharIcon(charKey:String, targetSize:Int, ?cam:FlxCamera, flipX:Bool = false):FlxSprite
	{
		var key = 'ouik_chicon_${charKey}_${targetSize}_${flipX ? 1 : 0}';
		var g = fetchCached(key);
		if (g == null)
		{
			var ic = new objects.HealthIcon(charKey, false);
			var bmp = new BitmapData(targetSize, targetSize, true, 0x00000000);
			if (ic.graphic != null && ic.graphic.bitmap != null && ic.frame != null && ic.frame.frame != null)
			{
				var srcBmp:BitmapData = ic.graphic.bitmap;
				var fr = ic.frame.frame;
				var fw = Std.int(Math.max(1, fr.width));
				var fh = Std.int(Math.max(1, fr.height));
				var tmp = new BitmapData(fw, fh, true, 0x00000000);
				tmp.copyPixels(srcBmp, new openfl.geom.Rectangle(fr.x, fr.y, fw, fh), new openfl.geom.Point(0, 0));
				var bounds = tmp.getColorBoundsRect(0xFF000000, 0x00000000, false);
				if (bounds.width < 2 || bounds.height < 2)
					bounds = new openfl.geom.Rectangle(0, 0, fw, fh);

				var pad = targetSize * 0.06;
				var avail:Float = targetSize - pad * 2;
				var sc = Math.min(avail / bounds.width, avail / bounds.height);
				var mat = new Matrix();
				mat.translate(-bounds.x - bounds.width * 0.5, -bounds.y - bounds.height * 0.5);
				mat.scale(flipX ? -sc : sc, sc);
				mat.translate(targetSize * 0.5, targetSize * 0.5);
				bmp.draw(tmp, mat, null, null, null, true);
				tmp.dispose();
			}
			ic.destroy();
			g = storeGraphic(key, bmp);
		}
		var s = safeLoadGraphic(new FlxSprite(), g, 24, 24);
		s.antialiasing = true;
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	public static function makeColorSwatchStrip(x:Float, y:Float, ?cam:FlxCamera):FlxSprite
	{
		var key = 'ouik_swatches3_v1';
		var g = fetchCached(key);
		if (g == null)
		{
			var w = 44;
			var h = 14;
			var bmp = new BitmapData(w * 2, h * 2, true, 0x00000000);
			var sh = new Shape();
			var cols = [0xFF38D2FF, 0xFFEE424A, 0xFFFFE048];
			for (i in 0...cols.length)
			{
				sh.graphics.lineStyle(1.8, 0x07080F, 1.0);
				sh.graphics.beginFill(cols[i] & 0xFFFFFF, 1.0);
				sh.graphics.drawRoundRect(1 + i * 14, 1, 11, 11, 3, 3);
				sh.graphics.endFill();
			}
			var m = new Matrix();
			m.scale(2.0, 2.0);
			bmp.draw(sh, m, null, null, null, true);
			g = storeGraphic(key, bmp);
		}
		var s = safeLoadGraphic(new FlxSprite(x, y), g, 88, 28);
		s.antialiasing = true;
		s.origin.set(0, 0);
		s.scale.set(0.5, 0.5);
		s.width = 44;
		s.height = 14;
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	public static function styleGameInput(field:MiuixInputField):MiuixInputField
	{
		return themeInput(field);
	}

	public static function themeInput(field:MiuixInputField):MiuixInputField
	{
		if (field != null)
			field.setTheme(BG_INSET, isDarkMode ? 0 : BORDER_STRONG, ACCENT_BLUE, TXT_MUTED, TXT_PRIMARY);
		return field;
	}

	public static function themeSegmented(seg:MiuixSegmented, activeColor:Int = -1):MiuixSegmented
	{
		if (activeColor == -1) activeColor = ACCENT_BLUE;
		if (seg != null)
			seg.setTheme(BG_INSET, activeColor, 0, 0xFFFFFFFF, TXT_SECONDARY);
		return seg;
	}

	public static function themeStepper(step:MiuixStepper):MiuixStepper
	{
		if (step != null)
			step.setTheme(BG_CARD, BORDER_SUBTLE, BG_CARD_HOVER, ACCENT_BLUE, TXT_PRIMARY);
		return step;
	}

	public static function themeSwitch(sw:MiuixSwitch, onColor:Int = -1):MiuixSwitch
	{
		if (onColor == -1) onColor = ACCENT_BLUE;
		if (sw != null)
			sw.setTheme(onColor, MiuixUI.COL_SWITCH_OFF, TXT_PRIMARY);
		return sw;
	}

	public static function getSheenGraphic(w:Int, h:Int):FlxGraphic
	{
		var sw = Std.int(Math.max(8, w));
		var sh = Std.int(Math.max(4, h));
		var key = 'ouik_sheen_${sw}x${sh}';
		var cached = fetchCached(key);
		if (cached != null) return cached;

		var bmp = new BitmapData(sw, sh, true, 0x00000000);
		var shape = new Shape();
		var mat = new Matrix();
		mat.createGradientBox(sw, sh, 0, 0, 0);
		shape.graphics.beginGradientFill(GradientType.LINEAR, [0xFFFFFF, 0xFFFFFF, 0xFFFFFF], [0.0, 0.36, 0.0], [0, 128, 255], mat);
		shape.graphics.drawRoundRect(0, 0, sw, sh, sh, sh);
		shape.graphics.endFill();
		bmp.draw(shape);
		return storeGraphic(key, bmp);
	}

	public static function shortenMiddle(raw:String, maxChars:Int = 44):String
	{
		if (raw == null) return '';
		var s = raw.trim();
		if (s.length <= maxChars) return s;
		var keepTail = Std.int(Math.min(24, Math.floor(maxChars * 0.55)));
		var keepHead = Std.int(Math.max(6, maxChars - keepTail - 3));
		return s.substr(0, keepHead) + '...' + s.substr(s.length - keepTail);
	}

	public static function animateGroupEnter(group:flixel.group.FlxGroup, ?cam:FlxCamera, dy:Float = 8.0, dur:Float = 0.20)
	{
		if (group == null || backend.ClientPrefs.data.reduceMotion) return;
		if (cam != null)
		{
			flixel.tweens.FlxTween.cancelTweensOf(cam.scroll);
			cam.scroll.y = -dy;
			flixel.tweens.FlxTween.tween(cam.scroll, {y: 0}, dur, {ease: flixel.tweens.FlxEase.expoOut});
		}
		for (m in group.members)
		{
			if (m == null) continue;
			if (Std.isOfType(m, FlxSprite))
			{
				var sp:FlxSprite = cast m;
				if (!sp.visible) continue;
				if (Std.isOfType(sp, backend.ui.MiuixUI.MiuixButton) && !cast(sp, backend.ui.MiuixUI.MiuixButton).enabled)
					continue;
				flixel.tweens.FlxTween.cancelTweensOf(sp);
				sp.alpha = 0.0;
				flixel.tweens.FlxTween.tween(sp, {alpha: 1.0}, dur * 0.85, {ease: flixel.tweens.FlxEase.quadOut});
			}
		}
	}

	public static function formatEta(remainingBytes:Float, speedBps:Float):String
	{
		if (remainingBytes <= 0 || speedBps <= 1024) return '--';
		var sec = Std.int(Math.ceil(remainingBytes / speedBps));
		if (sec < 1) return '<1s';
		if (sec < 60) return '~${sec}s';
		var mins = Std.int(Math.floor(sec / 60));
		var rem:Int = sec % 60;
		return '~${mins}m ${rem < 10 ? "0" : ""}${rem}s';
	}

	public static function copyTextToClipboard(raw:String):Bool
	{
		var clean:String = (raw != null) ? raw.split(String.fromCharCode(0)).join('') : '';
		clean = clean.replace('\r\n', '\n').replace('\r', '\n');
		var copied = false;
		#if (cpp && windows)
		var winText = clean.replace('\n', '\r\n');
		if (backend.Native.setClipboardText(winText))
			copied = true;
		#end
		try
		{
			lime.system.Clipboard.text = clean;
			if (!copied) copied = true;
		}
		catch (_:Dynamic) {}
		#if (cpp && windows)
		if (copied)
			backend.Native.setClipboardText(clean.replace('\n', '\r\n'));
		#end
		return copied;
	}

	public static inline function getLogicalTextWidth(t:FlxText):Float
	{
		if (t == null || t.textField == null) return 0;
		var dpi:Float = Std.isOfType(t, HiDpiFlxText) ? cast(t, HiDpiFlxText).hiDpiFactor : 1.0;
		return t.textField.textWidth / Math.max(1.0, dpi);
	}

	public static inline function getLogicalTextHeight(t:FlxText):Float
	{
		if (t == null || t.textField == null) return 0;
		var dpi:Float = Std.isOfType(t, HiDpiFlxText) ? cast(t, HiDpiFlxText).hiDpiFactor : 1.0;
		return t.textField.textHeight / Math.max(1.0, dpi);
	}

	public static function makeModalBackdrop(color:Int = 0xC8000000, alpha:Float = 1.0, ?cam:FlxCamera):FlxSprite
	{
		var bg = new FlxSprite(-2500, -2500).makeGraphic(1, 1, color);
		bg.scale.set(8000, 8000);
		bg.updateHitbox();
		bg.alpha = alpha;
		bg.scrollFactor.set();
		bg.active = false;
		if (cam != null) bg.cameras = [cam];
		return bg;
	}

	public static function fitTextToBox(t:FlxText, maxW:Float, raw:String, singleLine:Bool = true, maxH:Float = 0):String
	{
		if (t == null) return raw != null ? raw : '';
		var clean:String = (raw != null) ? raw.replace('\r\n', '\n').replace('\r', '\n') : '';
		if (singleLine) clean = clean.replace('\n', ' ');
		t.wordWrap = !singleLine;
		t.autoSize = false;
		t.fieldWidth = Math.max(24, maxW);
		// sync underlying OpenFL TextField immediately so width/height measurements reflect wordWrap before regenGraphic
		if (t.textField != null)
		{
			t.textField.wordWrap = !singleLine;
			t.textField.multiline = !singleLine;
		}
		t.text = clean;

		var fits = function():Bool
		{
			if (singleLine) return getLogicalTextWidth(t) <= maxW - 4;
			return (maxH <= 0 || getLogicalTextHeight(t) <= maxH);
		};
		if (fits())
		{
			t.updateHitbox();
			return clean;
		}

		var lo = 0;
		var hi:Int = clean.length;
		var best = '...';
		while (lo <= hi)
		{
			var mid:Int = (lo + hi) >> 1;
			var cand = clean.substr(0, mid).rtrim() + '...';
			t.text = cand;
			if (fits())
			{
				best = cand;
				lo = mid + 1;
			}
			else
			{
				hi = mid - 1;
			}
		}
		t.text = best;
		t.updateHitbox();
		return best;
	}

	public static function wrapTextToLines(tMeasure:FlxText, maxW:Float, raw:String):Array<String>
	{
		var out:Array<String> = [];
		var clean:String = (raw != null) ? raw.replace('\r\n', '\n').replace('\r', '\n') : '';
		if (tMeasure == null) return clean.split('\n');
		var prevWrap = tMeasure.wordWrap;
		var prevAuto = tMeasure.autoSize;
		tMeasure.wordWrap = false;
		tMeasure.autoSize = false;
		var limitW = Math.max(40, maxW - 6);

		var fitsStr = function(s:String):Bool
		{
			tMeasure.text = s;
			return getLogicalTextWidth(tMeasure) <= limitW;
		};

		for (para in clean.split('\n'))
		{
			if (para.length == 0 || fitsStr(para))
			{
				out.push(para);
				continue;
			}
			var rest:String = para;
			while (rest.length > 0)
			{
				if (fitsStr(rest))
				{
					out.push(rest);
					break;
				}
				var lo = 1;
				var hi:Int = rest.length;
				var fitLen = 1;
				while (lo <= hi)
				{
					var mid:Int = (lo + hi) >> 1;
					if (fitsStr(rest.substr(0, mid)))
					{
						fitLen = mid;
						lo = mid + 1;
					}
					else
					{
						hi = mid - 1;
					}
				}
				var cut:Int = fitLen;
				if (cut < rest.length)
				{
					var sp:Int = rest.lastIndexOf(' ', cut);
					if (sp > Math.floor(cut * 0.45)) cut = sp;
				}
				if (cut <= 0) cut = 1;
				out.push(rest.substr(0, cut).rtrim());
				rest = rest.substr(cut).ltrim();
			}
		}
		tMeasure.wordWrap = prevWrap;
		tMeasure.autoSize = prevAuto;
		if (out.length == 0) out.push('');
		return out;
	}
}

class OnlineTransferBar extends FlxSpriteGroup
{
	public var barW:Int;
	public var barH:Int;
	public var targetProgress(default, set):Float = 0;

	var _displayProgress:Float = 0;
	var _track:FlxSprite;
	var _fill:FlxSprite;
	var _sheen:FlxSprite;
	var _sheenPhase:Float = 0;
	var _accentColor:Int;
	var _innerW:Int;
	var _innerH:Int;
	var _fillBmp:BitmapData;
	var _gradBmp:BitmapData;
	var _maskBmp:BitmapData;
	var _capMaskBmp:BitmapData;
	var _capShape:Shape;
	var _lastFilledPx:Int = -1;
	var _lastRenderedCol:Int = -1;
	var _zeroPt:openfl.geom.Point = new openfl.geom.Point(0, 0);
	var _clipRect:openfl.geom.Rectangle = new openfl.geom.Rectangle();

	public function new(x:Float, y:Float, w:Int, h:Int = 14, fillColor:Int = -1, ?cam:FlxCamera)
	{
		super(x, y);
		if (fillColor == -1) fillColor = OnlineUiKit.ACCENT_BLUE;
		this.barW = w;
		this.barH = h;
		this._innerW = Std.int(Math.max(4, w - 4));
		this._innerH = Std.int(Math.max(4, h - 4));
		this._accentColor = fillColor;
		var r = h * 0.5;

		_track = OnlineUiKit.makeGlassPanel(0, 0, w, h, OnlineUiKit.BG_INSET, r, OnlineUiKit.BORDER_SUBTLE, 1.0, false);
		add(_track);

		// Per-bar pixel-crisp rounded fill masked to exact inner pill shape (never squashes corner radius or overflows track)
		_maskBmp = new BitmapData(_innerW, _innerH, true, 0x00000000);
		var maskShape = new Shape();
		maskShape.graphics.beginFill(0xFFFFFF, 1.0);
		maskShape.graphics.drawRoundRect(0, 0, _innerW, _innerH, _innerH, _innerH);
		maskShape.graphics.endFill();
		_maskBmp.draw(maskShape);

		_gradBmp = new BitmapData(_innerW, _innerH, true, 0x00000000);
		_fillBmp = new BitmapData(_innerW, _innerH, true, 0x00000000);
		rebuildFillGradient(fillColor);

		_fill = new FlxSprite(2, 2);
		_fill.pixels = _fillBmp;
		_fill.antialiasing = true;
		_fill.scrollFactor.set();
		add(_fill);

		// sliding highlight sheen (cached horizontal soft white gradient)
		var sheenW = Std.int(Math.min(64, Math.max(24, w * 0.16)));
		var sheenH = _innerH;
		_sheen = OnlineUiKit.safeLoadGraphic(new FlxSprite(2, 2), OnlineUiKit.getSheenGraphic(sheenW, sheenH), sheenW, sheenH);
		_sheen.antialiasing = true;
		_sheen.scrollFactor.set();
		_sheen.visible = false;
		add(_sheen);

		scrollFactor.set();
		if (cam != null) cameras = [cam];
		setImmediate(0);
	}

	function scaleRgb(col:Int, f:Float):Int
	{
		var r = Std.int(Math.max(0, Math.min(255, Math.round(((col >> 16) & 0xFF) * f))));
		var g = Std.int(Math.max(0, Math.min(255, Math.round(((col >> 8) & 0xFF) * f))));
		var b = Std.int(Math.max(0, Math.min(255, Math.round((col & 0xFF) * f))));
		return (r << 16) | (g << 8) | b;
	}

	function mixRgb(colA:Int, colB:Int, t:Float):Int
	{
		var r = Std.int(Math.max(0, Math.min(255, Math.round(((colA >> 16) & 0xFF) * (1 - t) + ((colB >> 16) & 0xFF) * t))));
		var g = Std.int(Math.max(0, Math.min(255, Math.round(((colA >> 8) & 0xFF) * (1 - t) + ((colB >> 8) & 0xFF) * t))));
		var b = Std.int(Math.max(0, Math.min(255, Math.round((colA & 0xFF) * (1 - t) + (colB & 0xFF) * t))));
		return (r << 16) | (g << 8) | b;
	}

	function rebuildFillGradient(col:Int)
	{
		if (_gradBmp == null) return;
		_lastRenderedCol = col;
		_gradBmp.fillRect(_gradBmp.rect, 0x00000000);
		var baseRgb = col & 0xFFFFFF;
		var darkRgb = scaleRgb(baseRgb, 0.78);
		var brightRgb = mixRgb(baseRgb, 0xFFFFFF, 0.32);

		var sh = new Shape();
		var mat = new Matrix();
		mat.createGradientBox(_innerW, _innerH, 0, 0, 0);
		sh.graphics.beginGradientFill(GradientType.LINEAR, [darkRgb, baseRgb, brightRgb], [1.0, 1.0, 1.0], [0, 160, 255], mat);
		sh.graphics.drawRect(0, 0, _innerW, _innerH);
		sh.graphics.endFill();

		// soft Miuix liquid-glass top specular gloss
		var glossMat = new Matrix();
		var glossH = Math.max(2.0, _innerH * 0.48);
		glossMat.createGradientBox(_innerW, glossH, Math.PI * 0.5, 0, 0);
		sh.graphics.beginGradientFill(GradientType.LINEAR, [0xFFFFFF, 0xFFFFFF], [0.34, 0.0], [0, 255], glossMat);
		sh.graphics.drawRect(0, 0, _innerW, glossH);
		sh.graphics.endFill();

		_gradBmp.draw(sh);
		_lastFilledPx = -1;
	}

	public function setAccentColor(col:Int)
	{
		if (_accentColor == col) return;
		_accentColor = col;
		rebuildFillGradient(col);
		syncFillVisual();
	}

	public function setImmediate(v:Float)
	{
		targetProgress = FlxMath.bound(v, 0.0, 1.0);
		_displayProgress = targetProgress;
		syncFillVisual();
	}

	function set_targetProgress(v:Float):Float
	{
		var clamped = FlxMath.bound(v, 0.0, 1.0);
		if (clamped < _displayProgress - 0.15)
			_displayProgress = clamped;
		return targetProgress = clamped;
	}

	function syncFillVisual()
	{
		if (_fill == null || _fillBmp == null || _gradBmp == null || _maskBmp == null) return;
		var filledPx = (_displayProgress > 0.004) ? Std.int(Math.max(4, Math.min(_innerW, Math.round(_innerW * _displayProgress)))) : 0;
		if (filledPx == _lastFilledPx && _lastRenderedCol == _accentColor) return;
		_lastFilledPx = filledPx;

		if (filledPx <= 0)
		{
			_fill.visible = false;
			return;
		}
		_fill.visible = true;
		_fillBmp.fillRect(_fillBmp.rect, 0x00000000);
		_clipRect.setTo(0, 0, filledPx, _innerH);
		if (filledPx >= _innerH && filledPx < _innerW)
		{
			// Draw a crisp rounded right end-cap using a reusable mask bitmap (zero per-frame BitmapData churn)
			if (_capShape == null) _capShape = new Shape();
			if (_capMaskBmp == null) _capMaskBmp = new BitmapData(_innerW, _innerH, true, 0x00000000);
			_capMaskBmp.fillRect(_capMaskBmp.rect, 0x00000000);
			_capShape.graphics.clear();
			_capShape.graphics.beginFill(0xFFFFFF, 1.0);
			_capShape.graphics.drawRoundRect(0, 0, filledPx, _innerH, _innerH, _innerH);
			_capShape.graphics.endFill();
			_capMaskBmp.draw(_capShape);
			_fillBmp.copyPixels(_gradBmp, _clipRect, _zeroPt, _capMaskBmp, _zeroPt, false);
		}
		else
		{
			_fillBmp.copyPixels(_gradBmp, _clipRect, _zeroPt, _maskBmp, _zeroPt, false);
		}
		_fill.dirty = true;
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (!visible || !active) return;

		var lerpFactor = FlxMath.bound(elapsed * 10.0, 0.0, 1.0);
		_displayProgress = FlxMath.lerp(_displayProgress, targetProgress, lerpFactor);
		if (Math.abs(_displayProgress - targetProgress) < 0.001)
			_displayProgress = targetProgress;
		syncFillVisual();

		if (_sheen != null)
		{
			var filledPx:Float = _innerW * _displayProgress;
			if (filledPx > _sheen.width + 10 && _displayProgress < 0.995)
			{
				_sheen.visible = true;
				_sheenPhase = (_sheenPhase + elapsed * 0.85) % 1.0;
				var maxTravel:Float = filledPx - _sheen.width;
				_sheen.x = x + 2 + maxTravel * _sheenPhase;
				var edgeFade = Math.sin(_sheenPhase * Math.PI);
				_sheen.alpha = edgeFade * 0.85;
			}
			else
			{
				_sheen.visible = false;
			}
		}
	}

	override public function destroy()
	{
		if (_fillBmp != null) { try { _fillBmp.dispose(); } catch (_:Dynamic) {} _fillBmp = null; }
		if (_gradBmp != null) { try { _gradBmp.dispose(); } catch (_:Dynamic) {} _gradBmp = null; }
		if (_maskBmp != null) { try { _maskBmp.dispose(); } catch (_:Dynamic) {} _maskBmp = null; }
		if (_capMaskBmp != null) { try { _capMaskBmp.dispose(); } catch (_:Dynamic) {} _capMaskBmp = null; }
		_capShape = null;
		super.destroy();
	}
}

class OnlineCharPlaceholder extends FlxSpriteGroup
{
	var _sil:FlxSprite;
	var _spinner:FlxSprite;
	var _pulseT:Float = 0;

	public function new(centerX:Float, floorY:Float, targetH:Float = 320.0, accentColor:Int = -1, ?cam:FlxCamera, scrollF:Float = 0.0, faceRight:Bool = false)
	{
		super(0, 0);
		if (accentColor == -1) accentColor = OnlineUiKit.ACCENT_BLUE;
		var h = Std.int(Math.max(96, Math.min(460, Math.round(targetH))));
		var silGfx = getSilhouetteGraphic();
		_sil = new FlxSprite(0, 0);
		if (silGfx != null && backend.Paths.isGraphicValid(silGfx))
		{
			_sil.loadGraphic(silGfx);
			var sc = (h * 1.12) / Math.max(1.0, _sil.height);
			_sil.scale.set(sc, sc);
			_sil.updateHitbox();
		}
		else
		{
			_sil.makeGraphic(Std.int(Math.round(h * 0.85)), h, 0xCC070A13);
		}
		_sil.x = centerX - _sil.width * 0.5;
		_sil.y = floorY - _sil.height + _sil.height * 0.09;
		_sil.flipX = faceRight;
		_sil.antialiasing = true;
		_sil.scrollFactor.set(scrollF, scrollF);
		add(_sil);

		var spinSz = Std.int(Math.max(30, Math.min(58, Math.round(h * 0.16))));
		var spinGfx = getSpinnerGraphic(spinSz, accentColor);
		_spinner = OnlineUiKit.safeLoadGraphic(new FlxSprite(centerX - spinSz * 0.5, floorY - h * 0.44 - spinSz * 0.5), spinGfx, spinSz, spinSz);
		_spinner.antialiasing = true;
		_spinner.origin.set(spinSz * 0.5, spinSz * 0.5);
		_spinner.scrollFactor.set(scrollF, scrollF);
		add(_spinner);

		scrollFactor.set(scrollF, scrollF);
		if (cam != null) cameras = [cam];
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (!visible || !active) return;
		_pulseT += elapsed;
		if (_spinner != null)
			_spinner.angle = (_spinner.angle + elapsed * 330.0) % 360.0;
		if (_sil != null)
			_sil.alpha = 0.80 + 0.14 * Math.sin(_pulseT * 3.2);
	}

	static function getSilhouetteGraphic():FlxGraphic
	{
		var key = '__online_bf_silhouette_v1';
		var cached = @:privateAccess OnlineUiKit._gfxCache.get(key);
		if (cached != null && backend.Paths.isGraphicValid(cached))
			return cached;

		var bmp:BitmapData = null;
		#if sys
		for (cand in [
			'assets/shared/images/online/bf_silhouette.png',
			backend.Paths.getSharedPath('images/online/bf_silhouette.png')
		])
		{
			if (cand != null && cand.length > 0 && sys.FileSystem.exists(cand))
			{
				try { bmp = BitmapData.fromFile(cand); } catch (_:Dynamic) { bmp = null; }
				if (bmp != null) break;
			}
		}
		#end
		if (bmp == null)
		{
			var prevBypass = backend.Paths.bypassMods;
			backend.Paths.bypassMods = true;
			try
			{
				var g = backend.Paths.image('online/bf_silhouette');
				if (g != null && backend.Paths.isGraphicValid(g))
				{
					g.persist = true;
					g.destroyOnNoUse = false;
					@:privateAccess OnlineUiKit._gfxCache.set(key, g);
					@:privateAccess OnlineUiKit._gfxOrder.remove(key);
					@:privateAccess OnlineUiKit._gfxOrder.push(key);
					backend.Paths.bypassMods = prevBypass;
					return g;
				}
			}
			catch (_:Dynamic) {}
			backend.Paths.bypassMods = prevBypass;
			return null;
		}
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}

	static function getSpinnerGraphic(size:Int, accentColor:Int):FlxGraphic
	{
		var sz = Std.int(Math.max(24, Math.round(size / 4) * 4));
		var rgb:Int = accentColor & 0xFFFFFF;
		var key = '__online_charspin_${sz}_' + StringTools.hex(rgb, 6);
		var cached = @:privateAccess OnlineUiKit._gfxCache.get(key);
		if (cached != null && backend.Paths.isGraphicValid(cached))
			return cached;

		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var sh = new Shape();
		var g = sh.graphics;
		var cx = sz * 0.5;
		var cy = sz * 0.5;
		var rad = sz * 0.38;
		var thick = Math.max(3.0, sz * 0.105);

		g.lineStyle(thick, 0xFFFFFF, 0.16);
		g.drawCircle(cx, cy, rad);

		// smooth glowing 250-degree loading arc
		var steps = 36;
		var startA = -Math.PI * 0.5;
		var sweep = Math.PI * 1.42;
		for (i in 0...steps)
		{
			var t0 = i / steps;
			var t1 = (i + 1) / steps;
			var a0:Float = startA + sweep * t0;
			var a1:Float = startA + sweep * t1;
			var segAlpha = 0.22 + 0.78 * t1;
			g.lineStyle(thick, rgb, segAlpha);
			g.moveTo(cx + Math.cos(a0) * rad, cy + Math.sin(a0) * rad);
			g.lineTo(cx + Math.cos(a1) * rad, cy + Math.sin(a1) * rad);
		}
		// bright rounded head dot at leading edge of spinner
		var headA:Float = startA + sweep;
		g.lineStyle();
		g.beginFill(0xFFFFFF, 0.92);
		g.drawCircle(cx + Math.cos(headA) * rad, cy + Math.sin(headA) * rad, thick * 0.48);
		g.endFill();

		bmp.draw(sh, null, null, null, null, true);
		return @:privateAccess OnlineUiKit.storeGraphic(key, bmp);
	}
}
