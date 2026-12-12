extends GraphController
class_name LogicController

const RWN_IPv4Utils = preload("res://rwn_mod/core/ipv4_utils.gd")
const RWN_DeviceNetState = preload("res://rwn_mod/core/device_net_state.gd")
const RWN_RouterL3Engine = preload("res://rwn_mod/core/router_l3_engine.gd")

var rwn_state = RWN_DeviceNetState.new()

func has_rwn_ip_config() -> bool:
	for if_name in rwn_state.interfaces.keys():
		if int(rwn_state.interfaces[if_name].get("ip_int", 0)) != 0:
			return true
	return false

func get_rwn_dns_servers() -> Array:
	for port in rwn_state.interfaces:
		var cfg = rwn_state.interfaces[port]
		if cfg.dhcp_enabled and rwn_state.is_interface_effectively_up(port) and not cfg.dns_servers.is_empty():
			return cfg.dns_servers
	return networkctl.designated_dns_servers


func has_rwn_switch_config() -> bool:
	return not rwn_state.switchports.is_empty() or rwn_state.vlan_db.size() > 1

func get_rwn_primary_ipv4() -> String:
	var raw_names = rwn_state.interfaces.keys()
	if not (raw_names is Array):
		return ""
	var names: Array = raw_names.duplicate()
	names.sort()
	for if_name in names:
		var k: String = str(if_name)
		if not rwn_state.is_interface_effectively_up(k):
			continue
		var ip_int: int = int(rwn_state.interfaces[k].get("ip_int", 0))
		if ip_int != 0:
			return RWN_IPv4Utils.int_to_ip(ip_int)
	return ""

signal os_started
signal os_stopped
signal cpu_cycled
signal refreshed

enum TraversalHistory{
	SRC_NODE_PATH, 
	PORT_PATH, 
	TRAFFIC_CLASS, 
	TRAFFIC_WEIGHT, 
	REQUEST_DATA, 
	ADDITIONAL_FLAGS, 
	PORT_ID, 
	DST_LADDR, 
	HIST_TTL, 
	HIST_OFFSET, 
}

enum TableType{
	ROUTING, 
	FIREWALL, 
}

@export_range(0.1, 60.0) var default_tick_period: float = 2.0
@export var auto_cycle_enabled: bool = true
@export var installed_cpu: int = 1
@export var installed_gpu: int = 0
@export var installed_mem: int = 1
@export var installed_sto: int = 1
@export var installed_nbw: int = 0
@export var power_load: int = 10

@export var infinite_power_mode: bool = false:
	set(val):
		if is_instance_valid($Power):
			power.infinite_mode = val
	get:
		return power.infinite_mode

@export var power_controller: PowerController:
	set(val):
		if is_instance_valid($Power):
			power.controller = val
	get:
		return power.controller

@export var force_autoconfig: bool = false
@export var skip_autoconfig_cpu: bool = false
@export var allow_storage_mods: bool = false
@export var allow_process_mods: bool = false


@export var auto_config_additional_cpu: int = 0
@export var auto_config_additional_sto: int = 0
@export var auto_config_additional_mem: int = 0

@export var initialize_peripherals: Array[NodePath] = []

var auto_configured_programs: Array




var use_stack: Dictionary = {}
var peripherals: Array = []
var scheduler_idx: int = 0
var wasted_cycles: int = 0
var traversal_history: Array = []
@export var traversal_history_last_tick: Array = []

var current_load: int = 0
var _free_cpu: int = 0
var _free_gpu: int = 0
@export var up_timestamp: int = 0


var _ntcc: NetworkControlModule
var networkctl: NetworkControlModule:
	get:
		if _ntcc == null:
			_ntcc = $Modules / NetworkControl
		return _ntcc

var routectl: RouteControlModule:
	get:
		return $Modules / RouteControl

var firewallctl: FirewallControlModule:
	get:
		return $Modules / FirewallControl

var dhcpctl: DHCPControlModule:
	get:
		return $Modules / DHCPControl

var filesysctl: FileSystemControlModule:
	get:
		return $Modules / FileSystemControl

var vlanctl: VLANControlModule:
	get:
		return $Modules / VLANControl

var _pkcc: PacketControlModule
var packetctl: PacketControlModule:
	get:
		if _pkcc == null:
			_pkcc = $Modules / PacketControl
		return _pkcc

var _ttc: Timer
var tick_timer: Timer:
	get:
		if _ttc == null:
			_ttc = $Modules / Timer
		return _ttc

var power: Power:
	get:
		return $Power

var mpsync: MultiplayerSynchronizer:
	get:
		return $Modules / MultiplayerSynchronizer

var mpsy2: MultiplayerSynchronizer:
	get:
		return $Modules / MultiplayerSynchronizer2

var print_name: String
var is_virtual: bool:
	get:
		return name.begins_with("Virtual")

var vm_host_controller: LogicController
var node2d_parent: Node2D

func time_mult_updated(_time_mult_delta: float):
	tick_timer.wait_time = (default_tick_period / CurrentSession.game_world.time_mult)

func _client_delta_synced():



	if os_running:

		if packetctl.clk_timer.is_stopped():

			packetctl.on_os_boot()
	else:

		if not packetctl.clk_timer.is_stopped():

			packetctl.stop()

