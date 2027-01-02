package online;

import haxe.io.Bytes;
#if sys
import sys.FileSystem;
import sys.io.File;
import sys.net.Host;
import sys.ssl.Socket as SslSocket;
#end

using StringTools;

class OnlineCloudDrop
{
	public static inline final MAX_PART_BYTES:Int = 10 * 1024 * 1024; // default 10 MB per bundle part
	public static var lastError:String = '';
	public static var dynamicAllowedHosts:Array<String> = [];
	public static var dynamicRelayUrl:String = '';
	public static var dynamicEdgeOnly:Bool = false;
	public static var dynamicDropToken:String = '';
	public static var dynamicDropMode:String = 'store';
	public static var dynamicPartBytes:Int = MAX_PART_BYTES;
	public static var dynamicUploadConcurrency:Int = 3;
	public static var dynamicStreamChunkBytes:Int = 128 * 1024;
	public static var dynamicTimeoutSec:Int = 120;
	public static var dynamicProgressMs:Int = 120;
	public static var dynamicFallbackToStore:Bool = true;
	public static var dynamicCompress:Bool = true;
	public static var dynamicDropCacheReuse:Bool = true;
	public static var dynamicDropCacheTtlSec:Int = 1800;
	public static var dynamicDropDlWorkers:Int = 3;
	public static var dynamicDropDlRetries:Int = 4;
	public static var dynamicGuestRetryLimit:Int = 3;
	public static var dynamicGuestRetryDelayMs:Int = 500;
	public static var dynamicPreferTempCache:Bool = true;
	public static var dynamicCacheMaxMb:Int = 600;
	public static var dynamicDropCoalesce:Bool = true;
	public static var dynamicDropFullBundleRatio:Float = 0.60;
	public static var dynamicDropSupersetMaxRatio:Float = 3.0;

	public static function clearServerPolicy():Void
	{
		dynamicAllowedHosts = [];
		dynamicRelayUrl = '';
		dynamicEdgeOnly = false;
		dynamicDropToken = '';
		dynamicDropMode = 'store';
		dynamicPartBytes = MAX_PART_BYTES;
		dynamicUploadConcurrency = 3;
		dynamicStreamChunkBytes = 128 * 1024;
		dynamicTimeoutSec = 120;
		dynamicProgressMs = 120;
		dynamicFallbackToStore = true;
		dynamicCompress = true;
		dynamicDropCacheReuse = true;
		dynamicDropCacheTtlSec = 1800;
		dynamicDropDlWorkers = 3;
		dynamicDropDlRetries = 4;
		dynamicGuestRetryLimit = 3;
		dynamicGuestRetryDelayMs = 500;
		dynamicPreferTempCache = true;
		dynamicCacheMaxMb = 600;
		dynamicDropCoalesce = true;
		dynamicDropFullBundleRatio = 0.60;
		dynamicDropSupersetMaxRatio = 3.0;
	}

	public static function applyServerPolicy(
		relayUrl:String,
		allowedHosts:Array<String>,
		edgeOnly:Bool,
		?dropToken:String = '',
		?dropMode:String = 'store',
		?partMb:Int = 10,
		?uploadConcurrency:Int = 3,
		?streamChunkKb:Int = 128,
		?timeoutSec:Int = 120,
		?progressMs:Int = 120,
		?fallbackToStore:Bool = true,
		?compress:Bool = true,
		?dropCacheReuse:Bool = true,
		?dropCacheTtlSec:Int = 1800,
		?dropDlWorkers:Int = 3,
		?dropDlRetries:Int = 4,
		?guestRetryLimit:Int = 3,
		?guestRetryDelayMs:Int = 500,
		?preferTempCache:Bool = true,
		?cacheMaxMb:Int = 600,
		?dropCoalesce:Bool = true,
		?dropFullBundleRatio:Float = 0.60,
		?dropSupersetMaxRatio:Float = 3.0
	):Void
	{
		dynamicRelayUrl = (relayUrl != null && StringTools.startsWith(relayUrl.trim().toLowerCase(), 'https://')) ? relayUrl.trim() : '';
		dynamicEdgeOnly = edgeOnly;
		dynamicDropToken = (dropToken != null) ? dropToken.trim() : '';
		var dm = dropMode != null ? dropMode.trim().toLowerCase() : 'store';
		dynamicDropMode = (dm == 'progressive' || dm == 'auto') ? dm : 'store';
		var pMb = (partMb >= 1 && partMb <= 16) ? partMb : 10;
		dynamicPartBytes = pMb * 1024 * 1024;
		dynamicUploadConcurrency = (uploadConcurrency >= 1 && uploadConcurrency <= 4) ? uploadConcurrency : 3;
		var scKb = (streamChunkKb >= 16 && streamChunkKb <= 512) ? streamChunkKb : 128;
		dynamicStreamChunkBytes = scKb * 1024;
		dynamicTimeoutSec = (timeoutSec >= 15 && timeoutSec <= 300) ? timeoutSec : 120;
		dynamicProgressMs = (progressMs >= 50 && progressMs <= 1000) ? progressMs : 120;
		dynamicFallbackToStore = fallbackToStore;
		dynamicCompress = compress;
		dynamicDropCacheReuse = (dropCacheReuse != false);
		dynamicDropCacheTtlSec = (dropCacheTtlSec >= 0 && dropCacheTtlSec <= 3600) ? dropCacheTtlSec : 1800;
		dynamicDropDlWorkers = (dropDlWorkers >= 1 && dropDlWorkers <= 8) ? dropDlWorkers : 3;
		dynamicDropDlRetries = (dropDlRetries >= 1 && dropDlRetries <= 6) ? dropDlRetries : 4;
		dynamicGuestRetryLimit = (guestRetryLimit >= 0 && guestRetryLimit <= 5) ? guestRetryLimit : 3;
		dynamicGuestRetryDelayMs = (guestRetryDelayMs >= 200 && guestRetryDelayMs <= 10000) ? guestRetryDelayMs : 500;
		dynamicPreferTempCache = (preferTempCache != false);
		dynamicCacheMaxMb = (cacheMaxMb >= 100 && cacheMaxMb <= 4096) ? cacheMaxMb : 600;
		dynamicDropCoalesce = (dropCoalesce != false);
		var fbr = (dropFullBundleRatio == null || Math.isNaN(dropFullBundleRatio)) ? 0.60 : dropFullBundleRatio;
		dynamicDropFullBundleRatio = Math.max(0.0, Math.min(1.0, fbr));
		var smr = (dropSupersetMaxRatio == null || Math.isNaN(dropSupersetMaxRatio)) ? 3.0 : dropSupersetMaxRatio;
		dynamicDropSupersetMaxRatio = Math.max(1.0, Math.min(20.0, smr));
		var cleanHosts:Array<String> = [];
		if (allowedHosts != null)
		{
			for (rh in allowedHosts)
			{
				if (rh == null) continue;
				var h = rh.trim().toLowerCase();
				if (h.length >= 3 && h.indexOf('.') >= 0 && !cleanHosts.contains(h))
					cleanHosts.push(h);
			}
		}
		dynamicAllowedHosts = cleanHosts;
	}

