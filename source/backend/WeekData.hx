package backend;

import lime.utils.Assets;
import openfl.utils.Assets as OpenFlAssets;
import haxe.Json;

typedef WeekFile =
{
	// JSON variables
	var songs:Array<Dynamic>;
	var weekCharacters:Array<String>;
	var weekBackground:String;
	var weekBefore:String;
	var storyName:String;
	var weekName:String;
	var startUnlocked:Bool;
	var hiddenUntilUnlocked:Bool;
	var hideStoryMode:Bool;
	var hideFreeplay:Bool;
	var difficulties:String;
}

class WeekData {
	public static var weeksLoaded:Map<String, WeekData> = new Map<String, WeekData>();
	public static var weeksList:Array<String> = [];
	public var folder:String = '';
	public var category:String = '';
	public var isModsRoot:Bool = false;

	// JSON variables
	public var songs:Array<Dynamic>;
	public var weekCharacters:Array<String>;
	public var weekBackground:String;
	public var weekBefore:String;
	public var storyName:String;
	public var weekName:String;
	public var startUnlocked:Bool;
	public var hiddenUntilUnlocked:Bool;
	public var hideStoryMode:Bool;
	public var hideFreeplay:Bool;
	public var difficulties:String;

	public var fileName:String;

	public static function createWeekFile():WeekFile {
		var weekFile:WeekFile = {
			songs: [["Bopeebo", "face", [146, 113, 253]], ["Fresh", "face", [146, 113, 253]], ["Dad Battle", "face", [146, 113, 253]]],
			#if BASE_GAME_FILES
			weekCharacters: ['dad', 'bf', 'gf'],
			#else
			weekCharacters: ['bf', 'bf', 'gf'],
			#end
			weekBackground: 'stage',
			weekBefore: 'tutorial',
			storyName: 'Your New Week',
			weekName: 'Custom Week',
			startUnlocked: true,
			hiddenUntilUnlocked: false,
			hideStoryMode: false,
			hideFreeplay: false,
			difficulties: ''
		};
		return weekFile;
	}

	// Direct field copy (50x faster than Reflect.fields(this) per week when loading 800+ songs)
	public function new(weekFile:WeekFile, fileName:String) {
		this.songs = weekFile.songs;
		this.weekCharacters = weekFile.weekCharacters;
		this.weekBackground = weekFile.weekBackground;
		this.weekBefore = weekFile.weekBefore;
		this.storyName = weekFile.storyName;
		this.weekName = weekFile.weekName;
		this.startUnlocked = weekFile.startUnlocked;
		this.hiddenUntilUnlocked = weekFile.hiddenUntilUnlocked;
		this.hideStoryMode = weekFile.hideStoryMode;
		this.hideFreeplay = weekFile.hideFreeplay;
		this.difficulties = weekFile.difficulties;
		this.fileName = fileName;
	}

	static var _reloadCacheKey:String = '';
	static var _reloadCacheList:Array<String> = null;
	static var _reloadCacheMap:Map<String, WeekData> = null;
	static var _reloadCacheAt:Float = 0.0;
	#if sys
	static inline final DISK_CACHE_VERSION:Int = 5;
	static var _diskCacheMutex:sys.thread.Mutex = new sys.thread.Mutex();
	static var _diskCacheBlob:Dynamic = null;
	static var _diskCacheLoaded:Bool = false;
	static var _diskCachePreloading:Bool = false;
	static var _diskSaveBusy:Bool = false;

	static function getDiskCachePath():String
	{
		try
		{
			var dir:String = lime.system.System.applicationStorageDirectory;
			if (dir == null || dir.length == 0) return null;
			dir = StringTools.replace(dir, '\\', '/');
			if (!StringTools.endsWith(dir, '/')) dir += '/';
			return dir + 'week_index_cache_v2.json';
		}
		catch (_:Dynamic)
		{
			return null;
		}
	}

