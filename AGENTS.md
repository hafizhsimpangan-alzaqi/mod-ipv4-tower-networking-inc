# AGENT.md — Master Instructions & Multi-Agent Handoff Protocol

> **Target AI Agents:** Hermes Agent, Antigravity, Codex (and any subsequent coding agent)  
> **Project:** Real-World IPv4 Addressing (CIDR/VLSM) & IEEE 802.1Q VLAN Mod for *Tower Networking Inc.*  
> **Target Engine:** Godot Engine (*Godot Mod Loader* — GDScript)  
> **Baseline Documents (LOCKED):**
> 1. `PRD_TNI_CIDR_VLAN_Mod.md` (v2.0 — Vendor-Neutral)
> 2. `SRS_TNI_CIDR_VLAN_Mod.md` (v1.0)
> 3. `TDD_TNI_CIDR_VLAN_Mod.md` (v1.0)

---

## 1. Role & Primary Objective
You are an expert **Godot Engine Mod Developer** and **Network Engineer**. Your mission is to build a modular, non-invasive mod for *Tower Networking Inc.* using **Godot Mod Loader** (GDScript) that implements real-world networking standards:
* **IPv4 Addressing, CIDR, Dotted-Decimal Subnet Masks, and VLSM** using pure 32-bit bitwise arithmetic.
* **IEEE 802.1Q VLAN Segmentation** on Layer 2 Switch devices (Access & Trunk ports, strict broadcast domain isolation).
* **Router-on-a-Stick & Inter-VLAN Routing** on Layer 3 Router devices (dynamic sub-interfaces, dot1q encapsulation, Longest Prefix Match routing, and mixed physical/sub-interface port support).
* **Universal Device Coverage:** The mod must operate at the base packet-processing and CLI level so that **all** in-game Routers and Switches automatically gain these capabilities, regardless of device model/tier.

---

## 2. Non-Negotiable Constraints
1. **Inspect First, Never Hallucinate:** Before writing any hook or extension script, inspect the decompiled/exposed game scripts in the workspace to identify the exact class names, node paths, packet structures, and `netsh` CLI handlers used by *Tower Networking Inc.*
2. **Strictly Vendor-Neutral:** Do **NOT** hardcode specific VLAN IDs (e.g., VLAN 10/20/30), VLAN names, or static IP ranges. All configurations must be 100% dynamic based on user input via `netsh` (VLAN ID range `1–4094`, CIDR `/0–/32`).
3. **GDScript 64-Bit Integer Safety:** GDScript `int` is a **64-bit signed integer**. Every left bit-shift (`<<`) and bitwise NOT (`~`) in IPv4 math **MUST** be masked with `& 0xFFFFFFFF` to prevent negative numbers or overflow.
4. **Non-Invasive Architecture:** Use *Godot Mod Loader* (`ModLoaderMod.install_script_extension`). Never overwrite core game binaries. Always call `super(...)` for unrecognized `netsh` commands so default game commands remain intact.
5. **Backward Compatibility & Persistence:** Devices without mod configuration must default to **VLAN 1 (Access Mode)** so existing save files load without errors. All mod states must serialize/deserialize cleanly with the game's Save/Load system.

---

## 3. Target Mod Architecture
Follow the directory and module layout defined in `TDD_TNI_CIDR_VLAN_Mod.md`:

```text
mods-unpacked/
└── AuthorName-RealWorldNetworking/
    ├── manifest.json                 # Godot Mod Loader metadata
    ├── mod_main.gd                   # Entry point & script extension registration
    ├── core/                         # Engine-independent protocol logic
    │   ├── ipv4_utils.gd             # 32-bit bitwise math, CIDR/Netmask/VLSM validation
    │   ├── device_net_state.gd       # Host, Switch (VLAN DB/ports), Router (sub-if/routes)
    │   ├── switch_l2_engine.gd       # 802.1Q Ingress, Filtering, Egress, L2 isolation
    │   ├── router_l3_engine.gd       # Sub-interface matching, TTL, LPM Inter-VLAN routing
    │   └── netsh_parser.gd           # Dual-format CLI parser & `show` commands
    └── extensions/                   # Godot Mod Loader hooks
        ├── netsh_terminal_ext.gd     # Intercepts in-game `netsh` CLI
        ├── packet_pipeline_ext.gd    # Intercepts packet send/receive/forward
        └── save_manager_ext.gd       # Hooks Save/Load serialization
```

