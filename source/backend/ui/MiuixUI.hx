package backend.ui;

import flixel.FlxG;
import flixel.FlxCamera;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.group.FlxSpriteGroup;
import flixel.math.FlxMath;
import flixel.text.FlxText;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import openfl.display.BitmapData;
import openfl.display.GradientType;
import openfl.display.Graphics;
import openfl.display.Shape;
import openfl.geom.Matrix;
import openfl.text.TextField;
import openfl.text.TextFieldAutoSize;
import openfl.text.TextFormat;
import openfl.text.TextFormatAlign;

class MiuixUI
{
	// official Miuix (HyperOS) dark color scheme
	public static var isDarkMode:Bool = true;
	public static var COL_SURFACE:Int = 0xFF000000;
	public static var COL_PANEL:Int = 0xF7242424;
	public static var COL_CARD:Int = 0xFF242424;
	public static var COL_CARD_HIGH:Int = 0xFF303030;
	public static var COL_CARD_HOVER:Int = 0xFF383838;
	public static var COL_SECONDARY_BTN:Int = 0xFF3C3C3C;
	public static var COL_SECONDARY_BTN_HOVER:Int = 0xFF4A4A4A;
	public static var COL_ON_SECONDARY_BTN:Int = 0xFFEAEAF0;
	public static var COL_PRIMARY:Int = 0xFF277AF7;
	public static var COL_PRIMARY_HOVER:Int = 0xFF3E8BFF;
	public static var COL_TERTIARY:Int = 0xFF2B3B54;
	public static var COL_ON_TERTIARY:Int = 0xFF4788FF;
	public static var COL_SUCCESS:Int = 0xFF23A55A;
	public static var COL_SUCCESS_BG:Int = 0xFF133322;
	public static var COL_WARN:Int = 0xFFF0B232;
	public static var COL_WARN_BG:Int = 0xFF3A2D12;
	public static var COL_ERROR:Int = 0xFFF12522;
	public static var COL_ERROR_BG:Int = 0xFF2E0603;
	public static var COL_ERROR_TXT:Int = 0xFFFFDAD6;
	public static var COL_ON_SURFACE:Int = 0xFFF2F2F2;
	public static var COL_SUMMARY:Int = 0xFF9E9E9E;
	public static var COL_DIVIDER:Int = 0xFF383838;
	public static var COL_OUTLINE:Int = 0xFF484848;
	public static var COL_SWITCH_OFF:Int = 0xFF434343;
	public static var COL_WINDOW_DIM:Int = 0x99000000;

	public static function applyTheme(dark:Bool)
	{
		isDarkMode = dark;
		if (dark)
		{
			COL_SURFACE = 0xFF000000;
			COL_PANEL = 0xF7242424;
			COL_CARD = 0xFF242424;
			COL_CARD_HIGH = 0xFF303030;
			COL_CARD_HOVER = 0xFF383838;
			COL_SECONDARY_BTN = 0xFF3C3C3C;
			COL_SECONDARY_BTN_HOVER = 0xFF4A4A4A;
			COL_ON_SECONDARY_BTN = 0xFFEAEAF0;
			COL_PRIMARY = 0xFF277AF7;
			COL_PRIMARY_HOVER = 0xFF3E8BFF;
			COL_TERTIARY = 0xFF2B3B54;
			COL_ON_TERTIARY = 0xFF4788FF;
			COL_SUCCESS = 0xFF23A55A;
			COL_SUCCESS_BG = 0xFF133322;
			COL_WARN = 0xFFF0B232;
			COL_WARN_BG = 0xFF3A2D12;
			COL_ERROR = 0xFFF12522;
			COL_ERROR_BG = 0xFF2E0603;
			COL_ERROR_TXT = 0xFFFFDAD6;
			COL_ON_SURFACE = 0xFFF2F2F2;
			COL_SUMMARY = 0xFF9E9E9E;
			COL_DIVIDER = 0xFF383838;
			COL_OUTLINE = 0xFF484848;
			COL_SWITCH_OFF = 0xFF434343;
			COL_WINDOW_DIM = 0x99000000;
		}
		else
		{
			COL_SURFACE = 0xFFF7F7F7;
			COL_PANEL = 0xFAFFFFFF;
			COL_CARD = 0xFFFFFFFF;
			COL_CARD_HIGH = 0xFFF0F0F0;
			COL_CARD_HOVER = 0xFFDCDCDC;
			COL_SECONDARY_BTN = 0xFFE8E8E8;
			COL_SECONDARY_BTN_HOVER = 0xFFDCDCDC;
			COL_ON_SECONDARY_BTN = 0xFF303030;
			COL_PRIMARY = 0xFF3482FF;
			COL_PRIMARY_HOVER = 0xFF4B91FF;
			COL_TERTIARY = 0xFFEAF2FF;
			COL_ON_TERTIARY = 0xFF3482FF;
			COL_SUCCESS = 0xFF16A34A;
			COL_SUCCESS_BG = 0xFFE6F7EC;
			COL_WARN = 0xFFD97706;
			COL_WARN_BG = 0xFFFEF3C7;
			COL_ERROR = 0xFFE94634;
			COL_ERROR_BG = 0xFFFCECE9;
			COL_ERROR_TXT = 0xFFB91C1C;
			COL_ON_SURFACE = 0xFF000000;
			COL_SUMMARY = 0xFF666666;
			COL_DIVIDER = 0xFFE0E0E0;
			COL_OUTLINE = 0xFFD9D9D9;
			COL_SWITCH_OFF = 0xFFE6E6E6;
			COL_WINDOW_DIM = 0x4D000000;
		}
	}

	public static function drawSquircleRect(g:Graphics, x:Float, y:Float, w:Float, h:Float, radius:Float)
	{
		if (w <= 0 || h <= 0) return;
		var halfMin = Math.min(w, h) * 0.5;
		if (radius <= 0.5 || halfMin <= 0.5)
		{
			g.drawRect(x, y, w, h);
			return;
		}
		var r = Math.min(radius, halfMin);
		var ratio = r / halfMin;
		var pillBlend = FlxMath.bound((ratio - 0.72) / 0.28, 0.0, 1.0);
		var ext = 1.24 * (1.0 - pillBlend) + 1.0 * pillBlend;
		var p = Math.min(halfMin, r * ext);
		// control-point distance from corner vertex: 0.30*p for G2 squircle cards, 0.447715*p for circular pills
		var c:Float = (0.30 * (1.0 - pillBlend) + 0.447715 * pillBlend) * p;

		var x0:Float = x;
		var y0:Float = y;
		var x1:Float = x + w;
		var y1:Float = y + h;

		g.moveTo(x0 + p, y0);
		g.lineTo(x1 - p, y0);
		g.cubicCurveTo(x1 - c, y0, x1, y0 + c, x1, y0 + p);
		g.lineTo(x1, y1 - p);
		g.cubicCurveTo(x1, y1 - c, x1 - c, y1, x1 - p, y1);
		g.lineTo(x0 + p, y1);
		g.cubicCurveTo(x0 + c, y1, x0, y1 - c, x0, y1 - p);
		g.lineTo(x0, y0 + p);
		g.cubicCurveTo(x0, y0 + c, x0 + c, y0, x0 + p, y0);
	}

