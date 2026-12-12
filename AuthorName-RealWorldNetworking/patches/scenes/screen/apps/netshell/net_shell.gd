extends TerminalShell

const RWN_NetshParser = preload("res://rwn_mod/core/netsh_parser.gd")

var rwn_target_hwaddr: String = ""

var foreground_routine: TerminalRoutine:
	set(val):
		if foreground_routine != null:
			foreground_routine.set_process_input(false)

		foreground_routine = val
		if foreground_routine != null:
			$ForegroundProcessTimer.start()
			foreground_routine.set_process_input(true)
		else:
			$ForegroundProcessTimer.stop()

func welcome():
	if $TextDisplay.text.is_empty():
		$TextDisplay.print_line(tr("welcome to netsh remote terminal debugger.", "termsh"))
		$TextDisplay.print_line(tr("input '{man}' for usage manual/help.", "termsh").format(
			{man = "{lit}man{end}"}
		))

func launch():
	welcome()
	$TextInput.grab_focus()

func _on_tech_acquired(techname: String):
	match techname:
		"route_discovery_v1":
			$rip.enabled = true
			$TextInput.cmd_samples.append_array([

				"man rip", 
				"rip show on", 
				"rip advertise", 
				"rip stop advertise", 
				"rip ignore", 
				"rip listen", 
				"rip suppress", 
				"rip unsuppress", 
			])
		"remote_backups_v1":
			$sftp.enabled = true
			$TextInput.cmd_samples.append_array([

				"man sftp", 
				"sftp ls on", 
				"sftp cp", 
				"sftp rm", 
			])
		"high_availability_v1":
			$haconf.enabled = true
			$TextInput.cmd_samples.append_array([
				"man haconf", 
				"haconf show on", 
				"haconf group", 
				"haconf ungroup", 
			])
		"virtual_machines_v1":
			$vmconf.enabled = true
			$TextInput.cmd_samples.append_array([
				"man vmconf", 
				"vmconf show on", 
				"vmconf create", 
			])










		"netops_v1":

			$cron.enabled = true
			$notify.enabled = true
			$try.enabled = true
			$TextInput.cmd_samples.append_array([
				"man cron", 
				"cron show", 
				"cron add", 
				"cron remove", 
				"cron clear", 
			])

		"powermanage_v1":
			$power.enabled = true
			$TextInput.cmd_samples.append_array([
				"man power", 
				"power wake", 
				"power suspend", 
			])

		"botnets":
			$botconf.enabled = true
			$TextInput.cmd_samples.append_array([
				"man botconf", 
				"botconf show on", 
				"botconf create visitor to", 
			])

		"san_storage_v1":
			$sanconf.enabled = true
			$TextInput.cmd_samples.append_array([
				"man sanconf", 
				"sanconf show on", 
				"sanconf remove", 
				"sanconf reserve", 
			])

func _enter_tree():
	$rip.enabled = false
	$sftp.enabled = false
	$haconf.enabled = false
	$vmconf.enabled = false

	$cron.enabled = false
	$notify.enabled = false
	$try.enabled = false

	$power.enabled = false
	$botconf.enabled = false

	$sanconf.enabled = false

	CurrentSession.chat_msg_received.connect(_on_chat_msg_received)
	CurrentSession.game_world.world_loaded.connect(_on_game_start)
	CurrentSession.game_world.tech_acquired.connect(_on_tech_acquired)


func _on_game_start():
	if CurrentSession.game_world.netsh_default_always:
		var _t = create_tween()
		_t.tween_interval(5)
		_t.tween_callback(setup_default_debugger)

func setup_default_debugger():
	var debuggers = CurrentSession.find_active_debuggers()
	if debuggers.size() < 1:
		return


	var default_always_addr: String = debuggers[0].logic_controller.hardware_address
	preposition_defaults["using"] = default_always_addr
	$TextDisplay.print_line(
		tr("'{dbg_addr}' set as default debugger.", "termsh").format({
			dbg_addr = LogicAddress.colorize_addr(default_always_addr), 
		})
	)

func _ready():
	$TextInput.placeholder_text = "> %s" % [tr("input + enter to submit command.")]
	set_process(false)

	welcome()








	if TranslationServer.get_locale() in ["ru", "uk", "uk_UA", "ab"]:

		$TextDisplay.add_theme_font_size_override("normal_font_size", 14)

	if not "SecondMonitor" in str(get_path()):

		CurrentSession.game_world.cron_controller.cron_trigger.connect(_on_cron_command)

