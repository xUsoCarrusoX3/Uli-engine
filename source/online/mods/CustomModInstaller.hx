package online.mods;

import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import online.OnlineManager;
import online.OnlineServerInfo;
import online.mods.GameBananaClient.GBDownloadTask;
import online.substates.OnlineConfirmSubState;
#if sys
import sys.FileSystem;
import sys.io.File;
import sys.net.Host;
import sys.net.Socket as PlainSocket;
import sys.ssl.Socket as SslSocket;
import sys.thread.Thread;
#end

using StringTools;

/**
 * Sandboxed HTTPS mod archive installer for declarative `installMod` actions on custom servers.
 * - Disabled on the official server and LAN mode.
 * - Requires an explicit HTTPS hostname allowlist (`allowedModHosts`) in GET /api/server/info.
 * - Always prompts the user with an explicit confirmation modal showing server, domain, URL, and hash.
 * - Streams strictly over HTTPS (validating every redirect), enforces size caps, verifies optional
 *   SHA-256 in constant RAM, and delegates archive inspection/extraction to ModImporter (mods/ only).
 */
class CustomModInstaller
{
	public static inline final MAX_CUSTOM_MOD_BYTES:Float = 268435456.0; // 256 MB hard ceiling
	static inline final MAX_REDIRECTS:Int = 5;
	static inline final MAX_URL_LEN:Int = 500;

	public static function isAllowedOnCurrentServer():Bool
	{
		if (OnlineManager.isLanMode || OnlineManager.isOfficialServer()) return false;
		var info = OnlineServerInfo.current;
		return info != null && info.allowedModHosts != null && info.allowedModHosts.length > 0;
	}

	public static function normalizeHostRule(raw:String):String
	{
		if (raw == null) return '';
		var s = raw.trim().toLowerCase();
		while (s.endsWith('.')) s = s.substr(0, s.length - 1);
		if (s.startsWith('*.')) s = s.substr(2);
		if (s.length == 0 || s.length > 180) return '';
		if (s.indexOf('.') < 0) return ''; // require at least one dot (no bare TLD / single label)
		if (!~/^[a-z0-9.-]+$/.match(s)) return '';
		if (s.startsWith('.') || s.indexOf('..') >= 0 || s.startsWith('-') || s.endsWith('-')) return '';
		if (isBlockedHost(s)) return '';
		return s;
	}

	static function isBlockedHost(host:String):Bool
	{
		if (host == null || host.length == 0) return true;
		var h = host.toLowerCase();
		if (h == 'localhost' || h.endsWith('.localhost') || h == '::1' || h == '0.0.0.0' || h.endsWith('.local'))
			return true;
		if (h.indexOf(':') >= 0)
		{
			// Reject bracketed/raw IPv6 loopback, link-local, or unique-local addresses
			if (h.startsWith('fe80:') || h.startsWith('fc') || h.startsWith('fd') || h == '::' || h == '::1')
				return true;
			return true; // keep HTTPS hostnames / public IPv4 only
		}
		var ipRe = ~/^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/;
		if (ipRe.match(h))
		{
			var a = Std.parseInt(ipRe.matched(1));
			var b = Std.parseInt(ipRe.matched(2));
			var c = Std.parseInt(ipRe.matched(3));
			var d = Std.parseInt(ipRe.matched(4));
			if (a == null || b == null || c == null || d == null) return true;
			if (a > 255 || b > 255 || c > 255 || d > 255) return true;
			if (a == 0 || a == 10 || a == 127) return true;
			if (a == 169 && b == 254) return true;
			if (a == 172 && b >= 16 && b <= 31) return true;
			if (a == 192 && b == 168) return true;
			if (a == 100 && b >= 64 && b <= 127) return true;
		}
		return false;
	}

