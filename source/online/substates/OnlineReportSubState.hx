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

class OnlineReportSubState extends MusicBeatSubstate
{
	var _mode:String; // 'user' | 'bug'
	var _prefillTarget:String;
	var _targetPeerId:String;
	var _targetSkin:String;
	var _onClosed:Void->Void;
	var _camModal:FlxCamera;
	var _closing:Bool = false;
	var _busy:Bool = false;
	var _busyTimer:Float = 0;
	var _sendBtn:MiuixButton;

	var _targetField:MiuixInputField;
	var _reasonField:MiuixInputField;
	var _statusTxt:FlxText;

	var _prevOnReportResult:Bool->String->String->Void = null;

	inline static function tr(key:String, def:String, ?vals:Array<Dynamic>):String
		return Language.getPhrase(key, def, vals);

	public function new(mode:String = 'bug', ?prefillTarget:String = '', ?onClosed:Void->Void, ?targetPeerId:String = '', ?targetSkin:String = '')
	{
		super();
		_mode = (mode == 'user') ? 'user' : 'bug';
		_prefillTarget = prefillTarget != null ? prefillTarget.trim() : '';
		_targetPeerId = targetPeerId != null ? targetPeerId.trim() : '';
		_targetSkin = targetSkin != null ? targetSkin.trim() : '';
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
		backdrop.alpha = 0.72;
		backdrop.scrollFactor.set();
		backdrop.cameras = [_camModal];
		add(backdrop);

		var isUser = (_mode == 'user');
		var mw = Std.int(Math.min(540, FlxG.width - 60));
		var mh:Int = isUser ? 404 : 362;
		var mx = (FlxG.width - mw) * 0.5;
		var my = (FlxG.height - mh) * 0.5;
		var innerW:Int = mw - 56;

		add(OnlineUiKit.makeGlassPanel(mx, my, mw, mh, OnlineUiKit.BG_PANEL_SOLID, 20, OnlineUiKit.BORDER_SUBTLE, 1.0, false, _camModal));
		add(OnlineUiKit.makeGlassPanel(mx + 1, my + 1, mw - 2, 62, OnlineUiKit.BG_INSET, 19, 0, 0, false, _camModal));
		var titleStr = isUser ? tr('online_report_user_title', 'Report Player') : tr('online_report_bug_title', 'Report a Bug');
		add(MiuixUI.makeText(mx + 28, my + 17, innerW - 56, titleStr, 20, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));
		add(MiuixUI.makeText(mx + 28, my + 42, innerW - 56, isUser ? 'Help keep lobbies fair' : 'Tell us what went wrong', 11, OnlineUiKit.TXT_SECONDARY, false, LEFT, _camModal));

		var closeBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(mx + mw - 58, my + 15, 34, 34, 'X', function() finish(),
			OnlineUiKit.BTN_SECONDARY, OnlineUiKit.ACCENT_RED, OnlineUiKit.TXT_PRIMARY, 10, 14, _camModal), 10);
		add(closeBtn);

		var curY:Float = my + 78;
		if (isUser)
		{
			add(MiuixUI.makeText(mx + 28, curY, innerW, tr('online_report_target_lbl', 'Player username'), 12, OnlineUiKit.TXT_SECONDARY, true, LEFT, _camModal));
			curY += 20;
			_targetField = OnlineUiKit.themeInput(new MiuixInputField(mx + 28, curY, innerW, 40, _prefillTarget, '@username', 14, _camModal));
			_targetField.maxLength = 28;
			add(_targetField);
			curY += 56;
		}

		var reasonLbl = isUser
			? tr('online_report_reason_lbl', 'What happened')
			: tr('online_report_bug_lbl', 'Describe the issue');
		add(MiuixUI.makeText(mx + 28, curY, innerW, reasonLbl, 12, OnlineUiKit.TXT_SECONDARY, true, LEFT, _camModal));
		curY += 20;

		var ph = isUser
			? tr('online_report_reason_ph', 'Spam, harassment, cheating...')
			: tr('online_report_bug_ph', 'What happened, mod/song name, steps...');
		_reasonField = OnlineUiKit.themeInput(new MiuixInputField(mx + 28, curY, innerW, 44, '', ph, 13, _camModal));
		_reasonField.maxLength = 380;
		_reasonField.onSubmit = function() submit();
		add(_reasonField);
		curY += 58;

		var noteStr = isUser
			? (_targetSkin.length > 0
				? tr('online_report_user_skin_note', 'Includes a compressed preview of their equipped custom skin. False reports are rate-limited.')
				: tr('online_report_user_note', 'Abusing false reports may trigger rate limits.'))
			: tr('online_report_bug_note', 'Automatically includes engine version and platform.');
		add(MiuixUI.makeText(mx + 28, curY, innerW, noteStr, 11, OnlineUiKit.TXT_MUTED, false, LEFT, _camModal));
		curY += 24;

