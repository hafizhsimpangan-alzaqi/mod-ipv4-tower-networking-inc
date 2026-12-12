extends LogicControlModule
class_name PacketControlModule

const DHCP = preload("res://rwn_mod/core/dhcp_engine.gd")
const L3 = preload("res://rwn_mod/core/router_l3_engine.gd")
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

	parent_controller.rwn_state.expire_leases()
	flush_out_queue()
	var dfvar: float = MathUtils.get_detfloat_from_snum() * (default_clock_period)

	_start_clk_timer(
		(default_clock_period + dfvar) / CurrentSession.game_world.time_mult
	)


	_process_in_queue()

func _process_in_queue():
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


		if pkt.has("rwn_next_hop") or pkt.has("rwn_dhcp"):
			if not rwn_ingress(pkt):
				continue
		if pkt.has("rwn_next_hop"):
			pkt.rwn_l2_budget -= 1
			if pkt.rwn_l2_budget < 0:
				continue
		elif pkt.previous_controller != null or not parent_controller.has_rwn_ip_config() or RWN_IPv4Utils.ip_to_int(pkt.dst_laddr) < 0:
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


		if pkt.has("rwn_dhcp") or rwn_echo(pkt):
			continue
		pkt.root.try_access_hopped_node(parent_controller, pkt)

		if is_pkt_for_self(pkt):

			continue

		if pkt.previous_controller == null and not _processed_pkt_on_this_hst:
			if parent_controller.has_rwn_ip_config():
				var rwn_dst_int: int = RWN_IPv4Utils.ip_to_int(str(pkt.get("dst_laddr", "")))
				if rwn_dst_int >= 0:
					rwn_forward(pkt, true)
					continue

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


func rwn_send_dhcp(port: String, msg: Dictionary):
	var cfg = parent_controller.rwn_state.interfaces[port]
	var root = NetworkPacketRoot.new()
	root.src_controller = parent_controller
	root.src_hwaddr = parent_controller.hardware_address
	if parent_controller.is_inside_tree():
		root.src_controller_np = parent_controller.get_path()
	msg.get_or_add("hw", root.src_hwaddr)
	var tc = "udp/68" if msg.kind in [DHCP.OFFER, DHCP.ACK] else "udp/67"
	var frame = root.get_packet(tc, 1, msg.kind, "255.255.255.255")
	frame.rwn_dhcp = msg
	frame.rwn_vlan_id = cfg.vlan_id
	put_packet_to_out_queue(frame, cfg.parent if cfg.is_subinterface else port)


func rwn_ingress(pkt: Dictionary) -> bool:
	var state = parent_controller.rwn_state
	var port = str(pkt.curr_ingress_port_id)
	if pkt.rwn_vlan_id:
		port = state.get_subinterface_by_vlan(port, pkt.rwn_vlan_id)
	if pkt.has("rwn_dhcp"):
		if not state.interfaces.has(port):
			return true # Let a switch process the broadcast.
		var pending = state.dhcp_pending.get(port, {})
		var response = DHCP.receive(state, port, parent_controller.hardware_address, pkt.rwn_dhcp)
		if not response.is_empty():
			rwn_send_dhcp(port, response)
		if pending.has("stdout") and pending.xid == pkt.rwn_dhcp.xid:
			var output = pending.stdout.get_ref()
			if is_instance_valid(output):
				if response.get("kind") == DHCP.REQUEST:
					output.print_line("DHCP %s: OFFER received, REQUEST sent" % port)
				elif pkt.rwn_dhcp.kind == DHCP.ACK and not state.dhcp_pending.has(port):
					var cfg = state.interfaces[port]
					output.print_line("DHCP %s: ACK %s/%d" % [port, RWN_IPv4Utils.int_to_ip(cfg.ip_int), cfg.prefix])
		return false
	if not pkt.has("rwn_next_hop") or not parent_controller.has_rwn_ip_config() or (not state.interfaces.has(port) and parent_controller.has_rwn_switch_config()):
		return true
	return state.is_interface_effectively_up(port) and state.interfaces[port].ip_int == pkt.rwn_next_hop


func rwn_forward(pkt: Dictionary, origin: bool) -> bool:
	var state = parent_controller.rwn_state
	var dst = RWN_IPv4Utils.ip_to_int(pkt.dst_laddr)
	var dec = L3.originate(state, dst, pkt.ttl) if origin else L3.route_packet(
		state, pkt.curr_ingress_port_id, pkt.rwn_vlan_id, dst, pkt.ttl)
	if dec.action != "FORWARD":
		pkt.root.account_packet_drop_reason(dec.reason)
		return false
	var frame = pkt.duplicate()
	frame.rwn_next_hop = dec.next_hop_int
	frame.rwn_vlan_id = dec.out_vlan_id
	frame.ttl = dec.new_ttl
	frame.rwn_l2_budget = NetworkPacketRoot.default_ttl
	if origin:
		frame.src_laddr = RWN_IPv4Utils.int_to_ip(state.interfaces[dec.out_interface].ip_int)
		frame.src_nwaddr = frame.src_laddr
	put_packet_to_out_queue(frame, dec.out_physical_port)
	return true


# The vanilla matcher completes ping on first contact. Defer it until the
# echo reply actually reaches the original sender via an independent lookup.
func rwn_echo(pkt: Dictionary) -> bool:
	if not pkt.has("rwn_next_hop") or pkt.traffic_class != "icmp" or not is_pkt_for_self(pkt):
		return false
	if pkt.has("rwn_echo_request"):
		if pkt.root.src_controller == parent_controller and is_instance_valid(pkt.src_controller):
			pkt.root.try_access_hopped_node(pkt.src_controller, pkt.rwn_echo_request)
		return true
	if pkt.request_data != "netsh ping":
		return false
	var reply = pkt.root.get_packet("icmp", 1, "RWN_ECHO_REPLY", pkt.src_laddr)
	reply.rwn_echo_request = pkt
	reply.src_controller = parent_controller
	reply.src_hwaddr = parent_controller.hardware_address
	if parent_controller.is_inside_tree():
		reply.src_controller_np = parent_controller.get_path()
	rwn_forward(reply, true)
	return true
