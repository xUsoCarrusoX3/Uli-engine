package options;

import backend.ClientPrefs;
import backend.Language;
import backend.MusicBeatSubstate;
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
import online.substates.OnlineAuthSubState;
import online.substates.OnlineChangePasswordSubState;
import online.substates.OnlineReportSubState;

using StringTools;

class AccountSettingsSubState extends MusicBeatSubstate
{
	var _camModal:FlxCamera;
	var _bodyGroup:FlxGroup;
	var _closing:Bool = false;

	var _bioField:MiuixInputField;
	var _statusTxt:FlxText;

	var _mx:Float = 0;
	var _my:Float = 0;
	var _mw:Int = 620;
	var _mh:Int = 520;

	var _prevOnAccUpdated:Void->Void = null;
	var _prevOnExtUpdated:Void->Void = null;

	inline static function tr(key:String, def:String, ?vals:Array<Dynamic>):String
		return Language.getPhrase(key, def, vals);

	public function new()
	{
		super();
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

		var backdrop = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		backdrop.scale.set(FlxG.width, FlxG.height);
		backdrop.updateHitbox();
		backdrop.alpha = 0.72;
		backdrop.scrollFactor.set();
		backdrop.cameras = [_camModal];
		add(backdrop);

		_mw = Std.int(Math.min(640, FlxG.width - 56));
		_mh = Std.int(Math.min(540, FlxG.height - 48));
		_mx = (FlxG.width - _mw) * 0.5;
		_my = (FlxG.height - _mh) * 0.5;

		add(OnlineUiKit.makeGlassPanel(_mx, _my, _mw, _mh, OnlineUiKit.BG_PANEL_SOLID, 22, OnlineUiKit.BORDER_SUBTLE, 1.0, false, _camModal));
		add(OnlineUiKit.makeGlassPanel(_mx + 1, _my + 1, _mw - 2, 64, OnlineUiKit.BG_INSET, 21, 0, 0, false, _camModal));
		add(MiuixUI.makeText(_mx + 28, _my + 16, _mw - 104, tr('options_Account', 'Your Account'), 21, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));
		add(MiuixUI.makeText(_mx + 28, _my + 42, _mw - 104, tr('options_account_sub', 'Profile, custom skins & bug reporting'), 11, OnlineUiKit.TXT_SECONDARY, false, LEFT, _camModal));

		var closeBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(_mx + _mw - 58, _my + 15, 36, 36, 'X', function() finish(),
			OnlineUiKit.BTN_SECONDARY, OnlineUiKit.ACCENT_RED, OnlineUiKit.TXT_PRIMARY, 10, 14, _camModal), 10);
		add(closeBtn);

		_bodyGroup = new FlxGroup();
		add(_bodyGroup);

		_prevOnAccUpdated = OnlineManager.onAccountUpdated;
		OnlineManager.onAccountUpdated = function()
		{
			if (_prevOnAccUpdated != null) _prevOnAccUpdated();
			if (exists && alive && !_closing) rebuildBody('');
		};
		_prevOnExtUpdated = online.OnlineServerExt.setOnExtUpdated(function()
		{
			if (exists && alive && !_closing) rebuildBody('');
		});

