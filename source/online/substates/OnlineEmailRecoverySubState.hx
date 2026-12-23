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

class OnlineEmailRecoverySubState extends MusicBeatSubstate
{
	var _mode:String; // 'bind' | 'reset'
	var _prefillUser:String;
	var _onClosed:Void->Void;
	var _camModal:FlxCamera;
	var _closing:Bool = false;
	var _busy:Bool = false;
	var _busyTimer:Float = 0;

	var _emailField:MiuixInputField;
	var _curPassField:MiuixInputField;
	var _idField:MiuixInputField;
	var _codeField:MiuixInputField;
	var _newPassField:MiuixInputField;
	var _statusTxt:FlxText;
	var _sendCodeBtn:MiuixButton;
	var _submitBtn:MiuixButton;

	var _prevOnEmailResult:Bool->String->Void = null;
	var _prevOnResetResult:Bool->String->String->Void = null;

	inline static function tr(key:String, def:String, ?vals:Array<Dynamic>):String
		return Language.getPhrase(key, def, vals);

	public function new(mode:String = 'bind', ?prefillUser:String = '', ?onClosed:Void->Void)
	{
		super();
		_mode = (mode == 'reset') ? 'reset' : 'bind';
		_prefillUser = prefillUser != null ? prefillUser.trim() : '';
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
		backdrop.alpha = 0.68;
		backdrop.scrollFactor.set();
		backdrop.cameras = [_camModal];
		add(backdrop);

		var isBind:Bool = (_mode == 'bind');
		var mw = 520;
		var mh = isBind ? 360 : 448;
		var mx:Float = Math.floor((FlxG.width - mw) * 0.5);
		var my:Float = Math.floor((FlxG.height - mh) * 0.5);
		var innerW:Int = mw - 56;

		// Miuix frosted dark SuperDialog
		add(OnlineUiKit.makeGlassPanel(mx, my, mw, mh, 0xD8121622, 24, 0x4EFFFFFF, 1.15, false, _camModal));
		add(OnlineUiKit.makeGlassPanel(mx + 1, my + 1, mw - 2, 62, 0x1AFFFFFF, 23, 0, 0, false, _camModal));

		add(MiuixUI.makeText(
			mx + 28, my + 16, innerW - 56,
			isBind ? tr('online_email_title', 'Recovery Email') : tr('online_reset_title', 'Recover Password'),
			20, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal
		));
		var subStr:String = isBind
			? ((OnlineManager.account != null && OnlineManager.account.hasEmail == true)
				? tr('online_email_linked_sub', 'Current: {1}', [OnlineManager.account.emailMasked])
				: tr('online_email_missing_sub', 'Link an email so you can recover your account'))
			: tr('online_reset_sub', 'Request a 6-digit code sent to your linked email');
		add(MiuixUI.makeText(mx + 28, my + 42, innerW - 56, subStr, 11, OnlineUiKit.TXT_SECONDARY, false, LEFT, _camModal));

		var closeBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(mx + mw - 58, my + 14, 34, 34, 'X', function() finish(),
			OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 10, 14, _camModal), 10);
		add(closeBtn);

