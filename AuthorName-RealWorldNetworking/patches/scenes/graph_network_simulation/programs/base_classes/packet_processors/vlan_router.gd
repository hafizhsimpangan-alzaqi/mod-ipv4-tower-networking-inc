extends Program

const RWN_IPv4Utils = preload("res://rwn_mod/core/ipv4_utils.gd")

var vlanctl: VLANControlModule
var routectl: RouteControlModule

func _enter_tree():
	super ()
	vlanctl = host_controller.vlanctl
	routectl = host_controller.routectl

func process_network_packet(pktctl: PacketControlModule, packet: Dictionary) -> PacketHandling:

	if packet.has("rwn_dhcp"):
		return PacketHandling.NOOP
	if is_pkt_for_self(packet) or test_routing_exemption(packet):
		return PacketHandling.NOOP
	if host_controller.has_rwn_ip_config() and RWN_IPv4Utils.ip_to_int(packet.dst_laddr) >= 0:
		if packet.previous_controller == null:
			return PacketHandling.NOOP
		return PacketHandling.PASS if pktctl.rwn_forward(packet, false) else PacketHandling.DROP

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
