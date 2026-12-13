extends Node

const LOG_PREFIX := "[RWN]"


class _MockStdout extends RefCounted:
	var lines: Array[String] = []
	func print_line(s: String = "") -> void:
		lines.append(s)
	func print_error(s: String = "") -> void:
		lines.append("ERR_OUT:" + s)


static func _pipes_aligned(table_text: String) -> bool:
	var raw_lines: PackedStringArray = table_text.split("\n")
	if raw_lines.size() < 2:
		return false
	var sep: String = raw_lines[1]
	if not sep.contains("-+-"):
		return false
	var expected_cols: Array[int] = []
	for i in sep.length():
		if sep[i] == "+":
			expected_cols.append(i)
	if expected_cols.is_empty():
		return false
	for li in raw_lines.size():
		if li == 1:
			continue
		var ln: String = raw_lines[li]
		if ln.begins_with("(") or ln.begins_with("Default Gateway:") or ln.is_empty():
			continue
		var actual_cols: Array[int] = []
		for i in ln.length():
			if ln[i] == "|":
				actual_cols.append(i)
		if actual_cols != expected_cols:
			return false
	return true


static func _find_base_pck(exe_dir: String) -> String:
	var override_path := OS.get_environment("RWN_BASE_PCK").replace("\\", "/")
	if not override_path.is_empty() and override_path.get_file().to_lower() != "rwn_boot.pck" and FileAccess.file_exists(override_path):
		return override_path
	for name in ["base_game.pck", "Tower Networking Inc.pck", "tower_networking_inc.pck"]:
		var candidate := exe_dir.path_join(name)
		if FileAccess.file_exists(candidate):
			return candidate
	for filename in DirAccess.get_files_at(exe_dir):
		var low := filename.to_lower()
		if filename.get_extension().to_lower() == "pck" and low != "rwn_boot.pck" and low != "resources.pck":
			return exe_dir.path_join(filename)
	var res_fallback := exe_dir.path_join("resources.pck")
	if FileAccess.file_exists(res_fallback):
		return res_fallback
	return ""


func _init() -> void:
	var exe_dir := OS.get_executable_path().get_base_dir()
	# Compatibility launcher runs a temporary copy of the executable.
	var game_dir := OS.get_environment("RWN_GAME_DIR").replace("\\", "/")
	if not game_dir.is_empty():
		exe_dir = game_dir
	var base_pck := _find_base_pck(exe_dir)
	if base_pck.is_empty():
		push_error("%s No game pack in %s. Set RWN_BASE_PCK to the original game pack." % [LOG_PREFIX, exe_dir])
		return
	var mounted: bool = ProjectSettings.load_resource_pack(base_pck, false)
	print("%s Base pack mounted: %s (%s)" % [LOG_PREFIX, str(mounted), base_pck])
	if not mounted:
		push_error("%s Failed to mount base game PCK: %s" % [LOG_PREFIX, base_pck])
	var res_pck := exe_dir.path_join("resources.pck")
	if FileAccess.file_exists(res_pck) and res_pck != base_pck:
		ProjectSettings.load_resource_pack(res_pck, false)


