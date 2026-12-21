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
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import online.OnlineManager;
import online.OnlineManager.OnlineSuggestionItem;
import online.OnlineUiKit;

using StringTools;

class OnlineSuggestionSubState extends MusicBeatSubstate
{
	var _item:OnlineSuggestionItem;
	var _camModal:FlxCamera;
	var _closing:Bool = false;
	var _sending:Bool = false;

	var _inputField:MiuixInputField;
	var _counterTxt:FlxText;
	var _statusTxt:FlxText;
	var _sendBtn:MiuixButton;
	var _laterBtn:MiuixButton;

	public function new(item:OnlineSuggestionItem)
	{
		super();
		_item = item;
	}

	inline static function tr(key:String, def:String):String
		return Language.getPhrase(key, def);

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;

		var wideCam = new backend.WidescreenUtil.WideHudCamera(0, 0, backend.WidescreenUtil.BASE_WIDTH, backend.WidescreenUtil.BASE_HEIGHT);
		wideCam.bgColor.alpha = 0;
		FlxG.cameras.add(wideCam, false);
		wideCam.ensureWideCentered();
		_camModal = wideCam;
		cameras = [_camModal];

		var backdrop = OnlineUiKit.makeModalBackdrop(0xC8000000, 0.0, _camModal);
		add(backdrop);
		FlxTween.tween(backdrop, {alpha: 1.0}, 0.18, {ease: FlxEase.sineOut});

		var viewW:Int = backend.WidescreenUtil.BASE_WIDTH;
		var viewH:Int = backend.WidescreenUtil.BASE_HEIGHT;
		var pw = Std.int(Math.min(680, viewW - 48));
		var innerW:Int = pw - 64;

		var titleStr:String = (_item != null && _item.title != null && _item.title.length > 0) ? _item.title : tr('sugg_default_title', 'Feedback');
		var qStr:String = (_item != null && _item.question != null && _item.question.length > 0) ? _item.question : '';
		var hasQ = (qStr.length > 0 && qStr != titleStr);

		var titleObj = MiuixUI.makeText(0, 0, innerW, '', 22, 0xFFFFFFFF, true, LEFT, _camModal);
		OnlineUiKit.fitTextToBox(titleObj, innerW, titleStr, false, 68);
		var titleH = Math.max(28, OnlineUiKit.getLogicalTextHeight(titleObj));

		var qObj:FlxText = null;
		var qH:Float = 0;
		if (hasQ)
		{
			qObj = MiuixUI.makeText(0, 0, innerW, '', 14, OnlineUiKit.TXT_SECONDARY, false, LEFT, _camModal);
			OnlineUiKit.fitTextToBox(qObj, innerW, qStr, false, 72);
			qH = Math.max(20, OnlineUiKit.getLogicalTextHeight(qObj));
		}

		var headerOffset:Float = 28 + titleH + (hasQ ? (10 + qH) : 0) + 18;
		var ph = Std.int(Math.max(348, headerOffset + 56 + 102));
		var px:Float = Math.floor((viewW - pw) * 0.5);
		var py:Float = Math.floor((viewH - ph) * 0.5);
		var innerX:Float = px + 32;

		add(OnlineUiKit.makeGlassPanel(px, py, pw, ph, OnlineUiKit.BG_PANEL_SOLID, 24, OnlineUiKit.BORDER_SUBTLE, 1.0, false, _camModal));

		titleObj.setPosition(innerX, py + 28);
		add(titleObj);
		if (qObj != null)
		{
			qObj.setPosition(innerX, py + 28 + titleH + 10);
			add(qObj);
		}

		// text input field (supports PC keyboard + Android native IME)
		var inputY:Float = py + headerOffset;
		_inputField = OnlineUiKit.styleGameInput(new MiuixInputField(innerX, inputY, innerW, 56, '', tr('sugg_placeholder', 'Write your response here...'), 15, _camModal));
		_inputField.maxLength = 240;
		_inputField.onSubmit = function() submitNow();
		add(_inputField);

		// Character counter only
		_counterTxt = MiuixUI.makeText(innerX + innerW - 96, inputY + 64, 96, '0 / 240', 12, OnlineUiKit.TXT_MUTED, false, RIGHT, _camModal);
		add(_counterTxt);

