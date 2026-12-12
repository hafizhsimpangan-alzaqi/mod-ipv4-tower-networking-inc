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


func _init() -> void:
	var base_dir: String = OS.get_executable_path().get_base_dir()
	var base_pck: String = base_dir.path_join("base_game.pck")
	var mounted: bool = ProjectSettings.load_resource_pack(base_pck, false)
	print("%s Base pack mounted: %s (%s)" % [LOG_PREFIX, str(mounted), base_pck])
	if not mounted:
		push_error("%s Failed to mount base game PCK: %s" % [LOG_PREFIX, base_pck])


func _ready() -> void:
	if OS.get_environment("RWN_SELFTEST") != "1":
		return
	var scripts: Array[String] = [
		"res://rwn_mod/core/ipv4_utils.gd",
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
	]
	var ok_count: int = 0
	for p in scripts:
		if load(p) != null:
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

		mouse_inst.free()
		vanilla_nc.free()
		vanilla_dev.free()

		cur_sess.set("game_world", null)
		shell_inst.free()
		fake_nc.free()
		fake_world.free()

	var all_pass: bool = (ok_count == scripts.size()) and ipv4_ok and help_ok and tables_ok and neg_ok and list_ok and tooltip_ok
	print("%s SELFTEST scripts=%d/%d ipv4_ok=%s help_ok=%s tables_ok=%s neg_ok=%s rwn_list_ok=%s tooltip_ok=%s" % [
		LOG_PREFIX, ok_count, scripts.size(), str(ipv4_ok), str(help_ok), str(tables_ok), str(neg_ok), str(list_ok), str(tooltip_ok)
	])
	get_tree().quit(0 if all_pass else 1)
