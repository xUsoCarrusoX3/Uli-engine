package options;

import objects.Note;
import objects.StrumNote;
import objects.NoteSplash;
import objects.Alphabet;

class VisualsSettingsSubState extends BaseOptionsMenu
{
	var noteOptionID:Int = -1;
	var detailedFPSOption:Option = null;
	var notes:FlxTypedGroup<StrumNote>;
	var splashes:FlxTypedGroup<NoteSplash>;
	var laneUnderlay:backend.LaneUnderlay;
	var noteY:Float = 90;
	var gfPreview:objects.Character = null;
	var gfPreviewLoadedFor:String = null;
	public function new()
	{
		title = Language.getPhrase('visuals_menu', 'Visuals Settings');
		rpcTitle = 'Visuals Settings Menu'; //for Discord Rich Presence

		// for note skins and splash skins
		notes = new FlxTypedGroup<StrumNote>();
		splashes = new FlxTypedGroup<NoteSplash>();
		for (i in 0...Note.colArray.length)
		{
			var note = new StrumNote(370 + (560 / Note.colArray.length) * i, -200, i, 0);
			changeNoteSkin(note);
			notes.add(note);
			
			var splash = new NoteSplash(0, 0, NoteSplash.defaultNoteSplash + NoteSplash.getSplashSkinPostfix());
			splash.inEditor = true;
			splash.babyArrow = note;
			splash.ID = i;
			splash.kill();
			splashes.add(splash);
		}

		// options
		backend.NoteSkinUtil.clearCache();
		var noteSkins:Array<String> = backend.NoteSkinUtil.getNoteSkinNames();
		if(noteSkins.length > 0)
		{
			if(!noteSkins.contains(ClientPrefs.data.noteSkin))
				ClientPrefs.data.noteSkin = ClientPrefs.defaultData.noteSkin; //Reset to default if saved noteskin couldnt be found

			noteSkins.insert(0, ClientPrefs.defaultData.noteSkin); //Default skin always comes first
			var option = new Option('Note Skins:',
				"Select your prefered Note skin.",
				'noteSkin',
				STRING,
				noteSkins);
			addOption(option);
			option.onChange = onChangeNoteSkin;
			noteOptionID = optionsArray.length - 1;
		}
		
		var noteSplashes:Array<String> = Mods.mergeAllTextsNamed('images/noteSplashes/list.txt');
		if(noteSplashes.length > 0)
		{
			if(!noteSplashes.contains(ClientPrefs.data.splashSkin))
				ClientPrefs.data.splashSkin = ClientPrefs.defaultData.splashSkin; //Reset to default if saved splashskin couldnt be found

			noteSplashes.insert(0, ClientPrefs.defaultData.splashSkin); //Default skin always comes first
			var option = new Option('Note Splashes:',
				"Select your prefered Note Splash variation.",
				'splashSkin',
				STRING,
				noteSplashes);
			addOption(option);
			option.onChange = onChangeSplashSkin;
		}

		var option = new Option('Note Splash Opacity',
			'How much transparent should the Note Splashes be.',
			'splashAlpha',
			PERCENT);
		option.scrollSpeed = 1.6;
		option.minValue = 0.0;
		option.maxValue = 1;
		option.changeValue = 0.1;
		option.decimals = 1;
		addOption(option);
		option.onChange = playNoteSplashes;

		var option = new Option('Hide HUD',
			'If checked, hides most HUD elements.',
			'hideHud',
			BOOL);
		addOption(option);

		var option = new Option('V-Slice HUD',
			"If checked, uses the original Funkin' V-Slice HUD\n(hides the Time Bar and shows an animated rolling Score).",
			'vsliceHud',
			BOOL);
		addOption(option);

		var option = new Option('V-Slice Sustains',
			"If checked, renders hold notes with smooth V-Slice trails\nand hold covers from the original Funkin' V-Slice.",
			'vsliceSustains',
			BOOL);
		addOption(option);

		var option = new Option('Results Screen',
			"If checked, shows the animated V-Slice Results Screen after finishing a song\nwhen playing as Boyfriend or Pico (works in Base Game & Mods).",
			'resultsScreen',
			BOOL);
		addOption(option);

		var option = new Option('Time Bar:',
			"What should the Time Bar display?",
			'timeBarType',
			STRING,
			['Time Left', 'Time Elapsed', 'Song Name', 'Disabled']);
		addOption(option);

		var option = new Option('Flashing Lights',
			"Uncheck this if you're sensitive to flashing lights!",
			'flashing',
			BOOL);
		addOption(option);

		var option = new Option('Camera Zooms',
			"If unchecked, the camera won't zoom in on a beat hit.",
			'camZooms',
			BOOL);
		addOption(option);

		var option = new Option('Score Text Grow on Hit',
			"If unchecked, disables the Score text growing\neverytime you hit a note.",
			'scoreZoom',
			BOOL);
		addOption(option);

		var option = new Option('Health Bar Opacity',
			'How much transparent should the health bar and icons be.',
			'healthBarAlpha',
			PERCENT);
		option.scrollSpeed = 1.6;
		option.minValue = 0.0;
		option.maxValue = 1;
		option.changeValue = 0.1;
		option.decimals = 1;
		addOption(option);

		var option = new Option('Lane Underlay',
			'Opacity of the black backdrop behind your note lanes.\nSet to 0% to disable.',
			'laneUnderlayAlpha',
			PERCENT);
		option.scrollSpeed = 1.0;
		option.minValue = 0.0;
		option.maxValue = 1.0;
		option.changeValue = 0.05;
		option.decimals = 2;
		addOption(option);
		
		var option = new Option('FPS Counter',
			'If unchecked, hides FPS Counter.',
			'showFPS',
			BOOL);
		addOption(option);
		option.onChange = onChangeFPSCounter;

		var option = new Option('Detailed FPS Counter',
			'Shows 1% low FPS, peak memory and engine version.\nRequires FPS Counter to be enabled.',
			'detailedFPS',
			BOOL);
		option.disabled = !ClientPrefs.data.showFPS;
		addOption(option);
		option.onChange = onChangeDetailedFPS;
		detailedFPSOption = option;
		
		var option = new Option('Pause Music:',
			"What song do you prefer for the Pause Screen?",
			'pauseMusic',
			STRING,
			['None', 'Tea Time', 'Breakfast', 'Breakfast (Pico)']);
		addOption(option);
		option.onChange = onChangePauseMusic;

		var option = new Option('Main Menu Music:',
			"Choose the music for the Main Menu.\nPut .ogg files in mods/CustomMusicMenu/",
			'mainMenuMusic',
			STRING,
			Paths.listMenuMusicOptions());
		addOption(option);
		option.onChange = onChangeMainMenuMusic;

		var gfSkins:Array<String> = backend.GfSkinManager.listSkins();
		if (!gfSkins.contains(ClientPrefs.data.gfSkin))
			ClientPrefs.data.gfSkin = backend.GfSkinManager.DEFAULT_SKIN;
		var option = new Option('GF Skin:',
			"Choose a Girlfriend skin.\nPut skin folders in mods/gfSkins/<name>/",
			'gfSkin',
			STRING,
			gfSkins);
		addOption(option);
		option.onChange = onChangeGfSkin;

		#if DISCORD_ALLOWED
		var option = new Option('Discord Rich Presence',
			"Uncheck this to prevent accidental leaks, it will hide the Application from your \"Playing\" box on Discord",
			'discordRPC',
			BOOL);
		addOption(option);
		option.onChange = function() {
			DiscordClient.check();
		};

		var option = new Option('Discord RPC Logo:',
			'Choose the icon shown on Discord Rich Presence\n(FNF Mobile by default, or Uli Engine logo).',
			'discordRpcLogo',
			STRING,
			['FNF Mobile', 'Uli Engine']);
		addOption(option);
		option.onChange = function() {
			DiscordClient.refreshLogo();
		};
		#end

		var option = new Option('Combo Stacking',
			"If unchecked, Ratings and Combo won't stack, saving on System Memory and making them easier to read",
			'comboStacking',
			BOOL);
		addOption(option);

		#if mobile
		var option = new Option('Touch Ripples',
			'If checked, displays glowing touch ripples where you tap on screen.',
			'touchRipple',
			BOOL);
		addOption(option);
		#end

		var option = new Option('Freeplay Auto Inst',
			'If checked, Freeplay automatically plays each song\'s instrumental when selected.',
			'freeplayAutoInst',
			BOOL);
		addOption(option);

		var option = new Option('Skip Freeplay Sections',
			'If checked, skips the Freeplay categories screen and opens the full song list directly.',
			'skipFreeplaySections',
			BOOL);
		addOption(option);

		super();
		laneUnderlay = new backend.LaneUnderlay();
		add(laneUnderlay);
		add(notes);
		add(splashes);
	}

