package online.competitive;

import haxe.Json;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import online.OnlineManager;
#if sys
import sys.net.Host;
import sys.net.Socket as PlainSocket;
import sys.ssl.Socket as SslSocket;
import sys.thread.Mutex;
import sys.thread.Thread;
#end

using StringTools;

typedef CompetitiveScoreRow =
{
	var id:String;
	var chartHash:String;
	var song:String;
	var difficulty:String;
	var player:String;
	var score:Float;
	var accuracy:Float;
	var misses:Int;
	var sicks:Int;
	var goods:Int;
	var bads:Int;
	var shits:Int;
	var maxCombo:Int;
	var points:Float;
	var ranked:Bool;
	var playbackRate:Float;
	var keys:Int;
	var portkeys:String;
	var opponentMode:Bool;
	var modUrl:String;
	var audioHash:String;
	var verdict:String;
	var hasReplay:Bool;
	var submittedAt:Float;
}

typedef CompetitiveComment =
{
	var id:String;
	var targetType:String;
	var targetId:String;
	var author:String;
	var text:String;
	var at:Float;
	var createdAt:Float;
}

typedef PendingRankPopup =
{
	var gainedPoints:Float;
	var totalPoints:Float;
	var climbedRanks:Int;
	var ranked:Bool;
	var pointsEarnedChart:Float;
	var verdict:String;
	var scoreId:String;
	var chartHash:String;
	var song:String;
	var difficulty:String;
	var accuracy:Float;
	var sicks:Int;
	var goods:Int;
	var bads:Int;
	var shits:Int;
	var misses:Int;
	var maxCombo:Int;
	var score:Int;
	var submitting:Bool;
	var errorMsg:String;
	var updateRev:Int;
}

/**
 * Thread-safe HTTP client for Uli-Engine competitive API (/api/competitive/*).
 * Reuses OnlineManager's server base URL and account token (x-uli-token header).
 */
class CompetitiveClient
{
	public static var pendingPopup:PendingRankPopup = null;

	#if sys
	static var _cbMutex:Mutex = new Mutex();
	static var _pendingCallbacks:Array<Void->Void> = [];
	#end

	public static function queueMain(fn:Void->Void)
	{
		if (fn == null) return;
		#if sys
		_cbMutex.acquire();
		_pendingCallbacks.push(fn);
		_cbMutex.release();
		#else
		fn();
		#end
	}

	public static function pollMainCallbacks()
	{
		#if sys
		var batch:Array<Void->Void> = null;
		_cbMutex.acquire();
		if (_pendingCallbacks.length > 0)
		{
			batch = _pendingCallbacks.copy();
			_pendingCallbacks.resize(0);
		}
		_cbMutex.release();
		if (batch != null)
		{
			for (fn in batch)
				try { fn(); } catch (_:Dynamic) {}
		}
		#end
	}

	public static inline function areCommentsEnabled():Bool
	{
		return false;
	}

	public static function getBaseUrl():String
	{
		return OnlineManager.getConnectedHttpBaseUrl();
	}

	public static function getCurrentUsername():String
	{
		if (OnlineManager.account != null && OnlineManager.account.username != null && OnlineManager.account.username.trim().length > 0)
			return OnlineManager.account.username.trim();
		if (backend.ClientPrefs.data != null && backend.ClientPrefs.data.onlineNickname != null)
			return backend.ClientPrefs.data.onlineNickname.trim();
		return '';
	}

	public static function getAuthToken():String
	{
		var tok = OnlineManager.getSavedAuthToken();
		return tok != null ? tok.trim() : '';
	}

	#if sys
	static function parseUrl(url:String):{secure:Bool, host:String, port:Int, path:String}
	{
		var s = url.trim();
		var secure = false;
		var rest = '';
		if (s.startsWith('https://')) { secure = true; rest = s.substr(8); }
		else if (s.startsWith('http://')) { secure = false; rest = s.substr(7); }
		else return null;
		var sl = rest.indexOf('/');
		var hostPort = sl >= 0 ? rest.substr(0, sl) : rest;
		var path = sl >= 0 ? rest.substr(sl) : '/';
		if (hostPort.length == 0) return null;
		var ci = hostPort.indexOf(':');
		var host = ci >= 0 ? hostPort.substr(0, ci) : hostPort;
		var port = secure ? 443 : 80;
		if (ci >= 0)
		{
			var p = Std.parseInt(hostPort.substr(ci + 1));
			if (p != null && p > 0 && p <= 65535) port = p;
		}
		return {secure: secure, host: host, port: port, path: path};
	}

