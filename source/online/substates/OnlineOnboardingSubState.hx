package online.substates;

import backend.ClientPrefs;
import backend.Language;
import backend.MusicBeatSubstate;
import backend.Paths;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import backend.ui.MiuixUI.MiuixInputField;
import backend.ui.PsychUIInputText;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import online.OnlineManager;
import online.OnlineUiKit;

using StringTools;

class OnlineOnboardingSubState extends MusicBeatSubstate
{
	var _onAccepted:Void->Void;
	var _onDeclined:Void->Void;
	var _camModal:FlxCamera;
	var _contentGroup:FlxGroup;

	var _step:Int = 0; // 0 = custom skins, 1 = online responsibility
	var _pendingStep:Int = -1;
	var _countdown:Float = 5.0;
	var _lastShownSecs:Int = -1;
	var _closing:Bool = false;

	var _primaryBtn:MiuixButton;
	var _secondaryBtn:MiuixButton;
	var _primaryBaseLbl:String = '';
	var _secondaryBaseLbl:String = '';
	var _lockBothOnCountdown:Bool = true;
	var _timerHintTxt:FlxText;

	inline static function tr(key:String, def:String, ?vals:Array<Dynamic>):String
		return Language.getPhrase(key, def, vals);

	public function new(onAccepted:Void->Void, onDeclined:Void->Void)
	{
		super();
		_onAccepted = onAccepted;
		_onDeclined = onDeclined;
		_step = (ClientPrefs.data.onlineCustomSkinsPromptSeen == true) ? 1 : 0;
	}

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;

		_camModal = new backend.PsychCamera();
		_camModal.bgColor.alpha = 0;
		FlxG.cameras.add(_camModal, false);
		cameras = [_camModal];

		var backdrop = OnlineUiKit.makeModalBackdrop(OnlineUiKit.WINDOW_DIM, 1.0, _camModal);
		add(backdrop);

		_contentGroup = new FlxGroup();
		_contentGroup.cameras = [_camModal];
		add(_contentGroup);

