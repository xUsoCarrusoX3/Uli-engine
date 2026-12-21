package online.substates;

import backend.Language;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import online.OnlineUiKit;

class OnlineFullModConfirmSubState extends MusicBeatSubstate
{
	var _onDecision:Bool->Void;
	var _camModal:FlxCamera;
	var _closing:Bool = false;
	var _focusConfirm:Bool = false;
	var _cancelBtn:MiuixButton;
	var _confirmBtn:MiuixButton;

	public function new(onDecision:Bool->Void)
	{
		super();
		_onDecision = onDecision;
	}

	override function create()
	{
		super.create();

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

		var mw = 560;
		var mh = 264;
		var mx:Float = Math.floor((FlxG.width - mw) * 0.5);
		var my:Float = Math.floor((FlxG.height - mh) * 0.5);

		add(OnlineUiKit.makeGlassPanel(mx, my, mw, mh, OnlineUiKit.BG_PANEL_SOLID, 18, OnlineUiKit.BORDER_SUBTLE, 1.0, false, _camModal));

		var titleTxt = MiuixUI.makeText(
			mx + 24, my + 24, mw - 48,
			Language.getPhrase('online_fullmod_warn_title', 'Share Complete Mod?'),
			21, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal
		);
		add(titleTxt);

		var bodyTxt = MiuixUI.makeText(
			mx + 24, my + 64, mw - 48,
			Language.getPhrase(
				'online_fullmod_warn_body',
				'This shares the entire mod folder with everyone in the room instead of only the files needed for the selected song.\n\nDownloads will be much larger and slower. Enable it only if a song needs extra unreferenced files.'
			),
			13, OnlineUiKit.TXT_SECONDARY, false, LEFT, _camModal
		);
		add(bodyTxt);

		var btnY:Float = my + mh - 58;
		var btnGap = 12;
		var btnW = Std.int((mw - 48 - btnGap) * 0.5);

		_cancelBtn = new MiuixButton(
			mx + 24, btnY, btnW, 40,
			Language.getPhrase('cancel_button', 'Cancel'),
			function() finish(false),
			OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 12, 13, _camModal
		);
		add(_cancelBtn);

		_confirmBtn = new MiuixButton(
			mx + 24 + btnW + btnGap, btnY, btnW, 40,
			Language.getPhrase('online_fullmod_warn_confirm', 'Enable Full Mod'),
			function() finish(true),
			OnlineUiKit.ACCENT_AMBER, OnlineUiKit.ACCENT_AMBER, 0xFFFFFFFF, 12, 13, _camModal
		);
		add(_confirmBtn);

		syncFocusVisuals();
	}

	function syncFocusVisuals()
	{
		if (_cancelBtn == null || _confirmBtn == null) return;
		if (_focusConfirm)
		{
			_cancelBtn.setColors(OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT);
			_confirmBtn.setColors(OnlineUiKit.ACCENT_AMBER, OnlineUiKit.ACCENT_AMBER, 0xFFFFFFFF);
		}
		else
		{
			_cancelBtn.setColors(OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, FlxColor.WHITE);
			_confirmBtn.setColors(OnlineUiKit.ACCENT_AMBER_BG, OnlineUiKit.ACCENT_AMBER, OnlineUiKit.ACCENT_AMBER_TXT);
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
