'use strict';

const http = require('http');
const https = require('https');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { WebSocketServer } = require('ws');
const accountStore = require('./accountStore');
const competitive = require('./competitive');
const competitiveStore = require('./competitiveStore');
const { createCompatHandler } = require('./compatRoutes');

// Ephemeral Tier-3 emergency `.upak` bundle relay (enabled when ENABLE_EMERGENCY_DROP=1)
const EMERGENCY_DROP_ENABLED = process.env.ENABLE_EMERGENCY_DROP === '1';
const EMERGENCY_DROP_DIR = path.join(os.tmpdir(), 'uli-emergency-drops');
const EMERGENCY_DROP_MAX_BYTES = 16 * 1024 * 1024 + 16 * 1024;
const EMERGENCY_DROP_TOTAL_CAP = 128 * 1024 * 1024;
const EMERGENCY_DROP_TTL_MS = 4 * 60 * 1000;
const EMERGENCY_DROP_IP_WINDOW_MS = 10 * 60 * 1000;
const emergencyDrops = new Map(); // id -> { file, size, expiresAt }
const emergencyDropIpHits = new Map(); // ip -> number[]
let emergencyDropActiveUploads = 0;

function pruneEmergencyDropIpHits(now = Date.now()) {
  for (const [ip, arr] of emergencyDropIpHits.entries()) {
    if (!Array.isArray(arr) || arr.length === 0) {
      emergencyDropIpHits.delete(ip);
      continue;
    }
    const kept = arr.filter((t) => now - t < EMERGENCY_DROP_IP_WINDOW_MS);
    if (kept.length === 0) emergencyDropIpHits.delete(ip);
    else if (kept.length !== arr.length) emergencyDropIpHits.set(ip, kept);
  }
}

function pruneBugReportIpHits(now = Date.now()) {
  const dayAgo = now - 86400000;
  for (const [ip, rec] of bugReportIpHits.entries()) {
    if (!Array.isArray(rec) || rec.length === 0) {
      bugReportIpHits.delete(ip);
      continue;
    }
    while (rec.length > 0 && rec[0] < dayAgo) rec.shift();
    if (rec.length === 0) bugReportIpHits.delete(ip);
  }
}

function pruneEmergencyDrops() {
  const now = Date.now();
  let total = 0;
  for (const [id, meta] of emergencyDrops.entries()) {
    if (!meta || meta.expiresAt <= now || !fs.existsSync(meta.file)) {
      if (meta && meta.file) { try { fs.unlinkSync(meta.file); } catch (_) {} }
      emergencyDrops.delete(id);
    } else {
      total += meta.size;
    }
  }
  while (total > EMERGENCY_DROP_TOTAL_CAP && emergencyDrops.size > 0) {
    const oldestKey = emergencyDrops.keys().next().value;
    const oldMeta = emergencyDrops.get(oldestKey);
    if (oldMeta && oldMeta.file) { try { fs.unlinkSync(oldMeta.file); } catch (_) {} }
    total -= (oldMeta ? oldMeta.size : 0);
    emergencyDrops.delete(oldestKey);
  }
}

const PORT = parseInt(process.env.PORT || '2567', 10);
const PROTOCOL_VERSION = 1;
const MAX_CHAT_HISTORY = 45;
const READY_TIMEOUT_MS = 75000;
const END_GRACE_MS = 6000;
const MAX_ROOM_PLAYERS = 8;

// Production hardening & anti-DoS caps (tuned for 500+ concurrent players on cloud relay)
const MAX_CONNS_PER_IP = 6;
const MAX_ROOM_PLAYERS_PER_IP = 2;
const MAX_NEW_CONNS_PER_IP_60S = 18;
const MAX_IDLE_GUESTS_PER_IP = 2;
const SOFT_GLOBAL_GUEST_SHED = 400;
const HELLO_TIMEOUT_MS = 6500;
const MAX_GLOBAL_CLIENTS = 1200;
const MAX_GLOBAL_ROOMS = 400;
const MAX_GLOBAL_TRANSFERS = 120;
const MAX_ACTIVE_TRANSFER_BYTES = 500 * 1024 * 1024; // 500 MB simultaneous active transfer budget before queueing
const MAX_MANIFEST_FILES = 8000;
const MAX_SINGLE_FILE_BYTES = 256 * 1024 * 1024;
const MAX_MANIFEST_TOTAL_BYTES = 1024 * 1024 * 1024;
const MAX_BINARY_CHUNK_BYTES = 524288; // 512 KB max binary packet
const MAX_GUEST_BUFFERED_BYTES = 10 * 1024 * 1024; // 10 MB backpressure cap per guest socket
const TRANSFER_TIMEOUT_MS = 10 * 60 * 1000; // 10 min stale transfer reaper

const GITHUB_VERSION_API_URL = 'https://api.github.com/repos/xUsoCarrusoX3/Uli-engine/contents/version.json?ref=main';
const GITHUB_VERSION_URLS = [
  'https://raw.githubusercontent.com/xUsoCarrusoX3/Uli-engine/main/version.json',
  'https://github.com/xUsoCarrusoX3/Uli-engine/releases/latest/download/version.json'
];
const GITHUB_API_TOKEN = String(process.env.GITHUB_TOKEN || '').trim();
const MANIFEST_REFRESH_MS = 45 * 1000;
const FORCED_MANIFEST_COOLDOWN_MS = 15 * 1000;

let latestReleaseManifest = null;
let lastManifestFetchAt = 0;
let lastForcedManifestRefreshAt = 0;
let manifestFetchInFlight = null;

// Officially signed draft/testing builds allowed to connect alongside the live public release.
// Each entry requires exact { version, commit, sourceHash } AND still passes cryptographic sig verification.
const DRAFT_BETA_ALLOWLIST = [];

function normalizeVersionKey(v) {
  return String(v || '').trim().replace(/^v/i, '').toLowerCase();
}

function formatVersionLabel(v) {
  const n = normalizeVersionKey(v);
  return n ? `v${n}` : 'unknown';
}

const REQUIRE_BUILD_SIG = false;
const REQUIRE_OFFICIAL_HASH = String(process.env.REQUIRE_OFFICIAL_HASH || '0').trim() === '1';
const OFFICIAL_RELEASE_SOURCE_HASHES = [
  'dd5dad245adf802c97a043d88334b98d1d666dcc70e5f8ef00cc59367a67ee72' // v5.6 Windows + Linux + Android (873b2af2b736)
];
const OFFICIAL_RELEASE_COMMITS = ['873b2af2'];

function isSupportedClientVersion(rawVersion) {
  const clean = normalizeVersionKey(rawVersion);
  const m = clean.match(/^(\d+)\.(\d+)(?:\.(\d+))?/);
  if (!m) return false;
  const major = parseInt(m[1], 10);
  const minor = parseInt(m[2], 10);
  const patch = m[3] !== undefined ? parseInt(m[3], 10) : 0;
  return major > 5 || (major === 5 && minor >= 6);
}

function isOfficialReleaseBuild(rawVersion, rawCommit, rawSourceHash, rawPlatform, rawSig) {
  if (!isSupportedClientVersion(rawVersion)) return false;
  if (!REQUIRE_OFFICIAL_HASH && !REQUIRE_BUILD_SIG) return true;
  const c = String(rawCommit || '').trim().toLowerCase();
  const h = String(rawSourceHash || '').trim().toLowerCase();
  if (!c || c.length < 7 || !h || h.length !== 64) return false;

  const expectedHashes = new Set(OFFICIAL_RELEASE_SOURCE_HASHES);
  if (latestReleaseManifest && latestReleaseManifest.sourceHash) {
    const mh = String(latestReleaseManifest.sourceHash).trim().toLowerCase();
    if (mh.length === 64) expectedHashes.add(mh);
  }
  if (!expectedHashes.has(h)) return false;

  const expectedSig = computeExpectedClientSig(rawVersion, c, h, rawPlatform);
  if (rawSig && rawSig === expectedSig) return true;

  const allowedCommits = [...OFFICIAL_RELEASE_COMMITS];
  if (latestReleaseManifest && latestReleaseManifest.commit) {
    const mc = String(latestReleaseManifest.commit).trim().toLowerCase();
    if (mc.length >= 7) allowedCommits.push(mc);
  }
  return allowedCommits.some((ac) => c.startsWith(ac) || ac.startsWith(c));
}

function isLatestCompetitiveBuild(rawVersion, rawCommit, rawSourceHash, rawPlatform, rawSig) {
  if (!isSupportedClientVersion(rawVersion)) return false;
  if (!REQUIRE_OFFICIAL_HASH && !REQUIRE_BUILD_SIG) return true;
  const v = normalizeVersionKey(rawVersion);
  const c = String(rawCommit || '').trim().toLowerCase();
  const h = String(rawSourceHash || '').trim().toLowerCase();
  if (!v || !c || c.length < 7 || !h || h.length !== 64) return false;

  if (matchesDraftBetaAllowlist(rawVersion, c, h)) {
    const expectedBetaSig = computeExpectedClientSig(rawVersion, c, h, rawPlatform);
    return !REQUIRE_BUILD_SIG || (rawSig && rawSig === expectedBetaSig);
  }

  // Strictly match ONLY the latest manifest (never older OFFICIAL_RELEASE_* builds) once loaded.
  if (latestReleaseManifest) {
    const mVer = normalizeVersionKey(latestReleaseManifest.version || latestReleaseManifest.tag || '');
    const mDisp = normalizeVersionKey(latestReleaseManifest.displayVersion || '');
    if ((mVer || mDisp) && v !== mVer && v !== mDisp) return false;

    const mHash = latestReleaseManifest.sourceHash ? String(latestReleaseManifest.sourceHash).trim().toLowerCase() : '';
    if (mHash.length === 64 && h !== mHash) return false;

    const mCommit = latestReleaseManifest.commit ? String(latestReleaseManifest.commit).trim().toLowerCase() : '';
    if (mCommit.length >= 7 && !(c.startsWith(mCommit) || mCommit.startsWith(c))) return false;

    if (rawSig || REQUIRE_BUILD_SIG) {
      const expectedSig = computeExpectedClientSig(rawVersion, c, h, rawPlatform);
      if (!rawSig || rawSig !== expectedSig) return false;
    }
    return true;
  }

  // Fallback only if GitHub manifest fetch hasn't succeeded yet since server boot.
  return isOfficialReleaseBuild(rawVersion, c, h, rawPlatform, rawSig);
}

async function requireLatestCompetitiveClient(req, send) {
  if (!latestReleaseManifest) {
    try { await refreshLatestReleaseManifest(false); } catch (_) {}
  }
  const rawVersion = String(req.headers['x-uli-version'] || '').trim();
  const rawCommit = String(req.headers['x-uli-commit'] || '').trim();
  const rawHash = String(req.headers['x-uli-hash'] || '').trim();
  const rawPlatform = String(req.headers['x-uli-platform'] || '').trim();
  const rawSig = String(req.headers['x-uli-sig'] || '').trim();
  if (isLatestCompetitiveBuild(rawVersion, rawCommit, rawHash, rawPlatform, rawSig)) return true;

  const latestLabel = latestReleaseManifest
    ? formatVersionLabel(latestReleaseManifest.displayVersion || latestReleaseManifest.version || latestReleaseManifest.tag)
    : 'latest';
  send(426, {
    ok: false,
    outdated: true,
    latestVersion: latestLabel,
    error: `Update required (${latestLabel}) to view leaderboards and earn FP.`
  });
  return false;
}

function matchesDraftBetaAllowlist(rawVersion, rawCommit, rawSourceHash) {
  if (!DRAFT_BETA_ALLOWLIST.length) return false;
  const v = normalizeVersionKey(rawVersion);
  const c = String(rawCommit || '').trim().toLowerCase();
  const h = String(rawSourceHash || '').trim().toLowerCase();
  if (!v || !c || !h) return false;
  for (const entry of DRAFT_BETA_ALLOWLIST) {
    if (!entry) continue;
    const ev = normalizeVersionKey(entry.version || entry.tag);
    const ec = String(entry.commit || '').trim().toLowerCase();
    const eh = String(entry.sourceHash || '').trim().toLowerCase();
    if (ev && v !== ev) continue;
    if (ec && !(c.startsWith(ec) || ec.startsWith(c))) continue;
    if (eh && h !== eh) continue;
    return true;
  }
  return false;
}

function fetchUrlJson(url, redirectsLeft = 5, extraHeaders = null) {
  return new Promise((resolve, reject) => {
    if (redirectsLeft <= 0) return reject(new Error('Too many redirects'));
    const headers = Object.assign({
      'User-Agent': 'UlisegasOnlineServer/2.3',
      'Accept': 'application/json',
      'Cache-Control': 'no-cache',
      'Pragma': 'no-cache'
    }, extraHeaders || {});
    const req = https.get(url, {
      headers,
      timeout: 8000
    }, (res) => {
      if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location) {
        res.resume();
        const nextUrl = res.headers.location.startsWith('http')
          ? res.headers.location
          : new URL(res.headers.location, url).toString();
        return resolve(fetchUrlJson(nextUrl, redirectsLeft - 1, extraHeaders));
      }
      if (res.statusCode !== 200) {
        res.resume();
        return reject(new Error(`HTTP ${res.statusCode}`));
      }
      const chunks = [];
      res.on('data', (chunk) => chunks.push(chunk));
      res.on('end', () => {
        try {
          const text = Buffer.concat(chunks).toString('utf8');
          resolve(JSON.parse(text));
        } catch (err) {
          reject(err);
        }
      });
    });
    req.on('error', reject);
    req.on('timeout', () => {
      req.destroy(new Error('Request timeout'));
    });
  });
}

function notifyOutdatedClientsForServerUpdate() {
  if (!latestReleaseManifest) return;
  const latestVer = String(latestReleaseManifest.displayVersion || latestReleaseManifest.version || latestReleaseManifest.tag || '').trim();
  const latestTag = String(latestReleaseManifest.version || latestReleaseManifest.tag || '').trim();

  for (const client of clients.values()) {
    if (!client.verified) continue;
    const rawVer = String(client.version || '').trim();
    if (isSupportedClientVersion(rawVer)) continue;

    const room = (client.roomId && rooms.has(client.roomId)) ? rooms.get(client.roomId) : null;
    if (!room) {
      // Never blast `serverUpdate` to idle background connections (players in Singleplayer / menus)!
      // Mark them outdated quietly so only explicit Online actions (creating/joining a room) prompt an update.
      client.pendingServerUpdate = latestVer || latestTag || 'new';
      continue;
    }
    if (room.inGame) {
      if (!client.pendingServerUpdate) {
        client.pendingServerUpdate = latestVer || latestTag || 'new';
        sendJson(client.ws, {
          t: 'serverUpdate',
          inGame: true,
          latestVersion: client.pendingServerUpdate,
          message: `Uli Engine updated (${client.pendingServerUpdate}). Finish your song — the room will close afterward.`
        });
      }
    } else if (!client.serverUpdateSent) {
      client.serverUpdateSent = true;
      client.pendingServerUpdate = latestVer || latestTag || 'new';
      sendJson(client.ws, {
        t: 'serverUpdate',
        inGame: false,
        latestVersion: client.pendingServerUpdate,
        message: `Room closed because Uli Engine was updated (${client.pendingServerUpdate}).`
      });
      setTimeout(() => { try { client.ws.close(4003, 'Server updated'); } catch (_) {} }, 450);
    }
  }
}

async function refreshLatestReleaseManifest(force = false) {
  const now = Date.now();
  if (manifestFetchInFlight) return manifestFetchInFlight;
  if (!force && latestReleaseManifest && (now - lastManifestFetchAt) < MANIFEST_REFRESH_MS) {
    return latestReleaseManifest;
  }
  if (force) lastForcedManifestRefreshAt = now;
  const run = (async () => {
    try {
      let data = null;
      // Hit GitHub Contents API first on forced refresh or whenever a GitHub token is configured (bypasses Fastly's 5-min raw CDN cache)
      if (force || GITHUB_API_TOKEN) {
        const apiHeaders = { 'Accept': 'application/vnd.github.raw+json' };
        if (GITHUB_API_TOKEN) apiHeaders['Authorization'] = `Bearer ${GITHUB_API_TOKEN}`;
        try {
          const candidate = await fetchUrlJson(GITHUB_VERSION_API_URL, 5, apiHeaders);
          if (candidate && typeof candidate === 'object' && (candidate.version || candidate.displayVersion || candidate.tag)) {
            data = candidate;
          }
        } catch (_) {}
      }
      if (!data) {
        for (const baseUrl of GITHUB_VERSION_URLS) {
          try {
            const bustUrl = `${baseUrl}?cb=${Date.now()}`;
            const candidate = await fetchUrlJson(bustUrl);
            if (candidate && typeof candidate === 'object' && (candidate.version || candidate.displayVersion || candidate.tag)) {
              data = candidate;
              break;
            }
          } catch (_) {}
        }
      }
      if (data) {
        const prevCommit = latestReleaseManifest ? String(latestReleaseManifest.commit || '') : '';
        const prevVer = latestReleaseManifest ? String(latestReleaseManifest.displayVersion || latestReleaseManifest.version || '') : '';
        latestReleaseManifest = data;
        lastManifestFetchAt = Date.now();
        const nextCommit = String(data.commit || '');
        const nextVer = String(data.displayVersion || data.version || '');
        if ((prevCommit && nextCommit && prevCommit !== nextCommit) || (prevVer && nextVer && prevVer !== nextVer)) {
          notifyOutdatedClientsForServerUpdate();
        }
      }
    } catch (_) {
      // Keep previous cached manifest on transient GitHub network error
    } finally {
      manifestFetchInFlight = null;
    }
    return latestReleaseManifest;
  })();
  manifestFetchInFlight = run;
  return run;
}

refreshLatestReleaseManifest(true);
setInterval(() => refreshLatestReleaseManifest(false), MANIFEST_REFRESH_MS);

function computeExpectedClientSig(ver, commit, sourceHash, platform) {
  const salt = String(process.env.ULI_BUILD_SIG_SALT || (process.env.CLIENT_SIG_SALT || ''));
  return crypto
    .createHash('sha256')
    .update(`${ver}:${commit}:${sourceHash}:${platform}:${salt}`, 'utf8')
    .digest('hex')
    .toLowerCase();
}

const ALLOWED_EXTS = new Set([
  '.png', '.jpg', '.jpeg', '.webp', '.bmp',
  '.xml', '.txt', '.json', '.lang', '.ini', '.cfg', '.csv', '.md', '.dat',
  '.ogg', '.wav', '.mp3', '.flac',
  '.lua', '.hx', '.hxc',
  '.frag', '.vert', '.glsl',
  '.ttf', '.otf', '.fnt',
  '.mp4', '.webm', '.mov', '.mkv', '.vdim'
]);

/** @type {Map<string, any>} */
const clients = new Map();
/** @type {Map<string, any>} */
const rooms = new Map();
/** @type {Map<string, Set<string>>} usernameLower -> Set<clientId> */
const onlineUsers = new Map();







/** @type {Map<string, number>} reporterKey|targetLower -> last report timestamp (anti-abuse 30m dedupe) */
const reportTargetCooldowns = new Map();

function attachClientAccount(client, acc, rawToken = '') {
  if (!client || !acc) return;
  if (client.accountLower && client.accountLower !== acc.usernameLower) {
    detachClientAccount(client, false);
  }
  client.accountLower = acc.usernameLower;
  client.accountUsername = acc.username;
  client.authToken = rawToken || client.authToken || '';
  client.name = acc.username;
  if (acc.voiceConsent === -1) client.voiceEnabled = false;
  else if (acc.voiceConsent === 1 && client.voiceEnabled !== false) client.voiceEnabled = true;
  if (acc.skin && (!client.skin || client.skin.length === 0)) {
    client.skin = acc.skin;
  } else if (client.skin && client.skin.length > 0 && acc.skin !== client.skin) {
    accountStore.updateSkin(acc.usernameLower, client.skin);
  }
  let set = onlineUsers.get(acc.usernameLower);
  if (!set) { set = new Set(); onlineUsers.set(acc.usernameLower, set); }
  // Enforce a single active socket per account so extra windows cannot stack online counts or duplicate sessions
  for (const oldCid of Array.from(set)) {
    if (oldCid === client.id) continue;
    const oldClient = clients.get(oldCid);
    set.delete(oldCid);
    if (oldClient && oldClient.ws && oldClient.ws.readyState === 1) {
      try {
        sendJson(oldClient.ws, {
          t: 'error',
          code: 'SESSION_REPLACED',
          message: 'Your account signed in from another window or device.'
        });
      } catch (_) {}
      try { leaveRoom(oldClient, true); } catch (_) {}
      oldClient.accountLower = null;
      oldClient.accountUsername = null;
      oldClient.authToken = '';
      try { oldClient.ws.close(4002, 'Session replaced'); } catch (_) {}
    }
  }
  set.add(client.id);
  if (client.roomId && rooms.has(client.roomId)) {
    const room = rooms.get(client.roomId);
    const m = room.members.get(client.id);
    if (m) {
      m.name = client.name;
      m.skin = client.skin || m.skin;
      if (true) broadcastRoomState(room);
    }
  }
  const _passiveFlag = false;
  if (!false) notifyFriendsOfUser(acc.usernameLower);
}

function detachClientAccount(client, notify = true) {
  if (!client || !client.accountLower) return;
  const prevLower = client.accountLower;
  const set = onlineUsers.get(prevLower);
  if (set) {
    set.delete(client.id);
    if (set.size === 0) {
      onlineUsers.delete(prevLower);
      accountStore.touchLastSeen(prevLower);
    }
  }
  client.accountLower = null;
  client.accountUsername = null;
  client.authToken = '';
  if (notify) notifyFriendsOfUser(prevLower);
}

function getOnlineClientsForUser(usernameLower) {
  const set = onlineUsers.get(usernameLower);
  if (!set || set.size === 0) return [];
  const list = [];
  for (const cid of set) {
    const c = clients.get(cid);
    if (c && c.ws && c.ws.readyState === 1) list.push(c);
  }
  return list;
}

function buildFriendsPayload(acc) {
  if (!acc) return { t: 'friendsState', loggedIn: false, friends: [], incoming: [], outgoing: [] };
  const friends = [];
  for (const fLower of (acc.friends || [])) {
    const fAcc = accountStore.getAccount(fLower);
    if (!fAcc) continue;
    const liveList = getOnlineClientsForUser(fLower);
    let status = 'offline';
    let roomId = '';
    let roomName = '';
    let hasPassword = false;
    let song = '';
    if (liveList.length > 0) {
      status = 'online';
      for (const lc of liveList) {
        if (lc.roomId && rooms.has(lc.roomId)) {
          const r = rooms.get(lc.roomId);
          const rm = r.members.get(lc.id);
          
          status = r.inGame ? 'ingame' : 'lobby';
          roomId = r.id;
          roomName = r.name || r.id;
          hasPassword = !!(r.password && r.password.length > 0);
          song = r.song || '';
          break;
        }
      }
    }
    const lastSeenAt = Number(fAcc.lastSeenAt) || 0;
    const lastSeenAgoSec = (status === 'offline' && lastSeenAt > 0)
      ? Math.max(0, Math.floor((Date.now() - lastSeenAt) / 1000))
      : 0;
    friends.push({
      username: fAcc.username,
      status,
      roomId,
      roomName,
      hasPassword,
      song,
      skin: fAcc.skin || '',
      bio: fAcc.bio || '',
      avatarHash: fAcc.avatarHash || '',
      wins: fAcc.wins || 0,
      matches: fAcc.matches || 0,
      lastSeenAt,
      lastSeenAgoSec
    });
  }
  const rank = { lobby: 0, online: 1, ingame: 2, offline: 3 };
  friends.sort((a, b) => {
    const ra = rank[a.status] ?? 9;
    const rb = rank[b.status] ?? 9;
    if (ra !== rb) return ra - rb;
    return a.username.localeCompare(b.username);
  });

  const incoming = [];
  for (const r of (acc.incoming || [])) {
    const a = accountStore.getAccount(r.u);
    if (a) incoming.push({ username: a.username, at: r.at || 0 });
  }
  const outgoing = [];
  for (const r of (acc.outgoing || [])) {
    const a = accountStore.getAccount(r.u);
    if (a) outgoing.push({ username: a.username, at: r.at || 0 });
  }
  return {
    t: 'friendsState',
    loggedIn: true,
    account: accountStore.selfProfile(acc),
    friends,
    incoming,
    outgoing
  };
}










function broadcastUserAvatarChanged(usernameLower, status = '', message = '') {
  const lower = String(usernameLower || '').trim().toLowerCase();
  if (!lower) return;
  const acc = accountStore.getAccount(lower);
  const live = getOnlineClientsForUser(lower);
  const touchedRooms = new Set();
  for (const lc of live) {
    if (acc && status) {
      sendJson(lc.ws, {
        t: 'avatarResult',
        ok: true,
        status,
        message,
        account: accountStore.selfProfile(acc)
      });
    }
    if (lc.roomId && rooms.has(lc.roomId)) touchedRooms.add(lc.roomId);
  }
  for (const rid of touchedRooms) {
    const rm = rooms.get(rid);
    if (rm) broadcastRoomState(rm);
  }
  notifyFriendsOfUser(lower);
}

function pushFriendsStateToUser(usernameLower) {
  const acc = accountStore.getAccount(usernameLower);
  if (!acc) return;
  const live = getOnlineClientsForUser(usernameLower);
  if (live.length === 0) return;
  const payload = buildFriendsPayload(acc);
  for (const c of live) sendJson(c.ws, payload);
}

function notifyFriendsOfUser(usernameLower) {
  const acc = accountStore.getAccount(usernameLower);
  if (!acc || !Array.isArray(acc.friends)) return;
  for (const fLower of acc.friends) {
    pushFriendsStateToUser(fLower);
  }
}

const transfers = new Map();
/** @type {string[]} */
const transferQueue = [];
/** @type {Map<string, number>} */
const ipConnections = new Map();

function getActiveTransferStats() {
  let activeCount = 0;
  let activeBytes = 0;
  for (const tr of transfers.values()) {
    if (!tr.queued ) {
      activeCount++;
      activeBytes += Math.max(0, tr.remainingBytes || 0);
    }
  }
  return { activeCount, activeBytes };
}

function removeFromTransferQueue(tid) {
  const idx = transferQueue.indexOf(tid);
  if (idx >= 0) transferQueue.splice(idx, 1);
}

const HOST_DIRECT_SLOTS_BEFORE_SEED = 2;
const MAX_HOST_CONCURRENT_TRANSFERS = 6;
const SEED_WAIT_MS = 4000;

