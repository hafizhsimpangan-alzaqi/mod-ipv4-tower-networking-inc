# TODO(Phase 3): Replace placeholder extends target with the actual game packet pipeline script path.
extends Node

const PACKET_META_VLAN_KEY := "rwn_vlan_id"
const PACKET_META_TTL_KEY := "rwn_ttl"
const DEFAULT_TTL: int = 64

# TODO(Phase 3): Hook host_send_packet / device receive & forward methods using super(...).
# TODO(Phase 3): Delegate L2 switching to SwitchL2Engine and L3 routing to RouterL3Engine.
