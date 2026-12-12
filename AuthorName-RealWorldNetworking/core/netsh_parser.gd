extends RefCounted

const DHCP = preload("dhcp_engine.gd")
const Routes = preload("routing_table.gd")
const IPv4Utils = preload("ipv4_utils.gd")
const DeviceNetState = preload("device_net_state.gd")

# Vendor-neutral CLI parser for netsh commands.
# Return contract: { "handled": bool, "ok": bool, "output": String }.


static func _res(handled: bool, ok: bool, output: String) -> Dictionary:
	return {"handled": handled, "ok": ok, "output": output}


static func is_help_token(s: String) -> bool:
	return s.to_lower() in ["help", "--help", "-h", "?"]


static func format_table(headers: Array, rows: Array) -> String:
	var col_count: int = headers.size()
	if col_count == 0:
		return ""
	var widths: Array[int] = []
	for i in col_count:
		widths.append(str(headers[i]).length())
	for row in rows:
		if not (row is Array):
			continue
		var lim: int = mini(col_count, row.size())
		for i in lim:
			var cell_len: int = str(row[i]).length()
			if cell_len > widths[i]:
				widths[i] = cell_len

	var hdr_cells := PackedStringArray()
	var sep_cells := PackedStringArray()
	for i in col_count:
		hdr_cells.append(str(headers[i]).rpad(widths[i], " "))
		sep_cells.append("-".repeat(widths[i]))

	var out_lines := PackedStringArray()
	out_lines.append(" | ".join(hdr_cells))
	out_lines.append("-+-".join(sep_cells))
	for row in rows:
		if not (row is Array):
			continue
		var row_cells := PackedStringArray()
		for i in col_count:
			var val: String = str(row[i]) if i < row.size() else ""
			row_cells.append(val.rpad(widths[i], " "))
		out_lines.append(" | ".join(row_cells))
	return "\n".join(out_lines)


static func try_help(raw_command: String) -> Dictionary:
	var cleaned: String = raw_command.replace("\t", " ").strip_edges()
	if cleaned.is_empty():
		return _res(false, true, "")
	var tokens: PackedStringArray = cleaned.split(" ", false)
	var cmd: String = tokens[0].to_lower()

	if cmd in ["help", "?"] and tokens.size() >= 2 and tokens[1].to_lower() in ["ip", "no", "show", "route"]:
		return try_help(" ".join(tokens.slice(1)) + " ?")
	if cmd == "help":
		if tokens.size() == 2 and tokens[1].to_lower() in ["rwn", "mod"]:
			return _res(true, true, get_full_help())
		return _res(false, true, "")

	# Check if any token is a help flag for recognized RWN domains.
	var has_help: bool = false
	for i in range(1, tokens.size()):
		if is_help_token(tokens[i]):
			has_help = true
			break
	if not has_help:
		return _res(false, true, "")

	if "dhcp" in cleaned.to_lower().split(" ") and cmd in ["ip", "show", "no"]:
		return _res(true, true, _help_dhcp())
	if cmd == "no" and cleaned.to_lower().contains("route"):
		return _res(true, true, _help_ip_route())
	match cmd:
		"rwn":
			return _res(true, true, get_full_help())
		"ip":
			if tokens.size() >= 3 and not is_help_token(tokens[1]):
				var sub: String = tokens[1].to_lower()
				if sub in ["addr", "add", "address"]:
					return _res(true, true, _help_ip_addr())
				if sub in ["gateway", "gw"]:
					return _res(true, true, _help_ip_gateway())
				if sub == "route":
					return _res(true, true, _help_ip_route())
				if sub == "link":
					return _res(true, true, _help_ip_link())
			return _res(true, true, _help_ip())
		"route":
			return _res(true, true, _help_ip_route())
		"vlan":
			if tokens.size() >= 3 and not is_help_token(tokens[1]):
				var vsub: String = tokens[1].to_lower()
				if vsub in ["add", "create"]:
					return _res(true, true, _help_vlan_add())
				if vsub in ["del", "delete"]:
					return _res(true, true, _help_vlan_del())
			return _res(true, true, _help_vlan())
		"port", "switchport":
			return _res(true, true, _help_port())
		"interface", "int", "if":
			return _res(true, true, _help_interface())
		"show":
			return _res(true, true, _help_show())
		"no":
			return _res(true, true, _help_no())
		_:
			return _res(false, true, "")


static func execute(state: DeviceNetState, raw_command: String) -> Dictionary:
	var cleaned: String = raw_command.replace("\t", " ").strip_edges()
	if cleaned.is_empty():
		return _res(false, true, "")

	state.expire_leases()
	var help_res: Dictionary = try_help(cleaned)
	if help_res["handled"]:
		return help_res

	var tokens: PackedStringArray = cleaned.split(" ", false)
	var cmd: String = tokens[0].to_lower()

	match cmd:
		"ip":
			return _handle_ip(state, tokens)
		"interface", "int", "if":
			return _handle_interface(state, tokens)
		"route":
			return _handle_route(state, tokens, 1)
		"vlan":
			return _handle_vlan(state, tokens)
		"port", "switchport":
			return _handle_port(state, tokens)
		"show":
			return _handle_show(state, tokens)
		"no":
			return _handle_no(state, tokens)
		_:
			return _res(false, true, "")


# --- Cisco IOS-Style Negation (no <command>) ---