	static inline function fastStatStamp(p:String):String
	{
		if (p == null || !FileSystem.exists(p)) return '-';
		try
		{
			var st = FileSystem.stat(p);
			if (st == null) return '1';
			var mt:Float = (st.mtime != null) ? Math.floor(st.mtime.getTime() / 1000.0) : 0;
			return '${st.size}:$mt';
		}
		catch (_:Dynamic)
		{
			return '1';
		}
	}

	static function computeAllFreeplayDiskSig(enabledSnap:Array<String>):String
	{
		var buf = new StringBuf();
		buf.add('v'); buf.add(DISK_CACHE_VERSION);
		buf.add('|vs='); buf.add(ClientPrefs.data.vsliceModsCompatible ? '1' : '0');
		buf.add('|cne='); buf.add(ClientPrefs.data.codenameModsCompatible ? '1' : '0');
		var baseList = CoolUtil.coolTextFile(Paths.getSharedPath('weeks/weekList.txt'));
		buf.add('|base='); buf.add(baseList.join(','));
		#if MODS_ALLOWED
		var modsRoot:String = Paths.mods();
		buf.add('|mr='); buf.add(fastStatStamp(modsRoot + 'weeks'));
		buf.add(','); buf.add(fastStatStamp(modsRoot + 'weeks/weekList.txt'));
		for (mod in enabledSnap)
		{
			var mDir:String = Paths.mods(mod + '/');
			buf.add('|m:'); buf.add(mod);
			buf.add('='); buf.add(fastStatStamp(mDir));
			buf.add(','); buf.add(fastStatStamp(mDir + 'weeks'));
			buf.add(','); buf.add(fastStatStamp(mDir + 'weeks/weekList.txt'));
			if (ClientPrefs.data.vsliceModsCompatible)
			{
				buf.add(','); buf.add(fastStatStamp(mDir + 'data/levels'));
				buf.add(','); buf.add(fastStatStamp(mDir + 'shared/data/levels'));
				buf.add(','); buf.add(fastStatStamp(mDir + 'ui/story-mode/levels'));
				buf.add(','); buf.add(fastStatStamp(mDir + 'gameplay/songs'));
			}
			if (ClientPrefs.data.codenameModsCompatible)
			{
				buf.add(','); buf.add(fastStatStamp(mDir + 'data/weeks'));
				buf.add(','); buf.add(fastStatStamp(mDir + 'songs'));
				buf.add(','); buf.add(fastStatStamp(mDir + 'content'));
			}
		}
		buf.add('|baseOff='); buf.add(ClientPrefs.data.disableBaseGameSongs ? '1' : '0');
		#end
		return buf.toString();
	}

	public static function preLoadDiskCacheAsync()
	{
		if (_diskCacheLoaded || _diskCachePreloading) return;
		var path:String = getDiskCachePath();
		if (path == null || !FileSystem.exists(path))
		{
			_diskCacheLoaded = true;
			return;
		}
		_diskCachePreloading = true;
		sys.thread.Thread.create(function()
		{
			var parsed:Dynamic = null;
			try
			{
				if (FileSystem.exists(path))
				{
					var raw = sys.io.File.getContent(path);
					if (raw != null && raw.length > 2)
						parsed = haxe.Json.parse(raw);
				}
			}
			catch (_:Dynamic)
			{
				parsed = null;
			}
			_diskCacheMutex.acquire();
			_diskCacheBlob = parsed;
			_diskCacheLoaded = true;
			_diskCachePreloading = false;
			_diskCacheMutex.release();
		});
	}

