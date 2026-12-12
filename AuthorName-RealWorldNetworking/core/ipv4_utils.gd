extends RefCounted

# GDScript int is 64-bit signed; mask << and ~ results to unsigned 32-bit.
const MASK_32BIT: int = 0xFFFFFFFF


static func parse_uint_range(s: String, min_val: int, max_val: int) -> int:
	if s.is_empty() or (s.length() > 1 and s.begins_with("0")):
		return -1
	for i in s.length():
		var code: int = s.unicode_at(i)
		if code < 48 or code > 57:
			return -1
	var val: int = s.to_int()
	if val < min_val or val > max_val:
		return -1
	return val


static func ip_to_int(ip_str: String) -> int:
	var parts: PackedStringArray = ip_str.split(".")
	if parts.size() != 4:
		return -1
	var result: int = 0
	for i in 4:
		var octet: int = parse_uint_range(parts[i], 0, 255)
		if octet < 0:
			return -1
		result = ((result << 8) | octet) & MASK_32BIT
	return result


static func int_to_ip(ip_int: int) -> String:
	var v: int = ip_int & MASK_32BIT
	return "%d.%d.%d.%d" % [
		(v >> 24) & 0xFF,
		(v >> 16) & 0xFF,
		(v >> 8) & 0xFF,
		v & 0xFF,
	]


static func prefix_to_mask(prefix: int) -> int:
	if prefix < 0 or prefix > 32:
		return -1
	if prefix == 0:
		return 0
	return (MASK_32BIT << (32 - prefix)) & MASK_32BIT


static func is_valid_netmask(mask_int: int) -> bool:
	if mask_int < 0 or mask_int > MASK_32BIT:
		return false
	var inv: int = (~mask_int) & MASK_32BIT
	return ((inv + 1) & inv) == 0


static func mask_to_cidr(mask_int: int) -> int:
	if not is_valid_netmask(mask_int):
		return -1
	var count: int = 0
	var v: int = mask_int & MASK_32BIT
	while (v & 0x80000000) != 0:
		count += 1
		v = (v << 1) & MASK_32BIT
	return count


static func _build_subnet_dict(ip_int: int, prefix: int) -> Dictionary:
	var mask_int: int = prefix_to_mask(prefix)
	var network_int: int = (ip_int & mask_int) & MASK_32BIT
	var broadcast_int: int = (network_int | ((~mask_int) & MASK_32BIT)) & MASK_32BIT
	var first_host_int: int
	var last_host_int: int
	var host_count: int

	if prefix == 32:
		first_host_int = network_int
		last_host_int = network_int
		host_count = 1
	elif prefix == 31:
		first_host_int = network_int
		last_host_int = broadcast_int
		host_count = 2
	else:
		first_host_int = (network_int + 1) & MASK_32BIT
		last_host_int = (broadcast_int - 1) & MASK_32BIT
		host_count = broadcast_int - network_int - 1

	return {
		"valid": true,
		"error": "",
		"ip_int": ip_int,
		"prefix": prefix,
		"mask_int": mask_int,
		"network_int": network_int,
		"broadcast_int": broadcast_int,
		"first_host_int": first_host_int,
		"last_host_int": last_host_int,
		"host_count": host_count,
	}


static func parse_cidr(cidr_str: String) -> Dictionary:
	var parts: PackedStringArray = cidr_str.split("/")
	if parts.size() != 2:
		return {"valid": false, "error": "ERR: Expected <ip>/<prefix> format"}
	var ip_int: int = ip_to_int(parts[0])
	if ip_int < 0:
		return {"valid": false, "error": "ERR: Invalid IPv4 address"}
	var prefix: int = parse_uint_range(parts[1], 0, 32)
	if prefix < 0:
		return {"valid": false, "error": "ERR: Invalid CIDR prefix (must be 0-32)"}
	return _build_subnet_dict(ip_int, prefix)


static func parse_ip_args(arg1: String, arg2: String = "") -> Dictionary:
	if arg2.is_empty():
		return parse_cidr(arg1)
	if arg1.contains("/"):
		return {"valid": false, "error": "ERR: Unexpected subnet mask after CIDR notation"}
	var ip_int: int = ip_to_int(arg1)
	if ip_int < 0:
		return {"valid": false, "error": "ERR: Invalid IPv4 address"}
	var mask_int: int = ip_to_int(arg2)
	if mask_int < 0 or not is_valid_netmask(mask_int):
		return {"valid": false, "error": "ERR: Invalid or non-contiguous subnet mask"}
	return _build_subnet_dict(ip_int, mask_to_cidr(mask_int))


static func is_ip_in_subnet(ip_int: int, network_int: int, prefix: int) -> bool:
	if ip_int < 0 or ip_int > MASK_32BIT or network_int < 0 or network_int > MASK_32BIT:
		return false
	var mask_int: int = prefix_to_mask(prefix)
	if mask_int < 0:
		return false
	return ((ip_int & mask_int) & MASK_32BIT) == ((network_int & mask_int) & MASK_32BIT)


static func is_usable_host_ip(ip_int: int, prefix: int) -> bool:
	if ip_int < 0 or ip_int > MASK_32BIT or prefix < 0 or prefix > 32:
		return false
	if prefix >= 31:
		return true
	var mask_int: int = prefix_to_mask(prefix)
	var network_int: int = (ip_int & mask_int) & MASK_32BIT
	var broadcast_int: int = (network_int | ((~mask_int) & MASK_32BIT)) & MASK_32BIT
	return ip_int != network_int and ip_int != broadcast_int


static func subnets_overlap(net_a: int, prefix_a: int, net_b: int, prefix_b: int) -> bool:
	if net_a < 0 or net_a > MASK_32BIT or net_b < 0 or net_b > MASK_32BIT:
		return false
	if prefix_a < 0 or prefix_a > 32 or prefix_b < 0 or prefix_b > 32:
		return false
	var common_mask: int = prefix_to_mask(mini(prefix_a, prefix_b))
	return ((net_a & common_mask) & MASK_32BIT) == ((net_b & common_mask) & MASK_32BIT)
