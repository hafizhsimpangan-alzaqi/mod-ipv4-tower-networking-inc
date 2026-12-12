extends RefCounted

const IPv4Utils = preload("ipv4_utils.gd")

const DEFAULT_VLAN_ID: int = 1
const MIN_VLAN_ID: int = 1
const MAX_VLAN_ID: int = 4094

# Host default gateway (0 = unset).
var gateway_int: int = 0

# Key: interface name (e.g. "eth0", "eth0.10").
var interfaces: Dictionary = {}

# O(1) index for Router-on-a-Stick: { parent_if: { vlan_id(int): sub_if_name } }.
var subif_by_parent_vlan: Dictionary = {}

# Switch VLAN database: { vlan_id(int): vlan_name(String) }. VLAN 1 always exists.
var vlan_db: Dictionary = {
	DEFAULT_VLAN_ID: "default",
}

# Switchport config keyed by port_id(String).
var switchports: Dictionary = {}

# Static routes configured by user; merged with connected routes into routing_table.
var static_routes: Array = []
var dhcp_pools = {}
var dhcp_bindings = {}
var dhcp_excluded_ranges = []
var dhcp_offers = {}
var dhcp_pending = {}

# Combined connected + static routes, sorted descending by prefix then ascending by metric.
var routing_table: Array = []


static func is_valid_vlan_id(vlan_id: int) -> bool:
	return vlan_id >= MIN_VLAN_ID and vlan_id <= MAX_VLAN_ID


func _make_default_interface(parent: String = "", vlan_id: int = 0) -> Dictionary:
	return {
		"dhcp_enabled": false, "lease_expires_at": 0, "dns_servers": [],
		"domain_name": "", "dhcp_gateway": 0, "dhcp_server": "",
		"ip_int": 0,
		"prefix": 0,
		"mask_int": 0,
		"network_int": 0,
		"broadcast_int": 0,
		"up": true,
		"is_subinterface": not parent.is_empty(),
		"parent": parent,
		"vlan_id": vlan_id,
	}


func _make_default_switchport() -> Dictionary:
	return {
		"mode": "access",
		"access_vlan": DEFAULT_VLAN_ID,
		"native_vlan": DEFAULT_VLAN_ID,
		"allow_all_vlans": true,
		"allowed_vlans": {},
		"up": true,
	}


# --- Interfaces & Sub-Interfaces (Host / Router) ---

func ensure_interface(if_name: String) -> Dictionary:
	if not interfaces.has(if_name):
		interfaces[if_name] = _make_default_interface()
	return interfaces[if_name]


func is_interface_effectively_up(if_name: String) -> bool:
	if not interfaces.has(if_name):
		return false
	var cfg: Dictionary = interfaces[if_name]
	if not cfg.get("up", true):
		return false
	if cfg.get("is_subinterface", false):
		var parent_if: String = str(cfg.get("parent", ""))
		if interfaces.has(parent_if) and not interfaces[parent_if].get("up", true):
			return false
	return true


func set_interface_up(if_name: String, is_up: bool) -> void:
	var cfg: Dictionary = ensure_interface(if_name)
	cfg["up"] = is_up
	rebuild_routing_table()


func create_subinterface(parent_if: String, sub_id: int, vlan_id: int = 0) -> Dictionary:
	if parent_if.is_empty() or sub_id < 0:
		return {"ok": false, "error": "ERR: Invalid sub-interface identifier"}
	var sub_name: String = "%s.%d" % [parent_if, sub_id]
	# Validate VLAN ID & uniqueness before mutating interfaces (prevents ghost sub-interfaces).
	if vlan_id != 0:
		if not is_valid_vlan_id(vlan_id):
			return {"ok": false, "error": "ERR: VLAN ID must be between 1 and 4094"}
		var existing_map: Dictionary = subif_by_parent_vlan.get(parent_if, {})
		if existing_map.has(vlan_id) and existing_map[vlan_id] != sub_name:
			return {"ok": false, "error": "ERR: VLAN %d already assigned to %s" % [vlan_id, existing_map[vlan_id]]}

	ensure_interface(parent_if)
	if not interfaces.has(sub_name):
		interfaces[sub_name] = _make_default_interface(parent_if, 0)
	if vlan_id != 0:
		return set_subinterface_vlan(sub_name, vlan_id)
	return {"ok": true, "error": "", "name": sub_name}


