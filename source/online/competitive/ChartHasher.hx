package online.competitive;

import haxe.Json;
import haxe.crypto.Sha256;
#if sys
import sys.FileSystem;
import sys.io.File;
#end

using StringTools;

typedef LocalChartMatch =
{
	var modFolder:String;
	var songName:String;
	var diff:String;
	var jsonPath:String;
}

/**
 * Deterministic cross-language (Haxe <-> Node.js) chart canonicalizer & SHA-256 hasher.
 * Uses integer milli-units for BPM/speed/beats so Haxe and JS always emit identical JSON bytes.
 */
class ChartHasher
{
	#if sys
	static var _audioHashCache:Map<String, {size:Int, mtime:Float, hash:String}> = new Map();
	static var _audioHashCacheCount:Int = 0;
	static inline final MAX_AUDIO_HASH_CACHE:Int = 256;
	static var _chartIndex:Map<String, LocalChartMatch> = new Map();
	static var _chartIndexBuilt:Bool = false;
	#end

	static inline function toMilli(v:Dynamic, fallback:Int = 0):Int
	{
		if (v == null) return fallback;
		var f:Float = Std.parseFloat(Std.string(v));
		if (Math.isNaN(f) || !Math.isFinite(f)) return fallback;
		return Std.int(Math.round(f * 1000.0));
	}

	static inline function toIntSafe(v:Dynamic, fallback:Int = 0):Int
	{
		if (v == null) return fallback;
		var f:Float = Std.parseFloat(Std.string(v));
		if (Math.isNaN(f) || !Math.isFinite(f)) return fallback;
		return Std.int(Math.round(f));
	}

	static inline function jsonEscape(s:String):String
	{
		return Json.stringify(s != null ? s : '');
	}

