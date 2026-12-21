package states.stages;

import objects.Character;
import shaders.RainShader;

class Spooky extends BaseStage
{
	var halloweenBG:BGSprite;
	var halloweenWhite:BGSprite;
	var isErect:Bool = false;
	var bgTrees:BGSprite;
	var bgLight:BGSprite;
	var stairsLight:BGSprite;
	var rainShader:RainShader;
	var darkCharShader:shaders.AdjustColorShader;
	var litCharShader:shaders.AdjustColorShader;

	// Official V-Slice lit character twins placed right behind bf-dark / spooky-dark / gf-dark
	var litBf:Character = null;
	var litDad:Character = null;
	var litGf:Character = null;
	var litTwins:Array<{dark:Character, twin:Character, offX:Float, offY:Float}> = [];
	var lightningSeqTimers:Array<FlxTimer> = [];

	override function create()
	{
		var diff = Difficulty.getString().toLowerCase();
		isErect = (curStage == 'spookyErect' || diff == 'erect' || diff == 'nightmare');

		var solid = new FlxSprite(-1500, -1000).makeGraphic(5500, 3500, 0xFF242336);
		solid.scrollFactor.set(0, 0);
		add(solid);

		if (isErect && Paths.image('erect/bgDark') != null)
		{
			if (!ClientPrefs.data.lowQuality)
			{
				bgTrees = new BGSprite('erect/bgtrees', 200, 50, 0.8, 0.8, ['bgtrees'], true);
				if (bgTrees.animation != null && bgTrees.animation.curAnim != null)
					bgTrees.animation.curAnim.frameRate = 5;
				if (ClientPrefs.data.shaders)
				{
					rainShader = new RainShader();
					rainShader.scale = (FlxG.height / 200.0) * 2.0;
					rainShader.intensity = 0.4;
					rainShader.spriteMode = true;
					rainShader.rainColor = 0xFF6680cc;
					if (bgTrees.frame != null)
						rainShader.updateFrameInfo(bgTrees.frame);
					bgTrees.shader = rainShader;
				}
				add(bgTrees);
			}
			var bgDark = new BGSprite('erect/bgDark', -560, -220, 1.0, 1.0);
			add(bgDark);

			bgLight = new BGSprite('erect/bgLight', -560, -220, 1.0, 1.0);
			bgLight.alpha = 0.0001;
			add(bgLight);
		}
		else
		{
			if(!ClientPrefs.data.lowQuality) {
				halloweenBG = new BGSprite('halloween_bg', -200, -100, ['halloweem bg0', 'halloweem bg lightning strike']);
			} else {
				halloweenBG = new BGSprite('halloween_bg_low', -200, -100);
			}
			add(halloweenBG);
		}

		//PRECACHE SOUNDS
		Paths.sound('thunder_1');
		Paths.sound('thunder_2');

		//Monster cutscene
		if (isStoryMode && !seenCutscene)
		{
			switch(songName)
			{
				case 'monster':
					setStartCallback(monsterCutscene);
			}
		}
	}

	function attachLitTwin(darkChar:Character, litCharId:String, grp:FlxSpriteGroup, isPlayer:Bool, offX:Float = 0, offY:Float = 0):Character
	{
		if (darkChar == null || grp == null) return null;
		var twin:Character = null;
		try
		{
			twin = new Character(0, 0, litCharId, isPlayer);
		}
		catch (_:Dynamic)
		{
			return null;
		}
		if (twin == null || twin.missingCharacter) return null;

		twin.scrollFactor.copyFrom(darkChar.scrollFactor);
		twin.scale.copyFrom(darkChar.scale);
		twin.flipX = darkChar.flipX;
		twin.alpha = 0.0001;
		var darkIdx:Int = grp.members.indexOf(darkChar);
		if (darkIdx >= 0)
			grp.insert(darkIdx, twin);
		else
			grp.insert(0, twin);
		twin.setPosition(darkChar.x + offX, darkChar.y + offY);

		var curAnim:String = darkChar.getAnimationName();
		if (curAnim != null && curAnim.length > 0 && twin.hasAnimation(curAnim))
			twin.playAnim(curAnim, true);
		else
			twin.dance();

		var entry = {dark: darkChar, twin: twin, offX: offX, offY: offY};
		litTwins.push(entry);

		darkChar.onPlayAnimCallback = function(anim:String, force:Bool, rev:Bool, frame:Int)
		{
			if (twin != null && twin.exists)
			{
				twin.setPosition(darkChar.x + entry.offX, darkChar.y + entry.offY);
				if (twin.hasAnimation(anim))
					twin.playAnim(anim, force, rev, frame);
			}
		};
		return twin;
	}

