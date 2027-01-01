package states.stages;

import states.stages.objects.*;
import cutscenes.CutsceneHandler;
import substates.GameOverSubstate;
import objects.Character;

@:access(states.PlayState)
class Tank extends BaseStage
{
	var tankWatchtower:BGSprite;
	var tankGround:BackgroundTank;
	var tankmanRun:FlxTypedGroup<TankmenBG>;
	var foregroundSprites:FlxTypedGroup<BGSprite>;
	var isErect:Bool = false;
	var tankmanRim:backend.VSliceModCompat.VSliceDropShadowShader = null;
	var erectSniper:FlxAnimate;
	var erectRando:FlxAnimate;
	var erectBricks:BGSprite;
	var _playedStressPicoEnd:Bool = false;
	var _endCutsceneSnd:FlxSound = null;

	override function create()
	{
		var diff = Difficulty.getString().toLowerCase();
		isErect = (curStage == 'tankErect' || diff == 'erect' || diff == 'nightmare');
		foregroundSprites = new FlxTypedGroup<BGSprite>();
		tankmanRun = new FlxTypedGroup<TankmenBG>();

		if (isErect && Paths.image('erect/bg') != null)
		{
			var solid = new FlxSprite(-2000, -1500).makeGraphic(1, 1, 0xFFE3A26D);
			solid.scale.set(6000, 4500);
			solid.updateHitbox();
			solid.scrollFactor.set(0, 0);
			add(solid);

			var bg = new BGSprite('erect/bg', -985, -805, 1.0, 1.0);
			bg.scale.set(1.15, 1.15);
			bg.updateHitbox();
			add(bg);

			if (!ClientPrefs.data.lowQuality)
			{
				erectSniper = new FlxAnimate(-240, -165);
				erectSniper.showPivot = false;
				Paths.loadAnimateAtlas(erectSniper, 'erect/sniper');
				if (erectSniper.anim.curInstance != null)
				{
					var sx:Float = (erectSniper.anim.stageInstance != null && erectSniper.anim.stageInstance.matrix != null) ? erectSniper.anim.stageInstance.matrix.tx : 0;
					var sy:Float = (erectSniper.anim.stageInstance != null && erectSniper.anim.stageInstance.matrix != null) ? erectSniper.anim.stageInstance.matrix.ty : 0;
					erectSniper.anim.addByFrameLabel('idle', 'Idle', 24, false, sx, sy);
					erectSniper.anim.addByFrameLabel('sip', 'Sip', 24, false, sx, sy);
					erectSniper.anim.play('idle', true);
				}
				erectSniper.origin.set(0, 0);
				erectSniper.scale.set(1.15, 1.15);
				erectSniper.antialiasing = ClientPrefs.data.antialiasing;
				add(erectSniper);

				erectRando = new FlxAnimate(-50, -150);
				erectRando.showPivot = false;
				Paths.loadAnimateAtlas(erectRando, 'erect/rando');
				if (erectRando.anim.curInstance != null)
				{
					var rx:Float = (erectRando.anim.stageInstance != null && erectRando.anim.stageInstance.matrix != null) ? erectRando.anim.stageInstance.matrix.tx : 0;
					var ry:Float = (erectRando.anim.stageInstance != null && erectRando.anim.stageInstance.matrix != null) ? erectRando.anim.stageInstance.matrix.ty : 0;
					erectRando.anim.addBySymbol('idle', 'rando', 24, false, rx, ry);
					erectRando.anim.play('idle', true);
				}
				erectRando.origin.set(0, 0);
				erectRando.scale.set(1.15, 1.15);
				erectRando.antialiasing = ClientPrefs.data.antialiasing;
				add(erectRando);
			}

			if (Paths.image('erect/bricksGround') != null)
			{
				erectBricks = new BGSprite('erect/bricksGround', 445, 774, 1.0, 1.0);
				erectBricks.flipX = true;
				erectBricks.scale.set(1.15, 1.15);
				erectBricks.updateHitbox();
			}
		}
		else
		{
			var solidSky = new FlxSprite(-2000, -1500).makeGraphic(1, 1, 0xFFE3A26D);
			solidSky.scale.set(6000, 4500);
			solidSky.updateHitbox();
			solidSky.scrollFactor.set(0, 0);
			add(solidSky);

			var sky = new BGSprite('tankSky', -650, -400, 0, 0);
			sky.scale.set(1.5, 1.2);
			sky.updateHitbox();
			add(sky);

			if(!ClientPrefs.data.lowQuality)
			{
				var clouds = new BGSprite('tankClouds', FlxG.random.int(-700, -100), FlxG.random.int(-20, 20), 0.1, 0.1);
				clouds.active = true;
				clouds.velocity.x = FlxG.random.float(5, 15);
				add(clouds);

				var mountains = new BGSprite('tankMountains', -380, -20, 0.2, 0.2);
				mountains.setGraphicSize(Std.int(1.3 * mountains.width));
				mountains.updateHitbox();
				add(mountains);

				var buildings = new BGSprite('tankBuildings', -260, 0, 0.3, 0.3);
				buildings.setGraphicSize(Std.int(1.15 * buildings.width));
				buildings.updateHitbox();
				add(buildings);
			}

			var ruins = new BGSprite('tankRuins', -260, 0, .35, .35);
			ruins.setGraphicSize(Std.int(1.15 * ruins.width));
			ruins.updateHitbox();
			add(ruins);

			if(!ClientPrefs.data.lowQuality)
			{
				var smokeLeft = new BGSprite('smokeLeft', -380, -100, 0.4, 0.4, ['SmokeBlurLeft'], true);
				add(smokeLeft);
				var smokeRight = new BGSprite('smokeRight', 1100, -100, 0.4, 0.4, ['SmokeRight'], true);
				add(smokeRight);

				tankWatchtower = new BGSprite('tankWatchtower', 100, 50, 0.5, 0.5, ['watchtower gradient color']);
				add(tankWatchtower);
			}

			tankGround = new BackgroundTank();
			add(tankGround);

			add(tankmanRun);

			var ground = new BGSprite('tankGround', -520, -150);
			ground.setGraphicSize(Std.int(1.25 * ground.width));
			ground.updateHitbox();
			add(ground);

			foregroundSprites.add(new BGSprite('tank0', -500, 650, 1.7, 1.5, ['fg']));
			if(!ClientPrefs.data.lowQuality) foregroundSprites.add(new BGSprite('tank1', -300, 750, 2, 0.2, ['fg']));
			foregroundSprites.add(new BGSprite('tank2', 450, 940, 1.5, 1.5, ['foreground']));
			if(!ClientPrefs.data.lowQuality) foregroundSprites.add(new BGSprite('tank4', 1300, 900, 1.5, 1.5, ['fg']));
			foregroundSprites.add(new BGSprite('tank5', 1620, 700, 1.5, 1.5, ['fg']));
			if(!ClientPrefs.data.lowQuality) foregroundSprites.add(new BGSprite('tank3', 1300, 1200, 3.5, 2.5, ['fg']));
		}

		// Default GFs
		if(songName == 'stress') setDefaultGF('pico-speaker');
		else setDefaultGF('gf-tankmen');

		var isStressPicoMix = (songName == 'stress' && (PlayState.SONG.player1 == 'pico-holding-nene' || backend.VSliceModCompat.activeSongVariation == 'pico'));

		if (isStressPicoMix && !seenCutscene && !PlayState.chartingMode)
		{
			setStartCallback(stressPicoIntro);
		}
		else if (isStoryMode && !seenCutscene)
		{
			switch (songName)
			{
				case 'ugh':
					setStartCallback(ughIntro);
				case 'guns':
					setStartCallback(gunsIntro);
				case 'stress':
					setStartCallback(stressIntro);
			}
		}
		if (isStressPicoMix && !PlayState.chartingMode)
		{
			setEndCallback(stressPicoEndCutscene);
		}
	}

