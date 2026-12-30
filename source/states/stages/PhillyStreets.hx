package states.stages;

import openfl.filters.ShaderFilter;
import shaders.RainShader;

import flixel.addons.display.FlxBackdrop;
import flixel.addons.display.FlxTiledSprite;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.util.FlxAxes;

import substates.GameOverSubstate;
import states.stages.objects.*;

import objects.Note;

import cutscenes.CutsceneHandler;

enum NeneState
{
	STATE_DEFAULT;
	STATE_PRE_RAISE;
	STATE_RAISE;
	STATE_READY;
	STATE_LOWER;
}

class PhillyStreets extends BaseStage
{
	final MIN_BLINK_DELAY:Int = 3;
	final MAX_BLINK_DELAY:Int = 7;
	final VULTURE_THRESHOLD:Float = 0.5;
	var blinkCountdown:Int = 3;

	var rainShader:RainShader;
	var rainShaderStartIntensity:Float = 0;
	var rainShaderEndIntensity:Float = 0;
	
	var scrollingSky:FlxTiledSprite;
	var phillyTraffic:BGSprite;

	var phillyCars:BGSprite;
	var phillyCars2:BGSprite;

	var picoFade:FlxSprite;
	var spraycan:SpraycanAtlasSprite;
	var spraycanPile:BGSprite;

	var darkenable:Array<FlxSprite> = [];
	var abot:ABotSpeaker;
	var usesNeneABot:Bool = true;
	var isErect:Bool = false;
	var hasErectAssets:Bool = false;
	var mist0:FlxBackdrop;
	var mist1:FlxBackdrop;
	var mist2:FlxBackdrop;
	var mist3:FlxBackdrop;
	var mist4:FlxBackdrop;
	var mist5:FlxBackdrop;
	var _mistTimer:Float = 0;
	var canBaseCamZoom:Null<Float> = null;

