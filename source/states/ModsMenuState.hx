package states;

import backend.WeekData;
import backend.Mods;
import backend.ui.PsychUIInputText;

import flixel.FlxBasic;
import flixel.graphics.FlxGraphic;
import flash.geom.Rectangle;
import haxe.Json;

import flixel.util.FlxSpriteUtil;
import objects.AttachedSprite;
import options.ModSettingsSubState;

import openfl.display.BitmapData;
import lime.utils.Assets;

class ModsMenuState extends MusicBeatState
{
	public static inline final BASE_GAME_VIRTUAL_ID:String = '__BASE_GAME__';

	var bg:FlxSprite;
	var icon:FlxSprite;
	var modName:Alphabet;
	var modDesc:FlxText;
	var modRestartText:FlxText;
	var modsList:ModsList = null;

	var bgList:FlxSprite;
	var buttonReload:MenuButton;
	//var buttonModFolder:MenuButton;
	var buttonEnableAll:MenuButton;
	var buttonDisableAll:MenuButton;
	var buttonImportMod:MenuButton;
	var buttonGameBanana:MenuButton;
	var buttons:Array<MenuButton> = [];
	var settingsButton:MenuButton;
	var deleteButton:MenuButton;
	var modMenuButton:MenuButton;

	var bgTitle:FlxSprite;
	var bgDescription:FlxSprite;
	var bgButtons:FlxSprite;

	var modsGroup:FlxTypedGroup<ModItem>;
	var curSelectedMod:Int = 0;
	
	var hoveringOnMods:Bool = true;
	var curSelectedButton:Int = 0; ///-1 = Enable/Disable All, -2 = Reload
	var modNameInitialY:Float = 0;

	var noModsSine:Float = 0;
	var noModsTxt:FlxText;

	var searchBorder:FlxSprite;
	var searchBG:FlxSprite;
	var searchIconSpr:FlxSprite;
	var searchInput:PsychUIInputText;
	var searchPlaceholder:FlxText;
	var searchClearBtn:FlxText;
	var searchCountTxt:FlxText;
	var noSearchMatchesTxt:FlxText;
	var _searchQuery:String = '';
	var filteredIndices:Array<Int> = [];
	var filteredCenter:Int = 2;

	var _lastControllerMode:Bool = false;
	var _exiting:Bool = false;
	#if mobile
	var mobileBackBtn:mobile.TouchPillButton;
	var _listScrollTrack:FlxSprite;
	var _listScrollThumb:FlxSprite;
	var _listSwipeActive:Bool = false;
	var _listSwipeStartY:Float = 0;
	var _listSwipeLastY:Float = 0;
	var _listSwipeAccum:Float = 0;
	var _listSwipeMoved:Bool = false;
	var _listSwipeTapMod:Int = -1;
	#end
	var startMod:String = null;
	var pendingExternalImport:Bool = false;
	public function new(startMod:String = null, openExternalImport:Bool = false)
	{
		this.startMod = startMod;
		this.pendingExternalImport = openExternalImport;
		super();
	}

