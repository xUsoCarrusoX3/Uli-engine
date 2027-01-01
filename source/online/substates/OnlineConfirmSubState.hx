package online.substates;

import backend.Controls;
import backend.Language;
import backend.Paths;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.FlxGraphic;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import online.OnlineUiKit;
import openfl.display.BitmapData;

class OnlineConfirmSubState extends MusicBeatSubstate
{
	var _title:String;
	var _body:String;
	var _confirmLabel:String;
	var _cancelLabel:String;
	var _isDestructive:Bool;
	var _onDecision:Bool->Void;
	var _camModal:FlxCamera;
	var _closing:Bool = false;
	var _focusConfirm:Bool = false;
	var _cancelBtn:MiuixButton;
	var _confirmBtn:MiuixButton;
	var _ownedBlurBmp:BitmapData = null;
	var _ownedGfxs:Array<FlxGraphic> = [];

	public function new(title:String, body:String, confirmLabel:String, onDecision:Bool->Void, ?cancelLabel:String = null, isDestructive:Bool = true)
	{
		super();
		_title = title;
		_body = body;
		_confirmLabel = confirmLabel;
		_cancelLabel = cancelLabel;
		_isDestructive = isDestructive;
		_onDecision = onDecision;
		_focusConfirm = !isDestructive;
	}

	function trackGfx(bmp:BitmapData):FlxGraphic
	{
		if (bmp == null) return null;
		var g = FlxGraphic.fromBitmapData(bmp, false, null, false);
		if (g != null && Paths.isGraphicValid(g))
		{
			g.persist = true;
			_ownedGfxs.push(g);
			return g;
		}
		try { bmp.dispose(); } catch (_:Dynamic) {}
		return null;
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

		// One-shot intense frosted blur snapshot of the underlying state before adding modal camera
		_ownedBlurBmp = OnlineUiKit.captureStateBackdropBlur(FlxG.state, null, 0xFF070A12, 6, 4, 1.30);

		_camModal = new FlxCamera();
		_camModal.bgColor.alpha = 0;
		_camModal.alpha = 0;
		FlxG.cameras.add(_camModal, false);

		// Full-screen blurred backdrop layer (dissolves busy UI/thumbnails smoothly)
		if (_ownedBlurBmp != null)
		{
			var bgBlurSpr = new FlxSprite(0, 0);
			var bgGfx = trackGfx(_ownedBlurBmp.clone());
			if (bgGfx != null)
			{
				bgBlurSpr.loadGraphic(bgGfx);
				bgBlurSpr.antialiasing = true;
				bgBlurSpr.scale.set(FlxG.width / Math.max(1.0, bgBlurSpr.width), FlxG.height / Math.max(1.0, bgBlurSpr.height));
				bgBlurSpr.updateHitbox();
				bgBlurSpr.setPosition(0, 0);
				bgBlurSpr.scrollFactor.set();
				bgBlurSpr.cameras = [_camModal];
				add(bgBlurSpr);
			}
		}

		// Soft deep glass scrim so the frosted dialog always pops with high contrast
		var scrim = new FlxSprite().makeGraphic(1, 1, 0xFF050810);
		scrim.scale.set(FlxG.width, FlxG.height);
		scrim.updateHitbox();
		scrim.alpha = (_ownedBlurBmp != null) ? (_isDestructive ? 0.56 : 0.46) : 0.72;
		scrim.scrollFactor.set();
		scrim.cameras = [_camModal];
		add(scrim);

		var mw = 540;
		var padX = 28;
		var textW = mw - padX * 2;

		// Measure wrapped body height cleanly so Spanish/long messages never crowd buttons
		var bodyTxt = MiuixUI.makeText(0, 0, textW, _body, 14, 0xFFD6DEE9, false, LEFT, _camModal);
		var bodyH = Math.max(52.0, bodyTxt.height);
		var mh = Std.int(Math.max(236, Math.min(460, Math.ceil(74 + bodyH + 86))));
		var mx:Float = Math.floor((FlxG.width - mw) * 0.5);
		var my:Float = Math.floor((FlxG.height - mh) * 0.5);

		// Soft layered ambient elevation shadows
		add(OnlineUiKit.makeGlassPanel(mx - 6, my + 12, mw + 12, mh + 6, 0x26000000, 32, 0, 0, false, _camModal));
		add(OnlineUiKit.makeGlassPanel(mx - 2, my + 6, mw + 4, mh + 2, 0x3A000000, 29, 0, 0, false, _camModal));

		// High-end refracted frosted glass modal card
		var cardTint = _isDestructive ? 0xC6181018 : 0xB80E1422;
		var cardRim = _isDestructive ? 0x6CF87171 : 0x56FFFFFF;
		var cardBmp = OnlineUiKit.buildFrostedCardBitmap(_ownedBlurBmp, mx, my, mw, mh, 26, cardTint, cardRim, 1.35, 0.24);
		var cardSpr = new FlxSprite(mx, my);
		var cardGfx = trackGfx(cardBmp);
		if (cardGfx != null) cardSpr.loadGraphic(cardGfx);
		cardSpr.antialiasing = true;
		cardSpr.scrollFactor.set();
		cardSpr.cameras = [_camModal];
		add(cardSpr);

		// Subtle top edge highlight pill inside card
		var accentCol = _isDestructive ? 0xFFEF4444 : 0xFF3B82F6;
		var accentPill = OnlineUiKit.makeGlassPanel(mx + padX, my + 24, 4, 24, accentCol, 2, 0, 0, false, _camModal);
		add(accentPill);

		var titleCol = _isDestructive ? OnlineUiKit.ACCENT_RED_TXT : 0xFFF8FAFC;
		var titleTxt = MiuixUI.makeText(
			mx + padX + 14, my + 21, textW - 14,
			_title,
			20, titleCol, true, LEFT, _camModal
		);
		add(titleTxt);

		add(OnlineUiKit.makeDivider(mx + padX, my + 62, textW, 0x22FFFFFF, _camModal));

		bodyTxt.setPosition(mx + padX, my + 78);
		add(bodyTxt);

		var btnY:Float = my + mh - 62;
		var btnGap = 14;
		var btnW = Std.int((textW - btnGap) * 0.5);
		var cancelText = (_cancelLabel != null && _cancelLabel.length > 0)
			? _cancelLabel
			: Language.getPhrase('cancel_button', 'Cancel');

		_cancelBtn = new MiuixButton(
			mx + padX, btnY, btnW, 42,
			cancelText,
			function() finish(false),
			OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 14, 13, _camModal
		);
		add(_cancelBtn);

		_confirmBtn = new MiuixButton(
			mx + padX + btnW + btnGap, btnY, btnW, 42,
			_confirmLabel,
			function() finish(true),
			OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, FlxColor.WHITE, 14, 13, _camModal
		);
		add(_confirmBtn);

		syncFocusVisuals();
		FlxTween.tween(_camModal, {alpha: 1.0}, 0.16, {ease: FlxEase.quadOut});
	}

