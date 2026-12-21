package backend;

import backend.Song.SwagSection;
import backend.Song.SwagSong;
import flixel.input.keyboard.FlxKey;
import flixel.math.FlxMath;
import flixel.util.FlxColor;

typedef ManiaAnimSet =
{
	var strum:String;
	var anim:String;
	var note:String;
	var col:String;
	var staticAnim:String;
	var pressAnim:String;
	var confirmAnim:String;
	var sing:String;
	var pixel:Int;
	var dir:Int;
}

class ManiaUtil
{
	public static inline var DEFAULT_MANIA:Int = 3;
	public static inline var MIN_MANIA:Int = 0;
	public static inline var MAX_MANIA:Int = 8;

	public static final KEY_PATTERNS:Array<Array<Int>> = [
		[4],                         // 0: 1K
		[0, 3],                      // 1: 2K
		[0, 4, 3],                   // 2: 3K
		[0, 1, 2, 3],                // 3: 4K (default)
		[0, 1, 4, 2, 3],             // 4: 5K
		[0, 2, 3, 5, 1, 8],          // 5: 6K
		[0, 2, 3, 4, 5, 1, 8],       // 6: 7K
		[0, 1, 2, 3, 5, 6, 7, 8],    // 7: 8K
		[0, 1, 2, 3, 4, 5, 6, 7, 8]  // 8: 9K
	];

	public static final DEFAULT_RGB:Array<Array<FlxColor>> = [
		[0xFFC24B99, 0xFFFFFFFF, 0xFF3C1F56], // 0: purple (L1)
		[0xFF00FFFF, 0xFFFFFFFF, 0xFF1542B7], // 1: cyan (D1)
		[0xFF12FA05, 0xFFFFFFFF, 0xFF0A4447], // 2: green (U1)
		[0xFFF9393F, 0xFFFFFFFF, 0xFF651038], // 3: red (R1)
		[0xFF999999, 0xFFFFFFFF, 0xFF201E31], // 4: silver (Center / space)
		[0xFFFFFF00, 0xFFFFFFFF, 0xFF993300], // 5: yellow (L2)
		[0xFF8B4AFF, 0xFFFFFFFF, 0xFF3B177D], // 6: violet (D2)
		[0xFFFF0000, 0xFFFFFFFF, 0xFF660000], // 7: Crimson(U2)
		[0xFF0033FF, 0xFFFFFFFF, 0xFF000066]  // 8: blue (R2)
	];

	public static final DEFAULT_PIXEL_RGB:Array<Array<FlxColor>> = [
		[0xFFE276FF, 0xFFFFF9FF, 0xFF60008D],
		[0xFF3DCAFF, 0xFFF4FFFF, 0xFF003060],
		[0xFF71E300, 0xFFF6FFE6, 0xFF003100],
		[0xFFFF884E, 0xFFFFFAF5, 0xFF6C0000],
		[0xFFB6B6B6, 0xFFFFF9FF, 0xFF444444],
		[0xFFFFD94A, 0xFFF4FFFF, 0xFF663500],
		[0xFFB055BC, 0xFFF6FFE6, 0xFF4D0060],
		[0xFFDF3E23, 0xFFFFFAF5, 0xFF440000],
		[0xFF2F69E5, 0xFFFFF9FF, 0xFF000F5D]
	];

	public static final ANIM_SETS:Array<ManiaAnimSet> = [
		{strum: 'LEFT',  anim: 'left',  note: 'purple', col: 'purple', staticAnim: 'arrowLEFT',  pressAnim: 'left press',  confirmAnim: 'left confirm',  sing: 'LEFT',  pixel: 0, dir: 0},
		{strum: 'DOWN',  anim: 'down',  note: 'blue',   col: 'blue',   staticAnim: 'arrowDOWN',  pressAnim: 'down press',  confirmAnim: 'down confirm',  sing: 'DOWN',  pixel: 1, dir: 1},
		{strum: 'UP',    anim: 'up',    note: 'green',  col: 'green',  staticAnim: 'arrowUP',    pressAnim: 'up press',    confirmAnim: 'up confirm',    sing: 'UP',    pixel: 2, dir: 2},
		{strum: 'RIGHT', anim: 'right', note: 'red',    col: 'red',    staticAnim: 'arrowRIGHT', pressAnim: 'right press', confirmAnim: 'right confirm', sing: 'RIGHT', pixel: 3, dir: 3},
		{strum: 'UP',    anim: 'up',    note: 'green',  col: 'green',  staticAnim: 'arrowUP',    pressAnim: 'up press',    confirmAnim: 'up confirm',    sing: 'UP',    pixel: 2, dir: 2}, // 4 (Center)
		{strum: 'LEFT',  anim: 'left',  note: 'purple', col: 'purple', staticAnim: 'arrowLEFT',  pressAnim: 'left press',  confirmAnim: 'left confirm',  sing: 'LEFT',  pixel: 0, dir: 0},
		{strum: 'DOWN',  anim: 'down',  note: 'blue',   col: 'blue',   staticAnim: 'arrowDOWN',  pressAnim: 'down press',  confirmAnim: 'down confirm',  sing: 'DOWN',  pixel: 1, dir: 1},
		{strum: 'UP',    anim: 'up',    note: 'green',  col: 'green',  staticAnim: 'arrowUP',    pressAnim: 'up press',    confirmAnim: 'up confirm',    sing: 'UP',    pixel: 2, dir: 2},
		{strum: 'RIGHT', anim: 'right', note: 'red',    col: 'red',    staticAnim: 'arrowRIGHT', pressAnim: 'right press', confirmAnim: 'right confirm', sing: 'RIGHT', pixel: 3, dir: 3}
	];