	public static function makeRoundedBitmap(w:Int, h:Int, color:Int, radius:Float, ?borderCol:Int = 0, borderWidth:Float = 0, subtleGradient:Bool = false):BitmapData
	{
		if (w < 1) w = 1;
		if (h < 1) h = 1;
		var bmp = new BitmapData(w, h, true, 0x00000000);

		var fillAlpha:Float = ((color >>> 24) & 0xFF) / 255.0;
		var fr0:Float = (color >> 16) & 0xFF;
		var fg0:Float = (color >> 8) & 0xFF;
		var fb0:Float = color & 0xFF;

		var hasBorder:Bool = (borderWidth > 0 && borderCol != 0);
		var borderAlpha:Float = hasBorder ? (((borderCol >>> 24) & 0xFF) / 255.0) : 0.0;
		if (borderAlpha <= 0.0) hasBorder = false;
		var sr0:Float = hasBorder ? ((borderCol >> 16) & 0xFF) : 0.0;
		var sg0:Float = hasBorder ? ((borderCol >> 8) & 0xFF) : 0.0;
		var sb0:Float = hasBorder ? (borderCol & 0xFF) : 0.0;

		if (fillAlpha <= 0.0 && !hasBorder) return bmp;

		var halfB:Float = hasBorder ? (borderWidth * 0.5) : 0.0;
		var rw:Float = Math.max(1.0, w - (hasBorder ? borderWidth : 0.0));
		var rh:Float = Math.max(1.0, h - (hasBorder ? borderWidth : 0.0));
		var cx:Float = w * 0.5;
		var cy:Float = h * 0.5;
		var hw:Float = rw * 0.5;
		var hh:Float = rh * 0.5;
		var halfMin:Float = Math.min(rw, rh) * 0.5;
		var useRect:Bool = (radius <= 0.5 || halfMin <= 0.5);

		var r:Float = 0.0;
		var p:Float = 0.0;
		var invP:Float = 0.0;
		var nExp:Float = 2.0;
		var useCircleCorner:Bool = true;
		if (!useRect)
		{
			r = Math.min(radius, halfMin);
			var ratio:Float = r / halfMin;
			var pillBlend:Float = FlxMath.bound((ratio - 0.72) / 0.28, 0.0, 1.0);
			var ext:Float = 1.24 * (1.0 - pillBlend) + 1.0 * pillBlend;
			p = Math.min(halfMin, r * ext);
			invP = (p > 1e-5) ? (1.0 / p) : 0.0;
			nExp = 2.56 * (1.0 - pillBlend) + 2.0 * pillBlend;
			useCircleCorner = (pillBlend >= 0.999 || nExp <= 2.001);
		}
		var invN:Float = 1.0 / nExp;
		var innerW:Float = hw - p;
		var innerH:Float = hh - p;
		var doGrad:Bool = (subtleGradient && h >= 16);
		var invRh:Float = (rh > 1e-5) ? (1.0 / rh) : 0.0;

		#if (lime && sys)
		var rawData:lime.utils.UInt8Array = (bmp.image != null && bmp.image.buffer != null && bmp.image.buffer.format == lime.graphics.PixelFormat.BGRA32)
			? bmp.image.data : null;
		var isPremul:Bool = (rawData != null && bmp.image.buffer.premultiplied);
		var stride:Int = (rawData != null) ? bmp.image.buffer.stride : 0;
		#else
		var rawData:Dynamic = null;
		var isPremul:Bool = false;
		var stride:Int = 0;
		#end

		if (rawData == null) bmp.lock();

		for (y in 0...h)
		{
			var py:Float = y + 0.5;
			var ay:Float = Math.abs(py - cy);
			var fr:Float = fr0;
			var fg:Float = fg0;
			var fb:Float = fb0;
			if (doGrad)
			{
				var gt:Float = (py - halfB) * invRh;
				if (gt < 0.0) gt = 0.0;
				else if (gt > 1.0) gt = 1.0;
				var gMul:Float = 1.0 - 0.07 * gt;
				fr = fr0 * gMul;
				fg = fg0 * gMul;
				fb = fb0 * gMul;
			}

			var rowOff:Int = y * stride;
			for (x in 0...w)
			{
				var px:Float = x + 0.5;
				var ax:Float = Math.abs(px - cx);
				var sd:Float;
				if (useRect)
				{
					var dx:Float = ax - hw;
					var dy:Float = ay - hh;
					sd = (dx > 0.0 && dy > 0.0) ? Math.sqrt(dx * dx + dy * dy) : Math.max(dx, dy);
				}
				else
				{
					var qx:Float = ax - innerW;
					var qy:Float = ay - innerH;
					if (qx > 0.0 && qy > 0.0)
					{
						if (useCircleCorner)
						{
							sd = Math.sqrt(qx * qx + qy * qy) - p;
						}
						else
						{
							var nx:Float = qx * invP;
							var ny:Float = qy * invP;
							var dNorm:Float = Math.pow(Math.pow(nx, nExp) + Math.pow(ny, nExp), invN);
							var gx:Float = Math.pow(nx, nExp - 1.0);
							var gy:Float = Math.pow(ny, nExp - 1.0);
							var gLen:Float = Math.sqrt(gx * gx + gy * gy);
							sd = (dNorm - 1.0) * p / (gLen > 1e-4 ? gLen : 1.0);
						}
					}
					else
					{
						sd = Math.max(qx, qy) - p;
					}
				}

				var fillCov:Float = 0.5 - sd;
				if (fillCov < 0.0) fillCov = 0.0;
				else if (fillCov > 1.0) fillCov = 1.0;

				var fa:Float = fillAlpha * fillCov;
				var sa:Float = 0.0;
				if (hasBorder)
				{
					var sc:Float = 0.5 - (Math.abs(sd) - halfB);
					if (sc < 0.0) sc = 0.0;
					else if (sc > 1.0) sc = 1.0;
					sa = borderAlpha * sc;
				}

				var invSa:Float = 1.0 - sa;
				var outA:Float = sa + fa * invSa;
				if (outA <= 0.0005) continue;

				var pr:Float = sr0 * sa + fr * fa * invSa;
				var pg:Float = sg0 * sa + fg * fa * invSa;
				var pb:Float = sb0 * sa + fb * fa * invSa;

				var aByte:Int = Std.int(outA * 255.0 + 0.5);
				if (aByte > 255) aByte = 255;

				if (rawData != null)
				{
					var rByte:Int;
					var gByte:Int;
					var bByte:Int;
					if (isPremul)
					{
						rByte = Std.int(pr + 0.5);
						gByte = Std.int(pg + 0.5);
						bByte = Std.int(pb + 0.5);
						if (rByte > aByte) rByte = aByte;
						if (gByte > aByte) gByte = aByte;
						if (bByte > aByte) bByte = aByte;
					}
					else
					{
						var invOa:Float = 1.0 / outA;
						rByte = Std.int(pr * invOa + 0.5);
						gByte = Std.int(pg * invOa + 0.5);
						bByte = Std.int(pb * invOa + 0.5);
						if (rByte > 255) rByte = 255;
						if (gByte > 255) gByte = 255;
						if (bByte > 255) bByte = 255;
					}
					var off:Int = rowOff + (x << 2);
					rawData[off] = bByte;
					rawData[off + 1] = gByte;
					rawData[off + 2] = rByte;
					rawData[off + 3] = aByte;
				}
				else
				{
					var invOa:Float = 1.0 / outA;
					var rByte:Int = Std.int(pr * invOa + 0.5);
					var gByte:Int = Std.int(pg * invOa + 0.5);
					var bByte:Int = Std.int(pb * invOa + 0.5);
					if (rByte > 255) rByte = 255;
					if (gByte > 255) gByte = 255;
					if (bByte > 255) bByte = 255;
					bmp.setPixel32(x, y, (aByte << 24) | (rByte << 16) | (gByte << 8) | bByte);
				}
			}
		}

		if (rawData != null)
		{
			#if (lime && sys)
			bmp.image.dirty = true;
			bmp.image.version++;
			#end
		}
		else
		{
			bmp.unlock();
		}
		return bmp;
	}

	public static function makeCircleBitmap(d:Int, color:Int):BitmapData
	{
		if (d < 2) d = 2;
		var bmp = new BitmapData(d, d, true, 0x00000000);
		var fillAlpha:Float = ((color >>> 24) & 0xFF) / 255.0;
		if (fillAlpha <= 0.0) return bmp;

		var r0:Float = (color >> 16) & 0xFF;
		var g0:Float = (color >> 8) & 0xFF;
		var b0:Float = color & 0xFF;
		var rad:Float = d * 0.5;

		#if (lime && sys)
		var rawData:lime.utils.UInt8Array = (bmp.image != null && bmp.image.buffer != null && bmp.image.buffer.format == lime.graphics.PixelFormat.BGRA32)
			? bmp.image.data : null;
		var isPremul:Bool = (rawData != null && bmp.image.buffer.premultiplied);
		var stride:Int = (rawData != null) ? bmp.image.buffer.stride : 0;
		#else
		var rawData:Dynamic = null;
		var isPremul:Bool = false;
		var stride:Int = 0;
		#end

		if (rawData == null) bmp.lock();

		for (y in 0...d)
		{
			var dy:Float = (y + 0.5) - rad;
			var dy2:Float = dy * dy;
			var rowOff:Int = y * stride;
			for (x in 0...d)
			{
				var dx:Float = (x + 0.5) - rad;
				var cov:Float = 0.5 - (Math.sqrt(dx * dx + dy2) - rad);
				if (cov <= 0.0) continue;
				if (cov > 1.0) cov = 1.0;

				var oa:Float = fillAlpha * cov;
				var aByte:Int = Std.int(oa * 255.0 + 0.5);
				if (aByte <= 0) continue;
				if (aByte > 255) aByte = 255;

				if (rawData != null)
				{
					var rByte:Int;
					var gByte:Int;
					var bByte:Int;
					if (isPremul)
					{
						rByte = Std.int(r0 * oa + 0.5);
						gByte = Std.int(g0 * oa + 0.5);
						bByte = Std.int(b0 * oa + 0.5);
						if (rByte > aByte) rByte = aByte;
						if (gByte > aByte) gByte = aByte;
						if (bByte > aByte) bByte = aByte;
					}
					else
					{
						rByte = Std.int(r0);
						gByte = Std.int(g0);
						bByte = Std.int(b0);
					}
					var off:Int = rowOff + (x << 2);
					rawData[off] = bByte;
					rawData[off + 1] = gByte;
					rawData[off + 2] = rByte;
					rawData[off + 3] = aByte;
				}
				else
				{
					bmp.setPixel32(x, y, (aByte << 24) | (color & 0xFFFFFF));
				}
			}
		}

		if (rawData != null)
		{
			#if (lime && sys)
			bmp.image.dirty = true;
			bmp.image.version++;
			#end
		}
		else
		{
			bmp.unlock();
		}
		return bmp;
	}

	static var _roundedGfxCache:Map<String, flixel.graphics.FlxGraphic> = new Map();
	static var _roundedGfxKeys:Array<String> = [];

	public static function clearCache()
	{
		var kept:Array<String> = [];
		for (k in _roundedGfxKeys)
		{
			var g = _roundedGfxCache.get(k);
			if (g == null || g.isDestroyed)
			{
				_roundedGfxCache.remove(k);
			}
			else if (g.useCount <= 0)
			{
				_roundedGfxCache.remove(k);
				backend.Paths.destroyGraphic(g);
			}
			else
			{
				kept.push(k);
			}
		}
		_roundedGfxKeys = kept;
	}

	static function fetchRoundedCache(key:String):flixel.graphics.FlxGraphic
	{
		var existing = _roundedGfxCache.get(key);
		if (Paths.isGraphicValid(existing))
		{
			_roundedGfxKeys.remove(key);
			_roundedGfxKeys.push(key);
			return existing;
		}
		if (existing != null)
		{
			_roundedGfxCache.remove(key);
			_roundedGfxKeys.remove(key);
		}
		return null;
	}

	static inline final MAX_ROUNDED_CACHE_BYTES:Float = #if mobile 16 * 1024 * 1024 #else 40 * 1024 * 1024 #end;

