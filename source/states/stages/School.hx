package states.stages;

import states.stages.objects.*;
import substates.GameOverSubstate;
import cutscenes.DialogueBox;

import openfl.utils.Assets as OpenFlAssets;

class School extends BaseStage
{
	var bgGirls:BackgroundGirls;
	var isErect:Bool = false;

	override function create()
	{
		var _song = PlayState.SONG;
		if(_song.gameOverSound == null || _song.gameOverSound.trim().length < 1) GameOverSubstate.deathSoundName = 'fnf_loss_sfx-pixel';
		if(_song.gameOverLoop == null || _song.gameOverLoop.trim().length < 1) GameOverSubstate.loopSoundName = 'gameOver-pixel';
		if(_song.gameOverEnd == null || _song.gameOverEnd.trim().length < 1) GameOverSubstate.endSoundName = 'gameOverEnd-pixel';
		if(_song.gameOverChar == null || _song.gameOverChar.trim().length < 1) GameOverSubstate.characterName = 'bf-pixel-dead';

		var diff = Difficulty.getString().toLowerCase();
		isErect = (curStage == 'schoolErect' || diff == 'erect' || diff == 'nightmare');
		var prefix:String = (isErect && Paths.image('weeb/erect/weebSky') != null) ? 'weeb/erect/' : 'weeb/';

		var bgSky = new BGSprite(prefix + 'weebSky', -626, -78, 0.2, 0.2);
		bgSky.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
		bgSky.updateHitbox();
		bgSky.antialiasing = false;
		add(bgSky);

		if (Paths.image(prefix + 'weebBackTrees') != null)
		{
			var backTrees = new BGSprite(prefix + 'weebBackTrees', -842, -80, 0.5, 0.5);
			backTrees.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
			backTrees.updateHitbox();
			backTrees.antialiasing = false;
			add(backTrees);
		}

		var bgSchool = new BGSprite(prefix + 'weebSchool', -816, -38, 0.75, 0.75);
		bgSchool.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
		bgSchool.updateHitbox();
		bgSchool.antialiasing = false;
		add(bgSchool);

		var bgStreet = new BGSprite(prefix + 'weebStreet', -662, 6, 1.0, 1.0);
		bgStreet.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
		bgStreet.updateHitbox();
		bgStreet.antialiasing = false;
		add(bgStreet);

		if(!ClientPrefs.data.lowQuality) {
			var fgTrees = new BGSprite(prefix + 'weebTreesBack', -500, 6, 1.0, 1.0);
			fgTrees.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
			fgTrees.updateHitbox();
			fgTrees.antialiasing = false;
			add(fgTrees);
		}

		var bgTrees = new FlxSprite(-806, -1050);
		bgTrees.frames = Paths.getPackerAtlas(prefix + 'weebTrees');
		bgTrees.animation.add('treeLoop', [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18], 12);
		bgTrees.animation.play('treeLoop');
		bgTrees.scrollFactor.set(1.0, 1.0);
		bgTrees.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
		bgTrees.updateHitbox();
		bgTrees.antialiasing = false;
		add(bgTrees);

		if(!ClientPrefs.data.lowQuality) {
			var treeLeaves = new BGSprite(prefix + 'petals', -20, -40, 0.85, 0.85, ['PETALS ALL'], true);
			treeLeaves.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
			treeLeaves.updateHitbox();
			treeLeaves.antialiasing = false;
			add(treeLeaves);

			if (!isErect)
			{
				bgGirls = new BackgroundGirls(-646, 222);
				bgGirls.scrollFactor.set(1.0, 1.0);
				add(bgGirls);
			}
		}
		setDefaultGF('gf-pixel');

		var isPicoMixSchool = (isErect && (songName == 'senpai' || songName == 'roses')
			&& (PlayState.SONG.player1 == 'pico-pixel' || backend.VSliceModCompat.activeSongVariation == 'pico'));

		switch (songName)
		{
			case 'senpai':
				if ((isStoryMode || isPicoMixSchool) && !seenCutscene && !PlayState.chartingMode)
				{
					FlxG.sound.playMusic(Paths.music('Lunchbox'), 0);
					FlxG.sound.music.fadeIn(1, 0, 0.8);
				}
			case 'roses':
				if ((isStoryMode || isPicoMixSchool) && !seenCutscene && !PlayState.chartingMode)
					FlxG.sound.play(Paths.sound('ANGRY_TEXT_BOX'));
		}
		if((isStoryMode || isPicoMixSchool) && !seenCutscene && !PlayState.chartingMode)
		{
			if(songName == 'roses' && !isPicoMixSchool) FlxG.sound.play(Paths.sound('ANGRY'));
			initDoof(isPicoMixSchool);
			setStartCallback(schoolIntro);
		}
	}