	var notesShown:Bool = false;
	override function changeSelection(change:Int = 0)
	{
		super.changeSelection(change);
		
		switch(curOption.variable)
		{
			case 'noteSkin', 'splashSkin', 'splashAlpha', 'laneUnderlayAlpha':
				if(!notesShown)
				{
					for (note in notes.members)
					{
						FlxTween.cancelTweensOf(note);
						FlxTween.tween(note, {y: noteY}, Math.abs(note.y / (200 + noteY)) / 3, {ease: FlxEase.quadInOut});
					}
				}
				notesShown = true;
				if(curOption.variable.startsWith('splash') && Math.abs(notes.members[0].y - noteY) < 25) playNoteSplashes();

			default:
				if(notesShown) 
				{
					for (note in notes.members)
					{
						FlxTween.cancelTweensOf(note);
						FlxTween.tween(note, {y: -200}, Math.abs(note.y / (200 + noteY)) / 3, {ease: FlxEase.quadInOut});
					}
				}
				notesShown = false;
		}

		var showGf:Bool = (curOption != null && curOption.variable == 'gfSkin');
		if (showGf)
		{
			refreshGfPreview();
		}
		else if (gfPreview != null)
		{
			gfPreview.visible = false;
			gfPreview.active = false;
		}
	}

	var changedMusic:Bool = false;
	function onChangePauseMusic()
	{
		if(ClientPrefs.data.pauseMusic == 'None')
			FlxG.sound.music.volume = 0;
		else
			FlxG.sound.playMusic(Paths.music(Paths.formatToSongPath(ClientPrefs.data.pauseMusic)));

		changedMusic = true;
	}

