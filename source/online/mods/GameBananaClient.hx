package online.mods;

import haxe.Json;
import haxe.io.Bytes;
import haxe.io.BytesBuffer;
import openfl.display.BitmapData;
#if sys
import sys.FileSystem;
import sys.io.File;
import sys.net.Host;
import sys.net.Socket as PlainSocket;
import sys.ssl.Socket as SslSocket;
import sys.thread.Mutex;
import sys.thread.Thread;
#end

using StringTools;

typedef GBModSummary =
{
	var id:Int;
	var name:String;
	var profileUrl:String;
	var thumbUrl:String;
	var category:String;
	var version:String;
	var likes:Int;
}

typedef GBDownloadFile =
{
	var name:String;
	var description:String;
	var url:String;
	var size:Float;
	var supported:Bool;
}

typedef GBAltSource =
{
	var description:String;
	var url:String;
}

typedef GBDriveFolderEntry =
{
	var id:String;
	var name:String;
	var url:String;
	var isFolder:Bool;
	var supported:Bool;
}

typedef GBDownloadPage =
{
	var trashed:Bool;
	var withheld:Bool;
	var files:Array<GBDownloadFile>;
	var altSources:Array<GBAltSource>;
}

typedef GBCategoryOption =
{
	var label:String;
	var id:Int; // 0 = All (Subfeed)
}

class GBDownloadTask
{
	public var id:String;
	public var url:String;
	public var fileName:String;
	public var modTitle:String;
	public var modUrl:String;

	public var phase:String = 'Connecting...';
	public var got:Float = 0;
	public var total:Float = 0;
	public var speedBps:Float = 0;
	public var etaSec:Float = -1;
	public var progress:Float = 0; // 0..1

	public var done:Bool = false;
	public var ok:Bool = false;
	public var error:String = '';
	public var folderName:String = '';
	public var cancelled:Bool = false;
	public var dismissed:Bool = false;
	public var saveExternalUrl:Bool = false;
	public var finishStamp:Float = 0;

	public var onInstalled:String->Void = null;
	public var onFailed:String->Void = null;

	public function new(url:String, fileName:String, modTitle:String, modUrl:String, ?onInstalled:String->Void, ?onFailed:String->Void)
	{
		this.id = url + '_' + Std.int(haxe.Timer.stamp() * 1000);
		this.url = url;
		this.fileName = (fileName != null && fileName.trim().length > 0) ? fileName.trim() : 'mod.zip';
		this.modTitle = (modTitle != null && modTitle.trim().length > 0) ? modTitle.trim() : this.fileName;
		this.modUrl = modUrl != null ? modUrl : '';
		this.onInstalled = onInstalled;
		this.onFailed = onFailed;
	}

	public function cancel()
	{
		if (done)
		{
			dismissed = true;
			return;
		}
		cancelled = true;
		phase = 'Cancelling...';
	}

	public function isActive():Bool
	{
		return !done;
	}
}

class GameBananaClient
{
	public static inline final GAME_ID:Int = 8694; // Friday Night Funkin'
	public static inline final MOD_URL_PREFIX:String = 'https://gamebanana.com/mods/';

	// Real verified GameBanana FNF category IDs (queried live from apiv11/Mod/Categories)
	public static final CATEGORIES:Array<GBCategoryOption> = [
		{label: 'All', id: 0},
		{label: 'Skins', id: 43788},
		{label: 'Psych', id: 28367},
		{label: 'Codename', id: 34764},
		{label: 'V-Slice', id: 29202},
		{label: 'Songs', id: 3819},
		{label: 'Remixes', id: 3825}
	];

	public static final SORTS:Array<{label:String, subfeed:String, index:String}> = [
		{label: 'Popular', subfeed: 'default', index: 'most_liked'},
		{label: 'Newest', subfeed: 'new', index: 'newest'},
		{label: 'Updated', subfeed: 'updated', index: 'best_match'}
	];

	public static var activeDownloads:Array<GBDownloadTask> = [];
	public static var pendingRarPrompt:{task:GBDownloadTask, archivePath:String, shown:Bool} = null;

	#if sys
	static var _cbMutex:Mutex = new Mutex();
	static var _pendingCallbacks:Array<Void->Void> = [];
	static var _thumbMutex:Mutex = new Mutex();
	static var _thumbCache:Map<String, BitmapData> = new Map();
	static var _thumbOrder:Array<String> = [];
	static var _thumbLoading:Map<String, Bool> = new Map();
	static inline final MAX_THUMB_CACHE:Int = 32;
	#end

	public static function clearThumbCache()
	{
		#if sys
		_thumbMutex.acquire();
		for (bmp in _thumbCache)
		{
			if (bmp != null)
				try { bmp.dispose(); } catch (_:Dynamic) {}
		}
		_thumbCache.clear();
		_thumbOrder = [];
		_thumbMutex.release();
		#end
	}

	public static function getActiveDownloadCount():Int
	{
		var n = 0;
		for (t in activeDownloads)
			if (t != null && !t.done) n++;
		return n;
	}

	public static function findTaskByUrl(url:String):GBDownloadTask
	{
		for (t in activeDownloads)
			if (t != null && !t.done && t.url == url) return t;
		return null;
	}

