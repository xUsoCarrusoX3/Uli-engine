# Self-Hosting Uli Engine Online Server

This guide explains how to deploy your own independent **Uli Engine** online server with full support for:
- Accounts, session tokens, profiles, bios, avatars, and match stats
- Friend lists, friend requests, and room invites
- Public/private rooms, live gameplay sync, chat, emotes, voice signaling, and custom skins
- Per-chart competitive leaderboards (**ALL TIME**, **WEEKLY**, **MONTHLY**), canonical chart storage, replay `.json.gz` storage, and deterministic anti-cheat re-simulation
- Mod link indexing and hash-based mod matching
- P2P coordination and chunked Host-to-Guest mod streaming

---

## 1. Architecture Overview

Everything runs in a single Node.js (`>= 18`) process inside `online_server/`:

| File | Responsibility |
|---|---|
| `server.js` | HTTP API + WebSocket server, rooms, chat, gameplay relay, P2P signaling, rate limits |
| `accountStore.js` | Accounts (`scrypt` password hashes), tokens, bios, avatars, friends, reports, persistence |
| `competitive.js` | Canonical chart normalizer, SHA-256 chart hashing, fairness rules, 4–9K ranked rules, deterministic replay re-simulation |
| `competitiveStore.js` | Per-chart leaderboards (`all`/`week`/`month`), top players, chart/replay storage, mod index, comments, reports |
| `baseCharts.json` | Canonical chart hashes for base-game charts |
| `Dockerfile` / `docker-compose.yml` | Containerized deployment with persistent `./data` volume and optional PostgreSQL 16 |

### Per-Server Account & Leaderboard Isolation
When a player connects to a custom server in Uli Engine (**Online Hub → Connection → `Use`**):
- Both WebSocket traffic and HTTP requests (`/api/competitive/*`, `/api/avatar/*`) automatically target that server URL.
- The selected server URL persists locally until the player presses **Official**.
- Session tokens are stored per server origin; the client does **not** send your Official token to custom servers.
- Switching back to **Official** restores your official session, friends, avatars, and leaderboards.

---

## 2. Quick Deployment Options

### A. Local / LAN (Node.js)
```bash
cd online_server
cp .env.example .env
npm ci --omit=dev
npm start
```
Test health:
```bash
curl http://localhost:2567/rooms
```

### B. Docker Compose
```bash
cd online_server
cp .env.example .env
docker compose up -d --build
```
Local files persist inside `./data` (mapped to `/data` in the container).

### C. VPS with TLS (Caddy Example)
Clients connecting over the internet should use `wss://` (HTTPS). Put Caddy in front of port `2567`:
```caddyfile
online.example.com {
    reverse_proxy 127.0.0.1:2567
}
```
Players then connect using:
```text
wss://online.example.com
```

### D. PaaS (Render / Railway / Fly.io)
- Root directory: `online_server`
- Build command: `npm ci --omit=dev`
- Start command: `npm start`
- Attach a persistent disk mounted to `/data` (set `DATA_DIR=/data`) **or** attach a managed PostgreSQL database and set `DATABASE_URL`.

---

## 3. Storage Backends

### Local Disk (`DATA_DIR`, default `./data`)
```text
data/
  accounts.json (or accounts backup file)
  avatars/
  competitive/
    state.json          # charts index, mods index, scores, comments, reports
    charts/<hash>.json  # canonical chart JSON
    replays/<id>.json.gz
```

### PostgreSQL (`DATABASE_URL`)
When `DATABASE_URL` is configured, required tables are created automatically on startup (`uli_competitive_kv`, `uli_competitive_charts`, `uli_competitive_replays`, plus account tables managed by `accountStore.js`). Local disk writes remain active as an additional local mirror when writable.

---

## 4. HTTP API Reference

Authenticated endpoints accept the session token via header:
```http
x-uli-token: <session-token>
```

### General & Media
| Method | Path | Auth | Description |
|---|---|---|---|
| `GET` | `/rooms` | Public | Server metadata and public room summary |
| `GET` | `/api/avatar/<username>` | Public | Returns user's avatar image |
| `POST` | `/api/bug-report` | Public (rate-limited) | Optional crash/bug report submission |
| `POST` | `/api/drop` | Optional (`ENABLE_EMERGENCY_DROP=1`) | Upload ephemeral `.upak` bundle |
| `GET` | `/api/drop/<id>` | Optional (`ENABLE_EMERGENCY_DROP=1`) | Download ephemeral `.upak` bundle |

### Competitive Leaderboards & Profiles
| Method | Path | Auth | Parameters / Body |
|---|---|---|---|
| `GET` | `/api/competitive/chart/<chartHash>` | Public | Returns canonical chart metadata and ranked eligibility |
| `GET` | `/api/competitive/leaderboard` | Public | Query: `chartHash` (required), `page` (default `1`), `keys` (default `0` = all), `period` (`all` \| `week` \| `month`, default `all`), `side` (`all` \| `bf` \| `dad`, default `all`) |
| `GET` | `/api/competitive/top-players` | Public | Query: `page` (default `1`), `category` (`all` \| `week` \| `month`) |
| `GET` | `/api/competitive/replay/<scoreId>` | Public | Returns verified replay JSON |
| `GET` | `/api/competitive/comments` | Public | Query: `targetType` (`chart` \| `score`), `targetId`, `page` |
| `POST` | `/api/competitive/score/submit` | `x-uli-token` | Replay payload + `chart_hash` (or `canonical_chart`), `song`, `difficulty`, `mod_url` (or `modURL`), `gameplay_modifiers` (object or array), `inputs`. Re-simulated server-side before saving. |
| `POST` | `/api/competitive/mod-index` | `x-uli-token` | `{ modUrl, chartHashes, modGroups? }` — registers chart hashes for a GameBanana or Google Drive URL |
| `POST` | `/api/competitive/mod-match` | Public | `{ chartHashes }` — resolves a registered mod mirror URL from local chart hashes |
| `POST` | `/api/competitive/comments` | `x-uli-token` | `{ targetType, targetId, text, at? }` |
| `POST` | `/api/competitive/comments/delete` | `x-uli-token` | `{ commentId }` (users can delete their own comments) |
| `POST` | `/api/competitive/report` | `x-uli-token` | `{ targetType, targetId, reason }` |

