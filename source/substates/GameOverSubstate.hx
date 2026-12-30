package substates;

import backend.WeekData;

import objects.Character;
import flixel.FlxObject;
import flixel.FlxSubState;
import flixel.math.FlxPoint;

import states.StoryMenuState;
import states.FreeplayState;

class GameOverSubstate extends MusicBeatSubstate
{
	public var boyfriend:Character;
	var camFollow:FlxObject;

	var stagePostfix:String = "";

	public static var characterName:String = 'bf-dead';
	public static var deathSoundName:String = 'fnf_loss_sfx';
	public static var loopSoundName:String = 'gameOver';
	public static var endSoundName:String = 'gameOverEnd';
	public static var deathDelay:Float = 0;

	public var _vslice_mustNotExit:Bool = false;
	public var _vslice_hasPlayedDeathQuote:Bool = false;
	public var _vslice_isEnding:Bool = false;

	public static var instance:GameOverSubstate;
	public function new(?playStateBoyfriend:Character = null)
	{
		if(playStateBoyfriend != null && playStateBoyfriend.curCharacter == characterName) //Avoids spawning a second boyfriend cuz animate atlas is laggy
		{
			this.boyfriend = playStateBoyfriend;
		}
		super();
	}

	public static function resetVariables() {
		characterName = 'bf-dead';
		deathSoundName = 'fnf_loss_sfx';
		loopSoundName = 'gameOver';
		endSoundName = 'gameOverEnd';
		deathDelay = 0;
		#if HSCRIPT_ALLOWED
		psychlua.HScript._vslice_gameOverBlueballed = false;
		#end

		var _song = PlayState.SONG;
		if(_song != null)
		{
			if(_song.gameOverChar != null && _song.gameOverChar.trim().length > 0) characterName = _song.gameOverChar;
			if(_song.gameOverSound != null && _song.gameOverSound.trim().length > 0) deathSoundName = _song.gameOverSound;
			if(_song.gameOverLoop != null && _song.gameOverLoop.trim().length > 0) loopSoundName = _song.gameOverLoop;
			if(_song.gameOverEnd != null && _song.gameOverEnd.trim().length > 0) endSoundName = _song.gameOverEnd;
		}
	}

	var charX:Float = 0;
	var charY:Float = 0;

