package states;

import backend.WeekData;
import backend.Highscore;
import backend.Song;

import flixel.group.FlxGroup;
import flixel.graphics.FlxGraphic;

import objects.MenuItem;
import objects.MenuCharacter;

import options.GameplayChangersSubstate;
import substates.ResetScoreSubState;

import backend.StageData;

class StoryMenuState extends MusicBeatState
{
	public static var weekCompleted:Map<String, Bool> = new Map<String, Bool>();

	var scoreText:FlxText;

	private static var lastDifficultyName:String = '';
	var curDifficulty:Int = 1;

	var txtWeekTitle:FlxText;
	var bgSprite:FlxSprite;
	var bgYellow:FlxSprite;
	var blackBarThingie:FlxSprite;
	var tracksSprite:FlxSprite;

	private static var curWeek:Int = 0;

	var txtTracklist:FlxText;

	var grpWeekText:FlxTypedGroup<MenuItem>;
	var grpWeekCharacters:FlxTypedGroup<MenuCharacter>;

	var grpLocks:FlxTypedGroup<FlxSprite>;

	var difficultySelectors:FlxGroup;
	var sprDifficulty:FlxSprite;
	var leftArrow:FlxSprite;
	var rightArrow:FlxSprite;

	var loadedWeeks:Array<WeekData> = [];