	static function storeRoundedCache(key:String, bmp:BitmapData, maxEntries:Int):flixel.graphics.FlxGraphic
	{
		var g = flixel.graphics.FlxGraphic.fromBitmapData(bmp, false, key, false);
		if (g != null)
		{
			g.persist = true;
			g.destroyOnNoUse = false;
			_roundedGfxCache.set(key, g);
			_roundedGfxKeys.remove(key);
			_roundedGfxKeys.push(key);
			var totalBytes:Float = 0;
			for (ck in _roundedGfxKeys)
			{
				var cg = _roundedGfxCache.get(ck);
				if (cg != null && !cg.isDestroyed) totalBytes += (cg.width * cg.height * 4.0);
			}
			var scanIdx = 0;
			while ((_roundedGfxKeys.length > maxEntries || totalBytes > MAX_ROUNDED_CACHE_BYTES) && scanIdx < _roundedGfxKeys.length)
			{
				var candKey = _roundedGfxKeys[scanIdx];
				var og = _roundedGfxCache.get(candKey);
				if (og == null || og.isDestroyed)
				{
					_roundedGfxKeys.splice(scanIdx, 1);
					_roundedGfxCache.remove(candKey);
				}
				else if (candKey != key && og != g && og.useCount <= 0)
				{
					totalBytes -= (og.width * og.height * 4.0);
					_roundedGfxKeys.splice(scanIdx, 1);
					_roundedGfxCache.remove(candKey);
					backend.Paths.destroyGraphic(og);
				}
				else
				{
					scanIdx++;
				}
			}
		}
		return g;
	}

	public static function getCachedCartoonTextGraphic(
		text:String,
		maxW:Int,
		fontSize:Int,
		fillCol:Int = 0xFFFFFFFF,
		strokeCol:Int = 0xFF07080F,
		strokePx:Float = 3.2,
		shadowDy:Int = 2,
		useVcr:Bool = false,
		boldWeight:Bool = true,
		align:String = 'center'
	):flixel.graphics.FlxGraphic
	{
		if (text == null || text.length == 0) text = ' ';
		if (maxW < 16) maxW = 16;
		var fontName:String = useVcr ? Paths.font('vcr.ttf') : Paths.resolveUiFontForText(text);
		var key = 'mui_ct2x_${maxW}_${fontSize}_${fillCol}_${strokeCol}_${Math.round(strokePx * 10)}_${shadowDy}_${useVcr ? 1 : 0}_${boldWeight ? 1 : 0}_${align}_${fontName}_$text';
		var existing = fetchRoundedCache(key);
		if (existing != null) return existing;

		var hiScale = 2.0;
		var hiW = Std.int(Math.ceil(maxW * hiScale));
		var hiStroke:Float = strokePx * hiScale;
		var pad = Std.int(Math.ceil(hiStroke + 6 + Math.abs(shadowDy) * hiScale));

		var tf = new TextField();
		tf.wordWrap = (text.indexOf('\n') >= 0 || maxW > 120);
		tf.multiline = tf.wordWrap;
		tf.width = Math.max(20, hiW - pad * 2);
		var fmt = new TextFormat(fontName, Std.int(Math.round(fontSize * hiScale)), 0xFFFFFF, (!useVcr && boldWeight));
		fmt.align = switch (align)
		{
			case 'right': TextFormatAlign.RIGHT;
			case 'left': TextFormatAlign.LEFT;
			default: TextFormatAlign.CENTER;
		};
		tf.defaultTextFormat = fmt;
		tf.text = text;
		var reqH:Int = Std.int(Math.ceil(Math.max(fontSize * hiScale + 8, tf.textHeight + 12))) + pad * 2;
		tf.height = reqH;

		var glyphW:Int = Std.int(Math.ceil(tf.width)) + pad * 2;
		var glyphBmp = new BitmapData(glyphW, reqH, true, 0x00000000);
		var baseMat = new Matrix();
		baseMat.translate(pad, pad);
		if (!useVcr && boldWeight)
		{
			// slight faux-black thickening so _sans matches heavy cartoon display weight on Windows & Android
			for (bx in [-0.9, 0.0, 0.9])
			{
				for (by in [-0.5, 0.5])
				{
					var bMat = new Matrix();
					bMat.translate(pad + bx, pad + by);
					glyphBmp.draw(tf, bMat, null, null, null, true);
				}
			}
		}
		else
		{
			glyphBmp.draw(tf, baseMat, null, null, null, true);
		}

		var ink = glyphBmp.getColorBoundsRect(0xFF000000, 0x00000000, false);
		if (ink.width < 2 || ink.height < 2)
			ink = new openfl.geom.Rectangle(pad, pad, Math.max(4, tf.textWidth), Math.max(4, tf.textHeight));

		var cropW:Int = Std.int(Math.ceil(ink.width)) + pad * 2;
		var cropH:Int = Std.int(Math.ceil(ink.height)) + pad * 2;
		var croppedWhite = new BitmapData(cropW, cropH, true, 0x00000000);
		croppedWhite.copyPixels(glyphBmp, ink, new openfl.geom.Point(pad, pad));
		glyphBmp.dispose();

		var outBmp = new BitmapData(cropW, cropH, true, 0x00000000);
		var fillCT = new openfl.geom.ColorTransform(
			((fillCol >> 16) & 0xFF) / 255.0,
			((fillCol >> 8) & 0xFF) / 255.0,
			(fillCol & 0xFF) / 255.0,
			1.0
		);
		var strokeCT = new openfl.geom.ColorTransform(
			((strokeCol >> 16) & 0xFF) / 255.0,
			((strokeCol >> 8) & 0xFF) / 255.0,
			(strokeCol & 0xFF) / 255.0,
			1.0
		);
		var shCT = new openfl.geom.ColorTransform(0.02, 0.02, 0.05, 0.92);

		var m = new Matrix();
		if (shadowDy > 0)
		{
			var shDyHi:Float = shadowDy * hiScale;
			for (i in 0...8)
			{
				var a = (i / 8.0) * Math.PI * 2.0;
				m.identity();
				m.translate(Math.cos(a) * hiStroke * 0.7 + 1.5, Math.sin(a) * hiStroke * 0.7 + shDyHi);
				outBmp.draw(croppedWhite, m, shCT, null, null, true);
			}
		}
		if (hiStroke > 0.5)
		{
			var rings = 16;
			for (i in 0...rings)
			{
				var a = (i / rings) * Math.PI * 2.0;
				m.identity();
				m.translate(Math.cos(a) * hiStroke, Math.sin(a) * hiStroke);
				outBmp.draw(croppedWhite, m, strokeCT, null, null, true);
			}
			if (hiStroke > 4.0)
			{
				for (i in 0...8)
				{
					var a = (i / 8.0) * Math.PI * 2.0;
					m.identity();
					m.translate(Math.cos(a) * (hiStroke * 0.52), Math.sin(a) * (hiStroke * 0.52));
					outBmp.draw(croppedWhite, m, strokeCT, null, null, true);
				}
			}
		}
		m.identity();
		outBmp.draw(croppedWhite, m, fillCT, null, null, true);
		croppedWhite.dispose();

		return storeRoundedCache(key, outBmp, 260);
	}

	public static function getCachedRoundedGraphic(w:Int, h:Int, color:Int, radius:Float, ?borderCol:Int = 0, borderWidth:Float = 0, subtleGradient:Bool = false):flixel.graphics.FlxGraphic
	{
		if (w < 1) w = 1;
		if (h < 1) h = 1;
		var key = 'mui_sq_${w}x${h}_${color}_${Math.round(radius * 10)}_${borderCol}_${Math.round(borderWidth * 10)}_${subtleGradient ? 1 : 0}';
		var existing = fetchRoundedCache(key);
		if (existing != null) return existing;

		var bmp = makeRoundedBitmap(w, h, color, radius, borderCol, borderWidth, subtleGradient);
		return storeRoundedCache(key, bmp, 220);
	}

