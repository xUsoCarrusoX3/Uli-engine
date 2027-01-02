# Uli Engine v5.7.2

- Lane Underlay (New Option): Added a configurable Lane Underlay opacity slider (0%–100%, off by default) under Visuals for the player strumline.
- Better V slice compatibility
- Stress (Pico Mix) Fixed
- fixed P2P socket close race / Android SIGSEGV, improved uli-wt-client disconnect detection and voice chat stability, enabled Android cleartext HTTP for compatible endpoints, and added early crash breadcrumbs to AndroidCrashHandler.
- GF new skin selector (Options -> Visuals -> GF Skin; put skin folders in `mods/gfSkins/<name>/`)
- Listen CNE songs fixed

# Uli Engine v5.7

- **Codename Mod Menus (Beta):** Launch custom Codename Engine mod menus from the Mods screen
- **Native WebTransport:** Enabled across Windows, Linux, and Android for faster online sync
- **Online Rooms:** Auto-start when everyone is ready, custom guest nickname prompt, and redesigned context menu icons
- **Gameplay & Sync Fixes:** Dynamic multi-key support on both sides, teammate character swaps, skin dedup/hide-show fixes, and Codename/TexturePacker stage & alignment fixes

# Uli Engine v5.6.2

- new online rust server
- 7z extraction support

# Uli Engine v5.6.1

## Online
- [NEW] Added native in-game **Uli Hub** (explore charts, leaderboards, profiles, and replays)
- [NEW] Added build-hash and equipped-skin tracking for competitive replays
- [NEW] Added declarative server `uiLayout` customization for online menus
- [UPD] Replaced preset score-report buttons with free-text reporting
- [UPD] Clearer ranked status messages
- [FIX] Fixed replay playback accuracy, sustain handling, and skin sync when watching replays
- [FIX] Removed stray online status dots and cleaned up profile and hub UI
- [FIX] Fixed long in-match chat messages truncating instead of wrapping inside bubbles

## Mod Downloader & Transfers
- [NEW] Added recursive Google Drive folder downloads (no ZIP needed, up to 2,500 files / 2 GB)
- [NEW] Added isolated browser import (Beta) for MediaFire and external archive mirrors
- [NEW] Enabled Google Drive folder auto-mirror and manual MediaFire/Drive folder mirror button in rooms
- [PERF] Faster LZ4 compression and decompression for direct multiplayer transfers (8-byte match copy, adaptive skip, zero-alloc upload scratch buffer)

## Menu, Gameplay & Compatibility
- [NEW] Added Main Menu Music selector (`mods/CustomMusicMenu/`)
- [NEW] Added **Swaps: ON/OFF** toggle in Character Studio to lock or allow mid-song swaps on your custom skin
- [FIX] Fixed locked custom skins disappearing or shifting during mid-song V-Slice and CNE swaps
- [FIX] Fixed Keep Pitch initialization in CNE mods
- [FIX] Fixed Story Menu fallback crash on `FlxImageFrame`
- [FIX] Fixed Linux clipboard paste returning only the first copied link (Wayland / XWayland)

## Performance & Fixes
- [PERF] Precomputed core shader math for faster frame rendering
- [PERF] Improved Automatic Shader Quality (spike-resistant EMA, bad-frame ratio check, ping-pong backoff, and skips no-op tiers)
- [PERF] Fixed memory leaks, lag spikes, and pruned server rate-limit maps
- [PERF] Stripped packaged Linux ELF binaries

# Uli Engine v5.6

## Online & UI
- [NEW] Overhauled Character Selector and Online Results screens (stage concept & layout inspired by @Snirozu — Psych Online)
- [UPD] Improved the Skins section in the Mod Downloader

## Mod Downloader
- [NEW] Added Google Drive file/folder scraping for GameBanana alternate sources
- [PERF] Much faster GameBanana downloads with 4x parallel Range streaming and 256 KB write buffers (it was really slow — no one told me bruh)

## Compatibility & Fixes
- [UPD] Major CNE compact fixes
- [FIX] Aligned competitive replay simulation and local playback with PlayState hit rules
- [PERF] Eliminated redundant GC stalls when switching between Freeplay categories and song list on Android

# Uli Engine v5.5.4

## Performance & Mobile
- [PERF] Cut peak RAM usage on Android 4 GB devices (GPU-only large textures with transparent CPU pixel-read fallback, major GC + memory trim on heavy songs)
- [PERF] Serialized giant PNG decoding in LoadingState and freed Freeplay memory before song launch
- [NEW] Added Automatic Shader Quality option (auto-adjusts shader resolution dynamically)
- [FIX] Hardened Vorbis Audio Streaming (`NativeAudioSource` FIFO buffer queue + pause/resync fixes)

## Compatibility & Shaders
- [FIX] Fixed GLSL ES 1.00 local array initializers and poisoned null shader precompile cache causing black screens on Android
- [FIX] Fixed Psych 1.0.4 NoteSplash RGB mask detection and Lua slot-0 recycling
- [FIX] Fixed Codename Engine botplay health-drain kills, song-end state transitions, and 20:9 widescreen overlay wings
- [FIX] Fixed V-Slice HScript callback signatures and camera follow/zoom parity

## Online
- [UPD] Faster P2P relay fallback, deferred skin sync during song load, and automatic mod list refresh after downloads
- [FIX] Enabled full declarative server UI extensions (`uiSync`, `uiData`, `uiView`, `authForm`, `installMod`) in public builds

# Uli Engine v5.5.3

- Better V slice & CNE compact & Bug fixes

# Uli Engine v5.5.2

## Highlights
- [FIX] Improved V-Slice and Codename compatibility (cameras, shaders, scripts, scripted classes, and events)
- [FIX] Fixed Linux audio output hot-switching and texture upload diagnostics
- [UPD] Improved online sync, multi-player judgements, lobby staging, and leaderboard deduplication
- [FIX] Improved mod importer stability and download overlay input handling

# Uli Engine v5.5.1

- Online fixes

# Uli Engine v5.5

## Highlights
- [UPD] Improved performance
- [NEW] Added mod downloader and GameBanana / Google Drive mod linker
- [FIX] Fixed memory leak
- [NEW] Ranked system (beta)
- [NOTE] Still no password recovery system lol
- [UPD] Better online transfer
- [UPD] Better V-Slice compat
- [NEW] Added Linux build and Linux patch