func _enter_tree():
	add_to_group("affected_by_time_mult")

	if str(get_path()).contains("SubViewport"):
		return

	if is_virtual:
		assert (is_device_host)
		var hdev: DeviceUnit = get_parent()
		vm_host_controller = hdev.logic_controller
		installed_nbw = vm_host_controller.installed_nbw
		power.infinite_mode = true
		allow_process_mods = true
		allow_storage_mods = true
		print_name = "Virtual Machine %s" % [
			vm_host_controller.hardware_address, 
		]

	if is_device_host:
		node2d_parent = get_parent()
	elif get_parent() is LogicControllerUser:
		assert (get_parent().get_parent() is LCUOutlet)
		node2d_parent = get_parent().get_parent()
	else:

		node2d_parent = null

	var _spawn_and_delta_cfg = [true, false, true]
	if has_node(^"Modules/MultiplayerSynchronizer"):
		mpsync.replication_config = SceneReplicationConfig.new()
		MultiplayerUtils.update_replication_config(mpsync, {
			^".:os_running": _spawn_and_delta_cfg, 
			^".:use_stack": _spawn_and_delta_cfg, 
			^".:san_reserved_storage": _spawn_and_delta_cfg, 
			^".:peripherals": _spawn_and_delta_cfg, 
			^".:up_timestamp": _spawn_and_delta_cfg, 



			^".:print_name": _spawn_and_delta_cfg, 


			^"Modules/NetworkControl:_hardware_address": _spawn_and_delta_cfg, 
			^"Modules/NetworkControl:network_address": _spawn_and_delta_cfg, 
			^"Modules/NetworkControl:designated_dns_servers": _spawn_and_delta_cfg, 
			^"Modules/NetworkControl:dhcp_enabled": _spawn_and_delta_cfg, 
			^"Modules/NetworkControl:etc_hosts": _spawn_and_delta_cfg, 

			^"Modules/NetworkControl:port_cfg": _spawn_and_delta_cfg, 
			^"Modules/NetworkControl:port_met": _spawn_and_delta_cfg, 
			^"Modules/NetworkControl:netw_priority": _spawn_and_delta_cfg, 
			^"Modules/NetworkControl:stp_state": _spawn_and_delta_cfg, 

			^"Modules/NetworkControl:mbox_cfg": _spawn_and_delta_cfg, 

			^"Modules/NetworkControl:timeout_s": _spawn_and_delta_cfg, 

			^"Modules/NetworkControl:dhcp_period_s": _spawn_and_delta_cfg, 

			^"Modules/RouteControl:routing_table": _spawn_and_delta_cfg, 
			^"Modules/RouteControl:default_route_port_id": _spawn_and_delta_cfg, 
			^"Modules/RouteControl:broadcast_forwarding": _spawn_and_delta_cfg, 

			^"Modules/RouteControl:rip_advertise_paths": _spawn_and_delta_cfg, 
			^"Modules/RouteControl:rip_enabled": _spawn_and_delta_cfg, 
			^"Modules/RouteControl:rip_suppress_entries": _spawn_and_delta_cfg, 
			^"Modules/RouteControl:port_groups": _spawn_and_delta_cfg, 

			^"Modules/FirewallControl:firewall_table": _spawn_and_delta_cfg, 
			^"Modules/FirewallControl:default_firewall_policy_allows": _spawn_and_delta_cfg, 

			^"Modules/DHCPControl:option_dns": _spawn_and_delta_cfg, 
			^"Modules/DHCPControl:option_prefix": _spawn_and_delta_cfg, 
			^"Modules/DHCPControl:option_nwaddr_bind": _spawn_and_delta_cfg, 

			^"Modules/DHCPControl:option_lease_s": _spawn_and_delta_cfg, 

			^"Modules/FileSystemControl:files": _spawn_and_delta_cfg, 

			^"Modules/VLANControl:vlan_port_tags": _spawn_and_delta_cfg, 

			^"Modules/VLANControl:subif_cfg": _spawn_and_delta_cfg, 
			^"Modules/PacketControl:nbw_consumed_this_tick": _spawn_and_delta_cfg, 
			^"Modules/PacketControl:vmconnect_portmap": _spawn_and_delta_cfg, 
		})

		mpsync.delta_synchronized.connect(_client_delta_synced)







	if has_node(^"Modules/MultiplayerSynchronizer2"):
		mpsy2.replication_config = SceneReplicationConfig.new()
		MultiplayerUtils.update_replication_config(mpsy2, {

			^".:nbw_wasted_last_tick": _spawn_and_delta_cfg, 
			^".:installed_nbw": _spawn_and_delta_cfg, 
			^".:current_load": _spawn_and_delta_cfg, 
		})

	tick_timer.wait_time = (default_tick_period / CurrentSession.game_world.time_mult)
	var _sv_control = SaveController.add_save_controller(self, 
	)

	if multiplayer.is_server():
		if CurrentSession.loaded_from_save:









			tick_timer.paused = true
	else:




		pass








var hardware_address: String:
	get:
		return networkctl.hardware_address
	set(_nv):
		assert (false, "must set value on module, not on controller")

var network_address: String:
	get:
		return networkctl.network_address
	set(_nv):
		assert (false, "must set value on module, not on controller")

var is_remote_debugger: bool:
	get:
		return test_modifier_presence(Program.ControllerModifiers.ALLOW_REMOTE_DEBUGGING)

var is_network_switch: bool:
	get:
		return test_modifier_presence(Program.ControllerModifiers.ALLOW_PACKET_SWITCHING)

var is_network_router: bool:
	get:
		return test_modifier_presence(Program.ControllerModifiers.ALLOW_PACKET_ROUTING)

var is_network_middlebox: bool:
	get:
		return test_modifier_presence(Program.ControllerModifiers.ALLOW_PACKET_TRANSLATION)

var is_hardware_nlb: bool
var is_network_lb: bool:
	get:
		return is_hardware_nlb or test_modifier_presence(Program.ControllerModifiers.ALLOW_TRAFFIC_SPLITTING)

var is_ha_enabled: bool:
	get:
		return test_modifier_presence(Program.ControllerModifiers.ALLOW_HIGH_AVAILABILITY_SETUP)

var is_vlan_enabled: bool:
	get:
		return test_modifier_presence(Program.ControllerModifiers.ALLOW_VLAN_TAGGING)

var is_stp_enabled: bool:
	get:
		return test_modifier_presence(Program.ControllerModifiers.ALLOW_STP_PORT_CONTROL)

