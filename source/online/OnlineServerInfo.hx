package online;

import haxe.Json;
import haxe.crypto.Md5;
import online.competitive.CompetitiveClient;
#if sys
import sys.FileSystem;
import sys.io.File;
import sys.thread.Thread;
#end

using StringTools;

typedef ServerCustomButton =
{
	var id:String;
	var label:String;
	/** Whitelisted safe action: 'openUrl' | 'showToast' | 'sendPacket' | 'uiView' | 'postEndpoint' | 'installMod' */
	var action:String;
	@:optional var target:String;
	@:optional var sha256:String;
	@:optional var confirm:String;
	@:optional var danger:Bool;
	@:optional var payload:Dynamic;
}

typedef ServerModSource =
{
	var id:String;
	var label:String;
	var searchUrl:String;
	var replaceDefault:Bool;
	@:optional var kind:String;
	@:optional var unlockHash:String;
	@:optional var warning:String;
	@:optional var saveUrlContains:String;
}

typedef ServerLayoutButton =
{
	var btn:ServerCustomButton;
	var x:Float;
	var y:Float;
	var w:Int;
	var h:Int;
	var bgHex:String;
	var fgHex:String;
}

typedef ServerRoomLayout =
{
	var dockOffsetY:Float;
	var stageZoom:Null<Float>;
	var stageCenterX:Null<Float>;
	var stageFloorY:Null<Float>;
	var stageFloorScreenY:Null<Float>;
	var charScale:Float;
	var charOffsetX:Float;
	var charOffsetY:Float;
	var showNameplates:Bool;
	var showChatBubbles:Bool;
	var showStage:Bool;
	var showDock:Bool;
}

typedef ServerUiLayout =
{
	var showHub:Bool;
	var showLeaderboard:Bool;
	var room:Null<ServerRoomLayout>;
	var menuButtons:Array<ServerLayoutButton>;
	var roomButtons:Array<ServerLayoutButton>;
}

typedef ServerFormFieldAction =
{
	var label:String;
	var endpoint:String;
	@:optional var cooldownSec:Int;
	@:optional var sendFields:Array<String>;
}

typedef ServerFormField =
{
	var id:String;
	var label:String;
	@:optional var placeholder:String;
	@:optional var masked:Bool;
	@:optional var maxLength:Int;
	@:optional var required:Bool;
	@:optional var imageUrl:String;
	@:optional var imageHash:String;
	@:optional var action:ServerFormFieldAction;
}

typedef ServerAuthForm =
{
	var replaceDefault:Bool;
	var title:String;
	var subtitle:String;
	var switchLabel:String;
	var submitLabel:String;
	var submitEndpoint:String;
	var fields:Array<ServerFormField>;
}

typedef ServerNetPolicy =
{
	var pingSource:String;
	var transferPolicy:String;
	var dropRelayUrl:String;
	var allowedDropHosts:Array<String>;
	var dropMode:String;
	var dropPartMb:Int;
	var dropUploadConcurrency:Int;
	var dropStreamChunkKb:Int;
	var dropTimeoutSec:Int;
	var dropProgressMs:Int;
	var dropFallbackToStore:Bool;
	var dropCompress:Bool;
	var readyTimeoutMs:Int;
	var dropCacheReuse:Bool;
	var dropCacheTtlSec:Int;
	var dropDlWorkers:Int;
	var dropDlRetries:Int;
	var guestRetryLimit:Int;
	var guestRetryDelayMs:Int;
	var preferTempCache:Bool;
	var cacheMaxMb:Int;
	var dropCoalesce:Bool;
	var dropFullBundleRatio:Float;
	var dropSupersetMaxRatio:Float;
}

typedef ServerInfoData =
{
	var name:String;
	var description:String;
	var protocol:Int;
	var transports:Array<String>;
	var httpBaseUrl:String;
	var rulesUrl:String;
	var accentHex:String;
	var authForm:Null<ServerAuthForm>;
	var lobbySlot:Null<ServerCustomButton>;
	var modsSearchUrl:String;
	var modSources:Array<ServerModSource>;
	var allowedModHosts:Array<String>;
	var customButtons:Array<ServerCustomButton>;
	var uiLayout:Null<ServerUiLayout>;
	var netPolicy:Null<ServerNetPolicy>;
}

/**
 * Fetches generic server capabilities & declarative UI descriptors from
 * GET /api/server/info (fallback /api/server-info).
 * Contains zero hardcoded auth flows — any custom auth form or button is declared by the server
 * using whitelisted safe actions and relative /api/* endpoints.
 */