func delete_subinterface(sub_name: String) -> Dictionary:
	if not interfaces.has(sub_name):
		return {"ok": false, "error": "ERR: Sub-interface %s does not exist" % sub_name}
	var cfg: Dictionary = interfaces[sub_name]
	if not cfg.get("is_subinterface", false):
		return {"ok": false, "error": "ERR: %s is not a sub-interface" % sub_name}

	var parent_if: String = str(cfg.get("parent", ""))
	var vid: int = int(cfg.get("vlan_id", 0))
	if subif_by_parent_vlan.has(parent_if):
		var parent_map: Dictionary = subif_by_parent_vlan[parent_if]
		if vid != 0 and parent_map.get(vid, "") == sub_name:
			parent_map.erase(vid)
		if parent_map.is_empty():
			subif_by_parent_vlan.erase(parent_if)

	_reset_client(sub_name)
	interfaces.erase(sub_name)
	rebuild_routing_table()
	return {"ok": true, "error": ""}


func set_subinterface_vlan(sub_name: String, vlan_id: int) -> Dictionary:
	if not is_valid_vlan_id(vlan_id):
		return {"ok": false, "error": "ERR: VLAN ID must be between 1 and 4094"}
	if not interfaces.has(sub_name) or not interfaces[sub_name]["is_subinterface"]:
		return {"ok": false, "error": "ERR: Target is not a sub-interface"}

	var cfg: Dictionary = interfaces[sub_name]
	var parent_if: String = cfg["parent"]
	if not subif_by_parent_vlan.has(parent_if):
		subif_by_parent_vlan[parent_if] = {}
	var parent_map: Dictionary = subif_by_parent_vlan[parent_if]

	# Enforce unique 802.1Q VLAN ID per physical parent interface (SRS-L3-02).
	if parent_map.has(vlan_id) and parent_map[vlan_id] != sub_name:
		return {"ok": false, "error": "ERR: VLAN %d already assigned to %s" % [vlan_id, parent_map[vlan_id]]}

	var old_vlan: int = cfg["vlan_id"]
	if old_vlan != 0 and parent_map.get(old_vlan, "") == sub_name:
		parent_map.erase(old_vlan)

	cfg["vlan_id"] = vlan_id
	parent_map[vlan_id] = sub_name
	return {"ok": true, "error": "", "name": sub_name}


func get_subinterface_by_vlan(parent_if: String, vlan_id: int) -> String:
	if not subif_by_parent_vlan.has(parent_if):
		return ""
	return subif_by_parent_vlan[parent_if].get(vlan_id, "")


func set_interface_ip(if_name: String, arg1: String, arg2: String = "") -> Dictionary:
	var parsed: Dictionary = IPv4Utils.parse_ip_args(arg1, arg2)
	if not parsed["valid"]:
		return {"ok": false, "error": parsed["error"]}
	if not IPv4Utils.is_usable_host_ip(parsed["ip_int"], parsed["prefix"]):
		return {"ok": false, "error": "ERR: IP cannot be network or broadcast address"}

	# Prevent VLSM subnet overlap across distinct interfaces on the same device.
	for other_name in interfaces.keys():
		if other_name == if_name:
			continue
		var other: Dictionary = interfaces[other_name]
		if other["ip_int"] == 0:
			continue
		if IPv4Utils.subnets_overlap(parsed["network_int"], parsed["prefix"], other["network_int"], other["prefix"]):
			return {"ok": false, "error": "ERR: Subnet overlaps with interface %s" % other_name}

	var cfg: Dictionary = ensure_interface(if_name)
	_reset_client(if_name)
	cfg["ip_int"] = parsed["ip_int"]
	cfg["prefix"] = parsed["prefix"]
	cfg["mask_int"] = parsed["mask_int"]
	cfg["network_int"] = parsed["network_int"]
	cfg["broadcast_int"] = parsed["broadcast_int"]
	rebuild_routing_table()
	return {"ok": true, "error": ""}


func clear_interface_ip(if_name: String) -> Dictionary:
	if not interfaces.has(if_name):
		return {"ok": false, "error": "ERR: Interface %s does not exist" % if_name}
	var cfg: Dictionary = interfaces[if_name]
	_reset_client(if_name)
	cfg["ip_int"] = 0
	cfg["prefix"] = 0
	cfg["mask_int"] = 0
	cfg["network_int"] = 0
	cfg["broadcast_int"] = 0
	rebuild_routing_table()
	return {"ok": true, "error": ""}