func _ready() -> void:
	if OS.get_environment("RWN_SELFTEST") != "1":
		return
	var scripts: Array[String] = [
		"res://rwn_mod/core/ipv4_utils.gd",
		"res://rwn_mod/core/dhcp_engine.gd",
		"res://rwn_mod/core/routing_table.gd",
		"res://scenes/graph_network_simulation/programs/base_classes/packet_processors/ha_router.gd",
		"res://rwn_mod/core/device_net_state.gd",
		"res://rwn_mod/core/switch_l2_engine.gd",
		"res://rwn_mod/core/router_l3_engine.gd",
		"res://rwn_mod/core/netsh_parser.gd",
		"res://scenes/graph_network_simulation/logic/base_classes/logic_address.gd",
		"res://scenes/graph_network_simulation/logic/base_classes/network_packet_root.gd",
		"res://scenes/graph_network_simulation/logic/logic_controller.gd",
		"res://scenes/graph_network_simulation/logic/modules/packet_control.gd",
		"res://scenes/graph_network_simulation/programs/base_classes/packet_processors/vlan_hub.gd",
		"res://scenes/graph_network_simulation/programs/base_classes/packet_processors/network_hub.gd",
		"res://scenes/graph_network_simulation/programs/base_classes/packet_processors/vlan_router.gd",
		"res://scenes/graph_network_simulation/programs/base_classes/packet_processors/network_router.gd",
		"res://scenes/screen/apps/netshell/net_shell.gd",
		"res://scenes/players/multiplayer_mouse.gd",
		"res://scenes/proposals/base_classes/prop_mod_controller.gd",
		"res://scenes/addons/onboarding/onboarding_controller.gd",
		"res://scenes/screen/apps/thesecretariat/the_secretariat.gd",
		"res://scenes/screen/apps/skyline/skyline.gd",
	]
	var ok_count: int = 0
	for p in scripts:
		var script = load(p)
		if is_instance_valid(script) and script.can_instantiate():
			ok_count += 1
		else:
			push_error("%s SELFTEST FAILED to load: %s" % [LOG_PREFIX, p])

	var state_cls = load("res://rwn_mod/core/device_net_state.gd")
	var parser_cls = load("res://rwn_mod/core/netsh_parser.gd")
	var logic_addr_cls = load("res://scenes/graph_network_simulation/logic/base_classes/logic_address.gd")
	var net_shell_cls = load("res://scenes/screen/apps/netshell/net_shell.gd")
	var dev_unit_cls = load("res://scenes/units/device_unit.gd")
	var lc_cls = load("res://scenes/graph_network_simulation/logic/logic_controller.gd")
	var netctl_cls = load("res://scenes/graph_network_simulation/logic/modules/network_control.gd")

	var ipv4_ok: bool = logic_addr_cls.is_valid_netaddr("192.168.10.2") and not logic_addr_cls.is_valid_fqdn("192.168.10.2")

	# 1. Verify multi-level help & incomplete command hints
	var st = state_cls.new()
	var help_cmds: Array[String] = [
		"rwn help", "rwn --help", "rwn ?", "ip help", "ip addr help", "ip add -h",
		"ip gateway ?", "ip route help", "vlan help", "vlan add help", "vlan del --help",
		"port help", "interface help", "int ?", "show help", "no help",
	]
	var help_ok: bool = true
	for hc in help_cmds:
		var hr: Dictionary = parser_cls.execute(st, hc)
		if not hr["handled"] or not hr["ok"] or str(hr["output"]).is_empty():
			push_error("%s Help failed for: %s" % [LOG_PREFIX, hc])
			help_ok = false
	var hint_res: Dictionary = parser_cls.execute(st, "ip addr")
	if hint_res["ok"] or not str(hint_res["output"]).contains("Type 'ip addr help' for usage."):
		help_ok = false

	# 2. Verify aligned tables & full Cisco 'no <cmd>' negation cycles
	var neg_ok: bool = true
	neg_ok = neg_ok and parser_cls.execute(st, "ip add port0 192.168.10.2/24")["ok"]
	neg_ok = neg_ok and parser_cls.execute(st, "ip gateway 192.168.10.1")["ok"]
	neg_ok = neg_ok and parser_cls.execute(st, "int port1.20 vlan 20")["ok"]
	neg_ok = neg_ok and parser_cls.execute(st, "ip addr port1.20 192.168.20.1/24")["ok"]
	neg_ok = neg_ok and parser_cls.execute(st, "ip route add 10.0.0.0/8 via 192.168.10.254 port0 5")["ok"]
	neg_ok = neg_ok and parser_cls.execute(st, "vlan add 10 Staff")["ok"]
	neg_ok = neg_ok and parser_cls.execute(st, "vlan add 20 name Guest")["ok"]
	neg_ok = neg_ok and parser_cls.execute(st, "port port0 access vlan 10")["ok"]
	neg_ok = neg_ok and parser_cls.execute(st, "port port2 mode trunk")["ok"]
	neg_ok = neg_ok and parser_cls.execute(st, "port port2 trunk allowed 1,10,20")["ok"]

	var tbl_if: String = str(parser_cls.execute(st, "show interfaces")["output"])
	var tbl_rt: String = str(parser_cls.execute(st, "show route")["output"])
	var tbl_sw: String = str(parser_cls.execute(st, "show ports")["output"])
	var tables_ok: bool = _pipes_aligned(tbl_if) and _pipes_aligned(tbl_rt) and _pipes_aligned(tbl_sw)

	# Show aliases must resolve to the same output; unknown show subcommand must be handled error.
	var alias_ok: bool = true
	for a in ["show int", "show interface", "show ip add", "show ip addr", "show ip address", "show ip int", "show ip interface"]:
		alias_ok = alias_ok and str(parser_cls.execute(st, a)["output"]) == tbl_if
	for a in ["show routes", "show ip route", "show ip routes"]:
		alias_ok = alias_ok and str(parser_cls.execute(st, a)["output"]) == tbl_rt
	alias_ok = alias_ok and str(parser_cls.execute(st, "show vlans")["output"]) == str(parser_cls.execute(st, "show vlan")["output"])
	for a in ["show ports", "show switchport"]:
		alias_ok = alias_ok and str(parser_cls.execute(st, a)["output"]) == tbl_sw
	var bad_show: Dictionary = parser_cls.execute(st, "show foo")
	alias_ok = alias_ok and bad_show["handled"] and not bad_show["ok"] and str(bad_show["output"]) == "ERR: Unknown show command 'foo'. Type 'show help' for usage."
	tables_ok = tables_ok and alias_ok

	print("%s --- SAMPLE TABLE: show interfaces ---\n%s" % [LOG_PREFIX, tbl_if])
	print("%s --- SAMPLE TABLE: show route ---\n%s" % [LOG_PREFIX, tbl_rt])
	print("%s --- SAMPLE TABLE: show ports ---\n%s" % [LOG_PREFIX, tbl_sw])

	# Execute 'no' negations & verify state cleanup
	neg_ok = neg_ok and parser_cls.execute(st, "no port port2 trunk allowed 20")["ok"]
	neg_ok = neg_ok and not st.switchports["port2"]["allowed_vlans"].has(20)
	neg_ok = neg_ok and parser_cls.execute(st, "no port port2")["ok"]
	neg_ok = neg_ok and st.switchports["port2"]["mode"] == "access"
	neg_ok = neg_ok and not parser_cls.execute(st, "no vlan 1")["ok"]
	neg_ok = neg_ok and parser_cls.execute(st, "no vlan 10")["ok"]
	neg_ok = neg_ok and st.switchports["port0"]["access_vlan"] == 1
	neg_ok = neg_ok and parser_cls.execute(st, "no ip route 10.0.0.0/8 via 192.168.10.254")["ok"]
	neg_ok = neg_ok and st.static_routes.is_empty()
	neg_ok = neg_ok and parser_cls.execute(st, "no ip gateway")["ok"]
	neg_ok = neg_ok and st.gateway_int == 0
	neg_ok = neg_ok and parser_cls.execute(st, "no ip add port0")["ok"]
	neg_ok = neg_ok and st.interfaces["port0"]["ip_int"] == 0
	neg_ok = neg_ok and parser_cls.execute(st, "no interface port1.20")["ok"]
	neg_ok = neg_ok and not st.interfaces.has("port1.20") and st.routing_table.is_empty()

	# 3. Verify NetShell 'rwn list' table alignment & 'rwn help' in template_release
	var cur_sess = get_node_or_null("/root/CurrentSession")
	var list_ok: bool = false
	var tooltip_ok: bool = false
	var stage7 = false
	if cur_sess != null:
		var gw_cls = load("res://scenes/games/game_world.gd")
		var fake_world = gw_cls.new()
		var fake_dev = dev_unit_cls.new()
		fake_dev.product_name = "ManagedSwitch-8P"
		var fake_lc = lc_cls.new()
		var fake_nc = netctl_cls.new()
		fake_nc._hardware_address = "1001"
		fake_lc._ntcc = fake_nc
		fake_lc.rwn_state.set_interface_ip("port0", "192.168.10.2/24")
		fake_dev.add_child(fake_lc)
		fake_world.add_child(fake_dev)
		cur_sess.set("game_world", fake_world)
		fake_world.play_options = load("res://scenes/games/play_options.gd").new()
		stage7 = _stage7(parser_cls)
		print("[RWN] Stage 7 DORA + multi-hop + persistence: ", stage7)

		var shell_inst = net_shell_cls.new()
		var mock_out := _MockStdout.new()
		var pre_help: Dictionary = shell_inst._rwn_try_exec("show help", mock_out)
		var pre_foo: Dictionary = shell_inst._rwn_try_exec("show foo", mock_out)
		var use_res: Dictionary = shell_inst._rwn_try_exec("rwn use 1001", mock_out)
		var show_int: Dictionary = shell_inst._rwn_try_exec("show int", mock_out)
		var show_bad: Dictionary = shell_inst._rwn_try_exec("show foo", mock_out)
		var shell_show_ok: bool = pre_help["handled"] and pre_help["ok"] and pre_foo["handled"] and show_int["handled"] and show_int["ok"] and show_bad["handled"] and not show_bad["ok"]
		mock_out.lines.clear()
		var list_res: Dictionary = shell_inst._rwn_try_exec("rwn list", mock_out)
		var list_tbl: String = "\n".join(mock_out.lines)
		print("%s --- SAMPLE TABLE: rwn list ---\n%s" % [LOG_PREFIX, list_tbl])

		var help_out := _MockStdout.new()
		var rwn_help_res: Dictionary = shell_inst._rwn_try_exec("rwn help", help_out)
		print("%s --- SAMPLE: rwn help (first 8 lines) ---\n%s" % [LOG_PREFIX, "\n".join(help_out.lines.slice(0, 8))])

		list_ok = use_res["ok"] and list_res["ok"] and rwn_help_res["ok"] and _pipes_aligned(list_tbl) and shell_show_ok

		# 4. Verify hover tooltip RWN lines (vanilla vs configured)
		var mouse_cls = load("res://scenes/players/multiplayer_mouse.gd")
		var hover_cls = load("res://scenes/players/hover_text.gd")
		var mouse_inst = mouse_cls.new()
		var hover_lbl = hover_cls.new()
		mouse_inst.add_child(hover_lbl)
		mouse_inst.hovertxt = hover_lbl

		var vanilla_dev = dev_unit_cls.new()
		vanilla_dev.product_name = "PlainHost"
		var vanilla_lc = lc_cls.new()
		var vanilla_nc = netctl_cls.new()
		vanilla_nc._hardware_address = "1002"
		vanilla_lc._ntcc = vanilla_nc
		vanilla_dev.add_child(vanilla_lc)
		mouse_inst._display_node_info_over_hover(vanilla_dev)
		var vanilla_tip: String = str(hover_lbl.hover_hint_text)
		var vanilla_ok: bool = vanilla_tip.contains("Hardware Addr") and not vanilla_tip.contains("IPv4 Addr") and not vanilla_tip.contains("Gateway") and not vanilla_tip.contains("VLANs")

		fake_lc.rwn_state.create_subinterface("port1", 20, 20)
		fake_lc.rwn_state.set_interface_ip("port1.20", "192.168.20.1/24")
		fake_lc.rwn_state.set_gateway("192.168.10.1")
		fake_lc.rwn_state.create_vlan(10, "Staff")
		fake_lc.rwn_state.create_vlan(20, "Guest")
		fake_lc.rwn_state.set_port_mode("port2", "trunk")
		hover_lbl.hover_hint_text = ""
		mouse_inst._display_node_info_over_hover(fake_dev)
		var tooltip_text: String = str(hover_lbl.hover_hint_text)
		print("%s --- SAMPLE TOOLTIP ---\n%s" % [LOG_PREFIX, tooltip_text])
		var cfg_ok: bool = (
			tooltip_text.contains("IPv4 Addr")
			and tooltip_text.contains("192.168.10.2/24 (+1)")
			and tooltip_text.contains("Gateway")
			and tooltip_text.contains("192.168.10.1")
			and tooltip_text.contains("VLANs")
			and tooltip_text.contains("1, 10, 20")
		)
		tooltip_ok = vanilla_ok and cfg_ok
		fake_lc._pkcc = load(SIM + "logic/modules/packet_control.gd").new()
		fake_lc._pkcc.parent_controller = fake_lc
		fake_lc.network_ports["port0"] = null
		var shell_dhcp = shell_inst._rwn_try_exec("ip addr port0 dhcp", mock_out)
		stage7 = stage7 == true and shell_dhcp.ok and fake_lc.packetctl.packet_out_queue.port0[0].request_data == "RWN_DHCP_DISCOVER"
		fake_lc.packetctl.free()

		mouse_inst.free()
		vanilla_nc.free()
		vanilla_dev.free()

		cur_sess.set("game_world", null)
		shell_inst.free()
		fake_nc.free()
		fake_world.free()

	var all_pass: bool = stage7 == true and (ok_count == scripts.size()) and ipv4_ok and help_ok and tables_ok and neg_ok and list_ok and tooltip_ok
	print("%s SELFTEST scripts=%d/%d ipv4_ok=%s help_ok=%s tables_ok=%s neg_ok=%s rwn_list_ok=%s tooltip_ok=%s stage7_ok=%s" % [
		LOG_PREFIX, ok_count, scripts.size(), str(ipv4_ok), str(help_ok), str(tables_ok), str(neg_ok), str(list_ok), str(tooltip_ok), str(stage7)
	])
	get_tree().quit(0 if all_pass else 1)


