package states.stages;

import flixel.addons.display.FlxBackdrop;
import flixel.util.FlxAxes;
import states.stages.objects.*;

enum HenchmenKillState
{
	WAIT;
	KILLING;
	SPEEDING_OFFSCREEN;
	SPEEDING;
	STOPPING;
}

class Limo extends BaseStage
{
	var grpLimoDancers:FlxTypedGroup<BackgroundDancer>;
	var fastCar:BGSprite;
	var fastCarCanDrive:Bool = true;

	// event
	var limoKillingState:HenchmenKillState = WAIT;
	var limoMetalPole:BGSprite;
	var limoLight:BGSprite;
	var limoCorpse:BGSprite;
	var limoCorpseTwo:BGSprite;
	var bgLimo:BGSprite;
	var grpLimoParticles:FlxTypedGroup<BGSprite>;
	var dancersDiff:Float = 320;
	var isErect:Bool = false;
	var hasErectAssets:Bool = false;
	var shootingStar:BGSprite;
	var shootingStarBeat:Int = 0;
	var shootingStarOffset:Int = 2;
	var mist1:FlxBackdrop;
	var mist2:FlxBackdrop;
	var mist3:FlxBackdrop;
	var mist4:FlxBackdrop;
	var mist5:FlxBackdrop;
	var _mistTimer:Float = 0;

	override function create()
	{
		var diff = Difficulty.getString().toLowerCase();
		isErect = (curStage == 'limoErect' || diff == 'erect' || diff == 'nightmare');
		hasErectAssets = (isErect && Paths.image('limo/erect/limoSunset') != null);

		var skyBG = new BGSprite(hasErectAssets ? 'limo/erect/limoSunset' : 'limo/limoSunset', hasErectAssets ? -180 : -180, -80, 0.1, 0.1);
		if (!hasErectAssets)
		{
			skyBG.scale.set(1.12, 1.05);
			skyBG.updateHitbox();
		}
		else
		{
			skyBG.scale.set(0.95, 0.95);
			skyBG.updateHitbox();
		}
		add(skyBG);

		if(!ClientPrefs.data.lowQuality) {
			if (hasErectAssets && Paths.image('limo/erect/shooting star') != null)
			{
				shootingStar = new BGSprite('limo/erect/shooting star', 200, 0, 0.12, 0.12, ['shooting star'], false);
				shootingStar.blend = ADD;
				shootingStar.visible = false;
				add(shootingStar);
			}

			if (hasErectAssets && Paths.image('limo/erect/mistMid') != null)
			{
				mist5 = new FlxBackdrop(Paths.image('limo/erect/mistMid'), FlxAxes.X);
				mist5.setPosition(-650, -400);
				mist5.scrollFactor.set(0.2, 0.2);
				mist5.blend = ADD;
				mist5.color = 0xFFE7A480;
				mist5.alpha = 1;
				mist5.velocity.x = 100;
				mist5.scale.set(1.5, 1.5);
				add(mist5);
			}

			limoMetalPole = new BGSprite('gore/metalPole', -500, 220, 0.4, 0.4);
			add(limoMetalPole);

			bgLimo = new BGSprite(
				hasErectAssets ? 'limo/erect/bgLimo' : 'limo/bgLimo',
				-200,
				480,
				0.4,
				0.4,
				[hasErectAssets ? 'background limo blue' : 'background limo pink'],
				true
			);
			add(bgLimo);

			limoCorpse = new BGSprite('gore/noooooo', -500, limoMetalPole.y - 130, 0.4, 0.4, ['Henchmen on rail'], true);
			add(limoCorpse);

			limoCorpseTwo = new BGSprite('gore/noooooo', -500, limoMetalPole.y, 0.4, 0.4, ['henchmen death'], true);
			add(limoCorpseTwo);

			grpLimoDancers = new FlxTypedGroup<BackgroundDancer>();
			add(grpLimoDancers);

			for (i in 0...5)
			{
				var dancer = new BackgroundDancer((370 * i) + dancersDiff + bgLimo.x, bgLimo.y - 400);
				dancer.scrollFactor.set(0.4, 0.4);
				grpLimoDancers.add(dancer);
			}

			limoLight = new BGSprite('gore/coldHeartKiller', limoMetalPole.x - 180, limoMetalPole.y - 80, 0.4, 0.4);
			add(limoLight);

			grpLimoParticles = new FlxTypedGroup<BGSprite>();
			add(grpLimoParticles);

			//PRECACHE BLOOD
			var particle = new BGSprite('gore/stupidBlood', -400, -400, 0.4, 0.4, ['blood'], false);
			particle.alpha = 0.01;
			grpLimoParticles.add(particle);
			resetLimoKill();

			//PRECACHE SOUND
			Paths.sound('dancerdeath');
			setDefaultGF('gf-car');
		}

		fastCar = new BGSprite('limo/fastCarLol', -300, 160);
		fastCar.active = true;
	}
	override function createPost()
	{
		resetFastCar();
		if (hasErectAssets && !ClientPrefs.data.lowQuality && Paths.image('limo/erect/mistBack') != null)
		{
			mist4 = new FlxBackdrop(Paths.image('limo/erect/mistBack'), FlxAxes.X);
			mist4.setPosition(-650, -380);
			mist4.scrollFactor.set(0.6, 0.6);
			mist4.blend = ADD;
			mist4.color = 0xFF9C77C7;
			mist4.alpha = 1;
			mist4.velocity.x = 700;
			mist4.scale.set(1.5, 1.5);
			addBehindGF(mist4);

			mist3 = new FlxBackdrop(Paths.image('limo/erect/mistMid'), FlxAxes.X);
			mist3.setPosition(-650, -100);
			mist3.scrollFactor.set(0.8, 0.8);
			mist3.blend = ADD;
			mist3.color = 0xFFA7D9BE;
			mist3.alpha = 0.5;
			mist3.velocity.x = 900;
			mist3.scale.set(1.5, 1.5);
			addBehindGF(mist3);
		}

		addBehindGF(fastCar);
		
		var limo = new BGSprite(hasErectAssets ? 'limo/erect/limoDrive' : 'limo/limoDrive', -120, hasErectAssets ? 520 : 550, 1, 1, ['Limo stage'], true);
		addBehindDad(limo); // Layer limo in front of GF and behind Dad/BF (matches vanilla Week 4)

		if (hasErectAssets && !ClientPrefs.data.lowQuality && Paths.image('limo/erect/mistMid') != null)
		{
			mist1 = new FlxBackdrop(Paths.image('limo/erect/mistMid'), FlxAxes.X);
			mist1.setPosition(-650, -100);
			mist1.scrollFactor.set(1.1, 1.1);
			mist1.blend = ADD;
			mist1.color = 0xFFC6BFDE;
			mist1.alpha = 0.4;
			mist1.velocity.x = 1700;
			mist1.scale.set(1.3, 1.3);
			add(mist1);

			mist2 = new FlxBackdrop(Paths.image('limo/erect/mistBack'), FlxAxes.X);
			mist2.setPosition(-650, -100);
			mist2.scrollFactor.set(1.2, 1.2);
			mist2.blend = ADD;
			mist2.color = 0xFF6A4DA1;
			mist2.alpha = 1;
			mist2.velocity.x = 2100;
			add(mist2);
		}

		if (isErect && ClientPrefs.data.shaders)
		{
			var erectShader = new shaders.AdjustColorShader(-30, -20, -30, 0);
			if (boyfriend != null) boyfriend.shader = erectShader;
			if (dad != null) dad.shader = erectShader;
			if (gf != null) gf.shader = erectShader;
			if (fastCar != null) fastCar.shader = erectShader;
			if (grpLimoDancers != null)
			{
				grpLimoDancers.forEach(function(d:BackgroundDancer) {
					if (d != null) d.shader = erectShader;
				});
			}
		}
	}