static func _handle_no(state: DeviceNetState, tokens: PackedStringArray) -> Dictionary:
	if tokens.size() < 2:
		return _res(true, false, "ERR: Incomplete 'no' command. Type 'no help' for usage.")

	var domain: String = tokens[1].to_lower()
	match domain:
		"ip":
			if tokens.size() < 3:
				return _res(true, false, "ERR: Incomplete 'no ip' command. Type 'no help' for usage.")
			var sub: String = tokens[2].to_lower()
			if sub == "dhcp":
				return _dhcp(state, tokens.slice(3), true)
			if sub in ["addr", "add", "address"]:
				if tokens.size() == 5 and tokens[4].to_lower() == "dhcp":
					return _client(state, tokens[3], true)
				if tokens.size() < 4 or tokens.size() > 6:
					return _res(true, false, "ERR: Usage: no ip addr <interface>. Type 'ip addr help' for usage.")
				var target_if: String = tokens[3]
				var del_res: Dictionary = state.clear_interface_ip(target_if)
				if not del_res["ok"]:
					return _res(true, false, del_res["error"])
				return _res(true, true, "OK: Cleared IPv4 address on interface %s" % target_if)

			if sub in ["gateway", "gw"]:
				if tokens.size() > 4:
					return _res(true, false, "ERR: Usage: no ip gateway. Type 'ip gateway help' for usage.")
				state.clear_gateway()
				return _res(true, true, "OK: Default gateway cleared (0.0.0.0)")

			if sub == "route":
				return _remove_route_tokens(state, tokens, 3)

			return _res(true, false, "ERR: Unknown 'no ip %s' command. Type 'no help' for usage." % sub)

		"route":
			return _remove_route_tokens(state, tokens, 2)

		"interface", "int", "if":
			if tokens.size() != 3:
				return _res(true, false, "ERR: Usage: no interface <parent>.<sub_id>. Type 'interface help' for usage.")
			var del_res: Dictionary = state.delete_subinterface(tokens[2])
			if not del_res["ok"]:
				return _res(true, false, del_res["error"])
			return _res(true, true, "OK: Sub-interface %s deleted" % tokens[2])

		"vlan":
			# Supports 'no vlan <id>' and 'no vlan add <id>'
			var vid_idx: int = 3 if (tokens.size() == 4 and tokens[2].to_lower() in ["add", "create"]) else 2
			if tokens.size() != vid_idx + 1:
				return _res(true, false, "ERR: Usage: no vlan <vlan_id>. Type 'vlan del help' for usage.")
			var vid: int = IPv4Utils.parse_uint_range(tokens[vid_idx], DeviceNetState.MIN_VLAN_ID, DeviceNetState.MAX_VLAN_ID)
			if vid < 0:
				return _res(true, false, "ERR: VLAN ID must be an integer between 1 and 4094")
			return _delete_vlan_with_report(state, vid)

		"port", "switchport":
			if tokens.size() == 3:
				var rst: Dictionary = state.reset_switchport(tokens[2])
				if not rst["ok"]:
					return _res(true, false, rst["error"])
				return _res(true, true, "OK: Port %s reset to default (access VLAN 1)" % tokens[2])

			# no port <port_name> trunk allowed [vlan] <vlan_id>
			if tokens.size() >= 6 and tokens[3].to_lower() == "trunk" and tokens[4].to_lower() == "allowed":
				var vid_idx: int = 6 if (tokens.size() == 7 and tokens[5].to_lower() == "vlan") else 5
				if tokens.size() != vid_idx + 1:
					return _res(true, false, "ERR: Usage: no port <port> trunk allowed <vlan_id>. Type 'port help' for usage.")
				var vid: int = IPv4Utils.parse_uint_range(tokens[vid_idx], DeviceNetState.MIN_VLAN_ID, DeviceNetState.MAX_VLAN_ID)
				if vid < 0:
					return _res(true, false, "ERR: VLAN ID must be an integer between 1 and 4094")
				var rm_res: Dictionary = state.remove_port_trunk_allowed_vlan(tokens[2], vid)
				if not rm_res["ok"]:
					return _res(true, false, rm_res["error"])
				return _res(true, true, "OK: Removed VLAN %d from port %s trunk allowed list" % [vid, tokens[2]])

			return _res(true, false, "ERR: Usage: no port <port> [trunk allowed <vlan_id>]. Type 'port help' for usage.")

		_:
			return _res(true, false, "ERR: Unknown 'no %s' command. Type 'no help' for usage." % domain)


static func _delete_vlan_with_report(state: DeviceNetState, vid: int) -> Dictionary:
	var res: Dictionary = state.delete_vlan(vid)
	if not res["ok"]:
		return _res(true, false, res["error"])
	var reset_ports = res.get("reset_ports", [])
	if reset_ports is Array and not reset_ports.is_empty():
		var psa := PackedStringArray()
		for p in reset_ports:
			psa.append(str(p))
		return _res(true, true, "OK: VLAN %d deleted (reset ports to VLAN 1: %s)" % [vid, ",".join(psa)])
	return _res(true, true, "OK: VLAN %d deleted" % vid)


static func _remove_route_tokens(state: DeviceNetState, tokens: PackedStringArray, net_idx: int) -> Dictionary:
	if tokens.size() <= net_idx:
		return _res(true, false, "ERR: Missing route prefix. Type 'ip route help' for usage.")
	var net = tokens[net_idx]
	if not net.contains("/"):
		if tokens.size() <= net_idx + 1:
			return _res(true, false, "ERR: Missing subnet mask")
		net_idx += 1
	var parsed = IPv4Utils.parse_ip_args(net, "" if net.contains("/") else tokens[net_idx])
	if not parsed["valid"]:
		return _res(true, false, parsed["error"])

	var nh_int: int = -1
	var rem_count: int = tokens.size() - (net_idx + 1)
	if rem_count == 1:
		nh_int = IPv4Utils.ip_to_int(tokens[net_idx + 1])
		if nh_int <= 0 or nh_int == IPv4Utils.MASK_32BIT:
			return _res(true, false, "ERR: Invalid next-hop IPv4 address '%s'" % tokens[net_idx + 1])
	elif rem_count == 2 and tokens[net_idx + 1].to_lower() == "via":
		nh_int = IPv4Utils.ip_to_int(tokens[net_idx + 2])
		if nh_int <= 0 or nh_int == IPv4Utils.MASK_32BIT:
			return _res(true, false, "ERR: Invalid next-hop IPv4 address '%s'" % tokens[net_idx + 2])
	elif rem_count != 0:
		return _res(true, false, "ERR: Usage: no ip route <network/prefix> [via <next_hop>]. Type 'ip route help' for usage.")

	var removed: bool = state.remove_static_route(parsed["network_int"], parsed["prefix"], nh_int)
	if not removed:
		return _res(true, false, "ERR: Matching static route not found")
	return _res(true, true, "OK: Static route %s/%d removed" % [
		IPv4Utils.int_to_ip(parsed["network_int"]),
		parsed["prefix"],
	])


# --- IP, Interfaces, Sub-Interfaces & Routing ---

