# HANDOFF_STATE.md
- **Last Active Agent:** Antigravity
- **Last Updated:** 2026-12-12 11:00
- **Current Phase:** Release `v1.0.0` — Git Initialized, Tagged, & Ready for In-Game E2E Verification

## 1. Discovered Game Internals (Do Not Re-Scan)
- Engine version: **Godot 4.6.2 (`template_release`)** (`config_version=5`).
  - **CRITICAL `template_release` Rule:** Never assign untyped game returns directly into typed builtin variables (`var d: Dictionary = ...`); always assign to untyped `var` and guard with `is Dictionary` / `is Array` / `str(...)`. Never reference game `class_name`s by bare identifier in `rwn_pack_loader.gd` (parsed before `base_game.pck` mounts). Note also `RefCounted.get("prop")` takes 1 arg (`Object.get`), whereas `Dictionary.get("k", default)` takes 2.
- `CurrentSession.find_all_devices()` (`game_session.gd:L324`) returns an untyped **`Array`** of `DeviceUnit` (`DeviceUnit.product_name` holds the display name).
- Device hover tooltip generator lives in `scenes/players/multiplayer_mouse.gd` (`_display_node_info_over_hover(a: Node2D)` -> `HoverText` `RichTextLabel` at `scenes/players/hover_text.gd`), formatting `"%-16s: %s"` BBCode rows (`LogicAddress.NW_COLOR` = `FF0565`). Neither `multiplayer_mouse` nor `hover_text` appears in `resources.pck`.
- Vanilla launch wrapper (`start`): requires `LC_ALL=C`, `LD_LIBRARY_PATH="./steam:./"`, `LD_PRELOAD="./steam/libsteam_api.so:./steam/steamclient.so"`.

## 2. Completed Work
- **Tahap 1–6.6:** Core modules (`core/*.gd`), PCK extraction, Fallback A bootstrap PCK (`build_rwn_pck.py` + `launch_rwn_mod.sh`), 9 game integration patches, Steam wrapper env fix, `rwn list` segfault fix, aligned CLI tables, multi-level `help`, and Cisco `no <cmd>` negation.
- **Tahap 6.7:**
  - Added `show` aliases (`show int`, `show ip add`/`addr`/`address`/`int`/`interface`, `show routes`/`ip route`/`ip routes`, `show vlans`, `show ports`/`switchport`), updated `show help`, and returned handled error on unknown `show` subcommands in `core/netsh_parser.gd`.
  - Updated `patches/scenes/screen/apps/netshell/net_shell.gd` to forward all `show` commands directly to `NetshParser` even before selecting a device via `rwn use`.
- **Tahap 6.8:**
  - Patched `AuthorName-RealWorldNetworking/patches/scenes/players/multiplayer_mouse.gd` (`_rwn_build_tooltip_lines(lgctl)` called from `_display_node_info_over_hover`): safely reads `rwn_state` via `.get(...)`, appends `IPv4 Addr` (`<ip>/<prefix>` or `<ip>/<prefix> (+N)`), `Gateway` (if `gateway_int != 0`), and `VLANs` (sorted IDs when `vlan_db` or `switchports` has non-default config), leaving unconfigured devices 100% vanilla.
  - Updated `AuthorName-RealWorldNetworking/rwn_pack_loader.gd` selftest (15/15 scripts, vanilla vs configured tooltip assertions).
  - Rebuilt `build/rwn_boot.pck` (1,429,104 bytes, 41 entries) and verified `RWN_SELFTEST=1 ./launch_rwn_mod.sh --headless` -> `SELFTEST_RC=0` (`scripts=15/15 ipv4_ok=true help_ok=true tables_ok=true neg_ok=true rwn_list_ok=true tooltip_ok=true`).
- **Git & Release Tagging (`v1.0.0`):**
  - Added strict `.gitignore` excluding `launch/`, `build/*.pck`, `build/boot_assets/`, `.godot/`, `*.import`, `__pycache__/`, `*.pyc`, `*.log`, `*.core`, and native binaries (`*.x86_64`, `*.pck`, `*.so*`).
  - Initialized Git repository on branch `main`, committed source/docs/scripts cleanly, and tagged annotated release `v1.0.0`.

## 3. In-Progress / Blockers / Known Issues
- None. Save schema `rwn_mod_state` and L2/L3 engines untouched and 100% backward-compatible.

## 4. Exact Next Step for the Next Agent
- Run interactive Phase 4 E2E playtest in-game via `/home/hafizhsimpangan/Projects/mods-unpacked/launch_rwn_mod.sh`: verify hover tooltip display in GUI, `rwn list`, `rwn help`, L2 VLAN isolation, Intra-VLAN & Router-on-a-Stick Inter-VLAN `ping`, mixed-port routing, `no <cmd>` cleanup, and Save/Load persistence.
