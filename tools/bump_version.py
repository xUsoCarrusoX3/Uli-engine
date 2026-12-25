"""Atomically synchronize and validate Uli Engine version across canonical files."""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def read_versions() -> dict[str, str]:
    main_menu = (ROOT / "source" / "states" / "MainMenuState.hx").read_text(encoding="utf-8")
    m_mm = re.search(r"ulisegasVersion\s*:\s*String\s*=\s*['\"]v([^'\"]+)['\"]", main_menu)

    proj = (ROOT / "Project.xml").read_text(encoding="utf-8")
    m_proj = re.search(r"<app\b[^>]*\bversion=['\"]([^'\"]+)['\"]", proj)

    crash_act = (ROOT / "templates" / "android" / "MiuixCrashActivity.java").read_text(encoding="utf-8")
    m_crash = re.search(r'String\s+verName\s*=\s*"([^"]+)"', crash_act)

    gradle = (ROOT / "templates" / "android" / "app" / "build.gradle").read_text(encoding="utf-8")
    m_code = re.search(r"versionCode\s+[^\r\n]*?\+\s*(\d+)", gradle)

    return {
        "MainMenuState.hx": m_mm.group(1) if m_mm else "unknown",
        "Project.xml": m_proj.group(1) if m_proj else "unknown",
        "MiuixCrashActivity.java": m_crash.group(1) if m_crash else "unknown",
        "android_offset": m_code.group(1) if m_code else "unknown",
    }


def norm_ver(v: str) -> str:
    # Treat 4.2.0 and 4.2 as equivalent when comparing Project.xml semver vs display tag
    parts = v.strip().lstrip("vV").split(".")
    while len(parts) > 2 and parts[-1] == "0":
        parts.pop()
    return ".".join(parts)


def update_file(rel: str, pattern: str, repl: str, count: int = 1, optional: bool = False) -> None:
    p = ROOT / rel
    if not p.is_file():
        if optional:
            return
        raise FileNotFoundError(rel)
    text = p.read_text(encoding="utf-8")
    new_text, n = re.subn(pattern, repl, text, count=count, flags=re.MULTILINE)
    if n == 0:
        if optional:
            return
        raise RuntimeError(f"Pattern not matched in {rel}: {pattern}")
    if new_text == text:
        print(f"[bump_version] Unchanged {rel}")
        return
    p.write_text(new_text, encoding="utf-8")
    print(f"[bump_version] Updated {rel} ({n}x)")


def main() -> int:
    parser = argparse.ArgumentParser(description="Sync & validate Uli Engine version across canonical files.")
    parser.add_argument("version", nargs="?", help="New version without leading 'v', e.g. 4.1.2")
    parser.add_argument("--code-offset", type=int, default=None, help="Explicit Android versionCode '+ N' offset (default: current + 1)")
    parser.add_argument("--check", action="store_true", help="Validate all canonical version files match without modifying files")
    args = parser.parse_args()

    vers = read_versions()
    cur_ver = vers["MainMenuState.hx"]
    cur_offset = vers["android_offset"]
    if args.check or not args.version:
        print(
            f"Current version: v{cur_ver} (Android versionCode offset: +{cur_offset}) | "
            f"Project.xml={vers['Project.xml']} | MiuixCrashActivity={vers['MiuixCrashActivity.java']}"
        )
        if args.check:
            mismatches = [
                f"{k}={v}"
                for k, v in vers.items()
                if k != "android_offset" and norm_ver(v) != norm_ver(cur_ver)
            ]
            if mismatches or cur_ver == "unknown" or not cur_offset.isdigit():
                print(f"[bump_version] ERROR: Version drift detected: {', '.join(mismatches)}", file=sys.stderr)
                return 1
            return 0
        return 1

    ver = args.version.strip().lstrip("vV")
    if not re.match(r"^\d+\.\d+(?:\.\d+)?(?:-\d+)?$", ver):
        print(f"Invalid version format '{ver}'. Expected e.g. 4.1.2.", file=sys.stderr)
        return 2

    next_offset = args.code_offset if args.code_offset is not None else (int(cur_offset) + 1 if cur_offset.isdigit() else None)
    if next_offset is None:
        print("Could not determine Android versionCode offset; pass --code-offset N explicitly.", file=sys.stderr)
        return 2

    # Project.xml requires 3-part semver for Lime/Android
    xml_ver = ver if ver.count(".") >= 2 else f"{ver}.0"
    update_file("Project.xml", r'(<app\b[^>]*\bversion=["\'])[^"\']+(["\'])', rf"\g<1>{xml_ver}\g<2>")
    update_file("templates/android/app/build.gradle", r"(versionCode\s+[^\r\n]*?\+\s*)\d+", rf"\g<1>{next_offset}")
    update_file("source/states/MainMenuState.hx", r"(ulisegasVersion\s*:\s*String\s*=\s*['\"]v)[^'\"]+(['\"])", rf"\g<1>{ver}\g<2>")
    update_file("templates/android/MiuixCrashActivity.java", r'(String\s+verName\s*=\s*")[^"]+(")', rf"\g<1>{ver}\g<2>")
    update_file("source/states/editors/ChartRecorderState.hx", r'(APP_VERSION\s*:\s*String\s*=\s*["\'])[^"\']+(["\'])', rf"\g<1>{ver} Native\g<2>", optional=True)

    print(f"[bump_version] Synced canonical files: v{cur_ver} (+{cur_offset}) -> v{ver} (+{next_offset})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
