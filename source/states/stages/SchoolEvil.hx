package states.stages;

import flixel.addons.effects.FlxTrail;
import shaders.WiggleEffect;
import states.stages.objects.*;
import substates.GameOverSubstate;
import cutscenes.DialogueBox;
import openfl.utils.Assets as OpenFlAssets;

class SchoolEvil extends BaseStage
{
	var isErect:Bool = false;
	var wiggleShaders:Array<WiggleEffect> = [];

	private function makeWiggle(amp:Float):WiggleEffect
	{
		var w = new WiggleEffect();
		w.effectType = DREAMY;
		w.waveSpeed = 2;
		w.waveFrequency = 4;
		w.waveAmplitude = amp;
		wiggleShaders.push(w);
		return w;
	}

	override function create()
	{
		var _song = PlayState.SONG;
		if(_song.gameOverSound == null || _song.gameOverSound.trim().length < 1) GameOverSubstate.deathSoundName = 'fnf_loss_sfx-pixel';
		if(_song.gameOverLoop == null || _song.gameOverLoop.trim().length < 1) GameOverSubstate.loopSoundName = 'gameOver-pixel';
		if(_song.gameOverEnd == null || _song.gameOverEnd.trim().length < 1) GameOverSubstate.endSoundName = 'gameOverEnd-pixel';
		if(_song.gameOverChar == null || _song.gameOverChar.trim().length < 1) GameOverSubstate.characterName = 'bf-pixel-dead';

		var diff = Difficulty.getString().toLowerCase();
		isErect = (curStage == 'schoolEvilErect' || diff == 'erect' || diff == 'nightmare');

		var solidBG = new FlxSprite(-1500, -1000).makeGraphic(5000, 3500, FlxColor.BLACK);
		solidBG.scrollFactor.set(0, 0);
		add(solidBG);

		if (isErect && Paths.image('weeb/erect/evil/weebSchool') != null)
		{
			var backSpikes = new BGSprite('weeb/erect/evil/weebBackSpikes', -842, -180, 0.5, 0.5);
			backSpikes.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
			backSpikes.updateHitbox();
			backSpikes.antialiasing = false;
			if (ClientPrefs.data.shaders) backSpikes.shader = makeWiggle(0.011).shader;
			add(backSpikes);

			var school = new BGSprite('weeb/erect/evil/weebSchool', -816, -38, 0.75, 0.75);
			school.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
			school.updateHitbox();
			school.antialiasing = false;
			if (ClientPrefs.data.shaders) school.shader = makeWiggle(0.017).shader;
			add(school);

			var backSpike = new BGSprite('weeb/erect/evil/backSpike', 1416, 464, 0.85, 0.85);
			backSpike.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
			backSpike.updateHitbox();
			backSpike.antialiasing = false;
			if (ClientPrefs.data.shaders) backSpike.shader = makeWiggle(0.01).shader;
			add(backSpike);

			var evilStreet = new BGSprite('weeb/erect/evil/weebStreet', -662, 6, 1.0, 1.0);
			evilStreet.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
			evilStreet.updateHitbox();
			evilStreet.antialiasing = false;
			if (ClientPrefs.data.shaders) evilStreet.shader = makeWiggle(0.007).shader;
			add(evilStreet);
		}
		else if (Paths.image('weeb/evil/weebSchool') != null)
		{
			var backTrees = new BGSprite('weeb/evil/weebBackTrees', -842, -80, 0.5, 0.5);
			backTrees.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
			backTrees.updateHitbox();
			backTrees.antialiasing = false;
			if (ClientPrefs.data.shaders) backTrees.shader = makeWiggle(0.011).shader;
			add(backTrees);

			var school = new BGSprite('weeb/evil/weebSchool', -816, -38, 0.75, 0.75);
			school.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
			school.updateHitbox();
			school.antialiasing = false;
			if (ClientPrefs.data.shaders) school.shader = makeWiggle(0.017).shader;
			add(school);

			var street = new BGSprite('weeb/evil/weebStreet', -662, 6, 1.0, 1.0);
			street.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
			street.updateHitbox();
			street.antialiasing = false;
			if (ClientPrefs.data.shaders) street.shader = makeWiggle(0.007).shader;
			add(street);

			var trees = new BGSprite('weeb/evil/weebTrees', -662, 6, 1.0, 1.0);
			trees.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
			trees.updateHitbox();
			trees.antialiasing = false;
			if (ClientPrefs.data.shaders) trees.shader = makeWiggle(0.007).shader;
			add(trees);
		}
		else
		{
			var posX = 400;
			var posY = 200;
			var bg:BGSprite;
			if(!ClientPrefs.data.lowQuality)
				bg = new BGSprite('weeb/animatedEvilSchool', posX, posY, 0.8, 0.9, ['background 2'], true);
			else
				bg = new BGSprite('weeb/animatedEvilSchool_low', posX, posY, 0.8, 0.9);
			bg.scale.set(PlayState.daPixelZoom, PlayState.daPixelZoom);
			bg.antialiasing = false;
			add(bg);
		}
		setDefaultGF('gf-pixel');

		FlxG.sound.playMusic(Paths.music('LunchboxScary'), 0);
		FlxG.sound.music.fadeIn(1, 0, 0.8);
		if(isStoryMode && !seenCutscene)
		{
			initDoof();
			setStartCallback(schoolIntro);
		}
	}
	override function createPost()
	{
		var trail = new FlxTrail(dad, null, 4, 24, 0.3, 0.069);
		addBehindDad(trail);
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		for (w in wiggleShaders)
			w.update(elapsed);
	}

