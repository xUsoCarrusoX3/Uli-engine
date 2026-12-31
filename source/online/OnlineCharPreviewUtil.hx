package online;

import backend.Mods;
import backend.Paths;
import backend.VSliceModCompat;
import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.graphics.frames.FlxFrame.FlxFrameAngle;
import haxe.xml.Access;
import objects.Character;
import lime.graphics.Image;
import openfl.display.BitmapData;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

using StringTools;

typedef CharVisualBounds =
{
	var left:Float;
	var top:Float;
	var right:Float;
	var bottom:Float;
	var width:Float;
	var height:Float;
	var footCenterX:Float;
	var footWidth:Float;
	var footContactY:Float;
}

typedef GroundedCharResult =
{
	var heightScale:Float;
	var baseOffX:Float;
	var baseOffY:Float;
	var idleRawX:Float;
	var idleRawY:Float;
	var bounds:CharVisualBounds;
}

typedef SkinSourceInfo =
{
	var kind:String; // 'psych' | 'vslice' | 'codename' | 'vanilla'
	var rootDir:String;
	var modFolder:String;
	var defPath:String;
	var actualId:String;
}

class OnlineCharPreviewUtil
{
	static var _silhouetteGfx:FlxGraphic = null;
	static var _spinnerGfx:FlxGraphic = null;

	public static function getRoomOptModeTag():String
	{
		if (!OnlineManager.connected || OnlineManager.room == null) return '';
		if (OnlineManager.room.streamOptimized != true) return '';
		return OnlineManager.isStreamOptExtreme() ? 'ext' : 'lite';
	}

	public static function hasDirectionalSingAnims(kind:String, rawText:String):Bool
	{
		if (rawText == null || rawText.length == 0) return false;
		var hasL = false;
		var hasD = false;
		var hasU = false;
		var hasR = false;
		var sigs:Map<String, Bool> = new Map();
		var distinctCount = 0;

		inline function recordDir(rawName:String, rawPref:String, rawIdx:String)
		{
			if (rawName == null) return;
			var k = rawName.trim().toLowerCase().replace('_', '').replace('-', '').replace(' ', '');
			var isDir = false;
			if (k == 'singleft') { hasL = true; isDir = true; }
			else if (k == 'singdown') { hasD = true; isDir = true; }
			else if (k == 'singup') { hasU = true; isDir = true; }
			else if (k == 'singright') { hasR = true; isDir = true; }
			if (isDir)
			{
				var sig:String = ((rawPref != null) ? rawPref.trim().toLowerCase() : '') + '#' + ((rawIdx != null) ? rawIdx.trim() : '');
				if (sig == '#') sig = k; // atlas/symbol entries without explicit prefix
				if (!sigs.exists(sig))
				{
					sigs.set(sig, true);
					distinctCount++;
				}
			}
		}

		try
		{
			if (kind == 'codename')
			{
				var tagRe = ~/<anim\b([^>]*)\/?>/gi;
				var nameRe = ~/\bname\s*=\s*["']([^"']+)["']/i;
				var prefRe = ~/\banim\s*=\s*["']([^"']*)["']/i;
				var idxRe = ~/\bindices\s*=\s*["']([^"']*)["']/i;
				var rest:String = rawText;
				while (tagRe.match(rest))
				{
					var attrs:String = tagRe.matched(1);
					var nm:String = nameRe.match(attrs) ? nameRe.matched(1) : null;
					var pr:String = prefRe.match(attrs) ? prefRe.matched(1) : '';
					var ix:String = idxRe.match(attrs) ? idxRe.matched(1) : '';
					if (nm != null) recordDir(nm, pr, ix);
					rest = tagRe.matchedRight();
				}
			}
			else
			{
				var clean:String = backend.CoolUtil.stripBom(rawText);
				var obj:Dynamic = haxe.Json.parse(clean);
				if (obj == null || !Std.isOfType(obj.animations, Array)) return false;
				var arr:Array<Dynamic> = cast obj.animations;
				for (a in arr)
				{
					if (a == null) continue;
					var isVs:Bool = (kind == 'vslice') || (a.anim == null && a.prefix != null);
					var nm:String = isVs ? (a.name != null ? Std.string(a.name) : null) : (a.anim != null ? Std.string(a.anim) : null);
					var pr:String = isVs
						? (a.prefix != null ? Std.string(a.prefix) : '')
						: (a.name != null ? Std.string(a.name) : '');
					var rawInd:Dynamic = isVs ? a.frameIndices : a.indices;
					var ix:String = (rawInd != null && Std.isOfType(rawInd, Array)) ? (cast rawInd : Array<Dynamic>).join(',') : '';
					recordDir(nm, pr, ix);
				}
			}
		}
		catch (_:Dynamic)
		{
			return false;
		}
		return hasL && hasD && hasU && hasR && distinctCount >= 2;
	}

	public static function getLoadingSilhouetteGraphic():FlxGraphic
	{
		if (_silhouetteGfx != null && !_silhouetteGfx.isDestroyed) return _silhouetteGfx;
		var realSil:FlxGraphic = @:privateAccess online.OnlineUiKit.OnlineCharPlaceholder.getSilhouetteGraphic();
		if (realSil != null && !realSil.isDestroyed)
		{
			_silhouetteGfx = realSil;
			return _silhouetteGfx;
		}
		var fallback = FlxGraphic.fromBitmapData(new BitmapData(1, 1, true, 0x00000000), false, '__online_char_loading_silhouette_empty', false);
		if (fallback != null) { fallback.persist = true; fallback.destroyOnNoUse = false; }
		_silhouetteGfx = fallback;
		return _silhouetteGfx;
	}

	public static function getLoadingSpinnerGraphic():FlxGraphic
	{
		if (_spinnerGfx != null && !_spinnerGfx.isDestroyed) return _spinnerGfx;
		var sz = 64;
		var cx = sz * 0.5;
		var cy = sz * 0.5;
		var r = 21.0;
		var shp = new openfl.display.Shape();
		var g = shp.graphics;
		g.lineStyle(8, 0xAA060A14, 1.0);
		g.drawCircle(cx, cy, r);
		g.lineStyle(4.5, 0x55334155, 1.0);
		g.drawCircle(cx, cy, r);
		// bold cyan active arc (260 degrees)
		inline function strokeArc(thickness:Float, col:Int, alpha:Float)
		{
			g.lineStyle(thickness, col, alpha, false, openfl.display.LineScaleMode.NORMAL, openfl.display.CapsStyle.ROUND);
			var steps = 28;
			var startA = -Math.PI * 0.5;
			var sweepA = Math.PI * 1.38;
			for (i in 0...steps + 1)
			{
				var a:Float = startA + (sweepA * i / steps);
				var px:Float = cx + Math.cos(a) * r;
				var py:Float = cy + Math.sin(a) * r;
				if (i == 0) g.moveTo(px, py) else g.lineTo(px, py);
			}
		}
		strokeArc(8.5, 0xFF060A14, 1.0);
		strokeArc(5.0, 0xFF38BDF8, 1.0);

		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		bmp.draw(shp, null, null, null, null, true);
		var gfx = FlxGraphic.fromBitmapData(bmp, false, '__online_char_loading_spinner', false);
		if (gfx != null) { gfx.persist = true; gfx.destroyOnNoUse = false; }
		_spinnerGfx = gfx;
		return gfx;
	}