	public static function getCartoonTextGraphic(
		text:String,
		fontSize:Int,
		color:Int = 0xFFFFFFFF,
		maxW:Int = 0,
		align:openfl.text.TextFormatAlign = openfl.text.TextFormatAlign.CENTER,
		strokePx:Float = 2.6,
		shadowDy:Float = 2.0,
		useVcr:Bool = false
	):flixel.graphics.FlxGraphic
	{
		var safeTxt:String = (text != null) ? text : '';
		if (safeTxt.length == 0) safeTxt = ' ';
		var stKey = Math.round(strokePx * 10);
		var shKey = Math.round(shadowDy * 10);
		var alignStr = Std.string(align);
		var fontName:String = useVcr ? Paths.font('vcr.ttf') : Paths.resolveUiFontForText(safeTxt);
		var key = 'mui_ctxt2x_${fontSize}_${color}_${maxW}_${alignStr}_${stKey}_${shKey}_${useVcr ? 1 : 0}_${fontName}_$safeTxt';
		var existing = fetchRoundedCache(key);
		if (existing != null) return existing;

		var scale = 2.0;
		var tf = new openfl.text.TextField();
		tf.selectable = false;
		tf.multiline = (safeTxt.indexOf('\n') >= 0);
		tf.wordWrap = (maxW > 0 && safeTxt.indexOf('\n') >= 0);
		if (maxW > 0 && (tf.multiline || align != openfl.text.TextFormatAlign.LEFT))
		{
			tf.width = maxW * scale;
			tf.autoSize = openfl.text.TextFieldAutoSize.NONE;
		}
		else
		{
			tf.autoSize = openfl.text.TextFieldAutoSize.LEFT;
		}
		var fmt = new openfl.text.TextFormat(fontName, Math.round(fontSize * scale), 0xFFFFFFFF, !useVcr);
		fmt.align = align;
		tf.defaultTextFormat = fmt;
		tf.text = safeTxt;
		tf.height = Math.max(tf.textHeight + 16, fontSize * scale * 1.45);

		var rawW = Std.int(Math.ceil(Math.max(4, (maxW > 0 && tf.autoSize == openfl.text.TextFieldAutoSize.NONE) ? tf.width : (tf.textWidth + 14))));
		var rawH = Std.int(Math.ceil(Math.max(4, tf.textHeight + 14)));

		var rawBmp = new BitmapData(rawW, rawH, true, 0x00000000);
		rawBmp.draw(tf, null, null, null, null, true);

		// optionally thicken _sans bold to match chunkier cartoon display weight
		var fillBmp:BitmapData = rawBmp;
		if (!useVcr)
		{
			fillBmp = new BitmapData(rawW + 4, rawH + 2, true, 0x00000000);
			var boldR = Math.max(0.7, fontSize * 0.045) * scale;
			for (ang in [0.0, Math.PI])
			{
				var m = new Matrix();
				m.translate(2 + Math.cos(ang) * boldR, 1);
				fillBmp.draw(rawBmp, m, null, null, null, true);
			}
			var m0 = new Matrix();
			m0.translate(2, 1);
			fillBmp.draw(rawBmp, m0, null, null, null, true);
			rawBmp.dispose();
		}

		var stHi = Math.max(1.5, strokePx * scale);
		var shHi = Math.max(0.0, shadowDy * scale);
		var pad = Std.int(Math.ceil(stHi + 3));
		var outW:Int = fillBmp.width + pad * 2 + Std.int(Math.ceil(shHi * 0.6));
		var outH:Int = fillBmp.height + pad * 2 + Std.int(Math.ceil(shHi));

		var outBmp = new BitmapData(outW, outH, true, 0x00000000);
		var inkCt = new openfl.geom.ColorTransform(0, 0, 0, 1, 8, 9, 16, 0);
		var shCt = new openfl.geom.ColorTransform(0, 0, 0, 0.92, 4, 5, 10, 0);
		var colCt = new openfl.geom.ColorTransform(
			((color >> 16) & 0xFF) / 255.0,
			((color >> 8) & 0xFF) / 255.0,
			(color & 0xFF) / 255.0,
			((color >>> 24) & 0xFF) / 255.0,
			0, 0, 0, 0
		);

		// hard cartoon drop shadow underneath
		if (shHi > 0.5)
		{
			var shSteps = 8;
			var mSh = new Matrix();
			for (i in 0...shSteps)
			{
				var a = (i / shSteps) * Math.PI * 2.0;
				mSh.identity();
				mSh.translate(pad + shHi * 0.45 + Math.cos(a) * stHi, pad + shHi + Math.sin(a) * stHi);
				outBmp.draw(fillBmp, mSh, shCt, null, null, true);
			}
		}

		// smooth 16-angle circular outline
		var angles = 16;
		var mOut = new Matrix();
		for (ring in [0.55, 1.0])
		{
			var rr:Float = stHi * ring;
			for (i in 0...angles)
			{
				var a = (i / angles) * Math.PI * 2.0;
				mOut.identity();
				mOut.translate(pad + Math.cos(a) * rr, pad + Math.sin(a) * rr);
				outBmp.draw(fillBmp, mOut, inkCt, null, null, true);
			}
		}

		var mFill = new Matrix();
		mFill.translate(pad, pad);
		outBmp.draw(fillBmp, mFill, colCt, null, null, true);
		fillBmp.dispose();

		var bounds = outBmp.getColorBoundsRect(0xFF000000, 0x00000000, false);
		var finalBmp:BitmapData = outBmp;
		if (bounds.width >= 2 && bounds.height >= 2)
		{
			var cx = Std.int(Math.max(0, Math.floor(bounds.x) - 2));
			var cy = Std.int(Math.max(0, Math.floor(bounds.y) - 2));
			var cw = Std.int(Math.min(outW - cx, Math.ceil(bounds.width) + 4));
			var ch = Std.int(Math.min(outH - cy, Math.ceil(bounds.height) + 4));
			finalBmp = new BitmapData(cw, ch, true, 0x00000000);
			finalBmp.copyPixels(outBmp, new openfl.geom.Rectangle(cx, cy, cw, ch), new openfl.geom.Point(0, 0));
			outBmp.dispose();
		}

		return storeRoundedCache(key, finalBmp, 220);
	}

	public static function getUiTextDpi():Float
	{
		#if android
		return mobile.StorageUtil.isUltraLowRamDevice() ? 1.5 : 2.0;
		#else
		return 2.0;
		#end
	}

	public static function makeRoundedSprite(x:Float, y:Float, w:Int, h:Int, color:Int, radius:Float, ?borderCol:Int = 0, borderWidth:Float = 0, ?cam:FlxCamera):FlxSprite
	{
		var s = new FlxSprite(x, y).loadGraphic(getCachedRoundedGraphic(w, h, color, radius, borderCol, borderWidth));
		s.antialiasing = true;
		s.active = false;
		s.scrollFactor.set();
		if (cam != null) s.cameras = [cam];
		return s;
	}

	public static function makeText(x:Float, y:Float, w:Float, text:String, size:Int, color:Int = -1, bold:Bool = false, align:FlxTextAlign = LEFT, ?cam:FlxCamera):FlxText
	{
		if (color == -1) color = COL_ON_SURFACE;
		var dpi:Float = getUiTextDpi();
		var t = new HiDpiFlxText(x, y, w, text, size, dpi);
		t.setFormat(Paths.resolveUiFontForText(text), Std.int(Math.round(size * dpi)), color, align, flixel.text.FlxText.FlxTextBorderStyle.NONE, FlxColor.BLACK);
		t.bold = bold;
		t.antialiasing = true;
		t.active = false;
		t.scrollFactor.set();
		if (cam != null) t.cameras = [cam];
		return t;
	}

	public static inline function pointInRect(px:Float, py:Float, x:Float, y:Float, w:Float, h:Float):Bool
	{
		return px >= x && px <= x + w && py >= y && py <= y + h;
	}

	public static function getPointerPos(?cam:FlxCamera):{x:Float, y:Float}
	{
		if (GamepadUiCursor.isActive())
			return {x: GamepadUiCursor.x, y: GamepadUiCursor.y};
		if (cam != null)
		{
			var p = FlxG.mouse.getScreenPosition(cam);
			var res = {x: p.x, y: p.y};
			p.put();
			return res;
		}
		return {x: FlxG.mouse.screenX, y: FlxG.mouse.screenY};
	}

	public static var inputBlocked:Bool = false;
	static var _pointerClickSuppressedUntil:Float = 0.0;

	public static inline function consumePointerClick(durationSec:Float = 0.14)
	{
		var target:Float = haxe.Timer.stamp() + durationSec;
		if (target > _pointerClickSuppressedUntil)
			_pointerClickSuppressedUntil = target;
	}

	public static inline function isPointerJustPressed():Bool
	{
		if (inputBlocked)
			return false;
		if (_pointerClickSuppressedUntil > 0.0 && haxe.Timer.stamp() < _pointerClickSuppressedUntil)
			return false;
		return FlxG.mouse.justPressed || GamepadUiCursor.justPressed;
	}

	public static inline function isPointerPressed():Bool
	{
		if (inputBlocked)
			return false;
		return FlxG.mouse.pressed || GamepadUiCursor.pressed;
	}

	public static inline function getPointerWheel():Int
	{
		return FlxG.mouse.wheel + GamepadUiCursor.wheelDelta;
	}
}

class MiuixButton extends FlxSpriteGroup
{
	public var bg:FlxSprite;
	public var label:FlxText;
	public var btnW:Int;
	public var btnH:Int;
	public var baseColor:Int;
	public var hoverColor:Int;
	var _lastAppliedBaseCol:Int = -1;
	var _lastAppliedHoverCol:Int = -1;
	var _lastAppliedGroupAlpha:Float = -1;
	public var radius:Float;
	public var onClick:Void->Void;
	public var enabled:Bool = true;
	public var isHovered:Bool = false;
	public var isPressed:Bool = false;

	var _cam:FlxCamera;
	var _hoverT:Float = 0.0;
	var _pressScale:Float = 1.0;
	var _customNormalGfx:flixel.graphics.FlxGraphic = null;
	var _customHoverGfx:flixel.graphics.FlxGraphic = null;
	var _wasCustomOver:Bool = false;
	var _cartoonLbl:FlxSprite = null;
	var _cartoonFitSc:Float = 0.5;
	var _cartoonMode:Bool = false;
	var _cartoonTxtCol:Int = 0xFFFFFFFF;
	var _btnFontSize:Int = 13;
	var _rawText:String = '';

	function rebuildCartoonLabel()
	{
		if (!_cartoonMode || label == null) return;
		var col:Int = _cartoonTxtCol;
		var txt:String = _rawText != null ? _rawText : label.text;
		var st = Math.max(1.8, _btnFontSize * 0.16);
		var g = MiuixUI.getCartoonTextGraphic(txt, _btnFontSize, col, btnW - 12, openfl.text.TextFormatAlign.CENTER, st, 1.5, false);
		if (g == null) return;
		if (_cartoonLbl == null)
		{
			_cartoonLbl = new FlxSprite(0, 0).loadGraphic(g);
			_cartoonLbl.antialiasing = true;
			_cartoonLbl.scrollFactor.set();
			add(_cartoonLbl);
			if (_cam != null) _cartoonLbl.cameras = [_cam];
		}
		else
		{
			_cartoonLbl.loadGraphic(g);
		}
		_cartoonLbl.origin.set(_cartoonLbl.frameWidth * 0.5, _cartoonLbl.frameHeight * 0.5);
		var maxFitW = Math.max(8, btnW - 14);
		var natW = _cartoonLbl.frameWidth * 0.5;
		_cartoonFitSc = (natW > maxFitW) ? (0.5 * maxFitW / natW) : 0.5;
		_cartoonLbl.scale.set(_cartoonFitSc, _cartoonFitSc);
		var visW:Float = _cartoonLbl.frameWidth * _cartoonFitSc;
		var visH:Float = _cartoonLbl.frameHeight * _cartoonFitSc;
		_cartoonLbl.offset.set(0.5 * (_cartoonLbl.frameWidth - visW), 0.5 * (_cartoonLbl.frameHeight - visH));
		_cartoonLbl.width = visW;
		_cartoonLbl.height = visH;
		_cartoonLbl.x = x + (btnW - visW) * 0.5;
		_cartoonLbl.y = y + (btnH - visH) * 0.5 - 1;
		_cartoonLbl.visible = true;
		label.visible = false;
	}