	static function httpRequest(method:String, url:String, ?bodyJson:String, timeoutSec:Float = 10.0):{status:Int, body:String, error:String}
	{
		var r = httpRequestEx(method, url, bodyJson, timeoutSec, '');
		return {status: r.status, body: r.body, error: r.error};
	}

	static function httpRequestEx(method:String, url:String, ?bodyJson:String, timeoutSec:Float = 10.0, ?ifNoneMatch:String = ''):{status:Int, body:String, error:String, etag:String}
	{
		var parsed = parseUrl(url);
		if (parsed == null) return {status: 0, body: '', error: 'Invalid URL', etag: ''};
		var sock:PlainSocket = null;
		try
		{
			if (parsed.secure)
			{
				var ssl = new SslSocket();
				ssl.verifyCert = false;
				ssl.setHostname(parsed.host);
				ssl.setTimeout(timeoutSec);
				ssl.setBlocking(true);
				ssl.connect(new Host(parsed.host), parsed.port);
				ssl.handshake();
				sock = ssl;
			}
			else
			{
				var plain = new PlainSocket();
				plain.setTimeout(timeoutSec);
				plain.setBlocking(true);
				plain.connect(new Host(parsed.host), parsed.port);
				sock = plain;
			}

			var token = getAuthToken();
			var plat = #if android 'Android' #elseif windows 'Windows' #elseif linux 'Linux' #elseif mac 'macOS' #else 'Desktop' #end;
			var ver = states.MainMenuState.ulisegasVersion;
			var commitShort = (backend.UpdateChecker.BUILD_GIT_HASH != null && backend.UpdateChecker.BUILD_GIT_HASH.length >= 7)
				? backend.UpdateChecker.BUILD_GIT_HASH.substr(0, 7).toLowerCase()
				: '';
			var srcHash = backend.UpdateChecker.ONLINE_INTEGRITY_HASH != null ? backend.UpdateChecker.ONLINE_INTEGRITY_HASH : '';
			var clientSig = online.OnlineServerExt.computeClientSig(ver, commitShort, srcHash, plat);
			var bodyBytes = bodyJson != null ? Bytes.ofString(bodyJson) : null;
			var inm = (ifNoneMatch != null) ? ifNoneMatch.trim() : '';
			var req = '$method ${parsed.path} HTTP/1.1\r\n'
				+ 'Host: ${parsed.host}\r\n'
				+ 'User-Agent: UliEngine/$ver\r\n'
				+ 'Accept: application/json\r\n'
				+ 'Accept-Encoding: identity\r\n'
				+ 'x-uli-version: $ver\r\n'
				+ 'x-uli-platform: $plat\r\n'
				+ (commitShort.length > 0 ? ('x-uli-commit: ' + commitShort + '\r\n') : '')
				+ (srcHash.length > 0 ? ('x-uli-hash: ' + srcHash + '\r\n') : '')
				+ (clientSig.length > 0 ? ('x-uli-sig: ' + clientSig + '\r\n') : '')
				+ (inm.length > 0 ? ('If-None-Match: ' + inm + '\r\n') : '')
				+ (token.length > 0 ? ('x-uli-token: ' + token + '\r\n') : '')
				+ (bodyBytes != null ? ('Content-Type: application/json\r\nContent-Length: ${bodyBytes.length}\r\n') : '')
				+ 'Connection: close\r\n\r\n';
			var headBytes = Bytes.ofString(req);
			sock.output.writeFullBytes(headBytes, 0, headBytes.length);
			if (bodyBytes != null) sock.output.writeFullBytes(bodyBytes, 0, bodyBytes.length);
			sock.output.flush();

			var raw = new BytesBuffer();
			var chunk = Bytes.alloc(16384);
			try
			{
				while (raw.length < 4 * 1024 * 1024)
				{
					var n = sock.input.readBytes(chunk, 0, chunk.length);
					if (n <= 0) break;
					raw.addBytes(chunk, 0, n);
				}
			}
			catch (_:haxe.io.Eof) {}
			try { sock.close(); } catch (_:Dynamic) {}

			var allBytes = raw.getBytes();
			var sep = findHeaderEndBytes(allBytes);
			if (sep < 0) return {status: 0, body: '', error: 'Malformed HTTP response', etag: ''};
			var head = allBytes.sub(0, sep).toString();
			var bodyBytesResp = allBytes.sub(sep + 4, allBytes.length - (sep + 4));
			var lines = head.split('\r\n');
			var parts = lines.length > 0 ? lines[0].split(' ') : [];
			var status = parts.length >= 2 ? Std.parseInt(parts[1]) : 0;
			if (status == null) status = 0;

			var respEtag:String = '';
			for (i in 1...lines.length)
			{
				var ln = lines[i];
				var colon = ln.indexOf(':');
				if (colon > 0 && ln.substr(0, colon).trim().toLowerCase() == 'etag')
				{
					respEtag = ln.substr(colon + 1).trim();
					break;
				}
			}

			if (status != 304 && head.toLowerCase().indexOf('transfer-encoding: chunked') >= 0)
				bodyBytesResp = decodeChunkedBytes(bodyBytesResp);

			var body = (status == 304) ? '' : bodyBytesResp.toString();
			return {status: status, body: body, error: '', etag: respEtag};
		}
		catch (e:Dynamic)
		{
			if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
			return {status: 0, body: '', error: Std.string(e), etag: ''};
		}
	}

