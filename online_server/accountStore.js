'use strict';

const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
let PgPool = null;
try {
  PgPool = require('pg').Pool;
} catch (_) {
  PgPool = null;
}

const os = require('os');
const DATA_DIR = process.env.DATA_DIR || path.join(__dirname, 'data');
const LOCAL_BACKUP_FILE = path.join(DATA_DIR, 'accounts.json');
const AVATARS_DIR = path.join(DATA_DIR, 'avatars');
const MAX_AVATAR_BYTES = 16384; // 16 KB hard cap (client sends 128x128 JPEG)
const MIN_AVATAR_DIM = 16;
const MAX_AVATAR_DIM = 256;
const MAX_AVATAR_MEM_CACHE = 300;
/** @type {Map<string, { bytes: Buffer, mime: string, hash: string }>} */
const avatarMemCache = new Map();

const DATABASE_URL = String(process.env.DATABASE_URL || '').trim();

const TOKEN_TTL_MS = 90 * 24 * 60 * 60 * 1000;
const MAX_TOKENS_PER_USER = 5;
const MAX_FRIENDS_PER_USER = 100;
const MAX_PENDING_PER_USER = 50;

/** @type {Map<string, any>} usernameLower -> account record */
const accounts = new Map();
/** @type {Map<string, string>} sha256(token) -> usernameLower */
const tokenIndex = new Map();
/** @type {any[]} */
let userReports = [];
/** @type {Map<string, { reason: string, targetUser: string, bannedBy: string, bannedAt: number }>} ipHash -> ban record */
const bannedIps = new Map();
/** @type {Map<string, { username: string, deletedAt: number, deletedBy: string, reason: string }>} usernameLower -> permanently blocked deleted username */
const deletedUsernames = new Map();
/** @type {any[]} */
let bugReports = [];
/** @type {any[]} */
let suggestions = [];
const MAX_SUGGESTIONS = 50;
const MAX_SUGGESTION_REPLIES = 300;
/** @type {any[]} */
let netAudit = [];
let netStats = {
  p2pOk: 0,
  p2pRecoveredAfterCloud: 0,
  p2pFallbackCloud: 0,
  p2pCancelledUser: 0,
  cloudOk: 0,
  cloudFailed: 0,
  cloudCancelledUser: 0,
  voiceP2pOk: 0,
  voiceP2pRecovered: 0,
  voiceWsFallback: 0
};

const MAX_USER_REPORTS = 200;
const MAX_BUG_REPORTS = 150;
const MAX_NET_AUDIT = 250;
const CLEAR_LOGS_EPOCH = '2026-12-12-v451-clean';
let logsClearedEpoch = '';

function sanitizeCleanText(str, maxLen = 200) {
  if (typeof str !== 'string') return '';
  return str.replace(/[\r\n\t\x00-\x1f]/g, ' ').trim().slice(0, maxLen);
}

let pgPool = null;
let pgReady = false;
let lastGithubSyncAt = 0;
let lastPgSyncAt = 0;
let lastGithubError = '';

function sha256Hex(str) {
  return crypto.createHash('sha256').update(String(str), 'utf8').digest('hex');
}

function hashPassword(password) {
  const salt = crypto.randomBytes(16).toString('hex');
  const hash = crypto.scryptSync(password, salt, 64).toString('hex');
  return `scrypt$${salt}$${hash}`;
}

function verifyPassword(password, stored) {
  if (typeof stored !== 'string' || !stored.startsWith('scrypt$')) return false;
  const parts = stored.split('$');
  if (parts.length !== 3) return false;
  const salt = parts[1];
  const expectedHex = parts[2];
  try {
    const derived = crypto.scryptSync(password, salt, 64);
    const expected = Buffer.from(expectedHex, 'hex');
    if (derived.length !== expected.length) return false;
    return crypto.timingSafeEqual(derived, expected);
  } catch (_) {
    return false;
  }
}

function normalizeUsername(raw) {
  if (typeof raw !== 'string') return '';
  return raw.trim();
}

function validateUsername(raw) {
  const name = normalizeUsername(raw);
  if (name.length < 3 || name.length > 20) {
    return { ok: false, error: 'Username must be 3 to 20 characters.' };
  }
  if (!/^[A-Za-z0-9_.-]+$/.test(name)) {
    return { ok: false, error: 'Username can only use letters, numbers, _ . -' };
  }
  const lower = name.toLowerCase();
  if (lower === 'guest' || lower === 'system' || lower === 'admin' || lower === 'server') {
    return { ok: false, error: 'This username is reserved.' };
  }
  return { ok: true, username: name, lower };
}

function validatePassword(raw) {
  if (typeof raw !== 'string' || raw.length < 6) {
    return { ok: false, error: 'Password must be at least 6 characters.' };
  }
  if (raw.length > 72) {
    return { ok: false, error: 'Password is too long (max 72 characters).' };
  }
  return { ok: true, password: raw };
}

function sanitizeAccountRecord(rec) {
  if (!rec || typeof rec !== 'object' || !rec.username || !rec.usernameLower || !rec.passHash) return null;
  const now = Date.now();
  const lower = String(rec.usernameLower).toLowerCase().slice(0, 20);
  const tokens = Array.isArray(rec.tokens)
    ? rec.tokens.filter((t) => t && typeof t.h === 'string' && (!t.exp || t.exp > now)).slice(-MAX_TOKENS_PER_USER)
    : [];
  const isAdm = false;
  return {
    username: String(rec.username).slice(0, 20),
    usernameLower: lower,
    passHash: String(rec.passHash),
    createdAt: Number(rec.createdAt) || now,
    lastSeenAt: Number(rec.lastSeenAt) || now,
    skin: typeof rec.skin === 'string' ? rec.skin.slice(0, 64) : '',
    bio: sanitizeCleanText(rec.bio || '', 200),
    avatarHash: typeof rec.avatarHash === 'string' ? rec.avatarHash.replace(/[^a-f0-9]/gi, '').slice(0, 16) : '',
    avatarPendingHash: typeof rec.avatarPendingHash === 'string' ? rec.avatarPendingHash.replace(/[^a-f0-9]/gi, '').slice(0, 16) : '',
    avatarPendingAt: Number(rec.avatarPendingAt) || 0,
    avatarRejectReason: sanitizeCleanText(rec.avatarRejectReason || '', 160),
    avatarUpdatedAt: Number(rec.avatarUpdatedAt) || 0,
    email: typeof rec.email === 'string' ? normalizeEmail(rec.email) : '',
    emailVerified: !!rec.emailVerified,
    emailResetHash: typeof rec.emailResetHash === 'string' ? rec.emailResetHash.replace(/[^a-f0-9]/gi, '').slice(0, 64) : '',
    emailResetExp: Number(rec.emailResetExp) || 0,
    emailResetTries: Math.max(0, parseInt(rec.emailResetTries || 0, 10) || 0),
    emailResetSentAt: Number(rec.emailResetSentAt) || 0,
    voiceConsent: (rec.voiceConsent === 1 || rec.voiceConsent === -1) ? rec.voiceConsent : 0,
    role: isAdm ? 'admin' : '',
    banned: isAdm ? false : !!rec.banned,
    banReason: isAdm ? '' : sanitizeCleanText(rec.banReason || '', 160),
    banAt: isAdm ? 0 : (Number(rec.banAt) || 0),
    bannedBy: isAdm ? '' : sanitizeCleanText(rec.bannedBy || '', 20),
    ipHashes: Array.isArray(rec.ipHashes)
      ? [...new Set(rec.ipHashes.map((x) => String(x || '').replace(/[^a-f0-9]/gi, '').toLowerCase().slice(0, 24)).filter((x) => x.length >= 12))].slice(-5)
      : [],
    wins: Math.max(0, parseInt(rec.wins || 0, 10) || 0),
    matches: Math.max(0, parseInt(rec.matches || 0, 10) || 0),
    friends: Array.isArray(rec.friends) ? [...new Set(rec.friends.map((x) => String(x).toLowerCase()))].slice(0, MAX_FRIENDS_PER_USER) : [],
    incoming: Array.isArray(rec.incoming) ? rec.incoming.filter((x) => x && x.u).slice(0, MAX_PENDING_PER_USER) : [],
    outgoing: Array.isArray(rec.outgoing) ? rec.outgoing.filter((x) => x && x.u).slice(0, MAX_PENDING_PER_USER) : [],
    tokens: isAdm || !rec.banned ? tokens : []
  };
}

