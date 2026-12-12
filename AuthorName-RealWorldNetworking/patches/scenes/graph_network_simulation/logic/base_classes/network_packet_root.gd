extends RefCounted
class_name NetworkPacketRoot

const RWN_IPv4Utils = preload("res://rwn_mod/core/ipv4_utils.gd")

signal sync_event

const default_ttl: int = 32

const default_request_timeout: float = 4.0




var timeout_seconds: float

func _init():
	pass

static func create_packet_root(
	src_: LogicController, 
) -> NetworkPacketRoot:
	var pkt_root: NetworkPacketRoot = NetworkPacketRoot.new()
	pkt_root.timeout_seconds = src_.networkctl.timeout_s["request"] / CurrentSession.game_world.time_mult
	pkt_root.src_controller = src_
	pkt_root.src_packetctl = src_.packetctl
	pkt_root.src_networkctl = src_.networkctl
	pkt_root.src_hwaddr = src_.networkctl.hardware_address
	var rwn_src_ip: String = src_.get_rwn_primary_ipv4()
	pkt_root.src_nwaddr = rwn_src_ip if not rwn_src_ip.is_empty() else src_.networkctl.network_address
	pkt_root.src_laddr = rwn_src_ip if not rwn_src_ip.is_empty() else pkt_root.src_nwaddr

	pkt_root.src_controller_np = src_.get_path()
	pkt_root.is_from_user = src_.is_user_host

	return pkt_root

func get_packet(
	traffic_class_: String, 
	traffic_weight_: int, 
	data_: String, 
	dst_laddr_: String = "", 
	ttl_: int = default_ttl, 
) -> Dictionary:

	return {
		root = self, 
		traffic_class = traffic_class_, 
		traffic_weight = traffic_weight_, 
		request_data = data_, 
		src_controller = src_controller, 
		src_controller_np = src_controller_np, 
		src_hwaddr = src_hwaddr, 
		src_nwaddr = src_nwaddr, 
		src_laddr = src_laddr, 
		traversal_target_host = null, 
		dst_laddr = dst_laddr_, 
		dst_fqdn = dst_laddr_, 
		is_from_user = is_from_user, 
		start_ttl = ttl_, 
		m_ctr = 0, 



		ttl = ttl_, 

		curr_ingress_port_id = "localhost", 


		curr_egress_port_id = "", 
		previous_controller = null, 
		vlan_tag = "", 
		rwn_vlan_id = 0, 
	}

func _determine_node_accessibility(node: Node):

	if node.is_user_host and not allow_user_nodes:

		return false

	elif node.is_link_host and not allow_link_nodes:

		return false

	if src_request_terminated:

		return false

	return true

var _streetimerref: SceneTreeTimer = null
var _world_cleanup_cb: Callable = Callable()

func _clear_all_callbacks():

	match_callback = _default_match_cb
	matcher_callback = NetworkPacketRoot._default_matcher_cb
	node_access_callback = Callable()
	err_callback = NetworkPacketRoot._default_err_cb
	timeout_callback = NetworkPacketRoot._default_timeout
	offline_callback = NetworkPacketRoot._default_offline_cb

func _on_request_timeout():
	clear_timeout_signal()
	account_packet_drop_reason(tr("connection timeout"))
	src_request_terminated = true

	if is_instance_valid(self) and is_instance_valid(src_controller):
		sync_event.emit()
		if timeout_callback.is_valid():
			timeout_callback.call()

	matched_results.clear()
	_clear_all_callbacks()

func clear_timeout_signal():
	if is_instance_valid(_streetimerref):

		_streetimerref.timeout.disconnect(_on_request_timeout)
		_streetimerref = null

	if not _world_cleanup_cb.is_null():
		CurrentSession.world_cleanup.disconnect(_world_cleanup_cb)
		_world_cleanup_cb = Callable()

func _on_request_matched(matching_controller: LogicController, matching_pkt: Dictionary):
	if is_instance_valid(self) and match_callback.is_valid():
		matched_results.append({
			matched_controller = matching_controller, 
			matched_pkt = matching_pkt, 
		})

		match_callback.call(matching_controller, matching_pkt)




		if not src_request_terminated:
			matched_results.pop_back()

func set_synchronous_timeout(stree: SceneTree, timeout_s: float):
	clear_timeout_signal()
	_streetimerref = stree.create_timer(timeout_s)
	_streetimerref.timeout.connect(_on_request_timeout)
	_world_cleanup_cb = Callable(self, "clear_timeout_signal")
	CurrentSession.world_cleanup.connect(_world_cleanup_cb)

