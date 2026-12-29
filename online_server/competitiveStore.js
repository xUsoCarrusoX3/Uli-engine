'use strict';

const fs = require('fs');
const path = require('path');
const os = require('os');
const zlib = require('zlib');
const crypto = require('crypto');
const {
  sanitizeMirrorUrl,
  isValidGameBananaUrl,
  isValidMirrorUrl,
  normalizeSha256,
  canonicalizeChart,
  computeChartHash,
  evaluateChartFairness,
  resimulateReplay
} = require('./competitive');

const DATA_DIR = process.env.DATA_DIR || path.join(__dirname, 'data');
const COMP_DIR = path.join(DATA_DIR, 'competitive');
const CHARTS_DIR = path.join(COMP_DIR, 'charts');
const REPLAYS_DIR = path.join(COMP_DIR, 'replays');
const STATE_FILE = path.join(COMP_DIR, 'state.json');

const DATABASE_URL = String(process.env.DATABASE_URL || '').trim();

const COMMENT_MAX_LEN = 400;
const COMMENT_COOLDOWN_MS = 8000;
const CHART_UPLOAD_COOLDOWN_MS = 5000;
const REPORT_COOLDOWN_MS = 30000;
const MAX_OPEN_REPORTS_PER_USER = 5;
const MAX_STORED_CHARTS = 5000;
const MAX_INDEXED_MODS = 1000;
const MAX_HASHES_PER_MOD = 300;
const MAX_GROUPS_PER_MOD = 32;

let PgPool = null;
try { PgPool = require('pg').Pool; } catch (_) {}

let pool = null;
let pgReady = false;
let saveTimer = null;

// In-memory index (synced to Postgres or local JSON fallback)
const state = {
  charts: {},   // chartHash -> { chartHash, song, difficulty, keys, lengthMs, mirrorUrl, audioHash, uploadedBy, createdAt }
  mods: {},     // mirrorUrl -> { mirrorUrl, hashes: string[], updatedAt }
  scores: [],   // [{ id, chartHash, player, playerLower, score, accuracy, misses, sicks, goods, bads, shits, maxCombo, points, ranked, playbackRate, keys, portkeys, opponentMode, modUrl, audioHash, verdict, flags, hasReplay, submittedAt }]
  comments: [], // [{ id, targetType, targetId, author, authorLower, text, createdAt }]
  reports: []   // [{ id, targetType, targetId, reporter, reporterLower, reason, status, createdAt, resolvedBy, resolvedAt }]
};

const userCommentCooldown = new Map();
const userChartCooldown = new Map();
const userReportCooldown = new Map();
const chartCache = new Map();
const MAX_CHART_CACHE = 48;
const COOLDOWN_PRUNE_THRESHOLD = 500;
let _rankBoardCache = null; // { at: ms, board: Array, byLower: Map }

function setChartCache(hash, canonicalJson) {
  if (!hash || !canonicalJson) return;
  if (chartCache.has(hash)) chartCache.delete(hash);
  chartCache.set(hash, canonicalJson);
  while (chartCache.size > MAX_CHART_CACHE) {
    const oldest = chartCache.keys().next().value;
    if (oldest === undefined) break;
    chartCache.delete(oldest);
  }
}

function getChartCache(hash) {
  if (!chartCache.has(hash)) return null;
  const val = chartCache.get(hash);
  // Refresh LRU recency
  chartCache.delete(hash);
  chartCache.set(hash, val);
  return val;
}

function pruneCooldownMap(map, maxAgeMs, now) {
  if (map.size <= COOLDOWN_PRUNE_THRESHOLD) return;
  for (const [k, ts] of map.entries()) {
    if (!Number.isFinite(ts) || (now - ts) > maxAgeMs) map.delete(k);
  }
}

function invalidateRankCache() {
  _rankBoardCache = null;
}

function getAllTimeRankCache() {
  const now = Date.now();
  if (_rankBoardCache && (now - _rankBoardCache.at) < 5000) return _rankBoardCache;
  const board = getRankedTotalsByPlayer(0);
  const byLower = new Map();
  for (let i = 0; i < board.length; i++) {
    byLower.set(board[i].player.toLowerCase(), {
      rank: i + 1,
      totalPoints: board[i].points,
      avgAccuracy: board[i].avgAccuracy || 0,
      plays: board[i].plays || 0
    });
  }
  _rankBoardCache = { at: now, board, byLower };
  return _rankBoardCache;
}

function ensureDirs() {
  try { fs.mkdirSync(CHARTS_DIR, { recursive: true }); } catch (_) {}
  try { fs.mkdirSync(REPLAYS_DIR, { recursive: true }); } catch (_) {}
}

function sanitizePlainText(raw, maxLen) {
  return String(raw || '')
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, '')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, maxLen);
}

const BASE_CHARTS_FILE = path.join(__dirname, 'baseCharts.json');
const BASE_CHART_HASHES = new Set();
try {
  if (fs.existsSync(BASE_CHARTS_FILE)) {
    const parsedBase = JSON.parse(fs.readFileSync(BASE_CHARTS_FILE, 'utf8'));
    if (parsedBase && typeof parsedBase === 'object') {
      for (const h of Object.keys(parsedBase)) {
        const clean = normalizeSha256(h);
        if (clean) BASE_CHART_HASHES.add(clean);
      }
    }
  }
} catch (_) {}

function isChartRanked(chartRec, modUrl) {
  if (!chartRec) return isValidMirrorUrl(modUrl);
  if (BASE_CHART_HASHES.has(normalizeSha256(chartRec.chartHash))) return true;
  if (chartRec.fairness && (chartRec.fairness.verdict === 'unfair_spam' || chartRec.fairness.verdict === 'farm_trivial')) {
    return false;
  }
  return isValidMirrorUrl(chartRec.mirrorUrl);
}

function scheduleSave() {
  if (saveTimer) return;
  saveTimer = setTimeout(() => {
    saveTimer = null;
    persistState().catch(() => {});
  }, 600);
}

const pendingGithubCharts = new Set();
const pendingGithubReplays = new Set();
const MAX_PENDING_GITHUB = 500;

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}










