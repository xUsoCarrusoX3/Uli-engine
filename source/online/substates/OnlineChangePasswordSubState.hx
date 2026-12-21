package online.substates;

import backend.Language;
import backend.MusicBeatSubstate;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import backend.ui.MiuixUI.MiuixInputField;
import backend.ui.PsychUIInputText;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import online.OnlineManager;
import online.OnlineUiKit;

using StringTools;

class OnlineChangePasswordSubState extends MusicBeatSubstate
{
	var _onClosed:Void->Void;
	var _camModal:FlxCamera;
	var _closing:Bool = false;
	var _busy:Bool = false;

	var _curField:MiuixInputField;
	var _newField:MiuixInputField;
	var _confField:MiuixInputField;
	var _statusTxt:FlxText;

	var _prevOnPasswordChanged:Void->Void = null;
	var _prevOnAuthError:String->Void = null;

	inline static function tr(key:String, def:String, ?vals:Array<Dynamic>):String
		return Language.getPhrase(key, def, vals);

	public function new(?onClosed:Void->Void)
	{
		super();
		_onClosed = onClosed;
	}

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;

		_camModal = new FlxCamera();
		_camModal.bgColor.alpha = 0;
		FlxG.cameras.add(_camModal, false);

		var backdrop = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		backdrop.scale.set(FlxG.width, FlxG.height);
		backdrop.updateHitbox();
		backdrop.alpha = 0.74;
		backdrop.scrollFactor.set();
		backdrop.cameras = [_camModal];
		add(backdrop);

		var mw = Std.int(Math.min(500, FlxG.width - 60));
		var mh = 448;
		var mx = (FlxG.width - mw) * 0.5;
		var my = (FlxG.height - mh) * 0.5;
		var innerW:Int = mw - 56;

		add(OnlineUiKit.makeGlassPanel(mx, my, mw, mh, OnlineUiKit.BG_PANEL, 22, OnlineUiKit.BORDER_SUBTLE, 1.0, false, _camModal));
		add(MiuixUI.makeText(mx + 28, my + 18, innerW - 56, tr('online_change_pass_title', 'Change Password'), 20, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));

		var closeBtn = OnlineUiKit.styleMiuixDangerSoft(new MiuixButton(mx + mw - 66, my + 13, 38, 36, 'X', function() finish(),
			OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED, OnlineUiKit.ACCENT_RED_TXT, 10, 12, _camModal), 12);
		add(closeBtn);

		add(MiuixUI.makeText(mx + 28, my + 78, innerW, tr('online_cur_pass_lbl', 'CURRENT PASSWORD'), 11, OnlineUiKit.ACCENT_CYAN, true, LEFT, _camModal));
		_curField = OnlineUiKit.styleGameInput(new MiuixInputField(mx + 28, my + 98, innerW, 40, '', tr('online_cur_pass_ph', 'Enter current password'), 14, _camModal));
		_curField.maxLength = 72;
		_curField.passwordMask = true;
		add(_curField);

		add(MiuixUI.makeText(mx + 28, my + 150, innerW, tr('online_new_pass_lbl', 'NEW PASSWORD'), 11, OnlineUiKit.ACCENT_CYAN, true, LEFT, _camModal));
		_newField = OnlineUiKit.styleGameInput(new MiuixInputField(mx + 28, my + 170, innerW, 40, '', tr('online_auth_pass_ph', 'At least 6 characters'), 14, _camModal));
		_newField.maxLength = 72;
		_newField.passwordMask = true;
		add(_newField);

		add(MiuixUI.makeText(mx + 28, my + 222, innerW, tr('online_confirm_new_pass_lbl', 'CONFIRM NEW PASSWORD'), 11, OnlineUiKit.ACCENT_CYAN, true, LEFT, _camModal));
		_confField = OnlineUiKit.styleGameInput(new MiuixInputField(mx + 28, my + 242, innerW, 40, '', tr('online_auth_confirm_ph', 'Re-enter password'), 14, _camModal));
		_confField.maxLength = 72;
		_confField.passwordMask = true;
		_confField.onSubmit = function() submit();
		add(_confField);