	override function create()
	{
		var diff = Difficulty.getString().toLowerCase();
		isErect = (curStage == 'phillyStreetsErect' || diff == 'erect' || diff == 'nightmare');
		hasErectAssets = (isErect && Paths.image('phillyStreets/erect/phillyForeground') != null);
		var prefix = hasErectAssets ? 'phillyStreets/erect/' : 'phillyStreets/';

		var skySolid = new FlxSprite(-1500, -1200).makeGraphic(6000, 4000, hasErectAssets ? 0xFF282B36 : 0xFF8E9191);
		skySolid.scrollFactor.set(0, 0);
		add(skySolid);

		if(!ClientPrefs.data.lowQuality)
		{
			var skyImage = Paths.image(prefix + 'phillySkybox');
			if (skyImage == null) skyImage = Paths.image('phillyStreets/phillySkybox');
			scrollingSky = new FlxTiledSprite(skyImage, skyImage.width + 900, skyImage.height, true, false);
			scrollingSky.antialiasing = ClientPrefs.data.antialiasing;
			scrollingSky.setPosition(-850, -375);
			scrollingSky.scrollFactor.set(0.1, 0.1);
			scrollingSky.scale.set(0.65, 0.65);
			add(scrollingSky);
			darkenable.push(scrollingSky);
		
			var phillySkyline = new BGSprite(prefix + 'phillySkyline', -545, -273, 0.2, 0.2);
			add(phillySkyline);
			darkenable.push(phillySkyline);

			var phillyForegroundCity = new BGSprite(prefix + 'phillyForegroundCity', hasErectAssets ? 600 : 625, hasErectAssets ? 69 : 94, 0.3, 0.3);
			add(phillyForegroundCity);
			darkenable.push(phillyForegroundCity);

			var phillyForegroundCity2 = new BGSprite(prefix + 'phillyForegroundCity', hasErectAssets ? 1860 : 1865, hasErectAssets ? 185 : 220, 0.3, 0.3);
			phillyForegroundCity2.flipX = true;
			add(phillyForegroundCity2);
			darkenable.push(phillyForegroundCity2);

			if (hasErectAssets && Paths.image('phillyStreets/erect/mistMid') != null)
			{
				mist5 = new FlxBackdrop(Paths.image('phillyStreets/erect/mistMid'), FlxAxes.X);
				mist5.setPosition(-650, -80);
				mist5.scrollFactor.set(0.5, 0.5);
				mist5.blend = ADD;
				mist5.color = 0xFF5C5C5C;
				mist5.alpha = 1.0;
				mist5.velocity.x = 20;
				mist5.scale.set(1.1, 1.1);
				add(mist5);
			}
		}

		var phillyConstruction = new BGSprite(prefix + 'phillyConstruction', hasErectAssets ? 1795 : 1800, hasErectAssets ? 360 : 364, 0.7, 1);
		add(phillyConstruction);
		darkenable.push(phillyConstruction);

		var phillyHighwayLights = new BGSprite(prefix + 'phillyHighwayLights', 122, 201, 0.8, 0.8);
		add(phillyHighwayLights);
		darkenable.push(phillyHighwayLights);

		if(!ClientPrefs.data.lowQuality)
		{
			var phillyHighwayLightsLightmap = new BGSprite('phillyStreets/phillyHighwayLights_lightmap', 122, 201, 0.8, 0.8);
			phillyHighwayLightsLightmap.blend = ADD;
			phillyHighwayLightsLightmap.alpha = 0.6;
			add(phillyHighwayLightsLightmap);
			darkenable.push(phillyHighwayLightsLightmap);
		}

		var phillyHighway = new BGSprite(prefix + 'phillyHighway', -23, 105, 0.8, 0.8);
		add(phillyHighway);
		darkenable.push(phillyHighway);

		if(!ClientPrefs.data.lowQuality)
		{
			if (!hasErectAssets)
			{
				var phillySmog = new BGSprite('phillyStreets/phillySmog', -6, 305, 0.8, 1);
				add(phillySmog);
				darkenable.push(phillySmog);
			}
			else
			{
				if (Paths.image('phillyStreets/erect/mistBack') != null)
				{
					mist4 = new FlxBackdrop(Paths.image('phillyStreets/erect/mistBack'), FlxAxes.X);
					mist4.setPosition(-650, 170);
					mist4.scrollFactor.set(0.8, 0.8);
					mist4.blend = ADD;
					mist4.color = 0xFF5C5C5C;
					mist4.alpha = 1.0;
					mist4.velocity.x = 40;
					mist4.scale.set(0.7, 0.7);
					add(mist4);
				}
				if (Paths.image('phillyStreets/erect/greyGradient') != null)
				{
					var grey1 = new BGSprite('phillyStreets/erect/greyGradient', -388, 7, 1, 1);
					grey1.scale.set(1.3, 1.3);
					grey1.updateHitbox();
					grey1.blend = ADD;
					add(grey1);

					var grey2 = new BGSprite('phillyStreets/erect/greyGradient', -388, 7, 1, 1);
					grey2.scale.set(1.3, 1.3);
					grey2.updateHitbox();
					grey2.blend = MULTIPLY;
					add(grey2);
				}
				if (Paths.image('phillyStreets/erect/mistMid') != null)
				{
					mist3 = new FlxBackdrop(Paths.image('phillyStreets/erect/mistMid'), FlxAxes.X);
					mist3.setPosition(-650, 230);
					mist3.scrollFactor.set(0.95, 0.95);
					mist3.blend = ADD;
					mist3.color = 0xFF5C5C5C;
					mist3.alpha = 0.5;
					mist3.velocity.x = -50;
					mist3.scale.set(0.8, 0.8);
					add(mist3);
				}
			}

			for (i in 0...2)
			{
				var car = new BGSprite(prefix + 'phillyCars', 1200, 818, 0.9, 1, ['car1', 'car2', 'car3', 'car4'], false);
				add(car);
				switch(i)
				{
					case 0: phillyCars = car;
					case 1: phillyCars2 = car;
				}
				darkenable.push(car);
			}
			phillyCars2.flipX = true;

			phillyTraffic = new BGSprite(prefix + 'phillyTraffic', 1840, 608, 0.9, 1, ['redtogreen', 'greentored'], false);
			add(phillyTraffic);
			darkenable.push(phillyTraffic);

			var phillyTrafficLightmap = new BGSprite('phillyStreets/phillyTraffic_lightmap', 1840, 608, 0.9, 1);
			phillyTrafficLightmap.blend = ADD;
			phillyTrafficLightmap.alpha = 0.6;
			add(phillyTrafficLightmap);
			darkenable.push(phillyTrafficLightmap);
		}

		var phillyForeground = new BGSprite(prefix + 'phillyForeground', 88, 317, 1, 1);
		add(phillyForeground);
		darkenable.push(phillyForeground);
		
		if(!ClientPrefs.data.lowQuality)
		{
			picoFade = new FlxSprite();
			picoFade.antialiasing = ClientPrefs.data.antialiasing;
			picoFade.alpha = 0;
			add(picoFade);
			darkenable.push(picoFade);
		}

		var gfVer:String = (PlayState.SONG != null && PlayState.SONG.gfVersion != null) ? StringTools.trim(PlayState.SONG.gfVersion).toLowerCase() : '';
		usesNeneABot = (gfVer == '' || gfVer == 'nene' || StringTools.startsWith(gfVer, 'nene-') || StringTools.startsWith(gfVer, 'nene_') || gfVer == 'otis-speaker');
		if (usesNeneABot)
		{
			abot = new ABotSpeaker(gfGroup.x, gfGroup.y + 550);
			updateABotEye(true);
			add(abot);
		}
		
		if(ClientPrefs.data.shaders)
			setupRainShader();

		var _song = PlayState.SONG;
		var p1Low:String = (_song != null && _song.player1 != null) ? StringTools.trim(_song.player1).toLowerCase() : '';
		if (p1Low == '' || StringTools.startsWith(p1Low, 'pico'))
		{
			if(_song.gameOverSound == null || _song.gameOverSound.trim().length < 1) GameOverSubstate.deathSoundName = 'fnf_loss_sfx-pico';
			if(_song.gameOverLoop == null || _song.gameOverLoop.trim().length < 1) GameOverSubstate.loopSoundName = 'gameOver-pico';
			if(_song.gameOverEnd == null || _song.gameOverEnd.trim().length < 1) GameOverSubstate.endSoundName = 'gameOverEnd-pico';
			if(_song.gameOverChar == null || _song.gameOverChar.trim().length < 1) GameOverSubstate.characterName = 'pico-dead';
		}
		if (gfVer == '' || StringTools.startsWith(gfVer, 'nene'))
			setDefaultGF('nene');
		
		if (isStoryMode)
		{
			switch (songName)
			{
				case 'darnell':
					if(!seenCutscene) setStartCallback(videoCutscene.bind('darnellCutscene'));
				case '2hot':
					setEndCallback(function()
					{
						game.endingSong = true;
						inCutscene = true;
						canPause = false;
						FlxTransitionableState.skipNextTransIn = true;
						FlxG.camera.visible = false;
						camHUD.visible = false;
						game.startVideo('2hotCutscene');
					});
			}
		}
	}

