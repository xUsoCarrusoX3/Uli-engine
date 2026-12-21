package backend;

import backend.Song.SwagSong;

using StringTools;

class OverchartUtil
{
	public static final OPTIONS:Array<String> = ['Off', 'Plus', 'Insane', 'Overdrive'];

	public static function parseLevel(raw:Dynamic):Int
	{
		if (raw == null) return 0;
		if (Std.isOfType(raw, Int))
		{
			var iv:Int = cast raw;
			return iv < 0 ? 0 : (iv > 3 ? 3 : iv);
		}
		var s:String = Std.string(raw).trim().toLowerCase();
		return switch (s)
		{
			case '1', 'plus', 'hard+', 'normal+': 1;
			case '2', 'insane', 'dense': 2;
			case '3', 'overdrive', 'extreme', 'max': 3;
			default: 0;
		};
	}

	public static function getConfiguredLevel():Int
	{
		var raw:Dynamic = ClientPrefs.getGameplaySetting('overchart');
		return parseLevel(raw);
	}

	public static function getLevelLabel(level:Int):String
	{
		if (level <= 0) return 'Off';
		if (level >= OPTIONS.length) return OPTIONS[OPTIONS.length - 1];
		return OPTIONS[level];
	}

	static inline function isHazardNoteType(rawType:Dynamic):Bool
	{
		if (rawType == null) return false;
		var s:String = Std.string(rawType).trim().toLowerCase();
		if (s.length == 0 || s == 'normal' || s == 'alt animation' || s == 'gf sing' || s == 'no animation')
			return false;
		return s.indexOf('hurt') >= 0 || s.indexOf('mine') >= 0 || s.indexOf('kill') >= 0
			|| s.indexOf('death') >= 0 || s.indexOf('bomb') >= 0 || s.indexOf('poison') >= 0
			|| s.indexOf('fire') >= 0 || s.indexOf('halo') >= 0 || s.indexOf('static') >= 0
			|| s.indexOf('dodge') >= 0 || s.indexOf('bullet') >= 0 || s.indexOf('warning') >= 0;
	}

	static inline function hashSeed(str:String):Int
	{
		var h = 216613626;
		for (i in 0...str.length)
		{
			h = (h ^ str.charCodeAt(i)) * 16777619;
			h = h & 0x7FFFFFFF;
		}
		return h == 0 ? 1337 : h;
	}

	static inline function nextRand(state:Array<Int>):Float
	{
		var x:Int = state[0];
		x = (x * 1103515245 + 12345) & 0x7FFFFFFF;
		state[0] = x;
		return (x % 10000) / 10000.0;
	}

