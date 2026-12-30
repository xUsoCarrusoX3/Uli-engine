# Uli Engine Online Server (Rust + axum)

Rust + `axum` + Tokio implementation of the Uli Engine online backend in `online_server/`, replacing the previous Node.js server with protocol and data-format parity.

## Features

- Public and password-protected rooms, 6-char invite codes, chat, emotes, lobby actions, skins, team swap, kick/ban/host transfer.
- Song selection, modchart metadata, `modStatus`/`modRequest`/`modAck`/`modComplete`, host-to-guest chunk relay, P2P signaling, voice signaling and binary relay.
- Full gameplay sync (`startMatch`, `enterPlayState`, `startSong`, `clockSync`, `fpsUpdate`, `playerEnded`, `matchResults`, `returnLobby`).
- Accounts, recovery codes, friends, profiles, avatar moderation, reports, bug reports, net audits, suggestions, IP bans.
- Competitive engine (`baseCharts.json`, chart fairness, replays, leaderboards, mod index/match, hub/compat APIs).
- Optional backup persistence (set `GITHUB_BACKUP_REPO` + `GITHUB_BACKUP_TOKEN`), admin route placeholder (`admin_nsfw.rs`, `/admin`), and optional emergency drop relay.
- Declarative UI, Hub moderation actions, custom mod downloader sources (`SERVER_MOD_SOURCES_JSON`), and `netPolicy` routing — see [`EXTENSION_UI_TEMPLATE.md`](EXTENSION_UI_TEMPLATE.md).
- Optional embedded WebTransport (`wtransport`) UDP relay when `WT_BIND` is set.

## Build and Run

```bash
cd online_server
cargo build --release
PORT=2567 DATA_DIR=./data ./target/release/uli-online-server
```

## Configuration (`config.toml`)

One binary can run WebSocket-only (default / Render), WebTransport-only, or both sharing the exact same rooms (`AppState`):

```bash
cp config.example.toml config.toml
SERVER_CONFIG=./config.toml ./target/release/uli-online-server
```

- `webtransport.mode = "shared"`: WebTransport clients (`u32` LE length-prefixed JSON on the control bi-stream + datagram `PING`/`PONG` and voice) join the exact same rooms and handlers as WebSocket clients.
- `webtransport.mode = "relay"`: standalone ticket-authenticated UDP relay for split deployments.
- Environment variables always override `config.toml`.

## Key Environment Variables

| Variable | Default | Purpose |
|---|---|---|
| `SERVER_CONFIG` | `./config.toml` (optional) | Path to TOML config file |
| `WS_ENABLED` / `WS_BIND` | `true` / `0.0.0.0` | Toggle/bind WebSocket HTTP server |
| `PORT` | `2567` | HTTP/WebSocket listen port |
| `DATA_DIR` | `./data` | Local accounts, avatars, and reports directory |
| `TOKIO_WORKER_THREADS` | CPU count | Tokio worker thread count |
| `VERSION_JSON` | auto-detect | Local `version.json` override |
| `REQUIRE_OFFICIAL_HASH` | `0` | Require client source-hash / commit verification when set to `1` |
| `ULI_BUILD_SIG_SALT` | unset | Optional HMAC/SHA-256 salt for custom release build signatures |
| `GITHUB_BACKUP_REPO` | unset | Optional `owner/repo` for JSON backup sync (`GITHUB_BACKUP_TOKEN` required) |
| `SERVER_MOD_SOURCES_JSON` | `[]` | JSON array of custom mod downloader sections (`{id, label, searchUrl, replaceDefault?}`) |
| `SERVER_ALLOWED_MOD_HOSTS_JSON` | `[]` | JSON array of HTTPS domains allowed for `installMod` / custom sources |
| `ADMIN_PANEL_KEY` | unset | Optional key protecting the `/admin` template endpoint |
| `ADMIN_PANEL_PATH` | `/admin` | Admin panel route |
| `WT_ENABLED` | `false` (`true` if `WT_BIND` set) | Enable embedded WebTransport server |
| `WT_MODE` | `shared` | `shared` (same rooms as WS) or `relay` (ticket relay) |
| `WT_BIND` | unset | UDP bind address (e.g. `0.0.0.0:4433`) |
| `WT_ENDPOINT` / `WT_EDGE_URL` | unset | Advertised WebTransport endpoint URL |
| `WT_SHARED_SECRET` | unset | HMAC-SHA256 secret for `wtTicket` |
| `WT_CERT` / `WT_KEY` / `WT_CERT_SHA256` | auto self-signed | TLS cert/key and SHA-256 fingerprint |
| `PING_SOURCE` | `control` | `[net_policy]` RTT source advertised to clients: `control` (WS) or `edge` (WebTransport) |
| `TRANSFER_POLICY` | `p2p_first` | `[net_policy]` transfer routing: `p2p_first` (default), `edge_first` (edge -> P2P -> drops), or `edge_only` |
| `DROP_RELAY_URL` | unset | Optional HTTPS drop upload endpoint advertised as `server_edge` |
| `ALLOWED_DROP_HOSTS_JSON` | `[]` | JSON array (or comma-separated list) of extra trusted HTTPS drop hostnames |
| `RUST_LOG` | `uli_online_server=info` | Tracing filter |

## Health Check and Docker

- `GET /health` returns server status including `"runtime": "rust"`.
- Render deploys via `online_server/Dockerfile` (`runtime: docker`, `rootDir: online_server`, `dockerfilePath: ./Dockerfile`).

```bash
docker build -t uli-online-server .
docker run --rm -p 2567:2567 -v "$PWD/data:/app/data" uli-online-server
```

## Tests

```bash
PARITY_FIXTURE=/path/to/parity_fixture.json cargo test parity_against_node_fixture -- --nocapture
```