	var noteTypes:Array<String> = [];
	override function createPost()
	{
		canBaseCamZoom = null;
		var unspawnNotes:Array<Note> = cast game.unspawnNotes;
		for (note in unspawnNotes)
		{
			if(note == null) continue;

			//override animations for note types
			switch(note.noteType)
			{
				case 'weekend-1-firegun':
					note.blockHit = true;
			}
			if(!noteTypes.contains(note.noteType)) noteTypes.push(note.noteType);
		}

		spraycanPile = new BGSprite('SpraycanPile', 920, 1045, 1, 1);
		precache();
		add(spraycanPile);
		darkenable.push(spraycanPile);

		if (hasErectAssets && !ClientPrefs.data.lowQuality && Paths.image('phillyStreets/erect/mistMid') != null)
		{
			mist0 = new FlxBackdrop(Paths.image('phillyStreets/erect/mistMid'), FlxAxes.X);
			mist0.setPosition(-650, 660);
			mist0.scrollFactor.set(1.2, 1.2);
			mist0.blend = ADD;
			mist0.color = 0xFF5C5C5C;
			mist0.alpha = 0.6;
			mist0.velocity.x = 172;
			add(mist0);

			mist1 = new FlxBackdrop(Paths.image('phillyStreets/erect/mistMid'), FlxAxes.X);
			mist1.setPosition(-650, 500);
			mist1.scrollFactor.set(1.1, 1.1);
			mist1.blend = ADD;
			mist1.color = 0xFF5C5C5C;
			mist1.alpha = 0.6;
			mist1.velocity.x = 150;
			add(mist1);

			if (Paths.image('phillyStreets/erect/mistBack') != null)
			{
				mist2 = new FlxBackdrop(Paths.image('phillyStreets/erect/mistBack'), FlxAxes.X);
				mist2.setPosition(-650, 540);
				mist2.scrollFactor.set(1.2, 1.2);
				mist2.blend = ADD;
				mist2.color = 0xFF5C5C5C;
				mist2.alpha = 0.8;
				mist2.velocity.x = -80;
				add(mist2);
			}
		}

		if (!usesNeneABot && gf != null && gfGroup != null && !gf.isVSliceChar)
		{
			// Standard GF includes her full stereo speakerbox (unlike Nene sitting atop ABotSpeaker),
			// so anchor her speaker base at the same Philly Streets pavement Y as Nene's ABot (~1080 in Funkin).
			gfGroup.x -= 60;
			gfGroup.y += 245;
		}

		if (isErect && ClientPrefs.data.shaders)
		{
			var erectShader = new shaders.AdjustColorShader(-5, -40, -20, -25);
			if (boyfriend != null) boyfriend.shader = erectShader;
			if (dad != null) dad.shader = erectShader;
			if (gf != null) gf.shader = erectShader;
		}

		if(usesNeneABot && gf != null)
		{
			gf.animation.callback = function(name:String, frameNumber:Int, frameIndex:Int)
			{
				switch(currentNeneState)
				{
					case STATE_PRE_RAISE:
						if (name == 'danceLeft' && frameNumber >= 14)
						{
							animationFinished = true;
							transitionState();
						}
					default:
						// Ignore.
				}
			}
		}
	}

	var videoEnded:Bool = false;
	function videoCutscene(?videoName:String = null)
	{
		game.inCutscene = true;
		if(!videoEnded && videoName != null)
		{
			#if VIDEOS_ALLOWED
			game.startVideo(videoName);
			game.videoCutscene.finishCallback = game.videoCutscene.onSkip = function()
			{
				videoEnded = true;
				game.videoCutscene = null;
				videoCutscene();
			};

			#else //Make a timer to prevent it from crashing due to sprites not being ready yet.
			new FlxTimer().start(0.0, function(tmr:FlxTimer)
			{
				videoEnded = true;
				videoCutscene(videoName);
			});
			#end
			return;
		}
		
		if (isStoryMode)
		{
			switch (songName)
			{
				case 'darnell':
					darnellCutscene();
			}
		}
	}

