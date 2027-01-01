"""Package the Windows build into compressed .tar.xz archives and release update manifests.

Modes:
- Default (postbuild): lightweight package without base game weeks/songs (`UlisegasEngine-windows-<ver>.tar.xz`).
- `--full`: full package including base game weeks, charts, and songs (`UlisegasEngine-windows-<ver>-FULL.tar.xz`).
- `--patch`: smart delta patch archive (`UlisegasEngine-windows-<ver>-patch.zip`, pure deflate level 9
  for zero-dependency native in-process extraction on Windows 10 & 11) containing only
  `UlisegasEngine.exe` + engine core assets/translations (skipping VLC plugins, static DLLs,
  `assets/full_game/`, `manifest/default.json`, and `assets/shared/weeks/weekList.txt` so it safely updates BOTH Lite & FULL PC installs!).
- `--manifest`: generates `export/release/version.json` describing all built release artifacts.
"""

import argparse
import hashlib
import json
import lzma
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BIN_DIR = Path(os.environ.get("ULI_WIN_BIN_DIR") or str(ROOT / "export" / "release" / "windows" / "bin"))
BASE_ASSETS_DIR = ROOT / "assets" / "base_game"
FULL_ASSETS_DIR = ROOT / "assets" / "full_game"
GITHUB_OWNER = "xUsoCarrusoX3"
GITHUB_REPO = "Uli-engine"

PATCH_INCLUDED_CHARACTER_DIRS = {
    "bf-dark",
    "bf-vslice",
    "gf-dark",
    "gf-vslice",
}
PATCH_INCLUDED_CHARACTER_FILES = {
    "spooky_dark.png",
    "spooky_dark.xml",
    "spooky_kids_assets.png",
    "spooky_kids_assets.xml",
}


def read_display_version() -> str:
    main_menu = ROOT / "source" / "states" / "MainMenuState.hx"
    if main_menu.is_file():
        text = main_menu.read_text(encoding="utf-8", errors="ignore")
        match = re.search(r"ulisegasVersion\s*:\s*String\s*=\s*['\"]([^'\"]+)['\"]", text)
        if match:
            return match.group(1).strip()
    return read_engine_version()


def compute_online_integrity_hash() -> str:
    # Extract the exact compile-time macro hash emitted by Haxe into UpdateChecker.cpp
    cpp_candidates = [
        ROOT / "export" / "release" / "windows" / "obj" / "src" / "backend" / "UpdateChecker.cpp",
        ROOT / "export" / "release" / "android" / "obj" / "src" / "backend" / "UpdateChecker.cpp",
    ]
    for cpp_path in cpp_candidates:
        if cpp_path.is_file():
            text = cpp_path.read_text(encoding="utf-8", errors="ignore")
            m = re.search(r'ONLINE_INTEGRITY_HASH\s*=\s*HX_\("([0-9a-fA-F]{64})"', text)
            if m:
                return m.group(1).lower()
    files = [
        "source/states/MainMenuState.hx",
        "source/online/OnlineModSync.hx",
        "source/states/PlayState.hx",
        "source/backend/CNECompact.hx",
        "source/psychlua/HScript.hx",
    ]
    buf = []
    for f in files:
        p = ROOT / f
        if p.is_file():
            content = p.read_bytes().replace(b"\r\n", b"\n")
            file_sha = hashlib.sha256(content).hexdigest().lower()
            buf.append(f"{f}:{file_sha}\n")
    return hashlib.sha256("".join(buf).encode("utf-8")).hexdigest().lower()


def read_engine_version() -> str:
    main_menu = ROOT / "source" / "states" / "MainMenuState.hx"
    if main_menu.is_file():
        text = main_menu.read_text(encoding="utf-8", errors="ignore")
        match = re.search(r"ulisegasVersion\s*:\s*String\s*=\s*['\"]([^'\"]+)['\"]", text)
        if match:
            raw = match.group(1).strip()
            base = re.match(r"^(v?\d+\.\d+(?:\.\d+)?(?:-\d+)?)", raw)
            if base:
                return base.group(1)
            return raw.replace(" ", "-")
    project_xml = ROOT / "Project.xml"
    if project_xml.is_file():
        text = project_xml.read_text(encoding="utf-8", errors="ignore")
        match = re.search(r"<app\b[^>]*\bversion=['\"]([^'\"]+)['\"]", text)
        if match:
            return "v" + match.group(1).strip()
    return "v0.0.0"


def read_git_short_sha() -> str:
    cpp_candidates = [
        ROOT / "export" / "release" / "windows" / "obj" / "src" / "backend" / "UpdateChecker.cpp",
        ROOT / "export" / "release" / "android" / "obj" / "src" / "backend" / "UpdateChecker.cpp",
    ]
    for cpp_path in cpp_candidates:
        if cpp_path.is_file():
            text = cpp_path.read_text(encoding="utf-8", errors="ignore")
            m = re.search(r'BUILD_GIT_HASH\s*=\s*HX_\("([0-9a-fA-F]{7,40})"', text)
            if m:
                return m.group(1).lower()
    try:
        out = subprocess.check_output(
            ["git", "rev-parse", "--short=7", "HEAD"],
            cwd=str(ROOT),
            stderr=subprocess.DEVNULL,
            text=True,
        ).strip()
        return out
    except Exception:
        return ""