async function persistState() {
  ensureDirs();
  const payload = JSON.stringify(state);
  try {
    fs.writeFileSync(STATE_FILE, payload, 'utf8');
  } catch (_) {}
  if (pgReady && pool) {
    try {
      await pool.query(
        `INSERT INTO uli_competitive_kv (k, v, updated_at) VALUES ('state', $1, NOW())
         ON CONFLICT (k) DO UPDATE SET v = EXCLUDED.v, updated_at = NOW()`,
        [payload]
      );
    } catch (_) {}
  }
}



async function readLocalOrPgChartJson(chartHash) {
  const h = normalizeSha256(chartHash);
  if (!h) return '';
  const cachedChart = getChartCache(h);
  if (cachedChart !== null) return cachedChart;
  const localPath = path.join(CHARTS_DIR, `${h}.json`);
  if (fs.existsSync(localPath)) {
    try { return fs.readFileSync(localPath, 'utf8'); } catch (_) {}
  }
  if (pgReady && pool) {
    try {
      const r = await pool.query(`SELECT canonical FROM uli_competitive_charts WHERE chart_hash = $1`, [h]);
      if (r.rows.length > 0 && r.rows[0].canonical) return r.rows[0].canonical;
    } catch (_) {}
  }
  return '';
}

async function readLocalOrPgReplayGz(scoreId) {
  const cleanId = String(scoreId || '').replace(/[^a-f0-9-]/gi, '');
  if (!cleanId) return null;
  const localPath = path.join(REPLAYS_DIR, `${cleanId}.json.gz`);
  if (fs.existsSync(localPath)) {
    try { return fs.readFileSync(localPath); } catch (_) {}
  }
  if (pgReady && pool) {
    try {
      const r = await pool.query(`SELECT gz FROM uli_competitive_replays WHERE score_id = $1`, [cleanId]);
      if (r.rows.length > 0 && r.rows[0].gz) return r.rows[0].gz;
    } catch (_) {}
  }
  return null;
}




async function init() {
  ensureDirs();
  try {
    if (fs.existsSync(STATE_FILE)) {
      const parsed = JSON.parse(fs.readFileSync(STATE_FILE, 'utf8'));
      if (parsed && typeof parsed === 'object') {
        if (parsed.charts && typeof parsed.charts === 'object') state.charts = parsed.charts;
        if (parsed.mods && typeof parsed.mods === 'object') state.mods = parsed.mods;
        if (Array.isArray(parsed.scores)) state.scores = parsed.scores;
        if (Array.isArray(parsed.comments)) state.comments = parsed.comments;
        if (Array.isArray(parsed.reports)) state.reports = parsed.reports;
      }
    }
  } catch (_) {}

  if (DATABASE_URL && PgPool) {
    try {
      const isLocal = DATABASE_URL.includes('localhost') || DATABASE_URL.includes('127.0.0.1');
      pool = new PgPool({
        connectionString: DATABASE_URL,
        ssl: isLocal ? false : { rejectUnauthorized: false },
        max: 4
      });
      await pool.query(`
        CREATE TABLE IF NOT EXISTS uli_competitive_kv (
          k TEXT PRIMARY KEY,
          v TEXT NOT NULL,
          updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        );
      `);
      await pool.query(`
        CREATE TABLE IF NOT EXISTS uli_competitive_replays (
          score_id TEXT PRIMARY KEY,
          gz BYTEA NOT NULL,
          created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        );
      `);
      await pool.query(`
        CREATE TABLE IF NOT EXISTS uli_competitive_charts (
          chart_hash TEXT PRIMARY KEY,
          canonical TEXT NOT NULL,
          created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        );
      `);
      const kv = await pool.query(`SELECT v FROM uli_competitive_kv WHERE k = 'state'`);
      if (kv.rows.length > 0) {
        const parsed = JSON.parse(kv.rows[0].v);
        if (parsed && typeof parsed === 'object') {
          if (parsed.charts && typeof parsed.charts === 'object') state.charts = parsed.charts;
          if (parsed.mods && typeof parsed.mods === 'object') state.mods = parsed.mods;
          if (Array.isArray(parsed.scores)) state.scores = parsed.scores;
          if (Array.isArray(parsed.comments)) state.comments = parsed.comments;
          if (Array.isArray(parsed.reports)) state.reports = parsed.reports;
        }
      }
      pgReady = true;
    } catch (_) {
      pgReady = false;
    }
  }

  ensureGithubRetryTimer();
}

async function saveCanonicalChart(chartHash, canonicalJson) {
  ensureDirs();
  setChartCache(chartHash, canonicalJson);
  try { fs.writeFileSync(path.join(CHARTS_DIR, `${chartHash}.json`), canonicalJson, 'utf8'); } catch (_) {}
  if (pgReady && pool) {
    try {
      await pool.query(
        `INSERT INTO uli_competitive_charts (chart_hash, canonical) VALUES ($1, $2) ON CONFLICT (chart_hash) DO NOTHING`,
        [chartHash, canonicalJson]
      );
    } catch (_) {}
  }
  const ok = await uploadChartToPrivateRepo(chartHash, canonicalJson);
  if (ok) {
    if (state.charts[chartHash]) {
      state.charts[chartHash].githubSynced = true;
      pendingGithubCharts.delete(chartHash);
    }
  } else if (GITHUB_TOKEN && GITHUB_REPO) {
  }
}

async function getCanonicalChart(chartHash) {
  const h = normalizeSha256(chartHash);
  if (!h) return null;
  const cachedChart = getChartCache(h);
  if (cachedChart !== null) return JSON.parse(cachedChart);
  const localPath = path.join(CHARTS_DIR, `${h}.json`);
  if (fs.existsSync(localPath)) {
    try {
      const txt = fs.readFileSync(localPath, 'utf8');
      setChartCache(h, txt);
      return JSON.parse(txt);
    } catch (_) {}
  }
  if (pgReady && pool) {
    try {
      const r = await pool.query(`SELECT canonical FROM uli_competitive_charts WHERE chart_hash = $1`, [h]);
      if (r.rows.length > 0) {
        const txt = r.rows[0].canonical;
        setChartCache(h, txt);
        return JSON.parse(txt);
      }
    } catch (_) {}
  }
  const ghTxt = '';
  if (ghTxt) {
    setChartCache(h, ghTxt);
    try { fs.writeFileSync(localPath, ghTxt, 'utf8'); } catch (_) {}
    return JSON.parse(ghTxt);
  }
  return null;
}