	function applyCustomGraphic(g:flixel.graphics.FlxGraphic):Bool
	{
		if (bg == null || !Paths.isGraphicValid(g)) return false;
		if (bg.graphic != g)
		{
			bg.loadGraphic(g);
			bg.origin.set(bg.width * 0.5, bg.height * 0.5);
		}
		bg.color = 0xFFFFFFFF;
		bg.alpha = this.alpha;
		return true;
	}

	function applyBgTint(col:Int)
	{
		if (bg == null) return;
		var a:Int = (col >>> 24) & 0xFF;
		var effA:Float = (a == 0 && (col & 0xFFFFFF) != 0) ? 1.0 : (a / 255.0);
		bg.color = col & 0x00FFFFFF;
		bg.alpha = effA * this.alpha;
	}

	public function setGameGraphics(normalGfx:flixel.graphics.FlxGraphic, hoverGfx:flixel.graphics.FlxGraphic, ?txtCol:Null<Int>, outlineTxt:Bool = true)
	{
		_customNormalGfx = normalGfx;
		_customHoverGfx = hoverGfx;
		if (_customNormalGfx != null)
		{
			_customNormalGfx.persist = true;
			_customNormalGfx.destroyOnNoUse = false;
		}
		if (_customHoverGfx != null)
		{
			_customHoverGfx.persist = true;
			_customHoverGfx.destroyOnNoUse = false;
		}
		_wasCustomOver = false;
		applyCustomGraphic(_customNormalGfx);
		if (txtCol != null)
		{
			_cartoonTxtCol = txtCol;
			if (label != null) label.color = txtCol;
		}
		if (outlineTxt)
		{
			_cartoonMode = true;
			rebuildCartoonLabel();
		}
		else if (label != null)
		{
			label.y = y + Math.floor((btnH - label.height) * 0.5);
		}
	}

	public function new(x:Float, y:Float, w:Int, h:Int, text:String, ?onClick:Void->Void, baseColor:Int = -1, hoverColor:Int = -1, textColor:Int = -1, radius:Float = 14, fontSize:Int = 13, ?cam:FlxCamera)
	{
		super(x, y);
		if (baseColor == -1) baseColor = MiuixUI.COL_SECONDARY_BTN;
		if (hoverColor == -1) hoverColor = MiuixUI.COL_SECONDARY_BTN_HOVER;
		if (textColor == -1) textColor = MiuixUI.COL_ON_SECONDARY_BTN;
		this.btnW = w;
		this.btnH = h;
		this.baseColor = baseColor;
		this.hoverColor = hoverColor;
		this.radius = radius;
		this.onClick = onClick;
		this._cam = cam;
		this._btnFontSize = fontSize;
		this._rawText = text;
		this._cartoonTxtCol = textColor;

		bg = new FlxSprite(0, 0).loadGraphic(MiuixUI.getCachedRoundedGraphic(w, h, 0xFFFFFFFF, radius, 0, 0, false));
		bg.antialiasing = true;
		bg.origin.set(w * 0.5, h * 0.5);
		bg.scrollFactor.set();
		add(bg);

		label = MiuixUI.makeText(4, Math.floor((h - fontSize - 4) * 0.5), w - 8, text, fontSize, textColor, true, CENTER);
		add(label);

		applyBgTint(baseColor);
		syncAutoLabelContrast(baseColor);

		scrollFactor.set();
		if (cam != null) cameras = [cam];
	}

	function syncAutoLabelContrast(curBg:Int)
	{
		if (_cartoonMode || _customNormalGfx != null || label == null) return;
		var a:Int = (curBg >>> 24) & 0xFF;
		var effA:Float = (a == 0 && (curBg & 0xFFFFFF) != 0) ? 1.0 : (a / 255.0);
		var baseR:Int = MiuixUI.isDarkMode ? 0x14 : 0xF4;
		var baseG:Int = MiuixUI.isDarkMode ? 0x18 : 0xF7;
		var baseB:Int = MiuixUI.isDarkMode ? 0x24 : 0xFB;
		var br:Float = ((curBg >> 16) & 0xFF) * effA + baseR * (1.0 - effA);
		var bgG:Float = ((curBg >> 8) & 0xFF) * effA + baseG * (1.0 - effA);
		var bb:Float = (curBg & 0xFF) * effA + baseB * (1.0 - effA);
		var bgLum = (0.299 * br + 0.587 * bgG + 0.114 * bb) / 255.0;

		var tr:Int = (_cartoonTxtCol >> 16) & 0xFF;
		var tg:Int = (_cartoonTxtCol >> 8) & 0xFF;
		var tb:Int = _cartoonTxtCol & 0xFF;
		var txtLum = (0.299 * tr + 0.587 * tg + 0.114 * tb) / 255.0;

		var desired:Int = _cartoonTxtCol;
		if (txtLum < 0.35 && bgLum < 0.58)
			desired = 0xFFFFFFFF;
		else if (txtLum > 0.85 && bgLum > 0.75)
			desired = 0xFF1A1D24;
		if ((label.color & 0xFFFFFF) != (desired & 0xFFFFFF))
			label.color = desired;
	}

	public function setColors(base:Int, hover:Int, ?txtCol:Null<Int>)
	{
		baseColor = base;
		hoverColor = hover;
		if (txtCol != null)
		{
			_cartoonTxtCol = txtCol;
			if (label != null) label.color = txtCol;
			if (_cartoonMode) rebuildCartoonLabel();
		}
		if (!_cartoonMode)
		{
			_customNormalGfx = null;
			_customHoverGfx = null;
			_wasCustomOver = false;
			if (bg != null)
			{
				bg.loadGraphic(MiuixUI.getCachedRoundedGraphic(btnW, btnH, 0xFFFFFFFF, radius, 0, 0, false));
				bg.origin.set(btnW * 0.5, btnH * 0.5);
				var interpCol:Int = FlxColor.interpolate(baseColor, hoverColor, _hoverT);
				applyBgTint(interpCol);
				syncAutoLabelContrast(interpCol);
			}
		}
		else if (_customNormalGfx == null)
		{
			applyBgTint(FlxColor.interpolate(baseColor, hoverColor, _hoverT));
		}
		else
		{
			bg.color = 0xFFFFFFFF;
			bg.alpha = this.alpha;
		}
		_lastAppliedBaseCol = -1;
		_lastAppliedHoverCol = -1;
	}

	public function setText(t:String)
	{
		var clean = (t != null) ? t : '';
		if (_rawText == clean && (label == null || label.text == clean)) return;
		_rawText = clean;
		if (label != null) label.text = clean;
		if (_cartoonMode) rebuildCartoonLabel();
	}

	public function hitsPointer():Bool
	{
		if (MiuixUI.inputBlocked || !visible || !exists) return false;
		var p = MiuixUI.getPointerPos(_cam != null ? _cam : (cameras != null && cameras.length > 0 ? cameras[0] : null));
		return MiuixUI.pointInRect(p.x, p.y, x, y, btnW, btnH);
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (!visible || !active) return;

		if (!enabled)
		{
			if (alpha != 0.45) alpha = 0.45;
			_hoverT = 0;
			_pressScale = 1.0;
			bg.scale.set(1.0, 1.0);
			if (_cartoonLbl != null) _cartoonLbl.scale.set(_cartoonFitSc, _cartoonFitSc);
			if (_customNormalGfx != null)
			{
				bg.color = 0xFFFFFFFF;
				bg.alpha = this.alpha;
				if (_wasCustomOver)
				{
					_wasCustomOver = false;
					if (!applyCustomGraphic(_customNormalGfx))
						applyBgTint(baseColor);
				}
			}
			else
			{
				applyBgTint(baseColor);
				syncAutoLabelContrast(baseColor);
			}
			_lastAppliedGroupAlpha = this.alpha;
			isHovered = false;
			isPressed = false;
			return;
		}
		if (alpha != 1.0) alpha = 1.0;
		GamepadUiCursor.registerWidget(x, y, btnW, btnH);

		var over:Bool = hitsPointer();
		isHovered = over;
		isPressed = over && MiuixUI.isPointerPressed();

		var dt = Math.min(elapsed, 0.05);
		var targetHover:Float = over ? 1.0 : 0.0;
		var targetScale:Float = isPressed ? 0.965 : (over ? 1.012 : 1.0);
		var prevHoverT:Float = _hoverT;
		var prevScale:Float = _pressScale;
		if (backend.ClientPrefs.data.reduceMotion)
		{
			_hoverT = targetHover;
			_pressScale = 1.0;
		}
		else
		{
			if (Math.abs(_hoverT - targetHover) > 0.001)
			{
				_hoverT = FlxMath.lerp(_hoverT, targetHover, 1.0 - Math.exp(-dt * 20.0));
				if (Math.abs(_hoverT - targetHover) <= 0.002) _hoverT = targetHover;
			}
			if (Math.abs(_pressScale - targetScale) > 0.0005)
			{
				_pressScale = FlxMath.lerp(_pressScale, targetScale, 1.0 - Math.exp(-dt * 24.0));
				if (Math.abs(_pressScale - targetScale) <= 0.0008) _pressScale = targetScale;
			}
		}
		if (_customNormalGfx != null)
		{
			if (!Paths.isGraphicValid(_customNormalGfx))
			{
				// never pass a destroyed/disposed FlxGraphic into bg.loadGraphic; fall back to color tinting
				applyBgTint(FlxColor.interpolate(baseColor, hoverColor, _hoverT));
			}
			else
			{
				if (bg.color != 0xFFFFFFFF) bg.color = 0xFFFFFFFF;
				if (bg.alpha != this.alpha) bg.alpha = this.alpha;
				if (_wasCustomOver != over)
				{
					_wasCustomOver = over;
					var g = (over && Paths.isGraphicValid(_customHoverGfx)) ? _customHoverGfx : _customNormalGfx;
					applyCustomGraphic(g);
				}
			}
		}
		else if (_hoverT != prevHoverT || bg.color == 0 || _lastAppliedBaseCol != baseColor || _lastAppliedHoverCol != hoverColor || _lastAppliedGroupAlpha != this.alpha)
		{
			_lastAppliedBaseCol = baseColor;
			_lastAppliedHoverCol = hoverColor;
			_lastAppliedGroupAlpha = this.alpha;
			var interpCol:Int = FlxColor.interpolate(baseColor, hoverColor, _hoverT);
			applyBgTint(interpCol);
			syncAutoLabelContrast(interpCol);
		}
		if (_pressScale != prevScale)
		{
			bg.scale.set(_pressScale, _pressScale);
			if (_cartoonLbl != null) _cartoonLbl.scale.set(_cartoonFitSc * _pressScale, _cartoonFitSc * _pressScale);
		}

		if (over && MiuixUI.isPointerJustPressed())
		{
			MiuixUI.consumePointerClick(0.08);
			if (onClick != null) onClick();
		}
	}
}