const SIM = "res://scenes/graph_network_simulation/"

func _device(hw, router = ""):
	var lc = load(SIM + "logic/logic_controller.gd").new()
	lc._ntcc = load(SIM + "logic/modules/network_control.gd").new()
	lc._ntcc._hardware_address = hw
	lc._pkcc = load(SIM + "logic/modules/packet_control.gd").new()
	lc._pkcc.parent_controller = lc
	lc.installed_nbw = 1000
	lc.os_running = true
	if router != "":
		var prog = load(SIM + "programs/base_classes/packet_processors/" + router + ".gd").new()
		prog.host_controller = lc
		lc.sorted_packet_processors.append(prog)
	return lc


# Replace only socket transport and clock scheduling with deterministic steps.
func _wire(src, tx, dst, rx, kind = ""):
	var queue = src.packetctl.packet_out_queue.get(tx, [])
	if queue.size() != 1:
		print("[RWN] Missing/duplicate frame ", src.hardware_address, " ", tx, " ", kind)
		return false
	var pkt = queue.pop_front()
	if kind != "" and pkt.request_data != kind:
		return false
	pkt.previous_controller = src
	pkt.curr_ingress_port_id = rx
	pkt.curr_egress_port_id = tx
	if not dst.packetctl.receive_packet(pkt):
		return false
	dst.packetctl._process_in_queue()
	return true


