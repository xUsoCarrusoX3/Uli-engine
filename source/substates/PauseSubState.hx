package substates;

import backend.WeekData;
import backend.Highscore;
import backend.Song;

import flixel.util.FlxStringUtil;

import states.StoryMenuState;
import states.FreeplayState;
import options.OptionsState;

class PauseSubState extends MusicBeatSubstate
{
	public static var PAUSE_MENU_ENTRIES_STANDARD:Array<Dynamic> = [];
	var grpMenuShit:FlxTypedGroup<Alphabet>;

	var menuItems:Array<String> = [];
	var menuItemsOG:Array<String> = ['Resume', 'Restart Song', 'Change Difficulty', 'Options', 'Exit to menu'];
	var difficultyChoices = [];
	var curSelected:Int = 0;

	var pauseMusic:FlxSound;
	var _pauseMusicStreamed:openfl.media.Sound = null;
	var practiceText:FlxText;
	var skipTimeText:FlxText;
	var skipTimeTracker:Alphabet;
	var curTime:Float = Math.max(0, Conductor.songPosition);

	var missingTextBG:FlxSprite;
	var missingText:FlxText;

	public static var songName:String = null;
	public static var musicSuffix:String = null;
	public static var MUSIC_FINAL_VOLUME:Float = 0.75;
	var pauseCam:FlxCamera;
	private var pauseAuxButtons:mobile.TouchAuxButtons = null;
	private var cnePauseScript:backend.CNECompact.CneHScript = null;
	private var hasCnePauseScript:Bool = false;