static func _handle_ip(state: DeviceNetState, tokens: PackedStringArray) -> Dictionary:
	if tokens.size() < 2:
		return _res(true, false, "ERR: Missing 'ip' subcommand. Type 'ip help' for usage.")

	var sub: String = tokens[1].to_lower()
	match sub:
		"dhcp":
			return _dhcp(state, tokens.slice(2), false)
		"addr", "add", "address":
			if tokens.size() == 4 and tokens[3].to_lower() == "dhcp":
				return _client(state, tokens[2], false)
			# ip addr del <if_name> | ip addr <if_name> <ip/prefix> | <ip> <netmask>
			if tokens.size() >= 3 and tokens[2].to_lower() in ["del", "delete", "clear"]:
				if tokens.size() != 4:
					return _res(true, false, "ERR: Usage: ip addr del <interface>. Type 'ip addr help' for usage.")
				var target_if: String = tokens[3]
				var del_res: Dictionary = state.clear_interface_ip(target_if)
				if not del_res["ok"]:
					return _res(true, false, del_res["error"])
				return _res(true, true, "OK: Cleared IPv4 address on interface %s" % target_if)
			if tokens.size() < 4 or tokens.size() > 5:
				return _res(true, false, "ERR: Incomplete 'ip addr' arguments. Type 'ip addr help' for usage.")
			var if_name: String = tokens[2]
			var arg1: String = tokens[3]
			var arg2: String = tokens[4] if tokens.size() == 5 else ""
			return _apply_interface_ip(state, if_name, arg1, arg2)

		"gateway", "gw":
			if tokens.size() == 3 and tokens[2].to_lower() in ["del", "delete", "clear"]:
				state.clear_gateway()
				return _res(true, true, "OK: Default gateway cleared (0.0.0.0)")
			if tokens.size() != 3:
				return _res(true, false, "ERR: Missing gateway IP. Type 'ip gateway help' for usage.")
			return _apply_gateway(state, tokens[2])

		"route":
			return _handle_route(state, tokens, 2)

		"link":
			if tokens.size() != 4:
				return _res(true, false, "ERR: Usage: ip link <interface> <up|down>. Type 'ip help' for usage.")
			return _apply_interface_status(state, tokens[2], tokens[3].to_lower())

		_:
			return _res(false, true, "")


static func _handle_interface(state: DeviceNetState, tokens: PackedStringArray) -> Dictionary:
	if tokens.size() >= 2 and tokens[1].to_lower() in ["del", "delete"]:
		if tokens.size() != 3:
			return _res(true, false, "ERR: Usage: interface del <parent>.<sub_id>. Type 'interface help' for usage.")
		var del_res: Dictionary = state.delete_subinterface(tokens[2])
		if not del_res["ok"]:
			return _res(true, false, del_res["error"])
		return _res(true, true, "OK: Sub-interface %s deleted" % tokens[2])

	if tokens.size() < 3:
		return _res(true, false, "ERR: Incomplete 'interface' command. Type 'interface help' for usage.")

	var if_name: String = tokens[1]
	var action: String = tokens[2].to_lower()

	match action:
		"up", "down":
			if tokens.size() != 3:
				return _res(true, false, "ERR: Usage: interface <name> <up|down>. Type 'interface help' for usage.")
			return _apply_interface_status(state, if_name, action)

		"ip":
			if tokens.size() < 4 or tokens.size() > 5:
				return _res(true, false, "ERR: Usage: interface <name> ip <ip/prefix | ip netmask>. Type 'interface help' for usage.")
			var arg2: String = tokens[4] if tokens.size() == 5 else ""
			return _apply_interface_ip(state, if_name, tokens[3], arg2)

		"vlan", "dot1q", "encapsulation":
			var vlan_idx: int = 3
			if action == "encapsulation":
				if tokens.size() < 5 or tokens[3].to_lower() != "dot1q":
					return _res(true, false, "ERR: Usage: interface <parent>.<id> encapsulation dot1q <vlan_id>. Type 'interface help' for usage.")
				vlan_idx = 4
			if tokens.size() <= vlan_idx:
				return _res(true, false, "ERR: Missing VLAN ID. Type 'interface help' for usage.")
			return _apply_subinterface_vlan(state, if_name, tokens[vlan_idx])

		_:
			return _res(true, false, "ERR: Unknown interface action '%s'. Type 'interface help' for usage." % action)


static func _apply_interface_ip(state: DeviceNetState, if_name: String, arg1: String, arg2: String) -> Dictionary:
	# If dotted sub-interface name is given, auto-create it and roll back if IP validation fails.
	var created_subif: bool = false
	var created_parent: String = ""
	if if_name.contains(".") and not state.interfaces.has(if_name):
		var parts: PackedStringArray = if_name.split(".")
		if parts.size() != 2 or parts[0].is_empty():
			return _res(true, false, "ERR: Invalid sub-interface name '%s'" % if_name)
		var sub_id: int = IPv4Utils.parse_uint_range(parts[1], 0, 65535)
		if sub_id < 0:
			return _res(true, false, "ERR: Invalid sub-interface ID in '%s'" % if_name)
		var parent_existed: bool = state.interfaces.has(parts[0])
		var created: Dictionary = state.create_subinterface(parts[0], sub_id)
		if not created["ok"]:
			return _res(true, false, created["error"])
		created_subif = true
		if not parent_existed:
			created_parent = parts[0]

	var res: Dictionary = state.set_interface_ip(if_name, arg1, arg2)
	if not res["ok"]:
		if created_subif:
			state.interfaces.erase(if_name)
			if not created_parent.is_empty():
				state.interfaces.erase(created_parent)
		return _res(true, false, res["error"])
	var cfg: Dictionary = state.interfaces[if_name]
	return _res(true, true, "OK: Interface %s set to %s/%d (mask %s)" % [
		if_name,
		IPv4Utils.int_to_ip(cfg["ip_int"]),
		cfg["prefix"],
		IPv4Utils.int_to_ip(cfg["mask_int"]),
	])


