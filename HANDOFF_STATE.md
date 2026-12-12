# HANDOFF_STATE.md
- **Last Active Agent:** Codex
- **Last Updated:** 2026-12-12 13:17
- **Current Phase:** v1.1.1 — Windows launcher bundle, Linux regression verified

## 1. Discovered Game Internals (Do Not Re-Scan)
- Paths relative to `AuthorName-RealWorldNetworking/patches/scenes/`. Simulation root G is `graph_network_simulation/`. Godot 4.6.2 template_release requires guarded Variant returns and valid instances. Load game scripts dynamically in the bootstrap after mounting base_game.pck.
- `netsh` script path & entry method: `screen/apps/netshell/net_shell.gd :: _rwn_try_exec(cmdstr, stdout)`. Vanilla `screen/terminal/routines/ping.gd :: run_with_args` sends traffic class icmp and request_data "netsh ping" via the debugger. CurrentSession.find_all_devices() returns an untyped Array.
- Packet class/object structure: `G/logic/base_classes/network_packet_root.gd :: get_packet` returns Dictionary with root, src_controller, src_hwaddr, src_laddr, dst_laddr, ttl, curr_ingress_port_id, previous_controller, traffic_class and rwn_vlan_id. `G/logic/modules/packet_control.gd :: receive_packet, _on_clock_timeout, _process_in_queue, put_packet_to_out_queue, flush_out_queue` carry rwn_next_hop, rwn_l2_budget, rwn_echo_request and rwn_dhcp.
- Switch/Router/Host node classes: `units/device_unit.gd` with `G/logic/logic_controller.gd`, processors in `G/programs/base_classes/packet_processors/{network_hub,vlan_hub,network_router,vlan_router,ha_router}.gd`. Tooltip in `players/multiplayer_mouse.gd :: _rwn_build_tooltip_lines`.
- Save/Load manager path: `G/logic/logic_controller.gd :: _on_save_export(save_obj), _on_save_import(save_obj)` via rwn_mod_state and DeviceNetState.to_dict/from_dict.

## 2. Completed Work
- [x] Phases 1–3 and prior Tahap 1–6.8 retained from v1.0.0. Bootstrap PCK overlay via build_rwn_pck.py and launch_rwn_mod.sh. Original game installation unchanged.
- [x] Tahap 7 docs renamed and extended in doc/PRD.md, doc/SRS.md and doc/TDD.md. Updated manifest.json and HANDOFF_STATE.md.
- [x] Added core/routing_table.gd and core/dhcp_engine.gd. Updated core/{ipv4_utils,device_net_state,router_l3_engine,netsh_parser}.gd for LPM, gateway resolution, DORA, expiry, exclusions, diagnostics and persistence.
- [x] Updated packet_control.gd, network_router.gd, vlan_router.gd, added ha_router.gd for forwarding, L2 targeting and echo reply. Updated logic_controller.gd and network_packet_root.gd for DNS, net_shell.gd and multiplayer_mouse.gd for DORA status.
- [x] Updated rwn_pack_loader.gd. Rebuilt ignored build/rwn_boot.pck (1,459,660 bytes, 45 entries). RWN_SELFTEST=1 ./launch_rwn_mod.sh --headless returned 0, scripts 18/18, stage7_ok=true. Both ping directions TTL 30/30 through two routers, DHCP .11 after exclusions and renew before/after JSON load, tagged router client via switch, VLAN isolation, release, expiry, metric, TTL, invalid input, CLI tables and legacy state passed.

- [x] v1.1.1 added launch_rwn_mod.bat (drag-and-drop, local/game and Steam paths), updated build_rwn_pck.py to generate build/launch_rwn_mod.bat with CRLF next to build/rwn_boot.pck (1,460,636 bytes). Both artifacts are ignored via .gitignore. Bumped manifest.json.
- [x] rwn_pack_loader.gd resolves RWN_BASE_PCK, base_game.pck, tower_networking_inc.pck, resources.pck and other PCKs excluding rwn_boot.pck. RWN_GAME_DIR points to the original EXE directory in temporary-copy mode. Verified normal Linux launcher (SELFTEST_RC=0, 18/18, stage7_ok=true), plus six isolated headless runs using regular files, spaces in paths, override priority, fallback names, bootstrap exclusion and a separate temporary executable directory. No networking or Linux launcher changes.

## 3. In-Progress / Blockers / Known Issues
- [/] Phase 4 headless tests step real packet queues with simulated socket links and clocks. Save tests round-trip state through JSON. Interactive GUI, physical cabling and full game save files remain unverified.
- v1.0.0 baseline and v1.1.0 both log user://mods/ missing, base_ui.tscn:79 load failure and shutdown resource diagnostics in headless mode. No GDScript errors in final test.
- DHCP uses simulated broadcast frames, explicit renew via DORA, Unix seconds and one binding per client HWADDR on each server. No relay or automatic T1/T2 renewals.

- [/] Windows cmd.exe and Steam/standalone installs unavailable here. Linux game binary explicitly rejects --main-pack (path overrides compiled out). The BAT checks for that diagnostic with findstr and uses a temporary rwn_boot.exe, pack and DLL copies when detected. This detection and cleanup still need native Windows testing.

## 4. Exact Next Step for the Next Agent
- [ ] Test the two build files on native Windows Steam and standalone installs, confirming the launcher opens the mod, loads the original game PCK and removes temporary compatibility files on exit.