function rebuildTokenIndex() {
  tokenIndex.clear();
  const now = Date.now();
  for (const [lower, acc] of accounts.entries()) {
    if (acc.banned) continue;
    if (!Array.isArray(acc.tokens)) continue;
    acc.tokens = acc.tokens.filter((t) => t && typeof t.h === 'string' && (!t.exp || t.exp > now));
    for (const tk of acc.tokens) {
      tokenIndex.set(tk.h, lower);
    }
  }
}

function serializeBannedIpsObj() {
  const obj = {};
  for (const [h, info] of bannedIps.entries()) {
    if (h && info) obj[h] = info;
  }
  return obj;
}

function hydrateBannedIpsObj(rawObj) {
  if (!rawObj || typeof rawObj !== 'object') return;
  for (const [h, info] of Object.entries(rawObj)) {
    const cleanH = String(h || '').replace(/[^a-f0-9]/gi, '').toLowerCase().slice(0, 24);
    if (cleanH.length < 12 || !info || typeof info !== 'object') continue;
    if (!bannedIps.has(cleanH)) {
      bannedIps.set(cleanH, {
        reason: sanitizeCleanText(info.reason || 'Banned from server', 160),
        targetUser: sanitizeCleanText(info.targetUser || '', 28).toLowerCase(),
        bannedBy: sanitizeCleanText(info.bannedBy || 'system', 20),
        bannedAt: Number(info.bannedAt) || Date.now()
      });
    }
  }
}

function serializeDeletedUsernamesObj() {
  const obj = {};
  for (const [lower, info] of deletedUsernames.entries()) {
    if (lower && info) obj[lower] = info;
  }
  return obj;
}

function hydrateDeletedUsernamesObj(rawObj) {
  if (!rawObj || typeof rawObj !== 'object') return;
  for (const [k, info] of Object.entries(rawObj)) {
    const cleanLower = String(k || '').trim().toLowerCase().slice(0, 24);
    if (cleanLower.length < 3) continue;
    if (!deletedUsernames.has(cleanLower)) {
      const obj = (info && typeof info === 'object') ? info : {};
      deletedUsernames.set(cleanLower, {
        username: sanitizeCleanText(obj.username || cleanLower, 24),
        deletedAt: Number(obj.deletedAt) || Date.now(),
        deletedBy: sanitizeCleanText(obj.deletedBy || 'admin', 24),
        reason: sanitizeCleanText(obj.reason || 'Account deleted', 160)
      });
    }
    if (accounts.has(cleanLower)) {
      accounts.delete(cleanLower);
    }
  }
}

function isUsernameDeleted(rawName) {
  const clean = normalizeUsername(rawName).replace(/^@+/, '').toLowerCase();
  return clean.length > 0 && deletedUsernames.has(clean);
}

function serializeAllForBackup() {
  const list = [];
  for (const acc of accounts.values()) {
    if (!deletedUsernames.has(acc.usernameLower)) list.push(acc);
  }
  return JSON.stringify({
    version: 2,
    updatedAt: new Date().toISOString(),
    count: list.length,
    accounts: list,
    userReports,
    bannedIps: serializeBannedIpsObj(),
    deletedUsernames: serializeDeletedUsernamesObj(),
    bugReports,
    suggestions,
    netStats,
    netAudit,
    logsClearedEpoch
  }, null, 2);
}

function saveLocalFallback() {
  try {
    if (!fs.existsSync(DATA_DIR)) fs.mkdirSync(DATA_DIR, { recursive: true });
    const tmp = LOCAL_BACKUP_FILE + '.tmp';
    fs.writeFileSync(tmp, serializeAllForBackup(), 'utf8');
    fs.renameSync(tmp, LOCAL_BACKUP_FILE);
  } catch (err) {
    console.warn('[AccountStore] Local backup save warning:', err && err.message ? err.message : err);
  }
}

function loadLocalFallback() {
  try {
    if (!fs.existsSync(LOCAL_BACKUP_FILE)) return 0;
    const raw = fs.readFileSync(LOCAL_BACKUP_FILE, 'utf8');
    const parsed = JSON.parse(raw);
    if (parsed && parsed.deletedUsernames) {
      hydrateDeletedUsernamesObj(parsed.deletedUsernames);
    }
    const arr = Array.isArray(parsed) ? parsed : (Array.isArray(parsed && parsed.accounts) ? parsed.accounts : []);
    let loaded = 0;
    for (const item of arr) {
      const clean = sanitizeAccountRecord(item);
      if (clean && !deletedUsernames.has(clean.usernameLower)) {
        accounts.set(clean.usernameLower, clean);
        loaded++;
      }
    }
    if (Array.isArray(parsed && parsed.userReports) && userReports.length === 0) {
      userReports = parsed.userReports.slice(0, MAX_USER_REPORTS);
    }
    if (parsed && parsed.bannedIps) {
      hydrateBannedIpsObj(parsed.bannedIps);
    }
    if (Array.isArray(parsed && parsed.bugReports) && bugReports.length === 0) {
      bugReports = parsed.bugReports.slice(0, MAX_BUG_REPORTS);
    }
    if (Array.isArray(parsed && parsed.suggestions) && suggestions.length === 0) {
      suggestions = parsed.suggestions.slice(0, MAX_SUGGESTIONS).map(sanitizeSuggestionRecord).filter(Boolean);
    }
    if (Array.isArray(parsed && parsed.netAudit) && netAudit.length === 0) {
      netAudit = parsed.netAudit.slice(0, MAX_NET_AUDIT);
    }
    if (parsed && parsed.netStats && typeof parsed.netStats === 'object') {
      for (const k of Object.keys(netStats)) {
        const v = Number(parsed.netStats[k]);
        if (Number.isFinite(v) && v > netStats[k]) netStats[k] = Math.floor(v);
      }
    }
    if (parsed && typeof parsed.logsClearedEpoch === 'string') {
      logsClearedEpoch = parsed.logsClearedEpoch;
    }
    rebuildTokenIndex();
    return loaded;
  } catch (_) {
    return 0;
  }
}





