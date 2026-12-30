package online;

import backend.ClientPrefs;
import backend.MusicBeatSubstate;
import backend.Paths;
import backend.ui.MiuixUI;
import backend.ui.MiuixUI.MiuixButton;
import backend.ui.PsychUIInputText;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.group.FlxGroup;
import online.OnlineGlobalBanner;
import online.OnlineUiKit;

using StringTools;

typedef OnlineUiCfgItem =
{
	var id:String;
	var label:String;
	@:optional var desc:String;
	@:optional var toggleLabel:String;
	var kind:String;
	var val:Bool;
}

typedef OnlineUiSlot =
{
	var id:String;
	var label:String;
	@:optional var btnLabel:String;
}

typedef OnlineUiRowAction =
{
	var id:String;
	var label:String;
	@:optional var confirmTitle:String;
	@:optional var confirmBody:String;
	@:optional var confirmLabel:String;
	@:optional var pendingNotice:String;
}

@:access(online.OnlineManager)
class OnlineServerExt
{
	static var _p2pAutoReportSent:Map<String, Bool> = new Map();
	static var _p2pAutoReportCount:Int = 0;
	static var _engineAutoReportSent:Map<String, Bool> = new Map();
	static var _engineAutoReportCount:Int = 0;

	public static var srvCfg(default, null):Array<OnlineUiCfgItem> = [];
	public static var srvSlot(default, null):Null<OnlineUiSlot> = null;
	public static var srvRowAction(default, null):Null<OnlineUiRowAction> = null;
	public static var srvViewData(default, null):Dynamic = null;
	public static var onUiSyncUpdated:Void->Void = null;
	public static var onUiViewUpdated:Dynamic->Void = null;

	public static function computeClientSig(ver:String, commitShort:String, srcHash:String, plat:String):String
	{
		var salt:String = backend.BuildInfoMacro.getBuildSigSalt();
		if (salt.length == 0) return '';
		return haxe.crypto.Sha256.encode('$ver:$commitShort:$srcHash:$plat:$salt').toLowerCase();
	}

	public static inline function hasRoomRowExtra():Bool
	{
		return OnlineManager.connected && !OnlineManager.isLanMode && OnlineManager.isLoggedIn() && srvRowAction != null && srvRowAction.id != null;
	}

	public static function resetSession(notify:Bool = false)
	{
		srvCfg = [];
		srvSlot = null;
		srvRowAction = null;
		srvViewData = null;
		if (notify && onUiSyncUpdated != null) onUiSyncUpdated();
	}

	public static function sendUiCfg(id:String, val:Bool)
	{
		if (OnlineManager.connected && !OnlineManager.isLanMode && id != null && id.length > 0)
			OnlineManager.sendJson({t: 'uiSet', id: id, val: val});
	}

	public static function requestUiView(tab:String = '', query:String = '')
	{
		if (OnlineManager.connected && !OnlineManager.isLanMode)
			OnlineManager.sendJson({t: 'uiView', tab: tab != null ? tab : '', q: query != null ? query : ''});
	}

	public static function sendUiAct(act:String, ref:String = '', input:String = '', tab:String = '', query:String = '')
	{
		if (OnlineManager.connected && !OnlineManager.isLanMode)
			OnlineManager.sendJson({t: 'uiAct', act: act, ref: ref, input: input, tab: tab, q: query});
	}

