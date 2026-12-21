package substates;

import backend.CrashRecoveryUtil;
import backend.Language;
import backend.MusicBeatSubstate;
import backend.ui.MiuixUI;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.group.FlxGroup;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import lime.system.Clipboard;
import objects.HealthIcon;
import online.OnlineUiKit;

using StringTools;

class CrashRecoverySubState extends MusicBeatSubstate
{
	var _report:CrashRecoveryReport;
	var _camModal:FlxCamera;
	var _dimBg:FlxSprite;
	var _closing:Bool = false;
	var _showDetails:Bool = false;

	var _summaryTxt:FlxText;
	var _detailsBtn:MiuixButton;
	var _copiedTxt:FlxText;

	inline static function tr(key:String, def:String, ?vals:Array<Dynamic>):String
		return Language.getPhrase(key, def, vals);

	public function new(report:CrashRecoveryReport)
	{
		super();
		_report = report;
	}

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;

		#if mobile
		if (touchPad != null)
			touchPad.setActionButtonsVisible(false, false);
		#end

		_camModal = new FlxCamera();
		_camModal.bgColor.alpha = 0;
		FlxG.cameras.add(_camModal, false);

		_dimBg = new FlxSprite().makeGraphic(1, 1, FlxColor.BLACK);
		_dimBg.scale.set(FlxG.width, FlxG.height);
		_dimBg.updateHitbox();
		_dimBg.alpha = 0.78;
		_dimBg.scrollFactor.set();
		_dimBg.cameras = [_camModal];
		add(_dimBg);

		var mw = Std.int(Math.min(FlxG.width - 72, 760));
		var mh = Std.int(Math.min(FlxG.height - 64, 466));
		var mx:Float = Math.floor((FlxG.width - mw) * 0.5);
		var my:Float = Math.floor((FlxG.height - mh) * 0.5);
		var inX:Float = mx + 30;
		var inW:Int = mw - 60;

		add(OnlineUiKit.makeGlassPanel(mx, my, mw, mh, OnlineUiKit.BG_PANEL_SOLID, 20, OnlineUiKit.BORDER_SUBTLE, 1.0, false, _camModal));

		// header title
		var headerTitle = tr('crash_recovery_title', 'The game closed unexpectedly');
		add(MiuixUI.makeText(inX, my + 20, inW - 76, headerTitle, 20, OnlineUiKit.TXT_PRIMARY, true, LEFT, _camModal));

		// dizzy/losing boyfriend icon on header right
		try
		{
			var bfIc = new HealthIcon('bf', false);
			bfIc.animation.curAnim.curFrame = 1;
			var maxD = Math.max(1.0, Math.max(bfIc.frameWidth, bfIc.frameHeight));
			var sc = Math.min(0.44, 50.0 / maxD);
			bfIc.autoAdjustOffset = false;
			bfIc.scale.set(sc, sc);
			bfIc.updateHitbox();
			bfIc.origin.set(bfIc.frameWidth * 0.5, bfIc.frameHeight * 0.5);
			bfIc.offset.set(0.5 * (bfIc.frameWidth - bfIc.width), 0.5 * (bfIc.frameHeight - bfIc.height));
			bfIc.scrollFactor.set();
			bfIc.cameras = [_camModal];
			bfIc.x = mx + mw - 76;
			bfIc.y = my + 8;
			add(bfIc);
		}
		catch (_:Dynamic) {}

		// plain cause line + short description
		var diag = resolveDiagnosis(_report);
		add(MiuixUI.makeText(inX, my + 74, inW, diag.causeLabel, 14, diag.pillText, true, LEFT, _camModal));
		add(MiuixUI.makeText(inX, my + 100, inW, diag.friendlyBody, 13, OnlineUiKit.TXT_SECONDARY, false, LEFT, _camModal));

		// neutral inset log box + details toggle
		var boxY:Float = my + 152;
		var boxH = 198;
		add(OnlineUiKit.makeGlassPanel(inX, boxY, inW, boxH, OnlineUiKit.BG_INSET, 12, OnlineUiKit.BORDER_SUBTLE, 1.0, false, _camModal));

		_summaryTxt = MiuixUI.makeText(inX + 14, boxY + 12, inW - 28, buildCompactSummary(), 13, OnlineUiKit.TXT_PRIMARY, false, LEFT, _camModal);
		add(_summaryTxt);

