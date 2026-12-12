extends RefCounted

const IPv4Utils = preload("ipv4_utils.gd")

# Input sorted by descending prefix, then ascending metric. Never resolve a
# gateway through another default route or through the router itself.
static func connected(state, ip: int) -> String:
	for r in state.routing_table:
		if r.type == "connected" and (ip & int(r.mask_int)) == r.network_int:
			if ip != state.interfaces[r.out_interface].ip_int and IPv4Utils.is_usable_host_ip(ip, r.prefix):
				return r.out_interface
	return ""


static func lookup(state, dst: int) -> Dictionary:
	for r in state.routing_table:
		if (dst & int(r.mask_int)) != r.network_int:
			continue
		if r.next_hop_int == 0:
			if state.is_interface_effectively_up(r.out_interface):
				return r
			continue
		var port := connected(state, r.next_hop_int)
		if port.is_empty() or (r.out_interface != "" and r.out_interface != port):
			continue
		var resolved = r.duplicate()
		resolved.out_interface = port
		return resolved
	if state.gateway_int != 0:
		var port := connected(state, state.gateway_int)
		if not port.is_empty():
			return {"out_interface": port, "next_hop_int": state.gateway_int, "prefix": 0}
	return {}