	public static final SCALES:Array<Float> = [
		0.7, 0.7, 0.7, 0.7, 0.7, 0.595, 0.50575, 0.4298875, 0.365404375
	];

	public static final PIXEL_SCALES:Array<Float> = [
		1.0, 1.0, 1.0, 1.0, 1.0, 0.85, 0.7225, 0.614, 0.522
	];

	public static final COLOR_LABELS:Array<String> = [
		'L1', 'D1', 'U1', 'R1', 'SPACE', 'L2', 'D2', 'U2', 'R2'
	];

	public static final SHAGGY_LETTERS:Array<String> = [
		'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I'
	];

	public static inline function getShaggyLetter(mania:Int, lane:Int):String
	{
		var idx:Int = getColorIndex(mania, lane);
		return (idx >= 0 && idx < SHAGGY_LETTERS.length) ? SHAGGY_LETTERS[idx] : 'A';
	}

	public static inline function clampMania(m:Null<Int>):Int
	{
		if (m == null) return DEFAULT_MANIA;
		if (m == 9) return MAX_MANIA; // treat "mania": 9 as 9K (mania = 8)
		return Std.int(FlxMath.bound(m, MIN_MANIA, MAX_MANIA));
	}

	public static function getMania(?song:SwagSong):Int
	{
		var s:SwagSong = (song != null) ? song : states.PlayState.SONG;
		if (s == null) return DEFAULT_MANIA;
		if (s.mania != null)
			return clampMania(s.mania);
		if (s.keyCount != null && s.keyCount >= 1)
			return clampMania(s.keyCount - 1);
		return DEFAULT_MANIA;
	}

	public static inline function getKeyCount(?song:SwagSong):Int
	{
		return getMania(song) + 1;
	}

	static function detectMaxNoteDataInJson(songJson:Dynamic):Int
	{
		var maxD = -1;
		if (songJson == null || !Reflect.hasField(songJson, 'notes')) return maxD;
		var notesField:Dynamic = Reflect.field(songJson, 'notes');
		if (notesField == null || !Std.isOfType(notesField, Array)) return maxD;
		var sections:Array<Dynamic> = cast notesField;
		for (sec in sections)
		{
			if (sec == null) continue;
			var secNotes:Dynamic = Reflect.field(sec, 'sectionNotes');
			if (secNotes == null || !Std.isOfType(secNotes, Array)) continue;
			var arr:Array<Dynamic> = cast secNotes;
			for (n in arr)
			{
				if (n == null || !Std.isOfType(n, Array)) continue;
				var nArr:Array<Dynamic> = cast n;
				if (nArr.length < 2 || nArr[1] == null) continue;
				var d:Null<Int> = Std.isOfType(nArr[1], Int) ? cast nArr[1] : Std.parseInt(Std.string(nArr[1]));
				if (d != null && d >= 0 && d < 18 && d > maxD)
					maxD = d;
			}
		}
		return maxD;
	}

	public static function resolveManiaFromJson(songJson:Dynamic):Int
	{
		if (songJson == null) return DEFAULT_MANIA;
		var maxD:Int = detectMaxNoteDataInJson(songJson);
		var minManiaFromNotes:Int = (maxD >= 0) ? clampMania(Std.int(Math.floor(maxD / 2))) : MIN_MANIA;

		if (Reflect.hasField(songJson, 'mania'))
		{
			var rawM:Dynamic = Reflect.field(songJson, 'mania');
			if (rawM != null)
			{
				var parsed:Null<Int> = Std.isOfType(rawM, Int) ? cast rawM : Std.parseInt(Std.string(rawM));
				if (parsed != null)
				{
					var m:Int = clampMania(parsed);
					return (maxD >= (m + 1) * 2) ? Std.int(Math.max(m, minManiaFromNotes)) : m;
				}
			}
		}
		for (field in ['keyCount', 'keys', 'ammo'])
		{
			if (Reflect.hasField(songJson, field))
			{
				var rawK:Dynamic = Reflect.field(songJson, field);
				if (rawK != null)
				{
					var parsedK:Null<Int> = Std.isOfType(rawK, Int) ? cast rawK : Std.parseInt(Std.string(rawK));
					if (parsedK != null && parsedK >= 1)
					{
						// distinguish 1-based keyCount (e.g. keyCount=4 -> 4K, lanes 0..7) from
						// 0-based Leather/EK keyCount (e.g. keyCount=3 -> 4K, lanes 0..7 where maxD >= 2*3)
						if (maxD >= parsedK * 2)
							return clampMania(Std.int(Math.max(parsedK, minManiaFromNotes)));
						return clampMania(parsedK - 1);
					}
				}
			}
		}
		return (maxD >= 8) ? minManiaFromNotes : DEFAULT_MANIA;
	}

	public static inline function getColorIndex(mania:Int, lane:Int):Int
	{
		var m:Int = clampMania(mania);
		var pattern:Array<Int> = KEY_PATTERNS[m];
		var safeLane:Int = Std.int(Math.abs(lane)) % pattern.length;
		return pattern[safeLane];
	}

	public static inline function getAnimSet(colorIdx:Int):ManiaAnimSet
	{
		var idx = Std.int(FlxMath.bound(colorIdx, 0, ANIM_SETS.length - 1));
		return ANIM_SETS[idx];
	}