	public static function handleServerMessage(t:String, msg:Dynamic):Bool
	{
		switch (t)
		{
			case 'uiSync':
				srvCfg = [];
				if (Std.isOfType(msg.cfg, Array))
				{
					for (rawC in (cast msg.cfg : Array<Dynamic>))
					{
						if (rawC != null && rawC.id != null)
							srvCfg.push(cast rawC);
					}
				}
				srvSlot = (msg.slot != null && msg.slot.id != null) ? cast msg.slot : null;
				srvRowAction = (msg.rowAction != null && msg.rowAction.id != null) ? cast msg.rowAction : null;
				if (onUiSyncUpdated != null) onUiSyncUpdated();
				return true;

			case 'uiData':
				srvViewData = msg;
				if (onUiViewUpdated != null) onUiViewUpdated(msg);
				return true;

			case 'uiNotice':
				var resMsg:String = msg.message != null ? Std.string(msg.message) : '';
				if (resMsg.length > 0)
					OnlineGlobalBanner.show(resMsg, msg.ok != true);
				if (msg.ok == false && resMsg.length > 0 && OnlineManager.onErrorMessage != null)
					OnlineManager.onErrorMessage(resMsg);
				return true;

			default:
				return false;
		}
	}

	public static function setOnExtUpdated(cb:Void->Void):Void->Void
	{
		var prev = onUiSyncUpdated;
		onUiSyncUpdated = function()
		{
			if (prev != null) prev();
			if (cb != null) cb();
		};
		return prev;
	}

	public static function restoreOnExtUpdated(prev:Void->Void)
	{
		onUiSyncUpdated = prev;
	}

	public static function attachAuthHeaderControls(
		openSub:MusicBeatSubstate->Void,
		pauseUpdate:Void->Void,
		grp:FlxGroup,
		mx:Float,
		mw:Float,
		my:Float,
		cam:FlxCamera
	)
	{
		if (grp == null) return;
		var hasCfg:Bool = (srvCfg != null && srvCfg.length > 0);
		var hasSlot:Bool = (srvSlot != null && srvSlot.id != null);
		if (!hasCfg && !hasSlot) return;

		var pillRightX:Float = mx + mw - 70;
		var pillY:Float = my + 20;

		if (hasSlot)
		{
			var slotW = 84;
			var slotBtnLabel:String = (srvSlot.btnLabel != null && Std.string(srvSlot.btnLabel).trim().length > 0) ? Std.string(srvSlot.btnLabel) : srvSlot.label;
			pillRightX -= slotW;
			var hubBtn = new MiuixButton(pillRightX, pillY, slotW, 26, slotBtnLabel, function()
			{
				PsychUIInputText.focusOn = null;
				FlxG.sound.play(Paths.sound('confirmMenu'), 0.6);
				if (pauseUpdate != null) pauseUpdate();
				if (openSub != null) openSub(new online.substates.OnlineServerViewSubState());
			}, OnlineUiKit.BTN_SECONDARY, OnlineUiKit.BTN_SECONDARY_HOVER, OnlineUiKit.BTN_SECONDARY_TXT, 13, 11, cam);
			grp.add(hubBtn);
			pillRightX -= 8;
		}

		if (hasCfg)
		{
			var cfg = srvCfg[0];
			var isOn = (cfg.val == true);
			var baseLbl:String = (cfg.toggleLabel != null && Std.string(cfg.toggleLabel).trim().length > 0) ? Std.string(cfg.toggleLabel) : (cfg.label != null ? cfg.label : cfg.id);
			var lbl = baseLbl + ': ' + (isOn ? 'ON' : 'OFF');
			var togW = 116;
			pillRightX -= togW;
			var togBtn = new MiuixButton(pillRightX, pillY, togW, 26, lbl, function()
			{
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
				sendUiCfg(cfg.id, !isOn);
			}, isOn ? OnlineUiKit.ACCENT_GREEN_BG : OnlineUiKit.BTN_SECONDARY, isOn ? OnlineUiKit.ACCENT_GREEN : OnlineUiKit.BTN_SECONDARY_HOVER, isOn ? OnlineUiKit.ACCENT_GREEN_TXT : OnlineUiKit.TXT_PRIMARY, 13, 10, cam);
			grp.add(togBtn);
		}
	}