EXCLUDED_TOP_LEVEL = {"mods", "mods2", "modsBackup", "modsCache", "backups", "crash", "logs", "replays", "starRatingsCache.json", "changelog_cache.md", "modsList.txt", ".update_stage", "ulisegasengine", "uliengine"}
EXCLUDED_SUFFIXES = {".pdb", ".exp", ".lib", ".rar", ".7z", ".zip", ".xz", ".tmp"}

# Static runtime DLLs unchanged across normal engine updates (kept intact locally during delta patches)
PATCH_SKIP_TOP_DIRS = {"plugins"}
# Essential VLC codec plugins delivered in windows-patch.zip so existing PC installs decode AV1/VP8/VP9/AAC/Opus/Vorbis without re-downloading the full package
PATCH_INCLUDED_VLC_CODEC_FILES = {
    "libdav1d_plugin.dll",
    "libvpx_plugin.dll",
    "libfaad_plugin.dll",
    "libopus_plugin.dll",
    "libvorbis_plugin.dll",
}
PATCH_SKIP_FILES = {
    "libvlc.dll",
    "libvlccore.dll",
    "lime.ndll",
    "iconv.dll",
    "zlib.dll",
    "sdl2.dll",
    "openal32.dll",
    "discord_game_sdk.dll",
    "vlccore.dll",
}

# Unused VLC plugin subdirectories that FNF / hxvlc never invokes for local .mp4/.mkv/.webm/.mov playback
EXCLUDED_VLC_PLUGIN_DIRS = {
    "access_output",
    "control",
    "keystore",
    "logger",
    "lua",
    "meta_engine",
    "mux",
    "services_discovery",
    "spu",
    "stream_extractor",
    "stream_out",
    "video_filter",
    "video_splitter",
    "visualization",
}

# Unused heavyweight VLC plugin DLL prefixes (Blu-Ray, DVD, VNC, SRT, TV capture, x264/x265 encoders, decorative audio FX)
EXCLUDED_VLC_PLUGIN_PREFIXES = (
    # access/
    "libaccess_srt_", "libvnc_", "libdcp_", "liblibbluray_", "libdshow_",
    "libdvd", "libcdda_", "libvcd_", "libdtv_", "liblive555_", "libsftp_",
    "libftp_", "libsmb", "libnfs_", "libscreen_", "libsatip_", "libhttp",
    "libhttps_", "librist_", "libudp_", "librtp_", "libsdp_", "libshm_", "libtimecode_",
    "libaccess_mms_", "libaccess_concat_", "libaccess_realrtsp_", "libwasapi_",
    "libvdr_",
    # audio_filter/ & audio_output/ (keep format/resampler/channel-mixer/scaletempo; prune decorative FX & file sink)
    "libspatializer_", "libequalizer_", "libcompressor_", "libchorus_flanger_",
    "libkaraoke_", "libheadphone_", "libnormvol_", "libparam_eq_",
    "libstereo_widen_", "libmono_", "libremap_", "libgain_", "libmad_",
    "libdolby_surround_decoder_", "libafile_",
    "libaudiobargraph_", "libspeex_resampler_", "libsoxr_", "libsamplerate_",
    # codec/ & packetizer/ (encoders, image-as-video, subtitle/broadcast & redundant decoders already handled natively by libavcodec)
    "libx264", "libx265", "liblibass_", "libaom_", "libtwolame_", "libschroedinger_",
    "libkate_", "libzvbi_", "libdvbsub_", "libaribsub_", "libttml_", "libwebvtt_",
    "libtelx_", "libspudec_", "libstl_", "libtextst_", "libsubsdec_", "libsubstx3g_", "libsubsusf_",
    "libt140_", "libsvcdsub_", "libcvdsub_", "libfluidsynth_", "libtheora_", "libcc_",
    "libcdg_", "libdmo_", "libddummy_", "libedummy_", "liblpcm_", "libmpeg2_", "liblibmpeg2_",
    "libadpcm_", "libaes3_", "libaraw_", "libg711_", "librawvideo_", "librtpvideo_",
    "liboggspots_", "libscte18_", "libscte27_", "libspdif_", "libuleaddvaudio_",
    "libgstdecode_", "libsdl_image_", "libpng_", "libjpeg_", "libmpg123_",
    "libflac_", "libdca_", "libspeex_", "libqsv_", "libmft_", "libcrystalhd_",
    # Keep libdav1d (AV1), libvpx (VP8/VP9 .webm), libfaad (AAC), libopus, and libvorbis so packaged Windows builds match dev/Android video decoding
    "liba52_", "libaribcam_",
    "libpacketizer_a52_", "libpacketizer_dirac_", "libpacketizer_dts_",
    "libpacketizer_mlp_", "libpacketizer_vc1_",
    # demux/ & stream_filter/ (streaming, broadcast TV, Chromecast & retro chiptune demuxers)
    "libadaptive_", "libsid_", "libgme_", "libmod_", "libmpc_", "libnoseek_",
    "libplaylist_", "libdirectory_demux_", "libimage_", "libnsc_", "libnsv_",
    "libnuv_", "libpva_", "libreal_", "libsmf_", "libtta_", "libty_", "libvc1_",
    "libvobsub_", "libvoc_", "libxa_", "libcaf_", "libts_", "libsubtitle_",
    "libflacsys_", "libdemux_chromecast_", "libps_", "libes_", "libhds_",
    "libinflate_", "libasf_", "libaiff_", "libdemux_cdg_", "libdemux_stl_",
    "libdemuxdump_", "libdiracsys_", "libmpgv_", "librawaud_", "librawdv_", "librawvid_",
    "libadf_", "librecord_",
    # misc/ & video_output/ (hxvlc renders via libvmem callback, never VLC GPU swapchains or XML/Last.fm plugins)
    "libgnutls_", "libvod_rtsp_", "libaddons", "libcaca_", "libflaschen_",
    "liblogger_", "libglwin32_", "libdirect3d9_", "libdirect3d11_", "libdirectdraw_", "libwingdi_",
    "libdrawable_", "libwinhibit_", "libwgl_", "libgl_", "libglinterop_",
    "libxml_", "libfingerprinter_", "libaudioscrobbler_", "libexport_", "libstats_", "libyuv_",
)