	override function create()
	{
		Paths.clearStoredMemory();
		Paths.clearUnusedMemory();

		persistentUpdate = persistentDraw = true;
		PlayState.isStoryMode = true;
		#if MODS_ALLOWED
		Mods.updatedOnState = false;
		Mods.pushGlobalMods();
		#end
		WeekData.reloadWeekFiles(true);

		#if DISCORD_ALLOWED
		// Updating Discord Rich Presence
		DiscordClient.changePresence("In the Menus", null);
		#end

		if(WeekData.weeksList.length < 1)
		{
			FlxTransitionableState.skipNextTransIn = true;
			persistentUpdate = false;
			MusicBeatState.switchState(new states.ErrorState("NO WEEKS ADDED FOR STORY MODE\n\nPress ACCEPT to go to the Week Editor Menu.\nPress BACK to return to Main Menu.",
				function() MusicBeatState.switchState(new states.editors.WeekEditorState()),
				function() MusicBeatState.switchState(new states.MainMenuState())));
			return;
		}

		if(curWeek >= WeekData.weeksList.length) curWeek = 0;

		scoreText = new FlxText(10, 10, 0, Language.getPhrase('week_score', 'WEEK SCORE: {1}', [lerpScore]), 36);
		scoreText.setFormat(Paths.font("vcr.ttf"), 32);

		txtWeekTitle = new FlxText(FlxG.width * 0.7, 10, 0, "", 32);
		txtWeekTitle.setFormat(Paths.font("vcr.ttf"), 32, FlxColor.WHITE, RIGHT);
		txtWeekTitle.alpha = 0.7;

		var ui_tex = Paths.getSparrowAtlas('campaign_menu_UI_assets');
		bgYellow = new FlxSprite(0, 56).makeGraphic(1, 1, FlxColor.WHITE);
		bgYellow.color = 0xFFF9CF51;
		bgYellow.scale.set(FlxG.width, 386);
		bgYellow.updateHitbox();
		bgSprite = new FlxSprite(0, 56);

		grpWeekText = new FlxTypedGroup<MenuItem>();
		add(grpWeekText);

		blackBarThingie = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		blackBarThingie.scale.set(FlxG.width, 56);
		blackBarThingie.updateHitbox();
		add(blackBarThingie);

		grpWeekCharacters = new FlxTypedGroup<MenuCharacter>();

		grpLocks = new FlxTypedGroup<FlxSprite>();
		add(grpLocks);

		var num = 0;
		var itemTargetY:Float = 0;
		for (i in 0...WeekData.weeksList.length)
		{
			var weekFile:WeekData = WeekData.weeksLoaded.get(WeekData.weeksList[i]);
			if (weekFile == null) continue;
			var isLocked:Bool = weekIsLocked(WeekData.weeksList[i]);
			if(!isLocked || !weekFile.hiddenUntilUnlocked)
			{
				loadedWeeks.push(weekFile);
				WeekData.setDirectoryFromWeek(weekFile);
				var fallbackTitle:String = (weekFile.weekName != null && weekFile.weekName.trim().length > 0)
					? weekFile.weekName
					: ((weekFile.storyName != null && weekFile.storyName.trim().length > 0) ? weekFile.storyName : weekFile.fileName);
				var vsVis:Dynamic = backend.VSliceModCompat.getVSliceLevelVisuals(weekFile.folder, weekFile.fileName);
				var vsTitleGfx:FlxGraphic = (vsVis != null && vsVis.titleAsset != null && Std.string(vsVis.titleAsset).length > 0)
					? backend.VSliceModCompat.loadModImageGraphic(vsVis.modBaseDir, vsVis.modFolder, Std.string(vsVis.titleAsset))
					: null;
				var weekThing = new MenuItem(0, bgSprite.y + 396, weekFile.fileName, fallbackTitle, vsTitleGfx);
				weekThing.y += ((weekThing.height + 20) * num);
				weekThing.ID = num;
				weekThing.targetY = itemTargetY;
				itemTargetY += Math.max(weekThing.height, 110) + 20;
				grpWeekText.add(weekThing);

				weekThing.screenCenter(X);
				// weekThing.updateHitbox();

				// Needs an offset thingie
				if (isLocked)
				{
					var lock = new FlxSprite(weekThing.width + 10 + weekThing.x);
					lock.antialiasing = ClientPrefs.data.antialiasing;
					lock.frames = ui_tex;
					lock.animation.addByPrefix('lock', 'lock');
					lock.animation.play('lock');
					lock.ID = num;
					grpLocks.add(lock);
				}
				num++;
			}
		}

		WeekData.setDirectoryFromWeek(loadedWeeks[0]);
		var charArray:Array<String> = loadedWeeks[0].weekCharacters;
		for (char in 0...3)
		{
			var weekCharacterThing = new MenuCharacter((FlxG.width * 0.25) * (1 + char) - 150, charArray[char]);
			weekCharacterThing.y += 70;
			weekCharacterThing.baseX = weekCharacterThing.x;
			weekCharacterThing.baseY = weekCharacterThing.y;
			grpWeekCharacters.add(weekCharacterThing);
		}

		difficultySelectors = new FlxGroup();
		add(difficultySelectors);

		leftArrow = new FlxSprite(FlxG.width - 430, grpWeekText.members[0].y + 10);
		leftArrow.antialiasing = ClientPrefs.data.antialiasing;
		leftArrow.frames = ui_tex;
		leftArrow.animation.addByPrefix('idle', "arrow left");
		leftArrow.animation.addByPrefix('press', "arrow push left");
		leftArrow.animation.play('idle');
		difficultySelectors.add(leftArrow);

		Difficulty.resetList();
		if(lastDifficultyName == '')
		{
			lastDifficultyName = Difficulty.getDefault();
		}
		curDifficulty = Math.round(Math.max(0, Difficulty.defaultList.indexOf(lastDifficultyName)));
		
		sprDifficulty = new FlxSprite(0, leftArrow.y);
		sprDifficulty.antialiasing = ClientPrefs.data.antialiasing;
		difficultySelectors.add(sprDifficulty);

		rightArrow = new FlxSprite(leftArrow.x + 376, leftArrow.y);
		rightArrow.antialiasing = ClientPrefs.data.antialiasing;
		rightArrow.frames = ui_tex;
		rightArrow.animation.addByPrefix('idle', 'arrow right');
		rightArrow.animation.addByPrefix('press', "arrow push right", 24, false);
		rightArrow.animation.play('idle');
		difficultySelectors.add(rightArrow);

		add(bgYellow);
		add(bgSprite);
		add(grpWeekCharacters);

		tracksSprite = new FlxSprite(FlxG.width * 0.07 + 100, bgSprite.y + 425).loadGraphic(Paths.image('Menu_Tracks'));
		tracksSprite.antialiasing = ClientPrefs.data.antialiasing;
		tracksSprite.x -= tracksSprite.width/2;
		add(tracksSprite);

		txtTracklist = new FlxText(FlxG.width * 0.05, tracksSprite.y + 60, 0, "", 32);
		txtTracklist.alignment = CENTER;
		txtTracklist.font = Paths.font("vcr.ttf");
		txtTracklist.color = 0xFFe55777;
		add(txtTracklist);

		#if mobile
		var cx = FlxG.width * 0.5;
		mobileBtnChangers = new mobile.TouchPillButton(cx - 170, FlxG.height - 54, 160, 36, 'CHANGERS', () -> {
			if (!movedBack && !selectedWeek)
			{
				persistentUpdate = false;
				openSubState(new GameplayChangersSubstate());
			}
		});
		mobileBtnReset = new mobile.TouchPillButton(cx + 10, FlxG.height - 54, 160, 36, 'RESET SCORE', () -> {
			if (!movedBack && !selectedWeek)
			{
				persistentUpdate = false;
				openSubState(new ResetScoreSubState('', curDifficulty, '', curWeek));
			}
		});
		add(mobileBtnChangers);
		add(mobileBtnReset);
		#end
		add(scoreText);
		add(txtWeekTitle);

		changeWeek();
		changeDifficulty();

		super.create();
		substates.StickerTransitionSubState.tryPlayExitOn(this);
	}

