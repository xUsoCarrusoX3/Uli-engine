package states.editors.content;

import flixel.FlxCamera;
import flixel.FlxSprite;
import flixel.group.FlxSpriteGroup;
import flixel.text.FlxText;
import flixel.util.FlxDestroyUtil;

class StageCameraPreviewOverlay
{
	public var showFrames:Bool = true;
	public var aspectMode:Int = 2;
	public var showWidescreen209(get, set):Bool;
	inline function get_showWidescreen209():Bool return aspectMode != 0;
	inline function set_showWidescreen209(v:Bool):Bool { aspectMode = v ? 2 : 0; return v; }
	public var showAllTargets:Bool = false;

	var maskBars:FlxSpriteGroup;
	var frame169:FlxSpriteGroup;
	var frame209:FlxSpriteGroup;
	var crossH:FlxSprite;
	var crossV:FlxSprite;
	var tagLabel:FlxText;
	var aspectBadge:FlxText;

	public function new()
	{
		maskBars = new FlxSpriteGroup();
		for (_ in 0...4)
		{
			var bar = new FlxSprite().makeGraphic(1, 1, 0xFF05070E);
			bar.alpha = 0.56;
			bar.scrollFactor.set(1, 1);
			maskBars.add(bar);
		}

		frame169 = new FlxSpriteGroup();
		frame209 = new FlxSpriteGroup();
		for (_ in 0...4)
		{
			var l16 = new FlxSprite().makeGraphic(1, 1, 0xFFFFFFFF);
			l16.scrollFactor.set(1, 1);
			frame169.add(l16);

			var l20 = new FlxSprite().makeGraphic(1, 1, 0xFF38BDF8);
			l20.scrollFactor.set(1, 1);
			frame209.add(l20);
		}

		crossH = new FlxSprite().makeGraphic(1, 1, 0xFFFFFFFF);
		crossV = new FlxSprite().makeGraphic(1, 1, 0xFFFFFFFF);
		crossH.scrollFactor.set(1, 1);
		crossV.scrollFactor.set(1, 1);

		tagLabel = new FlxText(0, 0, 420, '', 20);
		tagLabel.setFormat('_sans', 20, 0xFFFFFFFF, LEFT, OUTLINE_FAST, 0xFF000000);
		tagLabel.bold = true;
		tagLabel.scrollFactor.set(1, 1);

		aspectBadge = new FlxText(0, 0, 260, '', 16);
		aspectBadge.setFormat('_sans', 16, 0xFF38BDF8, LEFT, OUTLINE_FAST, 0xFF000000);
		aspectBadge.bold = true;
		aspectBadge.scrollFactor.set(1, 1);
	}

	public function getAspectLabel():String
	{
		return switch (aspectMode)
		{
			case 1: '20:9 Mobile';
			case 2: '16:9 + 20:9';
			default: '16:9 PC';
		};
	}

