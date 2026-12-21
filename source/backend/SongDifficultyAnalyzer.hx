package backend;

import haxe.Json;
import flixel.math.FlxMath;
import lime.utils.Assets;
#if sys
import sys.FileSystem;
import sys.io.File;
import sys.thread.Mutex;
import sys.thread.Thread;
#end

using StringTools;

typedef SongChartStats =
{
	var stars:Float;
	var peakNps:Float;
	var avgNps:Float;
	var noteCount:Int;
	var holdCount:Int;
	var bpm:Float;
	var durationSec:Float;
	var scrollSpeed:Float;
	var keyCount:Int;
	var chordRatio:Float;
	var jackRatio:Float;
	var patternTag:String;
	var valid:Bool;
}

typedef StarTierInfo =
{
	var label:String;
	var color:Int;
}

private typedef StarCacheEntry =
{
	var sig:String;
	var s:Float;
	var pn:Float;
	var an:Float;
	var nc:Int;
	var hc:Int;
	var bpm:Float;
	var dur:Float;
	var spd:Float;
	var kc:Int;
	var cr:Float;
	var jr:Float;
	var tag:String;
}

private typedef AnalysisJob =
{
	var key:String;
	var modFolder:String;
	var songName:String;
	var songSlug:String;
	var diffName:String;
	var diffSlug:String;
	var diskPath:String;
	var metaPath:String;
	var rawText:String;
	var metaRawText:String;
	var sig:String;
	var priority:Int;
	var needsDiskResolve:Bool;
}

class SongDifficultyAnalyzer
{
	public static inline final CACHE_SCHEMA_VERSION:Int = 4;

	static var _cacheLoaded:Bool = false;
	static var _cacheDirty:Bool = false;
	static var _flushInProgress:Bool = false;
	static var _lastSaveStamp:Float = 0;

	static var _statsMap:Map<String, SongChartStats> = new Map();
	static var _sigMap:Map<String, String> = new Map();
	static var _queuedKeys:Map<String, Bool> = new Map();

	#if sys
	static var _mutex:Mutex = new Mutex();
	static var _workerStarted:Bool = false;
	static var _jobQueue:Array<AnalysisJob> = [];
	#end

	public static var pendingCount(get, never):Int;
	static function get_pendingCount():Int
	{
		#if sys
		_mutex.acquire();
		var n:Int = _jobQueue.length;
		_mutex.release();
		return n;
		#else
		return 0;
		#end
	}

	public static var completedRevision:Int = 0;

	public static inline function makeKey(modFolder:String, songName:String, diffName:String, ?voiceTrack:String = ''):String
	{
		var f:String = (modFolder != null) ? modFolder : '';
		var s:String = Paths.formatToSongPath(songName != null ? songName : '');
		var d:String = Paths.formatToSongPath(diffName != null ? diffName : 'normal');
		var vt:String = (voiceTrack != null) ? voiceTrack.trim().toLowerCase() : '';
		if (vt == 'default') vt = '';
		return vt.length > 0 ? '$f|$s|$d|$vt' : '$f|$s|$d';
	}

	public static function getTierInfo(stars:Float):StarTierInfo
	{
		if (stars < 2.2) return {label: 'CHILL', color: 0xFF4ADE80};
		if (stars < 4.5) return {label: 'NORMAL', color: 0xFF38BDF8};
		if (stars < 7.5) return {label: 'HARD', color: 0xFFFACC15};
		if (stars < 13.0) return {label: 'EXPERT', color: 0xFFF97316};
		if (stars < 25.0) return {label: 'INSANE', color: 0xFFF43F5E};
		if (stars < 50.0) return {label: 'EXTREME', color: 0xFFC084FC};
		return {label: 'IMPOSSIBLE', color: 0xFFE879F9};
	}

	public static function formatStars(stars:Float):String
	{
		if (stars < 0) return '--';
		var rounded = Math.round(stars * 100.0) / 100.0;
		var str = Std.string(rounded);
		var dot:Int = str.indexOf('.');
		if (dot < 0) return str + '.00';
		var dec:Int = str.length - dot - 1;
		if (dec == 1) return str + '0';
		if (dec > 2) return str.substr(0, dot + 3);
		return str;
	}

	public static function formatDuration(sec:Float):String
	{
		if (sec <= 0 || Math.isNaN(sec)) return '--:--';
		var total = Math.round(sec);
		var m = Std.int(total / 60);
		var s:Int = total % 60;
		var ms:String = (m < 10 ? '0' : '') + m;
		var ss:String = (s < 10 ? '0' : '') + s;
		return '$ms:$ss';
	}

	static function getCacheFilePath():String
	{
		return mobile.StorageUtil.getStorageDirectory() + 'starRatingsCache.json';
	}

	public static function ensureCacheLoaded()
	{
		if (_cacheLoaded) return;
		_cacheLoaded = true;
		#if sys
		var path:String = getCacheFilePath();
		try
		{
			if (!FileSystem.exists(path)) return;
			var raw = File.getContent(path);
			if (raw == null || raw.length < 4) return;
			var obj:Dynamic = Json.parse(raw);
			if (obj == null || Reflect.field(obj, 'v') != CACHE_SCHEMA_VERSION) return;
			var entries:Dynamic = Reflect.field(obj, 'entries');
			if (entries == null) return;
			_mutex.acquire();
			for (k in Reflect.fields(entries))
			{
				var e:StarCacheEntry = Reflect.field(entries, k);
				if (e == null) continue;
				_sigMap.set(k, e.sig != null ? e.sig : '');
				_statsMap.set(k, {
					stars: e.s,
					peakNps: e.pn,
					avgNps: e.an,
					noteCount: e.nc,
					holdCount: e.hc,
					bpm: e.bpm,
					durationSec: e.dur,
					scrollSpeed: e.spd,
					keyCount: e.kc > 0 ? e.kc : 4,
					chordRatio: e.cr,
					jackRatio: e.jr,
					patternTag: e.tag != null ? e.tag : 'Balanced',
					valid: e.s >= 0
				});
			}
			_mutex.release();
		}
		catch (_:Dynamic) {}
		#end
	}

	public static function flushCacheIfNeeded(force:Bool = false)
	{
		#if sys
		if (!_cacheDirty || _flushInProgress) return;
		var now:Float = haxe.Timer.stamp();
		if (!force && (now - _lastSaveStamp) < 10.0) return;
		_cacheDirty = false;
		_flushInProgress = true;
		_lastSaveStamp = now;

		// fast shallow snapshot under mutex (<0.5ms); serialize JSON off the main thread
		var items:Array<{k:String, sig:String, st:SongChartStats}> = [];
		_mutex.acquire();
		for (k => st in _statsMap)
		{
			if (st == null || !st.valid) continue;
			items.push({k: k, sig: _sigMap.exists(k) ? _sigMap.get(k) : '', st: st});
		}
		_mutex.release();

		var path:String = getCacheFilePath();
		Thread.create(() -> {
			try
			{
				var snapshot:Dynamic = {};
				for (it in items)
				{
					var st = it.st;
					var entry:StarCacheEntry = {
						sig: it.sig,
						s: st.stars,
						pn: st.peakNps,
						an: st.avgNps,
						nc: st.noteCount,
						hc: st.holdCount,
						bpm: st.bpm,
						dur: st.durationSec,
						spd: st.scrollSpeed,
						kc: st.keyCount,
						cr: st.chordRatio,
						jr: st.jackRatio,
						tag: st.patternTag
					};
					Reflect.setField(snapshot, it.k, entry);
				}
				var payload = Json.stringify({v: CACHE_SCHEMA_VERSION, entries: snapshot});
				snapshot = null;
				items = null;
				var tmp = path + '.tmp';
				File.saveContent(tmp, payload);
				payload = null;
				if (FileSystem.exists(path))
					try FileSystem.deleteFile(path) catch (_:Dynamic) {}
				FileSystem.rename(tmp, path);
			}
			catch (_:Dynamic) {}
			_flushInProgress = false;
		});
		#end
	}

