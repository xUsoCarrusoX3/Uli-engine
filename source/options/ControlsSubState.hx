package options;

import backend.InputFormatter;
import flixel.addons.display.FlxBackdrop;
import flixel.addons.display.FlxGridOverlay;
import objects.AttachedSprite;

import flixel.input.keyboard.FlxKey;
import flixel.input.gamepad.FlxGamepad;
import flixel.input.gamepad.FlxGamepadInputID;
import flixel.input.gamepad.FlxGamepadManager;

class ControlsSubState extends MusicBeatSubstate
{
	var curSelected:Int = 0;
	var curAlt:Bool = false;

	//Show on gamepad - Display name - Save file key - Rebind display name
	var options:Array<Dynamic> = [
		[true, 'NOTES'],
		[true, 'Left', 'note_left', 'Note Left'],
		[true, 'Down', 'note_down', 'Note Down'],
		[true, 'Up', 'note_up', 'Note Up'],
		[true, 'Right', 'note_right', 'Note Right'],
		[true],
		[true, '5 KEYS (MANIA 4)'],
		[true, 'Key 1 (L)', '4_key_0', '5K Key 1'],
		[true, 'Key 2 (D)', '4_key_1', '5K Key 2'],
		[true, 'Key 3 (C)', '4_key_2', '5K Key 3'],
		[true, 'Key 4 (U)', '4_key_3', '5K Key 4'],
		[true, 'Key 5 (R)', '4_key_4', '5K Key 5'],
		[true],
		[true, '6 KEYS (MANIA 5)'],
		[true, 'Key 1 (L1)', '5_key_0', '6K Key 1'],
		[true, 'Key 2 (U)', '5_key_1', '6K Key 2'],
		[true, 'Key 3 (R1)', '5_key_2', '6K Key 3'],
		[true, 'Key 4 (L2)', '5_key_3', '6K Key 4'],
		[true, 'Key 5 (D)', '5_key_4', '6K Key 5'],
		[true, 'Key 6 (R2)', '5_key_5', '6K Key 6'],
		[true],
		[true, '7 KEYS (MANIA 6)'],
		[true, 'Key 1 (L1)', '6_key_0', '7K Key 1'],
		[true, 'Key 2 (U)', '6_key_1', '7K Key 2'],
		[true, 'Key 3 (R1)', '6_key_2', '7K Key 3'],
		[true, 'Key 4 (C)', '6_key_3', '7K Key 4'],
		[true, 'Key 5 (L2)', '6_key_4', '7K Key 5'],
		[true, 'Key 6 (D)', '6_key_5', '7K Key 6'],
		[true, 'Key 7 (R2)', '6_key_6', '7K Key 7'],
		[true],
		[true, '8 KEYS (MANIA 7)'],
		[true, 'Key 1 (L1)', '7_key_0', '8K Key 1'],
		[true, 'Key 2 (D1)', '7_key_1', '8K Key 2'],
		[true, 'Key 3 (U1)', '7_key_2', '8K Key 3'],
		[true, 'Key 4 (R1)', '7_key_3', '8K Key 4'],
		[true, 'Key 5 (L2)', '7_key_4', '8K Key 5'],
		[true, 'Key 6 (D2)', '7_key_5', '8K Key 6'],
		[true, 'Key 7 (U2)', '7_key_6', '8K Key 7'],
		[true, 'Key 8 (R2)', '7_key_7', '8K Key 8'],
		[true],
		[true, '9 KEYS (MANIA 8)'],
		[true, 'Key 1 (L1)', '8_key_0', '9K Key 1'],
		[true, 'Key 2 (D1)', '8_key_1', '9K Key 2'],
		[true, 'Key 3 (U1)', '8_key_2', '9K Key 3'],
		[true, 'Key 4 (R1)', '8_key_3', '9K Key 4'],
		[true, 'Key 5 (C)', '8_key_4', '9K Key 5'],
		[true, 'Key 6 (L2)', '8_key_5', '9K Key 6'],
		[true, 'Key 7 (D2)', '8_key_6', '9K Key 7'],
		[true, 'Key 8 (U2)', '8_key_7', '9K Key 8'],
		[true, 'Key 9 (R2)', '8_key_8', '9K Key 9'],
		[true],
		[true, 'UI'],
		[true, 'Left', 'ui_left', 'UI Left'],
		[true, 'Down', 'ui_down', 'UI Down'],
		[true, 'Up', 'ui_up', 'UI Up'],
		[true, 'Right', 'ui_right', 'UI Right'],
		[true],
		[true, 'Reset', 'reset', 'Reset'],
		[true, 'Accept', 'accept', 'Accept'],
		[true, 'Back', 'back', 'Back'],
		[true, 'Pause', 'pause', 'Pause'],
		[true, 'Online Chat', 'online_chat', 'Online Chat'],
		[true, 'Online Emotes', 'online_emote', 'Online Emotes'],
		[true],
		[true, 'EXTRA KEYS (MODS)'],
		[true, 'Extra Key 1', 'extra_key_1', 'Extra Key 1'],
		[true, 'Extra Key 2', 'extra_key_2', 'Extra Key 2'],
		[true, 'Extra Key 3', 'extra_key_3', 'Extra Key 3'],
		[true, 'Extra Key 4', 'extra_key_4', 'Extra Key 4'],
		[false],
		[false, 'VOLUME'],
		[false, 'Mute', 'volume_mute', 'Volume Mute'],
		[false, 'Up', 'volume_up', 'Volume Up'],
		[false, 'Down', 'volume_down', 'Volume Down'],
		[false],
		[false, 'DEBUG'],
		[false, 'Key 1', 'debug_1', 'Debug Key #1'],
		[false, 'Key 2', 'debug_2', 'Debug Key #2']
	];
	var curOptions:Array<Int>;
	var curOptionsValid:Array<Int>;
	static var defaultKey:String = 'Reset to Default Keys';