	var limoSpeed:Float = 0;
	override function update(elapsed:Float)
	{
		_mistTimer += elapsed;
		if (mist1 != null) mist1.y = 100 + (Math.sin(_mistTimer) * 200);
		if (mist2 != null) mist2.y = 0 + (Math.sin(_mistTimer * 0.8) * 100);
		if (mist3 != null) mist3.y = -20 + (Math.sin(_mistTimer * 0.5) * 200);
		if (mist4 != null) mist4.y = -180 + (Math.sin(_mistTimer * 0.4) * 300);
		if (mist5 != null) mist5.y = -450 + (Math.sin(_mistTimer * 0.2) * 150);

		if(!ClientPrefs.data.lowQuality) {
			grpLimoParticles.forEach(function(spr:BGSprite) {
				if(spr.animation.curAnim.finished) {
					spr.kill();
					grpLimoParticles.remove(spr, true);
					spr.destroy();
				}
			});

			switch(limoKillingState) {
				case KILLING:
					limoMetalPole.x += 5000 * elapsed;
					limoLight.x = limoMetalPole.x - 180;
					limoCorpse.x = limoLight.x - 50;
					limoCorpseTwo.x = limoLight.x + 35;

					var dancers:Array<BackgroundDancer> = grpLimoDancers.members;
					for (i in 0...dancers.length) {
						if(dancers[i].x < FlxG.width * 1.5 && limoLight.x > (370 * i) + 170) {
							switch(i) {
								case 0 | 3:
									if(i == 0) FlxG.sound.play(Paths.sound('dancerdeath'), 0.5);

									var diffStr = i == 3 ? ' 2 ' : ' ';
									var particle = new BGSprite('gore/noooooo', dancers[i].x + 200, dancers[i].y, 0.4, 0.4, ['hench leg spin' + diffStr + 'PINK'], false);
									grpLimoParticles.add(particle);
									var particle = new BGSprite('gore/noooooo', dancers[i].x + 160, dancers[i].y + 200, 0.4, 0.4, ['hench arm spin' + diffStr + 'PINK'], false);
									grpLimoParticles.add(particle);
									var particle = new BGSprite('gore/noooooo', dancers[i].x, dancers[i].y + 50, 0.4, 0.4, ['hench head spin' + diffStr + 'PINK'], false);
									grpLimoParticles.add(particle);

									var particle = new BGSprite('gore/stupidBlood', dancers[i].x - 110, dancers[i].y + 20, 0.4, 0.4, ['blood'], false);
									particle.flipX = true;
									particle.angle = -57.5;
									grpLimoParticles.add(particle);
								case 1:
									limoCorpse.visible = true;
								case 2:
									limoCorpseTwo.visible = true;
							} //Note: Nobody cares about the fifth dancer because he is mostly hidden offscreen :(
							dancers[i].x += FlxG.width * 2;
						}
					}

					if(limoMetalPole.x > FlxG.width * 2) {
						resetLimoKill();
						limoSpeed = 800;
						limoKillingState = SPEEDING_OFFSCREEN;
					}

				case SPEEDING_OFFSCREEN:
					limoSpeed -= 4000 * elapsed;
					bgLimo.x -= limoSpeed * elapsed;
					if(bgLimo.x > FlxG.width * 1.5) {
						limoSpeed = 3000;
						limoKillingState = SPEEDING;
					}

				case SPEEDING:
					limoSpeed -= 2000 * elapsed;
					if(limoSpeed < 1000) limoSpeed = 1000;

					bgLimo.x -= limoSpeed * elapsed;
					if(bgLimo.x < -275) {
						limoKillingState = STOPPING;
						limoSpeed = 800;
					}
					dancersParenting();

				case STOPPING:
					bgLimo.x = FlxMath.lerp(-150, bgLimo.x, Math.exp(-elapsed * 9));
					if(Math.round(bgLimo.x) == -150) {
						bgLimo.x = -150;
						limoKillingState = WAIT;
					}
					dancersParenting();

				default: //nothing
			}
		}
	}

