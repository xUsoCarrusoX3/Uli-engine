package backend;

import flixel.FlxState;
import backend.PsychCamera;

class MusicBeatState extends FlxState
{
	private var curSection:Int = 0;
	private var stepsToDo:Int = 0;

	private var curStep:Int = 0;
	private var curBeat:Int = 0;

	private var curDecStep:Float = 0;
	private var curDecBeat:Float = 0;
	public var controls(get, never):Controls;
	private function get_controls()
	{
		return Controls.instance;
	}

	var _psychCameraInitialized:Bool = false;

	public var variables:Map<String, Dynamic> = new Map<String, Dynamic>();
	public static function getVariables()
		return getState().variables;

	#if mobile
	public var touchPad:mobile.TouchPad;
	#end

	var _globalInviteCam:flixel.FlxCamera = null;
	var _globalInviteGroup:flixel.group.FlxGroup = null;
	var _globalInviteTxt:flixel.text.FlxText = null;
	var _globalInviteLastId:String = '';
	var _globalInviteJoining:Bool = false;
	var _inviteTypeEligible:Null<Bool> = null;
	#if android
	var _allowExtArchiveCheck:Bool = true;
	var _isPlayStateRef:Bool = false;
	#end
	static var _lastSavedFullscreen:Null<Bool> = null;

	public static function isGlobalInviteEligibleFor(st:flixel.FlxState):Bool
	{
		if (st == null || online.OnlineManager.isInMatch() || online.OnlineManager.room != null) return false;
		if (Std.isOfType(st, online.states.OnlineMenuState) || Std.isOfType(st, online.states.OnlineRoomState)) return false;
		return Std.isOfType(st, states.MainMenuState)
			|| Std.isOfType(st, states.FreeplayState)
			|| Std.isOfType(st, states.FreeplayCategoryState)
			|| Std.isOfType(st, states.StoryMenuState)
			|| Std.isOfType(st, states.ModsMenuState)
			|| Std.isOfType(st, states.AchievementsMenuState)
			|| Std.isOfType(st, states.editors.MasterEditorMenu)
			|| Std.isOfType(st, options.OptionsState);
	}

	public static function isSuggestionEligibleFor(st:flixel.FlxState):Bool
	{
		if (st == null || online.OnlineManager.isInMatch() || st.subState != null) return false;
		if (Std.isOfType(st, online.states.OnlineMenuState) || Std.isOfType(st, online.states.OnlineRoomState))
			return !online.OnlineManager.inMatch;
		return isGlobalInviteEligibleFor(st);
	}

	#if CHECK_FOR_UPDATES
	public static function isUpdatePromptEligibleFor(st:flixel.FlxState):Bool
	{
		if (st == null || online.OnlineManager.isInMatch()) return false;
		if (st.subState != null || @:privateAccess st._requestedSubState != null) return false;
		if (backend.ui.PsychUIInputText.focusOn != null) return false;
		if (Std.isOfType(st, states.PlayState)
			|| Std.isOfType(st, states.LoadingState)
			|| Std.isOfType(st, states.ErrorState)
			|| Std.isOfType(st, states.FlashingState)
			|| Std.isOfType(st, states.FreeplayBootState)
			|| Std.isOfType(st, states.LanguageBootState)
			#if android
			|| Std.isOfType(st, states.AndroidAssetsExtractState)
			#end
		) return false;
		if (Std.isOfType(st, states.TitleState) && @:privateAccess cast(st, states.TitleState).transitioning) return false;
		if (Std.isOfType(st, states.MainMenuState) && @:privateAccess cast(st, states.MainMenuState).selectedSomethin) return false;
		return true;
	}
	#end

	public function canOpenSuggestionNow():Bool
	{
		return backend.ui.PsychUIInputText.focusOn == null;
	}

