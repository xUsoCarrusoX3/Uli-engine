package online.mods;

import backend.ModImporter;
import backend.ui.MiuixUI;
import flixel.FlxG;
import openfl.Lib;
import openfl.display.Sprite;
import openfl.events.Event;
import openfl.events.MouseEvent;
import openfl.text.TextField;
import openfl.text.TextFormat;
import openfl.text.TextFormatAlign;
import online.mods.GameBananaClient.GBDownloadTask;

using StringTools;

/**
 * Lightweight MIUIX-styled floating download toast stack (inspired by Psych Online's DownloadAlert).
 * Runs above menus/lobbies, auto-hides during PlayState gameplay, and keeps background download callbacks alive.
 */
class GameBananaToastOverlay
{
	static var _root:Sprite = null;
	static var _listening:Bool = false;
	static var _lastUiHash:String = '';

	static inline final FINISHED_HOLD_SEC:Float = 4.5;
	static inline final ERROR_HOLD_SEC:Float = 7.0;
	static inline final MAX_VISIBLE:Int = 4;

	public static function ensureActive()
	{
		if (_listening) return;
		var st = Lib.current != null ? Lib.current.stage : null;
		if (st == null) return;
		_listening = true;
		st.addEventListener(Event.ENTER_FRAME, onEnterFrame);
	}

	static function stopIfIdle()
	{
		var hasAny = false;
		for (t in GameBananaClient.activeDownloads)
		{
			if (t != null && !t.dismissed)
			{
				hasAny = true;
				break;
			}
		}
		if (!hasAny)
		{
			clearLayer();
			if (_listening)
			{
				var st = Lib.current != null ? Lib.current.stage : null;
				if (st != null) st.removeEventListener(Event.ENTER_FRAME, onEnterFrame);
				_listening = false;
			}
		}
	}

	static function clearLayer()
	{
		if (_root != null)
		{
			if (_root.parent != null) _root.parent.removeChild(_root);
			_root = null;
		}
		_lastUiHash = '';
	}