	static function tryRestoreFromDiskCache(diskSig:String):Bool
	{
		var blob:Dynamic = null;
		_diskCacheMutex.acquire();
		var loadedNow:Bool = _diskCacheLoaded;
		blob = _diskCacheBlob;
		_diskCacheMutex.release();

		if (!loadedNow)
		{
			var path:String = getDiskCachePath();
			if (path != null && FileSystem.exists(path))
			{
				try
				{
					var raw = sys.io.File.getContent(path);
					if (raw != null && raw.length > 2)
						blob = haxe.Json.parse(raw);
				}
				catch (_:Dynamic)
				{
					blob = null;
				}
			}
			_diskCacheMutex.acquire();
			_diskCacheBlob = blob;
			_diskCacheLoaded = true;
			_diskCacheMutex.release();
		}

		if (blob == null || blob.v != DISK_CACHE_VERSION || blob.sig != diskSig || blob.entries == null)
			return false;

		var entries:Array<Dynamic> = cast blob.entries;
		if (!Std.isOfType(entries, Array)) return false;

		weeksList = [];
		weeksLoaded.clear();
		for (e in entries)
		{
			if (e == null || e.key == null || e.songs == null) continue;
			var wf:WeekFile = {
				songs: e.songs,
				weekCharacters: e.weekCharacters,
				weekBackground: e.weekBackground,
				weekBefore: e.weekBefore,
				storyName: e.storyName,
				weekName: e.weekName,
				startUnlocked: e.startUnlocked == true,
				hiddenUntilUnlocked: e.hiddenUntilUnlocked == true,
				hideStoryMode: e.hideStoryMode == true,
				hideFreeplay: e.hideFreeplay == true,
				difficulties: e.difficulties != null ? Std.string(e.difficulties) : ''
			};
			var wd = new WeekData(wf, e.fileName != null ? Std.string(e.fileName) : Std.string(e.key));
			wd.folder = e.folder != null ? Std.string(e.folder) : '';
			wd.category = e.category != null ? Std.string(e.category) : '';
			wd.isModsRoot = e.isModsRoot == true;
			var k = Std.string(e.key);
			weeksLoaded.set(k, wd);
			weeksList.push(k);
		}
		if (blob.cneSongs != null && Std.isOfType(blob.cneSongs, Array))
			CNECompact.importSongRegistry(cast blob.cneSongs);
		if (blob.vsliceSlugs != null)
			VSliceModCompat.importSongDisplayMap(blob.vsliceSlugs);
		// Release duplicate parsed JSON blob now that WeekData instances are hydrated
		_diskCacheMutex.acquire();
		_diskCacheBlob = null;
		_diskCacheMutex.release();
		return true;
	}

	static function saveToDiskCacheAsync(diskSig:String, listSnap:Array<String>, mapSnap:Map<String, WeekData>)
	{
		if (_diskSaveBusy) return;
		var path:String = getDiskCachePath();
		if (path == null) return;

		var entries:Array<Dynamic> = [];
		for (k in listSnap)
		{
			var wd:WeekData = mapSnap.get(k);
			if (wd == null) continue;
			entries.push({
				key: k,
				fileName: wd.fileName,
				folder: wd.folder,
				category: wd.category,
				isModsRoot: wd.isModsRoot,
				songs: wd.songs,
				weekCharacters: wd.weekCharacters,
				weekBackground: wd.weekBackground,
				weekBefore: wd.weekBefore,
				storyName: wd.storyName,
				weekName: wd.weekName,
				startUnlocked: wd.startUnlocked,
				hiddenUntilUnlocked: wd.hiddenUntilUnlocked,
				hideStoryMode: wd.hideStoryMode,
				hideFreeplay: wd.hideFreeplay,
				difficulties: wd.difficulties
			});
		}
		var payload:Dynamic = {
			v: DISK_CACHE_VERSION,
			sig: diskSig,
			entries: entries,
			cneSongs: CNECompact.exportSongRegistry(),
			vsliceSlugs: VSliceModCompat.exportSongDisplayMap()
		};
		_diskCacheMutex.acquire();
		_diskCacheBlob = null;
		_diskCacheLoaded = true;
		_diskCacheMutex.release();

		_diskSaveBusy = true;
		sys.thread.Thread.create(function()
		{
			try
			{
				var dir:String = haxe.io.Path.directory(path);
				if (dir != null && dir.length > 0 && !FileSystem.exists(dir))
					FileSystem.createDirectory(dir);
				var serialized = haxe.Json.stringify(payload);
				var tmpPath = path + '.tmp';
				sys.io.File.saveContent(tmpPath, serialized);
				if (FileSystem.exists(path))
					try { FileSystem.deleteFile(path); } catch (_:Dynamic) {}
				FileSystem.rename(tmpPath, path);
			}
			catch (_:Dynamic) {}
			_diskSaveBusy = false;
		});
	}
	#end