class MiuixSwitch extends FlxSpriteGroup
{
	public var checked(default, set):Bool = false;
	public var onToggle:Bool->Void;
	public var track:FlxSprite;
	public var knob:FlxSprite;
	public var titleTxt:FlxText;
	public var hitW:Float;
	public var hitH:Float;

	var _cam:FlxCamera;
	var _trackX:Float = 0;
	var _trackY:Float = 0;
	var _onColor:Int = MiuixUI.COL_PRIMARY;
	var _offColor:Int = MiuixUI.COL_SWITCH_OFF;
	var _animT:Float = 0.0;
	var _stretchT:Float = 0.0;
	var _lastSyncX:Float = Math.NaN;
	var _lastSyncY:Float = Math.NaN;
	var _initialized:Bool = false;

	public function new(x:Float, y:Float, width:Float, text:String, initial:Bool = false, ?onToggle:Bool->Void, fontSize:Int = 13, ?cam:FlxCamera)
	{
		super(x, y);
		this.hitW = width;
		this.hitH = 28;
		this.onToggle = onToggle;
		this._cam = cam;

		titleTxt = MiuixUI.makeText(0, 5, width - 52, text, fontSize, MiuixUI.COL_ON_SURFACE, false, LEFT);
		add(titleTxt);

		_trackX = width - 44;
		_trackY = 2;
		track = new FlxSprite(_trackX, _trackY).loadGraphic(MiuixUI.getCachedRoundedGraphic(44, 24, 0xFFFFFFFF, 12));
		track.antialiasing = true;
		track.scrollFactor.set();
		add(track);

		knob = new FlxSprite(_trackX + 3, _trackY + 3).loadGraphic(MiuixUI.makeCircleBitmap(36, 0xFFFFFFFF));
		knob.antialiasing = true;
		knob.origin.set(0, 0);
		knob.scale.set(0.5, 0.5);
		knob.width = 18;
		knob.height = 18;
		knob.scrollFactor.set();
		add(knob);

		scrollFactor.set();
		if (cam != null) cameras = [cam];
		_animT = initial ? 1.0 : 0.0;
		this.checked = initial;
		_initialized = true;
		syncVisuals();
	}

	function syncVisuals()
	{
		if (track != null) track.color = FlxColor.interpolate(_offColor, _onColor, _animT);
		if (knob != null)
		{
			var sx = 0.5 * (1.0 + 0.16 * _stretchT);
			var sy = 0.5 * (1.0 - 0.04 * _stretchT);
			knob.scale.set(sx, sy);
			var extraW = 18.0 * 0.16 * _stretchT;
			var baseX = x + _trackX + 3 + 20.0 * _animT;
			knob.x = baseX - extraW * _animT;
			knob.y = y + _trackY + 3 + (18.0 * 0.02 * _stretchT);
		}
	}

	public function setTheme(onColor:Int, offColor:Int, ?textColor:Null<Int>)
	{
		_onColor = onColor;
		_offColor = offColor;
		syncVisuals();
		if (textColor != null && titleTxt != null) titleTxt.color = textColor;
	}

	public function setLabel(text:String)
	{
		if (titleTxt != null) titleTxt.text = text;
	}

	function set_checked(v:Bool):Bool
	{
		checked = v;
		if (!_initialized || backend.ClientPrefs.data.reduceMotion)
		{
			_animT = v ? 1.0 : 0.0;
			syncVisuals();
		}
		return checked;
	}

	public function hitsPointer():Bool
	{
		if (MiuixUI.inputBlocked || !visible || !exists) return false;
		var p = MiuixUI.getPointerPos(_cam != null ? _cam : (cameras != null && cameras.length > 0 ? cameras[0] : null));
		return MiuixUI.pointInRect(p.x, p.y, x, y, hitW, hitH);
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (!visible || !active) return;
		GamepadUiCursor.registerWidget(x, y, hitW, hitH);
		var over:Bool = hitsPointer();
		var dt = Math.min(elapsed, 0.05);
		var targetT:Float = checked ? 1.0 : 0.0;
		var targetStretch:Float = (!backend.ClientPrefs.data.reduceMotion && over && MiuixUI.isPointerPressed()) ? 1.0 : 0.0;
		var changedVis = (x != _lastSyncX || y != _lastSyncY);
		if (Math.abs(_animT - targetT) > 0.002)
		{
			_animT = FlxMath.lerp(_animT, targetT, 1.0 - Math.exp(-dt * 20.0));
			if (Math.abs(_animT - targetT) <= 0.004) _animT = targetT;
			changedVis = true;
		}
		if (Math.abs(_stretchT - targetStretch) > 0.005)
		{
			_stretchT = FlxMath.lerp(_stretchT, targetStretch, 1.0 - Math.exp(-dt * 26.0));
			if (Math.abs(_stretchT - targetStretch) <= 0.006) _stretchT = targetStretch;
			changedVis = true;
		}
		if (changedVis)
		{
			_lastSyncX = x;
			_lastSyncY = y;
			syncVisuals();
		}
		if (over && MiuixUI.isPointerJustPressed())
		{
			checked = !checked;
			if (onToggle != null) onToggle(checked);
		}
	}
}

class MiuixSegmented extends FlxSpriteGroup
{
	public var selectedIndex(default, set):Int = 0;
	public var onChange:Int->Void;
	var _trackBg:FlxSprite;
	var _activePill:FlxSprite;
	var _txts:Array<FlxText> = [];
	var _segW:Float;
	var _totalW:Int;
	var _h:Int;
	var _cam:FlxCamera;
	var _trackCol:Int = MiuixUI.COL_CARD;
	var _activeCol:Int = MiuixUI.COL_PRIMARY;
	var _activeTxtCol:Int = 0xFFFFFFFF;
	var _inactiveTxtCol:Int = MiuixUI.COL_SUMMARY;
	var _pillRelX:Float = 4.0;
	var _initialized:Bool = false;

	public function new(x:Float, y:Float, w:Int, h:Int, labels:Array<String>, initial:Int = 0, ?onChange:Int->Void, fontSize:Int = 12, ?cam:FlxCamera)
	{
		super(x, y);
		this._totalW = w;
		this._h = h;
		this.onChange = onChange;
		this._cam = cam;

		_trackBg = MiuixUI.makeRoundedSprite(0, 0, w, h, _trackCol, 12);
		add(_trackBg);

		var count:Int = labels.length > 0 ? labels.length : 1;
		_segW = (w - 8.0) / count;

		_activePill = new FlxSprite(4, 3).loadGraphic(MiuixUI.getCachedRoundedGraphic(Std.int(Math.max(4, _segW - 2)), h - 6, 0xFFFFFFFF, 9));
		_activePill.antialiasing = true;
		_activePill.color = _activeCol;
		_activePill.scrollFactor.set();
		add(_activePill);

		for (i in 0...count)
		{
			var sx:Float = 4 + i * _segW;
			var t = MiuixUI.makeText(sx, Math.floor((h - fontSize - 4) * 0.5), _segW - 2, labels[i], fontSize, _inactiveTxtCol, true, CENTER);
			add(t);
			_txts.push(t);
		}

		scrollFactor.set();
		if (cam != null) cameras = [cam];
		this.selectedIndex = initial;
		_pillRelX = 4.0 + selectedIndex * _segW;
		if (_activePill != null) _activePill.x = x + _pillRelX;
		_initialized = true;
	}

