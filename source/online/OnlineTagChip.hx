package online;

import flixel.FlxCamera;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.group.FlxGroup;
import flixel.group.FlxSpriteGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import openfl.display.BitmapData;
import openfl.display.CapsStyle;
import openfl.display.JointStyle;
import openfl.display.LineScaleMode;
import openfl.display.Shape;
import openfl.geom.Matrix;

using StringTools;

typedef OnlineTagIconOp =
{
	var t:String;
	@:optional var c:String;
	@:optional var f:Null<Bool>;
	@:optional var w:Null<Float>;
	@:optional var x:Null<Float>;
	@:optional var y:Null<Float>;
	@:optional var rw:Null<Float>;
	@:optional var rh:Null<Float>;
	@:optional var r:Null<Float>;
	@:optional var pts:Array<Float>;
	@:optional var d:String;
}

typedef OnlineTagData =
{
	@:optional var id:String;
	var text:String;
	@:optional var bg:String;
	@:optional var border:String;
	@:optional var color:String;
	@:optional var icon:Array<OnlineTagIconOp>;
}

/**
 * Lightweight renderer for optional server-provided profile/member label chips
 * with small 24x24 vector icons drawn programmatically via OpenFL Graphics.
 */
class OnlineTagChip
{
	public static inline final MAX_TAGS:Int = 3;
	public static inline final MAX_TEXT_LEN:Int = 16;
	static inline final MAX_OPS:Int = 24;
	static inline final MAX_PTS:Int = 32;
	static inline final MAX_PATH_CMDS:Int = 64;
	static inline final MAX_CACHE_ENTRIES:Int = 48;

	static var _iconCache:Map<String, BitmapData> = new Map();
	static var _iconOrder:Array<String> = [];

	public static function signature(raw:Dynamic):String
	{
		var list = parseTags(raw);
		if (list.length == 0) return '';
		var sb = new StringBuf();
		for (item in list)
		{
			sb.add(item.id != null ? item.id : '');
			sb.add('|');
			sb.add(item.text);
			sb.add('|');
			sb.add(item.bg != null ? item.bg : '');
			sb.add('|');
			sb.add(item.border != null ? item.border : '');
			sb.add('|');
			sb.add(item.color != null ? item.color : '');
			sb.add('|');
			sb.add(item.icon != null ? Std.string(item.icon.length) : '0');
			if (item.icon != null && item.icon.length > 0)
			{
				for (op in item.icon)
				{
					sb.add(op.t);
					if (op.c != null) sb.add(op.c);
					if (op.d != null) sb.add(op.d);
				}
			}
			sb.add(';');
		}
		return sb.toString();
	}

	public static function parseTags(raw:Dynamic):Array<OnlineTagData>
	{
		var out:Array<OnlineTagData> = [];
		if (raw == null || !Std.isOfType(raw, Array)) return out;
		var arr:Array<Dynamic> = cast raw;
		for (entry in arr)
		{
			if (out.length >= MAX_TAGS) break;
			if (entry == null) continue;
			var rawText:Dynamic = Reflect.field(entry, 'text');
			if (rawText == null) continue;
			var label:String = Std.string(rawText).replace('\r', '').replace('\n', ' ').trim();
			if (label.length == 0) continue;
			if (label.length > MAX_TEXT_LEN) label = label.substr(0, MAX_TEXT_LEN);

			var rawOps:Dynamic = Reflect.field(entry, 'icon');
			var ops:Array<OnlineTagIconOp> = null;
			if (rawOps != null && Std.isOfType(rawOps, Array))
			{
				ops = [];
				var srcOps:Array<Dynamic> = cast rawOps;
				for (opRaw in srcOps)
				{
					if (ops.length >= MAX_OPS) break;
					var parsed = parseOp(opRaw);
					if (parsed != null) ops.push(parsed);
				}
				if (ops.length == 0) ops = null;
			}

			var idVal:Dynamic = Reflect.field(entry, 'id');
			var bgVal:Dynamic = Reflect.field(entry, 'bg');
			var brVal:Dynamic = Reflect.field(entry, 'border');
			var colVal:Dynamic = Reflect.field(entry, 'color');
			out.push({
				id: idVal != null ? Std.string(idVal).trim() : null,
				text: label,
				bg: bgVal != null ? Std.string(bgVal).trim() : null,
				border: brVal != null ? Std.string(brVal).trim() : null,
				color: colVal != null ? Std.string(colVal).trim() : null,
				icon: ops
			});
		}
		return out;
	}