	function computeInviteTypeEligible():Bool
	{
		if (Std.isOfType(this, online.states.OnlineMenuState) || Std.isOfType(this, online.states.OnlineRoomState)) return false;
		return Std.isOfType(this, states.MainMenuState)
			|| Std.isOfType(this, states.FreeplayState)
			|| Std.isOfType(this, states.FreeplayCategoryState)
			|| Std.isOfType(this, states.StoryMenuState)
			|| Std.isOfType(this, states.ModsMenuState)
			|| Std.isOfType(this, states.AchievementsMenuState)
			|| Std.isOfType(this, states.editors.MasterEditorMenu)
			|| Std.isOfType(this, options.OptionsState);
	}

	function isGlobalInviteEligible():Bool
	{
		if (_inviteTypeEligible == null) _inviteTypeEligible = computeInviteTypeEligible();
		return _inviteTypeEligible && !online.OnlineManager.isInMatch() && online.OnlineManager.room == null;
	}

	public function updateGlobalInviteFromSubstate(elapsed:Float)
	{
		if (!isGlobalInviteEligible()) return;
		syncGlobalInviteBanner();
		if (!persistentUpdate && _globalInviteGroup != null && _globalInviteGroup.visible && _globalInviteGroup.active)
			_globalInviteGroup.update(elapsed);
	}