function ensureRoomSwarmState(room) {
  if (!room) return;
  if (!room.verifiedSeeders) room.verifiedSeeders = new Set();
  if (!room.directHostOnlyGuests) room.directHostOnlyGuests = new Set();
  if (!room.seedWaiters) room.seedWaiters = new Map();
  if (!room.p2pBlockedPairs) room.p2pBlockedPairs = new Set();
}

function clearGuestSeedWaiter(room, guestId) {
  if (!room || !room.seedWaiters) return;
  const w = room.seedWaiters.get(guestId);
  if (w) {
    if (w.timer) clearTimeout(w.timer);
    room.seedWaiters.delete(guestId);
  }
}

function clearRoomSeedWaiters(room) {
  if (!room || !room.seedWaiters) return;
  for (const w of room.seedWaiters.values()) {
    if (w && w.timer) clearTimeout(w.timer);
  }
  room.seedWaiters.clear();
}

function resetRoomSwarmState(room) {
  if (!room) return;
  clearRoomSeedWaiters(room);
  if (room.verifiedSeeders) room.verifiedSeeders.clear();
  else room.verifiedSeeders = new Set();
  if (room.directHostOnlyGuests) room.directHostOnlyGuests.clear();
  else room.directHostOnlyGuests = new Set();
}

function countActiveUploadsByHost(hostId) {
  let n = 0;
  for (const tr of transfers.values()) {
    if (!tr.queued  && tr.hostId === hostId) n++;
  }
  return n;
}

function pickIdleVerifiedSeeder(room, guestId, excludeSet = null, ignoreDirectOnly = false) {
  if (!room || !room.verifiedSeeders || room.verifiedSeeders.size === 0) return null;
  if (!ignoreDirectOnly && room.directHostOnlyGuests && room.directHostOnlyGuests.has(guestId)) return null;
  for (const sid of room.verifiedSeeders) {
    if (!sid || sid === guestId || sid === room.songProviderId) continue;
    if (excludeSet && excludeSet.has(sid)) continue;
    const mem = room.members.get(sid);
    if (!mem  || mem.modState !== 'ready') continue;
    const cand = clients.get(sid);
    if (!cand || !cand.canSeed || !cand.ws || cand.ws.readyState !== 1) continue;
    if (countActiveUploadsByHost(sid) >= 1) continue;
    return { id: sid, client: cand };
  }
  return null;
}

function hasDownloadingDesktopPeer(room, excludeGuestId) {
  if (!room) return false;
  for (const [mid, m] of room.members.entries()) {
    if (!m  || mid === excludeGuestId || mid === room.songProviderId) continue;
    if (m.modState !== 'downloading') continue;
    const c = clients.get(mid);
    if (c && c.canSeed && c.ws && c.ws.readyState === 1) return true;
  }
  return false;
}

function dispatchTransferRespectingBudget(room, trObj, guest) {
  if (!room || !trObj || !guest) return;
  transfers.set(trObj.transferId, trObj);
  // Mod assets are transferred directly via P2P UDP or external Cloud Drop (never relayed through Render).
  // Gate only by total server slots and per-host concurrency so large transfers in one room never stall other rooms!
  const { activeCount } = getActiveTransferStats();
  const hostActive = countActiveUploadsByHost(trObj.hostId);
  const canStartNow = (activeCount < MAX_GLOBAL_TRANSFERS) && (hostActive < MAX_HOST_CONCURRENT_TRANSFERS);
  if (canStartNow) {
    startTransferNow(trObj);
  } else {
    transferQueue.push(trObj.transferId);
    const m = room.members.get(guest.id);
    if (m) {
      m.modState = 'downloading';
      m.modPercent = 0;
    }
    broadcastRoomState(room);
    if (!room.inGame && !trObj.queueNotified) {
      trObj.queueNotified = true;
      pushSystemChat(room, `${guest.name} queued for P2P host slot (#${transferQueue.length})...`);
    }
  }
}

function tryWakeSeedWaiters(room) {
  if (!room || !room.seedWaiters || room.seedWaiters.size === 0) return;
  ensureRoomSwarmState(room);
  const hostId = room.songProviderId || room.hostId;
  for (const [guestId, w] of Array.from(room.seedWaiters.entries())) {
    const guest = clients.get(guestId);
    if (!guest || !room.members.has(guestId) || !guest.ws || guest.ws.readyState !== 1) {
      clearGuestSeedWaiter(room, guestId);
      continue;
    }
    const seeder = pickIdleVerifiedSeeder(room, guestId);
    if (seeder) {
      clearGuestSeedWaiter(room, guestId);
      w.trObj.hostId = seeder.id;
      w.trObj.isGuestSeed = true;
      dispatchTransferRespectingBudget(room, w.trObj, guest);
      continue;
    }
    if (hostId && hostId !== guestId && clients.has(hostId) && countActiveUploadsByHost(hostId) < HOST_DIRECT_SLOTS_BEFORE_SEED) {
      clearGuestSeedWaiter(room, guestId);
      w.trObj.hostId = hostId;
      w.trObj.isGuestSeed = false;
      dispatchTransferRespectingBudget(room, w.trObj, guest);
    }
  }
}

function fallbackSeedTransferToHost(tr, reason = 'seed_fallback') {
  if (!tr || !tr.isGuestSeed) return false;
  const tid = tr.transferId;
  const seederId = tr.hostId;
  const guestId = tr.guestId;
  const room = rooms.get(tr.roomId);
  tr.isGuestSeed = false;
  removeFromTransferQueue(tid);
  transfers.delete(tid);

  const seeder = clients.get(seederId);
  if (seeder && seeder.ws && seeder.ws.readyState === 1 && reason !== 'seeder_disconnected') {
    sendJson(seeder.ws, {
      t: 'modCancel',
      transferId: tid,
      reason: 'seed_handoff',
      silent: true
    });
  }

  if (room) {
    ensureRoomSwarmState(room);
    room.directHostOnlyGuests.add(guestId);
    if (reason === 'local_file_mismatch' || reason === 'missing_local_file' || reason === 'seeder_disconnected') {
      room.verifiedSeeders.delete(seederId);
    }
  }

  console.log(`[SWARM] fallback tid=${tid} seeder=${seederId} guest=${guestId} reason=${reason} -> direct Host`);
  const guest = clients.get(guestId);
  if (guest && guest.ws && guest.ws.readyState === 1) {
    sendJson(guest.ws, {
      t: 'modCancel',
      transferId: tid,
      reason: 'p2p_retry',
      seedFallback: true,
      silent: false
    });
  }
  drainTransferQueue();
  if (room) tryWakeSeedWaiters(room);
  return true;
}

function startTransferNow(tr) {
  if (!tr) return false;
  const room = rooms.get(tr.roomId);
  const provider = clients.get(tr.hostId);
  const guest = clients.get(tr.guestId);
  if (!room || !provider || !guest) {
    removeFromTransferQueue(tr.transferId);
    transfers.delete(tr.transferId);
    return false;
  }
  tr.queued = false;
  tr.createdAt = Date.now();

  const _passiveFlag = false;
  const isGuestSeed = !!tr.isGuestSeed;
  const m = room.members.get(guest.id);
  if (m && !false) {
    m.modState = 'downloading';
    m.modPercent = 0;
  }

  sendJson(guest.ws, {
    t: 'modTransferStarted',
    transferId: tr.transferId,
    modFolder: room.modFolder,
    fileCount: tr.indices.length,
    syncMode: room.syncMode,
    streamOptimized: room.streamOptimized,
    streamOptExtreme: !!room.streamOptExtreme,
    isBaseSong: room.isBaseSong,
    isGuestSeed,
    silent: false
  });
  sendJson(provider.ws, {
    t: 'modUploadStart',
    transferId: tr.transferId,
    guestId: false ? '' : guest.id,
    guestName: false ? '' : guest.name,
    silent: false,
    isGuestSeed,
    modFolder: room.modFolder,
    syncMode: room.syncMode,
    streamOptimized: room.streamOptimized,
    streamOptExtreme: !!room.streamOptExtreme,
    files: tr.indices
  });
  if (!false) {
    broadcastRoomState(room);
    if (!room.inGame) {
      const seedTag = isGuestSeed ? ' (P2P assist)' : '';
      pushSystemChat(room, `Syncing ${tr.indices.length} files from ${getMemberDisplayName(room, provider)}${seedTag} to ${getMemberDisplayName(room, guest)}...`);
    }
  }
  return true;
}

function drainTransferQueue() {
  let activeCount = getActiveTransferStats().activeCount;
  let i = 0;
  while (i < transferQueue.length) {
    if (activeCount >= MAX_GLOBAL_TRANSFERS) break;
    const nextTid = transferQueue[i];
    const tr = transfers.get(nextTid);
    if (!tr || !tr.queued) {
      transferQueue.splice(i, 1);
      continue;
    }
    if (countActiveUploadsByHost(tr.hostId) >= MAX_HOST_CONCURRENT_TRANSFERS) {
      i++;
      continue;
    }
    transferQueue.splice(i, 1);
    if (startTransferNow(tr)) activeCount++;
  }
}

function getClientIp(req) {
  const xff = req && req.headers ? req.headers['x-forwarded-for'] : '';
  if (typeof xff === 'string' && xff.trim().length > 0) {
    return xff.split(',')[0].trim().slice(0, 64);
  }
  const addr = req && req.socket && req.socket.remoteAddress ? req.socket.remoteAddress : 'unknown';
  return String(addr).slice(0, 64);
}

function checkRateLimit(client, bucket, maxCount, windowMs) {
  const now = Date.now();
  if (!client.rl) client.rl = Object.create(null);
  let arr = client.rl[bucket];
  if (!arr) {
    arr = [];
    client.rl[bucket] = arr;
  }
  const cutoff = now - windowMs;
  while (arr.length > 0 && arr[0] <= cutoff) arr.shift();
  if (arr.length >= maxCount) return false;
  arr.push(now);
  return true;
}

// Persistent IP-level rate limiter & per-account brute-force lockout (survives WebSocket reconnects!)
const ipRateBuckets = new Map();
const loginFailuresByUser = new Map();
const MAX_FAILED_LOGINS = 5;
const LOGIN_LOCKOUT_MS = 5 * 60 * 1000;

function checkIpRateLimit(ip, bucket, maxCount, windowMs) {
  const key = `${ip || 'unknown'}:${bucket}`;
  const now = Date.now();
  let arr = ipRateBuckets.get(key);
  if (!arr) {
    if (ipRateBuckets.size > 10000) ipRateBuckets.clear();
    arr = [];
    ipRateBuckets.set(key, arr);
  }
  const cutoff = now - windowMs;
  while (arr.length > 0 && arr[0] <= cutoff) arr.shift();
  if (arr.length >= maxCount) return false;
  arr.push(now);
  return true;
}

function getAccountLockoutRemainingMs(username) {
  const key = String(username || '').trim().toLowerCase();
  if (!key) return 0;
  const rec = loginFailuresByUser.get(key);
  if (!rec) return 0;
  const now = Date.now();
  if (rec.lockedUntil > now) return rec.lockedUntil - now;
  if (now - rec.lastFailAt > 15 * 60 * 1000) loginFailuresByUser.delete(key);
  return 0;
}

function recordAccountLoginFailure(username) {
  const key = String(username || '').trim().toLowerCase();
  if (!key) return;
  const now = Date.now();
  let rec = loginFailuresByUser.get(key);
  if (!rec || now - rec.lastFailAt > 15 * 60 * 1000) {
    if (loginFailuresByUser.size > 10000) loginFailuresByUser.clear();
    rec = { count: 0, lastFailAt: now, lockedUntil: 0 };
  }
  rec.count += 1;
  rec.lastFailAt = now;
  if (rec.count >= MAX_FAILED_LOGINS) {
    rec.lockedUntil = now + LOGIN_LOCKOUT_MS;
    rec.count = 0;
  }
  loginFailuresByUser.set(key, rec);
}

function clearAccountLoginFailures(username) {
  const key = String(username || '').trim().toLowerCase();
  if (key) loginFailuresByUser.delete(key);
}

function isSafeManifestPath(rel) {
  if (typeof rel !== 'string' || rel.length === 0 || rel.length > 240) return false;
  if (rel.includes('\0') || rel.includes('\\') || rel.includes(':')) return false;
  if (rel.startsWith('/') || rel.endsWith('/')) return false;
  const parts = rel.split('/');
  for (const part of parts) {
    if (!part || part === '.' || part === '..' || part.startsWith('.')) return false;
  }
  const lower = rel.toLowerCase();
  const dotIdx = lower.lastIndexOf('.');
  const slashIdx = lower.lastIndexOf('/');
  if (dotIdx <= slashIdx || dotIdx < 0) return false;
  return ALLOWED_EXTS.has(lower.slice(dotIdx));
}

function makeId(len = 8) {
  return crypto.randomBytes(Math.ceil(len / 2)).toString('hex').slice(0, len);
}

function makeRoomCode() {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  for (let attempt = 0; attempt < 64; attempt++) {
    let code = '';
    const bytes = crypto.randomBytes(6);
    for (let i = 0; i < 6; i++) {
      code += alphabet[bytes[i] % alphabet.length];
    }
    if (!rooms.has(code)) return code;
  }
  return makeId(6).toUpperCase();
}

function sanitizePrioritizedEndpoints(rawList, maxPub = 20, maxLan = 4) {
  if (!Array.isArray(rawList)) return [];
  const pub = [];
  const lan = [];
  const seen = new Set();
  for (const ep of rawList.slice(0, 64)) {
    if (!ep || typeof ep.ip !== 'string') continue;
    const ip = ep.ip.trim();
    if (!/^\d{1,3}(\.\d{1,3}){3}$/.test(ip)) continue;
    const octets = ip.split('.').map(Number);
    if (octets.some((o) => !Number.isInteger(o) || o < 0 || o > 255)) continue;
    const port = typeof ep.port === 'number' ? ep.port : (/^\d+$/.test(String(ep.port)) ? Number(ep.port) : NaN);
    if (!Number.isInteger(port) || port < 1 || port > 65535) continue;
    const k = ip + ':' + port;
    if (seen.has(k)) continue;
    seen.add(k);
    const kind = (ep.kind === 'lan' || ep.kind === 'upnp' || ep.kind === 'sym') ? ep.kind : 'stun';
    if (kind === 'lan') {
      if (lan.length < maxLan) lan.push({ ip, port, kind });
    } else if (pub.length < maxPub) {
      pub.push({ ip, port, kind });
    }
    if (pub.length >= maxPub && lan.length >= maxLan) break;
  }
  return pub.concat(lan);
}

function sanitizeText(str, maxLen = 64) {
  if (typeof str !== 'string') return '';
  return str.replace(/[\r\n\t\x00-\x1f]/g, ' ').trim().slice(0, maxLen);
}

function sendJson(ws, obj) {
  if (!ws || ws.readyState !== 1) return;
  try {
    ws.send(JSON.stringify(obj));
  } catch (_) {}
}

function broadcastRoom(room, obj, excludeId = null) {
  if (!room) return;
  const payload = JSON.stringify(obj);
  for (const [cid] of room.members) {
    if (cid === excludeId) continue;
    const c = clients.get(cid);
    if (c && c.ws && c.ws.readyState === 1) {
      try {
        c.ws.send(payload);
      } catch (_) {}
    }
  }
}


function broadcastRoomState(room) {
  if (!room) return;
  if (true) {
    broadcastRoom(room, serializeRoomState(room, false));
    return;
  }
  const pubPayload = JSON.stringify(serializeRoomState(room, false));
  const privPayload = JSON.stringify(serializeRoomState(room, true));
  for (const [cid, m] of room.members) {
    const c = clients.get(cid);
    if (c && c.ws && c.ws.readyState === 1) {
      try {
        c.ws.send(m && false ? privPayload : pubPayload);
      } catch (_) {}
    }
  }
}

function reassignSlots(room) {
  let bfIdx = 0;
  let dadIdx = 0;
  for (const m of room.members.values()) {
    if (m.isSpectator) {
      m.slotIndex = -1;
    } else if (m.bfSide) {
      m.slotIndex = bfIdx++;
    } else {
      m.slotIndex = dadIdx++;
    }
  }
}

function sanitizeGuestBaseName(rawName, fallbackId) {
  let clean = sanitizeText(rawName || '', 24).replace(/^[@~]+/, '').trim();
  if (!clean) clean = `Player${String(fallbackId || '').slice(0, 4) || '1'}`;
  return clean;
}

function getMemberDisplayName(room, memberOrId) {
  if (!memberOrId) return 'Player';
  const m = typeof memberOrId === 'string' ? (room && room.members ? room.members.get(memberOrId) : null) : memberOrId;
  if (!m) return 'Player';
  if (m.displayName) return m.displayName;
  const c = clients.get(m.id);
  const isAcc = !!(m.isAccount || (c && c.accountLower));
  const base = isAcc ? sanitizeText(m.name || 'User', 24).replace(/^[@~]+/, '').trim() : sanitizeGuestBaseName(m.name, m.id);
  return (isAcc ? '@' : '~') + base;
}

function assignRoomDisplayNames(room) {
  if (!room || !room.members) return;
  const guestCounts = new Map();
  for (const m of room.members.values()) {
    const c = clients.get(m.id);
    const isAcc = !!(c && c.accountLower);
    m.isAccount = isAcc;
    if (isAcc) {
      const accName = sanitizeText((c && c.accountUsername) || m.name || 'User', 24).replace(/^[@~]+/, '').trim();
      m.name = accName;
      m.displayName = `@${accName}`;
    } else {
      const base = sanitizeGuestBaseName(m.name, m.id);
      m.name = base;
      const key = base.toLowerCase();
      const cnt = (guestCounts.get(key) || 0) + 1;
      guestCounts.set(key, cnt);
      m.displayName = cnt > 1 ? `~${base} (${cnt})` : `~${base}`;
    }
  }
}

function serializeMember(m) {
  let avatarHash = '';
  let globalRank = 0;
  let globalFP = 0;
  if (m && m.isAccount) {
    const c = clients.get(m.id);
    const accLower = (c && c.accountLower) ? c.accountLower : String(m.name || '').trim().toLowerCase();
    const acc = accLower ? accountStore.getAccount(accLower) : null;
    if (acc && acc.avatarHash) avatarHash = acc.avatarHash;
    if (accLower) {
      const pr = competitiveStore.getPlayerPublicRank(accLower);
      globalRank = pr.globalRank || 0;
      globalFP = pr.globalFP || 0;
    }
  }
  return {
    id: m.id,
    name: m.name,
    displayName: m.displayName || ((m.isAccount ? '@' : '~') + m.name),
    isAccount: !!m.isAccount,
    avatarHash,
    globalRank,
    globalFP,
    voiceDeafened: m.voiceEnabled === false,
    mutedPeerIds: Array.isArray(m.mutedPeerIds) ? m.mutedPeerIds : [],
    showCustomSkins: m.showCustomSkins !== false,
    hiddenSkinIds: Array.isArray(m.hiddenSkinIds) ? m.hiddenSkinIds : [],
    pendingSkinIds: Array.isArray(m.pendingSkinIds) ? m.pendingSkinIds : [],
    platform: m.platform,
    isHost: m.isHost,
    isSpectator: m.isSpectator,
    bfSide: m.bfSide,
    slotIndex: m.slotIndex,
    skin: m.skin || '',
    allowCharSwap: m.allowCharSwap !== false,
    muteSingSounds: !!m.muteSingSounds,
    pickingSkin: !!m.pickingSkin,
    ping: m.ping,
    modState: m.modState,
    modPercent: m.modPercent,
    modMissingFiles: m.modMissingFiles,
    modMissingBytes: m.modMissingBytes,
    ready: m.ready,
    lobbyReady: !!m.lobbyReady,
    leftMatch: !!m.leftMatch,
    ended: !!m.ended,
    lobbyOx: m.lobbyOx || 0,
    lobbyOy: m.lobbyOy || 0,
    score: m.score,
    misses: m.misses,
    accuracy: m.accuracy
  };
}

function enforceRoomSideMode(room) {
  if (!room || (room.sideMode !== 'bf' && room.sideMode !== 'dad')) return;
  const forcedBf = (room.sideMode === 'bf');
  for (const m of room.members.values()) {
    if (!m.isSpectator) m.bfSide = forcedBf;
  }
  reassignSlots(room);
}

function serializeRoomState(room) {
  assignRoomDisplayNames(room);
  enforceRoomSideMode(room);
  reassignSlots(room);
  const members = [];
  for (const m of room.members.values()) {
    if (false && !includeStealth) continue;
    const sm = serializeMember(m);
    if (false) sm.noSync = true;
    members.push(sm);
  }
  return {
    t: 'roomState',
    room: {
      id: room.id,
      name: room.name,
      hostId: room.hostId,
      songSelectorId: room.songSelectorId || room.hostId,
      songProviderId: room.songProviderId || room.hostId,
      isPrivate: room.isPrivate,
      hasPassword: room.password.length > 0,
      maxPlayers: room.maxPlayers,
      noFail: room.noFail,
      allowSkins: room.allowSkins,
      disableModcharts: !!room.disableModcharts,
      notesOnly: !!room.notesOnly,
      turnCountdown: room.turnCountdown !== false,
      fairPlayLock: room.fairPlayLock !== false,
      disableShaders: (room.shadersPolicy || (room.disableShaders ? 'off' : 'on')) === 'off',
      shadersPolicy: room.shadersPolicy || (room.disableShaders ? 'off' : 'on'),
      sideMode: room.sideMode || 'auto',
      hasModchart: !!room.hasModchart,
      modchartInfo: room.modchartInfo || '',
      hostDisableNoteRGB: !!room.hostDisableNoteRGB,
      hostDisableNoteRGBPixel: !!room.hostDisableNoteRGBPixel,
      hostColorlessNotes: !!room.hostColorlessNotes,
      hostDisableSplashRGB: !!room.hostDisableSplashRGB,
      hostNoteColorScope: room.hostNoteColorScope || 'All',
      winCondition: room.winCondition || 'score',
      syncMode: room.syncMode,
      transferMode: room.transferMode === 'direct' ? 'direct' : 'link',
      streamOptimized: room.streamOptimized,
      streamOptExtreme: !!room.streamOptExtreme,
      inGame: room.inGame,
      song: room.song,
      songPath: room.songPath,
      diff: room.diff,
      diffList: room.diffList,
      modFolder: room.modFolder,
      modTitle: room.modTitle,
      weekName: room.weekName,
      isBaseSong: room.isBaseSong,
      isCodename: !!room.isCodename,
      isVSlice: !!room.isVSlice,
      voiceTrack: room.voiceTrack || '',
      portKeys: (room.portKeys >= 1 && room.portKeys <= 9) ? room.portKeys : 0,
      overchart: (room.overchart >= 1 && room.overchart <= 3) ? room.overchart : 0,
      manifestCount: room.manifest.length,
      manifestTotalBytes: room.manifestTotalBytes,
      members
    }
  };
}

function serializePublicRooms() {
  const list = [];
  for (const room of rooms.values()) {
    const host = room.members.get(room.hostId);
    let activePlayers = 0;
    let totalVisible = 0;
    for (const m of room.members.values()) {
      
      totalVisible++;
      if (!m.isSpectator) activePlayers++;
    }
    if (totalVisible === 0) continue;
    let hostAvatarHash = '';
    const hostIsAccount = !!(host && host.isAccount);
    if (hostIsAccount) {
      const hc = clients.get(host.id);
      const hLower = (hc && hc.accountLower) ? hc.accountLower : String(host.name || '').trim().toLowerCase();
      const hAcc = hLower ? accountStore.getAccount(hLower) : null;
      if (hAcc && hAcc.avatarHash) hostAvatarHash = hAcc.avatarHash;
    }
    list.push({
      id: room.id,
      name: room.name,
      hostName: host ? host.name : 'Host',
      hostIsAccount,
      hostAvatarHash,
      song: room.song || 'No song selected',
      modFolder: room.modFolder || '',
      playerCount: activePlayers,
      totalCount: totalVisible,
      maxPlayers: room.maxPlayers,
      inGame: room.inGame,
      hasPassword: room.password.length > 0,
      streamOptimized: room.streamOptimized,
      syncMode: room.syncMode,
      winCondition: room.winCondition || 'score',
      version: room.version || ''
    });
  }
  return list;
}

function pushSystemChat(room, text) {
  const msg = {
    t: 'chat',
    from: '',
    name: 'System',
    text: sanitizeText(text, 220),
    system: true,
    ts: Date.now()
  };
  room.chat.push(msg);
  if (room.chat.length > MAX_CHAT_HISTORY) room.chat.shift();
  broadcastRoom(room, msg);
}

function cancelTransfersForRoom(roomId, reason = 'cancelled') {
  clearRoomSeedWaiters(rooms.get(roomId));
  let removedActive = false;
  for (const [tid, tr] of transfers.entries()) {
    if (tr.roomId === roomId) {
      const host = clients.get(tr.hostId);
      const guest = clients.get(tr.guestId);
      if (!tr.queued) {
        if (host) sendJson(host.ws, { t: 'modCancel', transferId: tid, reason: (tr.isGuestSeed) ? 'silent_stop' : reason, silent: !!(tr.isGuestSeed) });
        if (guest) sendJson(guest.ws, { t: 'modCancel', transferId: tid, reason, silent: !true });
        if (true) removedActive = true;
      }
      removeFromTransferQueue(tid);
      transfers.delete(tid);
    }
  }
  if (removedActive) drainTransferQueue();
}

function cancelTransfersForClient(clientId, reason = 'disconnected') {
  const cObj = clients.get(clientId);
  if (cObj && cObj.roomId && rooms.has(cObj.roomId)) {
    const r = rooms.get(cObj.roomId);
    clearGuestSeedWaiter(r, clientId);
    if (r && r.verifiedSeeders && reason !== 'replaced') r.verifiedSeeders.delete(clientId);
  }
  let removedActive = false;
  const seedFallbacks = [];
  for (const [tid, tr] of transfers.entries()) {
    if (tr.hostId === clientId || tr.guestId === clientId) {
      if (tr.isGuestSeed && tr.hostId === clientId) {
        seedFallbacks.push(tr);
        continue;
      }
      if (!tr.queued) {
        const otherId = tr.hostId === clientId ? tr.guestId : tr.hostId;
        const other = clients.get(otherId);
        if (other) {
          const isToHostSilent = !!((tr.isGuestSeed) && otherId === tr.hostId);
          sendJson(other.ws, {
            t: 'modCancel',
            transferId: tid,
            reason: isToHostSilent ? 'silent_stop' : reason,
            silent: !!((tr.isGuestSeed && otherId === tr.hostId))
          });
        }
        if (true) removedActive = true;
      }
      removeFromTransferQueue(tid);
      transfers.delete(tid);
    }
  }
  for (const tr of seedFallbacks) {
    fallbackSeedTransferToHost(tr, 'seeder_disconnected');
  }
  if (removedActive) drainTransferQueue();
}