	// Ghouls event
	var bgGhouls:BGSprite;
	override function eventCalled(eventName:String, value1:String, value2:String, flValue1:Null<Float>, flValue2:Null<Float>, strumTime:Float)
	{
		switch(eventName)
		{
			case "Trigger BG Ghouls":
				if(!ClientPrefs.data.lowQuality)
				{
					bgGhouls.dance(true);
					bgGhouls.visible = true;
				}
		}
	}
	override function eventPushed(event:objects.Note.EventNote)
	{
		// used for preloading assets used on events
		switch(event.event)
		{
			case "Trigger BG Ghouls":
				if(!ClientPrefs.data.lowQuality)
				{
					bgGhouls = new BGSprite('weeb/bgGhouls', -100, 190, 0.9, 0.9, ['BG freaks glitch instance'], false);
					bgGhouls.setGraphicSize(Std.int(bgGhouls.width * PlayState.daPixelZoom));
					bgGhouls.updateHitbox();
					bgGhouls.visible = false;
					bgGhouls.antialiasing = false;
					bgGhouls.animation.finishCallback = function(name:String)
					{
						if(name == 'BG freaks glitch instance')
							bgGhouls.visible = false;
					}
					addBehindGF(bgGhouls);
				}
		}
	}

	var doof:DialogueBox = null;
	function initDoof()
	{
		var file:String = Paths.txt('$songName/${songName}Dialogue_${ClientPrefs.data.language}'); //Checks for vanilla/Senpai dialogue
		#if MODS_ALLOWED
		if (!FileSystem.exists(file))
		#else
		if (!OpenFlAssets.exists(file))
		#end
		{
			file = Paths.txt('$songName/${songName}Dialogue');
		}

		#if MODS_ALLOWED
		if (!FileSystem.exists(file))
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
		var red = new FlxSprite(-100, -100).makeGraphic(FlxG.width * 2, FlxG.height * 2, 0xFFff1b31);
		red.scrollFactor.set();
		add(red);

		var senpaiEvil = new FlxSprite();
		senpaiEvil.frames = Paths.getSparrowAtlas('weeb/senpaiCrazy');
		senpaiEvil.animation.addByPrefix('idle', 'Senpai Pre Explosion', 24, false);
		senpaiEvil.setGraphicSize(Std.int(senpaiEvil.width * 6));
		senpaiEvil.scrollFactor.set();
		senpaiEvil.updateHitbox();
		senpaiEvil.screenCenter();
		senpaiEvil.x += 300;
		camHUD.visible = false;

		new FlxTimer().start(2.1, function(tmr:FlxTimer)
		{
			if (doof != null)
			{
				add(senpaiEvil);
				senpaiEvil.alpha = 0;
				new FlxTimer().start(0.3, function(swagTimer:FlxTimer)
				{
					senpaiEvil.alpha += 0.15;
					if (senpaiEvil.alpha < 1)
					{
						swagTimer.reset();
					}
					else
					{
						senpaiEvil.animation.play('idle');
						FlxG.sound.play(Paths.sound('Senpai_Dies'), 1, false, null, true, function()
						{
							remove(senpaiEvil);
							senpaiEvil.destroy();
							remove(red);
							red.destroy();
							FlxG.camera.fade(FlxColor.WHITE, 0.01, true, function()
							{
								add(doof);
								camHUD.visible = true;
							}, true);
						});
						new FlxTimer().start(3.2, function(deadTime:FlxTimer)
						{
							FlxG.camera.fade(FlxColor.WHITE, 1.6, false);
						});
					}
				});
			}
		});
	}
}