def collect_full_asset_relpaths() -> set[Path]:
    if not FULL_ASSETS_DIR.is_dir():
        return set()
    return {
        Path("assets") / p.relative_to(FULL_ASSETS_DIR)
        for p in FULL_ASSETS_DIR.rglob("*")
        if p.is_file()
    }


def is_excluded_top_level(name: str) -> bool:
    low = name.lower()
    return (
        name in EXCLUDED_TOP_LEVEL
        or low == "mods"
        or low.startswith("mods ")
        or low.startswith("mods.")
        or low.startswith("mods_")
        or low.startswith("mods-")
    )


def is_patch_included_vlc_plugin(rel_path: Path) -> bool:
    parts = rel_path.parts
    return (
        len(parts) == 3
        and parts[0].lower() == "plugins"
        and parts[1].lower() == "codec"
        and parts[2].lower() in PATCH_INCLUDED_VLC_CODEC_FILES
    )


def is_excluded_vlc_plugin(rel_path: Path) -> bool:
    parts = rel_path.parts
    if len(parts) < 2 or parts[0].lower() != "plugins":
        return False
    if len(parts) >= 3 and parts[1].lower() in EXCLUDED_VLC_PLUGIN_DIRS:
        return True
    fname = rel_path.name.lower()
    if fname.endswith(".jar") or fname == "plugins.dat":
        return True
    if fname.endswith("_mmx_plugin.dll"):
        return True
    if fname.endswith(".dll") and fname.startswith(EXCLUDED_VLC_PLUGIN_PREFIXES):
        return True
    return False


def is_patch_included_full_asset(rel_path: Path) -> bool:
    """Lightweight FULL non-audio updates (charts, character JSONs, stages, icons, week JSONs)
    that safely update existing FULL installs via windows-patch.zip without unlocking weeks on LITE
    (weekList.txt and manifest/default.json are always preserved)."""
    if len(rel_path.parts) < 3 or rel_path.parts[0].lower() != "assets":
        return False
    if rel_path.parts[1].lower() != "shared":
        return False
    sub2 = rel_path.parts[2].lower()
    if sub2 in {"data", "characters", "stages"}:
        return True
    if sub2 == "weeks" and rel_path.name.lower() != "weeklist.txt":
        return True
    if sub2 == "images" and len(rel_path.parts) >= 4 and rel_path.parts[3].lower() in {"icons", "abot"}:
        return True
    return False


def is_patch_included_character_asset(rel_path: Path) -> bool:
    """Lightweight updated/newly-added base character atlases included in windows-patch.zip so
    older PC installs receive new/fixed characters without re-downloading the full archive."""
    if len(rel_path.parts) < 5:
        return False
    if rel_path.parts[0].lower() != "assets" or rel_path.parts[1].lower() != "shared":
        return False
    if rel_path.parts[2].lower() != "images" or rel_path.parts[3].lower() != "characters":
        return False
    if len(rel_path.parts) >= 6 and rel_path.parts[4].lower() in PATCH_INCLUDED_CHARACTER_DIRS:
        return True
    if len(rel_path.parts) == 5 and rel_path.parts[4].lower() in PATCH_INCLUDED_CHARACTER_FILES:
        return True
    return False