async function saveReplayGz(scoreId, replayObj, scoreEntry = null) {
  ensureDirs();
  const gz = zlib.gzipSync(Buffer.from(JSON.stringify(replayObj), 'utf8'));
  try { fs.writeFileSync(path.join(REPLAYS_DIR, `${scoreId}.json.gz`), gz); } catch (_) {}
  if (pgReady && pool) {
    try {
      await pool.query(
        `INSERT INTO uli_competitive_replays (score_id, gz) VALUES ($1, $2) ON CONFLICT (score_id) DO NOTHING`,
        [scoreId, gz]
      );
    } catch (_) {}
  }
  const ok = await uploadReplayToGithub(scoreId, gz);
  if (ok) {
    if (scoreEntry) scoreEntry.githubReplaySynced = true;
    pendingGithubReplays.delete(scoreId);
  } else if (GITHUB_TOKEN && GITHUB_REPO) {
  }
}

async function loadReplayJson(scoreId) {
  const cleanId = String(scoreId || '').replace(/[^a-f0-9-]/gi, '');
  if (!cleanId) return null;
  const localPath = path.join(REPLAYS_DIR, `${cleanId}.json.gz`);
  if (fs.existsSync(localPath)) {
    try {
      return JSON.parse(zlib.gunzipSync(fs.readFileSync(localPath)).toString('utf8'));
    } catch (_) {}
  }
  if (pgReady && pool) {
    try {
      const r = await pool.query(`SELECT gz FROM uli_competitive_replays WHERE score_id = $1`, [cleanId]);
      if (r.rows.length > 0) {
        return JSON.parse(zlib.gunzipSync(r.rows[0].gz).toString('utf8'));
      }
    } catch (_) {}
  }
  return null;
}

function getRankedTotalsByPlayer(sinceMs = 0) {
  // Best ranked FP per (playerLower, chartHash) so replaying the same chart never farms duplicate FP
  const bestMap = new Map();
  for (const s of state.scores) {
    if (!s || !s.ranked) continue;
    if (sinceMs > 0 && s.submittedAt < sinceMs) continue;
    const key = `${s.playerLower}::${s.chartHash}`;
    const prev = bestMap.get(key);
    if (!prev || s.points > prev.points || (s.points === prev.points && s.accuracy > prev.accuracy)) {
      bestMap.set(key, s);
    }
  }
  const totals = new Map();
  for (const s of bestMap.values()) {
    const rec = totals.get(s.playerLower) || {
      player: s.player,
      playerLower: s.playerLower,
      points: 0,
      plays: 0,
      accSum: 0
    };
    rec.points += Math.max(0, Math.floor(s.points || 0));
    rec.plays += 1;
    rec.accSum += Number(s.accuracy || 0);
    totals.set(s.playerLower, rec);
  }
  return Array.from(totals.values())
    .map((r) => ({
      player: r.player,
      points: r.points,
      plays: r.plays,
      avgAccuracy: r.plays > 0 ? Math.round((r.accSum / r.plays) * 100) / 100 : 0
    }))
    .sort((a, b) => b.points - a.points || b.avgAccuracy - a.avgAccuracy);
}

function getPlayerRankAndTotal(playerLower) {
  const cache = getAllTimeRankCache();
  const hit = cache.byLower.get(String(playerLower || '').toLowerCase());
  if (!hit) return { rank: cache.board.length + 1, totalPoints: 0 };
  return hit;
}

function getPlayerPublicRank(playerLower) {
  const cache = getAllTimeRankCache();
  const hit = cache.byLower.get(String(playerLower || '').toLowerCase());
  if (!hit) return { globalRank: 0, globalFP: 0, avgAccuracy: 0, plays: 0 };
  return {
    globalRank: hit.rank,
    globalFP: hit.totalPoints,
    avgAccuracy: hit.avgAccuracy || 0,
    plays: hit.plays || 0
  };
}