func _reset_client(port: String):
	var cfg = interfaces[port]
	dhcp_pending.erase(port)
	if cfg.dhcp_enabled:
		if gateway_int == cfg.dhcp_gateway:
			gateway_int = 0
		cfg.merge({"dhcp_enabled": false, "lease_expires_at": 0, "dns_servers": [],
			"domain_name": "", "dhcp_gateway": 0, "dhcp_server": ""}, true)


func expire_leases():
	if interfaces.is_empty() and dhcp_bindings.is_empty() and dhcp_offers.is_empty():
		return
	var now = int(Time.get_unix_time_from_system())
	for table in [dhcp_bindings, dhcp_offers, dhcp_pending]:
		for key in table.keys():
			if not table[key] is Dictionary or _safe_int(table[key].get("expires")) <= now:
				table.erase(key)
	for port in interfaces:
		var cfg = interfaces[port]
		if cfg.dhcp_enabled and cfg.lease_expires_at > 0 and cfg.lease_expires_at <= now:
			clear_interface_ip(port)
			cfg.dhcp_enabled = true


func set_gateway(ip_str: String) -> Dictionary:
	var gw_int: int = IPv4Utils.ip_to_int(ip_str)
	if gw_int < 0:
		return {"ok": false, "error": "ERR: Invalid gateway IPv4 address"}
	gateway_int = gw_int
	return {"ok": true, "error": ""}


func clear_gateway() -> Dictionary:
	gateway_int = 0
	return {"ok": true, "error": ""}


# --- VLAN Database (Switch) ---

func has_vlan(vlan_id: int) -> bool:
	return vlan_db.has(vlan_id)


func create_vlan(vlan_id: int, vlan_name: String = "") -> Dictionary:
	if not is_valid_vlan_id(vlan_id):
		return {"ok": false, "error": "ERR: VLAN ID must be between 1 and 4094"}
	var label: String = vlan_name if not vlan_name.is_empty() else ("VLAN%04d" % vlan_id)
	vlan_db[vlan_id] = label
	return {"ok": true, "error": ""}


func delete_vlan(vlan_id: int) -> Dictionary:
	if vlan_id == DEFAULT_VLAN_ID:
		return {"ok": false, "error": "ERR: Cannot delete default VLAN 1"}
	if not vlan_db.has(vlan_id):
		return {"ok": false, "error": "ERR: VLAN %d does not exist" % vlan_id}
	vlan_db.erase(vlan_id)

	var reset_ports: Array = []
	for port_id in switchports.keys():
		var p: Dictionary = switchports[port_id]
		var touched: bool = false
		if int(p.get("access_vlan", DEFAULT_VLAN_ID)) == vlan_id:
			p["access_vlan"] = DEFAULT_VLAN_ID
			touched = true
		if int(p.get("native_vlan", DEFAULT_VLAN_ID)) == vlan_id:
			p["native_vlan"] = DEFAULT_VLAN_ID
			touched = true
		var allowed = p.get("allowed_vlans", {})
		if allowed is Dictionary and allowed.has(vlan_id):
			allowed.erase(vlan_id)
		if touched:
			reset_ports.append(str(port_id))
	reset_ports.sort()
	return {"ok": true, "error": "", "reset_ports": reset_ports}


# --- Switchport Config (Switch) ---

func ensure_switchport(port_id: String) -> Dictionary:
	if not switchports.has(port_id):
		switchports[port_id] = _make_default_switchport()
	return switchports[port_id]


func get_switchport(port_id: String) -> Dictionary:
	if switchports.has(port_id):
		return switchports[port_id]
	return _make_default_switchport()


func set_port_mode(port_id: String, mode: String) -> Dictionary:
	if mode != "access" and mode != "trunk":
		return {"ok": false, "error": "ERR: Port mode must be 'access' or 'trunk'"}
	var cfg: Dictionary = ensure_switchport(port_id)
	cfg["mode"] = mode
	return {"ok": true, "error": ""}


func set_port_access_vlan(port_id: String, vlan_id: int) -> Dictionary:
	if not is_valid_vlan_id(vlan_id):
		return {"ok": false, "error": "ERR: VLAN ID must be between 1 and 4094"}
	var cfg: Dictionary = ensure_switchport(port_id)
	cfg["access_vlan"] = vlan_id
	return {"ok": true, "error": ""}