func try_access_hopped_node(hopped_node: LogicController, curr_pkt: Dictionary):

	assert (hopped_node.os_running)

	if not _determine_node_accessibility(hopped_node):

		return

	if node_access_callback and node_access_callback.is_valid():
		node_access_callback.call(hopped_node, curr_pkt)

	if curr_pkt.dst_laddr != "":


		if hopped_node.has_logical_address(
			curr_pkt.dst_laddr
		):

			pass
		else:

			return

	if curr_pkt.root.matcher_callback.is_valid()\
	and curr_pkt.root.matcher_callback.call(
		hopped_node, curr_pkt
	):

		_on_request_matched(hopped_node, curr_pkt)

var src_controller: LogicController

var src_packetctl: PacketControlModule
var src_networkctl: NetworkControlModule
var src_controller_np: NodePath
var src_hwaddr: String
var src_nwaddr: String
var src_laddr: String = ""

var allow_user_nodes: bool = false
var allow_link_nodes: bool = false
var src_request_terminated: bool = false
var is_from_user: bool = false

var first_matched_result:
	get:
		if len(matched_results) > 0:
			return matched_results[0]
		else:
			return null


var matched_results: Array = []

func reset_conn():
	src_request_terminated = false
	matched_results.clear()

var total_bw_consumed: int = 0

func sync_root_termination():
	clear_timeout_signal()
	src_request_terminated = true

	if is_instance_valid(self) and is_instance_valid(src_controller):
		sync_event.emit()


	matched_results.clear()
	_clear_all_callbacks()

func _default_match_cb(_node, _curr_pkt):
	sync_root_termination()

static func _default_matcher_cb(_node, _curr_pkt):
	return true

static func _default_offline_cb(_node, _curr_pkt):
	pass

static func _default_err_cb(_pkt, _errt: NetworkPacketRoot.Err):
	pass

static func _default_timeout():
	pass

func set_no_termination_on_match():

	match_callback = func(_node, _curr_pkt):

		pass


var err_callback: Callable = NetworkPacketRoot._default_err_cb
var timeout_callback: Callable = NetworkPacketRoot._default_timeout
var node_access_callback: Callable
var match_callback: Callable = _default_match_cb
var matcher_callback: Callable = NetworkPacketRoot._default_matcher_cb
var offline_callback: Callable = NetworkPacketRoot._default_offline_cb


var adhoc_counter: int
var adhoc_flag: bool
var force_flood_on_origin: bool = false

var packet_drop_reasons: Dictionary

func get_packet_drop_reason_sa():
	return packet_drop_reasons.keys()

func account_packet_drop_reason(reason_str: String):
	if reason_str in packet_drop_reasons:
		packet_drop_reasons[reason_str] += 1
	else:
		packet_drop_reasons[reason_str] = 1

enum Err{
	REQUESTING = -1, 
	NO_ERROR = 0, 
	NO_DNS_SERVER, 
	NO_DNS_ENTRY, 
	SRC_OUT_OF_BANDWIDTH, 
	NO_SRC_NETWORK_ADDR, 
	BAD_ADDRESS, 
	DHCP_ADDRESS_CONFLICT, 
	NO_COMPATIBLE_USES_LEFT, 
	SRC_OFFLINE, 
	NO_DHCP_SERVER, 

	TIMEOUT = 200, 
	GAMEBUG = 1000, 
}

func start_synchronous_timer():
	set_synchronous_timeout(src_controller.get_tree(), timeout_seconds)

func _safe_err_callback(pkt: Dictionary, errc: NetworkPacketRoot.Err):
	if err_callback.is_valid():
		err_callback.call(pkt, errc)

func asynchronous_send_packet(pkt: Dictionary, enable_timeout = true) -> Dictionary:



	var eferr: Dictionary = _enforce_srcsend_requirements(pkt)
	if eferr.err_ec:
		_safe_err_callback(pkt, eferr.err_ec)
		sync_root_termination()
		return eferr

	if LogicAddress.is_valid_fqdn(pkt.dst_fqdn):

		var dns_response: Dictionary = await send_sync_desigdns_request(pkt.dst_fqdn)
		if dns_response.err_ec:

			_safe_err_callback(pkt, dns_response.err_ec)
			sync_root_termination()
			return dns_response

		pkt.dst_laddr = dns_response.resolved_addr
	else:
		pkt.dst_fqdn = ""


	if not (pkt.dst_laddr.is_empty() or LogicAddress.is_valid_laddr(pkt.dst_laddr)):
		_safe_err_callback(pkt, Err.BAD_ADDRESS)
		sync_root_termination()
		return {
			err_ec = Err.BAD_ADDRESS, 
			result_str = tr("bad destination address: {dst}.").format({
				dst = pkt.dst_laddr
			})
		}

	if not src_packetctl.receive_packet(pkt):
		_safe_err_callback(pkt, Err.SRC_OUT_OF_BANDWIDTH)
		sync_root_termination()
		return {
			err_ec = Err.SRC_OUT_OF_BANDWIDTH, 
			result_str = tr("source bandwidth exhausted.")
		}

	src_packetctl.flush_out_queue()

	if enable_timeout:
		start_synchronous_timer()

	return {
		err_ec = Err.NO_ERROR, 
		result_str = "OK", 
	}