	public static function invalidateCache()
	{
		_reloadCacheKey = '';
		_reloadCacheList = null;
		_reloadCacheMap = null;
		_reloadCacheAt = 0.0;
		#if sys
		_diskCacheMutex.acquire();
		_diskCacheBlob = null;
		_diskCacheLoaded = true;
		_diskCacheMutex.release();
		var path:String = getDiskCachePath();
		if (path != null && FileSystem.exists(path))
			try { FileSystem.deleteFile(path); } catch (_:Dynamic) {}
		#end
	}

	public static function reloadWeekFiles(isStoryMode:Null<Bool> = false, ?onlyModFilter:String = null)
	{
		#if MODS_ALLOWED
		var enabledSnap:Array<String> = Mods.parseList().enabled;
		var cacheSig = '$isStoryMode|${onlyModFilter != null ? onlyModFilter : "__ALL__"}|${enabledSnap.join(",")}|${ClientPrefs.data.vsliceModsCompatible}|${ClientPrefs.data.codenameModsCompatible}|${ClientPrefs.data.disableBaseGameSongs}|${Mods.onlineModCacheRoot}|${Mods.onlineStrictCacheOnly}';
		var canUseDiskCache:Bool = (isStoryMode == false && onlyModFilter == null
			&& (Mods.onlineModCacheRoot == null || Mods.onlineModCacheRoot.length == 0)
			&& !Mods.onlineStrictCacheOnly);
		#else
		var enabledSnap:Array<String> = [];
		var cacheSig = '$isStoryMode|${onlyModFilter != null ? onlyModFilter : "__ALL__"}|${ClientPrefs.data.disableBaseGameSongs}';
		var canUseDiskCache = false;
		#end
		var nowT:Float = haxe.Timer.stamp();
		if (_reloadCacheList != null && _reloadCacheMap != null && _reloadCacheKey == cacheSig && (nowT - _reloadCacheAt) < 120.0)
		{
			weeksList = _reloadCacheList.copy();
			weeksLoaded.clear();
			for (k => v in _reloadCacheMap)
				weeksLoaded.set(k, v);
			return;
		}

		#if sys
		var diskSig:String = null;
		if (canUseDiskCache)
		{
			diskSig = computeAllFreeplayDiskSig(enabledSnap);
			if (tryRestoreFromDiskCache(diskSig))
			{
				_reloadCacheKey = cacheSig;
				_reloadCacheList = weeksList.copy();
				_reloadCacheMap = new Map<String, WeekData>();
				for (k => v in weeksLoaded)
					_reloadCacheMap.set(k, v);
				_reloadCacheAt = haxe.Timer.stamp();
				return;
			}
		}
		#end

		weeksList = [];
		weeksLoaded.clear();
		var loadedTuples:Map<String, Bool> = new Map();
		var filterBaseOnly = (onlyModFilter == '');
		var filterModsRootOnly = (onlyModFilter == states.FreeplayState.MODS_ROOT_FILTER);
		var filterSingleMod:Bool = (onlyModFilter != null && !filterBaseOnly && !filterModsRootOnly);

		var skipBaseGame:Bool = (ClientPrefs.data.disableBaseGameSongs == true && onlyModFilter == null);
		#if MODS_ALLOWED
		var directories:Array<String> = [];
		var dirIsRoot:Array<Bool> = [];
		if (onlyModFilter == null)
		{
			if (skipBaseGame)
			{
				directories = [Paths.mods()];
				dirIsRoot = [true];
			}
			else
			{
				directories = [Paths.mods(), Paths.getSharedPath()];
				dirIsRoot = [true, false];
			}
			for (mod in Mods.parseList().enabled)
			{
				directories.push(Paths.mods(mod + '/'));
				dirIsRoot.push(false);
			}
		}
		else if (filterBaseOnly)
		{
			directories = [Paths.getSharedPath()];
			dirIsRoot = [false];
		}
		else if (filterModsRootOnly)
		{
			directories = [Paths.mods()];
			dirIsRoot = [true];
		}
		else
		{
			directories = [Paths.mods(onlyModFilter + '/')];
			dirIsRoot = [false];
		}
		var originalLength:Int = (onlyModFilter == null) ? (skipBaseGame ? 1 : 2) : (filterSingleMod ? 0 : 1);
		#else
		var directories:Array<String> = skipBaseGame ? [] : [Paths.getSharedPath()];
		var dirIsRoot:Array<Bool> = skipBaseGame ? [] : [false];
		var originalLength:Int = directories.length;
		#end

		if (!filterSingleMod && !filterModsRootOnly && !skipBaseGame)
		{
			var sexList:Array<String> = CoolUtil.coolTextFile(Paths.getSharedPath('weeks/weekList.txt'));
			if (sexList.length == 0)
			{
				// preserve canonical Story/Freeplay order (so sserafim never sorts alphabetically before tutorial)
				sexList = ['tutorial', 'week1', 'week2', 'week3', 'week4', 'week5', 'week6', 'week7', 'weekend1', 'sserafim'];
			}
			for (i in 0...sexList.length) {
				for (j in 0...originalLength) {
					var fileToCheck = directories[j] + 'weeks/' + sexList[i] + '.json';
					addWeek(sexList[i], fileToCheck, directories[j], j, originalLength, '', isStoryMode, loadedTuples, dirIsRoot[j]);
				}
			}
		}

		#if MODS_ALLOWED
		for (i in 0...directories.length) {
			var directory = directories[i] + 'weeks/';
			if(FileSystem.exists(directory)) {
				var listOfWeeks:Array<String> = CoolUtil.coolTextFile(directory + 'weekList.txt');
				for (daWeek in listOfWeeks)
				{
					var path = directory + daWeek + '.json';
					if(FileSystem.exists(path))
					{
						addWeek(daWeek, path, directories[i], i, originalLength, '', isStoryMode, loadedTuples, dirIsRoot[i]);
					}
				}

				for (file in Mods.readSortedDirectory(directory))
				{
					var path = haxe.io.Path.join([directory, file]);
					if (!FileSystem.isDirectory(path) && file.endsWith('.json'))
					{
						addWeek(file.substr(0, file.length - 5), path, directories[i], i, originalLength, '', isStoryMode, loadedTuples, dirIsRoot[i]);
					}
					else if (isExplicitCategorySubfolder(path, file))
					{
						for (subFile in Mods.readSortedDirectory(path))
						{
							var subPath = haxe.io.Path.join([path, subFile]);
							if (!FileSystem.isDirectory(subPath) && subFile.endsWith('.json'))
							{
								addWeek(file + '/' + subFile.substr(0, subFile.length - 5), subPath, directories[i], i, originalLength, file, isStoryMode, loadedTuples, dirIsRoot[i]);
							}
						}
					}
				}
			}
		}

		var registerCompatWeek = function(weekKey:String, week:WeekFile, folder:String, isRootMod:Bool)
		{
			var weekFile = new WeekData(week, weekKey);
			weekFile.folder = folder;
			weekFile.isModsRoot = isRootMod;
			if(isStoryMode == null || (isStoryMode && !weekFile.hideStoryMode) || (!isStoryMode && !weekFile.hideFreeplay))
			{
				var key:String = !weeksLoaded.exists(weekKey)
					? weekKey
					: (folder.length > 0 ? '$folder::$weekKey' : 'mod::$weekKey');
				while (weeksLoaded.exists(key))
					key += '_';

				weeksLoaded.set(key, weekFile);
				weeksList.push(key);
			}
		};

		if (!filterBaseOnly && VSliceModCompat.isActive())
			VSliceModCompat.loadVSliceLevels(isStoryMode, loadedTuples, registerCompatWeek, onlyModFilter);

		if (!filterBaseOnly && !filterModsRootOnly && CNECompact.isActive())
		{
			CNECompact.loadCodenameWeeks(isStoryMode, loadedTuples, function(weekKey:String, week:WeekFile, folder:String)
			{
				registerCompatWeek(weekKey, week, folder, false);
			}, onlyModFilter);
		}

		// re-order weeks stably so Psych, V-Slice, and Codename engine mods all respect exact modsList.txt order
		if (!filterBaseOnly && weeksList.length > 1)
		{
			var enabledOrder:Map<String, Int> = new Map();
			var enabledList:Array<String> = Mods.parseList().enabled;
			for (idx in 0...enabledList.length)
				enabledOrder.set(enabledList[idx].toLowerCase(), idx + 1);

			var origIdx:Map<String, Int> = new Map();
			for (idx in 0...weeksList.length)
				origIdx.set(weeksList[idx], idx);

			weeksList.sort(function(a:String, b:String):Int
			{
				var wa:WeekData = weeksLoaded.get(a);
				var wb:WeekData = weeksLoaded.get(b);
				var rankA = 0;
				var rankB = 0;
				if (wa != null)
				{
					if (wa.folder != null && wa.folder.length > 0)
					{
						var r = enabledOrder.get(wa.folder.toLowerCase());
						rankA = (r != null) ? r : 99999;
					}
					else if (wa.isModsRoot)
					{
						rankA = 100000;
					}
				}
				if (wb != null)
				{
					if (wb.folder != null && wb.folder.length > 0)
					{
						var r = enabledOrder.get(wb.folder.toLowerCase());
						rankB = (r != null) ? r : 99999;
					}
					else if (wb.isModsRoot)
					{
						rankB = 100000;
					}
				}
				if (rankA != rankB) return rankA - rankB;
				return origIdx.get(a) - origIdx.get(b);
			});
		}
		#end

		_reloadCacheKey = cacheSig;
		_reloadCacheList = weeksList.copy();
		_reloadCacheMap = new Map<String, WeekData>();
		for (k => v in weeksLoaded)
			_reloadCacheMap.set(k, v);
		_reloadCacheAt = haxe.Timer.stamp();
		#if sys
		if (canUseDiskCache && diskSig != null)
			saveToDiskCacheAsync(diskSig, _reloadCacheList, _reloadCacheMap);
		#end
	}

