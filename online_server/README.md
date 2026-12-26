# Uli Engine Online Server (Self-Hosted)

Open-source Node.js backend for running your own **Uli Engine** multiplayer, accounts, friends, profiles, mod sync, and competitive leaderboard server.

Full architecture, HTTP API, WebSocket protocol, storage schema, and reverse-proxy deployment guide: **[`../docs/SELF_HOSTING.md`](../docs/SELF_HOSTING.md)**.

## Included Features
- **Rooms & Multiplayer Relay**: Public/password rooms (6-character invite codes, up to 8 players), real-time gameplay sync, chat, emotes, voice signaling, and custom skins.
- **Accounts, Profiles & Friends**: Registration, scrypt-hashed passwords, persistent session tokens, bios, avatars (`/api/avatar/<user>`), friend requests/invites, win/match stats, and user reports.
- **Competitive Leaderboards per Chart**:
  - Deterministic chart canonicalization & SHA-256 hashing (`competitive.js`).
  - Anti-cheat replay re-simulation (Psych timing windows scaled by `playbackRate`, modifier checks, 4–9K ranked key cap, hazard note filtering).
  - Chart leaderboards filtered by period: **`all` (ALL TIME)**, **`week` (WEEKLY / 7 days)**, **`month` (MONTHLY / 30 days)**, plus optional `keys` and `side` (`bf`/`dad`/`all`) filters.
  - Global/period player rankings (`top-players`), mod URL indexing/matching, replay `.json.gz` storage, comments, and reports.
- **Server Manifest & Compatibility API**:
  - Public metadata & read/write aliases (`GET /api/server-info`, `/api/user/info`, `/api/top/song`, `/api/top/players`, `/api/score/replay`, `/api/front`, `/api/sez`, `/api/search/mods`, `POST /api/account/profile-hue`).
  - Optional `ENABLE_LEGACY_BASIC_AUTH=1` for `Authorization: Basic <user:token>` on self-hosted nodes.
- **Host-to-Guest Mod Streaming**: P2P coordination with chunked WebSocket relay fallback and optional ephemeral `.upak` HTTP drop.
- **Zero-dependency persistence**: Works out of the box with local disk JSON/gzip (`DATA_DIR`) or optional PostgreSQL (`DATABASE_URL`).

## Quick Start (Local)
```bash
cd online_server
cp .env.example .env
npm ci --omit=dev
npm start
```
Default endpoint: `ws://localhost:2567` and `http://localhost:2567`.

## Quick Start (Docker / Docker Compose)
```bash
cd online_server
docker compose up -d --build
```
To persist with PostgreSQL instead of local files, uncomment the `postgres` service in `docker-compose.yml` and set `DATABASE_URL` in `.env`.

## Connecting from Uli Engine
1. Open **Online Hub → Connection**.
2. Enter your server URL (`ws://127.0.0.1:2567`, `ws://<lan-ip>:2567`, or `wss://your-domain.com`) and click **Use**.
3. The choice **persists across restarts** until you press **Official**.
4. Accounts, sessions, avatars, friends, and competitive leaderboards are **isolated per server** (switching back to **Official** automatically restores your official account and official leaderboards).

## Environment Variables
See [`.env.example`](.env.example):

| Variable | Default | Purpose |
|---|---|---|
| `PORT` | `2567` | HTTP + WebSocket listen port |
| `DATA_DIR` | `./data` | Local storage directory for accounts, avatars, charts, replays, and state |
| `DATABASE_URL` | *(empty)* | Optional PostgreSQL connection string (tables auto-created on boot) |
| `ENABLE_EMERGENCY_DROP` | `0` | Set to `1` to enable ephemeral `.upak` HTTP upload/download relay |
| `EMERGENCY_DROP_HOST` | `localhost:<PORT>` | Public hostname returned in `/api/drop/<id>` URLs |
| `RESEND_API_KEY` / `BREVO_API_KEY` | *(empty)* | Optional transactional email keys for account email verification / reset codes |
| `EMAIL_FROM` | `Uli Online <noreply@example.com>` | Sender address when email keys are configured |

## Notes
- This public server package intentionally includes only the standard community server features. Custom moderation or administrative tooling is left to each server operator.