	public static function getCached(modFolder:String, songName:String, diffName:String, ?voiceTrack:String = ''):SongChartStats
	{
		ensureCacheLoaded();
		var key:String = makeKey(modFolder, songName, diffName, voiceTrack);
		#if sys
		_mutex.acquire();
		var res:SongChartStats = _statsMap.get(key);
		_mutex.release();
		return res;
		#else
		return _statsMap.get(key);
		#end
	}

	public static function snapshotValidStars():Map<String, Float>
	{
		ensureCacheLoaded();
		var out:Map<String, Float> = new Map();
		#if sys
		_mutex.acquire();
		for (k => st in _statsMap)
		{
			if (st != null && st.valid)
				out.set(k, st.stars);
		}
		_mutex.release();
		#else
		for (k => st in _statsMap)
		{
			if (st != null && st.valid)
				out.set(k, st.stars);
		}
		#end
		return out;
	}

	public static function clearQueue()
	{
		#if sys
		_mutex.acquire();
		_jobQueue = [];
		_queuedKeys.clear();
		_mutex.release();
		#end
	}

	public static function requestAnalysis(modFolder:String, songName:String, diffName:String, highPriority:Bool = false, ?voiceTrack:String = ''):SongChartStats
	{
		ensureCacheLoaded();
		var cleanVt:String = (voiceTrack != null) ? voiceTrack.trim().toLowerCase() : '';
		if (cleanVt == 'default') cleanVt = '';
		var key:String = makeKey(modFolder, songName, diffName, cleanVt);

		#if sys
		_mutex.acquire();
		var existing:SongChartStats = _statsMap.get(key);
		var alreadyQueued:Bool = _queuedKeys.exists(key);
		_mutex.release();
		if (existing != null)
			return existing;
		if (alreadyQueued)
			return null;
		#else
		if (_statsMap.exists(key)) return _statsMap.get(key);
		#end

		var songSlug = Paths.formatToSongPath(songName);
		var diffSlug:String = Paths.formatToSongPath(diffName != null && diffName.length > 0 ? diffName : 'normal');
		var safeFolder:String = (modFolder != null) ? modFolder : '';

		#if sys
		// for mod songs on disk (default voice track only), never touch the filesystem on the main thread
		// (Eliminates 200+ sync syscalls/frame when sorting 1000+ songs in Freeplay)
		if (safeFolder.length > 0 && cleanVt.length == 0)
		{
			var modJob:AnalysisJob = {
				key: key,
				modFolder: safeFolder,
				songName: songName != null ? songName : '',
				songSlug: songSlug,
				diffName: diffName != null ? diffName : '',
				diffSlug: diffSlug,
				diskPath: null,
				metaPath: null,
				rawText: null,
				metaRawText: null,
				sig: '',
				priority: highPriority ? 1 : 0,
				needsDiskResolve: true
			};
			_mutex.acquire();
			if (_statsMap.exists(key) || _queuedKeys.exists(key))
			{
				var cur = _statsMap.get(key);
				_mutex.release();
				return cur;
			}
			_queuedKeys.set(key, true);
			if (highPriority)
				_jobQueue.unshift(modJob);
			else
				_jobQueue.push(modJob);
			ensureWorkerStartedLocked();
			_mutex.release();
			return null;
		}
		#end

		var resolved = resolveChartSource(safeFolder, songName, songSlug, diffName, diffSlug, cleanVt);

		if (resolved.diskPath == null && resolved.rawText == null)
		{
			// store a invalid placeholder so we don't rescan missing charts endlessly
			var emptyStats = makeInvalidStats();
			#if sys
			_mutex.acquire();
			_statsMap.set(key, emptyStats);
			_mutex.release();
			#else
			_statsMap.set(key, emptyStats);
			#end
			return emptyStats;
		}

		#if sys
		var job:AnalysisJob = {
			key: key,
			modFolder: safeFolder,
			songName: songName != null ? songName : '',
			songSlug: songSlug,
			diffName: diffName != null ? diffName : '',
			diffSlug: diffSlug,
			diskPath: resolved.diskPath,
			metaPath: resolved.metaPath,
			rawText: resolved.rawText,
			metaRawText: resolved.metaRawText,
			sig: resolved.sig,
			priority: highPriority ? 1 : 0,
			needsDiskResolve: false
		};

		_mutex.acquire();
		if (_statsMap.exists(key) || _queuedKeys.exists(key))
		{
			var cur = _statsMap.get(key);
			_mutex.release();
			return cur;
		}
		_queuedKeys.set(key, true);
		if (highPriority)
			_jobQueue.unshift(job);
		else
			_jobQueue.push(job);
		ensureWorkerStartedLocked();
		_mutex.release();
		return null;
		#else
		var computed = analyzeRawText(resolved.rawText, resolved.metaRawText, diffSlug);
		_statsMap.set(key, computed);
		completedRevision++;
		return computed;
		#end
	}

	#if sys
	static inline final FAST_SCAN_THRESHOLD_BYTES:Int = 196608; // linear scan avoids allocating a full JSON DOM for every chart
	static inline final HARD_MAX_CHART_BYTES:Int = 20 * 1024 * 1024; // 20 MB absolute safety cap

	static function ensureWorkerStartedLocked()
	{
		if (_workerStarted) return;
		_workerStarted = true;
		Thread.create(() -> {
			var jobsSinceGc = 0;
			var jobsSinceCompact = 0;
			while (true)
			{
				var job:AnalysisJob = null;
				_mutex.acquire();
				if (_jobQueue.length > 0)
					job = _jobQueue.shift();
				_mutex.release();

				if (job == null)
				{
					if (jobsSinceGc > 0)
					{
						jobsSinceGc = 0;
						#if cpp cpp.vm.Gc.run(false); #end
					}
					Sys.sleep(0.03);
					continue;
				}

				var stats:SongChartStats = null;
				var sig:String = job.sig;
				var wasLarge = false;
				var wasBg = (job.priority == 0);
				try
				{
					var diskPath:String = job.diskPath;
					var metaPath:String = job.metaPath;
					if (job.needsDiskResolve && diskPath == null)
					{
						var rDisk = resolveModChartOnDisk(job.modFolder, job.songName, job.songSlug, job.diffName, job.diffSlug);
						diskPath = rDisk.diskPath;
						metaPath = rDisk.metaPath;
					}

					var raw:String = job.rawText;
					var metaRaw:String = job.metaRawText;
					var fileSize:Int = (raw != null) ? raw.length : 0;
					if (raw == null && diskPath != null && FileSystem.exists(diskPath))
					{
						var st = FileSystem.stat(diskPath);
						fileSize = st.size;
						sig = '${st.size}_${Math.round(st.mtime.getTime() / 1000.0)}';
						if (fileSize <= HARD_MAX_CHART_BYTES)
							raw = File.getContent(diskPath);
					}
					if (metaRaw == null && metaPath != null && FileSystem.exists(metaPath))
					{
						var mst = FileSystem.stat(metaPath);
						if (mst.size <= 524288)
							metaRaw = File.getContent(metaPath);
					}

					if (raw != null && raw.length > 2)
					{
						if (fileSize >= FAST_SCAN_THRESHOLD_BYTES)
						{
							wasLarge = true;
							stats = analyzeLargePsychChartFast(raw);
							if ((stats == null || !stats.valid) && fileSize <= 6 * 1024 * 1024)
								stats = analyzeRawText(raw, metaRaw, job.diffSlug);
						}
						else
						{
							if (fileSize >= 524288) wasLarge = true;
							stats = analyzeRawText(raw, metaRaw, job.diffSlug);
						}
					}
					raw = null;
					metaRaw = null;
				}
				catch (_:Dynamic)
				{
					stats = null;
				}

				if (stats == null)
					stats = makeInvalidStats();

				var doneKey:String = job.key;
				job.rawText = null;
				job.metaRawText = null;
				job = null;

				_mutex.acquire();
				_statsMap.set(doneKey, stats);
				if (sig != null && sig.length > 0)
					_sigMap.set(doneKey, sig);
				_queuedKeys.remove(doneKey);
				if (stats.valid)
					_cacheDirty = true;
				completedRevision++;
				_mutex.release();

				// avoid growing the heap while scanning large song lists
				jobsSinceGc++;
				jobsSinceCompact++;
				#if cpp
				if (wasLarge || jobsSinceCompact >= 20)
				{
					jobsSinceGc = 0;
					jobsSinceCompact = 0;
					cpp.vm.Gc.run(true);
					cpp.vm.Gc.compact();
				}
				else if (jobsSinceGc >= 8)
				{
					jobsSinceGc = 0;
					cpp.vm.Gc.run(false);
				}
				#end
				if (wasBg)
					Sys.sleep(0.004);
			}
		});
	}

