package states.stages;

import openfl.display.BitmapData;
import openfl.geom.Rectangle;
import flixel.graphics.FlxGraphic;
import states.stages.objects.*;

class Mall extends BaseStage
{
	var upperBoppers:BGSprite;
	var bottomBoppers:MallCrowd;
	var erectBottomBoppers:FlxAnimate;
	var santa:BGSprite;
	var isErect:Bool = false;

	override function create()
	{
		var diff = Difficulty.getString().toLowerCase();
		isErect = (curStage == 'mallErect' || diff == 'erect' || diff == 'nightmare');
		var hasErectAssets:Bool = (isErect && Paths.image('christmas/erect/bgWalls') != null);

		var domeBackdrop = new FlxSprite(-3500, -2000).makeGraphic(9000, 5000, hasErectAssets ? 0xFF125B79 : 0xFF3C55CA);
		domeBackdrop.scrollFactor.set(0, 0);
		add(domeBackdrop);

		var bg = new BGSprite(hasErectAssets ? 'christmas/erect/bgWalls' : 'christmas/bgWalls', hasErectAssets ? -726 : -630, hasErectAssets ? -566 : -492, 0.2, 0.2);
		var bgScale:Float = hasErectAssets ? 0.9 : 0.8;
		bg.scale.set(bgScale, bgScale);
		bg.updateHitbox();
		addHorizontalColumnExtensions(bg, 24, 3078, 2600, hasErectAssets ? 0xFFF2F7F6 : 0xFFC9F4F9);
		add(bg);

		if(!ClientPrefs.data.lowQuality) {
			upperBoppers = new BGSprite(
				hasErectAssets ? 'christmas/erect/upperBop' : 'christmas/upperBop',
				hasErectAssets ? -374 : -396,
				-98,
				0.28,
				0.28,
				[hasErectAssets ? 'upperBop' : 'Upper Crowd Bob']
			);
			upperBoppers.scale.set(0.85, 0.85);
			upperBoppers.updateHitbox();
			add(upperBoppers);

			var bgEscalator = new BGSprite(hasErectAssets ? 'christmas/erect/bgEscalator' : 'christmas/bgEscalator', -1100, -540, 0.3, 0.3);
			bgEscalator.scale.set(0.9, 0.9);
			bgEscalator.updateHitbox();
			add(bgEscalator);
		}

		var tree = new BGSprite(hasErectAssets ? 'christmas/erect/christmasTree' : 'christmas/christmasTree', 370, -250, 0.40, 0.40);
		add(tree);

		if (hasErectAssets && !ClientPrefs.data.lowQuality && Paths.image('christmas/erect/white') != null)
		{
			var fog = new BGSprite('christmas/erect/white', -1000, 100, 0.85, 0.85);
			fog.scale.set(0.9, 0.9);
			fog.updateHitbox();
			add(fog);
		}

		if (hasErectAssets)
		{
			erectBottomBoppers = new FlxAnimate(-300, -200);
			erectBottomBoppers.showPivot = false;
			Paths.loadAnimateAtlas(erectBottomBoppers, 'christmas/erect/bottomBop');
			if (erectBottomBoppers.anim.curInstance != null)
			{
				var mx:Float = (erectBottomBoppers.anim.stageInstance != null && erectBottomBoppers.anim.stageInstance.matrix != null) ? erectBottomBoppers.anim.stageInstance.matrix.tx : 0;
				var my:Float = (erectBottomBoppers.anim.stageInstance != null && erectBottomBoppers.anim.stageInstance.matrix != null) ? erectBottomBoppers.anim.stageInstance.matrix.ty : 0;
				erectBottomBoppers.anim.addBySymbol('idle', 'BOPPERS_EXPORT', 24, false, mx, my);
				erectBottomBoppers.anim.play('idle', true);
			}
			erectBottomBoppers.scrollFactor.set(0.9, 0.9);
			erectBottomBoppers.antialiasing = ClientPrefs.data.antialiasing;
			add(erectBottomBoppers);
		}
		else
		{
			bottomBoppers = new MallCrowd(-300, 120);
			add(bottomBoppers);
		}

		var fgScaleX:Float = hasErectAssets ? 1.1 : 1.0;
		var fgX:Float = hasErectAssets ? -1350 : -1150;
		var fgSnow = new BGSprite('christmas/fgSnow', fgX, 680);
		fgSnow.scale.set(fgScaleX, 1.0);
		fgSnow.updateHitbox();

		var snowFill:Int = 0xFFF3F4F5;
		var snowBmpRes = objects.VSliceSustainTrail.resolveReadableBitmap(fgSnow.graphic);
		var snowBmp:BitmapData = snowBmpRes.bmp;
		if (snowBmp != null && snowBmp.image != null && snowBmp.image.data != null && snowBmp.width > 0 && snowBmp.height > 0)
		{
			var px:Int = snowBmp.getPixel32(Std.int(snowBmp.width * 0.5), Std.int(Math.min(snowBmp.height - 1, 200)));
			if (((px >>> 24) & 0xFF) > 200)
				snowFill = px | 0xFF000000;
		}
		if (snowBmpRes.owned && snowBmp != null)
			try { snowBmp.dispose(); } catch (_:Dynamic) {}

		var snowUnder = new FlxSprite(-4500, 800).makeGraphic(10500, 3000, snowFill);
		snowUnder.scrollFactor.set(1.0, 1.0);
		add(snowUnder);

		// mirrored un-stretched snow wings extend the contour for 20:9 / ultrawide screens
		var snowOverlap = 2.0 * fgScaleX;
		var fgSnowLeft = new BGSprite('christmas/fgSnow', fgX - fgSnow.width + snowOverlap, 680);
		fgSnowLeft.flipX = true;
		fgSnowLeft.scale.set(fgScaleX, 1.0);
		fgSnowLeft.updateHitbox();
		add(fgSnowLeft);

		var fgSnowRight = new BGSprite('christmas/fgSnow', fgX + fgSnow.width - snowOverlap, 680);
		fgSnowRight.flipX = true;
		fgSnowRight.scale.set(fgScaleX, 1.0);
		fgSnowRight.updateHitbox();
		add(fgSnowRight);

		add(fgSnow);

		santa = new BGSprite('christmas/santa', -840, 150, 1, 1, ['santa idle in fear']);
		add(santa);
		Paths.sound('Lights_Shut_off');
		setDefaultGF('gf-christmas');

		if(isStoryMode && !seenCutscene)
			setEndCallback(eggnogEndCutscene);
	}