func set_port_native_vlan(port_id: String, vlan_id: int) -> Dictionary:
	if not is_valid_vlan_id(vlan_id):
		return {"ok": false, "error": "ERR: VLAN ID must be between 1 and 4094"}
	var cfg: Dictionary = ensure_switchport(port_id)
	cfg["native_vlan"] = vlan_id
	return {"ok": true, "error": ""}


func set_port_trunk_allowed(port_id: String, vlan_ids: Array, allow_all: bool = false) -> Dictionary:
	var cfg: Dictionary = ensure_switchport(port_id)
	if allow_all:
		cfg["allow_all_vlans"] = true
		cfg["allowed_vlans"] = {}
		return {"ok": true, "error": ""}

	var allowed: Dictionary = {}
	for raw_id in vlan_ids:
		var vid: int = int(raw_id)
		if not is_valid_vlan_id(vid):
			return {"ok": false, "error": "ERR: Invalid VLAN ID %s in allowed list" % str(raw_id)}
		allowed[vid] = true
	cfg["allow_all_vlans"] = false
	cfg["allowed_vlans"] = allowed
	return {"ok": true, "error": ""}


func reset_switchport(port_id: String) -> Dictionary:
	if port_id.is_empty():
		return {"ok": false, "error": "ERR: Invalid port identifier"}
	switchports[port_id] = _make_default_switchport()
	return {"ok": true, "error": ""}


func remove_port_trunk_allowed_vlan(port_id: String, vlan_id: int) -> Dictionary:
	if not is_valid_vlan_id(vlan_id):
		return {"ok": false, "error": "ERR: VLAN ID must be between 1 and 4094"}
	var cfg: Dictionary = ensure_switchport(port_id)
	if cfg.get("allow_all_vlans", false):
		var expanded: Dictionary = {}
		for vid in vlan_db.keys():
			if int(vid) != vlan_id:
				expanded[int(vid)] = true
		cfg["allow_all_vlans"] = false
		cfg["allowed_vlans"] = expanded
		return {"ok": true, "error": ""}

	var allowed: Dictionary = cfg.get("allowed_vlans", {})
	if not allowed.has(vlan_id):
		return {"ok": false, "error": "ERR: VLAN %d is not in trunk allowed list on port %s" % [vlan_id, port_id]}
	allowed.erase(vlan_id)
	return {"ok": true, "error": ""}


func is_vlan_allowed_on_trunk(port_cfg: Dictionary, vlan_id: int) -> bool:
	if not has_vlan(vlan_id):
		return false
	if port_cfg.get("allow_all_vlans", false):
		return true
	return port_cfg.get("allowed_vlans", {}).has(vlan_id)


# --- Routing Table (Preparation for Layer 3) ---

func add_static_route(network_int: int, prefix: int, next_hop_int: int, out_interface: String = "", metric: int = 1) -> Dictionary:
	var mask_int: int = IPv4Utils.prefix_to_mask(prefix)
	if mask_int < 0 or network_int < 0 or network_int > IPv4Utils.MASK_32BIT:
		return {"ok": false, "error": "ERR: Invalid route network or prefix"}
	if next_hop_int < 0 or next_hop_int > IPv4Utils.MASK_32BIT:
		return {"ok": false, "error": "ERR: Invalid next-hop IPv4 address"}

	var norm_net: int = (network_int & mask_int) & IPv4Utils.MASK_32BIT
	var safe_metric: int = maxi(metric, 1)
	for existing in static_routes:
		if (
			existing["network_int"] == norm_net
			and existing["prefix"] == prefix
			and existing["next_hop_int"] == next_hop_int
			and existing["out_interface"] == out_interface
		):
			existing["metric"] = safe_metric
			rebuild_routing_table()
			return {"ok": true, "error": "", "updated": true}

	static_routes.append({
		"network_int": norm_net,
		"prefix": prefix,
		"mask_int": mask_int,
		"next_hop_int": next_hop_int,
		"out_interface": out_interface,
		"metric": safe_metric,
		"type": "static",
	})
	rebuild_routing_table()
	return {"ok": true, "error": "", "updated": false}


func remove_static_route(network_int: int, prefix: int, next_hop_int: int = -1) -> bool:
	var mask_int: int = IPv4Utils.prefix_to_mask(prefix)
	if mask_int < 0:
		return false
	var norm_net: int = (network_int & mask_int) & IPv4Utils.MASK_32BIT
	var removed: bool = false
	for i in range(static_routes.size() - 1, -1, -1):
		var r: Dictionary = static_routes[i]
		if r["network_int"] == norm_net and r["prefix"] == prefix and (next_hop_int < 0 or r["next_hop_int"] == next_hop_int):
			static_routes.remove_at(i)
			removed = true
	if removed:
		rebuild_routing_table()
	return removed


