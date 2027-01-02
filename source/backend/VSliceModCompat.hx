package backend;

import haxe.Json;
import openfl.media.Sound;
import backend.Song.SwagSong;
import backend.Song.SwagSection;
import backend.WeekData.WeekFile;
import backend.StageData.StageFile;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

using StringTools;

class VSliceModCompat
{
	public static var activePlayerVocals:String = null;
	public static var activeOpponentVocals:String = null;
	public static var activeVoiceTrack:String = '';
	public static var activeVoiceTrackOverlayMod:String = '';
	public static var activeBoyfriendId:String = null;
	public static var activeOpponentId:String = null;
	public static var activeHideBoyfriend:Bool = false;
	public static var activeHideOpponent:Bool = false;
	public static var activeHideGirlfriend:Bool = false;
	public static var activeNoteStyle:String = null;
	public static var activeStickerPack:String = null;
	static var _cachedNoteStyleId:String = null;
	static var _cachedNoteStyleAssets:Dynamic = null;
	public static var activeSongSlug:String = null;
	public static var activeSongVariation:String = 'default';
	public static var activeSongMeta:Dynamic = null;
	public static var activeRawStageId:String = null;
	public static var activeChartEvents:Array<Dynamic> = [];
	static var _altInstVarCache:Map<String, Bool> = new Map();
	static var _voiceTrackTweaksCache:Map<String, Dynamic> = new Map();
	static var _vsliceDiskDirCache:Map<String, Bool> = new Map();
	static var _resolvedSlugCache:Map<String, String> = new Map();
	static var _voiceTracksCache:Map<String, Array<String>> = new Map();
	static var _voiceTrackEntriesCache:Map<String, Array<Dynamic>> = new Map();
	static var _playerDisplayNameCache:Map<String, String> = new Map();
	static var _polymodDepsCache:Map<String, Array<String>> = new Map();
	static var _vsliceLibModCache:Map<String, Bool> = new Map();
	static var _customClassCache:Map<String, Map<String, {path:String, className:String, parentClass:String}>> = new Map();
	static var _virtualScriptCode:Map<String, String> = new Map();

	public static function getVirtualScriptCode(path:String):String
	{
		if (path == null) return null;
		return _virtualScriptCode.get(path);
	}

	/**
	 * Official Polymod/V-Slice allows multiple Module/SongEvent/NoteKind classes inside a single .hxc file.
	 * HScript flattens one class per script instance, so expand multi-listener files into virtual paths
	 * sharing top-level imports and helper classes.
	 */
	public static function expandVSliceHelperScript(filePath:String):Array<String>
	{
		if (filePath == null || filePath.length == 0 || !isActive())
			return [filePath];
		#if sys
		try
		{
			if (!FileSystem.exists(filePath) || FileSystem.isDirectory(filePath))
				return [filePath];
			var raw:String = File.getContent(filePath);
			if (raw == null || raw.length == 0)
				return [filePath];
			var norm:String = raw.replace('\r', '');
			var clean:String = stripCommentsAndStringsSameLength(norm);
			var clsRe = ~/(?:^|\n)[ \t]*(?:public[ \t]+|private[ \t]+|final[ \t]+|abstract[ \t]+)*class[ \t]+([A-Za-z_][A-Za-z0-9_]*)[ \t]+extends[ \t]+(?:[A-Za-z0-9_]+\.)*(?:Module|SongEvent|NoteKind)\b/g;
			var blocks:Array<{name:String, start:Int, end:Int}> = [];
			var pos:Int = 0;
			var len:Int = clean.length;
			while (clsRe.matchSub(clean, pos))
			{
				var mp = clsRe.matchedPos();
				var cStart:Int = mp.pos;
				if (cStart < len && clean.charAt(cStart) == '\n') cStart++;
				var cName:String = clsRe.matched(1);
				// ensure top-level declaration (brace depth 0 before class start)
				var preDepth:Int = 0;
				for (bi in 0...cStart)
				{
					var ch = clean.charCodeAt(bi);
					if (ch == 123) preDepth++;
					else if (ch == 125 && preDepth > 0) preDepth--;
				}
				var openIdx:Int = clean.indexOf('{', mp.pos + mp.len);
				if (preDepth == 0 && openIdx >= 0)
				{
					var depth:Int = 0;
					var closeIdx:Int = -1;
					for (bi in openIdx...len)
					{
						var ch = clean.charCodeAt(bi);
						if (ch == 123) depth++;
						else if (ch == 125)
						{
							depth--;
							if (depth == 0) { closeIdx = bi + 1; break; }
						}
					}
					if (closeIdx > openIdx)
					{
						blocks.push({name: cName, start: cStart, end: closeIdx});
						pos = closeIdx;
						continue;
					}
				}
				pos = mp.pos + mp.len;
			}
			if (blocks.length < 2)
				return [filePath];
			var shared = new StringBuf();
			var cur:Int = 0;
			for (b in blocks)
			{
				if (b.start > cur)
					shared.add(norm.substring(cur, b.start));
				shared.add('\n');
				cur = b.end;
			}
			if (cur < norm.length)
				shared.add(norm.substring(cur));
			var sharedStr:String = shared.toString();
			var expanded:Array<String> = [];
			for (b in blocks)
			{
				var vPath:String = filePath + '#class_' + b.name;
				_virtualScriptCode.set(vPath, sharedStr + '\n' + norm.substring(b.start, b.end) + '\n');
				expanded.push(vPath);
			}
			return expanded;
		}
		catch (_:Dynamic) {}
		#end
		return [filePath];
	}

	public static var activeStageChars:Map<String, {
		bfPos:Array<Float>,
		dadPos:Array<Float>,
		gfPos:Array<Float>,
		bfCam:Array<Float>,
		dadCam:Array<Float>,
		gfCam:Array<Float>,
		bfScale:Float,
		dadScale:Float,
		gfScale:Float,
		bfAlpha:Float,
		dadAlpha:Float,
		gfAlpha:Float,
		bfAngle:Float,
		dadAngle:Float,
		gfAngle:Float,
		bfScroll:Array<Float>,
		dadScroll:Array<Float>,
		gfScroll:Array<Float>
	}> = new Map();

	static var songDisplayToSlug:Map<String, String> = new Map();
	static var scannedSongAliases:Bool = false;

	public static var vsliceZIndexMap:Map<flixel.FlxBasic, Int> = new Map();
	public static var vsliceScriptStageObjs:Map<flixel.FlxBasic, Bool> = new Map();
	public static var vsliceOtherChars:Array<objects.Character> = [];
	public static var activeStageZIndices:Map<String, {bf:Int, dad:Int, gf:Int}> = new Map();
	public static var activeStagePropZIndices:Map<String, Map<String, Int>> = new Map();
	public static var activeStageDancingProps:Map<String, Array<{name:String, danceEvery:Int, anims:Array<String>, idx:Int}>> = new Map();
	public static var onlineForceActive:Bool = false;

	public static inline function isActive():Bool
	{
		return true;
	}

	static var _vsliceAssetScanCache:Map<String, Bool> = new Map();
	#if sys
	static var _vsliceScanMutex:sys.thread.Mutex = new sys.thread.Mutex();
	#end

	public static function shouldScanVSliceAssets():Bool
	{
		if (!isActive()) return false;
		if (states.PlayState.instance != null && states.PlayState.instance.cne != null)
			return false;
		#if (MODS_ALLOWED && sys)
		if (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0)
			return true;
		if (activeVoiceTrackOverlayMod != null && activeVoiceTrackOverlayMod.length > 0)
			return true;
		var curMod:String = (Mods.currentModDirectory != null) ? Mods.currentModDirectory.trim() : '';
		if (curMod.length == 0)
			return true;

		var globals:Array<String> = Mods.allowGlobalMods() ? Mods.getGlobalMods() : [];
		var cacheKey = curMod + '|' + globals.join(',');
		_vsliceScanMutex.acquire();
		var cached:Null<Bool> = _vsliceAssetScanCache.get(cacheKey);
		_vsliceScanMutex.release();
		if (cached != null) return cached;

		var shouldScan = false;
		var modBase:String = Paths.mods(curMod + '/');
		if (isVSliceDiskDir(modBase)
			|| FileSystem.exists(modBase + 'shared')
			|| FileSystem.exists(modBase + 'preload'))
		{
			shouldScan = true;
		}
		if (!shouldScan)
		{
			for (gm in globals)
			{
				var gBase:String = Paths.mods(gm + '/');
				if (isVSliceDiskDir(gBase)
					|| FileSystem.exists(gBase + 'shared')
					|| FileSystem.exists(gBase + 'preload'))
				{
					shouldScan = true;
					break;
				}
			}
		}
		if (!shouldScan && (FileSystem.exists(Paths.mods('shared')) || FileSystem.exists(Paths.mods('preload'))))
		{
			shouldScan = true;
		}

		_vsliceScanMutex.acquire();
		_vsliceAssetScanCache.set(cacheKey, shouldScan);
		_vsliceScanMutex.release();
		return shouldScan;
		#else
		return true;
		#end
	}

	public static function isVSliceDiskDir(dir:String):Bool
	{
		#if sys
		if (dir == null || dir.trim().length == 0) return false;
		var base = dir.replace('\\', '/');
		if (!base.endsWith('/')) base += '/';
		var isDynCache = (base.indexOf('modsCache') >= 0);
		if (!isDynCache && _vsliceDiskDirCache.exists(base))
			return _vsliceDiskDirCache.get(base);
		if (!FileSystem.exists(base) || !FileSystem.isDirectory(base))
		{
			if (!isDynCache) _vsliceDiskDirCache.set(base, false);
			return false;
		}

		if (FileSystem.exists(base + '_polymod_meta.json'))
		{
			if (!isDynCache) _vsliceDiskDirCache.set(base, true);
			return true;
		}

		for (sp in ['', 'shared/', 'preload/'])
		{
			for (lvlRel in ['data/levels/', 'ui/story-mode/levels/'])
			{
				var levelsDir = base + sp + lvlRel;
				if (FileSystem.exists(levelsDir) && FileSystem.isDirectory(levelsDir))
				{
					try
					{
						for (f in FileSystem.readDirectory(levelsDir))
							if (f.toLowerCase().endsWith('.json') && !FileSystem.isDirectory(levelsDir + f))
							{
								if (!isDynCache) _vsliceDiskDirCache.set(base, true);
								return true;
							}
					}
					catch (_:Dynamic) {}
				}
			}

			for (sngRel in ['data/songs/', 'gameplay/songs/'])
			{
			var songsDir = base + sp + sngRel;
			if (FileSystem.exists(songsDir) && FileSystem.isDirectory(songsDir))
			{
				try
				{
					for (sd in FileSystem.readDirectory(songsDir))
					{
						var sub:String = songsDir + sd;
						if (!FileSystem.isDirectory(sub)) continue;
						for (sf in FileSystem.readDirectory(sub))
						{
							var fl = sf.toLowerCase();
							if (fl.endsWith('.json') && (fl.contains('-chart') || fl.contains('-metadata')))
							{
								if (!isDynCache) _vsliceDiskDirCache.set(base, true);
								return true;
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}
			}
		}
		if (!isDynCache) _vsliceDiskDirCache.set(base, false);
		#end
		return false;
	}

	#if (MODS_ALLOWED && sys)
	static function getActiveModRoots():Array<String>
	{
		var roots:Array<String> = [];
		inline function pushRoot(r:String)
		{
			if (r == null || r.length == 0) return;
			var norm = r.replace('\\', '/');
			if (!norm.endsWith('/')) norm += '/';
			if (!roots.contains(norm)) roots.push(norm);
		}

		if (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0)
		{
			pushRoot(Mods.onlineModCacheRoot);
			if (Mods.onlineStrictCacheOnly)
				return roots;
		}

		if (activeVoiceTrackOverlayMod != null && activeVoiceTrackOverlayMod.length > 0)
			pushRoot(Paths.mods(activeVoiceTrackOverlayMod + '/'));
		var hasSpecificMod:Bool = (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0);
		if (hasSpecificMod)
			pushRoot(Paths.mods(Mods.currentModDirectory + '/'));
		for (depMod in getActiveDependencyMods())
			pushRoot(Paths.mods(depMod + '/'));
		for (gmod in Mods.getGlobalMods())
			pushRoot(Paths.mods(gmod + '/'));
		pushRoot(Paths.mods());
		return roots;
	}

	static function isVSliceLibraryMod(modName:String):Bool
	{
		if (modName == null || modName.length == 0) return false;
		if (_vsliceLibModCache.exists(modName))
			return _vsliceLibModCache.get(modName);
		var base = Paths.mods(modName + '/').replace('\\', '/');
		if (!base.endsWith('/')) base += '/';
		var result = false;
		if (FileSystem.exists(base + '_polymod_meta.json'))
		{
			var hasOwnContent = false;
			for (sp in ['', 'shared/', 'preload/'])
			{
				for (rel in ['data/levels', 'ui/story-mode/levels', 'data/songs', 'gameplay/songs'])
				{
					if (FileSystem.exists(base + sp + rel) && FileSystem.isDirectory(base + sp + rel))
					{
						try { if (FileSystem.readDirectory(base + sp + rel).length > 0) hasOwnContent = true; } catch (_:Dynamic) {}
					}
				}
			}
			if (!hasOwnContent)
			{
				for (sp in ['', 'shared/', 'preload/'])
				{
					for (ld in ['events', 'scripts/events', 'scripts/modules', 'scripts/notekinds'])
					{
						if (FileSystem.exists(base + sp + ld) && FileSystem.isDirectory(base + sp + ld))
						{
							result = true;
							break;
						}
					}
					if (result) break;
				}
			}
		}
		_vsliceLibModCache.set(modName, result);
		return result;
	}

	public static function getActiveDependencyMods():Array<String>
	{
		var out:Array<String> = [];
		#if (MODS_ALLOWED && sys)
		if (!isActive()) return out;
		if ((Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0) || Mods.onlineStrictCacheOnly)
			return out;

		var primaryMod:String = (activeVoiceTrackOverlayMod != null && activeVoiceTrackOverlayMod.length > 0)
			? activeVoiceTrackOverlayMod
			: ((Mods.currentModDirectory != null) ? Mods.currentModDirectory : '');
		if (primaryMod.length == 0) return out;
		var primaryBase:String = Paths.mods(primaryMod + '/');
		if (!isVSliceDiskDir(primaryBase)) return out;

		var enabled:Array<String> = Mods.parseList().enabled;
		if (enabled == null || enabled.length == 0) return out;

		var cacheKey = primaryMod + '|' + enabled.join(',');
		if (_polymodDepsCache.exists(cacheKey))
			return _polymodDepsCache.get(cacheKey);

		var wantedDeps:Array<String> = [];
		var metaPath = primaryBase + '_polymod_meta.json';
		if (FileSystem.exists(metaPath))
		{
			try
			{
				var meta:Dynamic = Json.parse(File.getContent(metaPath));
				if (meta != null && meta.dependencies != null && Reflect.isObject(meta.dependencies))
				{
					for (depKey in Reflect.fields(meta.dependencies))
					{
						var cleanDep:String = normalizeAlnumKey(depKey);
						if (cleanDep.length > 0 && !wantedDeps.contains(cleanDep))
							wantedDeps.push(cleanDep);
					}
				}
			}
			catch (_:Dynamic) {}
		}

		for (en in enabled)
		{
			if (en == primaryMod) continue;
			var matched = false;
			if (wantedDeps.length > 0)
			{
				var enNorm:String = normalizeAlnumKey(en);
				if (wantedDeps.contains(enNorm))
					matched = true;
				else
				{
					var pack:Dynamic = getPolymodPack(en);
					var title:String = (pack != null && pack.name != null) ? Std.string(pack.name) : en;
					var modId:String = (pack != null && pack.id != null) ? Std.string(pack.id) : null;
					if ((title != null && wantedDeps.contains(normalizeAlnumKey(title)))
						|| (modId != null && wantedDeps.contains(normalizeAlnumKey(modId))))
						matched = true;
				}
			}
			if (!matched && isVSliceLibraryMod(en))
				matched = true;
			if (matched && !out.contains(en))
				out.push(en);
		}
		_polymodDepsCache.set(cacheKey, out);
		#end
		return out;
	}

	public static function getVSliceScriptRoots():Array<String>
	{
		var roots:Array<String> = [];
		var hasActiveSong:Bool = (activeSongSlug != null && activeSongSlug.length > 0);
		var curModRoot:String = (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0)
			? Paths.mods(Mods.currentModDirectory + '/').replace('\\', '/')
			: null;
		if (curModRoot != null && !curModRoot.endsWith('/')) curModRoot += '/';

		for (root in getActiveModRoots())
		{
			if (isVSliceDiskDir(root) || (hasActiveSong && curModRoot != null && root == curModRoot))
				roots.push(root);
		}
		return roots;
	}

	static function findInVSliceScriptRoots(relPath:String):String
	{
		if (relPath == null || relPath.length == 0) return null;
		var cleanRel:String = stripLibraryPrefix(relPath);
		var subPrefixes:Array<String> = (!cleanRel.startsWith('shared/') && !cleanRel.startsWith('preload/'))
			? ['', 'shared/', 'preload/']
			: [''];

		for (root in getVSliceScriptRoots())
		{
			for (sp in subPrefixes)
			{
				var hit:String = findFileInRootCI(root, sp + cleanRel);
				if (hit != null) return hit;
			}
		}
		return null;
	}

	static function findFileInRootCI(rootDir:String, relPath:String):String
	{
		if (rootDir == null || relPath == null || relPath.length == 0) return null;
		#if !windows
		return Paths.resolveCaseInsensitiveInRoot(rootDir, relPath);
		#else
		var direct:String = rootDir + relPath;
		return FileSystem.exists(direct) ? direct : null;
		#end
	}
	#end

	public static function clearPathCaches()
	{
		_vsliceDiskDirCache.clear();
		#if sys
		_vsliceScanMutex.acquire();
		_vsliceAssetScanCache.clear();
		_vsliceScanMutex.release();
		#else
		_vsliceAssetScanCache.clear();
		#end
		_preprocessHxcCache.clear();
		_preprocessHxcCacheCount = 0;
		_resolvedSlugCache.clear();
		_voiceTracksCache.clear();
		_voiceTrackEntriesCache.clear();
		_playerDisplayNameCache.clear();
		_polymodDepsCache.clear();
		_vsliceLibModCache.clear();
		_voiceTrackTweaksCache.clear();
		_altInstVarCache.clear();
	}

	public static var activeConversation:VSliceConversationBox = null;

	public static function startConversation(conversationId:String)
	{
		var ps = states.PlayState.instance;
		if (ps == null) return;
		if (activeConversation != null)
		{
			try { ps.remove(activeConversation, true); activeConversation.destroy(); } catch (_:Dynamic) {}
			activeConversation = null;
		}

		var convJson:Dynamic = null;
		if (conversationId != null && conversationId.trim().length > 0)
		{
			var cleanId = conversationId.trim();
			var relPath = 'data/dialogue/conversations/' + cleanId + '.json';
			var diskPath:String = findInActiveMods(relPath);
			#if sys
			if (diskPath != null && FileSystem.exists(diskPath))
			{
				try { convJson = Json.parse(File.getContent(diskPath)); } catch (_:Dynamic) {}
			}
			#end
			if (convJson == null)
			{
				try
				{
					var assetTxt:String = VSliceAssets.getText(relPath);
					if (assetTxt != null && assetTxt.trim().length > 0)
						convJson = Json.parse(assetTxt);
				}
				catch (_:Dynamic) {}
			}
		}

		var entries:Array<Dynamic> = (convJson != null && convJson.dialogue != null && Std.isOfType(convJson.dialogue, Array))
			? cast convJson.dialogue
			: null;

		if (entries == null || entries.length == 0)
		{
			trace('[VSliceModCompat] startConversation("$conversationId"): missing or empty conversation JSON, resuming.');
			ps.inCutscene = false;
			new flixel.util.FlxTimer().start(0.01, function(_) {
				var curPs = states.PlayState.instance;
				if (curPs == null) return;
				curPs.callOnHScript('onDialogueEnd', []);
				@:privateAccess if (!curPs.startedCountdown && !curPs.endingSong)
					curPs.startCountdown();
			});
			return;
		}

		ps.inCutscene = true;
		var box = new VSliceConversationBox(convJson, function() {
			activeConversation = null;
			var curPs = states.PlayState.instance;
			if (curPs == null) return;
			curPs.inCutscene = false;
			curPs.callOnHScript('onDialogueEnd', []);
			@:privateAccess if (!curPs.startedCountdown && !curPs.endingSong)
				curPs.startCountdown();
		});
		activeConversation = box;
		box.cameras = [ps.camHUD];
		ps.add(box);
	}

	static var _lockedFreeplayCache:Map<String, Map<String, Array<String>>> = new Map();

	public static function isSongLockedInFreeplay(modFolder:String, songName:String, ?variation:String = ''):Bool
	{
		#if (MODS_ALLOWED && sys)
		if (modFolder == null || modFolder.trim().length == 0 || songName == null || songName.trim().length == 0)
			return false;
		var cleanMod = modFolder.trim();
		var rules = _lockedFreeplayCache.get(cleanMod);
		if (rules == null)
		{
			rules = new Map<String, Array<String>>();
			var modRoot:String = Paths.mods(cleanMod + '/');
			var mapRe = ~/var\s+lockedSongs\b[^=]*=\s*\[([\s\S]*?)\]\s*;/;
			var entryRe = ~/['"]([A-Za-z0-9_\- ]+)['"]\s*=>\s*\{([^}]*)\}/g;
			var charRe = ~/character\s*:\s*['"]([A-Za-z0-9_\-]+)['"]/;
			for (sp in ['', 'shared/', 'preload/'])
			{
				for (sub in ['scripts/menu', 'scripts/modules'])
				{
					var dir:String = modRoot + sp + sub;
					if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) continue;
					try
					{
						for (fn in FileSystem.readDirectory(dir))
						{
							var fl:String = fn.toLowerCase();
							if (!fl.endsWith('.hxc') && !fl.endsWith('.hx')) continue;
							var content = File.getContent(dir + '/' + fn);
							if (content == null || content.indexOf('lockedSongs') == -1) continue;
							if (!mapRe.match(content)) continue;
							var body:String = mapRe.matched(1);
							var pos = 0;
							while (entryRe.matchSub(body, pos))
							{
								var sId = entryRe.matched(1).trim().toLowerCase();
								var opts:String = entryRe.matched(2);
								var cId:String = charRe.match(opts) ? charRe.matched(1).trim().toLowerCase() : '*';
								var list = rules.get(sId);
								if (list == null)
								{
									list = [];
									rules.set(sId, list);
								}
								if (!list.contains(cId)) list.push(cId);
								var mp = entryRe.matchedPos();
								pos = mp.pos + mp.len;
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}
			_lockedFreeplayCache.set(cleanMod, rules);
		}
		if (!rules.keys().hasNext()) return false;
		var lowSong = songName.trim().toLowerCase();
		var fmtSong = Paths.formatToSongPath(songName);
		var lowVar:String = (variation != null) ? variation.trim().toLowerCase() : '';
		var slug:String = resolveSongSlug(songName);
		var cands:Array<String> = [lowSong, fmtSong];
		if (slug != null && slug.length > 0 && !cands.contains(slug.toLowerCase()))
			cands.push(slug.toLowerCase());
		for (c in cands)
		{
			var lockedChars = rules.get(c);
			if (lockedChars == null) continue;
			if (lockedChars.contains('*')) return true;
			if (lowVar.length > 0 && lockedChars.contains(lowVar)) return true;
		}
		#end
		return false;
	}

	static var _albumArtCache:Map<String, {artPath:String, titlePngPath:String, titleXmlPath:String, titleOffsetX:Float, titleOffsetY:Float, ostName:String}> = new Map();

	public static function resolveSongAlbumArt(modFolder:String, songName:String, ?variation:String = ''):{artPath:String, titlePngPath:String, titleXmlPath:String, titleOffsetX:Float, titleOffsetY:Float, ostName:String}
	{
		#if (MODS_ALLOWED && sys)
		if (modFolder == null || modFolder.trim().length == 0 || songName == null || songName.trim().length == 0)
			return null;
		var cleanMod = modFolder.trim();
		var lowVar:String = (variation != null) ? variation.trim().toLowerCase() : '';
		var cacheKey = cleanMod + '|' + songName.trim().toLowerCase() + '|' + lowVar;
		if (_albumArtCache.exists(cacheKey))
			return _albumArtCache.get(cacheKey);

		var modRoot:String = Paths.mods(cleanMod + '/');
		var prevMod:String = Mods.currentModDirectory;
		Mods.currentModDirectory = cleanMod;
		var slug:String = resolveSongSlug(songName);
		Mods.currentModDirectory = prevMod;
		if (slug == null || slug.trim().length == 0) slug = Paths.formatToSongPath(songName);

		var metaCands:Array<String> = [];
		for (sRoot in ['data/songs/', 'gameplay/songs/'])
		{
			if (lowVar.length > 0 && lowVar != 'default')
				metaCands.push(sRoot + slug + '/' + slug + '-metadata-' + lowVar + '.json');
			metaCands.push(sRoot + slug + '/' + slug + '-metadata.json');
		}

		var albumId:String = null;
		for (sp in ['', 'shared/', 'preload/'])
		{
			for (mc in metaCands)
			{
				var mp:String = modRoot + sp + mc;
				if (!FileSystem.exists(mp)) continue;
				try
				{
					var mj:Dynamic = haxe.Json.parse(File.getContent(mp));
					if (mj != null && mj.playData != null && mj.playData.album != null)
					{
						var aid:String = Std.string(mj.playData.album).trim();
						if (aid.length > 0) { albumId = aid; break; }
					}
				}
				catch (_:Dynamic) {}
			}
			if (albumId != null) break;
		}
		if (albumId == null)
		{
			_albumArtCache.set(cacheKey, null);
			return null;
		}

		var albumData:Dynamic = null;
		for (sp in ['', 'shared/', 'preload/'])
		{
			for (aRoot in ['data/ui/freeplay/albums/', 'ui/freeplay/albums/'])
			{
				var ap = modRoot + sp + aRoot + albumId + '.json';
				if (!FileSystem.exists(ap)) continue;
				try { albumData = haxe.Json.parse(File.getContent(ap)); break; } catch (_:Dynamic) {}
			}
			if (albumData != null) break;
		}
		if (albumData == null || albumData.albumArtAsset == null)
		{
			_albumArtCache.set(cacheKey, null);
			return null;
		}

		function findImgPath(assetKey:String):String
		{
			if (assetKey == null) return null;
			var k = stripLibraryPrefix(assetKey).trim();
			if (k.length == 0) return null;
			if (k.toLowerCase().endsWith('.png')) k = k.substr(0, k.length - 4);
			for (sp in ['', 'shared/', 'preload/'])
			{
				var p = modRoot + sp + 'images/' + k + '.png';
				if (FileSystem.exists(p)) return p;
				var pDirect = modRoot + sp + k + '.png';
				if (FileSystem.exists(pDirect)) return pDirect;
			}
			return null;
		}

		var artPath:String = findImgPath(Std.string(albumData.albumArtAsset));
		if (artPath == null)
		{
			_albumArtCache.set(cacheKey, null);
			return null;
		}
		var titlePngPath:String = (albumData.albumTitleAsset != null) ? findImgPath(Std.string(albumData.albumTitleAsset)) : null;
		var titleXmlPath:String = null;
		if (titlePngPath != null)
		{
			var xc = titlePngPath.substr(0, titlePngPath.length - 4) + '.xml';
			if (FileSystem.exists(xc)) titleXmlPath = xc;
		}
		var offX = 0.0;
		var offY = 0.0;
		if (albumData.albumTitleOffsets != null && Std.isOfType(albumData.albumTitleOffsets, Array))
		{
			var oa:Array<Dynamic> = cast albumData.albumTitleOffsets;
			if (oa.length >= 1 && oa[0] != null) offX = Std.parseFloat(Std.string(oa[0]));
			if (oa.length >= 2 && oa[1] != null) offY = Std.parseFloat(Std.string(oa[1]));
			if (Math.isNaN(offX)) offX = 0.0;
			if (Math.isNaN(offY)) offY = 0.0;
		}
		var ostName:String = (albumData.albumOSTName != null) ? Std.string(albumData.albumOSTName).trim() : '';
		var res = {
			artPath: artPath,
			titlePngPath: titlePngPath,
			titleXmlPath: titleXmlPath,
			titleOffsetX: offX,
			titleOffsetY: offY,
			ostName: ostName
		};
		_albumArtCache.set(cacheKey, res);
		return res;
		#else
		return null;
		#end
	}

	public static function resetRuntimeCaches()
	{
		_lockedFreeplayCache.clear();
		_albumArtCache.clear();
		if (activeConversation != null)
		{
			try { activeConversation.destroy(); } catch (_:Dynamic) {}
			activeConversation = null;
		}
		clearActiveSongContext();
		resetSongStoryState();
		if (_conductorProxy != null) _conductorProxy.reset();
		activeStageChars.clear();
		activeStageZIndices.clear();
		activeStagePropZIndices.clear();
		activeStageDancingProps.clear();
		vsliceZIndexMap.clear();
		vsliceScriptStageObjs.clear();
		vsliceOtherChars = [];
		songDisplayToSlug.clear();
		scannedSongAliases = false;
		_resolvedSlugCache.clear();
		_voiceTracksCache.clear();
	}

	public static function getZIndex(obj:flixel.FlxBasic):Int
	{
		if (obj == null) return 0;
		if (vsliceZIndexMap.exists(obj)) return vsliceZIndexMap.get(obj);
		var ps = states.PlayState.instance;
		if (ps != null)
		{
			var zCfg = activeStageZIndices.get(states.PlayState.curStage);
			if (zCfg == null)
			{
				var rawSt:String = getActiveRawStageId(states.PlayState.curStage);
				if (rawSt != null) zCfg = activeStageZIndices.get(rawSt);
			}
			if (zCfg != null)
			{
				if (obj == ps.boyfriend || obj == ps.boyfriendGroup) return zCfg.bf;
				if (obj == ps.dad || obj == ps.dadGroup) return zCfg.dad;
				if (obj == ps.gf || obj == ps.gfGroup) return zCfg.gf;
			}
		}
		return 0;
	}

	public static function onStageBeatHit(ps:states.PlayState, curBeat:Int)
	{
		if (ps == null || curBeat < 0) return;
		VSliceConductorProxy.dispatchBeatHit();
		if (_conductorProxy != null) try { _conductorProxy.onBeatHit.dispatch(); } catch (_:Dynamic) {}
		if (vsliceOtherChars.length > 0)
		{
			for (ch in vsliceOtherChars)
			{
				if (ch == null || !ch.exists || !ch.alive || !ch.active || !ch.visible) continue;
				if (ch == ps.boyfriend || ch == ps.dad || ch == ps.gf) continue;
				if (ps.isOnlineMatch() && ps.onlineExtraChars != null)
				{
					var isOnlineExtra:Bool = false;
					for (ex in ps.onlineExtraChars)
					{
						if (ex == ch) { isOnlineExtra = true; break; }
					}
					if (isOnlineExtra) continue;
				}
				if (ps.members == null || ps.members.indexOf(ch) < 0) continue;
				if (ch.danceEveryNumBeats > 0 && curBeat % ch.danceEveryNumBeats == 0 && !ch.stunned)
				{
					var animName:String = ch.getAnimationName();
					if (animName == null || !StringTools.startsWith(animName, 'sing'))
						ch.dance();
				}
			}
		}
		var list = activeStageDancingProps.get(states.PlayState.curStage);
		if (ps.gfGroup != null && ps.gfGroup.members != null)
		{
			for (m in ps.gfGroup.members)
			{
				if (Std.isOfType(m, VSliceSpeakerSprite))
				{
					var spk:VSliceSpeakerSprite = cast m;
					var every:Int = (ps.gf != null && ps.gf.danceEveryNumBeats > 0) ? ps.gf.danceEveryNumBeats : 1;
					if (curBeat % every == 0)
						spk.dance(true);
				}
			}
		}
		if (list == null || list.length == 0) return;
		for (dp in list)
		{
			if (dp.danceEvery <= 0 || curBeat % dp.danceEvery != 0 || dp.anims.length == 0) continue;
			var spr:Dynamic = ps.variables.get(dp.name);
			if (spr == null) continue;
			var animName:String = dp.anims[dp.idx % dp.anims.length];
			dp.idx = (dp.idx + 1) % dp.anims.length;
			try
			{
				if (Std.isOfType(spr, flixel.FlxSprite))
				{
					var fs:flixel.FlxSprite = cast spr;
					if (fs.animation != null && fs.animation.exists(animName))
						fs.animation.play(animName, true);
				}
				else if (Reflect.hasField(spr, 'anim') && Reflect.field(spr, 'anim') != null)
				{
					Reflect.callMethod(Reflect.field(spr, 'anim'), Reflect.field(Reflect.field(spr, 'anim'), 'play'), [animName, true]);
				}
			}
			catch (_:Dynamic) {}
		}
	}

	public static function getActiveCountdownConfig():Null<{sounds:Array<String>, hideDefaultSprites:Bool}>
	{
		#if (MODS_ALLOWED && sys)
		if (!isActive() || activeNoteStyle == null || activeNoteStyle.length == 0) return null;
		var p:String = findInActiveMods('data/notestyles/' + activeNoteStyle + '.json');
		if (p == null) p = findInActiveMods('data/ui/noteStyles/' + activeNoteStyle + '.json');
		if (p == null) p = findInActiveMods('gameplay/notestyles/' + activeNoteStyle + '/' + activeNoteStyle + '.json');
		if (p == null) return null;
		try
		{
			var j:Dynamic = Json.parse(File.getContent(p));
			if (j == null || j.assets == null) return null;
			var keys:Array<String> = ['countdownThree', 'countdownTwo', 'countdownOne', 'countdownGo'];
			var sounds:Array<String> = [null, null, null, null];
			var hideDef = false;
			for (i in 0...keys.length)
			{
				var entry:Dynamic = Reflect.field(j.assets, keys[i]);
				if (entry == null) continue;
				if (entry.scale != null && Std.parseFloat(Std.string(entry.scale)) <= 0.02)
					hideDef = true;
				if (!hideDef && entry.assetPath != null)
				{
					var apStr:String = stripLibraryPrefix(Std.string(entry.assetPath).trim());
					if (apStr.length > 0)
					{
						var apGfx = Paths.image(apStr);
						if (apGfx != null && apGfx.bitmap != null && apGfx.bitmap.width <= 8 && apGfx.bitmap.height <= 8)
						{
							var allTransparent = true;
							for (py in 0...apGfx.bitmap.height)
							{
								for (px in 0...apGfx.bitmap.width)
								{
									if (((apGfx.bitmap.getPixel32(px, py) >>> 24) & 0xFF) != 0)
									{
										allTransparent = false;
										break;
									}
								}
								if (!allTransparent) break;
							}
							if (allTransparent) hideDef = true;
						}
					}
				}
				if (entry.data != null && entry.data.audioPath != null)
					sounds[i] = stripLibraryPrefix(Std.string(entry.data.audioPath));
			}
			return {sounds: sounds, hideDefaultSprites: hideDef};
		}
		catch (_:Dynamic) {}
		#end
		return null;
	}

	static var _noteStyleAssetsCache:Map<String, Dynamic> = new Map();
	static var _noteKindMetaCache:Map<String, {noteStyleId:String, scoreable:Bool, noAnim:Bool, animSuffix:String}> = null;
	static var _noteKindCacheKey:String = '';

	public static function getNoteKindMetadata(kindId:String):{noteStyleId:String, scoreable:Bool, noAnim:Bool, animSuffix:String}
	{
		if (kindId == null || kindId.trim().length == 0 || !isActive()) return null;
		#if (MODS_ALLOWED && sys)
		var key:String = ((Mods.currentModDirectory != null) ? Mods.currentModDirectory : '') + '|' + activeVoiceTrackOverlayMod;
		if (_noteKindMetaCache == null || _noteKindCacheKey != key)
		{
			_noteKindMetaCache = new Map();
			_noteKindCacheKey = key;
			for (root in getActiveModRoots())
			{
				for (sp in ['', 'shared/', 'preload/'])
				{
					for (nkRel in ['scripts/notekinds', 'gameplay/notekinds'])
					{
					var dir = root + sp + nkRel;
					if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) continue;
					try
					{
						for (fn in FileSystem.readDirectory(dir))
						{
							var fl:String = fn.toLowerCase();
							if (!fl.endsWith('.hxc') && !fl.endsWith('.hx')) continue;
							var code = File.getContent(dir + '/' + fn);
							if (code == null || code.length == 0) continue;
							var clsParts:Array<String> = code.split('extends NoteKind');
							for (ci in 1...clsParts.length)
							{
								var chunk:String = clsParts[ci];
								var supIdx:Int = chunk.indexOf('super(');
								if (supIdx < 0) continue;
								var endIdx:Int = chunk.indexOf(');', supIdx);
								if (endIdx < 0) continue;
								var argsStr = chunk.substr(supIdx + 6, endIdx - (supIdx + 6));
								var args:Array<String> = [];
								var cur = new StringBuf();
								var inStr = '';
								var depth = 0;
								for (i in 0...argsStr.length)
								{
									var ch:String = argsStr.charAt(i);
									if (inStr.length > 0)
									{
										cur.add(ch);
										if (ch == inStr && (i == 0 || argsStr.charAt(i - 1) != '\\')) inStr = '';
									}
									else
									{
										if (ch == "'" || ch == '"') { inStr = ch; cur.add(ch); }
										else if (ch == '(' || ch == '[' || ch == '{') { depth++; cur.add(ch); }
										else if (ch == ')' || ch == ']' || ch == '}') { if (depth > 0) depth--; cur.add(ch); }
										else if (ch == ',' && depth == 0) { args.push(cur.toString().trim()); cur = new StringBuf(); }
										else cur.add(ch);
									}
								}
								var lastArg = cur.toString().trim();
								if (lastArg.length > 0) args.push(lastArg);
								function unquoteStr(s:String):String {
									if (s == null) return null;
									var t:String = s.trim();
									if (t == 'null' || t.length < 2) return null;
									if ((t.startsWith("'") && t.endsWith("'")) || (t.startsWith('"') && t.endsWith('"')))
										return t.substr(1, t.length - 2).replace("\\'", "'").replace('\\"', '"');
									return null;
								}
								var kId:String = args.length > 0 ? unquoteStr(args[0]) : null;
								if (kId == null || kId.length == 0) continue;
								var nStyle:String = args.length > 2 ? unquoteStr(args[2]) : null;
								var noAnim = (args.length > 4 && args[4].trim() == 'true');
								var sfx:String = args.length > 5 ? unquoteStr(args[5]) : null;
								var bodySlice = chunk.substr(endIdx, Std.int(Math.min(260, chunk.length - endIdx)));
								var classIdx:Int = bodySlice.indexOf('class ');
								if (classIdx > 0) bodySlice = bodySlice.substr(0, classIdx);
								var sc = !bodySlice.contains('scoreable = false') && !bodySlice.contains('scoreable=false');
								if (!_noteKindMetaCache.exists(kId))
									_noteKindMetaCache.set(kId, {noteStyleId: nStyle, scoreable: sc, noAnim: noAnim, animSuffix: sfx});
							}
						}
					}
					catch (_:Dynamic) {}
					}
				}
			}
		}
		return _noteKindMetaCache.get(kindId);
		#else
		return null;
		#end
	}

	static var _mergedCharNoteSuffixCache:Map<String, Map<String, String>> = null;
	static var _mergedCharNoteSuffixCacheKey:String = '';

	public static function getMergedCharacterNoteAnimSuffix(charName:String, noteKind:String):Null<String>
	{
		if (charName == null || charName.length == 0 || noteKind == null || noteKind.length == 0 || !isActive())
			return null;
		#if (MODS_ALLOWED && sys)
		var key:String = ((Mods.currentModDirectory != null) ? Mods.currentModDirectory : '') + '|' + activeVoiceTrackOverlayMod;
		if (_mergedCharNoteSuffixCache == null || _mergedCharNoteSuffixCacheKey != key)
		{
			_mergedCharNoteSuffixCache = new Map();
			_mergedCharNoteSuffixCacheKey = key;
		}
		var charMap:Map<String, String> = _mergedCharNoteSuffixCache.get(charName);
		if (charMap == null)
		{
			charMap = new Map();
			var caseRe = ~/\bcase\s+(['"][^'"]+['"](?:\s*,\s*['"][^'"]+['"])*)\s*:/g;
			var playSingRe = ~/\bplaySingAnimation\s*\([^;{}]*,\s*['"]([A-Za-z0-9_-]+)['"]\s*\)/;
			var quoteRe = ~/['"]([^'"]+)['"]/g;
			var onNoteHitRe = ~/\bfunction\s+onNoteHit\s*\(/;
			for (root in getActiveModRoots())
			{
				for (sp in ['', 'shared/', 'preload/'])
				{
					for (rel in ['_merge/gameplay/characters/' + charName + '/' + charName + '.hxc', '_merge/scripts/characters/' + charName + '.hxc', '_merge/scripts/characters/' + charName + '.hx'])
					{
						var cand:String = root + sp + rel;
						if (!FileSystem.exists(cand) || FileSystem.isDirectory(cand)) continue;
						try
						{
							var code:String = File.getContent(cand);
							if (code == null || !onNoteHitRe.match(code)) continue;
							var startPos:Int = onNoteHitRe.matchedPos().pos;
							var braceOpen:Int = code.indexOf('{', startPos);
							if (braceOpen < 0) continue;
							var depth:Int = 0;
							var braceClose:Int = -1;
							for (ci in braceOpen...code.length)
							{
								var ch:Int = code.charCodeAt(ci);
								if (ch == 123) depth++;
								else if (ch == 125)
								{
									depth--;
									if (depth == 0) { braceClose = ci; break; }
								}
							}
							if (braceClose <= braceOpen) continue;
							var body:String = code.substr(braceOpen + 1, braceClose - braceOpen - 1);
							var hits:Array<{pos:Int, end:Int, rawKinds:String}> = [];
							var scanPos:Int = 0;
							while (caseRe.matchSub(body, scanPos))
							{
								var mp = caseRe.matchedPos();
								hits.push({pos: mp.pos, end: mp.pos + mp.len, rawKinds: caseRe.matched(1)});
								scanPos = mp.pos + mp.len;
							}
							for (hi in 0...hits.length)
							{
								var sliceEnd:Int = (hi + 1 < hits.length) ? hits[hi + 1].pos : body.length;
								var chunk:String = body.substr(hits[hi].end, sliceEnd - hits[hi].end);
								var defIdx:Int = chunk.indexOf('default:');
								if (defIdx >= 0) chunk = chunk.substr(0, defIdx);
								if (!playSingRe.match(chunk)) continue;
								var sfx:String = playSingRe.matched(1).trim();
								if (sfx.length == 0) continue;
								if (!sfx.startsWith('-')) sfx = '-' + sfx;
								var qPos:Int = 0;
								var rawK:String = hits[hi].rawKinds;
								while (quoteRe.matchSub(rawK, qPos))
								{
									var kStr:String = quoteRe.matched(1);
									if (kStr.length > 0 && !charMap.exists(kStr))
										charMap.set(kStr, sfx);
									var qmp = quoteRe.matchedPos();
									qPos = qmp.pos + qmp.len;
								}
							}
						}
						catch (_:Dynamic) {}
					}
				}
			}
			_mergedCharNoteSuffixCache.set(charName, charMap);
		}
		return charMap.get(noteKind);
		#else
		return null;
		#end
	}

	public static function getActiveNoteStyleAssets():Dynamic
	{
		if (!isActive() || activeNoteStyle == null || activeNoteStyle.length == 0) return null;
		if (_cachedNoteStyleId == activeNoteStyle) return _cachedNoteStyleAssets;
		_cachedNoteStyleId = activeNoteStyle;
		_cachedNoteStyleAssets = getNoteStyleAssetsById(activeNoteStyle);
		return _cachedNoteStyleAssets;
	}

	public static function getNoteStyleAssetsById(styleId:String):Dynamic
	{
		#if (MODS_ALLOWED && sys)
		if (!isActive() || styleId == null || styleId.length == 0) return null;
		if (_noteStyleAssetsCache.exists(styleId)) return _noteStyleAssetsCache.get(styleId);

		var p:String = findInActiveMods('data/notestyles/' + styleId + '.json');
		if (p == null) p = findInActiveMods('data/ui/noteStyles/' + styleId + '.json');
		if (p == null) p = findInActiveMods('gameplay/notestyles/' + styleId + '/' + styleId + '.json');
		if (p == null) { _noteStyleAssetsCache.set(styleId, null); return null; }
		try
		{
			var j:Dynamic = Json.parse(File.getContent(p));
			if (j == null || j.assets == null) { _noteStyleAssetsCache.set(styleId, null); return null; }

			function getPref(d:Dynamic, field:String, defVal:String):String {
				if (d == null) return defVal;
				var entry:Dynamic = Reflect.field(d, field);
				if (entry != null && entry.prefix != null) return Std.string(entry.prefix);
				return defVal;
			}
			function getFps(d:Dynamic, field:String, defVal:Int):Int {
				if (d == null) return defVal;
				var entry:Dynamic = Reflect.field(d, field);
				if (entry != null && entry.frameRate != null) {
					var fv:Null<Int> = Std.parseInt(Std.string(entry.frameRate));
					if (fv != null && fv > 0) return fv;
				}
				return defVal;
			}
			function getLooped(d:Dynamic, field:String):Bool {
				if (d == null) return false;
				var entry:Dynamic = Reflect.field(d, field);
				return entry != null && entry.looped == true;
			}

			var nObj:Dynamic = Reflect.field(j.assets, 'note');
			var sObj:Dynamic = Reflect.field(j.assets, 'noteStrumline');
			var hObj:Dynamic = Reflect.field(j.assets, 'holdNote');
			var spObj:Dynamic = Reflect.field(j.assets, 'noteSplash');
			var hcObj:Dynamic = Reflect.field(j.assets, 'holdNoteCover');

			var notePath:String = (nObj != null && nObj.assetPath != null) ? stripLibraryPrefix(Std.string(nObj.assetPath)) : null;
			var strumPath:String = (sObj != null && sObj.assetPath != null) ? stripLibraryPrefix(Std.string(sObj.assetPath)) : null;
			var holdPath:String = (hObj != null && hObj.assetPath != null) ? stripLibraryPrefix(Std.string(hObj.assetPath)) : null;
			var splashPath:String = (spObj != null && spObj.assetPath != null) ? stripLibraryPrefix(Std.string(spObj.assetPath)) : null;
			inline function hasModImg(relNoExt:String):Bool {
				return findImageInActiveMods(relNoExt + '.png') != null
					|| findImageInActiveMods(relNoExt + '.astc') != null;
			}
			if (notePath != null && !hasModImg(notePath)) notePath = null;
			if (strumPath != null && !hasModImg(strumPath)) strumPath = null;
			if (holdPath != null && !hasModImg(holdPath)) holdPath = null;
			var spDataPre:Dynamic = (spObj != null) ? spObj.data : null;
			var spDisabled:Bool = (spDataPre != null && Reflect.field(spDataPre, 'enabled') == false);
			if (spDisabled || (splashPath != null && !hasModImg(splashPath))) splashPath = null;

			var hcSharedPath:String = (hcObj != null && hcObj.assetPath != null && Std.string(hcObj.assetPath).trim().length > 0)
				? stripLibraryPrefix(Std.string(hcObj.assetPath)) : null;
			var hcData:Dynamic = (hcObj != null) ? hcObj.data : null;
			var hcDisabled:Bool = (hcData != null && Reflect.field(hcData, 'enabled') == false);
			var hcDirs:Array<String> = ['left', 'down', 'up', 'right'];
			var holdCovers:Array<Dynamic> = [];
			var hasAnyHoldCover = false;
			if (!hcDisabled)
			{
				for (dirKey in hcDirs)
				{
					var entry:Dynamic = (hcData != null) ? Reflect.field(hcData, dirKey) : null;
					var ap:String = (entry != null && entry.assetPath != null && Std.string(entry.assetPath).trim().length > 0)
						? stripLibraryPrefix(Std.string(entry.assetPath)) : hcSharedPath;
					if (ap != null && hasModImg(ap))
					{
						hasAnyHoldCover = true;
						holdCovers.push({
							assetPath: ap,
							start: (entry != null && entry.start != null && entry.start.prefix != null) ? Std.string(entry.start.prefix) : 'holdCoverStart',
							hold: (entry != null && entry.hold != null && entry.hold.prefix != null) ? Std.string(entry.hold.prefix) : 'holdCover',
							end: (entry != null && entry.end != null && entry.end.prefix != null) ? Std.string(entry.end.prefix) : 'holdCoverEnd'
						});
					}
					else
					{
						holdCovers.push(null);
					}
				}
			}
			var jMap:Map<String, Dynamic> = new Map();
			var hasAnyJudgement = false;
			for (jPair in [
				{key: 'sick', field: 'judgementSick'},
				{key: 'good', field: 'judgementGood'},
				{key: 'bad', field: 'judgementBad'},
				{key: 'shit', field: 'judgementShit'}
			])
			{
				var jObj:Dynamic = Reflect.field(j.assets, jPair.field);
				if (jObj != null && jObj.assetPath != null)
				{
					var jPath:String = stripLibraryPrefix(Std.string(jObj.assetPath));
					if (jPath != null && jPath.length > 0 && hasModImg(jPath))
					{
						var jScale:Float = (jObj.scale != null) ? Std.parseFloat(Std.string(jObj.scale)) : 1.0;
						if (Math.isNaN(jScale) || jScale <= 0) jScale = 1.0;
						jMap.set(jPair.key, {
							assetPath: jPath,
							scale: jScale,
							isPixel: (jObj.isPixel == true)
						});
						hasAnyJudgement = true;
					}
				}
			}

			var comboNums:Array<Dynamic> = [];
			var hasAnyComboNum = false;
			for (d in 0...10)
			{
				var cObj:Dynamic = Reflect.field(j.assets, 'comboNumber' + d);
				if (cObj != null && cObj.assetPath != null)
				{
					var cPath:String = stripLibraryPrefix(Std.string(cObj.assetPath));
					if (cPath != null && cPath.length > 0 && hasModImg(cPath))
					{
						var cScale:Float = (cObj.scale != null) ? Std.parseFloat(Std.string(cObj.scale)) : 1.0;
						if (Math.isNaN(cScale) || cScale <= 0) cScale = 1.0;
						comboNums.push({
							assetPath: cPath,
							scale: cScale,
							isPixel: (cObj.isPixel == true)
						});
						hasAnyComboNum = true;
					}
					else comboNums.push(null);
				}
				else comboNums.push(null);
			}

			if (notePath == null && strumPath == null && holdPath == null && splashPath == null && !hasAnyHoldCover && !hasAnyJudgement && !hasAnyComboNum && !hcDisabled && !spDisabled) return null;

			var nScale:Float = (nObj != null && nObj.scale != null) ? Std.parseFloat(Std.string(nObj.scale)) : 0.7;
			if (Math.isNaN(nScale) || nScale <= 0) nScale = 0.7;
			var sScale:Float = (sObj != null && sObj.scale != null) ? Std.parseFloat(Std.string(sObj.scale)) : 0.7;
			if (Math.isNaN(sScale) || sScale <= 0) sScale = 0.7;
			var spScale:Float = (spObj != null && spObj.scale != null) ? Std.parseFloat(Std.string(spObj.scale)) : 1.0;
			if (Math.isNaN(spScale) || spScale <= 0) spScale = 1.0;
			var spAlpha:Float = (spObj != null && spObj.alpha != null) ? Std.parseFloat(Std.string(spObj.alpha)) : 0.6;
			if (Math.isNaN(spAlpha) || spAlpha <= 0) spAlpha = 0.6;
			var spOffsets:Array<Float> = parseVec2(spObj != null ? spObj.offsets : null, 0.0, 0.0);

			inline function getSplashArr(d:Dynamic, field:String):Array<String> {
				var res:Array<String> = [];
				if (d == null) return res;
				var raw:Dynamic = Reflect.field(d, field);
				if (raw != null && Std.isOfType(raw, Array))
				{
					for (item in (cast raw : Array<Dynamic>))
					{
						if (item != null && item.prefix != null)
							res.push(Std.string(item.prefix));
					}
				}
				return res;
			}
			var spData:Dynamic = (spObj != null) ? spObj.data : null;
			var spPrefixes:Array<Array<String>> = [
				getSplashArr(spData, 'leftSplashes'),
				getSplashArr(spData, 'downSplashes'),
				getSplashArr(spData, 'upSplashes'),
				getSplashArr(spData, 'rightSplashes')
			];

			var nData:Dynamic = (nObj != null) ? nObj.data : null;
			var sData:Dynamic = (sObj != null) ? sObj.data : null;

			var hcScale:Float = (hcObj != null && hcObj.scale != null) ? Std.parseFloat(Std.string(hcObj.scale)) : 1.0;
			if (Math.isNaN(hcScale) || hcScale <= 0) hcScale = 1.0;
			var hcOffsets:Array<Float> = parseVec2(hcObj != null ? hcObj.offsets : null, 0.0, 0.0);

			var builtStyle:Dynamic = {
				noteAssetPath: notePath,
				noteScale: nScale,
				noteIsPixel: (nObj != null && nObj.isPixel == true),
				notePrefixes: [
					getPref(nData, 'left', 'purple0'),
					getPref(nData, 'down', 'blue0'),
					getPref(nData, 'up', 'green0'),
					getPref(nData, 'right', 'red0')
				],
				noteFps: [
					getFps(nData, 'left', 24),
					getFps(nData, 'down', 24),
					getFps(nData, 'up', 24),
					getFps(nData, 'right', 24)
				],
				noteLooped: [
					getLooped(nData, 'left'),
					getLooped(nData, 'down'),
					getLooped(nData, 'up'),
					getLooped(nData, 'right')
				],
				strumAssetPath: strumPath,
				strumScale: sScale,
				strumIsPixel: (sObj != null && sObj.isPixel == true),
				strumOffsets: parseVec2(sObj != null ? sObj.offsets : null, 0.0, 0.0),
				strumStaticPrefixes: [
					getPref(sData, 'leftStatic', 'arrowLEFT'),
					getPref(sData, 'downStatic', 'arrowDOWN'),
					getPref(sData, 'upStatic', 'arrowUP'),
					getPref(sData, 'rightStatic', 'arrowRIGHT')
				],
				strumPressPrefixes: [
					getPref(sData, 'leftPress', 'left press'),
					getPref(sData, 'downPress', 'down press'),
					getPref(sData, 'upPress', 'up press'),
					getPref(sData, 'rightPress', 'right press')
				],
				strumConfirmPrefixes: [
					getPref(sData, 'leftConfirm', 'left confirm'),
					getPref(sData, 'downConfirm', 'down confirm'),
					getPref(sData, 'upConfirm', 'up confirm'),
					getPref(sData, 'rightConfirm', 'right confirm')
				],
				holdAssetPath: holdPath,
				splashAssetPath: splashPath,
				splashDisabled: spDisabled,
				splashScale: spScale,
				splashAlpha: spAlpha,
				splashIsPixel: (spObj != null && spObj.isPixel == true),
				splashOffsets: spOffsets,
				splashPrefixes: spPrefixes,
				holdCovers: hasAnyHoldCover ? holdCovers : null,
				holdCoverDisabled: hcDisabled,
				holdCoverScale: hcScale,
				holdCoverOffsets: hcOffsets,
				holdCoverIsPixel: (hcObj != null && hcObj.isPixel == true),
				judgements: hasAnyJudgement ? jMap : null,
				comboNumbers: hasAnyComboNum ? comboNums : null
			};
			_noteStyleAssetsCache.set(styleId, builtStyle);
			return builtStyle;
		}
		catch (_:Dynamic) {}
		_noteStyleAssetsCache.set(styleId, null);
		#end
		return null;
	}

	public static function getActiveStickerEntries():Array<{key:String, diskPath:String}>
	{
		#if (MODS_ALLOWED && sys)
		if (!isActive()) return null;
		var roots:Array<String> = getActiveModRoots();
		if (roots == null || roots.length == 0) return null;

		var wantedPack:String = (activeStickerPack != null && activeStickerPack.trim().length > 0)
			? activeStickerPack.trim() : null;
		if (wantedPack == null && activeBoyfriendId != null && activeBoyfriendId.length > 0)
		{
			var pCfg = resolveCustomResultsConfig(activeBoyfriendId, null);
			if (pCfg != null && pCfg.stickerPack != null && pCfg.stickerPack.trim().length > 0)
				wantedPack = pCfg.stickerPack.trim();
		}

		function resolveStickerDiskPath(key:String):String
		{
			if (key == null || key.length == 0) return null;
			var hit:String = findInActiveMods('images/' + key + '.png');
			if (hit != null && FileSystem.exists(hit)) return hit;
			for (r in roots)
			{
				for (sub in ['', 'shared/', 'preload/'])
				{
					var cand:String = findFileInRootCI(r, sub + 'images/' + key + '.png');
					if (cand != null && FileSystem.exists(cand)) return cand;
				}
			}
			var sh:String = Paths.getSharedPath('images/' + key + '.png');
			if (Paths.anyExists(sh)) return sh;
			return null;
		}

		function parseStickerPackFile(pf:String):Array<{key:String, diskPath:String}>
		{
			if (pf == null || !FileSystem.exists(pf)) return null;
			try
			{
				var j:Dynamic = Json.parse(backend.CoolUtil.stripBom(File.getContent(pf)));
				if (j != null && j.stickers != null && Std.isOfType(j.stickers, Array))
				{
					var rawList:Array<Dynamic> = cast j.stickers;
					var valid:Array<{key:String, diskPath:String}> = [];
					var seen:Map<String, Bool> = new Map();
					for (item in rawList)
					{
						var key:String = stripLibraryPrefix(Std.string(item));
						if (key == null || key.length == 0 || seen.exists(key)) continue;
						var dp:String = resolveStickerDiskPath(key);
						if (dp != null)
						{
							seen.set(key, true);
							valid.push({key: key, diskPath: dp});
						}
					}
					if (valid.length > 0) return valid;
				}
			}
			catch (_:Dynamic) {}
			return null;
		}

		// honor exact song/player requested stickerPack first (e.g. skypico, skymixes, skyverse)
		if (wantedPack != null && wantedPack.length > 0)
		{
			var cleanPack:String = stripLibraryPrefix(wantedPack);
			if (cleanPack.toLowerCase().endsWith('.json'))
				cleanPack = cleanPack.substr(0, cleanPack.length - 5);
			for (root in roots)
			{
				for (sub in ['', 'shared/', 'preload/'])
				{
					var pf:String = findFileInRootCI(root, sub + 'data/stickerpacks/' + cleanPack + '.json');
					var parsed = parseStickerPackFile(pf);
					if (parsed != null && parsed.length > 0) return parsed;
				}
			}
		}

		// fallback: scan stickerpacks in active mod roots, preferring default non-angry packs
		var packFiles:Array<String> = [];
		for (root in roots)
		{
			for (sub in ['', 'shared/', 'preload/'])
			{
				var dir = root + sub + 'data/stickerpacks';
				if (FileSystem.exists(dir) && FileSystem.isDirectory(dir))
				{
					try
					{
						for (f in FileSystem.readDirectory(dir))
						{
							if (f.toLowerCase().endsWith('.json'))
								packFiles.push(dir + '/' + f);
						}
					}
					catch (_:Dynamic) {}
				}
			}
		}
		if (packFiles.length == 0) return null;

		packFiles.sort(function(a:String, b:String):Int {
			var al = a.toLowerCase();
			var bl = b.toLowerCase();
			var aScore = (al.contains('default') && !al.contains('angry')) ? 0 : (!al.contains('angry') ? 1 : 2);
			var bScore = (bl.contains('default') && !bl.contains('angry')) ? 0 : (!bl.contains('angry') ? 1 : 2);
			return aScore - bScore;
		});

		for (pf in packFiles)
		{
			var parsed = parseStickerPackFile(pf);
			if (parsed != null && parsed.length > 0) return parsed;
		}
		#end
		return null;
	}

	public static function getActiveStickerPaths():Array<String>
	{
		var entries = getActiveStickerEntries();
		if (entries == null || entries.length == 0) return null;
		return [for (e in entries) e.key];
	}

	public static function resolveCustomResultsConfig(charId:String, ?iconName:String):{playerId:String, modRoot:String, stickerPack:String, results:Dynamic}
	{
		#if (MODS_ALLOWED && sys)
		if (!isActive()) return null;
		var cid:String = (charId != null) ? charId.trim().toLowerCase() : '';
		var icn:String = (iconName != null) ? iconName.trim().toLowerCase() : '';
		if (cid.length == 0 && icn.length == 0) return null;

		var roots:Array<String> = getActiveModRoots();
		if (roots == null || roots.length == 0) return null;

		function hasResultsAnims(res:Dynamic):Bool
		{
			if (res == null) return false;
			for (rk in ['perfectGold', 'perfect', 'excellent', 'great', 'good', 'loss'])
			{
				var arr:Dynamic = Reflect.field(res, rk);
				if (arr != null && Std.isOfType(arr, Array) && (cast arr : Array<Dynamic>).length > 0)
					return true;
			}
			return false;
		}

		for (root in roots)
		{
			for (sub in ['', 'shared/', 'preload/'])
			{
				var dir = root + sub + 'data/players';
				if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) continue;
				try
				{
					for (f in FileSystem.readDirectory(dir))
					{
						if (f == null || !f.toLowerCase().endsWith('.json')) continue;
						var playerId:String = f.substr(0, f.length - 5).trim();
						var pf = dir + '/' + f;
						var j:Dynamic = null;
						try { j = Json.parse(backend.CoolUtil.stripBom(File.getContent(pf))); } catch (_:Dynamic) { continue; }
						if (j == null || !hasResultsAnims(j.results)) continue;

						var matched = false;
						if (j.ownedChars != null && Std.isOfType(j.ownedChars, Array))
						{
							for (oc in (cast j.ownedChars : Array<Dynamic>))
							{
								if (oc == null) continue;
								var ocl = Std.string(oc).trim().toLowerCase();
								if (ocl.length > 0 && ocl == cid)
								{
									matched = true;
									break;
								}
							}
						}
						if (!matched && (playerId.toLowerCase() == cid || (icn.length > 0 && playerId.toLowerCase() == icn)))
							matched = true;

						if (matched)
						{
							var sp:String = (j.stickerPack != null && Std.string(j.stickerPack).trim().length > 0)
								? Std.string(j.stickerPack).trim() : null;
							return {playerId: playerId, modRoot: root, stickerPack: sp, results: j.results};
						}
					}
				}
				catch (_:Dynamic) {}
			}
		}
		#end
		return null;
	}

	public static function findCustomResultsMusicPaths(trackId:String, ?modRoot:String):{introPath:String, loopPath:String}
	{
		var out = {introPath: null, loopPath: null};
		#if (MODS_ALLOWED && sys)
		if (trackId == null || trackId.trim().length == 0) return out;
		var clean = stripLibraryPrefix(trackId).trim();
		if (clean.toLowerCase().endsWith('.ogg')) clean = clean.substr(0, clean.length - 4);
		var roots:Array<String> = [];
		if (modRoot != null && modRoot.length > 0) roots.push(modRoot);
		for (r in getActiveModRoots()) if (!roots.contains(r)) roots.push(r);

		for (root in roots)
		{
			for (sub in ['', 'shared/', 'preload/'])
			{
				if (out.introPath == null)
				{
					var ip = findFileInRootCI(root, sub + 'music/' + clean + '/' + clean + '-intro.ogg');
					if (ip == null) ip = findFileInRootCI(root, sub + 'music/' + clean + '-intro.ogg');
					if (ip != null && FileSystem.exists(ip)) out.introPath = ip;
				}
				if (out.loopPath == null)
				{
					var lp = findFileInRootCI(root, sub + 'music/' + clean + '/' + clean + '.ogg');
					if (lp == null) lp = findFileInRootCI(root, sub + 'music/' + clean + '.ogg');
					if (lp != null && FileSystem.exists(lp)) out.loopPath = lp;
				}
			}
			if (out.loopPath != null) break;
		}
		#end
		return out;
	}

	public static function setZIndex(obj:flixel.FlxBasic, z:Int)
	{
		if (obj == null) return;
		vsliceZIndexMap.set(obj, z);
		var ps = states.PlayState.instance;
		if (ps != null && ps.members != null && ps.members.indexOf(obj) >= 0)
		{
			var slots:Array<Int> = [];
			var items:Array<flixel.FlxBasic> = [];
			for (i in 0...ps.members.length)
			{
				var m = ps.members[i];
				if (m != null && vsliceZIndexMap.exists(m))
				{
					slots.push(i);
					items.push(m);
				}
			}
			if (items.length > 1)
			{
				items.sort(function(a:flixel.FlxBasic, b:flixel.FlxBasic):Int {
					return vsliceZIndexMap.get(a) - vsliceZIndexMap.get(b);
				});
				for (k in 0...slots.length)
					ps.members[slots[k]] = items[k];
			}
		}
	}

	public static function hasVSliceLevels(folder:String):Bool
	{
		#if (MODS_ALLOWED && sys)
		if (folder == null || folder.length == 0) return false;
		var base:String = Paths.mods(folder + '/');
		for (sub in ['', 'shared/', 'preload/'])
		{
			for (lvlRel in ['data/levels/', 'ui/story-mode/levels/'])
			{
				var levelsDir = base + sub + lvlRel;
				if (FileSystem.exists(levelsDir) && FileSystem.isDirectory(levelsDir))
				{
					for (f in FileSystem.readDirectory(levelsDir))
						if (f.toLowerCase().endsWith('.json') && !FileSystem.isDirectory(levelsDir + f))
							return true;
				}
			}
		}
		#end
		return false;
	}

	public static function hasPsychWeeks(folder:String):Bool
	{
		#if (MODS_ALLOWED && sys)
		if (folder == null || folder.length == 0) return false;
		var weeksDir:String = Paths.mods(folder + '/weeks/');
		if (FileSystem.exists(weeksDir) && FileSystem.isDirectory(weeksDir))
		{
			for (f in FileSystem.readDirectory(weeksDir))
				if (f.toLowerCase().endsWith('.json') && !FileSystem.isDirectory(weeksDir + f))
					return true;
		}
		#end
		return false;
	}

	public static function isVSliceOnlyMod(folder:String):Bool
	{
		#if (MODS_ALLOWED && sys)
		if (folder == null || folder.length == 0) return false;
		var base:String = Paths.mods(folder + '/');
		if (FileSystem.exists(base + 'pack.json')) return false;
		if (hasPsychWeeks(folder)) return false;
		return FileSystem.exists(base + '_polymod_meta.json') || hasVSliceLevels(folder);
		#else
		return false;
		#end
	}

	public static function getVSliceModTitle(folder:String):String
	{
		var pack = getPolymodPack(folder);
		return (pack != null && pack.name != null) ? Std.string(pack.name) : folder;
	}

	public static function getVSliceModIconPath(folder:String):String
	{
		#if (MODS_ALLOWED && sys)
		if (folder == null || folder.length == 0) return null;
		var p:String = Paths.mods(folder + '/_polymod_icon.png');
		return FileSystem.exists(p) ? p : null;
		#else
		return null;
		#end
	}

	public static function markScriptStageObject(obj:flixel.FlxBasic)
	{
		if (obj != null) vsliceScriptStageObjs.set(obj, true);
	}

	public static function applyStageZOrder(ps:states.PlayState)
	{
		if (!isActive() || ps == null || ps.members == null || ps.members.length == 0) return;

		var zMap:Map<flixel.FlxBasic, Int> = new Map();
		var hasAnyZ = false;
		var zCfg = activeStageZIndices.get(states.PlayState.curStage);
		if (zCfg == null)
		{
			var rawSt:String = getActiveRawStageId(states.PlayState.curStage);
			if (rawSt != null) zCfg = activeStageZIndices.get(rawSt);
		}
		var gfZ:Int = zCfg != null ? zCfg.gf : 100;
		if (ps.gfGroup != null && ps.gf != null && vsliceZIndexMap.exists(ps.gf)) gfZ = vsliceZIndexMap.get(ps.gf);
		if (ps.gfGroup != null) zMap.set(ps.gfGroup, gfZ);
		if (ps._autoABot != null) zMap.set(ps._autoABot, vsliceZIndexMap.exists(ps._autoABot) ? vsliceZIndexMap.get(ps._autoABot) : (gfZ - 10));
		if (ps.dadGroup != null) zMap.set(ps.dadGroup, zCfg != null ? zCfg.dad : 200);
		if (ps.boyfriendGroup != null) zMap.set(ps.boyfriendGroup, zCfg != null ? zCfg.bf : 300);
		if (ps.dadGroup != null && ps.dad != null && vsliceZIndexMap.exists(ps.dad)) zMap.set(ps.dadGroup, vsliceZIndexMap.get(ps.dad));
		if (ps.boyfriendGroup != null && ps.boyfriend != null && vsliceZIndexMap.exists(ps.boyfriend)) zMap.set(ps.boyfriendGroup, vsliceZIndexMap.get(ps.boyfriend));

		for (obj => z in vsliceZIndexMap)
		{
			if (obj != null)
			{
				zMap.set(obj, z);
				hasAnyZ = true;
			}
		}
		if (!hasAnyZ && zCfg == null && !vsliceScriptStageObjs.keys().hasNext()) return;

		var hudLimit:Int = ps.members.length;
		for (hudObj in [ps.uiGroup, ps.comboGroup, ps.noteGroup])
		{
			if (hudObj != null)
			{
				var idx:Int = ps.members.indexOf(hudObj);
				if (idx >= 0 && idx < hudLimit) hudLimit = idx;
			}
		}
		if (hudLimit <= 1) return;

		var iconP1Z:Int = (ps.iconP1 != null && vsliceZIndexMap.exists(ps.iconP1)) ? vsliceZIndexMap.get(ps.iconP1) : 850;
		var iconP2Z:Int = (ps.iconP2 != null && vsliceZIndexMap.exists(ps.iconP2)) ? vsliceZIndexMap.get(ps.iconP2) : 850;
		var midHudUpperZ:Int = (iconP1Z > iconP2Z) ? iconP1Z : iconP2Z;

		var stageSlice:Array<{obj:flixel.FlxBasic, z:Int, orig:Int}> = [];
		var preHudZObjs:Array<{obj:flixel.FlxBasic, z:Int, orig:Int}> = [];
		var preHudOther:Array<flixel.FlxBasic> = [];
		var lowHudObjs:Array<{obj:flixel.FlxBasic, z:Int, orig:Int}> = [];
		var midHudObjs:Array<{obj:flixel.FlxSprite, z:Int, orig:Int}> = [];
		var tailObjs:Array<flixel.FlxBasic> = [];
		var highHudZObjs:Array<{obj:flixel.FlxBasic, z:Int, orig:Int}> = [];
		var overlayTailObjs:Array<flixel.FlxBasic> = [];

		function isObjOrGroupOnHud(obj:flixel.FlxBasic, depth:Int = 0):Bool
		{
			if (obj == null || depth > 4) return false;
			if (obj.cameras != null && (obj.cameras.contains(ps.camHUD) || obj.cameras.contains(ps.camOther)
				|| (ps.camCutscene != null && obj.cameras.contains(ps.camCutscene))
				|| (ps.camCutouts != null && obj.cameras.contains(ps.camCutouts))))
				return true;
			if (obj != ps.uiGroup && obj != ps.comboGroup && obj != ps.noteGroup && Std.isOfType(obj, flixel.group.FlxGroup.FlxTypedGroup))
			{
				var grp:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast obj;
				if (grp.members != null)
				{
					for (ch in grp.members)
						if (ch != null && Std.isOfType(ch, flixel.FlxBasic) && isObjOrGroupOnHud(cast ch, depth + 1))
							return true;
				}
			}
			return false;
		}

		function getObjMaxHudZ(obj:flixel.FlxBasic, depth:Int = 0):Null<Int>
		{
			if (obj == null || depth > 4) return null;
			var best:Null<Int> = vsliceZIndexMap.exists(obj) ? vsliceZIndexMap.get(obj) : null;
			if (obj != ps.uiGroup && obj != ps.comboGroup && obj != ps.noteGroup && Std.isOfType(obj, flixel.group.FlxGroup.FlxTypedGroup))
			{
				var grp:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast obj;
				if (grp.members != null)
				{
					for (ch in grp.members)
					{
						if (ch != null && Std.isOfType(ch, flixel.FlxBasic))
						{
							var cz:Null<Int> = getObjMaxHudZ(cast ch, depth + 1);
							if (cz != null && (best == null || cz > best)) best = cz;
						}
					}
				}
			}
			return best;
		}

		var edgeMirrorsObj:flixel.FlxBasic = @:privateAccess ps.edgeMirrorGroup;
		var touchHitboxObj:flixel.FlxBasic = @:privateAccess ps.touchHitbox;
		var touchAuxObj:flixel.FlxBasic = @:privateAccess ps.touchAuxButtons;

		for (i in 0...ps.members.length)
		{
			var m:flixel.FlxBasic = ps.members[i];
			if (m == null) continue;
			var isHudGroup = (m == ps.uiGroup || m == ps.comboGroup || m == ps.noteGroup);
			var isOverlayTail = (m == edgeMirrorsObj || m == touchHitboxObj || m == touchAuxObj);
			var onHudOrOther:Bool = isObjOrGroupOnHud(m);

			if (isOverlayTail)
			{
				overlayTailObjs.push(m);
				continue;
			}

			if (i < hudLimit)
			{
				var highZ:Null<Int> = (!isHudGroup && onHudOrOther) ? getObjMaxHudZ(m) : null;
				if (!isHudGroup && ps.uiGroup != null && Std.isOfType(m, flixel.FlxSprite)
					&& m.cameras != null && m.cameras.contains(ps.camHUD)
					&& vsliceZIndexMap.exists(m) && vsliceZIndexMap.get(m) >= 800 && vsliceZIndexMap.get(m) < midHudUpperZ)
				{
					midHudObjs.push({obj: cast m, z: vsliceZIndexMap.get(m), orig: i});
				}
				else if (!isHudGroup && m.cameras != null && m.cameras.contains(ps.camHUD)
					&& vsliceZIndexMap.exists(m) && vsliceZIndexMap.get(m) < 800)
				{
					preHudZObjs.push({obj: m, z: vsliceZIndexMap.get(m), orig: i});
				}
				else if (highZ != null && highZ >= midHudUpperZ)
				{
					highHudZObjs.push({obj: m, z: highZ, orig: i});
				}
				else if (onHudOrOther || isHudGroup)
				{
					preHudOther.push(m);
				}
				else
				{
					var z:Int = zMap.exists(m) ? zMap.get(m) : 0;
					stageSlice.push({obj: m, z: z, orig: i});
				}
			}
			else
			{
				var highZ:Null<Int> = (!isHudGroup && onHudOrOther) ? getObjMaxHudZ(m) : null;
				var isTrackedStageObj = !onHudOrOther && !isHudGroup && (
					vsliceZIndexMap.exists(m)
					|| vsliceScriptStageObjs.exists(m)
					|| Std.isOfType(m, VSliceSprite)
					|| Std.isOfType(m, VSliceABotVis)
				);
				if (isTrackedStageObj)
				{
					var z:Int = zMap.exists(m) ? zMap.get(m) : 0;
					stageSlice.push({obj: m, z: z, orig: i});
				}
				else if (!isHudGroup && m.cameras != null && m.cameras.contains(ps.camHUD)
					&& vsliceZIndexMap.exists(m) && vsliceZIndexMap.get(m) < 800)
				{
					lowHudObjs.push({obj: m, z: vsliceZIndexMap.get(m), orig: i});
				}
				else if (!isHudGroup && ps.uiGroup != null && Std.isOfType(m, flixel.FlxSprite)
					&& m.cameras != null && m.cameras.contains(ps.camHUD)
					&& vsliceZIndexMap.exists(m) && vsliceZIndexMap.get(m) >= 800 && vsliceZIndexMap.get(m) < midHudUpperZ)
				{
					// Official V-Slice: healthBar=800, overlays=801..iconZ-1, icons=850 (or custom icon zIndex)
					midHudObjs.push({obj: cast m, z: vsliceZIndexMap.get(m), orig: i});
				}
				else if (highZ != null && highZ >= midHudUpperZ)
				{
					highHudZObjs.push({obj: m, z: highZ, orig: i});
				}
				else
				{
					tailObjs.push(m);
				}
			}
		}

		if (ps.uiGroup != null && ps.uiGroup.members != null)
		{
			var uiToRelocate:Array<flixel.FlxSprite> = [];
			for (uiIdx in 0...ps.uiGroup.members.length)
			{
				var um:flixel.FlxBasic = ps.uiGroup.members[uiIdx];
				if (um == null || um == ps.healthBar || um == ps.iconP1 || um == ps.iconP2
					|| um == ps.timeBar || um == @:privateAccess ps.timeTxt || um == ps.scoreTxt)
					continue;
				if (Std.isOfType(um, flixel.FlxSprite) && vsliceZIndexMap.exists(um))
				{
					var uz:Int = vsliceZIndexMap.get(um);
					if (uz >= 800 && uz < midHudUpperZ)
					{
						var uSpr:flixel.FlxSprite = cast um;
						midHudObjs.push({obj: uSpr, z: uz, orig: ps.members.length + uiIdx});
						uiToRelocate.push(uSpr);
					}
				}
			}
			for (uSpr in uiToRelocate)
				ps.uiGroup.remove(uSpr, true);
		}

		stageSlice.sort(function(a, b):Int {
			if (a.z != b.z) return a.z - b.z;
			return a.orig - b.orig;
		});
		preHudZObjs.sort(function(a, b):Int {
			if (a.z != b.z) return a.z - b.z;
			return a.orig - b.orig;
		});
		lowHudObjs.sort(function(a, b):Int {
			if (a.z != b.z) return a.z - b.z;
			return a.orig - b.orig;
		});
		midHudObjs.sort(function(a, b):Int {
			if (a.z != b.z) return a.z - b.z;
			return a.orig - b.orig;
		});
		highHudZObjs.sort(function(a, b):Int {
			if (a.z != b.z) return a.z - b.z;
			return a.orig - b.orig;
		});

		ps.members.resize(0);
		for (entry in stageSlice) ps.members.push(entry.obj);
		for (entry in preHudZObjs) ps.members.push(entry.obj);
		for (m in preHudOther) ps.members.push(m);
		for (entry in lowHudObjs) ps.members.push(entry.obj);
		for (m in tailObjs) ps.members.push(m);
		for (entry in highHudZObjs) ps.members.push(entry.obj);
		for (m in overlayTailObjs) ps.members.push(m);

		if (midHudObjs.length > 0 && ps.uiGroup != null && ps.uiGroup.members != null)
		{
			for (entry in midHudObjs)
			{
				if (entry.obj == null || ps.uiGroup.members.contains(entry.obj)) continue;
				var frontOfIcons:Int = ps.uiGroup.members.length;
				if (ps.iconP1 != null && iconP1Z >= entry.z)
				{
					var i1 = ps.uiGroup.members.indexOf(ps.iconP1);
					if (i1 >= 0 && i1 < frontOfIcons) frontOfIcons = i1;
				}
				if (ps.iconP2 != null && iconP2Z >= entry.z)
				{
					var i2 = ps.uiGroup.members.indexOf(ps.iconP2);
					if (i2 >= 0 && i2 < frontOfIcons) frontOfIcons = i2;
				}
				var hbIdx:Int = (ps.healthBar != null) ? ps.uiGroup.members.indexOf(ps.healthBar) : -1;
				var insertIdx:Int = frontOfIcons;
				if (entry.z < 801)
				{
					if (hbIdx >= 0 && hbIdx < insertIdx)
						insertIdx = hbIdx;
				}
				else if (hbIdx >= 0 && insertIdx <= hbIdx)
				{
					insertIdx = hbIdx + 1;
				}
				ps.uiGroup.insert(insertIdx, entry.obj);
			}
		}
	}

	public static function clearRuntimeHandlers()
	{
		VSliceConductorProxy.beatHit.removeAll();
		VSliceConductorProxy.stepHit.removeAll();
		VSliceConductorProxy.measureHit.removeAll();
		VSliceSequence.cancelAll();
		VSliceFlxTweenUtil.clearAll();
		VSliceModStore.clear();
		vsliceZIndexMap.clear();
		vsliceScriptStageObjs.clear();
		vsliceOtherChars = [];
		activeStageChars.clear();
		activeStageZIndices.clear();
		activeStagePropZIndices.clear();
		activeStageDancingProps.clear();
		activeChartEvents = [];
		_rawCharDataCache.clear();
		_virtualScriptCode.clear();
		_customClassCache.clear();
		_subtitlesOwner = null;
		_subtitlesProxy = null;
		_stageProxy = null;
		if (_conductorProxy != null)
			_conductorProxy.reset();
	}

	public static function stripLibraryPrefix(path:String):String
	{
		if (path == null) return null;
		var idx:Int = path.indexOf(':');
		if (idx > 1)
		{
			var prefix = path.substr(0, idx);
			if (!prefix.contains('/') && !prefix.contains('\\'))
				return path.substr(idx + 1);
		}
		return path;
	}

	public static function clearActiveSongContext()
	{
		activePlayerVocals = null;
		activeOpponentVocals = null;
		activeBoyfriendId = null;
		activeOpponentId = null;
		activeHideBoyfriend = false;
		activeHideOpponent = false;
		activeHideGirlfriend = false;
		activeNoteStyle = null;
		activeStickerPack = null;
		substates.PauseSubState.musicSuffix = null;
		substates.PauseSubState.MUSIC_FINAL_VOLUME = 0.75;
		VSliceScriptRegistry.resetTriedRootModules();
		_cachedNoteStyleId = null;
		_cachedNoteStyleAssets = null;
		_noteStyleAssetsCache.clear();
		_noteKindMetaCache = null;
		_noteKindCacheKey = '';
		activeSongSlug = null;
		activeSongVariation = 'default';
		activeSongMeta = null;
		activeRawStageId = null;
		activeChartEvents = [];
		activeStageChars.clear();
		activeStageZIndices.clear();
		activeStagePropZIndices.clear();
		_subtitlesProxy = null;
		_subtitlesOwner = null;
		if (_stageCharsMap != null) _stageCharsMap.clear();
		_stageCharsMap = null;
		VSliceStageCharactersMap.clearLockedReplacements();
	}

	public static function restoreSongContextIfMissing(songName:String, ?diff:String = 'normal'):Bool
	{
		#if (MODS_ALLOWED && sys)
		if (!isActive()) return false;
		if (activeSongSlug != null && activeSongSlug.length > 0 && activeSongMeta != null && activeNoteStyle != null)
			return true;
		var folderSlug:String = null;
		if (activeSongSlug != null && activeSongSlug.length > 0)
			folderSlug = activeSongSlug;
		if (folderSlug == null && songName != null && songName.trim().length > 0)
			folderSlug = resolveSongSlug(songName);
		if (folderSlug == null && Song.loadedSongName != null && Song.loadedSongName.trim().length > 0)
			folderSlug = resolveSongSlug(Song.loadedSongName);
		if (folderSlug == null || folderSlug.length == 0) return false;

		var diffKey:String = (diff != null) ? Paths.formatToSongPath(diff) : 'normal';
		var varKey:String = (diffKey == 'erect' || diffKey == 'nightmare') ? 'erect'
			: ((diffKey != '' && diffKey != 'easy' && diffKey != 'normal' && diffKey != 'hard') ? diffKey : '');
		var vtLow:String = (activeVoiceTrack != null) ? activeVoiceTrack.trim().toLowerCase() : '';
		if (vtLow == 'default') vtLow = '';

		var metaPath:String = null;
		if (varKey.length > 0) metaPath = findSongInActiveMods('$folderSlug/$folderSlug-metadata-$varKey.json');
		if (metaPath == null && vtLow.length > 0) metaPath = findSongInActiveMods('$folderSlug/$folderSlug-metadata-$vtLow.json');
		if (metaPath == null) metaPath = findSongInActiveMods('$folderSlug/$folderSlug-metadata.json');
		if (metaPath == null) return false;

		try
		{
			var metaJson:Dynamic = Json.parse(File.getContent(metaPath));
			if (metaJson == null) return false;
			var pd:Dynamic = metaJson.playData != null ? metaJson.playData : {};
			var hasCharsObj:Bool = (pd.characters != null);
			var chars:Dynamic = hasCharsObj ? pd.characters : {};
			inline function isMissingChar(raw:Dynamic):Bool
			{
				if (raw == null) return true;
				var s:String = Std.string(raw).trim();
				return s.length == 0 || s == 'null';
			}
			var p1Raw:Dynamic = Reflect.field(chars, 'player');
			var p2Raw:Dynamic = Reflect.field(chars, 'opponent');
			var gfRaw:Dynamic = Reflect.field(chars, 'girlfriend');
			var hideBf = hasCharsObj && isMissingChar(p1Raw);
			var hideDad = hasCharsObj && isMissingChar(p2Raw);
			var hideGf = hasCharsObj && isMissingChar(gfRaw);
			var p1:String = !hideBf ? Std.string(p1Raw).trim() : 'bf';
			var p2:String = !hideDad ? Std.string(p2Raw).trim() : 'dad';

			activeSongSlug = folderSlug;
			activeSongVariation = (varKey.length > 0) ? varKey : ((vtLow.length > 0) ? vtLow : 'default');
			activeSongMeta = metaJson;
			activeBoyfriendId = p1;
			activeOpponentId = p2;
			activeHideBoyfriend = hideBf;
			activeHideOpponent = hideDad;
			activeHideGirlfriend = hideGf;
			activeNoteStyle = pd.noteStyle != null ? Std.string(pd.noteStyle) : null;
			activeStickerPack = (pd.stickerPack != null && Std.string(pd.stickerPack).trim().length > 0)
				? Std.string(pd.stickerPack).trim() : null;
			activePlayerVocals = (chars.playerVocals != null && Std.isOfType(chars.playerVocals, Array) && chars.playerVocals.length > 0)
				? Std.string(chars.playerVocals[0]) : p1;
			activeOpponentVocals = (chars.opponentVocals != null && Std.isOfType(chars.opponentVocals, Array) && chars.opponentVocals.length > 0)
				? Std.string(chars.opponentVocals[0]) : p2;
			if (pd.stage != null) activeRawStageId = Std.string(pd.stage);
			_cachedNoteStyleId = null;
			_cachedNoteStyleAssets = null;
			return true;
		}
		catch (_:Dynamic) {}
		#end
		return false;
	}

	static var _stageCharsMap:VSliceStageCharactersMap = null;
	public static function getStageCharactersMap():VSliceStageCharactersMap
	{
		if (_stageCharsMap == null) _stageCharsMap = new VSliceStageCharactersMap();
		return _stageCharsMap;
	}

	public static function getActiveSongDifficultiesProxy():Dynamic
	{
		var charInfo = {
			player: activeHideBoyfriend ? '' : ((activeBoyfriendId != null && activeBoyfriendId.length > 0) ? activeBoyfriendId : (states.PlayState.SONG != null ? states.PlayState.SONG.player1 : 'bf')),
			girlfriend: activeHideGirlfriend ? '' : (states.PlayState.SONG != null ? states.PlayState.SONG.gfVersion : 'gf'),
			opponent: activeHideOpponent ? '' : ((activeOpponentId != null && activeOpponentId.length > 0) ? activeOpponentId : (states.PlayState.SONG != null ? states.PlayState.SONG.player2 : 'dad'))
		};
		var diffEntry = { characters: charInfo };
		var innerMap = { get: function(?k:String):Dynamic return diffEntry };
		return { get: function(?k:String):Dynamic return innerMap };
	}

	public static function getActiveSongId(fallbackSong:String):String
	{
		if (activeSongSlug != null && activeSongSlug.length > 0)
			return activeSongSlug;
		return resolveSongSlug(fallbackSong);
	}

	public static function getActiveRawStageId(curStage:String):String
	{
		if (activeRawStageId != null && activeRawStageId.length > 0)
			return activeRawStageId;
		return curStage != null ? curStage : 'stage';
	}

	static function normalizeAlnumKey(s:String):String
	{
		if (s == null) return '';
		var reg:EReg = ~/[^a-z0-9]+/gi;
		var out = reg.replace(s.toLowerCase(), '-');
		while (out.startsWith('-')) out = out.substr(1);
		while (out.endsWith('-')) out = out.substr(0, out.length - 1);
		return out;
	}

	public static function registerSongAlias(displayName:String, slug:String)
	{
		if (slug == null || slug.trim().length == 0) return;
		var rawSlug = slug.trim();
		var cleanSlug = Paths.formatToSongPath(rawSlug);
		var alnumSlug:String = normalizeAlnumKey(rawSlug);
		songDisplayToSlug.set(rawSlug.toLowerCase(), rawSlug);
		songDisplayToSlug.set(cleanSlug, rawSlug);
		if (alnumSlug.length > 0) songDisplayToSlug.set(alnumSlug, rawSlug);
		if (displayName != null && displayName.trim().length > 0)
		{
			songDisplayToSlug.set(displayName.toLowerCase().trim(), rawSlug);
			songDisplayToSlug.set(Paths.formatToSongPath(displayName), rawSlug);
			var alnum:String = normalizeAlnumKey(displayName);
			if (alnum.length > 0) songDisplayToSlug.set(alnum, rawSlug);
		}
	}

	public static function exportSongDisplayMap():Dynamic
	{
		var obj:Dynamic = {};
		for (k => v in songDisplayToSlug)
			Reflect.setField(obj, k, v);
		return obj;
	}

	public static function importSongDisplayMap(obj:Dynamic)
	{
		if (obj == null) return;
		for (k in Reflect.fields(obj))
		{
			var v:Dynamic = Reflect.field(obj, k);
			if (v != null)
				songDisplayToSlug.set(k, Std.string(v));
		}
	}

	static function ensureSongAliasesScanned()
	{
		if (scannedSongAliases) return;
		scannedSongAliases = true;
		#if (MODS_ALLOWED && sys)
		var modDirs:Array<String> = getActiveModRoots();
		if (!Mods.onlineStrictCacheOnly)
		{
			for (mod in Mods.parseList().enabled)
			{
				var mr = Paths.mods(mod + '/');
				if (!modDirs.contains(mr)) modDirs.push(mr);
			}
		}

		for (base in modDirs)
		{
			for (prefix in ['', 'shared/', 'preload/'])
			{
				for (sRoot in ['data/songs/', 'gameplay/songs/'])
				{
				var songsRoot = base + prefix + sRoot;
				if (!FileSystem.exists(songsRoot) || !FileSystem.isDirectory(songsRoot))
					continue;
				for (songDir in FileSystem.readDirectory(songsRoot))
				{
					var dirPath:String = songsRoot + songDir;
					if (!FileSystem.isDirectory(dirPath)) continue;
					registerSongAlias(songDir, songDir);
					for (f in FileSystem.readDirectory(dirPath))
					{
						var fl:String = f.toLowerCase();
						if (fl.endsWith('.json') && fl.contains('metadata'))
						{
							try
							{
								var meta:Dynamic = Json.parse(File.getContent(dirPath + '/' + f));
								if (meta != null && meta.songName != null)
									registerSongAlias(Std.string(meta.songName), songDir);
							}
							catch (_:Dynamic) {}
						}
					}
				}
				}
			}
		}
		#end
	}

	public static function resolveSongSlug(songOrDisplay:String):String
	{
		if (songOrDisplay == null || songOrDisplay.trim().length == 0) return null;
		var low = songOrDisplay.toLowerCase().trim();
		#if (MODS_ALLOWED && sys)
		var hasDynCache:Bool = (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0);
		var curModKey:String = (Mods.currentModDirectory != null) ? Mods.currentModDirectory : '';
		var slugMemoKey:String = hasDynCache ? null : '$curModKey::$low';
		if (slugMemoKey != null && _resolvedSlugCache.exists(slugMemoKey))
		{
			var hitMemo:String = _resolvedSlugCache.get(slugMemoKey);
			return hitMemo.length > 0 ? hitMemo : null;
		}
		#end
		var fmt = Paths.formatToSongPath(songOrDisplay);
		var alnum:String = normalizeAlnumKey(songOrDisplay);

		for (k in [low, fmt, alnum])
		{
			if (k != null && k.length > 0 && songDisplayToSlug.exists(k))
			{
				var foundPre:String = songDisplayToSlug.get(k);
				#if (MODS_ALLOWED && sys)
				if (slugMemoKey != null) _resolvedSlugCache.set(slugMemoKey, foundPre != null ? foundPre : '');
				#end
				return foundPre;
			}
		}

		#if (MODS_ALLOWED && sys)
		if (!hasDynCache && curModKey.length > 0 && Mods.getGlobalMods().length == 0
			&& !hasVSliceLevels(curModKey) && !isVSliceOnlyMod(curModKey) && !isVSliceDiskDir(Paths.mods(curModKey)))
		{
			if (slugMemoKey != null) _resolvedSlugCache.set(slugMemoKey, '');
			return null;
		}
		#end

		ensureSongAliasesScanned();
		for (k in [low, fmt, alnum])
		{
			if (k != null && k.length > 0 && songDisplayToSlug.exists(k))
			{
				var foundScan:String = songDisplayToSlug.get(k);
				#if (MODS_ALLOWED && sys)
				if (slugMemoKey != null) _resolvedSlugCache.set(slugMemoKey, foundScan != null ? foundScan : '');
				#end
				return foundScan;
			}
		}

		// direct check if slug folder exists in active mods
		var fmtHit:Bool = (findSongInActiveMods('$fmt/$fmt-chart.json') != null);
		if (fmtHit || findSongInActiveMods('$low/$low-chart.json') != null)
		{
			var directRes:String = fmtHit ? fmt : low;
			#if (MODS_ALLOWED && sys)
			if (slugMemoKey != null) _resolvedSlugCache.set(slugMemoKey, directRes);
			#end
			return directRes;
		}

		#if (MODS_ALLOWED && sys)
		if (slugMemoKey != null) _resolvedSlugCache.set(slugMemoKey, '');
		#end
		return null;
	}

	public static function applyABotPartnerShader(
		ownerShader:Dynamic,
		bodySprites:Array<flixel.FlxSprite>,
		?vizSprites:Array<flixel.FlxSprite>,
		?isTankErectNene:Bool = false
	)
	{
		var resolvedBodyShader:Dynamic = ownerShader;
		var resolvedVizShader:Dynamic = ownerShader;
		if (ownerShader != null && Std.isOfType(ownerShader, VSliceDropShadowShader))
		{
			var ds:VSliceDropShadowShader = cast ownerShader;
			if (isTankErectNene)
			{
				resolvedBodyShader = new shaders.AdjustColorShader(-10, -30, -25, -30);
				resolvedVizShader = new shaders.AdjustColorShader(-30, -10, -12, 0);
			}
			else
			{
				resolvedBodyShader = new shaders.AdjustColorShader(ds.baseHue, ds.baseSaturation, ds.baseBrightness, ds.baseContrast);
				resolvedVizShader = resolvedBodyShader;
			}
		}
		if (bodySprites != null)
		{
			for (spr in bodySprites)
				if (spr != null) spr.shader = resolvedBodyShader;
		}
		if (vizSprites != null)
		{
			for (spr in vizSprites)
				if (spr != null) spr.shader = resolvedVizShader;
		}
	}

	public static function getStageCharProps(stageName:String, role:String):{
		pos:Array<Float>,
		cam:Array<Float>,
		scale:Float,
		alpha:Float,
		angle:Float,
		scroll:Array<Float>
	}
	{
		if (stageName == null || !activeStageChars.exists(stageName)) return null;
		var data = activeStageChars.get(stageName);
		return switch (role)
		{
			case 'bf', 'boyfriend': {pos: data.bfPos, cam: data.bfCam, scale: data.bfScale, alpha: data.bfAlpha, angle: data.bfAngle, scroll: data.bfScroll};
			case 'dad', 'opponent': {pos: data.dadPos, cam: data.dadCam, scale: data.dadScale, alpha: data.dadAlpha, angle: data.dadAngle, scroll: data.dadScroll};
			case 'gf', 'girlfriend': {pos: data.gfPos, cam: data.gfCam, scale: data.gfScale, alpha: data.gfAlpha, angle: data.gfAngle, scroll: data.gfScroll};
			default: null;
		};
	}

	public static function getStageCharCameraOffset(stageName:String, role:String):Array<Float>
	{
		var props = getStageCharProps(stageName, role);
		if (props != null && props.cam != null && props.cam.length >= 2)
			return [props.cam[0], props.cam[1]];
		// official funkin StageData defaults when no custom stage JSON overrides cameraOffsets
		return switch (role)
		{
			case 'bf', 'boyfriend': [-100.0, -100.0];
			case 'dad', 'opponent': [100.0, -100.0];
			default: [0.0, 0.0];
		};
	}

	public static function getStageCharFeet(stageName:String, role:String):{pos:Array<Float>, cam:Array<Float>}
	{
		var props = getStageCharProps(stageName, role);
		if (props == null) return null;
		return {pos: props.pos, cam: props.cam};
	}

	public static function getBuiltinVSliceStageChar(stageName:String, role:String):{pos:Array<Float>, scale:Float}
	{
		if (stageName == null) return null;
		var key:String = mapVSliceStage(stageName);
		var normRole:String = switch (role)
		{
			case 'bf', 'boyfriend': 'bf';
			case 'gf', 'girlfriend': 'gf';
			default: 'dad';
		};
		return switch (key)
		{
			case 'stage':
				switch (normRole) {
					case 'bf': {pos: [989.5, 885.0], scale: 1.0};
					case 'gf': {pos: [751.5, 787.0], scale: 1.0};
					default: {pos: [335.0, 885.0], scale: 1.0};
				};
			case 'stageErect':
				switch (normRole) {
					case 'bf': {pos: [977.5, 905.0], scale: 1.0};
					case 'gf': {pos: [501.5, 815.0], scale: 1.0};
					default: {pos: [40.0, 885.0], scale: 1.0};
				};
			case 'spooky':
				switch (normRole) {
					case 'bf': {pos: [989.5, 885.0], scale: 1.0};
					case 'gf': {pos: [751.5, 787.0], scale: 1.0};
					default: {pos: [382.0, 865.0], scale: 1.0};
				};
			case 'spookyErect':
				switch (normRole) {
					case 'bf': {pos: [1250.0, 885.0], scale: 1.0};
					case 'gf': {pos: [821.5, 800.0], scale: 1.0};
					default: {pos: [382.0, 865.0], scale: 1.0};
				};
			case 'philly', 'phillyErect':
				switch (normRole) {
					case 'bf': {pos: [1020.5, 885.0], scale: 1.0};
					case 'gf': {pos: [751.5, 787.0], scale: 1.0};
					default: {pos: [468.0, 885.0], scale: 1.0};
				};
			case 'limo', 'limoErect':
				switch (normRole) {
					case 'bf': {pos: [1217.5, 592.0], scale: 1.0};
					case 'gf': {pos: [787.0, 779.0], scale: 1.0};
					default: {pos: [329.5, 913.0], scale: 1.0};
				};
			case 'mall', 'mallErect':
				switch (normRole) {
					case 'bf': {pos: [1177.5, 871.0], scale: 1.0};
					case 'gf': {pos: [808.5, 854.0], scale: 1.0};
					default: {pos: [42.0, 882.0], scale: 1.0};
				};
			case 'mallEvil':
				switch (normRole) {
					case 'bf': {pos: [1297.5, 871.0], scale: 1.0};
					case 'gf': {pos: [808.5, 854.0], scale: 1.0};
					default: {pos: [290.5, 869.0], scale: 1.0};
				};
			case 'school':
				switch (normRole) {
					case 'bf': {pos: [1168.0, 900.0], scale: 1.0};
					case 'gf': {pos: [724.0, 823.0], scale: 1.0};
					default: {pos: [306.0, 960.0], scale: 1.0};
				};
			case 'schoolErect':
				switch (normRole) {
					case 'bf': {pos: [1168.0, 900.0], scale: 1.0};
					case 'gf': {pos: [724.0, 763.0], scale: 1.0};
					default: {pos: [306.0, 960.0], scale: 1.0};
				};
			case 'schoolEvil', 'schoolEvilErect':
				switch (normRole) {
					case 'bf': {pos: [1168.0, 900.0], scale: 1.0};
					case 'gf': {pos: [724.0, 823.0], scale: 1.0};
					default: {pos: [0.0, 648.0], scale: 1.0};
				};
			case 'tank':
				switch (normRole) {
					case 'bf': {pos: [1090.5, 885.0], scale: 1.0};
					case 'gf': {pos: [660.5, 730.0], scale: 1.0};
					default: {pos: [230.5, 996.0], scale: 1.0};
				};
			case 'tankErect':
				switch (normRole) {
					case 'bf': {pos: [1340.5, 885.0], scale: 1.0};
					case 'gf': {pos: [800.5, 775.0], scale: 1.0};
					default: {pos: [230.5, 996.0], scale: 1.0};
				};
			case 'phillyStreets':
				switch (normRole) {
					case 'bf': {pos: [2151.0, 1228.0], scale: 1.0};
					case 'gf': {pos: [1453.0, 1100.0], scale: 1.0};
					default: {pos: [920.0, 1310.0], scale: 1.0};
				};
			case 'phillyStreetsErect':
				switch (normRole) {
					case 'bf': {pos: [2151.0, 1228.0], scale: 1.0};
					case 'gf': {pos: [1520.0, 1080.0], scale: 1.0};
					default: {pos: [920.0, 1310.0], scale: 1.0};
				};
			case 'phillyBlazin':
				switch (normRole) {
					case 'bf': {pos: [-237.0, 100.0], scale: 1.75};
					case 'gf': {pos: [1353.0, 1125.0], scale: 1.0};
					default: {pos: [-237.0, 150.0], scale: 1.75};
				};
			default: null;
		};
	}

	public static function mapVSliceStage(rawStage:String):String
	{
		if (rawStage == null) return 'stage';
		return switch (rawStage.trim())
		{
			case 'mainStage': 'stage';
			case 'mainStageErect': 'stageErect';
			case 'spookyMansion': 'spooky';
			case 'spookyMansionErect': 'spookyErect';
			case 'phillyTrain': 'philly';
			case 'phillyTrainErect': 'phillyErect';
			case 'limoRide': 'limo';
			case 'limoRideErect': 'limoErect';
			case 'mallXmas': 'mall';
			case 'mallXmasErect': 'mallErect';
			case 'tankmanBattlefield': 'tank';
			case 'tankmanBattlefieldErect': 'tankErect';
			default: rawStage.trim();
		}
	}

	public static function findInActiveMods(relPath:String):String
	{
		#if (MODS_ALLOWED && sys)
		if (relPath == null || relPath.length == 0) return null;
		var cleanRel:String = stripLibraryPrefix(relPath);
		var subPrefixes:Array<String> = (!cleanRel.startsWith('shared/') && !cleanRel.startsWith('preload/'))
			? ['', 'shared/', 'preload/']
			: [''];

		for (root in getActiveModRoots())
		{
			for (sp in subPrefixes)
			{
				var hit:String = findFileInRootCI(root, sp + cleanRel);
				if (hit != null) return hit;
			}
		}
		if (cleanRel.toLowerCase().endsWith('.png'))
		{
			var astcRel = cleanRel.substr(0, cleanRel.length - 4) + '.astc';
			for (root in getActiveModRoots())
			{
				for (sp in subPrefixes)
				{
					var hitAstc:String = findFileInRootCI(root, sp + astcRel);
					if (hitAstc != null) return hitAstc;
				}
			}
		}
		#end
		return null;
	}

	static function findSongInActiveMods(relPath:String):String
	{
		var hit:String = findInActiveMods('data/songs/' + relPath);
		if (hit != null) return hit;
		return findInActiveMods('gameplay/songs/' + relPath);
	}

	static function findAudioInActiveMods(relPath:String):String
	{
		var hit:String = findInActiveMods('songs/' + relPath);
		if (hit != null) return hit;
		return findInActiveMods('gameplay/songs/' + relPath);
	}

	static function findImageInActiveMods(relNoImages:String):String
	{
		var hit:String = findInActiveMods('images/' + relNoImages);
		if (hit != null) return hit;
		if (relNoImages != null && (relNoImages.startsWith('gameplay/') || relNoImages.startsWith('ui/')))
			return findInActiveMods(relNoImages);
		return null;
	}

	public static function getPolymodPack(folder:String):Dynamic
	{
		#if (MODS_ALLOWED && sys)
		if (folder == null || folder.length == 0) return null;
		var metaPath:String = Paths.mods(folder + '/_polymod_meta.json');
		if (!FileSystem.exists(metaPath)) return null;

		try
		{
			var meta:Dynamic = Json.parse(File.getContent(metaPath));
			if (meta == null) return null;

			var title:String = (meta.title != null && Std.string(meta.title).trim().length > 0)
				? Std.string(meta.title).trim()
				: folder;
			var desc:String = (meta.description != null) ? Std.string(meta.description).trim() : '';
			var ver:String = (meta.mod_version != null) ? (' v' + Std.string(meta.mod_version)) : '';
			var fullDesc = '[V-Slice Mod$ver] ' + (desc.length > 0 ? desc : 'Loaded via V-Slice Mods Compatible (Experimental).');

			// never auto-promote V-Slice mods to runsGlobally just because they lack data/levels/;
			// otherwise their sprites/assets bleed into other mods and base-game songs
			var explicitGlobal = (meta.runsGlobally == true);
			var modId:String = (meta.id != null && Std.string(meta.id).trim().length > 0)
				? Std.string(meta.id).trim()
				: null;
			return {
				name: title,
				id: modId,
				description: fullDesc,
				restart: false,
				color: [88, 166, 255],
				runsGlobally: explicitGlobal,
				isVSliceMod: true
			};
		}
		catch (e:Dynamic)
		{
			trace('[VSliceModCompat] Error parsing _polymod_meta.json for $folder: $e');
		}
		#end
		return null;
	}

	static var _levelVisualsCache:Map<String, Dynamic> = new Map();

	static function mapVSliceStageBlend(raw:String):String
	{
		if (raw == null) return null;
		var low:String = raw.toLowerCase().trim();
		// OpenFL OpenGLRenderer falls back unsupported GPU blend modes to NORMAL,
		// turning tint overlays/vignettes into flat opaque washes over black silhouettes.
		switch (low)
		{
			case 'overlay' | 'hardlight' | 'softlight' | 'hue' | 'color' | 'saturation' | 'luminosity' | 'exclusion':
				return 'multiply';
			default:
				return raw;
		}
	}

	public static function resolveModFileCI(modBaseDir:String, relPath:String):String
	{
		#if (MODS_ALLOWED && sys)
		if (modBaseDir == null || modBaseDir.length == 0 || relPath == null || relPath.length == 0) return null;
		var normBase:String = modBaseDir.replace('\\', '/');
		if (!normBase.endsWith('/')) normBase += '/';
		var cleanRel:String = relPath.replace('\\', '/');
		if (cleanRel.startsWith('/')) cleanRel = cleanRel.substr(1);
		var prefixes:Array<String> = ['', 'shared/', 'preload/'];
		for (sub in prefixes)
		{
			var direct:String = normBase + sub + cleanRel;
			if (FileSystem.exists(direct) && !FileSystem.isDirectory(direct)) return direct;
			var parts:Array<String> = (sub + cleanRel).split('/');
			var cur:String = normBase;
			var ok = true;
			for (seg in parts)
			{
				if (seg.length == 0) continue;
				if (!FileSystem.exists(cur) || !FileSystem.isDirectory(cur)) { ok = false; break; }
				var directChild = cur + seg;
				if (FileSystem.exists(directChild)) { cur = directChild + (FileSystem.isDirectory(directChild) ? '/' : ''); continue; }
				var segLow = seg.toLowerCase();
				var found:String = null;
				try { for (e in FileSystem.readDirectory(cur)) if (e.toLowerCase() == segLow) { found = e; break; } } catch (_:Dynamic) {}
				if (found == null) { ok = false; break; }
				var nextP = cur + found;
				cur = nextP + (FileSystem.isDirectory(nextP) ? '/' : '');
			}
			if (ok && FileSystem.exists(cur) && !FileSystem.isDirectory(cur)) return cur;
		}
		#end
		return null;
	}

	public static function loadModImageGraphic(modBaseDir:String, modFolder:String, relImgNoExt:String):flixel.graphics.FlxGraphic
	{
		#if (MODS_ALLOWED && sys)
		if (relImgNoExt == null || relImgNoExt.trim().length == 0) return null;
		var clean = relImgNoExt.trim().replace('\\', '/');
		if (clean.startsWith('shared:')) clean = clean.substr(7);
		if (clean.startsWith('preload:')) clean = clean.substr(8);
		if (clean.toLowerCase().endsWith('.png')) clean = clean.substr(0, clean.length - 4);
		var abs:String = resolveModFileCI(modBaseDir, 'images/' + clean + '.png');
		if (abs == null) return null;
		var relKey = 'images/' + clean + '.png';
		var cacheKey = ((modFolder != null && modFolder.length > 0) ? (modFolder + '::') : '') + relKey;
		var existing = Paths.currentTrackedAssets.get(cacheKey);
		if (Paths.isGraphicValid(existing)) return existing;
		try
		{
			var bmp = openfl.display.BitmapData.fromFile(abs);
			if (bmp != null && bmp.width > 0 && bmp.height > 0)
				return Paths.cacheBitmap(relKey, null, bmp, false, cacheKey);
		}
		catch (_:Dynamic) {}
		#end
		return null;
	}

	public static function loadModSparrowAtlas(modBaseDir:String, modFolder:String, relImgNoExt:String):flixel.graphics.frames.FlxAtlasFrames
	{
		#if (MODS_ALLOWED && sys)
		if (relImgNoExt == null || relImgNoExt.trim().length == 0) return null;
		var clean = relImgNoExt.trim().replace('\\', '/');
		if (clean.startsWith('shared:')) clean = clean.substr(7);
		if (clean.startsWith('preload:')) clean = clean.substr(8);
		if (clean.toLowerCase().endsWith('.png')) clean = clean.substr(0, clean.length - 4);
		var xmlAbs:String = resolveModFileCI(modBaseDir, 'images/' + clean + '.xml');
		if (xmlAbs == null) return null;
		var gfx = loadModImageGraphic(modBaseDir, modFolder, clean);
		if (gfx == null) return null;
		try { return flixel.graphics.frames.FlxAtlasFrames.fromSparrow(gfx, File.getContent(xmlAbs)); } catch (_:Dynamic) {}
		#end
		return null;
	}

	public static function getVSliceLevelVisuals(modFolder:String, levelId:String):Dynamic
	{
		#if (MODS_ALLOWED && sys)
		if (levelId == null || levelId.trim().length == 0) return null;
		var fKey = (modFolder != null) ? modFolder : '';
		var cKey = fKey + '::' + levelId;
		if (_levelVisualsCache.exists(cKey)) return _levelVisualsCache.get(cKey);
		var baseDir:String = (fKey.length > 0) ? Paths.mods(fKey + '/') : Paths.mods();
		var lvlPath:String = null;
		for (lvlRel in ['data/levels/', 'ui/story-mode/levels/'])
		{
			var cand = resolveModFileCI(baseDir, lvlRel + levelId + '.json');
			if (cand != null) { lvlPath = cand; break; }
		}
		if (lvlPath == null)
		{
			_levelVisualsCache.set(cKey, null);
			return null;
		}
		try
		{
			var lj:Dynamic = Json.parse(File.getContent(lvlPath));
			if (lj == null) { _levelVisualsCache.set(cKey, null); return null; }
			var res:Dynamic = {
				titleAsset: (lj.titleAsset != null) ? Std.string(lj.titleAsset).trim() : null,
				background: (lj.background != null) ? Std.string(lj.background).trim() : null,
				props: (lj.props != null && Std.isOfType(lj.props, Array)) ? cast lj.props : null,
				modBaseDir: baseDir,
				modFolder: fKey
			};
			_levelVisualsCache.set(cKey, res);
			return res;
		}
		catch (_:Dynamic) {}
		_levelVisualsCache.set(cKey, null);
		#end
		return null;
	}

	public static function loadVSliceLevels(
		isStoryMode:Null<Bool>,
		loadedTuples:Map<String, Bool>,
		registerWeek:String->WeekFile->String->Bool->Void,
		?onlyModFilter:String = null
	)
	{
		if (!isActive() || registerWeek == null) return;
		scannedSongAliases = false;
		#if (MODS_ALLOWED && sys)
		var modEntries:Array<{folder:String, baseDir:String, isRoot:Bool}> = [];
		var rootDir:String = Paths.mods();
		if (onlyModFilter == null || onlyModFilter == states.FreeplayState.MODS_ROOT_FILTER)
			modEntries.push({folder: '', baseDir: rootDir, isRoot: true});
		if (onlyModFilter == null)
		{
			for (mod in Mods.parseList().enabled)
				modEntries.push({folder: mod, baseDir: Paths.mods(mod + '/'), isRoot: false});
		}
		else if (onlyModFilter != '' && onlyModFilter != states.FreeplayState.MODS_ROOT_FILTER)
		{
			modEntries.push({folder: onlyModFilter, baseDir: Paths.mods(onlyModFilter + '/'), isRoot: false});
		}

		for (entry in modEntries)
		{
			if (!entry.isRoot && hasPsychWeeks(entry.folder))
				continue;
			for (subPrefix in ['', 'shared/', 'preload/'])
			{
				for (lvlRel in ['data/levels/', 'ui/story-mode/levels/'])
				{
				var levelsDir = entry.baseDir + subPrefix + lvlRel;
				if (!FileSystem.exists(levelsDir) || !FileSystem.isDirectory(levelsDir))
					continue;

				for (file in FileSystem.readDirectory(levelsDir))
				{
					if (!file.toLowerCase().endsWith('.json')) continue;
					var weekKey = file.substr(0, file.length - 5);
					var tupleKey = '${entry.folder}::$weekKey';
					if (loadedTuples != null && loadedTuples.exists(tupleKey))
						continue;

					var fullPath:String = levelsDir + file;
					if (FileSystem.isDirectory(fullPath)) continue;

					try
					{
						var levelJson:Dynamic = Json.parse(File.getContent(fullPath));
						var weekFile:WeekFile = convertLevelToWeekFile(levelJson, weekKey, entry.baseDir);
						if (weekFile != null)
						{
							if (loadedTuples != null) loadedTuples.set(tupleKey, true);
							registerWeek(weekKey, weekFile, entry.folder, entry.isRoot);
						}
					}
					catch (e:Dynamic)
					{
						trace('[VSliceModCompat] Failed to convert level $fullPath: $e');
					}
				}
				}
			}
		}
		#end
	}

	static function resolveVSliceCharacterIconInMod(modBaseDir:String, charId:String):String
	{
		if (charId == null || charId.trim().length == 0) return null;
		var cleanId = charId.trim();
		#if (MODS_ALLOWED && sys)
		if (modBaseDir != null && modBaseDir.length > 0)
		{
			for (sub in ['', 'shared/', 'preload/'])
			{
				var charPath = modBaseDir + sub + 'data/characters/' + cleanId + '.json';
				if (!FileSystem.exists(charPath))
					charPath = modBaseDir + sub + 'gameplay/characters/' + cleanId + '/' + cleanId + '.json';
				if (FileSystem.exists(charPath) && !FileSystem.isDirectory(charPath))
				{
					try
					{
						var cj:Dynamic = Json.parse(File.getContent(charPath));
						if (cj != null && cj.healthIcon != null && cj.healthIcon.id != null)
						{
							var hid:String = Std.string(cj.healthIcon.id).trim();
							if (hid.length > 0) return hid;
						}
					}
					catch (_:Dynamic) {}
				}
			}
		}
		// fallback: search base-game V-Slice character JSONs (assets/preload/data/characters/)
		for (sub in ['preload/', 'shared/', ''])
		{
			var basePath:String = Paths.getSharedPath(sub + 'data/characters/' + cleanId + '.json');
			if (Paths.anyExists(basePath))
			{
				try
				{
					var cj:Dynamic = Json.parse(openfl.Assets.getText(basePath));
					if (cj != null && cj.healthIcon != null && cj.healthIcon.id != null)
					{
						var hid:String = Std.string(cj.healthIcon.id).trim();
						if (hid.length > 0) return hid;
					}
				}
				catch (_:Dynamic) {}
			}
		}
		#end
		return cleanId;
	}

	static function iconExistsInModOrBase(modBaseDir:String, iconId:String):Bool
	{
		if (iconId == null || iconId.trim().length == 0) return false;
		var cleanId = iconId.trim();
		#if (MODS_ALLOWED && sys)
		if (modBaseDir != null && modBaseDir.length > 0)
		{
			for (sub in ['', 'shared/', 'preload/'])
			{
				if (FileSystem.exists(modBaseDir + sub + 'images/icons/icon-' + cleanId + '.png')
					|| FileSystem.exists(modBaseDir + sub + 'images/icons/' + cleanId + '.png')
					|| FileSystem.exists(modBaseDir + sub + 'gameplay/characters/' + cleanId + '/icon-' + cleanId + '.png'))
					return true;
			}
		}
		#end
		if (Paths.anyExists(Paths.getSharedPath('images/icons/icon-' + cleanId + '.png'))
			|| Paths.anyExists(Paths.getSharedPath('images/icons/' + cleanId + '.png')))
			return true;
		return false;
	}

	static var _vsliceScriptIconCache:Map<String, String> = new Map();

	public static function resolveVSliceScriptIconSpec(modBaseDir:String, charId:String):String
	{
		if (modBaseDir == null || modBaseDir.length == 0 || charId == null || charId.trim().length == 0)
			return null;
		#if (MODS_ALLOWED && sys)
		var normBase:String = modBaseDir.replace('\\', '/');
		if (!normBase.endsWith('/')) normBase += '/';
		var cleanChar:String = charId.trim();
		var cacheKey:String = normBase + '::' + cleanChar;
		if (_vsliceScriptIconCache.exists(cacheKey))
			return _vsliceScriptIconCache.get(cacheKey);

		var found:String = null;
		var atlasRe = ~/getSparrowAtlas\s*\(\s*['"]([^'"]+)['"]/;
		var idleRe = ~/addByPrefix\s*\(\s*['"]idle['"]\s*,\s*['"]([^'"]+)['"]/;
		for (sub in ['', 'shared/', 'preload/'])
		{
			for (ext in ['.hxc', '.hx'])
			{
				var sp:String = normBase + sub + 'scripts/characters/' + cleanChar + ext;
				if (!FileSystem.exists(sp) || FileSystem.isDirectory(sp)) continue;
				try
				{
					var src:String = File.getContent(sp);
					if (src == null || src.indexOf('initHealthIcon') < 0) continue;
					if (!atlasRe.match(src) || !idleRe.match(src)) continue;
					var atlasName:String = atlasRe.matched(1).trim();
					var prefixName:String = idleRe.matched(1);
					if (atlasName.length == 0 || prefixName == null || prefixName.length == 0) continue;
					for (imgSub in ['', 'shared/', 'preload/'])
					{
						var pngPath:String = normBase + imgSub + 'images/' + atlasName + '.png';
						var xmlPath:String = normBase + imgSub + 'images/' + atlasName + '.xml';
						if (FileSystem.exists(pngPath) && FileSystem.exists(xmlPath))
						{
							found = 'vslice_atlas::' + normBase + imgSub + 'images/' + atlasName + '::' + prefixName;
							break;
						}
					}
					if (found != null) break;
				}
				catch (_:Dynamic) {}
			}
			if (found != null) break;
		}
		_vsliceScriptIconCache.set(cacheKey, found);
		return found;
		#else
		return null;
		#end
	}

	static function convertLevelToWeekFile(levelJson:Dynamic, levelId:String, modBaseDir:String):WeekFile
	{
		if (levelJson == null) return null;
		var rawSongs:Array<Dynamic> = (levelJson.songs != null && Std.isOfType(levelJson.songs, Array)) ? cast levelJson.songs : [];
		if (rawSongs.length == 0) return null;

		var convertedSongs:Array<Dynamic> = [];
		var hasErect = false;
		var customDiffs:Array<String> = [];

		for (item in rawSongs)
		{
			var songId:String = Std.isOfType(item, String) ? Std.string(item) : Std.string(Reflect.field(item, 'id'));
			if (songId == null || songId.trim().length == 0) continue;
			songId = songId.trim();

			var displayName:String = songId;
			var iconName = 'dad';
			registerSongAlias(songId, songId);

			var metaPath:String = resolveSongFileInMod(modBaseDir, songId, '-metadata.json');
			if (metaPath != null)
			{
				try
				{
					var meta:Dynamic = Json.parse(File.getContent(metaPath));
					if (meta.songName != null && Std.string(meta.songName).trim().length > 0)
					{
						displayName = Std.string(meta.songName).trim();
						registerSongAlias(displayName, songId);
					}
					var pd:Dynamic = meta.playData;
					if (pd != null)
					{
						if (pd.characters != null)
						{
							var oppChar:String = (pd.characters.opponent != null) ? Std.string(pd.characters.opponent) : null;
							var plyChar:String = (pd.characters.player != null) ? Std.string(pd.characters.player) : null;
							var oppIcon:String = resolveVSliceCharacterIconInMod(modBaseDir, oppChar);
							if (oppIcon != null && iconExistsInModOrBase(modBaseDir, oppIcon))
							{
								iconName = oppIcon;
							}
							else if (oppChar != null && resolveVSliceScriptIconSpec(modBaseDir, oppChar) != null)
							{
								iconName = oppChar;
							}
							else if (oppIcon != null && resolveVSliceScriptIconSpec(modBaseDir, oppIcon) != null)
							{
								iconName = oppIcon;
							}
							else
							{
								var plyIcon:String = resolveVSliceCharacterIconInMod(modBaseDir, plyChar);
								if (plyIcon != null && iconExistsInModOrBase(modBaseDir, plyIcon))
									iconName = plyIcon;
								else if (plyChar != null && resolveVSliceScriptIconSpec(modBaseDir, plyChar) != null)
									iconName = plyChar;
								else if (oppIcon != null)
									iconName = oppIcon;
							}
						}
						if (pd.difficulties != null && Std.isOfType(pd.difficulties, Array))
						{
							var ds:Array<Dynamic> = cast pd.difficulties;
							for (d in ds)
							{
								var dsStr:String = Std.string(d).trim();
								var dsLow = dsStr.toLowerCase();
								if (dsLow == 'erect')
								{
									hasErect = true;
									continue;
								}
								if (dsLow == 'pico' || isAltInstrumentalVariation(modBaseDir, songId, dsLow)) continue;
								var dCap:String = capitalizeDifficulty(dsStr);
								if (!customDiffs.contains(dCap)) customDiffs.push(dCap);
							}
						}
						if (pd.songVariations != null && Std.isOfType(pd.songVariations, Array))
						{
							var vars:Array<Dynamic> = cast pd.songVariations;
							for (v in vars)
							{
								var vs:String = Std.string(v).trim();
								var vl = vs.toLowerCase();
								if (vl == 'erect')
								{
									if (resolveSongFileInMod(modBaseDir, songId, '-chart-erect.json') != null)
										hasErect = true;
								}
								else if (vl.length > 0 && vl != 'default' && vl != 'easy' && vl != 'normal' && vl != 'hard' && vl != 'pico'
									&& !isAltInstrumentalVariation(modBaseDir, songId, vl)
									&& resolveSongFileInMod(modBaseDir, songId, '-chart-' + vl + '.json') != null)
								{
									var vCap:String = capitalizeDifficulty(vs);
									if (!customDiffs.contains(vCap)) customDiffs.push(vCap);
								}
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}

			if (!hasErect && resolveSongFileInMod(modBaseDir, songId, '-chart-erect.json') != null)
				hasErect = true;

			#if sys
			for (sp in ['', 'shared/', 'preload/'])
			{
				var slug = Paths.formatToSongPath(songId);
				for (sRoot in ['data/songs/', 'gameplay/songs/'])
				{
				var sDir = modBaseDir + sp + sRoot + slug;
				if (FileSystem.exists(sDir) && FileSystem.isDirectory(sDir))
				{
					var prefix = slug + '-chart-';
					try
					{
						for (fn in FileSystem.readDirectory(sDir))
						{
							var fl:String = fn.toLowerCase();
							if (fl.startsWith(prefix) && fl.endsWith('.json'))
							{
								var varTag:String = fn.substr(prefix.length, fn.length - prefix.length - 5).trim();
								var varLow = varTag.toLowerCase();
								if (varLow == 'erect') hasErect = true;
								else if (varLow.length > 0 && varLow != 'default' && varLow != 'easy' && varLow != 'normal' && varLow != 'hard' && varLow != 'pico'
									&& !isAltInstrumentalVariation(modBaseDir, songId, varLow))
								{
									var vCap:String = capitalizeDifficulty(varTag);
									if (!customDiffs.contains(vCap)) customDiffs.push(vCap);
								}
							}
						}
					}
					catch (_:Dynamic) {}
				}
				}
			}
			#end

			convertedSongs.push([displayName, iconName, [146, 113, 253]]);
		}

		if (convertedSongs.length == 0) return null;

		if (customDiffs.length == 0)
			customDiffs = ['Easy', 'Normal', 'Hard'];
		if (hasErect)
		{
			if (!customDiffs.contains('Erect')) customDiffs.push('Erect');
			if (!customDiffs.contains('Nightmare')) customDiffs.push('Nightmare');
		}

		var weekName = levelId.toUpperCase();
		if (levelJson.capsule != null && levelJson.capsule.name != null)
			weekName = Std.string(levelJson.capsule.name);

		return {
			songs: convertedSongs,
			weekCharacters: ['', 'bf', 'gf'],
			weekBackground: 'stage',
			weekBefore: '',
			storyName: (levelJson.name != null) ? Std.string(levelJson.name) : levelId,
			weekName: weekName,
			startUnlocked: true,
			hiddenUntilUnlocked: false,
			hideStoryMode: levelJson.visible == false,
			hideFreeplay: false,
			difficulties: customDiffs.join(', ')
		};
	}

	static function capitalizeDifficulty(raw:String):String
	{
		var s:String = raw.trim();
		if (s.length == 0) return 'Normal';
		return s.substr(0, 1).toUpperCase() + s.substr(1).toLowerCase();
	}

	static function resolveSongFileInMod(modBaseDir:String, songId:String, suffix:String):String
	{
		#if sys
		var slug = Paths.formatToSongPath(songId);
		var candidates:Array<String> = [slug];
		if (songId.toLowerCase() != slug) candidates.push(songId.toLowerCase());
		for (sp in ['', 'shared/', 'preload/'])
		{
			for (c in candidates)
			{
				for (sRoot in ['data/songs/', 'gameplay/songs/'])
				{
					var p = modBaseDir + sp + sRoot + c + '/' + c + suffix;
					if (FileSystem.exists(p)) return p;
				}
			}
		}
		#end
		return null;
	}

	public static function tryLoadSongChart(jsonInput:String, folder:String, outMeta:{path:String}):SwagSong
	{
		if (!isActive()) return null;
		#if (MODS_ALLOWED && sys)
		var rawFolder:String = (folder != null && folder.trim().length > 0) ? folder : jsonInput;
		var folderFmt = Paths.formatToSongPath(rawFolder);
		var inputFmt:String = Paths.formatToSongPath(jsonInput != null ? jsonInput : folderFmt);

		// parse difficulty + variation from Psych input name before mapping display names like "amarre </3" -> "amarre"
		var diffKey = 'normal';
		var varSuffix = '';
		if (inputFmt.startsWith(folderFmt + '-') && inputFmt.length > folderFmt.length + 1)
		{
			diffKey = inputFmt.substr(folderFmt.length + 1);
		}
		else if ((folder == null || folder.trim().length == 0) && inputFmt.contains('-'))
		{
			var lastDash:Int = inputFmt.lastIndexOf('-');
			var maybeDiff = inputFmt.substr(lastDash + 1);
			var maybeBase = inputFmt.substr(0, lastDash);
			if (resolveSongSlug(maybeBase) != null || maybeDiff == 'easy' || maybeDiff == 'normal' || maybeDiff == 'hard' || maybeDiff == 'erect' || maybeDiff == 'nightmare')
			{
				diffKey = maybeDiff;
				rawFolder = maybeBase;
				folderFmt = maybeBase;
			}
		}
		if (diffKey == 'erect' || diffKey == 'nightmare')
			varSuffix = '-erect';

		var resolvedSlug:String = resolveSongSlug(rawFolder);
		var folderSlug:String = (resolvedSlug != null && resolvedSlug.length > 0) ? resolvedSlug : folderFmt;
		var slugCands:Array<String> = [folderSlug];
		if (folderSlug == 'dad-battle') slugCands.push('dadbattle');
		else if (folderSlug == 'dadbattle') slugCands.push('dad-battle');

		// search for -chart-<var>.json then fallback -chart.json in active mods
		var chartPath:String = null;
		var usedVar:String = varSuffix;
		var vtLow:String = (activeVoiceTrack != null) ? activeVoiceTrack.trim().toLowerCase() : '';
		if (vtLow.length > 0 && vtLow != 'default')
		{
			for (sc in slugCands)
			{
				var vtChartPath:String = findSongInActiveMods('$sc/$sc-chart-$vtLow.json');
				if (vtChartPath != null)
				{
					chartPath = vtChartPath;
					folderSlug = sc;
					usedVar = '-$vtLow';
					break;
				}
			}
		}
		if (chartPath == null && varSuffix.length > 0)
		{
			for (sc in slugCands)
			{
				var hit:String = findSongInActiveMods('$sc/$sc-chart$varSuffix.json');
				if (hit != null) { chartPath = hit; folderSlug = sc; break; }
			}
		}
		if (chartPath == null && diffKey != 'easy' && diffKey != 'normal' && diffKey != 'hard')
		{
			for (sc in slugCands)
			{
				var hit:String = findSongInActiveMods('$sc/$sc-chart-$diffKey.json');
				if (hit != null) { chartPath = hit; folderSlug = sc; usedVar = '-$diffKey'; break; }
			}
		}
		if (chartPath == null)
		{
			for (sc in slugCands)
			{
				var hit:String = findSongInActiveMods('$sc/$sc-chart.json');
				if (hit != null) { chartPath = hit; folderSlug = sc; usedVar = ''; break; }
			}
		}
		if (chartPath == null) return null;

		var metaPath:String = null;
		if (usedVar.length > 0)
			metaPath = findSongInActiveMods('$folderSlug/$folderSlug-metadata$usedVar.json');
		if (metaPath == null)
			metaPath = findSongInActiveMods('$folderSlug/$folderSlug-metadata.json');

		try
		{
			var chartJson:Dynamic = Json.parse(File.getContent(chartPath));
			var metaJson:Dynamic = (metaPath != null && FileSystem.exists(metaPath)) ? Json.parse(File.getContent(metaPath)) : {};

			var songName:String = (metaJson.songName != null && Std.string(metaJson.songName).trim().length > 0)
				? Std.string(metaJson.songName).trim()
				: folderSlug;
			registerSongAlias(songName, folderSlug);

			// initial BPM + timeChanges
			var timeChanges:Array<Dynamic> = (metaJson.timeChanges != null && Std.isOfType(metaJson.timeChanges, Array)) ? cast metaJson.timeChanges : [];
			var startBpm = 120.0;
			if (timeChanges.length > 0 && timeChanges[0].bpm != null)
				startBpm = Std.parseFloat(Std.string(timeChanges[0].bpm));
			if (Math.isNaN(startBpm) || startBpm <= 0) startBpm = 120.0;

			// characters, stage, vocals metadata
			var pd:Dynamic = metaJson.playData != null ? metaJson.playData : {};
			var hasCharsObj:Bool = (pd.characters != null);
			var chars:Dynamic = hasCharsObj ? pd.characters : {};
			inline function isMissingChar(raw:Dynamic):Bool
			{
				if (raw == null) return true;
				var s:String = Std.string(raw).trim();
				return s.length == 0 || s == 'null';
			}
			var p1Raw:Dynamic = Reflect.field(chars, 'player');
			var p2Raw:Dynamic = Reflect.field(chars, 'opponent');
			var gfRaw:Dynamic = Reflect.field(chars, 'girlfriend');
			var hideBf = hasCharsObj && isMissingChar(p1Raw);
			var hideDad = hasCharsObj && isMissingChar(p2Raw);
			var hideGf = hasCharsObj && isMissingChar(gfRaw);
			var p1:String = !hideBf ? Std.string(p1Raw).trim() : 'bf';
			var p2:String = !hideDad ? Std.string(p2Raw).trim() : 'dad';
			var gfVer:String = !hideGf ? Std.string(gfRaw).trim() : 'gf';
			var rawStage:String = pd.stage != null ? Std.string(pd.stage) : StageData.vanillaSongStage(folderSlug);
			var stageId:String = mapVSliceStage(rawStage);

			activeSongSlug = folderSlug;
			activeSongVariation = (usedVar != null && usedVar.length > 0) ? (usedVar.startsWith('-') ? usedVar.substr(1).toLowerCase() : usedVar.toLowerCase()) : 'default';
			activeSongMeta = metaJson;
			activeBoyfriendId = p1;
			activeOpponentId = p2;
			activeHideBoyfriend = hideBf;
			activeHideOpponent = hideDad;
			activeHideGirlfriend = hideGf;
			activeNoteStyle = pd.noteStyle != null ? Std.string(pd.noteStyle) : null;
			activeStickerPack = (pd.stickerPack != null && Std.string(pd.stickerPack).trim().length > 0)
				? Std.string(pd.stickerPack).trim() : null;
			activePlayerVocals = (chars.playerVocals != null && Std.isOfType(chars.playerVocals, Array) && chars.playerVocals.length > 0)
				? Std.string(chars.playerVocals[0]) : p1;
			activeOpponentVocals = (chars.opponentVocals != null && Std.isOfType(chars.opponentVocals, Array) && chars.opponentVocals.length > 0)
				? Std.string(chars.opponentVocals[0]) : p2;

			// scroll speed per difficulty
			var scrollSpeed = 2.0;
			if (chartJson.scrollSpeed != null)
			{
				var spVal:Dynamic = Reflect.field(chartJson.scrollSpeed, diffKey);
				if (spVal == null) spVal = Reflect.field(chartJson.scrollSpeed, 'normal');
				if (spVal == null) spVal = Reflect.field(chartJson.scrollSpeed, 'default');
				if (spVal == null && Std.isOfType(chartJson.scrollSpeed, Float)) spVal = chartJson.scrollSpeed;
				if (spVal != null)
				{
					var parsedSp:Float = Std.parseFloat(Std.string(spVal));
					if (!Math.isNaN(parsedSp) && parsedSp > 0) scrollSpeed = parsedSp;
				}
			}

			// extract notes array for requested difficulty
			var rawNotes:Array<Dynamic> = null;
			if (chartJson.notes != null)
			{
				rawNotes = Reflect.field(chartJson.notes, diffKey);
				if (rawNotes == null) rawNotes = Reflect.field(chartJson.notes, 'normal');
				if (rawNotes == null)
				{
					var fields = Reflect.fields(chartJson.notes);
					if (fields.length > 0) rawNotes = Reflect.field(chartJson.notes, fields[0]);
				}
			}
			if (rawNotes == null) rawNotes = [];

			var rawEvents:Array<Dynamic> = (chartJson.events != null && Std.isOfType(chartJson.events, Array)) ? cast chartJson.events : [];
			var convertedEvents:Array<Dynamic> = [];
			var cameraChanges:Array<{t:Float, target:Int}> = [];
			activeChartEvents = [];
			activeRawStageId = rawStage;

			for (ev in rawEvents)
			{
				var evTime:Float = ev.t != null ? Std.parseFloat(Std.string(ev.t)) : 0.0;
				var evName:String = ev.e != null ? Std.string(ev.e) : '';
				var evVal:Dynamic = ev.v;
				if (evName.length > 0)
					activeChartEvents.push(new VSliceEventData(evVal != null ? evVal : {}, evName, evTime));

				switch (evName)
				{
					case 'FocusCamera':
						var target = 0;
						var focusPayload:Dynamic = evVal;
						if (Std.isOfType(evVal, Int) || Std.isOfType(evVal, Float))
						{
							target = Std.int(evVal);
							focusPayload = {char: target};
						}
						else if (evVal != null && Reflect.hasField(evVal, 'char'))
							target = Std.int(Reflect.field(evVal, 'char'));
						else if (evVal == null)
							focusPayload = {char: 0};
						cameraChanges.push({t: evTime, target: target});
						convertedEvents.push([evTime, [['VSliceFocusCamera', Json.stringify(focusPayload), '']]]);
					case 'PlayAnimation':
						if (evVal != null)
						{
							var rawTarget:String = Reflect.hasField(evVal, 'target') ? Std.string(Reflect.field(evVal, 'target')) : 'bf';
							var charTarget:String = switch (rawTarget.toLowerCase().trim())
							{
								case 'player', 'bf', 'boyfriend': 'bf';
								case 'opponent', 'dad': 'dad';
								case 'girlfriend', 'gf': 'gf';
								default: rawTarget;
							};
							var animName:String = Reflect.hasField(evVal, 'anim') ? Std.string(Reflect.field(evVal, 'anim')) : 'hey';
							convertedEvents.push([evTime, [['Play Animation', animName, charTarget], ['VSliceCustomEvent', evName, Json.stringify(evVal)]]]);
						}
					case 'ScrollSpeed':
						if (evVal != null)
						{
							var spPayload:Dynamic = (Std.isOfType(evVal, Float) || Std.isOfType(evVal, Int)) ? {scroll: evVal, duration: 0, absolute: false} : evVal;
							convertedEvents.push([evTime, [['VSliceScrollSpeed', Json.stringify(spPayload), ''], ['VSliceCustomEvent', evName, Json.stringify(spPayload)]]]);
						}
					case 'ZoomCamera':
						if (evVal != null)
						{
							var zPayload:Dynamic = (Std.isOfType(evVal, Float) || Std.isOfType(evVal, Int)) ? {zoom: evVal, duration: 0, mode: 'direct'} : evVal;
							if (Reflect.hasField(zPayload, 'zoom'))
								convertedEvents.push([evTime, [['VSliceZoomCamera', Json.stringify(zPayload), '']]]);
						}
					default:
						if (evName.length > 0)
						{
							var payload:Dynamic = (evVal != null) ? evVal : {};
							var subEvents:Array<Array<String>> = [];
							var v1:String = (evVal != null && Reflect.hasField(evVal, 'value1') && Reflect.field(evVal, 'value1') != null) ? Std.string(Reflect.field(evVal, 'value1')) : '';
							var v2:String = (evVal != null && Reflect.hasField(evVal, 'value2') && Reflect.field(evVal, 'value2') != null) ? Std.string(Reflect.field(evVal, 'value2')) : '';
							switch (evName)
							{
								case 'ChangeCharacter': if (v1.length > 0 || v2.length > 0) subEvents.push(['Change Character', v1, v2]);
								case 'AddCameraZoom': subEvents.push(['Add Camera Zoom', v1, v2]);
								case 'ScreenShake': subEvents.push(['Screen Shake', v1, v2]);
								case 'SetProperty': subEvents.push(['Set Property', v1, v2]);
								case 'PlaySound': subEvents.push(['Play Sound', v1, v2]);
								case 'SetGFSpeed': subEvents.push(['Set GF Speed', v1, v2]);
								case 'AltIdleAnimation': subEvents.push(['Alt Idle Animation', v1, v2]);
								case 'Hey': subEvents.push(['Hey!', v1, v2]);
								case 'PsychPlayAnimation': subEvents.push(['Play Animation', v1, v2]);
								default:
							}
							subEvents.push(['VSliceCustomEvent', evName, Json.stringify(payload)]);
							convertedEvents.push([evTime, subEvents]);
						}
				}
			}
			cameraChanges.sort(function(a:{t:Float, target:Int}, b:{t:Float, target:Int}):Int {
				return (a.t < b.t) ? -1 : ((a.t > b.t) ? 1 : 0);
			});

			// determine max timestamp to build Psych sections
			var maxTimeMs = 0.0;
			for (n in rawNotes)
			{
				var nt:Float = n.t != null ? Std.parseFloat(Std.string(n.t)) : 0.0;
				var nl:Float = n.l != null ? Std.parseFloat(Std.string(n.l)) : 0.0;
				if (nt + nl > maxTimeMs) maxTimeMs = nt + nl;
			}
			for (ev in rawEvents)
			{
				var et:Float = ev.t != null ? Std.parseFloat(Std.string(ev.t)) : 0.0;
				if (et > maxTimeMs) maxTimeMs = et;
			}
			maxTimeMs += 2000.0;

			var sections:Array<SwagSection> = [];
			var curTime = 0.0;
			var curBpm:Float = startBpm;
			var prevBpm:Float = startBpm;
			var secRanges:Array<{start:Float, end:Float, sec:SwagSection}> = [];

			var camIdx = 0;
			var curCamTarget = 1; // V-Slice starts camera on dad (char 1) before first FocusCamera event
			var safety = 0;
			while (curTime < maxTimeMs && safety < 2000)
			{
				safety++;
				for (tc in timeChanges)
				{
					var tcTime:Float = tc.t != null ? Std.parseFloat(Std.string(tc.t)) : 0.0;
					var tcBpm:Float = tc.bpm != null ? Std.parseFloat(Std.string(tc.bpm)) : curBpm;
					if (tcTime <= curTime + 5.0 && tcBpm > 0)
						curBpm = tcBpm;
				}
				while (camIdx < cameraChanges.length && cameraChanges[camIdx].t <= curTime + 25.0)
				{
					curCamTarget = cameraChanges[camIdx].target;
					camIdx++;
				}

				var secDurMs = (60000.0 / curBpm) * 4.0;
				var isChangedBpm = (Math.abs(curBpm - prevBpm) > 0.01);
				prevBpm = curBpm;

				var sec:SwagSection = {
					sectionNotes: [],
					sectionBeats: 4,
					mustHitSection: (curCamTarget != 1),
					altAnim: false,
					gfSection: false,
					gfCamera: (curCamTarget == 2),
					bpm: curBpm,
					changeBPM: isChangedBpm
				};
				sections.push(sec);
				secRanges.push({start: curTime, end: curTime + secDurMs, sec: sec});
				curTime += secDurMs;
			}

			// bucket notes into sections (V-Slice lane 0..3 = BF, 4..7 = dad matches psych_v1 directly)
			for (n in rawNotes)
			{
				var nt:Float = n.t != null ? Std.parseFloat(Std.string(n.t)) : 0.0;
				var nd:Int = n.d != null ? Std.int(n.d) : 0;
				var nl:Float = n.l != null ? Std.parseFloat(Std.string(n.l)) : 0.0;
				var nk:String = (n.k != null) ? Std.string(n.k) : '';
				if (nk == 'mom' || nk == 'alt') nk = 'Alt Animation';
				else if (nk == 'noanim') nk = 'No Animation';
				else if (nk == 'gf') nk = 'GF Sing';

				var targetSec:SwagSection = sections[sections.length - 1];
				for (r in secRanges)
				{
					if (nt >= r.start - 5.0 && nt < r.end)
					{
						targetSec = r.sec;
						break;
					}
				}
				var hasParams:Bool = (n.p != null && Std.isOfType(n.p, Array) && (cast n.p:Array<Dynamic>).length > 0);
				if (hasParams)
					targetSec.sectionNotes.push([nt, nd, nl, nk, n.p]);
				else if (nk.length > 0)
					targetSec.sectionNotes.push([nt, nd, nl, nk]);
				else
					targetSec.sectionNotes.push([nt, nd, nl]);
			}

			if (outMeta != null) outMeta.path = chartPath;
			var result:SwagSong = {
				song: songName,
				notes: sections,
				events: convertedEvents,
				bpm: startBpm,
				needsVoices: true,
				speed: scrollSpeed,
				offset: 0.0,
				player1: p1,
				player2: p2,
				gfVersion: gfVer,
				stage: stageId,
				format: 'psych_v1',
				mania: 3
			};
			if (activeNoteStyle == 'pixel')
				StageData.forceNextDirectory = '';
			trace('[VSliceModCompat] Converted V-Slice chart "$songName" ($diffKey) from $chartPath');
			return result;
		}
		catch (e:Dynamic)
		{
			trace('[VSliceModCompat] Chart conversion failed ($chartPath): $e');
		}
		#end
		return null;
	}

	public static function isAltInstrumentalVariation(?modBaseDir:String, songSlug:String, varTag:String):Bool
	{
		if (songSlug == null || varTag == null) return false;
		var resolved:String = resolveSongSlug(songSlug);
		var slug:String = (resolved != null && resolved.length > 0) ? resolved : Paths.formatToSongPath(songSlug);
		var varLow = varTag.trim().toLowerCase();
		if (varLow.length == 0 || varLow == 'default' || varLow == 'easy' || varLow == 'normal' || varLow == 'hard'
			|| varLow == 'erect' || varLow == 'nightmare')
			return false;

		var modKey:String = (modBaseDir != null && modBaseDir.length > 0) ? modBaseDir : Mods.currentModDirectory;
		var cacheKey = '$modKey::$slug::$varLow';
		if (_altInstVarCache.exists(cacheKey))
			return _altInstVarCache.get(cacheKey);

		var result = false;
		#if (MODS_ALLOWED && sys)
		inline function checkScriptText(txt:String):Bool
		{
			if (txt == null) return false;
			return txt.indexOf('listAltInstrumentalIds') != -1
				&& (txt.indexOf("'" + varLow + "'") != -1 || txt.indexOf('"' + varLow + '"') != -1);
		}

		if (modBaseDir != null && modBaseDir.length > 0)
		{
			for (sp in ['', 'shared/', 'preload/'])
			{
				for (ext in ['.hxc', '.hx'])
				{
					var spath = modBaseDir + sp + 'scripts/songs/' + slug + ext;
					if (FileSystem.exists(spath))
					{
						try { if (checkScriptText(File.getContent(spath))) { result = true; break; } } catch (_:Dynamic) {}
					}
				}
				if (result) break;
			}
		}
		else
		{
			for (ext in ['.hxc', '.hx'])
			{
				var spath:String = findInActiveMods('scripts/songs/$slug$ext');
				if (spath != null && FileSystem.exists(spath))
				{
					try { if (checkScriptText(File.getContent(spath))) { result = true; break; } } catch (_:Dynamic) {}
				}
			}
		}

		if (!result && varLow == 'legacy')
		{
			var varMetaPath:String = (modBaseDir != null && modBaseDir.length > 0)
				? resolveSongFileInMod(modBaseDir, slug, '-metadata-$varLow.json')
				: findSongInActiveMods('$slug/$slug-metadata-$varLow.json');
			if (varMetaPath != null && FileSystem.exists(varMetaPath))
			{
				try
				{
					var vm:Dynamic = Json.parse(File.getContent(varMetaPath));
					var instId:String = (vm != null && vm.playData != null && vm.playData.characters != null && vm.playData.characters.instrumental != null)
						? Std.string(vm.playData.characters.instrumental).toLowerCase().trim() : '';
					if (instId == varLow)
						result = true;
				}
				catch (_:Dynamic) {}
			}
		}
		#end
		_altInstVarCache.set(cacheKey, result);
		return result;
	}

	static function detectModFreeplayVoiceTweaks(folder:String):{songs:Map<String, {label:String, labels:Array<String>, idByLabel:Map<String, String>}>}
	{
		var modKey:String = (folder != null) ? folder.trim() : Mods.currentModDirectory;
		if (modKey == null) modKey = '';
		if (_voiceTrackTweaksCache.exists(modKey))
			return cast _voiceTrackTweaksCache.get(modKey);

		var songMap:Map<String, {label:String, labels:Array<String>, idByLabel:Map<String, String>}> = new Map();
		#if (MODS_ALLOWED && sys)
		var roots:Array<String> = [];
		if (modKey.length > 0)
		{
			roots.push(Paths.mods(modKey + '/scripts/modules'));
			roots.push(Paths.mods(modKey + '/shared/scripts/modules'));
		}
		function scanDir(dir:String, depth:Int)
		{
			if (depth > 4 || !FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return;
			try
			{
				for (entry in Mods.readSortedDirectory(dir))
				{
					var full = dir + '/' + entry;
					if (FileSystem.isDirectory(full))
						scanDir(full, depth + 1);
					else if (entry.toLowerCase().endsWith('.hxc') || entry.toLowerCase().endsWith('.hx'))
					{
						var txt = File.getContent(full);
						if (txt.indexOf('VOICE TRACK') != -1 && txt.indexOf('instrumentalIds') != -1)
						{
							// dynamically detect any mod module replacing freeplay's INSTRUMENTAL label with VOICE TRACK
							var slugRx:EReg = ~/(?:songId|data\.id)\s*==\s*["']([a-z0-9_-]+)["']/gi;
							var pos = 0;
							while (slugRx.matchSub(txt, pos))
							{
								var matchedSlug = slugRx.matched(1).toLowerCase().trim();
								if (matchedSlug.length > 0 && !songMap.exists(matchedSlug))
								{
									var labelMatch:EReg = ~/\[["']([^"']*)["']\s*,\s*["']([^"']+)["']\]/;
									var altLbl:String = labelMatch.match(txt) ? labelMatch.matched(2).trim() : 'Alt';
									if (altLbl.length == 0) altLbl = 'Alt';
									var idMap:Map<String, String> = new Map();
									idMap.set(altLbl.toLowerCase(), '');
									idMap.set('default', 'legacy');
									songMap.set(matchedSlug, {
										label: 'VOICE TRACK',
										labels: [altLbl, 'Default'],
										idByLabel: idMap
									});
								}
								var mp = slugRx.matchedPos();
								pos = mp.pos + mp.len;
							}
						}
					}
				}
			}
			catch (_:Dynamic) {}
		}
		for (r in roots) scanDir(r, 0);
		#end
		var res = {songs: songMap};
		_voiceTrackTweaksCache.set(modKey, res);
		return res;
	}

	static function hasAnyVoicesPostfixInSong(slug:String, suffixLow:String):Bool
	{
		#if (MODS_ALLOWED && sys)
		for (baseDir in getActiveModRoots())
		{
			for (aRoot in ['songs/', 'gameplay/songs/'])
			{
			var audioDir = baseDir + aRoot + slug;
			if (FileSystem.exists(audioDir) && FileSystem.isDirectory(audioDir))
			{
				try
				{
					for (fn in FileSystem.readDirectory(audioDir))
					{
						var fl:String = fn.toLowerCase();
						if (fl.startsWith('voices-') && fl.endsWith(suffixLow))
							return true;
					}
				}
				catch (_:Dynamic) {}
			}
			}
		}
		#end
		return false;
	}

	static function getCustomVoiceTrackConfig(folder:String, slug:String, activeVarLow:String):{label:String, labels:Array<String>, idByLabel:Map<String, String>}
	{
		if (activeVarLow != null && activeVarLow.length > 0)
			return null;
		#if (MODS_ALLOWED && sys)
		var tweaks = detectModFreeplayVoiceTweaks(folder);
		if (tweaks != null && tweaks.songs != null && tweaks.songs.exists(slug))
		{
			var hasLegacyFiles:Bool = (findAudioInActiveMods('$slug/Inst-legacy.ogg') != null
				|| findSongInActiveMods('$slug/$slug-chart-legacy.json') != null
				|| hasAnyVoicesPostfixInSong(slug, '-legacy.ogg'));
			if (hasLegacyFiles)
				return tweaks.songs.get(slug);
		}
		#end
		return null;
	}

	static final _WEEKEND1_SONGS:Array<String> = ['darnell', 'lit-up', '2hot', 'blazin'];
	static final _BASE_BF_MIX_SONGS:Array<String> = ['darnell', 'lit-up'];
	static final _BASE_PICO_MIX_SONGS:Array<String> = [
		'bopeebo', 'fresh', 'dad-battle', 'dadbattle',
		'spookeez', 'south',
		'pico', 'philly-nice', 'blammed',
		'cocoa', 'eggnog',
		'senpai', 'roses',
		'ugh', 'guns', 'stress'
	];
	static final _BASE_BF_SONGS:Array<String> = [
		'tutorial', 'bopeebo', 'fresh', 'dad-battle', 'dadbattle',
		'spookeez', 'south', 'monster',
		'pico', 'philly-nice', 'blammed',
		'satin-panties', 'high', 'milf',
		'cocoa', 'eggnog', 'winter-horrorland',
		'senpai', 'roses', 'thorns',
		'ugh', 'guns', 'stress', 'spaghetti'
	];

	public static function getBaseSongDefaultVoiceTrackLabel(songName:String):String
	{
		if (songName == null) return null;
		var slug = Paths.formatToSongPath(songName);
		if (_WEEKEND1_SONGS.contains(slug)) return 'Pico';
		if (_BASE_BF_SONGS.contains(slug)) return 'BF';
		return null;
	}

	public static function hasBuiltInPicoMix(songName:String):Bool
	{
		if (songName == null) return false;
		var slug = Paths.formatToSongPath(songName);
		if (!_BASE_PICO_MIX_SONGS.contains(slug)) return false;
		var cands:Array<String> = [slug];
		if (slug == 'dad-battle') cands.push('dadbattle');
		else if (slug == 'dadbattle') cands.push('dad-battle');
		for (c in cands)
		{
			var pHard:String = Paths.json('$c/$c-pico-hard');
			var pNorm:String = Paths.json('$c/$c-pico');
			#if sys
			if (FileSystem.exists(pHard) || FileSystem.exists(pNorm)) return true;
			#end
			if (lime.utils.Assets.exists(pHard) || lime.utils.Assets.exists(pNorm)) return true;
		}
		return false;
	}

	public static function hasBuiltInBfMix(songName:String):Bool
	{
		if (songName == null) return false;
		var slug = Paths.formatToSongPath(songName);
		if (!_BASE_BF_MIX_SONGS.contains(slug)) return false;
		var pHard:String = Paths.json('$slug/$slug-bf-hard');
		var pNorm:String = Paths.json('$slug/$slug-bf');
		#if sys
		if (FileSystem.exists(pHard) || FileSystem.exists(pNorm)) return true;
		#end
		if (lime.utils.Assets.exists(pHard) || lime.utils.Assets.exists(pNorm)) return true;
		return false;
	}

	public static function shouldAlwaysShowVoiceTrack(folder:String, songName:String):Bool
	{
		if (folder != null && folder.trim().length > 0) return false;
		return getBaseSongDefaultVoiceTrackLabel(songName) != null;
	}

	static function formatVoiceTrackDisplayName(varId:String, ?modBaseDir:String):String
	{
		if (varId == null) return 'Default';
		var clean = varId.trim().toLowerCase();
		if (clean.length == 0 || clean == 'default') return 'Default';
		if (clean == 'bf' || clean == 'boyfriend') return 'BF';
		if (clean == 'gf' || clean == 'girlfriend') return 'GF';
		if (clean == 'pico') return 'Pico';
		if (clean == 'nene') return 'Nene';
		if (clean == 'darnell') return 'Darnell';

		var cacheKey:String = (modBaseDir != null ? modBaseDir : '') + '|' + clean;
		if (_playerDisplayNameCache.exists(cacheKey))
			return _playerDisplayNameCache.get(cacheKey);

		var pretty = clean.substr(0, 1).toUpperCase() + clean.substr(1);
		#if (MODS_ALLOWED && sys)
		if (modBaseDir != null && modBaseDir.length > 0)
		{
			for (sp in ['', 'shared/', 'preload/'])
			{
				var pj = modBaseDir + sp + 'data/players/' + clean + '.json';
				if (FileSystem.exists(pj))
				{
					try
					{
						var parsed:Dynamic = Json.parse(File.getContent(pj));
						if (parsed != null && parsed.name != null && Std.string(parsed.name).trim().length > 0)
						{
							var nm:String = Std.string(parsed.name).trim();
							if (nm.toLowerCase() == 'boyfriend') nm = 'BF';
							else if (nm.toLowerCase() == 'girlfriend') nm = 'GF';
							pretty = nm;
						}
					}
					catch (_:Dynamic) {}
					break;
				}
			}
		}
		#end
		_playerDisplayNameCache.set(cacheKey, pretty);
		return pretty;
	}

	static function readVariationDifficultiesFromJson(metaPath:String, chartPath:String):Array<String>
	{
		var out:Array<String> = [];
		#if sys
		if (metaPath != null && FileSystem.exists(metaPath))
		{
			try
			{
				var mj:Dynamic = Json.parse(File.getContent(metaPath));
				if (mj != null && mj.playData != null && mj.playData.difficulties != null && Std.isOfType(mj.playData.difficulties, Array))
				{
					for (d in (cast mj.playData.difficulties : Array<Dynamic>))
					{
						var ds:String = Std.string(d).trim();
						if (ds.length > 0)
						{
							var cap:String = capitalizeDifficulty(ds);
							if (!out.contains(cap)) out.push(cap);
						}
					}
				}
			}
			catch (_:Dynamic) {}
		}
		if (out.length == 0 && chartPath != null && FileSystem.exists(chartPath))
		{
			try
			{
				var cj:Dynamic = Json.parse(File.getContent(chartPath));
				if (cj != null && cj.notes != null)
				{
					var order:Array<String> = ['easy', 'normal', 'hard', 'erect', 'nightmare'];
					for (k in order)
						if (Reflect.hasField(cj.notes, k))
						{
							var cap:String = capitalizeDifficulty(k);
							if (!out.contains(cap)) out.push(cap);
						}
					for (k in Reflect.fields(cj.notes))
					{
						var cap:String = capitalizeDifficulty(k);
						if (!out.contains(cap)) out.push(cap);
					}
				}
			}
			catch (_:Dynamic) {}
		}
		#end
		return out.length > 0 ? out : ['Easy', 'Normal', 'Hard'];
	}

	static function collectVSliceVariationEntries(folder:String, songName:String):Array<{label:String, id:String, overlayMod:String, difficulties:Array<String>, isCharacterTrack:Bool}>
	{
		var cleanFolder:String = (folder != null) ? folder.trim() : '';
		var slug:String = Paths.formatToSongPath(songName != null ? songName : '');
		var cacheKey = cleanFolder + '|' + slug;
		if ((Mods.onlineModCacheRoot == null || Mods.onlineModCacheRoot.length == 0) && _voiceTrackEntriesCache.exists(cacheKey))
			return cast _voiceTrackEntriesCache.get(cacheKey);

		var entries:Array<{label:String, id:String, overlayMod:String, difficulties:Array<String>, isCharacterTrack:Bool}> = [];
		var seenId:Map<String, Bool> = new Map();
		var isBaseSong = (cleanFolder.length == 0);
		var baseDefLabel:String = isBaseSong ? getBaseSongDefaultVoiceTrackLabel(songName) : null;

		if (isBaseSong && baseDefLabel != null)
		{
			entries.push({
				label: baseDefLabel,
				id: '',
				overlayMod: '',
				difficulties: null,
				isCharacterTrack: true
			});
			seenId.set('', true);
			seenId.set(baseDefLabel.toLowerCase(), true);

			if (hasBuiltInPicoMix(songName) && !seenId.exists('pico'))
			{
				entries.push({
					label: 'Pico',
					id: 'pico',
					overlayMod: '',
					difficulties: ['Easy', 'Normal', 'Hard'],
					isCharacterTrack: true
				});
				seenId.set('pico', true);
			}
			if (hasBuiltInBfMix(songName) && !seenId.exists('bf'))
			{
				entries.push({
					label: 'BF',
					id: 'bf',
					overlayMod: '',
					difficulties: ['Easy', 'Normal', 'Hard'],
					isCharacterTrack: true
				});
				seenId.set('bf', true);
			}
		}

		#if (MODS_ALLOWED && sys)
		if (isActive())
		{
			var slugAliases:Array<String> = [slug];
			if (slug == 'dad-battle') slugAliases.push('dadbattle');
			else if (slug == 'dadbattle') slugAliases.push('dad-battle');
			var resolvedS:String = resolveSongSlug(songName);
			if (resolvedS != null && resolvedS.length > 0 && !slugAliases.contains(resolvedS))
				slugAliases.push(resolvedS);

			// determine which mod folders to scan for V-Slice character/variation overlays
			var scanMods:Array<{modName:String, baseDir:String}> = [];
			if (!isBaseSong)
			{
				var mb:String = Paths.mods(cleanFolder + '/');
				if (isVSliceDiskDir(mb))
					scanMods.push({modName: cleanFolder, baseDir: mb});
			}
			else if (Mods.onlineModCacheRoot == null || Mods.onlineModCacheRoot.length == 0)
			{
				var list = Mods.parseList();
				for (enMod in list.enabled)
				{
					var mb:String = Paths.mods(enMod + '/');
					if (isVSliceDiskDir(mb))
						scanMods.push({modName: enMod, baseDir: mb});
				}
			}

			for (sm in scanMods)
			{
				for (sp in ['', 'shared/', 'preload/'])
				{
					for (sa in slugAliases)
					{
						for (sRoot in ['data/songs/', 'gameplay/songs/'])
						{
						var dataDir = sm.baseDir + sp + sRoot + sa;
						if (!FileSystem.exists(dataDir) || !FileSystem.isDirectory(dataDir)) continue;
						try
						{
							var cPref = sa + '-chart-';
							var mPref = sa + '-metadata-';
							var foundVars:Array<String> = [];
							for (fn in FileSystem.readDirectory(dataDir))
							{
								var fl:String = fn.toLowerCase();
								if (!fl.endsWith('.json')) continue;
								var vt:String = null;
								if (fl.startsWith(cPref)) vt = fn.substr(cPref.length, fn.length - cPref.length - 5).trim();
								else if (fl.startsWith(mPref)) vt = fn.substr(mPref.length, fn.length - mPref.length - 5).trim();
								if (vt == null || vt.length == 0) continue;
								var vtl = vt.toLowerCase();
								if (vtl == 'default' || vtl == 'erect' || vtl == 'nightmare' || vtl == 'easy' || vtl == 'normal' || vtl == 'hard')
									continue;
								if (isAltInstrumentalVariation(sm.baseDir, sa, vtl))
									continue;
								if (!foundVars.contains(vtl))
									foundVars.push(vtl);
							}
							foundVars.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
							for (vtl in foundVars)
							{
								var chartP = dataDir + '/' + sa + '-chart-' + vtl + '.json';
								var metaP = dataDir + '/' + sa + '-metadata-' + vtl + '.json';
								if (!FileSystem.exists(chartP)) continue;

								// if this is a non-base V-Slice song and we haven't added a default entry yet, add one first
								if (!isBaseSong && entries.length == 0)
								{
									var baseMetaP = dataDir + '/' + sa + '-metadata.json';
									var defCharLbl = 'Default';
									if (FileSystem.exists(baseMetaP))
									{
										try
										{
											var bmj:Dynamic = Json.parse(File.getContent(baseMetaP));
											var pChar:String = (bmj != null && bmj.playData != null && bmj.playData.characters != null && bmj.playData.characters.player != null)
												? Std.string(bmj.playData.characters.player).trim().toLowerCase() : '';
											if (pChar.startsWith('bf')) defCharLbl = 'BF';
											else if (pChar.startsWith('pico')) defCharLbl = 'Pico';
											else if (pChar.startsWith('gf')) defCharLbl = 'GF';
										}
										catch (_:Dynamic) {}
									}
									entries.push({
										label: defCharLbl,
										id: '',
										overlayMod: '',
										difficulties: null,
										isCharacterTrack: true
									});
									seenId.set('', true);
								}

								var diffs:Array<String> = readVariationDifficultiesFromJson(FileSystem.exists(metaP) ? metaP : null, chartP);
								if (seenId.exists(vtl))
								{
									// mod overrides/extends an existing built-in variation (e.g. adds extra diffs to pico mix)
									for (ex in entries)
									{
										if (ex.id == vtl)
										{
											if (ex.overlayMod == '' && isBaseSong)
											{
												ex.overlayMod = sm.modName;
												ex.difficulties = diffs;
											}
											break;
										}
									}
									continue;
								}
								seenId.set(vtl, true);
								entries.push({
									label: formatVoiceTrackDisplayName(vtl, sm.baseDir),
									id: vtl,
									overlayMod: isBaseSong ? sm.modName : '',
									difficulties: diffs,
									isCharacterTrack: true
								});
							}
						}
						catch (_:Dynamic) {}
						}
					}
				}
			}
		}
		#end

		if (Mods.onlineModCacheRoot == null || Mods.onlineModCacheRoot.length == 0)
			_voiceTrackEntriesCache.set(cacheKey, entries);
		return entries;
	}

	public static function getDifficultiesForVoiceTrack(folder:String, songName:String, ?trackId:String):Array<String>
	{
		var entries = collectVSliceVariationEntries(folder, songName);
		var tid:String = (trackId != null) ? trackId.trim().toLowerCase() : '';
		for (e in entries)
		{
			if (e.id == tid && e.difficulties != null && e.difficulties.length > 0)
				return e.difficulties.copy();
		}
		return null;
	}

	public static function getExtraModDifficultiesForBaseSong(songName:String):Array<String>
	{
		var extra:Array<String> = [];
		#if (MODS_ALLOWED && sys)
		if (!isActive() || (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0))
			return extra;
		var slug:String = Paths.formatToSongPath(songName != null ? songName : '');
		if (slug.length == 0) return extra;
		var slugAliases:Array<String> = [slug];
		if (slug == 'dad-battle') slugAliases.push('dadbattle');
		else if (slug == 'dadbattle') slugAliases.push('dad-battle');

		var list = Mods.parseList();
		for (enMod in list.enabled)
		{
			var mb:String = Paths.mods(enMod + '/');
			if (!isVSliceDiskDir(mb)) continue;
			for (sp in ['', 'shared/', 'preload/'])
			{
				for (sa in slugAliases)
				{
					for (sRoot in ['data/songs/', 'gameplay/songs/'])
					{
					var dataDir = mb + sp + sRoot + sa;
					if (!FileSystem.exists(dataDir) || !FileSystem.isDirectory(dataDir)) continue;
					var baseMeta = dataDir + '/' + sa + '-metadata.json';
					var baseChart = dataDir + '/' + sa + '-chart.json';
					if (FileSystem.exists(baseMeta) || FileSystem.exists(baseChart))
					{
						for (d in readVariationDifficultiesFromJson(FileSystem.exists(baseMeta) ? baseMeta : null, FileSystem.exists(baseChart) ? baseChart : null))
							if (!extra.contains(d)) extra.push(d);
					}
					var erectChart = dataDir + '/' + sa + '-chart-erect.json';
					if (FileSystem.exists(erectChart))
					{
						var erectMeta = dataDir + '/' + sa + '-metadata-erect.json';
						for (d in readVariationDifficultiesFromJson(FileSystem.exists(erectMeta) ? erectMeta : null, erectChart))
							if (!extra.contains(d)) extra.push(d);
					}
					}
				}
			}
		}
		#end
		return extra;
	}

	public static function resolveVoiceTrackOverlayMod(folder:String, songName:String, ?trackLabel:String):String
	{
		var lblLow:String = (trackLabel != null) ? trackLabel.trim().toLowerCase() : '';
		if (lblLow.length == 0) return '';
		var entries = collectVSliceVariationEntries(folder, songName);
		for (e in entries)
		{
			if (e.label.toLowerCase() == lblLow || e.id == lblLow)
				return e.overlayMod != null ? e.overlayMod : '';
		}
		return '';
	}

	public static function resolveInstPathForVoiceTrack(songName:String, ?diffName:String):String
	{
		#if (MODS_ALLOWED && sys)
		if (!isActive()) return null;
		var vt:String = (activeVoiceTrack != null) ? activeVoiceTrack.trim().toLowerCase() : '';
		if (vt.length == 0 || vt == 'default') return null;
		var slug:String = Paths.formatToSongPath(songName != null ? songName : '');
		var cands:Array<String> = [slug];
		if (slug == 'dad-battle') cands.push('dadbattle');
		else if (slug == 'dadbattle') cands.push('dad-battle');
		var resolvedS:String = resolveSongSlug(songName);
		if (resolvedS != null && resolvedS.length > 0 && !cands.contains(resolvedS)) cands.push(resolvedS);
		for (s in cands)
		{
			var hit:String = findAudioInActiveMods('$s/Inst-$vt.ogg');
			if (hit != null && FileSystem.exists(hit)) return hit;
		}
		#end
		return null;
	}

	public static function getVoiceTrackSelectorLabel(folder:String, songName:String, ?diffName:String):String
	{
		var varEntries = collectVSliceVariationEntries(folder, songName);
		if (varEntries.length > 0)
			return 'VOICE TRACK';
		#if (MODS_ALLOWED && sys)
		var prevMod:String = Mods.currentModDirectory;
		if (folder != null) Mods.currentModDirectory = folder;
		var slug:String = resolveSongSlug(songName);
		if (slug == null || slug.length == 0) slug = Paths.formatToSongPath(songName);
		var d:String = (diffName != null) ? Paths.formatToSongPath(diffName) : '';
		var variation:String = (d == 'erect' || d == 'nightmare') ? 'erect' : ((d != 'easy' && d != 'normal' && d != 'hard' && d.length > 0) ? d : '');
		var cfg = getCustomVoiceTrackConfig(folder, slug, variation.toLowerCase());
		Mods.currentModDirectory = prevMod;
		if (cfg != null) return cfg.label;
		#end
		return 'VOICE';
	}

	public static function resolveVoiceTrackId(folder:String, songName:String, ?diffName:String, ?trackLabel:String):String
	{
		var lblLow:String = (trackLabel != null) ? trackLabel.trim().toLowerCase() : '';
		if (lblLow.length == 0) return '';
		var varEntries = collectVSliceVariationEntries(folder, songName);
		for (e in varEntries)
		{
			if (e.label.toLowerCase() == lblLow)
				return e.id;
		}
		#if (MODS_ALLOWED && sys)
		var prevMod:String = Mods.currentModDirectory;
		if (folder != null) Mods.currentModDirectory = folder;
		var slug:String = resolveSongSlug(songName);
		if (slug == null || slug.length == 0) slug = Paths.formatToSongPath(songName);
		var d:String = (diffName != null) ? Paths.formatToSongPath(diffName) : '';
		var variation:String = (d == 'erect' || d == 'nightmare') ? 'erect' : ((d != 'easy' && d != 'normal' && d != 'hard' && d.length > 0) ? d : '');
		var cfg = getCustomVoiceTrackConfig(folder, slug, variation.toLowerCase());
		Mods.currentModDirectory = prevMod;
		if (cfg != null && cfg.idByLabel.exists(lblLow))
			return cfg.idByLabel.get(lblLow);
		#end
		return (lblLow == 'default') ? '' : lblLow;
	}

	public static function hasDifficultyChart(songSlug:String, diffSlug:String):Bool
	{
		if (!isActive()) return false;
		#if (MODS_ALLOWED && sys)
		var resolved:String = resolveSongSlug(songSlug);
		var cleanSlug:String = (resolved != null && resolved.length > 0) ? resolved : Paths.formatToSongPath(songSlug);
		var d = Paths.formatToSongPath(diffSlug);
		if (d == 'erect' || d == 'nightmare')
		{
			var p:String = findSongInActiveMods('$cleanSlug/$cleanSlug-chart-erect.json');
			if (p != null)
			{
				try
				{
					var j:Dynamic = Json.parse(File.getContent(p));
					return j != null && j.notes != null && Reflect.hasField(j.notes, d);
				}
				catch (_:Dynamic) {}
				return true;
			}
			return false;
		}
		if (isAltInstrumentalVariation(null, cleanSlug, d))
			return false;
		if (d != 'easy' && d != 'normal' && d != 'hard' && d.length > 0)
		{
			if (findSongInActiveMods('$cleanSlug/$cleanSlug-chart-$d.json') != null)
				return true;
			var basePath:String = findSongInActiveMods('$cleanSlug/$cleanSlug-chart.json');
			if (basePath != null)
			{
				try
				{
					var bj:Dynamic = Json.parse(File.getContent(basePath));
					return bj != null && bj.notes != null && Reflect.hasField(bj.notes, d);
				}
				catch (_:Dynamic) {}
			}
			return false;
		}
		return findSongInActiveMods('$cleanSlug/$cleanSlug-chart.json') != null;
		#else
		return false;
		#end
	}

	public static function getAvailableVoiceTracks(folder:String, songName:String, ?diffName:String):Array<String>
	{
		var fCacheKey:String = (folder != null ? folder.trim() : '') + '|' + (songName != null ? songName : '') + '|' + (diffName != null ? diffName : '');
		if ((Mods.onlineModCacheRoot == null || Mods.onlineModCacheRoot.length == 0) && _voiceTracksCache.exists(fCacheKey))
			return _voiceTracksCache.get(fCacheKey).copy();

		var varEntries = collectVSliceVariationEntries(folder, songName);
		if (varEntries.length > 0)
		{
			var vLabels:Array<String> = [for (e in varEntries) e.label];
			if (Mods.onlineModCacheRoot == null || Mods.onlineModCacheRoot.length == 0)
				_voiceTracksCache.set(fCacheKey, vLabels.copy());
			return vLabels;
		}

		var tracks:Array<String> = ['Default'];
		var seen:Map<String, Bool> = ['default' => true];

		#if (MODS_ALLOWED && sys)
		var prevMod:String = Mods.currentModDirectory;
		if (folder != null) Mods.currentModDirectory = folder;

		var slug:String = resolveSongSlug(songName);
		if (slug == null || slug.length == 0) slug = Paths.formatToSongPath(songName);

		var d:String = (diffName != null) ? Paths.formatToSongPath(diffName) : '';
		var variation:String = (d == 'erect' || d == 'nightmare') ? 'erect' : ((d != 'easy' && d != 'normal' && d != 'hard' && d.length > 0) ? d : '');
		var activeVarLow = variation.toLowerCase();

		var customCfg = getCustomVoiceTrackConfig(folder, slug, activeVarLow);
		if (customCfg != null && customCfg.labels != null && customCfg.labels.length > 0)
		{
			Mods.currentModDirectory = prevMod;
			if (Mods.onlineModCacheRoot == null || Mods.onlineModCacheRoot.length == 0)
				_voiceTracksCache.set(fCacheKey, customCfg.labels.copy());
			return customCfg.labels.copy();
		}

		var variationTags:Map<String, Bool> = ['erect' => true, 'nightmare' => true];
		inline function addTrack(raw:String)
		{
			if (raw == null) return;
			var t:String = raw.trim();
			var tl:String = t.toLowerCase();
			if (tl.length == 0 || tl == 'default' || tl == 'easy' || tl == 'normal' || tl == 'hard') return;
			if (tl == activeVarLow || (variationTags.exists(tl) && !isAltInstrumentalVariation(null, slug, tl))) return;
			if (!seen.exists(tl))
			{
				seen.set(tl, true);
				tracks.push(t.substr(0, 1).toUpperCase() + t.substr(1));
			}
		}

		var knownChars:Map<String, Bool> = [
			'bf' => true, 'boyfriend' => true, 'dad' => true, 'gf' => true,
			'player' => true, 'opponent' => true
		];

		var modDirs:Array<String> = [];
		inline function addModDir(p:String)
		{
			if (p != null && p.length > 0 && !modDirs.contains(p) && FileSystem.exists(p))
				modDirs.push(p);
		}
		if (folder != null && folder.trim().length > 0)
		{
			addModDir(Paths.mods(folder.trim() + '/'));
			addModDir(Paths.mods(folder.trim() + '/shared/'));
			addModDir(Paths.mods(folder.trim() + '/preload/'));
		}
		else
		{
			var mf:String = findSongInActiveMods('$slug/$slug-metadata.json');
			if (mf != null)
			{
				var idx:Int = mf.indexOf('data/songs/');
				if (idx < 0) idx = mf.indexOf('gameplay/songs/');
				if (idx > 0) addModDir(mf.substr(0, idx));
			}
		}

		// register non-alt song variations so their Voices-<char>-<var>.ogg don't leak into base difficulties
		for (baseDir in modDirs)
		{
			for (sRoot in ['data/songs/', 'gameplay/songs/'])
			{
			var dataDir = baseDir + sRoot + slug;
			if (FileSystem.exists(dataDir) && FileSystem.isDirectory(dataDir))
			{
				try
				{
					var cPrefix = slug + '-chart-';
					var mPrefix = slug + '-metadata-';
					for (fn in FileSystem.readDirectory(dataDir))
					{
						var fl:String = fn.toLowerCase();
						if (!fl.endsWith('.json')) continue;
						var vTag:String = null;
						if (fl.startsWith(cPrefix)) vTag = fl.substr(cPrefix.length, fl.length - cPrefix.length - 5);
						else if (fl.startsWith(mPrefix)) vTag = fl.substr(mPrefix.length, fl.length - mPrefix.length - 5);
						if (vTag != null && vTag.length > 0 && !isAltInstrumentalVariation(null, slug, vTag))
							variationTags.set(vTag, true);
					}
				}
				catch (_:Dynamic) {}
			}
			}
		}

		var metaCandidates:Array<String> = [];
		if (variation.length > 0)
		{
			metaCandidates.push('data/songs/$slug/$slug-metadata-$variation.json');
			metaCandidates.push('gameplay/songs/$slug/$slug-metadata-$variation.json');
		}
		metaCandidates.push('data/songs/$slug/$slug-metadata.json');
		metaCandidates.push('gameplay/songs/$slug/$slug-metadata.json');
		for (mc in metaCandidates)
		{
			var mp:String = findInActiveMods(mc);
			if (mp != null && FileSystem.exists(mp))
			{
				try
				{
					var mj:Dynamic = Json.parse(File.getContent(mp));
					if (mj != null && mj.playData != null && mj.playData.songVariations != null && Std.isOfType(mj.playData.songVariations, Array))
					{
						for (sv in (cast mj.playData.songVariations : Array<Dynamic>))
						{
							var svLow = Std.string(sv).toLowerCase().trim();
							if (svLow.length > 0 && !isAltInstrumentalVariation(null, slug, svLow))
								variationTags.set(svLow, true);
						}
					}
					if (mj != null && mj.offsets != null && mj.offsets.altVocals != null)
					{
						for (k in Reflect.fields(mj.offsets.altVocals))
						{
							var av:Dynamic = Reflect.field(mj.offsets.altVocals, k);
							if (Std.isOfType(av, Array))
							{
								for (entry in (cast av : Array<Dynamic>)) addTrack(Std.string(entry));
							}
							else
							{
								addTrack(k);
							}
						}
					}
					if (mj != null && mj.playData != null)
					{
						var pd:Dynamic = mj.playData;
						if (pd.voiceTracks != null && Std.isOfType(pd.voiceTracks, Array))
							for (v in (cast pd.voiceTracks : Array<Dynamic>))
								addTrack(Std.string(v));
						if (pd.characters != null)
						{
							inline function regChar(v:Dynamic)
							{
								if (v == null) return;
								if (Std.isOfType(v, Array))
								{
									for (it in (cast v : Array<Dynamic>))
										if (it != null) knownChars.set(Std.string(it).toLowerCase().trim(), true);
								}
								else
								{
									knownChars.set(Std.string(v).toLowerCase().trim(), true);
								}
							}
							regChar(pd.characters.player);
							regChar(pd.characters.opponent);
							regChar(pd.characters.playerVocals);
							regChar(pd.characters.opponentVocals);
							if (pd.characters.altVocals != null)
							{
								if (Std.isOfType(pd.characters.altVocals, Array))
									for (v in (cast pd.characters.altVocals : Array<Dynamic>)) addTrack(Std.string(v));
								else
									for (k in Reflect.fields(pd.characters.altVocals))
									{
										var av2:Dynamic = Reflect.field(pd.characters.altVocals, k);
										if (Std.isOfType(av2, Array))
											for (entry in (cast av2 : Array<Dynamic>)) addTrack(Std.string(entry));
										else
											addTrack(k);
									}
							}
							if (pd.characters.altInstrumentals != null && Std.isOfType(pd.characters.altInstrumentals, Array))
								for (v in (cast pd.characters.altInstrumentals : Array<Dynamic>)) addTrack(Std.string(v));
						}
					}
				}
				catch (_:Dynamic) {}
			}
		}

		var kcSorted:Array<String> = [for (k in knownChars.keys()) k];
		kcSorted.sort(function(a:String, b:String):Int return b.length - a.length);

		for (baseDir in modDirs)
		{
			for (aRoot in ['songs/', 'gameplay/songs/'])
			{
			var audioDir = baseDir + aRoot + slug;
			if (FileSystem.exists(audioDir) && FileSystem.isDirectory(audioDir))
			{
				try
				{
					for (fn in FileSystem.readDirectory(audioDir))
					{
						var fl:String = fn.toLowerCase();
						if (!fl.startsWith('voices-') || !fl.endsWith('.ogg')) continue;
						var rest:String = fn.substr(7, fn.length - 11); // after "Voices-" before ".ogg"
						var restLow = rest.toLowerCase();
						if (restLow.length == 0 || knownChars.exists(restLow) || restLow == activeVarLow || variationTags.exists(restLow)) continue;
						if (restLow == 'player' || restLow == 'opponent' || restLow == 'easy' || restLow == 'normal' || restLow == 'hard') continue;

						var matchedCharPrefix = false;
						for (kc in kcSorted)
						{
							if (restLow.startsWith(kc + '-') && restLow.length > kc.length + 1)
							{
								var tag = rest.substr(kc.length + 1);
								var tagLow = tag.toLowerCase();
								if (!knownChars.exists(tagLow) && tagLow != activeVarLow && (!variationTags.exists(tagLow) || isAltInstrumentalVariation(null, slug, tagLow)))
									addTrack(tag);
								matchedCharPrefix = true;
								break;
							}
						}
						if (!matchedCharPrefix)
						{
							var lastDash:Int = rest.lastIndexOf('-');
							if (lastDash > 0)
							{
								var tail = rest.substr(lastDash + 1);
								var tailLow = tail.toLowerCase();
								if (!knownChars.exists(tailLow) && tailLow != activeVarLow && (!variationTags.exists(tailLow) || isAltInstrumentalVariation(null, slug, tailLow)))
									addTrack(tail);
							}
							else
							{
								addTrack(rest);
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}
			}
		}

		Mods.currentModDirectory = prevMod;
		#end
		if (Mods.onlineModCacheRoot == null || Mods.onlineModCacheRoot.length == 0)
			_voiceTracksCache.set(fCacheKey, tracks.copy());
		return tracks;
	}

	public static function resolveAudio(song:String, isInst:Bool, postfix:String, diff:String):Sound
	{
		if (!isActive()) return null;
		#if (MODS_ALLOWED && sys)
		var slugCandidates:Array<String> = [];
		inline function addSlugCand(s:String)
		{
			if (s != null)
			{
				var t = s.trim();
				if (t.length > 0 && !slugCandidates.contains(t))
					slugCandidates.push(t);
			}
		}
		var hasActiveVSliceSong:Bool = (activeSongSlug != null && activeSongSlug.length > 0);
		if (hasActiveVSliceSong)
		{
			addSlugCand(activeSongSlug);
			addSlugCand(resolveSongSlug(song));
			addSlugCand(Paths.formatToSongPath(song));
			addSlugCand(song);
			addSlugCand(Song.loadedSongName);
			addSlugCand(resolveSongSlug(Song.loadedSongName));
		}
		else
		{
			// always honor the chart's own SONG.song audio folder before Song.loadedSongName (bopeebo)
			addSlugCand(Paths.formatToSongPath(song));
			addSlugCand(song);
			addSlugCand(resolveSongSlug(song));
			addSlugCand(Song.loadedSongName);
			addSlugCand(resolveSongSlug(Song.loadedSongName));
		}

		var d:String = (diff != null) ? Paths.formatToSongPath(diff) : '';
		var variation:String = (d == 'erect' || d == 'nightmare') ? 'erect' : ((d != 'easy' && d != 'normal' && d != 'hard') ? d : '');
		var voiceTrack:String = (activeVoiceTrack != null) ? activeVoiceTrack.trim() : '';
		var voiceTrackLow = voiceTrack.toLowerCase();
		if (voiceTrackLow == 'default') voiceTrackLow = '';
		var wantsUnpostfixedVoices:Bool = (postfix == null || postfix.trim().length == 0);

		var candidates:Array<String> = [];
		inline function addCand(c:String)
		{
			if (c != null && !candidates.contains(c)) candidates.push(c);
		}

		for (slug in slugCandidates)
		{
			if (isInst)
			{
				if (voiceTrackLow.length > 0)
				{
					addCand('songs/$slug/Inst-$voiceTrack.ogg');
					addCand('songs/$slug/Inst-$voiceTrackLow.ogg');
				}
				if (variation.length > 0) addCand('songs/$slug/Inst-$variation.ogg');
				addCand('songs/$slug/Inst.ogg');
			}
			else
			{
				var pfList:Array<String> = [];
				inline function addPf(v:String)
				{
					if (v != null && v.trim().length > 0 && !pfList.contains(v))
						pfList.push(v);
				}
				inline function addBasePf(v:String)
				{
					if (v == null) return;
					var trimmedV:String = v.trim();
					var dashIdx:Int = trimmedV.indexOf('-');
					if (dashIdx > 0)
						addPf(trimmedV.substr(0, dashIdx));
				}
				addPf(postfix);

				var effBoyfriendId:String = activeBoyfriendId;
				var effOpponentId:String = activeOpponentId;
				var effPlayerVocals:String = activePlayerVocals;
				var effOpponentVocals:String = activeOpponentVocals;
				if (effBoyfriendId == null || effOpponentId == null || effPlayerVocals == null || effOpponentVocals == null)
				{
					var metaPathRa:String = null;
					if (variation.length > 0) metaPathRa = findSongInActiveMods('$slug/$slug-metadata-$variation.json');
					if (metaPathRa == null && voiceTrackLow.length > 0) metaPathRa = findSongInActiveMods('$slug/$slug-metadata-$voiceTrackLow.json');
					if (metaPathRa == null) metaPathRa = findSongInActiveMods('$slug/$slug-metadata.json');
					if (metaPathRa != null)
					{
						try
						{
							var metaObjRa:Dynamic = Json.parse(File.getContent(metaPathRa));
							var pdRa:Dynamic = (metaObjRa != null && metaObjRa.playData != null) ? metaObjRa.playData : null;
							var charsRa:Dynamic = (pdRa != null) ? pdRa.characters : null;
							if (charsRa != null)
							{
								if (effBoyfriendId == null && charsRa.player != null)
									effBoyfriendId = Std.string(charsRa.player).trim();
								if (effOpponentId == null && charsRa.opponent != null)
									effOpponentId = Std.string(charsRa.opponent).trim();
								if (effPlayerVocals == null && charsRa.playerVocals != null && Std.isOfType(charsRa.playerVocals, Array) && charsRa.playerVocals.length > 0)
									effPlayerVocals = Std.string(charsRa.playerVocals[0]).trim();
								if (effOpponentVocals == null && charsRa.opponentVocals != null && Std.isOfType(charsRa.opponentVocals, Array) && charsRa.opponentVocals.length > 0)
									effOpponentVocals = Std.string(charsRa.opponentVocals[0]).trim();
							}
						}
						catch (_:Dynamic) {}
					}
				}

				var pfLow:String = (postfix != null) ? postfix.toLowerCase().trim() : '';
				var isPlayerRole:Bool = (
					pfLow == 'player'
					|| (effBoyfriendId != null && pfLow == effBoyfriendId.toLowerCase())
					|| (effPlayerVocals != null && pfLow == effPlayerVocals.toLowerCase())
				);
				var isOpponentRole:Bool = (
					pfLow == 'opponent'
					|| (effOpponentId != null && pfLow == effOpponentId.toLowerCase())
					|| (effOpponentVocals != null && pfLow == effOpponentVocals.toLowerCase())
				);

				if (isPlayerRole)
				{
					addPf(effPlayerVocals);
					addPf(effBoyfriendId);
					addBasePf(effPlayerVocals);
					addBasePf(effBoyfriendId);
					addPf('player');
					addPf('Player');
				}
				if (isOpponentRole)
				{
					addPf(effOpponentVocals);
					addPf(effOpponentId);
					addBasePf(effOpponentVocals);
					addBasePf(effOpponentId);
					addPf('opponent');
					addPf('Opponent');
				}

				if (voiceTrackLow.length > 0)
				{
					for (pf in pfList)
					{
						addCand('songs/$slug/Voices-$pf-$voiceTrack.ogg');
						addCand('songs/$slug/Voices-$pf-$voiceTrackLow.ogg');
						addCand('songs/$slug/Voices-${pf.toLowerCase()}-$voiceTrackLow.ogg');
					}
					if (wantsUnpostfixedVoices)
					{
						addCand('songs/$slug/Voices-$voiceTrack.ogg');
						addCand('songs/$slug/Voices-$voiceTrackLow.ogg');
					}
				}
				for (pf in pfList)
				{
					if (variation.length > 0) addCand('songs/$slug/Voices-$pf-$variation.ogg');
					addCand('songs/$slug/Voices-$pf.ogg');
					addCand('songs/$slug/Voices-${pf.toLowerCase()}.ogg');
				}
				// Only resolve unpostfixed Voices.ogg when the caller explicitly requested unpostfixed vocals;
				// fall back to postfix = null, preventing another slug's Voices.ogg from hijacking split lookups
				var blockBaseVoicesForMix:Bool = (voiceTrackLow.length > 0 && voiceTrackLow != 'erect' && voiceTrackLow != 'nightmare'
					&& findAudioInActiveMods('$slug/Inst-$voiceTrackLow.ogg') != null);
				if (wantsUnpostfixedVoices && !blockBaseVoicesForMix)
				{
					if (variation.length > 0) addCand('songs/$slug/Voices-$variation.ogg');
					addCand('songs/$slug/Voices.ogg');
				}
			}
		}

		for (rel in candidates)
		{
			var full:String = findInActiveMods(rel);
			if (full == null && rel.startsWith('songs/'))
				full = findInActiveMods('gameplay/' + rel);
			if (full != null)
			{
				if (Paths.isAudioStreamingEnabled())
				{
					var streamedVSlice:Sound = Paths.tryLoadStreamedOggPath(full);
					if (streamedVSlice != null) return streamedVSlice;
				}
				if (!Paths.currentTrackedSounds.exists(full))
				{
					var loadedVSlice:Sound = Paths.safeSoundFromFile(full);
					if (loadedVSlice != null) Paths.currentTrackedSounds.set(full, loadedVSlice);
				}
				if (Paths.currentTrackedSounds.exists(full))
				{
					Paths.localTrackedAssets.push(full);
					return Paths.currentTrackedSounds.get(full);
				}
			}
		}

		// case-insensitive directory fallback & alphanumeric folder match across active mod roots
		var dirCandidates:Array<String> = [];
		for (rel in candidates)
		{
			var slashIdx:Int = rel.lastIndexOf('/');
			var baseFile:String = slashIdx >= 0 ? rel.substr(slashIdx + 1).toLowerCase() : rel.toLowerCase();
			if (!dirCandidates.contains(baseFile))
				dirCandidates.push(baseFile);
		}

		var candidateDirs:Array<String> = [];
		for (slug in slugCandidates)
		{
			var sd = findInActiveMods('songs/$slug');
			if (sd != null && !candidateDirs.contains(sd)) candidateDirs.push(sd);
			var sd2 = findInActiveMods('gameplay/songs/$slug');
			if (sd2 != null && !candidateDirs.contains(sd2)) candidateDirs.push(sd2);
		}
		var targetAlnum:String = normalizeAlnumKey(activeSongSlug != null && activeSongSlug.length > 0 ? activeSongSlug : song);
		var normCacheRoot:String = (Mods.onlineModCacheRoot != null && Mods.onlineModCacheRoot.length > 0) ? Mods.onlineModCacheRoot.replace('\\', '/') : '';
		if (normCacheRoot.length > 0 && !normCacheRoot.endsWith('/')) normCacheRoot += '/';
		var normCurModRoot:String = (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0) ? Paths.mods(Mods.currentModDirectory + '/').replace('\\', '/') : '';
		if (normCurModRoot.length > 0 && !normCurModRoot.endsWith('/')) normCurModRoot += '/';
		var normOverlayRoot:String = (activeVoiceTrackOverlayMod != null && activeVoiceTrackOverlayMod.length > 0) ? Paths.mods(activeVoiceTrackOverlayMod + '/').replace('\\', '/') : '';
		if (normOverlayRoot.length > 0 && !normOverlayRoot.endsWith('/')) normOverlayRoot += '/';
		for (base in getActiveModRoots())
		{
			var isSongOwnRoot:Bool = (normCacheRoot.length > 0 && base == normCacheRoot)
				|| (normCurModRoot.length > 0 && base == normCurModRoot)
				|| (normOverlayRoot.length > 0 && base == normOverlayRoot);
			for (prefix in ['', 'shared/', 'preload/'])
			{
				var songsRoot = base + prefix + 'songs';
				if (!FileSystem.exists(songsRoot) || !FileSystem.isDirectory(songsRoot)) continue;
				var subDirs:Array<String> = [];
				for (dName in FileSystem.readDirectory(songsRoot))
				{
					var fullD = songsRoot + '/' + dName;
					if (!dName.startsWith('.') && FileSystem.isDirectory(fullD))
					{
						subDirs.push(fullD);
						if (targetAlnum.length > 0 && normalizeAlnumKey(dName) == targetAlnum && !candidateDirs.contains(fullD))
							candidateDirs.push(fullD);
					}
				}
				if (hasActiveVSliceSong && isSongOwnRoot && subDirs.length == 1 && !candidateDirs.contains(subDirs[0]))
					candidateDirs.push(subDirs[0]);
			}
		}

		for (songDir in candidateDirs)
		{
			if (songDir != null && FileSystem.exists(songDir) && FileSystem.isDirectory(songDir))
			{
				var files:Array<String> = FileSystem.readDirectory(songDir);
				for (targetLow in dirCandidates)
				{
					for (f in files)
					{
						if (f.toLowerCase() == targetLow)
						{
							var full = songDir + '/' + f;
							if (Paths.isAudioStreamingEnabled())
							{
								var streamedVSliceCi:Sound = Paths.tryLoadStreamedOggPath(full);
								if (streamedVSliceCi != null) return streamedVSliceCi;
							}
							if (!Paths.currentTrackedSounds.exists(full))
							{
								var loadedVSliceCi:Sound = Paths.safeSoundFromFile(full);
								if (loadedVSliceCi != null) Paths.currentTrackedSounds.set(full, loadedVSliceCi);
							}
							if (Paths.currentTrackedSounds.exists(full))
							{
								Paths.localTrackedAssets.push(full);
								return Paths.currentTrackedSounds.get(full);
							}
						}
					}
				}
				// role-disambiguation fallback when metadata leaves playerVocals/opponentVocals empty
				// (e.g. Voices-gfplayer-gf.ogg + Voices-pico-gf.ogg while player == "GF_V3")
				if (!isInst && !wantsUnpostfixedVoices && voiceTrackLow.length > 0)
				{
					var pfLowFallback:String = (postfix != null) ? postfix.toLowerCase().trim() : '';
					var wantPlayer:Bool = (pfLowFallback == 'player'
						|| (activeBoyfriendId != null && pfLowFallback == activeBoyfriendId.toLowerCase())
						|| (activePlayerVocals != null && pfLowFallback == activePlayerVocals.toLowerCase()));
					var wantOpponent:Bool = (pfLowFallback == 'opponent'
						|| (activeOpponentId != null && pfLowFallback == activeOpponentId.toLowerCase())
						|| (activeOpponentVocals != null && pfLowFallback == activeOpponentVocals.toLowerCase()));
					if (wantPlayer != wantOpponent)
					{
						var otherTokens:Array<String> = [];
						inline function addOther(v:String)
						{
							if (v == null) return;
							var t:String = v.trim().toLowerCase();
							if (t.length == 0) return;
							if (!otherTokens.contains(t)) otherTokens.push(t);
							var dash:Int = t.indexOf('-');
							if (dash > 0)
							{
								var b:String = t.substr(0, dash);
								if (!otherTokens.contains(b)) otherTokens.push(b);
							}
						}
						if (wantPlayer)
						{
							addOther(activeOpponentVocals);
							addOther(activeOpponentId);
							addOther('opponent');
						}
						else
						{
							addOther(activePlayerVocals);
							addOther(activeBoyfriendId);
							addOther('player');
						}
						var vtEnd = '-' + voiceTrackLow + '.ogg';
						for (f in files)
						{
							var fl:String = f.toLowerCase();
							if (!fl.startsWith('voices-') || !fl.endsWith(vtEnd)) continue;
							var mid = fl.substr(7, fl.length - 7 - vtEnd.length);
							if (mid.length == 0 || otherTokens.contains(mid)) continue;
							var full = songDir + '/' + f;
							if (Paths.isAudioStreamingEnabled())
							{
								var streamedFallback:Sound = Paths.tryLoadStreamedOggPath(full);
								if (streamedFallback != null) return streamedFallback;
							}
							if (!Paths.currentTrackedSounds.exists(full))
							{
								var loadedFallback:Sound = Paths.safeSoundFromFile(full);
								if (loadedFallback != null) Paths.currentTrackedSounds.set(full, loadedFallback);
							}
							if (Paths.currentTrackedSounds.exists(full))
							{
								Paths.localTrackedAssets.push(full);
								return Paths.currentTrackedSounds.get(full);
							}
						}
					}
				}
			}
		}
		#end
		return null;
	}

	public static function applyCharacterMergePatches(charName:String, baseJson:Dynamic):Void
	{
		#if (MODS_ALLOWED && sys)
		if (!isActive() || charName == null || charName.length == 0 || baseJson == null) return;
		if (baseJson.isVSliceChar == true) return;
		if (baseJson.animations == null || !Std.isOfType(baseJson.animations, Array)) return;
		var baseAnims:Array<Dynamic> = cast baseJson.animations;

		function readSubMetrics(xmlTxt:String, prefix:String, wantLast:Bool):{w:Int, h:Int, fx:Int, fy:Int}
		{
			var found:{w:Int, h:Int, fx:Int, fy:Int} = null;
			if (xmlTxt == null || xmlTxt.length == 0 || prefix == null || prefix.length == 0) return null;
			try
			{
				var doc = Xml.parse(xmlTxt).firstElement();
				if (doc == null) return null;
				for (node in doc.elementsNamed('SubTexture'))
				{
					var n:String = node.get('name');
					if (n != null && n.startsWith(prefix))
					{
						var sw:Null<Int> = Std.parseInt(node.get('width'));
						var sh:Null<Int> = Std.parseInt(node.get('height'));
						var sfx:Null<Int> = node.exists('frameX') ? Std.parseInt(node.get('frameX')) : 0;
						var sfy:Null<Int> = node.exists('frameY') ? Std.parseInt(node.get('frameY')) : 0;
						found = {w: sw != null ? sw : 0, h: sh != null ? sh : 0, fx: sfx != null ? sfx : 0, fy: sfy != null ? sfy : 0};
						if (!wantLast) return found;
					}
				}
			}
			catch (_:Dynamic) {}
			return found;
		}

		var baseIdleM:{w:Int, h:Int, fx:Int, fy:Int} = null;
		var baseIdleOx:Float = 0.0;
		var baseIdleOy:Float = 0.0;
		var baseImgs:Array<String> = (baseJson.image != null) ? [for (s in Std.string(baseJson.image).split(',')) s.trim()] : [];
		if (baseImgs.length > 0 && baseImgs[0].length > 0)
		{
			var baseXmlPath:String = Paths.getPath('images/' + baseImgs[0] + '.xml', TEXT);
			if (Paths.anyExists(baseXmlPath, TEXT))
			{
				var baseIdlePref:String = null;
				for (ba in baseAnims)
				{
					if (ba != null && ba.anim != null && Std.string(ba.anim) == 'idle')
					{
						baseIdlePref = ba.name != null ? Std.string(ba.name) : null;
						if (ba.offsets != null && Std.isOfType(ba.offsets, Array) && ba.offsets.length >= 2)
						{
							var bx:Float = Std.parseFloat(Std.string(ba.offsets[0]));
							var by:Float = Std.parseFloat(Std.string(ba.offsets[1]));
							if (!Math.isNaN(bx)) baseIdleOx = bx;
							if (!Math.isNaN(by)) baseIdleOy = by;
						}
						break;
					}
				}
				if (baseIdlePref != null && baseIdlePref.length > 0)
					baseIdleM = readSubMetrics(Paths.readText(baseXmlPath), baseIdlePref, true);
			}
		}

		var patchPaths:Array<String> = [];
		for (root in getActiveModRoots())
		{
			for (sp in ['', 'shared/', 'preload/'])
			{
				for (rel in ['_merge/gameplay/characters/$charName/$charName.json', '_merge/data/characters/$charName.json'])
				{
					var cand:String = root + sp + rel;
					if (FileSystem.exists(cand) && !FileSystem.isDirectory(cand) && !patchPaths.contains(cand))
						patchPaths.push(cand);
				}
			}
		}
		if (patchPaths.length == 0) return;

		for (pp in patchPaths)
		{
			try
			{
				var ops:Dynamic = Json.parse(File.getContent(pp));
				if (ops == null || !Std.isOfType(ops, Array)) continue;
				var opArr:Array<Dynamic> = cast ops;

				var shiftX:Float = 0.0;
				var shiftY:Float = 0.0;
				if (baseIdleM != null && baseIdleM.w > 0 && baseIdleM.h > 0)
				{
					for (op in opArr)
					{
						if (op == null || Std.string(op.op) != 'add' || Std.string(op.path) != '/animations/-' || op.value == null) continue;
						var v:Dynamic = op.value;
						var rawSub:Dynamic = v.assetPath != null ? v.assetPath : v.asset;
						if (rawSub == null || v.prefix == null) continue;
						var subImg:String = stripLibraryPrefix(Std.string(rawSub));
						var subXmlPath:String = findImageInActiveMods('$subImg.xml');
						if (subXmlPath == null) continue;
						var sm = readSubMetrics(File.getContent(subXmlPath), Std.string(v.prefix), false);
						if (sm != null && sm.w == baseIdleM.w && sm.h == baseIdleM.h)
						{
							var mOx:Float = 0.0;
							var mOy:Float = 0.0;
							if (v.offsets != null && Std.isOfType(v.offsets, Array) && v.offsets.length >= 2)
							{
								var px:Float = Std.parseFloat(Std.string(v.offsets[0]));
								var py:Float = Std.parseFloat(Std.string(v.offsets[1]));
								if (!Math.isNaN(px)) mOx = px;
								if (!Math.isNaN(py)) mOy = py;
							}
							shiftX = (-sm.fx - mOx) - (-baseIdleM.fx - baseIdleOx);
							shiftY = (-sm.fy - mOy) - (-baseIdleM.fy - baseIdleOy);
							break;
						}
					}
				}

				for (op in opArr)
				{
					if (op == null || Std.string(op.op) != 'add' || Std.string(op.path) != '/animations/-' || op.value == null) continue;
					var v:Dynamic = op.value;
					if (v.name == null) continue;
					var rawSub:Dynamic = v.assetPath != null ? v.assetPath : v.asset;
					var subImg:String = (rawSub != null) ? stripLibraryPrefix(Std.string(rawSub)) : null;
					if (subImg == null || subImg.length == 0) continue;
					if (findImageInActiveMods('$subImg.png') == null) continue;
					if (!baseImgs.contains(subImg))
					{
						baseImgs.push(subImg);
						baseJson.image = baseImgs.join(',');
					}
					var ox:Float = 0.0;
					var oy:Float = 0.0;
					if (v.offsets != null && Std.isOfType(v.offsets, Array) && v.offsets.length >= 2)
					{
						var rx:Float = Std.parseFloat(Std.string(v.offsets[0]));
						var ry:Float = Std.parseFloat(Std.string(v.offsets[1]));
						if (!Math.isNaN(rx)) ox = rx;
						if (!Math.isNaN(ry)) oy = ry;
					}
					var idxs:Array<Int> = [];
					if (v.frameIndices != null && Std.isOfType(v.frameIndices, Array))
						idxs = [for (idx in (cast v.frameIndices : Array<Dynamic>)) Std.int(idx)];
					var aname:String = Std.string(v.name);
					for (bi in 0...baseAnims.length)
						if (baseAnims[bi] != null && Std.string(baseAnims[bi].anim) == aname) { baseAnims.splice(bi, 1); break; }
					baseAnims.push({
						anim: aname,
						name: v.prefix != null ? Std.string(v.prefix) : '',
						fps: v.frameRate != null ? Std.int(v.frameRate) : 24,
						loop: v.looped == true,
						indices: idxs,
						offsets: [Std.int(Math.round(ox + shiftX)), Std.int(Math.round(oy + shiftY))]
					});
				}
			}
			catch (_:Dynamic) {}
		}
		#end
	}

	public static function tryLoadCharacterJson(charName:String):Dynamic
	{
		if (!isActive()) return null;
		#if (MODS_ALLOWED && sys)
		var path:String = findInActiveMods('data/characters/$charName.json');
		if (path == null) path = findInActiveMods('gameplay/characters/$charName/$charName.json');
		if (path == null) return null;

		try
		{
			var vj:Dynamic = Json.parse(File.getContent(path));
			if (vj == null) return null;

			var atlasAnimCache:Map<String, {labels:Map<String, Bool>, symbols:Array<String>}> = new Map();
			function atlasHasAnimName(relAtlas:String, animPrefix:String):Bool
			{
				if (relAtlas == null || relAtlas.length == 0 || animPrefix == null || animPrefix.length == 0) return false;
				var info = atlasAnimCache.get(relAtlas);
				if (info == null)
				{
					info = {labels: new Map(), symbols: []};
					try
					{
						var animFile:String = findImageInActiveMods('$relAtlas/Animation.json');
						if (animFile == null)
						{
							var assetAnim:String = Paths.getPath('images/$relAtlas/Animation.json', TEXT);
							if (Paths.anyExists(assetAnim, TEXT)) animFile = assetAnim;
						}
						var rawTxt:String = (animFile != null) ? (FileSystem.exists(animFile) ? File.getContent(animFile) : Paths.readText(animFile)) : null;
						if (rawTxt != null && rawTxt.length > 0)
						{
							var aj:Dynamic = Json.parse(rawTxt);
							var layers:Dynamic = (aj != null && aj.AN != null && aj.AN.TL != null) ? aj.AN.TL.L : null;
							if (layers != null && Std.isOfType(layers, Array))
							{
								for (ly in (cast layers : Array<Dynamic>))
								{
									if (ly == null || ly.FR == null || !Std.isOfType(ly.FR, Array)) continue;
									for (fr in (cast ly.FR : Array<Dynamic>))
										if (fr != null && fr.N != null)
											info.labels.set(Std.string(fr.N), true);
								}
							}
							var syms:Dynamic = (aj != null && aj.SD != null) ? aj.SD.S : null;
							if (syms != null && Std.isOfType(syms, Array))
							{
								for (sy in (cast syms : Array<Dynamic>))
									if (sy != null && sy.SN != null)
										info.symbols.push(Std.string(sy.SN));
							}
						}
					}
					catch (_:Dynamic) {}
					atlasAnimCache.set(relAtlas, info);
				}
				if (info.labels.exists(animPrefix)) return true;
				for (sn in info.symbols)
					if (sn == animPrefix || sn.startsWith(animPrefix)) return true;
				return false;
			}

			var imgPath:String = vj.assetPath != null ? stripLibraryPrefix(Std.string(vj.assetPath)) : 'characters/BOYFRIEND';
			var lowImg = imgPath.toLowerCase();
			if (lowImg == 'characters/bf' || lowImg.startsWith('characters/bf/'))
			{
				var altPath = 'characters/bfNew';
				if (findInActiveMods('images/$altPath/Animation.json') != null)
					imgPath = altPath;
				else if (findInActiveMods('images/$imgPath.png') == null && findInActiveMods('images/$imgPath/Animation.json') == null)
				{
					// prefer bundled official V-Slice BF animate atlas (characters/bf-vslice) so V-Slice BF mods
					// (e.g. bf-qt) keep exact V-Slice bounds, global offsets, and MultiAnimateAtlas parity
					var vsliceBfAnim:String = Paths.getPath('images/characters/bf-vslice/Animation.json', TEXT);
					if (Paths.anyExists(vsliceBfAnim, TEXT))
						imgPath = 'characters/bf-vslice';
				}
			}
			// if a V-Slice mod wraps a base-game V-Slice atlas
			// that doesn't ship in the mod itself or base game, fall back to psych's built-in character JSON (Sparrow) instead of a 16x16 Flixel logo
			if (findImageInActiveMods('$imgPath.png') == null
				&& findImageInActiveMods('$imgPath/Animation.json') == null
				&& !Paths.anyExists(Paths.getPath('images/$imgPath/Animation.json', TEXT)))
			{
				var lowImg = imgPath.toLowerCase();
				var baseFallbackChar:String = if (lowImg == 'characters/bf' || lowImg.startsWith('characters/bf/')) 'bf'
					else if (lowImg == 'characters/gf' || lowImg.startsWith('characters/gf/')) 'gf'
					else if (lowImg == 'characters/pico' || lowImg.startsWith('characters/pico/')) 'pico-playable'
					else null;
				if (baseFallbackChar != null)
				{
					var basePath:String = Paths.getSharedPath('data/characters/$baseFallbackChar.json');
					if (!Paths.anyExists(basePath)) basePath = Paths.getSharedPath('characters/$baseFallbackChar.json');
					var baseRaw:String = Paths.anyExists(basePath) ? Paths.readText(basePath) : null;
					if (baseRaw != null && baseRaw.length > 2)
					{
						var baseObj:Dynamic = Json.parse(baseRaw);
						if (baseObj != null)
						{
							if (vj.healthIcon != null && vj.healthIcon.id != null)
								baseObj.healthicon = Std.string(vj.healthIcon.id);
							if (vj.cameraOffsets != null && Std.isOfType(vj.cameraOffsets, Array) && vj.cameraOffsets.length >= 2)
							{
								var camOffX:Float = Std.parseFloat(Std.string(vj.cameraOffsets[0]));
								var camOffY:Float = Std.parseFloat(Std.string(vj.cameraOffsets[1]));
								if (Math.isNaN(camOffX)) camOffX = 0.0;
								if (Math.isNaN(camOffY)) camOffY = 0.0;
								// psych's PlayState subtracts boyfriend.cameraPosition[0] for non-VSlice player characters
								var isFlipPlayer = (vj.flipX == true || baseObj.flip_x == true);
								baseObj.camera_position = [isFlipPlayer ? -camOffX : camOffX, camOffY];
							}
							if (vj.animations != null && Std.isOfType(vj.animations, Array) && baseObj.animations != null && Std.isOfType(baseObj.animations, Array))
							{
								var baseAnims:Array<Dynamic> = cast baseObj.animations;
								var existingNames:Map<String, Bool> = new Map();
								for (ba in baseAnims)
									if (ba != null && ba.anim != null) existingNames.set(Std.string(ba.anim), true);
								var lastSubImg:String = null;
								var lastSubIsAtlas = false;
								var lastSubIsSparrow = false;
								var lastSubOffsets:Array<Float> = null;
								for (a in (cast vj.animations : Array<Dynamic>))
								{
									if (a == null || a.name == null) continue;
									var aname = Std.string(a.name);
									var rawSub:Dynamic = a.assetPath != null ? a.assetPath : a.asset;
									var subImg:String = null;
									var hasSubAtlas = false;
									var hasSubSparrow = false;
									var inheritedSubAtlas = false;
									if (rawSub != null)
									{
										subImg = stripLibraryPrefix(Std.string(rawSub));
										hasSubAtlas = (subImg != null && subImg.length > 0 && findImageInActiveMods('$subImg/Animation.json') != null);
										hasSubSparrow = (!hasSubAtlas && subImg != null && subImg.length > 0 && findImageInActiveMods('$subImg.png') != null);
										if (hasSubAtlas || hasSubSparrow)
										{
											lastSubImg = subImg;
											lastSubIsAtlas = hasSubAtlas;
											lastSubIsSparrow = hasSubSparrow;
											lastSubOffsets = null;
											if (a.offsets != null && Std.isOfType(a.offsets, Array) && a.offsets.length >= 2)
											{
												var lox:Float = Std.parseFloat(Std.string(a.offsets[0]));
												var loy:Float = Std.parseFloat(Std.string(a.offsets[1]));
												lastSubOffsets = [Math.isNaN(lox) ? 0.0 : lox, Math.isNaN(loy) ? 0.0 : loy];
											}
										}
									}
									else if (lastSubImg != null)
									{
										if (a.renderType != null)
										{
											var aRt:String = Std.string(a.renderType).toLowerCase().trim();
											if (aRt == 'sparrow' && lastSubIsSparrow)
											{
												subImg = lastSubImg;
												hasSubSparrow = true;
											}
											else if ((aRt == 'animateatlas' || aRt == 'multianimateatlas') && lastSubIsAtlas)
											{
												subImg = lastSubImg;
												hasSubAtlas = true;
												inheritedSubAtlas = true;
											}
										}
										else if (lastSubIsAtlas && a.prefix != null && atlasHasAnimName(lastSubImg, Std.string(a.prefix)))
										{
											subImg = lastSubImg;
											hasSubAtlas = true;
											inheritedSubAtlas = true;
										}
									}
									if (hasSubAtlas || hasSubSparrow)
									{
										var animOffsets:Array<Float> = [0.0, 0.0];
										if (a.offsets != null && Std.isOfType(a.offsets, Array) && a.offsets.length >= 2)
										{
											var ox:Float = Std.parseFloat(Std.string(a.offsets[0]));
											var oy:Float = Std.parseFloat(Std.string(a.offsets[1]));
											animOffsets = [Math.isNaN(ox) ? 0.0 : ox, Math.isNaN(oy) ? 0.0 : oy];
										}
										else if (inheritedSubAtlas && lastSubOffsets != null)
										{
											animOffsets = [lastSubOffsets[0], lastSubOffsets[1]];
										}
										var animIndices:Array<Int> = [];
										if (a.frameIndices != null && Std.isOfType(a.frameIndices, Array))
											animIndices = [for (idx in (cast a.frameIndices : Array<Dynamic>)) Std.int(idx)];
										if (existingNames.exists(aname))
										{
											for (i in 0...baseAnims.length)
												if (baseAnims[i] != null && Std.string(baseAnims[i].anim) == aname) { baseAnims.splice(i, 1); break; }
										}
										var mergedEntry:Dynamic = {
											anim: aname,
											name: a.prefix != null ? Std.string(a.prefix) : '',
											fps: a.frameRate != null ? Std.int(a.frameRate) : 24,
											loop: a.looped == true,
											indices: animIndices,
											offsets: animOffsets
										};
										if (hasSubAtlas)
											mergedEntry.vsliceAssetPath = subImg;
										else
										{
											var baseImgs:Array<String> = (baseObj.image != null) ? Std.string(baseObj.image).split(',') : [];
											if (!baseImgs.contains(subImg))
											{
												baseImgs.push(subImg);
												baseObj.image = baseImgs.join(',');
											}
										}
										baseAnims.push(mergedEntry);
										existingNames.set(aname, true);
									}
								}
							}
							return baseObj;
						}
					}
				}
			}
			var imgPaths:Array<String> = [imgPath];
			var iconId:String = charName;
			if (vj.healthIcon != null && vj.healthIcon.id != null)
				iconId = Std.string(vj.healthIcon.id);

			var posArr:Array<Float> = [0, 0];
			if (vj.offsets != null && Std.isOfType(vj.offsets, Array) && vj.offsets.length >= 2)
				posArr = [Std.parseFloat(Std.string(vj.offsets[0])), Std.parseFloat(Std.string(vj.offsets[1]))];

			var camArr:Array<Float> = [0, 0];
			if (vj.cameraOffsets != null && Std.isOfType(vj.cameraOffsets, Array) && vj.cameraOffsets.length >= 2)
				camArr = [Std.parseFloat(Std.string(vj.cameraOffsets[0])), Std.parseFloat(Std.string(vj.cameraOffsets[1]))];

			var convertedAnims:Array<Dynamic> = [];
			var isRootAtlas:Bool = (findImageInActiveMods('$imgPath/Animation.json') != null
				|| Paths.anyExists(Paths.getPath('images/$imgPath/Animation.json', TEXT)));
			if (vj.animations != null && Std.isOfType(vj.animations, Array))
			{
				var rawAnims:Array<Dynamic> = cast vj.animations;
				var lastSubImg:String = null;
				var lastSubIsAtlas = false;
				var lastSubIsSparrow = false;
				for (a in rawAnims)
				{
					if (a == null) continue;
					var secAtlasPath:String = null;
					var missingExternalAsset = false;
					var rawSub:Dynamic = a.assetPath != null ? a.assetPath : a.asset;
					var aRt:String = (a.renderType != null) ? Std.string(a.renderType).toLowerCase().trim() : '';
					var subImg:String = null;
					var hasSubAtlas = false;
					var hasSubSparrow = false;
					if (rawSub != null)
					{
						subImg = stripLibraryPrefix(Std.string(rawSub));
						if (subImg != null && subImg.length > 0 && subImg != imgPath)
						{
							hasSubAtlas = (findImageInActiveMods('$subImg/Animation.json') != null
								|| Paths.anyExists(Paths.getPath('images/$subImg/Animation.json', TEXT)));
							hasSubSparrow = (!hasSubAtlas && (findImageInActiveMods('$subImg.png') != null
								|| Paths.fileExists('images/$subImg.png', IMAGE)));
							lastSubImg = subImg;
							lastSubIsAtlas = hasSubAtlas;
							lastSubIsSparrow = hasSubSparrow;
						}
						else
						{
							lastSubImg = null;
							lastSubIsAtlas = false;
							lastSubIsSparrow = false;
						}
					}
					else if (lastSubImg != null)
					{
						if (aRt.length > 0)
						{
							if (aRt == 'sparrow' && lastSubIsSparrow)
							{
								subImg = lastSubImg;
								hasSubSparrow = true;
							}
							else if ((aRt == 'animateatlas' || aRt == 'multianimateatlas') && lastSubIsAtlas)
							{
								subImg = lastSubImg;
								hasSubAtlas = true;
							}
						}
						else if (lastSubIsAtlas && a.prefix != null
							&& (!isRootAtlas || !atlasHasAnimName(imgPath, Std.string(a.prefix)))
							&& atlasHasAnimName(lastSubImg, Std.string(a.prefix)))
						{
							subImg = lastSubImg;
							hasSubAtlas = true;
						}
					}

					if (isRootAtlas)
					{
						if (hasSubAtlas && subImg != null)
							secAtlasPath = subImg;
						else if (hasSubSparrow)
							// sparrow-only override on an AnimateAtlas character (e.g. custom game over spritesheet)
							missingExternalAsset = true;
						else if (rawSub != null && subImg != null && subImg != imgPath)
							// external V-Slice base atlas not present: skip so GameOver falls back
							missingExternalAsset = true;
					}
					else if (subImg != null && subImg != imgPath)
					{
						if (hasSubSparrow)
						{
							if (!imgPaths.contains(subImg)) imgPaths.push(subImg);
						}
						else if (hasSubAtlas)
						{
							secAtlasPath = subImg;
						}
						else if (rawSub != null)
						{
							missingExternalAsset = true;
						}
					}
					if (missingExternalAsset) continue;
					var animNameKey:String = a.name != null ? Std.string(a.name) : 'idle';
					var animOffsets:Array<Float> = [0.0, 0.0];
					if (a.offsets != null && Std.isOfType(a.offsets, Array) && a.offsets.length >= 2)
					{
						var ox:Float = Std.parseFloat(Std.string(a.offsets[0]));
						var oy:Float = Std.parseFloat(Std.string(a.offsets[1]));
						animOffsets = [Math.isNaN(ox) ? 0.0 : ox, Math.isNaN(oy) ? 0.0 : oy];
					}
					// CSBFoverGFv1.1 (BF-over-GF on speakers) copied vanilla gf.json's sad/drop70 offset [2, -21]
					// even though its gf sad speaker base sits uncropped (699x593 vs GF dancing beat 703x598)
					if (imgPath.toLowerCase() == 'characters/csbfovergfv1.1'
						&& (animNameKey == 'sad' || animNameKey == 'drop70')
						&& animOffsets[0] == 2 && animOffsets[1] == -21)
					{
						animOffsets = [-4, -4];
					}
					var animIndices:Array<Int> = [];
					if (a.frameIndices != null && Std.isOfType(a.frameIndices, Array))
						animIndices = [for (idx in (cast a.frameIndices : Array<Dynamic>)) Std.int(idx)];
					var animEntry:Dynamic = {
						anim: animNameKey,
						name: a.prefix != null ? Std.string(a.prefix) : '',
						fps: a.frameRate != null ? Std.int(a.frameRate) : 24,
						loop: a.looped == true,
						indices: animIndices,
						offsets: animOffsets
					};
					if (a.animType != null) animEntry.animType = Std.string(a.animType).toLowerCase().trim();
					if (secAtlasPath != null) animEntry.vsliceAssetPath = secAtlasPath;
					convertedAnims.push(animEntry);
				}
			}

			var charScale:Float = (vj.scale != null) ? Std.parseFloat(Std.string(vj.scale)) : 1.0;
			if (Math.isNaN(charScale) || charScale <= 0) charScale = 1.0;

			return {
				animations: convertedAnims,
				image: imgPaths.join(','),
				scale: charScale,
				sing_duration: vj.singTime != null ? Std.parseFloat(Std.string(vj.singTime)) : 4.0,
				healthicon: iconId,
				position: posArr,
				camera_position: camArr,
				flip_x: vj.flipX == true,
				no_antialiasing: vj.isPixel == true,
				healthbar_colors: [161, 161, 161],
				vocals_file: charName,
				isVSliceChar: true
			};
		}
		catch (e:Dynamic)
		{
			trace('[VSliceModCompat] Error converting character $charName: $e');
		}
		#end
		return null;
	}

	static var _rawCharDataCache:Map<String, Dynamic> = new Map();

	public static function buildSparrowDeathCharacterData(charName:String):Dynamic
	{
		#if (MODS_ALLOWED && sys)
		if (charName == null || charName.length == 0) return null;
		var vj:Dynamic = getRawCharacterData(charName);
		if (vj == null || vj.animations == null || !Std.isOfType(vj.animations, Array)) return null;

		var deathAnims:Array<Dynamic> = [];
		var imgPaths:Array<String> = [];
		var hasFirstDeath = false;
		var lastSubImg:String = null;
		var lastSubIsSparrow = false;

		for (a in (cast vj.animations : Array<Dynamic>))
		{
			if (a == null || a.name == null) continue;
			var aname = Std.string(a.name);
			var rawSub:Dynamic = (a.assetPath != null) ? a.assetPath : a.asset;
			var aRt:String = (a.renderType != null) ? Std.string(a.renderType).toLowerCase().trim() : '';
			var subImg:String = null;
			var isSparrow = false;
			if (rawSub != null)
			{
				subImg = stripLibraryPrefix(Std.string(rawSub));
				isSparrow = (subImg != null && subImg.length > 0 && findImageInActiveMods('$subImg.png') != null);
				lastSubImg = subImg;
				lastSubIsSparrow = isSparrow;
			}
			else if (lastSubImg != null && lastSubIsSparrow && (aRt == 'sparrow' || aRt == ''))
			{
				subImg = lastSubImg;
				isSparrow = true;
			}

			var isDeathAnim = (aname == 'firstDeath' || aname == 'deathLoop' || aname == 'deathConfirm'
				|| aname.startsWith('firstDeath-') || aname.startsWith('deathLoop-') || aname.startsWith('deathConfirm-'));
			if (!isDeathAnim || !isSparrow || subImg == null) continue;

			if (!imgPaths.contains(subImg)) imgPaths.push(subImg);
			var animOffsets:Array<Float> = [0.0, 0.0];
			if (a.offsets != null && Std.isOfType(a.offsets, Array) && a.offsets.length >= 2)
			{
				var ox:Float = Std.parseFloat(Std.string(a.offsets[0]));
				var oy:Float = Std.parseFloat(Std.string(a.offsets[1]));
				animOffsets = [Math.isNaN(ox) ? 0.0 : ox, Math.isNaN(oy) ? 0.0 : oy];
			}
			var animIndices:Array<Int> = [];
			if (a.frameIndices != null && Std.isOfType(a.frameIndices, Array))
				animIndices = [for (idx in (cast a.frameIndices : Array<Dynamic>)) Std.int(idx)];
			deathAnims.push({
				anim: aname,
				name: a.prefix != null ? Std.string(a.prefix) : '',
				fps: a.frameRate != null ? Std.int(a.frameRate) : 24,
				loop: a.looped == true,
				indices: animIndices,
				offsets: animOffsets
			});
			if (aname == 'firstDeath') hasFirstDeath = true;
		}

		if (!hasFirstDeath || imgPaths.length == 0) return null;

		var camArr:Array<Float> = [0.0, 0.0];
		if (vj.death != null && vj.death.cameraOffsets != null && Std.isOfType(vj.death.cameraOffsets, Array) && vj.death.cameraOffsets.length >= 2)
		{
			var cx:Float = Std.parseFloat(Std.string(vj.death.cameraOffsets[0]));
			var cy:Float = Std.parseFloat(Std.string(vj.death.cameraOffsets[1]));
			camArr = [Math.isNaN(cx) ? 0.0 : cx, Math.isNaN(cy) ? 0.0 : cy];
		}
		else if (vj.cameraOffsets != null && Std.isOfType(vj.cameraOffsets, Array) && vj.cameraOffsets.length >= 2)
		{
			var cx2:Float = Std.parseFloat(Std.string(vj.cameraOffsets[0]));
			var cy2:Float = Std.parseFloat(Std.string(vj.cameraOffsets[1]));
			camArr = [Math.isNaN(cx2) ? 0.0 : cx2, Math.isNaN(cy2) ? 0.0 : cy2];
		}
		var charScale:Float = (vj.scale != null) ? Std.parseFloat(Std.string(vj.scale)) : 1.0;
		if (Math.isNaN(charScale) || charScale <= 0) charScale = 1.0;

		return {
			animations: deathAnims,
			image: imgPaths.join(','),
			scale: charScale,
			antialiasing: (vj.isPixel != true),
			no_antialiasing: (vj.isPixel == true),
			position: [0.0, 0.0],
			camera_position: camArr,
			flip_x: (vj.flipX == true),
			healthicon: (vj.healthIcon != null && vj.healthIcon.id != null) ? Std.string(vj.healthIcon.id) : 'bf',
			healthbar_colors: [49, 176, 209],
			sing_duration: 4.0,
			vocals_file: ''
		};
		#else
		return null;
		#end
	}

	public static function getRawCharacterData(charName:String):Dynamic
	{
		if (charName != null && _rawCharDataCache.exists(charName))
			return _rawCharDataCache.get(charName);

		var fallback:Dynamic = { animations: [], cameraOffsets: [0.0, 0.0], offsets: [0.0, 0.0], scale: 1.0 };
		#if (MODS_ALLOWED && sys)
		if (charName != null && charName.length > 0)
		{
			var path:String = findInActiveMods('data/characters/$charName.json');
			if (path == null) path = findInActiveMods('gameplay/characters/$charName/$charName.json');
			if (path != null)
			{
				try
				{
					var vj:Dynamic = Json.parse(File.getContent(path));
					if (vj != null)
					{
						if (vj.animations == null) vj.animations = [];
						if (vj.cameraOffsets == null) vj.cameraOffsets = [0.0, 0.0];
						_rawCharDataCache.set(charName, vj);
						return vj;
					}
				}
				catch (_:Dynamic) {}
			}
		}
		#end
		return fallback;
	}

	#if (MODS_ALLOWED && sys && flxanimate)
	public static function loadDiskAnimateAtlas(relDir:String, ?extraModRoot:String = null):{graphic:flixel.graphics.FlxGraphic, spritemap:String, animJson:String}
	{
		if (relDir == null || relDir.length == 0) return null;
		var cands:Array<String> = [relDir];
		if (relDir.startsWith('characters/abot/'))
			cands.push('abot/' + relDir.substr('characters/abot/'.length));

		for (dir in cands)
		{
			var animPath:String = null;
			var smJsonPath:String = null;
			var smPngPath:String = null;
			if (extraModRoot != null && extraModRoot.length > 0)
			{
				for (sub in ['', 'shared/', 'preload/'])
				{
					var apExtra:String = findFileInRootCI(extraModRoot, sub + 'images/' + dir + '/Animation.json');
					if (apExtra != null && FileSystem.exists(apExtra))
					{
						var sjExtra = findFileInRootCI(extraModRoot, sub + 'images/' + dir + '/spritemap1.json');
						var spExtra = findFileInRootCI(extraModRoot, sub + 'images/' + dir + '/spritemap1.png');
						if (sjExtra == null) sjExtra = findFileInRootCI(extraModRoot, sub + 'images/' + dir + '/spritemap.json');
						if (spExtra == null) spExtra = findFileInRootCI(extraModRoot, sub + 'images/' + dir + '/spritemap.png');
						if (sjExtra != null && spExtra != null)
						{
							animPath = apExtra;
							smJsonPath = sjExtra;
							smPngPath = spExtra;
							break;
						}
					}
				}
			}
			if (animPath == null)
				animPath = findInActiveMods('images/' + dir + '/Animation.json');
			if (animPath != null && (smJsonPath == null || smPngPath == null))
			{
				smJsonPath = findInActiveMods('images/' + dir + '/spritemap1.json');
				smPngPath = findInActiveMods('images/' + dir + '/spritemap1.png');
				if (smJsonPath == null) smJsonPath = findInActiveMods('images/' + dir + '/spritemap.json');
				if (smPngPath == null) smPngPath = findInActiveMods('images/' + dir + '/spritemap.png');
			}
			else if (animPath == null)
			{
				var baseRoots:Array<String> = [
					'assets/weekend1/images/' + dir,
					'assets/shared/images/' + dir,
					'assets/full_game/shared/images/' + dir,
					'assets/images/' + dir,
					'weekend1/images/' + dir,
					'shared/images/' + dir,
					'images/' + dir
				];
				for (root in baseRoots)
				{
					var ap = root + '/Animation.json';
					if (FileSystem.exists(ap))
					{
						var sj:String = FileSystem.exists(root + '/spritemap1.json') ? (root + '/spritemap1.json') : (root + '/spritemap.json');
						var sp:String = FileSystem.exists(root + '/spritemap1.png') ? (root + '/spritemap1.png') : (root + '/spritemap.png');
						if (FileSystem.exists(sj) && FileSystem.exists(sp))
						{
							animPath = ap;
							smJsonPath = sj;
							smPngPath = sp;
							break;
						}
					}
				}
			}
			if (animPath != null && smJsonPath != null && smPngPath != null)
			{
				try
				{
					var animText = File.getContent(animPath);
					var smText = File.getContent(smJsonPath);
					var cacheKey = 'vslice_atlas_' + smPngPath;
					var gfx:flixel.graphics.FlxGraphic = Paths.currentTrackedAssets.get(cacheKey);
					if (!Paths.isGraphicValid(gfx))
					{
						var bmp:openfl.display.BitmapData = openfl.display.BitmapData.fromFile(smPngPath);
						if (bmp == null) continue;
						gfx = Paths.cacheBitmap(cacheKey, null, bmp, false, cacheKey);
					}
					else if (!Paths.localTrackedAssets.contains(cacheKey))
					{
						Paths.localTrackedAssets.push(cacheKey);
					}
					if (gfx == null) continue;
					return { graphic: gfx, spritemap: smText, animJson: animText };
				}
				catch (_:Dynamic) {}
			}
			else
			{
				var assetRoots:Array<String> = [
					'assets/weekend1/images/' + dir,
					'assets/shared/images/' + dir,
					'assets/full_game/shared/images/' + dir,
					'assets/images/' + dir
				];
				for (aroot in assetRoots)
				{
					var ap = aroot + '/Animation.json';
					if (!openfl.utils.Assets.exists(ap)) continue;
					var sj:String = openfl.utils.Assets.exists(aroot + '/spritemap1.json') ? (aroot + '/spritemap1.json') : (aroot + '/spritemap.json');
					var sp:String = openfl.utils.Assets.exists(aroot + '/spritemap1.png') ? (aroot + '/spritemap1.png') : (aroot + '/spritemap.png');
					if (openfl.utils.Assets.exists(sj) && openfl.utils.Assets.exists(sp))
					{
						try
						{
							var animText:String = openfl.utils.Assets.getText(ap);
							var smText:String = openfl.utils.Assets.getText(sj);
							if (animText == null || smText == null) continue;
							var cacheKey = 'vslice_atlas_' + sp;
							var gfx:flixel.graphics.FlxGraphic = Paths.currentTrackedAssets.get(cacheKey);
							if (!Paths.isGraphicValid(gfx))
							{
								var bmp:openfl.display.BitmapData = openfl.utils.Assets.getBitmapData(sp, false);
								if (bmp == null) continue;
								gfx = Paths.cacheBitmap(cacheKey, null, bmp, false, cacheKey);
							}
							else if (!Paths.localTrackedAssets.contains(cacheKey))
							{
								Paths.localTrackedAssets.push(cacheKey);
							}
							if (gfx == null) continue;
							return { graphic: gfx, spritemap: smText, animJson: animText };
						}
						catch (_:Dynamic) {}
					}
				}
			}
		}
		return null;
	}
	#else
	public static function loadDiskAnimateAtlas(relDir:String, ?extraModRoot:String = null):{graphic:flixel.graphics.FlxGraphic, spritemap:String, animJson:String}
	{
		return null;
	}
	#end

	static function parseVec2(v:Dynamic, defX:Float, defY:Float):Array<Float>
	{
		if (v == null) return [defX, defY];
		if (Std.isOfType(v, Array))
		{
			var arr:Array<Dynamic> = cast v;
			var x:Float = arr.length >= 1 ? Std.parseFloat(Std.string(arr[0])) : defX;
			var y:Float = arr.length >= 2 ? Std.parseFloat(Std.string(arr[1])) : x;
			return [Math.isNaN(x) ? defX : x, Math.isNaN(y) ? defY : y];
		}
		var single:Float = Std.parseFloat(Std.string(v));
		if (Math.isNaN(single)) return [defX, defY];
		return [single, single];
	}

	public static function tryLoadStageJson(stageName:String):StageFile
	{
		if (!isActive()) return null;
		#if (MODS_ALLOWED && sys)
		var path:String = findInActiveMods('data/stages/$stageName.json');
		if (path == null) path = findInActiveMods('gameplay/stages/$stageName/$stageName.json');
		if (path == null && activeRawStageId != null && activeRawStageId.length > 0 && activeRawStageId != stageName && mapVSliceStage(activeRawStageId) == stageName)
		{
			path = findInActiveMods('data/stages/$activeRawStageId.json');
			if (path == null) path = findInActiveMods('gameplay/stages/$activeRawStageId/$activeRawStageId.json');
		}
		if (path == null) return null;

		try
		{
			var vj:Dynamic = Json.parse(File.getContent(path));
			if (vj == null) return null;

			var zoom:Float = (vj.cameraZoom != null) ? Std.parseFloat(Std.string(vj.cameraZoom)) : 1.0;
			if (Math.isNaN(zoom) || zoom <= 0) zoom = 1.0;

			var chars:Dynamic = vj.characters != null ? vj.characters : {};
			var bfFeet:Array<Float> = parseVec2(chars.bf != null ? chars.bf.position : null, 970, 885);
			var gfFeet:Array<Float> = parseVec2(chars.gf != null ? chars.gf.position : null, 751.5, 787);
			var dadFeet:Array<Float> = parseVec2(chars.dad != null ? chars.dad.position : null, 335, 885);

			var bfScale:Float = extractStageCharFloat(chars.bf, 'scale', 1.0);
			var dadScale:Float = extractStageCharFloat(chars.dad, 'scale', 1.0);
			var gfScale:Float = extractStageCharFloat(chars.gf, 'scale', 1.0);
			if (bfScale <= 0) bfScale = 1.0;
			if (dadScale <= 0) dadScale = 1.0;
			if (gfScale <= 0) gfScale = 1.0;

			var bfAlpha:Float = extractStageCharFloat(chars.bf, 'alpha', 1.0);
			var dadAlpha:Float = extractStageCharFloat(chars.dad, 'alpha', 1.0);
			var gfAlpha:Float = extractStageCharFloat(chars.gf, 'alpha', 1.0);
			var bfAngle:Float = extractStageCharFloat(chars.bf, 'angle', 0.0);
			var dadAngle:Float = extractStageCharFloat(chars.dad, 'angle', 0.0);
			var gfAngle:Float = extractStageCharFloat(chars.gf, 'angle', 0.0);
			var bfScroll:Array<Float> = parseVec2(chars.bf != null ? chars.bf.scroll : null, 1.0, 1.0);
			var dadScroll:Array<Float> = parseVec2(chars.dad != null ? chars.dad.scroll : null, 1.0, 1.0);
			var gfScroll:Array<Float> = parseVec2(chars.gf != null ? chars.gf.scroll : null, 1.0, 1.0);

			activeStageChars.set(stageName, {
				bfPos: bfFeet,
				dadPos: dadFeet,
				gfPos: gfFeet,
				bfCam: extractStageCam(chars.bf, -100.0, -100.0),
				dadCam: extractStageCam(chars.dad, 100.0, -100.0),
				gfCam: extractStageCam(chars.gf, 0.0, 0.0),
				bfScale: bfScale,
				dadScale: dadScale,
				gfScale: gfScale,
				bfAlpha: bfAlpha,
				dadAlpha: dadAlpha,
				gfAlpha: gfAlpha,
				bfAngle: bfAngle,
				dadAngle: dadAngle,
				gfAngle: gfAngle,
				bfScroll: bfScroll,
				dadScroll: dadScroll,
				gfScroll: gfScroll
			});

			var bfPos:Array<Dynamic> = [bfFeet[0] - 220, bfFeet[1] - 785];
			var gfPos:Array<Dynamic> = [gfFeet[0] - 350, gfFeet[1] - 660];
			var dadPos:Array<Dynamic> = [dadFeet[0] - 235, dadFeet[1] - 785];

			var bfZ:Int = (chars.bf != null && chars.bf.zIndex != null) ? Std.int(chars.bf.zIndex) : 300;
			var gfZ:Int = (chars.gf != null && chars.gf.zIndex != null) ? Std.int(chars.gf.zIndex) : 100;
			var dadZ:Int = (chars.dad != null && chars.dad.zIndex != null) ? Std.int(chars.dad.zIndex) : 200;
			activeStageZIndices.set(stageName, {bf: bfZ, dad: dadZ, gf: gfZ});

			var propZMap:Map<String, Int> = new Map();
			activeStagePropZIndices.set(stageName, propZMap);

			var objects:Array<Dynamic> = [];
			if (vj.props != null && Std.isOfType(vj.props, Array))
			{
				var rawProps:Array<Dynamic> = cast vj.props;
				var indexedProps:Array<{p:Dynamic, z:Int, orig:Int}> = [];
				for (idx in 0...rawProps.length)
				{
					var rp:Dynamic = rawProps[idx];
					var rz:Int = (rp != null && rp.zIndex != null) ? Std.int(rp.zIndex) : 0;
					indexedProps.push({p: rp, z: rz, orig: idx});
				}
				indexedProps.sort(function(a, b):Int {
					if (a.z != b.z) return a.z - b.z;
					return a.orig - b.orig;
				});

				var bfInserted = false;
				var gfInserted = false;
				var dadInserted = false;

				for (entry in indexedProps)
				{
					var p:Dynamic = entry.p;
					var pz:Int = entry.z;
					var rawName:String = (p.name != null) ? Std.string(p.name).trim() : '';
					var propName:String = (rawName.length > 0) ? rawName : ('__vslice_prop_' + entry.orig);
					propZMap.set(propName, pz);
					if (!gfInserted && pz >= gfZ) { objects.push({type: 'gfGroup', filters: 3}); gfInserted = true; }
					if (!dadInserted && pz >= dadZ) { objects.push({type: 'dadGroup', filters: 3}); dadInserted = true; }
					if (!bfInserted && pz >= bfZ) { objects.push({type: 'boyfriendGroup', filters: 3}); bfInserted = true; }

					var asset:String = (p.assetPath != null) ? stripLibraryPrefix(Std.string(p.assetPath)) : '';
					var isColorSquare:Bool = asset.startsWith('#');
					var aliasedHenchmen:Bool = false;
					if (!isColorSquare && asset == 'limo/henchmen'
						&& findInActiveMods('images/limo/henchmen.png') == null
						&& !Paths.fileExists('images/limo/henchmen.png', IMAGE)
						&& !Paths.fileExists('images/limo/henchmen.png', IMAGE, false, 'week4')
						&& (Paths.fileExists('images/limo/limoDancer.png', IMAGE) || Paths.fileExists('images/limo/limoDancer.png', IMAGE, false, 'week4')))
					{
						asset = 'limo/limoDancer';
						aliasedHenchmen = true;
					}
					var pos:Array<Float> = parseVec2(p.position, 0.0, 0.0);
					var scl:Array<Float> = parseVec2(p.scale, 1.0, 1.0);
					var scr:Array<Float> = parseVec2(p.scroll, 1.0, 1.0);
					var hasAnims:Bool = (p.animations != null && Std.isOfType(p.animations, Array) && p.animations.length > 0);
					var rawAnimType:String = (p.animType != null) ? Std.string(p.animType).toLowerCase().trim() : '';
					var isAtlas:Bool = !isColorSquare && (
						rawAnimType == 'animateatlas'
						|| rawAnimType == 'textureatlas'
						|| (findImageInActiveMods('$asset.png') == null && findImageInActiveMods('$asset/Animation.json') != null)
					);

					var convAnims:Array<Dynamic> = [];
					if (hasAnims)
					{
						var rAnims:Array<Dynamic> = cast p.animations;
						for (pa in rAnims)
						{
							var prefStr:String = pa.prefix != null ? Std.string(pa.prefix) : '';
							if (aliasedHenchmen && prefStr == 'hench dancing')
								prefStr = 'bg dancer sketch PINK';
							convAnims.push({
								anim: pa.name != null ? Std.string(pa.name) : 'idle',
								name: prefStr,
								fps: pa.frameRate != null ? Std.int(pa.frameRate) : (pa.fps != null ? Std.int(pa.fps) : 24),
								loop: (pa.looped == true || pa.loop == true),
								indices: pa.frameIndices != null ? pa.frameIndices : (pa.indices != null ? pa.indices : []),
								offsets: pa.offsets != null ? pa.offsets : [0, 0]
							});
						}
					}

					var startAnim:String = null;
					if (convAnims.length > 0)
					{
						var wantStart:String = p.startingAnimation != null ? Std.string(p.startingAnimation) : null;
						if (wantStart != null)
						{
							for (ca in convAnims)
								if (ca.anim == wantStart) { startAnim = wantStart; break; }
						}
						if (startAnim == null) startAnim = convAnims[0].anim;

						var dEvery:Int = (p.danceEvery != null) ? Std.int(p.danceEvery) : 0;
						if (dEvery > 0)
						{
							if (!activeStageDancingProps.exists(stageName))
								activeStageDancingProps.set(stageName, []);
							var aNames:Array<String> = [for (ca in convAnims) Std.string(ca.anim)];
							activeStageDancingProps.get(stageName).push({
								name: propName,
								danceEvery: dEvery,
								anims: aNames,
								idx: 0
							});
						}
					}

					var propType:String = isColorSquare ? 'square' : (isAtlas ? 'animateAtlas' : (hasAnims ? 'animatedSprite' : 'sprite'));
					var applyStageMat:Bool = (p.applyStageMatrix == true || (p.atlasSettings != null && p.atlasSettings.applyStageMatrix == true));
					objects.push({
						type: propType,
						filters: 3,
						name: propName,
						x: pos[0],
						y: pos[1],
						image: isColorSquare ? '' : asset,
						scale: scl,
						scroll: scr,
						color: isColorSquare ? asset : (p.color != null ? Std.string(p.color) : 'FFFFFF'),
						alpha: p.alpha != null ? p.alpha : 1.0,
						angle: p.angle != null ? p.angle : 0.0,
						blend: mapVSliceStageBlend(p.blend != null ? Std.string(p.blend) : null),
						flipX: p.flipX == true,
						flipY: p.flipY == true,
						applyStageMatrix: applyStageMat,
						antialiasing: !(p.isPixel == true),
						animations: convAnims,
						firstAnimation: startAnim
					});
				}
				if (!gfInserted) objects.push({type: 'gfGroup', filters: 3});
				if (!dadInserted) objects.push({type: 'dadGroup', filters: 3});
				if (!bfInserted) objects.push({type: 'boyfriendGroup', filters: 3});
			}

			var bfCamRaw:Array<Float> = extractStageCam(chars.bf, -100.0, -100.0);
			var dadCamRaw:Array<Float> = extractStageCam(chars.dad, 100.0, -100.0);
			var gfCamRaw:Array<Float> = extractStageCam(chars.gf, 0.0, 0.0);
			var gfHiddenByStage:Bool = (chars.gf != null && gfAlpha <= 0.001);

			return {
				directory: vj.directory != null ? stripLibraryPrefix(Std.string(vj.directory)) : '',
				defaultZoom: zoom,
				isPixelStage: (activeNoteStyle == 'pixel' || stageName.toLowerCase().contains('school')),
				stageUI: (activeNoteStyle == 'pixel' || stageName.toLowerCase().contains('school')) ? 'pixel' : 'normal',
				boyfriend: bfPos,
				girlfriend: gfPos,
				opponent: dadPos,
				hide_girlfriend: activeHideGirlfriend || gfHiddenByStage,
				camera_boyfriend: [bfCamRaw[0] + 100.0, bfCamRaw[1] + 100.0],
				camera_opponent: [dadCamRaw[0] - 150.0, dadCamRaw[1] + 100.0],
				camera_girlfriend: gfCamRaw,
				camera_speed: 1.0,
				objects: objects
			};
		}
		catch (e:Dynamic)
		{
			trace('[VSliceModCompat] Error converting stage $stageName: $e');
		}
		#end
		return null;
	}

	static function extractStageCharFloat(c:Dynamic, field:String, defVal:Float):Float
	{
		if (c == null) return defVal;
		var raw:Dynamic = Reflect.field(c, field);
		if (raw == null) return defVal;
		if (Std.isOfType(raw, Array))
		{
			var arr:Array<Dynamic> = cast raw;
			if (arr.length > 0)
			{
				var v:Float = Std.parseFloat(Std.string(arr[0]));
				return Math.isNaN(v) ? defVal : v;
			}
			return defVal;
		}
		var v:Float = Std.parseFloat(Std.string(raw));
		return Math.isNaN(v) ? defVal : v;
	}

	static function extractStageCam(c:Dynamic, defX:Float = 0.0, defY:Float = 0.0):Array<Float>
	{
		if (c != null && c.cameraOffsets != null && Std.isOfType(c.cameraOffsets, Array) && c.cameraOffsets.length >= 2)
		{
			var cx:Float = Std.parseFloat(Std.string(c.cameraOffsets[0]));
			var cy:Float = Std.parseFloat(Std.string(c.cameraOffsets[1]));
			return [Math.isNaN(cx) ? defX : cx, Math.isNaN(cy) ? defY : cy];
		}
		return [defX, defY];
	}

	static function getSourcePackageDirs(?root:String):Array<String>
	{
		var pkgs:Array<String> = [];
		inline function addPkg(p:String)
		{
			if (p == null) return;
			var clean:String = p.trim();
			if (clean.length > 0 && !pkgs.contains(clean))
				pkgs.push(clean);
		}
		addPkg(Mods.currentModDirectory);
		#if (MODS_ALLOWED && sys)
		var rootsToScan:Array<String> = (root != null && root.length > 0) ? [root] : getVSliceScriptRoots();
		for (r in rootsToScan)
		{
			if (r == null || r.length == 0) continue;
			var rNorm = r.replace('\\', '/');
			if (rNorm.endsWith('/')) rNorm = rNorm.substr(0, rNorm.length - 1);
			var folder:String = haxe.io.Path.withoutDirectory(rNorm);
			addPkg(folder);
			var pack = getPolymodPack(folder);
			if (pack != null && pack.id != null)
				addPkg(Std.string(pack.id));
			for (sp in ['', 'shared/', 'preload/'])
			{
				var srcDir = rNorm + '/' + sp + 'source';
				if (FileSystem.exists(srcDir) && FileSystem.isDirectory(srcDir))
				{
					try
					{
						for (entry in FileSystem.readDirectory(srcDir))
						{
							var lowE:String = entry.toLowerCase();
							if (lowE == 'stages' || lowE == 'songs' || lowE == 'characters' || lowE == 'modules' || lowE == 'events' || lowE == 'notekinds')
								continue;
							if (FileSystem.isDirectory(srcDir + '/' + entry))
								addPkg(entry);
						}
					}
					catch (_:Dynamic) {}
				}
			}
		}
		#end
		return pkgs;
	}

	public static function getVSliceStageScript(stageName:String):String
	{
		if (!isActive()) return null;
		if (stageName == null || stageName.length == 0) return null;
		var camelStage = stageName.charAt(0).toUpperCase() + stageName.substr(1);
		var upperStage = stageName.toUpperCase();
		var candidates:Array<String> = [];
		for (pkg in getSourcePackageDirs())
		{
			candidates.push('source/' + pkg + '/stages/' + camelStage + 'Stage.hx');
			candidates.push('source/' + pkg + '/stages/' + upperStage + 'Stage.hx');
			candidates.push('source/' + pkg + '/stages/' + stageName + 'Stage.hx');
			candidates.push('source/' + pkg + '/stages/' + stageName + '.hx');
		}
		for (rel in [
			'source/stages/' + camelStage + 'Stage.hx',
			'source/stages/' + upperStage + 'Stage.hx',
			'source/stages/' + stageName + 'Stage.hx',
			'source/stages/' + stageName + '.hx',
			'data/stages/' + camelStage + 'Stage.hx',
			'data/stages/' + upperStage + 'Stage.hx',
			'data/stages/' + stageName + '.hx',
			'data/stages/' + stageName + '.hxc',
			'stages/' + camelStage + 'Stage.hx',
			'stages/' + upperStage + 'Stage.hx',
			'stages/' + stageName + '.hx',
			'stages/' + stageName + '.hxc',
			'scripts/stages/' + stageName + '.hxc',
			'scripts/stages/' + stageName + '.hx',
			'scripts/stages/' + stageName + 'Stage.hxc',
			'scripts/stages/' + stageName + 'Stage.hx',
			'scripts/stages/' + camelStage + 'Stage.hxc',
			'scripts/stages/' + camelStage + 'Stage.hx',
			'scripts/stages/' + upperStage + 'Stage.hxc',
			'scripts/stages/' + upperStage + 'Stage.hx',
			'gameplay/stages/' + stageName + '/' + stageName + '.hxc',
			'gameplay/stages/' + stageName + '/' + stageName + '.hx'
		])
		{
			candidates.push(rel);
		}
		#if (MODS_ALLOWED && sys)
		for (rel in candidates)
		{
			var found:String = findInVSliceScriptRoots(rel);
			if (found != null) return found;
		}
		var targetLow = stageName.toLowerCase();
		var targetStageLow = targetLow + 'stage';
		for (root in getVSliceScriptRoots())
		{
			var stageRelDirs:Array<String> = [];
			for (pkg in getSourcePackageDirs(root))
				stageRelDirs.push('source/' + pkg + '/stages');
			stageRelDirs.push('source/stages');
			stageRelDirs.push('scripts/stages');
			stageRelDirs.push('stages');
			for (sp in ['', 'shared/', 'preload/'])
			{
				for (relDir in stageRelDirs)
				{
					var dir:String = root + sp + relDir;
					if (FileSystem.exists(dir) && FileSystem.isDirectory(dir))
					{
						var files:Array<String> = [];
						scanForHxFiles(dir, files);
						for (f in files)
						{
							var baseName:String = haxe.io.Path.withoutExtension(haxe.io.Path.withoutDirectory(f)).toLowerCase();
							if (baseName == targetLow || baseName == targetStageLow)
								return f;
						}
					}
				}
			}
		}
		#end
		return null;
	}

	public static function getVSliceCharacterScript(charName:String):String
	{
		if (!isActive()) return null;
		if (charName == null || charName.length == 0) return null;
		var camelChar = charName.charAt(0).toUpperCase() + charName.substr(1);
		var candidates:Array<String> = [];
		for (pkg in getSourcePackageDirs())
		{
			candidates.push('source/' + pkg + '/characters/' + camelChar + 'Character.hx');
			candidates.push('source/' + pkg + '/characters/' + charName + 'Character.hx');
			candidates.push('source/' + pkg + '/characters/' + camelChar + '.hx');
			candidates.push('source/' + pkg + '/characters/' + charName + '.hx');
		}
		for (rel in [
			'source/characters/' + camelChar + 'Character.hx',
			'source/characters/' + charName + 'Character.hx',
			'source/characters/' + camelChar + '.hx',
			'source/characters/' + charName + '.hx',
			'characters/' + charName + '.hx',
			'characters/' + camelChar + '.hx',
			'scripts/characters/' + charName + '.hxc',
			'scripts/characters/' + charName + '.hx',
			'scripts/characters/' + camelChar + '.hxc',
			'scripts/characters/' + camelChar + '.hx',
			'gameplay/characters/' + charName + '/' + charName + '.hxc',
			'gameplay/characters/' + charName + '/' + charName + '.hx'
		])
		{
			candidates.push(rel);
		}
		#if (MODS_ALLOWED && sys)
		for (rel in candidates)
		{
			var found:String = findInVSliceScriptRoots(rel);
			if (found != null) return found;
		}
		for (root in getVSliceScriptRoots())
		{
			var charRelDirs:Array<String> = ['scripts/characters'];
			for (pkg in getSourcePackageDirs(root))
				charRelDirs.push('source/' + pkg + '/characters');
			charRelDirs.push('source/characters');
			charRelDirs.push('characters');
			for (sp in ['', 'shared/', 'preload/'])
			{
				for (relDir in charRelDirs)
				{
					var charDir:String = root + sp + relDir;
					if (FileSystem.exists(charDir) && FileSystem.isDirectory(charDir))
					{
						var files:Array<String> = [];
						scanForHxFiles(charDir, files);
						for (f in files)
						{
							try
							{
								var ids:Array<String> = extractScriptedIds(File.getContent(f));
								if (ids.contains(charName))
									return f;
							}
							catch (_:Dynamic) {}
						}
					}
				}
			}
		}
		#end
		return null;
	}

	public static function getActiveVariationTag():String
	{
		if (activeSongVariation != null && activeSongVariation.trim().length > 0 && activeSongVariation != 'default')
			return activeSongVariation.trim().toLowerCase();
		var diffStr:String = Difficulty.getString(false);
		var diffLow:String = (diffStr != null) ? diffStr.trim().toLowerCase() : '';
		if (diffLow == 'erect' || diffLow == 'nightmare') return 'erect';
		if (diffLow == 'easy' || diffLow == 'normal' || diffLow == 'hard' || diffLow == 'default' || diffLow == '')
			return 'default';
		return diffLow;
	}

	public static function extractScriptedVariation(code:String):String
	{
		if (code == null) return null;
		var varReg = ~/super\s*\(\s*['"][^'"]+['"]\s*,\s*\{[\s\S]*?variation\s*:\s*['"]([^'"]+)['"]/m;
		if (varReg.match(code))
		{
			var v:String = varReg.matched(1);
			if (v != null && v.trim().length > 0)
				return v.trim().toLowerCase();
		}
		return null;
	}

	public static function getVSliceSongScript(songName:String):String
	{
		if (!isActive()) return null;
		if ((songName == null || songName.length == 0) && (activeSongSlug == null || activeSongSlug.length == 0))
			return null;

		var baseKeys:Array<String> = [];
		inline function pushKey(k:String)
		{
			if (k != null)
			{
				var clean:String = k.trim();
				if (clean.length > 0 && !baseKeys.contains(clean))
					baseKeys.push(clean);
			}
		}
		pushKey(activeSongSlug);
		if (songName != null && songName.length > 0)
		{
			pushKey(resolveSongSlug(songName));
			pushKey(Paths.formatToSongPath(songName));
			pushKey(songName);
		}

		var activeVar:String = getActiveVariationTag();
		var varKeys:Array<String> = [];
		if (activeVar != null && activeVar != 'default')
		{
			for (k in baseKeys)
				varKeys.push(k + '-' + activeVar);
		}

		var candidates:Array<String> = [];
		// prioritize variation-specific scripts first (e.g. scripts/songs/blissful-pico.hxc)
		for (vk in varKeys)
		{
			for (rel in ['scripts/songs/' + vk + '.hxc', 'scripts/songs/' + vk + '.hx'])
			{
				if (!candidates.contains(rel)) candidates.push(rel);
			}
		}

		// scan scripts/songs/ for scripted song matching id + active variation before falling back to base
		#if (MODS_ALLOWED && sys)
		for (rel in candidates)
		{
			var foundVar:String = findInVSliceScriptRoots(rel);
			if (foundVar != null) return foundVar;
		}

		var lowerTargets:Array<String> = [for (k in baseKeys) k.toLowerCase()];
		var baseFallbackPath:String = null;
		var matchedVarPath:String = null;
		var songExtRe = ~/\bclass\s+[A-Za-z_][A-Za-z0-9_]*\s+extends\s+(?:[A-Za-z0-9_]+\.)*(?:Song|ScriptedSong)\b/;
		function scanSongDir(dir:String, depth:Int, requireSongExt:Bool, allowSubdirs:Bool = false):Void
		{
			if (matchedVarPath != null || depth > 3 || !FileSystem.exists(dir) || !FileSystem.isDirectory(dir))
				return;
			try
			{
				for (entry in Mods.readSortedDirectory(dir))
				{
					var fullP = dir + '/' + entry;
					if (FileSystem.isDirectory(fullP))
					{
						if (!requireSongExt || allowSubdirs)
							scanSongDir(fullP, depth + 1, requireSongExt, allowSubdirs);
						if (matchedVarPath != null) return;
						continue;
					}
					var lowE:String = entry.toLowerCase();
					if (!lowE.endsWith('.hxc') && !lowE.endsWith('.hx')) continue;
					var rawCode = File.getContent(fullP);
					if (requireSongExt && (rawCode == null || !songExtRe.match(stripCommentsAndStringsSameLength(rawCode))))
						continue;
					for (sid in extractScriptedIds(rawCode))
					{
						if (sid != null && lowerTargets.contains(sid.toLowerCase()))
						{
							var sVar:String = extractScriptedVariation(rawCode);
							if (activeVar != 'default' && sVar == activeVar)
							{
								matchedVarPath = fullP;
								return;
							}
							if ((sVar == null || sVar == 'default') && baseFallbackPath == null)
								baseFallbackPath = fullP;
						}
					}
				}
			}
			catch (_:Dynamic) {}
		}
		for (root in getVSliceScriptRoots())
		{
			for (sp in ['', 'shared/', 'preload/'])
			{
				for (songDirRel in ['scripts/songs', 'scripts', 'gameplay/songs'])
				{
					scanSongDir(root + sp + songDirRel, 0, songDirRel != 'scripts/songs', songDirRel == 'gameplay/songs');
					if (matchedVarPath != null)
						return matchedVarPath;
				}
			}
		}
		if (baseFallbackPath != null)
			return baseFallbackPath;
		#end

		candidates = [];
		var srcPkgs:Array<String> = getSourcePackageDirs();
		for (k in baseKeys)
		{
			var camelK:String = k.charAt(0).toUpperCase() + k.substr(1);
			for (rel in ['scripts/songs/' + k + '.hxc', 'scripts/songs/' + k + '.hx'])
				if (!candidates.contains(rel)) candidates.push(rel);
			for (pkg in srcPkgs)
			{
				for (rel in [
					'source/' + pkg + '/songs/' + camelK + 'Song.hx',
					'source/' + pkg + '/songs/' + k + 'Song.hx',
					'source/' + pkg + '/songs/' + camelK + '.hx',
					'source/' + pkg + '/songs/' + k + '.hx'
				])
					if (!candidates.contains(rel)) candidates.push(rel);
			}
			for (rel in [
				'source/songs/' + camelK + 'Song.hx',
				'source/songs/' + k + 'Song.hx',
				'source/songs/' + camelK + '.hx',
				'source/songs/' + k + '.hx',
				'songs/' + k + '.hx',
				'songs/' + camelK + '.hx'
			])
			{
				if (!candidates.contains(rel)) candidates.push(rel);
			}
		}

		#if (MODS_ALLOWED && sys)
		for (rel in candidates)
		{
			var found:String = findInVSliceScriptRoots(rel);
			if (found != null) return found;
		}
		for (root in getVSliceScriptRoots())
		{
			var songRelDirs:Array<String> = [];
			for (pkg in getSourcePackageDirs(root))
				songRelDirs.push('source/' + pkg + '/songs');
			songRelDirs.push('source/songs');
			for (sp in ['', 'shared/', 'preload/'])
			{
				for (relDir in songRelDirs)
				{
					var sDir:String = root + sp + relDir;
					if (FileSystem.exists(sDir) && FileSystem.isDirectory(sDir))
					{
						var files:Array<String> = [];
						scanForHxFiles(sDir, files);
						for (f in files)
						{
							try
							{
								var ids:Array<String> = extractScriptedIds(File.getContent(f));
								for (k in baseKeys)
									if (ids.contains(k)) return f;
							}
							catch (_:Dynamic) {}
						}
					}
				}
			}
		}
		#end
		return null;
	}

	public static function resolveStageTextureFallback(key:String, ?prevKey:String):flixel.graphics.FlxGraphic
	{
		if (key == null || key.trim().length == 0) return null;
		var clean:String = stripLibraryPrefix(key.trim().replace('\\', '/'));
		if (clean.endsWith('.png')) clean = clean.substr(0, clean.length - 4);

		var g = Paths.image(clean);
		if (g != null) return g;

		if (prevKey != null && prevKey.trim().length > 0)
		{
			var prevClean:String = stripLibraryPrefix(prevKey.trim().replace('\\', '/'));
			if (prevClean.endsWith('.png')) prevClean = prevClean.substr(0, prevClean.length - 4);
			var prevSlash:Int = prevClean.lastIndexOf('/');
			var keySlash:Int = clean.lastIndexOf('/');
			var baseName:String = (keySlash >= 0) ? clean.substr(keySlash + 1) : clean;
			if (prevSlash > 0 && baseName.length > 0)
			{
				var sameDirCand:String = prevClean.substr(0, prevSlash + 1) + baseName;
				if (sameDirCand != clean)
				{
					g = Paths.image(sameDirCand);
					if (g != null) return g;
				}
			}
		}
		return null;
	}

	public static function resolveCustomClassScript(className:String):{path:String, className:String, parentClass:String}
	{
		if (className == null || className.trim().length == 0 || !isActive()) return null;
		#if (MODS_ALLOWED && sys)
		var modKey:String = ((Mods.currentModDirectory != null) ? Mods.currentModDirectory.trim() : '')
			+ '|' + ((activeVoiceTrackOverlayMod != null) ? activeVoiceTrackOverlayMod.trim() : '');
		var map = _customClassCache.get(modKey);
		if (map != null)
		{
			var existing = map.get(className.trim());
			if (existing != null && existing.path != null && existing.path.indexOf('#') != -1 && !_virtualScriptCode.exists(existing.path))
			{
				_customClassCache.remove(modKey);
				map = null;
			}
		}
		if (map == null)
		{
			map = new Map<String, {path:String, className:String, parentClass:String}>();
			var files:Array<{path:String, secondaryOnly:Bool}> = [];
			function scanCustomDir(dir:String, depth:Int, secOnly:Bool)
			{
				if (depth > 5 || !FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return;
				try
				{
					for (entry in Mods.readSortedDirectory(dir))
					{
						var full = dir + '/' + entry;
						var low:String = entry.toLowerCase();
						if (FileSystem.isDirectory(full))
						{
							var isPrimaryDir = (low == 'stages' || low == 'characters' || low == 'songs' || low == 'options' || low == 'weeks');
							scanCustomDir(full, depth + 1, secOnly || isPrimaryDir);
						}
						else if (low.endsWith('.hxc') || low.endsWith('.hx'))
						{
							files.push({path: full, secondaryOnly: secOnly});
						}
					}
				}
				catch (_:Dynamic) {}
			}
			for (root in getVSliceScriptRoots())
			{
				for (sp in ['', 'shared/', 'preload/'])
				{
					scanCustomDir(root + sp + 'scripts', 0, false);
					scanCustomDir(root + sp + 'source', 0, false);
					scanCustomDir(root + sp + 'shaders', 0, false);
					scanCustomDir(root + sp + 'events', 0, false);
					scanCustomDir(root + sp + 'gameplay', 0, false);
					scanCustomDir(root + sp + 'ui', 0, false);
				}
				// General V-Slice fallback: some Polymod mods (e.g. IndieCross) place ScriptedFlxSprite /
				// helper classes (CupBullet.hxc, BendyBoy.hxc, etc.) directly at the mod root.
				if (FileSystem.exists(root) && FileSystem.isDirectory(root))
				{
					try
					{
						for (entry in Mods.readSortedDirectory(root))
						{
							var full = root + entry;
							var low:String = entry.toLowerCase();
							if ((low.endsWith('.hxc') || low.endsWith('.hx')) && !FileSystem.isDirectory(full))
								files.push({path: full, secondaryOnly: true});
						}
					}
					catch (_:Dynamic) {}
				}
			}
			var clsReg = ~/\bclass\s+([A-Za-z_][A-Za-z0-9_]*)(?:\s+extends\s+([A-Za-z0-9_.]+))?/g;
			for (item in files)
			{
				var fp:String = item.path;
				try
				{
					var content = File.getContent(fp);
					var scanContent:String = stripCommentsAndStringsSameLength(content);
					var pos = 0;
					var classIdx = 0;
					var importHeader:String = null;
					while (clsReg.matchSub(scanContent, pos))
					{
						var mp = clsReg.matchedPos();
						var cname = clsReg.matched(1).trim();
						var rawPname:String = clsReg.matched(2);
						var pname:String = (rawPname != null) ? rawPname.trim() : '';
						var pLow = pname.toLowerCase();
						var isInstantiableParent = (pLow.contains('sprite') || pLow.contains('bopper') || pLow.contains('atlas') || pLow.contains('shader') || pLow.contains('substate') || pLow.contains('group'));
						var hasStaticFn = (scanContent.indexOf('static function') >= 0);
						if (classIdx == 0 && (!item.secondaryOnly || isInstantiableParent || hasStaticFn))
						{
							if (cname.length > 0 && !map.exists(cname))
								map.set(cname, {path: fp, className: cname, parentClass: pname});
						}
						else if (classIdx > 0 && cname.length > 0 && !map.exists(cname))
						{
							if (importHeader == null)
							{
								var hdrBuf = new StringBuf();
								for (hl in content.substr(0, mp.pos).split('\n'))
								{
									var ht = hl.trim();
									if (ht.startsWith('import ') || ht.startsWith('using ') || ht.startsWith('package '))
									{
										hdrBuf.add(hl);
										hdrBuf.add('\n');
									}
								}
								importHeader = hdrBuf.toString();
							}
							var openPos:Int = content.indexOf('{', mp.pos + mp.len);
							if (openPos != -1)
							{
								var depth = 0;
								var ci:Int = openPos;
								var endPos:Int = content.length;
								var inLineC = false;
								var inBlockC = false;
								while (ci < content.length)
								{
									var ch:Int = StringTools.fastCodeAt(content, ci);
									if (inLineC)
									{
										if (ch == 10) inLineC = false;
									}
									else if (inBlockC)
									{
										if (ch == 42 && ci + 1 < content.length && StringTools.fastCodeAt(content, ci + 1) == 47)
										{
											inBlockC = false;
											ci++;
										}
									}
									else
									{
										if (ch == 47 && ci + 1 < content.length)
										{
											var nch:Int = StringTools.fastCodeAt(content, ci + 1);
											if (nch == 47) { inLineC = true; ci++; }
											else if (nch == 42) { inBlockC = true; ci++; }
										}
										else if (ch == 123) depth++;
										else if (ch == 125)
										{
											depth--;
											if (depth == 0) { endPos = ci + 1; break; }
										}
									}
									ci++;
								}
								var virtKey = fp + '#' + cname;
								_virtualScriptCode.set(virtKey, importHeader + content.substring(mp.pos, endPos));
								map.set(cname, {path: virtKey, className: cname, parentClass: pname});
							}
						}
						classIdx++;
						pos = mp.pos + mp.len;
					}
				}
				catch (_:Dynamic) {}
			}
			_customClassCache.set(modKey, map);
		}
		if (map.exists(className))
			return map.get(className);
		#end
		return null;
	}

	public static function isNonPlayStateHxcClass(filePath:String):Bool
	{
		#if sys
		if (filePath == null || !FileSystem.exists(filePath)) return false;
		try
		{
			var src = File.getContent(filePath);
			if (src == null || src.length == 0) return false;
			var clean:String = stripCommentsAndStringsSameLength(src);
			var clsRe = ~/\bclass\s+[A-Za-z_][A-Za-z0-9_]*\s+extends\s+([A-Za-z0-9_.]+)/;
			if (clsRe.match(clean))
			{
				var ext:String = clsRe.matched(1);
				var parts:Array<String> = ext.split('.');
				var base:String = parts[parts.length - 1];
				switch (base)
				{
					case 'BackingCard', 'ZSpriteProjected', 'ScriptedZSpriteProjected', 'ZProjectSpriteGroup',
						'FlxSprite', 'FunkinSprite', 'FlxRuntimeShader', 'ScriptedFlxRuntimeShader',
						'PlayableCharacter', 'FreeplayState', 'MainMenuState', 'OptionsState',
						'StoryMenuState', 'ResultsState', 'CharSelectSubState', 'NoteStyle', 'FreeplayStyle',
						'Song', 'ScriptedSong', 'Stage', 'ScriptedStage',
						'BaseCharacter', 'SparrowCharacter', 'MultiSparrowCharacter',
						'AnimateAtlasCharacter', 'MultiAnimateAtlasCharacter',
						'ScriptedCharacter', 'ScriptedBaseCharacter', 'ScriptedSparrowCharacter',
						'ScriptedMultiSparrowCharacter', 'ScriptedAnimateAtlasCharacter',
						'ScriptedMultiAnimateAtlasCharacter',
						'NeneCharacter', 'NeneBaseCharacter', 'PicoPlayerBaseCharacter':
						return true;
					default:
				}
			}
		}
		catch (_:Dynamic) {}
		#end
		return false;
	}

	public static function getVSliceHelperScripts():Array<String>
	{
		var result:Array<String> = [];
		if (!isActive()) return result;
		#if (MODS_ALLOWED && sys)
		var modFolder:String = Mods.currentModDirectory;
		for (root in getVSliceScriptRoots())
		{
			var relDirs:Array<String> = (modFolder != null && modFolder.length > 0)
				? ['source/' + modFolder, 'source', 'scripts/modules', 'scripts/events', 'scripts/notekinds', 'events', 'ui/editors/chart-editor/events', 'gameplay/general', 'gameplay/notekinds']
				: ['source', 'scripts/modules', 'scripts/events', 'scripts/notekinds', 'events', 'ui/editors/chart-editor/events', 'gameplay/general', 'gameplay/notekinds'];
			for (rel in relDirs)
			{
				for (sp in ['', 'shared/', 'preload/'])
				{
					var fullDir:String = root + sp + rel;
					if (FileSystem.exists(fullDir) && FileSystem.isDirectory(fullDir))
						scanForHxFiles(fullDir, result);
				}
			}
			// official funkin polymod discovers extends module / SongEvent / NoteKind scripts in ANY subfolder
			// under scripts/, not only scripts/modules/
			var modListenerRe = ~/\bclass\s+[A-Za-z_][A-Za-z0-9_]*\s+extends\s+(?:[A-Za-z0-9_]+\.)*(?:Module|SongEvent|NoteKind)\b/;
			var nonPlayModuleStateRe = ~/super\s*\([^)]*,\s*\{[^}]*\bstate\s*:\s*([A-Za-z0-9_.]+)[^}]*\}/;
			for (sp in ['', 'shared/', 'preload/'])
			{
				var scriptsDir = root + sp + 'scripts';
				if (FileSystem.exists(scriptsDir) && FileSystem.isDirectory(scriptsDir))
				{
					var extraCandidates:Array<String> = [];
					scanForExtraModuleHxFiles(scriptsDir, extraCandidates);
					for (ep in extraCandidates)
					{
						if (result.contains(ep)) continue;
						try
						{
							var src = File.getContent(ep);
							if (src != null && modListenerRe.match(stripCommentsAndStringsSameLength(src)))
							{
								if (nonPlayModuleStateRe.match(src))
								{
									var targetStateName = nonPlayModuleStateRe.matched(1).trim();
									if (targetStateName != 'PlayState' && !targetStateName.endsWith('.PlayState'))
										continue;
								}
								result.push(ep);
							}
						}
						catch (_:Dynamic) {}
					}
				}
			}
			// General V-Slice fallback: some Polymod mods place shared gameplay Modules (and modOptions seeders)
			// at the mod root instead of scripts/modules/. Auto-discover ONLY root Modules that are either:
			//   (a) explicitly referenced via ModuleHandler.getModule('<id>') by the mod's gameplay scripts, or
			//   (b) pure modOptions default seeders (no FlxG.switchState / video intro side effects).
			try
			{
				var referencedRootIds:Map<String, Bool> = new Map();
				var getModCallRe = ~/getModule\s*\(\s*['"]([A-Za-z0-9_]+)['"]\s*\)/g;
				inline function collectModuleRefsFromFile(fp:String)
				{
					try
					{
						var content:String = File.getContent(fp);
						if (content == null || content.indexOf('getModule') < 0) return;
						var pos:Int = 0;
						while (getModCallRe.matchSub(content, pos))
						{
							referencedRootIds.set(getModCallRe.matched(1), true);
							var mp = getModCallRe.matchedPos();
							pos = mp.pos + mp.len;
						}
					}
					catch (_:Dynamic) {}
				}
				for (existing in result)
					collectModuleRefsFromFile(existing);
				for (sp in ['', 'shared/', 'preload/'])
				{
					for (sub in ['scripts/songs', 'scripts/stages', 'scripts/characters'])
					{
						var gDir:String = root + sp + sub;
						if (!FileSystem.exists(gDir) || !FileSystem.isDirectory(gDir)) continue;
						for (entry in Mods.readSortedDirectory(gDir))
						{
							if (entry.endsWith('.hx') || entry.endsWith('.hxc'))
								collectModuleRefsFromFile(gDir + '/' + entry);
						}
					}
				}
				var rootModExtRe = ~/\bclass\s+[A-Za-z_][A-Za-z0-9_]*\s+extends\s+(?:[A-Za-z0-9_]+\.)*Module\b/;
				if (FileSystem.exists(root) && FileSystem.isDirectory(root))
				{
					for (entry in Mods.readSortedDirectory(root))
					{
						if (!entry.endsWith('.hx') && !entry.endsWith('.hxc')) continue;
						var fp:String = root + entry;
						if (FileSystem.isDirectory(fp) || result.contains(fp)) continue;
						var baseId:String = haxe.io.Path.withoutExtension(entry);
						var isReferenced:Bool = referencedRootIds.exists(baseId);
						try
						{
							var src:String = File.getContent(fp);
							if (src == null) continue;
							var stripped:String = stripCommentsAndStringsSameLength(src);
							if (!rootModExtRe.match(stripped)) continue;
							if (nonPlayModuleStateRe.match(src))
							{
								var targetStateName = nonPlayModuleStateRe.matched(1).trim();
								if (targetStateName != 'PlayState' && !targetStateName.endsWith('.PlayState'))
									continue;
							}
							var isSafeOptionsSeeder:Bool = (!isReferenced
								&& src.indexOf('Save.instance.modOptions') >= 0
								&& stripped.indexOf('FlxG.switchState') < 0
								&& stripped.indexOf('VideoCutscene.play') < 0
								&& stripped.indexOf('new FunkinVideoSprite') < 0);
							if (isReferenced || isSafeOptionsSeeder)
								result.push(fp);
						}
						catch (_:Dynamic) {}
					}
				}
			}
			catch (_:Dynamic) {}
		}
		var nonPlayStateFilterRe = ~/super\s*\([^)]*,\s*\{[^}]*\bstate\s*:\s*([A-Za-z0-9_.]+)[^}]*\}/;
		var filtered:Array<String> = [];
		for (p in result)
		{
			var low:String = p.replace('\\', '/').toLowerCase();
			// keep /options/ modules loaded so ModuleHandler.getModule(...) and default modOptions seeding work in PlayState
			// (OptionsState-only UI hooks like onStateChangeEnd guard Std.isOfType and are never called by PlayState)
			if (low.contains('/classes/') || low.contains('/objects/') || low.endsWith('/sawbladesprite.hxc') || low.endsWith('/speakersprite.hxc'))
				continue;
			if (!low.contains('/options/') && low.contains('/scripts/modules/'))
			{
				try
				{
					var modSrc:String = File.getContent(p);
					if (modSrc != null && nonPlayStateFilterRe.match(modSrc))
					{
						var stName:String = nonPlayStateFilterRe.matched(1).trim();
						if (stName != 'PlayState' && !stName.endsWith('.PlayState') && stName != 'OptionsState' && !stName.endsWith('.OptionsState'))
							continue;
					}
				}
				catch (_:Dynamic) {}
			}
			filtered.push(p);
		}
		result = filtered;
		result.sort(function(a:String, b:String):Int {
			inline function prio(p:String):Int {
				var low:String = p.replace('\\', '/').toLowerCase();
				if (low.contains('/globals/'))
					return low.contains('globalsmodule') ? 0 : 1;
				var fname:String = haxe.io.Path.withoutDirectory(low);
				if (fname.contains('option') || fname.contains('config') || fname.contains('save')) return 2;
				if (low.contains('/classes/')) return 3;
				if (low.contains('/objects/')) return 4;
				return 5;
			}
			var pa:Int = prio(a);
			var pb:Int = prio(b);
			if (pa != pb) return pa - pb;
			return Reflect.compare(a, b);
		});
		#end
		return result;
	}

	public static function isPlayStateScopedModuleFile(path:String):Bool
	{
		#if sys
		if (path == null || path.length == 0) return false;
		var cleanPath:String = path;
		var hashIdx:Int = cleanPath.indexOf('#class_');
		if (hashIdx >= 0) cleanPath = cleanPath.substr(0, hashIdx);
		if (!FileSystem.exists(cleanPath) || FileSystem.isDirectory(cleanPath)) return false;
		try
		{
			var src:String = File.getContent(cleanPath);
			if (src == null) return false;
			var re = ~/super\s*\([^)]*,\s*\{[^}]*\bstate\s*:\s*([A-Za-z0-9_.]+)[^}]*\}/;
			if (re.match(src))
			{
				var stName:String = re.matched(1).trim();
				return stName == 'PlayState' || stName.endsWith('.PlayState');
			}
		}
		catch (_:Dynamic) {}
		#end
		return false;
	}

	static function scanForExtraModuleHxFiles(dir:String, result:Array<String>)
	{
		#if sys
		try {
			var entries = Mods.readSortedDirectory(dir);
			for (e in entries) {
				var full = dir + '/' + e;
				if (FileSystem.isDirectory(full)) {
					var lowE:String = e.toLowerCase();
					if (lowE == 'stages' || lowE == 'characters' || lowE == 'songs' || lowE == 'states'
						|| lowE == 'dialogue' || lowE == 'cutscenes' || lowE == 'levels' || lowE == 'players'
						|| lowE == 'props' || lowE == 'classes' || lowE == 'objects' || lowE == 'options'
						|| lowE == 'modules' || lowE == 'events' || lowE == 'notekinds')
						continue;
					scanForExtraModuleHxFiles(full, result);
				} else if (e.endsWith('.hx') || e.endsWith('.hxc')) {
					if (!result.contains(full))
						result.push(full);
				}
			}
		} catch (_:Dynamic) {}
		#end
	}

	static function scanForHxFiles(dir:String, result:Array<String>)
	{
		#if sys
		try {
			var entries = Mods.readSortedDirectory(dir);
			for (e in entries) {
				var full = dir + '/' + e;
				if (FileSystem.isDirectory(full)) {
					if (!e.endsWith('stages') && !e.endsWith('characters') && !e.endsWith('songs')) {
						scanForHxFiles(full, result);
					}
				} else if (e.endsWith('.hx') || e.endsWith('.hxc')) {
					if (!result.contains(full)) result.push(full);
				}
			}
		} catch (_:Dynamic) {}
		#end
	}

	public static function extractScriptedIds(code:String):Array<String>
	{
		var ids:Array<String> = [];
		if (code == null) return ids;
		var superReg = ~/super\s*\(\s*['"]([^'"]+)['"]/g;
		var pos = 0;
		while (superReg.matchSub(code, pos))
		{
			var id:String = superReg.matched(1);
			if (id != null && id.length > 0 && !ids.contains(id))
				ids.push(id);
			var mPos = superReg.matchedPos();
			pos = mPos.pos + mPos.len;
		}
		return ids;
	}

	public static function getVSliceNoteParam(note:objects.Note, name:String):Dynamic
	{
		if (note == null || name == null || note.extraData == null || !note.extraData.exists('_vsliceParams'))
			return null;
		var raw:Dynamic = note.extraData.get('_vsliceParams');
		if (raw == null || !Std.isOfType(raw, Array)) return null;
		var arr:Array<Dynamic> = cast raw;
		for (p in arr)
		{
			if (p == null) continue;
			var pn:Dynamic = Reflect.hasField(p, 'n') ? Reflect.field(p, 'n') : (Reflect.hasField(p, 'name') ? Reflect.field(p, 'name') : null);
			if (pn != null && Std.string(pn) == name)
				return Reflect.hasField(p, 'v') ? Reflect.field(p, 'v') : (Reflect.hasField(p, 'value') ? Reflect.field(p, 'value') : null);
		}
		return null;
	}

	public static function getOrMakeVSliceNoteData(note:objects.Note):Dynamic
	{
		if (note == null) return null;
		if (note.extraData != null && note.extraData.exists('_vsliceNoteData'))
			return note.extraData.get('_vsliceNoteData');
		var nDir:Int = backend.ManiaUtil.getColorIndex(note.mania, note.noteData);
		var nRawData:Int = (note.mania != 3) ? nDir : note.noteData;
		var nKind:String = (note.noteType != null) ? note.noteType : '';
		var mustHit:Bool = note.mustPress;
		var nTime:Float = note.strumTime;
		var nLen:Float = note.sustainLength;
		var nParams:Dynamic = (note.extraData != null && note.extraData.exists('_vsliceParams')) ? note.extraData.get('_vsliceParams') : [];
		var nd:Dynamic = {
			data: nRawData,
			kind: nKind,
			time: nTime,
			length: nLen,
			params: nParams,
			getParam: function(name:String):Dynamic return getVSliceNoteParam(note, name),
			getDirection: function(?keyCount:Int = 4):Int return nDir,
			getMustHitNote: function(?keyCount:Int = 4):Bool return mustHit,
			getStrumlineIndex: function(?keyCount:Int = 4):Int return mustHit ? 0 : 1
		};
		if (note.extraData != null) note.extraData.set('_vsliceNoteData', nd);
		return nd;
	}

	public static function makeNoteHitEvent(note:objects.Note, isPlayer:Bool):Dynamic
	{
		var nDir:Int = note != null ? backend.ManiaUtil.getColorIndex(note.mania, note.noteData) : 0;
		var nRawData:Int = note != null ? ((note.mania != 3) ? nDir : note.noteData) : 0;
		var nKind:String = (note != null && note.noteType != null) ? note.noteType : '';
		var mustHit:Bool = (note != null) ? note.mustPress : isPlayer;
		var nTime:Float = (note != null) ? note.strumTime : 0.0;
		var nLen:Float = (note != null) ? note.sustainLength : 0.0;
		var nHold:Bool = (note != null) ? note.isSustainNote : false;
		var nd:Dynamic = (note != null) ? getOrMakeVSliceNoteData(note) : {
			data: nRawData,
			kind: nKind,
			time: nTime,
			length: nLen,
			getDirection: function(?keyCount:Int = 4):Int return nDir,
			getMustHitNote: function(?keyCount:Int = 4):Bool return mustHit,
			getStrumlineIndex: function(?keyCount:Int = 4):Int return mustHit ? 0 : 1
		};
		var nHitDiff:Float = (note != null) ? (backend.Conductor.songPosition - note.strumTime) : 0.0;
		var hasNoteRating:Bool = (note != null && note.rating != null && note.rating.length > 0 && note.rating != 'unknown');
		var nJudgement:String = hasNoteRating ? note.rating : (isPlayer ? 'sick' : 'unknown');
		if (!hasNoteRating && isPlayer && note != null && states.PlayState.instance != null && states.PlayState.instance.ratingsData != null)
		{
			var psRef = states.PlayState.instance;
			var rate:Float = (psRef.playbackRate > 0) ? psRef.playbackRate : 1.0;
			var evalDiff:Float = Math.abs(note.strumTime - backend.Conductor.songPosition + ClientPrefs.data.ratingOffset) / rate;
			var judged = backend.Conductor.judgeNote(psRef.ratingsData, evalDiff);
			if (judged != null && judged.name != null && judged.name.length > 0)
				nJudgement = judged.name;
		}
		var baseCombo:Int = (states.PlayState.instance != null ? @:privateAccess states.PlayState.instance.combo : 0);
		if (isPlayer && note != null && note.vsliceScoreable && !note.isSustainNote && !note.wasGoodHit)
			baseCombo += 1;
		var vsScore:Int = isPlayer ? VSliceScoring.scoreNote(nHitDiff) : 0;
		var vsHealth:Float = switch (nJudgement) {
			case 'sick': 0.03;
			case 'good': 0.015;
			case 'bad': 0.0;
			case 'shit': -0.02;
			case 'miss': -0.0475;
			default: 0.0;
		};
		var vsComboBreak:Bool = (nJudgement == 'shit' || nJudgement == 'miss');
		var hitEv:Dynamic = {
			noteData: nDir,
			mustPress: mustHit,
			eventCanceled: false,
			doesNotesplash: (note == null || note.noteSplashData == null || !note.noteSplashData.disabled),
			judgement: nJudgement,
			score: vsScore,
			healthChange: vsHealth,
			isComboBreak: vsComboBreak,
			comboCount: baseCombo,
			hitDiff: nHitDiff,
			note: {
				direction: nDir,
				kind: nKind,
				strumTime: nTime,
				length: nLen,
				isHoldNote: nHold,
				scoreable: (note != null) ? (note.vsliceScoreable && !note.isSustainNote) : true,
				handledMiss: false,
				params: (note != null && note.extraData != null && note.extraData.exists('_vsliceParams')) ? note.extraData.get('_vsliceParams') : [],
				getParam: function(name:String):Dynamic return getVSliceNoteParam(note, name),
				noteData: nd,
				_realNote: note
			},
			cancel: null,
			cancelEvent: null
		};
		hitEv.cancel = function() { hitEv.eventCanceled = true; };
		hitEv.cancelEvent = hitEv.cancel;
		return hitEv;
	}

	public static function makeNoteMissEvent(note:objects.Note):Dynamic
	{
		var ev:Dynamic = makeNoteHitEvent(note, note != null ? note.mustPress : true);
		var missEv:Dynamic = {
			note: ev.note,
			noteData: ev.noteData,
			mustPress: ev.mustPress,
			eventCanceled: false,
			cancel: null,
			cancelEvent: null
		};
		missEv.cancel = function() { missEv.eventCanceled = true; };
		missEv.cancelEvent = missEv.cancel;
		return missEv;
	}

	static var _subtitlesProxy:VSliceSubtitles = null;
	static var _subtitlesOwner:states.PlayState = null;
	public static function getSubtitlesProxy(ps:states.PlayState):VSliceSubtitles
	{
		if (ps == null)
		{
			if (_subtitlesProxy == null) _subtitlesProxy = new VSliceSubtitles();
			return _subtitlesProxy;
		}
		if (_subtitlesProxy == null || _subtitlesOwner != ps || !_subtitlesProxy.exists)
		{
			_subtitlesProxy = new VSliceSubtitles(0, 139, 0);
			_subtitlesProxy.cameras = [ps.camOther != null ? ps.camOther : ps.camHUD];
			_subtitlesProxy.scrollFactor.set();
			ps.add(_subtitlesProxy);
			_subtitlesOwner = ps;
		}
		return _subtitlesProxy;
	}

	static var _conductorProxy:VSliceConductorProxy = null;
	public static function getConductorProxy():VSliceConductorProxy
	{
		if (_conductorProxy == null) _conductorProxy = new VSliceConductorProxy();
		return _conductorProxy;
	}

	static var _stageProxy:VSliceStageProxy = null;
	public static function getStageProxy(stageName:String):VSliceStageProxy
	{
		if (_stageProxy == null || _stageProxy.stageId != stageName)
			_stageProxy = new VSliceStageProxy(stageName);
		return _stageProxy;
	}

	public static function switchRuntimeStage(stageId:String):Void
	{
		if (!isActive() || stageId == null) return;
		var trimmed:String = stageId.trim();
		if (trimmed.length == 0) return;
		activeRawStageId = trimmed;
		var mapped:String = mapVSliceStage(trimmed);
		var stFile:StageFile = tryLoadStageJson(trimmed);
		if (stFile == null && mapped != trimmed)
			stFile = tryLoadStageJson(mapped);
		states.PlayState.curStage = activeStageChars.exists(trimmed) ? trimmed : mapped;
		if (states.PlayState.instance != null && stFile != null && !Math.isNaN(stFile.defaultZoom) && stFile.defaultZoom > 0)
		{
			var ps = states.PlayState.instance;
			@:privateAccess ps.vsliceStageBaseZoom = stFile.defaultZoom;
			ps.defaultCamZoom = stFile.defaultZoom;
			@:privateAccess ps.vsliceZoomLastBase = stFile.defaultZoom;
			@:privateAccess ps.vsliceZoomHelper.val = stFile.defaultZoom;
		}
	}

	public static function resolveFlxEaseDirect(name:String):Null<Float->Float>
	{
		if (name == null) return null;
		return switch (name)
		{
			case 'linear': flixel.tweens.FlxEase.linear;
			case 'quadIn': flixel.tweens.FlxEase.quadIn;
			case 'quadOut': flixel.tweens.FlxEase.quadOut;
			case 'quadInOut': flixel.tweens.FlxEase.quadInOut;
			case 'cubeIn', 'cubicIn': flixel.tweens.FlxEase.cubeIn;
			case 'cubeOut', 'cubicOut': flixel.tweens.FlxEase.cubeOut;
			case 'cubeInOut', 'cubicInOut': flixel.tweens.FlxEase.cubeInOut;
			case 'quartIn': flixel.tweens.FlxEase.quartIn;
			case 'quartOut': flixel.tweens.FlxEase.quartOut;
			case 'quartInOut': flixel.tweens.FlxEase.quartInOut;
			case 'quintIn': flixel.tweens.FlxEase.quintIn;
			case 'quintOut': flixel.tweens.FlxEase.quintOut;
			case 'quintInOut': flixel.tweens.FlxEase.quintInOut;
			case 'sineIn': flixel.tweens.FlxEase.sineIn;
			case 'sineOut': flixel.tweens.FlxEase.sineOut;
			case 'sineInOut': flixel.tweens.FlxEase.sineInOut;
			case 'bounceIn': flixel.tweens.FlxEase.bounceIn;
			case 'bounceOut': flixel.tweens.FlxEase.bounceOut;
			case 'bounceInOut': flixel.tweens.FlxEase.bounceInOut;
			case 'circIn': flixel.tweens.FlxEase.circIn;
			case 'circOut': flixel.tweens.FlxEase.circOut;
			case 'circInOut': flixel.tweens.FlxEase.circInOut;
			case 'expoIn': flixel.tweens.FlxEase.expoIn;
			case 'expoOut': flixel.tweens.FlxEase.expoOut;
			case 'expoInOut': flixel.tweens.FlxEase.expoInOut;
			case 'backIn': flixel.tweens.FlxEase.backIn;
			case 'backOut': flixel.tweens.FlxEase.backOut;
			case 'backInOut': flixel.tweens.FlxEase.backInOut;
			case 'elasticIn': flixel.tweens.FlxEase.elasticIn;
			case 'elasticOut': flixel.tweens.FlxEase.elasticOut;
			case 'elasticInOut': flixel.tweens.FlxEase.elasticInOut;
			case 'smoothStepIn': flixel.tweens.FlxEase.smoothStepIn;
			case 'smoothStepOut': flixel.tweens.FlxEase.smoothStepOut;
			case 'smoothStepInOut': flixel.tweens.FlxEase.smoothStepInOut;
			case 'smootherStepIn': flixel.tweens.FlxEase.smootherStepIn;
			case 'smootherStepOut': flixel.tweens.FlxEase.smootherStepOut;
			case 'smootherStepInOut': flixel.tweens.FlxEase.smootherStepInOut;
			default: null;
		};
	}

	public static function resolveFlxEase(name:String):Float->Float
	{
		if (name == null) return flixel.tweens.FlxEase.linear;
		var direct = resolveFlxEaseDirect(name);
		if (direct != null) return direct;
		var lower:String = name.toLowerCase().trim();
		for (cand in [
			'linear', 'quadIn', 'quadOut', 'quadInOut',
			'cubeIn', 'cubeOut', 'cubeInOut', 'cubicIn', 'cubicOut', 'cubicInOut',
			'quartIn', 'quartOut', 'quartInOut', 'quintIn', 'quintOut', 'quintInOut',
			'sineIn', 'sineOut', 'sineInOut', 'bounceIn', 'bounceOut', 'bounceInOut',
			'circIn', 'circOut', 'circInOut', 'expoIn', 'expoOut', 'expoInOut',
			'backIn', 'backOut', 'backInOut', 'elasticIn', 'elasticOut', 'elasticInOut',
			'smoothStepIn', 'smoothStepOut', 'smoothStepInOut',
			'smootherStepIn', 'smootherStepOut', 'smootherStepInOut'
		])
		{
			if (cand.toLowerCase() == lower)
				return resolveFlxEaseDirect(cand);
		}
		var outTry = resolveFlxEaseDirect(name + 'Out');
		if (outTry != null) return outTry;
		return flixel.tweens.FlxEase.linear;
	}

	static function replaceContainsCalls(line:String):String
	{
		var res:String = line;
		var searchFrom = 0;
		while (true)
		{
			var idx:Int = res.indexOf('.contains(', searchFrom);
			if (idx < 0) break;

			var i:Int = idx - 1;
			var pDepth = 0;
			var bDepth = 0;
			while (i >= 0)
			{
				var c:Int = res.charCodeAt(i);
				if (c == ')'.code) pDepth++;
				else if (c == '('.code)
				{
					if (pDepth == 0) break;
					pDepth--;
				}
				else if (c == ']'.code) bDepth++;
				else if (c == '['.code)
				{
					if (bDepth == 0) break;
					bDepth--;
				}
				else if (pDepth == 0 && bDepth == 0)
				{
					var isIdentChar = (c >= 'a'.code && c <= 'z'.code) || (c >= 'A'.code && c <= 'Z'.code) || (c >= '0'.code && c <= '9'.code) || c == '_'.code || c == '.'.code;
					if (!isIdentChar) break;
				}
				i--;
			}
			var recvStart:Int = i + 1;
			if (recvStart >= idx)
			{
				searchFrom = idx + 10;
				continue;
			}

			var argStart:Int = idx + 10;
			var aDepth = 1;
			var j:Int = argStart;
			var inStr = 0;
			while (j < res.length && aDepth > 0)
			{
				var c:Int = res.charCodeAt(j);
				if (inStr != 0)
				{
					if (c == '\\'.code) j++;
					else if (c == inStr) inStr = 0;
				}
				else
				{
					if (c == '"'.code || c == '\''.code) inStr = c;
					else if (c == '('.code) aDepth++;
					else if (c == ')'.code) aDepth--;
				}
				j++;
			}
			if (aDepth != 0)
			{
				searchFrom = idx + 10;
				continue;
			}

			var recv:String = res.substr(recvStart, idx - recvStart);
			if (recv == 'StringTools' || recv.endsWith('.StringTools'))
			{
				searchFrom = idx + 10;
				continue;
			}
			var arg:String = res.substr(argStart, (j - 1) - argStart);
			var replacement = '($recv.indexOf($arg) != -1)';
			res = res.substr(0, recvStart) + replacement + res.substr(j);
			searchFrom = recvStart + replacement.length;
		}
		return res;
	}

	static function findTopLevelAssignEq(s:String):Int
	{
		var inSingle = false;
		var inDouble = false;
		var paren = 0;
		var bracket = 0;
		for (idx in 0...s.length)
		{
			var ch:String = s.charAt(idx);
			var prev:String = idx > 0 ? s.charAt(idx - 1) : '';
			if (ch == "'" && !inDouble && prev != '\\') inSingle = !inSingle;
			else if (ch == '"' && !inSingle && prev != '\\') inDouble = !inDouble;
			if (inSingle || inDouble) continue;
			if (ch == '(') paren++;
			else if (ch == ')') paren--;
			else if (ch == '[') bracket++;
			else if (ch == ']') bracket--;
			else if (ch == '=' && paren == 0 && bracket == 0)
			{
				var next:String = (idx + 1 < s.length) ? s.charAt(idx + 1) : '';
				if (prev == '=' || prev == '!' || prev == '<' || prev == '>' || next == '=' || next == '>')
					continue;
				return idx;
			}
		}
		return -1;
	}

	public static function looksLikeVSliceScript(code:String):Bool
	{
		if (code == null || code.length == 0) return false;
		if (code.contains('import funkin.') || code.contains('package funkin.')) return true;
		if (code.contains('extends FlxRuntimeShader')) return true;
		if (code.contains('extends Stage') || code.contains('extends Song')
			|| code.contains('extends Module') || code.contains('extends ScriptedModule')
			|| code.contains('extends SongEvent') || code.contains('extends ScriptedSongEvent')
			|| code.contains('extends NoteKind') || code.contains('extends FunkinSprite')
			|| code.contains('extends MultiSparrowCharacter') || code.contains('extends SparrowCharacter')
			|| code.contains('extends MultiAnimateAtlasCharacter') || code.contains('extends AnimateAtlasCharacter')
			|| code.contains('extends BaseCharacter')
			|| code.contains('extends NeneBaseCharacter') || code.contains('extends NeneCharacter')
			|| code.contains('extends PicoPlayerBaseCharacter')
			|| code.contains('extends Level'))
			return true;
		if (code.contains('UpdateScriptEvent') || code.contains('HitNoteScriptEvent')
			|| code.contains('SongTimeScriptEvent') || code.contains('CountdownScriptEvent')
			|| code.contains('SongEventScriptEvent') || code.contains('StateChangeScriptEvent'))
			return true;
		return false;
	}

	static function evalHxcCondExpr(expr:String):Bool
	{
		if (expr == null) return false;
		var s = expr.trim();
		while (s.startsWith('(') && s.endsWith(')'))
		{
			var depth = 0;
			var wrapsAll = true;
			for (idx in 0...s.length)
			{
				var c = s.charAt(idx);
				if (c == '(') depth++;
				else if (c == ')')
				{
					depth--;
					if (depth == 0 && idx < s.length - 1) { wrapsAll = false; break; }
				}
			}
			if (wrapsAll) s = s.substr(1, s.length - 2).trim();
			else break;
		}
		var depthOr = 0;
		for (idx in 0...(s.length - 1))
		{
			var c = s.charAt(idx);
			if (c == '(') depthOr++;
			else if (c == ')') depthOr--;
			else if (depthOr == 0 && c == '|' && s.charAt(idx + 1) == '|')
				return evalHxcCondExpr(s.substr(0, idx)) || evalHxcCondExpr(s.substr(idx + 2));
		}
		var depthAnd = 0;
		for (idx in 0...(s.length - 1))
		{
			var c = s.charAt(idx);
			if (c == '(') depthAnd++;
			else if (c == ')') depthAnd--;
			else if (depthAnd == 0 && c == '&' && s.charAt(idx + 1) == '&')
				return evalHxcCondExpr(s.substr(0, idx)) && evalHxcCondExpr(s.substr(idx + 2));
		}
		if (s.startsWith('!'))
			return !evalHxcCondExpr(s.substr(1));

		return switch (s.toLowerCase())
		{
			case 'true', '1', 'sys', 'cpp', 'hscript_allowed', 'mods_allowed', 'translations_allowed': true;
			case 'mobile': #if mobile true #else false #end;
			case 'android': #if android true #else false #end;
			case 'desktop': #if desktop true #else false #end;
			case 'windows': #if windows true #else false #end;
			case 'linux': #if linux true #else false #end;
			case 'mac', 'macos': #if mac true #else false #end;
			case 'ios': #if ios true #else false #end;
			case 'html5', 'web', 'js': #if html5 true #else false #end;
			case 'debug': #if debug true #else false #end;
			default: false;
		};
	}

	static function stripHxcPreprocessorConditionals(lines:Array<String>):Array<String>
	{
		var res:Array<String> = [];
		var activeStack:Array<Bool> = [];
		var matchedStack:Array<Bool> = [];
		inline function isCurrentlyActive():Bool
		{
			var ok = true;
			for (b in activeStack) if (!b) { ok = false; break; }
			return ok;
		}
		for (line in lines)
		{
			var t = line.trim();
			if (t.startsWith('#if ') || t.startsWith('#if('))
			{
				var cond:String = t.substr(3).trim();
				var parentOk:Bool = isCurrentlyActive();
				var branchOk = parentOk && evalHxcCondExpr(cond);
				activeStack.push(branchOk);
				matchedStack.push(branchOk);
				res.push('// [vslice-pp] ' + line);
			}
			else if (t.startsWith('#elseif ') || t.startsWith('#elseif('))
			{
				if (activeStack.length > 0)
				{
					var top:Int = activeStack.length - 1;
					activeStack.pop();
					var prevMatched:Bool = matchedStack.pop();
					var parentOk:Bool = isCurrentlyActive();
					var cond:String = t.substr(7).trim();
					var branchOk = parentOk && !prevMatched && evalHxcCondExpr(cond);
					activeStack.push(branchOk);
					matchedStack.push(prevMatched || branchOk);
					ignore(top);
				}
				res.push('// [vslice-pp] ' + line);
			}
			else if (t == '#else' || t.startsWith('#else ') || t.startsWith('#else//'))
			{
				if (activeStack.length > 0)
				{
					activeStack.pop();
					var prevMatched:Bool = matchedStack.pop();
					var parentOk:Bool = isCurrentlyActive();
					var branchOk = parentOk && !prevMatched;
					activeStack.push(branchOk);
					matchedStack.push(true);
				}
				res.push('// [vslice-pp] ' + line);
			}
			else if (t == '#end' || t.startsWith('#end ') || t.startsWith('#end//'))
			{
				if (activeStack.length > 0)
				{
					activeStack.pop();
					matchedStack.pop();
				}
				res.push('// [vslice-pp] ' + line);
			}
			else if (!isCurrentlyActive())
			{
				res.push('// [vslice-pp-skip] ' + line);
			}
			else
			{
				res.push(line);
			}
		}
		return res;
	}
	static inline function ignore(_:Dynamic) {}

	static function extractSanitizedCtorParams(trimmedSig:String):String
	{
		if (trimmedSig == null) return '';
		var lp:Int = trimmedSig.indexOf('(');
		if (lp < 0) return '';
		var depth = 0;
		var rp = -1;
		for (i in lp...trimmedSig.length)
		{
			var ch = trimmedSig.charAt(i);
			if (ch == '(') depth++;
			else if (ch == ')')
			{
				depth--;
				if (depth == 0) { rp = i; break; }
			}
		}
		if (rp <= lp + 1) return '';
		var inner:String = trimmedSig.substr(lp + 1, rp - lp - 1).trim();
		if (inner.length == 0) return '';
		var parts:Array<String> = inner.split(',');
		var out:Array<String> = [];
		for (p in parts)
		{
			var seg:String = p.trim();
			if (seg.length == 0) continue;
			var eqIdx:Int = seg.indexOf('=');
			var defVal:String = (eqIdx >= 0) ? seg.substr(eqIdx + 1).trim() : null;
			var lhs:String = (eqIdx >= 0) ? seg.substr(0, eqIdx).trim() : seg;
			if (lhs.startsWith('?')) lhs = lhs.substr(1).trim();
			var colIdx:Int = lhs.indexOf(':');
			var nameOnly:String = (colIdx >= 0) ? lhs.substr(0, colIdx).trim() : lhs;
			if (nameOnly.length == 0) continue;
			if (defVal != null && defVal.length > 0)
				out.push('?' + nameOnly + ' = ' + defVal);
			else
				out.push('?' + nameOnly);
		}
		return out.join(', ');
	}

	static function stripCastExpressions(line:String):String
	{
		if (line == null || (line.indexOf('cast(') < 0 && line.indexOf('cast (') < 0))
			return line;
		var cur:String = line;
		var guard = 0;
		while (guard++ < 16)
		{
			var idx:Int = cur.indexOf('cast(');
			var parenStart:Int = idx + 4;
			if (idx < 0)
			{
				idx = cur.indexOf('cast (');
				parenStart = idx + 5;
			}
			if (idx < 0) break;
			if (idx > 0)
			{
				var prevCh:Int = cur.charCodeAt(idx - 1);
				var isIdent = (prevCh >= 48 && prevCh <= 57) || (prevCh >= 65 && prevCh <= 90) || (prevCh >= 97 && prevCh <= 122) || prevCh == 95 || prevCh == 46;
				if (isIdent) break;
			}
			var depth = 0;
			var commaPos = -1;
			var closePos = -1;
			var inStr = 0;
			var ci:Int = parenStart;
			while (ci < cur.length)
			{
				var ch:Int = cur.charCodeAt(ci);
				if (inStr != 0)
				{
					if (ch == 92) { ci += 2; continue; } // backslash escape
					if (ch == inStr) inStr = 0;
				}
				else
				{
					if (ch == 34 || ch == 39) inStr = ch;
					else if (ch == 40) depth++;
					else if (ch == 41)
					{
						depth--;
						if (depth == 0)
						{
							closePos = ci;
							break;
						}
					}
					else if (ch == 44 && depth == 1 && commaPos < 0)
					{
						commaPos = ci;
					}
				}
				ci++;
			}
			if (closePos < 0) break;
			var inner:String = (commaPos > parenStart)
				? cur.substring(parenStart + 1, commaPos).trim()
				: cur.substring(parenStart + 1, closePos).trim();
			cur = cur.substring(0, idx) + '(' + inner + ')' + cur.substring(closePos + 1);
		}
		return cur;
	}

	static function rewriteSwitchCasePatterns(line:String):String
	{
		if (line == null || line.indexOf('case') < 0)
			return line;
		var len:Int = line.length;
		var i = 0;
		var inStr = 0;
		var out = new StringBuf();
		while (i < len)
		{
			var ch:Int = StringTools.fastCodeAt(line, i);
			if (inStr != 0)
			{
				out.addChar(ch);
				if (ch == 92 && i + 1 < len)
				{
					i++;
					out.addChar(StringTools.fastCodeAt(line, i));
				}
				else if (ch == inStr)
				{
					inStr = 0;
				}
				i++;
				continue;
			}
			if (ch == 34 || ch == 39)
			{
				inStr = ch;
				out.addChar(ch);
				i++;
				continue;
			}
			if (ch == 47 && i + 1 < len && StringTools.fastCodeAt(line, i + 1) == 47)
			{
				out.add(line.substr(i));
				break;
			}
			if (ch == 99 && i + 4 < len && line.substr(i, 4) == 'case')
			{
				var prevOk = (i == 0);
				if (!prevOk)
				{
					var pc:Int = StringTools.fastCodeAt(line, i - 1);
					prevOk = !((pc >= 65 && pc <= 90) || (pc >= 97 && pc <= 122) || (pc >= 48 && pc <= 57) || pc == 95);
				}
				var nextC:Int = StringTools.fastCodeAt(line, i + 4);
				var nextSep = (nextC == 32 || nextC == 9 || nextC == 34 || nextC == 39 || nextC == 40);
				if (prevOk && nextSep)
				{
					var startK:Int = (nextC == 32 || nextC == 9) ? (i + 5) : (i + 4);
					var j:Int = startK;
					var pDepth = 0;
					var bDepth = 0;
					var cDepth = 0;
					var jStr = 0;
					var colonPos = -1;
					var hasTopPipe = false;
					while (j < len)
					{
						var jc:Int = StringTools.fastCodeAt(line, j);
						if (jStr != 0)
						{
							if (jc == 92 && j + 1 < len) j++;
							else if (jc == jStr) jStr = 0;
						}
						else
						{
							if (jc == 34 || jc == 39) jStr = jc;
							else if (jc == 47 && j + 1 < len && StringTools.fastCodeAt(line, j + 1) == 47) break;
							else if (jc == 40) pDepth++;
							else if (jc == 41 && pDepth > 0) pDepth--;
							else if (jc == 91) bDepth++;
							else if (jc == 93 && bDepth > 0) bDepth--;
							else if (jc == 123) cDepth++;
							else if (jc == 125 && cDepth > 0) cDepth--;
							else if (pDepth == 0 && bDepth == 0 && cDepth == 0)
							{
								if (jc == 59) break;
								if (jc == 58)
								{
									if (j + 1 < len && StringTools.fastCodeAt(line, j + 1) == 58) { j += 2; continue; }
									colonPos = j;
									break;
								}
								if (jc == 124)
								{
									if (j + 1 < len && StringTools.fastCodeAt(line, j + 1) == 124) { j += 2; continue; }
									hasTopPipe = true;
								}
							}
						}
						j++;
					}
					if (colonPos > startK && hasTopPipe)
					{
						out.add(line.substr(i, startK - i));
						var k:Int = startK;
						pDepth = 0; bDepth = 0; cDepth = 0; jStr = 0;
						while (k < colonPos)
						{
							var kc:Int = StringTools.fastCodeAt(line, k);
							if (jStr != 0)
							{
								out.addChar(kc);
								if (kc == 92 && k + 1 < colonPos)
								{
									k++;
									out.addChar(StringTools.fastCodeAt(line, k));
								}
								else if (kc == jStr) jStr = 0;
							}
							else if (kc == 34 || kc == 39)
							{
								jStr = kc;
								out.addChar(kc);
							}
							else
							{
								if (kc == 40) pDepth++;
								else if (kc == 41 && pDepth > 0) pDepth--;
								else if (kc == 91) bDepth++;
								else if (kc == 93 && bDepth > 0) bDepth--;
								else if (kc == 123) cDepth++;
								else if (kc == 125 && cDepth > 0) cDepth--;
								if (pDepth == 0 && bDepth == 0 && cDepth == 0 && kc == 124 && (k + 1 >= colonPos || StringTools.fastCodeAt(line, k + 1) != 124))
									out.add(',');
								else
									out.addChar(kc);
							}
							k++;
						}
						out.add(':');
						i = colonPos + 1;
						continue;
					}
				}
			}
			out.addChar(ch);
			i++;
		}
		return out.toString();
	}

	static var _preprocessHxcCache:Map<String, String> = new Map();
	static var _preprocessHxcCacheCount:Int = 0;

	public static function preprocessHxcScript(code:String):String
	{
		if (code == null || !isActive()) return code;
		var cachedRes:String = _preprocessHxcCache.get(code);
		if (cachedRes != null) return cachedRes;

		var desugaredCode:String = desugarSingleQuoteInterpolation(code.replace('\r', ''));
		var lines:Array<String> = stripHxcPreprocessorConditionals(desugaredCode.split('\n'));
		for (pi in 0...lines.length)
		{
			if (lines[pi].trim().startsWith('@patch('))
				lines[pi] = '// ' + lines[pi];
		}

		// extract shaders
		var shaders:Map<String, String> = new Map();
		var totalNonShaderClasses = 0;
		for (scanL in lines)
		{
			var st = scanL.trim();
			if (~/^(public\s+|private\s+|final\s+|abstract\s+)*class\s+/.match(st) && !st.contains('extends FlxRuntimeShader'))
				totalNonShaderClasses++;
		}

		var i = 0;
		while (totalNonShaderClasses > 0 && i < lines.length)
		{
			var trimmed = lines[i].trim();
			if (trimmed.contains('class ') && trimmed.contains('extends FlxRuntimeShader'))
			{
				var parts:Array<String> = trimmed.split('class ');
				if (parts.length > 1)
				{
					var shaderName = parts[1].trim().split(' ')[0].trim();

					var j:Int = i + 1;
					var superLineIdx = -1;
					while (j < lines.length)
					{
						if (lines[j].contains('super('))
						{
							superLineIdx = j;
							break;
						}
						if (lines[j].trim().contains('class ') && j > i + 1) break;
						j++;
					}

					if (superLineIdx != -1)
					{
						var glslLines:Array<String> = [];
						var k:Int = superLineIdx;
						var inQuote = false;

						while (k < lines.length)
						{
							var kline:String = lines[k];
							var ktrimmed = kline.trim();

							if (!inQuote)
							{
								var qpos1:Int = kline.indexOf('"');
								var qpos2:Int = kline.indexOf("'");
								var qpos = -1;
								if (qpos1 != -1 && qpos2 != -1) qpos = (qpos1 < qpos2) ? qpos1 : qpos2;
								else if (qpos1 != -1) qpos = qpos1;
								else if (qpos2 != -1) qpos = qpos2;

								if (qpos != -1)
								{
									inQuote = true;
									var rest = kline.substr(qpos + 1);
									if (rest.trim().length > 0) glslLines.push(rest);
								}
							}
							else
							{
								if (ktrimmed == '");' || ktrimmed == "');" || ktrimmed == '"' || ktrimmed == "'"
									|| (ktrimmed.endsWith(');') && (ktrimmed.startsWith('"') || ktrimmed.startsWith("'"))))
								{
									break;
								}
								else if (ktrimmed == ');' && glslLines.length > 0
									&& (glslLines[glslLines.length - 1].trim() == '"' || glslLines[glslLines.length - 1].trim() == "'"))
								{
									glslLines.pop();
									break;
								}
								else
								{
									glslLines.push(kline);
								}
							}
							k++;
						}

						shaders.set(shaderName, glslLines.join('\n').trim());
						i = k;
					}
				}
			}
			i++;
		}

		var out:Array<String> = [];
		var ctorDeferredLines:Array<String> = [];
		var inStageClass = false;
		var isSongClass = false;
		var isShaderPrimary = false;
		var isSpritePrimary = false;
		var isCharacterPrimary = false;
		var inShaderClass = false;
		var songExtendsReg = ~/extends\s+(?:[A-Za-z0-9_]+\.)*(?:Song|DpzKapiSong|DpzKapiKapiSong|DpzKapiSwitchableSong)\b/;
		var spriteExtendsReg = ~/extends\s+(?:[A-Za-z0-9_]+\.)*(?:FlxSprite|FlxSpriteGroup|FlxTypedSpriteGroup|FunkinSprite|Bopper|FlxAtlasSprite|ScriptedFlxSprite|ScriptedFlxSpriteGroup)\b/;
		var charExtendsReg = ~/extends\s+(?:[A-Za-z0-9_]+\.)*(?:BaseCharacter|SparrowCharacter|MultiSparrowCharacter|PackerCharacter|AnimateAtlasCharacter|MultiAnimateAtlasCharacter|ScriptedCharacter|ScriptedSparrowCharacter|ScriptedMultiSparrowCharacter|ScriptedPackerCharacter|ScriptedAnimateAtlasCharacter|ScriptedMultiAnimateAtlasCharacter|[A-Za-z0-9_]*Character)\b/;
		var classCount = 0;
		var inCtorSkip = false;
		var inSuperSkip = false;
		var superParenDepth = 0;
		var ctorIndex = 0;
		var ctorDepth = 0;
		var ctorWaitOpen = false;
		var classBraceDepth = 0;
		var shaderBraceDepth = 0;
		var inBlockComment = false;
		var inStringQuote = 0;
		var arrowReg = ~/(\([^()\r\n]*\)|[a-zA-Z_][a-zA-Z0-9_]*)\s*->\s*/g;
		var classDeclReg = ~/^(public\s+|private\s+|final\s+|abstract\s+)*class\s+/;
		var ctorDeclReg = ~/^(public\s+|private\s+|override\s+|inline\s+)*function\s+new\s*\(/;
		var ctorFullSigReg = ~/^(\s*)(?:(?:public|private|override|inline)\s+)*function\s+new\s*\([^\)]*\)/;
		var funcModReg = ~/^(\s*)(?:(?:public|private|override|static|inline)\s+)+function\b/;
		var varModReg = ~/^(\s*)(?:(?:public|private|static|inline)\s+)*(?:var|final)\b/;
		var propAccessorReg = ~/^(\s*var\s+[A-Za-z_][A-Za-z0-9_]*)\s*\(\s*(?:get|set|default|null|never|dynamic)\s*,\s*(?:get|set|default|null|never|dynamic)\s*\)/;
		var nullGenericReg = ~/:\s*Null\s*<(?:->|[^>\r\n])+>/g;
		var fnTypeReg = ~/:\s*[A-Za-z_][A-Za-z0-9_<>]*(?:\s*->\s*[A-Za-z_][A-Za-z0-9_<>]*)+/g;
		var vsliceEvtTypeReg = ~/:\s*(?:UpdateScriptEvent|HitNoteScriptEvent|SongTimeScriptEvent|CountdownScriptEvent|PauseScriptEvent|SongLoadScriptEvent|SongRetryEvent|SubStateScriptEvent|StateChangeScriptEvent|DialogueScriptEvent|NoteScriptEvent|HoldNoteScriptEvent|GhostMissNoteScriptEvent|SongEventScriptEvent|ScriptEvent|NoteKindParam|Array<NoteKindParam>)/g;
		var defaultParamReg = ~/([(,]\s*)([A-Za-z_][A-Za-z0-9_]*\s*(?::\s*[^=,)]+)?\s*=)/g;
		var inCountdownStepFunc = false;
		var eventFuncs:Array<String> = ['onCreate', 'onCreatePost', 'onBeatHit', 'onStepHit', 'onSongLoaded', 'onCountdownStart', 'onCountdownStarted', 'onCountdownStep', 'onCountdownEnd', 'onSongStart', 'onResume', 'onSongRetry', 'onPause', 'onDestroy', 'onGameOver', 'onSongEnd', 'onNoteHit', 'onSongEvent', 'onSubStateOpen', 'onSubStateClose', 'onUpdate'];

		for (lineIdx in 0...lines.length)
		{
			var line:String = lines[lineIdx];
			var trimmed = line.trim();

			if (inStringQuote != 0)
			{
				var brStr = countBracesOutsideStringsAndComments(line, inBlockComment, inStringQuote);
				inBlockComment = brStr.inBlock;
				inStringQuote = brStr.inStr;
				out.push((inShaderClass || inCtorSkip) ? ('// [vslice-compat] ' + line) : line);
				continue;
			}

			if (trimmed.startsWith('package ')
				|| trimmed.startsWith('import ')
				|| trimmed.startsWith('using '))
			{
				if (trimmed.startsWith('import ') && trimmed.contains(' as '))
				{
					var reAlias = ~/^import\s+(?:[A-Za-z0-9_]+\.)*([A-Za-z0-9_]+)\s+as\s+([A-Za-z0-9_]+)\s*;?/;
					if (reAlias.match(trimmed))
					{
						out.push('var ' + reAlias.matched(2) + ' = ' + reAlias.matched(1) + ';');
						continue;
					}
				}
				out.push('// [vslice-compat] ' + line);
				continue;
			}

			if (inSuperSkip)
			{
				out.push('// [vslice-compat] ' + line);
				if (inStageClass)
				{
					var brS = countBracesOutsideStringsAndComments(trimmed, inBlockComment, inStringQuote);
					inBlockComment = brS.inBlock;
					inStringQuote = brS.inStr;
					classBraceDepth += brS.open - brS.close;
				}
				superParenDepth += countOccurrences(trimmed, '(') - countOccurrences(trimmed, ')');
				if (superParenDepth <= 0)
				{
					inSuperSkip = false;
					superParenDepth = 0;
				}
				continue;
			}

			if (inCtorSkip)
			{
				if (trimmed.contains('onRestart.add(') || trimmed.contains('onRestart?.add('))
					ctorDeferredLines.push(trimmed.replace('onRestart?.add(', 'onRestart.add('));
				out.push('// [vslice-compat] ' + line);
				var brC = countBracesOutsideStringsAndComments(trimmed, inBlockComment, inStringQuote);
				inBlockComment = brC.inBlock;
				inStringQuote = brC.inStr;
				var openC:Int = brC.open;
				var closeC:Int = brC.close;
				if (ctorWaitOpen)
				{
					if (openC > 0)
					{
						ctorWaitOpen = false;
						ctorDepth += openC - closeC;
						if (ctorDepth <= 0)
						{
							inCtorSkip = false;
							ctorDepth = 0;
						}
					}
				}
				else
				{
					ctorDepth += openC - closeC;
					if (ctorDepth <= 0)
					{
						inCtorSkip = false;
						ctorDepth = 0;
					}
				}
				if (inStageClass)
					classBraceDepth += openC - closeC;
				continue;
			}

			var lineBraces = countBracesOutsideStringsAndComments(trimmed, inBlockComment, inStringQuote);
			var wasInBlockComment:Bool = inBlockComment;
			inBlockComment = lineBraces.inBlock;
			inStringQuote = lineBraces.inStr;
			var isClass = (!wasInBlockComment && !trimmed.startsWith('//') && classDeclReg.match(trimmed));
			var isShaderClass = (isClass && trimmed.contains('extends FlxRuntimeShader'));

			if (isShaderClass && totalNonShaderClasses > 0)
			{
				out.push('// [vslice-compat] ' + line);
				inShaderClass = true;
				shaderBraceDepth = lineBraces.open - lineBraces.close;
				continue;
			}

			if (isClass && !inStageClass && !inShaderClass)
			{
				classCount++;
				out.push('// [vslice-compat] ' + line);
				if (classCount > 1)
				{
					inShaderClass = true;
					shaderBraceDepth = lineBraces.open - lineBraces.close;
				}
				else
				{
					inStageClass = true;
					isSongClass = songExtendsReg.match(trimmed);
					isShaderPrimary = isShaderClass;
					isSpritePrimary = (!isSongClass && !isShaderPrimary && spriteExtendsReg.match(trimmed));
					isCharacterPrimary = (!isSongClass && !isShaderPrimary && !isSpritePrimary && charExtendsReg.match(trimmed));
					classBraceDepth = lineBraces.open - lineBraces.close;
				}
				continue;
			}

			if (inShaderClass)
			{
				var openB:Int = lineBraces.open;
				var closeB:Int = lineBraces.close;
				if (!wasInBlockComment && trimmed == '{' && shaderBraceDepth == 0)
				{
					out.push('// [vslice-compat] ' + line);
					shaderBraceDepth = 1;
					continue;
				}

				out.push('// [vslice-compat] ' + line);
				if (shaderBraceDepth + openB - closeB <= 0 && closeB > 0)
				{
					inShaderClass = false;
					shaderBraceDepth = 0;
				}
				else
				{
					shaderBraceDepth += openB - closeB;
				}
				continue;
			}

			if (inStageClass)
			{
				if (!wasInBlockComment && trimmed == '{' && classBraceDepth == 0)
				{
					out.push('// [vslice-compat] ' + line);
					classBraceDepth = 1;
					continue;
				}

				var openB:Int = lineBraces.open;
				var closeB:Int = lineBraces.close;

				if (classBraceDepth + openB - closeB <= 0 && closeB > 0)
				{
					out.push('// [vslice-compat] ' + line);
					inStageClass = false;
					isSongClass = false;
					isShaderPrimary = false;
					isSpritePrimary = false;
					isCharacterPrimary = false;
					classBraceDepth = 0;
					continue;
				}

				classBraceDepth += openB - closeB;

				if (ctorDeclReg.match(trimmed))
				{
					if (ctorFullSigReg.match(line))
					{
						var ctorName = '__vsliceNew_' + ctorIndex;
						ctorIndex++;
						var cleanCtorParams:String = extractSanitizedCtorParams(trimmed);
						var ctorLine = ctorFullSigReg.replace(line, '$1function ' + ctorName + '(' + cleanCtorParams + ')');
						if (ctorLine.contains('super'))
						{
							ctorLine = (~/\bsuper\.[A-Za-z_][A-Za-z0-9_]*\s*\([^;{}]*\)\s*;/g).replace(ctorLine, '{};');
							ctorLine = (~/\bsuper\s*\([^;{}]*\)\s*;/g).replace(ctorLine, '{};');
						}
						out.push(ctorLine);
						continue;
					}
					else
					{
						out.push('// [vslice-compat] ' + line);
						ctorDepth = openB - closeB;
						if (openB == 0)
						{
							inCtorSkip = true;
							ctorWaitOpen = true;
						}
						else if (ctorDepth > 0)
						{
							inCtorSkip = true;
							ctorWaitOpen = false;
						}
						continue;
					}
				}

				if (trimmed.startsWith('super('))
				{
					if (isSongClass)
					{
						out.push(line.replace('super(', '__vsliceSongSuper('));
						continue;
					}
					if (isShaderPrimary)
					{
						out.push(line.replace('super(', '__vsliceShaderSuper('));
						continue;
					}
					if (isSpritePrimary)
					{
						out.push(line.replace('super(', '__vsliceSpriteSuper('));
						continue;
					}
					out.push('{}; // [vslice-compat] ' + line);
					var pDelta:Int = countOccurrences(trimmed, '(') - countOccurrences(trimmed, ')');
					if (pDelta > 0)
					{
						inSuperSkip = true;
						superParenDepth = pDelta;
					}
					continue;
				}
				if (trimmed.startsWith('super.'))
				{
					if (trimmed.startsWith('super.playSingAnimation('))
					{
						var rewrittenSup = line.replace('super.playSingAnimation(', 'this.playSingAnimation(');
						out.push(rewrittenSup);
						continue;
					}
					if (trimmed.startsWith('super.updateHitbox('))
					{
						out.push(line.replace('super.updateHitbox(', 'this.__vsliceSuperUpdateHitbox('));
						continue;
					}
					if (isCharacterPrimary && trimmed.startsWith('super.playAnimation('))
					{
						out.push(line.replace('super.playAnimation(', 'this.__vsliceSuperPlayAnimation('));
						continue;
					}
					if (isCharacterPrimary && trimmed.startsWith('super.dance('))
					{
						out.push(line.replace('super.dance(', 'this.__vsliceSuperDance('));
						continue;
					}
					if (trimmed.startsWith('super.addCharacter('))
					{
						out.push(line.replace('super.addCharacter(', '__vsliceSuperAddCharacter('));
						continue;
					}
					out.push('{}; // [vslice-compat] ' + line);
					var pDelta:Int = countOccurrences(trimmed, '(') - countOccurrences(trimmed, ')');
					if (pDelta > 0)
					{
						inSuperSkip = true;
						superParenDepth = pDelta;
					}
					continue;
				}
			}
			else if (trimmed.startsWith('super(') || trimmed.startsWith('super.'))
			{
				if (trimmed.startsWith('super.playSingAnimation('))
				{
					out.push(line.replace('super.playSingAnimation(', 'this.playSingAnimation('));
					continue;
				}
				if (trimmed.startsWith('super.updateHitbox('))
				{
					out.push(line.replace('super.updateHitbox(', 'this.__vsliceSuperUpdateHitbox('));
					continue;
				}
				if (isCharacterPrimary && trimmed.startsWith('super.playAnimation('))
				{
					out.push(line.replace('super.playAnimation(', 'this.__vsliceSuperPlayAnimation('));
					continue;
				}
				if (isCharacterPrimary && trimmed.startsWith('super.dance('))
				{
					out.push(line.replace('super.dance(', 'this.__vsliceSuperDance('));
					continue;
				}
				if (trimmed.startsWith('super.addCharacter('))
				{
					out.push(line.replace('super.addCharacter(', '__vsliceSuperAddCharacter('));
					continue;
				}
				out.push('{}; // [vslice-compat] ' + line);
				var pDelta:Int = countOccurrences(trimmed, '(') - countOccurrences(trimmed, ')');
				if (pDelta > 0)
				{
					inSuperSkip = true;
					superParenDepth = pDelta;
				}
				continue;
			}

			var proc:String = line;

			// strip inline super(...) / super.method(...) calls inside one-line overrides
			// (e.g. override public function onUpdate(e) {super.onUpdate(e);} or return super.add(spr);)
			if (proc.contains('super'))
			{
				proc = proc.replace('super.playSingAnimation(', 'this.playSingAnimation(');
				proc = proc.replace('super.updateHitbox(', 'this.__vsliceSuperUpdateHitbox(');
				if (isCharacterPrimary)
				{
					proc = proc.replace('super.playAnimation(', 'this.__vsliceSuperPlayAnimation(');
					proc = proc.replace('super.dance(', 'this.__vsliceSuperDance(');
				}
				proc = proc.replace('super.addCharacter(', '__vsliceSuperAddCharacter(');
				proc = (~/\breturn\s+super\.[A-Za-z_][A-Za-z0-9_]*\s*\([^;{}]*\)\s*;/g).replace(proc, 'return null;');
				proc = (~/\bsuper\.[A-Za-z_][A-Za-z0-9_]*\s*\([^;{}]*\)\s*;/g).replace(proc, '{};');
				proc = (~/\bsuper\s*\([^;{}]*\)\s*;/g).replace(proc, '{};');
			}

			if (proc.contains('ghost') && proc.contains('FlxG.onMobile'))
				proc = (~/\bghost\s*&&\s*FlxG\.onMobile\b/g).replace(proc, 'ghost && (FlxG.onMobile || Constants.GHOST_TAPPING)');
			if (proc.contains('.strumlineNotes.members[') && proc.contains('.x ='))
				proc = (~/\b([A-Za-z_][A-Za-z0-9_]*)\.x\s*=\s*([A-Za-z_][A-Za-z0-9_]*)\.strumlineNotes\.members\[([^\]]+)\]\.x\s*\+\s*\([^;]+\)\s*;/g).replace(proc, '$1.x = ($2.strumlineNotes.members[$3] != null) ? ($2.strumlineNotes.members[$3].x + ($2.strumlineNotes.members[$3].width - $1.width) * 0.5) : $1.x;');
			if (funcModReg.match(proc))
				proc = funcModReg.replace(proc, '$1function');
			if (varModReg.match(proc))
				proc = varModReg.replace(proc, '$1var');
			var readOnlyGetterReg = ~/^(\s*var\s+[A-Za-z_][A-Za-z0-9_]*)\s*\(\s*get\s*,\s*(?:never|null)\s*\)\s*(?::[^=;]+)?;\s*(?:\/\/.*)?$/;
			if (readOnlyGetterReg.match(proc))
			{
				out.push('// [vslice-getter] ' + proc);
				continue;
			}
			if (propAccessorReg.match(proc))
				proc = propAccessorReg.replace(proc, '$1');

			if (!isShaderPrimary && proc.contains('function update('))
				proc = proc.replace('function update(', 'function onUpdate(');

			if (proc.contains('Null<'))
				proc = nullGenericReg.replace(proc, ':Dynamic');
			if (proc.contains('->') && proc.contains(':'))
				proc = fnTypeReg.replace(proc, ':Dynamic');
			if (proc.contains(':'))
				proc = vsliceEvtTypeReg.replace(proc, ':Dynamic');

			if (proc.contains('function ') && proc.contains('='))
			{
				var fnParenStart:Int = proc.indexOf('(', proc.indexOf('function '));
				var fnParenEnd:Int = (fnParenStart != -1) ? proc.indexOf(')', fnParenStart) : -1;
				if (fnParenStart != -1 && fnParenEnd > fnParenStart)
				{
					var sigPart = proc.substr(fnParenStart, fnParenEnd - fnParenStart + 1);
					if (sigPart.contains('='))
					{
						var fixedSig = defaultParamReg.replace(sigPart, '$1?$2');
						proc = proc.substr(0, fnParenStart) + fixedSig + proc.substr(fnParenEnd + 1);
					}
				}
			}

			if (proc.contains('function onCountdownStep'))
				inCountdownStepFunc = true;
			else if (proc.contains('function '))
				inCountdownStepFunc = false;

			for (efunc in eventFuncs)
			{
				if (proc.contains('function ' + efunc))
				{
					var emptyReg = new EReg('function\\s+' + efunc + '\\s*\\(\\s*\\)', 'g');
					if (emptyReg.match(proc))
					{
						proc = emptyReg.replace(proc, 'function ' + efunc + '(?event:Dynamic)');
					}
					else
					{
						var argReg = new EReg('function\\s+' + efunc + '\\s*\\(\\s*([a-zA-Z_][a-zA-Z0-9_]*)', 'g');
						if (argReg.match(proc) && !proc.contains('(?'))
							proc = argReg.replace(proc, 'function ' + efunc + '(?$1');
					}
				}
			}
			if (!inCountdownStepFunc && proc.contains('event.step')) proc = proc.replace('event.step', 'curStep');
			if (proc.contains('event.note.noteData.getMustHitNote()'))
				proc = proc.replace('event.note.noteData.getMustHitNote()', '(event != null && event.note != null && event.note.noteData != null && Reflect.hasField(event.note.noteData, "getMustHitNote") ? event.note.noteData.getMustHitNote() : (event != null && event.mustPress != null ? event.mustPress : true))');
			if (proc.contains('event.note.noteData.getDirection()'))
				proc = proc.replace('event.note.noteData.getDirection()', '(event != null && event.note != null && event.note.noteData != null && Reflect.hasField(event.note.noteData, "getDirection") ? event.note.noteData.getDirection() : (event != null && event.note != null && event.note.direction != null ? event.note.direction : (event != null && event.noteData != null ? event.noteData : 0)))');
			if (proc.contains('.contains('))
				proc = replaceContainsCalls(proc);
			if (proc.contains('event.beat')) proc = proc.replace('event.beat', 'curBeat');
			var handledSafeNav = false;
			if (proc.contains('?.'))
			{
				function tryDesugarSafeNavAssign(stmt:String):String
				{
					if (stmt == null || !stmt.contains('?.') || !stmt.contains('=')) return null;
					var eqPos:Int = findTopLevelAssignEq(stmt);
					if (eqPos <= 0) return null;
					var opStart:Int = eqPos;
					if (opStart > 0)
					{
						var pch:String = stmt.charAt(opStart - 1);
						if (pch == '+' || pch == '-' || pch == '*' || pch == '/' || pch == '%' || pch == '&' || pch == '|' || pch == '^')
							opStart--;
					}
					var lhs = stmt.substr(0, opStart);
					var qPos:Int = findOutsideStringsAndComments(lhs, '?.', 0);
					if (qPos <= 0 || lhs.contains(';')) return null;
					if (!lhs.contains('(') && !lhs.contains('['))
					{
						var chainParts:Array<String> = lhs.trim().split('?.');
						var guards:Array<String> = [];
						var accum = '';
						for (ci in 0...(chainParts.length - 1))
						{
							var seg = chainParts[ci].trim();
							if (seg.length == 0 || seg.contains(' ')) { guards = []; break; }
							accum = (accum.length == 0) ? seg : (accum + '.' + seg);
							guards.push(accum + ' != null');
						}
						if (guards.length > 0)
						{
							var lhsClean = lhs.replace('?.', '.');
							var rhsPart:String = desugarSafeNavExpression(stmt.substr(opStart));
							var bodyStmt = (lhsClean + rhsPart).trim();
							return 'if (' + guards.join(' && ') + ') { ' + bodyStmt + ' }' + (bodyStmt.endsWith(';') ? ';' : '');
						}
						return null;
					}
					// receiver contains calls/indexing (e.g. DpzKapiPlayStateModule.tweens?.active = false;)
					var lastQ = -1;
					var scanBracket = 0;
					var scanParen = 0;
					var inStr = '';
					var si = 0;
					while (si < lhs.length)
					{
						var ch:String = lhs.charAt(si);
						if (inStr.length > 0)
						{
							if (ch == '\\') { si += 2; continue; }
							if (ch == inStr) inStr = '';
							si++;
							continue;
						}
						if (ch == '"' || ch == "'") { inStr = ch; si++; continue; }
						if (ch == '/' && si + 1 < lhs.length && lhs.charAt(si + 1) == '/') break;
						if (ch == '/' && si + 1 < lhs.length && lhs.charAt(si + 1) == '*')
						{
							var endC:Int = lhs.indexOf('*/', si + 2);
							if (endC < 0) break;
							si = endC + 2;
							continue;
						}
						if (ch == '[') scanBracket++;
						else if (ch == ']' && scanBracket > 0) scanBracket--;
						else if (ch == '(') scanParen++;
						else if (ch == ')' && scanParen > 0) scanParen--;
						else if (ch == '?' && si + 1 < lhs.length && lhs.charAt(si + 1) == '.' && scanBracket == 0 && scanParen == 0)
						{
							lastQ = si;
							si += 2;
							continue;
						}
						si++;
					}
					var indentMatch = '';
					var rawLhsTrimmed:String = lhs.ltrim();
					if (lhs.length > rawLhsTrimmed.length)
						indentMatch = lhs.substr(0, lhs.length - rawLhsTrimmed.length);
					var adjLastQ:Int = (lastQ >= 0) ? (lastQ - indentMatch.length) : -1;
					if (adjLastQ > 0)
					{
						var lhsRecv = rawLhsTrimmed.substr(0, adjLastQ).trim();
						var lhsTail = rawLhsTrimmed.substr(adjLastQ + 2).trim();
						var startsKw = lhsRecv.startsWith('if ') || lhsRecv.startsWith('if(')
							|| lhsRecv.startsWith('else ') || lhsRecv.startsWith('while ')
							|| lhsRecv.startsWith('for ') || lhsRecv.startsWith('return ')
							|| lhsRecv.startsWith('var ') || lhsRecv.startsWith('final ');
						if (!startsKw && lhsRecv.length > 0 && lhsTail.length > 0)
						{
							var rhsFull = stmt.substr(opStart).trim();
							var hasSemi:Bool = rhsFull.endsWith(';');
							var rhsNoSemi:String = hasSemi ? rhsFull.substr(0, rhsFull.length - 1).trim() : rhsFull;
							var tailClean:String = desugarSafeNavExpression(lhsTail);
							var rhsClean:String = desugarSafeNavExpression(rhsNoSemi);
							var recvClean:String = desugarSafeNavExpression(lhsRecv);
							return indentMatch + '((function(__q:Dynamic) { if (__q != null) return (__q.' + tailClean + ' ' + rhsClean + '); return null; })(' + recvClean + '))' + (hasSemi ? ';' : '');
						}
					}
					return null;
				}

				handledSafeNav = false;
				if (proc.contains('='))
				{
					var directAssign:String = tryDesugarSafeNavAssign(proc);
					if (directAssign != null)
					{
						proc = directAssign;
						handledSafeNav = true;
					}
					else
					{
						// Handle single-line control flow with ?. assignment (e.g. `if (cond) obj?.prop?.field = val;`)
						var tLine:String = proc.ltrim();
						var lineIndent:String = (proc.length > tLine.length) ? proc.substr(0, proc.length - tLine.length) : '';
						var ctrlHeader:String = null;
						var ctrlBody:String = null;
						var parenStart:Int = -1;
						if (tLine.startsWith('else if ') || tLine.startsWith('else if('))
							parenStart = tLine.indexOf('(');
						else if (tLine.startsWith('if ') || tLine.startsWith('if(') || tLine.startsWith('while ') || tLine.startsWith('while(') || tLine.startsWith('for ') || tLine.startsWith('for('))
							parenStart = tLine.indexOf('(');
						else if (tLine.startsWith('else '))
						{
							ctrlHeader = 'else';
							ctrlBody = tLine.substr(5).trim();
						}
						if (parenStart > 0)
						{
							var pDepth = 0;
							var pStr = '';
							var pEnd = -1;
							var pi = parenStart;
							while (pi < tLine.length)
							{
								var pch:String = tLine.charAt(pi);
								if (pStr.length > 0)
								{
									if (pch == '\\') { pi += 2; continue; }
									if (pch == pStr) pStr = '';
									pi++;
									continue;
								}
								if (pch == '"' || pch == "'") { pStr = pch; pi++; continue; }
								if (pch == '(') pDepth++;
								else if (pch == ')')
								{
									pDepth--;
									if (pDepth == 0) { pEnd = pi; break; }
								}
								pi++;
							}
							if (pEnd > parenStart)
							{
								ctrlHeader = tLine.substr(0, pEnd + 1);
								ctrlBody = tLine.substr(pEnd + 1).trim();
							}
						}
						if (ctrlHeader != null && ctrlBody != null && ctrlBody.length > 0 && !ctrlBody.startsWith('{'))
						{
							var semiIdx:Int = ctrlBody.indexOf(';');
							if (semiIdx < 0 || semiIdx == ctrlBody.length - 1)
							{
								var innerDesugared:String = tryDesugarSafeNavAssign(ctrlBody);
								if (innerDesugared != null)
								{
									var headerDesugared:String = desugarSafeNavExpression(ctrlHeader);
									proc = lineIndent + headerDesugared + ' { ' + innerDesugared + ' }';
									handledSafeNav = true;
								}
							}
						}
					}
				}
				if (!handledSafeNav)
				{
					var tProc = proc.trim();
					var isStmtCall = tProc.endsWith(');') && !tProc.startsWith('if') && !tProc.startsWith('while')
						&& !tProc.startsWith('for') && !tProc.startsWith('return') && !tProc.startsWith('var ')
						&& !tProc.startsWith('final ') && !tProc.contains('=');
					if (isStmtCall)
					{
						var pIdx:Int = tProc.indexOf('(');
						var prefix:String = (pIdx > 0) ? tProc.substr(0, pIdx) : '';
						if (prefix.contains('?.'))
						{
							var chainParts:Array<String> = prefix.split('?.');
							var guards:Array<String> = [];
							var accum = '';
							for (ci in 0...(chainParts.length - 1))
							{
								var seg = chainParts[ci].trim();
								if (seg.length == 0 || seg.contains(' ')) { guards = []; break; }
								accum = (accum.length == 0) ? seg : (accum + '.' + seg);
								guards.push(accum + ' != null');
							}
							if (guards.length > 0)
							{
								proc = 'if (' + guards.join(' && ') + ') { ' + tProc.replace('?.', '.') + ' };';
								handledSafeNav = true;
							}
						}
					}
				}
				if (!handledSafeNav)
					proc = desugarSafeNavExpression(proc);
			}

			if (proc.contains('case'))
				proc = rewriteSwitchCasePatterns(proc);

			for (sName in shaders.keys())
			{
				if (proc.contains('new ' + sName + '()'))
				{
					var glslStr = shaders.get(sName).replace('\r', '').replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n');
					proc = proc.replace('new ' + sName + '()', 'new FlxRuntimeShader("' + glslStr + '")');
				}
			}

			if (proc.contains(' is '))
			{
				// rewrite Haxe 4 expr is type -> Std.isOfType(expr, type) (skipping quoted strings)
				var trimmedIs = proc.trim();
				if (!trimmedIs.startsWith('//') && !trimmedIs.startsWith('*'))
				{
					var reIs = ~/([A-Za-z_][A-Za-z0-9_.\)\]]*)\s+is\s+([A-Z][A-Za-z0-9_.]*)/g;
					if (!proc.contains('"') && !proc.contains("'"))
						proc = reIs.replace(proc, 'Std.isOfType($1, $2)');
					else
					{
						// safe rewrite outside string literals: only apply when is is not inside quotes
						var qOpen = 0;
						var idxIs:Int = proc.indexOf(' is ');
						if (idxIs > 0)
						{
							for (ci in 0...idxIs)
							{
								var ch = proc.charAt(ci);
								if (ch == '"' || ch == "'") qOpen++;
							}
							if (qOpen % 2 == 0)
								proc = reIs.replace(proc, 'Std.isOfType($1, $2)');
						}
					}
				}
			}

			if (proc.contains('onRestart();'))
				proc = proc.replace('onRestart();', 'onRestart.dispatch([{}]);');

			if (proc.contains('cast(') || proc.contains('cast ('))
				proc = stripCastExpressions(proc);
			if (proc.contains('cast '))
			{
				// strip bare Haxe cast expr outside strings/comments (unsupported by hscript-iris 1.1.3)
				var trimmedC = proc.trim();
				if (!trimmedC.startsWith('//') && !trimmedC.startsWith('*') && findOutsideStringsAndComments(proc, 'cast ') >= 0)
				{
					var reBareCast = ~/\bcast\s+(?=[A-Za-z_({\["'])/g;
					proc = reBareCast.map(proc, function(r:EReg):String {
						var mPos:Int = r.matchedPos().pos;
						var inS = false;
						var inD = false;
						var escC = false;
						var ci = 0;
						while (ci < mPos)
						{
							var ch:String = proc.charAt(ci);
							if (escC) { escC = false; ci++; continue; }
							if ((inS || inD) && ch == '\\') { escC = true; ci++; continue; }
							if (!inD && ch == "'") { inS = !inS; ci++; continue; }
							if (!inS && ch == '"') { inD = !inD; ci++; continue; }
							if (!inS && !inD && ch == '/' && ci + 1 < mPos && proc.charAt(ci + 1) == '/') return r.matched(0);
							ci++;
						}
						return (inS || inD) ? r.matched(0) : '';
					});
				}
			}

			if (proc.contains('->') && findOutsideStringsAndComments(proc, '->') >= 0)
			{
				proc = arrowReg.map(proc, function(r:EReg):String {
					var mPos:Int = r.matchedPos().pos;
					var inS = false;
					var inD = false;
					var escCh = false;
					var inCmt = false;
					var ci = 0;
					while (ci < mPos)
					{
						var c:String = proc.charAt(ci);
						if (escCh) { escCh = false; ci++; continue; }
						if ((inS || inD) && c == '\\') { escCh = true; ci++; continue; }
						if (!inD && c == "'") { inS = !inS; ci++; continue; }
						if (!inS && c == '"') { inD = !inD; ci++; continue; }
						if (!inS && !inD && c == '/' && ci + 1 < mPos && proc.charAt(ci + 1) == '/') { inCmt = true; break; }
						ci++;
					}
					if (inS || inD || inCmt)
						return r.matched(0);

					var rawParams = r.matched(1).trim();
					if (rawParams.startsWith('(') && rawParams.endsWith(')'))
						rawParams = rawParams.substr(1, rawParams.length - 2);
					// strip Haxe type annotations on lambda parameters (e.g. (num:Float) -> function(num))
					var paramList:Array<String> = [];
					if (rawParams.trim().length > 0)
					{
						for (part in rawParams.split(','))
						{
							var pClean = part.trim();
							var colIdx:Int = pClean.indexOf(':');
							if (colIdx > 0) pClean = pClean.substr(0, colIdx).trim();
							if (pClean.length > 0) paramList.push(pClean);
						}
					}
					var cleanParams = paramList.join(', ');
					var afterTrim:String = r.matchedRight().ltrim();
					var isBlockOrStmt = false;
					if (afterTrim.length > 0)
					{
						isBlockOrStmt = (afterTrim.charAt(0) == '{')
							|| afterTrim.startsWith('if ') || afterTrim.startsWith('if(')
							|| afterTrim.startsWith('for ') || afterTrim.startsWith('for(')
							|| afterTrim.startsWith('while ') || afterTrim.startsWith('while(')
							|| afterTrim.startsWith('switch ') || afterTrim.startsWith('switch(');
					}
					else
					{
						// multi-line lambda: peek ahead to the next non-empty, non-comment line for '{'
						for (la in (lineIdx + 1)...Std.int(Math.min(lines.length, lineIdx + 6)))
						{
							var nextTr:String = lines[la].trim();
							if (nextTr.length == 0 || nextTr.startsWith('//')) continue;
							isBlockOrStmt = nextTr.startsWith('{');
							break;
						}
					}
					return isBlockOrStmt ? ('function(' + cleanParams + ') ') : ('function(' + cleanParams + ') return ');
				});
			}

			var fwdIfRe = ~/^\s*if\s*\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*[!=]=\s*null\s*\)/;
			if (!handledSafeNav && fwdIfRe.match(proc))
			{
				var fwdVar:String = fwdIfRe.matched(1);
				var declRe = new EReg('^\\s*(?:var|final)\\s+' + fwdVar + '(?:\\b|\\s|:|=)', '');
				for (la in (lineIdx + 1)...Std.int(Math.min(lines.length, lineIdx + 6)))
				{
					var laTrim:String = lines[la].trim();
					var cIdx:Int = laTrim.indexOf('}');
					var oIdx:Int = laTrim.indexOf('{');
					if ((cIdx >= 0 && (oIdx < 0 || cIdx < oIdx))
						|| laTrim.startsWith('for') || laTrim.startsWith('while')
						|| laTrim.startsWith('function') || laTrim.startsWith('else'))
						break;
					if (declRe.match(lines[la]))
					{
						proc = 'var ' + fwdVar + ':Dynamic = null; ' + proc;
						break;
					}
				}
			}

			// repair omitted trailing
			var procTrimR:String = proc.rtrim();
			if (procTrimR.endsWith('})'))
			{
				for (la in (lineIdx + 1)...Std.int(Math.min(lines.length, lineIdx + 4)))
				{
					var nextTr:String = lines[la].trim();
					if (nextTr.length == 0 || nextTr.startsWith('//')) continue;
					var c0:Int = nextTr.charCodeAt(0);
					var startsIdent = (c0 >= 65 && c0 <= 90) || (c0 >= 97 && c0 <= 122) || c0 == 95;
					if (startsIdent && !nextTr.startsWith('else') && !nextTr.startsWith('catch') && !nextTr.startsWith('while'))
						proc = procTrimR + ';';
					break;
				}
			}

			// prevent hscript Parser.parseExprNext from treating a preceding } block statement as a call target
			// when safe-nav desugaring rewrote a statement starting with an identifier into ((function(__q:Dynamic)...))
			if (proc.ltrim().startsWith('(') && !trimmed.startsWith('('))
			{
				var prevIdx:Int = out.length - 1;
				while (prevIdx >= 0)
				{
					var prevTr = out[prevIdx].trim();
					if (prevTr.length == 0 || prevTr.startsWith('//')) { prevIdx--; continue; }
					var cmtPos:Int = findOutsideStringsAndComments(out[prevIdx], '//', 0);
					var codePart:String = (cmtPos >= 0) ? out[prevIdx].substr(0, cmtPos).rtrim() : out[prevIdx].rtrim();
					if (codePart.endsWith('}'))
					{
						var tailCmt:String = (cmtPos >= 0) ? (' ' + out[prevIdx].substr(cmtPos).ltrim()) : '';
						out[prevIdx] = codePart + ';' + tailCmt;
					}
					break;
				}
			}

			out.push(proc);
		}
		if (ctorDeferredLines.length > 0)
		{
			for (dl in ctorDeferredLines)
				out.push(dl);
		}
		var finalCode:String = desugarForKeyValue(out.join('\n'));
		if (_preprocessHxcCacheCount >= 256)
		{
			_preprocessHxcCache.clear();
			_preprocessHxcCacheCount = 0;
		}
		_preprocessHxcCache.set(code, finalCode);
		_preprocessHxcCacheCount++;
		return finalCode;
	}

	static function desugarSingleQuoteInterpolation(src:String):String
	{
		if (src == null || src.indexOf('$') == -1 || src.indexOf("'") == -1) return src;
		var out = new StringBuf();
		var n:Int = src.length;
		var i = 0;

		inline function isIdentStart(c:Int):Bool
			return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95;
		inline function isIdentCont(c:Int):Bool
			return isIdentStart(c) || (c >= 48 && c <= 57);

		while (i < n)
		{
			var ch = src.charCodeAt(i);
			// line comment
			if (ch == 47 && i + 1 < n && src.charCodeAt(i + 1) == 47)
			{
				while (i < n && src.charCodeAt(i) != 10)
				{
					out.addChar(src.charCodeAt(i));
					i++;
				}
				continue;
			}
			// block comment
			if (ch == 47 && i + 1 < n && src.charCodeAt(i + 1) == 42)
			{
				out.add('/*');
				i += 2;
				while (i < n)
				{
					if (src.charCodeAt(i) == 42 && i + 1 < n && src.charCodeAt(i + 1) == 47)
					{
						out.add('*/');
						i += 2;
						break;
					}
					out.addChar(src.charCodeAt(i));
					i++;
				}
				continue;
			}
			// double-quoted string (no interpolation in Haxe)
			if (ch == 34)
			{
				out.addChar(34);
				i++;
				while (i < n)
				{
					var c = src.charCodeAt(i);
					out.addChar(c);
					i++;
					if (c == 92 && i < n)
					{
						out.addChar(src.charCodeAt(i));
						i++;
					}
					else if (c == 34) break;
				}
				continue;
			}
			// single-quoted string
			if (ch == 39)
			{
				var start:Int = i;
				i++;
				var parts:Array<String> = [];
				var lit = new StringBuf();
				var hasInterp = false;
				var terminated = false;
				while (i < n)
				{
					var c = src.charCodeAt(i);
					if (c == 92 && i + 1 < n)
					{
						lit.addChar(c);
						lit.addChar(src.charCodeAt(i + 1));
						i += 2;
						continue;
					}
					if (c == 39)
					{
						terminated = true;
						i++;
						break;
					}
					if (c == 36 && i + 1 < n) // '$'
					{
						var nxt = src.charCodeAt(i + 1);
						if (nxt == 36) // '$$'
						{
							lit.addChar(36);
							hasInterp = true;
							i += 2;
							continue;
						}
						else if (nxt == 123) // '${...}'
						{
							var j:Int = i + 2;
							var bDepth = 1;
							while (j < n && bDepth > 0)
							{
								var jc = src.charCodeAt(j);
								if (jc == 34 || jc == 39)
								{
									var q = jc;
									j++;
									while (j < n)
									{
										if (src.charCodeAt(j) == 92) { j += 2; continue; }
										if (src.charCodeAt(j) == q) { j++; break; }
										j++;
									}
									continue;
								}
								if (jc == 123) bDepth++;
								else if (jc == 125) bDepth--;
								j++;
							}
							if (bDepth == 0)
							{
								hasInterp = true;
								var ls:String = lit.toString();
								if (ls.length > 0) parts.push("'" + ls + "'");
								lit = new StringBuf();
								var exprStr:String = src.substr(i + 2, (j - 1) - (i + 2));
								parts.push('Std.string(' + exprStr + ')');
								i = j;
								continue;
							}
						}
						else if (isIdentStart(nxt)) // '$ident'
						{
							var j:Int = i + 2;
							while (j < n && isIdentCont(src.charCodeAt(j))) j++;
							hasInterp = true;
							var ls:String = lit.toString();
							if (ls.length > 0) parts.push("'" + ls + "'");
							lit = new StringBuf();
							var idStr:String = src.substr(i + 1, j - (i + 1));
							parts.push('Std.string(' + idStr + ')');
							i = j;
							continue;
						}
					}
					lit.addChar(c);
					i++;
				}
				if (!terminated || !hasInterp)
				{
					out.add(src.substr(start, i - start));
				}
				else
				{
					var ls:String = lit.toString();
					if (ls.length > 0) parts.push("'" + ls + "'");
					if (parts.length == 0) out.add("''");
					else if (parts.length == 1) out.add(parts[0]);
					else out.add('(' + parts.join(' + ') + ')');
				}
				continue;
			}
			out.addChar(ch);
			i++;
		}
		return out.toString();
	}

	public static function kvPairs(col:Dynamic):Array<Dynamic>
	{
		var res:Array<Dynamic> = [];
		if (col == null) return res;
		if (Std.isOfType(col, Array))
		{
			var arr:Array<Dynamic> = cast col;
			for (idx in 0...arr.length)
				res.push({ key: idx, value: arr[idx] });
			return res;
		}
		try
		{
			var keysFn:Dynamic = Reflect.field(col, 'keys');
			var getFn:Dynamic = Reflect.field(col, 'get');
			if (Reflect.isFunction(keysFn) && Reflect.isFunction(getFn))
			{
				var it:Dynamic = Reflect.callMethod(col, keysFn, []);
				if (it != null)
				{
					while (Reflect.callMethod(it, Reflect.field(it, 'hasNext'), []) == true)
					{
						var k:Dynamic = Reflect.callMethod(it, Reflect.field(it, 'next'), []);
						var v:Dynamic = Reflect.callMethod(col, getFn, [k]);
						res.push({ key: k, value: v });
					}
				}
				return res;
			}
		}
		catch (_:Dynamic) {}
		return res;
	}

	static function desugarForKeyValue(src:String):String
	{
		if (src == null || src.indexOf('=>') == -1 || src.indexOf('for') == -1) return src;
		var cur:String = src;
		var kvReg = ~/for\s*\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*=>\s*([A-Za-z_][A-Za-z0-9_]*)\s+in\s+/;
		var seqIdx = 0;
		var safety = 0;
		while (kvReg.match(cur) && safety < 64)
		{
			safety++;
			var mPos = kvReg.matchedPos();
			var keyVar:String = kvReg.matched(1);
			var valVar:String = kvReg.matched(2);
			var afterIn:Int = mPos.pos + mPos.len;
			var len:Int = cur.length;
			var pDepth = 1;
			var p:Int = afterIn;
			while (p < len && pDepth > 0)
			{
				var c = cur.charCodeAt(p);
				if (c == 34 || c == 39)
				{
					var q = c;
					p++;
					while (p < len)
					{
						if (cur.charCodeAt(p) == 92) { p += 2; continue; }
						if (cur.charCodeAt(p) == q) { p++; break; }
						p++;
					}
					continue;
				}
				if (c == 40) pDepth++;
				else if (c == 41) pDepth--;
				p++;
			}
			if (pDepth != 0) break;

			var iterExpr:String = cur.substr(afterIn, (p - 1) - afterIn).trim();
			var kvName = '__vskv_' + seqIdx;
			seqIdx++;
			var header = 'for (' + kvName + ' in VSliceKvPairs(' + iterExpr + ')) ';

			var bodyStart:Int = p;
			while (bodyStart < len)
			{
				var wc = cur.charCodeAt(bodyStart);
				if (wc == 32 || wc == 9 || wc == 10 || wc == 13) bodyStart++;
				else break;
			}
			var decls = 'var ' + keyVar + ' = ' + kvName + '.key; var ' + valVar + ' = ' + kvName + '.value; ';
			if (bodyStart < len && cur.charCodeAt(bodyStart) == 123) // '{'
			{
				cur = cur.substr(0, mPos.pos) + header + cur.substr(p, bodyStart - p + 1) + ' ' + decls + cur.substr(bodyStart + 1);
			}
			else
			{
				// single-statement loop body up to matching;
				var sEnd:Int = bodyStart;
				var bdP = 0;
				var bdB = 0;
				while (sEnd < len)
				{
					var sc = cur.charCodeAt(sEnd);
					if (sc == 34 || sc == 39)
					{
						var q = sc;
						sEnd++;
						while (sEnd < len)
						{
							if (cur.charCodeAt(sEnd) == 92) { sEnd += 2; continue; }
							if (cur.charCodeAt(sEnd) == q) { sEnd++; break; }
							sEnd++;
						}
						continue;
					}
					if (sc == 40 || sc == 91) bdP++;
					else if (sc == 41 || sc == 93) bdP--;
					else if (sc == 123) bdB++;
					else if (sc == 125) bdB--;
					else if (sc == 59 && bdP <= 0 && bdB <= 0) { sEnd++; break; }
					sEnd++;
				}
				var stmt = cur.substr(bodyStart, sEnd - bodyStart);
				cur = cur.substr(0, mPos.pos) + header + '{ ' + decls + stmt + ' }' + cur.substr(sEnd);
			}
		}
		return cur;
	}

	public static function stripCommentsAndStringsSameLength(src:String):String
	{
		if (src == null || src.length == 0) return '';
		var out = new StringBuf();
		var len:Int = src.length;
		var i = 0;
		while (i < len)
		{
			var c:Int = src.charCodeAt(i);
			if (c == 34 || c == 39) // '"' or "'"
			{
				var q:Int = c;
				out.addChar(32);
				i++;
				while (i < len)
				{
					var sc:Int = src.charCodeAt(i);
					if (sc == 92 && i + 1 < len)
					{
						out.addChar(32);
						var escN:Int = src.charCodeAt(i + 1);
						out.addChar((escN == 10 || escN == 13) ? escN : 32);
						i += 2;
						continue;
					}
					out.addChar((sc == 10 || sc == 13) ? sc : 32);
					i++;
					if (sc == q) break;
				}
				continue;
			}
			if (c == 47 && i + 1 < len)
			{
				var nc:Int = src.charCodeAt(i + 1);
				if (nc == 47) // '//'
				{
					while (i < len)
					{
						var lc:Int = src.charCodeAt(i);
						if (lc == 10 || lc == 13) break;
						out.addChar(32);
						i++;
					}
					continue;
				}
				if (nc == 42) // '/*'
				{
					out.addChar(32);
					out.addChar(32);
					i += 2;
					while (i < len)
					{
						var bc:Int = src.charCodeAt(i);
						if (bc == 42 && i + 1 < len && src.charCodeAt(i + 1) == 47)
						{
							out.addChar(32);
							out.addChar(32);
							i += 2;
							break;
						}
						out.addChar((bc == 10 || bc == 13) ? bc : 32);
						i++;
					}
					continue;
				}
			}
			out.addChar(c);
			i++;
		}
		return out.toString();
	}

	static function findOutsideStringsAndComments(s:String, pat:String, startPos:Int = 0):Int
	{
		var len:Int = s.length;
		var pLen:Int = pat.length;
		var i:Int = startPos;
		while (i <= len - pLen)
		{
			var c:Int = s.charCodeAt(i);
			if (c == 34 || c == 39)
			{
				var q:Int = c;
				i++;
				while (i < len)
				{
					if (s.charCodeAt(i) == 92) { i += 2; continue; }
					if (s.charCodeAt(i) == q) { i++; break; }
					i++;
				}
				continue;
			}
			if (c == 47 && i + 1 < len)
			{
				var nc:Int = s.charCodeAt(i + 1);
				if (nc == 47) break;
				if (nc == 42)
				{
					i += 2;
					while (i + 1 < len && !(s.charCodeAt(i) == 42 && s.charCodeAt(i + 1) == 47)) i++;
					i += 2;
					continue;
				}
			}
			if (s.substr(i, pLen) == pat) return i;
			i++;
		}
		return -1;
	}

	static function desugarSafeNavExpression(src:String, depth:Int = 0):String
	{
		if (src == null || !src.contains('?.') || depth > 8) return src;
		var cur:String = src;
		var guard = 0;
		while (guard++ < 16)
		{
			var qPos:Int = findOutsideStringsAndComments(cur, '?.', 0);
			if (qPos <= 0) break;

			var rEnd:Int = qPos;
			while (rEnd > 0 && (cur.charCodeAt(rEnd - 1) == 32 || cur.charCodeAt(rEnd - 1) == 9)) rEnd--;
			var rStart:Int = rEnd;
			var needOperand = true;
			while (rStart > 0)
			{
				var ch:Int = cur.charCodeAt(rStart - 1);
				if ((ch == 41 || ch == 93) && needOperand)
				{
					var closeCh:Int = ch;
					var openCh:Int = (ch == 41) ? 40 : 91;
					var bal = 0;
					var k:Int = rStart - 1;
					while (k >= 0)
					{
						var kc:Int = cur.charCodeAt(k);
						if (kc == 34 || kc == 39)
						{
							var q:Int = kc;
							k--;
							while (k >= 0)
							{
								if (cur.charCodeAt(k) == q && (k == 0 || cur.charCodeAt(k - 1) != 92)) break;
								k--;
							}
						}
						else if (kc == closeCh) bal++;
						else if (kc == openCh)
						{
							bal--;
							if (bal == 0) break;
						}
						k--;
					}
					if (bal != 0 || k < 0) break;
					rStart = k;
					needOperand = false;
					continue;
				}
				var isIdCh = ((ch >= 65 && ch <= 90) || (ch >= 97 && ch <= 122) || (ch >= 48 && ch <= 57) || ch == 95);
				if (isIdCh)
				{
					rStart--;
					while (rStart > 0)
					{
						var ch2:Int = cur.charCodeAt(rStart - 1);
						if ((ch2 >= 65 && ch2 <= 90) || (ch2 >= 97 && ch2 <= 122) || (ch2 >= 48 && ch2 <= 57) || ch2 == 95)
							rStart--;
						else
							break;
					}
					needOperand = false;
					continue;
				}
				if (ch == 46 && !needOperand)
				{
					rStart--;
					needOperand = true;
					continue;
				}
				break;
			}
			var recvRaw = cur.substr(rStart, rEnd - rStart).trim();
			if (recvRaw.length == 0)
			{
				cur = cur.substr(0, qPos) + '.' + cur.substr(qPos + 2);
				continue;
			}
			var recv:String = desugarSafeNavExpression(recvRaw, depth + 1);

			var fStart:Int = qPos + 2;
			while (fStart < cur.length && (cur.charCodeAt(fStart) == 32 || cur.charCodeAt(fStart) == 9)) fStart++;
			var fEnd:Int = fStart;
			while (fEnd < cur.length)
			{
				var fc:Int = cur.charCodeAt(fEnd);
				if ((fc >= 65 && fc <= 90) || (fc >= 97 && fc <= 122) || (fc >= 48 && fc <= 57) || fc == 95)
					fEnd++;
				else
					break;
			}
			var memName = cur.substr(fStart, fEnd - fStart);
			if (memName.length == 0)
			{
				cur = cur.substr(0, qPos) + '.' + cur.substr(qPos + 2);
				continue;
			}
			var stepEnd:Int = fEnd;
			var callArgsPart = '';
			var wsCheck:Int = stepEnd;
			while (wsCheck < cur.length && (cur.charCodeAt(wsCheck) == 32 || cur.charCodeAt(wsCheck) == 9)) wsCheck++;
			if (wsCheck < cur.length && cur.charCodeAt(wsCheck) == 40)
			{
				var bal = 0;
				var p:Int = wsCheck;
				while (p < cur.length)
				{
					var pc:Int = cur.charCodeAt(p);
					if (pc == 34 || pc == 39)
					{
						var q:Int = pc;
						p++;
						while (p < cur.length)
						{
							if (cur.charCodeAt(p) == 92) { p += 2; continue; }
							if (cur.charCodeAt(p) == q) { p++; break; }
							p++;
						}
						continue;
					}
					if (pc == 40) bal++;
					else if (pc == 41)
					{
						bal--;
						if (bal == 0) { p++; break; }
					}
					p++;
				}
				if (bal == 0)
				{
					var innerArgs = cur.substr(wsCheck + 1, (p - 1) - (wsCheck + 1));
					callArgsPart = '(' + desugarSafeNavExpression(innerArgs, depth + 1) + ')';
					stepEnd = p;
				}
			}

			var isPendingMultilineCall = (callArgsPart.length == 0 && wsCheck < cur.length && cur.charCodeAt(wsCheck) == 40);
			var wrapped:String = isPendingMultilineCall
				? ('((function(__q:Dynamic) { if (__q != null && __q.' + memName + ' != null) return __q.' + memName + '; return __vsliceNoopFn; })(' + recv + '))')
				: ('((function(__q:Dynamic) { if (__q != null) return __q.' + memName + callArgsPart + '; return null; })(' + recv + '))');
			cur = cur.substr(0, rStart) + wrapped + cur.substr(stepEnd);
		}
		return cur;
	}

	static function countOccurrences(str:String, sub:String):Int
	{
		if (str == null || sub == null || sub.length == 0) return 0;
		var count = 0;
		var pos = 0;
		while ((pos = str.indexOf(sub, pos)) != -1)
		{
			count++;
			pos += sub.length;
		}
		return count;
	}

	static function countBracesOutsideStringsAndComments(line:String, inBlock:Bool, inStr:Int = 0):{open:Int, close:Int, inBlock:Bool, inStr:Int}
	{
		var open = 0;
		var close = 0;
		if (line == null) return {open: 0, close: 0, inBlock: inBlock, inStr: inStr};
		var len:Int = line.length;
		var i = 0;
		while (i < len)
		{
			var ch:Int = line.charCodeAt(i);
			if (inBlock)
			{
				if (ch == 42 && i + 1 < len && line.charCodeAt(i + 1) == 47)
				{
					inBlock = false;
					i += 2;
					continue;
				}
				i++;
				continue;
			}
			if (inStr != 0)
			{
				if (ch == 92) { i += 2; continue; }
				if (ch == inStr) inStr = 0;
				i++;
				continue;
			}
			if (ch == 47 && i + 1 < len)
			{
				var nxt:Int = line.charCodeAt(i + 1);
				if (nxt == 47) break;
				if (nxt == 42) { inBlock = true; i += 2; continue; }
			}
			if (ch == 34 || ch == 39) { inStr = ch; i++; continue; }
			if (ch == 123) open++;
			else if (ch == 125) close++;
			i++;
		}
		return {open: open, close: close, inBlock: inBlock, inStr: inStr};
	}

	static var _songStoryEntries:Array<{
		script:psychlua.HScript,
		config:Dynamic,
		startDone:Bool,
		startActive:Bool
	}> = [];
	static var _restoreCamHudOnCutsceneEnd:Bool = true;

	public static function resetSongStoryState()
	{
		_songStoryEntries = [];
		_restoreCamHudOnCutsceneEnd = true;
	}

	public static function markSongStoryStartDone()
	{
		for (e in _songStoryEntries)
			if (e != null) { e.startActive = false; e.startDone = true; }
	}

	public static function registerSongStoryConfig(hs:psychlua.HScript, config:Dynamic)
	{
		if (hs == null || config == null) return;
		var existing = null;
		for (e in _songStoryEntries)
		{
			if (e != null && e.script == hs)
			{
				existing = e;
				break;
			}
		}
		if (existing == null)
		{
			existing = { script: hs, config: config, startDone: false, startActive: false };
			_songStoryEntries.push(existing);
		}
		else
		{
			existing.config = config;
		}
		var ctrl = {
			finish: function(?fadeTween:Dynamic = null, ?destroys:Bool = true, ?skipped:Bool = false):Void {
				finishActiveSongCutscene(hs);
			},
			fadeOut: function(?time:Dynamic = null, ?force:Bool = false, ?cb:Dynamic = null):Void {
				finishActiveSongCutscene(hs);
				if (cb != null && Reflect.isFunction(cb))
					try { Reflect.callMethod(null, cb, []); } catch (_:Dynamic) {}
			},
			skip: function():Void { finishActiveSongCutscene(hs); },
			destroy: function():Void {},
			addProp: function(?p:Dynamic):Void {},
			timer: function(?time:Float = 0.0, ?cb:Dynamic = null):flixel.util.FlxTimer {
				return new flixel.util.FlxTimer().start(time != null ? time : 0.0, cb);
			}
		};
		hs.set('cutsceneController', ctrl);
	}

	static function resolveCurrentVariationForStory():String
	{
		if (activeSongVariation != null && activeSongVariation.length > 0 && activeSongVariation != 'default')
			return activeSongVariation.toLowerCase();
		var diff:String = Difficulty.getString(false);
		var low:String = diff != null ? diff.toLowerCase() : '';
		if (low == 'erect' || low == 'nightmare') return 'erect';
		if (low.indexOf('pico') >= 0) return 'pico';
		return 'default';
	}

	static function finishActiveSongCutscene(?targetHs:psychlua.HScript)
	{
		var ps = states.PlayState.instance;
		var anyFinished = false;
		for (e in _songStoryEntries)
		{
			if (e == null) continue;
			if (targetHs == null || e.script == targetHs)
			{
				if (e.startActive) anyFinished = true;
				e.startActive = false;
				e.startDone = true;
			}
		}
		if (ps == null) return;
		if (ps.camHUD != null && _restoreCamHudOnCutsceneEnd)
			ps.camHUD.visible = true;
		@:privateAccess ps.inCutscene = false;
		@:privateAccess ps.canPause = true;
		ps.isCameraOnForcedPos = false;
		if (ps.variables != null)
			ps.variables.set('_vslice_mayPauseGame', true);
		ps.moveCameraSection();
		if (anyFinished)
			ps.startCountdown();
	}

	public static function tryStartVSliceSongCutscene(ps:states.PlayState, countdownEv:Dynamic):Bool
	{
		if (ps == null || _songStoryEntries.length == 0 || states.PlayState.chartingMode || ps.isOnlineMatch())
			return false;

		var curVar:String = resolveCurrentVariationForStory();
		var isDefaultVar = (curVar == 'default' || curVar.length == 0);

		for (e in _songStoryEntries)
		{
			if (e == null || e.script == null || e.startDone || e.startActive) continue;
			var cutFn:Dynamic = e.script.exists('cutscene') ? e.script.get('cutscene') : null;
			if (!Reflect.isFunction(cutFn)) continue;

			var cfg:Dynamic = (e.config != null && e.config.start != null) ? e.config.start.cutscene : null;
			if (cfg != null)
			{
				if (cfg.enabled != true) continue;
				if (!isDefaultVar)
				{
					var forbid:Dynamic = cfg.forbiddenVariants;
					if (Std.isOfType(forbid, Array))
					{
						var arr:Array<Dynamic> = cast forbid;
						var blocked = false;
						for (fv in arr)
							if (Std.string(fv).toLowerCase() == curVar) { blocked = true; break; }
						if (blocked) continue;
					}
				}
				else if (!states.PlayState.isStoryMode && cfg.freeplay != true)
				{
					continue;
				}
			}

			e.startActive = true;
			_restoreCamHudOnCutsceneEnd = (ps.camHUD == null) ? true : ps.camHUD.visible;
			if (countdownEv != null && Reflect.isFunction(Reflect.field(countdownEv, 'cancel')))
				countdownEv.cancel();
			@:privateAccess ps.inCutscene = true;
			if (ps.variables != null)
				ps.variables.set('_vslice_mayPauseGame', true);

			try
			{
				Reflect.callMethod(null, cutFn, [false]);
			}
			catch (err:Dynamic)
			{
				trace('[VSliceModCompat] Error starting song cutscene: $err');
				finishActiveSongCutscene(e.script);
			}
			return true;
		}
		return false;
	}

	public static function replayKapiTrafficStartIfFinished(ps:states.PlayState)
	{
		if (ps == null || ps.hscriptArray == null) return;
		for (hs in ps.hscriptArray)
		{
			if (hs == null || !hs.isVSliceScript || !hs.exists('trafficSprite')) continue;
			var ts:Dynamic = hs.get('trafficSprite');
			var played:Dynamic = hs.exists('playedSound') ? hs.get('playedSound') : null;
			if (ts != null && played == true)
			{
				var spr:flixel.FlxSprite = Std.isOfType(ts, flixel.FlxSprite) ? cast ts : null;
				if (spr != null && spr.animation != null)
				{
					var anim = spr.animation;
					if (anim.exists('start') && (anim.curAnim == null || anim.curAnim.name != 'start' || anim.finished || anim.curAnim.curFrame > 0))
						anim.play('start', true);
				}
			}
		}
	}

	public static inline function easeStepped(steps:Int):Float->Float
	{
		var s:Int = (steps > 0) ? steps : 1;
		return function(t:Float):Float return Math.floor(t * s) / s;
	}

	static var _fullNoteStyleCache:Map<String, Dynamic> = new Map();
	static var _fullNoteStyleCacheKey:String = '';

	public static function clearFullNoteStyleCache()
	{
		_fullNoteStyleCache.clear();
		_fullNoteStyleCacheKey = '';
	}

	static function stripNoteStyleLibPrefix(raw:String):String
	{
		if (raw == null) return null;
		var s:String = raw.trim();
		var colonIdx:Int = s.indexOf(':');
		if (colonIdx >= 0) s = s.substr(colonIdx + 1);
		return s;
	}

	static function buildBuiltinNoteStyleRaw(id:String):Dynamic
	{
		var low:String = (id != null) ? id.toLowerCase().trim() : '';
		if (low == 'funkin')
		{
			return {
				id: 'funkin',
				fallback: null,
				assets: {
					note: { assetPath: 'NOTE_assets', scale: 0.7, isPixel: false, offsets: [0.0, 0.0] },
					noteStrumline: {
						assetPath: 'NOTE_assets',
						scale: 0.7,
						isPixel: false,
						offsets: [0.0, 0.0],
						data: {
							leftStatic: { prefix: 'arrowLEFT', looped: false },
							downStatic: { prefix: 'arrowDOWN', looped: false },
							upStatic: { prefix: 'arrowUP', looped: false },
							rightStatic: { prefix: 'arrowRIGHT', looped: false },
							leftPress: { prefix: 'left press', looped: false },
							downPress: { prefix: 'down press', looped: false },
							upPress: { prefix: 'up press', looped: false },
							rightPress: { prefix: 'right press', looped: false },
							leftConfirm: { prefix: 'left confirm', looped: false },
							downConfirm: { prefix: 'down confirm', looped: false },
							upConfirm: { prefix: 'up confirm', looped: false },
							rightConfirm: { prefix: 'right confirm', looped: false },
							leftConfirmHold: { prefix: 'left confirm', looped: false },
							downConfirmHold: { prefix: 'down confirm', looped: false },
							upConfirmHold: { prefix: 'up confirm', looped: false },
							rightConfirmHold: { prefix: 'right confirm', looped: false }
						}
					},
					holdNote: { assetPath: 'NOTE_hold_assets', scale: 0.7, isPixel: false, offsets: [0.0, 0.0] },
					judgementSick: { assetPath: 'sick', scale: 0.65, isPixel: false, offsets: [0.0, 0.0] },
					judgementGood: { assetPath: 'good', scale: 0.65, isPixel: false, offsets: [0.0, 0.0] },
					judgementBad: { assetPath: 'bad', scale: 0.65, isPixel: false, offsets: [0.0, 0.0] },
					judgementShit: { assetPath: 'shit', scale: 0.65, isPixel: false, offsets: [0.0, 0.0] },
					comboNumber0: { assetPath: 'num0', scale: 0.45, isPixel: false, offsets: [0.0, 0.0] },
					comboNumber1: { assetPath: 'num1', scale: 0.45, isPixel: false, offsets: [0.0, 0.0] },
					comboNumber2: { assetPath: 'num2', scale: 0.45, isPixel: false, offsets: [0.0, 0.0] },
					comboNumber3: { assetPath: 'num3', scale: 0.45, isPixel: false, offsets: [0.0, 0.0] },
					comboNumber4: { assetPath: 'num4', scale: 0.45, isPixel: false, offsets: [0.0, 0.0] },
					comboNumber5: { assetPath: 'num5', scale: 0.45, isPixel: false, offsets: [0.0, 0.0] },
					comboNumber6: { assetPath: 'num6', scale: 0.45, isPixel: false, offsets: [0.0, 0.0] },
					comboNumber7: { assetPath: 'num7', scale: 0.45, isPixel: false, offsets: [0.0, 0.0] },
					comboNumber8: { assetPath: 'num8', scale: 0.45, isPixel: false, offsets: [0.0, 0.0] },
					comboNumber9: { assetPath: 'num9', scale: 0.45, isPixel: false, offsets: [0.0, 0.0] }
				}
			};
		}
		if (low == 'pixel')
		{
			return {
				id: 'pixel',
				fallback: 'funkin',
				assets: {
					note: { assetPath: 'week6:weeb/pixelUI/arrows-pixels', scale: 6.0, isPixel: true, offsets: [0.0, 0.0] },
					noteStrumline: { assetPath: 'week6:weeb/pixelUI/arrows-pixels', scale: 6.0, isPixel: true, offsets: [28.0, 32.0] },
					holdNote: { assetPath: 'week6:weeb/pixelUI/arrowEndsNew', scale: 6.0, isPixel: true, offsets: [2.0, 1.0] },
					judgementSick: { assetPath: 'pixelUI/sick-pixel', scale: 4.2, isPixel: true, offsets: [0.0, 0.0] },
					judgementGood: { assetPath: 'pixelUI/good-pixel', scale: 4.2, isPixel: true, offsets: [0.0, 0.0] },
					judgementBad: { assetPath: 'pixelUI/bad-pixel', scale: 4.2, isPixel: true, offsets: [0.0, 0.0] },
					judgementShit: { assetPath: 'pixelUI/shit-pixel', scale: 4.2, isPixel: true, offsets: [0.0, 0.0] },
					comboNumber0: { assetPath: 'pixelUI/num0-pixel', scale: 4.2, isPixel: true, offsets: [0.0, 0.0] },
					comboNumber1: { assetPath: 'pixelUI/num1-pixel', scale: 4.2, isPixel: true, offsets: [0.0, 0.0] },
					comboNumber2: { assetPath: 'pixelUI/num2-pixel', scale: 4.2, isPixel: true, offsets: [0.0, 0.0] },
					comboNumber3: { assetPath: 'pixelUI/num3-pixel', scale: 4.2, isPixel: true, offsets: [0.0, 0.0] },
					comboNumber4: { assetPath: 'pixelUI/num4-pixel', scale: 4.2, isPixel: true, offsets: [0.0, 0.0] },
					comboNumber5: { assetPath: 'pixelUI/num5-pixel', scale: 4.2, isPixel: true, offsets: [0.0, 0.0] },
					comboNumber6: { assetPath: 'pixelUI/num6-pixel', scale: 4.2, isPixel: true, offsets: [0.0, 0.0] },
					comboNumber7: { assetPath: 'pixelUI/num7-pixel', scale: 4.2, isPixel: true, offsets: [0.0, 0.0] },
					comboNumber8: { assetPath: 'pixelUI/num8-pixel', scale: 4.2, isPixel: true, offsets: [0.0, 0.0] },
					comboNumber9: { assetPath: 'pixelUI/num9-pixel', scale: 4.2, isPixel: true, offsets: [0.0, 0.0] }
				}
			};
		}
		return null;
	}

	static function loadSingleNoteStyleRaw(styleId:String):Dynamic
	{
		if (styleId == null || styleId.trim().length == 0) return null;
		var cleanId = styleId.trim();
		for (sub in ['data/notestyles/' + cleanId + '.json', 'notestyles/' + cleanId + '.json', 'gameplay/notestyles/' + cleanId + '/' + cleanId + '.json'])
		{
			var p:String = Paths.getPath(sub, TEXT);
			if (Paths.anyExists(p))
			{
				try
				{
					var txt:String = Paths.readText(p);
					if (txt != null && txt.trim().length > 0)
						return haxe.Json.parse(txt);
				}
				catch (_:Dynamic) {}
			}
		}
		return buildBuiltinNoteStyleRaw(cleanId);
	}

	public static function getFullNoteStyleMeta(styleId:String):Dynamic
	{
		var cleanId:String = (styleId != null && styleId.trim().length > 0) ? styleId.trim() : 'funkin';
		var key:String = ((Mods.currentModDirectory != null) ? Mods.currentModDirectory : '') + '|' + activeVoiceTrackOverlayMod + '|' + cleanId;
		if (_fullNoteStyleCacheKey != ((Mods.currentModDirectory != null) ? Mods.currentModDirectory : '') + '|' + activeVoiceTrackOverlayMod)
		{
			_fullNoteStyleCache.clear();
			_fullNoteStyleCacheKey = ((Mods.currentModDirectory != null) ? Mods.currentModDirectory : '') + '|' + activeVoiceTrackOverlayMod;
		}
		if (_fullNoteStyleCache.exists(key))
			return _fullNoteStyleCache.get(key);

		var chain:Array<Dynamic> = [];
		var visited:Map<String, Bool> = new Map();
		var curId:String = cleanId;
		for (_ in 0...8)
		{
			if (curId == null || curId.length == 0 || visited.exists(curId)) break;
			visited.set(curId, true);
			var raw = loadSingleNoteStyleRaw(curId);
			if (raw == null) break;
			chain.unshift(raw);
			var fb:Dynamic = Reflect.field(raw, 'fallback');
			curId = (fb != null) ? Std.string(fb).trim() : null;
		}
		if (chain.length == 0)
		{
			var defRaw = buildBuiltinNoteStyleRaw('funkin');
			if (defRaw != null) chain.push(defRaw);
		}
		else
		{
			var firstRaw = chain[0];
			var hasFunkin:Bool = visited.exists('funkin');
			if (!hasFunkin && Reflect.field(firstRaw, 'fallback') == null && cleanId.toLowerCase() != 'funkin')
			{
				var fk = loadSingleNoteStyleRaw('funkin');
				if (fk != null) chain.unshift(fk);
			}
		}

		var mergedAssets:Dynamic = {};
		for (layer in chain)
		{
			var la:Dynamic = Reflect.field(layer, 'assets');
			if (la == null) continue;
			for (k in Reflect.fields(la))
			{
				var srcSlot:Dynamic = Reflect.field(la, k);
				if (srcSlot == null) continue;
				var dstSlot:Dynamic = Reflect.field(mergedAssets, k);
				if (dstSlot == null)
				{
					dstSlot = {};
					Reflect.setField(mergedAssets, k, dstSlot);
				}
				for (sf in Reflect.fields(srcSlot))
				{
					if (sf == 'data')
					{
						var srcData:Dynamic = Reflect.field(srcSlot, 'data');
						if (srcData != null)
						{
							var dstData:Dynamic = Reflect.field(dstSlot, 'data');
							if (dstData == null)
							{
								dstData = {};
								Reflect.setField(dstSlot, 'data', dstData);
							}
							for (dk in Reflect.fields(srcData))
								Reflect.setField(dstData, dk, Reflect.field(srcData, dk));
						}
					}
					else
					{
						Reflect.setField(dstSlot, sf, Reflect.field(srcSlot, sf));
					}
				}
			}
		}

		function parseOffsetsField(slot:Dynamic):Array<Float>
		{
			if (slot != null && Reflect.field(slot, 'offsets') != null && Std.isOfType(Reflect.field(slot, 'offsets'), Array))
			{
				var arr:Array<Dynamic> = cast Reflect.field(slot, 'offsets');
				var ox:Float = (arr.length > 0 && arr[0] != null) ? Std.parseFloat(Std.string(arr[0])) : 0.0;
				var oy:Float = (arr.length > 1 && arr[1] != null) ? Std.parseFloat(Std.string(arr[1])) : 0.0;
				return [Math.isNaN(ox) ? 0.0 : ox, Math.isNaN(oy) ? 0.0 : oy];
			}
			return [0.0, 0.0];
		}

		function parseNumField(slot:Dynamic, field:String, defVal:Float):Float
		{
			if (slot != null && Reflect.field(slot, field) != null)
			{
				var fv:Float = Std.parseFloat(Std.string(Reflect.field(slot, field)));
				if (!Math.isNaN(fv)) return fv;
			}
			return defVal;
		}

		var noteSlot = Reflect.field(mergedAssets, 'note');
		var strumSlot = Reflect.field(mergedAssets, 'noteStrumline');
		var holdSlot = Reflect.field(mergedAssets, 'holdNote');
		var strumData:Dynamic = (strumSlot != null) ? Reflect.field(strumSlot, 'data') : null;

		var dirs:Array<String> = ['left', 'down', 'up', 'right'];
		function extractPrefixes(suffix:String, fallbackArr:Array<String>):Array<String>
		{
			var out:Array<String> = [];
			for (i in 0...4)
			{
				var keyName:String = dirs[i] + suffix;
				var entry:Dynamic = (strumData != null) ? Reflect.field(strumData, keyName) : null;
				var pref:String = (entry != null && Reflect.field(entry, 'prefix') != null) ? Std.string(Reflect.field(entry, 'prefix')) : null;
				out.push((pref != null && pref.length > 0) ? pref : fallbackArr[i]);
			}
			return out;
		}

		var judgementsMap:Map<String, Dynamic> = new Map();
		for (rk in ['sick', 'good', 'bad', 'shit'])
		{
			var jSlotKey = 'judgement' + rk.charAt(0).toUpperCase() + rk.substr(1);
			var js = Reflect.field(mergedAssets, jSlotKey);
			var jIsPx:Bool = (js != null && Reflect.field(js, 'isPixel') == true);
			judgementsMap.set(rk, {
				assetPath: stripNoteStyleLibPrefix(js != null ? Reflect.field(js, 'assetPath') : rk),
				scale: parseNumField(js, 'scale', jIsPx ? 4.2 : 0.65),
				isPixel: jIsPx,
				offsets: parseOffsetsField(js)
			});
		}

		var comboNums:Array<Dynamic> = [];
		for (di in 0...10)
		{
			var cs = Reflect.field(mergedAssets, 'comboNumber' + di);
			var cIsPx:Bool = (cs != null && Reflect.field(cs, 'isPixel') == true);
			comboNums.push({
				assetPath: stripNoteStyleLibPrefix(cs != null ? Reflect.field(cs, 'assetPath') : ('num' + di)),
				scale: parseNumField(cs, 'scale', cIsPx ? 4.2 : 0.45),
				isPixel: cIsPx,
				offsets: parseOffsetsField(cs)
			});
		}

		var res:Dynamic = {
			id: cleanId,
			raw: chain.length > 0 ? chain[chain.length - 1] : null,
			assets: mergedAssets,
			noteAssetPath: stripNoteStyleLibPrefix(noteSlot != null ? Reflect.field(noteSlot, 'assetPath') : 'NOTE_assets'),
			noteScale: parseNumField(noteSlot, 'scale', 0.7),
			noteIsPixel: (noteSlot != null && Reflect.field(noteSlot, 'isPixel') == true),
			noteOffsets: parseOffsetsField(noteSlot),
			strumAssetPath: stripNoteStyleLibPrefix(strumSlot != null ? Reflect.field(strumSlot, 'assetPath') : 'NOTE_assets'),
			strumScale: parseNumField(strumSlot, 'scale', 0.7),
			strumIsPixel: (strumSlot != null && Reflect.field(strumSlot, 'isPixel') == true),
			strumOffsets: parseOffsetsField(strumSlot),
			strumData: strumData,
			strumStaticPrefixes: extractPrefixes('Static', ['arrowLEFT', 'arrowDOWN', 'arrowUP', 'arrowRIGHT']),
			strumPressPrefixes: extractPrefixes('Press', ['left press', 'down press', 'up press', 'right press']),
			strumConfirmPrefixes: extractPrefixes('Confirm', ['left confirm', 'down confirm', 'up confirm', 'right confirm']),
			strumConfirmHoldPrefixes: extractPrefixes('ConfirmHold', ['left confirm', 'down confirm', 'up confirm', 'right confirm']),
			holdAssetPath: stripNoteStyleLibPrefix(holdSlot != null ? Reflect.field(holdSlot, 'assetPath') : 'NOTE_hold_assets'),
			holdScale: parseNumField(holdSlot, 'scale', (holdSlot != null && Reflect.field(holdSlot, 'isPixel') == true) ? 6.0 : 0.7),
			holdIsPixel: (holdSlot != null && Reflect.field(holdSlot, 'isPixel') == true),
			holdOffsets: parseOffsetsField(holdSlot),
			judgements: judgementsMap,
			comboNumbers: comboNums
		};
		_fullNoteStyleCache.set(key, res);
		return res;
	}

	public static function buildSongLoadedNotes(unspawnNotes:Array<objects.Note>):Array<Dynamic>
	{
		var out:Array<Dynamic> = [];
		if (unspawnNotes == null) return out;
		for (n in unspawnNotes)
		{
			if (n == null || n.isSustainNote) continue;
			var nd = getOrMakeVSliceNoteData(n);
			if (nd == null) continue;
			var entry:Dynamic = null;
			function makeClone(src:Dynamic):Dynamic
			{
				return {
					data: src.data,
					kind: src.kind,
					time: src.time,
					length: src.length,
					params: src.params != null ? src.params : [],
					getDirection: src.getDirection,
					getMustHitNote: src.getMustHitNote,
					getStrumlineIndex: src.getStrumlineIndex,
					clone: null,
					_psychNote: src._psychNote
				};
			}
			entry = makeClone({
				data: nd.data,
				kind: nd.kind,
				time: nd.time,
				length: nd.length,
				params: [],
				getDirection: nd.getDirection,
				getMustHitNote: nd.getMustHitNote,
				getStrumlineIndex: nd.getStrumlineIndex,
				_psychNote: n
			});
			entry.clone = function() return makeClone(entry);
			out.push(entry);
		}
		return out;
	}

	public static function syncSongLoadedNotes(unspawnNotes:Array<objects.Note>, evtNotes:Dynamic)
	{
		if (unspawnNotes == null || evtNotes == null || !Std.isOfType(evtNotes, Array)) return;
		var arr:Array<Dynamic> = cast evtNotes;
		var keptHeads:Map<objects.Note, String> = new Map();
		var headCount = 0;
		for (n in unspawnNotes)
			if (n != null && !n.isSustainNote) headCount++;

		var anyChanged = (arr.length != headCount);
		for (item in arr)
		{
			if (item == null) continue;
			var pn:objects.Note = item._psychNote;
			if (pn != null)
			{
				var newKind:String = (item.kind != null) ? Std.string(item.kind) : '';
				keptHeads.set(pn, newKind);
				if (newKind != (pn.noteType != null ? pn.noteType : ''))
					anyChanged = true;
			}
		}
		if (!anyChanged) return;

		var i:Int = unspawnNotes.length - 1;
		while (i >= 0)
		{
			var n = unspawnNotes[i];
			if (n != null)
			{
				if (!n.isSustainNote)
				{
					if (!keptHeads.exists(n))
					{
						unspawnNotes.splice(i, 1);
					}
					else
					{
						var nk = keptHeads.get(n);
						if (nk != (n.noteType != null ? n.noteType : ''))
						{
							n.noteType = nk;
							if (n.extraData != null) n.extraData.remove('_vsliceNoteData');
						}
					}
				}
				else
				{
					var keepParent:Bool = (n.parent != null && keptHeads.exists(n.parent));
					if (!keepParent && n.parent != null)
					{
						unspawnNotes.splice(i, 1);
					}
					else if (keepParent && n.parent != null)
					{
						var nk = keptHeads.get(n.parent);
						if (nk != (n.noteType != null ? n.noteType : ''))
						{
							n.noteType = nk;
							if (n.extraData != null) n.extraData.remove('_vsliceNoteData');
						}
					}
				}
			}
			i--;
		}
	}
}

@:keep
@:access(states.PlayState)
class VSliceStageCharactersMap
{
	static var _lockedReplaced:haxe.ds.ObjectMap<flixel.FlxBasic, Bool> = new haxe.ds.ObjectMap();
	var _extra:Map<String, Dynamic> = new Map();
	var _lockedShadow:Map<String, Dynamic> = new Map();

	public function new() {}

	public static function clearLockedReplacements():Void
	{
		_lockedReplaced = new haxe.ds.ObjectMap();
	}

	public static function isLockedReplacement(obj:Dynamic):Bool
	{
		if (obj == null || !Std.isOfType(obj, flixel.FlxBasic)) return false;
		return _lockedReplaced.exists(cast obj);
	}

	static inline function normSlot(k:String):String
	{
		if (k == null) return '';
		var low = k.trim().toLowerCase();
		return switch (low)
		{
			case 'bf' | 'boyfriend' | 'player': 'bf';
			case 'dad' | 'opponent': 'dad';
			case 'gf' | 'girlfriend': 'gf';
			default: k;
		};
	}

	public function get(key:String):Dynamic
	{
		var ps = states.PlayState.instance;
		var slot = normSlot(key);
		if (ps != null)
		{
			switch (slot)
			{
				case 'bf':
					if (ps.isOnlineBfSkinLocked()) return _lockedShadow.get('bf');
					return ps.boyfriend;
				case 'dad':
					if (ps.isOnlineDadSkinLocked()) return _lockedShadow.get('dad');
					return ps.dad;
				case 'gf':
					return ps.gf;
			}
		}
		return _extra.get(key);
	}

	public function set(key:String, value:Dynamic):Void
	{
		var ps = states.PlayState.instance;
		var slot = normSlot(key);
		if (ps != null && (slot == 'bf' || slot == 'dad' || slot == 'gf'))
		{
			var isBf = (slot == 'bf');
			var isDad = (slot == 'dad');
			if (isBf && ps.isOnlineBfSkinLocked() && ps.boyfriend != null && value != ps.boyfriend)
			{
				var swappedIdBf:String = (value != null && Std.isOfType(value, objects.Character)) ? cast(value, objects.Character).curCharacter : null;
				if (value != null && Std.isOfType(value, flixel.FlxBasic))
				{
					var fb:flixel.FlxBasic = cast value;
					_lockedReplaced.set(fb, true);
					fb.kill();
					fb.visible = false;
					fb.active = false;
				}
				_lockedShadow.set('bf', null);
				ps.boyfriend.revive();
				ps.boyfriend.visible = true;
				ps.boyfriend.active = true;
				if (ps.boyfriendGroup != null && ps.boyfriendGroup.members != null && ps.boyfriendGroup.members.indexOf(ps.boyfriend) < 0)
					ps.boyfriendGroup.add(ps.boyfriend);
				if (swappedIdBf != null && swappedIdBf.length > 0)
				{
					ps.boyfriend.onlineVirtualCharacter = swappedIdBf;
					if (ps.isOnlineMatch()) ps.syncOnlineExtraCharsSwap(true, swappedIdBf);
				}
				return;
			}
			if (isDad && ps.isOnlineDadSkinLocked() && ps.dad != null && value != ps.dad)
			{
				var swappedIdDad:String = (value != null && Std.isOfType(value, objects.Character)) ? cast(value, objects.Character).curCharacter : null;
				if (value != null && Std.isOfType(value, flixel.FlxBasic))
				{
					var fb:flixel.FlxBasic = cast value;
					_lockedReplaced.set(fb, true);
					fb.kill();
					fb.visible = false;
					fb.active = false;
				}
				_lockedShadow.set('dad', null);
				ps.dad.revive();
				ps.dad.visible = true;
				ps.dad.active = true;
				if (ps.dadGroup != null && ps.dadGroup.members != null && ps.dadGroup.members.indexOf(ps.dad) < 0)
					ps.dadGroup.add(ps.dad);
				if (swappedIdDad != null && swappedIdDad.length > 0)
				{
					ps.dad.onlineVirtualCharacter = swappedIdDad;
					if (ps.isOnlineMatch()) ps.syncOnlineExtraCharsSwap(false, swappedIdDad);
				}
				return;
			}

			if (value != null && Std.isOfType(value, objects.Character))
			{
				var ch:objects.Character = cast value;
				var grp = isBf ? ps.boyfriendGroup : (isDad ? ps.dadGroup : ps.gfGroup);
				var prev:objects.Character = isBf ? ps.boyfriend : (isDad ? ps.dad : ps.gf);
				if (grp != null && prev != null && prev != ch && grp.members != null && grp.members.indexOf(prev) >= 0)
					grp.remove(prev, true);
				if (prev != null && prev != ch && !VSliceModCompat.vsliceZIndexMap.exists(ch) && VSliceModCompat.vsliceZIndexMap.exists(prev))
					VSliceModCompat.vsliceZIndexMap.set(ch, VSliceModCompat.vsliceZIndexMap.get(prev));

				ch.isPlayer = isBf;
				ch.cameras = null;
				ch.revive();
				ch.active = true;
				ch.exists = true;

				if (isBf)
				{
					ps.boyfriend = ch;
					if (ps.iconP1 != null && ch.healthIcon != null)
						try { ps.iconP1.changeIcon(ch.healthIcon); } catch (_:Dynamic) {}
					if (ps.isOnlineMatch() && ch.curCharacter != null) ps.syncOnlineExtraCharsSwap(true, ch.curCharacter);
				}
				else if (isDad)
				{
					ps.dad = ch;
					if (ps.iconP2 != null && ch.healthIcon != null)
						try { ps.iconP2.changeIcon(ch.healthIcon); } catch (_:Dynamic) {}
					if (ps.isOnlineMatch() && ch.curCharacter != null) ps.syncOnlineExtraCharsSwap(false, ch.curCharacter);
				}
				else
				{
					ps.gf = ch;
				}
				return;
			}
		}
		_extra.set(key, value);
	}

	public function exists(key:String):Bool
	{
		return get(key) != null || _extra.exists(key);
	}

	public function remove(key:String):Bool
	{
		var slot = normSlot(key);
		if (slot == 'bf' || slot == 'dad') _lockedShadow.remove(slot);
		return _extra.remove(key);
	}

	public function keys():Iterator<String>
	{
		var arr:Array<String> = [];
		for (s in ['bf', 'dad', 'gf'])
			if (get(s) != null) arr.push(s);
		for (k in _extra.keys())
			if (!arr.contains(k)) arr.push(k);
		return arr.iterator();
	}

	public function iterator():Iterator<Dynamic>
	{
		var arr:Array<Dynamic> = [];
		for (k in keys())
		{
			var v = get(k);
			if (v != null) arr.push(v);
		}
		return arr.iterator();
	}

	public function clear():Void
	{
		_extra.clear();
		_lockedShadow.clear();
	}
}

@:keep
class VSliceStage
{
	public var stageId:String;
	public var characters(get, never):VSliceStageCharactersMap;
	@:keep function get_characters():VSliceStageCharactersMap return VSliceModCompat.getStageCharactersMap();
	public var stageName(get, set):String;
	@:keep function get_stageName():String return stageId;
	@:keep function set_stageName(v:String):String return stageId = (v != null ? v : '');
	public var camZoom(get, set):Float;
	@:keep function get_camZoom():Float return states.PlayState.instance != null ? @:privateAccess states.PlayState.instance.vsliceStageBaseZoom : 1.05;
	@:keep function set_camZoom(v:Float):Float
	{
		if (states.PlayState.instance != null && !Math.isNaN(v) && Math.isFinite(v) && v > 0)
		{
			var ps = states.PlayState.instance;
			@:privateAccess ps.vsliceStageBaseZoom = v;
			ps.defaultCamZoom = v;
			@:privateAccess ps.vsliceZoomLastBase = v;
			@:privateAccess ps.vsliceZoomHelper.val = v;
		}
		return v;
	}

	public function new(?stageId:String = '')
	{
		this.stageId = stageId;
	}

	public function getNamedProp(name:String):Dynamic
	{
		if (states.PlayState.instance != null && states.PlayState.instance.variables != null)
			return states.PlayState.instance.variables.get(name);
		return null;
	}

	public function addProp(prop:Dynamic, ?name:String):Dynamic
	{
		var ps = states.PlayState.instance;
		if (ps == null || prop == null) return prop;
		if (Std.isOfType(prop, flixel.FlxBasic)) ps.add(cast prop);
		if (name != null && name.length > 0 && ps.variables != null)
			ps.variables.set(name, prop);
		return prop;
	}

	public function getCharacter(charType:Dynamic):Dynamic
	{
		var k:String = (charType != null) ? Std.string(charType).toLowerCase() : '';
		return switch (k)
		{
			case 'bf' | 'boyfriend' | 'player' | '0': getBoyfriend();
			case 'dad' | 'opponent' | '1': getDad();
			case 'gf' | 'girlfriend' | '2': getGirlfriend();
			default: getNamedProp(Std.string(charType));
		};
	}

	public function getBoyfriendPosition():flixel.math.FlxPoint
	{
		var bf = getBoyfriend();
		return (bf != null) ? flixel.math.FlxPoint.get(bf.x, bf.y) : flixel.math.FlxPoint.get(770, 100);
	}

	public function getDadPosition():flixel.math.FlxPoint
	{
		var dad = getDad();
		return (dad != null) ? flixel.math.FlxPoint.get(dad.x, dad.y) : flixel.math.FlxPoint.get(100, 100);
	}

	public function getGirlfriendPosition():flixel.math.FlxPoint
	{
		var gf = getGirlfriend();
		return (gf != null) ? flixel.math.FlxPoint.get(gf.x, gf.y) : flixel.math.FlxPoint.get(400, 130);
	}

	public function pause() {}
	public function resume() {}
	public function resetStage() {}

	public function getDad(?remove:Bool = false):Dynamic
	{
		var ps = states.PlayState.instance;
		if (ps == null || (VSliceModCompat.isActive() && VSliceModCompat.activeHideOpponent)) return null;
		var ch = ps.dad;
		if (remove == true && ch != null && ps.dadGroup != null && !ps.isOnlineDadSkinLocked())
			ps.dadGroup.remove(ch, true);
		return ch;
	}
	public function getOpponent(?remove:Bool = false):Dynamic return getDad(remove);
	public function getBoyfriend(?remove:Bool = false):Dynamic
	{
		var ps = states.PlayState.instance;
		if (ps == null || (VSliceModCompat.isActive() && VSliceModCompat.activeHideBoyfriend)) return null;
		var ch = ps.boyfriend;
		if (remove == true && ch != null && ps.boyfriendGroup != null && !ps.isOnlineBfSkinLocked())
			ps.boyfriendGroup.remove(ch, true);
		return ch;
	}
	public function getPlayer(?remove:Bool = false):Dynamic return getBoyfriend(remove);
	public function getGirlfriend(?remove:Bool = false):Dynamic
	{
		var ps = states.PlayState.instance;
		if (ps == null || (VSliceModCompat.isActive() && VSliceModCompat.activeHideGirlfriend)) return null;
		var ch = ps.gf;
		if (remove == true && ch != null && ps.gfGroup != null)
			ps.gfGroup.remove(ch, true);
		return ch;
	}
	public function refresh()
	{
		if (states.PlayState.instance != null)
			VSliceModCompat.applyStageZOrder(states.PlayState.instance);
	}

	public function onCreate(event:Dynamic) {}
	public function onCreatePost() {}
	public function onBeatHit(event:Dynamic) {}
	public function onStepHit(event:Dynamic) {}
	public function update(elapsed:Float) {}
}

@:keep
class VSliceBaseScript
{
	public static var DEFAULT_EASE_DIR:String = 'Out';
	public static var EASE_TYPE_DIR_REGEX:EReg = ~/.*(?:In|Out|InOut)$/;
	public var active:Bool = true;
	public var priority:Int = 1000;
	public var moduleId:String = '';
	public var validScore:Bool = true;
	public var songName(get, never):String;
	@:keep function get_songName():String return (states.PlayState.SONG != null && states.PlayState.SONG.song != null) ? states.PlayState.SONG.song : '';
	public var variation(get, never):String;
	@:keep function get_variation():String return VSliceModCompat.activeSongVariation != null ? VSliceModCompat.activeSongVariation : 'default';
	public function getRawMetadata():Dynamic return VSliceModCompat.activeSongMeta;
	public function new(?args:Dynamic) {}
}

@:keep
@:access(backend.MusicBeatState)
class VSliceConductorProxy
{
	public static var instance(get, never):VSliceConductorProxy;
	static function get_instance():VSliceConductorProxy return VSliceModCompat.getConductorProxy();
	public static var beatHit:flixel.util.FlxSignal = new flixel.util.FlxSignal();
	public static var stepHit:flixel.util.FlxSignal = new flixel.util.FlxSignal();
	public static var measureHit:flixel.util.FlxSignal = new flixel.util.FlxSignal();
	public static function dispatchBeatHit()
	{
		try { beatHit.dispatch(); } catch (_:Dynamic) {}
	}
	public static function dispatchStepHit()
	{
		try { stepHit.dispatch(); } catch (_:Dynamic) {}
	}
	public static function dispatchMeasureHit()
	{
		try { measureHit.dispatch(); } catch (_:Dynamic) {}
	}

	public var songPosition(get, set):Float;
	public var globalOffset(get, set):Float;
	public var stepLengthMs(get, never):Float;
	public var beatLengthMs(get, never):Float;
	public var bpm(get, never):Float;
	public var crochet(get, never):Float;
	public var stepCrochet(get, never):Float;
	public var currentStep(get, never):Int;
	public var currentBeat(get, never):Int;
	public var currentStepTime(get, never):Float;
	public var currentBeatTime(get, never):Float;
	public var currentMeasureTime(get, never):Float;

	public var onBeatHit:flixel.util.FlxSignal = new flixel.util.FlxSignal();
	public var onStepHit:flixel.util.FlxSignal = new flixel.util.FlxSignal();
	public var onMeasureHit:flixel.util.FlxSignal = new flixel.util.FlxSignal();

	var _localPos:Null<Float> = null;
	var _localBpm:Float = 120.0;
	var _lastBeat:Int = -1;
	var _lastStep:Int = -1;

	public function new() {}

	public function reset()
	{
		_localPos = null;
		_localBpm = 120.0;
		_lastBeat = -1;
		_lastStep = -1;
		beatHit.removeAll();
		stepHit.removeAll();
		measureHit.removeAll();
		onBeatHit.removeAll();
		onStepHit.removeAll();
		onMeasureHit.removeAll();
	}

	public function mapTimeChanges(?changes:Array<Dynamic>)
	{
		if (changes != null && changes.length > 0 && changes[0] != null && changes[0].bpm != null)
		{
			var b:Float = cast changes[0].bpm;
			if (!Math.isNaN(b) && b > 1) _localBpm = b;
		}
	}

	public function update(?ms:Float)
	{
		if (states.PlayState.instance != null)
		{
			// During active PlayState gameplay, Psych's backend.Conductor drives songPosition;
			// letting scripts call update(startTimestamp) must not pin _localPos = 0.0
			_localPos = null;
			return;
		}
		if (ms == null) return;
		_localPos = ms;
		var curC = 60000.0 / Math.max(1.0, _localBpm);
		var bNow = Std.int(Math.floor(ms / curC));
		var sNow = Std.int(Math.floor(ms / (curC * 0.25)));
		if (sNow > _lastStep)
		{
			_lastStep = sNow;
			onStepHit.dispatch();
		}
		if (bNow > _lastBeat)
		{
			_lastBeat = bNow;
			onBeatHit.dispatch();
		}
	}

	function get_songPosition():Float return (states.PlayState.instance == null && _localPos != null) ? _localPos : backend.Conductor.songPosition;
	function set_songPosition(v:Float):Float { if (states.PlayState.instance == null) _localPos = v; return v; }
	function get_globalOffset():Float return (backend.ClientPrefs.data != null) ? backend.ClientPrefs.data.noteOffset : 0.0;
	function set_globalOffset(v:Float):Float { if (backend.ClientPrefs.data != null) backend.ClientPrefs.data.noteOffset = Std.int(v); return v; }
	function get_stepLengthMs():Float return (states.PlayState.instance == null && _localPos != null) ? (60000.0 / Math.max(1.0, _localBpm)) * 0.25 : backend.Conductor.stepCrochet;
	function get_beatLengthMs():Float return (states.PlayState.instance == null && _localPos != null) ? (60000.0 / Math.max(1.0, _localBpm)) : backend.Conductor.crochet;
	function get_bpm():Float return (states.PlayState.instance == null && _localPos != null) ? _localBpm : backend.Conductor.bpm;
	function get_crochet():Float return beatLengthMs;
	function get_stepCrochet():Float return stepLengthMs;
	function get_currentStep():Int return (states.PlayState.instance == null && _localPos != null) ? _lastStep : (states.PlayState.instance != null ? states.PlayState.instance.curStep : 0);
	function get_currentBeat():Int return (states.PlayState.instance == null && _localPos != null) ? _lastBeat : (states.PlayState.instance != null ? states.PlayState.instance.curBeat : 0);
	function get_currentStepTime():Float {
		if (states.PlayState.instance == null && _localPos != null)
			return _localPos / Math.max(1.0, stepLengthMs);
		if (states.PlayState.instance != null)
			return states.PlayState.instance.curDecStep;
		return backend.Conductor.songPosition / Math.max(1.0, backend.Conductor.stepCrochet);
	}
	function get_currentBeatTime():Float {
		if (states.PlayState.instance == null && _localPos != null)
			return _localPos / Math.max(1.0, beatLengthMs);
		if (states.PlayState.instance != null)
			return states.PlayState.instance.curDecBeat;
		return backend.Conductor.songPosition / Math.max(1.0, backend.Conductor.crochet);
	}
	function get_currentMeasureTime():Float return currentBeatTime * 0.25;

	public function getStepTimeInMs(step:Float):Float
	{
		var lastChange = backend.Conductor.getBPMFromStep(step);
		var curBpm:Float = (lastChange.bpm > 0) ? lastChange.bpm : 100.0;
		return lastChange.songTime + ((step - lastChange.stepTime) * (60.0 / curBpm / 4.0) * 1000.0);
	}

	public function getTimeInSteps(ms:Float):Float
	{
		if (states.PlayState.instance == null && _localPos != null)
			return ms / Math.max(1.0, stepLengthMs);
		var lastChange = backend.Conductor.getBPMFromSeconds(ms);
		var curBpm:Float = (lastChange.bpm > 0) ? lastChange.bpm : (backend.Conductor.bpm > 0 ? backend.Conductor.bpm : 100.0);
		var stepMs = (60.0 / curBpm / 4.0) * 1000.0;
		return lastChange.stepTime + ((ms - lastChange.songTime) / Math.max(1.0, stepMs));
	}

	public function getBeatTimeInMs(beat:Float):Float
	{
		return getStepTimeInMs(beat * 4.0);
	}
}

@:keep
class VSliceStrumNotesProxy extends flixel.FlxBasic
{
	public var isPlayer:Bool;
	var _alpha:Float = 1.0;
	public var _visible:Bool = true;
	public var members(get, never):Array<Dynamic>;
	public var length(get, never):Int;
	public var scrollFactor(get, never):flixel.math.FlxPoint;
	var _scrollFactor:flixel.math.FlxPoint = null;

	@:isVar public var alpha(get, set):Float;

	public function new(isPlayer:Bool)
	{
		super();
		this.isPlayer = isPlayer;
	}

	@:keep function get_length():Int return get_members().length;

	@:keep public function iterator():Iterator<Dynamic> return get_members().iterator();

	@:keep function get_scrollFactor():flixel.math.FlxPoint
	{
		if (_scrollFactor == null)
		{
			_scrollFactor = new flixel.math.FlxPoint.FlxCallbackPoint(function(p:flixel.math.FlxPoint)
			{
				for (m in get_members())
				{
					if (m != null && Std.isOfType(m, flixel.FlxObject))
						(cast m : flixel.FlxObject).scrollFactor.set(p.x, p.y);
				}
			});
			_scrollFactor.set(0, 0);
		}
		return _scrollFactor;
	}

	@:keep override function set_cameras(Value:Array<flixel.FlxCamera>):Array<flixel.FlxCamera>
	{
		var res = super.set_cameras(Value);
		if (Value != null)
		{
			for (m in get_members())
			{
				if (m != null && Std.isOfType(m, flixel.FlxBasic))
					(cast m : flixel.FlxBasic).cameras = Value.copy();
			}
		}
		return res;
	}

	@:keep function get_members():Array<Dynamic>
	{
		var out:Array<Dynamic> = [];
		var ps = states.PlayState.instance;
		if (ps != null && ps.notes != null)
		{
			for (n in ps.notes.members)
			{
				if (n != null && n.alive && !n.isSustainNote && n.mustPress == isPlayer)
					out.push(n);
			}
		}
		return out;
	}

	@:keep public function forEachAlive(fn:Dynamic->Void)
	{
		if (fn == null) return;
		for (m in get_members()) fn(m);
	}

	@:keep function get_alpha():Float return _alpha;
	@:keep function set_alpha(v:Float):Float
	{
		_alpha = v;
		alpha = v;
		var ps = states.PlayState.instance;
		if (ps != null)
		{
			if (isPlayer) ps._vslicePlayerNotesAlpha = v;
			else ps._vsliceOppNotesAlpha = v;
			if (ps.notes != null)
			{
				for (n in ps.notes.members)
				{
					if (n != null && n.mustPress == isPlayer)
						n.alpha = v;
				}
			}
			if (ps.vsliceSustainTrails != null)
			{
				for (t in ps.vsliceSustainTrails.members)
				{
					if (t != null && t.alive && t.mustPress == isPlayer)
						t.alpha = v;
				}
			}
		}
		return v;
	}

	@:keep override function set_visible(Value:Bool):Bool
	{
		_visible = Value;
		var ps = states.PlayState.instance;
		if (ps != null)
		{
			if (isPlayer) ps._vslicePlayerNotesVisible = Value;
			else ps._vsliceOppNotesVisible = Value;
			if (ps.notes != null)
			{
				for (n in ps.notes.members)
				{
					if (n != null && n.mustPress == isPlayer && (!Value || !n.isSustainNote || n.vsliceTrail == null))
						n.visible = Value;
				}
			}
			if (ps.vsliceSustainTrails != null)
			{
				for (t in ps.vsliceSustainTrails.members)
				{
					if (t != null && t.alive && t.mustPress == isPlayer)
					{
						if (!Value || t.sustainLength > 10)
							t.visible = Value;
					}
				}
			}
		}
		return super.set_visible(Value);
	}
}

@:keep
class VSliceStrumlineNotesProxy extends flixel.FlxBasic
{
	public var isPlayer:Bool;
	var _scrollFactor:flixel.math.FlxPoint = null;
	public var members(get, never):Array<objects.StrumNote>;
	public var length(get, never):Int;
	public var scrollFactor(get, never):flixel.math.FlxPoint;
	@:isVar public var alpha(get, set):Float;
	@:isVar public var x(get, set):Float;
	@:isVar public var y(get, set):Float;
	public var width(get, never):Float;
	public var height(get, never):Float;

	public function new(isPlayer:Bool)
	{
		super();
		this.isPlayer = isPlayer;
	}

	inline function getGroup():flixel.group.FlxGroup.FlxTypedGroup<objects.StrumNote>
	{
		var ps = states.PlayState.instance;
		if (ps == null) return null;
		return isPlayer ? ps.playerStrums : ps.opponentStrums;
	}

	@:keep function get_members():Array<objects.StrumNote>
	{
		var g = getGroup();
		return (g != null && g.members != null) ? g.members : [];
	}

	@:keep function get_length():Int
	{
		var g = getGroup();
		return (g != null) ? g.length : 0;
	}

	@:keep public function iterator():Iterator<objects.StrumNote>
	{
		return get_members().iterator();
	}

	@:keep public function forEach(fn:Dynamic->Void, Recurse:Bool = false):Void
	{
		if (fn == null) return;
		for (m in get_members())
			if (m != null) fn(m);
	}

	@:keep public function forEachAlive(fn:Dynamic->Void, Recurse:Bool = false):Void
	{
		if (fn == null) return;
		for (m in get_members())
			if (m != null && m.alive) fn(m);
	}

	@:keep function get_scrollFactor():flixel.math.FlxPoint
	{
		if (_scrollFactor == null)
		{
			_scrollFactor = new flixel.math.FlxPoint.FlxCallbackPoint(function(p:flixel.math.FlxPoint)
			{
				for (m in get_members())
					if (m != null) m.scrollFactor.set(p.x, p.y);
			});
			_scrollFactor.set(0, 0);
		}
		return _scrollFactor;
	}

	@:keep function get_alpha():Float
	{
		for (m in get_members())
			if (m != null) return m.alpha;
		return 1.0;
	}

	@:keep function set_alpha(v:Float):Float
	{
		alpha = v;
		for (m in get_members())
			if (m != null) m.alpha = v;
		return v;
	}

	@:keep override function set_visible(Value:Bool):Bool
	{
		for (m in get_members())
			if (m != null) m.visible = Value;
		return super.set_visible(Value);
	}

	@:keep override function set_cameras(Value:Array<flixel.FlxCamera>):Array<flixel.FlxCamera>
	{
		var res = super.set_cameras(Value);
		if (Value != null)
		{
			for (m in get_members())
				if (m != null) m.cameras = Value.copy();
		}
		return res;
	}

	function computeBound(kind:Int):Float
	{
		var minX:Float = Math.POSITIVE_INFINITY;
		var minY:Float = Math.POSITIVE_INFINITY;
		var maxR:Float = Math.NEGATIVE_INFINITY;
		var maxB:Float = Math.NEGATIVE_INFINITY;
		var found = false;
		for (m in get_members())
		{
			if (m == null) continue;
			var fx:Float = !Math.isNaN(m.vsliceBaseX) ? m.vsliceBaseX : m.x;
			var fy:Float = !Math.isNaN(m.vsliceBaseY) ? m.vsliceBaseY : m.y;
			var fw:Float = Math.isNaN(m.width) ? 0.0 : m.width;
			var fh:Float = Math.isNaN(m.height) ? 0.0 : m.height;
			found = true;
			if (fx < minX) minX = fx;
			if (fy < minY) minY = fy;
			if (fx + fw > maxR) maxR = fx + fw;
			if (fy + fh > maxB) maxB = fy + fh;
		}
		if (!found) return 0.0;
		return switch (kind)
		{
			case 0: minX;
			case 1: minY + VSliceStrumlineDummy.INITIAL_OFFSET;
			case 2: Math.max(0.0, maxR - minX);
			default: Math.max(0.0, maxB - minY);
		};
	}

	@:keep function get_x():Float return computeBound(0);
	@:keep function get_y():Float return computeBound(1);
	@:keep function get_width():Float return computeBound(2);
	@:keep function get_height():Float return computeBound(3);

	@:keep function set_x(v:Float):Float
	{
		x = v;
		if (!Math.isFinite(v)) return get_x();
		var ps = states.PlayState.instance;
		if (ps != null && ps.isOnlineModchartLocked()) return v;
		var cur = get_x();
		var delta = v - cur;
		for (m in get_members())
		{
			if (m == null) continue;
			m.x += delta;
			if (!Math.isNaN(m.vsliceBaseX)) m.vsliceBaseX += delta;
		}
		return v;
	}

	@:keep function set_y(v:Float):Float
	{
		y = v;
		if (!Math.isFinite(v)) return get_y();
		var ps = states.PlayState.instance;
		if (ps != null && ps.isOnlineModchartLocked()) return v;
		var cur = get_y();
		var delta = v - cur;
		for (m in get_members())
		{
			if (m == null) continue;
			m.y += delta;
			if (!Math.isNaN(m.vsliceBaseY)) m.vsliceBaseY += delta;
		}
		return v;
	}
}

@:keep
class VSliceStrumlineLayerProxy extends flixel.FlxBasic
{
	public var isPlayer:Bool;
	public var layerIndex:Int;
	public var anchorLayer:VSliceStrumlineLayerProxy = null;
	public var _offX:Float = 0.0;
	public var _offY:Float = 0.0;
	var _alpha:Float = 1.0;
	var _visible:Bool = true;
	var _scrollFactor:flixel.math.FlxPoint = null;
	@:isVar public var x(get, set):Float;
	@:isVar public var y(get, set):Float;
	@:isVar public var alpha(get, set):Float;
	public var scrollFactor(get, never):flixel.math.FlxPoint;

	public function new(isPlayer:Bool, layerIndex:Int)
	{
		super();
		this.isPlayer = isPlayer;
		this.layerIndex = layerIndex;
	}

	public static function getOrCreateHoldProxy(isPlayer:Bool):VSliceHoldNotesProxy
	{
		var ps = states.PlayState.instance;
		if (ps == null || ps.variables == null) return new VSliceHoldNotesProxy(isPlayer);
		var key:String = isPlayer ? '_vslice_playerHoldProxy' : '_vslice_oppHoldProxy';
		var hp:Dynamic = ps.variables.get(key);
		if (hp == null)
		{
			hp = new VSliceHoldNotesProxy(isPlayer);
			ps.variables.set(key, hp);
		}
		return cast hp;
	}

	public static function getOrCreateNotesProxy(isPlayer:Bool):VSliceStrumNotesProxy
	{
		var ps = states.PlayState.instance;
		if (ps == null || ps.variables == null) return new VSliceStrumNotesProxy(isPlayer);
		var key:String = isPlayer ? '_vslice_playerNotesProxy' : '_vslice_oppNotesProxy';
		var np:Dynamic = ps.variables.get(key);
		if (np == null)
		{
			np = new VSliceStrumNotesProxy(isPlayer);
			ps.variables.set(key, np);
		}
		return cast np;
	}

	public static function buildLayers(isPlayer:Bool):Array<VSliceStrumlineLayerProxy>
	{
		var out:Array<VSliceStrumlineLayerProxy> = [];
		for (i in 0...8)
			out.push(new VSliceStrumlineLayerProxy(isPlayer, i));
		var anchor = out[0];
		for (l in out)
			l.anchorLayer = anchor;
		return out;
	}

	inline function getGroup():flixel.group.FlxGroup.FlxTypedGroup<objects.StrumNote>
	{
		var ps = states.PlayState.instance;
		if (ps == null) return null;
		return isPlayer ? ps.playerStrums : ps.opponentStrums;
	}

	function getAnchorCoord(isX:Bool):Float
	{
		var g = getGroup();
		if (g == null || g.members == null) return 0.0;
		var minVal:Float = Math.POSITIVE_INFINITY;
		for (m in g.members)
		{
			if (m == null) continue;
			var fv:Float = isX ? (!Math.isNaN(m.vsliceBaseX) ? m.vsliceBaseX : m.x) : (!Math.isNaN(m.vsliceBaseY) ? m.vsliceBaseY : m.y);
			if (Math.isFinite(fv) && fv < minVal) minVal = fv;
		}
		if (!Math.isFinite(minVal)) return 0.0;
		if (!isX) minVal += VSliceStrumlineDummy.INITIAL_OFFSET;
		if (anchorLayer != null)
			minVal -= (isX ? anchorLayer._offX : anchorLayer._offY);
		return minVal;
	}

	@:keep function get_x():Float return getAnchorCoord(true) + _offX;
	@:keep function get_y():Float return getAnchorCoord(false) + _offY;

	@:keep function set_x(v:Float):Float
	{
		x = v;
		if (!Math.isFinite(v)) return get_x();
		var ps = states.PlayState.instance;
		if (ps != null && ps.isOnlineModchartLocked()) return v;
		var delta:Float = v - get_x();
		_offX += delta;
		if (layerIndex == 0)
		{
			var g = getGroup();
			if (g != null && g.members != null)
			{
				for (m in g.members)
				{
					if (m == null) continue;
					m.x += delta;
					if (!Math.isNaN(m.vsliceBaseX)) m.vsliceBaseX += delta;
				}
			}
		}
		return v;
	}

	@:keep function set_y(v:Float):Float
	{
		y = v;
		if (!Math.isFinite(v)) return get_y();
		var ps = states.PlayState.instance;
		if (ps != null && ps.isOnlineModchartLocked()) return v;
		var delta:Float = v - get_y();
		_offY += delta;
		if (layerIndex == 0)
		{
			var g = getGroup();
			if (g != null && g.members != null)
			{
				for (m in g.members)
				{
					if (m == null) continue;
					m.y += delta;
					if (!Math.isNaN(m.vsliceBaseY)) m.vsliceBaseY += delta;
				}
			}
		}
		return v;
	}

	@:keep function get_alpha():Float
	{
		if (layerIndex == 0)
		{
			var g = getGroup();
			if (g != null && g.members != null)
				for (m in g.members)
					if (m != null) return m.alpha;
		}
		return _alpha;
	}

	@:keep function set_alpha(v:Float):Float
	{
		_alpha = v;
		alpha = v;
		switch (layerIndex)
		{
			case 0:
				var g = getGroup();
				if (g != null && g.members != null)
					for (m in g.members)
						if (m != null) m.alpha = v;
			case 1:
				getOrCreateHoldProxy(isPlayer).alpha = v;
			case 3:
				getOrCreateNotesProxy(isPlayer).alpha = v;
			default:
		}
		return v;
	}

	@:keep override function set_visible(Value:Bool):Bool
	{
		_visible = Value;
		switch (layerIndex)
		{
			case 0:
				var g = getGroup();
				if (g != null && g.members != null)
					for (m in g.members)
						if (m != null) m.visible = Value;
			case 1:
				getOrCreateHoldProxy(isPlayer).visible = Value;
			case 3:
				getOrCreateNotesProxy(isPlayer).visible = Value;
			default:
		}
		return super.set_visible(Value);
	}

	@:keep override function set_cameras(Value:Array<flixel.FlxCamera>):Array<flixel.FlxCamera>
	{
		var res = super.set_cameras(Value);
		if (Value != null)
		{
			switch (layerIndex)
			{
				case 0:
					var g = getGroup();
					if (g != null && g.members != null)
						for (m in g.members)
							if (m != null) m.cameras = Value.copy();
				case 1:
					getOrCreateHoldProxy(isPlayer).cameras = Value.copy();
				case 3:
					getOrCreateNotesProxy(isPlayer).cameras = Value.copy();
				default:
			}
		}
		return res;
	}

	@:keep function get_scrollFactor():flixel.math.FlxPoint
	{
		if (_scrollFactor == null)
		{
			_scrollFactor = new flixel.math.FlxPoint.FlxCallbackPoint(function(p:flixel.math.FlxPoint)
			{
				switch (layerIndex)
				{
					case 0:
						var g = getGroup();
						if (g != null && g.members != null)
							for (m in g.members)
								if (m != null) m.scrollFactor.set(p.x, p.y);
					case 1:
						getOrCreateHoldProxy(isPlayer).scrollFactor.set(p.x, p.y);
					case 3:
						getOrCreateNotesProxy(isPlayer).scrollFactor.set(p.x, p.y);
					default:
				}
			});
			_scrollFactor.set(0, 0);
		}
		return _scrollFactor;
	}
}

@:keep
class VSliceStrumlineDummy extends flixel.FlxBasic
{
	public static var KEY_COUNT:Int = 4;
	public static var NOTE_SPACING:Int = 112;
	public static var STRUMLINE_SIZE:Int = 104;
	public static var INITIAL_OFFSET:Float = -28.6;
	public static var NUDGE:Int = 2;
	public static var DIRECTIONS:Array<Int> = [0, 1, 2, 3];
	public var x:Float = 0.0;
	public var y:Float = 0.0;
	public var width:Float = 0.0;
	public var height:Float = 0.0;
	public var zIndex:Int = 0;
	public var alpha:Float = 1.0;
	public var customPositionData:Bool = false;
	public var scrollFactor:flixel.math.FlxPoint = flixel.math.FlxPoint.get(0.0, 0.0);
	public var scrollSpeed:Float = 1.0;
	public var noteSpacingScale:Float = 1.0;
	public var noteData:Array<Dynamic> = [];
	public var strumlineScale:flixel.math.FlxPoint = flixel.math.FlxPoint.get(1.0, 1.0);
	public var onNoteIncoming:Dynamic = {
		add: function(?f:Dynamic):Void {},
		addOnce: function(?f:Dynamic):Void {},
		remove: function(?f:Dynamic):Void {}
	};

	public function new(?noteStyle:Dynamic, ?isPlayer:Dynamic, ?scrollSpeed:Dynamic)
	{
		super();
		visible = false;
		active = false;
		if (scrollSpeed != null && (Std.isOfType(scrollSpeed, Float) || Std.isOfType(scrollSpeed, Int)))
			this.scrollSpeed = cast scrollSpeed;
	}

	public function applyNoteData(?data:Dynamic) {}
	public function fadeInArrows() {}
	public function setNoteSpacing(?s:Float) {}
	public function playNoteSplash(direction:Int = 0, ?note:Dynamic = null) {}
}

@:keep
class VSliceStrumlineNote extends objects.StrumNote
{
	public var isPlayer(get, never):Bool;
	inline function get_isPlayer():Bool return @:privateAccess this.player == 1;
	public var yOffset:Float = 0.0;
	public var forceActive:Bool = false;

	public function new(noteStyle:Dynamic, ?isPlayer:Dynamic = false, ?direction:Dynamic = 0)
	{
		var isPl:Bool = (isPlayer == true || isPlayer == 1);
		var dir:Int = (direction != null) ? (Std.int(direction) % 4) : 0;
		if (dir < 0) dir = 0;
		super(0, 0, dir, isPl ? 1 : 0);
		setupVSliceStyle(noteStyle, dir);
		this.active = true;
	}

	function setupVSliceStyle(noteStyle:Dynamic, dir:Int):Void
	{
		var ns:VSliceNoteStyle = null;
		if (Std.isOfType(noteStyle, VSliceNoteStyle))
			ns = cast noteStyle;
		else if (Std.isOfType(noteStyle, String))
			ns = VSliceNoteStyleRegistry.instance.fetchEntry(cast noteStyle);
		if (ns != null)
		{
			ns.applyStrumlineFrames(this);
			ns.applyStrumlineAnimations(this, dir);
			var sc:Float = ns.getStrumlineScale();
			this.scale.set(sc, sc);
			this.updateHitbox();
			ns.applyStrumlineOffsets(this);
			this.playStatic();
		}
		else if (noteStyle != null)
		{
			try
			{
				var fnFrames = Reflect.getProperty(noteStyle, 'applyStrumlineFrames');
				if (Reflect.isFunction(fnFrames)) Reflect.callMethod(noteStyle, fnFrames, [this]);
				var fnAnims = Reflect.getProperty(noteStyle, 'applyStrumlineAnimations');
				if (Reflect.isFunction(fnAnims)) Reflect.callMethod(noteStyle, fnAnims, [this, dir]);
				var fnScale = Reflect.getProperty(noteStyle, 'getStrumlineScale');
				if (Reflect.isFunction(fnScale))
				{
					var sc:Float = Reflect.callMethod(noteStyle, fnScale, []);
					this.scale.set(sc, sc);
					this.updateHitbox();
				}
				var fnOff = Reflect.getProperty(noteStyle, 'applyStrumlineOffsets');
				if (Reflect.isFunction(fnOff)) Reflect.callMethod(noteStyle, fnOff, [this]);
				this.playStatic();
			}
			catch (_:Dynamic) {}
		}
	}

	public function playAnimation(name:String = 'static', force:Bool = false, ?reversed:Bool = false, ?startFrame:Int = 0):Void
	{
		if (name == 'press') name = 'pressed';
		playAnim(name, force);
	}

	public function isConfirm():Bool
	{
		return animation != null && animation.curAnim != null && animation.curAnim.name.startsWith('confirm');
	}
}

@:keep
@:access(flxanimate.animate.FlxAnim)
class VSliceSprite extends flixel.FlxSprite
{
	public static function create(?x:Float = 0.0, ?y:Float = 0.0, ?key:String):VSliceSprite
	{
		var spr = new VSliceSprite(x != null ? x : 0.0, y != null ? y : 0.0);
		if (key != null && key.length > 0) spr.loadTexture(key);
		return spr;
	}

	public static function createSparrow(x:Float = 0.0, y:Float = 0.0, key:String):VSliceSprite
	{
		var spr = new VSliceSprite(x, y);
		try { spr.frames = backend.Paths.getSparrowAtlas(key); } catch (_:Dynamic) {}
		return spr;
	}

	public static function createTextureAtlas(x:Float = 0.0, y:Float = 0.0, key:String, ?library:String, ?settings:Dynamic):VSliceSprite
	{
		var spr = new VSliceSprite(x, y);
		spr.loadTextureAtlas(key, library, settings);
		return spr;
	}

	var _vsliceLastKey:String = null;
	public var shouldBop:Bool = true;
	public var useRenderTexture:Bool = false;
	public var applyStageMatrix:Bool = false;
	public var localX:Float = 0.0;
	public var localY:Float = 0.0;
	public var localAngle:Float = 0.0;
	public var localAlpha:Float = 1.0;
	public var localVisible:Bool = true;
	public var localScale:flixel.math.FlxPoint = flixel.math.FlxPoint.get(1.0, 1.0);
	public var vsliceScript:Dynamic = null;
	var _inScriptUpdate:Bool = false;
	var _atlasNormX:Float = 0.0;
	var _atlasNormY:Float = 0.0;
	var _atlasBaseWidth:Float = 0.0;
	var _atlasBaseHeight:Float = 0.0;
	var _atlasActiveWidth:Float = 0.0;
	var _atlasActiveHeight:Float = 0.0;
	var _atlasAutoNormBounds:Bool = false;
	var _atlasRootSymbolName:String = '';
	var _atlasSlicedFromRoot:Map<String, Bool> = new Map();
	var _atlasAnimFrameIndices:Map<String, Array<Int>> = new Map();
	var _atlasSymbolBounds:Map<String, {x:Float, y:Float, w:Float, h:Float}> = null;
	var _animOffsets:Map<String, Array<Float>> = new Map();
	var _curAnimOffX:Float = 0.0;
	var _curAnimOffY:Float = 0.0;
	var _hasTrackedClipRect:Bool = false;
	var _lastClipX:Float = Math.NaN;
	var _lastClipY:Float = Math.NaN;
	var _lastClipW:Float = Math.NaN;
	var _lastClipH:Float = Math.NaN;

	inline function syncMutatedClipRect()
	{
		if (clipRect != null)
		{
			if (!_hasTrackedClipRect
				|| clipRect.x != _lastClipX
				|| clipRect.y != _lastClipY
				|| clipRect.width != _lastClipW
				|| clipRect.height != _lastClipH)
			{
				_hasTrackedClipRect = true;
				_lastClipX = clipRect.x;
				_lastClipY = clipRect.y;
				_lastClipW = clipRect.width;
				_lastClipH = clipRect.height;
				clipRect = clipRect;
			}
		}
		else
		{
			_hasTrackedClipRect = false;
		}
	}

	public function scriptCall(funcToRun:String, ?args:Array<Dynamic>):Dynamic
	{
		if (vsliceScript == null || funcToRun == null || funcToRun.length == 0) return null;
		try
		{
			#if HSCRIPT_ALLOWED
			if (Std.isOfType(vsliceScript, psychlua.HScript))
				return (cast vsliceScript : psychlua.HScript).scriptCall(funcToRun, args);
			#end
			var fn = Reflect.field(vsliceScript, 'call');
			if (fn != null)
			{
				var res = Reflect.callMethod(vsliceScript, fn, [funcToRun, args != null ? args : []]);
				return (res != null && Reflect.hasField(res, 'returnValue')) ? Reflect.field(res, 'returnValue') : res;
			}
		}
		catch (_:Dynamic) {}
		return null;
	}

	public function scriptHas(field:String):Bool
	{
		if (vsliceScript == null || field == null || field.length == 0) return false;
		try
		{
			#if HSCRIPT_ALLOWED
			if (Std.isOfType(vsliceScript, psychlua.HScript))
				return (cast vsliceScript : psychlua.HScript).exists(field);
			#end
			var fn = Reflect.field(vsliceScript, 'exists');
			if (fn != null) return Reflect.callMethod(vsliceScript, fn, [field]) == true;
		}
		catch (_:Dynamic) {}
		return false;
	}

	public function scriptGet(field:String):Dynamic
	{
		if (vsliceScript == null || field == null || field.length == 0) return null;
		try
		{
			#if HSCRIPT_ALLOWED
			if (Std.isOfType(vsliceScript, psychlua.HScript))
				return (cast vsliceScript : psychlua.HScript).get(field);
			#end
			var fn = Reflect.field(vsliceScript, 'get');
			if (fn != null) return Reflect.callMethod(vsliceScript, fn, [field]);
		}
		catch (_:Dynamic) {}
		return null;
	}

	public function scriptSet(field:String, value:Dynamic):Dynamic
	{
		if (vsliceScript == null || field == null || field.length == 0) return value;
		try
		{
			#if HSCRIPT_ALLOWED
			if (Std.isOfType(vsliceScript, psychlua.HScript))
			{
				(cast vsliceScript : psychlua.HScript).set(field, value);
				return value;
			}
			#end
			var fn = Reflect.field(vsliceScript, 'set');
			if (fn != null) Reflect.callMethod(vsliceScript, fn, [field, value]);
		}
		catch (_:Dynamic) {}
		return value;
	}
	#if flxanimate
	var _atlasChild:flxanimate.PsychFlxAnimate = null;
	var _origStageMatrix:flixel.math.FlxMatrix = null;
	var _atlasCurAnim:String = '';
	var _atlasWasFinished:Bool = false;
	var _onFinishListeners:Array<Dynamic> = [];
	var _onFinishOnceListeners:Array<Dynamic> = [];
	var _onFrameChangeListeners:Array<Dynamic> = [];
	var _lastTrackedFrame:Int = -1;
	#end
	static var _dummyAnimController:Dynamic = {
		curFrame: 0,
		isPlaying: false,
		finished: true,
		length: 0,
		addBySymbol: function(?a:Dynamic, ?b:Dynamic, ?c:Dynamic, ?d:Dynamic, ?e:Dynamic, ?f:Dynamic):Void {},
		addByFrameLabel: function(?a:Dynamic, ?b:Dynamic, ?c:Dynamic, ?d:Dynamic, ?e:Dynamic, ?f:Dynamic):Void {},
		addBySymbolIndices: function(?a:Dynamic, ?b:Dynamic, ?c:Dynamic, ?d:Dynamic, ?e:Dynamic, ?f:Dynamic, ?g:Dynamic):Void {},
		play: function(?a:Dynamic, ?b:Dynamic, ?c:Dynamic, ?d:Dynamic):Void {},
		pause: function():Void {},
		stop: function():Void {},
		resume: function():Void {},
		onFrameChange: { add: function(?fn:Dynamic):Void {}, addOnce: function(?fn:Dynamic):Void {}, remove: function(?fn:Dynamic):Void {} }
	};
	public var anim(get, never):Dynamic;
	function get_anim():Dynamic
	{
		#if flxanimate
		if (_atlasChild != null && _atlasChild.anim != null)
			return _atlasChild.anim;
		#end
		return _dummyAnimController;
	}
	public var library(get, never):Dynamic;
	function get_library():Dynamic
	{
		var fps = 24.0;
		#if flxanimate
		if (_atlasChild != null && _atlasChild.anim != null && _atlasChild.anim.metadata != null && _atlasChild.anim.metadata.frameRate > 0)
			fps = _atlasChild.anim.metadata.frameRate;
		#end
		return {frameRate: fps};
	}

	public var vsliceAnimProxy:Dynamic = null;

	public function new(x:Float = 0, y:Float = 0, ?graphic:Dynamic = null)
	{
		super(x, y);
		if (graphic != null)
		{
			if (Std.isOfType(graphic, String))
				loadTexture(cast graphic);
			else
				try { loadGraphic(cast graphic); } catch (_:Dynamic) {}
		}
	}

	public function getDefaultSymbol():String
	{
		#if flxanimate
		if (_atlasChild != null && _atlasChild.anim != null)
		{
			if (_atlasChild.anim.stageInstance != null && _atlasChild.anim.stageInstance.symbol != null)
				return _atlasChild.anim.stageInstance.symbol.name;
			if (_atlasChild.anim.curSymbol != null)
				return _atlasChild.anim.curSymbol.name;
		}
		#end
		return '';
	}

	public function getCurrentAnimation():String
	{
		#if flxanimate
		if (_atlasChild != null)
		{
			if (_atlasCurAnim != null && _atlasCurAnim.length > 0)
				return _atlasCurAnim;
			if (_atlasChild.anim != null && _atlasChild.anim.curSymbol != null)
				return _atlasChild.anim.curSymbol.name;
		}
		#end
		return (animation != null && animation.curAnim != null) ? animation.curAnim.name : null;
	}

	public function setAnimationOffsets(name:String, ox:Float = 0, oy:Float = 0)
	{
		if (name == null) return;
		_animOffsets.set(name, [ox, oy]);
	}

	public function playAnimation(name:String, ?restart:Bool = false, ?ignoreOther:Bool = false, ?reversed:Bool = false)
	{
		if (name == null) return;
		var off = _animOffsets.get(name);
		_curAnimOffX = (off != null && off.length > 0) ? off[0] : 0.0;
		_curAnimOffY = (off != null && off.length > 1) ? off[1] : 0.0;
		#if flxanimate
		if (_atlasChild != null)
		{
			_atlasCurAnim = name;
			_atlasWasFinished = false;
			var targetName:String = name;
			if (_atlasChild.anim != null && _atlasChild.anim.animsMap != null && !_atlasChild.anim.animsMap.exists(name)
				&& (_atlasChild.anim.symbolDictionary == null || !_atlasChild.anim.symbolDictionary.exists(name)))
			{
				var kf = getRootFrameLabel(name);
				var rootSymName:String = getRootSymbolName();
				if (kf != null && rootSymName != null && rootSymName.length > 0)
				{
					var idxs = kf.getFrameIndices();
					safeAddBySymbolIndices(name, rootSymName, idxs, 24, false);
					_atlasSlicedFromRoot.set(name, true);
					_atlasAnimFrameIndices.set(name, idxs);
				}
			}
			_atlasChild.playAnim(targetName, restart == true, reversed == true);
			if (off != null) _atlasChild.offset.set(_curAnimOffX * Math.abs(scale.x), _curAnimOffY * Math.abs(scale.y));
			return;
		}
		#end
		if (animation != null && animation.exists(name))
		{
			animation.play(name, restart == true, reversed == true);
			if (off != null) offset.set(_curAnimOffX * Math.abs(scale.x), _curAnimOffY * Math.abs(scale.y));
		}
	}

	public function loadTextureAtlas(key:String, ?library:String, ?settings:Dynamic):VSliceSprite
	{
		#if (sys && flxanimate)
		var clean:String = VSliceModCompat.stripLibraryPrefix(key);
		if (clean == null || clean.length == 0) return this;
		clean = clean.replace('\\', '/');
		while (clean.startsWith('/')) clean = clean.substr(1);
		if (clean.startsWith('images/')) clean = clean.substr(7);
		while (clean.endsWith('/')) clean = clean.substr(0, clean.length - 1);
		if (clean.length == 0) return this;
		var loaded = VSliceModCompat.loadDiskAnimateAtlas(clean);
		if (loaded != null)
		{
			if (settings != null && Reflect.hasField(settings, 'applyStageMatrix'))
				applyStageMatrix = (Reflect.field(settings, 'applyStageMatrix') == true);
			_atlasAutoNormBounds = !applyStageMatrix;
			_atlasSlicedFromRoot.clear();
			if (_atlasSymbolBounds != null) _atlasSymbolBounds.clear();
			_atlasChild = new flxanimate.PsychFlxAnimate(x, y);
			_atlasChild.showPivot = false;
			_atlasChild.loadAtlasEx(loaded.graphic, loaded.spritemap, loaded.animJson);
			_atlasChild.origin.set(0, 0);
			_atlasChild.offset.set(0, 0);
			_atlasRootSymbolName = getDefaultSymbol();
			if (_atlasChild.anim != null && _atlasChild.anim.stageInstance != null && _atlasChild.anim.stageInstance.matrix != null)
			{
				_origStageMatrix = new flixel.math.FlxMatrix();
				_origStageMatrix.copyFrom(_atlasChild.anim.stageInstance.matrix);
			}
			else
				_origStageMatrix = null;
			if (_atlasChild.anim != null && _atlasChild.anim.symbolDictionary != null)
			{
				if (_atlasChild.anim.curSymbol != null && !_atlasChild.anim.symbolDictionary.exists(_atlasChild.anim.curSymbol.name))
					_atlasChild.anim.symbolDictionary.set(_atlasChild.anim.curSymbol.name, _atlasChild.anim.curSymbol);
				if (_atlasChild.anim.stageInstance != null && _atlasChild.anim.stageInstance.symbol != null
					&& _atlasChild.anim.curSymbol != null
					&& !_atlasChild.anim.symbolDictionary.exists(_atlasChild.anim.stageInstance.symbol.name))
					_atlasChild.anim.symbolDictionary.set(_atlasChild.anim.stageInstance.symbol.name, _atlasChild.anim.curSymbol);
			}
			var initBounds = _atlasAutoNormBounds
				? flxanimate.PsychFlxAnimate.computeTimelineBoundsFor(_atlasChild, true)
				: _atlasChild.computeAnimateBounds();
			if (initBounds != null)
			{
				if (_atlasAutoNormBounds)
				{
					if (_atlasSymbolBounds == null) _atlasSymbolBounds = new Map();
					_atlasSymbolBounds.set('__ROOT__', {x: initBounds.x, y: initBounds.y, w: initBounds.width, h: initBounds.height});
				}
				if (initBounds.width > 0)
				{
					width = initBounds.width;
					_atlasBaseWidth = initBounds.width;
					_atlasActiveWidth = initBounds.width;
				}
				if (initBounds.height > 0)
				{
					height = initBounds.height;
					_atlasBaseHeight = initBounds.height;
					_atlasActiveHeight = initBounds.height;
				}
				initBounds.put();
			}
			else
			{
				if (_atlasChild.width > 0)
				{
					width = _atlasChild.width;
					_atlasBaseWidth = _atlasChild.width;
					_atlasActiveWidth = _atlasChild.width;
				}
				if (_atlasChild.height > 0)
				{
					height = _atlasChild.height;
					_atlasBaseHeight = _atlasChild.height;
					_atlasActiveHeight = _atlasChild.height;
				}
			}
			_vsliceLastKey = clean;
			var self = this;
			vsliceAnimProxy = {
				curAnim: new VSliceAnimProxyCurAnim(self),
				addByFrameLabel: function(name:String, label:String, ?fps:Int = 24, ?looped:Bool = false):Void
				{
					if (self._atlasChild == null || self._atlasChild.anim == null) return;
					try
					{
						var kf = self.getRootFrameLabel(label);
						var rootSymName:String = self.getRootSymbolName();
						if (kf != null && rootSymName != null && rootSymName.length > 0)
						{
							var idxs = kf.getFrameIndices();
							self.safeAddBySymbolIndices(name, rootSymName, idxs, fps, looped == true);
							self._atlasSlicedFromRoot.set(name, true);
							self._atlasAnimFrameIndices.set(name, idxs);
						}
					}
					catch (_:Dynamic) {}
				},
				addBySymbol: function(name:String, symbol:String, ?fps:Int = 24, ?looped:Bool = false):Void
				{
					self.addAtlasAnimByPrefix(name, symbol, fps, looped == true, null);
				},
				addBySymbolIndices: function(name:String, arg1:Dynamic, arg2:Dynamic, ?fps:Int = 24, ?looped:Bool = false):Void
				{
					var sym = '';
					var idxs:Array<Int> = null;
					if (Std.isOfType(arg1, Array))
					{
						idxs = [for (v in (cast arg1 : Array<Dynamic>)) Std.int(v)];
						sym = arg2 != null ? Std.string(arg2) : self.getDefaultSymbol();
					}
					else
					{
						sym = arg1 != null ? Std.string(arg1) : self.getDefaultSymbol();
						if (Std.isOfType(arg2, Array))
							idxs = [for (v in (cast arg2 : Array<Dynamic>)) Std.int(v)];
					}
					self.addAtlasAnimByPrefix(name, sym, fps, looped == true, idxs);
				},
				play: function(name:String, ?forced:Bool = false, ?reversed:Bool = false, ?frame:Dynamic = 0):Void
				{
					if (self._atlasChild == null || self._atlasChild.anim == null) return;
					self._atlasCurAnim = name;
					self._atlasWasFinished = false;
					self._lastTrackedFrame = -1;
					var targetName:String = name;
					if (self._atlasChild.anim.animsMap != null && !self._atlasChild.anim.animsMap.exists(name)
						&& (self._atlasChild.anim.symbolDictionary == null || !self._atlasChild.anim.symbolDictionary.exists(name)))
					{
						var kf = self.getRootFrameLabel(name);
						var rootSymName:String = self.getRootSymbolName();
						if (kf != null && rootSymName != null && rootSymName.length > 0)
						{
							var idxs = kf.getFrameIndices();
							self.safeAddBySymbolIndices(name, rootSymName, idxs, 24, false);
							self._atlasSlicedFromRoot.set(name, true);
							self._atlasAnimFrameIndices.set(name, idxs);
						}
						else
						{
							var defSym:String = self.getDefaultSymbol();
							if (defSym != null && defSym.length > 0)
								targetName = defSym;
						}
					}
					var fIdx:Int = (frame != null && (Std.isOfType(frame, Int) || Std.isOfType(frame, Float))) ? Std.int(frame) : 0;
					self._atlasChild.playAnim(targetName, forced == true, reversed == true, fIdx);
				},
				stop: function():Void
				{
					if (self._atlasChild != null && self._atlasChild.anim != null)
						self._atlasChild.anim.pause();
				},
				pause: function():Void
				{
					if (self._atlasChild != null && self._atlasChild.anim != null)
						self._atlasChild.anim.pause();
				},
				callback: null,
				finishCallback: null,
				onFrameChange: {
					add: function(fn:Dynamic):Void
					{
						if (fn != null && !self._onFrameChangeListeners.contains(fn))
							self._onFrameChangeListeners.push(fn);
					},
					remove: function(fn:Dynamic):Void
					{
						self._onFrameChangeListeners.remove(fn);
					},
					dispatch: function(?a:Dynamic, ?b:Dynamic, ?c:Dynamic):Void
					{
						for (fn in self._onFrameChangeListeners.copy())
							try { Reflect.callMethod(null, fn, [a, b, c]); } catch (_:Dynamic) { try { Reflect.callMethod(null, fn, []); } catch (_:Dynamic) {} }
					}
				},
				onFinish: {
					add: function(fn:Dynamic):Void
					{
						if (fn != null && !self._onFinishListeners.contains(fn))
							self._onFinishListeners.push(fn);
					},
					addOnce: function(fn:Dynamic):Void
					{
						if (fn != null && !self._onFinishOnceListeners.contains(fn))
							self._onFinishOnceListeners.push(fn);
					},
					remove: function(fn:Dynamic):Void
					{
						self._onFinishListeners.remove(fn);
						self._onFinishOnceListeners.remove(fn);
					},
					dispatch: function(?name:Dynamic):Void
					{
						for (fn in self._onFinishListeners.copy())
							try { Reflect.callMethod(null, fn, [name]); } catch (_:Dynamic) { try { Reflect.callMethod(null, fn, []); } catch (_:Dynamic) {} }
						if (self._onFinishOnceListeners.length > 0)
						{
							var once = self._onFinishOnceListeners.copy();
							self._onFinishOnceListeners.resize(0);
							for (fn in once)
								try { Reflect.callMethod(null, fn, [name]); } catch (_:Dynamic) { try { Reflect.callMethod(null, fn, []); } catch (_:Dynamic) {} }
						}
					}
				}
			};
		}
		#end
		return this;
	}

	#if flxanimate
	function getRootSymbolName():String
	{
		if (_atlasRootSymbolName != null && _atlasRootSymbolName.length > 0)
			return _atlasRootSymbolName;
		if (_atlasChild != null && _atlasChild.anim != null && _atlasChild.anim.stageInstance != null && _atlasChild.anim.stageInstance.symbol != null)
			return _atlasChild.anim.stageInstance.symbol.name;
		return getDefaultSymbol();
	}

	function getRootFrameLabel(label:String):flxanimate.animate.FlxKeyFrame
	{
		if (_atlasChild == null || _atlasChild.anim == null || label == null) return null;
		var dict = _atlasChild.anim.symbolDictionary;
		if (dict != null)
		{
			var rootName:String = getRootSymbolName();
			if (rootName != null && rootName.length > 0)
			{
				var rootSym = dict.get(rootName);
				if (rootSym != null)
				{
					var rkf = rootSym.getFrameLabel(label);
					if (rkf != null) return rkf;
				}
			}
		}
		return (_atlasChild.anim.curSymbol != null) ? _atlasChild.anim.curSymbol.getFrameLabel(label) : null;
	}

	function safeAddBySymbolIndices(name:String, symbolName:String, indices:Array<Int>, fps:Int = 24, looped:Bool = false)
	{
		if (_atlasChild == null || _atlasChild.anim == null) return;
		var dict = _atlasChild.anim.symbolDictionary;
		var maps = _atlasChild.anim.animsMap;
		// avoid clobbering existing symbols of the same name (which creates circular references)
		var symKey:String = name;
		if (dict != null)
		{
			while (dict.exists(symKey))
				symKey = '__vsanim_' + symKey;
		}
		_atlasChild.anim.addBySymbolIndices(symKey, symbolName, indices, fps, looped);
		if (symKey != name && maps != null)
		{
			var added = maps.get(symKey);
			if (added != null)
			{
				maps.set(name, added);
				maps.remove(symKey);
			}
		}
	}

	public function addAtlasAnimByPrefix(name:String, prefix:String, fps:Int = 24, looped:Bool = false, ?indices:Array<Int>)
	{
		if (_atlasChild == null || _atlasChild.anim == null) return;
		if (_atlasChild.anim.symbolDictionary != null && !_atlasChild.anim.symbolDictionary.exists(prefix))
		{
			if (_atlasChild.anim.curSymbol != null
				&& (_atlasChild.anim.curSymbol.name == prefix
					|| (_atlasChild.anim.stageInstance != null && _atlasChild.anim.stageInstance.symbol != null && _atlasChild.anim.stageInstance.symbol.name == prefix)))
			{
				_atlasChild.anim.symbolDictionary.set(prefix, _atlasChild.anim.curSymbol);
			}
		}
		if (indices != null && indices.length > 0)
		{
			var useIdx:Array<Int> = indices;
			if (_atlasChild.anim.symbolDictionary != null && _atlasChild.anim.symbolDictionary.exists(prefix))
			{
				var sym = _atlasChild.anim.symbolDictionary.get(prefix);
				if (sym != null && sym.length > 0)
				{
					var clamped:Array<Int> = [];
					for (i in indices)
						if (i >= 0 && i < sym.length) clamped.push(i);
					if (clamped.length == 0) clamped.push(sym.length - 1);
					useIdx = clamped;
				}
			}
			safeAddBySymbolIndices(name, prefix, useIdx, fps, looped);
			if (prefix == _atlasRootSymbolName)
				_atlasSlicedFromRoot.set(name, true);
		}
		else
			_atlasChild.anim.addBySymbol(name, prefix, fps, looped);
		if (_atlasChild.anim.animsMap != null && !_atlasChild.anim.animsMap.exists(name))
		{
			var labelKf = getRootFrameLabel(prefix);
			var rootSymName:String = getRootSymbolName();
			if (labelKf != null && rootSymName != null && rootSymName.length > 0)
			{
				safeAddBySymbolIndices(name, rootSymName, labelKf.getFrameIndices(), fps, looped);
				_atlasSlicedFromRoot.set(name, true);
			}
		}
	}
	#end

	public function drawAsAnimateElement(parentOwner:flxanimate.FlxAnimate, parentMat:flixel.math.FlxMatrix, parentColor:openfl.geom.ColorTransform, ?cameras:Array<flixel.FlxCamera>, ?activeBlend:openfl.display.BlendMode)
	{
		#if flxanimate
		if (_atlasChild == null || _atlasChild.anim == null || _atlasChild.anim.curInstance == null) return;
		updateAtlasNormBounds();
		var elMat = new flixel.math.FlxMatrix();
		elMat.translate(_atlasNormX - origin.x, _atlasNormY - origin.y);
		if (scale.x != 1.0 || scale.y != 1.0) elMat.scale(scale.x, scale.y);
		if (angle != 0.0) elMat.rotate(angle * (Math.PI / 180.0));
		elMat.translate(origin.x - offset.x, origin.y - offset.y);
		elMat.concat(parentMat);

		var sprColor = (parentColor != null)
			? new openfl.geom.ColorTransform(parentColor.redMultiplier, parentColor.greenMultiplier, parentColor.blueMultiplier, parentColor.alphaMultiplier * alpha, parentColor.redOffset, parentColor.greenOffset, parentColor.blueOffset, parentColor.alphaOffset)
			: new openfl.geom.ColorTransform(1, 1, 1, alpha);

		var prevShader = _atlasChild.shader;
		var prevAA = _atlasChild.antialiasing;
		if (shader != null) _atlasChild.shader = shader;
		_atlasChild.antialiasing = antialiasing;
		_atlasChild.drawWithMatrix(elMat, sprColor, cameras, activeBlend, parentOwner);
		_atlasChild.shader = prevShader;
		_atlasChild.antialiasing = prevAA;
		#end
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (vsliceScript != null && !_inScriptUpdate && scriptHas('update'))
		{
			_inScriptUpdate = true;
			try { scriptCall('update', [elapsed]); } catch (e:Dynamic) { trace('[VSliceSprite] update error: $e'); backend.DebugTrace.code('ERR:VS_SPR_UP', Std.string(e)); }
			_inScriptUpdate = false;
		}
		syncMutatedClipRect();
		#if flxanimate
		if (_atlasChild != null)
		{
			_atlasChild.update(elapsed);
			if (_atlasChild.anim != null)
			{
				var curF:Int = _atlasChild.anim.curFrame;
				if (curF != _lastTrackedFrame)
				{
					_lastTrackedFrame = curF;
					if (_onFrameChangeListeners.length > 0 || (vsliceAnimProxy != null && Reflect.isFunction(vsliceAnimProxy.callback)))
					{
						var curName:String = (_atlasCurAnim != null && _atlasCurAnim.length > 0) ? _atlasCurAnim : (_atlasChild.anim.curSymbol != null ? _atlasChild.anim.curSymbol.name : '');
						if (vsliceAnimProxy != null && Reflect.isFunction(vsliceAnimProxy.callback))
							try { Reflect.callMethod(null, vsliceAnimProxy.callback, [curName, curF, curF]); } catch (_:Dynamic) {}
						for (fn in _onFrameChangeListeners.copy())
							if (Reflect.isFunction(fn)) try { Reflect.callMethod(null, fn, [curName, curF, curF]); } catch (_:Dynamic) {}
					}
				}
				if (_atlasChild.anim.curInstance != null && _atlasChild.anim.curInstance.symbol != null && _atlasChild.anim.finished && !_atlasWasFinished)
				{
					_atlasWasFinished = true;
					var finName:String = _atlasCurAnim;
					if (vsliceAnimProxy != null && Reflect.isFunction(vsliceAnimProxy.finishCallback))
						try { Reflect.callMethod(null, vsliceAnimProxy.finishCallback, [finName]); } catch (_:Dynamic) {}
					for (fn in _onFinishListeners.copy())
						if (Reflect.isFunction(fn)) try { Reflect.callMethod(null, fn, [finName]); } catch (_:Dynamic) {}
					var once = _onFinishOnceListeners.copy();
					_onFinishOnceListeners.resize(0);
					for (fn in once)
						if (Reflect.isFunction(fn)) try { Reflect.callMethod(null, fn, [finName]); } catch (_:Dynamic) {}
				}
			}
		}
		#end
	}

	public function makeSolidColor(w:Float = 1, h:Float = 1, ?color:Null<Int> = null):VSliceSprite
	{
		var col:flixel.util.FlxColor = (color != null) ? color : 0xFFFFFFFF;
		makeGraphic(Std.int(Math.max(1, w)), Std.int(Math.max(1, h)), col);
		return this;
	}

	public function loadSparrow(key:String):VSliceSprite
	{
		if (key != null && key.length > 0)
		{
			var atlas = Paths.getSparrowAtlas(key);
			if (atlas != null)
			{
				frames = atlas;
				_vsliceLastKey = key;
			}
		}
		return this;
	}

	public function loadTexture(key:String):VSliceSprite
	{
		if (key != null && key.length > 0)
		{
			var g = VSliceModCompat.resolveStageTextureFallback(key, _vsliceLastKey);
			if (g != null)
			{
				loadGraphic(g);
				_vsliceLastKey = key;
			}
		}
		return this;
	}

	override function set_camera(v:flixel.FlxCamera):flixel.FlxCamera
	{
		if (v != null && states.PlayState.instance != null && (v == states.PlayState.instance.camHUD || v == states.PlayState.instance.camOther))
			scrollFactor.set(0, 0);
		var res = super.set_camera(v);
		alignFullScreenWideHud();
		return res;
	}

	override function set_cameras(v:Array<flixel.FlxCamera>):Array<flixel.FlxCamera>
	{
		if (v != null && v.length > 0 && states.PlayState.instance != null && (v[0] == states.PlayState.instance.camHUD || v[0] == states.PlayState.instance.camOther))
			scrollFactor.set(0, 0);
		var res = super.set_cameras(v);
		alignFullScreenWideHud();
		return res;
	}

	function alignFullScreenWideHud()
	{
		if (!backend.WidescreenUtil.isWide() || cameras == null || cameras.length == 0 || !Std.isOfType(cameras[0], backend.WidescreenUtil.WideHudCamera))
			return;
		var hudW:Float = backend.WidescreenUtil.getHudWidth();
		var hudH:Float = flixel.FlxG.height;
		var visW:Float = frameWidth * Math.abs(scale.x);
		var visH:Float = frameHeight * Math.abs(scale.y);
		if (frameWidth > 0 && visW >= hudW - 2 && visH >= hudH - 2 && Math.abs(x) <= 2)
		{
			if (visW < flixel.FlxG.width - 1)
			{
				scale.x = (flixel.FlxG.width / frameWidth) * (scale.x < 0 ? -1 : 1);
				updateHitbox();
				visW = frameWidth * Math.abs(scale.x);
			}
			x = (hudW - visW) * 0.5;
		}
	}

	public function vsliceScreenCenter(?axes:flixel.util.FlxAxes):flixel.FlxSprite
	{
		var ax:flixel.util.FlxAxes = (axes != null) ? axes : flixel.util.FlxAxes.XY;
		#if flxanimate
		if (_atlasChild != null)
		{
			_atlasChild.update(0);
			if (cameras != null && cameras.length > 0 && states.PlayState.instance != null && (cameras[0] == states.PlayState.instance.camHUD || cameras[0] == states.PlayState.instance.camOther))
			{
				scrollFactor.set(0, 0);
			}
			var camW:Float = (cameras != null && cameras.length > 0 && cameras[0] != null) ? cameras[0].width : WidescreenUtil.getHudWidth();
			var camH:Float = (cameras != null && cameras.length > 0 && cameras[0] != null) ? cameras[0].height : flixel.FlxG.height;
			updateAtlasNormBounds();
			// always center on full root timeline bounds (baseW/baseH), matching official flixel-animate
			// per-clip centering caused multi-alert/stateful atlases to jump off-center between clips
			var baseW:Float = (_atlasActiveWidth > 0) ? _atlasActiveWidth : _atlasBaseWidth;
			var baseH:Float = (_atlasActiveHeight > 0) ? _atlasActiveHeight : _atlasBaseHeight;
			if (baseW > 0 && baseH > 0)
			{
				if (ax.x) x = camW * 0.5 + offset.x - 0.5 * baseW;
				if (ax.y) y = camH * 0.5 + offset.y - 0.5 * baseH;
				return this;
			}
			var boundsFallback:flixel.math.FlxRect = _atlasChild.computeAnimateBounds();
			if (boundsFallback != null && boundsFallback.width > 0 && boundsFallback.height > 0)
			{
				var sx = Math.abs(scale.x);
				var sy = Math.abs(scale.y);
				if (ax.x) x = camW * 0.5 - (_atlasNormX + boundsFallback.x + boundsFallback.width * 0.5) * sx + offset.x;
				if (ax.y) y = camH * 0.5 - (_atlasNormY + boundsFallback.y + boundsFallback.height * 0.5) * sy + offset.y;
				boundsFallback.put();
				return this;
			}
			if (boundsFallback != null) boundsFallback.put();
			_atlasChild.updateHitbox();
			var w:Float = _atlasChild.width;
			var h:Float = _atlasChild.height;
			if (w <= 0) w = width;
			if (h <= 0) h = height;
			if (ax.x) x = (camW - w) * 0.5;
			if (ax.y) y = (camH - h) * 0.5;
			return this;
		}
		#end
		return cast super.screenCenter(ax);
	}

	override public function updateHitbox()
	{
		#if flxanimate
		if (_atlasChild != null)
		{
			updateAtlasNormBounds();
			var baseW:Float = (_atlasActiveWidth > 0) ? _atlasActiveWidth : _atlasBaseWidth;
			var baseH:Float = (_atlasActiveHeight > 0) ? _atlasActiveHeight : _atlasBaseHeight;
			if (baseW > 0) width = Math.abs(scale.x) * baseW;
			if (baseH > 0) height = Math.abs(scale.y) * baseH;
			offset.set(-0.5 * (width - baseW), -0.5 * (height - baseH));
			if (backend.WidescreenUtil.isWide() && cameras != null && cameras.length > 0 && Std.isOfType(cameras[0], backend.WidescreenUtil.WideHudCamera))
			{
				if (width >= flixel.FlxG.width - 2 && Math.abs(x) <= 2)
					offset.x += backend.WidescreenUtil.getHudOffsetX();
			}
			return;
		}
		#end
		super.updateHitbox();
		if (backend.WidescreenUtil.isWide() && cameras != null && cameras.length > 0 && Std.isOfType(cameras[0], backend.WidescreenUtil.WideHudCamera))
		{
			var visW:Float = frameWidth * Math.abs(scale.x);
			if (visW >= flixel.FlxG.width - 2 && Math.abs(x) <= 2)
			{
				offset.x += backend.WidescreenUtil.getHudOffsetX();
			}
		}
	}

	#if flxanimate
	function updateAtlasNormBounds()
	{
		if (!_atlasAutoNormBounds || applyStageMatrix || _atlasChild == null || _atlasChild.anim == null) return;
		var curSym = _atlasChild.anim.curSymbol;
		var useRootBounds:Bool = (_atlasSlicedFromRoot.get(_atlasCurAnim) == true
			|| (curSym != null && _atlasSlicedFromRoot.get(curSym.name) == true)
			|| (curSym != null && curSym.name == _atlasRootSymbolName)
			|| ((_atlasCurAnim == null || _atlasCurAnim.length == 0) && curSym == null));
		if (!useRootBounds && curSym != null && curSym.timeline != null && _atlasRootSymbolName != null && _atlasRootSymbolName.length > 0)
		{
			// animations created via FlxAnim.addByFrameLabel / addBySymbolIndices on the root symbol
			// live in the root timeline coordinate space and must keep root norm bounds
			var layers = curSym.timeline.getList();
			if (layers != null && layers.length == 1 && layers[0] != null)
			{
				var kf0 = layers[0].get(0);
				if (kf0 != null)
				{
					for (el in kf0.getList())
					{
						if (el != null && el.symbol != null && el.symbol.name == _atlasRootSymbolName)
						{
							useRootBounds = true;
							_atlasSlicedFromRoot.set(curSym.name, true);
							break;
						}
					}
				}
			}
		}
		var cacheKey:String = useRootBounds ? '__ROOT__'
			: (curSym != null ? curSym.name : '__ROOT__');
		if (_atlasSymbolBounds == null) _atlasSymbolBounds = new Map();
		var cached = _atlasSymbolBounds.get(cacheKey);
		if (cached == null)
		{
			var sb = useRootBounds
				? flxanimate.PsychFlxAnimate.computeTimelineBoundsFor(_atlasChild, true)
				: flxanimate.PsychFlxAnimate.computeSymbolTimelineBoundsFor(_atlasChild, cacheKey, true);
			cached = {x: sb.x, y: sb.y, w: sb.width, h: sb.height};
			sb.put();
			_atlasSymbolBounds.set(cacheKey, cached);
		}
		_atlasNormX = -cached.x;
		_atlasNormY = -cached.y;
		if (cached.w > 0) _atlasActiveWidth = cached.w;
		if (cached.h > 0) _atlasActiveHeight = cached.h;
	}
	#end

	override public function getGraphicMidpoint(?point:flixel.math.FlxPoint):flixel.math.FlxPoint
	{
		#if flxanimate
		if (_atlasChild != null && (width > 0 || height > 0))
		{
			if (point == null) point = flixel.math.FlxPoint.get();
			return point.set(x + width * 0.5, y + height * 0.5);
		}
		#end
		return super.getGraphicMidpoint(point);
	}

	override public function draw()
	{
		#if flxanimate
		if (_atlasChild != null)
		{
			if (!visible || alpha <= 0.001) return;
			_atlasChild.cameras = cameras;
			_atlasChild.scrollFactor.set(scrollFactor.x, scrollFactor.y);
			_atlasChild.scale.set(scale.x, scale.y);
			_atlasChild.origin.set(origin.x, origin.y);
			updateAtlasNormBounds();
			var sx = Math.abs(scale.x);
			var sy = Math.abs(scale.y);
			var baseW:Float = (_atlasActiveWidth > 0) ? _atlasActiveWidth : _atlasBaseWidth;
			var baseH:Float = (_atlasActiveHeight > 0) ? _atlasActiveHeight : _atlasBaseHeight;
			var visualLeft = x - offset.x + 0.5 * (1.0 - sx) * baseW;
			var visualTop = y - offset.y + 0.5 * (1.0 - sy) * baseH;
			_atlasChild.x = visualLeft + _atlasNormX * sx;
			_atlasChild.y = visualTop + _atlasNormY * sy;
			_atlasChild.offset.set(_curAnimOffX * sx, _curAnimOffY * sy);
			if (_atlasChild.anim != null && _atlasChild.anim.stageInstance != null && _atlasChild.anim.curInstance == _atlasChild.anim.stageInstance)
			{
				if (applyStageMatrix && _origStageMatrix != null)
					_atlasChild.anim.stageInstance.matrix.copyFrom(_origStageMatrix);
				else if (!applyStageMatrix)
					_atlasChild.anim.stageInstance.matrix.identity();
			}
			_atlasChild.angle = angle;
			_atlasChild.alpha = alpha;
			_atlasChild.visible = visible;
			_atlasChild.flipX = flipX;
			_atlasChild.flipY = flipY;
			_atlasChild.shader = shader;
			_atlasChild.antialiasing = antialiasing;
			_atlasChild.colorTransform = colorTransform;
			_atlasChild.color = color;
			_atlasChild.draw();
			return;
		}
		#end
		// Check frameWidth/frameHeight instead of cached hitbox width/height so sprites initialized
		// with scale.set(0, 0); updateHitbox(); and later tweened via scale.x/scale.y still render.
		if (Math.abs(scale.x) < 0.0001 || Math.abs(scale.y) < 0.0001 || frameWidth <= 0 || frameHeight <= 0)
			return;
		syncMutatedClipRect();
		super.draw();
	}

	override public function destroy()
	{
		if (states.PlayState.instance != null && states.PlayState.instance.members != null)
			states.PlayState.instance.remove(this, true);
		alive = false;
		exists = false;
		visible = false;
		super.destroy();
	}
}

@:keep
class VSliceFlxAtlasSprite extends VSliceSprite
{
	public function new(?x:Float = 0.0, ?y:Float = 0.0, ?path:String = null, ?settings:Dynamic = null)
	{
		super(x != null ? x : 0.0, y != null ? y : 0.0);
		if (path != null && path.length > 0)
			loadTextureAtlas(path, null, settings);
	}
}

@:keep
class VSliceFunkinSound
{
	public static function resolveSoundAsset(sound:Dynamic):openfl.media.Sound
	{
		if (sound == null) return null;
		if (Std.isOfType(sound, openfl.media.Sound)) return cast sound;

		var raw = StringTools.trim(Std.string(sound));
		if (raw.length == 0) return null;
		raw = StringTools.replace(raw, '\\', '/');

		// strip V-Slice library prefixes like "shared:sounds/..." or "assets/..."
		var colonIdx:Int = raw.indexOf(':');
		if (colonIdx > 1 && colonIdx < 16)
			raw = raw.substr(colonIdx + 1);
		while (StringTools.startsWith(raw, '/')) raw = raw.substr(1);
		if (StringTools.startsWith(raw, 'assets/')) raw = raw.substr(7);

		#if sys
		try
		{
			if (sys.FileSystem.exists(raw) && !sys.FileSystem.isDirectory(raw))
			{
				var cachedRaw = Paths.currentTrackedSounds.get(raw);
				if (cachedRaw != null)
				{
					if (!Paths.localTrackedAssets.contains(raw)) Paths.localTrackedAssets.push(raw);
					return cachedRaw;
				}
				var loadedRaw = Paths.safeSoundFromFile(raw);
				if (loadedRaw != null) { Paths.cacheSound(raw, loadedRaw); return loadedRaw; }
			}
		}
		catch (_:Dynamic) {}

		var hasExt = StringTools.endsWith(raw.toLowerCase(), '.ogg')
			|| StringTools.endsWith(raw.toLowerCase(), '.wav')
			|| StringTools.endsWith(raw.toLowerCase(), '.mp3');
		var candidates:Array<String> = [raw];
		if (!hasExt) candidates.push(raw + '.ogg');
		if (StringTools.startsWith(raw, 'sounds/'))
		{
			var sub:String = raw.substr(7);
			candidates.push('sounds/gameplay/gameover/' + sub + (hasExt ? '' : '.ogg'));
		}
		else if (StringTools.startsWith(raw, 'music/'))
		{
			var sub:String = raw.substr(6);
			candidates.push('music/gameplay/gameover/' + sub + (hasExt ? '' : '.ogg'));
		}
		else
		{
			candidates.push('sounds/' + raw + (hasExt ? '' : '.ogg'));
			candidates.push('sounds/gameplay/gameover/' + raw + (hasExt ? '' : '.ogg'));
			candidates.push('music/' + raw + (hasExt ? '' : '.ogg'));
			candidates.push('music/gameplay/gameover/' + raw + (hasExt ? '' : '.ogg'));
		}

		for (cand in candidates)
		{
			var modPath:String = VSliceModCompat.findInActiveMods(cand);
			if (modPath != null)
			{
				try
				{
					var cachedMod = Paths.currentTrackedSounds.get(modPath);
					if (cachedMod != null)
					{
						if (!Paths.localTrackedAssets.contains(modPath)) Paths.localTrackedAssets.push(modPath);
						return cachedMod;
					}
					var s = Paths.safeSoundFromFile(modPath);
					if (s != null) { Paths.cacheSound(modPath, s); return s; }
				}
				catch (_:Dynamic) {}
			}
		}
		#end

		// fallback to Paths.sound / Paths.music without extension or leading folder
		var key:String = raw;
		var dotIdx:Int = key.lastIndexOf('.');
		if (dotIdx > 0 && dotIdx > key.lastIndexOf('/'))
			key = key.substr(0, dotIdx);

		try
		{
			if (StringTools.startsWith(key, 'music/'))
			{
				var m = Paths.music(key.substr(6));
				if (m != null) return m;
			}
			else if (StringTools.startsWith(key, 'sounds/'))
			{
				var s = Paths.returnSound(key, null, false, false);
				if (s != null) return s;
			}
			else
			{
				var s = Paths.returnSound('sounds/' + key, null, false, false);
				if (s != null) return s;
				var m = Paths.returnSound('music/' + key, null, false, false);
				if (m != null) return m;
			}
		}
		catch (_:Dynamic) {}

		return null;
	}

	public static function playOnce(sound:Dynamic, ?volume:Float = 1.0, ?onComplete:Void->Void = null, ?onLoad:Void->Void = null, ?important:Bool = false):flixel.sound.FlxSound
	{
		if (sound == null) return null;
		var vol:Float = (volume != null) ? volume : 1.0;
		var snd:flixel.sound.FlxSound = null;
		try
		{
			var resolved = resolveSoundAsset(sound);
			if (resolved != null)
				snd = flixel.FlxG.sound.play(resolved, vol, false, null, true, onComplete);
			if (onLoad != null) onLoad();
		}
		catch (_:Dynamic) {}
		return snd;
	}

	public static function playSoundOnce(sound:Dynamic, ?params:Dynamic = null):flixel.sound.FlxSound
	{
		if (sound == null) return new flixel.sound.FlxSound();
		var vol:Float = 1.0;
		var isLoop:Bool = false;
		var autoDest:Bool = true;
		var onComp:Void->Void = null;
		if (params != null)
		{
			if (Reflect.hasField(params, 'volume') && Reflect.field(params, 'volume') != null)
			{
				var pv:Float = Std.parseFloat(Std.string(Reflect.field(params, 'volume')));
				if (!Math.isNaN(pv)) vol = pv;
			}
			if (Reflect.hasField(params, 'looped') && Reflect.field(params, 'looped') == true)
				isLoop = true;
			if (Reflect.hasField(params, 'loop') && Reflect.field(params, 'loop') == true)
				isLoop = true;
			if (Reflect.hasField(params, 'autoDestroy') && Reflect.field(params, 'autoDestroy') != null)
				autoDest = (Reflect.field(params, 'autoDestroy') == true);
			else if (isLoop)
				autoDest = false;
			if (Reflect.hasField(params, 'onComplete'))
				onComp = Reflect.field(params, 'onComplete');
		}
		try
		{
			var resolved = resolveSoundAsset(sound);
			if (resolved != null)
			{
				var fs = flixel.FlxG.sound.play(resolved, vol, isLoop, null, autoDest, onComp);
				if (fs != null) return fs;
			}
		}
		catch (_:Dynamic) {}
		return new flixel.sound.FlxSound();
	}

	public static function load(sound:Dynamic, ?volumeOrLoop:Dynamic = null, ?loop:Null<Bool> = null, ?autoDestroy:Bool = false, ?autoPlay:Bool = false):flixel.sound.FlxSound
	{
		// which in V-Slice does not enable looping; only the 3rd arg (loop) loops
		var vol = 1.0;
		var isLoop = false;
		if (volumeOrLoop != null && !Std.isOfType(volumeOrLoop, Bool))
		{
			var parsed:Float = Std.parseFloat(Std.string(volumeOrLoop));
			if (!Math.isNaN(parsed)) vol = parsed;
		}
		if (loop != null) isLoop = (loop == true);

		try
		{
			var resolved = resolveSoundAsset(sound);
			if (resolved != null)
				return flixel.FlxG.sound.load(resolved, vol, isLoop, null, autoDestroy == true, autoPlay == true);
		}
		catch (_:Dynamic) {}
		return new flixel.sound.FlxSound();
	}
}

@:keep
class VSliceSongNoteData
{
	public var time:Float = 0.0;
	public var data:Int = 0;
	public var length:Float = 0.0;
	public var kind:Null<String> = null;
	public var params:Array<Dynamic> = [];
	public function new(time:Float = 0.0, data:Int = 0, length:Float = 0.0, ?kind:String = null, ?params:Array<Dynamic> = null)
	{
		this.time = time;
		this.data = data;
		this.length = length;
		this.kind = kind;
		if (params != null) this.params = params;
	}
	public function getDirection(?keyCount:Int = 4):Int
	{
		var kc:Int = (keyCount != null && keyCount > 0) ? keyCount : 4;
		var d:Int = data % kc;
		return d < 0 ? d + kc : d;
	}
	public function getMustHitNote(?keyCount:Int = 4):Bool
	{
		var kc:Int = (keyCount != null && keyCount > 0) ? keyCount : 4;
		return data < kc;
	}
	public function getStrumlineIndex(?keyCount:Int = 4):Int return getMustHitNote(keyCount) ? 0 : 1;
}

@:keep
class VSliceNoteSprite extends flixel.FlxSprite
{
	public var noteData:Dynamic = null;
	public var noteStyle:Dynamic = null;
	public var direction:Int = 0;
	public var kind:Null<String> = null;
	public var hasBeenHit:Bool = false;
	public var hasMissed:Bool = false;
	public var handledMiss:Bool = false;
	public var mayHit:Bool = false;
	public var tooEarly:Bool = false;
	public var scoreable:Bool = true;
	public var isHoldNote:Bool = false;
	public var holdNoteSprite:Dynamic = null;
	public function new(?noteStyle:Dynamic = null, ?direction:Int = 0)
	{
		super(0, 0);
		this.noteStyle = noteStyle;
		this.direction = (direction != null) ? direction : 0;
	}
}

@:keep
class VSliceGRhythmUtil
{
	public static function getNoteY(noteTimeMs:Float, scrollSpeed:Float = 1.0, isDownscroll:Bool = false, ?conductor:Dynamic = null):Float
	{
		var songPos:Float = (conductor != null && Reflect.getProperty(conductor, 'songPosition') != null)
			? Std.parseFloat(Std.string(Reflect.getProperty(conductor, 'songPosition')))
			: backend.Conductor.songPosition;
		if (Math.isNaN(songPos)) songPos = backend.Conductor.songPosition;
		var effSpeed:Float = (Math.isNaN(scrollSpeed) || scrollSpeed == 0) ? 1.0 : scrollSpeed;
		var ps = states.PlayState.instance;
		if (ps != null && !ps.isOnlineMatch() && ps.playbackRate > 0.01)
			effSpeed /= ps.playbackRate;
		return 0.45 * (noteTimeMs - songPos) * effSpeed * (isDownscroll ? -1.0 : 1.0);
	}
	public static function processWindow(note:Dynamic, ?conductor:Dynamic = null):Void
	{
		if (note == null) return;
		var nd:Dynamic = Reflect.getProperty(note, 'noteData');
		var noteTime:Float = 0.0;
		if (nd != null && Reflect.getProperty(nd, 'time') != null)
			noteTime = Std.parseFloat(Std.string(Reflect.getProperty(nd, 'time')));
		else if (Reflect.getProperty(note, 'strumTime') != null)
			noteTime = Std.parseFloat(Std.string(Reflect.getProperty(note, 'strumTime')));
		var songPos:Float = (conductor != null && Reflect.getProperty(conductor, 'songPosition') != null)
			? Std.parseFloat(Std.string(Reflect.getProperty(conductor, 'songPosition')))
			: backend.Conductor.songPosition;
		if (Math.isNaN(songPos)) songPos = backend.Conductor.songPosition;
		var diff:Float = noteTime - songPos;
		var win:Float = VSliceScoring.PBOT1_MISS_THRESHOLD;
		var hit:Bool = (Reflect.getProperty(note, 'hasBeenHit') == true);
		Reflect.setProperty(note, 'mayHit', !hit && Math.abs(diff) <= win);
		Reflect.setProperty(note, 'tooEarly', !hit && diff > win);
		Reflect.setProperty(note, 'hasMissed', !hit && diff < -win);
	}
}

@:keep
class VSliceEventData
{
	public var raw:Dynamic;
	public var value:Dynamic;
	public var eventKind:String;
	public var time:Float;

	public function new(raw:Dynamic, ?eventKind:String = '', ?time:Float = 0.0)
	{
		this.raw = (raw != null) ? raw : {};
		this.value = this.raw;
		this.eventKind = (eventKind != null) ? eventKind : '';
		this.time = (time != null) ? time : 0.0;
	}

	public function getDynamic(key:String):Dynamic
	{
		if (raw == null || key == null) return null;
		return Reflect.hasField(raw, key) ? Reflect.field(raw, key) : null;
	}

	public function getFloat(key:String):Null<Float>
	{
		var v:Dynamic = getDynamic(key);
		if (v == null) return null;
		var f:Float = Std.parseFloat(Std.string(v));
		return Math.isNaN(f) ? null : f;
	}

	public function getInt(key:String):Dynamic
	{
		var v:Dynamic = getDynamic(key);
		if (v == null) return null;
		if (Std.isOfType(v, Bool)) return v;
		if (Std.isOfType(v, Int)) return cast v;
		if (Std.isOfType(v, Float)) return Std.int(cast v);
		var s:String = Std.string(v).trim();
		if (s == 'true') return true;
		if (s == 'false') return false;
		return VSliceStd.parseInt(s);
	}

	public function getBool(key:String):Null<Bool>
	{
		var v:Dynamic = getDynamic(key);
		if (v == null) return null;
		if (Std.isOfType(v, Bool)) return cast v;
		var s:String = Std.string(v).toLowerCase().trim();
		if (s == 'true' || s == '1') return true;
		if (s == 'false' || s == '0') return false;
		return null;
	}

	public function getString(key:String):String
	{
		var v:Dynamic = getDynamic(key);
		if (v == null) return null;
		var s = Std.string(v);
		if (key == 'ease' && s.toUpperCase() != 'INSTANT' && VSliceModCompat.resolveFlxEaseDirect(s) == null)
		{
			var dirRaw:Dynamic = getDynamic('easeDir');
			if (dirRaw != null)
			{
				var combined:String = s + Std.string(dirRaw).trim();
				if (VSliceModCompat.resolveFlxEaseDirect(combined) != null)
					return combined;
			}
		}
		return s;
	}

	public function getArray(key:String):Array<Dynamic>
	{
		var v:Dynamic = getDynamic(key);
		if (v != null && Std.isOfType(v, Array)) return cast v;
		return null;
	}
}

@:keep
@:access(states.PlayState)
class VSliceStageProxy
{
	public var stageId:String;
	public var characters(get, never):VSliceStageCharactersMap;
	inline function get_characters():VSliceStageCharactersMap return VSliceModCompat.getStageCharactersMap();
	public var id(get, never):String;
	inline function get_id():String return VSliceModCompat.getActiveRawStageId(stageId);
	@:keep public var camZoom(get, set):Float;
	@:keep function get_camZoom():Float
	{
		if (states.PlayState.instance != null)
			return @:privateAccess states.PlayState.instance.vsliceStageBaseZoom;
		if (_stageData != null && _stageData.defaultZoom != null)
		{
			var z:Float = Std.parseFloat(Std.string(_stageData.defaultZoom));
			if (!Math.isNaN(z) && Math.isFinite(z) && z > 0) return z;
		}
		return 1.05;
	}
	@:keep function set_camZoom(v:Float):Float
	{
		if (states.PlayState.instance != null && !Math.isNaN(v) && Math.isFinite(v) && v > 0)
		{
			var ps = states.PlayState.instance;
			@:privateAccess ps.vsliceStageBaseZoom = v;
			ps.defaultCamZoom = v;
			@:privateAccess ps.vsliceZoomLastBase = v;
			@:privateAccess ps.vsliceZoomHelper.val = v;
		}
		return v;
	}
	public var members(get, never):Array<flixel.FlxBasic>;
	inline function get_members():Array<flixel.FlxBasic> return (states.PlayState.instance != null && states.PlayState.instance.members != null) ? states.PlayState.instance.members : [];
	public var group(get, never):Dynamic;
	function get_group():Dynamic
	{
		var stageObjs:Array<flixel.FlxBasic> = [];
		var ps = states.PlayState.instance;
		if (ps != null && ps.members != null)
		{
			for (m in ps.members)
			{
				if (m == null || m == ps.uiGroup || m == ps.comboGroup || m == ps.noteGroup) continue;
				if (VSliceModCompat.vsliceScriptStageObjs.exists(m))
					stageObjs.push(m);
			}
		}
		var self = this;
		return {
			members: stageObjs,
			iterator: function() return stageObjs.iterator(),
			remove: function(obj:flixel.FlxBasic, ?splice:Bool = false) {
				stageObjs.remove(obj);
				return self.remove(obj, splice == true);
			},
			add: function(obj:flixel.FlxBasic) return self.add(obj)
		};
	}
	public function kill():Void {}
	public function revive():Void {}
	public function buildStage():Void {}
	public function resetStage():Void {}
	private var _cameras:Array<flixel.FlxCamera> = null;
	public var cameras(get, set):Array<flixel.FlxCamera>;
	function get_cameras():Array<flixel.FlxCamera>
	{
		if (_cameras != null && _cameras.length > 0) return _cameras;
		var ps = states.PlayState.instance;
		return (ps != null && ps.camGame != null) ? [ps.camGame] : [];
	}
	function set_cameras(v:Array<flixel.FlxCamera>):Array<flixel.FlxCamera>
	{
		var clean:Array<flixel.FlxCamera> = [];
		if (v != null)
		{
			for (c in v)
				if (c != null && Std.isOfType(c, flixel.FlxCamera))
					clean.push(c);
		}
		var ps = states.PlayState.instance;
		if (clean.length == 0 && ps != null && ps.camGame != null)
			clean.push(ps.camGame);
		_cameras = clean;
		if (ps != null && _cameras.length > 0)
		{
			var setObjCams = function(obj:Dynamic):Void {
				if (obj == null || !Std.isOfType(obj, flixel.FlxBasic)) return;
				if (obj == ps.uiGroup || obj == ps.comboGroup || obj == ps.noteGroup) return;
				var fb:flixel.FlxBasic = cast obj;
				fb.cameras = _cameras.copy();
			};
			for (grp in [ps.boyfriendGroup, ps.dadGroup, ps.gfGroup])
				setObjCams(grp);
			for (ch in [ps.boyfriend, ps.dad, ps.gf, ps._autoABot])
				setObjCams(ch);
			for (obj in VSliceModCompat.vsliceScriptStageObjs.keys())
				setObjCams(obj);
			if (ps._stageJsonVarSnapshots != null && ps.variables != null)
			{
				for (k in ps._stageJsonVarSnapshots.keys())
					setObjCams(ps.variables.get(k));
			}
		}
		return _cameras;
	}
	public var camera(get, set):flixel.FlxCamera;
	function get_camera():flixel.FlxCamera
	{
		var cams = get_cameras();
		return (cams != null && cams.length > 0) ? cams[0] : null;
	}
	function set_camera(v:flixel.FlxCamera):flixel.FlxCamera
	{
		set_cameras(v != null ? [v] : []);
		return get_camera();
	}
	public var _stageData:Dynamic;
	public function new(stageId:String)
	{
		this.stageId = stageId;
		this._stageData = StageData.getStageFile(stageId);
	}

	public function getDad(?remove:Bool = false):Dynamic
	{
		var ps = states.PlayState.instance;
		if (ps == null || (VSliceModCompat.isActive() && VSliceModCompat.activeHideOpponent)) return null;
		var ch = ps.dad;
		if (remove == true && ch != null && ps.dadGroup != null && !ps.isOnlineDadSkinLocked())
			ps.dadGroup.remove(ch, true);
		return ch;
	}
	public function getOpponent(?remove:Bool = false):Dynamic return getDad(remove);
	public function getBoyfriend(?remove:Bool = false):Dynamic
	{
		var ps = states.PlayState.instance;
		if (ps == null || (VSliceModCompat.isActive() && VSliceModCompat.activeHideBoyfriend)) return null;
		var ch = ps.boyfriend;
		if (remove == true && ch != null && ps.boyfriendGroup != null && !ps.isOnlineBfSkinLocked())
			ps.boyfriendGroup.remove(ch, true);
		return ch;
	}
	public function getPlayer(?remove:Bool = false):Dynamic return getBoyfriend(remove);
	public function getGirlfriend(?remove:Bool = false):Dynamic
	{
		var ps = states.PlayState.instance;
		if (ps == null || (VSliceModCompat.isActive() && VSliceModCompat.activeHideGirlfriend)) return null;
		var ch = ps.gf;
		if (remove == true && ch != null && ps.gfGroup != null)
			ps.gfGroup.remove(ch, true);
		return ch;
	}
	public function getCharacter(charType:Dynamic):Dynamic
	{
		var k:String = (charType != null) ? Std.string(charType).toLowerCase() : '';
		return switch (k)
		{
			case 'bf' | 'boyfriend' | 'player' | '0': getBoyfriend();
			case 'dad' | 'opponent' | '1': getDad();
			case 'gf' | 'girlfriend' | '2': getGirlfriend();
			default: getNamedProp(Std.string(charType));
		};
	}
	public function getNamedProp(name:String):Dynamic
	{
		return (states.PlayState.instance != null && states.PlayState.instance.variables != null)
			? states.PlayState.instance.variables.get(name) : null;
	}
	public function add(obj:flixel.FlxBasic):flixel.FlxBasic
	{
		if (VSliceStageCharactersMap.isLockedReplacement(obj)) return obj;
		if (states.PlayState.instance != null && obj != null)
		{
			var ps = states.PlayState.instance;
			VSliceModCompat.markScriptStageObject(obj);
			var onHudOrOther:Bool = (obj.cameras != null && (obj.cameras.contains(ps.camHUD) || obj.cameras.contains(ps.camOther)));
			if (!onHudOrOther && _cameras != null && _cameras.length > 0 && (obj.cameras == null || obj.cameras.length == 0 || obj.cameras == flixel.FlxG.cameras.list || (ps.camGame != null && obj.cameras.contains(ps.camGame))))
				obj.cameras = _cameras.copy();
			if (!onHudOrOther && ps.members != null)
			{
				var hudLimit:Int = ps.members.length;
				for (hudObj in [ps.uiGroup, ps.comboGroup, ps.noteGroup])
				{
					if (hudObj != null)
					{
						var idx:Int = ps.members.indexOf(hudObj);
						if (idx >= 0 && idx < hudLimit) hudLimit = idx;
					}
				}
				if (hudLimit < ps.members.length)
				{
					var res = ps.insert(hudLimit, obj);
					if (VSliceModCompat.vsliceZIndexMap.exists(obj))
						VSliceModCompat.applyStageZOrder(ps);
					return res;
				}
			}
			var res = ps.add(obj);
			if (!onHudOrOther && VSliceModCompat.vsliceZIndexMap.exists(obj))
				VSliceModCompat.applyStageZOrder(ps);
			return res;
		}
		return obj;
	}
	public function remove(obj:flixel.FlxBasic, Splice:Bool = false):flixel.FlxBasic
	{
		if (states.PlayState.instance != null && obj != null)
		{
			var ps = states.PlayState.instance;
			if (Std.isOfType(obj, flixel.FlxSprite))
			{
				var spr:flixel.FlxSprite = cast obj;
				// Never let a mid-song stage swap remove a locked custom skin.
				if (spr == ps.boyfriend && ps.isOnlineBfSkinLocked())
					return obj;
				if (spr == ps.dad && ps.isOnlineDadSkinLocked())
					return obj;
				if (ps.boyfriendGroup != null && ps.boyfriendGroup.members != null && ps.boyfriendGroup.members.indexOf(spr) >= 0)
					ps.boyfriendGroup.remove(spr, Splice);
				if (ps.dadGroup != null && ps.dadGroup.members != null && ps.dadGroup.members.indexOf(spr) >= 0)
					ps.dadGroup.remove(spr, Splice);
				if (ps.gfGroup != null && ps.gfGroup.members != null && ps.gfGroup.members.indexOf(spr) >= 0)
					ps.gfGroup.remove(spr, Splice);
			}
			return ps.remove(obj, Splice);
		}
		return obj;
	}
	public function insert(position:Int, obj:flixel.FlxBasic):flixel.FlxBasic
	{
		if (VSliceStageCharactersMap.isLockedReplacement(obj)) return obj;
		if (states.PlayState.instance != null && obj != null)
		{
			var ps = states.PlayState.instance;
			if (Std.isOfType(obj, flixel.FlxSprite))
			{
				var spr:flixel.FlxSprite = cast obj;
				var grp:flixel.group.FlxSpriteGroup = (spr == ps.boyfriend) ? ps.boyfriendGroup
					: ((spr == ps.dad) ? ps.dadGroup : ((spr == ps.gf) ? ps.gfGroup : null));
				if (grp != null)
				{
					if (grp.members != null && grp.members.indexOf(spr) < 0)
						grp.add(spr);
					if (VSliceModCompat.vsliceZIndexMap.exists(obj))
						VSliceModCompat.applyStageZOrder(ps);
					return obj;
				}
			}
			VSliceModCompat.markScriptStageObject(obj);
			var onHudOrOther:Bool = (obj.cameras != null && (obj.cameras.contains(ps.camHUD) || obj.cameras.contains(ps.camOther)));
			if (!onHudOrOther && _cameras != null && _cameras.length > 0 && (obj.cameras == null || obj.cameras.length == 0 || obj.cameras == flixel.FlxG.cameras.list || (ps.camGame != null && obj.cameras.contains(ps.camGame))))
				obj.cameras = _cameras.copy();
			var targetPos:Int = position;
			if (!onHudOrOther && ps.members != null)
			{
				var hudLimit:Int = ps.members.length;
				for (hudObj in [ps.uiGroup, ps.comboGroup, ps.noteGroup])
				{
					if (hudObj != null)
					{
						var idx:Int = ps.members.indexOf(hudObj);
						if (idx >= 0 && idx < hudLimit) hudLimit = idx;
					}
				}
				if (targetPos < 0 || targetPos > hudLimit) targetPos = hudLimit;
			}
			else if (targetPos < 0)
			{
				targetPos = 0;
			}
			var res = ps.insert(targetPos, obj);
			if (!onHudOrOther && VSliceModCompat.vsliceZIndexMap.exists(obj))
				VSliceModCompat.applyStageZOrder(ps);
			return res;
		}
		return obj;
	}
	public function addCharacter(charObj:Dynamic, charType:Int = 0)
	{
		var ps = states.PlayState.instance;
		if (ps == null || charObj == null || !Std.isOfType(charObj, objects.Character)) return;
		var ch:objects.Character = cast charObj;

		// V-Slice CharacterType.OTHER (3) / extra stage characters must not replace or reposition BF/DAD/GF slots
		if (charType != 0 && charType != 1 && charType != 2)
		{
			ch.isPlayer = false;
			ch.flipX = ch.originalFlipX;
			ch.cameras = (_cameras != null && _cameras.length > 0) ? _cameras.copy() : null;
			ch.revive();
			ch.active = true;
			ch.visible = true;
			ch.exists = true;
			if (!ch.vslicePositioned)
			{
				ch.originalPosition.set(ch.x, ch.y);
				ch.vslicePositioned = true;
				ch.applyVSliceCurrentOffset();
				ch.resetCameraFocusPoint();
			}
			if (ps.members != null && ps.members.indexOf(ch) < 0)
			{
				var gfIdx:Int = (ps.gfGroup != null) ? ps.members.indexOf(ps.gfGroup) : -1;
				if (gfIdx >= 0) ps.insert(gfIdx, ch);
				else ps.add(ch);
			}
			if (ch.curCharacter != null && ch.curCharacter.length > 0 && ps.variables != null)
				ps.variables.set(ch.curCharacter, ch);
			if (!VSliceModCompat.vsliceOtherChars.contains(ch))
				VSliceModCompat.vsliceOtherChars.push(ch);
			VSliceModCompat.applyStageZOrder(ps);
			return;
		}

		// online custom skin lock: never overwrite active BF/DAD slots (still swap non-locked teammates)
		if (charType == 0 && ps.isOnlineBfSkinLocked() && ps.boyfriend != null && ps.boyfriend != ch)
		{
			var swappedBfId:String = (ch != null) ? ch.curCharacter : null;
			ps.boyfriend.revive();
			ps.boyfriend.visible = true;
			ps.boyfriend.active = true;
			if (ps.boyfriendGroup != null && ps.boyfriendGroup.members != null && ps.boyfriendGroup.members.indexOf(ps.boyfriend) < 0)
				ps.boyfriendGroup.add(ps.boyfriend);
			if (ch != null) { ch.kill(); ch.visible = false; }
			if (swappedBfId != null && swappedBfId.length > 0)
			{
				ps.boyfriend.onlineVirtualCharacter = swappedBfId;
				if (ps.isOnlineMatch()) ps.syncOnlineExtraCharsSwap(true, swappedBfId);
			}
			return;
		}
		if (charType == 1 && ps.isOnlineDadSkinLocked() && ps.dad != null && ps.dad != ch)
		{
			var swappedDadId:String = (ch != null) ? ch.curCharacter : null;
			ps.dad.revive();
			ps.dad.visible = true;
			ps.dad.active = true;
			if (ps.dadGroup != null && ps.dadGroup.members != null && ps.dadGroup.members.indexOf(ps.dad) < 0)
				ps.dadGroup.add(ps.dad);
			if (ch != null) { ch.kill(); ch.visible = false; }
			if (swappedDadId != null && swappedDadId.length > 0)
			{
				ps.dad.onlineVirtualCharacter = swappedDadId;
				if (ps.isOnlineMatch()) ps.syncOnlineExtraCharsSwap(false, swappedDadId);
			}
			return;
		}

		var grp = (charType == 0) ? ps.boyfriendGroup : ((charType == 1) ? ps.dadGroup : ps.gfGroup);
		var prevChar:objects.Character = (charType == 0) ? ps.boyfriend : ((charType == 1) ? ps.dad : ps.gf);
		var alreadyInGrp:Bool = (grp != null && grp.members.indexOf(ch) >= 0);

		var wantPlayer = (charType == 0);
		ch.isPlayer = wantPlayer;
		ch.flipX = (ch.originalFlipX != wantPlayer);
		ch.cameras = (_cameras != null && _cameras.length > 0) ? _cameras.copy() : null;
		ch.revive();
		ch.active = true;
		ch.visible = true;

		if (grp != null && prevChar != null && prevChar != ch && grp.members.indexOf(prevChar) >= 0)
			grp.remove(prevChar, true);
		if (prevChar != null && prevChar != ch && !VSliceModCompat.vsliceZIndexMap.exists(ch) && VSliceModCompat.vsliceZIndexMap.exists(prevChar))
			VSliceModCompat.vsliceZIndexMap.set(ch, VSliceModCompat.vsliceZIndexMap.get(prevChar));
		if (ps.members != null && ps.members.indexOf(ch) >= 0)
			ps.remove(ch, true);
		ch.active = true;
		ch.exists = true;

		if (grp != null && !alreadyInGrp)
		{
			ch.vslicePositioned = false;
			ch.setPosition(0, 0);
			var roleStr:String = (charType == 0) ? 'bf' : ((charType == 1) ? 'dad' : 'gf');
			ps.startCharacterPos(ch, charType != 0, roleStr);
			grp.add(ch);
			ps.finalizeVSliceCharacterPosition(ch, charType);
		}
		else if (alreadyInGrp && !ch.vslicePositioned)
		{
			ps.finalizeVSliceCharacterPosition(ch, charType);
		}

		if (charType == 0)
		{
			ps.boyfriend = ch;
			if (ps.boyfriendMap != null && ch.curCharacter != null)
				ps.boyfriendMap.set(ch.curCharacter, ch);
			if (ps.isOnlineMatch() && ch.curCharacter != null)
				ps.syncOnlineExtraCharsSwap(true, ch.curCharacter);
		}
		else if (charType == 1)
		{
			ps.dad = ch;
			if (ps.dadMap != null && ch.curCharacter != null)
				ps.dadMap.set(ch.curCharacter, ch);
			if (ps.isOnlineMatch() && ch.curCharacter != null)
				ps.syncOnlineExtraCharsSwap(false, ch.curCharacter);
		}
		else if (charType == 2)
		{
			ps.gf = ch;
			if (ps.gfMap != null && ch.curCharacter != null)
				ps.gfMap.set(ch.curCharacter, ch);
		}
		if (ps.healthBar != null && !ps.healthBar.customColorsApplied)
			ps.reloadHealthBarColors();
	}
	public function refresh()
	{
		if (states.PlayState.instance != null)
			VSliceModCompat.applyStageZOrder(states.PlayState.instance);
	}
	public function scriptCall(funcToRun:String, ?args:Array<Dynamic>):Dynamic
	{
		var hs = VSliceScriptRegistry.findById(get_id());
		if (hs == null && stageId != null) hs = VSliceScriptRegistry.findById(stageId);
		if (hs != null) return hs.scriptCall(funcToRun, args);
		return null;
	}
	public function scriptHas(field:String):Bool
	{
		if (field == null || field.length == 0) return false;
		var hs = VSliceScriptRegistry.findById(get_id());
		if (hs == null && stageId != null) hs = VSliceScriptRegistry.findById(stageId);
		return hs != null && hs.exists(field);
	}
	public inline function scriptExists(field:String):Bool return scriptHas(field);
	public function scriptGet(field:String):Dynamic
	{
		if (field == null || field.length == 0) return null;
		var hs = VSliceScriptRegistry.findById(get_id());
		if (hs == null && stageId != null) hs = VSliceScriptRegistry.findById(stageId);
		return hs != null ? hs.scriptGet(field) : null;
	}
	public function scriptSet(field:String, value:Dynamic):Dynamic
	{
		if (field == null || field.length == 0) return value;
		var hs = VSliceScriptRegistry.findById(get_id());
		if (hs == null && stageId != null) hs = VSliceScriptRegistry.findById(stageId);
		if (hs != null) hs.scriptSet(field, value);
		return value;
	}
	public function getStageField(f:String):Dynamic
	{
		if (f == null) return null;
		if (_stageData != null && Reflect.hasField(_stageData, f))
			return Reflect.field(_stageData, f);
		return scriptGet(f);
	}
}

@:keep
class VSliceReflectUtil
{
	public static function getAnonymousField(obj:Dynamic, field:String):Dynamic
	{
		if (obj == null || field == null) return null;
		if (obj == flixel.tweens.FlxEase)
			return VSliceModCompat.resolveFlxEase(field);
		if (Reflect.hasField(obj, field))
			return Reflect.field(obj, field);
		return try Reflect.getProperty(obj, field) catch (_:Dynamic) null;
	}

	public static function getField(obj:Dynamic, field:String):Dynamic
		return getAnonymousField(obj, field);

	public static function field(obj:Dynamic, field:String):Dynamic
		return getAnonymousField(obj, field);

	public static function setField(obj:Dynamic, field:String, value:Dynamic)
	{
		if (obj == null || field == null) return;
		try Reflect.setField(obj, field, value) catch (_:Dynamic) {}
	}

	public static function hasField(obj:Dynamic, field:String):Bool
	{
		if (obj == null || field == null) return false;
		return Reflect.hasField(obj, field);
	}

	public static function fields(obj:Dynamic):Array<String>
	{
		if (obj == null) return [];
		return try Reflect.fields(obj) catch (_:Dynamic) [];
	}

	public static function delete(obj:Dynamic, field:String):Bool
	{
		if (obj == null || field == null) return false;
		return try Reflect.deleteField(obj, field) catch (_:Dynamic) false;
	}

	public static function getClassNameOf(obj:Dynamic):String
	{
		if (obj == null) return 'null';
		if (Std.isOfType(obj, states.PlayState)) return 'funkin.play.PlayState';
		var cls = Type.getClass(obj);
		return cls != null ? Type.getClassName(cls) : Type.typeof(obj) + '';
	}
}

@:keep
class VSliceModStore
{
	static var _store:Map<String, Dynamic> = new Map();

	public static function register(id:String, ?value:Dynamic):Dynamic
	{
		if (id == null) return value;
		if (!_store.exists(id))
			_store.set(id, value != null ? value : {});
		return _store.get(id);
	}

	public static function get(id:String):Dynamic
	{
		if (id == null) return null;
		return _store.get(id);
	}

	public static function has(id:String):Bool
	{
		return id != null && _store.exists(id);
	}

	public static function remove(id:String):Bool
	{
		return id != null && _store.remove(id);
	}

	public static function clear()
	{
		_store.clear();
	}
}

@:keep
class VSliceReflect
{
	public static function hasField(o:Dynamic, field:String):Bool return Reflect.hasField(o, field);
	public static function field(o:Dynamic, field:String):Dynamic
	{
		if (o == flixel.tweens.FlxEase)
			return VSliceModCompat.resolveFlxEase(field);
		var v:Dynamic = Reflect.field(o, field);
		if (v == null) v = try Reflect.getProperty(o, field) catch (_:Dynamic) null;
		return v;
	}
	public static function setField(o:Dynamic, field:String, value:Dynamic):Void Reflect.setField(o, field, value);
	public static function getProperty(o:Dynamic, field:String):Dynamic
	{
		if (o == flixel.tweens.FlxEase)
			return VSliceModCompat.resolveFlxEase(field);
		if (states.PlayState.instance != null && o == states.PlayState.instance)
		{
			switch (field)
			{
				case 'scoreText': return states.PlayState.instance.scoreTxt;
				case 'healthBarBG': return (states.PlayState.instance.healthBar != null) ? states.PlayState.instance.healthBar.bg : null;
				case 'isBotPlayMode': return states.PlayState.instance.cpuControlled;
				case 'currentStage': return VSliceModCompat.getStageProxy(VSliceModCompat.activeRawStageId != null ? VSliceModCompat.activeRawStageId : states.PlayState.curStage);
				case 'other': return states.PlayState.instance.camOther;
				case 'hud' | 'camHUD': return states.PlayState.instance.camHUD;
				case 'game' | 'camGame': return states.PlayState.instance.camGame;
			}
		}
		return Reflect.getProperty(o, field);
	}
	public static function setProperty(o:Dynamic, field:String, value:Dynamic)
	{
		if (states.PlayState.instance != null && o == states.PlayState.instance)
		{
			if (field == 'isBotPlayMode')
			{
				states.PlayState.instance.cpuControlled = (value == true);
				return;
			}
			if (field == 'currentStage')
			{
				if (value != null && Std.isOfType(value, VSliceStageProxy))
				{
					var stProxy:VSliceStageProxy = cast value;
					if (stProxy.stageId != null && stProxy.stageId.length > 0)
						VSliceModCompat.switchRuntimeStage(stProxy.stageId);
				}
				return;
			}
		}
		Reflect.setProperty(o, field, value);
	}
	public static function callMethod(o:Dynamic, func:haxe.Constraints.Function, args:Array<Dynamic>):Dynamic return Reflect.callMethod(o, func, args);
	public static function fields(o:Dynamic):Array<String> return Reflect.fields(o);
	public static function isFunction(f:Dynamic):Bool return Reflect.isFunction(f);
	public static function deleteField(o:Dynamic, field:String):Bool return Reflect.deleteField(o, field);
	public static function compare<T>(a:T, b:T):Int return Reflect.compare(a, b);
	public static function compareMethods(f1:Dynamic, f2:Dynamic):Bool return Reflect.compareMethods(f1, f2);
	public static function isObject(v:Dynamic):Bool return Reflect.isObject(v);
	public static function isEnumValue(v:Dynamic):Bool return Reflect.isEnumValue(v);
	public static function copy<T>(o:Null<T>):Null<T> return Reflect.copy(o);
}

@:keep
class VSliceHScriptedClass
{
	public function new(?args:Dynamic) {}
}

@:keep
class VSliceDropShadowShader extends flixel.system.FlxAssets.FlxShader
{
	public var color(default, set):flixel.util.FlxColor;
	public var angle(default, set):Float;
	public var angleOffset(default, set):Float;
	public var distance(default, set):Float;
	public var strength(default, set):Float;
	public var threshold(default, set):Float;
	public var useAltMask(default, set):Bool;
	public var altMaskImage(default, set):openfl.display.BitmapData;
	public var maskThreshold(default, set):Float;
	public var attachedSprite(default, set):Dynamic;

	public var baseHue(default, set):Float;
	public var baseSaturation(default, set):Float;
	public var baseBrightness(default, set):Float;
	public var baseContrast(default, set):Float;
	var _lastFrameInfo:Dynamic = null;
	var _lastFb0:Float = -1.0;
	var _lastFb1:Float = -1.0;
	var _lastFb2:Float = -1.0;
	var _lastFb3:Float = -1.0;
	var _frameBoundsCache:Array<Float> = [0.0, 0.0, 1.0, 1.0];

	function makeHueMatrix(h:Float):Array<Float>
	{
		var c = Math.cos(h);
		var s = Math.sin(h);
		var wR = 0.299;
		var wG = 0.587;
		var wB = 0.114;
		return [
			wR + (1 - wR) * c - wR * s,          wG - wG * c - wG * s, wB - wB * c + (1 - wB) * s,
			   wR - wR * c + 0.143 * s, wG + (1 - wG) * c + 0.140 * s,    wB - wB * c - 0.283 * s,
			wR - wR * c - (1 - wR) * s,          wG - wG * c + wG * s, wB + (1 - wB) * c + wB * s
		];
	}

	function makeSaturationMatrix(s:Float):Array<Float>
	{
		var lr = 0.2126;
		var lg = 0.7152;
		var lb = 0.0722;
		var inv = 1.0 - s;
		return [
			lr * inv + s,     lg * inv,   lb * inv,
			    lr * inv, lg * inv + s,   lb * inv,
			    lr * inv,     lg * inv, lb * inv + s
		];
	}

	function updateAngle()
	{
		var newAngle = (angle + angleOffset) * flixel.math.FlxAngle.TO_RAD;
		var cos = Math.cos(newAngle);
		var sin = Math.sin(newAngle);
		if (angCos != null) angCos.value = [cos];
		if (angSin != null) angSin.value = [sin];
	}

	public function setAdjustColor(b:Float, h:Float, c:Float, s:Float)
	{
		baseBrightness = b;
		baseHue = h;
		baseContrast = c;
		baseSaturation = s;
	}

	function set_baseHue(val:Float):Float
	{
		baseHue = val;
		if (hueMatrix != null) hueMatrix.value = makeHueMatrix(val * flixel.math.FlxAngle.TO_RAD);
		return baseHue;
	}

	function set_baseSaturation(val:Float):Float
	{
		baseSaturation = val;
		if (val > 0) val *= 3;
		val = 1 + (val / 100);
		if (saturationMatrix != null) saturationMatrix.value = makeSaturationMatrix(val);
		return baseSaturation;
	}

	function set_baseBrightness(val:Float):Float
	{
		baseBrightness = val;
		if (brightness != null) brightness.value = [val / 255];
		return baseBrightness;
	}

	function set_baseContrast(val:Float):Float
	{
		var e = 2.718281828459045;
		baseContrast = val;
		val = 1 + (val / 100);
		if (val > 1.0)
		{
			val = (((0.00852259 * Math.pow(e, 4.76454 * (val - 1.0))) * 1.01) - 0.0086078159) * 10.0;
			val += 1.0;
		}
		if (contrast != null) contrast.value = [val];
		return baseContrast;
	}

	function set_threshold(val:Float):Float
	{
		threshold = val;
		if (thr != null) thr.value = [val];
		return val;
	}

	function set_color(col:flixel.util.FlxColor):flixel.util.FlxColor
	{
		color = col;
		if (dropColor != null) dropColor.value = [color.red / 255, color.green / 255, color.blue / 255];
		return color;
	}

	function set_angle(val:Float):Float
	{
		angle = val;
		updateAngle();
		return val;
	}

	function set_angleOffset(val:Float):Float
	{
		if (angleOffset == val) return val;
		angleOffset = val;
		updateAngle();
		return val;
	}

	function set_distance(val:Float):Float
	{
		distance = val;
		if (dist != null) dist.value = [val];
		return val;
	}

	function set_strength(val:Float):Float
	{
		strength = val;
		if (str != null) str.value = [val];
		return val;
	}

	function set_attachedSprite(spr:Dynamic):Dynamic
	{
		attachedSprite = spr;
		if (spr != null && spr.frame != null) updateFrameInfo(spr.frame);
		if (spr != null && Reflect.hasField(spr, "isAnimate") && Reflect.field(spr, "isAnimate") == true)
		{
			if (Reflect.hasField(spr, "useRenderTexture"))
				Reflect.setField(spr, "useRenderTexture", true);
		}
		return spr;
	}

	public function loadAltMask(path:String)
	{
		if (path == null || path.length == 0) return;
		var bmp:openfl.display.BitmapData = null;
		var normalized = StringTools.replace(path, '\\', '/');
		var maskCacheKey = '__vslice_altmask__::$normalized';
		var tracked:flixel.graphics.FlxGraphic = Paths.currentTrackedAssets.get(maskCacheKey);
		if (Paths.isGraphicValid(tracked))
		{
			if (!Paths.localTrackedAssets.contains(maskCacheKey))
				Paths.localTrackedAssets.push(maskCacheKey);
			altMaskImage = tracked.bitmap;
			return;
		}
		#if MODS_ALLOWED
		var modPath:String = Paths.modFolders('images/' + normalized + '.png');
		if (sys.FileSystem.exists(modPath))
			bmp = openfl.display.BitmapData.fromFile(modPath);
		#end
		#if sys
		if (bmp == null)
		{
			var directCandidates:Array<String> = [
				normalized,
				normalized + '.png',
				'assets/shared/images/' + normalized + '.png',
				'assets/week6/images/' + normalized + '.png',
				'assets/week7/images/' + normalized + '.png',
				'assets/images/' + normalized + '.png'
			];
			for (dc in directCandidates)
			{
				if (sys.FileSystem.exists(dc))
				{
					bmp = openfl.display.BitmapData.fromFile(dc);
					if (bmp != null) break;
				}
			}
		}
		#end
		if (bmp == null)
		{
			var assetCandidates:Array<String> = [
				normalized,
				'assets/shared/images/' + normalized + '.png',
				'assets/week6/images/' + normalized + '.png',
				'assets/week7/images/' + normalized + '.png',
				'assets/images/' + normalized + '.png',
				'week6:assets/week6/images/' + normalized + '.png',
				'week7:assets/week7/images/' + normalized + '.png'
			];
			for (ac in assetCandidates)
			{
				if (openfl.utils.Assets.exists(ac, openfl.utils.AssetType.IMAGE))
				{
					bmp = openfl.utils.Assets.getBitmapData(ac, false);
					if (bmp != null) break;
				}
			}
		}
		if (bmp != null)
		{
			var cachedMask = Paths.cacheBitmap(maskCacheKey, null, bmp, false, maskCacheKey);
			altMaskImage = (cachedMask != null && cachedMask.bitmap != null) ? cachedMask.bitmap : bmp;
			return;
		}
		if (bmp == null)
		{
			var g:flixel.graphics.FlxGraphic = Paths.image(normalized);
			if (g != null)
				bmp = g.bitmap;
		}
		if (bmp != null)
			altMaskImage = bmp;
	}

	public function updateFrameInfo(frame:Dynamic)
	{
		if (frame == null || uFrameBounds == null) return;

		var b0 = 0.0;
		var b1 = 0.0;
		var b2 = 1.0;
		var b3 = 1.0;
		var hasBounds = false;

		if (Std.isOfType(frame, flixel.graphics.frames.FlxFrame))
		{
			var ff:flixel.graphics.frames.FlxFrame = cast frame;
			if (frame == _lastFrameInfo && angleOffset == ff.angle) return;
			if (ff.frame != null && ff.parent != null && ff.parent.width > 0 && ff.parent.height > 0)
			{
				b0 = ff.frame.x / ff.parent.width;
				b1 = ff.frame.y / ff.parent.height;
				b2 = (ff.frame.x + ff.frame.width) / ff.parent.width;
				b3 = (ff.frame.y + ff.frame.height) / ff.parent.height;
				hasBounds = true;
			}
			else if (ff.uv != null)
			{
				b0 = ff.uv.x; b1 = ff.uv.y; b2 = ff.uv.width; b3 = ff.uv.height;
				hasBounds = true;
			}
			_lastFrameInfo = frame;
			if (hasBounds && (b0 != _lastFb0 || b1 != _lastFb1 || b2 != _lastFb2 || b3 != _lastFb3))
			{
				_lastFb0 = b0; _lastFb1 = b1; _lastFb2 = b2; _lastFb3 = b3;
				_frameBoundsCache[0] = b0; _frameBoundsCache[1] = b1; _frameBoundsCache[2] = b2; _frameBoundsCache[3] = b3;
				uFrameBounds.value = _frameBoundsCache;
			}
			angleOffset = ff.angle;
			return;
		}

		if (frame == _lastFrameInfo && (frame.angle == null || angleOffset == frame.angle)) return;
		if (frame.frame != null && frame.parent != null && frame.parent.width > 0 && frame.parent.height > 0)
		{
			b0 = frame.frame.x / frame.parent.width;
			b1 = frame.frame.y / frame.parent.height;
			b2 = (frame.frame.x + frame.frame.width) / frame.parent.width;
			b3 = (frame.frame.y + frame.frame.height) / frame.parent.height;
			hasBounds = true;
		}
		else if (frame.uv != null)
		{
			b0 = frame.uv.x; b1 = frame.uv.y; b2 = frame.uv.width; b3 = frame.uv.height;
			hasBounds = true;
		}
		_lastFrameInfo = frame;
		if (hasBounds && (b0 != _lastFb0 || b1 != _lastFb1 || b2 != _lastFb2 || b3 != _lastFb3))
		{
			_lastFb0 = b0; _lastFb1 = b1; _lastFb2 = b2; _lastFb3 = b3;
			_frameBoundsCache[0] = b0; _frameBoundsCache[1] = b1; _frameBoundsCache[2] = b2; _frameBoundsCache[3] = b3;
			uFrameBounds.value = _frameBoundsCache;
		}
		if (frame.angle != null) angleOffset = frame.angle;
	}

	function set_altMaskImage(_bitmapData:openfl.display.BitmapData):openfl.display.BitmapData
	{
		altMaskImage = _bitmapData;
		if (altMask != null) altMask.input = _bitmapData;
		return _bitmapData;
	}

	function set_maskThreshold(val:Float):Float
	{
		maskThreshold = val;
		if (thr2 != null) thr2.value = [val];
		return val;
	}

	function set_useAltMask(val:Bool):Bool
	{
		useAltMask = val;
		if (useMask != null) useMask.value = [val];
		return val;
	}

	@:glFragmentSource('
		#pragma header

		#ifndef GL_ES
			#if __VERSION__ >= 130
				#define HAS_DERIVATIVES
			#endif
		#endif

		uniform vec4 uFrameBounds;
		uniform float dist;
		uniform float str;
		uniform float thr;

		uniform float angCos;
		uniform float angSin;

		uniform sampler2D altMask;
		uniform bool useMask;
		uniform float thr2;

		uniform vec3 dropColor;

		uniform mat3 hueMatrix;
		uniform float contrast;
		uniform mat3 saturationMatrix;
		uniform float brightness;

		const vec3 lumaValue = vec3(0.2126, 0.7152, 0.0722);

		vec3 applyHSBCEffect(vec3 color)
		{
			vec3 bh = (brightness + color) * hueMatrix;
			vec3 c = (bh - 0.25) * contrast + 0.25;
			vec3 s = c * saturationMatrix;
			return s;
		}

		float getLumaRGB(vec3 color)
		{
			return dot(color.rgb, lumaValue);
		}

		vec4 getTexRGBA(vec2 uv)
		{
			return texture2D(bitmap, uv);
		}

		float lwidth_manual(float center, vec2 uv, vec2 px)
		{
			vec3 p2x1 = getTexRGBA(uv + vec2(1.0, 0.0) * px).rgb;
			vec3 p1x2 = getTexRGBA(uv + vec2(0.0, 1.0) * px).rgb;
			vec3 p2x2 = getTexRGBA(uv + vec2(1.0, 1.0) * px).rgb;

			float right     = getLumaRGB(p2x1);
			float down      = getLumaRGB(p1x2);
			float diagonal  = getLumaRGB(p2x2);

			float dx = abs(right - center);
			float dy = abs(down - center);
			float dd = abs(diagonal - center);

			return ((dx + dy + dd * 0.7) / (1.0 + 1.0 + 0.7)) * 2.0;
		}

		float getThreshold(vec2 uv)
		{
			float threshold = thr;
			if (useMask)
			{
				float maskIntensity = texture2D(altMask, uv).b;
				if (maskIntensity > 0.0)
					threshold = thr2;
			}
			return threshold;
		}

		vec4 createDropShadowEx(vec2 uv, vec2 ratio, vec2 size)
		{
			vec4 color4 = texture2D(bitmap, uv);
			if (color4.a <= 0.001)
				return vec4(0.0);

			#ifdef HAS_DERIVATIVES
				vec2 px = max(ratio, fwidth(uv));
			#else
				vec2 px = ratio;
			#endif

			vec3 color3_no_effect = color4.a > 0.0 ? color4.rgb / color4.a : color4.rgb;
			float color3_light = getLumaRGB(color4.rgb);
			float safeDelta = max(lwidth_manual(color3_light, uv, px), 0.0001);
			float threshold = getThreshold(uv);
			float intensity = smoothstep(threshold - safeDelta, threshold + safeDelta, color3_light);

			float shadowAlpha = 0.0;
			vec3 color3 = applyHSBCEffect(color3_no_effect);

			vec2 checked = vec2(
				uv.x + (dist * angCos * ratio.x),
				uv.y - (dist * angSin * ratio.y)
			);

			if (str > 0.0 &&
				checked.x > uFrameBounds.x &&
				checked.y > uFrameBounds.y &&
				checked.x < uFrameBounds.z &&
				checked.y < uFrameBounds.w)
			{
				shadowAlpha = texture2D(bitmap, checked).a;
			}

			float rim = (1.0 - (shadowAlpha * str)) * intensity;
			color3 += dropColor * rim;

			return vec4(color3 * color4.a, color4.a);
		}

		void main()
		{
			gl_FragColor = createDropShadowEx(openfl_TextureCoordv, 1.0 / openfl_TextureSize.xy, openfl_TextureSize.xy);
		}
	')
	public function new()
	{
		super();
		// wait for ShaderMacro uniform params before setting defaults
		this.__initGL();
		if (uFrameBounds != null) uFrameBounds.value = [0, 0, 1, 1];

		color = flixel.util.FlxColor.WHITE;
		angle = 0;
		angleOffset = 0;
		strength = 1;
		distance = 15;
		threshold = 0.1;

		baseHue = 0;
		baseSaturation = 0;
		baseBrightness = 0;
		baseContrast = 0;

		useAltMask = false;
	}
}

@:keep
class VSliceSpeakerSprite extends #if flxanimate flxanimate.PsychFlxAnimate #else VSliceSprite #end
{
	public var vizSprites:Array<flixel.FlxSprite> = [];
	var _hasSpeakerAtlas:Bool = false;

	public function new(?x:Float = 0, ?y:Float = 0)
	{
		super(x, y);
		#if (sys && flxanimate)
		try
		{
			var loaded = VSliceModCompat.loadDiskAnimateAtlas('characters/gf-qt/speakers');
			if (loaded != null)
			{
				loadAtlasEx(loaded.graphic, loaded.spritemap, loaded.animJson);
				if (anim != null && anim.curSymbol != null)
				{
					anim.addBySymbol('bump', anim.curSymbol.name, 24, false);
					anim.play('bump', true);
					_hasSpeakerAtlas = true;
				}
			}
		}
		catch (e:Dynamic)
		{
			trace('[VSliceSpeakerSprite] Failed to load speaker atlas: $e');
		}
		#end
	}

	public function initAnalyzer(?snd:Dynamic) {}
	public function setVisualizer(?snd:Dynamic) {}
	public function bop(?force:Bool = false) { dance(force); }
	public function playAnimation(?name:String = 'bump', ?force:Bool = false, ?ignoreOther:Bool = false, ?reversed:Bool = false)
	{
		dance(force == true);
	}
	public function dance(?force:Bool = false)
	{
		#if flxanimate
		if (_hasSpeakerAtlas && anim != null)
		{
			anim.play('bump', force == true);
			return;
		}
		#end
		if (animation != null && animation.exists('bump'))
			animation.play('bump', force == true);
		else if (animation != null && animation.exists('idle'))
			animation.play('idle', force == true);
	}
}

@:keep
class VSliceFlxAnimationUtil
{
	public static function addTextureAtlasAnimations(spr:Dynamic, anims:Array<Dynamic>)
	{
		if (spr == null || anims == null) return;
		#if flxanimate
		for (a in anims)
		{
			if (a == null) continue;
			var name:String = a.name != null ? Std.string(a.name) : null;
			var prefix:String = a.prefix != null ? Std.string(a.prefix) : name;
			if (name == null || prefix == null) continue;
			var fps:Int = a.frameRate != null ? Std.int(a.frameRate) : 24;
			var looped = a.looped == true;
			var indices:Array<Int> = null;
			if (a.frameIndices != null && Std.isOfType(a.frameIndices, Array))
				indices = [for (idx in (cast a.frameIndices : Array<Dynamic>)) Std.int(idx)];
			if (Std.isOfType(spr, VSliceSprite))
				(cast spr : VSliceSprite).addAtlasAnimByPrefix(name, prefix, fps, looped, indices);
		}
		#end
	}

	public static function addAtlasAnimations(spr:Dynamic, anims:Array<Dynamic>)
	{
		if (spr == null || anims == null) return;
		for (a in anims)
		{
			if (a == null) continue;
			var name:String = a.name != null ? Std.string(a.name) : null;
			var prefix:String = a.prefix != null ? Std.string(a.prefix) : name;
			if (name == null || prefix == null) continue;
			var fps:Int = a.frameRate != null ? Std.int(a.frameRate) : 24;
			var looped = a.looped == true;
			var indices:Array<Int> = null;
			if (a.frameIndices != null && Std.isOfType(a.frameIndices, Array))
				indices = [for (idx in (cast a.frameIndices : Array<Dynamic>)) Std.int(idx)];
			try
			{
				if (indices != null && indices.length > 0 && spr.animation != null && spr.animation.addByIndices != null)
					spr.animation.addByIndices(name, prefix, indices, '', fps, looped);
				else if (spr.animation != null && spr.animation.addByPrefix != null)
					spr.animation.addByPrefix(name, prefix, fps, looped);
			}
			catch (_:Dynamic) {}
		}
	}
}

@:keep
class VSlicePaths
{
	public static function sound(key:String, ?library:String):openfl.media.Sound
	{
		if (key != null)
		{
			var clean:String = VSliceModCompat.stripLibraryPrefix(key).replace('\\', '/');
			while (clean.startsWith('/')) clean = clean.substr(1);
			var s = VSliceFunkinSound.resolveSoundAsset('sounds/' + clean);
			if (s != null) return s;
			if (clean.startsWith('gameplay/') || clean.startsWith('ui/'))
			{
				s = VSliceFunkinSound.resolveSoundAsset(clean);
				if (s != null) return s;
			}
			if (clean != null && StringTools.endsWith(clean, '-null'))
			{
				var fixed = clean.substr(0, clean.length - 5) + '-1';
				s = VSliceFunkinSound.resolveSoundAsset('sounds/' + fixed);
				if (s != null) return s;
			}
		}
		return Paths.returnSound('sounds/' + key, null, false, false);
	}

	public static function soundRandom(key:String, min:Int, max:Int, ?library:String):openfl.media.Sound
	{
		return sound(key + flixel.FlxG.random.int(min, max), library);
	}

	public static function music(key:String, ?library:String):openfl.media.Sound
	{
		if (key != null)
		{
			var clean:String = VSliceModCompat.stripLibraryPrefix(key);
			var s = VSliceFunkinSound.resolveSoundAsset('music/' + clean);
			if (s != null) return s;
		}
		return Paths.returnSound('music/' + key, null, false, false);
	}

	public static function inst(song:String, ?library:String, ?diff:String):openfl.media.Sound
	{
		if (song != null && song.length > 0)
		{
			var s = VSliceModCompat.resolveAudio(song, true, null, diff);
			if (s != null) return s;
		}
		return Paths.inst(song);
	}

	public static function animateAtlas(key:String, ?library:String):String
	{
		return 'images/' + VSliceModCompat.stripLibraryPrefix(key != null ? key : '');
	}

	public static function image(key:String, ?library:String, ?allowGPU:Bool = true):Dynamic
	{
		var clean:String = VSliceModCompat.stripLibraryPrefix(key != null ? key : '');
		var g = Paths.image(clean, null, allowGPU == true);
		if (g != null) return g;
		if (library != null && library.length > 0 && library != 'shared' && library != 'preload')
		{
			g = Paths.image(clean, library, allowGPU == true);
			if (g != null) return g;
		}
		if (clean.startsWith('characters/abot/'))
		{
			var sub = 'abot/' + clean.substr('characters/abot/'.length);
			g = Paths.image(sub, null, allowGPU == true);
			if (g != null) return g;
			g = Paths.image(sub, 'weekend1', allowGPU == true);
			if (g != null) return g;
		}
		for (lib in ['weekend1', 'shared', 'week1', 'week2', 'week3', 'week4', 'week5', 'week6', 'week7'])
		{
			g = Paths.image(clean, lib, allowGPU == true);
			if (g != null) return g;
		}
		return null;
	}

	public static function file(key:String, ?library:String):String
	{
		if (key == null || key.length == 0) return '';
		var clean = VSliceModCompat.stripLibraryPrefix(key).replace('\\', '/');
		#if (MODS_ALLOWED && sys)
		var modHit:String = VSliceModCompat.findInActiveMods(clean);
		if (modHit != null) return modHit;
		#end
		return Paths.getPath(clean, TEXT, library);
	}

	public static function videos(key:String, ?library:String):String
		return Paths.video(VSliceModCompat.stripLibraryPrefix(key != null ? key : ''));

	public static function video(key:String, ?library:String):String
		return Paths.video(VSliceModCompat.stripLibraryPrefix(key != null ? key : ''));

	public static function font(key:String):String return Paths.font(key);
	public static function frag(key:String, ?library:String):String
	{
		if (key == null || key.length == 0) return '';
		var clean = VSliceModCompat.stripLibraryPrefix(key).replace('\\', '/');
		while (clean.startsWith('/')) clean = clean.substr(1);
		if (!clean.endsWith('.frag')) clean += '.frag';
		var rel:String = clean.startsWith('shaders/') ? clean : ('shaders/' + clean);
		#if (MODS_ALLOWED && sys)
		var modHit:String = VSliceModCompat.findInActiveMods(rel);
		if (modHit != null) return modHit;
		if (clean.startsWith('gameplay/') || clean.startsWith('ui/'))
		{
			modHit = VSliceModCompat.findInActiveMods(clean);
			if (modHit != null) return modHit;
		}
		#end
		return Paths.getPath(rel, TEXT, library);
	}
	public static function vert(key:String, ?library:String):String
	{
		if (key == null || key.length == 0) return '';
		var clean = VSliceModCompat.stripLibraryPrefix(key).replace('\\', '/');
		if (!clean.endsWith('.vert')) clean += '.vert';
		var rel:String = clean.startsWith('shaders/') ? clean : ('shaders/' + clean);
		#if (MODS_ALLOWED && sys)
		var modHit:String = VSliceModCompat.findInActiveMods(rel);
		if (modHit != null) return modHit;
		#end
		return Paths.getPath(rel, TEXT, library);
	}
	public static function xml(key:String, ?folder:String):String
	{
		if (key != null)
		{
			var clean = VSliceModCompat.stripLibraryPrefix(key).replace('\\', '/');
			while (clean.startsWith('/')) clean = clean.substr(1);
			if (clean.startsWith('gameplay/') || clean.startsWith('ui/'))
			{
				if (!clean.endsWith('.xml')) clean += '.xml';
				#if (MODS_ALLOWED && sys)
				var hit:String = VSliceModCompat.findInActiveMods(clean);
				if (hit != null) return hit;
				#end
			}
		}
		return Paths.xml(key, folder);
	}
	public static function txt(key:String, ?folder:String):String return Paths.txt(key, folder);
	public static function json(key:String, ?folder:String):String
	{
		if (key != null)
		{
			var clean = VSliceModCompat.stripLibraryPrefix(key).replace('\\', '/');
			while (clean.startsWith('/')) clean = clean.substr(1);
			if (clean.startsWith('gameplay/') || clean.startsWith('ui/'))
			{
				if (!clean.endsWith('.json')) clean += '.json';
				#if (MODS_ALLOWED && sys)
				var hit:String = VSliceModCompat.findInActiveMods(clean);
				if (hit != null) return hit;
				#end
			}
		}
		return Paths.json(key, folder);
	}
	public static function srt(key:String, ?library:String, ?dir:String):String
	{
		var k:String = (key != null) ? key.trim().replace('\\', '/') : '';
		if (k.endsWith('.srt')) k = k.substr(0, k.length - 4);
		var d:String = (dir != null && dir.trim().length > 0) ? dir.trim().replace('\\', '/') : 'data/';
		if (!d.endsWith('/')) d += '/';
		var rel:String = k.startsWith('data/') ? (k + '.srt') : (d + k + '.srt');
		#if (MODS_ALLOWED && sys)
		var modPath:String = VSliceModCompat.findInActiveMods(rel);
		if (modPath != null) return modPath;
		if (!rel.startsWith('data/'))
		{
			modPath = VSliceModCompat.findInActiveMods('data/' + rel);
			if (modPath != null) return modPath;
		}
		#end
		return Paths.getSharedPath(rel);
	}
	public static function getSparrowAtlas(key:String, ?folder:String, ?allowGPU:Bool = true):Dynamic
	{
		var clean:String = VSliceModCompat.stripLibraryPrefix(key);
		var atlas = Paths.getSparrowAtlas(clean, folder, allowGPU == true);
		if (atlas == null && clean != null && clean.length > 0 && !clean.startsWith('vslice/'))
			atlas = Paths.getSparrowAtlas('vslice/' + clean, folder, allowGPU == true);
		return atlas;
	}
	public static function getPackerAtlas(key:String, ?folder:String, ?allowGPU:Bool = true):Dynamic
		return Paths.getPackerAtlas(VSliceModCompat.stripLibraryPrefix(key), folder, allowGPU == true);
	public static function fileExists(key:String, ?type:Dynamic, ?ignoreMods:Bool = false, ?parentFolder:String):Bool
		return Paths.fileExists(key, type != null ? type : openfl.utils.AssetType.TEXT, ignoreMods == true, parentFolder);
	public static function getTextFromFile(key:String, ?ignoreMods:Bool = false):String
		return Paths.getTextFromFile(key, ignoreMods == true);
}

@:keep
class VSliceFlxPoint
{
	public static function get(?x:Float = 0, ?y:Float = 0):flixel.math.FlxPoint
		return flixel.math.FlxPoint.get(x, y);

	public static function weak(?x:Float = 0, ?y:Float = 0):flixel.math.FlxPoint
		return flixel.math.FlxPoint.weak(x, y);
}

@:keep
@:access(flixel.tweens.FlxTween)
class VSliceFlxTweenUtil
{
	static var _groupAlphaTweens:haxe.ds.ObjectMap<flixel.FlxBasic, flixel.tweens.FlxTween> = new haxe.ds.ObjectMap();
	static var _groupPropTweens:haxe.ds.ObjectMap<flixel.FlxBasic, Array<flixel.tweens.FlxTween>> = new haxe.ds.ObjectMap();
	static var _proxyTweens:haxe.ds.ObjectMap<Dynamic, Array<{proxy:Dynamic, tw:flixel.tweens.FlxTween, fields:Array<String>}>> = new haxe.ds.ObjectMap();

	public static function clearAll()
	{
		_groupAlphaTweens.clear();
		_groupPropTweens.clear();
		_proxyTweens.clear();
	}

	public static function registerProxyTween(obj:Dynamic, proxy:Dynamic, tw:flixel.tweens.FlxTween, fields:Array<String>)
	{
		if (obj == null || proxy == null || tw == null) return;
		var list = _proxyTweens.get(obj);
		if (list == null)
		{
			list = [];
			_proxyTweens.set(obj, list);
		}
		else
		{
			var i = list.length;
			while (i-- > 0)
			{
				if (list[i] == null || list[i].tw == null || list[i].tw.finished)
					list.splice(i, 1);
			}
		}
		list.push({proxy: proxy, tw: tw, fields: (fields != null) ? fields.copy() : []});
	}

	static function entryMatchesFields(entry:{proxy:Dynamic, tw:flixel.tweens.FlxTween, fields:Array<String>}, ?fieldPaths:Array<String>):Bool
	{
		if (entry == null || entry.tw == null || entry.tw.finished) return false;
		if (fieldPaths == null || fieldPaths.length == 0) return true;
		for (fp in fieldPaths)
		{
			if (entry.fields.indexOf(fp) != -1) return true;
		}
		return false;
	}

	public static function cancelProxyTweens(obj:Dynamic, ?fieldPaths:Array<String>)
	{
		if (obj == null) return;
		var list = _proxyTweens.get(obj);
		if (list == null) return;
		var i = list.length;
		while (i-- > 0)
		{
			var entry = list[i];
			if (entry == null || entry.tw == null || entry.tw.finished)
			{
				list.splice(i, 1);
				continue;
			}
			if (entryMatchesFields(entry, fieldPaths))
			{
				flixel.tweens.FlxTween.cancelTweensOf(entry.proxy, fieldPaths);
				if (entry.tw.finished) list.splice(i, 1);
			}
		}
		if (list.length == 0) _proxyTweens.remove(obj);
	}

	public static function completeTweensOf(obj:Dynamic, ?fieldPaths:Array<String>)
	{
		if (obj == null) return;
		var list = _proxyTweens.get(obj);
		if (list != null)
		{
			for (entry in list.copy())
			{
				if (entryMatchesFields(entry, fieldPaths))
					flixel.tweens.FlxTween.completeTweensOf(entry.proxy, fieldPaths);
			}
			var i = list.length;
			while (i-- > 0)
			{
				if (list[i] == null || list[i].tw == null || list[i].tw.finished)
					list.splice(i, 1);
			}
			if (list.length == 0) _proxyTweens.remove(obj);
		}
		flixel.tweens.FlxTween.completeTweensOf(obj, fieldPaths);
	}

	public static function registerGroupAlphaTween(grp:flixel.group.FlxGroup.FlxTypedGroup<Dynamic>, tw:flixel.tweens.FlxTween)
	{
		if (grp == null || tw == null) return;
		_groupAlphaTweens.set(grp, tw);
		registerGroupPropTween(grp, tw);
	}

	public static function registerGroupPropTween(grp:flixel.group.FlxGroup.FlxTypedGroup<Dynamic>, tw:flixel.tweens.FlxTween)
	{
		if (grp == null || tw == null) return;
		var list = _groupPropTweens.get(grp);
		if (list == null)
		{
			list = [];
			_groupPropTweens.set(grp, list);
		}
		if (!list.contains(tw)) list.push(tw);
	}

	public static function cancelGroupAlphaTweens(grp:flixel.group.FlxGroup.FlxTypedGroup<Dynamic>, ?fieldPaths:Array<String>)
	{
		if (grp == null) return;
		var paths:Array<String> = (fieldPaths != null) ? fieldPaths : ['alpha'];
		if (paths.indexOf('alpha') != -1)
		{
			var prevTw = _groupAlphaTweens.get(grp);
			if (prevTw != null)
			{
				prevTw.cancel();
				_groupAlphaTweens.remove(grp);
			}
		}
		for (m in grp.members)
		{
			if (m != null)
				flixel.tweens.FlxTween.cancelTweensOf(m, paths);
		}
		flixel.tweens.FlxTween.cancelTweensOf(grp, paths);
	}

	static function matchesTween(t:flixel.tweens.FlxTween, obj:Dynamic, ?fieldPaths:Array<String>):Bool
	{
		if (t == null || obj == null) return false;
		if (fieldPaths == null || fieldPaths.length == 0)
			return t.isTweenOf(obj);
		for (fp in fieldPaths)
		{
			if (t.isTweenOf(obj, fp))
				return true;
		}
		return false;
	}

	static function setTweensActive(obj:Dynamic, active:Bool, ?fieldPaths:Array<String>)
	{
		if (obj == null) return;
		var targets:Array<Dynamic> = [obj];
		if (Std.isOfType(obj, flixel.group.FlxGroup.FlxTypedGroup))
		{
			var grp:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast obj;
			if (fieldPaths == null || fieldPaths.length == 0 || fieldPaths.indexOf('alpha') != -1)
			{
				var proxyTw = _groupAlphaTweens.get(grp);
				if (proxyTw != null && !proxyTw.finished) proxyTw.active = active;
			}
			for (m in grp.members)
			{
				if (m != null) targets.push(m);
			}
		}
		var pList = _proxyTweens.get(obj);
		if (pList != null)
		{
			for (entry in pList)
			{
				if (entryMatchesFields(entry, fieldPaths))
					entry.tw.active = active;
			}
		}
		flixel.tweens.FlxTween.globalManager.forEach(function(t:flixel.tweens.FlxTween)
		{
			for (target in targets)
			{
				if (matchesTween(t, target, fieldPaths))
				{
					t.active = active;
					break;
				}
			}
		});
	}

	public static function pauseTweensOf(obj:Dynamic, ?fieldPaths:Array<String>)
	{
		setTweensActive(obj, false, fieldPaths);
	}

	public static function resumeTweensOf(obj:Dynamic, ?fieldPaths:Array<String>)
	{
		setTweensActive(obj, true, fieldPaths);
	}

	public static function cancelTweensOf(obj:Dynamic, ?fieldPaths:Array<String>)
	{
		if (obj == null) return;
		if (Std.isOfType(obj, flixel.group.FlxGroup.FlxTypedGroup))
		{
			var grp:flixel.group.FlxGroup.FlxTypedGroup<Dynamic> = cast obj;
			if (fieldPaths == null || fieldPaths.indexOf('alpha') != -1)
			{
				var proxyTw = _groupAlphaTweens.get(grp);
				if (proxyTw != null)
				{
					proxyTw.cancel();
					_groupAlphaTweens.remove(grp);
				}
			}
			var propList = _groupPropTweens.get(grp);
			if (propList != null)
			{
				for (ptw in propList.copy())
				{
					if (ptw != null) ptw.cancel();
				}
				_groupPropTweens.remove(grp);
			}
			for (m in grp.members)
			{
				if (m != null)
					flixel.tweens.FlxTween.cancelTweensOf(m, fieldPaths);
			}
		}
		cancelProxyTweens(obj, fieldPaths);
		flixel.tweens.FlxTween.cancelTweensOf(obj, fieldPaths);
	}
}

@:keep
class VSliceFunkinTween
{
	public static function createTween(object:Dynamic, values:Dynamic, ?options:Dynamic):flixel.tweens.FlxTween
	{
		if (object == null || values == null) return null;
		var lenMs:Float = 1000.0;
		var easeFn:Dynamic = null;
		var onComp:Dynamic = null;
		var onStartFn:Dynamic = null;
		var startDelay:Float = 0.0;
		var tweenType:flixel.tweens.FlxTween.FlxTweenType = flixel.tweens.FlxTween.ONESHOT;
		if (options != null)
		{
			if (Reflect.hasField(options, 'lengthMs') && Reflect.field(options, 'lengthMs') != null)
			{
				var parsedLen:Float = Std.parseFloat(Std.string(Reflect.field(options, 'lengthMs')));
				if (!Math.isNaN(parsedLen)) lenMs = parsedLen;
			}
			else if (Reflect.hasField(options, 'duration') && Reflect.field(options, 'duration') != null)
			{
				var parsedDur:Float = Std.parseFloat(Std.string(Reflect.field(options, 'duration')));
				if (!Math.isNaN(parsedDur)) lenMs = parsedDur * 1000.0;
			}
			if (Reflect.hasField(options, 'ease')) easeFn = Reflect.field(options, 'ease');
			if (Reflect.hasField(options, 'onComplete')) onComp = Reflect.field(options, 'onComplete');
			if (Reflect.hasField(options, 'onStart')) onStartFn = Reflect.field(options, 'onStart');
			if (Reflect.hasField(options, 'startDelay') && Reflect.field(options, 'startDelay') != null)
			{
				var parsedDelay:Float = Std.parseFloat(Std.string(Reflect.field(options, 'startDelay')));
				if (!Math.isNaN(parsedDelay) && parsedDelay > 0) startDelay = parsedDelay;
			}
			if (Reflect.hasField(options, 'type') && Reflect.field(options, 'type') != null)
				tweenType = Reflect.field(options, 'type');
		}
		var _psRate:Float = (states.PlayState.instance != null && !states.PlayState.instance.isOnlineMatch() && states.PlayState.instance.playbackRate > 0.01)
			? states.PlayState.instance.playbackRate
			: 1.0;
		var durSec:Float = Math.max(0.001, (lenMs / 1000.0) / _psRate);
		var flxOpts:flixel.tweens.FlxTween.TweenOptions = {
			type: tweenType,
			startDelay: startDelay / _psRate
		};
		if (easeFn != null) flxOpts.ease = cast easeFn;
		if (onComp != null) flxOpts.onComplete = cast onComp;
		if (onStartFn != null) flxOpts.onStart = cast onStartFn;
		var tweenVals:Dynamic = values;
		if (Std.isOfType(object, flixel.FlxCamera) && tweenVals != null && Reflect.hasField(tweenVals, 'scrollAngle'))
		{
			var remapped:Dynamic = {};
			for (k in Reflect.fields(tweenVals))
				Reflect.setField(remapped, (k == 'scrollAngle') ? 'angle' : k, Reflect.field(tweenVals, k));
			tweenVals = remapped;
		}
		if (Std.isOfType(object, flixel.addons.display.FlxRuntimeShader))
			return createShaderTween(object, tweenVals, durSec, flxOpts);
		return flixel.tweens.FlxTween.tween(object, tweenVals, durSec, flxOpts);
	}

	static function readShaderTweenValue(sh:flixel.addons.display.FlxRuntimeShader, field:String):Float
	{
		if (sh == null || field == null) return 0.0;
		#if HSCRIPT_ALLOWED
		if (Std.isOfType(sh, shaders.ErrorHandledShader.CompatRuntimeShader))
		{
			var csh:shaders.ErrorHandledShader.CompatRuntimeShader = cast sh;
			if (Std.isOfType(csh.vsliceScript, psychlua.HScript))
			{
				var hs:psychlua.HScript = cast csh.vsliceScript;
				var getterName = 'get_' + field;
				if (hs.exists(getterName))
				{
					try
					{
						var gFn:Dynamic = hs.get(getterName);
						if (Reflect.isFunction(gFn))
						{
							var gv:Dynamic = Reflect.callMethod(null, gFn, []);
							if (gv != null && (Std.isOfType(gv, Float) || Std.isOfType(gv, Int)))
							{
								var gf:Float = gv * 1.0;
								if (!Math.isNaN(gf)) return gf;
							}
						}
					}
					catch (_:Dynamic) {}
				}
			}
		}
		var uMap = psychlua.HScript.CustomInterp.shaderUniformMap.get(sh);
		if (uMap != null && uMap.exists(field))
		{
			var mv:Dynamic = uMap.get(field);
			if (mv != null && (Std.isOfType(mv, Float) || Std.isOfType(mv, Int)))
			{
				var mf:Float = mv * 1.0;
				if (!Math.isNaN(mf)) return mf;
			}
		}
		#end
		try
		{
			var rv:Null<Float> = sh.getFloat(field);
			if (rv != null && !Math.isNaN(rv)) return rv;
		}
		catch (_:Dynamic) {}
		return 0.0;
	}

	static function writeShaderTweenValue(sh:flixel.addons.display.FlxRuntimeShader, field:String, val:Float):Void
	{
		if (sh == null || field == null || Math.isNaN(val)) return;
		#if HSCRIPT_ALLOWED
		var uMap = psychlua.HScript.CustomInterp.shaderUniformMap.get(sh);
		if (uMap == null)
		{
			uMap = new Map<String, Dynamic>();
			psychlua.HScript.CustomInterp.shaderUniformMap.set(sh, uMap);
		}
		uMap.set(field, val);
		if (Std.isOfType(sh, shaders.ErrorHandledShader.CompatRuntimeShader))
		{
			var csh:shaders.ErrorHandledShader.CompatRuntimeShader = cast sh;
			if (Std.isOfType(csh.vsliceScript, psychlua.HScript))
			{
				var hs:psychlua.HScript = cast csh.vsliceScript;
				var setterName = 'set_' + field;
				if (hs.exists(setterName))
				{
					try
					{
						var sFn:Dynamic = hs.get(setterName);
						if (Reflect.isFunction(sFn))
						{
							Reflect.callMethod(null, sFn, [val]);
							return;
						}
					}
					catch (_:Dynamic) {}
				}
			}
		}
		#end
		try { sh.setFloat(field, val); } catch (_:Dynamic) {}
	}

	public static function createShaderTween(object:Dynamic, values:Dynamic, durSec:Float, ?options:Dynamic):flixel.tweens.FlxTween
	{
		if (object == null || values == null || !Std.isOfType(object, flixel.addons.display.FlxRuntimeShader)) return null;
		var sh:flixel.addons.display.FlxRuntimeShader = cast object;
		var fields:Array<String> = [];
		var startVals:Array<Float> = [];
		var endVals:Array<Float> = [];
		var proxy:Dynamic = {};
		var targetVals:Dynamic = {};
		for (k in Reflect.fields(values))
		{
			var raw:Dynamic = Reflect.field(values, k);
			if (raw == null || !(Std.isOfType(raw, Float) || Std.isOfType(raw, Int))) continue;
			var ev:Float = raw * 1.0;
			if (Math.isNaN(ev)) continue;
			var sv:Float = readShaderTweenValue(sh, k);
			fields.push(k);
			startVals.push(sv);
			endVals.push(ev);
			Reflect.setField(proxy, k, sv);
			Reflect.setField(targetVals, k, ev);
		}
		if (fields.length == 0) return null;

		var sd:Float = 0.0;
		var userOnStart:Dynamic = null;
		var userOnUpdate:Dynamic = null;
		var userOnComplete:Dynamic = null;
		var optsCopy:Dynamic = {};
		if (options != null && Reflect.isObject(options))
		{
			for (k in Reflect.fields(options))
				Reflect.setField(optsCopy, k, Reflect.field(options, k));
			var sdRaw:Dynamic = Reflect.field(options, 'startDelay');
			if (sdRaw != null)
			{
				var parsedSd:Float = Std.parseFloat(Std.string(sdRaw));
				if (!Math.isNaN(parsedSd) && parsedSd > 0) sd = parsedSd;
			}
			userOnStart = Reflect.field(options, 'onStart');
			userOnUpdate = Reflect.field(options, 'onUpdate');
			userOnComplete = Reflect.field(options, 'onComplete');
		}
		if (sd <= 0)
			VSliceFlxTweenUtil.cancelProxyTweens(object, fields);

		Reflect.setField(optsCopy, 'onStart', function(tw:flixel.tweens.FlxTween)
		{
			for (i in 0...fields.length)
				startVals[i] = readShaderTweenValue(sh, fields[i]);
			if (userOnStart != null && Reflect.isFunction(userOnStart))
				try { Reflect.callMethod(null, userOnStart, [tw]); } catch (_:Dynamic) {}
		});
		Reflect.setField(optsCopy, 'onUpdate', function(tw:flixel.tweens.FlxTween)
		{
			var s:Float = (tw != null) ? tw.scale : 0.0;
			for (i in 0...fields.length)
				writeShaderTweenValue(sh, fields[i], startVals[i] + (endVals[i] - startVals[i]) * s);
			if (userOnUpdate != null && Reflect.isFunction(userOnUpdate))
				try { Reflect.callMethod(null, userOnUpdate, [tw]); } catch (_:Dynamic) {}
		});
		Reflect.setField(optsCopy, 'onComplete', function(tw:flixel.tweens.FlxTween)
		{
			for (i in 0...fields.length)
				writeShaderTweenValue(sh, fields[i], endVals[i]);
			if (userOnComplete != null && Reflect.isFunction(userOnComplete))
				try { Reflect.callMethod(null, userOnComplete, [tw]); } catch (_:Dynamic) {}
		});
		var tw = flixel.tweens.FlxTween.tween(proxy, targetVals, Math.max(0.001, durSec), cast optsCopy);
		VSliceFlxTweenUtil.registerProxyTween(object, proxy, tw, fields);
		return tw;
	}
}

@:keep
class VSliceScoring
{
	public static var PBOT1_SICK_THRESHOLD:Float = 45.0;
	public static var PBOT1_GOOD_THRESHOLD:Float = 90.0;
	public static var PBOT1_BAD_THRESHOLD:Float = 135.0;
	public static var PBOT1_SHIT_THRESHOLD:Float = 160.0;
	public static var PBOT1_MISS_THRESHOLD:Float = 160.0;
	public static var PBOT1_MAX_SCORE:Int = 500;
	public static var PBOT1_MIN_SCORE:Int = 9;
	public static var PBOT1_MISS_SCORE:Int = -100;

	public static function judgeNote(msTiming:Float, ?scoringSystem:Dynamic):String
	{
		var absMs = Math.abs(msTiming);
		if (absMs <= PBOT1_SICK_THRESHOLD) return 'sick';
		if (absMs <= PBOT1_GOOD_THRESHOLD) return 'good';
		if (absMs <= PBOT1_BAD_THRESHOLD) return 'bad';
		if (absMs <= PBOT1_SHIT_THRESHOLD) return 'shit';
		return 'miss';
	}

	public static function scoreNote(msTiming:Float, ?scoringSystem:Dynamic):Int
	{
		var absMs = Math.abs(msTiming);
		if (absMs > PBOT1_MISS_THRESHOLD) return PBOT1_MISS_SCORE;
		if (absMs <= 5.0) return PBOT1_MAX_SCORE;
		var factor = 1.0 - (1.0 / (1.0 + Math.exp(-0.08 * (absMs - 54.99))));
		return Std.int(Math.round(PBOT1_MAX_SCORE * factor + PBOT1_MIN_SCORE));
	}
	public static function getMissScore(?scoringSystem:Dynamic):Int return PBOT1_MISS_SCORE;
}

@:keep
class VSliceFullScreenScaleMode
{
	public static var cutoutSize:flixel.math.FlxPoint = flixel.math.FlxPoint.get(0, 0);
	public static var notchPosition:flixel.math.FlxPoint = flixel.math.FlxPoint.get(0, 0);
	public static var notchSize:flixel.math.FlxPoint = flixel.math.FlxPoint.get(0, 0);
	public static var logicalSize:flixel.math.FlxPoint = flixel.math.FlxPoint.get(1280, 720);
	public static var maxAspectRatio:flixel.math.FlxPoint = flixel.math.FlxPoint.get(20, 9);
	public static var gameRatio:Float = 16.0 / 9.0;
	public static var gameCutoutSize:flixel.math.FlxPoint = flixel.math.FlxPoint.get(0, 0);
	public static var gameNotchPosition:flixel.math.FlxPoint = flixel.math.FlxPoint.get(0, 0);
	public static var gameNotchSize:flixel.math.FlxPoint = flixel.math.FlxPoint.get(0, 0);
	public static var screenRatio:Float = 16.0 / 9.0;
	public static var wideScale:flixel.math.FlxPoint = flixel.math.FlxPoint.get(1, 1);
	public static var fixedScale:flixel.math.FlxPoint = flixel.math.FlxPoint.get(1, 1);
	public static var enabled:Bool = true;
	public static var hasFakeCutouts:Bool = false;

	public static function addCutouts(?tweenDuration:Float = 0.0, ?ease:Dynamic) {}
	public static function removeCutouts(?tweenDuration:Float = 0.0, ?ease:Dynamic) {}
}

@:keep
class VSliceFlxSpriteElement
{
	public var sprite:Dynamic;
	public var matrix:Dynamic;
	public var visible:Bool = true;

	public function new(?sprite:Dynamic, ?matrix:Dynamic, ?params:Dynamic)
	{
		this.sprite = sprite;
		this.matrix = matrix;
	}

	public function destroy()
	{
		sprite = null;
	}

	@:access(flxanimate.animate.FlxAnim)
	@:access(flxanimate.animate.FlxTimeline)
	@:access(flxanimate.animate.FlxLayer)
	@:access(flxanimate.animate.FlxKeyFrame)
	public static function getFramesWithKeyword(char:objects.Character, ?kw:String):Array<Dynamic>
	{
		if (char == null || kw == null || kw.length == 0) return [];
		var needle = kw.toLowerCase();
		var found = false;
		var relTx = 0.0;
		var relTy = 0.0;
		var relScaleX = 1.0;
		var relScaleY = 1.0;
		var hasRel = false;
		#if flxanimate
		var hiddenElems:Array<flxanimate.animate.FlxElement> = [];
		var hiddenLayers:Array<flxanimate.animate.FlxLayer> = [];
		var nestedElems:Array<flxanimate.animate.FlxElement> = [];
		var rootElems:Array<flxanimate.animate.FlxElement> = [];
		#end

		try
		{
			#if flxanimate
			if (char.atlas != null && char.atlas.anim != null)
			{
				var dict = char.atlas.anim.symbolDictionary;
				if (dict != null)
				{
					for (symName in dict.keys())
					{
						if (symName != null && symName.toLowerCase().indexOf(needle) >= 0)
						{
							found = true;
							var sym = dict.get(symName);
							if (sym != null && sym.timeline != null)
							{
								for (layer in sym.timeline.getList())
								{
									if (layer == null) continue;
									hiddenLayers.push(layer);
									if (layer._keyframes != null)
									{
										for (kf in layer._keyframes)
										{
											if (kf == null || kf._elements == null) continue;
											for (el in kf._elements)
												if (el != null) hiddenElems.push(el);
										}
									}
								}
							}
						}
					}
				}
				var rootSymSet:haxe.ds.ObjectMap<flxanimate.animate.FlxSymbol, Bool> = new haxe.ds.ObjectMap();
				if (char.atlas.anim.stageInstance != null && char.atlas.anim.stageInstance.symbol != null && dict != null)
				{
					var stageSym = dict.get(char.atlas.anim.stageInstance.symbol.name);
					if (stageSym != null) rootSymSet.set(stageSym, true);
				}
				if (char.atlas.anim.curSymbol != null)
					rootSymSet.set(char.atlas.anim.curSymbol, true);

				if (dict != null)
				{
					for (symName in dict.keys())
					{
						var sym = dict.get(symName);
						if (sym == null || sym.timeline == null) continue;
						var isRootSym:Bool = rootSymSet.exists(sym);
						for (layer in sym.timeline.getList())
						{
							if (layer == null || layer._keyframes == null) continue;
							for (kf in layer._keyframes)
							{
								if (kf == null || kf._elements == null) continue;
								for (elem in kf._elements)
								{
									if (elem != null && elem.symbol != null && elem.symbol.name != null && elem.symbol.name.toLowerCase().indexOf(needle) >= 0)
									{
										found = true;
										if (isRootSym)
										{
											hiddenElems.push(elem);
											rootElems.push(elem);
											if (!hasRel && elem.matrix != null)
											{
												relTx = elem.matrix.tx;
												relTy = elem.matrix.ty;
												if (elem.matrix.a != 0) relScaleX = elem.matrix.a;
												if (elem.matrix.d != 0) relScaleY = elem.matrix.d;
												hasRel = true;
											}
										}
										else
										{
											nestedElems.push(elem);
										}
									}
								}
							}
						}
					}
				}
			}
			#end
		}
		catch (_:Dynamic) {}

		if (!found) return [];

		var mounted = false;
		var proxyFrame:Dynamic = {
			elements: ([] : Array<Dynamic>),
			forEachElement: function(fn:Dynamic->Void):Void {},
			add: function(el:Dynamic):Void
			{
				if (mounted || el == null) return;
				var spr:flixel.FlxSprite = null;
				if (Std.isOfType(el, VSliceFlxSpriteElement))
				{
					var vEl:VSliceFlxSpriteElement = cast el;
					if (Std.isOfType(vEl.sprite, flixel.FlxSprite))
						spr = cast vEl.sprite;
				}
				else if (Std.isOfType(el, flixel.FlxSprite))
				{
					spr = cast el;
				}
				if (spr == null) return;
				mounted = true;

				try
				{
					#if flxanimate
					if (nestedElems.length > 0 && char.atlas != null && Std.isOfType(spr, VSliceSprite))
					{
						if (char.atlas.spriteElementDrawer == null)
						{
							char.atlas.spriteElementDrawer = function(owner:flxanimate.FlxAnimate, s:flixel.FlxSprite, mat:flixel.math.FlxMatrix, col:openfl.geom.ColorTransform, cams:Array<flixel.FlxCamera>, bl:openfl.display.BlendMode):Void
							{
								if (Std.isOfType(s, VSliceSprite))
									(cast s : VSliceSprite).drawAsAnimateElement(owner, mat, col, cams, bl);
							};
						}
						for (ne in nestedElems)
							char.atlas.attachSpriteElement(ne, spr);
						if (rootElems.length == 0)
							return;
					}
					for (l in hiddenLayers)
						if (l != null) l.visible = false;
					for (he in hiddenElems)
						if (he != null) he.visible = false;
					#end

					var ps = states.PlayState.instance;
					if (ps != null && ps.gfGroup != null && ps.gfGroup.members.indexOf(char) >= 0)
					{
						var idx:Int = ps.gfGroup.members.indexOf(char);
						ps.gfGroup.insert(idx, spr);
					}
					else if (ps != null)
					{
						ps.add(spr);
					}

					#if flxanimate
					if (char.vsliceMountedElements == null)
						char.vsliceMountedElements = [];
					char.vsliceMountedElements.push({
						spr: spr,
						relTx: relTx,
						relTy: relTy,
						relScaleX: relScaleX,
						relScaleY: relScaleY
					});
					char.syncVSliceMountedElements();
					#end
				}
				catch (_:Dynamic) {}
			}
		};
		return [proxyFrame];
	}
}

@:keep
class VSliceSequence
{
	static var _activeSequences:Array<VSliceSequence> = [];

	public static function cancelAll()
	{
		for (s in _activeSequences)
			if (s != null) s.running = false;
		_activeSequences = [];
	}

	public var running(default, set):Bool = true;
	public var completed:Bool = false;
	var _timers:Array<flixel.util.FlxTimer> = [];
	var _pendingCount:Int = 0;

	public function new(?items:Array<Dynamic>)
	{
		if (items == null || items.length == 0)
		{
			completed = true;
			running = false;
			return;
		}
		_activeSequences.push(this);
		for (item in items)
		{
			if (item == null) continue;
			var t:Float = item.time != null ? cast item.time : 0.0;
			var cb:Dynamic = item.callback;
			if (cb == null) continue;
			if (t <= 0.001)
			{
				try { Reflect.callMethod(null, cb, []); } catch (e:Dynamic) { trace('[VSliceSequence] callback error: ' + e); }
			}
			else
			{
				_pendingCount++;
				var tm = new flixel.util.FlxTimer().start(t, function(_)
				{
					if (!running || states.PlayState.instance == null) return;
					try { Reflect.callMethod(null, cb, []); } catch (e:Dynamic) { trace('[VSliceSequence] callback error: ' + e); }
					_pendingCount--;
					if (_pendingCount <= 0)
					{
						completed = true;
						running = false;
					}
				});
				_timers.push(tm);
			}
		}
		if (_pendingCount <= 0)
		{
			completed = true;
			running = false;
		}
	}

	function set_running(v:Bool):Bool
	{
		running = v;
		if (!v)
		{
			for (tm in _timers)
				if (tm != null) try { tm.cancel(); } catch (_:Dynamic) {}
			_timers = [];
		}
		return v;
	}

	public function destroy()
	{
		running = false;
	}
}

@:keep
class VSliceStd
{
	public static function isOfType(v:Dynamic, t:Dynamic):Bool
	{
		if (v == null || t == null) return false;
		if (t == VSliceHScriptedClass || t == VSliceBaseScript)
		{
			return Std.isOfType(v, psychlua.HScript)
				|| Std.isOfType(v, VSliceBaseScript)
				|| Std.isOfType(v, VSliceHScriptedClass)
				|| Std.isOfType(v, VSliceStageProxy);
		}
		return Std.isOfType(v, t);
	}
	public static function downcast<T:{}, S:T>(value:T, c:Class<S>):S
	{
		if (value == null || c == null) return null;
		if ((cast c : Dynamic) == VSliceHScriptedClass || (cast c : Dynamic) == VSliceBaseScript)
			return isOfType(value, c) ? cast value : null;
		return Std.downcast(value, c);
	}
	public static function string(s:Dynamic):String return Std.string(s);
	public static function int(x:Float):Int return Std.int(x);
	public static function random(x:Int):Int return Std.random(x);
	public static function parseFloat(x:String):Float return Std.parseFloat(x);
	public static function parseInt(x:String):Null<Int>
	{
		if (x == null) return null;
		var s = x.trim();
		if (s.toLowerCase().startsWith('0x'))
		{
			var hex:String = s.substr(2);
			if (hex.length == 0) return null;
			var acc = 0;
			for (i in 0...hex.length)
			{
				var c:Int = hex.charCodeAt(i);
				var d = -1;
				if (c >= 48 && c <= 57) d = c - 48;
				else if (c >= 65 && c <= 70) d = c - 55;
				else if (c >= 97 && c <= 102) d = c - 87;
				else break;
				acc = (acc << 4) | d;
			}
			return acc;
		}
		return Std.parseInt(x);
	}
}

@:keep
class VSliceSave
{
	public static var instance:VSliceSaveInstance = new VSliceSaveInstance();
}

@:keep
class VSliceSaveInstance
{
	public var modOptions:VSliceModOptionsStore = new VSliceModOptionsStore();
	public function new() {}
	public function getModOptions(modId:String):Dynamic
	{
		var key:String = (modId != null && modId.length > 0) ? modId : 'default';
		if (!modOptions.exists(key) && flixel.FlxG.save != null && flixel.FlxG.save.data != null)
		{
			var saved:Dynamic = Reflect.field(flixel.FlxG.save.data, '_vsliceModOptions');
			if (saved != null && Reflect.hasField(saved, key))
			{
				var entry:Dynamic = Reflect.field(saved, key);
				if (entry != null) modOptions.set(key, entry);
			}
		}
		var bag:Dynamic = modOptions.get(key);
		if (bag == null)
		{
			bag = {};
			modOptions.set(key, bag);
		}
		return bag;
	}
	public function setModOptions(modId:String, val:Dynamic)
	{
		var key:String = (modId != null && modId.length > 0) ? modId : 'default';
		modOptions.set(key, val);
		if (flixel.FlxG.save != null && flixel.FlxG.save.data != null)
		{
			var saved:Dynamic = Reflect.field(flixel.FlxG.save.data, '_vsliceModOptions');
			if (saved == null)
			{
				saved = {};
				Reflect.setField(flixel.FlxG.save.data, '_vsliceModOptions', saved);
			}
			Reflect.setField(saved, key, val);
		}
	}
	public function flush()
	{
		try { if (flixel.FlxG.save != null && flixel.FlxG.save.isBound) flixel.FlxG.save.flush(); } catch (_:Dynamic) {}
	}
}

@:keep
class VSliceABotAtlasSprite extends VSliceSprite
{
	public function new(x:Float = 0, y:Float = 0)
	{
		super(x, y);
		loadTextureAtlas('characters/abot/abotSystem', 'shared');
		_atlasAutoNormBounds = false;
		#if flxanimate
		if (_atlasChild != null && _atlasChild.anim != null && _atlasChild.anim.stageInstance != null && _atlasChild.anim.stageInstance.symbol != null)
		{
			_atlasChild.anim.stageInstance.symbol.loop = flxanimate.data.AnimationData.Loop.PlayOnce;
			if (_atlasChild.anim.length > 0)
				_atlasChild.anim.curFrame = _atlasChild.anim.length - 1;
		}
		#end
	}

	public function bop()
	{
		#if flxanimate
		if (_atlasChild != null && _atlasChild.anim != null)
		{
			var defSym:String = getDefaultSymbol();
			_atlasChild.playAnim(defSym != null ? defSym : '', true, false, 1);
		}
		#end
	}
}

@:keep
class VSliceABotVis extends flixel.group.FlxSpriteGroup
{
	static final VIZ_MAX:Int = 7;
	static final VIZ_POS_X:Array<Float> = [0, 59, 56, 66, 54, 52, 51];
	static final VIZ_POS_Y:Array<Float> = [0, -8, -3.5, -0.4, 0.5, 4.7, 7];

	public var snd:Dynamic = null;
	public var vizSprites:Array<flixel.FlxSprite> = [];
	#if funkin.vis
	var analyzer:funkin.vis.dsp.SpectralAnalyzer = null;
	var levels:Array<funkin.vis.dsp.SpectralAnalyzer.Bar> = null;
	var _boundAudioSource:Dynamic = null;
	#end

	public function new(?snd:Dynamic, ?visible:Bool = false)
	{
		super();
		this.snd = snd;
		var vizFrames = Paths.getSparrowAtlas('abot/aBotViz', 'weekend1');
		if (vizFrames == null) vizFrames = Paths.getSparrowAtlas('abot/aBotViz');
		if (vizFrames == null) vizFrames = Paths.getSparrowAtlas('characters/abot/aBotViz');
		if (vizFrames != null)
		{
			var vx:Float = 0;
			var vy:Float = 0;
			var antialias:Bool = ClientPrefs.data.antialiasing;
			for (i in 1...(VIZ_MAX + 1))
			{
				vx += VIZ_POS_X[i - 1];
				vy += VIZ_POS_Y[i - 1];
				var viz:flixel.FlxSprite = new flixel.FlxSprite(vx, vy);
				viz.frames = vizFrames;
				viz.animation.addByPrefix('VIZ', 'viz$i', 0);
				viz.animation.play('VIZ', true);
				if (viz.animation.curAnim != null) viz.animation.curAnim.finish();
				viz.antialiasing = antialias;
				viz.updateHitbox();
				viz.centerOffsets();
				vizSprites.push(viz);
				add(viz);
			}
		}
	}

	public function initAnalyzer()
	{
		#if funkin.vis
		analyzer = null;
		_boundAudioSource = null;
		try
		{
			@:privateAccess
			if (snd != null && snd._channel != null && snd._channel.__audioSource != null && snd._channel.__audioSource.buffer != null && snd._channel.__audioSource.buffer.data != null)
			{
				_boundAudioSource = snd._channel.__audioSource;
				analyzer = new funkin.vis.dsp.SpectralAnalyzer(_boundAudioSource, VIZ_MAX, 0.1, 40);
				#if !html5
				analyzer.fftN = 256;
				#end
			}
		}
		catch (_:Dynamic) { analyzer = null; _boundAudioSource = null; }
		#end
	}

	public function dumpSound()
	{
		#if funkin.vis
		analyzer = null;
		levels = null;
		#end
		for (viz in vizSprites)
		{
			if (viz != null && viz.animation != null && viz.animation.curAnim != null)
				viz.animation.curAnim.curFrame = 5;
		}
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		#if funkin.vis
		@:privateAccess
		var curSrc:Dynamic = (snd != null && snd._channel != null) ? snd._channel.__audioSource : null;
		if ((analyzer == null || curSrc != _boundAudioSource) && curSrc != null && alpha > 0.01)
			initAnalyzer();
		if (analyzer == null) return;
		try
		{
			levels = analyzer.getLevels(levels);
			if (levels == null) return;
			var count = Std.int(Math.min(vizSprites.length, levels.length));
			for (i in 0...count)
			{
				var animFrame = Math.round(levels[i].value * 5);
				animFrame = Std.int(Math.abs(flixel.math.FlxMath.bound(animFrame, 0, 5) - 5));
				if (vizSprites[i] != null && vizSprites[i].animation != null && vizSprites[i].animation.curAnim != null)
					vizSprites[i].animation.curAnim.curFrame = animFrame;
			}
		}
		catch (_:Dynamic) {}
		#end
	}
}

@:keep
class VSliceGaussianBlurShader extends flixel.system.FlxAssets.FlxShader
{
	public var amount(default, set):Float = 0.0;

	public function setAmount(val:Float)
	{
		amount = (!Math.isNaN(val)) ? val : 0.0;
	}
	function set_amount(val:Float):Float
	{
		amount = (!Math.isNaN(val)) ? val : 0.0;
		if (uBlurAmount != null) uBlurAmount.value = [amount];
		return amount;
	}

	@:glFragmentSource('
		#pragma header
		uniform float uBlurAmount;
		void main()
		{
			vec2 uv = openfl_TextureCoordv;
			if (uBlurAmount <= 0.001)
			{
				gl_FragColor = flixel_texture2D(bitmap, uv);
				return;
			}
			vec2 px = vec2(uBlurAmount / max(openfl_TextureSize.x, 1.0), 0.0);
			vec4 col = flixel_texture2D(bitmap, uv) * 0.4;
			col += flixel_texture2D(bitmap, uv - px) * 0.2;
			col += flixel_texture2D(bitmap, uv + px) * 0.2;
			col += flixel_texture2D(bitmap, uv - px * 2.0) * 0.1;
			col += flixel_texture2D(bitmap, uv + px * 2.0) * 0.1;
			gl_FragColor = col;
		}
	')
	public function new(?amount:Float = 0.0)
	{
		super();
		this.__initGL();
		this.amount = (amount != null && !Math.isNaN(amount)) ? amount : 0.0;
	}
}

@:keep
class VSliceSawBladeSprite extends VSliceSprite
{
	public function new(x:Float = 0, y:Float = 0)
	{
		super(x, y);
		loadTextureAtlas('saw_mechanic/saw_assets', 'shared');
		#if flxanimate
		var symDict = (_atlasChild != null && _atlasChild.anim != null) ? _atlasChild.anim.symbolDictionary : null;
		var defSym:String = getDefaultSymbol();
		if (symDict != null && symDict.exists('saw anim attack'))
			addAtlasAnimByPrefix('saw anim attack', 'saw anim attack', 24, false);
		else if (defSym != null && defSym.length > 0)
			addAtlasAnimByPrefix('saw anim attack', defSym, 24, false, [for (i in 19...39) i]);

		if (symDict != null && symDict.exists('saw anim alert'))
			addAtlasAnimByPrefix('saw anim alert', 'saw anim alert', 24, false);
		else if (defSym != null && defSym.length > 0)
			addAtlasAnimByPrefix('saw anim alert', defSym, 24, false, [for (i in 0...19) i]);
		#end
	}

	override public function draw()
	{
		// derive exact symbol Timeline._bounds dynamically from Animation.json
		#if flxanimate
		if (_atlasChild != null && _atlasCurAnim != null && _atlasCurAnim.length > 0)
		{
			if (_atlasSymbolBounds == null) _atlasSymbolBounds = new Map();
			var cached = _atlasSymbolBounds.get(_atlasCurAnim);
			if (cached == null)
			{
				var sb = flxanimate.PsychFlxAnimate.computeSymbolTimelineBoundsFor(_atlasChild, _atlasCurAnim, true);
				cached = {x: sb.x, y: sb.y, w: sb.width, h: sb.height};
				sb.put();
				_atlasSymbolBounds.set(_atlasCurAnim, cached);
			}
			_atlasNormX = -cached.x;
			_atlasNormY = -cached.y;
			if (cached.w > 0) _atlasActiveWidth = cached.w;
			if (cached.h > 0) _atlasActiveHeight = cached.h;
		}
		#end
		super.draw();
	}
}

@:keep
class VSliceTouchUtil
{
	public static var justPressed(get, never):Bool;
	public static var pressed(get, never):Bool;
	public static var justReleased(get, never):Bool;

	static function get_justPressed():Bool
	{
		#if FLX_TOUCH
		if (flixel.FlxG.touches != null && flixel.FlxG.touches.list != null)
		{
			for (t in flixel.FlxG.touches.list)
				if (t != null && t.justPressed) return true;
		}
		#end
		#if FLX_MOUSE
		if (flixel.FlxG.mouse != null && flixel.FlxG.mouse.justPressed)
			return true;
		#end
		return false;
	}

	static function get_pressed():Bool
	{
		#if FLX_TOUCH
		if (flixel.FlxG.touches != null && flixel.FlxG.touches.list != null)
		{
			for (t in flixel.FlxG.touches.list)
				if (t != null && t.pressed) return true;
		}
		#end
		#if FLX_MOUSE
		if (flixel.FlxG.mouse != null && flixel.FlxG.mouse.pressed)
			return true;
		#end
		return false;
	}

	static function get_justReleased():Bool
	{
		#if FLX_TOUCH
		if (flixel.FlxG.touches != null && flixel.FlxG.touches.list != null)
		{
			for (t in flixel.FlxG.touches.list)
				if (t != null && t.justReleased) return true;
		}
		#end
		#if FLX_MOUSE
		if (flixel.FlxG.mouse != null && flixel.FlxG.mouse.justReleased)
			return true;
		#end
		return false;
	}

	public static function pressAction():Bool
	{
		return justPressed;
	}

	public static function overlaps(obj:Dynamic, ?cam:flixel.FlxCamera):Bool
	{
		return overlapsComplex(obj, cam);
	}

	public static function overlapsComplex(obj:Dynamic, ?cam:flixel.FlxCamera):Bool
	{
		if (obj == null || !Std.isOfType(obj, flixel.FlxObject))
			return false;
		var target:flixel.FlxObject = cast obj;
		var useCam:flixel.FlxCamera = cam;
		if (useCam == null && target.cameras != null && target.cameras.length > 0)
			useCam = target.cameras[0];

		#if FLX_TOUCH
		if (flixel.FlxG.touches != null && flixel.FlxG.touches.list != null)
		{
			for (t in flixel.FlxG.touches.list)
			{
				if (t != null && (t.pressed || t.justPressed || t.justReleased) && t.overlaps(target, useCam))
					return true;
			}
		}
		#end
		#if FLX_MOUSE
		if (flixel.FlxG.mouse != null && flixel.FlxG.mouse.overlaps(target, useCam))
			return true;
		#end
		return false;
	}
}

@:keep
class VSliceModOptionsStore implements haxe.Constraints.IMap<String, Dynamic>
{
	var _bags:Map<String, Dynamic> = new Map();
	public function new() {}
	public function exists(key:String):Bool
	{
		if (key == null) return false;
		return _bags.exists(key);
	}
	public function remove(key:String):Bool
	{
		if (key == null) return false;
		return _bags.remove(key);
	}
	public function keys():Iterator<String> return _bags.keys();
	public function iterator():Iterator<Dynamic> return _bags.iterator();
	public function keyValueIterator():KeyValueIterator<String, Dynamic> return _bags.keyValueIterator();
	public function copy():haxe.Constraints.IMap<String, Dynamic>
	{
		var c = new VSliceModOptionsStore();
		for (k in _bags.keys()) c.set(k, _bags.get(k));
		return c;
	}
	public function toString():String return _bags.toString();
	public function clear():Void _bags.clear();
	public function set(key:String, val:Dynamic)
	{
		if (key == null) return;
		if (val == null && _bags.exists(key)) return;
		_bags.set(key, val);
		try
		{
			if (flixel.FlxG.save != null && flixel.FlxG.save.data != null)
			{
				var saved:Dynamic = Reflect.field(flixel.FlxG.save.data, '_vsliceModOptions');
				if (saved == null)
				{
					saved = {};
					Reflect.setField(flixel.FlxG.save.data, '_vsliceModOptions', saved);
				}
				Reflect.setField(saved, key, val);
			}
		}
		catch (_:Dynamic) {}
	}
	public function get(key:String):Dynamic
	{
		if (key == null) key = 'default';
		if (!_bags.exists(key))
		{
			try
			{
				if (flixel.FlxG.save != null && flixel.FlxG.save.data != null)
				{
					var saved:Dynamic = Reflect.field(flixel.FlxG.save.data, '_vsliceModOptions');
					if (saved != null && Reflect.hasField(saved, key))
					{
						var entry:Dynamic = Reflect.field(saved, key);
						if (entry != null)
						{
							_bags.set(key, entry);
							return entry;
						}
					}
				}
			}
			catch (_:Dynamic) {}
			var low = key.toLowerCase();
			if (StringTools.endsWith(low, 'lang') || StringTools.endsWith(low, 'language'))
			{
				var prefLang:String = (backend.ClientPrefs.data != null && backend.ClientPrefs.data.language != null)
					? backend.ClientPrefs.data.language.toLowerCase()
					: 'en-us';
				var val = StringTools.startsWith(prefLang, 'es') ? 'spanish' : 'english';
				_bags.set(key, val);
			}
			else if (low.indexOf('dodgekey') >= 0 || low.indexOf('keybind') >= 0)
			{
				_bags.set(key, [32, 0]);
			}
			else
			{
				return null;
			}
		}
		return _bags.get(key);
	}
}

@:keep
class VSlicePolymodErrorHandler
{
	public static function showAlert(title:String, message:String)
	{
		trace('[VSlice PolymodErrorHandler] $title: $message');
	}
}

@:keep
class VSlicePolymodHandler
{
	public static var MOD_FOLDER:String = 'mods';
	public static var loadedModDirs(get, never):Array<String>;

	static function isSafeModPath(p:String):Bool
	{
		if (p == null) return false;
		var norm = p.replace('\\', '/').trim();
		if (norm.length == 0 || norm.indexOf('..') >= 0 || norm.startsWith('/') || norm.indexOf(':') >= 0) return false;
		return norm == MOD_FOLDER || norm.startsWith(MOD_FOLDER + '/');
	}

	public static var modFileSystem:Dynamic = {
		exists: function(path:String):Bool {
			#if sys
			if (!isSafeModPath(path)) return false;
			try { return sys.FileSystem.exists(path); } catch (_:Dynamic) {}
			#end
			return false;
		},
		getFileContent: function(path:String):String {
			#if sys
			if (!isSafeModPath(path)) return null;
			try {
				if (sys.FileSystem.exists(path) && !sys.FileSystem.isDirectory(path))
					return sys.io.File.getContent(path);
			} catch (_:Dynamic) {}
			#end
			return null;
		}
	};

	static function get_loadedModDirs():Array<String>
	{
		var out:Array<String> = [];
		if (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0)
			out.push(Mods.currentModDirectory);
		try
		{
			for (g in Mods.getGlobalMods())
				if (g != null && g.length > 0 && !out.contains(g)) out.push(g);
		}
		catch (_:Dynamic) {}
		return out;
	}

	public static function getAllMods():Array<Dynamic>
	{
		var out:Array<Dynamic> = [];
		var seen:Map<String, Bool> = new Map();
		var addDir = function(dir:String)
		{
			if (dir == null || dir.length == 0 || seen.exists(dir)) return;
			seen.set(dir, true);
			var pack:Dynamic = VSliceModCompat.getPolymodPack(dir);
			out.push({
				dirName: dir,
				id: (pack != null && pack.id != null) ? Std.string(pack.id) : dir,
				title: (pack != null && pack.name != null) ? Std.string(pack.name) : dir,
				description: (pack != null && pack.description != null) ? Std.string(pack.description) : ''
			});
		};
		for (d in get_loadedModDirs()) addDir(d);
		#if (MODS_ALLOWED && sys)
		try
		{
			for (d in Mods.parseList().enabled) addDir(d);
		}
		catch (_:Dynamic) {}
		#end
		return out;
	}
}

@:keep
class VSliceSongEventSchema
{
	public var fields:Dynamic;
	public function new(?fields:Dynamic)
	{
		this.fields = fields;
	}
}

@:keep
class VSliceControlsProxy
{
	public var ACCEPT(get, never):Bool;
	public var ACCEPT_P(get, never):Bool;
	public var BACK(get, never):Bool;
	public var BACK_P(get, never):Bool;
	public var PAUSE(get, never):Bool;
	public var PAUSE_P(get, never):Bool;
	public var RESET(get, never):Bool;
	public var RESET_P(get, never):Bool;
	public var CUTSCENE_ADVANCE(get, never):Bool;
	public var UI_UP(get, never):Bool;
	public var UI_DOWN(get, never):Bool;
	public var UI_LEFT(get, never):Bool;
	public var UI_RIGHT(get, never):Bool;
	public var UI_UP_P(get, never):Bool;
	public var UI_DOWN_P(get, never):Bool;
	public var UI_LEFT_P(get, never):Bool;
	public var UI_RIGHT_P(get, never):Bool;

	public function new() {}

	inline function _c():backend.Controls return backend.Controls.instance;
	function get_ACCEPT():Bool return _c() != null ? _c().ACCEPT : flixel.FlxG.keys.justPressed.ENTER;
	function get_ACCEPT_P():Bool return get_ACCEPT();
	function get_BACK():Bool return _c() != null ? _c().BACK : flixel.FlxG.keys.justPressed.ESCAPE;
	function get_BACK_P():Bool return get_BACK();
	function get_PAUSE():Bool return _c() != null ? _c().PAUSE : flixel.FlxG.keys.justPressed.ENTER;
	function get_PAUSE_P():Bool return get_PAUSE();
	function get_RESET():Bool {
		var ps = states.PlayState.instance;
		if (ps != null && flixel.FlxG.state == ps && !ps.canTriggerReset())
			return false;
		var c = _c();
		return c != null ? c.RESET : flixel.FlxG.keys.justPressed.R;
	}
	function get_RESET_P():Bool return get_RESET();
	function get_CUTSCENE_ADVANCE():Bool {
		var c = _c();
		return (c != null && (c.ACCEPT || c.PAUSE)) || flixel.FlxG.keys.justPressed.ENTER || flixel.FlxG.keys.justPressed.SPACE;
	}
	function get_UI_UP():Bool return _c() != null ? _c().UI_UP : false;
	function get_UI_DOWN():Bool return _c() != null ? _c().UI_DOWN : false;
	function get_UI_LEFT():Bool return _c() != null ? _c().UI_LEFT : false;
	function get_UI_RIGHT():Bool return _c() != null ? _c().UI_RIGHT : false;
	function get_UI_UP_P():Bool return _c() != null ? _c().UI_UP_P : false;
	function get_UI_DOWN_P():Bool return _c() != null ? _c().UI_DOWN_P : false;
	function get_UI_LEFT_P():Bool return _c() != null ? _c().UI_LEFT_P : false;
	function get_UI_RIGHT_P():Bool return _c() != null ? _c().UI_RIGHT_P : false;
}

@:keep
class VSlicePlayerSettings
{
	public static var player1:{controls:VSliceControlsProxy} = {controls: new VSliceControlsProxy()};
}

@:keep
class VSliceScriptRegistry
{
	static var _triedRootModules:Map<String, Bool> = new Map();
	static var _triedOwner:states.PlayState = null;

	public static function resetTriedRootModules():Void
	{
		_triedRootModules.clear();
		_triedOwner = null;
	}

	public static function findById(id:String):psychlua.HScript
	{
		#if HSCRIPT_ALLOWED
		if (id == null || states.PlayState.instance == null || states.PlayState.instance.hscriptArray == null)
			return null;
		if (_triedOwner != states.PlayState.instance)
		{
			_triedRootModules.clear();
			_triedOwner = states.PlayState.instance;
		}
		for (s in states.PlayState.instance.hscriptArray)
		{
			if (s != null && s.scriptedIds != null && s.scriptedIds.contains(id))
				return s;
		}
		#if (MODS_ALLOWED && sys)
		// General V-Slice fallback: some Polymod mods (e.g. IndieCross) place gameplay Modules at mod root
		// rather than scripts/modules/. Lazy-load ONLY the requested id when explicitly queried via getModule().
		var cacheKey:String = (Mods.currentModDirectory != null ? Mods.currentModDirectory : '') + '::' + id;
		if (!_triedRootModules.exists(cacheKey) && VSliceModCompat.isActive())
		{
			_triedRootModules.set(cacheKey, true);
			var modExtRe = ~/\bclass\s+[A-Za-z_][A-Za-z0-9_]*\s+extends\s+(?:[A-Za-z0-9_]+\.)*Module\b/;
			for (root in VSliceModCompat.getVSliceScriptRoots())
			{
				for (ext in ['.hxc', '.hx'])
				{
					var cand:String = root + id + ext;
					if (FileSystem.exists(cand) && !FileSystem.isDirectory(cand))
					{
						try
						{
							var src:String = File.getContent(cand);
							if (src != null && modExtRe.match(src))
							{
								var prevLen:Int = states.PlayState.instance.hscriptArray.length;
								states.PlayState.instance.initHScript(cand);
								if (states.PlayState.instance.hscriptArray.length > prevLen)
								{
									var loaded = states.PlayState.instance.hscriptArray[states.PlayState.instance.hscriptArray.length - 1];
									if (loaded != null)
									{
										if (loaded.scriptedIds == null) loaded.scriptedIds = [];
										if (!loaded.scriptedIds.contains(id)) loaded.scriptedIds.push(id);
										loaded.call('onCreate', [{ eventCanceled: false, cancelled: false, cancel: function() {}, cancelEvent: function() {}, stopPropagation: function() {} }]);
										return loaded;
									}
								}
							}
						}
						catch (e:Dynamic)
						{
							trace('[VSliceScriptRegistry] Failed lazy-loading root module $cand: $e');
						}
					}
				}
			}
		}
		#end
		#end
		return null;
	}

	public static function getEvent(id:String):Dynamic return findById(id);
	public static function getModule(id:String):Dynamic return findById(id);
	public static function getNoteKind(id:String):Dynamic return findById(id);
}

@:keep
class VSliceTallies
{
	public var missed(get, set):Int;
	public var combo(get, set):Int;
	public var maxCombo(get, set):Int;
	public var totalNotes(get, never):Int;
	public var totalNotesHit(get, set):Int;
	public var sick(get, set):Int;
	public var good(get, set):Int;
	public var bad(get, set):Int;
	public var shit(get, set):Int;

	public function new() {}

	function get_missed():Int return states.PlayState.instance != null ? states.PlayState.instance.songMisses : 0;
	function set_missed(v:Int):Int { if (states.PlayState.instance != null) states.PlayState.instance.songMisses = v; return v; }

	function get_combo():Int return states.PlayState.instance != null ? states.PlayState.instance.combo : 0;
	function set_combo(v:Int):Int { if (states.PlayState.instance != null) states.PlayState.instance.combo = v; return v; }

	function get_maxCombo():Int return states.PlayState.instance != null ? states.PlayState.instance.onlineMaxCombo : 0;
	function set_maxCombo(v:Int):Int { if (states.PlayState.instance != null) states.PlayState.instance.onlineMaxCombo = v; return v; }

	function get_totalNotes():Int
	{
		var ps = states.PlayState.instance;
		return ps != null ? (ps.songHits + ps.songMisses) : 0;
	}

	function get_totalNotesHit():Int return states.PlayState.instance != null ? Std.int(states.PlayState.instance.totalNotesHit) : 0;
	function set_totalNotesHit(v:Int):Int { if (states.PlayState.instance != null) states.PlayState.instance.totalNotesHit = v; return v; }

	inline function ratingHits(idx:Int):Int
	{
		var ps = states.PlayState.instance;
		return (ps != null && ps.ratingsData != null && idx >= 0 && idx < ps.ratingsData.length) ? ps.ratingsData[idx].hits : 0;
	}
	inline function setRatingHits(idx:Int, v:Int):Int
	{
		var ps = states.PlayState.instance;
		if (ps != null && ps.ratingsData != null && idx >= 0 && idx < ps.ratingsData.length) ps.ratingsData[idx].hits = v;
		return v;
	}
	function get_sick():Int return ratingHits(0);
	function set_sick(v:Int):Int return setRatingHits(0, v);
	function get_good():Int return ratingHits(1);
	function set_good(v:Int):Int return setRatingHits(1, v);
	function get_bad():Int return ratingHits(2);
	function set_bad(v:Int):Int return setRatingHits(2, v);
	function get_shit():Int return ratingHits(3);
	function set_shit(v:Int):Int return setRatingHits(3, v);
}

@:keep
class VSliceHighscore
{
	public static var tallies:VSliceTallies = new VSliceTallies();
	public static var talliesLevel:VSliceTallies = new VSliceTallies();
}

@:keep
class VSliceVideoCutscene
{
	public static function play(filePath:String, ?cutsceneType:Dynamic)
	{
		if (states.PlayState.instance == null || filePath == null) return;
		var ps = states.PlayState.instance;
		var isEnding = (cutsceneType == 1 || Std.string(cutsceneType).toUpperCase() == 'ENDING');
		if (isEnding)
		{
			ps.endingSong = true;
			if (ps.isOnlineMatch() || ps.isNotesOnlyMode())
			{
				if (!ps._inEndSong) ps.endSong();
				return;
			}
		}
		var clean = filePath.replace('\\', '/');
		var dot:Int = clean.lastIndexOf('.');
		if (dot > 0) clean = clean.substr(0, dot);
		var vidIdx:Int = clean.lastIndexOf('videos/');
		if (vidIdx >= 0) clean = clean.substr(vidIdx + 7);
		ps.startVideo(clean);
	}
}

@:keep
class VSliceCutsceneQueue
{
	public var items:Array<{id:String, type:Dynamic, params:Dynamic}> = [];
	var _endedListeners:Array<Void->Void> = [];
	public var onCutsceneQueueEnded:Dynamic;

	public function new()
	{
		onCutsceneQueueEnded = {
			add: function(fn:Void->Void):Void {
				if (fn != null) _endedListeners.push(fn);
			},
			remove: function(fn:Void->Void):Void {
				_endedListeners.remove(fn);
			},
			dispatch: function():Void {
				dispatchEnded();
			}
		};
	}

	public function queueCutscene(id:String, type:Dynamic, ?params:Dynamic):Void
	{
		items.push({id: id, type: type, params: params});
	}

	public function hasEndListeners():Bool
		return _endedListeners.length > 0;

	public function dispatchEnded():Void
	{
		var cpy = _endedListeners.copy();
		_endedListeners = [];
		for (fn in cpy)
		{
			try { fn(); } catch (e:Dynamic) { trace('[VSliceCutsceneQueue] end listener error: $e'); }
		}
	}
}

@:keep
@:access(states.PlayState)
class VSliceCutscenePlayer
{
	public static var instance:VSliceCutscenePlayer = new VSliceCutscenePlayer();

	public function new() {}

	public function playQueue(queue:VSliceCutsceneQueue):Void
	{
		var ps = states.PlayState.instance;
		if (queue == null || queue.items == null || queue.items.length == 0)
		{
			if (queue != null && queue.hasEndListeners()) queue.dispatchEnded();
			return;
		}
		var isEnding:Bool = (ps != null && ps.endingSong);
		var isMidSong:Bool = (ps != null && !isEnding && !ps.startingSong);
		if (ps == null || ps.isNotesOnlyMode() || (isEnding && ps.isOnlineMatch()))
		{
			if (queue.hasEndListeners()) queue.dispatchEnded();
			else if (ps != null && !ps._inEndSong) ps.startAndEnd();
			return;
		}
		var idx:Int = 0;

		function playNext():Void
		{
			while (idx < queue.items.length)
			{
				var item = queue.items[idx++];
				if (item == null) continue;
				var p = item.params;
				var vidAsset:Dynamic = (p != null && Reflect.hasField(p, 'videoAsset')) ? Reflect.field(p, 'videoAsset') : null;
				if (vidAsset == null) continue;
				var vidStr:String = Std.string(vidAsset);
				if (vidStr == null || vidStr.trim().length == 0) continue;

				var canSkip:Bool = !isMidSong;
				if (p != null && Reflect.hasField(p, 'canSkip') && Reflect.field(p, 'canSkip') != null)
					canSkip = (Reflect.field(p, 'canSkip') == true);

				var vs = ps.startVideo(vidStr, isMidSong, canSkip);
				if (vs != null)
				{
					var spawned = vs;
					var hasMore:Bool = (idx < queue.items.length);
					var onDone:Void->Void = function() {
						if (ps.videoCutscene == spawned) ps.videoCutscene = null;
						if (hasMore)
						{
							playNext();
							return;
						}
						if (!isMidSong)
						{
							ps.canPause = true;
							ps.inCutscene = false;
							if (isEnding) ps._endingVideoCutsceneFinished = true;
						}
						if (queue.hasEndListeners())
							queue.dispatchEnded();
						else if (!isMidSong && !(ps.isOnlineMatch() && !isEnding && ps.startedCountdown))
							ps.startAndEnd();
					};
					#if VIDEOS_ALLOWED
					vs.finishCallback = onDone;
					if (canSkip) vs.onSkip = onDone;
					#end
					return;
				}
			}
			if (queue.hasEndListeners())
				queue.dispatchEnded();
			else if (!isMidSong && !ps._inEndSong && !(ps.isOnlineMatch() && !isEnding && ps.startedCountdown))
				ps.startAndEnd();
		}

		playNext();
	}
}

@:keep
class VSliceAssets
{
	static function resolvePath(id:String):String
	{
		if (id == null) return null;
		var clean = id.trim().replace('\\', '/');
		#if sys
		if (sys.FileSystem.exists(clean)) return clean;
		#if MODS_ALLOWED
		var m:String = VSliceModCompat.findInActiveMods(clean);
		if (m != null) return m;
		if (!clean.startsWith('data/'))
		{
			m = VSliceModCompat.findInActiveMods('data/' + clean);
			if (m != null) return m;
		}
		#end
		if (sys.FileSystem.exists('assets/' + clean)) return 'assets/' + clean;
		if (sys.FileSystem.exists('assets/shared/' + clean)) return 'assets/shared/' + clean;
		#end
		return null;
	}

	public static function exists(id:Dynamic, ?type:Dynamic):Bool
	{
		if (id == null) return false;
		if (Std.isOfType(id, flixel.graphics.FlxGraphic))
			return Paths.isGraphicValid(cast id);
		if (Std.isOfType(id, openfl.media.Sound) || Std.isOfType(id, openfl.display.BitmapData) || Std.isOfType(id, flixel.graphics.frames.FlxFramesCollection))
			return true;
		var sid:String = Std.string(id);
		if (sid == null || sid.length == 0) return false;
		if (resolvePath(sid) != null) return true;
		return openfl.utils.Assets.exists(sid, type);
	}

	public static function getText(id:String):String
	{
		if (id == null || id.length == 0) return '';
		var p:String = resolvePath(id);
		#if sys
		if (p != null && sys.FileSystem.exists(p))
		{
			try { return sys.io.File.getContent(p); } catch (_:Dynamic) {}
		}
		#end
		if (openfl.utils.Assets.exists(id))
		{
			try { return openfl.utils.Assets.getText(id); } catch (_:Dynamic) {}
		}
		return Paths.getTextFromFile(id);
	}

	public static function loadSparrowAtlas(img:Dynamic):flixel.graphics.frames.FlxAtlasFrames
	{
		if (img == null) return null;
		if (Std.isOfType(img, flixel.graphics.frames.FlxAtlasFrames)) return cast img;
		var key:String = null;
		if (Std.isOfType(img, flixel.graphics.FlxGraphic))
		{
			var g:flixel.graphics.FlxGraphic = cast img;
			key = (g != null) ? g.key : null;
		}
		else
		{
			key = Std.string(img);
		}
		if (key == null || key.trim().length == 0) return null;
		var clean:String = VSliceModCompat.stripLibraryPrefix(key.trim().replace('\\', '/'));
		if (clean.endsWith('.png')) clean = clean.substr(0, clean.length - 4);
		#if (MODS_ALLOWED && sys)
		var xmlPath:String = VSliceModCompat.findInActiveMods(clean + '.xml');
		if (xmlPath == null) xmlPath = VSliceModCompat.findInActiveMods('images/' + clean + '.xml');
		if (xmlPath != null && sys.FileSystem.exists(xmlPath))
		{
			var gfx:flixel.graphics.FlxGraphic = Std.isOfType(img, flixel.graphics.FlxGraphic) ? cast img : Paths.image(clean);
			if (Paths.isGraphicValid(gfx))
				return flixel.graphics.frames.FlxAtlasFrames.fromSparrow(gfx, sys.io.File.getContent(xmlPath));
		}
		#end
		return Paths.getSparrowAtlas(clean);
	}

	public static function getBytes(id:String):haxe.io.Bytes
	{
		#if sys
		var p:String = resolvePath(id);
		if (p != null && sys.FileSystem.exists(p))
		{
			try { return sys.io.File.getBytes(p); } catch (_:Dynamic) {}
		}
		#end
		return openfl.utils.Assets.getBytes(id);
	}

	public static function getBitmapData(id:Dynamic, ?useCache:Bool = false):openfl.display.BitmapData
	{
		if (id == null) return null;
		if (Std.isOfType(id, flixel.graphics.FlxGraphic))
		{
			var g:flixel.graphics.FlxGraphic = cast id;
			return Paths.isGraphicValid(g) ? g.bitmap : null;
		}
		if (Std.isOfType(id, openfl.display.BitmapData))
			return cast id;
		var sid:String = Std.string(id);
		var trackedKey = '__vslice_bmp__::$sid';
		var existing = Paths.currentTrackedAssets.get(trackedKey);
		if (Paths.isGraphicValid(existing))
		{
			if (!Paths.localTrackedAssets.contains(trackedKey))
				Paths.localTrackedAssets.push(trackedKey);
			return existing.bitmap;
		}
		var bmp:openfl.display.BitmapData = null;
		#if sys
		var p:String = resolvePath(sid);
		if (p != null && sys.FileSystem.exists(p))
		{
			try { bmp = openfl.display.BitmapData.fromFile(p); } catch (_:Dynamic) {}
		}
		#end
		if (bmp == null)
			bmp = openfl.utils.Assets.getBitmapData(id, false);
		if (bmp != null)
		{
			var g = Paths.cacheBitmap(trackedKey, null, bmp, false, trackedKey);
			if (g != null && g.bitmap != null) return g.bitmap;
		}
		return bmp;
	}
}

@:keep
class VSliceOverlayBlend extends flixel.system.FlxAssets.FlxShader
{
	public var funnyX(default, set):Float = 0;
	public var funnyY(default, set):Float = 0;

	function set_funnyX(x:Float):Float
	{
		funnyX = x;
		if (xPos != null) xPos.value = [x];
		return x;
	}

	function set_funnyY(y:Float):Float
	{
		funnyY = y;
		if (yPos != null) yPos.value = [y];
		return y;
	}

	@:glFragmentSource('
		#pragma header

		uniform float alphaShit;
		uniform float yPos;
		uniform float xPos;
		uniform sampler2D funnyShit;

		vec4 blendOverlay(vec4 base, vec4 blend)
		{
			return mix(1.0 - 2.0 * (1.0 - base) * (1.0 - blend), 2.0 * base * blend, step(base, vec4(0.5)));
		}

		void main()
		{
			vec4 color = flixel_texture2D(bitmap, openfl_TextureCoordv);
			vec4 gf = flixel_texture2D(funnyShit, openfl_TextureCoordv.xy + vec2(0.1, 0.2));
			gl_FragColor = blendOverlay(color, gf);
		}
	')
	public function new()
	{
		super();
		alphaShit.value = [0.0];
		xPos.value = [0.0];
		yPos.value = [0.0];
	}
}

@:keep
class VSliceAdjustColorShader extends flixel.system.FlxAssets.FlxShader
{
	public var hue(default, set):Float = 0;
	public var saturation(default, set):Float = 0;
	public var brightness(default, set):Float = 0;
	public var contrast(default, set):Float = 0;

	public function setAdjustColor(h:Float = 0, s:Float = 0, b:Float = 0, c:Float = 0)
	{
		hue = h;
		saturation = s;
		brightness = b;
		contrast = c;
	}

	function makeHueMatrix(h:Float):Array<Float>
	{
		var c = Math.cos(h);
		var s = Math.sin(h);
		var wR = 0.299;
		var wG = 0.587;
		var wB = 0.114;
		return [
			wR + (1 - wR) * c - wR * s,          wG - wG * c - wG * s, wB - wB * c + (1 - wB) * s,
			   wR - wR * c + 0.143 * s, wG + (1 - wG) * c + 0.140 * s,    wB - wB * c - 0.283 * s,
			wR - wR * c - (1 - wR) * s,          wG - wG * c + wG * s, wB + (1 - wB) * c + wB * s
		];
	}

	function makeSaturationMatrix(s:Float):Array<Float>
	{
		var lr = 0.2126;
		var lg = 0.7152;
		var lb = 0.0722;
		var inv = 1.0 - s;
		return [
			lr * inv + s,     lg * inv,   lb * inv,
			    lr * inv, lg * inv + s,   lb * inv,
			    lr * inv,     lg * inv, lb * inv + s
		];
	}

	function set_hue(val:Float):Float
	{
		hue = val;
		if (hueMatrix != null) hueMatrix.value = makeHueMatrix(val * flixel.math.FlxAngle.TO_RAD);
		return val;
	}

	function set_saturation(val:Float):Float
	{
		saturation = val;
		var v:Float = (val > 0) ? val * 3 : val;
		v = 1.0 + (v / 100.0);
		if (saturationMatrix != null) saturationMatrix.value = makeSaturationMatrix(v);
		return val;
	}

	function set_brightness(val:Float):Float
	{
		brightness = val;
		if (uBrightness != null) uBrightness.value = [val / 255.0];
		return val;
	}

	function set_contrast(val:Float):Float
	{
		var e = 2.718281828459045;
		contrast = val;
		var v:Float = 1.0 + (val / 100.0);
		if (v > 1.0)
		{
			v = (((0.00852259 * Math.pow(e, 4.76454 * (v - 1.0))) * 1.01) - 0.0086078159) * 10.0;
			v += 1.0;
		}
		if (uContrast != null) uContrast.value = [v];
		return val;
	}

	@:glFragmentSource('
		#pragma header

		uniform mat3 hueMatrix;
		uniform float uContrast;
		uniform mat3 saturationMatrix;
		uniform float uBrightness;

		vec3 applyHSBCEffect(vec3 color)
		{
			vec3 bh = (uBrightness + color) * hueMatrix;
			vec3 c = (bh - 0.25) * uContrast + 0.25;
			vec3 s = c * saturationMatrix;
			return s;
		}

		void main()
		{
			vec4 color4 = texture2D(bitmap, openfl_TextureCoordv);
			vec3 color3 = color4.a > 0.0 ? color4.rgb / color4.a : color4.rgb;
			color3 = applyHSBCEffect(color3);
			gl_FragColor = vec4(color3 * color4.a, color4.a);
		}
	')
	public function new()
	{
		super();
		this.__initGL();
		hue = 0;
		saturation = 0;
		brightness = 0;
		contrast = 0;
	}
}

@:keep
class VSliceSubtitles extends flixel.group.FlxSpriteGroup
{
	var subtitleText:flixel.text.FlxText;
	var background:flixel.FlxSprite;
	var subtitlesData:Array<{start:Float, end:Float, text:String}> = [];
	public var assignedSound:Dynamic = null;

	public var offsets(default, set):Array<Float> = [0, 0];
	public var alignment(default, set):Int = 0;

	public function new(?x:Float = 0, ?y:Float = 0, ?alignment:Int = 0)
	{
		super(0, 0);

		background = new flixel.FlxSprite(0, 0);
		background.alpha = 0.5;
		add(background);

		subtitleText = new flixel.text.FlxText(0, 0, 0, '', 30);
		subtitleText.setFormat(Paths.font('vcr.ttf'), 30, flixel.util.FlxColor.WHITE, CENTER, flixel.text.FlxTextBorderStyle.OUTLINE, flixel.util.FlxColor.BLACK);
		subtitleText.borderSize = 2;
		subtitleText.antialiasing = true;
		add(subtitleText);

		this.offsets = [x, y];
		this.alignment = alignment;
		setText([], true);
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);

		if (assignedSound == null || subtitlesData == null || subtitlesData.length == 0) return;
		var curTime:Float = 0;
		try {
			var t = assignedSound.time;
			if (t != null) curTime = t;
		} catch (_:Dynamic) { return; }

		var currentLines:Array<String> = [];
		for (data in subtitlesData)
		{
			if (curTime >= data.start && curTime <= data.end)
				currentLines.unshift(data.text);
		}

		if (currentLines.length > 0)
			setText(currentLines, false);
		else
			setText([], true);
	}

	public function assignSubtitles(filePath:String, sound:Dynamic)
	{
		setText([], true);
		subtitlesData = [];
		if (filePath == null || sound == null) return;

		var srtPath:String = VSlicePaths.srt(filePath);
		if (!VSliceAssets.exists(srtPath)) return;

		var raw:String = VSliceAssets.getText(srtPath);
		if (raw == null || raw.length == 0) return;

		subtitlesData = parseSrt(raw);
		if (subtitlesData.length == 0) return;

		assignedSound = sound;
	}

	static function stripSubtitleTags(s:String):String
	{
		if (s == null) return '';
		var r = ~/\{[^}]*\}/g;
		var clean = r.replace(s, '');
		var r2 = ~/<[^>]*>/g;
		return r2.replace(clean, '');
	}

	static function parseTimecodeMs(raw:String):Float
	{
		if (raw == null) return -1;
		var clean:String = raw.trim().replace(',', '.');
		var parts:Array<String> = clean.split(':');
		if (parts.length != 3) return -1;
		var hh = Std.parseInt(parts[0]);
		var mm = Std.parseInt(parts[1]);
		var secParts:Array<String> = parts[2].split('.');
		var ss = Std.parseInt(secParts[0]);
		if (hh == null || mm == null || ss == null) return -1;
		var ms = 0;
		if (secParts.length > 1)
		{
			var frac = secParts[1].trim();
			if (frac.length > 3) frac = frac.substr(0, 3);
			while (frac.length < 3) frac += '0';
			var parsedMs = Std.parseInt(frac);
			if (parsedMs != null) ms = parsedMs;
		}
		return (hh * 3600 + mm * 60 + ss) * 1000.0 + ms;
	}

	static function parseSrt(raw:String):Array<{start:Float, end:Float, text:String}>
	{
		var out:Array<{start:Float, end:Float, text:String}> = [];
		var norm:String = CoolUtil.stripBom(raw).replace('\r\n', '\n').replace('\r', '\n');
		for (block in norm.split('\n\n'))
		{
			var trimmed = block.trim();
			if (trimmed.length == 0) continue;
			var lines:Array<String> = trimmed.split('\n');
			var idx = 0;
			if (lines.length > 0 && Std.parseInt(lines[0].trim()) != null && lines[0].indexOf('-->') == -1 && lines[0].indexOf('->') == -1)
				idx = 1;
			if (idx >= lines.length) continue;
			var timeLine:String = lines[idx];
			idx++;
			var arrow:String = (timeLine.indexOf('-->') >= 0) ? '-->' : ((timeLine.indexOf('->') >= 0) ? '->' : null);
			if (arrow == null) continue;
			var tParts:Array<String> = timeLine.split(arrow);
			if (tParts.length != 2) continue;
			var st:Float = parseTimecodeMs(tParts[0]);
			var en:Float = parseTimecodeMs(tParts[1]);
			if (st < 0 || en < 0) continue;
			var bodyLines:Array<String> = [];
			for (li in idx...lines.length)
			{
				var cleaned = stripSubtitleTags(lines[li]).trim();
				if (cleaned.length > 0) bodyLines.push(cleaned);
			}
			if (bodyLines.length > 0)
				out.push({start: st, end: en, text: bodyLines.join('\n')});
		}
		out.sort(function(a, b) return (a.start < b.start) ? -1 : ((a.start > b.start) ? 1 : 0));
		return out;
	}

	public function setText(lines:Array<String>, ?hide:Bool = false)
	{
		visible = !(hide == true);
		var targetText:String = (lines != null) ? lines.join('\n') : '';
		if (subtitleText.text == targetText)
		{
			updatePosition();
			return;
		}
		subtitleText.text = targetText;
		if (targetText.length > 0)
			background.makeGraphic(Std.int(Math.max(1, Math.ceil(subtitleText.width + 12))), Std.int(Math.max(1, Math.ceil(subtitleText.height + 4))), flixel.util.FlxColor.BLACK, true);
		updatePosition();
	}

	function updatePosition()
	{
		screenCenter(X);
		x += (offsets != null && offsets.length > 0) ? offsets[0] : 0;
		var oy:Float = (offsets != null && offsets.length > 1) ? offsets[1] : 0;
		if (alignment == 1)
			y = oy;
		else
			y = flixel.FlxG.height - subtitleText.height - oy;
		if (background != null && subtitleText != null)
		{
			background.setPosition(subtitleText.x - 6, subtitleText.y - 2);
		}
	}

	function set_alignment(value:Int):Int
	{
		alignment = value;
		updatePosition();
		return alignment;
	}

	function set_offsets(value:Array<Float>):Array<Float>
	{
		offsets = (value != null) ? value : [0, 0];
		updatePosition();
		return offsets;
	}
}

@:keep
@:access(backend.VSliceSprite)
class VSliceNeneSpeaker
{
	public var stereoBG:flixel.FlxSprite = null;
	public var eyeWhites:flixel.FlxSprite = null;
	public var pupil:VSliceSprite = null;
	public var abot:VSliceABotAtlasSprite = null;
	public var abotViz:VSliceABotVis = null;
	public var mounted:Bool = false;

	var owner:objects.Character;
	var _targetSide:Int = 1; // 0 = left (opponent), 1 = right (player)
	var _movingPupils:Bool = false;
	var _lastShader:Dynamic = null;
	var _destroyed:Bool = false;

	public function new(owner:objects.Character)
	{
		this.owner = owner;
		var aa:Bool = ClientPrefs.data.antialiasing;

		var stereoGfx = VSlicePaths.image('characters/abot/stereoBG');
		if (stereoGfx != null)
		{
			stereoBG = new flixel.FlxSprite(0, 0, stereoGfx);
			stereoBG.antialiasing = aa;
		}

		eyeWhites = new flixel.FlxSprite(0, 0).makeGraphic(1, 1, flixel.util.FlxColor.WHITE);
		eyeWhites.scale.set(160, 60);
		eyeWhites.updateHitbox();

		pupil = new VSliceSprite(0, 0);
		pupil.loadTextureAtlas('characters/abot/systemEyes', 'shared');
		pupil._atlasAutoNormBounds = false;
		pupil.antialiasing = aa;
		#if flxanimate
		if (pupil._atlasChild != null && pupil._atlasChild.anim != null)
		{
			if (pupil._atlasChild.anim.stageInstance != null && pupil._atlasChild.anim.stageInstance.symbol != null)
				pupil._atlasChild.anim.stageInstance.symbol.loop = flxanimate.data.AnimationData.Loop.PlayOnce;
			if (pupil._atlasChild.anim.length > 0)
			{
				var endF = Std.int(Math.max(0, pupil._atlasChild.anim.length - 1));
				pupil._atlasChild.anim.curFrame = endF;
				pupil._atlasChild.anim.pause();
			}
		}
		#end

		abot = new VSliceABotAtlasSprite(0, 0);
		abot.antialiasing = aa;

		abotViz = new VSliceABotVis(flixel.FlxG.sound.music, false);
		abotViz.alpha = 0;

		attachToPlayState();
	}

	function resolveGroupTarget():{ group:flixel.group.FlxTypedGroup<Dynamic>, idx:Int }
	{
		var ps = states.PlayState.instance;
		if (ps == null || owner == null) return null;
		if (ps.gfGroup != null)
		{
			var gIdx:Int = ps.gfGroup.members.indexOf(owner);
			if (gIdx >= 0) return { group: cast ps.gfGroup, idx: gIdx };
		}
		var mIdx:Int = ps.members.indexOf(owner);
		if (mIdx >= 0) return { group: cast ps, idx: mIdx };
		if (ps.gfGroup != null) return { group: cast ps.gfGroup, idx: 0 };
		return null;
	}

	public function attachToPlayState()
	{
		if (mounted || _destroyed || owner == null) return;
		var target = resolveGroupTarget();
		if (target == null) return;

		var insertAt = Std.int(Math.max(0, target.idx));
		var ordered:Array<flixel.FlxBasic> = [eyeWhites, stereoBG, pupil, abotViz, abot];
		for (spr in ordered)
		{
			if (spr == null) continue;
			target.group.insert(insertAt, spr);
			insertAt++;
		}
		mounted = true;
		syncToOwner(true);
	}

	public function syncToOwner(forceShader:Bool = false)
	{
		if (_destroyed || owner == null) return;
		if (!mounted) attachToPlayState();

		var ox:Float = (owner.globalOffsets != null && owner.globalOffsets.length > 0) ? owner.globalOffsets[0] : 0.0;
		var oy:Float = (owner.globalOffsets != null && owner.globalOffsets.length > 1) ? owner.globalOffsets[1] : 0.0;
		var sx:Float = Math.abs(owner.scale != null ? owner.scale.x : 1.0);
		var sy:Float = Math.abs(owner.scale != null ? owner.scale.y : 1.0);

		var ax = owner.x - 95.0 * sx + ox * sx;
		var ay = owner.y + 384.0 * sy + oy * sy;

		if (abot != null)
		{
			abot.scale.set(sx, sy);
			abot.setPosition(ax, ay);
			abot.scrollFactor.set(owner.scrollFactor.x, owner.scrollFactor.y);
			abot.cameras = owner.cameras;
			abot.visible = owner.visible;
			abot.alpha = owner.alpha;
		}
		if (abotViz != null)
		{
			abotViz.setPosition(ax + 207.0 * sx, ay + 84.0 * sy);
			abotViz.scrollFactor.set(owner.scrollFactor.x, owner.scrollFactor.y);
			abotViz.cameras = owner.cameras;
			abotViz.visible = owner.visible;
		}
		if (eyeWhites != null)
		{
			eyeWhites.scale.set(160.0 * sx, 60.0 * sy);
			eyeWhites.updateHitbox();
			eyeWhites.setPosition(ax + 40.0 * sx, ay + 250.0 * sy);
			eyeWhites.scrollFactor.set(owner.scrollFactor.x, owner.scrollFactor.y);
			eyeWhites.cameras = owner.cameras;
			eyeWhites.visible = owner.visible;
			eyeWhites.alpha = owner.alpha;
		}
		if (pupil != null)
		{
			pupil.scale.set(sx, sy);
			pupil.setPosition(ax + 50.0 * sx, ay + 238.0 * sy);
			pupil.scrollFactor.set(owner.scrollFactor.x, owner.scrollFactor.y);
			pupil.cameras = owner.cameras;
			pupil.visible = owner.visible;
			pupil.alpha = owner.alpha;
		}
		if (stereoBG != null)
		{
			stereoBG.scale.set(sx, sy);
			stereoBG.setPosition(ax + 150.0 * sx, ay + 30.0 * sy);
			stereoBG.scrollFactor.set(owner.scrollFactor.x, owner.scrollFactor.y);
			stereoBG.cameras = owner.cameras;
			stereoBG.visible = owner.visible;
			stereoBG.alpha = owner.alpha;
		}

		if (_movingPupils && pupil != null)
		{
			#if flxanimate
			if (pupil._atlasChild != null && pupil._atlasChild.anim != null)
			{
				var cf:Int = pupil._atlasChild.anim.curFrame;
				if (_targetSide == 0 && cf >= 16)
				{
					pupil._atlasChild.anim.pause();
					_movingPupils = false;
				}
				else if (_targetSide == 1 && cf >= 30)
				{
					pupil._atlasChild.anim.pause();
					_movingPupils = false;
				}
			}
			#end
		}

		if (forceShader || _lastShader != owner.shader)
		{
			_lastShader = owner.shader;
			var vizArr:Array<flixel.FlxSprite> = null;
			if (abotViz != null && abotViz.members != null)
			{
				vizArr = [];
				for (m in abotViz.members)
					if (m != null) vizArr.push(m);
			}
			VSliceModCompat.applyABotPartnerShader(
				_lastShader,
				[abot, stereoBG, eyeWhites, pupil],
				vizArr,
				owner.curCharacter == 'nene-tankmen' || owner.curCharacter == 'otis-speaker'
			);
		}
	}

	public function onDance()
	{
		if (!_destroyed && abot != null)
			abot.bop();
	}

	public function onFocus(charIdx:Int)
	{
		if (_destroyed || pupil == null) return;
		var nextSide:Int = (charIdx == 1) ? 0 : ((charIdx == 0) ? 1 : _targetSide);
		if (nextSide == _targetSide) return;
		_targetSide = nextSide;
		_movingPupils = true;
		if (pupil.vsliceAnimProxy != null)
			pupil.vsliceAnimProxy.play('', true, false, _targetSide == 0 ? 0 : 17);
	}

	public function onSongStart()
	{
		if (_destroyed || abotViz == null) return;
		abotViz.snd = flixel.FlxG.sound.music;
		abotViz.initAnalyzer();
		abotViz.alpha = 1;
	}

	public function onSongRetry()
	{
		if (_destroyed || abotViz == null) return;
		abotViz.dumpSound();
		abotViz.alpha = 0;
	}

	public function destroy()
	{
		if (_destroyed) return;
		_destroyed = true;
		owner = null;
	}
}

@:keep
class VSliceFunkinCamera extends flixel.FlxCamera
{
	public var id:String;

	public function new(?id:String = '', x:Float = 0, y:Float = 0, width:Float = 0, height:Float = 0, zoom:Float = 0)
	{
		super(x, y, Std.int(width), Std.int(height), zoom);
		this.id = (id != null) ? id : '';
	}
}

@:keep
class VSliceHoldNotesProxy extends flixel.FlxBasic
{
	public var isPlayer:Bool;
	var _alpha:Float = 1.0;
	var _scrollFactor:flixel.math.FlxPoint = null;
	public var members(get, never):Array<Dynamic>;
	public var length(get, never):Int;
	public var scrollFactor(get, never):flixel.math.FlxPoint;
	@:isVar public var alpha(get, set):Float;

	public function new(isPlayer:Bool)
	{
		super();
		this.isPlayer = isPlayer;
	}

	@:keep function get_length():Int return get_members().length;

	@:keep public function iterator():Iterator<Dynamic> return get_members().iterator();

	@:keep function get_scrollFactor():flixel.math.FlxPoint
	{
		if (_scrollFactor == null)
		{
			_scrollFactor = new flixel.math.FlxPoint.FlxCallbackPoint(function(p:flixel.math.FlxPoint)
			{
				for (m in get_members())
				{
					if (m != null && Std.isOfType(m, flixel.FlxObject))
						(cast m : flixel.FlxObject).scrollFactor.set(p.x, p.y);
				}
			});
			_scrollFactor.set(0, 0);
		}
		return _scrollFactor;
	}

	@:keep function get_alpha():Float return _alpha;
	@:keep function set_alpha(v:Float):Float
	{
		_alpha = v;
		alpha = v;
		for (m in get_members())
		{
			if (m != null)
				try { Reflect.setProperty(m, 'alpha', v); } catch (_:Dynamic) {}
		}
		return v;
	}

	@:keep override function set_visible(Value:Bool):Bool
	{
		for (m in get_members())
		{
			if (m != null && Std.isOfType(m, flixel.FlxBasic))
				(cast m : flixel.FlxBasic).visible = Value;
		}
		return super.set_visible(Value);
	}

	@:keep override function set_cameras(Value:Array<flixel.FlxCamera>):Array<flixel.FlxCamera>
	{
		var res = super.set_cameras(Value);
		if (Value != null)
		{
			for (m in get_members())
			{
				if (m != null && Std.isOfType(m, flixel.FlxBasic))
					(cast m : flixel.FlxBasic).cameras = Value.copy();
			}
		}
		return res;
	}

	function get_members():Array<Dynamic>
	{
		var out:Array<Dynamic> = [];
		var ps = states.PlayState.instance;
		if (ps != null && ps.vsliceSustainTrails != null)
		{
			for (tr in ps.vsliceSustainTrails.members)
			{
				if (tr != null && tr.alive && tr.mustPress == isPlayer)
					out.push(tr);
			}
		}
		return out;
	}

	public function forEachAlive(fn:Dynamic->Void)
	{
		if (fn == null) return;
		for (m in get_members()) fn(m);
	}
}

@:keep
class VSliceCharacterDataParser
{
	public static function listCharacterIds():Array<String>
	{
		var seen:Map<String, Bool> = new Map();
		var out:Array<String> = [];
		inline function addId(id:String)
		{
			if (id == null || id.length == 0) return;
			var low = id.toLowerCase();
			if (!seen.exists(low))
			{
				seen.set(low, true);
				out.push(id);
			}
		}
		#if (MODS_ALLOWED && sys)
		for (root in @:privateAccess VSliceModCompat.getActiveModRoots())
		{
			for (sub in ['data/characters/', 'shared/data/characters/', 'preload/data/characters/', 'characters/'])
			{
				var dir:String = root + sub;
				if (sys.FileSystem.exists(dir) && sys.FileSystem.isDirectory(dir))
				{
					try
					{
						for (f in sys.FileSystem.readDirectory(dir))
						{
							if (f != null && f.toLowerCase().endsWith('.json'))
								addId(f.substr(0, f.length - 5));
						}
					}
					catch (_:Dynamic) {}
				}
			}
		}
		#end
		try
		{
			for (id in openfl.utils.Assets.list(TEXT))
			{
				if (id != null && id.endsWith('.json') && (id.indexOf('characters/') >= 0))
				{
					var base:String = haxe.io.Path.withoutDirectory(haxe.io.Path.withoutExtension(id));
					addId(base);
				}
			}
		}
		catch (_:Dynamic) {}
		return out;
	}

	public static function fetchCharacterData(?id:String):Dynamic
	{
		if (id == null || id.length == 0) return { assetPath: null };
		var raw:Dynamic = VSliceModCompat.getRawCharacterData(id);
		return raw != null ? raw : { assetPath: null };
	}

	public static function fetchCharacter(id:String):objects.Character
	{
		if (id == null || id.length == 0) return null;
		try
		{
			var ch = new objects.Character(0, 0, id, false);
			return ch;
		}
		catch (e:Dynamic)
		{
			trace('[VSliceCharacterDataParser] fetchCharacter($id) failed: $e');
			return null;
		}
	}
}

class VSliceConversationBox extends flixel.group.FlxSpriteGroup
{
	var _conv:Dynamic;
	var _entries:Array<Dynamic> = [];
	var _idx:Int = 0;
	var _onComplete:Void->Void;
	var _backdrop:flixel.FlxSprite;
	var _portrait:flixel.FlxSprite;
	var _box:flixel.FlxSprite;
	var _hand:flixel.FlxSprite;
	var _text:flixel.addons.text.FlxTypeText;
	var _skipText:flixel.text.FlxText;
	var _music:flixel.sound.FlxSound;
	var _speakerCache:Map<String, Dynamic> = new Map();
	var _curSpeakerId:String = '';
	var _curBoxId:String = '';
	var _curFullText:String = '';
	var _finishedLine:Bool = false;
	var _closing:Bool = false;
	var _boxOpened:Bool = false;
	var _ready:Bool = false;

	public function new(conv:Dynamic, onComplete:Void->Void)
	{
		super();
		_conv = conv;
		_onComplete = onComplete;
		scrollFactor.set();

		var bdColor:flixel.util.FlxColor = 0xBFB3DFD8;
		var bdFade = 1.0;
		if (conv != null && conv.backdrop != null)
		{
			if (conv.backdrop.color != null)
			{
				var parsed:Null<flixel.util.FlxColor> = flixel.util.FlxColor.fromString(Std.string(conv.backdrop.color));
				if (parsed != null) bdColor = parsed;
			}
			if (conv.backdrop.fadeTime != null)
			{
				var ft:Float = Std.parseFloat(Std.string(conv.backdrop.fadeTime));
				if (!Math.isNaN(ft) && ft >= 0) bdFade = ft;
			}
		}

		_backdrop = new flixel.FlxSprite(-200, -200).makeGraphic(1, 1, bdColor);
		_backdrop.scale.set(flixel.FlxG.width + 400, flixel.FlxG.height + 400);
		_backdrop.updateHitbox();
		_backdrop.scrollFactor.set();
		_backdrop.alpha = (bdFade > 0) ? 0.0 : 1.0;
		add(_backdrop);
		if (bdFade > 0)
			flixel.tweens.FlxTween.tween(_backdrop, {alpha: 1.0}, bdFade);

		if (conv != null && conv.music != null && conv.music.asset != null)
		{
			var musName:String = Std.string(conv.music.asset).trim();
			if (musName.length > 0)
			{
				var musFade:Float = (conv.music.fadeTime != null) ? Std.parseFloat(Std.string(conv.music.fadeTime)) : 0.0;
				var musLoop = (conv.music.looped == true);
				var snd = Paths.music(musName);
				if (snd != null)
				{
					_music = new flixel.sound.FlxSound().loadEmbedded(snd, musLoop, false);
					flixel.FlxG.sound.list.add(_music);
					if (!Math.isNaN(musFade) && musFade > 0)
					{
						_music.volume = 0;
						_music.play();
						_music.fadeIn(musFade, 0, 0.8);
					}
					else
					{
						_music.volume = 0.8;
						_music.play();
					}
				}
			}
		}

		_portrait = new flixel.FlxSprite(0, 40);
		_portrait.scrollFactor.set();
		_portrait.visible = false;
		add(_portrait);

		_box = new flixel.FlxSprite(-20, 45);
		_box.scrollFactor.set();
		add(_box);

		var handGfx = Paths.image('weeb/pixelUI/hand_textbox');
		if (handGfx == null) handGfx = Paths.image('weeb/pixelUI/hand_textbox', 'week6');
		if (handGfx != null)
		{
			_hand = new flixel.FlxSprite(1042, 590).loadGraphic(handGfx);
			_hand.setGraphicSize(Std.int(_hand.width * 5.4));
			_hand.updateHitbox();
			_hand.scrollFactor.set();
			_hand.antialiasing = false;
			_hand.visible = false;
			add(_hand);
		}

		_text = new flixel.addons.text.FlxTypeText(240, 500, Std.int(flixel.FlxG.width * 0.6), '', 32);
		_text.font = Paths.font('pixel-latin.ttf');
		_text.color = 0xFF3F2021;
		_text.sounds = [flixel.FlxG.sound.load(Paths.sound('pixelText'), 0.6)];
		_text.borderStyle = SHADOW;
		_text.borderColor = 0xFFD89494;
		_text.shadowOffset.set(2, 2);
		_text.scrollFactor.set();
		add(_text);

		_skipText = new flixel.text.FlxText(flixel.FlxG.width - 340, flixel.FlxG.height - 34, 320, backend.Language.getPhrase('dialogue_skip', 'Press BACK to Skip'), 16);
		_skipText.setFormat(null, 16, flixel.util.FlxColor.WHITE, RIGHT, OUTLINE_FAST, flixel.util.FlxColor.BLACK);
		_skipText.borderSize = 2;
		_skipText.scrollFactor.set();
		add(_skipText);

		if (conv != null && conv.dialogue != null && Std.isOfType(conv.dialogue, Array))
			_entries = cast conv.dialogue;

		loadBoxAppearance(_entries.length > 0 && _entries[0].box != null ? Std.string(_entries[0].box) : 'roses');
		new flixel.util.FlxTimer().start(0.05, function(_) {
			_ready = true;
			showEntry(0);
		});
	}

	function loadJsonInMods(relPath:String):Dynamic
	{
		var dp:String = VSliceModCompat.findInActiveMods(relPath);
		#if sys
		if (dp != null && FileSystem.exists(dp))
		{
			try { return Json.parse(File.getContent(dp)); } catch (_:Dynamic) {}
		}
		#end
		try
		{
			var txt:String = VSliceAssets.getText(relPath);
			if (txt != null && txt.trim().length > 0)
				return Json.parse(txt);
		}
		catch (_:Dynamic) {}
		return null;
	}

	function getSpeakerMeta(speakerId:String):Dynamic
	{
		if (speakerId == null || speakerId.length == 0) return null;
		if (_speakerCache.exists(speakerId)) return _speakerCache.get(speakerId);
		var j:Dynamic = loadJsonInMods('data/dialogue/speakers/' + speakerId + '.json');
		if (j == null)
		{
			var low = speakerId.toLowerCase();
			var fallbackAsset:String = switch (low) {
				case 'senpai-angry': 'weeb/portrait-senpai-angry';
				case 'senpai-bwuh': 'weeb/portrait-senpai-bwuh';
				case 'senpai': 'weeb/portrait-senpai';
				case 'pico-pixel': 'weeb/portrait-pico';
				case 'pico-pixel-peeved': 'weeb/portrait-pico-peeved';
				case 'nene-pixel': 'weeb/portrait-nene';
				case 'nene-pixel-peeved': 'weeb/portrait-nene-peeved';
				case 'bf-pixel', 'boyfriend': 'weeb/portrait-boyfriend';
				default: null;
			};
			if (fallbackAsset != null)
			{
				j = {
					assetPath: fallbackAsset,
					scale: 5.4,
					isPixel: true,
					flipX: false
				};
			}
		}
		_speakerCache.set(speakerId, j);
		return j;
	}

	function loadBoxAppearance(boxId:String)
	{
		var low:String = (boxId != null) ? boxId.toLowerCase() : 'roses';
		if (_curBoxId == low) return;
		_curBoxId = low;

		var atlasKey = 'weeb/pixelUI/dialogueBox-pixel';
		var openPrefix = 'Text Box Appear';
		var openInstPrefix = 'Text Box Appear instance 1';
		var normalIdx = 4;
		var isThorns = (low == 'thorns' || low == 'spirit');
		if (low == 'roses' || low == 'senpai-angry')
		{
			atlasKey = 'weeb/pixelUI/dialogueBox-senpaiMad';
			openPrefix = 'SENPAI ANGRY IMPACT SPEECH';
			openInstPrefix = 'SENPAI ANGRY IMPACT SPEECH instance 1';
			normalIdx = 4;
		}
		else if (isThorns)
		{
			atlasKey = 'weeb/pixelUI/dialogueBox-evil';
			openPrefix = 'Spirit Textbox spawn';
			openInstPrefix = 'Spirit Textbox spawn instance 1';
			normalIdx = 11;
		}

		var fr = Paths.getSparrowAtlas(atlasKey);
		if (fr == null) fr = Paths.getSparrowAtlas(atlasKey, 'week6');
		if (fr != null)
		{
			_box.frames = fr;
			_box.animation.addByPrefix('normalOpen', openPrefix, 24, false);
			_box.animation.addByIndices('normal', openInstPrefix, [normalIdx], '', 24);
			_box.scale.set(5.4, 5.4);
			_box.updateHitbox();
			_box.antialiasing = false;
			_box.x = 0;
			_box.y = 45;
			_box.screenCenter(X);
			_box.animation.play('normalOpen', true);
			_boxOpened = false;
		}

		if (isThorns)
		{
			_text.color = flixel.util.FlxColor.WHITE;
			_text.borderStyle = NONE;
		}
		else
		{
			_text.color = 0xFF3F2021;
			_text.borderStyle = SHADOW;
			_text.borderColor = 0xFFD89494;
		}
	}

	function loadSpeakerPortrait(speakerId:String, animName:String)
	{
		if (speakerId == null || speakerId.trim().length == 0 || speakerId.toLowerCase() == 'spirit')
		{
			_portrait.visible = false;
			return;
		}
		var meta:Dynamic = getSpeakerMeta(speakerId);
		if (meta == null || meta.assetPath == null)
		{
			_portrait.visible = false;
			return;
		}
		if (_curSpeakerId != speakerId)
		{
			_curSpeakerId = speakerId;
			var assetP = Std.string(meta.assetPath);
			var colIdx:Int = assetP.indexOf(':');
			if (colIdx >= 0) assetP = assetP.substr(colIdx + 1);
			var fr = Paths.getSparrowAtlas(assetP);
			if (fr == null) fr = Paths.getSparrowAtlas(assetP, 'week6');
			if (fr == null)
			{
				_portrait.visible = false;
				return;
			}
			_portrait.frames = fr;
			_portrait.animation.destroyAnimations();
			var hasAddedAny = false;
			if (meta.animations != null && Std.isOfType(meta.animations, Array))
			{
				for (a in (cast meta.animations : Array<Dynamic>))
				{
					if (a == null || a.name == null || a.prefix == null) continue;
					var fps:Int = (a.frameRate != null) ? Std.int(a.frameRate) : 24;
					if (fps <= 0) fps = 24;
					var loop = (a.looped == true);
					_portrait.animation.addByPrefix(Std.string(a.name), Std.string(a.prefix), fps, loop);
					hasAddedAny = true;
				}
			}
			if (!hasAddedAny)
			{
				_portrait.animation.addByPrefix('talkEnter', 'portraitEnter', 12, false);
				_portrait.animation.addByPrefix('talk', 'portraitTalk', 24, false);
			}
			var sc:Float = (meta.scale != null) ? Std.parseFloat(Std.string(meta.scale)) : 5.4;
			if (Math.isNaN(sc) || sc <= 0) sc = 5.4;
			_portrait.scale.set(sc, sc);
			_portrait.antialiasing = (meta.isPixel != true);
			_portrait.flipX = (meta.flipX == true);

			var targetAnimFirst:String = (animName != null && _portrait.animation.exists(animName)) ? animName
				: (_portrait.animation.exists('talk') ? 'talk' : (_portrait.animation.exists('talkEnter') ? 'talkEnter' : null));
			if (targetAnimFirst != null)
				_portrait.animation.play(targetAnimFirst, true);
			_portrait.updateHitbox();

			var visualH:Float = (_portrait.frame != null && _portrait.frame.frame != null)
				? (_portrait.frame.offset.y + _portrait.frame.frame.height) * sc
				: _portrait.height;
			var low = speakerId.toLowerCase();
			var p1Low:String = (states.PlayState.SONG != null && states.PlayState.SONG.player1 != null)
				? states.PlayState.SONG.player1.toLowerCase()
				: '';
			var p2Low:String = (states.PlayState.SONG != null && states.PlayState.SONG.player2 != null)
				? states.PlayState.SONG.player2.toLowerCase()
				: '';
			var p1Base:String = (p1Low.indexOf('-') > 0) ? p1Low.substr(0, p1Low.indexOf('-')) : p1Low;
			var matchesPlayer:Bool = (low != p2Low) && (
				(p1Low.length > 0 && (low == p1Low || low.startsWith(p1Low + '-')))
				|| (p1Base.length >= 2 && (low == p1Base || low.startsWith(p1Base + '-') || low.endsWith('-' + p1Base)))
			);
			var isRightSide = matchesPlayer
				|| low.indexOf('bf') >= 0 || low.indexOf('boyfriend') >= 0
				|| low.indexOf('pico') >= 0 || low.indexOf('nene') >= 0;
			if (isRightSide)
			{
				_portrait.x = Math.max(540, flixel.FlxG.width - _portrait.width - 140);
				_portrait.y = Math.max(60, 448 - visualH);
			}
			else
			{
				_portrait.x = 140;
				_portrait.y = Math.max(60, 448 - visualH);
			}
		}
		_portrait.visible = true;
		var targetAnim:String = (animName != null && _portrait.animation.exists(animName)) ? animName
			: (_portrait.animation.exists('talk') ? 'talk' : (_portrait.animation.exists('talkEnter') ? 'talkEnter' : null));
		if (targetAnim != null)
			_portrait.animation.play(targetAnim, true);
	}

	function showEntry(idx:Int)
	{
		if (_closing) return;
		if (idx >= _entries.length)
		{
			finishConversation(false);
			return;
		}
		_idx = idx;
		_finishedLine = false;
		if (_hand != null) _hand.visible = false;

		var e:Dynamic = _entries[idx];
		if (e.box != null) loadBoxAppearance(Std.string(e.box));
		loadSpeakerPortrait(e.speaker != null ? Std.string(e.speaker) : null, e.speakerAnimation != null ? Std.string(e.speakerAnimation) : null);

		var combined = '';
		if (e.text != null && Std.isOfType(e.text, Array))
		{
			for (seg in (cast e.text : Array<Dynamic>))
			{
				if (seg == null) continue;
				var s = Std.string(seg);
				if (combined.length > 0 && s.length > 0)
				{
					var lastCh:String = combined.charAt(combined.length - 1);
					var firstCh:String = s.charAt(0);
					if (lastCh != ' ' && lastCh != '\n' && firstCh != ' ' && firstCh != ',' && firstCh != '.' && firstCh != '!' && firstCh != '?' && firstCh != '\'' && firstCh != ':')
						combined += ' ';
				}
				combined += s;
			}
		}
		else if (e.text != null)
		{
			combined = Std.string(e.text);
		}
		_curFullText = combined;

		var spdMult:Float = (e.speed != null) ? Std.parseFloat(Std.string(e.speed)) : 1.0;
		if (Math.isNaN(spdMult) || spdMult <= 0) spdMult = 1.0;
		_text.resetText(_curFullText);
		_text.start(0.04 / spdMult, true);
		_text.completeCallback = function() {
			_finishedLine = true;
			if (_hand != null) _hand.visible = true;
		};
	}

	function finishConversation(skipped:Bool)
	{
		if (_closing) return;
		_closing = true;
		if (_music != null)
		{
			try { _music.stop(); _music.destroy(); } catch (_:Dynamic) {}
			_music = null;
		}
		var outFade:Float = skipped ? 0.15 : 0.4;
		if (!skipped && _conv != null && _conv.outro != null && _conv.outro.fadeTime != null)
		{
			var parsed:Float = Std.parseFloat(Std.string(_conv.outro.fadeTime));
			if (!Math.isNaN(parsed) && parsed > 0) outFade = Math.min(parsed, 0.7);
		}
		flixel.tweens.FlxTween.tween(this, {alpha: 0.0}, outFade, {
			onComplete: function(_) {
				var ps = states.PlayState.instance;
				if (ps != null) ps.remove(this, true);
				var cb = _onComplete;
				destroy();
				if (cb != null) cb();
			}
		});
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (_box != null && !_boxOpened && _box.animation.curAnim != null && _box.animation.curAnim.name == 'normalOpen' && _box.animation.curAnim.finished)
		{
			_box.animation.play('normal', true);
			_boxOpened = true;
		}
		if (_closing || !_ready) return;

		var skipPressed:Bool = backend.Controls.instance.BACK || flixel.FlxG.keys.justPressed.ESCAPE #if android || flixel.FlxG.android.justReleased.BACK #end;
		if (skipPressed)
		{
			flixel.FlxG.sound.play(Paths.sound('clickText'), 0.8);
			finishConversation(true);
			return;
		}

		var advPressed = backend.Controls.instance.ACCEPT || flixel.FlxG.keys.justPressed.SPACE || flixel.FlxG.keys.justPressed.ENTER || flixel.FlxG.mouse.justPressed;
		if (advPressed)
		{
			flixel.FlxG.sound.play(Paths.sound('clickText'), 0.8);
			if (!_finishedLine)
			{
				_text.skip();
			}
			else
			{
				showEntry(_idx + 1);
			}
		}
	}

	override public function destroy()
	{
		if (_music != null)
		{
			try { _music.stop(); _music.destroy(); } catch (_:Dynamic) {}
			_music = null;
		}
		super.destroy();
	}
}

@:keep
class VSliceNoteStyleRegistry
{
	public static var instance(default, null):VSliceNoteStyleRegistry = new VSliceNoteStyleRegistry();

	static var _entries:Map<String, VSliceNoteStyle> = new Map();

	public function new() {}

	public static function clearCache()
	{
		_entries.clear();
		VSliceModCompat.clearFullNoteStyleCache();
	}

	public function fetchEntry(?id:String):VSliceNoteStyle
	{
		var clean:String = (id != null && id.trim().length > 0) ? id.trim() : 'funkin';
		if (_entries.exists(clean))
			return _entries.get(clean);
		var meta:Dynamic = VSliceModCompat.getFullNoteStyleMeta(clean);
		if (meta == null) return null;
		var entry = new VSliceNoteStyle(clean, meta);
		_entries.set(clean, entry);
		return entry;
	}

	public function fetchDefault():VSliceNoteStyle
	{
		return fetchEntry('funkin');
	}

	public function hasEntry(id:String):Bool
	{
		return fetchEntry(id) != null;
	}
}

@:keep
class VSliceNoteStyle
{
	public var id:String;
	public var _data:Dynamic;
	var _meta:Dynamic;

	public function new(id:String, meta:Dynamic)
	{
		this.id = id;
		this._meta = meta;
		this._data = (meta != null) ? meta.raw : null;
	}

	inline function meta():Dynamic
	{
		if (_meta == null) _meta = VSliceModCompat.getFullNoteStyleMeta(id);
		return _meta;
	}

	public function getNoteAssetPath():String return meta().noteAssetPath;
	public function getNoteScale():Float return meta().noteScale;
	public function isNotePixel():Bool return meta().noteIsPixel == true;

	public function getStrumlineAssetPath():String return meta().strumAssetPath;
	public function getStrumlineScale():Float return meta().strumScale;
	public function isStrumlinePixel():Bool return meta().strumIsPixel == true;
	public function getStrumlineOffsets():Array<Float> return meta().strumOffsets;

	public function getHoldNoteAssetPath():String return meta().holdAssetPath;
	public function fetchHoldNoteScale():Float return meta().holdScale;
	public function isHoldNotePixel():Bool return meta().holdIsPixel == true;
	public function getHoldNoteOffsets():Array<Float> return meta().holdOffsets;

	public function applyStrumlineFrames(target:objects.StrumNote)
	{
		if (target == null) return;
		var m = meta();
		var path = Std.string(m.strumAssetPath);
		var prevStyleId:String = target.vsliceNoteStyleId;
		var fr = Paths.getSparrowAtlas(path);
		if (fr == null && m.strumIsPixel == true)
			fr = Paths.getSparrowAtlas('pixelUI/NOTE_assets');
		if (fr != null)
		{
			target.frames = fr;
			target.antialiasing = (m.strumIsPixel != true) && backend.ClientPrefs.data.antialiasing;
			target.useRGBShader = false;
			if (target.rgbShader != null) target.rgbShader.enabled = false;
		}
		target.vsliceNoteStyleId = this.id;

		var ps = states.PlayState.instance;
		if (ps != null && ps.vsliceSustainTrails != null)
		{
			var isPl = (@:privateAccess target.player == 1);
			var dir:Int = target.getNoteData();
			for (tr in ps.vsliceSustainTrails.members)
			{
				if (tr == null || !tr.alive) continue;
				if (tr.targetStrum == target || (tr.mustPress == isPl && tr.noteDirection == dir))
				{
					var keepSpecialKind = false;
					if (tr.parentNote != null && tr.parentNote.noteType != null && tr.parentNote.noteType.length > 0)
					{
						var km = VSliceModCompat.getNoteKindMetadata(tr.parentNote.noteType);
						if (km != null && km.noteStyleId != null && km.noteStyleId.length > 0
							&& km.noteStyleId != this.id && km.noteStyleId != prevStyleId && km.noteStyleId != VSliceModCompat.activeNoteStyle)
							keepSpecialKind = true;
					}
					if (!keepSpecialKind)
						tr.applyVSliceNoteStyle(this.id);
				}
			}
		}
	}

	public function applyStrumlineAnimations(target:objects.StrumNote, ?dir:Int = -1)
	{
		if (target == null || target.animation == null) return;
		var d:Int = (dir != null && dir >= 0) ? (dir % 4) : (target.getNoteData() % 4);
		if (d < 0) d = 0;
		var m = meta();
		var sd:Dynamic = m.strumData;
		var dirKeys:Array<String> = ['left', 'down', 'up', 'right'];
		var dk:String = dirKeys[d];

		target.animation.destroyAnimations();

		inline function addDirAnim(animName:String, slotSuffix:String, fallbackPref:String, defFps:Int, defLoop:Bool)
		{
			var slot:Dynamic = (sd != null) ? Reflect.field(sd, dk + slotSuffix) : null;
			var pref:String = (slot != null && Reflect.field(slot, 'prefix') != null) ? Std.string(Reflect.field(slot, 'prefix')) : fallbackPref;
			var fps:Int = (slot != null && Reflect.field(slot, 'frameRate') != null) ? Std.int(Reflect.field(slot, 'frameRate')) : defFps;
			if (fps <= 0) fps = defFps;
			var looped:Bool = (slot != null && Reflect.field(slot, 'looped') != null) ? (Reflect.field(slot, 'looped') == true) : defLoop;
			var found:Array<flixel.graphics.frames.FlxFrame> = [];
			if (pref != null && pref.length > 0)
				@:privateAccess target.animation.findByPrefix(found, pref);
			if (found.length > 0)
				target.animation.addByPrefix(animName, pref, fps, looped);
		}

		addDirAnim('static', 'Static', m.strumStaticPrefixes[d], 24, false);
		addDirAnim('pressed', 'Press', m.strumPressPrefixes[d], 24, false);
		addDirAnim('confirm', 'Confirm', m.strumConfirmPrefixes[d], 24, false);
		addDirAnim('confirm-hold', 'ConfirmHold', m.strumConfirmHoldPrefixes[d], 24, true);

		var colorNames:Array<String> = ['purple', 'blue', 'green', 'red'];
		if (!target.animation.exists(colorNames[d]) && target.animation.exists('static'))
		{
			var stAnim = target.animation.getByName('static');
			if (stAnim != null) target.animation.add(colorNames[d], stAnim.frames, 24, false);
		}
	}

	public function applyStrumlineOffsets(target:objects.StrumNote)
	{
		if (target == null) return;
		var m = meta();
		var newOff:Array<Float> = m.strumOffsets;
		var newOx:Float = (newOff != null && newOff.length > 0) ? newOff[0] : 0.0;
		var newOy:Float = (newOff != null && newOff.length > 1) ? newOff[1] : 0.0;

		var baseStyleId:String = (VSliceModCompat.activeNoteStyle != null && VSliceModCompat.activeNoteStyle.length > 0) ? VSliceModCompat.activeNoteStyle : 'funkin';
		var baseMeta:Dynamic = VSliceModCompat.getFullNoteStyleMeta(baseStyleId);
		var baseOff:Array<Float> = (baseMeta != null && baseMeta.strumOffsets != null) ? baseMeta.strumOffsets : [0.0, 0.0];
		var baseOx:Float = (baseOff.length > 0) ? baseOff[0] : 0.0;
		var baseOy:Float = (baseOff.length > 1) ? baseOff[1] : 0.0;

		var targetDx:Float = newOx - baseOx;
		var targetDy:Float = newOy - baseOy;
		if (!Math.isNaN(target.vsliceBaseX))
		{
			if (Math.abs(target.x - target.vsliceBaseX) <= 2.0 || Math.abs(target.x - (target.vsliceBaseX + target.vsliceAppliedOffsetX)) <= 2.0)
				target.x = target.vsliceBaseX + targetDx;
			else
				target.x += (targetDx - target.vsliceAppliedOffsetX);
		}
		else
		{
			target.x += (targetDx - target.vsliceAppliedOffsetX);
		}
		if (!Math.isNaN(target.vsliceBaseY))
		{
			if (Math.abs(target.y - target.vsliceBaseY) <= 2.0 || Math.abs(target.y - (target.vsliceBaseY + target.vsliceAppliedOffsetY)) <= 2.0)
				target.y = target.vsliceBaseY + targetDy;
			else
				target.y += (targetDy - target.vsliceAppliedOffsetY);
		}
		else
		{
			target.y += (targetDy - target.vsliceAppliedOffsetY);
		}
		target.vsliceAppliedOffsetX = targetDx;
		target.vsliceAppliedOffsetY = targetDy;
	}

	function resolveJudgementSlot(rating:String):Dynamic
	{
		var jMap:Map<String, Dynamic> = cast meta().judgements;
		var rk:String = (rating != null) ? rating.toLowerCase().trim() : 'sick';
		if (jMap != null && jMap.exists(rk)) return jMap.get(rk);
		return (rk == 'marv' || rk == 'marvelous') ? (jMap != null ? jMap.get('sick') : null) : null;
	}

	public function getJudgementAssetPath(rating:String):String
	{
		var sl = resolveJudgementSlot(rating);
		return sl != null ? sl.assetPath : rating;
	}

	public function getJudgementScale(rating:String):Float
	{
		var sl = resolveJudgementSlot(rating);
		return sl != null ? sl.scale : 0.65;
	}

	public function isJudgementSpritePixel(rating:String):Bool
	{
		var sl = resolveJudgementSlot(rating);
		return sl != null && sl.isPixel == true;
	}

	public function getJudgementOffsets(rating:String):Array<Float>
	{
		var sl = resolveJudgementSlot(rating);
		return sl != null ? sl.offsets : [0.0, 0.0];
	}

	function resolveComboSlot(digit:Int):Dynamic
	{
		var arr:Array<Dynamic> = cast meta().comboNumbers;
		var d:Int = (digit >= 0 && digit <= 9) ? digit : 0;
		return (arr != null && d < arr.length) ? arr[d] : null;
	}

	public function getComboNumAssetPath(digit:Int):String
	{
		var sl = resolveComboSlot(digit);
		return sl != null ? sl.assetPath : ('num' + digit);
	}

	public function getComboNumScale(?digit:Int = 0):Float
	{
		var sl = resolveComboSlot(digit);
		return sl != null ? sl.scale : 0.45;
	}

	public function isComboNumSpritePixel(?digit:Int = 0):Bool
	{
		var sl = resolveComboSlot(digit);
		return sl != null && sl.isPixel == true;
	}

	public function getComboNumOffsets(?digit:Int = 0):Array<Float>
	{
		var sl = resolveComboSlot(digit);
		return sl != null ? sl.offsets : [0.0, 0.0];
	}
	public function isHoldNoteCoverEnabled():Bool return false;
	public function getSplashOffsets():Array<Float> return [0.0, 0.0];
	public function getHoldCoverOffsets():Array<Float> return [0.0, 0.0];
}

@:keep
class VSliceSpriteGroup extends flixel.group.FlxSpriteGroup
{
	public var vsliceScript:Dynamic = null;
	var _inScriptUpdate:Bool = false;
	public function new(?x:Float = 0, ?y:Float = 0, ?maxSize:Int = 0)
	{
		super(x, y, maxSize);
	}

	override public function update(elapsed:Float)
	{
		if (_inScriptUpdate)
		{
			super.update(elapsed);
			return;
		}
		if (Std.isOfType(vsliceScript, psychlua.HScript))
		{
			var hs:psychlua.HScript = cast vsliceScript;
			if (hs.exists('update'))
			{
				_inScriptUpdate = true;
				try { hs.call('update', [elapsed]); } catch (_:Dynamic) {}
				_inScriptUpdate = false;
				return;
			}
		}
		super.update(elapsed);
	}
}

@:keep
class VSliceFunkinGroup extends flixel.FlxSprite
{
	public var vsliceScript:Dynamic = null;
	var _inScriptUpdate:Bool = false;
	public var children:Null<Array<Dynamic>> = [];
	public var size(get, never):Int;
	public var length(get, never):Int;
	public var maxSize:Int = 0;
	public var customChildUpdate:Bool = false;
	public var preciseScale:Bool = true;
	public var preciseAngle:Bool = true;
	public var zIndex:Float = 0;

	public function new(?x:Float = 0, ?y:Float = 0, ?maxSize:Int = 0)
	{
		super(x != null ? x : 0.0, y != null ? y : 0.0);
		this.maxSize = (maxSize != null && maxSize > 0) ? maxSize : 0;
		makeGraphic(1, 1, 0x00000000);
		origin.set(0, 0);
	}

	inline function get_size():Int return (children != null) ? children.length : 0;
	inline function get_length():Int return get_size();

	public function add(child:Dynamic):Dynamic
	{
		if (child == null || children == null) return null;
		if (maxSize > 0 && children.length >= maxSize) return null;
		children.push(child);
		return child;
	}

	public function insert(child:Dynamic, index:Int):Dynamic
	{
		if (child == null || children == null || index < 0 || index > children.length) return null;
		if (maxSize > 0 && children.length >= maxSize) return null;
		children.insert(index, child);
		return child;
	}

	public function remove(child:Dynamic, splice:Bool = false):Dynamic
	{
		if (child == null || children == null) return null;
		var idx = children.indexOf(child);
		if (idx < 0) return null;
		if (splice) children.splice(idx, 1);
		else children[idx] = null;
		return child;
	}

	public function refresh():Void
	{
		if (children == null || children.length <= 1) return;
		children.sort(function(a:Dynamic, b:Dynamic):Int {
			var za:Float = 0.0;
			var zb:Float = 0.0;
			try { var ra:Dynamic = a != null ? Reflect.getProperty(a, 'zIndex') : null; if (ra != null) za = Std.parseFloat(Std.string(ra)); } catch (_:Dynamic) {}
			try { var rb:Dynamic = b != null ? Reflect.getProperty(b, 'zIndex') : null; if (rb != null) zb = Std.parseFloat(Std.string(rb)); } catch (_:Dynamic) {}
			if (Math.isNaN(za)) za = 0.0;
			if (Math.isNaN(zb)) zb = 0.0;
			return (za < zb) ? -1 : ((za > zb) ? 1 : 0);
		});
	}

	public function updateChildren():Void
	{
		if (customChildUpdate || children == null) return;
		var rad:Float = angle * (Math.PI / 180.0);
		var cos:Float = Math.cos(rad);
		var sin:Float = Math.sin(rad);
		for (raw in children)
		{
			if (raw == null || !Std.isOfType(raw, flixel.FlxSprite)) continue;
			var child:flixel.FlxSprite = cast raw;
			if (!child.exists || !child.active) continue;
			var vs:VSliceSprite = Std.isOfType(child, VSliceSprite) ? cast child : null;
			var lx:Float = (vs != null) ? vs.localX : 0.0;
			var ly:Float = (vs != null) ? vs.localY : 0.0;
			var la:Float = (vs != null) ? vs.localAngle : 0.0;
			var lAlpha:Float = (vs != null) ? vs.localAlpha : 1.0;
			var lVis:Bool = (vs != null) ? vs.localVisible : true;
			var lsx:Float = (vs != null && vs.localScale != null) ? vs.localScale.x : 1.0;
			var lsy:Float = (vs != null && vs.localScale != null) ? vs.localScale.y : 1.0;

			child.angle = angle + la;
			child.scale.x = scale.x * lsx;
			child.scale.y = scale.y * lsy;

			var dx:Float = lx;
			var dy:Float = ly;
			if (preciseScale || preciseAngle)
			{
				var bx:Float = origin.x - child.width * 0.5;
				var by:Float = origin.y - child.height * 0.5;
				var rx:Float = lx - origin.x + child.width * 0.5;
				var ry:Float = ly - origin.y + child.height * 0.5;
				if (preciseScale && !preciseAngle)
				{
					dx = bx + scale.x * rx;
					dy = by + scale.y * ry;
				}
				else if (preciseAngle && !preciseScale)
				{
					dx = bx + cos * rx - sin * ry;
					dy = by + cos * ry + sin * rx;
				}
				else
				{
					dx = bx + scale.x * cos * rx - scale.y * sin * ry;
					dy = by + scale.y * cos * ry + scale.x * sin * rx;
				}
			}
			child.x = x + dx;
			child.y = y + dy;
			child.alpha = alpha * lAlpha;
			child.visible = visible && lVis;
			if (cameras != null && child.cameras != cameras)
				child.cameras = cameras;
		}
	}

	override public function update(elapsed:Float):Void
	{
		if (!_inScriptUpdate && Std.isOfType(vsliceScript, psychlua.HScript))
		{
			var hs:psychlua.HScript = cast vsliceScript;
			if (hs.exists('update'))
			{
				_inScriptUpdate = true;
				try { hs.call('update', [elapsed]); } catch (_:Dynamic) {}
				_inScriptUpdate = false;
			}
		}
		super.update(elapsed);
		updateChildren();
		if (children != null)
		{
			for (raw in children)
			{
				if (raw != null && Std.isOfType(raw, flixel.FlxBasic))
				{
					var b:flixel.FlxBasic = cast raw;
					if (b.exists && b.active) b.update(elapsed);
				}
			}
		}
	}

	override public function draw():Void
	{
		if (!visible || alpha <= 0 || children == null) return;
		updateChildren();
		for (raw in children)
		{
			if (raw != null && Std.isOfType(raw, flixel.FlxBasic))
			{
				var b:flixel.FlxBasic = cast raw;
				if (b.exists && b.visible) b.draw();
			}
		}
	}

	override public function destroy():Void
	{
		if (children != null)
		{
			for (raw in children)
			{
				if (raw != null && Std.isOfType(raw, flixel.FlxBasic))
					try { (cast raw : flixel.FlxBasic).destroy(); } catch (_:Dynamic) {}
			}
			children = null;
		}
		super.destroy();
	}
}

@:keep
class VSliceIntervalShake
{
	var _timer:flixel.util.FlxTimer = null;
	var _obj:Dynamic = null;
	var _baseX:Float = 0;
	var _baseY:Float = 0;

	public function new() {}

	public function start(object:Dynamic, duration:Float = 0, interval:Float = 0.04, startIntensity:Float = 0.01, endIntensity:Float = 0.01, ?ease:Dynamic)
	{
		stop();
		if (object == null) return;
		_obj = object;
		try { _baseX = object.x; _baseY = object.y; } catch (_:Dynamic) { _baseX = 0; _baseY = 0; }
		var iv:Float = (interval > 0.001) ? interval : 0.04;
		var maxSteps:Int = (duration > 0) ? Math.ceil(duration / iv) : 0;
		var step = 0;
		_timer = new flixel.util.FlxTimer().start(iv, function(tmr:flixel.util.FlxTimer) {
			if (_obj == null) { tmr.cancel(); return; }
			step++;
			var p:Float = (maxSteps > 0) ? Math.min(1.0, step / maxSteps) : 0.0;
			var amp:Float = flixel.math.FlxMath.lerp(startIntensity, endIntensity, p) * 100.0;
			try
			{
				_obj.x = _baseX + flixel.FlxG.random.float(-amp, amp);
				_obj.y = _baseY + flixel.FlxG.random.float(-amp, amp);
			}
			catch (_:Dynamic) { tmr.cancel(); }
			if (maxSteps > 0 && step >= maxSteps)
				stop();
		}, maxSteps);
	}

	public function stop()
	{
		if (_timer != null) { try { _timer.cancel(); } catch (_:Dynamic) {} _timer = null; }
		if (_obj != null) { try { _obj.x = _baseX; _obj.y = _baseY; } catch (_:Dynamic) {} }
		_obj = null;
	}
}

@:keep
class VSliceAnimateAtlasInstance
{
	public var matrix:flixel.math.FlxMatrix = null;
	public var frame:Dynamic = null;
	public var visible:Bool = true;
	public function new() { matrix = new flixel.math.FlxMatrix(); }
}

@:keep
@:access(backend.VSliceSprite)
class VSliceAnimProxyCurAnim
{
	var _spr:VSliceSprite;
	public function new(spr:VSliceSprite) { _spr = spr; }

	public var name(get, never):String;
	function get_name():String
	{
		return (_spr != null && _spr._atlasCurAnim != null) ? _spr._atlasCurAnim : '';
	}

	public var curFrame(get, set):Int;
	function get_curFrame():Int
	{
		#if flxanimate
		if (_spr != null && _spr._atlasChild != null && _spr._atlasChild.anim != null)
			return _spr._atlasChild.anim.curFrame;
		#end
		return 0;
	}
	function set_curFrame(v:Int):Int
	{
		#if flxanimate
		if (_spr != null && _spr._atlasChild != null && _spr._atlasChild.anim != null)
			_spr._atlasChild.anim.curFrame = v;
		#end
		return v;
	}

	public var numFrames(get, never):Int;
	function get_numFrames():Int
	{
		#if flxanimate
		if (_spr != null && _spr._atlasChild != null && _spr._atlasChild.anim != null)
			return _spr._atlasChild.anim.length;
		#end
		return 0;
	}

	public var frameRate(get, set):Float;
	function get_frameRate():Float
	{
		#if flxanimate
		if (_spr != null && _spr._atlasChild != null && _spr._atlasChild.anim != null)
		{
			var fr:Float = _spr._atlasChild.anim.framerate;
			if (fr > 0) return fr;
			if (_spr._atlasChild.anim.metadata != null && _spr._atlasChild.anim.metadata.frameRate > 0)
				return _spr._atlasChild.anim.metadata.frameRate;
		}
		#end
		return 24.0;
	}
	function set_frameRate(v:Float):Float
	{
		#if flxanimate
		if (_spr != null && _spr._atlasChild != null && _spr._atlasChild.anim != null && v > 0)
			_spr._atlasChild.anim.framerate = v;
		#end
		return v;
	}

	public var paused(get, set):Bool;
	function get_paused():Bool
	{
		#if flxanimate
		if (_spr != null && _spr._atlasChild != null && _spr._atlasChild.anim != null)
			return !_spr._atlasChild.anim.isPlaying;
		#end
		return false;
	}
	function set_paused(v:Bool):Bool
	{
		#if flxanimate
		if (_spr != null && _spr._atlasChild != null && _spr._atlasChild.anim != null)
		{
			if (v) _spr._atlasChild.anim.pause();
			else _spr._atlasChild.anim.resume();
		}
		#end
		return v;
	}

	public var finished(get, never):Bool;
	function get_finished():Bool
	{
		#if flxanimate
		if (_spr != null && _spr._atlasChild != null && _spr._atlasChild.anim != null)
			return _spr._atlasChild.anim.finished;
		#end
		return true;
	}
}

@:keep
class VSliceAnimateFrame
{
	public var duration:Int = 1;
	public var layer:Dynamic;
	public var elements:Array<Dynamic> = [];
	public function new(?layer:Dynamic) { this.layer = layer; }
	public function add(el:Dynamic) { if (el != null) elements.push(el); }
	public function forEachElement(fn:Dynamic->Void)
	{
		if (fn == null) return;
		for (el in elements) fn(el);
	}
}

@:keep
class VSliceAnimateLayer
{
	public var frames:Array<Dynamic> = [];
	public var frameIndices:Array<Int> = [];
	public var timeline:Dynamic;
	public function new(?timeline:Dynamic) { this.timeline = timeline; }
	public function forEachFrame(fn:Dynamic->Void)
	{
		if (fn == null) return;
		for (fr in frames) fn(fr);
	}
}

@:keep
class VSliceAnimateTimeline
{
	public var parent:Dynamic = null;
	public var name:String = '';
	public var frameCount:Int = 0;
	public var layers:Array<Dynamic> = [];
	public var currentFrame:Int = 0;
	public var _bounds:flixel.math.FlxRect;
	public function new(?data:Dynamic = null, ?parent:Dynamic = null, ?name:String = '')
	{
		this.parent = parent;
		this.name = name != null ? name : '';
		this._bounds = flixel.math.FlxRect.get(0, 0, 2, 2);
	}
	public function getLayer(index:Int):Dynamic
	{
		return (index >= 0 && index < layers.length) ? layers[index] : null;
	}
	public function getWholeBounds(?includeFilters:Bool = false, ?rect:flixel.math.FlxRect):flixel.math.FlxRect
	{
		if (rect == null) rect = flixel.math.FlxRect.get(0, 0, 2, 2);
		else rect.set(_bounds.x, _bounds.y, Math.max(2, _bounds.width), Math.max(2, _bounds.height));
		return rect;
	}
	public function draw(camera:Dynamic, matrix:Dynamic, ?colorTransform:Dynamic, ?blendMode:Dynamic, ?antialiasing:Bool = false, ?shader:Dynamic) {}
}

@:keep
class VSliceAnimateSymbolItem
{
	public var name:String = '';
	public var timeline:VSliceAnimateTimeline;
	public function new(?name:String = '', ?ch:objects.Character = null)
	{
		this.name = name != null ? name : '';
		this.timeline = new VSliceAnimateTimeline(null, ch, this.name);
	}
}

@:keep
class VSliceAnimateLibraryShim
{
	public var owner:objects.Character = null;
	public function new(?owner:objects.Character = null) { this.owner = owner; }
	public function getSymbol(name:String):VSliceAnimateSymbolItem
	{
		var item = new VSliceAnimateSymbolItem(name, owner);
		#if flxanimate
		if (owner != null && owner.atlas != null && owner.atlas.anim != null && owner.atlas.anim.symbolDictionary != null
			&& name != null && owner.atlas.anim.symbolDictionary.exists(name))
		{
			var sym = owner.atlas.anim.symbolDictionary.get(name);
			if (sym != null && sym.length > 0)
				item.timeline.frameCount = sym.length;
			try
			{
				var b = flxanimate.PsychFlxAnimate.computeSymbolTimelineBoundsFor(owner.atlas, name, true);
				if (b != null)
				{
					item.timeline._bounds.set(b.x, b.y, Math.max(2, b.width), Math.max(2, b.height));
					b.put();
				}
			}
			catch (_:Dynamic) {}
		}
		#end
		return item;
	}
}

@:keep
class VSliceAnimateRenderTexture
{
	public var graphic:flixel.graphics.FlxGraphic = null;
	public var _bitmaps:{ public function clear():Void; } = { clear: function():Void {} };
	public var _currentBitmap:Dynamic = null;
	var _w:Int = 2;
	var _h:Int = 2;

	public function new(width:Int = 2, height:Int = 2)
	{
		init(width, height);
	}

	public function init(width:Int = 2, height:Int = 2)
	{
		_w = (width > 1) ? width : 2;
		_h = (height > 1) ? height : 2;
		var bmp = new openfl.display.BitmapData(_w, _h, true, 0x00000000);
		graphic = flixel.graphics.FlxGraphic.fromBitmapData(bmp, false, null, false);
		if (graphic != null)
			graphic.persist = false;
	}

	public function drawToCamera(fn:Dynamic->flixel.math.FlxMatrix->Void)
	{
		if (fn != null)
		{
			try { fn(flixel.FlxG.camera, new flixel.math.FlxMatrix()); } catch (_:Dynamic) {}
		}
	}

	public function render() {}
}

@:keep
class VSliceSpectralAnalyzerShim
{
	public var minDb:Float = -65;
	public var maxDb:Float = -25;
	public var maxFreq:Float = 22000;
	public var minFreq:Float = 10;
	public var fftN:Int = 256;
	var _barCount:Int = 7;

	public function new(?audioSource:Dynamic, barCount:Int = 7, ?q:Float = 0.1, ?r:Float = 40)
	{
		_barCount = barCount > 0 ? barCount : 7;
	}

	public function getLevels(?levels:Array<Dynamic>):Array<Dynamic>
	{
		if (levels != null && levels.length == _barCount)
			return levels;
		return [for (_ in 0..._barCount) {value: 0.0, peak: 0.0}];
	}
}

@:keep
class VSliceWindowUtil
{
	public static var preventClosing:Bool = false;
	public static var disableCrashHandler:Bool = false;

	public static function openURL(targetUrl:String)
	{
		if (targetUrl == null || targetUrl.length == 0) return;
		if (psychlua.HScript.isOnlineSandboxed()) return;
		try { backend.CoolUtil.browserLoad(targetUrl); } catch (_:Dynamic) {}
	}

	public static function showError(title:String, message:String)
	{
		trace('[WindowUtil.showError] ' + (title != null ? title : 'Error') + ': ' + (message != null ? message : ''));
		backend.DebugTrace.code('VS:WIN_ERR', (title != null ? title : 'Error') + ' | ' + (message != null ? message : ''));
	}

	public static function setWindowTitle(title:String)
	{
		try
		{
			if (lime.app.Application.current != null && lime.app.Application.current.window != null && title != null)
				lime.app.Application.current.window.title = title;
		}
		catch (_:Dynamic) {}
	}

	public static function resetWindowTitle()
	{
		setWindowTitle('Uli Engine');
	}

	public static function centerWindow() {}
	public static function initWindowEvents() {}
	public static function setWindowBorderColor(?color:Int = 0) {}
	public static function updateTitle() {}
}

@:keep
class VSliceScriptedSubState extends backend.MusicBeatSubstate
{
	public var vsliceScript:Dynamic = null;
	var _inScriptUpdate:Bool = false;

	override function get_camera():flixel.FlxCamera
		return (cameras != null && cameras.length > 0) ? cameras[0] : null;

	override function set_camera(v:flixel.FlxCamera):flixel.FlxCamera
	{
		cameras = (v != null) ? [v] : [];
		return v;
	}

	public function new()
	{
		super();
	}

	override public function update(elapsed:Float)
	{
		super.update(elapsed);
		if (vsliceScript != null && !_inScriptUpdate)
		{
			_inScriptUpdate = true;
			try
			{
				#if HSCRIPT_ALLOWED
				if (Std.isOfType(vsliceScript, psychlua.HScript))
				{
					var hs:psychlua.HScript = cast vsliceScript;
					if (hs.exists('onUpdate'))
						hs.call('onUpdate', [elapsed]);
					else if (hs.exists('update'))
						hs.call('update', [elapsed]);
				}
				#end
			}
			catch (e:Dynamic)
			{
				backend.DebugTrace.code('ERR:VS_SUB_UP', Std.string(e));
			}
			_inScriptUpdate = false;
		}
	}

	public function scriptGet(fieldName:String):Dynamic
	{
		#if HSCRIPT_ALLOWED
		if (Std.isOfType(vsliceScript, psychlua.HScript))
			return (cast vsliceScript : psychlua.HScript).get(fieldName);
		#end
		return null;
	}

	public function scriptSet(fieldName:String, value:Dynamic):Void
	{
		#if HSCRIPT_ALLOWED
		if (Std.isOfType(vsliceScript, psychlua.HScript))
			(cast vsliceScript : psychlua.HScript).set(fieldName, value);
		#end
	}

	public function scriptCall(funcToRun:String, ?args:Array<Dynamic>):Dynamic
	{
		#if HSCRIPT_ALLOWED
		if (Std.isOfType(vsliceScript, psychlua.HScript))
			return (cast vsliceScript : psychlua.HScript).scriptCall(funcToRun, args);
		#end
		return null;
	}

	override public function destroy()
	{
		#if HSCRIPT_ALLOWED
		if (Std.isOfType(vsliceScript, psychlua.HScript))
		{
			var hs:psychlua.HScript = cast vsliceScript;
			if (hs.exists('deadMusic'))
			{
				var dm:Dynamic = hs.get('deadMusic');
				if (Std.isOfType(dm, flixel.sound.FlxSound))
				{
					try { (cast dm : flixel.sound.FlxSound).stop(); } catch (_:Dynamic) {}
				}
			}
		}
		#end
		vsliceScript = null;
		super.destroy();
	}
}

@:keep
class VSliceStickerSubState extends flixel.FlxSubState
{
	public function new(?opts:Dynamic)
	{
		super();
		if (states.PlayState.isStoryMode)
			backend.MusicBeatState.switchState(new states.StoryMenuState());
		else
			backend.MusicBeatState.switchState(new states.FreeplayState());
	}
}

@:keep
class VSliceLevelRegistry
{
	static var _cacheModKey:String = null;
	static var _entries:Map<String, Dynamic> = new Map();

	static function ensureLoaded():Void
	{
		var key:String = (Mods.currentModDirectory != null ? Mods.currentModDirectory.trim() : '')
			+ '|' + (VSliceModCompat.activeVoiceTrackOverlayMod != null ? VSliceModCompat.activeVoiceTrackOverlayMod.trim() : '');
		if (_cacheModKey == key) return;
		_cacheModKey = key;
		_entries.clear();
		#if (MODS_ALLOWED && sys)
		for (root in VSliceModCompat.getVSliceScriptRoots())
		{
			for (sp in ['', 'shared/', 'preload/'])
			{
				for (lvlRel in ['data/levels', 'ui/story-mode/levels'])
				{
				var dir = root + sp + lvlRel;
				if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) continue;
				try
				{
					for (entry in Mods.readSortedDirectory(dir))
					{
						var low = entry.toLowerCase();
						if (!low.endsWith('.json')) continue;
						var id = entry.substr(0, entry.length - 5);
						if (id.length == 0 || _entries.exists(id)) continue;
						var full = dir + '/' + entry;
						if (FileSystem.isDirectory(full)) continue;
						try
						{
							var raw:Dynamic = haxe.Json.parse(File.getContent(full));
							if (raw == null) continue;
							var songsRaw:Dynamic = Reflect.field(raw, 'songs');
							var songs:Array<String> = [];
							if (Std.isOfType(songsRaw, Array))
							{
								for (s in (cast songsRaw : Array<Dynamic>))
									if (s != null) songs.push(Std.string(s));
							}
							var lvlName:String = (Reflect.field(raw, 'name') != null) ? Std.string(Reflect.field(raw, 'name')) : id;
							var visVal:Dynamic = Reflect.field(raw, 'visible');
							var isVis:Bool = (visVal == null) ? true : (visVal != false);
							_entries.set(id, {
								id: id,
								_data: raw,
								raw: raw,
								getSongs: function():Array<String> return songs.copy(),
								getName: function():String return lvlName,
								isVisible: function():Bool return isVis,
								getAssetPath: function():String {
									var ta:Dynamic = Reflect.field(raw, 'titleAsset');
									return ta != null ? Std.string(ta) : '';
								}
							});
						}
						catch (_:Dynamic) {}
					}
				}
				catch (_:Dynamic) {}
				}
			}
		}
		#end
	}

	public static function fetchEntry(?id:String, ?params:Dynamic):Dynamic
	{
		if (id == null || id.length == 0 || !VSliceModCompat.isActive()) return null;
		ensureLoaded();
		if (_entries.exists(id)) return _entries.get(id);
		var low = id.toLowerCase();
		for (k in _entries.keys())
			if (k.toLowerCase() == low) return _entries.get(k);
		return null;
	}

	public static function hasEntry(?id:String):Bool
	{
		return fetchEntry(id) != null;
	}

	public static function listEntryIds():Array<String>
	{
		if (!VSliceModCompat.isActive()) return [];
		ensureLoaded();
		var out:Array<String> = [];
		for (k in _entries.keys()) out.push(k);
		return out;
	}
}

@:keep
class VSliceCharacterRegistry
{
	public static var instance:VSliceCharacterRegistry = new VSliceCharacterRegistry();

	public function new() {}

	public function fetchEntry(id:String):objects.Character
	{
		if (id == null || id.trim().length == 0) return null;
		try
		{
			return new objects.Character(0, 0, id.trim(), false);
		}
		catch (e:Dynamic)
		{
			trace('[VSliceCharacterRegistry] fetchEntry failed for $id: $e');
		}
		return null;
	}

	public function hasEntry(id:String):Bool
	{
		if (id == null || id.trim().length == 0) return false;
		var clean = id.trim();
		#if (MODS_ALLOWED && sys)
		if (VSliceModCompat.findInActiveMods('data/characters/' + clean + '.json') != null) return true;
		if (VSliceModCompat.findInActiveMods('gameplay/characters/' + clean + '/' + clean + '.json') != null) return true;
		#end
		return false;
	}
}