	static function resolveModChartOnDisk(modFolder:String, songName:String, songSlug:String, diffName:String, diffSlug:String):{diskPath:String, metaPath:String}
	{
		var out = {diskPath: (null:String), metaPath: (null:String)};
		if (modFolder == null || modFolder.length == 0) return out;
		var modRoot:String = mobile.StorageUtil.getModsDirectory() + modFolder;
		if (!FileSystem.exists(modRoot) || !FileSystem.isDirectory(modRoot)) return out;

		try
		{
			// standard Psych mod chart
			var slugs:Array<String> = [songSlug];
			var rawLegacy:String = (songName != null) ? songName.trim().toLowerCase().replace(' ', '-') : '';
			if (rawLegacy.length > 0 && rawLegacy != songSlug && !slugs.contains(rawLegacy))
				slugs.push(rawLegacy);
			if (songSlug == 'dad-battle') slugs.push('dadbattle');
			else if (songSlug == 'dadbattle') slugs.push('dad-battle');

			for (sl in slugs)
			{
				var cands:Array<String> = (diffSlug == 'normal' || diffSlug.length == 0)
					? [sl, '$sl-normal']
					: ['$sl-$diffSlug'];
				for (c in cands)
				{
					var p = '$modRoot/data/$sl/$c.json';
					if (FileSystem.exists(p) && !FileSystem.isDirectory(p))
					{
						out.diskPath = p;
						return out;
					}
				}
			}

			// Codename engine (songs/<song>/charts/<diff>.json or content/<pack>/songs/...)
			if (backend.CNECompact.isActive())
			{
				var cneSongDirs:Array<String> = [];
				function pushCneDir(d:String)
				{
					if (d != null && d.length > 0 && !cneSongDirs.contains(d) && FileSystem.exists(d) && FileSystem.isDirectory(d))
						cneSongDirs.push(d);
				}
				pushCneDir('$modRoot/songs/$songName');
				pushCneDir('$modRoot/songs/$songSlug');

				var contentRoot = '$modRoot/content';
				if (FileSystem.exists(contentRoot) && FileSystem.isDirectory(contentRoot))
				{
					var wantLow = songName.toLowerCase();
					var wantSlug = songSlug.toLowerCase();
					for (packDir in FileSystem.readDirectory(contentRoot))
					{
						var packSongs = '$contentRoot/$packDir/songs';
						if (!FileSystem.exists(packSongs) || !FileSystem.isDirectory(packSongs)) continue;
						pushCneDir('$packSongs/$songName');
						pushCneDir('$packSongs/$songSlug');
						if (cneSongDirs.length == 0)
						{
							for (ent in FileSystem.readDirectory(packSongs))
							{
								var elow = ent.toLowerCase();
								if (elow == wantLow || Paths.formatToSongPath(ent) == wantSlug)
								{
									pushCneDir('$packSongs/$ent');
									break;
								}
							}
						}
					}
				}
				if (cneSongDirs.length == 0 && FileSystem.exists('$modRoot/songs') && FileSystem.isDirectory('$modRoot/songs'))
				{
					var wantLow = songName.toLowerCase();
					var wantSlug = songSlug.toLowerCase();
					for (ent in FileSystem.readDirectory('$modRoot/songs'))
					{
						var elow = ent.toLowerCase();
						if (elow == wantLow || Paths.formatToSongPath(ent) == wantSlug)
						{
							pushCneDir('$modRoot/songs/$ent');
							break;
						}
					}
				}

				for (sDir in cneSongDirs)
				{
					var chartsDir = '$sDir/charts';
					if (!FileSystem.exists(chartsDir) || !FileSystem.isDirectory(chartsDir)) continue;
					var chosenChart:String = null;
					var directCands:Array<String> = [
						'$chartsDir/$diffSlug.json',
						'$chartsDir/${diffName.toLowerCase()}.json'
					];
					for (p in directCands)
					{
						if (FileSystem.exists(p) && !FileSystem.isDirectory(p))
						{
							chosenChart = p;
							break;
						}
					}
					if (chosenChart == null)
					{
						var wantDiffLow = diffSlug.toLowerCase();
						for (cf in FileSystem.readDirectory(chartsDir))
						{
							var clow = cf.toLowerCase();
							if (!clow.endsWith('.json')) continue;
							var fullP = '$chartsDir/$cf';
							if (FileSystem.isDirectory(fullP)) continue;
							if (clow == '$wantDiffLow.json' || Paths.formatToSongPath(clow.substr(0, clow.length - 5)) == wantDiffLow)
							{
								chosenChart = fullP;
								break;
							}
						}
					}
					if (chosenChart != null)
					{
						out.diskPath = chosenChart;
						var metaCand = '$sDir/meta.json';
						if (FileSystem.exists(metaCand)) out.metaPath = metaCand;
						return out;
					}
				}
			}

			// V-Slice chart (data/songs/<slug>/<slug>-chart.json, erect variant, or mod-prefixed folder e.g. dpz_wocky)
			if (backend.VSliceModCompat.isActive())
			{
				var isErectVar = (diffSlug == 'erect' || diffSlug == 'nightmare');
				var vsFolderInfo = findVSliceSongFolderOnDisk(modRoot, songSlug);
				var vsDirBase:String = (vsFolderInfo != null) ? vsFolderInfo.dir : null;
				var vsName:String = (vsFolderInfo != null) ? vsFolderInfo.name : songSlug;
				var vsDirs:Array<String> = (vsDirBase != null)
					? [vsDirBase]
					: ['$modRoot/data/songs/$songSlug', '$modRoot/shared/data/songs/$songSlug', '$modRoot/preload/data/songs/$songSlug'];
				for (dir in vsDirs)
				{
					var chartFile = isErectVar ? '$vsName-chart-erect.json' : '$vsName-chart.json';
					var metaFile = isErectVar ? '$vsName-metadata-erect.json' : '$vsName-metadata.json';
					for (vp in ['$dir/$chartFile', '$dir/$vsName-chart.json'])
					{
						if (FileSystem.exists(vp) && !FileSystem.isDirectory(vp))
						{
							out.diskPath = vp;
							if (FileSystem.exists('$dir/$metaFile')) out.metaPath = '$dir/$metaFile';
							else if (FileSystem.exists('$dir/$vsName-metadata.json')) out.metaPath = '$dir/$vsName-metadata.json';
							return out;
						}
					}
				}
			}

			// case-insensitive & punctuated-folder fallback inside mods/<mod>/data/<songSlug>/
			var scanDirs:Array<String> = [];
			for (sl in slugs)
			{
				var dp = '$modRoot/data/$sl';
				if (FileSystem.exists(dp) && FileSystem.isDirectory(dp) && !scanDirs.contains(dp))
					scanDirs.push(dp);
			}
			var dataRootDir = '$modRoot/data';
			if (scanDirs.length == 0 && FileSystem.exists(dataRootDir) && FileSystem.isDirectory(dataRootDir))
			{
				for (dirEnt in FileSystem.readDirectory(dataRootDir))
				{
					if (Paths.formatToSongPath(dirEnt) == songSlug)
					{
						var dp = '$dataRootDir/$dirEnt';
						if (FileSystem.isDirectory(dp) && !scanDirs.contains(dp))
							scanDirs.push(dp);
					}
				}
			}
			for (folderPath in scanDirs)
			{
				var dirBase = folderPath.substr(folderPath.lastIndexOf('/') + 1).toLowerCase();
				var isNorm = (diffSlug == 'normal' || diffSlug.length == 0);
				var wantName1 = isNorm ? '$songSlug.json' : '$songSlug-$diffSlug.json';
				var wantName1b = isNorm ? '$dirBase.json' : '$dirBase-$diffSlug.json';
				var wantName2 = isNorm ? '$songSlug-normal.json' : '$diffSlug.json';
				var fallbackAny:String = null;
				var chartJsonCount = 0;
				for (entry in FileSystem.readDirectory(folderPath))
				{
					var low = entry.toLowerCase();
					if (!low.endsWith('.json')) continue;
					if (low == 'events.json' || low.startsWith('events-') || low == 'picospeaker.json'
						|| low.startsWith('dialogue') || low.startsWith('metadata') || low.endsWith('-metadata.json'))
						continue;
					var full = folderPath + '/' + entry;
					if (FileSystem.isDirectory(full)) continue;
					chartJsonCount++;
					if (low == wantName1 || low == wantName1b || low == wantName2
						|| Paths.formatToSongPath(low.substr(0, low.length - 5)) == wantName1.substr(0, wantName1.length - 5))
					{
						out.diskPath = full;
						return out;
					}
					if (fallbackAny == null) fallbackAny = full;
				}
				// only use single-file fallback when there's just 1 chart JSON in the song folder
				if (fallbackAny != null && (chartJsonCount == 1 || isNorm))
				{
					out.diskPath = fallbackAny;
					return out;
				}
			}
		}
		catch (_:Dynamic) {}
		return out;
	}