	var cutsceneHandler:CutsceneHandler;
	function darnellCutscene()
	{
		moveCamera(false);
		camFollow.x += 250;
		FlxG.camera.snapToTarget();
		FlxG.camera.zoom = 1.3;
		spraycan.cutscene = true;

		cutsceneHandler = new CutsceneHandler();
		cutsceneHandler.endTime = 10;

		var cutsceneMusic = new FlxSound().loadEmbedded(Paths.music('darnellCanCutscene'));
		cutsceneMusic.looped = true;
		FlxG.sound.list.add(cutsceneMusic);

		var darnellLaugh = new FlxSound().loadEmbedded(Paths.sound('cutscene/darnell_laugh'));
		darnellLaugh.volume = 0.6;
		FlxG.sound.list.add(darnellLaugh);

		var neneLaugh = new FlxSound().loadEmbedded(Paths.sound('cutscene/nene_laugh'));
		neneLaugh.volume = 0.6;
		FlxG.sound.list.add(neneLaugh);

		camHUD.alpha = 0;
		gf.animation.finishCallback = function(name:String)
		{
			switch(name)
			{
				case 'danceLeft', 'danceRight':
					gf.dance();
			}
		}
		gf.dance();
			
		dad.animation.finishCallback = function(name:String)
		{
			switch(name)
			{
				case 'idle':
					dad.dance();
			}
		}
		dad.dance();

		var cutsceneDelay = 2.0;
		boyfriend.playAnim('intro1', true);
		cutsceneHandler.timer(0.7, function() //play music
		{
			cutsceneMusic.play();
		});
		cutsceneHandler.timer(cutsceneDelay, function() //zoom out to show off everything
		{
			moveCamera(true);
			camFollow.x += 100;
			FlxTween.tween(FlxG.camera.scroll, {x: camFollow.x + 100 - FlxG.width/2, y: camFollow.y - FlxG.height/2}, 2.5, {ease: FlxEase.quadInOut});
			FlxTween.tween(FlxG.camera, {zoom: 0.66}, 2.5, {ease: FlxEase.quadInOut});
		});
		cutsceneHandler.timer(cutsceneDelay + 3, function() //darnell lights can
		{
			dad.playAnim('lightCan', true);
			lightCanSnd.play(true);
		});
		cutsceneHandler.timer(cutsceneDelay + 4, function() //pico reloads
		{
			boyfriend.playAnim('cock', true);
			FlxTween.tween(FlxG.camera.scroll, {x: camFollow.x + 180 - FlxG.width/2}, 0.4, {ease: FlxEase.backOut});
			gunPrepSnd.play(true);
		});
		cutsceneHandler.timer(cutsceneDelay + 4.166, function() createCasing());
		cutsceneHandler.timer(cutsceneDelay + 4.4, function() //darnell kicks can
		{
			dad.playAnim('kickCan', true);
			spraycan.playCanStart();
			kickCanSnd.play(true);
		});
		cutsceneHandler.timer(cutsceneDelay + 4.8, function() //darnell knees can
		{
			dad.playAnim('kneeCan', true);
			kneeCanSnd.play(true);
		});
		cutsceneHandler.timer(cutsceneDelay + 5.1, function() //pico fires at can
		{
			boyfriend.playAnim('intro2', true);
			boyfriend.specialAnim = true;

			FlxG.sound.play(Paths.soundRandom('shots/shot', 1, 4));

			FlxTween.tween(FlxG.camera.scroll, {x: camFollow.x + 100 - FlxG.width/2}, 2.5, {ease: FlxEase.quadInOut});

			spraycan.playCanShot();
			new FlxTimer().start(1/24, function(_)
			{
				darkenStageProps();
			});
		});
		// darnell laughs
		cutsceneHandler.timer(cutsceneDelay + 5.9, function()
		{
			dad.animation.finishCallback = null;
			dad.playAnim('laughCutscene', true);
			darnellLaugh.play(true);
		});

		// nene spits and laughs
		cutsceneHandler.timer(cutsceneDelay + 6.2, function()
		{
			gf.animation.finishCallback = null;
			gf.playAnim('laughCutscene', true);
			neneLaugh.play(true);
		});

		// cutscene ended, camera returns to normal, cutscene flags set and countdown starts.
		cutsceneHandler.finishCallback = function()
		{
			cutsceneMusic.stop(); // stop the music!!!!!!

			game.cameraSpeed = 0;
			FlxTween.tween(FlxG.camera, {zoom: 0.77}, 2, {ease: FlxEase.sineInOut});
			FlxTween.tween(FlxG.camera.scroll, {x: camFollow.x + 180 - FlxG.width/2}, 2, {ease: FlxEase.sineInOut, onComplete: function(_) game.cameraSpeed = 1});
			game.inCutscene = false;

			spraycan.visible = spraycan.active = spraycan.cutscene = false;
			camHUD.alpha = 1;
			startCountdown();
		};
		cutsceneHandler.skipCallback = function()
		{
			cutsceneHandler.finishCallback();

			dad.dance();
			gf.dance();
			boyfriend.dance();
			dad.animation.finishCallback = null;
			gf.animation.finishCallback = null;
			
			game.moveCameraSection();
			game.cameraSpeed = 1;
			FlxTween.cancelTweensOf(FlxG.camera);
			FlxTween.cancelTweensOf(FlxG.camera.scroll);
			FlxG.camera.scroll.set(camFollow.x - FlxG.width/2, camFollow.y - FlxG.height/2);
			FlxG.camera.zoom = defaultCamZoom;
		};
		FlxG.camera.fade(FlxColor.BLACK, 2, true, null, true);
	}

	function updateABotEye(finishInstantly:Bool = false)
	{
		if(abot == null) return;
		if(PlayState.SONG.notes[Std.int(FlxMath.bound(curSection, 0, PlayState.SONG.notes.length - 1))].mustHitSection == true)
			abot.lookRight();
		else
			abot.lookLeft();

		if(finishInstantly && abot.eyes != null && abot.eyes.anim != null) abot.eyes.anim.curFrame = abot.eyes.anim.length - 1;
	}