	public static function parseHttpsUrl(raw:String):{host:String, port:Int, path:String, cleanUrl:String}
	{
		if (raw == null) return null;
		var s = raw.trim();
		if (s.length == 0 || s.length > MAX_URL_LEN) return null;
		if (s.indexOf('\r') >= 0 || s.indexOf('\n') >= 0 || s.indexOf(' ') >= 0 || s.indexOf('\\') >= 0) return null;
		if (!s.toLowerCase().startsWith('https://')) return null;

		var rest = s.substr(8);
		var slash = rest.indexOf('/');
		var qIdx = rest.indexOf('?');
		var hIdx = rest.indexOf('#');
		var endAuth = rest.length;
		if (slash >= 0 && slash < endAuth) endAuth = slash;
		if (qIdx >= 0 && qIdx < endAuth) endAuth = qIdx;
		if (hIdx >= 0 && hIdx < endAuth) endAuth = hIdx;

		var authority = rest.substr(0, endAuth);
		if (authority.length == 0 || authority.indexOf('@') >= 0) return null; // block user:pass@

		var path = (endAuth < rest.length) ? rest.substr(endAuth) : '/';
		if (path.length == 0 || path.startsWith('?')) path = '/' + path;
		if (!path.startsWith('/')) path = '/';
		var frag = path.indexOf('#');
		if (frag >= 0) path = path.substr(0, frag);

		var host = authority;
		var port = 443;
		var colon = authority.indexOf(':');
		if (colon >= 0)
		{
			host = authority.substr(0, colon);
			var pStr = authority.substr(colon + 1);
			var pVal = Std.parseInt(pStr);
			if (pVal == null || pVal < 1 || pVal > 65535) return null;
			port = pVal;
		}
		host = host.toLowerCase();
		while (host.endsWith('.')) host = host.substr(0, host.length - 1);
		if (host.length == 0 || !~/^[a-z0-9.-]+$/.match(host) || host.indexOf('..') >= 0) return null;
		if (isBlockedHost(host)) return null;

		return {host: host, port: port, path: path, cleanUrl: s};
	}

	public static function matchesAllowedHost(host:String, allowedHosts:Array<String>):Bool
	{
		if (host == null || host.length == 0 || allowedHosts == null || allowedHosts.length == 0) return false;
		var h = host.toLowerCase();
		for (rawRule in allowedHosts)
		{
			var rule = normalizeHostRule(rawRule);
			if (rule.length == 0) continue;
			if (h == rule || h.endsWith('.' + rule)) return true;
		}
		return false;
	}

	public static function validateSha256(raw:String):String
	{
		if (raw == null) return '';
		var s = raw.trim().toLowerCase();
		if (s.length == 0) return '';
		return ~/^[0-9a-f]{64}$/.match(s) ? s : '';
	}

	public static function validateTarget(rawUrl:String, ?sha256:String = ''):{ok:Bool, url:String, host:String, sha256:String, error:String}
	{
		if (OnlineManager.isLanMode || OnlineManager.isOfficialServer())
			return {ok: false, url: '', host: '', sha256: '', error: 'External downloads disabled on official server.'};
		var info = OnlineServerInfo.current;
		if (info == null || info.allowedModHosts == null || info.allowedModHosts.length == 0)
			return {ok: false, url: '', host: '', sha256: '', error: 'Server did not declare allowedModHosts.'};
		var parsed = parseHttpsUrl(rawUrl);
		if (parsed == null)
			return {ok: false, url: '', host: '', sha256: '', error: 'Invalid or non-HTTPS URL.'};
		if (!matchesAllowedHost(parsed.host, info.allowedModHosts))
			return {ok: false, url: '', host: '', sha256: '', error: 'Domain not allowed: ' + parsed.host};
		var rawSha = (sha256 != null) ? sha256.trim() : '';
		var cleanSha = validateSha256(rawSha);
		if (rawSha.length > 0 && cleanSha.length == 0)
			return {ok: false, url: '', host: '', sha256: '', error: 'Invalid SHA-256 format.'};
		return {ok: true, url: parsed.cleanUrl, host: parsed.host, sha256: cleanSha, error: ''};
	}