	static function findVSliceSongFolderOnDisk(modRoot:String, songSlug:String):{dir:String, name:String}
	{
		if (modRoot == null || modRoot.length == 0 || songSlug == null || songSlug.length == 0) return null;
		var slugLow = songSlug.toLowerCase();
		var slugCompact = slugLow.replace('-', '').replace('_', '');
		for (sp in ['', 'shared/', 'preload/'])
		{
			var songsDir = '$modRoot/${sp}data/songs';
			if (!FileSystem.exists(songsDir) || !FileSystem.isDirectory(songsDir)) continue;
			var exact = '$songsDir/$songSlug';
			if (FileSystem.exists(exact) && FileSystem.isDirectory(exact))
				return {dir: exact, name: songSlug};
			try
			{
				for (entry in FileSystem.readDirectory(songsDir))
				{
					var ePath = '$songsDir/$entry';
					if (!FileSystem.isDirectory(ePath)) continue;
					var el = entry.toLowerCase();
					if (el == slugLow || Paths.formatToSongPath(entry) == slugLow
						|| el.endsWith('_' + slugLow) || el.endsWith('-' + slugLow)
						|| el.replace('-', '').replace('_', '') == slugCompact)
					{
						return {dir: ePath, name: entry};
					}
				}
			}
			catch (_:Dynamic) {}
		}
		return null;
	}

	static function analyzeLargePsychChartFast(raw:String):SongChartStats
	{
		if (raw == null || raw.length < 16) return null;
		if (raw.indexOf('"sectionNotes"') < 0) return null;

		var len:Int = raw.length;
		var bpm = 120.0;
		var scrollSpeed = 2.0;
		var keyCount = 4;
		var isPsychV1 = (raw.indexOf('"psych_v1') >= 0);

		function extractNumberField(field:String, fallback:Float):Float
		{
			var idx:Int = raw.indexOf('"$field"');
			if (idx < 0) return fallback;
			var c:Int = raw.indexOf(':', idx + field.length + 2);
			if (c < 0) return fallback;
			c++;
			while (c < len)
			{
				var ch:Int = StringTools.fastCodeAt(raw, c);
				if (ch == 32 || ch == 9 || ch == 10 || ch == 13) c++;
				else break;
			}
			var start:Int = c;
			while (c < len)
			{
				var ch:Int = StringTools.fastCodeAt(raw, c);
				if ((ch >= 48 && ch <= 57) || ch == 46 || ch == 45 || ch == 43 || ch == 101 || ch == 69) c++;
				else break;
			}
			if (c > start)
			{
				var v:Float = Std.parseFloat(raw.substr(start, c - start));
				if (!Math.isNaN(v) && Math.isFinite(v)) return v;
			}
			return fallback;
		}

		bpm = extractNumberField('bpm', 120.0);
		scrollSpeed = extractNumberField('speed', 2.0);
		var maniaVal = Std.int(extractNumberField('mania', -1));
		var kcRaw:Int = (maniaVal >= 0) ? -1 : Std.int(extractNumberField('keyCount', -1));
		if (maniaVal < 0 && kcRaw <= 0)
			kcRaw = Std.int(extractNumberField('keys', -1));
		if (maniaVal < 0 && kcRaw <= 0)
			kcRaw = Std.int(extractNumberField('ammo', -1));

		var rawTimes:Array<Float> = [];
		var rawLanes:Array<Int> = [];
		var rawHolds:Array<Float> = [];
		var rawMustHits:Array<Bool> = [];
		var maxRawLane = -1;

		var pos = 0;
		while (pos < len)
		{
			var snIdx:Int = raw.indexOf('"sectionNotes"', pos);
			if (snIdx < 0) break;

			var arrStart:Int = raw.indexOf('[', snIdx + 14);
			if (arrStart < 0) break;

			// find matching end of sectionNotes array (depth == 0)
			var depth = 0;
			var arrEnd:Int = arrStart;
			var inStr = false;
			var esc = false;
			var scan:Int = arrStart;
			while (scan < len)
			{
				var ch:Int = StringTools.fastCodeAt(raw, scan);
				if (inStr)
				{
					if (esc) esc = false;
					else if (ch == 92) esc = true;
					else if (ch == 34) inStr = false;
				}
				else
				{
					if (ch == 34) inStr = true;
					else if (ch == 91) depth++;
					else if (ch == 93)
					{
						depth--;
						if (depth == 0) { arrEnd = scan; break; }
					}
				}
				scan++;
			}
			if (arrEnd <= arrStart) { pos = snIdx + 14; continue; }

			// (never cross { or } into an adjacent section, e.g. charts storing all notes in sec0)
			var mustHit = true;
			if (!isPsychV1)
			{
				var secOpen:Int = raw.lastIndexOf('{', snIdx);
				var secClose:Int = raw.indexOf('}', arrEnd);
				var winStart:Int = (secOpen >= 0) ? secOpen : (snIdx > 400 ? (snIdx - 400) : 0);
				var winEnd:Int = (secClose >= 0) ? secClose : ((arrEnd + 400 < len) ? (arrEnd + 400) : len);
				var mhIdx:Int = raw.lastIndexOf('"mustHitSection"', snIdx);
				if (mhIdx < winStart)
				{
					var mhAfter:Int = raw.indexOf('"mustHitSection"', arrEnd);
					mhIdx = (mhAfter >= 0 && mhAfter <= winEnd) ? mhAfter : -1;
				}
				if (mhIdx >= winStart && mhIdx <= winEnd)
				{
					var mc:Int = raw.indexOf(':', mhIdx + 16);
					if (mc > 0 && mc < winEnd)
					{
						var sliceLen:Int = (mc + 11 <= len) ? 10 : (len - mc - 1);
						var slice = raw.substr(mc + 1, sliceLen).trim().toLowerCase();
						mustHit = slice.startsWith('true');
					}
				}
			}

			var p:Int = arrStart + 1;
			while (p < arrEnd)
			{
				var lb:Int = raw.indexOf('[', p);
				if (lb < 0 || lb >= arrEnd) break;
				var rb:Int = raw.indexOf(']', lb + 1);
				if (rb < 0 || rb > arrEnd) break;
				p = rb + 1;

				var item = raw.substr(lb + 1, rb - lb - 1);
				var c1:Int = item.indexOf(',');
				if (c1 < 0) continue;
				var t:Float = Std.parseFloat(item.substr(0, c1).trim());
				var c2:Int = item.indexOf(',', c1 + 1);
				var laneStr:String = (c2 >= 0) ? item.substr(c1 + 1, c2 - c1 - 1) : item.substr(c1 + 1);
				var parsedLane:Null<Int> = Std.parseInt(laneStr.trim());
				if (Math.isNaN(t) || t < 0 || parsedLane == null || parsedLane < 0) continue;
				var rawLane:Int = parsedLane;

				var sLen = 0.0;
				if (c2 >= 0)
				{
					var c3:Int = item.indexOf(',', c2 + 1);
					var holdStr:String = (c3 >= 0) ? item.substr(c2 + 1, c3 - c2 - 1) : item.substr(c2 + 1);
					var parsedH:Float = Std.parseFloat(holdStr.trim());
					if (!Math.isNaN(parsedH) && parsedH > 0) sLen = parsedH;
					if (c3 >= 0)
					{
						var ntLow = item.substr(c3 + 1).toLowerCase();
						if (ntLow.indexOf('hurt') >= 0 || ntLow.indexOf('mine') >= 0 || ntLow.indexOf('death') >= 0)
							continue;
					}
				}

				if (rawLane > maxRawLane) maxRawLane = rawLane;
				rawTimes.push(t);
				rawLanes.push(rawLane);
				rawHolds.push(sLen);
				rawMustHits.push(mustHit);
			}

			pos = arrEnd + 1;
		}

		if (rawTimes.length == 0) return null;

		var minKeysFromNotes:Int = (maxRawLane >= 0) ? Std.int(Math.min(18, Math.floor(maxRawLane / 2) + 1)) : 4;
		if (maniaVal >= 0)
		{
			var mk:Int = maniaVal + 1;
			keyCount = (maxRawLane >= mk * 2) ? Std.int(Math.max(mk, minKeysFromNotes)) : mk;
		}
		else if (kcRaw > 0)
		{
			// distinguish 1-based keyCount (e.g. keyCount=4 -> 4K, lanes 0..7) from
			// 0-based Leather/EK keyCount (e.g. keyCount=3 -> 4K, lanes 0..7 where maxRawLane >= 2*3)
			keyCount = (maxRawLane >= kcRaw * 2) ? Std.int(Math.max(kcRaw + 1, minKeysFromNotes)) : kcRaw;
		}
		else
		{
			keyCount = (maxRawLane >= 8) ? minKeysFromNotes : 4;
		}
		if (keyCount < 1 || keyCount > 18) keyCount = 4;

		var times:Array<Float> = [];
		var lanes:Array<Int> = [];
		var holds:Array<Float> = [];
		for (ri in 0...rawTimes.length)
		{
			var rl:Int = rawLanes[ri];
			var mh:Bool = rawMustHits[ri];
			var isPlayerNote:Bool = isPsychV1
				? (rl < keyCount)
				: ((rl < keyCount) ? mh : !mh);
			if (!isPlayerNote) continue;
			times.push(rawTimes[ri]);
			lanes.push(rl % keyCount);
			holds.push(rawHolds[ri]);
		}

		if (times.length == 0) return null;
		return computeStatsFromStream(times, lanes, holds, bpm, scrollSpeed, keyCount);
	}
	#end