def should_include(rel_path: Path, full: bool, patch: bool, full_asset_paths: set[Path], check_vlc: bool = True) -> bool:
    if not rel_path.parts:
        return False
    top = rel_path.parts[0]
    if is_excluded_top_level(top):
        return False
    if len(rel_path.parts) == 1 and rel_path.name.lower() == "ulisegasengine.exe":
        # Never package stale legacy UlisegasEngine.exe from export/release/windows/bin/
        return False
    if rel_path.suffix.lower() in EXCLUDED_SUFFIXES:
        return False
    if check_vlc and is_excluded_vlc_plugin(rel_path):
        return False
    if patch:
        if top.lower() in PATCH_SKIP_TOP_DIRS and not is_patch_included_vlc_plugin(rel_path):
            return False
        if len(rel_path.parts) == 1 and rel_path.name.lower() in PATCH_SKIP_FILES:
            return False
        # Preserve local weekList.txt and Lime manifest/default.json so the same patch safely updates BOTH Lite and FULL installs!
        if rel_path in {Path("assets/shared/weeks/weekList.txt"), Path("manifest/default.json")}:
            return False
        if rel_path in full_asset_paths:
            return is_patch_included_full_asset(rel_path)
        # Skip heavy static media assets that don't change across engine patches (music, sounds, resultScreen,
        # characters, menucharacters, loading_screen, noteSkins, dialogue, weeks, songs, videos).
        # Missing/outdated static assets on older PC installs are automatically detected & repaired via version.json!
        if len(rel_path.parts) >= 2 and rel_path.parts[0].lower() == "assets":
            sub1 = rel_path.parts[1].lower()
            if sub1 in {"songs", "videos", "week1", "week2", "week3", "week4", "week5", "week6", "week7", "weekend1", "sserafim"}:
                return False
            if sub1 == "shared" and len(rel_path.parts) >= 3:
                sub2 = rel_path.parts[2].lower()
                if sub2 == "music" and rel_path.name.lower() != "onlinelobby.ogg":
                    return False
                if sub2 == "sounds" and not (len(rel_path.parts) >= 4 and rel_path.parts[3].lower() in {"stickersounds", "soundtray"}):
                    return False
                if sub2 == "images" and len(rel_path.parts) >= 4 and rel_path.parts[3].lower() in {
                    "characters", "resultscreen", "menucharacters", "loading_screen", "noteskins", "dialogue"
                }:
                    return False
        return True
    if not full and rel_path in full_asset_paths:
        return False
    return True


def sanitize_windows_ico(ico_path: Path) -> bool:
    """Strip >256px PNG entries that Lime embeds in icon.ico (Windows ICO max is 256x256,
    so 512/768px entries with bWidth=0 break Explorer Large/Extra-Large icon rendering)."""
    import struct
    if not ico_path.is_file():
        return False
    ico = ico_path.read_bytes()
    if len(ico) < 6:
        return False
    rsv, typ, cnt = struct.unpack_from("<HHH", ico, 0)
    if typ != 1 or cnt == 0:
        return False
    valid = []
    changed = False
    for i in range(cnt):
        w, h, cc, r, pl, bpp, sz, off = struct.unpack_from("<BBBBHHII", ico, 6 + i * 16)
        img = ico[off:off + sz]
        if img[:4] == b"\x89PNG" and len(img) >= 24:
            pw, ph = struct.unpack_from(">II", img, 16)
            if pw > 256 or ph > 256:
                changed = True
                continue
        valid.append((w, h, cc, r, pl, bpp, img))
    if not changed or not valid:
        return False
    out = bytearray(struct.pack("<HHH", rsv, typ, len(valid)))
    data_off = 6 + len(valid) * 16
    for (w, h, cc, r, pl, bpp, img) in valid:
        out += struct.pack("<BBBBHHII", w, h, cc, r, pl, bpp, len(img), data_off)
        data_off += len(img)
    for (_, _, _, _, _, _, img) in valid:
        out += img
    ico_path.write_bytes(bytes(out))
    print(f"[package_build] Sanitized {ico_path.name}: {cnt} -> {len(valid)} entries (<=256px)")
    return True


def patch_exe_stack(exe: Path, reserve: int = 32 * 1024 * 1024) -> None:
    """Raise the PE64 main-thread stack reserve (default 1 MB) so deep script/animation recursion
    does not hit a native stack overflow."""
    import struct
    if not exe.is_file():
        return
    data = bytearray(exe.read_bytes())
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    if data[pe:pe + 4] != b"PE\0\0" or struct.unpack_from("<H", data, pe + 24)[0] != 0x20B:
        return
    off = pe + 24 + 72  # SizeOfStackReserve (PE32+)
    cur = struct.unpack_from("<Q", data, off)[0]
    if cur >= reserve:
        return
    struct.pack_into("<Q", data, off, reserve)
    exe.write_bytes(bytes(data))
    print(f"[package_build] Stack reserve {cur} -> {reserve} for {exe.name}")


