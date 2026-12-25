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
		{label: 'Skins', id: 3833},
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

	public static function sanitizeGoogleDriveUrl(raw:String):String
	{
		var id = extractGoogleDriveFileId(raw);
		if (id.length == 0) return '';
		return 'https://drive.google.com/file/d/' + id + '/view';
	}

	public static function sanitizeMirrorUrl(raw:String):String
	{
		var gb = sanitizeModPageUrl(raw);
		if (gb.length > 0) return gb;
		return sanitizeGoogleDriveUrl(raw);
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

	public static function isArchiveSupported(fileName:String):Bool
	{
		if (fileName == null) return false;
		var low = fileName.toLowerCase().trim();
		if (low.endsWith('.7z')) return false;
		return low.endsWith('.zip') || low.endsWith('.tar') || low.endsWith('.tgz') || low.endsWith('.tar.gz') || low.endsWith('.rar');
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
			var destPath = tmpDir + '/' + Std.int(Sys.time() * 1000) + '_' + safeName;

			var startStamp = Sys.time();
			var lastTick = startStamp;
			var lastGot:Float = 0;

			queueMain(function() {
				task.phase = 'Connecting...';
				task.progress = 0.03;
			});

			var dl = httpGetBytes(effectiveUrl, 30.0, destPath, function() return task.cancelled, function(got:Float, total:Float) {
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
					var newDest = tmpDir + '/' + Std.int(Sys.time() * 1000) + '_' + extSafe;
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
					var cleanPage = sanitizeMirrorUrl(task.modUrl);
					var cleanDl = sanitizeDlUrl(task.url);
					for (instFolder in installedFolders)
					{
						if (cleanPage.length > 0)
							saveLocalModUrl(instFolder, cleanPage);
						if (cleanDl.length > 0)
							saveLocalModDlUrl(instFolder, cleanDl);
					}
					if (cleanPage.length > 0 && online.competitive.CompetitiveClient.getAuthToken().length > 0)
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
		?onFailed:String->Void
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
		return startBackgroundDownload(buildGoogleDriveDownloadUrl(fileId), title + '.zip', title, cleanUrl, onInstalled, onFailed);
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

				var hostLow = parsed.host.toLowerCase();
				var isDriveHost = (hostLow.indexOf('drive.google.com') >= 0 || hostLow.indexOf('drive.usercontent.google.com') >= 0 || hostLow.indexOf('googleusercontent.com') >= 0);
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
				if (saveToPath != null)
					outFile = File.write(saveToPath, true);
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
							if (outFile != null) outFile.close();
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
							if (outFile != null) outFile.writeBytes(chunk, 0, n);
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
							if (outFile != null) outFile.writeBytes(chunk, 0, n);
							else memBuf.addBytes(chunk, 0, n);
							got += n;
							if (onProgress != null) onProgress(got, contentLength);
							if (contentLength > 0 && got >= contentLength) break;
						}
					}
					catch (e:haxe.io.Eof) {}
				}

				if (outFile != null) outFile.close();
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