function clearMatchTimers(room) {
  if (room.readyTimer) {
    clearTimeout(room.readyTimer);
    room.readyTimer = null;
  }
  if (room.endTimer) {
    clearTimeout(room.endTimer);
    room.endTimer = null;
  }
}

function getActivePlayers(room) {
  const list = [];
  for (const m of room.members.values()) {
    if (!m.isSpectator ) list.push(m);
  }
  return list;
}

function checkAllPlayersReady(room) {
  if (!room.inGame || room.matchStarted) return;
  const active = getActivePlayers(room);
  if (active.length === 0) return;
  if (active.every((m) => m.ready || m.leftMatch)) {
    room.matchStarted = true;
    if (room.readyTimer) {
      clearTimeout(room.readyTimer);
      room.readyTimer = null;
    }
    // Schedule a unified future server timestamp with comfortable lead time
    // (> max one-way latency + jitter buffer) so every client launches its
    // countdown at the exact same server millisecond via NTP-filtered clocks.
    let maxHalfRtt = 0;
    for (const m of active) {
      if (m.leftMatch) continue;
      const half = Math.min(350, Math.max(0, (m.ping || 0) * 0.5));
      if (half > maxHalfRtt) maxHalfRtt = half;
    }
    const nowTs = Date.now();
    const leadMs = Math.max(850, Math.min(1500, Math.round(maxHalfRtt + 600)));
    const startAtServerMs = nowTs + leadMs;
    room.matchStartedAt = startAtServerMs;
    for (const [cid, m] of room.members) {
      if (m.leftMatch) continue;
      const c = clients.get(cid);
      if (!c || !c.ws || c.ws.readyState !== 1) continue;
      const myHalf = Math.min(350, Math.max(0, (m.ping || 0) * 0.5));
      const startDelayMs = Math.max(50, Math.round(leadMs - myHalf));
      sendJson(c.ws, {
        t: 'startSong',
        ts: nowTs,
        serverTs: nowTs,
        startAtServerMs,
        startDelayMs
      });
    }
  }
}

function finalizeMatch(room) {
  if (!room.inGame) return;
  clearMatchTimers(room);
  room.inGame = false;
  room.matchStarted = false;
  room.lastStartPayload = null;
  room.matchStartedAt = 0;
  setTimeout(() => notifyOutdatedClientsForServerUpdate(), 1200);

  assignRoomDisplayNames(room);
  const active = getActivePlayers(room);
  const results = active.map((m) => ({
    id: m.id,
    name: m.name,
    displayName: getMemberDisplayName(room, m),
    isAccount: !!m.isAccount,
    bfSide: m.bfSide,
    slotIndex: m.slotIndex,
    skin: m.skin || '',
    score: m.score || 0,
    misses: m.misses || 0,
    accuracy: typeof m.accuracy === 'number' ? m.accuracy : 0,
    sicks: m.sicks || 0,
    goods: m.goods || 0,
    bads: m.bads || 0,
    shits: m.shits || 0,
    maxCombo: m.maxCombo || 0,
    ratingFC: m.ratingFC || ''
  }));

  const winCond = room.winCondition || 'score';
  results.sort((a, b) => {
    const aLeft = a.ratingFC === 'Left' ? 1 : 0;
    const bLeft = b.ratingFC === 'Left' ? 1 : 0;
    if (aLeft !== bLeft) return aLeft - bLeft;
    if (winCond === 'accuracy') {
      if (Math.abs(b.accuracy - a.accuracy) > 0.001) return b.accuracy - a.accuracy;
      if (a.misses !== b.misses) return a.misses - b.misses;
      return b.score - a.score;
    }
    if (winCond === 'misses') {
      if (a.misses !== b.misses) return a.misses - b.misses;
      if (Math.abs(b.accuracy - a.accuracy) > 0.001) return b.accuracy - a.accuracy;
      return b.score - a.score;
    }
    if (b.score !== a.score) return b.score - a.score;
    if (Math.abs(b.accuracy - a.accuracy) > 0.001) return b.accuracy - a.accuracy;
    return a.misses - b.misses;
  });

  let bfTeamScore = 0;
  let dadTeamScore = 0;
  for (const r of results) {
    if (r.bfSide) bfTeamScore += r.score;
    else dadTeamScore += r.score;
  }

  const anyNotesPressedInResults = results.some((r) =>
    ((r.sicks || 0) + (r.goods || 0) + (r.bads || 0) + (r.shits || 0) + (r.misses || 0) > 0)
    || (r.score || 0) !== 0
    || (r.maxCombo || 0) > 0
  );
  const anyLeftInResults = results.some((r) => r.ratingFC === 'Left');
  const noContestZeroNotes = !anyNotesPressedInResults && anyLeftInResults;

  let winnerId = '';
  if (noContestZeroNotes) {
    winnerId = 'TIE';
  } else if (results.length >= 2) {
    const r0 = results[0];
    const r1 = results[1];
    let tied = false;
    if ((r0.ratingFC === 'Left') === (r1.ratingFC === 'Left')) {
      if (winCond === 'accuracy') {
        tied = Math.abs(r0.accuracy - r1.accuracy) <= 0.001 && r0.misses === r1.misses && r0.score === r1.score;
      } else if (winCond === 'misses') {
        tied = r0.misses === r1.misses && Math.abs(r0.accuracy - r1.accuracy) <= 0.001 && r0.score === r1.score;
      } else {
        tied = r0.score === r1.score && Math.abs(r0.accuracy - r1.accuracy) <= 0.001 && r0.misses === r1.misses;
      }
    }
    winnerId = tied ? 'TIE' : r0.id;
  } else if (results.length === 1) {
    winnerId = results[0].id;
  }

  if (results.length >= 2 && !noContestZeroNotes) {
    for (const r of results) {
      const c = clients.get(r.id);
      if (c && c.accountLower && r.ratingFC !== 'Left') {
        accountStore.recordMatchResult(c.accountLower, winnerId === r.id);
        pushFriendsStateToUser(c.accountLower);
      }
    }
  }

  for (const m of room.members.values()) {
    m.ready = false;
    m.ended = false;
    m.leftMatch = false;
    
    const mc = clients.get(m.id);
    if (mc && mc.accountLower) notifyFriendsOfUser(mc.accountLower);
  }

  const resSong = room.activeMatchSong || room.song;
  const resDiff = room.activeMatchDiff || room.diff;
  const resModFolder = (room.activeMatchModFolder !== undefined && room.activeMatchModFolder !== null) ? room.activeMatchModFolder : room.modFolder;
  const resWinCond = room.activeMatchWinCondition || winCond;
  room.activeMatchSong = '';
  room.activeMatchDiff = '';
  room.activeMatchModFolder = null;
  room.activeMatchWinCondition = '';

  broadcastRoom(room, {
    t: 'matchResults',
    song: resSong,
    diff: resDiff,
    modFolder: resModFolder,
    winCondition: resWinCond,
    winnerId,
    bfTeamScore,
    dadTeamScore,
    results
  });
  broadcastRoomState(room);
}

function checkAllPlayersEnded(room) {
  if (!room.inGame) return;
  const active = getActivePlayers(room);
  if (active.length === 0) {
    room.inGame = false;
    return;
  }
  const allEnded = active.every((m) => m.ended);
  const anyFinishedNormally = active.some((m) => m.ended && !m.leftMatch);
  if (allEnded) {
    finalizeMatch(room);
  } else if (!room.endTimer && anyFinishedNormally) {
    room.endTimer = setTimeout(() => {
      if (rooms.has(room.id) && room.inGame) {
        finalizeMatch(room);
      }
    }, END_GRACE_MS);
  }
}

function pickFallbackSongProvider(room, excludeId) {
  if (!room || !room.members) return '';
  if (room.hostId && room.hostId !== excludeId) {
    const hm = room.members.get(room.hostId);
    if (hm  && hm.modState === 'ready') return room.hostId;
  }
  for (const m of room.members.values()) {
    if (m && m.id !== excludeId  && !m.isSpectator && m.modState === 'ready') return m.id;
  }
  for (const m of room.members.values()) {
    if (m && m.id !== excludeId  && m.modState === 'ready') return m.id;
  }
  if (room.hostId && room.hostId !== excludeId && room.members.has(room.hostId)) {
    return room.hostId;
  }
  for (const m of room.members.values()) {
    if (m && m.id !== excludeId ) return m.id;
  }
  return '';
}

function leaveRoom(client, silent = false) {
  if (!client || !client.roomId) return;
  const room = rooms.get(client.roomId);
  client.roomId = null;
  cancelTransfersForClient(client.id, 'left');
  if (client.accountLower) notifyFriendsOfUser(client.accountLower);
  if (!room) return;

  const member = room.members.get(client.id);
  const wasStealth = !!(member && false);
  const wasHost = !wasStealth && (room.hostId === client.id);
  clearGuestSeedWaiter(room, client.id);
  if (room.verifiedSeeders) room.verifiedSeeders.delete(client.id);
  if (room.directHostOnlyGuests) room.directHostOnlyGuests.delete(client.id);
  if (room.peerSkins) room.peerSkins.delete(client.id);
  room.members.delete(client.id);

  let visibleCount = 0;
  for (const m of room.members.values()) {
    if (true) visibleCount++;
  }

  if (visibleCount === 0) {
    for (const [cid, m] of room.members) {
      if (m && false) {
        const sc = clients.get(cid);
        if (sc) {
          sc.roomId = null;
          sendJson(sc.ws, { t: 'leftRoom', reason: 'Room closed.' });
        }
      }
    }
    room.members.clear();
    clearMatchTimers(room);
    cancelTransfersForRoom(room.id, 'room_closed');
    rooms.delete(room.id);
    return;
  }

  if (wasStealth) {
    return;
  }

  if (wasHost) {
    cancelTransfersForRoom(room.id, 'host_changed');
    resetRoomSwarmState(room);
    let nextHost = null;
    if (room.inGame) {
      for (const m of room.members.values()) {
        if (!m.isSpectator && !m.leftMatch) {
          nextHost = m;
          break;
        }
      }
    }
    if (!nextHost) {
      for (const m of room.members.values()) {
        if (!m.isSpectator) {
          nextHost = m;
          break;
        }
      }
    }
    if (!nextHost) {
      nextHost = room.members.values().next().value;
      if (nextHost) nextHost.isSpectator = false;
    }
    if (nextHost) {
      const prevHostId = room.hostId;
      room.hostId = nextHost.id;
      nextHost.isHost = true;
      if (!room.songSelectorId || room.songSelectorId === prevHostId) {
        room.songSelectorId = nextHost.id;
      }
      pushSystemChat(room, `${getMemberDisplayName(room, nextHost)} is now the room host.`);
    }
  } else if (room.songSelectorId === client.id) {
    room.songSelectorId = room.hostId;
    pushSystemChat(room, 'Song Selector returned to Host.');
  }

  if (wasHost || room.songProviderId === client.id || !room.songProviderId || !room.members.has(room.songProviderId)) {
    const nextProviderId = pickFallbackSongProvider(room, client.id);
    if (nextProviderId) room.songProviderId = nextProviderId;
  }

  if (!silent && member) {
    pushSystemChat(room, `${getMemberDisplayName(room, member)} left the room.`);
  }

  if (room.inGame) {
    if (!room.matchStarted) {
      checkAllPlayersReady(room);
    } else {
      const active = getActivePlayers(room);
      if (active.length <= 1) {
        pushSystemChat(room, 'Player disconnected during match.');
      }
      checkAllPlayersEnded(room);
    }
  }

  broadcastRoomState(room);
}

function countVisibleRooms() {
  let cnt = 0;
  for (const room of rooms.values()) {
    for (const m of room.members.values()) {
      if (true) { cnt++; break; }
    }
  }
  return cnt;
}

function getUniqueOnlineCount() {
  // Count unique players: dedupe duplicate sockets per account and cap same-IP alt inflation to 2 (siblings/Wi-Fi safe)
  const ipCounts = new Map();
  const seenAccounts = new Set();
  const seenGuestIps = new Set();
  let total = 0;
  for (const c of clients.values()) {
    if (!c || !c.verified || !c.ws || c.ws.readyState !== 1) continue;
    const ipKey = c.ip || c.id;
    if (c.accountLower) {
      if (seenAccounts.has(c.accountLower)) continue;
      seenAccounts.add(c.accountLower);
      const cnt = (ipCounts.get(ipKey) || 0) + 1;
      ipCounts.set(ipKey, cnt);
      if (cnt <= 2) total++;
    } else {
      if (seenGuestIps.has(ipKey)) continue;
      seenGuestIps.add(ipKey);
      const cnt = (ipCounts.get(ipKey) || 0) + 1;
      ipCounts.set(ipKey, cnt);
      if (cnt <= 2) total++;
    }
  }
  return total;
}

let statsBroadcastTimer = null;
function scheduleServerStatsBroadcast() {
  if (statsBroadcastTimer) return;
  const delay = clients.size > 200 ? 3000 : 800;
  statsBroadcastTimer = setTimeout(() => {
    statsBroadcastTimer = null;
    const payload = JSON.stringify({
      t: 'serverStats',
      onlineCount: getUniqueOnlineCount(),
      roomCount: countVisibleRooms()
    });
    for (const c of clients.values()) {
      if (c && c.verified && c.ws && c.ws.readyState === 1) {
        try { c.ws.send(payload); } catch (_) {}
      }
    }
  }, delay);
}

function sendManifestToClient(room, client) {
  if (!room || !client || !room.song) return;
  sendJson(client.ws, {
    t: 'songManifest',
    song: room.song,
    songPath: room.songPath,
    diff: room.diff,
    diffList: room.diffList,
    modFolder: room.modFolder,
    modTitle: room.modTitle,
    weekName: room.weekName,
    isBaseSong: room.isBaseSong,
    isCodename: !!room.isCodename,
    isVSlice: !!room.isVSlice,
    voiceTrack: room.voiceTrack || '',
    syncMode: room.syncMode,
    streamOptimized: room.streamOptimized,
    streamOptExtreme: !!room.streamOptExtreme,
    totalBytes: room.manifestTotalBytes,
    mirrorUrl: room.mirrorUrl || '',
    mirrorDlUrl: room.mirrorDlUrl || '',
    chartHash: room.chartHash || '',
    files: room.manifest
  });
}



function sendRecoveryEmailHttps(toEmail, username, code) {
  return new Promise((resolve) => {
    const resendKey = String(process.env.RESEND_API_KEY || '').trim();
    const brevoKey = String(process.env.BREVO_API_KEY || '').trim();
    const fromRaw = String(process.env.EMAIL_FROM || 'Uli Online <onboarding@resend.dev>').trim();
    const subject = 'Uli Online — Password Recovery Code';
    const textBody = `Hi @${username},\n\nYour 6-digit password recovery code is:\n\n    ${code}\n\nThis code expires in 10 minutes. If you did not request this, you can safely ignore this email.`;
    const htmlBody = `<div style="font-family:system-ui,Segoe UI,Arial,sans-serif;max-width:460px;margin:0 auto;padding:24px;background:#121622;color:#f4f7fc;border-radius:16px">
      <h2 style="margin:0 0 12px;color:#60a5fa">Uli Online Password Recovery</h2>
      <p style="margin:0 0 16px;color:#cbd5e1">Hi <b>@${String(username).replace(/[<>&]/g, '')}</b>, use this 6-digit code to reset your password:</p>
      <div style="font-size:32px;letter-spacing:8px;font-weight:700;text-align:center;padding:16px;background:#1e2638;border-radius:12px;color:#ffffff">${code}</div>
      <p style="margin:16px 0 0;font-size:12px;color:#94a3b8">Expires in 10 minutes. If you didn't request this, ignore this email.</p>
    </div>`;

    let hostname = '';
    let reqPath = '';
    let headers = { 'Content-Type': 'application/json' };
    let bodyStr = '';

    if (resendKey) {
      hostname = 'api.resend.com';
      reqPath = '/emails';
      headers.Authorization = `Bearer ${resendKey}`;
      bodyStr = JSON.stringify({ from: fromRaw, to: [toEmail], subject, text: textBody, html: htmlBody });
    } else if (brevoKey) {
      const m = fromRaw.match(/^(.*?)<([^>]+)>$/);
      const sender = m ? { name: m[1].trim() || 'Uli Online', email: m[2].trim() } : { name: 'Uli Online', email: fromRaw };
      hostname = 'api.brevo.com';
      reqPath = '/v3/smtp/email';
      headers['api-key'] = brevoKey;
      bodyStr = JSON.stringify({ sender, to: [{ email: toEmail }], subject, textContent: textBody, htmlContent: htmlBody });
    } else {
      resolve({ ok: false, error: 'Email service is not configured on the server yet (set RESEND_API_KEY or BREVO_API_KEY).' });
      return;
    }

    headers['Content-Length'] = Buffer.byteLength(bodyStr);
    const req = https.request({ hostname, path: reqPath, method: 'POST', headers, timeout: 10000 }, (res) => {
      let data = '';
      res.on('data', (chunk) => { if (data.length < 2048) data += chunk; });
      res.on('end', () => {
        if (res.statusCode >= 200 && res.statusCode < 300) resolve({ ok: true });
        else resolve({ ok: false, error: `Email provider error (HTTP ${res.statusCode}).` });
      });
    });
    req.on('timeout', () => { try { req.destroy(); } catch (_) {} resolve({ ok: false, error: 'Email request timed out.' }); });
    req.on('error', () => resolve({ ok: false, error: 'Failed to reach email provider.' }));
    req.write(bodyStr);
    req.end();
  });
}