def package_build(full: bool = True, patch: bool = False, platform: str = "windows") -> int:
    plat = (platform or "windows").strip().lower()
    if plat not in {"windows", "linux"}:
        print(f"[package_build] Unsupported platform: {plat}", file=sys.stderr)
        return 1
    is_linux = (plat == "linux")
    bin_dir = (
        Path(os.environ.get("ULI_LINUX_BIN_DIR") or str(ROOT / "export" / "release" / "linux" / "bin"))
        if is_linux
        else BIN_DIR
    )
    if not bin_dir.is_dir():
        print(f"[package_build] Build directory not found: {bin_dir}", file=sys.stderr)
        return 1
    if not is_linux:
        patch_exe_stack(bin_dir / "UliEngine.exe")

    ver = read_engine_version()
    if is_linux:
        if patch:
            ext = ".zip"
            out_file = ROOT / "export" / "release" / "linux" / f"UliEngine-linux-{ver}-patch.zip"
        else:
            ext = ".tar.xz"
            out_file = ROOT / "export" / "release" / "linux" / "UliEngine-linux-x64.tar.xz"
    else:
        if patch:
            ext = ".zip"
            out_file = ROOT / "export" / "release" / "windows" / f"UliEngine-windows-{ver}-patch-DO-NOT-DOWNLOAD-THIS.zip"
        else:
            ext = ".tar.xz"
            out_file = ROOT / "export" / "release" / "windows" / "UliEngine.Windows64bits.tar.xz"
    out_file.parent.mkdir(parents=True, exist_ok=True)
    tmp_file = out_file.with_suffix(ext + ".tmp")

    full_asset_paths = collect_full_asset_relpaths()
    weeklist_rel = Path("assets/shared/weeks/weekList.txt")

    entries: list[tuple[Path, Path | None]] = []
    saw_weeklist = False
    pruned_vlc_bytes = 0
    pruned_vlc_count = 0

    for root, dirs, files in os.walk(bin_dir):
        root_path = Path(root)
        rel_root = root_path.relative_to(bin_dir)

        if rel_root == Path("."):
            dirs[:] = sorted(
                d for d in dirs
                if not is_excluded_top_level(d) and (not patch or d.lower() not in PATCH_SKIP_TOP_DIRS or (not is_linux and d.lower() == "plugins"))
            )
        elif patch and len(rel_root.parts) == 1 and rel_root.parts[0].lower() == "plugins":
            dirs[:] = [d for d in sorted(dirs) if d.lower() == "codec"]
        else:
            dirs.sort()

        for filename in sorted(files):
            full_path = root_path / filename
            rel_path = full_path.relative_to(bin_dir)
            if not patch and rel_path == weeklist_rel:
                if not full:
                    entries.append((rel_path, None))
                    saw_weeklist = True
                    continue
                full_wl = FULL_ASSETS_DIR / "shared" / "weeks" / "weekList.txt"
                if full_wl.is_file():
                    full_path = full_wl
                    saw_weeklist = True

            if not is_linux and is_excluded_vlc_plugin(rel_path):
                pruned_vlc_count += 1
                pruned_vlc_bytes += full_path.stat().st_size
                continue

            if not should_include(rel_path, full=full, patch=patch, full_asset_paths=full_asset_paths, check_vlc=False):
                continue
            entries.append((rel_path, full_path))

    if not patch and not full and not saw_weeklist:
        entries.append((weeklist_rel, None))

    if (full or patch) and FULL_ASSETS_DIR.is_dir():
        # Guarantee every required file in assets/full_game/ is packaged even if bin_dir was built without -DFULL_ASSETS.
        # For --patch, only include lightweight non-audio FULL updates (charts, icons, character/stage/week JSONs).
        seen_rel = {rel.as_posix().lower() for rel, _ in entries}
        for p in sorted(FULL_ASSETS_DIR.rglob("*")):
            if not p.is_file():
                continue
            rel_p = Path("assets") / p.relative_to(FULL_ASSETS_DIR)
            if patch and not is_patch_included_full_asset(rel_p):
                continue
            if rel_p.as_posix().lower() not in seen_rel:
                entries.append((rel_p, p))
                seen_rel.add(rel_p.as_posix().lower())

    # Bundle Psych Engine 1.0.4 example_mods/ (modTemplate.zip + readme.txt) into mods/
    # without sweeping user-installed mods from bin_dir/mods/.
    example_mods_dir = ROOT / "example_mods"
    if example_mods_dir.is_dir():
        seen_rel = {rel.as_posix().lower() for rel, _ in entries}
        for fname in ("modTemplate.zip", "readme.txt"):
            src = example_mods_dir / fname
            if src.is_file():
                rel_p = Path("mods") / fname
                if rel_p.as_posix().lower() not in seen_rel:
                    entries.append((rel_p, src))
                    seen_rel.add(rel_p.as_posix().lower())

    # Sort by file extension first so LZMA2 solid stream groups similar binaries/JSONs/XMLs for tighter lossless compression
    entries.sort(key=lambda item: (item[0].suffix.lower(), item[0].as_posix()))

    strip_bin = shutil.which("strip") if is_linux else None
    stripped_count = 0
    stripped_saved_bytes = 0
    strip_ctx = tempfile.TemporaryDirectory(prefix="uli_strip_") if strip_bin else None
    if strip_ctx is not None:
        strip_root = Path(strip_ctx.name)
        new_entries: list[tuple[Path, Path | None]] = []
        for rel_path, full_path in entries:
            if full_path is not None and (
                full_path.name == "UliEngine"
                or full_path.suffix.lower() == ".ndll"
                or ".so" in full_path.name.lower()
            ):
                try:
                    with full_path.open("rb") as fp:
                        is_elf = fp.read(4) == b"\x7fELF"
                except OSError:
                    is_elf = False
                if is_elf:
                    staged = strip_root / rel_path
                    staged.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(full_path, staged)
                    orig_sz = staged.stat().st_size
                    res = subprocess.run(
                        [strip_bin, "--strip-unneeded", str(staged)],
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                    )
                    if res.returncode == 0:
                        new_sz = staged.stat().st_size
                        stripped_count += 1
                        stripped_saved_bytes += max(0, orig_sz - new_sz)
                        full_path = staged
            new_entries.append((rel_path, full_path))
        entries = new_entries

    total_raw = 0
    file_count = 0

    try:
        if patch:
            with zipfile.ZipFile(tmp_file, mode="w", compression=zipfile.ZIP_DEFLATED, compresslevel=9, strict_timestamps=False) as zf:
                for rel_path, full_path in entries:
                    if full_path is None:
                        continue
                    if is_linux:
                        arcname = (Path("UliEngine") / rel_path).as_posix()
                        st = full_path.stat()
                        total_raw += st.st_size
                        file_count += 1
                        zinfo = zipfile.ZipInfo(arcname)
                        zinfo.compress_type = zipfile.ZIP_DEFLATED
                        mode = 0o755 if (st.st_mode & 0o111) else 0o644
                        zinfo.external_attr = (mode << 16)
                        with full_path.open("rb") as fp:
                            zf.writestr(zinfo, fp.read(), compress_type=zipfile.ZIP_DEFLATED, compresslevel=9)
                    else:
                        # Keep legacy `UlisegasEngine/` root + `UlisegasEngine.exe` inside delta patch so older v2.2-v2.5.3
                        # PC updaters overwrite their running exe cleanly (which then self-migrates to UliEngine.exe on launch),
                        # while v2.5.3-1+ updaters rename it directly to UliEngine.exe inside the .bat before robocopy!
                        patch_rel = Path("UlisegasEngine.exe") if (len(rel_path.parts) == 1 and rel_path.name.lower() == "uliengine.exe") else rel_path
                        arcname = (Path("UlisegasEngine") / patch_rel).as_posix()
                        total_raw += full_path.stat().st_size
                        file_count += 1
                        zf.write(full_path, arcname=arcname)
        else:
            def write_tar_entries(fileobj):
                with tarfile.open(fileobj=fileobj, mode="w|") as tar:
                    mods_info = tarfile.TarInfo(name="UliEngine/mods")
                    mods_info.type = tarfile.DIRTYPE
                    mods_info.mode = 0o755
                    tar.addfile(mods_info)

                    for rel_path, full_path in entries:
                        arcname = (Path("UliEngine") / rel_path).as_posix()
                        if full_path is None:
                            info = tarfile.TarInfo(name=arcname)
                            info.size = 0
                            info.mode = 0o644
                            tar.addfile(info)
                        else:
                            tar.add(full_path, arcname=arcname, recursive=False)

            for rel_path, full_path in entries:
                file_count += 1
                if full_path is not None:
                    total_raw += full_path.stat().st_size

            def find_xz_binary():
                cand = shutil.which("xz")
                if cand:
                    return cand
                for p in [
                    r"C:\Program Files\Git\ucrt64\bin\xz.exe",
                    r"C:\Program Files\Git\mingw64\bin\xz.exe",
                    r"C:\Program Files\Git\usr\bin\xz.exe",
                    r"C:\msys64\ucrt64\bin\xz.exe",
                    r"C:\msys64\usr\bin\xz.exe",
                    r"C:\ProgramData\chocolatey\bin\xz.exe",
                ]:
                    if os.path.isfile(p):
                        return p
                return None

            xz_bin = find_xz_binary()
            if xz_bin:
                with tmp_file.open("wb") as out_fp:
                    proc = subprocess.Popen(
                        [xz_bin, "-T0", "-9", "-e", "--x86", "--lzma2=preset=9e", "-c", "-"],
                        stdin=subprocess.PIPE,
                        stdout=out_fp,
                    )
                    write_tar_entries(proc.stdin)
                    proc.stdin.close()
                    rc = proc.wait()
                    if rc != 0:
                        raise RuntimeError(f"xz compression failed with exit code {rc}")
            else:
                preset_env = os.environ.get("ULI_LZMA_PRESET", "6").strip().lower()
                if preset_env == "9e":
                    preset_val = 9 | lzma.PRESET_EXTREME
                else:
                    try:
                        preset_val = max(1, min(9, int(preset_env)))
                    except ValueError:
                        preset_val = 6
                xz_filters = [
                    {"id": lzma.FILTER_X86},
                    {"id": lzma.FILTER_LZMA2, "preset": preset_val},
                ]
                with lzma.open(tmp_file, mode="wb", format=lzma.FORMAT_XZ, filters=xz_filters) as xz_fp:
                    write_tar_entries(xz_fp)
    finally:
        if strip_ctx is not None:
            strip_ctx.cleanup()

    if stripped_count > 0:
        print(f"[package_build] Stripped {stripped_count} Linux ELF binaries (-{stripped_saved_bytes/1048576:.2f} MB raw; local bin untouched)")

    if out_file.exists():
        out_file.unlink()
    tmp_file.rename(out_file)

    compressed_size = out_file.stat().st_size
    raw_mb = total_raw / (1024 * 1024)
    comp_mb = compressed_size / (1024 * 1024)
    saved_pct = (1.0 - compressed_size / total_raw) * 100 if total_raw > 0 else 0.0
    label = "PATCH" if patch else ("FULL" if full else "LITE")
    print(
        f"[package_build:{label}] Packaged {file_count} files (pruned {pruned_vlc_count} unused VLC plugins = {pruned_vlc_bytes/1048576:.1f} MB raw) "
        f"-> {out_file} ({raw_mb:.2f} MB -> {comp_mb:.2f} MB, -{saved_pct:.1f}%)"
    )
    return 0


