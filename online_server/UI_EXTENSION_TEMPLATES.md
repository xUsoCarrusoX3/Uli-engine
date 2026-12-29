# Server UI Extension Templates

Optional pattern for custom/community servers (Node.js, Rust, Go, etc.) to add dynamic controls (toggles, header buttons, modal views, row actions) without hardcoding server-specific UI into the client.

## 1. Syncing Server Controls (`uiSync`)
After authentication, a custom server may send a declarative JSON descriptor listing optional controls:

```json
{
  "t": "uiSync",
  "cfg": [
    {
      "id": "example_toggle",
      "label": "Compact Mode",
      "toggleLabel": "UI",
      "kind": "bool",
      "val": false
    }
  ],
  "slot": {
    "id": "custom_panel",
    "label": "Community Info",
    "btnLabel": "Info"
  },
  "rowAction": {
    "id": "custom_row_btn",
    "label": "Details",
    "confirmTitle": "Confirm action",
    "confirmBody": "Proceed with this action?",
    "confirmLabel": "OK",
    "pendingNotice": "Sent."
  }
}
```

## 2. Declarative View Request & Response (`uiView` / `uiData` / `uiAct` / `uiSet`)
- Client sends `{ "t": "uiView", "tab": "overview", "q": "" }`.
- Server responds with `{ "t": "uiData", "title": "...", "activeTab": "...", "notice": "...", "tabs": [...], "rows": [...], "composer": {...}, "exportable": false }`.
  - Each `row` supports: `{ id, title, subtitle, detail, avatarUrl, avatarHash, avatarDirect, imageMode, actions: [{ id, label, kind, prompt, action?, url?, sha256? }] }`.
    - Setting `avatarUrl` + `avatarHash` (with `avatarDirect: true` or `imageMode: "wide"`) renders a fetched thumbnail in the row and full preview in the detail split pane.
    - Setting `actions[].prompt` opens a text input prompt modal before dispatching `uiAct`.
    - Setting `actions[].action = "installMod"` with `url` (and optional 64-hex `sha256`) prompts the user to download/extract an archive from an `allowedModHosts` domain.
  - Optional `composer`: `{ act, placeholder, btnLabel, maxLength, avatarUrl, avatarHash }` adds a bottom text input + submit button bar (with optional thumbnail) that dispatches `uiAct` with `input = text`.
- Client triggers actions with `{ "t": "uiAct", "act": "<actionId>", "ref": "<itemId>", "input": "", "tab": "<activeTab>", "q": "<filter>" }`.
- Client sends toggle updates with `{ "t": "uiSet", "id": "<cfgId>", "val": true }`.

## 3. Server-Driven Auth Form (`authForm`) & Declarative Controls
Before or during login, clients query `GET /api/server/info` (fallback `GET /api/server-info`).
When `authForm` is omitted or `null`, the client keeps its built-in authentication dialog untouched.
When a custom server provides `authForm`, the client dynamically replaces or extends the entire dialog — custom title, subtitle, accent color, paged input fields, optional masked inputs, inline field action buttons with cooldown timers, custom submit routing, and an expandable declarative action drawer — purely from JSON, with zero client rebuilds:

```json
{
  "ok": true,
  "name": "My Community Server",
  "description": "Custom ranked backend",
  "protocol": 1,
  "transports": ["websocket", "http_poll"],
  "theme": { "accent": "#3b82f6", "background": "#0b0e18" },
  "rulesUrl": "https://example.com/rules",
  "authForm": {
    "replaceDefault": true,
    "title": "Community Access",
    "subtitle": "Authenticate with this server",
    "switchLabel": "Custom Sign In",
    "submitLabel": "Continue",
    "submitEndpoint": "/api/auth/session",
    "fields": [
      { "id": "handle", "label": "HANDLE", "placeholder": "Display name", "maxLength": 20, "required": false },
      {
        "id": "identity",
        "label": "IDENTITY",
        "placeholder": "Account identifier",
        "maxLength": 96,
        "action": { "label": "Request", "endpoint": "/api/auth/challenge", "cooldownSec": 30, "sendFields": ["identity"] }
      },
      { "id": "token", "label": "CREDENTIAL", "placeholder": "Enter credential", "maxLength": 32, "masked": true }
    ]
  },
  "customButtons": [
    { "id": "rules", "label": "Rules", "action": "openUrl", "target": "https://example.com/rules" },
    { "id": "status", "label": "Notice", "action": "showToast", "target": "Season active" },
    { "id": "verify", "label": "Check", "action": "postEndpoint", "target": "/api/auth/check" }
  ]
}
```