	public function setTheme(trackColor:Int, activeColor:Int, ?borderColor:Int = 0, ?activeTxt:Int = 0xFFFFFFFF, ?inactiveTxt:Int = -1)
	{
		if (inactiveTxt == -1) inactiveTxt = MiuixUI.COL_SUMMARY;
		_trackCol = trackColor;
		_activeCol = activeColor;
		_activeTxtCol = activeTxt;
		_inactiveTxtCol = inactiveTxt;
		if (_trackBg != null)
			_trackBg.loadGraphic(MiuixUI.getCachedRoundedGraphic(_totalW, _h, trackColor, 12, borderColor, borderColor != 0 ? 1.0 : 0));
		if (_activePill != null)
			_activePill.color = _activeCol;
		selectedIndex = selectedIndex;
	}

	public function setLabels(labels:Array<String>)
	{
		if (labels == null) return;
		var n = Std.int(Math.min(labels.length, _txts.length));
		for (i in 0...n)
			_txts[i].text = labels[i];
	}

	function set_selectedIndex(v:Int):Int
	{
		if (_txts.length == 0) return selectedIndex = 0;
		selectedIndex = Std.int(FlxMath.bound(v, 0, _txts.length - 1));
		for (i in 0..._txts.length)
			_txts[i].color = (i == selectedIndex) ? _activeTxtCol : _inactiveTxtCol;
		if (!_initialized || backend.ClientPrefs.data.reduceMotion)
		{
			_pillRelX = 4.0 + selectedIndex * _segW;
			if (_activePill != null) _activePill.x = x + _pillRelX;
		}
		return selectedIndex;
	}

	public function hitsPointer():Bool
	{
		if (MiuixUI.inputBlocked || !visible || !exists) return false;
		var p = MiuixUI.getPointerPos(_cam != null ? _cam : (cameras != null && cameras.length > 0 ? cameras[0] : null));
		return MiuixUI.pointInRect(p.x, p.y, x, y, _totalW, _h);
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (!visible || !active) return;
		for (i in 0..._txts.length)
			GamepadUiCursor.registerWidget(x + 4 + i * _segW, y, _segW, _h);
		if (_activePill != null)
		{
			var targetRelX = 4.0 + selectedIndex * _segW;
			if (Math.abs(_pillRelX - targetRelX) > 0.25)
			{
				_pillRelX = FlxMath.lerp(_pillRelX, targetRelX, 1.0 - Math.exp(-Math.min(elapsed, 0.05) * 20.0));
				if (Math.abs(_pillRelX - targetRelX) <= 0.35) _pillRelX = targetRelX;
				_activePill.x = x + _pillRelX;
			}
			else if (_activePill.x != x + _pillRelX)
			{
				_activePill.x = x + _pillRelX;
			}
		}
		if (MiuixUI.isPointerJustPressed() && hitsPointer())
		{
			var p = MiuixUI.getPointerPos(_cam != null ? _cam : (cameras != null && cameras.length > 0 ? cameras[0] : null));
			var idx = Std.int(Math.floor((p.x - x - 4) / _segW));
			idx = Std.int(FlxMath.bound(idx, 0, _txts.length - 1));
			if (idx != selectedIndex)
			{
				selectedIndex = idx;
				if (onChange != null) onChange(selectedIndex);
			}
		}
	}
}

class MiuixStepper extends FlxSpriteGroup
{
	public var value(default, set):Float = 0;
	public var minVal:Float;
	public var maxVal:Float;
	public var step:Float;
	public var decimals:Int;
	public var onValueChange:Float->Void;

	var _labelTxt:FlxText;
	var _valTxt:FlxText;
	var _pillBg:FlxSprite;
	var _ctrlW:Int = 0;
	var _minusBtn:MiuixButton;
	var _plusBtn:MiuixButton;
	var _w:Int;
	var _h:Int;
	var _cam:FlxCamera;
	var _holdTimer:Float = 0;
	var _holdRepeat:Float = 0;
	var _holdDir:Int = 0;
	var _suppressCallback:Bool = false;

	public function new(x:Float, y:Float, w:Int, label:String, initial:Float, minVal:Float, maxVal:Float, step:Float = 1, decimals:Int = 0, ?onValueChange:Float->Void, ?cam:FlxCamera)
	{
		super(x, y);
		this._w = w;
		this._h = 30;
		this.minVal = minVal;
		this.maxVal = maxVal;
		this.step = step;
		this.decimals = decimals;
		this.onValueChange = onValueChange;
		this._cam = cam;

		var labelW:Int = label.length > 0 ? Std.int(Math.min(w * 0.44, 110)) : 0;
		if (labelW > 0)
		{
			_labelTxt = MiuixUI.makeText(0, 7, labelW, label, 12, MiuixUI.COL_SUMMARY, false, LEFT);
			add(_labelTxt);
		}

		var ctrlX:Float = labelW;
		_ctrlW = w - labelW;
		_pillBg = MiuixUI.makeRoundedSprite(ctrlX, 0, _ctrlW, _h, MiuixUI.COL_CARD, 10, MiuixUI.COL_DIVIDER, 1);
		add(_pillBg);

		_minusBtn = new MiuixButton(ctrlX + 2, 2, 28, _h - 4, "-", function() nudge(-1), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 8, 15, cam);
		add(_minusBtn);

		_plusBtn = new MiuixButton(ctrlX + _ctrlW - 30, 2, 28, _h - 4, "+", function() nudge(1), MiuixUI.COL_CARD_HIGH, MiuixUI.COL_PRIMARY, MiuixUI.COL_ON_SURFACE, 8, 15, cam);
		add(_plusBtn);

		_valTxt = MiuixUI.makeText(ctrlX + 32, 7, _ctrlW - 64, "0", 12, MiuixUI.COL_ON_SURFACE, true, CENTER);
		add(_valTxt);

		scrollFactor.set();
		if (cam != null) cameras = [cam];
		setQuiet(initial);
	}

	public function setTheme(trackColor:Int, borderColor:Int, btnBase:Int, btnHover:Int, ?valColor:Int = 0xFFFFFFFF)
	{
		if (_pillBg != null)
			_pillBg.loadGraphic(MiuixUI.getCachedRoundedGraphic(_ctrlW, _h, trackColor, 10, borderColor, 1.0));
		if (_minusBtn != null) _minusBtn.setColors(btnBase, btnHover, valColor);
		if (_plusBtn != null) _plusBtn.setColors(btnBase, btnHover, valColor);
		if (_valTxt != null) _valTxt.color = valColor;
	}

	public function setQuiet(v:Float)
	{
		_suppressCallback = true;
		this.value = v;
		_suppressCallback = false;
	}

	function nudge(dir:Int)
	{
		var mult:Float = FlxG.keys.pressed.SHIFT ? 5.0 : (FlxG.keys.pressed.CONTROL ? 0.2 : 1.0);
		value = value + dir * step * mult;
	}

	function set_value(v:Float):Float
	{
		var clamped = FlxMath.bound(v, minVal, maxVal);
		var p = Math.pow(10, decimals);
		clamped = Math.round(clamped * p) / p;
		value = clamped;
		if (_valTxt != null)
		{
			if (decimals <= 0) _valTxt.text = Std.string(Math.round(clamped));
			else _valTxt.text = Std.string(clamped);
		}
		if (!_suppressCallback && onValueChange != null)
			onValueChange(value);
		return value;
	}

	public function hitsPointer():Bool
	{
		if (MiuixUI.inputBlocked || !visible || !exists) return false;
		var p = MiuixUI.getPointerPos(_cam != null ? _cam : (cameras != null && cameras.length > 0 ? cameras[0] : null));
		return MiuixUI.pointInRect(p.x, p.y, x, y, _w, _h);
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (!visible || !active) return;

		var newDir:Int = _minusBtn.isPressed ? -1 : (_plusBtn.isPressed ? 1 : 0);
		if (newDir != 0)
		{
			if (_holdDir != newDir)
			{
				_holdDir = newDir;
				_holdTimer = 0;
				_holdRepeat = 0;
			}
			else
			{
				_holdTimer += elapsed;
				if (_holdTimer >= 0.35)
				{
					_holdRepeat += elapsed;
					while (_holdRepeat >= 0.055)
					{
						_holdRepeat -= 0.055;
						nudge(_holdDir);
					}
				}
			}
		}
		else
		{
			_holdDir = 0;
			_holdTimer = 0;
			_holdRepeat = 0;
		}
	}
}

class MiuixProgressBar extends FlxSpriteGroup
{
	public var barW:Int;
	public var barH:Int;
	public var progress(default, set):Float = 0;

	var _track:FlxSprite;
	var _fill:FlxSprite;

	public function new(x:Float, y:Float, w:Int, h:Int = 12, fillColor:Int = -1, ?cam:FlxCamera)
	{
		super(x, y);
		if (fillColor == -1) fillColor = MiuixUI.COL_PRIMARY;
		this.barW = w;
		this.barH = h;
		var r = h * 0.5;
		_track = MiuixUI.makeRoundedSprite(0, 0, w, h, MiuixUI.COL_CARD_HIGH, r);
		add(_track);

		_fill = new FlxSprite(0, 0).loadGraphic(MiuixUI.makeRoundedBitmap(w, h, fillColor, r));
		_fill.origin.set(0, 0);
		_fill.scrollFactor.set();
		add(_fill);

		scrollFactor.set();
		if (cam != null) cameras = [cam];
		this.progress = 0;
	}

	function set_progress(v:Float):Float
	{
		progress = FlxMath.bound(v, 0.0, 1.0);
		if (_fill != null)
		{
			_fill.visible = (progress > 0.002);
			_fill.scale.x = Math.max(0.01, progress);
		}
		return progress;
	}
}

class MiuixInputField extends FlxSpriteGroup
{
	public var input:PsychUIInputText;
	public var text(get, set):String;
	public var onChange:String->String->Void;
	public var onSubmit:Void->Void;
	public var maxLength(get, set):Int;
	public var forceCase(get, set):backend.ui.PsychUIInputText.CaseMode;
	public var passwordMask(get, set):Bool;