	public static function isExplicitCategorySubfolder(folderPath:String, folderName:String):Bool
	{
		#if sys
		if (folderName == null || folderName.length == 0 || folderName.startsWith('.'))
			return false;
		var lower = folderName.toLowerCase();
		if (lower == 'unused' || lower == 'old' || lower == 'backup' || lower == 'backups'
			|| lower == 'disabled' || lower == 'nueva carpeta' || lower == 'new folder')
			return false;
		if (!FileSystem.exists(folderPath) || !FileSystem.isDirectory(folderPath))
			return false;
		return FileSystem.exists(haxe.io.Path.join([folderPath, folderName + '.png']))
			|| FileSystem.exists(haxe.io.Path.join([folderPath, 'category.json']));
		#else
		return false;
		#end
	}

	private static function addWeek(weekToCheck:String, path:String, directory:String, i:Int, originalLength:Int, category:String = '', isStoryMode:Null<Bool> = null, ?loadedTuples:Map<String, Bool>, explicitIsRoot:Bool = false)
	{
		var folder = '';
		var isRootMod:Bool = explicitIsRoot;
		if(i >= originalLength)
		{
			#if MODS_ALLOWED
			folder = directory.substring(Paths.mods().length, directory.length-1);
			#end
		}
		#if MODS_ALLOWED
		else if(i == 0 && explicitIsRoot)
			isRootMod = true;
		#end
		var tupleKey = '$folder::$weekToCheck';
		if(loadedTuples != null && loadedTuples.exists(tupleKey))
			return;

		var week:WeekFile = getWeekFile(path);
		if(week != null)
		{
			if(loadedTuples != null)
				loadedTuples.set(tupleKey, true);

			var weekFile = new WeekData(week, weekToCheck);
			weekFile.category = category;
			weekFile.folder = folder;
			weekFile.isModsRoot = isRootMod;

			if(isStoryMode == null || (isStoryMode && !weekFile.hideStoryMode) || (!isStoryMode && !weekFile.hideFreeplay))
			{
				var key:String = !weeksLoaded.exists(weekToCheck)
					? weekToCheck
					: (folder.length > 0 ? '$folder::$weekToCheck' : 'mod::$weekToCheck');
				while (weeksLoaded.exists(key))
					key += '_';

				weeksLoaded.set(key, weekFile);
				weeksList.push(key);
			}
		}
	}