	var overlay:FlxSprite;
	var overlayConfirmOffsets:FlxPoint = FlxPoint.get();
	var _notesOnlyMode:Bool = false;
	var _notesOnlyCam:FlxCamera = null;
	override function create()
	{
		if (online.OnlineManager.isInMatch() || (PlayState.instance != null && PlayState.instance.isOnlineMatch()))
		{
			if (PlayState.instance != null)
			{
				PlayState.instance.isDead = false;
				if (PlayState.instance.health < 0.2) PlayState.instance.health = 0.2;
			}
			close();
			return;
		}
		instance = this;

		Conductor.songPosition = 0;

		_notesOnlyMode = (PlayState.instance != null && PlayState.instance.isNotesOnlyMode());
		if (_notesOnlyMode)
		{
			if (PlayState.instance != null && PlayState.instance.camHUD != null)
				PlayState.instance.camHUD.visible = false;
			if (FlxG.camera != null)
			{
				FlxG.camera.bgColor = FlxColor.BLACK;
				FlxG.camera.visible = true;
				FlxG.camera.scroll.set();
				FlxG.camera.target = null;
			}
			_notesOnlyCam = new FlxCamera(0, 0, FlxG.width, FlxG.height);
			_notesOnlyCam.bgColor = FlxColor.BLACK;
			FlxG.cameras.add(_notesOnlyCam, false);
			cameras = [_notesOnlyCam];

			var deathSfx = Paths.sound('fnf_loss_sfx');
			if (deathSfx != null) FlxG.sound.play(deathSfx, 0.75);

			var es:Bool = (ClientPrefs.data != null && ClientPrefs.data.language != null && ClientPrefs.data.language.toLowerCase().startsWith('es'));
			var failTxt = new FlxText(0, FlxG.height * 0.40, FlxG.width, es ? 'FALLASTE' : 'FAILED', 46);
			failTxt.setFormat(Paths.font('vcr.ttf'), 46, 0xFFEF4444, CENTER);
			failTxt.scrollFactor.set();
			failTxt.cameras = [_notesOnlyCam];
			add(failTxt);

			var hintStr:String = #if mobile
				(es ? 'TOCA PARA REINTENTAR   •   ATRAS PARA SALIR' : 'TAP TO RETRY   •   BACK TO EXIT')
			#else
				(es ? 'ENTER: REINTENTAR   •   ESC: SALIR' : 'ENTER: RETRY   •   ESC: EXIT')
			#end;
			var hintTxt = new FlxText(0, FlxG.height * 0.54, FlxG.width, hintStr, 18);
			hintTxt.setFormat(Paths.font('vcr.ttf'), 18, 0xFFCBD5E1, CENTER);
			hintTxt.scrollFactor.set();
			hintTxt.cameras = [_notesOnlyCam];
			add(hintTxt);

			super.create();
			#if mobile
			if (touchPad != null)
			{
				touchPad.visible = false;
				touchPad.active = false;
			}
			#end
			return;
		}

		var _initBfScreenPos:FlxPoint = (PlayState.instance != null && PlayState.instance.boyfriend != null)
			? PlayState.instance.boyfriend.getScreenPosition() : null;
		var _initGfScreenPos:FlxPoint = (PlayState.instance != null && PlayState.instance.gf != null)
			? PlayState.instance.gf.getScreenPosition() : null;

		if (boyfriend == null && PlayState.instance != null && PlayState.instance.boyfriend != null)
		{
			if ((deathSoundName == 'fnf_loss_sfx-sawblade' && PlayState.instance.boyfriend.hasAnimation('firstDeath-saw'))
				|| PlayState.instance.boyfriend.hasAnimation('firstDeath'))
			{
				characterName = PlayState.instance.boyfriend.curCharacter;
			}
			else if (characterName == 'bf-dead')
			{
				// auto-resolve pico death character & audio when a chart leaves gameOverChar unset
				var bfIdLow:String = (PlayState.instance.boyfriend.curCharacter != null)
					? PlayState.instance.boyfriend.curCharacter.trim().toLowerCase() : '';
				var isPicoPlayer = (bfIdLow == 'pico' || bfIdLow.startsWith('pico-') || bfIdLow.startsWith('pico_')
					|| bfIdLow.endsWith('-pico') || bfIdLow.endsWith('_pico'));
				if (isPicoPlayer)
				{
					characterName = 'pico-dead';
					if (deathSoundName == 'fnf_loss_sfx') deathSoundName = 'fnf_loss_sfx-pico';
					if (loopSoundName == 'gameOver') loopSoundName = 'gameOver-pico';
					if (endSoundName == 'gameOverEnd') endSoundName = 'gameOverEnd-pico';
				}
			}
		}

		var _origBfCharName:String = (PlayState.instance != null && PlayState.instance.boyfriend != null) ? PlayState.instance.boyfriend.curCharacter : null;
		var _usedVSliceSparrowDeath = false;
		var _vsliceDeathCamOff:Array<Float> = null;
		var _vsliceDeathZoomMult = 1.0;
		if(boyfriend == null)
		{
			var spawnX:Float = (_initBfScreenPos != null) ? _initBfScreenPos.x : 0;
			var spawnY:Float = (_initBfScreenPos != null) ? _initBfScreenPos.y : 0;
			var psBf = (PlayState.instance != null) ? PlayState.instance.boyfriend : null;
			if (psBf != null && psBf.isVSliceChar && !psBf.hasAnimation('firstDeath'))
			{
				var spDeathData:Dynamic = backend.VSliceModCompat.buildSparrowDeathCharacterData(psBf.curCharacter);
				if (spDeathData != null)
				{
					try
					{
						var customDeath = new Character(spawnX, spawnY, 'bf-dead', true);
						customDeath.curCharacter = psBf.curCharacter;
						customDeath.isVSliceChar = false;
						customDeath.loadCharacterFile(spDeathData);
						if (customDeath.hasAnimation('firstDeath'))
						{
							boyfriend = customDeath;
							characterName = psBf.curCharacter;
							_usedVSliceSparrowDeath = true;
							_vsliceDeathCamOff = cast spDeathData.camera_position;
							var rawCD = backend.VSliceModCompat.getRawCharacterData(psBf.curCharacter);
							if (rawCD != null && rawCD.death != null && rawCD.death.cameraZoom != null)
							{
								var cdz:Float = Std.parseFloat(Std.string(rawCD.death.cameraZoom));
								if (!Math.isNaN(cdz) && cdz > 0.1) _vsliceDeathZoomMult = cdz;
							}
						}
						else
							customDeath.destroy();
					}
					catch (_:Dynamic) {}
				}
			}
			if (boyfriend == null)
			{
				try
				{
					boyfriend = new Character(spawnX, spawnY, characterName, true);
				}
				catch (_:Dynamic)
				{
					try boyfriend = new Character(spawnX, spawnY, 'bf-dead', true)
					catch (__:Dynamic) boyfriend = PlayState.instance.boyfriend;
				}
			}
			if (boyfriend != null && psBf != null && boyfriend != psBf)
			{
				if (boyfriend.isVSliceChar && psBf.scale.x > 0 && Math.abs(psBf.scale.x - boyfriend.scale.x) > 0.0001)
					boyfriend.applyVSliceStageScale(psBf.scale.x);
				if (!_usedVSliceSparrowDeath && boyfriend.isVSliceChar == psBf.isVSliceChar)
				{
					boyfriend.x += boyfriend.positionArray[0] - psBf.positionArray[0];
					boyfriend.y += boyfriend.positionArray[1] - psBf.positionArray[1];
				}
				else if (_usedVSliceSparrowDeath || (psBf.isVSliceChar && !boyfriend.isVSliceChar))
				{
					// Cross-format death sprite (e.g. V-Slice multianimateatlas -> Sparrow death/bf-dead):
					// align firstDeath's visual bottom-center feet directly to PlayState BF's actual visual feet.
					var psVisCx = spawnX + psBf.width * 0.5;
					var psVisBot:Float = spawnY + psBf.height;
					#if flxanimate
					if (psBf.isAnimateAtlas && psBf.atlas != null)
					{
						var actB = psBf.getActiveVSliceAtlasBounds();
						if (actB != null && (actB.width > 0 || actB.height > 0))
						{
							psBf.copyAtlasValuesTo(psBf.atlas);
							var psOffX:Float = psBf.atlas.offset.x;
							var psOffY:Float = psBf.atlas.offset.y;
							var rawCx = actB.x + actB.width * 0.5;
							var aCx:Float = (psBf.flipX && psBf.atlas.fixedFlipWidth > 0) ? (psBf.atlas.fixedFlipWidth - rawCx) : rawCx;
							psVisCx = spawnX - psOffX + aCx * Math.abs(psBf.scale.x);
							psVisBot = spawnY - psOffY + (actB.y + actB.height) * Math.abs(psBf.scale.y);
						}
					}
					#end
					boyfriend.playAnim('firstDeath', true);
					if (boyfriend.frame != null && boyfriend.frame.frame != null && boyfriend.frame.frame.width > 0)
					{
						var dSx = Math.abs(boyfriend.scale.x);
						var dSy = Math.abs(boyfriend.scale.y);
						var dCx:Float = boyfriend.x - boyfriend.offset.x + (boyfriend.frame.offset.x + boyfriend.frame.frame.width * 0.5) * dSx;
						var dBot:Float = boyfriend.y - boyfriend.offset.y + (boyfriend.frame.offset.y + boyfriend.frame.frame.height) * dSy;
						boyfriend.x += (psVisCx - dCx);
						boyfriend.y += (psVisBot - dBot);
					}
				}
				else if (characterName == 'pico-dead')
				{
					// cross-format fallback (e.g. V-Slice pico-dark
					boyfriend.x += 15;
					boyfriend.y += 35;
				}
			}
		}
		if (boyfriend != null)
		{
			boyfriend.skipDance = true;
			add(boyfriend);
		}

		var deathSfx = Paths.returnSound('sounds/' + deathSoundName, null, true, false);
		if (deathSfx == null && deathSoundName.endsWith('-pico'))
			deathSfx = Paths.returnSound('sounds/' + deathSoundName, 'weekend1', true, false);
		if (deathSfx == null && backend.VSliceModCompat.isActive())
			deathSfx = backend.VSliceModCompat.VSlicePaths.sound(deathSoundName);
		if (deathSfx == null && PlayState.instance != null && PlayState.instance.isCNESession())
			deathSfx = backend.CNECompact.CneAssets.getSound(backend.CNECompact.CnePaths.sound(deathSoundName));
		if (deathSfx == null) deathSfx = Paths.sound('fnf_loss_sfx');
		if (deathSfx != null) FlxG.sound.play(deathSfx);
		FlxG.camera.scroll.set();
		FlxG.camera.target = null;

		var isSawDeath = (deathSoundName == 'fnf_loss_sfx-sawblade' || loopSoundName == 'gameOver-sawblade');
		if (!isSawDeath && boyfriend != null && !boyfriend.hasAnimation('firstDeath') && characterName != 'bf-dead')
		{
			// check standard game over never leaves the character frozen in idle when only saw death animations exist on curCharacter
			var prevX = boyfriend.x;
			var prevY = boyfriend.y;
			try
			{
				var fallbackBf = new Character(PlayState.instance != null && PlayState.instance.boyfriend != null ? PlayState.instance.boyfriend.getScreenPosition().x : prevX,
					PlayState.instance != null && PlayState.instance.boyfriend != null ? PlayState.instance.boyfriend.getScreenPosition().y : prevY, 'bf-dead', true);
				if (fallbackBf.hasAnimation('firstDeath'))
				{
					remove(boyfriend);
					boyfriend.destroy();
					boyfriend = fallbackBf;
					boyfriend.skipDance = true;
					if (PlayState.instance != null && PlayState.instance.boyfriend != null)
					{
						if (boyfriend.isVSliceChar && PlayState.instance.boyfriend.scale.x > 0 && Math.abs(PlayState.instance.boyfriend.scale.x - boyfriend.scale.x) > 0.0001)
							boyfriend.applyVSliceStageScale(PlayState.instance.boyfriend.scale.x);
						boyfriend.x += boyfriend.positionArray[0] - PlayState.instance.boyfriend.positionArray[0];
						boyfriend.y += boyfriend.positionArray[1] - PlayState.instance.boyfriend.positionArray[1];
					}
					characterName = 'bf-dead';
					add(boyfriend);
				}
				else
					fallbackBf.destroy();
			}
			catch (_:Dynamic) {}
		}
		if (boyfriend != null)
		{
			if (isSawDeath && boyfriend.hasAnimation('firstDeath-saw'))
			{
				if (boyfriend.vsliceScript != null)
					try { boyfriend.vsliceScript.call('setSuffix', ['-saw']); } catch (_:Dynamic) {}
				boyfriend.playAnim('firstDeath-saw', true);
			}
			else
				boyfriend.playAnim('firstDeath');
		}

		camFollow = new FlxObject(0, 0, 1, 1);
		if (boyfriend != null)
		{
			var camOffX:Float = (_usedVSliceSparrowDeath && _vsliceDeathCamOff != null && _vsliceDeathCamOff.length >= 2) ? _vsliceDeathCamOff[0] : boyfriend.cameraPosition[0];
			var camOffY:Float = (_usedVSliceSparrowDeath && _vsliceDeathCamOff != null && _vsliceDeathCamOff.length >= 2) ? _vsliceDeathCamOff[1] : boyfriend.cameraPosition[1];
			if (boyfriend.isVSliceChar)
			{
				var rawChar = backend.VSliceModCompat.getRawCharacterData(characterName);
				if (rawChar != null && rawChar.death != null && rawChar.death.cameraOffsets != null && rawChar.death.cameraOffsets.length >= 2)
				{
					camOffX = rawChar.death.cameraOffsets[0];
					camOffY = rawChar.death.cameraOffsets[1];
				}
			}
			var mid:FlxPoint = null;
			#if flxanimate
			if (boyfriend.isAnimateAtlas || boyfriend.activeSecondaryAtlas != null)
			{
				var atlasTarget = (boyfriend.activeSecondaryAtlas != null) ? boyfriend.activeSecondaryAtlas : boyfriend.atlas;
				if (atlasTarget != null)
				{
					boyfriend.copyAtlasValuesTo(atlasTarget);
					var b = atlasTarget.computeAnimateBounds();
					if (b != null && b.width > 0 && b.height > 0)
					{
						mid = FlxPoint.get(
							boyfriend.x - atlasTarget.offset.x + (b.x + b.width * 0.5) * Math.abs(boyfriend.scale.x),
							boyfriend.y - atlasTarget.offset.y + (b.y + b.height * 0.5) * Math.abs(boyfriend.scale.y)
						);
						b.put();
					}
					else if (b != null) b.put();
				}
			}
			#end
			if (mid == null)
				mid = (boyfriend.isAnimateAtlas || boyfriend.isVSliceChar) ? boyfriend.getMidpoint() : boyfriend.getGraphicMidpoint();
			camFollow.setPosition(mid.x + camOffX, mid.y + camOffY);
			if (boyfriend.isAnimateAtlas || boyfriend.isVSliceChar) mid.put();
		}
		if (isSawDeath)
		{
			camFollow.x += 71;
			camFollow.y += -50;
		}
		FlxG.camera.focusOn(new FlxPoint(FlxG.camera.scroll.x + (FlxG.camera.width / 2), FlxG.camera.scroll.y + (FlxG.camera.height / 2)));
		var followRate:Float = (characterName == 'pico-dead' || (boyfriend != null && boyfriend.isVSliceChar)) ? 0.02 : 0.01;
		FlxG.camera.follow(camFollow, LOCKON, followRate);
		add(camFollow);

		// settle camera zoom toward stage death zoom (matching official funkin GameOverSubState)
		if (PlayState.instance != null && FlxG.camera != null)
		{
			var deathZoomMult:Float = _usedVSliceSparrowDeath ? _vsliceDeathZoomMult : 1.0;
			if (boyfriend != null && boyfriend.isVSliceChar)
			{
				var rawCharZ = backend.VSliceModCompat.getRawCharacterData(characterName);
				if (rawCharZ != null && rawCharZ.death != null && rawCharZ.death.cameraZoom != null)
				{
					var dz:Float = Std.parseFloat(Std.string(rawCharZ.death.cameraZoom));
					if (!Math.isNaN(dz) && dz > 0.1) deathZoomMult = dz;
				}
			}
			var targetDeathZoom:Float = PlayState.instance.defaultCamZoom * deathZoomMult;
			if (Math.isFinite(targetDeathZoom) && targetDeathZoom > 0.1 && Math.abs(FlxG.camera.zoom - targetDeathZoom) > 0.005)
				FlxTween.tween(FlxG.camera, {zoom: targetDeathZoom}, 0.5, {ease: flixel.tweens.FlxEase.quadOut});
		}
		
		PlayState.instance.setOnScripts('inGameOver', true);
		PlayState.instance.callOnScripts('onGameOverStart', []);
		if (!isSawDeath)
		{
			var loopMusic = Paths.returnSound('music/' + loopSoundName, null, true, false);
			if (loopMusic == null && loopSoundName.endsWith('-pico'))
				loopMusic = Paths.returnSound('music/' + loopSoundName, 'weekend1', true, false);
			if (loopMusic == null && backend.VSliceModCompat.isActive())
				loopMusic = backend.VSliceModCompat.VSlicePaths.music(loopSoundName);
			if (loopMusic == null && PlayState.instance != null && PlayState.instance.isCNESession())
				loopMusic = backend.CNECompact.CneAssets.getSound(backend.CNECompact.CnePaths.music(loopSoundName));
			if (loopMusic == null) loopMusic = Paths.music('gameOver');
			if (loopMusic != null)
				FlxG.sound.music.loadEmbedded(loopMusic, true);
		}
		else
		{
			_vslice_mustNotExit = true;
			if (FlxG.sound.music != null) FlxG.sound.music.stop();
		}

		if(characterName == 'pico-dead')
		{
			var retryFrames = Paths.getSparrowAtlas('Pico_Death_Retry');
			if (retryFrames == null) retryFrames = Paths.getSparrowAtlas('Pico_Death_Retry', 'weekend1');
			if (retryFrames != null)
			{
				overlay = new FlxSprite(boyfriend.x + 205, boyfriend.y - 80);
				overlay.frames = retryFrames;
				overlay.animation.addByPrefix('deathLoop', 'Retry Text Loop', 24, true);
				overlay.animation.addByPrefix('deathConfirm', 'Retry Text Confirm', 24, false);
				overlay.antialiasing = ClientPrefs.data.antialiasing;
				overlayConfirmOffsets.set(250, 200);
				overlay.visible = false;
				add(overlay);
			}

			boyfriend.animation.callback = function(name:String, frameNumber:Int, frameIndex:Int)
			{
				switch(name)
				{
					case 'firstDeath':
						if(frameNumber >= 36 - 1)
						{
							if (overlay != null && overlay.animation.exists('deathLoop'))
							{
								overlay.visible = true;
								overlay.animation.play('deathLoop');
							}
							boyfriend.animation.callback = null;
						}
					default:
						boyfriend.animation.callback = null;
				}
			}

			var gfChar = (PlayState.instance != null) ? PlayState.instance.gf : null;
			var gfIdLow:String = (gfChar != null && gfChar.curCharacter != null) ? gfChar.curCharacter.trim().toLowerCase() : '';
			var isNeneGf = (gfIdLow == 'nene' || ((gfIdLow.startsWith('nene-') || gfIdLow.startsWith('nene_')) && gfIdLow != 'nene-pixel'));
			if (isNeneGf)
			{
				var knifeFrames = Paths.getSparrowAtlas('NeneKnifeToss');
				if (knifeFrames == null) knifeFrames = Paths.getSparrowAtlas('NeneKnifeToss', 'weekend1');
				if (knifeFrames != null)
				{
					var knifeX:Float = boyfriend.x - 450;
					var knifeY:Float = boyfriend.y - 250;
					var gfSx:Float = Math.abs(gfChar.scale != null ? gfChar.scale.x : 1.0);
					var gfSy:Float = Math.abs(gfChar.scale != null ? gfChar.scale.y : 1.0);
					if (_initGfScreenPos != null)
					{
						if (gfChar.isVSliceChar && gfChar.isAnimateAtlas)
						{
							// Official Funkin pico-playable.hxc: (gf.originalPosition.x + 120, gf.originalPosition.y)
							knifeX = _initGfScreenPos.x + 120.0 * gfSx;
							knifeY = _initGfScreenPos.y;
						}
						else
						{
							// base-game Psych Sparrow nene (461x476, frameX=-97, frameY=-7) aligned to official funkin knife toss
							knifeX = _initGfScreenPos.x + 108.0 * gfSx;
							knifeY = _initGfScreenPos.y + 20.0 * gfSy;
						}
					}
					var neneKnife = new FlxSprite(knifeX, knifeY);
					neneKnife.frames = knifeFrames;
					neneKnife.animation.addByPrefix('anim', 'knife toss', 24, false);
					if (Math.abs(gfSx - 1.0) > 0.001 || Math.abs(gfSy - 1.0) > 0.001)
					{
						neneKnife.scale.set(gfSx, gfSy);
						neneKnife.updateHitbox();
					}
					neneKnife.antialiasing = ClientPrefs.data.antialiasing;
					neneKnife.animation.finishCallback = function(_)
					{
						remove(neneKnife);
						neneKnife.destroy();
					}
					insert(0, neneKnife);
					neneKnife.animation.play('anim', true);
				}
			}
		}
		if (_initBfScreenPos != null) _initBfScreenPos.put();
		if (_initGfScreenPos != null) _initGfScreenPos.put();

		super.create();
		FlxG.camera.visible = true;
		#if mobile
		if (touchPad != null)
		{
			touchPad.visible = false;
			touchPad.active = false;
		}
		#end
	}