async function submitScore(account, body) {
  if (!account || !account.username) {
    return { status: 401, payload: { ok: false, error: 'Authentication required' } };
  }
  const userLower = account.usernameLower;
  const now = Date.now();
  const lastChartUp = userChartCooldown.get(userLower) || 0;

  let canonicalObj = null;
  let canonicalStr = '';
  let chartHash = normalizeSha256(body.chart_hash || body.chartHash || '');

  const rawChart = body.canonical_chart || body.chart || null;
  if (rawChart && typeof rawChart === 'object') {
    if (now - lastChartUp < CHART_UPLOAD_COOLDOWN_MS) {
      return { status: 429, payload: { ok: false, error: 'Submitting too fast, wait a few seconds.' } };
    }
    try {
      const c = canonicalizeChart(rawChart, Number(body.keys || 0), Number(body.length_ms || body.lengthMs || 0));
      canonicalStr = c.canonical;
      canonicalObj = c.obj;
      const computedHash = computeChartHash(canonicalStr);
      if (chartHash && chartHash !== computedHash) {
        return { status: 400, payload: { ok: false, error: 'chart_hash does not match canonical chart.' } };
      }
      chartHash = computedHash;
    } catch (e) {
      return { status: 400, payload: { ok: false, error: e.message || 'Invalid chart JSON' } };
    }
  } else if (chartHash) {
    canonicalObj = await getCanonicalChart(chartHash);
  }

  if (!chartHash || !canonicalObj) {
    return { status: 400, payload: { ok: false, error: 'Missing chart JSON or unknown chart_hash.' } };
  }

  // Deterministic Node.js anti-cheat re-simulation
  const sim = resimulateReplay(canonicalObj, body);
  if (!sim.ok) {
    return {
      status: 400,
      payload: {
        ok: false,
        verdict: sim.verdict,
        error: 'Replay rejected by anti-cheat: ' + [...sim.reasons, ...sim.flags].join(', '),
        reasons: sim.reasons,
        flags: sim.flags
      }
    };
  }

  pruneCooldownMap(userChartCooldown, CHART_UPLOAD_COOLDOWN_MS * 4, now);
  userChartCooldown.set(userLower, now);

  const cleanMirror = sanitizeMirrorUrl(body.mod_url || body.modUrl || body.modURL || '');
  const audioHash = normalizeSha256(body.audio_hash || body.audioHash || '');
  const existingChart = state.charts[chartHash];
  const isBaseChart = BASE_CHART_HASHES.has(chartHash);
  const hasMirrorOrBase = isBaseChart
    || isValidMirrorUrl(cleanMirror)
    || (existingChart && isValidMirrorUrl(existingChart.mirrorUrl));
  if (!hasMirrorOrBase) {
    return { status: 400, payload: { ok: false, error: 'Mod link required to submit scores.' } };
  }
  const playSide = body.opponent_mode === true ? 0 : 1;
  const playFairness = evaluateChartFairness(canonicalObj, { isBase: isBaseChart, side: playSide });
  if (!existingChart) {
    if (Object.keys(state.charts).length >= MAX_STORED_CHARTS) {
      return { status: 429, payload: { ok: false, error: 'Chart catalog limit reached.' } };
    }
    const chartFairness = evaluateChartFairness(canonicalObj, { isBase: isBaseChart });
    state.charts[chartHash] = {
      chartHash,
      song: sanitizePlainText(body.song || 'Unknown', 96),
      difficulty: sanitizePlainText(body.difficulty || 'Normal', 32),
      keys: canonicalObj.keys,
      lengthMs: canonicalObj.lengthMs,
      mirrorUrl: cleanMirror,
      audioHash,
      uploadedBy: account.username,
      createdAt: now,
      githubSynced: false,
      fairness: {
        verdict: chartFairness.verdict,
        reasons: chartFairness.reasons,
        fpMultiplier: chartFairness.fpMultiplier,
        metrics: chartFairness.metrics
      }
    };
    if (canonicalStr) {
      await saveCanonicalChart(chartHash, canonicalStr);
    }
  } else {
    if (!existingChart.mirrorUrl && isValidMirrorUrl(cleanMirror)) {
      existingChart.mirrorUrl = cleanMirror;
    }
    if (!existingChart.audioHash && audioHash) existingChart.audioHash = audioHash;
    if (!existingChart.fairness) {
      const chartFairness = evaluateChartFairness(canonicalObj, { isBase: isBaseChart });
      existingChart.fairness = {
        verdict: chartFairness.verdict,
        reasons: chartFairness.reasons,
        fpMultiplier: chartFairness.fpMultiplier,
        metrics: chartFairness.metrics
      };
    }
  }

  const chartRec = state.charts[chartHash];
  const adminOverrideRanked = false;
  const fairnessBlocked = !playFairness.ok && !adminOverrideRanked;
  const simStats = sim.simulated;
  const baseChartKeys = Number(canonicalObj.keys) || 4;
  const isDownPort = simStats.effectiveKeys < baseChartKeys;
  const keysInRankedRange = simStats.effectiveKeys >= 4 && simStats.effectiveKeys <= 9;
  const ranked = (fairnessBlocked || !keysInRankedRange || isDownPort) ? false : isChartRanked(chartRec, cleanMirror);
  const before = getPlayerRankAndTotal(userLower);

  const scoreId = crypto.randomUUID();
  const effFpMultiplier = adminOverrideRanked ? 1.0 : (playFairness.ok ? playFairness.fpMultiplier : 0);
  const adjustedPoints = (fairnessBlocked || isDownPort)
    ? 0
    : (effFpMultiplier < 1.0 ? Math.floor(simStats.points * effFpMultiplier) : simStats.points);
  simStats.rawPoints = simStats.points;
  simStats.points = adjustedPoints;
  const cleanSkin = sanitizePlainText(body.skin || '', 64);
  const cleanSkinModUrl = sanitizeMirrorUrl(body.skin_mod_url || body.skinModUrl || '');
  const cleanBuildVersion = sanitizePlainText(body.build_version || body.buildVersion || '', 24);
  const cleanBuildCommit = sanitizePlainText(body.build_commit || body.buildCommit || '', 16).replace(/[^a-fA-F0-9]/g, '').toLowerCase();
  const cleanBuildHash = sanitizePlainText(body.build_hash || body.buildHash || '', 64).replace(/[^a-fA-F0-9]/g, '').toLowerCase();
  const cleanBuildPlatform = sanitizePlainText(body.build_platform || body.buildPlatform || '', 24);
  const entry = {
    id: scoreId,
    chartHash,
    song: chartRec.song,
    difficulty: chartRec.difficulty,
    player: account.username,
    playerLower: userLower,
    score: simStats.score,
    accuracy: simStats.accuracy,
    misses: simStats.misses,
    sicks: simStats.sicks,
    goods: simStats.goods,
    bads: simStats.bads,
    shits: simStats.shits,
    maxCombo: simStats.maxCombo,
    points: adjustedPoints,
    rawPoints: simStats.rawPoints,
    ranked,
    playbackRate: simStats.playbackRate,
    keys: simStats.effectiveKeys,
    portkeys: sanitizePlainText(body.portkeys || (body.gameplay_modifiers && body.gameplay_modifiers.portkeys) || 'Off', 16),
    opponentMode: body.opponent_mode === true,
    skin: cleanSkin,
    skinModUrl: cleanSkinModUrl,
    buildVersion: cleanBuildVersion,
    buildCommit: cleanBuildCommit,
    buildHash: cleanBuildHash,
    buildPlatform: cleanBuildPlatform,
    modUrl: cleanMirror || chartRec.mirrorUrl || '',
    audioHash,
    verdict: sim.verdict,
    flags: sim.flags,
    fairnessVerdict: playFairness.verdict,
    fairnessReasons: playFairness.reasons,
    fpMultiplier: effFpMultiplier,
    hasReplay: true,
    submittedAt: now
  };

  state.scores.push(entry);
  invalidateRankCache();
  await saveReplayGz(scoreId, {
    ...body,
    skin: cleanSkin,
    skin_mod_url: cleanSkinModUrl,
    build_version: cleanBuildVersion,
    build_commit: cleanBuildCommit,
    build_hash: cleanBuildHash,
    build_platform: cleanBuildPlatform,
    chart_hash: chartHash,
    player: account.username,
    canonical_chart: undefined,
    chart: undefined,
    verified_stats: simStats,
    verdict: sim.verdict,
    ranked
  }, entry);
  scheduleSave();

  const after = getPlayerRankAndTotal(userLower);
  const gainedPoints = ranked ? Math.max(0, after.totalPoints - before.totalPoints) : 0;
  const climbedRanks = ranked ? Math.max(0, before.rank - after.rank) : 0;

  return {
    status: 200,
    payload: {
      ok: true,
      scoreId,
      chartHash,
      ranked,
      points: adjustedPoints,
      rawPoints: simStats.rawPoints,
      fairnessVerdict: playFairness.verdict,
      fairnessReasons: playFairness.reasons,
      fpMultiplier: effFpMultiplier,
      gainedPoints,
      totalPoints: after.totalPoints,
      climbedRanks,
      verdict: sim.verdict,
      flags: sim.flags,
      stats: simStats
    }
  };
}