	public static function getRelayOrigin():String
	{
		var relay = dynamicRelayUrl;
		if (relay == null || relay.length == 0) return '';
		var p = parseHttpsUrl(relay);
		if (p == null || p.host.length == 0) return '';
		return (p.port != 443) ? ('https://' + p.host + ':' + p.port) : ('https://' + p.host);
	}
	#if sys
	static var _cooldownMutex:sys.thread.Mutex = new sys.thread.Mutex();
	static var _hostCooldownUntil:Map<String, Float> = new Map();
	static inline final HOST_COOLDOWN_SEC:Float = 120.0;

	public static function isHostCooledDown(hostKey:String):Bool
	{
		var now = Sys.time();
		_cooldownMutex.acquire();
		var until:Null<Float> = _hostCooldownUntil.get(hostKey);
		_cooldownMutex.release();
		return until != null && now < until;
	}

	static function markHostFailed(hostKey:String)
	{
		_cooldownMutex.acquire();
		_hostCooldownUntil.set(hostKey, Sys.time() + HOST_COOLDOWN_SEC);
		_cooldownMutex.release();
	}

	static function markHostHealthy(hostKey:String)
	{
		_cooldownMutex.acquire();
		_hostCooldownUntil.remove(hostKey);
		_cooldownMutex.release();
	}
	#end

	public static function extractHostKey(url:String):String
	{
		if (url == null) return '';
		var low = url.toLowerCase();
		if (low.indexOf('tmpfiles.org') >= 0) return 'tmpfiles';
		if (low.indexOf('litterbox.catbox.moe') >= 0) return 'litterbox';
		if (low.indexOf('catbox.moe') >= 0) return 'catbox';
		if (low.indexOf('uguu.se') >= 0) return 'uguu';
		if (low.indexOf('x0.at') >= 0) return 'x0';
		var relay = dynamicRelayUrl;
		if (relay.length > 0)
		{
			var rp = parseHttpsUrl(relay);
			if (rp != null && rp.host.length > 0 && low.indexOf(rp.host.toLowerCase()) >= 0)
				return 'server_edge';
		}
		return '';
	}

	public static function markProviderBlocked(keyOrUrl:String)
	{
		#if sys
		if (keyOrUrl == null || keyOrUrl.length == 0) return;
		var key = keyOrUrl.indexOf('://') >= 0 ? extractHostKey(keyOrUrl) : keyOrUrl.trim().toLowerCase();
		if (key.length > 0) markHostFailed(key);
		#end
	}

	public static function isAllowedDropUrl(url:String):Bool
	{
		if (url == null) return false;
		var u = url.trim();
		if (!u.startsWith('https://')) return false;
		var rest = u.substr(8);
		var slash = rest.indexOf('/');
		var hostPort = (slash >= 0 ? rest.substr(0, slash) : rest).toLowerCase();
		var colon = hostPort.indexOf(':');
		var host = (colon >= 0 ? hostPort.substr(0, colon) : hostPort).trim();
		if (host == 'catbox.moe' || host.endsWith('.catbox.moe')
			|| host == 'uguu.se' || host.endsWith('.uguu.se')
			|| host == 'tmpfiles.org' || host.endsWith('.tmpfiles.org')
			|| host == 'x0.at'
			|| host == '0x0.st')
			return true;
		var hosts = dynamicAllowedHosts;
		for (dh in hosts)
		{
			if (dh != null && dh.length > 0 && (host == dh || host.endsWith('.' + dh)))
				return true;
		}
		var relay = dynamicRelayUrl;
		if (relay.length > 0)
		{
			var rp = parseHttpsUrl(relay);
			if (rp != null && rp.host.length > 0 && host == rp.host.toLowerCase())
				return true;
		}
		return false;
	}