	override function createPost()
	{
		if (isErect)
		{
			if (songName == 'roses' && bgGirls != null)
				bgGirls.swapDanceType();
		}

		if (isErect && ClientPrefs.data.shaders)
		{
			inline function makeSchoolRim(b:Float, h:Float, c:Float, s:Float, col:FlxColor, dist:Float, thr:Float, maskPath:String, spr:flixel.FlxSprite):backend.VSliceModCompat.VSliceDropShadowShader
			{
				var sh = new backend.VSliceModCompat.VSliceDropShadowShader();
				sh.setAdjustColor(b, h, c, s);
				sh.color = col;
				sh.distance = dist;
				sh.threshold = thr;
				sh.angle = 90;
				sh.attachedSprite = spr;
				sh.loadAltMask(maskPath);
				sh.maskThreshold = 1;
				sh.useAltMask = true;
				return sh;
			}
			if (boyfriend != null)
			{
				var bfMask = (boyfriend.curCharacter != null && boyfriend.curCharacter.toLowerCase().indexOf('pico') >= 0) ? 'weeb/erect/masks/picoPixel_mask' : 'weeb/erect/masks/bfPixel_mask';
				boyfriend.shader = makeSchoolRim(-66, -10, 24, -23, 0xFF52351d, 5, 0.1, bfMask, boyfriend);
			}
			if (dad != null)
				dad.shader = makeSchoolRim(-66, -10, 24, -23, 0xFF52351d, 5, 0.1, 'weeb/erect/masks/senpai_mask', dad);
			if (gf != null)
			{
				var gfMask = (gf.curCharacter != null && gf.curCharacter.toLowerCase().indexOf('nene') >= 0) ? 'weeb/erect/masks/nenePixel_mask' : 'weeb/erect/masks/gfPixel_mask';
				gf.shader = makeSchoolRim(-42, -10, 5, -25, 0xFF52351d, 3, 0.3, gfMask, gf);
			}
		}
	}

	override function beatHit()
	{
		if(bgGirls != null) bgGirls.dance();
	}

	// For events
	override function eventCalled(eventName:String, value1:String, value2:String, flValue1:Null<Float>, flValue2:Null<Float>, strumTime:Float)
	{
		switch(eventName)
		{
			case "BG Freaks Expression":
				if(bgGirls != null) bgGirls.swapDanceType();
		}
	}

	var doof:DialogueBox = null;
	function initDoof(isPicoMix:Bool = false)
	{
		var file:String = isPicoMix
			? Paths.txt('$songName/${songName}PicoDialogue')
			: Paths.txt('$songName/${songName}Dialogue_${ClientPrefs.data.language}'); //Checks for vanilla/Senpai dialogue
		#if MODS_ALLOWED
		if (!FileSystem.exists(file) && !OpenFlAssets.exists(file))
		#else
		if (!OpenFlAssets.exists(file))
		#end
		{
			file = Paths.txt('$songName/${songName}Dialogue');
		}

		#if MODS_ALLOWED
		if (!FileSystem.exists(file) && !OpenFlAssets.exists(file))
		#else
		if (!OpenFlAssets.exists(file))
		#end
		{
			startCountdown();
			return;
		}

		doof = new DialogueBox(false, CoolUtil.coolTextFile(file));
		doof.cameras = [camHUD];
		doof.scrollFactor.set();
		doof.finishThing = startCountdown;
		doof.nextDialogueThing = PlayState.instance.startNextDialogue;
		doof.skipDialogueThing = PlayState.instance.skipDialogue;
	}
	
	function schoolIntro()
	{
		inCutscene = true;
		if (songName != 'senpai')
		{
			if (doof != null)
				add(doof);
			else
				startCountdown();
			return;
		}

		var black = new FlxSprite(-100, -100).makeGraphic(FlxG.width * 2, FlxG.height * 2, FlxColor.BLACK);
		black.scrollFactor.set();
		add(black);

		new FlxTimer().start(0.3, function(tmr:FlxTimer)
		{
			black.alpha -= 0.15;

			if (black.alpha <= 0)
			{
				if (doof != null)
					add(doof);
				else
					startCountdown();

				remove(black);
				black.destroy();
			}
			else tmr.reset(0.3);
		});
	}
}