function sanitizePublicChart(chart) {
  if (!chart) return null;
  return {
    chartHash: chart.chartHash,
    song: chart.song,
    difficulty: chart.difficulty,
    keys: chart.keys,
    lengthMs: chart.lengthMs,
    mirrorUrl: chart.mirrorUrl || '',
    audioHash: chart.audioHash || '',
    createdAt: chart.createdAt || 0,
    verified: false,
    fairness: chart.fairness || null
  };
}

function getLeaderboard(chartHash, page = 1, keysFilter = 0, period = 'all', side = 'all', sort = 'fp') {
  const h = normalizeSha256(chartHash);
  if (!h) return { ok: false, error: 'Invalid chartHash' };
  const pageSize = 20;
  const p = Math.max(1, parseInt(page, 10) || 1);
  const k = parseInt(keysFilter, 10) || 0;
  const pMode = (period === 'week' || period === 'month') ? period : 'all';
  const sMode = (side === 'bf' || side === 'dad') ? side : 'all';
  const sortMode = (sort === 'score' || sort === 'acc' || sort === 'recent') ? sort : 'fp';
  const sinceMs = pMode === 'week'
    ? (Date.now() - 7 * 24 * 60 * 60 * 1000)
    : (pMode === 'month' ? (Date.now() - 30 * 24 * 60 * 60 * 1000) : 0);
  const chart = state.charts[h] || null;
  const ranked = chart ? isChartRanked(chart, chart.mirrorUrl) : BASE_CHART_HASHES.has(h);

  const cmpScore = (a, b) => {
    if (sortMode === 'score') return b.score - a.score || b.accuracy - a.accuracy || a.misses - b.misses;
    if (sortMode === 'acc') return b.accuracy - a.accuracy || b.points - a.points || b.score - a.score;
    if (sortMode === 'recent') return (Number(b.submittedAt) || 0) - (Number(a.submittedAt) || 0);
    return b.points - a.points || b.accuracy - a.accuracy || a.misses - b.misses || b.score - a.score;
  };

  const sorted = state.scores
    .filter((s) => s.chartHash === h
      && (k <= 0 || s.keys === k)
      && (sinceMs === 0 || (Number(s.submittedAt) || 0) >= sinceMs)
      && (sMode === 'all' || (sMode === 'dad' ? s.opponentMode === true : s.opponentMode !== true)))
    .sort(cmpScore);

  const seenPlayers = new Set();
  const filtered = [];
  for (const s of sorted) {
    if (sortMode !== 'recent') {
      const pKey = String(s.playerLower || s.player || '').trim().toLowerCase();
      if (pKey) {
        if (seenPlayers.has(pKey)) continue;
        seenPlayers.add(pKey);
      }
    }
    filtered.push(s);
  }

  const slice = filtered.slice((p - 1) * pageSize, p * pageSize);
  return {
    ok: true,
    chartHash: h,
    period: pMode,
    side: sMode,
    sort: sortMode,
    ranked,
    chart: sanitizePublicChart(chart),
    total: filtered.length,
    page: p,
    scores: slice
  };
}

function getTopPlayers(page = 1, category = 'all') {
  const pageSize = 25;
  const p = Math.max(1, parseInt(page, 10) || 1);
  const cat = (category === 'week' || category === 'month') ? category : 'all';
  const sinceMs = cat === 'week'
    ? (Date.now() - 7 * 24 * 60 * 60 * 1000)
    : (cat === 'month' ? (Date.now() - 30 * 24 * 60 * 60 * 1000) : 0);
  const board = getRankedTotalsByPlayer(sinceMs);
  return {
    ok: true,
    category: cat,
    total: board.length,
    page: p,
    players: board.slice((p - 1) * pageSize, p * pageSize)
  };
}

function getComments(targetType, targetId, page = 1) {
  const tt = targetType === 'score' ? 'score' : 'chart';
  const tid = sanitizePlainText(targetId, 80);
  const p = Math.max(1, parseInt(page, 10) || 1);
  const pageSize = 30;
  const list = state.comments
    .filter((c) => c.targetType === tt && c.targetId === tid)
    .sort((a, b) => b.createdAt - a.createdAt);
  return {
    ok: true,
    total: list.length,
    page: p,
    comments: list.slice((p - 1) * pageSize, p * pageSize)
  };
}