	static function findHeaderEndBytes(data:Bytes):Int
	{
		if (data == null || data.length < 4) return -1;
		for (i in 0...(data.length - 3))
		{
			if (data.get(i) == 13 && data.get(i + 1) == 10 && data.get(i + 2) == 13 && data.get(i + 3) == 10)
				return i;
		}
		return -1;
	}

	static function decodeChunkedBytes(raw:Bytes):Bytes
	{
		if (raw == null || raw.length == 0) return Bytes.alloc(0);
		var out = new BytesBuffer();
		var pos = 0;
		var total = raw.length;
		while (pos < total)
		{
			var eol = -1;
			for (i in pos...(total - 1))
			{
				if (raw.get(i) == 13 && raw.get(i + 1) == 10)
				{
					eol = i;
					break;
				}
			}
			if (eol < 0) break;
			var lenLine = raw.sub(pos, eol - pos).toString().trim();
			var semi = lenLine.indexOf(';');
			if (semi >= 0) lenLine = lenLine.substr(0, semi).trim();
			var len = Std.parseInt('0x' + lenLine);
			if (len == null || len <= 0) break;
			var start = eol + 2;
			var avail = total - start;
			if (avail <= 0) break;
			var take = len <= avail ? len : avail;
			out.addBytes(raw, start, take);
			pos = start + len + 2;
		}
		return out.getBytes();
	}
	#end

	public static function submitReplayAsync(payloadJson:String, onDone:Dynamic->String->Void)
	{
		#if sys
		if (getAuthToken().length == 0)
		{
			if (onDone != null) onDone(null, 'Not logged in');
			return;
		}
		var url = getBaseUrl() + '/api/competitive/score/submit';
		Thread.create(function() {
			var res = httpRequest('POST', url, payloadJson, 15.0);
			queueMain(function() {
				if (res.error.length > 0) { if (onDone != null) onDone(null, res.error); return; }
				var parsed:Dynamic = try Json.parse(res.body) catch (_:Dynamic) null;
				if (res.status >= 200 && res.status < 300 && parsed != null && parsed.ok == true)
				{
					if (onDone != null) onDone(parsed, null);
				}
				else
				{
					var msg = parsed != null && parsed.error != null ? Std.string(parsed.error) : ('HTTP ' + res.status);
					if (onDone != null) onDone(parsed, msg);
				}
			});
		});
		#else
		if (onDone != null) onDone(null, 'Unsupported platform');
		#end
	}

