package states.stages;

import states.stages.objects.*;
import objects.Character;

class Philly extends BaseStage
{
	var phillyLightsColors:Array<FlxColor>;
	var phillyWindow:BGSprite;
	var phillyStreet:BGSprite;
	var phillyTrain:PhillyTrain;
	var curLight:Int = -1;

	//For Philly Glow events
	var blammedLightsBlack:FlxSprite;
	var phillyGlowGradient:PhillyGlowGradient;
	var phillyGlowParticles:FlxTypedGroup<PhillyGlowParticle>;
	var phillyWindowEvent:BGSprite;
	var curLightEvent:Int = -1;

	var isErect:Bool = false;

	// Week 3 Pico Mix Doppelganger Cutscene state
	var _picoCutsceneActive:Bool = false;
	var _picoCutsceneSkipped:Bool = false;
	var _picoCanSkip:Bool = false;
	var _picoPlayerShoots:Bool = false;
	var _picoExplode:Bool = false;
	var _picoCutsceneMusic:FlxSound = null;
	var _picoCutsceneSfx:Array<FlxSound> = [];
	var _picoCutsceneTimers:Array<FlxTimer> = [];
	#if flxanimate
	var _picoPlayerAnim:FlxAnimate = null;
	var _picoOppAnim:FlxAnimate = null;
	var _bloodPoolAnim:FlxAnimate = null;
	#end
	var _cigaretteSpr:FlxSprite = null;
	var _skipCutsceneText:FlxText = null;
	var _erectShader:shaders.AdjustColorShader = null;

	override function create()
	{
		var diff = Difficulty.getString().toLowerCase();
		isErect = (curStage == 'phillyErect' || diff == 'erect' || diff == 'nightmare');
		var prefix:String = (isErect && Paths.image('philly/erect/sky') != null) ? 'philly/erect/' : 'philly/';

		if(!ClientPrefs.data.lowQuality) {
			var bg = new BGSprite(prefix + 'sky', -100, 0, 0.1, 0.1);
			add(bg);
		}

		var city = new BGSprite(prefix + 'city', -255, 45, 0.3, 0.3);
		city.setGraphicSize(Std.int(city.width * 0.9));
		city.updateHitbox();
		add(city);

		phillyLightsColors = isErect
			? [0xFFB66F43, 0xFF329A6D, 0xFF932C28, 0xFF2663AC, 0xFF502D64]
			: [0xFF31A2FD, 0xFF31FD8C, 0xFFFB33F5, 0xFFFD4531, 0xFFFBA633];
		var winAsset:String = (Paths.image('philly/win') != null) ? 'philly/win' : 'philly/window';
		phillyWindow = new BGSprite(winAsset, -184, 155, 0.3, 0.3);
		phillyWindow.setGraphicSize(Std.int(phillyWindow.width * 0.9));
		phillyWindow.updateHitbox();
		add(phillyWindow);
		phillyWindow.alpha = 0;

		if(!ClientPrefs.data.lowQuality) {
			var streetBehind = new BGSprite(prefix + 'behindTrain', -299, 144);
			add(streetBehind);
		}

		phillyTrain = new PhillyTrain(2000, 360);
		add(phillyTrain);

		phillyStreet = new BGSprite(prefix + 'street', -299, 144);
		add(phillyStreet);

		// Official V-Slice Week 3 Pico Mix Doppelganger Cutscene (Pico vs Pico on phillyErect).
		// must register in create because PlayState calls startCallback before stage.createPost
		var p1Name:String = (PlayState.SONG != null && PlayState.SONG.player1 != null) ? PlayState.SONG.player1 : '';
		var p2Name:String = (PlayState.SONG != null && PlayState.SONG.player2 != null) ? PlayState.SONG.player2 : '';
		if (isErect && !seenCutscene && !PlayState.chartingMode && !game.isOnlineMatch()
			&& p1Name == 'pico-playable' && p2Name == 'pico'
			&& Paths.fileExists('images/philly/erect/pico_doppleganger/Animation.json', TEXT))
		{
			setStartCallback(startPicoDoppelgangerCutscene);
		}
	}