function addComment(account, targetType, targetId, text, atMs = 0) {
  if (!account || !account.username) return { status: 401, payload: { ok: false, error: 'Authentication required' } };
  const tt = targetType === 'score' ? 'score' : (targetType === 'chart' ? 'chart' : '');
  const tid = sanitizePlainText(targetId, 80);
  const cleanText = sanitizePlainText(text, COMMENT_MAX_LEN);
  const safeAt = (Number.isFinite(Number(atMs)) && Number(atMs) >= 0) ? Math.min(3600000, Math.round(Number(atMs))) : 0;
  if (!tt || !tid) return { status: 400, payload: { ok: false, error: 'Invalid comment target' } };
  if (cleanText.length < 1) return { status: 400, payload: { ok: false, error: 'Comment cannot be empty' } };
  const now = Date.now();
  const prev = userCommentCooldown.get(account.usernameLower) || 0;
  if (now - prev < COMMENT_COOLDOWN_MS) {
    return { status: 429, payload: { ok: false, error: 'Please wait a few seconds before commenting again.' } };
  }
  pruneCooldownMap(userCommentCooldown, COMMENT_COOLDOWN_MS * 4, now);
  userCommentCooldown.set(account.usernameLower, now);
  const item = {
    id: crypto.randomUUID(),
    targetType: tt,
    targetId: tid,
    author: account.username,
    authorLower: account.usernameLower,
    text: cleanText,
    at: safeAt,
    createdAt: now
  };
  state.comments.push(item);
  scheduleSave();
  return { status: 200, payload: { ok: true, comment: item } };
}

function deleteComment(account, isAdmin, commentId) {
  if (!account) return { status: 401, payload: { ok: false, error: 'Authentication required' } };
  const idx = state.comments.findIndex((c) => c.id === commentId);
  if (idx < 0) return { status: 404, payload: { ok: false, error: 'Comment not found' } };
  if (!isAdmin && state.comments[idx].authorLower !== account.usernameLower) {
    return { status: 403, payload: { ok: false, error: 'Forbidden' } };
  }
  state.comments.splice(idx, 1);
  scheduleSave();
  return { status: 200, payload: { ok: true } };
}

function addReport(account, targetType, targetId, reason) {
  if (!account || !account.username) return { status: 401, payload: { ok: false, error: 'Authentication required' } };
  const tt = (targetType === 'score' || targetType === 'comment') ? targetType : '';
  const tid = sanitizePlainText(targetId, 80);
  const cleanReason = sanitizePlainText(reason, 300);
  if (!tt || !tid || cleanReason.length < 3) {
    return { status: 400, payload: { ok: false, error: 'Provide targetType, targetId, and a short reason.' } };
  }
  const now = Date.now();
  const prevRep = userReportCooldown.get(account.usernameLower) || 0;
  if (now - prevRep < REPORT_COOLDOWN_MS) {
    return { status: 429, payload: { ok: false, error: 'Please wait before submitting another report.' } };
  }
  const openCount = state.reports.filter((r) => r.status === 'open' && r.reporterLower === account.usernameLower).length;
  if (openCount >= MAX_OPEN_REPORTS_PER_USER) {
    return { status: 429, payload: { ok: false, error: 'Too many open reports pending review.' } };
  }
  pruneCooldownMap(userReportCooldown, REPORT_COOLDOWN_MS * 4, now);
  userReportCooldown.set(account.usernameLower, now);
  const rep = {
    id: crypto.randomUUID(),
    targetType: tt,
    targetId: tid,
    reporter: account.username,
    reporterLower: account.usernameLower,
    reason: cleanReason,
    status: 'open',
    createdAt: now,
    resolvedBy: '',
    resolvedAt: 0
  };
  state.reports.unshift(rep);
  if (state.reports.length > 500) {
    // Evict resolved/dismissed reports first so open reports cannot be pushed out by spam
    for (let i = state.reports.length - 1; i >= 0 && state.reports.length > 500; i--) {
      if (state.reports[i].status !== 'open') state.reports.splice(i, 1);
    }
    if (state.reports.length > 500) state.reports.length = 500;
  }
  scheduleSave();
  return { status: 200, payload: { ok: true, report: rep } };
}





function deleteReportAdmin(reportId) {
  const idx = state.reports.findIndex((r) => r && r.id === reportId);
  if (idx < 0) return { status: 404, payload: { ok: false, error: 'Report not found' } };
  const [removed] = state.reports.splice(idx, 1);
  scheduleSave();
  return { status: 200, payload: { ok: true, report: removed } };
}

function normalizeModHashList(rawList) {
  if (!Array.isArray(rawList)) return [];
  const seen = new Set();
  for (const item of rawList) {
    if (seen.size >= MAX_HASHES_PER_MOD) break;
    const h = normalizeSha256(item);
    if (!h || BASE_CHART_HASHES.has(h)) continue;
    seen.add(h);
  }
  return Array.from(seen).sort();
}

function normalizeModGroups(rawGroups) {
  if (!Array.isArray(rawGroups)) return [];
  const out = [];
  const seenKeys = new Set();
  for (const grp of rawGroups) {
    if (out.length >= MAX_GROUPS_PER_MOD) break;
    const norm = normalizeModHashList(grp);
    if (norm.length === 0) continue;
    const key = norm.join(',');
    if (seenKeys.has(key)) continue;
    seenKeys.add(key);
    out.push(norm);
  }
  return out;
}