	var bg:FlxSprite;
	var grpDisplay:FlxTypedGroup<Alphabet>;
	var grpBlacks:FlxTypedGroup<AttachedSprite>;
	var grpOptions:FlxTypedGroup<Alphabet>;
	var grpBinds:FlxTypedGroup<Alphabet>;
	var selectSpr:AttachedSprite;

	var gamepadColor:FlxColor = 0xfffd7194;
	var keyboardColor:FlxColor = 0xff7192fd;
	var onKeyboardMode:Bool = true;
	
	var controllerSpr:FlxSprite;
	
	public function new()
	{
		super();

		#if DISCORD_ALLOWED
		DiscordClient.changePresence("Controls Menu", null);
		#end

		options.push([true]);
		options.push([true]);
		options.push([true, defaultKey]);

		bg = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.color = keyboardColor;
		bg.antialiasing = ClientPrefs.data.antialiasing;
		backend.WidescreenUtil.fitCoverBackground(bg);
		add(bg);

		var grid = new FlxBackdrop(FlxGridOverlay.createGrid(80, 80, 160, 160, true, 0x33FFFFFF, 0x0));
		grid.velocity.set(40, 40);
		grid.alpha = 0;
		FlxTween.tween(grid, {alpha: 1}, 0.5, {ease: FlxEase.quadOut});
		add(grid);

		grpDisplay = new FlxTypedGroup<Alphabet>();
		add(grpDisplay);
		grpOptions = new FlxTypedGroup<Alphabet>();
		add(grpOptions);
		grpBlacks = new FlxTypedGroup<AttachedSprite>();
		add(grpBlacks);
		selectSpr = new AttachedSprite();
		selectSpr.makeGraphic(250, 78, FlxColor.WHITE);
		selectSpr.copyAlpha = false;
		selectSpr.alpha = 0.75;
		add(selectSpr);
		grpBinds = new FlxTypedGroup<Alphabet>();
		add(grpBinds);

		controllerSpr = new FlxSprite(50, 40).loadGraphic(Paths.image('controllertype'), true, 82, 60);
		controllerSpr.antialiasing = ClientPrefs.data.antialiasing;
		controllerSpr.animation.add('keyboard', [0], 1, false);
		controllerSpr.animation.add('gamepad', [1], 1, false);
		add(controllerSpr);

		var text = new Alphabet(60, 90, 'CTRL', false);
		text.alignment = CENTERED;
		text.setScale(0.4);
		add(text);

		#if mobile
		mobileModeBtn = new mobile.TouchPillButton(160, 48, 170, 36, 'MODE: KEY', () -> if (!binding) swapMode());
		add(mobileModeBtn);

		mobileDefaultsBtn = new mobile.TouchPillButton(FlxG.width - 210, 20, 186, 36, 'RESET DEFAULTS', () -> if (!binding) resetToDefaults());
		add(mobileDefaultsBtn);
		#end

		createTexts();
		FlxG.stage.addEventListener(openfl.events.KeyboardEvent.KEY_DOWN, onRawKeyDown);
	}