	public static function promptAndInstall(
		openConfirm:flixel.FlxSubState->Void,
		rawUrl:String,
		?sha256:String = '',
		?title:String = '',
		?onToast:String->Void
	):Void
	{
		var v = validateTarget(rawUrl, sha256);
		if (!v.ok)
		{
			if (onToast != null) onToast(v.error);
			return;
		}
		if (openConfirm == null)
		{
			if (onToast != null) onToast('Confirmation required.');
			return;
		}
		var info = OnlineServerInfo.current;
		var srvName = (info != null && info.name != null && info.name.length > 0) ? info.name : 'Custom Server';
		var srvUrl = OnlineManager.getServerUrl();
		var hashLine = v.sha256.length > 0 ? ('SHA-256: ' + v.sha256.substr(0, 16) + '...') : 'SHA-256: Not provided';
		var displayUrl = v.url.length > 140 ? (v.url.substr(0, 137) + '...') : v.url;
		var body = 'Server: ' + srvName + ' (' + srvUrl + ')\n'
			+ 'Domain: ' + v.host + '\n'
			+ 'URL: ' + displayUrl + '\n'
			+ hashLine + '\n'
			+ 'Limit: 256 MB (extracts into mods/ only).';

		openConfirm(new OnlineConfirmSubState(
			'Download External Mod?',
			body,
			'Download',
			function(accepted:Bool)
			{
				if (!accepted) return;
				startInstall(v.url, v.sha256, title, onToast);
			},
			'Cancel',
			true
		));
	}

	static function sanitizeFileName(raw:String):String
	{
		var s = (raw != null) ? raw.trim() : '';
		var q = s.indexOf('?');
		if (q >= 0) s = s.substr(0, q);
		var slash = s.lastIndexOf('/');
		if (slash >= 0) s = s.substr(slash + 1);
		s = ~/[^A-Za-z0-9._-]/g.replace(s, '_');
		if (s.length == 0 || s == '.' || s == '..') s = 'custom_mod.zip';
		if (s.length > 90) s = s.substr(s.length - 90);
		return s;
	}

	static function hasSupportedArchiveExt(name:String):Bool
	{
		var low = name.toLowerCase();
		return low.endsWith('.zip') || low.endsWith('.7z') || low.endsWith('.tar') || low.endsWith('.tgz') || low.endsWith('.tar.gz') || low.endsWith('.rar');
	}