func _on_cron_command(cmdstr: String):
	recursion_tracker = 0
	exec_command(cmdstr, CurrentSession.game_world.cron_controller)

var prompt_char: String = ">"

func _on_text_input_command_submitted(cmdstr: String):
	cmdstr = cmdstr.strip_edges()

	if len(cmdstr) < 1:
		$TextDisplay.print_line(prompt_char)
		return




	$TextDisplay.print_line(".".repeat(floori(size.x / 9)))

	$TextDisplay.print_line("%s %s" % [prompt_char, cmdstr])
	print("[netshell] cmd: '%s'" % [cmdstr])
	CurrentSession.command_submitted.emit(cmdstr)

	if foreground_routine != null:
		$TextDisplay.print_highlight(tr("cmd interrupt.", "termsh"))
		foreground_routine = null

	$TextDisplay.scroll_following = true
	recursion_tracker = 0
	exec_command(cmdstr, $TextDisplay)

var recursion_tracker: int = 0

func exec_command(cmdstr: String, stdout) -> bool:

	recursion_tracker += 1
	if recursion_tracker > 256:
		$TextDisplay.print_error(tr("recursion depth exceeded.", "termsh"))
		return false

	if cmdstr.begins_with("alias "):

		return await _do_command_exec(cmdstr, stdout)
	else:
		var expanded_cmd: String = AliasRoutine.alias_expand(cmdstr)
		for cmd in expanded_cmd.split(";", false):
			if not await _do_command_exec(cmd, stdout):
				return false
		return true

func _rwn_print_output(stdout, text: String, ok: bool) -> void:
	for line in text.split("\n"):
		if ok:
			stdout.print_line(line)
		else:
			stdout.print_error(line)


func _rwn_controller_label(lc: LogicController) -> String:
	if not lc.print_name.is_empty():
		return lc.print_name
	var p: Node = lc.get_parent()
	if p is DeviceUnit:
		return str(p.product_name)
	if p != null:
		return str(p.name)
	return str(lc.name)


func _rwn_get_device_map() -> Dictionary:
	var result: Dictionary = {}
	if CurrentSession == null or CurrentSession.game_world == null:
		return result

	# CurrentSession.find_all_devices() returns an untyped Array of DeviceUnit (NOT a Dictionary).
	var raw_devs = CurrentSession.find_all_devices()
	if raw_devs is Array:
		for dev in raw_devs:
			if not is_instance_valid(dev) or not (dev is DeviceUnit):
				continue
			if dev.logic_controller != null and not dev.logic_controller.hardware_address.is_empty():
				result[dev.logic_controller.hardware_address] = dev.logic_controller
			for child in dev.get_children():
				if child is LogicController and child != dev.logic_controller and not child.hardware_address.is_empty():
					result[child.hardware_address] = child

	if is_inside_tree():
		for u in get_tree().get_nodes_in_group("in_game_users"):
			if is_instance_valid(u) and u is LogicControllerUser and u.logic_controller != null:
				var uhw: String = u.logic_controller.hardware_address
				if not uhw.is_empty() and not result.has(uhw):
					result[uhw] = u.logic_controller

	return result


func _rwn_find_device(addr: String) -> LogicController:
	var dev_map: Dictionary = _rwn_get_device_map()
	if dev_map.has(addr):
		var direct_lc = dev_map[addr]
		if is_instance_valid(direct_lc) and direct_lc is LogicController:
			return direct_lc
	for hw in dev_map.keys():
		var lc = dev_map[hw]
		if is_instance_valid(lc) and lc is LogicController and lc.has_logical_address(addr):
			return lc
	return null