	static function parseOp(raw:Dynamic):OnlineTagIconOp
	{
		if (raw == null) return null;
		var rawT:Dynamic = Reflect.field(raw, 't');
		if (rawT == null) return null;
		var kind = Std.string(rawT).trim().toLowerCase();
		if (kind != 'circle' && kind != 'rect' && kind != 'rrect' && kind != 'poly' && kind != 'line' && kind != 'path')
			return null;

		var op:OnlineTagIconOp = {t: kind};
		var cRaw:Dynamic = Reflect.field(raw, 'c');
		if (cRaw != null) op.c = Std.string(cRaw).trim();
		var fRaw:Dynamic = Reflect.field(raw, 'f');
		if (fRaw != null) op.f = (fRaw == true || Std.string(fRaw) == 'true');
		var wRaw:Dynamic = Reflect.field(raw, 'w');
		if (wRaw != null) op.w = clampCoord(Std.parseFloat(Std.string(wRaw)), 0.25, 8.0, 2.0);
		var xRaw:Dynamic = Reflect.field(raw, 'x');
		if (xRaw != null) op.x = clampCoord(Std.parseFloat(Std.string(xRaw)), -4.0, 28.0, 0.0);
		var yRaw:Dynamic = Reflect.field(raw, 'y');
		if (yRaw != null) op.y = clampCoord(Std.parseFloat(Std.string(yRaw)), -4.0, 28.0, 0.0);
		var rwRaw:Dynamic = Reflect.field(raw, 'rw');
		if (rwRaw != null) op.rw = clampCoord(Std.parseFloat(Std.string(rwRaw)), 0.0, 28.0, 0.0);
		var rhRaw:Dynamic = Reflect.field(raw, 'rh');
		if (rhRaw != null) op.rh = clampCoord(Std.parseFloat(Std.string(rhRaw)), 0.0, 28.0, 0.0);
		var rRaw:Dynamic = Reflect.field(raw, 'r');
		if (rRaw != null) op.r = clampCoord(Std.parseFloat(Std.string(rRaw)), 0.0, 14.0, 0.0);
		var dRaw:Dynamic = Reflect.field(raw, 'd');
		if (dRaw != null)
		{
			var ds = Std.string(dRaw).trim();
			if (ds.length > 0 && ds.length <= 512) op.d = ds;
		}
		var ptsRaw:Dynamic = Reflect.field(raw, 'pts');
		if (ptsRaw != null && Std.isOfType(ptsRaw, Array))
		{
			var ptsArr:Array<Dynamic> = cast ptsRaw;
			var pts:Array<Float> = [];
			for (v in ptsArr)
			{
				if (pts.length >= MAX_PTS * 2) break;
				var n = Std.parseFloat(Std.string(v));
				if (Math.isFinite(n)) pts.push(clampCoord(n, -4.0, 28.0, 0.0));
			}
			if (pts.length >= 4) op.pts = pts;
		}
		return op;
	}

	static inline function clampCoord(v:Float, lo:Float, hi:Float, fallback:Float):Float
	{
		if (!Math.isFinite(v)) return fallback;
		return v < lo ? lo : (v > hi ? hi : v);
	}

	static function parseColorInt(raw:String, fallback:Int):Int
	{
		if (raw == null || raw.length == 0) return fallback;
		var s = raw.trim();
		if (s.startsWith('#'))
		{
			var hex = s.substr(1);
			if (hex.length == 6)
			{
				var parsed = Std.parseInt('0xFF' + hex);
				if (parsed != null) return parsed;
			}
			else if (hex.length == 8)
			{
				var parsed = Std.parseInt('0x' + hex);
				if (parsed != null) return parsed;
			}
		}
		var flxCol:Null<FlxColor> = FlxColor.fromString(s);
		return flxCol != null ? cast flxCol : fallback;
	}

	static inline function alphaOf(col:Int):Float
	{
		return ((col >>> 24) & 0xFF) / 255.0;
	}

	static inline function rgbOf(col:Int):Int
	{
		return col & 0xFFFFFF;
	}