func send_sync_desigdns_request(
	domain_name: String, 
) -> Dictionary:
	var servers = src_controller.get_rwn_dns_servers() if is_instance_valid(src_controller) else []
	if not servers.is_empty():


		var dns_response: Dictionary
		for dns_addr in servers:

			dns_response = await send_sync_dns_request(domain_name, dns_addr)
			if not dns_response.err_ec:

				return dns_response


		return dns_response

	else:

		var dns_response = await send_sync_dns_request(domain_name)
		return dns_response

func _enforce_srcsend_requirements(pkt) -> Dictionary:

	if src_packetctl.nwaddr_required_for_sending\
	and src_networkctl.network_address.is_empty()\
	and not src_controller.has_rwn_ip_config():

		if pkt.dst_laddr == src_networkctl.hardware_address:

			pass
		elif pkt.traffic_class == "udp/67":

			pass
		else:

			return {
				err_ec = Err.NO_SRC_NETWORK_ADDR, 
				result_str = tr("source has no network address configured."), 
			}

	return {
		err_ec = Err.NO_ERROR, 
		result_str = "OK", 
	}

func get_hop_count(pkt: Dictionary):
	return (pkt.start_ttl - pkt.ttl - 1) + pkt.m_ctr

func set_trvtgthost(pkt: Dictionary, h):
	assert (h is UserHosting or h is PlayerHosting)
	pkt.traversal_target_host = h
	pkt.dst_fqdn = h.get_fqdn()

static var dns_use_config: UseConfig = UseConfig.create_from_string("reply-dns-queries")
static func _default_dns_nonlocal_matcher(node, curr_pkt):
	if node != curr_pkt.src_controller:


		return dns_use_config.try_erase_compatible_uses(
			node.use_stack, 
			1, 
		)

static func _default_dns_matcher(node, _curr_pkt):
	return dns_use_config.try_erase_compatible_uses(
		node.use_stack, 
		1, 
	)

func send_sync_dns_request(domain_name: String, dns_srv_addr: String = "") -> Dictionary:
	var srcnwctl: NetworkControlModule = src_controller.networkctl
	if domain_name in srcnwctl.etc_hosts:
		return {
			err_ec = NetworkPacketRoot.Err.NO_ERROR, 
			resolved_addr = srcnwctl.etc_hosts[domain_name], 
			dns_server_controller = src_controller, 
			result_str = "OK", 
		}

	var dns_proot = NetworkPacketRoot.create_packet_root(src_controller)
	if srcnwctl.local_dns_mapping:

		dns_proot.matcher_callback = NetworkPacketRoot._default_dns_nonlocal_matcher
	else:


		dns_proot.matcher_callback = NetworkPacketRoot._default_dns_matcher

	var dns_pkt = dns_proot.get_packet("udp/53", 1, "dns query", dns_srv_addr)

	var resultd: Dictionary = await dns_proot.asynchronous_send_packet(dns_pkt)
	if resultd.err_ec:
		resultd["resolved_addr"] = null
		resultd["dns_server_controller"] = null
		return resultd

	await dns_proot.sync_event
	total_bw_consumed += dns_proot.total_bw_consumed
	var response = dns_proot.first_matched_result

	if response != null:

		var resolved = response.matched_controller.networkctl.get_resolved_addr(domain_name)
		if resolved != null:

			return {
				err_ec = NetworkPacketRoot.Err.NO_ERROR, 
				resolved_addr = resolved, 
				dns_server_controller = response.matched_controller, 
				result_str = "OK", 
			}
		else:


			if srcnwctl.local_dns_mapping:


				response.matched_controller.networkctl.dns_cache_request(domain_name)

			return {
				err_ec = NetworkPacketRoot.Err.NO_DNS_ENTRY, 
				resolved_addr = null, 
				dns_server_controller = null, 
				result_str = tr("no DNS entry configured for '{fqdn}'.").format({
					fqdn = domain_name, 
				}), 
			}
	else:

		var result_str: String
		if dns_srv_addr.is_empty():
			result_str = tr("Cannot reach DNS server with broadcasts")
		else:
			result_str = tr("Cannot reach DNS server at {dns_addr}").format({
				dns_addr = LogicAddress.colorize_addr(dns_srv_addr)
			})

		return {
			err_ec = NetworkPacketRoot.Err.NO_DNS_SERVER, 
			resolved_addr = null, 
			dns_server_controller = null, 
			result_str = result_str, 
			src_addr = src_controller.nw_or_hw_addr, 
		}