func _dora(cli, a, r, cmd):
	var result = cli.execute(a.rwn_state, cmd)
	if not result.ok or not result.has("dhcp"):
		return false
	a.packetctl.rwn_send_dhcp(result.dhcp.port, result.dhcp.message)
	if not _wire(a, "port0", r, "port0", "RWN_DHCP_DISCOVER"):
		return false
	if not _wire(r, "port0", a, "port0", "RWN_DHCP_OFFER"):
		return false
	if not _wire(a, "port0", r, "port0", "RWN_DHCP_REQUEST"):
		return false
	if not _wire(r, "port0", a, "port0", "RWN_DHCP_ACK"):
		return false
	var cfg = a.rwn_state.interfaces.port0
	var ip = load("res://rwn_mod/core/ipv4_utils.gd")
	print("[RWN] ", cmd, " DISCOVER > OFFER > REQUEST > ACK ", ip.int_to_ip(cfg.ip_int))
	return ip.int_to_ip(cfg.ip_int) == "192.168.10.11" and cfg.prefix == 24 and cfg.dhcp_enabled and \
		ip.int_to_ip(a.rwn_state.gateway_int) == "192.168.10.1" and cfg.dns_servers == ["192.168.20.2"] and cfg.domain_name == "lab.test"


func _ping(a, r1, r2, b, dst):
	var root = load(SIM + "logic/base_classes/network_packet_root.gd").new()
	root.src_controller = a
	var pkt = root.get_packet("icmp", 1, "netsh ping", dst)
	if not a.packetctl.receive_packet(pkt):
		return false
	a.packetctl._process_in_queue()
	if not _wire(a, "port0", r1, "port0") or not _wire(r1, "port1", r2, "port1"):
		return false
	if not _wire(r2, "port0", b, "port0") or root.src_request_terminated:
		return false
	if not _wire(b, "port0", r2, "port0", "RWN_ECHO_REPLY") or not _wire(r2, "port1", r1, "port1"):
		return false
	var reply = r1.packetctl.packet_out_queue.port0[0]
	if reply.ttl != 30 or reply.rwn_echo_request.ttl != 30 or root.src_request_terminated:
		return false
	if not _wire(r1, "port0", a, "port0") or not root.src_request_terminated:
		return false
	print("[RWN] ping ", dst, " request/reply TTL 30/30")
	return true