### Schema Contract
- **`title` / `subtitle`**: replaces the login dialog header text when supplied.
- **`theme.accent`**: `#RRGGBB` hex color applied to the primary submit button.
- **`replaceDefault: true`**: hides the default credential form completely and renders only the server's `fields[]` and `submitLabel`.
- **`replaceDefault: false`**: preserves the default form and adds a toggle button labeled `switchLabel`.
- **`fields[]`**: `{ id, label, placeholder?, masked?, maxLength?, required?, imageUrl?, imageHash?, action? }`.
  - Automatically paginates at **3 fields per page** with `< Prev` / `Next >` controls when more than 3 fields are supplied; all field values stay persisted across pages and are sent together on submit.
  - Optional `imageUrl` + `imageHash`: fetches and renders a rounded thumbnail beside that field.
  - Optional inline `action`: `{ label, endpoint, cooldownSec?, sendFields? }` renders a button beside the field, triggers `POST <endpoint>` with the selected field values, and displays the server's `message` / `error` plus cooldown countdown.
- **`lobbySlot`** (optional): `{ id, label, action, target }` renders a compact header button inside the online lobby (`OnlineMenuState`) alongside the Leaderboard pill. When `action` is `"uiView"`, it opens the server's declarative panel (`OnlineServerViewSubState`).
- **Submit**: sends `POST <submitEndpoint>` with `{ [field.id]: value, ... }` and expects `{ "ok": true, "token": "<sessionToken>", "account": { "username": "...", "wins": 0, "matches": 0, "bio": "" } }`.
- **Path validation**: every endpoint must be a relative `/api/...` path (no `..`, `\`, or external origins).
- **Session persistence**: tokens returned by a custom server are stored scoped per server URL and attached automatically on WebSocket/HTTP requests (`x-uli-token`).
- **Safety cap**: up to `256` fields and `256` buttons per server response (anti-OOM ceiling; no practical limit for normal servers).

### `customButtons[]` Layout & Whitelisted Actions
- **1–3 buttons**: rendered directly as compact pills in the dialog header.
- **4+ buttons** (e.g. `15`, `30`, `50`+): collapsed behind an **`Actions (N)`** header button that opens an in-dialog frosted drawer with a **3×6 paged grid (18 buttons per page)** and `< Prev` / `Next >` navigation.
- Allowed `action` values:
  - `openUrl` (`https://` or local `http://localhost` / `http://127.0.0.1` only)
  - `showToast` (plain text status message)
  - `sendPacket` (triggers `uiAct` with `act = target` when authenticated)
  - `uiView` (requests declarative `uiView` tab `target` when authenticated)
  - `postEndpoint` (sends `POST <target>` with current form values JSON; shows `message`/`error` and authenticates automatically if response includes `ok: true` + `token`)
  - `installMod` (`https://` archive URL matching the server's declared `allowedModHosts[]`, optional 64-hex `sha256`; prompts user for explicit confirmation, enforces 256 MB cap, validates every redirect, extracts into `mods/` only)

Never execute untrusted remote code from server descriptors.

### Transport Layer & HTTP Bridge (Multi-Runtime Backends)
- Native desktop/Android clients connect over **WebSocket** (`ws://` / `wss://`) + REST HTTP by default.
- Servers written with alternative runtimes or HTTP/3 transports can also expose the lightweight HTTP polling bridge declared via `"transports": ["http_poll"]`:
  - `POST /api/transport/send?sid=<sessionId>` — body is any JSON client message (same schema as WebSocket messages).
  - `GET /api/transport/poll?sid=<sessionId>&cursor=<n>` — returns `{ "cursor": <next>, "messages": [ ...serverJsonMessages ] }`.

## 4. Server-Driven UI Layout (`uiLayout`)
`GET /api/server/info` can include an optional `uiLayout` object (or set `SERVER_UI_LAYOUT_JSON` on the Node server) to customize lobby and room layouts without rebuilding the client. All coordinates, scales, and actions are clamped and validated client-side:

```json
{
  "uiLayout": {
    "showHub": false,
    "showLeaderboard": true,
    "room": {
      "dockOffsetY": -20,
      "stageZoom": 0.72,
      "stageCenterX": 615,
      "stageFloorY": 870,
      "stageFloorScreenY": 486,
      "charScale": 1.15,
      "charOffsetX": 0,
      "charOffsetY": 0,
      "showNameplates": true,
      "showChatBubbles": true,
      "showStage": true,
      "showDock": true
    },
    "menuButtons": [
      {
        "id": "discord",
        "label": "Discord",
        "action": "openUrl",
        "target": "https://discord.gg/example",
        "x": 24,
        "y": 640,
        "w": 140,
        "h": 40,
        "bg": "#1d2434",
        "fg": "#e2e8f0"
      }
    ],
    "roomButtons": [
      {
        "id": "rules",
        "label": "Rules",
        "action": "showToast",
        "target": "Have fun!",
        "x": 24,
        "y": 64,
        "w": 100,
        "h": 34
      }
    ]
  }
}
```

### Safe Ranges & Behavior
- **`showHub`** (`bool`, default `true`): hides the globe Hub button in `OnlineMenuState` and redirects `OnlineHubState` back to `OnlineMenuState` if opened directly.
- **`showLeaderboard`** (`bool`, default `true`): shows/hides the Leaderboard button in the `OnlineMenuState` header.
- **`room`**:
  - `dockOffsetY`: `-420`..`220` (clamped vertically within screen bounds).
  - `stageZoom`: `0.35`..`2.2` (optional; falls back to client default when omitted).
  - `stageCenterX`: `-1500`..`3000` (optional).
  - `stageFloorY`: `-1000`..`2000` (optional).
  - `stageFloorScreenY`: `120`..`700` (optional).
  - `charScale`: `0.25`..`2.5` (multiplies character preview scale in room lobby).
  - `charOffsetX` / `charOffsetY`: `-600`..`600`.
  - `showNameplates` / `showChatBubbles` / `showStage` / `showDock` (`bool`, default `true`).
- **`menuButtons` / `roomButtons`**: up to `12` buttons per screen using the same whitelisted `customButtons[]` actions (`openUrl`, `showToast`, `sendPacket`, `uiView`, `postEndpoint`, `installMod`).
  - `x`: `0`..`1232`, `y`: `0`..`696`, `w`: `48`..`360`, `h`: `24`..`96`.
  - Optional `bg` / `fg`: `#RRGGBB` hex colors.
- LAN mode ignores remote `uiLayout` overrides.

## 5. Client Integration Points
- Pre-auth capabilities, dynamic `authForm`, `uiLayout`, and whitelisted buttons: `source/online/OnlineServerInfo.hx` + `source/online/substates/OnlineAuthSubState.hx` + `source/online/states/OnlineMenuState.hx` + `source/online/states/OnlineRoomState.hx` + `source/online/states/OnlineHubState.hx`.
- Post-auth declarative controls and custom server views (`uiSync` / `uiData` / `uiAct` / `uiSet`): `source/online/OnlineServerExt.hx`.
- Leaderboard, chart hashing, replay validation, and persistence schema: [COMPETITIVE_PROTOCOL.md](COMPETITIVE_PROTOCOL.md) and [DATABASE.md](DATABASE.md).
