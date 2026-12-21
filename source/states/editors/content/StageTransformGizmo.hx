package states.editors.content;

import backend.ui.MiuixUI;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.math.FlxMath;
import flixel.math.FlxPoint;
import flixel.text.FlxText;

enum abstract GizmoHandle(Int) to Int
{
	var NONE = -1;
	var BODY = 0;
	var TOP_LEFT = 1;
	var TOP = 2;
	var TOP_RIGHT = 3;
	var RIGHT = 4;
	var BOTTOM_RIGHT = 5;
	var BOTTOM = 6;
	var BOTTOM_LEFT = 7;
	var LEFT = 8;
	var ROTATE = 9;
}

class StageTransformGizmo
{
	public var activeHandle:GizmoHandle = NONE;
	public var lockAspect:Bool = false;
	public var snapAngle:Bool = false;
	public var visible:Bool = true;
	public var isDragging(get, never):Bool;
	inline function get_isDragging():Bool return activeHandle != NONE;

	var hudCam:FlxCamera;
	var borderLines:FlxSpriteGroup;
	var handles:Array<FlxSprite> = []; // indices 1..9 mapped to handles[0..8]
	var rotateStem:FlxSprite;
	public var badgeBg:FlxSprite;
	public var badgeTxt:FlxText;
	static inline var BADGE_W:Int = 204;
	static inline var BADGE_H:Int = 28;

	// drag start snapshot
	var dragStartWorldX:Float = 0;
	var dragStartWorldY:Float = 0;
	var origX:Float = 0;
	var origY:Float = 0;
	var origScaleX:Float = 1;
	var origScaleY:Float = 1;
	var origAngle:Float = 0;
	var origFrameW:Float = 1;
	var origFrameH:Float = 1;
	var origVisW:Float = 1;
	var origVisH:Float = 1;
	var origLeft:Float = 0;
	var origTop:Float = 0;
	var origCenterX:Float = 0;
	var origCenterY:Float = 0;

	public function new(hudCam:FlxCamera)
	{
		this.hudCam = hudCam;
		borderLines = new FlxSpriteGroup();
		for (_ in 0...4)
		{
			var line = new FlxSprite().makeGraphic(1, 1, 0xFF3DA6FF);
			line.alpha = 0.92;
			borderLines.add(line);
		}

		rotateStem = new FlxSprite().makeGraphic(1, 1, 0xFF69D2FF);
		rotateStem.alpha = 0.9;

		// 8 scale handles (TL, T, TR, R, BR, B, BL, L) + 1 rotate handle
		for (i in 0...9)
		{
			var isEdge = (i == 1 || i == 3 || i == 5 || i == 7);
			var isRot = (i == 8);
			var col:Int = isRot ? 0xFFFFB74D : (isEdge ? 0xFF4ADE80 : 0xFFFFFFFF);
			var h = new FlxSprite().makeGraphic(1, 1, col);
			handles.push(h);
		}

		badgeBg = MiuixUI.makeRoundedSprite(0, 0, BADGE_W, BADGE_H, 0xEE141722, 10, 0xFF3DA6FF, 1.5, hudCam);
		badgeBg.visible = false;

		badgeTxt = new FlxText(0, 0, BADGE_W - 8, '', 13);
		badgeTxt.setFormat('_sans', 13, 0xFFF3F6FC, CENTER);
		badgeTxt.bold = true;
		badgeTxt.scrollFactor.set();
		badgeTxt.cameras = [hudCam];
		badgeTxt.visible = false;
	}

	function getSpriteVisualBounds(spr:FlxSprite):{left:Float, top:Float, w:Float, h:Float}
	{
		var fw:Float = (spr.frameWidth > 0) ? spr.frameWidth : spr.width;
		var fh:Float = (spr.frameHeight > 0) ? spr.frameHeight : spr.height;
		var vw = Math.max(4, fw * Math.abs(spr.scale.x));
		var vh = Math.max(4, fh * Math.abs(spr.scale.y));
		var left:Float = spr.x - spr.offset.x + spr.origin.x * (1.0 - Math.abs(spr.scale.x));
		var top:Float = spr.y - spr.offset.y + spr.origin.y * (1.0 - Math.abs(spr.scale.y));
		return {left: left, top: top, w: vw, h: vh};
	}