function handleJsonMessage(client, msg) {
  if (!msg || typeof msg.t !== 'string') return;
  if (!checkRateLimit(client, '_all', 240, 1000)) return;
  if (!client.verified && msg.t !== 'hello') return;

  switch (msg.t) {
    case 'hello': {
      const proto = parseInt(msg.protocol || '0', 10);
      if (proto !== PROTOCOL_VERSION) {
        sendJson(client.ws, {
          t: 'error',
          code: 'PROTOCOL_MISMATCH',
          message: `Protocol mismatch (client=${proto}, server=${PROTOCOL_VERSION}). Please update Ulisegas Engine.`
        });
        setTimeout(() => { try { client.ws.close(4000, 'Protocol mismatch'); } catch (_) {} }, 150);
        return;
      }
      const rawPlatform = sanitizeText(msg.platform || 'unknown', 16);
      const rawVersion = sanitizeText(msg.version || '', 24);
      const rawCommit = sanitizeText(msg.commit || '', 16).toLowerCase();
      const rawSourceHash = sanitizeText(msg.sourceHash || '', 64).toLowerCase();
      const rawSig = sanitizeText(msg.sig || '', 64).toLowerCase();

      const completeHandshake = () => {
        // 1. Optional cryptographic build signature / sourceHash proof (disabled so custom 5.2+ builds can connect)
        if (REQUIRE_BUILD_SIG) {
          const expectedSig = computeExpectedClientSig(rawVersion, rawCommit, rawSourceHash, rawPlatform);
          if (!rawCommit || !rawSourceHash || !rawSig || rawSig !== expectedSig) {
            sendJson(client.ws, {
              t: 'error',
              code: 'OUTDATED_VERSION',
              message: `Outdated or unverified build (${rawVersion || 'unknown'}). Only the latest official GitHub Release can connect to Ulisegas Online. Please update from the Main Menu.`
            });
            setTimeout(() => { try { client.ws.close(4001, 'Outdated or unverified build'); } catch (_) {} }, 150);
            return;
          }
        }

        // 2. Allow Uli Engine v5.6+ builds (hash verification disabled by default via REQUIRE_OFFICIAL_HASH=0)
        if ((process.env.REQUIRE_BUILD_SIG !== '0' && !isOfficialReleaseBuild(rawVersion, rawCommit, rawSourceHash, rawPlatform, rawSig) && !matchesDraftBetaAllowlist(rawVersion, rawCommit, rawSourceHash)) || (process.env.REQUIRE_BUILD_SIG === '0' && !isSupportedClientVersion(rawVersion))) {
          sendJson(client.ws, {
            t: 'error',
            code: 'OUTDATED_VERSION',
            message: `Update required! Only Uli Engine v5.6 or newer builds can connect to Ulisegas Online (your build: ${rawVersion || 'unknown'}). Please update from the Main Menu.`
          });
          setTimeout(() => { try { client.ws.close(4001, 'Outdated build (requires v5.6+)'); } catch (_) {} }, 800);
          return;
        }

        client.verified = true;
        if (client.helloTimer) {
          clearTimeout(client.helloTimer);
          client.helloTimer = null;
        }
        client.instanceId = sanitizeText(msg.instanceId || '', 32);
        if (client.instanceId.length >= 8) {
          for (const [oldId, oldClient] of clients.entries()) {
            if (oldId !== client.id && oldClient && !oldClient.cleaned && oldClient.instanceId === client.instanceId) {
              oldClient.cleaned = true;
              if (oldClient.helloTimer) {
                clearTimeout(oldClient.helloTimer);
                oldClient.helloTimer = null;
              }
              leaveRoom(oldClient, false);
              detachClientAccount(oldClient, true);
              clients.delete(oldId);
              const cur = ipConnections.get(oldClient.ip) || 0;
              if (cur <= 1) ipConnections.delete(oldClient.ip);
              else ipConnections.set(oldClient.ip, cur - 1);
              try { oldClient.ws.close(4009, 'Replaced by newer connection'); } catch (_) {}
              try { oldClient.ws.terminate(); } catch (_) {}
            }
          }
        }
        client.name = sanitizeGuestBaseName(msg.name, client.id);
        client.platform = rawPlatform;
        client.version = rawVersion;
        client.commit = rawCommit;
        client.sourceHash = rawSourceHash;
        client.skin = sanitizeText(msg.skin || '', 64);
        client.allowCharSwap = msg.allowCharSwap !== undefined ? !!msg.allowCharSwap : true;
        client.muteSingSounds = !!msg.muteSingSounds;
        client.supportsBgSync = !!msg.bgSync;
        client.canSeed = (msg.canSeed === true && rawPlatform.toLowerCase() === 'windows');
        let authExpired = false;
        let authBanMsg = '';
        const rawAuthToken = typeof msg.authToken === 'string' ? msg.authToken.trim() : '';
        if (rawAuthToken.length >= 24) {
          const tokRes = accountStore.verifyTokenDetailed(rawAuthToken);
          if (tokRes.ok && tokRes.acc) {
            attachClientAccount(client, tokRes.acc, rawAuthToken);
          } else if (tokRes.banned) {
            authBanMsg = tokRes.reason ? `Account banned: ${tokRes.reason}` : 'Your account has been banned.';
          } else {
            authExpired = true;
          }
        }
        const curAcc = client.accountLower ? accountStore.getAccount(client.accountLower) : null;
        sendJson(client.ws, {
          t: 'welcome',
          id: client.id,
          name: client.name,
          protocol: PROTOCOL_VERSION,
          serverTime: Date.now(),
          onlineCount: getUniqueOnlineCount(),
          roomCount: countVisibleRooms(),
          account: curAcc ? accountStore.publicProfile(curAcc) : null,
          authExpired,
          maxManifestBytes: MAX_MANIFEST_TOTAL_BYTES,
          maxSingleFileBytes: MAX_SINGLE_FILE_BYTES
        });
        if (authBanMsg) {
          sendJson(client.ws, { t: 'authResult', ok: false, mode: 'token', banned: true, error: authBanMsg });
        }
        // Push active suggestions for this device immediately upon WS connect
        const helloDevId = sanitizeText(msg.deviceId || '', 64);
        const activeSuggs = accountStore.getActiveSuggestions(helloDevId);
        if (activeSuggs.length > 0) {
          sendJson(client.ws, { t: 'suggestionsSync', suggestions: activeSuggs });
        }
        if (curAcc) {
          sendJson(client.ws, buildFriendsPayload(curAcc));
        }
        scheduleServerStatsBroadcast();
      };

      // Only an officially signed build presenting a different version/commit/sourceHash triggers an uncached refresh
      // (cooldown-limited so nobody can spam GitHub API; shares in-flight promise so concurrent joins coalesce).
      const expectedSigPre = computeExpectedClientSig(rawVersion, rawCommit, rawSourceHash, rawPlatform);
      const hasValidSig = !!(rawCommit && rawSourceHash && rawSig && rawSig === expectedSigPre);
      const cachedVer = latestReleaseManifest ? String(latestReleaseManifest.displayVersion || latestReleaseManifest.version || '').trim() : '';
      const cachedTag = latestReleaseManifest ? String(latestReleaseManifest.version || latestReleaseManifest.tag || '').trim() : '';
      const cachedCommit = latestReleaseManifest && latestReleaseManifest.commit ? String(latestReleaseManifest.commit).toLowerCase() : '';
      const cachedHash = latestReleaseManifest && latestReleaseManifest.sourceHash ? String(latestReleaseManifest.sourceHash).toLowerCase() : '';
      const mismatchVsCache = !latestReleaseManifest
        || (rawVersion && cachedVer && rawVersion !== cachedVer && rawVersion !== cachedTag)
        || (rawCommit && cachedCommit && !rawCommit.startsWith(cachedCommit) && !cachedCommit.startsWith(rawCommit))
        || (rawSourceHash && cachedHash && rawSourceHash !== cachedHash);
      const isDraftBetaPre = matchesDraftBetaAllowlist(rawVersion, rawCommit, rawSourceHash);
      if (hasValidSig && !isDraftBetaPre && mismatchVsCache && (Date.now() - lastForcedManifestRefreshAt > FORCED_MANIFEST_COOLDOWN_MS || manifestFetchInFlight)) {
        refreshLatestReleaseManifest(true).finally(completeHandshake);
      } else {
        completeHandshake();
      }
      return;
    }

    case 'setName': {
      if (!checkRateLimit(client, 'profile', 10, 10000)) return;
      if (client.accountLower) return;
      const nm = sanitizeGuestBaseName(msg.name, client.id);
      if (nm.length > 0) {
        client.name = nm;
        if (client.roomId && rooms.has(client.roomId)) {
          const room = rooms.get(client.roomId);
          const m = room.members.get(client.id);
          if (m) {
            m.name = nm;
            broadcastRoomState(room);
          }
        }
      }
      return;
    }

    case 'setVoiceConsent': {
      if (!checkRateLimit(client, 'profile', 12, 10000)) return;
      const accepted = !!msg.accepted;
      client.voiceEnabled = accepted;
      if (client.accountLower) accountStore.updateVoiceConsent(client.accountLower, accepted);
      return;
    }

    case 'setSkin': {
      if (!checkRateLimit(client, 'profile', 12, 10000)) return;
      const sk = sanitizeText(msg.skin || '', 64);
      client.skin = sk;
      if (client.accountLower) accountStore.updateSkin(client.accountLower, sk);
      if (msg.allowCharSwap !== undefined) {
        client.allowCharSwap = !!msg.allowCharSwap;
      }
      if (msg.muteSingSounds !== undefined) {
        client.muteSingSounds = !!msg.muteSingSounds;
      }
      if (client.roomId && rooms.has(client.roomId)) {
        const room = rooms.get(client.roomId);
        const m = room.members.get(client.id);
        if (m) {
          m.skin = sk;
          if (room.peerSkins) room.peerSkins.delete(client.id);
          if (msg.allowCharSwap !== undefined) m.allowCharSwap = !!msg.allowCharSwap;
          if (msg.muteSingSounds !== undefined) m.muteSingSounds = !!msg.muteSingSounds;
          m.pickingSkin = false;
          broadcastRoomState(room);
        }
      }
      return;
    }

    case 'authRegister': {
      if (!checkRateLimit(client, 'auth', 6, 600000) || !checkIpRateLimit(client.ip, 'register', 5, 3600000)) {
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'register', error: 'Too many registration attempts. Please wait a bit.' });
        return;
      }
      const res = accountStore.register(msg.username, msg.password, client.skin);
      if (!res.ok) {
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'register', error: res.error || 'Could not create account.' });
        return;
      }
      attachClientAccount(client, res.account, res.token);
      sendJson(client.ws, { t: 'authResult', ok: true, mode: 'register', token: res.token, account: res.profile });
      sendJson(client.ws, buildFriendsPayload(res.account));
      return;
    }

    case 'authLogin': {
      if (!checkRateLimit(client, 'auth', 12, 600000) || !checkIpRateLimit(client.ip, 'login', 15, 600000)) {
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'login', error: 'Too many login attempts. Wait a few minutes.' });
        return;
      }
      const lockMs = getAccountLockoutRemainingMs(msg.username);
      if (lockMs > 0) {
        const mins = Math.max(1, Math.ceil(lockMs / 60000));
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'login', error: `Account temporarily locked. Try again in ${mins} min.` });
        return;
      }
      const res = accountStore.login(msg.username, msg.password);
      if (!res.ok) {
        recordAccountLoginFailure(msg.username);
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'login', error: res.error || 'Invalid credentials.' });
        return;
      }
      if (loginIpBan.banned && !false) {
        sendJson(client.ws, {
          t: 'authResult',
          ok: false,
          mode: 'login',
          banned: true,
          error: loginIpBan.reason ? `Network banned: ${loginIpBan.reason}` : 'Your network has been banned.'
        });
        return;
      }
      clearAccountLoginFailures(msg.username);
      attachClientAccount(client, res.account, res.token);
      sendJson(client.ws, { t: 'authResult', ok: true, mode: 'login', token: res.token, account: res.profile });
      sendJson(client.ws, buildFriendsPayload(res.account));
      return;
    }

    case 'authTokenLogin': {
      const rawTok = typeof msg.token === 'string' ? msg.token.trim() : '';
      const tokRes = accountStore.verifyTokenDetailed(rawTok);
      if (!tokRes.ok || !tokRes.acc) {
        sendJson(client.ws, {
          t: 'authResult',
          ok: false,
          mode: 'token',
          banned: !!tokRes.banned,
          error: tokRes.banned ? (tokRes.reason ? `Account banned: ${tokRes.reason}` : 'Your account has been banned.') : 'Session expired. Please sign in again.'
        });
        return;
      }
      if (tokIpBan.banned && !false) {
        sendJson(client.ws, {
          t: 'authResult',
          ok: false,
          mode: 'token',
          banned: true,
          error: tokIpBan.reason ? `Network banned: ${tokIpBan.reason}` : 'Your network has been banned.'
        });
        return;
      }
      attachClientAccount(client, tokRes.acc, rawTok);
      sendJson(client.ws, { t: 'authResult', ok: true, mode: 'token', token: rawTok, account: accountStore.selfProfile(tokRes.acc) });
      sendJson(client.ws, buildFriendsPayload(tokRes.acc));
      return;
    }

    case 'authLogout': {
      const tok = client.authToken || (typeof msg.token === 'string' ? msg.token.trim() : '');
      if (tok) accountStore.logoutToken(tok);
      detachClientAccount(client, true);
      const guestName = sanitizeText(msg.guestName || `Player${client.id.slice(0, 4)}`, 24) || `Player${client.id.slice(0, 4)}`;
      client.name = guestName;
      if (client.roomId && rooms.has(client.roomId)) {
        const room = rooms.get(client.roomId);
        const m = room.members.get(client.id);
        if (m) {
          m.name = guestName;
          broadcastRoomState(room);
        }
      }
      sendJson(client.ws, { t: 'authResult', ok: true, mode: 'logout', account: null });
      sendJson(client.ws, buildFriendsPayload(null));
      return;
    }

    case 'authChangePassword': {
      if (!checkRateLimit(client, 'auth', 6, 600000) || !checkIpRateLimit(client.ip, 'authPwd', 10, 600000)) {
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'changePassword', error: 'Too many attempts. Wait a few minutes.' });
        return;
      }
      if (!client.accountLower) {
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'changePassword', error: 'Sign in first to change your password.' });
        return;
      }
      const res = accountStore.changePassword(client.accountLower, msg.currentPassword, msg.newPassword);
      if (!res.ok) {
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'changePassword', error: res.error || 'Could not change password.' });
        return;
      }
      client.authToken = res.token || client.authToken;
      sendJson(client.ws, { t: 'authResult', ok: true, mode: 'changePassword', token: res.token, account: res.profile });
      return;
    }

    case 'authSetEmail': {
      if (!checkRateLimit(client, 'auth', 8, 600000) || !checkIpRateLimit(client.ip, 'authEmail', 12, 600000)) {
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'setEmail', error: 'Too many attempts. Wait a few minutes.' });
        return;
      }
      if (!client.accountLower) {
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'setEmail', error: 'Sign in first to update your recovery email.' });
        return;
      }
      const res = accountStore.setRecoveryEmail(client.accountLower, msg.email, msg.currentPassword);
      if (!res.ok) {
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'setEmail', error: res.error || 'Could not save recovery email.' });
        return;
      }
      sendJson(client.ws, { t: 'authResult', ok: true, mode: 'setEmail', account: res.profile });
      return;
    }

    case 'authRequestResetCode': {
      if (!checkRateLimit(client, 'resetReq', 4, 600000) || !checkIpRateLimit(client.ip, 'resetReq', 6, 600000)) {
        sendJson(client.ws, { t: 'resetCodeResult', ok: false, error: 'Too many recovery attempts. Wait a few minutes.' });
        return;
      }
      const res = accountStore.createPasswordResetCode(msg.identifier);
      if (!res.ok) {
        sendJson(client.ws, { t: 'resetCodeResult', ok: false, error: res.error || 'Could not send recovery code.' });
        return;
      }
      sendRecoveryEmailHttps(res.email, res.username, res.code).then((mailRes) => {
        if (mailRes.ok) {
          sendJson(client.ws, { t: 'resetCodeResult', ok: true, message: `6-digit code sent to ${res.emailMasked}. Check inbox/spam.` });
        } else {
          sendJson(client.ws, { t: 'resetCodeResult', ok: false, error: mailRes.error || 'Failed to send email.' });
        }
      });
      return;
    }

    case 'authResetPasswordWithCode': {
      if (!checkRateLimit(client, 'resetConfirm', 8, 600000) || !checkIpRateLimit(client.ip, 'resetConfirm', 12, 600000)) {
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'resetPassword', error: 'Too many attempts. Wait a few minutes.' });
        return;
      }
      const res = accountStore.confirmPasswordReset(msg.identifier, msg.code, msg.newPassword);
      if (!res.ok) {
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'resetPassword', error: res.error || 'Could not reset password.' });
        return;
      }
      client.accountLower = res.account.usernameLower;
      client.accountUsername = res.account.username;
      client.authToken = res.token || '';
      client.name = res.account.username;
      sendJson(client.ws, { t: 'authResult', ok: true, mode: 'resetPassword', token: res.token, account: res.profile });
      sendJson(client.ws, buildFriendsPayload(res.account.usernameLower));
      return;
    }

    case 'updateBio': {
      if (!checkRateLimit(client, 'bio', 10, 60000)) {
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'bio', error: 'Wait a moment before updating your bio again.' });
        return;
      }
      if (!client.accountLower) {
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'bio', error: 'Sign in first to save a profile description.' });
        return;
      }
      const res = accountStore.updateBio(client.accountLower, msg.bio);
      if (!res.ok) {
        sendJson(client.ws, { t: 'authResult', ok: false, mode: 'bio', error: res.error || 'Could not save bio.' });
        return;
      }
      sendJson(client.ws, { t: 'authResult', ok: true, mode: 'bio', account: res.profile });
      notifyFriendsOfUser(client.accountLower);
      return;
    }
    case 'uploadAvatar': {
      if (!checkRateLimit(client, 'avatar', 6, 300000)) {
        sendJson(client.ws, { t: 'avatarResult', ok: false, error: 'Too many photo uploads. Please wait a few minutes.' });
        return;
      }
      if (!client.accountLower) {
        sendJson(client.ws, { t: 'avatarResult', ok: false, error: 'Sign in first to set a profile photo.' });
        return;
      }
      const rawB64 = typeof msg.data === 'string' ? msg.data.trim() : '';
      if (!rawB64 || rawB64.length > 26000) {
        sendJson(client.ws, { t: 'avatarResult', ok: false, error: 'Image is too large (max 16 KB after compression).' });
        return;
      }
      let buf = null;
      try {
        buf = Buffer.from(rawB64, 'base64');
      } catch (_) {
        sendJson(client.ws, { t: 'avatarResult', ok: false, error: 'Invalid image encoding.' });
        return;
      }
      const imgCheck = accountStore.validateAvatarImageBytes(buf);
      if (!imgCheck.ok) {
        sendJson(client.ws, { t: 'avatarResult', ok: false, error: imgCheck.error || 'Invalid profile image.' });
        return;
      }
      const res = accountStore.submitAvatar(client.accountLower, buf, true);
      if (!res.ok) {
        sendJson(client.ws, { t: 'avatarResult', ok: false, error: res.error || 'Could not save profile photo.' });
        return;
      }
      broadcastUserAvatarChanged(client.accountLower, 'approved', 'Profile photo updated!');
      return;
    }

    case 'removeAvatar': {
      if (!checkRateLimit(client, 'avatar', 8, 60000)) return;
      if (!client.accountLower) {
        sendJson(client.ws, { t: 'avatarResult', ok: false, error: 'Sign in first.' });
        return;
      }
      const res = accountStore.removeAvatar(client.accountLower, false);
      if (!res.ok) {
        sendJson(client.ws, { t: 'avatarResult', ok: false, error: res.error || 'Could not remove photo.' });
        return;
      }
      broadcastUserAvatarChanged(client.accountLower, 'removed', 'Profile photo removed.');
      return;
    }

    case 'getProfile': {
      if (!checkRateLimit(client, 'profileLookup', 20, 30000)) return;
      const targetName = sanitizeText(String(msg.username || '').replace(/^@+/, ''), 20);
      const targetAcc = accountStore.getAccount(targetName);
      if (!targetAcc) {
        sendJson(client.ws, { t: 'userProfile', ok: false, error: 'Account not found.' });
        return;
      }
      const isSelfProf = !!(client.accountLower && client.accountLower === targetAcc.usernameLower);
      const prof = isSelfProf ? accountStore.selfProfile(targetAcc) : accountStore.publicProfile(targetAcc);
      const liveList = getOnlineClientsForUser(targetAcc.usernameLower);
      let status = 'offline';
      let roomId = '';
      let roomName = '';
      let hasPassword = false;
      let song = '';
      if (liveList.length > 0) {
        status = 'online';
        for (const lc of liveList) {
          if (lc.roomId && rooms.has(lc.roomId)) {
            const r = rooms.get(lc.roomId);
            const rm = r.members.get(lc.id);
            
            status = r.inGame ? 'ingame' : 'lobby';
            roomId = r.id;
            roomName = r.name || r.id;
            hasPassword = !!(r.password && r.password.length > 0);
            song = r.song || '';
            break;
          }
        }
      }
      const meAcc = client.accountLower ? accountStore.getAccount(client.accountLower) : null;
      const isFriend = !!(meAcc && Array.isArray(meAcc.friends) && meAcc.friends.includes(targetAcc.usernameLower));
      const hasPendingOut = !!(meAcc && Array.isArray(meAcc.outgoing) && meAcc.outgoing.some((r) => r.u === targetAcc.usernameLower));
      const hasPendingIn = !!(meAcc && Array.isArray(meAcc.incoming) && meAcc.incoming.some((r) => r.u === targetAcc.usernameLower));
      const pubRank = competitiveStore.getPlayerPublicRank(targetAcc.usernameLower);
      const lastSeenAt = Number(targetAcc.lastSeenAt) || 0;
      const lastSeenAgoSec = (status === 'offline' && lastSeenAt > 0)
        ? Math.max(0, Math.floor((Date.now() - lastSeenAt) / 1000))
        : 0;
      const role = false ? 'admin' : '';
      sendJson(client.ws, {
        t: 'userProfile',
        ok: true,
        profile: Object.assign({}, prof, {
          status, roomId, roomName, hasPassword, song, isFriend, hasPendingOut, hasPendingIn,
          globalRank: pubRank.globalRank || 0,
          globalFP: pubRank.globalFP || 0,
          avgAccuracy: pubRank.avgAccuracy || 0,
          role,
          banned: !!targetAcc.banned,
          lastSeenAt,
          lastSeenAgoSec
        })
      });
      return;
    }

    case 'reportUser': {
      // Strong multi-layer anti-abuse: 90s cooldown, 3/10min per socket, 6/hr per IP, + 30min per (reporter, target) dedupe
      if (!checkRateLimit(client, 'userReportCooldown', 1, 90000)) {
        sendJson(client.ws, { t: 'reportResult', ok: false, kind: 'user', message: 'Please wait ~1-2 minutes before sending another report.' });
        return;
      }
      if (!checkRateLimit(client, 'userReport', 3, 600000) || !checkIpRateLimit(client.ip, 'userReport', 6, 3600000)) {
        sendJson(client.ws, { t: 'reportResult', ok: false, kind: 'user', message: 'Too many user reports. Wait a bit before reporting again.' });
        return;
      }
      const rawTarget = sanitizeText(msg.target || '', 28);
      const cleanLower = rawTarget.toLowerCase().replace(/^[@~]+/, '');
      const reason = sanitizeText(msg.reason || '', 400);
      if (!cleanLower || reason.length < 4) {
        sendJson(client.ws, { t: 'reportResult', ok: false, kind: 'user', message: 'Enter a valid user and reason (min 4 chars).' });
        return;
      }
      if (client.accountLower && cleanLower === client.accountLower) {
        sendJson(client.ws, { t: 'reportResult', ok: false, kind: 'user', message: 'You cannot report yourself.' });
        return;
      }
      const reporterKey = client.accountLower || '' || client.id;
      const dedupeKey = reporterKey + '|' + cleanLower;
      const nowMs = Date.now();
      const prevRepTs = reportTargetCooldowns.get(dedupeKey) || 0;
      if (prevRepTs > 0 && (nowMs - prevRepTs) < 1800000) {
        sendJson(client.ws, { t: 'reportResult', ok: false, kind: 'user', message: 'You already reported this player recently. Wait 30 min before reporting them again.' });
        return;
      }
      reportTargetCooldowns.set(dedupeKey, nowMs);
      if (reportTargetCooldowns.size > 600) {
        for (const [k, ts] of reportTargetCooldowns.entries()) {
          if (nowMs - ts >= 1800000) reportTargetCooldowns.delete(k);
        }
      }

      const tAcc = accountStore.getAccount(cleanLower);
      const room = client.roomId && rooms.has(client.roomId) ? rooms.get(client.roomId) : null;

      // Verify target peer in the same room (for accurate skin + IP tracking + anti-forged evidence!)
      let targetClient = null;
      const reqPeerId = sanitizeText(msg.targetPeerId || '', 32);
      if (room && room.members) {
        if (reqPeerId && room.members.has(reqPeerId)) {
          const cand = clients.get(reqPeerId);
          if (cand && cand.id !== client.id) targetClient = cand;
        }
        if (!targetClient) {
          for (const mid of room.members.keys()) {
            const cand = clients.get(mid);
            if (!cand || cand.id === client.id) continue;
            const cName = String(cand.accountLower || cand.name || '').toLowerCase();
            if (cName === cleanLower) {
              targetClient = cand;
              break;
            }
          }
        }
      }

      const reportedSkin = targetClient && targetClient.skin
        ? sanitizeText(targetClient.skin, 64)
        : sanitizeText(msg.targetSkin || '', 64);
      const targetIpHash = targetClient && targetClient.ip
        ? ''
        : '';

      // Only accept Extreme-compressed skin evidence when target is genuinely in the reporter's room with a custom skin
      const reportedSkinLow = reportedSkin.toLowerCase();
      const isCustomSkinReport = reportedSkinLow.length > 0 && reportedSkinLow !== 'bf' && reportedSkinLow !== 'default';
      let skinEvidenceHash = '';
      const rawEvB64 = typeof msg.skinEvidenceB64 === 'string' ? msg.skinEvidenceB64.trim() : '';
      if (rawEvB64.length > 80 && rawEvB64.length <= 68000 && targetClient && targetClient.skin && targetClient.skin.trim().length > 0) {
        try {
          const evBuf = Buffer.from(rawEvB64, 'base64');
          const savedEv = null;
          if (savedEv && savedEv.ok && savedEv.hash) {
            skinEvidenceHash = savedEv.hash;
          }
        } catch (_) {}
      }
      if (isCustomSkinReport && !skinEvidenceHash) {
        sendJson(client.ws, {
          t: 'reportResult',
          ok: false,
          kind: 'user',
          message: 'Skin image could not be attached. Wait for the skin to finish loading and try again.'
        });
        return;
      }

      accountStore.addUserReport({
        id: 'ur_' + makeId(8),
        reporter: client.accountUsername ? ('@' + client.accountUsername) : ('~' + client.name),
        reporterLower: client.accountLower || '',
        target: tAcc ? ('@' + tAcc.username) : rawTarget,
        targetLower: tAcc ? tAcc.usernameLower : cleanLower,
        targetSkin: reportedSkin,
        skinEvidenceHash,
        targetIpHash,
        reason,
        roomId: room ? room.id : '',
        roomName: room ? room.name : ''
      });
      sendJson(client.ws, {
        t: 'reportResult',
        ok: true,
        kind: 'user',
        message: skinEvidenceHash
          ? 'Report + compressed skin evidence sent. Thank you!'
          : 'Report sent. Thank you for helping keep Uli Online safe!'
      });
      return;
    }

    case 'submitBugReport': {
      const limitErr = checkBugReportRateLimit(client.ip);
      if (limitErr) {
        sendJson(client.ws, { t: 'reportResult', ok: false, kind: 'bug', message: limitErr });
        return;
      }
      const comment = sanitizeText(msg.comment || '', 500);
      const details = String(msg.details || msg.crashLog || '').slice(0, 6000).trim();
      if (comment.length < 4 && details.length < 4) {
        sendJson(client.ws, { t: 'reportResult', ok: false, kind: 'bug', message: 'Please describe the bug (min 4 chars).' });
        return;
      }
      const savedBug = accountStore.addBugReport({
        id: 'br_' + makeId(8),
        reporter: client.accountUsername ? ('@' + client.accountUsername) : ('~' + client.name),
        version: sanitizeText(msg.version || client.version || 'unknown', 40),
        platform: sanitizeText(msg.platform || client.platform || 'unknown', 64),
        kind: sanitizeText(msg.kind || 'bug', 24),
        comment,
        crashLog: details
      });
      if (savedBug) {
        bugReports.unshift(savedBug);
        if (bugReports.length > 100) bugReports.pop();
      }
      sendJson(client.ws, { t: 'reportResult', ok: true, kind: 'bug', message: 'Bug report received. Thank you!' });
      return;
    }

    case 'suggestionReply': {
      if (!checkRateLimit(client, 'suggestionReply', 10, 60000)) return;
      const sgId = sanitizeText(msg.suggestionId || '', 48);
      const devId = sanitizeText(msg.deviceId || '', 64);
      const text = sanitizeText(msg.text || '', 240);
      const author = client.accountUsername ? ('@' + client.accountUsername) : (client.name || 'Guest');
      const plat = sanitizeText(msg.platform || client.platform || 'Unknown', 20);
      const res = accountStore.submitSuggestionReply(sgId, devId, author, plat, text);
      sendJson(client.ws, {
        t: 'suggestionReplyAck',
        ok: !!res.ok,
        suggestionId: sgId,
        alreadyAnswered: !!res.alreadyAnswered,
        error: res.error || ''
      });
      return;
    }

    case 'friendsList': {
      const acc = client.accountLower ? accountStore.getAccount(client.accountLower) : null;
      sendJson(client.ws, buildFriendsPayload(acc));
      return;
    }

    case 'friendAdd': {
      if (!checkRateLimit(client, 'friends', 15, 60000)) return;
      if (!client.accountLower) {
        sendJson(client.ws, { t: 'friendNotice', ok: false, message: 'Sign in first to add friends.' });
        return;
      }
      const res = accountStore.addFriend(client.accountLower, msg.username);
      if (!res.ok) {
        sendJson(client.ws, { t: 'friendNotice', ok: false, message: res.error || 'Could not add friend.' });
        return;
      }
      pushFriendsStateToUser(client.accountLower);
      if (res.target) pushFriendsStateToUser(res.target.usernameLower);
      sendJson(client.ws, {
        t: 'friendNotice',
        ok: true,
        message: res.accepted
          ? `${res.target.username} is now your friend!`
          : `Friend request sent to ${res.target.username}.`
      });
      return;
    }

    case 'friendAccept': {
      if (!client.accountLower) return;
      const res = accountStore.acceptFriend(client.accountLower, msg.username);
      if (!res.ok) {
        sendJson(client.ws, { t: 'friendNotice', ok: false, message: res.error || 'Could not accept request.' });
        return;
      }
      pushFriendsStateToUser(client.accountLower);
      if (res.target) pushFriendsStateToUser(res.target.usernameLower);
      sendJson(client.ws, { t: 'friendNotice', ok: true, message: `${res.target.username} added to your friends!` });
      return;
    }

    case 'friendDecline': {
      if (!client.accountLower) return;
      const res = accountStore.declineFriend(client.accountLower, msg.username);
      if (!res.ok) return;
      pushFriendsStateToUser(client.accountLower);
      if (res.target) pushFriendsStateToUser(res.target.usernameLower);
      return;
    }

    case 'friendRemove': {
      if (!client.accountLower) return;
      const res = accountStore.removeFriend(client.accountLower, msg.username);
      if (!res.ok) return;
      pushFriendsStateToUser(client.accountLower);
      if (res.target) pushFriendsStateToUser(res.target.usernameLower);
      sendJson(client.ws, { t: 'friendNotice', ok: true, message: 'Friend removed.' });
      return;
    }

    case 'friendInvite': {
      if (!checkRateLimit(client, 'invite', 10, 30000)) return;
      if (!client.accountLower) {
        sendJson(client.ws, { t: 'friendNotice', ok: false, message: 'Sign in first to invite friends.' });
        return;
      }
      if (!client.roomId || !rooms.has(client.roomId)) {
        sendJson(client.ws, { t: 'friendNotice', ok: false, message: 'Join or create a room first.' });
        return;
      }
      const me = accountStore.getAccount(client.accountLower);
      const target = accountStore.getAccount(msg.username);
      if (!me || !target || !me.friends.includes(target.usernameLower)) {
        sendJson(client.ws, { t: 'friendNotice', ok: false, message: 'That user is not in your friends list.' });
        return;
      }
      const liveTargets = getOnlineClientsForUser(target.usernameLower);
      if (liveTargets.length === 0) {
        sendJson(client.ws, { t: 'friendNotice', ok: false, message: `${target.username} is offline.` });
        return;
      }
      const room = rooms.get(client.roomId);
      const activeForInvite = getActivePlayers(room);
      if (activeForInvite.length >= room.maxPlayers) {
        sendJson(client.ws, { t: 'friendNotice', ok: false, message: `Room is full (${activeForInvite.length}/${room.maxPlayers}).` });
        return;
      }
      const invPayload = {
        t: 'roomInvite',
        from: me.username,
        roomId: room.id,
        roomName: room.name || room.id,
        password: room.password || '',
        song: room.song || '',
        diff: room.diff || ''
      };
      for (const tc of liveTargets) {
        sendJson(tc.ws, invPayload);
      }
      sendJson(client.ws, { t: 'friendNotice', ok: true, message: `Invited ${target.username} to the room!` });
      return;
    }

    case 'skinPicking': {
      if (client.roomId && rooms.has(client.roomId)) {
        const room = rooms.get(client.roomId);
        const m = room.members.get(client.id);
        if (m) {
          m.pickingSkin = !!msg.picking;
          broadcastRoomState(room);
        }
      }
      return;
    }

    case 'ping': {
      const serverTs = Date.now();
      const pingMs = typeof msg.lastPing === 'number' && msg.lastPing >= 0 ? Math.min(9999, Math.round(msg.lastPing)) : null;
      if (pingMs !== null && client.roomId && rooms.has(client.roomId)) {
        const room = rooms.get(client.roomId);
        const m = room.members.get(client.id);
        if (m && Math.abs(m.ping - pingMs) >= 4) {
          m.ping = pingMs;
          broadcastRoom(room, { t: 'pingUpdate', id: client.id, ping: pingMs });
        }
      }
      sendJson(client.ws, {
        t: 'pong',
        ts: msg.ts || serverTs,
        clientTs: typeof msg.clientTs === 'number' ? msg.clientTs : (typeof msg.ts === 'number' ? msg.ts : serverTs),
        serverTs,
        onlineCount: getUniqueOnlineCount(),
        roomCount: rooms.size
      });
      return;
    }

    case 'listRooms': {
      if (!checkRateLimit(client, 'listRooms', 10, 10000)) return;
      sendJson(client.ws, { t: 'roomList', rooms: serializePublicRooms(), onlineCount: getUniqueOnlineCount(), roomCount: countVisibleRooms() });
      return;
    }

    case 'createRoom': {
      if (!checkRateLimit(client, 'createRoom', 4, 60000)) {
        sendJson(client.ws, { t: 'error', code: 'RATE_LIMIT', message: 'Please wait a moment before creating another room.' });
        return;
      }
      if (rooms.size >= MAX_GLOBAL_ROOMS) {
        sendJson(client.ws, { t: 'error', code: 'SERVER_FULL', message: 'Server room limit reached. Please try again shortly.' });
        return;
      }
      const roomName = sanitizeText(msg.roomName || `${client.name}'s Room`, 36) || `${client.name}'s Room`;
      const normRoomName = roomName.trim().toLowerCase();
      for (const existing of rooms.values()) {
        if (existing && typeof existing.name === 'string' && existing.name.trim().toLowerCase() === normRoomName) {
          sendJson(client.ws, { t: 'error', code: 'ROOM_NAME_TAKEN', message: 'A room with that name already exists! Choose another name.' });
          return;
        }
      }
      leaveRoom(client, true);
      const roomId = makeRoomCode();
      const password = sanitizeText(msg.password || '', 24);
      const isPrivate = password.length > 0;
      const noFail = msg.noFail !== undefined ? !!msg.noFail : true;
      const allowSkins = msg.allowSkins !== undefined ? !!msg.allowSkins : true;
      const disableModcharts = !!msg.disableModcharts;
      const notesOnly = !!msg.notesOnly;
      const turnCountdown = msg.turnCountdown !== undefined ? !!msg.turnCountdown : true;
      const fairPlayLock = msg.fairPlayLock !== undefined ? !!msg.fairPlayLock : true;
      const rawShPol = typeof msg.shadersPolicy === 'string' ? msg.shadersPolicy.trim().toLowerCase() : '';
      const shadersPolicy = (rawShPol === 'on' || rawShPol === 'off' || rawShPol === 'user')
        ? rawShPol
        : (msg.disableShaders ? 'off' : 'on');
      const disableShaders = shadersPolicy === 'off';
      const hostDisableNoteRGB = !!msg.hostDisableNoteRGB;
      const hostDisableNoteRGBPixel = !!msg.hostDisableNoteRGBPixel;
      const hostColorlessNotes = !!msg.hostColorlessNotes;
      const hostDisableSplashRGB = !!msg.hostDisableSplashRGB;
      const hostNoteColorScope = (msg.hostNoteColorScope === 'Mods Only' || msg.hostNoteColorScope === 'Base Game Only') ? msg.hostNoteColorScope : 'All';
      const syncMode = msg.syncMode === 'full' ? 'full' : 'song';
      const transferMode = msg.transferMode === 'direct' ? 'direct' : 'link';
      const streamOptimized = !!msg.streamOptimized;
      const streamOptExtreme = streamOptimized && !!msg.streamOptExtreme;
      const winCondition = (msg.winCondition === 'accuracy' || msg.winCondition === 'misses') ? msg.winCondition : 'score';
      const reqMax = parseInt(msg.maxPlayers || String(MAX_ROOM_PLAYERS), 10);
      const maxPlayers = Math.max(2, Math.min(MAX_ROOM_PLAYERS, isNaN(reqMax) ? MAX_ROOM_PLAYERS : reqMax));

      const room = {
        id: roomId,
        name: roomName,
        version: normalizeVersionKey(client.version),
        hostId: client.id,
        songSelectorId: client.id,
        songProviderId: client.id,
        isPrivate,
        password,
        maxPlayers,
        noFail,
        allowSkins,
        disableModcharts,
        notesOnly,
        turnCountdown,
        fairPlayLock,
        disableShaders,
        shadersPolicy,
        sideMode: (msg.sideMode === 'bf' || msg.sideMode === 'dad') ? msg.sideMode : 'auto',
        hasModchart: false,
        modchartInfo: '',
        hostDisableNoteRGB,
        hostDisableNoteRGBPixel,
        hostColorlessNotes,
        hostDisableSplashRGB,
        hostNoteColorScope,
        winCondition,
        syncMode,
        transferMode,
        streamOptimized,
        streamOptExtreme,
        inGame: false,
        matchStarted: false,
        song: '',
        songPath: '',
        diff: 'Hard',
        diffList: ['Easy', 'Normal', 'Hard'],
        modFolder: '',
        modTitle: '',
        weekName: '',
        isBaseSong: true,
        voiceTrack: '',
        portKeys: 0,
        overchart: 0,
        manifest: [],
        manifestTotalBytes: 0,
        members: new Map(),
        bannedKeys: new Set(),
        verifiedSeeders: new Set(),
        directHostOnlyGuests: new Set(),
        seedWaiters: new Map(),
        chat: [],
        readyTimer: null,
        endTimer: null
      };

      room.members.set(client.id, {
        id: client.id,
        name: client.name,
        platform: client.platform,
        isHost: true,
        isSpectator: false,
        bfSide: true,
        slotIndex: 0,
        skin: client.skin || '',
        allowCharSwap: client.allowCharSwap !== false,
        muteSingSounds: !!client.muteSingSounds,
        pickingSkin: false,
        ping: 0,
        modState: 'ready',
        modPercent: 100,
        modMissingFiles: 0,
        modMissingBytes: 0,
        ready: false,
        lobbyReady: true,
        ended: false,
        leftMatch: false,
        score: 0,
        misses: 0,
        accuracy: 100,
        sicks: 0,
        goods: 0,
        bads: 0,
        shits: 0,
        maxCombo: 0,
        ratingFC: ''
      });

      rooms.set(roomId, room);
      client.roomId = roomId;
      if (client.accountLower) notifyFriendsOfUser(client.accountLower);
      sendJson(client.ws, { t: 'roomJoined', roomId, isHost: true });
      broadcastRoomState(room);
      pushSystemChat(room, `Room ${roomId} created (max ${maxPlayers} players). Share the code to invite friends!`);
      return;
    }

    case 'joinRoom': {
      const code = sanitizeText(msg.roomId || '', 16).toUpperCase();
      const room = rooms.get(code);
      if (!room) {
        sendJson(client.ws, { t: 'error', code: 'ROOM_NOT_FOUND', message: `Room "${code}" not found.` });
        return;
      }
      const roomVer = normalizeVersionKey(room.version);
      const clientVer = normalizeVersionKey(client.version);
      if (roomVer && clientVer && roomVer !== clientVer && !(isSupportedClientVersion(roomVer) && isSupportedClientVersion(clientVer))) {
        sendJson(client.ws, {
          t: 'error',
          code: 'VERSION_MISMATCH',
          message: `Version mismatch: this room is on ${formatVersionLabel(roomVer)}, but your game is on ${formatVersionLabel(clientVer)}.`
        });
        return;
      }
      if (room.password.length > 0 && sanitizeText(msg.password || '', 24) !== room.password) {
        sendJson(client.ws, { t: 'error', code: 'WRONG_PASSWORD', message: 'Incorrect room password.' });
        return;
      }
      if (room.inGame) {
        sendJson(client.ws, { t: 'error', code: 'MATCH_IN_PROGRESS', message: 'Match already in progress. Wait for it to finish.' });
        return;
      }
      if (room.bannedKeys) {
        const banUser = (client.username || client.name || '').trim().toLowerCase();
        const banIp = (client.ip || '').trim();
        if (room.bannedKeys.has('id:' + client.id)
          || (banUser.length > 0 && room.bannedKeys.has('u:' + banUser))
          || (banIp.length > 0 && room.bannedKeys.has('ip:' + banIp))) {
          sendJson(client.ws, { t: 'error', code: 'ROOM_BANNED', message: 'You are banned from this room.' });
          return;
        }
      }
      const myAcc = (client.accountLower || '').trim().toLowerCase();
      let sameIpCount = 0;
      for (const m of room.members.values()) {
        if (m.id === client.id) continue;
        const mClient = clients.get(m.id);
        if (myAcc.length > 0 && mClient && (mClient.accountLower || '').trim().toLowerCase() === myAcc) {
          sendJson(client.ws, { t: 'error', code: 'ALREADY_IN_ROOM', message: 'You are already in this room on another device.' });
          return;
        }
        if (client.ip && mClient && mClient.ip === client.ip) sameIpCount++;
      }
      if (client.ip && sameIpCount >= MAX_ROOM_PLAYERS_PER_IP) {
        sendJson(client.ws, { t: 'error', code: 'IP_ROOM_LIMIT', message: `Too many players from the same network in this room (max ${MAX_ROOM_PLAYERS_PER_IP}).` });
        return;
      }

      const activeBeforeJoin = getActivePlayers(room);
      if (activeBeforeJoin.length >= room.maxPlayers) {
        sendJson(client.ws, { t: 'error', code: 'ROOM_FULL', message: `Room is full (${activeBeforeJoin.length}/${room.maxPlayers}).` });
        return;
      }

      leaveRoom(client, true);

      const active = getActivePlayers(room);
      if (active.length >= room.maxPlayers) {
        sendJson(client.ws, { t: 'error', code: 'ROOM_FULL', message: `Room is full (${active.length}/${room.maxPlayers}).` });
        return;
      }
      const isSpectator = false;
      let bfSide = false;
      if (!isSpectator) {
        let bfCount = 0;
        let dadCount = 0;
        for (const m of active) {
          if (m.bfSide) bfCount++;
          else dadCount++;
        }
        bfSide = (room.sideMode === 'bf') ? true : ((room.sideMode === 'dad') ? false : (bfCount < dadCount));
      }

      room.members.set(client.id, {
        id: client.id,
        name: client.name,
        platform: client.platform,
        isHost: false,
        isSpectator,
        bfSide,
        slotIndex: 0,
        skin: client.skin || '',
        allowCharSwap: client.allowCharSwap !== false,
        muteSingSounds: !!client.muteSingSounds,
        pickingSkin: false,
        ping: 0,
        modState: room.song ? 'checking' : 'ready',
        modPercent: room.song ? 0 : 100,
        modMissingFiles: 0,
        modMissingBytes: 0,
        ready: false,
        lobbyReady: true,
        ended: false,
        leftMatch: false,
        score: 0,
        misses: 0,
        accuracy: 100,
        sicks: 0,
        goods: 0,
        bads: 0,
        shits: 0,
        maxCombo: 0,
        ratingFC: ''
      });

      if (!room.songProviderId || !room.members.has(room.songProviderId) || room.songProviderId === client.id) {
        const fbProvider = pickFallbackSongProvider(room, client.id);
        if (fbProvider) room.songProviderId = fbProvider;
      }

      client.roomId = room.id;
      if (client.accountLower) notifyFriendsOfUser(client.accountLower);
      sendJson(client.ws, { t: 'roomJoined', roomId: room.id, isHost: false });
      for (const oldChat of room.chat) {
        sendJson(client.ws, oldChat);
      }
      broadcastRoomState(room);
      const joinedMember = room.members.get(client.id);
      pushSystemChat(room, `${getMemberDisplayName(room, joinedMember)} joined the room${isSpectator ? ' as spectator' : ''}.`);
      if (room.song) {
        sendManifestToClient(room, client);
      }
      if (room.peerSkins && room.peerSkins.size > 0 && room.allowSkins !== false) {
        for (const pkg of room.peerSkins.values()) {
          if (pkg && pkg.ownerId !== client.id) {
            sendJson(client.ws, {
              t: 'peerSkinAvailable',
              ownerId: pkg.ownerId,
              skin: pkg.skin,
              skinKey: pkg.skinKey,
              files: pkg.files
            });
          }
        }
      }
      return;
    }

    case 'leaveRoom': {
      leaveRoom(client, false);
      sendJson(client.ws, { t: 'leftRoom' });
      return;
    }

    case 'chat': {
      if (!checkRateLimit(client, 'chat', 5, 5000)) {
        sendJson(client.ws, { t: 'error', code: 'RATE_LIMIT', message: 'Chat rate limit reached. Slow down!' });
        return;
      }
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      const rawChat = sanitizeText(msg.text || '', 1600);
      const chatWords = rawChat ? rawChat.split(/\s+/).filter(Boolean) : [];
      const text = chatWords.length > 200 ? chatWords.slice(0, 200).join(' ').slice(0, 1600) : rawChat;
      if (!text) return;
      assignRoomDisplayNames(room);
      const chatMember = room.members.get(client.id);
      const chatObj = {
        t: 'chat',
        from: client.id,
        name: chatMember ? chatMember.name : client.name,
        displayName: getMemberDisplayName(room, chatMember || { id: client.id, name: client.name, isAccount: !!client.accountLower }),
        isAccount: !!(chatMember ? chatMember.isAccount : client.accountLower),
        text,
        system: false,
        ts: Date.now()
      };
      if (false) {
        chatObj.color = '#FFF59D';
      }
      room.chat.push(chatObj);
      if (room.chat.length > MAX_CHAT_HISTORY) room.chat.shift();
      broadcastRoom(room, chatObj);
      return;
    }

    case 'swapSide': {
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (room.inGame) return;
      if (room.sideMode === 'bf' || room.sideMode === 'dad') return;
      const me = room.members.get(client.id);
      if (!me || me.isSpectator) return;

      // Independent side selection: move ONLY the requesting player, never force-swapping another player!
      me.bfSide = !me.bfSide;
      reassignSlots(room);
      broadcastRoomState(room);
      return;
    }

    case 'updateRoom': {
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (room.hostId !== client.id || room.inGame) return;
      if (typeof msg.isPrivate === 'boolean') room.isPrivate = msg.isPrivate;
      if (typeof msg.noFail === 'boolean') room.noFail = msg.noFail;
      if (typeof msg.allowSkins === 'boolean') room.allowSkins = msg.allowSkins;
      if (typeof msg.disableModcharts === 'boolean') room.disableModcharts = msg.disableModcharts;
      if (typeof msg.notesOnly === 'boolean') room.notesOnly = msg.notesOnly;
      if (msg.transferMode === 'direct' || msg.transferMode === 'link') room.transferMode = msg.transferMode;
      if (typeof msg.turnCountdown === 'boolean') room.turnCountdown = msg.turnCountdown;
      if (typeof msg.fairPlayLock === 'boolean') room.fairPlayLock = msg.fairPlayLock;
      if (typeof msg.shadersPolicy === 'string') {
        const sp = msg.shadersPolicy.trim().toLowerCase();
        if (sp === 'user' || sp === 'on' || sp === 'off') {
          room.shadersPolicy = sp;
          room.disableShaders = (sp === 'off');
        }
      } else if (typeof msg.disableShaders === 'boolean') {
        room.disableShaders = msg.disableShaders;
        room.shadersPolicy = msg.disableShaders ? 'off' : 'on';
      }
      if (msg.sideMode === 'auto' || msg.sideMode === 'bf' || msg.sideMode === 'dad') {
        room.sideMode = msg.sideMode;
        enforceRoomSideMode(room);
      }
      if (typeof msg.hostDisableNoteRGB === 'boolean') room.hostDisableNoteRGB = msg.hostDisableNoteRGB;
      if (typeof msg.hostDisableNoteRGBPixel === 'boolean') room.hostDisableNoteRGBPixel = msg.hostDisableNoteRGBPixel;
      if (typeof msg.hostColorlessNotes === 'boolean') room.hostColorlessNotes = msg.hostColorlessNotes;
      if (typeof msg.hostDisableSplashRGB === 'boolean') room.hostDisableSplashRGB = msg.hostDisableSplashRGB;
      if (msg.hostNoteColorScope === 'All' || msg.hostNoteColorScope === 'Mods Only' || msg.hostNoteColorScope === 'Base Game Only') {
        room.hostNoteColorScope = msg.hostNoteColorScope;
      }
      const hostOwnsOverchart = (!room.songProviderId || room.songProviderId === client.id)
        && (!room.songSelectorId || room.songSelectorId === client.id);
      if (hostOwnsOverchart && typeof msg.overchart === 'number' && isFinite(msg.overchart)) {
        const rawOcStart = Math.round(msg.overchart);
        room.overchart = (rawOcStart >= 1 && rawOcStart <= 3) ? rawOcStart : 0;
      }
      const prevTransferMode = `${room.syncMode}|${room.streamOptimized ? 1 : 0}|${room.streamOptExtreme ? 1 : 0}`;
      if (typeof msg.streamOptimized === 'boolean') room.streamOptimized = msg.streamOptimized;
      if (typeof msg.streamOptExtreme === 'boolean') room.streamOptExtreme = room.streamOptimized && msg.streamOptExtreme;
      if (!room.streamOptimized) room.streamOptExtreme = false;
      if (msg.syncMode === 'full' || msg.syncMode === 'song') room.syncMode = msg.syncMode;
      const nextTransferMode = `${room.syncMode}|${room.streamOptimized ? 1 : 0}|${room.streamOptExtreme ? 1 : 0}`;
      if (prevTransferMode !== nextTransferMode) {
        cancelTransfersForRoom(room.id, 'settings_changed');
        resetRoomSwarmState(room);
      }
      if (msg.winCondition === 'score' || msg.winCondition === 'accuracy' || msg.winCondition === 'misses') {
        room.winCondition = msg.winCondition;
      }
      if (typeof msg.maxPlayers === 'number') {
        room.maxPlayers = Math.max(2, Math.min(MAX_ROOM_PLAYERS, Math.round(msg.maxPlayers)));
      }
      if (typeof msg.roomName === 'string') {
        const nm = sanitizeText(msg.roomName, 36);
        if (nm) room.name = nm;
      }
      if (typeof msg.password === 'string') {
        const nextPass = sanitizeText(msg.password, 24);
        room.isPrivate = nextPass.length > 0;
        if (nextPass !== room.password) {
          const hadPass = room.password.length > 0;
          room.password = nextPass;
          if (nextPass.length > 0) {
            pushSystemChat(room, hadPass ? 'Host updated the room password.' : 'Host set a room password.');
          } else if (hadPass) {
            pushSystemChat(room, 'Host removed the room password (room is now open).');
          }
        }
      }
      broadcastRoomState(room);
      return;
    }

    case 'setSongSelector': {
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (room.hostId !== client.id || room.inGame) return;
      const targetId = sanitizeText(msg.targetId || '', 32);
      if (!targetId || targetId === room.hostId || targetId === room.songSelectorId) {
        room.songSelectorId = room.hostId;
        pushSystemChat(room, `${client.name} reclaimed Song Selector.`);
      } else {
        const target = room.members.get(targetId);
        if (!target || target.isSpectator) return;
        room.songSelectorId = target.id;
        pushSystemChat(room, `${client.name} gave Song Picker to ${target.name}.`);
      }
      broadcastRoomState(room);
      return;
    }

    case 'transferHost': {
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (room.hostId !== client.id || room.inGame) return;
      const targetId = sanitizeText(msg.targetId || '', 32);
      if (!targetId || targetId === room.hostId) return;
      const target = room.members.get(targetId);
      if (!target || target.isSpectator) return;
      const prevHost = room.members.get(room.hostId);
      if (prevHost) prevHost.isHost = false;
      target.isHost = true;
      const wasHostSelector = (room.songSelectorId === room.hostId);
      room.hostId = target.id;
      if (wasHostSelector) room.songSelectorId = target.id;
      pushSystemChat(room, `${client.name} transferred Host to ${target.name}.`);
      broadcastRoomState(room);
      return;
    }

    case 'kickPlayer': {
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (room.hostId !== client.id) return;
      if (room.inGame) {
        sendJson(client.ws, { t: 'error', code: 'MATCH_IN_PROGRESS', message: 'Cannot kick players during an active match.' });
        return;
      }
      const targetId = sanitizeText(msg.targetId || '', 32);
      if (!targetId || targetId === client.id) return;
      const targetMember = room.members.get(targetId);
      const targetClient = clients.get(targetId);
      if (!targetMember) return;
      const targetName = targetMember.name;

      cancelTransfersForClient(targetId, 'kicked');
      if (room.peerSkins) room.peerSkins.delete(targetId);
      room.members.delete(targetId);
      if (targetClient) {
        targetClient.roomId = null;
        sendJson(targetClient.ws, { t: 'kicked', reason: `You were kicked from the room by ${client.name}.` });
      }
      if (room.songSelectorId === targetId) {
        room.songSelectorId = room.hostId;
      }
      pushSystemChat(room, `${targetName} was kicked by ${client.name}.`);
      broadcastRoomState(room);
      return;
    }

    case 'banPlayer': {
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (room.hostId !== client.id) return;
      if (room.inGame) {
        sendJson(client.ws, { t: 'error', code: 'MATCH_IN_PROGRESS', message: 'Cannot ban players during an active match.' });
        return;
      }
      const targetId = sanitizeText(msg.targetId || '', 32);
      if (!targetId || targetId === client.id) return;
      const targetMember = room.members.get(targetId);
      const targetClient = clients.get(targetId);
      if (!targetMember) return;
      const targetName = targetMember.name;
      if (!room.bannedKeys) room.bannedKeys = new Set();
      room.bannedKeys.add('id:' + targetId);
      const tUser = ((targetClient && targetClient.username) || targetMember.name || '').trim().toLowerCase();
      if (tUser.length > 0) room.bannedKeys.add('u:' + tUser);
      if (targetClient && targetClient.ip) room.bannedKeys.add('ip:' + String(targetClient.ip).trim());

      cancelTransfersForClient(targetId, 'banned');
      if (room.peerSkins) room.peerSkins.delete(targetId);
      room.members.delete(targetId);
      if (targetClient) {
        targetClient.roomId = null;
        sendJson(targetClient.ws, { t: 'kicked', banned: true, reason: `You were banned from this room by ${client.name}.` });
      }
      if (room.songSelectorId === targetId) {
        room.songSelectorId = room.hostId;
      }
      pushSystemChat(room, `${targetName} was banned from the room by ${client.name}.`);
      broadcastRoomState(room);
      return;
    }

    case 'setLobbyReady': {
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (room.inGame) return;
      const m = room.members.get(client.id);
      if (!m || m.isSpectator) return;
      m.lobbyReady = !!msg.ready;
      broadcastRoomState(room);
      return;
    }

    case 'lobbyPose': {
      if (!checkRateLimit(client, 'lobbyPose', 36, 3000)) return;
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (room.inGame) return;
      const m = room.members.get(client.id);
      if (!m || m.isSpectator) return;
      const dir = parseInt(msg.dir, 10);
      if (!Number.isInteger(dir) || dir < -1 || dir > 3) return;
      broadcastRoom(room, { t: 'lobbyPose', from: client.id, dir, hold: msg.hold === true, miss: msg.miss === true }, client.id);
      return;
    }

    case 'voiceState': {
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      const m = room.members.get(client.id);
      if (!m) return;
      if (typeof msg.voiceEnabled === 'boolean') m.voiceEnabled = msg.voiceEnabled;
      if (typeof msg.showCustomSkins === 'boolean') m.showCustomSkins = msg.showCustomSkins;
      if (Array.isArray(msg.mutedPeerIds)) {
        m.mutedPeerIds = msg.mutedPeerIds.slice(0, 16).map((x) => sanitizeText(String(x || ''), 32)).filter(Boolean);
      }
      if (Array.isArray(msg.hiddenSkinIds)) {
        m.hiddenSkinIds = msg.hiddenSkinIds.slice(0, 16).map((x) => sanitizeText(String(x || ''), 32)).filter(Boolean);
      }
      if (Array.isArray(msg.pendingSkinIds)) {
        m.pendingSkinIds = msg.pendingSkinIds.slice(0, 16).map((x) => sanitizeText(String(x || ''), 32)).filter(Boolean);
      }
      broadcastRoomState(room);
      return;
    }

    case 'voiceSpeak': {
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (!room.members.has(client.id)) return;
      const rawLvl = Number(msg.level);
      const lvl = (isFinite(rawLvl) && rawLvl > 0) ? Math.min(1.0, Math.round(rawLvl * 100) / 100) : 0;
      broadcastRoom(room, { t: 'voiceSpeak', from: client.id, level: lvl }, client.id);
      return;
    }

    case 'lobbyEmote': {
      if (!checkRateLimit(client, 'lobbyEmote', 16, 4000)) return;
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      const m = room.members.get(client.id);
      if (!m || m.isSpectator) return;
      const anim = sanitizeText(msg.anim || '', 48);
      if (!anim) return;
      broadcastRoom(room, { t: 'lobbyEmote', from: client.id, anim }, client.id);
      return;
    }

    case 'lobbyMove': {
      if (!checkRateLimit(client, 'lobbyMove', 20, 3000)) return;
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (room.inGame) return;
      const m = room.members.get(client.id);
      if (!m || m.isSpectator) return;
      const ox = Math.max(-420, Math.min(420, Math.round(Number(msg.ox) || 0)));
      const oy = Math.max(-240, Math.min(240, Math.round(Number(msg.oy) || 0)));
      if (m.lobbyOx === ox && m.lobbyOy === oy) return;
      m.lobbyOx = ox;
      m.lobbyOy = oy;
      broadcastRoom(room, { t: 'lobbyMove', from: client.id, ox, oy }, client.id);
      return;
    }

    case 'selectSong': {
      if (!checkRateLimit(client, 'selectSong', 6, 15000)) {
        sendJson(client.ws, { t: 'error', code: 'RATE_LIMIT', message: 'Switching songs too fast. Wait a few seconds.' });
        return;
      }
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      const canPick = (room.hostId === client.id) || (room.songSelectorId === client.id);
      const pickerMem = room.members.get(client.id);
      const pickerInActiveMatch = !!(room.inGame && pickerMem && !pickerMem.ended && !pickerMem.leftMatch && !pickerMem.isSpectator);
      if (!canPick || pickerInActiveMatch) return;

      cancelTransfersForRoom(room.id, 'song_changed');
      resetRoomSwarmState(room);

      const prevSongId = `${room.modFolder || ''}::${room.songPath || ''}::${room.song || ''}::${room.isBaseSong ? 1 : 0}`;
      room.songProviderId = client.id;
      room.song = sanitizeText(msg.song || '', 96);
      room.songPath = sanitizeText(msg.songPath || '', 96);
      room.diff = sanitizeText(msg.diff || 'Hard', 32) || 'Hard';
      room.diffList = Array.isArray(msg.diffList) ? msg.diffList.slice(0, 16).map((d) => sanitizeText(String(d), 32)).filter(Boolean) : ['Easy', 'Normal', 'Hard'];
      room.modFolder = sanitizeText(msg.modFolder || '', 96);
      room.modTitle = sanitizeText(msg.modTitle || room.modFolder || 'Base Game', 96);
      room.weekName = sanitizeText(msg.weekName || '', 96);
      room.isBaseSong = !!msg.isBaseSong;
      const nextSongId = `${room.modFolder || ''}::${room.songPath || ''}::${room.song || ''}::${room.isBaseSong ? 1 : 0}`;
      if (prevSongId !== nextSongId) {
        for (const m of room.members.values()) {
          m.lobbyOx = 0;
          m.lobbyOy = 0;
        }
      }
      room.isCodename = !!msg.isCodename;
      room.isVSlice = !!msg.isVSlice;
      room.voiceTrack = sanitizeText(msg.voiceTrack || '', 32).toLowerCase();
      const rawPk = typeof msg.portKeys === 'number' && isFinite(msg.portKeys) ? Math.round(msg.portKeys) : 0;
      room.portKeys = (rawPk >= 1 && rawPk <= 9) ? rawPk : 0;
      const rawOc = typeof msg.overchart === 'number' && isFinite(msg.overchart) ? Math.round(msg.overchart) : 0;
      room.overchart = (rawOc >= 1 && rawOc <= 3) ? rawOc : 0;
      room.hasModchart = !!msg.hasModchart;
      room.modchartInfo = sanitizeText(msg.modchartInfo || '', 96);
      room.mirrorUrl = competitive.sanitizeMirrorUrl(msg.mirrorUrl || '');
      const rawDlUrl = typeof msg.mirrorDlUrl === 'string' ? msg.mirrorDlUrl.trim() : '';
      const gbDlMatch = /^https?:\/\/(?:www\.)?gamebanana\.com\/dl\/(\d{1,12})(?:[?#].*)?$/i.exec(rawDlUrl);
      room.mirrorDlUrl = gbDlMatch
        ? `https://gamebanana.com/dl/${gbDlMatch[1]}`
        : (rawDlUrl.includes('drive.google.com') ? competitive.sanitizeMirrorUrl(rawDlUrl) : '');
      room.chartHash = competitive.normalizeSha256(msg.chartHash || '');
      if (msg.syncMode === 'full' || msg.syncMode === 'song') room.syncMode = msg.syncMode;
      if (typeof msg.streamOptimized === 'boolean') room.streamOptimized = msg.streamOptimized;
      if (typeof msg.streamOptExtreme === 'boolean') room.streamOptExtreme = room.streamOptimized && msg.streamOptExtreme;
      if (!room.streamOptimized) room.streamOptExtreme = false;

      const rawManifest = Array.isArray(msg.manifest) ? msg.manifest : [];
      const cleanManifest = [];
      let totalBytes = 0;
      for (const entry of rawManifest) {
        if (cleanManifest.length >= MAX_MANIFEST_FILES) break;
        if (!entry || !isSafeManifestPath(entry.p)) continue;
        const size = Math.max(0, parseInt(entry.s || '0', 10) || 0);
        if (size > MAX_SINGLE_FILE_BYTES) continue;
        if (totalBytes + size > MAX_MANIFEST_TOTAL_BYTES) continue;
        cleanManifest.push({
          p: entry.p,
          s: size,
          c: typeof entry.c === 'string' ? entry.c.slice(0, 16) : ''
        });
        totalBytes += size;
      }
      room.manifest = cleanManifest;
      room.manifestTotalBytes = totalBytes;

      for (const m of room.members.values()) {
        m.lobbyReady = !!m.isHost;
        if (m.id === room.songProviderId) {
          m.modState = 'ready';
          m.modPercent = 100;
          m.modMissingFiles = 0;
          m.modMissingBytes = 0;
        } else {
          m.modState = 'checking';
          m.modPercent = 0;
          m.modMissingFiles = 0;
          m.modMissingBytes = 0;
        }
      }

      broadcastRoomState(room);
      for (const [cid] of room.members) {
        if (cid === room.songProviderId) continue;
        const guest = clients.get(cid);
        if (guest) sendManifestToClient(room, guest);
      }
      if (!room.inGame) {
        const modeTag = room.isBaseSong ? 'Base Game' : room.modTitle;
        pushSystemChat(room, `${client.name} selected: ${room.song} [${room.diff}] (${modeTag})`);
      }
      return;
    }

    case 'modStatus': {
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      const m = room.members.get(client.id);
      if (!m ) return;
      const allowed = ['ready', 'checking', 'need_confirm', 'downloading', 'missing_base', 'declined', 'error'];
      const st = allowed.includes(msg.state) ? msg.state : 'checking';
      m.modState = st;
      if (typeof msg.percent === 'number') m.modPercent = Math.max(0, Math.min(100, Math.round(msg.percent)));
      if (typeof msg.missingFiles === 'number') m.modMissingFiles = Math.max(0, Math.round(msg.missingFiles));
      if (typeof msg.missingBytes === 'number') m.modMissingBytes = Math.max(0, Math.round(msg.missingBytes));
      if (st === 'ready') {
        m.modPercent = 100;
        m.modMissingFiles = 0;
        m.modMissingBytes = 0;
        if (!room.isBaseSong && room.manifest && room.manifest.length > 0 && client.canSeed && client.id !== room.songProviderId) {
          ensureRoomSwarmState(room);
          room.verifiedSeeders.add(client.id);
          tryWakeSeedWaiters(room);
        }
      }
      broadcastRoomState(room);
      return;
    }

    case 'resyncSong': {
      if (!checkRateLimit(client, 'resyncSong', 5, 15000)) {
        sendJson(client.ws, { t: 'modSyncRetry', reason: 'rate_limit', delayMs: 3000 });
        return;
      }
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      const m = room.members.get(client.id);
      if (!m || !room.song) return;
      if (room.songProviderId && !room.members.has(room.songProviderId)) {
        const fbProvider = pickFallbackSongProvider(room, client.id);
        if (fbProvider) room.songProviderId = fbProvider;
      }
      if (client.id === room.songProviderId) {
        if (m.modState !== 'ready') {
          m.modState = 'ready';
          m.modPercent = 100;
          m.modMissingFiles = 0;
          m.modMissingBytes = 0;
          broadcastRoomState(room);
        }
        return;
      }
      cancelTransfersForClient(client.id, 'resync');
      if (true) {
        m.modState = 'checking';
        m.modPercent = 0;
        m.modMissingFiles = 0;
        m.modMissingBytes = 0;
        broadcastRoomState(room);
      }
      sendManifestToClient(room, client);
      return;
    }

    case 'modRequest': {
      if (!checkRateLimit(client, 'modRequest', 30, 15000)) {
        sendJson(client.ws, { t: 'modSyncRetry', reason: 'rate_limit', delayMs: 2500 });
        return;
      }
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      const reqMem = room.members.get(client.id);
      if (!reqMem) return;
      const _passiveFlag = false;
      if (room.songProviderId && !room.members.has(room.songProviderId)) {
        const fbProvider = pickFallbackSongProvider(room, client.id);
        if (fbProvider) room.songProviderId = fbProvider;
      }
      let providerId = room.songProviderId || room.hostId;
      let provider = (providerId && providerId !== client.id) ? clients.get(providerId) : null;
      if (false) {
        if (!provider || !provider.supportsBgSync) {
          provider = null;
          providerId = null;
          for (const [mid, mm] of room.members.entries()) {
            if (!mm  || mid === client.id || mm.modState !== 'ready') continue;
            const cand = clients.get(mid);
            if (cand && cand.supportsBgSync) {
              provider = cand;
              providerId = mid;
              break;
            }
          }
        }
        if (!provider || !provider.supportsBgSync) {
          sendJson(client.ws, { t: 'modTransferUnavailable', reason: 'provider_legacy' });
          return;
        }
      } else {
        if (client.id === providerId) return;
        if (!provider) {
          const fbId = pickFallbackSongProvider(room, client.id);
          if (fbId && fbId !== client.id) {
            room.songProviderId = fbId;
            providerId = fbId;
            provider = clients.get(fbId) || null;
          }
        }
        if (!provider) {
          reqMem.modState = 'error';
          reqMem.modPercent = 0;
          broadcastRoomState(room);
          sendJson(client.ws, { t: 'modTransferUnavailable', reason: 'no_provider' });
          return;
        }
      }

      clearGuestSeedWaiter(room, client.id);
      cancelTransfersForClient(client.id, 'replaced');

      const transferId = `t_${makeId(8)}`;
      const indices = Array.isArray(msg.files) ? msg.files.map((x) => parseInt(x, 10)).filter((n) => Number.isInteger(n) && n >= 0 && n < room.manifest.length) : [];
      if (indices.length === 0) {
        if (!false) {
          const m = room.members.get(client.id);
          if (m) {
            m.modState = 'ready';
            m.modPercent = 100;
            broadcastRoomState(room);
          }
          if (!room.isBaseSong && room.manifest.length > 0 && client.canSeed && client.id !== room.songProviderId) {
            ensureRoomSwarmState(room);
            room.verifiedSeeders.add(client.id);
            tryWakeSeedWaiters(room);
          }
        }
        return;
      }

      let reqBytes = 0;
      for (const idx of indices) {
        const entry = room.manifest[idx];
        if (entry && typeof entry.s === 'number' && entry.s > 0) reqBytes += entry.s;
      }

      const trObj = {
        transferId,
        roomId: room.id,
        hostId: providerId,
        guestId: client.id,
        indices,
        totalBytes: reqBytes,
        remainingBytes: reqBytes,
        queued: true,
        
        isGuestSeed: false,
        createdAt: Date.now()
      };

      if (false) {
        transfers.set(transferId, trObj);
        startTransferNow(trObj);
        return;
      }

      ensureRoomSwarmState(room);
      const hostPairBlocked = room.p2pBlockedPairs.has(`${providerId}->${client.id}`);
      const swarmEligible = !room.isBaseSong && room.manifest.length > 0 && !!room.modFolder && (!room.directHostOnlyGuests.has(client.id) || hostPairBlocked);
      if (swarmEligible) {
        const hostActive = countActiveUploadsByHost(providerId);
        const idleSeeder = (hostActive >= 1 || hostPairBlocked) ? pickIdleVerifiedSeeder(room, client.id, null, hostPairBlocked) : null;
        if (idleSeeder) {
          trObj.hostId = idleSeeder.id;
          trObj.isGuestSeed = true;
          if (hostPairBlocked) {
            console.log(`[SWARM] Bypassing P2P-blocked Host(${providerId})->Guest(${client.id}) via verified seeder ${idleSeeder.id}`);
          }
          dispatchTransferRespectingBudget(room, trObj, client);
          return;
        }
        if ((hostActive >= HOST_DIRECT_SLOTS_BEFORE_SEED || hostPairBlocked) && hasDownloadingDesktopPeer(room, client.id)) {
          const m = room.members.get(client.id);
          if (m) {
            m.modState = 'downloading';
            m.modPercent = 0;
          }
          broadcastRoomState(room);
          const waitTimer = setTimeout(() => {
            if (!room.seedWaiters || !room.seedWaiters.has(client.id)) return;
            room.seedWaiters.delete(client.id);
            const gClient = clients.get(client.id);
            if (!gClient || gClient.roomId !== room.id || !room.members.has(client.id)) return;
            const lateSeeder = pickIdleVerifiedSeeder(room, client.id);
            if (lateSeeder) {
              trObj.hostId = lateSeeder.id;
              trObj.isGuestSeed = true;
            } else {
              const curProv = room.songProviderId || room.hostId;
              if (!curProv || curProv === client.id || !clients.has(curProv)) return;
              trObj.hostId = curProv;
              trObj.isGuestSeed = false;
            }
            dispatchTransferRespectingBudget(room, trObj, gClient);
          }, SEED_WAIT_MS);
          room.seedWaiters.set(client.id, { trObj, timer: waitTimer });
          return;
        }
      }

      dispatchTransferRespectingBudget(room, trObj, client);
      return;
    }

    case 'modAck': {
      const tid = typeof msg.transferId === 'string' ? msg.transferId : '';
      const tr = transfers.get(tid);
      if (!tr || tr.guestId !== client.id) return;
      const host = clients.get(tr.hostId);
      if (host) {
        sendJson(host.ws, {
          t: 'modAck',
          transferId: tid,
          seq: msg.seq || 0,
          receivedBytes: msg.receivedBytes || 0,
          percent: msg.percent || 0
        });
      }
      if (typeof msg.percent === 'number' && client.roomId && rooms.has(client.roomId)) {
        const room = rooms.get(client.roomId);
        const m = room.members.get(client.id);
        if (m) {
          const pct = Math.max(0, Math.min(100, Math.round(msg.percent)));
          if (Math.abs(m.modPercent - pct) >= 2 || pct === 100) {
            m.modPercent = pct;
            broadcastRoom(room, { t: 'modProgress', id: client.id, percent: pct });
          }
        }
      }
      return;
    }

    case 'modComplete': {
      const tid = typeof msg.transferId === 'string' ? msg.transferId : '';
      const tr = transfers.get(tid);
      if (tr && (tr.hostId === client.id || tr.guestId === client.id)) {
        if (tr.isPeerSkin) {
          if (tr.hostId === client.id) {
            const guest = clients.get(tr.guestId);
            if (guest) sendJson(guest.ws, { t: 'modUploadDone', transferId: tid });
          } else {
            transfers.delete(tid);
          }
          return;
        }
        if (tr.hostId === client.id) {
          const guest = clients.get(tr.guestId);
          if (guest) sendJson(guest.ws, { t: 'modUploadDone', transferId: tid });
        } else {
          const host = clients.get(tr.hostId);
          if (host ) sendJson(host.ws, { t: 'modGuestDone', transferId: tid });
          removeFromTransferQueue(tid);
          transfers.delete(tid);
          if (true) drainTransferQueue();
          if (client.roomId && rooms.has(client.roomId)) {
            const room = rooms.get(client.roomId);
            const m = room.members.get(client.id);
            if (m) {
              m.modState = 'ready';
              m.modPercent = 100;
              m.modMissingFiles = 0;
              m.modMissingBytes = 0;
              broadcastRoomState(room);
              if (!room.inGame) {
                pushSystemChat(room, `${getMemberDisplayName(room, m)} is ready!`);
              }
            }
            if (!room.isBaseSong && room.manifest && room.manifest.length > 0 && client.canSeed && client.id !== room.songProviderId) {
              ensureRoomSwarmState(room);
              room.verifiedSeeders.add(client.id);
            }
            tryWakeSeedWaiters(room);
          }
        }
      }
      return;
    }

    case 'p2pOffer': {
      if (!checkRateLimit(client, 'p2pOffer', 80, 10000)) return;
      const tid = typeof msg.transferId === 'string' ? msg.transferId : '';
      const tr = transfers.get(tid);
      if (!tr || (tr.hostId !== client.id && tr.guestId !== client.id)) return;
      const otherId = tr.hostId === client.id ? tr.guestId : tr.hostId;
      const other = clients.get(otherId);
      if (!other || !other.ws || other.ws.readyState !== 1) return;
      const cleanEps = sanitizePrioritizedEndpoints(msg.endpoints, 20, 4);
      if (cleanEps.length > 0) {
        if (tr.hostId === client.id) tr.hostEndpoints = cleanEps;
        else tr.guestEndpoints = cleanEps;
        if (true) {
          console.log(`[P2P] tid=${tid} ${client.id}->${otherId} eps=${cleanEps.map((e) => e.kind).join(',')}`);
        }
        sendJson(other.ws, { t: 'p2pPeer', transferId: tid, endpoints: cleanEps });
        // Replay cached partner endpoints immediately to eliminate `err=no_peer_endpoints` races
        const partnerEps = (tr.hostId === client.id) ? tr.guestEndpoints : tr.hostEndpoints;
        if (Array.isArray(partnerEps) && partnerEps.length > 0 && client.ws && client.ws.readyState === 1) {
          sendJson(client.ws, { t: 'p2pPeer', transferId: tid, endpoints: partnerEps });
        }
      }
      return;
    }

    case 'voiceOffer': {
      if (!client.roomId || !rooms.has(client.roomId)) return;
      if (!checkRateLimit(client, 'voiceOffer', 20, 10000)) return;
      const room = rooms.get(client.roomId);
      const senderMem = room.members.get(client.id);
      if (!senderMem ) return;
      const cleanEps = sanitizePrioritizedEndpoints(msg.endpoints, 20, 4);
      if (cleanEps.length === 0) return;
      const targetId = (typeof msg.to === 'string' && msg.to.trim().length > 0) ? msg.to.trim() : '';
      if (targetId) {
        if (targetId !== client.id && room.members.has(targetId)) {
          const target = clients.get(targetId);
          if (target && target.ws && target.ws.readyState === 1) {
            sendJson(target.ws, { t: 'voicePeer', from: client.id, endpoints: cleanEps });
          }
        }
      } else {
        for (const [cid, m] of room.members.entries()) {
          if (cid === client.id || !m ) continue;
          const peer = clients.get(cid);
          if (peer && peer.ws && peer.ws.readyState === 1) {
            sendJson(peer.ws, { t: 'voicePeer', from: client.id, endpoints: cleanEps });
          }
        }
      }
      return;
    }

    case 'p2pFallback': {
      if (!checkRateLimit(client, 'p2pFallback', 30, 10000)) return;
      const tid = typeof msg.transferId === 'string' ? msg.transferId : '';
      const tr = transfers.get(tid);
      if (!tr || (tr.hostId !== client.id && tr.guestId !== client.id)) return;
      if (!tr.triedHosts) tr.triedHosts = new Set([tr.hostId]);
      else tr.triedHosts.add(tr.hostId);

      const room = rooms.get(tr.roomId);
      if (room && !tr.isGuestSeed  && !tr.isPeerSkin) {
        ensureRoomSwarmState(room);
        room.p2pBlockedPairs.add(`${tr.hostId}->${tr.guestId}`);
      }
      if (tr.isGuestSeed) {
        const origProvId = room ? (room.songProviderId || room.hostId) : '';
        // If we already failed direct P2P with the original host before failing over to this seeder,
        // try another untried verified seeder first; only fall through to Cloud Drop if all peers failed.
        if (origProvId && tr.triedHosts.has(origProvId)) {
          const nextSeeder = (room && !room.isBaseSong) ? pickIdleVerifiedSeeder(room, tr.guestId, tr.triedHosts, true) : null;
          if (nextSeeder) {
            const oldHost = clients.get(tr.hostId);
            if (oldHost && oldHost.ws && oldHost.ws.readyState === 1) {
              sendJson(oldHost.ws, { t: 'modCancel', transferId: tid, reason: 'seed_handoff', silent: true });
            }
            removeFromTransferQueue(tid);
            transfers.delete(tid);
            const guestClient = clients.get(tr.guestId);
            if (guestClient && guestClient.ws && guestClient.ws.readyState === 1) {
              tr.triedHosts.add(nextSeeder.id);
              const nextTr = {
                transferId: `t_${makeId(8)}`,
                roomId: room.id,
                hostId: nextSeeder.id,
                guestId: tr.guestId,
                indices: tr.indices,
                totalBytes: tr.totalBytes,
                remainingBytes: tr.remainingBytes,
                queued: true,
                
                isGuestSeed: true,
                triedHosts: tr.triedHosts,
                createdAt: Date.now()
              };
              console.log(`[SWARM] P2P failover tid=${tid} -> ${nextTr.transferId} altSeeder=${nextSeeder.id} guest=${tr.guestId}`);
              dispatchTransferRespectingBudget(room, nextTr, guestClient);
              return;
            }
          }
          // Every available P2P seeder & host failed -> let current pair proceed to Cloud Drop
          const otherId = tr.hostId === client.id ? tr.guestId : tr.hostId;
          const other = clients.get(otherId);
          if (other && other.ws && other.ws.readyState === 1) {
            sendJson(other.ws, { t: 'p2pFallback', transferId: tid });
          }
          return;
        }
        fallbackSeedTransferToHost(tr, 'p2p_fallback');
        return;
      }

      // Direct Host <-> Guest P2P failed (e.g. CGNAT pair): before falling back to Cloud Drop,
      // automatically try an idle verified seeder in the same room (e.g. 3rd player with fast P2P to both)!
      if (room && !room.isBaseSong  && !tr.isPeerSkin) {
        const altSeeder = pickIdleVerifiedSeeder(room, tr.guestId, tr.triedHosts, true);
        const guestClient = clients.get(tr.guestId);
        if (altSeeder && guestClient && guestClient.ws && guestClient.ws.readyState === 1) {
          const oldHost = clients.get(tr.hostId);
          if (oldHost && oldHost.ws && oldHost.ws.readyState === 1) {
            sendJson(oldHost.ws, { t: 'modCancel', transferId: tid, reason: 'seed_handoff', silent: true });
          }
          removeFromTransferQueue(tid);
          transfers.delete(tid);
          tr.triedHosts.add(altSeeder.id);
          const nextTr = {
            transferId: `t_${makeId(8)}`,
            roomId: room.id,
            hostId: altSeeder.id,
            guestId: tr.guestId,
            indices: tr.indices,
            totalBytes: tr.totalBytes,
            remainingBytes: tr.remainingBytes,
            queued: true,
            
            isGuestSeed: true,
            triedHosts: tr.triedHosts,
            createdAt: Date.now()
          };
          console.log(`[SWARM] Host P2P failover tid=${tid} (${tr.hostId}) -> ${nextTr.transferId} (seeder=${altSeeder.id}) for guest=${tr.guestId}`);
          dispatchTransferRespectingBudget(room, nextTr, guestClient);
          return;
        }
      }

      const otherId = tr.hostId === client.id ? tr.guestId : tr.hostId;
      const other = clients.get(otherId);
      if (other && other.ws && other.ws.readyState === 1) {
        sendJson(other.ws, { t: 'p2pFallback', transferId: tid });
      }
      return;
    }

    case 'modSeedFallback': {
      const tid = typeof msg.transferId === 'string' ? msg.transferId : '';
      const tr = transfers.get(tid);
      if (!tr || !tr.isGuestSeed || (tr.hostId !== client.id && tr.guestId !== client.id)) return;
      const reason = sanitizeText(msg.reason || 'seed_fallback', 48) || 'seed_fallback';
      fallbackSeedTransferToHost(tr, reason);
      return;
    }

    case 'peerSkinManifest': {
      if (!checkRateLimit(client, 'peerSkinManifest', 8, 15000)) return;
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (room.allowSkins === false) return;
      const skin = sanitizeText(msg.skin || '', 64);
      const skinKey = sanitizeText(msg.skinKey || '', 64).replace(/[^a-zA-Z0-9_.-]/g, '');
      const rawFiles = Array.isArray(msg.files) ? msg.files.slice(0, 32) : [];
      if (!skin || !skinKey || rawFiles.length === 0) {
        if (room.peerSkins) room.peerSkins.delete(client.id);
        return;
      }
      const cleanFiles = [];
      let totalBytes = 0;
      const reqPrefix = `_online_skins/${skinKey}/`.toLowerCase();
      for (const f of rawFiles) {
        if (!f || typeof f.p !== 'string') continue;
        const p = f.p.replace(/\\/g, '/').trim();
        if (!p.toLowerCase().startsWith(reqPrefix) || p.includes('..') || p.length > 220) continue;
        const s = Math.max(0, Math.min(25 * 1024 * 1024, parseInt(f.s, 10) || 0));
        const c = sanitizeText(f.c || '', 32);
        totalBytes += s;
        if (totalBytes > 25 * 1024 * 1024) break;
        cleanFiles.push({ p, s, c });
      }
      if (cleanFiles.length === 0) return;
      const cleanModUrl = competitive.sanitizeMirrorUrl(msg.modUrl || '');
      if (!room.peerSkins) room.peerSkins = new Map();
      const pkg = { ownerId: client.id, skin, skinKey, files: cleanFiles, totalBytes, modUrl: cleanModUrl };
      room.peerSkins.set(client.id, pkg);
      for (const mid of room.members.keys()) {
        if (mid === client.id) continue;
        const target = clients.get(mid);
        if (target && target.ws && target.ws.readyState === 1) {
          sendJson(target.ws, {
            t: 'peerSkinAvailable',
            ownerId: client.id,
            skin,
            skinKey,
            files: cleanFiles,
            modUrl: cleanModUrl
          });
        }
      }
      return;
    }

    case 'requestPeerSkin': {
      if (!checkRateLimit(client, 'requestPeerSkin', 12, 15000)) return;
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (room.allowSkins === false || !room.peerSkins) return;
      const ownerId = sanitizeText(msg.ownerId || '', 32);
      const skinKey = sanitizeText(msg.skinKey || '', 64).replace(/[^a-zA-Z0-9_.-]/g, '');
      if (!ownerId || ownerId === client.id || !skinKey) return;
      const pkg = room.peerSkins.get(ownerId);
      if (!pkg || pkg.skinKey !== skinKey) return;
      const owner = clients.get(ownerId);
      if (!owner || !owner.ws || owner.ws.readyState !== 1) return;
      // Avoid duplicate active skin transfers between the exact same pair + skinKey
      for (const existing of transfers.values()) {
        if (existing.isPeerSkin && existing.hostId === ownerId && existing.guestId === client.id && existing.skinKey === skinKey) {
          return;
        }
      }
      const tid = `sk_${makeId(8)}`;
      const tr = {
        transferId: tid,
        roomId: room.id,
        hostId: ownerId,
        guestId: client.id,
        isPeerSkin: true,
        
        skinKey,
        skin: pkg.skin,
        totalBytes: pkg.totalBytes,
        remainingBytes: pkg.totalBytes,
        createdAt: Date.now()
      };
      transfers.set(tid, tr);
      sendJson(owner.ws, {
        t: 'peerSkinSend',
        transferId: tid,
        guestId: client.id,
        skinKey,
        skin: pkg.skin
      });
      sendJson(client.ws, {
        t: 'peerSkinRecv',
        transferId: tid,
        hostId: ownerId,
        skinKey,
        skin: pkg.skin,
        totalBytes: pkg.totalBytes
      });
      return;
    }

    case 'p2pDropUrl': {
      const tid = typeof msg.transferId === 'string' ? msg.transferId : '';
      const tr = transfers.get(tid);
      if (!tr || tr.hostId !== client.id) return;
      const url = typeof msg.url === 'string' ? msg.url.trim() : '';
      if (!/^https:\/\/([a-z0-9-]+\.)?(uguu\.se|x0\.at|0x0\.st|catbox\.moe|tmpfiles\.org)\/[^\s<>"']{1,180}$/i.test(url)) return;
      const guest = clients.get(tr.guestId);
      if (guest && guest.ws && guest.ws.readyState === 1) {
        sendJson(guest.ws, {
          t: 'p2pDropUrl',
          transferId: tid,
          url,
          partIdx: parseInt(msg.partIdx, 10) || 0,
          totalParts: parseInt(msg.totalParts, 10) || 1
        });
      }
      return;
    }

    case 'modCancel': {
      const tid = typeof msg.transferId === 'string' ? msg.transferId : '';
      const tr = transfers.get(tid);
      if (!tr || (tr.hostId !== client.id && tr.guestId !== client.id)) return;
      const cleanReason = sanitizeText(msg.reason || 'cancelled', 64);
      if (tr.isGuestSeed && tr.hostId === client.id) {
        fallbackSeedTransferToHost(tr, cleanReason || 'seeder_cancelled');
        return;
      }
      const otherId = tr.hostId === client.id ? tr.guestId : tr.hostId;
      const other = clients.get(otherId);
      if (other) {
        const isToHostSilent = !!((tr.isGuestSeed) && otherId === tr.hostId);
        sendJson(other.ws, {
          t: 'modCancel',
          transferId: tid,
          reason: isToHostSilent ? 'silent_stop' : cleanReason,
          silent: !!((tr.isGuestSeed && otherId === tr.hostId))
        });
      }
      removeFromTransferQueue(tid);
      transfers.delete(tid);
      if (true) drainTransferQueue();
      if (client.roomId && rooms.has(client.roomId)) {
        const room = rooms.get(client.roomId);
        const guest = room.members.get(tr.guestId);
        if (guest && guest.modState === 'downloading') {
          guest.modState = 'declined';
          guest.modPercent = 0;
          broadcastRoomState(room);
        }
        tryWakeSeedWaiters(room);
      }
      return;
    }

    case 'startMatch': {
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (room.hostId !== client.id || room.inGame) return;
      if (!room.song) {
        sendJson(client.ws, { t: 'error', code: 'NO_SONG', message: 'Please select a song first!' });
        return;
      }

      const active = getActivePlayers(room);
      const picking = active.filter((m) => m.pickingSkin);
      if (picking.length > 0) {
        const names = picking.map((m) => m.name).join(', ');
        sendJson(client.ws, { t: 'error', code: 'PICKING_SKIN', message: `Wait until ${names} finishes choosing a skin!` });
        return;
      }
      const notReady = active.filter((m) => m.modState !== 'ready');
      if (notReady.length > 0) {
        const names = notReady.map((m) => `${m.name} (${m.modState})`).join(', ');
        sendJson(client.ws, { t: 'error', code: 'PLAYERS_NOT_READY', message: `Waiting for players to sync: ${names}` });
        return;
      }
      const unreadyGuests = active.filter((m) => !m.isHost && !m.lobbyReady);
      if (unreadyGuests.length > 0) {
        const names = unreadyGuests.map((m) => m.name).join(', ');
        sendJson(client.ws, { t: 'error', code: 'PLAYERS_NOT_LOBBY_READY', message: `Waiting for players to mark Ready: ${names}` });
        return;
      }

      if (msg.sideMode === 'auto' || msg.sideMode === 'bf' || msg.sideMode === 'dad') {
        room.sideMode = msg.sideMode;
      }
      clearRoomSeedWaiters(room);
      if (typeof msg.hostDisableNoteRGB === 'boolean') room.hostDisableNoteRGB = msg.hostDisableNoteRGB;
      if (typeof msg.hostDisableNoteRGBPixel === 'boolean') room.hostDisableNoteRGBPixel = msg.hostDisableNoteRGBPixel;
      if (typeof msg.hostColorlessNotes === 'boolean') room.hostColorlessNotes = msg.hostColorlessNotes;
      if (typeof msg.hostDisableSplashRGB === 'boolean') room.hostDisableSplashRGB = msg.hostDisableSplashRGB;
      if (msg.hostNoteColorScope === 'All' || msg.hostNoteColorScope === 'Mods Only' || msg.hostNoteColorScope === 'Base Game Only') {
        room.hostNoteColorScope = msg.hostNoteColorScope;
      }
      const hostOwnsSong = !room.songProviderId || room.songProviderId === client.id;
      if (hostOwnsSong && typeof msg.overchart === 'number' && isFinite(msg.overchart)) {
        const rawOcStart = Math.round(msg.overchart);
        room.overchart = (rawOcStart >= 1 && rawOcStart <= 3) ? rawOcStart : 0;
      }

      clearMatchTimers(room);
      enforceRoomSideMode(room);
      reassignSlots(room);
      room.inGame = true;
      room.matchStarted = false;
      room.matchStartedAt = 0;
      room.activeMatchSong = room.song;
      room.activeMatchDiff = room.diff;
      room.activeMatchModFolder = room.modFolder;
      room.activeMatchWinCondition = room.winCondition || 'score';
      for (const m of room.members.values()) {
        m.ready = false;
        m.lobbyReady = !!m.isHost;
        m.ended = false;
        m.leftMatch = false;
        m.score = 0;
        m.misses = 0;
        m.accuracy = 100;
        m.sicks = 0;
        m.goods = 0;
        m.bads = 0;
        m.shits = 0;
        m.maxCombo = 0;
        m.noteHits = 0;
        m.ratingFC = '';
      }

      const enterPayload = {
        t: 'enterPlayState',
        song: room.song,
        songPath: room.songPath,
        diff: room.diff,
        diffList: room.diffList,
        modFolder: room.modFolder,
        modTitle: room.modTitle,
        weekName: room.weekName,
        isBaseSong: room.isBaseSong,
        isCodename: !!room.isCodename,
        isVSlice: !!room.isVSlice,
        voiceTrack: room.voiceTrack || '',
        portKeys: (room.portKeys >= 1 && room.portKeys <= 9) ? room.portKeys : 0,
        overchart: (room.overchart >= 1 && room.overchart <= 3) ? room.overchart : 0,
        syncMode: room.syncMode,
        transferMode: room.transferMode === 'direct' ? 'direct' : 'link',
        streamOptimized: room.streamOptimized,
        streamOptExtreme: !!room.streamOptExtreme,
        noFail: room.noFail,
        allowSkins: room.allowSkins,
        disableModcharts: !!room.disableModcharts,
        notesOnly: !!room.notesOnly,
        turnCountdown: room.turnCountdown !== false,
        fairPlayLock: room.fairPlayLock !== false,
        disableShaders: (room.shadersPolicy || (room.disableShaders ? 'off' : 'on')) === 'off',
        shadersPolicy: room.shadersPolicy || (room.disableShaders ? 'off' : 'on'),
        hostDisableNoteRGB: !!room.hostDisableNoteRGB,
        hostDisableNoteRGBPixel: !!room.hostDisableNoteRGBPixel,
        hostColorlessNotes: !!room.hostColorlessNotes,
        hostDisableSplashRGB: !!room.hostDisableSplashRGB,
        hostNoteColorScope: room.hostNoteColorScope || 'All',
        winCondition: room.winCondition || 'score',
        songProviderId: room.songProviderId || room.hostId,
        players: active.map(serializeMember)
      };
      room.lastStartPayload = enterPayload;
      broadcastRoom(room, enterPayload);
      broadcastRoomState(room);
      for (const m of room.members.values()) {
        
        const mc = clients.get(m.id);
        if (mc && mc.accountLower) notifyFriendsOfUser(mc.accountLower);
      }

      room.readyTimer = setTimeout(() => {
        if (rooms.has(room.id) && room.inGame && !room.matchStarted) {
          room.matchStarted = true;
          const nowTs = Date.now();
          room.matchStartedAt = nowTs + 650;
          for (const [cid, m] of room.members) {
            if (m.leftMatch) continue;
            const c = clients.get(cid);
            if (!c || !c.ws || c.ws.readyState !== 1) continue;
            sendJson(c.ws, {
              t: 'startSong',
              ts: nowTs,
              serverTs: nowTs,
              startAtServerMs: nowTs + 650,
              startDelayMs: 650,
              forced: true
            });
          }
        }
      }, READY_TIMEOUT_MS);
      return;
    }

    case 'playerReady': {
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (!room.inGame) return;
      const m = room.members.get(client.id);
      if (!m ) return;
      m.ready = true;
      const active = getActivePlayers(room);
      const readyCount = active.filter((p) => p.ready).length;
      broadcastRoom(room, { t: 'readyProgress', readyCount, totalCount: active.length });
      checkAllPlayersReady(room);
      return;
    }

    case 'noteHit':
    case 'noteMiss':
    case 'strumPlay':
    case 'charPlay': {
      // Anti-spam guard: protect server from 1,000,000-note spam charts (cap 45 gameplay pkts/sec per player)
      if (!checkRateLimit(client, 'gameplay', 45, 1000)) return;
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (!room.inGame) return;
      const m = room.members.get(client.id);
      if (!m || m.isSpectator) return;

      if (msg.t === 'noteHit' || msg.t === 'noteMiss') {
        m.noteHits = (m.noteHits || 0) + 1;
        if (typeof msg.score === 'number') m.score = Math.round(msg.score);
        if (typeof msg.misses === 'number') m.misses = Math.round(msg.misses);
        if (typeof msg.acc === 'number') m.accuracy = msg.acc;
        if (typeof msg.maxCombo === 'number') m.maxCombo = Math.max(m.maxCombo, Math.round(msg.maxCombo));
        if (typeof msg.sicks === 'number') m.sicks = Math.round(msg.sicks);
        if (typeof msg.goods === 'number') m.goods = Math.round(msg.goods);
        if (typeof msg.bads === 'number') m.bads = Math.round(msg.bads);
        if (typeof msg.shits === 'number') m.shits = Math.round(msg.shits);
      }

      msg.from = client.id;
      msg.bfSide = m.bfSide;
      msg.slotIndex = m.slotIndex;
      broadcastRoom(room, msg, client.id);
      return;
    }

    case 'clockSync': {
      if (!checkRateLimit(client, 'clockSync', 10, 4000)) return;
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (!room.inGame || !room.matchStarted || room.hostId !== client.id) return;
      const pos = typeof msg.pos === 'number' && isFinite(msg.pos) ? msg.pos : -1;
      if (pos < 0) return;
      const hostMember = room.members.get(client.id);
      const nowTs = Date.now();
      const srvTs = (typeof msg.serverTs === 'number' && isFinite(msg.serverTs) && msg.serverTs > 1000000000000)
        ? msg.serverTs
        : nowTs;
      broadcastRoom(room, {
        t: 'clockSync',
        pos,
        serverTs: srvTs,
        hostPing: hostMember ? (hostMember.ping || 0) : 0,
        ts: nowTs
      }, client.id);
      return;
    }

    case 'mechKey': {
      if (!checkRateLimit(client, 'mechKey', 20, 4000)) return;
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (!room.inGame) return;
      const m = room.members.get(client.id);
      if (!m || m.isSpectator) return;
      const rawKey = sanitizeText(msg.key || '', 16).toUpperCase();
      if (rawKey !== 'SPACE' && rawKey !== 'SHIFT') return;
      broadcastRoom(room, {
        t: 'mechKey',
        from: client.id,
        bfSide: m.bfSide,
        slotIndex: m.slotIndex,
        key: rawKey
      }, client.id);
      return;
    }

    case 'fpsUpdate': {
      if (!checkRateLimit(client, 'fpsUpdate', 12, 10000)) return;
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (!room.inGame) return;
      const m = room.members.get(client.id);
      if (!m || m.isSpectator) return;
      const rawFps = typeof msg.fps === 'number' && isFinite(msg.fps) ? Math.round(msg.fps) : 0;
      const clampedFps = Math.max(0, Math.min(9999, rawFps));
      m.fps = clampedFps;
      broadcastRoom(room, {
        t: 'fpsUpdate',
        from: client.id,
        fps: clampedFps
      }, client.id);
      return;
    }

    case 'playerEnded': {
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (!room.inGame) return;
      const m = room.members.get(client.id);
      if (!m || m.isSpectator) return;

      if (typeof msg.score === 'number') m.score = Math.round(msg.score);
      if (typeof msg.misses === 'number') m.misses = Math.round(msg.misses);
      if (typeof msg.accuracy === 'number') m.accuracy = msg.accuracy;
      if (typeof msg.sicks === 'number') m.sicks = Math.round(msg.sicks);
      if (typeof msg.goods === 'number') m.goods = Math.round(msg.goods);
      if (typeof msg.bads === 'number') m.bads = Math.round(msg.bads);
      if (typeof msg.shits === 'number') m.shits = Math.round(msg.shits);
      if (typeof msg.maxCombo === 'number') m.maxCombo = Math.round(msg.maxCombo);
      if (typeof msg.ratingFC === 'string') m.ratingFC = sanitizeText(msg.ratingFC, 16);

      const isLeft = (msg.leftMatch === true || m.ratingFC === 'Left');
      m.ended = true;
      m.leftMatch = isLeft;
      if (isLeft) {
        m.ready = true;
        pushSystemChat(room, `${getMemberDisplayName(room, m)} returned to lobby.`);
        broadcastRoomState(room);
        if (!room.matchStarted) {
          checkAllPlayersReady(room);
        }
      }

      checkAllPlayersEnded(room);
      return;
    }

    case 'returnLobby': {
      if (!client.roomId || !rooms.has(client.roomId)) return;
      const room = rooms.get(client.roomId);
      if (!room.inGame) return;
      if (room.hostId !== client.id) return;
      const hostMember = room.members.get(client.id);
      const active = getActivePlayers(room);
      const hostIsActivePlayer = !!(hostMember && !hostMember.isSpectator && !hostMember.leftMatch);
      const hasOpponentPlaying = room.matchStarted && hostIsActivePlayer && active.some((m) => m.id !== client.id && !m.leftMatch);
      const anyPlayerPressedNotes = active.some((m) =>
        (m.noteHits || 0) > 0
        || ((m.sicks || 0) + (m.goods || 0) + (m.bads || 0) + (m.shits || 0) + (m.misses || 0) > 0)
        || (m.score || 0) !== 0
        || (m.maxCombo || 0) > 0
      );
      if (hasOpponentPlaying && anyPlayerPressedNotes) {
        hostMember.ended = true;
        hostMember.leftMatch = true;
        hostMember.ratingFC = 'Left';
        pushSystemChat(room, `${getMemberDisplayName(room, hostMember)} returned to lobby — opponent wins!`);
        finalizeMatch(room);
        return;
      }
      clearMatchTimers(room);
      room.inGame = false;
      room.matchStarted = false;
      room.lastStartPayload = null;
      room.matchStartedAt = 0;
      for (const m of room.members.values()) {
        m.ready = false;
        m.lobbyReady = !!m.isHost;
        m.ended = false;
        m.leftMatch = false;
      }
      broadcastRoom(room, { t: 'returnLobby', reason: 'Host returned to lobby.' });
      broadcastRoomState(room);
      return;
    }
  }
}

function handleBinaryMessage(client, data) {
  // Binary opcode 0x02 (room broadcast) & 0x03 (targeted fallback ONLY for non-P2P peers):
  // Ultra-low-bandwidth 8 kHz IMA-ADPCM (~84 bytes / 20ms = 4.2 KB/s, only while speaking) or 16 kHz (164 bytes).
  // Mod assets (0x01) remain strictly direct P2P / never relayed through Render.
  if (!client || !client.verified || !client.voiceEnabled) return;
  if (!Buffer.isBuffer(data) || data.length < 8 || data.length > 384) return;
  const opcode = data[0];
  if (opcode !== 0x02 && opcode !== 0x03) return;
  if (!client.roomId || !rooms.has(client.roomId)) return;
  if (!checkRateLimit(client, 'voicePkt', 70, 1000)) return;
  const room = rooms.get(client.roomId);
  const senderMem = room.members.get(client.id);
  if (!senderMem ) return;

  const idBuf = Buffer.from(String(client.id), 'utf8');
  if (idBuf.length === 0 || idBuf.length > 48) return;

  if (opcode === 0x03) {
    // Targeted Render fallback: [0x03][count][len][id]...[seqLo][seqHi][lvlByte][adpcm...]
    const targetCount = data[1];
    if (targetCount < 1 || targetCount > 16) return;
    let pos = 2;
    const targets = [];
    for (let i = 0; i < targetCount; i++) {
      if (pos >= data.length) return;
      const tLen = data[pos++];
      if (tLen < 1 || tLen > 48 || pos + tLen > data.length) return;
      targets.push(data.toString('utf8', pos, pos + tLen));
      pos += tLen;
    }
    const payloadLen = data.length - pos;
    if (payloadLen < 10 || payloadLen > 180) return;
    const out = Buffer.allocUnsafe(2 + idBuf.length + payloadLen);
    out[0] = 0x02;
    out[1] = idBuf.length;
    idBuf.copy(out, 2);
    data.copy(out, 2 + idBuf.length, pos);
    for (const tid of targets) {
      if (tid === client.id || !room.members.has(tid)) continue;
      const m = room.members.get(tid);
      if (!m ) continue;
      const peer = clients.get(tid);
      if (!peer || !peer.voiceEnabled || !peer.ws || peer.ws.readyState !== 1) continue;
      if (peer.ws.bufferedAmount > 131072) continue;
      try { peer.ws.send(out, { binary: true }); } catch (_) {}
    }
    return;
  }

  const out = Buffer.allocUnsafe(2 + idBuf.length + (data.length - 1));
  out[0] = 0x02;
  out[1] = idBuf.length;
  idBuf.copy(out, 2);
  data.copy(out, 2 + idBuf.length, 1);

  for (const [cid, m] of room.members.entries()) {
    if (cid === client.id || !m ) continue;
    const peer = clients.get(cid);
    if (!peer || !peer.voiceEnabled || !peer.ws || peer.ws.readyState !== 1) continue;
    if (peer.ws.bufferedAmount > 131072) continue;
    try { peer.ws.send(out, { binary: true }); } catch (_) {}
  }
}

// Anti-abuse bug report store & rate limiter (persisted via accountStore)
const bugReports = [];
const bugReportIpHits = new Map();
const bugReportDupes = new Map();
function checkBugReportRateLimit(ip) {
  const now = Date.now();
  if (bugReportIpHits.size > 1000) pruneBugReportIpHits(now);
  let rec = bugReportIpHits.get(ip);
  if (!rec) { rec = []; bugReportIpHits.set(ip, rec); }
  const dayAgo = now - 86400000;
  while (rec.length > 0 && rec[0] < dayAgo) rec.shift();
  if (rec.length >= 5) return 'Daily report limit reached (5/day). Try again tomorrow.';
  const quarterAgo = now - 900000;
  const recent = rec.filter((t) => t >= quarterAgo).length;
  if (recent >= 2) return 'Please wait 15 minutes before sending another bug report.';
  rec.push(now);
  return null;
}

const httpServer = http.createServer((req, res) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, x-uli-token');
  res.setHeader('Content-Type', 'application/json');

  if (req.method === 'OPTIONS') {
    res.writeHead(204);
    res.end();
    return;
  }
  if (EMERGENCY_DROP_ENABLED && req.method === 'POST' && req.url === '/api/drop') {
    const ip = String(req.headers['x-forwarded-for'] || req.socket.remoteAddress || 'unknown').split(',')[0].trim();
    const now = Date.now();
    if (emergencyDropIpHits.size > 500) pruneEmergencyDropIpHits(now);
    const hits = (emergencyDropIpHits.get(ip) || []).filter((t) => now - t < EMERGENCY_DROP_IP_WINDOW_MS);
    if (hits.length >= 24) {
      res.writeHead(429, { 'Content-Type': 'text/plain' });
      res.end('rate_limited');
      return;
    }
    if (emergencyDropActiveUploads >= 4) {
      res.writeHead(503, { 'Content-Type': 'text/plain' });
      res.end('busy');
      return;
    }
    const ct = String(req.headers['content-type'] || '');
    const bMatch = /boundary=(?:"([^"]+)"|([^;\s]+))/i.exec(ct);
    const boundary = bMatch ? (bMatch[1] || bMatch[2]) : '';
    const chunks = [];
    let totalBytes = 0;
    let aborted = false;
    emergencyDropActiveUploads++;
    const releaseSlot = () => {
      if (releaseSlot.done) return;
      releaseSlot.done = true;
      emergencyDropActiveUploads = Math.max(0, emergencyDropActiveUploads - 1);
    };
    req.on('aborted', releaseSlot);
    req.on('error', releaseSlot);
    req.on('data', (chunk) => {
      if (aborted) return;
      totalBytes += chunk.length;
      if (totalBytes > EMERGENCY_DROP_MAX_BYTES) {
        aborted = true;
        chunks.length = 0;
        releaseSlot();
        res.writeHead(413, { 'Content-Type': 'text/plain' });
        res.end('too_large');
        try { req.destroy(); } catch (_) {}
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      releaseSlot();
      if (aborted) return;
      try {
        let payload = Buffer.concat(chunks, totalBytes);
        chunks.length = 0;
        if (boundary) {
          const hdrEnd = payload.indexOf('\r\n\r\n');
          if (hdrEnd < 0) {
            res.writeHead(400, { 'Content-Type': 'text/plain' });
            res.end('bad_multipart');
            return;
          }
          const bodyStart = hdrEnd + 4;
          const endMarker = Buffer.from(`\r\n--${boundary}`);
          const bodyEnd = payload.lastIndexOf(endMarker);
          if (bodyEnd <= bodyStart) {
            res.writeHead(400, { 'Content-Type': 'text/plain' });
            res.end('empty_part');
            return;
          }
          payload = payload.subarray(bodyStart, bodyEnd);
        }
        if (payload.length === 0 || payload.length > 16 * 1024 * 1024) {
          res.writeHead(400, { 'Content-Type': 'text/plain' });
          res.end('invalid_size');
          return;
        }
        pruneEmergencyDrops();
        fs.mkdirSync(EMERGENCY_DROP_DIR, { recursive: true });
        const id = crypto.randomBytes(12).toString('hex');
        const file = path.join(EMERGENCY_DROP_DIR, `${id}.upak`);
        fs.writeFileSync(file, payload);
        emergencyDrops.set(id, { file, size: payload.length, expiresAt: Date.now() + EMERGENCY_DROP_TTL_MS });
        hits.push(Date.now());
        emergencyDropIpHits.set(ip, hits);
        pruneEmergencyDrops();
        const pubHost = sanitizeText(String(process.env.EMERGENCY_DROP_HOST || req.headers.host || 'ulisegas-online-singapore.onrender.com'), 96);
        res.writeHead(200, { 'Content-Type': 'text/plain; charset=utf-8' });
        res.end(`https://${pubHost}/api/drop/${id}\n`);
      } catch (_) {
        res.writeHead(500, { 'Content-Type': 'text/plain' });
        res.end('write_failed');
      }
    });
    return;
  }

  if (EMERGENCY_DROP_ENABLED && req.method === 'GET' && req.url && req.url.startsWith('/api/drop/')) {
    const id = req.url.slice('/api/drop/'.length).split('?')[0].trim();
    if (!/^[a-f0-9]{24}$/.test(id)) {
      res.writeHead(404);
      res.end(JSON.stringify({ ok: false, error: 'not_found' }));
      return;
    }
    pruneEmergencyDrops();
    const meta = emergencyDrops.get(id);
    if (!meta || !fs.existsSync(meta.file)) {
      res.writeHead(404);
      res.end(JSON.stringify({ ok: false, error: 'expired' }));
      return;
    }
    res.writeHead(200, {
      'Content-Type': 'application/octet-stream',
      'Content-Length': String(meta.size),
      'Cache-Control': 'no-store'
    });
    fs.createReadStream(meta.file).pipe(res);
    return;
  }

  if (req.method === 'GET' && req.url && req.url.startsWith('/api/avatar/')) {
    const uObj = new URL(req.url, 'http://localhost');
    const rawUser = decodeURIComponent(uObj.pathname.slice('/api/avatar/'.length)).replace(/^@+/, '').trim().toLowerCase();
    if (uObj.searchParams.get('pending') === '1') {
      const tok = String(uObj.searchParams.get('token') || req.headers['x-uli-token'] || '').trim();
      const viewerAcc = tok ? accountStore.verifyToken(tok) : null;
      if (!viewerAcc || (viewerAcc.usernameLower !== rawUser && !false)) {
        res.writeHead(403);
        res.end('forbidden');
        return;
      }
      const targetAcc = rawUser ? accountStore.getAccount(rawUser) : null;
      if (!targetAcc || !targetAcc.avatarPendingHash) {
        res.writeHead(404);
        res.end('not_found');
        return;
      }
      accountStore.loadAvatarBlob('pend', targetAcc.usernameLower).then((blob) => {
        if (!blob || !blob.bytes) {
          res.writeHead(404);
          res.end('not_found');
          return;
        }
        res.writeHead(200, {
          'Content-Type': blob.mime || 'image/jpeg',
          'Content-Length': String(blob.bytes.length),
          'Cache-Control': 'private, no-store',
          'X-Content-Type-Options': 'nosniff'
        });
        res.end(blob.bytes);
      }).catch(() => {
        res.writeHead(500);
        res.end('error');
      });
      return;
    }
    const acc = rawUser ? accountStore.getAccount(rawUser) : null;
    if (!acc || !acc.avatarHash) {
      res.writeHead(404);
      res.end('not_found');
      return;
    }
    const qVer = uObj.searchParams.get('v') || '';
    accountStore.loadAvatarBlob('pub', acc.usernameLower).then((blob) => {
      if (!blob || !blob.bytes) {
        res.writeHead(404);
        res.end('not_found');
        return;
      }
      const cacheHdr = (qVer && qVer === acc.avatarHash)
        ? 'public, max-age=31536000, immutable'
        : 'public, max-age=120';
      res.writeHead(200, {
        'Content-Type': blob.mime || 'image/jpeg',
        'Content-Length': String(blob.bytes.length),
        'Cache-Control': cacheHdr,
        'X-Content-Type-Options': 'nosniff'
      });
      res.end(blob.bytes);
    }).catch(() => {
      res.writeHead(500);
      res.end('error');
    });
    return;
  }

  if (req.method === 'GET' && req.url && req.url.startsWith('/api/suggestions/active')) {
    const uObj = new URL(req.url, 'http://localhost');
    const devId = sanitizeText(uObj.searchParams.get('deviceId') || '', 64);
    const list = accountStore.getActiveSuggestions(devId);
    const body = JSON.stringify({ ok: true, suggestions: list });
    res.writeHead(200, {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store'
    });
    res.end(body);
    return;
  }

  if (req.method === 'POST' && req.url && req.url.startsWith('/api/suggestions/reply')) {
    let rawBody = '';
    let tooBig = false;
    req.on('data', (chunk) => {
      rawBody += chunk.toString('utf8');
      if (rawBody.length > 4096) tooBig = true;
    });
    req.on('end', () => {
      if (tooBig) {
        res.writeHead(413, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ ok: false, error: 'Payload too large.' }));
        return;
      }
      let parsed = null;
      try { parsed = JSON.parse(rawBody || '{}'); } catch (_) { parsed = null; }
      if (!parsed || typeof parsed !== 'object') {
        res.writeHead(400, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ ok: false, error: 'Invalid JSON.' }));
        return;
      }
      const resObj = accountStore.submitSuggestionReply(
        parsed.suggestionId,
        parsed.deviceId,
        parsed.author || 'Guest',
        parsed.platform || 'Unknown',
        parsed.text
      );
      res.writeHead(resObj.ok ? 200 : 400, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify(resObj));
    });
    return;
  }

  if (req.method === 'POST' && req.url === '/api/bug-report') {
    const ip = String(req.headers['x-forwarded-for'] || req.socket.remoteAddress || 'unknown').split(',')[0].trim();
    const limitErr = checkBugReportRateLimit(ip);
    if (limitErr) {
      res.writeHead(429);
      res.end(JSON.stringify({ ok: false, error: limitErr }));
      return;
    }
    let body = '';
    let tooLarge = false;
    req.on('data', (chunk) => {
      body += chunk.toString('utf8');
      if (body.length > 16384) { tooLarge = true; req.destroy(); }
    });
    req.on('end', () => {
      if (tooLarge) return;
      try {
        const parsed = JSON.parse(body || '{}');
        const version = sanitizeText(parsed.version || 'unknown', 40);
        const platform = sanitizeText(parsed.platform || 'unknown', 64);
        const comment = sanitizeText(parsed.comment || '', 500);
        const crashLog = String(parsed.crashLog || '').slice(0, 6000).trim();
        if (crashLog.length < 4 && comment.length < 4) {
          res.writeHead(400);
          res.end(JSON.stringify({ ok: false, error: 'Empty report.' }));
          return;
        }
        const sigHash = crypto.createHash('sha256').update(ip + '|' + crashLog.slice(0, 400)).digest('hex').slice(0, 16);
        const prevDup = bugReportDupes.get(sigHash);
        if (prevDup && (Date.now() - prevDup) < 3600000) {
          res.writeHead(200);
          res.end(JSON.stringify({ ok: true, deduplicated: true, message: 'Report already received.' }));
          return;
        }
        bugReportDupes.set(sigHash, Date.now());
        if (bugReportDupes.size > 500) bugReportDupes.clear();

        const report = {
          id: 'br_' + makeId(8),
          ts: new Date().toISOString(),
          reporter: sanitizeText(parsed.reporter || 'Anonymous', 28),
          kind: sanitizeText(parsed.kind || 'crash', 24),
          version,
          platform,
          comment,
          crashLog
        };
        bugReports.unshift(report);
        if (bugReports.length > 100) bugReports.pop();
        accountStore.addBugReport(report);

        console.log(`[BUG_REPORT] id=${report.id} ver=${version} plat=${platform} comment=${JSON.stringify(comment)}\n${crashLog.slice(0, 1200)}`);

        res.writeHead(200);
        res.end(JSON.stringify({ ok: true, id: report.id }));
      } catch (_) {
        res.writeHead(400);
        res.end(JSON.stringify({ ok: false, error: 'Invalid JSON.' }));
      }
    });
    return;
  }

  if (req.url && (req.url.startsWith('/api/server/info') || req.url.startsWith('/api/server-info'))) {
    if (!global._uliCompatHandler) {
      global._uliCompatHandler = createCompatHandler({
        accountStore,
        competitiveStore,
        checkIpRateLimit,
        getClientIp,
        protocolVersion: PROTOCOL_VERSION
      });
    }
    if (global._uliCompatHandler(req, res)) return;
  }

  if (req.url && req.url.startsWith('/api/hub/')) {
    const uObj = new URL(req.url, 'http://localhost');
    const pathname = uObj.pathname;
    const clientIp = getClientIp(req);
    const send = (status, obj) => {
      res.writeHead(status, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify(obj));
    };
    if (!checkIpRateLimit(clientIp, 'hubRead', 80, 60000)) {
      send(429, { ok: false, error: 'Too many requests' });
      return;
    }
    const getAuthAccount = () => {
      const tok = String(req.headers['x-uli-token'] || '').trim();
      return tok ? accountStore.verifyToken(tok) : null;
    };

    if (req.method === 'GET' && pathname === '/api/hub/overview') {
      const attachUserMeta = (row, nameField) => {
        if (!row) return row;
        const uname = String(row[nameField] || '').trim().toLowerCase();
        const a = uname ? accountStore.getAccount(uname) : null;
        return Object.assign({}, row, {
          avatarHash: a ? (a.avatarHash || '') : '',
          banned: !!(a && a.banned)
        });
      };
      const seenAcc = new Set();
      const onlinePlayers = [];
      let inGameCount = 0;
      for (const c of clients.values()) {
        if (!c || !c.verified || !c.ws || c.ws.readyState !== 1) continue;
        if (!c.accountLower || seenAcc.has(c.accountLower)) continue;
        const acc = accountStore.getAccount(c.accountLower);
        if (!acc) continue;
        let status = 'online';
        let roomId = '';
        let roomName = '';
        let song = '';
        let hasPassword = false;
        if (c.roomId && rooms.has(c.roomId)) {
          const rm = rooms.get(c.roomId);
          const mem = rm.members.get(c.id);
          if (!mem || true) {
            status = rm.inGame ? 'ingame' : 'lobby';
            hasPassword = !!(rm.password && rm.password.length > 0);
            roomId = hasPassword ? '' : rm.id;
            roomName = hasPassword ? 'Private Room' : (rm.name || rm.id);
            song = hasPassword ? '' : (rm.song || '');
            if (rm.inGame) inGameCount++;
          }
        }
        seenAcc.add(c.accountLower);
        const pubRank = competitiveStore.getPlayerPublicRank(acc.usernameLower);
        onlinePlayers.push({
          username: acc.username,
          role: false ? 'admin' : '',
          avatarHash: acc.avatarHash || '',
          banned: !!acc.banned,
          status,
          roomId,
          roomName,
          song,
          hasPassword,
          globalRank: pubRank.globalRank || 0,
          globalFP: pubRank.globalFP || 0
        });
      }
      onlinePlayers.sort((a, b) => (a.status === 'ingame' ? -1 : (b.status === 'ingame' ? 1 : 0)) || (b.globalFP - a.globalFP) || a.username.localeCompare(b.username));

      const publicRooms = [];
      for (const rm of rooms.values()) {
        let visibleMembers = 0;
        let hostName = '';
        for (const m of rm.members.values()) {
          
          visibleMembers++;
          if (m.id === rm.hostId) hostName = m.name || '';
        }
        if (visibleMembers === 0) continue;
        const rmPrivate = !!(rm.password && rm.password.length > 0);
        if (rmPrivate) continue;
        publicRooms.push({
          id: rm.id,
          name: rm.name || rm.id,
          host: hostName,
          song: rm.song || '',
          inGame: !!rm.inGame,
          hasPassword: false,
          memberCount: visibleMembers,
          maxPlayers: rm.maxPlayers || 8
        });
      }

      send(200, {
        ok: true,
        onlineCount: onlinePlayers.length,
        inGameCount,
        onlinePlayers: onlinePlayers.slice(0, 80),
        publicRooms: publicRooms.slice(0, 20),
        recentScores: competitiveStore.getRecentScores(15).map((s) => attachUserMeta(s, 'player')),
        totalCharts: Object.keys(competitiveStore.state.charts || {}).length,
        totalScores: (competitiveStore.state.scores || []).length
      });
      return;
    }

    if (req.method === 'GET' && pathname === '/api/hub/player') {
      const targetName = sanitizeText(String(uObj.searchParams.get('username') || '').replace(/^@+/, ''), 20);
      const targetAcc = accountStore.getAccount(targetName);
      if (!targetAcc) { send(404, { ok: false, error: 'Account not found' }); return; }
      const prof = accountStore.publicProfile(targetAcc);
      const liveList = getOnlineClientsForUser(targetAcc.usernameLower);
      let status = 'offline';
      let roomId = '';
      let roomName = '';
      let hasPassword = false;
      let song = '';
      if (liveList.length > 0) {
        status = 'online';
        for (const lc of liveList) {
          if (lc.roomId && rooms.has(lc.roomId)) {
            const r = rooms.get(lc.roomId);
            const rm = r.members.get(lc.id);
            
            status = r.inGame ? 'ingame' : 'lobby';
            hasPassword = !!(r.password && r.password.length > 0);
            roomId = hasPassword ? '' : r.id;
            roomName = hasPassword ? 'Private Room' : (r.name || r.id);
            song = hasPassword ? '' : (r.song || '');
            break;
          }
        }
      }
      const meAcc = getAuthAccount();
      const isFriend = !!(meAcc && Array.isArray(meAcc.friends) && meAcc.friends.includes(targetAcc.usernameLower));
      const hasPendingOut = !!(meAcc && Array.isArray(meAcc.outgoing) && meAcc.outgoing.some((r) => r.u === targetAcc.usernameLower));
      const hasPendingIn = !!(meAcc && Array.isArray(meAcc.incoming) && meAcc.incoming.some((r) => r.u === targetAcc.usernameLower));
      const pubRank = competitiveStore.getPlayerPublicRank(targetAcc.usernameLower);
      const lastSeenAt = Number(targetAcc.lastSeenAt) || 0;
      const lastSeenAgoSec = (status === 'offline' && lastSeenAt > 0)
        ? Math.max(0, Math.floor((Date.now() - lastSeenAt) / 1000))
        : 0;
      const page = uObj.searchParams.get('page') || '1';
      const sort = uObj.searchParams.get('sort') || 'fp';
      const period = uObj.searchParams.get('period') || 'all';
      const keys = uObj.searchParams.get('keys') || '0';
      const scorePage = competitiveStore.getPlayerScores(targetAcc.usernameLower, page, sort, period, keys);

      send(200, {
        ok: true,
        profile: {
          username: prof.username,
          skin: prof.skin,
          bio: prof.bio,
          avatarHash: prof.avatarHash,
          createdAt: prof.createdAt,
          wins: prof.wins,
          matches: prof.matches,
          status, roomId, roomName, hasPassword, song, isFriend, hasPendingOut, hasPendingIn,
          globalRank: pubRank.globalRank || 0,
          globalFP: pubRank.globalFP || 0,
          avgAccuracy: pubRank.avgAccuracy || 0,
          plays: scorePage.totalPlays,
          role: false ? 'admin' : '',
          banned: !!targetAcc.banned,
          lastSeenAgoSec
        },
        scores: scorePage.scores,
        totalScores: scorePage.total,
        page: scorePage.page,
        pageSize: scorePage.pageSize
      });
      return;
    }

    if (req.method === 'GET' && pathname === '/api/hub/charts') {
      const q = uObj.searchParams.get('q') || '';
      const ranked = uObj.searchParams.get('ranked') || 'all';
      const keys = uObj.searchParams.get('keys') || '0';
      const sort = uObj.searchParams.get('sort') || 'plays';
      const page = uObj.searchParams.get('page') || '1';
      const resData = competitiveStore.listCharts(q, ranked, keys, sort, page);
      if (resData && Array.isArray(resData.charts)) {
        resData.charts = resData.charts.map((ch) => {
          const uname = String(ch.topPlayer || '').trim().toLowerCase();
          const a = uname ? accountStore.getAccount(uname) : null;
          return Object.assign({}, ch, {
            topAvatarHash: a ? (a.avatarHash || '') : '',
            topBanned: !!(a && a.banned)
          });
        });
      }
      send(200, resData);
      return;
    }

    send(404, { ok: false, error: 'Unknown hub endpoint' });
    return;
  }

  if (req.url && req.url.startsWith('/api/competitive/')) {
    const uObj = new URL(req.url, 'http://localhost');
    const pathname = uObj.pathname;
    const readJson = (maxBytes) => new Promise((resolve, reject) => {
      const chunks = [];
      let total = 0;
      req.on('data', (chunk) => {
        total += chunk.length;
        if (total > maxBytes) { reject(new Error('payload_too_large')); req.destroy(); return; }
        chunks.push(chunk);
      });
      req.on('end', () => {
        try { resolve(JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}')); }
        catch (_) { reject(new Error('invalid_json')); }
      });
      req.on('error', reject);
    });
    const clientIp = getClientIp(req);
    const getAuthAccount = () => {
      const tok = String(req.headers['x-uli-token'] || '').trim();
      return tok ? accountStore.verifyToken(tok) : null;
    };
    const send = (status, obj) => {
      res.writeHead(status, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify(obj));
    };
    const rl = (bucket, max, winMs) => {
      if (!checkIpRateLimit(clientIp, bucket, max, winMs)) {
        send(429, { ok: false, error: 'Too many requests' });
        return false;
      }
      return true;
    };

    if (req.method === 'GET' && pathname.startsWith('/api/competitive/chart/')) {
      if (!rl('compRead', 60, 60000)) return;
      const hash = competitive.normalizeSha256(decodeURIComponent(pathname.slice('/api/competitive/chart/'.length)));
      if (!hash) { send(400, { ok: false, error: 'Invalid chart hash' }); return; }
      const chart = competitiveStore.state.charts[hash] || null;
      if (!chart) { send(404, { ok: false, exists: false }); return; }
      send(200, {
        ok: true,
        exists: true,
        ranked: competitiveStore.isChartRanked(chart, chart.mirrorUrl),
        chart: competitiveStore.sanitizePublicChart(chart)
      });
      return;
    }

    if (req.method === 'GET' && pathname === '/api/competitive/leaderboard') {
      if (!rl('compRead', 60, 60000)) return;
      requireLatestCompetitiveClient(req, send).then((allowed) => {
        if (!allowed) return;
        const hash = uObj.searchParams.get('chartHash') || '';
        const page = uObj.searchParams.get('page') || '1';
        const keys = uObj.searchParams.get('keys') || '0';
        const period = uObj.searchParams.get('period') || 'all';
        const side = uObj.searchParams.get('side') || 'all';
        const sort = uObj.searchParams.get('sort') || 'fp';
        const board = competitiveStore.getLeaderboard(hash, page, keys, period, side, sort);
        if (board && Array.isArray(board.scores)) {
          board.scores = board.scores.map((s) => {
            const uname = String(s.player || '').trim().toLowerCase();
            const a = uname ? accountStore.getAccount(uname) : null;
            return Object.assign({}, s, {
              avatarHash: a ? (a.avatarHash || '') : '',
              banned: !!(a && a.banned)
            });
          });
        }
        send(board.ok ? 200 : 400, board);
      }).catch(() => send(500, { ok: false, error: 'Version check failed' }));
      return;
    }

    if (req.method === 'GET' && pathname === '/api/competitive/top-players') {
      if (!rl('compRead', 60, 60000)) return;
      requireLatestCompetitiveClient(req, send).then((allowed) => {
        if (!allowed) return;
        const page = uObj.searchParams.get('page') || '1';
        const rawCat = uObj.searchParams.get('category');
        const category = (rawCat === 'week' || rawCat === 'month') ? rawCat : 'all';
        const tp = competitiveStore.getTopPlayers(page, category);
        if (tp && Array.isArray(tp.players)) {
          tp.players = tp.players.map((p) => {
            const uname = String(p.player || p.username || '').trim().toLowerCase();
            const a = uname ? accountStore.getAccount(uname) : null;
            return Object.assign({}, p, {
              avatarHash: a ? (a.avatarHash || '') : '',
              banned: !!(a && a.banned)
            });
          });
        }
        send(200, tp);
      }).catch(() => send(500, { ok: false, error: 'Version check failed' }));
      return;
    }

    if (req.method === 'GET' && pathname.startsWith('/api/competitive/replay/')) {
      if (!rl('compReplay', 20, 60000)) return;
      const scoreId = decodeURIComponent(pathname.slice('/api/competitive/replay/'.length));
      competitiveStore.loadReplayJson(scoreId).then((rep) => {
        if (!rep) { send(404, { ok: false, error: 'Replay not found' }); return; }
        send(200, { ok: true, replay: rep });
      }).catch(() => send(500, { ok: false, error: 'Failed to load replay' }));
      return;
    }

    if (req.method === 'GET' && pathname === '/api/competitive/comments') {
      if (!rl('compRead', 60, 60000)) return;
      const targetType = uObj.searchParams.get('targetType') || 'chart';
      const targetId = uObj.searchParams.get('targetId') || '';
      const page = uObj.searchParams.get('page') || '1';
      send(200, competitiveStore.getComments(targetType, targetId, page));
      return;
    }

    if (req.method === 'POST' && pathname === '/api/competitive/mod-index') {
      if (!rl('modIndex', 12, 60000)) return;
      const acc = getAuthAccount();
      if (!acc) { send(401, { ok: false, error: 'Authentication required' }); return; }
      readJson(64 * 1024).then((body) => {
        const result = competitiveStore.indexModCharts(acc, body);
        send(result.status, result.payload);
      }).catch(() => send(400, { ok: false, error: 'Invalid JSON' }));
      return;
    }

    if (req.method === 'POST' && pathname === '/api/competitive/mod-match') {
      if (!rl('modMatch', 30, 60000)) return;
      readJson(64 * 1024).then((body) => {
        send(200, competitiveStore.matchModByHashes(body));
      }).catch(() => send(400, { ok: false, error: 'Invalid JSON' }));
      return;
    }

    if (req.method === 'POST' && pathname === '/api/competitive/score/submit') {
      if (!rl('compSubmit', 10, 60000)) return;
      requireLatestCompetitiveClient(req, send).then((allowed) => {
        if (!allowed) return;
        const acc = getAuthAccount();
        if (!acc) { send(401, { ok: false, error: 'Authentication required' }); return; }
        readJson(4 * 1024 * 1024).then(async (body) => {
          const result = await competitiveStore.submitScore(acc, body);
          send(result.status, result.payload);
        }).catch((e) => send(e && e.message === 'payload_too_large' ? 413 : 400, { ok: false, error: e.message || 'Bad request' }));
      }).catch(() => send(500, { ok: false, error: 'Version check failed' }));
      return;
    }

    if (req.method === 'POST' && pathname === '/api/competitive/comments') {
      if (!rl('compComment', 10, 60000)) return;
      const acc = getAuthAccount();
      if (!acc) { send(401, { ok: false, error: 'Authentication required' }); return; }
      readJson(32 * 1024).then((body) => {
        const result = competitiveStore.addComment(acc, body.targetType, body.targetId, body.text, body.at);
        send(result.status, result.payload);
      }).catch(() => send(400, { ok: false, error: 'Invalid JSON' }));
      return;
    }

    if (req.method === 'POST' && pathname === '/api/competitive/comments/delete') {
      if (!rl('compDelComment', 15, 60000)) return;
      const acc = getAuthAccount();
      if (!acc) { send(401, { ok: false, error: 'Authentication required' }); return; }
      readJson(8 * 1024).then((body) => {
        const result = competitiveStore.deleteComment(acc, false, body.commentId);
        send(result.status, result.payload);
      }).catch(() => send(400, { ok: false, error: 'Invalid JSON' }));
      return;
    }

    if (req.method === 'POST' && pathname === '/api/competitive/report') {
      if (!rl('compReport', 5, 600000)) return;
      const acc = getAuthAccount();
      if (!acc) { send(401, { ok: false, error: 'Authentication required' }); return; }
      readJson(16 * 1024).then((body) => {
        const result = competitiveStore.addReport(acc, body.targetType, body.targetId, body.reason);
        send(result.status, result.payload);
      }).catch(() => send(400, { ok: false, error: 'Invalid JSON' }));
      return;
    }

    send(404, { ok: false, error: 'Unknown competitive endpoint' });
    return;
  }

  if (req.url === '/rooms') {
    res.writeHead(200);
    res.end(JSON.stringify({ ok: true, rooms: serializePublicRooms() }));
    return;
  }

  const { activeCount, activeBytes } = getActiveTransferStats();
  res.writeHead(200);
  res.end(JSON.stringify({
    ok: true,
    name: 'Ulisegas Online Server',
    protocol: PROTOCOL_VERSION,
    latestVersion: latestReleaseManifest ? (latestReleaseManifest.displayVersion || latestReleaseManifest.version) : null,
    latestCommit: latestReleaseManifest ? latestReleaseManifest.commit : null,
    maxPlayersPerRoom: MAX_ROOM_PLAYERS,
    clients: clients.size,
    rooms: countVisibleRooms(),
    activeTransfers: activeCount,
    queuedTransfers: transferQueue.length,
    activeTransferMB: Math.round((activeBytes / 1048576) * 100) / 100,
    maxTransferBudgetMB: Math.round(MAX_ACTIVE_TRANSFER_BYTES / 1048576),
    accounts: accountStore.getStatusInfo(),
        netStats: accountStore.getNetStats(),
    uptimeSec: Math.round(process.uptime())
  }));
});