	var _inputGraceTimer:Float = 0.25;
	var _requireTouchRelease:Bool = true;
	override function update(elapsed:Float)
	{
		super.update(elapsed);

		PlayState.instance.callOnScripts('onUpdate', [elapsed]);

		var justPlayedLoop = false;
		if (boyfriend != null && !boyfriend.isAnimationNull() && (boyfriend.getAnimationName() == 'firstDeath' || boyfriend.getAnimationName() == 'firstDeath-saw') && boyfriend.isAnimationFinished())
		{
			var loopAnim = (deathSoundName == 'fnf_loss_sfx-sawblade' && boyfriend.hasAnimation('deathLoop-saw')) ? 'deathLoop-saw' : 'deathLoop';
			boyfriend.playAnim(loopAnim);
			if(overlay != null && overlay.animation.exists('deathLoop'))
			{
				overlay.visible = true;
				overlay.animation.play('deathLoop');
			}
			justPlayedLoop = true;
		}

		if (_inputGraceTimer > 0)
			_inputGraceTimer = Math.max(0, _inputGraceTimer - elapsed);

		var anyHeld = false;
		#if FLX_TOUCH
		for (touch in FlxG.touches.list)
		{
			if (touch != null && touch.pressed)
			{
				anyHeld = true;
				break;
			}
		}
		#end
		if (FlxG.mouse.pressed)
			anyHeld = true;
		if (!anyHeld)
			_requireTouchRelease = false;

		var screenTapped = false;
		if (!_requireTouchRelease && _inputGraceTimer <= 0)
		{
			#if FLX_TOUCH
			for (touch in FlxG.touches.list)
			{
				if (touch != null && touch.justPressed)
				{
					screenTapped = true;
					break;
				}
			}
			#end
			#if mobile
			if (!screenTapped && FlxG.mouse.justPressed)
				screenTapped = true;
			#end
		}

		var backPressed:Bool = controls.BACK #if android || FlxG.android.justReleased.BACK #end;

		if(!isEnding)
		{
			if (_inputGraceTimer <= 0 && backPressed)
			{
				exitToMenu();
			}
			else if (_inputGraceTimer <= 0 && (controls.ACCEPT || screenTapped))
			{
				endBullshit();
			}
			else if (justPlayedLoop)
			{
				switch(PlayState.SONG.stage)
				{
					case 'tank':
						coolStartDeath(0.2);
						
						var exclude:Array<Int> = [];
						//if(!ClientPrefs.cursing) exclude = [1, 3, 8, 13, 17, 21];
	
						FlxG.sound.play(Paths.sound('jeffGameover/jeffGameover-' + FlxG.random.int(1, 25, exclude)), 1, false, null, true, function() {
							if(!isEnding)
							{
								FlxG.sound.music.fadeIn(0.2, 1, 4);
							}
						});

					default:
						coolStartDeath();
				}
			}
			
			if (FlxG.sound.music != null && FlxG.sound.music.playing)
			{
				Conductor.songPosition = FlxG.sound.music.time;
			}
		}
		PlayState.instance.callOnScripts('onUpdatePost', [elapsed]);
	}

