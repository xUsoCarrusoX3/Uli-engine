<p align="center">
  <img width="128" height="128" src="art/icons/icon_fnf_rounded.png" alt="Uli Engine">
</p>

<h1 align="center">Uli Engine</h1>

<p align="center">
  Cross-platform <b>Friday Night Funkin'</b> engine built on <b>Psych Engine 1.0.4</b> for <b>Windows</b>, <b>Linux</b>, and <b>Android</b>.
</p>

---

## Highlights
* **Online & Local Wi-Fi (LAN) Multiplayer** — Up to 8 players across Windows, Linux, and Android with live song/mod sharing (P2P & progressive relay), automatic ready-up match start, custom skins, voice chat, emotes, chat, competitive leaderboards, and replays.
* **Multi-Engine Mod Compatibility** — Psych Engine `0.6.3 – 1.0.4`, plus **Codename Engine** and **V-Slice** compatibility layers (including multi-key charts, custom stages, and animated icons).
* **Native C++ Mod Optimizer** — Shrinks heavy mod images and audio right inside the engine.
* **Built-In Mod Importer** — Import `.zip`, `.rar`, `.7z`, and `.tar` mods directly from the Mods Menu.
* **Visual Editors** — Stage Creator, Modchart Editor, Character Editor, and live `1K–9K` Chart Recorder.
* **Mobile & Controller Ready** — Widescreen support (`20:9` / ultrawide), touch hitboxes & swipe replay speed controls, gamepad support, and low-RAM tuning.
* **Open Online Backend (`online_server/`)** — Self-hostable **Rust** (`axum` + Tokio + optional `wtransport` WebTransport HTTP/3) server for community & regional nodes, with competitive rankings, build hash validation, declarative Hub UI, and custom mod-source extensions.

---

## Downloads
Get the latest **Windows**, **Linux**, and **Android** builds from [**Releases**](https://github.com/xUsoCarrusoX3/Uli-engine/releases/latest).

---

## Building from Source

### Prerequisites
* **Haxe 4.3.6** (pinned version used by CI)
* **Windows**: Visual Studio Build Tools (`Desktop development with C++`)
* **Linux**: `g++`, `git`, `libvlc-dev`, `libvlccore-dev`, and standard OpenGL / SDL2 / ALSA / PulseAudio development packages
* **Android**: Android SDK (`platform-33`, `build-tools 33.0.2`), **NDK r21e (`21.4.7075529`)**, and **JDK 17**
* **Optional WebTransport (`-DULI_WT`)**: Rust toolchain (`rustup` / `cargo`) to build the `native/uli-wt` static library (`uli-wt-client`)

### Setup & Compile
1. Install pinned Haxe libraries using the scripts in [`setup/`](setup/):
   * Windows: `setup\windows.bat`
   * Linux / macOS: `setup/unix.sh`
2. *(Optional)* Build the native WebTransport static library in `native/uli-wt` if compiling with `-DULI_WT`.
3. Compile with Lime:
   ```bash
   # Windows (64-bit)
   lime build windows -release -DFULL_ASSETS

   # Linux (64-bit)
   lime build linux -release -DFULL_ASSETS

   # Android (Universal arm64-v8a + armeabi-v7a)
   lime build android -release -DFULL_ASSETS
   ```
   To enable native WebTransport on any target, append `-DULI_WT "-DULI_WT_DIR=/path/to/native/uli-wt"`.

See [`docs/BUILDING.md`](docs/BUILDING.md) for platform-specific packages and troubleshooting.

---

## Self-Hosting an Online Server (Regional / Community Nodes)
The multiplayer backend lives in [`online_server/`](online_server/) (written in **Rust**) and can be self-hosted as a standalone or regional node (for example, low-latency nodes in Asia, Europe, or the Americas):

```bash
cd online_server
cargo build --release
PORT=2567 DATA_DIR=./data ./target/release/uli-online-server
```

Or with Docker:
```bash
cd online_server
docker build -t uli-online-server .
docker run -p 2567:2567 -v "$PWD/data:/app/data" uli-online-server
```

The server listens on port `2567` by default (`ws://localhost:2567`) and supports optional WebTransport (`wtransport`) UDP/HTTP/3 alongside WebSockets in a single binary. See [`online_server/README.md`](online_server/README.md) for environment variables and `config.toml`, [`docs/SELF_HOSTING.md`](docs/SELF_HOSTING.md) for deployment guides, and [`online_server/EXTENSION_UI_TEMPLATE.md`](online_server/EXTENSION_UI_TEMPLATE.md) for declarative Hub menus, custom mod sources, and `netPolicy`.

---

## Credits

### Uli Engine
* **xUsoCarrusoX3** — Creator & Maintainer.

### Psych Engine & Upstream Contributors
* **Shadow Mario** — Main Programmer and Head of Psych Engine.
* **Riveren** — Main Artist and Animator of Psych Engine.
* **crowplexus**, **EliteMasterEric**, **MAJigsaw77**, **CheemsAndFriends**, **SqirraRNG**, **Keoiki**, **Kamizeta**, **MaxNeton**, **iFlicky**, **superpowers04**, **KadeDev**, **bbpanzu**.

### Friday Night Funkin'
* **The Funkin' Crew Inc.** (**ninjamuffin99**, **PhantomArcade**, **evilsk8r**, **Kawai Sprite**, and contributors) — Creators of the original **Friday Night Funkin'** game, characters, music, and artwork.

### Community Inspiration
* **Snirozu** (**Psych Online**) — Character selector stage concept and layout inspiration.

---

## License & Disclaimer
Uli Engine is an **unofficial, non-commercial fan project** built on **Psych Engine 1.0.4** and **Friday Night Funkin'**, and is not affiliated with or endorsed by **The Funkin' Crew Inc.**

* **Source Code** (`source/`, `online_server/`, `native/`, `templates/`, `setup/`): Licensed under the **Apache License 2.0** (see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE)).
* **Original Friday Night Funkin' Assets & Trademarks** (`assets/`): **All Rights Reserved** by **The Funkin' Crew Inc.** and their respective rights holders (excluded from the Apache License 2.0).