async function flushBackup() {
  saveLocalFallback();
}


async function upsertPgAccount(acc) {
  if (!pgReady || !pgPool || !acc) return;
  try {
    await pgPool.query(
      `INSERT INTO uli_accounts (username_lower, data, updated_at)
       VALUES ($1, $2::jsonb, NOW())
       ON CONFLICT (username_lower)
       DO UPDATE SET data = EXCLUDED.data, updated_at = NOW()`,
      [acc.usernameLower, JSON.stringify(acc)]
    );
    lastPgSyncAt = Date.now();
  } catch (err) {
    console.warn('[AccountStore] Postgres upsert error:', err && err.message ? err.message : err);
  }
}

async function deletePgAccount(usernameLower) {
  if (!pgReady || !pgPool || !usernameLower) return;
  try {
    await pgPool.query('DELETE FROM uli_accounts WHERE username_lower = $1', [String(usernameLower).toLowerCase()]);
    lastPgSyncAt = Date.now();
  } catch (err) {
    console.warn('[AccountStore] Postgres delete account error:', err && err.message ? err.message : err);
  }
}

async function upsertPgKv(k, val) {
  if (!pgReady || !pgPool) return;
  try {
    await pgPool.query(
      `INSERT INTO uli_kv (k, data, updated_at)
       VALUES ($1, $2::jsonb, NOW())
       ON CONFLICT (k)
       DO UPDATE SET data = EXCLUDED.data, updated_at = NOW()`,
      [String(k), JSON.stringify(val)]
    );
  } catch (err) {
    console.warn('[AccountStore] Postgres KV upsert error:', err && err.message ? err.message : err);
  }
}

function persistModReports() {
  upsertPgKv('mod_reports', {
    userReports,
    bannedIps: serializeBannedIpsObj(),
    deletedUsernames: serializeDeletedUsernamesObj(),
    bugReports,
    netStats,
    netAudit,
    logsClearedEpoch
  });
  saveLocalFallback();
}

function persistAccount(acc) {
  if (acc) upsertPgAccount(acc);
  saveLocalFallback();
}

async function init() {
  let pgLoaded = 0;
  if (DATABASE_URL && PgPool) {
    try {
      const isLocal = DATABASE_URL.includes('localhost') || DATABASE_URL.includes('127.0.0.1');
      pgPool = new PgPool({
        connectionString: DATABASE_URL,
        ssl: isLocal ? false : { rejectUnauthorized: false },
        max: 5,
        idleTimeoutMillis: 30000,
        connectionTimeoutMillis: 8000
      });
      await pgPool.query(`
        CREATE TABLE IF NOT EXISTS uli_accounts (
          username_lower TEXT PRIMARY KEY,
          data JSONB NOT NULL,
          updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        )
      `);
      await pgPool.query(`
        CREATE TABLE IF NOT EXISTS uli_kv (
          k TEXT PRIMARY KEY,
          data JSONB NOT NULL,
          updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        )
      `);
      await pgPool.query(`
        CREATE TABLE IF NOT EXISTS uli_avatars (
          avatar_key TEXT PRIMARY KEY,
          hash TEXT NOT NULL,
          mime TEXT NOT NULL,
          bytes BYTEA NOT NULL,
          updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        )
      `);
      const kvRes = await pgPool.query("SELECT data FROM uli_kv WHERE k = 'mod_reports' LIMIT 1");
      if (kvRes.rows.length > 0 && kvRes.rows[0].data) {
        const d = kvRes.rows[0].data;
        if (Array.isArray(d.userReports)) userReports = d.userReports.slice(0, MAX_USER_REPORTS);
        if (d.bannedIps) hydrateBannedIpsObj(d.bannedIps);
        if (d.deletedUsernames) hydrateDeletedUsernamesObj(d.deletedUsernames);
        if (Array.isArray(d.bugReports)) bugReports = d.bugReports.slice(0, MAX_BUG_REPORTS);
        if (Array.isArray(d.netAudit)) netAudit = d.netAudit.slice(0, MAX_NET_AUDIT);
        if (typeof d.logsClearedEpoch === 'string') logsClearedEpoch = d.logsClearedEpoch;
        if (d.netStats && typeof d.netStats === 'object') {
          for (const k of Object.keys(netStats)) {
            const v = Number(d.netStats[k]);
            if (Number.isFinite(v) && v >= 0) netStats[k] = Math.floor(v);
          }
        }
      }
      const res = await pgPool.query('SELECT data FROM uli_accounts');
      for (const row of res.rows) {
        const clean = sanitizeAccountRecord(row.data);
        if (clean && !deletedUsernames.has(clean.usernameLower)) {
          accounts.set(clean.usernameLower, clean);
          pgLoaded++;
        }
      }
      pgReady = true;
      lastPgSyncAt = Date.now();
      rebuildTokenIndex();
      console.log(`[AccountStore] Postgres connected (${pgLoaded} accounts loaded)`);
    } catch (err) {
      pgReady = false;
      console.warn('[AccountStore] Postgres init failed, falling back to local storage:', err && err.message ? err.message : err);
    }
  }
  // Hydrate local disk fallback if still empty
  if (accounts.size === 0) {
    const localLoaded = loadLocalFallback();
    if (localLoaded > 0) {
      console.log(`[AccountStore] Loaded ${localLoaded} accounts from local fallback`);
    }
  }

  // One-time cleanup of archived pre-audit bugReports, netAudit, and netStats (preserves all accounts, friends, avatars & bans)
  if (logsClearedEpoch !== CLEAR_LOGS_EPOCH) {
    logsClearedEpoch = CLEAR_LOGS_EPOCH;
    bugReports = [];
    netAudit = [];
    for (const k of Object.keys(netStats)) netStats[k] = 0;
    persistModReports();
    console.log(`[AccountStore] Cleared historical bugReports/netAudit/netStats for epoch ${CLEAR_LOGS_EPOCH}`);
  }

  // Mirror current state locally so disk stays warm
  if (accounts.size > 0) saveLocalFallback();
}

function issueToken(acc) {
  const token = crypto.randomBytes(32).toString('hex');
  const h = sha256Hex(token);
  const now = Date.now();
  acc.tokens = (acc.tokens || []).filter((t) => t && (!t.exp || t.exp > now));
  while (acc.tokens.length >= MAX_TOKENS_PER_USER) {
    const dropped = acc.tokens.shift();
    if (dropped && dropped.h) tokenIndex.delete(dropped.h);
  }
  acc.tokens.push({ h, exp: now + TOKEN_TTL_MS });
  acc.lastSeenAt = now;
  tokenIndex.set(h, acc.usernameLower);
  return token;
}