	override public function onResize(Width:Int, Height:Int)
	{
		super.onResize(Width, Height);
		if (bgYellow != null) { bgYellow.scale.set(FlxG.width, 386); bgYellow.updateHitbox(); }
		if (blackBarThingie != null) { blackBarThingie.scale.set(FlxG.width, 56); blackBarThingie.updateHitbox(); }
		if (txtWeekTitle != null) txtWeekTitle.x = FlxG.width - (txtWeekTitle.width + 10);
		if (leftArrow != null) leftArrow.x = FlxG.width - 430;
		if (rightArrow != null && leftArrow != null) rightArrow.x = leftArrow.x + 376;
		if (sprDifficulty != null && leftArrow != null) sprDifficulty.x = leftArrow.x + 60 + (308 - sprDifficulty.width) / 3;
		if (grpWeekText != null)
		{
			for (item in grpWeekText.members)
				if (item != null) item.screenCenter(X);
		}
		if (grpWeekCharacters != null)
		{
			for (i in 0...grpWeekCharacters.members.length)
			{
				var ch = grpWeekCharacters.members[i];
				if (ch != null) ch.x = (FlxG.width * 0.25) * (1 + i) - 150;
			}
		}
		if (tracksSprite != null) tracksSprite.x = FlxG.width * 0.07 + 100 - tracksSprite.width * 0.5;
		if (txtTracklist != null && tracksSprite != null) txtTracklist.x = tracksSprite.x + (tracksSprite.width - txtTracklist.width) * 0.5;
	}

	override function closeSubState() {
		persistentUpdate = true;
		changeWeek();
		super.closeSubState();
	}