	function addHorizontalColumnExtensions(src:FlxSprite, leftSampleX:Int, rightSampleX:Int, extendWidth:Int, bottomFillColor:Int)
	{
		if (src == null || src.graphic == null) return;
		var res = objects.VSliceSustainTrail.resolveReadableBitmap(src.graphic);
		var bmp:BitmapData = res.bmp;
		if (bmp == null || bmp.image == null || bmp.image.data == null)
		{
			if (res.owned && bmp != null) try { bmp.dispose(); } catch (_:Dynamic) {}
			return;
		}
		var w:Int = bmp.width;
		var h:Int = bmp.height;
		if (w < 4 || h < 4)
		{
			if (res.owned) try { bmp.dispose(); } catch (_:Dynamic) {}
			return;
		}

		var sxL = Std.int(Math.max(0, Math.min(w - 1, leftSampleX)));
		var sxR = Std.int(Math.max(0, Math.min(w - 1, rightSampleX)));
		var overlapPx = 24.0;

		var leftSpr:FlxSprite = buildColumnStretchSprite(bmp, sxL, h, extendWidth + overlapPx, src.scale.y, bottomFillColor);
		if (leftSpr != null)
		{
			leftSpr.setPosition(src.x + sxL * src.scale.x - extendWidth, src.y);
			leftSpr.scrollFactor.set(src.scrollFactor.x, src.scrollFactor.y);
			leftSpr.antialiasing = src.antialiasing;
			add(leftSpr);
		}

		var rightSpr:FlxSprite = buildColumnStretchSprite(bmp, sxR, h, extendWidth + overlapPx, src.scale.y, bottomFillColor);
		if (rightSpr != null)
		{
			rightSpr.setPosition(src.x + sxR * src.scale.x - overlapPx, src.y);
			rightSpr.scrollFactor.set(src.scrollFactor.x, src.scrollFactor.y);
			rightSpr.antialiasing = src.antialiasing;
			add(rightSpr);
		}

		if (bottomFillColor != FlxColor.TRANSPARENT)
		{
			var bottomY:Float = src.y + h * src.scale.y - 4;
			var bottomFill = new FlxSprite(src.x - extendWidth, bottomY).makeGraphic(1, 1, bottomFillColor);
			bottomFill.scale.set(Std.int(w * src.scale.x + extendWidth * 2), 2000);
			bottomFill.updateHitbox();
			bottomFill.scrollFactor.set(src.scrollFactor.x, src.scrollFactor.y);
			add(bottomFill);
		}
		if (res.owned) try { bmp.dispose(); } catch (_:Dynamic) {}
	}