static func _apply_subinterface_vlan(state: DeviceNetState, if_name: String, vlan_str: String) -> Dictionary:
	var parts: PackedStringArray = if_name.split(".")
	if parts.size() != 2 or parts[0].is_empty():
		return _res(true, false, "ERR: Sub-interface must use <parent>.<sub_id> format (e.g. port0.10)")
	var sub_id: int = IPv4Utils.parse_uint_range(parts[1], 0, 65535)
	if sub_id < 0:
		return _res(true, false, "ERR: Invalid sub-interface ID '%s'" % parts[1])
	var vlan_id: int = IPv4Utils.parse_uint_range(vlan_str, DeviceNetState.MIN_VLAN_ID, DeviceNetState.MAX_VLAN_ID)
	if vlan_id < 0:
		return _res(true, false, "ERR: VLAN ID must be an integer between 1 and 4094")

	var res: Dictionary = state.create_subinterface(parts[0], sub_id, vlan_id)
	if not res["ok"]:
		return _res(true, false, res["error"])
	return _res(true, true, "OK: Sub-interface %s bound to 802.1Q VLAN %d" % [if_name, vlan_id])


static func _apply_interface_status(state: DeviceNetState, if_name: String, status_str: String) -> Dictionary:
	if status_str != "up" and status_str != "down":
		return _res(true, false, "ERR: Interface status must be 'up' or 'down'")
	var is_up: bool = (status_str == "up")
	state.set_interface_up(if_name, is_up)
	return _res(true, true, "OK: Interface %s is now %s" % [if_name, status_str.to_upper()])


static func _apply_gateway(state: DeviceNetState, ip_str: String) -> Dictionary:
	var gw_int: int = IPv4Utils.ip_to_int(ip_str)
	if gw_int < 0:
		return _res(true, false, "ERR: Invalid gateway IPv4 address '%s'" % ip_str)

	# If at least one interface has an IP configured, gateway must share a subnet with one of them.
	var has_configured_if: bool = false
	var in_any_subnet: bool = false
	for if_name in state.interfaces.keys():
		var cfg: Dictionary = state.interfaces[if_name]
		if int(cfg.get("ip_int", 0)) == 0:
			continue
		has_configured_if = true
		if IPv4Utils.is_ip_in_subnet(gw_int, int(cfg["network_int"]), int(cfg["prefix"])):
			in_any_subnet = true
			break

	if has_configured_if and not in_any_subnet:
		return _res(true, false, "ERR: Gateway %s is not in any configured interface subnet" % ip_str)

	var res: Dictionary = state.set_gateway(ip_str)
	if not res["ok"]:
		return _res(true, false, res["error"])
	return _res(true, true, "OK: Default gateway set to %s" % ip_str)


static func _handle_route(state: DeviceNetState, tokens: PackedStringArray, start_idx: int) -> Dictionary:
	if tokens.size() <= start_idx:
		return _res(true, false, "ERR: Missing route action. Type 'ip route help' for usage.")

	var action: String = tokens[start_idx].to_lower()
	match action:
		"add":
			# route add <net/prefix> [via] <next_hop> [out_if] [metric]
			if tokens.size() < start_idx + 3:
				return _res(true, false, "ERR: Incomplete 'ip route add' arguments. Type 'ip route help' for usage.")
			var net = tokens[start_idx + 1]
			if not net.contains("/"):
				start_idx += 1
				if tokens.size() < start_idx + 3:
					return _res(true, false, "ERR: Missing next hop")
			var parsed = IPv4Utils.parse_ip_args(net, "" if net.contains("/") else tokens[start_idx + 1])
			if not parsed["valid"]:
				return _res(true, false, parsed["error"])

			var nh_pos: int = start_idx + 2
			if tokens[nh_pos].to_lower() == "via":
				nh_pos += 1
				if tokens.size() <= nh_pos:
					return _res(true, false, "ERR: Missing next-hop IP after 'via'. Type 'ip route help' for usage.")

			if tokens.size() > nh_pos + 3:
				return _res(true, false, "ERR: Too many arguments for 'ip route add'. Type 'ip route help' for usage.")

			var nh_int: int = IPv4Utils.ip_to_int(tokens[nh_pos])
			if nh_int <= 0 or nh_int == IPv4Utils.MASK_32BIT:
				return _res(true, false, "ERR: Invalid next-hop IPv4 address '%s'" % tokens[nh_pos])

			var out_if: String = ""
			var metric: int = 1
			var extra_count: int = tokens.size() - (nh_pos + 1)
			if extra_count == 1:
				var maybe_metric: int = IPv4Utils.parse_uint_range(tokens[nh_pos + 1], 1, 65535)
				if maybe_metric >= 1:
					metric = maybe_metric
				elif tokens[-1].to_lower() == "metric" or tokens[-1].is_valid_int():
					return _res(true, false, "ERR: Expected metric 1-65535")
				else:
					out_if = tokens[nh_pos + 1]
			elif extra_count == 2:
				if tokens[nh_pos + 1].to_lower() != "metric":
					out_if = tokens[nh_pos + 1]
				metric = IPv4Utils.parse_uint_range(tokens[nh_pos + 2], 1, 65535)
				if metric < 1:
					return _res(true, false, "ERR: Route metric must be an integer >= 1")

			var res: Dictionary = state.add_static_route(parsed["network_int"], parsed["prefix"], nh_int, out_if, metric)
			if not res["ok"]:
				return _res(true, false, res["error"])
			return _res(true, true, "OK: Static route %s/%d via %s added" % [
				IPv4Utils.int_to_ip(parsed["network_int"]),
				parsed["prefix"],
				IPv4Utils.int_to_ip(nh_int),
			])

		"del", "delete":
			return _remove_route_tokens(state, tokens, start_idx + 1)

		_:
			return _res(true, false, "ERR: Unknown route action '%s'. Type 'ip route help' for usage." % action)


# --- VLAN & Switchport (Manageable Switch) ---