	static function startInstall(url:String, expectedSha256:String, title:String, ?onToast:String->Void):Void
	{
		for (existing in GameBananaClient.activeDownloads)
		{
			if (existing != null && !existing.done && !existing.cancelled && existing.url == url)
			{
				GameBananaToastOverlay.ensureActive();
				return;
			}
		}
		var allowedHosts = (OnlineServerInfo.current != null && OnlineServerInfo.current.allowedModHosts != null)
			? OnlineServerInfo.current.allowedModHosts.copy()
			: [];
		var baseName = sanitizeFileName(url);
		if (!hasSupportedArchiveExt(baseName)) baseName = 'custom_mod.zip';
		var modTitle = (title != null && title.trim().length > 0) ? title.trim().substr(0, 60) : baseName;

		// Pass empty modPageUrl so official GameBanana/Drive index metadata is never polluted.
		var task = new GBDownloadTask(url, baseName, modTitle, '', null, onToast);
		GameBananaClient.activeDownloads.push(task);
		var kept:Array<GBDownloadTask> = [];
		for (t in GameBananaClient.activeDownloads)
			if (t != null && !t.dismissed) kept.push(t);
		GameBananaClient.activeDownloads = kept;
		GameBananaToastOverlay.ensureActive();

		#if sys
		Thread.create(function() {
			var tmpDir = mobile.StorageUtil.getModsDirectory() + '.gb_tmp';
			try { if (!FileSystem.exists(tmpDir)) FileSystem.createDirectory(tmpDir); } catch (_:Dynamic) {}
			var stampTag = Std.string(Std.int(haxe.Timer.stamp() * 1000) & 0x7FFFFFFF) + '_' + Std.random(999999);
			var destPath = tmpDir + '/cm_' + stampTag + '_' + baseName;
			var lastTick = Sys.time();
			var lastGot:Float = 0;

			online.competitive.CompetitiveClient.queueMain(function() {
				task.phase = 'Connecting...';
				task.progress = 0.03;
			});

			var dl = downloadHttpsChecked(url, allowedHosts, destPath, function() return task.cancelled, function(got:Float, total:Float) {
				var now = Sys.time();
				var dt = now - lastTick;
				if (dt >= 0.12 || (total > 0 && got >= total))
				{
					var instSpeed = dt > 0.001 ? ((got - lastGot) / dt) : 0;
					lastTick = now;
					lastGot = got;
					online.competitive.CompetitiveClient.queueMain(function() {
						task.got = got;
						task.total = total;
						if (instSpeed > 0)
							task.speedBps = task.speedBps > 0 ? (task.speedBps * 0.65 + instSpeed * 0.35) : instSpeed;
						task.progress = total > 0 ? Math.min(1.0, got / total) : 0.0;
						task.etaSec = (total > 0 && task.speedBps > 1024) ? ((total - got) / task.speedBps) : -1;
						task.phase = 'Downloading...';
					});
				}
			});

			if (!dl.ok)
			{
				deleteTemp(destPath);
				online.competitive.CompetitiveClient.queueMain(function() {
					GameBananaClient.failDownloadTask(task, destPath, dl.error);
				});
				return;
			}

			if (expectedSha256 != null && expectedSha256.length == 64)
			{
				online.competitive.CompetitiveClient.queueMain(function() {
					task.phase = 'Verifying SHA-256...';
					task.progress = 1.0;
					task.speedBps = 0;
					task.etaSec = -1;
				});
				var actual = computeFileSha256Hex(destPath);
				if (actual.length == 0 || actual != expectedSha256)
				{
					deleteTemp(destPath);
					online.competitive.CompetitiveClient.queueMain(function() {
						GameBananaClient.failDownloadTask(task, destPath, actual.length == 0 ? 'SHA-256 verification failed' : 'SHA-256 mismatch');
					});
					return;
				}
			}

			if (dl.fileName.length > 0)
			{
				var extSafe = sanitizeFileName(dl.fileName);
				if (extSafe != baseName && hasSupportedArchiveExt(extSafe))
				{
					var nextTag = Std.string(Std.int(haxe.Timer.stamp() * 1000) & 0x7FFFFFFF) + '_' + Std.random(999999);
					var nextPath = tmpDir + '/cm_' + nextTag + '_' + extSafe;
					try
					{
						FileSystem.rename(destPath, nextPath);
						destPath = nextPath;
					}
					catch (_:Dynamic) {}
				}
			}

			online.competitive.CompetitiveClient.queueMain(function() {
				if (destPath.toLowerCase().endsWith('.rar') && !backend.ModImporter.hasRar5Support())
				{
					GameBananaClient.failDownloadTask(task, destPath, 'Missing RAR5 support (7zip-rar / unrar)');
					return;
				}
				GameBananaClient.inspectAndInstallDownloadedArchive(task, destPath);
			});
		});
		#else
		GameBananaClient.failDownloadTask(task, '', 'Unsupported platform');
		#end
	}

	#if sys
	static function deleteTemp(path:String):Void
	{
		try { if (path != null && path.length > 0 && FileSystem.exists(path)) FileSystem.deleteFile(path); } catch (_:Dynamic) {}
	}