	public static function indexModAsync(mirrorUrl:String, chartHashes:Array<String>, ?onDone:Bool->String->Void, ?modGroups:Array<Array<String>>)
	{
		#if sys
		var tok = getAuthToken();
		if (tok.length == 0 || mirrorUrl == null || mirrorUrl.trim().length == 0 || chartHashes == null || chartHashes.length == 0)
		{
			if (onDone != null) onDone(false, 'skipped');
			return;
		}
		var url = getBaseUrl() + '/api/competitive/mod-index';
		var payload:Dynamic = {modUrl: mirrorUrl.trim(), chartHashes: chartHashes};
		if (modGroups != null && modGroups.length > 0)
			Reflect.setField(payload, 'modGroups', modGroups);
		var body = Json.stringify(payload);
		Thread.create(function() {
			var res = httpRequest('POST', url, body, 10.0);
			queueMain(function() {
				if (res.error.length > 0) { if (onDone != null) onDone(false, res.error); return; }
				var parsed:Dynamic = try Json.parse(res.body) catch (_:Dynamic) null;
				if (res.status == 200 && parsed != null && parsed.ok == true)
					{ if (onDone != null) onDone(true, ''); }
				else
					{ if (onDone != null) onDone(false, (parsed != null && parsed.error != null) ? Std.string(parsed.error) : 'HTTP ${res.status}'); }
			});
		});
		#else
		if (onDone != null) onDone(false, 'Unsupported platform');
		#end
	}

	public static function matchModByHashesAsync(chartHashes:Array<String>, onDone:String->String->Void)
	{
		#if sys
		if (chartHashes == null || chartHashes.length == 0)
		{
			if (onDone != null) onDone('', '');
			return;
		}
		var url = getBaseUrl() + '/api/competitive/mod-match';
		var body = Json.stringify({chartHashes: chartHashes});
		Thread.create(function() {
			var res = httpRequest('POST', url, body, 10.0);
			queueMain(function() {
				if (res.error.length > 0) { if (onDone != null) onDone('', res.error); return; }
				var parsed:Dynamic = try Json.parse(res.body) catch (_:Dynamic) null;
				if (res.status == 200 && parsed != null && parsed.ok == true && parsed.matched == true && parsed.mirrorUrl != null)
				{
					var clean = online.mods.GameBananaClient.sanitizeMirrorUrl(Std.string(parsed.mirrorUrl));
					if (onDone != null) onDone(clean, '');
				}
				else
				{
					if (onDone != null) onDone('', '');
				}
			});
		});
		#else
		if (onDone != null) onDone('', 'Unsupported platform');
		#end
	}

	public static function resolveVerifiedModUrlAsync(chartHash:String, onDone:String->String->Void)
	{
		if (chartHash == null || chartHash.trim().length == 0)
		{
			if (onDone != null) onDone('', '');
			return;
		}
		fetchLeaderboardAsync(chartHash, 1, 0, function(res, err) {
			if (err != null || res == null || res.ranked != true || res.chart == null)
			{
				if (onDone != null) onDone('', '');
				return;
			}
			var mirrorRaw:String = res.chart.mirrorUrl != null ? Std.string(res.chart.mirrorUrl).trim() : '';
			var isVerified:Bool = (res.chart.verified == true);
			var isVerifiedGb:Bool = online.mods.GameBananaClient.extractModIdFromUrl(mirrorRaw) > 0;
			var isDrive:Bool = online.mods.GameBananaClient.isGoogleDriveUrl(mirrorRaw);
			var cleanUrl:String = '';
			if (isVerifiedGb)
				cleanUrl = online.mods.GameBananaClient.sanitizeModPageUrl(mirrorRaw);
			else if ((isVerified || isDrive) && mirrorRaw.length > 0)
				cleanUrl = online.mods.GameBananaClient.sanitizeMirrorUrl(mirrorRaw);
			if (cleanUrl.length == 0)
			{
				if (onDone != null) onDone('', '');
				return;
			}
			var srvAudio:String = res.chart.audioHash != null ? Std.string(res.chart.audioHash).trim() : '';
			if (onDone != null) onDone(cleanUrl, srvAudio);
		});
	}