	override function startSong()
	{
		if(abot != null) abot.snd = FlxG.sound.music;
		if(usesNeneABot && gf != null) gf.animation.finishCallback = onNeneAnimationFinished;
	}
	
	function onNeneAnimationFinished(name:String)
	{
		if(!game.startedCountdown) return;

		switch(currentNeneState)
		{
			case STATE_RAISE, STATE_LOWER:
				if (name == 'raiseKnife' || name == 'lowerKnife')
				{
					animationFinished = true;
					transitionState();
				}

			default:
				// Ignore.
		}
	}
	
	var casingGroup:FlxSpriteGroup;
	var casingFrames:FlxAtlasFrames;
	var gunPrepSnd:FlxSound;
	var bonkSnd:FlxSound;
	var lightCanSnd:FlxSound;
	var kickCanSnd:FlxSound;
	var kneeCanSnd:FlxSound;
	function precache()
	{
		var didCreateCan = false;
		function createCan()
		{
			if(didCreateCan) return;
			spraycan = new SpraycanAtlasSprite(spraycanPile.x + 530, spraycanPile.y - 240);
			add(spraycan);

			lightCanSnd = new FlxSound();
			FlxG.sound.list.add(lightCanSnd);
			lightCanSnd.loadEmbedded(Paths.sound('Darnell_Lighter'));
			
			kickCanSnd = new FlxSound();
			FlxG.sound.list.add(kickCanSnd);
			kickCanSnd.loadEmbedded(Paths.sound('Kick_Can_UP'));

			kneeCanSnd = new FlxSound();
			FlxG.sound.list.add(kneeCanSnd);
			kneeCanSnd.loadEmbedded(Paths.sound('Kick_Can_FORWARD'));
			didCreateCan = true;
		}

		var didCreateCasing = false;
		function precacheCasing()
		{
			if(didCreateCasing) return;
			if(!ClientPrefs.data.lowQuality)
			{
				casingFrames = Paths.getSparrowAtlas('PicoBullet'); //precache
				casingGroup = new FlxSpriteGroup();
				add(casingGroup);
			}
			
			gunPrepSnd = new FlxSound();
			FlxG.sound.list.add(gunPrepSnd);
			gunPrepSnd.loadEmbedded(Paths.sound('Gun_Prep'));
			didCreateCasing = true;
		}

		for (noteType in noteTypes)
		{
			switch(noteType)
			{
				case 'weekend-1-kickcan':
					createCan();
				case 'weekend-1-cockgun':
					precacheCasing();
				case 'weekend-1-firegun':
					bonkSnd = new FlxSound();
					FlxG.sound.list.add(bonkSnd);
					bonkSnd.loadEmbedded(Paths.sound('Pico_Bonk'));
			}
		}
		
		if(isStoryMode && !seenCutscene)
		{
			switch(songName)
			{
				case 'darnell':
					createCan();
					precacheCasing();
			}
		}

		for (i in 1...5)
			Paths.sound('shots/shot$i');
	}

	function setupRainShader()
	{
		rainShader = new RainShader();
		rainShader.scale = FlxG.height / 200;
		switch (songName)
		{
			case 'darnell':
				rainShaderStartIntensity = 0;
				rainShaderEndIntensity = 0.1;
			case 'lit-up':
				rainShaderStartIntensity = 0.1;
				rainShaderEndIntensity = 0.2;
			case '2hot':
				rainShaderStartIntensity = 0.2;
				rainShaderEndIntensity = 0.4;
		}
		rainShader.intensity = rainShaderStartIntensity;
		FlxG.camera.setFilters([new ShaderFilter(rainShader)]);
	}
	
	var currentNeneState:NeneState = STATE_DEFAULT;
	var animationFinished:Bool = false;
	override function update(elapsed:Float)
	{
		if(scrollingSky != null) scrollingSky.scrollX -= elapsed * 22;

		_mistTimer += elapsed;
		if (mist0 != null) mist0.y = 660 + (Math.sin(_mistTimer * 0.35) * 70);
		if (mist1 != null) mist1.y = 500 + (Math.sin(_mistTimer * 0.3) * 80);
		if (mist2 != null) mist2.y = 540 + (Math.sin(_mistTimer * 0.4) * 60);
		if (mist3 != null) mist3.y = 230 + (Math.sin(_mistTimer * 0.3) * 70);
		if (mist4 != null) mist4.y = 170 + (Math.sin(_mistTimer * 0.35) * 50);
		if (mist5 != null) mist5.y = -80 + (Math.sin(_mistTimer * 0.08) * 100);

		if(rainShader != null)
		{
			var remappedIntensityValue:Float = FlxMath.remapToRange(Conductor.songPosition, 0, (FlxG.sound.music != null ? FlxG.sound.music.length : 0), rainShaderStartIntensity, rainShaderEndIntensity);
			rainShader.intensity = remappedIntensityValue;
			rainShader.updateViewInfo(FlxG.width, FlxG.height, FlxG.camera);
			rainShader.update(elapsed);
		}
		
		if(!usesNeneABot || gf == null || !game.startedCountdown) return;

		animationFinished = gf.isAnimationFinished();
		transitionState();
	}

