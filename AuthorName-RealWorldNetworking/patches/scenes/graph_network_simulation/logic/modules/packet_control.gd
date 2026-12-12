extends LogicControlModule
class_name PacketControlModule

const RWN_IPv4Utils = preload("res://rwn_mod/core/ipv4_utils.gd")

@onready var clk_timer: Timer = $Clock
const default_clock_period: float = 0.1
const MAX_PACKETS_PER_TICK: int = 2048

var packet_in_queue: Array[Dictionary]
var packet_out_queue: Dictionary[String, Array]

var nbw_consumed_this_tick: int = 0

var nwaddr_required_for_sending: bool = false
var local_dns_mapping: bool = false
var parent_controller: LogicController

var _pkt_history_counter: int = 0



var vmconnect_portmap: Dictionary = {}

var _pass_to_physical: Dictionary = {}
var _next_host_pass_num: int = 0

func add_vmconnect(physical_port_id: String, vm_release_name: String):
	if physical_port_id not in vmconnect_portmap:
		vmconnect_portmap[physical_port_id] = []
	if vm_release_name not in vmconnect_portmap[physical_port_id]:
		vmconnect_portmap[physical_port_id].append(vm_release_name)

func remove_vmconnect(physical_port_id: String, vm_release_name: String):
	if physical_port_id in vmconnect_portmap:
		vmconnect_portmap[physical_port_id].erase(vm_release_name)
		if vmconnect_portmap[physical_port_id].is_empty():
			vmconnect_portmap.erase(physical_port_id)

func remove_all_vmconnect_for_vm(vm_release_name: String):
	var to_erase: Array = []
	for phys_port_id in vmconnect_portmap:
		vmconnect_portmap[phys_port_id].erase(vm_release_name)
		if vmconnect_portmap[phys_port_id].is_empty():
			to_erase.append(phys_port_id)
	for k in to_erase:
		vmconnect_portmap.erase(k)

func get_vmconnect_ports_for_vm(vm_release_name: String) -> Array:
	var result: Array = []
	for phys_port_id in vmconnect_portmap:
		if vm_release_name in vmconnect_portmap[phys_port_id]:
			result.append(phys_port_id)
	return result

func is_bandwidth_exceeded() -> bool:
	if parent_controller.is_user_host:

		return false

	if CurrentSession.game_world.play_options.infinite_bandwidth_mode:

		return false

	return nbw_consumed_this_tick >= parent_controller.installed_nbw


func receive_packet(new_pkt: Dictionary) -> bool:


	if not parent_controller.os_running:

		new_pkt.root.offline_callback.call(parent_controller, new_pkt)
		return false

	if is_bandwidth_exceeded():


		_hint_pkt_drop(new_pkt)
		return false

	packet_in_queue.append(new_pkt)
	return true

func _start_clk_timer(start_par: float):

	clk_timer.start(start_par)
	pass

func _ready():
	if CurrentSession.game_world == null:
		queue_free()
		return


	clk_timer.one_shot = true
	packet_out_queue = {}
	packet_in_queue = []

	nwaddr_required_for_sending = CurrentSession.game_world.play_options.netaddr_required_for_requests
	local_dns_mapping = CurrentSession.game_world.play_options.local_dns_mapping
	parent_controller = get_parent().get_parent()

func copy_packet_to_out_queue(packet: Dictionary, port_id: String):
	put_packet_to_out_queue(packet.duplicate(), port_id)

func put_packet_to_out_queue(packet: Dictionary, port_id: String):
	if len(port_id) < 1:
		push_warning("bad packet put to port '%s' %s" % [port_id, packet])
		return

	if port_id in packet_out_queue:
		packet_out_queue[port_id].append(packet)
	else:
		packet_out_queue[port_id] = [packet]

func refresh():

	nbw_consumed_this_tick = 0

func stop():
	clk_timer.stop()
	packet_in_queue.clear()
	packet_out_queue.clear()
	refresh()

func on_os_boot():
	_start_clk_timer(default_clock_period)