var is_dns_server: bool:
	get:
		return test_modifier_presence(Program.ControllerModifiers.ALLOW_DOMAIN_QUERYING)

var is_dhcp_server: bool:
	get:
		return test_modifier_presence(Program.ControllerModifiers.ALLOW_REMOTE_HOST_CONFIGURATION)

var is_network_tap: bool:
	get:
		return test_modifier_presence(Program.ControllerModifiers.ALLOW_PACKET_INSPECTION)

var is_network_filter: bool:
	get:
		return test_modifier_presence(Program.ControllerModifiers.ALLOW_PACKET_FILTERING)





var installed_programs: Array[Program]:
	get:
		var ip: Array[Program] = []
		for prg in get_children():
			if prg is Program:
				ip.append(prg)
		return ip


var running_programs: Array[Program]
var live_programs: Array[Program]:
	get:
		var a: Array[Program] = []
		for p in running_programs:
			if is_instance_valid(p) and p.is_running:
				a.append(p)
			else:

				running_programs.erase(p)
		return a

var network_ports: Dictionary[String, LogicControllerSocket]
var os_running: bool = false



var san_reserved_storage: int = 0

var free_storage: int:
	get:
		return total_storage_capacity - used_storage

var total_storage_capacity: int:
	get:
		return installed_sto + extended_storage

var extended_storage: int:
	get:
		var tot: int = 0
		for pernp in peripherals:
			var per: Node = get_node(pernp)
			if "available_sto" in per:
				tot += per.available_sto
			else:
				pass



		for prg in installed_programs:
			if "granted_capacity" in prg and prg.is_running:
				tot += prg.granted_capacity

		return tot

var total_gpu_capacity: int:
	get:
		return installed_gpu + extended_gpu

var extended_gpu: int:
	get:
		var tot: int = 0
		for pernp in peripherals:
			var per: Node = get_node(pernp)
			if per is RemovableGPUCard:
				tot += per.available_gpu
		return tot

var used_storage: int:
	get:





		return filesysctl.total_used_size + san_reserved_storage

var free_memory: int:
	get:
		return installed_mem - used_memory

var used_memory: int:
	get:
		var out = 0
		for prg in installed_programs:
			if prg.is_running:
				out += prg.stack_size
		return out

var cpu_load: int:
	get:
		var out = 0
		for prg in installed_programs:
			if prg.is_running:
				out += prg.cpu_load
		return out

var gpu_load: int:
	get:
		var out = 0
		for prg in installed_programs:
			if prg.is_running:
				out += prg.gpu_load
		return out

var wasted_nbw: int = 0
var free_nbw: int:
	set(val):
		assert (false)
	get:
		if is_user_host:


			return 65535
		return max(0, installed_nbw - packetctl.nbw_consumed_this_tick - wasted_nbw)

var nbw_wasted_last_tick: int
var nbw_used_last_tick: int

func _calculate_nbw_from_history(_histlist_to_calculate_from) -> int:
	var totbw: int = 0
	for trvhist in _histlist_to_calculate_from:
		totbw += trvhist[TraversalHistory.TRAFFIC_WEIGHT]
	return totbw

func wipe_all_data():
	assert (multiplayer.is_server(), "bug")
	use_stack.clear()
	networkctl.reset_all()
	routectl.reset_all()
	firewallctl.reset_all()
	dhcpctl.reset_all()
	filesysctl.clear_user_files()
	vlanctl.clear_all_tags()
	if allow_storage_mods:

		for i in installed_programs:
			uninstall_program(i.release_name, true)
	else:
		for i in installed_programs:
			if i is UseStorage:
				i.stored_use_stack.clear()

	await get_tree().process_frame
	if is_instance_valid(self):
		refresh_all(true)
		clear_port_stats()
		use_stack.clear()
		traversal_history = []
	else:
		push_warning("bug - wipealldata on freed lgctl")

func wipe_replaceable_data():
	assert (multiplayer.is_server(), "bug")
	use_stack.clear()


	var disk_claimed: Dictionary = {}
	for pernp in peripherals:
		var per = get_node_or_null(pernp)
		if per is RemovableStorageDevice:
			for fk in per.claims:
				disk_claimed[fk] = true




	var etchost_claimed: bool = FileSystemControlModule.DNS_ZONE_FILE in disk_claimed
	var etchost_saved: String = networkctl.get_etchost_str() if etchost_claimed else ""
	networkctl.reset_all()
	if etchost_claimed:
		networkctl.set_etchost_with_configstr(etchost_saved)
	if FileSystemControlModule.ROUTER_CONF_FILE not in disk_claimed:
		routectl.reset_all()
	if FileSystemControlModule.FW_CONF_FILE not in disk_claimed:
		firewallctl.reset_all()
	if FileSystemControlModule.DHCPD_CONF_FILE not in disk_claimed:
		dhcpctl.reset_all()
	filesysctl.clear_replaceable_files()
	if FileSystemControlModule.VLAN_CONF_FILE not in disk_claimed:
		vlanctl.clear_all_tags()
	if allow_storage_mods:
		for i in installed_programs:


			if "san_lun_table" in i:
				continue
			if _program_claimed_by_disk(i, disk_claimed):
				continue
			uninstall_program(i.release_name, true)
	else:
		for i in installed_programs:
			if i is UseStorage:
				i.stored_use_stack.clear()

	await get_tree().process_frame
	if is_instance_valid(self):
		refresh_all(true)
		clear_port_stats()
		use_stack.clear()
		traversal_history = []
	else:
		push_warning("bug - wipereplaceable on freed lgctl")