	public static function findTaskByModUrl(modUrl:String):GBDownloadTask
	{
		if (modUrl == null || modUrl.length == 0) return null;
		for (t in activeDownloads)
			if (t != null && !t.done && t.modUrl == modUrl) return t;
		return null;
	}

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
			{
				try { fn(); } catch (_:Dynamic) {}
			}
		}
		#end
	}

	/** Strict sanitizer: only accepts https://gamebanana.com/mods/<digits> */
	public static function sanitizeModPageUrl(raw:String):String
	{
		if (raw == null) return '';
		var s = raw.trim();
		if (!s.startsWith(MOD_URL_PREFIX)) return '';
		var rest = s.substr(MOD_URL_PREFIX.length);
		var idStr = extractLeadingDigits(rest);
		if (idStr.length == 0) return '';
		return MOD_URL_PREFIX + idStr;
	}

	/** Extracts a Google Drive single-file ID from supported share/download URLs. */
	public static function extractGoogleDriveFileId(raw:String):String
	{
		if (raw == null) return '';
		var s = raw.trim();
		if (!s.startsWith('https://') && !s.startsWith('http://')) return '';
		var fileRe = ~/^https?:\/\/drive\.google\.com\/file\/d\/([A-Za-z0-9_-]{10,128})(?:[\/?#].*)?$/;
		if (fileRe.match(s)) return fileRe.matched(1);
		var openRe = ~/^https?:\/\/(?:drive\.google\.com\/(?:open|uc)|drive\.usercontent\.google\.com\/download)\?([^#]+)$/;
		if (openRe.match(s))
		{
			var query = openRe.matched(1);
			for (part in query.split('&'))
			{
				var eq = part.indexOf('=');
				if (eq <= 0) continue;
				var k = part.substr(0, eq).toLowerCase();
				var v = part.substr(eq + 1);
				if (k == 'id')
				{
					var idRe = ~/^[A-Za-z0-9_-]{10,128}$/;
					if (idRe.match(v)) return v;
				}
			}
		}
		return '';
	}

	public static function isGoogleDriveUrl(raw:String):Bool
	{
		return extractGoogleDriveFileId(raw).length > 0;
	}

	/** Extracts a Google Drive folder ID from folder share/embedded/folderview URLs. */
	public static function extractGoogleDriveFolderId(raw:String):String
	{
		if (raw == null) return '';
		var s = raw.trim();
		if (!s.startsWith('https://') && !s.startsWith('http://')) return '';
		var folderRe = ~/^https?:\/\/drive\.google\.com\/drive\/(?:u\/\d+\/)?(?:mobile\/)?folders\/([A-Za-z0-9_-]{10,128})(?:[\/?#].*)?$/;
		if (folderRe.match(s)) return folderRe.matched(1);
		var embRe = ~/^https?:\/\/drive\.google\.com\/(?:embeddedfolderview|folderview)\?([^#]+)(?:#.*)?$/;
		if (embRe.match(s))
		{
			var query = embRe.matched(1);
			for (part in query.split('&'))
			{
				var eq = part.indexOf('=');
				if (eq <= 0) continue;
				var k = part.substr(0, eq).toLowerCase();
				var v = part.substr(eq + 1);
				if (k == 'id')
				{
					var idRe = ~/^[A-Za-z0-9_-]{10,128}$/;
					if (idRe.match(v)) return v;
				}
			}
		}
		return '';
	}

	public static function isGoogleDriveFolderUrl(raw:String):Bool
	{
		return extractGoogleDriveFolderId(raw).length > 0;
	}

	public static function sanitizeGoogleDriveFolderUrl(raw:String):String
	{
		var id = extractGoogleDriveFolderId(raw);
		if (id.length == 0) return '';
		return 'https://drive.google.com/drive/folders/' + id;
	}

	/**
	 * Parses Google Drive's public embeddedfolderview HTML into file/subfolder entries.
	 */
	public static function parseGoogleDriveFolderHtml(html:String):{title:String, entries:Array<GBDriveFolderEntry>, error:String}
	{
		var out:Array<GBDriveFolderEntry> = [];
		if (html == null || html.length == 0)
			return {title: '', entries: out, error: 'Empty Google Drive folder response'};

		var hLow = html.toLowerCase();
		if (hLow.indexOf('servicelogin') >= 0 || hLow.indexOf('accounts.google.com/v3/signin') >= 0)
			return {title: '', entries: out, error: 'Google Drive folder requires sign-in'};
		if (hLow.indexOf('class="g-recaptcha"') >= 0 || hLow.indexOf('data-sitekey=') >= 0)
			return {title: '', entries: out, error: 'Google Drive requested manual verification'};
		if (hLow.indexOf('quota exceeded') >= 0 || hLow.indexOf('too many users') >= 0)
			return {title: '', entries: out, error: 'Google Drive quota exceeded'};

		var title = '';
		var titleRe = ~/<title>([^<]*)<\/title>/i;
		if (titleRe.match(html))
			title = StringTools.htmlUnescape(titleRe.matched(1).trim());

		var seen:Map<String, Bool> = new Map();
		var anchorRe = ~/<a[^>]+href=["'](https?:\/\/drive\.google\.com\/(?:file\/d\/|drive\/(?:u\/\d+\/)?(?:mobile\/)?folders\/)([A-Za-z0-9_-]{10,128})[^"']*)["'][^>]*>([\s\S]*?)<\/a>/ig;
		var labelRe = ~/<div[^>]*class=["'][^"']*flip-entry-title[^"']*["'][^>]*>([\s\S]*?)<\/div>/i;
		var tagStripRe = ~/<[^>]+>/g;
		var pos = 0;
		while (anchorRe.matchSub(html, pos))
		{
			var href = StringTools.htmlUnescape(anchorRe.matched(1));
			var itemId = anchorRe.matched(2);
			var inner = anchorRe.matched(3);
			var mp = anchorRe.matchedPos();
			pos = mp.pos + mp.len;
			if (seen.exists(itemId)) continue;
			var name = '';
			if (labelRe.match(inner))
				name = StringTools.htmlUnescape(tagStripRe.replace(labelRe.matched(1), '').trim());
			else
				name = StringTools.htmlUnescape(tagStripRe.replace(inner, '').trim());
			if (name.length == 0) name = itemId;
			var isFolder = (href.indexOf('/folders/') >= 0);
			var cleanUrl = isFolder
				? ('https://drive.google.com/drive/folders/' + itemId)
				: ('https://drive.google.com/file/d/' + itemId + '/view');
			seen.set(itemId, true);
			out.push({
				id: itemId,
				name: name,
				url: cleanUrl,
				isFolder: isFolder,
				supported: isFolder ? true : isArchiveSupported(name)
			});
		}

		out.sort(function(a:GBDriveFolderEntry, b:GBDriveFolderEntry):Int {
			var ra = a.isFolder ? 1 : (a.supported ? 0 : 2);
			var rb = b.isFolder ? 1 : (b.supported ? 0 : 2);
			if (ra != rb) return ra - rb;
			var al = a.name.toLowerCase();
			var bl = b.name.toLowerCase();
			return (al < bl) ? -1 : ((al > bl) ? 1 : 0);
		});

		return {title: title, entries: out, error: null};
	}

	/** Lists public files/subfolders inside a Google Drive folder using embeddedfolderview. */
	public static function listGoogleDriveFolder(folderUrlOrId:String, onDone:String->Array<GBDriveFolderEntry>->String->Void)
	{
		#if sys
		var folderId = extractGoogleDriveFolderId(folderUrlOrId);
		if (folderId.length == 0 && folderUrlOrId != null)
		{
			var rawId = folderUrlOrId.trim();
			var idOnlyRe = ~/^[A-Za-z0-9_-]{10,128}$/;
			if (idOnlyRe.match(rawId)) folderId = rawId;
		}
		if (folderId.length == 0)
		{
			onDone('', null, 'Invalid Google Drive folder URL');
			return;
		}
		Thread.create(function() {
			var url = 'https://drive.google.com/embeddedfolderview?id=' + folderId + '#list';
			var res = httpGetBytes(url, 15.0, null, null, null);
			if (!res.ok || res.bytes == null)
			{
				var errMsg = (res.error != null && res.error.length > 0) ? res.error : 'Failed to load Google Drive folder';
				queueMain(function() onDone('', null, errMsg));
				return;
			}
			var parsed = parseGoogleDriveFolderHtml(res.bytes.toString());
			if (parsed.error != null)
				queueMain(function() onDone(parsed.title, null, parsed.error));
			else
				queueMain(function() onDone(parsed.title, parsed.entries, null));
		});
		#else
		onDone('', null, 'Not supported on this platform');
		#end
	}

	public static function sanitizeGoogleDriveUrl(raw:String):String
	{
		var id = extractGoogleDriveFileId(raw);
		if (id.length == 0) return '';
		return 'https://drive.google.com/file/d/' + id + '/view';
	}

	/**
	 * Validates any external http/https mirror URL for the floating browser + Downloads watcher (beta).
	 * Rejects non-http schemes, local/loopback hosts, and control/quote/shell chars.
	 */
	public static function sanitizeExternalMirrorUrl(raw:String):String
	{
		if (raw == null) return '';
		var s = raw.trim();
		if (s.length < 10 || s.length > 1024) return '';
		for (i in 0...s.length)
		{
			var c = s.charCodeAt(i);
			if (c <= 32 || c == 127 || c == 34 || c == 39 || c == 96 || c == 92) return '';
		}
		var urlRe = ~/^https?:\/\/([A-Za-z0-9.-]+)(:\d{1,5})?(\/[^\s"'<>]*)?$/i;
		if (!urlRe.match(s)) return '';
		var host = urlRe.matched(1).toLowerCase();
		if (host.length < 3 || host.indexOf('.') < 0 || host.startsWith('.') || host.endsWith('.'))
			return '';
		if (host == 'localhost' || host.endsWith('.localhost') || host.startsWith('127.')
			|| host.startsWith('10.') || host.startsWith('192.168.') || host.startsWith('169.254.') || host == '0.0.0.0')
			return '';
		return s;
	}

	public static function getUrlHost(raw:String):String
	{
		var clean = sanitizeExternalMirrorUrl(raw);
		if (clean.length == 0) return '';
		var re = ~/^https?:\/\/([^\/:]+)/i;
		if (!re.match(clean)) return '';
		var host = re.matched(1).toLowerCase();
		if (host.startsWith('www.')) host = host.substr(4);
		return host;
	}

	static function hostMatchesDomain(host:String, domain:String):Bool
	{
		return host == domain || host.endsWith('.' + domain);
	}

	public static function isGameJoltUrl(raw:String):Bool
	{
		var host = getUrlHost(raw);
		return host.length > 0 && hostMatchesDomain(host, 'gamejolt.com');
	}

	/** Recognized mod hosts allowed to launch without the unrecognized-website caution prompt. */
	public static function isTrustedModHostUrl(raw:String):Bool
	{
		var host = getUrlHost(raw);
		if (host.length == 0) return false;
		return hostMatchesDomain(host, 'gamebanana.com')
			|| hostMatchesDomain(host, 'gamejolt.com')
			|| hostMatchesDomain(host, 'drive.google.com')
			|| hostMatchesDomain(host, 'mediafire.com');
	}

	public static function getMirrorHostLabel(raw:String):String
	{
		var clean = sanitizeExternalMirrorUrl(raw);
		if (clean.length == 0) return 'Browser Mirror';
		var host = getUrlHost(clean);
		if (host.length == 0) return 'Browser Mirror';
		if (hostMatchesDomain(host, 'gamebanana.com')) return 'GameBanana';
		if (hostMatchesDomain(host, 'gamejolt.com')) return 'GameJolt';
		if (hostMatchesDomain(host, 'drive.google.com')) return 'Google Drive';
		if (hostMatchesDomain(host, 'mediafire.com')) return 'MediaFire';
		if (host.indexOf('mega.nz') >= 0 || host.indexOf('mega.co.nz') >= 0) return 'MEGA';
		if (host.indexOf('gofile.io') >= 0) return 'Gofile';
		if (host.indexOf('pixeldrain.com') >= 0) return 'Pixeldrain';
		if (host.indexOf('dropbox.com') >= 0) return 'Dropbox';
		if (host.indexOf('catbox.moe') >= 0) return 'Catbox';
		if (host.indexOf('onedrive.live.com') >= 0 || host.indexOf('1drv.ms') >= 0) return 'OneDrive';
		if (host.indexOf('github.com') >= 0) return 'GitHub';
		if (host.indexOf('archive.org') >= 0) return 'Internet Archive';
		return host;
	}

	public static function isExternalBrowserMirrorUrl(raw:String):Bool
	{
		var clean = sanitizeExternalMirrorUrl(raw);
		if (clean.length == 0) return false;
		if (sanitizeModPageUrl(clean).length > 0) return false;
		if (isGoogleDriveFolderUrl(clean) || isGoogleDriveUrl(clean)) return false;
		return true;
	}

	public static function sanitizeMediaFireUrl(raw:String):String
	{
		var clean = sanitizeExternalMirrorUrl(raw);
		if (clean.length == 0 || clean.length > 512) return '';
		var hostRe = ~/^https?:\/\/([A-Za-z0-9.-]+)(?::\d{1,5})?(\/[^\s"'<>]*)?$/i;
		if (!hostRe.match(clean)) return '';
		var host = hostRe.matched(1).toLowerCase();
		if (host != 'mediafire.com' && !host.endsWith('.mediafire.com')) return '';
		if (clean.toLowerCase().startsWith('http://'))
			clean = 'https://' + clean.substr(7);
		return clean;
	}

	public static function isMediaFireUrl(raw:String):Bool
	{
		return sanitizeMediaFireUrl(raw).length > 0;
	}

	public static function isMediaFireFolderUrl(raw:String):Bool
	{
		var clean = sanitizeMediaFireUrl(raw);
		return clean.length > 0 && clean.toLowerCase().indexOf('/folder/') >= 0;
	}

	#if sys
	static var _mirrorProcesses:Map<String, sys.io.Process> = new Map();

	static function normalizeNativePath(p:String):String
	{
		if (p == null) return '';
		var out = p;
		#if windows
		out = out.replace('/', '\\');
		while (out.length > 3 && out.endsWith('\\'))
			out = out.substr(0, out.length - 1);
		#else
		while (out.length > 1 && out.endsWith('/'))
			out = out.substr(0, out.length - 1);
		#end
		return out;
	}

	static function terminateMirrorProcess(sessionDir:String):sys.io.Process
	{
		if (sessionDir == null || sessionDir.length == 0) return null;
		var key = '';
		try key = FileSystem.absolutePath(sessionDir).replace('\\', '/') catch (_:Dynamic) key = sessionDir.replace('\\', '/');
		var proc:sys.io.Process = _mirrorProcesses.get(key);
		if (proc == null) return null;
		_mirrorProcesses.remove(key);
		#if linux
		var pid = try proc.getPid() catch (_:Dynamic) -1;
		if (pid > 0)
		{
			try
			{
				var k = new sys.io.Process('kill', ['-TERM', Std.string(pid)]);
				try k.exitCode() catch (_:Dynamic) {}
				try k.close() catch (_:Dynamic) {}
			}
			catch (_:Dynamic)
			{
				try proc.kill() catch (_:Dynamic) {}
			}
		}
		else
		{
			try proc.kill() catch (_:Dynamic) {}
		}
		#elseif windows
		var pid = try proc.getPid() catch (_:Dynamic) -1;
		if (pid > 0)
		{
			try
			{
				var k = new sys.io.Process('taskkill', ['/PID', Std.string(pid), '/T', '/F']);
				try k.exitCode(true) catch (_:Dynamic) {}
				try k.close() catch (_:Dynamic) {}
			}
			catch (_:Dynamic)
			{
				try proc.kill() catch (_:Dynamic) {}
			}
		}
		else
		{
			try proc.kill() catch (_:Dynamic) {}
		}
		#else
		try proc.kill() catch (_:Dynamic) {}
		#end
		return proc;
	}

	static function reapMirrorProcess(proc:sys.io.Process)
	{
		if (proc == null) return;
		#if windows
		// Avoid hanging indefinitely if Chromium/Edge lingers via a child or background helper.
		try proc.exitCode(false) catch (_:Dynamic) {}
		#else
		try proc.exitCode(true) catch (_:Dynamic) {}
		#end
		try proc.close() catch (_:Dynamic) {}
	}

	static function deleteDirTree(dir:String)
	{
		if (dir == null || dir.length == 0) return;
		try
		{
			if (!FileSystem.exists(dir)) return;
			if (!FileSystem.isDirectory(dir))
			{
				try FileSystem.deleteFile(dir) catch (_:Dynamic) {}
				return;
			}
			for (entry in FileSystem.readDirectory(dir))
				deleteDirTree(haxe.io.Path.join([dir, entry]));
			try FileSystem.deleteDirectory(dir) catch (_:Dynamic) {}
		}
		catch (_:Dynamic) {}
	}

	#if android
	static var _jniMirrorOpen:Dynamic = null;
	static var _jniMirrorClose:Dynamic = null;
	static var _jniMirrorPoll:Dynamic = null;
	static var _jniMirrorInit:Bool = false;

	static function ensureAndroidMirrorJni():Bool
	{
		if (_jniMirrorInit) return (_jniMirrorOpen != null && _jniMirrorClose != null && _jniMirrorPoll != null);
		_jniMirrorInit = true;
		try
		{
			var cls = 'com/ulisegas/ulisegasengine/AndroidMirrorBrowser';
			_jniMirrorOpen = lime.system.JNI.createStaticMethod(cls, 'openSession', '(Ljava/lang/String;Ljava/lang/String;)Z');
			_jniMirrorClose = lime.system.JNI.createStaticMethod(cls, 'closeSession', '()V');
			_jniMirrorPoll = lime.system.JNI.createStaticMethod(cls, 'pollStatusJson', '()Ljava/lang/String;');
		}
		catch (e:Dynamic)
		{
			trace('[MirrorBrowser] Android JNI init failed: $e');
			_jniMirrorOpen = null;
			_jniMirrorClose = null;
			_jniMirrorPoll = null;
		}
		return (_jniMirrorOpen != null && _jniMirrorClose != null && _jniMirrorPoll != null);
	}

	public static function pollAndroidMirrorStatus():Dynamic
	{
		if (!ensureAndroidMirrorJni()) return {state: 'idle'};
		try
		{
			var raw:String = _jniMirrorPoll();
			if (raw == null || raw.length == 0) return {state: 'idle'};
			return Json.parse(raw);
		}
		catch (_:Dynamic)
		{
			return {state: 'idle'};
		}
	}

	public static function closeAndroidMirrorSession()
	{
		if (!ensureAndroidMirrorJni()) return;
		try _jniMirrorClose() catch (_:Dynamic) {}
	}
	#end

	public static function cleanupMirrorSession(sessionDir:String, ?blocking:Bool = false, ?closeAndroidUi:Bool = true)
	{
		if (sessionDir == null || sessionDir.length == 0) return;
		var norm = sessionDir.replace('\\', '/');
		if (norm.indexOf('/.gb_tmp/mirror_') < 0) return;
		#if android
		if (closeAndroidUi)
			queueMain(function() closeAndroidMirrorSession());
		#end
		var proc = terminateMirrorProcess(sessionDir);
		if (blocking)
		{
			Sys.sleep(0.55);
			reapMirrorProcess(proc);
			deleteDirTree(sessionDir);
			if (FileSystem.exists(sessionDir))
			{
				Sys.sleep(0.6);
				deleteDirTree(sessionDir);
			}
		}
		else
		{
			var target = sessionDir;
			Thread.create(function() {
				Sys.sleep(0.55);
				reapMirrorProcess(proc);
				deleteDirTree(target);
				if (FileSystem.exists(target))
				{
					Sys.sleep(0.6);
					deleteDirTree(target);
				}
			});
		}
	}

	static function cleanupStaleMirrorSessions(tmpDir:String)
	{
		if (tmpDir == null || tmpDir.length == 0) return;
		try
		{
			if (!FileSystem.exists(tmpDir) || !FileSystem.isDirectory(tmpDir)) return;
			var nowSec:Float = Date.now().getTime() / 1000.0;
			for (entry in FileSystem.readDirectory(tmpDir))
			{
				if (entry == null || !entry.startsWith('mirror_')) continue;
				var full = haxe.io.Path.join([tmpDir, entry]);
				try
				{
					var st = FileSystem.stat(full);
					if (nowSec - (st.mtime.getTime() / 1000.0) > 7200.0)
						deleteDirTree(full);
				}
				catch (_:Dynamic) {}
			}
		}
		catch (_:Dynamic) {}
	}

	static function findFloatingBrowserBinary():String
	{
		var candidates:Array<String> = [];
		#if linux
		candidates = [
			'/usr/bin/google-chrome',
			'/usr/bin/google-chrome-stable',
			'/usr/bin/chromium',
			'/usr/bin/chromium-browser',
			'/usr/bin/brave-browser',
			'/usr/bin/microsoft-edge',
			'/usr/bin/vivaldi',
			'/snap/bin/chromium'
		];
		#elseif windows
		var pf = Sys.getEnv('ProgramFiles');
		var pf86 = Sys.getEnv('ProgramFiles(x86)');
		var la = Sys.getEnv('LocalAppData');
		// Prefer Chrome/Brave over Edge on Windows because Edge Startup Boost can hold locks/ignore temp prefs.
		for (base in [pf, pf86, la])
		{
			if (base == null || base.length == 0) continue;
			candidates.push(base + '\\Google\\Chrome\\Application\\chrome.exe');
			candidates.push(base + '\\BraveSoftware\\Brave-Browser\\Application\\brave.exe');
		}
		for (base in [pf, pf86, la])
		{
			if (base == null || base.length == 0) continue;
			candidates.push(base + '\\Microsoft\\Edge\\Application\\msedge.exe');
		}
		#elseif mac
		candidates = [
			'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
			'/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge',
			'/Applications/Brave Browser.app/Contents/MacOS/Brave Browser',
			'/Applications/Chromium.app/Contents/MacOS/Chromium'
		];
		#end
		for (bin in candidates)
		{
			try { if (bin != null && bin.length > 0 && FileSystem.exists(bin)) return bin; } catch (_:Dynamic) {}
		}
		return '';
	}

	static function seedBrowserDownloadPrefs(profileDir:String, dlDir:String)
	{
		var absDlDir = normalizeNativePath(FileSystem.absolutePath(dlDir));
		if (!FileSystem.exists(absDlDir))
			FileSystem.createDirectory(absDlDir);
		var defDir = haxe.io.Path.join([profileDir, 'Default']);
		if (!FileSystem.exists(defDir))
			FileSystem.createDirectory(defDir);
		var prefs:Dynamic = {
			download: {
				default_directory: absDlDir,
				prompt_for_download: false,
				directory_upgrade: true
			},
			savefile: {
				default_directory: absDlDir
			},
			background_mode: {
				enabled: false
			}
		};
		File.saveContent(haxe.io.Path.join([defDir, 'Preferences']), Json.stringify(prefs));
	}
	#end

	/**
	 * Opens a standard visible floating Chromium-family browser window with an isolated temp profile
	 * whose download folder points solely to a per-session folder inside .gb_tmp/ (never ~/Downloads).
	 * Uses no headless, stealth, or anti-bot bypass flags.
	 */
	public static function createIsolatedMirrorSession(rawUrl:String):{ok:Bool, mode:String, error:String, sessionDir:String, downloadDir:String}
	{
		var cleanUrl = sanitizeExternalMirrorUrl(rawUrl);
		if (cleanUrl.length == 0)
			return {ok: false, mode: '', error: 'Invalid URL', sessionDir: '', downloadDir: ''};
		#if (sys && !mobile)
		var bin = findFloatingBrowserBinary();
		if (bin.length == 0)
			return {ok: false, mode: '', error: 'Install Chrome, Chromium, Brave, or Edge to use isolated mirror import.', sessionDir: '', downloadDir: ''};
		var tmpDir = FileSystem.absolutePath(mobile.StorageUtil.getModsDirectory() + '.gb_tmp');
		try
		{
			if (!FileSystem.exists(tmpDir))
				FileSystem.createDirectory(tmpDir);
		}
		catch (_:Dynamic) {}
		cleanupStaleMirrorSessions(tmpDir);
		var stampTag = Std.string(Std.int(haxe.Timer.stamp() * 1000) & 0x7FFFFFFF) + '_' + Std.random(999999);
		var sessionDir = normalizeNativePath(FileSystem.absolutePath(haxe.io.Path.join([tmpDir, 'mirror_' + stampTag])));
		var profileDir = normalizeNativePath(FileSystem.absolutePath(haxe.io.Path.join([sessionDir, 'profile'])));
		var dlDir = normalizeNativePath(FileSystem.absolutePath(haxe.io.Path.join([sessionDir, 'dl'])));
		try
		{
			FileSystem.createDirectory(sessionDir);
			FileSystem.createDirectory(profileDir);
			FileSystem.createDirectory(dlDir);
			seedBrowserDownloadPrefs(profileDir, dlDir);
			var proc = new sys.io.Process(bin, [
				'--user-data-dir=' + profileDir,
				'--no-first-run',
				'--no-default-browser-check',
				'--disable-background-mode',
				'--app=' + cleanUrl,
				'--window-size=960,720',
				'--new-window'
			]);
			_mirrorProcesses.set(sessionDir.replace('\\', '/'), proc);
			return {ok: true, mode: 'isolated', error: '', sessionDir: sessionDir, downloadDir: dlDir};
		}
		catch (e:Dynamic)
		{
			cleanupMirrorSession(sessionDir);
			return {ok: false, mode: '', error: Std.string(e), sessionDir: '', downloadDir: ''};
		}
		#elseif android
		if (!ensureAndroidMirrorJni())
			return {ok: false, mode: '', error: 'Android WebView bridge unavailable.', sessionDir: '', downloadDir: ''};
		var tmpDir = FileSystem.absolutePath(mobile.StorageUtil.getModsDirectory() + '.gb_tmp');
		try
		{
			if (!FileSystem.exists(tmpDir))
				FileSystem.createDirectory(tmpDir);
		}
		catch (_:Dynamic) {}
		cleanupStaleMirrorSessions(tmpDir);
		var stampTag = Std.string(Std.int(haxe.Timer.stamp() * 1000) & 0x7FFFFFFF) + '_' + Std.random(999999);
		var sessionDir = normalizeNativePath(FileSystem.absolutePath(haxe.io.Path.join([tmpDir, 'mirror_' + stampTag])));
		var dlDir = normalizeNativePath(FileSystem.absolutePath(haxe.io.Path.join([sessionDir, 'dl'])));
		try
		{
			FileSystem.createDirectory(sessionDir);
			FileSystem.createDirectory(dlDir);
			var ok:Bool = _jniMirrorOpen(cleanUrl, dlDir);
			if (!ok)
			{
				cleanupMirrorSession(sessionDir);
				return {ok: false, mode: '', error: 'Could not open Android WebView.', sessionDir: '', downloadDir: ''};
			}
			return {ok: true, mode: 'android_webview', error: '', sessionDir: sessionDir, downloadDir: dlDir};
		}
		catch (e:Dynamic)
		{
			cleanupMirrorSession(sessionDir);
			return {ok: false, mode: '', error: Std.string(e), sessionDir: '', downloadDir: ''};
		}
		#else
		backend.CoolUtil.browserLoad(cleanUrl);
		return {ok: true, mode: 'external', error: '', sessionDir: '', downloadDir: ''};
		#end
	}

	public static function reopenIsolatedMirrorBrowser(rawUrl:String, sessionDir:String):{ok:Bool, mode:String, error:String}
	{
		var cleanUrl = sanitizeExternalMirrorUrl(rawUrl);
		if (cleanUrl.length == 0)
			return {ok: false, mode: '', error: 'Invalid URL'};
		#if (sys && !mobile)
		var bin = findFloatingBrowserBinary();
		if (bin.length == 0)
			return {ok: false, mode: '', error: 'No Chromium-based browser found.'};
		if (sessionDir == null || sessionDir.length == 0)
			return {ok: false, mode: '', error: 'Session expired.'};
		var absSession = normalizeNativePath(FileSystem.absolutePath(sessionDir));
		var profileDir = normalizeNativePath(FileSystem.absolutePath(haxe.io.Path.join([absSession, 'profile'])));
		var dlDir = normalizeNativePath(FileSystem.absolutePath(haxe.io.Path.join([absSession, 'dl'])));
		try
		{
			if (!FileSystem.exists(profileDir)) FileSystem.createDirectory(profileDir);
			if (!FileSystem.exists(dlDir)) FileSystem.createDirectory(dlDir);
			seedBrowserDownloadPrefs(profileDir, dlDir);
			var oldProc = terminateMirrorProcess(absSession);
			if (oldProc != null) Thread.create(function() reapMirrorProcess(oldProc));
			var proc = new sys.io.Process(bin, [
				'--user-data-dir=' + profileDir,
				'--no-first-run',
				'--no-default-browser-check',
				'--disable-background-mode',
				'--app=' + cleanUrl,
				'--window-size=960,720',
				'--new-window'
			]);
			_mirrorProcesses.set(absSession.replace('\\', '/'), proc);
			return {ok: true, mode: 'isolated', error: ''};
		}
		catch (e:Dynamic)
		{
			return {ok: false, mode: '', error: Std.string(e)};
		}
		#elseif android
		if (!ensureAndroidMirrorJni())
			return {ok: false, mode: '', error: 'Android WebView bridge unavailable.'};
		if (sessionDir == null || sessionDir.length == 0)
			return {ok: false, mode: '', error: 'Session expired.'};
		var dlDir = normalizeNativePath(FileSystem.absolutePath(haxe.io.Path.join([sessionDir, 'dl'])));
		try
		{
			if (!FileSystem.exists(dlDir)) FileSystem.createDirectory(dlDir);
			var ok:Bool = _jniMirrorOpen(cleanUrl, dlDir);
			return ok ? {ok: true, mode: 'android_webview', error: ''} : {ok: false, mode: '', error: 'Could not open Android WebView.'};
		}
		catch (e:Dynamic)
		{
			return {ok: false, mode: '', error: Std.string(e)};
		}
		#else
		backend.CoolUtil.browserLoad(cleanUrl);
		return {ok: true, mode: 'external', error: ''};
		#end
	}

	/**
	 * Copies a downloaded archive from the isolated mirror folder into .gb_tmp, cleans up the session
	 * folder afterwards, and runs standard ModImporter inspection/extraction.
	 */
	#if sys
	static function extractPathFromUrl(cleanUrl:String):String
	{
		var re = ~/^https?:\/\/[^\/]+(\/.*)?$/i;
		if (re.match(cleanUrl))
		{
			var p = re.matched(1);
			return p != null ? p : '/';
		}
		return '/';
	}

	/**
	 * Scans an isolated Chromium session's History DB (after browser close) for the actual clicked
	 * download URL matching `targetHostUrl` and optional `containsFilter` (e.g. "/dl/").
	 * Pure Haxe byte scan — works identically on Linux and Windows with zero external tools.
	 */
	public static function detectChromiumDownloadSourceUrl(sessionDir:String, targetHostUrl:String, ?containsFilter:String = ''):String
	{
		if (sessionDir == null || sessionDir.length == 0 || targetHostUrl == null || targetHostUrl.length == 0) return '';
		var targetHost = getUrlHost(targetHostUrl);
		if (targetHost.length == 0) return '';
		var filt = (containsFilter != null) ? containsFilter.trim().toLowerCase() : '';
		var bestPrimary = '';
		var bestSecondary = '';
		var files = [
			haxe.io.Path.join([sessionDir, 'profile', 'Default', 'History']),
			haxe.io.Path.join([sessionDir, 'profile', 'Default', 'History-wal'])
		];
		for (fp in files)
		{
			try
			{
				if (!FileSystem.exists(fp) || FileSystem.isDirectory(fp)) continue;
				var st = FileSystem.stat(fp);
				if (st.size <= 0 || st.size > 16 * 1024 * 1024) continue;
				var bytes = File.getBytes(fp);
				var len = bytes.length;
				var i = 0;
				while (i < len - 12)
				{
					var b = bytes.get(i);
					// 'h' == 104, 't' == 116
					if (b == 104 && bytes.get(i + 1) == 116 && bytes.get(i + 2) == 116 && bytes.get(i + 3) == 112)
					{
						var isHttp = (bytes.get(i + 4) == 58 && bytes.get(i + 5) == 47 && bytes.get(i + 6) == 47);
						var isHttps = (bytes.get(i + 4) == 115 && bytes.get(i + 5) == 58 && bytes.get(i + 6) == 47 && bytes.get(i + 7) == 47);
						if (isHttp || isHttps)
						{
							var j = i + (isHttps ? 8 : 7);
							var sb = new StringBuf();
							sb.add(isHttps ? 'https://' : 'http://');
							var steps = 0;
							while (j < len && steps < 512)
							{
								var c = bytes.get(j);
								if (c <= 32 || c >= 127 || c == 34 || c == 39 || c == 60 || c == 62 || c == 92 || c == 96 || c == 124)
									break;
								if (c == 104 && j + 7 < len && bytes.get(j + 1) == 116 && bytes.get(j + 2) == 116 && bytes.get(j + 3) == 112
									&& ((bytes.get(j + 4) == 58 && bytes.get(j + 5) == 47) || (bytes.get(j + 4) == 115 && bytes.get(j + 5) == 58)))
									break;
								sb.addChar(c);
								j++;
								steps++;
							}
							var cand = sb.toString();
							while (cand.length > 0 && (cand.endsWith(',') || cand.endsWith(';') || cand.endsWith(')') || cand.endsWith(']')))
								cand = cand.substr(0, cand.length - 1);
							var clean = sanitizeExternalMirrorUrl(cand);
							if (clean.length > 0 && getUrlHost(clean) == targetHost)
							{
								var low = clean.toLowerCase();
								var pathLow = extractPathFromUrl(clean).toLowerCase();
								if (!pathLow.startsWith('/api/'))
								{
									if (filt.length > 0 && low.indexOf(filt) >= 0)
										bestPrimary = clean;
									else if (filt.length == 0 && (pathLow.indexOf('/dl/') >= 0 || pathLow.indexOf('/download') >= 0))
										bestPrimary = clean;
									else if (filt.length == 0 && pathLow.length > 1 && clean != targetHostUrl)
										bestSecondary = clean;
								}
							}
							i = j;
							continue;
						}
					}
					i++;
				}
			}
			catch (_:Dynamic) {}
		}
		return bestPrimary.length > 0 ? bestPrimary : bestSecondary;
	}
	#end

	public static function startLocalArchiveImport(
		sourcePath:String,
		modTitle:String,
		modUrl:String,
		?onInstalled:String->Void,
		?onFailed:String->Void,
		?cleanupDir:String = '',
		?saveHostUrl:String = '',
		?saveUrlContains:String = '',
		?saveExternalDirect:Bool = false
	):GBDownloadTask
	{
		var fileName = (sourcePath != null) ? haxe.io.Path.withoutDirectory(sourcePath) : 'mod.zip';
		var task = new GBDownloadTask(modUrl != null ? modUrl : '', fileName, modTitle, modUrl, onInstalled, onFailed);
		task.saveExternalUrl = saveExternalDirect;
		task.phase = 'Preparing $fileName...';
		task.progress = 1.0;
		activeDownloads.push(task);
		var kept:Array<GBDownloadTask> = [];
		for (t in activeDownloads)
			if (t != null && !t.dismissed) kept.push(t);
		activeDownloads = kept;
		GameBananaToastOverlay.ensureActive();
		#if sys
		var srcCopy = sourcePath;
		var sessionCleanup = (cleanupDir != null) ? cleanupDir : '';
		var hostUrlCopy = (saveHostUrl != null) ? saveHostUrl.trim() : '';
		var containsCopy = (saveUrlContains != null) ? saveUrlContains.trim() : '';
		Thread.create(function() {
			var tmpDir = mobile.StorageUtil.getModsDirectory() + '.gb_tmp';
			try
			{
				if (!FileSystem.exists(tmpDir))
					FileSystem.createDirectory(tmpDir);
			}
			catch (_:Dynamic) {}
			var safeName = sanitizeTempFileName(task.fileName);
			var stampTag = Std.string(Std.int(haxe.Timer.stamp() * 1000) & 0x7FFFFFFF) + '_' + Std.random(999999);
			var destPath = tmpDir + '/' + stampTag + '_' + safeName;
			try
			{
				var termProc:sys.io.Process = null;
				if (sessionCleanup.length > 0)
				{
					// Close isolated browser first so it disappears and stops locking/writing files.
					termProc = terminateMirrorProcess(sessionCleanup);
					Sys.sleep(0.25);
					reapMirrorProcess(termProc);
					#if !mobile
					if (hostUrlCopy.length > 0 && !task.saveExternalUrl)
					{
						var detectedUrl = detectChromiumDownloadSourceUrl(sessionCleanup, hostUrlCopy, containsCopy);
						if (detectedUrl.length > 0)
						{
							task.modUrl = detectedUrl;
							task.saveExternalUrl = true;
						}
					}
					#end
				}
				if (srcCopy == null || !FileSystem.exists(srcCopy))
				{
					if (sessionCleanup.length > 0) cleanupMirrorSession(sessionCleanup, true);
					queueMain(function() failDownloadTask(task, '', 'File not found'));
					return;
				}
				var totalBytes:Float = FileSystem.stat(srcCopy).size;
				task.total = totalBytes;
				var moved = false;
				try
				{
					FileSystem.rename(srcCopy, destPath);
					moved = FileSystem.exists(destPath);
				}
				catch (_:Dynamic)
				{
					moved = false;
				}
				if (moved)
				{
					task.got = totalBytes;
					task.progress = 1.0;
				}
				else
				{
					// Fallback copy only for cross-device moves
					task.phase = 'Importing $fileName...';
					task.progress = 0.0;
					var inp:sys.io.FileInput = null;
					var out:sys.io.FileOutput = null;
					try
					{
						inp = File.read(srcCopy, true);
						out = File.write(destPath, true);
						var buf = Bytes.alloc(WRITE_BUF_BYTES);
						var copied:Float = 0;
						while (true)
						{
							if (task.cancelled)
							{
								try inp.close() catch (_:Dynamic) {}
								try out.close() catch (_:Dynamic) {}
								inp = null;
								out = null;
								if (sessionCleanup.length > 0) cleanupMirrorSession(sessionCleanup, true);
								queueMain(function() failDownloadTask(task, destPath, 'cancelled'));
								return;
							}
							var n = try inp.readBytes(buf, 0, WRITE_BUF_BYTES) catch (_:haxe.io.Eof) 0;
							if (n <= 0) break;
							out.writeFullBytes(buf, 0, n);
							copied += n;
							task.got = copied;
							task.progress = (totalBytes > 0) ? Math.min(0.99, copied / totalBytes) : 0.5;
						}
					}
					catch (copyErr:Dynamic)
					{
						if (inp != null) try inp.close() catch (_:Dynamic) {}
						if (out != null) try out.close() catch (_:Dynamic) {}
						throw copyErr;
					}
					if (inp != null) try inp.close() catch (_:Dynamic) {}
					if (out != null) try out.close() catch (_:Dynamic) {}
				}
				if (sessionCleanup.length > 0) cleanupMirrorSession(sessionCleanup, true, false);
				queueMain(function() inspectAndInstallDownloadedArchive(task, destPath));
			}
			catch (e:Dynamic)
			{
				var msg = Std.string(e);
				if (sessionCleanup.length > 0) cleanupMirrorSession(sessionCleanup, true);
				queueMain(function() failDownloadTask(task, destPath, msg));
			}
		});
		#else
		failDownloadTask(task, '', 'Not supported on this platform');
		#end
		return task;
	}

	public static function sanitizeMirrorUrl(raw:String):String
	{
		var gb = sanitizeModPageUrl(raw);
		if (gb.length > 0) return gb;
		var driveFile = sanitizeGoogleDriveUrl(raw);
		if (driveFile.length > 0) return driveFile;
		var driveFolder = sanitizeGoogleDriveFolderUrl(raw);
		if (driveFolder.length > 0) return driveFolder;
		return sanitizeMediaFireUrl(raw);
	}

	public static function buildGoogleDriveDownloadUrl(fileId:String):String
	{
		return 'https://drive.google.com/uc?export=download&id=' + fileId;
	}

	public static function extractModIdFromUrl(raw:String):Int
	{
		var clean = sanitizeModPageUrl(raw);
		if (clean.length == 0) return 0;
		var idStr = clean.substr(MOD_URL_PREFIX.length);
		var id = Std.parseInt(idStr);
		return (id != null && id > 0) ? id : 0;
	}

	static function extractLeadingDigits(s:String):String
	{
		var buf = new StringBuf();
		for (i in 0...s.length)
		{
			var c = s.charCodeAt(i);
			if (c >= 48 && c <= 57) buf.addChar(c);
			else break;
		}
		return buf.toString();
	}

	public static function getLocalModUrl(modFolder:String):String
	{
		#if sys
		if (modFolder == null || modFolder.trim().length == 0) return '';
		var path = mobile.StorageUtil.getModsDirectory() + modFolder + '/mod_url.txt';
		try
		{
			if (FileSystem.exists(path) && !FileSystem.isDirectory(path))
				return sanitizeMirrorUrl(File.getContent(path));
		}
		catch (_:Dynamic) {}
		#end
		return '';
	}

	/** Reads mods/<mod>/mod_url.txt allowing safe external http(s) links (for room full-mod prompts). */
	public static function getLocalAnyModUrl(modFolder:String):String
	{
		#if sys
		if (modFolder == null || modFolder.trim().length == 0) return '';
		var path = mobile.StorageUtil.getModsDirectory() + modFolder + '/mod_url.txt';
		try
		{
			if (FileSystem.exists(path) && !FileSystem.isDirectory(path))
				return sanitizeExternalMirrorUrl(File.getContent(path));
		}
		catch (_:Dynamic) {}
		#end
		return '';
	}

	public static function sanitizeDlUrl(raw:String):String
	{
		if (raw == null) return '';
		var s = raw.trim();
		var re = ~/^https?:\/\/(?:www\.)?gamebanana\.com\/dl\/(\d{1,12})(?:[?#].*)?$/i;
		if (re.match(s)) return 'https://gamebanana.com/dl/' + re.matched(1);
		var drvId = extractGoogleDriveFileId(s);
		if (drvId.length > 0) return buildGoogleDriveDownloadUrl(drvId);
		return '';
	}

	public static function getLocalModDlUrl(modFolder:String):String
	{
		#if sys
		if (modFolder == null || modFolder.trim().length == 0) return '';
		var path = mobile.StorageUtil.getModsDirectory() + modFolder + '/mod_dl.txt';
		try
		{
			if (FileSystem.exists(path) && !FileSystem.isDirectory(path))
				return sanitizeDlUrl(File.getContent(path));
		}
		catch (_:Dynamic) {}
		#end
		return '';
	}

	public static function saveLocalModDlUrl(modFolder:String, url:String):Bool
	{
		#if sys
		var clean = sanitizeDlUrl(url);
		if (clean.length == 0 || modFolder == null || modFolder.trim().length == 0) return false;
		try
		{
			var dir = mobile.StorageUtil.getModsDirectory() + modFolder;
			if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return false;
			File.saveContent(dir + '/mod_dl.txt', clean);
			return true;
		}
		catch (_:Dynamic) {}
		#end
		return false;
	}

	public static function saveLocalModUrl(modFolder:String, url:String):Bool
	{
		#if sys
		var clean = sanitizeMirrorUrl(url);
		if (clean.length == 0 || modFolder == null || modFolder.trim().length == 0) return false;
		try
		{
			var dir = mobile.StorageUtil.getModsDirectory() + modFolder;
			if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return false;
			File.saveContent(dir + '/mod_url.txt', clean);
			return true;
		}
		catch (_:Dynamic) {}
		#end
		return false;
	}

	public static function saveLocalExternalModUrl(modFolder:String, url:String):Bool
	{
		#if sys
		var clean = sanitizeExternalMirrorUrl(url);
		if (clean.length == 0 || modFolder == null || modFolder.trim().length == 0) return false;
		try
		{
			var dir = mobile.StorageUtil.getModsDirectory() + modFolder;
			if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return false;
			File.saveContent(dir + '/mod_url.txt', clean);
			return true;
		}
		catch (_:Dynamic) {}
		#end
		return false;
	}

	static function isLikelySkyRebornMod(modDir:String, modFolder:String):Bool
	{
		var normFolder = modFolder != null ? ~/[^a-z0-9]/g.replace(modFolder.toLowerCase(), '') : '';
		if (normFolder.contains('skyreborn') || normFolder.contains('skyverse') || normFolder == 'sky')
			return true;
		#if sys
		for (metaName in ['_polymod_meta.json', 'pack.json'])
		{
			var mp = modDir + '/' + metaName;
			try
			{
				if (FileSystem.exists(mp) && !FileSystem.isDirectory(mp))
				{
					var parsed:Dynamic = Json.parse(File.getContent(mp));
					var title:String = '';
					if (parsed != null)
					{
						if (Reflect.hasField(parsed, 'title') && parsed.title != null) title = Std.string(parsed.title);
						else if (Reflect.hasField(parsed, 'name') && parsed.name != null) title = Std.string(parsed.name);
					}
					var normTitle = ~/[^a-z0-9]/g.replace(title.toLowerCase(), '');
					if (normTitle.contains('skyreborn') || normTitle.contains('skyverse') || normTitle == 'sky')
						return true;
				}
			}
			catch (_:Dynamic) {}
		}
		for (marker in ['data/songs/manifest', 'songs/manifest', 'data/manifest', 'data/songs/sky', 'songs/sky', 'data/sky'])
		{
			try
			{
				if (FileSystem.exists(modDir + '/' + marker))
					return true;
			}
			catch (_:Dynamic) {}
		}
		#end
		return false;
	}

	public static function cleanupPoisonedModUrlsOnce():Int
	{
		var removed:Int = 0;
		#if sys
		try
		{
			if (flixel.FlxG.save != null && flixel.FlxG.save.data != null && flixel.FlxG.save.data.cleanedPoisoned602414V1 == true)
				return 0;
		}
		catch (_:Dynamic) {}
		try
		{
			var modsDir = mobile.StorageUtil.getModsDirectory();
			if (FileSystem.exists(modsDir) && FileSystem.isDirectory(modsDir))
			{
				for (entry in FileSystem.readDirectory(modsDir))
				{
					if (entry == null || entry.startsWith('.')) continue;
					var dir = modsDir + entry;
					var urlFile = dir + '/mod_url.txt';
					try
					{
						if (!FileSystem.exists(urlFile) || FileSystem.isDirectory(urlFile)) continue;
						var url = sanitizeMirrorUrl(File.getContent(urlFile));
						if (url == 'https://gamebanana.com/mods/602414' && !isLikelySkyRebornMod(dir, entry))
						{
							FileSystem.deleteFile(urlFile);
							removed++;
							trace('[GameBananaClient] Removed poisoned mod_url.txt (602414) from: ' + entry);
						}
					}
					catch (_:Dynamic) {}
				}
			}
		}
		catch (_:Dynamic) {}
		try
		{
			if (flixel.FlxG.save != null && flixel.FlxG.save.data != null)
			{
				flixel.FlxG.save.data.cleanedPoisoned602414V1 = true;
				flixel.FlxG.save.flush();
			}
		}
		catch (_:Dynamic) {}
		#end
		return removed;
	}

	public static function isArchiveSupported(fileName:String):Bool
	{
		if (fileName == null) return false;
		var low = fileName.toLowerCase().trim();
		return low.endsWith('.zip') || low.endsWith('.7z') || low.endsWith('.tar') || low.endsWith('.tgz') || low.endsWith('.tar.gz') || low.endsWith('.rar');
	}

	public static function formatBytes(bytes:Float):String
	{
		if (bytes <= 0) return '0 B';
		if (bytes < 1024) return Std.int(bytes) + ' B';
		if (bytes < 1024 * 1024) return (Math.round((bytes / 1024) * 10) / 10) + ' KB';
		if (bytes < 1024 * 1024 * 1024) return (Math.round((bytes / (1024 * 1024)) * 10) / 10) + ' MB';
		return (Math.round((bytes / (1024 * 1024 * 1024)) * 100) / 100) + ' GB';
	}

	public static function formatEta(sec:Float):String
	{
		if (sec < 0 || Math.isNaN(sec) || !Math.isFinite(sec)) return '';
		var s = Std.int(Math.ceil(sec));
		if (s < 60) return '${s}s';
		var m = Std.int(s / 60);
		var rem = s % 60;
		return '${m}m ${rem}s';
	}

	public static function searchMods(
		query:String,
		page:Int,
		sortIdx:Int,
		categoryId:Int,
		collectionId:String,
		onDone:Array<GBModSummary>->String->Void
	)
	{
		#if sys
		var safePage = page < 1 ? 1 : page;
		var sortInfo = SORTS[(sortIdx >= 0 && sortIdx < SORTS.length) ? sortIdx : 0];
		var trimmed = query != null ? query.trim() : '';

		var url:String;
		if (collectionId != null && collectionId.trim().length > 0)
		{
			url = 'https://gamebanana.com/apiv11/Collection/${collectionId.trim().urlEncode()}/Items?_nPage=${safePage}&_nPerpage=10';
		}
		else if (trimmed.length > 0)
		{
			url = 'https://gamebanana.com/apiv11/Game/${GAME_ID}/Subfeed?_nPage=${safePage}&_sSort=${sortInfo.subfeed}&_csvModelInclusions=Mod&_sName=${trimmed.urlEncode()}';
		}
		else if (categoryId > 0)
		{
			url = 'https://gamebanana.com/apiv11/Mod/Index?_nPerpage=10&_aFilters[Generic_Category]=${categoryId}&_nPage=${safePage}&_sOrder=${sortInfo.index}';
		}
		else
		{
			// Default "All" to Mod Folders (43771) so GameBanana Executables don't clutter the browser
			url = 'https://gamebanana.com/apiv11/Mod/Index?_nPerpage=10&_aFilters[Generic_Category]=43771&_nPage=${safePage}&_sOrder=${sortInfo.index}';
		}

		Thread.create(function() {
			var res = httpGetBytes(url, 15.0, null, null, null);
			if (!res.ok)
			{
				queueMain(function() onDone(null, res.error));
				return;
			}
			try
			{
				var json:Dynamic = Json.parse(res.bytes.toString());
				if (json == null)
				{
					queueMain(function() onDone(null, 'Empty response from GameBanana'));
					return;
				}
				if (Reflect.field(json, '_sErrorCode') != null)
				{
					var em = Std.string(Reflect.field(json, '_sErrorMessage'));
					queueMain(function() onDone(null, em));
					return;
				}
				var recs:Array<Dynamic> = cast Reflect.field(json, '_aRecords');
				var out:Array<GBModSummary> = [];
				if (recs != null)
				{
					for (r in recs)
					{
						if (r == null) continue;
						var idVal:Dynamic = Reflect.field(r, '_idRow');
						var idInt:Int = idVal != null ? Std.int(Std.parseFloat(Std.string(idVal))) : 0;
						if (idInt <= 0) continue;
						var nameStr = Reflect.field(r, '_sName') != null ? Std.string(Reflect.field(r, '_sName')) : 'Mod #$idInt';
						var profUrl = Reflect.field(r, '_sProfileUrl') != null ? Std.string(Reflect.field(r, '_sProfileUrl')) : (MOD_URL_PREFIX + idInt);
						var verStr = Reflect.field(r, '_sVersion') != null ? Std.string(Reflect.field(r, '_sVersion')) : '';
						var likesVal:Dynamic = Reflect.field(r, '_nLikeCount');
						var likesInt:Int = likesVal != null ? Std.int(Std.parseFloat(Std.string(likesVal))) : 0;
						var catName = '';
						var rootCat:Dynamic = Reflect.field(r, '_aRootCategory');
						if (rootCat != null && Reflect.field(rootCat, '_sName') != null)
							catName = Std.string(Reflect.field(rootCat, '_sName'));
						if (catName.toLowerCase() == 'executables') continue;
						var thumb = '';
						var pm:Dynamic = Reflect.field(r, '_aPreviewMedia');
						if (pm != null)
						{
							var imgs:Array<Dynamic> = cast Reflect.field(pm, '_aImages');
							if (imgs != null && imgs.length > 0 && imgs[0] != null)
							{
								var baseUrl = Reflect.field(imgs[0], '_sBaseUrl');
								var f220 = Reflect.field(imgs[0], '_sFile220');
								var f530 = Reflect.field(imgs[0], '_sFile530');
								var fDef = Reflect.field(imgs[0], '_sFile');
								var pick = f220 != null ? f220 : (f530 != null ? f530 : fDef);
								if (baseUrl != null && pick != null)
									thumb = Std.string(baseUrl) + '/' + Std.string(pick);
							}
						}
						out.push({
							id: idInt,
							name: nameStr,
							profileUrl: sanitizeModPageUrl(profUrl).length > 0 ? sanitizeModPageUrl(profUrl) : (MOD_URL_PREFIX + idInt),
							thumbUrl: thumb,
							category: catName,
							version: verStr,
							likes: likesInt
						});
						if (out.length >= 10) break;
					}
				}
				queueMain(function() onDone(out, null));
			}
			catch (e:Dynamic)
			{
				queueMain(function() onDone(null, Std.string(e)));
			}
		});
		#else
		onDone(null, 'Not supported on this platform');
		#end
	}

	public static function getModDownloads(modId:Int, onDone:GBDownloadPage->String->Void)
	{
		#if sys
		if (modId <= 0)
		{
			onDone(null, 'Invalid mod ID');
			return;
		}
		Thread.create(function() {
			var url = 'https://gamebanana.com/apiv11/Mod/${modId}/DownloadPage';
			var res = httpGetBytes(url, 15.0, null, null, null);
			if (!res.ok)
			{
				queueMain(function() onDone(null, res.error));
				return;
			}
			try
			{
				var json:Dynamic = Json.parse(res.bytes.toString());
				if (json == null)
				{
					queueMain(function() onDone(null, 'Empty DownloadPage response'));
					return;
				}
				if (Reflect.field(json, '_sErrorCode') != null)
				{
					queueMain(function() onDone(null, Std.string(Reflect.field(json, '_sErrorMessage'))));
					return;
				}
				var page:GBDownloadPage = {
					trashed: Reflect.field(json, '_bIsTrashed') == true,
					withheld: Reflect.field(json, '_bIsWithheld') == true,
					files: [],
					altSources: []
				};
				var rawFiles:Array<Dynamic> = cast Reflect.field(json, '_aFiles');
				if (rawFiles != null)
				{
					for (f in rawFiles)
					{
						if (f == null) continue;
						var fn = Reflect.field(f, '_sFile') != null ? Std.string(Reflect.field(f, '_sFile')) : 'mod.zip';
						var desc = Reflect.field(f, '_sDescription') != null ? Std.string(Reflect.field(f, '_sDescription')) : '';
						var dlUrl = Reflect.field(f, '_sDownloadUrl') != null ? Std.string(Reflect.field(f, '_sDownloadUrl')) : '';
						var szRaw:Dynamic = Reflect.field(f, '_nFilesize');
						var sz:Float = szRaw != null ? Std.parseFloat(Std.string(szRaw)) : 0;
						if (Math.isNaN(sz)) sz = 0;
						if (dlUrl.length == 0) continue;
						page.files.push({
							name: fn,
							description: desc,
							url: dlUrl,
							size: sz,
							supported: isArchiveSupported(fn)
						});
					}
				}
				var rawAlts:Array<Dynamic> = cast Reflect.field(json, '_aAlternateFileSources');
				if (rawAlts != null)
				{
					for (a in rawAlts)
					{
						if (a == null) continue;
						var aUrl = Reflect.field(a, 'url') != null ? Std.string(Reflect.field(a, 'url')) : '';
						var aDesc = Reflect.field(a, 'description') != null ? Std.string(Reflect.field(a, 'description')) : 'Alternate Mirror';
						if (aUrl.startsWith('https://') || aUrl.startsWith('http://'))
							page.altSources.push({description: aDesc, url: aUrl});
					}
				}
				queueMain(function() onDone(page, null));
			}
			catch (e:Dynamic)
			{
				queueMain(function() onDone(null, Std.string(e)));
			}
		});
		#else
		onDone(null, 'Not supported on this platform');
		#end
	}

	public static function loadThumb(url:String, onDone:BitmapData->Void)
	{
		#if sys
		if (url == null || (!url.startsWith('https://') && !url.startsWith('http://')))
		{
			onDone(null);
			return;
		}
		_thumbMutex.acquire();
		if (_thumbCache.exists(url))
		{
			var cached = _thumbCache.get(url);
			_thumbMutex.release();
			onDone(cached);
			return;
		}
		if (_thumbLoading.exists(url))
		{
			_thumbMutex.release();
			return;
		}
		_thumbLoading.set(url, true);
		_thumbMutex.release();

		Thread.create(function() {
			var res = httpGetBytes(url, 10.0, null, null, null);
			var bmp:BitmapData = null;
			if (res.ok && res.bytes != null && res.bytes.length > 0)
			{
				try
				{
					bmp = BitmapData.fromBytes(res.bytes);
				}
				catch (_:Dynamic) { bmp = null; }
			}
			_thumbMutex.acquire();
			_thumbLoading.remove(url);
			if (bmp != null)
			{
				_thumbCache.set(url, bmp);
				_thumbOrder.remove(url);
				_thumbOrder.push(url);
				while (_thumbOrder.length > MAX_THUMB_CACHE)
				{
					var oldKey = _thumbOrder.shift();
					var oldBmp = _thumbCache.get(oldKey);
					_thumbCache.remove(oldKey);
					if (oldBmp != null)
						try { oldBmp.dispose(); } catch (_:Dynamic) {}
				}
			}
			_thumbMutex.release();
			if (bmp != null)
				queueMain(function() onDone(bmp));
		});
		#end
	}

	static function deleteTempArchive(path:String)
	{
		#if sys
		if (path == null || path.length == 0) return;
		try
		{
			if (FileSystem.exists(path) && !FileSystem.isDirectory(path))
				FileSystem.deleteFile(path);
		}
		catch (_:Dynamic) {}
		backend.ModImporter.cleanupCachedArchive(path);
		#end
	}

	/** Starts a persistent background download + install tracked globally via activeDownloads & GameBananaToastOverlay. */
	public static function startBackgroundDownload(
		downloadUrl:String,
		fileName:String,
		modTitle:String,
		modPageUrl:String,
		?onInstalled:String->Void,
		?onFailed:String->Void
	):GBDownloadTask
	{
		var effectiveUrl = downloadUrl;
		var driveId = extractGoogleDriveFileId(downloadUrl);
		if (driveId.length > 0)
			effectiveUrl = buildGoogleDriveDownloadUrl(driveId);

		var existing = findTaskByUrl(effectiveUrl);
		if (existing != null)
		{
			if (onInstalled != null) existing.onInstalled = onInstalled;
			if (onFailed != null) existing.onFailed = onFailed;
			GameBananaToastOverlay.ensureActive();
			return existing;
		}

		var task = new GBDownloadTask(effectiveUrl, fileName, modTitle, modPageUrl, onInstalled, onFailed);
		activeDownloads.push(task);
		// Prune stale dismissed entries so the array stays small
		var kept:Array<GBDownloadTask> = [];
		for (t in activeDownloads)
			if (t != null && !t.dismissed) kept.push(t);
		activeDownloads = kept;

		GameBananaToastOverlay.ensureActive();

		#if sys
		Thread.create(function() {
			var tmpDir = mobile.StorageUtil.getModsDirectory() + '.gb_tmp';
			try
			{
				if (!FileSystem.exists(tmpDir))
					FileSystem.createDirectory(tmpDir);
			}
			catch (_:Dynamic) {}

			var safeName = sanitizeTempFileName(task.fileName);
			var stampTag = Std.string(Std.int(haxe.Timer.stamp() * 1000) & 0x7FFFFFFF) + '_' + Std.random(999999);
			var destPath = tmpDir + '/' + stampTag + '_' + safeName;

			var startStamp = Sys.time();
			var lastTick = startStamp;
			var lastGot:Float = 0;

			queueMain(function() {
				task.phase = 'Connecting...';
				task.progress = 0.03;
			});

			var dl = downloadFileFast(effectiveUrl, 30.0, destPath, function() return task.cancelled, function(got:Float, total:Float) {
				var now = Sys.time();
				var dt = now - lastTick;
				if (dt >= 0.12 || (total > 0 && got >= total))
				{
					var instSpeed = dt > 0.001 ? ((got - lastGot) / dt) : 0;
					lastTick = now;
					lastGot = got;
					queueMain(function() {
						task.got = got;
						task.total = total;
						if (instSpeed > 0)
							task.speedBps = task.speedBps > 0 ? (task.speedBps * 0.65 + instSpeed * 0.35) : instSpeed;
						task.progress = total > 0 ? Math.min(1.0, got / total) : 0.0;
						task.etaSec = (total > 0 && task.speedBps > 1024) ? ((total - got) / task.speedBps) : -1;
						task.phase = 'Downloading...';
					});
				}
			}, function(detectedName:String) {
				if (detectedName != null && detectedName.trim().length > 0)
				{
					queueMain(function() {
						task.fileName = detectedName.trim();
					});
				}
			});

			if (!dl.ok)
			{
				deleteTempArchive(destPath);
				queueMain(function() {
					task.done = true;
					task.ok = false;
					task.error = dl.error;
					task.phase = (dl.error == 'cancelled') ? 'Cancelled' : ('Error: ' + dl.error);
					task.finishStamp = haxe.Timer.stamp();
					task.speedBps = 0;
					task.etaSec = -1;
					var failCb = task.onFailed;
					task.onFailed = null;
					if (failCb != null && dl.error != 'cancelled') failCb(dl.error);
				});
				return;
			}

			// Rename temp file if Content-Disposition revealed a supported extension (needed by ModImporter)
			if (dl.fileName != null && dl.fileName.length > 0)
			{
				var extSafe = sanitizeTempFileName(dl.fileName);
				if (extSafe != safeName && isArchiveSupported(extSafe))
				{
					var nextTag = Std.string(Std.int(haxe.Timer.stamp() * 1000) & 0x7FFFFFFF) + '_' + Std.random(999999);
					var newDest = tmpDir + '/' + nextTag + '_' + extSafe;
					try
					{
						FileSystem.rename(destPath, newDest);
						destPath = newDest;
					}
					catch (_:Dynamic) {}
				}
			}

			queueMain(function() {
				// On Linux, prompt user before extracting a .rar if RAR5 support (7zip-rar / unrar) is missing
				if (destPath.toLowerCase().endsWith('.rar') && !backend.ModImporter.hasRar5Support())
				{
					task.phase = backend.Language.getPhrase('rar5_status_missing', 'Missing RAR5 support');
					task.progress = 1.0;
					task.speedBps = 0;
					task.etaSec = -1;
					pendingRarPrompt = {task: task, archivePath: destPath, shown: false};
					return;
				}
				inspectAndInstallDownloadedArchive(task, destPath);
			});
		});
		#else
		task.done = true;
		task.ok = false;
		task.error = 'Not supported on this platform';
		task.phase = 'Error: Not supported';
		task.finishStamp = haxe.Timer.stamp();
		if (onFailed != null) onFailed(task.error);
		#end
		return task;
	}

	public static function failDownloadTask(task:GBDownloadTask, destPath:String, err:String)
	{
		deleteTempArchive(destPath);
		if (task == null) return;
		task.done = true;
		task.ok = false;
		task.error = err;
		task.phase = (err == 'cancelled') ? 'Cancelled' : ('Error: ' + err);
		task.finishStamp = haxe.Timer.stamp();
		task.speedBps = 0;
		task.etaSec = -1;
		var failCb = task.onFailed;
		task.onFailed = null;
		if (failCb != null && err != 'cancelled') failCb(err);
	}

	public static function inspectAndInstallDownloadedArchive(task:GBDownloadTask, destPath:String)
	{
		task.phase = 'Inspecting archive...';
		task.progress = 1.0;
		task.speedBps = 0;
		task.etaSec = -1;
		backend.ModImporter.inspectAsync(destPath, function(info) {
			if (task.cancelled)
			{
				backend.ModImporter.cleanupPreview(info);
				failDownloadTask(task, destPath, 'cancelled');
				return;
			}
			if (info == null || !info.valid)
			{
				var err = (info != null && info.error != null && info.error.length > 0) ? info.error : 'Invalid mod archive';
				backend.ModImporter.cleanupPreview(info);
				failDownloadTask(task, destPath, err);
				return;
			}
			var targetFolder = info.folderName;
			task.phase = 'Installing "$targetFolder"...';
			backend.ModImporter.extractAsync(info, function(ok:Bool, err:String) {
				if (!ok && err != null && err.indexOf('RAR5 requires') >= 0 && !backend.ModImporter.hasRar5Support())
				{
					task.phase = backend.Language.getPhrase('rar5_status_missing', 'Missing RAR5 support');
					pendingRarPrompt = {task: task, archivePath: destPath, shown: false};
					return;
				}
				deleteTempArchive(destPath);
				if (ok)
				{
					var installedFolders = backend.ModImporter.getInstalledFolders(info);
					if (installedFolders.length == 0) installedFolders = [targetFolder];
					var cleanPage = task.saveExternalUrl ? sanitizeExternalMirrorUrl(task.modUrl) : sanitizeMirrorUrl(task.modUrl);
					var cleanDl = sanitizeDlUrl(task.url);
					for (instFolder in installedFolders)
					{
						if (cleanPage.length > 0)
						{
							if (task.saveExternalUrl)
								saveLocalExternalModUrl(instFolder, cleanPage);
							else
								saveLocalModUrl(instFolder, cleanPage);
						}
						if (cleanDl.length > 0)
							saveLocalModDlUrl(instFolder, cleanDl);
						online.OnlineModSync.ensureModRegisteredAndEnabled(instFolder);
					}
					if (cleanPage.length > 0 && !task.saveExternalUrl && online.competitive.CompetitiveClient.getAuthToken().length > 0)
					{
						var idxFolders = installedFolders.copy();
						var idxUrl = cleanPage;
						sys.thread.Thread.create(function() {
							try
							{
								var merged:Array<String> = [];
								var seen:Map<String, Bool> = new Map();
								var groups:Array<Array<String>> = [];
								for (fld in idxFolders)
								{
									var fHashes = online.competitive.ChartHasher.collectModChartHashes(fld, 120);
									if (fHashes.length > 0)
									{
										groups.push(fHashes);
										for (h in fHashes)
										{
											if (merged.length >= 300) break;
											if (!seen.exists(h))
											{
												seen.set(h, true);
												merged.push(h);
											}
										}
									}
								}
								if (merged.length > 0)
									online.competitive.CompetitiveClient.indexModAsync(idxUrl, merged, null, groups.length > 1 ? groups : null);
							}
							catch (_:Dynamic) {}
						});
					}
					task.done = true;
					task.ok = true;
					task.folderName = targetFolder;
					task.phase = (installedFolders.length > 1)
						? ('Installed ${installedFolders.length} mods: ' + installedFolders.join(', '))
						: ('Installed: $targetFolder');
					task.finishStamp = haxe.Timer.stamp();
					try { flixel.FlxG.sound.play(backend.Paths.sound('confirmMenu'), 0.6); } catch (_:Dynamic) {}
					var cb = task.onInstalled;
					task.onInstalled = null;
					if (cb != null) cb(targetFolder);
				}
				else
				{
					var msg = (err != null && err.length > 0) ? err : 'Extraction failed';
					failDownloadTask(task, destPath, msg);
					try { flixel.FlxG.sound.play(backend.Paths.sound('cancelMenu'), 0.55); } catch (_:Dynamic) {}
				}
			});
		});
	}

	/** Starts a Google Drive single-file download directly from any supported Drive URL. */
	public static function startGoogleDriveDownload(
		driveUrl:String,
		?modTitle:String = '',
		?onInstalled:String->Void,
		?onFailed:String->Void,
		?fileNameHint:String = '',
		?modPageUrlOverride:String = ''
	):GBDownloadTask
	{
		var cleanUrl = sanitizeGoogleDriveUrl(driveUrl);
		var fileId = extractGoogleDriveFileId(driveUrl);
		if (cleanUrl.length == 0 || fileId.length == 0)
		{
			var bad = new GBDownloadTask(driveUrl != null ? driveUrl : '', 'drive_mod.zip', modTitle, '');
			bad.done = true;
			bad.ok = false;
			bad.error = 'Invalid Google Drive file URL';
			bad.phase = 'Error: Invalid Google Drive URL';
			bad.finishStamp = haxe.Timer.stamp();
			if (onFailed != null) onFailed(bad.error);
			return bad;
		}
		var title = (modTitle != null && modTitle.trim().length > 0) ? modTitle.trim() : ('Drive ' + fileId.substr(0, 8));
		var fn = (fileNameHint != null && fileNameHint.trim().length > 0) ? fileNameHint.trim() : (title + '.zip');
		var cleanOverride = sanitizeMirrorUrl(modPageUrlOverride);
		var saveModUrl = (cleanOverride.length > 0) ? cleanOverride : cleanUrl;
		return startBackgroundDownload(buildGoogleDriveDownloadUrl(fileId), fn, title, saveModUrl, onInstalled, onFailed);
	}

	static function sanitizeDriveRelSegment(raw:String):String
	{
		if (raw == null) return '';
		var s = raw.trim();
		if (s.length == 0 || s == '.' || s == '..') return '';
		var out = new StringBuf();
		for (i in 0...s.length)
		{
			var c = s.charCodeAt(i);
			if (c < 32 || c == 127 || c == 47 || c == 92 || c == 58 || c == 42 || c == 63 || c == 34 || c == 60 || c == 62 || c == 124)
				out.addChar(95);
			else
				out.addChar(c);
		}
		var res = out.toString().trim();
		while (res.endsWith('.') || res.endsWith(' '))
			res = res.substr(0, res.length - 1);
		if (res.length == 0 || res == '.' || res == '..') return '';
		return res.length > 120 ? res.substr(0, 120) : res;
	}

	static function isBlockedDriveFolderFile(name:String):Bool
	{
		if (name == null) return true;
		var low = name.trim().toLowerCase();
		if (low.length == 0) return true;
		var blocked = [
			'.exe', '.bat', '.cmd', '.com', '.msi', '.scr', '.pif',
			'.vbs', '.vbe', '.ps1', '.sh', '.dll', '.so', '.dylib',
			'.jar', '.appimage', '.apk'
		];
		for (ext in blocked)
			if (low.endsWith(ext)) return true;
		return false;
	}

	#if sys
	static function ensureDirTree(dir:String)
	{
		if (dir == null || dir.length == 0) return;
		var norm = dir.replace('\\', '/');
		var parts = norm.split('/');
		var cur = norm.startsWith('/') ? '/' : '';
		for (p in parts)
		{
			if (p == null || p.length == 0) continue;
			if (cur.length == 0) cur = p;
			else if (cur == '/') cur = '/' + p;
			else cur = cur + '/' + p;
			if (cur.length == 2 && cur.charCodeAt(1) == 58) continue;
			try
			{
				if (!FileSystem.exists(cur))
					FileSystem.createDirectory(cur);
			}
			catch (_:Dynamic) {}
		}
	}

	static function copyDirTree(src:String, dst:String)
	{
		ensureDirTree(dst);
		for (entry in FileSystem.readDirectory(src))
		{
			var s = haxe.io.Path.join([src, entry]);
			var d = haxe.io.Path.join([dst, entry]);
			if (FileSystem.isDirectory(s))
				copyDirTree(s, d);
			else
				File.copy(s, d);
		}
	}

	static function looksLikeModRoot(dir:String):Bool
	{
		var markers = ['pack.json', 'data', 'songs', 'images', 'weeks', 'characters', 'stages', 'scripts', '_polymod_meta.json'];
		for (m in markers)
		{
			try
			{
				if (FileSystem.exists(haxe.io.Path.join([dir, m])))
					return true;
			}
			catch (_:Dynamic) {}
		}
		return false;
	}
	#end

	/**
	 * Recursively downloads a public Google Drive mod folder (no ZIP required) into a staged
	 * .gb_tmp directory, then moves it into mods/<folderName>/ and registers it like a normal install.
	 */
	public static function startGoogleDriveFolderDownload(
		folderUrlOrId:String,
		?folderTitle:String = '',
		?onInstalled:String->Void,
		?onFailed:String->Void,
		?modPageUrlOverride:String = ''
	):GBDownloadTask
	{
		var folderId = extractGoogleDriveFolderId(folderUrlOrId);
		if (folderId.length == 0 && folderUrlOrId != null)
		{
			var rawId = folderUrlOrId.trim();
			var idOnlyRe = ~/^[A-Za-z0-9_-]{10,128}$/;
			if (idOnlyRe.match(rawId)) folderId = rawId;
		}
		var cleanUrl = (folderId.length > 0) ? ('https://drive.google.com/drive/folders/' + folderId) : '';
		if (cleanUrl.length == 0)
		{
			var bad = new GBDownloadTask(folderUrlOrId != null ? folderUrlOrId : '', 'drive_folder', folderTitle, '');
			bad.done = true;
			bad.ok = false;
			bad.error = 'Invalid Google Drive folder URL';
			bad.phase = 'Error: Invalid Google Drive folder URL';
			bad.finishStamp = haxe.Timer.stamp();
			if (onFailed != null) onFailed(bad.error);
			return bad;
		}
		var title = (folderTitle != null && folderTitle.trim().length > 0) ? folderTitle.trim() : ('Drive_' + folderId.substr(0, 8));
		var cleanOverride = sanitizeMirrorUrl(modPageUrlOverride);
		var saveModUrl = (cleanOverride.length > 0) ? cleanOverride : cleanUrl;
		var task = new GBDownloadTask(cleanUrl, title, title, saveModUrl, onInstalled, onFailed);
		task.phase = 'Scanning Drive folder...';
		task.progress = 0.0;
		activeDownloads.push(task);
		var kept:Array<GBDownloadTask> = [];
		for (t in activeDownloads)
			if (t != null && !t.dismissed) kept.push(t);
		activeDownloads = kept;
		GameBananaToastOverlay.ensureActive();

		#if sys
		var isCancelledFn = function():Bool return task.cancelled;
		Thread.create(function() {
			var MAX_DEPTH = 10;
			var MAX_FILES = 2500;
			var MAX_TOTAL_BYTES:Float = 2.0 * 1024.0 * 1024.0 * 1024.0;
			var tmpDir = FileSystem.absolutePath(mobile.StorageUtil.getModsDirectory() + '.gb_tmp');
			var stampTag = Std.string(Std.int(haxe.Timer.stamp() * 1000) & 0x7FFFFFFF) + '_' + Std.random(999999);
			var stageDir = FileSystem.absolutePath(haxe.io.Path.join([tmpDir, 'gdfolder_' + stampTag]));
			try
			{
				ensureDirTree(stageDir);
				var visited:Map<String, Bool> = new Map();
				var files:Array<{id:String, relPath:String, name:String}> = [];
				var skippedBlocked = 0;
				var rootName = sanitizeDriveRelSegment(folderTitle);
				var queue:Array<{id:String, relDir:String, depth:Int}> = [{id: folderId, relDir: '', depth: 0}];
				var scanErr = '';
				while (queue.length > 0)
				{
					if (task.cancelled)
					{
						deleteDirTree(stageDir);
						queueMain(function() failDownloadTask(task, '', 'cancelled'));
						return;
					}
					var cur = queue.shift();
					if (cur == null || visited.exists(cur.id)) continue;
					if (cur.depth > MAX_DEPTH) continue;
					visited.set(cur.id, true);

					var listUrl = 'https://drive.google.com/embeddedfolderview?id=' + cur.id + '#list';
					var res = httpGetBytes(listUrl, 15.0, null, isCancelledFn, null);
					if (!res.ok || res.bytes == null)
					{
						if (cur.depth == 0)
						{
							scanErr = (res.error != null && res.error.length > 0) ? res.error : 'Failed to scan Drive folder';
							break;
						}
						continue;
					}
					var parsed = parseGoogleDriveFolderHtml(res.bytes.toString());
					if (parsed.error != null)
					{
						if (cur.depth == 0)
						{
							scanErr = parsed.error;
							break;
						}
						continue;
					}
					if (cur.depth == 0 && rootName.length == 0 && parsed.title != null && parsed.title.length > 0)
						rootName = sanitizeDriveRelSegment(parsed.title);

					for (entry in parsed.entries)
					{
						var seg = sanitizeDriveRelSegment(entry.name);
						if (seg.length == 0) continue;
						var rel = (cur.relDir.length > 0) ? (cur.relDir + '/' + seg) : seg;
						if (entry.isFolder)
						{
							if (cur.depth + 1 <= MAX_DEPTH && !visited.exists(entry.id))
								queue.push({id: entry.id, relDir: rel, depth: cur.depth + 1});
						}
						else
						{
							if (isBlockedDriveFolderFile(seg))
							{
								skippedBlocked++;
								continue;
							}
							if (files.length >= MAX_FILES)
							{
								scanErr = 'Folder has more than $MAX_FILES files (limit exceeded).';
								break;
							}
							files.push({id: entry.id, relPath: rel, name: seg});
						}
					}
					if (scanErr.length > 0) break;
					var countSnap = files.length;
					queueMain(function() {
						if (!task.done) task.phase = 'Scanning Drive folder... ($countSnap files)';
					});
				}

				if (scanErr.length > 0)
				{
					deleteDirTree(stageDir);
					queueMain(function() failDownloadTask(task, '', scanErr));
					return;
				}
				if (files.length == 0)
				{
					deleteDirTree(stageDir);
					queueMain(function() failDownloadTask(task, '', 'No downloadable mod files found in Drive folder.'));
					return;
				}

				var totalFiles = files.length;
				var nextIdx = 0;
				var doneFiles = 0;
				var failedFiles = 0;
				var bytesTotal:Float = 0;
				var firstErr = '';
				var sizeExceeded = false;
				var mtx = new Mutex();
				var workerCount = totalFiles < 3 ? totalFiles : 3;
				var workersFinished = 0;
				var doneLock = new Mutex();
				var startStamp = Sys.time();
				var lastEmit = 0.0;

				for (_ in 0...workerCount)
				{
					Thread.create(function() {
						while (true)
						{
							if (task.cancelled) break;
							var idx = -1;
							mtx.acquire();
							if (!sizeExceeded && nextIdx < totalFiles)
							{
								idx = nextIdx;
								nextIdx++;
							}
							mtx.release();
							if (idx < 0) break;

							var f = files[idx];
							var absDest = haxe.io.Path.join([stageDir, f.relPath]);
							ensureDirTree(haxe.io.Path.directory(absDest));
							var dlUrl = buildGoogleDriveDownloadUrl(f.id);
							var ok = false;
							var lastErr = '';
							for (attempt in 0...2)
							{
								if (task.cancelled) break;
								var dl = httpGetBytes(dlUrl, 45.0, absDest, isCancelledFn, null);
								if (dl.ok && FileSystem.exists(absDest))
								{
									ok = true;
									break;
								}
								lastErr = (dl.error != null) ? dl.error : 'download failed';
								try { if (FileSystem.exists(absDest)) FileSystem.deleteFile(absDest); } catch (_:Dynamic) {}
								if (attempt == 0 && !task.cancelled && lastErr != 'cancelled')
									Sys.sleep(0.5);
							}
							var fSize:Float = 0;
							if (ok)
								try fSize = FileSystem.stat(absDest).size catch (_:Dynamic) {}

							var emit = false;
							var dSnap = 0;
							var bSnap:Float = 0;
							var now = Sys.time();
							mtx.acquire();
							doneFiles++;
							if (ok) bytesTotal += fSize;
							else
							{
								failedFiles++;
								if (firstErr.length == 0) firstErr = lastErr;
							}
							if (bytesTotal > MAX_TOTAL_BYTES) sizeExceeded = true;
							dSnap = doneFiles;
							bSnap = bytesTotal;
							if (now - lastEmit >= 0.1 || dSnap == totalFiles)
							{
								lastEmit = now;
								emit = true;
							}
							mtx.release();

							if (emit)
							{
								var elapsedSec = Math.max(0.1, now - startStamp);
								var spd = bSnap / elapsedSec;
								var fname = f.name;
								queueMain(function() {
									if (task.done) return;
									task.got = bSnap;
									task.speedBps = spd;
									task.progress = Math.min(0.98, dSnap / totalFiles);
									task.phase = 'Downloading folder ($dSnap/$totalFiles) · $fname';
								});
							}
						}
						doneLock.acquire();
						workersFinished++;
						doneLock.release();
					});
				}

				while (true)
				{
					doneLock.acquire();
					var fin = (workersFinished >= workerCount);
					doneLock.release();
					if (fin) break;
					Sys.sleep(0.05);
				}

				if (task.cancelled)
				{
					deleteDirTree(stageDir);
					queueMain(function() failDownloadTask(task, '', 'cancelled'));
					return;
				}
				if (sizeExceeded)
				{
					deleteDirTree(stageDir);
					queueMain(function() failDownloadTask(task, '', 'Drive folder exceeded 2 GB limit.'));
					return;
				}
				if (doneFiles - failedFiles <= 0 || failedFiles > Math.max(3, Math.ceil(totalFiles * 0.1)))
				{
					deleteDirTree(stageDir);
					var errMsg = (firstErr.length > 0 ? firstErr : 'Drive folder download failed') + ' ($failedFiles/$totalFiles failed)';
					queueMain(function() failDownloadTask(task, '', errMsg));
					return;
				}

				// Unwrap single wrapper folder (e.g. "Mod Pack" -> "vswhitty/") when outer dir has no mod files
				var srcRoot = stageDir;
				if (rootName.length == 0) rootName = 'Drive_' + folderId.substr(0, 8);
				var targetFolder = rootName;
				if (!looksLikeModRoot(stageDir))
				{
					var topItems = FileSystem.readDirectory(stageDir);
					if (topItems.length == 1)
					{
						var only = haxe.io.Path.join([stageDir, topItems[0]]);
						if (FileSystem.isDirectory(only) && looksLikeModRoot(only))
						{
							srcRoot = only;
							var innerSeg = sanitizeDriveRelSegment(topItems[0]);
							if (innerSeg.length > 0) targetFolder = innerSeg;
						}
					}
				}

				var modsDir = mobile.StorageUtil.getModsDirectory();
				var finalName = targetFolder;
				var finalDir = haxe.io.Path.join([modsDir, finalName]);
				var suffix = 2;
				while (FileSystem.exists(finalDir) && suffix < 100)
				{
					finalName = targetFolder + '_' + suffix;
					finalDir = haxe.io.Path.join([modsDir, finalName]);
					suffix++;
				}

				var moved = false;
				try
				{
					FileSystem.rename(srcRoot, finalDir);
					moved = FileSystem.exists(finalDir);
				}
				catch (_:Dynamic)
				{
					moved = false;
				}
				if (!moved)
					copyDirTree(srcRoot, finalDir);
				deleteDirTree(stageDir);

				var installedName = finalName;
				var skippedNote = (skippedBlocked > 0) ? ' ($skippedBlocked blocked)' : '';
				var partialNote = (failedFiles > 0) ? ' ($failedFiles skipped)' : '';
				queueMain(function() {
					if (saveModUrl.length > 0)
						saveLocalModUrl(installedName, saveModUrl);
					online.OnlineModSync.ensureModRegisteredAndEnabled(installedName);
					if (online.competitive.CompetitiveClient.getAuthToken().length > 0)
					{
						var idxFolder = installedName;
						var idxUrl = saveModUrl;
						Thread.create(function() {
							try
							{
								var hashes = online.competitive.ChartHasher.collectModChartHashes(idxFolder, 120);
								if (hashes.length > 0)
									online.competitive.CompetitiveClient.indexModAsync(idxUrl, hashes, null, null);
							}
							catch (_:Dynamic) {}
						});
					}
					task.done = true;
					task.ok = true;
					task.progress = 1.0;
					task.speedBps = 0;
					task.etaSec = -1;
					task.folderName = installedName;
					task.phase = 'Installed: $installedName$skippedNote$partialNote';
					task.finishStamp = haxe.Timer.stamp();
					try { flixel.FlxG.sound.play(backend.Paths.sound('confirmMenu'), 0.6); } catch (_:Dynamic) {}
					var cb = task.onInstalled;
					task.onInstalled = null;
					if (cb != null) cb(installedName);
				});
			}
			catch (e:Dynamic)
			{
				var msg = Std.string(e);
				deleteDirTree(stageDir);
				queueMain(function() failDownloadTask(task, '', msg));
			}
		});
		#else
		failDownloadTask(task, '', 'Not supported on this platform');
		#end
		return task;
	}

	static function sanitizeTempFileName(raw:String):String
	{
		if (raw == null || raw.trim().length == 0) return 'mod.zip';
		var s = raw.trim();
		var out = new StringBuf();
		for (i in 0...s.length)
		{
			var c = s.charCodeAt(i);
			var ok = (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 46 || c == 45 || c == 95;
			out.addChar(ok ? c : 95);
		}
		var res = out.toString();
		return res.length > 64 ? res.substr(res.length - 64) : res;
	}

	#if sys
	static function parseHttpUrl(url:String):{secure:Bool, host:String, port:Int, path:String}
	{
		if (url == null) return null;
		var s = url.trim();
		var secure = false;
		var rest = '';
		if (s.startsWith('https://'))
		{
			secure = true;
			rest = s.substr(8);
		}
		else if (s.startsWith('http://'))
		{
			secure = false;
			rest = s.substr(7);
		}
		else
		{
			return null;
		}
		var slashIdx = rest.indexOf('/');
		var hostPort = slashIdx >= 0 ? rest.substr(0, slashIdx) : rest;
		var path = slashIdx >= 0 ? rest.substr(slashIdx) : '/';
		if (hostPort.length == 0) return null;
		var colonIdx = hostPort.indexOf(':');
		var host = colonIdx >= 0 ? hostPort.substr(0, colonIdx) : hostPort;
		var port = secure ? 443 : 80;
		if (colonIdx >= 0)
		{
			var p = Std.parseInt(hostPort.substr(colonIdx + 1));
			if (p != null && p > 0 && p <= 65535) port = p;
		}
		return {secure: secure, host: host, port: port, path: path};
	}

	static function readByteWithRetry(inp:haxe.io.Input, isCancelled:Void->Bool, idleTimeoutSec:Float):Int
	{
		var lastOk = Sys.time();
		while (true)
		{
			if (isCancelled != null && isCancelled())
				throw 'cancelled';
			try
			{
				return inp.readByte();
			}
			catch (e:haxe.io.Error)
			{
				switch (e)
				{
					case Blocked:
						if (Sys.time() - lastOk > idleTimeoutSec) throw 'Connection timed out';
						Sys.sleep(0.01);
					default:
						throw e;
				}
			}
		}
	}

	static function readBytesWithRetry(inp:haxe.io.Input, buf:Bytes, pos:Int, len:Int, isCancelled:Void->Bool, idleTimeoutSec:Float):Int
	{
		var lastOk = Sys.time();
		while (true)
		{
			if (isCancelled != null && isCancelled())
				throw 'cancelled';
			try
			{
				return inp.readBytes(buf, pos, len);
			}
			catch (e:haxe.io.Error)
			{
				switch (e)
				{
					case Blocked:
						if (Sys.time() - lastOk > idleTimeoutSec) throw 'Connection timed out';
						Sys.sleep(0.01);
					default:
						throw e;
				}
			}
		}
	}

	static function parseContentDispositionFilename(val:String):String
	{
		if (val == null || val.length == 0) return '';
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

	static function extractDriveConfirmUrl(html:String):String
	{
		if (html == null || html.length == 0) return '';
		var formRe = ~/<form[^>]*id=["']download-form["'][^>]*action=["']([^"']+)["'][^>]*>/i;
		var actionUrl = 'https://drive.usercontent.google.com/download';
		if (formRe.match(html))
			actionUrl = StringTools.htmlUnescape(formRe.matched(1).trim());
		else if (html.indexOf('download-form') < 0 && html.indexOf('Virus scan warning') < 0)
			return '';

		var params:Array<String> = [];
		var inputRe = ~/<input[^>]*name=["']([^"']+)["'][^>]*value=["']([^"']*)["'][^>]*>/ig;
		var pos = 0;
		while (inputRe.matchSub(html, pos))
		{
			var k = inputRe.matched(1).trim();
			var v = StringTools.htmlUnescape(inputRe.matched(2));
			params.push(StringTools.urlEncode(k) + '=' + StringTools.urlEncode(v));
			var pInfo = inputRe.matchedPos();
			pos = pInfo.pos + pInfo.len;
		}
		if (params.length == 0) return '';
		return actionUrl + (actionUrl.indexOf('?') >= 0 ? '&' : '?') + params.join('&');
	}

	static inline final PARALLEL_STREAMS:Int = 4;
	static inline final PARALLEL_MIN_BYTES:Float = 4194304.0; // 4 MB
	static inline final WRITE_BUF_BYTES:Int = 262144; // 256 KB write batching (cuts Android FUSE syscalls)
	static inline final SEGMENT_MAX_RETRIES:Int = 3;

	static function isDriveHostName(host:String):Bool
	{
		if (host == null) return false;
		var hostLow = host.toLowerCase();
		return hostLow.indexOf('drive.google.com') >= 0
			|| hostLow.indexOf('drive.usercontent.google.com') >= 0
			|| hostLow.indexOf('googleusercontent.com') >= 0;
	}

	static function formatRangeInt(v:Float):String
	{
		var x = Math.floor(v);
		if (x <= 0 || !Math.isFinite(x)) return '0';
		var digits:Array<Int> = [];
		while (x > 0)
		{
			var q = Math.floor(x / 10.0);
			var rem = Std.int(x - q * 10.0);
			digits.push(rem);
			x = q;
		}
		var sb = new StringBuf();
		var i = digits.length - 1;
		while (i >= 0)
		{
			sb.addChar(48 + digits[i]);
			i--;
		}
		return sb.toString();
	}

	static function parseContentRangeTotal(val:String):Float
	{
		if (val == null || val.length == 0) return 0;
		var re = ~/bytes\s+\d+-\d+\/(\d+)/i;
		if (!re.match(val)) return 0;
		var t = Std.parseFloat(re.matched(1));
		return (!Math.isNaN(t) && t > 0) ? t : 0;
	}

	static function openSocketForUrl(parsed:{secure:Bool, host:String, port:Int, path:String}, timeoutSec:Float):PlainSocket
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
			return ssl;
		}
		var plain = new PlainSocket();
		plain.setTimeout(timeoutSec);
		plain.setBlocking(true);
		plain.connect(new Host(parsed.host), parsed.port);
		return plain;
	}

	static function writeBufferedChunk(outFile:sys.io.FileOutput, wbuf:Bytes, wpos:Int, src:Bytes, len:Int):Int
	{
		if (outFile == null || len <= 0) return wpos;
		if (wpos + len > wbuf.length)
		{
			if (wpos > 0)
			{
				outFile.writeBytes(wbuf, 0, wpos);
				wpos = 0;
			}
			if (len >= wbuf.length)
			{
				outFile.writeBytes(src, 0, len);
				return 0;
			}
		}
		wbuf.blit(wpos, src, 0, len);
		return wpos + len;
	}

	static function probeRangeSupport(
		startUrl:String,
		timeoutSec:Float,
		isCancelled:Void->Bool,
		?onFileName:String->Void
	):{ok:Bool, finalUrl:String, totalBytes:Float, supportsRange:Bool, fileName:String}
	{
		var curUrl = startUrl;
		var detectedName = '';
		for (_ in 0...10)
		{
			if (isCancelled != null && isCancelled())
				return {ok: false, finalUrl: curUrl, totalBytes: 0, supportsRange: false, fileName: detectedName};
			var parsed = parseHttpUrl(curUrl);
			if (parsed == null || isDriveHostName(parsed.host))
				return {ok: false, finalUrl: curUrl, totalBytes: 0, supportsRange: false, fileName: detectedName};
			var sock:PlainSocket = null;
			try
			{
				sock = openSocketForUrl(parsed, Math.min(15.0, timeoutSec));
				var req = 'GET ${parsed.path} HTTP/1.1\r\n'
					+ 'Host: ${parsed.host}\r\n'
					+ 'User-Agent: UliEngine/5.4\r\n'
					+ 'Referer: https://gamebanana.com/\r\n'
					+ 'Range: bytes=0-0\r\n'
					+ 'Accept: */*\r\n'
					+ 'Accept-Encoding: identity\r\n'
					+ 'Connection: close\r\n\r\n';
				var rb = Bytes.ofString(req);
				sock.output.writeFullBytes(rb, 0, rb.length);
				sock.output.flush();

				var hdrBuf = new BytesBuffer();
				var state = 0;
				while (hdrBuf.length < 32768)
				{
					var b = readByteWithRetry(sock.input, isCancelled, Math.min(15.0, timeoutSec));
					hdrBuf.addByte(b);
					if ((state == 0 && b == 13) || (state == 2 && b == 13)) state++;
					else if ((state == 1 && b == 10) || (state == 3 && b == 10)) state++;
					else state = (b == 13 ? 1 : 0);
					if (state == 4) break;
				}
				try { sock.close(); } catch (_:Dynamic) {}
				var lines = hdrBuf.getBytes().toString().split('\r\n');
				if (lines.length == 0)
					return {ok: false, finalUrl: curUrl, totalBytes: 0, supportsRange: false, fileName: detectedName};
				var statusParts = lines[0].split(' ');
				var statusCode = statusParts.length >= 2 ? Std.parseInt(statusParts[1]) : 0;
				var location = '';
				var contentLength:Float = 0;
				var contentRangeTotal:Float = 0;
				var contentType = '';
				for (i in 1...lines.length)
				{
					var ln = lines[i];
					var ci = ln.indexOf(':');
					if (ci <= 0) continue;
					var key = ln.substr(0, ci).trim().toLowerCase();
					var val = ln.substr(ci + 1).trim();
					if (key == 'location') location = val;
					else if (key == 'content-type') contentType = val.toLowerCase();
					else if (key == 'content-disposition')
					{
						var cdName = parseContentDispositionFilename(val);
						if (cdName.length > 0)
						{
							detectedName = cdName;
							if (onFileName != null) onFileName(cdName);
						}
					}
					else if (key == 'content-range')
						contentRangeTotal = parseContentRangeTotal(val);
					else if (key == 'content-length')
					{
						var cl = Std.parseFloat(val);
						if (!Math.isNaN(cl) && cl > 0) contentLength = cl;
					}
				}
				if (statusCode == 301 || statusCode == 302 || statusCode == 303 || statusCode == 307 || statusCode == 308)
				{
					if (location.length == 0)
						return {ok: false, finalUrl: curUrl, totalBytes: 0, supportsRange: false, fileName: detectedName};
					curUrl = location.startsWith('/') ? ((parsed.secure ? 'https://' : 'http://') + parsed.host + location) : location;
					continue;
				}
				if (statusCode == 206 && contentRangeTotal > 0 && contentType.indexOf('text/html') < 0)
					return {ok: true, finalUrl: curUrl, totalBytes: contentRangeTotal, supportsRange: true, fileName: detectedName};
				return {ok: (statusCode >= 200 && statusCode < 300), finalUrl: curUrl, totalBytes: contentLength, supportsRange: false, fileName: detectedName};
			}
			catch (_:Dynamic)
			{
				if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
				return {ok: false, finalUrl: curUrl, totalBytes: 0, supportsRange: false, fileName: detectedName};
			}
		}
		return {ok: false, finalUrl: curUrl, totalBytes: 0, supportsRange: false, fileName: detectedName};
	}

	static function downloadRangeSegment(
		url:String,
		rangeStart:Float,
		rangeEnd:Float,
		partPath:String,
		timeoutSec:Float,
		isAborted:Void->Bool,
		onSegBytes:Float->Void
	):{ok:Bool, error:String}
	{
		var expected:Float = (rangeEnd - rangeStart) + 1.0;
		var segGot:Float = 0;
		var lastErr = 'Segment download failed';

		for (attempt in 0...SEGMENT_MAX_RETRIES)
		{
			if (isAborted()) return {ok: false, error: 'cancelled'};
			var curStart = rangeStart + segGot;
			var curUrl = url;
			var sock:PlainSocket = null;
			var outFile:sys.io.FileOutput = null;
			var wbuf = Bytes.alloc(WRITE_BUF_BYTES);
			var wpos = 0;
			try
			{
				var opened = false;
				for (_ in 0...6)
				{
					if (isAborted()) return {ok: false, error: 'cancelled'};
					var parsed = parseHttpUrl(curUrl);
					if (parsed == null) throw 'Unsupported redirect URL';
					sock = openSocketForUrl(parsed, timeoutSec);
					var req = 'GET ${parsed.path} HTTP/1.1\r\n'
						+ 'Host: ${parsed.host}\r\n'
						+ 'User-Agent: UliEngine/5.4\r\n'
						+ 'Referer: https://gamebanana.com/\r\n'
						+ 'Range: bytes=${formatRangeInt(curStart)}-${formatRangeInt(rangeEnd)}\r\n'
						+ 'Accept: */*\r\n'
						+ 'Accept-Encoding: identity\r\n'
						+ 'Connection: close\r\n\r\n';
					var rb = Bytes.ofString(req);
					sock.output.writeFullBytes(rb, 0, rb.length);
					sock.output.flush();

					var hdrBuf = new BytesBuffer();
					var state = 0;
					while (hdrBuf.length < 32768)
					{
						var b = readByteWithRetry(sock.input, isAborted, timeoutSec);
						hdrBuf.addByte(b);
						if ((state == 0 && b == 13) || (state == 2 && b == 13)) state++;
						else if ((state == 1 && b == 10) || (state == 3 && b == 10)) state++;
						else state = (b == 13 ? 1 : 0);
						if (state == 4) break;
					}
					var lines = hdrBuf.getBytes().toString().split('\r\n');
					if (lines.length == 0) throw 'Empty response';
					var statusParts = lines[0].split(' ');
					var statusCode = statusParts.length >= 2 ? Std.parseInt(statusParts[1]) : 0;
					var location = '';
					for (i in 1...lines.length)
					{
						var ln = lines[i];
						var ci = ln.indexOf(':');
						if (ci <= 0) continue;
						var key = ln.substr(0, ci).trim().toLowerCase();
						if (key == 'location') location = ln.substr(ci + 1).trim();
					}
					if (statusCode == 301 || statusCode == 302 || statusCode == 303 || statusCode == 307 || statusCode == 308)
					{
						try { sock.close(); } catch (_:Dynamic) {}
						sock = null;
						if (location.length == 0) throw 'Redirect missing Location';
						curUrl = location.startsWith('/') ? ((parsed.secure ? 'https://' : 'http://') + parsed.host + location) : location;
						continue;
					}
					if (statusCode != 206) throw 'HTTP $statusCode (expected 206)';
					opened = true;
					break;
				}
				if (!opened) throw 'Too many redirects';

				outFile = (segGot > 0 && FileSystem.exists(partPath)) ? File.append(partPath, true) : File.write(partPath, true);
				var chunk = Bytes.alloc(65536);
				try
				{
					while (segGot < expected)
					{
						if (isAborted()) throw 'cancelled';
						var rem = expected - segGot;
						var toRead:Int = (rem < chunk.length) ? Std.int(rem) : chunk.length;
						var n = readBytesWithRetry(sock.input, chunk, 0, toRead, isAborted, timeoutSec);
						if (n <= 0) break;
						wpos = writeBufferedChunk(outFile, wbuf, wpos, chunk, n);
						segGot += n;
						onSegBytes(segGot);
					}
				}
				catch (e:haxe.io.Eof) {}
				if (wpos > 0)
				{
					outFile.writeBytes(wbuf, 0, wpos);
					wpos = 0;
				}
				outFile.close();
				outFile = null;
				try { sock.close(); } catch (_:Dynamic) {}
				sock = null;

				if (segGot >= expected)
					return {ok: true, error: ''};
				lastErr = 'Incomplete range segment ($segGot/$expected)';
			}
			catch (e:Dynamic)
			{
				if (outFile != null)
				{
					if (wpos > 0) try { outFile.writeBytes(wbuf, 0, wpos); } catch (_:Dynamic) {}
					try { outFile.close(); } catch (_:Dynamic) {}
				}
				if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
				if (isAborted() || Std.string(e) == 'cancelled')
					return {ok: false, error: 'cancelled'};
				lastErr = Std.string(e);
			}
			if (attempt + 1 < SEGMENT_MAX_RETRIES)
				Sys.sleep(0.35 * (attempt + 1));
		}
		return {ok: false, error: lastErr};
	}

	static function downloadFileFast(
		startUrl:String,
		timeoutSec:Float,
		saveToPath:String,
		isCancelled:Void->Bool,
		onProgress:Float->Float->Void,
		?onFileName:String->Void
	):{ok:Bool, bytes:Bytes, error:String, fileName:String}
	{
		var startParsed = parseHttpUrl(startUrl);
		if (startParsed == null || isDriveHostName(startParsed.host))
			return httpGetBytes(startUrl, timeoutSec, saveToPath, isCancelled, onProgress, onFileName);

		var probe = probeRangeSupport(startUrl, timeoutSec, isCancelled, onFileName);
		if (isCancelled != null && isCancelled())
			return {ok: false, bytes: null, error: 'cancelled', fileName: probe.fileName};

		if (!probe.ok || !probe.supportsRange || probe.totalBytes < PARALLEL_MIN_BYTES)
		{
			var fallbackUrl = (probe.ok && probe.finalUrl != null && probe.finalUrl.length > 0) ? probe.finalUrl : startUrl;
			var fb = httpGetBytes(fallbackUrl, timeoutSec, saveToPath, isCancelled, onProgress, onFileName);
			if (fb.fileName == null || fb.fileName.length == 0) fb.fileName = probe.fileName;
			return fb;
		}

		var totalBytes = probe.totalBytes;
		var streamCount = PARALLEL_STREAMS;
		var baseSize = Math.floor(totalBytes / streamCount);
		var partPaths:Array<String> = [];
		var segBytes:Array<Float> = [];
		for (i in 0...streamCount)
		{
			partPaths.push(saveToPath + '.p' + i);
			segBytes.push(0.0);
		}

		var stateMutex = new Mutex();
		var aborted = false;
		var finished = 0;
		var segErr = '';
		var lastProgTime = 0.0;

		var isAborted = function():Bool {
			if (isCancelled != null && isCancelled()) return true;
			stateMutex.acquire();
			var a = aborted;
			stateMutex.release();
			return a;
		};

		for (i in 0...streamCount)
		{
			final idx = i;
			final rStart:Float = idx * baseSize;
			final rEnd:Float = (idx == streamCount - 1) ? (totalBytes - 1.0) : (rStart + baseSize - 1.0);
			final pPath = partPaths[idx];
			Thread.create(function() {
				var res = downloadRangeSegment(probe.finalUrl, rStart, rEnd, pPath, timeoutSec, isAborted, function(gotSeg:Float) {
					var emit = false;
					var sum = 0.0;
					var now = Sys.time();
					stateMutex.acquire();
					segBytes[idx] = gotSeg;
					if (now - lastProgTime >= 0.08)
					{
						lastProgTime = now;
						for (v in segBytes) sum += v;
						emit = true;
					}
					stateMutex.release();
					if (emit && onProgress != null) onProgress(sum, totalBytes);
				});
				stateMutex.acquire();
				if (!res.ok)
				{
					aborted = true;
					if (segErr.length == 0) segErr = res.error;
				}
				finished++;
				stateMutex.release();
			});
		}

		while (true)
		{
			if (isCancelled != null && isCancelled())
			{
				stateMutex.acquire();
				aborted = true;
				stateMutex.release();
			}
			stateMutex.acquire();
			var doneNow = finished;
			stateMutex.release();
			if (doneNow >= streamCount) break;
			Sys.sleep(0.025);
		}

		var cleanupParts = function() {
			for (pp in partPaths)
				try { if (FileSystem.exists(pp)) FileSystem.deleteFile(pp); } catch (_:Dynamic) {}
		};

		if (isCancelled != null && isCancelled())
		{
			cleanupParts();
			return {ok: false, bytes: null, error: 'cancelled', fileName: probe.fileName};
		}

		if (segErr.length > 0)
		{
			cleanupParts();
			// Fallback to single-stream download (e.g. if CDN suddenly refuses Range mid-transfer)
			var fb = httpGetBytes(startUrl, timeoutSec, saveToPath, isCancelled, onProgress, onFileName);
			if (fb.fileName == null || fb.fileName.length == 0) fb.fileName = probe.fileName;
			return fb;
		}

		// Merge part files in O(1) RAM: rename .p0 -> destPath, then append .p1..pN
		var outMerge:sys.io.FileOutput = null;
		try
		{
			if (FileSystem.exists(saveToPath))
				FileSystem.deleteFile(saveToPath);
			FileSystem.rename(partPaths[0], saveToPath);
			if (streamCount > 1)
			{
				var copyBuf = Bytes.alloc(WRITE_BUF_BYTES);
				outMerge = File.append(saveToPath, true);
				for (i in 1...streamCount)
				{
					var inp = File.read(partPaths[i], true);
					try
					{
						while (true)
						{
							var n = inp.readBytes(copyBuf, 0, copyBuf.length);
							if (n <= 0) break;
							outMerge.writeBytes(copyBuf, 0, n);
						}
					}
					catch (e:haxe.io.Eof) {}
					inp.close();
					try { FileSystem.deleteFile(partPaths[i]); } catch (_:Dynamic) {}
				}
				outMerge.close();
				outMerge = null;
			}
			if (onProgress != null) onProgress(totalBytes, totalBytes);
			return {ok: true, bytes: null, error: '', fileName: probe.fileName};
		}
		catch (e:Dynamic)
		{
			if (outMerge != null) try { outMerge.close(); } catch (_:Dynamic) {}
			cleanupParts();
			try { if (FileSystem.exists(saveToPath)) FileSystem.deleteFile(saveToPath); } catch (_:Dynamic) {}
			return {ok: false, bytes: null, error: Std.string(e), fileName: probe.fileName};
		}
	}

	static function httpGetBytes(
		startUrl:String,
		timeoutSec:Float,
		saveToPath:String,
		isCancelled:Void->Bool,
		onProgress:Float->Float->Void,
		?onFileName:String->Void
	):{ok:Bool, bytes:Bytes, error:String, fileName:String}
	{
		var curUrl = startUrl;
		var detectedFileName = '';
		var driveConfirmed = false;
		var cookieHeader = '';
		for (_ in 0...10)
		{
			if (isCancelled != null && isCancelled())
				return {ok: false, bytes: null, error: 'cancelled', fileName: detectedFileName};
			var parsed = parseHttpUrl(curUrl);
			if (parsed == null)
				return {ok: false, bytes: null, error: 'Unsupported URL: ' + curUrl, fileName: detectedFileName};

			var sock:PlainSocket = null;
			try
			{
				sock = openSocketForUrl(parsed, timeoutSec);
				var isDriveHost = isDriveHostName(parsed.host);
				var referer = isDriveHost ? 'https://drive.google.com/' : 'https://gamebanana.com/';
				var req = 'GET ${parsed.path} HTTP/1.1\r\n'
					+ 'Host: ${parsed.host}\r\n'
					+ 'User-Agent: UliEngine/5.4\r\n'
					+ 'Referer: $referer\r\n'
					+ (cookieHeader.length > 0 && isDriveHost ? ('Cookie: ' + cookieHeader + '\r\n') : '')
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
					var b = readByteWithRetry(sock.input, isCancelled, timeoutSec);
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
					return {ok: false, bytes: null, error: 'Empty response', fileName: detectedFileName};
				}

				var statusParts = lines[0].split(' ');
				var statusCode = statusParts.length >= 2 ? Std.parseInt(statusParts[1]) : 0;
				var location = '';
				var contentLength:Float = 0;
				var contentType = '';
				var isChunked = false;
				var cookieParts:Array<String> = [];

				for (i in 1...lines.length)
				{
					var ln = lines[i];
					var ci = ln.indexOf(':');
					if (ci <= 0) continue;
					var key = ln.substr(0, ci).trim().toLowerCase();
					var val = ln.substr(ci + 1).trim();
					if (key == 'location') location = val;
					else if (key == 'content-type') contentType = val.toLowerCase();
					else if (key == 'content-disposition')
					{
						var cdName = parseContentDispositionFilename(val);
						if (cdName.length > 0)
						{
							detectedFileName = cdName;
							if (onFileName != null) onFileName(cdName);
						}
					}
					else if (key == 'set-cookie')
					{
						var semi = val.indexOf(';');
						var pair = (semi >= 0 ? val.substr(0, semi) : val).trim();
						if (pair.length > 0) cookieParts.push(pair);
					}
					else if (key == 'content-length')
					{
						var cl = Std.parseFloat(val);
						if (!Math.isNaN(cl) && cl > 0) contentLength = cl;
					}
					else if (key == 'transfer-encoding' && val.toLowerCase().indexOf('chunked') >= 0)
						isChunked = true;
				}
				if (cookieParts.length > 0)
					cookieHeader = cookieParts.join('; ');

				if (statusCode == 301 || statusCode == 302 || statusCode == 303 || statusCode == 307 || statusCode == 308)
				{
					try { sock.close(); } catch (_:Dynamic) {}
					if (location.length == 0)
						return {ok: false, bytes: null, error: 'Redirect missing Location', fileName: detectedFileName};
					if (location.startsWith('/'))
						curUrl = (parsed.secure ? 'https://' : 'http://') + parsed.host + location;
					else
						curUrl = location;
					continue;
				}

				if (statusCode < 200 || statusCode >= 300)
				{
					try { sock.close(); } catch (_:Dynamic) {}
					return {ok: false, bytes: null, error: 'HTTP $statusCode', fileName: detectedFileName};
				}

				// If saving an archive from Google Drive and server sent an HTML virus-scan warning page,
				// parse the public confirmation form once (never bypass login or CAPTCHA).
				if (saveToPath != null && isDriveHost && contentType.indexOf('text/html') >= 0)
				{
					var htmlBuf = new BytesBuffer();
					var hChunk = Bytes.alloc(16384);
					try
					{
						while (htmlBuf.length < 524288)
						{
							var hn = readBytesWithRetry(sock.input, hChunk, 0, hChunk.length, isCancelled, timeoutSec);
							if (hn <= 0) break;
							htmlBuf.addBytes(hChunk, 0, hn);
							if (contentLength > 0 && htmlBuf.length >= contentLength) break;
						}
					}
					catch (e:haxe.io.Eof) {}
					try { sock.close(); } catch (_:Dynamic) {}
					var htmlStr = htmlBuf.getBytes().toString();
					if (!driveConfirmed)
					{
						var nextDriveUrl = extractDriveConfirmUrl(htmlStr);
						if (nextDriveUrl.length > 0)
						{
							driveConfirmed = true;
							curUrl = nextDriveUrl;
							continue;
						}
					}
					var hLow = htmlStr.toLowerCase();
					if (hLow.indexOf('quota exceeded') >= 0 || hLow.indexOf('too many users') >= 0)
						return {ok: false, bytes: null, error: 'Google Drive quota exceeded', fileName: detectedFileName};
					if (hLow.indexOf('servicelogin') >= 0 || hLow.indexOf('accounts.google.com') >= 0)
						return {ok: false, bytes: null, error: 'Google Drive file requires sign-in', fileName: detectedFileName};
					if (hLow.indexOf('class="g-recaptcha"') >= 0 || hLow.indexOf('data-sitekey=') >= 0)
						return {ok: false, bytes: null, error: 'Google Drive requested manual verification', fileName: detectedFileName};
					return {ok: false, bytes: null, error: 'Google Drive returned HTML instead of a file', fileName: detectedFileName};
				}

				var outFile:sys.io.FileOutput = null;
				var memBuf:BytesBuffer = null;
				var writeBuf:Bytes = null;
				var writePos:Int = 0;
				if (saveToPath != null)
				{
					outFile = File.write(saveToPath, true);
					writeBuf = Bytes.alloc(WRITE_BUF_BYTES);
				}
				else
					memBuf = new BytesBuffer();

				var got:Float = 0;
				var chunk = Bytes.alloc(65536);
				if (isChunked)
				{
					while (true)
					{
						if (isCancelled != null && isCancelled())
						{
							if (outFile != null)
							{
								if (writePos > 0) outFile.writeBytes(writeBuf, 0, writePos);
								outFile.close();
							}
							try { sock.close(); } catch (_:Dynamic) {}
							return {ok: false, bytes: null, error: 'cancelled', fileName: detectedFileName};
						}
						var lenLine = readLineCRLF(sock.input, isCancelled, timeoutSec).trim();
						if (lenLine.length == 0) continue;
						var semi = lenLine.indexOf(';');
						if (semi >= 0) lenLine = lenLine.substr(0, semi).trim();
						var chunkLen = Std.parseInt('0x' + lenLine);
						if (chunkLen == null || chunkLen <= 0) break;
						var rem = chunkLen;
						while (rem > 0)
						{
							var toRead = rem > chunk.length ? chunk.length : rem;
							var n = readBytesWithRetry(sock.input, chunk, 0, toRead, isCancelled, timeoutSec);
							if (n <= 0) break;
							if (outFile != null) writePos = writeBufferedChunk(outFile, writeBuf, writePos, chunk, n);
							else memBuf.addBytes(chunk, 0, n);
							rem -= n;
							got += n;
							if (onProgress != null) onProgress(got, contentLength);
						}
						try { readLineCRLF(sock.input, isCancelled, timeoutSec); } catch (_:Dynamic) {}
					}
				}
				else
				{
					try
					{
						while (true)
						{
							var n = readBytesWithRetry(sock.input, chunk, 0, chunk.length, isCancelled, timeoutSec);
							if (n <= 0) break;
							if (outFile != null) writePos = writeBufferedChunk(outFile, writeBuf, writePos, chunk, n);
							else memBuf.addBytes(chunk, 0, n);
							got += n;
							if (onProgress != null) onProgress(got, contentLength);
							if (contentLength > 0 && got >= contentLength) break;
						}
					}
					catch (e:haxe.io.Eof) {}
				}

				if (outFile != null)
				{
					if (writePos > 0) outFile.writeBytes(writeBuf, 0, writePos);
					outFile.close();
				}
				try { sock.close(); } catch (_:Dynamic) {}
				return {ok: true, bytes: memBuf != null ? memBuf.getBytes() : null, error: '', fileName: detectedFileName};
			}
			catch (e:Dynamic)
			{
				if (sock != null) try { sock.close(); } catch (_:Dynamic) {}
				if (isCancelled != null && isCancelled())
					return {ok: false, bytes: null, error: 'cancelled', fileName: detectedFileName};
				var msg = Std.string(e);
				if (msg == 'cancelled') return {ok: false, bytes: null, error: 'cancelled', fileName: detectedFileName};
				return {ok: false, bytes: null, error: msg, fileName: detectedFileName};
			}
		}
		return {ok: false, bytes: null, error: 'Too many redirects', fileName: detectedFileName};
	}

	static function readLineCRLF(inp:haxe.io.Input, isCancelled:Void->Bool, idleTimeoutSec:Float):String
	{
		var buf = new BytesBuffer();
		while (buf.length < 4096)
		{
			var b = readByteWithRetry(inp, isCancelled, idleTimeoutSec);
			if (b == 10) break;
			if (b != 13) buf.addByte(b);
		}
		return buf.getBytes().toString();
	}
	#end
}