static func _handle_vlan(state: DeviceNetState, tokens: PackedStringArray) -> Dictionary:
	if tokens.size() < 2:
		return _res(true, false, "ERR: Missing 'vlan' subcommand. Type 'vlan help' for usage.")

	var action: String = tokens[1].to_lower()
	if action not in ["add", "create", "del", "delete"]:
		return _res(true, false, "ERR: Unknown vlan subcommand '%s'. Type 'vlan help' for usage." % action)

	if tokens.size() < 3:
		var topic: String = "vlan del help" if action in ["del", "delete"] else "vlan add help"
		return _res(true, false, "ERR: Missing VLAN ID. Type '%s' for usage." % topic)

	var vid: int = IPv4Utils.parse_uint_range(tokens[2], DeviceNetState.MIN_VLAN_ID, DeviceNetState.MAX_VLAN_ID)
	if vid < 0:
		return _res(true, false, "ERR: VLAN ID must be an integer between 1 and 4094")

	if action in ["add", "create"]:
		var label: String = ""
		if tokens.size() == 4:
			if tokens[3].to_lower() == "name":
				return _res(true, false, "ERR: Missing label after 'name'. Type 'vlan add help' for usage.")
			label = tokens[3]
		elif tokens.size() == 5 and tokens[3].to_lower() == "name":
			label = tokens[4]
		elif tokens.size() > 4:
			return _res(true, false, "ERR: Too many arguments. Type 'vlan add help' for usage.")
		var res: Dictionary = state.create_vlan(vid, label)
		if not res["ok"]:
			return _res(true, false, res["error"])
		return _res(true, true, "OK: VLAN %d (%s) active" % [vid, state.vlan_db[vid]])

	return _delete_vlan_with_report(state, vid)


static func _handle_port(state: DeviceNetState, tokens: PackedStringArray) -> Dictionary:
	if tokens.size() < 4:
		return _res(true, false, "ERR: Incomplete 'port' command. Type 'port help' for usage.")

	var port_id: String = tokens[1]
	var prop: String = tokens[2].to_lower()

	match prop:
		"mode":
			if tokens.size() != 4:
				return _res(true, false, "ERR: Usage: port <id> mode <access|trunk>. Type 'port help' for usage.")
			var mode: String = tokens[3].to_lower()
			var res: Dictionary = state.set_port_mode(port_id, mode)
			if not res["ok"]:
				return _res(true, false, res["error"])
			return _res(true, true, "OK: Port %s mode set to %s" % [port_id, mode])

		"access":
			var vid_idx: int = 4 if (tokens.size() == 5 and tokens[3].to_lower() == "vlan") else 3
			if tokens.size() != vid_idx + 1:
				return _res(true, false, "ERR: Usage: port <id> access vlan <vlan_id>. Type 'port help' for usage.")
			var vid: int = IPv4Utils.parse_uint_range(tokens[vid_idx], DeviceNetState.MIN_VLAN_ID, DeviceNetState.MAX_VLAN_ID)
			if vid < 0:
				return _res(true, false, "ERR: VLAN ID must be an integer between 1 and 4094")
			if not state.has_vlan(vid):
				return _res(true, false, "ERR: VLAN %d is not registered in VLAN database" % vid)
			var res: Dictionary = state.set_port_access_vlan(port_id, vid)
			if not res["ok"]:
				return _res(true, false, res["error"])
			return _res(true, true, "OK: Port %s access VLAN set to %d" % [port_id, vid])

		"trunk":
			if tokens.size() < 5:
				return _res(true, false, "ERR: Incomplete trunk option. Type 'port help' for usage.")
			var sub: String = tokens[3].to_lower()
			var val_idx: int = 5 if (tokens.size() == 6 and tokens[4].to_lower() == "vlan") else 4
			if tokens.size() != val_idx + 1:
				return _res(true, false, "ERR: Incomplete trunk arguments. Type 'port help' for usage.")

			if sub == "native":
				var vid: int = IPv4Utils.parse_uint_range(tokens[val_idx], DeviceNetState.MIN_VLAN_ID, DeviceNetState.MAX_VLAN_ID)
				if vid < 0:
					return _res(true, false, "ERR: VLAN ID must be an integer between 1 and 4094")
				if not state.has_vlan(vid):
					return _res(true, false, "ERR: Native VLAN %d is not registered in VLAN database" % vid)
				var res: Dictionary = state.set_port_native_vlan(port_id, vid)
				if not res["ok"]:
					return _res(true, false, res["error"])
				return _res(true, true, "OK: Port %s trunk native VLAN set to %d" % [port_id, vid])

			if sub == "allowed":
				var arg: String = tokens[val_idx].to_lower()
				if arg == "all":
					state.set_port_trunk_allowed(port_id, [], true)
					return _res(true, true, "OK: Port %s trunk allowed VLANs set to all" % port_id)

				var raw_items: PackedStringArray = arg.split(",", true)
				var vlan_ids: Array = []
				for item in raw_items:
					var vid: int = IPv4Utils.parse_uint_range(item, DeviceNetState.MIN_VLAN_ID, DeviceNetState.MAX_VLAN_ID)
					if vid < 0:
						return _res(true, false, "ERR: Invalid VLAN ID '%s' in allowed list" % item)
					if not state.has_vlan(vid):
						return _res(true, false, "ERR: VLAN %d is not registered in VLAN database" % vid)
					vlan_ids.append(vid)
				var res: Dictionary = state.set_port_trunk_allowed(port_id, vlan_ids, false)
				if not res["ok"]:
					return _res(true, false, res["error"])
				return _res(true, true, "OK: Port %s trunk allowed VLANs set to %s" % [port_id, arg])

			return _res(true, false, "ERR: Unknown trunk option '%s'. Type 'port help' for usage." % sub)

		_:
			return _res(true, false, "ERR: Unknown port option '%s'. Type 'port help' for usage." % prop)


# --- Inspection (show & aligned tables) ---

static func _handle_show(state: DeviceNetState, tokens: PackedStringArray) -> Dictionary:
	if tokens.size() < 2:
		return _res(true, false, "ERR: Missing 'show' target. Type 'show help' for usage.")

	var target: String = tokens[1].to_lower()
	var shown: String = tokens[1]
	if target == "ip" and tokens.size() >= 3:
		target = tokens[2].to_lower()
		shown = "%s %s" % [tokens[1], tokens[2]]

	if target == "dhcp" and tokens.size() == 4:
		return _show_dhcp(state, tokens[3].to_lower())
	match target:
		"interfaces", "interface", "int", "if", "ip", "add", "addr", "address":
			return _res(true, true, _format_interfaces(state))
		"route", "routes":
			return _res(true, true, _format_routes(state))
		"vlan", "vlans":
			return _res(true, true, _format_vlans(state))
		"ports", "port", "switchport", "switchports":
			return _res(true, true, _format_switchports(state))
		_:
			return _res(true, false, "ERR: Unknown show command '%s'. Type 'show help' for usage." % shown)


