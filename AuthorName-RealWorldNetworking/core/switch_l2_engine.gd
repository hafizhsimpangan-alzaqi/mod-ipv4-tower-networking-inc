extends RefCounted

const DeviceNetState = preload("device_net_state.gd")

# Pure IEEE 802.1Q Layer 2 switching engine.
# Convention: vlan_id == 0 means untagged frame; 1..4094 means 802.1Q tagged frame.


static func process_ingress(state: DeviceNetState, ingress_port: String, packet_vlan_id: int) -> Dictionary:
	var port_cfg: Dictionary = state.get_switchport(ingress_port)
	if not port_cfg.get("up", true):
		return {"accepted": false, "vlan_id": 0, "reason": "Ingress port is down"}

	var mode: String = port_cfg.get("mode", "access")
	if mode == "access":
		# Access ports only accept untagged frames; reject already-tagged frames.
		if packet_vlan_id != 0:
			return {"accepted": false, "vlan_id": 0, "reason": "Tagged frame dropped on access port"}
		var access_vlan: int = int(port_cfg.get("access_vlan", DeviceNetState.DEFAULT_VLAN_ID))
		if not state.has_vlan(access_vlan):
			return {"accepted": false, "vlan_id": 0, "reason": "Access VLAN %d not in VLAN database" % access_vlan}
		return {"accepted": true, "vlan_id": access_vlan, "reason": ""}

	if mode == "trunk":
		var working_vlan: int = int(port_cfg.get("native_vlan", DeviceNetState.DEFAULT_VLAN_ID)) if packet_vlan_id == 0 else packet_vlan_id
		if not state.has_vlan(working_vlan):
			return {"accepted": false, "vlan_id": 0, "reason": "VLAN %d not in VLAN database" % working_vlan}
		if not state.is_vlan_allowed_on_trunk(port_cfg, working_vlan):
			return {"accepted": false, "vlan_id": 0, "reason": "VLAN %d not allowed on trunk port" % working_vlan}
		return {"accepted": true, "vlan_id": working_vlan, "reason": ""}

	return {"accepted": false, "vlan_id": 0, "reason": "Unknown port mode: %s" % mode}


static func process_egress(state: DeviceNetState, egress_port: String, working_vlan: int) -> Dictionary:
	if not state.has_vlan(working_vlan):
		return {"forward": false, "tagged": false, "out_vlan_id": 0, "reason": "VLAN not in database"}

	var port_cfg: Dictionary = state.get_switchport(egress_port)
	if not port_cfg.get("up", true):
		return {"forward": false, "tagged": false, "out_vlan_id": 0, "reason": "Egress port is down"}

	var mode: String = port_cfg.get("mode", "access")
	if mode == "access":
		if int(port_cfg.get("access_vlan", DeviceNetState.DEFAULT_VLAN_ID)) != working_vlan:
			return {"forward": false, "tagged": false, "out_vlan_id": 0, "reason": "VLAN mismatch on access port"}
		return {"forward": true, "tagged": false, "out_vlan_id": 0, "reason": ""}

	if mode == "trunk":
		if not state.is_vlan_allowed_on_trunk(port_cfg, working_vlan):
			return {"forward": false, "tagged": false, "out_vlan_id": 0, "reason": "VLAN not allowed on trunk port"}
		var native_vlan: int = int(port_cfg.get("native_vlan", DeviceNetState.DEFAULT_VLAN_ID))
		if working_vlan == native_vlan:
			return {"forward": true, "tagged": false, "out_vlan_id": 0, "reason": ""}
		return {"forward": true, "tagged": true, "out_vlan_id": working_vlan, "reason": ""}

	return {"forward": false, "tagged": false, "out_vlan_id": 0, "reason": "Unknown port mode"}


static func get_egress_decisions(state: DeviceNetState, ingress_port: String, working_vlan: int, candidate_ports: Array = []) -> Array:
	var ports_to_check: Array = candidate_ports if not candidate_ports.is_empty() else state.switchports.keys()
	var decisions: Array = []
	for raw_port in ports_to_check:
		var out_port: String = str(raw_port)
		if out_port == ingress_port:
			continue
		var egress: Dictionary = process_egress(state, out_port, working_vlan)
		if egress["forward"]:
			decisions.append({
				"port": out_port,
				"tagged": egress["tagged"],
				"out_vlan_id": egress["out_vlan_id"],
			})
	return decisions


static func switch_frame(state: DeviceNetState, ingress_port: String, packet_vlan_id: int, candidate_ports: Array = []) -> Dictionary:
	var ingress: Dictionary = process_ingress(state, ingress_port, packet_vlan_id)
	if not ingress["accepted"]:
		return {
			"dropped": true,
			"reason": ingress["reason"],
			"working_vlan": 0,
			"egress": [],
		}
	var working_vlan: int = ingress["vlan_id"]
	var egress_list: Array = get_egress_decisions(state, ingress_port, working_vlan, candidate_ports)
	return {
		"dropped": egress_list.is_empty(),
		"reason": "" if not egress_list.is_empty() else "No eligible egress ports in VLAN %d" % working_vlan,
		"working_vlan": working_vlan,
		"egress": egress_list,
	}