		_statusTxt = MiuixUI.makeText(mx + 28, my + 294, innerW, '', 12, OnlineUiKit.ACCENT_AMBER_TXT, true, CENTER, _camModal);
		add(_statusTxt);

		var saveBtn = OnlineUiKit.styleMiuixSuccess(new MiuixButton(mx + 28, my + 328, innerW, 44, tr('online_save_pass_btn', 'Update Password'), function() submit(),
			OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, 0xFFFFFFFF, 14, 14, _camModal), 14);
		add(saveBtn);

		var cancelBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(mx + 28, my + 382, innerW, 40, tr('online_cancel_btn', 'Cancel'), function() finish(),
			OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 13, 14, _camModal), 14);
		add(cancelBtn);

		_prevOnPasswordChanged = OnlineManager.onPasswordChanged;
		_prevOnAuthError = OnlineManager.onAuthError;
		OnlineManager.onPasswordChanged = function()
		{
			if (_prevOnPasswordChanged != null) _prevOnPasswordChanged();
			if (!exists || !alive || _closing) return;
			_busy = false;
			if (_statusTxt != null)
			{
				_statusTxt.text = tr('online_pass_changed', 'Password updated!');
				_statusTxt.color = OnlineUiKit.ACCENT_GREEN_TXT;
			}
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.65);
			new flixel.util.FlxTimer().start(0.85, function(_) { if (exists && alive && !_closing) finish(); });
		};
		OnlineManager.onAuthError = function(err:String)
		{
			if (!exists || !alive || _closing) return;
			_busy = false;
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.55);
			if (_statusTxt != null)
			{
				_statusTxt.text = err != null ? err : 'Could not change password.';
				_statusTxt.color = OnlineUiKit.ACCENT_RED_TXT;
			}
		};
	}

	function submit()
	{
		if (_busy || _closing) return;
		PsychUIInputText.focusOn = null;
		var cur:String = _curField != null && _curField.text != null ? _curField.text : '';
		var nw:String = _newField != null && _newField.text != null ? _newField.text : '';
		var cf:String = _confField != null && _confField.text != null ? _confField.text : '';

		if (cur.length == 0)
		{
			setStatus(tr('online_need_cur_pass', 'Enter your current password.'), OnlineUiKit.ACCENT_RED_TXT);
			return;
		}
		if (nw.length < 6)
		{
			setStatus(tr('online_auth_err_pass_short', 'New password must be at least 6 characters.'), OnlineUiKit.ACCENT_RED_TXT);
			return;
		}
		if (nw != cf)
		{
			setStatus(tr('online_auth_err_mismatch', 'Passwords do not match.'), OnlineUiKit.ACCENT_RED_TXT);
			return;
		}
		if (nw == cur)
		{
			setStatus(tr('online_pass_same', 'Choose a different new password.'), OnlineUiKit.ACCENT_RED_TXT);
			return;
		}
		_busy = true;
		setStatus(tr('online_sending', 'Updating...'), OnlineUiKit.ACCENT_CYAN);
		OnlineManager.changePassword(cur, nw);
	}

	function setStatus(msg:String, col:Int)
	{
		if (_statusTxt != null)
		{
			_statusTxt.text = msg;
			_statusTxt.color = col;
		}
	}

	function finish()
	{
		if (_closing) return;
		_closing = true;
		PsychUIInputText.focusOn = null;
		OnlineManager.onPasswordChanged = _prevOnPasswordChanged;
		OnlineManager.onAuthError = _prevOnAuthError;
		var cb = _onClosed;
		close();
		if (cb != null) cb();
	}

	override function destroy()
	{
		PsychUIInputText.focusOn = null;
		OnlineManager.onPasswordChanged = _prevOnPasswordChanged;
		OnlineManager.onAuthError = _prevOnAuthError;
		if (_camModal != null)
		{
			FlxG.cameras.remove(_camModal, true);
			_camModal = null;
		}
		super.destroy();
	}

	override function update(elapsed:Float)
	{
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