	var isEnding:Bool = false;
	function coolStartDeath(?volume:Float = 1)
	{
		if (deathSoundName == 'fnf_loss_sfx-sawblade' || loopSoundName == 'gameOver-sawblade')
			return;
		if (_vslice_mustNotExit)
			return;
		if (FlxG.sound.music != null)
		{
			FlxG.sound.music.play(true);
			FlxG.sound.music.volume = volume;
		}
	}

	public function vsliceStartDeathMusic(?startingVolume:Float = 1.0, ?force:Bool = false)
	{
		if (force == true || isEnding)
		{
			if (FlxG.sound.music != null) FlxG.sound.music.stop();
			var endMusic = Paths.returnSound('music/' + endSoundName, null, true, false);
			if (endMusic == null && endSoundName.endsWith('-pico'))
				endMusic = Paths.returnSound('music/' + endSoundName, 'weekend1', true, false);
			if (endMusic == null && backend.VSliceModCompat.isActive())
				endMusic = backend.VSliceModCompat.VSlicePaths.music(endSoundName);
			if (endMusic == null && PlayState.instance != null && PlayState.instance.isCNESession())
				endMusic = backend.CNECompact.CneAssets.getSound(backend.CNECompact.CnePaths.music(endSoundName));
			if (endMusic == null) endMusic = Paths.music('gameOverEnd');
			if (endMusic != null) FlxG.sound.play(endMusic, startingVolume != null ? startingVolume : 1.0);
			return;
		}
		coolStartDeath(startingVolume != null ? startingVolume : 1.0);
	}