def collect_asset_integrity_lists() -> tuple[list[list], list[list]]:
    """Build compact [relPath, byteSize, (optional 1 if covered by windows-patch.zip)]
    lists for base_game and full_game so the Windows in-app updater automatically detects
    missing or outdated local assets and falls back to the FULL/LITE package when needed."""
    full_asset_paths = collect_full_asset_relpaths()

    def scan(src_dir: Path) -> list[list]:
        out: list[list] = []
        if not src_dir.is_dir():
            return out
        for p in sorted(src_dir.rglob("*")):
            if not p.is_file():
                continue
            if p.name.lower() == "weeklist.txt" or p.suffix.lower() in EXCLUDED_SUFFIXES:
                continue
            rel_p = Path("assets") / p.relative_to(src_dir)
            bin_candidate = BIN_DIR / rel_p
            sz = bin_candidate.stat().st_size if bin_candidate.is_file() else p.stat().st_size
            in_patch = should_include(rel_p, full=False, patch=True, full_asset_paths=full_asset_paths, check_vlc=False)
            if in_patch:
                out.append([rel_p.as_posix(), sz, 1])
            else:
                out.append([rel_p.as_posix(), sz])
        return out

    base_entries = scan(BASE_ASSETS_DIR)
    # Also track core shared Results Screen assets (images + music) so older PC installs
    # missing newly added Results Screen media automatically sync via the in-app updater!
    shared_dir = ROOT / "assets" / "shared"
    for extra_sub in [shared_dir / "images" / "resultScreen", shared_dir / "music"]:
        if not extra_sub.is_dir():
            continue
        for p in sorted(extra_sub.rglob("*")):
            if not p.is_file() or p.suffix.lower() in EXCLUDED_SUFFIXES:
                continue
            if extra_sub.name == "music" and p.name.lower() != "onlinelobby.ogg" and not p.parent.name.lower().startswith("results"):
                continue
            rel_p = Path("assets") / "shared" / p.relative_to(shared_dir)
            bin_candidate = BIN_DIR / rel_p
            sz = bin_candidate.stat().st_size if bin_candidate.is_file() else p.stat().st_size
            in_patch = should_include(rel_p, full=False, patch=True, full_asset_paths=full_asset_paths, check_vlc=False)
            if in_patch:
                base_entries.append([rel_p.as_posix(), sz, 1])
            else:
                base_entries.append([rel_p.as_posix(), sz])

    # Track essential VLC codec plugins included in windows-patch.zip so older PC installs
    # missing AV1/VP8/VP9/AAC/Opus/Vorbis decoders auto-heal via the in-game updater.
    codec_dir = BIN_DIR / "plugins" / "codec"
    if codec_dir.is_dir():
        for fname in sorted(PATCH_INCLUDED_VLC_CODEC_FILES):
            cp = codec_dir / fname
            if cp.is_file():
                rel_p = Path("plugins") / "codec" / fname
                base_entries.append([rel_p.as_posix(), cp.stat().st_size, 1])

    return base_entries, scan(FULL_ASSETS_DIR)