	static function augmentSideNotes(
		sideNotes:Array<{t:Float, lane:Int, sus:Float, hazard:Bool, noteType:Dynamic}>,
		keyCount:Int,
		level:Int,
		stepMs:Float,
		isPrimarySide:Bool,
		rng:Array<Int>,
		emit:(Float, Int, Float, Dynamic)->Void
	):Int
	{
		var minNotesToAugment:Int = isPrimarySide ? 2 : 3;
		if (sideNotes.length < minNotesToAugment) return 0;

		var minSubdivMs:Float = switch (level)
		{
			case 1: stepMs * 0.90;
			case 2: stepMs * 0.68;
			default: stepMs * 0.48;
		};
		var maxPhraseGapMs:Float = switch (level)
		{
			case 1: stepMs * 3.8;
			case 2: stepMs * 4.2;
			default: stepMs * 4.5;
		};

		sideNotes.sort(function(a, b) return a.t < b.t ? -1 : (a.t > b.t ? 1 : a.lane - b.lane));

		var occupied:Array<{t:Float, lane:Int, endT:Float}> = [];
		for (n in sideNotes)
			occupied.push({t: n.t, lane: n.lane, endT: n.t + n.sus});

		function isLaneFree(t:Float, lane:Int, padMs:Float):Bool
		{
			for (o in occupied)
			{
				if (o.lane != lane) continue;
				if (t >= o.t - padMs && t <= o.endT + padMs)
					return false;
			}
			return true;
		}

		function findFreeLane(preferred:Array<Int>, t:Float, padMs:Float):Int
		{
			for (l in preferred)
			{
				var norm:Int = ((l % keyCount) + keyCount) % keyCount;
				if (isLaneFree(t, norm, padMs)) return norm;
			}
			for (l in 0...keyCount)
			{
				if (isLaneFree(t, l, padMs)) return l;
			}
			return -1;
		}

		// group simultaneous chords into rhythmic beats (inheriting non-hazard noteType)
		var beats:Array<{t:Float, lanes:Array<Int>, susLane:Int, maxSus:Float, hasHazard:Bool, noteType:Dynamic}> = [];
		for (n in sideNotes)
		{
			if (beats.length > 0 && Math.abs(n.t - beats[beats.length - 1].t) <= 8.0)
			{
				var b = beats[beats.length - 1];
				if (b.lanes.indexOf(n.lane) < 0) b.lanes.push(n.lane);
				if (n.hazard) b.hasHazard = true;
				if (n.sus > b.maxSus) { b.maxSus = n.sus; b.susLane = n.lane; }
			}
			else
			{
				beats.push({
					t: n.t,
					lanes: [n.lane],
					susLane: n.sus > 0 ? n.lane : -1,
					maxSus: n.sus,
					hasHazard: n.hazard,
					noteType: n.noteType
				});
			}
		}
		if (beats.length < minNotesToAugment) return 0;

		var totalAdded = 0;
		var padMs = Math.max(24.0, minSubdivMs * 0.44);

		// 6 coherent FNF pattern archetypes (rotate per musical phrase)
		// 0=staircase, 1=trill, 2=zigzag,
		var maxPattern:Int = (level == 1) ? 3 : (level == 2 ? 5 : 6);
		var patternKind = Std.int(Math.floor(nextRand(rng) * maxPattern));
		var rollDir:Int = (nextRand(rng) < 0.5) ? 1 : -1;
		var zigzagSeq:Array<Int> = (keyCount == 4)
			? ((rollDir > 0) ? [0, 2, 1, 3] : [3, 1, 2, 0])
			: [for (k in 0...keyCount) (k * 2) % keyCount];
		var patternStep = 0;

		function nextPatternLane(prevLane:Int, nextLane:Int, t:Float, stepIdx:Int):Int
		{
			var mirror:Int = (keyCount - 1) - prevLane;
			var prefs:Array<Int> = switch (patternKind)
			{
				case 0: // staircase
					[prevLane + rollDir, prevLane + rollDir * 2, mirror];
				case 1: // trill
					var trillPartner:Int = (keyCount == 4) ? ((prevLane + 2) % 4) : mirror;
					(stepIdx % 2 == 0) ? [trillPartner, mirror, prevLane + rollDir] : [prevLane, prevLane - rollDir, trillPartner];
				case 2: // zigzag / candle
					var zL:Int = zigzagSeq[(stepIdx + prevLane) % zigzagSeq.length];
					[zL, zigzagSeq[(stepIdx + prevLane + 1) % zigzagSeq.length], mirror];
				case 3: // jumpstream
					[prevLane + rollDir, mirror, prevLane - rollDir];
				case 4: // minijack
					(stepIdx == 1) ? [prevLane, prevLane + rollDir] : [mirror, prevLane + rollDir, prevLane - rollDir];
				default: // anchor_roll
					(stepIdx % 2 == 1) ? [prevLane + rollDir, prevLane + rollDir * 2, mirror] : [mirror, prevLane - rollDir];
			};
			if (patternKind != 4 && prefs.length > 1 && ((prefs[0] % keyCount) + keyCount) % keyCount == nextLane)
			{
				var first = prefs.shift();
				prefs.push(first);
			}
			return findFreeLane(prefs, t, padMs);
		}

		for (bi in 0...beats.length)
		{
			var cur = beats[bi];
			if (cur.hasHazard) continue;

			// rotate pattern every ~8 beats on long Codename strumlines for musical variety
			if (bi > 0 && bi % 8 == 0)
			{
				patternKind = Std.int(Math.floor(nextRand(rng) * maxPattern));
				if (nextRand(rng) < 0.45) rollDir = -rollDir;
			}

			var prevGap:Float = (bi > 0) ? (cur.t - beats[bi - 1].t) : 999999.0;
			var nextGap:Float = (bi + 1 < beats.length) ? (beats[bi + 1].t - cur.t) : 999999.0;
			var inActivePhrase = (prevGap <= maxPhraseGapMs || nextGap <= maxPhraseGapMs);
			if (!inActivePhrase) continue;

			// a. SUSTAIN SUPPORT: clean rhythmic off-lane taps WHILE holding a sustain
			if (cur.maxSus >= stepMs * 1.55)
			{
				var susStep:Float = (level == 1) ? (stepMs * 2.0) : stepMs;
				var holdLane:Int = cur.susLane >= 0 ? cur.susLane : cur.lanes[0];
				var usableEnd:Float = cur.t + cur.maxSus - (stepMs * 0.65);
				var tapT:Float = cur.t + susStep;
				var lastTapLane:Int = (keyCount - 1) - holdLane;
				var tapCount = 0;
				var maxTapsPerSus:Int = (level == 1) ? 2 : (level == 2 ? 4 : 6);

				while (tapT <= usableEnd && tapCount < maxTapsPerSus)
				{
					var pref:Array<Int> = [
						(lastTapLane + rollDir + keyCount) % keyCount,
						(keyCount - 1) - holdLane,
						(holdLane + 2) % keyCount,
						(holdLane + 1) % keyCount
					];
					var chosen = -1;
					for (pl in pref)
					{
						if (pl != holdLane && isLaneFree(tapT, pl, padMs))
						{
							chosen = pl;
							break;
						}
					}
					if (chosen >= 0)
					{
						emit(tapT, chosen, 0.0, cur.noteType);
						occupied.push({t: tapT, lane: chosen, endT: tapT});
						lastTapLane = chosen;
						tapCount++;
						totalAdded++;
					}
					tapT += susStep;
				}
			}

			// b. coherent chords / jumps
			var baseChordChance:Float = switch (level)
			{
				case 1: (patternKind == 3 ? 0.30 : 0.14);
				case 2: (patternKind == 3 ? 0.50 : 0.28);
				default: (patternKind == 3 ? 0.62 : 0.40);
			};
			if (!isPrimarySide) baseChordChance *= 0.6;
			var maxChordSize:Int = (level >= 3 && keyCount >= 4) ? 3 : 2;

			if (cur.lanes.length < maxChordSize && cur.maxSus <= 0 && nextRand(rng) < baseChordChance)
			{
				var rootL:Int = cur.lanes[0];
				var mirrorL:Int = (keyCount - 1) - rootL;
				var cLane:Int = findFreeLane([mirrorL, (rootL + 2) % keyCount, (rootL + 1) % keyCount], cur.t, padMs);
				if (cLane >= 0 && cur.lanes.indexOf(cLane) < 0)
				{
					emit(cur.t, cLane, 0.0, cur.noteType);
					occupied.push({t: cur.t, lane: cLane, endT: cur.t});
					cur.lanes.push(cLane);
					totalAdded++;
				}
			}

			// c. PHRASE-INTERNAL RHYTHMIC PATTERNS between cur and next beat
			if (bi + 1 >= beats.length) continue;
			var nxt = beats[bi + 1];
			if (nxt.hasHazard) continue;

			var gap:Float = nxt.t - cur.t;
			if (gap > maxPhraseGapMs || gap < minSubdivMs * 1.6) continue;
			if (cur.maxSus >= gap * 0.65) continue;

			var subCount = 0;
			if (level == 1)
			{
				if (gap >= stepMs * 1.75 && nextRand(rng) < 0.70) subCount = 1;
			}
			else if (level == 2)
			{
				if (gap >= stepMs * 2.8) subCount = 2;
				else if (gap >= stepMs * 1.35) subCount = 1;
			}
			else
			{
				if (gap >= stepMs * 3.4) subCount = 3;
				else if (gap >= stepMs * 2.0) subCount = 2;
				else if (gap >= stepMs * 1.05) subCount = 1;
			}
			if (subCount <= 0) continue;

			// overdrive (max tier): rhythmic BPM-snapped sustains inside longer vocal phrase gaps
			if (level >= 3 && gap >= stepMs * 2.25 && cur.maxSus <= 0 && nextRand(rng) < 0.36)
			{
				var midT:Float = cur.t + (gap * 0.5);
				var rawSus:Float = (nxt.t - midT) - (stepMs * 0.55);
				var snappedSus:Float = Math.floor(rawSus / stepMs) * stepMs;
				var sLane:Int = nextPatternLane(cur.lanes[0], nxt.lanes[0], midT, ++patternStep);
				if (sLane >= 0 && snappedSus >= stepMs * 0.85 && isLaneFree(midT + snappedSus, sLane, padMs))
				{
					emit(midT, sLane, snappedSus, cur.noteType);
					occupied.push({t: midT, lane: sLane, endT: midT + snappedSus});
					totalAdded++;
					continue;
				}
			}

			var lastLane:Int = cur.lanes[0];
			var stepDelta = gap / (subCount + 1);
			for (si in 1...(subCount + 1))
			{
				var ntTime:Float = cur.t + stepDelta * si;
				var lane:Int = nextPatternLane(lastLane, nxt.lanes[0], ntTime, ++patternStep);
				if (lane < 0) continue;
				emit(ntTime, lane, 0.0, cur.noteType);
				occupied.push({t: ntTime, lane: lane, endT: ntTime});
				lastLane = lane;
				totalAdded++;
			}
		}

		return totalAdded;
	}