	function endBullshit()
	{
		if (!isEnding)
		{
			isEnding = true;
			if (_notesOnlyMode)
			{
				if (FlxG.sound.music != null) FlxG.sound.music.stop();
				var endMusic = Paths.music('gameOverEnd');
				if (endMusic != null) FlxG.sound.play(endMusic, 0.7);
				var targetCam = (_notesOnlyCam != null) ? _notesOnlyCam : FlxG.camera;
				targetCam.fade(FlxColor.BLACK, 0.35, false, function()
				{
					if (PlayState.instance != null && @:privateAccess PlayState.instance._isWatchingReplay && online.competitive.CompetitiveReplay.activeReplayData != null)
						online.competitive.CompetitiveReplay.pendingPlayMode = true;
					flixel.addons.transition.FlxTransitionableState.skipNextTransIn = true;
					MusicBeatState.resetState();
				});
				return;
			}
			var confirmAnim = (deathSoundName == 'fnf_loss_sfx-sawblade' && boyfriend.hasAnimation('deathConfirm-saw')) ? 'deathConfirm-saw' : 'deathConfirm';
			var fallbackLoop = (deathSoundName == 'fnf_loss_sfx-sawblade' && boyfriend.hasAnimation('deathLoop-saw')) ? 'deathLoop-saw' : 'deathLoop';
			if(boyfriend.hasAnimation(confirmAnim))
				boyfriend.playAnim(confirmAnim, true);
			else if(boyfriend.hasAnimation(fallbackLoop))
				boyfriend.playAnim(fallbackLoop, true);

			if(overlay != null && overlay.animation.exists('deathConfirm'))
			{
				overlay.visible = true;
				overlay.animation.play('deathConfirm');
				overlay.offset.set(overlayConfirmOffsets.x, overlayConfirmOffsets.y);
			}
			FlxG.sound.music.stop();
			var endMusic = Paths.returnSound('music/' + endSoundName, null, true, false);
			if (endMusic == null && endSoundName.endsWith('-pico'))
				endMusic = Paths.returnSound('music/' + endSoundName, 'weekend1', true, false);
			if (endMusic == null && backend.VSliceModCompat.isActive())
				endMusic = backend.VSliceModCompat.VSlicePaths.music(endSoundName);
			if (endMusic == null && PlayState.instance != null && PlayState.instance.isCNESession())
				endMusic = backend.CNECompact.CneAssets.getSound(backend.CNECompact.CnePaths.music(endSoundName));
			if (endMusic == null) endMusic = Paths.music('gameOverEnd');
			if (endMusic != null) FlxG.sound.play(endMusic);
			new FlxTimer().start(0.7, function(tmr:FlxTimer)
			{
				FlxG.camera.fade(FlxColor.BLACK, 2, false, function()
				{
					if (PlayState.instance != null && @:privateAccess PlayState.instance._isWatchingReplay && online.competitive.CompetitiveReplay.activeReplayData != null)
						online.competitive.CompetitiveReplay.pendingPlayMode = true;
					flixel.addons.transition.FlxTransitionableState.skipNextTransIn = true;
					MusicBeatState.resetState();
				});
			});
			PlayState.instance.callOnScripts('onGameOverConfirm', [true]);
		}
	}