	function syncFocusVisuals()
	{
		if (_cancelBtn == null || _confirmBtn == null) return;
		if (_isDestructive)
		{
			if (_focusConfirm)
			{
				OnlineUiKit.styleMiuixSecondary(_cancelBtn, 14);
				OnlineUiKit.styleMiuixDanger(_confirmBtn, 14);
			}
			else
			{
				OnlineUiKit.styleMiuixPrimary(_cancelBtn, 14);
				OnlineUiKit.styleMiuixDangerSoft(_confirmBtn, 14);
			}
		}
		else
		{
			if (_focusConfirm)
			{
				OnlineUiKit.styleMiuixSecondary(_cancelBtn, 14);
				OnlineUiKit.styleMiuixPrimary(_confirmBtn, 14);
			}
			else
			{
				OnlineUiKit.styleMiuixSecondary(_cancelBtn, 14);
				OnlineUiKit.styleMiuixTertiary(_confirmBtn, 14);
			}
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
		else if (!Controls.isBackSuppressed() && (controls.BACK #if android || FlxG.android.justReleased.BACK #end))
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
		if (_camModal != null)
			FlxTween.cancelTweensOf(_camModal);
		var cam = _camModal;
		_camModal = null;
		super.destroy();
		for (g in _ownedGfxs)
			Paths.destroyGraphic(g);
		_ownedGfxs = [];
		if (_ownedBlurBmp != null)
		{
			try { _ownedBlurBmp.dispose(); } catch (_:Dynamic) {}
			_ownedBlurBmp = null;
		}
		if (cam != null)
		{
			if (FlxG.cameras.list.contains(cam))
				FlxG.cameras.remove(cam, true);
			else
				cam.destroy();
		}
	}
}