function publicProfile(acc) {
  if (!acc) return null;
  return {
    username: acc.username,
    skin: acc.skin || '',
    bio: acc.bio || '',
    avatarHash: acc.avatarHash || '',
    profileHue: (Number.isFinite(Number(acc.profileHue)) ? Math.max(0, Math.min(360, Math.round(Number(acc.profileHue)))) : 0),
    voiceConsent: (acc.voiceConsent === 1 || acc.voiceConsent === -1) ? acc.voiceConsent : 0,
    createdAt: acc.createdAt || 0,
    wins: acc.wins || 0,
    matches: acc.matches || 0,
    friendsCount: Array.isArray(acc.friends) ? acc.friends.length : 0,
    incomingCount: Array.isArray(acc.incoming) ? acc.incoming.length : 0
  };
}

function normalizeEmail(raw) {
  const s = String(raw || '').trim().toLowerCase().slice(0, 120);
  if (!s) return '';
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(s)) return '';
  return s;
}

function maskEmail(email) {
  const e = normalizeEmail(email);
  if (!e) return '';
  const parts = e.split('@');
  if (parts.length !== 2) return '';
  const local = parts[0];
  const dom = parts[1];
  const dotIdx = dom.lastIndexOf('.');
  const dName = dotIdx > 0 ? dom.slice(0, dotIdx) : dom;
  const dTld = dotIdx > 0 ? dom.slice(dotIdx) : '';
  const lMask = local.length <= 2 ? (local.slice(0, 1) + '*') : (local.slice(0, 2) + '***');
  const dMask = dName.length <= 2 ? (dName.slice(0, 1) + '*') : (dName.slice(0, 1) + '***');
  return lMask + '@' + dMask + dTld;
}

function hashResetCode(usernameLower, code) {
  return crypto.createHash('sha256').update(String(usernameLower) + '|uli_reset|' + String(code)).digest('hex');
}

function setRecoveryEmail(usernameLower, rawEmail, currentPassword) {
  const acc = getAccount(usernameLower);
  if (!acc) return { ok: false, error: 'Account not found.' };
  if (acc.banned) return { ok: false, error: 'Account is banned.' };
  if (typeof currentPassword !== 'string' || !verifyPassword(currentPassword, acc.passHash)) {
    return { ok: false, error: 'Current password is incorrect.' };
  }
  const cleanRaw = String(rawEmail || '').trim();
  if (!cleanRaw) {
    acc.email = '';
    acc.emailVerified = false;
    acc.emailResetHash = '';
    acc.emailResetExp = 0;
    acc.emailResetTries = 0;
    persistAccount(acc);
    return { ok: true, profile: selfProfile(acc), email: '' };
  }
  const norm = normalizeEmail(cleanRaw);
  if (!norm) return { ok: false, error: 'Please enter a valid email address.' };
  acc.email = norm;
  acc.emailVerified = false;
  acc.emailResetHash = '';
  acc.emailResetExp = 0;
  acc.emailResetTries = 0;
  persistAccount(acc);
  if (githubSyncTimer) { clearTimeout(githubSyncTimer); githubSyncTimer = null; }
  return { ok: true, profile: selfProfile(acc), email: norm };
}

function findAccountByIdentifier(rawIdentifier) {
  const s = String(rawIdentifier || '').trim().toLowerCase().replace(/^@+/, '');
  if (!s) return null;
  if (s.includes('@')) {
    for (const acc of accounts.values()) {
      if (acc && acc.email && acc.email.toLowerCase() === s) return acc;
    }
    return null;
  }
  return getAccount(s);
}

function createPasswordResetCode(rawIdentifier) {
  const acc = findAccountByIdentifier(rawIdentifier);
  if (!acc) return { ok: false, error: 'Account not found.' };
  if (acc.banned) return { ok: false, error: 'Account is banned.' };
  if (!acc.email) return { ok: false, error: 'No recovery email is linked to this account.' };
  const now = Date.now();
  if (acc.emailResetSentAt && (now - acc.emailResetSentAt) < 60000) {
    const waitS = Math.ceil((60000 - (now - acc.emailResetSentAt)) / 1000);
    return { ok: false, error: `Please wait ${waitS}s before requesting another code.` };
  }
  const code = String(crypto.randomInt(100000, 1000000));
  acc.emailResetHash = hashResetCode(acc.usernameLower, code);
  acc.emailResetExp = now + 10 * 60 * 1000;
  acc.emailResetTries = 0;
  acc.emailResetSentAt = now;
  persistAccount(acc);
  return { ok: true, username: acc.username, usernameLower: acc.usernameLower, email: acc.email, emailMasked: maskEmail(acc.email), code };
}

function confirmPasswordReset(rawIdentifier, rawCode, newPassword) {
  const acc = findAccountByIdentifier(rawIdentifier);
  if (!acc) return { ok: false, error: 'Account not found.' };
  if (acc.banned) return { ok: false, error: 'Account is banned.' };
  const code = String(rawCode || '').replace(/\D+/g, '').slice(0, 6);
  if (code.length !== 6) return { ok: false, error: 'Enter the 6-digit recovery code.' };
  const now = Date.now();
  if (!acc.emailResetHash || !acc.emailResetExp || now > acc.emailResetExp) {
    return { ok: false, error: 'Recovery code expired. Request a new one.' };
  }
  if (acc.emailResetTries >= 5) {
    acc.emailResetHash = '';
    acc.emailResetExp = 0;
    persistAccount(acc);
    return { ok: false, error: 'Too many wrong attempts. Request a new code.' };
  }
  const expected = Buffer.from(acc.emailResetHash, 'hex');
  const got = Buffer.from(hashResetCode(acc.usernameLower, code), 'hex');
  if (expected.length !== got.length || !crypto.timingSafeEqual(expected, got)) {
    acc.emailResetTries = (acc.emailResetTries || 0) + 1;
    persistAccount(acc);
    return { ok: false, error: 'Invalid recovery code.' };
  }
  const vp = validatePassword(newPassword);
  if (!vp.ok) return vp;

  acc.passHash = hashPassword(vp.password);
  acc.emailVerified = true;
  acc.emailResetHash = '';
  acc.emailResetExp = 0;
  acc.emailResetTries = 0;
  if (Array.isArray(acc.tokens)) {
    for (const tk of acc.tokens) {
      if (tk && tk.h) tokenIndex.delete(tk.h);
    }
  }
  acc.tokens = [];
  const newToken = issueToken(acc);
  persistAccount(acc);
  if (githubSyncTimer) { clearTimeout(githubSyncTimer); githubSyncTimer = null; }
  return { ok: true, token: newToken, account: acc, profile: selfProfile(acc) };
}

function selfProfile(acc) {
  if (!acc) return null;
  const em = acc.email ? normalizeEmail(acc.email) : '';
  return Object.assign(publicProfile(acc), {
    avatarPendingHash: acc.avatarPendingHash || '',
    avatarRejectReason: acc.avatarRejectReason || '',
    hasEmail: em.length > 0,
    emailMasked: em ? maskEmail(em) : ''
  });
}