func _rwn_print_device_list(stdout) -> void:
	var dev_map: Dictionary = _rwn_get_device_map()
	var hws: Array = dev_map.keys()
	hws.sort()
	var headers: Array = ["SEL", "HWADDR", "NAME", "IPV4", "PORTS"]
	var rows: Array = []
	for hw in hws:
		var lc = dev_map[hw]
		if not is_instance_valid(lc) or not (lc is LogicController):
			continue
		var sel: String = "*" if str(hw) == rwn_target_hwaddr else ""
		var dname: String = _rwn_controller_label(lc)
		var ip_str: String = lc.get_rwn_primary_ipv4()
		if ip_str.is_empty():
			ip_str = "-"
		var port_names: Array = []
		for pk in lc.network_ports.keys():
			port_names.append(str(pk))
		port_names.sort()
		var ports_psa := PackedStringArray()
		for pn in port_names:
			ports_psa.append(str(pn))
		var ports_str: String = ",".join(ports_psa) if not ports_psa.is_empty() else "-"
		rows.append([sel, str(hw), dname, ip_str, ports_str])
	var tbl: String = RWN_NetshParser.format_table(headers, rows)
	if rows.is_empty():
		tbl += "\n(no devices found)"
	_rwn_print_output(stdout, tbl, true)


func _rwn_try_exec(cmdstr: String, stdout) -> Dictionary:
	var cleaned: String = cmdstr.replace("\t", " ").strip_edges()
	if cleaned.is_empty():
		return {"handled": false, "ok": true}

	# Preserve vanilla TNI remote-debugger syntax (commands using 'using <dbg>').
	if cleaned.contains(" using "):
		return {"handled": false, "ok": true}

	var toks: PackedStringArray = cleaned.split(" ", false)
	var root: String = toks[0].to_lower()

	if root == "rwn":
		if toks.size() < 2:
			stdout.print_error("ERR: Missing 'rwn' subcommand. Type 'rwn help' for usage.")
			return {"handled": true, "ok": false}
		var act: String = toks[1].to_lower()
		if RWN_NetshParser.is_help_token(act) or (toks.size() >= 3 and RWN_NetshParser.is_help_token(toks[2])):
			_rwn_print_output(stdout, RWN_NetshParser.get_full_help(), true)
			return {"handled": true, "ok": true}
		if act == "list" or act == "ls":
			_rwn_print_device_list(stdout)
			return {"handled": true, "ok": true}
		if act == "status":
			if rwn_target_hwaddr.is_empty():
				stdout.print_line("RWN target: (none) — run 'rwn list' then 'rwn use <hwaddr>'")
			else:
				var cur: LogicController = _rwn_find_device(rwn_target_hwaddr)
				stdout.print_line("RWN target: %s (%s)" % [rwn_target_hwaddr, "online" if cur != null else "not found"])
			return {"handled": true, "ok": true}
		if act == "use":
			if toks.size() != 3:
				stdout.print_error("ERR: Usage: rwn use <hwaddr|ip|clear>. Type 'rwn help' for usage.")
				return {"handled": true, "ok": false}
			if toks[2].to_lower() == "clear":
				rwn_target_hwaddr = ""
				stdout.print_line("OK: Cleared active RWN target device")
				return {"handled": true, "ok": true}
			var lc: LogicController = _rwn_find_device(toks[2])
			if lc == null:
				stdout.print_error("ERR: Device '%s' not found (run 'rwn list')" % toks[2])
				return {"handled": true, "ok": false}
			rwn_target_hwaddr = lc.hardware_address
			stdout.print_line("OK: Active RWN target set to %s (%s)" % [rwn_target_hwaddr, _rwn_controller_label(lc)])
			return {"handled": true, "ok": true}
		stdout.print_error("ERR: Unknown rwn command '%s'. Type 'rwn help' for usage." % act)
		return {"handled": true, "ok": false}

	# Multi-level help works immediately without requiring an active target device.
	var help_res: Dictionary = RWN_NetshParser.try_help(cleaned)
	if help_res["handled"]:
		_rwn_print_output(stdout, str(help_res["output"]), true)
		return {"handled": true, "ok": true}

	# Only intercept mod-specific command patterns; let vanilla 'vlan'/'route'/'show' fall through when unused.
	var is_rwn_cmd: bool = false
	if root in ["ip", "interface", "int", "if", "port", "switchport", "no"]:
		is_rwn_cmd = true
	elif root == "vlan":
		if toks.size() == 1 and not rwn_target_hwaddr.is_empty():
			is_rwn_cmd = true
		elif toks.size() >= 2 and toks[1].to_lower() in ["add", "create", "del", "delete"]:
			is_rwn_cmd = true
	elif root == "route":
		if toks.size() == 1 and not rwn_target_hwaddr.is_empty():
			is_rwn_cmd = true
		elif toks.size() >= 2 and toks[1].to_lower() in ["add", "del", "delete"]:
			is_rwn_cmd = true
	elif root == "show":
		is_rwn_cmd = true

	if not is_rwn_cmd:
		return {"handled": false, "ok": true}

	# Optional inline suffix: '<rwn_cmd> on <target>'
	var target_addr: String = rwn_target_hwaddr
	var exec_cmd: String = cleaned
	if toks.size() >= 3 and toks[toks.size() - 2].to_lower() == "on":
		target_addr = toks[toks.size() - 1]
		var trimmed: PackedStringArray = toks.slice(0, toks.size() - 2)
		exec_cmd = " ".join(trimmed)

	if target_addr.is_empty():
		stdout.print_error("ERR: No RWN target device selected. Run 'rwn use <hwaddr>' or append 'on <hwaddr>'.")
		return {"handled": true, "ok": false}

	var target_lc: LogicController = _rwn_find_device(target_addr)
	if not is_instance_valid(target_lc):
		stdout.print_error("ERR: Target device '%s' not found (run 'rwn list')" % target_addr)
		return {"handled": true, "ok": false}

	var res: Dictionary = RWN_NetshParser.execute(target_lc.rwn_state, exec_cmd)
	if not res["handled"]:
		return {"handled": false, "ok": true}
	if res.has("dhcp"):
		if not is_instance_valid(target_lc.packetctl):
			stdout.print_error("ERR: DHCP packet controller unavailable")
			return {"handled": true, "ok": false}
		var pending = target_lc.rwn_state.dhcp_pending.get(res.dhcp.port)
		if pending is Dictionary and is_instance_valid(stdout):
			pending["stdout"] = weakref(stdout)
		target_lc.packetctl.rwn_send_dhcp(res.dhcp.port, res.dhcp.message)
	_rwn_print_output(stdout, res["output"], res["ok"])
	return {"handled": true, "ok": res["ok"]}