func rebuild_routing_table() -> void:
	routing_table.clear()
	for if_name in interfaces.keys():
		var cfg: Dictionary = interfaces[if_name]
		if not is_interface_effectively_up(if_name) or cfg.get("ip_int", 0) == 0:
			continue
		routing_table.append({
			"network_int": cfg["network_int"],
			"prefix": cfg["prefix"],
			"mask_int": cfg["mask_int"],
			"next_hop_int": 0,
			"out_interface": if_name,
			"metric": 0,
			"type": "connected",
		})
	for r in static_routes:
		routing_table.append(r.duplicate())

	# Longest Prefix Match first, then lowest metric.
	routing_table.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["prefix"] != b["prefix"]:
			return a["prefix"] > b["prefix"]
		return a["metric"] < b["metric"]
	)


# --- Serialization (JSON-safe: int Dictionary keys converted to String) ---

func to_dict() -> Dictionary:
	var vlan_db_out: Dictionary = {}
	for vid in vlan_db.keys():
		vlan_db_out[str(vid)] = vlan_db[vid]

	var ports_out: Dictionary = {}
	for port_id in switchports.keys():
		var p: Dictionary = switchports[port_id]
		var allowed_list: Array = []
		for vid in p.get("allowed_vlans", {}).keys():
			allowed_list.append(int(vid))
		allowed_list.sort()
		ports_out[port_id] = {
			"mode": p.get("mode", "access"),
			"access_vlan": int(p.get("access_vlan", DEFAULT_VLAN_ID)),
			"native_vlan": int(p.get("native_vlan", DEFAULT_VLAN_ID)),
			"allow_all_vlans": bool(p.get("allow_all_vlans", true)),
			"allowed_vlans": allowed_list,
			"up": bool(p.get("up", true)),
		}

	var ifaces_out: Dictionary = {}
	for if_name in interfaces.keys():
		ifaces_out[if_name] = interfaces[if_name].duplicate(true)

	var static_out: Array = []
	for r in static_routes:
		static_out.append(r.duplicate())

	return {
		"version": 1,
		"dhcp_pools": dhcp_pools.duplicate(true),
		"dhcp_excluded_ranges": dhcp_excluded_ranges.duplicate(true),
		"dhcp_bindings": dhcp_bindings.duplicate(true),
		"gateway_int": gateway_int,
		"interfaces": ifaces_out,
		"vlan_db": vlan_db_out,
		"switchports": ports_out,
		"static_routes": static_out,
	}


static func _safe_int(val, default_val: int = 0) -> int:
	if val is int or val is float:
		return int(val)
	return default_val