	static function getCompatLockReason(folder:String):String
	{
		if (folder == BASE_GAME_VIRTUAL_ID) return null;
		if (backend.VSliceModCompat.isVSliceOnlyMod(folder) && !backend.VSliceModCompat.isActive())
			return 'Enable "V-Slice Mods Compatible" in Gameplay Options';
		if (backend.CNECompact.isCodenameOnlyMod(folder) && !backend.CNECompact.isActive())
			return 'Enable "Codename Mods Compatible" in Gameplay Options';
		return null;
	}
	override function create()
	{
		Paths.clearStoredMemory();
		Paths.clearUnusedMemory();
		persistentUpdate = false;

		#if android
		if (!mobile.StorageUtil.hasStoragePermission())
			mobile.StorageUtil.requestStoragePermissions(true);
		else
			mobile.StorageUtil.ensureDirectories();
		mobile.StorageUtil.refreshIfPermissionGranted();
		#end
		Mods.updatedOnState = false;
		modsList = Mods.parseList(false);
		Mods.loadTopMod();

		// Pin a virtual "Base Game (FNF)" toggle at index 0 so players can hide Base Game songs
		// from Freeplay & Story Mode without removing base characters/stages needed by mods.
		modsList.all.remove(BASE_GAME_VIRTUAL_ID);
		modsList.enabled.remove(BASE_GAME_VIRTUAL_ID);
		modsList.disabled.remove(BASE_GAME_VIRTUAL_ID);
		modsList.all.insert(0, BASE_GAME_VIRTUAL_ID);
		if (ClientPrefs.data.disableBaseGameSongs == true)
			modsList.disabled.push(BASE_GAME_VIRTUAL_ID);
		else
			modsList.enabled.push(BASE_GAME_VIRTUAL_ID);

		#if DISCORD_ALLOWED
		// Updating Discord Rich Presence
		DiscordClient.changePresence("In the Menus", null);
		#end

		bg = new FlxSprite().loadGraphic(Paths.image('menuDesat'));
		bg.color = 0xFF665AFF;
		bg.antialiasing = ClientPrefs.data.antialiasing;
		add(bg);
		backend.WidescreenUtil.fitCoverBackground(bg);

		var baseX = Math.max(40, (FlxG.width - 1200) * 0.5);
		bgList = FlxSpriteUtil.drawRoundRect(new FlxSprite(baseX, 40).makeGraphic(340, 436, FlxColor.TRANSPARENT), 0, 0, 340, 436, 15, 15, FlxColor.BLACK);
		bgList.alpha = 0.6;

		modsGroup = new FlxTypedGroup<ModItem>();

		for (i => mod in modsList.all)
		{
			if(startMod == mod) curSelectedMod = i;

			var modItem = new ModItem(mod);
			var lockedReason:String = getCompatLockReason(mod);
			if(modsList.disabled.contains(mod) || lockedReason != null)
			{
				modItem.icon.color = (lockedReason != null) ? 0xFF888888 : 0xFFFF6666;
				modItem.text.color = FlxColor.GRAY;
			}
			modsGroup.add(modItem);
		}

		var mod:ModItem = modsGroup.members[curSelectedMod];
		if(mod != null) bg.color = mod.bgColor;

		var buttonX:Float = bgList.x;
		var buttonWidth = Std.int(bgList.width);
		var buttonHeight = 44;

		buttonReload = new MenuButton(buttonX, bgList.y + bgList.height + 10, buttonWidth, buttonHeight, Language.getPhrase('reload_button', 'RELOAD'), reload);
		add(buttonReload);
		
		var myY = buttonReload.y + buttonReload.bg.height + 8;
		/*buttonModFolder = new MenuButton(buttonX, myY, buttonWidth, buttonHeight, "MODS FOLDER", function() {
			var modFolder = Paths.mods();
			if(!FileSystem.exists(modFolder))
			{
				trace('created missing folder');
				FileSystem.createDirectory(modFolder);
			}
			CoolUtil.openFolder(modFolder);
		});
		add(buttonModFolder);*/

		var halfWidth = Std.int((buttonWidth - 10) / 2);
		buttonEnableAll = new MenuButton(buttonX, myY, halfWidth, buttonHeight, Language.getPhrase('enable_all_button', 'ENABLE ALL'), function() {
			buttonEnableAll.ignoreCheck = false;
			for (mod in modsGroup.members)
			{
				if (mod == null || mod.folder == BASE_GAME_VIRTUAL_ID) continue;
				if(modsList.disabled.contains(mod.folder))
				{
					if (getCompatLockReason(mod.folder) != null)
						continue;
					modsList.disabled.remove(mod.folder);
					modsList.enabled.push(mod.folder);
					mod.icon.color = FlxColor.WHITE;
					mod.text.color = FlxColor.WHITE;
				}
			}
			updateModDisplayData();
			checkToggleButtons();
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
		});
		buttonEnableAll.bg.color = FlxColor.GREEN;
		buttonEnableAll.focusChangeCallback = function(focus:Bool) if(!focus) buttonEnableAll.bg.color = FlxColor.GREEN;
		add(buttonEnableAll);

		buttonDisableAll = new MenuButton(buttonX + halfWidth + 10, myY, halfWidth, buttonHeight, Language.getPhrase('disable_all_button', 'DISABLE ALL'), function() {
			buttonDisableAll.ignoreCheck = false;
			for (mod in modsGroup.members)
			{
				if (mod == null || mod.folder == BASE_GAME_VIRTUAL_ID) continue;
				if(modsList.enabled.contains(mod.folder))
				{
					modsList.enabled.remove(mod.folder);
					modsList.disabled.push(mod.folder);
					mod.icon.color = 0xFFFF6666;
					mod.text.color = FlxColor.GRAY;
				}
			}
			updateModDisplayData();
			checkToggleButtons();
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
		});
		buttonDisableAll.bg.color = 0xFFFF6666;
		buttonDisableAll.focusChangeCallback = function(focus:Bool) if(!focus) buttonDisableAll.bg.color = 0xFFFF6666;
		add(buttonDisableAll);

		var importY:Float = myY + buttonHeight + 8;
		buttonImportMod = new MenuButton(buttonX, importY, halfWidth, 48, Language.getPhrase('import_mod_button', 'IMPORT MOD'), startImportModFlow);
		buttonImportMod.bg.color = 0xFF3B82F6;
		buttonImportMod.focusChangeCallback = function(focus:Bool) if(!focus) buttonImportMod.bg.color = 0xFF3B82F6;
		add(buttonImportMod);

		buttonGameBanana = new MenuButton(buttonX + halfWidth + 10, importY, halfWidth, 48, 'DOWNLOADER', function() {
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
			MusicBeatState.switchState(new online.states.GameBananaBrowserState(false));
		});
		buttonGameBanana.bg.color = 0xFFD99B26;
		buttonGameBanana.focusChangeCallback = function(focus:Bool) if(!focus) buttonGameBanana.bg.color = 0xFFD99B26;
		add(buttonGameBanana);
		checkToggleButtons();

		if(modsList.all.length < 1)
		{
			buttonDisableAll.visible = buttonDisableAll.enabled = false;
			buttonEnableAll.visible = true;

			var myX = bgList.x + bgList.width + 20;
			noModsTxt = new FlxText(myX, 0, FlxG.width - myX - 20, Language.getPhrase('no_mods_installed', 'NO MODS INSTALLED\nPRESS BACK TO EXIT OR INSTALL A MOD'), 48);
			if(FlxG.random.bool(0.1)) noModsTxt.text += '\nBITCH.'; //meanie
			noModsTxt.setFormat(Paths.font("vcr.ttf"), 32, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
			noModsTxt.borderSize = 2;
			add(noModsTxt);
			noModsTxt.screenCenter(Y);

			var txt = new FlxText(bgList.x + 15, bgList.y + 15, bgList.width - 30, Language.getPhrase('no_mods_found', "No Mods found."), 16);
			txt.setFormat(Paths.font("vcr.ttf"), 16, FlxColor.WHITE);
			add(txt);

			#if mobile
			mobileBackBtn = new mobile.TouchPillButton(FlxG.width - 144, 24, 120, 38, '← BACK', exitModsMenu, 0xFFE5484D, 15);
			add(mobileBackBtn);
			#end

			FlxG.autoPause = false;
			changeSelectedMod();
			return super.create();
		}
		//

		bgTitle = FlxSpriteUtil.drawRoundRectComplex(new FlxSprite(bgList.x + bgList.width + 20, 40).makeGraphic(840, 180, FlxColor.TRANSPARENT), 0, 0, 840, 180, 15, 15, 0, 0, FlxColor.BLACK);
		bgTitle.alpha = 0.6;
		add(bgTitle);

		icon = new FlxSprite(bgTitle.x + 15, bgTitle.y + 15);
		add(icon);

		modNameInitialY = icon.y + 80;
		modName = new Alphabet(icon.x + 165, modNameInitialY, "", true);
		modName.scaleY = 0.8;
		add(modName);

		bgDescription = FlxSpriteUtil.drawRoundRectComplex(new FlxSprite(bgTitle.x, bgTitle.y + 200).makeGraphic(840, 450, FlxColor.TRANSPARENT), 0, 0, 840, 450, 0, 0, 15, 15, FlxColor.BLACK);
		bgDescription.alpha = 0.6;
		add(bgDescription);
		
		modDesc = new FlxText(bgDescription.x + 15, bgDescription.y + 15, bgDescription.width - 30, "", 24);
		modDesc.setFormat(Paths.font("vcr.ttf"), 24, FlxColor.WHITE, LEFT);
		add(modDesc);

		var myHeight = 100;
		modRestartText = new FlxText(bgDescription.x + 15, bgDescription.y + bgDescription.height - myHeight - 25, bgDescription.width - 30, Language.getPhrase('mod_restart', '* Moving or Toggling On/Off this Mod will restart the game.'), 16);
		modRestartText.setFormat(Paths.font("vcr.ttf"), 16, FlxColor.WHITE, RIGHT);
		add(modRestartText);

		bgButtons = FlxSpriteUtil.drawRoundRectComplex(new FlxSprite(bgDescription.x, bgDescription.y + bgDescription.height - myHeight).makeGraphic(840, myHeight, FlxColor.TRANSPARENT), 0, 0, 840, myHeight, 0, 0, 15, 15, FlxColor.WHITE);
		bgButtons.color = FlxColor.BLACK;
		bgButtons.alpha = 0.2;
		add(bgButtons);

		var buttonsX = bgButtons.x + 280;
		var buttonsY = bgButtons.y + 11;
		var btnSize = 78;
		var btnStep = 92;

		var button = new MenuButton(buttonsX, buttonsY, btnSize, btnSize, Paths.image('modsMenuButtons'), function() moveModToPosition(0), 54, 54); //Move to the top
		button.icon.animation.add('icon', [0]);
		button.icon.animation.play('icon', true);
		add(button);
		buttons.push(button);
		
		var button = new MenuButton(buttonsX + btnStep, buttonsY, btnSize, btnSize, Paths.image('modsMenuButtons'), function() moveModToPosition(curSelectedMod - 1), 54, 54); //Move up
		button.icon.animation.add('icon', [1]);
		button.icon.animation.play('icon', true);
		add(button);
		buttons.push(button);
		
		var button = new MenuButton(buttonsX + btnStep * 2, buttonsY, btnSize, btnSize, Paths.image('modsMenuButtons'), function() moveModToPosition(curSelectedMod + 1), 54, 54); //Move down
		button.icon.animation.add('icon', [2]);
		button.icon.animation.play('icon', true);
		add(button);
		buttons.push(button);
		
		if(modsList.all.length < 2)
		{
			for (button in buttons)
				button.enabled = false;
		}

		settingsButton = new MenuButton(buttonsX + btnStep * 3, buttonsY, btnSize, btnSize, Paths.image('modsMenuButtons'), function() //Settings
		{
			var curMod:ModItem = modsGroup.members[curSelectedMod];
			if(curMod != null && curMod.settings != null && curMod.settings.length > 0)
			{
				openSubState(new ModSettingsSubState(curMod.settings, curMod.folder, curMod.name));
			}
		}, 54, 54);

		settingsButton.icon.animation.add('icon', [3]);
		settingsButton.icon.animation.play('icon', true);
		add(settingsButton);
		buttons.push(settingsButton);

		if(modsGroup.members[curSelectedMod].settings == null || modsGroup.members[curSelectedMod].settings.length < 1)
			settingsButton.enabled = false;

		deleteButton = new MenuButton(buttonsX + btnStep * 4, buttonsY, btnSize, btnSize, Paths.image('modsMenuButtons'), function() //Delete mod
		{
			var curMod:ModItem = modsGroup.members[curSelectedMod];
			if (curMod == null || curMod.folder == null || curMod.folder.trim().length == 0 || curMod.folder == BASE_GAME_VIRTUAL_ID) return;
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
			persistentUpdate = false;
			openSubState(new DeleteModConfirmSubState(curMod.name, curMod.folder, function() deleteModFolder(curMod.folder)));
		}, 54, 54);
		deleteButton.icon.animation.add('icon', [5]);
		deleteButton.icon.animation.play('icon', true);
		deleteButton.focusChangeCallback = function(focus:Bool) {
			if (focus)
			{
				deleteButton.bg.color = 0xFFE04452;
				deleteButton.bg.alpha = 0.92;
				if (deleteButton.icon != null) deleteButton.icon.color = FlxColor.WHITE;
			}
		};
		add(deleteButton);
		buttons.push(deleteButton);

		var button = new MenuButton(buttonsX + btnStep * 5, buttonsY, btnSize, btnSize, Paths.image('modsMenuButtons'), function() //On/Off
		{
			var curMod:ModItem = modsGroup.members[curSelectedMod];
			var mod:String = curMod.folder;
			if(!modsList.disabled.contains(mod)) //Disable
			{
				modsList.enabled.remove(mod);
				modsList.disabled.push(mod);
			}
			else //Enable
			{
				if (getCompatLockReason(mod) != null)
				{
					FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
					return;
				}
				modsList.disabled.remove(mod);
				modsList.enabled.push(mod);
			}
			if (mod == BASE_GAME_VIRTUAL_ID)
			{
				ClientPrefs.data.disableBaseGameSongs = modsList.disabled.contains(mod);
				ClientPrefs.saveSettings();
				FreeplayCategoryState.invalidateCache();
				WeekData.invalidateCache();
			}
			curMod.icon.color = modsList.disabled.contains(mod) ? 0xFFFF6666 : FlxColor.WHITE;
			curMod.text.color = modsList.disabled.contains(mod) ? FlxColor.GRAY : FlxColor.WHITE;

			if(curMod.mustRestart) waitingToRestart = true;
			updateModDisplayData();
			checkToggleButtons();
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
		}, 54, 54);
		button.icon.animation.add('icon', [4]);
		button.icon.animation.play('icon', true);
		add(button);
		buttons.push(button);
		button.focusChangeCallback = function(focus:Bool) {
			if(!focus)
				button.bg.color = modsList.enabled.contains(modsGroup.members[curSelectedMod].folder) ? FlxColor.GREEN : 0xFFFF6666;
		};

		modMenuButton = new MenuButton(bgButtons.x + 14, bgButtons.y - 52, 250, 42, Language.getPhrase('open_cne_mod_menu_btn', 'MOD MENU (BETA)'), function()
		{
			var curMod:ModItem = modsGroup.members[curSelectedMod];
			if (curMod == null || curMod.folder == BASE_GAME_VIRTUAL_ID) return;
			if (modsList.disabled.contains(curMod.folder) || getCompatLockReason(curMod.folder) != null) return;
			if (!backend.CNECompact.hasCustomMenu(curMod.folder)) return;
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
			persistentUpdate = false;
			openSubState(new CneModMenuBetaSubState(curMod.name, curMod.folder, function() {
				saveTxt();
				backend.CNECompact.launchModMenu(curMod.folder);
			}));
		});
		modMenuButton.bg.color = 0xFF284673;
		modMenuButton.focusChangeCallback = function(focus:Bool) {
			if (!focus)
			{
				modMenuButton.bg.color = 0xFF284673;
				modMenuButton.bg.alpha = 0.88;
			}
			else
			{
				modMenuButton.bg.color = 0xFF3B6AB0;
				modMenuButton.bg.alpha = 0.96;
			}
		};
		modMenuButton.visible = false;
		modMenuButton.enabled = false;
		add(modMenuButton);

		if(modsList.all.length < 1)
		{
			for (btn in buttons) btn.enabled = false;
			button.focusChangeCallback = null;
		}
		
		add(bgList);
		add(modsGroup);

		#if mobile
		_listScrollTrack = new FlxSprite(bgList.x + bgList.width - 7, bgList.y + 8).makeGraphic(4, Std.int(bgList.height - 16), FlxColor.WHITE);
		_listScrollTrack.alpha = 0.14;
		_listScrollTrack.visible = false;
		add(_listScrollTrack);

		_listScrollThumb = new FlxSprite(bgList.x + bgList.width - 7, bgList.y + 8).makeGraphic(4, 1, 0xFFA9C2F5);
		_listScrollThumb.origin.set(0, 0);
		_listScrollThumb.alpha = 0.55;
		_listScrollThumb.visible = false;
		add(_listScrollThumb);

		mobileBackBtn = new mobile.TouchPillButton(bgTitle.x + bgTitle.width - 136, bgTitle.y + 14, 120, 38, '← BACK', exitModsMenu, 0xFFE5484D, 15);
		add(mobileBackBtn);
		#end

		// mod search bar tucked in the left area of bgButtons
		var sbX:Float = bgButtons.x + 14;
		var sbW = 250;
		var sbY:Float = bgButtons.y + 42;
		var sbH = 40;

		var searchLbl = new FlxText(sbX + 2, bgButtons.y + 18, 170, Language.getPhrase('mods_search_label', 'SEARCH MODS'), 14);
		searchLbl.setFormat(Paths.font("vcr.ttf"), 14, 0xFFD0DCF5, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		searchLbl.borderSize = 1.5;
		add(searchLbl);

		searchCountTxt = new FlxText(sbX + sbW - 114, bgButtons.y + 18, 112, '${modsList.all.length}', 14);
		searchCountTxt.setFormat(Paths.font("vcr.ttf"), 14, 0xFFFFE048, RIGHT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		searchCountTxt.borderSize = 1.5;
		add(searchCountTxt);

		searchBorder = new FlxSprite(sbX, sbY).makeGraphic(sbW, sbH, 0xFF334166);
		searchBorder.alpha = 0.92;
		add(searchBorder);

		searchBG = new FlxSprite(sbX + 2, sbY + 2).makeGraphic(sbW - 4, sbH - 4, 0xFF0E121D);
		searchBG.alpha = 0.90;
		add(searchBG);

		searchIconSpr = new FlxSprite(sbX + sbW - 28, sbY + 11).loadGraphic(FreeplayState.searchGfx(18, 0xFFA5B8E0));
		add(searchIconSpr);

		searchInput = new PsychUIInputText(sbX + 10, sbY + 10, sbW - 56, '', 17);
		searchInput.bg.visible = false;
		searchInput.behindText.visible = false;
		searchInput.textObj.font = Paths.font("vcr.ttf");
		searchInput.textObj.color = FlxColor.WHITE;
		searchInput.caret.color = FlxColor.WHITE;
		searchInput.onChange = function(oldText:String, newText:String) {
			applyModSearch(newText);
		};
		add(searchInput);

		searchPlaceholder = new FlxText(sbX + 10, sbY + 10, sbW - 56, Language.getPhrase('mods_search_placeholder', 'Search mods...'), 17);
		searchPlaceholder.setFormat(Paths.font("vcr.ttf"), 17, FlxColor.WHITE, LEFT);
		searchPlaceholder.alpha = 0.52;
		add(searchPlaceholder);

		searchClearBtn = new FlxText(sbX + sbW - 54, sbY + 8, 24, 'X', 19);
		searchClearBtn.setFormat(Paths.font("vcr.ttf"), 19, FlxColor.WHITE, CENTER);
		searchClearBtn.visible = false;
		add(searchClearBtn);

		noSearchMatchesTxt = new FlxText(bgList.x + 16, bgList.y + bgList.height * 0.5 - 16, bgList.width - 32, Language.getPhrase('mods_search_empty', 'No matching mods.'), 18);
		noSearchMatchesTxt.setFormat(Paths.font("vcr.ttf"), 18, 0xFFD0D8EC, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		noSearchMatchesTxt.borderSize = 1.5;
		noSearchMatchesTxt.visible = false;
		add(noSearchMatchesTxt);

		_lastControllerMode = controls.controllerMode;

		changeSelectedMod();
		super.create();
		MusicBeatState.ensureMouseCursorAlive(true);

		#if android
		if ((pendingExternalImport || backend.ModImporter.hasPendingExternalArchive()) && mobile.StorageUtil.hasStoragePermission())
		{
			pendingExternalImport = false;
			startExternalImportFlow();
		}
		#end
	}
	
	var nextAttempt:Float = 1;
	var holdingMod:Bool = false;
	var mouseOffsets:FlxPoint = new FlxPoint();
	var holdingElapsed:Float = 0;
	var gottaClickAgain:Bool = false;

	var holdTime:Float = 0;

	override function update(elapsed:Float)
	{
		#if android
		if (subState == null && mobile.StorageUtil.hasStoragePermission() && (pendingExternalImport || backend.ModImporter.hasPendingExternalArchive()))
		{
			pendingExternalImport = false;
			startExternalImportFlow();
			super.update(elapsed);
			return;
		}
		#end
		var isSearching:Bool = (searchInput != null && PsychUIInputText.focusOn == searchInput);
		if (searchInput != null)
		{
			if (searchPlaceholder != null) searchPlaceholder.visible = (!isSearching && searchInput.text.length == 0);
			if (searchClearBtn != null) searchClearBtn.visible = (searchInput.text.length > 0);
			if (searchBorder != null) searchBorder.color = isSearching ? 0xFF66CCFF : 0xFF334166;

			if (!isSearching && FlxG.keys.pressed.CONTROL && FlxG.keys.justPressed.F)
			{
				PsychUIInputText.focusOn = searchInput;
				isSearching = true;
			}

			if (FlxG.mouse.justPressed)
			{
				if (searchClearBtn != null && searchClearBtn.visible && FlxG.mouse.overlaps(searchClearBtn))
				{
					searchInput.text = '';
					applyModSearch('');
					PsychUIInputText.focusOn = null;
					isSearching = false;
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.45);
					super.update(elapsed);
					return;
				}
				else if (searchBG != null && FlxG.mouse.overlaps(searchBG))
				{
					PsychUIInputText.focusOn = searchInput;
					isSearching = true;
					super.update(elapsed);
					return;
				}
				else if (isSearching)
				{
					PsychUIInputText.focusOn = null;
					isSearching = false;
				}
			}

			if (isSearching)
			{
				if (FlxG.keys.justPressed.ENTER || FlxG.keys.justPressed.ESCAPE)
				{
					PsychUIInputText.focusOn = null;
					isSearching = false;
				}
				else if (FlxG.keys.justPressed.DOWN)
				{
					changeSelectedMod(1);
				}
				else if (FlxG.keys.justPressed.UP)
				{
					changeSelectedMod(-1);
				}
				else if (FlxG.mouse.wheel != 0)
				{
					changeSelectedMod(-FlxG.mouse.wheel, true);
				}
				super.update(elapsed);
				return;
			}
		}

		#if mobile
		if (mobileBackBtn != null && mobileBackBtn.overlapsPointer())
		{
			super.update(elapsed);
			return;
		}
		#end

		if((controls.BACK #if android || FlxG.android.justReleased.BACK #end) && hoveringOnMods)
		{
			exitModsMenu();
			return;
		}

		if(FlxG.mouse.justMoved || FlxG.mouse.justPressed)
		{
			controls.controllerMode = false;
			MusicBeatState.ensureMouseCursorAlive(true);
		}
		
		if(controls.controllerMode != _lastControllerMode)
		{
			if(controls.controllerMode) FlxG.mouse.visible = false;
			_lastControllerMode = controls.controllerMode;
		}

		if(controls.UI_DOWN_R || controls.UI_UP_R) holdTime = 0;

		if(modsList.all.length > 0)
		{
			if(controls.controllerMode && holdingMod)
			{
				holdingMod = false;
				holdingElapsed = 0;
				updateItemPositions();
			}

			var lastMode = hoveringOnMods;
			if(modsList.all.length > 1)
			{
				#if mobile
				if (FlxG.mouse.justPressed && bgList != null && FlxG.mouse.overlaps(bgList))
				{
					_listSwipeActive = true;
					_listSwipeStartY = FlxG.mouse.y;
					_listSwipeLastY = FlxG.mouse.y;
					_listSwipeAccum = 0;
					_listSwipeMoved = false;
					_listSwipeTapMod = -1;
					if (isSearchActive())
					{
						var fMin = Std.int(Math.max(0, filteredCenter - 2));
						var fMax = Std.int(Math.min(filteredIndices.length - 1, Math.max(4, filteredCenter + 2)));
						for (fi in fMin...(fMax + 1))
						{
							var realIdx:Int = filteredIndices[fi];
							var mod = modsGroup.members[realIdx];
							if (mod != null && mod.visible && FlxG.mouse.overlaps(mod))
							{
								_listSwipeTapMod = realIdx;
								break;
							}
						}
					}
					else
					{
						for (i in centerMod-2...centerMod+3)
						{
							var mod = modsGroup.members[i];
							if (mod != null && mod.visible && FlxG.mouse.overlaps(mod))
							{
								_listSwipeTapMod = i;
								break;
							}
						}
					}
				}
				if (_listSwipeActive)
				{
					if (FlxG.mouse.pressed)
					{
						var dy:Float = FlxG.mouse.y - _listSwipeLastY;
						_listSwipeLastY = FlxG.mouse.y;
						if (!_listSwipeMoved && Math.abs(FlxG.mouse.y - _listSwipeStartY) >= 16)
							_listSwipeMoved = true;
						if (_listSwipeMoved)
						{
							_listSwipeAccum += dy;
							while (_listSwipeAccum <= -56)
							{
								_listSwipeAccum += 56;
								scrollModList(1);
							}
							while (_listSwipeAccum >= 56)
							{
								_listSwipeAccum -= 56;
								scrollModList(-1);
							}
						}
					}
					else
					{
						if (!_listSwipeMoved && _listSwipeTapMod >= 0 && _listSwipeTapMod < modsGroup.members.length)
						{
							hoveringOnMods = true;
							var button = getButton();
							button.ignoreCheck = button.onFocus = false;
							curSelectedMod = _listSwipeTapMod;
							changeSelectedMod();
							gottaClickAgain = false;
						}
						_listSwipeActive = false;
						_listSwipeMoved = false;
						_listSwipeAccum = 0;
						_listSwipeTapMod = -1;
					}
				}
				#else
				if(FlxG.mouse.justPressed)
				{
					var clickedMod = false;
					if (isSearchActive())
					{
						var fMin = Std.int(Math.max(0, filteredCenter - 2));
						var fMax = Std.int(Math.min(filteredIndices.length - 1, Math.max(4, filteredCenter + 2)));
						for (fi in fMin...(fMax + 1))
						{
							var realIdx:Int = filteredIndices[fi];
							var mod = modsGroup.members[realIdx];
							if (mod != null && mod.visible && FlxG.mouse.overlaps(mod))
							{
								clickedMod = true;
								hoveringOnMods = true;
								var button = getButton();
								button.ignoreCheck = button.onFocus = false;
								curSelectedMod = realIdx;
								changeSelectedMod();
								break;
							}
						}
					}
					else
					{
						for (i in centerMod-2...centerMod+3)
						{
							var mod = modsGroup.members[i];
							if(mod != null && mod.visible && FlxG.mouse.overlaps(mod))
							{
								clickedMod = true;
								hoveringOnMods = true;
								var button = getButton();
								button.ignoreCheck = button.onFocus = false;
								mouseOffsets.x = FlxG.mouse.x - mod.x;
								mouseOffsets.y = FlxG.mouse.y - mod.y;
								curSelectedMod = i;
								changeSelectedMod();
								break;
							}
						}
					}
					if(clickedMod)
					{
						hoveringOnMods = true;
						var button = getButton();
						button.ignoreCheck = button.onFocus = false;
						gottaClickAgain = false;
					}
				}
				#end

				if(hoveringOnMods)
				{
					var shiftMult:Int = (FlxG.keys.pressed.SHIFT || FlxG.gamepads.anyPressed(LEFT_SHOULDER) || FlxG.gamepads.anyPressed(RIGHT_SHOULDER)) ? 4 : 1;
					if(controls.UI_DOWN_P)
						changeSelectedMod(shiftMult);
					else if(controls.UI_UP_P)
						changeSelectedMod(-shiftMult);
					else if(FlxG.mouse.wheel != 0)
						changeSelectedMod(-FlxG.mouse.wheel * shiftMult, true);
					else if(FlxG.keys.justPressed.HOME || FlxG.keys.justPressed.END ||
						FlxG.gamepads.anyJustPressed(LEFT_TRIGGER) || FlxG.gamepads.anyJustPressed(RIGHT_TRIGGER))
					{
						var goEnd = (FlxG.keys.justPressed.END || FlxG.gamepads.anyJustPressed(RIGHT_TRIGGER));
						if (isSearchActive())
						{
							if (filteredIndices.length > 0)
								curSelectedMod = goEnd ? filteredIndices[filteredIndices.length - 1] : filteredIndices[0];
						}
						else
						{
							curSelectedMod = goEnd ? (modsList.all.length - 1) : 0;
						}
						changeSelectedMod();
					}
					else if(controls.UI_UP || controls.UI_DOWN)
					{
						var lastHoldTime:Float = holdTime;
						holdTime += elapsed;
						if(holdTime > 0.5 && Math.floor(lastHoldTime * 8) != Math.floor(holdTime * 8)) changeSelectedMod(shiftMult * (controls.UI_UP ? -1 : 1));
					}
					#if !mobile
					else if(!isSearchActive() && FlxG.mouse.pressed && !gottaClickAgain)
					{
						var curMod:ModItem = modsGroup.members[curSelectedMod];
						if(curMod != null)
						{
							if(!holdingMod && FlxG.mouse.justMoved && FlxG.mouse.overlaps(curMod)) holdingMod = true;

							if(holdingMod)
							{
								var moved = false;
								for (i in centerMod-2...centerMod+3)
								{
									var mod = modsGroup.members[i];
									if(mod != null && mod.visible && FlxG.mouse.overlaps(mod) && curSelectedMod != i)
									{
										moveModToPosition(i);
										moved = true;
										break;
									}
								}
								
								if(!moved)
								{
									var factor:Float = -1;
									if(FlxG.mouse.y < bgList.y)
										factor = Math.abs(Math.max(0.2, Math.min(0.5, 0.5 - (bgList.y - FlxG.mouse.y) / 100)));
									else if(FlxG.mouse.y > bgList.y + bgList.height)
										factor = Math.abs(Math.max(0.2, Math.min(0.5, 0.5 - (FlxG.mouse.y - bgList.y - bgList.height) / 100)));
		
									if(factor >= 0)
									{
										holdingElapsed += elapsed;
										if(holdingElapsed >= factor)
										{
											holdingElapsed = 0;
											var newPos = curSelectedMod;
											if(FlxG.mouse.y < bgList.y) newPos--;
											else newPos++;
											moveModToPosition(Std.int(Math.max(0, Math.min(modsGroup.length - 1, newPos))));
										}
									}
								}
								curMod.x = FlxG.mouse.x - mouseOffsets.x;
								curMod.y = FlxG.mouse.y - mouseOffsets.y;
							}
						}
						
					}
					else if(FlxG.mouse.justReleased && holdingMod)
					{
						holdingMod = false;
						holdingElapsed = 0;
						updateItemPositions();
					}
					#end
				}
			}

			if(lastMode == hoveringOnMods)
			{
				if(hoveringOnMods)
				{
					if(controls.UI_RIGHT_P)
					{
						hoveringOnMods = false;
						var button = getButton();
						button.ignoreCheck = button.onFocus = false;
						curSelectedButton = 0;
						changeSelectedButton();
					}
				}
				else 
				{
					if(controls.BACK #if android || FlxG.android.justReleased.BACK #end)
					{
						hoveringOnMods = true;
						var button = getButton();
						button.ignoreCheck = button.onFocus = false;
						changeSelectedMod();
					}
					else if(controls.ACCEPT)
					{
						var button = getButton();
						if(button.onClick != null) button.onClick();
					}
					else if(curSelectedButton < 0)
					{
						if(controls.UI_UP_P)
						{
							switch(curSelectedButton)
							{
								case -2:
									curSelectedMod = 0;
									hoveringOnMods = true;
									var button = getButton();
									button.ignoreCheck = button.onFocus = false;
									changeSelectedMod();
								case -1:
									changeSelectedButton(-1);
								case -3:
									changeSelectedButton(2);
							}
						}
						else if(controls.UI_DOWN_P)
						{
							switch(curSelectedButton)
							{
								case -2:
									changeSelectedButton(1);
								case -1:
									changeSelectedButton(-2);
								case -3:
									curSelectedMod = 0;
									hoveringOnMods = true;
									var button = getButton();
									button.ignoreCheck = button.onFocus = false;
									changeSelectedMod();
							}
						}
						else if(controls.UI_RIGHT_P)
						{
							var button = getButton();
							button.ignoreCheck = button.onFocus = false;
							curSelectedButton = 0;
							changeSelectedButton();
						}
					}
					else if(controls.UI_LEFT_P)
						changeSelectedButton(-1);
					else if(controls.UI_RIGHT_P)
						changeSelectedButton(1);
				}
			}
		}
		else
		{
			noModsSine += 180 * elapsed;
			noModsTxt.alpha = 1 - Math.sin((Math.PI * noModsSine) / 180);
			
			// Keep refreshing mods list every second until you add a mod or grant storage permission
			nextAttempt -= elapsed;
			if(nextAttempt < 0)
			{
				nextAttempt = 1;
				#if android
				if (mobile.StorageUtil.refreshIfPermissionGranted())
				{
					reload();
					super.update(elapsed);
					return;
				}
				#end
				@:privateAccess
				Mods.updateModList();
				backend.NoteSkinUtil.clearCache();
				modsList = Mods.parseList();
				if(modsList.all.length > 0)
				{
					trace('mod(s) found! reloading');
					reload();
				}
			}
		}
		super.update(elapsed);
	}

	function changeSelectedButton(add:Int = 0)
	{
		var max = (modMenuButton != null && modMenuButton.visible && modMenuButton.enabled) ? buttons.length : (buttons.length - 1);
		
		var button = getButton();
		button.ignoreCheck = button.onFocus = false;

		curSelectedButton += add;
		if(curSelectedButton < -3)
			curSelectedButton = -3;
		else if(curSelectedButton > max)
			curSelectedButton = max;

		var button = getButton();
		button.ignoreCheck = button.onFocus = true;

		var curMod:ModItem = modsGroup.members[curSelectedMod];
		if(curMod != null) curMod.selectBg.visible = false;
		if(curSelectedButton < 0)
		{
			bgButtons.color = FlxColor.BLACK;
			bgButtons.alpha = 0.2;
		}
		else
		{
			bgButtons.color = FlxColor.WHITE;
			bgButtons.alpha = 0.8;
		}

		FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
	}

	function getButton()
	{
		switch(curSelectedButton)
		{
			case -3: return buttonImportMod;
			case -2: return buttonReload;
			case -1: return buttonEnableAll.enabled ? buttonEnableAll : buttonDisableAll;
		}

		if(modsList.all.length < 1) return buttonReload; //prevent possible crash from my irresponsibility
		if(curSelectedButton == buttons.length && modMenuButton != null && modMenuButton.visible && modMenuButton.enabled)
			return modMenuButton;
		return buttons[Std.int(Math.max(0, Math.min(buttons.length-1, curSelectedButton)))];
	}

	inline function isSearchActive():Bool
		return _searchQuery != null && _searchQuery.trim().length > 0;

	function applyModSearch(query:String)
	{
		_searchQuery = (query != null) ? query : '';
		var q = _searchQuery.trim().toLowerCase();

		if (q.length == 0)
		{
			filteredIndices = [];
			if (noSearchMatchesTxt != null) noSearchMatchesTxt.visible = false;
			if (searchCountTxt != null) searchCountTxt.text = '${modsList.all.length}';
			if (modsGroup != null && modsGroup.length > 0)
			{
				curSelectedMod = Std.int(Math.max(0, Math.min(modsGroup.length - 1, curSelectedMod)));
				centerMod = Std.int(Math.max(2, Math.min(Math.max(2, modsGroup.length - 3), curSelectedMod)));
				updateModDisplayData();
				updateItemPositions();
			}
			return;
		}

		var matches:Array<{idx:Int, rank:Int}> = [];
		for (i in 0...modsGroup.members.length)
		{
			var m = modsGroup.members[i];
			if (m == null) continue;
			var nm:String = m.name != null ? m.name.toLowerCase() : '';
			var fl:String = m.folder != null ? m.folder.toLowerCase() : '';
			var rank = -1;
			if (nm == q || fl == q) rank = 0;
			else if (nm.startsWith(q) || fl.startsWith(q)) rank = 1;
			else if (nm.contains(q) || fl.contains(q)) rank = 2;
			if (rank >= 0) matches.push({idx: i, rank: rank});
		}
		matches.sort((a, b) -> (a.rank != b.rank) ? (a.rank - b.rank) : (a.idx - b.idx));
		filteredIndices = [for (m in matches) m.idx];

		if (searchCountTxt != null)
			searchCountTxt.text = '${filteredIndices.length}/${modsList.all.length}';
		if (noSearchMatchesTxt != null)
			noSearchMatchesTxt.visible = (filteredIndices.length == 0);

		if (filteredIndices.length > 0)
		{
			var fPos:Int = filteredIndices.indexOf(curSelectedMod);
			if (fPos < 0)
			{
				curSelectedMod = filteredIndices[0];
				fPos = 0;
			}
			filteredCenter = Std.int(Math.max(2, Math.min(Math.max(2, filteredIndices.length - 3), fPos)));
			updateModDisplayData();
		}
		updateItemPositions();
	}

	function changeSelectedMod(add:Int = 0, isMouseWheel:Bool = false)
	{
		if (isSearchActive())
		{
			if (filteredIndices.length < 1) return;
			if (hoveringOnMods)
			{
				var button = getButton();
				button.ignoreCheck = button.onFocus = false;
			}
			var fPos:Int = filteredIndices.indexOf(curSelectedMod);
			if (fPos < 0) fPos = 0;
			var nextPos = Std.int(Math.max(0, Math.min(filteredIndices.length - 1, fPos + add)));
			curSelectedMod = filteredIndices[nextPos];
			holdingMod = false;
			holdingElapsed = 0;
			gottaClickAgain = true;
			updateModDisplayData();
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
			if (hoveringOnMods)
			{
				var curMod:ModItem = modsGroup.members[curSelectedMod];
				if (curMod != null) curMod.selectBg.visible = true;
				bgButtons.color = FlxColor.BLACK;
				bgButtons.alpha = 0.2;
			}
			return;
		}

		var max = modsList.all.length - 1;
		if(max < 0) return;

		if(hoveringOnMods)
		{
			var button = getButton();
			button.ignoreCheck = button.onFocus = false;
		}

		var lastSelected = curSelectedMod;
		curSelectedMod += add;

		var limited = false;
		if(curSelectedMod < 0)
		{
			curSelectedMod = 0;
			limited = true;
		}
		else if(curSelectedMod > max)
		{
			curSelectedMod = max;
			limited = true;
		}
		
		if(!isMouseWheel && limited && Math.abs(add) == 1)
		{
			if(add < 0) // pressed up on first mod
			{
				curSelectedMod = lastSelected;
				hoveringOnMods = false;
				curSelectedButton = -1;
				changeSelectedButton();
				return;
			}
			else // pressed down on last mod
			{
				curSelectedMod = lastSelected;
				hoveringOnMods = false;
				curSelectedButton = -2;
				changeSelectedButton();
				return;
			}
		}
		
		holdingMod = false;
		holdingElapsed = 0;
		gottaClickAgain = true;
		updateModDisplayData();
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
		
		if(hoveringOnMods)
		{
			var curMod:ModItem = modsGroup.members[curSelectedMod];
			if(curMod != null) curMod.selectBg.visible = true;
			bgButtons.color = FlxColor.BLACK;
			bgButtons.alpha = 0.2;
		}
	}

	function updateModDisplayData()
	{
		var curMod:ModItem = modsGroup.members[curSelectedMod];
		if(curMod == null) return;

		FlxTween.cancelTweensOf(bg);
		FlxTween.color(bg, 1, bg.color, curMod.bgColor);

		if (isSearchActive())
		{
			var fPos:Int = filteredIndices.indexOf(curSelectedMod);
			if (fPos >= 0 && Math.abs(filteredCenter - fPos) > 2)
			{
				if (filteredCenter < fPos) filteredCenter = fPos - 2;
				else filteredCenter = fPos + 2;
			}
		}
		else if(Math.abs(centerMod - curSelectedMod) > 2)
		{
			if(centerMod < curSelectedMod)
				centerMod = curSelectedMod - 2;
			else centerMod = curSelectedMod + 2;
		}
		updateItemPositions();

		if (curMod.folder == BASE_GAME_VIRTUAL_ID)
		{
			icon.loadGraphic(curMod.icon.graphic, true, 150, 150);
			icon.scale.set(1, 1);
			icon.updateHitbox();
			icon.antialiasing = curMod.icon.antialiasing;
			icon.animation.add("icon", [0], 1, false);
			icon.animation.play("icon", true);
		}
		else if(curMod.totalFrames > 0)
		{
			icon.loadGraphic(curMod.icon.graphic, true, 150, 150);
			icon.scale.set(1, 1);
			icon.updateHitbox();
			icon.antialiasing = curMod.icon.antialiasing;
			icon.animation.add("icon", [for (i in 0...curMod.totalFrames) i], curMod.iconFps);
			icon.animation.play("icon");
			icon.animation.curAnim.curFrame = curMod.icon.animation.curAnim.curFrame;
		}
		else
		{
			icon.loadGraphic(curMod.icon.graphic);
			var maxDim = Math.max(icon.frameWidth, icon.frameHeight);
			var fitScale:Float = (maxDim > 0) ? (150.0 / maxDim) : 1.0;
			icon.scale.set(fitScale, fitScale);
			icon.updateHitbox();
			icon.antialiasing = curMod.icon.antialiasing;
		}

		if(modName.scaleX != 0.8) modName.setScale(0.8);
		modName.text = curMod.name;
		var newScale = Math.min(620 / (modName.width / 0.8), 0.8);
		modName.setScale(newScale, Math.min(newScale * 1.35, 0.8));
		modName.y = modNameInitialY - (modName.height / 2);
		modRestartText.visible = curMod.mustRestart;
		var lockedReason:String = getCompatLockReason(curMod.folder);
		modDesc.text = (lockedReason != null)
			? ('[DISABLED - ' + lockedReason + ']\n' + curMod.desc)
			: curMod.desc;

		var isVirtualBase = (curMod.folder == BASE_GAME_VIRTUAL_ID);
		var canReorderReal = (!isVirtualBase && modsList.all.length >= 3);
		if (buttons.length >= 3)
		{
			buttons[0].enabled = canReorderReal;
			buttons[1].enabled = canReorderReal;
			buttons[2].enabled = canReorderReal;
		}
		if (deleteButton != null)
			deleteButton.enabled = !isVirtualBase;
		for (button in buttons) if(button.focusChangeCallback != null) button.focusChangeCallback(button.onFocus);
		settingsButton.enabled = (!isVirtualBase && curMod.settings != null && curMod.settings.length > 0);
		if (modMenuButton != null)
		{
			var canOpenCneMenu:Bool = (!isVirtualBase && !modsList.disabled.contains(curMod.folder)
				&& lockedReason == null && backend.CNECompact.hasCustomMenu(curMod.folder));
			modMenuButton.visible = canOpenCneMenu;
			modMenuButton.enabled = canOpenCneMenu;
			if (canOpenCneMenu && modMenuButton.focusChangeCallback != null)
				modMenuButton.focusChangeCallback(modMenuButton.onFocus);
			if (!canOpenCneMenu && !hoveringOnMods && curSelectedButton == buttons.length)
			{
				curSelectedButton = buttons.length - 1;
				changeSelectedButton();
			}
		}
	}

	var centerMod:Int = 2;
	function exitModsMenu()
	{
		if (_exiting) return;
		_exiting = true;
		saveTxt();

		FlxG.sound.play(Paths.sound('cancelMenu'));
		if(waitingToRestart)
		{
			TitleState.initialized = false;
			TitleState.closedState = false;
			if (FlxG.sound.music != null) FlxG.sound.music.fadeOut(0.3);
			if(FreeplayState.vocals != null)
			{
				FreeplayState.vocals.fadeOut(0.3);
				FreeplayState.vocals = null;
			}
			FlxG.camera.fade(FlxColor.BLACK, 0.5, false, FlxG.resetGame, false);
		}
		else MusicBeatState.switchState(new MainMenuState());

		persistentUpdate = false;
		FlxG.autoPause = ClientPrefs.data.autoPause;
		FlxG.mouse.visible = false;
	}

	#if mobile
	function scrollModList(step:Int)
	{
		if (isSearchActive())
		{
			if (filteredIndices.length <= 5) return;
			var maxC:Int = Std.int(Math.max(2, filteredIndices.length - 3));
			var nextC:Int = Std.int(Math.max(2, Math.min(maxC, filteredCenter + step)));
			if (nextC != filteredCenter)
			{
				filteredCenter = nextC;
				updateItemPositions();
			}
		}
		else
		{
			if (modsList.all.length <= 5) return;
			var maxC:Int = Std.int(Math.max(2, modsList.all.length - 3));
			var nextC:Int = Std.int(Math.max(2, Math.min(maxC, centerMod + step)));
			if (nextC != centerMod)
			{
				centerMod = nextC;
				updateItemPositions();
			}
		}
	}

	function updateListScrollbar()
	{
		if (_listScrollTrack == null || _listScrollThumb == null || bgList == null)
			return;
		var total:Int = isSearchActive() ? filteredIndices.length : modsList.all.length;
		if (total <= 5)
		{
			_listScrollTrack.visible = false;
			_listScrollThumb.visible = false;
			return;
		}
		var curC:Int = isSearchActive() ? filteredCenter : centerMod;
		var minVis:Float = Math.max(0, Math.min(curC - 2, total - 5));
		var trackH:Float = bgList.height - 16;
		var thumbH:Float = Math.max(32, Math.round(trackH * (5.0 / total)));
		var ratio:Float = minVis / (total - 5);
		_listScrollTrack.visible = true;
		_listScrollThumb.visible = true;
		_listScrollThumb.scale.set(1, thumbH);
		_listScrollThumb.y = bgList.y + 8 + ratio * (trackH - thumbH);
	}
	#end

	function updateItemPositions()
	{
		if (isSearchActive())
		{
			for (mod in modsGroup.members)
				if (mod != null) { mod.visible = false; mod.selectBg.visible = false; }

			if (filteredIndices.length == 0)
			{
				#if mobile updateListScrollbar(); #end
				return;
			}
			var maxVis = Std.int(Math.min(filteredIndices.length - 1, Math.max(4, filteredCenter + 2)));
			var minVis = Std.int(Math.max(0, Math.min(filteredCenter - 2, maxVis - 4)));
			for (fi in minVis...(maxVis + 1))
			{
				var realIdx:Int = filteredIndices[fi];
				var mod = modsGroup.members[realIdx];
				if (mod == null) continue;
				mod.visible = true;
				mod.x = bgList.x + 5;
				mod.y = bgList.y + (86 * (fi - minVis)) + 5;
				mod.alpha = (realIdx == curSelectedMod) ? 1.0 : 0.6;
				mod.selectBg.visible = (realIdx == curSelectedMod && hoveringOnMods);
			}
			#if mobile updateListScrollbar(); #end
			return;
		}

		var maxVisible = Math.max(4, centerMod + 2);
		var minVisible = Math.max(0, centerMod - 2);
		for (i => mod in modsGroup.members)
		{
			if(mod == null)
			{
				trace('Mod #$i is null, maybe it was ' + modsList.all[i]);
				continue;
			}

			mod.visible = (i >= minVisible && i <= maxVisible);
			mod.x = bgList.x + 5;
			mod.y = bgList.y + (86 * (i - centerMod + 2)) + 5;
			
			mod.alpha = 0.6;
			if(i == curSelectedMod) mod.alpha = 1;
			mod.selectBg.visible = (i == curSelectedMod && hoveringOnMods);
		}
		#if mobile updateListScrollbar(); #end
	}

	var waitingToRestart:Bool = false;
	function moveModToPosition(?mod:String = null, position:Int = 0)
	{
		if(mod == null) mod = modsList.all[curSelectedMod];
		if (mod == BASE_GAME_VIRTUAL_ID) return;
		var minPos:Int = (modsList.all.length > 0 && modsList.all[0] == BASE_GAME_VIRTUAL_ID) ? 1 : 0;
		if (modsList.all.length <= minPos + 1) return;
		if(position >= modsList.all.length) position = minPos;
		else if(position < minPos) position = modsList.all.length - 1;

		trace('Moved mod $mod to position $position');
		var id:Int = modsList.all.indexOf(mod);
		if(position == id) return;

		var curMod:ModItem = modsGroup.members[id];
		if(curMod == null) return;

		if(curMod.mustRestart || modsGroup.members[position].mustRestart) waitingToRestart = true;

		modsGroup.remove(curMod, true);
		modsList.all.remove(mod);
		//if(position > id) position--;
		modsGroup.insert(position, curMod);
		modsList.all.insert(position, mod);

		curSelectedMod = position;
		if (isSearchActive())
			applyModSearch(_searchQuery);
		else
		{
			updateModDisplayData();
			updateItemPositions();
		}
		
		if(!hoveringOnMods)
		{
			var curMod:ModItem = modsGroup.members[curSelectedMod];
			if(curMod != null) curMod.selectBg.visible = false;
		}
		FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
	}

	function checkToggleButtons()
	{
		buttonEnableAll.visible = true;
		buttonDisableAll.visible = true;
		var realDis = 0;
		for (m in modsList.disabled) if (m != BASE_GAME_VIRTUAL_ID) realDis++;
		var realEn = 0;
		for (m in modsList.enabled) if (m != BASE_GAME_VIRTUAL_ID) realEn++;
		buttonEnableAll.enabled = realDis > 0;
		buttonDisableAll.enabled = realEn > 0;
	}

	override function closeSubState()
	{
		persistentUpdate = true;
		super.closeSubState();
	}

	function startExternalImportFlow()
	{
		#if android
		if (!mobile.StorageUtil.hasStoragePermission())
		{
			mobile.StorageUtil.requestStoragePermissions(true);
			return;
		}
		var modal = new substates.ImportModConfirmSubState(substates.ImportModConfirmSubState.ImportModalMode.WAITING_PICKER, null, onModImported, true);
		persistentUpdate = false;
		openSubState(modal);
		#end
	}

	function startImportModFlow()
	{
		#if android
		if (!mobile.StorageUtil.hasStoragePermission())
		{
			mobile.StorageUtil.requestStoragePermissions(true);
			return;
		}
		var modal = new substates.ImportModConfirmSubState(substates.ImportModConfirmSubState.ImportModalMode.WAITING_PICKER, null, onModImported);
		persistentUpdate = false;
		openSubState(modal);
		backend.ModImporter.startPicker(null, null, function(err:String) {
			modal.showError(err);
		});
		#elseif desktop
		backend.ModImporter.startPicker(
			function(pickedPath:String) {
				var modal = new substates.ImportModConfirmSubState(substates.ImportModConfirmSubState.ImportModalMode.INSPECTING, pickedPath, onModImported);
				persistentUpdate = false;
				openSubState(modal);
			},
			function() {},
			function(err:String) {
				var modal = new substates.ImportModConfirmSubState(substates.ImportModConfirmSubState.ImportModalMode.ERROR(err), null, onModImported);
				persistentUpdate = false;
				openSubState(modal);
			}
		);
		#elseif ios
		var modal = new substates.ImportModConfirmSubState(
			substates.ImportModConfirmSubState.ImportModalMode.ERROR('Use the URL/GameBanana Downloader or place .zip mods in Documents/.UliEngine/mods/.'),
			null,
			onModImported
		);
		persistentUpdate = false;
		openSubState(modal);
		#end
	}

	function onModImported(importedFolder:String)
	{
		Mods.updatedOnState = false;
		Mods.parseList();
		Mods.loadTopMod();
		FreeplayCategoryState.invalidateCache();
		FlxTransitionableState.skipNextTransIn = true;
		FlxTransitionableState.skipNextTransOut = true;
		MusicBeatState.switchState(new ModsMenuState(importedFolder));
	}

	static function deleteDirectoryRecursive(dirPath:String)
	{
		#if sys
		if (dirPath == null || dirPath.length == 0 || !FileSystem.exists(dirPath)) return;
		if (!FileSystem.isDirectory(dirPath))
		{
			try FileSystem.deleteFile(dirPath) catch (_:Dynamic) {}
			return;
		}
		try
		{
			for (entry in FileSystem.readDirectory(dirPath))
			{
				var child = haxe.io.Path.join([dirPath, entry]);
				if (FileSystem.isDirectory(child))
					deleteDirectoryRecursive(child);
				else
					try FileSystem.deleteFile(child) catch (_:Dynamic) {}
			}
		}
		catch (_:Dynamic) {}
		try FileSystem.deleteDirectory(dirPath) catch (_:Dynamic) {}
		#end
	}

	function deleteModFolder(folder:String)
	{
		if (folder == null || folder == BASE_GAME_VIRTUAL_ID) return;
		var cleanFolder = folder.trim();
		if (cleanFolder.length == 0 || cleanFolder == '.' || cleanFolder == '..'
			|| cleanFolder.indexOf('/') >= 0 || cleanFolder.indexOf('\\') >= 0)
			return;

		#if sys
		var targetDir:String = Paths.mods(cleanFolder);
		if (FileSystem.exists(targetDir))
			deleteDirectoryRecursive(targetDir);
		#end

		if (Mods.currentModDirectory == cleanFolder)
			Mods.currentModDirectory = '';

		var nextFolder:String = null;
		var idx:Int = modsList.all.indexOf(cleanFolder);
		modsList.all.remove(cleanFolder);
		modsList.enabled.remove(cleanFolder);
		modsList.disabled.remove(cleanFolder);
		if (modsList.all.length > 0)
		{
			var nextIdx = Std.int(Math.max(0, Math.min(modsList.all.length - 1, idx)));
			nextFolder = modsList.all[nextIdx];
		}

		saveTxt();
		FlxG.sound.play(Paths.sound('cancelMenu'), 0.7);
		FlxG.autoPause = ClientPrefs.data.autoPause;
		FlxTransitionableState.skipNextTransIn = true;
		FlxTransitionableState.skipNextTransOut = true;
		MusicBeatState.switchState(new ModsMenuState(nextFolder));
	}

	function reload()
	{
		backend.CNECompact.clearCustomMenuCache();
		saveTxt();
		FlxG.autoPause = ClientPrefs.data.autoPause;
		FlxTransitionableState.skipNextTransIn = true;
		FlxTransitionableState.skipNextTransOut = true;
		var curMod:ModItem = modsGroup.members[curSelectedMod];
		MusicBeatState.switchState(new ModsMenuState(curMod != null ? curMod.folder : null));
	}
	
	function saveTxt()
	{
		var fileStr = '';
		for (mod in modsList.all)
		{
			if(mod.trim().length < 1 || mod == BASE_GAME_VIRTUAL_ID) continue;

			if(fileStr.length > 0) fileStr += '\n';

			var on = '1';
			if(modsList.disabled.contains(mod)) on = '0';
			fileStr += '$mod|$on';
		}

		var path:String = mobile.StorageUtil.getModsListPath();
		try
		{
			#if android
			mobile.StorageUtil.ensureDirectories();
			#end
			File.saveContent(path, fileStr);
		}
		catch (e:Dynamic)
		{
			trace('Could not save $path: $e');
		}
		Mods.updatedOnState = false;
		Mods.parseList();
		Mods.loadTopMod();
		FreeplayCategoryState.invalidateCache();
	}

	override function destroy()
	{
		if (searchInput != null && PsychUIInputText.focusOn == searchInput)
			PsychUIInputText.focusOn = null;
		super.destroy();
	}
}

class ModItem extends FlxSpriteGroup
{
	public var selectBg:FlxSprite;
	public var icon:FlxSprite;
	public var text:FlxText;
	public var linkBadge:FlxSprite;
	public var hasLink:Bool = false;
	public var totalFrames:Int = 0;

	static var _cachedLinkedGfx:FlxGraphic = null;
	static var _cachedUnlinkedGfx:FlxGraphic = null;

	static function getLinkIconGraphic(linked:Bool):FlxGraphic
	{
		if (linked && Paths.isGraphicValid(_cachedLinkedGfx)) return _cachedLinkedGfx;
		if (!linked && Paths.isGraphicValid(_cachedUnlinkedGfx)) return _cachedUnlinkedGfx;

		var sz = 26;
		var bmp = new BitmapData(sz, sz, true, 0x00000000);
		var strokeCol = linked ? 0x67E8F9 : 0x94A3B8;
		var strokeAlpha = linked ? 1.0 : 0.45;
		// Draw background pill unrotated, then rotated chain glyph
		var bgSh = new openfl.display.Shape();
		if (linked)
		{
			bgSh.graphics.beginFill(0x0D9488, 0.30);
			bgSh.graphics.lineStyle(1.4, 0x38BDF8, 0.88);
		}
		else
		{
			bgSh.graphics.beginFill(0x000000, 0.24);
			bgSh.graphics.lineStyle(1.0, 0xFFFFFF, 0.16);
		}
		bgSh.graphics.drawRoundRect(1, 1, sz - 2, sz - 2, 8, 8);
		bgSh.graphics.endFill();
		bmp.draw(bgSh);

		var linkSh = new openfl.display.Shape();
		linkSh.graphics.lineStyle(2.0, strokeCol, strokeAlpha);
		if (linked)
		{
			linkSh.graphics.drawRoundRect(-6.2, -3.0, 9.5, 6.0, 4.5, 4.5);
			linkSh.graphics.drawRoundRect(-3.3, -3.0, 9.5, 6.0, 4.5, 4.5);
		}
		else
		{
			linkSh.graphics.drawRoundRect(-6.8, -3.0, 7.6, 6.0, 4.2, 4.2);
			linkSh.graphics.drawRoundRect(-0.4, -3.0, 7.6, 6.0, 4.2, 4.2);
			linkSh.graphics.lineStyle(1.6, 0xEF4444, 0.45);
			linkSh.graphics.moveTo(-4.0, 5.2);
			linkSh.graphics.lineTo(4.0, -5.2);
		}
		var rMat = new openfl.geom.Matrix();
		rMat.rotate(-Math.PI * 0.25);
		rMat.translate(sz * 0.5, sz * 0.5);
		bmp.draw(linkSh, rMat, null, null, null, true);

		var key = linked ? 'mods_menu_link_on' : 'mods_menu_link_off';
		var gfx = FlxG.bitmap.add(bmp, false, key);
		if (gfx != null) gfx.persist = true;
		if (linked) _cachedLinkedGfx = gfx;
		else _cachedUnlinkedGfx = gfx;
		return gfx;
	}

	// options
	public var name:String = 'Unknown Mod';
	public var desc:String = 'No description provided.';
	public var iconFps:Int = 10;
	public var bgColor:FlxColor = 0xFF665AFF;
	public var pack:Dynamic = null;
	public var folder:String = 'unknownMod';
	public var mustRestart:Bool = false;
	public var settings:Array<Dynamic> = null;

	public function new(folder:String)
	{
		super();

		this.folder = folder;
		if (folder == ModsMenuState.BASE_GAME_VIRTUAL_ID)
		{
			selectBg = new FlxSprite().makeGraphic(1, 1, FlxColor.WHITE);
			selectBg.alpha = 0.8;
			selectBg.visible = false;
			add(selectBg);

			icon = new FlxSprite(5, 5);
			icon.antialiasing = ClientPrefs.data.antialiasing;
			var bfGfx = Paths.image('icons/icon-bf');
			var loadedBaseIcon = false;
			if (Paths.isGraphicValid(bfGfx))
			{
				try
				{
					icon.loadGraphic(bfGfx, true, 150, 150);
					icon.animation.add('icon', [0], 1, false);
					icon.animation.play('icon', true);
					loadedBaseIcon = true;
				}
				catch (_:Dynamic) {}
			}
			if (!loadedBaseIcon)
			{
				var unkBase = Paths.image('unknownMod');
				if (Paths.isGraphicValid(unkBase))
				{
					try { icon.loadGraphic(unkBase, true, 150, 150); loadedBaseIcon = true; } catch (_:Dynamic) {}
				}
			}
			if (!loadedBaseIcon)
				icon.makeGraphic(75, 75, 0xFF277AF7);
			icon.scale.set(0.5, 0.5);
			icon.updateHitbox();
			add(icon);

			text = new FlxText(95, 38, 230, "", 16);
			text.setFormat(Paths.font("vcr.ttf"), 16, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
			text.borderSize = 2;
			text.y -= Std.int(text.height / 2);
			add(text);

			this.name = Language.getPhrase('base_game_mod_name', 'Base Game (FNF)');
			this.desc = Language.getPhrase('base_game_mod_desc', "Friday Night Funkin' Base Game songs (Freeplay & Story Mode).\nDisabling this only hides Base Game songs — characters, stages, and base assets stay available for mods.");
			this.bgColor = 0xFF277AF7;
			this.mustRestart = false;
			text.text = this.name;
			selectBg.scale.set(width + 5, height + 5);
			selectBg.updateHitbox();
			return;
		}
		pack = Mods.getPack(folder);

		var path:String = Paths.mods('$folder/data/settings.json');
		if(FileSystem.exists(path))
		{
			try
			{
				//trace('trying to load settings: $folder');
				settings = tjson.TJSON.parse(File.getContent(path));
			}
			catch(e:Dynamic)
			{
				var errorTitle = 'Mod name: ' + Mods.currentModDirectory;
				var errorMsg = 'An error occurred: $e';
				#if windows
				backend.CoolUtil.showAlert(errorMsg, errorTitle);
				#end
				trace('$errorTitle - $errorMsg');
			}
		}

		selectBg = new FlxSprite().makeGraphic(1, 1, FlxColor.WHITE);
		selectBg.alpha = 0.8;
		selectBg.visible = false;
		add(selectBg);

		icon = new FlxSprite(5, 5);
		icon.antialiasing = ClientPrefs.data.antialiasing;
		add(icon);

		text = new FlxText(95, 38, 200, "", 16);
		text.setFormat(Paths.font("vcr.ttf"), 16, FlxColor.WHITE, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		text.borderSize = 2;
		text.y -= Std.int(text.height / 2);
		add(text);

		this.hasLink = online.mods.GameBananaClient.getLocalModUrl(folder).length > 0;
		var linkGfx = getLinkIconGraphic(this.hasLink);
		linkBadge = new FlxSprite(304, 29);
		if (Paths.isGraphicValid(linkGfx))
		{
			try { linkBadge.loadGraphic(linkGfx); } catch (_:Dynamic) {}
		}
		linkBadge.antialiasing = true;
		add(linkBadge);

		var isPixel = false;
		var file:String = Paths.mods('$folder/pack.png');
		if (!FileSystem.exists(file))
		{
			file = Paths.mods('$folder/pack-pixel.png');
			isPixel = true;
		}
		if (!FileSystem.exists(file) && backend.VSliceModCompat.isActive())
		{
			var polyIcon:String = Paths.mods('$folder/_polymod_icon.png');
			if (FileSystem.exists(polyIcon))
			{
				file = polyIcon;
				isPixel = false;
			}
		}
		if (!FileSystem.exists(file) && backend.CNECompact.isActive())
		{
			var cneIcon:String = backend.CNECompact.getCodenameModIconPath(folder);
			if (cneIcon != null)
			{
				file = cneIcon;
				isPixel = false;
			}
		}
		
		var bmp:BitmapData = null;
		if (FileSystem.exists(file))
		{
			try
			{
				bmp = BitmapData.fromFile(file);
				if (bmp != null && (bmp.width <= 0 || bmp.height <= 0))
				{
					bmp.dispose();
					bmp = null;
				}
			}
			catch (_:Dynamic) { bmp = null; }
		}
		else isPixel = false;
		if (bmp != null && bmp.width <= 64 && bmp.height <= 64) isPixel = true;

		var isSpriteSheet:Bool = (bmp != null && bmp.width >= 150 && bmp.height >= 150 && (bmp.width % 150 == 0) && (bmp.height % 150 == 0));
		var loadedIcon = false;
		if (bmp != null)
		{
			var cachedGfx = Paths.cacheBitmap(file, null, bmp);
			if (Paths.isGraphicValid(cachedGfx))
			{
				try
				{
					if (isSpriteSheet)
					{
						icon.loadGraphic(cachedGfx, true, 150, 150);
						icon.scale.set(0.5, 0.5);
						icon.updateHitbox();
					}
					else
					{
						icon.loadGraphic(cachedGfx);
						var maxDim = Math.max(bmp.width, bmp.height);
						var itemScale:Float = (maxDim > 0) ? (75.0 / maxDim) : 0.5;
						icon.scale.set(itemScale, itemScale);
						icon.updateHitbox();
					}
					loadedIcon = true;
				}
				catch (_:Dynamic) { loadedIcon = false; }
			}
			if (loadedIcon && isPixel) icon.antialiasing = false;
		}
		if (!loadedIcon)
		{
			var unkGfx = Paths.image('unknownMod');
			if (Paths.isGraphicValid(unkGfx))
			{
				try
				{
					icon.loadGraphic(unkGfx, true, 150, 150);
					icon.scale.set(0.5, 0.5);
					icon.updateHitbox();
					loadedIcon = true;
				}
				catch (_:Dynamic) { loadedIcon = false; }
			}
			if (!loadedIcon)
				icon.makeGraphic(75, 75, 0xFF665AFF);
		}
		
		this.name = folder;
		if(pack != null)
		{
			if(pack.name != null) this.name = pack.name;
			if(pack.description != null) this.desc = pack.description;
			if(pack.iconFramerate != null) this.iconFps = pack.iconFramerate;
			if(pack.color != null)
			{
				this.bgColor = FlxColor.fromRGB(pack.color[0] != null ? pack.color[0] : 170,
											  pack.color[1] != null ? pack.color[1] : 0,
											  pack.color[2] != null ? pack.color[2] : 255);
			}
			this.mustRestart = (pack.restart == true);
		}
		text.text = this.name;

		if(bmp != null && isSpriteSheet)
		{
			totalFrames = Math.floor(bmp.width / 150) * Math.floor(bmp.height / 150);
			if (totalFrames > 0)
			{
				icon.animation.add("icon", [for (i in 0...totalFrames) i], iconFps);
				icon.animation.play("icon");
			}
		}
		selectBg.scale.set(width + 5, height + 5);
		selectBg.updateHitbox();
	}
}

class MenuButton extends FlxSpriteGroup
{
	public var bg:FlxSprite;
	public var textOn:Alphabet;
	public var textOff:Alphabet;
	public var icon:FlxSprite;
	public var onClick:Void->Void = null;
	public var enabled(default, set):Bool = true;
	public function new(x:Float, y:Float, width:Int, height:Int, ?text:String = null, ?img:FlxGraphic = null, onClick:Void->Void = null, animWidth:Int = 0, animHeight:Int = 0)
	{
		super(x, y);
		
		bg = FlxSpriteUtil.drawRoundRect(new FlxSprite().makeGraphic(width, height, FlxColor.TRANSPARENT), 0, 0, width, height, 15, 15, FlxColor.WHITE);
		bg.color = FlxColor.BLACK;
		add(bg);

		if(text != null)
		{
			var maxTxtW = Math.max(40, width - 14);
			textOn = new Alphabet(0, 0, "", false);
			textOn.setScale(0.6);
			textOn.text = text;
			var onRatio:Float = (textOn.width > maxTxtW) ? (maxTxtW / textOn.width) : 1.0;
			if (onRatio < 1.0)
				textOn.setScale(0.6 * onRatio);
			textOn.alpha = 0.6;
			textOn.visible = false;
			centerOnBg(textOn);
			textOn.y -= 30 * onRatio;
			add(textOn);
			
			textOff = new Alphabet(0, 0, "", true);
			textOff.setScale(0.52);
			textOff.text = text;
			if (textOff.width > maxTxtW)
				textOff.setScale(0.52 * (maxTxtW / textOff.width));
			textOff.alpha = 0.6;
			centerOnBg(textOff);
			add(textOff);
		}
		else if(img != null)
		{
			icon = new FlxSprite();
			if(animWidth > 0 || animHeight > 0) icon.loadGraphic(img, true, animWidth, animHeight);
			else icon.loadGraphic(img);
			centerOnBg(icon);
			add(icon);
		}

		this.onClick = onClick;
		setButtonVisibility(false);
	}

	public var focusChangeCallback:Bool->Void = null;
	public var onFocus(default, set):Bool = false;
	public var ignoreCheck:Bool = false;
	private var _needACheck:Bool = false;
	private var _clickCooldown:Float = 0;
	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if(_clickCooldown > 0)
			_clickCooldown -= elapsed;

		if(!enabled)
		{
			onFocus = false;
			return;
		}

		#if mobile
		if(mobile.TouchPad.isAnyPointerOver())
		{
			onFocus = false;
			return;
		}
		#end

		var pointerActive:Bool = #if mobile true #else FlxG.mouse.visible #end;
		if(!ignoreCheck && !Controls.instance.controllerMode && (FlxG.mouse.justPressed || FlxG.mouse.justMoved) && pointerActive)
			onFocus = FlxG.mouse.overlaps(this);
		
		if(onFocus && onClick != null && FlxG.mouse.justPressed && _clickCooldown <= 0)
		{
			_clickCooldown = 0.18;
			onClick();
		}

		if(_needACheck)
		{
			_needACheck = false;
			if(!Controls.instance.controllerMode)
				setButtonVisibility(FlxG.mouse.overlaps(this));
		}
	}

	function set_onFocus(newValue:Bool)
	{
		var lastFocus:Bool = onFocus;
		onFocus = newValue;
		if(onFocus != lastFocus && enabled) setButtonVisibility(onFocus);
		return newValue;
	}

	function set_enabled(newValue:Bool)
	{
		enabled = newValue;
		setButtonVisibility(false);
		alpha = enabled ? 1 : 0.4;

		_needACheck = enabled;
		return newValue;
	}

	public function setButtonVisibility(focusVal:Bool)
	{
		alpha = 1;
		bg.color = focusVal ? FlxColor.WHITE : FlxColor.BLACK;
		bg.alpha = focusVal ? 0.8 : 0.6;

		var focusAlpha = focusVal ? 1 : 0.6;
		if(textOn != null && textOff != null)
		{
			textOn.alpha = textOff.alpha = focusAlpha;
			textOn.visible = focusVal;
			textOff.visible = !focusVal;
		}
		else if(icon != null)
		{
			icon.alpha = focusAlpha;
			icon.color = focusVal ? FlxColor.BLACK : FlxColor.WHITE;
		}

		if(!enabled) alpha = 0.4;
		if(focusChangeCallback != null) focusChangeCallback(focusVal);
	}

	public function centerOnBg(spr:FlxSprite)
	{
		spr.x = bg.width/2 - spr.width/2;
		spr.y = bg.height/2 - spr.height/2;
	}
}

class DeleteModConfirmSubState extends MusicBeatSubstate
{
	var _modName:String;
	var _folder:String;
	var _onConfirm:Void->Void;
	var _camModal:FlxCamera;
	var _cancelBg:FlxSprite;
	var _deleteBg:FlxSprite;
	var _cancelTxt:FlxText;
	var _deleteTxt:FlxText;
	var _selected:Int = 0; // 0 = Cancel (safe default), 1 = Delete
	var _ready:Bool = false;

	public function new(modName:String, folder:String, onConfirm:Void->Void)
	{
		super();
		_modName = (modName != null && modName.trim().length > 0) ? modName.trim() : folder;
		_folder = folder;
		_onConfirm = onConfirm;
	}

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;
		#if mobile
		if (touchPad != null)
			touchPad.setActionButtonsVisible(false, false);
		#end

		_camModal = new FlxCamera();
		_camModal.bgColor.alpha = 0;
		FlxG.cameras.add(_camModal, false);

		var dim = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		dim.scale.set(FlxG.width, FlxG.height);
		dim.updateHitbox();
		dim.alpha = 0.72;
		dim.scrollFactor.set();
		dim.cameras = [_camModal];
		add(dim);

		var mw = Std.int(Math.min(FlxG.width - 80, 560));
		var mh = 250;
		var mx:Float = Math.floor((FlxG.width - mw) * 0.5);
		var my:Float = Math.floor((FlxG.height - mh) * 0.5);

		add(online.OnlineUiKit.makeGlassPanel(mx, my, mw, mh, online.OnlineUiKit.BG_PANEL_SOLID, 18, online.OnlineUiKit.BORDER_SUBTLE, 1.0, false, _camModal));

		var title = new FlxText(mx + 24, my + 22, mw - 48, Language.getPhrase('delete_mod_title', 'DELETE MOD?'), 28);
		title.setFormat(Paths.font("vcr.ttf"), 28, 0xFFFF6B76, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		title.borderSize = 2;
		title.scrollFactor.set();
		title.cameras = [_camModal];
		add(title);

		var bodyStr:String = Language.getPhrase('delete_mod_confirm', 'Delete "{1}"?\n\nFolder: mods/{2}\nThis cannot be undone.', [_modName, _folder]);
		var body = new FlxText(mx + 24, my + 68, mw - 48, bodyStr, 17);
		body.setFormat(Paths.font("vcr.ttf"), 17, 0xFFE2E8F5, LEFT);
		body.scrollFactor.set();
		body.cameras = [_camModal];
		add(body);

		var btnW = Std.int((mw - 64) * 0.5);
		var btnH = 48;
		var btnY:Float = my + mh - btnH - 22;
		var cancelX:Float = mx + 24;
		var deleteX:Float = cancelX + btnW + 16;

		_cancelBg = new FlxSprite(cancelX, btnY).makeGraphic(btnW, btnH, FlxColor.WHITE);
		_cancelBg.scrollFactor.set();
		_cancelBg.cameras = [_camModal];
		add(_cancelBg);

		_cancelTxt = new FlxText(cancelX, btnY + 13, btnW, Language.getPhrase('delete_mod_cancel', 'CANCEL'), 20);
		_cancelTxt.setFormat(Paths.font("vcr.ttf"), 20, FlxColor.WHITE, CENTER);
		_cancelTxt.scrollFactor.set();
		_cancelTxt.cameras = [_camModal];
		add(_cancelTxt);

		_deleteBg = new FlxSprite(deleteX, btnY).makeGraphic(btnW, btnH, FlxColor.WHITE);
		_deleteBg.scrollFactor.set();
		_deleteBg.cameras = [_camModal];
		add(_deleteBg);

		_deleteTxt = new FlxText(deleteX, btnY + 13, btnW, Language.getPhrase('delete_mod_confirm_btn', 'DELETE'), 20);
		_deleteTxt.setFormat(Paths.font("vcr.ttf"), 20, FlxColor.WHITE, CENTER);
		_deleteTxt.scrollFactor.set();
		_deleteTxt.cameras = [_camModal];
		add(_deleteTxt);

		refreshSelection();
	}

	function refreshSelection()
	{
		if (_cancelBg != null) _cancelBg.color = (_selected == 0) ? 0xFF3E4866 : 0xFF232838;
		if (_deleteBg != null) _deleteBg.color = (_selected == 1) ? 0xFFE63946 : 0xFF9C2532;
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (!_ready)
		{
			_ready = true;
			return;
		}

		if (controls.BACK || FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
			close();
			return;
		}
		if (controls.UI_LEFT_P || controls.UI_RIGHT_P)
		{
			_selected = 1 - _selected;
			refreshSelection();
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
		}
		if (controls.ACCEPT)
		{
			if (_selected == 1 && _onConfirm != null)
			{
				var cb = _onConfirm;
				close();
				cb();
			}
			else
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
				close();
			}
			return;
		}

		var overCancel:Bool = FlxG.mouse.overlaps(_cancelBg, _camModal);
		var overDelete:Bool = FlxG.mouse.overlaps(_deleteBg, _camModal);
		if (FlxG.mouse.justMoved)
		{
			if (overCancel && _selected != 0) { _selected = 0; refreshSelection(); }
			else if (overDelete && _selected != 1) { _selected = 1; refreshSelection(); }
		}
		if (FlxG.mouse.justPressed)
		{
			if (overCancel)
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
				close();
			}
			else if (overDelete && _onConfirm != null)
			{
				var cb = _onConfirm;
				close();
				cb();
			}
		}
	}

	override function destroy()
	{
		super.destroy();
		if (_camModal != null)
		{
			FlxG.cameras.remove(_camModal, true);
			_camModal = null;
		}
	}
}

class CneModMenuBetaSubState extends MusicBeatSubstate
{
	var _modName:String;
	var _folder:String;
	var _onConfirm:Void->Void;
	var _camModal:FlxCamera;
	var _cancelBg:FlxSprite;
	var _openBg:FlxSprite;
	var _cancelTxt:FlxText;
	var _openTxt:FlxText;
	var _selected:Int = 0; // 0 = Cancel, 1 = Continue
	var _ready:Bool = false;

	public function new(modName:String, folder:String, onConfirm:Void->Void)
	{
		super();
		_modName = (modName != null && modName.trim().length > 0) ? modName.trim() : folder;
		_folder = folder;
		_onConfirm = onConfirm;
	}

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;
		#if mobile
		if (touchPad != null)
			touchPad.setActionButtonsVisible(false, false);
		#end

		_camModal = new FlxCamera();
		_camModal.bgColor.alpha = 0;
		FlxG.cameras.add(_camModal, false);

		var dim = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		dim.scale.set(FlxG.width, FlxG.height);
		dim.updateHitbox();
		dim.alpha = 0.76;
		dim.scrollFactor.set();
		dim.cameras = [_camModal];
		add(dim);

		var mw = Std.int(Math.min(FlxG.width - 80, 620));
		var mh = 296;
		var mx:Float = Math.floor((FlxG.width - mw) * 0.5);
		var my:Float = Math.floor((FlxG.height - mh) * 0.5);

		add(online.OnlineUiKit.makeGlassPanel(mx, my, mw, mh, online.OnlineUiKit.BG_PANEL_SOLID, 18, online.OnlineUiKit.BORDER_SUBTLE, 1.0, false, _camModal));

		var title = new FlxText(mx + 24, my + 22, mw - 48, Language.getPhrase('cne_mod_menu_beta_title', 'CUSTOM MOD MENU (BETA)'), 26);
		title.setFormat(Paths.font("vcr.ttf"), 26, 0xFFF5B041, LEFT, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		title.borderSize = 2;
		title.scrollFactor.set();
		title.cameras = [_camModal];
		add(title);

		var exitHint:String = 'the top-right X button';
		var bodyStr:String = Language.getPhrase(
			'cne_mod_menu_beta_body',
			'You are about to open the custom Codename Engine menu for "{1}".

This feature is in Beta. Compatibility is partial: some menus, transitions, options, or scripts may behave unexpectedly or fail to load.

Use {2} at any time to return to Uli Engine.',
			[_modName, exitHint]
		);
		var body = new FlxText(mx + 24, my + 66, mw - 48, bodyStr, 16);
		body.setFormat(Paths.font("vcr.ttf"), 16, 0xFFDDE5F4, LEFT);
		body.scrollFactor.set();
		body.cameras = [_camModal];
		add(body);

		var btnW = Std.int((mw - 64) * 0.5);
		var btnH = 48;
		var btnY:Float = my + mh - btnH - 22;
		var cancelX:Float = mx + 24;
		var openX:Float = cancelX + btnW + 16;

		_cancelBg = new FlxSprite(cancelX, btnY).makeGraphic(btnW, btnH, FlxColor.WHITE);
		_cancelBg.scrollFactor.set();
		_cancelBg.cameras = [_camModal];
		add(_cancelBg);

		_cancelTxt = new FlxText(cancelX, btnY + 13, btnW, Language.getPhrase('cne_mod_menu_beta_cancel', 'CANCEL'), 20);
		_cancelTxt.setFormat(Paths.font("vcr.ttf"), 20, FlxColor.WHITE, CENTER);
		_cancelTxt.scrollFactor.set();
		_cancelTxt.cameras = [_camModal];
		add(_cancelTxt);

		_openBg = new FlxSprite(openX, btnY).makeGraphic(btnW, btnH, FlxColor.WHITE);
		_openBg.scrollFactor.set();
		_openBg.cameras = [_camModal];
		add(_openBg);

		_openTxt = new FlxText(openX, btnY + 13, btnW, Language.getPhrase('cne_mod_menu_beta_confirm', 'OPEN MENU'), 20);
		_openTxt.setFormat(Paths.font("vcr.ttf"), 20, FlxColor.WHITE, CENTER);
		_openTxt.scrollFactor.set();
		_openTxt.cameras = [_camModal];
		add(_openTxt);

		refreshSelection();
	}

	function refreshSelection()
	{
		if (_cancelBg != null) _cancelBg.color = (_selected == 0) ? 0xFF3E4866 : 0xFF232838;
		if (_openBg != null) _openBg.color = (_selected == 1) ? 0xFF2D76EB : 0xFF1F4B94;
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (!_ready)
		{
			_ready = true;
			return;
		}

		if (controls.BACK || FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
			close();
			return;
		}
		if (controls.UI_LEFT_P || controls.UI_RIGHT_P)
		{
			_selected = 1 - _selected;
			refreshSelection();
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
		}
		if (controls.ACCEPT)
		{
			if (_selected == 1 && _onConfirm != null)
			{
				var cb = _onConfirm;
				close();
				cb();
			}
			else
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
				close();
			}
			return;
		}

		var overCancel:Bool = FlxG.mouse.overlaps(_cancelBg, _camModal);
		var overOpen:Bool = FlxG.mouse.overlaps(_openBg, _camModal);
		if (FlxG.mouse.justMoved)
		{
			if (overCancel && _selected != 0) { _selected = 0; refreshSelection(); }
			else if (overOpen && _selected != 1) { _selected = 1; refreshSelection(); }
		}
		if (FlxG.mouse.justPressed)
		{
			if (overCancel)
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.6);
				close();
			}
			else if (overOpen && _onConfirm != null)
			{
				var cb = _onConfirm;
				close();
				cb();
			}
		}
	}

	override function destroy()
	{
		super.destroy();
		if (_camModal != null)
		{
			FlxG.cameras.remove(_camModal, true);
			_camModal = null;
		}
	}
}