	public function drawFrameFor(
		cam:FlxCamera,
		centerX:Float,
		centerY:Float,
		defaultZoom:Float,
		label:String,
		color:Int,
		drawOuterMask:Bool = true
	)
	{
		if (!showFrames || cam == null) return;
		var dz = Math.max(0.1, defaultZoom);
		var viewZ = Math.max(0.1, cam.zoom);
		var thick = Std.int(Math.max(2, Math.round(3.0 / viewZ)));

		var w16 = 1280.0 / dz;
		var h16 = 720.0 / dz;
		var left16 = centerX - w16 * 0.5;
		var top16 = centerY - h16 * 0.5;

		var w20 = 1600.0 / dz;
		var left20 = centerX - w20 * 0.5;

		// in mobile 20:9 focus mode (single target), dim everything outside the exact 20:9 phone viewport
		// so PC creators immediately see any black gaps or off-edge walls a mobile player would see
		if (drawOuterMask && !showAllTargets && aspectMode == 1)
		{
			var pad:Float = 6000;
			for (i => bar in maskBars.members)
			{
				switch (i)
				{
					case 0: bar.setPosition(left20 - pad, top16 - pad); bar.setGraphicSize(Std.int(w20 + pad * 2), Std.int(pad)); // top
					case 1: bar.setPosition(left20 - pad, top16 + h16); bar.setGraphicSize(Std.int(w20 + pad * 2), Std.int(pad)); // bottom
					case 2: bar.setPosition(left20 - pad, top16); bar.setGraphicSize(Std.int(pad), Std.int(h16)); // left
					case 3: bar.setPosition(left20 + w20, top16); bar.setGraphicSize(Std.int(pad), Std.int(h16)); // right
				}
				bar.updateHitbox();
			}
			maskBars.draw();
		}

		// mobile 20:9 ultrawide frame (1600/dz x 720/dz)
		if (aspectMode == 1 || aspectMode == 2)
		{
			var isPrimary20 = (aspectMode == 1);
			var t20 = Std.int(Math.max(2, Math.round((isPrimary20 ? 3.5 : 2.2) / viewZ)));
			var col20:Int = isPrimary20 ? 0xFF38BDF8 : color;
			for (i => l in frame209.members)
			{
				l.color = col20;
				l.alpha = isPrimary20 ? 0.96 : 0.52;
				switch (i)
				{
					case 0: l.setPosition(left20, top16); l.setGraphicSize(Std.int(w20), t20);
					case 1: l.setPosition(left20, top16 + h16 - t20); l.setGraphicSize(Std.int(w20), t20);
					case 2: l.setPosition(left20, top16); l.setGraphicSize(t20, Std.int(h16));
					case 3: l.setPosition(left20 + w20 - t20, top16); l.setGraphicSize(t20, Std.int(h16));
				}
				l.updateHitbox();
			}
			frame209.draw();
		}

		// standard 16:9 gameplay camera frame (1280/dz x 720/dz)
		if (aspectMode == 0 || aspectMode == 2)
		{
			for (i => l in frame169.members)
			{
				l.color = color;
				l.alpha = (aspectMode == 0) ? 0.92 : 0.78;
				switch (i)
				{
					case 0: l.setPosition(left16, top16); l.setGraphicSize(Std.int(w16), thick);
					case 1: l.setPosition(left16, top16 + h16 - thick); l.setGraphicSize(Std.int(w16), thick);
					case 2: l.setPosition(left16, top16); l.setGraphicSize(thick, Std.int(h16));
					case 3: l.setPosition(left16 + w16 - thick, top16); l.setGraphicSize(thick, Std.int(h16));
				}
				l.updateHitbox();
			}
			frame169.draw();
		}

		var cLen = Std.int(Math.max(16, Math.round(24.0 / viewZ)));
		crossH.color = color;
		crossH.setPosition(centerX - cLen * 0.5, centerY - thick * 0.5);
		crossH.setGraphicSize(cLen, thick);
		crossH.updateHitbox();
		crossH.draw();

		crossV.color = color;
		crossV.setPosition(centerX - thick * 0.5, centerY - cLen * 0.5);
		crossV.setGraphicSize(thick, cLen);
		crossV.updateHitbox();
		crossV.draw();

		// labels anchored to active frame top-left
		var txtScale = Math.max(0.75, 1.0 / viewZ);
		var modeTag:String = (aspectMode == 1) ? '20:9 MOBILE' : (aspectMode == 2 ? '16:9 + 20:9' : '16:9');
		tagLabel.text = '$label  •  $modeTag  (${Math.round(dz * 100) / 100.0}x)';
		tagLabel.color = (aspectMode == 1) ? 0xFF38BDF8 : color;
		tagLabel.scale.set(txtScale, txtScale);
		var anchorLeft:Float = (aspectMode == 1) ? left20 : left16;
		tagLabel.setPosition(anchorLeft + 12 * txtScale, top16 + 10 * txtScale);
		tagLabel.draw();

		if (aspectMode == 2)
		{
			aspectBadge.text = '20:9 MOBILE EDGE';
			aspectBadge.scale.set(txtScale * 0.85, txtScale * 0.85);
			aspectBadge.setPosition(left20 + 10 * txtScale, top16 + h16 - 28 * txtScale);
			aspectBadge.draw();
		}
	}

	public function destroy()
	{
		maskBars = FlxDestroyUtil.destroy(maskBars);
		frame169 = FlxDestroyUtil.destroy(frame169);
		frame209 = FlxDestroyUtil.destroy(frame209);
		crossH = FlxDestroyUtil.destroy(crossH);
		crossV = FlxDestroyUtil.destroy(crossV);
		tagLabel = FlxDestroyUtil.destroy(tagLabel);
		aspectBadge = FlxDestroyUtil.destroy(aspectBadge);
	}
}