	function transitionState()
	{
		switch (currentNeneState)
		{
			case STATE_DEFAULT:
				if (game.health <= VULTURE_THRESHOLD)
				{
					currentNeneState = STATE_PRE_RAISE;
					gf.skipDance = true;
				}

			case STATE_PRE_RAISE:
				if (game.health > VULTURE_THRESHOLD)
				{
					currentNeneState = STATE_DEFAULT;
					gf.skipDance = false;
				}
				else if (animationFinished)
				{
					currentNeneState = STATE_RAISE;
					gf.playAnim('raiseKnife');
					gf.skipDance = true;
					gf.danced = true;
					animationFinished = false;
				}

			case STATE_RAISE:
				if (animationFinished)
				{
					currentNeneState = STATE_READY;
					animationFinished = false;
				}

			case STATE_READY:
				if (game.health > VULTURE_THRESHOLD)
				{
					currentNeneState = STATE_LOWER;
					gf.playAnim('lowerKnife');
				}

			case STATE_LOWER:
				if (animationFinished)
				{
					currentNeneState = STATE_DEFAULT;
					animationFinished = false;
					gf.skipDance = false;
				}
		}
	}

	override function sectionHit()
	{
		updateABotEye();
	}

	var lightsStop:Bool = false;
	var lastChange:Int = 0;
	var changeInterval:Int = 8;

	var carWaiting:Bool = false;
	var carInterruptable:Bool = true;
	var car2Interruptable:Bool = true;

	override function beatHit()
	{
		//if(curBeat % 2 == 0) abot.beatHit();
		if (usesNeneABot && gf != null)
		{
			switch(currentNeneState) {
				case STATE_READY:
					if (blinkCountdown == 0)
					{
						gf.playAnim('idleKnife', false);
						blinkCountdown = FlxG.random.int(MIN_BLINK_DELAY, MAX_BLINK_DELAY);
					}
					else blinkCountdown--;

				default:
					// In other states, don't interrupt the existing animation.
			}
		}

		if(ClientPrefs.data.lowQuality) return;

		if (FlxG.random.bool(10) && curBeat != (lastChange + changeInterval) && carInterruptable == true)
		{
			if(lightsStop == false)
				driveCar(phillyCars);
			else
				driveCarLights(phillyCars);
		}

		if(FlxG.random.bool(10) && curBeat != (lastChange + changeInterval) && car2Interruptable == true && lightsStop == false)
			driveCarBack(phillyCars2);

		if (curBeat == (lastChange + changeInterval)) changeLights(curBeat);
	}
	
	function changeLights(beat:Int)
	{
		lastChange = beat;
		lightsStop = !lightsStop;

		if(lightsStop)
		{
			phillyTraffic.animation.play('greentored');
			changeInterval = 20;
		}
		else
		{
			phillyTraffic.animation.play('redtogreen');
			changeInterval = 30;

			if(carWaiting == true) finishCarLights(phillyCars);
		}
	}

	function finishCarLights(sprite:BGSprite)
	{
		carWaiting = false;
		var duration:Float = FlxG.random.float(1.8, 3);
		var rotations:Array<Int> = [-5, 18];
		var offset:Array<Float> = [306.6, 168.3];
		var startdelay:Float = FlxG.random.float(0.2, 1.2);

		var path:Array<FlxPoint> = [
			FlxPoint.get(1950 - offset[0] - 80, 980 - offset[1] + 15),
			FlxPoint.get(2400 - offset[0], 980 - offset[1] - 50),
			FlxPoint.get(3102 - offset[0], 1127 - offset[1] + 40)
		];

		FlxTween.angle(sprite, rotations[0], rotations[1], duration, {ease: FlxEase.sineIn, startDelay: startdelay});
		FlxTween.quadPath(sprite, path, duration, true, {ease: FlxEase.sineIn, startDelay: startdelay, onComplete: function(_) carInterruptable = true});
	}

	function driveCarLights(sprite:BGSprite)
	{
		carInterruptable = false;
		FlxTween.cancelTweensOf(sprite);
		var variant:Int = FlxG.random.int(1,4);
		sprite.animation.play('car' + variant);
		var extraOffset = [0, 0];
		var duration:Float = 2;

		switch(variant)
		{
			case 1:
				duration = FlxG.random.float(1, 1.7);
			case 2:
				extraOffset = [20, -15];
				duration = FlxG.random.float(0.9, 1.5);
			case 3:
				extraOffset = [30, 50];
				duration = FlxG.random.float(1.5, 2.5);
			case 4:
				extraOffset = [10, 60];
				duration = FlxG.random.float(1.5, 2.5);
		}
		var rotations:Array<Int> = [-7, -5];
		var offset:Array<Float> = [306.6, 168.3];
		sprite.offset.set(extraOffset[0], extraOffset[1]);

		var path:Array<FlxPoint> = [
			FlxPoint.get(1500 - offset[0] - 20, 1049 - offset[1] - 20),
			FlxPoint.get(1770 - offset[0] - 80, 994 - offset[1] + 10),
			FlxPoint.get(1950 - offset[0] - 80, 980 - offset[1] + 15)
		];

		FlxTween.angle(sprite, rotations[0], rotations[1], duration, {ease: FlxEase.cubeOut} );
		FlxTween.quadPath(sprite, path, duration, true, {ease: FlxEase.cubeOut, onComplete: function(_)
		{
			carWaiting = true;
			if(lightsStop == false) finishCarLights(phillyCars);
		}});
	}
	