	#if sys
	public static function uploadBundleFile(filePath:String, ?onProgress:Float->Void, ?outMeta:{host:String, err:String}, ?excludeKeys:Array<String>, ?onlyKey:String = null, ?isCancelled:Void->Bool):String
	{
		if (isCancelled != null && isCancelled())
		{
			if (outMeta != null) outMeta.err = 'cancelled';
			return null;
		}
		if (filePath == null || !FileSystem.exists(filePath))
		{
			var missErr = 'missing bundle file';
			lastError = missErr;
			if (outMeta != null) outMeta.err = missErr;
			return null;
		}
		var errBuf:Array<String> = [];
		var maxFracSeen = 0.0;
		var monoProg:Float->Void = (onProgress == null) ? null : function(f:Float)
		{
			if (f > maxFracSeen) maxFracSeen = f;
			onProgress(maxFracSeen);
		};

		// prioritize server-declared edge relay (when configured), then globally operational direct binary hosts
		var providers:Array<{key:String, host:String, port:Int, path:String, field:String, extra:Map<String, String>}> = [];
		var relay = dynamicRelayUrl;
		if (relay.length > 0)
		{
			var rp = parseHttpsUrl(relay);
			if (rp != null && rp.host.length > 0)
			{
				var rPath = (rp.path == null || rp.path.length == 0 || rp.path == '/') ? '/api/drop' : rp.path;
				providers.push({key: 'server_edge', host: rp.host, port: rp.port, path: rPath, field: 'file', extra: null});
			}
		}
		if (!dynamicEdgeOnly)
		{
			providers.push({key: 'tmpfiles', host: 'tmpfiles.org', port: 443, path: '/api/v1/upload', field: 'file', extra: null});
			providers.push({key: 'catbox', host: 'catbox.moe', port: 443, path: '/user/api.php', field: 'fileToUpload', extra: ['reqtype' => 'fileupload']});
			providers.push({key: 'litterbox', host: 'litterbox.catbox.moe', port: 443, path: '/resources/internals/api.php', field: 'fileToUpload', extra: ['reqtype' => 'fileupload', 'time' => '1h']});
			providers.push({key: 'x0', host: 'x0.at', port: 443, path: '/', field: 'file', extra: null});
			providers.push({key: 'uguu', host: 'uguu.se', port: 443, path: '/upload?output=text', field: 'files[]', extra: null});
		}

		// try healthy hosts first; pass 2: retry any cooled-down hosts only if every healthy host failed
		for (pass in 0...2)
		{
			for (prov in providers)
			{
				if (isCancelled != null && isCancelled())
				{
					var cErr = 'cancelled';
					if (outMeta != null) outMeta.err = cErr;
					return null;
				}
				if (onlyKey != null && onlyKey.length > 0 && prov.key != onlyKey) continue;
				if (excludeKeys != null && excludeKeys.contains(prov.key)) continue;
				var cooled:Bool = isHostCooledDown(prov.key);
				if (pass == 0 && cooled) continue;
				if (pass == 1 && !cooled) continue;
				var pErr = {err: ''};
				var edgeTok:String = (prov.key == 'server_edge' && dynamicDropToken.length > 0) ? dynamicDropToken : '';
				var url = uploadMultipartHttps(prov.host, prov.path, prov.field, filePath, monoProg, pErr, prov.extra, prov.port, edgeTok, isCancelled);
				if (url != null && isAllowedDropUrl(url))
				{
					markHostHealthy(prov.key);
					lastError = '';
					if (outMeta != null) { outMeta.host = prov.host; outMeta.err = errBuf.join('; '); }
					return url;
				}
				var cancelledNow = (isCancelled != null && isCancelled()) || pErr.err == 'cancelled';
				var isLocalErr = (pErr.err == 'empty part file'
					|| pErr.err == 'missing bundle file'
					|| pErr.err.indexOf('file_open') >= 0);
				if (cancelledNow || isLocalErr)
				{
					if (pErr.err.length > 0) errBuf.push('${prov.key}: ' + pErr.err);
					var localFinal = errBuf.length > 0 ? errBuf.join(' | ') : (cancelledNow ? 'cancelled' : 'local file error');
					if (!cancelledNow) lastError = localFinal;
					if (outMeta != null) outMeta.err = localFinal;
					return null;
				}
				markHostFailed(prov.key);
				if (pErr.err.length > 0) errBuf.push('${prov.key}: ' + pErr.err);
			}
		}

		var finalErr = errBuf.length > 0 ? errBuf.join(' | ') : 'upload returned invalid URL';
		lastError = finalErr;
		if (outMeta != null) outMeta.err = finalErr;
		return null;
	}

