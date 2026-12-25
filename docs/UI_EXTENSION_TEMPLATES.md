# Server UI Extension Templates

Optional pattern for custom/community servers (Node.js, Rust, Go, etc.) to add dynamic controls (toggles, header buttons, modal views, row actions) without hardcoding server-specific UI into the client.

## 1. Syncing Server Controls (`extUiSync`)
After authentication, a custom server may send a declarative JSON descriptor listing optional controls:

```json
{
  "t": "extUiSync",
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

## 2. Declarative View Request & Response (`extUiView` / `extUiData` / `extUiAct`)
- Client sends `{ "t": "extUiView", "tab": "overview", "q": "" }`.
- Server responds with `{ "t": "extUiData", "tabs": [...], "rows": [...] }`.
- Client triggers actions with `{ "t": "extUiAct", "act": "<actionId>", "ref": "<itemId>", "input": "" }`.
- Client sends toggle updates with `{ "t": "extUiSet", "id": "<cfgId>", "val": true }`.

## 3. Minimal Client Hook
The public client ships a neutral no-op stub in `source/online/OnlineServerExt.hx` so custom builds compile cleanly without depending on any specific backend.
To hook your own community server:
1. Handle your custom message types inside `OnlineServerExt.handleServerMessage(t, msg)`.
2. Render widgets using existing `MiuixUI` and `OnlineUiKit` helpers (never execute untrusted remote code).
3. Whitelist allowed actions (`openUrl`, `showToast`, `sendPacket`, `openModal`).