	public static function fetchLeaderboardAsync(chartHash:String, page:Int, keysFilter:Int, onDone:Dynamic->String->Void, ?period:String = 'all', ?side:String = 'all', ?sort:String = 'fp')
	{
		#if sys
		var cleanPeriod = (period == 'week' || period == 'month') ? period : 'all';
		var cleanSide = (side == 'bf' || side == 'dad') ? side : 'all';
		var cleanSort = (sort == 'score' || sort == 'acc' || sort == 'recent') ? sort : 'fp';
		var url = getBaseUrl() + '/api/competitive/leaderboard?chartHash=' + StringTools.urlEncode(chartHash)
			+ '&page=$page&keys=$keysFilter&period=' + StringTools.urlEncode(cleanPeriod)
			+ '&side=' + StringTools.urlEncode(cleanSide)
			+ '&sort=' + StringTools.urlEncode(cleanSort);
		Thread.create(function() {
			var res = httpRequest('GET', url, null, 8.0);
			queueMain(function() {
				if (res.error.length > 0) { if (onDone != null) onDone(null, res.error); return; }
				var parsed:Dynamic = try Json.parse(res.body) catch (_:Dynamic) null;
				if (res.status == 200 && parsed != null && parsed.ok == true)
					{ if (onDone != null) onDone(parsed, null); }
				else if (res.status == 200 && parsed == null)
					{ if (onDone != null) onDone(null, 'Invalid JSON'); }
				else
					{ if (onDone != null) onDone(null, parsed != null && parsed.error != null ? Std.string(parsed.error) : 'HTTP ${res.status}'); }
			});
		});
		#else
		if (onDone != null) onDone(null, 'Unsupported platform');
		#end
	}

	public static function fetchReplayAsync(scoreId:String, onDone:Dynamic->String->Void)
	{
		#if sys
		var url = getBaseUrl() + '/api/competitive/replay/' + StringTools.urlEncode(scoreId);
		Thread.create(function() {
			var res = httpRequest('GET', url, null, 10.0);
			queueMain(function() {
				if (res.error.length > 0) { if (onDone != null) onDone(null, res.error); return; }
				var parsed:Dynamic = try Json.parse(res.body) catch (_:Dynamic) null;
				if (res.status == 200 && parsed != null && parsed.ok == true && parsed.replay != null)
					{ if (onDone != null) onDone(parsed.replay, null); }
				else
					{ if (onDone != null) onDone(null, parsed != null && parsed.error != null ? Std.string(parsed.error) : 'Replay unavailable'); }
			});
		});
		#else
		if (onDone != null) onDone(null, 'Unsupported platform');
		#end
	}

	public static function fetchCommentsPagedAsync(targetType:String, targetId:String, page:Int, onDone:Array<CompetitiveComment>->Int->String->Void)
	{
		#if sys
		var url = getBaseUrl() + '/api/competitive/comments?targetType=' + StringTools.urlEncode(targetType)
			+ '&targetId=' + StringTools.urlEncode(targetId) + '&page=$page';
		Thread.create(function() {
			var res = httpRequest('GET', url, null, 8.0);
			queueMain(function() {
				if (res.error.length > 0) { if (onDone != null) onDone(null, 0, res.error); return; }
				var parsed:Dynamic = try Json.parse(res.body) catch (_:Dynamic) null;
				if (res.status == 200 && parsed != null && parsed.ok == true && Std.isOfType(parsed.comments, Array))
				{
					var total:Int = parsed.total != null ? Std.int(parsed.total) : (cast parsed.comments : Array<Dynamic>).length;
					if (onDone != null) onDone(cast parsed.comments, total, null);
				}
				else
					{ if (onDone != null) onDone(null, 0, 'Could not load comments'); }
			});
		});
		#else
		if (onDone != null) onDone(null, 0, 'Unsupported platform');
		#end
	}

	public static function fetchCommentsAsync(targetType:String, targetId:String, page:Int, onDone:Array<CompetitiveComment>->String->Void)
	{
		fetchCommentsPagedAsync(targetType, targetId, page, function(list, _, err) {
			if (onDone != null) onDone(list, err);
		});
	}