		buildStep(_step);
	}

	function clearContent()
	{
		_primaryBtn = null;
		_secondaryBtn = null;
		_timerHintTxt = null;
		if (_contentGroup != null)
		{
			while (_contentGroup.length > 0)
			{
				var m = _contentGroup.members[0];
				_contentGroup.remove(m, true);
				if (m != null) m.destroy();
			}
		}
	}

	function buildStep(stepIdx:Int)
	{
		clearContent();
		_step = stepIdx;
		_countdown = 5.0;
		_lastShownSecs = -1;
		_lockBothOnCountdown = (stepIdx == 0);

		var mw = Std.int(Math.min(736, FlxG.width - 52));
		var mh = 442;
		var mx:Float = Math.floor((FlxG.width - mw) * 0.5);
		var my:Float = Math.floor((FlxG.height - mh) * 0.5);
		var innerX:Float = mx + 32;
		var innerW:Int = mw - 64;

		_contentGroup.add(OnlineUiKit.makeGlassPanel(mx, my, mw, mh, 0xD8121622, 24, 0x4EFFFFFF, 1.15, false, _camModal));

		var isStep0 = (stepIdx == 0);
		var badgeTxt:String = isStep0
			? tr('online_onboard_badge_skins', 'Step 1 of 2')
			: tr('online_onboard_badge_terms', 'Step 2 of 2');
		_contentGroup.add(MiuixUI.makeText(innerX, my + 24, innerW, badgeTxt, 12, OnlineUiKit.TXT_MUTED, true, LEFT, _camModal));

		var titleStr:String = isStep0
			? tr('online_onboard_skins_title', 'Custom Player Skins')
			: tr('online_onboard_terms_title', 'Online Notice');
		_contentGroup.add(MiuixUI.makeText(innerX, my + 46, innerW, titleStr, 25, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));

		var bodyY:Float = my + 124;
		var bodyH = 136;
		_contentGroup.add(OnlineUiKit.makeGlassPanel(innerX, bodyY, innerW, bodyH, 0x1EFFFFFF, 16, 0x2CFFFFFF, 1.0, false, _camModal));

		var mainBodyStr:String = isStep0
			? tr('online_onboard_skins_body',
				'In Online Mode, other players can equip custom mod skins or characters with no automated moderation or content filters.\n\nWould you like to enable viewing other players\' custom skins?')
			: tr('online_onboard_terms_body',
				'Online Mode (rooms, shared content, display names, and chat) is unmoderated and reflects real-time user interactions.\n\nContent shared in rooms or chat belongs solely to the player who shares it. Accessing Online Mode is at your own discretion.');

		_contentGroup.add(MiuixUI.makeText(innerX + 20, bodyY + 14, innerW - 40, mainBodyStr, 14, OnlineUiKit.TXT_PRIMARY, false, LEFT, _camModal));

		// secondary clarification callout
		var noteY:Float = bodyY + bodyH + 12;
		var noteH = 74;
		var noteBgCol:Int = isStep0 ? OnlineUiKit.ACCENT_BLUE_BG : OnlineUiKit.ACCENT_RED_BG;
		var noteTxtCol:Int = isStep0 ? OnlineUiKit.ACCENT_BLUE_TXT : OnlineUiKit.ACCENT_RED_TXT;
		_contentGroup.add(OnlineUiKit.makeGlassPanel(innerX, noteY, innerW, noteH, noteBgCol, 12, 0, 0, false, _camModal));

		var noteStr:String = isStep0
			? tr('online_onboard_skins_note',
				'If disabled, other players appear as the song\'s default characters. You can still use your own skin and toggle this anytime in Online Settings.')
			: tr('online_onboard_terms_note',
				'If you decline, you will return to the Main Menu and your account will remain disconnected from Online services.');
		_contentGroup.add(MiuixUI.makeText(innerX + 18, noteY + 13, innerW - 36, noteStr, 12, noteTxtCol, false, LEFT, _camModal));

		// countdown status line
		_timerHintTxt = MiuixUI.makeText(innerX, noteY + noteH + 8, innerW, '', 11, OnlineUiKit.ACCENT_AMBER_TXT, true, CENTER, _camModal);
		_contentGroup.add(_timerHintTxt);

		// action buttons (cannot be dismissed via Back/Esc)
		var btnY:Float = my + mh - 68;
		var btnGap = 16;
		var btnW = Std.int((innerW - btnGap) * 0.5);

		if (isStep0)
		{
			_primaryBaseLbl = tr('online_onboard_btn_enable', 'Enable Skins');
			_secondaryBaseLbl = tr('online_onboard_btn_disable', 'Disable (Hide)');

			_primaryBtn = OnlineUiKit.styleMiuixSuccess(
				new MiuixButton(innerX, btnY, btnW, 48, _primaryBaseLbl, function() chooseCustomSkins(true),
					OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, 0xFFFFFFFF, 14, 14, _camModal), 14);
			_contentGroup.add(_primaryBtn);

			_secondaryBtn = OnlineUiKit.styleMiuixSecondary(
				new MiuixButton(innerX + btnW + btnGap, btnY, innerW - btnW - btnGap, 48, _secondaryBaseLbl, function() chooseCustomSkins(false),
					OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 14, 14, _camModal), 14);
			_contentGroup.add(_secondaryBtn);
		}
		else
		{
			_primaryBaseLbl = tr('online_onboard_btn_accept', 'Accept & Continue');
			_secondaryBaseLbl = tr('online_onboard_btn_decline', 'Decline & Exit');

			_primaryBtn = OnlineUiKit.styleMiuixSuccess(
				new MiuixButton(innerX, btnY, btnW, 48, _primaryBaseLbl, function() acceptTerms(),
					OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, 0xFFFFFFFF, 14, 14, _camModal), 14);
			_contentGroup.add(_primaryBtn);

			_secondaryBtn = OnlineUiKit.styleMiuixDangerSoft(
				new MiuixButton(innerX + btnW + btnGap, btnY, innerW - btnW - btnGap, 48, _secondaryBaseLbl, function() declineTerms(),
					OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED, OnlineUiKit.ACCENT_RED_TXT, 14, 14, _camModal), 14);
			_contentGroup.add(_secondaryBtn);
		}

		syncCountdownUi(true);
	}

	function syncCountdownUi(force:Bool = false)
	{
		var secs:Int = (_countdown > 0.0) ? Math.ceil(_countdown) : 0;
		if (!force && secs == _lastShownSecs) return;
		_lastShownSecs = secs;

		var locked = (secs > 0);
		if (_primaryBtn != null)
		{
			_primaryBtn.enabled = !locked;
			_primaryBtn.setText(locked ? (_primaryBaseLbl + ' (${secs}s)') : _primaryBaseLbl);
		}
		if (_secondaryBtn != null)
		{
			var secLocked = (_lockBothOnCountdown && locked);
			_secondaryBtn.enabled = !secLocked;
			_secondaryBtn.setText(secLocked ? (_secondaryBaseLbl + ' (${secs}s)') : _secondaryBaseLbl);
		}
		if (_timerHintTxt != null)
		{
			_timerHintTxt.text = locked
				? tr('online_onboard_wait_hint', 'Please read carefully — you can confirm in {1}s', [secs])
				: '';
		}
	}

	function chooseCustomSkins(enable:Bool)
	{
		if (_closing || _countdown > 0.0) return;
		FlxG.sound.play(Paths.sound('confirmMenu'));
		ClientPrefs.data.onlineCustomSkins = enable;
		ClientPrefs.data.onlineCustomSkinsPromptSeen = true;
		ClientPrefs.saveSettings();
		_pendingStep = 1;
	}

	function acceptTerms()
	{
		if (_closing || _countdown > 0.0) return;
		_closing = true;
		FlxG.sound.play(Paths.sound('confirmMenu'));
		ClientPrefs.data.onlineTermsAccepted = true;
		ClientPrefs.saveSettings();
		var cb = _onAccepted;
		close();
		if (cb != null) cb();
	}

	function declineTerms()
	{
		if (_closing) return;
		_closing = true;
		FlxG.sound.play(Paths.sound('confirmMenu'));
		ClientPrefs.data.onlineTermsAccepted = false;
		ClientPrefs.saveSettings();
		OnlineManager.disconnect();
		var cb = _onDeclined;
		close();
		if (cb != null) cb();
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if (_pendingStep >= 0)
		{
			var next = _pendingStep;
			_pendingStep = -1;
			buildStep(next);
			return;
		}

		if (_countdown > 0.0)
		{
			_countdown = Math.max(0.0, _countdown - Math.min(elapsed, 0.1));
			syncCountdownUi();
		}
		// deliberately ignore BACK/ESCAPE so these notices cannot be skipped
	}

	override function destroy()
	{
		super.destroy();
		if (_camModal != null)
		{
			if (FlxG.cameras.list.contains(_camModal))
				FlxG.cameras.remove(_camModal, true);
			else
				_camModal.destroy();
			_camModal = null;
		}
	}
}

