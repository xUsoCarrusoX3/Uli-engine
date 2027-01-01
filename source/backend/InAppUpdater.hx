package backend;

import backend.UpdateChecker.UpdateCheckResult;
import haxe.Json;
import haxe.io.Bytes;
#if sys
import sys.FileSystem;
import sys.io.File;
import sys.io.Process;
import sys.thread.Mutex;
import sys.thread.Thread;
#end

using StringTools;

typedef UpdaterProgress =
{
	var active:Bool;
	var phase:String; // 'idle' | 'downloading' | 'extracting' | 'installing' | 'done' | 'error' | 'cancelled'
	var statusText:String;
	var percent:Int;
	var bytesDone:Float;
	var totalBytes:Float;
	var speedBps:Float;
	var error:String;
	var usingPatch:Bool;
}

#if (linux && cpp)
@:cppFileCode('#include <unistd.h>')
#end
class InAppUpdater
{
	#if sys
	static var _mutex:Mutex = new Mutex();
	static var _cancelled:Bool = false;
	#end

	static var _progress:UpdaterProgress = makeIdle();

	#if android
	static var _jniStartUpdate:Dynamic = null;
	static var _jniCancelUpdate:Dynamic = null;
	static var _jniGetStatus:Dynamic = null;
	static var _jniInitDone:Bool = false;