	/**
	 * Builds canonical integer-only JSON object from a Psych/Uli SwagSong or parsed chart JSON dynamic.
	 * Keys are fixed alphabetically: bpmMilli, keys, lengthMs, notes, sections, speedMilli.
	 */
	public static function canonicalizeChart(songObj:Dynamic, ?keyCount:Int = 0, ?lengthMs:Int = 0, ?assumeNormalized:Bool = false):String
	{
		if (songObj == null) return '';
		var sField:Dynamic = Reflect.hasField(songObj, 'song') ? Reflect.field(songObj, 'song') : null;
		// In Haxe/hxcpp Reflect.isObject(String) returns true, so skip string SwagSong.song names
		var inner:Dynamic = (sField != null && !Std.isOfType(sField, String) && Reflect.isObject(sField))
			? sField
			: songObj;

		var fmtStr:String = (Reflect.hasField(inner, 'format') && Reflect.field(inner, 'format') != null)
			? Std.string(Reflect.field(inner, 'format')).toLowerCase()
			: '';
		var isPsychV1:Bool = assumeNormalized || fmtStr.startsWith('psych_v1');

		var bpmMilli:Int = toMilli(Reflect.field(inner, 'bpm'), 100000);
		var speedMilli:Int = toMilli(Reflect.field(inner, 'speed'), 1000);
		var keys:Int = keyCount > 0 ? keyCount : toIntSafe(Reflect.field(inner, 'maniaKeys'), 4);
		if (keys <= 0) keys = toIntSafe(Reflect.field(inner, 'keyCount'), 4);
		if (keys <= 0) keys = 4;

		var rawNotes:Array<Dynamic> = Reflect.field(inner, 'notes');
		var sectionsOut:Array<Array<Int>> = [];
		var notesOut:Array<{t:Int, lane:Int, sus:Int, nt:String, side:Int}> = [];
		var curBpmMilli:Int = bpmMilli;
		var maxEndMs:Int = 0;

		if (rawNotes != null && Std.isOfType(rawNotes, Array))
		{
			for (sec in rawNotes)
			{
				if (sec == null) continue;
				var mustHit:Int = Reflect.field(sec, 'mustHitSection') == true ? 1 : 0;
				var chgBpm:Int = Reflect.field(sec, 'changeBPM') == true ? 1 : 0;
				var secBpmMilli:Int = chgBpm == 1 ? toMilli(Reflect.field(sec, 'bpm'), curBpmMilli) : curBpmMilli;
				if (chgBpm == 1 && secBpmMilli > 0) curBpmMilli = secBpmMilli;
				var beatsMilli:Int = toMilli(Reflect.field(sec, 'sectionBeats'), 4000);
				if (beatsMilli <= 0) beatsMilli = 4000;
				sectionsOut.push([mustHit, chgBpm, secBpmMilli, beatsMilli]);

				var secNotes:Array<Dynamic> = Reflect.field(sec, 'sectionNotes');
				if (secNotes != null && Std.isOfType(secNotes, Array))
				{
					for (n in secNotes)
					{
						if (n == null || !Std.isOfType(n, Array)) continue;
						var arr:Array<Dynamic> = cast n;
						if (arr.length < 2) continue;
						var tMs:Int = toIntSafe(arr[0], 0);
						var rawLane:Int = toIntSafe(arr[1], 0);
						if (rawLane < 0) continue;
						var susMs:Int = arr.length > 2 ? Std.int(Math.max(0, toIntSafe(arr[2], 0))) : 0;
						var noteType:String = (arr.length > 3 && arr[3] != null && Std.isOfType(arr[3], String)) ? Std.string(arr[3]).trim() : '';

						// Psych v1 / v1_convert / PlayState.SONG store 0..keys-1 as player directly;
						// legacy pre-1.0 disk charts flip based on mustHitSection.
						var gottaHit:Bool = isPsychV1
							? (rawLane < keys)
							: ((mustHit == 1) ? (rawLane < keys) : (rawLane >= keys));
						var lane:Int = rawLane % keys;
						var side:Int = gottaHit ? 1 : 0;

						if (tMs + susMs > maxEndMs) maxEndMs = tMs + susMs;
						notesOut.push({t: tMs, lane: lane, sus: susMs, nt: noteType, side: side});
					}
				}
			}
		}

		notesOut.sort(function(a, b) {
			if (a.t != b.t) return a.t - b.t;
			if (a.side != b.side) return a.side - b.side;
			if (a.lane != b.lane) return a.lane - b.lane;
			if (a.sus != b.sus) return a.sus - b.sus;
			return a.nt < b.nt ? -1 : (a.nt > b.nt ? 1 : 0);
		});

		// Always derive lengthMs from chart notes so the canonical hash matches across
		// Freeplay, PlayState, Online rooms, and baseCharts.json regardless of audio decoding.
		var finalLengthMs:Int = maxEndMs;

		var buf = new StringBuf();
		buf.add('{"bpmMilli":'); buf.add(bpmMilli);
		buf.add(',"keys":'); buf.add(keys);
		buf.add(',"lengthMs":'); buf.add(finalLengthMs);
		buf.add(',"notes":[');
		for (i in 0...notesOut.length)
		{
			if (i > 0) buf.add(',');
			var item = notesOut[i];
			buf.add('[');
			buf.add(item.t); buf.add(',');
			buf.add(item.lane); buf.add(',');
			buf.add(item.sus); buf.add(',');
			buf.add(jsonEscape(item.nt)); buf.add(',');
			buf.add(item.side);
			buf.add(']');
		}
		buf.add('],"sections":[');
		for (i in 0...sectionsOut.length)
		{
			if (i > 0) buf.add(',');
			var s = sectionsOut[i];
			buf.add('[');
			buf.add(s[0]); buf.add(',');
			buf.add(s[1]); buf.add(',');
			buf.add(s[2]); buf.add(',');
			buf.add(s[3]);
			buf.add(']');
		}
		buf.add('],"speedMilli":'); buf.add(speedMilli);
		buf.add('}');
		return buf.toString();
	}

	public static function hashCanonical(canonicalJson:String):String
	{
		if (canonicalJson == null || canonicalJson.length == 0) return '';
		return Sha256.encode(canonicalJson).toLowerCase();
	}