	static function getIconBitmap(ops:Array<OnlineTagIconOp>, sizePx:Int, defaultColor:Int):BitmapData
	{
		if (ops == null || ops.length == 0 || sizePx <= 0) return null;
		var keySb = new StringBuf();
		keySb.add(sizePx);
		keySb.add('|');
		keySb.add(StringTools.hex(defaultColor, 8));
		keySb.add('|');
		for (op in ops)
		{
			keySb.add(op.t);
			keySb.add(':');
			if (op.c != null) keySb.add(op.c);
			if (op.f != null) keySb.add(op.f ? '1' : '0');
			if (op.w != null) keySb.add(op.w);
			if (op.x != null) keySb.add(op.x);
			if (op.y != null) keySb.add(op.y);
			if (op.rw != null) keySb.add(op.rw);
			if (op.rh != null) keySb.add(op.rh);
			if (op.r != null) keySb.add(op.r);
			if (op.d != null) keySb.add(op.d);
			if (op.pts != null) keySb.add(op.pts.join(','));
			keySb.add(';');
		}
		var key = keySb.toString();
		var cached = _iconCache.get(key);
		if (cached != null) return cached;

		var ss = 3;
		var drawSize = sizePx * ss;
		var shape = new Shape();
		var g = shape.graphics;
		for (op in ops)
		{
			var col = parseColorInt(op.c, defaultColor);
			var colRgb = rgbOf(col);
			var colA = alphaOf(col);
			var isFill = (op.t == 'line') ? false : (op.f != null ? op.f : true);
			var strokeW = (op.w != null ? op.w : 2.0);
			if (isFill)
			{
				g.lineStyle();
				g.beginFill(colRgb, colA);
			}
			else
			{
				g.lineStyle(strokeW, colRgb, colA, false, LineScaleMode.NORMAL, CapsStyle.ROUND, JointStyle.ROUND);
			}

			switch (op.t)
			{
				case 'circle':
					var cx = op.x != null ? op.x : 12.0;
					var cy = op.y != null ? op.y : 12.0;
					var cr = op.r != null ? op.r : 8.0;
					g.drawCircle(cx, cy, cr);
				case 'rect':
					var rx = op.x != null ? op.x : 2.0;
					var ry = op.y != null ? op.y : 2.0;
					var rw = op.rw != null ? op.rw : 20.0;
					var rh = op.rh != null ? op.rh : 20.0;
					g.drawRect(rx, ry, rw, rh);
				case 'rrect':
					var rx = op.x != null ? op.x : 2.0;
					var ry = op.y != null ? op.y : 4.0;
					var rw = op.rw != null ? op.rw : 20.0;
					var rh = op.rh != null ? op.rh : 16.0;
					var rr = (op.r != null ? op.r : 4.0) * 2.0;
					g.drawRoundRect(rx, ry, rw, rh, rr, rr);
				case 'poly':
					if (op.pts != null && op.pts.length >= 6)
					{
						g.moveTo(op.pts[0], op.pts[1]);
						var pi = 2;
						while (pi + 1 < op.pts.length)
						{
							g.lineTo(op.pts[pi], op.pts[pi + 1]);
							pi += 2;
						}
						g.lineTo(op.pts[0], op.pts[1]);
					}
				case 'line':
					if (op.pts != null && op.pts.length >= 4)
					{
						g.moveTo(op.pts[0], op.pts[1]);
						var li = 2;
						while (li + 1 < op.pts.length)
						{
							g.lineTo(op.pts[li], op.pts[li + 1]);
							li += 2;
						}
					}
				case 'path':
					if (op.d != null && op.d.length > 0)
						drawSimplePath(g, op.d);
				default:
			}
			if (isFill) g.endFill();
		}

		var hi = new BitmapData(drawSize, drawSize, true, 0x00000000);
		var mHi = new Matrix();
		var sc = drawSize / 24.0;
		mHi.scale(sc, sc);
		hi.draw(shape, mHi, null, null, null, true);

		var out = new BitmapData(sizePx, sizePx, true, 0x00000000);
		var mDown = new Matrix();
		mDown.scale(1.0 / ss, 1.0 / ss);
		out.draw(hi, mDown, null, null, null, true);
		hi.dispose();

		if (_iconOrder.length >= MAX_CACHE_ENTRIES)
		{
			var oldest = _iconOrder.shift();
			if (oldest != null)
			{
				var oldBmp = _iconCache.get(oldest);
				if (oldBmp != null) oldBmp.dispose();
				_iconCache.remove(oldest);
			}
		}
		_iconCache.set(key, out);
		_iconOrder.push(key);
		return out;
	}