@:access(online.competitive.CompetitiveClient)
class OnlineServerInfo
{
	public static var current:ServerInfoData = null;
	public static var liveModSources:Array<ServerModSource> = null;
	public static var fetchedForUrl:String = '';
	public static var fetching:Bool = false;
	public static var onUpdated:Void->Void = null;

	public static function reset(notify:Bool = false):Void
	{
		current = null;
		liveModSources = null;
		fetchedForUrl = '';
		fetching = false;
		if (notify && onUpdated != null) onUpdated();
	}

	public static function supportsHttpPoll():Bool
	{
		return current != null && current.transports != null && current.transports.indexOf('http_poll') >= 0;
	}

	public static function supportsWebSocket():Bool
	{
		if (current == null || current.transports == null || current.transports.length == 0) return true;
		return current.transports.indexOf('websocket') >= 0;
	}

	public static function shouldShowHub():Bool
	{
		return current == null || current.uiLayout == null || current.uiLayout.showHub;
	}

	public static function shouldShowLeaderboard():Bool
	{
		return current == null || current.uiLayout == null || current.uiLayout.showLeaderboard;
	}

	public static function getRoomLayout():Null<ServerRoomLayout>
	{
		return (current != null && current.uiLayout != null) ? current.uiLayout.room : null;
	}

	public static function getMenuLayoutButtons():Array<ServerLayoutButton>
	{
		return (current != null && current.uiLayout != null && current.uiLayout.menuButtons != null) ? current.uiLayout.menuButtons : [];
	}

	public static function getRoomLayoutButtons():Array<ServerLayoutButton>
	{
		return (current != null && current.uiLayout != null && current.uiLayout.roomButtons != null) ? current.uiLayout.roomButtons : [];
	}

	public static function getModSources():Array<ServerModSource>
	{
		if (OnlineManager.isLanMode) return [];
		if (liveModSources != null && liveModSources.length > 0)
			return liveModSources;
		if (current == null) return [];
		if (current.modSources != null && current.modSources.length > 0)
			return current.modSources;
		if (current.modsSearchUrl != null && current.modsSearchUrl.length > 0)
			return [{id: 'server', label: 'Server', searchUrl: current.modsSearchUrl, replaceDefault: false, kind: 'json_api'}];
		return [];
	}

	public static function resolveModSourceUrl(rawUrl:String):String
	{
		if (rawUrl == null) return '';
		var t = rawUrl.trim();
		if (t.length == 0) return '';
		if (t.startsWith('/api/'))
		{
			var rel = sanitizeRelativeApiPath(t);
			if (rel.length == 0) return '';
			var base = OnlineManager.getConnectedHttpBaseUrl();
			if (base == null || base.length == 0) return '';
			while (base.endsWith('/')) base = base.substr(0, base.length - 1);
			return base + rel;
		}
		var parsed = online.mods.CustomModInstaller.parseHttpsUrl(t);
		return parsed != null ? parsed.cleanUrl : '';
	}

	static function clampFloat(raw:Dynamic, minVal:Float, maxVal:Float, fallback:Float):Float
	{
		if (raw == null) return fallback;
		var n = Std.parseFloat(Std.string(raw));
		if (Math.isNaN(n) || !Math.isFinite(n)) return fallback;
		if (n < minVal) return minVal;
		if (n > maxVal) return maxVal;
		return n;
	}

	static function clampOptFloat(raw:Dynamic, minVal:Float, maxVal:Float):Null<Float>
	{
		if (raw == null) return null;
		var n = Std.parseFloat(Std.string(raw));
		if (Math.isNaN(n) || !Math.isFinite(n)) return null;
		if (n < minVal) return minVal;
		if (n > maxVal) return maxVal;
		return n;
	}

	static function parseHexOpt(raw:Dynamic):String
	{
		if (raw == null) return '';
		var s = Std.string(raw).trim();
		return ~/^#[0-9a-fA-F]{6}$/.match(s) ? s : '';
	}

	static function parseLayoutButtons(raw:Dynamic):Array<ServerLayoutButton>
	{
		var out:Array<ServerLayoutButton> = [];
		if (raw == null || !Std.isOfType(raw, Array)) return out;
		for (rb in (cast raw : Array<Dynamic>))
		{
			if (out.length >= 12) break;
			var btn = parseCustomButton(rb);
			if (btn == null) continue;
			out.push({
				btn: btn,
				x: clampFloat(rb.x, 0.0, 1232.0, 24.0),
				y: clampFloat(rb.y, 0.0, 696.0, 640.0),
				w: Std.int(Math.round(clampFloat(rb.w, 48.0, 360.0, 140.0))),
				h: Std.int(Math.round(clampFloat(rb.h, 24.0, 96.0, 38.0))),
				bgHex: parseHexOpt(rb.bg),
				fgHex: parseHexOpt(rb.fg)
			});
		}
		return out;
	}