	override function createPost()
	{
		if (isErect && ClientPrefs.data.shaders)
		{
			if (_erectShader == null)
				_erectShader = new shaders.AdjustColorShader(-26, -16, -5, 0);
			if (boyfriend != null) boyfriend.shader = _erectShader;
			if (dad != null) dad.shader = _erectShader;
			if (gf != null) gf.shader = _erectShader;
			if (phillyTrain != null) phillyTrain.shader = _erectShader;
		}
	}

	function schedulePicoCutsceneTimer(delay:Float, fn:Void->Void)
	{
		var t = new FlxTimer().start(delay, function(_) {
			if (_picoCutsceneActive && !_picoCutsceneSkipped)
				fn();
		});
		_picoCutsceneTimers.push(t);
	}

	function playPicoCutsceneSfx(name:String)
	{
		try
		{
			var snd = Paths.sound(name);
			if (snd != null)
			{
				var s:FlxSound = FlxG.sound.play(snd, 1.0);
				if (s != null) _picoCutsceneSfx.push(s);
			}
		}
		catch (_:Dynamic) {}
	}

	function startPicoDoppelgangerCutscene()
	{
		#if flxanimate
		_picoCutsceneActive = true;
		_picoCutsceneSkipped = false;
		_picoCanSkip = false;
		inCutscene = true;
		camHUD.visible = false;

		_picoPlayerShoots = FlxG.random.bool(50);
		_picoExplode = FlxG.random.bool(8);

		_bloodPoolAnim = new FlxAnimate(0, 0);
		_bloodPoolAnim.showPivot = false;
		Paths.loadAnimateAtlas(_bloodPoolAnim, 'philly/erect/bloodPool');
		_bloodPoolAnim.anim.addByFrameLabel('poolAnim', 'poolAnim', 24, false);
		_bloodPoolAnim.visible = false;
		_bloodPoolAnim.antialiasing = ClientPrefs.data.antialiasing;

		// FlxAnimate draws raw animate M3D coords relative to (x, y) without V-Slice's bounds normalization
		// shootPlayer/cigarettePlayer frame 0 spans x=[-48.1, 397.0] (center 174.5), y=[-400.1, 75.1];
		// shootOpponent/cigaretteOpponent spans x=[-75.2, 369.9] (center 147.4), y=[-400.1, 75.1].
		// align feet and visual center directly onto boyfriend (pico-playable) & dad (pico)
		_picoPlayerAnim = new FlxAnimate(boyfriend.x + 43, boyfriend.y + 399);
		_picoPlayerAnim.showPivot = false;
		Paths.loadAnimateAtlas(_picoPlayerAnim, 'philly/erect/pico_doppleganger');
		_picoPlayerAnim.anim.addByFrameLabel('shootPlayer', 'shootPlayer', 24, false);
		_picoPlayerAnim.anim.addByFrameLabel('explodePlayer', 'explodePlayer', 24, false);
		_picoPlayerAnim.anim.addByFrameLabel('loopPlayer', 'loopPlayer', 24, true);
		_picoPlayerAnim.anim.addByFrameLabel('cigarettePlayer', 'cigarettePlayer', 24, false);
		_picoPlayerAnim.antialiasing = ClientPrefs.data.antialiasing;

		_picoOppAnim = new FlxAnimate(dad.x + 88, dad.y + 399);
		_picoOppAnim.showPivot = false;
		Paths.loadAnimateAtlas(_picoOppAnim, 'philly/erect/pico_doppleganger');
		_picoOppAnim.anim.addByFrameLabel('shootOpponent', 'shootOpponent', 24, false);
		_picoOppAnim.anim.addByFrameLabel('explodeOpponent', 'explodeOpponent', 24, false);
		_picoOppAnim.anim.addByFrameLabel('loopOpponent', 'loopOpponent', 24, true);
		_picoOppAnim.anim.addByFrameLabel('cigaretteOpponent', 'cigaretteOpponent', 24, false);
		_picoOppAnim.antialiasing = ClientPrefs.data.antialiasing;

		_cigaretteSpr = new FlxSprite(0, 0);
		_cigaretteSpr.frames = Paths.getSparrowAtlas('philly/erect/cigarette');
		if (_cigaretteSpr.frames != null)
			_cigaretteSpr.animation.addByPrefix('cigarette spit', 'cigarette spit', 24, false);
		_cigaretteSpr.visible = false;
		_cigaretteSpr.antialiasing = ClientPrefs.data.antialiasing;

		var bfCamOffX:Float = (game != null && game.boyfriendCameraOffset != null && game.boyfriendCameraOffset.length > 0) ? game.boyfriendCameraOffset[0] : 0;
		var bfCamOffY:Float = (game != null && game.boyfriendCameraOffset != null && game.boyfriendCameraOffset.length > 1) ? game.boyfriendCameraOffset[1] : 0;
		var oppCamOffX:Float = (game != null && game.opponentCameraOffset != null && game.opponentCameraOffset.length > 0) ? game.opponentCameraOffset[0] : 0;
		var oppCamOffY:Float = (game != null && game.opponentCameraOffset != null && game.opponentCameraOffset.length > 1) ? game.opponentCameraOffset[1] : 0;
		var bfFocusX:Float = boyfriend.getMidpoint().x - 100 - boyfriend.cameraPosition[0] + bfCamOffX;
		var bfFocusY:Float = boyfriend.getMidpoint().y - 100 + boyfriend.cameraPosition[1] + bfCamOffY;
		var dadFocusX:Float = dad.getMidpoint().x + 150 + dad.cameraPosition[0] + oppCamOffX;
		var dadFocusY:Float = dad.getMidpoint().y - 100 + dad.cameraPosition[1] + oppCamOffY;

		var shooterX:Float;
		var shooterY:Float;
		var cigX:Float;
		var cigY:Float;
		if (_picoPlayerShoots)
		{
			_cigaretteSpr.flipX = true;
			// bloodPool Animate atlas draws centered at local (~1362, ~628)
			_bloodPoolAnim.setPosition(dad.x - 1127, dad.y - 163);
			_cigaretteSpr.setPosition(boyfriend.x - 10, boyfriend.y + 260);
			shooterX = bfFocusX;
			shooterY = bfFocusY;
			cigX = dadFocusX;
			cigY = dadFocusY;
		}
		else
		{
			_bloodPoolAnim.setPosition(boyfriend.x - 1145, boyfriend.y - 163);
			_cigaretteSpr.setPosition(boyfriend.x - 350, boyfriend.y + 260);
			cigX = bfFocusX;
			cigY = bfFocusY;
			shooterX = dadFocusX;
			shooterY = dadFocusY;
		}

		addBehindDad(_cigaretteSpr);
		add(_bloodPoolAnim);
		if (_picoPlayerShoots)
		{
			add(_picoOppAnim);
			add(_picoPlayerAnim);
		}
		else
		{
			add(_picoPlayerAnim);
			add(_picoOppAnim);
		}

		if (_erectShader == null && isErect && ClientPrefs.data.shaders)
			_erectShader = new shaders.AdjustColorShader(-26, -16, -5, 0);
		if (_erectShader != null)
		{
			_picoPlayerAnim.shader = _erectShader;
			_picoOppAnim.shader = _erectShader;
			_bloodPoolAnim.shader = _erectShader;
			if (gf != null) gf.shader = _erectShader;
		}

		boyfriend.visible = false;
		dad.visible = false;

		_skipCutsceneText = new FlxText(FlxG.width - 360, FlxG.height - 62, 340, 'Press ACCEPT / Tap to Skip', 20);
		_skipCutsceneText.setFormat(Paths.font('vcr.ttf'), 20, FlxColor.WHITE, RIGHT, OUTLINE, FlxColor.BLACK);
		_skipCutsceneText.scrollFactor.set();
		_skipCutsceneText.borderSize = 2;
		_skipCutsceneText.alpha = 0;
		_skipCutsceneText.cameras = [camOther];
		add(_skipCutsceneText);

		var musKey = _picoExplode ? 'cutscene/cutscene2' : 'cutscene/cutscene';
		try
		{
			var musSnd = Paths.music(musKey);
			if (musSnd != null)
			{
				_picoCutsceneMusic = new FlxSound().loadEmbedded(musSnd, false, true);
				FlxG.sound.list.add(_picoCutsceneMusic);
				_picoCutsceneMusic.volume = 1.0;
				_picoCutsceneMusic.play();
			}
		}
		catch (_:Dynamic) {}

		// Start animations for both Picos
		_picoPlayerAnim.anim.play(_picoPlayerShoots ? 'shootPlayer' : (_picoExplode ? 'explodePlayer' : 'cigarettePlayer'), true);
		_picoOppAnim.anim.play(!_picoPlayerShoots ? 'shootOpponent' : (_picoExplode ? 'explodeOpponent' : 'cigaretteOpponent'), true);

		// Sound effect cues matching official PicoDopplegangerSprite.hxc
		schedulePicoCutsceneTimer(0.3, () -> playPicoCutsceneSfx('cutscene/picoGasp'));
		schedulePicoCutsceneTimer(3.7, () -> playPicoCutsceneSfx(_picoExplode ? 'cutscene/picoCigarette2' : 'cutscene/picoCigarette'));
		schedulePicoCutsceneTimer(6.29, () -> playPicoCutsceneSfx('cutscene/picoShoot'));
		if (_picoExplode)
			schedulePicoCutsceneTimer(8.75, () -> playPicoCutsceneSfx('cutscene/picoExplode'));
		schedulePicoCutsceneTimer(10.33, () -> playPicoCutsceneSfx('cutscene/picoSpin'));

		// Camera choreography
		camFollow.setPosition((shooterX + cigX) * 0.5, (shooterY + cigY) * 0.5);
		FlxG.camera.snapToTarget();

		schedulePicoCutsceneTimer(0.5, () -> {
			_picoCanSkip = true;
			if (_skipCutsceneText != null)
				FlxTween.tween(_skipCutsceneText, {alpha: 0.85}, 0.4, {ease: FlxEase.quadOut});
		});
		schedulePicoCutsceneTimer(4.0, () -> camFollow.setPosition(cigX, cigY));
		schedulePicoCutsceneTimer(6.3, () -> camFollow.setPosition(shooterX, shooterY));
		schedulePicoCutsceneTimer(8.75, () -> {
			_picoCanSkip = false;
			if (_skipCutsceneText != null)
				FlxTween.tween(_skipCutsceneText, {alpha: 0}, 0.4);
			camFollow.setPosition(cigX, cigY);
			if (_picoExplode && gf != null && gf.hasAnimation('drop70'))
				gf.playAnim('drop70', true);
		});
		schedulePicoCutsceneTimer(11.2, () -> {
			if (_picoExplode && _bloodPoolAnim != null)
			{
				_bloodPoolAnim.visible = true;
				_bloodPoolAnim.anim.play('poolAnim', true);
			}
		});
		schedulePicoCutsceneTimer(11.5, () -> {
			if (!_picoExplode && _cigaretteSpr != null && _cigaretteSpr.frames != null)
			{
				_cigaretteSpr.visible = true;
				_cigaretteSpr.animation.play('cigarette spit', true);
			}
		});
		schedulePicoCutsceneTimer(13.0, () -> finishPicoDoppelgangerCutscene(false));
		#else
		startCountdown();
		#end
	}