func _program_claimed_by_disk(p: Program, disk_claimed: Dictionary) -> bool:
	if "/bin/%s" % [p.release_name] in disk_claimed:
		return true
	if Program.ControllerModifiers.ALLOW_PACKET_ROUTING in p.modifiers\
	and FileSystemControlModule.ROUTER_CONF_FILE in disk_claimed:
		return true
	if Program.ControllerModifiers.ALLOW_REMOTE_HOST_CONFIGURATION in p.modifiers\
	and FileSystemControlModule.DHCPD_CONF_FILE in disk_claimed:
		return true
	if Program.ControllerModifiers.ALLOW_PACKET_FILTERING in p.modifiers\
	and FileSystemControlModule.FW_CONF_FILE in disk_claimed:
		return true
	if Program.ControllerModifiers.ALLOW_DOMAIN_QUERYING in p.modifiers\
	and FileSystemControlModule.DNS_ZONE_FILE in disk_claimed:
		return true
	if Program.ControllerModifiers.ALLOW_VLAN_TAGGING in p.modifiers\
	and FileSystemControlModule.VLAN_CONF_FILE in disk_claimed:
		return true
	if Program.ControllerModifiers.ALLOW_PACKET_TRANSLATION in p.modifiers\
	and FileSystemControlModule.MBOX_CONF_FILE in disk_claimed:
		return true
	return false

func reboot_os():
	shutdown_os()
	boot_os()

func _on_save_export(save_obj):

	save_obj["use_stack"] = use_stack
	save_obj["peripherals"] = peripherals
	save_obj["suspended"] = not power.manifest_intent
	save_obj["os_running"] = os_running


	networkctl.handle_save(save_obj)


	routectl.handle_save(save_obj)


	firewallctl.handle_save(save_obj)


	dhcpctl.handle_save(save_obj)


	filesysctl.handle_save(save_obj)


	vlanctl.handle_save(save_obj)
	save_obj["rwn_mod_state"] = rwn_state.to_dict()

func _on_save_import(save_obj):


	networkctl.handle_load(save_obj)
	IdentifierRegistry.reserve_netaddress(
		networkctl.network_address, 
		networkctl.hardware_address, 
	)

	if save_obj["use_stack"] is Dictionary:
		use_stack = save_obj["use_stack"]

	if save_obj.get("suspended", false):
		power.off()
		shutdown_os()

	routectl.handle_load(save_obj)
	firewallctl.handle_load(save_obj)
	dhcpctl.handle_load(save_obj)

	filesysctl.handle_load(save_obj)
	vlanctl.handle_load(save_obj)
	if save_obj is Dictionary and save_obj.get("rwn_mod_state") is Dictionary:
		rwn_state.from_dict(save_obj["rwn_mod_state"])

	for per_np in save_obj["peripherals"]:
		if NodePath(per_np) in initialize_peripherals:

			continue

		add_peripheral.call_deferred(per_np)

	os_running = save_obj.get("os_running", false)
	tick_timer.paused = false

func autoconfigure_specs_based_on_installs():
	if not skip_autoconfig_cpu:
		installed_cpu = 0
	installed_mem = 0
	installed_sto = 0
	if not skip_autoconfig_cpu:
		installed_gpu = 0
	var count = 0
	for c in installed_programs:
		if c is Program:

			auto_configured_programs.append(c.scene_file_path)

			if not skip_autoconfig_cpu:
				installed_cpu += c.cpu_load
				installed_gpu += c.gpu_load
			installed_mem += c.stack_size
			installed_sto += c.install_size
			if c.release_name.is_empty():
				c.release_name = "autoconfig_program_%d" % [count]
			count += 1

	if not skip_autoconfig_cpu:
		installed_cpu += auto_config_additional_cpu
	installed_sto += auto_config_additional_sto
	installed_mem += auto_config_additional_mem

func _ready():
	if str(get_path()).contains("SubViewport"):
		queue_free()
		return

	super ()

	$Modules / MultiplayerSpawner.spawn_path = get_path()

	if force_autoconfig:

		autoconfigure_specs_based_on_installs()

	if not is_user_host:
		for c in get_children():
			if c is Program:

				if multiplayer.is_server():
					if CurrentSession.loaded_from_save\
					and not CurrentSession.is_save_state_loaded:

						pass
					else:


						var rfx = load(c.scene_file_path).instantiate()
						add_child(rfx, true)
						rfx.install()

				remove_child(c)
				c.owner = null
				c.queue_free()

	if not CurrentSession.is_save_state_loaded:
		await CurrentSession.save_stated_loaded

	for p in ports:
		assert (p is LogicControllerSocket or p is PeripheralSocket, "unsupported socket type for LogicController: %s" % [p.get_path()])
		if p is LogicControllerSocket and routectl.default_route_port_id.is_empty():
			routectl.default_route_port_id = p.port_id
			break

	for ip in initialize_peripherals:
		add_peripheral.call_deferred(ip, false)


	_ensure_legal_state()

	if installed_nbw < 1 and not (is_user_host) and multiplayer.is_server():


		if not CurrentSession.loaded_from_save:
			push_warning("device logic controller %s has zero installed_nbw" % [get_path()])

	if is_virtual:

		pass
	else:

		if power.manifest_intent:
			power.on()
		else:
			pass

	_end_of_ready = true

var _end_of_ready: bool = false

