"""Post-build lossless APK size optimizer for Ulisegas Engine.

Recompresses all ZIP_DEFLATED entries (native .so libs, .dex, .json, .xml, .ttf) at
maximum zlib level 9 while preserving ZIP_STORED entries (.png, .ogg, resources.arsc),
then runs Android build-tools `zipalign -p 4` and re-signs with `apksigner` using the
exact Gradle debug/release keystore so in-place upgrades work identically.
"""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path


def find_android_build_tools() -> Path:
    sdk_candidates = [
        os.environ.get("ANDROID_SDK"),
        os.environ.get("ANDROID_HOME"),
        os.path.expandvars(r"%LOCALAPPDATA%\Android\Sdk"),
    ]
    for root in sdk_candidates:
        if not root:
            continue
        bt_root = Path(root) / "build-tools"
        if bt_root.is_dir():
            versions = sorted(bt_root.iterdir(), reverse=True)
            for v in versions:
                za = v / ("zipalign.exe" if os.name == "nt" else "zipalign")
                sg = v / ("apksigner.bat" if os.name == "nt" else "apksigner")
                if za.is_file() and sg.is_file():
                    return v
    raise FileNotFoundError("Android SDK build-tools (zipalign + apksigner) not found.")


def ensure_java_env() -> dict[str, str]:
    env = os.environ.copy()
    if not env.get("JAVA_HOME"):
        jdk = Path(os.path.expandvars(r"%LOCALAPPDATA%\Android\jdk-17"))
        if jdk.is_dir():
            env["JAVA_HOME"] = str(jdk)
    if env.get("JAVA_HOME"):
        env["PATH"] = str(Path(env["JAVA_HOME"]) / "bin") + os.pathsep + env.get("PATH", "")
    return env


