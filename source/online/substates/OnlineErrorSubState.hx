package online.substates;

import backend.Paths;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import lime.system.Clipboard;

using StringTools;

class OnlineErrorSubState extends MusicBeatSubstate
{
	var _title:String;
	var _details:String;
	var _onClose:Void->Void;

	var overlayCam:FlxCamera;
	var copyBtn:MiuixButton;
	var bodyTxt:FlxText;
	var statusTxt:FlxText;
	var _lines:Array<String> = [];
	var _scrollIdx:Int = 0;
	var _maxVisibleLines:Int = 15;
	var _copiedTimer:Float = 0;

	public function new(title:String, details:String, ?onClose:Void->Void)
	{
		super();
		_title = (title != null && title.trim().length > 0) ? title.trim() : 'Online Error';
		_details = (details != null && details.trim().length > 0) ? details.trim() : 'An unexpected error occurred.';
		_onClose = onClose;
	}

	override function create()
	{
		super.create();
		FlxG.mouse.visible = true;

		overlayCam = new FlxCamera();
		overlayCam.bgColor = !online.OnlineUiKit.isDarkMode ? 0x66000000 : 0xAA000000;
		FlxG.cameras.add(overlayCam, false);
		cameras = [overlayCam];

		var cardW = Std.int(Math.min(FlxG.width - 72, 860));
		var cardH = Std.int(Math.min(FlxG.height - 84, 490));
		var cx:Float = Math.floor((FlxG.width - cardW) * 0.5);
		var cy:Float = Math.floor((FlxG.height - cardH) * 0.5);

		add(online.OnlineUiKit.makeGlassPanel(cx, cy, cardW, cardH, online.OnlineUiKit.BG_PANEL_SOLID, 20, online.OnlineUiKit.BORDER_SUBTLE, 1.0, false, overlayCam));

		add(MiuixUI.makeText(cx + 22, cy + 19, cardW - 44, _title, 19, online.OnlineUiKit.ACCENT_RED_TXT, true, LEFT, overlayCam));
		add(MiuixUI.makeText(cx + 22, cy + 48, cardW - 44, 'Copy the error log below to troubleshoot.', 11, online.OnlineUiKit.TXT_SECONDARY, false, LEFT, overlayCam));

		// diagnostic log container
		var boxX:Float = cx + 20;
		var boxY:Float = cy + 72;
		var boxW:Int = cardW - 40;
		var boxH:Int = cardH - 152;
		add(online.OnlineUiKit.makeGlassPanel(boxX, boxY, boxW, boxH, online.OnlineUiKit.BG_INSET, 12, online.OnlineUiKit.BORDER_SUBTLE, 1.0, false, overlayCam));

		_lines = wrapLines(_details, Std.int(Math.max(46, Math.floor((boxW - 28) / 7.2))));
		_maxVisibleLines = Std.int(Math.max(8, Math.floor((boxH - 22) / 16)));

		bodyTxt = MiuixUI.makeText(boxX + 14, boxY + 11, boxW - 28, '', 12, online.OnlineUiKit.TXT_PRIMARY, false, LEFT, overlayCam);
		add(bodyTxt);
		renderVisibleLines();

		statusTxt = MiuixUI.makeText(cx + 22, cy + cardH - 72, cardW - 44,
			_lines.length > _maxVisibleLines ? 'Scroll with Mouse Wheel or Up/Down arrows.' : '',
			11, online.OnlineUiKit.TXT_MUTED, false, LEFT, overlayCam);
		add(statusTxt);

		var btnY:Float = cy + cardH - 50;
		copyBtn = online.OnlineUiKit.styleMiuixPrimary(new MiuixButton(cx + 20, btnY, 220, 36, 'Copy Full Error', copyToClipboard,
			online.OnlineUiKit.ACCENT_BLUE, online.OnlineUiKit.ACCENT_BLUE_HOVER, FlxColor.WHITE, 11, 13, overlayCam), 11);
		add(copyBtn);

		var closeBtn = online.OnlineUiKit.styleMiuixSecondary(new MiuixButton(cx + cardW - 140, btnY, 120, 36, 'Close', closeModal,
			online.OnlineUiKit.BTN_SECONDARY, online.OnlineUiKit.ACCENT_RED, online.OnlineUiKit.TXT_PRIMARY, 11, 13, overlayCam), 11);
		add(closeBtn);
	}

