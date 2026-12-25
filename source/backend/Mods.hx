package backend;

import openfl.utils.Assets;

import haxe.Json;

typedef ModsList = {
	enabled:Array<String>,
	disabled:Array<String>,
	all:Array<String>
};

class Mods
{
	static public var currentModDirectory:String = '';
	static public var onlineModCacheRoot:String = '';
	static public var onlineStrictCacheOnly:Bool = false;
	static public var onlineManifestAllowed:Map<String, Bool> = null;

	public static function isOnlineFileAllowed(relPath:String):Bool
	{
		if (onlineManifestAllowed == null) return true;
		if (relPath == null || relPath.length == 0) return false;
		var norm = StringTools.replace(relPath, '\\', '/').toLowerCase();
		while (StringTools.startsWith(norm, '/')) norm = norm.substr(1);
		while (StringTools.endsWith(norm, '/')) norm = norm.substr(0, norm.length - 1);
		if (norm.length == 0) return false;
		if (onlineManifestAllowed.exists(norm)) return true;
		if (StringTools.startsWith(norm, 'shared/'))
		{
			var bare = norm.substr(7);
			if (onlineManifestAllowed.exists(bare) || onlineManifestAllowed.exists('preload/' + bare)) return true;
		}
		else if (StringTools.startsWith(norm, 'preload/'))
		{
			var bare = norm.substr(8);
			if (onlineManifestAllowed.exists(bare) || onlineManifestAllowed.exists('shared/' + bare)) return true;
		}
		else
		{
			if (onlineManifestAllowed.exists('shared/' + norm) || onlineManifestAllowed.exists('preload/' + norm)) return true;
		}
		return false;
	}
	public static final ignoreModFolders:Array<String> = [
		'characters',
		'custom_events',
		'custom_notetypes',
		'data',
		'songs',
		'music',
		'sounds',
		'shaders',
		'videos',
		'images',
		'stages',
		'weeks',
		'fonts',
		'scripts',
		'achievements',
		'shared',
		'preload',
		'basegame_online'
	];

	private static var globalMods:Array<String> = [];

	public static function allowGlobalMods():Bool
	{
		return !online.OnlineManager.isInMatch() || !online.OnlineManager.matchFairPlayLock;
	}

	inline public static function getGlobalMods()
		return globalMods;

	inline public static function clearGlobalMods():Void
		globalMods = [];

	inline public static function pushGlobalMods() // prob a better way to do this but idc
	{
		globalMods = [];
		for(mod in parseList().enabled)
		{
			var pack:Dynamic = getPack(mod);
			if(pack != null && pack.runsGlobally) globalMods.push(mod);
		}
		return globalMods;
	}

	#if sys
	public static function readSortedDirectory(folder:String):Array<String>
	{
		var entries:Array<String> = FileSystem.readDirectory(folder);
		entries.sort(function(a:String, b:String):Int {
			var al = a.toLowerCase();
			var bl = b.toLowerCase();
			if (al < bl) return -1;
			if (al > bl) return 1;
			return (a < b) ? -1 : ((a > b) ? 1 : 0);
		});
		return entries;
	}
	#end

	inline public static function getModDirectories():Array<String>
	{
		var list:Array<String> = [];
		#if MODS_ALLOWED
		var modsFolder:String = Paths.mods();
		if(FileSystem.exists(modsFolder)) {
			for (folder in readSortedDirectory(modsFolder))
			{
				var path = haxe.io.Path.join([modsFolder, folder]);
				if (!folder.startsWith('.') && FileSystem.isDirectory(path) && !ignoreModFolders.contains(folder.toLowerCase()) && !list.contains(folder))
					list.push(folder);
			}
		}
		#end
		return list;
	}
	