	var _bgNormal:FlxSprite;
	var _bgFocused:FlxSprite;
	public var showBackground:Bool = true;
	var _placeholderTxt:FlxText;
	var _w:Int;
	var _h:Int;
	var _cam:FlxCamera;

	public function new(x:Float, y:Float, w:Int, h:Int = 40, initial:String = '', placeholder:String = '', fontSize:Int = 14, ?cam:FlxCamera)
	{
		super(x, y);
		this._w = w;
		this._h = h;
		this._cam = cam;

		_bgNormal = MiuixUI.makeRoundedSprite(0, 0, w, h, MiuixUI.COL_SURFACE, 12, MiuixUI.COL_DIVIDER, 1.2, cam);
		add(_bgNormal);

		_bgFocused = MiuixUI.makeRoundedSprite(0, 0, w, h, MiuixUI.COL_SURFACE, 12, MiuixUI.COL_PRIMARY, 1.8, cam);
		_bgFocused.visible = false;
		add(_bgFocused);

		var textY = Math.max(4, Math.floor((h - fontSize - 6) * 0.5));
		_placeholderTxt = MiuixUI.makeText(12, textY + 1, w - 24, placeholder, fontSize, 0xFF646473, false, LEFT, cam);
		add(_placeholderTxt);

		var inputDpi:Float = MiuixUI.getUiTextDpi();
		input = new PsychUIInputText(10, textY, w - 20, initial, fontSize, inputDpi);
		input.androidHint = placeholder != null ? placeholder : '';
		input.bg.visible = false;
		input.bg.active = false;
		input.behindText.visible = false;
		input.behindText.active = false;
		input.textObj.setFormat(Paths.resolveUiFontForText(initial), Std.int(Math.round(fontSize * inputDpi)), MiuixUI.COL_ON_SURFACE, LEFT, flixel.text.FlxText.FlxTextBorderStyle.NONE, FlxColor.BLACK);
		input.textObj.bold = false;
		input.textObj.antialiasing = true;
		input.caret.color = MiuixUI.COL_PRIMARY;
		input.selection.color = MiuixUI.COL_TERTIARY;
		input.scrollFactor.set();
		input.externalFocusCheck = hitsPointer;
		input.onChange = function(prev, cur)
		{
			if (_placeholderTxt != null) _placeholderTxt.visible = (cur == null || cur.length == 0);
			if (onChange != null) onChange(prev, cur);
		};
		input.onPressEnter = function(_)
		{
			if (onSubmit != null)
				onSubmit();
			else
				PsychUIInputText.focusOn = null;
		};
		if (cam != null)
		{
			input.camera = cam;
			input.cameras = [cam];
		}
		add(input);
		input.text = initial;

		_placeholderTxt.visible = (initial == null || initial.length == 0);
		scrollFactor.set();
		if (cam != null) cameras = [cam];
	}

	public function setTheme(bgColor:Int, borderColor:Int, focusBorderColor:Int, ?placeholderColor:Int = 0xFF64748B, ?textColor:Int = 0xFFF4F7FF)
	{
		if (_bgNormal != null)
			_bgNormal.loadGraphic(MiuixUI.getCachedRoundedGraphic(_w, _h, bgColor, 12, borderColor, 1.2));
		if (_bgFocused != null)
			_bgFocused.loadGraphic(MiuixUI.getCachedRoundedGraphic(_w, _h, bgColor, 12, focusBorderColor, 1.8));
		if (_placeholderTxt != null) _placeholderTxt.color = placeholderColor;
		if (input != null)
		{
			if (input.textObj != null) input.textObj.color = textColor;
			if (input.caret != null) input.caret.color = focusBorderColor;
		}
	}

	function get_text():String return input != null ? input.text : '';
	function set_text(v:String):String
	{
		if (input != null) input.text = v;
		if (_placeholderTxt != null) _placeholderTxt.visible = (v == null || v.length == 0);
		return v;
	}

	function get_maxLength():Int return input != null ? input.maxLength : 0;
	function set_maxLength(v:Int):Int { if (input != null) input.maxLength = v; return v; }

	function get_forceCase():backend.ui.PsychUIInputText.CaseMode return input != null ? input.forceCase : ALL_CASES;
	function set_forceCase(v:backend.ui.PsychUIInputText.CaseMode):backend.ui.PsychUIInputText.CaseMode { if (input != null) input.forceCase = v; return v; }

	function get_passwordMask():Bool return input != null ? input.passwordMask : false;
	function set_passwordMask(v:Bool):Bool { if (input != null) input.passwordMask = v; return v; }

	public function isFocused():Bool
	{
		return PsychUIInputText.focusOn == input;
	}

	public function hitsPointer():Bool
	{
		if (MiuixUI.inputBlocked || !visible || !exists) return false;
		var p = MiuixUI.getPointerPos(_cam != null ? _cam : (cameras != null && cameras.length > 0 ? cameras[0] : null));
		return MiuixUI.pointInRect(p.x, p.y, x, y, _w, _h);
	}

	override function set_visible(Value:Bool):Bool
	{
		var res = super.set_visible(Value);
		if (input != null)
		{
			if (input.bg != null) input.bg.visible = false;
			if (input.behindText != null) input.behindText.visible = false;
		}
		var foc = Value && (PsychUIInputText.focusOn == input);
		if (_bgFocused != null) _bgFocused.visible = showBackground && Value && foc;
		if (_bgNormal != null) _bgNormal.visible = showBackground && Value && !foc;
		if (_placeholderTxt != null) _placeholderTxt.visible = Value && (input == null || input.text.length == 0);
		return res;
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (visible && active)
		{
			GamepadUiCursor.registerWidget(x, y, _w, _h);
			if (GamepadUiCursor.justPressed && hitsPointer() && input != null)
			{
				PsychUIInputText.focusOn = input;
				#if (mobile && !android)
				try { FlxG.stage.window.textInputEnabled = true; } catch (_:Dynamic) {}
				#end
			}
		}
		if (visible)
		{
			var foc = (PsychUIInputText.focusOn == input);
			if (_bgFocused != null) _bgFocused.visible = showBackground && foc;
			if (_bgNormal != null) _bgNormal.visible = showBackground && !foc;
			if (_placeholderTxt != null) _placeholderTxt.visible = (input == null || input.text.length == 0);
		}
	}
}

class HiDpiFlxText extends FlxText
{
	public var hiDpiFactor(default, null):Float = 2.0;

	public function new(x:Float, y:Float, fieldWidth:Float, text:String, size:Int, dpiFactor:Float = 2.0)
	{
		hiDpiFactor = Math.max(1.0, dpiFactor);
		super(x, y, fieldWidth, text, Std.int(Math.round(size * hiDpiFactor)));
		borderColor = FlxColor.BLACK;
		antialiasing = true;
		origin.set(0, 0);
		offset.set(0, 0);
		scale.set(1.0 / hiDpiFactor, 1.0 / hiDpiFactor);
	}

	override function set_fieldWidth(Value:Float):Float
	{
		var f:Float = (hiDpiFactor > 0) ? hiDpiFactor : 1.0;
		return super.set_fieldWidth(Value > 0 ? Value * f : 0);
	}

	override function get_fieldWidth():Float
	{
		var f:Float = (hiDpiFactor > 0) ? hiDpiFactor : 1.0;
		return super.get_fieldWidth() / f;
	}

	override function set_borderStyle(style:flixel.text.FlxText.FlxTextBorderStyle):flixel.text.FlxText.FlxTextBorderStyle
	{
		var res = super.set_borderStyle(style);
		_hasBorderAlpha = (res != flixel.text.FlxText.FlxTextBorderStyle.NONE && borderColor.alphaFloat < 1);
		return res;
	}

	override function set_borderColor(Color:FlxColor):FlxColor
	{
		var res = super.set_borderColor(Color);
		_hasBorderAlpha = (borderStyle != flixel.text.FlxText.FlxTextBorderStyle.NONE && Color.alphaFloat < 1);
		return res;
	}

	override function resetHelpers()
	{
		super.resetHelpers();
		origin.set(0, 0);
		offset.set(0, 0);
	}

	override function regenGraphic()
	{
		if (textField == null) return;
		if (text == null) @:bypassAccessor text = '';
		if (borderStyle == flixel.text.FlxText.FlxTextBorderStyle.NONE)
			_hasBorderAlpha = false;
		if (graphic != null && !Paths.isGraphicValid(graphic))
		{
			try { super.set_graphic(null); } catch (_:Dynamic) {}
			_borderPixels = null;
			_regen = true;
		}
		if (!_regen && graphic != null && Paths.isGraphicValid(graphic))
			return;
		if (_borderPixels != null && (_borderPixels.image == null || _borderPixels.image.buffer == null || _borderPixels.image.buffer.data == null || !_borderPixels.readable))
			_borderPixels = null;
		if (textField.width <= 0 || Math.isNaN(textField.width))
			textField.width = 4;
		else if (textField.width > 4096)
			textField.width = 4096;
		super.regenGraphic();
		origin.set(0, 0);
		offset.set(0, 0);
		width = frameWidth / hiDpiFactor;
		height = frameHeight / hiDpiFactor;
	}

	override public function updateHitbox()
	{
		regenGraphic();
		origin.set(0, 0);
		offset.set(0, 0);
		width = frameWidth / hiDpiFactor;
		height = frameHeight / hiDpiFactor;
	}

	override function get_width():Float
	{
		regenGraphic();
		return frameWidth / hiDpiFactor;
	}

	override function get_height():Float
	{
		regenGraphic();
		return frameHeight / hiDpiFactor;
	}
}