	public static inline function getLaneAnimSet(mania:Int, lane:Int):ManiaAnimSet
	{
		return getAnimSet(getColorIndex(mania, lane));
	}

	public static function getNoteRGB(mania:Int, lane:Int, isPixel:Bool = false):Array<FlxColor>
	{
		var cIdx:Int = getColorIndex(mania, lane);
		if (!isPixel)
		{
			if (cIdx < 4 && ClientPrefs.data != null && ClientPrefs.data.arrowRGB != null && cIdx < ClientPrefs.data.arrowRGB.length)
				return ClientPrefs.data.arrowRGB[cIdx];
			return DEFAULT_RGB[cIdx];
		}
		else
		{
			if (cIdx < 4 && ClientPrefs.data != null && ClientPrefs.data.arrowRGBPixel != null && cIdx < ClientPrefs.data.arrowRGBPixel.length)
				return ClientPrefs.data.arrowRGBPixel[cIdx];
			return DEFAULT_PIXEL_RGB[cIdx];
		}
	}

	public static inline function getLaneAccentColor(mania:Int, lane:Int):FlxColor
	{
		return getNoteRGB(mania, lane, false)[0];
	}

	public static function getLaneLabel(mania:Int, lane:Int):String
	{
		var m:Int = clampMania(mania);
		if (m == DEFAULT_MANIA)
			return ['LEFT', 'DOWN', 'UP', 'RIGHT'][Std.int(Math.abs(lane)) % 4];
		var cIdx:Int = getColorIndex(m, lane);
		return COLOR_LABELS[cIdx];
	}

	public static inline function getStrumScale(mania:Int, isPixel:Bool = false):Float
	{
		var m:Int = clampMania(mania);
		var base:Float = isPixel ? PIXEL_SCALES[m] : SCALES[m];
		if (m >= 4 && backend.WidescreenUtil.getHudWidth() > 1280 && Std.isOfType(flixel.FlxG.state, states.PlayState))
		{
			var wideMult = Math.min(1.18, backend.WidescreenUtil.getHudWidth() / 1280.0);
			return base * wideMult;
		}
		return base;
	}

	public static function getKeysArray(mania:Int):Array<String>
	{
		var m:Int = clampMania(mania);
		if (m == DEFAULT_MANIA)
			return ['note_left', 'note_down', 'note_up', 'note_right'];
		return [for (i in 0...m + 1) '${m}_key_$i'];
	}

	public static function getDefaultFlxKeys(mania:Int):Array<FlxKey>
	{
		return switch (clampMania(mania))
		{
			case 0: [SPACE];
			case 1: [D, K];
			case 2: [D, SPACE, K];
			case 3: [D, F, J, K];
			case 4: [D, F, SPACE, J, K];
			case 5: [S, D, F, J, K, L];
			case 6: [S, D, F, SPACE, J, K, L];
			case 7: [A, S, D, F, H, J, K, L];
			case 8: [A, S, D, F, SPACE, H, J, K, L];
			default: [D, F, J, K];
		};
	}

	private static function buildHandClusterCenters(totalW:Float, sideCount:Int, hasCenter:Bool, step:Float, anchorFrac:Float):Array<Float>
	{
		var leftAnchor:Float = totalW * anchorFrac;
		var rightAnchor:Float = totalW - leftAnchor;
		var halfSpan = (sideCount - 1) * 0.5;
		var centers:Array<Float> = [];

		for (k in 0...sideCount)
			centers.push(leftAnchor + (k - halfSpan) * step);
		if (hasCenter)
			centers.push(totalW * 0.5);
		for (k in 0...sideCount)
			centers.push(rightAnchor + (k - halfSpan) * step);

		return centers;
	}

	public static function getVSliceCenters(mania:Int, totalW:Float, forStrums:Bool = false):Array<Float>
	{
		var m:Int = clampMania(mania);
		return switch (m)
		{
			case 0: [totalW * 0.50];
			case 1: [totalW * 0.30, totalW * 0.70];
			case 2: [totalW * 0.24, totalW * 0.50, totalW * 0.76];
			case 3: [totalW * 0.20, totalW * 0.36, totalW * 0.64, totalW * 0.80];
			case 4: buildHandClusterCenters(totalW, 2, true, Math.min(totalW * 0.135, 165.0), 0.225);
			case 5: buildHandClusterCenters(totalW, 3, false, Math.min(totalW * 0.102, 134.0), 0.235);
			case 6: buildHandClusterCenters(totalW, 3, true, Math.min(totalW * 0.095, 122.0), 0.215);
			case 7: buildHandClusterCenters(totalW, 4, false, Math.min(totalW * 0.088, 114.0), 0.230);
			case 8: buildHandClusterCenters(totalW, 4, true, Math.min(totalW * 0.082, 106.0), 0.210);
			default: [totalW * 0.20, totalW * 0.36, totalW * 0.64, totalW * 0.80];
		};
	}

	public static function getVSliceStrumScale(mania:Int, isPixel:Bool = false):Float
	{
		var baseScale:Float = switch (clampMania(mania))
		{
			case 0, 1, 2, 3: 0.85;
			case 4: 0.72;
			case 5: 0.62;
			case 6: 0.55;
			case 7: 0.50;
			case 8: 0.46;
			default: 0.85;
		};
		return isPixel ? (baseScale / 0.7) : baseScale;
	}

	public static function getVSliceButtonSize(mania:Int):Int
	{
		return switch (clampMania(mania))
		{
			case 0, 1, 2, 3: 132;
			case 4: 112;
			case 5: 98;
			case 6: 86;
			case 7: 78;
			case 8: 72;
			default: 132;
		};
	}