	function onChangeMainMenuMusic()
	{
		Paths.playMenuMusic(1, true);
	}

	function onChangeGfSkin()
	{
		refreshGfPreview();
	}

	function refreshGfPreview()
	{
		var chosen:String = (ClientPrefs.data.gfSkin != null && ClientPrefs.data.gfSkin.length > 0)
			? ClientPrefs.data.gfSkin : backend.GfSkinManager.DEFAULT_SKIN;

		if (gfPreview != null && gfPreviewLoadedFor == chosen)
		{
			gfPreview.visible = true;
			gfPreview.active = true;
			return;
		}

		if (gfPreview != null)
		{
			remove(gfPreview, true);
			try { gfPreview.destroy(); } catch (_:Dynamic) {}
			gfPreview = null;
		}

		var next:objects.Character = null;
		if (chosen != backend.GfSkinManager.DEFAULT_SKIN)
			next = backend.GfSkinManager.spawnGfSkin(chosen, 0, 0);

		if (next == null)
		{
			var prevBypass:Bool = Paths.bypassMods;
			Paths.bypassMods = true;
			try
			{
				next = new objects.Character(0, 0, 'gf', false);
			}
			catch (_:Dynamic) {}
			Paths.bypassMods = prevBypass;
		}

		gfPreviewLoadedFor = chosen;
		if (next == null) return;

		if (next.width > 0 && next.height > 0)
		{
			var s:Float = Math.min(420.0 / next.width, 380.0 / next.height);
			s = Math.max(0.2, Math.min(2.5, s));
			next.setGraphicSize(Std.int(next.width * s));
			next.updateHitbox();
		}
		next.x = FlxG.width - 300 - next.width * 0.5;
		next.y = FlxG.height * 0.5 - 20 - next.height * 0.5;
		next.dance();
		var previewRef = next;
		next.animation.finishCallback = function(_:String) {
			if (previewRef != null && previewRef.alive && previewRef.visible)
				previewRef.dance();
		};
		next.visible = (curOption != null && curOption.variable == 'gfSkin');
		next.active = next.visible;
		gfPreview = next;
		insert(1, gfPreview);
	}

