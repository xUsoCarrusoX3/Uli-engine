package states;

import flixel.FlxObject;
import flixel.effects.FlxFlicker;
import states.editors.MasterEditorMenu;
import options.OptionsState;

enum MainMenuColumn {
	LEFT;
	CENTER;
	RIGHT;
	#if mobile
	EDITORS;
	#end
}

class MainMenuState extends MusicBeatState
{
	public static var psychEngineVersion:String = '1.0.4'; // This is also used for Discord RPC
	public static var ulisegasVersion:String = 'v5.5.1';
	public static var curSelected:Int = 0;
	public static var curColumn:MainMenuColumn = CENTER;
	var allowMouse:Bool = true; //Turn this off to block mouse movement in menus

	var menuItems:FlxTypedGroup<FlxSprite>;
	var leftItem:FlxSprite;
	var rightItem:FlxSprite;
	#if mobile
	var editorsItem:FlxSprite;
	#end
	var connStatusTxt:FlxText;
	var _lastConnLine:String = '';

	//Centered/Text options
	var optionShit:Array<String> = [
		'story_mode',
		'freeplay',
		'online',
		#if MODS_ALLOWED 'mods' #end
	];

	var leftOption:String = #if ACHIEVEMENTS_ALLOWED 'achievements' #else null #end;
	var rightOption:String = 'options';
	#if mobile
	var editorsOption:String = 'editors';
	#end

	var bg:FlxSprite;
	var magenta:FlxSprite;
	var camFollow:FlxObject;

	override public function onResize(Width:Int, Height:Int)
	{
		super.onResize(Width, Height);
		if (bg != null && bg.frameWidth > 0 && bg.frameHeight > 0)
		{
			var bgMult = Math.max(1.175, Math.max(FlxG.width / bg.frameWidth, FlxG.height / bg.frameHeight) * 1.02);
			bg.scale.set(bgMult, bgMult);
			bg.updateHitbox();
			bg.screenCenter();
		}
		if (magenta != null && magenta.frameWidth > 0 && magenta.frameHeight > 0)
		{
			var mMult = Math.max(1.175, Math.max(FlxG.width / magenta.frameWidth, FlxG.height / magenta.frameHeight) * 1.02);
			magenta.scale.set(mMult, mMult);
			magenta.updateHitbox();
			magenta.screenCenter();
		}
		if (rightItem != null)
			rightItem.x = FlxG.width - rightItem.width - 115 - Math.max(0, (FlxG.width - 1280) * 0.25);
		if (_changelogBtnBg != null && _changelogBtnTxt != null)
		{
			_changelogBtnX = FlxG.width - _changelogBtnW - 16;
			_changelogBtnY = FlxG.height - _changelogBtnH - 14;
			_changelogBtnBg.setPosition(_changelogBtnX, _changelogBtnY);
			_changelogBtnTxt.setPosition(_changelogBtnX, _changelogBtnY + 8);
		}
	}