static func _format_interfaces(state: DeviceNetState) -> String:
	var headers: Array = ["INTERFACE", "STATUS", "IP/CIDR", "MASK", "NETWORK", "BROADCAST", "VLAN"]
	var rows: Array = []
	var names: Array = state.interfaces.keys()
	names.sort()
	for if_name in names:
		var k: String = str(if_name)
		var cfg: Dictionary = state.interfaces[k]
		var st: String = "UP"
		if not cfg.get("up", true):
			st = "DOWN"
		elif not state.is_interface_effectively_up(k):
			st = "DOWN (parent)"
		var ip_col: String = "-"
		var mask_col: String = "-"
		var net_col: String = "-"
		var bcast_col: String = "-"
		if int(cfg.get("ip_int", 0)) != 0:
			ip_col = "%s/%d" % [IPv4Utils.int_to_ip(cfg["ip_int"]), int(cfg["prefix"])]
			mask_col = IPv4Utils.int_to_ip(cfg["mask_int"])
			net_col = IPv4Utils.int_to_ip(cfg["network_int"])
			bcast_col = IPv4Utils.int_to_ip(cfg["broadcast_int"])
		var vlan_col: String = "dot1q %d" % int(cfg["vlan_id"]) if int(cfg.get("vlan_id", 0)) > 0 else "-"
		rows.append([k, st, ip_col, mask_col, net_col, bcast_col, vlan_col])

	var out: String = format_table(headers, rows)
	for port in names:
		if state.interfaces[port].dhcp_enabled:
			out += "\nDHCP %s: %s" % [port, DHCP.status(state, port)]
	if rows.is_empty():
		out += "\n(no interfaces configured)"
	if state.gateway_int != 0:
		out += "\nDefault Gateway: %s" % IPv4Utils.int_to_ip(state.gateway_int)
	return out


static func _format_routes(state: DeviceNetState) -> String:
	var headers: Array = ["TYPE", "NETWORK/PREFIX", "NEXT-HOP", "INTERFACE", "METRIC"]
	var rows: Array = []
	for r in state.routing_table:
		var kind: String = "C" if r.get("type", "") == "connected" else "S"
		var net_str: String = "%s/%d" % [IPv4Utils.int_to_ip(r["network_int"]), int(r["prefix"])]
		var nh_str: String = "direct" if int(r["next_hop_int"]) == 0 else IPv4Utils.int_to_ip(r["next_hop_int"])
		var out_if: String = str(r.get("out_interface", ""))
		if kind == "S" and r.prefix == 0:
			kind = "S*"
		if out_if.is_empty():
			out_if = Routes.connected(state, r.next_hop_int)
		rows.append([kind, net_str, nh_str, out_if if not out_if.is_empty() else "-", str(int(r["metric"]))])
	var out: String = format_table(headers, rows)
	if rows.is_empty():
		out += "\n(routing table empty)"
	return out


static func _format_vlans(state: DeviceNetState) -> String:
	var headers: Array = ["VLAN ID", "NAME"]
	var rows: Array = []
	var vids: Array = state.vlan_db.keys()
	vids.sort()
	for vid in vids:
		rows.append([str(int(vid)), str(state.vlan_db[vid])])
	return format_table(headers, rows) + "\n\n" + _format_switchports(state)


static func _format_switchports(state: DeviceNetState) -> String:
	var headers: Array = ["PORT", "STATUS", "MODE", "ACCESS/NATIVE", "ALLOWED VLANS"]
	var rows: Array = []
	var ports: Array = state.switchports.keys()
	ports.sort()
	for port_id in ports:
		var k: String = str(port_id)
		var p: Dictionary = state.switchports[k]
		var st: String = "UP" if p.get("up", true) else "DOWN"
		var mode: String = str(p.get("mode", "access"))
		if mode == "access":
			rows.append([k, st, "access", "vlan %d" % int(p.get("access_vlan", 1)), "-"])
		else:
			var allowed_str: String = "all"
			if not p.get("allow_all_vlans", false):
				var vids: Array = p.get("allowed_vlans", {}).keys()
				vids.sort()
				var str_vids := PackedStringArray()
				for v in vids:
					str_vids.append(str(int(v)))
				allowed_str = ",".join(str_vids) if not str_vids.is_empty() else "none"
			rows.append([k, st, "trunk", "native %d" % int(p.get("native_vlan", 1)), allowed_str])
	var out: String = format_table(headers, rows)
	if rows.is_empty():
		out += "\n(no switchports configured; default access VLAN 1)"
	return out


# --- Multi-Level Help Texts ---

static func get_full_help() -> String:
	return "\n".join([
		"RealWorldNetworking (RWN) Command Reference:",
		"  Device Target (netsh):",
		"    rwn list                             List all devices, HWADDR, IPv4 & ports",
		"    rwn use <hwaddr|ip|clear>            Select active device to configure",
		"    rwn status                           Show currently selected RWN device",
		"  IPv4 & Routing (aliases: 'ip add' = 'ip addr', 'int' = 'interface'):",
		"    ip addr <if> <ip/prefix | ip mask>   Assign IPv4 CIDR/VLSM or netmask",
		"    ip gateway <ip>                      Set host default gateway",
		"    ip route add <net/pfx | net mask> [via] <nh> [metric <n>]",
		"  ip dhcp ? | ip addr <if> dhcp",
		"    ip link <if> <up|down>               Bring interface UP or DOWN",
		"    interface <parent>.<id> vlan <vid>   Create 802.1Q sub-interface",
		"  IEEE 802.1Q VLAN & Switchport:",
		"    vlan add <id> [name <label>]         Create/rename VLAN (1-4094)",
		"    vlan del <id>                        Delete VLAN (VLAN 1 protected)",
		"    port <id> mode <access|trunk>        Set switchport mode",
		"    port <id> access vlan <id>           Set access port VLAN",
		"    port <id> trunk native <id>          Set trunk native (untagged) VLAN",
		"    port <id> trunk allowed <all|v1,v2>  Set trunk allowed VLAN list",
		"  Negation & Inspection:",
		"    no <ip addr|ip gateway|ip route|interface|vlan|port> ...",
		"    show <interfaces|route|vlan|ports>   Display aligned status tables",
		"  Tip: Type '<cmd> help' or '<cmd> ?' on any command (e.g. 'ip addr help', 'no help').",
	])