	public static function hashChart(songObj:Dynamic, ?keyCount:Int = 0, ?lengthMs:Int = 0, ?assumeNormalized:Bool = false):{hash:String, canonical:String}
	{
		var canonical = canonicalizeChart(songObj, keyCount, lengthMs, assumeNormalized);
		return {hash: hashCanonical(canonical), canonical: canonical};
	}

	public static function computeChartFileHash(jsonPath:String, ?keyCount:Int = 0):String
	{
		#if sys
		try
		{
			if (jsonPath == null || !FileSystem.exists(jsonPath) || FileSystem.isDirectory(jsonPath)) return '';
			var raw = File.getContent(jsonPath);
			var parsed = Json.parse(raw);
			return hashCanonical(canonicalizeChart(parsed, keyCount, 0));
		}
		catch (_:Dynamic) {}
		#end
		return '';
	}

	public static function computeAudioHash(absPath:String):String
	{
		#if sys
		try
		{
			if (absPath == null || absPath.length == 0 || !FileSystem.exists(absPath) || FileSystem.isDirectory(absPath))
				return '';
			var st = FileSystem.stat(absPath);
			if (st == null || st.size <= 0 || st.size > 64 * 1024 * 1024)
				return '';
			var cached = _audioHashCache.get(absPath);
			if (cached != null && cached.size == st.size && cached.mtime == st.mtime.getTime())
				return cached.hash;
			var bytes = File.getBytes(absPath);
			var hash = Sha256.make(bytes).toHex().toLowerCase();
			if (!_audioHashCache.exists(absPath))
			{
				if (_audioHashCacheCount >= MAX_AUDIO_HASH_CACHE)
				{
					_audioHashCache.clear();
					_audioHashCacheCount = 0;
				}
				_audioHashCacheCount++;
			}
			_audioHashCache.set(absPath, {size: st.size, mtime: st.mtime.getTime(), hash: hash});
			return hash;
		}
		catch (_:Dynamic) {}
		#end
		return '';
	}

	public static function findLocalChartByHash(targetHash:String, forceRescan:Bool = false):LocalChartMatch
	{
		#if sys
		if (targetHash == null || targetHash.trim().length < 16) return null;
		var low = targetHash.trim().toLowerCase();
		if (forceRescan || !_chartIndexBuilt)
			rebuildLocalChartIndex();
		var hit = _chartIndex.get(low);
		if (hit != null && FileSystem.exists(hit.jsonPath))
			return hit;
		if (!forceRescan)
		{
			rebuildLocalChartIndex();
			hit = _chartIndex.get(low);
			if (hit != null && FileSystem.exists(hit.jsonPath))
				return hit;
		}
		#end
		return null;
	}

	public static function registerLocalChart(hash:String, modFolder:String, songName:String, diff:String, jsonPath:String)
	{
		#if sys
		if (hash == null || hash.length < 16) return;
		_chartIndex.set(hash.toLowerCase(), {
			modFolder: modFolder != null ? modFolder : '',
			songName: songName != null ? songName : '',
			diff: diff != null ? diff : 'Normal',
			jsonPath: jsonPath != null ? jsonPath : ''
		});
		#end
	}