	static function resolveChartSource(modFolder:String, songName:String, songSlug:String, diffName:String, diffSlug:String, ?voiceTrack:String = ''):{
		diskPath:String,
		metaPath:String,
		rawText:String,
		metaRawText:String,
		sig:String
	}
	{
		var out = {
			diskPath: (null:String),
			metaPath: (null:String),
			rawText: (null:String),
			metaRawText: (null:String),
			sig: ''
		};

		var prevMod:String = Mods.currentModDirectory;
		Mods.currentModDirectory = modFolder;

		try
		{
			// Codename engine mod chart on disk (songs/<song>/charts/<diff>.json)
			#if sys
			if (modFolder.length > 0 && backend.CNECompact.isActive())
			{
				var cneEntry = backend.CNECompact.getSongEntry(modFolder, songName);
				var modRoot:String = Paths.mods(modFolder);
				var cneSongDirs:Array<String> = [];
				inline function pushCneDir(d:String)
				{
					if (d != null && d.length > 0 && !cneSongDirs.contains(d) && FileSystem.exists(d) && FileSystem.isDirectory(d))
						cneSongDirs.push(d);
				}
				if (cneEntry != null && cneEntry.rawName != null && cneEntry.rawName.length > 0)
					pushCneDir('$modRoot/songs/${cneEntry.rawName}');
				pushCneDir('$modRoot/songs/$songName');
				pushCneDir('$modRoot/songs/$songSlug');

				var contentRoot = '$modRoot/content';
				if (FileSystem.exists(contentRoot) && FileSystem.isDirectory(contentRoot))
				{
					try
					{
						var wantLow = songName.toLowerCase();
						var wantSlug = songSlug.toLowerCase();
						var rawCne:String = (cneEntry != null && cneEntry.rawName != null) ? cneEntry.rawName : '';
						for (packDir in FileSystem.readDirectory(contentRoot))
						{
							var packSongs = '$contentRoot/$packDir/songs';
							if (!FileSystem.exists(packSongs) || !FileSystem.isDirectory(packSongs)) continue;
							if (rawCne.length > 0) pushCneDir('$packSongs/$rawCne');
							pushCneDir('$packSongs/$songName');
							pushCneDir('$packSongs/$songSlug');
							if (cneSongDirs.length == 0)
							{
								for (ent in FileSystem.readDirectory(packSongs))
								{
									var elow = ent.toLowerCase();
									if (elow == wantLow || Paths.formatToSongPath(ent) == wantSlug)
									{
										pushCneDir('$packSongs/$ent');
										break;
									}
								}
							}
						}
					}
					catch (_:Dynamic) {}
				}

				if (cneSongDirs.length == 0 && FileSystem.exists('$modRoot/songs') && FileSystem.isDirectory('$modRoot/songs'))
				{
					var wantLow = songName.toLowerCase();
					var wantSlug = songSlug.toLowerCase();
					try
					{
						for (ent in FileSystem.readDirectory('$modRoot/songs'))
						{
							var elow = ent.toLowerCase();
							if (elow == wantLow || Paths.formatToSongPath(ent) == wantSlug)
							{
								pushCneDir('$modRoot/songs/$ent');
								break;
							}
						}
					}
					catch (_:Dynamic) {}
				}

				for (sDir in cneSongDirs)
				{
					var chartsDir = '$sDir/charts';
					if (!FileSystem.exists(chartsDir) || !FileSystem.isDirectory(chartsDir)) continue;
					var chosenChart:String = null;
					var directCands:Array<String> = [
						'$chartsDir/$diffSlug.json',
						'$chartsDir/${diffName.toLowerCase()}.json',
						'$chartsDir/hard.json',
						'$chartsDir/normal.json',
						'$chartsDir/easy.json'
					];
					for (p in directCands)
					{
						if (FileSystem.exists(p) && !FileSystem.isDirectory(p))
						{
							chosenChart = p;
							break;
						}
					}
					if (chosenChart == null)
					{
						try
						{
							var wantDiffLow = diffSlug.toLowerCase();
							var firstJson:String = null;
							for (cf in FileSystem.readDirectory(chartsDir))
							{
								var clow = cf.toLowerCase();
								if (!clow.endsWith('.json')) continue;
								var fullP = '$chartsDir/$cf';
								if (FileSystem.isDirectory(fullP)) continue;
								if (firstJson == null) firstJson = fullP;
								if (clow == '$wantDiffLow.json' || Paths.formatToSongPath(clow.substr(0, clow.length - 5)) == wantDiffLow)
								{
									chosenChart = fullP;
									break;
								}
							}
							if (chosenChart == null) chosenChart = firstJson;
						}
						catch (_:Dynamic) {}
					}
					if (chosenChart != null)
					{
						out.diskPath = chosenChart;
						var metaCand = '$sDir/meta.json';
						if (FileSystem.exists(metaCand)) out.metaPath = metaCand;
						Mods.currentModDirectory = prevMod;
						return out;
					}
				}
			}
			#end

			// standard Psych / mod / embedded asset chart candidates
			var cleanVt:String = (voiceTrack != null) ? voiceTrack.trim().toLowerCase() : '';
			if (cleanVt == 'default') cleanVt = '';
			var diffForm:String = (diffSlug == 'normal' || diffSlug.length == 0) ? songSlug : '$songSlug-$diffSlug';
			var slugs:Array<String> = [songSlug];
			if (songSlug == 'dad-battle') slugs.push('dadbattle');
			else if (songSlug == 'dadbattle') slugs.push('dad-battle');

			// if a voice track / V-Slice variation is active, resolve it first
			if (cleanVt.length > 0)
			{
				#if (MODS_ALLOWED && sys)
				if (backend.VSliceModCompat.isActive())
				{
					var ovMod:String = backend.VSliceModCompat.activeVoiceTrackOverlayMod;
					if (ovMod != null && ovMod.length > 0)
					{
						var ovRoot:String = mobile.StorageUtil.getModsDirectory() + ovMod;
						for (sp in ['', '/shared', '/preload'])
						{
							for (sl in slugs)
							{
								var cp = '$ovRoot$sp/data/songs/$sl/$sl-chart-$cleanVt.json';
								if (FileSystem.exists(cp) && !FileSystem.isDirectory(cp))
								{
									out.diskPath = cp;
									var mp = '$ovRoot$sp/data/songs/$sl/$sl-metadata-$cleanVt.json';
									if (FileSystem.exists(mp)) out.metaPath = mp;
									Mods.currentModDirectory = prevMod;
									return out;
								}
							}
						}
					}
				}
				#end
				for (sl in slugs)
				{
					var vtCands:Array<String> = (diffSlug == 'normal' || diffSlug.length == 0)
						? ['$sl-$cleanVt', '$sl-$cleanVt-normal', '$sl-$cleanVt-hard']
						: ['$sl-$cleanVt-$diffSlug', '$sl-$cleanVt', '$sl-$cleanVt-hard'];
					for (vc in vtCands)
					{
						var vp:String = Paths.json('$sl/$vc');
						#if sys
						if (FileSystem.exists(vp) && !FileSystem.isDirectory(vp))
						{
							out.diskPath = vp;
							Mods.currentModDirectory = prevMod;
							return out;
						}
						#end
						if (Assets.exists(vp, TEXT))
						{
							out.rawText = Assets.getText(vp);
							out.sig = 'asset';
							Mods.currentModDirectory = prevMod;
							return out;
						}
						var vsp:String = Paths.getSharedPath('data/$sl/$vc.json');
						#if sys
						if (FileSystem.exists(vsp) && !FileSystem.isDirectory(vsp))
						{
							out.diskPath = vsp;
							Mods.currentModDirectory = prevMod;
							return out;
						}
						#end
						if (Assets.exists(vsp, TEXT))
						{
							out.rawText = Assets.getText(vsp);
							out.sig = 'asset';
							Mods.currentModDirectory = prevMod;
							return out;
						}
					}
				}
			}

			for (sl in slugs)
			{
				var cands:Array<String> = [
					(diffSlug == 'normal' || diffSlug.length == 0) ? sl : '$sl-$diffSlug',
					'$sl-$diffSlug',
					sl,
					'$sl-hard',
					'$sl-normal',
					'$sl-easy'
				];
				for (c in cands)
				{
					var p:String = Paths.json('$sl/$c');
					#if sys
					if (FileSystem.exists(p) && !FileSystem.isDirectory(p))
					{
						out.diskPath = p;
						Mods.currentModDirectory = prevMod;
						return out;
					}
					#end
					if (Assets.exists(p, TEXT))
					{
						out.rawText = Assets.getText(p);
						out.sig = 'asset';
						Mods.currentModDirectory = prevMod;
						return out;
					}
					var sp:String = Paths.getSharedPath('data/$sl/$c.json');
					#if sys
					if (FileSystem.exists(sp) && !FileSystem.isDirectory(sp))
					{
						out.diskPath = sp;
						Mods.currentModDirectory = prevMod;
						return out;
					}
					#end
					if (Assets.exists(sp, TEXT))
					{
						out.rawText = Assets.getText(sp);
						out.sig = 'asset';
						Mods.currentModDirectory = prevMod;
						return out;
					}
				}
			}

			// V-Slice chart (data/songs/<slug>/<slug>-chart.json or erect variant)
			#if sys
			if (modFolder.length > 0 && backend.VSliceModCompat.isActive())
			{
				var vsSlug:String = backend.VSliceModCompat.resolveSongSlug(songName);
				if (vsSlug == null || vsSlug.length == 0) vsSlug = songSlug;
				var isErectVar = (diffSlug == 'erect' || diffSlug == 'nightmare');
				var chartFile = isErectVar ? '$vsSlug-chart-erect.json' : '$vsSlug-chart.json';
				var metaFile = isErectVar ? '$vsSlug-metadata-erect.json' : '$vsSlug-metadata.json';
				var modRoot:String = Paths.mods(modFolder);
				var vsPaths:Array<String> = [
					'$modRoot/data/songs/$vsSlug/$chartFile',
					'$modRoot/shared/data/songs/$vsSlug/$chartFile',
					'$modRoot/data/songs/$vsSlug/$vsSlug-chart.json',
					'$modRoot/shared/data/songs/$vsSlug/$vsSlug-chart.json'
				];
				for (vp in vsPaths)
				{
					if (FileSystem.exists(vp) && !FileSystem.isDirectory(vp))
					{
						out.diskPath = vp;
						var dir = vp.substr(0, vp.lastIndexOf('/'));
						if (FileSystem.exists('$dir/$metaFile')) out.metaPath = '$dir/$metaFile';
						else if (FileSystem.exists('$dir/$vsSlug-metadata.json')) out.metaPath = '$dir/$vsSlug-metadata.json';
						Mods.currentModDirectory = prevMod;
						return out;
					}
				}
			}
			#end

			// last-resort disk scan inside mod data/<songSlug>/
			#if sys
			var folderPath:String = Paths.modFolders('data/$songSlug');
			if (folderPath != null && FileSystem.exists(folderPath) && FileSystem.isDirectory(folderPath))
			{
				for (entry in FileSystem.readDirectory(folderPath))
				{
					var low = entry.toLowerCase();
					if (!low.endsWith('.json')) continue;
					if (low == 'events.json' || low.startsWith('events-') || low == 'picospeaker.json'
						|| low.startsWith('dialogue') || low.startsWith('metadata') || low.endsWith('-metadata.json'))
						continue;
					var full = folderPath + '/' + entry;
					if (!FileSystem.isDirectory(full))
					{
						out.diskPath = full;
						break;
					}
				}
			}
			#end
		}
		catch (_:Dynamic) {}

		Mods.currentModDirectory = prevMod;
		return out;
	}

