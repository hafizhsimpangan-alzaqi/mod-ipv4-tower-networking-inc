extends RefCounted

const IPv4Utils = preload("ipv4_utils.gd")
const DISCOVER = "RWN_DHCP_DISCOVER"
const OFFER = "RWN_DHCP_OFFER"
const REQUEST = "RWN_DHCP_REQUEST"
const ACK = "RWN_DHCP_ACK"
const RELEASE = "RWN_DHCP_RELEASE"


static func start(state, port: String, release: bool) -> Dictionary:
	state.expire_leases()
	if port.contains(".") and not state.interfaces.has(port):
		return {"error": "Create the VLAN sub-interface first"}
	if release and not state.interfaces.get(port, {}).get("dhcp_enabled", false):
		return {"error": "DHCP is not enabled"}
	var cfg = state.ensure_interface(port)
	if not state.is_interface_effectively_up(port) or (cfg.is_subinterface and not cfg.vlan_id):
		return {"error": "Interface down or missing VLAN"}
	var msg = {"kind": DISCOVER, "xid": Time.get_ticks_usec()}
	if release:
		msg.merge({"server": cfg.dhcp_server, "ip": cfg.ip_int})
		msg.kind = RELEASE
		state.clear_interface_ip(port)
	else:
		if not cfg.dhcp_enabled:
			state.clear_interface_ip(port)
		cfg.dhcp_enabled = true
		state.dhcp_pending[port] = {"xid": msg.xid, "phase": DISCOVER,
			"expires": int(Time.get_unix_time_from_system()) + 30}
	return {"port": port, "message": msg}


# Jump past entire exclusions so even a /0 pool is bounded by configured ranges.
static func allocate(state, pool, hw, requested = 0) -> int:
	var net = pool.network
	var blocked = {int(pool.get("gateway", 0)): true}
	for cfg in state.interfaces.values():
		blocked[int(cfg.ip_int)] = true
	for table in [state.dhcp_bindings, state.dhcp_offers]:
		for other in table:
			if other != hw:
				blocked[int(table[other].ip)] = true
	var ip = int(requested) if requested else int(net.network_int) + 1
	while ip > net.network_int and ip < net.broadcast_int:
		var candidate = ip
		for pair in state.dhcp_excluded_ranges:
			if ip >= pair[0] and ip <= pair[1]:
				ip = int(pair[1]) + 1
		if candidate == ip and not blocked.has(ip):
			return ip
		if requested:
			break
		if candidate == ip:
			ip += 1
	return 0


static func receive(state, port: String, hw: String, msg: Dictionary) -> Dictionary:
	state.expire_leases()
	if not state.is_interface_effectively_up(port):
		return {}
	var cfg = state.interfaces[port]
	var now = int(Time.get_unix_time_from_system())
	if msg.kind in [OFFER, ACK]:
		var pending = state.dhcp_pending.get(port, {})
		if msg.hw != hw or pending.get("xid") != msg.xid:
			return {}
		if msg.kind == OFFER and pending.phase == DISCOVER:
			pending.merge({"server": msg.server, "ip": msg.ip, "phase": REQUEST}, true)
			return {"kind": REQUEST, "hw": hw, "xid": msg.xid, "server": msg.server, "ip": msg.ip}
		if msg.kind != ACK or pending.phase != REQUEST or pending.server != msg.server or pending.ip != msg.ip:
			return {}
		var result = state.set_interface_ip(port, "%s/%d" % [IPv4Utils.int_to_ip(msg.ip), msg.prefix])
		if result.ok:
			cfg.merge({"dhcp_enabled": true, "dhcp_gateway": msg.gateway, "dhcp_server": msg.server,
				"lease_expires_at": msg.expires, "dns_servers": msg.dns, "domain_name": msg.domain}, true)
			if msg.gateway:
				state.gateway_int = msg.gateway
		return {}

	if not cfg.ip_int or msg.hw == hw:
		return {}
	var client = msg.hw
	var binding = state.dhcp_bindings.get(client, {})
	if msg.kind == RELEASE:
		if msg.server == hw and binding.get("ip") == msg.ip and binding.get("port") == port:
			state.dhcp_bindings.erase(client)
			state.dhcp_offers.erase(client)
		return {}
	for label in state.dhcp_pools:
		var pool = state.dhcp_pools[label]
		var net = pool.get("network", {})
		if net.get("network_int") != cfg.network_int or net.get("prefix") != cfg.prefix:
			continue
		if msg.kind == DISCOVER:
			var ip = allocate(state, pool, client, binding.get("ip", 0))
			if not ip:
				ip = allocate(state, pool, client)
			if not ip:
				continue
			state.dhcp_offers[client] = {"ip": ip, "port": port, "pool": label, "xid": msg.xid, "expires": now + 30}
			return {"kind": OFFER, "hw": client, "xid": msg.xid, "ip": ip, "server": hw}
		var offer = state.dhcp_offers.get(client, {})
		if msg.kind != REQUEST or msg.server != hw or offer.get("xid") != msg.xid or offer.pool != label:
			continue
		if offer.port != port or offer.ip != msg.ip or not allocate(state, pool, client, msg.ip):
			return {}
		state.dhcp_offers.erase(client)
		offer.expires = now + int(pool.get("lease", 86400))
		state.dhcp_bindings[client] = offer
		return {"kind": ACK, "hw": client, "xid": msg.xid, "ip": msg.ip, "server": hw,
			"prefix": cfg.prefix, "expires": offer.expires, "gateway": int(pool.get("gateway", 0)),
			"dns": pool.get("dns", []).duplicate(), "domain": pool.get("domain", "")}
	return {}


static func status(state, port) -> String:
	var cfg = state.interfaces[port]
	if state.dhcp_pending.has(port):
		return str(state.dhcp_pending[port].phase)
	if not cfg.ip_int:
		return "No lease"
	return "ACK DNS %s %s until %s" % [",".join(cfg.dns_servers), cfg.domain_name,
		Time.get_datetime_string_from_unix_time(cfg.lease_expires_at)]