func from_dict(data: Dictionary) -> void:
	gateway_int = _safe_int(data.get("gateway_int", 0)) & IPv4Utils.MASK_32BIT
	dhcp_pending.clear()
	dhcp_offers.clear()
	var pools = data.get("dhcp_pools", {})
	var bindings = data.get("dhcp_bindings", {})
	var ranges = data.get("dhcp_excluded_ranges", data.get("dhcp_excluded", []))
	dhcp_pools = pools.duplicate(true) if pools is Dictionary else {}
	dhcp_bindings = bindings.duplicate(true) if bindings is Dictionary else {}
	dhcp_excluded_ranges.clear()
	if ranges is Array:
		for pair in ranges:
			if pair is Array and pair.size() == 2:
				var first = _safe_int(pair[0], -1)
				var last = _safe_int(pair[1], -1)
				if first >= 0 and last >= first and last <= IPv4Utils.MASK_32BIT:
					dhcp_excluded_ranges.append([first, last])
	interfaces.clear()
	subif_by_parent_vlan.clear()

	var raw_ifaces = data.get("interfaces", {})
	if raw_ifaces is Dictionary:
		for if_name in raw_ifaces.keys():
			var src = raw_ifaces[if_name]
			if not (src is Dictionary):
				continue
			var parent: String = str(src.get("parent", ""))
			var vid: int = _safe_int(src.get("vlan_id", 0))
			var cfg: Dictionary = _make_default_interface(parent, vid)
			cfg["ip_int"] = _safe_int(src.get("ip_int", 0)) & IPv4Utils.MASK_32BIT
			cfg["prefix"] = _safe_int(src.get("prefix", 0))
			cfg["mask_int"] = _safe_int(src.get("mask_int", 0)) & IPv4Utils.MASK_32BIT
			cfg["network_int"] = _safe_int(src.get("network_int", 0)) & IPv4Utils.MASK_32BIT
			cfg["broadcast_int"] = _safe_int(src.get("broadcast_int", 0)) & IPv4Utils.MASK_32BIT
			cfg["up"] = bool(src.get("up", true))
			cfg["is_subinterface"] = bool(src.get("is_subinterface", not parent.is_empty()))
			cfg.dhcp_enabled = bool(src.get("dhcp_enabled", false))
			cfg.lease_expires_at = _safe_int(src.get("lease_expires_at"))
			cfg.dhcp_gateway = _safe_int(src.get("dhcp_gateway"))
			cfg.dhcp_server = str(src.get("dhcp_server", ""))
			cfg.domain_name = str(src.get("domain_name", ""))
			if src.get("dns_servers") is Array:
				cfg.dns_servers = src.dns_servers.duplicate()
			interfaces[str(if_name)] = cfg
			if cfg["is_subinterface"] and not parent.is_empty() and is_valid_vlan_id(vid):
				if not subif_by_parent_vlan.has(parent):
					subif_by_parent_vlan[parent] = {}
				subif_by_parent_vlan[parent][vid] = str(if_name)

	vlan_db.clear()
	vlan_db[DEFAULT_VLAN_ID] = "default"
	var raw_vlans = data.get("vlan_db", {})
	if raw_vlans is Dictionary:
		for raw_k in raw_vlans.keys():
			var k_str: String = str(raw_k)
			if k_str.is_valid_int():
				var vid: int = k_str.to_int()
				if is_valid_vlan_id(vid):
					vlan_db[vid] = str(raw_vlans[raw_k])

	switchports.clear()
	var raw_ports = data.get("switchports", {})
	if raw_ports is Dictionary:
		for port_id in raw_ports.keys():
			var src_p = raw_ports[port_id]
			if not (src_p is Dictionary):
				continue
			var p: Dictionary = _make_default_switchport()
			var mode: String = str(src_p.get("mode", "access"))
			p["mode"] = mode if (mode == "access" or mode == "trunk") else "access"
			p["access_vlan"] = _safe_int(src_p.get("access_vlan", DEFAULT_VLAN_ID), DEFAULT_VLAN_ID)
			p["native_vlan"] = _safe_int(src_p.get("native_vlan", DEFAULT_VLAN_ID), DEFAULT_VLAN_ID)
			p["allow_all_vlans"] = bool(src_p.get("allow_all_vlans", true))
			p["up"] = bool(src_p.get("up", true))
			var allowed_map: Dictionary = {}
			var raw_allowed = src_p.get("allowed_vlans", [])
			if raw_allowed is Array:
				for v in raw_allowed:
					var vid: int = _safe_int(v, -1)
					if is_valid_vlan_id(vid):
						allowed_map[vid] = true
			elif raw_allowed is Dictionary:
				for v in raw_allowed.keys():
					var v_str: String = str(v)
					if v_str.is_valid_int() and is_valid_vlan_id(v_str.to_int()):
						allowed_map[v_str.to_int()] = true
			p["allowed_vlans"] = allowed_map
			switchports[str(port_id)] = p

	static_routes.clear()
	var raw_routes = data.get("static_routes", [])
	if raw_routes is Array:
		for raw_r in raw_routes:
			if raw_r is Dictionary:
				var prefix: int = _safe_int(raw_r.get("prefix", -1), -1)
				var mask_int: int = IPv4Utils.prefix_to_mask(prefix)
				if mask_int < 0:
					continue
				static_routes.append({
					"network_int": (_safe_int(raw_r.get("network_int", 0)) & mask_int) & IPv4Utils.MASK_32BIT,
					"prefix": prefix,
					"mask_int": mask_int,
					"next_hop_int": _safe_int(raw_r.get("next_hop_int", 0)) & IPv4Utils.MASK_32BIT,
					"out_interface": str(raw_r.get("out_interface", "")),
					"metric": maxi(_safe_int(raw_r.get("metric", 1), 1), 1),
					"type": "static",
				})

	rebuild_routing_table()
	expire_leases()