	static function drawSimplePath(g:openfl.display.Graphics, d:String):Void
	{
		var tokRe = ~/[MmLlHhVvQqCcZz]|-?\d*\.?\d+(?:[eE][-+]?\d+)?/g;
		var toks:Array<String> = [];
		var pos = 0;
		while (pos < d.length && tokRe.matchSub(d, pos))
		{
			var mp = tokRe.matchedPos();
			toks.push(tokRe.matched(0));
			pos = mp.pos + mp.len;
			if (toks.length > MAX_PATH_CMDS * 7) break;
		}
		var i = 0;
		var cmd = '';
		var cmds = 0;
		var cx = 0.0;
		var cy = 0.0;
		var sx = 0.0;
		var sy = 0.0;
		inline function hasNum():Bool
		{
			if (i >= toks.length) return false;
			var ch = toks[i].charCodeAt(0);
			return (ch >= 48 && ch <= 57) || ch == 45 || ch == 46;
		}
		inline function nextNum():Float
		{
			if (i >= toks.length) return 0.0;
			var n = Std.parseFloat(toks[i++]);
			return clampCoord(n, -8.0, 32.0, 0.0);
		}

		while (i < toks.length && cmds < MAX_PATH_CMDS)
		{
			if (!hasNum())
			{
				cmd = toks[i++];
				if (cmd == 'Z' || cmd == 'z')
				{
					g.lineTo(sx, sy);
					cx = sx;
					cy = sy;
					cmds++;
					continue;
				}
			}
			cmds++;
			switch (cmd)
			{
				case 'M':
					cx = nextNum(); cy = nextNum();
					sx = cx; sy = cy;
					g.moveTo(cx, cy);
					cmd = 'L';
				case 'm':
					cx += nextNum(); cy += nextNum();
					sx = cx; sy = cy;
					g.moveTo(cx, cy);
					cmd = 'l';
				case 'L':
					cx = nextNum(); cy = nextNum();
					g.lineTo(cx, cy);
				case 'l':
					cx += nextNum(); cy += nextNum();
					g.lineTo(cx, cy);
				case 'H':
					cx = nextNum();
					g.lineTo(cx, cy);
				case 'h':
					cx += nextNum();
					g.lineTo(cx, cy);
				case 'V':
					cy = nextNum();
					g.lineTo(cx, cy);
				case 'v':
					cy += nextNum();
					g.lineTo(cx, cy);
				case 'Q':
					var qx = nextNum(); var qy = nextNum();
					cx = nextNum(); cy = nextNum();
					g.curveTo(qx, qy, cx, cy);
				case 'q':
					var qx = cx + nextNum(); var qy = cy + nextNum();
					cx += nextNum(); cy += nextNum();
					g.curveTo(qx, qy, cx, cy);
				case 'C':
					var c1x = nextNum(); var c1y = nextNum();
					var c2x = nextNum(); var c2y = nextNum();
					cx = nextNum(); cy = nextNum();
					g.cubicCurveTo(c1x, c1y, c2x, c2y, cx, cy);
				case 'c':
					var c1x = cx + nextNum(); var c1y = cy + nextNum();
					var c2x = cx + nextNum(); var c2y = cy + nextNum();
					cx += nextNum(); cy += nextNum();
					g.cubicCurveTo(c1x, c1y, c2x, c2y, cx, cy);
				default:
					i++;
			}
		}
	}