func _do_command_exec(cmdstr: String, stdout) -> bool:
	var rwn_res: Dictionary = _rwn_try_exec(cmdstr, stdout)
	if rwn_res["handled"]:
		return rwn_res["ok"]

	var ctok: Array[String] = []
	for tok in cmdstr.split(" ", false):
		ctok.append(tok)

	if stdout is TerminalOutputDisplay:
		if not has_terminal_routine(ctok[0]):
			stdout.print_line("[color=red]%s{end}" % [
				tr("unknown routine: '{routine}'.", "termsh").format({
					routine = ctok[0]
				}), 
			])
			stdout.print_line(
				tr("type '{man_cmd}' for usage-manual/help.", "termsh").format({
					man_cmd = "{lit}man{end}"
				})
			)
			stdout.print_line(tr("pressing UP arrow will cycle previous commands.", "termsh"))
			stdout.print_line(tr("pressing ctrl-c will abort action.", "termsh"))
			stdout.print_line(tr("pressing ctrl-d will exit from the terminal.", "termsh"))

			return false
		elif len(ctok) > 1 and ctok[1] in ["help", "?", "-h", "--help"]:
			ctok[1] = ctok[0]
			ctok[0] = "man"
	else:

		if not has_terminal_routine(ctok[0])\
		or ctok[0] in ["man", "watch", "pcap"]:

			stdout.print_error(tr("invalid routine: '{routine}'").format({
				routine = ctok[0]
			}))
			return false

	var term_routine = get_terminal_routine(ctok[0])

	@warning_ignore("redundant_await")
	return await term_routine.run_with_args(stdout, ctok.slice(1))

func interrupt():
	$TextDisplay.print_highlight(tr("user interrupt.", "termsh"))
	if foreground_routine != null:

		foreground_routine = null

func run_in_foreground(fg_routine: TerminalRoutine):
	foreground_routine = fg_routine


func _on_foreground_process_timer_timeout():
	foreground_routine.foreground_process($TextDisplay)


func _on_text_input_user_exit():
	$TextDisplay.print_highlight(tr("user quit", "termsh"))
	minimize()

func _on_text_input_clear_screen():
	$TextDisplay.clear_display()

func _on_chat_msg_received(username: String, msg: String):
	if foreground_routine == null:
		$TextDisplay.print_line("{hil}%s{end} says {lit}%s{end}" % [
			username, msg
		])