	function wrapLines(raw:String, maxChars:Int):Array<String>
	{
		var out:Array<String> = [];
		var normalized = raw.replace('\r\n', '\n').replace('\r', '\n');
		for (line in normalized.split('\n'))
		{
			if (line.length <= maxChars)
			{
				out.push(line);
			}
			else
			{
				var pos = 0;
				while (pos < line.length)
				{
					var take = Std.int(Math.min(maxChars, line.length - pos));
					out.push(line.substr(pos, take));
					pos += take;
				}
			}
		}
		if (out.length == 0) out.push('(no details)');
		return out;
	}

	function renderVisibleLines()
	{
		if (bodyTxt == null) return;
		var maxScroll = Std.int(Math.max(0, _lines.length - _maxVisibleLines));
		if (_scrollIdx < 0) _scrollIdx = 0;
		if (_scrollIdx > maxScroll) _scrollIdx = maxScroll;
		var endIdx = Std.int(Math.min(_lines.length, _scrollIdx + _maxVisibleLines));
		var slice:Array<String> = [];
		for (i in _scrollIdx...endIdx) slice.push(_lines[i]);
		bodyTxt.text = slice.join('\n');
	}

	function copyToClipboard()
	{
		var fullReport = '=== ' + _title + ' ===\n' + _details;
		try
		{
			online.OnlineUiKit.copyTextToClipboard(fullReport);
			FlxG.sound.play(Paths.sound('confirmMenu'));
			if (copyBtn != null)
			{
				copyBtn.setText('Copied to Clipboard!');
				copyBtn.setColors(MiuixUI.COL_SUCCESS, 0xFF2DC06B, FlxColor.WHITE);
			}
			if (statusTxt != null)
			{
				statusTxt.text = 'Full diagnostic log copied to clipboard.';
				statusTxt.color = MiuixUI.COL_SUCCESS;
			}
			_copiedTimer = 2.5;
		}
		catch (e:Dynamic)
		{
			if (statusTxt != null)
			{
				statusTxt.text = 'Clipboard error: $e';
				statusTxt.color = MiuixUI.COL_ERROR_TXT;
			}
		}
	}

	function closeModal()
	{
		#if mobile
		if (touchPad != null) touchPad.deactivate();
		#end
		FlxG.sound.play(Paths.sound('cancelMenu'));
		var cb = _onClose;
		_onClose = null;
		close();
		if (cb != null) cb();
	}

	override function update(elapsed:Float)
	{
		super.update(elapsed);

		if (_copiedTimer > 0)
		{
			_copiedTimer -= elapsed;
			if (_copiedTimer <= 0 && copyBtn != null)
			{
				copyBtn.setText('Copy Full Error');
				copyBtn.setColors(MiuixUI.COL_PRIMARY, MiuixUI.COL_PRIMARY_HOVER, FlxColor.WHITE);
			}
		}

		if (FlxG.mouse.wheel != 0)
		{
			_scrollIdx -= FlxG.mouse.wheel * 2;
			renderVisibleLines();
		}
		else if (controls.UI_UP_P || FlxG.keys.justPressed.UP)
		{
			_scrollIdx--;
			renderVisibleLines();
		}
		else if (controls.UI_DOWN_P || FlxG.keys.justPressed.DOWN)
		{
			_scrollIdx++;
			renderVisibleLines();
		}

		if (controls.BACK || FlxG.keys.justPressed.ESCAPE #if android || FlxG.android.justReleased.BACK #end)
		{
			closeModal();
		}
		else if ((FlxG.keys.pressed.CONTROL && FlxG.keys.justPressed.C))
		{
			copyToClipboard();
		}
	}

	override function destroy()
	{
		#if mobile
		if (touchPad != null) touchPad.deactivate();
		#end
		super.destroy();
		if (overlayCam != null && FlxG.cameras.list.contains(overlayCam))
			FlxG.cameras.remove(overlayCam, true);
		overlayCam = null;
	}
}