	function finishPicoDoppelgangerCutscene(wasSkipped:Bool)
	{
		if (!_picoCutsceneActive) return;
		_picoCutsceneActive = false;
		_picoCutsceneSkipped = true;
		_picoCanSkip = false;

		for (t in _picoCutsceneTimers)
			if (t != null) t.cancel();
		_picoCutsceneTimers = [];

		for (s in _picoCutsceneSfx)
			if (s != null) try { s.stop(); s.destroy(); } catch (_:Dynamic) {}
		_picoCutsceneSfx = [];

		if (_picoCutsceneMusic != null)
		{
			try { _picoCutsceneMusic.stop(); _picoCutsceneMusic.destroy(); } catch (_:Dynamic) {}
			_picoCutsceneMusic = null;
		}
		if (_skipCutsceneText != null)
		{
			_skipCutsceneText.visible = false;
			remove(_skipCutsceneText, true);
			_skipCutsceneText = null;
		}

		if (wasSkipped)
			_picoExplode = false;

		#if flxanimate
		if (_picoExplode && !wasSkipped && !_picoPlayerShoots)
		{
			if (_picoOppAnim != null) _picoOppAnim.visible = false;
			dad.visible = true;
			camOther.fade(FlxColor.BLACK, 1.0, false, function() {
				camOther.fade(FlxColor.BLACK, 0.4, true);
				game.endSong();
			}, true);
			return;
		}

		if (_picoExplode && !wasSkipped && _picoPlayerShoots)
		{
			if (_picoPlayerAnim != null) _picoPlayerAnim.visible = false;
			boyfriend.visible = true;
			if (_picoOppAnim != null) _picoOppAnim.anim.play('loopOpponent', true);
		}
		else
		{
			if (_picoPlayerAnim != null) _picoPlayerAnim.visible = false;
			if (_picoOppAnim != null) _picoOppAnim.visible = false;
			boyfriend.visible = true;
			dad.visible = true;
		}
		#else
		boyfriend.visible = true;
		dad.visible = true;
		#end

		inCutscene = false;
		camHUD.visible = true;
		moveCameraSection();
		startCountdown();
	}
	override function eventPushed(event:objects.Note.EventNote)
	{
		switch(event.event)
		{
			case "Philly Glow":
				if (isErect) return;
				blammedLightsBlack = new FlxSprite(FlxG.width * -0.5, FlxG.height * -0.5).makeGraphic(Std.int(FlxG.width * 2), Std.int(FlxG.height * 2), FlxColor.BLACK);
				blammedLightsBlack.visible = false;
				insert(members.indexOf(phillyStreet), blammedLightsBlack);

				phillyWindowEvent = new BGSprite('philly/window', phillyWindow.x, phillyWindow.y, 0.3, 0.3);
				phillyWindowEvent.setGraphicSize(Std.int(phillyWindowEvent.width * 0.85));
				phillyWindowEvent.updateHitbox();
				phillyWindowEvent.visible = false;
				insert(members.indexOf(blammedLightsBlack) + 1, phillyWindowEvent);

				phillyGlowGradient = new PhillyGlowGradient(-400, 225);
				phillyGlowGradient.visible = false;
				insert(members.indexOf(blammedLightsBlack) + 1, phillyGlowGradient);
				if(!ClientPrefs.data.flashing) phillyGlowGradient.intendedAlpha = 0.7;

				Paths.image('philly/particle'); //precache philly glow particle image
				phillyGlowParticles = new FlxTypedGroup<PhillyGlowParticle>();
				phillyGlowParticles.visible = false;
				insert(members.indexOf(phillyGlowGradient) + 1, phillyGlowParticles);
		}
	}