	static function parseUiLayout(raw:Dynamic):Null<ServerUiLayout>
	{
		if (raw == null) return null;
		var roomLayout:ServerRoomLayout = null;
		if (raw.room != null)
		{
			var rr:Dynamic = raw.room;
			roomLayout = {
				dockOffsetY: clampFloat(rr.dockOffsetY, -420.0, 220.0, 0.0),
				stageZoom: clampOptFloat(rr.stageZoom, 0.35, 2.2),
				stageCenterX: clampOptFloat(rr.stageCenterX, -1500.0, 3000.0),
				stageFloorY: clampOptFloat(rr.stageFloorY, -1000.0, 2000.0),
				stageFloorScreenY: clampOptFloat(rr.stageFloorScreenY, 120.0, 700.0),
				charScale: clampFloat(rr.charScale, 0.25, 2.5, 1.0),
				charOffsetX: clampFloat(rr.charOffsetX, -600.0, 600.0, 0.0),
				charOffsetY: clampFloat(rr.charOffsetY, -600.0, 600.0, 0.0),
				showNameplates: rr.showNameplates != false,
				showChatBubbles: rr.showChatBubbles != false,
				showStage: rr.showStage != false,
				showDock: rr.showDock != false
			};
		}
		return {
			showHub: raw.showHub != false,
			showLeaderboard: raw.showLeaderboard != false,
			room: roomLayout,
			menuButtons: parseLayoutButtons(raw.menuButtons),
			roomButtons: parseLayoutButtons(raw.roomButtons)
		};
	}

	public static function parseNetPolicy(raw:Dynamic):Null<ServerNetPolicy>
	{
		if (raw == null) return null;
		var psRaw = raw.pingSource != null ? Std.string(raw.pingSource).trim().toLowerCase() : 'control';
		var pingSource = (psRaw == 'edge' || psRaw == 'wt' || psRaw == 'webtransport') ? 'edge' : 'control';
		var tpRaw = raw.transferPolicy != null ? Std.string(raw.transferPolicy).trim().toLowerCase() : 'p2p_first';
		var transferPolicy = (tpRaw == 'edge_only' || tpRaw == 'relay_only') ? 'edge_only'
			: ((tpRaw == 'edge_first' || tpRaw == 'edge' || tpRaw == 'relay_first') ? 'edge_first' : 'p2p_first');
		var relayUrl = raw.dropRelayUrl != null ? sanitizeSafeUrl(Std.string(raw.dropRelayUrl)) : '';
		if (relayUrl.length > 0 && !relayUrl.toLowerCase().startsWith('https://')) relayUrl = '';
		var hosts:Array<String> = [];
		if (raw.allowedDropHosts != null && Std.isOfType(raw.allowedDropHosts, Array))
		{
			for (rh in (cast raw.allowedDropHosts : Array<Dynamic>))
			{
				if (hosts.length >= 12) break;
				if (rh == null) continue;
				var h = Std.string(rh).trim().toLowerCase();
				if (h.length >= 3 && h.length <= 128 && h.indexOf('.') >= 0 && !h.startsWith('.') && !h.endsWith('.')
					&& h != 'localhost' && !h.endsWith('.localhost') && !h.startsWith('127.') && !h.startsWith('10.')
					&& !h.startsWith('192.168.') && !h.startsWith('169.254.') && h != '0.0.0.0'
					&& ~/^[a-z0-9.-]+$/.match(h) && hosts.indexOf(h) < 0)
					hosts.push(h);
			}
		}
		var dmRaw = raw.dropMode != null ? Std.string(raw.dropMode).trim().toLowerCase() : 'store';
		var dropMode = (dmRaw == 'progressive' || dmRaw == 'stream' || dmRaw == 'pipe' || dmRaw == 'live') ? 'progressive'
			: ((dmRaw == 'auto') ? 'auto' : 'store');
		inline function clampInt(v:Dynamic, def:Int, lo:Int, hi:Int):Int
		{
			var n:Null<Int> = (v != null) ? Std.parseInt(Std.string(v)) : null;
			if (n == null) return def;
			if (n < lo) return lo;
			if (n > hi) return hi;
			return n;
		}
		var dropPartMb = clampInt(raw.dropPartMb, 10, 1, 16);
		var dropUploadConcurrency = clampInt(raw.dropUploadConcurrency, 3, 1, 4);
		var dropStreamChunkKb = clampInt(raw.dropStreamChunkKb, 128, 16, 512);
		var dropTimeoutSec = clampInt(raw.dropTimeoutSec, 120, 15, 300);
		var dropProgressMs = clampInt(raw.dropProgressMs, 120, 50, 1000);
		var dropFallbackToStore = (raw.dropFallbackToStore == null) ? true : (raw.dropFallbackToStore == true);
		var dropCompress = (raw.dropCompress == null) ? true : (raw.dropCompress == true);
		var readyTimeoutMs = clampInt(raw.readyTimeoutMs, 35000, 10000, 120000);
		var dropCacheReuse = (raw.dropCacheReuse == null) ? true : (raw.dropCacheReuse == true);
		var dropCacheTtlSec = clampInt(raw.dropCacheTtlSec, 1800, 0, 3600);
		var dropDlWorkers = clampInt(raw.dropDlWorkers, 3, 1, 8);
		var dropDlRetries = clampInt(raw.dropDlRetries, 4, 1, 6);
		var guestRetryLimit = clampInt(raw.guestRetryLimit, 3, 0, 5);
		var guestRetryDelayMs = clampInt(raw.guestRetryDelayMs, 500, 200, 10000);
		var preferTempCache = (raw.preferTempCache == null) ? true : (raw.preferTempCache == true);
		var cacheMaxMb = clampInt(raw.cacheMaxMb, 600, 100, 4096);
		var dropCoalesce = (raw.dropCoalesce == null) ? true : (raw.dropCoalesce == true);
		var dropFullBundleRatio = clampFloat(raw.dropFullBundleRatio, 0.0, 1.0, 0.60);
		var dropSupersetMaxRatio = clampFloat(raw.dropSupersetMaxRatio, 1.0, 20.0, 3.0);
		return {
			pingSource: pingSource,
			transferPolicy: transferPolicy,
			dropRelayUrl: relayUrl,
			allowedDropHosts: hosts,
			dropMode: dropMode,
			dropPartMb: dropPartMb,
			dropUploadConcurrency: dropUploadConcurrency,
			dropStreamChunkKb: dropStreamChunkKb,
			dropTimeoutSec: dropTimeoutSec,
			dropProgressMs: dropProgressMs,
			dropFallbackToStore: dropFallbackToStore,
			dropCompress: dropCompress,
			readyTimeoutMs: readyTimeoutMs,
			dropCacheReuse: dropCacheReuse,
			dropCacheTtlSec: dropCacheTtlSec,
			dropDlWorkers: dropDlWorkers,
			dropDlRetries: dropDlRetries,
			guestRetryLimit: guestRetryLimit,
			guestRetryDelayMs: guestRetryDelayMs,
			preferTempCache: preferTempCache,
			cacheMaxMb: cacheMaxMb,
			dropCoalesce: dropCoalesce,
			dropFullBundleRatio: dropFullBundleRatio,
			dropSupersetMaxRatio: dropSupersetMaxRatio
		};
	}