	public static function getVSliceCenterY(totalH:Float):Float
	{
		var hasBottomExtras:Bool = (ClientPrefs.data != null && ClientPrefs.data.extraKey > 0 && ClientPrefs.data.hitboxLocation != 'Top');
		return totalH - (hasBottomExtras ? 120 : 114);
	}

	public static final PORT_KEY_OPTIONS:Array<String> = ['Off', '4K', '5K', '6K', '7K', '8K', '9K'];

	public static function getConfiguredPortKeys():Int
	{
		var raw:Dynamic = ClientPrefs.getGameplaySetting('portkeys', 'Off');
		if (raw == null) return 0;
		var s:String = StringTools.trim(Std.string(raw)).toUpperCase();
		if (s.length == 0 || s == 'OFF' || s == '0') return 0;
		if (StringTools.endsWith(s, 'K')) s = s.substr(0, s.length - 1);
		var parsed:Null<Int> = Std.parseInt(s);
		if (parsed == null || parsed < 1 || parsed > 9) return 0;
		return parsed;
	}

	public static function portSongToKeys(
		song:SwagSong,
		targetKeys:Int,
		?oldKeysOverride:Null<Int> = null,
		cloneNoteArrays:Bool = true
	):{oldKeys:Int, targetKeys:Int, total:Int, dropped:Int, changed:Bool}
	{
		targetKeys = Std.int(FlxMath.bound(targetKeys, 1, 9));
		var oldKeys:Int = (oldKeysOverride != null && oldKeysOverride >= 1) ? oldKeysOverride : getKeyCount(song);
		if (oldKeys < 1) oldKeys = 4;
		if (song == null || song.notes == null || (oldKeysOverride == null && oldKeys == targetKeys))
			return {oldKeys: oldKeys, targetKeys: targetKeys, total: 0, dropped: 0, changed: false};

		var oppEntries:Array<{sec:SwagSection, raw:Array<Dynamic>, time:Float, srcLane:Int, sus:Float, drop:Bool}> = [];
		var plrEntries:Array<{sec:SwagSection, raw:Array<Dynamic>, time:Float, srcLane:Int, sus:Float, drop:Bool}> = [];

		for (sec in song.notes)
		{
			if (sec == null || sec.sectionNotes == null) continue;
			for (ni in 0...sec.sectionNotes.length)
			{
				var n:Array<Dynamic> = sec.sectionNotes[ni];
				if (n == null || n.length < 2) continue;
				if (cloneNoteArrays)
				{
					n = n.copy();
					sec.sectionNotes[ni] = n;
				}
				var rawCol = Std.int(n[1]);
				if (rawCol < 0) continue; // event note
				var isSecondHalf = (rawCol >= oldKeys);
				var srcLane:Int = isSecondHalf ? ((rawCol - oldKeys) % oldKeys) : (rawCol % oldKeys);
				if (srcLane < 0) srcLane = 0;
				var isPlayerSide:Bool = sec.mustHitSection ? !isSecondHalf : isSecondHalf;
				var t:Float = (n[0] != null) ? Std.parseFloat(Std.string(n[0])) : 0.0;
				if (Math.isNaN(t)) t = 0.0;
				var sus:Float = (n.length > 2 && n[2] != null) ? Std.parseFloat(Std.string(n[2])) : 0.0;
				if (Math.isNaN(sus) || sus < 0) sus = 0.0;

				var item = {sec: sec, raw: n, time: t, srcLane: srcLane, sus: sus, drop: false};
				if (isPlayerSide) plrEntries.push(item);
				else oppEntries.push(item);
			}
		}

		var portedOpp:Int = portSideStreamToKeys(oppEntries, false, oldKeys, targetKeys);
		var portedPlr:Int = portSideStreamToKeys(plrEntries, true, oldKeys, targetKeys);

		var dropped = 0;
		for (list in [oppEntries, plrEntries])
		{
			for (e in list)
			{
				if (e.drop && e.sec != null && e.sec.sectionNotes != null)
				{
					if (e.sec.sectionNotes.remove(e.raw))
						dropped++;
				}
			}
		}

		song.mania = targetKeys - 1;
		Reflect.setField(song, 'keyCount', targetKeys);
		return {oldKeys: oldKeys, targetKeys: targetKeys, total: portedOpp + portedPlr, dropped: dropped, changed: true};
	}