	static function onEnterFrame(_:Event)
	{
		// Keep background HTTP & ModImporter callbacks running across ALL states (even after closing the browser/modal!)
		GameBananaClient.pollMainCallbacks();
		ModImporter.pollMainThreadCallbacks();

		var now = haxe.Timer.stamp();

		// ALT+1..9 quick cancel/dismiss (matching Psych Online)
		try
		{
			if (FlxG.keys != null && FlxG.keys.pressed.ALT)
			{
				var numKeys = [
					flixel.input.keyboard.FlxKey.ONE,
					flixel.input.keyboard.FlxKey.TWO,
					flixel.input.keyboard.FlxKey.THREE,
					flixel.input.keyboard.FlxKey.FOUR,
					flixel.input.keyboard.FlxKey.FIVE,
					flixel.input.keyboard.FlxKey.SIX,
					flixel.input.keyboard.FlxKey.SEVEN,
					flixel.input.keyboard.FlxKey.EIGHT,
					flixel.input.keyboard.FlxKey.NINE
				];
				for (i in 0...numKeys.length)
				{
					if (FlxG.keys.checkStatus(numKeys[i], flixel.input.FlxInput.FlxInputState.JUST_PRESSED))
					{
						var visibleList = getVisibleTasks();
						if (i < visibleList.length)
							visibleList[i].cancel();
					}
				}
			}
		}
		catch (_:Dynamic) {}

		// Auto-expire finished / error toasts
		var pruned = false;
		for (t in GameBananaClient.activeDownloads)
		{
			if (t == null || t.dismissed || !t.done) continue;
			var hold = t.ok ? FINISHED_HOLD_SEC : ERROR_HOLD_SEC;
			if (now - t.finishStamp >= hold)
			{
				t.dismissed = true;
				pruned = true;
			}
		}
		if (pruned)
		{
			var next:Array<GBDownloadTask> = [];
			for (t in GameBananaClient.activeDownloads)
				if (t != null && !t.dismissed) next.push(t);
			GameBananaClient.activeDownloads = next;
		}

		var visibleTasks = getVisibleTasks();
		if (visibleTasks.length == 0)
		{
			stopIfIdle();
			return;
		}

		// Auto-hide during active PlayState gameplay so nothing overlaps notes/HUD
		var inPlayState = (FlxG.state != null && Std.isOfType(FlxG.state, states.PlayState));
		if (inPlayState)
		{
			if (_root != null) _root.visible = false;
			return;
		}

		var st = Lib.current != null ? Lib.current.stage : null;
		if (st == null) return;

		var sw = Math.max(640.0, st.stageWidth);
		var sh = Math.max(360.0, st.stageHeight);
		var uiScale = Math.max(0.72, Math.min(1.5, Math.min(sw / 1280.0, sh / 720.0)));

		var hashBuf = new StringBuf();
		hashBuf.add(Std.int(sw)); hashBuf.add('x'); hashBuf.add(Std.int(sh));
		hashBuf.add(MiuixUI.isDarkMode ? 'D' : 'L');
		for (t in visibleTasks)
		{
			hashBuf.add('|');
			hashBuf.add(t.id); hashBuf.add(':');
			hashBuf.add(t.phase); hashBuf.add(':');
			hashBuf.add(Std.int(t.progress * 200)); hashBuf.add(':');
			hashBuf.add(Std.int(t.got / 65536)); hashBuf.add(':');
			hashBuf.add(t.done ? '1' : '0');
			hashBuf.add(t.ok ? 'O' : 'X');
		}
		var hash = hashBuf.toString();
		if (hash == _lastUiHash && _root != null)
		{
			_root.visible = true;
			return;
		}
		_lastUiHash = hash;

		if (_root != null && _root.parent != null)
			_root.parent.removeChild(_root);
		_root = new Sprite();
		st.addChild(_root);

		var cardW = 352.0 * uiScale;
		var cardH = 62.0 * uiScale;
		var gap = 8.0 * uiScale;
		var rightMargin = 16.0 * uiScale;
		var y:Float = 68.0 * uiScale;

		var isDark = MiuixUI.isDarkMode;
		var bgCol = isDark ? 0x18181B : 0xFFFFFF;
		var rimCol = isDark ? 0x383846 : 0xD4D4DC;
		var txtCol = isDark ? 0xF2F2F2 : 0x101014;
		var subCol = isDark ? 0xA0A0AA : 0x60606A;
		var trackCol = isDark ? 0x2C2C34 : 0xE6E6EC;

		var limit = visibleTasks.length > MAX_VISIBLE ? MAX_VISIBLE : visibleTasks.length;
		for (idx in 0...limit)
		{
			var task = visibleTasks[idx];
			var card = new Sprite();
			card.x = sw - cardW - rightMargin;
			card.y = y;

			var accent = 0x277AF7;
			if (task.done)
				accent = task.ok ? 0x23A55A : 0xF12522;
			else if (task.phase.startsWith('Inspecting') || task.phase.startsWith('Installing'))
				accent = 0xF0B232;

			var g = card.graphics;
			g.beginFill(bgCol, isDark ? 0.94 : 0.97);
			g.lineStyle(Math.max(1.0, 1.0 * uiScale), task.done && task.ok ? 0x23A55A : rimCol, 1.0);
			g.drawRoundRect(0, 0, cardW, cardH, 10.0 * uiScale, 10.0 * uiScale);
			g.endFill();

			// Filename / title
			var titleStr = task.fileName;
			if (titleStr.length > 34) titleStr = titleStr.substr(0, 32) + '..';
			var nameTf = new TextField();
			nameTf.selectable = false;
			nameTf.mouseEnabled = false;
			nameTf.width = cardW - 88.0 * uiScale;
			nameTf.height = 20.0 * uiScale;
			nameTf.x = 12.0 * uiScale;
			nameTf.y = 8.0 * uiScale;
			nameTf.defaultTextFormat = new TextFormat('_sans', Std.int(Math.round(12 * uiScale)), txtCol, true);
			nameTf.text = titleStr;
			card.addChild(nameTf);

			// Subtitle (percent + MB + speed + ETA)
			var subText = task.phase;
			if (!task.done && task.phase == 'Downloading...')
			{
				if (task.total > 0)
				{
					var pct = Math.round(task.progress * 100);
					subText = '${pct}%  ·  ${GameBananaClient.formatBytes(task.got)} / ${GameBananaClient.formatBytes(task.total)}';
				}
				else
				{
					subText = GameBananaClient.formatBytes(task.got);
				}
				if (task.speedBps > 1024)
					subText += '  ·  ${GameBananaClient.formatBytes(task.speedBps)}/s';
				var eta = GameBananaClient.formatEta(task.etaSec);
				if (eta.length > 0)
					subText += '  ·  $eta';
			}
			var subTf = new TextField();
			subTf.selectable = false;
			subTf.mouseEnabled = false;
			subTf.width = cardW - 86.0 * uiScale;
			subTf.height = 18.0 * uiScale;
			subTf.x = 12.0 * uiScale;
			subTf.y = 26.0 * uiScale;
			subTf.defaultTextFormat = new TextFormat('_sans', Std.int(Math.round(10 * uiScale)), task.done ? accent : subCol, task.done);
			subTf.text = subText;
			card.addChild(subTf);

			// Slim rounded progress bar
			var barX = 12.0 * uiScale;
			var barY = cardH - 11.0 * uiScale;
			var barW = cardW - 24.0 * uiScale;
			var barH = 4.5 * uiScale;
			g.lineStyle();
			g.beginFill(trackCol, 1.0);
			g.drawRoundRect(barX, barY, barW, barH, barH, barH);
			g.endFill();

			var frac = task.done ? 1.0 : Math.max(0.03, Math.min(1.0, task.progress));
			g.beginFill(accent, 1.0);
			g.drawRoundRect(barX, barY, barW * frac, barH, barH, barH);
			g.endFill();

			// Right-side compact ALT+N / X button (clickable to cancel or dismiss)
			var btnW = 58.0 * uiScale;
			var btnH = 22.0 * uiScale;
			var btn = new Sprite();
			btn.x = cardW - btnW - 10.0 * uiScale;
			btn.y = 10.0 * uiScale;
			btn.buttonMode = true;
			btn.graphics.beginFill(isDark ? 0x2C2C36 : 0xECECF2, 1.0);
			btn.graphics.lineStyle(1, rimCol, 1.0);
			btn.graphics.drawRoundRect(0, 0, btnW, btnH, 5.0 * uiScale, 5.0 * uiScale);
			btn.graphics.endFill();
			var btnTf = new TextField();
			btnTf.selectable = false;
			btnTf.mouseEnabled = false;
			btnTf.width = btnW;
			btnTf.height = btnH;
			btnTf.y = 2.0 * uiScale;
			var bFmt = new TextFormat('_sans', Std.int(Math.round(9 * uiScale)), subCol, true);
			bFmt.align = TextFormatAlign.CENTER;
			btnTf.defaultTextFormat = bFmt;
			btnTf.text = task.done ? 'Close' : 'ALT+${idx + 1}';
			btn.addChild(btnTf);
			var capTask = task;
			btn.addEventListener(MouseEvent.CLICK, function(_:MouseEvent) {
				capTask.cancel();
				_lastUiHash = '';
			});
			card.addChild(btn);

			_root.addChild(card);
			y += cardH + gap;
		}
	}

	static function getVisibleTasks():Array<GBDownloadTask>
	{
		var out:Array<GBDownloadTask> = [];
		for (t in GameBananaClient.activeDownloads)
			if (t != null && !t.dismissed) out.push(t);
		return out;
	}
}