	public static function downloadAndFeed(url:String, onFrame:Bytes->Void, ?isCancelled:Void->Bool, ?onProgress:Int->Int->Void, ?outErr:{err:String}, ?fedFramesRef:{count:Int}):Bool
	{
		if (!isAllowedDropUrl(url) || onFrame == null)
		{
			var msg = 'blocked or invalid URL';
			lastError = msg;
			if (outErr != null) outErr.err = msg;
			return false;
		}
		var curUrl = url.trim();
		var streamBuf = Bytes.alloc(262144);
		var streamLen = 0;
		var readTmp = Bytes.alloc(131072);
		var totalRead = 0;
		var expectedTotalLen = -1;
		var lastProgReport = 0;
		var framesSeenThisCall = 0;
		var skipFrames:Int = (fedFramesRef != null && fedFramesRef.count > 0) ? fedFramesRef.count : 0;

		function pushData(src:Bytes, len:Int):Bool
		{
			if (len <= 0) return true;
			var needed = streamLen + len;
			if (needed > streamBuf.length)
			{
				var cap = streamBuf.length * 2;
				while (cap < needed) cap *= 2;
				var grown = Bytes.alloc(cap);
				if (streamLen > 0) grown.blit(0, streamBuf, 0, streamLen);
				streamBuf = grown;
			}
			streamBuf.blit(streamLen, src, 0, len);
			streamLen = needed;

			var consumed = 0;
			while (streamLen - consumed >= 4)
			{
				var fLen = readU32BE(streamBuf, consumed);
				if (fLen < 0 || fLen > 2097152) return false;
				if (streamLen - consumed < 4 + fLen) break;
				var frame = streamBuf.sub(consumed + 4, fLen);
				consumed += 4 + fLen;
				framesSeenThisCall++;
				if (framesSeenThisCall > skipFrames)
				{
					if (fedFramesRef != null) fedFramesRef.count = framesSeenThisCall;
					onFrame(frame);
				}
			}
			if (consumed > 0)
			{
				var rem = streamLen - consumed;
				if (rem > 0) streamBuf.blit(0, streamBuf, consumed, rem);
				streamLen = rem;
			}
			return true;
		}

		var redirectCount = 0;
		var resumeCount = 0;
		while (redirectCount < 4 && resumeCount <= 3)
		{
			if (isCancelled != null && isCancelled())
			{
				if (outErr != null) outErr.err = 'cancelled';
				return false;
			}
			var parsed = parseHttpsUrl(curUrl);
			if (parsed == null)
			{
				var msg = 'bad HTTPS URL';
				lastError = msg;
				if (outErr != null) outErr.err = msg;
				return false;
			}

			var sock:SslSocket = null;
			var wantResume = (totalRead > 0 && expectedTotalLen > 0 && totalRead < expectedTotalLen);
			try
			{
				sock = new SslSocket();
				sock.verifyCert = false;
				try { sock.setHostname(parsed.host); } catch (_:Dynamic) {}
				sock.setTimeout(15.0);
				sock.connect(new Host(parsed.host), parsed.port);
				sock.setTimeout(Math.max(30.0, dynamicTimeoutSec));

				var rangeHdr = wantResume ? ('Range: bytes=$totalRead-\r\n') : '';
				var req = 'GET ${parsed.path} HTTP/1.1\r\n'
					+ 'Host: ${parsed.host}\r\n'
					+ 'User-Agent: curl/8.7.1 (UliEngine)\r\n'
					+ 'Accept: */*\r\n'
					+ rangeHdr
					+ 'Connection: close\r\n\r\n';
				sock.output.writeString(req);
				sock.output.flush();

				var statusLine = sock.input.readLine();
				var statusParts = statusLine.split(' ');
				var statusCode:Int = statusParts.length >= 2 ? Std.parseInt(statusParts[1]) : 0;
				var location:String = null;
				var isChunked = false;
				var contentLength = -1;
				while (true)
				{
					var line = sock.input.readLine();
					if (line.length == 0) break;
					var low = line.toLowerCase();
					if (low.startsWith('location:')) location = line.substr(9).trim();
					else if (low.startsWith('transfer-encoding:') && low.indexOf('chunked') >= 0) isChunked = true;
					else if (low.startsWith('content-length:'))
					{
						var cl = Std.parseInt(line.substr(15).trim());
						if (cl != null) contentLength = cl;
					}
					else if (low.startsWith('x-uli-expected-bytes:'))
					{
						var ex = Std.parseInt(line.substr(21).trim());
						if (ex != null && ex > 0 && expectedTotalLen <= 0) expectedTotalLen = ex;
					}
				}

				if ((statusCode == 301 || statusCode == 302 || statusCode == 303 || statusCode == 307 || statusCode == 308) && location != null)
				{
					try { sock.close(); } catch (_:Dynamic) {}
					if (location.startsWith('/')) curUrl = 'https://${parsed.host}$location';
					else curUrl = location;
					if (!isAllowedDropUrl(curUrl))
					{
						var msg = 'disallowed redirect host';
						lastError = msg;
						if (outErr != null) outErr.err = msg;
						return false;
					}
					redirectCount++;
					continue;
				}
				if (statusCode < 200 || statusCode >= 300)
				{
					try { sock.close(); } catch (_:Dynamic) {}
					var msg = 'HTTP $statusCode from ${parsed.host}';
					lastError = msg;
					if (outErr != null) outErr.err = msg;
					return false;
				}

				if (wantResume && statusCode != 206)
				{
					// host ignored range header and sent full body from byte 0: reset byte parser, keep skipFrames
					streamLen = 0;
					totalRead = 0;
					framesSeenThisCall = 0;
					skipFrames = (fedFramesRef != null && fedFramesRef.count > 0) ? fedFramesRef.count : 0;
					expectedTotalLen = contentLength;
				}
				else if (!wantResume && contentLength > 0)
				{
					expectedTotalLen = contentLength;
				}

				var bodyTarget:Int = (wantResume && statusCode == 206 && expectedTotalLen > 0)
					? expectedTotalLen
					: ((contentLength > 0) ? (totalRead + contentLength) : -1);
				var droppedEarly = false;

				if (isChunked)
				{
					while (true)
					{
						if (isCancelled != null && isCancelled())
						{
							var cMsg = 'cancelled';
							lastError = cMsg;
							if (outErr != null) outErr.err = cMsg;
							try { sock.close(); } catch (_:Dynamic) {}
							return false;
						}
						var sizeLine = sock.input.readLine().trim();
						var semi = sizeLine.indexOf(';');
						if (semi >= 0) sizeLine = sizeLine.substr(0, semi).trim();
						var chunkLen = Std.parseInt('0x' + sizeLine);
						if (chunkLen == null || chunkLen <= 0) break;
						var remChunk:Int = chunkLen;
						while (remChunk > 0)
						{
							var want = Std.int(Math.min(readTmp.length, remChunk));
							var n = 0;
							try { n = sock.input.readBytes(readTmp, 0, want); }
							catch (_:haxe.io.Eof) { droppedEarly = true; break; }
							if (n <= 0) { droppedEarly = true; break; }
							if (!pushData(readTmp, n))
							{
								var fMsg = 'corrupt frame length in chunked bundle';
								lastError = fMsg;
								if (outErr != null) outErr.err = fMsg;
								try { sock.close(); } catch (_:Dynamic) {}
								return false;
							}
							remChunk -= n;
							totalRead += n;
							if (onProgress != null && (totalRead - lastProgReport >= 131072 || remChunk == 0))
							{
								lastProgReport = totalRead;
								try { onProgress(totalRead, expectedTotalLen); } catch (_:Dynamic) {}
							}
						}
						if (droppedEarly) break;
						try { sock.input.readLine(); } catch (_:Dynamic) {}
					}
				}
				else
				{
					while (bodyTarget < 0 || totalRead < bodyTarget)
					{
						if (isCancelled != null && isCancelled())
						{
							var cMsg = 'cancelled';
							lastError = cMsg;
							if (outErr != null) outErr.err = cMsg;
							try { sock.close(); } catch (_:Dynamic) {}
							return false;
						}
						var want = (bodyTarget >= 0) ? Std.int(Math.min(readTmp.length, bodyTarget - totalRead)) : readTmp.length;
						var n = 0;
						try { n = sock.input.readBytes(readTmp, 0, want); }
						catch (_:haxe.io.Eof) { droppedEarly = (bodyTarget > 0 && totalRead < bodyTarget); break; }
						if (n <= 0) { droppedEarly = (bodyTarget > 0 && totalRead < bodyTarget); break; }
						if (!pushData(readTmp, n))
						{
							var fMsg = 'corrupt frame length in bundle';
							lastError = fMsg;
							if (outErr != null) outErr.err = fMsg;
							try { sock.close(); } catch (_:Dynamic) {}
							return false;
						}
						totalRead += n;
						if (onProgress != null && (totalRead - lastProgReport >= 131072 || (bodyTarget >= 0 && totalRead >= bodyTarget)))
						{
							lastProgReport = totalRead;
							try { onProgress(totalRead, expectedTotalLen); } catch (_:Dynamic) {}
						}
					}
				}

				try { sock.close(); } catch (_:Dynamic) {}
				if (droppedEarly && expectedTotalLen > 0 && totalRead > 0 && totalRead < expectedTotalLen && resumeCount < 3)
				{
					resumeCount++;
					Sys.sleep(0.35 * resumeCount);
					continue;
				}
				if (droppedEarly)
				{
					var msg = 'early EOF from ${parsed.host} ($totalRead/${expectedTotalLen} bytes)';
					lastError = msg;
					if (outErr != null) outErr.err = msg;
					return false;
				}
				if (totalRead <= 0)
				{
					var msg = 'empty response body from ${parsed.host}';
					lastError = msg;
					if (outErr != null) outErr.err = msg;
					return false;
				}
				if (streamLen != 0)
				{
					var msg = 'truncated bundle ($streamLen leftover bytes)';
					lastError = msg;
					if (outErr != null) outErr.err = msg;
					return false;
				}
				return true;
			}
			catch (e:Dynamic)
			{
				if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
				if (expectedTotalLen > 0 && totalRead > 0 && totalRead < expectedTotalLen && resumeCount < 3)
				{
					resumeCount++;
					Sys.sleep(0.40 * resumeCount);
					continue;
				}
				var msg = '${parsed.host}: ' + Std.string(e);
				lastError = msg;
				if (outErr != null) outErr.err = msg;
				return false;
			}
		}
		var limMsg = (redirectCount >= 4)
			? 'too many redirects ($redirectCount)'
			: 'incomplete download after $resumeCount resumes ($totalRead/$expectedTotalLen bytes)';
		lastError = limMsg;
		if (outErr != null) outErr.err = limMsg;
		return false;
	}