const wss = new WebSocketServer({
  server: httpServer,
  perMessageDeflate: false,
  maxPayload: 2 * 1024 * 1024
});

wss.on('connection', (ws, req) => {
  if (req && req.socket && typeof req.socket.setNoDelay === 'function') {
    try { req.socket.setNoDelay(true); } catch (_) {}
  }
  const ip = getClientIp(req);
  if (!checkIpRateLimit(ip, 'wsOpen', MAX_NEW_CONNS_PER_IP_60S, 60000)) {
    try { ws.close(1008, 'Connection rate limit'); } catch (_) {}
    return;
  }

  // Shed idle unauthenticated guests if global concurrency is under pressure
  if (clients.size >= SOFT_GLOBAL_GUEST_SHED) {
    let evicted = 0;
    for (const c of clients.values()) {
      if (!c.roomId && !c.accountLower) {
        try { c.ws.close(1013, 'Server busy'); } catch (_) {}
        if (++evicted >= 8) break;
      }
    }
  }

  // Limit idle unauthenticated guest sockets per IP (blocks mass MainMenu bot launches)
  const sameIpIdleGuests = [];
  for (const c of clients.values()) {
    if (c.ip === ip && !c.roomId && !c.accountLower) {
      sameIpIdleGuests.push(c);
    }
  }
  if (sameIpIdleGuests.length >= MAX_IDLE_GUESTS_PER_IP) {
    const oldest = sameIpIdleGuests[0];
    try { oldest.ws.close(1008, 'Replaced by newer idle session'); } catch (_) {}
  }

  const ipCount = ipConnections.get(ip) || 0;
  if (clients.size >= MAX_GLOBAL_CLIENTS) {
    try { ws.close(1013, 'Server full'); } catch (_) {}
    return;
  }
  if (ipCount >= MAX_CONNS_PER_IP) {
    try { ws.close(1008, 'Too many connections from this IP'); } catch (_) {}
    return;
  }
  ipConnections.set(ip, ipCount + 1);

  const id = makeId(10);
  const client = {
    id,
    ip,
    ws,
    verified: false,
    voiceEnabled: false,
    connectedAt: Date.now(),
    helloTimer: null,
    name: `Player${id.slice(0, 4)}`,
    platform: 'unknown',
    version: '',
    skin: '',
    allowCharSwap: true,
    muteSingSounds: false,
    roomId: null,
    isAlive: true,
    rl: Object.create(null),
    cleaned: false
  };
  clients.set(id, client);
  ensureSweepRunning();

  client.helloTimer = setTimeout(() => {
    if (!client.cleaned && !client.verified) {
      try { ws.close(4008, 'Handshake timeout'); } catch (_) {}
      try { ws.terminate(); } catch (_) {}
    }
  }, HELLO_TIMEOUT_MS);

  function cleanupClient() {
    if (client.cleaned) return;
    client.cleaned = true;
    if (client.helloTimer) {
      clearTimeout(client.helloTimer);
      client.helloTimer = null;
    }
    leaveRoom(client, false);
    detachClientAccount(client, true);
    clients.delete(id);
    const cur = ipConnections.get(ip) || 0;
    if (cur <= 1) ipConnections.delete(ip);
    else ipConnections.set(ip, cur - 1);
    scheduleServerStatsBroadcast();
  }

  ws.on('pong', () => {
    client.isAlive = true;
  });

  ws.on('message', (data, isBinary) => {
    client.isAlive = true;
    if (isBinary) {
      handleBinaryMessage(client, data);
      return;
    }
    try {
      const str = typeof data === 'string' ? data : data.toString('utf8');
      const parsed = JSON.parse(str);
      handleJsonMessage(client, parsed);
    } catch (err) {
      console.error('[ws:message]', err && err.stack ? err.stack : err);
    }
  });

  ws.on('close', cleanupClient);
  ws.on('error', cleanupClient);
});