	function stressPicoIntro()
	{
		#if VIDEOS_ALLOWED
		var vidPath:String = Paths.video('stressPicoCutscene');
		if (Paths.anyExists(vidPath, BINARY))
		{
			game.startVideo('stressPicoCutscene');
			return;
		}
		#end
		startCountdown();
	}

	function stressPicoEndCutscene()
	{
		if (_playedStressPicoEnd)
		{
			endSong();
			return;
		}
		_playedStressPicoEnd = true;
		inCutscene = true;
		camHUD.visible = false;

		var bgFade = new FlxSprite(-200, -200).makeGraphic(FlxG.width * 2, FlxG.height * 2, FlxColor.BLACK);
		bgFade.scrollFactor.set();
		bgFade.alpha = 0;
		bgFade.cameras = [camOther];
		add(bgFade);

		var tx:Float = (dad != null)
			? (dad.x + (dad.vsliceHitboxWidth > 0 ? dad.vsliceHitboxWidth : dad.width) * 0.5 + (dad.cameraPosition != null && dad.cameraPosition.length > 0 ? dad.cameraPosition[0] : 0) + 320)
			: 640;
		var ty:Float = (dad != null)
			? (dad.y + (dad.vsliceHitboxHeight > 0 ? dad.vsliceHitboxHeight : dad.height) * 0.5 + (dad.cameraPosition != null && dad.cameraPosition.length > 1 ? dad.cameraPosition[1] : 0) - 70)
			: 360;
		game.cameraSpeed = 10;
		FlxTween.tween(camFollow, {x: tx, y: ty}, 2.8, {ease: FlxEase.expoOut});
		FlxTween.tween(FlxG.camera, {zoom: 0.65}, 2.0, {ease: FlxEase.expoOut});

		if (tankmanRim != null)
			tankmanRim.useAltMask = false;
		if (dad != null && dad.hasAnimation('stressPicoEnding'))
			dad.playAnim('stressPicoEnding', true);
		try
		{
			var endSnd = Paths.sound('erect/endCutscene');
			if (endSnd != null)
			{
				_endCutsceneSnd = FlxG.sound.play(endSnd, 1.0);
			}
		}
		catch (_:Dynamic) {}

		new FlxTimer().start(176.0 / 24.0, function(_) {
			if (boyfriend != null && boyfriend.hasAnimation('laughEnd'))
				boyfriend.playAnim('laughEnd', true);
		});
		new FlxTimer().start(270.0 / 24.0, function(_) {
			FlxTween.tween(camFollow, {x: tx, y: ty - 300}, 2.0, {ease: FlxEase.quadInOut});
			FlxTween.tween(bgFade, {alpha: 1.0}, 2.0);
		});
		new FlxTimer().start(320.0 / 24.0, function(_) {
			inCutscene = false;
			endSong();
		});
	}