		_detailsBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(inX + inW - 128, boxY + boxH - 34, 118, 26, tr('crash_btn_details', 'Show Details'), function()
		{
			_showDetails = !_showDetails;
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.45);
			_detailsBtn.setText(_showDetails ? tr('crash_btn_hide_details', 'Hide Details') : tr('crash_btn_details', 'Show Details'));
			_summaryTxt.text = _showDetails ? buildDetailedTrace() : buildCompactSummary();
			var nextLogicalSize:Int = _showDetails ? 11 : 13;
			var dpi:Float = MiuixUI.getUiTextDpi();
			_summaryTxt.size = Std.int(Math.round(nextLogicalSize * dpi));
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 8, 10, _camModal), 8);
		add(_detailsBtn);

		_copiedTxt = MiuixUI.makeText(inX, boxY + boxH + 8, inW, '', 12, OnlineUiKit.ACCENT_GREEN_TXT, true, LEFT, _camModal);
		add(_copiedTxt);

		var btnY:Float = my + mh - 68;
		var bGap = 12;
		var b1W = Std.int((inW - bGap) * 0.5);
		var b2W:Int = inW - b1W - bGap;

		var copyBtn = OnlineUiKit.styleMiuixSecondary(new MiuixButton(inX, btnY, b1W, 44, tr('crash_btn_copy', 'Copy Report'), function()
		{
			FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
			online.OnlineUiKit.copyTextToClipboard(buildFullClipboardReport());
			if (_copiedTxt != null) _copiedTxt.text = tr('crash_copied_ok', 'Report copied to clipboard!');
		}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 12, 14, _camModal), 12);
		add(copyBtn);

		var contBtn = OnlineUiKit.styleMiuixPrimary(new MiuixButton(inX + b1W + bGap, btnY, b2W, 44, tr('crash_btn_close', 'Close'), function()
		{
			FlxG.sound.play(Paths.sound('confirmMenu'), 0.65);
			closeModal();
		}, OnlineUiKit.ACCENT_BLUE, OnlineUiKit.ACCENT_BLUE_HOVER, 0xFFFFFFFF, 12, 14, _camModal), 12);
		add(contBtn);
	}

	function resolveDiagnosis(r:CrashRecoveryReport):{causeLabel:String, friendlyBody:String, pillFill:Int, pillBevel:Int, pillText:Int}
	{
		var k = (r != null && r.kind != null) ? r.kind : 'crash';
		return switch (k)
		{
			case 'oom':
				{
					causeLabel: tr('crash_cause_oom', 'Out of memory (RAM)'),
					friendlyBody: tr('crash_body_oom', 'The last song or mod ran out of available memory.'),
					pillFill: 0xFF000000,
					pillBevel: 0xFF000000,
					pillText: 0xFFF2B84B
				};
			case 'mod_script':
				{
					causeLabel: tr('crash_cause_mod', 'Mod script error'),
					friendlyBody: tr('crash_body_mod', 'A mod script threw an error in the previous session.'),
					pillFill: 0xFF000000,
					pillBevel: 0xFF000000,
					pillText: 0xFFE36D72
				};
			case 'missing_asset':
				{
					causeLabel: tr('crash_cause_asset', 'Missing file or asset'),
					friendlyBody: tr('crash_body_asset', 'A required image, sound, or chart file could not be loaded.'),
					pillFill: 0xFF000000,
					pillBevel: 0xFF000000,
					pillText: 0xFFB892F8
				};
			case 'unclean_exit':
				{
					causeLabel: tr('crash_cause_unclean', 'Unexpected close'),
					friendlyBody: tr('crash_body_unclean', 'The previous session closed before saving cleanly.'),
					pillFill: 0xFF000000,
					pillBevel: 0xFF000000,
					pillText: 0xFF6AB4F5
				};
			default:
				{
					causeLabel: tr('crash_cause_generic', 'Engine crash'),
					friendlyBody: tr('crash_body_generic', 'The game hit an unexpected error during the last session.'),
					pillFill: 0xFF000000,
					pillBevel: 0xFF000000,
					pillText: 0xFFE36D72
				};
		};
	}

	function buildCompactSummary():String
	{
		if (_report == null) return '';
		var lines:Array<String> = [];
		if (_report.summary != null && _report.summary.length > 0)
			lines.push(_report.summary);
		var ctx:Array<String> = [];
		if (_report.mod != null && _report.mod.length > 0) ctx.push('Mod: ' + _report.mod);
		else ctx.push('Mod: Base Game');
		if (_report.song != null && _report.song.length > 0) ctx.push('Song: ' + _report.song);
		if (_report.ramMb > 0) ctx.push('RAM: ~${_report.ramMb} MB');
		lines.push(ctx.join('  •  '));
		return lines.join('\n\n');
	}

	function buildDetailedTrace():String
	{
		if (_report == null || _report.fullTrace == null) return buildCompactSummary();
		var raw = _report.fullTrace.trim();
		var lines = raw.split('\n');
		if (lines.length > 7) lines = lines.slice(0, 7);
		return lines.join('\n');
	}

	function buildFullClipboardReport():String
	{
		if (_report == null) return 'Uli Engine Crash Report';
		return 'Uli Engine ${states.MainMenuState.ulisegasVersion} Crash Report\n'
			+ 'Cause: ${_report.causeCode}\n'
			+ 'State: ${_report.state}\n'
			+ 'Mod: ${_report.mod.length > 0 ? _report.mod : "Base Game"}\n'
			+ 'Song: ${_report.song}\n'
			+ 'RAM: ~${_report.ramMb} MB\n'
			+ 'Time: ${_report.timestamp}\n\n'
			+ _report.fullTrace;
	}

	function closeModal()
	{
		if (_closing) return;
		_closing = true;
		#if mobile
		if (touchPad != null) touchPad.deactivate();
		#end
		close();
	}

	override public function onResize(Width:Int, Height:Int)
	{
		super.onResize(Width, Height);
		if (_dimBg != null)
		{
			_dimBg.scale.set(FlxG.width, FlxG.height);
			_dimBg.updateHitbox();
		}
	}

	override function update(elapsed:Float)
	{
		if (!backend.ui.GamepadUiCursor.isActive() && (FlxG.mouse.justMoved || FlxG.mouse.justPressed))
			FlxG.mouse.visible = true;
		super.update(elapsed);
		if (FlxG.keys.justPressed.ESCAPE || FlxG.keys.justPressed.ENTER)
			closeModal();
	}

	override function destroy()
	{
		super.destroy();
		if (_camModal != null)
		{
			FlxG.cameras.remove(_camModal, true);
			_camModal = null;
		}
	}
}