	override function createPost()
	{
		if (isErect && Paths.image('erect/stairsDark') != null)
		{
			var stairsDark = new BGSprite('erect/stairsDark', 966, -225, 1.0, 1.0);
			add(stairsDark);

			stairsLight = new BGSprite('erect/stairsLight', 966, -225, 1.0, 1.0);
			stairsLight.alpha = 0.0001;
			add(stairsLight);

			if (boyfriend != null && boyfriend.curCharacter == 'bf-dark')
				litBf = attachLitTwin(boyfriend, 'bf-vslice', boyfriendGroup, true);
			else if (boyfriend != null && boyfriend.curCharacter == 'pico-dark')
			{
				litBf = attachLitTwin(boyfriend, 'pico-playable', boyfriendGroup, true, 119, 66);
				if (litBf != null && litBf.isAnimateAtlas)
					for (lt in litTwins) if (lt.twin == litBf) { lt.offX = 0; lt.offY = 0; }
			}
			if (dad != null && dad.curCharacter == 'spooky-dark')
				litDad = attachLitTwin(dad, 'spooky', dadGroup, false);
			if (gf != null && gf.curCharacter == 'gf-dark')
				litGf = attachLitTwin(gf, 'gf-vslice', gfGroup, false);
			else if (gf != null && gf.curCharacter == 'nene-dark')
			{
				litGf = attachLitTwin(gf, 'nene', gfGroup, false, 9, 70);
				if (litGf != null && litGf.isAnimateAtlas)
					for (lt in litTwins) if (lt.twin == litGf) { lt.offX = 0; lt.offY = 0; }
			}

			// graceful fallback shader for any character slot overridden by an online custom skin
			if (ClientPrefs.data.shaders)
			{
				darkCharShader = new shaders.AdjustColorShader(-18, -28, -46, -12);
				litCharShader = new shaders.AdjustColorShader(0, 0, 8, 6);
				if (boyfriend != null && litBf == null) boyfriend.shader = darkCharShader;
				if (gf != null && litGf == null) gf.shader = darkCharShader;
				if (dad != null && litDad == null) dad.shader = darkCharShader;
			}
		}

		halloweenWhite = new BGSprite(null, -800, -400, 0, 0);
		halloweenWhite.makeGraphic(Std.int(FlxG.width * 2), Std.int(FlxG.height * 2), FlxColor.WHITE);
		halloweenWhite.alpha = 0;
		halloweenWhite.blend = ADD;
		add(halloweenWhite);
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (!isErect) return;

		if (rainShader != null && bgTrees != null)
		{
			rainShader.update(elapsed);
			if (bgTrees.frame != null)
				rainShader.updateFrameInfo(bgTrees.frame);
		}

		for (entry in litTwins)
			syncLitTwinAlpha(entry.dark, entry.twin, entry.offX, entry.offY);
	}

	inline function syncLitTwinAlpha(darkChar:Character, twin:Character, offX:Float = 0, offY:Float = 0)
	{
		if (darkChar == null || twin == null || !twin.exists) return;
		twin.setPosition(darkChar.x + offX, darkChar.y + offY);
		twin.alpha = (darkChar.alpha < 0.999) ? 1.0 : 0.0001;
	}

	function cancelErectLightning()
	{
		for (t in lightningSeqTimers)
			if (t != null) t.cancel();
		lightningSeqTimers = [];
		if (bgLight != null) FlxTween.cancelTweensOf(bgLight);
		if (stairsLight != null) FlxTween.cancelTweensOf(stairsLight);
		if (litBf != null && boyfriend != null) FlxTween.cancelTweensOf(boyfriend);
		if (litDad != null && dad != null) FlxTween.cancelTweensOf(dad);
		if (litGf != null && gf != null) FlxTween.cancelTweensOf(gf);
	}

	function applyErectLightningState(lit:Bool)
	{
		var lightAlpha:Float = lit ? 1.0 : 0.0001;
		var darkAlpha:Float = lit ? 0.0 : 1.0;

		if (bgLight != null) bgLight.alpha = lightAlpha;
		if (stairsLight != null) stairsLight.alpha = lightAlpha;

		if (litBf != null && boyfriend != null)
		{
			boyfriend.alpha = darkAlpha;
			litBf.alpha = lit ? 1.0 : 0.0001;
		}
		else if (boyfriend != null && ClientPrefs.data.shaders && darkCharShader != null && litCharShader != null)
		{
			boyfriend.shader = lit ? litCharShader : darkCharShader;
		}

		if (litDad != null && dad != null)
		{
			dad.alpha = darkAlpha;
			litDad.alpha = lit ? 1.0 : 0.0001;
		}
		else if (dad != null && ClientPrefs.data.shaders && darkCharShader != null && litCharShader != null)
		{
			dad.shader = lit ? litCharShader : darkCharShader;
		}

		if (litGf != null && gf != null)
		{
			gf.alpha = darkAlpha;
			litGf.alpha = lit ? 1.0 : 0.0001;
		}
		else if (gf != null && ClientPrefs.data.shaders && darkCharShader != null && litCharShader != null)
		{
			gf.shader = lit ? litCharShader : darkCharShader;
		}
	}