func _stage7(cli):
	var nodes = [_device("7001"), _device("7002", "vlan_router"), _device("7003", "network_router"), _device("7004")]
	var result = _exercise(cli, nodes[0], nodes[1], nodes[2], nodes[3])
	nodes.append(_device("7005", "network_hub"))
	if result == true:
		result = _vlan_lease(cli, nodes[2], nodes[4], nodes[1])
	for lc in nodes:
		for prog in lc.sorted_packet_processors:
			prog.free()
		lc.packetctl.free()
		lc.networkctl.free()
		lc.free()
	return result


func _exercise(cli, a, r1, r2, b):
	var s = r1.rwn_state
	for cmd in ["ip addr port0 192.168.10.1/24", "ip addr port1 10.0.0.1/30",
			"ip route add 0.0.0.0/0 via 10.0.0.2 metric 9",
			"ip route add 172.16.0.0 255.255.0.0 10.0.0.2 metric 2",
			"ip dhcp excluded-address 192.168.10.1 192.168.10.10",
			"ip dhcp pool LAN network 192.168.10.0 255.255.255.0",
			"ip dhcp pool LAN default-router 192.168.10.1", "ip dhcp pool LAN dns-server 192.168.20.2",
			"ip dhcp pool LAN domain-name lab.test", "ip dhcp pool LAN lease 3600"]:
		if not cli.execute(s, cmd).ok:
			print("[RWN] failed ", cmd)
			return false
	for cmd in ["ip addr port0 192.168.20.1/24", "ip addr port1 10.0.0.2/30", "ip route add 192.168.10.0/24 via 10.0.0.1"]:
		if not cli.execute(r2.rwn_state, cmd).ok:
			return false
	if not cli.execute(b.rwn_state, "ip addr port0 192.168.20.2/24").ok or not cli.execute(b.rwn_state, "ip gateway 192.168.20.1").ok:
		return false
	if not _dora(cli, a, r1, "ip addr port0 dhcp") or not _dora(cli, a, r1, "ip dhcp renew port0"):
		return false
	for state in [s, a.rwn_state]:
		var saved = JSON.parse_string(JSON.stringify(state.to_dict()))
		state.from_dict({"version": 1, "interfaces": {"legacy": {"ip_int": 167772161,
			"prefix": 8, "mask_int": 4278190080, "network_int": 167772160, "broadcast_int": 184549375}}})
		if state.interfaces.legacy.dhcp_enabled or not state.interfaces.legacy.dns_servers.is_empty() or state.routing_table.size() != 1:
			return false
		if not state.dhcp_pools.is_empty() or not state.dhcp_bindings.is_empty():
			return false
		state.from_dict(saved)
	if s.static_routes.size() != 2 or s.dhcp_excluded_ranges.size() != 1 or s.dhcp_bindings.size() != 1:
		return false
	if not _dora(cli, a, r1, "ip dhcp renew port0") or a.get_rwn_dns_servers() != ["192.168.20.2"]:
		return false
	var mouse = load("res://scenes/players/multiplayer_mouse.gd")
	if not mouse._rwn_build_tooltip_lines(a).contains("ACK DNS 192.168.20.2 lab.test"):
		return false
	if not cli.execute(a.rwn_state, "show interfaces").output.contains("ACK DNS 192.168.20.2 lab.test"):
		return false
	for cmd in ["show route", "show ip dhcp pool", "show ip dhcp binding"]:
		var output = cli.execute(s, cmd).output
		print("[RWN] ", cmd, "\n", output)
		if not _pipes_aligned(output) or (cmd.ends_with("binding") and not output.contains("192.168.10.11")):
			return false
	if not _ping(a, r1, r2, b, "192.168.20.2") or not _ping(b, r2, r1, a, "192.168.10.11"):
		return false
	var release = cli.execute(a.rwn_state, "ip dhcp release port0")
	a.packetctl.rwn_send_dhcp("port0", release.dhcp.message)
	if not _wire(a, "port0", r1, "port0", "RWN_DHCP_RELEASE") or not s.dhcp_bindings.is_empty():
		return false
	if not cli.execute(s, "no ip dhcp pool LAN domain-name lab.test").ok or s.dhcp_pools.LAN.has("domain"):
		return false
	return cli.execute(s, "no ip route 172.16.0.0 255.255.0.0 via 10.0.0.2").ok and \
		cli.execute(s, "no ip dhcp pool LAN").ok and cli.execute(s, "no ip dhcp excluded-address 192.168.10.1 192.168.10.10").ok and s.dhcp_excluded_ranges.is_empty()