function register(rawUsername, rawPassword, initialSkin = '') {
  const vu = validateUsername(rawUsername);
  if (!vu.ok) return vu;
  const vp = validatePassword(rawPassword);
  if (!vp.ok) return vp;

  if (deletedUsernames.has(vu.lower)) {
    return { ok: false, error: 'This username is permanently unavailable.' };
  }
  if (accounts.has(vu.lower)) {
    return { ok: false, error: 'That username is already taken.' };
  }

  const now = Date.now();
  const acc = sanitizeAccountRecord({
    username: vu.username,
    usernameLower: vu.lower,
    passHash: hashPassword(vp.password),
    createdAt: now,
    lastSeenAt: now,
    skin: typeof initialSkin === 'string' ? initialSkin.slice(0, 64) : '',
    voiceConsent: 0,
    wins: 0,
    matches: 0,
    friends: [],
    incoming: [],
    outgoing: [],
    tokens: []
  });
  const token = issueToken(acc);
  accounts.set(acc.usernameLower, acc);
  persistAccount(acc);
  // New accounts are pushed right away (short delay) so a Render sleep can't lose them
  if (githubSyncTimer) { clearTimeout(githubSyncTimer); githubSyncTimer = null; }
  return { ok: true, token, account: acc, profile: selfProfile(acc) };
}

function login(rawUsername, rawPassword) {
  const name = normalizeUsername(rawUsername);
  if (!name || typeof rawPassword !== 'string') {
    return { ok: false, error: 'Enter your username and password.' };
  }
  const acc = accounts.get(name.toLowerCase());
  if (!acc || !verifyPassword(rawPassword, acc.passHash)) {
    return { ok: false, error: 'Invalid username or password.' };
  }
  if (acc.banned) {
    return {
      ok: false,
      banned: true,
      error: acc.banReason ? `Account banned: ${acc.banReason}` : 'This account has been banned.'
    };
  }
  const token = issueToken(acc);
  persistAccount(acc);
  return { ok: true, token, account: acc, profile: selfProfile(acc) };
}

function verifyTokenDetailed(rawToken) {
  if (typeof rawToken !== 'string' || rawToken.length < 24) return { ok: false, acc: null, banned: false, reason: '' };
  const h = sha256Hex(rawToken.trim());
  const lower = tokenIndex.get(h);
  if (!lower) return { ok: false, acc: null, banned: false, reason: '' };
  const acc = accounts.get(lower);
  if (!acc) {
    tokenIndex.delete(h);
    return { ok: false, acc: null, banned: false, reason: '' };
  }
  if (acc.banned) {
    return { ok: false, acc: null, banned: true, reason: acc.banReason || '' };
  }
  const now = Date.now();
  const found = (acc.tokens || []).find((t) => t && t.h === h && (!t.exp || t.exp > now));
  if (!found) {
    tokenIndex.delete(h);
    return { ok: false, acc: null, banned: false, reason: '' };
  }
  acc.lastSeenAt = now;
  return { ok: true, acc, banned: false, reason: '' };
}

function verifyToken(rawToken) {
  const res = verifyTokenDetailed(rawToken);
  return res.ok ? res.acc : null;
}

function logoutToken(rawToken) {
  if (typeof rawToken !== 'string' || rawToken.length < 24) return;
  const h = sha256Hex(rawToken.trim());
  const lower = tokenIndex.get(h);
  tokenIndex.delete(h);
  if (!lower) return;
  const acc = accounts.get(lower);
  if (!acc) return;
  acc.tokens = (acc.tokens || []).filter((t) => t && t.h !== h);
  persistAccount(acc);
}

function getAccount(usernameOrLower) {
  if (!usernameOrLower) return null;
  return accounts.get(String(usernameOrLower).trim().toLowerCase()) || null;
}

function updateSkin(usernameLower, skin) {
  const acc = getAccount(usernameLower);
  if (!acc) return;
  const clean = typeof skin === 'string' ? skin.trim().slice(0, 64) : '';
  if (acc.skin === clean) return;
  acc.skin = clean;
  acc.lastSeenAt = Date.now();
  persistAccount(acc);
}

function updateVoiceConsent(usernameLower, accepted) {
  const acc = getAccount(usernameLower);
  if (!acc) return;
  const val = accepted ? 1 : -1;
  if (acc.voiceConsent === val) return;
  acc.voiceConsent = val;
  acc.lastSeenAt = Date.now();
  persistAccount(acc);
}

function recordMatchResult(usernameLower, didWin) {
  const acc = getAccount(usernameLower);
  if (!acc) return;
  acc.matches = (acc.matches || 0) + 1;
  if (didWin) acc.wins = (acc.wins || 0) + 1;
  acc.lastSeenAt = Date.now();
  persistAccount(acc);
}

function addFriend(fromLower, rawTarget) {
  const me = getAccount(fromLower);
  if (!me) return { ok: false, error: 'Sign in first to add friends.' };
  const targetName = normalizeUsername(rawTarget);
  if (!targetName) return { ok: false, error: 'Enter a username to add.' };
  const target = getAccount(targetName);
  if (!target) return { ok: false, error: `User "${targetName}" not found.` };
  if (target.usernameLower === me.usernameLower) {
    return { ok: false, error: 'You cannot add yourself.' };
  }
  if (me.friends.includes(target.usernameLower)) {
    return { ok: false, error: `${target.username} is already your friend.` };
  }
  if (me.friends.length >= MAX_FRIENDS_PER_USER) {
    return { ok: false, error: 'Friend list limit reached.' };
  }

  // Mutual request -> accept immediately!
  const hadIncoming = me.incoming.some((r) => r.u === target.usernameLower);
  if (hadIncoming) {
    return acceptFriend(me.usernameLower, target.usernameLower);
  }

  if (me.outgoing.some((r) => r.u === target.usernameLower)) {
    return { ok: false, error: `Friend request already sent to ${target.username}.` };
  }
  if (target.incoming.length >= MAX_PENDING_PER_USER) {
    return { ok: false, error: `${target.username} has too many pending requests.` };
  }

  const now = Date.now();
  me.outgoing.push({ u: target.usernameLower, at: now });
  target.incoming.push({ u: me.usernameLower, at: now });
  persistAccount(me);
  persistAccount(target);
  return { ok: true, accepted: false, target };
}

function acceptFriend(meLower, rawTarget) {
  const me = getAccount(meLower);
  const target = getAccount(rawTarget);
  if (!me || !target) return { ok: false, error: 'User not found.' };

  const hasReq = me.incoming.some((r) => r.u === target.usernameLower);
  if (!hasReq) return { ok: false, error: 'No pending request from that user.' };

  me.incoming = me.incoming.filter((r) => r.u !== target.usernameLower);
  me.outgoing = me.outgoing.filter((r) => r.u !== target.usernameLower);
  target.incoming = target.incoming.filter((r) => r.u !== me.usernameLower);
  target.outgoing = target.outgoing.filter((r) => r.u !== me.usernameLower);

  if (!me.friends.includes(target.usernameLower)) me.friends.push(target.usernameLower);
  if (!target.friends.includes(me.usernameLower)) target.friends.push(me.usernameLower);

  persistAccount(me);
  persistAccount(target);
  return { ok: true, accepted: true, target };
}