	override function destroy()
	{
		if (_endCutsceneSnd != null)
		{
			try { _endCutsceneSnd.stop(); } catch (_:Dynamic) {}
			_endCutsceneSnd = null;
		}
		super.destroy();
	}
	override function createPost()
	{
		if (erectBricks != null)
		{
			var abot:flixel.FlxBasic = (PlayState.instance != null) ? PlayState.instance._autoABot : null;
			var abotIdx:Int = (abot != null) ? members.indexOf(abot) : -1;
			if (abotIdx >= 0)
				insert(abotIdx, erectBricks);
			else
				addBehindGF(erectBricks);
			if (backend.VSliceModCompat.isActive())
				backend.VSliceModCompat.setZIndex(erectBricks, 85);
		}
		add(foregroundSprites);

		if (isErect && ClientPrefs.data.shaders)
		{
			inline function makeTankRim(ang:Float, thr:Float, ?maskPath:String, maskThr:Float = 1, useMask:Bool = false, ?spr:flixel.FlxSprite):backend.VSliceModCompat.VSliceDropShadowShader
			{
				var sh = new backend.VSliceModCompat.VSliceDropShadowShader();
				sh.setAdjustColor(-46, -38, -25, -20);
				sh.color = 0xFFDFEF3C;
				sh.angle = ang;
				sh.threshold = thr;
				if (spr != null) sh.attachedSprite = spr;
				if (maskPath != null)
				{
					sh.loadAltMask(maskPath);
					sh.maskThreshold = maskThr;
					sh.useAltMask = useMask;
				}
				return sh;
			}
			if (boyfriend != null) boyfriend.shader = makeTankRim(90, 0.1, null, 1, false, boyfriend);
			if (gf != null)
			{
				var gfMask:String = (gf.curCharacter == 'gf-tankmen') ? 'erect/masks/gfTankmen_mask' : ((gf.curCharacter == 'nene-tankmen') ? 'erect/masks/neneTankmen_mask' : null);
				gf.shader = makeTankRim(90, 0.1, gfMask, 0.4, gfMask != null, gf);
			}
			if (dad != null)
			{
				var dadMask:String = (dad.curCharacter == 'tankman-bloody') ? 'erect/masks/tankmanCaptainBloody_mask' : null;
				tankmanRim = makeTankRim(dad.flipX ? 155 : 25, 0.3, dadMask, 1, false, dad);
				dad.shader = tankmanRim;
			}

			var cutsceneShader = new shaders.AdjustColorShader(-38, -20, -46, -25);
			if (tankman != null) tankman.shader = cutsceneShader;
			if (pico != null) pico.shader = cutsceneShader;
			if (boyfriendCutscene != null) boyfriendCutscene.shader = cutsceneShader;
		}

		if(!ClientPrefs.data.lowQuality && (!isErect || songName == 'stress'))
		{
			for (daGf in gfGroup)
			{
				var gf:Character = cast daGf;
				if(gf.curCharacter == 'pico-speaker' || gf.curCharacter == 'otis-speaker')
				{
					if (tankmanRun == null)
					{
						tankmanRun = new FlxTypedGroup<TankmenBG>();
						addBehindGF(tankmanRun);
					}
					var firstTank = new TankmenBG(20, 500, true);
					firstTank.resetShit(20, 1500, true);
					firstTank.strumTime = 10;
					firstTank.visible = false;
					tankmanRun.add(firstTank);

					for (i in 0...TankmenBG.animationNotes.length)
					{
						if(FlxG.random.bool(16)) {
							var tankBih = tankmanRun.recycle(TankmenBG);
							tankBih.strumTime = TankmenBG.animationNotes[i][0];
							tankBih.resetShit(500, 200 + FlxG.random.int(50, 100), TankmenBG.animationNotes[i][1] < 2);
							tankmanRun.add(tankBih);
						}
					}
					break;
				}
			}
		}
	}