	public static function isWeekLocked(leWeek:WeekData):Bool
	{
		if (leWeek == null || leWeek.startUnlocked || leWeek.weekBefore == null || leWeek.weekBefore.length == 0)
			return false;

		if (leWeek.folder != null && leWeek.folder.length > 0)
		{
			var scopedKey = '${leWeek.folder}::${leWeek.weekBefore}';
			if (weeksLoaded.exists(scopedKey))
				return states.StoryMenuState.weekCompleted.get(scopedKey) != true;

			for (k => w in weeksLoaded)
			{
				if (w.folder == leWeek.folder && w.fileName == leWeek.weekBefore)
					return states.StoryMenuState.weekCompleted.get(k) != true;
			}
		}

		return states.StoryMenuState.weekCompleted.get(leWeek.weekBefore) != true;
	}

	static var _weekFileCache:Map<String, {size:Int, mtime:Float, data:WeekFile}> = new Map();

	static inline function isValidWeekFile(parsed:Dynamic):Bool
	{
		return parsed != null
			&& Reflect.isObject(parsed)
			&& !Std.isOfType(parsed, String)
			&& !Std.isOfType(parsed, Array)
			&& parsed.songs != null
			&& Std.isOfType(parsed.songs, Array);
	}

	private static function getWeekFile(path:String):WeekFile {
		#if sys
		if (FileSystem.exists(path) && !FileSystem.isDirectory(path))
		{
			try
			{
				var st = FileSystem.stat(path);
				var mt:Float = (st != null && st.mtime != null) ? st.mtime.getTime() : 0.0;
				var cached = _weekFileCache.get(path);
				if (cached != null && cached.size == st.size && cached.mtime == mt)
					return cached.data;
				var rawJson:String = Paths.readText(path);
				if (rawJson != null && rawJson.length > 0)
				{
					var parsed:WeekFile = null;
					try { parsed = cast haxe.Json.parse(rawJson); }
					catch (_:Dynamic) { try { parsed = cast tjson.TJSON.parse(rawJson); } catch (_:Dynamic) {} }
					if (isValidWeekFile(parsed))
					{
						_weekFileCache.set(path, {size: st.size, mtime: mt, data: parsed});
						return parsed;
					}
				}
				return null;
			}
			catch (_:Dynamic) {}
		}
		#end
		var rawJson:String = Paths.readText(path);

		if(rawJson != null && rawJson.length > 0) {
			var parsed:WeekFile = null;
			try {
				parsed = cast haxe.Json.parse(rawJson);
			} catch (_:Dynamic) {
				try {
					parsed = cast tjson.TJSON.parse(rawJson);
				} catch (_:Dynamic) {}
			}
			if (isValidWeekFile(parsed))
				return parsed;
		}
		return null;
	}

	//   FUNCTIONS YOU WILL PROBABLY NEVER NEED TO USE

	//To use on PlayState.hx or Highscore stuff
	public static function getWeekFileName():String {
		return weeksList[PlayState.storyWeek];
	}

	//Used on LoadingState, nothing really too relevant
	public static function getCurrentWeek():WeekData {
		return weeksLoaded.get(weeksList[PlayState.storyWeek]);
	}

	public static function setDirectoryFromWeek(?data:WeekData = null) {
		Mods.currentModDirectory = '';
		if(data != null && data.folder != null && data.folder.length > 0) {
			Mods.currentModDirectory = data.folder;
		}
	}
}