	static function parseCdFilename(val:String):String
	{
		var starRe = ~/filename\*\s*=\s*(?:UTF-8''|utf-8'')([^;\r\n]+)/i;
		if (starRe.match(val))
		{
			try { return StringTools.urlDecode(starRe.matched(1).trim().replace('"', '')); } catch (_:Dynamic) {}
		}
		var fnRe = ~/filename\s*=\s*"([^"]+)"/i;
		if (fnRe.match(val)) return fnRe.matched(1).trim();
		var fnBareRe = ~/filename\s*=\s*([^;\r\n]+)/i;
		if (fnBareRe.match(val)) return fnBareRe.matched(1).trim().replace('"', '');
		return '';
	}

	static function readLine(inp:haxe.io.Input):String
	{
		var buf = new BytesBuffer();
		while (buf.length < 4096)
		{
			var b = inp.readByte();
			if (b == 10) break;
			if (b != 13) buf.addByte(b);
		}
		return buf.getBytes().toString();
	}

	static function downloadHttpsChecked(
		startUrl:String,
		allowedHosts:Array<String>,
		saveToPath:String,
		isCancelled:Void->Bool,
		onProgress:Float->Float->Void
	):{ok:Bool, error:String, fileName:String}
	{
		var curUrl = startUrl;
		var detectedName = '';
		for (_ in 0...(MAX_REDIRECTS + 1))
		{
			if (isCancelled != null && isCancelled())
				return {ok: false, error: 'cancelled', fileName: detectedName};
			var parsed = parseHttpsUrl(curUrl);
			if (parsed == null)
				return {ok: false, error: 'Blocked non-HTTPS or unsafe redirect', fileName: detectedName};
			if (!matchesAllowedHost(parsed.host, allowedHosts))
				return {ok: false, error: 'Redirect domain not allowed: ' + parsed.host, fileName: detectedName};

			var sock:PlainSocket = null;
			var outFile:sys.io.FileOutput = null;
			try
			{
				var ssl = new SslSocket();
				// Match repo TLS convention: hxcpp/Android mbedTLS lacks a bundled system CA store.
				ssl.verifyCert = false;
				ssl.setHostname(parsed.host);
				ssl.setTimeout(25.0);
				ssl.setBlocking(true);
				ssl.connect(new Host(parsed.host), parsed.port);
				ssl.handshake();
				sock = ssl;

				var req = 'GET ${parsed.path} HTTP/1.1\r\n'
					+ 'Host: ${parsed.host}\r\n'
					+ 'User-Agent: UliEngine/5.5\r\n'
					+ 'Accept: */*\r\n'
					+ 'Accept-Encoding: identity\r\n'
					+ 'Connection: close\r\n\r\n';
				var reqBytes = Bytes.ofString(req);
				sock.output.writeFullBytes(reqBytes, 0, reqBytes.length);
				sock.output.flush();

				var hdrBuf = new BytesBuffer();
				var state = 0;
				while (hdrBuf.length < 32768)
				{
					var b = sock.input.readByte();
					hdrBuf.addByte(b);
					if ((state == 0 && b == 13) || (state == 2 && b == 13)) state++;
					else if ((state == 1 && b == 10) || (state == 3 && b == 10)) state++;
					else state = (b == 13 ? 1 : 0);
					if (state == 4) break;
				}
				var lines = hdrBuf.getBytes().toString().split('\r\n');
				if (lines.length == 0)
				{
					try { sock.close(); } catch (_:Dynamic) {}
					return {ok: false, error: 'Empty response', fileName: detectedName};
				}
				var parts = lines[0].split(' ');
				var status = parts.length >= 2 ? Std.parseInt(parts[1]) : 0;
				var location = '';
				var contentLength:Float = 0;
				var isChunked = false;
				for (i in 1...lines.length)
				{
					var ln = lines[i];
					var ci = ln.indexOf(':');
					if (ci <= 0) continue;
					var key = ln.substr(0, ci).trim().toLowerCase();
					var val = ln.substr(ci + 1).trim();
					if (key == 'location') location = val;
					else if (key == 'content-disposition')
					{
						var cd = parseCdFilename(val);
						if (cd.length > 0) detectedName = cd;
					}
					else if (key == 'content-length')
					{
						var cl = Std.parseFloat(val);
						if (!Math.isNaN(cl) && cl > 0) contentLength = cl;
					}
					else if (key == 'transfer-encoding' && val.toLowerCase().indexOf('chunked') >= 0)
						isChunked = true;
				}

				if (status == 301 || status == 302 || status == 303 || status == 307 || status == 308)
				{
					try { sock.close(); } catch (_:Dynamic) {}
					if (location.length == 0)
						return {ok: false, error: 'Redirect missing Location', fileName: detectedName};
					curUrl = location.startsWith('/') ? ('https://' + parsed.host + (parsed.port != 443 ? (':' + parsed.port) : '') + location) : location;
					continue;
				}

				if (status < 200 || status >= 300)
				{
					try { sock.close(); } catch (_:Dynamic) {}
					return {ok: false, error: 'HTTP ' + status, fileName: detectedName};
				}
				if (contentLength > MAX_CUSTOM_MOD_BYTES)
				{
					try { sock.close(); } catch (_:Dynamic) {}
					return {ok: false, error: 'File exceeds 256 MB limit', fileName: detectedName};
				}

				outFile = File.write(saveToPath, true);
				var chunk = Bytes.alloc(65536);
				var got:Float = 0;

				if (isChunked)
				{
					while (true)
					{
						if (isCancelled != null && isCancelled())
						{
							outFile.close();
							try { sock.close(); } catch (_:Dynamic) {}
							return {ok: false, error: 'cancelled', fileName: detectedName};
						}
						var lenLine = readLine(sock.input).trim();
						if (lenLine.length == 0) continue;
						var semi = lenLine.indexOf(';');
						if (semi >= 0) lenLine = lenLine.substr(0, semi).trim();
						var cLen = Std.parseInt('0x' + lenLine);
						if (cLen == null || cLen <= 0) break;
						var rem = cLen;
						while (rem > 0)
						{
							if (isCancelled != null && isCancelled())
							{
								outFile.close();
								try { sock.close(); } catch (_:Dynamic) {}
								return {ok: false, error: 'cancelled', fileName: detectedName};
							}
							var toRead = rem > chunk.length ? chunk.length : rem;
							var n = sock.input.readBytes(chunk, 0, toRead);
							if (n <= 0) break;
							got += n;
							if (got > MAX_CUSTOM_MOD_BYTES)
							{
								outFile.close();
								try { sock.close(); } catch (_:Dynamic) {}
								return {ok: false, error: 'File exceeds 256 MB limit', fileName: detectedName};
							}
							outFile.writeBytes(chunk, 0, n);
							rem -= n;
							if (onProgress != null) onProgress(got, contentLength);
						}
						try { readLine(sock.input); } catch (_:Dynamic) {}
					}
				}
				else
				{
					try
					{
						while (true)
						{
							if (isCancelled != null && isCancelled())
							{
								outFile.close();
								try { sock.close(); } catch (_:Dynamic) {}
								return {ok: false, error: 'cancelled', fileName: detectedName};
							}
							var n = sock.input.readBytes(chunk, 0, chunk.length);
							if (n <= 0) break;
							got += n;
							if (got > MAX_CUSTOM_MOD_BYTES)
							{
								outFile.close();
								try { sock.close(); } catch (_:Dynamic) {}
								return {ok: false, error: 'File exceeds 256 MB limit', fileName: detectedName};
							}
							outFile.writeBytes(chunk, 0, n);
							if (onProgress != null) onProgress(got, contentLength);
							if (contentLength > 0 && got >= contentLength) break;
						}
					}
					catch (_:haxe.io.Eof) {}
				}

				outFile.close();
				try { sock.close(); } catch (_:Dynamic) {}
				return {ok: got > 0, error: got > 0 ? '' : 'Empty download', fileName: detectedName};
			}
			catch (e:Dynamic)
			{
				if (outFile != null) try { outFile.close(); } catch (_:Dynamic) {}
				if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
				return {ok: false, error: Std.string(e), fileName: detectedName};
			}
		}
		return {ok: false, error: 'Too many redirects', fileName: detectedName};
	}

	/** Streaming FIPS 180-4 SHA-256 over a file (O(1) RAM, safe for 32-bit Android). */
	public static function computeFileSha256Hex(filePath:String):String
	{
		var inp:sys.io.FileInput = null;
		try
		{
			inp = File.read(filePath, true);
			var s = new StreamSha256();
			var buf = Bytes.alloc(65536);
			try
			{
				while (true)
				{
					var n = inp.readBytes(buf, 0, buf.length);
					if (n <= 0) break;
					s.update(buf, 0, n);
				}
			}
			catch (_:haxe.io.Eof) {}
			inp.close();
			return s.finishHex();
		}
		catch (_:Dynamic)
		{
			if (inp != null) try { inp.close(); } catch (_:Dynamic) {}
			return '';
		}
	}
	#end
}