	override function beatHit()
	{
		if(!ClientPrefs.data.lowQuality) {
			grpLimoDancers.forEach(function(dancer:BackgroundDancer)
			{
				dancer.dance();
			});
		}

		if (FlxG.random.bool(10) && fastCarCanDrive)
			fastCarDrive();

		if (hasErectAssets && shootingStar != null && !ClientPrefs.data.lowQuality)
		{
			if (shootingStar.visible && shootingStar.animation.curAnim != null && shootingStar.animation.curAnim.finished)
				shootingStar.visible = false;
			if (FlxG.random.bool(10) && curBeat > (shootingStarBeat + shootingStarOffset))
			{
				shootingStar.x = FlxG.random.int(50, 900);
				shootingStar.y = FlxG.random.int(-10, 20);
				shootingStar.flipX = FlxG.random.bool(50);
				shootingStar.visible = true;
				shootingStar.animation.play('shooting star', true);
				shootingStarBeat = curBeat;
				shootingStarOffset = FlxG.random.int(4, 8);
			}
		}
	}
	
	// Substates for pausing/resuming tweens and timers
	override function closeSubState()
	{
		if(paused)
		{
			if(carTimer != null) carTimer.active = true;
		}
	}

	override function openSubState(SubState:flixel.FlxSubState)
	{
		if(paused)
		{
			if(carTimer != null) carTimer.active = false;
		}
	}

	override function eventCalled(eventName:String, value1:String, value2:String, flValue1:Null<Float>, flValue2:Null<Float>, strumTime:Float)
	{
		switch(eventName)
		{
			case "Kill Henchmen":
				killHenchmen();
		}
	}

	function dancersParenting()
	{
		var dancers:Array<BackgroundDancer> = grpLimoDancers.members;
		for (i in 0...dancers.length) {
			dancers[i].x = (370 * i) + dancersDiff + bgLimo.x;
		}
	}
	
	function resetLimoKill()
	{
		limoMetalPole.x = -500;
		limoMetalPole.visible = false;
		limoLight.x = -500;
		limoLight.visible = false;
		limoCorpse.x = -500;
		limoCorpse.visible = false;
		limoCorpseTwo.x = -500;
		limoCorpseTwo.visible = false;
	}

	function resetFastCar()
	{
		fastCar.x = -12600;
		fastCar.y = FlxG.random.int(140, 250);
		fastCar.velocity.x = 0;
		fastCarCanDrive = true;
	}

	var carTimer:FlxTimer;
	function fastCarDrive()
	{
		//trace('Car drive');
		FlxG.sound.play(Paths.soundRandom('carPass', 0, 1), 0.7);

		fastCar.velocity.x = FlxG.random.int(30600, 39600);
		fastCarCanDrive = false;
		carTimer = new FlxTimer().start(2, function(tmr:FlxTimer)
		{
			resetFastCar();
			carTimer = null;
		});
	}

	function killHenchmen()
	{
		if(!ClientPrefs.data.lowQuality) {
			if(limoKillingState == WAIT) {
				limoMetalPole.x = -400;
				limoMetalPole.visible = true;
				limoLight.visible = true;
				limoCorpse.visible = false;
				limoCorpseTwo.visible = false;
				limoKillingState = KILLING;

				#if ACHIEVEMENTS_ALLOWED
				var kills = Achievements.addScore("roadkill_enthusiast");
				FlxG.log.add('Henchmen kills: $kills');
				#end
			}
		}
	}
}