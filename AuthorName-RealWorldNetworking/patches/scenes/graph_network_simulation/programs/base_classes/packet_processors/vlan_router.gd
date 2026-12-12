extends Program

const RWN_IPv4Utils = preload("res://rwn_mod/core/ipv4_utils.gd")
const RWN_RouterL3Engine = preload("res://rwn_mod/core/router_l3_engine.gd")

var vlanctl: VLANControlModule
var routectl: RouteControlModule

func _enter_tree():
	super ()
	vlanctl = host_controller.vlanctl
	routectl = host_controller.routectl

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

	packet.curr_ingress_port_id = vlanctl.try_match_vlan_subifs(packet.curr_ingress_port_id, packet.vlan_tag)

	var longest_matched_port = NetworkRouterImpl.get_longest_matched_port(host_controller, pktctl, routectl, packet)
	if longest_matched_port == null:
		return PacketHandling.NOOP


	var p_a = VLANControlModule.parse_canonical_subifsyn(longest_matched_port)
	var portid_str: String = p_a[0]
	var subif_id: String = ""
	if len(p_a) > 1:
		subif_id = p_a[1]

	var out_packet: Dictionary = packet.duplicate()
	out_packet.vlan_tag = vlanctl.try_match_port_and_tags(portid_str, subif_id)
	pktctl.put_packet_to_out_queue(out_packet, portid_str)

	return PacketHandling.PASS

func tick():
	pass