	override function countdownTick(count:Countdown, num:Int) if(num % 2 == 0) everyoneDance(true);
	override function beatHit() everyoneDance(curBeat % 2 == 0);
	function everyoneDance(bopErect:Bool = true)
	{
		if(!ClientPrefs.data.lowQuality)
		{
			if(tankWatchtower != null) tankWatchtower.dance();
			if(bopErect && erectSniper != null && erectSniper.anim.curInstance != null)
			{
				if (FlxG.random.bool(2))
					erectSniper.anim.play('sip', true);
				else if (erectSniper.anim.curSymbol == null || erectSniper.anim.finished)
					erectSniper.anim.play('idle', true);
			}
			if(bopErect && erectRando != null && erectRando.anim.curInstance != null)
			{
				if (erectRando.anim.curSymbol == null || erectRando.anim.finished)
					erectRando.anim.play('idle', true);
			}
		}
		foregroundSprites.forEach(function(spr:BGSprite)
		{
			spr.dance();
		});
	}

	// Cutscenes
	var cutsceneHandler:CutsceneHandler;
	var tankman:FlxAnimate;
	var pico:FlxAnimate;
	var boyfriendCutscene:FlxSprite;
	var audioPlaying:FlxSound;
	function prepareCutscene()
	{
		cutsceneHandler = new CutsceneHandler();

		dadGroup.alpha = 0.00001;
		camHUD.visible = false;
		//inCutscene = true; //this would stop the camera movement, oops

		tankman = new FlxAnimate(dad.x + 419, dad.y + 225);
		tankman.showPivot = false;
		Paths.loadAnimateAtlas(tankman, 'cutscenes/tankman');
		tankman.antialiasing = ClientPrefs.data.antialiasing;
		addBehindDad(tankman);
		cutsceneHandler.push(tankman);

		cutsceneHandler.finishCallback = function()
		{
			var timeForStuff = Conductor.crochet / 1000 * 4.5;
			FlxG.sound.music.fadeOut(timeForStuff);
			FlxTween.tween(FlxG.camera, {zoom: defaultCamZoom}, timeForStuff, {ease: FlxEase.quadInOut});
			startCountdown();

			dadGroup.alpha = 1;
			camHUD.visible = true;
			boyfriend.animation.finishCallback = null;
			gf.animation.finishCallback = null;
			gf.dance();
		};

		cutsceneHandler.skipCallback = function()
		{
			dadGroup.alpha = 1;
			gfGroup.alpha = 1;
			boyfriendGroup.alpha = 1;
			camHUD.visible = true;

			if(audioPlaying != null)
				audioPlaying.stop();

			boyfriend.animation.finishCallback = null;
			gf.animation.finishCallback = null;
			gf.dance();
			dad.dance();
			boyfriend.dance();

			FlxTween.cancelTweensOf(FlxG.camera);
			FlxTween.cancelTweensOf(camFollow);
			game.moveCameraSection();
			FlxG.camera.scroll.set(camFollow.x - FlxG.width/2, camFollow.y - FlxG.height/2);
			FlxG.camera.zoom = defaultCamZoom;
			startCountdown();
		};
		camFollow.setPosition(dad.x + 280, dad.y + 170);
	}