function declineFriend(meLower, rawTarget) {
  const me = getAccount(meLower);
  const target = getAccount(rawTarget);
  if (!me) return { ok: false, error: 'Not signed in.' };
  const tLower = String(rawTarget || '').trim().toLowerCase();
  me.incoming = me.incoming.filter((r) => r.u !== tLower);
  me.outgoing = me.outgoing.filter((r) => r.u !== tLower);
  persistAccount(me);
  if (target) {
    target.incoming = target.incoming.filter((r) => r.u !== me.usernameLower);
    target.outgoing = target.outgoing.filter((r) => r.u !== me.usernameLower);
    persistAccount(target);
  }
  return { ok: true, target };
}

function removeFriend(meLower, rawTarget) {
  const me = getAccount(meLower);
  if (!me) return { ok: false, error: 'Not signed in.' };
  const tLower = String(rawTarget || '').trim().toLowerCase();
  me.friends = me.friends.filter((u) => u !== tLower);
  persistAccount(me);
  const target = getAccount(tLower);
  if (target) {
    target.friends = target.friends.filter((u) => u !== me.usernameLower);
    persistAccount(target);
  }
  return { ok: true, target };
}

function changePassword(usernameLower, currentPassword, newPassword) {
  const acc = getAccount(usernameLower);
  if (!acc) return { ok: false, error: 'Account not found.' };
  if (acc.banned) return { ok: false, error: 'Account is banned.' };
  if (typeof currentPassword !== 'string' || !verifyPassword(currentPassword, acc.passHash)) {
    return { ok: false, error: 'Current password is incorrect.' };
  }
  const vp = validatePassword(newPassword);
  if (!vp.ok) return vp;

  acc.passHash = hashPassword(vp.password);
  if (Array.isArray(acc.tokens)) {
    for (const tk of acc.tokens) {
      if (tk && tk.h) tokenIndex.delete(tk.h);
    }
  }
  acc.tokens = [];
  const newToken = issueToken(acc);
  persistAccount(acc);
  if (githubSyncTimer) { clearTimeout(githubSyncTimer); githubSyncTimer = null; }
  return { ok: true, token: newToken, account: acc, profile: selfProfile(acc) };
}

function touchLastSeen(usernameLower) {
  const acc = getAccount(usernameLower);
  if (!acc) return;
  acc.lastSeenAt = Date.now();
  persistAccount(acc);
}

function updateBio(usernameLower, rawBio) {
  const acc = getAccount(usernameLower);
  if (!acc) return { ok: false, error: 'Account not found.' };
  const clean = sanitizeCleanText(typeof rawBio === 'string' ? rawBio : '', 200);
  acc.bio = clean;
  acc.lastSeenAt = Date.now();
  persistAccount(acc);
  return { ok: true, profile: selfProfile(acc) };
}

function updateProfileHue(usernameLower, rawHue) {
  const acc = getAccount(usernameLower);
  if (!acc) return { ok: false, error: 'Account not found.' };
  const n = Number(rawHue);
  if (!Number.isFinite(n)) return { ok: false, error: 'Invalid hue value.' };
  acc.profileHue = Math.max(0, Math.min(360, Math.round(n)));
  acc.lastSeenAt = Date.now();
  persistAccount(acc);
  return { ok: true, profileHue: acc.profileHue, profile: selfProfile(acc) };
}









function addUserReport(rep) {
  if (!rep) return null;
  const item = {
    id: rep.id || ('ur_' + crypto.randomBytes(4).toString('hex')),
    ts: rep.ts || new Date().toISOString(),
    reporter: sanitizeCleanText(rep.reporter || 'Guest', 28),
    reporterLower: sanitizeCleanText(rep.reporterLower || '', 20).toLowerCase(),
    target: sanitizeCleanText(rep.target || '', 28),
    targetLower: sanitizeCleanText(rep.targetLower || '', 20).toLowerCase(),
    targetSkin: sanitizeCleanText(rep.targetSkin || '', 64),
    skinEvidenceHash: String(rep.skinEvidenceHash || '').replace(/[^a-f0-9]/gi, '').toLowerCase().slice(0, 16),
    targetIpHash: String(rep.targetIpHash || '').replace(/[^a-f0-9]/gi, '').toLowerCase().slice(0, 24),
    reason: sanitizeCleanText(rep.reason || '', 400),
    roomId: sanitizeCleanText(rep.roomId || '', 16),
    roomName: sanitizeCleanText(rep.roomName || '', 40),
    status: 'open'
  };
  userReports.unshift(item);
  while (userReports.length > MAX_USER_REPORTS) {
    const dropped = userReports.pop();
  }
  persistModReports();
  return item;
}




function addBugReport(rep) {
  if (!rep) return null;
  const item = {
    id: rep.id || ('br_' + crypto.randomBytes(4).toString('hex')),
    ts: rep.ts || new Date().toISOString(),
    reporter: sanitizeCleanText(rep.reporter || 'Anonymous', 28),
    version: sanitizeCleanText(rep.version || 'unknown', 40),
    platform: sanitizeCleanText(rep.platform || 'unknown', 64),
    kind: sanitizeCleanText(rep.kind || 'bug', 24),
    comment: sanitizeCleanText(rep.comment || '', 500),
    crashLog: String(rep.crashLog || '').slice(0, 6000)
  };
  bugReports.unshift(item);
  if (bugReports.length > MAX_BUG_REPORTS) bugReports.length = MAX_BUG_REPORTS;
  persistModReports();
  return item;
}









function searchAccounts(query = '', limit = 40) {
  const q = String(query || '').trim().toLowerCase().replace(/^@+/, '');
  const list = [];
  for (const acc of accounts.values()) {
    if (q && !acc.usernameLower.includes(q)) continue;
    list.push({
      username: acc.username,
      usernameLower: acc.usernameLower,
      bio: acc.bio || '',
      wins: acc.wins || 0,
      matches: acc.matches || 0,
      banned: !!acc.banned,
      banReason: acc.banReason || '',
      createdAt: acc.createdAt || 0,
      lastSeenAt: acc.lastSeenAt || 0
    });
  }
  list.sort((a, b) => (b.banned ? 1 : 0) - (a.banned ? 1 : 0) || (b.lastSeenAt - a.lastSeenAt));
  return list.slice(0, Math.max(1, limit));
}

function getStatusInfo() {
  return {
    accountsCount: accounts.size,
    dbPrimary: pgReady ? 'postgres' : (DATABASE_URL ? 'postgres_fallback' : 'memory'),
    lastPgSyncAt,
    lastGithubSyncAt,
    githubLoadOk,
    lastGithubError
  };
}


// =========================================================================
// Profile Avatars (128x128 <= 16 KB JPEG/PNG) + Manual Approval Queue
// =========================================================================