		_statusTxt = MiuixUI.makeText(innerX, py + ph - 104, innerW, '', 13, OnlineUiKit.ACCENT_RED_TXT, true, LEFT, _camModal);
		add(_statusTxt);

		// buttons: later + send
		var btnY:Float = py + ph - 72;
		var laterW = 196;
		var sendW:Int = innerW - laterW - 16;

		_laterBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(innerX, btnY, laterW, 48, tr('sugg_btn_later', 'Later'), dismissForNow,
			OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 14, 15, _camModal), 14);
		add(_laterBtn);

		_sendBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(innerX + laterW + 16, btnY, sendW, 48, tr('sugg_btn_send', 'Send Response'), submitNow,
			OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, FlxColor.WHITE, 14, 15, _camModal), 14);
		add(_sendBtn);
	}

	var _sendElapsed:Float = 0;
	var _submittedText:String = '';
	var _sentHttpFallback:Bool = false;

	function submitNow()
	{
		if (_closing || _sending || _item == null) return;
		var txt:String = (_inputField != null && _inputField.text != null) ? _inputField.text.trim() : '';
		if (txt.length == 0)
		{
			if (_statusTxt != null)
			{
				_statusTxt.color = OnlineUiKit.ACCENT_RED_TXT;
				_statusTxt.text = tr('sugg_err_empty', 'Write something before sending.');
			}
			FlxG.sound.play(Paths.sound('cancelMenu', false));
			return;
		}
		_sending = true;
		_sendElapsed = 0;
		_submittedText = txt;
		_sentHttpFallback = false;
		if (_statusTxt != null)
		{
			_statusTxt.color = OnlineUiKit.ACCENT_GREEN_TXT;
			_statusTxt.text = tr('sugg_sending', 'Sending...');
		}
		FlxG.sound.play(Paths.sound('confirmMenu', false));
		OnlineManager.submitSuggestionReply(_item.id, txt, function(_ok:Bool, _err:String) {
			finish();
		});
	}

	function dismissForNow()
	{
		if (_closing || _sending) return;
		if (_item != null) OnlineManager.dismissSuggestionForSession(_item.id);
		FlxG.sound.play(Paths.sound('cancelMenu', false));
		finish();
	}

	function finish()
	{
		if (_closing) return;
		_closing = true;
		OnlineManager.clearSuggestionReplyCallback();
		PsychUIInputText.focusOn = null;
		#if mobile
		if (touchPad != null)
			touchPad.deactivate();
		#end
		if (FlxG.state != null) FlxG.state.persistentUpdate = true;
		close();
	}

	override function update(elapsed:Float)
	{
		#if mobile
		if (touchPad != null && touchPad.visible)
		{
			touchPad.visible = false;
			touchPad.active = false;
		}
		#end
		var prevBlocked:Bool = MiuixUI.inputBlocked;
		MiuixUI.inputBlocked = false;
		try
		{
			super.update(elapsed);
		}
		catch (e:Dynamic)
		{
			MiuixUI.inputBlocked = prevBlocked;
			throw e;
		}
		MiuixUI.inputBlocked = prevBlocked;
		if (_closing) return;
		if (_sending)
		{
			_sendElapsed += elapsed;
			if (!_sentHttpFallback && _sendElapsed >= 0.85)
			{
				_sentHttpFallback = true;
				if (_item != null && _submittedText.length > 0)
					OnlineManager.sendSuggestionReplyHttpFallback(_item.id, _submittedText);
			}
			if (_sendElapsed >= 1.25)
			{
				finish();
				return;
			}
		}

		if (_inputField != null && _counterTxt != null)
		{
			var len:Int = (_inputField.text != null) ? _inputField.text.length : 0;
			_counterTxt.text = '$len / 240';
		}

		if (PsychUIInputText.focusOn != null) return;
		if (controls.BACK || FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
		{
			dismissForNow();
		}
	}

	override function destroy()
	{
		PsychUIInputText.focusOn = null;
		super.destroy();
		if (_camModal != null)
		{
			if (FlxG.cameras.list.contains(_camModal))
				FlxG.cameras.remove(_camModal, true);
			else
				_camModal.destroy();
			_camModal = null;
		}
	}
}