	public static function postCommentAsync(targetType:String, targetId:String, text:String, onDone:CompetitiveComment->String->Void, ?atMs:Float = 0)
	{
		#if sys
		if (getAuthToken().length == 0) { if (onDone != null) onDone(null, 'Login required to comment'); return; }
		var url = getBaseUrl() + '/api/competitive/comments';
		var body = Json.stringify({targetType: targetType, targetId: targetId, text: text, at: atMs > 0 ? Math.round(atMs) : 0});
		Thread.create(function() {
			var res = httpRequest('POST', url, body, 8.0);
			queueMain(function() {
				if (res.error.length > 0) { if (onDone != null) onDone(null, res.error); return; }
				var parsed:Dynamic = try Json.parse(res.body) catch (_:Dynamic) null;
				if (res.status == 200 && parsed != null && parsed.ok == true && parsed.comment != null)
					{ if (onDone != null) onDone(parsed.comment, null); }
				else
					{ if (onDone != null) onDone(null, parsed != null && parsed.error != null ? Std.string(parsed.error) : 'Failed to post'); }
			});
		});
		#else
		if (onDone != null) onDone(null, 'Unsupported platform');
		#end
	}

	public static function deleteCommentAsync(commentId:String, onDone:Bool->String->Void)
	{
		#if sys
		var url = getBaseUrl() + '/api/competitive/comments/delete';
		var body = Json.stringify({commentId: commentId});
		Thread.create(function() {
			var res = httpRequest('POST', url, body, 8.0);
			queueMain(function() {
				if (res.status == 200) { if (onDone != null) onDone(true, null); }
				else { if (onDone != null) onDone(false, 'Failed to delete'); }
			});
		});
		#else
		if (onDone != null) onDone(false, 'Unsupported platform');
		#end
	}

	public static function formatOrdinalRank(n:Int):String
	{
		if (n <= 0) return '';
		var mod100 = n % 100;
		if (mod100 >= 11 && mod100 <= 13) return '${n}th';
		return switch (n % 10) {
			case 1: '${n}st';
			case 2: '${n}nd';
			case 3: '${n}rd';
			default: '${n}th';
		};
	}

	public static function fetchTopPlayersAsync(page:Int, category:String, onDone:Dynamic->String->Void)
	{
		#if sys
		var cat = (category != null && category.length > 0) ? category : 'all';
		var url = getBaseUrl() + '/api/competitive/top-players?page=$page&category=' + StringTools.urlEncode(cat);
		Thread.create(function() {
			var res = httpRequest('GET', url, null, 8.0);
			queueMain(function() {
				if (res.error.length > 0) { if (onDone != null) onDone(null, res.error); return; }
				var parsed:Dynamic = try Json.parse(res.body) catch (_:Dynamic) null;
				if (res.status == 200 && parsed != null && parsed.ok == true)
					{ if (onDone != null) onDone(parsed, null); }
				else if (res.status == 200 && parsed == null)
					{ if (onDone != null) onDone(null, 'Invalid JSON'); }
				else
					{ if (onDone != null) onDone(null, parsed != null && parsed.error != null ? Std.string(parsed.error) : 'HTTP ${res.status}'); }
			});
		});
		#else
		if (onDone != null) onDone(null, 'Unsupported platform');
		#end
	}

	public static function fetchHubOverviewAsync(onDone:Dynamic->String->Void)
	{
		#if sys
		var url = getBaseUrl() + '/api/hub/overview';
		Thread.create(function() {
			var res = httpRequest('GET', url, null, 10.0);
			queueMain(function() {
				if (res.error.length > 0) { if (onDone != null) onDone(null, res.error); return; }
				var parsed:Dynamic = try Json.parse(res.body) catch (_:Dynamic) null;
				if (res.status == 200 && parsed != null && parsed.ok == true)
					{ if (onDone != null) onDone(parsed, null); }
				else if (res.status == 200 && parsed == null)
					{ if (onDone != null) onDone(null, 'Invalid JSON'); }
				else
					{ if (onDone != null) onDone(null, parsed != null && parsed.error != null ? Std.string(parsed.error) : 'HTTP ${res.status}'); }
			});
		});
		#else
		if (onDone != null) onDone(null, 'Unsupported platform');
		#end
	}