	public static function portSideStreamToKeys(
		entries:Array<{sec:SwagSection, raw:Array<Dynamic>, time:Float, srcLane:Int, sus:Float, drop:Bool}>,
		isPlayerSide:Bool,
		oldKeys:Int,
		targetKeys:Int
	):Int
	{
		if (entries == null || entries.length == 0) return 0;

		entries.sort(function(a, b)
		{
			if (Math.abs(a.time - b.time) > 0.5)
				return (a.time < b.time) ? -1 : 1;
			return a.srcLane - b.srcLane;
		});

		var chords:Array<Array<{sec:SwagSection, raw:Array<Dynamic>, time:Float, srcLane:Int, sus:Float, drop:Bool}>> = [];
		for (e in entries)
		{
			if (chords.length > 0 && Math.abs(e.time - chords[chords.length - 1][0].time) <= 12.0)
				chords[chords.length - 1].push(e);
			else
				chords.push([e]);
		}

		var voicings:Array<Array<Int>> = [];
		if (targetKeys > oldKeys)
		{
			if (oldKeys == 4)
			{
				switch (targetKeys)
				{
					case 5:
						voicings = [[0, 1, 3, 4], [0, 2, 3, 4], [0, 1, 2, 4], [0, 2, 1, 3], [1, 2, 3, 4], [0, 1, 2, 3]];
					case 6:
						voicings = [[0, 2, 3, 5], [1, 2, 4, 5], [0, 1, 3, 4], [0, 2, 4, 5], [0, 1, 4, 5], [1, 3, 4, 5], [0, 1, 2, 4], [1, 2, 3, 5]];
					case 7:
						voicings = [[0, 2, 4, 6], [1, 3, 5, 6], [0, 1, 3, 5], [1, 2, 4, 5], [0, 3, 4, 6], [0, 2, 3, 5], [1, 3, 4, 6], [2, 3, 4, 6]];
					case 8:
						voicings = [[0, 2, 5, 7], [1, 3, 4, 6], [0, 3, 4, 7], [1, 2, 5, 6], [0, 1, 4, 6], [1, 3, 5, 7], [0, 2, 4, 6], [2, 3, 6, 7]];
					case 9:
						voicings = [[0, 2, 6, 8], [1, 3, 5, 7], [0, 4, 5, 8], [1, 2, 4, 7], [0, 3, 4, 7], [1, 4, 6, 8], [0, 2, 5, 7], [2, 3, 5, 8]];
					default:
				}
			}
			if (voicings.length == 0)
			{
				var vBase:Array<Int> = [];
				var vShift:Array<Int> = [];
				for (i in 0...oldKeys)
				{
					var exact:Float = (oldKeys <= 1) ? 0.0 : (i * (targetKeys - 1)) / (oldKeys - 1);
					var b = Std.int(FlxMath.bound(Math.round(exact), 0, targetKeys - 1));
					if (i > 0 && b <= vBase[i - 1]) b = Std.int(Math.min(targetKeys - 1, vBase[i - 1] + 1));
					vBase.push(b);
					var nudge:Int = (i * 2 < oldKeys) ? 1 : -1;
					var s = Std.int(FlxMath.bound(b + nudge, 0, targetKeys - 1));
					vShift.push(s);
				}
				for (i in 1...vShift.length)
					if (vShift[i] <= vShift[i - 1]) vShift[i] = Std.int(Math.min(targetKeys - 1, vShift[i - 1] + 1));
				voicings.push(vBase);
				voicings.push(vShift);
			}
		}

		var leftMax = Std.int(Math.floor(targetKeys * 0.5)) - 1;
		var rightMin = Std.int(Math.ceil(targetKeys * 0.5));
		inline function handOf(lane:Int):Int
		{
			if (targetKeys <= 1) return 0;
			if (lane <= leftMax) return -1;
			if (lane >= rightMin) return 1;
			return 0;
		}

		var laneBusyUntil:Array<Float> = [for (_ in 0...targetKeys) -999999.0];
		var laneLastEntry:Array<{sec:SwagSection, raw:Array<Dynamic>, time:Float, srcLane:Int, sus:Float, drop:Bool}> = [for (_ in 0...targetKeys) null];
		var laneUseCount:Array<Int> = [for (_ in 0...targetKeys) 0];

		var lastTime = -999999.0;
		var lastSrc = -1;
		var lastDst = -1;
		var prevSrc = -1;
		var prevDst = -1;
		var sameHandStreak = 0;
		var lastHand = 0;
		var phraseIndex = 0;
		var notesInPhrase = 0;
		var totalAssigned = 0;

		// deterministic seeded xorshift PRNG derived from chart structure & timestamps
		// produces varied, multikey chart patterns while staying synced in online matches
		var rngState:Int = (oldKeys * 73856093) ^ (targetKeys * 19349663) ^ (entries.length * 83492791) ^ 0x51F2A3;
		var sampleCount = Std.int(Math.min(entries.length, 24));
		for (si in 0...sampleCount)
		{
			var se = entries[si];
			rngState ^= Std.int(Math.round(se.time * 0.5)) * (si + 17) ^ (se.srcLane * 26544357);
			rngState = (rngState << 13) ^ (rngState >>> 19);
		}
		if (rngState == 0) rngState = 0x13579BDF;
		inline function nextRand(bound:Int):Int
		{
			if (bound <= 1) return 0;
			var x:Int = rngState;
			x ^= x << 13;
			x ^= x >>> 17;
			x ^= x << 5;
			rngState = (x != 0) ? x : 0x2468ACE1;
			return (rngState & 0x7FFFFFFF) % bound;
		}

		// pattern engine for lively repeated-note runs, cascades, split-hand rolls, and zig-zags
		var sameSrcRunLen = 0;
		var trillLockCount = 0;
		var runPatternType:Int = nextRand(7); // 0=stairUp, 1=stairDown, 2=splitRoll, 3=inward, 4=outward, 5=zigzag, 6=altHandSweep
		var runPatternStep = 0;
		var runZigDir:Int = (nextRand(2) == 0) ? 1 : -1;
		var runStepOffset:Int = nextRand(targetKeys);
		var flowDir = 1;
		var activeVoicingIdx:Int = (voicings.length > 0) ? nextRand(voicings.length) : 0;

		function buildInwardSeq(k:Int):Array<Int>
		{
			var seq:Array<Int> = [];
			var lo = 0;
			var hi:Int = k - 1;
			while (lo <= hi)
			{
				seq.push(lo);
				if (hi != lo) seq.push(hi);
				lo++;
				hi--;
			}
			return seq;
		}
		function buildSplitRollSeq(k:Int, rightFirst:Bool):Array<Int>
		{
			var seq:Array<Int> = [];
			var half = Std.int(Math.ceil(k * 0.5));
			for (i in 0...half)
			{
				var l:Int = i;
				var r:Int = half + i;
				if (rightFirst)
				{
					if (r < k) seq.push(r);
					seq.push(l);
				}
				else
				{
					seq.push(l);
					if (r < k) seq.push(r);
				}
			}
			return seq;
		}
		var inwardSeq:Array<Int> = buildInwardSeq(targetKeys);
		var outwardSeq:Array<Int> = inwardSeq.copy();
		outwardSeq.reverse();
		var splitLSeq:Array<Int> = buildSplitRollSeq(targetKeys, false);
		var splitRSeq:Array<Int> = buildSplitRollSeq(targetKeys, true);

		inline function pickPatternLane(anchor:Int, pType:Int, step:Int):Int
		{
			if (targetKeys <= 1) return 0;
			return switch (pType)
			{
				case 0: // full rolling ascending staircase
					(anchor + step) % targetKeys;
				case 1: // full rolling descending staircase
					((anchor - step) % targetKeys + targetKeys) % targetKeys;
				case 2: // alternating split-hand roll (e.g. 0-3-1-4-2-5 in 6K, 0-4-1-5-2-6-3-7 in 8K)
					var s = ((runStepOffset & 1) == 0) ? splitLSeq : splitRSeq;
					s[(step + runStepOffset) % s.length];
				case 3: // inward spiral cascade (outside -> center)
					inwardSeq[(step + runStepOffset) % inwardSeq.length];
				case 4: // outward cascade burst (center -> outside)
					outwardSeq[(step + runStepOffset) % outwardSeq.length];
				case 5: // bouncing zig-zag wave spanning all lanes
					var span:Int = (targetKeys - 1) * 2;
					var pos:Int = (span > 0) ? (((anchor + step * runZigDir) % span + span) % span) : 0;
					(pos < targetKeys) ? pos : (span - pos);
				default: // alternating-hand sweep visiting varied fingers instead of repeating 2 mirrored keys
					var wantRight = (lastHand <= 0);
					var loB:Int = wantRight ? rightMin : 0;
					var hiB:Int = wantRight ? (targetKeys - 1) : leftMax;
					if (hiB < loB) { loB = 0; hiB = targetKeys - 1; }
					var width:Int = hiB - loB + 1;
					var pick:Int = loB + ((step + runStepOffset + nextRand(width)) % width);
					if (pick == prevDst && width > 1)
						pick = loB + ((pick - loB + 1) % width);
					pick;
			};
		}

		inline function isLaneFree(lane:Int, t:Float, used:Array<Bool>):Bool
		{
			return lane >= 0 && lane < targetKeys && !used[lane] && laneBusyUntil[lane] <= t;
		}

		function mapVoicing(srcLane:Int, pIdx:Int):Int
		{
			if (targetKeys <= 1) return 0;
			if (targetKeys == oldKeys) return Std.int(FlxMath.bound(srcLane, 0, targetKeys - 1));
			if (targetKeys > oldKeys && voicings.length > 0)
			{
				var v = voicings[pIdx % voicings.length];
				var si = Std.int(FlxMath.bound(srcLane, 0, v.length - 1));
				return v[si];
			}
			return Std.int(FlxMath.bound(Math.floor(srcLane * targetKeys / oldKeys), 0, targetKeys - 1));
		}

		function pickNearestFreeLane(preferred:Int, t:Float, used:Array<Bool>, dirBias:Int, avoidLane:Int = -1):Int
		{
			var pref = Std.int(FlxMath.bound(preferred, 0, targetKeys - 1));
			if (pref != avoidLane && isLaneFree(pref, t, used)) return pref;

			var best = -1;
			var bestScore = 1e9;
			for (l in 0...targetKeys)
			{
				if (!isLaneFree(l, t, used)) continue;
				var dist = Math.abs(l - pref);
				var avoidPen:Float = (l == avoidLane) ? 2.6 : 0.0;
				var biasPen:Float = (dirBias != 0 && ((l - pref) * dirBias < 0)) ? 0.35 : 0.0;
				var balPen = laneUseCount[l] * 0.06;
				var recentPen:Float = (l == prevDst && trillLockCount >= 3) ? 1.15 : 0.0;
				var score:Float = dist + avoidPen + biasPen + balPen + recentPen;
				if (score < bestScore)
				{
					bestScore = score;
					best = l;
				}
			}
			if (best != -1) return best;

			var soonest = -1;
			var soonestEnd = 1e12;
			for (l in 0...targetKeys)
			{
				if (used[l]) continue;
				if (laneBusyUntil[l] < soonestEnd)
				{
					soonestEnd = laneBusyUntil[l];
					soonest = l;
				}
			}
			if (soonest != -1 && laneLastEntry[soonest] != null)
			{
				var prevE = laneLastEntry[soonest];
				var maxAllowedSus = Math.max(0.0, (t - prevE.time) - 35.0);
				if (prevE.sus > maxAllowedSus)
				{
					prevE.sus = maxAllowedSus;
					if (prevE.raw.length > 2) prevE.raw[2] = maxAllowedSus;
				}
				laneBusyUntil[soonest] = t - 1.0;
			}
			return soonest;
		}

		for (chord in chords)
		{
			var t:Float = chord[0].time;
			var dt:Float = t - lastTime;

			var uniqueChord:Array<{sec:SwagSection, raw:Array<Dynamic>, time:Float, srcLane:Int, sus:Float, drop:Bool}> = [];
			var seenSrc:Map<Int, Bool> = new Map();
			for (e in chord)
			{
				if (seenSrc.exists(e.srcLane))
				{
					e.drop = true;
					continue;
				}
				seenSrc.set(e.srcLane, true);
				uniqueChord.push(e);
			}
			if (uniqueChord.length == 0) continue;

			if (lastTime > -900000.0 && (dt >= 380.0 || (dt >= 210.0 && notesInPhrase >= 12) || notesInPhrase >= 20))
			{
				phraseIndex++;
				notesInPhrase = 0;
				sameHandStreak = 0;
				trillLockCount = 0;
				if (voicings.length > 1)
				{
					var nextV:Int = nextRand(voicings.length);
					if (nextV == activeVoicingIdx) nextV = (activeVoicingIdx + 1 + nextRand(voicings.length - 1)) % voicings.length;
					activeVoicingIdx = nextV;
				}
				runPatternType = nextRand(7);
				runPatternStep = 0;
				runStepOffset = nextRand(targetKeys);
				runZigDir = (nextRand(2) == 0) ? 1 : -1;
			}

			var usedInChord:Array<Bool> = [for (_ in 0...targetKeys) false];

			if (uniqueChord.length == 1)
			{
				var e = uniqueChord[0];
				var src:Int = e.srcLane;
				var dirBias:Int = (lastSrc >= 0) ? ((src > lastSrc) ? 1 : ((src < lastSrc) ? -1 : 0)) : 0;
				var avoidLane = -1;
				var cand:Int;

				if (targetKeys == oldKeys)
				{
					cand = src;
					sameSrcRunLen = 0;
					trillLockCount = 0;
				}
				else if (lastSrc >= 0 && src == lastSrc && dt < 310.0 && targetKeys > oldKeys)
				{
					sameSrcRunLen++;
					trillLockCount = 0;
					if (sameSrcRunLen == 1 || (sameSrcRunLen % 8 == 0))
					{
						var nextP:Int = nextRand(7);
						if (nextP == runPatternType) nextP = (runPatternType + 1 + nextRand(6)) % 7;
						runPatternType = nextP;
						runPatternStep = 1;
						runStepOffset = nextRand(targetKeys);
						runZigDir = (lastDst >= rightMin) ? -1 : 1;
					}
					else
					{
						runPatternStep++;
					}
					// keep occasional intentional slow pulse double-tap only when well spaced, never infinite 2-lane lock
					if (dt >= 250.0 && sameSrcRunLen == 1 && nextRand(3) == 0)
					{
						cand = lastDst;
					}
					else
					{
						var patAnchor:Int = (lastDst >= 0) ? lastDst : mapVoicing(src, activeVoicingIdx);
						cand = (runPatternType == 0 || runPatternType == 1 || runPatternType == 5)
							? pickPatternLane(patAnchor, runPatternType, 1)
							: pickPatternLane(patAnchor, runPatternType, runPatternStep);
						if (runPatternType == 5 && (cand <= 0 || cand >= targetKeys - 1))
							runZigDir = (cand <= 0) ? 1 : -1;
						avoidLane = lastDst;
					}
				}
				else if (prevSrc >= 0 && src == prevSrc && src != lastSrc && dt < 280.0 && trillLockCount < 4 && isLaneFree(prevDst, t, usedInChord))
				{
					sameSrcRunLen = 0;
					trillLockCount++;
					cand = prevDst;
					avoidLane = lastDst;
				}
				else if (lastSrc >= 0 && Math.abs(src - lastSrc) == 1 && dt < 250.0 && targetKeys > oldKeys)
				{
					sameSrcRunLen = 0;
					trillLockCount = 0;
					var stepDir:Int = (src > lastSrc) ? 1 : -1;
					flowDir = stepDir;
					var stride:Int = (targetKeys >= 7 && dt < 165.0 && nextRand(5) == 0) ? 2 : 1;
					var stepped:Int = lastDst + stepDir * stride;
					if (stepped < 0)
						stepped = (nextRand(2) == 0) ? (targetKeys - 1) : 1;
					else if (stepped >= targetKeys)
						stepped = (nextRand(2) == 0) ? 0 : (targetKeys - 2);
					cand = stepped;
					avoidLane = lastDst;
				}
				else
				{
					sameSrcRunLen = 0;
					// break long trills into rotating split-hand voicings so patterns evolve across all keys
					if (prevSrc >= 0 && src == prevSrc && trillLockCount >= 4 && voicings.length > 1)
					{
						activeVoicingIdx = (activeVoicingIdx + 1 + nextRand(voicings.length - 1)) % voicings.length;
						trillLockCount = 0;
					}
					var baseLane:Int = mapVoicing(src, activeVoicingIdx);
					cand = baseLane;
					if (targetKeys > oldKeys)
					{
						// shift into unused neighboring lane of the same musical side when repeating a phrase shape
						if (cand == prevDst && dt < 260.0 && nextRand(2) == 0)
						{
							var nudge:Int = (flowDir >= 0) ? 1 : -1;
							if (cand + nudge >= 0 && cand + nudge < targetKeys && cand + nudge != lastDst)
								cand += nudge;
							else if (cand - nudge >= 0 && cand - nudge < targetKeys && cand - nudge != lastDst)
								cand -= nudge;
						}
						if (dt < 240.0 && lastHand != 0 && sameHandStreak >= 2 && handOf(cand) == lastHand)
						{
							var wantR = (lastHand < 0);
							var loH:Int = wantR ? rightMin : 0;
							var hiH:Int = wantR ? (targetKeys - 1) : leftMax;
							if (hiH >= loH)
								cand = loH + ((src + activeVoicingIdx + nextRand(hiH - loH + 1)) % (hiH - loH + 1));
						}
					}
					if (lastSrc >= 0 && src != lastSrc && targetKeys > 1)
						avoidLane = lastDst;
				}

				var chosen:Int = pickNearestFreeLane(cand, t, usedInChord, dirBias, avoidLane);
				if (chosen < 0)
				{
					e.drop = true;
				}
				else
				{
					usedInChord[chosen] = true;
					var isLocalSecond:Bool = e.sec.mustHitSection ? !isPlayerSide : isPlayerSide;
					e.raw[1] = isLocalSecond ? (targetKeys + chosen) : chosen;
					laneBusyUntil[chosen] = t + e.sus + 25.0;
					laneLastEntry[chosen] = e;
					laneUseCount[chosen]++;

					var curH:Int = handOf(chosen);
					if (curH != 0 && curH == lastHand) sameHandStreak++;
					else { lastHand = curH; sameHandStreak = (curH != 0) ? 1 : 0; }

					prevSrc = lastSrc;
					prevDst = lastDst;
					lastSrc = src;
					lastDst = chosen;
					lastTime = t;
					notesInPhrase++;
					totalAssigned++;
				}
			}
			else
			{
				var count = Std.int(Math.min(uniqueChord.length, targetKeys));
				var desired:Array<Int> = [];
				for (ci in 0...count)
					desired.push(mapVoicing(uniqueChord[ci].srcLane, activeVoicingIdx));

				for (ci in 1...desired.length)
				{
					if (desired[ci] <= desired[ci - 1])
						desired[ci] = desired[ci - 1] + 1;
				}
				if (desired.length > 0 && desired[desired.length - 1] >= targetKeys)
				{
					var over:Int = desired[desired.length - 1] - (targetKeys - 1);
					for (ci in 0...desired.length)
						desired[ci] = Std.int(Math.max(ci, desired[ci] - over));
				}

				var chosenLanes:Array<Int> = [];
				for (ci in 0...uniqueChord.length)
				{
					var e = uniqueChord[ci];
					if (ci >= targetKeys)
					{
						e.drop = true;
						continue;
					}
					var pref:Int = desired[ci];
					var chosen:Int = pickNearestFreeLane(pref, t, usedInChord, 1, -1);
					if (chosen < 0)
					{
						e.drop = true;
						continue;
					}
					usedInChord[chosen] = true;
					chosenLanes.push(chosen);
					var isLocalSecond:Bool = e.sec.mustHitSection ? !isPlayerSide : isPlayerSide;
					e.raw[1] = isLocalSecond ? (targetKeys + chosen) : chosen;
					laneBusyUntil[chosen] = t + e.sus + 25.0;
					laneLastEntry[chosen] = e;
					laneUseCount[chosen]++;
					totalAssigned++;
				}
				if (chosenLanes.length > 0)
				{
					sameHandStreak = 0;
					lastHand = 0;
					prevSrc = lastSrc;
					prevDst = lastDst;
					lastSrc = uniqueChord[uniqueChord.length - 1].srcLane;
					lastDst = chosenLanes[chosenLanes.length - 1];
					lastTime = t;
					notesInPhrase += chosenLanes.length;
				}
			}
		}

		return totalAssigned;
	}