function indexModCharts(account, body) {
  if (!account || !account.username) {
    return { status: 401, payload: { ok: false, error: 'Authentication required' } };
  }
  const cleanUrl = sanitizeMirrorUrl(body && (body.modUrl || body.mod_url || ''));
  if (!isValidMirrorUrl(cleanUrl)) {
    return { status: 400, payload: { ok: false, error: 'Valid GameBanana or Google Drive URL required.' } };
  }
  const hashes = normalizeModHashList(body && (body.chartHashes || body.hashes));
  const groups = normalizeModGroups(body && body.modGroups);
  if (hashes.length === 0 && groups.length === 0) {
    return { status: 400, payload: { ok: false, error: 'No valid chart hashes provided.' } };
  }
  if (!state.mods || typeof state.mods !== 'object') state.mods = {};
  const existing = state.mods[cleanUrl];
  if (!existing && Object.keys(state.mods).length >= MAX_INDEXED_MODS) {
    return { status: 429, payload: { ok: false, error: 'Mod index limit reached.' } };
  }
  const merged = new Set(existing && Array.isArray(existing.hashes) ? existing.hashes : []);
  for (const h of hashes) {
    if (merged.size >= MAX_HASHES_PER_MOD) break;
    merged.add(h);
  }
  for (const g of groups) {
    for (const h of g) {
      if (merged.size >= MAX_HASHES_PER_MOD) break;
      merged.add(h);
    }
  }
  const mergedGroups = [];
  const seenGroupKeys = new Set();
  const prevGroups = existing && Array.isArray(existing.groups) ? existing.groups : [];
  for (const g of prevGroups.concat(groups)) {
    if (mergedGroups.length >= MAX_GROUPS_PER_MOD) break;
    const norm = normalizeModHashList(g);
    if (norm.length === 0) continue;
    const key = norm.join(',');
    if (seenGroupKeys.has(key)) continue;
    seenGroupKeys.add(key);
    mergedGroups.push(norm);
  }
  state.mods[cleanUrl] = {
    mirrorUrl: cleanUrl,
    hashes: Array.from(merged).sort(),
    updatedAt: Date.now()
  };
  if (mergedGroups.length > 0) state.mods[cleanUrl].groups = mergedGroups;
  scheduleSave();
  return { status: 200, payload: { ok: true, mirrorUrl: cleanUrl, count: state.mods[cleanUrl].hashes.length, groups: mergedGroups.length } };
}

function matchModByHashes(body) {
  const localHashes = normalizeModHashList(body && (body.chartHashes || body.hashes));
  if (localHashes.length === 0) {
    return { ok: true, matched: false, mirrorUrl: '', overlap: 0, localTotal: 0, modTotal: 0 };
  }
  const localSet = new Set(localHashes);
  const candidateSets = []; // [{ mirrorUrl, set }]

  if (state.mods && typeof state.mods === 'object') {
    for (const [url, rec] of Object.entries(state.mods)) {
      if (!rec || !isValidMirrorUrl(url)) continue;
      if (Array.isArray(rec.hashes)) {
        const s = new Set();
        for (const h of rec.hashes) if (h && !BASE_CHART_HASHES.has(h)) s.add(h);
        if (s.size > 0) candidateSets.push({ mirrorUrl: url, set: s });
      }
      if (Array.isArray(rec.groups)) {
        for (const grp of rec.groups) {
          if (!Array.isArray(grp)) continue;
          const gs = new Set();
          for (const h of grp) if (h && !BASE_CHART_HASHES.has(h)) gs.add(h);
          if (gs.size > 0) candidateSets.push({ mirrorUrl: url, set: gs });
        }
      }
    }
  }
  // Fallback: merge existing per-chart mirror registrations so older indexed mods also match
  const chartFallback = new Map();
  for (const c of Object.values(state.charts)) {
    if (!c || !isValidMirrorUrl(c.mirrorUrl)) continue;
    const h = normalizeSha256(c.chartHash);
    if (!h || BASE_CHART_HASHES.has(h)) continue;
    let s = chartFallback.get(c.mirrorUrl);
    if (!s) { s = new Set(); chartFallback.set(c.mirrorUrl, s); }
    s.add(h);
  }
  for (const [url, s] of chartFallback.entries()) {
    candidateSets.push({ mirrorUrl: url, set: s });
  }

  let best = null;
  for (const { mirrorUrl: url, set: modSet } of candidateSets) {
    let overlap = 0;
    for (const h of localSet) {
      if (modSet.has(h)) overlap++;
    }
    if (overlap === 0) continue;
    const localRatio = overlap / localSet.size;
    const modRatio = overlap / modSet.size;
    const exactSingle = (localSet.size === 1 && modSet.size === 1 && overlap === 1);
    const strongSetMatch = (overlap >= 2 && localRatio >= 0.80 && modRatio >= 0.80);
    if (!exactSingle && !strongSetMatch) continue;
    const score = overlap * 10 + localRatio + modRatio;
    if (!best || score > best.score) {
      best = { mirrorUrl: url, overlap, localTotal: localSet.size, modTotal: modSet.size, score };
    }
  }
  if (!best) {
    return { ok: true, matched: false, mirrorUrl: '', overlap: 0, localTotal: localSet.size, modTotal: 0 };
  }
  return {
    ok: true,
    matched: true,
    mirrorUrl: best.mirrorUrl,
    overlap: best.overlap,
    localTotal: best.localTotal,
    modTotal: best.modTotal
  };
}

function sanitizeHubScore(s) {
  const ch = state.charts[s.chartHash] || null;
  return {
    id: s.id,
    chartHash: s.chartHash,
    song: s.song || (ch ? ch.song : 'Unknown'),
    difficulty: s.difficulty || (ch ? ch.difficulty : 'Normal'),
    player: s.player || '',
    score: Number(s.score) || 0,
    accuracy: Number(s.accuracy) || 0,
    misses: Number(s.misses) || 0,
    sicks: Number(s.sicks) || 0,
    goods: Number(s.goods) || 0,
    bads: Number(s.bads) || 0,
    shits: Number(s.shits) || 0,
    maxCombo: Number(s.maxCombo) || 0,
    points: Number(s.points) || 0,
    ranked: s.ranked === true,
    playbackRate: Number(s.playbackRate) || 1.0,
    keys: Number(s.keys) || 4,
    portkeys: s.portkeys || 'Off',
    opponentMode: s.opponentMode === true,
    modUrl: s.modUrl || (ch ? ch.mirrorUrl : '') || '',
    verdict: s.verdict || '',
    hasReplay: s.hasReplay === true,
    submittedAt: Number(s.submittedAt) || 0
  };
}