@rpc("any_peer", "call_remote", "reliable")
func install_program(
	prg_path: String, 
	bypass_restrictions: bool = false, 
	modify_cpu_abs: int = -1, 
	modify_mem_abs: int = -1, 
	modify_sto_abs: int = -1, 

	modify_gpu_abs: int = -1, 
	modify_rel_nm: String = "", 
	extra_install_opts = null, 
) -> Array:
	if not prg_path.begins_with(FIXED_PROGSFP_BASE):
		prg_path = FIXED_PROGSFP_BASE + prg_path
	var prg: Program = load(prg_path).instantiate()

	if modify_cpu_abs >= 0:
		prg.cpu_load = modify_cpu_abs
	if modify_mem_abs >= 0:
		prg.stack_size = modify_mem_abs
	if modify_sto_abs >= 0:
		prg.code_size = modify_sto_abs

	if modify_gpu_abs >= 0:
		prg.gpu_load = modify_gpu_abs
	if not modify_rel_nm.is_empty():
		prg.release_name = modify_rel_nm

	assert (prg is Program, "%s tried to install a %s, which is not a Program" % [name, prg.name])


	var _config_credit: int = filesysctl.precredited_existing_configs(prg.modifiers)
	var install_cost: int = maxi(prg.install_size - _config_credit, 0)
	if install_cost > free_storage:
		return [
			false, tr("insufficient storage ({required}/{available}) to install '{prog}' on {dev}.").format({
				required = prg.install_size, 
				available = free_storage, 
				prog = prg.release_name, 
				dev = hardware_address
			})
		]

	if prg.cpu_load > installed_cpu:
		return [
			false, tr("insufficient total CPU ({prg_cpu_load}/{total_cpu}) on {dev}.").format({
				prg_cpu_load = prg.cpu_load, 
				total_cpu = installed_cpu, 
				dev = hardware_address, 
			})
		]










	for p in installed_programs:
		if p is Program:
			var _already_installed: bool = false

			if prg_path in [
				"res://scenes/graph_network_simulation/programs/early_access/misc/vmbase.tscn", 
				"res://scenes/graph_network_simulation/programs/early_access/misc/botbase.tscn", 
			]:

				if p.release_name == prg.release_name:
					_already_installed = true
			else:

				if p.scene_file_path == prg_path:
					_already_installed = true

			if _already_installed:
				return [
					false, tr("'{prog}' already installed on {dev}.").format({
						prog = prg.release_name, dev = hardware_address
					})
				]

	if allow_storage_mods or bypass_restrictions:
		if multiplayer.is_server():
			add_child(prg, true)
			prg.install(extra_install_opts)
			_ensure_install_release_names_legal()

			if CurrentSession.game_world.play_options.program_autostart:
				run_installed_program(prg.release_name, true)

		else:






			install_program.rpc_id(1, prg_path, bypass_restrictions, 
			modify_cpu_abs, modify_mem_abs, modify_sto_abs, modify_gpu_abs, modify_rel_nm, 
			extra_install_opts)

		var result = [
			true, tr("'{prog}' installed successfully on {dev}.").format({
				prog = prg.release_name, 
				dev = hardware_address, 
			})
		]

		if bypass_restrictions:
			result[1] += " (%s)" % [tr("bypassed")]

		return result

	push_warning("permission denied installing program %s" % [prg_path])
	return [false, tr("permission denied.")]

func get_installed_program(release_name: String) -> Program:
	for p in installed_programs:
		if p is Program and p.release_name == release_name:
			return p
	return null

@rpc("any_peer", "call_remote", "reliable")
func run_installed_program(
	release_name: String, 
	bypass_restrictions: bool = false, 
):

	var prg = get_installed_program(release_name)
	if prg == null:
		return [
			false, tr("program '{prog}' not installed on {dev}.").format({
				prog = release_name, 
				dev = hardware_address, 
			})
		]

	if prg.stack_size > free_memory:
		return [
			false, tr("insufficient memory ({required}/{available}) to start '{prog}' on {dev}.").format({
				required = prg.stack_size, 
				available = free_memory, 
				prog = release_name, 
				dev = hardware_address, 
			})
		]

	if allow_storage_mods or bypass_restrictions:
		if multiplayer.is_server():
			prg.start()
		else:


			run_installed_program.rpc_id(1, release_name, bypass_restrictions)

		var result = [
			true, tr("'{prog}' started on {dev}.").format({
				prog = release_name, 
				dev = hardware_address, 
			})
		]
		if bypass_restrictions:
			result[1] += " (%s)" % [tr("bypassed")]
		return result

	push_warning("permission denied starting program %s" % [release_name])
	return [false, tr("permission denied.")]

@rpc("any_peer", "call_remote", "reliable")
func halt_running_process(
	release_name: String, 
	bypass_restrictions: bool = false, 
):
	var prg: Program = get_installed_program(release_name)
	if prg == null:
		return [
			false, tr("program '{prog}' not installed on {dev}.").format({
				prog = release_name, 
				dev = hardware_address, 
			})
		]

	if not prg.is_running:
		return [
			false, tr("program '{prog}' not running on {dev}.").format({
				prog = release_name, 
				dev = hardware_address, 
			})
		]

	if allow_storage_mods or bypass_restrictions:
		if multiplayer.is_server():
			prg.stop()
			assert ( not prg.is_running)
		else:
			halt_running_process.rpc_id(1, release_name, bypass_restrictions)

		var result = [
			true, tr("process '{prog}' stopped on {dev}.").format({
				prog = prg.release_name, dev = hardware_address
			})
		]
		if bypass_restrictions:
			result[1] += " (%s)" % [tr("bypassed")]
		return result


	return [false, tr("permission denied.")]

@rpc("any_peer", "call_local", "reliable")
func remove_program(prog_path: NodePath):
	var prg = get_node(prog_path)
	prg.uninstall()
	remove_child(prg)
	prg.queue_free()

func uninstall_program(
	release_name: String, 
	bypass_restrictions: bool = false, 
):
	if allow_storage_mods or bypass_restrictions:
		var result
		if release_name in ["*"]:

			if len(installed_programs) > 0:
				var uplist = []
				for iprg in installed_programs:
					remove_program.rpc(iprg.get_path())
					uplist.append(iprg.release_name)

				result = [
					true, tr("programs {prog} successfully uninstalled on {dev}.").format({
						prog = ", ".join(uplist), 
						dev = hardware_address, 
					})
				]
			else:
				result = [
					false, tr("no programs installed on {dev}.").format({
						dev = hardware_address, 
					})
				]

		else:
			var prg = get_installed_program(release_name)
			if prg == null:
				return [
					false, tr("program '{prog}' not installed on {dev}.").format({
						prog = release_name, 
						dev = hardware_address, 
					})
				]

			remove_program.rpc(prg.get_path())

			result = [
				true, tr("program '{prog}' successfully uninstalled on {dev}.").format({
					prog = release_name, 
					dev = hardware_address, 
				})
			]

		if bypass_restrictions:
			result[1] += " (%s)" % [tr("bypassed")]

		return result
	else:
		return [false, tr("permission denied.")]

