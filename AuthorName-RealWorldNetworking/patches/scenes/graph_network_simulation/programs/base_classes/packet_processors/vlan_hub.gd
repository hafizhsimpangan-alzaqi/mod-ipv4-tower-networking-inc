extends Program

const RWN_SwitchL2Engine = preload("res://rwn_mod/core/switch_l2_engine.gd")

var vlanctl: VLANControlModule
var networkctl: NetworkControlModule

func _enter_tree():
	super ()
	vlanctl = host_controller.vlanctl
	networkctl = host_controller.networkctl

func process_network_packet(pktctl: PacketControlModule, packet: Dictionary) -> PacketHandling:


	if "stp_root_np" in packet and networkctl.stp_enabled:

		networkctl.process_bpdu(packet)
		return PacketHandling.DROP

	var ingress_port_id = packet.curr_ingress_port_id
	if networkctl.test_port_stp_blocked(ingress_port_id):

		return PacketHandling.DROP

	if host_controller.has_rwn_switch_config():
		var in_vlan: int = int(packet.get("rwn_vlan_id", 0))
		var ing: Dictionary = RWN_SwitchL2Engine.process_ingress(host_controller.rwn_state, ingress_port_id, in_vlan)
		if not ing["accepted"]:
			packet.root.account_packet_drop_reason(str(ing["reason"]))
			return PacketHandling.DROP
		if is_pkt_for_self(packet):
			return PacketHandling.NOOP
		var candidate_ports: Array = []
		for port_id in host_controller.network_ports:
			if port_id == ingress_port_id or networkctl.test_port_stp_blocked(port_id):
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


	var in_port_tags: Array = vlanctl.vlan_port_tags.get(ingress_port_id, [])
	if packet.vlan_tag.is_empty():

		if len(in_port_tags) > 1:

			return PacketHandling.DROP
		elif len(in_port_tags) == 1:
			packet.vlan_tag = in_port_tags[0]
		else:

			pass

	else:

		if packet.vlan_tag not in in_port_tags:




			return PacketHandling.DROP



	if is_pkt_for_self(packet):

		return PacketHandling.NOOP


	assert (
		packet.vlan_tag in in_port_tags
		or (
			len(in_port_tags) < 1 and packet.vlan_tag.is_empty()
		)
	)

	for port_id in host_controller.network_ports:
		if port_id == ingress_port_id:

			continue
		elif networkctl.test_port_stp_blocked(port_id):

			continue

		var out_packet: Dictionary = packet.duplicate()
		var egress_port_tags: Array = vlanctl.vlan_port_tags.get(port_id, [])
		if out_packet.vlan_tag.is_empty():

			if len(egress_port_tags) > 0:

				continue
			else:

				pass

		elif len(egress_port_tags) > 1:

			if not out_packet.vlan_tag in egress_port_tags:

				continue
			else:

				pass

		elif len(egress_port_tags) == 1:

			if out_packet.vlan_tag != egress_port_tags[0]:

				continue
			else:

				out_packet.vlan_tag = ""

		else:

			continue


		pktctl.put_packet_to_out_queue(out_packet, port_id)

	return PacketHandling.PASS

func tick():
	pass