def generate_update_manifest(update_name: str = "") -> int:
    ver = read_engine_version()
    sha = read_git_short_sha()
    clean_name = (update_name or os.environ.get("UPDATE_NAME", "")).strip()
    base_dl = f"https://github.com/{GITHUB_OWNER}/{GITHUB_REPO}/releases/download/{ver}"

    win_dir = ROOT / "export" / "release" / "windows"
    linux_dir = ROOT / "export" / "release" / "linux"
    apk_dir_main = ROOT / "export" / "release" / "android"
    apk_dir_alt = ROOT / "export" / "release" / "apks"

    def first_existing(*paths: Path) -> Path:
        for p in paths:
            if p.is_file():
                return p
        return paths[0]

    win_universal = first_existing(
        win_dir / "UliEngine.Windows64bits.tar.xz",
        win_dir / "UliEngine64bits.tar.xz",
        win_dir / "UliEngine.tar.xz",
        win_dir / f"UliEngine-windows-{ver}.tar.xz",
        win_dir / f"UliEngine-windows-{ver}-FULL.tar.xz",
        win_dir / f"UlisegasEngine-windows-{ver}-FULL.tar.xz",
    )
    and_universal = first_existing(
        apk_dir_main / "UliEngine.apk",
        apk_dir_alt / "UliEngine.apk",
        apk_dir_main / f"UliEngine-android-{ver}.apk",
        apk_dir_alt / f"UliEngine-android-{ver}.apk",
        apk_dir_main / f"UliEngine-android-{ver}-FULL.apk",
        apk_dir_alt / f"UliEngine-android-{ver}-FULL.apk",
    )
    win_patch_path = first_existing(
        win_dir / f"UliEngine-windows-{ver}-patch-DO-NOT-DOWNLOAD-THIS.zip",
        win_dir / f"UliEngine-windows-{ver}-patch.zip",
        win_dir / f"UlisegasEngine-windows-{ver}-patch.zip",
    )
    linux_universal = first_existing(
        linux_dir / "UliEngine-linux-x64.tar.xz",
        linux_dir / f"UliEngine-linux-{ver}.tar.xz",
    )
    linux_patch_path = first_existing(
        linux_dir / f"UliEngine-linux-{ver}-patch.zip",
    )

    assets_obj = {}
    if win_universal.is_file():
        win_entry = {
            "name": win_universal.name,
            "url": f"{base_dl}/{win_universal.name}",
            "size": win_universal.stat().st_size,
        }
        # Universal key + legacy aliases so both v4.x LITE and v4.x FULL PC clients auto-update to UliEngine.tar.xz!
        assets_obj["windows"] = win_entry
        assets_obj["windows_full"] = win_entry
        assets_obj["windows_lite"] = win_entry

    if win_patch_path.is_file():
        assets_obj["windows_patch"] = {
            "name": win_patch_path.name,
            "url": f"{base_dl}/{win_patch_path.name}",
            "size": win_patch_path.stat().st_size,
        }

    if linux_universal.is_file():
        assets_obj["linux"] = {
            "name": linux_universal.name,
            "url": f"{base_dl}/{linux_universal.name}",
            "size": linux_universal.stat().st_size,
        }

    if linux_patch_path.is_file():
        assets_obj["linux_patch"] = {
            "name": linux_patch_path.name,
            "url": f"{base_dl}/{linux_patch_path.name}",
            "size": linux_patch_path.stat().st_size,
        }

    if and_universal.is_file():
        and_entry = {
            "name": and_universal.name,
            "url": f"{base_dl}/{and_universal.name}",
            "size": and_universal.stat().st_size,
        }
        # Universal key + all legacy LITE/FULL/ABI aliases so every v4.x Android install auto-updates to UliEngine.apk!
        assets_obj["android"] = and_entry
        assets_obj["android_full"] = and_entry
        assets_obj["android_lite"] = and_entry
        assets_obj["android_full_arm64"] = and_entry
        assets_obj["android_full_armv7"] = and_entry
        assets_obj["android_lite_arm64"] = and_entry
        assets_obj["android_lite_armv7"] = and_entry

    asset_check_base, asset_check_full = collect_asset_integrity_lists()

    rel_url = f"https://github.com/{GITHUB_OWNER}/{GITHUB_REPO}/releases/tag/{ver}"
    manifest = {
        "version": ver,
        "displayVersion": read_display_version(),
        "updateName": clean_name,
        "releaseName": clean_name,
        "tag": ver,
        "commit": sha,
        "sourceHash": compute_online_integrity_hash(),
        "releaseUrl": rel_url,
        "release_url": rel_url,
        "assets": assets_obj,
        "assetCheckBase": asset_check_base,
        "assetCheckFull": asset_check_full,
    }
    out_path = ROOT / "export" / "release" / "version.json"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    # Keep version.json compact (<60 KB) so older clients with a 256 KB read cap parse it cleanly
    raw_json = json.dumps(manifest, separators=(",", ":"))
    out_path.write_text(raw_json, encoding="utf-8")
    print(
        f"[package_build:MANIFEST] Wrote {out_path} ({len(assets_obj)} assets, "
        f"{len(asset_check_base)} base + {len(asset_check_full)} full integrity entries, {len(raw_json)/1024:.1f} KB)"
    )
    return 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--full", action="store_true", help="Kept for compatibility (unified build always includes full base game assets)")
    parser.add_argument("--lite", action="store_true", help="Explicitly exclude base game weeks/songs")
    parser.add_argument("--patch", action="store_true", help="Build compact smart delta patch archive for PC in-app updater")
    parser.add_argument("--platform", default="windows", choices=["windows", "linux"], help="Target desktop platform to package")
    parser.add_argument("--manifest", action="store_true", help="Generate export/release/version.json")
    parser.add_argument("--name", default="", help="Optional custom update name shown in the in-game updater (empty = normal)")
    args = parser.parse_args()
    if args.manifest:
        raise SystemExit(generate_update_manifest(update_name=args.name))
    raise SystemExit(package_build(full=(not args.lite), patch=args.patch, platform=args.platform))