func start_all_programs():
	for i in installed_programs:
		if i.release_name.is_empty():
			push_warning("bad release_name on program %s" % [i.get_path()])







		run_installed_program(i.release_name, true)







func add_peripheral(per, install_callback: bool = true):
	var per_np = NodeUtils.get_node_path(per)
	if not multiplayer.is_server():
		add_peripheral_at.rpc_id(1, per_np, install_callback)
		return
	add_peripheral_at(per_np, install_callback)

@rpc("any_peer", "call_remote", "reliable")
func add_peripheral_at(per_np: NodePath, install_callback: bool = true):
	if not multiplayer.is_server():
		return

	if not per_np in peripherals:
		peripherals.append(per_np)

		if install_callback:
			assert (has_node(per_np), "invalid peripheral nodepath %s" % [per_np])
			var per_node: Node = get_node(per_np)

			if per_node is PeripheralPlug:
				per_node.install()

func remove_peripheral(per):
	var per_np = NodeUtils.get_node_path(per)
	if not multiplayer.is_server():
		remove_peripheral_at.rpc_id(1, per_np)
		return
	remove_peripheral_at(per_np)

@rpc("any_peer", "call_remote", "reliable")
func remove_peripheral_at(per_np: NodePath):
	if not multiplayer.is_server():
		return

	if per_np in peripherals:
		var per_node: Node = get_node(per_np)
		if per_node is PeripheralPlug:
			per_node.uninstall()

		peripherals.erase(per_np)

	enforce_storage_limit()





	_ensure_legal_state()


func enforce_storage_limit():
	if not is_inside_tree():

		return





	if not multiplayer.is_server():
		return

	for p in installed_programs:
		if p.has_method("reconcile_reservation"):
			p.reconcile_reservation()

	while free_storage < 0:
		var ordinary: Array = []
		var san_targets: Array = []
		for p in installed_programs:
			if "granted_capacity" in p:
				continue
			elif "san_lun_table" in p:
				san_targets.append(p)
			else:
				ordinary.append(p)


		var candidates: Array = ordinary if not ordinary.is_empty() else san_targets
		var biggest_program = null
		for p in candidates:
			if biggest_program == null or p.install_size > biggest_program.install_size:
				biggest_program = p

		if biggest_program != null:

			uninstall_program(biggest_program.release_name, true)
		elif not filesysctl.files.is_empty():

			filesysctl.clear_user_files()
		else:
			push_warning("cannot satisfy storage limit on %s, %d over" % [get_path(), - free_storage])
			break

func reset():
	if not multiplayer.is_server():

		return


	refresh_all(true)
	for prg in installed_programs:

		prg.stop()

	if networkctl.is_dhcp_enabled:
		if not network_address.is_empty():
			print("[netaddr] %s losing nwaddr due to power down with dhcp enabled" % [hardware_address])


		networkctl.set_network_address("")

	use_stack.clear()
	packetctl.stop()
	networkctl.os_shutdown()
	traversal_history = []
	current_load = 0

@rpc("authority", "call_remote", "reliable")
func client_update_last_tick_usage(new_nbw_used: int, new_nbw_wasted: int):
	nbw_used_last_tick = new_nbw_used
	nbw_wasted_last_tick = new_nbw_wasted

func _rotate_traversal_history():
	var _slice_idx: int = 0
	for h in traversal_history:
		if h[TraversalHistory.HIST_TTL] > 0:

			h[TraversalHistory.HIST_TTL] -= 1
		else:

			_slice_idx += 1

	if _slice_idx > 0:
		traversal_history = traversal_history.slice(_slice_idx)

func refresh_all(reset_schidx: bool = false):
	assert (multiplayer.is_server())
	if reset_schidx:
		scheduler_idx = 0
	wasted_cycles = 0
	_free_cpu = installed_cpu
	_free_gpu = total_gpu_capacity
	_rotate_traversal_history()

	nbw_wasted_last_tick = wasted_nbw
	nbw_used_last_tick = packetctl.nbw_consumed_this_tick
	wasted_nbw = 0
	client_update_last_tick_usage.rpc(nbw_used_last_tick, nbw_wasted_last_tick)

	packetctl.refresh()

	refreshed.emit()
	networkctl.try_schedule_dhcp_request()
	routectl.refresh()

func clear_port_stats():
	for p in network_ports.values():
		p.reset_netw_stats()

func _test_power_race_condition():

	if power_controller != null:


		return not power_controller.first_power_event_occurred



	return not _end_of_ready

func _on_power_manifest_restored():
	boot_os()

func boot_os():

	if not CurrentSession.is_save_state_loaded:
		await CurrentSession.save_stated_loaded

	var os_p_st: bool = os_running

	os_running = true
	packetctl.on_os_boot()
	if power_controller != null:

		power_controller.sus_enabled = true

	if not multiplayer.is_server():
		return

	if auto_cycle_enabled:
		tick_timer.paused = false
		tick_timer.start()

	if not os_p_st:
		_actual_boot_os()

func _actual_boot_os():




	up_timestamp = CurrentSession.game_world.engine_tsms_since_base
	os_started.emit()

	if not allow_process_mods:

		start_all_programs()
	elif CurrentSession.game_world.play_options.program_autostart:
		start_all_programs()

	networkctl.os_startup()
	routectl.reset()
	packetctl.reset()

	for per_np in peripherals:
		var per_node: Node = get_node(per_np)
		if per_node is PeripheralPlug:
			per_node.boot_peripheral()