	static function uploadMultipartHttps(host:String, path:String, fieldName:String, filePath:String, ?onProgress:Float->Void, ?outErr:{err:String}, ?extraFields:Map<String, String>, ?port:Int = 443, ?dropToken:String = '', ?isCancelled:Void->Bool):String
	{
		var sock:SslSocket = null;
		var inp:sys.io.FileInput = null;
		try
		{
			if (isCancelled != null && isCancelled())
			{
				if (outErr != null) outErr.err = 'cancelled';
				return null;
			}
			if (!FileSystem.exists(filePath))
			{
				if (outErr != null) outErr.err = 'missing bundle file';
				return null;
			}
			var fileSize:Int = FileSystem.stat(filePath).size;
			if (fileSize <= 0)
			{
				if (outErr != null) outErr.err = 'empty part file';
				return null;
			}

			var boundary = '----UliEngineDrop' + Std.random(99999999);
			var preBuf = new StringBuf();
			if (extraFields != null)
			{
				for (fk => fv in extraFields)
				{
					preBuf.add('--');
					preBuf.add(boundary);
					preBuf.add('\r\nContent-Disposition: form-data; name="');
					preBuf.add(fk);
					preBuf.add('"\r\n\r\n');
					preBuf.add(fv);
					preBuf.add('\r\n');
				}
			}
			preBuf.add('--');
			preBuf.add(boundary);
			preBuf.add('\r\nContent-Disposition: form-data; name="');
			preBuf.add(fieldName);
			preBuf.add('"; filename="mod_bundle.upak"\r\nContent-Type: application/octet-stream\r\n\r\n');
			var prefix = Bytes.ofString(preBuf.toString());
			var suffix = Bytes.ofString('\r\n--$boundary--\r\n');
			var contentLen:Int = prefix.length + fileSize + suffix.length;

			sock = new SslSocket();
			sock.verifyCert = false;
			try { sock.setHostname(host); } catch (_:Dynamic) {}
			sock.setTimeout(12.0);
			sock.connect(new Host(host), (port != null && port > 0) ? port : 443);
			sock.setTimeout(Math.max(30.0, dynamicTimeoutSec));

			var hostHdr = (port != null && port > 0 && port != 443) ? '$host:$port' : host;
			var tokenHdr = (dropToken != null && dropToken.length > 0) ? ('X-Uli-Drop-Token: ' + dropToken + '\r\n') : '';
			var headers = 'POST $path HTTP/1.1\r\n'
				+ 'Host: $hostHdr\r\n'
				+ 'User-Agent: curl/8.7.1 (UliEngine)\r\n'
				+ 'Accept: */*\r\n'
				+ tokenHdr
				+ 'Content-Type: multipart/form-data; boundary=$boundary\r\n'
				+ 'Content-Length: $contentLen\r\n'
				+ 'Connection: close\r\n\r\n';
			sock.output.writeString(headers);
			sock.output.writeFullBytes(prefix, 0, prefix.length);

			inp = File.read(filePath, true);
			var buf = Bytes.alloc(262144);
			var sent = 0;
			var lastCbBytes = 0;
			while (sent < fileSize)
			{
				if (isCancelled != null && isCancelled())
				{
					try { inp.close(); } catch (_:Dynamic) {}
					inp = null;
					try { sock.close(); } catch (_:Dynamic) {}
					sock = null;
					if (outErr != null) outErr.err = 'cancelled';
					return null;
				}
				var toRead = Std.int(Math.min(buf.length, fileSize - sent));
				var n = 0;
				try { n = inp.readBytes(buf, 0, toRead); } catch (_:haxe.io.Eof) { break; }
				if (n <= 0) break;
				sock.output.writeFullBytes(buf, 0, n);
				sent += n;
				if (onProgress != null && (sent - lastCbBytes >= 131072 || sent >= fileSize))
				{
					lastCbBytes = sent;
					onProgress(sent / Math.max(1, fileSize));
				}
			}
			inp.close();
			inp = null;

			sock.output.writeFullBytes(suffix, 0, suffix.length);
			sock.output.flush();

			// parse HTTP status & response headers immediately instead of waiting on EOF
			var statusLine = sock.input.readLine();
			var stParts = statusLine.split(' ');
			var statusCode:Int = stParts.length >= 2 ? Std.parseInt(stParts[1]) : 0;
			var isChunked = false;
			var respLen = -1;
			while (true)
			{
				var hLine = sock.input.readLine();
				if (hLine.length == 0) break;
				var low = hLine.toLowerCase();
				if (low.startsWith('transfer-encoding:') && low.indexOf('chunked') >= 0) isChunked = true;
				else if (low.startsWith('content-length:'))
				{
					var cl = Std.parseInt(hLine.substr(15).trim());
					if (cl != null) respLen = cl;
				}
			}

			var bodyStr = '';
			if (isChunked || respLen < 0)
			{
				for (_ in 0...16)
				{
					var ln:String = null;
					try { ln = sock.input.readLine(); } catch (_:Dynamic) { break; }
					if (ln == null) break;
					var tr = ln.trim();
					if (tr.startsWith('https://')) { bodyStr = tr; break; }
					if (bodyStr.length < 512) bodyStr += tr + ' ';
				}
			}
			else if (respLen > 0)
			{
				var maxRead = Std.int(Math.min(respLen, 4096));
				var rbuf = Bytes.alloc(maxRead);
				var got = 0;
				while (got < maxRead)
				{
					var n = 0;
					try { n = sock.input.readBytes(rbuf, got, maxRead - got); } catch (_:Dynamic) { break; }
					if (n <= 0) break;
					got += n;
				}
				bodyStr = rbuf.sub(0, got).toString();
			}
			try { sock.close(); } catch (_:Dynamic) {}
			sock = null;

			if (statusCode < 200 || statusCode >= 300)
			{
				if (outErr != null)
				{
					var snippet = bodyStr.trim();
					if (snippet.length > 80) snippet = snippet.substr(0, 80);
					outErr.err = 'HTTP $statusCode' + (snippet.length > 0 ? ' ($snippet)' : '');
				}
				return null;
			}

			for (line in bodyStr.split('\n'))
			{
				var t = line.trim();
				if (t.startsWith('https://')) return t;
				var jsonUrlIdx = t.indexOf('"https://tmpfiles.org/');
				if (jsonUrlIdx < 0) jsonUrlIdx = t.indexOf('"http://tmpfiles.org/');
				if (jsonUrlIdx >= 0)
				{
					var sub = t.substr(jsonUrlIdx + 1);
					var qEnd = sub.indexOf('"');
					if (qEnd > 0)
					{
						var rawTmp = sub.substr(0, qEnd).replace('http://tmpfiles.org/', 'https://tmpfiles.org/');
						if (rawTmp.indexOf('https://tmpfiles.org/dl/') < 0)
							rawTmp = rawTmp.replace('https://tmpfiles.org/', 'https://tmpfiles.org/dl/');
						return rawTmp;
					}
				}
			}
			if (outErr != null) outErr.err = 'HTTP $statusCode without URL';
			return null;
		}
		catch (e:Dynamic)
		{
			if (inp != null) try { inp.close(); } catch (_:Dynamic) {}
			if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
			if (outErr != null) outErr.err = Std.string(e);
			return null;
		}
	}

