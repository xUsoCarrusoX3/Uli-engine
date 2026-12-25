package online.substates;

import backend.Controls;
import backend.Language;
import backend.Paths;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.util.FlxColor;
import online.OnlineUiKit;

class OnlineConfirmSubState extends MusicBeatSubstate
{
	var _title:String;
	var _body:String;
	var _confirmLabel:String;
	var _onDecision:Bool->Void;
	var _camModal:FlxCamera;
	var _closing:Bool = false;
	var _focusConfirm:Bool = false;
	var _cancelBtn:MiuixButton;
	var _confirmBtn:MiuixButton;

	public function new(title:String, body:String, confirmLabel:String, onDecision:Bool->Void)
	{
		super();
		_title = title;
		_body = body;
		_confirmLabel = confirmLabel;
		_onDecision = onDecision;
	}

	override function create()
	{
		super.create();

		#if mobile
		if (touchPad != null)
		{
			touchPad.visible = false;
			touchPad.active = false;
		}
		#end

		_camModal = new FlxCamera();
		_camModal.bgColor.alpha = 0;
		FlxG.cameras.add(_camModal, false);

		var backdrop = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		backdrop.scale.set(FlxG.width, FlxG.height);
		backdrop.updateHitbox();
		backdrop.alpha = 0.50;
		backdrop.scrollFactor.set();
		backdrop.cameras = [_camModal];
		add(backdrop);

		var mw = 540;
		var mh = 250;
		var mx:Float = Math.floor((FlxG.width - mw) * 0.5);
		var my:Float = Math.floor((FlxG.height - mh) * 0.5);

		add(OnlineUiKit.makeGlassPanel(mx, my, mw, mh, 0xD8121622, 24, 0x72F87171, 1.2, false, _camModal));
		add(OnlineUiKit.makeDivider(mx + 24, my + 56, mw - 48, 0x26FFFFFF, _camModal));

		var titleTxt = MiuixUI.makeText(
			mx + 24, my + 20, mw - 48,
			_title,
			20, OnlineUiKit.ACCENT_RED_TXT, true, LEFT, _camModal
		);
		add(titleTxt);

		var bodyTxt = MiuixUI.makeText(
			mx + 24, my + 68, mw - 48,
			_body,
			13, OnlineUiKit.TXT_SECONDARY, false, LEFT, _camModal
		);
		add(bodyTxt);

		var btnY:Float = my + mh - 58;
		var btnGap = 12;
		var btnW = Std.int((mw - 48 - btnGap) * 0.5);

		_cancelBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(
			mx + 24, btnY, btnW, 40,
			Language.getPhrase('cancel_button', 'Cancel'),
			function() finish(false),
			OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, FlxColor.WHITE, 12, 13, _camModal
		), 12);
		add(_cancelBtn);

		_confirmBtn = OnlineUiKit.styleMiuixDangerSoft(new MiuixButton(
			mx + 24 + btnW + btnGap, btnY, btnW, 40,
			_confirmLabel,
			function() finish(true),
			OnlineUiKit.ACCENT_RED_BG, OnlineUiKit.ACCENT_RED, OnlineUiKit.ACCENT_RED_TXT, 12, 13, _camModal
		), 12);
		add(_confirmBtn);

		syncFocusVisuals();
	}

	function syncFocusVisuals()
	{
		if (_cancelBtn == null || _confirmBtn == null) return;
		if (_focusConfirm)
		{
			OnlineUiKit.styleMiuixSecondary(_cancelBtn, 12);
			OnlineUiKit.styleMiuixDanger(_confirmBtn, 12);
		}
		else
		{
			OnlineUiKit.styleMiuixPrimary(_cancelBtn, 12);
			OnlineUiKit.styleMiuixDangerSoft(_confirmBtn, 12);
		}
	}

	function finish(accepted:Bool)
	{
		if (_closing) return;
		_closing = true;
		FlxG.sound.play(Paths.sound(accepted ? 'confirmMenu' : 'cancelMenu'), 0.6);
		#if mobile
		if (touchPad != null)
			touchPad.deactivate();
		#end
		var cb = _onDecision;
		_onDecision = null;
		Controls.suppressBack(0.2);
		close();
		if (cb != null) cb(accepted);
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (_closing) return;

		if (controls.UI_LEFT_P || controls.UI_RIGHT_P)
		{
			_focusConfirm = !_focusConfirm;
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.5);
			syncFocusVisuals();
		}
		else if (controls.BACK #if android || FlxG.android.justReleased.BACK #end)
		{
			finish(false);
		}
		else if (controls.ACCEPT && !FlxG.mouse.justPressed)
		{
			finish(_focusConfirm);
		}
	}

	override function destroy()
	{
		#if mobile
		if (touchPad != null)
			touchPad.deactivate();
		#end
		var cam = _camModal;
		_camModal = null;
		super.destroy();
		if (cam != null)
		{
			if (FlxG.cameras.list.contains(cam))
				FlxG.cameras.remove(cam, true);
			else
				cam.destroy();
		}
	}
}
