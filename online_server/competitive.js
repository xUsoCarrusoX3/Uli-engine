'use strict';

const crypto = require('crypto');

const MAX_CANONICAL_BYTES = 2 * 1024 * 1024;
const MAX_NOTES = 40000;
const MAX_INPUTS = 120000;

const GB_MOD_RE = /^https:\/\/gamebanana\.com\/mods\/\d+$/;
const DRIVE_FILE_RE = /^https?:\/\/drive\.google\.com\/file\/d\/([A-Za-z0-9_-]{10,128})(?:[/?#].*)?$/;
const DRIVE_QUERY_RE = /^https?:\/\/(?:drive\.google\.com\/(?:open|uc)|drive\.usercontent\.google\.com\/download)\?([^#]+)$/;
const DRIVE_ID_RE = /^[A-Za-z0-9_-]{10,128}$/;
const SHA256_RE = /^[a-f0-9]{64}$/;

function extractGoogleDriveFileId(raw) {
  if (typeof raw !== 'string') return '';
  const s = raw.trim();
  const m1 = DRIVE_FILE_RE.exec(s);
  if (m1) return m1[1];
  const m2 = DRIVE_QUERY_RE.exec(s);
  if (m2) {
    const parts = m2[1].split('&');
    for (const p of parts) {
      const eq = p.indexOf('=');
      if (eq <= 0) continue;
      if (p.slice(0, eq).toLowerCase() === 'id') {
        const id = p.slice(eq + 1);
        if (DRIVE_ID_RE.test(id)) return id;
      }
    }
  }
  return '';
}

const DRIVE_FOLDER_RE = /^https?:\/\/drive\.google\.com\/drive\/(?:u\/\d+\/)?(?:mobile\/)?folders\/([A-Za-z0-9_-]{10,128})(?:[/?#].*)?$/;

function sanitizeMirrorUrl(raw) {
  if (typeof raw !== 'string') return '';
  const s = raw.trim();
  if (s.length > 512) return '';
  if (GB_MOD_RE.test(s)) return s;
  const driveId = extractGoogleDriveFileId(s);
  if (driveId) return `https://drive.google.com/file/d/${driveId}/view`;
  const folderMatch = DRIVE_FOLDER_RE.exec(s);
  if (folderMatch && DRIVE_ID_RE.test(folderMatch[1]))
    return `https://drive.google.com/drive/folders/${folderMatch[1]}`;
  try {
    const u = new URL(s);
    if (u.protocol !== 'https:' && u.protocol !== 'http:') return '';
    const host = u.hostname.toLowerCase();
    if (host === 'mediafire.com' || host.endsWith('.mediafire.com')) {
      u.protocol = 'https:';
      return u.toString();
    }
  } catch (_) {}
  return '';
}

function isValidGameBananaUrl(raw) {
  return typeof raw === 'string' && GB_MOD_RE.test(raw.trim());
}

function isValidMirrorUrl(raw) {
  return sanitizeMirrorUrl(raw).length > 0;
}

function normalizeSha256(raw) {
  if (typeof raw !== 'string') return '';
  const s = raw.trim().toLowerCase();
  return SHA256_RE.test(s) ? s : '';
}

function toMilli(v, fallback = 0) {
  if (v === null || v === undefined || v === '') return fallback;
  const f = Number(v);
  if (!Number.isFinite(f)) return fallback;
  return Math.round(f * 1000);
}

function toIntSafe(v, fallback = 0) {
  if (v === null || v === undefined || v === '') return fallback;
  const f = Number(v);
  if (!Number.isFinite(f)) return fallback;
  return Math.round(f);
}

/**
 * Deterministic cross-language canonical chart serializer matching source/online/competitive/ChartHasher.hx.
 * All numeric fields are integers (milli-units for BPM/speed/beats) so Haxe and Node produce identical SHA-256 bytes.
 */
function canonicalizeChart(songObj, keyCountOverride = 0, lengthMsOverride = 0) {
  if (!songObj || typeof songObj !== 'object') {
    throw new Error('Invalid chart object');
  }
  // Accept either an already-canonical object or a Psych/Uli SwagSong JSON
  if (
    typeof songObj.bpmMilli === 'number' &&
    Array.isArray(songObj.notes) &&
    Array.isArray(songObj.sections) &&
    (songObj.notes.length === 0 || (Array.isArray(songObj.notes[0]) && songObj.notes[0].length === 5))
  ) {
    const bpmMilli = toIntSafe(songObj.bpmMilli, 100000);
    const speedMilli = toIntSafe(songObj.speedMilli, 1000);
    const keys = Math.max(1, Math.min(64, keyCountOverride > 0 ? toIntSafe(keyCountOverride, 4) : toIntSafe(songObj.keys, 4)));
    if (songObj.notes.length > MAX_NOTES) throw new Error('Too many notes in chart');

    const notesOut = [];
    let maxEndMs = 0;
    for (const n of songObj.notes) {
      if (!Array.isArray(n) || n.length < 5) continue;
      const t = toIntSafe(n[0], 0);
      const lane = Math.max(0, toIntSafe(n[1], 0));
      const sus = Math.max(0, toIntSafe(n[2], 0));
      const nt = typeof n[3] === 'string' ? n[3].trim().slice(0, 48) : '';
      const side = n[4] ? 1 : 0;
      if (t + sus > maxEndMs) maxEndMs = t + sus;
      notesOut.push([t, lane, sus, nt, side]);
    }
    notesOut.sort((a, b) => {
      if (a[0] !== b[0]) return a[0] - b[0];
      if (a[4] !== b[4]) return a[4] - b[4];
      if (a[1] !== b[1]) return a[1] - b[1];
      if (a[2] !== b[2]) return a[2] - b[2];
      return a[3] < b[3] ? -1 : (a[3] > b[3] ? 1 : 0);
    });
    const sectionsOut = songObj.sections
      .filter((s) => Array.isArray(s) && s.length >= 4)
      .slice(0, 2000)
      .map((s) => [s[0] ? 1 : 0, s[1] ? 1 : 0, toIntSafe(s[2], bpmMilli), Math.max(1, toIntSafe(s[3], 4000))]);
    // Always derive canonical lengthMs from notes so chart hash matches baseCharts.json & Haxe identically
    const lengthMs = maxEndMs;
    const canonicalObj = { bpmMilli, keys, lengthMs, notes: notesOut, sections: sectionsOut, speedMilli };
    const canonical = JSON.stringify(canonicalObj);
    if (Buffer.byteLength(canonical, 'utf8') > MAX_CANONICAL_BYTES) {
      throw new Error('Canonical chart exceeds 2MB limit');
    }
    return { canonical, obj: canonicalObj };
  }

  const inner = (songObj.song && typeof songObj.song === 'object') ? songObj.song : songObj;
  const fmtStr = String(inner.format || '').toLowerCase();
  const isPsychV1 = fmtStr.startsWith('psych_v1');
  const bpmMilli = toMilli(inner.bpm, 100000);
  const speedMilli = toMilli(inner.speed, 1000);
  let keys = keyCountOverride > 0 ? toIntSafe(keyCountOverride, 4) : toIntSafe(inner.maniaKeys, 0);
  if (keys <= 0) keys = toIntSafe(inner.keyCount, 4);
  if (keys <= 0) keys = 4;
  keys = Math.max(1, Math.min(64, keys));

  const sectionsOut = [];
  const notesOut = [];
  let curBpmMilli = bpmMilli;
  let maxEndMs = 0;

  if (Array.isArray(inner.notes)) {
    for (const sec of inner.notes) {
      if (!sec || typeof sec !== 'object') continue;
      const mustHit = sec.mustHitSection === true ? 1 : 0;
      const chgBpm = sec.changeBPM === true ? 1 : 0;
      const secBpmMilli = chgBpm === 1 ? toMilli(sec.bpm, curBpmMilli) : curBpmMilli;
      if (chgBpm === 1 && secBpmMilli > 0) curBpmMilli = secBpmMilli;
      let beatsMilli = toMilli(sec.sectionBeats, 4000);
      if (beatsMilli <= 0) beatsMilli = 4000;
      sectionsOut.push([mustHit, chgBpm, secBpmMilli, beatsMilli]);

      if (Array.isArray(sec.sectionNotes)) {
        for (const n of sec.sectionNotes) {
          if (!Array.isArray(n) || n.length < 2) continue;
          const tMs = toIntSafe(n[0], 0);
          const rawLane = toIntSafe(n[1], 0);
          if (rawLane < 0) continue;
          const susMs = n.length > 2 ? Math.max(0, toIntSafe(n[2], 0)) : 0;
          const nt = (n.length > 3 && typeof n[3] === 'string') ? n[3].trim().slice(0, 48) : '';
          // Psych v1 / v1_convert store 0..keys-1 as player directly; legacy charts flip by mustHitSection
          const gottaHit = isPsychV1
            ? (rawLane < keys)
            : ((mustHit === 1) ? (rawLane < keys) : (rawLane >= keys));
          const lane = rawLane % keys;
          const side = gottaHit ? 1 : 0;
          if (tMs + susMs > maxEndMs) maxEndMs = tMs + susMs;
          notesOut.push([tMs, lane, susMs, nt, side]);
          if (notesOut.length > MAX_NOTES) throw new Error('Too many notes in chart');
        }
      }
    }
  }

  notesOut.sort((a, b) => {
    if (a[0] !== b[0]) return a[0] - b[0];
    if (a[4] !== b[4]) return a[4] - b[4];
    if (a[1] !== b[1]) return a[1] - b[1];
    if (a[2] !== b[2]) return a[2] - b[2];
    return a[3] < b[3] ? -1 : (a[3] > b[3] ? 1 : 0);
  });

  // Always derive canonical lengthMs from notes so chart hash matches baseCharts.json & Haxe identically
  const lengthMs = maxEndMs;
  const canonicalObj = { bpmMilli, keys, lengthMs, notes: notesOut, sections: sectionsOut, speedMilli };
  const canonical = JSON.stringify(canonicalObj);
  if (Buffer.byteLength(canonical, 'utf8') > MAX_CANONICAL_BYTES) {
    throw new Error('Canonical chart exceeds 2MB limit');
  }
  return { canonical, obj: canonicalObj };
}

function computeChartHash(canonicalStr) {
  return crypto.createHash('sha256').update(String(canonicalStr || ''), 'utf8').digest('hex').toLowerCase();
}

function isHazardNoteType(nt) {
  if (!nt) return false;
  const s = String(nt).toLowerCase();
  return s.includes('hurt') || s.includes('mine') || s.includes('kill') || s.includes('death')
    || s.includes('bomb') || s.includes('chocolate') || s.includes('poison') || s.includes('spike')
    || s.includes('trap') || s.includes('danger') || s.includes('no_hit') || s.includes('nohit')
    || s.includes('dont_hit') || s.includes('donthit') || s.includes('unpressable');
}

/**
 * Empirically calibrated chart fairness filter (calibrated across ~1,500 real FNF/mod charts).
 * Separates trivial/spam FP-farm charts from genuinely hard rhythm charts by combining density,
 * sustained burst duration, lane/rhythm entropy, duplicate stacking, chord walls, and scroll speed.
 */
function evaluateChartFairness(canonicalObj, opts = {}) {
  const isBase = opts && opts.isBase === true;
  if (!canonicalObj || !Array.isArray(canonicalObj.notes)) {
    return { ok: false, verdict: 'farm_trivial', reasons: ['invalid_chart'], fpMultiplier: 0, metrics: {} };
  }
  const keys = Math.max(1, Math.min(64, Number(canonicalObj.keys) || 4));
  const keysEff = Math.max(4, keys);
  const keyScale = Math.pow(keysEff / 4, 0.75);
  const speed = (Number(canonicalObj.speedMilli) || 1000) / 1000;

  let targetSide = (opts && (opts.side === 0 || opts.side === 1)) ? opts.side : -1;
  if (targetSide === -1) {
    let hasP1 = false;
    for (const n of canonicalObj.notes) {
      if (Array.isArray(n) && n.length >= 5 && Number(n[4]) === 1 && !isHazardNoteType(n[3])) {
        hasP1 = true;
        break;
      }
    }
    targetSide = hasP1 ? 1 : 0;
  }

  const rawNotes = [];
  let maxEndMs = Number(canonicalObj.lengthMs) || 0;
  for (const n of canonicalObj.notes) {
    if (!Array.isArray(n) || n.length < 5) continue;
    const t = Number(n[0]);
    const lane = Number(n[1]);
    const sus = Math.max(0, Number(n[2]) || 0);
    const nt = String(n[3] || '');
    const side = Number(n[4]);
    if (!Number.isFinite(t) || t < 0 || t > 36000000) continue;
    if (side !== targetSide || isHazardNoteType(nt)) continue;
    if (t + sus > maxEndMs) maxEndMs = t + sus;
    rawNotes.push({ t, lane: Math.max(0, Math.min(keys - 1, Math.floor(lane) % keys)), sus });
  }
  rawNotes.sort((a, b) => a.t - b.t || a.lane - b.lane);

  // Deduplicate overlapping editor/port duplicate notes on the same lane within 5ms
  const uniqueNotes = [];
  const lastLaneBucket = new Map();
  for (const n of rawNotes) {
    const bucket = Math.round(n.t / 5);
    const prevB = lastLaneBucket.get(n.lane);
    if (prevB !== undefined && Math.abs(bucket - prevB) <= 1) continue;
    lastLaneBucket.set(n.lane, bucket);
    uniqueNotes.push(n);
  }

  const rawNoteCount = rawNotes.length;
  const noteCount = uniqueNotes.length;
  const dup5Count = Math.max(0, rawNoteCount - noteCount);
  const dup5Ratio = rawNoteCount > 0 ? dup5Count / rawNoteCount : 0;

  const lengthMs = Math.max(0, maxEndMs);
  const totalLenSec = Math.max(1, lengthMs / 1000);
  const firstT = noteCount > 0 ? uniqueNotes[0].t : 0;
  const lastT = noteCount > 0 ? uniqueNotes[noteCount - 1].t : 0;
  const playSpanSec = Math.max(1, (lastT - firstT) / 1000);
  const avgNps = noteCount / totalLenSec;
  const activeNps = noteCount / playSpanSec;

  // Sliding window peaks (2s and 1s) + sustained high-density seconds
  let peak2sCount = 0;
  let peak1sCount = 0;
  let j2 = 0;
  let j1 = 0;
  const secBuckets = new Map();
  for (let i = 0; i < noteCount; i++) {
    const ti = uniqueNotes[i].t;
    while (j2 < i && ti - uniqueNotes[j2].t > 2000) j2++;
    while (j1 < i && ti - uniqueNotes[j1].t > 1000) j1++;
    if (i - j2 + 1 > peak2sCount) peak2sCount = i - j2 + 1;
    if (i - j1 + 1 > peak1sCount) peak1sCount = i - j1 + 1;
    const sb = Math.floor(ti / 1000);
    secBuckets.set(sb, (secBuckets.get(sb) || 0) + 1);
  }
  const peak2sNps = peak2sCount / 2.0;
  const peak1sNps = peak1sCount;
  const highSecThreshold = 20 * keyScale;
  let sustainedHighSec = 0;
  for (const c of secBuckets.values()) {
    if (c > highSecThreshold) sustainedHighSec++;
  }

  // Lane balance & entropy
  const laneCounts = new Array(keys).fill(0);
  for (const n of uniqueNotes) laneCounts[n.lane]++;
  let maxLane = 0;
  let laneEnt = 0;
  for (let l = 0; l < keys; l++) {
    if (laneCounts[l] > maxLane) maxLane = laneCounts[l];
    if (laneCounts[l] > 0 && noteCount > 0) {
      const p = laneCounts[l] / noteCount;
      laneEnt -= p * Math.log2(p);
    }
  }
  const maxLaneShare = noteCount > 0 ? maxLane / noteCount : 0;
  const laneEntNorm = keys > 1 ? laneEnt / Math.log2(keys) : 1;

  // Chord density & inter-onset gap entropy (10ms bins)
  let maxChord = 0;
  let chordClusters = 0;
  let heavyClusters = 0;
  const onsetTimes = [];
  let clusterStart = -99999;
  let clusterLanes = new Set();
  const flushCluster = () => {
    if (clusterLanes.size === 0) return;
    chordClusters++;
    if (clusterLanes.size > maxChord) maxChord = clusterLanes.size;
    if (clusterLanes.size >= 3) heavyClusters++;
    clusterLanes = new Set();
  };
  for (const n of uniqueNotes) {
    if (n.t - clusterStart > 5) {
      flushCluster();
      clusterStart = n.t;
      onsetTimes.push(n.t);
    }
    clusterLanes.add(n.lane);
  }
  flushCluster();
  const chordSpamRatio = chordClusters > 0 ? heavyClusters / chordClusters : 0;

  const gapBins = new Map();
  let gapTotal = 0;
  for (let i = 1; i < onsetTimes.length; i++) {
    const dt = onsetTimes[i] - onsetTimes[i - 1];
    if (dt <= 5) continue;
    const bin = Math.round(dt / 10) * 10;
    gapBins.set(bin, (gapBins.get(bin) || 0) + 1);
    gapTotal++;
  }
  let gapEnt = 0;
  if (gapTotal > 0) {
    for (const c of gapBins.values()) {
      const p = c / gapTotal;
      gapEnt -= p * Math.log2(p);
    }
  }

  const metrics = {
    side: targetSide,
    keys,
    noteCount,
    rawNoteCount,
    dup5Count,
    dup5Ratio: Math.round(dup5Ratio * 1000) / 1000,
    lengthMs,
    avgNps: Math.round(avgNps * 100) / 100,
    activeNps: Math.round(activeNps * 100) / 100,
    peak2sNps: Math.round(peak2sNps * 100) / 100,
    peak1sNps,
    sustainedHighSec,
    maxChord,
    chordSpamRatio: Math.round(chordSpamRatio * 1000) / 1000,
    maxLaneShare: Math.round(maxLaneShare * 1000) / 1000,
    laneEntNorm: Math.round(laneEntNorm * 1000) / 1000,
    gapEnt: Math.round(gapEnt * 100) / 100,
    speed: Math.round(speed * 100) / 100
  };

  if (isBase) {
    return { ok: true, verdict: 'fair', reasons: [], fpMultiplier: 1.0, metrics };
  }

  const trivialReasons = [];
  const spamReasons = [];
  if (noteCount < 25) trivialReasons.push('too_few_notes');
  if (totalLenSec < 15) trivialReasons.push('chart_too_short');
  if (maxLaneShare >= 0.80 && noteCount >= 30) trivialReasons.push('single_lane_spam');
  if (laneEntNorm < 0.45 && noteCount >= 40) trivialReasons.push('low_lane_entropy');

  if (gapEnt < 0.35 && avgNps >= 8 && noteCount >= 100) spamReasons.push('robotic_constant_gap_spam');
  if (avgNps > 28 * keyScale) spamReasons.push('excessive_avg_nps');
  if (activeNps > 32 * keyScale && noteCount >= 60) spamReasons.push('compressed_burst_farm');
  if (peak2sNps > 75 * keyScale) spamReasons.push('extreme_peak_nps');
  if (sustainedHighSec >= 10 && avgNps > 20 * keyScale) spamReasons.push('sustained_spam_wall');
  if (dup5Ratio > 0.65 && dup5Count >= 100) spamReasons.push('excessive_note_stacking');
  if (chordSpamRatio > 0.70 && avgNps > 12 * keyScale && noteCount >= 150) spamReasons.push('excessive_chord_spam');
  if (speed < 0.25 || speed > 8.0) spamReasons.push('extreme_scroll_speed');

  if (spamReasons.length > 0 || trivialReasons.length > 0) {
    return {
      ok: false,
      verdict: spamReasons.length > 0 ? 'unfair_spam' : 'farm_trivial',
      reasons: [...trivialReasons, ...spamReasons],
      fpMultiplier: 0,
      metrics
    };
  }

  // Soft FP dampening for borderline repetitive/stacked/extreme-burst charts (never bans them)
  let fpMultiplier = 1.0;
  const softReasons = [];
  if (laneEntNorm < 0.70 && noteCount >= 40) {
    fpMultiplier *= 0.50;
    softReasons.push('low_lane_variety');
  }
  if (gapEnt < 0.70 && avgNps >= 7.5 && noteCount >= 100) {
    fpMultiplier *= 0.65;
    softReasons.push('repetitive_rhythm');
  }
  if (dup5Ratio > 0.45 && dup5Count >= 60) {
    fpMultiplier *= 0.75;
    softReasons.push('high_note_stacking');
  }
  if (peak2sNps > 55 * keyScale) {
    fpMultiplier *= 0.80;
    softReasons.push('extreme_burst_density');
  }
  fpMultiplier = Math.round(Math.max(0.25, Math.min(1.0, fpMultiplier)) * 1000) / 1000;

  return {
    ok: true,
    verdict: fpMultiplier < 1.0 ? 'review' : 'fair',
    reasons: softReasons,
    fpMultiplier,
    metrics
  };
}

function calcSongDensity(playerNonSustainTimesMs, lengthMs, playbackRate) {
  if (!Array.isArray(playerNonSustainTimesMs) || playerNonSustainTimesMs.length === 0 || lengthMs <= 0) return 0;
  const effRate = playbackRate > 0 ? playbackRate : 1;
  let last = -1000;
  let count = 0;
  for (const t of playerNonSustainTimesMs) {
    if (t <= lengthMs && (t - last) > 10) {
      count++;
      last = t;
    }
  }
  if (count === 0) return 0;
  return count / ((lengthMs / effRate) / 1000) / 2;
}

function calcFPv4(accuracy, misses, songDensity, notesHit, maxCombo) {
  if (accuracy <= 0 || notesHit <= 0) return 0;
  let fp = (1 + songDensity) * (notesHit / 200);
  fp *= 1 + maxCombo / 2000;
  fp *= Math.pow(accuracy, 3) / (1 + misses * 0.25);
  return Math.floor(fp);
}

function normalizeModifiersMap(mods) {
  if (!mods) return {};
  if (Array.isArray(mods)) {
    const out = {};
    for (const item of mods) {
      if (item && typeof item === 'object' && item.key !== undefined) {
        out[String(item.key)] = item.value;
      }
    }
    return out;
  }
  return (typeof mods === 'object') ? mods : {};
}

function validateModifiers(mods, claimedAccuracy) {
  const reasons = [];
  const m = normalizeModifiersMap(mods);
  const oc = String(m.overchart || 'Off').trim().toLowerCase();
  if (oc !== '' && oc !== 'off' && oc !== '0') reasons.push('overchart_modifier');
  if (m.botplay === true) reasons.push('botplay');
  if (m.practice === true) reasons.push('practice');
  if (m.instakill === true) reasons.push('instakill');

  const hg = m.healthgain !== undefined ? Number(m.healthgain) : 1;
  const hl = m.healthloss !== undefined ? Number(m.healthloss) : 1;
  if (!Number.isFinite(hg) || hg > 1.0001) reasons.push('healthgain_gt_1');
  if (!Number.isFinite(hl) || hl < 0.9999) reasons.push('healthloss_lt_1');

  const speed = m.songspeed !== undefined ? Number(m.songspeed) : 1;
  if (!Number.isFinite(speed) || speed < 0.25 || speed > 4.0) reasons.push('invalid_songspeed');

  const acc = Number(claimedAccuracy);
  if (!Number.isFinite(acc) || acc < 5 || acc > 100.01) reasons.push('accuracy_below_min');

  return { ok: reasons.length === 0, reasons, songspeed: Number.isFinite(speed) ? speed : 1 };
}

function parseBindToLane(bindId, keys) {
  const s = String(bindId || '').toLowerCase();
  if (s === 'note_left') return 0;
  if (s === 'note_down') return 1;
  if (s === 'note_up') return 2;
  if (s === 'note_right') return 3;
  const m = /^(?:\d+k_)?note_(\d+)$/.exec(s);
  if (m) {
    const idx = parseInt(m[1], 10) - 1;
    if (idx >= 0 && idx < keys) return idx;
  }
  const num = parseInt(s, 10);
  if (Number.isInteger(num) && num >= 0 && num < keys) return num;
  return -1;
}

/**
 * Deterministic JS port of source/backend/ManiaUtil.hx portSideStreamToKeys.
 * Keeps online_server anti-cheat replay re-simulation synced with client Port Keys.
 */
function portSideStreamToKeysJS(rawNotes, oldKeys, targetKeys) {
  if (!Array.isArray(rawNotes) || rawNotes.length === 0) return [];
  oldKeys = Math.max(1, oldKeys | 0);
  targetKeys = Math.max(1, Math.min(9, targetKeys | 0));

  const entries = rawNotes.map((n) => ({
    time: Number(n.t) || 0,
    srcLane: Math.max(0, (n.origLane | 0) % oldKeys),
    sus: Math.max(0, Number(n.sus) || 0),
    nt: n.nt || '',
    dstLane: 0,
    drop: false
  }));

  entries.sort((a, b) => {
    if (Math.abs(a.time - b.time) > 0.5) return a.time < b.time ? -1 : 1;
    return a.srcLane - b.srcLane;
  });

  const chords = [];
  for (const e of entries) {
    if (chords.length > 0 && Math.abs(e.time - chords[chords.length - 1][0].time) <= 12.0) {
      chords[chords.length - 1].push(e);
    } else {
      chords.push([e]);
    }
  }

  const voicings = [];
  if (targetKeys > oldKeys) {
    if (oldKeys === 4) {
      if (targetKeys === 5) voicings.push([0, 1, 3, 4], [0, 2, 3, 4], [0, 1, 2, 4], [0, 2, 1, 3], [1, 2, 3, 4], [0, 1, 2, 3]);
      else if (targetKeys === 6) voicings.push([0, 2, 3, 5], [1, 2, 4, 5], [0, 1, 3, 4], [0, 2, 4, 5], [0, 1, 4, 5], [1, 3, 4, 5], [0, 1, 2, 4], [1, 2, 3, 5]);
      else if (targetKeys === 7) voicings.push([0, 2, 4, 6], [1, 3, 5, 6], [0, 1, 3, 5], [1, 2, 4, 5], [0, 3, 4, 6], [0, 2, 3, 5], [1, 3, 4, 6], [2, 3, 4, 6]);
      else if (targetKeys === 8) voicings.push([0, 2, 5, 7], [1, 3, 4, 6], [0, 3, 4, 7], [1, 2, 5, 6], [0, 1, 4, 6], [1, 3, 5, 7], [0, 2, 4, 6], [2, 3, 6, 7]);
      else if (targetKeys === 9) voicings.push([0, 2, 6, 8], [1, 3, 5, 7], [0, 4, 5, 8], [1, 2, 4, 7], [0, 3, 4, 7], [1, 4, 6, 8], [0, 2, 5, 7], [2, 3, 5, 8]);
    }
    if (voicings.length === 0) {
      const vBase = [];
      const vShift = [];
      for (let i = 0; i < oldKeys; i++) {
        const exact = oldKeys <= 1 ? 0.0 : (i * (targetKeys - 1)) / (oldKeys - 1);
        let b = Math.max(0, Math.min(targetKeys - 1, Math.round(exact)));
        if (i > 0 && b <= vBase[i - 1]) b = Math.min(targetKeys - 1, vBase[i - 1] + 1);
        vBase.push(b);
        const nudge = (i * 2 < oldKeys) ? 1 : -1;
        vShift.push(Math.max(0, Math.min(targetKeys - 1, b + nudge)));
      }
      for (let i = 1; i < vShift.length; i++) {
        if (vShift[i] <= vShift[i - 1]) vShift[i] = Math.min(targetKeys - 1, vShift[i - 1] + 1);
      }
      voicings.push(vBase, vShift);
    }
  }

  const leftMax = Math.floor(targetKeys * 0.5) - 1;
  const rightMin = Math.ceil(targetKeys * 0.5);
  const handOf = (lane) => {
    if (targetKeys <= 1) return 0;
    if (lane <= leftMax) return -1;
    if (lane >= rightMin) return 1;
    return 0;
  };

  const laneBusyUntil = new Array(targetKeys).fill(-999999.0);
  const laneLastEntry = new Array(targetKeys).fill(null);
  const laneUseCount = new Array(targetKeys).fill(0);

  let lastTime = -999999.0;
  let lastSrc = -1;
  let lastDst = -1;
  let prevSrc = -1;
  let prevDst = -1;
  let sameHandStreak = 0;
  let lastHand = 0;
  let notesInPhrase = 0;

  let rngState = (Math.imul(oldKeys, 73856093) ^ Math.imul(targetKeys, 19349663) ^ Math.imul(entries.length, 83492791) ^ 0x51F2A3) | 0;
  const sampleCount = Math.min(entries.length, 24);
  for (let si = 0; si < sampleCount; si++) {
    const se = entries[si];
    rngState ^= (Math.imul(Math.round(se.time * 0.5) | 0, si + 17) ^ Math.imul(se.srcLane | 0, 26544357)) | 0;
    rngState = ((rngState << 13) ^ (rngState >>> 19)) | 0;
  }
  if (rngState === 0) rngState = 0x13579BDF | 0;
  const nextRand = (bound) => {
    if (bound <= 1) return 0;
    let x = rngState | 0;
    x ^= x << 13;
    x ^= x >>> 17;
    x ^= x << 5;
    rngState = x !== 0 ? (x | 0) : (0x2468ACE1 | 0);
    return ((rngState & 0x7FFFFFFF) % bound) | 0;
  };

  let sameSrcRunLen = 0;
  let trillLockCount = 0;
  let runPatternType = nextRand(7);
  let runPatternStep = 0;
  let runZigDir = nextRand(2) === 0 ? 1 : -1;
  let runStepOffset = nextRand(targetKeys);
  let flowDir = 1;
  let activeVoicingIdx = voicings.length > 0 ? nextRand(voicings.length) : 0;

  const inwardSeq = [];
  for (let lo = 0, hi = targetKeys - 1; lo <= hi; lo++, hi--) {
    inwardSeq.push(lo);
    if (hi !== lo) inwardSeq.push(hi);
  }
  const outwardSeq = inwardSeq.slice().reverse();
  const buildSplitRoll = (rightFirst) => {
    const seq = [];
    const half = Math.ceil(targetKeys * 0.5);
    for (let i = 0; i < half; i++) {
      const l = i;
      const r = half + i;
      if (rightFirst) { if (r < targetKeys) seq.push(r); seq.push(l); }
      else { seq.push(l); if (r < targetKeys) seq.push(r); }
    }
    return seq;
  };
  const splitLSeq = buildSplitRoll(false);
  const splitRSeq = buildSplitRoll(true);

  const pickPatternLane = (anchor, pType, step) => {
    if (targetKeys <= 1) return 0;
    if (pType === 0) return (anchor + step) % targetKeys;
    if (pType === 1) return ((anchor - step) % targetKeys + targetKeys) % targetKeys;
    if (pType === 2) {
      const s = (runStepOffset & 1) === 0 ? splitLSeq : splitRSeq;
      return s[(step + runStepOffset) % s.length];
    }
    if (pType === 3) return inwardSeq[(step + runStepOffset) % inwardSeq.length];
    if (pType === 4) return outwardSeq[(step + runStepOffset) % outwardSeq.length];
    if (pType === 5) {
      const span = (targetKeys - 1) * 2;
      const pos = span > 0 ? (((anchor + step * runZigDir) % span + span) % span) : 0;
      return pos < targetKeys ? pos : (span - pos);
    }
    const wantRight = lastHand <= 0;
    let loB = wantRight ? rightMin : 0;
    let hiB = wantRight ? (targetKeys - 1) : leftMax;
    if (hiB < loB) { loB = 0; hiB = targetKeys - 1; }
    const width = hiB - loB + 1;
    let pick = loB + ((step + runStepOffset + nextRand(width)) % width);
    if (pick === prevDst && width > 1) pick = loB + ((pick - loB + 1) % width);
    return pick;
  };

  const isLaneFree = (lane, t, used) => lane >= 0 && lane < targetKeys && !used[lane] && laneBusyUntil[lane] <= t;
  const mapVoicing = (srcLane, pIdx) => {
    if (targetKeys <= 1) return 0;
    if (targetKeys === oldKeys) return Math.max(0, Math.min(targetKeys - 1, srcLane));
    if (targetKeys > oldKeys && voicings.length > 0) {
      const v = voicings[pIdx % voicings.length];
      return v[Math.max(0, Math.min(v.length - 1, srcLane))];
    }
    return Math.max(0, Math.min(targetKeys - 1, Math.floor((srcLane * targetKeys) / oldKeys)));
  };
  const pickNearestFreeLane = (preferred, t, used, dirBias, avoidLane = -1) => {
    const pref = Math.max(0, Math.min(targetKeys - 1, preferred));
    if (pref !== avoidLane && isLaneFree(pref, t, used)) return pref;
    let best = -1;
    let bestScore = 1e9;
    for (let l = 0; l < targetKeys; l++) {
      if (!isLaneFree(l, t, used)) continue;
      const dist = Math.abs(l - pref);
      const avoidPen = l === avoidLane ? 2.6 : 0.0;
      const biasPen = (dirBias !== 0 && (l - pref) * dirBias < 0) ? 0.35 : 0.0;
      const balPen = laneUseCount[l] * 0.06;
      const recentPen = (l === prevDst && trillLockCount >= 3) ? 1.15 : 0.0;
      const score = dist + avoidPen + biasPen + balPen + recentPen;
      if (score < bestScore) { bestScore = score; best = l; }
    }
    if (best !== -1) return best;
    let soonest = -1;
    let soonestEnd = 1e12;
    for (let l = 0; l < targetKeys; l++) {
      if (used[l]) continue;
      if (laneBusyUntil[l] < soonestEnd) { soonestEnd = laneBusyUntil[l]; soonest = l; }
    }
    if (soonest !== -1 && laneLastEntry[soonest]) {
      const prevE = laneLastEntry[soonest];
      const maxAllowedSus = Math.max(0.0, (t - prevE.time) - 35.0);
      if (prevE.sus > maxAllowedSus) prevE.sus = maxAllowedSus;
      laneBusyUntil[soonest] = t - 1.0;
    }
    return soonest;
  };

  for (const chord of chords) {
    const t = chord[0].time;
    const dt = t - lastTime;
    const uniqueChord = [];
    const seenSrc = new Set();
    for (const e of chord) {
      if (seenSrc.has(e.srcLane)) { e.drop = true; continue; }
      seenSrc.add(e.srcLane);
      uniqueChord.push(e);
    }
    if (uniqueChord.length === 0) continue;

    if (lastTime > -900000.0 && (dt >= 380.0 || (dt >= 210.0 && notesInPhrase >= 12) || notesInPhrase >= 20)) {
      notesInPhrase = 0;
      sameHandStreak = 0;
      trillLockCount = 0;
      if (voicings.length > 1) {
        let nextV = nextRand(voicings.length);
        if (nextV === activeVoicingIdx) nextV = (activeVoicingIdx + 1 + nextRand(voicings.length - 1)) % voicings.length;
        activeVoicingIdx = nextV;
      }
      runPatternType = nextRand(7);
      runPatternStep = 0;
      runStepOffset = nextRand(targetKeys);
      runZigDir = nextRand(2) === 0 ? 1 : -1;
    }

    const usedInChord = new Array(targetKeys).fill(false);
    if (uniqueChord.length === 1) {
      const e = uniqueChord[0];
      const src = e.srcLane;
      const dirBias = lastSrc >= 0 ? (src > lastSrc ? 1 : (src < lastSrc ? -1 : 0)) : 0;
      let avoidLane = -1;
      let cand;

      if (targetKeys === oldKeys) {
        cand = src; sameSrcRunLen = 0; trillLockCount = 0;
      } else if (lastSrc >= 0 && src === lastSrc && dt < 310.0 && targetKeys > oldKeys) {
        sameSrcRunLen++; trillLockCount = 0;
        if (sameSrcRunLen === 1 || sameSrcRunLen % 8 === 0) {
          let nextP = nextRand(7);
          if (nextP === runPatternType) nextP = (runPatternType + 1 + nextRand(6)) % 7;
          runPatternType = nextP;
          runPatternStep = 1;
          runStepOffset = nextRand(targetKeys);
          runZigDir = lastDst >= rightMin ? -1 : 1;
        } else {
          runPatternStep++;
        }
        if (dt >= 250.0 && sameSrcRunLen === 1 && nextRand(3) === 0) {
          cand = lastDst;
        } else {
          const patAnchor = lastDst >= 0 ? lastDst : mapVoicing(src, activeVoicingIdx);
          cand = (runPatternType === 0 || runPatternType === 1 || runPatternType === 5)
            ? pickPatternLane(patAnchor, runPatternType, 1)
            : pickPatternLane(patAnchor, runPatternType, runPatternStep);
          if (runPatternType === 5 && (cand <= 0 || cand >= targetKeys - 1)) runZigDir = cand <= 0 ? 1 : -1;
          avoidLane = lastDst;
        }
      } else if (prevSrc >= 0 && src === prevSrc && src !== lastSrc && dt < 280.0 && trillLockCount < 4 && isLaneFree(prevDst, t, usedInChord)) {
        sameSrcRunLen = 0; trillLockCount++; cand = prevDst; avoidLane = lastDst;
      } else if (lastSrc >= 0 && Math.abs(src - lastSrc) === 1 && dt < 250.0 && targetKeys > oldKeys) {
        sameSrcRunLen = 0; trillLockCount = 0;
        const stepDir = src > lastSrc ? 1 : -1;
        flowDir = stepDir;
        const stride = (targetKeys >= 7 && dt < 165.0 && nextRand(5) === 0) ? 2 : 1;
        let stepped = lastDst + stepDir * stride;
        if (stepped < 0) stepped = nextRand(2) === 0 ? (targetKeys - 1) : 1;
        else if (stepped >= targetKeys) stepped = nextRand(2) === 0 ? 0 : (targetKeys - 2);
        cand = stepped;
        avoidLane = lastDst;
      } else {
        sameSrcRunLen = 0;
        if (prevSrc >= 0 && src === prevSrc && trillLockCount >= 4 && voicings.length > 1) {
          activeVoicingIdx = (activeVoicingIdx + 1 + nextRand(voicings.length - 1)) % voicings.length;
          trillLockCount = 0;
        }
        cand = mapVoicing(src, activeVoicingIdx);
        if (targetKeys > oldKeys) {
          if (cand === prevDst && dt < 260.0 && nextRand(2) === 0) {
            const nudge = flowDir >= 0 ? 1 : -1;
            if (cand + nudge >= 0 && cand + nudge < targetKeys && cand + nudge !== lastDst) cand += nudge;
            else if (cand - nudge >= 0 && cand - nudge < targetKeys && cand - nudge !== lastDst) cand -= nudge;
          }
          if (dt < 240.0 && lastHand !== 0 && sameHandStreak >= 2 && handOf(cand) === lastHand) {
            const wantR = lastHand < 0;
            const loH = wantR ? rightMin : 0;
            const hiH = wantR ? (targetKeys - 1) : leftMax;
            if (hiH >= loH) cand = loH + ((src + activeVoicingIdx + nextRand(hiH - loH + 1)) % (hiH - loH + 1));
          }
        }
        if (lastSrc >= 0 && src !== lastSrc && targetKeys > 1) avoidLane = lastDst;
      }

      const chosen = pickNearestFreeLane(cand, t, usedInChord, dirBias, avoidLane);
      if (chosen < 0) { e.drop = true; }
      else {
        usedInChord[chosen] = true;
        e.dstLane = chosen;
        laneBusyUntil[chosen] = t + e.sus + 25.0;
        laneLastEntry[chosen] = e;
        laneUseCount[chosen]++;
        const curH = handOf(chosen);
        if (curH !== 0 && curH === lastHand) sameHandStreak++;
        else { lastHand = curH; sameHandStreak = curH !== 0 ? 1 : 0; }
        prevSrc = lastSrc; prevDst = lastDst; lastSrc = src; lastDst = chosen; lastTime = t;
        notesInPhrase++;
      }
    } else {
      const count = Math.min(uniqueChord.length, targetKeys);
      const desired = [];
      for (let ci = 0; ci < count; ci++) desired.push(mapVoicing(uniqueChord[ci].srcLane, activeVoicingIdx));
      for (let ci = 1; ci < desired.length; ci++) {
        if (desired[ci] <= desired[ci - 1]) desired[ci] = desired[ci - 1] + 1;
      }
      if (desired.length > 0 && desired[desired.length - 1] >= targetKeys) {
        const over = desired[desired.length - 1] - (targetKeys - 1);
        for (let ci = 0; ci < desired.length; ci++) desired[ci] = Math.max(ci, desired[ci] - over);
      }
      const chosenLanes = [];
      for (let ci = 0; ci < uniqueChord.length; ci++) {
        const e = uniqueChord[ci];
        if (ci >= targetKeys) { e.drop = true; continue; }
        const chosen = pickNearestFreeLane(desired[ci], t, usedInChord, 1, -1);
        if (chosen < 0) { e.drop = true; continue; }
        usedInChord[chosen] = true;
        chosenLanes.push(chosen);
        e.dstLane = chosen;
        laneBusyUntil[chosen] = t + e.sus + 25.0;
        laneLastEntry[chosen] = e;
        laneUseCount[chosen]++;
      }
      if (chosenLanes.length > 0) {
        sameHandStreak = 0; lastHand = 0;
        prevSrc = lastSrc; prevDst = lastDst;
        lastSrc = uniqueChord[uniqueChord.length - 1].srcLane;
        lastDst = chosenLanes[chosenLanes.length - 1];
        lastTime = t;
        notesInPhrase += chosenLanes.length;
      }
    }
  }
  return entries.filter((e) => !e.drop).map((e) => ({ t: e.time, lane: e.dstLane, nt: e.nt }));
}

/**
 * Deterministic Node.js replay re-simulation against canonical chart JSON.
 * Validates judgement windows (45/90/135ms scaled by playbackRate), accuracy, misses, combo,
 * FP v4, input monotonicity, and macro/bot timing uniformity flags.
 */
function resimulateReplay(canonicalObj, replay) {
  const flags = [];
  const reasons = [];

  if (!canonicalObj || !Array.isArray(canonicalObj.notes)) {
    return { ok: false, verdict: 'invalid_chart', reasons: ['missing_chart'], flags, simulated: null };
  }
  if (!replay || typeof replay !== 'object') {
    return { ok: false, verdict: 'invalid_replay', reasons: ['missing_replay'], flags, simulated: null };
  }

  const mods = replay.gameplay_modifiers || {};
  const modCheck = validateModifiers(mods, replay.accuracy);
  if (!modCheck.ok) {
    return { ok: false, verdict: 'rejected_modifiers', reasons: modCheck.reasons, flags, simulated: null };
  }

  const playbackRate = modCheck.songspeed;
  const rawPortKeys = String(replay.portkeys || mods.portkeys || 'Off').trim().toLowerCase();
  const baseKeys = Number(canonicalObj.keys) || 4;
  let effectiveKeys = baseKeys;
  if (rawPortKeys && rawPortKeys !== 'off' && rawPortKeys !== '0') {
    const pm = /^(\d+)k?$/.exec(rawPortKeys);
    if (pm) {
      const pk = parseInt(pm[1], 10);
      if (pk >= 1 && pk <= 9) effectiveKeys = pk;
    }
  }
  if (effectiveKeys < baseKeys) {
    flags.push('portkeys_downport');
  }
  const targetSide = replay.opponent_mode ? 0 : 1;
  const noteOffset = Number.isFinite(Number(replay.note_offset)) ? Number(replay.note_offset) : 0;
  const ratingOffset = Number.isFinite(Number(replay.rating_offset)) ? Math.max(-200, Math.min(200, Number(replay.rating_offset))) : 0;
  const rawSafeFrames = Number(replay.safe_frames);
  if (Number.isFinite(rawSafeFrames) && rawSafeFrames > 10.1) {
    flags.push('safe_frames_clamped');
  }
  const safeFrames = Number.isFinite(rawSafeFrames) ? Math.max(2, Math.min(10, rawSafeFrames)) : 10;
  const ghostTapping = replay.ghost_tapping !== false;
  const safeZoneMs = (safeFrames / 60) * 1000 * playbackRate;

  const inputs = Array.isArray(replay.inputs) ? replay.inputs : [];
  if (inputs.length > MAX_INPUTS) {
    return { ok: false, verdict: 'rejected_inputs', reasons: ['too_many_inputs'], flags, simulated: null };
  }

  const songLenMs = Math.max(1000, Number(replay.length_ms || replay.lengthMs) || 0, Number(canonicalObj.lengthMs) || 0);
  const notes = [];
  const densityTimes = [];
  const rawSideNotes = [];
  for (const n of canonicalObj.notes) {
    if (!Array.isArray(n) || n.length < 5) continue;
    const t = Number(n[0]);
    const origLane = Number(n[1]);
    const sus = Number(n[2]) || 0;
    const nt = String(n[3] || '');
    const side = Number(n[4]);
    if (side !== targetSide) continue;
    rawSideNotes.push({ t, origLane, sus, nt });
  }
  const mappedSide = (effectiveKeys !== canonicalObj.keys && effectiveKeys >= 1 && effectiveKeys <= 9)
    ? portSideStreamToKeysJS(rawSideNotes, canonicalObj.keys || 4, effectiveKeys)
    : rawSideNotes.map((r) => ({ t: r.t, lane: r.origLane % effectiveKeys, nt: r.nt }));
  for (const mn of mappedSide) {
    if (isHazardNoteType(mn.nt)) continue;
    notes.push({ t: mn.t, lane: mn.lane, hit: false, missed: false });
    densityTimes.push(mn.t);
  }
  notes.sort((a, b) => a.t - b.t || a.lane - b.lane);

  // Extract press events & check timestamp integrity / inhuman bot timing
  const presses = [];
  let prevInputTime = -10000;
  let monotonicViolations = 0;
  const pressDeltas = [];
  let prevPressTime = null;
  for (const ev of inputs) {
    if (!Array.isArray(ev) || ev.length < 3) continue;
    const t = Number(ev[0]);
    const bind = String(ev[1] || '');
    const move = Number(ev[2]);
    if (!Number.isFinite(t) || t < -10000 || t > songLenMs + 15000) {
      reasons.push('input_out_of_bounds');
      break;
    }
    if (t < prevInputTime - 15) monotonicViolations++;
    prevInputTime = Math.max(prevInputTime, t);
    if (move !== 0) continue; // only key-down judges tap notes
    const lane = parseBindToLane(bind, effectiveKeys);
    if (lane < 0) continue;
    presses.push({ t, lane });
    if (prevPressTime !== null && t - prevPressTime > 0 && t - prevPressTime < 500) {
      pressDeltas.push(Math.round((t - prevPressTime) * 100) / 100);
    }
    prevPressTime = t;
  }

  if (monotonicViolations > 20) {
    flags.push('non_monotonic_inputs');
  }
  // Ensure presses are processed chronologically (matches engine timing even if audio clock snapped slightly)
  presses.sort((a, b) => a.t - b.t || a.lane - b.lane);

  // Bot/macro heuristic: near-zero variance across many inter-press deltas
  if (pressDeltas.length >= 25) {
    const mean = pressDeltas.reduce((a, b) => a + b, 0) / pressDeltas.length;
    const variance = pressDeltas.reduce((a, b) => a + (b - mean) * (b - mean), 0) / pressDeltas.length;
    if (variance < 1.0 && mean < 200) {
      flags.push('suspicious_uniform_timing');
    }
  }

  // Simulate judgements in chronological order matching Psych Engine PlayState.keyPressed + canBeHit + sortHitNotes:
  // - Hit eligibility uses raw (nt.t - p.t) within (-safeZoneMs, +safeZoneMs) WITHOUT ratingOffset
  // - Overlapping same-lane candidates pick the EARLIEST unhit note (not closest), killing <1ms duplicates
  // - Judgement tier (Sick/Good/Bad/Shit) applies ratingOffset after selection
  let sicks = 0;
  let goods = 0;
  let bads = 0;
  let shits = 0;
  let misses = 0;
  let combo = 0;
  let maxCombo = 0;
  let score = 0;
  let totalNotesHit = 0;
  let totalPlayed = 0;
  let noteCursor = 0;
  let hitDiffs = [];
  let signedDiffs = [];
  const winEps = 0.01;

  for (const p of presses) {
    // Expire past unhit notes outside the late hit window (no ratingOffset, matching Note.canBeHit)
    while (noteCursor < notes.length && notes[noteCursor].t <= p.t - safeZoneMs - winEps) {
      if (!notes[noteCursor].hit && !notes[noteCursor].missed) {
        notes[noteCursor].missed = true;
        misses++;
        totalPlayed++;
        combo = 0;
      }
      noteCursor++;
    }

    // Pick earliest unhit note in this lane within (-safeZoneMs, +safeZoneMs)
    let bestIdx = -1;
    for (let i = noteCursor; i < notes.length; i++) {
      const nt = notes[i];
      if (nt.t >= p.t + safeZoneMs + winEps) break;
      if (nt.hit || nt.missed || nt.lane !== p.lane) continue;
      const rawDiff = nt.t - p.t;
      if (rawDiff > -safeZoneMs - winEps && rawDiff < safeZoneMs + winEps) {
        bestIdx = i;
        break;
      }
    }

    if (bestIdx >= 0) {
      const hitNote = notes[bestIdx];
      hitNote.hit = true;
      // Match PlayState.hx: kill <1ms duplicate stacked note on the same lane
      for (let j = bestIdx + 1; j < notes.length; j++) {
        const dup = notes[j];
        if (dup.t - hitNote.t >= 1.0) break;
        if (!dup.hit && !dup.missed && dup.lane === p.lane) {
          dup.hit = true;
          break;
        }
      }
      const absDiff = Math.abs(hitNote.t - p.t + ratingOffset);
      const scaledDiff = absDiff / playbackRate;
      const signedErr = (hitNote.t - p.t + ratingOffset) / playbackRate;
      hitDiffs.push(scaledDiff);
      signedDiffs.push(signedErr);
      let mod = 0;
      let pts = 50;
      if (scaledDiff <= 45) {
        sicks++; mod = 1.0; pts = 350;
      } else if (scaledDiff <= 90) {
        goods++; mod = 0.67; pts = 200;
      } else if (scaledDiff <= 135) {
        bads++; mod = 0.34; pts = 100;
      } else {
        shits++; mod = 0.0; pts = 50; combo = 0;
      }
      totalNotesHit += mod;
      totalPlayed++;
      if (scaledDiff <= 135) {
        combo = Math.min(9999, combo + 1);
        if (combo > maxCombo) maxCombo = combo;
      }
      score += pts;
    } else if (!ghostTapping) {
      misses++;
      totalPlayed++;
      combo = 0;
    }
  }

  for (let i = noteCursor; i < notes.length; i++) {
    if (!notes[i].hit && !notes[i].missed) {
      notes[i].missed = true;
      misses++;
      totalPlayed++;
      combo = 0;
    }
  }

  // Bot heuristic: absurdly tight hit distribution (zero error OR synthetic small jitter bots)
  if (hitDiffs.length >= 30) {
    const meanErr = hitDiffs.reduce((a, b) => a + b, 0) / hitDiffs.length;
    if (meanErr < 1.5) {
      flags.push('inhuman_hit_precision');
    } else if (signedDiffs.length >= 40) {
      const sMean = signedDiffs.reduce((a, b) => a + b, 0) / signedDiffs.length;
      const sVar = signedDiffs.reduce((a, b) => a + (b - sMean) * (b - sMean), 0) / signedDiffs.length;
      const sStd = Math.sqrt(sVar);
      let within3 = 0;
      for (const d of hitDiffs) if (d <= 3.0) within3++;
      if ((sStd < 2.2 && meanErr < 4.5) || (within3 / hitDiffs.length) >= 0.85) {
        flags.push('inhuman_hit_precision');
      }
    }
  }

  const accRatio = totalPlayed > 0 ? Math.min(1, Math.max(0, totalNotesHit / totalPlayed)) : 0;
  const accuracyPct = Math.floor(accRatio * 10000) / 100;
  const songDensity = calcSongDensity(densityTimes, songLenMs, playbackRate);
  const fp = calcFPv4(accRatio, misses, songDensity, totalNotesHit, maxCombo);

  // Compare claimed vs simulated stats (generous tolerance for frame quantization & sustain ticks)
  const claimedAcc = Number(replay.accuracy || 0);
  const claimedMisses = Number(replay.misses || 0);
  const claimedFP = Number(replay.points || 0);

  const hasInputs = presses.length > 0;
  if (notes.length > 0 && !hasInputs) {
    reasons.push('missing_replay_inputs');
  }
  if (hasInputs && notes.length >= 10) {
    if (Math.abs(claimedAcc - accuracyPct) > 8.0) {
      flags.push(`acc_mismatch:${claimedAcc.toFixed(1)}vs${accuracyPct.toFixed(1)}`);
    }
    if (claimedMisses + 6 < misses) {
      flags.push(`miss_mismatch:${claimedMisses}vs${misses}`);
    }
    if (claimedFP > fp + Math.max(25, fp * 0.25)) {
      flags.push(`fp_inflated:${claimedFP}vs${fp}`);
    }
  }

  const hardReject = reasons.length > 0
    || flags.includes('inhuman_hit_precision')
    || (flags.some((f) => f.startsWith('miss_mismatch:')) && flags.some((f) => f.startsWith('acc_mismatch:')));

  const verdict = hardReject ? 'flagged_reject' : (flags.length > 0 ? 'flagged_review' : 'verified');
  return {
    ok: !hardReject,
    verdict,
    reasons,
    flags,
    simulated: {
      sicks,
      goods,
      bads,
      shits,
      misses,
      maxCombo,
      score,
      accuracy: accuracyPct,
      points: fp,
      songDensity: Math.round(songDensity * 1000) / 1000,
      effectiveKeys,
      noteCount: notes.length,
      playbackRate
    }
  };
}

module.exports = {
  MAX_CANONICAL_BYTES,
  extractGoogleDriveFileId,
  sanitizeMirrorUrl,
  isValidGameBananaUrl,
  isValidMirrorUrl,
  normalizeSha256,
  canonicalizeChart,
  computeChartHash,
  evaluateChartFairness,
  portSideStreamToKeysJS,
  calcSongDensity,
  calcFPv4,
  validateModifiers,
  resimulateReplay
};