	static function ensureAndroidJni()
	{
		if (_jniInitDone) return;
		_jniInitDone = true;
		try
		{
			_jniStartUpdate = lime.system.JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'startAndroidSelfUpdate', '(Ljava/lang/String;)V');
			_jniCancelUpdate = lime.system.JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'cancelAndroidSelfUpdate', '()V');
			_jniGetStatus = lime.system.JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'getAndroidUpdateStatusJson', '()Ljava/lang/String;');
		}
		catch (e:Dynamic)
		{
			trace('[InAppUpdater] JNI bind error: $e');
		}
	}
	#end

	static function makeIdle():UpdaterProgress
	{
		return {
			active: false,
			phase: 'idle',
			statusText: '',
			percent: 0,
			bytesDone: 0,
			totalBytes: 0,
			speedBps: 0,
			error: '',
			usingPatch: false
		};
	}

	public static function canSelfUpdate(info:UpdateCheckResult):Bool
	{
		if (info == null) return false;
		#if (windows || linux || android)
		if (info.canUseDeltaPatch && info.patchDownloadUrl != null && info.patchDownloadUrl.startsWith('https://'))
			return true;
		return (info.directDownloadUrl != null && info.directDownloadUrl.startsWith('https://'));
		#else
		return false;
		#end
	}

	public static function getProgress():UpdaterProgress
	{
		#if android
		ensureAndroidJni();
		if (_jniGetStatus != null)
		{
			try
			{
				var raw:String = _jniGetStatus();
				if (raw != null && raw.length > 0)
				{
					var obj:Dynamic = Json.parse(raw);
					if (obj != null)
					{
						return {
							active: obj.active == true,
							phase: obj.phase != null ? Std.string(obj.phase) : 'idle',
							statusText: obj.statusText != null ? Std.string(obj.statusText) : '',
							percent: obj.percent != null ? Std.int(obj.percent) : 0,
							bytesDone: obj.bytesDone != null ? Std.parseFloat(Std.string(obj.bytesDone)) : 0,
							totalBytes: obj.totalBytes != null ? Std.parseFloat(Std.string(obj.totalBytes)) : 0,
							speedBps: obj.speedBps != null ? Std.parseFloat(Std.string(obj.speedBps)) : 0,
							error: obj.error != null ? Std.string(obj.error) : '',
							usingPatch: false
						};
					}
				}
			}
			catch (_:Dynamic) {}
		}
		return makeIdle();
		#elseif sys
		_mutex.acquire();
		var snap:UpdaterProgress = {
			active: _progress.active,
			phase: _progress.phase,
			statusText: _progress.statusText,
			percent: _progress.percent,
			bytesDone: _progress.bytesDone,
			totalBytes: _progress.totalBytes,
			speedBps: _progress.speedBps,
			error: _progress.error,
			usingPatch: _progress.usingPatch
		};
		_mutex.release();
		return snap;
		#else
		return makeIdle();
		#end
	}

	public static function cancel()
	{
		#if android
		ensureAndroidJni();
		if (_jniCancelUpdate != null)
		{
			try { _jniCancelUpdate(); } catch (_:Dynamic) {}
		}
		#elseif sys
		_mutex.acquire();
		_cancelled = true;
		_mutex.release();
		#end
	}

	inline public static function formatBytes(bytes:Float):String
		return CoolUtil.formatBytes(bytes);

	#if sys
	static function setProgress(fn:UpdaterProgress->Void)
	{
		_mutex.acquire();
		fn(_progress);
		_mutex.release();
	}

	static function isCancelled():Bool
	{
		_mutex.acquire();
		var c = _cancelled;
		_mutex.release();
		return c;
	}
	#end

	public static function startUpdate(info:UpdateCheckResult)
	{
		if (info == null) return;

		#if android
		ensureAndroidJni();
		if (_jniStartUpdate != null && info.directDownloadUrl != null && info.directDownloadUrl.startsWith('https://'))
		{
			try { _jniStartUpdate(info.directDownloadUrl); } catch (e:Dynamic) { trace('[InAppUpdater] Android start error: $e'); }
		}
		#elseif (windows || linux)
		var usePatch:Bool = info.canUseDeltaPatch && info.patchDownloadUrl != null && info.patchDownloadUrl.startsWith('https://');
		var targetUrl:String = usePatch ? info.patchDownloadUrl : info.directDownloadUrl;
		var fallbackUrl:String = usePatch ? info.fallbackPatchDownloadUrl : info.fallbackDownloadUrl;
		var expectedSha256:String = usePatch ? info.patchSha256 : info.downloadSha256;
		var assetName:String = usePatch ? info.patchAssetName : info.assetName;
		var expectedSize:Float = usePatch ? info.patchSizeBytes : info.downloadSizeBytes;
		if (targetUrl == null || !targetUrl.startsWith('https://'))
		{
			setProgress(p -> {
				p.active = false;
				p.phase = 'error';
				p.error = 'No direct download URL available for this platform.';
			});
			return;
		}

		_mutex.acquire();
		if (_progress.active)
		{
			_mutex.release();
			return;
		}
		_cancelled = false;
		_progress = {
			active: true,
			phase: 'downloading',
			statusText: usePatch ? 'Connecting to download Smart Delta Patch...' : 'Connecting to download Update...',
			percent: 0,
			bytesDone: 0,
			totalBytes: expectedSize,
			speedBps: 0,
			error: '',
			usingPatch: usePatch
		};
		_mutex.release();

		Thread.create(function()
		{
			#if windows
			runWindowsUpdateWorker(targetUrl, fallbackUrl, expectedSha256, assetName, expectedSize, usePatch);
			#else
			runLinuxUpdateWorker(targetUrl, fallbackUrl, expectedSha256, assetName, expectedSize, usePatch);
			#end
		});
		#end
	}

	#if (windows || linux)
	static function parseHttpsUrl(url:String):{host:String, port:Int, path:String}
	{
		if (url == null) return null;
		var u = url.trim();
		if (!u.startsWith('https://')) return null;
		var rest = u.substr(8);
		var slashIdx = rest.indexOf('/');
		var hostPort = (slashIdx >= 0) ? rest.substr(0, slashIdx) : rest;
		var path = (slashIdx >= 0) ? rest.substr(slashIdx) : '/';
		var colonIdx = hostPort.indexOf(':');
		var host = (colonIdx >= 0) ? hostPort.substr(0, colonIdx) : hostPort;
		var port = (colonIdx >= 0) ? Std.parseInt(hostPort.substr(colonIdx + 1)) : 443;
		if (port == null || port <= 0) port = 443;
		return {host: host, port: port, path: path};
	}

	static function deleteDirRecursive(dir:String)
	{
		if (!FileSystem.exists(dir)) return;
		try
		{
			for (entry in FileSystem.readDirectory(dir))
			{
				var full = dir + '/' + entry;
				if (FileSystem.isDirectory(full))
					deleteDirRecursive(full);
				else
					try { FileSystem.deleteFile(full); } catch (_:Dynamic) {}
			}
			FileSystem.deleteDirectory(dir);
		}
		catch (_:Dynamic) {}
	}

	static function downloadHttpsToFile(startUrl:String, destPath:String, expectedTotal:Float):{ok:Bool, error:String}
	{
		var curUrl = startUrl;
		for (_ in 0...7)
		{
			if (isCancelled()) return {ok: false, error: 'cancelled'};
			var parsed = parseHttpsUrl(curUrl);
			if (parsed == null) return {ok: false, error: 'Invalid HTTPS URL.'};

			var sock:sys.ssl.Socket = null;
			try
			{
				sock = new sys.ssl.Socket();
				sock.verifyCert = false;
				sock.setHostname(parsed.host);
				sock.setTimeout(15.0);
				sock.connect(new sys.net.Host(parsed.host), parsed.port);
				sock.handshake();

				var req = 'GET ${parsed.path} HTTP/1.1\r\n'
					+ 'Host: ${parsed.host}\r\n'
					+ 'User-Agent: UlisegasEngine/2.2\r\n'
					+ 'Accept: */*\r\n'
					+ 'Connection: close\r\n\r\n';
				var reqBytes = Bytes.ofString(req);
				sock.output.writeFullBytes(reqBytes, 0, reqBytes.length);
				sock.output.flush();

				var hdrBuf = new haxe.io.BytesBuffer();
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
				var headerStr = hdrBuf.getBytes().toString();
				var lines = headerStr.split('\r\n');
				if (lines.length == 0)
				{
					try { sock.close(); } catch (_:Dynamic) {}
					return {ok: false, error: 'Empty server response.'};
				}

				var statusParts = lines[0].split(' ');
				var statusCode = (statusParts.length >= 2) ? Std.parseInt(statusParts[1]) : 0;
				var location = '';
				var contentLength:Float = expectedTotal;
				var isChunked = false;

				for (i in 1...lines.length)
				{
					var ln = lines[i];
					var col = ln.indexOf(':');
					if (col <= 0) continue;
					var k = ln.substr(0, col).trim().toLowerCase();
					var v = ln.substr(col + 1).trim();
					if (k == 'location') location = v;
					else if (k == 'content-length')
					{
						var cl = Std.parseFloat(v);
						if (!Math.isNaN(cl) && cl > 0) contentLength = cl;
					}
					else if (k == 'transfer-encoding' && v.toLowerCase().indexOf('chunked') >= 0)
					{
						isChunked = true;
					}
				}

				if (statusCode == 301 || statusCode == 302 || statusCode == 303 || statusCode == 307 || statusCode == 308)
				{
					try { sock.close(); } catch (_:Dynamic) {}
					if (location.length == 0) return {ok: false, error: 'Redirect missing Location header.'};
					curUrl = location.startsWith('http') ? location : ('https://' + parsed.host + location);
					continue;
				}

				if (statusCode < 200 || statusCode >= 300)
				{
					try { sock.close(); } catch (_:Dynamic) {}
					return {ok: false, error: 'Server returned HTTP $statusCode.'};
				}

				var out = File.write(destPath, true);
				var buf = Bytes.alloc(32768);
				var received:Float = 0;
				var startTime = Sys.time();
				var lastTick:Float = startTime;

				inline function reportProg()
				{
					var now = Sys.time();
					if (now - lastTick >= 0.08 || (contentLength > 0 && received >= contentLength))
					{
						lastTick = now;
						var elapsed = Math.max(0.05, now - startTime);
						var spd = received / elapsed;
						var pct = (contentLength > 0) ? Std.int(Math.min(100, Math.round((received / contentLength) * 100))) : 0;
						setProgress(p -> {
							p.phase = 'downloading';
							p.bytesDone = received;
							p.totalBytes = contentLength;
							p.speedBps = spd;
							p.percent = pct;
							p.statusText = 'Downloading ${pct}% • ${formatBytes(received)} / ${formatBytes(contentLength)} • ${formatBytes(spd)}/s';
						});
					}
				}

				try
				{
					if (isChunked)
					{
						while (!isCancelled())
						{
							var sizeLine = sock.input.readLine().trim();
							var semi = sizeLine.indexOf(';');
							if (semi >= 0) sizeLine = sizeLine.substr(0, semi).trim();
							var chunkLen = Std.parseInt('0x' + sizeLine);
							if (chunkLen == null || chunkLen <= 0) break;
							var rem = chunkLen;
							while (rem > 0 && !isCancelled())
							{
								var want = rem < buf.length ? rem : buf.length;
								var got = sock.input.readBytes(buf, 0, want);
								if (got <= 0) break;
								out.writeFullBytes(buf, 0, got);
								received += got;
								rem -= got;
								reportProg();
							}
							sock.input.readLine(); // trailing CRLF
						}
					}
					else
					{
						while (!isCancelled())
						{
							var got = sock.input.readBytes(buf, 0, buf.length);
							if (got <= 0) break;
							out.writeFullBytes(buf, 0, got);
							received += got;
							reportProg();
							if (contentLength > 0 && received >= contentLength) break;
						}
					}
				}
				catch (_:haxe.io.Eof) {}

				out.flush();
				out.close();
				try { sock.close(); } catch (_:Dynamic) {}

				if (isCancelled())
				{
					try { FileSystem.deleteFile(destPath); } catch (_:Dynamic) {}
					return {ok: false, error: 'cancelled'};
				}

				if (received < 1024 * 256)
					return {ok: false, error: 'Downloaded file was incomplete (${formatBytes(received)}).'};

				return {ok: true, error: ''};
			}
			catch (e:Dynamic)
			{
				if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
				return {ok: false, error: 'Network error: $e'};
			}
		}
		return {ok: false, error: 'Too many redirects.'};
	}

	static function extractZipNative(zipPath:String, extractDir:String):{ok:Bool, error:String}
	{
		try
		{
			var fin = File.read(zipPath, true);
			var entries = haxe.zip.Reader.readZip(fin);
			fin.close();

			var total:Int = entries.length;
			var done = 0;
			var lastTick:Float = 0;

			for (entry in entries)
			{
				if (isCancelled()) return {ok: false, error: 'cancelled'};
				var rawName:String = entry.fileName;
				if (rawName == null || rawName.length == 0)
				{
					done++;
					continue;
				}
				var norm = rawName.replace('\\', '/');
				while (norm.startsWith('/')) norm = norm.substr(1);
				if (norm.length == 0 || norm.indexOf('..') >= 0 || norm.indexOf(':') >= 0)
				{
					done++;
					continue;
				}

				var outPath = #if windows (extractDir + '\\' + norm.replace('/', '\\')) #else (extractDir + '/' + norm) #end;
				if (norm.endsWith('/'))
				{
					var sep = #if windows '\\' #else '/' #end;
					var dirPath = outPath.endsWith(sep) ? outPath.substr(0, outPath.length - 1) : outPath;
					ensureParentDir(dirPath + sep + 'dummy');
					done++;
					continue;
				}

				ensureParentDir(outPath);
				var data = haxe.zip.Reader.unzip(entry);
				File.saveBytes(outPath, data);
				done++;

				var now = Sys.time();
				if (now - lastTick >= 0.06 || done == total)
				{
					lastTick = now;
					var pct = total > 0 ? Std.int(Math.min(100, Math.round((done / total) * 100))) : 100;
					setProgress(p -> {
						p.phase = 'extracting';
						p.percent = pct;
						p.statusText = 'Extracting update ${pct}% ($done / $total files)...';
					});
				}
			}
			return {ok: true, error: ''};
		}
		catch (e:Dynamic)
		{
			return {ok: false, error: 'ZIP extract failed: $e'};
		}
	}

	static function ensureParentDir(filePath:String)
	{
		#if windows
		var norm = filePath.replace('/', '\\');
		var lastSlash = norm.lastIndexOf('\\');
		if (lastSlash <= 0) return;
		var dir = norm.substr(0, lastSlash);
		if (FileSystem.exists(dir)) return;

		var parts = dir.split('\\');
		var cur = '';
		for (i in 0...parts.length)
		{
			var seg = parts[i];
			if (seg.length == 0) continue;
			cur = (cur.length == 0) ? seg : (cur + '\\' + seg);
			if (cur.endsWith(':')) continue;
			if (!FileSystem.exists(cur))
			{
				try { FileSystem.createDirectory(cur); } catch (_:Dynamic) {}
			}
		}
		#else
		var norm = filePath.replace('\\', '/');
		var lastSlash = norm.lastIndexOf('/');
		if (lastSlash < 0) return;
		var dir = norm.substr(0, lastSlash);
		if (dir.length == 0 || FileSystem.exists(dir)) return;

		var parts = dir.split('/');
		var cur = dir.startsWith('/') ? '/' : '';
		for (i in 0...parts.length)
		{
			var seg = parts[i];
			if (seg.length == 0) continue;
			cur = (cur.length == 0 || cur == '/') ? (cur + seg) : (cur + '/' + seg);
			if (!FileSystem.exists(cur))
			{
				try { FileSystem.createDirectory(cur); } catch (_:Dynamic) {}
			}
		}
		#end
	}

	static function hasExtractedContent(dir:String):Bool
	{
		if (!FileSystem.exists(dir)) return false;
		try
		{
			return FileSystem.readDirectory(dir).length > 0;
		}
		catch (_:Dynamic)
		{
			return false;
		}
	}

	static function resetExtractDir(dir:String)
	{
		deleteDirRecursive(dir);
		try { FileSystem.createDirectory(dir); } catch (_:Dynamic) {}
	}

	static function verifyFileSha256(filePath:String, expectedHex:String):Bool
	{
		var exp:String = (expectedHex != null) ? expectedHex.trim().toLowerCase() : '';
		if (exp.length < 64 || !FileSystem.exists(filePath)) return true;
		var actual:String = '';
		try
		{
			#if linux
			var p = new Process('sha256sum', [filePath]);
			var out = p.stdout.readAll().toString().trim();
			var rc = p.exitCode(true);
			p.close();
			if (rc == 0 && out.length >= 64)
				actual = out.substr(0, 64).toLowerCase();
			#elseif windows
			var p = new Process('certutil', ['-hashfile', filePath, 'SHA256']);
			var out = p.stdout.readAll().toString();
			var rc = p.exitCode(true);
			p.close();
			if (rc == 0)
			{
				for (ln in out.split('\n'))
				{
					var clean = ln.replace(' ', '').replace('\r', '').trim().toLowerCase();
					if (clean.length == 64 && ~/^[0-9a-f]{64}$/.match(clean))
					{
						actual = clean;
						break;
					}
				}
			}
			#end
		}
		catch (_:Dynamic) {}
		if (actual.length < 64)
		{
			try
			{
				var sz = FileSystem.stat(filePath).size;
				if (sz > 0 && sz < 134217728)
					actual = haxe.crypto.Sha256.make(File.getBytes(filePath)).toHex().toLowerCase();
				else
					return true;
			}
			catch (_:Dynamic) { return true; }
		}
		return actual == exp;
	}

	static function downloadWithMirrors(primaryUrl:String, fallbackUrl:String, destPath:String, expectedSize:Float, expectedSha256:String):{ok:Bool, error:String}
	{
		var mirrors:Array<String> = [];
		if (primaryUrl != null && primaryUrl.trim().startsWith('https://')) mirrors.push(primaryUrl.trim());
		if (fallbackUrl != null && fallbackUrl.trim().startsWith('https://') && fallbackUrl.trim() != primaryUrl) mirrors.push(fallbackUrl.trim());
		var lastRes:{ok:Bool, error:String} = {ok: false, error: 'No valid download URL.'};
		for (idx in 0...mirrors.length)
		{
			if (isCancelled()) return {ok: false, error: 'cancelled'};
			if (idx > 0)
			{
				setProgress(p -> {
					p.phase = 'downloading';
					p.percent = 0;
					p.bytesDone = 0;
					p.speedBps = 0;
					p.statusText = 'Mirror failed — retrying backup mirror...';
				});
			}
			try { if (FileSystem.exists(destPath)) FileSystem.deleteFile(destPath); } catch (_:Dynamic) {}
			lastRes = downloadHttpsToFile(mirrors[idx], destPath, expectedSize);
			if (!lastRes.ok)
			{
				if (lastRes.error == 'cancelled') return lastRes;
				trace('[InAppUpdater] Mirror ${idx + 1} failed: ${lastRes.error}');
				continue;
			}
			if (!verifyFileSha256(destPath, expectedSha256))
			{
				try { if (FileSystem.exists(destPath)) FileSystem.deleteFile(destPath); } catch (_:Dynamic) {}
				lastRes = {ok: false, error: 'SHA-256 verification failed.'};
				trace('[InAppUpdater] Mirror ${idx + 1} SHA-256 mismatch');
				continue;
			}
			return {ok: true, error: ''};
		}
		return lastRes;
	}

	#if linux
	static function shQuote(s:String):String
	{
		if (s == null) return "''";
		return "'" + s.replace("'", "'\\''") + "'";
	}

	static function extractLinuxTarWithFallback(archivePath:String, extractDir:String):{ok:Bool, error:String}
	{
		var errTxt = '';
		var exitCode = -1;
		try
		{
			var proc = new Process('tar', ['-xf', archivePath, '-C', extractDir]);
			exitCode = proc.exitCode(true);
			try { errTxt = proc.stderr.readAll().toString().trim(); } catch (_:Dynamic) {}
			proc.close();
			if (exitCode == 0 && hasExtractedContent(extractDir)) return {ok: true, error: ''};
		}
		catch (e:Dynamic)
		{
			errTxt = Std.string(e);
		}
		resetExtractDir(extractDir);
		try
		{
			var pyCode = 'import sys,tarfile; tarfile.open(sys.argv[1],"r:xz").extractall(sys.argv[2])';
			var pp = new Process('python3', ['-c', pyCode, archivePath, extractDir]);
			var rc = pp.exitCode(true);
			pp.close();
			if (rc == 0 && hasExtractedContent(extractDir)) return {ok: true, error: ''};
			resetExtractDir(extractDir);
		}
		catch (_:Dynamic) {}
		return {ok: false, error: errTxt.length > 0 ? errTxt : 'tar exited with code $exitCode'};
	}

	static function runLinuxUpdateWorker(url:String, fallbackUrl:String, expectedSha256:String, assetName:String, expectedSize:Float, usePatch:Bool)
	{
		try
		{
			var exePath = Sys.programPath();
			var appDir = haxe.io.Path.directory(exePath);
			if (appDir == null || appDir.length == 0) appDir = Sys.getCwd();
			appDir = appDir.replace('\\', '/');
			if (appDir.length > 1 && appDir.endsWith('/')) appDir = appDir.substr(0, appDir.length - 1);

			var stageDir = appDir + '/.update_stage';
			deleteDirRecursive(stageDir);
			FileSystem.createDirectory(stageDir);

			var hintStr = ((assetName != null ? assetName : '') + ' ' + url + ' ' + (fallbackUrl != null ? fallbackUrl : '')).toLowerCase();
			var isZipArchive = hintStr.indexOf('.zip') >= 0;
			var archivePath = stageDir + (isZipArchive ? '/update.zip' : '/update.tar.xz');
			var extractDir = stageDir + '/extracted';
			FileSystem.createDirectory(extractDir);

			var dl = downloadWithMirrors(url, fallbackUrl, archivePath, expectedSize, expectedSha256);
			if (!dl.ok)
			{
				deleteDirRecursive(stageDir);
				setProgress(p -> {
					p.active = false;
					p.phase = (dl.error == 'cancelled') ? 'cancelled' : 'error';
					p.statusText = (dl.error == 'cancelled') ? 'Update cancelled.' : 'Download failed.';
					p.error = (dl.error == 'cancelled') ? '' : dl.error;
				});
				return;
			}

			setProgress(p -> {
				p.phase = 'extracting';
				p.percent = isZipArchive ? 0 : 100;
				p.statusText = 'Extracting update package (preserving mods & saves)...';
			});

			var extRes = isZipArchive
				? extractZipNative(archivePath, extractDir)
				: extractLinuxTarWithFallback(archivePath, extractDir);

			if (isCancelled() || extRes.error == 'cancelled')
			{
				deleteDirRecursive(stageDir);
				setProgress(p -> {
					p.active = false;
					p.phase = 'cancelled';
					p.statusText = 'Update cancelled.';
				});
				return;
			}

			if (!extRes.ok)
			{
				deleteDirRecursive(stageDir);
				setProgress(p -> {
					p.active = false;
					p.phase = 'error';
					p.statusText = 'Failed to extract update archive.';
					p.error = extRes.error;
				});
				return;
			}

			var srcRoot = extractDir;
			if (FileSystem.exists(extractDir + '/UliEngine') && FileSystem.isDirectory(extractDir + '/UliEngine'))
				srcRoot = extractDir + '/UliEngine';
			else if (FileSystem.exists(extractDir + '/UlisegasEngine') && FileSystem.isDirectory(extractDir + '/UlisegasEngine'))
				srcRoot = extractDir + '/UlisegasEngine';

			var tempBase = Sys.getEnv('TMPDIR');
			if (tempBase == null || tempBase.trim().length == 0 || !FileSystem.exists(tempBase))
				tempBase = '/tmp';
			tempBase = tempBase.replace('\\', '/');
			if (tempBase.length > 1 && tempBase.endsWith('/')) tempBase = tempBase.substr(0, tempBase.length - 1);

			var myPid:Int = 0;
			#if (linux && cpp)
			try { myPid = untyped __cpp__('(int)getpid()'); } catch (_:Dynamic) {}
			#end
			var shPath = tempBase + '/uli_apply_update_' + myPid + '.sh';
			var curExeName = haxe.io.Path.withoutDirectory(exePath);
			if (curExeName == null || curExeName.length == 0) curExeName = 'UliEngine';

			var shContent = '#!/bin/sh\n'
				+ 'SRC=' + shQuote(srcRoot) + '\n'
				+ 'APP=' + shQuote(appDir) + '\n'
				+ 'STAGE=' + shQuote(stageDir) + '\n'
				+ 'PID=' + Std.string(myPid) + '\n'
				+ 'OLDEXE=' + shQuote(curExeName) + '\n'
				+ 'if [ "$$PID" -gt 0 ]; then\n'
				+ '  i=0\n'
				+ '  while kill -0 "$$PID" 2>/dev/null && [ "$$i" -lt 60 ]; do\n'
				+ '    sleep 0.5\n'
				+ '    i=$$((i + 1))\n'
				+ '  done\n'
				+ 'fi\n'
				+ 'rm -rf "$$SRC/mods" "$$SRC/modsCache" "$$SRC/modsBackup" "$$SRC/crash" "$$SRC/logs" "$$SRC/replays" "$$SRC/modsList.txt" "$$SRC/starRatingsCache.json" "$$SRC/changelog_cache.md" "$$SRC/.update_stage"\n'
				+ 'if [ -f "$$SRC/UliEngine" ]; then\n'
				+ '  chmod +x "$$SRC/UliEngine" 2>/dev/null || true\n'
				+ '  mv -f "$$SRC/UliEngine" "$$APP/UliEngine" 2>/dev/null || cp -f "$$SRC/UliEngine" "$$APP/UliEngine"\n'
				+ '  chmod +x "$$APP/UliEngine" 2>/dev/null || true\n'
				+ 'fi\n'
				+ 'cp -af "$$SRC/." "$$APP/" 2>/dev/null || cp -rf "$$SRC/." "$$APP/"\n'
				+ 'chmod +x "$$APP/UliEngine" 2>/dev/null || true\n'
				+ 'LAUNCH="$$APP/UliEngine"\n'
				+ '[ -x "$$LAUNCH" ] || LAUNCH="$$APP/$$OLDEXE"\n'
				+ 'rm -rf "$$STAGE"\n'
				+ 'cd "$$APP" && (setsid -f "$$LAUNCH" </dev/null >/dev/null 2>&1 || nohup "$$LAUNCH" </dev/null >/dev/null 2>&1 &)\n'
				+ 'rm -f "$$0"\n';
			File.saveContent(shPath, shContent);
			try { Sys.command('chmod 755 ' + shQuote(shPath)); } catch (_:Dynamic) {}

			setProgress(p -> {
				p.phase = 'installing';
				p.statusText = 'Installing & restarting Uli Engine...';
			});

			Sys.command('sh -c ' + shQuote('nohup sh ' + shQuote(shPath) + ' </dev/null >/dev/null 2>&1 &'));
			Sys.sleep(0.25);
			CrashRecoveryUtil.markCleanExit();
			Sys.exit(0);
		}
		catch (e:Dynamic)
		{
			setProgress(p -> {
				p.active = false;
				p.phase = 'error';
				p.statusText = 'Update error.';
				p.error = Std.string(e);
			});
		}
	}
	#end

	#if windows
	static function extractPlainTarWithSystemTar(tarFile:String, extractDir:String):Bool
	{
		if (!FileSystem.exists(tarFile)) return false;
		try
		{
			var p = new Process('tar', ['-xf', tarFile, '-C', extractDir]);
			var c = p.exitCode(true);
			p.close();
			return c == 0 && hasExtractedContent(extractDir);
		}
		catch (_:Dynamic)
		{
			return false;
		}
	}

	static function extractTarArchiveWithFallback(archivePath:String, extractDir:String):{ok:Bool, error:String}
	{
		var stageParent = haxe.io.Path.directory(archivePath);
		var tarFile = stageParent + '\\update.tar';
		var errTxt = '';
		var exitCode = -1;

		// Windows built-in bsdtar (works natively on Windows 11 22H2+ with liblzma)
		try
		{
			var proc = new Process('tar', ['-xf', archivePath, '-C', extractDir]);
			exitCode = proc.exitCode(true);
			try { errTxt = proc.stderr.readAll().toString().trim(); } catch (_:Dynamic) {}
			proc.close();
			if (exitCode == 0 && hasExtractedContent(extractDir)) return {ok: true, error: ''};
		}
		catch (e:Dynamic)
		{
			errTxt = Std.string(e);
		}
		resetExtractDir(extractDir);

		// standalone xz.exe + Windows built-in tar
		// Windows 10 bsdtar unpacks plain.tar natively; only.xz decompression is missing
		var xzCandidates:Array<String> = [
			'C:\\Program Files\\Git\\ucrt64\\bin\\xz.exe',
			'C:\\Program Files\\Git\\mingw64\\bin\\xz.exe',
			'C:\\Program Files\\Git\\usr\\bin\\xz.exe',
			'C:\\Program Files (x86)\\Git\\ucrt64\\bin\\xz.exe',
			'C:\\Program Files (x86)\\Git\\mingw64\\bin\\xz.exe',
			'C:\\Program Files (x86)\\Git\\usr\\bin\\xz.exe',
			'C:\\msys64\\ucrt64\\bin\\xz.exe',
			'C:\\msys64\\mingw64\\bin\\xz.exe',
			'C:\\msys64\\usr\\bin\\xz.exe',
			'C:\\ProgramData\\chocolatey\\bin\\xz.exe',
			'xz'
		];
		for (xzBin in xzCandidates)
		{
			if (xzBin != 'xz' && !FileSystem.exists(xzBin)) continue;
			try
			{
				if (FileSystem.exists(tarFile)) try { FileSystem.deleteFile(tarFile); } catch (_:Dynamic) {}
				var xp = new Process(xzBin, ['-d', '-k', '-f', archivePath]);
				var xc = xp.exitCode(true);
				xp.close();
				if (xc == 0 && FileSystem.exists(tarFile))
				{
					var ok = extractPlainTarWithSystemTar(tarFile, extractDir);
					try { FileSystem.deleteFile(tarFile); } catch (_:Dynamic) {}
					if (ok) return {ok: true, error: ''};
					resetExtractDir(extractDir);
				}
			}
			catch (_:Dynamic) {}
		}

		// 3. 7-Zip / NanaZip / PeaZip (installed or in PATH)
		var localApp = Sys.getEnv('LOCALAPPDATA');
		var userProf = Sys.getEnv('USERPROFILE');
		var sevenZPaths:Array<String> = [
			'C:\\Program Files\\7-Zip\\7z.exe',
			'C:\\Program Files (x86)\\7-Zip\\7z.exe',
			'C:\\Program Files\\PeaZip\\res\\bin\\7z\\7z.exe',
			'C:\\Program Files (x86)\\PeaZip\\res\\bin\\7z\\7z.exe',
			'C:\\ProgramData\\chocolatey\\bin\\7z.exe'
		];
		if (localApp != null && localApp.trim().length > 0)
			sevenZPaths.push(localApp.trim() + '\\Microsoft\\WindowsApps\\nanazipc.exe');
		if (userProf != null && userProf.trim().length > 0)
			sevenZPaths.push(userProf.trim() + '\\scoop\\shims\\7z.exe');
		sevenZPaths.push('7z');

		for (sz in sevenZPaths)
		{
			if (sz != '7z' && !FileSystem.exists(sz)) continue;
			try
			{
				if (FileSystem.exists(tarFile)) try { FileSystem.deleteFile(tarFile); } catch (_:Dynamic) {}
				var p1 = new Process(sz, ['x', archivePath, '-o' + stageParent, '-y']);
				var c1 = p1.exitCode(true);
				p1.close();
				if (c1 == 0 && FileSystem.exists(tarFile))
				{
					var p2 = new Process(sz, ['x', tarFile, '-o' + extractDir, '-y']);
					var c2 = p2.exitCode(true);
					p2.close();
					var ok = (c2 == 0 && hasExtractedContent(extractDir)) || extractPlainTarWithSystemTar(tarFile, extractDir);
					try { FileSystem.deleteFile(tarFile); } catch (_:Dynamic) {}
					if (ok) return {ok: true, error: ''};
					resetExtractDir(extractDir);
				}
			}
			catch (_:Dynamic) {}
		}

		// WinRAR (handles.tar.xz directly in one silent pass via -ibck)
		var winrarPaths:Array<String> = [
			'C:\\Program Files\\WinRAR\\WinRAR.exe',
			'C:\\Program Files (x86)\\WinRAR\\WinRAR.exe',
			'WinRAR'
		];
		var extractDirSlash = extractDir.endsWith('\\') ? extractDir : (extractDir + '\\');
		for (wr in winrarPaths)
		{
			if (wr != 'WinRAR' && !FileSystem.exists(wr)) continue;
			try
			{
				var wp = new Process(wr, ['x', '-ibck', '-y', archivePath, extractDirSlash]);
				var wc = wp.exitCode(true);
				wp.close();
				if (wc == 0 && hasExtractedContent(extractDir)) return {ok: true, error: ''};
				resetExtractDir(extractDir);
			}
			catch (_:Dynamic) {}
		}

		// python 3 stdlib tarfile + lzma fallback
		var pyCmds:Array<{exe:String, prefix:Array<String>}> = [
			{exe: 'python', prefix: []},
			{exe: 'py', prefix: ['-3']}
		];
		var pyCode = 'import sys,tarfile; tarfile.open(sys.argv[1],"r:xz").extractall(sys.argv[2])';
		for (pc in pyCmds)
		{
			try
			{
				var args = pc.prefix.concat(['-c', pyCode, archivePath, extractDir]);
				var pp = new Process(pc.exe, args);
				var rc = pp.exitCode(true);
				pp.close();
				if (rc == 0 && hasExtractedContent(extractDir)) return {ok: true, error: ''};
				resetExtractDir(extractDir);
			}
			catch (_:Dynamic) {}
		}

		if (errTxt.toLowerCase().indexOf('xz') >= 0)
			return {ok: false, error: 'Windows 10 built-in tar cannot unpack .tar.xz (install 7-Zip or WinRAR, or click GitHub to download manually).'};
		return {ok: false, error: errTxt.length > 0 ? errTxt : 'tar exited with code $exitCode'};
	}

	static function runWindowsUpdateWorker(url:String, fallbackUrl:String, expectedSha256:String, assetName:String, expectedSize:Float, usePatch:Bool)
	{
		try
		{
			var exePath = Sys.programPath();
			var appDir = haxe.io.Path.directory(exePath);
			if (appDir == null || appDir.length == 0) appDir = Sys.getCwd();
			appDir = appDir.replace('/', '\\');
			if (appDir.endsWith('\\')) appDir = appDir.substr(0, appDir.length - 1);

			var stageDir = appDir + '\\.update_stage';
			deleteDirRecursive(stageDir);
			FileSystem.createDirectory(stageDir);

			var hintStr = ((assetName != null ? assetName : '') + ' ' + url + ' ' + (fallbackUrl != null ? fallbackUrl : '')).toLowerCase();
			var isZipArchive = hintStr.indexOf('.zip') >= 0;
			var archivePath = stageDir + (isZipArchive ? '\\update.zip' : '\\update.tar.xz');
			var extractDir = stageDir + '\\extracted';
			FileSystem.createDirectory(extractDir);

			var dl = downloadWithMirrors(url, fallbackUrl, archivePath, expectedSize, expectedSha256);
			if (!dl.ok)
			{
				deleteDirRecursive(stageDir);
				setProgress(p -> {
					p.active = false;
					p.phase = (dl.error == 'cancelled') ? 'cancelled' : 'error';
					p.statusText = (dl.error == 'cancelled') ? 'Update cancelled.' : 'Download failed.';
					p.error = (dl.error == 'cancelled') ? '' : dl.error;
				});
				return;
			}

			setProgress(p -> {
				p.phase = 'extracting';
				p.percent = isZipArchive ? 0 : 100;
				p.statusText = 'Extracting update package (preserving mods & saves)...';
			});

			var extRes = isZipArchive
				? extractZipNative(archivePath, extractDir)
				: extractTarArchiveWithFallback(archivePath, extractDir);

			if (isCancelled() || extRes.error == 'cancelled')
			{
				deleteDirRecursive(stageDir);
				setProgress(p -> {
					p.active = false;
					p.phase = 'cancelled';
					p.statusText = 'Update cancelled.';
				});
				return;
			}

			if (!extRes.ok)
			{
				deleteDirRecursive(stageDir);
				setProgress(p -> {
					p.active = false;
					p.phase = 'error';
					p.statusText = 'Failed to extract update archive.';
					p.error = extRes.error;
				});
				return;
			}

			var srcRoot = extractDir;
			if (FileSystem.exists(extractDir + '\\UliEngine'))
				srcRoot = extractDir + '\\UliEngine';
			else if (FileSystem.exists(extractDir + '\\UlisegasEngine'))
				srcRoot = extractDir + '\\UlisegasEngine';
			var curExeName = haxe.io.Path.withoutDirectory(exePath);
			if (curExeName == null || curExeName.length == 0) curExeName = 'UliEngine.exe';

			// .update_stage, migrate legacy UlisegasEngine.exe
			var tempBase = Sys.getEnv('TEMP');
			if (tempBase == null || tempBase.trim().length == 0 || !FileSystem.exists(tempBase))
				tempBase = stageDir;
			tempBase = tempBase.replace('/', '\\');
			if (tempBase.endsWith('\\')) tempBase = tempBase.substr(0, tempBase.length - 1);

			var batPath = tempBase + '\\uli_apply_update.bat';
			var vbsPath = tempBase + '\\uli_launch_update.vbs';
			var batContent = '@echo off\r\n'
				+ 'chcp 65001 >NUL 2>&1\r\n'
				+ 'setlocal\r\n'
				+ 'set "SRC=' + srcRoot + '"\r\n'
				+ 'set "APP=' + appDir + '"\r\n'
				+ 'set "STAGE=' + stageDir + '"\r\n'
				+ 'set "OLDEXE=' + curExeName + '"\r\n'
				+ 'set "LAUNCHEXE=UliEngine.exe"\r\n'
				+ 'set "VBS=' + vbsPath + '"\r\n'
				+ 'set RETRIES=0\r\n'
				+ ':waitloop\r\n'
				+ 'tasklist /FI "IMAGENAME eq %OLDEXE%" 2>NUL | find /I "%OLDEXE%" >NUL\r\n'
				+ 'if %ERRORLEVEL%==0 (\r\n'
				+ '  set /a RETRIES+=1\r\n'
				+ '  if %RETRIES% LSS 30 (\r\n'
				+ '    ping -n 2 127.0.0.1 >NUL\r\n'
				+ '    goto waitloop\r\n'
				+ '  )\r\n'
				+ ')\r\n'
				+ 'if exist "%SRC%\\UlisegasEngine.exe" if not exist "%SRC%\\UliEngine.exe" ren "%SRC%\\UlisegasEngine.exe" "UliEngine.exe" >NUL 2>&1\r\n'
				+ 'robocopy "%SRC%" "%APP%" /E /IS /IT /R:5 /W:1 /NFL /NDL /NJH /NJS /XD "mods" "modsCache" "modsBackup" "crash" ".update_stage" /XF "modsList.txt" >NUL 2>&1\r\n'
				+ 'if exist "%APP%\\plugins\\plugins.dat" del /f /q "%APP%\\plugins\\plugins.dat" >NUL 2>&1\r\n'
				+ 'if exist "%APP%\\UliEngine.exe" (\r\n'
				+ '  if exist "%APP%\\UlisegasEngine.exe" del /f /q "%APP%\\UlisegasEngine.exe" >NUL 2>&1\r\n'
				+ '  set "LAUNCHEXE=UliEngine.exe"\r\n'
				+ ') else (\r\n'
				+ '  set "LAUNCHEXE=%OLDEXE%"\r\n'
				+ ')\r\n'
				+ 'rmdir /s /q "%STAGE%" >NUL 2>&1\r\n'
				+ 'start "" /D "%APP%" "%APP%\\%LAUNCHEXE%"\r\n'
				+ 'del /f /q "%VBS%" >NUL 2>&1\r\n'
				+ '(goto) 2>NUL & del /f /q "%~f0" & exit 0\r\n';
			File.saveContent(batPath, batContent);

			var escapedBatForVbs = batPath.replace('"', '""');
			var vbsContent = 'Set sh = CreateObject("WScript.Shell")\r\n'
				+ 'sh.Run Chr(34) & "' + escapedBatForVbs + '" & Chr(34), 0, False\r\n';
			File.saveContent(vbsPath, vbsContent);

			setProgress(p -> {
				p.phase = 'installing';
				p.statusText = 'Installing & restarting Uli Engine...';
			});

			// launch via GUI-subsystem wscript.exe (window style 0 = hidden, zero CMD window left open)
			var launchedSilently = false;
			try
			{
				new Process('wscript.exe', ['//B', '//NoLogo', vbsPath]);
				launchedSilently = true;
			}
			catch (_:Dynamic) {}

			if (!launchedSilently)
			{
				// fallback if Windows script host is disabled: start hidden/minimized cmd /c that terminates
				Sys.command('start /min "" cmd.exe /c "' + batPath + '"');
			}
			Sys.sleep(0.25);
			CrashRecoveryUtil.markCleanExit();
			Sys.exit(0);
		}
		catch (e:Dynamic)
		{
			setProgress(p -> {
				p.active = false;
				p.phase = 'error';
				p.statusText = 'Update error.';
				p.error = Std.string(e);
			});
		}
	}
	#end
	#end
}