	public static function openProgressiveStream(expectedBytes:Int, ?outErr:{err:String}):{id:String, url:String, putUrl:String, writeKey:String, statusCode:Int}
	{
		var origin = getRelayOrigin();
		if (origin.length == 0)
		{
			if (outErr != null) outErr.err = 'no relay origin';
			return null;
		}
		var parsed = parseHttpsUrl(origin + '/api/drop/stream/open');
		if (parsed == null)
		{
			if (outErr != null) outErr.err = 'bad relay origin';
			return null;
		}
		var sock:SslSocket = null;
		try
		{
			sock = new SslSocket();
			sock.verifyCert = false;
			try { sock.setHostname(parsed.host); } catch (_:Dynamic) {}
			sock.setTimeout(12.0);
			sock.connect(new Host(parsed.host), parsed.port);
			sock.setTimeout(15.0);

			var hostHdr = (parsed.port != 443) ? '${parsed.host}:${parsed.port}' : parsed.host;
			var tokenHdr = (dynamicDropToken.length > 0) ? ('X-Uli-Drop-Token: ' + dynamicDropToken + '\r\n') : '';
			var expHdr = (expectedBytes > 0) ? ('X-Uli-Expected-Bytes: ' + expectedBytes + '\r\n') : '';
			var req = 'POST ${parsed.path} HTTP/1.1\r\n'
				+ 'Host: $hostHdr\r\n'
				+ 'User-Agent: curl/8.7.1 (UliEngine)\r\n'
				+ 'Accept: application/json\r\n'
				+ tokenHdr
				+ expHdr
				+ 'Content-Length: 0\r\n'
				+ 'Connection: close\r\n\r\n';
			sock.output.writeString(req);
			sock.output.flush();

			var statusLine = sock.input.readLine();
			var stParts = statusLine.split(' ');
			var statusCode:Int = stParts.length >= 2 ? Std.parseInt(stParts[1]) : 0;
			var respLen = -1;
			while (true)
			{
				var hl = sock.input.readLine();
				if (hl.length == 0) break;
				var low = hl.toLowerCase();
				if (low.startsWith('content-length:'))
				{
					var cl = Std.parseInt(hl.substr(15).trim());
					if (cl != null) respLen = cl;
				}
			}
			var body = '';
			if (respLen > 0)
			{
				var maxR = Std.int(Math.min(respLen, 4096));
				var rb = Bytes.alloc(maxR);
				var got = 0;
				while (got < maxR)
				{
					var n = 0;
					try { n = sock.input.readBytes(rb, got, maxR - got); } catch (_:Dynamic) { break; }
					if (n <= 0) break;
					got += n;
				}
				body = rb.sub(0, got).toString();
			}
			try { sock.close(); } catch (_:Dynamic) {}
			sock = null;

			if (statusCode < 200 || statusCode >= 300)
			{
				if (outErr != null) outErr.err = 'HTTP $statusCode';
				return {id: '', url: '', putUrl: '', writeKey: '', statusCode: statusCode};
			}
			var parsedJson:Dynamic = haxe.Json.parse(body);
			var id:String = parsedJson != null && parsedJson.id != null ? Std.string(parsedJson.id) : '';
			var url:String = parsedJson != null && parsedJson.url != null ? Std.string(parsedJson.url) : '';
			var putUrl:String = parsedJson != null && parsedJson.putUrl != null ? Std.string(parsedJson.putUrl) : '';
			var writeKey:String = parsedJson != null && parsedJson.writeKey != null ? Std.string(parsedJson.writeKey) : '';
			if (id.length == 0 || !isAllowedDropUrl(url) || !isAllowedDropUrl(putUrl) || writeKey.length == 0)
			{
				if (outErr != null) outErr.err = 'invalid stream open response';
				return null;
			}
			return {id: id, url: url, putUrl: putUrl, writeKey: writeKey, statusCode: statusCode};
		}
		catch (e:Dynamic)
		{
			if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
			if (outErr != null) outErr.err = Std.string(e);
			return null;
		}
	}