static func _help_ip() -> String:
	return "\n".join([
		"Usage: ip <subcommand> ... (aliases: 'ip add' = 'ip addr', 'ip gw' = 'ip gateway')",
		"  ip addr <if> <ip/prefix | ip mask>     Assign IPv4 address (VLSM validated)",
		"  no ip addr <if>                        Remove IPv4 address from interface",
		"  ip gateway <ip> | no ip gateway        Set or clear default gateway",
		"  ip route add <net/pfx | net mask> [via] <nh> [metric <n>]",
		"  ip dhcp ? | ip addr <if> dhcp",
		"  no ip route <net/pfx> [via <nh>]       Delete static route",
		"  ip link <if> <up|down>                 Enable or disable interface",
		"Example: ip addr port0 192.168.10.2/24",
	])


static func _help_ip_addr() -> String:
	return "\n".join([
		"Usage:",
		"  ip addr <interface> <ip>/<prefix>      Assign IPv4 in CIDR notation (/0-/32)",
		"  ip addr <interface> <ip> <netmask>     Assign IPv4 with dotted-decimal mask",
		"  ip addr <if> dhcp | ip dhcp renew <if> | ip dhcp release <if>",
		"  no ip addr <interface>                 Clear IPv4 & remove connected route",
		"Aliases: 'ip add', 'ip address', 'ip addr del <interface>'",
		"Examples:",
		"  ip addr port0 192.168.10.2/26",
		"  ip add port0.10 192.168.10.1 255.255.255.0",
		"  no ip addr port0",
	])


static func _help_ip_gateway() -> String:
	return "\n".join([
		"Usage:",
		"  ip gateway <ipv4>                      Set default gateway (must match local subnet)",
		"  no ip gateway                          Clear default gateway (0.0.0.0)",
		"Examples:",
		"  ip gateway 192.168.10.1",
		"  no ip gateway",
	])


static func _help_ip_route() -> String:
	return "\n".join([
		"Usage:",
		"  ip route add <net/prefix | net mask> [via] <next_hop> [metric <n>] (1-65535)",
		"  ip route del <net/prefix | net mask> [[via] <next_hop>]",
		"  no ip route <net/prefix | net mask> [via <next_hop>]",
		"Examples:",
		"  ip route add 0.0.0.0/0 via 203.0.113.2 port1",
		"  ip route add 10.10.0.0/16 192.168.20.254 port0.20 10",
		"  no ip route 10.10.0.0/16 via 192.168.20.254",
	])


static func _help_ip_link() -> String:
	return "\n".join([
		"Usage: ip link <interface> <up|down>",
		"Example: ip link port0 down",
	])


static func _help_vlan() -> String:
	return "\n".join([
		"Usage:",
		"  vlan add <1-4094> [name <label>]       Create or rename VLAN in switch DB",
		"  vlan del <2-4094>                      Delete VLAN (resets affected ports to VLAN 1)",
		"  no vlan <2-4094>                       Cisco-style alias to delete VLAN",
		"Examples:",
		"  vlan add 10 Staff",
		"  vlan add 20 name Guest",
		"  no vlan 20",
	])


static func _help_vlan_add() -> String:
	return "\n".join([
		"Usage: vlan add <1-4094> [label | name <label>]",
		"Examples:",
		"  vlan add 10 Staff",
		"  vlan add 100 name Management",
	])


static func _help_vlan_del() -> String:
	return "\n".join([
		"Usage: vlan del <2-4094>  (or: no vlan <2-4094>)",
		"Note: Default VLAN 1 cannot be deleted. Ports using a deleted VLAN reset to VLAN 1.",
		"Example: no vlan 10",
	])


static func _help_port() -> String:
	return "\n".join([
		"Usage (alias: 'switchport'):",
		"  port <port> mode <access|trunk>        Set Layer 2 switchport mode",
		"  port <port> access vlan <1-4094>       Assign VLAN to access port",
		"  port <port> trunk native <1-4094>      Set untagged native VLAN on trunk",
		"  port <port> trunk allowed <all|v1,v2>  Restrict VLANs carried on trunk",
		"  no port <port>                         Reset port to default (access VLAN 1)",
		"  no port <port> trunk allowed <vid>     Remove a single VLAN from trunk allowed list",
		"Examples:",
		"  port port0 mode access",
		"  port port0 access vlan 10",
		"  port port2 mode trunk",
		"  port port2 trunk allowed 1,10,20",
		"  no port port2 trunk allowed 20",
	])


static func _help_interface() -> String:
	return "\n".join([
		"Usage (aliases: 'int', 'if'):",
		"  interface <parent>.<sub_id> vlan <1-4094>      Create Router-on-a-Stick 802.1Q sub-if",
		"  interface <name> ip <ip/prefix | ip mask>      Assign IPv4 to physical or sub-interface",
		"  interface <name> <up|down>                     Toggle interface administrative state",
		"  no interface <parent>.<sub_id>                 Delete sub-interface, IP & connected route",
		"Examples:",
		"  int port0.10 vlan 10",
		"  int port0.10 ip 192.168.10.1/24",
		"  no interface port0.10",
	])


static func _help_show() -> String:
	return "\n".join([
		"Usage:",
		"  show ip dhcp pool | show ip dhcp binding",
		"  show interfaces  IPv4, mask, subnet, status & dot1q",
		"    aliases: show int | interface | ip add | ip addr | ip address | ip int | ip interface",
		"  show route       LPM routing table (Connected & Static)",
		"    aliases: show routes | ip route | ip routes",
		"  show vlan        VLAN database & switchport status",
		"    aliases: show vlans",
		"  show port        Switchport mode, native & allowed VLANs",
		"    aliases: show ports | switchport",
	])


static func _help_no() -> String:
	return "\n".join([
		"Usage:",
		"  no ip addr <if> dhcp | no ip dhcp pool <name> [option]",
		"  no ip dhcp excluded-address <first> [last]",
		"  no ip addr <interface>                 Clear IPv4 & remove connected route (alias: no ip add)",
		"  no ip gateway                          Clear host default gateway (0.0.0.0)",
		"  no ip route <net/prefix | net mask> [via <nh>]    Delete static route",
		"  no interface <parent>.<sub_id>         Delete 802.1Q sub-interface (alias: no int)",
		"  no vlan <2-4094>                       Delete VLAN & reset its access ports to VLAN 1",
		"  no port <port>                         Reset switchport to default (access VLAN 1)",
		"  no port <port> trunk allowed <vid>     Remove one VLAN from trunk allowed list",
	])


