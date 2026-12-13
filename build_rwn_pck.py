#!/usr/bin/env python3
"""Build unencrypted Godot PCK v3 bootstrap pack (rwn_boot.pck) for Tower Networking Inc."""

import argparse
import hashlib
import os
import re
import struct
import sys
import tempfile
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent
MOD_DIR = ROOT_DIR / "AuthorName-RealWorldNetworking"
BOOT_ASSETS_DIR = MOD_DIR / "boot_assets"
CACHE_FILE = ROOT_DIR / "rwn_game_dir.txt"
OUT_PCK = ROOT_DIR / "build" / "rwn_boot.pck"

AUTOLOAD_LINE = 'RWNPackLoader="*res://rwn_mod/rwn_pack_loader.gd"'

PCK_NAMES = ("Tower Networking Inc.pck", "tower_networking_inc.pck")
GAME_FOLDER_NAMES = ("Tower Networking Inc", "Tower Networking Inc.")

EARLY_BOOT_OVERLAYS = {
    "project.godot",
    ".godot/global_script_class_cache.cfg",
    ".godot/extension_list.cfg",
    "addons/godot-rapier2d/godot-rapier2d.gdextension",
    "addons/godotsteam/godotsteam.gdextension",
    "addons/godot_sandbox/bin/godot-riscv.gdextension",
    "addons/godot_wry/WRY.gdextension",
    "default_bus_layout.tres",
}


def parse_libraryfolders_vdf(vdf_path: Path) -> list[Path]:
    """Extract Steam library paths from steamapps/libraryfolders.vdf."""
    if not vdf_path.is_file():
        return []
    try:
        text = vdf_path.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return []
    paths: list[Path] = []
    seen: set[str] = set()
    for raw in re.findall(r'"path"\s+"([^"]+)"', text):
        cleaned = raw.replace("\\\\", "\\").strip()
        if cleaned and cleaned not in seen:
            seen.add(cleaned)
            paths.append(Path(cleaned))
    return paths


def _is_internal_staging_dir(path: Path) -> bool:
    try:
        rp = path.resolve()
    except OSError:
        rp = path
    for internal in (ROOT_DIR / "launch", ROOT_DIR / "build"):
        try:
            ir = internal.resolve()
            if rp == ir or ir in rp.parents:
                return True
        except OSError:
            pass
    return False


def _find_pck_in_dir(d: Path) -> Path | None:
    if not d.is_dir() or _is_internal_staging_dir(d):
        return None
    out_resolved = OUT_PCK.resolve()
    for name in PCK_NAMES:
        cand = d / name
        if cand.is_file():
            try:
                if cand.resolve() != out_resolved:
                    return cand
            except OSError:
                return cand
    return None


def resolve_game_dir(candidate: Path, allow_custom_pck: bool = False) -> tuple[Path, Path] | None:
    """Resolve a candidate file or directory to (game_dir, main_pck_path)."""
    if not candidate:
        return None
    try:
        expanded = candidate.expanduser()
    except Exception:
        expanded = candidate

    if expanded.is_file():
        if _is_internal_staging_dir(expanded.parent):
            return None
        if expanded.suffix.lower() == ".pck" and expanded.name.lower() != "rwn_boot.pck":
            if allow_custom_pck or expanded.name in PCK_NAMES:
                return expanded.parent, expanded
        pck = _find_pck_in_dir(expanded.parent)
        if pck is not None:
            return expanded.parent, pck
        return None

    if expanded.is_dir():
        for sub in (expanded, expanded / "game"):
            pck = _find_pck_in_dir(sub)
            if pck is not None:
                return sub, pck
    return None