	static function parseHttpsUrl(url:String):{host:String, port:Int, path:String}
	{
		if (url == null || !url.startsWith('https://')) return null;
		var rest = url.substr(8);
		var slash = rest.indexOf('/');
		var hostPort = slash >= 0 ? rest.substr(0, slash) : rest;
		var path = slash >= 0 ? rest.substr(slash) : '/';
		var colon = hostPort.indexOf(':');
		var host = colon >= 0 ? hostPort.substr(0, colon) : hostPort;
		var port = colon >= 0 ? Std.parseInt(hostPort.substr(colon + 1)) : 443;
		if (port == null || port <= 0) port = 443;
		return {host: host, port: port, path: path};
	}

	public static inline function writeU32BE(b:Bytes, pos:Int, val:Int)
	{
		b.set(pos, (val >>> 24) & 0xFF);
		b.set(pos + 1, (val >>> 16) & 0xFF);
		b.set(pos + 2, (val >>> 8) & 0xFF);
		b.set(pos + 3, val & 0xFF);
	}

	static inline function readU32BE(b:Bytes, pos:Int):Int
	{
		return (b.get(pos) << 24) | (b.get(pos + 1) << 16) | (b.get(pos + 2) << 8) | b.get(pos + 3);
	}
	#end
}

#if sys
class ProgressiveStreamWriter
{
	public var bytesSent(default, null):Int = 0;
	public var lastError(default, null):String = '';
	var _sock:SslSocket = null;
	var _buf:Bytes = null;
	var _bufLen:Int = 0;
	var _flushThreshold:Int = 131072;
	var _closed:Bool = false;

