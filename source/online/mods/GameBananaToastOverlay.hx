package online.mods;

import backend.ClientPrefs;
import backend.ModImporter;
import backend.ui.MiuixUI;
import flixel.FlxG;
import openfl.Lib;
import openfl.display.Bitmap;
import openfl.display.Sprite;
import openfl.events.Event;
import openfl.events.MouseEvent;
import openfl.text.TextField;
import openfl.text.TextFormat;
import openfl.text.TextFormatAlign;
import online.OnlineUiKit;
import online.mods.GameBananaClient.GBDownloadTask;

using StringTools;

/**
 * Flicker-free translucent Miuix glass download notifications rendered via static Bitmaps
 * (never calls stage.draw() in ENTER_FRAME, preventing GL flicker and letterbox seams).
 * Forces FlxG.autoPause = false while downloads are active so background downloads never freeze.
 */
class GameBananaToastOverlay
{
	static var _root:Sprite = null;
	static var _listening:Bool = false;
	static var _lastUiHash:String = '';
	static var _forcedNoAutoPause:Bool = false;
	static var _cardRects:Array<{x:Float, y:Float, w:Float, h:Float, bx:Float, by:Float, bw:Float, bh:Float, task:GBDownloadTask}> = [];
	static var _absorbedDown:Bool = false;
	static var _absorbedClick:Bool = false;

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
		st.addEventListener(MouseEvent.MOUSE_DOWN, onStageMouseDownCapture, true, 1000);
		st.addEventListener(MouseEvent.MOUSE_UP, onStageMouseUpCapture, true, 1000);
		st.addEventListener(MouseEvent.CLICK, onStageClickCapture, true, 1000);
	}

	static function cancelTask(capTask:GBDownloadTask)
	{
		if (capTask == null) return;
		var req = GameBananaClient.pendingRarPrompt;
		if (req != null && req.task == capTask)
		{
			GameBananaClient.pendingRarPrompt = null;
			GameBananaClient.failDownloadTask(req.task, req.archivePath, 'cancelled');
		}
		else
			capTask.cancel();
		_lastUiHash = '';
	}

	public static function isPointerOverToast():Bool
	{
		if (_root == null || !_root.visible || _cardRects.length == 0) return false;
		var st = Lib.current != null ? Lib.current.stage : null;
		if (st == null) return false;
		var mx = st.mouseX;
		var my = st.mouseY;
		for (r in _cardRects)
			if (mx >= r.bx && mx <= r.bx + r.bw && my >= r.by && my <= r.by + r.bh)
				return true;
		return false;
	}

	static function onStageMouseDownCapture(e:MouseEvent)
	{
		_absorbedDown = false;
		_absorbedClick = false;
		if (_root == null || !_root.visible || _cardRects.length == 0) return;
		var mx = e.stageX;
		var my = e.stageY;
		// Only intercept clicks on the cancel button so UI behind the toast stays clickable.
		for (r in _cardRects)
		{
			if (mx >= r.bx && mx <= r.bx + r.bw && my >= r.by && my <= r.by + r.bh)
			{
				_absorbedDown = true;
				_absorbedClick = true;
				cancelTask(r.task);
				e.stopImmediatePropagation();
				e.stopPropagation();
				return;
			}
		}
	}

	static function mountOverlayRoot(st:openfl.display.Stage)
	{
		if (_root == null) return;
		// Keep below FlxG.game._inputContainer so FlxG.mouse.cursorContainer draws on top.
		if (FlxG.game != null)
		{
			@:privateAccess
			var inputCont = FlxG.game._inputContainer;
			var targetIdx:Int = (inputCont != null && FlxG.game.contains(inputCont))
				? FlxG.game.getChildIndex(inputCont)
				: FlxG.game.numChildren;
			if (_root.parent != FlxG.game)
			{
				if (_root.parent != null) _root.parent.removeChild(_root);
				FlxG.game.addChildAt(_root, targetIdx);
			}
			else
			{
				var curIdx = FlxG.game.getChildIndex(_root);
				if (inputCont != null && FlxG.game.contains(inputCont) && curIdx > targetIdx)
					FlxG.game.setChildIndex(_root, targetIdx);
			}
			return;
		}
		if (_root.parent != st)
		{
			if (_root.parent != null) _root.parent.removeChild(_root);
			st.addChild(_root);
		}
	}

	static function onStageMouseUpCapture(e:MouseEvent)
	{
		if (!_absorbedDown && !isPointerOverToast()) return;
		_absorbedDown = false;
		e.stopImmediatePropagation();
		e.stopPropagation();
	}

	static function onStageClickCapture(e:MouseEvent)
	{
		if (!_absorbedClick && !isPointerOverToast()) return;
		_absorbedClick = false;
		e.stopImmediatePropagation();
		e.stopPropagation();
	}

	static function syncAutoPause()
	{
		var hasActive = GameBananaClient.getActiveDownloadCount() > 0;
		if (hasActive)
		{
			if (FlxG.autoPause)
			{
				_forcedNoAutoPause = true;
				FlxG.autoPause = false;
			}
		}
		else if (_forcedNoAutoPause)
		{
			_forcedNoAutoPause = false;
			var inOnlineRoom = (online.OnlineManager.connected && online.OnlineManager.room != null);
			if (!inOnlineRoom && ClientPrefs.data != null)
				FlxG.autoPause = ClientPrefs.data.autoPause;
		}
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
			syncAutoPause();
			clearLayer();
			if (_listening)
			{
				var st = Lib.current != null ? Lib.current.stage : null;
				if (st != null)
				{
					st.removeEventListener(Event.ENTER_FRAME, onEnterFrame);
					st.removeEventListener(MouseEvent.MOUSE_DOWN, onStageMouseDownCapture, true);
					st.removeEventListener(MouseEvent.MOUSE_UP, onStageMouseUpCapture, true);
					st.removeEventListener(MouseEvent.CLICK, onStageClickCapture, true);
				}
				_listening = false;
			}
			_absorbedDown = false;
			_absorbedClick = false;
		}
	}

	static function disposeDisplayBitmaps(obj:openfl.display.DisplayObject)
	{
		if (obj == null) return;
		if (Std.isOfType(obj, Bitmap))
		{
			var b:Bitmap = cast obj;
			if (b.bitmapData != null)
			{
				try { b.bitmapData.dispose(); } catch (_:Dynamic) {}
				b.bitmapData = null;
			}
			return;
		}
		if (Std.isOfType(obj, openfl.display.DisplayObjectContainer))
		{
			var c:openfl.display.DisplayObjectContainer = cast obj;
			var i = c.numChildren - 1;
			while (i >= 0)
			{
				var ch = c.getChildAt(i);
				disposeDisplayBitmaps(ch);
				c.removeChildAt(i);
				i--;
			}
		}
	}

	static function clearLayer()
	{
		if (_root != null)
		{
			disposeDisplayBitmaps(_root);
			if (_root.parent != null) _root.parent.removeChild(_root);
			_root = null;
		}
		_lastUiHash = '';
		_cardRects = [];
	}

	static function onEnterFrame(_:Event)
	{
		GameBananaClient.pollMainCallbacks();
		ModImporter.pollMainThreadCallbacks();
		syncAutoPause();

		var now = haxe.Timer.stamp();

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

		// Auto-hide during PlayState gameplay
		var inPlayState = (FlxG.state != null && Std.isOfType(FlxG.state, states.PlayState));
		if (inPlayState)
		{
			if (_root != null) _root.visible = false;
			return;
		}

		// Show native Miuix confirmation popup when a .rar download needs 7zip-rar / unrar on Linux
		var rarReq = GameBananaClient.pendingRarPrompt;
		if (rarReq != null && !rarReq.shown && FlxG.state != null && FlxG.state.subState == null)
		{
			rarReq.shown = true;
			var spec = ModImporter.detectRarInstallCommand();
			var bodyTxt = spec != null
				? backend.Language.getPhrase('rar5_prompt_body', '.rar file needs {1} to extract. Install it now? (asks for password)', [spec.label])
				: backend.Language.getPhrase('rar5_prompt_body_manual', '.rar extraction needs 7zip-rar or unrar. Install one and retry.');
			FlxG.state.openSubState(new online.substates.OnlineConfirmSubState(
				backend.Language.getPhrase('rar5_prompt_title', 'Need RAR5 support'),
				bodyTxt,
				spec != null ? backend.Language.getPhrase('rar5_btn_install', 'Install') : backend.Language.getPhrase('rar5_btn_ok', 'OK'),
				function(accepted:Bool) {
					var req = GameBananaClient.pendingRarPrompt;
					GameBananaClient.pendingRarPrompt = null;
					if (req == null) return;
					if (!accepted || spec == null)
					{
						GameBananaClient.failDownloadTask(req.task, req.archivePath, backend.Language.getPhrase('rar5_err_missing', 'Missing RAR5 support (7zip-rar / unrar)'));
						return;
					}
					req.task.phase = backend.Language.getPhrase('rar5_status_installing', 'Installing RAR5 support...');
					ModImporter.installRarSupportAsync(function(ok:Bool, err:String) {
						if (ok)
							GameBananaClient.inspectAndInstallDownloadedArchive(req.task, req.archivePath);
						else
							GameBananaClient.failDownloadTask(req.task, req.archivePath, err.length > 0 ? err : backend.Language.getPhrase('rar5_err_failed', 'Could not install RAR5 support'));
					});
				},
				spec != null ? backend.Language.getPhrase('cancel_button', 'Cancel') : backend.Language.getPhrase('rar5_btn_close', 'Close'),
				false
			));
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
			mountOverlayRoot(st);
			return;
		}
		_lastUiHash = hash;

		if (_root != null)
		{
			disposeDisplayBitmaps(_root);
			if (_root.parent != null) _root.parent.removeChild(_root);
		}
		_root = new Sprite();
		_root.mouseEnabled = false;
		_root.mouseChildren = false;
		_cardRects = [];
		mountOverlayRoot(st);

		var cardW = Std.int(Math.round(416.0 * uiScale));
		var cardH = Std.int(Math.round(52.0 * uiScale));
		var gap = 8.0 * uiScale;
		// Anchor inside game viewport width (relative to _root parent so FlxG.game letterbox offset aligns cleanly)
		var viewScale = Math.min(sw / Math.max(1.0, FlxG.width), sh / Math.max(1.0, FlxG.height));
		var parentOffX:Float = (_root.parent != null && _root.parent == FlxG.game) ? FlxG.game.x : 0.0;
		var parentOffY:Float = (_root.parent != null && _root.parent == FlxG.game) ? FlxG.game.y : 0.0;
		var gameRightStage = (sw + FlxG.width * viewScale) * 0.5;
		var rightMargin = 16.0 * uiScale;
		var cardXStage = Math.max(8.0, gameRightStage - cardW - rightMargin);
		var cardX = cardXStage - parentOffX;
		var yStage:Float = 66.0 * uiScale;
		var y:Float = yStage - parentOffY;

		var isDark = MiuixUI.isDarkMode;
		var tintCol = isDark ? 0xCC131825 : 0xE6F8FAFC;
		var rimCol = isDark ? 0x42FFFFFF : 0x2A0F172A;
		var txtCol = isDark ? 0xF4F6FA : 0x0F172A;
		var subCol = isDark ? 0xAEB9CC : 0x475569;

		var limit = visibleTasks.length > MAX_VISIBLE ? MAX_VISIBLE : visibleTasks.length;
		for (idx in 0...limit)
		{
			var task = visibleTasks[idx];
			var card = new Sprite();
			card.x = cardX;
			card.y = y;

			var accent = 0xFF277AF7;
			var accentRgb = 0x277AF7;
			if (task.done)
			{
				accent = task.ok ? 0xFF22C55E : 0xFFEF4444;
				accentRgb = task.ok ? 0x22C55E : 0xEF4444;
			}
			else if (task.phase.startsWith('Inspecting') || task.phase.startsWith('Installing') || task.phase == backend.Language.getPhrase('rar5_status_installing', 'Installing RAR5 support...') || task.phase == backend.Language.getPhrase('rar5_status_missing', 'Missing RAR5 support') || task.phase.startsWith('Missing RAR5'))
			{
				accent = 0xFFF59E0B;
				accentRgb = 0xF59E0B;
			}

			// Concept B: Slim Glass Strip (Miuix frosted strip with icon badge, right pct, bottom edge bar)
			var rad = 14.0 * uiScale;
			var cardBorder = task.done ? (0x99000000 | accentRgb) : rimCol;
			var bgBmp = OnlineUiKit.buildFrostedCardBitmap(null, 0, 0, cardW, cardH, rad, tintCol, cardBorder, 1.15, isDark ? 0.14 : 0.24);
			var bgView = new Bitmap(bgBmp);
			bgView.smoothing = true;
			card.addChild(bgView);

			// Left circular icon badge (direct SDF pixel rasterization: immune to OpenFL Cairo stroke quirks)
			var badgeSize = Std.int(Math.max(24, Math.round(30 * uiScale)));
			var badgeX = 11.0 * uiScale;
			var badgeY = (cardH - badgeSize) * 0.5 - 1.5 * uiScale;
			var badgeBmp = new openfl.display.BitmapData(badgeSize, badgeSize, true, 0x00000000);
			var bc = badgeSize * 0.5;
			var ar:Float = (accentRgb >> 16) & 0xFF;
			var ag:Float = (accentRgb >> 8) & 0xFF;
			var ab:Float = accentRgb & 0xFF;
			var fillBaseA:Float = isDark ? 0.22 : 0.14;
			var ringOuter:Float = bc - 0.5;
			var ringThick:Float = Math.max(1.2, 1.5 * uiScale);
			var strokeHalf:Float = Math.max(0.85, 0.95 * (badgeSize / 20.0));
			inline function segDist(px:Float, py:Float, ax:Float, ay:Float, bx:Float, by:Float):Float {
				var vx = bx - ax;
				var vy = by - ay;
				var wx = px - ax;
				var wy = py - ay;
				var denom = vx * vx + vy * vy;
				var t = denom > 0.0001 ? Math.max(0.0, Math.min(1.0, (wx * vx + wy * vy) / denom)) : 0.0;
				var dx = px - (ax + vx * t);
				var dy = py - (ay + vy * t);
				return Math.sqrt(dx * dx + dy * dy);
			}
			var s = badgeSize / 20.0;
			badgeBmp.lock();
			for (py in 0...badgeSize)
			{
				for (px in 0...badgeSize)
				{
					var cxp = px + 0.5;
					var cyp = py + 0.5;
					var rDist = Math.sqrt((cxp - bc) * (cxp - bc) + (cyp - bc) * (cyp - bc));
					var bgCov = Math.max(0.0, Math.min(1.0, ringOuter - rDist + 0.5));
					var ringCov = Math.max(0.0, Math.min(1.0, ringThick * 0.5 - Math.abs(rDist - (ringOuter - ringThick * 0.5)) + 0.5));
					var dIcon:Float = 999.0;
					if (task.done && task.ok)
					{
						dIcon = Math.min(
							segDist(cxp, cyp, 6.2 * s, 10.4 * s, 8.9 * s, 13.0 * s),
							segDist(cxp, cyp, 8.9 * s, 13.0 * s, 14.0 * s, 7.2 * s)
						);
					}
					else if (task.done && !task.ok)
					{
						dIcon = Math.min(
							segDist(cxp, cyp, 7.2 * s, 7.2 * s, 12.8 * s, 12.8 * s),
							segDist(cxp, cyp, 12.8 * s, 7.2 * s, 7.2 * s, 12.8 * s)
						);
					}
					else
					{
						dIcon = Math.min(
							segDist(cxp, cyp, 10.0 * s, 5.2 * s, 10.0 * s, 11.8 * s),
							Math.min(
								segDist(cxp, cyp, 7.0 * s, 9.2 * s, 10.0 * s, 12.2 * s),
								Math.min(
									segDist(cxp, cyp, 10.0 * s, 12.2 * s, 13.0 * s, 9.2 * s),
									segDist(cxp, cyp, 6.0 * s, 14.2 * s, 14.0 * s, 14.2 * s)
								)
							)
						);
					}
					var iconCov = Math.max(0.0, Math.min(1.0, strokeHalf - dIcon + 0.5));
					var alpha = Math.max(bgCov * fillBaseA, Math.max(ringCov * 0.85, iconCov));
					if (alpha > 0.004)
					{
						var ai = Std.int(Math.min(255, Math.round(alpha * 255.0)));
						var col32 = (ai << 24) | (Std.int(ar) << 16) | (Std.int(ag) << 8) | Std.int(ab);
						badgeBmp.setPixel32(px, py, col32);
					}
				}
			}
			badgeBmp.unlock();
			var badgeView = new Bitmap(badgeBmp);
			badgeView.smoothing = true;
			badgeView.x = badgeX;
			badgeView.y = badgeY;
			card.addChild(badgeView);

			var textX = badgeX + badgeSize + 10.0 * uiScale;
			var btnSize = Std.int(Math.round(24.0 * uiScale));
			var btnX = cardW - btnSize - 11.0 * uiScale;
			var btnY = (cardH - btnSize) * 0.5 - 1.5 * uiScale;

			var pctStr = (!task.done && task.total > 0) ? (Math.round(task.progress * 100) + '%') : '';
			var pctW = (pctStr.length > 0) ? (44.0 * uiScale) : 0.0;
			var rightPad = cardW - btnX + (pctW > 0 ? (pctW + 6.0 * uiScale) : 8.0 * uiScale);

			var titleStr = task.fileName;
			if (titleStr.length > 34) titleStr = titleStr.substr(0, 32) + '..';
			var nameTf = new TextField();
			nameTf.selectable = false;
			nameTf.mouseEnabled = false;
			nameTf.width = Math.max(80.0, cardW - textX - rightPad);
			nameTf.height = 20.0 * uiScale;
			nameTf.x = textX;
			nameTf.y = 7.0 * uiScale;
			nameTf.defaultTextFormat = new TextFormat('_sans', Std.int(Math.round(12 * uiScale)), txtCol, true);
			nameTf.text = titleStr;
			card.addChild(nameTf);

			var subText = task.phase;
			if (!task.done && task.phase == 'Downloading...')
			{
				if (task.total > 0)
					subText = '${GameBananaClient.formatBytes(task.got)} / ${GameBananaClient.formatBytes(task.total)}';
				else
					subText = GameBananaClient.formatBytes(task.got);
				if (task.speedBps > 1024)
					subText += '  ·  ${GameBananaClient.formatBytes(task.speedBps)}/s';
				var eta = GameBananaClient.formatEta(task.etaSec);
				if (eta.length > 0)
					subText += '  ·  $eta';
			}
			var subTf = new TextField();
			subTf.selectable = false;
			subTf.mouseEnabled = false;
			subTf.width = Math.max(80.0, cardW - textX - rightPad);
			subTf.height = 17.0 * uiScale;
			subTf.x = textX;
			subTf.y = 26.0 * uiScale;
			subTf.defaultTextFormat = new TextFormat('_sans', Std.int(Math.round(10 * uiScale)), task.done ? accentRgb : subCol, task.done);
			subTf.text = subText;
			card.addChild(subTf);

			if (pctStr.length > 0)
			{
				var pctTf = new TextField();
				pctTf.selectable = false;
				pctTf.mouseEnabled = false;
				pctTf.width = pctW;
				pctTf.height = 20.0 * uiScale;
				pctTf.x = btnX - pctW - 6.0 * uiScale;
				pctTf.y = (cardH - 20.0 * uiScale) * 0.5 - 1.0 * uiScale;
				var pFmt = new TextFormat('_sans', Std.int(Math.round(12 * uiScale)), accentRgb, true);
				pFmt.align = TextFormatAlign.RIGHT;
				pctTf.defaultTextFormat = pFmt;
				pctTf.text = pctStr;
				card.addChild(pctTf);
			}

			// Slim glowing progress bar tucked cleanly along the bottom edge
			var barInset = 10.0 * uiScale;
			var barH = Std.int(Math.max(3, Math.round(3.5 * uiScale)));
			var barW = Std.int(cardW - barInset * 2);
			var barX = barInset;
			var barY = cardH - barH - 2.0 * uiScale;
			var trackView = new Bitmap(MiuixUI.makeRoundedBitmap(barW, barH, isDark ? 0x24FFFFFF : 0x180F172A, barH * 0.5, 0, 0));
			trackView.x = barX;
			trackView.y = barY;
			card.addChild(trackView);

			var frac = task.done ? 1.0 : Math.max(0.03, Math.min(1.0, task.progress));
			var fillW = Std.int(Math.max(barH, Math.round(barW * frac)));
			var fillView = new Bitmap(MiuixUI.makeRoundedBitmap(fillW, barH, accent, barH * 0.5, 0, 0));
			fillView.x = barX;
			fillView.y = barY;
			card.addChild(fillView);

			// Miuix circular glass X button (only this rect intercepts clicks in capture phase)
			var btn = new Sprite();
			btn.x = btnX;
			btn.y = btnY;
			btn.buttonMode = true;
			var btnBg = new Bitmap(MiuixUI.makeRoundedBitmap(btnSize, btnSize, isDark ? 0x26FFFFFF : 0x180F172A, btnSize * 0.5, rimCol, 1.0));
			btnBg.smoothing = true;
			btn.addChild(btnBg);
			var btnTf = new TextField();
			btnTf.selectable = false;
			btnTf.mouseEnabled = false;
			btnTf.width = btnSize;
			btnTf.height = btnSize;
			btnTf.y = 2.0 * uiScale;
			var bFmt = new TextFormat('_sans', Std.int(Math.round(12 * uiScale)), txtCol, true);
			bFmt.align = TextFormatAlign.CENTER;
			btnTf.defaultTextFormat = bFmt;
			btnTf.text = '×';
			btn.addChild(btnTf);
			card.addChild(btn);

			// Generous hit padding around the circular X button (stored in stage coordinates)
			var pad = 6.0 * uiScale;
			_cardRects.push({
				x: cardXStage,
				y: yStage,
				w: cardW,
				h: cardH,
				bx: cardXStage + btnX - pad,
				by: yStage + btnY - pad,
				bw: btnSize + pad * 2,
				bh: btnSize + pad * 2,
				task: task
			});

			_root.addChild(card);
			y += cardH + gap;
			yStage += cardH + gap;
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