	public static function measureVisualBounds(ch:Character):CharVisualBounds
	{
		if (ch == null)
			return {left: 0, top: 0, right: 1, bottom: 1, width: 1, height: 1, footCenterX: 0.5, footWidth: 1, footContactY: 1};

		var sx = Math.abs(ch.scale.x);
		var sy = Math.abs(ch.scale.y);
		if (sx <= 0.0001) sx = 1.0;
		if (sy <= 0.0001) sy = 1.0;

		#if flxanimate
		var atlasBounds:flixel.math.FlxRect = null;
		var tempAtlasBounds:flixel.math.FlxRect = null;
		if (ch.isAnimateAtlas && ch.atlas != null)
		{
			if (!ch.isVSliceChar)
			{
				// Psych Animate Atlases store the all-frames union in vsliceAtlasBounds (used for fixedFlipWidth),
				// so measure the active pose frame here to prevent extreme sing/miss frames from sinking floors/skins.
				var curF:Int = (ch.atlas.anim != null) ? ch.atlas.anim.curFrame : 0;
				var curComputed = ch.atlas.computeAnimateBounds(curF);
				if (curComputed != null && curComputed.width > 1 && curComputed.height > 1)
				{
					tempAtlasBounds = curComputed;
					atlasBounds = curComputed;
				}
				else if (curComputed != null)
				{
					curComputed.put();
				}
			}
			if (atlasBounds == null && (ch.vsliceAtlasBounds == null || ch.vsliceAtlasBounds.width <= 1 || ch.vsliceAtlasBounds.height <= 1))
			{
				var curF2:Int = (ch.atlas.anim != null) ? ch.atlas.anim.curFrame : 0;
				var computed = ch.atlas.computeAnimateBounds(curF2);
				if (computed != null && computed.width > 1 && computed.height > 1)
					ch.vsliceAtlasBounds = computed;
				else if (computed != null)
					computed.put();
			}
			if (atlasBounds == null && ch.vsliceAtlasBounds != null && ch.vsliceAtlasBounds.width > 1 && ch.vsliceAtlasBounds.height > 1)
				atlasBounds = ch.vsliceAtlasBounds;
		}
		if (ch.isAnimateAtlas && atlasBounds != null && atlasBounds.width > 1 && atlasBounds.height > 1)
		{
			var b = atlasBounds;
			var u0:Float = b.x;
			var u1:Float = b.x + b.width;
			var v0:Float = b.y;
			var v1:Float = b.y + b.height;
			if (tempAtlasBounds != null)
			{
				tempAtlasBounds.put();
				tempAtlasBounds = null;
			}

			// Character.draw only copies ch.flipX
			if (ch.atlas != null && (ch.flipX || ch.atlas.flipX))
			{
				var fw:Float = (ch.atlas.fixedFlipWidth > 0)
					? ch.atlas.fixedFlipWidth
					: ((ch.atlas.width > 0) ? ch.atlas.width : (b.x + b.width));
				if (fw > 0)
				{
					var n0 = fw - u1;
					var n1 = fw - u0;
					u0 = n0;
					u1 = n1;
				}
			}

			// Character.copyAtlasValuesTo always forces target.origin.set(0, 0) for FlxAnimate characters
			var ox = 0.0;
			var oy = 0.0;
			var effOffX:Float = ch.offset.x;
			var effOffY:Float = ch.offset.y;
			if (ch.isVSliceChar && ch.atlas != null && ch.activeSecondaryAtlas == null)
			{
				var activeB = ch.getActiveVSliceAtlasBounds();
				if (activeB != null && (activeB.width > 0 || activeB.height > 0))
				{
					effOffX -= (ch.flipX ? -activeB.x : activeB.x) * sx;
					effOffY -= (ch.flipY ? -activeB.y : activeB.y) * sy;
				}
			}
			var vsShift = ch.getVSliceScreenShift();
			var left:Float = -effOffX - vsShift.x + ox + (u0 - ox) * sx;
			var right:Float = -effOffX - vsShift.x + ox + (u1 - ox) * sx;
			var top:Float = -effOffY - vsShift.y + oy + (v0 - oy) * sy;
			var bottom:Float = -effOffY - vsShift.y + oy + (v1 - oy) * sy;
			if (right < left) { var t = left; left = right; right = t; }
			if (bottom < top) { var t = top; top = bottom; bottom = t; }
			return {
				left: left,
				top: top,
				right: right,
				bottom: bottom,
				width: Math.max(1.0, right - left),
				height: Math.max(1.0, bottom - top),
				footCenterX: (left + right) * 0.5,
				footWidth: Math.max(1.0, right - left),
				footContactY: bottom
			};
		}
		#end

		var fr = ch.frame;
		if (fr != null && fr.frame != null && fr.frame.width > 0 && fr.frame.height > 0)
		{
			var fx = Std.int(Math.floor(fr.frame.x));
			var fy = Std.int(Math.floor(fr.frame.y));
			var fw = Std.int(Math.ceil(fr.frame.width));
			var fh = Std.int(Math.ceil(fr.frame.height));

			var minDx:Float = 0;
			var minDy:Float = 0;
			var maxDx:Float = fw;
			var maxDy:Float = fh;
			var footMinDx:Float = 0;
			var footMaxDx:Float = fw;
			var footContactDy:Float = fh;
			var hasFootSample:Bool = false;

			var bmp:BitmapData = (fr.parent != null) ? fr.parent.bitmap : null;
			if (bmp != null && bmp.width > 0 && bmp.height > 0 && bmp.image != null && bmp.image.buffer != null && bmp.image.buffer.data != null && bmp.image.data != null && bmp.image.width > 0 && bmp.image.height > 0)
			{
				try
				{
					var maxBmpW = Std.int(Math.min(bmp.width, bmp.image.width));
					var maxBmpH = Std.int(Math.min(bmp.height, bmp.image.height));
					var x0 = Std.int(Math.max(0, Math.min(maxBmpW, fx)));
					var y0 = Std.int(Math.max(0, Math.min(maxBmpH, fy)));
					var x1 = Std.int(Math.max(x0, Math.min(maxBmpW, fx + fw)));
					var y1 = Std.int(Math.max(y0, Math.min(maxBmpH, fy + fh)));
					var step = Std.int(Math.max(1, Math.min(4, Math.floor(Math.min(fw, fh) / 56))));

					var found = false;
					var pMinX:Int = x1;
					var pMinY:Int = y1;
					var pMaxX:Int = x0;
					var pMaxY:Int = y0;

					var py:Int = y0;
					while (py < y1)
					{
						var px:Int = x0;
						while (px < x1)
						{
							var alpha:Int = (bmp.getPixel32(px, py) >>> 24) & 0xFF;
							if (alpha > 18)
							{
								if (!found)
								{
									found = true;
									pMinX = pMaxX = px;
									pMinY = pMaxY = py;
								}
								else
								{
									if (px < pMinX) pMinX = px;
									if (px > pMaxX) pMaxX = px;
									if (py < pMinY) pMinY = py;
									if (py > pMaxY) pMaxY = py;
								}
							}
							px += step;
						}
						py += step;
					}

					if (found)
					{
						minDx = pMinX - fx;
						minDy = pMinY - fy;
						maxDx = Math.min(fw, (pMaxX - fx) + step);
						maxDy = Math.min(fh, (pMaxY - fy) + step);

						// Measure bottom 15% foot-contact zone in visual orientation so weapons/capes never drag shadows sideways
						if (fr.angle == FlxFrameAngle.ANGLE_90)
						{
							var bandW:Int = Std.int(Math.max(step * 2, Math.round((pMaxX - pMinX) * 0.15)));
							var fMinY2:Int = y1;
							var fMaxY2:Int = y0;
							var sumEnd:Float = 0;
							var cntEnd:Int = 0;
							var fyIt:Int = pMinY;
							while (fyIt <= pMaxY)
							{
								var rowMaxX:Int = -1;
								var fxIt:Int = Std.int(Math.max(pMinX, pMaxX - bandW));
								while (fxIt <= pMaxX)
								{
									if (((bmp.getPixel32(fxIt, fyIt) >>> 24) & 0xFF) > 18)
										rowMaxX = fxIt;
									fxIt += step;
								}
								if (rowMaxX >= 0)
								{
									if (fyIt < fMinY2) fMinY2 = fyIt;
									if (fyIt > fMaxY2) fMaxY2 = fyIt;
									sumEnd += (rowMaxX - fx) + step * 0.5;
									cntEnd++;
								}
								fyIt += step;
							}
							if (cntEnd > 0 && fMaxY2 >= fMinY2)
							{
								footMinDx = fMinY2 - fy;
								footMaxDx = Math.min(fh, (fMaxY2 - fy) + step);
								footContactDy = Math.min(fw, sumEnd / cntEnd);
								hasFootSample = true;
							}
						}
						else if (fr.angle == FlxFrameAngle.ANGLE_270 || fr.angle == FlxFrameAngle.ANGLE_NEG_90)
						{
							var bandW:Int = Std.int(Math.max(step * 2, Math.round((pMaxX - pMinX) * 0.15)));
							var fMinY2:Int = y1;
							var fMaxY2:Int = y0;
							var sumStart:Float = 0;
							var cntStart:Int = 0;
							var fyIt:Int = pMinY;
							while (fyIt <= pMaxY)
							{
								var rowMinX:Int = -1;
								var fxEnd:Int = Std.int(Math.min(pMaxX, pMinX + bandW));
								var fxIt:Int = pMinX;
								while (fxIt <= fxEnd)
								{
									if (((bmp.getPixel32(fxIt, fyIt) >>> 24) & 0xFF) > 18)
									{
										rowMinX = fxIt;
										break;
									}
									fxIt += step;
								}
								if (rowMinX >= 0)
								{
									if (fyIt < fMinY2) fMinY2 = fyIt;
									if (fyIt > fMaxY2) fMaxY2 = fyIt;
									sumStart += (rowMinX - fx);
									cntStart++;
								}
								fyIt += step;
							}
							if (cntStart > 0 && fMaxY2 >= fMinY2)
							{
								footMinDx = fMinY2 - fy;
								footMaxDx = Math.min(fh, (fMaxY2 - fy) + step);
								footContactDy = Math.max(0.0, sumStart / cntStart);
								hasFootSample = true;
							}
						}
						else
						{
							var bandH:Int = Std.int(Math.max(step * 2, Math.round((pMaxY - pMinY) * 0.15)));
							var bandTop:Int = Std.int(Math.max(pMinY, pMaxY - bandH));
							var fMinX2:Int = x1;
							var fMaxX2:Int = x0;
							var sumBot:Float = 0;
							var cntBot:Int = 0;
							var fxIt:Int = pMinX;
							while (fxIt <= pMaxX)
							{
								var colMaxY:Int = -1;
								var fyIt:Int = pMaxY;
								while (fyIt >= bandTop)
								{
									if (((bmp.getPixel32(fxIt, fyIt) >>> 24) & 0xFF) > 18)
									{
										colMaxY = fyIt;
										break;
									}
									fyIt -= step;
								}
								if (colMaxY >= 0)
								{
									if (fxIt < fMinX2) fMinX2 = fxIt;
									if (fxIt > fMaxX2) fMaxX2 = fxIt;
									sumBot += (colMaxY - fy) + step * 0.5;
									cntBot++;
								}
								fxIt += step;
							}
							if (cntBot > 0 && fMaxX2 >= fMinX2)
							{
								footMinDx = fMinX2 - fx;
								footMaxDx = Math.min(fw, (fMaxX2 - fx) + step);
								footContactDy = Math.min(fh, sumBot / cntBot);
								hasFootSample = true;
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}

			// transform local frame rect into unscaled sourceSize space, honoring Sparrow 90/-90 rotation
			var foX:Float = fr.offset != null ? fr.offset.x : 0;
			var foY:Float = fr.offset != null ? fr.offset.y : 0;
			var u0:Float;
			var u1:Float;
			var v0:Float;
			var v1:Float;
			var fu0:Float;
			var fu1:Float;
			var fvBot:Float;

			if (fr.angle == FlxFrameAngle.ANGLE_90)
			{
				u0 = foX + (fh - maxDy);
				u1 = foX + (fh - minDy);
				v0 = foY + minDx;
				v1 = foY + maxDx;
				if (hasFootSample)
				{
					fu0 = foX + (fh - footMaxDx);
					fu1 = foX + (fh - footMinDx);
					fvBot = foY + footContactDy;
				}
				else
				{
					fu0 = u0; fu1 = u1; fvBot = v1;
				}
			}
			else if (fr.angle == FlxFrameAngle.ANGLE_270 || fr.angle == FlxFrameAngle.ANGLE_NEG_90)
			{
				u0 = foX + minDy;
				u1 = foX + maxDy;
				v0 = foY + (fw - maxDx);
				v1 = foY + (fw - minDx);
				if (hasFootSample)
				{
					fu0 = foX + footMinDx;
					fu1 = foX + footMaxDx;
					fvBot = foY + (fw - footContactDy);
				}
				else
				{
					fu0 = u0; fu1 = u1; fvBot = v1;
				}
			}
			else
			{
				u0 = foX + minDx;
				u1 = foX + maxDx;
				v0 = foY + minDy;
				v1 = foY + maxDy;
				if (hasFootSample)
				{
					fu0 = foX + footMinDx;
					fu1 = foX + footMaxDx;
					fvBot = foY + footContactDy;
				}
				else
				{
					fu0 = u0; fu1 = u1; fvBot = v1;
				}
			}

			var srcW:Float = ch.frameWidth > 0 ? ch.frameWidth : (fr.sourceSize != null ? fr.sourceSize.x : fw);
			if (ch.flipX && srcW > 0)
			{
				var n0 = srcW - u1;
				var n1 = srcW - u0;
				u0 = n0;
				u1 = n1;
				var fn0 = srcW - fu1;
				var fn1 = srcW - fu0;
				fu0 = fn0;
				fu1 = fn1;
			}

			var ox:Float = ch.origin.x;
			var oy:Float = ch.origin.y;
			var vsShift = ch.getVSliceScreenShift();
			var left:Float = -ch.offset.x - vsShift.x + ox + (u0 - ox) * sx;
			var right:Float = -ch.offset.x - vsShift.x + ox + (u1 - ox) * sx;
			var top:Float = -ch.offset.y - vsShift.y + oy + (v0 - oy) * sy;
			var bottom:Float = -ch.offset.y - vsShift.y + oy + (v1 - oy) * sy;
			var fLeft:Float = -ch.offset.x - vsShift.x + ox + (fu0 - ox) * sx;
			var fRight:Float = -ch.offset.x - vsShift.x + ox + (fu1 - ox) * sx;
			var fContactY:Float = -ch.offset.y - vsShift.y + oy + (fvBot - oy) * sy;
			if (right < left) { var t = left; left = right; right = t; }
			if (bottom < top) { var t = top; top = bottom; bottom = t; }
			if (fRight < fLeft) { var t = fLeft; fLeft = fRight; fRight = t; }
			fContactY = Math.max(top, Math.min(bottom, fContactY));
			return {
				left: left,
				top: top,
				right: right,
				bottom: bottom,
				width: Math.max(1.0, right - left),
				height: Math.max(1.0, bottom - top),
				footCenterX: (fLeft + fRight) * 0.5,
				footWidth: Math.max(1.0, fRight - fLeft),
				footContactY: fContactY
			};
		}

		var w = Math.max(1.0, ch.width);
		var h = Math.max(1.0, ch.height);
		return {left: 0, top: 0, right: w, bottom: h, width: w, height: h, footCenterX: w * 0.5, footWidth: w, footContactY: h};
	}

	public static function positionGrounded(
		ch:Character,
		centerX:Float,
		floorY:Float,
		maxW:Float,
		maxH:Float,
		allowUpscale:Bool = false,
		maxUpscale:Float = 1.6
	):GroundedCharResult
	{
		var idleName = ch.getAnimationName();
		var idleDa = (idleName != null) ? ch.animOffsets.get(idleName) : null;
		var idleRawX:Float = idleDa != null ? idleDa[0] : 0;
		var idleRawY:Float = idleDa != null ? idleDa[1] : 0;

		var rawBounds = measureVisualBounds(ch);
		#if flxanimate
		// lock unscaled flip axis width before scaling so FlxAnimate.draw
		// never shifts flipped Psych texture atlases like bfNew horizontally off the preview box on frame 2+
		if (ch.isAnimateAtlas && ch.atlas != null && ch.atlas.fixedFlipWidth <= 0 && ch.vsliceAtlasBounds != null && ch.vsliceAtlasBounds.width > 0)
			ch.atlas.fixedFlipWidth = ch.vsliceAtlasBounds.width;
		#end
		var kW = maxW / Math.max(1.0, rawBounds.width);
		var kH = maxH / Math.max(1.0, rawBounds.height);
		var k = Math.min(kW, kH);
		if (!allowUpscale && k > 1.0) k = 1.0;
		if (allowUpscale && k > maxUpscale) k = maxUpscale;
		if (k < 0.05) k = 0.05;

		if (Math.abs(k - 1.0) > 0.002)
		{
			ch.scale.set(ch.scale.x * k, ch.scale.y * k);
		}

		if (Math.abs(k - 1.0) > 0.002 || (ch.isAnimateAtlas && !ch.isVSliceChar && (Math.abs(Math.abs(ch.scale.x) - 1.0) > 0.002 || Math.abs(Math.abs(ch.scale.y) - 1.0) > 0.002)))
		{
			if (ch.isVSliceChar)
			{
				// re-apply V-Slice offset at the new scale without clobbering it via updateHitbox
				var daOff = (idleName != null) ? ch.animOffsets.get(idleName) : null;
				var ox:Float = (daOff != null && daOff.length >= 2) ? daOff[0] : 0.0;
				var oy:Float = (daOff != null && daOff.length >= 2) ? daOff[1] : 0.0;
				var gx:Float = (ch.positionArray != null && ch.positionArray.length > 0) ? ch.positionArray[0] : 0.0;
				var gy:Float = (ch.positionArray != null && ch.positionArray.length > 1) ? ch.positionArray[1] : 0.0;
				var sx = Math.abs(ch.scale.x);
				var sy = Math.abs(ch.scale.y);
				if (ch.isAnimateAtlas)
					ch.applyVSliceCurrentOffset();
				else
					// V-Slice Sparrow animation & global offsets are already applied in Character.getScreenPosition
					ch.offset.set(ch.origin.x * (1.0 - sx), ch.origin.y * (1.0 - sy));
			}
			else if (ch.isAnimateAtlas)
			{
				// Character.copyAtlasValuesTo scales texture atlases around origin (0, 0), so offset scales proportionally
				var sxA = Math.abs(ch.scale.x);
				var syA = Math.abs(ch.scale.y);
				ch.offset.set(idleRawX * sxA, idleRawY * syA);
			}
			else if (!ch.isAnimateAtlas && ch.frameWidth > 0 && ch.frameHeight > 0)
			{
				// match Character.playAnim/update scaled offset model (no origin shift that snaps back on frame 2)
				var sx2 = Math.abs(ch.scale.x);
				var sy2 = Math.abs(ch.scale.y);
				ch.width = ch.frameWidth * sx2;
				ch.height = ch.frameHeight * sy2;
				ch.offset.set(idleRawX * sx2, idleRawY * sy2);
			}
		}

		// re-measure exact visual bounds at final scale (respects current origin/offset)
		var finalBounds = measureVisualBounds(ch);
		var visCenterX = (finalBounds.left + finalBounds.right) * 0.5;
		ch.x = Math.round(centerX - visCenterX);
		ch.y = Math.round(floorY - finalBounds.bottom);

		return {
			heightScale: k,
			baseOffX: ch.offset.x,
			baseOffY: ch.offset.y,
			idleRawX: idleRawX,
			idleRawY: idleRawY,
			bounds: finalBounds
		};
	}

	#if sys
	static function findFileInCodenameRoot(rootDir:String, relPath:String):String
	{
		if (rootDir == null || rootDir.length == 0 || relPath == null || relPath.length == 0) return null;
		var cleanRoot = rootDir.replace('\\', '/');
		while (cleanRoot.endsWith('/')) cleanRoot = cleanRoot.substr(0, cleanRoot.length - 1);
		if (!FileSystem.exists(cleanRoot) || !FileSystem.isDirectory(cleanRoot)) return null;

		var candidateRoots:Array<String> = [cleanRoot];
		var contentDir = cleanRoot + '/content';
		if (FileSystem.exists(contentDir) && FileSystem.isDirectory(contentDir))
		{
			try
			{
				for (sub in FileSystem.readDirectory(contentDir))
				{
					var p = contentDir + '/' + sub;
					if (FileSystem.isDirectory(p)) candidateRoots.push(p);
				}
			}
			catch (_:Dynamic) {}
		}

		for (base in candidateRoots)
		{
			var direct = base + '/' + relPath;
			if (FileSystem.exists(direct) && !FileSystem.isDirectory(direct))
				return direct;
			var cur = base;
			var ok = true;
			for (part in relPath.split('/'))
			{
				if (part.length == 0) continue;
				var exact = cur + '/' + part;
				if (FileSystem.exists(exact))
				{
					cur = exact;
					continue;
				}
				var matched:String = null;
				try
				{
					if (FileSystem.isDirectory(cur))
					{
						var want = part.toLowerCase();
						for (entry in FileSystem.readDirectory(cur))
						{
							if (entry.toLowerCase() == want)
							{
								matched = cur + '/' + entry;
								break;
							}
						}
					}
				}
				catch (_:Dynamic) {}
				if (matched == null) { ok = false; break; }
				cur = matched;
			}
			if (ok && FileSystem.exists(cur) && !FileSystem.isDirectory(cur))
				return cur;
		}
		return null;
	}

	public static function findCodenameCharXmlPath(rootDir:String, charId:String):String
	{
		if (rootDir == null || charId == null || charId.trim().length == 0) return null;
		return findFileInCodenameRoot(rootDir, 'data/characters/${charId.trim()}.xml');
	}

	public static function spawnCodenamePreviewChar(charId:String, rootDir:String, isBf:Bool):Character
	{
		if (charId == null || charId.trim().length == 0 || rootDir == null || rootDir.length == 0) return null;
		var xmlPath = findCodenameCharXmlPath(rootDir, charId);
		if (xmlPath == null) return null;

		try
		{
			var rawXml = File.getContent(xmlPath);
			if (rawXml == null || rawXml.trim().length == 0) return null;
			var doc = Xml.parse(rawXml);
			var rootEl = doc.firstElement();
			if (rootEl == null) return null;
			var acc = new Access(rootEl);

			var spriteName:String = acc.x.exists('sprite') ? acc.x.get('sprite').trim() : charId.trim();
			if (spriteName.length == 0) spriteName = charId.trim();

			var pngPath = findFileInCodenameRoot(rootDir, 'images/characters/$spriteName.png');
			if (pngPath == null) pngPath = findFileInCodenameRoot(rootDir, 'images/$spriteName.png');
			var atlasXmlPath = findFileInCodenameRoot(rootDir, 'images/characters/$spriteName.xml');
			if (atlasXmlPath == null) atlasXmlPath = findFileInCodenameRoot(rootDir, 'images/$spriteName.xml');
			var atlasJsonPath:String = null;
			var atlasTxtPath:String = null;
			if (atlasXmlPath == null)
			{
				atlasJsonPath = findFileInCodenameRoot(rootDir, 'images/characters/$spriteName.json');
				if (atlasJsonPath == null) atlasJsonPath = findFileInCodenameRoot(rootDir, 'images/$spriteName.json');
				if (atlasJsonPath == null)
				{
					atlasTxtPath = findFileInCodenameRoot(rootDir, 'images/characters/$spriteName.txt');
					if (atlasTxtPath == null) atlasTxtPath = findFileInCodenameRoot(rootDir, 'images/$spriteName.txt');
				}
			}

			var frames:flixel.graphics.frames.FlxFramesCollection = null;
			var atlasDataPath:String = (atlasXmlPath != null) ? atlasXmlPath : ((atlasJsonPath != null) ? atlasJsonPath : atlasTxtPath);
			if (pngPath != null && atlasDataPath != null)
			{
				var atlasText = File.getContent(atlasDataPath);
				if (atlasText == null || atlasText.length == 0) return null;
				inline function parseCodenameAtlas(g:FlxGraphic):flixel.graphics.frames.FlxFramesCollection
				{
					if (g == null) return null;
					try
					{
						if (atlasXmlPath != null)
							return FlxAtlasFrames.fromSparrow(g, atlasText);
						if (atlasJsonPath != null)
							return FlxAtlasFrames.fromTexturePackerJson(g, atlasText);
						return FlxAtlasFrames.fromSpriteSheetPacker(g, atlasText);
					}
					catch (_:Dynamic)
					{
						return null;
					}
				}
				var cacheKey = 'cne_prev::$pngPath';
				var graphic:FlxGraphic = flixel.FlxG.bitmap.get(cacheKey);
				if (graphic != null)
				{
					var brokenGraphic = !Paths.isGraphicValid(graphic);
					if (!brokenGraphic)
					{
						try
						{
							var existingAtlas:FlxAtlasFrames = FlxAtlasFrames.findFrame(graphic);
							if (existingAtlas != null && (existingAtlas.frames == null || existingAtlas.frames.length == 0))
								brokenGraphic = true;
						}
						catch (_:Dynamic)
						{
							brokenGraphic = true;
						}
					}
					if (brokenGraphic)
					{
						try { flixel.FlxG.bitmap.removeByKey(cacheKey); } catch (_:Dynamic) {}
						Paths.currentTrackedAssets.remove(cacheKey);
						graphic = null;
					}
				}
				if (graphic == null)
				{
					var bmp = BitmapData.fromFile(pngPath);
					if (bmp == null) return null;
					graphic = Paths.cacheBitmap(cacheKey, null, bmp, true, cacheKey);
				}
				if (graphic != null)
				{
					if (!Paths.localTrackedAssets.contains(cacheKey))
						Paths.localTrackedAssets.push(cacheKey);
					frames = parseCodenameAtlas(graphic);
					if (frames == null || frames.frames == null || frames.frames.length == 0)
					{
						try { flixel.FlxG.bitmap.removeByKey(cacheKey); } catch (_:Dynamic) {}
						Paths.currentTrackedAssets.remove(cacheKey);
						var bmpRetry = BitmapData.fromFile(pngPath);
						if (bmpRetry != null)
						{
							graphic = Paths.cacheBitmap(cacheKey, null, bmpRetry, true, cacheKey);
							if (graphic != null)
								frames = parseCodenameAtlas(graphic);
						}
					}
				}
			}
			else
			{
				// fallback to base-game Sparrow atlas (e.g. Codename mod reusing BOYFRIEND / DADDY_DEAREST)
				var prevBypass = Paths.bypassMods;
				Paths.bypassMods = true;
				try { frames = Paths.getSparrowAtlas('characters/$spriteName'); } catch (_:Dynamic) {}
				if (frames == null) try { frames = Paths.getSparrowAtlas(spriteName); } catch (_:Dynamic) {}
				Paths.bypassMods = prevBypass;
			}

			if (frames == null || frames.frames == null || frames.frames.length == 0) return null;

			// instantiate a clean vanilla Character shell and swap in the Codename XML frames + anims
			var prevBypass = Paths.bypassMods;
			var prevMod = Mods.currentModDirectory;
			var prevCache = Mods.onlineModCacheRoot;
			var prevStrict = Mods.onlineStrictCacheOnly;
			Paths.bypassMods = true;
			Mods.currentModDirectory = '';
			Mods.onlineModCacheRoot = '';
			Mods.onlineStrictCacheOnly = false;
			var ch:Character = null;
			try { ch = new Character(0, 0, isBf ? 'bf' : 'dad', isBf); } catch (_:Dynamic) { ch = null; }
			Paths.bypassMods = prevBypass;
			Mods.currentModDirectory = prevMod;
			Mods.onlineModCacheRoot = prevCache;
			Mods.onlineStrictCacheOnly = prevStrict;
			if (ch == null) return null;

			ch.missingCharacter = false;
			ch.isAnimateAtlas = false;
			ch.curCharacter = charId.trim();
			ch.isPlayer = isBf;
			ch.frames = frames;
			ch.animation.destroyAnimations();
			ch.animOffsets.clear();
			ch.animationsArray = [];

			var cScale = 1.0;
			if (acc.x.exists('scale'))
			{
				var parsedSc = Std.parseFloat(acc.x.get('scale'));
				if (!Math.isNaN(parsedSc) && parsedSc > 0.05) cScale = parsedSc;
			}
			ch.jsonScale = cScale;
			ch.scale.set(cScale, cScale);

			var playerOffsets = acc.x.exists('isPlayer') && acc.x.get('isPlayer') == 'true';
			var xmlFlipX = acc.x.exists('flipX') && acc.x.get('flipX') == 'true';
			var needFlip = (isBf != playerOffsets);
			ch.originalFlipX = xmlFlipX;
			ch.editorIsPlayer = playerOffsets;
			// official Codename Character.hx always inverts visual flipX on the BF/player side
			// (if (isPlayer) flipX = !flipX), while needFlip only swaps singLEFT/singRIGHT anims
			ch.flipX = isBf ? !xmlFlipX : xmlFlipX;

			if (acc.x.exists('antialiasing'))
				ch.antialiasing = (acc.x.get('antialiasing') == 'true');
			else
				ch.antialiasing = backend.ClientPrefs.data.antialiasing;

			ch.healthIcon = acc.x.exists('icon') ? acc.x.get('icon').trim() : charId.trim();
			if (ch.healthIcon.length == 0) ch.healthIcon = charId.trim();

			if (acc.x.exists('x') || acc.x.exists('y'))
			{
				var px:Float = acc.x.exists('x') ? Std.parseFloat(acc.x.get('x')) : 0;
				var py:Float = acc.x.exists('y') ? Std.parseFloat(acc.x.get('y')) : 0;
				if (!Math.isNaN(px) && !Math.isNaN(py)) ch.positionArray = [px, py];
			}
			if (acc.x.exists('camx') || acc.x.exists('camy'))
			{
				var cx:Float = acc.x.exists('camx') ? Std.parseFloat(acc.x.get('camx')) : 0;
				var cy:Float = acc.x.exists('camy') ? Std.parseFloat(acc.x.get('camy')) : 0;
				if (!Math.isNaN(cx) && !Math.isNaN(cy)) ch.cameraPosition = [cx, cy];
			}
			if (acc.x.exists('holdTime'))
			{
				var ht:Float = Std.parseFloat(acc.x.get('holdTime'));
				if (!Math.isNaN(ht) && ht > 0.1) ch.singDuration = ht;
			}
			if (acc.x.exists('color'))
			{
				var colStr = acc.x.get('color').trim();
				var parsedCol = flixel.util.FlxColor.fromString(colStr);
				if (parsedCol != null)
					ch.healthColorArray = [parsedCol.red, parsedCol.green, parsedCol.blue];
			}

			var defFps = 24;
			if (acc.x.exists('defFps'))
			{
				var pf = Std.parseInt(acc.x.get('defFps'));
				if (pf != null && pf > 0) defFps = pf;
			}

			var addedAny = false;
			for (node in acc.elements)
			{
				if (node.name != 'anim') continue;
				var aName = node.x.exists('name') ? node.x.get('name').trim() : '';
				var aPrefix = node.x.exists('anim') ? node.x.get('anim').trim() : '';
				if (aName.length == 0 || aPrefix.length == 0) continue;

				if (needFlip)
				{
					if (aName == 'singLEFT') aName = 'singRIGHT';
					else if (aName == 'singRIGHT') aName = 'singLEFT';
					else if (aName == 'singLEFTmiss') aName = 'singRIGHTmiss';
					else if (aName == 'singRIGHTmiss') aName = 'singLEFTmiss';
				}

				var fps:Int = defFps;
				if (node.x.exists('fps'))
				{
					var nf = Std.parseInt(node.x.get('fps'));
					if (nf != null && nf > 0) fps = nf;
				}
				var loop = node.x.exists('loop') && node.x.get('loop') == 'true';
				var ox:Float = node.x.exists('x') ? Std.parseFloat(node.x.get('x')) : 0;
				var oy:Float = node.x.exists('y') ? Std.parseFloat(node.x.get('y')) : 0;
				if (Math.isNaN(ox)) ox = 0;
				if (Math.isNaN(oy)) oy = 0;

				var indices:Array<Int> = null;
				if (node.x.exists('indices'))
				{
					var idxStr = node.x.get('indices').trim();
					if (idxStr.length > 0)
					{
						indices = [];
						for (tok in idxStr.split(','))
						{
							var trimmed = tok.trim();
							if (trimmed.indexOf('..') >= 0)
							{
								var parts = trimmed.split('..');
								var a = Std.parseInt(parts[0]);
								var b = Std.parseInt(parts[1]);
								if (a != null && b != null)
								{
									var dir = a <= b ? 1 : -1;
									var k = a;
									while (true)
									{
										indices.push(k);
										if (k == b) break;
										k += dir;
									}
								}
							}
							else
							{
								var v = Std.parseInt(trimmed);
								if (v != null) indices.push(v);
							}
						}
					}
				}

				if (indices != null && indices.length > 0)
					ch.animation.addByIndices(aName, aPrefix, indices, '', fps, loop);
				else
					ch.animation.addByPrefix(aName, aPrefix, fps, loop);

				ch.addOffset(aName, ox * cScale, oy * cScale);
				addedAny = true;
			}

			if (!addedAny)
			{
				try { ch.destroy(); } catch (_:Dynamic) {}
				return null;
			}

			ch.recalculateDanceIdle();
			ch.updateHitbox();
			ch.dance();
			return ch;
		}
		catch (e:Dynamic)
		{
			trace('[OnlineCharPreviewUtil] Codename preview error ($charId): $e');
			return null;
		}
	}

	public static function resolveDiskFileCaseInsensitive(rootDir:String, relPath:String):String
	{
		if (rootDir == null || rootDir.length == 0 || relPath == null || relPath.length == 0) return null;
		var cleanRoot = rootDir.replace('\\', '/');
		while (cleanRoot.endsWith('/')) cleanRoot = cleanRoot.substr(0, cleanRoot.length - 1);
		if (!FileSystem.exists(cleanRoot) || !FileSystem.isDirectory(cleanRoot)) return null;

		var cleanRel = relPath.replace('\\', '/');
		while (cleanRel.startsWith('/')) cleanRel = cleanRel.substr(1);
		if (cleanRel.length == 0) return null;

		var direct = cleanRoot + '/' + cleanRel;
		if (FileSystem.exists(direct) && !FileSystem.isDirectory(direct))
			return direct;

		var cur = cleanRoot;
		for (part in cleanRel.split('/'))
		{
			if (part.length == 0) continue;
			var exact = cur + '/' + part;
			if (FileSystem.exists(exact))
			{
				cur = exact;
				continue;
			}
			var matched:String = null;
			try
			{
				if (FileSystem.isDirectory(cur))
				{
					var want = part.toLowerCase();
					for (entry in FileSystem.readDirectory(cur))
					{
						if (entry.toLowerCase() == want)
						{
							matched = cur + '/' + entry;
							break;
						}
					}
				}
			}
			catch (_:Dynamic) {}
			if (matched == null) return null;
			cur = matched;
		}
		return (FileSystem.exists(cur) && !FileSystem.isDirectory(cur)) ? cur : null;
	}

	public static function resolveDiskDirCaseInsensitive(rootDir:String, relDir:String):String
	{
		if (rootDir == null || rootDir.length == 0 || relDir == null || relDir.length == 0) return null;
		var cleanRoot = rootDir.replace('\\', '/');
		while (cleanRoot.endsWith('/')) cleanRoot = cleanRoot.substr(0, cleanRoot.length - 1);
		if (!FileSystem.exists(cleanRoot) || !FileSystem.isDirectory(cleanRoot)) return null;

		var cleanRel = relDir.replace('\\', '/');
		while (cleanRel.startsWith('/')) cleanRel = cleanRel.substr(1);
		while (cleanRel.endsWith('/')) cleanRel = cleanRel.substr(0, cleanRel.length - 1);
		if (cleanRel.length == 0) return cleanRoot;

		var direct = cleanRoot + '/' + cleanRel;
		if (FileSystem.exists(direct) && FileSystem.isDirectory(direct))
			return direct;

		var cur = cleanRoot;
		for (part in cleanRel.split('/'))
		{
			if (part.length == 0) continue;
			var exact = cur + '/' + part;
			if (FileSystem.exists(exact) && FileSystem.isDirectory(exact))
			{
				cur = exact;
				continue;
			}
			var matched:String = null;
			try
			{
				if (FileSystem.isDirectory(cur))
				{
					var want = part.toLowerCase();
					for (entry in FileSystem.readDirectory(cur))
					{
						if (entry.toLowerCase() == want && FileSystem.isDirectory(cur + '/' + entry))
						{
							matched = cur + '/' + entry;
							break;
						}
					}
				}
			}
			catch (_:Dynamic) {}
			if (matched == null) return null;
			cur = matched;
		}
		return (FileSystem.exists(cur) && FileSystem.isDirectory(cur)) ? cur : null;
	}

	public static function sanitizeSkinKey(charId:String):String
	{
		if (charId == null) return '';
		var sb = new StringBuf();
		var low = charId.trim().toLowerCase();
		for (i in 0...low.length)
		{
			var c = low.charCodeAt(i);
			if ((c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 45 || c == 95)
				sb.addChar(c);
			else if (c == 32)
				sb.addChar(95);
		}
		return sb.toString();
	}

	static function extractBaseNameNoExt(absPath:String):String
	{
		if (absPath == null) return '';
		var norm = absPath.replace('\\', '/');
		var slash = norm.lastIndexOf('/');
		var bn = slash >= 0 ? norm.substr(slash + 1) : norm;
		var dot = bn.lastIndexOf('.');
		return dot > 0 ? bn.substr(0, dot) : bn;
	}

	static function hasImageAssetsInRoot(cleanRoot:String, rawImg:String, subs:Array<String>, isCodename:Bool):Bool
	{
		if (cleanRoot == null || cleanRoot.length == 0 || rawImg == null) return false;
		var clean = backend.VSliceModCompat.stripLibraryPrefix(rawImg).trim().replace('\\', '/');
		while (clean.startsWith('/')) clean = clean.substr(1);
		if (clean.toLowerCase().startsWith('images/')) clean = clean.substr(7);
		var low = clean.toLowerCase();
		if (low.endsWith('.png') || low.endsWith('.xml') || low.endsWith('.txt')) clean = clean.substr(0, clean.length - 4);
		while (clean.endsWith('/')) clean = clean.substr(0, clean.length - 1);
		if (clean.length == 0) return false;

		if (isCodename)
		{
			if (findFileInCodenameRoot(cleanRoot, 'images/$clean/Animation.json') != null) return true;
			var p = findFileInCodenameRoot(cleanRoot, 'images/$clean.png');
			if (p == null) return false;
			return findFileInCodenameRoot(cleanRoot, 'images/$clean.xml') != null
				|| findFileInCodenameRoot(cleanRoot, 'images/$clean.txt') != null;
		}
		for (sp in subs)
		{
			if (resolveDiskFileCaseInsensitive(cleanRoot, sp + 'images/$clean/Animation.json') != null) return true;
			if (resolveDiskFileCaseInsensitive(cleanRoot, sp + 'images/$clean/spritemap1.png') != null) return true;
			if (resolveDiskFileCaseInsensitive(cleanRoot, sp + 'images/$clean/spritemap.png') != null) return true;
			var pPng = resolveDiskFileCaseInsensitive(cleanRoot, sp + 'images/$clean.png');
			if (pPng != null)
			{
				if (resolveDiskFileCaseInsensitive(cleanRoot, sp + 'images/$clean.xml') != null
					|| resolveDiskFileCaseInsensitive(cleanRoot, sp + 'images/$clean.txt') != null)
					return true;
			}
		}
		return false;
	}

	public static function hasRenderableSkinAssets(cleanRoot:String, kind:String, defPath:String, actualId:String, ?rawDef:String):Bool
	{
		if (hasCharacterAssetsOnDisk(cleanRoot, kind, defPath, actualId))
			return true;
		// allow characters that intentionally reuse a base-game spritesheet
		try
		{
			var txt:String = (rawDef != null) ? rawDef : ((defPath != null && FileSystem.exists(defPath)) ? File.getContent(defPath) : '');
			if (txt == null || txt.length == 0) return false;
			var sprName = '';
			if (kind == 'codename')
			{
				var sprRe = ~/sprite\s*=\s*["']([^"']+)["']/i;
				sprName = sprRe.match(txt) ? sprRe.matched(1).trim() : actualId;
			}
			else
			{
				var co:Dynamic = haxe.Json.parse(backend.CoolUtil.stripBom(txt));
				if (co != null)
				{
					if (kind == 'vslice' && co.assetPath != null) sprName = Std.string(co.assetPath);
					else if (co.image != null) sprName = Std.string(co.image).split(',')[0];
				}
			}
			var low = sprName.trim().replace('\\', '/').toLowerCase();
			if (low.startsWith('characters/')) low = low.substr('characters/'.length);
			if (low.endsWith('.png')) low = low.substr(0, low.length - 4);
			for (baseKey in ['boyfriend', 'bfcar', 'bfchristmas', 'bfpixel', 'daddy_dearest', 'spooky_kids_assets',
				'monster_assets', 'pico_fnf_assetss', 'mom_assets', 'momcar', 'mom_dad_christmas_assets',
				'senpai', 'spirit', 'tankmancaptain', 'gf_assets', 'gfcar', 'gfchristmas', 'gfpixel',
				'darnell', 'nene', 'picowik'])
			{
				if (low == baseKey) return true;
			}
		}
		catch (_:Dynamic) {}
		return false;
	}

	static function hasCharacterAssetsOnDisk(cleanRoot:String, kind:String, defPath:String, actualId:String):Bool
	{
		if (defPath == null || !FileSystem.exists(defPath)) return false;
		try
		{
			if (kind == 'psych')
			{
				var raw = backend.CoolUtil.stripBom(File.getContent(defPath));
				var co:Dynamic = haxe.Json.parse(raw);
				var img:String = (co != null && co.image != null) ? Std.string(co.image).split(',')[0].trim() : '';
				if (hasImageAssetsInRoot(cleanRoot, img, [''], false)) return true;
				var normImg = img.replace('\\', '/');
				if (normImg.toLowerCase().startsWith('characters/'))
					return hasImageAssetsInRoot(cleanRoot, normImg.substr('characters/'.length), [''], false);
				return false;
			}
			else if (kind == 'vslice')
			{
				var raw = backend.CoolUtil.stripBom(File.getContent(defPath));
				var co:Dynamic = haxe.Json.parse(raw);
				var img:String = (co != null && co.assetPath != null) ? Std.string(co.assetPath)
					: ((co != null && co.image != null) ? Std.string(co.image).split(',')[0] : '');
				if (hasImageAssetsInRoot(cleanRoot, img, ['', 'shared/', 'preload/'], false)) return true;
				var normImg = img.replace('\\', '/');
				if (normImg.toLowerCase().startsWith('characters/'))
					return hasImageAssetsInRoot(cleanRoot, normImg.substr('characters/'.length), ['', 'shared/', 'preload/'], false);
				return false;
			}
			else if (kind == 'codename')
			{
				var rawXml = File.getContent(defPath);
				var sprRe = ~/sprite\s*=\s*["']([^"']+)["']/i;
				var sprName = sprRe.match(rawXml) ? sprRe.matched(1).trim() : actualId;
				if (sprName.length == 0) sprName = actualId;
				return hasImageAssetsInRoot(cleanRoot, 'characters/' + sprName, [''], true)
					|| hasImageAssetsInRoot(cleanRoot, sprName, [''], true);
			}
		}
		catch (_:Dynamic) {}
		return false;
	}

	static function probeSkinInDir(dir:String, modFolder:String, charId:String, requireAssets:Bool = false):SkinSourceInfo
	{
		if (dir == null || dir.length == 0 || !FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return null;
		var cleanRoot = dir.replace('\\', '/');
		while (cleanRoot.endsWith('/')) cleanRoot = cleanRoot.substr(0, cleanRoot.length - 1);

		var pJson = resolveDiskFileCaseInsensitive(cleanRoot, 'characters/$charId.json');
		if (pJson != null)
		{
			var aid = extractBaseNameNoExt(pJson);
			if (!requireAssets || hasCharacterAssetsOnDisk(cleanRoot, 'psych', pJson, aid))
				return {kind: 'psych', rootDir: cleanRoot, modFolder: modFolder, defPath: pJson, actualId: aid};
		}

		for (sp in ['', 'shared/', 'preload/'])
		{
			var vJson = resolveDiskFileCaseInsensitive(cleanRoot, sp + 'data/characters/$charId.json');
			if (vJson != null)
			{
				var aid = extractBaseNameNoExt(vJson);
				if (!requireAssets || hasCharacterAssetsOnDisk(cleanRoot, 'vslice', vJson, aid))
					return {kind: 'vslice', rootDir: cleanRoot, modFolder: modFolder, defPath: vJson, actualId: aid};
			}
		}

		var cXml = findCodenameCharXmlPath(cleanRoot, charId);
		if (cXml != null)
		{
			var aid = extractBaseNameNoExt(cXml);
			if (!requireAssets || hasCharacterAssetsOnDisk(cleanRoot, 'codename', cXml, aid))
				return {kind: 'codename', rootDir: cleanRoot, modFolder: modFolder, defPath: cXml, actualId: aid};
		}

		return null;
	}

	static var _vanillaCharMap:Map<String, String> = null;
	static var _skinSourceCache:Map<String, {ts:Float, info:SkinSourceInfo}> = new Map();
	static var _skinSourceCacheCount:Int = 0;

	public static function invalidateSkinSourceCache()
	{
		_skinSourceCache.clear();
		_skinSourceCacheCount = 0;
	}

	static function ensureVanillaCharMap()
	{
		if (_vanillaCharMap != null) return;
		_vanillaCharMap = new Map();
		try
		{
			var pref = 'assets/shared/characters/';
			for (id in openfl.utils.Assets.list())
			{
				if (id != null && id.startsWith(pref) && id.endsWith('.json'))
				{
					var name = id.substr(pref.length, id.length - pref.length - 5);
					if (name.length > 0 && !_vanillaCharMap.exists(name.toLowerCase()))
						_vanillaCharMap.set(name.toLowerCase(), name);
				}
			}
		}
		catch (_:Dynamic) {}
		#if sys
		for (baseDir in ['assets/shared/characters', 'assets/base_game/shared/characters', 'assets/full_game/shared/characters'])
		{
			try
			{
				if (!FileSystem.exists(baseDir) || !FileSystem.isDirectory(baseDir)) continue;
				for (f in FileSystem.readDirectory(baseDir))
				{
					if (f != null && f.toLowerCase().endsWith('.json'))
					{
						var name = f.substr(0, f.length - 5);
						if (name.length > 0 && !_vanillaCharMap.exists(name.toLowerCase()))
							_vanillaCharMap.set(name.toLowerCase(), name);
					}
				}
			}
			catch (_:Dynamic) {}
		}
		#end
	}

	public static function getCanonicalVanillaCharacter(charId:String):String
	{
		if (charId == null || charId.trim().length == 0) return null;
		ensureVanillaCharMap();
		var low = charId.trim().toLowerCase();
		if (_vanillaCharMap.exists(low)) return _vanillaCharMap.get(low);
		return null;
	}

	public static function isBaseVanillaCharacter(charId:String):Bool
	{
		return getCanonicalVanillaCharacter(charId) != null;
	}

	public static function findSkinSourceAnywhere(charId:String, ?activeModFolder:String = '', ?enabledModsHint:Array<String> = null, ?preferVanillaFirst:Bool = true):SkinSourceInfo
	{
		if (charId == null || charId.trim().length == 0) return null;
		var clean = charId.trim();
		if (preferVanillaFirst)
		{
			var canonVanilla = getCanonicalVanillaCharacter(clean);
			if (canonVanilla != null)
				return {kind: 'vanilla', rootDir: '', modFolder: '', defPath: '', actualId: canonVanilla};
		}

		var safeMod = OnlineModSync.sanitizeModFolder(activeModFolder != null ? activeModFolder : '');
		var cacheKey = clean.toLowerCase() + '|' + safeMod.toLowerCase() + '|' + (preferVanillaFirst ? '1' : '0');
		var nowTs:Float = haxe.Timer.stamp();
		var cached = _skinSourceCache.get(cacheKey);
		if (cached != null && (nowTs - cached.ts) < 5.0)
			return cached.info;

		var skinKey = sanitizeSkinKey(clean);
		var modsRoot = mobile.StorageUtil.getModsDirectory();
		var cacheBase = mobile.StorageUtil.getModsCacheDirectory();
		var checkedDirs:Map<String, Bool> = new Map();

		var fallbackJsonHit:SkinSourceInfo = null;
		inline function checkDir(dir:String, modName:String, requireAssets:Bool):SkinSourceInfo
		{
			if (dir == null || dir.length == 0) return null;
			var norm = dir.replace('\\', '/');
			while (norm.endsWith('/')) norm = norm.substr(0, norm.length - 1);
			var key = norm.toLowerCase();
			if (checkedDirs.exists(key)) return null;
			checkedDirs.set(key, true);
			var exact = probeSkinInDir(norm, modName, clean, true);
			if (exact != null) return exact;
			if (!requireAssets && fallbackJsonHit == null)
				fallbackJsonHit = probeSkinInDir(norm, modName, clean, false);
			return null;
		}

		inline function remember(res:SkinSourceInfo):SkinSourceInfo
		{
			if (!_skinSourceCache.exists(cacheKey))
			{
				if (_skinSourceCacheCount >= 128)
				{
					_skinSourceCache.clear();
					_skinSourceCacheCount = 0;
				}
				_skinSourceCacheCount++;
			}
			_skinSourceCache.set(cacheKey, {ts: nowTs, info: res});
			return res;
		}

		// streamed _online_skins/<skinKey>/ containers
		if (skinKey.length > 0)
		{
			var skinContainers:Array<String> = [];
			if (cacheBase != null && cacheBase.length > 0)
				skinContainers.push(cacheBase + '_peer_skins/_online_skins/' + skinKey);
			if (safeMod.length > 0)
			{
				skinContainers.push(OnlineModSync.getGuestTargetRoot(safeMod, true) + '/_online_skins/' + skinKey);
				skinContainers.push(OnlineModSync.getHostOptMirrorRoot(safeMod) + '/_online_skins/' + skinKey);
				skinContainers.push(OnlineModSync.getHostOptMirrorRoot(safeMod, false) + '/_online_skins/' + skinKey);
				skinContainers.push(OnlineModSync.getHostOptMirrorRoot(safeMod, true) + '/_online_skins/' + skinKey);
				skinContainers.push(modsRoot + safeMod + '/_online_skins/' + skinKey);
			}
			skinContainers.push(OnlineModSync.getGuestTargetRoot(OnlineModSync.BASE_ONLINE_MOD_FOLDER, true) + '/_online_skins/' + skinKey);
			skinContainers.push(modsRoot + OnlineModSync.BASE_ONLINE_MOD_FOLDER + '/_online_skins/' + skinKey);
			for (sc in skinContainers)
			{
				var hit = checkDir(sc, '', true);
				if (hit != null) return remember(hit);
			}
		}

		// active song's mod & cache
		if (safeMod.length > 0)
		{
			for (cand in [
				{d: OnlineModSync.getGuestTargetRoot(safeMod, true), m: safeMod, req: true},
				{d: OnlineModSync.getHostOptMirrorRoot(safeMod), m: safeMod, req: true},
				{d: modsRoot + safeMod, m: safeMod, req: false}
			])
			{
				var hit = checkDir(cand.d, cand.m, cand.req);
				if (hit != null) return remember(hit);
			}
		}

		// enabled mods in mods/
		var enabledList:Array<String> = enabledModsHint;
		if (enabledList == null)
		{
			#if MODS_ALLOWED
			try { enabledList = Mods.parseList().enabled; } catch (_:Dynamic) { enabledList = []; }
			#else
			enabledList = [];
			#end
		}
		if (enabledList != null)
		{
			for (mod in enabledList)
			{
				if (mod == null || mod.length == 0 || mod.startsWith('.')) continue;
				var hit = checkDir(modsRoot + mod, mod, false);
				if (hit != null) return remember(hit);
			}
		}

		// streamed _online_skins/<skinKey>/ across cacheBase & mods/
		if (skinKey.length > 0)
		{
			for (scanRoot in [cacheBase, modsRoot])
			{
				if (scanRoot == null || scanRoot.length == 0 || !FileSystem.exists(scanRoot) || !FileSystem.isDirectory(scanRoot)) continue;
				try
				{
					var entries:Array<String> = FileSystem.readDirectory(scanRoot);
					entries.sort(function(a, b) return a.toLowerCase() < b.toLowerCase() ? -1 : (a.toLowerCase() > b.toLowerCase() ? 1 : 0));
					for (entry in entries)
					{
						if (entry == null || entry.length == 0 || entry.startsWith('.')) continue;
						var full = scanRoot + entry;
						if (!FileSystem.isDirectory(full)) continue;
						var streamedSub = checkDir(full + '/_online_skins/' + skinKey, '', true);
						if (streamedSub != null) return remember(streamedSub);
					}
				}
				catch (_:Dynamic) {}
			}
			// 4b. Cached.opt/ and.opt_ext/ mod folders for previously streamed _online_skins/<skinKey>/
			if (cacheBase != null && cacheBase.length > 0)
			{
				for (optSub in ['.opt/', '.opt_ext/'])
				{
					var optBase = cacheBase + optSub;
					if (!FileSystem.exists(optBase) || !FileSystem.isDirectory(optBase)) continue;
					try
					{
						var optEntries:Array<String> = FileSystem.readDirectory(optBase);
						optEntries.sort(function(a, b) return a.toLowerCase() < b.toLowerCase() ? -1 : (a.toLowerCase() > b.toLowerCase() ? 1 : 0));
						for (entry in optEntries)
						{
							if (entry == null || entry.length == 0 || entry.startsWith('.')) continue;
							var full = optBase + entry;
							if (!FileSystem.isDirectory(full)) continue;
							var streamedOpt = checkDir(full + '/_online_skins/' + skinKey, '', true);
							if (streamedOpt != null) return remember(streamedOpt);
						}
					}
					catch (_:Dynamic) {}
				}
			}
		}

		// 4c. root mods/ folder before falling back to unrelated disabled mods or stale cache
		var hitRootMods = checkDir(modsRoot, '', false);
		if (hitRootMods != null) return remember(hitRootMods);

		// 4d. disabled mods in mods/ and remaining modsCache/ folders
		for (scanRoot in [modsRoot, cacheBase])
		{
			if (scanRoot == null || scanRoot.length == 0 || !FileSystem.exists(scanRoot) || !FileSystem.isDirectory(scanRoot)) continue;
			try
			{
				var entries:Array<String> = FileSystem.readDirectory(scanRoot);
				entries.sort(function(a, b) return a.toLowerCase() < b.toLowerCase() ? -1 : (a.toLowerCase() > b.toLowerCase() ? 1 : 0));
				var isMods = (scanRoot == modsRoot);
				for (entry in entries)
				{
					if (entry == null || entry.length == 0 || entry.startsWith('.')) continue;
					if (isMods && enabledList != null && enabledList.contains(entry)) continue;
					var full = scanRoot + entry;
					if (!FileSystem.isDirectory(full)) continue;
					var hit = checkDir(full, isMods ? entry : '', !isMods);
					if (hit != null) return remember(hit);
				}
			}
			catch (_:Dynamic) {}
		}

		if (fallbackJsonHit != null) return remember(fallbackJsonHit);

		// base vanilla assets fallback
		var canonFallback = getCanonicalVanillaCharacter(clean);
		if (canonFallback != null)
			return remember({kind: 'vanilla', rootDir: '', modFolder: '', defPath: '', actualId: canonFallback});

		return remember(null);
	}

	public static function resolveSkinIconPath(rootDir:String, kind:String, iconName:String):String
	{
		if (rootDir == null || rootDir.length == 0 || iconName == null || iconName.trim().length == 0) return null;
		var clean = backend.VSliceModCompat.stripLibraryPrefix(iconName).trim();
		if (kind == 'codename')
		{
			for (rel in [
				'images/icons/$clean.png',
				'images/icons/icon-$clean.png',
				'images/icons/$clean-icons.png',
				'images/icons/$clean-icon.png'
			])
			{
				var hit = findFileInCodenameRoot(rootDir, rel);
				if (hit != null) return hit;
			}
			return null;
		}
		var subs = (kind == 'vslice') ? ['', 'shared/', 'preload/'] : [''];
		for (sp in subs)
		{
			var p1 = resolveDiskFileCaseInsensitive(rootDir, sp + 'images/icons/icon-$clean.png');
			if (p1 != null) return p1;
			var p2 = resolveDiskFileCaseInsensitive(rootDir, sp + 'images/icons/$clean.png');
			if (p2 != null) return p2;
		}
		return null;
	}

	static function shortPathHash(s:String):String
	{
		var h = 216613626;
		if (s != null)
		{
			var low = s.replace('\\', '/').toLowerCase();
			for (i in 0...low.length)
				h = (h ^ low.charCodeAt(i)) * 16777619;
		}
		return StringTools.hex(h & 0x7FFFFFFF, 8).toLowerCase();
	}

	public static function resolveExistingOptimizedSkinSource(src:SkinSourceInfo, charId:String):SkinSourceInfo
	{
		if (src == null || src.kind == 'vanilla' || src.rootDir == null || src.rootDir.length == 0)
			return src;
		var modeTag:String = getRoomOptModeTag();
		if (modeTag.length == 0)
			return src;
		var normRoot = src.rootDir.replace('\\', '/').toLowerCase();
		var wantDirToken = (modeTag == 'ext') ? '/.skin_opt_ext/' : '/.skin_opt_lite/';
		if (normRoot.indexOf(wantDirToken) >= 0)
			return src;

		var skinKey:String = sanitizeSkinKey(charId != null && charId.length > 0 ? charId : src.actualId);
		if (skinKey.length == 0) return src;
		var isExt = (modeTag == 'ext');
		var mirrorRoot = mobile.StorageUtil.getModsCacheDirectory()
			+ (isExt ? '.skin_opt_ext/' : '.skin_opt_lite/')
			+ skinKey + '_' + shortPathHash(src.rootDir);
		if (!FileSystem.exists(mirrorRoot + '/.skin_opt_ready'))
			return src;

		var newDef:String = switch (src.kind)
		{
			case 'vslice': resolveDiskFileCaseInsensitive(mirrorRoot, 'data/characters/${src.actualId}.json');
			case 'codename': findCodenameCharXmlPath(mirrorRoot, src.actualId);
			default: resolveDiskFileCaseInsensitive(mirrorRoot, 'characters/${src.actualId}.json');
		};
		if (newDef == null)
			return src;
		return {
			kind: src.kind,
			rootDir: mirrorRoot,
			modFolder: '',
			defPath: newDef,
			actualId: src.actualId
		};
	}

	public static function resolveOptimizedSkinSource(src:SkinSourceInfo, charId:String, ?activeModFolder:String = ''):SkinSourceInfo
	{
		if (src == null || src.kind == 'vanilla' || src.rootDir == null || src.rootDir.length == 0)
			return src;
		var modeTag:String = getRoomOptModeTag();
		if (modeTag.length == 0)
			return src;
		var normRoot = src.rootDir.replace('\\', '/').toLowerCase();
		var wantDirToken = (modeTag == 'ext') ? '/.skin_opt_ext/' : '/.skin_opt_lite/';
		if (normRoot.indexOf(wantDirToken) >= 0)
			return src;

		var skinKey:String = sanitizeSkinKey(charId != null && charId.length > 0 ? charId : src.actualId);
		if (skinKey.length == 0) return src;
		var isExt = (modeTag == 'ext');
		var mirrorRoot = mobile.StorageUtil.getModsCacheDirectory()
			+ (isExt ? '.skin_opt_ext/' : '.skin_opt_lite/')
			+ skinKey + '_' + shortPathHash(src.rootDir);
		var files = collectSkinTransferFilesFromSource(src, charId);
		if (files == null || files.length == 0)
			return src;
		if (!OnlineModSync.prepareOptimizedSkinMirror(src.rootDir, files, mirrorRoot, isExt))
			return src;

		var newDef:String = switch (src.kind)
		{
			case 'vslice': resolveDiskFileCaseInsensitive(mirrorRoot, 'data/characters/${src.actualId}.json');
			case 'codename': findCodenameCharXmlPath(mirrorRoot, src.actualId);
			default: resolveDiskFileCaseInsensitive(mirrorRoot, 'characters/${src.actualId}.json');
		};
		if (newDef == null)
			return src;
		return {
			kind: src.kind,
			rootDir: mirrorRoot,
			modFolder: '',
			defPath: newDef,
			actualId: src.actualId
		};
	}

	public static function spawnSkinCharacter(charId:String, isBf:Bool, ?activeModFolder:String = ''):{char:Character, iconPath:String, rootDir:String, modFolder:String}
	{
		if (charId == null || charId.trim().length == 0) return null;
		var src = findSkinSourceAnywhere(charId, activeModFolder);
		if (src == null) return null;
		src = resolveOptimizedSkinSource(src, charId, activeModFolder);

		var prevBypass = Paths.bypassMods;
		var prevModDir = Mods.currentModDirectory;
		var prevCacheRoot = Mods.onlineModCacheRoot;
		var prevStrict = Mods.onlineStrictCacheOnly;
		var prevAllowed = Mods.onlineManifestAllowed;
		var prevVsForce = VSliceModCompat.onlineForceActive;
		Mods.onlineManifestAllowed = null;

		var ch:Character = null;
		var iconPath:String = null;
		try
		{
			if (src.kind == 'codename')
			{
				ch = spawnCodenamePreviewChar(src.actualId, src.rootDir, isBf);
				if (ch != null)
					iconPath = resolveSkinIconPath(src.rootDir, 'codename', ch.healthIcon);
			}
			else if (src.kind == 'vanilla')
			{
				Paths.bypassMods = true;
				Mods.currentModDirectory = '';
				Mods.onlineModCacheRoot = '';
				Mods.onlineStrictCacheOnly = false;
				VSliceModCompat.onlineForceActive = false;
				ch = new Character(0, 0, src.actualId, isBf);
			}
			else
			{
				Paths.bypassMods = false;
				Mods.currentModDirectory = src.modFolder;
				Mods.onlineModCacheRoot = src.rootDir + '/';
				// keep onlineModCacheRoot top-priority in Paths without hard-blocking shared/base fallback assets
				// so streamed _online_skins/ and.skin_opt_* mirrors never fail with missingCharacter = true
				Mods.onlineStrictCacheOnly = false;
				VSliceModCompat.onlineForceActive = (src.kind == 'vslice');
				ch = new Character(0, 0, src.actualId, isBf);
				if (ch != null && !ch.missingCharacter)
				{
					ch.onlineSoundRootDir = src.rootDir;
					iconPath = resolveSkinIconPath(src.rootDir, src.kind, ch.healthIcon);
				}
			}
		}
		catch (e:Dynamic)
		{
			trace('[OnlineCharPreviewUtil] spawnSkinCharacter($charId) error: $e');
			ch = null;
		}

		Paths.bypassMods = prevBypass;
		Mods.currentModDirectory = prevModDir;
		Mods.onlineModCacheRoot = prevCacheRoot;
		Mods.onlineStrictCacheOnly = prevStrict;
		Mods.onlineManifestAllowed = prevAllowed;
		VSliceModCompat.onlineForceActive = prevVsForce;

		if (ch == null || ch.missingCharacter)
		{
			if (ch != null) try { ch.destroy(); } catch (_:Dynamic) {}
			return null;
		}
		return {char: ch, iconPath: iconPath, rootDir: src.rootDir != null ? src.rootDir : '', modFolder: src.modFolder != null ? src.modFolder : ''};
	}

	public static function collectSkinTransferFiles(charId:String, ?activeModFolder:String = ''):Array<{rel:String, abs:String}>
	{
		var out:Array<{rel:String, abs:String}> = [];
		if (charId == null || charId.trim().length == 0) return out;
		var src = findSkinSourceAnywhere(charId, activeModFolder);
		if (src == null || src.kind == 'vanilla' || src.rootDir == null || src.rootDir.length == 0) return out;
		src = resolveOptimizedSkinSource(src, charId, activeModFolder);
		return collectSkinTransferFilesFromSource(src, charId);
	}

	static function collectSkinTransferFilesFromSource(src:SkinSourceInfo, charId:String):Array<{rel:String, abs:String}>
	{
		var out:Array<{rel:String, abs:String}> = [];
		if (src == null || src.kind == 'vanilla' || src.rootDir == null || src.rootDir.length == 0) return out;

		var skinKey = sanitizeSkinKey(charId);
		if (skinKey.length == 0) return out;
		var prefix = '_online_skins/$skinKey/';
		var seen:Map<String, Bool> = new Map();

		function pushFile(relUnderSkin:String, absPath:String)
		{
			if (absPath == null || relUnderSkin == null || relUnderSkin.length == 0) return;
			if (!FileSystem.exists(absPath) || FileSystem.isDirectory(absPath)) return;
			var fullRel = prefix + relUnderSkin.replace('\\', '/');
			var low = fullRel.toLowerCase();
			if (seen.exists(low)) return;
			seen.set(low, true);
			out.push({rel: fullRel, abs: absPath});
		}

		function pushAtlasDir(absDir:String, relDirUnderSkin:String)
		{
			if (absDir == null || !FileSystem.exists(absDir) || !FileSystem.isDirectory(absDir)) return;
			try
			{
				for (entry in FileSystem.readDirectory(absDir))
				{
					if (entry == null || entry.startsWith('.')) continue;
					var full = absDir + '/' + entry;
					if (FileSystem.isDirectory(full))
						pushAtlasDir(full, relDirUnderSkin + '/' + entry);
					else
						pushFile(relDirUnderSkin + '/' + entry, full);
				}
			}
			catch (_:Dynamic) {}
		}

		function collectImgRef(rawImg:String, subs:Array<String>, isCodename:Bool)
		{
			if (rawImg == null) return;
			var clean = rawImg.trim().replace('\\', '/');
			while (clean.startsWith('/')) clean = clean.substr(1);
			if (clean.toLowerCase().startsWith('images/')) clean = clean.substr(7);
			var low = clean.toLowerCase();
			if (low.endsWith('.png') || low.endsWith('.xml') || low.endsWith('.txt')) clean = clean.substr(0, clean.length - 4);
			while (clean.endsWith('/')) clean = clean.substr(0, clean.length - 1);
			if (clean.length == 0) return;

			if (isCodename)
			{
				var cPng = findFileInCodenameRoot(src.rootDir, 'images/$clean.png');
				var cXml = findFileInCodenameRoot(src.rootDir, 'images/$clean.xml');
				var cTxt = findFileInCodenameRoot(src.rootDir, 'images/$clean.txt');
				if (cPng != null) pushFile('images/$clean.png', cPng);
				if (cXml != null) pushFile('images/$clean.xml', cXml);
				if (cTxt != null) pushFile('images/$clean.txt', cTxt);
				var cAnim = findFileInCodenameRoot(src.rootDir, 'images/$clean/Animation.json');
				if (cAnim != null)
				{
					var normA = cAnim.replace('\\', '/');
					var dirA = normA.substr(0, normA.lastIndexOf('/'));
					pushAtlasDir(dirA, 'images/$clean');
				}
				return;
			}

			for (sp in subs)
			{
				var pPng = resolveDiskFileCaseInsensitive(src.rootDir, sp + 'images/$clean.png');
				var pXml = resolveDiskFileCaseInsensitive(src.rootDir, sp + 'images/$clean.xml');
				var pTxt = resolveDiskFileCaseInsensitive(src.rootDir, sp + 'images/$clean.txt');
				if (pPng != null) pushFile('images/$clean.png', pPng);
				if (pXml != null) pushFile('images/$clean.xml', pXml);
				if (pTxt != null) pushFile('images/$clean.txt', pTxt);
				var pAnim = resolveDiskFileCaseInsensitive(src.rootDir, sp + 'images/$clean/Animation.json');
				if (pAnim != null)
				{
					var normA = pAnim.replace('\\', '/');
					var dirA = normA.substr(0, normA.lastIndexOf('/'));
					pushAtlasDir(dirA, 'images/$clean');
				}
				if (pPng != null || pAnim != null) break;
			}
		}

		try
		{
			if (src.kind == 'psych')
			{
				pushFile('characters/${src.actualId}.json', src.defPath);
				var raw = backend.CoolUtil.stripBom(File.getContent(src.defPath));
				var co:Dynamic = haxe.Json.parse(raw);
				if (co != null)
				{
					if (co.image != null)
					{
						for (part in Std.string(co.image).split(','))
							collectImgRef(part, [''], false);
					}
					var ic:String = (co.healthicon != null && Std.string(co.healthicon).trim().length > 0)
						? Std.string(co.healthicon).trim() : src.actualId;
					var icAbs = resolveSkinIconPath(src.rootDir, 'psych', ic);
					if (icAbs != null) pushFile('images/icons/icon-$ic.png', icAbs);
					if (co.animations != null && Std.isOfType(co.animations, Array))
					{
						for (an in (cast co.animations : Array<Dynamic>))
						{
							if (an == null) continue;
							if (an.vsliceAssetPath != null)
								collectImgRef(VSliceModCompat.stripLibraryPrefix(Std.string(an.vsliceAssetPath)), ['', 'shared/', 'preload/'], false);
							if (an.sound == null) continue;
							var sName = Std.string(an.sound).trim().replace('\\', '/');
							while (sName.startsWith('/')) sName = sName.substr(1);
							if (sName.toLowerCase().startsWith('sounds/')) sName = sName.substr(7);
							if (sName.toLowerCase().endsWith('.ogg') || sName.toLowerCase().endsWith('.wav'))
								sName = sName.substr(0, sName.length - 4);
							if (sName.length == 0) continue;
							for (ext in ['.ogg', '.wav'])
							{
								var sAbs = resolveDiskFileCaseInsensitive(src.rootDir, 'sounds/$sName$ext');
								if (sAbs != null) { pushFile('sounds/$sName$ext', sAbs); break; }
							}
						}
					}
				}
				var lowCid = src.actualId.toLowerCase();
				if (lowCid.indexOf('sserafim') >= 0 || lowCid.indexOf('kazuha') >= 0 || lowCid.indexOf('sakura') >= 0
					|| lowCid.indexOf('yunjin') >= 0 || lowCid.indexOf('chaewon') >= 0 || lowCid.indexOf('eunchae') >= 0)
				{
					for (strip in ['sserafim-lipsync-strip', 'sserafim-lipsync-yunjin-strip'])
					{
						var stAbs = resolveDiskFileCaseInsensitive(src.rootDir, 'images/$strip.png');
						if (stAbs == null) stAbs = resolveDiskFileCaseInsensitive(src.rootDir, 'sserafim/images/$strip.png');
						if (stAbs != null) pushFile('images/$strip.png', stAbs);
					}
				}
			}
			else if (src.kind == 'vslice')
			{
				pushFile('data/characters/${src.actualId}.json', src.defPath);
				var raw = backend.CoolUtil.stripBom(File.getContent(src.defPath));
				var co:Dynamic = haxe.Json.parse(raw);
				if (co != null)
				{
					inline function collectVSliceImg(rawRef:String)
					{
						if (rawRef == null) return;
						var stripped = VSliceModCompat.stripLibraryPrefix(rawRef).trim().replace('\\', '/');
						if (stripped.length == 0) return;
						var prevLen = out.length;
						collectImgRef(stripped, ['', 'shared/', 'preload/'], false);
						if (out.length == prevLen && stripped.toLowerCase().startsWith('characters/'))
							collectImgRef(stripped.substr('characters/'.length), ['', 'shared/', 'preload/'], false);
					}
					var imgField:String = (co.assetPath != null) ? Std.string(co.assetPath) : ((co.image != null) ? Std.string(co.image) : '');
					for (part in imgField.split(','))
						collectVSliceImg(part);
					if (co.animations != null && Std.isOfType(co.animations, Array))
					{
						for (an in (cast co.animations : Array<Dynamic>))
						{
							if (an == null) continue;
							if (an.assetPath != null)
								collectVSliceImg(Std.string(an.assetPath));
							if (an.asset != null)
								collectVSliceImg(Std.string(an.asset));
							if (an.vsliceAssetPath != null)
								collectVSliceImg(Std.string(an.vsliceAssetPath));
						}
					}
					var ic:String = (co.healthIcon != null && co.healthIcon.id != null) ? Std.string(co.healthIcon.id).trim() : src.actualId;
					var icAbs = resolveSkinIconPath(src.rootDir, 'vslice', ic);
					if (icAbs != null) pushFile('images/icons/icon-$ic.png', icAbs);
				}
			}
			else if (src.kind == 'codename')
			{
				pushFile('data/characters/${src.actualId}.xml', src.defPath);
				var rawXml = File.getContent(src.defPath);
				var doc = Xml.parse(rawXml);
				var rootEl = doc.firstElement();
				if (rootEl != null)
				{
					var acc = new Access(rootEl);
					var spriteName:String = acc.x.exists('sprite') ? acc.x.get('sprite').trim() : src.actualId;
					if (spriteName.length == 0) spriteName = src.actualId;
					var prevLen = out.length;
					collectImgRef('characters/$spriteName', [''], true);
					if (out.length == prevLen)
						collectImgRef(spriteName, [''], true);
					var ic:String = acc.x.exists('icon') ? acc.x.get('icon').trim() : src.actualId;
					if (ic.length == 0) ic = src.actualId;
					var icAbs = resolveSkinIconPath(src.rootDir, 'codename', ic);
					if (icAbs != null) pushFile('images/icons/$ic.png', icAbs);
				}
			}
		}
		catch (e:Dynamic)
		{
			trace('[OnlineCharPreviewUtil] collectSkinTransferFiles($charId) error: $e');
		}
		return out;
	}

	public static function resolveCodenameSongChars(rootDir:String, songSlug:String, diff:String):{p1:String, p2:String}
	{
		var out = {p1: '', p2: ''};
		if (rootDir == null || rootDir.length == 0 || songSlug == null || songSlug.trim().length == 0) return out;

		var dLow = (diff != null && diff.trim().length > 0) ? diff.trim().toLowerCase() : 'hard';
		var candidates:Array<String> = [
			'songs/$songSlug/charts/$dLow.json',
			'songs/$songSlug/charts/hard.json',
			'songs/$songSlug/charts/normal.json',
			'songs/${Paths.formatToSongPath(songSlug)}/charts/$dLow.json',
			'songs/${Paths.formatToSongPath(songSlug)}/charts/hard.json',
			'songs/${Paths.formatToSongPath(songSlug)}/charts/normal.json'
		];

		for (rel in candidates)
		{
			var full = findFileInCodenameRoot(rootDir, rel);
			if (full == null) continue;
			try
			{
				var raw = backend.CoolUtil.stripBom(File.getContent(full));
				var parsed:Dynamic = haxe.Json.parse(raw);
				if (parsed != null && Std.isOfType(parsed.strumLines, Array))
				{
					var sls:Array<Dynamic> = cast parsed.strumLines;
					for (sl in sls)
					{
						if (sl == null || !Std.isOfType(sl.characters, Array)) continue;
						var chars:Array<Dynamic> = cast sl.characters;
						if (chars.length == 0 || chars[0] == null) continue;
						var chName = Std.string(chars[0]).trim();
						if (chName.length == 0) continue;
						var pos:String = sl.position != null ? Std.string(sl.position).toLowerCase() : '';
						var typ:Int = sl.type != null ? Std.int(sl.type) : -1;
						if ((pos == 'boyfriend' || pos == 'bf' || typ == 1) && out.p1.length == 0)
							out.p1 = chName;
						else if ((pos == 'dad' || pos == 'opponent' || typ == 0) && out.p2.length == 0)
							out.p2 = chName;
					}
					if (out.p1.length > 0 || out.p2.length > 0)
						return out;
				}
			}
			catch (_:Dynamic) {}
		}
		return out;
	}

	static var _nativeDecodeMutex:sys.thread.Mutex = new sys.thread.Mutex();

	public static function waitIdleDecode()
	{
		_nativeDecodeMutex.acquire();
		_nativeDecodeMutex.release();
	}

	public static function decodeImageSafe(path:String):Image
	{
		if (path == null || path.length == 0 || !FileSystem.exists(path)) return null;
		_nativeDecodeMutex.acquire();
		var img:Image = null;
		try { img = Image.fromFile(path); } catch (_:Dynamic) { img = null; }
		_nativeDecodeMutex.release();
		return img;
	}

	public static function decodeAudioSafe(path:String):lime.media.AudioBuffer
	{
		if (path == null || path.length == 0 || !FileSystem.exists(path)) return null;
		_nativeDecodeMutex.acquire();
		var buf:lime.media.AudioBuffer = null;
		try { buf = Paths.safeAudioBufferFromFile(path); } catch (_:Dynamic) { buf = null; }
		_nativeDecodeMutex.release();
		return buf;
	}

	public static function preDecodeSkinImageOffThread(skinId:String, ?enabledMods:Array<String>):{image:Image, rawKey:String, cacheKey:String, pngPath:String, isCodename:Bool}
	{
		var out = {image: null, rawKey: '', cacheKey: '', pngPath: '', isCodename: false};
		var cleanId:String = (skinId != null && skinId.trim().length > 0) ? skinId.trim() : 'bf';

		function resolvePngForJson(baseDir:String, jsonPath:String, cachePrefix:String):Bool
		{
			if (jsonPath == null || !FileSystem.exists(jsonPath)) return false;
			try
			{
				var co:Dynamic = haxe.Json.parse(File.getContent(jsonPath));
				if (co == null || (co.image == null && co.assetPath == null)) return false;
				var rawField:String = (co.assetPath != null) ? VSliceModCompat.stripLibraryPrefix(Std.string(co.assetPath)) : Std.string(co.image);
				var rawImg = rawField.split(',')[0].trim().replace('\\', '/');
				while (rawImg.startsWith('/')) rawImg = rawImg.substr(1);
				if (rawImg.toLowerCase().startsWith('images/')) rawImg = rawImg.substr(7);
				if (rawImg.toLowerCase().endsWith('.png')) rawImg = rawImg.substr(0, rawImg.length - 4);
				if (rawImg.length == 0) return false;
				var pngAbs = resolveDiskFileCaseInsensitive(baseDir, 'images/' + rawImg + '.png');
				if (pngAbs == null) pngAbs = resolveDiskFileCaseInsensitive(baseDir, 'shared/images/' + rawImg + '.png');
				if (pngAbs == null) pngAbs = resolveDiskFileCaseInsensitive(baseDir, 'preload/images/' + rawImg + '.png');
				if (pngAbs == null && rawImg.toLowerCase().startsWith('characters/'))
				{
					var strippedImg = rawImg.substr('characters/'.length);
					pngAbs = resolveDiskFileCaseInsensitive(baseDir, 'images/' + strippedImg + '.png');
					if (pngAbs == null) pngAbs = resolveDiskFileCaseInsensitive(baseDir, 'shared/images/' + strippedImg + '.png');
					if (pngAbs == null) pngAbs = resolveDiskFileCaseInsensitive(baseDir, 'preload/images/' + strippedImg + '.png');
					if (pngAbs != null) rawImg = strippedImg;
				}
				// Animate Atlas fallback (spritemap1.png / spritemap.png)
				if (pngAbs == null)
				{
					var atlasRoots:Array<String> = [rawImg];
					if (rawImg.toLowerCase().startsWith('characters/'))
						atlasRoots.push(rawImg.substr('characters/'.length));
					for (ar in atlasRoots)
					{
						for (pref in ['images/', 'shared/images/', 'preload/images/'])
						{
							for (sm in ['/spritemap1.png', '/spritemap.png'])
							{
								var cand = resolveDiskFileCaseInsensitive(baseDir, pref + ar + sm);
								if (cand != null && FileSystem.exists(cand))
								{
									pngAbs = cand;
									rawImg = ar + sm.substr(0, sm.length - 4);
									break;
								}
							}
							if (pngAbs != null) break;
						}
						if (pngAbs != null) break;
					}
				}
				if (pngAbs == null || !FileSystem.exists(pngAbs)) return false;
				var img = decodeImageSafe(pngAbs);
				if (img == null) return false;
				out.image = img;
				out.pngPath = pngAbs;
				out.rawKey = 'images/' + rawImg + '.png';
				out.cacheKey = cachePrefix.length > 0 ? (cachePrefix + 'images/' + rawImg + '.png') : ('__base__::images/' + rawImg + '.png');
				return true;
			}
			catch (_:Dynamic) {}
			return false;
		}

		// try custom skin source across enabled mods (honoring active room Lite/Extreme optimization)
		if (cleanId != 'bf')
		{
			var src = findSkinSourceAnywhere(cleanId, '', enabledMods);
			if (src != null)
				src = resolveOptimizedSkinSource(src, cleanId, '');
			if (src != null && src.rootDir != null && src.rootDir.length > 0)
			{
				var rootSlash = src.rootDir.replace('\\', '/');
				if (!rootSlash.endsWith('/')) rootSlash += '/';
				if ((src.kind == 'psych' || src.kind == 'vslice') && src.defPath != null)
				{
					var prefix = '__cache__' + rootSlash + '::' + (src.modFolder != null ? src.modFolder : '') + '::';
					if (resolvePngForJson(rootSlash, src.defPath, prefix))
						return out;
				}
				else if (src.kind == 'codename' && src.defPath != null && FileSystem.exists(src.defPath))
				{
					try
					{
						var rawXml = File.getContent(src.defPath);
						var sprRe = ~/sprite\s*=\s*["']([^"']+)["']/i;
						var sprName = sprRe.match(rawXml) ? sprRe.matched(1).trim() : src.actualId;
						var pngAbs = resolveDiskFileCaseInsensitive(rootSlash, 'images/characters/' + sprName + '.png');
						if (pngAbs == null) pngAbs = resolveDiskFileCaseInsensitive(rootSlash, 'images/' + sprName + '.png');
						if (pngAbs != null && FileSystem.exists(pngAbs))
						{
							var img = decodeImageSafe(pngAbs);
							if (img != null)
							{
								out.image = img;
								out.pngPath = pngAbs;
								out.isCodename = true;
								out.rawKey = 'images/characters/' + sprName + '.png';
								out.cacheKey = 'cne_prev::' + pngAbs;
								return out;
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}
		}

		// fallback / vanilla character under assets/shared/ or assets/base_game/shared/
		var baseDir = 'assets/shared/';
		var baseJson = resolveDiskFileCaseInsensitive(baseDir, 'characters/' + cleanId + '.json');
		if (baseJson == null)
		{
			baseDir = 'assets/base_game/shared/';
			baseJson = resolveDiskFileCaseInsensitive(baseDir, 'characters/' + cleanId + '.json');
		}
		if (baseJson == null)
		{
			baseDir = 'assets/shared/';
			baseJson = resolveDiskFileCaseInsensitive(baseDir, 'characters/bf.json');
		}
		if (baseJson != null)
			resolvePngForJson(baseDir, baseJson, '');
		return out;
	}

	public static function preDecodeSkinSourceOffThread(
		src:SkinSourceInfo,
		charId:String,
		kind:String,
		useMod:String,
		useRoot:String,
		?hotKeys:Map<String, Bool> = null
	):{image:Image, rawKey:String, cacheKey:String, pngPath:String, isCodename:Bool}
	{
		var out = {image: null, rawKey: '', cacheKey: '', pngPath: '', isCodename: false};
		var cleanId:String = (charId != null && charId.trim().length > 0) ? charId.trim() : 'bf';
		var effKind:String = (src != null && src.kind != null && src.kind.length > 0) ? src.kind : kind;
		var effRoot:String = (src != null && src.rootDir != null && src.rootDir.length > 0) ? src.rootDir : (useRoot != null ? useRoot : '');

		function decodeFromJsonPath(baseDir:String, jsonPath:String, cachePrefix:String):Bool
		{
			if (jsonPath == null || !FileSystem.exists(jsonPath)) return false;
			try
			{
				var co:Dynamic = haxe.Json.parse(backend.CoolUtil.stripBom(File.getContent(jsonPath)));
				if (co == null || (co.image == null && co.assetPath == null)) return false;
				var rawField:String = (co.assetPath != null) ? VSliceModCompat.stripLibraryPrefix(Std.string(co.assetPath)) : Std.string(co.image);
				var rawImg = rawField.split(',')[0].trim().replace('\\', '/');
				while (rawImg.startsWith('/')) rawImg = rawImg.substr(1);
				if (rawImg.toLowerCase().startsWith('images/')) rawImg = rawImg.substr(7);
				if (rawImg.toLowerCase().endsWith('.png')) rawImg = rawImg.substr(0, rawImg.length - 4);
				if (rawImg.length == 0) return false;
				var computedCacheKey = cachePrefix.length > 0 ? (cachePrefix + 'images/' + rawImg + '.png') : ('__base__::images/' + rawImg + '.png');
				if (hotKeys != null && hotKeys.exists(computedCacheKey))
				{
					out.rawKey = 'images/' + rawImg + '.png';
					out.cacheKey = computedCacheKey;
					return true;
				}
				var pngAbs = resolveDiskFileCaseInsensitive(baseDir, 'images/' + rawImg + '.png');
				if (pngAbs == null) pngAbs = resolveDiskFileCaseInsensitive(baseDir, 'shared/images/' + rawImg + '.png');
				if (pngAbs == null) pngAbs = resolveDiskFileCaseInsensitive(baseDir, 'preload/images/' + rawImg + '.png');
				if (pngAbs == null && rawImg.toLowerCase().startsWith('characters/'))
				{
					var strippedImg = rawImg.substr('characters/'.length);
					pngAbs = resolveDiskFileCaseInsensitive(baseDir, 'images/' + strippedImg + '.png');
					if (pngAbs == null) pngAbs = resolveDiskFileCaseInsensitive(baseDir, 'shared/images/' + strippedImg + '.png');
					if (pngAbs == null) pngAbs = resolveDiskFileCaseInsensitive(baseDir, 'preload/images/' + strippedImg + '.png');
					if (pngAbs != null) rawImg = strippedImg;
				}
				// Animate Atlas fallback (spritemap1.png / spritemap.png)
				if (pngAbs == null)
				{
					var atlasRoots:Array<String> = [rawImg];
					if (rawImg.toLowerCase().startsWith('characters/'))
						atlasRoots.push(rawImg.substr('characters/'.length));
					for (ar in atlasRoots)
					{
						for (pref in ['images/', 'shared/images/', 'preload/images/'])
						{
							for (sm in ['/spritemap1.png', '/spritemap.png'])
							{
								var cand = resolveDiskFileCaseInsensitive(baseDir, pref + ar + sm);
								if (cand != null && FileSystem.exists(cand))
								{
									pngAbs = cand;
									rawImg = ar + sm.substr(0, sm.length - 4);
									break;
								}
							}
							if (pngAbs != null) break;
						}
						if (pngAbs != null) break;
					}
				}
				if (pngAbs == null || !FileSystem.exists(pngAbs)) return false;
				var img = decodeImageSafe(pngAbs);
				if (img == null) return false;
				out.image = img;
				out.pngPath = pngAbs;
				out.rawKey = 'images/' + rawImg + '.png';
				out.cacheKey = computedCacheKey;
				return true;
			}
			catch (_:Dynamic) {}
			return false;
		}

		if (effKind == 'vanilla' || effRoot.length == 0)
		{
			for (baseDir in ['assets/shared/', 'assets/base_game/shared/', 'assets/full_game/shared/'])
			{
				var baseJson = resolveDiskFileCaseInsensitive(baseDir, 'characters/' + cleanId + '.json');
				if (baseJson != null && decodeFromJsonPath(baseDir, baseJson, ''))
					return out;
			}
			return out;
		}

		var rootSlash = effRoot.replace('\\', '/');
		if (!rootSlash.endsWith('/')) rootSlash += '/';
		var defPath:String = (src != null && src.defPath != null && src.defPath.length > 0) ? src.defPath : null;
		if (effKind == 'codename')
		{
			if (defPath == null) defPath = findCodenameCharXmlPath(rootSlash, cleanId);
			if (defPath != null && FileSystem.exists(defPath))
			{
				try
				{
					var rawXml = File.getContent(defPath);
					var sprRe = ~/sprite\s*=\s*["']([^"']+)["']/i;
					var sprName = sprRe.match(rawXml) ? sprRe.matched(1).trim() : cleanId;
					var pngAbs = resolveDiskFileCaseInsensitive(rootSlash, 'images/characters/' + sprName + '.png');
					if (pngAbs == null) pngAbs = resolveDiskFileCaseInsensitive(rootSlash, 'images/' + sprName + '.png');
					if (pngAbs != null && FileSystem.exists(pngAbs))
					{
						var cneCacheKey = 'cne_prev::' + pngAbs;
						if (hotKeys != null && hotKeys.exists(cneCacheKey))
						{
							out.pngPath = pngAbs;
							out.isCodename = true;
							out.rawKey = 'images/characters/' + sprName + '.png';
							out.cacheKey = cneCacheKey;
							return out;
						}
						var img = decodeImageSafe(pngAbs);
						if (img != null)
						{
							out.image = img;
							out.pngPath = pngAbs;
							out.isCodename = true;
							out.rawKey = 'images/characters/' + sprName + '.png';
							out.cacheKey = cneCacheKey;
							return out;
						}
					}
				}
				catch (_:Dynamic) {}
			}
			return out;
		}

		if (defPath == null)
		{
			defPath = (effKind == 'vslice')
				? resolveDiskFileCaseInsensitive(rootSlash, 'data/characters/' + cleanId + '.json')
				: resolveDiskFileCaseInsensitive(rootSlash, 'characters/' + cleanId + '.json');
		}
		var modStr:String = (useMod != null) ? useMod : '';
		// match Paths.hx:859 exact cacheKey when Mods.onlineModCacheRoot = useRoot + '/'
		var prefix = '__cache__' + rootSlash + '::' + modStr + '::';
		if (defPath != null)
			decodeFromJsonPath(rootSlash, defPath, prefix);
		return out;
	}

	static var _preWarmedSkinKeys:Map<String, String> = new Map();

	public static function markSkinPreWarmed(skinId:String, cacheKey:String)
	{
		var norm:String = (skinId != null && skinId.trim().length > 0) ? skinId.trim().toLowerCase() : 'bf';
		if (cacheKey != null && cacheKey.length > 0)
		{
			if (Lambda.count(_preWarmedSkinKeys) >= 128 && !_preWarmedSkinKeys.exists(norm))
				_preWarmedSkinKeys.clear();
			_preWarmedSkinKeys.set(norm, cacheKey);
		}
	}

	public static function isSkinPreWarmed(skinId:String):Bool
	{
		var norm:String = (skinId != null && skinId.trim().length > 0) ? skinId.trim().toLowerCase() : 'bf';
		var ck:String = _preWarmedSkinKeys.get(norm);
		if (ck != null && Paths.isGraphicValid(Paths.currentTrackedAssets.get(ck)))
			return true;
		if (norm == 'bf' && Paths.isGraphicValid(Paths.currentTrackedAssets.get('__base__::images/BOYFRIEND.png')))
			return true;
		return false;
	}

	public static function injectPreDecodedImage(pre:{image:Image, ?rawKey:String, cacheKey:String, pngPath:String, isCodename:Bool}, ?skinIdForTrack:String)
	{
		if (pre == null || pre.image == null || pre.cacheKey == null || pre.cacheKey.length == 0) return;
		if (Paths.currentTrackedAssets.exists(pre.cacheKey))
		{
			if (skinIdForTrack != null) markSkinPreWarmed(skinIdForTrack, pre.cacheKey);
			return;
		}
		try
		{
			var bmp = BitmapData.fromImage(pre.image);
			if (bmp != null)
			{
				if (pre.isCodename)
				{
					var g = Paths.cacheBitmap(pre.cacheKey, null, bmp, true, pre.cacheKey);
					if (g != null && Paths.isGraphicValid(g) && skinIdForTrack != null)
						markSkinPreWarmed(skinIdForTrack, pre.cacheKey);
				}
				else
				{
					var rKey = (pre.rawKey != null && pre.rawKey.length > 0) ? pre.rawKey : pre.cacheKey;
					var g = Paths.cacheBitmap(rKey, null, bmp, true, pre.cacheKey);
					if (g != null && skinIdForTrack != null) markSkinPreWarmed(skinIdForTrack, pre.cacheKey);
				}
			}
		}
		catch (_:Dynamic) {}
	}
	#end
}