	public static function attachAccountSettingRows(
		grp:FlxGroup,
		mx:Float,
		mw:Float,
		curY:Float,
		innerW:Int,
		cam:FlxCamera
	):Float
	{
		if (grp == null || srvCfg == null || srvCfg.length == 0) return curY;
		for (item in srvCfg)
		{
			if (item == null || item.id == null) continue;
			var itemId:String = item.id;
			var curVal = (item.val == true);
			var itemLabel:String = item.label != null ? item.label : itemId;
			var itemDesc:String = item.desc != null ? item.desc.trim() : '';

			grp.add(OnlineUiKit.makeGlassPanel(mx + 28, curY, innerW, 60, OnlineUiKit.BG_INSET, 14, OnlineUiKit.BORDER_SUBTLE, 1.0, false, cam));
			if (itemDesc.length > 0)
			{
				grp.add(MiuixUI.makeText(mx + 42, curY + 10, innerW - 146, itemLabel, 14, OnlineUiKit.TXT_PRIMARY, true, LEFT, cam));
				grp.add(MiuixUI.makeText(mx + 42, curY + 32, innerW - 146, itemDesc, 10, OnlineUiKit.TXT_MUTED, false, LEFT, cam));
			}
			else
			{
				grp.add(MiuixUI.makeText(mx + 42, curY + 20, innerW - 146, itemLabel, 14, OnlineUiKit.TXT_PRIMARY, true, LEFT, cam));
			}

			var togBtn = new MiuixButton(mx + mw - 28 - 96, curY + 13, 82, 34, curVal ? 'ON' : 'OFF', function()
			{
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.6);
				sendUiCfg(itemId, !curVal);
			}, curVal ? OnlineUiKit.ACCENT_GREEN : OnlineUiKit.BTN_SECONDARY, curVal ? OnlineUiKit.ACCENT_GREEN_HOVER : OnlineUiKit.BTN_SECONDARY_HOVER, curVal ? 0xFFFFFFFF : OnlineUiKit.BTN_SECONDARY_TXT, 11, 12, cam);
			grp.add(togBtn);
			curY += 72;
		}
		return curY;
	}

	static function formatTemplate(tpl:String, roomId:String, roomTitle:String, hostName:String, playersLbl:String):String
	{
		if (tpl == null) return '';
		return tpl
			.replace('{room}', roomId != null ? roomId : '')
			.replace('{title}', roomTitle != null ? roomTitle : '')
			.replace('{host}', hostName != null ? hostName : '')
			.replace('{players}', playersLbl != null ? playersLbl : '');
	}

	public static function attachRoomListExtraButton(
		openSub:MusicBeatSubstate->Void,
		pauseUpdate:Void->Void,
		notify:String->Int->Void,
		hasOpenSub:Void->Bool,
		grp:FlxGroup,
		roomId:String,
		roomTitle:String,
		hostName:String,
		playersLbl:String,
		btnX:Float,
		ry:Float,
		btnW:Int,
		cam:FlxCamera
	)
	{
		if (grp == null || !hasRoomRowExtra() || roomId == null || roomId.length == 0) return;
		var ra = srvRowAction;
		var actId:String = ra.id;
		var btnLabel:String = (ra.label != null && Std.string(ra.label).trim().length > 0) ? Std.string(ra.label) : actId;
		var extraBtn = new MiuixButton(
			btnX, ry + 20, btnW, 42,
			btnLabel,
			function()
			{
				if (hasOpenSub != null && hasOpenSub()) return;
				PsychUIInputText.focusOn = null;
				if (pauseUpdate != null) pauseUpdate();
				FlxG.sound.play(Paths.sound('scrollMenu'), 0.55);
				var cTitle = formatTemplate(ra.confirmTitle != null ? ra.confirmTitle : btnLabel, roomId, roomTitle, hostName, playersLbl);
				var cBody = formatTemplate(ra.confirmBody != null ? ra.confirmBody : '[$roomId]', roomId, roomTitle, hostName, playersLbl);
				var cConfirm = formatTemplate(ra.confirmLabel != null ? ra.confirmLabel : btnLabel, roomId, roomTitle, hostName, playersLbl);
				var pendingMsg = formatTemplate(ra.pendingNotice != null ? ra.pendingNotice : '', roomId, roomTitle, hostName, playersLbl);
				if (openSub != null)
				{
					openSub(new online.substates.OnlineConfirmSubState(cTitle, cBody, cConfirm, function(ok:Bool)
					{
						if (ok)
						{
							sendUiAct(actId, roomId.trim().toUpperCase(), '', 'rooms', '');
							if (notify != null && pendingMsg.length > 0)
								notify(pendingMsg, OnlineUiKit.ACCENT_RED_TXT);
						}
					}));
				}
			},
			0x4CEF4444, 0x72EF4444, 0xFFFEE2E2, 13, 12, cam
		);
		extraBtn.setGameGraphics(
			OnlineUiKit.getPanelGraphic(btnW, 42, 0x4CEF4444, 13, 0x99F87171, 1.1, false),
			OnlineUiKit.getPanelGraphic(btnW, 42, 0x72EF4444, 13, 0xCCFCA5A5, 1.2, false),
			0xFFFFFFFF, false
		);
		grp.add(extraBtn);
	}

	public static function getExtraEditorLabel():String
	{
		if (srvSlot != null && srvSlot.label != null)
		{
			var lbl = Std.string(srvSlot.label);
			if (lbl.length > 0) return lbl;
		}
		return null;
	}

	public static function tryOpenExtraEditor(selectedLabel:String, openSub:MusicBeatSubstate->Void, pauseUpdate:Void->Void):Bool
	{
		var lbl = getExtraEditorLabel();
		if (lbl != null && selectedLabel == lbl)
		{
			FlxG.mouse.visible = true;
			if (pauseUpdate != null) pauseUpdate();
			if (openSub != null) openSub(new online.substates.OnlineServerViewSubState());
			return true;
		}
		return false;
	}

	public static function resolveAvatarPath(u:String, h:String, pending:Bool):String
	{
		if (pending)
			return '/api/avatar/' + StringTools.urlEncode(u) + '?pending=1&token=' + StringTools.urlEncode(ClientPrefs.data.onlineAuthToken != null ? ClientPrefs.data.onlineAuthToken : '') + '&v=' + StringTools.urlEncode(h);
		return '/api/avatar/' + StringTools.urlEncode(u) + '?v=' + StringTools.urlEncode(h);
	}

	public static function onNetMetric(ev:String, ?opts:Dynamic)
	{
		if (ev == null || ev.length == 0 || !OnlineManager.connected || OnlineManager.isLanMode) return;
		var plat:String = #if android 'Android' #elseif windows 'Windows' #elseif linux 'Linux' #elseif mac 'macOS' #else 'Other' #end;
		var payload:Dynamic = {
			t: 'netAudit',
			ev: ev,
			ver: states.MainMenuState.ulisegasVersion,
			plat: plat,
			room: OnlineManager.room != null ? OnlineManager.room.id : ''
		};
		if (opts != null)
		{
			if (opts.role != null) payload.role = Std.string(opts.role);
			if (opts.mod != null) payload.mod = Std.string(opts.mod);
			if (opts.song != null) payload.song = Std.string(opts.song);
			if (opts.room != null && Std.string(opts.room).length > 0) payload.room = Std.string(opts.room);
			if (opts.peer != null) payload.peer = Std.string(opts.peer);
			if (opts.mb != null) payload.mb = opts.mb;
			if (opts.sec != null) payload.sec = opts.sec;
			if (opts.kbps != null) payload.kbps = opts.kbps;
			if (opts.re != null) payload.re = Std.string(opts.re);
			if (opts.afterCloud == true) payload.afterCloud = true;
			if (opts.reason != null) payload.reason = Std.string(opts.reason);
			if (opts.diag != null) payload.diag = Std.string(opts.diag);
		}
		OnlineManager.sendJson(payload);
	}

	public static function onTransferDiag(kind:String, summary:String, details:String)
	{
		if (_p2pAutoReportCount >= 6) return;
		var cleanKind:String = (kind != null && kind.trim().length > 0) ? kind.trim().substr(0, 20) : 'p2p';
		var cleanSum:String = (summary != null) ? summary.trim().substr(0, 260) : '';
		var cleanDet:String = (details != null) ? details.trim().substr(0, 3600) : '';
		if (cleanSum.length < 4 && cleanDet.length < 4) return;

		var sig = '$cleanKind::${cleanSum.substr(0, 64)}';
		if (_p2pAutoReportSent.exists(sig)) return;
		_p2pAutoReportSent.set(sig, true);
		_p2pAutoReportCount++;

		var plat:String = #if android 'Android' #elseif windows 'Windows' #elseif linux 'Linux' #elseif mac 'macOS' #else 'Other' #end;
		var ver:String = states.MainMenuState.ulisegasVersion;
		if (OnlineManager.connected && !OnlineManager.isLanMode)
		{
			OnlineManager.sendJson({
				t: 'p2pAutoReport',
				kind: cleanKind,
				version: ver,
				platform: plat,
				summary: cleanSum,
				details: cleanDet
			});
			return;
		}
		#if sys
		var reporterStr:String = (OnlineManager.isLoggedIn() && OnlineManager.account != null) ? ('@' + OnlineManager.account.username) : ('~' + OnlineManager.getNickname());
		var httpPayload = haxe.Json.stringify({
			version: ver,
			platform: plat,
			reporter: reporterStr,
			kind: 'p2p_' + cleanKind,
			comment: '[AUTO P2P] ' + cleanSum,
			crashLog: cleanDet.length > 0 ? cleanDet : cleanSum
		});
		OnlineManager.postBugReportHttpAsync(0, httpPayload, '/api/auto-report', true);
		#end
	}

	public static function onEngineDiag(kind:String, summary:String, details:String)
	{
		#if debug
		return;
		#end
		if (_engineAutoReportCount >= 8) return;
		var cleanKind:String = (kind != null && kind.trim().length > 0) ? kind.trim().substr(0, 20) : 'engine';
		var cleanSum:String = (summary != null) ? summary.trim().substr(0, 260) : '';
		var cleanDet:String = (details != null) ? details.trim().substr(0, 4000) : '';
		if (cleanSum.length < 4 && cleanDet.length < 4) return;

		var sig = '$cleanKind::${cleanSum.substr(0, 80)}';
		if (_engineAutoReportSent.exists(sig)) return;
		_engineAutoReportSent.set(sig, true);
		_engineAutoReportCount++;

		var plat:String = #if android 'Android' #elseif windows 'Windows' #elseif linux 'Linux' #elseif mac 'macOS' #else 'Other' #end;
		var ver:String = states.MainMenuState.ulisegasVersion;
		if (OnlineManager.connected && !OnlineManager.isLanMode)
		{
			OnlineManager.sendJson({
				t: 'engineAutoReport',
				kind: cleanKind,
				version: ver,
				platform: plat,
				summary: cleanSum,
				details: cleanDet
			});
			return;
		}
		#if sys
		var reporterStr:String = (OnlineManager.isLoggedIn() && OnlineManager.account != null) ? ('@' + OnlineManager.account.username) : ('~' + OnlineManager.getNickname());
		var httpPayload = haxe.Json.stringify({
			version: ver,
			platform: plat,
			reporter: reporterStr,
			kind: 'auto_' + cleanKind,
			comment: '[AUTO ' + cleanKind.toUpperCase() + '] ' + cleanSum,
			crashLog: cleanDet.length > 0 ? cleanDet : cleanSum
		});
		OnlineManager.postBugReportHttpAsync(0, httpPayload, '/api/auto-report', true);
		#end
	}
}