	public static function collectModChartHashes(modFolder:String, maxCharts:Int = 120):Array<String>
	{
		var out:Array<String> = [];
		#if sys
		if (modFolder == null || modFolder.trim().length == 0 || maxCharts <= 0) return out;
		var seen:Map<String, Bool> = new Map();
		var modRoot = mobile.StorageUtil.getModsDirectory() + modFolder + '/';
		var dataDir = modRoot + 'data';
		if (FileSystem.exists(dataDir) && FileSystem.isDirectory(dataDir))
		{
			try
			{
				for (songDir in FileSystem.readDirectory(dataDir))
				{
					if (out.length >= maxCharts) break;
					var fullSongDir = dataDir + '/' + songDir;
					if (!FileSystem.exists(fullSongDir) || !FileSystem.isDirectory(fullSongDir)) continue;
					for (entry in FileSystem.readDirectory(fullSongDir))
					{
						if (out.length >= maxCharts) break;
						var low = entry.toLowerCase();
						if (!low.endsWith('.json') || low == 'events.json' || low == 'preload.json' || low == 'meta.json') continue;
						var jp = fullSongDir + '/' + entry;
						var st = try FileSystem.stat(jp) catch (_:Dynamic) null;
						if (st == null || st.size <= 0 || st.size > 4 * 1024 * 1024) continue;
						var h = computeChartFileHash(jp, 0);
						if (h.length == 64 && !seen.exists(h))
						{
							seen.set(h, true);
							out.push(h);
						}
					}
				}
			}
			catch (_:Dynamic) {}
		}
		// Fallback for CNE mods that store charts under songs/<slug>/charts/<diff>.json
		if (out.length == 0 && backend.CNECompact.isCodenameModFolder(modFolder))
		{
			var songsDir = modRoot + 'songs';
			if (FileSystem.exists(songsDir) && FileSystem.isDirectory(songsDir))
			{
				try
				{
					for (songSlug in FileSystem.readDirectory(songsDir))
					{
						if (out.length >= maxCharts) break;
						var chartsDir = songsDir + '/' + songSlug + '/charts';
						if (!FileSystem.exists(chartsDir) || !FileSystem.isDirectory(chartsDir)) continue;
						for (cf in FileSystem.readDirectory(chartsDir))
						{
							if (out.length >= maxCharts) break;
							var low = cf.toLowerCase();
							if (!low.endsWith('.json') || low == 'meta.json' || low == 'events.json') continue;
							var diffName = cf.substr(0, cf.length - 5);
							var cChart = backend.CNECompact.loadChartForPlay(modFolder, songSlug, diffName);
							if (cChart == null) continue;
							var cCanon = backend.CNECompact.toCanonicalSwagSong(cChart);
							if (cCanon == null) continue;
							var h = hashChart(cCanon, 0, 0, true).hash;
							if (h.length == 64 && !seen.exists(h))
							{
								seen.set(h, true);
								out.push(h);
							}
						}
					}
				}
				catch (_:Dynamic) {}
			}
		}
		#end
		return out;
	}

	public static function rebuildLocalChartIndex()
	{
		#if sys
		_chartIndex.clear();
		_chartIndexBuilt = true;
		var modsDir = mobile.StorageUtil.getModsDirectory();
		if (!FileSystem.exists(modsDir) || !FileSystem.isDirectory(modsDir)) return;
		try
		{
			var scanned = 0;
			for (modFolder in FileSystem.readDirectory(modsDir))
			{
				if (scanned > 2500) break;
				if (modFolder.startsWith('.')) continue;
				var dataDir = modsDir + modFolder + '/data';
				if (!FileSystem.exists(dataDir) || !FileSystem.isDirectory(dataDir)) continue;
				for (songDir in FileSystem.readDirectory(dataDir))
				{
					var fullSongDir = dataDir + '/' + songDir;
					if (!FileSystem.exists(fullSongDir) || !FileSystem.isDirectory(fullSongDir)) continue;
					for (entry in FileSystem.readDirectory(fullSongDir))
					{
						if (!entry.toLowerCase().endsWith('.json')) continue;
						if (scanned > 2500) break;
						var jp = fullSongDir + '/' + entry;
						var st = try FileSystem.stat(jp) catch (_:Dynamic) null;
						if (st == null || st.size <= 0 || st.size > 4 * 1024 * 1024) continue;
						var h = computeChartFileHash(jp, 0);
						if (h.length > 0 && !_chartIndex.exists(h))
						{
							var base = entry.substr(0, entry.length - 5);
							var diff = 'Normal';
							if (base.toLowerCase().endsWith('-hard')) diff = 'Hard';
							else if (base.toLowerCase().endsWith('-easy')) diff = 'Easy';
							_chartIndex.set(h, {
								modFolder: modFolder,
								songName: songDir,
								diff: diff,
								jsonPath: jp
							});
						}
						scanned++;
					}
				}
			}
		}
		catch (_:Dynamic) {}
		#end
	}
}