function getPlayerScores(playerLower, page = 1, sort = 'fp', period = 'all', keysFilter = 0) {
  const pLow = String(playerLower || '').trim().toLowerCase();
  const pageSize = 15;
  const p = Math.max(1, parseInt(page, 10) || 1);
  const k = parseInt(keysFilter, 10) || 0;
  const pMode = (period === 'week' || period === 'month') ? period : 'all';
  const sortMode = (sort === 'score' || sort === 'acc' || sort === 'recent') ? sort : 'fp';
  const sinceMs = pMode === 'week'
    ? (Date.now() - 7 * 24 * 60 * 60 * 1000)
    : (pMode === 'month' ? (Date.now() - 30 * 24 * 60 * 60 * 1000) : 0);

  const allPlayer = state.scores.filter((s) => String(s.playerLower || s.player || '').trim().toLowerCase() === pLow);
  const filteredRaw = allPlayer.filter((s) =>
    (k <= 0 || Number(s.keys) === k) &&
    (sinceMs === 0 || (Number(s.submittedAt) || 0) >= sinceMs)
  );

  const cmp = (a, b) => {
    if (sortMode === 'score') return b.score - a.score || b.accuracy - a.accuracy;
    if (sortMode === 'acc') return b.accuracy - a.accuracy || b.points - a.points;
    if (sortMode === 'recent') return (Number(b.submittedAt) || 0) - (Number(a.submittedAt) || 0);
    return b.points - a.points || b.accuracy - a.accuracy || b.score - a.score;
  };
  filteredRaw.sort(cmp);

  const list = [];
  if (sortMode === 'recent') {
    for (const s of filteredRaw) list.push(s);
  } else {
    const seen = new Set();
    for (const s of filteredRaw) {
      const key = `${s.chartHash}|${s.opponentMode === true ? 1 : 0}`;
      if (seen.has(key)) continue;
      seen.add(key);
      list.push(s);
    }
  }

  return {
    ok: true,
    totalPlays: allPlayer.length,
    total: list.length,
    page: p,
    pageSize,
    sort: sortMode,
    period: pMode,
    scores: list.slice((p - 1) * pageSize, p * pageSize).map(sanitizeHubScore)
  };
}

function getRecentScores(limit = 15) {
  const n = Math.max(1, Math.min(40, parseInt(limit, 10) || 15));
  return state.scores
    .slice()
    .sort((a, b) => (Number(b.submittedAt) || 0) - (Number(a.submittedAt) || 0))
    .slice(0, n)
    .map(sanitizeHubScore);
}

function listCharts(query = '', rankedFilter = 'all', keysFilter = 0, sort = 'plays', page = 1) {
  const q = String(query || '').trim().toLowerCase();
  const rFilter = (rankedFilter === 'ranked' || rankedFilter === 'unranked') ? rankedFilter : 'all';
  const k = parseInt(keysFilter, 10) || 0;
  const sortMode = (sort === 'recent' || sort === 'name') ? sort : 'plays';
  const pageSize = 14;
  const p = Math.max(1, parseInt(page, 10) || 1);

  const statsMap = new Map();
  for (const s of state.scores) {
    const h = s.chartHash;
    if (!h) continue;
    let st = statsMap.get(h);
    if (!st) {
      st = { playCount: 0, lastPlayedAt: 0, top: null };
      statsMap.set(h, st);
    }
    st.playCount++;
    const ts = Number(s.submittedAt) || 0;
    if (ts > st.lastPlayedAt) st.lastPlayedAt = ts;
    if (!st.top || s.points > st.top.points || (s.points === st.top.points && s.score > st.top.score)) {
      st.top = s;
    }
  }

  const items = [];
  for (const h of Object.keys(state.charts)) {
    const c = state.charts[h];
    if (!c) continue;
    const ranked = isChartRanked(c, c.mirrorUrl);
    if (rFilter === 'ranked' && !ranked) continue;
    if (rFilter === 'unranked' && ranked) continue;
    const cKeys = Number(c.keys) || 4;
    if (k > 0 && cKeys !== k) continue;
    if (q) {
      const hay = `${c.song || ''} ${c.difficulty || ''} ${c.mirrorUrl || ''}`.toLowerCase();
      if (!hay.includes(q)) continue;
    }
    const st = statsMap.get(h) || { playCount: 0, lastPlayedAt: 0, top: null };
    items.push({
      chartHash: c.chartHash,
      song: c.song || 'Unknown',
      difficulty: c.difficulty || 'Normal',
      keys: cKeys,
      ranked,
      verified: false,
      mirrorUrl: c.mirrorUrl || '',
      audioHash: c.audioHash || '',
      createdAt: Number(c.createdAt) || 0,
      playCount: st.playCount,
      lastPlayedAt: st.lastPlayedAt,
      topPlayer: st.top ? (st.top.player || '') : '',
      topScore: st.top ? (Number(st.top.score) || 0) : 0,
      topAcc: st.top ? (Number(st.top.accuracy) || 0) : 0,
      topFP: st.top ? (Number(st.top.points) || 0) : 0,
      topScoreId: st.top ? (st.top.id || '') : '',
      topHasReplay: st.top ? (st.top.hasReplay === true) : false
    });
  }

  if (sortMode === 'recent') {
    items.sort((a, b) => (b.lastPlayedAt - a.lastPlayedAt) || (b.playCount - a.playCount));
  } else if (sortMode === 'name') {
    items.sort((a, b) => a.song.localeCompare(b.song) || a.difficulty.localeCompare(b.difficulty));
  } else {
    items.sort((a, b) => (b.playCount - a.playCount) || (b.lastPlayedAt - a.lastPlayedAt) || a.song.localeCompare(b.song));
  }

  return {
    ok: true,
    total: items.length,
    page: p,
    pageSize,
    sort: sortMode,
    ranked: rFilter,
    charts: items.slice((p - 1) * pageSize, p * pageSize)
  };
}

module.exports = {
  init,
  state,
  submitScore,
  indexModCharts,
  matchModByHashes,
  getLeaderboard,
  getTopPlayers,
  getPlayerPublicRank,
  getPlayerScores,
  getRecentScores,
  listCharts,
  getCanonicalChart,
  loadReplayJson,
  getComments,
  addComment,
  deleteComment,
  addReport,
  deleteReportAdmin,
  BASE_CHART_HASHES,
  isChartRanked,
  isValidMirrorUrl,
  sanitizePublicChart
};
