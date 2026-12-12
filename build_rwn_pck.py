#!/usr/bin/env python3
"""Build unencrypted Godot 4.6.2 PCK v3 bootstrap pack (rwn_boot.pck) for Tower Networking Inc."""

import argparse
import hashlib
import os
import struct
import sys
from pathlib import Path

ROOT_DIR = os.path.dirname(os.path.abspath(__file__))
MOD_DIR = os.path.join(ROOT_DIR, "AuthorName-RealWorldNetworking")
GAME_REF_DIR = "/home/hafizhsimpangan/Projects/game-ref"
OUT_PCK = os.path.join(ROOT_DIR, "build", "rwn_boot.pck")

AUTOLOAD_LINE = 'RWNPackLoader="*res://rwn_mod/rwn_pack_loader.gd"'


def make_patched_project_godot() -> bytes:
    src = os.path.join(GAME_REF_DIR, "project.godot")
    with open(src, "r", encoding="utf-8") as f:
        text = f.read()
    marker = "[autoload]\n"
    idx = text.find(marker)
    if idx < 0:
        raise RuntimeError("[autoload] section not found in game-ref/project.godot")
    insert_pos = idx + len(marker)
    patched = text[:insert_pos] + "\n" + AUTOLOAD_LINE + "\n" + text[insert_pos:]
    # Resolve main_scene by res:// path so Main::start() does not fail before base_game.pck mounts uid_cache.bin.
    patched = patched.replace('run/main_scene="uid://cjvo5a67lbict"', 'run/main_scene="res://scenes/core/empty.tscn"')
    return patched.encode("utf-8")


def make_remap_bytes(res_gd_path: str) -> bytes:
    return f'[remap]\n\npath="res://{res_gd_path}"\n'.encode("utf-8")


def write_pck_v3(entries: dict[str, bytes], out_path: str) -> int:
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    header_size = 0x70  # 112 bytes, 16-byte aligned
    sorted_paths = sorted(entries.keys())

    # Lay out file data sequentially starting at header_size (16-byte aligned).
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

    # Align directory start to 16 bytes.
    dir_pad = (16 - (cursor % 16)) % 16
    if dir_pad:
        data_chunks.append(b"\x00" * dir_pad)
        cursor += dir_pad
    dir_offset = cursor

    # Build unencrypted PCK v3 directory.
    dir_buf = bytearray()
    dir_buf += struct.pack("<I", len(file_records))
    for rel_path, offset, size, md5 in file_records:
        raw_name = rel_path.encode("utf-8")
        # Godot PCK pads path length to 4-byte boundary.
        padded_len = ((len(raw_name) + 3) // 4) * 4
        padded_name = raw_name + b"\x00" * (padded_len - len(raw_name))
        dir_buf += struct.pack("<I", padded_len)
        dir_buf += padded_name
        dir_buf += struct.pack("<QQ", offset, size)
        dir_buf += md5
        dir_buf += struct.pack("<I", 0)  # entry flags = 0 (unencrypted)

    # Header: magic(4) + ver(4) + maj(4) + min(4) + patch(4) + flags(4) + file_base(8) + dir_offset(8) + reserved(64) + pad(8)
    header = struct.pack(
        "<4sIIIIIQQ",
        b"GDPC",
        3,  # PCK format version 3
        4,
        6,
        2,  # Engine 4.6.2
        0,  # flags = 0 (unencrypted, absolute offsets)
        0,  # file_base = 0
        dir_offset,
    )
    header += b"\x00" * (header_size - len(header))

    with open(out_path, "wb") as f:
        f.write(header)
        for chunk in data_chunks:
            f.write(chunk)
        f.write(dir_buf)

    return os.path.getsize(out_path)


def collect_entries(smoke_test: bool) -> dict[str, bytes]:
    entries: dict[str, bytes] = {}
    entries["project.godot"] = make_patched_project_godot()

    # Include class cache, extension list, and the 4 .gdextension descriptors loaded before autoloads.
    for cfg in (
        ".godot/global_script_class_cache.cfg",
        ".godot/extension_list.cfg",
        "addons/godot-rapier2d/godot-rapier2d.gdextension",
        "addons/godotsteam/godotsteam.gdextension",
        "addons/godot_sandbox/bin/godot-riscv.gdextension",
        "addons/godot_wry/WRY.gdextension",
    ):
        src = os.path.join(GAME_REF_DIR, cfg)
        with open(src, "rb") as f:
            entries[cfg] = f.read()

    # Include cached early-boot assets (uid_cache.bin, default_bus_layout.tres, boot font & splash)
    # so Godot initializes UIDs, theme, and audio buses cleanly before RWNPackLoader._init().
    boot_assets_dir = os.path.join(ROOT_DIR, "build", "boot_assets")
    if os.path.isdir(boot_assets_dir):
        for dirpath, _, filenames in os.walk(boot_assets_dir):
            for fname in sorted(filenames):
                full_path = os.path.join(dirpath, fname)
                rel_res = os.path.relpath(full_path, boot_assets_dir).replace("\\", "/")
                with open(full_path, "rb") as f:
                    entries[rel_res] = f.read()

    # Minimal empty.tscn so Main::start() validates main_scene before RWNPackLoader mounts base_game.pck.
    entries["scenes/core/empty.tscn"] = (
        '[gd_scene load_steps=2 format=3]\n\n'
        '[ext_resource type="Script" path="res://scenes/core/empty.gd" id="1"]\n\n'
        '[node name="Empty" type="Node"]\n'
        'script = ExtResource("1")\n'
    ).encode("utf-8")

    # Loader autoload.
    with open(os.path.join(MOD_DIR, "rwn_pack_loader.gd"), "rb") as f:
        entries["rwn_mod/rwn_pack_loader.gd"] = f.read()

    # Core modules.
    core_dir = os.path.join(MOD_DIR, "core")
    for fname in sorted(os.listdir(core_dir)):
        if fname.endswith(".gd"):
            with open(os.path.join(core_dir, fname), "rb") as f:
                entries[f"rwn_mod/core/{fname}"] = f.read()

    if smoke_test:
        # Minimal harmless override of scenes/core/empty.gd to verify .gd + .gd.remap override works.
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

    # Full mode: pack all patched game scripts from patches/ + matching .gd.remap.
    patches_dir = os.path.join(MOD_DIR, "patches")
    if os.path.isdir(patches_dir):
        for dirpath, _, filenames in os.walk(patches_dir):
            for fname in sorted(filenames):
                if not fname.endswith(".gd"):
                    continue
                full_path = os.path.join(dirpath, fname)
                rel_res = os.path.relpath(full_path, patches_dir).replace("\\", "/")
                with open(full_path, "rb") as f:
                    entries[rel_res] = f.read()
                entries[rel_res + ".remap"] = make_remap_bytes(rel_res)

    return entries


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--smoke-test", action="store_true", help="Build minimal smoke-test PCK")
    parser.add_argument("--output", default=OUT_PCK, help="Output PCK path")
    args = parser.parse_args()

    entries = collect_entries(args.smoke_test)
    size = write_pck_v3(entries, args.output)
    launcher = Path(ROOT_DIR) / "launch_rwn_mod.bat"
    bundle = Path(OUT_PCK).parent
    bundle.mkdir(exist_ok=True)
    # Keep cmd.exe line endings even when the source checkout uses LF.
    (bundle / launcher.name).write_text(launcher.read_text(encoding="ascii"), encoding="ascii", newline="\r\n")
    print(f"Built {args.output} ({size} bytes, {len(entries)} entries, smoke_test={args.smoke_test})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