def _windows_steam_roots() -> list[Path]:
    roots: list[Path] = []
    try:
        import winreg  # type: ignore

        reg_queries = [
            (winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam", "SteamPath"),
            (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\WOW6432Node\Valve\Steam", "InstallPath"),
            (winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\Valve\Steam", "InstallPath"),
        ]
        for hive, subkey, val_name in reg_queries:
            try:
                with winreg.OpenKey(hive, subkey) as key:
                    val, _ = winreg.QueryValueEx(key, val_name)
                    if isinstance(val, str) and val.strip():
                        roots.append(Path(val.strip()))
            except OSError:
                pass
    except ImportError:
        pass

    for env_key in ("ProgramFiles(x86)", "ProgramFiles"):
        pf = os.environ.get(env_key, "").strip()
        if pf:
            roots.append(Path(pf) / "Steam")
    return roots


def _linux_steam_roots() -> list[Path]:
    home = Path.home()
    return [
        home / ".steam" / "steam",
        home / ".steam" / "root",
        home / ".local" / "share" / "Steam",
        home / ".var" / "app" / "com.valvesoftware.Steam" / ".local" / "share" / "Steam",
    ]


def _platform_candidates() -> list[Path]:
    candidates: list[Path] = []
    steam_roots = _windows_steam_roots() if os.name == "nt" else _linux_steam_roots()

    libraries: list[Path] = []
    seen_libs: set[str] = set()
    for root in steam_roots:
        for lib in [root] + parse_libraryfolders_vdf(root / "steamapps" / "libraryfolders.vdf"):
            key = str(lib)
            if key not in seen_libs:
                seen_libs.add(key)
                libraries.append(lib)

    for lib in libraries:
        for gname in GAME_FOLDER_NAMES:
            candidates.append(lib / "steamapps" / "common" / gname)

    if os.name == "nt":
        user_prof = os.environ.get("USERPROFILE", "")
        if user_prof:
            for gname in GAME_FOLDER_NAMES:
                candidates.append(Path(user_prof) / "Games" / gname)
        for drive in "CDEFGHIJKLMNOPQRSTUVWXYZ":
            root_d = Path(f"{drive}:\\")
            if root_d.exists():
                for gname in GAME_FOLDER_NAMES:
                    candidates.append(root_d / "Games" / gname)
    else:
        home = Path.home()
        for base in (home / "Games", home / "games", home / "game", home / ".local" / "share" / "Games"):
            for gname in GAME_FOLDER_NAMES:
                candidates.append(base / gname)

    return candidates


def _is_temp_path(p: Path) -> bool:
    try:
        rp = str(p.resolve())
        tmp = str(Path(tempfile.gettempdir()).resolve())
        return rp.startswith(tmp) or rp.startswith("/tmp/")
    except OSError:
        return False


def _save_cache(game_dir: Path) -> None:
    if _is_temp_path(game_dir) or _is_internal_staging_dir(game_dir):
        return
    try:
        CACHE_FILE.write_text(str(game_dir) + "\n", encoding="utf-8")
    except OSError:
        pass


def discover_game(
    cli_base_pck: str = "",
    cli_game_dir: str = "",
    cli_target: str = "",
    smoke_test: bool = False,
) -> tuple[Path, Path] | None:
    # 1. CLI args (--base-pck, --game-dir, positional)
    for raw, allow_custom in ((cli_base_pck, True), (cli_game_dir, False), (cli_target, True)):
        if raw:
            res = resolve_game_dir(Path(raw), allow_custom_pck=allow_custom)
            if res is not None:
                _save_cache(res[0])
                return res

    # 2. Environment variables
    for env_key, allow_custom in (("RWN_BASE_PCK", True), ("RWN_GAME_DIR", False)):
        val = os.environ.get(env_key, "").strip()
        if val:
            res = resolve_game_dir(Path(val), allow_custom_pck=allow_custom)
            if res is not None:
                if not CACHE_FILE.is_file():
                    _save_cache(res[0])
                return res

    # 3. Local user cache (rwn_game_dir.txt)
    if CACHE_FILE.is_file():
        try:
            cached = CACHE_FILE.read_text(encoding="utf-8").strip()
        except OSError:
            cached = ""
        if cached:
            res = resolve_game_dir(Path(cached))
            if res is not None:
                return res

    # 4. Current directory, parent, and sibling folders
    local_candidates = [ROOT_DIR, ROOT_DIR.parent]
    for gname in GAME_FOLDER_NAMES:
        local_candidates.append(ROOT_DIR.parent / gname)
    for cand in local_candidates:
        res = resolve_game_dir(cand)
        if res is not None:
            _save_cache(res[0])
            return res

    # 5. Platform Steam + common non-Steam auto-discovery
    for cand in _platform_candidates():
        res = resolve_game_dir(cand)
        if res is not None:
            _save_cache(res[0])
            return res

    # 6. Interactive one-time fallback
    if not smoke_test and os.environ.get("RWN_SELFTEST") != "1" and sys.stdin.isatty():
        print("[RWN] Tower Networking Inc. installation was not auto-detected.")
        try:
            entered = input("[RWN] Enter path to game folder or executable/pck (blank to skip): ").strip().strip('"').strip("'")
        except EOFError:
            entered = ""
        if entered:
            res = resolve_game_dir(Path(entered), allow_custom_pck=True)
            if res is not None:
                _save_cache(res[0])
                return res

    return None


def inspect_base_pck(pck_path: Path | None) -> tuple[tuple[int, int, int], dict[str, bytes]]:
    """Read Godot version and any unencrypted early-boot files from the base PCK."""
    engine_ver = (4, 6, 2)
    overlays: dict[str, bytes] = {}
    if pck_path is None or not pck_path.is_file():
        return engine_ver, overlays

    try:
        with pck_path.open("rb") as f:
            hdr = f.read(40)
            if len(hdr) < 40:
                return engine_ver, overlays
            magic, ver, maj, min_, pat, flags, file_base, dir_off = struct.unpack("<4sIIIIIQQ", hdr)
            if magic != b"GDPC":
                raise RuntimeError(f"Invalid Godot PCK magic in {pck_path}: {magic!r}")
            engine_ver = (maj, min_, pat)
            # Flag bit 0 (PACK_DIR_ENCRYPTED) means directory cannot be parsed without key.
            if ver == 3 and (flags & 1) == 0 and dir_off > 0:
                f.seek(dir_off)
                raw_cnt = f.read(4)
                if len(raw_cnt) == 4:
                    (count,) = struct.unpack("<I", raw_cnt)
                    for _ in range(count):
                        (plen,) = struct.unpack("<I", f.read(4))
                        name = f.read(plen).rstrip(b"\x00").decode("utf-8", "replace")
                        off, sz = struct.unpack("<QQ", f.read(16))
                        f.seek(20, 1)  # md5(16) + entry_flags(4)
                        if name in EARLY_BOOT_OVERLAYS:
                            cur = f.tell()
                            f.seek(file_base + off)
                            overlays[name] = f.read(sz)
                            f.seek(cur)
    except OSError as exc:
        print(f"[RWN] Warning: could not inspect {pck_path}: {exc}", file=sys.stderr)

    return engine_ver, overlays


def make_patched_project_godot(raw_bytes: bytes) -> bytes:
    text = raw_bytes.decode("utf-8")
    marker = "[autoload]\n"
    idx = text.find(marker)
    if idx < 0:
        raise RuntimeError("[autoload] section not found in boot_assets/project.godot")
    insert_pos = idx + len(marker)
    patched = text[:insert_pos] + "\n" + AUTOLOAD_LINE + "\n" + text[insert_pos:]
    # Resolve main_scene by res:// path so Main::start() does not fail before base_game.pck mounts uid_cache.bin.
    patched = patched.replace('run/main_scene="uid://cjvo5a67lbict"', 'run/main_scene="res://scenes/core/empty.tscn"')
    return patched.encode("utf-8")


def make_remap_bytes(res_gd_path: str) -> bytes:
    return f'[remap]\n\npath="res://{res_gd_path}"\n'.encode("utf-8")


def write_pck_v3(entries: dict[str, bytes], out_path: Path, engine_ver: tuple[int, int, int]) -> int:
    out_path.parent.mkdir(parents=True, exist_ok=True)
    header_size = 0x70  # 112 bytes, 16-byte aligned
    sorted_paths = sorted(entries.keys())

    file_records = []
    cursor = header_size
    data_chunks = []
    for rel_path in sorted_paths:
        data = entries[rel_path]
        pad = (16 - (cursor % 16)) % 16
        if pad:
            data_chunks.append(b"\x00" * pad)
            cursor += pad
        file_records.append((rel_path, cursor, len(data), hashlib.md5(data).digest()))
        data_chunks.append(data)
        cursor += len(data)

    dir_pad = (16 - (cursor % 16)) % 16
    if dir_pad:
        data_chunks.append(b"\x00" * dir_pad)
        cursor += dir_pad
    dir_offset = cursor

    dir_buf = bytearray()
    dir_buf += struct.pack("<I", len(file_records))
    for rel_path, offset, size, md5 in file_records:
        raw_name = rel_path.encode("utf-8")
        padded_len = ((len(raw_name) + 3) // 4) * 4
        padded_name = raw_name + b"\x00" * (padded_len - len(raw_name))
        dir_buf += struct.pack("<I", padded_len)
        dir_buf += padded_name
        dir_buf += struct.pack("<QQ", offset, size)
        dir_buf += md5
        dir_buf += struct.pack("<I", 0)

    maj, min_, pat = engine_ver
    header = struct.pack(
        "<4sIIIIIQQ",
        b"GDPC",
        3,
        maj,
        min_,
        pat,
        0,
        0,
        dir_offset,
    )
    header += b"\x00" * (header_size - len(header))

    with out_path.open("wb") as f:
        f.write(header)
        for chunk in data_chunks:
            f.write(chunk)
        f.write(dir_buf)

    return out_path.stat().st_size


def collect_entries(smoke_test: bool, overlays: dict[str, bytes]) -> dict[str, bytes]:
    entries: dict[str, bytes] = {}

    if not BOOT_ASSETS_DIR.is_dir():
        raise RuntimeError(f"Missing bundled boot_assets directory: {BOOT_ASSETS_DIR}")

    for dirpath, _, filenames in os.walk(BOOT_ASSETS_DIR):
        for fname in sorted(filenames):
            full_path = Path(dirpath) / fname
            rel_res = full_path.relative_to(BOOT_ASSETS_DIR).as_posix()
            entries[rel_res] = full_path.read_bytes()

    for rel_res, data in overlays.items():
        entries[rel_res] = data

    if "project.godot" not in entries:
        raise RuntimeError("project.godot missing from boot_assets")
    entries["project.godot"] = make_patched_project_godot(entries["project.godot"])

    # Minimal empty.tscn so Main::start() validates main_scene before RWNPackLoader mounts base_game.pck.
    entries["scenes/core/empty.tscn"] = (
        '[gd_scene load_steps=2 format=3]\n\n'
        '[ext_resource type="Script" path="res://scenes/core/empty.gd" id="1"]\n\n'
        '[node name="Empty" type="Node"]\n'
        'script = ExtResource("1")\n'
    ).encode("utf-8")

    entries["rwn_mod/rwn_pack_loader.gd"] = (MOD_DIR / "rwn_pack_loader.gd").read_bytes()

    core_dir = MOD_DIR / "core"
    for fname in sorted(os.listdir(core_dir)):
        if fname.endswith(".gd"):
            entries[f"rwn_mod/core/{fname}"] = (core_dir / fname).read_bytes()

    if smoke_test:
        smoke_empty = (
            'extends Node\n\n'
            'const IPv4Utils = preload("res://rwn_mod/core/ipv4_utils.gd")\n\n'
            'func _ready():\n'
            '\tprint("[RWN] Smoke override scenes/core/empty.gd EXECUTED! IPv4 test=", IPv4Utils.int_to_ip(IPv4Utils.ip_to_int("192.168.10.1")))\n'
            '\tif not ProjectSettings.load_resource_pack("resources.pck"):\n'
            '\t\tprint("FAILED TO LOAD RESOURCES")\n'
            '\tget_tree().change_scene_to_file.call_deferred("res://scenes/core/main.tscn")\n'
        ).encode("utf-8")
        entries["scenes/core/empty.gd"] = smoke_empty
        entries["scenes/core/empty.gd.remap"] = make_remap_bytes("scenes/core/empty.gd")
        return entries

    patches_dir = MOD_DIR / "patches"
    if patches_dir.is_dir():
        for dirpath, _, filenames in os.walk(patches_dir):
            for fname in sorted(filenames):
                if not fname.endswith(".gd"):
                    continue
                full_path = Path(dirpath) / fname
                rel_res = full_path.relative_to(patches_dir).as_posix()
                entries[rel_res] = full_path.read_bytes()
                entries[rel_res + ".remap"] = make_remap_bytes(rel_res)

    return entries


def main() -> int:
    parser = argparse.ArgumentParser(description="Build RealWorldNetworking bootstrap PCK.")
    parser.add_argument("game_path", nargs="?", default="", help="Optional game directory or executable/PCK path")
    parser.add_argument("--base-pck", default="", help="Path to original Tower Networking Inc. PCK")
    parser.add_argument("--game-dir", default="", help="Path to Tower Networking Inc. game directory")
    parser.add_argument("--smoke-test", action="store_true", help="Build minimal smoke-test PCK")
    parser.add_argument("--output", default=str(OUT_PCK), help="Output PCK path")
    args = parser.parse_args()

    found = discover_game(args.base_pck, args.game_dir, args.game_path, args.smoke_test)
    base_pck_path: Path | None = None
    if found is not None:
        game_dir, base_pck_path = found
        print(f"[RWN] Game directory: {game_dir} (pack: {base_pck_path.name})")
    else:
        print("[RWN] Note: base game PCK not detected; building with bundled early-boot metadata.")

    engine_ver, overlays = inspect_base_pck(base_pck_path)
    entries = collect_entries(args.smoke_test, overlays)
    out_path = Path(args.output)
    size = write_pck_v3(entries, out_path, engine_ver)
    print(f"Built {out_path} ({size} bytes, {len(entries)} entries, engine={engine_ver[0]}.{engine_ver[1]}.{engine_ver[2]}, smoke_test={args.smoke_test})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