func _vlan_lease(cli, client, sw, server):
	var ip = load("res://rwn_mod/core/ipv4_utils.gd")
	var l3 = load("res://rwn_mod/core/router_l3_engine.gd")
	var s = server.rwn_state
	for cmd in ["ip dhcp pool BAD network 192.0.2.0/31", "ip dhcp excluded-address 192.0.2.9 192.0.2.2",
			"ip route add 0.0.0.0 255.0.255.0 via 10.0.0.2", "ip route add 0.0.0.0/0 10.0.0.2 metric 0"]:
		if cli.execute(s, cmd).ok:
			return false
	for cmd in ["help ip dhcp pool", "no ip dhcp excluded-address ?", "ip route ?", "show ip dhcp binding ?"]:
		if not cli.execute(s, cmd).ok:
			return false
	s.create_subinterface("port2", 73, 73)
	if not cli.execute(s, "ip addr port2.73 192.0.2.1/29").ok or not cli.execute(s, "ip dhcp pool TAG network 192.0.2.0/29").ok:
		return false
	for cmd in ["ip route add 203.0.113.0/24 192.0.2.3 metric 99", "ip route add 203.0.113.0/24 192.0.2.2 metric 7"]:
		if not cli.execute(s, cmd).ok:
			return false
	var dst = ip.ip_to_int("203.0.113.51")
	var dec = l3.route_packet(s, "port0", 0, dst, 2)
	if dec.next_hop_int != ip.ip_to_int("192.0.2.2") or dec.out_vlan_id != 73 or dec.new_ttl != 1:
		return false
	if l3.route_packet(s, "port0", 0, dst, 1).reason != "TTL_EXPIRED":
		return false
	for port in ["access", "trunk", "other"]:
		sw.network_ports[port] = null
	sw.rwn_state.create_vlan(73)
	sw.rwn_state.set_port_access_vlan("access", 73)
	sw.rwn_state.set_port_mode("trunk", "trunk")
	var start = cli.execute(client.rwn_state, "ip addr port2 dhcp")
	if not start.ok:
		return false
	client.packetctl.rwn_send_dhcp("port2", start.dhcp.message)
	for kind in ["DISCOVER", "OFFER", "REQUEST", "ACK"]:
		var outbound = kind in ["DISCOVER", "REQUEST"]
		var src = client if outbound else server
		var dst_lc = server if outbound else client
		var ingress = "access" if outbound else "trunk"
		var egress = "trunk" if outbound else "access"
		if not _wire(src, "port2", sw, ingress, "RWN_DHCP_" + kind):
			return false
		if sw.packetctl.packet_out_queue.has("other") or not _wire(sw, egress, dst_lc, "port2"):
			return false
	var cfg = client.rwn_state.interfaces.port2
	if cfg.ip_int != ip.ip_to_int("192.0.2.2") or s.dhcp_bindings.size() != 1:
		return false
	cfg.lease_expires_at = 1
	s.dhcp_bindings[client.hardware_address].expires = 1
	client.rwn_state.expire_leases()
	s.expire_leases()
	print("[RWN] Router client DORA via access/trunk, VLAN isolation, LPM, TTL and expiry")
	return cfg.ip_int == 0 and s.dhcp_bindings.is_empty()