	function ughIntro()
	{
		prepareCutscene();
		cutsceneHandler.endTime = 12;
		cutsceneHandler.music = 'DISTORTO';
		Paths.sound('wellWellWell');
		Paths.sound('killYou');
		Paths.sound('bfBeep');

		var wellWellWell = new FlxSound().loadEmbedded(Paths.sound('wellWellWell'));
		FlxG.sound.list.add(wellWellWell);
		var killYou = new FlxSound().loadEmbedded(Paths.sound('killYou'));
		FlxG.sound.list.add(killYou);

		tankman.anim.addBySymbol('wellWell', 'TANK TALK 1 P1', 24, false);
		tankman.anim.addBySymbol('killYou', 'TANK TALK 1 P2', 24, false);
		tankman.anim.play('wellWell', true);
		FlxG.camera.zoom *= 1.2;

		// Well well well, what do we got here?
		cutsceneHandler.timer(0.1, function()
		{
			wellWellWell.play(true);
			audioPlaying = wellWellWell;
		});

		// Move camera to BF
		cutsceneHandler.timer(3, function()
		{
			camFollow.x += 750;
			camFollow.y += 100;
		});

		// Beep!
		cutsceneHandler.timer(4.5, function()
		{
			boyfriend.playAnim('singUP', true);
			boyfriend.specialAnim = true;
			FlxG.sound.play(Paths.sound('bfBeep'));
		});

		// Move camera to Tankman
		cutsceneHandler.timer(6, function()
		{
			camFollow.x -= 750;
			camFollow.y -= 100;

			// We should just kill you but... what the hell, it's been a boring day... let's see what you've got!
			tankman.anim.play('killYou', true);
			killYou.play(true);
			audioPlaying = killYou;
		});
	}
	function gunsIntro()
	{
		prepareCutscene();
		cutsceneHandler.endTime = 11.5;
		cutsceneHandler.music = 'DISTORTO';
		Paths.sound('tankSong2');

		var tightBars = new FlxSound().loadEmbedded(Paths.sound('tankSong2'));
		FlxG.sound.list.add(tightBars);

		tankman.anim.addBySymbol('tightBars', 'TANK TALK 2', 24, false);
		tankman.anim.play('tightBars', true);
		if (boyfriend != null && boyfriend.animation != null && boyfriend.animation.curAnim != null)
			boyfriend.animation.curAnim.finish();

		cutsceneHandler.onStart = function()
		{
			tightBars.play(true);
			audioPlaying = tightBars;
			FlxTween.tween(FlxG.camera, {zoom: defaultCamZoom * 1.2}, 4, {ease: FlxEase.quadInOut});
			FlxTween.tween(FlxG.camera, {zoom: defaultCamZoom * 1.2 * 1.2}, 0.5, {ease: FlxEase.quadInOut, startDelay: 4});
			FlxTween.tween(FlxG.camera, {zoom: defaultCamZoom * 1.2}, 1, {ease: FlxEase.quadInOut, startDelay: 4.5});
		};

		cutsceneHandler.timer(4, function()
		{
			gf.playAnim('sad', true);
			gf.animation.finishCallback = function(name:String)
			{
				gf.playAnim('sad', true);
			};
		});
	}
	var dualWieldAnimPlayed = 0;
	function stressIntro()
	{
		prepareCutscene();
		
		cutsceneHandler.endTime = 35.5;
		gfGroup.alpha = 0.00001;
		boyfriendGroup.alpha = 0.00001;
		camFollow.setPosition(dad.x + 400, dad.y + 170);
		FlxTween.tween(FlxG.camera, {zoom: defaultCamZoom * 1.2}, 1, {ease: FlxEase.quadInOut});
		foregroundSprites.forEach(function(spr:BGSprite)
		{
			spr.y += 100;
		});
		Paths.sound('stressCutscene');

		pico = new FlxAnimate(gf.x + 150, gf.y + 450);
		pico.showPivot = false;
		Paths.loadAnimateAtlas(pico, 'cutscenes/picoAppears');
		pico.antialiasing = ClientPrefs.data.antialiasing;
		pico.anim.addBySymbol('dance', 'GF Dancing at Gunpoint', 24, true);
		pico.anim.addBySymbol('dieBitch', 'GF Time to Die sequence', 24, false);
		pico.anim.addBySymbol('picoAppears', 'Pico Saves them sequence', 24, false);
		pico.anim.addBySymbol('picoEnd', 'Pico Dual Wield on Speaker idle', 24, false);
		pico.anim.play('dance', true);
		addBehindGF(pico);
		cutsceneHandler.push(pico);

		// prepare pico animation cycle
		function picoStressCycle() {
			if (pico == null || pico.anim.curInstance == null) return;
			switch (pico.anim.curInstance.symbol.name) {
				case "dieBitch", "GF Time to Die sequence":
					pico.anim.play('picoAppears', true);
					boyfriendGroup.alpha = 1;
					boyfriendCutscene.visible = false;
					boyfriend.playAnim('bfCatch', true);
					boyfriend.animation.finishCallback = function(name:String)
					{
						if(name != 'idle')
						{
							boyfriend.playAnim('idle', true);
							if (boyfriend.animation.curAnim != null)
								boyfriend.animation.curAnim.finish(); //Instantly goes to last frame
						}
					};
				case "picoAppears", "Pico Saves them sequence":
					pico.anim.play('picoEnd', true);
				case "picoEnd", "Pico Dual Wield on Speaker idle":
					gfGroup.alpha = 1;
					pico.visible = false;
					if (pico.anim.onComplete.has(picoStressCycle)) // for safety
						pico.anim.onComplete.remove(picoStressCycle);
			}
		}
		pico.anim.onComplete.add(picoStressCycle);

		boyfriendCutscene = new FlxSprite(boyfriend.x + 5, boyfriend.y + 20);
		boyfriendCutscene.antialiasing = ClientPrefs.data.antialiasing;
		boyfriendCutscene.frames = Paths.getSparrowAtlas('characters/BOYFRIEND');
		boyfriendCutscene.animation.addByPrefix('idle', 'BF idle dance', 24, false);
		boyfriendCutscene.animation.play('idle', true);
		boyfriendCutscene.animation.curAnim.finish();
		addBehindBF(boyfriendCutscene);
		cutsceneHandler.push(boyfriendCutscene);

		var cutsceneSnd = new FlxSound().loadEmbedded(Paths.sound('stressCutscene'));
		FlxG.sound.list.add(cutsceneSnd);

		tankman.anim.addBySymbol('godEffingDamnIt', 'TANK TALK 3 P1 UNCUT', 24, false);
		tankman.anim.addBySymbol('lookWhoItIs', 'TANK TALK 3 P2 UNCUT', 24, false);
		tankman.anim.play('godEffingDamnIt', true);

		cutsceneHandler.onStart = function()
		{
			cutsceneSnd.play(true);
			audioPlaying = cutsceneSnd;
		};

		cutsceneHandler.timer(15.2, function()
		{
			FlxTween.tween(camFollow, {x: 650, y: 300}, 1, {ease: FlxEase.sineOut});
			FlxTween.tween(FlxG.camera, {zoom: defaultCamZoom * 1.2 * 1.2}, 2.25, {ease: FlxEase.quadInOut});
			pico.anim.play('dieBitch', true);
		});

		cutsceneHandler.timer(17.5, function()
		{
			zoomBack();
		});

		cutsceneHandler.timer(19.5, function()
		{
			tankman.anim.play('lookWhoItIs', true);
		});

		cutsceneHandler.timer(20, function()
		{
			camFollow.setPosition(dad.x + 500, dad.y + 170);
		});

		cutsceneHandler.timer(31.2, function()
		{
			boyfriend.playAnim('singUPmiss', true);
			boyfriend.animation.finishCallback = function(name:String)
			{
				if (name == 'singUPmiss')
				{
					boyfriend.playAnim('idle', true);
					if (boyfriend.animation.curAnim != null)
						boyfriend.animation.curAnim.finish(); //Instantly goes to last frame
				}
			};

			camFollow.setPosition(boyfriend.x + 280, boyfriend.y + 200);
			FlxG.camera.snapToTarget();
			game.cameraSpeed = 12;
			FlxTween.tween(FlxG.camera, {zoom: 0.9 * 1.2 * 1.2}, 0.25, {ease: FlxEase.elasticOut});
		});

		cutsceneHandler.timer(32.2, function()
		{
			zoomBack();
		});
	}

	function zoomBack()
	{
		var calledTimes = 0;
		camFollow.setPosition(630, 425);
		FlxG.camera.snapToTarget();
		FlxG.camera.zoom = 0.8;
		game.cameraSpeed = 1;

		calledTimes++;
		if (calledTimes > 1)
		{
			foregroundSprites.forEach(function(spr:BGSprite)
			{
				spr.y -= 100;
			});
		}
	}

	override function eventCalled(eventName:String, value1:String, value2:String, flValue1:Null<Float>, flValue2:Null<Float>, strumTime:Float)
	{
		if (eventName == 'EnableMask' && tankmanRim != null)
			tankmanRim.useAltMask = true;
	}
}