	function getHandlePositions(b:{left:Float, top:Float, w:Float, h:Float}, camZoom:Float):Array<{x:Float, y:Float}>
	{
		var cx = b.left + b.w * 0.5;
		var cy = b.top + b.h * 0.5;
		var rotStemLen = Math.max(24, 34.0 / Math.max(0.1, camZoom));
		return [
			{x: b.left, y: b.top},                 // 0: top_left
			{x: cx, y: b.top},                     // 1: TOP (vertical squash/stretch)
			{x: b.left + b.w, y: b.top},           // 2: top_right
			{x: b.left + b.w, y: cy},              // 3: RIGHT (horizontal squash/stretch)
			{x: b.left + b.w, y: b.top + b.h},     // 4: bottom_right
			{x: cx, y: b.top + b.h},               // 5: BOTTOM (vertical squash/stretch)
			{x: b.left, y: b.top + b.h},           // 6: bottom_left
			{x: b.left, y: cy},                    // 7: LEFT (horizontal squash/stretch)
			{x: cx, y: b.top - rotStemLen}         // 8: rotate
		];
	}

	function getWorldMouseForScroll(cam:FlxCamera, scrollX:Float, scrollY:Float):FlxPoint
	{
		var sp = FlxG.mouse.getScreenPosition(cam);
		var wx:Float = sp.x + cam.scroll.x * scrollX;
		var wy:Float = sp.y + cam.scroll.y * scrollY;
		sp.put();
		return FlxPoint.weak(wx, wy);
	}

