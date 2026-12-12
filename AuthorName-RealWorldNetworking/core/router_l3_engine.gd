extends RefCounted

const Routes = preload("routing_table.gd")
const IPv4Utils = preload("ipv4_utils.gd")
const DeviceNetState = preload("device_net_state.gd")

# Pure Layer 3 IPv4 routing engine with Longest Prefix Match (LPM) and Router-on-a-Stick (802.1Q).


static func _is_interface_effectively_up(state: DeviceNetState, if_name: String) -> bool:
	return state.is_interface_effectively_up(if_name)


static func resolve_ingress_interface(state: DeviceNetState, ingress_physical_port: String, packet_vlan_id: int) -> Dictionary:
	if packet_vlan_id < 0:
		return {"ok": false, "interface": "", "reason": "INVALID_VLAN_ID"}

	if packet_vlan_id > 0:
		var sub_if: String = state.get_subinterface_by_vlan(ingress_physical_port, packet_vlan_id)
		if sub_if.is_empty():
			return {"ok": false, "interface": "", "reason": "NO_SUBINTERFACE"}
		if not _is_interface_effectively_up(state, sub_if):
			return {"ok": false, "interface": "", "reason": "INGRESS_INTERFACE_DOWN"}
		if int(state.interfaces[sub_if].get("ip_int", 0)) == 0:
			return {"ok": false, "interface": "", "reason": "INGRESS_NO_IP"}
		return {"ok": true, "interface": sub_if, "reason": ""}

	# Untagged frame maps to routed physical parent port.
	if not state.interfaces.has(ingress_physical_port):
		return {"ok": false, "interface": "", "reason": "NO_INGRESS_INTERFACE"}
	if not _is_interface_effectively_up(state, ingress_physical_port):
		return {"ok": false, "interface": "", "reason": "INGRESS_INTERFACE_DOWN"}
	if int(state.interfaces[ingress_physical_port].get("ip_int", 0)) == 0:
		return {"ok": false, "interface": "", "reason": "INGRESS_NO_IP"}
	return {"ok": true, "interface": ingress_physical_port, "reason": ""}


static func find_local_interface(state: DeviceNetState, dst_ip_int: int) -> String:
	for if_name in state.interfaces.keys():
		if not _is_interface_effectively_up(state, if_name):
			continue
		var ip_int: int = int(state.interfaces[if_name].get("ip_int", 0))
		if ip_int != 0 and ip_int == dst_ip_int:
			return str(if_name)
	return ""


static func lookup_route(state: DeviceNetState, dst_ip_int: int) -> Dictionary:
	return Routes.lookup(state, dst_ip_int)


static func _drop(reason: String, ingress_if: String = "", new_ttl: int = 0) -> Dictionary:
	return {
		"action": "DROP",
		"reason": reason,
		"ingress_interface": ingress_if,
		"out_physical_port": "",
		"out_interface": "",
		"out_vlan_id": 0,
		"tagged": false,
		"next_hop_int": 0,
		"new_ttl": new_ttl,
		"matched_route": {},
	}


static func route_packet(
	state: DeviceNetState,
	ingress_physical_port: String,
	packet_vlan_id: int,
	dst_ip_int: int,
	ttl: int
) -> Dictionary:
	if dst_ip_int < 0 or dst_ip_int > IPv4Utils.MASK_32BIT:
		return _drop("INVALID_DST_IP", "", ttl)

	# 1. Ingress interface resolution (physical port or 802.1Q sub-interface).
	var ingress: Dictionary = resolve_ingress_interface(state, ingress_physical_port, packet_vlan_id)
	if not ingress["ok"]:
		return _drop(ingress["reason"], "", ttl)
	var ingress_if: String = ingress["interface"]

	# 2. Local delivery check (e.g., ping to router gateway IP) before TTL decrement.
	var local_if: String = find_local_interface(state, dst_ip_int)
	if not local_if.is_empty():
		return {
			"action": "LOCAL_DELIVER",
			"reason": "",
			"ingress_interface": ingress_if,
			"local_interface": local_if,
			"out_physical_port": "",
			"out_interface": local_if,
			"out_vlan_id": 0,
			"tagged": false,
			"next_hop_int": dst_ip_int,
			"new_ttl": ttl,
			"matched_route": {},
		}

	# 3. TTL decrement & expiry check.
	var new_ttl: int = ttl - 1
	if new_ttl <= 0:
		return _drop("TTL_EXPIRED", ingress_if, new_ttl)

	# 4. Longest Prefix Match (LPM) lookup.
	var matched_route: Dictionary = lookup_route(state, dst_ip_int)
	if matched_route.is_empty():
		return _drop("NO_ROUTE", ingress_if, new_ttl)

	return egress(state, dst_ip_int, new_ttl, ingress_if, matched_route)


static func originate(state, dst: int, ttl: int) -> Dictionary:
	var route := Routes.lookup(state, dst)
	if route.is_empty():
		return _drop("NO_ROUTE")
	return egress(state, dst, ttl, "", route)


static func egress(state, dst_ip_int: int, new_ttl: int, ingress_if: String, matched_route: Dictionary) -> Dictionary:
	var out_if: String = str(matched_route.out_interface)
	var route_next_hop: int = int(matched_route.next_hop_int)

	# 5. Egress interface status & 802.1Q encapsulation decision.
	if out_if.is_empty() or not _is_interface_effectively_up(state, out_if):
		return _drop("EGRESS_INTERFACE_DOWN", ingress_if, new_ttl)

	var out_cfg: Dictionary = state.interfaces[out_if]
	var out_physical_port: String = out_if
	var out_vlan_id: int = 0
	var tagged: bool = false

	if out_cfg.get("is_subinterface", false):
		out_physical_port = str(out_cfg.get("parent", ""))
		out_vlan_id = int(out_cfg.get("vlan_id", 0))
		if out_physical_port.is_empty() or out_vlan_id <= 0:
			return _drop("EGRESS_INVALID_SUBINTERFACE", ingress_if, new_ttl)
		tagged = true

	var effective_next_hop: int = route_next_hop if route_next_hop != 0 else dst_ip_int

	return {
		"action": "FORWARD",
		"reason": "",
		"ingress_interface": ingress_if,
		"out_physical_port": out_physical_port,
		"out_interface": out_if,
		"out_vlan_id": out_vlan_id,
		"tagged": tagged,
		"next_hop_int": effective_next_hop,
		"new_ttl": new_ttl,
		"matched_route": matched_route,
	}