		OnlineManager.connectQuietMain();
		rebuildBody('');
	}

	function rebuildBody(statusMsg:String, ?statusCol:Int = 0xFF38D2FF)
	{
		if (_bodyGroup == null) return;
		_bodyGroup.clear();
		_bioField = null;

		var innerW:Int = _mw - 56;
		var curY:Float = _my + 78;

		_bodyGroup.add(OnlineUiKit.makeGlassPanel(_mx + 28, curY, innerW, 74, OnlineUiKit.BG_INSET, 14, OnlineUiKit.BORDER_SUBTLE, 1.0, false, _camModal));
		var isSigned:Bool = OnlineManager.isLoggedIn() && OnlineManager.account != null;
		var titleLine:String = isSigned
			? ('@' + OnlineManager.account.username)
			: (OnlineManager.connected ? tr('online_guest_mode', 'Guest: ~{1}', [OnlineManager.getNickname()]) : tr('online_offline_mode', 'Not signed in'));
		var subLine:String = isSigned
			? tr('online_account_stats', '{1} wins | {2} matches', [OnlineManager.account.wins, OnlineManager.account.matches])
			: (OnlineManager.connecting ? tr('online_connecting', 'Connecting...') : (OnlineManager.connected ? tr('online_connected', 'Connected to Uli Online') : tr('online_disconnected', 'Offline')));

		_bodyGroup.add(MiuixUI.makeText(_mx + 44, curY + 13, innerW - 180, titleLine, 18, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));
		_bodyGroup.add(MiuixUI.makeText(_mx + 44, curY + 41, innerW - 180, subLine, 12, isSigned ? OnlineUiKit.ACCENT_GREEN_TXT : OnlineUiKit.ACCENT_BLUE_TXT, false, LEFT, _camModal));

		var authBtnLbl = isSigned ? tr('online_manage_btn', 'Manage') : tr('online_auth_signin', 'Sign In');
		var authBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(_mx + _mw - 28 - 134, curY + 18, 118, 38, authBtnLbl, function()
		{
			PsychUIInputText.focusOn = null;
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.55);
			openSubState(new OnlineAuthSubState(function()
			{
				if (exists && alive && !_closing) rebuildBody('');
			}));
		}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 11, 13, _camModal), 11);
		_bodyGroup.add(authBtn);
		curY += 90;

		// editable profile bio when logged
		if (isSigned)
		{
			_bodyGroup.add(MiuixUI.makeText(_mx + 28, curY, innerW, tr('online_about_me_lbl', 'About me'), 12, OnlineUiKit.TXT_SECONDARY, true, LEFT, _camModal));
			curY += 20;

			var curBio:String = (OnlineManager.account.bio != null) ? OnlineManager.account.bio : '';
			_bioField = OnlineUiKit.themeInput(new MiuixInputField(_mx + 28, curY, innerW - 114, 40, curBio, tr('online_bio_ph', 'Write something about yourself...'), 13, _camModal));
			_bioField.maxLength = 200;
			_bioField.onSubmit = function() saveBio();
			_bodyGroup.add(_bioField);

			var saveBioBtn = OnlineUiKit.styleMiuixSuccess(new MiuixButton(_mx + _mw - 28 - 104, curY, 104, 40, tr('online_save_btn', 'Save'), function() saveBio(),
				OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, 0xFFFFFFFF, 11, 13, _camModal), 11);
			_bodyGroup.add(saveBioBtn);
			curY += 56;
		}

		// custom player skins toggle (accessible right inside account settings)
		var showSkinsVal:Bool = ClientPrefs.data.onlineCustomSkins;
		_bodyGroup.add(OnlineUiKit.makeGlassPanel(_mx + 28, curY, innerW, 56, OnlineUiKit.BG_INSET, 14, OnlineUiKit.BORDER_SUBTLE, 1.0, false, _camModal));
		_bodyGroup.add(MiuixUI.makeText(_mx + 42, curY + 17, innerW - 146, tr('online_show_custom_skins_toggle', "Show Other Players' Custom Skins"), 14, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));
		var skTogBtn = new MiuixButton(_mx + _mw - 28 - 96, curY + 11, 82, 34, showSkinsVal ? 'ON' : 'OFF', function()
		{
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);
			ClientPrefs.data.onlineCustomSkins = !ClientPrefs.data.onlineCustomSkins;
			ClientPrefs.saveSettings();
			rebuildBody('');
		}, showSkinsVal ? OnlineUiKit.ACCENT_GREEN : OnlineUiKit.BTN_SECONDARY, showSkinsVal ? OnlineUiKit.ACCENT_GREEN_HOVER : OnlineUiKit.BTN_SECONDARY_HOVER, showSkinsVal ? 0xFFFFFFFF : OnlineUiKit.BTN_SECONDARY_TXT, 11, 12, _camModal);
		_bodyGroup.add(skTogBtn);
		curY += 68;

		curY = online.OnlineServerExt.attachAccountSettingRows(_bodyGroup, _mx, _mw, curY, innerW, _camModal);

		if (isSigned)
		{
			var halfW = Std.int((innerW - 12) * 0.5);
			var passBtn = OnlineUiKit.styleMiuixSecondary(
				new MiuixButton(_mx + 28, _my + _mh - 112, halfW, 42, tr('online_change_pass_btn', 'Change Password'), function()
				{
					PsychUIInputText.focusOn = null;
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
					persistentUpdate = false;
					openSubState(new OnlineChangePasswordSubState());
				}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 13, 14, _camModal), 13);
			_bodyGroup.add(passBtn);

			var bugBtn = OnlineUiKit.styleMiuixSecondary(
				new MiuixButton(_mx + 28 + halfW + 12, _my + _mh - 112, innerW - halfW - 12, 42, tr('online_report_bug_btn', 'Report a Bug'), function()
				{
					PsychUIInputText.focusOn = null;
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
					persistentUpdate = false;
					openSubState(new OnlineReportSubState('bug'));
				}, OnlineUiKit.ACCENT_AMBER_BG, OnlineUiKit.ACCENT_AMBER, OnlineUiKit.ACCENT_AMBER_TXT, 13, 14, _camModal), 13);
			_bodyGroup.add(bugBtn);
		}
		else
		{
			var bugBtn = OnlineUiKit.styleMiuixSecondary(
				new MiuixButton(_mx + 28, _my + _mh - 112, innerW, 42, tr('online_report_bug_btn', 'Report a Bug'), function()
				{
					PsychUIInputText.focusOn = null;
					FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
					persistentUpdate = false;
					openSubState(new OnlineReportSubState('bug'));
				}, OnlineUiKit.ACCENT_AMBER_BG, OnlineUiKit.ACCENT_AMBER, OnlineUiKit.ACCENT_AMBER_TXT, 13, 14, _camModal), 13);
			_bodyGroup.add(bugBtn);
		}

		_statusTxt = MiuixUI.makeText(_mx + 28, _my + _mh - 140, innerW, statusMsg, 12, statusCol, true, CENTER, _camModal);
		_bodyGroup.add(_statusTxt);

		var backBtn = OnlineUiKit.styleMiuixSecondary(
			new MiuixButton(_mx + 28, _my + _mh - 62, innerW, 42, tr('online_back_btn', 'Back'), function() finish(),
				OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 13, 14, _camModal), 13);
		_bodyGroup.add(backBtn);
	}

	function saveBio()
	{
		if (!OnlineManager.isLoggedIn() || _bioField == null) return;
		PsychUIInputText.focusOn = null;
		var txt:String = _bioField.text != null ? _bioField.text.trim() : '';
		OnlineManager.updateBio(txt);
		if (_statusTxt != null)
		{
			_statusTxt.text = tr('online_bio_saved', 'Saving profile description...');
			_statusTxt.color = OnlineUiKit.ACCENT_GREEN_TXT;
		}
	}

	function finish()
	{
		if (_closing) return;
		_closing = true;
		PsychUIInputText.focusOn = null;
		OnlineManager.onAccountUpdated = _prevOnAccUpdated;
		online.OnlineServerExt.restoreOnExtUpdated(_prevOnExtUpdated);
		close();
	}

	override function destroy()
	{
		PsychUIInputText.focusOn = null;
		OnlineManager.onAccountUpdated = _prevOnAccUpdated;
		online.OnlineServerExt.restoreOnExtUpdated(_prevOnExtUpdated);
		if (_camModal != null)
		{
			FlxG.cameras.remove(_camModal, true);
			_camModal = null;
		}
		super.destroy();
	}

	override function closeSubState()
	{
		persistentUpdate = true;
		super.closeSubState();
	}

	override function update(elapsed:Float)
	{
		if (subState != null)
		{
			if (persistentUpdate) super.update(elapsed);
			return;
		}
		super.update(elapsed);
		OnlineManager.poll();
		if (PsychUIInputText.focusOn != null) return;
		if (FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
			finish();
		}
	}
}
