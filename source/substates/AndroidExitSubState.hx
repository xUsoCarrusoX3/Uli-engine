package substates;

import backend.ClientPrefs;
import backend.Language;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import online.OnlineUiKit;

class AndroidExitSubState extends MusicBeatSubstate
{
	var overlayCam:FlxCamera;
	var dimBg:FlxSprite;
	var cancelBtn:MiuixButton;
	var exitBtn:MiuixButton;
	var _closing:Bool = false;
	var _cardX:Float = 0;
	var _cardY:Float = 0;
	var _cardW:Int = 500;
	var _cardH:Int = 232;
	var _inputGuard:Float = 0.14;
	var _onDismiss:Void->Void;

	public function new(?onDismiss:Void->Void)
	{
		super();
		_onDismiss = onDismiss;
	}

	inline static function tr(key:String, def:String):String
		return Language.getPhrase(key, def);

	override function create()
	{
		super.create();

		var wideCam = new backend.WidescreenUtil.WideHudCamera(0, 0, backend.WidescreenUtil.BASE_WIDTH, backend.WidescreenUtil.BASE_HEIGHT);
		wideCam.bgColor = 0x00000000;
		FlxG.cameras.add(wideCam, false);
		wideCam.ensureWideCentered();
		overlayCam = wideCam;
		cameras = [overlayCam];

		dimBg = OnlineUiKit.makeModalBackdrop(OnlineUiKit.WINDOW_DIM, 1.0, overlayCam);
		dimBg.alpha = ClientPrefs.data.reduceMotion ? 1.0 : 0.0;
		add(dimBg);

		var baseW = backend.WidescreenUtil.BASE_WIDTH;
		var baseH = backend.WidescreenUtil.BASE_HEIGHT;
		_cardW = Std.int(Math.min(baseW - 72, 500));
		_cardH = 232;
		_cardX = Math.floor((baseW - _cardW) * 0.5);
		_cardY = Math.floor((baseH - _cardH) * 0.5);
		var innerX = _cardX + 26;
		var innerW = _cardW - 52;

		// Miuix SuperDialog card (Light/Dark synced)
		add(OnlineUiKit.makeGlassPanel(_cardX, _cardY, _cardW, _cardH, OnlineUiKit.BG_PANEL_SOLID, 24, OnlineUiKit.BORDER_SUBTLE, 1.0, false, overlayCam));

		var titleTxt = MiuixUI.makeText(
			innerX,
			_cardY + 26,
			innerW,
			tr('exit_dialog_title', 'Exit Game'),
			22,
			OnlineUiKit.TXT_PRIMARY,
			true,
			CENTER,
			overlayCam
		);
		add(titleTxt);

		var bodyTxt = MiuixUI.makeText(
			innerX + 6,
			_cardY + 68,
			innerW - 12,
			tr('exit_dialog_body', 'Close Uli Engine and return to your home screen?'),
			15,
			OnlineUiKit.TXT_SECONDARY,
			false,
			CENTER,
			overlayCam
		);
		add(bodyTxt);

		var btnY = _cardY + _cardH - 72;
		var btnGap = 14;
		var btnW = Std.int((innerW - btnGap) * 0.5);

		cancelBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(
			innerX,
			btnY,
			btnW,
			46,
			tr('exit_dialog_cancel', 'Cancel'),
			dismissModal,
			OnlineUiKit.BTN_SECONDARY,
			OnlineUiKit.BTN_SECONDARY_HOVER,
			OnlineUiKit.BTN_SECONDARY_TXT,
			14,
			15,
			overlayCam
		), 14);
		add(cancelBtn);

		exitBtn = OnlineUiKit.styleMiuixDanger(new MiuixButton(
			innerX + btnW + btnGap,
			btnY,
			innerW - btnW - btnGap,
			46,
			tr('exit_dialog_confirm', 'Exit'),
			confirmExit,
			OnlineUiKit.ACCENT_RED,
			OnlineUiKit.ACCENT_RED,
			0xFFFFFFFF,
			14,
			15,
			overlayCam
		), 14);
		add(exitBtn);

		if (!ClientPrefs.data.reduceMotion)
		{
			FlxTween.tween(dimBg, {alpha: 1.0}, 0.16, {ease: FlxEase.quadOut});
			overlayCam.zoom = 0.94;
			FlxTween.tween(overlayCam, {zoom: 1.0}, 0.18, {ease: FlxEase.backOut});
		}
	}

	function dismissModal()
	{
		if (_closing) return;
		_closing = true;
		FlxG.sound.play(Paths.sound('cancelMenu'), 0.7);
		#if mobile
		mobile.MobileHaptic.vibrate(20, 120);
		#end
		if (_onDismiss != null) _onDismiss();
		close();
	}

	function confirmExit()
	{
		if (_closing) return;
		_closing = true;
		FlxG.sound.play(Paths.sound('cancelMenu'), 0.8);
		#if mobile
		mobile.MobileHaptic.vibrate(32, 160);
		#end
		try
		{
			if (backend.ClientPrefs.prefsLoaded)
				backend.ClientPrefs.saveSettings();
			else if (FlxG.save != null && FlxG.save.isBound)
				FlxG.save.flush();
		}
		catch (_:Dynamic) {}
		try backend.CrashRecoveryUtil.markCleanExit() catch (_:Dynamic) {}
		#if (cpp && android)
		backend.AndroidCrashHandler.hardExitZero();
		#elseif sys
		try lime.system.System.exit(0) catch (_:Dynamic) { Sys.exit(0); }
		#end
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (_closing) return;

		if (_inputGuard > 0)
		{
			_inputGuard -= elapsed;
			return;
		}

		#if android
		if (FlxG.android.justReleased.BACK)
		{
			dismissModal();
			return;
		}
		#else
		if (controls.BACK)
		{
			dismissModal();
			return;
		}
		#end

		// tap outside card to cancel
		var tappedOutside = false;
		var tx:Float = 0;
		var ty:Float = 0;
		#if mobile
		if (FlxG.touches.list != null)
		{
			for (t in FlxG.touches.list)
			{
				if (t != null && t.justPressed)
				{
					var wp = t.getWorldPosition(overlayCam);
					tx = wp.x;
					ty = wp.y;
					tappedOutside = true;
					break;
				}
			}
		}
		#end
		if (!tappedOutside && FlxG.mouse.justPressed)
		{
			var wp = FlxG.mouse.getWorldPosition(overlayCam);
			tx = wp.x;
			ty = wp.y;
			tappedOutside = true;
		}
		if (tappedOutside && (tx < _cardX || tx > _cardX + _cardW || ty < _cardY || ty > _cardY + _cardH))
		{
			dismissModal();
		}
	}

	override function destroy()
	{
		if (overlayCam != null)
		{
			try FlxTween.cancelTweensOf(overlayCam) catch (_:Dynamic) {}
			FlxG.cameras.remove(overlayCam, true);
			overlayCam = null;
		}
		super.destroy();
	}
}
