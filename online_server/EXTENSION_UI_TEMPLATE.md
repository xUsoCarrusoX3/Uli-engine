# Uli Engine Server Extension & UI Template

This guide describes every declarative hook supported by Uli Engine clients (`v5.6.2+`) so any community or self-hosted server can customize menus, lobbies, moderation actions, mod downloader sources, and network routing without modifying or recompiling the game client.

All descriptors are returned from `GET /api/server/info` (fallback `GET /api/server-info`) or live room/hub payloads. Every action is strictly validated against a client-side whitelist; servers cannot execute arbitrary code on clients.

---

## 1. `GET /api/server/info` Schema

```json
{
  "ok": true,
  "name": "Community Server",
  "description": "Custom regional node",
  "protocol": 1,
  "transports": ["websocket", "webtransport"],
  "netPolicy": {
    "pingSource": "control",
    "transferPolicy": "p2p_first",
    "dropRelayUrl": "",
    "allowedDropHosts": []
  },
  "theme": {
    "accent": "#3b82f6",
    "background": "#0b0e18"
  },
  "rulesUrl": "https://example.com/rules",
  "modsSearchUrl": "",
  "modSources": [
    {
      "id": "community",
      "label": "Community",
      "searchUrl": "https://mods.example.com/api/search",
      "replaceDefault": false
    }
  ],
  "allowedModHosts": ["cdn.example.com"],
  "authForm": null,
  "lobbySlot": null,
  "customButtons": [],
  "uiLayout": {
    "showHub": true,
    "showLeaderboard": true,
    "room": {
      "dockOffsetY": 0,
      "stageZoom": null,
      "stageCenterX": null,
      "stageFloorY": null,
      "stageFloorScreenY": null,
      "charScale": 1.0,
      "charOffsetX": 0,
      "charOffsetY": 0,
      "showNameplates": true,
      "showChatBubbles": true,
      "showStage": true,
      "showDock": true
    },
    "menuButtons": [],
    "roomButtons": []
  }
}
```

---

## 2. Declarative Button & Action Schema

Any button inside `customButtons`, `lobbySlot`, `uiLayout.menuButtons`, `uiLayout.roomButtons`, `OnlineHubState` `profile.actions`, or leaderboard `scores[i].actions` uses the same descriptor:

```json
{
  "id": "ban_user",
  "label": "Ban User",
  "action": "postEndpoint",
  "target": "/api/competitive/admin/ban-user",
  "confirm": "Ban @player and revoke active sessions?",
  "danger": true,
  "payload": { "username": "player" }
}
```

### Allowed `action` values
| Action | Purpose | Validation |
|---|---|---|
| `openUrl` | Opens external URL in browser | Must be valid `https://` |
| `showToast` | Shows an in-game notification toast | Plain text, max 240 chars |
| `sendPacket` | Sends WebSocket `uiAct` event to server | Connected non-LAN server |
| `uiView` | Opens optional server-driven tabbed panel (`OnlineServerExt.openServerView`) | Fetches live rows via WS `uiView` |
| `postEndpoint` | Sends authenticated HTTP `POST` (`x-uli-token`) | Must be relative `/api/...` path |
| `installMod` | Prompts user and installs HTTPS archive into `mods/` | Requires `allowedModHosts`; optional 64-char `sha256` |

### Optional safety fields
- `confirm`: Shows `OnlineConfirmSubState` before executing the action.
- `danger`: Highlights the button and modal confirm button in red.
- `payload`: Up to 8 scalar fields (`string`, `number`, `bool`) merged into `postEndpoint` JSON body.

---

## 3. Server-Driven Hub Moderation Actions

`OnlineHubState` renders server-supplied `actions` on:
- Player profiles (`GET /api/hub/player` -> `profile.actions`, up to 3 buttons).
- Player score rows (`GET /api/hub/player` -> `scores[i].actions`, up to 2 compact buttons).
- Chart leaderboard rows (`GET /api/competitive/leaderboard` -> `scores[i].actions`, up to 2 compact buttons).

### Security requirement
Always authorize moderation on the server:
1. Only include `actions` in API responses when the request's `x-uli-token` belongs to an account with `role == "admin"` (or your own moderator role).
2. Re-verify the caller's token and role inside every mutation endpoint (`POST /api/competitive/admin/ban-user`, `/unban-user`, `/delete-score`, `/update-score`, `/chart-rank`, `/resolve-report`). Never trust UI visibility as authorization.