	static inline function makeInvalidStats():SongChartStats
	{
		return {
			stars: -1,
			peakNps: 0,
			avgNps: 0,
			noteCount: 0,
			holdCount: 0,
			bpm: 0,
			durationSec: 0,
			scrollSpeed: 0,
			keyCount: 4,
			chordRatio: 0,
			jackRatio: 0,
			patternTag: 'Unknown',
			valid: false
		};
	}

	public static function analyzeRawText(rawJson:String, ?metaRawJson:String = null, ?diffSlug:String = 'hard'):SongChartStats
	{
		if (rawJson == null || rawJson.length < 2)
			return makeInvalidStats();

		var root:Dynamic = null;
		try
		{
			root = Json.parse(rawJson);
		}
		catch (_:Dynamic)
		{
			return makeInvalidStats();
		}
		if (root == null) return makeInvalidStats();

		var metaObj:Dynamic = null;
		if (metaRawJson != null && metaRawJson.length > 2)
		{
			try metaObj = Json.parse(metaRawJson) catch (_:Dynamic) {}
		}

		var bpm = 120.0;
		var scrollSpeed = 2.0;
		var keyCount = 4;

		// extracted player notes: parallel arrays for minimal GC pressure
		var times:Array<Float> = [];
		var lanes:Array<Int> = [];
		var holds:Array<Float> = [];

		// case A: Codename engine (strumLines array)
		if (Reflect.hasField(root, 'strumLines') && Std.isOfType(Reflect.field(root, 'strumLines'), Array))
		{
			var sls:Array<Dynamic> = cast Reflect.field(root, 'strumLines');
			var spdVal:Dynamic = Reflect.field(root, 'scrollSpeed');
			if (Std.isOfType(spdVal, Float) || Std.isOfType(spdVal, Int)) scrollSpeed = spdVal;
			var bpmVal:Dynamic = Reflect.field(root, 'bpm');
			if ((Std.isOfType(bpmVal, Float) || Std.isOfType(bpmVal, Int)) && bpmVal > 0) bpm = bpmVal;
			else if (metaObj != null && Reflect.hasField(metaObj, 'bpm'))
			{
				var mb:Dynamic = Reflect.field(metaObj, 'bpm');
				if (Std.isOfType(mb, Float) || Std.isOfType(mb, Int)) bpm = mb;
			}

			var maxLane = 3;
			inline function collectStrumLine(sl:Dynamic)
			{
				var kcVal:Dynamic = Reflect.field(sl, 'keyCount');
				if (Std.isOfType(kcVal, Int) && kcVal > 0) keyCount = kcVal;
				var slNotes:Array<Dynamic> = cast Reflect.field(sl, 'notes');
				if (slNotes == null) return;
				for (n in slNotes)
				{
					if (n == null) continue;
					var t:Float = toFloat(Reflect.field(n, 'time'));
					var id:Int = toInt(Reflect.field(n, 'id'));
					var sLen:Float = toFloat(Reflect.field(n, 'sLen'));
					if (t < 0 || id < 0) continue;
					if (id > maxLane) maxLane = id;
					times.push(t);
					lanes.push(id);
					holds.push(sLen > 0 ? sLen : 0);
				}
			}
			for (sl in sls)
			{
				if (sl == null) continue;
				// in Codename engine: type 1 = player (boyfriend)
				var slType:Dynamic = Reflect.field(sl, 'type');
				var slPos:String = Std.string(Reflect.field(sl, 'position')).toLowerCase();
				var isPlayer = (slType == 1 || slType == '1' || slType == 'player' || slType == 'PLAYER' || slPos == 'boyfriend' || slPos == 'player');
				if (!isPlayer) continue;
				collectStrumLine(sl);
			}
			if (times.length == 0 && sls.length > 0)
			{
				// fallback: pick second strumLine (standard player) or first non-empty strumLine
				if (sls.length > 1 && sls[1] != null) collectStrumLine(sls[1]);
				if (times.length == 0 && sls[0] != null) collectStrumLine(sls[0]);
			}
			if (maxLane + 1 > keyCount) keyCount = maxLane + 1;
		}
		// case B: V-Slice (notes is an object keyed by difficulty, e.g. notes.hard)
		else if (Reflect.hasField(root, 'notes') && !Std.isOfType(Reflect.field(root, 'notes'), Array) && Type.typeof(Reflect.field(root, 'notes')) == TObject)
		{
			var notesObj:Dynamic = Reflect.field(root, 'notes');
			var diffKey:String = (diffSlug != null && diffSlug.length > 0) ? diffSlug : 'hard';
			var arr:Array<Dynamic> = cast Reflect.field(notesObj, diffKey);
			if (arr == null)
			{
				for (fb in ['hard', 'normal', 'easy', 'erect', 'nightmare'])
				{
					var tryArr:Dynamic = Reflect.field(notesObj, fb);
					if (Std.isOfType(tryArr, Array)) { arr = cast tryArr; diffKey = fb; break; }
				}
			}
			if (arr == null)
			{
				for (f in Reflect.fields(notesObj))
				{
					var tryArr:Dynamic = Reflect.field(notesObj, f);
					if (Std.isOfType(tryArr, Array)) { arr = cast tryArr; diffKey = f; break; }
				}
			}
			var spdObj:Dynamic = Reflect.field(root, 'scrollSpeed');
			if (spdObj != null)
			{
				if (Std.isOfType(spdObj, Float) || Std.isOfType(spdObj, Int)) scrollSpeed = spdObj;
				else
				{
					var ds:Dynamic = Reflect.field(spdObj, diffKey);
					if (ds == null) ds = Reflect.field(spdObj, 'default');
					if (Std.isOfType(ds, Float) || Std.isOfType(ds, Int)) scrollSpeed = ds;
				}
			}
			if (metaObj != null && Reflect.hasField(metaObj, 'timeChanges'))
			{
				var tcs:Array<Dynamic> = cast Reflect.field(metaObj, 'timeChanges');
				if (tcs != null && tcs.length > 0 && Reflect.hasField(tcs[0], 'bpm'))
					bpm = toFloat(Reflect.field(tcs[0], 'bpm'), 120.0);
			}
			if (arr != null)
			{
				for (n in arr)
				{
					if (n == null) continue;
					var d:Int = toInt(Reflect.field(n, 'd'));
					// in V-Slice: lanes 0..3 are player notes, 4..7 are opponent notes
					if (d < 0 || d >= 4) continue;
					var t:Float = toFloat(Reflect.field(n, 't'));
					var l:Float = toFloat(Reflect.field(n, 'l'));
					if (t < 0) continue;
					times.push(t);
					lanes.push(d);
					holds.push(l > 0 ? l : 0);
				}
			}
		}
		// case C: Psych engine (legacy wrapper song: {...} or Psych 1.0 flat object)
		else
		{
			var songObj:Dynamic = root;
			if (Reflect.hasField(root, 'song') && Type.typeof(Reflect.field(root, 'song')) == TObject)
				songObj = Reflect.field(root, 'song');

			bpm = toFloat(Reflect.field(songObj, 'bpm'), 120.0);
			scrollSpeed = toFloat(Reflect.field(songObj, 'speed'), 2.0);
			var maniaVal:Int = ManiaUtil.resolveManiaFromJson(songObj);
			keyCount = maniaVal + 1;
			if (keyCount < 1) keyCount = 4;

			var fmt:String = Reflect.field(songObj, 'format');
			var isPsychV1:Bool = (fmt != null && fmt.startsWith('psych_v1'));

			var sections:Array<Dynamic> = cast Reflect.field(songObj, 'notes');
			if (sections != null)
			{
				for (sec in sections)
				{
					if (sec == null) continue;
					var mustHit:Bool = (Reflect.field(sec, 'mustHitSection') == true);
					var secNotes:Array<Dynamic> = cast Reflect.field(sec, 'sectionNotes');
					if (secNotes == null) continue;
					for (n in secNotes)
					{
						if (n == null || !Std.isOfType(n, Array)) continue;
						var na:Array<Dynamic> = cast n;
						if (na.length < 2) continue;
						var t:Float = toFloat(na[0], -1);
						var rawLane:Int = toInt(na[1], -1);
						if (t < 0 || rawLane < 0) continue;

						if (na.length >= 4 && Std.isOfType(na[3], String))
						{
							var nt:String = cast(na[3], String).toLowerCase();
							if (nt.indexOf('hurt') >= 0 || nt.indexOf('mine') >= 0 || nt.indexOf('death') >= 0 || nt == 'no animation')
							{
								if (nt != 'no animation') continue;
							}
						}

						var isPlayerNote:Bool;
						var lane:Int;
						if (isPsychV1)
						{
							isPlayerNote = (rawLane < keyCount);
							lane = rawLane % keyCount;
						}
						else
						{
							isPlayerNote = (rawLane < keyCount) ? mustHit : !mustHit;
							lane = rawLane % keyCount;
						}
						if (!isPlayerNote) continue;

						var sLen:Float = (na.length >= 3) ? toFloat(na[2], 0) : 0;
						times.push(t);
						lanes.push(lane);
						holds.push(sLen > 0 ? sLen : 0);
					}
				}
			}
		}

		return computeStatsFromStream(times, lanes, holds, bpm, scrollSpeed, keyCount);
	}