		_statusTxt = MiuixUI.makeText(mx + 28, curY, innerW, '', 12, OnlineUiKit.ACCENT_AMBER_TXT, true, CENTER, _camModal);
		add(_statusTxt);

		_sendBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(mx + 28, my + mh - 66, innerW, 44, tr('online_send_report_btn', 'Send Report'), function() submit(),
			OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 12, 14, _camModal), 12);
		add(_sendBtn);

		_prevOnReportResult = OnlineManager.onReportResult;
		OnlineManager.onReportResult = function(ok:Bool, kind:String, message:String)
		{
			if (_prevOnReportResult != null) _prevOnReportResult(ok, kind, message);
			if (!exists || !alive || _closing) return;
			_busy = false;
			_busyTimer = 0;
			if (_statusTxt != null)
			{
				_statusTxt.text = message;
				_statusTxt.color = ok ? OnlineUiKit.ACCENT_GREEN_TXT : OnlineUiKit.ACCENT_RED_TXT;
			}
			if (ok)
			{
				FlxG.sound.play(Paths.sound('confirmMenu'), 0.65);
				new flixel.util.FlxTimer().start(0.95, function(_) { if (exists && alive && !_closing) finish(); });
			}
			else
			{
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
			}
		};
	}

	function submit()
	{
		if (_busy || _closing) return;
		PsychUIInputText.focusOn = null;
		var txt:String = _reasonField != null && _reasonField.text != null ? _reasonField.text.trim() : '';
		if (txt.length < 4)
		{
			if (_statusTxt != null)
			{
				_statusTxt.text = tr('online_report_short', 'Please write at least 4 characters.');
				_statusTxt.color = OnlineUiKit.ACCENT_RED_TXT;
			}
			return;
		}
		if (_mode == 'user')
		{
			var target:String = _targetField != null && _targetField.text != null ? _targetField.text.trim() : '';
			if (target.length < 2)
			{
				if (_statusTxt != null)
				{
					_statusTxt.text = tr('online_report_need_user', 'Enter the player username.');
					_statusTxt.color = OnlineUiKit.ACCENT_RED_TXT;
				}
				return;
			}
			_busy = true;
			_busyTimer = 0;
			if (_statusTxt != null)
			{
				_statusTxt.text = (_targetSkin.length > 0)
					? tr('online_report_packing_skin', 'Compressing skin evidence & sending...')
					: tr('online_sending', 'Sending...');
				_statusTxt.color = OnlineUiKit.ACCENT_BLUE_TXT;
			}
			var skinLow = _targetSkin.toLowerCase();
			var isCustomSkin:Bool = (_targetSkin.length > 0 && skinLow != 'bf' && skinLow != 'default');
			var skinEv:String = isCustomSkin ? online.OnlineAvatarManager.buildExtremeSkinEvidenceBase64(_targetSkin) : '';
			if (isCustomSkin && skinEv.length == 0)
			{
				_busy = false;
				_busyTimer = 0;
				if (_statusTxt != null)
				{
					_statusTxt.text = tr('online_report_skin_img_required', 'Could not capture skin image yet. Wait for the skin to load & try again.');
					_statusTxt.color = OnlineUiKit.ACCENT_RED_TXT;
				}
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
				return;
			}
			OnlineManager.reportUser(target, txt, _targetPeerId, _targetSkin, skinEv);
		}
		else
		{
			_busy = true;
			_busyTimer = 0;
			if (_statusTxt != null)
			{
				_statusTxt.text = tr('online_sending', 'Sending...');
				_statusTxt.color = OnlineUiKit.ACCENT_BLUE_TXT;
			}
			OnlineManager.submitInGameBugReport(txt, 'Mod: ${backend.Mods.currentModDirectory}\nState: In-Game Bug Report');
		}
	}

	function finish()
	{
		if (_closing) return;
		_closing = true;
		PsychUIInputText.focusOn = null;
		OnlineManager.onReportResult = _prevOnReportResult;
		var cb = _onClosed;
		close();
		if (cb != null) cb();
	}

	override function destroy()
	{
		PsychUIInputText.focusOn = null;
		OnlineManager.onReportResult = _prevOnReportResult;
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
		if (_busy)
		{
			_busyTimer += elapsed;
			if (_busyTimer >= 10.5)
			{
				_busy = false;
				_busyTimer = 0;
				if (_statusTxt != null)
				{
					_statusTxt.text = tr('online_report_timeout', 'Request timed out. Check connection & tap Send Report to retry.');
					_statusTxt.color = 0xFFF87171;
				}
				FlxG.sound.play(Paths.sound('cancelMenu'), 0.5);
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