Built-in admin endpoints in `online_server/`:
- `GET  /api/competitive/admin/reports`
- `POST /api/competitive/admin/chart-rank`
- `POST /api/competitive/admin/update-score`
- `POST /api/competitive/admin/delete-score` (recalculates player FP after removal)
- `POST /api/competitive/admin/resolve-report`
- `POST /api/competitive/admin/ban-user`
- `POST /api/competitive/admin/unban-user`

---

## 4. Custom Mod Downloader Sources (`modSources`)

To add or replace catalog sources in the in-game Downloader (`GameBananaBrowserState`), return `modSources` (or `modsSearchUrl`) from `/api/server/info` and list permitted download domains in `allowedModHosts`.

Scraping must run **on your server**, never on the client. Your search endpoint receives `?q=<query>&page=<page>` and returns JSON:

```json
{
  "ok": true,
  "mods": [
    {
      "id": 101,
      "name": "Example Mod",
      "author": "Creator",
      "category": "Full Week",
      "version": "1.0",
      "thumbUrl": "https://cdn.example.com/thumb.png",
      "downloadUrl": "https://cdn.example.com/mod.zip",
      "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
      "pageUrl": "https://mods.example.com/mods/101",
      "likes": 42
    }
  ]
}
```

Security guarantees enforced by the client:
- `searchUrl` must be relative `/api/...` or public `https://` (no `localhost`, private IPs, or path traversal).
- `downloadUrl` always opens `CustomModInstaller.promptAndInstall` showing server, host, URL, and `sha256`.
- Only hosts listed in `allowedModHosts` are downloaded; redirects are re-validated (max 5), size is capped at 256 MB, and archives extract strictly into `mods/`.
- Corrupt or malformed `sha256` metadata clears `downloadUrl`.
- `pageUrl` without `downloadUrl` always shows a confirmation modal (red warning for unrecognized hosts).

---

## 5. Network Routing Policy (`netPolicy`) & WebTransport

Configure `[net_policy]` in `config.toml` or via environment variables:

| Env Var | Values | Default | Behavior |
|---|---|---|---|
| `PING_SOURCE` | `control` \| `edge` | `control` | `control` reports WS RTT; `edge` reports WebTransport edge RTT (falls back to `control`). |
| `TRANSFER_POLICY` | `p2p_first` \| `edge_first` \| `edge_only` | `p2p_first` | `p2p_first`: direct P2P -> public drops. `edge_first`: `DROP_RELAY_URL` -> direct P2P -> public drops. `edge_only`: `DROP_RELAY_URL` only. |
| `DROP_RELAY_URL` | `https://...` | `""` | Optional HTTPS multipart upload endpoint advertised as `server_edge`. |
| `ALLOWED_DROP_HOSTS_JSON` | JSON array or CSV | `[]` | Extra HTTPS hostnames trusted for mod bundle drop downloads. |

WebTransport (`config.toml` `[webtransport]` or `WT_*` env vars):
- `mode = "shared"`: WS and WebTransport clients share the exact same rooms, chat, and handlers in one Rust binary.
- `mode = "relay"`: standalone ticket-authenticated UDP relay (`WT_SHARED_SECRET`).

---

## 6. Custom Admin Panel Integration

The public `online_server/src/admin_nsfw.rs` ships as a clean stub without private moderation internals. To mount your own web dashboard at `ADMIN_PANEL_PATH` (default `/admin`), replace `handle_admin_fallback` and protect it with `ADMIN_PANEL_KEY` (or reuse `account.role == "admin"` session auth). Optional hooks are also provided for avatar moderation (`moderate_avatar_image`) and password recovery email (`send_recovery_email_https`).

---

## 7. Competitive Integrity & Hash Validation

- Chart identity uses canonical chart hashes stored in `data/competitive/` (base charts + community index).
- Replays are verified server-side against chart hash, scoring rules, and anti-cheat checks before updating leaderboards and player FP.
- Client build-hash gating is disabled by default in the public template (`REQUIRE_OFFICIAL_HASH=0`, empty `OFFICIAL_RELEASE_SOURCE_HASHES`). Operators who want strict build gating can set `REQUIRE_OFFICIAL_HASH=1`, `ULI_BUILD_SIG_SALT`, and populate `OFFICIAL_RELEASE_SOURCE_HASHES` / `OFFICIAL_RELEASE_COMMITS` in `online_server/src/util.rs`.
