extends NetworkRouterImpl


func process_network_packet(pktctl: PacketControlModule, packet: Dictionary) -> PacketHandling:

	if packet.has("rwn_dhcp") or (host_controller.has_rwn_ip_config() and RWN_IPv4Utils.ip_to_int(packet.dst_laddr) >= 0):
		return super(pktctl, packet)
	if is_pkt_for_self(packet) or test_routing_exemption(packet):


		return PacketHandling.NOOP

	var longest_matched_port = NetworkRouterImpl.get_longest_matched_port(host_controller, pktctl, routectl, packet)
	if longest_matched_port == null:
		return PacketHandling.NOOP
	elif packet.curr_ingress_port_id == longest_matched_port:
		return PacketHandling.NOOP

	var target_ports: Array
	if routectl.get_groupid_from_portid(longest_matched_port) != null:

		target_ports = routectl.get_all_port_ids_from_nonintgroup_with_memberid(longest_matched_port)
	else:

		target_ports = [longest_matched_port]

	for port_id in target_ports:

		var p_a = VLANControlModule.parse_canonical_subifsyn(port_id)
		var phy_port: String = p_a[0]
		var out_pkt: Dictionary = packet.duplicate()
		if p_a.size() > 1:

			out_pkt.vlan_tag = host_controller.vlanctl.try_match_port_and_tags(phy_port, p_a[1])
		else:

			out_pkt.vlan_tag = ""
		pktctl.copy_packet_to_out_queue(out_pkt, phy_port)

	return PacketHandling.PASS