	public function syncGlobalInviteBanner()
	{
		if (!isGlobalInviteEligible()) return;
		var inv = online.OnlineManager.pendingInvite;
		var hasInv:Bool = (inv != null && inv.roomId != null && inv.roomId.length > 0 && !online.OnlineManager.areInvitesSilenced());
		if (!hasInv)
		{
			if (_globalInviteGroup != null && _globalInviteGroup.visible)
			{
				_globalInviteGroup.visible = false;
				_globalInviteGroup.active = false;
				_globalInviteLastId = '';
			}
			return;
		}
		if (_globalInviteGroup == null)
		{
			_globalInviteCam = new flixel.FlxCamera();
			_globalInviteCam.bgColor.alpha = 0;
			FlxG.cameras.add(_globalInviteCam, false);

			_globalInviteGroup = new flixel.group.FlxGroup();
			add(_globalInviteGroup);

			var bw = Std.int(Math.min(720, FlxG.width - 32));
			var bx:Float = Math.round((FlxG.width - bw) * 0.5);
			var by:Float = FlxG.height - 86;
			_globalInviteGroup.add(online.OnlineUiKit.makeGlassPanel(bx, by, bw, 52, 0xF2152038, 14, online.OnlineUiKit.ACCENT_GREEN, 1.4, true, _globalInviteCam));
			_globalInviteTxt = backend.ui.MiuixUI.makeText(bx + 16, by + 17, bw - 318, '', 13, online.OnlineUiKit.TXT_PRIMARY, true, flixel.text.FlxText.FlxTextAlign.LEFT, _globalInviteCam);
			_globalInviteGroup.add(_globalInviteTxt);

			var joinBtn = new backend.ui.MiuixUI.MiuixButton(bx + bw - 294, by + 9, 88, 34, Language.getPhrase('online_accept_btn', 'Accept'), function()
			{
				var curInv = online.OnlineManager.pendingInvite;
				online.OnlineManager.clearPendingInvite();
				syncGlobalInviteBanner();
				if (curInv != null && curInv.roomId != null && curInv.roomId.length > 0 && !_globalInviteJoining)
				{
					_globalInviteJoining = true;
					FlxG.sound.play(Paths.sound('confirmMenu'), 0.65);
					online.OnlineManager.onRoomJoined = function()
					{
						online.OnlineManager.onRoomJoined = null;
						online.OnlineManager.onErrorMessage = null;
						_globalInviteJoining = false;
						MusicBeatState.switchState(new online.states.OnlineRoomState());
					};
					online.OnlineManager.onErrorMessage = function(err:String)
					{
						online.OnlineManager.onRoomJoined = null;
						online.OnlineManager.onErrorMessage = null;
						_globalInviteJoining = false;
						MusicBeatState.switchState(new online.states.OnlineMenuState(err));
					};
					online.OnlineManager.joinRoom(curInv.roomId, curInv.password != null ? curInv.password : '');
				}
			}, online.OnlineUiKit.ACCENT_GREEN, online.OnlineUiKit.ACCENT_GREEN_HOVER, 0xFF062012, 10, 12, _globalInviteCam);
			_globalInviteGroup.add(joinBtn);

			var declineBtn = new backend.ui.MiuixUI.MiuixButton(bx + bw - 198, by + 9, 84, 34, Language.getPhrase('online_decline_btn', 'Decline'), function()
			{
				online.OnlineManager.clearPendingInvite();
				syncGlobalInviteBanner();
			}, online.OnlineUiKit.BG_CARD, online.OnlineUiKit.BG_CARD_HOVER, online.OnlineUiKit.TXT_SECONDARY, 10, 12, _globalInviteCam);
			_globalInviteGroup.add(declineBtn);

			var silenceBtn = new backend.ui.MiuixUI.MiuixButton(bx + bw - 106, by + 9, 94, 34, Language.getPhrase('online_decline_5m_btn', 'Decline 5m'), function()
			{
				online.OnlineManager.silenceAllInvitesForMinutes(5.0);
				syncGlobalInviteBanner();
			}, 0xFF541C24, 0xFF702430, 0xFFFFB4AB, 10, 11, _globalInviteCam);
			_globalInviteGroup.add(silenceBtn);
		}
		// Keep invite camera on top of any menu/substate cameras
		if (_globalInviteCam != null && FlxG.cameras != null && FlxG.cameras.list.length > 0 && FlxG.cameras.list[FlxG.cameras.list.length - 1] != _globalInviteCam)
		{
			FlxG.cameras.remove(_globalInviteCam, false);
			FlxG.cameras.add(_globalInviteCam, false);
		}
		var sig = inv.from + '|' + inv.roomId;
		if (_globalInviteLastId != sig)
		{
			_globalInviteLastId = sig;
			var rLabel:String = (inv.roomName != null && inv.roomName.length > 0) ? inv.roomName : inv.roomId;
			if (_globalInviteTxt != null)
				_globalInviteTxt.text = Language.getPhrase('online_invite_received', '{1} invited you to "{2}"', [inv.from, rLabel]);
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.65);
		}
		#if !android
		FlxG.mouse.visible = true;
		#end
		_globalInviteGroup.visible = true;
		_globalInviteGroup.active = true;
	}

	override public function onResize(Width:Int, Height:Int)
	{
		super.onResize(Width, Height);
		backend.WidescreenUtil.refitTrackedBackgrounds();
	}

	static var _navStartAt:Float = 0.0;
	static var _navDestroyStartAt:Float = 0.0;
	static var _navFromName:String = '';
	static var _navToName:String = '';
	static var _navHadTrans:Bool = false;
	var _navTimingLogged:Bool = false;

	static function shortStateName(st:FlxState):String
	{
		if (st == null) return 'null';
		var cls = Type.getClass(st);
		var name = cls != null ? Type.getClassName(cls) : 'unknown';
		if (name == null) return 'unknown';
		var dot = name.lastIndexOf('.');
		return dot >= 0 ? name.substr(dot + 1) : name;
	}

	override public function destroy()
	{
		if (_navStartAt > 0 && _navDestroyStartAt <= 0)
			_navDestroyStartAt = haxe.Timer.stamp();
		backend.WidescreenUtil.clearScreenCenterTracking();
		var camDrop = _globalInviteCam;
		_globalInviteCam = null;
		_globalInviteGroup = null;
		_globalInviteTxt = null;
		super.destroy();
		if (camDrop != null && FlxG.cameras != null)
		{
			try { FlxG.cameras.remove(camDrop, true); } catch (_:Dynamic) {}
		}
	}

	public static function ensureMouseCursorAlive(showOnDesktop:Bool = false)
	{
		#if (!mobile && FLX_MOUSE)
		try
		{
			if (FlxG.mouse == null) return;
			backend.ui.DesktopMouseAutoHide.ensureCursorLoaded();
			if (showOnDesktop && (Controls.instance == null || !Controls.instance.controllerMode))
			{
				FlxG.mouse.visible = true;
				if (FlxG.mouse.useSystemCursor)
					openfl.ui.Mouse.show();
			}
		}
		catch (_:Dynamic) {}
		#end
	}

	override function create() {
		var skip = FlxTransitionableState.skipNextTransOut || ClientPrefs.data.reduceMotion;
		#if MODS_ALLOWED Mods.updatedOnState = false; #end

		if(!_psychCameraInitialized) initPsychCamera();

		super.create();
		try {
			var stName:String = Type.getClassName(Type.getClass(this));
			if (stName != null) {
				var dotIdx:Int = stName.lastIndexOf(".");
				if (dotIdx >= 0) stName = stName.substr(dotIdx + 1);
				var modDir:String = #if MODS_ALLOWED (Mods.currentModDirectory != null ? Mods.currentModDirectory : "") #else "" #end;
				backend.NativeCrashGuard.setBreadcrumb("State=" + stName + " | Mod=" + modDir);
			}
		} catch (_:Dynamic) {}
		var isMouseMenu = Std.isOfType(this, states.ModsMenuState)
			|| Std.isOfType(this, states.FreeplayState)
			|| Std.isOfType(this, states.FreeplayCategoryState)
			|| Std.isOfType(this, online.states.OnlineMenuState)
			|| Std.isOfType(this, online.states.OnlineHubState)
			|| Std.isOfType(this, online.states.OnlineRoomState)
			|| Std.isOfType(this, online.states.OnlineResultsState)
			|| Std.isOfType(this, states.editors.ChartingState);
		ensureMouseCursorAlive(isMouseMenu);
		_inviteTypeEligible = computeInviteTypeEligible();
		#if android
		_allowExtArchiveCheck = !Std.isOfType(this, states.ModsMenuState) && !Std.isOfType(this, states.LoadingState);
		_isPlayStateRef = Std.isOfType(this, states.PlayState);
		#end
		if (isGlobalInviteEligible())
			online.OnlineManager.connectQuietMain();
		if (isSuggestionEligibleFor(this))
			online.OnlineManager.fetchActiveSuggestionsAsync();
		#if CHECK_FOR_UPDATES
		if (isUpdatePromptEligibleFor(this))
			backend.UpdateChecker.checkAsync();
		#end

		#if mobile
		var isEditorState = Std.isOfType(this, states.editors.ChartingState)
			|| Std.isOfType(this, states.editors.CharacterEditorState)
			|| Std.isOfType(this, states.editors.StageEditorState)
			|| Std.isOfType(this, states.editors.WeekEditorState)
			|| Std.isOfType(this, states.editors.DialogueEditorState)
			|| Std.isOfType(this, states.editors.DialogueCharacterEditorState)
			|| Std.isOfType(this, states.editors.MenuCharacterEditorState)
			|| Std.isOfType(this, states.editors.NoteSplashEditorState)
			|| Std.isOfType(this, states.editors.ChartRecorderState)
			|| Std.isOfType(this, states.editors.ModchartEditorState)
			|| Std.isOfType(this, online.states.OnlineMenuState)
			|| Std.isOfType(this, online.states.OnlineHubState)
			|| Std.isOfType(this, online.states.OnlineRoomState)
			|| Std.isOfType(this, online.states.OnlineResultsState)
			|| Std.isOfType(this, states.LoadingState)
			|| Std.isOfType(this, states.MainMenuState)
			|| Std.isOfType(this, states.ModsMenuState)
			|| Std.isOfType(this, online.states.GameBananaBrowserState);
		if (!Std.isOfType(this, states.PlayState) && !isEditorState)
		{
			touchPad = new mobile.TouchPad();
			add(touchPad);
		}
		#end

		if(!skip) {
			openSubState(new CustomFadeTransition(0.5, true));
		}
		FlxTransitionableState.skipNextTransOut = false;
		timePassedOnState = 0;
	}

	public function initPsychCamera():PsychCamera
	{
		var camera = new PsychCamera();
		FlxG.cameras.reset(camera);
		FlxG.cameras.setDefaultDrawTarget(camera, true);
		_psychCameraInitialized = true;
		//trace('initialized psych camera ' + Sys.cpuTime());
		return camera;
	}

	public static var timePassedOnState:Float = 0;
	override function update(elapsed:Float)
	{
		if (!_navTimingLogged)
		{
			_navTimingLogged = true;
			if (_navStartAt > 0)
			{
				var nowT = haxe.Timer.stamp();
				var totalMs = Math.round((nowT - _navStartAt) * 1000);
				var swMs = _navDestroyStartAt > 0 ? Math.round((nowT - _navDestroyStartAt) * 1000) : totalMs;
				var curName = shortStateName(this);
				backend.DebugTrace.code('STATE_TIME', _navFromName + ' -> ' + curName + ' total=' + totalMs + 'ms switch=' + swMs + 'ms trans=' + (_navHadTrans ? '1' : '0'));
				_navStartAt = 0.0;
				_navDestroyStartAt = 0.0;
				_navFromName = '';
				_navToName = '';
				_navHadTrans = false;
			}
		}
		online.OnlineManager.poll();
		syncGlobalInviteBanner();
		#if CHECK_FOR_UPDATES
		if (isUpdatePromptEligibleFor(this) && backend.UpdateChecker.hasPendingUpdatePrompt())
		{
			backend.UpdateChecker.isPromptOpen = true;
			states.MainMenuState.showOutdatedWarning = false;
			if (!(Std.isOfType(this, online.states.OnlineMenuState) || Std.isOfType(this, online.states.OnlineRoomState)))
				persistentUpdate = false;
			openSubState(new substates.OutdatedSubState());
		}
		#end
		if (canOpenSuggestionNow() && isSuggestionEligibleFor(this) && online.OnlineManager.tryOpenPendingSuggestion(this))
		{
			if (!(Std.isOfType(this, online.states.OnlineMenuState) || Std.isOfType(this, online.states.OnlineRoomState)))
				persistentUpdate = false;
		}
		#if android
		if (_allowExtArchiveCheck && backend.ModImporter.hasPendingExternalArchive())
		{
			if (_isPlayStateRef)
			{
				states.PlayState.seenCutscene = false;
				states.PlayState.deathCounter = 0;
				Paths.playMenuMusic(0.7);
			}
			FlxTransitionableState.skipNextTransIn = true;
			FlxTransitionableState.skipNextTransOut = true;
			MusicBeatState.switchState(new states.ModsMenuState(null, true));
			return;
		}
		#end
		//everyStep();
		var oldStep:Int = curStep;
		timePassedOnState += elapsed;

		updateCurStep();
		updateBeat();

		if (oldStep != curStep)
		{
			// V-Slice Song scripts trigger videos and events on step 0 (and late countdown steps like -1).
			var minStep:Int = (states.PlayState.isVSliceSongSession && Std.isOfType(this, states.PlayState)) ? -4 : 1;
			if (curStep > oldStep && oldStep >= (minStep - 1) && (curStep - oldStep) <= 12)
			{
				var targetStep:Int = curStep;
				for (stepIdx in (oldStep + 1)...(targetStep + 1))
				{
					curStep = stepIdx;
					curBeat = Math.floor(curStep / 4);
					if (curStep >= minStep)
						stepHit();
				}
				curDecBeat = curDecStep / 4;
			}
			else if (curStep >= minStep)
			{
				stepHit();
			}

			if(PlayState.SONG != null)
			{
				if (oldStep < curStep)
					updateSection();
				else
					rollbackSection();
			}
		}

		if(FlxG.save.data != null && _lastSavedFullscreen != FlxG.fullscreen)
		{
			_lastSavedFullscreen = FlxG.fullscreen;
			FlxG.save.data.fullscreen = FlxG.fullscreen;
		}
		
		for (stage in stages)
			if (stage != null && stage.exists && stage.active)
				stage.update(elapsed);

		super.update(elapsed);
	}

	private function updateSection()
	{
		if(stepsToDo < 1) stepsToDo = Math.round(getBeatsOnSection() * 4);
		while(curStep >= stepsToDo)
		{
			curSection++;
			var beats:Float = getBeatsOnSection();
			stepsToDo += Math.round(beats * 4);
			sectionHit();
		}
	}

	private function rollbackSection()
	{
		if(curStep < 0) return;

		var lastSection:Int = curSection;
		curSection = 0;
		stepsToDo = 0;
		for (i in 0...PlayState.SONG.notes.length)
		{
			if (PlayState.SONG.notes[i] != null)
			{
				stepsToDo += Math.round(getBeatsOnSection() * 4);
				if(stepsToDo > curStep) break;
				
				curSection++;
			}
		}

		if(curSection > lastSection) sectionHit();
	}

	private function updateBeat()
	{
		curBeat = Math.floor(curStep / 4);
		curDecBeat = curDecStep/4;
	}

	private function updateCurStep()
	{
		var lastChange = Conductor.getBPMFromSeconds(Conductor.songPosition);

		var shit = ((Conductor.songPosition - ClientPrefs.data.noteOffset) - lastChange.songTime) / lastChange.stepCrochet;
		curDecStep = lastChange.stepTime + shit;
		curStep = lastChange.stepTime + Math.floor(shit);
	}

	public static function switchState(nextState:FlxState = null) {
		if(nextState == null) nextState = FlxG.state;
		try {
			_navStartAt = haxe.Timer.stamp();
			_navDestroyStartAt = 0.0;
			_navFromName = shortStateName(FlxG.state);
			_navToName = shortStateName(nextState);
			_navHadTrans = !(FlxTransitionableState.skipNextTransIn || ClientPrefs.data.reduceMotion);
			backend.DebugTrace.code('STATE', Type.getClassName(Type.getClass(nextState)));
		} catch (_:Dynamic) {}
		if(nextState == FlxG.state)
		{
			resetState();
			return;
		}

		if(FlxTransitionableState.skipNextTransIn || ClientPrefs.data.reduceMotion) FlxG.switchState(nextState);
		else startTransition(nextState);
		FlxTransitionableState.skipNextTransIn = false;
	}

	public static var isResettingState:Bool = false;

	public static function resetState() {
		if(FlxTransitionableState.skipNextTransIn || ClientPrefs.data.reduceMotion)
		{
			isResettingState = true;
			FlxG.resetState();
		}
		else startTransition();
		FlxTransitionableState.skipNextTransIn = false;
	}

	// Custom made Trans in
	public static function startTransition(nextState:FlxState = null)
	{
		if(nextState == null)
			nextState = FlxG.state;

		FlxG.state.openSubState(new CustomFadeTransition(0.5, false));
		if(nextState == FlxG.state)
			CustomFadeTransition.finishCallback = function() {
				isResettingState = true;
				FlxG.resetState();
			};
		else
			CustomFadeTransition.finishCallback = function() {
				isResettingState = false;
				FlxG.switchState(nextState);
			};
	}

	public static function getState():MusicBeatState {
		return cast (FlxG.state, MusicBeatState);
	}

	public function stepHit()
	{
		for (stage in stages)
		{
			if (stage != null && stage.exists && stage.active)
			{
				stage.curStep = curStep;
				stage.curDecStep = curDecStep;
				stage.stepHit();
			}
		}

		if (curStep % 4 == 0)
			beatHit();
	}

	public var stages:Array<BaseStage> = [];
	public function beatHit()
	{
		//trace('Beat: ' + curBeat);
		for (stage in stages)
		{
			if (stage != null && stage.exists && stage.active)
			{
				stage.curBeat = curBeat;
				stage.curDecBeat = curDecBeat;
				stage.beatHit();
			}
		}
	}

	public function sectionHit()
	{
		//trace('Section: ' + curSection + ', Beat: ' + curBeat + ', Step: ' + curStep);
		for (stage in stages)
		{
			if (stage != null && stage.exists && stage.active)
			{
				stage.curSection = curSection;
				stage.sectionHit();
			}
		}
	}

	function stagesFunc(func:BaseStage->Void)
	{
		for (stage in stages)
			if(stage != null && stage.exists && stage.active)
				func(stage);
	}

	function getBeatsOnSection()
	{
		var val:Null<Float> = 4;
		if(PlayState.SONG != null && PlayState.SONG.notes[curSection] != null) val = PlayState.SONG.notes[curSection].sectionBeats;
		return val == null ? 4 : val;
	}
}
