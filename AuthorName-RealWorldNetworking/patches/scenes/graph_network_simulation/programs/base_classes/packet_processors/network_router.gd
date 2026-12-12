extends Program
class_name NetworkRouterImpl

const RWN_IPv4Utils = preload("res://rwn_mod/core/ipv4_utils.gd")
const RWN_RouterL3Engine = preload("res://rwn_mod/core/router_l3_engine.gd")

var routectl: RouteControlModule

const SCAN_BYPASS_RDATA: String = "debugger scan with bypass"

func _enter_tree():
	super ()
	routectl = host_controller.routectl

func tick():
	pass

static func get_longest_matched_port(hc, pktctl, rtctl, packet):
	if "rip_source_egress_port_id" in packet:

		NetworkRouterImpl.update_routes_from_rip_packet(
			packet.src_controller, 
			hc, 
			packet.curr_ingress_port_id, 
			packet.rip_source_egress_port_id, 
		)
		return null

	elif packet.request_data == SCAN_BYPASS_RDATA\
	and "scans_bypass_routers" in CurrentSession.game_world.acquired_techs:

		for port_id in hc.network_ports:
			if port_id == packet.curr_ingress_port_id:

				continue


			pktctl.copy_packet_to_out_queue(packet, port_id)

		return null
	elif not rtctl.broadcast_forwarding and packet.dst_laddr.is_empty():

		return null


	var longest_matched_port: String = rtctl.default_route_port_id
	for rro in rtctl.routing_rules:
		if rro.is_packet_matched(packet):

			longest_matched_port = rtctl.get_route_value(
				rro.key, 
				RouteControlModule.RVID.DST_PORT_ID, 
			)
			break

	if longest_matched_port == RouteControlModule.DEFAULT_DROP_CS:

		return null

	return longest_matched_port

func process_network_packet(pktctl: PacketControlModule, packet: Dictionary) -> PacketHandling:

	if is_pkt_for_self(packet) or test_routing_exemption(packet):


		return PacketHandling.NOOP

	var rwn_dst_int: int = RWN_IPv4Utils.ip_to_int(str(packet.get("dst_laddr", "")))
	if rwn_dst_int >= 0 and host_controller.has_rwn_ip_config():
		var in_vlan: int = int(packet.get("rwn_vlan_id", 0))
		# Compensate pkt.ttl -= 1 already applied in PacketControlModule._on_clock_timeout().
		var dec: Dictionary = RWN_RouterL3Engine.route_packet(
			host_controller.rwn_state, str(packet.get("curr_ingress_port_id", "")), in_vlan, rwn_dst_int, int(packet.get("ttl", 1)) + 1
		)
		match dec["action"]:
			"LOCAL_DELIVER":
				return PacketHandling.NOOP
			"DROP":
				packet.root.account_packet_drop_reason(str(dec["reason"]))
				return PacketHandling.DROP
			"FORWARD":
				var rwn_out: Dictionary = packet.duplicate()
				rwn_out["rwn_vlan_id"] = int(dec["out_vlan_id"])
				rwn_out["ttl"] = int(dec["new_ttl"])
				pktctl.put_packet_to_out_queue(rwn_out, str(dec["out_physical_port"]))
				return PacketHandling.PASS

	var longest_matched_port = NetworkRouterImpl.get_longest_matched_port(host_controller, pktctl, routectl, packet)
	if longest_matched_port == null:
		return PacketHandling.NOOP
	elif packet.curr_ingress_port_id == longest_matched_port:
		return PacketHandling.NOOP

	var out_packet: Dictionary = packet.duplicate()
	out_packet.vlan_tag = ""
	pktctl.copy_packet_to_out_queue(out_packet, longest_matched_port)

	return PacketHandling.PASS

static func update_routes_from_rip_packet(
	src_node_controller: LogicController, 
	hopped_node_controller: LogicController, 
	rcpt_port_id: String, 
	src_port_id: String
):
	var hcnroutc: RouteControlModule = hopped_node_controller.routectl
	if not hcnroutc.rip_enabled:

		return

	for src_rte in src_node_controller.routectl.route_entries:
		if src_node_controller.routectl.is_route_suppressed(src_rte):

			continue






		var install_rte: String = src_rte
		var _sp: String = install_rte.get_slice(" ", 1).get_slice(":", 0)
		if _sp != "any":
			if _sp != src_port_id:

				continue

			var _tc: String = src_rte.get_slice(" ", 0)
			var _sa: String = src_rte.get_slice(" ", 1).get_slice(":", 1)
			var _da: String = src_rte.get_slice(" ", 2)
			if _tc == "any" and _sa == "any" and _da == "any":


				continue

			install_rte = "%s any:%s %s" % [_tc, _sa, _da]


		var sender_next_hop = src_node_controller.routectl.get_route_value(
			src_rte, RouteControlModule.RVID.DST_PORT_ID
		)
		if sender_next_hop == src_port_id:


			continue

		var advertised_metric: int = src_node_controller.routectl.get_route_value(
			src_rte, RouteControlModule.RVID.METRIC
		)

		NetworkRouterImpl.install_advertised_route(
			hcnroutc, install_rte, rcpt_port_id, advertised_metric
		)







	var src_nwaddr: String = src_node_controller.network_address
	if not src_nwaddr.is_empty()\
	and not hopped_node_controller.has_logical_address(src_nwaddr):




		NetworkRouterImpl.install_advertised_route(
			hcnroutc, "any any:any %s" % [src_nwaddr], rcpt_port_id, 0
		)




static func install_advertised_route(
	hcnroutc: RouteControlModule, 
	install_rte: String, 
	rcpt_port_id: String, 
	advertised_metric: int, 
):
	if not hcnroutc.has_route(install_rte):

		hcnroutc.update_route_value(install_rte, rcpt_port_id, advertised_metric + 1)
		return


	var existing_metric: int = hcnroutc.get_route_value(
		install_rte, RouteControlModule.RVID.METRIC
	)


	if existing_metric == 0:
		return

	var existing_port: String = hcnroutc.get_route_value(
		install_rte, RouteControlModule.RVID.DST_PORT_ID
	)

	if existing_port == rcpt_port_id:

		hcnroutc.update_route_value(install_rte, rcpt_port_id, advertised_metric + 1)
	elif advertised_metric + 1 < existing_metric:


		hcnroutc.update_route_value(install_rte, rcpt_port_id, advertised_metric + 1)
	else:

		pass