static func _help_dhcp() -> String:
	return "\n".join([
		"[no] ip dhcp excluded-address <first> [last]",
		"[no] ip dhcp pool <name> network <net/prefix | net mask>",
		"[no] ip dhcp pool <name> default-router <ip> | dns-server <ip> ...",
		"[no] ip dhcp pool <name> domain-name <domain> | lease <seconds>",
		"no ip dhcp pool <name> [option]",
		"[no] ip addr <if> dhcp | [no] ip dhcp renew <if> | [no] ip dhcp release <if>",
		"no renew releases the lease, no release restarts discovery.",
		"show ip dhcp pool | show ip dhcp binding"])


static func _client(state, port, release):
	var action = DHCP.start(state, port, release)
	if action.has("error"):
		return _res(true, false, "ERR: " + action.error)
	var note = "RELEASE" if release else "DISCOVER queued, awaiting OFFER. Check show interfaces for REQUEST / ACK"
	var res = _res(true, true, "DHCP %s: %s" % [port, note])
	res.dhcp = action
	return res


static func _dhcp(state, args, remove):
	var invalid = _res(true, false, "ERR: Invalid DHCP arguments. Type 'ip dhcp ?'")
	if args.size() < 2:
		return invalid
	var op = args[0].to_lower()
	var label = args[1]
	if op in ["renew", "release"] and args.size() == 2:
		return _client(state, label, (op == "release") != remove)
	if op == "excluded-address" and args.size() <= 3:
		var first = IPv4Utils.ip_to_int(label)
		var last = IPv4Utils.ip_to_int(args[-1])
		if first < 0 or last < first:
			return invalid
		var pair = [first, last]
		if remove:
			state.dhcp_excluded_ranges.erase(pair)
		elif not state.dhcp_excluded_ranges.has(pair):
			state.dhcp_excluded_ranges.append(pair)
		return _res(true, true, "OK: DHCP exclusions updated")
	if op != "pool":
		return invalid
	var pool = state.dhcp_pools.get(label, {}).duplicate(true)
	if remove and args.size() == 2:
		state.dhcp_pools.erase(label)
		for table in [state.dhcp_bindings, state.dhcp_offers]:
			for hw in table.keys():
				if table[hw].pool == label:
					table.erase(hw)
		return _res(true, true, "OK: DHCP pool removed")
	if args.size() < 3:
		return invalid
	var key = {"network":"network", "default-router":"gateway", "dns-server":"dns",
		"domain-name":"domain", "lease":"lease"}.get(args[2].to_lower(), "")
	if key == "":
		return invalid
	if remove:
		if args.size() > 3:
			var expected = pool.get(key)
			if key == "dns":
				expected = " ".join(pool.get(key, []))
			elif key == "network" and pool.has(key):
				var spec = IPv4Utils.parse_ip_args(args[3], args[4] if args.size() == 5 else "")
				if args.size() > 5 or not spec.valid or spec.ip_int != pool.network.network_int or spec.prefix != pool.network.prefix:
					return invalid
			elif key == "gateway" and pool.has(key):
				expected = IPv4Utils.int_to_ip(pool.gateway)
			elif key == "lease" and pool.has(key):
				expected = int(pool.lease)
			if key != "network" and str(expected) != " ".join(args.slice(3)):
				return invalid
		if not pool.erase(key):
			return invalid
	elif args.size() < 4 or (args.size() > 4 and key != "dns" and key != "network"):
		return invalid
	elif key == "network":
		if args.size() > 5:
			return invalid
		var net = IPv4Utils.parse_ip_args(args[3], args[4] if args.size() == 5 else "")
		if not net.valid or net.prefix > 30 or net.ip_int != net.network_int:
			return invalid
		pool.network = net
	elif key == "dns":
		pool.dns = []
		for ip in args.slice(3):
			var addr = IPv4Utils.ip_to_int(ip)
			if addr <= 0 or addr == IPv4Utils.MASK_32BIT:
				return invalid
			pool.dns.append(ip)
	elif key == "gateway":
		pool.gateway = IPv4Utils.ip_to_int(args[3])
		if pool.gateway <= 0 or pool.gateway == IPv4Utils.MASK_32BIT:
			return invalid
	elif key == "lease":
		pool.lease = IPv4Utils.parse_uint_range(args[3], 1, 2147483647)
		if pool.lease < 1:
			return invalid
	else:
		var label_pattern = RegEx.create_from_string("^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?$")
		if args[3].length() > 253:
			return invalid
		for part in args[3].split("."):
			if not label_pattern.search(part):
				return invalid
		pool.domain = args[3]
	if pool.has("gateway") and pool.has("network"):
		if pool.gateway <= pool.network.network_int or pool.gateway >= pool.network.broadcast_int:
			return _res(true, false, "ERR: Gateway outside pool host range")
	state.dhcp_pools[label] = pool
	return _res(true, true, "OK: DHCP pool %s updated" % label)


static func _show_dhcp(state, target):
	var rows = []
	if target == "pool":
		for label in state.dhcp_pools:
			var pool = state.dhcp_pools[label]
			var net = pool.get("network", {})
			var subnet = "-" if net.is_empty() else "%s/%d" % [IPv4Utils.int_to_ip(net.network_int), net.prefix]
			rows.append([label, subnet, IPv4Utils.int_to_ip(pool.gateway) if pool.has("gateway") else "-",
				",".join(pool.get("dns", [])), pool.get("domain", "-"), str(int(pool.get("lease", 86400)))])
		return _res(true, true, format_table(["POOL","NETWORK","GATEWAY","DNS","DOMAIN","LEASE(s)"], rows))
	if target == "binding":
		for hw in state.dhcp_bindings:
			var b = state.dhcp_bindings[hw]
			rows.append([hw, IPv4Utils.int_to_ip(b.ip), b.pool, b.port, Time.get_datetime_string_from_unix_time(b.expires)])
		return _res(true, true, format_table(["HWADDR","IP","POOL","INTERFACE","EXPIRES (UTC)"], rows))
	return _res(true, false, _help_dhcp())