func _on_power_manifest_lost():
	shutdown_os()

func shutdown_os():



	os_running = false
	packetctl.clk_timer.stop()
	if power_controller != null:

		power_controller.sus_enabled = false

	tick_timer.stop()
	os_stopped.emit()

	if multiplayer.is_server():
		reset()

func _on_timer_timeout():
	if auto_cycle_enabled:
		run_cycle()
	else:
		tick_timer.stop()

func run_cycle():

	if not multiplayer.is_server():

		return
	elif not os_running or not power.manifest_intent:

		shutdown_os()
		return

	refresh_all()
	current_load = power_load

	var _rprogs: Array[Program] = running_programs.duplicate()
	var _rplen: int = len(_rprogs)
	if _rplen < 1:

		wasted_cycles = installed_cpu
		return

	var _free_mem_this_cycle: int = installed_mem

	for runid in range(_rplen):
		var prog: Program = _rprogs[(runid + scheduler_idx) % _rplen]
		if not is_instance_valid(prog):

			running_programs.erase(prog)
			continue

		if prog.cpu_load > _free_cpu:

			_free_cpu -= 1
			wasted_cycles += 1
			continue

		if prog.stack_size > _free_mem_this_cycle:

			_free_cpu -= 1
			wasted_cycles += 1
			prog.stop()
			continue

		if prog.gpu_load > _free_gpu:
			continue


		prog.tick()
		_free_cpu -= prog.cpu_load
		_free_mem_this_cycle -= prog.stack_size
		_free_gpu -= prog.gpu_load


	scheduler_idx = (scheduler_idx + 1) % _rplen
	cpu_cycled.emit()

func default_traversal_rule(_context, _from_node, _from_port, _current_depth) -> bool:
	assert (false, "this should not be called")
	return false


func debug_monitor_callback():
	var dbgs = "logctl (%s)\n" %\
	[get_path()]
	dbgs += "os=%s hwa=%s nwa=%s\n" %\
	[os_running, hardware_address, network_address]
	dbgs += "inmemp=%s storedp=%s\n" %\
	[len(live_programs), len(installed_programs)]
	dbgs += "icpu=%d imem=%d isto=%d igpu=%d(+%d) inbw=%d\n" %\
	[installed_cpu, installed_mem, installed_sto, installed_gpu, extended_gpu, installed_nbw]
	dbgs += "ugpu=%d\n" % [gpu_load]
	dbgs += "fmem=%d fsto=%d fnbw=%d / wnbw=%d\n" %\
	[free_memory, free_storage, free_nbw, wasted_nbw]
	dbgs += "(last) wcpu=%d unbw=%d wnbw=%d\n" % [wasted_cycles, nbw_used_last_tick, nbw_wasted_last_tick]
	if power.controller != null:
		dbgs += "pwr controller: %s\n" % [power.controller.get_path()]
	else:
		dbgs += "pwr controller: null\n"
	dbgs += "pow=%s intent=%s can_manifest=%s load=%d\n" %\
	[power.is_powered, power.manifest_intent, power.can_manifest, current_load]

	var _instids = []




	_instids.clear()
	for a in installed_programs:
		_instids.append(a.release_name)
	dbgs += "installed: [%s]\n" % [",".join(_instids)]







	dbgs += "tick timer/tick period: %1.3f/%1.3f\n" % [tick_timer.time_left, tick_timer.wait_time]
	if len(live_programs) > 0:
		dbgs += "running process #%d\n" % [scheduler_idx]
	else:
		dbgs += "no process running\n"
	for prg in live_programs:
		var eeeeextra: String = ""
		if prg is TraversalBase:
			eeeeextra = prg.traffic_class
		else:
			eeeeextra = "."
		dbgs += "n=%s c=%d s=%d m=%d %s\n" % [
			prg.release_name, 
			prg.cpu_load, 
			prg.install_size, 
			prg.stack_size, 
			eeeeextra
		]

	dbgs += "usestack:\n"
	for k in use_stack:
		dbgs += "%s - %s\n" % [k, use_stack[k]]
	dbgs += "\n"

	dbgs += "dhcptim=%.1f\n" % [networkctl.dhcp_timer.time_left]
	dbgs += "\n"

	dbgs += "portcfg=%s" % [networkctl.port_cfg]
	dbgs += "\n"

	dbgs += "\ntraversal (%d):\n" % [traversal_history.size()]
	for h in traversal_history:
		var _src = get_node_or_null(h[TraversalHistory.SRC_NODE_PATH])
		var _da = h[TraversalHistory.DST_LADDR]
		var _extra = h[TraversalHistory.ADDITIONAL_FLAGS]
		dbgs += "[%d] in=%s src=%s dst=%s %s%s\n" % [
			h[TraversalHistory.HIST_TTL], 
			h[TraversalHistory.PORT_ID], 
			_src.nw_or_hw_addr if is_instance_valid(_src) else "?", 
			_da if not _da.is_empty() else "broadcast", 
			h[TraversalHistory.TRAFFIC_CLASS], 
			" DROP" if _extra.dropped else "", 
		]

	return dbgs




func remove_table_entry(re: String, tt: LogicController.TableType):
	match tt:
		TableType.ROUTING:
			routectl.remove_route(re)
		TableType.FIREWALL:
			firewallctl.remove_rule(re)

func clear_table(tt: LogicController.TableType):
	match tt:
		TableType.ROUTING:
			routectl.clear_route_table()
		TableType.FIREWALL:
			firewallctl.clear_fw_table()


func init_traversal_ctx(traffic_class, request_data = "-") -> TraversalContext:
	return TraversalContext.new(self, traffic_class, request_data)

func has_hardware_address(hwaddr: String) -> bool:
	return LogicAddress.is_equivalent_addr(hardware_address, hwaddr)