	function driveCar(sprite:BGSprite)
	{
		carInterruptable = false;
		FlxTween.cancelTweensOf(sprite);
		var variant:Int = FlxG.random.int(1,4);
		sprite.animation.play('car' + variant);

		var extraOffset = [0, 0];
		var duration:Float = 2;
		switch(variant)
		{
			case 1:
				duration = FlxG.random.float(1, 1.7);
			case 2:
				extraOffset = [20, -15];
				duration = FlxG.random.float(0.6, 1.2);
			case 3:
				extraOffset = [30, 50];
				duration = FlxG.random.float(1.5, 2.5);
			case 4:
				extraOffset = [10, 60];
				duration = FlxG.random.float(1.5, 2.5);
		}

		var offset:Array<Float> = [306.6, 168.3];
		sprite.offset.set(extraOffset[0], extraOffset[1]);

		var rotations:Array<Int> = [-8, 18];
		var path:Array<FlxPoint> = [
				FlxPoint.get(1570 - offset[0], 1049 - offset[1] - 30),
				FlxPoint.get(2400 - offset[0], 980 - offset[1] - 50),
				FlxPoint.get(3102 - offset[0], 1127 - offset[1] + 40)
		];

		FlxTween.angle(sprite, rotations[0], rotations[1], duration);
		FlxTween.quadPath(sprite, path, duration, true, {onComplete: function(_) carInterruptable = true});
	}

	function driveCarBack(sprite:FlxSprite)
	{
		car2Interruptable = false;
		FlxTween.cancelTweensOf(sprite);
		var variant:Int = FlxG.random.int(1,4);
		sprite.animation.play('car' + variant);

		var extraOffset = [0, 0];
		var duration:Float = 2;
		switch(variant)
		{
			case 1:
				duration = FlxG.random.float(1, 1.7);
			case 2:
				extraOffset = [20, -15];
				duration = FlxG.random.float(0.6, 1.2);
			case 3:
				extraOffset = [30, 50];
				duration = FlxG.random.float(1.5, 2.5);
			case 4:
				extraOffset = [10, 60];
				duration = FlxG.random.float(1.5, 2.5);
		}

		var offset:Array<Float> = [306.6, 168.3];
		sprite.offset.set(extraOffset[0], extraOffset[1]);

		var rotations:Array<Int> = [18, -8];
		var path:Array<FlxPoint> = [
				FlxPoint.get(3102 - offset[0], 1127 - offset[1] + 60),
				FlxPoint.get(2400 - offset[0], 980 - offset[1] - 30),
				FlxPoint.get(1570 - offset[0], 1049 - offset[1] - 10)
		];

		FlxTween.angle(sprite, rotations[0], rotations[1], duration);
		FlxTween.quadPath(sprite, path, duration, true, {onComplete: function(_) car2Interruptable = true});
	}

	override function goodNoteHit(note:Note)
	{
		// 10% chance of playing combo50/combo100 animations for Nene
		if(FlxG.random.bool(10))
		{
			switch(game.combo)
			{
				case 50, 100:
					var animToPlay = 'combo${game.combo}';
					if(gf.animation.exists(animToPlay))
					{
						gf.playAnim(animToPlay);
						gf.specialAnim = true;
					}
			}
		}

		switch(note.noteType)
		{
			case 'weekend-1-cockgun': // HE'S PULLING HIS COCK OUT
				boyfriend.holdTimer = 0;
				boyfriend.playAnim('cock', true);
				boyfriend.specialAnim = true;
				gunPrepSnd.play();

				boyfriend.animation.callback = function(name:String, frameNumber:Int, frameIndex:Int)
				{
					switch(name)
					{
						case 'cock':
							if(frameNumber == 3)
							{
								boyfriend.animation.callback = null;
								createCasing();
							}
						default: boyfriend.animation.callback = null;
					}
				}

				game.notes.forEachAlive(function(note:Note)
				{
					if(note.noteType == 'weekend-1-firegun')
						note.blockHit = false;
				});
				showPicoFade();

			case 'weekend-1-firegun':
				boyfriend.holdTimer = 0;
				boyfriend.playAnim('shoot', true);
				boyfriend.specialAnim = true;
				FlxG.sound.play(Paths.soundRandom('shots/shot', 1, 4));
				spraycan.playCanShot();

				new FlxTimer().start(1/24, function(tmr)
				{
					darkenStageProps();
				});
		}
	}

	function createCasing()
	{
		if(ClientPrefs.data.lowQuality) return;

		var casing = new FlxSprite(boyfriend.x + 250, boyfriend.y + 100);
		casing.frames = casingFrames;
		casing.animation.addByPrefix('pop', 'Pop0', 24, false);
		casing.animation.addByPrefix('idle', 'Bullet0', 24, true);
		casing.animation.play('pop', true);
		
		casing.animation.callback = function(name:String, frameNumber:Int, frameIndex:Int)
		{
			if (name == 'pop' && frameNumber == 40)
			{
				// Get the end position of the bullet dynamically.
				casing.x = casing.x + casing.frame.offset.x - 1;
				casing.y = casing.y + casing.frame.offset.y + 1;
		
				casing.angle = 125.1; // Copied from FLA
		
				// Okay this is the neat part, we can set the velocity and angular acceleration to make it roll without editing update().
				var randomFactorA:Float = FlxG.random.float(3, 10);
				var randomFactorB:Float = FlxG.random.float(1.0, 2.0);
				casing.velocity.x = 20 * randomFactorB;
				casing.drag.x = randomFactorA * randomFactorB;

casing.angularVelocity = 100;
				// Calculated to ensure angular acceleration is maintained through the whole roll.
				casing.angularDrag = (casing.drag.x / casing.velocity.x) * 100;
		
				casing.animation.play('idle');
				casing.animation.callback = null; // Save performance.
			}
		};
		casingGroup.add(casing);
	}

