"""Shrinks staged Android APK assets (OGG songs/music + MP4 cutscenes + PNG sprites)
while preserving original source assets on PC, keeping universal armv7+arm64 UliEngine.apk
safely below 249.99 MB (and 32-bit Android's ~256 MiB PackageInstaller/libziparchive ceiling).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_ASSETS_DIR = ROOT / "export" / "release" / "android" / "bin" / "app" / "src" / "main" / "assets" / "assets"
DEFAULT_CACHE_DIR = ROOT / "export" / "release" / "android" / ".opt_assets_cache"


def find_ffmpeg() -> str:
    exe = shutil.which("ffmpeg")
    if exe:
        return exe
    winget_root = Path(os.path.expandvars(r"%LOCALAPPDATA%\Microsoft\WinGet\Packages"))
    if winget_root.is_dir():
        for cand in winget_root.rglob("ffmpeg.exe"):
            if cand.is_file():
                return str(cand)
    raise FileNotFoundError("ffmpeg executable not found in PATH or WinGet packages.")


def file_sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(1024 * 1024)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def find_pngquant() -> str | None:
    return shutil.which("pngquant")


def should_process(rel: str, size: int, has_pngquant: bool) -> str | None:
    norm = rel.replace("\\", "/").lower()
    if norm.endswith(".ogg") and size > 65536:
        if "/songs/" in norm or norm.startswith("songs/") or "/music/" in norm or norm.startswith("music/"):
            return "ogg"
        if "/sounds/" in norm or norm.startswith("sounds/"):
            return "sfx"
    if norm.endswith(".mp4") and size > 524288:
        return "mp4"
    if has_pngquant and norm.endswith(".png") and size > 20480:
        if "pixel" not in norm:
            return "png"
    return None


def transcode_asset(ffmpeg_exe: str, pngquant_exe: str | None, kind: str, src: Path, dst: Path) -> bool:
    dst.parent.mkdir(parents=True, exist_ok=True)
    tmp = dst.parent / f".tmp_{dst.name}"
    if tmp.exists():
        tmp.unlink()
    if kind == "ogg":
        cmd = [
            ffmpeg_exe, "-y", "-v", "error", "-i", str(src),
            "-vn", "-sn", "-dn", "-map_metadata", "-1",
            "-c:a", "libvorbis", "-q:a", "0.3", str(tmp),
        ]
    elif kind == "sfx":
        cmd = [
            ffmpeg_exe, "-y", "-v", "error", "-i", str(src),
            "-vn", "-sn", "-dn", "-map_metadata", "-1",
            "-c:a", "libvorbis", "-q:a", "1.0", str(tmp),
        ]
    elif kind == "png" and pngquant_exe:
        cmd = [
            pngquant_exe, "--quality=68-90", "--speed=3", "--strip",
            "--force", "--skip-if-larger", "--output", str(tmp), "--", str(src),
        ]
    else:
        cmd = [
            ffmpeg_exe, "-y", "-v", "error", "-i", str(src),
            "-c:v", "libx264", "-crf", "27", "-preset", "slow",
            "-vf", "scale='min(960,iw)':-2", "-pix_fmt", "yuv420p",
            "-movflags", "+faststart", "-c:a", "aac", "-b:a", "96k", str(tmp),
        ]
    res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if kind == "png" and res.returncode in (98, 99):
        if tmp.exists():
            tmp.unlink()
        return False
    if res.returncode != 0 or not tmp.is_file() or tmp.stat().st_size == 0:
        err = res.stdout.decode("utf-8", errors="ignore").strip()
        if err:
            print(f"[optimize_android_assets] ffmpeg error on {src.name}: {err}", file=sys.stderr)
        if tmp.exists():
            tmp.unlink()
        return False
    orig_sz = src.stat().st_size
    opt_sz = tmp.stat().st_size
    if opt_sz < int(orig_sz * 0.96):
        shutil.move(str(tmp), str(dst))
        return True
    tmp.unlink()
    return False


def optimize_android_assets(assets_dir: Path, cache_dir: Path, workers: int) -> tuple[int, int, int]:
    if not assets_dir.is_dir():
        print(f"[optimize_android_assets] Assets directory missing: {assets_dir}", file=sys.stderr)
        return 0, 0, 0

    ffmpeg_exe = find_ffmpeg()
    pngquant_exe = find_pngquant()
    cache_dir.mkdir(parents=True, exist_ok=True)
    files_dir = cache_dir / "files"
    files_dir.mkdir(parents=True, exist_ok=True)
    index_path = cache_dir / "index.json"
    cache_index: dict[str, dict[str, str | int]] = {}
    if index_path.is_file():
        try:
            cache_index = json.loads(index_path.read_text(encoding="utf-8"))
        except Exception:
            cache_index = {}

    # Bust stale cache entries when transcoding profile changes
    profile_tag = "vorbis_q0.3_mp4_crf27_pngquant68-90" if pngquant_exe else "vorbis_q0.3_mp4_crf27"
    profile_path = cache_dir / "profile.txt"
    prev_tag = profile_path.read_text(encoding="utf-8").strip() if profile_path.is_file() else ""
    if prev_tag != profile_tag:
        # Keep mp4 cache valid if desired, cleanly re-encode changed formats under new profile
        keep_exts = (".mp4",)
        cache_index = {
            k: v for k, v in cache_index.items()
            if isinstance(v, dict) and str(v.get("rel", "")).lower().endswith(keep_exts)
        }
        profile_path.write_text(profile_tag, encoding="utf-8")

    opt_hashes = {v.get("opt_sha256") for v in cache_index.values() if isinstance(v, dict) and v.get("opt_sha256")}

    to_encode: list[tuple[str, str, Path, str, int]] = []
    updated = 0
    saved_bytes = 0
    total_before = 0

    for p in sorted(assets_dir.rglob("*")):
        if not p.is_file():
            continue
        rel = p.relative_to(assets_dir).as_posix()
        orig_sz = p.stat().st_size
        kind = should_process(rel, orig_sz, pngquant_exe is not None)
        if kind is None:
            continue
        total_before += orig_sz
        cur_sha = file_sha256(p)
        if cur_sha in opt_hashes:
            continue
        cached = cache_index.get(cur_sha)
        if isinstance(cached, dict):
            c_file = files_dir / str(cached.get("cache_name", ""))
            if c_file.is_file():
                shutil.copy2(c_file, p)
                updated += 1
                saved_bytes += max(0, orig_sz - c_file.stat().st_size)
                continue
        to_encode.append((kind, rel, p, cur_sha, orig_sz))

    if to_encode:
        with tempfile.TemporaryDirectory(prefix="uli_and_opt_") as td:
            td_path = Path(td)
            futures = {}
            with ThreadPoolExecutor(max_workers=workers) as ex:
                for idx, (kind, rel, p, cur_sha, orig_sz) in enumerate(to_encode):
                    tmp_out = td_path / f"{idx}{p.suffix}"
                    fut = ex.submit(transcode_asset, ffmpeg_exe, pngquant_exe, kind, p, tmp_out)
                    futures[fut] = (kind, rel, p, cur_sha, orig_sz, tmp_out)

                for fut in as_completed(futures):
                    kind, rel, p, cur_sha, orig_sz, tmp_out = futures[fut]
                    ok = fut.result()
                    if ok and tmp_out.is_file():
                        opt_sz = tmp_out.stat().st_size
                        opt_sha = file_sha256(tmp_out)
                        cache_name = f"{cur_sha}{p.suffix.lower()}"
                        c_dst = files_dir / cache_name
                        shutil.copy2(tmp_out, c_dst)
                        shutil.copy2(tmp_out, p)
                        cache_index[cur_sha] = {
                            "rel": rel,
                            "orig_size": orig_sz,
                            "opt_size": opt_sz,
                            "opt_sha256": opt_sha,
                            "cache_name": cache_name,
                        }
                        updated += 1
                        saved_bytes += max(0, orig_sz - opt_sz)
                    else:
                        # Keep original unchanged and avoid re-transcoding non-shrinkable files
                        cache_index[cur_sha] = {
                            "rel": rel,
                            "orig_size": orig_sz,
                            "opt_size": orig_sz,
                            "opt_sha256": cur_sha,
                            "cache_name": "",
                        }

    index_path.write_text(json.dumps(cache_index, indent=2), encoding="utf-8")
    print(
        f"[optimize_android_assets] updated={updated} saved={saved_bytes / 1048576:.2f} MB "
        f"(processed {len(to_encode)} uncached files)"
    )
    return updated, saved_bytes, total_before


def main() -> int:
    parser = argparse.ArgumentParser(description="Optimize staged Android assets to reduce APK size below 32-bit mmap limits.")
    parser.add_argument("--assets-dir", type=Path, default=DEFAULT_ASSETS_DIR)
    parser.add_argument("--cache-dir", type=Path, default=DEFAULT_CACHE_DIR)
    parser.add_argument("--workers", type=int, default=max(2, min((os.cpu_count() or 4) - 2, 10)))
    args = parser.parse_args()
    optimize_android_assets(args.assets_dir, args.cache_dir, args.workers)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
