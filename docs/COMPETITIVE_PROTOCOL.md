# Uli Engine Competitive Protocol

Reference spec for implementing compatible leaderboard, replay, and ranked backends (Node.js, Rust, Go, etc.).
See `online_server/competitive.js` and `online_server/competitiveStore.js` for the reference implementation.

## 1. Canonical Chart Hash (SHA-256)
Every chart is serialized deterministically before hashing so Haxe, Node.js, and Rust produce identical IDs:

```json
{
  "bpmMilli": 120000,
  "keys": 4,
  "lengthMs": 115200,
  "notes": [[1000, 0, 0, "", 1]],
  "sections": [[1, 0, 120000, 4000]],
  "speedMilli": 2500
}
```
- `notes` tuple: `[timeMs, lane, sustainMs, noteType, side]` (`side`: `1` = player, `0` = opponent).
- `notes` sorted by `(timeMs, side, lane, sustainMs, noteType)`.
- `bpmMilli`, `speedMilli`, `beatsMilli` use rounded integer milli-units (`value * 1000`).
- `lengthMs` is always derived from the maximum `timeMs + sustainMs` across notes.
- `psych_v1` format stores `0..keys-1` as player directly; legacy charts flip by `mustHitSection`.
- Hash is lowercase hex `SHA-256(UTF-8 canonical JSON)`.

## 2. REST Endpoints
Auth uses header `x-uli-token: <token>` (never query params).

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/api/competitive/chart/:chartHash` | Chart metadata, `ranked`, and `mirrorUrl` |
| `GET` | `/api/competitive/leaderboard?chartHash=<h>&page=1&keys=0` | Paginated chart leaderboard (20/page) |
| `GET` | `/api/competitive/top-players?page=1&category=all|week` | Global FP leaderboard (25/page) |
| `GET` | `/api/competitive/replay/:scoreId` | Saved replay JSON |
| `POST` | `/api/competitive/score/submit` | Submit replay + canonical chart for server-side validation |
| `POST` | `/api/competitive/mod-index` | Register chart hashes associated with an installed GameBanana or Google Drive mod URL |
| `POST` | `/api/competitive/mod-match` | Match a local mod's chart hash set (`>= 80%` overlap for multi-song mods, `1:1` for single-song) to a registered `mirrorUrl` |
| `POST` | `/api/competitive/report` | Submit a score/comment report |

## 3. Server-Side Replay Validation
Clients send raw press/release events `[timeMs, bindId, move]` (`move`: `0` = press, `1` = release).
The server never trusts client judgement windows or FP totals:

- **Fixed windows (scaled only by `playbackRate`):**
  - `Sick`: `<= 45 ms` (`1.00`, `350` score)
  - `Good`: `<= 90 ms` (`0.67`, `200` score)
  - `Bad`: `<= 135 ms` (`0.34`, `100` score)
  - `Shit`: `> 135 ms` up to `safeZoneMs` (`0.00`, `50` score, resets combo)
- **`safeFrames` clamp:** server clamps `safe_frames` to `[2, 10]` and flags `safe_frames_clamped` if `> 10.1`.
- **Blocked modifiers:** `overchart`, `botplay`, `practice`, `instakill`, `healthgain > 1`, `healthloss < 1`, `songspeed` outside `[0.25, 4.0]`.
- **Bot/macro heuristics:** non-monotonic inputs, near-zero press-delta variance, and inhuman hit precision.
- **FP v4:**
  `floor((1 + songDensity) * (notesHit / 200) * (1 + maxCombo / 2000) * (accuracy^3 / (1 + misses * 0.25)))`
- **Global FP:** sum of each player's **best ranked FP per `chartHash`** (replaying the same chart cannot stack duplicate FP).

## 4. Chart Fairness Filter
`evaluateChartFairness(canonicalObj, { isBase, side })` checks:
- Deduplicates stacked editor duplicates (same lane within `5 ms`).
- Ignores hazard note types (`hurt`, `mine`, `kill`, `death`, `bomb`).
- Rejects trivial farms (`noteCount < 25`, `length < 15s`, `maxLaneShare >= 0.80`, `laneEntNorm < 0.45`).
- Rejects extreme spam (`gapEnt < 0.35 && avgNps >= 8`, `avgNps > 28 * keyScale`, `activeNps > 32 * keyScale`, `peak2sNps > 75 * keyScale`, `sustainedHighSec >= 10 && avgNps > 20 * keyScale`, `dup5Ratio > 0.65 && dup5Count >= 100`, `chordSpamRatio > 0.70 && avgNps > 12 * keyScale`, `speed < 0.25 || speed > 8.0`).
- Soft-dampens `fpMultiplier` (`0.25..1.0`) for borderline repetitive/stacked/burst charts.
- Official base-game charts (`baseCharts.json`) are exempt.

## 5. Multi-Instance & Room Fairness
- One active authenticated socket per account (`SESSION_REPLACED` closes older sessions).
- `onlineCount` counts unique accounts and unique guest IPs (capped at 2 per IP so siblings/Wi-Fi still work).
- `joinRoom` checks `accountLower` (`ALREADY_IN_ROOM`) and limits same-IP players per room (`MAX_ROOM_PLAYERS_PER_IP = 2`).