func reset():
	refresh()
	_start_clk_timer(default_clock_period)

func _send_packet(
	tx_port: LogicControllerSocket, 
	rx_port: LogicControllerSocket, 
	rx_controller: LogicController, 
	packet: Dictionary, 
):
	if rx_controller.os_running:
		tx_port.network_activity(true, packet)
		rx_port.network_activity(false, packet)



	packet.curr_ingress_port_id = rx_port.port_id
	packet.curr_egress_port_id = tx_port.port_id
	packet.previous_controller = host_controller

	rx_controller.packetctl.receive_packet(packet)

func flush_out_queue():
	var port: LogicControllerSocket
	var opposite: LogicControllerSocket
	var opposite_controller: LogicController

	for port_id in packet_out_queue:
		if not parent_controller.has_network_port_id(port_id):

			push_warning("invalid port %s on %s" % [port_id, parent_controller.get_path()])
			continue

		if len(packet_out_queue[port_id]) < 1:

			continue

		port = parent_controller.network_ports[port_id]
		if not is_instance_valid(port):

			continue

		if port.disable_egress:

			continue

		opposite = port.opposite_socket
		if not is_instance_valid(opposite):

			continue

		if opposite.disable_ingress:

			continue

		opposite_controller = opposite.controller
		if opposite_controller == null:
			continue

		for pkt in packet_out_queue[port_id]:



















			_send_packet(port, opposite, opposite_controller, pkt)

	packet_out_queue.clear()

func _hint_pkt_drop(pkt: Dictionary):
	pkt.root.account_packet_drop_reason(tr("network overload"))
	parent_controller.show_hint(

		TranslationServer.translate("Network Overload!", "warning")
	)