function validateImageBytesGeneric(buf, maxBytes, minDim, maxDim) {
  if (!Buffer.isBuffer(buf) || buf.length < 64) {
    return { ok: false, error: 'Image is empty or invalid.' };
  }
  if (buf.length > maxBytes) {
    return { ok: false, error: `Image exceeds ${Math.floor(maxBytes / 1024)} KB limit.` };
  }
  // PNG: 89 50 4E 47 0D 0A 1A 0A + IHDR
  if (
    buf.length >= 24 &&
    buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4E && buf[3] === 0x47 &&
    buf[4] === 0x0D && buf[5] === 0x0A && buf[6] === 0x1A && buf[7] === 0x0A &&
    buf.toString('ascii', 12, 16) === 'IHDR'
  ) {
    const w = buf.readUInt32BE(16);
    const h = buf.readUInt32BE(20);
    if (w < minDim || h < minDim || w > maxDim || h > maxDim) {
      return { ok: false, error: `Image dimensions must be between ${minDim}x${minDim} and ${maxDim}x${maxDim}.` };
    }
    return { ok: true, mime: 'image/png', ext: 'png', width: w, height: h };
  }
  // JPEG: FF D8 FF ... SOF0/SOF1/SOF2
  if (buf[0] === 0xFF && buf[1] === 0xD8 && buf[2] === 0xFF) {
    let off = 2;
    while (off + 4 < buf.length) {
      if (buf[off] !== 0xFF) break;
      while (off < buf.length && buf[off] === 0xFF) off++;
      if (off >= buf.length) break;
      const marker = buf[off++];
      if (marker === 0xD9 || marker === 0xDA) break;
      if (marker === 0x01 || (marker >= 0xD0 && marker <= 0xD7)) continue;
      if (off + 2 > buf.length) break;
      const segLen = buf.readUInt16BE(off);
      if (segLen < 2 || off + segLen > buf.length) break;
      if (marker === 0xC0 || marker === 0xC1 || marker === 0xC2 || marker === 0xC3) {
        if (segLen >= 7 && off + 7 <= buf.length) {
          const h = buf.readUInt16BE(off + 3);
          const w = buf.readUInt16BE(off + 5);
          if (w < minDim || h < minDim || w > maxDim || h > maxDim) {
            return { ok: false, error: `Image dimensions must be between ${minDim}x${minDim} and ${maxDim}x${maxDim}.` };
          }
          return { ok: true, mime: 'image/jpeg', ext: 'jpg', width: w, height: h };
        }
      }
      off += segLen;
    }
    return { ok: false, error: 'Malformed JPEG header.' };
  }
  return { ok: false, error: 'Only JPEG and PNG images are allowed.' };
}

function validateAvatarImageBytes(buf) {
  return validateImageBytesGeneric(buf, MAX_AVATAR_BYTES, MIN_AVATAR_DIM, MAX_AVATAR_DIM);
}

function evidenceLocalPaths(hash) {
  const safe = String(hash || '').replace(/[^a-f0-9]/gi, '').toLowerCase().slice(0, 16);
  return {
    bin: path.join(EVIDENCE_DIR, 'ev_' + safe + '.bin'),
    meta: path.join(EVIDENCE_DIR, 'ev_' + safe + '.json')
  };
}




function avatarCacheKey(scope, lower) {
  return `${scope === 'pend' ? 'pend' : 'pub'}:${String(lower || '').toLowerCase()}`;
}

function setAvatarMemCache(key, entry) {
  if (avatarMemCache.has(key)) avatarMemCache.delete(key);
  avatarMemCache.set(key, entry);
  while (avatarMemCache.size > MAX_AVATAR_MEM_CACHE) {
    const oldest = avatarMemCache.keys().next().value;
    if (oldest === undefined) break;
    avatarMemCache.delete(oldest);
  }
}

function avatarLocalPaths(scope, lower) {
  const safe = String(lower || '').toLowerCase().replace(/[^a-z0-9_.-]/g, '_');
  const pref = scope === 'pend' ? 'pend_' : 'pub_';
  return {
    bin: path.join(AVATARS_DIR, pref + safe + '.bin'),
    meta: path.join(AVATARS_DIR, pref + safe + '.json')
  };
}





function saveAvatarBlob(scope, lower, hash, mime, buf) {
  const key = avatarCacheKey(scope, lower);
  const entry = { bytes: Buffer.from(buf), mime, hash };
  setAvatarMemCache(key, entry);
  try {
    if (!fs.existsSync(AVATARS_DIR)) fs.mkdirSync(AVATARS_DIR, { recursive: true });
    const lp = avatarLocalPaths(scope, lower);
    fs.writeFileSync(lp.bin, entry.bytes);
    fs.writeFileSync(lp.meta, JSON.stringify({ hash, mime }), 'utf8');
  } catch (_) {}
  if (pgReady && pgPool) {
    pgPool.query(
      `INSERT INTO uli_avatars (avatar_key, hash, mime, bytes, updated_at)
       VALUES ($1, $2, $3, $4, NOW())
       ON CONFLICT (avatar_key)
       DO UPDATE SET hash = EXCLUDED.hash, mime = EXCLUDED.mime, bytes = EXCLUDED.bytes, updated_at = NOW()`,
      [key, hash, mime, entry.bytes]
    ).catch((err) => {
      console.warn('[AccountStore] Postgres avatar upsert warning:', err && err.message ? err.message : err);
    });
  }
}

function deleteAvatarBlob(scope, lower) {
  const key = avatarCacheKey(scope, lower);
  avatarMemCache.delete(key);
  try {
    const lp = avatarLocalPaths(scope, lower);
    if (fs.existsSync(lp.bin)) fs.unlinkSync(lp.bin);
    if (fs.existsSync(lp.meta)) fs.unlinkSync(lp.meta);
  } catch (_) {}
  if (pgReady && pgPool) {
    pgPool.query('DELETE FROM uli_avatars WHERE avatar_key = $1', [key]).catch(() => {});
  }
}

async function loadAvatarBlob(scope, lower) {
  const cleanLower = String(lower || '').trim().toLowerCase();
  if (!cleanLower) return null;
  const key = avatarCacheKey(scope, cleanLower);
  if (avatarMemCache.has(key)) return avatarMemCache.get(key);
  try {
    const lp = avatarLocalPaths(scope, cleanLower);
    if (fs.existsSync(lp.bin)) {
      const bytes = fs.readFileSync(lp.bin);
      let mime = 'image/jpeg';
      let hash = sha256Hex(bytes).slice(0, 12);
      if (fs.existsSync(lp.meta)) {
        try {
          const m = JSON.parse(fs.readFileSync(lp.meta, 'utf8'));
          if (m && m.mime) mime = String(m.mime);
          if (m && m.hash) hash = String(m.hash);
        } catch (_) {}
      }
      const entry = { bytes, mime, hash };
      setAvatarMemCache(key, entry);
      return entry;
    }
  } catch (_) {}
  if (pgReady && pgPool) {
    try {
      const res = await pgPool.query('SELECT hash, mime, bytes FROM uli_avatars WHERE avatar_key = $1 LIMIT 1', [key]);
      if (res.rows.length > 0 && res.rows[0].bytes) {
        const bytes = Buffer.from(res.rows[0].bytes);
        const entry = { bytes, mime: res.rows[0].mime || 'image/jpeg', hash: res.rows[0].hash || sha256Hex(bytes).slice(0, 12) };
        setAvatarMemCache(key, entry);
        try {
          if (!fs.existsSync(AVATARS_DIR)) fs.mkdirSync(AVATARS_DIR, { recursive: true });
          const lp = avatarLocalPaths(scope, cleanLower);
          fs.writeFileSync(lp.bin, entry.bytes);
          fs.writeFileSync(lp.meta, JSON.stringify({ hash: entry.hash, mime: entry.mime }), 'utf8');
        } catch (_) {}
        return entry;
      }
    } catch (_) {}
  }
  return null;
}