	public static function renderChipBitmap(tag:OnlineTagData, heightPx:Int = 20, fontSize:Int = 10):BitmapData
	{
		if (tag == null || tag.text == null || tag.text.trim().length == 0) return null;
		var bgCol = parseColorInt(tag.bg, 0x383B82F6);
		var brCol = parseColorInt(tag.border, 0x993B82F6);
		var txCol = parseColorInt(tag.color, 0xFFE2EEFF);

		var t = new FlxText(0, 0, 0, tag.text, fontSize);
		t.setFormat(Paths.font('loadScreenBold.ttf'), fontSize, txCol, LEFT);
		t.antialiasing = true;
		t.wordWrap = false;
		t.autoSize = true;
		t.drawFrame(true);

		var txW:Float = (t.textField != null && t.textField.textWidth > 0)
			? Math.ceil(t.textField.textWidth)
			: Math.ceil(tag.text.length * fontSize * 0.62);
		var txH:Float = (t.textField != null && t.textField.textHeight > 0)
			? Math.ceil(t.textField.textHeight)
			: (fontSize + 4);

		var iconPx:Int = (tag.icon != null && tag.icon.length > 0) ? Std.int(Math.max(10, heightPx - 6)) : 0;
		var iconBmp:BitmapData = (iconPx > 0) ? getIconBitmap(tag.icon, iconPx, txCol) : null;
		var padX:Int = 7;
		var iconGap:Int = (iconBmp != null) ? 4 : 0;
		var chipW:Int = Std.int(Math.max(heightPx + 10, padX + (iconBmp != null ? iconPx + iconGap : 0) + txW + padX));

		var bmp = new BitmapData(chipW, heightPx, true, 0x00000000);
		var pill = new Shape();
		var g = pill.graphics;
		var rad = heightPx;
		g.lineStyle(1.1, rgbOf(brCol), alphaOf(brCol), false, LineScaleMode.NORMAL, CapsStyle.ROUND, JointStyle.ROUND);
		g.beginFill(rgbOf(bgCol), alphaOf(bgCol));
		g.drawRoundRect(0.6, 0.6, chipW - 1.2, heightPx - 1.2, rad, rad);
		g.endFill();
		bmp.draw(pill, null, null, null, null, true);

		var curX:Float = padX;
		if (iconBmp != null)
		{
			var iy = Math.round((heightPx - iconPx) * 0.5);
			bmp.draw(iconBmp, new Matrix(1, 0, 0, 1, curX, iy), null, null, null, true);
			curX += iconPx + iconGap;
		}
		if (t.pixels != null)
		{
			var ty = Math.round((heightPx - txH) * 0.5) - 1;
			bmp.draw(t.pixels, new Matrix(1, 0, 0, 1, curX - 1, ty), null, null, null, true);
		}
		t.destroy();
		return bmp;
	}

	public static function drawRowIntoBitmap(dst:BitmapData, raw:Dynamic, startX:Float, y:Float, maxRightX:Float, heightPx:Int = 20, fontSize:Int = 10, gap:Int = 5):Float
	{
		if (dst == null) return 0;
		var list = parseTags(raw);
		if (list.length == 0) return 0;
		var curX = startX;
		for (item in list)
		{
			var chip = renderChipBitmap(item, heightPx, fontSize);
			if (chip == null) continue;
			if (curX + chip.width > maxRightX)
			{
				chip.dispose();
				break;
			}
			dst.draw(chip, new Matrix(1, 0, 0, 1, Math.round(curX), Math.round(y)), null, null, null, true);
			curX += chip.width + gap;
			chip.dispose();
		}
		return curX - startX;
	}

	public static function renderRowToSpriteGroup(grp:FlxSpriteGroup, raw:Dynamic, startX:Float, y:Float, maxRightX:Float, heightPx:Int = 20, fontSize:Int = 10, gap:Int = 5, ?cam:FlxCamera = null):Float
	{
		if (grp == null) return 0;
		return renderRowWith(function(s:FlxSprite) grp.add(s), raw, startX, y, maxRightX, heightPx, fontSize, gap, cam);
	}

	public static function renderRowToGroup(grp:FlxGroup, raw:Dynamic, startX:Float, y:Float, maxRightX:Float, heightPx:Int = 20, fontSize:Int = 10, gap:Int = 5, ?cam:FlxCamera = null):Float
	{
		if (grp == null) return 0;
		return renderRowWith(function(s:FlxSprite) grp.add(s), raw, startX, y, maxRightX, heightPx, fontSize, gap, cam);
	}

	static function renderRowWith(addFn:FlxSprite->Void, raw:Dynamic, startX:Float, y:Float, maxRightX:Float, heightPx:Int, fontSize:Int, gap:Int, ?cam:FlxCamera = null):Float
	{
		if (addFn == null) return 0;
		var list = parseTags(raw);
		if (list.length == 0) return 0;
		var curX = startX;
		for (item in list)
		{
			var chip = renderChipBitmap(item, heightPx, fontSize);
			if (chip == null) continue;
			if (curX + chip.width > maxRightX)
			{
				chip.dispose();
				break;
			}
			var spr = new FlxSprite(Math.round(curX), Math.round(y));
			var gfx = FlxGraphic.fromBitmapData(chip, false, '__uli_tc_${Std.random(9999999)}_${chip.width}x${chip.height}', false);
			if (Paths.isGraphicValid(gfx))
				spr.loadGraphic(gfx);
			else
				spr.loadGraphic(chip, false, 0, 0, true);
			spr.antialiasing = true;
			spr.active = false;
			spr.scrollFactor.set();
			if (cam != null) spr.cameras = [cam];
			addFn(spr);
			curX += chip.width + gap;
		}
		return curX - startX;
	}
}
