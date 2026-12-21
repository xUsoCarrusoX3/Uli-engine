package online.substates;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.FlxCamera;
import flixel.text.FlxText;
import flixel.tweens.FlxTween;
import flixel.tweens.FlxEase;
import flixel.util.FlxColor;
import backend.Language;
import backend.Paths;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import online.OnlineUiKit;
import online.OnlineVoiceChat;

class OnlineVoiceConsentSubState extends backend.MusicBeatSubstate
{
	var modalCam:FlxCamera;
	var onDecision:Bool->Void;
	var _closing:Bool = false;

	public function new(?onDecision:Bool->Void)
	{
		super();
		this.onDecision = onDecision;
	}

	inline function tr(key:String, def:String, ?vals:Array<Dynamic>):String
		return Language.getPhrase(key, def, vals);

	override function create()
	{
		super.create();

		var wideCam = new backend.WidescreenUtil.WideHudCamera(0, 0, backend.WidescreenUtil.BASE_WIDTH, backend.WidescreenUtil.BASE_HEIGHT);
		wideCam.bgColor = 0x00000000;
		FlxG.cameras.add(wideCam, false);
		wideCam.ensureWideCentered();
		modalCam = wideCam;
		cameras = [modalCam];

		var dim = OnlineUiKit.makeModalBackdrop(0xB805070E, 0.0, modalCam);
		add(dim);
		FlxTween.tween(dim, {alpha: 1}, 0.18, {ease: FlxEase.quadOut});

		var w = 576;
		var h = 368;
		var cx = (backend.WidescreenUtil.BASE_WIDTH - w) * 0.5;
		var cy = (backend.WidescreenUtil.BASE_HEIGHT - h) * 0.5;

		add(OnlineUiKit.makeGlassPanel(cx, cy, w, h, OnlineUiKit.BG_PANEL, 20, OnlineUiKit.BORDER_SUBTLE, 1.0, false, modalCam));

		// top microphone emblem
		var emblemBg = OnlineUiKit.makeGlassPanel(cx + (w - 64) * 0.5, cy + 20, 64, 64, OnlineUiKit.ACCENT_BLUE_BG, 18, OnlineUiKit.ACCENT_BLUE, 1.0, false, modalCam);
		add(emblemBg);
		var micGfx = Paths.image('online/icons/mic');
		if (micGfx != null && Paths.isGraphicValid(micGfx))
		{
			var micSpr = new FlxSprite(emblemBg.x + 12, emblemBg.y + 12, micGfx);
			micSpr.setGraphicSize(40, 40);
			micSpr.updateHitbox();
			micSpr.antialiasing = true;
			micSpr.scrollFactor.set();
			micSpr.cameras = [modalCam];
			add(micSpr);
		}

		var title = MiuixUI.makeText(cx + 28, cy + 94, w - 56, tr('online_voice_consent_title', 'Voice Chat - User Discretion'), 19, OnlineUiKit.TXT_PRIMARY, true, CENTER, modalCam);
		add(title);

		var card = OnlineUiKit.makeGlassPanel(cx + 24, cy + 132, w - 48, 146, OnlineUiKit.BG_INSET, 14, OnlineUiKit.BORDER_SUBTLE, 1.0, false, modalCam);
		add(card);

		var body = MiuixUI.makeText(
			cx + 40,
			cy + 144,
			w - 80,
			tr('online_voice_consent_body',
				'Online & LAN rooms support live proximity Voice Chat.\n\n'
				+ '- Player voices are live and unmoderated - user discretion is advised.\n'
				+ '- Until you confirm, you will NOT hear other players or transmit audio.\n'
				+ '- You can mute or unmute your microphone anytime inside a room or match.'),
			12,
			OnlineUiKit.TXT_SECONDARY,
			false,
			LEFT,
			modalCam
		);
		add(body);

		var btnY:Float = cy + h - 66;
		var btnH = 44;
		var btnGap = 14;
		var btnW = Std.int((w - 48 - btnGap) * 0.5);

		var declineBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(cx + 24, btnY, btnW, btnH, tr('online_voice_consent_decline', 'Keep Muted'), function()
		{
			choose(false);
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 12, 12, modalCam), 14);
		add(declineBtn);

		var acceptBtn = OnlineUiKit.styleMiuixSuccess(new MiuixButton(cx + 24 + btnW + btnGap, btnY, btnW, btnH, tr('online_voice_consent_accept', 'Accept & Enable Voice'), function()
		{
			choose(true);
		}, OnlineUiKit.ACCENT_GREEN, OnlineUiKit.ACCENT_GREEN_HOVER, FlxColor.WHITE, 12, 12, modalCam), 14);
		add(acceptBtn);

		FlxG.mouse.visible = true;
	}

	function choose(accepted:Bool)
	{
		if (_closing) return;
		_closing = true;
		FlxG.sound.play(Paths.sound(accepted ? 'confirmMenu' : 'cancelMenu'), 0.65);
		OnlineVoiceChat.applyConsentChoice(accepted);
		var cb = onDecision;
		close();
		if (cb != null) cb(accepted);
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);
		if (controls.BACK)
			choose(false);
	}

	override function destroy()
	{
		if (modalCam != null)
		{
			try { FlxG.cameras.remove(modalCam, true); } catch (_:Dynamic) {}
			modalCam = null;
		}
		super.destroy();
	}
}