	var _rawBoundKey:Int = -1;

	function onRawKeyDown(e:openfl.events.KeyboardEvent)
	{
		if (!binding || !onKeyboardMode) return;
		if (e.charCode == 43 || e.keyCode == 43 || e.keyCode == 187)
			_rawBoundKey = FlxKey.PLUS;
		else if (e.charCode == 45 || e.keyCode == 45 || e.keyCode == 189)
			_rawBoundKey = FlxKey.MINUS;
	}

	override function destroy()
	{
		try { FlxG.stage.removeEventListener(openfl.events.KeyboardEvent.KEY_DOWN, onRawKeyDown); } catch (_:Dynamic) {}
		super.destroy();
	}

	#if mobile
	var mobileModeBtn:mobile.TouchPillButton;
	var mobileDefaultsBtn:mobile.TouchPillButton;
	var mobileCancelBindBtn:mobile.TouchPillButton;
	var mobileClearBindBtn:mobile.TouchPillButton;
	var swipeActive:Bool = false;
	var swipeMoved:Bool = false;
	var swipeStartY:Float = 0;
	var swipeLastY:Float = 0;
	var swipeAccumY:Float = 0;
	#end

	var lastID:Int = 0;
	function createTexts()
	{
		curOptions = [];
		curOptionsValid = [];
		grpDisplay.forEachAlive(function(text:Alphabet) text.destroy());
		grpBlacks.forEachAlive(function(black:AttachedSprite) black.destroy());
		grpOptions.forEachAlive(function(text:Alphabet) text.destroy());
		grpBinds.forEachAlive(function(text:Alphabet) text.destroy());
		grpDisplay.clear();
		grpBlacks.clear();
		grpOptions.clear();
		grpBinds.clear();

		var myID = 0;
		for (i => option in options)
		{
			if(onKeyboardMode || option[0])
			{
				if(option.length > 1)
				{
					var isCentered = (option.length < 3);
					var isDefaultKey = (option[1] == defaultKey);
					var isDisplayKey = (isCentered && !isDefaultKey);

					var str:String = option[1];
					var keyStr:String = option[2];
					if(isDefaultKey) str = Language.getPhrase(str);
					var text = new Alphabet(475, 300, !isDisplayKey ? Language.getPhrase('key_$keyStr', str) : Language.getPhrase('keygroup_$str', str), !isDisplayKey);
					text.isMenuItem = true;
					text.changeX = false;
					text.distancePerItem.y = 60;
					text.targetY = myID;
					text.ID = myID;
					lastID = myID;

					if(!isDisplayKey)
					{
						text.alignment = RIGHT;
						grpOptions.add(text);
						curOptions.push(i);
						curOptionsValid.push(myID);
					}
					else grpDisplay.add(text);

					if(isCentered) addCenteredText(text, option, myID);
					else addKeyText(text, option, myID);

					text.snapToPosition();
					text.y += FlxG.height * 2;
				}
				myID++;
			}
		}
		updateText();
	}