func _on_clock_timeout() -> void :

	if not parent_controller.os_running:

		return

	flush_out_queue()
	var dfvar: float = MathUtils.get_detfloat_from_snum() * (default_clock_period)

	_start_clk_timer(
		(default_clock_period + dfvar) / CurrentSession.game_world.time_mult
	)


	if len(packet_in_queue) < 1:
		return

	var current_queue: Array[Dictionary] = packet_in_queue.duplicate()


	packet_in_queue.clear()

	var is_virtual_host: bool = parent_controller.is_virtual
	var virtswport_ids: Array = []
	virtswport_ids = parent_controller.network_ports.keys().filter(
		func(x): return x.begins_with("virt")
	)


	var _tick_pkt_count: int = 0
	for pkt in current_queue:
		_tick_pkt_count += 1
		if _tick_pkt_count > MAX_PACKETS_PER_TICK:
			_hint_pkt_drop(pkt)
			break

		if is_bandwidth_exceeded():


			_hint_pkt_drop(pkt)
			break

		if pkt.ttl <= 0:

			pkt.root.account_packet_drop_reason(tr("ttl expired"))
			continue


		pkt.ttl -= 1


		var thist_ref: Dictionary = {
			LogicController.TraversalHistory.SRC_NODE_PATH: pkt.src_controller_np, 
			LogicController.TraversalHistory.PORT_ID: pkt.curr_ingress_port_id, 
			LogicController.TraversalHistory.TRAFFIC_CLASS: pkt.traffic_class, 
			LogicController.TraversalHistory.TRAFFIC_WEIGHT: pkt.traffic_weight, 
			LogicController.TraversalHistory.REQUEST_DATA: pkt.request_data, 
			LogicController.TraversalHistory.DST_LADDR: pkt.dst_laddr, 
			LogicController.TraversalHistory.HIST_OFFSET: _pkt_history_counter, 
			LogicController.TraversalHistory.HIST_TTL: 3, 
			LogicController.TraversalHistory.ADDITIONAL_FLAGS: {

				"is_from_user": pkt.is_from_user, 
				"dropped": false, 
			}, 
		}
		parent_controller.traversal_history.append(thist_ref)
		_pkt_history_counter += 1


		if pkt.curr_ingress_port_id in vmconnect_portmap:
			var guest_pass_id: String = pkt.curr_ingress_port_id.replace("port", "pass")
			for vm_name in vmconnect_portmap[pkt.curr_ingress_port_id]:
				var vm_prog = parent_controller.get_installed_program(vm_name)
				if vm_prog != null and vm_prog.virtual_machine_controller != null:
					var copy: Dictionary = pkt.duplicate()
					copy.curr_ingress_port_id = guest_pass_id
					copy.previous_controller = parent_controller
					vm_prog.virtual_machine_controller.packetctl.receive_packet(copy)
			continue

		var _predrop: bool = false

		var _processed_pkt_on_this_hst: bool = false

		for prog in parent_controller.sorted_packet_processors:
			if not is_instance_valid(prog):
				continue

			var phdl = prog.process_network_packet(self, pkt)
			if phdl == Program.PacketHandling.DROP:

				_predrop = true
				thist_ref[LogicController.TraversalHistory.ADDITIONAL_FLAGS].dropped = true
				break

			elif phdl == Program.PacketHandling.PASS:



				_processed_pkt_on_this_hst = true

			elif phdl == Program.PacketHandling.NOOP:

				pass

		if _predrop:

			continue


		_tee_vmconnect(pkt)



		nbw_consumed_this_tick += pkt.traffic_weight
		pkt.root.total_bw_consumed += pkt.traffic_weight


		pkt.root.try_access_hopped_node(parent_controller, pkt)

		if is_pkt_for_self(pkt):

			continue

		if pkt.previous_controller == null and not _processed_pkt_on_this_hst:
			if parent_controller.has_rwn_ip_config():
				var rwn_dst_int: int = RWN_IPv4Utils.ip_to_int(str(pkt.get("dst_laddr", "")))
				if rwn_dst_int >= 0:
					var st = parent_controller.rwn_state
					var same_subnet: bool = false
					var gw_valid: bool = false
					for if_name in st.interfaces.keys():
						if not st.is_interface_effectively_up(if_name):
							continue
						var icfg: Dictionary = st.interfaces[if_name]
						if int(icfg.get("ip_int", 0)) == 0:
							continue
						if RWN_IPv4Utils.is_ip_in_subnet(rwn_dst_int, int(icfg["network_int"]), int(icfg["prefix"])):
							same_subnet = true
							break
						if st.gateway_int != 0 and RWN_IPv4Utils.is_ip_in_subnet(st.gateway_int, int(icfg["network_int"]), int(icfg["prefix"])):
							gw_valid = true
					if not same_subnet and not gw_valid:
						pkt.root.account_packet_drop_reason("Network Unreachable")
						continue
					pkt["rwn_vlan_id"] = 0

			for port_id in parent_controller.network_ports:
				copy_packet_to_out_queue(pkt, port_id)

		elif is_virtual_host:



			if not pkt.curr_ingress_port_id.begins_with("pass"):
				broadcast_pkt_as_hub(pkt)
		elif len(virtswport_ids) > 0 and not _processed_pkt_on_this_hst:

			if pkt.curr_ingress_port_id.begins_with("virt"):

				broadcast_pkt_as_hub(pkt)
			elif pkt.curr_ingress_port_id not in _pass_to_physical\
			and pkt.curr_ingress_port_id not in vmconnect_portmap:


				for port_id in virtswport_ids:
					copy_packet_to_out_queue(pkt, port_id)

func broadcast_pkt_as_hub(pkt):
	for port_id in parent_controller.network_ports:
		if port_id != pkt.curr_ingress_port_id:

			copy_packet_to_out_queue(pkt, port_id)

func _tee_vmconnect(pkt: Dictionary):

	if pkt.curr_ingress_port_id in _pass_to_physical:
		copy_packet_to_out_queue(pkt, _pass_to_physical[pkt.curr_ingress_port_id])

func is_pkt_for_self(packet: Dictionary) -> bool:
	if packet.dst_laddr.is_empty():

		return false

	return parent_controller.has_logical_address(packet.dst_laddr)