class OnlineNicknamePromptSubState extends MusicBeatSubstate
{
	var _onSaved:String->Void;
	var _camModal:FlxCamera;
	var _input:MiuixInputField;
	var _saveBtn:MiuixButton;
	var _closing:Bool = false;

	inline static function tr(key:String, def:String, ?vals:Array<Dynamic>):String
		return Language.getPhrase(key, def, vals);

	public function new(onSaved:String->Void)
	{
		super();
		_onSaved = onSaved;
	}

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;
		#if mobile
		if (touchPad != null)
			touchPad.setActionButtonsVisible(false, false);
		#end

		_camModal = new backend.PsychCamera();
		_camModal.bgColor.alpha = 0;
		FlxG.cameras.add(_camModal, false);
		cameras = [_camModal];

		add(OnlineUiKit.makeModalBackdrop(OnlineUiKit.WINDOW_DIM, 1.0, _camModal));

		var mw = Std.int(Math.min(540, FlxG.width - 52));
		var mh = 256;
		var mx:Float = Math.floor((FlxG.width - mw) * 0.5);
		var my:Float = Math.floor((FlxG.height - mh) * 0.5);
		var innerX:Float = mx + 28;
		var innerW:Int = mw - 56;

		add(OnlineUiKit.makeGlassPanel(mx, my, mw, mh, 0xDF121622, 24, 0x4EFFFFFF, 1.15, false, _camModal));

		add(MiuixUI.makeText(innerX, my + 24, innerW, tr('online_nick_prompt_title', 'Choose your name'), 24, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));
		add(MiuixUI.makeText(innerX, my + 58, innerW, tr('online_nick_prompt_sub', 'Enter the player name other players will see.'), 13, OnlineUiKit.TXT_MUTED, false, LEFT, _camModal));

		_input = OnlineUiKit.themeInput(new MiuixInputField(innerX, my + 100, innerW, 46, '', tr('online_nickname_ph', 'Your player name'), 16, _camModal));
		_input.maxLength = 24;
		_input.onChange = function(_, cur) syncValidState(cur);
		_input.onSubmit = function() trySubmit();
		add(_input);

		var btnY:Float = my + mh - 72;
		_saveBtn = OnlineUiKit.styleMiuixSuccess(
			new MiuixButton(innerX, btnY, innerW, 48, tr('online_nick_prompt_btn', 'Continue'), function() trySubmit(),
				OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, 0xFFFFFFFF, 15, 14, _camModal), 14);
		add(_saveBtn);

		syncValidState('');
		#if !mobile
		if (_input != null && _input.input != null)
			PsychUIInputText.focusOn = _input.input;
		#end
	}

	function isValidName(raw:String):Bool
	{
		var clean:String = OnlineManager.stripNamePrefix(raw);
		return clean.length >= 2 && !OnlineManager.isDefaultGuestNickname(clean);
	}

	function syncValidState(raw:String)
	{
		if (_saveBtn != null)
			_saveBtn.enabled = isValidName(raw);
	}

	function trySubmit()
	{
		if (_closing || _input == null) return;
		var clean:String = OnlineManager.stripNamePrefix(_input.text).substr(0, 24).trim();
		if (!isValidName(clean))
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.45);
			return;
		}
		_closing = true;
		PsychUIInputText.focusOn = null;
		OnlineManager.setNickname(clean);
		FlxG.sound.play(Paths.sound('confirmMenu'));
		var cb = _onSaved;
		close();
		if (cb != null) cb(clean);
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (!_closing && OnlineManager.isLoggedIn())
		{
			_closing = true;
			PsychUIInputText.focusOn = null;
			var cb = _onSaved;
			close();
			if (cb != null) cb(OnlineManager.getNickname());
			return;
		}
		if (_input != null)
			syncValidState(_input.text);
		// Intentionally non-dismissible via Back/Escape until a player name is set.
	}

	override function destroy()
	{
		PsychUIInputText.focusOn = null;
		super.destroy();
		if (_camModal != null)
		{
			if (FlxG.cameras.list.contains(_camModal))
				FlxG.cameras.remove(_camModal, true);
			else
				_camModal.destroy();
			_camModal = null;
		}
	}
}