let sweepInterval = null;

function runSweepTick() {
  const now = Date.now();
  pruneEmergencyDrops();
  pruneEmergencyDropIpHits(now);
  pruneBugReportIpHits(now);
  let timedOutAny = false;
  for (const [tid, tr] of transfers.entries()) {
    const hostAlive = clients.has(tr.hostId);
    const guestAlive = clients.has(tr.guestId);
    if (!hostAlive || !guestAlive || (now - tr.createdAt) > TRANSFER_TIMEOUT_MS) {
      const host = clients.get(tr.hostId);
      const guest = clients.get(tr.guestId);
      if (!tr.queued) {
        if (host) sendJson(host.ws, { t: 'modCancel', transferId: tid, reason: false ? 'silent_stop' : 'timeout', silent: !true });
        if (guest) sendJson(guest.ws, { t: 'modCancel', transferId: tid, reason: 'timeout', silent: !true });
      }
      removeFromTransferQueue(tid);
      transfers.delete(tid);
      if (true) timedOutAny = true;
    }
  }
  if (timedOutAny) drainTransferQueue();

  for (const [id, client] of clients.entries()) {
    if (!client.isAlive) {
      try { client.ws.terminate(); } catch (_) {}
      leaveRoom(client, false);
      detachClientAccount(client, true);
      if (!client.cleaned) {
        client.cleaned = true;
        clients.delete(id);
        const cur = ipConnections.get(client.ip) || 0;
        if (cur <= 1) ipConnections.delete(client.ip);
        else ipConnections.set(client.ip, cur - 1);
      }
      continue;
    }
    client.isAlive = false;
    try { client.ws.ping(); } catch (_) {}
  }

  // Stop background timer when completely idle
  if (clients.size === 0 && transfers.size === 0 && sweepInterval) {
    clearInterval(sweepInterval);
    sweepInterval = null;
  }
}