	public function new(putUrl:String, writeKey:String, chunkBytes:Int, timeoutSec:Int, dropToken:String)
	{
		_flushThreshold = (chunkBytes >= 16384 && chunkBytes <= 524288) ? chunkBytes : 131072;
		_buf = Bytes.alloc(_flushThreshold + 65536);
		var rest = putUrl.substr(8);
		var slash = rest.indexOf('/');
		var hostPort = slash >= 0 ? rest.substr(0, slash) : rest;
		var path = slash >= 0 ? rest.substr(slash) : '/';
		var colon = hostPort.indexOf(':');
		var host = colon >= 0 ? hostPort.substr(0, colon) : hostPort;
		var port = colon >= 0 ? Std.parseInt(hostPort.substr(colon + 1)) : 443;
		if (port == null || port <= 0) port = 443;

		_sock = new SslSocket();
		_sock.verifyCert = false;
		try { _sock.setHostname(host); } catch (_:Dynamic) {}
		_sock.setTimeout(12.0);
		_sock.connect(new Host(host), port);
		_sock.setTimeout(Math.max(30.0, timeoutSec));

		var hostHdr = (port != 443) ? '$host:$port' : host;
		var tokHdr = (dropToken != null && dropToken.length > 0) ? ('X-Uli-Drop-Token: ' + dropToken + '\r\n') : '';
		var hdr = 'POST $path HTTP/1.1\r\n'
			+ 'Host: $hostHdr\r\n'
			+ 'User-Agent: curl/8.7.1 (UliEngine)\r\n'
			+ tokHdr
			+ 'X-Uli-Write-Key: $writeKey\r\n'
			+ 'Content-Type: application/octet-stream\r\n'
			+ 'Transfer-Encoding: chunked\r\n'
			+ 'Connection: close\r\n\r\n';
		_sock.output.writeString(hdr);
		_sock.output.flush();
	}

	public function writeFrame(pkt:Bytes):Bool
	{
		if (_closed || _sock == null || pkt == null) return false;
		var frameLen:Int = 4 + pkt.length;
		if (_bufLen + frameLen > _buf.length)
		{
			if (!flush()) return false;
			if (frameLen > _buf.length)
			{
				var lenHdr = Bytes.alloc(4);
				OnlineCloudDrop.writeU32BE(lenHdr, 0, pkt.length);
				return writeHttpChunk(lenHdr, 4) && writeHttpChunk(pkt, pkt.length);
			}
		}
		OnlineCloudDrop.writeU32BE(_buf, _bufLen, pkt.length);
		_buf.blit(_bufLen + 4, pkt, 0, pkt.length);
		_bufLen += frameLen;
		if (_bufLen >= _flushThreshold)
			return flush();
		return true;
	}

	public function flush():Bool
	{
		if (_closed || _sock == null) return false;
		if (_bufLen <= 0) return true;
		var ok = writeHttpChunk(_buf, _bufLen);
		_bufLen = 0;
		return ok;
	}

	function writeHttpChunk(src:Bytes, len:Int):Bool
	{
		if (len <= 0) return true;
		try
		{
			var chHdr = StringTools.hex(len).toLowerCase() + '\r\n';
			_sock.output.writeString(chHdr);
			_sock.output.writeFullBytes(src, 0, len);
			_sock.output.writeString('\r\n');
			_sock.output.flush();
			bytesSent += len;
			return true;
		}
		catch (e:Dynamic)
		{
			lastError = Std.string(e);
			abort();
			return false;
		}
	}

	public function finish():Bool
	{
		if (_closed || _sock == null) return false;
		if (!flush()) return false;
		try
		{
			_sock.output.writeString('0\r\n\r\n');
			_sock.output.flush();
			var statusLine = _sock.input.readLine();
			var parts = statusLine.split(' ');
			var code:Int = parts.length >= 2 ? Std.parseInt(parts[1]) : 0;
			abort();
			if (code >= 200 && code < 300) return true;
			lastError = 'HTTP $code';
			return false;
		}
		catch (e:Dynamic)
		{
			lastError = Std.string(e);
			abort();
			return false;
		}
	}

	public function abort():Void
	{
		if (_closed) return;
		_closed = true;
		if (_sock != null)
		{
			try { _sock.close(); } catch (_:Dynamic) {}
			_sock = null;
		}
	}
}
#end