private class StreamSha256
{
	static final K:Array<Int> = [
		0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
		0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
		0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
		0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
		0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
		0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
		0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
		0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
	];

	var _h:Array<Int> = [
		0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
		0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
	];
	var _w:Array<Int> = [for (_ in 0...64) 0];
	var _block:Bytes = Bytes.alloc(64);
	var _blockLen:Int = 0;
	var _totalBytes:Float = 0;

	public function new() {}

	inline function rotr(x:Int, n:Int):Int return (x >>> n) | (x << (32 - n));

	function compress():Void
	{
		for (i in 0...16)
		{
			var off = i * 4;
			_w[i] = (_block.get(off) << 24) | (_block.get(off + 1) << 16) | (_block.get(off + 2) << 8) | _block.get(off + 3);
		}
		for (i in 16...64)
		{
			var v15 = _w[i - 15];
			var v2 = _w[i - 2];
			var s0 = rotr(v15, 7) ^ rotr(v15, 18) ^ (v15 >>> 3);
			var s1 = rotr(v2, 17) ^ rotr(v2, 19) ^ (v2 >>> 10);
			_w[i] = (_w[i - 16] + s0 + _w[i - 7] + s1) | 0;
		}
		var a = _h[0];
		var b = _h[1];
		var c = _h[2];
		var d = _h[3];
		var e = _h[4];
		var f = _h[5];
		var g = _h[6];
		var hh = _h[7];
		for (i in 0...64)
		{
			var S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
			var ch = (e & f) ^ ((~e) & g);
			var temp1 = (hh + S1 + ch + K[i] + _w[i]) | 0;
			var S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
			var maj = (a & b) ^ (a & c) ^ (b & c);
			var temp2 = (S0 + maj) | 0;
			hh = g;
			g = f;
			f = e;
			e = (d + temp1) | 0;
			d = c;
			c = b;
			b = a;
			a = (temp1 + temp2) | 0;
		}
		_h[0] = (_h[0] + a) | 0;
		_h[1] = (_h[1] + b) | 0;
		_h[2] = (_h[2] + c) | 0;
		_h[3] = (_h[3] + d) | 0;
		_h[4] = (_h[4] + e) | 0;
		_h[5] = (_h[5] + f) | 0;
		_h[6] = (_h[6] + g) | 0;
		_h[7] = (_h[7] + hh) | 0;
	}