	static var showOutdatedWarning:Bool = true;
	public static var purgeOnlineMemoryOnEnter:Bool = false;
	override function create()
	{
		if (purgeOnlineMemoryOnEnter)
		{
			purgeOnlineMemoryOnEnter = false;
			try
			{
				online.OnlineUiKit.clearCache();
				backend.ui.MiuixUI.clearCache();
				online.OnlineAvatarManager.clearRuntimeCaches();
				objects.Character.clearOnlineCharSfxCache();
				Paths.clearStoredMemory();
				Paths.clearUnusedMemory(true);
				#if cpp
				cpp.vm.Gc.run(true);
				cpp.vm.Gc.compact();
				#end
			}
			catch (_:Dynamic) {}
		}
		super.create();
		FreeplayState.onlineSelectMode = false;
		online.states.OnlineMenuState.isPlayingLobbyTheme = false;

		#if MODS_ALLOWED
		Mods.updatedOnState = false;
		Mods.pushGlobalMods();
		#end
		Mods.loadTopMod();

		#if DISCORD_ALLOWED
		// Updating Discord Rich Presence
		DiscordClient.changePresence("In the Menus", null);
		#end

		persistentUpdate = persistentDraw = true;

		var yScroll = 0.25;
		bg = new FlxSprite(-80).loadGraphic(Paths.image('menuBG'));
		bg.antialiasing = ClientPrefs.data.antialiasing;
		bg.scrollFactor.set(0, yScroll);
		var bgMult = Math.max(1.175, Math.max(FlxG.width / Math.max(1, bg.frameWidth), FlxG.height / Math.max(1, bg.frameHeight)) * 1.02);
		bg.setGraphicSize(Std.int(bg.width * bgMult));
		bg.updateHitbox();
		bg.screenCenter();
		add(bg);

		camFollow = new FlxObject(0, 0, 1, 1);
		add(camFollow);

		magenta = new FlxSprite(-80).loadGraphic(Paths.image('menuDesat'));
		magenta.antialiasing = ClientPrefs.data.antialiasing;
		magenta.scrollFactor.set(0, yScroll);
		magenta.setGraphicSize(Std.int(magenta.width * bgMult));
		magenta.updateHitbox();
		magenta.screenCenter();
		magenta.visible = false;
		magenta.color = 0xFFfd719b;
		add(magenta);

		menuItems = new FlxTypedGroup<FlxSprite>();
		add(menuItems);

		var leftMargin:Float = 115 + Math.max(0, (FlxG.width - 1280) * 0.25);
		for (num => option in optionShit)
		{
			var targetX:Float = leftMargin;
			var targetY:Float = (num * 125) + 100 + Math.max(0, 4 - optionShit.length) * 55;
			var item:FlxSprite = createMenuItem(option, targetX, targetY);
			item.scale.set(0.78, 0.78);
			item.updateHitbox();
			item.x = targetX;
			if (!ClientPrefs.data.reduceMotion)
			{
				item.x = -item.width - 80;
				item.alpha = 0;
				FlxTween.tween(item, {x: targetX, alpha: 1}, 0.65 + (num * 0.1), {ease: FlxEase.expoOut});
			}
		}

		if (leftOption != null)
		{
			leftItem = createMenuItem(leftOption, 0, 28);
			leftItem.scale.set(0.75, 0.75);
			leftItem.updateHitbox();
			var achX:Float = FlxG.width - leftItem.width - 32;
			leftItem.x = achX;
			if (!ClientPrefs.data.reduceMotion)
			{
				leftItem.x = FlxG.width + 60;
				leftItem.alpha = 0;
				FlxTween.tween(leftItem, {x: achX, alpha: 1}, 0.7, {ease: FlxEase.expoOut});
			}
		}
		if (rightOption != null)
		{
			var optY:Float = (leftItem != null) ? (leftItem.y + leftItem.height + 36) : 210;
			rightItem = createMenuItem(rightOption, 0, optY);
			rightItem.scale.set(0.75, 0.75);
			rightItem.updateHitbox();
			var optX:Float = FlxG.width - rightItem.width - 32;
			rightItem.x = optX;
			if (!ClientPrefs.data.reduceMotion)
			{
				rightItem.x = FlxG.width + 60;
				rightItem.alpha = 0;
				FlxTween.tween(rightItem, {x: optX, alpha: 1}, 0.8, {ease: FlxEase.expoOut});
			}
		}
		#if mobile
		if (editorsOption != null)
		{
			var edY:Float = (rightItem != null) ? (rightItem.y + rightItem.height + 36) : 390;
			editorsItem = createMenuItem(editorsOption, 0, edY);
			editorsItem.scale.set(0.75, 0.75);
			editorsItem.updateHitbox();
			var edX:Float = FlxG.width - editorsItem.width - 32;
			editorsItem.x = edX;
			if (!ClientPrefs.data.reduceMotion)
			{
				editorsItem.x = FlxG.width + 60;
				editorsItem.alpha = 0;
				FlxTween.tween(editorsItem, {x: edX, alpha: 1}, 0.9, {ease: FlxEase.expoOut});
			}
		}
		#end

		connStatusTxt = new FlxText(12, FlxG.height - 64, 0, "Connecting...", 12);
		connStatusTxt.scrollFactor.set();
		connStatusTxt.setFormat(Paths.font("vcr.ttf"), 16, 0xFFFBBF24, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		add(connStatusTxt);
		var psychVer = new FlxText(12, FlxG.height - 44, 0, "Uli Engine " + ulisegasVersion, 12);
		psychVer.scrollFactor.set();
		psychVer.setFormat(Paths.font("vcr.ttf"), 16, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		add(psychVer);
		var fnfVer = new FlxText(12, FlxG.height - 24, 0, "P.E " + psychEngineVersion, 12);
		fnfVer.scrollFactor.set();
		fnfVer.setFormat(Paths.font("vcr.ttf"), 16, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		add(fnfVer);

		// Bottom-right button to open the Changelog popup anytime
		var clW = 134;
		var clH = 34;
		_changelogBtnX = FlxG.width - clW - 16;
		_changelogBtnY = FlxG.height - clH - 14;
		_changelogBtnW = clW;
		_changelogBtnH = clH;
		_changelogBtnBg = backend.ui.MiuixUI.makeRoundedSprite(_changelogBtnX, _changelogBtnY, clW, clH, 0xFFFFFFFF, 9, 0xFF07080F, 2.2);
		_changelogBtnBg.color = 0xFF141A2C;
		_changelogBtnBg.alpha = 0.92;
		_changelogBtnBg.scrollFactor.set();
		add(_changelogBtnBg);
		_changelogBtnTxt = new FlxText(_changelogBtnX, _changelogBtnY + 8, clW, "Changelog", 15);
		_changelogBtnTxt.scrollFactor.set();
		_changelogBtnTxt.setFormat(Paths.font("vcr.ttf"), 15, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		add(_changelogBtnTxt);
		changeItem();
		online.OnlineManager.connectQuietMain();
		#if sys
		backend.WeekData.preLoadDiskCacheAsync();
		#end
		refreshConnStatusText();

		#if ACHIEVEMENTS_ALLOWED
		// Unlocks "Freaky on a Friday Night" achievement if it's a Friday and between 18:00 PM and 23:59 PM
		var leDate = Date.now();
		if (leDate.getDay() == 5 && leDate.getHours() >= 18)
			Achievements.unlock('friday_night_play');

		#if MODS_ALLOWED
		Achievements.reloadList();
		#end
		#end

		var openedCrashRecovery = false;
		if (backend.CrashRecoveryUtil.hasPendingRecovery())
		{
			persistentUpdate = false;
			openedCrashRecovery = true;
			openSubState(new substates.CrashRecoverySubState(backend.CrashRecoveryUtil.consumePendingRecovery()));
		}
		else
		{
			backend.CrashRecoveryUtil.recordContext('MainMenuState', '', '');
		}

		#if CHECK_FOR_UPDATES
		backend.UpdateChecker.checkAsync();
		if (!openedCrashRecovery && subState == null && @:privateAccess _requestedSubState == null && showOutdatedWarning && backend.UpdateChecker.hasPendingUpdatePrompt()) {
			persistentUpdate = false;
			showOutdatedWarning = false;
			openSubState(new substates.OutdatedSubState());
		}
		#end
		online.OnlineManager.fetchActiveSuggestionsAsync();

		FlxG.camera.follow(camFollow, null, 0.15);
	}

	var _changelogBtnBg:FlxSprite = null;
	var _changelogBtnTxt:FlxText = null;
	var _changelogBtnX:Float = 0;
	var _changelogBtnY:Float = 0;
	var _changelogBtnW:Float = 0;
	var _changelogBtnH:Float = 0;
	var _changelogBtnHovered:Bool = false;

	function openChangelogModal()
	{
		if (selectedSomethin || subState != null) return;
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
		persistentUpdate = false;
		openSubState(new substates.ChangelogSubState(function() {
			persistentUpdate = true;
		}));
	}

	override public function canOpenSuggestionNow():Bool
	{
		return !selectedSomethin && !substates.ChangelogSubState.shouldShowOnLaunch() && super.canOpenSuggestionNow();
	}

	function createMenuItem(name:String, x:Float, y:Float):FlxSprite
	{
		var menuItem = new FlxSprite(x, y);
		menuItem.frames = Paths.getSparrowAtlas('mainmenu/menu_$name');
		menuItem.animation.addByPrefix('idle', '$name idle', 24, true);
		menuItem.animation.addByPrefix('selected', '$name selected', 24, true);
		menuItem.animation.play('idle');
		menuItem.updateHitbox();
		
		menuItem.antialiasing = ClientPrefs.data.antialiasing;
		menuItem.scrollFactor.set();
		menuItems.add(menuItem);
		return menuItem;
	}

	var selectedSomethin:Bool = false;

	var timeNotMoving:Float = 0;
	var _menuAge:Float = 0;
	override function update(elapsed:Float)
	{
		_menuAge += elapsed;
		if (_menuAge > 0.08 || selectedSomethin)
			online.states.OnlineMenuState.preWarmTick();
		if (FlxG.sound.music != null && FlxG.sound.music.volume < 0.8)
			FlxG.sound.music.volume = Math.min(FlxG.sound.music.volume + 0.5 * elapsed, 0.8);

		#if CHECK_FOR_UPDATES
		if (!selectedSomethin && subState == null && @:privateAccess _requestedSubState == null && showOutdatedWarning && backend.UpdateChecker.hasPendingUpdatePrompt()) {
			persistentUpdate = false;
			showOutdatedWarning = false;
			openSubState(new substates.OutdatedSubState());
		}
		#end

		// run in update once CustomFadeTransition closes
		if (!selectedSomethin && subState == null && @:privateAccess _requestedSubState == null && _menuAge >= 0.12 && substates.ChangelogSubState.shouldShowOnLaunch()) {
			persistentUpdate = false;
			openSubState(new substates.ChangelogSubState(function() {
				persistentUpdate = true;
			}));
			return;
		}

		if (!selectedSomethin)
		{
			if (controls.UI_UP_P)
				changeItem(-1);

			if (controls.UI_DOWN_P)
				changeItem(1);

			var pointerClickedItem = false;
			var pointerMoved = (FlxG.mouse.deltaScreenX != 0 || FlxG.mouse.deltaScreenY != 0);
			var pointerPressed = false;
			var ptrX:Float = 0;
			var ptrY:Float = 0;
			#if (mobile && FLX_TOUCH)
			var jTouches = FlxG.touches.justStarted();
			var startedTouch = (jTouches != null && jTouches.length > 0) ? jTouches[0] : null;
			if (startedTouch != null)
			{
				var tp = startedTouch.getScreenPosition(FlxG.camera);
				ptrX = tp.x;
				ptrY = tp.y;
				tp.put();
				pointerPressed = !mobile.TouchPad.isAnyPointerOver();
			}
			else if (FlxG.mouse.justPressed && !mobile.TouchPad.isAnyPointerOver())
			{
				var mp = FlxG.mouse.getScreenPosition(FlxG.camera);
				ptrX = mp.x;
				ptrY = mp.y;
				mp.put();
				pointerPressed = true;
			}
			#else
			if (pointerMoved || FlxG.mouse.justPressed)
			{
				var mp = FlxG.mouse.getScreenPosition(FlxG.camera);
				ptrX = mp.x;
				ptrY = mp.y;
				mp.put();
				pointerPressed = FlxG.mouse.justPressed #if mobile && !mobile.TouchPad.isAnyPointerOver() #end;
			}
			#end

			if (this.allowMouse && (pointerPressed #if !mobile || pointerMoved #end))
			{
				#if !mobile
				FlxG.mouse.visible = true;
				#end
				timeNotMoving = 0;

				// check bottom-right changelog button first so clicking it never triggers a menu option behind it
				if (_changelogBtnBg != null && _changelogBtnW > 0)
				{
					var overCl = (ptrX >= _changelogBtnX && ptrX <= _changelogBtnX + _changelogBtnW
						&& ptrY >= _changelogBtnY && ptrY <= _changelogBtnY + _changelogBtnH);
					if (overCl != _changelogBtnHovered)
					{
						_changelogBtnHovered = overCl;
						_changelogBtnBg.color = overCl ? 0xFF2A7CF8 : 0xFF141A2C;
						_changelogBtnBg.alpha = overCl ? 1.0 : 0.92;
					}
					if (overCl && pointerPressed)
					{
						openChangelogModal();
						return;
					}
				}

				var hitCol:MainMenuColumn = CENTER;
				var hitIdx = -1;
				var bestDistSq:Float = -1;

				inline function testCandidate(spr:FlxSprite, col:MainMenuColumn, idx:Int)
				{
					if (spr == null || !spr.visible || spr.alpha <= 0.1) return;
					var sx = Math.abs(spr.scale.x);
					var sy = Math.abs(spr.scale.y);
					var visW:Float = spr.frameWidth * sx;
					var visH:Float = spr.frameHeight * sy;
					if (visW <= 1 || visH <= 1) return;
					var left:Float = spr.x - spr.offset.x + spr.origin.x * (1.0 - sx);
					var top:Float = spr.y - spr.offset.y + spr.origin.y * (1.0 - sy);
					var insetX = visW * 0.04;
					var insetY = visH * 0.10;
					if (ptrX >= left + insetX && ptrX <= left + visW - insetX
						&& ptrY >= top + insetY && ptrY <= top + visH - insetY)
					{
						var cx = left + visW * 0.5;
						var cy = top + visH * 0.5;
						var dSq:Float = (cx - ptrX) * (cx - ptrX) + (cy - ptrY) * (cy - ptrY);
						if (bestDistSq < 0 || dSq < bestDistSq)
						{
							bestDistSq = dSq;
							hitCol = col;
							hitIdx = idx;
						}
					}
				}

				for (i in 0...optionShit.length)
					testCandidate(menuItems.members[i], CENTER, i);
				testCandidate(leftItem, LEFT, curSelected);
				testCandidate(rightItem, RIGHT, curSelected);
				#if mobile
				testCandidate(editorsItem, EDITORS, curSelected);
				#end

				if (bestDistSq >= 0)
				{
					if (pointerPressed) pointerClickedItem = true;
					if (curColumn != hitCol || (hitCol == CENTER && curSelected != hitIdx))
					{
						curColumn = hitCol;
						if (hitCol == CENTER) curSelected = hitIdx;
						changeItem();
					}
				}
			}
			else
			{
				timeNotMoving += elapsed;
			}

			switch(curColumn)
			{
				case CENTER:
					if(controls.UI_LEFT_P && leftOption != null)
					{
						curColumn = LEFT;
						changeItem();
					}
					else if(controls.UI_RIGHT_P && rightOption != null)
					{
						curColumn = RIGHT;
						changeItem();
					}

				case LEFT:
					if(controls.UI_RIGHT_P)
					{
						curColumn = CENTER;
						changeItem();
					}

				case RIGHT:
					if(controls.UI_LEFT_P)
					{
						curColumn = CENTER;
						changeItem();
					}
				#if mobile
				case EDITORS:
					if(controls.UI_LEFT_P)
					{
						curColumn = CENTER;
						changeItem();
					}
				#end
			}

			if (controls.BACK #if android || FlxG.android.justReleased.BACK #end)
			{
				selectedSomethin = true;
				FlxG.mouse.visible = false;
				FlxG.sound.play(Paths.sound('cancelMenu'));
				MusicBeatState.switchState(new TitleState());
				return;
			}

			if (controls.ACCEPT || pointerClickedItem)
			{
				FlxG.sound.play(Paths.sound('confirmMenu'));
				#if mobile
				mobile.MobileHaptic.vibrate(38, 180);
				#end
				selectedSomethin = true;
				FlxG.mouse.visible = false;

				if (ClientPrefs.data.flashing && !ClientPrefs.data.reduceMotion)
					FlxFlicker.flicker(magenta, 1.1, 0.15, false);

				var item:FlxSprite;
				var option:String;
				switch(curColumn)
				{
					case CENTER:
						option = optionShit[curSelected];
						item = menuItems.members[curSelected];

					case LEFT:
						option = leftOption;
						item = leftItem;

					case RIGHT:
						option = rightOption;
						item = rightItem;

					#if mobile
					case EDITORS:
						option = editorsOption;
						item = editorsItem;
					#end
				}

				var onSelectOption = function()
				{
					switch (option)
					{
						case 'story_mode':
							MusicBeatState.switchState(new StoryMenuState());
						case 'freeplay':
							if (!ClientPrefs.data.skipFreeplaySections && FreeplayCategoryState.getCategories().length >= 2)
								MusicBeatState.switchState(new FreeplayCategoryState());
							else
							{
								FreeplayState.currentCategory = null;
								FreeplayState.currentModFilter = null;
								MusicBeatState.switchState(new FreeplayState());
							}

						case 'online':
							flixel.addons.transition.FlxTransitionableState.skipNextTransIn = true;
							flixel.addons.transition.FlxTransitionableState.skipNextTransOut = true;
							MusicBeatState.switchState(new online.states.OnlineMenuState());

						#if MODS_ALLOWED
						case 'mods':
							MusicBeatState.switchState(new ModsMenuState());
						#end

						#if ACHIEVEMENTS_ALLOWED
						case 'achievements':
							MusicBeatState.switchState(new AchievementsMenuState());
						#end

						case 'options':
							MusicBeatState.switchState(new OptionsState());
							OptionsState.onPlayState = false;
							if (PlayState.SONG != null)
							{
								PlayState.SONG.arrowSkin = null;
								PlayState.SONG.splashSkin = null;
								PlayState.stageUI = 'normal';
							}
						#if mobile
						case 'editors':
							MusicBeatState.switchState(new MasterEditorMenu());
						#end
						case 'donate':
							CoolUtil.browserLoad('https://ninja-muffin24.itch.io/funkin');
							selectedSomethin = false;
							item.visible = true;
						default:
							trace('Menu Item ${option} doesn\'t do anything');
							selectedSomethin = false;
							item.visible = true;
					}
				};

				if (ClientPrefs.data.reduceMotion)
					onSelectOption();
				else if (option == 'online')
				{
					// ~160ms iOS-style handoff straight into pre-warmed online hub (no 1.85s flicker + double curtain)
					FlxTween.tween(item.scale, {x: item.scale.x * 1.10, y: item.scale.y * 1.10}, 0.16, {ease: FlxEase.expoOut});
					FlxTween.tween(item, {x: item.x + 24}, 0.16, {
						ease: FlxEase.expoOut,
						onComplete: function(_) onSelectOption()
					});
					for (memb in menuItems)
					{
						if (memb == item) continue;
						FlxTween.tween(memb, {alpha: 0}, 0.14, {ease: FlxEase.quadOut});
					}
					if (leftItem != null && leftItem != item)
						FlxTween.tween(leftItem, {alpha: 0}, 0.14, {ease: FlxEase.quadOut});
					if (rightItem != null && rightItem != item)
						FlxTween.tween(rightItem, {alpha: 0}, 0.14, {ease: FlxEase.quadOut});
					#if mobile
					if (editorsItem != null && editorsItem != item)
						FlxTween.tween(editorsItem, {alpha: 0}, 0.14, {ease: FlxEase.quadOut});
					#end
				}
				else
				{
					FlxTween.tween(item.scale, {x: item.scale.x * 1.12, y: item.scale.y * 1.12}, 0.45, {ease: FlxEase.backOut});
					FlxTween.tween(item, {x: item.x + (curColumn == CENTER ? 45 : -35)}, 0.45, {ease: FlxEase.expoOut});
					FlxFlicker.flicker(item, 0.85, 0.06, false, false, function(flick:FlxFlicker) onSelectOption());

					for (memb in menuItems)
					{
						if(memb == item)
							continue;

						FlxTween.tween(memb, {x: memb.x - 180, alpha: 0}, 0.45, {ease: FlxEase.expoIn});
					}
					if (leftItem != null && leftItem != item)
						FlxTween.tween(leftItem, {x: leftItem.x + 180, alpha: 0}, 0.45, {ease: FlxEase.expoIn});
					if (rightItem != null && rightItem != item)
						FlxTween.tween(rightItem, {x: rightItem.x + 180, alpha: 0}, 0.45, {ease: FlxEase.expoIn});
					#if mobile
					if (editorsItem != null && editorsItem != item)
						FlxTween.tween(editorsItem, {x: editorsItem.x + 180, alpha: 0}, 0.45, {ease: FlxEase.expoIn});
					#end
				}
			}
			if (controls.justPressed('debug_1'))
			{
				selectedSomethin = true;
				FlxG.mouse.visible = false;
				MusicBeatState.switchState(new MasterEditorMenu());
			}
		}

		super.update(elapsed);
		refreshConnStatusText();
	}

	function refreshConnStatusText()
	{
		if (connStatusTxt == null) return;
		var txt = 'Offline';
		var col:Int = 0xFF94A3B8;
		if (online.OnlineManager.lastBanNotice != null && online.OnlineManager.lastBanNotice.length > 0)
		{
			txt = 'Account Banned';
			col = 0xFFEF4444;
		}
		else if (online.OnlineManager.connected)
		{
			if (online.OnlineManager.isLoggedIn() && online.OnlineManager.account != null)
			{
				txt = 'Connected as @' + online.OnlineManager.account.username;
				col = 0xFF4ADE80;
			}
			else
			{
				txt = 'Connected as ~' + online.OnlineManager.getNickname() + ' (Guest)';
				col = 0xFF7DD3FC;
			}
		}
		else if (online.OnlineManager.connecting)
		{
			txt = 'Connecting...';
			col = 0xFFFBBF24;
		}
		if (_lastConnLine != txt)
		{
			_lastConnLine = txt;
			connStatusTxt.text = txt;
		}
		if (connStatusTxt.color != col)
			connStatusTxt.color = col;
	}

	function changeItem(change:Int = 0)
	{
		if(change != 0) curColumn = CENTER;
		curSelected = FlxMath.wrap(curSelected + change, 0, optionShit.length - 1);
		FlxG.sound.play(Paths.sound('scrollMenu'));

		for (item in menuItems)
		{
			item.animation.play('idle');
			item.centerOffsets();
		}

		var selectedItem:FlxSprite;
		switch(curColumn)
		{
			case CENTER:
				selectedItem = menuItems.members[curSelected];
			case LEFT:
				selectedItem = leftItem;
			case RIGHT:
				selectedItem = rightItem;
			#if mobile
			case EDITORS:
				selectedItem = editorsItem;
			#end
		}
		selectedItem.animation.play('selected');
		selectedItem.centerOffsets();
		camFollow.y = selectedItem.getGraphicMidpoint().y;
	}
}
