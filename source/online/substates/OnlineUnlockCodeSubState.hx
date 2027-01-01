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
import online.OnlineUiKit;

using StringTools;

/**
 * Generic text-code modal used to unlock server-declared downloader sources.
 * Calls `onValidate(code)`: return empty string on success (closes modal), or an error message to display.
 */
class OnlineUnlockCodeSubState extends MusicBeatSubstate
{
	var _title:String;
	var _hint:String;
	var _onValidate:String->String;
	var _onCancel:Void->Void;

	var _camModal:FlxCamera;
	var _codeField:MiuixInputField;
	var _statusTxt:FlxText;
	var _closing:Bool = false;

	inline static function tr(key:String, def:String):String
		return Language.getPhrase(key, def);

	public function new(title:String, hint:String, onValidate:String->String, ?onCancel:Void->Void)
	{
		super();
		_title = (title != null && title.trim().length > 0) ? title.trim() : tr('dl_unlock_title', 'Unlock');
		_hint = (hint != null && hint.trim().length > 0) ? hint.trim() : tr('dl_unlock_hint', 'Enter a code to unlock an extra repository.');
		_onValidate = onValidate;
		_onCancel = onCancel;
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
		backdrop.alpha = 0.72;
		backdrop.scrollFactor.set();
		backdrop.cameras = [_camModal];
		add(backdrop);

		var mw = Std.int(Math.min(460, FlxG.width - 64));
		var mh = 258;
		var mx = (FlxG.width - mw) * 0.5;
		var my = (FlxG.height - mh) * 0.5;
		var innerW:Int = mw - 56;

		add(OnlineUiKit.makeGlassPanel(mx, my, mw, mh, OnlineUiKit.BG_PANEL, 22, OnlineUiKit.BORDER_SUBTLE, 1.0, false, _camModal));
		add(MiuixUI.makeText(mx + 26, my + 17, innerW - 44, _title, 20, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));

		var closeBtn = OnlineUiKit.styleMiuixDangerSoft(new MiuixButton(mx + mw - 64, my + 12, 38, 36, 'X', function() finishCancel(),
			OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED, OnlineUiKit.ACCENT_RED_TXT, 10, 12, _camModal), 12);
		add(closeBtn);

		add(MiuixUI.makeText(mx + 28, my + 68, innerW, _hint, 12, OnlineUiKit.TXT_SECONDARY, false, LEFT, _camModal));

		_codeField = OnlineUiKit.styleGameInput(new MiuixInputField(mx + 28, my + 100, innerW, 42, '', tr('dl_unlock_ph', 'Enter code...'), 15, _camModal));
		_codeField.maxLength = 64;
		_codeField.passwordMask = false;
		_codeField.onSubmit = submitNow;
		add(_codeField);

		_statusTxt = MiuixUI.makeText(mx + 28, my + 150, innerW, '', 12, OnlineUiKit.ACCENT_RED_TXT, true, CENTER, _camModal);
		add(_statusTxt);

		var btnGap = 12;
		var halfW = Std.int((innerW - btnGap) * 0.5);
		var cancelBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(mx + 28, my + mh - 64, halfW, 44, tr('online_cancel_btn', 'Cancel'), function() finishCancel(),
			OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 12, 14, _camModal), 14);
		add(cancelBtn);

		var okBtn = OnlineUiKit.styleMiuixSuccess(new MiuixButton(mx + 28 + halfW + btnGap, my + mh - 64, innerW - halfW - btnGap, 44, tr('dl_unlock_btn', 'Unlock'), function() submitNow(),
			OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, 0xFFFFFFFF, 12, 14, _camModal), 14);
		add(okBtn);
	}

	function submitNow()
	{
		if (_closing) return;
		var raw:String = (_codeField != null && _codeField.text != null) ? _codeField.text.trim() : '';
		if (raw.length == 0)
		{
			if (_statusTxt != null) _statusTxt.text = tr('dl_unlock_empty', 'Enter a code.');
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.45);
			return;
		}
		var err = (_onValidate != null) ? _onValidate(raw) : 'Invalid code.';
		if (err != null && err.length > 0)
		{
			if (_statusTxt != null) _statusTxt.text = err;
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.45);
			return;
		}
		_closing = true;
		PsychUIInputText.focusOn = null;
		FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);
		close();
	}

	function finishCancel()
	{
		if (_closing) return;
		_closing = true;
		PsychUIInputText.focusOn = null;
		var cb = _onCancel;
		close();
		if (cb != null) cb();
	}

	override function destroy()
	{
		PsychUIInputText.focusOn = null;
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
		if (PsychUIInputText.focusOn != null) return;
		if (FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
		{
			FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
			finishCancel();
		}
	}
}