	public function update(data:Bytes, pos:Int, len:Int):Void
	{
		var idx = pos;
		var rem = len;
		_totalBytes += len;
		while (rem > 0)
		{
			var take = 64 - _blockLen;
			if (take > rem) take = rem;
			_block.blit(_blockLen, data, idx, take);
			_blockLen += take;
			idx += take;
			rem -= take;
			if (_blockLen == 64)
			{
				compress();
				_blockLen = 0;
			}
		}
	}

	public function finishHex():String
	{
		var bitLen:Float = _totalBytes * 8.0;
		var pad = Bytes.alloc(1);
		pad.set(0, 0x80);
		update(pad, 0, 1);
		var zero = Bytes.alloc(1);
		zero.set(0, 0);
		while (_blockLen != 56) update(zero, 0, 1);

		var hiVal:Float = Math.floor(bitLen / 4294967296.0);
		var loVal:Float = bitLen - hiVal * 4294967296.0;
		var hi:Int = hiVal >= 2147483648.0 ? Std.int(hiVal - 4294967296.0) : Std.int(hiVal);
		var lo:Int = loVal >= 2147483648.0 ? Std.int(loVal - 4294967296.0) : Std.int(loVal);
		_block.set(56, (hi >>> 24) & 0xFF);
		_block.set(57, (hi >>> 16) & 0xFF);
		_block.set(58, (hi >>> 8) & 0xFF);
		_block.set(59, hi & 0xFF);
		_block.set(60, (lo >>> 24) & 0xFF);
		_block.set(61, (lo >>> 16) & 0xFF);
		_block.set(62, (lo >>> 8) & 0xFF);
		_block.set(63, lo & 0xFF);
		compress();

		var sb = new StringBuf();
		for (v in _h) sb.add(StringTools.hex(v, 8).toLowerCase());
		return sb.toString();
	}
}