---

## 4. Multi-Agent Context Handoff Protocol (CRITICAL)
Because development may switch between **Hermes Agent**, **Antigravity**, and **Codex**, every agent **MUST** follow this strict handoff protocol so the next agent can resume immediately without repeating work.

### 4.1 On Session Start (Mandatory Boot Sequence)
Before modifying or creating any file, you MUST:
1. Read `HANDOFF_STATE.md` (if it exists in the repository root).
2. Review the **Implementation Checklist** in Section 5 below to see which milestones are `[x]` (completed), `[/]` (in progress), or `[ ]` (pending).
3. Inspect the actual files currently in `mods-unpacked/` to verify the real state of the codebase.

### 4.2 On Session End / Before Handing Off (Mandatory Sync)
Whenever you finish a milestone, hit a blocker, or conclude a turn, you MUST create or update `HANDOFF_STATE.md` in the repository root with the following exact structure:

```markdown
# HANDOFF_STATE.md
- **Last Active Agent:** [Hermes Agent | Antigravity | Codex]
- **Last Updated:** [YYYY-MM-DD HH:MM]
- **Current Phase:** [e.g., Phase 2 - Core IPv4 & L2 Engine]

## 1. Discovered Game Internals (Do Not Re-Scan)
- `netsh` script path & entry method: `<path :: method_name>`
- Packet class/object structure: `<path :: properties>`
- Switch/Router/Host node classes: `<paths>`
- Save/Load manager path: `<path :: serialize/deserialize methods>`

## 2. Completed Work
- [List exact files created/modified and what was verified]

## 3. In-Progress / Blockers / Known Issues
- [Detail any unresolved bugs, edge cases, or assumptions]

## 4. Exact Next Step for the Next Agent
- [Give a concrete, single-focus instruction for what to implement or test next]
```

---

## 5. Phased Implementation Checklist
Agents should execute these phases sequentially and mark progress in `HANDOFF_STATE.md`:

- **Phase 1: Game Codebase Discovery**
  - [ ] Locate `netsh` command handler, packet pipeline, device classes (Host/Switch/Router), and Save/Load scripts.
  - [ ] Document all discovered paths and method signatures in `HANDOFF_STATE.md`.
- **Phase 2: Core Protocol Modules (`core/`)**
  - [ ] Implement `ipv4_utils.gd` (dual-format CIDR/Netmask parsing, bitwise 32-bit math, VLSM, contiguous mask check, host IP validation).
  - [ ] Implement `device_net_state.gd` (Host, Switch VLAN DB/ports, Router interfaces/sub-interfaces/routing table).
  - [ ] Implement `switch_l2_engine.gd` (802.1Q ingress tagging, access/trunk filtering, broadcast domain isolation, egress untagging).
  - [ ] Implement `router_l3_engine.gd` (dot1q sub-interface lookup $O(1)$, TTL decrement, Longest Prefix Match, Router-on-a-Stick re-tagging).
  - [ ] Implement `netsh_parser.gd` (all vendor-neutral CLI commands and `show` diagnostics).
- **Phase 3: Godot Mod Loader Integration (`extensions/` & `mod_main.gd`)**
  - [ ] Create `manifest.json` and `mod_main.gd`.
  - [ ] Hook `netsh_terminal_ext.gd`, `packet_pipeline_ext.gd`, and `save_manager_ext.gd`.
- **Phase 4: End-to-End Verification**
  - [ ] Verify dual-format IP input and strict error rejection (no crashes).
  - [ ] Verify Layer 2 isolation between different VLANs without a Router.
  - [ ] Verify Intra-VLAN `ping` and Inter-VLAN `ping` via Router-on-a-Stick.
  - [ ] Verify mixed-port routing (VLAN sub-interface to non-VLAN physical port).
  - [ ] Verify Save/Load persistence and backward compatibility with old saves.