	function addCenteredText(text:Alphabet, option:Array<Dynamic>, id:Int)
	{
		text.alignment = LEFT;
		text.screenCenter(X);
		text.y -= 55;
		text.startPosition.y -= 55;
	}
	function addKeyText(text:Alphabet, option:Array<Dynamic>, id:Int)
	{
		var keys:Array<Null<FlxKey>> = ClientPrefs.keyBinds.get(option[2]);
		if(keys == null && onKeyboardMode)
		{
			var defKeys = ClientPrefs.defaultKeys.get(option[2]);
			keys = (defKeys != null) ? defKeys.copy() : [NONE, NONE];
		}

		var gmpds:Array<Null<FlxGamepadInputID>> = ClientPrefs.gamepadBinds.get(option[2]);
		if(gmpds == null && !onKeyboardMode)
		{
			var defBtns = ClientPrefs.defaultButtons.get(option[2]);
			gmpds = (defBtns != null) ? defBtns.copy() : [NONE, NONE];
		}

		for (n in 0...2)
		{
			var key:String = null;
			if(onKeyboardMode)
				key = InputFormatter.getKeyName((keys != null && n < keys.length && keys[n] != null) ? keys[n] : NONE);
			else
				key = InputFormatter.getGamepadName((gmpds != null && n < gmpds.length && gmpds[n] != null) ? gmpds[n] : NONE);

			var attach = new Alphabet(560 + n * 300, 248, key, false);
			attach.isMenuItem = true;
			attach.changeX = false;
			attach.distancePerItem.y = 60;
			attach.targetY = text.targetY;
			attach.ID = Math.floor(grpBinds.length / 2);
			attach.snapToPosition();
			attach.y += FlxG.height * 2;
			grpBinds.add(attach);

			playstationCheck(attach);
			attach.scaleX = Math.min(1, 230 / attach.width);
			//attach.text = key;

			// spawn black bars at the right of the key name
			var black = new AttachedSprite();
			black.makeGraphic(250, 78, FlxColor.BLACK);
			black.alphaMult = 0.4;
			black.sprTracker = text;
			black.yAdd = -6;
			black.xAdd = 75 + n * 300;
			grpBlacks.add(black);
		}
	}

	function playstationCheck(alpha:Alphabet)
	{
		if(onKeyboardMode) return;

		var gamepad:FlxGamepad = FlxG.gamepads.firstActive;
		var model:FlxGamepadModel = gamepad != null ? gamepad.detectedModel : UNKNOWN;
		var letter = alpha.letters[0];
		if(model == PS4)
		{
			switch(alpha.text)
			{
				case '[', ']': //Square and Triangle respectively
					letter.image = 'alphabet_playstation';
					letter.updateHitbox();
					
					letter.offset.x += 4;
					letter.offset.y -= 5;
			}
		}
	}

	function updateBind(num:Int, text:String)
	{
		var bind:Alphabet = grpBinds.members[num];
		var attach = new Alphabet(350 + (num % 2) * 300, 248, text, false);
		attach.isMenuItem = true;
		attach.changeX = false;
		attach.distancePerItem.y = 60;
		attach.targetY = bind.targetY;
		attach.ID = bind.ID;
		attach.x = bind.x;
		attach.y = bind.y;
		
		playstationCheck(attach);
		attach.scaleX = Math.min(1, 230 / attach.width);
		//attach.text = text;

		bind.kill();
		grpBinds.remove(bind);
		grpBinds.insert(num, attach);
		bind.destroy();
	}

	var binding:Bool = false;
	var holdingEsc:Float = 0;
	var bindingBlack:FlxSprite;
	var bindingText:Alphabet;
	var bindingText2:Alphabet;