function submitAvatar(usernameLower, buf, autoApprove = true) {
  const acc = getAccount(usernameLower);
  if (!acc) return { ok: false, error: 'Account not found.' };
  const check = validateAvatarImageBytes(buf);
  if (!check.ok) return check;
  const now = Date.now();
  if (!autoApprove && acc.avatarUpdatedAt && (now - acc.avatarUpdatedAt) < 15000) {
    return { ok: false, error: 'Please wait a few seconds before uploading another photo.' };
  }
  const hash = sha256Hex(buf).slice(0, 12);
  if (autoApprove) {
    saveAvatarBlob('pub', acc.usernameLower, hash, check.mime, buf);
    deleteAvatarBlob('pend', acc.usernameLower);
    acc.avatarHash = hash;
    acc.avatarPendingHash = '';
    acc.avatarPendingAt = 0;
    acc.avatarRejectReason = '';
    acc.avatarUpdatedAt = now;
    persistAccount(acc);
    return { ok: true, status: 'approved', hash, account: acc, profile: selfProfile(acc) };
  }
  saveAvatarBlob('pend', acc.usernameLower, hash, check.mime, buf);
  acc.avatarPendingHash = hash;
  acc.avatarPendingAt = now;
  acc.avatarRejectReason = '';
  acc.avatarUpdatedAt = now;
  persistAccount(acc);
  return { ok: true, status: 'pending', hash, account: acc, profile: selfProfile(acc) };
}



function removeAvatar(usernameLower, wipeApprovedOnly = false) {
  const acc = getAccount(usernameLower);
  if (!acc) return { ok: false, error: 'Account not found.' };
  deleteAvatarBlob('pub', acc.usernameLower);
  acc.avatarHash = '';
  if (!wipeApprovedOnly) {
    deleteAvatarBlob('pend', acc.usernameLower);
    acc.avatarPendingHash = '';
    acc.avatarPendingAt = 0;
    acc.avatarRejectReason = '';
  }
  persistAccount(acc);
  return { ok: true, account: acc, profile: selfProfile(acc) };
}


function sanitizeSuggestionRecord(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const id = sanitizeCleanText(raw.id || '', 40).replace(/[^a-zA-Z0-9_-]/g, '');
  const title = sanitizeCleanText(raw.title || '', 80);
  const question = sanitizeCleanText(raw.question || '', 220);
  if (!id || !title) return null;
  const status = raw.status === 'closed' ? 'closed' : 'active';
  const createdAt = Number(raw.createdAt) || Date.now();
  const createdBy = sanitizeCleanText(raw.createdBy || 'admin', 32);
  const answeredDevices = Array.isArray(raw.answeredDevices)
    ? raw.answeredDevices.map((d) => sanitizeCleanText(d, 64)).filter(Boolean).slice(0, MAX_SUGGESTION_REPLIES * 2)
    : [];
  const responses = Array.isArray(raw.responses)
    ? raw.responses.slice(0, MAX_SUGGESTION_REPLIES).map((r) => {
        if (!r || typeof r !== 'object') return null;
        const text = sanitizeCleanText(r.text || '', 260);
        if (!text) return null;
        return {
          id: sanitizeCleanText(r.id || ('sr_' + crypto.randomBytes(4).toString('hex')), 32),
          deviceId: sanitizeCleanText(r.deviceId || '', 64),
          author: sanitizeCleanText(r.author || 'Guest', 32),
          platform: sanitizeCleanText(r.platform || 'Unknown', 20),
          text,
          ts: Number(r.ts) || Date.now()
        };
      }).filter(Boolean)
    : [];
  return { id, title, question: question || title, status, createdAt, createdBy, answeredDevices, responses };
}


function getSuggestions(limit = 50) {
  return suggestions.slice(0, Math.max(1, limit));
}

function getActiveSuggestions(deviceId = '') {
  const dev = sanitizeCleanText(deviceId || '', 64);
  const out = [];
  for (const s of suggestions) {
    if (!s || s.status !== 'active') continue;
    if (dev && Array.isArray(s.answeredDevices) && s.answeredDevices.includes(dev)) continue;
    out.push({
      id: s.id,
      title: s.title,
      question: s.question,
      createdAt: s.createdAt
    });
  }
  return out;
}

function getSuggestionById(id) {
  if (!id) return null;
  for (const s of suggestions) {
    if (s && s.id === id) return s;
  }
  return null;
}

function submitSuggestionReply(suggestionId, deviceIdRaw, authorRaw, platformRaw, textRaw) {
  const s = getSuggestionById(suggestionId);
  if (!s) return { ok: false, error: 'Suggestion not found.' };
  if (s.status !== 'active') return { ok: false, error: 'This suggestion is closed.' };
  const dev = sanitizeCleanText(deviceIdRaw || '', 64).replace(/[^a-zA-Z0-9_-]/g, '');
  if (dev.length < 6) return { ok: false, error: 'Invalid device ID.' };
  const text = sanitizeCleanText(textRaw || '', 240);
  if (text.length < 1) return { ok: false, error: 'Response cannot be empty.' };
  if (!Array.isArray(s.answeredDevices)) s.answeredDevices = [];
  if (s.answeredDevices.includes(dev)) {
    return { ok: true, alreadyAnswered: true, suggestionId: s.id };
  }
  s.answeredDevices.push(dev);
  if (!Array.isArray(s.responses)) s.responses = [];
  s.responses.unshift({
    id: 'sr_' + crypto.randomBytes(4).toString('hex'),
    deviceId: dev,
    author: sanitizeCleanText(authorRaw || 'Guest', 32),
    platform: sanitizeCleanText(platformRaw || 'Unknown', 20),
    text,
    ts: Date.now()
  });
  if (s.responses.length > MAX_SUGGESTION_REPLIES) s.responses.length = MAX_SUGGESTION_REPLIES;
  scheduleBackup();
  return { ok: true, alreadyAnswered: false, suggestionId: s.id };
}



module.exports = {
  init,
  register,
  login,
  changePassword,
  setRecoveryEmail,
  createPasswordResetCode,
  confirmPasswordReset,
  verifyToken,
  verifyTokenDetailed,
  logoutToken,
  getAccount,
  publicProfile,
  selfProfile,
  touchLastSeen,
  updateSkin,
  updateVoiceConsent,
  updateBio,
  updateProfileHue,
  submitAvatar,
  validateAvatarImageBytes,
  removeAvatar,
  loadAvatarBlob,
  getSuggestions,
  getActiveSuggestions,
  getSuggestionById,
  submitSuggestionReply,
  MAX_AVATAR_BYTES,
  isUsernameDeleted,
  addUserReport,
  addBugReport,
  searchAccounts,
  recordMatchResult,
  addFriend,
  acceptFriend,
  declineFriend,
  removeFriend,
  flushBackup,
  getStatusInfo
};