	public static function applyToSong(song:SwagSong, level:Int):Int
	{
		if (song == null || song.notes == null || level <= 0) return 0;
		if (level > 3) level = 3;

		var keyCount:Int = ManiaUtil.getKeyCount(song);
		if (keyCount < 2) keyCount = 4;

		var curBpm:Float = (song.bpm > 0) ? song.bpm : 120.0;
		var rng:Array<Int> = [hashSeed((song.song != null ? song.song : 'song') + '|oc3|' + level)];
		var totalAdded = 0;

		for (secIdx in 0...song.notes.length)
		{
			var section = song.notes[secIdx];
			if (section == null) continue;
			if (section.changeBPM && section.bpm > 0) curBpm = section.bpm;
			if (section.sectionNotes == null || section.sectionNotes.length < 2) continue;

			var stepMs = (60000.0 / Math.max(40.0, curBpm)) / 4.0;
			var secAdded:Array<Array<Dynamic>> = [];

			// in Psych 1.0.4 (Song.convert), side 0 = cols [0..keyCount-1] (Boyfriend)
			// and side 1 = cols [keyCount..2*keyCount-1] (Opponent)
			for (side in 0...2)
			{
				var baseCol:Int = side * keyCount;
				var isPrimarySide = ((side == 0) == (section.mustHitSection == true));
				var sideNotes:Array<{t:Float, lane:Int, sus:Float, hazard:Bool, noteType:Dynamic}> = [];

				for (sn in section.sectionNotes)
				{
					if (sn == null || sn.length < 2) continue;
					var col = Std.int(sn[1]);
					if (col < baseCol || col >= baseCol + keyCount) continue;
					var t:Float = sn[0];
					var sus:Float = (sn.length > 2 && sn[2] != null) ? Std.parseFloat(Std.string(sn[2])) : 0.0;
					if (Math.isNaN(sus) || sus < 0) sus = 0.0;
					var nt:Dynamic = (sn.length > 3 && sn[3] != null) ? sn[3] : '';
					sideNotes.push({
						t: t,
						lane: col - baseCol,
						sus: sus,
						hazard: isHazardNoteType(nt),
						noteType: nt
					});
				}

				totalAdded += augmentSideNotes(sideNotes, keyCount, level, stepMs, isPrimarySide, rng,
					function(ntTime:Float, lane:Int, susLen:Float, nt:Dynamic)
					{
						secAdded.push([ntTime, baseCol + lane, susLen, nt != null ? nt : '']);
					});
			}

			if (secAdded.length > 0)
			{
				for (an in secAdded)
					section.sectionNotes.push(an);
				section.sectionNotes.sort(function(a:Array<Dynamic>, b:Array<Dynamic>)
				{
					var ta:Float = (a != null && a.length > 0) ? a[0] : 0;
					var tb:Float = (b != null && b.length > 0) ? b[0] : 0;
					return ta < tb ? -1 : (ta > tb ? 1 : 0);
				});
			}
		}

		return totalAdded;
	}