	override function create()
	{
		var isOnline:Bool = online.OnlineManager.isInMatch();
		var isCutscenePause:Bool = (!isOnline && PlayState.instance != null && PlayState.instance.isVSliceSession() && PlayState.instance.inCutscene);
		if (isOnline)
		{
			menuItemsOG = ['Resume', 'Return to Lobby', 'Leave Room'];
			cantUnpause = 0.25;
		}
		else if (isCutscenePause)
		{
			menuItemsOG = (PlayState.instance.videoCutscene != null)
				? ['Resume', 'Skip Cutscene', 'Restart Cutscene', 'Options', 'Exit to menu']
				: ['Resume', 'Skip Cutscene', 'Options', 'Exit to menu'];
		}
		else
		{
		if(Difficulty.list.length < 2) menuItemsOG.remove('Change Difficulty'); //No need to change difficulty if there is only one!
		if(PlayState.chartingMode)
		{
			menuItemsOG.insert(2, 'Leave Charting Mode');
			var num = 0;
			if(!PlayState.instance.startingSong)
			{
				num = 1;
				menuItemsOG.insert(3, 'Skip Time');
			}
			menuItemsOG.insert(3 + num, 'End Song');
			menuItemsOG.insert(4 + num, 'Toggle Practice Mode');
			menuItemsOG.insert(5 + num, 'Toggle Botplay');
			var optIdx:Int = menuItemsOG.indexOf('Options');
			if (optIdx < 0) optIdx = menuItemsOG.length - 1;
			menuItemsOG.insert(optIdx, 'Stage Editor');
			menuItemsOG.insert(optIdx + 1, 'Modchart Editor');
			menuItemsOG.insert(optIdx + 2, 'Chart Editor');
			menuItemsOG.insert(optIdx + 3, 'Character Editor');
			menuItemsOG.insert(optIdx + 4, 'Chart Recorder');
		} else if(PlayState.instance.practiceMode && !PlayState.instance.startingSong)
			menuItemsOG.insert(3, 'Skip Time');
		#if mobile
		if (!PlayState.chartingMode)
		{
			var optIdx:Int = menuItemsOG.indexOf('Options');
			if (optIdx < 0) optIdx = menuItemsOG.length - 1;
			menuItemsOG.insert(optIdx, 'Chart Editor');
			menuItemsOG.insert(optIdx + 1, 'Character Editor');
			menuItemsOG.insert(optIdx + 2, 'Stage Editor');
			menuItemsOG.insert(optIdx + 3, 'Modchart Editor');
			menuItemsOG.insert(optIdx + 4, 'Chart Recorder');
		}
		#end
		if (backend.modchart.ModchartRuntime.pendingPlaytestReturnToEditor)
		{
			var exitIdx:Int = menuItemsOG.indexOf('Exit to menu');
			if (exitIdx >= 0) menuItemsOG[exitIdx] = 'Return to Modchart Editor';
		}
		}
		menuItems = menuItemsOG;

		for (i in 0...Difficulty.list.length) {
			var diff:String = Difficulty.getString(i);
			difficultyChoices.push(diff);
		}
		difficultyChoices.push('BACK');

		pauseMusic = new FlxSound();
		var pauseMusicTargetVol:Float = 0.5;
		var pauseMusicFadeRate:Float = 0.01;
		if (!isOnline)
		{
			try
			{
				var pauseSong:String = getPauseSong();
				if(pauseSong != null)
				{
					var streamedPause:openfl.media.Sound = Paths.loadMusicStreamed(pauseSong);
					if (streamedPause != null)
					{
						_pauseMusicStreamed = streamedPause;
						pauseMusic.loadEmbedded(streamedPause, true, true);
					}
					else
					{
						pauseMusic.loadEmbedded(Paths.music(pauseSong), true, true);
					}
					if (PlayState.instance != null && PlayState.instance.isVSliceSession())
					{
						var isCustomVsPause = (musicSuffix != null && musicSuffix.length > 0 && pauseSong.indexOf('breakfast$musicSuffix') >= 0);
						pauseMusicTargetVol = isCustomVsPause ? 1.0 : 0.75;
						pauseMusicFadeRate = isCustomVsPause ? 0.25 : 0.15;
					}
				}
			}
			catch(e:Dynamic) {}
			pauseMusic.volume = 0;
			var pLen:Int = Std.int(Math.max(0, pauseMusic.length / 2));
			pauseMusic.play(false, pLen > 0 ? FlxG.random.int(0, pLen) : 0);
		}
		_pauseMusicTargetVol = pauseMusicTargetVol;
		_pauseMusicFadeRate = pauseMusicFadeRate;

		FlxG.sound.list.add(pauseMusic);

		var bg = new FlxSprite(-20, -20).makeGraphic(1, 1, FlxColor.BLACK);
		bg.scale.set(FlxG.width + 100, FlxG.height + 100);
		bg.updateHitbox();
		bg.alpha = 0;
		bg.scrollFactor.set();
		add(bg);

		var levelInfo = new FlxText(20, 15, 0, PlayState.SONG.song, 32);
		levelInfo.scrollFactor.set();
		levelInfo.setFormat(Paths.font("vcr.ttf"), 32);
		levelInfo.updateHitbox();
		add(levelInfo);

		var levelDifficulty = new FlxText(20, 15 + 32, 0, Difficulty.getString().toUpperCase(), 32);
		levelDifficulty.scrollFactor.set();
		levelDifficulty.setFormat(Paths.font('vcr.ttf'), 32);
		levelDifficulty.updateHitbox();
		add(levelDifficulty);

		var blueballedTxt = new FlxText(20, 15 + 64, 0, Language.getPhrase("blueballed", "Blueballed: {1}", [PlayState.deathCounter]), 32);
		blueballedTxt.scrollFactor.set();
		blueballedTxt.setFormat(Paths.font('vcr.ttf'), 32);
		blueballedTxt.updateHitbox();
		add(blueballedTxt);

		practiceText = new FlxText(20, 15 + 101, 0, Language.getPhrase("Practice Mode").toUpperCase(), 32);
		practiceText.scrollFactor.set();
		practiceText.setFormat(Paths.font('vcr.ttf'), 32);
		practiceText.x = FlxG.width - (practiceText.width + 20);
		practiceText.updateHitbox();
		practiceText.visible = PlayState.instance.practiceMode;
		add(practiceText);

		var chartingText = new FlxText(20, 15 + 101, 0, Language.getPhrase("Charting Mode").toUpperCase(), 32);
		chartingText.scrollFactor.set();
		chartingText.setFormat(Paths.font('vcr.ttf'), 32);
		chartingText.x = FlxG.width - (chartingText.width + 20);
		chartingText.y = FlxG.height - (chartingText.height + 20);
		chartingText.updateHitbox();
		chartingText.visible = PlayState.chartingMode;
		add(chartingText);

		blueballedTxt.alpha = 0;
		levelDifficulty.alpha = 0;
		levelInfo.alpha = 0;

		levelInfo.x = FlxG.width - (levelInfo.width + 20);
		levelDifficulty.x = FlxG.width - (levelDifficulty.width + 20);
		blueballedTxt.x = FlxG.width - (blueballedTxt.width + 20);

		FlxTween.tween(bg, {alpha: 0.6}, 0.4, {ease: FlxEase.quartInOut});
		FlxTween.tween(levelInfo, {alpha: 1, y: 20}, 0.4, {ease: FlxEase.quartInOut, startDelay: 0.3});
		FlxTween.tween(levelDifficulty, {alpha: 1, y: levelDifficulty.y + 5}, 0.4, {ease: FlxEase.quartInOut, startDelay: 0.5});
		FlxTween.tween(blueballedTxt, {alpha: 1, y: blueballedTxt.y + 5}, 0.4, {ease: FlxEase.quartInOut, startDelay: 0.7});

		grpMenuShit = new FlxTypedGroup<Alphabet>();
		add(grpMenuShit);

		missingTextBG = new FlxSprite(-50, -50).makeGraphic(1, 1, FlxColor.BLACK);
			missingTextBG.scale.set(FlxG.width + 100, FlxG.height + 100);
			missingTextBG.updateHitbox();
		missingTextBG.alpha = 0.6;
		missingTextBG.visible = false;
		add(missingTextBG);
		
		missingText = new FlxText(50, 0, FlxG.width - 100, '', 24);
		missingText.setFormat(Paths.font("vcr.ttf"), 24, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
		missingText.scrollFactor.set();
		missingText.visible = false;
		add(missingText);

		var pauseScriptPath:String = (!isOnline && PlayState.instance != null && PlayState.instance.isCNESession())
			? backend.CNECompact.CnePaths.script('data/states/PauseSubState')
			: null;
		hasCnePauseScript = (pauseScriptPath != null && backend.CNECompact.CneAssets.exists(pauseScriptPath));

		regenMenu();
		pauseCam = new backend.PsychCamera();
		pauseCam.bgColor.alpha = 0;
		FlxG.cameras.add(pauseCam, false);
		cameras = [pauseCam];

		super.create();

		if (hasCnePauseScript)
		{
			cnePauseScript = new backend.CNECompact.CneHScript(pauseScriptPath);
			cnePauseScript.setParent(this);
			cnePauseScript.set('camera', pauseCam);
			cnePauseScript.set('cameras', cameras);
			cnePauseScript.set('members', members);
			cnePauseScript.set('menuItems', menuItems);
			cnePauseScript.set('curSelected', curSelected);
			cnePauseScript.set('pauseMusic', pauseMusic);
			cnePauseScript.set('controls', backend.CNECompact.CnePlayerSettings.solo.controls);
			cnePauseScript.set('add', function(obj:flixel.FlxBasic) return add(obj));
			cnePauseScript.set('insert', function(pos:Int, obj:flixel.FlxBasic) return insert(pos, obj));
			cnePauseScript.set('remove', function(obj:flixel.FlxBasic, ?splice:Bool = false) return remove(obj, splice));
			cnePauseScript.load();
			cnePauseScript.call('create');
			cnePauseScript.call('postCreate');
			cnePauseScript.call('onPause');
		}

		#if mobile
		if (ClientPrefs.data.auxButtonsEnabled && ClientPrefs.data.auxButtonsMode == 'Gameplay + Pause')
		{
			pauseAuxButtons = new mobile.TouchAuxButtons();
			pauseAuxButtons.cameras = [pauseCam];
			add(pauseAuxButtons);
		}
		#end
	}
	
	function getPauseSong()
	{
		if (PlayState.instance != null && PlayState.instance.isVSliceSession() && musicSuffix != null && musicSuffix.length > 0)
		{
			for (cand in ['breakfast$musicSuffix/breakfast$musicSuffix', 'breakfast$musicSuffix'])
			{
				var p:String = Paths.getPath('music/$cand.${Paths.SOUND_EXT}', SOUND);
				#if sys
				if (sys.FileSystem.exists(p)) return cand;
				#end
				if (openfl.utils.Assets.exists(p, SOUND)) return cand;
			}
		}
		var formattedSongName:String = (songName != null ? Paths.formatToSongPath(songName) : '');
		var formattedPauseMusic = Paths.formatToSongPath(ClientPrefs.data.pauseMusic);
		if(formattedSongName == 'none' || (formattedSongName != 'none' && formattedPauseMusic == 'none')) return null;

		return (formattedSongName != '') ? formattedSongName : formattedPauseMusic;
	}

	var _pauseMusicTargetVol:Float = 0.5;
	var _pauseMusicFadeRate:Float = 0.01;
	var holdTime:Float = 0;
	var cantUnpause:Float = 0.15;
	var swipeActive:Bool = false;
	var swipeLastY:Float = 0;
	var swipeAccumY:Float = 0;
	override function update(elapsed:Float)
	{
		cantUnpause -= elapsed;
		if (pauseMusic.volume < _pauseMusicTargetVol)
			pauseMusic.volume = Math.min(_pauseMusicTargetVol, pauseMusic.volume + _pauseMusicFadeRate * elapsed);

		super.update(elapsed);
		if (cnePauseScript != null)
		{
			cnePauseScript.set('curSelected', curSelected);
			cnePauseScript.call('update', [elapsed]);
		}

		var backPressed:Bool = controls.BACK #if android || FlxG.android.justReleased.BACK #end;
		if(backPressed && cantUnpause <= 0)
		{
			close();
			return;
		}

		if(FlxG.keys.justPressed.F5 && !online.OnlineManager.isInMatch())
		{
			FlxTransitionableState.skipNextTransIn = true;
			FlxTransitionableState.skipNextTransOut = true;
			PlayState.nextReloadAll = true;
			MusicBeatState.resetState();
		}

		updateSkipTextStuff();
		if (controls.UI_UP_P)
		{
			changeSelection(-1);
		}
		if (controls.UI_DOWN_P)
		{
			changeSelection(1);
		}

		if (FlxG.mouse.wheel != 0)
		{
			changeSelection(-FlxG.mouse.wheel);
		}

		if (FlxG.mouse.justPressed)
		{
			swipeActive = !(controls.UI_UP || controls.UI_DOWN || controls.UI_LEFT || controls.UI_RIGHT || controls.ACCEPT || controls.BACK);
			swipeLastY = FlxG.mouse.screenY;
			swipeAccumY = 0;
		}
		else if (FlxG.mouse.pressed && swipeActive)
		{
			if (controls.UI_UP || controls.UI_DOWN || controls.UI_LEFT || controls.UI_RIGHT || controls.ACCEPT || controls.BACK)
			{
				swipeActive = false;
			}
			else
			{
				var dy:Float = FlxG.mouse.screenY - swipeLastY;
				swipeLastY = FlxG.mouse.screenY;
				swipeAccumY += dy;
				var stepPx:Float = 55;
				while (swipeAccumY <= -stepPx)
				{
					changeSelection(1);
					swipeAccumY += stepPx;
				}
				while (swipeAccumY >= stepPx)
				{
					changeSelection(-1);
					swipeAccumY -= stepPx;
				}
			}
		}
		else if (FlxG.mouse.justReleased)
		{
			swipeActive = false;
		}

		var daSelected:String = menuItems[curSelected];
		switch (daSelected)
		{
			case 'Skip Time':
				if (controls.UI_LEFT_P)
				{
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
					curTime -= 1000;
					holdTime = 0;
				}
				if (controls.UI_RIGHT_P)
				{
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
					curTime += 1000;
					holdTime = 0;
				}

				if(controls.UI_LEFT || controls.UI_RIGHT)
				{
					holdTime += elapsed;
					if(holdTime > 0.5)
					{
						curTime += 45000 * elapsed * (controls.UI_LEFT ? -1 : 1);
					}

					if(curTime >= FlxG.sound.music.length) curTime -= FlxG.sound.music.length;
					else if(curTime < 0) curTime += FlxG.sound.music.length;
					updateSkipTimeText();
				}
		}

		var clickedCurrentItem = false;
		if (FlxG.mouse.justPressed && cantUnpause <= 0 #if mobile && !mobile.TouchPad.isAnyPointerOver() #end)
		{
			var mp = FlxG.mouse.getScreenPosition(pauseCam);
			for (i in 0...grpMenuShit.members.length)
			{
				var it = grpMenuShit.members[i];
				if (it != null && mp.x >= it.x - 16 && mp.x <= it.x + it.width + 24 && mp.y >= it.y - 12 && mp.y <= it.y + it.height + 12)
				{
					if (i == curSelected)
						clickedCurrentItem = true;
					else
					{
						curSelected = i;
						changeSelection(0);
					}
					break;
				}
			}
			mp.put();
		}

		if ((controls.ACCEPT && cantUnpause <= 0) || clickedCurrentItem)
		{
			if (menuItems == difficultyChoices)
			{
				var songLowercase = Paths.formatToSongPath(PlayState.SONG.song);
				var poop:String = Highscore.formatSong(songLowercase, curSelected);
				try
				{
					if(menuItems.length - 1 != curSelected && difficultyChoices.contains(daSelected))
					{
						if (PlayState.instance != null && PlayState.instance.isCNESession())
						{
							var cneSong = (backend.CNECompact.pendingChart != null && backend.CNECompact.pendingChart.meta != null)
								? backend.CNECompact.pendingChart.meta.name : PlayState.SONG.song;
							var cneChart = backend.CNECompact.loadChartForPlay(backend.CNECompact.activeMod, cneSong, daSelected, backend.CNECompact.variation);
							if (cneChart != null)
							{
								backend.CNECompact.loadLoadedChart(cneChart, backend.CNECompact.activeMod, daSelected, backend.CNECompact.variation);
								PlayState.storyDifficulty = curSelected;
								MusicBeatState.resetState();
								FlxG.sound.music.volume = 0;
								PlayState.changedDifficulty = true;
								return;
							}
						}
						var prevSong = PlayState.SONG;
						Song.loadFromJson(poop, songLowercase);
						if (PlayState.SONG == null)
						{
							PlayState.SONG = prevSong;
							throw new haxe.Exception('Missing chart file: data/$songLowercase/$poop.json');
						}
						PlayState.storyDifficulty = curSelected;
						MusicBeatState.resetState();
						FlxG.sound.music.volume = 0;
						PlayState.changedDifficulty = true;
						PlayState.chartingMode = false;
						return;
					}
				}
				catch(e:haxe.Exception)
				{
					trace('ERROR! ${e.message}');
	
					var errorStr:String = e.message;
					if(errorStr.startsWith('[lime.utils.Assets] ERROR:')) errorStr = 'Missing file: ' + errorStr.substring(errorStr.indexOf(songLowercase), errorStr.length-1); //Missing chart
					else errorStr += '\n\n' + e.stack;

					missingText.text = 'ERROR WHILE LOADING CHART:\n$errorStr';
					missingText.screenCenter(Y);
					missingText.visible = true;
					missingTextBG.visible = true;
					FlxG.sound.play(Paths.sound('cancelMenu'));

					super.update(elapsed);
					return;
				}

menuItems = menuItemsOG;
				regenMenu();
			}

			switch (daSelected)
			{
				case "Resume":
					close();
				case "Skip Cutscene":
					close();
					if (PlayState.instance != null)
					{
						if (PlayState.instance.videoCutscene != null)
							PlayState.instance.videoCutscene.skipCutsceneNow();
						else
						{
							PlayState.instance.inCutscene = false;
							if (PlayState.instance.endingSong)
								PlayState.instance.endSong();
							else
								PlayState.instance.startCountdown();
						}
					}
				case "Restart Cutscene":
					close();
					if (PlayState.instance != null && PlayState.instance.videoCutscene != null)
					{
						var vc = PlayState.instance.videoCutscene;
						#if VIDEOS_ALLOWED
						if (vc.videoSprite != null && vc.videoSprite.bitmap != null)
						{
							try { vc.videoSprite.bitmap.time = 0; } catch (_:Dynamic) {}
							vc.resume();
						}
						#end
					}
				case "Return to Lobby":
					close();
					PlayState.instance.canResync = false;
					if (FlxG.sound.music != null) FlxG.sound.music.stop();
					if (PlayState.instance.vocals != null) PlayState.instance.vocals.stop();
					if (PlayState.instance.opponentVocals != null) PlayState.instance.opponentVocals.stop();
					if (PlayState.instance.isCNESession() && PlayState.instance.cne != null)
					{
						if (PlayState.instance.cne.inst != null) PlayState.instance.cne.inst.stop();
						if (PlayState.instance.cne.vocals != null) PlayState.instance.cne.vocals.stop();
						if (PlayState.instance.cne.strumLines != null && PlayState.instance.cne.strumLines.members != null)
							for (sl in PlayState.instance.cne.strumLines.members)
								if (sl != null && sl.vocals != null) sl.vocals.stop();
					}
					if (online.OnlineManager.isHost())
					{
						online.OnlineManager.sendReturnLobby();
					}
					else
					{
						PlayState.instance.transitioning = true;
						PlayState.instance.persistentUpdate = false;
						FlxTimer.globalManager.clear();
						FlxTween.globalManager.clear();
						if (FlxG.cameras != null && FlxG.cameras.list != null)
						{
							for (cam in FlxG.cameras.list)
								if (cam != null) cam.setFilters([]);
						}
						if (FlxG.game != null) FlxG.game.setFilters([]);
						if (PlayState.instance.isCNESession())
							backend.CNECompact.clearPendingSong();
						online.OnlineManager.exitMatchToLobby();
						online.OnlineManager.clearGameplayCallbacks();
						Paths.playMenuMusic();
						if (online.OnlineManager.connected && online.OnlineManager.room != null)
							MusicBeatState.switchState(new online.states.OnlineRoomState());
						else
							MusicBeatState.switchState(new online.states.OnlineMenuState());
					}
				case "Leave Room":
					close();
					PlayState.instance.canResync = false;
					if (FlxG.sound.music != null) FlxG.sound.music.stop();
					if (PlayState.instance.vocals != null) PlayState.instance.vocals.stop();
					if (PlayState.instance.opponentVocals != null) PlayState.instance.opponentVocals.stop();
					if (PlayState.instance.isCNESession() && PlayState.instance.cne != null)
					{
						if (PlayState.instance.cne.inst != null) PlayState.instance.cne.inst.stop();
						if (PlayState.instance.cne.vocals != null) PlayState.instance.cne.vocals.stop();
						if (PlayState.instance.cne.strumLines != null && PlayState.instance.cne.strumLines.members != null)
							for (sl in PlayState.instance.cne.strumLines.members)
								if (sl != null && sl.vocals != null) sl.vocals.stop();
						backend.CNECompact.clearPendingSong();
					}
					if (FlxG.cameras != null && FlxG.cameras.list != null)
					{
						for (cam in FlxG.cameras.list)
							if (cam != null) cam.setFilters([]);
					}
					if (FlxG.game != null) FlxG.game.setFilters([]);
					online.OnlineManager.clearGameplayCallbacks();
					online.OnlineManager.leaveRoom();
					Mods.loadTopMod();
					Paths.playMenuMusic();
					MusicBeatState.switchState(new online.states.OnlineMenuState());
				case 'Change Difficulty':
					menuItems = difficultyChoices;
					deleteSkipTimeText();
					regenMenu();
				case 'Toggle Practice Mode':
					PlayState.instance.practiceMode = !PlayState.instance.practiceMode;
					PlayState.changedDifficulty = true;
					practiceText.visible = PlayState.instance.practiceMode;
					if (PlayState.instance.isCNESession()) PlayState.instance.cne.practiceMode = PlayState.instance.practiceMode;
				case "Restart Song":
					restartSong();
				case "Leave Charting Mode":
					backend.modchart.ModchartRuntime.pendingPlaytestReturnToEditor = false;
					backend.modchart.ModchartRuntime.pendingPlaytestProject = null;
					backend.modchart.ModchartRuntime.pendingPlaytestMeta = null;
					backend.modchart.ModchartRuntime.pendingPlaytestStartMs = 0;
					restartSong();
					PlayState.chartingMode = false;
				case 'Skip Time':
					if(PlayState.instance.isCNESession())
					{
						PlayState.instance.cne.skipTime(curTime);
						close();
						return;
					}
					if(curTime < Conductor.songPosition)
					{
						PlayState.startOnTime = curTime;
						restartSong(true);
					}
					else
					{
						if (curTime != Conductor.songPosition)
						{
							PlayState.instance.clearNotesBefore(curTime);
							PlayState.instance.setSongTime(curTime);
						}
						close();
					}
				case 'End Song':
					close();
					if (PlayState.instance.isCNESession())
					{
						PlayState.instance.cne.finishSong();
						return;
					}
					PlayState.instance.notes.clear();
					PlayState.instance.unspawnNotes = [];
					PlayState.instance.finishSong(true);
				case 'Toggle Botplay':
					PlayState.instance.cpuControlled = !PlayState.instance.cpuControlled;
					PlayState.changedDifficulty = true;
					if (PlayState.instance.botplayTxt != null)
					{
						PlayState.instance.botplayTxt.visible = PlayState.instance.cpuControlled;
						PlayState.instance.botplayTxt.alpha = 1;
					}
					if (PlayState.instance.isCNESession() && PlayState.instance.cne != null)
						PlayState.instance.cne.botplay = PlayState.instance.cpuControlled;
					PlayState.instance.botplaySine = 0;
				case 'Chart Editor':
					close();
					PlayState.instance.openChartEditor();
				case 'Character Editor':
					close();
					PlayState.instance.openCharacterEditor();
				case 'Stage Editor':
					close();
					PlayState.instance.openStageEditor();
				case 'Modchart Editor', 'Return to Modchart Editor':
					close();
					PlayState.instance.openModchartEditor();
				case 'Chart Recorder':
					close();
					PlayState.instance.openChartRecorder();
				case 'Options':
					PlayState.instance.paused = true; // For lua
					if (PlayState.instance.vocals != null) PlayState.instance.vocals.volume = 0;
					if (PlayState.instance.opponentVocals != null) PlayState.instance.opponentVocals.volume = 0;
					if (PlayState.instance.isCNESession() && PlayState.instance.cne != null)
					{
						if (PlayState.instance.cne.inst != null) PlayState.instance.cne.inst.volume = 0;
						if (PlayState.instance.cne.vocals != null) PlayState.instance.cne.vocals.volume = 0;
					}
					PlayState.instance.canResync = false;
					PlayState.restoreClientPrefsSnapshot();
					OptionsState.onPlayState = true;
					MusicBeatState.switchState(new OptionsState());
					if(ClientPrefs.data.pauseMusic != 'None')
					{
						FlxG.sound.playMusic(Paths.music(Paths.formatToSongPath(ClientPrefs.data.pauseMusic)), pauseMusic.volume);
						FlxTween.tween(FlxG.sound.music, {volume: 1}, 0.8);
						FlxG.sound.music.time = pauseMusic.time;
					}
				case "Exit to menu":
					if (backend.modchart.ModchartRuntime.pendingPlaytestReturnToEditor && PlayState.instance != null)
					{
						close();
						PlayState.instance.openModchartEditor();
						return;
					}
					if (PlayState.instance != null && PlayState.instance.isCNESession())
						backend.CNECompact.clearPendingSong();
					if (PlayState.instance != null && PlayState.instance.videoCutscene != null)
					{
						try { PlayState.instance.videoCutscene.destroy(); } catch (_:Dynamic) {}
						PlayState.instance.videoCutscene = null;
					}
					#if DISCORD_ALLOWED DiscordClient.resetClientID(); #end
					PlayState.deathCounter = 0;
					PlayState.seenCutscene = false;

					PlayState.instance.canResync = false;
					var hubRetState:flixel.FlxState = null;
					if (PlayState.instance != null && @:privateAccess PlayState.instance._isWatchingReplay)
					{
						online.competitive.CompetitiveReplay.pendingPlayMode = false;
						online.competitive.CompetitiveReplay.activePlayer = null;
						online.competitive.CompetitiveReplay.activeReplayData = null;
						if (!PlayState.isStoryMode)
							hubRetState = online.states.OnlineHubState.consumeReplayReturnState();
					}
					var vsStickers:Array<substates.StickerTransitionSubState.StickerEntry> = (PlayState.instance != null && PlayState.instance.isVSliceSession()) ? backend.VSliceModCompat.getActiveStickerEntries() : null;
					if (vsStickers != null && vsStickers.length > 0 && PlayState.instance != null)
					{
						var goStory:Bool = PlayState.isStoryMode;
						PlayState.changedDifficulty = false;
						PlayState.chartingMode = false;
						FlxG.camera.followLerp = 0;
						// prevent PlayState.closeSubState from resuming music/vocals or firing onResume during exit transition
						PlayState.instance.paused = false;
						if (FlxG.sound.music != null) FlxG.sound.music.stop();
						if (PlayState.instance.vocals != null) PlayState.instance.vocals.stop();
						if (PlayState.instance.opponentVocals != null) PlayState.instance.opponentVocals.stop();
						close();
						PlayState.instance.openSubState(new substates.StickerTransitionSubState(vsStickers, function():flixel.FlxState
						{
							Mods.loadTopMod();
							Paths.playMenuMusic();
							if (hubRetState != null) return hubRetState;
							return goStory ? cast new StoryMenuState() : cast new FreeplayState();
						}));
						return;
					}
					if (backend.CNECompact.inModMenuMode && !online.OnlineManager.isInMatch())
					{
						PlayState.changedDifficulty = false;
						PlayState.chartingMode = false;
						FlxG.camera.followLerp = 0;
						backend.CNECompact.clearPendingSong();
						MusicBeatState.switchState(backend.CNECompact.createModMenuReturnState());
						return;
					}
					Mods.loadTopMod();
					if (hubRetState != null)
					{
						Paths.playMenuMusic();
						MusicBeatState.switchState(hubRetState);
					}
					else if(PlayState.isStoryMode)
					{
						MusicBeatState.switchState(new StoryMenuState());
						Paths.playMenuMusic();
					}
					else
					{
						Paths.playMenuMusic();
						LoadingState.loadFreeplay();
					}
					PlayState.changedDifficulty = false;
					PlayState.chartingMode = false;
					FlxG.camera.followLerp = 0;
			}
		}
	}

	function deleteSkipTimeText()
	{
		if(skipTimeText != null)
		{
			skipTimeText.kill();
			remove(skipTimeText);
			skipTimeText.destroy();
		}
		skipTimeText = null;
		skipTimeTracker = null;
	}

	public static function restartSong(noTrans:Bool = false)
	{
		if (ClientPrefs.data.vsliceRestartSong && !PlayState.changedDifficulty && PlayState.startOnTime <= 0 && PlayState.instance != null && !PlayState.instance.isCNESession() && !PlayState.instance.endingSong && !PlayState.instance.isDead)
		{
			// Defer V-Slice restart to the next PlayState.update() tick so custom Lua pause substates
			// (e.g. wii funkin V3's pause.lua) finish unwinding LuaJIT before lua.stop/lua_close runs
			PlayState.instance.canResync = false;
			PlayState.instance.paused = true;
			if (FlxG.sound.music != null) FlxG.sound.music.volume = 0;
			if (PlayState.instance.vocals != null) PlayState.instance.vocals.volume = 0;
			if (PlayState.instance.opponentVocals != null) PlayState.instance.opponentVocals.volume = 0;
			PlayState.instance.pendingVSliceRestart = true;
			PlayState.instance.persistentUpdate = true;
			if (FlxG.state != null && FlxG.state.subState != null)
				FlxG.state.subState.close();
			return;
		}

		PlayState.instance.paused = true; // For lua
		if (@:privateAccess PlayState.instance._isWatchingReplay && online.competitive.CompetitiveReplay.activeReplayData != null)
			online.competitive.CompetitiveReplay.pendingPlayMode = true;
		if (FlxG.sound.music != null) FlxG.sound.music.volume = 0;
		if (PlayState.instance.vocals != null) PlayState.instance.vocals.volume = 0;
		if (PlayState.instance.opponentVocals != null) PlayState.instance.opponentVocals.volume = 0;

		if(noTrans)
		{
			FlxTransitionableState.skipNextTransIn = true;
			FlxTransitionableState.skipNextTransOut = true;
			MusicBeatState.resetState();
			return;
		}
		MusicBeatState.startTransition();
	}

	override function destroy()
	{
		if (cnePauseScript != null)
		{
			cnePauseScript.call('onResume');
			cnePauseScript.call('onDestroy');
			cnePauseScript.destroy();
			cnePauseScript = null;
		}
		#if mobile
		if (pauseAuxButtons != null)
			pauseAuxButtons.deactivate();
		if (touchPad != null)
			touchPad.deactivate();
		#end
		if (pauseMusic != null)
		{
			try pauseMusic.stop() catch (_:Dynamic) {}
			pauseMusic.destroy();
			pauseMusic = null;
		}
		if (_pauseMusicStreamed != null)
		{
			Paths.releaseStreamedSound(_pauseMusicStreamed);
			_pauseMusicStreamed = null;
		}
		if (pauseCam != null)
		{
			if (FlxG.cameras.list.contains(pauseCam))
				FlxG.cameras.remove(pauseCam, true);
			else
				pauseCam.destroy();
			pauseCam = null;
		}
		super.destroy();
	}

	function changeSelection(change:Int = 0)
	{
		curSelected = FlxMath.wrap(curSelected + change, 0, menuItems.length - 1);
		for (num => item in grpMenuShit.members)
		{
			item.targetY = num - curSelected;
			item.alpha = 0.6;
			if (item.targetY == 0)
			{
				item.alpha = 1;
				if(item == skipTimeTracker)
				{
					curTime = Math.max(0, Conductor.songPosition);
					updateSkipTimeText();
				}
			}
		}
		missingText.visible = false;
		missingTextBG.visible = false;
		if (!hasCnePauseScript)
		{
			if (PlayState.instance != null && PlayState.instance.isCNESession())
				backend.CNECompact.CneCoolUtil.playMenuSFX(0, 0.4);
			else
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.4);
		}
	}

	function regenMenu() {
		for (i in 0...grpMenuShit.members.length)
		{
			var obj:Alphabet = grpMenuShit.members[0];
			obj.kill();
			grpMenuShit.remove(obj, true);
			obj.destroy();
		}

		for (num => str in menuItems) {
			var item = new Alphabet(90, 320, Language.getPhrase('pause_$str', str), true);
			item.isMenuItem = true;
			item.targetY = num;
			grpMenuShit.add(item);

			if(str == 'Skip Time')
			{
				skipTimeText = new FlxText(0, 0, 0, '', 64);
				skipTimeText.setFormat(Paths.font("vcr.ttf"), 64, FlxColor.WHITE, CENTER, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
				skipTimeText.scrollFactor.set();
				skipTimeText.borderSize = 2;
				skipTimeTracker = item;
				add(skipTimeText);

				updateSkipTextStuff();
				updateSkipTimeText();
			}
		}
		curSelected = 0;
		changeSelection();
	}
	
	function updateSkipTextStuff()
	{
		if(skipTimeText == null || skipTimeTracker == null) return;

		skipTimeText.x = skipTimeTracker.x + skipTimeTracker.width + 60;
		skipTimeText.y = skipTimeTracker.y;
		skipTimeText.visible = (skipTimeTracker.alpha >= 1);
	}

	function updateSkipTimeText()
		skipTimeText.text = FlxStringUtil.formatTime(Math.max(0, Math.floor(curTime / 1000)), false) + ' / ' + FlxStringUtil.formatTime(Math.max(0, Math.floor(FlxG.sound.music.length / 1000)), false);
}