	public function hitTest(spr:FlxSprite, cam:FlxCamera, allowScaleRotate:Bool):GizmoHandle
	{
		if (!visible || spr == null || cam == null) return NONE;
		var b = getSpriteVisualBounds(spr);
		var wm = getWorldMouseForScroll(cam, spr.scrollFactor.x, spr.scrollFactor.y);
		var hitRad:Float = (#if mobile 22.0 #else 13.0 #end) / Math.max(0.1, cam.zoom);

		if (allowScaleRotate)
		{
			var pts = getHandlePositions(b, cam.zoom);
			for (idx in [8, 1, 3, 5, 7, 0, 2, 4, 6])
			{
				var pt = pts[idx];
				if (Math.abs(wm.x - pt.x) <= hitRad && Math.abs(wm.y - pt.y) <= hitRad)
					return cast (idx + 1);
			}
		}

		if (wm.x >= b.left && wm.x <= b.left + b.w && wm.y >= b.top && wm.y <= b.top + b.h)
			return BODY;

		return NONE;
	}

	public function beginDrag(handle:GizmoHandle, spr:FlxSprite, cam:FlxCamera)
	{
		activeHandle = handle;
		if (spr == null || cam == null) { activeHandle = NONE; return; }
		var b = getSpriteVisualBounds(spr);
		var wm = getWorldMouseForScroll(cam, spr.scrollFactor.x, spr.scrollFactor.y);
		dragStartWorldX = wm.x;
		dragStartWorldY = wm.y;
		origX = spr.x;
		origY = spr.y;
		origScaleX = spr.scale.x;
		origScaleY = spr.scale.y;
		origAngle = spr.angle;
		origFrameW = Math.max(1, (spr.frameWidth > 0) ? spr.frameWidth : spr.width);
		origFrameH = Math.max(1, (spr.frameHeight > 0) ? spr.frameHeight : spr.height);
		origVisW = b.w;
		origVisH = b.h;
		origLeft = b.left;
		origTop = b.top;
		origCenterX = b.left + b.w * 0.5;
		origCenterY = b.top + b.h * 0.5;
	}

	public function cancelDrag(
		spr:FlxSprite,
		?onApplyPos:(Float, Float)->Void,
		?onApplyScale:(Float, Float)->Void,
		?onApplyAngle:Float->Void
	)
	{
		if (activeHandle != NONE && spr != null)
		{
			if (onApplyScale != null) onApplyScale(origScaleX, origScaleY);
			if (onApplyPos != null) onApplyPos(origX, origY);
			if (onApplyAngle != null) onApplyAngle(origAngle);
		}
		activeHandle = NONE;
		if (badgeBg != null) badgeBg.visible = false;
		if (badgeTxt != null) badgeTxt.visible = false;
	}

	public function updateDrag(
		spr:FlxSprite,
		cam:FlxCamera,
		onApplyPos:(Float, Float)->Void,
		onApplyScale:(Float, Float)->Void,
		onApplyAngle:Float->Void,
		?formatPosLabel:(Float, Float)->String
	):Bool
	{
		if (activeHandle == NONE || spr == null || cam == null)
		{
			badgeBg.visible = badgeTxt.visible = false;
			return false;
		}

		if (!FlxG.mouse.pressed)
		{
			activeHandle = NONE;
			badgeBg.visible = badgeTxt.visible = false;
			return false;
		}

		var wm = getWorldMouseForScroll(cam, spr.scrollFactor.x, spr.scrollFactor.y);
		var dx:Float = wm.x - dragStartWorldX;
		var dy:Float = wm.y - dragStartWorldY;

		var labelStr = '';

		switch (activeHandle)
		{
			case BODY:
				var nx:Float = Math.round(origX + dx);
				var ny:Float = Math.round(origY + dy);
				onApplyPos(nx, ny);
				labelStr = (formatPosLabel != null) ? formatPosLabel(nx, ny) : 'X: ${Std.int(nx)}   Y: ${Std.int(ny)}';

			case RIGHT:
				var newW = Math.max(8, origVisW + dx);
				var nsx = Math.round((newW / origFrameW) * 100.0) / 100.0;
				onApplyScale(nsx, origScaleY);
				onApplyPos(Math.round(origLeft), Math.round(origTop));
				labelStr = 'Stretch X: ${nsx}  (${Std.int(newW)}x${Std.int(origVisH)})';

			case LEFT:
				var newW = Math.max(8, origVisW - dx);
				var nsx = Math.round((newW / origFrameW) * 100.0) / 100.0;
				var anchoredRight:Float = origLeft + origVisW;
				onApplyScale(nsx, origScaleY);
				onApplyPos(Math.round(anchoredRight - origFrameW * nsx), Math.round(origTop));
				labelStr = 'Stretch X: ${nsx}  (${Std.int(newW)}x${Std.int(origVisH)})';

			case BOTTOM:
				var newH = Math.max(8, origVisH + dy);
				var nsy = Math.round((newH / origFrameH) * 100.0) / 100.0;
				onApplyScale(origScaleX, nsy);
				onApplyPos(Math.round(origLeft), Math.round(origTop));
				labelStr = 'Stretch Y: ${nsy}  (${Std.int(origVisW)}x${Std.int(newH)})';

			case TOP:
				var newH = Math.max(8, origVisH - dy);
				var nsy = Math.round((newH / origFrameH) * 100.0) / 100.0;
				var anchoredBottom:Float = origTop + origVisH;
				onApplyScale(origScaleX, nsy);
				onApplyPos(Math.round(origLeft), Math.round(anchoredBottom - origFrameH * nsy));
				labelStr = 'Stretch Y: ${nsy}  (${Std.int(origVisW)}x${Std.int(newH)})';

			case TOP_LEFT | TOP_RIGHT | BOTTOM_LEFT | BOTTOM_RIGHT:
				var signX:Float = (activeHandle == TOP_LEFT || activeHandle == BOTTOM_LEFT) ? -1 : 1;
				var signY:Float = (activeHandle == TOP_LEFT || activeHandle == TOP_RIGHT) ? -1 : 1;
				var newW = Math.max(8, origVisW + signX * dx);
				var newH = Math.max(8, origVisH + signY * dy);
				var keepProp = lockAspect || FlxG.keys.pressed.SHIFT;
				if (keepProp && origVisW > 0 && origVisH > 0)
				{
					var ratio = Math.max(newW / origVisW, newH / origVisH);
					newW = origVisW * ratio;
					newH = origVisH * ratio;
				}
				var nsx = Math.round((newW / origFrameW) * 100.0) / 100.0;
				var nsy = Math.round((newH / origFrameH) * 100.0) / 100.0;
				var newX:Float = (signX < 0) ? (origLeft + origVisW - origFrameW * nsx) : origLeft;
				var newY:Float = (signY < 0) ? (origTop + origVisH - origFrameH * nsy) : origTop;
				onApplyScale(nsx, nsy);
				onApplyPos(Math.round(newX), Math.round(newY));
				labelStr = 'Scale: ${nsx} x ${nsy}';

			case ROTATE:
				var ang = Math.atan2(wm.y - origCenterY, wm.x - origCenterX) * 180.0 / Math.PI + 90.0;
				while (ang > 180) ang -= 360;
				while (ang < -180) ang += 360;
				if (snapAngle || FlxG.keys.pressed.SHIFT)
					ang = Math.round(ang / 15.0) * 15.0;
				else
					ang = Math.round(ang * 2.0) / 2.0;
				onApplyAngle(ang);
				labelStr = 'Angle: ${ang}°';

			default:
		}

		// anchor floating pill directly next to the pointer in exact 1:1 camHUD pixels
		var hp = FlxG.mouse.getScreenPosition(hudCam);
		var bx:Float = hp.x + 18;
		var by:Float = hp.y - BADGE_H - 14;
		if (bx + BADGE_W > FlxG.width - 10) bx = hp.x - BADGE_W - 18;
		if (by < 62) by = hp.y + 22;
		bx = FlxMath.bound(bx, 10, FlxG.width - BADGE_W - 10);
		by = FlxMath.bound(by, 62, FlxG.height - BADGE_H - 10);
		hp.put();

		badgeTxt.text = labelStr;
		badgeBg.setPosition(bx, by);
		badgeTxt.setPosition(bx + 4, by + 5);
		badgeBg.visible = badgeTxt.visible = (labelStr.length > 0);
		return true;
	}

	public function drawFor(spr:FlxSprite, cam:FlxCamera, allowScaleRotate:Bool)
	{
		if (!visible || spr == null || cam == null) return;
		var b = getSpriteVisualBounds(spr);
		var z = Math.max(0.1, cam.zoom);
		var thick = Std.int(Math.max(2, Math.round(2.5 / z)));
		var handleSz:Int = Std.int(Math.max(8, Math.round((#if mobile 16.0 #else 10.0 #end) / z)));

		for (i => line in borderLines.members)
		{
			line.scrollFactor.set(spr.scrollFactor.x, spr.scrollFactor.y);
			switch (i)
			{
				case 0: line.setPosition(b.left, b.top); line.setGraphicSize(Std.int(b.w), thick);
				case 1: line.setPosition(b.left, b.top + b.h - thick); line.setGraphicSize(Std.int(b.w), thick);
				case 2: line.setPosition(b.left, b.top); line.setGraphicSize(thick, Std.int(b.h));
				case 3: line.setPosition(b.left + b.w - thick, b.top); line.setGraphicSize(thick, Std.int(b.h));
			}
			line.updateHitbox();
		}
		borderLines.draw();

		if (allowScaleRotate)
		{
			var pts = getHandlePositions(b, z);
			var stemLen = Math.max(24, 34.0 / z);
			rotateStem.scrollFactor.set(spr.scrollFactor.x, spr.scrollFactor.y);
			rotateStem.setPosition(b.left + b.w * 0.5 - thick * 0.5, b.top - stemLen);
			rotateStem.setGraphicSize(thick, Std.int(stemLen));
			rotateStem.updateHitbox();
			rotateStem.draw();

			for (i => h in handles)
			{
				var pt = pts[i];
				var sz:Int = (i == 8) ? Std.int(handleSz * 1.2) : handleSz;
				h.scrollFactor.set(spr.scrollFactor.x, spr.scrollFactor.y);
				h.setPosition(pt.x - sz * 0.5, pt.y - sz * 0.5);
				h.setGraphicSize(sz, sz);
				h.updateHitbox();
				h.draw();
			}
		}
	}

	public function destroy()
	{
		borderLines = flixel.util.FlxDestroyUtil.destroy(borderLines);
		rotateStem = flixel.util.FlxDestroyUtil.destroy(rotateStem);
		for (h in handles) if (h != null) h.destroy();
		handles = [];
		badgeBg = flixel.util.FlxDestroyUtil.destroy(badgeBg);
		badgeTxt = flixel.util.FlxDestroyUtil.destroy(badgeTxt);
	}
}