		var curY:Float = my + 82;
		if (isBind)
		{
			add(MiuixUI.makeText(mx + 28, curY, innerW, tr('online_email_lbl', 'RECOVERY EMAIL ADDRESS'), 11, OnlineUiKit.TXT_MUTED, true, LEFT, _camModal));
			curY += 20;
			_emailField = OnlineUiKit.themeInput(new MiuixInputField(mx + 28, curY, innerW, 42, '', 'name@example.com', 14, _camModal));
			_emailField.maxLength = 120;
			add(_emailField);
			curY += 56;

			add(MiuixUI.makeText(mx + 28, curY, innerW, tr('online_email_pass_lbl', 'CURRENT PASSWORD'), 11, OnlineUiKit.TXT_MUTED, true, LEFT, _camModal));
			curY += 20;
			_curPassField = OnlineUiKit.themeInput(new MiuixInputField(mx + 28, curY, innerW, 42, '', tr('online_auth_pass_ph', 'Enter your password'), 14, _camModal));
			_curPassField.maxLength = 72;
			_curPassField.passwordMask = true;
			_curPassField.onSubmit = submitBind;
			add(_curPassField);
			curY += 56;

			add(MiuixUI.makeText(mx + 28, curY, innerW, tr('online_email_hint', 'Used only to send 6-digit password reset codes.'), 11, OnlineUiKit.TXT_MUTED, false, LEFT, _camModal));
			curY += 24;

			_statusTxt = MiuixUI.makeText(mx + 28, curY, innerW, '', 11, OnlineUiKit.ACCENT_AMBER_TXT, true, CENTER, _camModal);
			add(_statusTxt);

			_submitBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(mx + 28, my + mh - 64, innerW, 44, tr('online_email_save_btn', 'Save Recovery Email'), submitBind,
				OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 12, 14, _camModal), 12);
			add(_submitBtn);
		}
		else
		{
			add(MiuixUI.makeText(mx + 28, curY, innerW, tr('online_reset_id_lbl', 'USERNAME OR LINKED EMAIL'), 11, OnlineUiKit.TXT_MUTED, true, LEFT, _camModal));
			curY += 20;
			_idField = OnlineUiKit.themeInput(new MiuixInputField(mx + 28, curY, innerW - 142, 42, _prefillUser, 'username or email', 13, _camModal));
			_idField.maxLength = 120;
			add(_idField);

			_sendCodeBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(mx + 28 + innerW - 134, curY, 134, 42, tr('online_reset_send_btn', 'Send Code'), requestCode,
				0x42277AF7, 0x623B82F6, 0xFF93C5FD, 12, 12, _camModal), 12);
			add(_sendCodeBtn);
			curY += 58;

			add(OnlineUiKit.makeDivider(mx + 28, curY, innerW, 0x26FFFFFF, _camModal));
			curY += 16;

			add(MiuixUI.makeText(mx + 28, curY, innerW, tr('online_reset_code_lbl', '6-DIGIT RECOVERY CODE'), 11, OnlineUiKit.TXT_MUTED, true, LEFT, _camModal));
			curY += 20;
			_codeField = OnlineUiKit.themeInput(new MiuixInputField(mx + 28, curY, innerW, 42, '', '123456', 16, _camModal));
			_codeField.maxLength = 6;
			add(_codeField);
			curY += 56;

			add(MiuixUI.makeText(mx + 28, curY, innerW, tr('online_reset_newpass_lbl', 'NEW PASSWORD'), 11, OnlineUiKit.TXT_MUTED, true, LEFT, _camModal));
			curY += 20;
			_newPassField = OnlineUiKit.themeInput(new MiuixInputField(mx + 28, curY, innerW, 42, '', tr('online_auth_pass_ph', 'At least 6 characters'), 14, _camModal));
			_newPassField.maxLength = 72;
			_newPassField.passwordMask = true;
			_newPassField.onSubmit = submitReset;
			add(_newPassField);
			curY += 56;

			_statusTxt = MiuixUI.makeText(mx + 28, curY, innerW, '', 11, OnlineUiKit.ACCENT_AMBER_TXT, true, CENTER, _camModal);
			add(_statusTxt);

			_submitBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(mx + 28, my + mh - 64, innerW, 44, tr('online_reset_submit_btn', 'Reset Password'), submitReset,
				OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 12, 14, _camModal), 12);
			add(_submitBtn);
		}

		_prevOnEmailResult = OnlineManager.onEmailResult;
		OnlineManager.onEmailResult = function(ok:Bool, msg:String)
		{
			if (_prevOnEmailResult != null) _prevOnEmailResult(ok, msg);
			if (!exists || !alive || _closing) return;
			_busy = false;
			_busyTimer = 0;
			setStatus(msg, ok ? OnlineUiKit.ACCENT_GREEN_TXT : OnlineUiKit.ACCENT_RED_TXT);
			if (ok)
			{
				FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);
				new flixel.util.FlxTimer().start(0.9, function(_) { if (exists && alive && !_closing) finish(); });
			}
			else
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
			}
		};

		_prevOnResetResult = OnlineManager.onResetResult;
		OnlineManager.onResetResult = function(ok:Bool, kind:String, msg:String)
		{
			if (_prevOnResetResult != null) _prevOnResetResult(ok, kind, msg);
			if (!exists || !alive || _closing) return;
			_busy = false;
			_busyTimer = 0;
			setStatus(msg, ok ? (kind == 'resetOk' ? OnlineUiKit.ACCENT_GREEN_TXT : OnlineUiKit.ACCENT_BLUE_TXT) : OnlineUiKit.ACCENT_RED_TXT);
			if (ok)
			{
				FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);
				if (kind == 'resetOk')
					new flixel.util.FlxTimer().start(0.8, function(_) { if (exists && alive && !_closing) finish(); });
			}
			else
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
			}
		};
	}

	function setStatus(msg:String, col:Int)
	{
		if (_statusTxt != null)
		{
			_statusTxt.text = msg != null ? msg : '';
			_statusTxt.color = col;
		}
	}

	function submitBind()
	{
		if (_busy || _closing) return;
		PsychUIInputText.focusOn = null;
		var em:String = _emailField != null && _emailField.text != null ? _emailField.text.trim() : '';
		var pw:String = _curPassField != null && _curPassField.text != null ? _curPassField.text : '';
		if (em.length > 0 && (em.indexOf('@') <= 0 || em.indexOf('.') < 0))
		{
			setStatus('Please enter a valid email address.', OnlineUiKit.ACCENT_RED_TXT);
			return;
		}
		if (pw.length == 0)
		{
			setStatus('Enter your current password to confirm.', OnlineUiKit.ACCENT_RED_TXT);
			return;
		}
		_busy = true;
		_busyTimer = 0;
		setStatus('Saving...', OnlineUiKit.ACCENT_CYAN);
		OnlineManager.setRecoveryEmail(em, pw);
	}

	function requestCode()
	{
		if (_busy || _closing) return;
		PsychUIInputText.focusOn = null;
		var id:String = _idField != null && _idField.text != null ? _idField.text.trim() : '';
		if (id.length < 3)
		{
			setStatus('Enter your username or linked email.', OnlineUiKit.ACCENT_RED_TXT);
			return;
		}
		_busy = true;
		_busyTimer = 0;
		setStatus('Sending 6-digit code...', OnlineUiKit.ACCENT_CYAN);
		OnlineManager.requestPasswordResetCode(id);
	}

	function submitReset()
	{
		if (_busy || _closing) return;
		PsychUIInputText.focusOn = null;
		var id:String = _idField != null && _idField.text != null ? _idField.text.trim() : '';
		var cd:String = _codeField != null && _codeField.text != null ? _codeField.text.trim() : '';
		var pw:String = _newPassField != null && _newPassField.text != null ? _newPassField.text : '';
		if (id.length < 3)
		{
			setStatus('Enter your username or linked email.', OnlineUiKit.ACCENT_RED_TXT);
			return;
		}
		if (cd.length != 6)
		{
			setStatus('Enter the 6-digit recovery code.', OnlineUiKit.ACCENT_RED_TXT);
			return;
		}
		if (pw.length < 6)
		{
			setStatus('New password must be at least 6 characters.', OnlineUiKit.ACCENT_RED_TXT);
			return;
		}
		_busy = true;
		_busyTimer = 0;
		setStatus('Resetting password...', OnlineUiKit.ACCENT_CYAN);
		OnlineManager.resetPasswordWithCode(id, cd, pw);
	}

	function finish()
	{
		if (_closing) return;
		_closing = true;
		PsychUIInputText.focusOn = null;
		OnlineManager.onEmailResult = _prevOnEmailResult;
		OnlineManager.onResetResult = _prevOnResetResult;
		var cb = _onClosed;
		close();
		if (cb != null) cb();
	}

	override function destroy()
	{
		PsychUIInputText.focusOn = null;
		OnlineManager.onEmailResult = _prevOnEmailResult;
		OnlineManager.onResetResult = _prevOnResetResult;
		if (_camModal != null)
		{
			try { FlxG.cameras.remove(_camModal, true); } catch (_:Dynamic) {}
			_camModal = null;
		}
		super.destroy();
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		OnlineManager.poll();
		if (_busy)
		{
			_busyTimer += elapsed;
			if (_busyTimer >= 12.0)
			{
				_busy = false;
				_busyTimer = 0;
				setStatus('Server timed out. Please try again.', OnlineUiKit.ACCENT_RED_TXT);
			}
		}
		if (PsychUIInputText.focusOn != null) return;
		if (FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
			finish();
		}
	}
}