def optimize_apk(
    apk_path: Path,
    keystore: Path,
    ks_alias: str,
    ks_pass: str,
    key_pass: str,
    bt_dir: Path,
    env: dict[str, str],
) -> tuple[int, int]:
    apk_path = apk_path.resolve()
    orig_size = apk_path.stat().st_size

    zipalign = bt_dir / ("zipalign.exe" if os.name == "nt" else "zipalign")
    apksigner = bt_dir / ("apksigner.bat" if os.name == "nt" else "apksigner")

    with tempfile.TemporaryDirectory(prefix="uli_apk_opt_") as td:
        td_path = Path(td)
        repacked = td_path / "repacked.apk"
        aligned = td_path / "aligned.apk"
        signed = td_path / "signed.apk"

        seven_zip = shutil.which("7z") or shutil.which("7zz")
        used_7z = False
        if seven_zip:
            def_dir = td_path / "deflated"
            sto_dir = td_path / "stored"
            def_dir.mkdir()
            sto_dir.mkdir()
            def_files: list[str] = []
            sto_files: list[str] = []
            with zipfile.ZipFile(apk_path, "r") as zin:
                for info in zin.infolist():
                    name = info.filename
                    if name.startswith("META-INF/") and (
                        name.endswith(".SF")
                        or name.endswith(".RSA")
                        or name.endswith(".DSA")
                        or name.endswith(".EC")
                        or name == "META-INF/MANIFEST.MF"
                    ):
                        continue
                    if info.is_dir():
                        continue
                    is_stored = info.compress_type == zipfile.ZIP_STORED
                    target_root = sto_dir if is_stored else def_dir
                    dst_file = target_root / name
                    dst_file.parent.mkdir(parents=True, exist_ok=True)
                    with zin.open(info, "r") as src, dst_file.open("wb") as dst:
                        shutil.copyfileobj(src, dst, 1024 * 1024)
                    if is_stored:
                        sto_files.append(name)
                    else:
                        def_files.append(name)

            if def_files:
                def_list = td_path / "deflated.lst"
                def_list.write_text("\n".join(def_files) + "\n", encoding="utf-8")
                subprocess.run(
                    [
                        seven_zip, "a", "-tzip", "-mm=Deflate", "-mx=9",
                        "-mfb=128", "-mpass=4", "-mmt=on",
                        str(repacked), f"@{def_list}",
                    ],
                    cwd=str(def_dir),
                    check=True,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.STDOUT,
                )
            if sto_files:
                sto_list = td_path / "stored.lst"
                sto_list.write_text("\n".join(sto_files) + "\n", encoding="utf-8")
                subprocess.run(
                    [
                        seven_zip, "a", "-tzip", "-mx=0", "-mmt=on",
                        str(repacked), f"@{sto_list}",
                    ],
                    cwd=str(sto_dir),
                    check=True,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.STDOUT,
                )
            used_7z = repacked.is_file()

        if not used_7z:
            with zipfile.ZipFile(apk_path, "r") as zin, zipfile.ZipFile(repacked, "w", compresslevel=9) as zout:
                for info in zin.infolist():
                    name = info.filename
                    # Strip old JAR signature blocks so apksigner writes clean v1+v2+v3 signatures
                    if name.startswith("META-INF/") and (
                        name.endswith(".SF")
                        or name.endswith(".RSA")
                        or name.endswith(".DSA")
                        or name.endswith(".EC")
                        or name == "META-INF/MANIFEST.MF"
                    ):
                        continue
                    if info.is_dir():
                        continue
                    new_info = zipfile.ZipInfo(name, date_time=info.date_time)
                    new_info.external_attr = info.external_attr
                    new_info.compress_type = (
                        zipfile.ZIP_STORED if info.compress_type == zipfile.ZIP_STORED else zipfile.ZIP_DEFLATED
                    )
                    with zin.open(info, "r") as src, zout.open(new_info, "w") as dst:
                        shutil.copyfileobj(src, dst, 1024 * 1024)

        subprocess.run(
            [str(zipalign), "-p", "-f", "4", str(repacked), str(aligned)],
            check=True,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )

        subprocess.run(
            [
                str(apksigner),
                "sign",
                "--ks",
                str(keystore),
                "--ks-key-alias",
                ks_alias,
                "--ks-pass",
                f"pass:{ks_pass}",
                "--key-pass",
                f"pass:{key_pass}",
                "--out",
                str(signed),
                str(aligned),
            ],
            check=True,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )

        subprocess.run(
            [str(apksigner), "verify", str(signed)],
            check=True,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )

        with zipfile.ZipFile(signed, "r") as zchk:
            bad = zchk.testzip()
            if bad is not None:
                raise RuntimeError(f"CRC verification failed on {bad}")

        shutil.move(str(signed), str(apk_path))

    new_size = apk_path.stat().st_size
    delta_mb = (orig_size - new_size) / 1048576.0
    print(
        f"[optimize_apk] {apk_path.name}: {orig_size/1048576:.2f} MB -> {new_size/1048576:.2f} MB "
        f"(saved {delta_mb:.2f} MB, verified OK)"
    )
    return orig_size, new_size


def main() -> int:
    parser = argparse.ArgumentParser(description="Losslessly recompress (deflate-9), zipalign, and re-sign Android APKs.")
    parser.add_argument("apks", nargs="+", type=Path, help="APK file(s) to optimize in-place")
    parser.add_argument("--keystore", type=Path, default=Path.home() / ".android" / "debug.keystore")
    parser.add_argument("--alias", default="androiddebugkey")
    parser.add_argument("--ks-pass", default="android")
    parser.add_argument("--key-pass", default="android")
    args = parser.parse_args()

    if not args.keystore.is_file():
        print(f"[optimize_apk] Keystore not found: {args.keystore}", file=sys.stderr)
        return 1

    bt_dir = find_android_build_tools()
    env = ensure_java_env()
    for apk in args.apks:
        if not apk.is_file():
            print(f"[optimize_apk] APK not found: {apk}", file=sys.stderr)
            return 1
        optimize_apk(apk, args.keystore, args.alias, args.ks_pass, args.key_pass, bt_dir, env)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