	override function update(elapsed:Float)
	{
		if (_picoCutsceneActive && _picoCanSkip)
		{
			var tapped = false;
			#if mobile
			for (t in FlxG.touches.list)
				if (t != null && t.justPressed) { tapped = true; break; }
			#end
			if (Controls.instance.ACCEPT || Controls.instance.BACK || tapped)
				finishPicoDoppelgangerCutscene(true);
		}
		phillyWindow.alpha -= (Conductor.crochet / 1000) * elapsed * 1.5;
		if(phillyGlowParticles != null)
		{
			phillyGlowParticles.forEachAlive(function(particle:PhillyGlowParticle)
			{
				if(particle.alpha <= 0)
					particle.kill();
			});
		}
	}

	override function beatHit()
	{
		phillyTrain.beatHit(curBeat);
		if (curBeat % 4 == 0)
		{
			curLight = FlxG.random.int(0, phillyLightsColors.length - 1, [curLight]);
			phillyWindow.color = phillyLightsColors[curLight];
			phillyWindow.alpha = 1;
		}
	}

	override function eventCalled(eventName:String, value1:String, value2:String, flValue1:Null<Float>, flValue2:Null<Float>, strumTime:Float)
	{
		switch(eventName)
		{
			case "Philly Glow":
				if (isErect || blammedLightsBlack == null) return;
				if(flValue1 == null || flValue1 <= 0) flValue1 = 0;
				var lightId = Math.round(flValue1);

				var chars:Array<Character> = [boyfriend, gf, dad];
				switch(lightId)
				{
					case 0:
						if(phillyGlowGradient.visible)
						{
							doFlash();
							if(ClientPrefs.data.camZooms)
							{
								FlxG.camera.zoom += 0.5;
								camHUD.zoom += 0.1;
							}

							blammedLightsBlack.visible = false;
							phillyWindowEvent.visible = false;
							phillyGlowGradient.visible = false;
							phillyGlowParticles.visible = false;
							curLightEvent = -1;

							for (who in chars)
							{
								who.color = FlxColor.WHITE;
							}
							phillyStreet.color = FlxColor.WHITE;
						}

					case 1: //turn on
						curLightEvent = FlxG.random.int(0, phillyLightsColors.length-1, [curLightEvent]);
						var color:FlxColor = phillyLightsColors[curLightEvent];

						if(!phillyGlowGradient.visible)
						{
							doFlash();
							if(ClientPrefs.data.camZooms)
							{
								FlxG.camera.zoom += 0.5;
								camHUD.zoom += 0.1;
							}

							blammedLightsBlack.visible = true;
							blammedLightsBlack.alpha = 1;
							phillyWindowEvent.visible = true;
							phillyGlowGradient.visible = true;
							phillyGlowParticles.visible = true;
						}
						else if(ClientPrefs.data.flashing)
						{
							var colorButLower:FlxColor = color;
							colorButLower.alphaFloat = 0.25;
							FlxG.camera.flash(colorButLower, 0.5, null, true);
						}

						var charColor:FlxColor = color;
						if(!ClientPrefs.data.flashing) charColor.saturation *= 0.5;
						else charColor.saturation *= 0.75;

						for (who in chars)
						{
							who.color = charColor;
						}
						phillyGlowParticles.forEachAlive(function(particle:PhillyGlowParticle)
						{
							particle.color = color;
						});
						phillyGlowGradient.color = color;
						phillyWindowEvent.color = color;

						color.brightness *= 0.5;
						phillyStreet.color = color;

					case 2: // spawn particles
						if(!ClientPrefs.data.lowQuality)
						{
							var particlesNum:Int = FlxG.random.int(8, 12);
							var width = (2000 / particlesNum);
							var color:FlxColor = phillyLightsColors[curLightEvent];
							for (j in 0...3)
							{
								for (i in 0...particlesNum)
								{
									var particle:PhillyGlowParticle = phillyGlowParticles.recycle(PhillyGlowParticle);
									particle.x = -400 + width * i + FlxG.random.float(-width / 5, width / 5);
									particle.y = phillyGlowGradient.originalY + 200 + (FlxG.random.float(0, 125) + j * 40);
									particle.color = color;
									particle.start();
									phillyGlowParticles.add(particle);
								}
							}
						}
						phillyGlowGradient.bop();
				}
		}
	}

	function doFlash()
	{
		var color:FlxColor = FlxColor.WHITE;
		if(!ClientPrefs.data.flashing) color.alphaFloat = 0.5;

		FlxG.camera.flash(color, 0.15, null, true);
	}
}