	var timeForMoving:Float = 0.1;
	override function update(elapsed:Float)
	{
		if(timeForMoving > 0) //Fix controller bug
		{
			timeForMoving = Math.max(0, timeForMoving - elapsed);
			super.update(elapsed);
			return;
		}

		if(!binding)
		{
			if(!Controls.isBackSuppressed() && (controls.BACK || FlxG.keys.justPressed.ESCAPE || FlxG.gamepads.anyJustPressed(B) #if android || FlxG.android.justReleased.BACK #end))
			{
				close();
				return;
			}
			if(FlxG.keys.justPressed.CONTROL || FlxG.gamepads.anyJustPressed(LEFT_SHOULDER) || FlxG.gamepads.anyJustPressed(RIGHT_SHOULDER)
				|| (FlxG.mouse.justPressed && FlxG.mouse.overlaps(controllerSpr))) swapMode();

			if(controls.UI_LEFT_P || controls.UI_RIGHT_P || FlxG.keys.justPressed.LEFT || FlxG.keys.justPressed.RIGHT
				|| FlxG.gamepads.anyJustPressed(DPAD_LEFT) || FlxG.gamepads.anyJustPressed(DPAD_RIGHT)
				|| FlxG.gamepads.anyJustPressed(LEFT_STICK_DIGITAL_LEFT) || FlxG.gamepads.anyJustPressed(LEFT_STICK_DIGITAL_RIGHT)) updateAlt(true);

			if(controls.UI_UP_P || FlxG.keys.justPressed.UP || FlxG.gamepads.anyJustPressed(DPAD_UP) || FlxG.gamepads.anyJustPressed(LEFT_STICK_DIGITAL_UP)) updateText(-1);
			else if(controls.UI_DOWN_P || FlxG.keys.justPressed.DOWN || FlxG.gamepads.anyJustPressed(DPAD_DOWN) || FlxG.gamepads.anyJustPressed(LEFT_STICK_DIGITAL_DOWN)) updateText(1);

			if(FlxG.mouse.wheel != 0)
				updateText(-FlxG.mouse.wheel);

			#if mobile
			var overMobilePill:Bool = (mobileModeBtn != null && mobileModeBtn.overlapsPointer())
				|| (mobileDefaultsBtn != null && mobileDefaultsBtn.overlapsPointer())
				|| FlxG.mouse.overlaps(controllerSpr);
			if (FlxG.mouse.justPressed && !overMobilePill)
			{
				swipeActive = !(controls.UI_UP || controls.UI_DOWN || controls.UI_LEFT || controls.UI_RIGHT || controls.ACCEPT || controls.BACK);
				swipeMoved = false;
				swipeStartY = FlxG.mouse.screenY;
				swipeLastY = FlxG.mouse.screenY;
				swipeAccumY = 0;
			}
			else if (FlxG.mouse.pressed && swipeActive)
			{
				var dy:Float = FlxG.mouse.screenY - swipeLastY;
				swipeLastY = FlxG.mouse.screenY;
				if (Math.abs(FlxG.mouse.screenY - swipeStartY) > 12) swipeMoved = true;
				swipeAccumY += dy;
				var stepPx:Float = 55;
				while (swipeAccumY <= -stepPx)
				{
					updateText(1);
					swipeAccumY += stepPx;
				}
				while (swipeAccumY >= stepPx)
				{
					updateText(-1);
					swipeAccumY -= stepPx;
				}
			}
			else if (FlxG.mouse.justReleased && swipeActive)
			{
				swipeActive = false;
				if (!swipeMoved && !overMobilePill)
				{
					for (k in 0...grpBlacks.members.length)
					{
						var blk = grpBlacks.members[k];
						if (blk != null && FlxG.mouse.overlaps(blk))
						{
							var rowIdx = Math.floor(k / 2);
							var altSlot = (k % 2 == 1);
							if (rowIdx == curSelected && altSlot == curAlt)
								startRebind();
							else
							{
								curSelected = rowIdx;
								curAlt = altSlot;
								updateText(0);
							}
							break;
						}
					}
					if (options[curOptions[curSelected]][1] == defaultKey)
					{
						var defItem = grpOptions.members[curSelected];
						if (defItem != null && FlxG.mouse.overlaps(defItem))
							resetToDefaults();
					}
				}
			}
			#end

			if(controls.ACCEPT || FlxG.keys.justPressed.ENTER || FlxG.gamepads.anyJustPressed(START) || FlxG.gamepads.anyJustPressed(A))
			{
				if(options[curOptions[curSelected]][1] != defaultKey)
					startRebind();
				else
					resetToDefaults();
			}
		}
		else
		{
			var altNum:Int = curAlt ? 1 : 0;
			var curOption:Array<Dynamic> = options[curOptions[curSelected]];
			#if android
			if (FlxG.android.justReleased.BACK)
			{
				FlxG.sound.play(Paths.sound('cancelMenu'));
				closeBinding();
				super.update(elapsed);
				return;
			}
			#end
			if(FlxG.keys.pressed.ESCAPE || FlxG.gamepads.anyPressed(B))
			{
				holdingEsc += elapsed;
				if(holdingEsc > 0.5)
				{
					FlxG.sound.play(Paths.sound('cancelMenu'));
					closeBinding();
				}
			}
			else if (FlxG.keys.pressed.BACKSPACE || FlxG.gamepads.anyPressed(BACK))
			{
				holdingEsc += elapsed;
				if(holdingEsc > 0.5)
				{
					clearSelectedBind(curOption, altNum);
				}
			}
			else
			{
				holdingEsc = 0;
				var changed = false;
				var curKeys:Array<FlxKey> = ClientPrefs.keyBinds.get(curOption[2]);
				var curButtons:Array<FlxGamepadInputID> = ClientPrefs.gamepadBinds.get(curOption[2]);

				if(onKeyboardMode)
				{
					if (_rawBoundKey > -1)
					{
						curKeys[altNum] = _rawBoundKey;
						_rawBoundKey = -1;
						changed = true;
					}
					else if(FlxG.keys.justPressed.ANY || FlxG.keys.justReleased.ANY)
					{
						var keyPressed:Int = FlxG.keys.firstJustPressed();
						var keyReleased:Int = FlxG.keys.firstJustReleased();
						if (keyPressed > -1 && keyPressed != FlxKey.ESCAPE && keyPressed != FlxKey.BACKSPACE)
						{
							curKeys[altNum] = keyPressed;
							changed = true;
						}
						else if (keyReleased > -1 && (keyReleased == FlxKey.ESCAPE || keyReleased == FlxKey.BACKSPACE))
						{
							curKeys[altNum] = keyReleased;
							changed = true;
						}
					}
				}
				else if(FlxG.gamepads.anyJustPressed(ANY)
					|| controls.checkGamepadButton(LEFT_TRIGGER, 0)
					|| controls.checkGamepadButton(RIGHT_TRIGGER, 0)
					|| FlxG.gamepads.anyJustReleased(ANY))
				{
					var keyPressed:Null<FlxGamepadInputID> = NONE;
					var keyReleased:Null<FlxGamepadInputID> = NONE;
					if(controls.checkGamepadButton(LEFT_TRIGGER, 0)) keyPressed = LEFT_TRIGGER;
					else if(controls.checkGamepadButton(RIGHT_TRIGGER, 0)) keyPressed = RIGHT_TRIGGER;
					else
					{
						for (i in 0...FlxG.gamepads.numActiveGamepads)
						{
							var gamepad:FlxGamepad = FlxG.gamepads.getByID(i);
							if(gamepad != null)
							{
								keyPressed = gamepad.firstJustPressedID();
								keyReleased = gamepad.firstJustReleasedID();

								if(keyPressed == null) keyPressed = NONE;
								if(keyReleased == null) keyReleased = NONE;
								if(keyPressed != NONE || keyReleased != NONE) break;
							}
						}
					}

					if (keyPressed != NONE && keyPressed != FlxGamepadInputID.BACK && keyPressed != FlxGamepadInputID.B)
					{
						curButtons[altNum] = keyPressed;
						changed = true;
					}
					else if (keyReleased != NONE && (keyReleased == FlxGamepadInputID.BACK || keyReleased == FlxGamepadInputID.B))
					{
						curButtons[altNum] = keyReleased;
						changed = true;
					}
				}

				if(changed)
				{
					if (onKeyboardMode)
					{
						if(curKeys[altNum] == curKeys[1 - altNum])
							curKeys[1 - altNum] = FlxKey.NONE;
					}
					else
					{
						if(curButtons[altNum] == curButtons[1 - altNum])
							curButtons[1 - altNum] = FlxGamepadInputID.NONE;
					}

					var option:String = options[curOptions[curSelected]][2];
					ClientPrefs.clearInvalidKeys(option);
					for (n in 0...2)
					{
						var key:String = null;
						if(onKeyboardMode)
						{
							var savKey:Array<Null<FlxKey>> = ClientPrefs.keyBinds.get(option);
							key = InputFormatter.getKeyName(savKey[n] != null ? savKey[n] : NONE);
						}
						else
						{
							var savKey:Array<Null<FlxGamepadInputID>> = ClientPrefs.gamepadBinds.get(option);
							key = InputFormatter.getGamepadName(savKey[n] != null ? savKey[n] : NONE);
						}
						updateBind(Math.floor(curSelected * 2) + n, key);
					}
					FlxG.sound.play(Paths.sound('confirmMenu'));
					closeBinding();
				}
			}
		}
		super.update(elapsed);
	}

	function startRebind()
	{
		bindingBlack = new FlxSprite().makeGraphic(1, 1, /*FlxColor.BLACK*/ FlxColor.WHITE);
		bindingBlack.scale.set(FlxG.width, FlxG.height);
		bindingBlack.updateHitbox();
		bindingBlack.alpha = 0;
		FlxTween.tween(bindingBlack, {alpha: 0.6}, 0.35, {ease: FlxEase.linear});
		add(bindingBlack);

		bindingText = new Alphabet(FlxG.width / 2, 160, Language.getPhrase('controls_rebinding', 'Rebinding {1}', [options[curOptions[curSelected]][3]]), false);
		bindingText.alignment = CENTERED;
		add(bindingText);
		
		bindingText2 = new Alphabet(FlxG.width / 2, 340, Language.getPhrase('controls_rebinding2', 'Hold ESC to Cancel\nHold Backspace to Delete'), true);
		bindingText2.alignment = CENTERED;
		add(bindingText2);

		#if mobile
		if (touchPad != null)
			touchPad.visible = touchPad.active = false;
		var curOpt:Array<Dynamic> = options[curOptions[curSelected]];
		var altSlot:Int = curAlt ? 1 : 0;
		mobileCancelBindBtn = new mobile.TouchPillButton(FlxG.width * 0.5 - 175, 500, 160, 42, 'CANCEL', () -> {
			FlxG.sound.play(Paths.sound('cancelMenu'));
			closeBinding();
		}, 0xFF9E3333);
		mobileClearBindBtn = new mobile.TouchPillButton(FlxG.width * 0.5 + 15, 500, 160, 42, 'CLEAR BIND', () -> {
			clearSelectedBind(curOpt, altSlot);
		}, 0xFF34495E);
		add(mobileCancelBindBtn);
		add(mobileClearBindBtn);
		#end

		binding = true;
		_rawBoundKey = -1;
		holdingEsc = 0;
		ClientPrefs.toggleVolumeKeys(false);
		FlxG.sound.play(Paths.sound('scrollMenu'));
	}

	function resetToDefaults()
	{
		ClientPrefs.resetKeys(!onKeyboardMode);
		ClientPrefs.reloadVolumeKeys();
		var lastSel:Int = curSelected;
		createTexts();
		curSelected = lastSel;
		updateText();
		FlxG.sound.play(Paths.sound('cancelMenu'));
	}

	function clearSelectedBind(curOption:Array<Dynamic>, altNum:Int)
	{
		if (onKeyboardMode)
			ClientPrefs.keyBinds.get(curOption[2])[altNum] = NONE;
		else
			ClientPrefs.gamepadBinds.get(curOption[2])[altNum] = NONE;
		ClientPrefs.clearInvalidKeys(curOption[2]);
		updateBind(Math.floor(curSelected * 2) + altNum, onKeyboardMode ? InputFormatter.getKeyName(NONE) : InputFormatter.getGamepadName(NONE));
		FlxG.sound.play(Paths.sound('cancelMenu'));
		closeBinding();
	}

	function closeBinding()
	{
		binding = false;
		timeForMoving = 0.15;
		bindingBlack.destroy();
		remove(bindingBlack);

		bindingText.destroy();
		remove(bindingText);

		bindingText2.destroy();
		remove(bindingText2);
		#if mobile
		if (mobileCancelBindBtn != null)
		{
			remove(mobileCancelBindBtn, true);
			mobileCancelBindBtn.destroy();
			mobileCancelBindBtn = null;
		}
		if (mobileClearBindBtn != null)
		{
			remove(mobileClearBindBtn, true);
			mobileClearBindBtn.destroy();
			mobileClearBindBtn = null;
		}
		if (touchPad != null)
			touchPad.visible = touchPad.active = true;
		#end
		ClientPrefs.reloadVolumeKeys();
	}

	function updateText(?change:Int = 0)
	{
		curSelected = FlxMath.wrap(curSelected + change, 0, curOptions.length - 1);

		var num:Int = curOptionsValid[curSelected];
		var addNum = 0;
		if(num < 3) addNum = 3 - num;
		else if(num > lastID - 4) addNum = (lastID - 4) - num;

		grpDisplay.forEachAlive(function(item:Alphabet) {
			item.targetY = item.ID - num - addNum;
		});

		grpOptions.forEachAlive(function(item:Alphabet)
		{
			item.targetY = item.ID - num - addNum;
			item.alpha = (item.ID - num == 0) ? 1 : 0.6;
		});
		grpBinds.forEachAlive(function(item:Alphabet)
		{
			var parent:Alphabet = grpOptions.members[item.ID];
			item.targetY = parent.targetY;
			item.alpha = parent.alpha;
		});

		updateAlt();
		FlxG.sound.play(Paths.sound('scrollMenu'));
	}

	function swapMode()
	{
		FlxTween.cancelTweensOf(bg);
		FlxTween.color(bg, 0.5, bg.color, onKeyboardMode ? gamepadColor : keyboardColor, {ease: FlxEase.linear});
		onKeyboardMode = !onKeyboardMode;

		curSelected = 0;
		curAlt = false;
		controllerSpr.animation.play(onKeyboardMode ? 'keyboard' : 'gamepad');
		#if mobile
		if (mobileModeBtn != null)
			mobileModeBtn.setLabel(onKeyboardMode ? 'MODE: KEY' : 'MODE: PAD');
		#end
		createTexts();
	}

	function updateAlt(?doSwap:Bool = false)
	{
		if(doSwap)
		{
			curAlt = !curAlt;
			FlxG.sound.play(Paths.sound('scrollMenu'));
		}
		selectSpr.sprTracker = grpBlacks.members[Math.floor(curSelected * 2) + (curAlt ? 1 : 0)];
		selectSpr.visible = (selectSpr.sprTracker != null);
	}
}