	static function computeStatsFromStream(
		times:Array<Float>,
		lanes:Array<Int>,
		holds:Array<Float>,
		bpm:Float,
		scrollSpeed:Float,
		keyCount:Int
	):SongChartStats
	{
		var nRaw:Int = times.length;
		if (nRaw == 0)
		{
			return {
				stars: 0.50,
				peakNps: 0,
				avgNps: 0,
				noteCount: 0,
				holdCount: 0,
				bpm: bpm > 0 ? bpm : 120,
				durationSec: 0,
				scrollSpeed: scrollSpeed > 0 ? scrollSpeed : 1.0,
				keyCount: keyCount > 0 ? keyCount : 4,
				chordRatio: 0,
				jackRatio: 0,
				patternTag: 'Chill',
				valid: true
			};
		}

		var order:Array<Int> = [for (i in 0...nRaw) i];
		order.sort((a, b) -> {
			var dt:Float = times[a] - times[b];
			if (dt < 0) return -1;
			if (dt > 0) return 1;
			return lanes[a] - lanes[b];
		});

		// deduplicate exact stacked glitches on the same lane within 3ms
		var sTimes:Array<Float> = [];
		var sLanes:Array<Int> = [];
		var sHolds:Array<Float> = [];
		var holdCount = 0;
		var maxEndMs:Float = 0;

		var lastLaneT:Array<Float> = [for (_ in 0...(keyCount + 4)) -99999.0];
		for (idx in order)
		{
			var t:Float = times[idx];
			var ln:Int = lanes[idx];
			if (ln < 0) ln = 0;
			if (ln >= lastLaneT.length) ln = ln % lastLaneT.length;
			if (t - lastLaneT[ln] < 3.0) continue;
			lastLaneT[ln] = t;

			var hl:Float = holds[idx];
			sTimes.push(t);
			sLanes.push(ln);
			sHolds.push(hl);
			if (hl > 35.0) holdCount++;
			var endT:Float = t + hl;
			if (endT > maxEndMs) maxEndMs = endT;
		}

		var n:Int = sTimes.length;
		if (n == 0) return makeInvalidStats();

		var firstT:Float = sTimes[0];
		var lastT:Float = sTimes[n - 1];
		var durationSec = Math.max(1.0, maxEndMs / 1000.0);

		// sliding 1.5s window NPS sweep (O(N), 250ms step)
		var winMs = 1500.0;
		var stepMs = 250.0;
		var winNps:Array<Float> = [];
		var left = 0;
		var right = 0;
		var curT:Float = firstT;
		while (curT <= lastT + 1.0)
		{
			var winEnd:Float = curT + winMs;
			while (right < n && sTimes[right] <= winEnd) right++;
			while (left < n && sTimes[left] < curT) left++;
			var cnt:Int = right - left;
			if (cnt > 0)
				winNps.push(cnt / (winMs / 1000.0));
			curT += stepMs;
		}

		var peakNps:Float = 0;
		var avgNps:Float = 0;
		if (winNps.length > 0)
		{
			var sum:Float = 0;
			for (v in winNps) sum += v;
			avgNps = sum / winNps.length;
			winNps.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
			var p95Idx = Std.int(Math.floor((winNps.length - 1) * 0.95));
			if (p95Idx < 0) p95Idx = 0;
			if (p95Idx >= winNps.length) p95Idx = winNps.length - 1;
			peakNps = winNps[p95Idx];
		}

		// pattern complexity: chords, same-lane jacks, and LN overlap
		var prevLaneHit:Array<Float> = [for (_ in 0...(keyCount + 4)) -99999.0];
		var laneHoldUntil:Array<Float> = [for (_ in 0...(keyCount + 4)) -99999.0];

		var jackWeightSum:Float = 0;
		var jackHits = 0;
		var lnOverlapHits = 0;
		var chordEvents = 0;
		var totalTimestamps = 0;
		var chordWeightSum:Float = 0;

		var i = 0;
		while (i < n)
		{
			var baseT:Float = sTimes[i];
			var j:Int = i + 1;
			while (j < n && (sTimes[j] - baseT) <= 18.0) j++;
			var chordSize:Int = j - i;
			totalTimestamps++;
			if (chordSize >= 2)
			{
				chordEvents++;
				chordWeightSum += (chordSize == 2 ? 0.30 : (chordSize == 3 ? 0.70 : 1.15));
			}

			for (k in i...j)
			{
				var ln:Int = sLanes[k];
				var t:Float = sTimes[k];
				var hl:Float = sHolds[k];

				var dtLane:Float = t - prevLaneHit[ln];
				if (dtLane >= 4.0 && dtLane <= 165.0)
				{
					jackHits++;
					var intensity = (165.0 - dtLane) / 165.0;
					if (dtLane < 95.0) intensity *= 1.45;
					jackWeightSum += intensity;
				}

				for (ol in 0...laneHoldUntil.length)
				{
					if (ol != ln && t < laneHoldUntil[ol] - 28.0)
					{
						lnOverlapHits++;
						break;
					}
				}

				prevLaneHit[ln] = t;
				if (hl > 45.0)
					laneHoldUntil[ln] = t + hl;
			}
			i = j;
		}

		var chordRatio:Float = totalTimestamps > 0 ? (chordEvents / totalTimestamps) : 0;
		var jackRatio:Float = n > 0 ? (jackHits / n) : 0;
		var lnOverlapRatio:Float = n > 0 ? (lnOverlapHits / n) : 0;
		var chordScore:Float = totalTimestamps > 0 ? (chordWeightSum / totalTimestamps) : 0;
		var jackScore:Float = n > 0 ? (jackWeightSum / n) : 0;

		// key count & scroll speed multipliers
		var kc:Int = keyCount > 0 ? keyCount : 4;
		var keyMult:Float = (kc == 4) ? 1.0 : (kc < 4 ? (0.72 + kc * 0.07) : (1.0 + Math.pow(kc - 4, 0.78) * 0.20));
		var spd:Float = scrollSpeed > 0 ? scrollSpeed : 1.8;
		var speedMult = 0.88 + FlxMath.bound(spd, 0.8, 5.0) * 0.075;

		// original continuous 0.50 - 100.00 star curve
		var effDensity = peakNps * 0.68 + avgNps * 0.32;
		var patternBoost = 1.0 + Math.min(0.90, chordScore * 0.42 + jackScore * 0.64 + lnOverlapRatio * 0.30);
		var raw:Float = effDensity * patternBoost * keyMult * speedMult;

		var stars:Float;
		if (raw <= 12.0)
			stars = 0.72 * Math.pow(Math.max(0.0, raw), 0.96);
		else
			stars = 7.82 + 2.05 * Math.pow(raw - 12.0, 0.59);

		stars = FlxMath.bound(Math.round(stars * 100.0) / 100.0, 0.50, 100.00);

		// pattern descriptor tag
		var patternTag = 'Balanced';
		if (stars >= 35.0) patternTag = 'Spam / Extreme';
		else if (jackRatio >= 0.16) patternTag = 'Heavy Jacks';
		else if (chordRatio >= 0.24) patternTag = 'Chordjack';
		else if (lnOverlapRatio >= 0.16) patternTag = 'Tech Holds';
		else if (peakNps >= 12.0) patternTag = 'Fast Streams';
		else if (stars < 2.2) patternTag = 'Chill';

		return {
			stars: stars,
			peakNps: Math.round(peakNps * 10.0) / 10.0,
			avgNps: Math.round(avgNps * 10.0) / 10.0,
			noteCount: n,
			holdCount: holdCount,
			bpm: Math.round((bpm > 0 ? bpm : 120.0) * 10.0) / 10.0,
			durationSec: durationSec,
			scrollSpeed: Math.round(spd * 100.0) / 100.0,
			keyCount: kc,
			chordRatio: chordRatio,
			jackRatio: jackRatio,
			patternTag: patternTag,
			valid: true
		};
	}

	static inline function toFloat(v:Dynamic, def:Float = 0.0):Float
	{
		if (v == null) return def;
		if (Std.isOfType(v, Float) || Std.isOfType(v, Int)) return cast v;
		var parsed:Float = Std.parseFloat(Std.string(v));
		return Math.isNaN(parsed) ? def : parsed;
	}

	static inline function toInt(v:Dynamic, def:Int = 0):Int
	{
		if (v == null) return def;
		if (Std.isOfType(v, Int)) return cast v;
		if (Std.isOfType(v, Float)) return Std.int(cast(v, Float));
		var parsed:Null<Int> = Std.parseInt(Std.string(v));
		return parsed != null ? parsed : def;
	}
}