	inline public static function mergeAllTextsNamed(path:String, ?defaultDirectory:String = null, allowDuplicates:Bool = false)
	{
		if(defaultDirectory == null) defaultDirectory = Paths.getSharedPath();
		defaultDirectory = defaultDirectory.trim();
		if(!defaultDirectory.endsWith('/')) defaultDirectory += '/';
		if(!defaultDirectory.startsWith('assets/') && !defaultDirectory.startsWith('/')) defaultDirectory = 'assets/$defaultDirectory';

		var mergedList:Array<String> = [];
		var paths:Array<String> = directoriesWithFile(defaultDirectory, path);

		var defaultPath:String = defaultDirectory + path;
		if(paths.contains(defaultPath))
		{
			paths.remove(defaultPath);
			paths.insert(0, defaultPath);
		}

		for (file in paths)
		{
			var list:Array<String> = CoolUtil.coolTextFile(file);
			for (value in list)
				if((allowDuplicates || !mergedList.contains(value)) && value.length > 0)
					mergedList.push(value);
		}
		return mergedList;
	}

	#if MODS_ALLOWED
	public static function addExistingDirInRoot(foldersToCheck:Array<String>, rootDir:String, fileToFind:String)
	{
		if (rootDir == null || rootDir.length == 0) return;
		var exact:String = rootDir + fileToFind;
		if (FileSystem.exists(exact))
		{
			if (!foldersToCheck.contains(exact)) foldersToCheck.push(exact);
			return;
		}
		#if (sys && !windows)
		var ciHit:String = Paths.resolveCaseInsensitiveInRoot(rootDir, fileToFind);
		if (ciHit != null)
		{
			if (fileToFind.endsWith('/'))
			{
				if (!FileSystem.isDirectory(ciHit)) return;
				if (!ciHit.endsWith('/')) ciHit += '/';
			}
			if (!foldersToCheck.contains(ciHit)) foldersToCheck.push(ciHit);
		}
		#end
	}
	#end

	inline public static function directoriesWithFile(path:String, fileToFind:String, mods:Bool = true)
	{
		var foldersToCheck:Array<String> = [];
		//Main folder (check both sys FileSystem and embedded OpenFL assets for Android)
		if(Paths.anyExists(path + fileToFind))
			foldersToCheck.push(path + fileToFind);

		// Week folder
		if(Paths.currentLevel != null && Paths.currentLevel != path)
		{
			var pth:String = Paths.getFolderPath(fileToFind, Paths.currentLevel);
			if(!foldersToCheck.contains(pth) && Paths.anyExists(pth))
				foldersToCheck.push(pth);
		}

		#if MODS_ALLOWED
		if(mods)
		{
			// online cache override
			var strictOnly = false;
			if(Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0)
			{
				addExistingDirInRoot(foldersToCheck, Mods.onlineModCacheRoot, fileToFind);
				if(Mods.onlineStrictCacheOnly)
					strictOnly = true;
			}

			if(!strictOnly)
			{
				var allowGlobals:Bool = Mods.allowGlobalMods();
				if(Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0)
				{
					// active mod always takes priority first (never overridden by global mods)
					addExistingDirInRoot(foldersToCheck, Paths.mods(Mods.currentModDirectory + '/'), fileToFind);

					if(allowGlobals)
					{
						for(mod in Mods.getGlobalMods())
							addExistingDirInRoot(foldersToCheck, Paths.mods(mod + '/'), fileToFind);

						addExistingDirInRoot(foldersToCheck, Paths.mods(''), fileToFind);
					}
				}
				else if (allowGlobals)
				{
					// global mods first (disabled only when online fair play lock is ON)
					for(mod in Mods.getGlobalMods())
						addExistingDirInRoot(foldersToCheck, Paths.mods(mod + '/'), fileToFind);

					// Then "PsychEngine/mods/" main folder
					addExistingDirInRoot(foldersToCheck, Paths.mods(''), fileToFind);
				}
			}
		}
		#end
		return foldersToCheck;
	}