### Server Manifest & Compatibility Endpoints
| Method | Path | Auth | Description |
|---|---|---|---|
| `GET` | `/api/server-info` | Public | Declarative server branding, theme colors, rules URL, mod search URL, and feature flags (configured via env vars; never executes remote code) |
| `GET` | `/api/user/info?name=<user>` | Public | Safe public profile (`name`, `bio`, `points`, `globalRank`, `avgAccuracy`, `profileHue`, `avatarUrl`, `wins`, `matches`, `joinedAt`, `lastSeenAt`) |
| `POST` | `/api/account/profile-hue` | `x-uli-token` | Sets profile color hue (`0–360`) |
| `GET` | `/api/top/song` | Public | Compat alias (`song`, `strum=1|2`, `page` 0-based, `category=all|week|month`, `keys`) |
| `GET` | `/api/top/players` | Public | Compat alias (`page` 0-based, `category=all|week|month`) |
| `GET` | `/api/score/replay?id=<scoreId>` | Public | Compat alias returning verified replay JSON |
| `GET` | `/api/front` | Public | Recent global wall messages + live server counts |
| `POST` | `/api/sez` | `x-uli-token` | Posts a sanitized plain-text message (max 240 chars, cooldown 8s) |
| `GET` | `/api/search/mods?q=&page=` | Public | Searches indexed `https://` mod URLs on this server |

- Optional legacy `Authorization: Basic <user:token>` header support can be enabled per self-hosted server with `ENABLE_LEGACY_BASIC_AUTH=1`.

### Example: Fetching Weekly Leaderboard
```bash
curl "http://localhost:2567/api/competitive/leaderboard?chartHash=<64-hex>&page=1&keys=0&period=week"
```

---

## 5. WebSocket Protocol Summary

Connect to `ws://<host>:<port>` or `wss://<host>`. All control messages are JSON objects with a `t` message type.

### Handshake
Client sends:
```json
{
  "t": "hello",
  "protocol": 1,
  "name": "Player",
  "version": "5.5.1",
  "platform": "linux"
}
```
Server responds with `{ "t": "welcome", ... }`.

### Message Groups
- **Accounts & Profiles**: `authRegister`, `authLogin`, `authTokenLogin`, `authLogout`, `authChangePassword`, `authSetEmail`, `authRequestResetCode`, `authResetPasswordWithCode`, `updateBio`, `uploadAvatar`, `removeAvatar`, `getProfile`, `setName`, `setSkin`, `setVoiceConsent`, `reportUser`
- **Friends & Invites**: `friendsList`, `friendAdd`, `friendAccept`, `friendDecline`, `friendRemove`, `friendInvite`
- **Rooms & Lobby**: `listRooms`, `createRoom`, `joinRoom`, `leaveRoom`, `updateRoom`, `transferHost`, `kickPlayer`, `banPlayer`, `setSongSelector`, `swapSide`, `chat`, `setLobbyReady`, `lobbyPose`, `lobbyEmote`, `lobbyMove`, `voiceState`, `voiceSpeak`, `voiceOffer`
- **Mod Streaming & P2P**: `selectSong`, `modStatus`, `resyncSong`, `modRequest`, `modAck`, `modComplete`, `modCancel`, `p2pOffer`, `p2pFallback`, `modSeedFallback`, `p2pDropUrl`, `peerSkinManifest`, `requestPeerSkin`
- **Gameplay Sync**: `startMatch`, `playerReady`, `noteHit`, `noteMiss`, `strumPlay`, `charPlay`, `clockSync`, `mechKey`, `fpsUpdate`, `playerEnded`, `returnLobby`, `ping`

---

## 6. Anti-Cheat & Ranked Eligibility
- Chart hashes are computed deterministically from normalized note streams (`chartHash` = SHA-256).
- Only `4K`–`9K` effective key counts are eligible for ranked FP (custom `portkeys` outside `4–9` are rejected/unranked).
- Common unpressable/hazard note types (`hurt`, `mine`, `kill`, `death`, `bomb`, `chocolate`, `poison`, `spike`, `trap`, `danger`, `no_hit`, `dont_hit`, `unpressable`) are ignored in accuracy/miss simulation.
- Replays are deterministically re-simulated on the server before updating leaderboards.

---

## 7. Security Recommendations
- Always terminate TLS (`wss://` / `https://`) in production using Caddy, Nginx, Cloudflare, or a managed PaaS proxy.
- Use `DATABASE_URL` or a backed-up persistent volume for `DATA_DIR` so accounts and replays survive container restarts.
- Keep `ENABLE_EMERGENCY_DROP=0` unless you explicitly need temporary HTTP `.upak` relay fallback.
- Do **not** commit `.env`, `data/`, or database backups to version control.
- This repository does not ship private/owner moderation panels or administrative tooling; if your community requires custom moderation workflows, implement them separately with your own authentication and access controls.