	static function sanitizeRelativeApiPath(raw:String):String
	{
		if (raw == null) return '';
		var s = raw.trim();
		if (s.length == 0 || s.length > 120) return '';
		if (!s.startsWith('/api/') || s.startsWith('//') || s.indexOf('..') >= 0 || s.indexOf('\\') >= 0) return '';
		if (s.indexOf('\r') >= 0 || s.indexOf('\n') >= 0 || s.indexOf(' ') >= 0) return '';
		return s;
	}

	static function sanitizeSafeUrl(raw:String):String
	{
		if (raw == null) return '';
		var s = raw.trim();
		if (s.length == 0 || s.length > 300) return '';
		var low = s.toLowerCase();
		if (low.startsWith('https://') || low.startsWith('http://localhost') || low.startsWith('http://127.0.0.1'))
			return s;
		return '';
	}

	static inline final MAX_SAFE_UI_ITEMS:Int = 256;

	public static function parseAccentColor(hex:String):Null<Int>
	{
		if (hex == null) return null;
		var s = hex.trim();
		if (!~/^#[0-9a-fA-F]{6}$/.match(s)) return null;
		var v = Std.parseInt('0xFF' + s.substr(1));
		return v;
	}

	static function parseAuthForm(raw:Dynamic):Null<ServerAuthForm>
	{
		if (raw == null || !Std.isOfType(raw.fields, Array)) return null;
		var submitEp = sanitizeRelativeApiPath(raw.submitEndpoint != null ? Std.string(raw.submitEndpoint) : '');
		if (submitEp.length == 0) return null;

		var fields:Array<ServerFormField> = [];
		for (rf in (cast raw.fields : Array<Dynamic>))
		{
			if (rf == null || rf.id == null || rf.label == null) continue;
			if (fields.length >= MAX_SAFE_UI_ITEMS) break;
			var id = Std.string(rf.id).trim().substr(0, 32);
			if (id.length == 0 || !~/^[A-Za-z0-9_]+$/.match(id)) continue;

			var act:ServerFormFieldAction = null;
			if (rf.action != null && rf.action.label != null && rf.action.endpoint != null)
			{
				var ep = sanitizeRelativeApiPath(Std.string(rf.action.endpoint));
				if (ep.length > 0)
				{
					var sendF:Array<String> = null;
					if (Std.isOfType(rf.action.sendFields, Array))
					{
						sendF = [];
						for (sf in (cast rf.action.sendFields : Array<Dynamic>))
						{
							var sfs = sf != null ? Std.string(sf).trim() : '';
							if (sfs.length > 0 && ~/^[A-Za-z0-9_]+$/.match(sfs)) sendF.push(sfs);
						}
					}
					var cd = rf.action.cooldownSec != null ? Std.int(rf.action.cooldownSec) : 0;
					if (cd < 0) cd = 0;
					if (cd > 120) cd = 120;
					act = {
						label: Std.string(rf.action.label).trim().substr(0, 20),
						endpoint: ep,
						cooldownSec: cd,
						sendFields: sendF
					};
				}
			}
			var ml = rf.maxLength != null ? Std.int(rf.maxLength) : 96;
			if (ml < 1 || ml > 256) ml = 96;
			fields.push({
				id: id,
				label: Std.string(rf.label).trim().substr(0, 36),
				placeholder: rf.placeholder != null ? Std.string(rf.placeholder).trim().substr(0, 48) : '',
				masked: rf.masked == true,
				maxLength: ml,
				required: rf.required != false,
				imageUrl: rf.imageUrl != null ? Std.string(rf.imageUrl).trim().substr(0, 240) : '',
				imageHash: rf.imageHash != null ? Std.string(rf.imageHash).trim().substr(0, 40) : '',
				action: act
			});
		}
		if (fields.length == 0) return null;

		return {
			replaceDefault: raw.replaceDefault == true,
			title: raw.title != null ? Std.string(raw.title).trim().substr(0, 40) : '',
			subtitle: raw.subtitle != null ? Std.string(raw.subtitle).trim().substr(0, 80) : '',
			switchLabel: raw.switchLabel != null ? Std.string(raw.switchLabel).trim().substr(0, 28) : 'Alternate Sign In',
			submitLabel: raw.submitLabel != null ? Std.string(raw.submitLabel).trim().substr(0, 28) : 'Continue',
			submitEndpoint: submitEp,
			fields: fields
		};
	}

	public static function parseCustomButton(rb:Dynamic):Null<ServerCustomButton>
	{
		if (rb == null || rb.id == null || rb.label == null || rb.action == null) return null;
		var act = Std.string(rb.action).trim();
		if (act != 'openUrl' && act != 'showToast' && act != 'sendPacket' && act != 'uiView' && act != 'postEndpoint' && act != 'installMod') return null;
		var tgt = rb.target != null ? Std.string(rb.target).trim() : '';
		var sha = '';
		if (act == 'openUrl')
		{
			tgt = sanitizeSafeUrl(tgt);
			if (tgt.length == 0) return null;
		}
		else if (act == 'postEndpoint')
		{
			tgt = sanitizeRelativeApiPath(tgt);
			if (tgt.length == 0) return null;
		}
		else if (act == 'installMod')
		{
			var parsed = online.mods.CustomModInstaller.parseHttpsUrl(tgt);
			if (parsed == null) return null;
			tgt = parsed.cleanUrl;
			var rawSha = rb.sha256 != null ? Std.string(rb.sha256).trim() : '';
			sha = online.mods.CustomModInstaller.validateSha256(rawSha);
			if (rawSha.length > 0 && sha.length == 0) return null;
		}
		var confirmTxt = '';
		if (rb.confirm != null)
			confirmTxt = Std.string(rb.confirm).trim().substr(0, 160);
		var isDanger = (rb.danger == true);
		var safePayload:Dynamic = null;
		if (rb.payload != null && Reflect.isObject(rb.payload) && !Std.isOfType(rb.payload, Array) && !Std.isOfType(rb.payload, String))
		{
			var outPl:Dynamic = {};
			var kept = 0;
			for (k in Reflect.fields(rb.payload))
			{
				if (kept >= 8) break;
				if (k == null || k.length == 0 || k.length > 32) continue;
				var v = Reflect.field(rb.payload, k);
				if (Std.isOfType(v, String))
					Reflect.setField(outPl, k, Std.string(v).substr(0, 128));
				else if (Std.isOfType(v, Bool) || Std.isOfType(v, Int) || Std.isOfType(v, Float))
					Reflect.setField(outPl, k, v);
				else
					continue;
				kept++;
			}
			if (kept > 0) safePayload = outPl;
		}
		return {
			id: Std.string(rb.id).trim().substr(0, 40),
			label: Std.string(rb.label).trim().substr(0, 28),
			action: act,
			target: tgt.substr(0, act == 'installMod' ? 500 : 240),
			sha256: sha,
			confirm: confirmTxt,
			danger: isDanger,
			payload: safePayload
		};
	}

	public static function parseModSources(raw:Dynamic):Array<ServerModSource>
	{
		var out:Array<ServerModSource> = [];
		if (raw == null || !Std.isOfType(raw, Array)) return out;
		for (item in (cast raw : Array<Dynamic>))
		{
			if (out.length >= 8) break;
			if (item == null || item.id == null || item.label == null) continue;
			var id = Std.string(item.id).trim().substr(0, 32);
			var label = Std.string(item.label).trim().substr(0, 24);
			var rawKind = item.kind != null ? Std.string(item.kind).trim().toLowerCase() : 'json_api';
			var isExt = (rawKind == 'external_site' || rawKind == 'external' || rawKind == 'browser');
			var kind = isExt ? 'external_site' : 'json_api';
			var rawUrl:Dynamic = item.searchUrl != null ? item.searchUrl : (item.siteUrl != null ? item.siteUrl : item.url);
			var sUrl = rawUrl != null ? Std.string(rawUrl).trim() : '';
			if (id.length == 0 || label.length == 0 || sUrl.length == 0) continue;
			if (isExt)
			{
				sUrl = online.mods.GameBananaClient.sanitizeExternalMirrorUrl(sUrl);
				if (sUrl.length == 0 || sUrl.length > 300) continue;
			}
			else if (sUrl.startsWith('/api/'))
			{
				sUrl = sanitizeRelativeApiPath(sUrl);
				if (sUrl.length == 0) continue;
			}
			else
			{
				var parsed = online.mods.CustomModInstaller.parseHttpsUrl(sUrl);
				if (parsed == null) continue;
				sUrl = parsed.cleanUrl;
			}
			var unlockHash = '';
			if (item.unlockHash != null)
			{
				var h = Std.string(item.unlockHash).trim().toLowerCase();
				if (~/^[0-9a-f]{64}$/.match(h)) unlockHash = h;
			}
			var warning = item.warning != null ? Std.string(item.warning).trim().substr(0, 240) : '';
			var saveUrlContains = '';
			if (item.saveUrlContains != null)
			{
				var f = Std.string(item.saveUrlContains).trim();
				if (f.length > 0 && f.length <= 64 && f.indexOf(' ') < 0 && f.indexOf('\r') < 0 && f.indexOf('\n') < 0)
					saveUrlContains = f;
			}
			out.push({
				id: id,
				label: label,
				searchUrl: sUrl,
				replaceDefault: (!isExt && item.replaceDefault == true),
				kind: kind,
				unlockHash: unlockHash,
				warning: warning,
				saveUrlContains: saveUrlContains
			});
		}
		return out;
	}

	static function parseInfo(raw:Dynamic, fallbackBase:String):ServerInfoData
	{
		if (raw == null) return null;
		var transports:Array<String> = [];
		if (Std.isOfType(raw.transports, Array))
		{
			for (tr in (cast raw.transports : Array<Dynamic>))
			{
				var ts = Std.string(tr != null ? tr : '').trim().toLowerCase();
				if ((ts == 'websocket' || ts == 'http_poll' || ts == 'webtransport') && transports.indexOf(ts) < 0)
					transports.push(ts);
			}
		}
		if (transports.length == 0) transports.push('websocket');

		var buttons:Array<ServerCustomButton> = [];
		if (Std.isOfType(raw.customButtons, Array))
		{
			for (rb in (cast raw.customButtons : Array<Dynamic>))
			{
				if (buttons.length >= MAX_SAFE_UI_ITEMS) break;
				var pb = parseCustomButton(rb);
				if (pb != null) buttons.push(pb);
			}
		}

		var accentHex:String = '';
		if (raw.theme != null && raw.theme.accent != null)
		{
			var ax = Std.string(raw.theme.accent).trim();
			if (~/^#[0-9a-fA-F]{6}$/.match(ax)) accentHex = ax;
		}
		var allowedModHosts:Array<String> = [];
		if (Std.isOfType(raw.allowedModHosts, Array))
		{
			for (rh in (cast raw.allowedModHosts : Array<Dynamic>))
			{
				if (allowedModHosts.length >= 64) break;
				var rule = online.mods.CustomModInstaller.normalizeHostRule(rh != null ? Std.string(rh) : '');
				if (rule.length > 0 && allowedModHosts.indexOf(rule) < 0)
					allowedModHosts.push(rule);
			}
		}
		return {
			name: raw.name != null ? Std.string(raw.name).trim().substr(0, 64) : '',
			description: raw.description != null ? Std.string(raw.description).trim().substr(0, 200) : '',
			protocol: raw.protocol != null ? Std.int(raw.protocol) : 1,
			transports: transports,
			httpBaseUrl: fallbackBase,
			rulesUrl: sanitizeSafeUrl(raw.rulesUrl != null ? Std.string(raw.rulesUrl) : ''),
			accentHex: accentHex,
			authForm: parseAuthForm(raw.authForm),
			lobbySlot: parseCustomButton(raw.lobbySlot),
			modsSearchUrl: {
				var msRaw = raw.modsSearchUrl != null ? Std.string(raw.modsSearchUrl).trim() : '';
				if (msRaw.startsWith('/api/')) sanitizeRelativeApiPath(msRaw)
				else {
					var mp = online.mods.CustomModInstaller.parseHttpsUrl(msRaw);
					mp != null ? mp.cleanUrl : '';
				}
			},
			modSources: parseModSources(raw.modSources),
			allowedModHosts: allowedModHosts,
			customButtons: buttons,
			uiLayout: parseUiLayout(raw.uiLayout),
			netPolicy: parseNetPolicy(raw.netPolicy)
		};
	}

	#if sys
	static function getDiskCachePath(cleanBaseUrl:String):String
	{
		var dir = mobile.StorageUtil.getModsCacheDirectory() + '.serverinfo';
		try
		{
			if (!FileSystem.exists(dir)) FileSystem.createDirectory(dir);
		}
		catch (_:Dynamic) {}
		return dir + '/' + Md5.encode(cleanBaseUrl.toLowerCase()) + '.json';
	}

	static function readDiskCache(cleanBaseUrl:String):{etag:String, rawJson:String}
	{
		try
		{
			var p = getDiskCachePath(cleanBaseUrl);
			if (!FileSystem.exists(p)) return null;
			var parsed:Dynamic = Json.parse(File.getContent(p));
			if (parsed != null && parsed.rawJson != null && Std.isOfType(parsed.rawJson, String))
			{
				return {
					etag: parsed.etag != null ? Std.string(parsed.etag).trim() : '',
					rawJson: cast parsed.rawJson
				};
			}
		}
		catch (_:Dynamic) {}
		return null;
	}

	static function writeDiskCache(cleanBaseUrl:String, etag:String, rawJson:String):Void
	{
		try
		{
			var p = getDiskCachePath(cleanBaseUrl);
			File.saveContent(p, Json.stringify({
				etag: etag != null ? etag.trim() : '',
				rawJson: rawJson != null ? rawJson : ''
			}));
		}
		catch (_:Dynamic) {}
	}
	#end

	public static function fetchAsync(baseUrl:String, ?onDone:ServerInfoData->Void):Void
	{
		var clean = baseUrl != null ? baseUrl.trim() : '';
		while (clean.endsWith('/')) clean = clean.substr(0, clean.length - 1);
		if (clean.length == 0)
		{
			if (onDone != null) onDone(null);
			return;
		}
		if (fetching && fetchedForUrl == clean) return;
		fetching = true;
		fetchedForUrl = clean;
		#if sys
		Thread.create(function() {
			var cached = readDiskCache(clean);
			var cachedEtag = (cached != null) ? cached.etag : '';
			var res = CompetitiveClient.httpRequestEx('GET', clean + '/api/server/info', null, 6.0, cachedEtag);
			if (res.status == 404)
				res = CompetitiveClient.httpRequestEx('GET', clean + '/api/server-info', null, 4.0, cachedEtag);
			var effectiveBody:String = '';
			var shouldWriteDisk:Bool = false;
			var newEtag:String = res.etag != null ? res.etag.trim() : '';
			if (res.status == 304 && cached != null && cached.rawJson.length > 0)
			{
				effectiveBody = cached.rawJson;
			}
			else if (res.error.length == 0 && res.status >= 200 && res.status < 300)
			{
				effectiveBody = res.body;
				if (cached == null || (newEtag.length > 0 && newEtag != cached.etag) || effectiveBody != cached.rawJson)
					shouldWriteDisk = true;
			}
			else if (res.status == 0 && cached != null && cached.rawJson.length > 0)
			{
				effectiveBody = cached.rawJson;
			}
			if (shouldWriteDisk && effectiveBody.length > 0)
			{
				var testParsed:Dynamic = try Json.parse(effectiveBody) catch (_:Dynamic) null;
				if (testParsed != null && testParsed.ok != false)
					writeDiskCache(clean, newEtag, effectiveBody);
			}
			CompetitiveClient.queueMain(function() {
				if (fetchedForUrl != clean) return;
				fetching = false;
				var info:ServerInfoData = null;
				if (effectiveBody.length > 0)
				{
					var parsed:Dynamic = try Json.parse(effectiveBody) catch (_:Dynamic) null;
					if (parsed != null && parsed.ok != false)
						info = parseInfo(parsed, clean);
				}
				current = info;
				if (onUpdated != null) onUpdated();
				if (onDone != null) onDone(info);
			});
		});
		#else
		fetching = false;
		if (onDone != null) onDone(null);
		#end
	}

	public static function postFormEndpointAsync(baseUrl:String, relPath:String, payloadObj:Dynamic, onDone:Bool->String->Dynamic->Void):Void
	{
		var safePath = sanitizeRelativeApiPath(relPath);
		if (safePath.length == 0)
		{
			if (onDone != null) onDone(false, 'Invalid endpoint', null);
			return;
		}
		#if sys
		var clean = baseUrl != null ? baseUrl.trim() : '';
		while (clean.endsWith('/')) clean = clean.substr(0, clean.length - 1);
		var body = Json.stringify(payloadObj != null ? payloadObj : {});
		Thread.create(function() {
			var res = CompetitiveClient.httpRequest('POST', clean + safePath, body, 12.0);
			CompetitiveClient.queueMain(function() {
				var parsed:Dynamic = try Json.parse(res.body) catch (_:Dynamic) null;
				if (res.error.length == 0 && res.status >= 200 && res.status < 300 && parsed != null && parsed.ok == true)
				{
					var msg = parsed.message != null ? Std.string(parsed.message) : '';
					if (onDone != null) onDone(true, msg, parsed);
				}
				else
				{
					var err = parsed != null && parsed.error != null ? Std.string(parsed.error) : (res.error.length > 0 ? res.error : ('HTTP ' + res.status));
					if (onDone != null) onDone(false, err, parsed);
				}
			});
		});
		#else
		if (onDone != null) onDone(false, 'Unsupported platform', null);
		#end
	}

	public static function executeButton(btn:ServerCustomButton, ?onToast:String->Void, ?formPayload:Dynamic, ?onPostDone:Bool->String->Dynamic->Void, ?openConfirm:flixel.FlxSubState->Void):Void
	{
		if (btn == null || btn.action == null) return;
		var runAction = function()
		{
			var tgt = btn.target != null ? btn.target.trim() : '';
			switch (btn.action)
			{
				case 'openUrl':
					var safe = sanitizeSafeUrl(tgt);
					if (safe.length > 0) flixel.FlxG.openURL(safe);
				case 'showToast':
					if (onToast != null && tgt.length > 0) onToast(tgt);
				case 'sendPacket':
					if (tgt.length > 0 && OnlineManager.connected && !OnlineManager.isLanMode)
						OnlineServerExt.sendUiAct(tgt, '', '', '', '');
				case 'uiView':
					if (OnlineManager.connected && !OnlineManager.isLanMode)
					{
						if (openConfirm != null)
							OnlineServerExt.openServerView(tgt, openConfirm);
						else
							OnlineServerExt.requestUiView(tgt, '');
					}
				case 'postEndpoint':
					var safePath = sanitizeRelativeApiPath(tgt);
					if (safePath.length > 0)
					{
						var merged:Dynamic = {};
						if (formPayload != null && Reflect.isObject(formPayload))
							for (k in Reflect.fields(formPayload)) Reflect.setField(merged, k, Reflect.field(formPayload, k));
						if (btn.payload != null && Reflect.isObject(btn.payload))
							for (k in Reflect.fields(btn.payload)) Reflect.setField(merged, k, Reflect.field(btn.payload, k));
						postFormEndpointAsync(OnlineManager.getConnectedHttpBaseUrl(), safePath, merged, onPostDone);
					}
				case 'installMod':
					online.mods.CustomModInstaller.promptAndInstall(openConfirm, tgt, btn.sha256, btn.label, onToast);
			}
		};
		var cf = (btn.confirm != null) ? btn.confirm.trim() : '';
		if (cf.length > 0 && btn.action != 'installMod' && openConfirm != null)
		{
			var isDestr = (btn.danger == true);
			openConfirm(new online.substates.OnlineConfirmSubState(
				btn.label,
				cf,
				isDestr ? 'Confirm' : 'Continue',
				function(ok:Bool) { if (ok) runAction(); },
				'Cancel',
				isDestr
			));
			return;
		}
		runAction();
	}
}