	function buildColumnStretchSprite(srcBmp:BitmapData, sampleX:Int, h:Int, targetWidth:Float, scaleY:Float, fallbackFill:Int):FlxSprite
	{
		var tileW = 64;
		var stripBmp = new BitmapData(tileW, h, true, 0x00000000);
		var rowRect = new Rectangle(0, 0, tileW, 1);
		for (y in 0...h)
		{
			rowRect.y = y;
			var px:Int = srcBmp.getPixel32(sampleX, y);
			if (((px >>> 24) & 0xFF) == 0 && fallbackFill != FlxColor.TRANSPARENT && y > h * 0.7)
				px = fallbackFill;
			stripBmp.fillRect(rowRect, px);
		}
		var graphic:FlxGraphic = FlxGraphic.fromBitmapData(stripBmp, false, null, false);
		var spr = new FlxSprite().loadGraphic(graphic);
		spr.origin.set(0, 0);
		spr.offset.set(0, 0);
		spr.scale.set(targetWidth / tileW, scaleY);
		spr.width = targetWidth;
		spr.height = h * scaleY;
		return spr;
	}

	override function createPost()
	{
		if (gf != null)
			gf.scrollFactor.set(1.0, 1.0);

		if (isErect && ClientPrefs.data.shaders)
		{
			var erectShader = new shaders.AdjustColorShader(5, 20, 0, 0);
			if (boyfriend != null) boyfriend.shader = erectShader;
			if (dad != null) dad.shader = erectShader;
			if (gf != null) gf.shader = erectShader;
			if (santa != null) santa.shader = erectShader;
			if (erectBottomBoppers != null) erectBottomBoppers.shader = new shaders.AdjustColorShader(15, 0, 20, 0);
			else if (bottomBoppers != null) bottomBoppers.shader = new shaders.AdjustColorShader(15, 0, 20, 0);
		}
	}

	override function countdownTick(count:Countdown, num:Int) everyoneDance();
	override function beatHit() everyoneDance();

	override function eventCalled(eventName:String, value1:String, value2:String, flValue1:Null<Float>, flValue2:Null<Float>, strumTime:Float)
	{
		switch(eventName)
		{
			case "Hey!":
				switch(value1.toLowerCase().trim()) {
					case 'bf' | 'boyfriend' | '0':
						return;
				}
				if (bottomBoppers != null)
				{
					bottomBoppers.animation.play('hey', true);
					bottomBoppers.heyTimer = flValue2;
				}
		}
	}

	function everyoneDance()
	{
		if(!ClientPrefs.data.lowQuality && upperBoppers != null)
			upperBoppers.dance(true);

		if (erectBottomBoppers != null && erectBottomBoppers.anim.curInstance != null)
			erectBottomBoppers.anim.play('idle', true);
		if (bottomBoppers != null)
			bottomBoppers.dance(true);
		if (santa != null)
			santa.dance(true);
	}

	function eggnogEndCutscene()
	{
		if(PlayState.storyPlaylist[1] == null)
		{
			endSong();
			return;
		}

		var nextSong = Paths.formatToSongPath(PlayState.storyPlaylist[1]);
		if(nextSong == 'winter-horrorland')
		{
			FlxG.sound.play(Paths.sound('Lights_Shut_off'));

			var blackShit = new FlxSprite(-FlxG.width * FlxG.camera.zoom,
				-FlxG.height * FlxG.camera.zoom).makeGraphic(1, 1, FlxColor.BLACK);
			blackShit.scale.set(FlxG.width * 3, FlxG.height * 3);
			blackShit.updateHitbox();
			blackShit.scrollFactor.set();
			add(blackShit);
			camHUD.visible = false;

			inCutscene = true;
			canPause = false;

			new FlxTimer().start(1.5, function(tmr:FlxTimer) {
				endSong();
			});
		}
		else endSong();
	}
}
