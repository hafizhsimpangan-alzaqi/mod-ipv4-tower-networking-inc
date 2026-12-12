extends Program

const RWN_SwitchL2Engine = preload("res://rwn_mod/core/switch_l2_engine.gd")

func process_network_packet(pktctl: PacketControlModule, packet: Dictionary) -> PacketHandling:
	if host_controller.has_rwn_switch_config():
		var ingress_port_id: String = str(packet.get("curr_ingress_port_id", ""))
		var netctl: NetworkControlModule = host_controller.networkctl
		if netctl != null and netctl.test_port_stp_blocked(ingress_port_id):
			return PacketHandling.DROP
		var in_vlan: int = int(packet.get("rwn_vlan_id", 0))
		var ing: Dictionary = RWN_SwitchL2Engine.process_ingress(host_controller.rwn_state, ingress_port_id, in_vlan)
		if not ing["accepted"]:
			packet.root.account_packet_drop_reason(str(ing["reason"]))
			return PacketHandling.DROP
		if is_pkt_for_self(packet):
			return PacketHandling.NOOP
		var candidate_ports: Array = []
		for port_id in host_controller.network_ports:
			if port_id == ingress_port_id:
				continue
			if netctl != null and netctl.test_port_stp_blocked(port_id):
				continue
			candidate_ports.append(port_id)
		var decisions: Array = RWN_SwitchL2Engine.get_egress_decisions(
			host_controller.rwn_state, ingress_port_id, int(ing["vlan_id"]), candidate_ports
		)
		for d in decisions:
			var out_pkt: Dictionary = packet.duplicate()
			out_pkt["rwn_vlan_id"] = int(d["out_vlan_id"])
			pktctl.put_packet_to_out_queue(out_pkt, str(d["port"]))
		return PacketHandling.PASS

	if is_pkt_for_self(packet):

		return PacketHandling.NOOP

	for port_id in host_controller.network_ports:
		if port_id == packet.curr_ingress_port_id:

			continue


		pktctl.copy_packet_to_out_queue(packet, port_id)

	return PacketHandling.PASS

func tick():
	pass