	public static function applyToCodenameChart(chart:backend.CNECompact.CneChartData, level:Int):Int
	{
		if (chart == null || chart.strumLines == null || level <= 0) return 0;
		if (level > 3) level = 3;

		var bpm:Float = (chart.meta != null && chart.meta.bpm > 0) ? chart.meta.bpm : 120.0;
		var stepMs = (60000.0 / Math.max(40.0, bpm)) / 4.0;
		var songName:String = (chart.meta != null && chart.meta.name != null) ? chart.meta.name : 'cne';
		var rng:Array<Int> = [hashSeed(songName + '|cne_oc3|' + level)];
		var totalAdded = 0;

		for (sl in chart.strumLines)
		{
			if (sl == null || sl.notes == null || sl.notes.length < 2) continue;
			var keyCount:Int = (sl.keyCount != null && sl.keyCount >= 2) ? sl.keyCount : 4;

			var sideNotes:Array<{t:Float, lane:Int, sus:Float, hazard:Bool, noteType:Dynamic}> = [];
			for (cn in sl.notes)
			{
				if (cn == null) continue;
				var ntIdx:Int = cn.type;
				var ntName:String = (ntIdx > 0 && chart.noteTypes != null && (ntIdx - 1) < chart.noteTypes.length)
					? chart.noteTypes[ntIdx - 1] : '';
				sideNotes.push({
					t: cn.time,
					lane: ((cn.id % keyCount) + keyCount) % keyCount,
					sus: cn.sLen > 0 ? cn.sLen : 0.0,
					hazard: isHazardNoteType(ntName),
					noteType: ntIdx
				});
			}

			var addedNotes:Array<backend.CNECompact.CneChartNote> = [];
			totalAdded += augmentSideNotes(sideNotes, keyCount, level, stepMs, true, rng,
				function(ntTime:Float, lane:Int, susLen:Float, nt:Dynamic)
				{
					var typeInt:Int = (nt != null) ? Std.int(nt) : 0;
					addedNotes.push({
						time: ntTime,
						id: lane,
						type: typeInt,
						sLen: susLen
					});
				});

			if (addedNotes.length > 0)
			{
				for (an in addedNotes) sl.notes.push(an);
				sl.notes.sort(function(a, b) return a.time < b.time ? -1 : (a.time > b.time ? 1 : a.id - b.id));
			}
		}

		return totalAdded;
	}
}