	override function onSongRetry()
	{
		canBaseCamZoom = null;
	}

	override function opponentNoteHit(note:Note)
	{
		var sndTime:Float = note.strumTime - Conductor.songPosition;
		switch(note.noteType)
		{
			case 'weekend-1-lightcan':
				dad.holdTimer = 0;
				dad.playAnim('lightCan', true);
				dad.specialAnim = true;
				lightCanSnd.play(true, sndTime - 65);
				
				game.isCameraOnForcedPos = true;
				if (canBaseCamZoom == null)
					canBaseCamZoom = Math.max(0.1, game.defaultCamZoom);
				game.defaultCamZoom = canBaseCamZoom + 0.1;
				game.moveCamera(true);
				game.cameraSpeed = 2;
				camFollow.x -= 100;
			case 'weekend-1-kickcan':
				dad.holdTimer = 0;
				dad.playAnim('kickCan', true);
				dad.specialAnim = true;
				kickCanSnd.play(true, sndTime - 50);
				spraycan.playCanStart();
				camFollow.x += 250;
				game.cameraSpeed = 1.5;
				game.defaultCamZoom = (canBaseCamZoom != null) ? canBaseCamZoom : Math.max(0.1, game.defaultCamZoom - 0.1);
				canBaseCamZoom = null;
				
				new FlxTimer().start(1.1, function(_) {
					game.isCameraOnForcedPos = false;
					game.moveCameraSection();
					game.cameraSpeed = 1;
				});
			case 'weekend-1-kneecan':
				dad.holdTimer = 0;
				dad.playAnim('kneeCan', true);
				dad.specialAnim = true;
				kneeCanSnd.play(true, sndTime - 22);
		}
	}
	
	var picoFlicker:FlxTimer = null;
	override function noteMiss(note:Note)
	{
		switch(note.noteType)
		{
			case 'weekend-1-firegun':
				boyfriend.playAnim('shootMISS', true);
				boyfriend.specialAnim = true;
				bonkSnd.play();
				
				if(picoFlicker != null)
				{
					picoFlicker.cancel();
					picoFlicker.destroy();
				}
				picoFlicker = null;

				boyfriend.animation.finishCallback = function(name:String)
				{
					if (name == 'shootMISS' && game.health > 0.0 && !game.practiceMode && game.gameOverTimer == null)
					{
						//FlxFlicker was crashing so fuck it, FlxTimer all the way
						picoFlicker = new FlxTimer().start(1 / 30, function(tmr:FlxTimer)
						{
							boyfriend.visible = !boyfriend.visible;
							if(tmr.loopsLeft == 0)
							{
								boyfriend.visible = true;
								picoFlicker = new FlxTimer().start(1 / 60, function(tmr2:FlxTimer)
								{
									boyfriend.visible = !boyfriend.visible;
									if(tmr2.loopsLeft == 0)
									{
										boyfriend.visible = true;
										//trace('test 2');
									}
								}, 30);
							}
						}, 30);
						//trace('test');
					}
					boyfriend.animation.finishCallback = null;
				}
				
				game.health -= 0.4;
				if(game.health <= 0.0 && !game.practiceMode)
				{
					GameOverSubstate.deathSoundName = 'fnf_loss_sfx-pico-explode';
					GameOverSubstate.loopSoundName = 'gameOverStart-pico-explode';
					GameOverSubstate.characterName = 'pico-explosion-dead';
				}
		}
	}

	function showPicoFade()
	{
		if(ClientPrefs.data.lowQuality) return;
		if(picoFade == null || boyfriend == null || boyfriend.frames == null || boyfriend.frame == null || !Paths.isGraphicValid(boyfriend.graphic)) return;

		picoFade.setPosition(boyfriend.x, boyfriend.y);
		picoFade.frames = boyfriend.frames;
		picoFade.frame = boyfriend.frame;
		picoFade.alpha = 0.3;
		picoFade.scale.set(1, 1);
		picoFade.updateHitbox();
		picoFade.visible = true;

		FlxTween.cancelTweensOf(picoFade.scale);
		FlxTween.cancelTweensOf(picoFade);
		FlxTween.tween(picoFade.scale, {x: 1.3, y: 1.3}, 0.4);
		FlxTween.tween(picoFade, {alpha: 0}, 0.4, {onComplete: (_) -> (picoFade.visible = false)});
	}
	
	function darkenStageProps()
	{
		// Darken the background, then fade it back.
		for (sprite in darkenable)
		{
			if (sprite == null) continue;
			// If not excluded, darken.
			sprite.color = 0xFF111111;
			new FlxTimer().start(1/24, (tmr) ->
			{
				if (sprite == null || !sprite.exists) return;
				sprite.color = 0xFF222222;
				FlxTween.color(sprite, 1.4, 0xFF222222, 0xFFFFFFFF);
			});
		}
	}
}