	override function update(elapsed:Float)
	{
		if(WeekData.weeksList.length < 1)
		{
			if (controls.BACK && !movedBack && !selectedWeek)
			{
				FlxG.sound.play(Paths.sound('cancelMenu'));
				movedBack = true;
				MusicBeatState.switchState(new MainMenuState());
			}
			super.update(elapsed);
			return;
		}

		// scoreText.setFormat(Paths.font("vcr.ttf"), 32);
		if(intendedScore != lerpScore)
		{
			lerpScore = Math.floor(FlxMath.lerp(intendedScore, lerpScore, Math.exp(-elapsed * 30)));
			if(Math.abs(intendedScore - lerpScore) < 10) lerpScore = intendedScore;
	
			scoreText.text = Language.getPhrase('week_score', 'WEEK SCORE: {1}', [lerpScore]);
		}

		// FlxG.watch.addQuick('font', scoreText.font);

		if (!movedBack && !selectedWeek)
		{
			var changeDiff = false;
			if (controls.UI_UP_P)
			{
				changeWeek(-1);
				FlxG.sound.play(Paths.sound('scrollMenu'));
				changeDiff = true;
			}

			if (controls.UI_DOWN_P)
			{
				changeWeek(1);
				FlxG.sound.play(Paths.sound('scrollMenu'));
				changeDiff = true;
			}

			if(FlxG.mouse.wheel != 0)
			{
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
				changeWeek(-FlxG.mouse.wheel);
				changeDifficulty();
			}

			if (controls.UI_RIGHT || (FlxG.mouse.pressed && FlxG.mouse.overlaps(rightArrow)))
				rightArrow.animation.play('press');
			else
				rightArrow.animation.play('idle');

			if (controls.UI_LEFT || (FlxG.mouse.pressed && FlxG.mouse.overlaps(leftArrow)))
				leftArrow.animation.play('press');
			else
				leftArrow.animation.play('idle');

			if (controls.UI_RIGHT_P || (FlxG.mouse.justPressed && FlxG.mouse.overlaps(rightArrow)))
				changeDifficulty(1);
			else if (controls.UI_LEFT_P || (FlxG.mouse.justPressed && FlxG.mouse.overlaps(leftArrow)))
				changeDifficulty(-1);
			else if (changeDiff)
				changeDifficulty();

			#if mobile
			if (FlxG.mouse.justPressed)
			{
				var overUI:Bool = (mobileBtnChangers != null && mobileBtnChangers.overlapsPointer())
					|| (mobileBtnReset != null && mobileBtnReset.overlapsPointer())
					|| FlxG.mouse.overlaps(leftArrow) || FlxG.mouse.overlaps(rightArrow);
				swipeActive = !overUI && FlxG.mouse.screenY > 410 && FlxG.mouse.screenX > 320 && FlxG.mouse.screenX < 880;
				swipeLastY = FlxG.mouse.screenY;
				swipeAccumY = 0;
			}
			else if (FlxG.mouse.pressed && swipeActive)
			{
				var dy:Float = FlxG.mouse.screenY - swipeLastY;
				swipeLastY = FlxG.mouse.screenY;
				swipeAccumY += dy;
				var stepPx:Float = 65;
				while (swipeAccumY <= -stepPx)
				{
					changeWeek(1);
					FlxG.sound.play(Paths.sound('scrollMenu'));
					changeDifficulty();
					swipeAccumY += stepPx;
				}
				while (swipeAccumY >= stepPx)
				{
					changeWeek(-1);
					FlxG.sound.play(Paths.sound('scrollMenu'));
					changeDifficulty();
					swipeAccumY -= stepPx;
				}
			}
			else if (FlxG.mouse.justReleased)
			{
				swipeActive = false;
			}
			#end

			if(FlxG.keys.justPressed.CONTROL)
			{
				persistentUpdate = false;
				openSubState(new GameplayChangersSubstate());
			}
			else if(controls.RESET)
			{
				persistentUpdate = false;
				openSubState(new ResetScoreSubState('', curDifficulty, '', curWeek));
				//FlxG.sound.play(Paths.sound('scrollMenu'));
			}
			else if (controls.ACCEPT)
				selectWeek();
		}

		if (controls.BACK && !movedBack && !selectedWeek)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'));
			movedBack = true;
			MusicBeatState.switchState(new MainMenuState());
		}

		super.update(elapsed);
		