function ensureSweepRunning() {
  if (!sweepInterval) {
    sweepInterval = setInterval(runSweepTick, 30000);
  }
}

wss.on('close', () => {
  if (sweepInterval) {
    clearInterval(sweepInterval);
    sweepInterval = null;
  }
});

const initPromise = Promise.all([
  accountStore.init(),
  competitiveStore.init()
]).catch((err) => {
  console.warn('[AccountStore] Startup init warning:', err && err.message ? err.message : err);
});

let shuttingDown = false;
async function gracefulShutdown(sig) {
  if (shuttingDown) return;
  shuttingDown = true;
  console.log(`[Ulisegas Online Server] ${sig} received, flushing accounts backup...`);
  try { await Promise.race([accountStore.flushBackup(), new Promise((r) => setTimeout(r, 8000))]); } catch (_) {}
  process.exit(0);
}
process.on('SIGTERM', () => { gracefulShutdown('SIGTERM'); });
process.on('SIGINT', () => { gracefulShutdown('SIGINT'); });

httpServer.listen(PORT, '0.0.0.0', () => {
  console.log(`[Ulisegas Online Server] Listening on 0.0.0.0:${PORT} (protocol v${PROTOCOL_VERSION}, maxPlayers=${MAX_ROOM_PLAYERS})`);
});

module.exports = { httpServer, wss, clients, accountStore, initPromise };