	public static function getPortedLanesForDir4(keyCount:Int, dir4:Int):Array<Int>
	{
		if (keyCount <= 0) return [];
		var d = Std.int(Math.max(0, Math.min(3, dir4)));
		if (keyCount == 4) return [d];
		if (keyCount < 4)
		{
			var mapped = Std.int(Math.floor(d * keyCount / 4.0));
			if (mapped >= keyCount) mapped = keyCount - 1;
			return [mapped];
		}
		var out:Array<Int> = [];
		for (lane in 0...keyCount)
		{
			if (getPortedDir4ForLane(keyCount, lane) == d)
				out.push(lane);
		}
		if (out.length == 0) out.push(getPortedPrimaryLane(keyCount, d));
		return out;
	}

	public static inline function getPortedDir4ForLane(keyCount:Int, lane:Int):Int
	{
		if (keyCount <= 1) return 0;
		var clamped:Int = lane < 0 ? 0 : (lane >= keyCount ? keyCount - 1 : lane);
		if (keyCount == 4) return clamped;
		var d = Std.int(Math.floor(clamped * 4.0 / keyCount));
		return d < 0 ? 0 : (d > 3 ? 3 : d);
	}

	public static inline function getPortedPrimaryLane(keyCount:Int, dir4:Int):Int
	{
		if (keyCount <= 1) return 0;
		var d:Int = dir4 < 0 ? 0 : (dir4 > 3 ? 3 : dir4);
		if (keyCount == 4) return d;
		if (d == 0) return 0;
		if (d == 3) return keyCount - 1;
		if (keyCount < 4)
		{
			var mapped = Std.int(Math.floor(d * keyCount / 4.0));
			return mapped >= keyCount ? (keyCount - 1) : mapped;
		}
		var firstMatch = Std.int(Math.ceil(d * keyCount / 4.0));
		return firstMatch >= keyCount ? (keyCount - 1) : firstMatch;
	}
}
