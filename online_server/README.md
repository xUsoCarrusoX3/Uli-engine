# Uli Engine Online Server

Open-source Node.js WebSocket relay, account store, and Host-to-Guest mod sync server for **Uli Engine**.

## Features
- Public and password-protected rooms with 6-character invite codes (up to 8 players).
- Real-time multiplayer gameplay sync, chat, emotes, voice relay, and custom skins.
- Streaming Host-to-Guest mod/song sync with P2P coordination and chunked relay fallback.
- Cross-platform Windows & Android support over `ws://` and `wss://`.
- Configurable regional hosting (China, Asia, Europe, Americas).

## Run Locally
```bash
cd online_server
npm install
npm start
```
Default port is `2567` (`ws://localhost:2567`).

## Run with Docker (Regional / Community Nodes)
```bash
cd online_server
docker build -t uli-online-server .
docker run -p 2567:2567 uli-online-server
```

## Connecting from Uli Engine
- **Direct IP / LAN**: Enter the server IP or `ws://<host>:2567` in the Online menu's Direct Join bar.
- **Custom / Regional Builds**: Point `DEFAULT_SERVER_URL` in `source/online/OnlineManager.hx` (or `online_server/servers.txt`) to your `ws://` or `wss://` endpoint.

## Optional Environment Variables
| Variable | Default | Purpose |
|---|---|---|
| `PORT` | `2567` | HTTP/WebSocket listen port |
| `DATA_DIR` | `./data` | Local directory for account and avatar storage when `DATABASE_URL` is unset |
| `DATABASE_URL` | *(empty)* | Optional PostgreSQL connection string for persistent accounts |
| `ENABLE_EMERGENCY_DROP` | `0` | Set to `1` to enable temporary `.upak` HTTP relay fallback |