	var lightningStrikeBeat:Int = 0;
	var lightningOffset:Int = 8;
	override function beatHit()
	{
		// Exact official V-Slice scripted lightning sync at beat 4 of Spookeez Erect/Nightmare
		if (isErect && curBeat == 4 && songName == 'spookeez')
		{
			lightningStrikeShit(false);
		}
		if (FlxG.random.bool(10) && curBeat > lightningStrikeBeat + lightningOffset)
		{
			lightningStrikeShit(true);
		}
	}

	function lightningStrikeShit(playSound:Bool = true)
	{
		if (playSound)
			FlxG.sound.play(Paths.soundRandom('thunder_', 1, 2));
		if(!ClientPrefs.data.lowQuality && halloweenBG != null) halloweenBG.animation.play('halloweem bg lightning strike');

		lightningStrikeBeat = curBeat;
		lightningOffset = FlxG.random.int(8, 24);

		if(boyfriend != null && boyfriend.hasAnimation('scared') && boyfriend.getAnimationName() != 'cheer')
			boyfriend.playAnim('scared', true);

		if(dad != null && dad.hasAnimation('scared'))
			dad.playAnim('scared', true);

		if(gf != null && gf.hasAnimation('scared'))
			gf.playAnim('scared', true);

		if(ClientPrefs.data.camZooms) {
			FlxG.camera.zoom += 0.015;
			camHUD.zoom += 0.03;

			if(!game.camZooming) { //Just a way for preventing it to be permanently zoomed until Skid & Pump hits a note
				FlxTween.tween(FlxG.camera, {zoom: defaultCamZoom}, 0.5);
				FlxTween.tween(camHUD, {zoom: 1}, 0.5);
			}
		}

		if (isErect && bgLight != null && stairsLight != null)
		{
			// Exact official Funkin spookyMansionErect.hxc double-flash sequence:
			// t = 0.00s: flash 1 ON
			cancelErectLightning();
			applyErectLightningState(true);

			var t1 = new FlxTimer().start(0.06, function(_)
			{
				applyErectLightningState(false);
			});
			var t2 = new FlxTimer().start(0.12, function(_)
			{
				applyErectLightningState(true);
				FlxTween.tween(bgLight, {alpha: 0.0001}, 1.5);
				FlxTween.tween(stairsLight, {alpha: 0.0001}, 1.5, {
					onComplete: function(_)
					{
						if (ClientPrefs.data.shaders && darkCharShader != null)
						{
							if (boyfriend != null && litBf == null) boyfriend.shader = darkCharShader;
							if (dad != null && litDad == null) dad.shader = darkCharShader;
							if (gf != null && litGf == null) gf.shader = darkCharShader;
						}
					}
				});
				if (litBf != null && boyfriend != null)
					FlxTween.tween(boyfriend, {alpha: 1.0}, 1.5);
				if (litDad != null && dad != null)
					FlxTween.tween(dad, {alpha: 1.0}, 1.5);
				if (litGf != null && gf != null)
					FlxTween.tween(gf, {alpha: 1.0}, 1.5);
			});
			lightningSeqTimers.push(t1);
			lightningSeqTimers.push(t2);
		}
		else if(ClientPrefs.data.flashing) {
			halloweenWhite.alpha = 0.4;
			FlxTween.tween(halloweenWhite, {alpha: 0.5}, 0.075);
			FlxTween.tween(halloweenWhite, {alpha: 0}, 0.25, {startDelay: 0.15});
		}
	}

	override function onSongRetry()
	{
		super.onSongRetry();
		if (isErect)
		{
			cancelErectLightning();
			lightningStrikeBeat = 0;
			lightningOffset = 8;
			applyErectLightningState(false);
		}
	}

	override function destroy()
	{
		cancelErectLightning();
		if (boyfriend != null) boyfriend.onPlayAnimCallback = null;
		if (dad != null) dad.onPlayAnimCallback = null;
		if (gf != null) gf.onPlayAnimCallback = null;
		super.destroy();
	}

	function monsterCutscene()
	{
		inCutscene = true;
		camHUD.visible = false;

		FlxG.camera.focusOn(new FlxPoint(dad.getMidpoint().x + 150, dad.getMidpoint().y - 100));

		// character anims
		FlxG.sound.play(Paths.soundRandom('thunder_', 1, 2));
		if(gf != null) gf.playAnim('scared', true);
		boyfriend.playAnim('scared', true);

		// white flash
		var whiteScreen = new FlxSprite().makeGraphic(Std.int(FlxG.width * 2), Std.int(FlxG.height * 2), FlxColor.WHITE);
		whiteScreen.scrollFactor.set();
		whiteScreen.blend = ADD;
		add(whiteScreen);
		FlxTween.tween(whiteScreen, {alpha: 0}, 1, {
			startDelay: 0.1,
			ease: FlxEase.linear,
			onComplete: function(twn:FlxTween)
			{
				remove(whiteScreen);
				whiteScreen.destroy();

				camHUD.visible = true;
				startCountdown();
			}
		});
	}
}