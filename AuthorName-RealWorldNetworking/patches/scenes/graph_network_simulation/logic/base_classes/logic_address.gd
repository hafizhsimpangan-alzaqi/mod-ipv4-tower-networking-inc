extends Object
class_name LogicAddress

const RWN_IPv4Utils = preload("res://rwn_mod/core/ipv4_utils.gd")

static func is_equivalent_addr(addr1: String, addr2: String) -> bool:






	return addr1 == addr2


static func is_prefixed_with(addr1: String, prefix1: String) -> bool:






	return addr1.begins_with(prefix1)


const MAX_NADDR_CHARS: int = 15
static var _NETRGX: String = "^@[0-9a-z\\-/_]{1,%d}$" % [MAX_NADDR_CHARS]

const _FQDNRGX: String = "^([0-9a-z\\-_]+\\.){1,4}[a-z0-9]{1,5}$"

const BAD_COLOR: String = "A52A2A"
const EMPTY_COLOR: String = "778899"
const HW_COLOR: String = "00FA9A"
const FQDN_COLOR: String = "FFB6C1"
const NW_COLOR: String = "FF0565"

static func get_addr_color_bbtag(addr1: String):
	return "[color=%s]" % [colorize_addr(addr1, 0, "", EMPTY_COLOR, true)]

static func colorize_addr(
	addr1: String, 
	fixed_width: int = 0, 
	replace_empty_with: String = "unassign", 
	empty_color: String = EMPTY_COLOR, 
	return_color_only: bool = false, 
) -> String:
	var colv: String
	if addr1.is_valid_int():

		colv = HW_COLOR
	elif is_valid_fqdn(addr1):

		colv = FQDN_COLOR
	elif is_valid_netaddr(addr1):

		colv = NW_COLOR
	elif addr1.is_empty():
		if not replace_empty_with.is_empty():
			colv = empty_color
			addr1 = replace_empty_with
		else:
			if return_color_only:
				return empty_color
			return ""
	else:

		colv = BAD_COLOR

	if return_color_only:
		return colv
	elif fixed_width != 0:
		colv = "[color=%s]" % colv
		if len(addr1) <= abs(fixed_width):
			return (colv + "%" + str(fixed_width) + "s[/color]") % [addr1]
		else:

			return (colv + "%" + str(fixed_width) + "s[/color]") % [addr1.left(abs(fixed_width) - 2) + ".."]
	else:
		return "[color=%s]%s[/color]" % [colv, addr1]

static func is_valid_laddr(addr1: String) -> bool:
	var result: bool = (addr1.is_valid_int() and addr1.length() < 6) or is_valid_netaddr(addr1)





	return result

static func is_valid_netaddr(addr1: String) -> bool:
	if RWN_IPv4Utils.ip_to_int(addr1) >= 0:
		return true
	var rgx: RegEx = RegEx.new()
	rgx.compile(_NETRGX)
	if rgx.search(addr1):

		return true

	return false

static func is_valid_fqdn(fqdn1) -> bool:
	if fqdn1 == null:
		return false
	if fqdn1 is String and RWN_IPv4Utils.ip_to_int(fqdn1) >= 0:
		return false

	var rgx: RegEx = RegEx.new()
	rgx.compile(_FQDNRGX)
	if rgx.search(fqdn1):

		return true

	return false
