'use strict';

const crypto = require('crypto');

const MAX_WALL_MESSAGES = 30;
const WALL_MAX_LEN = 240;
const WALL_COOLDOWN_MS = 8000;

function sanitizePlainText(raw, maxLen) {
  return String(raw || '')
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, '')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, maxLen);
}

function sanitizeHttpsUrl(raw, maxLen = 300) {
  const s = String(raw || '').trim();
  if (!s || s.length > maxLen) return '';
  try {
    const u = new URL(s);
    if (u.protocol !== 'https:') return '';
    if (u.username || u.password) return '';
    return u.toString();
  } catch (_) {
    return '';
  }
}

function sanitizeHexColor(raw, fallback) {
  const s = String(raw || '').trim();
  if (/^#[0-9a-fA-F]{6}$/.test(s)) return s.toLowerCase();
  return fallback;
}

function normalizeHue(raw) {
  const n = Number(raw);
  if (!Number.isFinite(n)) return 0;
  return Math.max(0, Math.min(360, Math.round(n)));
}

function createCompatHandler({ accountStore, competitiveStore, checkIpRateLimit, getClientIp, protocolVersion = 1, getLiveStats = null }) {
  const legacyBasicEnabled = process.env.ENABLE_LEGACY_BASIC_AUTH === '1';
  const wallMessages = [];
  const wallCooldown = new Map();

  function readJson(req, maxBytes) {
    return new Promise((resolve, reject) => {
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
  }

  function send(res, status, obj) {
    res.writeHead(status, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify(obj));
  }

  function sendJsonWithEtag(req, res, status, obj, cacheControl = 'public, max-age=60, must-revalidate') {
    const body = JSON.stringify(obj);
    const etag = '"' + crypto.createHash('sha256').update(body).digest('hex').slice(0, 32) + '"';
    if (status === 200) {
      const inm = String(req.headers['if-none-match'] || '').trim();
      if (inm) {
        const matched = inm.split(',').some((tok) => {
          const t = tok.trim().replace(/^W\//i, '');
          return t === '*' || t === etag;
        });
        if (matched) {
          res.writeHead(304, { ETag: etag, 'Cache-Control': cacheControl });
          res.end();
          return;
        }
      }
    }
    res.writeHead(status, {
      'Content-Type': 'application/json',
      ETag: etag,
      'Cache-Control': cacheControl
    });
    res.end(body);
  }

  function getAuthAccount(req) {
    const uliTok = String(req.headers['x-uli-token'] || '').trim();
    if (uliTok) return accountStore.verifyToken(uliTok);
    if (legacyBasicEnabled) {
      const auth = String(req.headers['authorization'] || '').trim();
      if (auth.toLowerCase().startsWith('basic ')) {
        try {
          const decoded = Buffer.from(auth.slice(6).trim(), 'base64').toString('utf8');
          const idx = decoded.indexOf(':');
          if (idx > 0) {
            const tok = decoded.slice(idx + 1).trim();
            if (tok) return accountStore.verifyToken(tok);
          }
        } catch (_) {}
      }
    }
    return null;
  }

  function sanitizeButtonDescriptor(rawBtn) {
    if (!rawBtn || !rawBtn.id || !rawBtn.label) return null;
    if (!['openUrl', 'showToast', 'sendPacket', 'uiView', 'postEndpoint', 'installMod'].includes(rawBtn.action)) return null;
    const tgt = (rawBtn.action === 'openUrl' || rawBtn.action === 'installMod')
      ? sanitizeHttpsUrl(rawBtn.target, rawBtn.action === 'installMod' ? 500 : 300)
      : sanitizePlainText(rawBtn.target || '', 240);
    if (rawBtn.action === 'openUrl' && !tgt) return null;
    if (rawBtn.action === 'postEndpoint' && !tgt.startsWith('/api/')) return null;
    if (rawBtn.action === 'installMod' && !tgt) return null;
    const rawSha = rawBtn.sha256 != null ? String(rawBtn.sha256).trim().toLowerCase() : '';
    if (rawBtn.action === 'installMod' && rawSha && !/^[0-9a-f]{64}$/.test(rawSha)) return null;
    const out = {
      id: sanitizePlainText(rawBtn.id, 40),
      label: sanitizePlainText(rawBtn.label, 28),
      action: rawBtn.action,
      target: tgt
    };
    if (rawBtn.action === 'installMod' && rawSha) out.sha256 = rawSha;
    return out;
  }

  function buildServerInfo() {
    let customButtons = [];
    try {
      const parsedBtns = JSON.parse(process.env.SERVER_CUSTOM_BUTTONS_JSON || '[]');
      if (Array.isArray(parsedBtns)) {
        customButtons = parsedBtns.slice(0, 256).map(sanitizeButtonDescriptor).filter(Boolean);
      }
    } catch (_) {}

    let allowedModHosts = [];
    try {
      const rawHosts = JSON.parse(process.env.SERVER_ALLOWED_MOD_HOSTS_JSON || '[]');
      if (Array.isArray(rawHosts)) {
        allowedModHosts = rawHosts
          .map((h) => String(h || '').trim().toLowerCase().replace(/^\*\./, '').replace(/\.+$/, ''))
          .filter((h) => h.length > 0 && h.length <= 180 && h.includes('.') && /^[a-z0-9.-]+$/.test(h) && !h.includes('..') && h !== 'localhost')
          .slice(0, 64);
      }
    } catch (_) {}

    let authForm = null;
    try {
      const rawForm = process.env.SERVER_AUTH_FORM_JSON ? JSON.parse(process.env.SERVER_AUTH_FORM_JSON) : null;
      if (rawForm && typeof rawForm === 'object' && Array.isArray(rawForm.fields) && rawForm.fields.length > 0) {
        authForm = rawForm;
      }
    } catch (_) {}

    let lobbySlot = null;
    try {
      const rawSlot = process.env.SERVER_LOBBY_SLOT_JSON ? JSON.parse(process.env.SERVER_LOBBY_SLOT_JSON) : null;
      lobbySlot = sanitizeButtonDescriptor(rawSlot);
    } catch (_) {}

    let uiLayout = null;
    try {
      const rawLayout = process.env.SERVER_UI_LAYOUT_JSON ? JSON.parse(process.env.SERVER_UI_LAYOUT_JSON) : null;
      if (rawLayout && typeof rawLayout === 'object') {
        const clamp = (v, lo, hi, fb) => {
          const n = Number(v);
          return Number.isFinite(n) ? Math.max(lo, Math.min(hi, n)) : fb;
        };
        const clampOpt = (v, lo, hi) => {
          if (v === null || v === undefined || v === '') return null;
          const n = Number(v);
          return Number.isFinite(n) ? Math.max(lo, Math.min(hi, n)) : null;
        };
        const sanitizeLayoutButtons = (arr) => {
          if (!Array.isArray(arr)) return [];
          return arr.slice(0, 12).map((rb) => {
            const base = sanitizeButtonDescriptor(rb);
            if (!base) return null;
            return {
              ...base,
              x: clamp(rb.x, 0, 1232, 24),
              y: clamp(rb.y, 0, 696, 640),
              w: Math.round(clamp(rb.w, 48, 360, 140)),
              h: Math.round(clamp(rb.h, 24, 96, 38)),
              bg: sanitizeHexColor(rb.bg, ''),
              fg: sanitizeHexColor(rb.fg, '')
            };
          }).filter(Boolean);
        };
        const rr = rawLayout.room && typeof rawLayout.room === 'object' ? rawLayout.room : null;
        uiLayout = {
          showHub: rawLayout.showHub !== false,
          showLeaderboard: rawLayout.showLeaderboard !== false,
          room: rr ? {
            dockOffsetY: clamp(rr.dockOffsetY, -420, 220, 0),
            stageZoom: clampOpt(rr.stageZoom, 0.35, 2.2),
            stageCenterX: clampOpt(rr.stageCenterX, -1500, 3000),
            stageFloorY: clampOpt(rr.stageFloorY, -1000, 2000),
            stageFloorScreenY: clampOpt(rr.stageFloorScreenY, 120, 700),
            charScale: clamp(rr.charScale, 0.25, 2.5, 1.0),
            charOffsetX: clamp(rr.charOffsetX, -600, 600, 0),
            charOffsetY: clamp(rr.charOffsetY, -600, 600, 0),
            showNameplates: rr.showNameplates !== false,
            showChatBubbles: rr.showChatBubbles !== false,
            showStage: rr.showStage !== false,
            showDock: rr.showDock !== false
          } : null,
          menuButtons: sanitizeLayoutButtons(rawLayout.menuButtons),
          roomButtons: sanitizeLayoutButtons(rawLayout.roomButtons)
        };
      }
    } catch (_) {}

    return {
      ok: true,
      name: sanitizePlainText(process.env.SERVER_NAME || 'Uli Online Server', 64),
      description: sanitizePlainText(process.env.SERVER_DESCRIPTION || 'Community Uli Engine server', 200),
      protocol: protocolVersion,
      transports: process.env.ENABLE_HTTP_POLL === '1' ? ['websocket', 'http_poll'] : ['websocket'],
      theme: {
        accent: sanitizeHexColor(process.env.SERVER_THEME_ACCENT, '#3b82f6'),
        background: sanitizeHexColor(process.env.SERVER_THEME_BG, '#0b0e18')
      },
      rulesUrl: sanitizeHttpsUrl(process.env.SERVER_RULES_URL),
      modsSearchUrl: sanitizeHttpsUrl(process.env.SERVER_MODS_SEARCH_URL),
      allowedModHosts,
      authForm,
      lobbySlot,
      customButtons,
      uiLayout,
      features: {
        periods: ['all', 'week', 'month'],
        sideFilter: true,
        keyRangeRanked: [4, 9],
        wall: true,
        modSearch: true,
        profileHue: true,
        legacyBasicAuth: legacyBasicEnabled
      }
    };
  }

  function handleCompatRequest(req, res) {
    const rawUrl = String(req.url || '');
    if (!rawUrl.startsWith('/api/')) return false;

    const uObj = new URL(rawUrl, 'http://localhost');
    const pathname = uObj.pathname;
    const clientIp = getClientIp(req);
    const rl = (bucket, max, winMs) => {
      if (!checkIpRateLimit(clientIp, bucket, max, winMs)) {
        send(res, 429, { ok: false, error: 'Too many requests' });
        return false;
      }
      return true;
    };

    if (req.method === 'GET' && (pathname === '/api/server/info' || pathname === '/api/server-info')) {
      if (!rl('compatRead', 60, 60000)) return true;
      sendJsonWithEtag(req, res, 200, buildServerInfo());
      return true;
    }

    if (req.method === 'GET' && pathname === '/api/user/info') {
      if (!rl('compatRead', 60, 60000)) return true;
      const rawName = String(uObj.searchParams.get('name') || '').replace(/^@+/, '').trim().toLowerCase();
      if (!rawName || rawName.length > 32) {
        send(res, 400, { ok: false, error: 'Invalid username' });
        return true;
      }
      const acc = accountStore.getAccount(rawName);
      if (!acc) {
        send(res, 404, { ok: false, error: 'User not found' });
        return true;
      }
      const pub = accountStore.publicProfile(acc);
      const rank = competitiveStore.getPlayerPublicRank(rawName);
      const userScores = competitiveStore.state.scores.filter((s) => s && s.playerLower === rawName && s.ranked);
      const avgAccuracy = userScores.length > 0
        ? Math.round((userScores.reduce((sum, s) => sum + (Number(s.accuracy) || 0), 0) / userScores.length) * 100) / 100
        : 0;
      send(res, 200, {
        ok: true,
        name: pub.username,
        bio: pub.bio || '',
        points: rank.globalFP || 0,
        globalRank: rank.globalRank || 0,
        avgAccuracy,
        profileHue: normalizeHue(pub.profileHue),
        avatarUrl: pub.avatarHash ? `/api/avatar/${encodeURIComponent(rawName)}` : '',
        wins: pub.wins || 0,
        matches: pub.matches || 0,
        joinedAt: pub.createdAt || 0,
        lastSeenAt: acc.lastSeenAt || 0
      });
      return true;
    }

    if (req.method === 'POST' && pathname === '/api/account/profile-hue') {
      if (!rl('profileEdit', 15, 60000)) return true;
      const acc = getAuthAccount(req);
      if (!acc) { send(res, 401, { ok: false, error: 'Authentication required' }); return true; }
      if (typeof accountStore.updateProfileHue !== 'function') {
        send(res, 501, { ok: false, error: 'profileHue updates not enabled' });
        return true;
      }
      readJson(req, 4096).then((body) => {
        const result = accountStore.updateProfileHue(acc.usernameLower, body && body.profileHue);
        send(res, result.ok ? 200 : 400, result);
      }).catch(() => send(res, 400, { ok: false, error: 'Invalid JSON' }));
      return true;
    }

    if (req.method === 'GET' && pathname === '/api/top/song') {
      if (!rl('compatRead', 60, 60000)) return true;
      const hash = uObj.searchParams.get('song') || uObj.searchParams.get('chartHash') || '';
      const rawPage = parseInt(uObj.searchParams.get('page') || '0', 10);
      const page1 = Number.isFinite(rawPage) ? Math.max(1, rawPage + 1) : 1;
      const keys = uObj.searchParams.get('keys') || '0';
      const catRaw = String(uObj.searchParams.get('category') || uObj.searchParams.get('period') || 'all').toLowerCase();
      const period = (catRaw === 'week' || catRaw === 'month') ? catRaw : 'all';
      const strum = String(uObj.searchParams.get('strum') || '').trim();
      const sideRaw = String(uObj.searchParams.get('side') || '').trim().toLowerCase();
      const side = (sideRaw === 'bf' || sideRaw === 'dad') ? sideRaw : (strum === '1' ? 'dad' : (strum === '2' ? 'bf' : 'all'));
      const board = competitiveStore.getLeaderboard(hash, page1, keys, period, side);
      if (!board.ok) { send(res, 400, board); return true; }
      const scores = board.scores.map((s) => Object.assign({}, s, {
        modURL: s.modUrl || '',
        submitted: s.submittedAt ? new Date(s.submittedAt).toISOString() : ''
      }));
      send(res, 200, Object.assign({}, board, { scores }));
      return true;
    }

    if (req.method === 'GET' && pathname === '/api/top/players') {
      if (!rl('compatRead', 60, 60000)) return true;
      const rawPage = parseInt(uObj.searchParams.get('page') || '0', 10);
      const page1 = Number.isFinite(rawPage) ? Math.max(1, rawPage + 1) : 1;
      const catRaw = String(uObj.searchParams.get('category') || 'all').toLowerCase();
      const category = (catRaw === 'week' || catRaw === 'month') ? catRaw : 'all';
      send(res, 200, competitiveStore.getTopPlayers(page1, category));
      return true;
    }

    if (req.method === 'GET' && pathname === '/api/score/replay') {
      if (!rl('compReplay', 20, 60000)) return true;
      const scoreId = String(uObj.searchParams.get('id') || '').trim();
      competitiveStore.loadReplayJson(scoreId).then((rep) => {
        if (!rep) { send(res, 404, { ok: false, error: 'Replay not found' }); return; }
        send(res, 200, { ok: true, replay: rep });
      }).catch(() => send(res, 500, { ok: false, error: 'Failed to load replay' }));
      return true;
    }

    if (req.method === 'GET' && pathname === '/api/front') {
      if (!rl('compatRead', 60, 60000)) return true;
      const stats = typeof getLiveStats === 'function' ? getLiveStats() : {};
      send(res, 200, {
        ok: true,
        messages: wallMessages.slice(),
        stats
      });
      return true;
    }

    if (req.method === 'POST' && pathname === '/api/sez') {
      if (!rl('wallPost', 10, 60000)) return true;
      const acc = getAuthAccount(req);
      if (!acc) { send(res, 401, { ok: false, error: 'Authentication required' }); return true; }
      const now = Date.now();
      const prev = wallCooldown.get(acc.usernameLower) || 0;
      if (now - prev < WALL_COOLDOWN_MS) {
        send(res, 429, { ok: false, error: 'Please wait before posting again.' });
        return true;
      }
      readJson(req, 4096).then((body) => {
        const text = sanitizePlainText(body && (body.message || body.text), WALL_MAX_LEN);
        if (!text) { send(res, 400, { ok: false, error: 'Message cannot be empty' }); return; }
        wallCooldown.set(acc.usernameLower, now);
        if (wallCooldown.size > 500) {
          for (const [k, ts] of wallCooldown.entries()) {
            if (now - ts > WALL_COOLDOWN_MS * 4) wallCooldown.delete(k);
          }
        }
        const entry = { author: acc.username, message: text, createdAt: now };
        wallMessages.unshift(entry);
        if (wallMessages.length > MAX_WALL_MESSAGES) wallMessages.length = MAX_WALL_MESSAGES;
        send(res, 200, { ok: true, entry });
      }).catch(() => send(res, 400, { ok: false, error: 'Invalid JSON' }));
      return true;
    }

    if (req.method === 'GET' && pathname === '/api/search/mods') {
      if (!rl('compatRead', 60, 60000)) return true;
      const q = sanitizePlainText(uObj.searchParams.get('q') || '', 64).toLowerCase();
      const page = Math.max(1, parseInt(uObj.searchParams.get('page') || '1', 10) || 1);
      const pageSize = 20;
      const allMods = Object.values((competitiveStore.state && competitiveStore.state.mods) || {})
        .map((m) => {
          const url = sanitizeHttpsUrl(m && m.mirrorUrl);
          if (!url) return null;
          return {
            mirrorUrl: url,
            chartCount: Array.isArray(m.hashes) ? m.hashes.length : 0,
            updatedAt: m.updatedAt || 0
          };
        })
        .filter((m) => m && (!q || m.mirrorUrl.toLowerCase().includes(q)))
        .sort((a, b) => b.chartCount - a.chartCount || b.updatedAt - a.updatedAt);
      send(res, 200, {
        ok: true,
        total: allMods.length,
        page,
        mods: allMods.slice((page - 1) * pageSize, page * pageSize)
      });
      return true;
    }

    return false;
  }

  return handleCompatRequest;
}

module.exports = {
  createCompatHandler,
  normalizeHue,
  sanitizeHttpsUrl
};