func has_network_address(nwaddr: String) -> bool:
	return LogicAddress.is_equivalent_addr(network_address, nwaddr)

var _rphash: int = 0
var pmodset: Array = []
func test_modifier_presence(
	ctlmod: Program.ControllerModifiers
) -> bool:
	if hash(running_programs) != _rphash:
		pmodset = []
		for prg in running_programs:
			pmodset.append_array(prg.modifiers)
		_rphash = hash(running_programs)

	return ctlmod in pmodset

func has_logical_address(addr: String) -> bool:
	if has_hardware_address(addr):
		return true

	var rwn_ip_int: int = RWN_IPv4Utils.ip_to_int(str(addr))
	if rwn_ip_int >= 0 and not RWN_RouterL3Engine.find_local_interface(rwn_state, rwn_ip_int).is_empty():
		return true

	if network_address.is_empty():

		return false


	return has_network_address(addr)

func has_network_port_id(port_id_or_num) -> bool:
	return port_id_or_num in network_ports

func _get_unique_neighbours():
	var uniq = []
	for ng in _neighbours.values():
		if not ng.os_running:

			continue

		if ng not in uniq:
			uniq.append(ng)

	return uniq


func _ensure_legal_state():
	if not is_virtual:

		if free_storage < 0:
			push_error("illegal controller %s state with negative free storage" % [get_path()])

		if free_memory < 0:
			push_error("illegal controller %s state with negative free memory" % [get_path()])

	_ensure_install_release_names_legal()

func _ensure_install_release_names_legal():
	var found_release_names: Array[String] = []
	for c in installed_programs:
		if c is Program:
			if c.release_name in found_release_names:
				push_error(
					"duplicate release_name '%s' installs on %s" %
					[c.release_name, get_path()]
				)
			found_release_names.push_back(c.release_name)

func push_to_use_stack(
	new_use: String, 
	count: int = 1
):
	if count <= 0:
		return

	if not use_stack.has(new_use):
		use_stack[new_use] = count
	else:
		use_stack[new_use] += count

func is_friend_class(obj):
	return obj is LogicController

var nw_or_hw_addr: String:
	get:
		if not networkctl.network_address.is_empty():
			return networkctl.network_address
		else:
			return networkctl.hardware_address



var system_messages: Dictionary

@rpc("authority", "call_remote", "unreliable")
func show_hint(msg: String):
	if not CurrentSession.game_world.play_options.see_error_hints_in_world:

		return
	elif node2d_parent == null:
		return

	var node_name: String = "hint_%s" % [hash(msg)]

	if node2d_parent.has_node(node_name):

		return

	var evl: Label = preload("res://scenes/ui/base/in_world_hints/in_world_eva_labels.tscn").instantiate()
	evl.name = node_name
	evl.text = msg
	evl.position.y = -10
	evl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	evl.add_theme_color_override(
		"font_color", Color(1, 0.1, 0.1, 1), 
	)
	node2d_parent.add_child(evl)
	evl.ensure_upright(node2d_parent.global_rotation)

	if multiplayer.is_server():
		show_hint.rpc(msg)

func restore_default_configs():
	for psfp in auto_configured_programs:
		install_program(psfp, true)

	for socket in network_ports.values():
		if socket.is_back_port:
			networkctl.port_cfg[socket.port_id] = NetworkControlModule.BACK_PORT

var is_user_host: bool:
	get:
		return get_parent() is LogicControllerUser

var is_link_host: bool:
	get:
		if get_parent() is TowerNetworkLink:
			return true
		elif is_device_host\
		and get_parent().device_hardware_class in [
			DeviceUnit.DeviceHardwareClass.MEDIA_LINE_SIMPLEX, 
			DeviceUnit.DeviceHardwareClass.MEDIA_LINE_DUPLEX, 
		]:
			return true
		else:
			return false

var is_device_host: bool:
	get:
		return get_parent() is DeviceUnit

var is_outlet_host: bool:
	get:
		return get_parent() is DeviceOutlet

const FIXED_PROGSFP_BASE: String = "res://scenes/graph_network_simulation/programs/"
var installed_program_sfps: Array:
	get:
		var a: Array = []
		for k in installed_programs:
			a.append(k.scene_file_path.trim_prefix(FIXED_PROGSFP_BASE))
		return a

var logicport_add_count: int = 0

func add_port(socket: Socket):
	super (socket)
	if socket is LogicControllerSocket:
		logicport_add_count += 1

		if not socket.is_inside_tree():
			socket.ready.connect(_on_socket_ready.bind(socket))
		else:
			_on_socket_ready(socket)

func _on_socket_ready(socket):
	if len(socket.port_id) < 1:
		socket.port_id_updated.connect(_do_add_port.bind(socket))
	else:
		_do_add_port(socket)

func _do_add_port(socket):
	assert (len(socket.port_id) > 0, "problem with port %s" % [socket.get_path()])
	network_ports[socket.port_id] = socket

	if socket.is_back_port:
		networkctl.port_cfg[socket.port_id] = NetworkControlModule.BACK_PORT

func remove_port(socket):
	super (socket)

	if socket is LogicControllerSocket:
		network_ports.erase(socket.port_id)
		networkctl.port_cfg.erase(socket.port_id)

var sorted_packet_processors: Array = []
func update_pkt_processors():
	sorted_packet_processors = running_programs.filter(
		func(x): return x.pkt_processing_priority >= 0
	)
	sorted_packet_processors.sort_custom(
		func(a, b): return a.pkt_processing_priority < b.pkt_processing_priority
	)

var universal_print_name: String:
	get:
		if not print_name.is_empty():
			return print_name

		var parent = get_parent()
		if parent is DeviceUnit:
			return parent.product_name
		elif parent is LogicControllerUser:
			return parent.username
		elif parent is DeviceOutlet:
			return parent.outlet_name
		elif parent is TowerNetworkLink:
			return parent.link_descript
		return "unknown"