	public static function getPack(?folder:String = null):Dynamic
	{
		#if MODS_ALLOWED
		if(folder == null) folder = Mods.currentModDirectory;

		var path = Paths.mods(folder + '/pack.json');
		if(FileSystem.exists(path)) {
			try {
				#if sys
				var rawJson = File.getContent(path);
				#else
				var rawJson:String = Assets.getText(path);
				#end
				if(rawJson != null && rawJson.length > 0) return tjson.TJSON.parse(rawJson);
			} catch(e:Dynamic) {
				trace(e);
			}
		}
		if (VSliceModCompat.isActive())
		{
			var polyPack:Dynamic = VSliceModCompat.getPolymodPack(folder);
			if (polyPack != null) return polyPack;
		}
		if (CNECompact.isActive())
		{
			var cnePack:Dynamic = CNECompact.getCodenamePack(folder);
			if (cnePack != null) return cnePack;
		}
		#end
		return null;
	}

	public static var updatedOnState:Bool = false;
	public static function parseList(respectCompat:Bool = true):ModsList {
		if(!updatedOnState) updateModList();
		var list:ModsList = {enabled: [], disabled: [], all: []};

		#if MODS_ALLOWED
		var compatActive:Bool = VSliceModCompat.isActive();
		var cneCompatActive:Bool = CNECompact.isActive();
		try {
			for (mod in CoolUtil.coolTextFile(mobile.StorageUtil.getModsListPath()))
			{
				//trace('Mod: $mod');
				if(mod.trim().length < 1) continue;

				var dat = mod.split("|");
				var folder:String = dat[0];
				if (folder != null && folder.toLowerCase() == 'basegame_online') continue;
				list.all.push(folder);
				var blockedVSlice = respectCompat && !compatActive && VSliceModCompat.isVSliceOnlyMod(folder);
				var blockedCodename = respectCompat && !cneCompatActive && CNECompact.isCodenameOnlyMod(folder);
				if (dat[1] == "1" && !blockedVSlice && !blockedCodename)
					list.enabled.push(folder);
				else
					list.disabled.push(folder);
			}
		} catch(e) {
			trace(e);
		}
		#end
		return list;
	}
	
	private static function updateModList()
	{
		#if MODS_ALLOWED
		// Find all that are already ordered
		var list:Array<Array<Dynamic>> = [];
		var added:Array<String> = [];
		try {
			for (mod in CoolUtil.coolTextFile(mobile.StorageUtil.getModsListPath()))
			{
				var dat:Array<String> = mod.split("|");
				var folder:String = dat[0];
				if(folder.trim().length > 0 && FileSystem.exists(Paths.mods(folder)) && FileSystem.isDirectory(Paths.mods(folder)) && !added.contains(folder))
				{
					added.push(folder);
					list.push([folder, (dat[1] == "1")]);
				}
			}
		} catch(e) {
			trace(e);
		}
		
		var hadExistingList = list.length > 0;

		// Scan for folders that aren't on modsList.txt yet
		for (folder in getModDirectories())
		{
			if(folder.trim().length > 0 && FileSystem.exists(Paths.mods(folder)) && FileSystem.isDirectory(Paths.mods(folder)) &&
			!ignoreModFolders.contains(folder.toLowerCase()) && !added.contains(folder))
			{
				added.push(folder);
				if (!hadExistingList && folder == 'juego original')
					list.unshift([folder, true]);
				else
					list.push([folder, true]); //i like it false by default. -bb //Well, i like it True! -Shadow Mario (2022)
				//Shadow Mario (2023): What the fuck was bb thinking
			}
		}

		// Now save file
		var fileStr = '';
		for (values in list)
		{
			if(fileStr.length > 0) fileStr += '\n';
			fileStr += values[0] + '|' + (values[1] ? '1' : '0');
		}

		try {
			File.saveContent(mobile.StorageUtil.getModsListPath(), fileStr);
		} catch(e:Dynamic) {
			trace('Could not save modsList.txt: ' + e);
		}
		updatedOnState = true;
		//trace('Saved modsList.txt');
		#end
	}

	public static function loadTopMod()
	{
		Mods.currentModDirectory = '';
		
		#if MODS_ALLOWED
		var list:Array<String> = Mods.parseList().enabled;
		if(list != null)
		{
			for (mod in list)
			{
				if (mod != null && !CNECompact.isCodenameOnlyMod(mod))
				{
					Mods.currentModDirectory = mod;
					break;
				}
			}
		}
		#end
	}
}