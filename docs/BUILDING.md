# Uli Engine Build Instructions

* [Prerequisites](#prerequisites)
* [Installing Dependencies](#installing-dependencies)
* [Haxelib Setup](#haxelib-setup)
* [Compiling](#compiling)
* [Optional WebTransport (`-DULI_WT`)](#optional-webtransport--duli_wt)
* [Troubleshooting](#troubleshooting)

---

## Prerequisites

* **Haxe `4.3.6`** (exact version used in CI releases)
* **`git`**
* **Windows**: Visual Studio 2022 / Build Tools with **Desktop development with C++** and Windows 10/11 SDK
* **Linux**: `g++`, `libvlc-dev`, `libvlccore-dev`, OpenGL / X11 / ALSA / PulseAudio development libraries
* **Android**: Android SDK (`platforms;android-33`, `build-tools;33.0.2`), **Android NDK r21e (`21.4.7075529`)**, and **JDK 17**
* **Optional WebTransport / Online Server**: **Rust** (`rustup` / `cargo`)

---

## Installing Dependencies

### Windows
1. Install [Git](https://git-scm.com/downloads) and [Haxe 4.3.6](https://haxe.org/download/version/4.3.6/).
2. Install Visual Studio Build Tools (`Desktop development with C++`) or run `setup\windows-msvc.bat`.

### Linux (Ubuntu / Debian)
```bash
sudo apt-get update
sudo apt-get install -y \
  git g++ pkg-config \
  libgl1-mesa-dev libglu1-mesa-dev \
  libx11-dev libxext-dev libxrandr-dev libxinerama-dev libxcursor-dev libxi-dev \
  libasound2-dev libpulse-dev libudev-dev libdbus-1-dev \
  libvlc-dev libvlccore-dev
```
Install **Haxe 4.3.6** from [haxe.org/download/version/4.3.6](https://haxe.org/download/version/4.3.6/) (or via `haxe` PPA / tarball).

### Linux (Arch)
```bash
sudo pacman -Syu haxe git gcc vlc --noconfirm
```

### Android
Install JDK 17, Android SDK `platforms;android-33`, `build-tools;33.0.2`, and `ndk;21.4.7075529`, then configure Lime:
```bash
lime config ANDROID_SDK /path/to/android-sdk
lime config ANDROID_NDK_ROOT /path/to/android-sdk/ndk/21.4.7075529
lime config JAVA_HOME /path/to/jdk-17
```

---

## Haxelib Setup

Initialize a local haxelib repository (for example `~/haxelib` on Linux/macOS or `.haxelib` in the repo):
```bash
mkdir -p ~/haxelib && haxelib setup ~/haxelib
```

Then run the setup script for your platform to install the pinned libraries:
* **Windows**: `setup\windows.bat`
* **Linux / macOS**: `bash setup/unix.sh`

---

## Compiling

```bash
# Windows (64-bit)
haxelib run lime build windows -release -DFULL_ASSETS

# Linux (64-bit)
haxelib run lime build linux -release -DFULL_ASSETS

# Android (Universal arm64-v8a + armeabi-v7a APK)
haxelib run lime build android -release -DFULL_ASSETS
```

Add `-DHXCPP_COMPILE_THREADS=$(nproc)` on Linux/macOS (or the number of CPU threads on Windows) to speed up C++ compilation.

---

## Optional WebTransport (`-DULI_WT`)

To compile with native HTTP/3 WebTransport support (used for low-latency online multiplayer):
1. Build the `uli-wt-client` static library inside `native/uli-wt/` for your target (`cargo build --release` for desktop, or NDK r21e `aarch64-linux-android` + `armv7-linux-androideabi` for Android — see `.github/workflows/release.yml`).
2. Pass `-DULI_WT` and `-DULI_WT_DIR` to Lime:
   ```bash
   haxelib run lime build linux -release -DFULL_ASSETS -DULI_WT "-DULI_WT_DIR=$PWD/native/uli-wt"
   ```

---

## Troubleshooting

* **First compile takes 5–15 minutes**: Normal for initial hxcpp C++ codegen; incremental rebuilds only recompile changed files.
* **Missing `g++` on Linux**: Install `g++` (Ubuntu/Debian), `gcc` (Arch), or `gcc-c++` (Fedora).
* **Stale object / linker errors (`LNK1120` or undefined symbols)**: Run a clean build with `-clean` (or delete `export/release/<platform>/obj` and rebuild).
* **Android APK size**: Release CI automatically optimizes assets to stay under 250 MB; see `tools/package_build.py` and `.github/workflows/release.yml`.