		if (grpWeekText != null && grpWeekText.members.length > 0)
		{
			var safeWeek:Int = (curWeek >= 0 && curWeek < grpWeekText.members.length) ? curWeek : 0;
			var curItem:MenuItem = grpWeekText.members[safeWeek];
			var offY:Float = (curItem != null) ? curItem.targetY : 0;
			for (num => item in grpWeekText.members)
				if (item != null)
					item.y = FlxMath.lerp(item.targetY - offY + 480, item.y, Math.exp(-elapsed * 10.2));

			if (grpLocks != null)
			{
				for (num => lock in grpLocks.members)
				{
					if (lock != null && lock.ID >= 0 && lock.ID < grpWeekText.members.length)
					{
						var targetItem:MenuItem = grpWeekText.members[lock.ID];
						if (targetItem != null)
							lock.y = targetItem.y + targetItem.height/2 - lock.height/2;
					}
				}
			}
		}
	}

	#if mobile
	var mobileBtnChangers:mobile.TouchPillButton;
	var mobileBtnReset:mobile.TouchPillButton;
	var swipeActive:Bool = false;
	var swipeLastY:Float = 0;
	var swipeAccumY:Float = 0;
	#end

	var movedBack:Bool = false;
	var selectedWeek:Bool = false;
	var stopspamming:Bool = false;

	function selectWeek()
	{
		if (!weekIsLocked(loadedWeeks[curWeek].fileName))
		{
			// We can't use Dynamic Array .copy() because that crashes HTML5, here's a workaround.
			var songArray:Array<String> = [];
			var leWeek:Array<Dynamic> = loadedWeeks[curWeek].songs;
			for (i in 0...leWeek.length) {
				songArray.push(leWeek[i][0]);
			}

			if (backend.CNECompact.isActive() && songArray.length > 0 && backend.CNECompact.isCodenameSong(Mods.currentModDirectory, songArray[0]))
			{
				var diffName:String = Difficulty.getString(curDifficulty);
				backend.CNECompact.loadWeekSongs(songArray, Mods.currentModDirectory, diffName);
				selectedWeek = true;
				if (stopspamming == false)
				{
					FlxG.sound.play(Paths.sound('confirmMenu'));
					#if mobile
					mobile.MobileHaptic.vibrate(38, 180);
					#end
					grpWeekText.members[curWeek].isFlashing = true;
					for (char in grpWeekCharacters.members)
						if (char.character != '' && char.hasConfirmAnimation)
							char.animation.play('confirm');
					stopspamming = true;
				}
				LoadingState.prepareToCodenameSong();
				new FlxTimer().start(1, function(tmr:FlxTimer)
				{
					LoadingState.loadAndSwitchState(new states.PlayState(), true);
					FreeplayState.destroyFreeplayVocals();
				});
				#if (MODS_ALLOWED && DISCORD_ALLOWED)
				DiscordClient.loadModRPC();
				#end
				return;
			}

			// Nevermind that's stupid lmao
			try
			{
				PlayState.storyPlaylist = songArray;
				PlayState.isStoryMode = true;
				selectedWeek = true;
	
				var diffic = Difficulty.getFilePath(curDifficulty);
				if(diffic == null) diffic = '';
	
				PlayState.storyDifficulty = curDifficulty;
				backend.VSliceModCompat.activeVoiceTrack = '';
				backend.VSliceModCompat.activeVoiceTrackOverlayMod = '';
	
				Song.loadFromJson(PlayState.storyPlaylist[0].toLowerCase() + diffic, PlayState.storyPlaylist[0].toLowerCase());
				if (PlayState.SONG == null)
				{
					trace('ERROR! Missing chart for story song: ' + PlayState.storyPlaylist[0]);
					selectedWeek = false;
					FlxG.sound.play(Paths.sound('cancelMenu'));
					return;
				}
				PlayState.campaignScore = 0;
				PlayState.campaignMisses = 0;
				PlayState.resetCampaignResultTallies();
			}
			catch(e:Dynamic)
			{
				trace('ERROR! $e');
				return;
			}
			
			if (stopspamming == false)
			{
				FlxG.sound.play(Paths.sound('confirmMenu'));
				#if mobile
				mobile.MobileHaptic.vibrate(38, 180);
				#end

				grpWeekText.members[curWeek].isFlashing = true;
				for (char in grpWeekCharacters.members)
				{
					if (char.character != '' && char.hasConfirmAnimation)
					{
						char.animation.play('confirm');
					}
				}
				stopspamming = true;
			}

			var directory = StageData.forceNextDirectory;
			LoadingState.loadNextDirectory();
			StageData.forceNextDirectory = directory;

			@:privateAccess
			if(PlayState._lastLoadedModDirectory != Mods.currentModDirectory)
			{
				trace('CHANGED MOD DIRECTORY, RELOADING STUFF');
				Paths.freeGraphicsFromMemory();
			}
			LoadingState.prepareToSong();
			new FlxTimer().start(1, function(tmr:FlxTimer)
			{
				#if !SHOW_LOADING_SCREEN if (FlxG.sound.music != null) FlxG.sound.music.stop(); #end
				LoadingState.loadAndSwitchState(new PlayState(), true);
				FreeplayState.destroyFreeplayVocals();
			});
			
			#if (MODS_ALLOWED && DISCORD_ALLOWED)
			DiscordClient.loadModRPC();
			#end
		}
		else FlxG.sound.play(Paths.sound('cancelMenu'));
	}

	function changeDifficulty(change:Int = 0)
	{
		curDifficulty += change;

		if (curDifficulty < 0)
			curDifficulty = Difficulty.list.length-1;
		if (curDifficulty >= Difficulty.list.length)
			curDifficulty = 0;

		WeekData.setDirectoryFromWeek(loadedWeeks[curWeek]);

		var diff:String = Difficulty.getString(curDifficulty, false);
		var diffSlug = Paths.formatToSongPath(diff);
		var newImage:FlxGraphic = Paths.image('menudifficulties/' + diffSlug);
		var isFallback:Bool = false;
		if(newImage == null)
		{
			newImage = buildFallbackDifficultyGraphic(diff, diffSlug);
			isFallback = (newImage != null);
		}

		if(newImage == null || !Paths.isGraphicValid(newImage))
		{
			if (isFallback && diff != null && diffSlug != null)
			{
				_fallbackDiffCache.remove('__diff_fallback_' + diffSlug);
				newImage = buildFallbackDifficultyGraphic(diff, diffSlug);
			}
			else
			{
				newImage = buildFallbackDifficultyGraphic(diff, diffSlug);
				isFallback = (newImage != null);
			}
		}

		if(newImage == null || !Paths.isGraphicValid(newImage))
		{
			sprDifficulty.visible = false;
		}
		else
		{
			sprDifficulty.visible = true;
			if(sprDifficulty.graphic != newImage)
			{
				try
				{
					sprDifficulty.loadGraphic(newImage);
				}
				catch (_:Dynamic)
				{
					sprDifficulty.visible = false;
					return;
				}
				if (isFallback)
				{
					newImage.persist = false;
					newImage.destroyOnNoUse = true;
				}
				sprDifficulty.x = leftArrow.x + 60;
				sprDifficulty.x += (308 - sprDifficulty.width) / 3;
				sprDifficulty.alpha = 0;
				sprDifficulty.y = leftArrow.y - sprDifficulty.height + 50;

				FlxTween.cancelTweensOf(sprDifficulty);
				FlxTween.tween(sprDifficulty, {y: sprDifficulty.y + 30, alpha: 1}, 0.07);
			}
		}
		lastDifficultyName = diff;

		#if !switch
		intendedScore = Highscore.getWeekScore(loadedWeeks[curWeek].fileName, curDifficulty);
		#end
	}

	static var _fallbackDiffCache:Map<String, FlxGraphic> = new Map();
	function buildFallbackDifficultyGraphic(diff:String, slug:String):FlxGraphic
	{
		if (diff == null || diff.trim().length == 0) return null;
		var key = '__diff_fallback_' + slug;
		if (_fallbackDiffCache.exists(key))
		{
			var existing:FlxGraphic = _fallbackDiffCache.get(key);
			if (Paths.isGraphicValid(existing))
				return existing;
			_fallbackDiffCache.remove(key);
		}

		var label = diff.trim().toUpperCase();
		var col:FlxColor = switch (slug)
		{
			case 'erect': 0xFFFF7AF2;
			case 'nightmare': 0xFFB05CFF;
			case 'flip': 0xFF5FEBFF;
			default: 0xFFFFD84A;
		};

		var tmp = new FlxText(0, 0, 0, label, 46);
		tmp.setFormat(Paths.font('vcr.ttf'), 46, col, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		tmp.borderSize = 4;
		tmp.drawFrame(true);

		var srcBmp:openfl.display.BitmapData = (tmp.framePixels != null) ? tmp.framePixels : ((tmp.graphic != null) ? tmp.graphic.bitmap : null);
		var result:FlxGraphic = null;
		if (srcBmp != null && srcBmp.width > 0 && srcBmp.height > 0)
		{
			var outW = Std.int(Math.max(180, Math.min(300, srcBmp.width + 16)));
			var outH = 66;
			var outBmp = new openfl.display.BitmapData(outW, outH, true, 0x00000000);
			var s = Math.min(1.0, Math.min((outW - 10) / srcBmp.width, (outH - 6) / srcBmp.height));
			var mat = new openfl.geom.Matrix();
			mat.scale(s, s);
			mat.translate((outW - srcBmp.width * s) * 0.5, (outH - srcBmp.height * s) * 0.5);
			outBmp.draw(srcBmp, mat, null, null, null, true);
			result = FlxGraphic.fromBitmapData(outBmp, false, key);
			// defer destroyOnNoUse=true until after loadGraphic increments useCount
			result.persist = false;
			result.destroyOnNoUse = false;
			_fallbackDiffCache.set(key, result);
		}
		tmp.destroy();
		return result;
	}

	var lerpScore:Int = 49324858;
	var intendedScore:Int = 0;

	function changeWeek(change:Int = 0)
	{
		curWeek += change;

		if (curWeek >= loadedWeeks.length)
			curWeek = 0;
		if (curWeek < 0)
			curWeek = loadedWeeks.length - 1;

		var leWeek:WeekData = loadedWeeks[curWeek];
		WeekData.setDirectoryFromWeek(leWeek);

		var leName:String = Language.getPhrase('storyname_${leWeek.fileName}', leWeek.storyName);
		txtWeekTitle.text = leName.toUpperCase();
		txtWeekTitle.x = FlxG.width - (txtWeekTitle.width + 10);

		var unlocked = !weekIsLocked(leWeek.fileName);
		for (num => item in grpWeekText.members)
		{
			item.alpha = 0.6;
			if (num - curWeek == 0 && unlocked)
				item.alpha = 1;
		}

		var vsVisBg:Dynamic = backend.VSliceModCompat.getVSliceLevelVisuals(leWeek.folder, leWeek.fileName);
		bgSprite.visible = true;
		if (vsVisBg != null && vsVisBg.background != null && Std.string(vsVisBg.background).length > 0)
		{
			var parsedBg:Null<FlxColor> = CoolUtil.parseFlxColorSafe(Std.string(vsVisBg.background));
			if (parsedBg != null)
			{
				bgYellow.color = parsedBg;
				bgSprite.visible = false;
			}
			else
			{
				bgYellow.color = 0xFFF9CF51;
				bgSprite.visible = false;
			}
		}
		else
		{
			bgYellow.color = 0xFFF9CF51;
			var assetName:String = leWeek.weekBackground;
			if(assetName == null || assetName.length < 1) {
				bgSprite.visible = false;
			} else {
				var bgGraphic:FlxGraphic = Paths.image('menubackgrounds/menu_' + assetName);
				if (bgGraphic != null)
				{
					bgSprite.loadGraphic(bgGraphic);
					bgSprite.setGraphicSize(FlxG.width, 386);
					bgSprite.updateHitbox();
					bgSprite.x = 0;
				}
				else
				{
					bgSprite.visible = false;
				}
			}
		}
		PlayState.storyWeek = curWeek;

		Difficulty.loadFromWeek();
		difficultySelectors.visible = unlocked;

		if(Difficulty.list.contains(Difficulty.getDefault()))
			curDifficulty = Math.round(Math.max(0, Difficulty.defaultList.indexOf(Difficulty.getDefault())));
		else
			curDifficulty = 0;

		var newPos:Int = Difficulty.list.indexOf(lastDifficultyName);
		//trace('Pos of ' + lastDifficultyName + ' is ' + newPos);
		if(newPos > -1)
		{
			curDifficulty = newPos;
		}
		updateText();
	}

	function weekIsLocked(name:String):Bool {
		var leWeek:WeekData = WeekData.weeksLoaded.get(name);
		return WeekData.isWeekLocked(leWeek);
	}

	function updateText()
	{
		var leWeek:WeekData = loadedWeeks[curWeek];
		var vsVisChars:Dynamic = backend.VSliceModCompat.getVSliceLevelVisuals(leWeek.folder, leWeek.fileName);
		var hasCustomBg:Bool = (vsVisChars != null && vsVisChars.background != null && Std.string(vsVisChars.background).length > 0);
		if (vsVisChars != null && vsVisChars.props != null && Std.isOfType(vsVisChars.props, Array))
		{
			var propsArr:Array<Dynamic> = cast vsVisChars.props;
			for (i in 0...grpWeekCharacters.length)
			{
				if (i < propsArr.length && propsArr[i] != null)
					grpWeekCharacters.members[i].applyVSliceProp(propsArr[i], vsVisChars.modBaseDir, vsVisChars.modFolder, hasCustomBg);
				else
					grpWeekCharacters.members[i].changeCharacter('');
			}
		}
		else
		{
			var weekArray:Array<String> = leWeek.weekCharacters;
			for (i in 0...grpWeekCharacters.length) {
				grpWeekCharacters.members[i].changeCharacter(weekArray[i]);
			}
		}

		var stringThing:Array<String> = [];
		for (i in 0...leWeek.songs.length) {
			stringThing.push(leWeek.songs[i][0]);
		}

		if (leWeek.fileName == 'sserafim' && stringThing.length == 1 && stringThing[0].toLowerCase() == 'spaghetti')
		{
			// Match official Funkin SserafimLevel.getSongDisplayNames subtitle lines
			stringThing = ['SPAGHETTI', '(feat. j-hope of BTS)', '(Clean ver.)'];
		}

		txtTracklist.text = '';
		for (i in 0...stringThing.length)
		{
			txtTracklist.text += stringThing[i] + '\n';
		}

		txtTracklist.text = txtTracklist.text.toUpperCase();

		txtTracklist.screenCenter(X);
		txtTracklist.x -= FlxG.width * 0.35;
		if (txtTracklist.x < 12) txtTracklist.x = 12;

		#if !switch
		intendedScore = Highscore.getWeekScore(loadedWeeks[curWeek].fileName, curDifficulty);
		#end
	}
}