	function onChangeNoteSkin()
	{
		notes.forEachAlive(function(note:StrumNote) {
			changeNoteSkin(note);
			note.centerOffsets();
			note.centerOrigin();
		});
	}

	function changeNoteSkin(note:StrumNote)
	{
		var skin:String = Note.defaultNoteSkin;
		var customSkin:String = skin + Note.getNoteSkinPostfix();
		if(Paths.fileExists('images/$customSkin.png', IMAGE)) skin = customSkin;

		@:privateAccess note.usedLegacyModSkin = false;
		note.texture = skin; //Load texture and anims
		note.reloadNote();
		note.centerOffsets();
		note.centerOrigin();
		note.playAnim('static');
	}

	function onChangeSplashSkin()
	{
		var skin:String = NoteSplash.defaultNoteSplash + NoteSplash.getSplashSkinPostfix();
		for (splash in splashes)
			splash.loadSplash(skin);

		playNoteSplashes();
	}

	function playNoteSplashes()
	{
		var rand = 0;
		if (splashes.members[0] != null && splashes.members[0].maxAnims > 1)
			rand = FlxG.random.int(0, splashes.members[0].maxAnims - 1); // For playing the same random animation on all 4 splashes

		for (splash in splashes)
		{
			splash.revive();

			splash.spawnSplashNote(0, 0, splash.ID, null, false);
			if (splash.maxAnims > 1)
				splash.noteData = splash.noteData % Note.colArray.length + (rand * Note.colArray.length);

			var anim:String = splash.playDefaultAnim();
			var conf = splash.config.animations.get(anim);
			var offsets:Array<Float> = [0, 0];

			var minFps = 22;
			var maxFps = 26;
			if (conf != null)
			{
				offsets = conf.offsets;

				minFps = conf.fps[0];
				if (minFps < 0) minFps = 0;

				maxFps = conf.fps[1];
				if (maxFps < 0) maxFps = 0;
			}

			splash.offset.set(10, 10);
			if (offsets != null)
			{
				splash.offset.x += offsets[0];
				splash.offset.y += offsets[1];
			}

			if (splash.animation.curAnim != null)
				splash.animation.curAnim.frameRate = FlxG.random.int(minFps, maxFps);
		}
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (laneUnderlay != null)
		{
			var showPreview:Bool = (curOption != null && curOption.variable == 'laneUnderlayAlpha' && notesShown);
			laneUnderlay.beginSync();
			if (showPreview && notes != null && notes.members != null)
			{
				for (n in notes.members)
					laneUnderlay.pushStrum(n);
			}
			laneUnderlay.endSync(showPreview);
		}
	}

	override function destroy()
	{
		if(changedMusic && !OptionsState.onPlayState) Paths.playMenuMusic(1, true);
		Note.globalRgbShaders = [];
		super.destroy();
	}

	function onChangeFPSCounter()
	{
		if(Main.fpsVar != null)
		{
			Main.fpsVar.visible = ClientPrefs.data.showFPS;
			Main.fpsVar.refreshMode();
		}
		if (detailedFPSOption != null)
			detailedFPSOption.disabled = !ClientPrefs.data.showFPS;
		refreshOptionStates();
	}

	function onChangeDetailedFPS()
	{
		if(Main.fpsVar != null)
			Main.fpsVar.refreshMode();
	}
}