	function exitToMenu()
	{
		if (isEnding) return;
		isEnding = true;
		#if DISCORD_ALLOWED DiscordClient.resetClientID(); #end
		FlxG.camera.visible = false;
		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		PlayState.deathCounter = 0;
		PlayState.seenCutscene = false;
		PlayState.chartingMode = false;
		if (PlayState.instance != null && @:privateAccess PlayState.instance._isWatchingReplay)
		{
			online.competitive.CompetitiveReplay.pendingPlayMode = false;
			online.competitive.CompetitiveReplay.activePlayer = null;
			online.competitive.CompetitiveReplay.activeReplayData = null;
		}

		if (backend.modchart.ModchartRuntime.pendingPlaytestReturnToEditor && PlayState.instance != null)
		{
			PlayState.deathCounter = 0;
			PlayState.seenCutscene = false;
			PlayState.instance.openModchartEditor();
			return;
		}
		if (PlayState.instance != null)
			PlayState.instance.callOnScripts('onGameOverConfirm', [false]);

		var hubRetState:flixel.FlxState = null;
		if (PlayState.instance != null && @:privateAccess PlayState.instance._isWatchingReplay)
		{
			online.competitive.CompetitiveReplay.pendingPlayMode = false;
			online.competitive.CompetitiveReplay.activePlayer = null;
			online.competitive.CompetitiveReplay.activeReplayData = null;
			if (!PlayState.isStoryMode)
				hubRetState = online.states.OnlineHubState.consumeReplayReturnState();
		}

		if (PlayState.instance != null && PlayState.instance.isVSliceSession()
			&& substates.StickerTransitionSubState.tryStartTransition(this, function():flixel.FlxState {
			Mods.loadTopMod();
			Paths.playMenuMusic();
			if (hubRetState != null) return hubRetState;
			return PlayState.isStoryMode ? cast new StoryMenuState() : cast new FreeplayState();
		}))
		{
			FlxG.camera.visible = true;
			return;
		}

		Mods.loadTopMod();
		if (PlayState.instance != null && PlayState.instance.isCNESession())
			backend.CNECompact.clearPendingSong();
		if (hubRetState != null)
			MusicBeatState.switchState(hubRetState);
		else if (PlayState.isStoryMode)
			MusicBeatState.switchState(new StoryMenuState());
		else
			MusicBeatState.switchState(new FreeplayState());

		Paths.playMenuMusic();
	}

	public function vsliceGoBack()
	{
		exitToMenu();
	}

	public function vsliceRestartFromSawDeath()
	{
		if (PlayState.instance != null && @:privateAccess PlayState.instance._isWatchingReplay && online.competitive.CompetitiveReplay.activeReplayData != null)
			online.competitive.CompetitiveReplay.pendingPlayMode = true;
		if (FlxG.sound.music != null) FlxG.sound.music.stop();
		flixel.addons.transition.FlxTransitionableState.skipNextTransIn = true;
		MusicBeatState.resetState();
	}

	override function destroy()
	{
		if (_notesOnlyCam != null)
		{
			if (FlxG.cameras.list.contains(_notesOnlyCam)) FlxG.cameras.remove(_notesOnlyCam, true);
			else _notesOnlyCam.destroy();
			_notesOnlyCam = null;
		}
		instance = null;
		super.destroy();
	}
}