	public static function fetchHubPlayerAsync(username:String, page:Int, sort:String, period:String, keysFilter:Int, onDone:Dynamic->String->Void)
	{
		#if sys
		var cleanUser = (username != null ? username.trim() : '');
		if (cleanUser.startsWith('@')) cleanUser = cleanUser.substr(1);
		var cleanSort = (sort == 'score' || sort == 'acc' || sort == 'recent') ? sort : 'fp';
		var cleanPeriod = (period == 'week' || period == 'month') ? period : 'all';
		var url = getBaseUrl() + '/api/hub/player?username=' + StringTools.urlEncode(cleanUser)
			+ '&page=$page&sort=' + StringTools.urlEncode(cleanSort)
			+ '&period=' + StringTools.urlEncode(cleanPeriod)
			+ '&keys=$keysFilter';
		Thread.create(function() {
			var res = httpRequest('GET', url, null, 10.0);
			queueMain(function() {
				if (res.error.length > 0) { if (onDone != null) onDone(null, res.error); return; }
				var parsed:Dynamic = try Json.parse(res.body) catch (_:Dynamic) null;
				if (res.status == 200 && parsed != null && parsed.ok == true)
					{ if (onDone != null) onDone(parsed, null); }
				else if (res.status == 200 && parsed == null)
					{ if (onDone != null) onDone(null, 'Invalid JSON'); }
				else
					{ if (onDone != null) onDone(null, parsed != null && parsed.error != null ? Std.string(parsed.error) : 'HTTP ${res.status}'); }
			});
		});
		#else
		if (onDone != null) onDone(null, 'Unsupported platform');
		#end
	}

	public static function fetchHubChartsAsync(query:String, ranked:String, keysFilter:Int, sort:String, page:Int, onDone:Dynamic->String->Void)
	{
		#if sys
		var cleanRank = (ranked == 'ranked' || ranked == 'unranked') ? ranked : 'all';
		var cleanSort = (sort == 'recent' || sort == 'name') ? sort : 'plays';
		var url = getBaseUrl() + '/api/hub/charts?q=' + StringTools.urlEncode(query != null ? query.trim() : '')
			+ '&ranked=' + StringTools.urlEncode(cleanRank)
			+ '&keys=$keysFilter&sort=' + StringTools.urlEncode(cleanSort)
			+ '&page=$page';
		Thread.create(function() {
			var res = httpRequest('GET', url, null, 10.0);
			queueMain(function() {
				if (res.error.length > 0) { if (onDone != null) onDone(null, res.error); return; }
				var parsed:Dynamic = try Json.parse(res.body) catch (_:Dynamic) null;
				if (res.status == 200 && parsed != null && parsed.ok == true)
					{ if (onDone != null) onDone(parsed, null); }
				else if (res.status == 200 && parsed == null)
					{ if (onDone != null) onDone(null, 'Invalid JSON'); }
				else
					{ if (onDone != null) onDone(null, parsed != null && parsed.error != null ? Std.string(parsed.error) : 'HTTP ${res.status}'); }
			});
		});
		#else
		if (onDone != null) onDone(null, 'Unsupported platform');
		#end
	}

	public static function submitReportAsync(targetType:String, targetId:String, reason:String, onDone:Bool->String->Void)
	{
		#if sys
		if (getAuthToken().length == 0) { if (onDone != null) onDone(false, 'Login required to report'); return; }
		var url = getBaseUrl() + '/api/competitive/report';
		var body = Json.stringify({targetType: targetType, targetId: targetId, reason: reason});
		Thread.create(function() {
			var res = httpRequest('POST', url, body, 8.0);
			queueMain(function() {
				var parsed:Dynamic = try Json.parse(res.body) catch (_:Dynamic) null;
				if (res.status == 200 && parsed != null && parsed.ok == true)
					{ if (onDone != null) onDone(true, null); }
				else
					{ if (onDone != null) onDone(false, parsed != null && parsed.error != null ? Std.string(parsed.error) : 'Report failed'); }
			});
		});
		#else
		if (onDone != null) onDone(false, 'Unsupported platform');
		#end
	}
}
