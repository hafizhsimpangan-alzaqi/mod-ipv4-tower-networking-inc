extends Node2D
class_name MultiplayerMouse

const RWN_DHCP = preload("res://rwn_mod/core/dhcp_engine.gd")
const RWN_IPv4Utils = preload("res://rwn_mod/core/ipv4_utils.gd")

const HIGH_BLUE_COLARR: Array[Color] = [
	Color("ff0000"), 
	Color("ff9900"), 
	Color("ffff00"), 
	Color("ccff33"), 
	Color("99ff33"), 
	Color("66ff33"), 
	Color("33cc33"), 
	Color("00ff00"), 
	Color("00ff99"), 
	Color("00ffcc"), 
	Color("00ccee"), 
]

var multi_double_pick: Array
var curr_picked_original_pos: Vector2
var curr_hover: Node2D
var curr_picked = null:
	set(nv):
		if multiplayer.is_server():
			curr_picked = nv
			if curr_picked is Node:
				_curr_picked_np = curr_picked.get_path()
			else:
				_curr_picked_np = NodePath("")
		else:
			_curr_picked_np = nv
	get:
		if multiplayer.is_server():

			return curr_picked
		else:
			if has_node(_curr_picked_np):
				return get_node(_curr_picked_np)
			return null

var _curr_picked_np: NodePath

var player_name: String = "unnamed":
	set(new_name):
		player_name = new_name
		$NameLabel.text = player_name

@onready var camera: Camera2D = $MultiplayerInput / Camera2D
@onready var hovertxt: RichTextLabel = $HoverText
@onready var rulerlbl: Label = $RulerLabel
var _affix_len2_label: Label
@onready var grid_ov: Node2D = $GridOverlay2D

@onready var thuds_audiostreams: Node2D = $Thuds
@onready var cutting_clip: AudioStreamPlayer2D = $CuttingClip

var mpinput: MultiplayerInput:
	get:
		return $MultiplayerInput

@rpc("authority", "call_local", "reliable")
func click_selection(np: NodePath):
	var bod = get_node(np)

	if bod is ClickableArea2D:
		bod.click(self)

@rpc("authority", "call_local", "reliable")
func pick_selection(np: NodePath):
	var bod = get_node(np)

	drop_curr_picked()
	if bod is PickableRigidBody2D:
		if not bod.fixed:
			curr_picked = bod
			if not curr_picked.pickup(self):

				curr_picked = null
				return
			bod.pickup(self)
		else:

			pass

	elif bod is StickyNote:
		curr_picked_original_pos = bod.global_position
		curr_picked = bod
		curr_picked.disable_collision()
		curr_picked.z_index = 4001

@rpc("authority", "call_local", "reliable")
func drop_curr_picked():
	if not is_instance_valid(curr_picked):
		curr_picked = null

	if curr_picked is PickableRigidBody2D:
		curr_picked.drop()
		curr_picked = null

	elif curr_picked is StickyNote:


		var a = cast_and_detect_from_self_position()
		if a == null or a.name == "Clickbox":

			var st: StickyNote = curr_picked.clone()
			var loc: Location = CurrentSession.game_world.locations[
				Location.get_floor_idx_from_global_point(global_position)
			]
			curr_picked.queue_free()
			loc.add_child(st, true)
			st.stick_to_pos(global_position)

		elif a is DeviceUnit:
			var st: StickyNote = curr_picked.clone()
			curr_picked.queue_free()
			a.add_child(st, true)
			st.stick_to_pos(global_position)

		elif a is Whiteboard:
			a.try_accept_sticky_note(
				curr_picked.content, 
				curr_picked.note_color, 
				curr_picked.font_index, 
				global_position, 
			)
			curr_picked.queue_free()

		elif a != null and a.get_parent() is Whiteboard:
			(a.get_parent() as Whiteboard).try_accept_sticky_note(
				curr_picked.content, 
				curr_picked.note_color, 
				curr_picked.font_index, 
				global_position, 
			)
			curr_picked.queue_free()

		else:
			curr_picked.global_position = curr_picked_original_pos
			curr_picked.enable_collision()
			show_hint.rpc(tr("Can't stick there"), Color(0.9, 0.1, 0.1))

		curr_picked = null


@export var peer_id: int = 1:
	set(id):
		peer_id = id


		mpinput.set_multiplayer_authority(peer_id)

func _enter_tree():
	z_index = 4096
	MultiplayerUtils.add_synchronizer_with_config(self, 
		{
			^".:peer_id": [true, false, false], 
			^".:player_name": [true, false, true], 
			^".:global_position": [true, false, true], 
			^".:_curr_picked_np": [true, false, true], 
		}
	)
	hide_redcross()

func show_redcross():
	$RedCrossSprite.show()

func hide_redcross():
	$RedCrossSprite.hide()

@rpc("any_peer", "call_local", "reliable")
func _register_name(new_name):
	assert (multiplayer.is_server())

	if SettingsController.current_settings.show_username:
		player_name = new_name
	else:
		player_name = "someone"

	BaseUI.get_instance().display_notification(
		tr("{player} has joined the game").format({
			player = player_name
		})
	)

func _ready():

	_hide_hovertxt()
	rulerlbl.text = ""
	rulerlbl.hide()
	_affix_len2_label = rulerlbl.duplicate()
	_affix_len2_label.name = "RulerLabel2"
	_affix_len2_label.text = ""
	_affix_len2_label.offset_top = rulerlbl.offset_top + 20.0
	_affix_len2_label.offset_bottom = rulerlbl.offset_bottom + 20.0
	_affix_len2_label.hide()
	add_child(_affix_len2_label)

	grid_ov.hide()

	if multiplayer.get_unique_id() == peer_id:

		$Sprite2D.hide()
		$NameLabel.hide()
		CurrentSession.player_mouse = self

		_register_name.rpc_id(1, CurrentSession.player_name)

		mpinput.secondary_pressed.connect(_on_secondary_pressed)
		mpinput.secondary_pressed_double.connect(_on_secondary_pressed_double)

		mpinput.g_pressed.connect(_on_g_pressed)
		mpinput.g_released.connect(_on_g_released)

		rulerlbl.show()

	if multiplayer.get_unique_id() == peer_id:

		mpinput.f_pressed.connect(_on_f_pressed_local)
		mpinput.f_released.connect(_on_f_released_local)

	if multiplayer.is_server():
		mpinput.primary_pressed.connect(_on_primary_pressed)
		mpinput.primary_released.connect(_on_primary_released)
		mpinput.primary_pressed_double.connect(_on_primary_double)

		mpinput.t_pressed.connect(_on_t_pressed_server)

		mpinput.r_pressed.connect(_on_r_pressed_server)
		mpinput.r_released.connect(_on_r_released_server)

		mpinput.f_pressed.connect(_on_f_pressed_server)
		mpinput.f_released.connect(_on_f_released_server)



func cast_and_detect_from_self_radius():
	var cis = Cast2DIntersect.shapecast($Clickbox)
	var a: Node2D
	if len(cis) < 1:
		a = null
	else:
		a = cis[0]
	return a

func cast_and_detect_from_self_position():
	var cis = Cast2DIntersect.pointcast(self)
	var a: Node2D

	if len(cis) < 1:

		a = null
	else:



		a = cis[0]

	return a

var curr_drag
var primary_double_held: bool = false

func _on_primary_double():
	assert (multiplayer.is_server())
	primary_double_held = true
	_pick_multi_from_radius()

func _on_primary_pressed():
	assert (multiplayer.is_server())
	var a: Node2D = cast_and_detect_from_self_radius()



	if a == null:
		pass

	elif a.name == "TrolleyHandle" or a is Trolley:
		if a.name == "TrolleyHandle":
			a = a.get_parent()

		curr_drag = a
		a.start_dragging(global_position)

	elif a is Whiteboard:


		var _sp: = get_world_2d().direct_space_state
		var _qp: = PhysicsPointQueryParameters2D.new()
		_qp.position = global_position
		_qp.collision_mask = 1 << 13
		_qp.collide_with_areas = true
		_qp.collide_with_bodies = false
		var _hits: = _sp.intersect_point(_qp, 1)
		if _hits.size() > 0 and _hits[0].collider is StickyNote:
			var sn: StickyNote = _hits[0].collider as StickyNote
			sn.tear(false)
			sn.disable_collision()
			pick_selection(sn.get_path())
		else:
			curr_drag = a
			a.start_dragging(global_position)

	elif a is PickableRigidBody2D:


		pick_selection(a.get_path())

	elif a is Socket:
		var pp = a.get_parent()
		if pp is PickableRigidBody2D:
			pick_selection(pp.get_path())

	elif a is ClickableArea2D:


		click_selection(a.get_path())

	elif a is StickyNote:

		a.tear(false)
		a.disable_collision()
		pick_selection(a.get_path())

func _on_secondary_pressed_double():
	_clipboard_register(1)

func _on_secondary_pressed():
	_clipboard_register(0)

func _clipboard_register(mode: int = 0):
	var a: Node2D = cast_and_detect_from_self_position()

	if a is DeviceUnit\
	or a is LCUOutlet\
	or a is DeviceOutlet:

		var alc: LogicController = a.logic_controller
		if alc == null:
			return

		if SettingsController.current_settings.addr_copy_mode == 0:
			if Input.is_action_pressed("alt_action"):
				BaseUI.get_instance().clipboard.register_item(a, 0)
			else:
				if alc.network_address.is_empty():

					BaseUI.get_instance().clipboard.register_item(a, 0)
				else:
					BaseUI.get_instance().clipboard.register_item(a, 1)
		else:
			BaseUI.get_instance().clipboard.register_item(a, mode)

func _on_primary_released():
	assert (multiplayer.is_server())

	drop_curr_picked()
	primary_double_held = false
	for p in multi_double_pick:
		p.drop()
	multi_double_pick.clear()

	if curr_drag is Trolley or curr_drag is Whiteboard:
		curr_drag.stop_dragging()
		curr_drag = null

	_hide_hovertxt()

	if _affix_state != SpoolAffixState.IDLE:
		_reset_affix_state()

func _pick_multi_from_radius():
	var a: Node2D = cast_and_detect_from_self_radius()
	if a is Plug:
		if not a.fixed:
			a.pickup(self)
			multi_double_pick.append(a)

func _physics_process(_delta):
	if multiplayer.is_server():
		global_position = mpinput.mouse_position

		if primary_double_held:
			_pick_multi_from_radius()

		if is_instance_valid(curr_picked):
			if curr_picked is StickyNote:
				curr_picked.stick_to_pos(
					global_position
				)

		if is_instance_valid(curr_drag):
			if curr_drag is Trolley or curr_drag is Whiteboard:
				curr_drag.update_drag(global_position)


		if _affix_state != SpoolAffixState.IDLE:
			_update_affix_monitoring()

	if is_instance_valid(curr_picked):
		if curr_picked is UnterminatedSpool:
			var spool: UnterminatedSpool = curr_picked as UnterminatedSpool


			hovertxt.show()

			var pd_hover: Array = _detect_punchdown_area_at_mouse()
			if _local_is_affixing:
				var after_affix: float = maxf(0.0, spool.remaining_length - _preview_total_cable_length())
				var remain_str: String = tr("Remaining: {remain} px").format({remain = ceili(after_affix)})
				if _preview_state == SpoolAffixState.OUT_TRAY:
					if pd_hover[1] != null and pd_hover[1] != _preview_start_keystone:

						hovertxt.hover_hint_text = "%s\n%s" % [
							tr("Hit '{hotkey}' to punch down").format({hotkey = "F"}), 
							remain_str
						]
					else:

						hovertxt.hover_hint_text = "%s\n%s" % [
							tr("Hit '{hotkey}' to terminate").format({hotkey = "F"}), 
							remain_str
						]
				elif pd_hover[1] != null and pd_hover[1] != _preview_start_keystone:

					hovertxt.hover_hint_text = "%s\n%s" % [
						tr("Hit '{hotkey}' to punch down").format({hotkey = "F"}), 
						remain_str
					]
				elif _preview_in_patch_mode\
				and _preview_start_world_pos.distance_to(global_position) <= PATCH_CABLE_MAX_LENGTH:
					hovertxt.hover_hint_text = "%s\n%s\n%s" % [
						tr("Move through tray to affix"), 
						tr("Hit '{hotkey}' to create patch cable").format({hotkey = "F"}), 
						remain_str
					]
				else:

					hovertxt.hover_hint_text = "%s\n%s" % [
						tr("Move through tray to affix"), 
						remain_str
					]
			elif pd_hover[1] != null and spool.remaining_length > 0:
				hovertxt.hover_hint_text = "%s\n%s" % [
					tr("Hit '{hotkey}' to punch down").format({hotkey = "F"}), 
					tr("Remaining: {remain} px").format({remain = ceili(spool.remaining_length)})
				]
			else:
				if spool.remaining_length <= 0:
					hovertxt.hover_hint_text = tr("Spool is empty")
				else:
					hovertxt.hover_hint_text = "%s\n%s" % [
						tr("Hit '{hotkey}' to start using").format({hotkey = "F"}), 
						tr("Remaining: {remain} px").format({remain = ceili(spool.remaining_length)})
					]
		elif curr_picked is Plug:
			var acp = curr_picked.get_parent()
			if acp is DangleCable:
				hovertxt.show()
				hovertxt.hover_hint_text = tr("Hit '{hotkey}' to remove affixed cable").format({hotkey = "F"})
			elif acp is GraphLinkCable:




				if get_tree().get_nodes_in_group("cable_affixers").size() > 0:
					hovertxt.show()


					if _local_is_affixing and _preview_state == SpoolAffixState.OUT_TRAY:
						if _preview_total_cable_length() > _cable_affix_limit:
							hovertxt.hover_hint_text = tr("Exceeded patch cable length")
						else:
							hovertxt.hover_hint_text = tr("Hit '{hotkey}' to terminate").format({hotkey = "F"})
					elif _local_is_affixing:
						hovertxt.hover_hint_text = tr("Move through tray to affix")
					else:
						hovertxt.hover_hint_text = tr("Hit '{hotkey}' to affix cable").format({hotkey = "F"})

			elif acp is Cable:
				hovertxt.show()
				hovertxt.hover_hint_text = acp.product_name

	if draw_ruler:
		queue_redraw()


	if multiplayer.get_unique_id() == peer_id and _preview_state != SpoolAffixState.IDLE:
		_update_local_affix_preview()



		if _cable_affix_limit > 0.0:
			_set_cable_total_label(rulerlbl, _preview_total_cable_length())
		queue_redraw()



	_update_patch_panel_backpanel()



	_update_spool_socket_highlight()


func _update_patch_panel_backpanel() -> void :


	if curr_picked is PatchPanel:
		if is_instance_valid(_hovered_patch_panel) and _hovered_patch_panel.backpanel != null:
			_hovered_patch_panel.backpanel.visible = true
		_hovered_patch_panel = null
		return

	var panel: PatchPanel = null
	var cis: Array = Cast2DIntersect.shapecast($Clickbox)
	for hit in cis:
		if hit is PatchPanel:
			panel = hit
			break
		if hit is Node and hit.get_parent() is PatchPanel:
			panel = hit.get_parent() as PatchPanel
			break
	if panel == _hovered_patch_panel:
		return
	if is_instance_valid(_hovered_patch_panel) and _hovered_patch_panel.backpanel != null:
		_hovered_patch_panel.backpanel.visible = true
	_hovered_patch_panel = panel
	if panel != null and panel.backpanel != null:
		panel.backpanel.visible = false


func _draw():

	if draw_ruler:
		draw_line(
			to_local(ruler_start), 
			to_local(global_position), 
			Color(1, 0, 0, 1), 1, true
		)
		rulerlbl.text = "~ %d px" % [


			ceil((ruler_start - global_position).length())
		]



	if _preview_state != SpoolAffixState.IDLE:
		_draw_affix_preview()


func _on_t_pressed_server(with_ctrl: bool):
	if with_ctrl:
		_on_ctrl_t_server()
		return
	if curr_picked is Plug:
		return
	var a = cast_and_detect_from_self_position()
	if a is StickyNote:
		a.tear(true)
		a.hide()
		return

	elif a is CableSlot:
		var pp = a.get_parent()
		if pp is InertBox:
			pp.tear(true)

	elif a is InertBox:
		a.tear(true)



var cable_tag_content: String = ""
var cable_tag_color: Color = Color(0.937255, 0.894118, 0.690196, 1)

func _on_ctrl_t_server() -> void :
	assert (multiplayer.is_server())
	if not (curr_picked is Plug):
		return
	if not ("cabler_union_support" in CurrentSession.game_world.acquired_techs):
		return
	var plug: Plug = curr_picked as Plug
	if plug.is_labelled:
		plug.apply_label("", Color.WHITE, false)
	else:
		plug.apply_label(cable_tag_content, cable_tag_color, true)

func _hide_hovertxt():
	hovertxt.position.y = 0
	hovertxt.hide()
	hovertxt.hover_hint_text = ""

func _on_multiplayer_input_mouse_idled():
	if _is_hovertxt_managed_by_held_item():
		return
	var a = cast_and_detect_from_self_position()
	_hide_hovertxt()

	if a == null:
		return
	elif not is_instance_valid(a):

		return

	curr_hover = a

	if a is Trolley:
		hovertxt.show()
		hovertxt.hover_hint_text = tr("Left click to drag trolley")

	if a is Plug:
		var acp = a.get_parent()
		if acp is Cable:
			hovertxt.show()
			hovertxt.hover_hint_text = acp.product_name

		if a.connection != null:
			a = a.connection

	if _will_show_controller_info(a):
		_display_node_info_over_hover(a)

	elif a is LogicControllerSocket:
		var pp = a.get_parent()
		if _will_show_controller_info(pp):
			hovertxt.show()
			_display_node_info_over_hover(pp)
			hovertxt.hover_hint_text += "\n"

		if pp is DeviceUnit\
		or pp is DeviceOutlet:
			hovertxt.show()
			hovertxt.hover_hint_text += "%-16s: [color=7FFFD4]%s[/color]" % [
				tr("Network Port"), a.port_id
			]

			if pp.logic_controller.is_vlan_enabled:
				var port_tags: Array = pp.logic_controller.vlanctl.vlan_port_tags.get(a.port_id, [])
				if len(port_tags) > 0:
					hovertxt.hover_hint_text += "\n%-16s: [color=00BFFF]%s[/color]" % [
						tr("VLAN Tags"), " ".join(port_tags)
					]

		elif pp is LinkOutlet:
			_display_link_outlet_info(pp)

	elif a is StickyNote:
		hovertxt.show()
		var pp = a.get_parent()
		if pp is DeviceUnit:
			_display_node_info_over_hover(pp)
			hovertxt.hover_hint_text += "\n"

		hovertxt.hover_hint_text += tr("Hit '{hotkey}' key to tear this note").format({hotkey = "T"})

	elif a is CableSlot:
		var pp = a.get_parent()
		if pp is InertBox:

			if pp.is_empty():
				hovertxt.show()
				hovertxt.hover_hint_text += tr("Hit '{hotkey}' key to tear up this box").format({hotkey = "T"})

	elif a is InertBox:

		if a.is_empty():
			hovertxt.show()
			hovertxt.hover_hint_text += tr("Hit '{hotkey}' key to tear up this box").format({hotkey = "T"})

	elif a is LinkOutlet:
		_display_link_outlet_info(a)

	elif a is ClickableArea2D:
		if a.is_visible_in_tree() and len(a.tooltip_text) > 0:
			hovertxt.show()
			hovertxt.hover_hint_text = tr(a.tooltip_text)


	_update_punchdown_hover_highlight()
	if _punchdown_hover_ks != null and not (curr_picked is UnterminatedSpool) and not _local_is_affixing\
	and not (curr_picked is Plug and curr_picked.get_parent() is DangleCable):
		hovertxt.show()
		hovertxt.hover_hint_text += "\n"
		hovertxt.hover_hint_text += tr("Hit '{hotkey}' to remove punchdown").format({hotkey = "F"})




func _display_link_outlet_info(a: LinkOutlet):
	if "Ghost" in a.name:

		return

	hovertxt.show()
	hovertxt.hover_hint_text += "%s %s %s" % [
		a.link_type, 
		tr("Outlet", "socket"), 
		a.serial_num, 
	]
	if a.linked:


		var link_lines: String = ""
		for idx in a.link_nps:
			var lnk: TowerNetworkLink = a.get_tower_link_for_socket(idx)
			if lnk == null:
				continue


			var prefix: String = "TowerLink" if a.sockets.size() == 1\
			else "TowerLink[%d]" % [idx + 1]
			link_lines += "%s [color=F0E68C]%s[/color]\n" % [prefix, lnk.link_descript]
			link_lines += tr("Link is [color=green]up[/color]") if lnk.active\
			else tr("Link is [color=red]down[/color]")
			link_lines += "\n"
		hovertxt.hover_hint_text = link_lines.strip_edges()

func _will_show_controller_info(a: Node2D):
	return (a is DeviceUnit
	or a is LCUOutlet
	or a is DeviceOutlet) and not a is InertBox

static func _rwn_build_tooltip_lines(lgctl) -> String:
	if not is_instance_valid(lgctl):
		return ""
	var rwn = lgctl.get("rwn_state")
	if rwn == null:
		return ""

	var out: String = ""
	var ifaces = rwn.get("interfaces")
	if ifaces is Dictionary:
		var raw_keys = ifaces.keys()
		if raw_keys is Array:
			var sorted_keys: Array[String] = []
			for k in raw_keys:
				sorted_keys.append(str(k))
			sorted_keys.sort()
			var ip_entries: Array[String] = []
			for if_name in sorted_keys:
				var cfg = ifaces.get(if_name)
				if cfg is Dictionary:
					if cfg.get("dhcp_enabled", false):
						out += "\n%-16s: %s" % ["DHCP " + if_name, RWN_DHCP.status(rwn, if_name)]
					var ip_int: int = int(cfg.get("ip_int", 0))
					if ip_int != 0:
						ip_entries.append("%s/%d" % [RWN_IPv4Utils.int_to_ip(ip_int), int(cfg.get("prefix", 0))])
			if not ip_entries.is_empty():
				var ip_text: String = ip_entries[0] if ip_entries.size() == 1 else "%s (+%d)" % [ip_entries[0], ip_entries.size() - 1]
				out += "\n%-16s: [color=%s]%s[/color]" % ["IPv4 Addr", LogicAddress.NW_COLOR, ip_text]

	var raw_gw = rwn.get("gateway_int")
	var gw_int: int = int(raw_gw) if raw_gw != null else 0
	if gw_int != 0:
		out += "\n%-16s: [color=%s]%s[/color]" % ["Gateway", LogicAddress.NW_COLOR, RWN_IPv4Utils.int_to_ip(gw_int)]

	var vlan_db = rwn.get("vlan_db")
	var swports = rwn.get("switchports")
	var has_custom_vlan: bool = false
	if vlan_db is Dictionary:
		for k in vlan_db.keys():
			if int(k) != 1:
				has_custom_vlan = true
				break
	var has_custom_port: bool = false
	if swports is Dictionary:
		for pk in swports.keys():
			var pcfg = swports.get(pk)
			if pcfg is Dictionary:
				if str(pcfg.get("mode", "access")) == "trunk" or int(pcfg.get("access_vlan", 1)) != 1 or int(pcfg.get("native_vlan", 1)) != 1:
					has_custom_port = true
					break
	if has_custom_vlan or has_custom_port:
		var vids: Array[int] = []
		if vlan_db is Dictionary:
			for k in vlan_db.keys():
				var vid: int = int(k)
				if not vids.has(vid):
					vids.append(vid)
		vids.sort()
		var vid_strs := PackedStringArray()
		for v in vids:
			vid_strs.append(str(v))
		if not vid_strs.is_empty():
			out += "\n%-16s: [color=00CCEE]%s[/color]" % ["VLANs", ", ".join(vid_strs)]

	return out


func _display_node_info_over_hover(a: Node2D):
	var lgctl: LogicController = null
	var pwctl: PowerController = null
	hovertxt.show()

	if not hovertxt.hover_hint_text.is_empty():
		hovertxt.hover_hint_text += "\n"

	if a is InertBox:
		_hide_hovertxt()
		return

	elif a is DeviceUnit:
		hovertxt.hover_hint_text += "[color=F0E68C]%s[/color]" % [a.product_name]
		lgctl = a.logic_controller
		pwctl = a.power_controller

	elif a is LCUOutlet:
		if a.socket.is_blocked:
			_hide_hovertxt()
			return
		hovertxt.hover_hint_text += "[color=F0E68C]%s[/color]" % [a.user.username]
		if len(a.logic_controller.live_programs) > 0:
			for p in a.logic_controller.live_programs:
				if is_instance_valid(p) and p is UserHosting:
					hovertxt.hover_hint_text += "\n - [color=FFB6C1]%s[/color]" % [p.get_fqdn()]
		lgctl = a.logic_controller

	elif a is DeviceOutlet:
		hovertxt.hover_hint_text += "[color=F0E68C]%s[/color]" % [a.outlet_name]
		lgctl = a.logic_controller

	else:
		_hide_hovertxt()
		return

	if a is DeviceUnit or a is DeviceOutlet:
		match a.condition:
			DeviceUnit.Condition.GENERAL_FAILURE:
				hovertxt.hover_hint_text += " ([color=ff2424]%s[/color])" % [tr("Malfunction")]
			DeviceUnit.Condition.OVERVOLTAGE_DAMAGE:
				hovertxt.hover_hint_text += " ([color=ff2424]%s[/color])" % [tr("Damaged by surge")]
			_:

				if pwctl != null:

					if pwctl.can_supply_power:


						if lgctl != null:
							if lgctl.os_running:

								hovertxt.hover_hint_text += " ([color=00EE00]%s[/color]: %dW)" % [tr("Powered"), pwctl.displayed_load]
							else:

								hovertxt.hover_hint_text += " ([color=999777]%s[/color]: %dW)" % [tr("Suspended"), pwctl.displayed_load]
						else:

							hovertxt.hover_hint_text += " ([color=00EE00]%s[/color]: %dW)" % [tr("Powered"), pwctl.displayed_load]
					else:

						hovertxt.hover_hint_text += " ([color=778899]%s[/color])" % [tr("Unpowered")]

				elif lgctl != null:

					if lgctl.os_running:
						hovertxt.hover_hint_text += " ([color=00EE00]%s[/color])" % [tr("Powered")]
					else:
						hovertxt.hover_hint_text += " ([color=778899]%s[/color])" % [tr("Unpowered")]

	if lgctl != null:
		hovertxt.hover_hint_text += "\n%-16s: %s" % [
			tr("Hardware Addr").left(16), 
			LogicAddress.colorize_addr(lgctl.hardware_address)
		]
		if not lgctl.network_address.is_empty():
			hovertxt.hover_hint_text += "\n%-16s: %s" % [
				tr("Network Addr").left(16), 
				LogicAddress.colorize_addr(lgctl.network_address)
			]

		var rwn_lines: String = _rwn_build_tooltip_lines(lgctl)
		if not rwn_lines.is_empty():
			hovertxt.hover_hint_text += rwn_lines

		var ipx: int = 1
		for dns_server_addr in lgctl.networkctl.designated_dns_servers:
			hovertxt.hover_hint_text += "\n%-16s: %s" % [
				("%s %d" % [
					tr("DNS Addr"), ipx
				]).left(16), 
				LogicAddress.colorize_addr(dns_server_addr)
			]
			ipx += 1

	if a is DeviceUnit\
	and a.defect_possibility:
		var rlf: float = a.reliability_flt

		var rlcs: String
		var safadv: String
		if a.warranty_period_remaining > 0:
			hovertxt.hover_hint_text += "\n%-16s: %s %s" % [
				tr("Warranty").left(16), 
				a.warranty_period_remaining, 
				tr("day")
			]
			rlcs = "00aaee"
			safadv = "[color=green]%s[/color]" % [tr("No risk")]
		else:
			hovertxt.hover_hint_text += "\n%-16s: [color=ff2424]%s[/color]" % [
				tr("Warranty").left(16), 
				tr("Expired"), 
			]
			rlcs = MathUtils.get_discrete_level_from_float(HIGH_BLUE_COLARR, rlf).to_html(false)
			safadv = "[color=yellow]%s[/color]" % [tr("Caution")]

		hovertxt.hover_hint_text += "\n%-16s: [color=%s]%d[/color]%% (%s)" % [
			tr("Reliability").left(16), 
			rlcs, 
			roundi(rlf * 100), 
			safadv, 
		]

		if CurrentSession.game_world.play_options.reliability_failure_mode == "rng":
			var fc: float = a.rng_fail_chance
			if fc > 0.0:
				var fcs: String = MathUtils.get_discrete_level_from_float(
					HIGH_BLUE_COLARR, 1.0 - fc
				).to_html(false)
				hovertxt.hover_hint_text += "\n%-16s: [color=%s]%.2f[/color]%%" % [
					tr("Failure risk").left(16), 
					fcs, 
					fc * 100, 
				]


	if a is DeviceUnit and a.mount_type != DeviceUnit.MountType.NA:
		if a.fixed:

			hovertxt.hover_hint_text += "\n%-16s: [color=cc3333]%s[/color]" % [
				tr("Mount").left(16), 
				tr("Locked due to cables")
			]
		elif a.is_mount_locked:
			hovertxt.hover_hint_text += "\n%-16s: [color=cc6600]%s[/color]" % [
				tr("Mount").left(16), 
				tr("Press F to unlock")
			]
		elif a.base_mounted_area != null:
			hovertxt.hover_hint_text += "\n%-16s: [color=66aa66]%s[/color]" % [
				tr("Mount").left(16), 
				tr("Press F to lock in")
			]

func _on_multiplayer_input_mouse_waked():
	if _is_hovertxt_managed_by_held_item():
		return
	_hide_hovertxt()


func _is_hovertxt_managed_by_held_item() -> bool:
	if not is_instance_valid(curr_picked):
		return false
	if curr_picked is UnterminatedSpool:
		return true
	if curr_picked is Plug and curr_picked.get_parent() is Cable:
		return true
	return false

@rpc("authority", "call_local", "unreliable")
func show_hint(msg: String, fontcol: Color):
	var node_name: String = "hint_%s" % [hash(msg)]

	if has_node(node_name):

		return

	var evl: Label = preload("res://scenes/ui/base/in_world_hints/in_world_eva_labels.tscn").instantiate()
	evl.name = node_name
	evl.text = msg
	evl.position.y = -10
	evl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	evl.add_theme_color_override(
		"font_color", fontcol, 
	)
	self.add_child(evl)

var draw_ruler: bool = false
var ruler_start: Vector2



var _t_highlighted_node: Node2D = null

func _on_multiplayer_input_t_pressed(with_ctrl: bool):
	if with_ctrl:
		return
	ruler_start = global_position
	draw_ruler = true
	rulerlbl.show()

	if multiplayer.get_unique_id() == peer_id:
		grid_ov.show()

	_apply_held_cable_highlight()

func _on_multiplayer_input_t_released():
	draw_ruler = false
	rulerlbl.text = ""
	rulerlbl.hide()
	queue_redraw()

	if multiplayer.get_unique_id() == peer_id:
		grid_ov.hide()

	_clear_held_cable_highlight()







func _apply_held_cable_highlight() -> void :
	if not (curr_picked is Plug):
		return
	var parent: Node = curr_picked.get_parent()
	if parent is GraphLinkCable:
		_t_highlighted_node = parent as GraphLinkCable
		(parent as GraphLinkCable).set_highlight(true)
		var c: = parent as GraphLinkCable
		if is_instance_valid(c.end_a) and c.end_a is Plug:
			(c.end_a as Plug).set_highlight(true)
		if is_instance_valid(c.end_b) and c.end_b is Plug:
			(c.end_b as Plug).set_highlight(true)
	elif parent is DangleCable:
		var grand: Node = parent.get_parent()
		if not (grand is TrayAffixedLink):
			return
		_t_highlighted_node = grand as TrayAffixedLink
		(grand as TrayAffixedLink).set_highlight(true)
		var link: = grand as TrayAffixedLink
		var plugs: Array = link.get_plug_nodes()
		for p in plugs:
			if is_instance_valid(p) and p is Plug:
				(p as Plug).set_highlight(true)



func _clear_held_cable_highlight() -> void :
	if is_instance_valid(_t_highlighted_node):
		if _t_highlighted_node is GraphLinkCable:
			var c: = _t_highlighted_node as GraphLinkCable
			(c as GraphLinkCable).set_highlight(false)
			if is_instance_valid(c.end_a) and c.end_a is Plug:
				(c.end_a as Plug).set_highlight(false)
			if is_instance_valid(c.end_b) and c.end_b is Plug:
				(c.end_b as Plug).set_highlight(false)
		elif _t_highlighted_node is TrayAffixedLink:
			var link: = _t_highlighted_node as TrayAffixedLink
			(link as TrayAffixedLink).set_highlight(false)
			var plugs: Array = link.get_plug_nodes()
			for p in plugs:
				if is_instance_valid(p) and p is Plug:
					(p as Plug).set_highlight(false)
	_t_highlighted_node = null


var _rotwn: Tween
func _on_r_pressed_server():
	if _rotwn is Tween and _rotwn.is_running():
		return

	if curr_picked is PickableRigidBody2D:
		curr_picked.global_rotation = snapped(curr_picked.global_rotation, (PI / 2))
		_rotwn = create_tween()
		_rotwn.tween_property(
			curr_picked, "global_rotation", 
			PI / 2, 0.3
		).as_relative()

func _on_r_released_server():
	pass

func _on_g_pressed():
	grid_ov.show()

func _on_g_released():
	if not draw_ruler:
		grid_ov.hide()

















enum SpoolAffixState{
	IDLE, 
	WAITING_FOR_ENTRY, 
	IN_TRAY, 
	OUT_TRAY, 
	STARTED_FROM_PUNCHDOWN, 
}


var _affix_state: SpoolAffixState = SpoolAffixState.IDLE
var _affix_start_world_pos: Vector2

var _affix_keystone_at_start: KeystoneSocket = null


var _affix_socket_at_start: Socket = null



var _affix_waypoints: Array = []



var _affix_active_area: Area2D = null

var _cable_affix_limit: float = 0.0


var _local_is_affixing: bool = false

var _preview_from_punchdown: bool = false


var _preview_start_keystone: KeystoneSocket = null

var _hovered_patch_panel: PatchPanel = null

var _punchdown_hover_ks: KeystoneSocket = null


const PATCH_CABLE_MAX_LENGTH: float = 1000.0

const CABLE_AFFIX_EXCESS_MIN: float = 100.0

const PATCH_CABLE_WARN_LENGTH: float = 700.0




var _preview_state: SpoolAffixState = SpoolAffixState.IDLE
var _preview_start_world_pos: Vector2
var _preview_waypoints: Array = []

var _preview_active_area: Area2D = null
var _preview_color: Color = Color.WHITE
var _preview_in_patch_mode: bool = false



var _ghost_plug: Plug = null



var _spool_socket_highlight: Socket = null


var _spool_compatibles: Array = []
var _spool_compat_src: UnterminatedSpool = null



func _apply_affix_length_color(label: Label, dist_px: float) -> void :
	if dist_px >= TrayAffixedLink.MAX_INTERTRAY_LENGTH:
		label.add_theme_color_override("font_color", Color(1.0, 0.2, 0.2))
	elif dist_px > TrayAffixedLink.DEFAULT_MAX_CABLE_LENGTH:
		label.add_theme_color_override("font_color", Color(1.0, 1.0, 0.2))
	else:
		label.remove_theme_color_override("font_color")




func _on_f_pressed_local() -> void :




	pass

func _on_f_released_local() -> void :
	if _local_is_affixing:
		var lc: GraphLinkCable = _get_held_graph_cable()
		if lc != null\
		and _preview_state == SpoolAffixState.OUT_TRAY\
		and _preview_total_cable_length() > lc.cable_length:
			return
		_stop_local_affix_preview()
		return

	var held_cable: GraphLinkCable = _get_held_graph_cable()
	if not (curr_picked is UnterminatedSpool) and held_cable == null:
		return

	if curr_picked is UnterminatedSpool:
		var pd_start: = _detect_punchdown_area_at_mouse()
		if pd_start[1] != null:
			var test_plug: Plug = (curr_picked as UnterminatedSpool).end_termination_ps.instantiate()
			var compatible: bool = (pd_start[1] as KeystoneSocket).type in test_plug.compatibles
			test_plug.free()
			if not compatible:
				return
		_local_is_affixing = true
		_preview_color = (curr_picked as UnterminatedSpool).applied_color
		_cable_affix_limit = 0.0
		_preview_waypoints.clear()
		_preview_active_area = null
		rulerlbl.show()
		_affix_len2_label.hide()
		if pd_start[1] != null:
			_preview_state = SpoolAffixState.STARTED_FROM_PUNCHDOWN
			_preview_from_punchdown = true
			_preview_start_world_pos = (pd_start[0] as Area2D).global_position
			_preview_start_keystone = pd_start[1] as KeystoneSocket
		else:
			_preview_in_patch_mode = true
			_preview_state = SpoolAffixState.WAITING_FOR_ENTRY
			_preview_from_punchdown = false
			_preview_start_world_pos = global_position
			_preview_start_keystone = null
			var _spool: = curr_picked as UnterminatedSpool
			_spawn_ghost_plug(_preview_start_world_pos, 
				_spool.end_termination_ps.resource_path, 
				_spool.applied_color)

	elif not get_tree().get_nodes_in_group("cable_affixers").is_empty():



		if _detect_punchdown_area_at_mouse()[1] != null:
			return
		_local_is_affixing = true
		_preview_color = held_cable.cable_color
		_cable_affix_limit = held_cable.cable_length
		_preview_waypoints.clear()
		_preview_active_area = null
		_preview_state = SpoolAffixState.WAITING_FOR_ENTRY
		_preview_from_punchdown = false
		_preview_start_world_pos = global_position
		_preview_start_keystone = null
		rulerlbl.show()
		_affix_len2_label.hide()
		_spawn_ghost_plug(_preview_start_world_pos, 
			(curr_picked as Plug).scene_file_path, 
			held_cable.cable_color)

func _stop_local_affix_preview() -> void :
	_local_is_affixing = false
	_preview_state = SpoolAffixState.IDLE
	_preview_from_punchdown = false
	_preview_start_keystone = null
	_preview_waypoints.clear()
	_preview_active_area = null
	_preview_in_patch_mode = false
	_cable_affix_limit = 0.0
	_destroy_ghost_plug()
	_affix_len2_label.text = ""
	_affix_len2_label.hide()
	rulerlbl.remove_theme_color_override("font_color")
	if not draw_ruler:
		rulerlbl.text = ""
		rulerlbl.hide()
	queue_redraw()




func _spawn_ghost_plug(world_pos: Vector2, plug_scene_path: String, color: Color = Color.WHITE) -> void :
	_destroy_ghost_plug()
	var ps: PackedScene = load(plug_scene_path)
	if ps == null:
		return
	var plug: Plug = ps.instantiate()
	if plug == null:
		return
	plug.name = "GhostPlug"
	plug.top_level = true
	plug.z_as_relative = false
	plug.z_index = 4000
	plug.freeze = true
	add_child(plug)
	plug.global_position = world_pos
	plug.apply_color(color)
	plug.modulate = Color(1, 1, 1, 0.2)
	_ghost_plug = plug

func _destroy_ghost_plug() -> void :
	if is_instance_valid(_ghost_plug):
		_ghost_plug.queue_free()
	_ghost_plug = null




func _on_f_pressed_server() -> void :
	assert (multiplayer.is_server())








	if curr_picked is Plug and curr_picked.get_parent() is DangleCable:
		_remove_held_affixed_link()
		return

	if not (curr_picked is UnterminatedSpool) and _affix_state == SpoolAffixState.IDLE:
		var ks: KeystoneSocket = _detect_punched_keystone_at_mouse()
		if ks != null and is_instance_valid(ks.punchdown_link):
			ks.punchdown_link.remove_link.rpc()
			return



	if curr_picked == null and _affix_state == SpoolAffixState.IDLE:
		var hovered = cast_and_detect_from_self_position()
		if hovered is DeviceUnit and hovered.base_mounted_area != null and not hovered.fixed:
			hovered.toggle_mount_lock()
			$ScrewDriver.play()

			if is_instance_valid(hovered):
				hovertxt.hover_hint_text = ""
				_display_node_info_over_hover(hovered)
			return




func _on_f_released_server() -> void :
	assert (multiplayer.is_server())

	if _affix_state != SpoolAffixState.IDLE:

		if _affix_state in [SpoolAffixState.OUT_TRAY, SpoolAffixState.WAITING_FOR_ENTRY]:
			var held_cable_fin: GraphLinkCable = _get_held_graph_cable()
			if held_cable_fin != null:
				if _affix_waypoints.is_empty():
					_reset_affix_state()
					return


				var start_d: float = _affix_start_world_pos.distance_to(_affix_waypoints[0].world_pos)
				var inter_d: float = _inter_tray_span_length(_affix_waypoints)
				var end_d: float = (_affix_waypoints.back().world_pos as Vector2).distance_to(global_position)
				if start_d + inter_d + end_d > held_cable_fin.cable_length:
					return
				_finalize_cable_affix()
			elif curr_picked is UnterminatedSpool:
				var patch_dist: = _affix_start_world_pos.distance_to(global_position)
				if patch_dist <= PATCH_CABLE_MAX_LENGTH and _affix_waypoints.is_empty():
					_finalize_patch_cable(patch_dist, curr_picked as UnterminatedSpool)
					_reset_affix_state()
					return
				if _affix_keystone_at_start != null:
					var pd_at_end: = _detect_punchdown_area_at_mouse()
					if pd_at_end[1] != null:
						_finalize_keystone_to_keystone_punchdown(pd_at_end[1] as KeystoneSocket)
					else:
						_finalize_keystone_punchdown_reversed()
				else:
					if _affix_waypoints.is_empty():
						_reset_affix_state()
					else:
						var pd_result: = _detect_punchdown_area_at_mouse()
						if pd_result[1] != null:
							_finalize_keystone_punchdown(pd_result[1] as KeystoneSocket)
						else:
							_finalize_spool_affix()
			else:
				_reset_affix_state()
		else:
			_reset_affix_state()
		return


	var held_cable: GraphLinkCable = _get_held_graph_cable()
	if not (curr_picked is UnterminatedSpool) and held_cable == null:
		return

	if held_cable != null:

		if get_tree().get_nodes_in_group("cable_affixers").is_empty():
			return
		_cable_affix_limit = held_cable.cable_length
		_affix_state = SpoolAffixState.WAITING_FOR_ENTRY
		_affix_start_world_pos = global_position
		_affix_waypoints.clear()
		_affix_socket_at_start = _detect_socket_at(global_position)
		return

	var pd_start: = _detect_punchdown_area_at_mouse()
	if pd_start[1] != null:
		var ks: KeystoneSocket = pd_start[1] as KeystoneSocket
		var test_plug: Plug = (curr_picked as UnterminatedSpool).end_termination_ps.instantiate()
		var compatible: bool = ks.type in test_plug.compatibles
		test_plug.free()
		if not compatible:
			show_hint.rpc(tr("Incompatible cable type"), Color(0.9, 0.1, 0.1))
			return
		_affix_state = SpoolAffixState.STARTED_FROM_PUNCHDOWN
		_affix_keystone_at_start = ks
		_affix_start_world_pos = ks.punchdown_area.global_position
		_affix_waypoints.clear()
		return

	_affix_state = SpoolAffixState.WAITING_FOR_ENTRY
	_preview_state = SpoolAffixState.WAITING_FOR_ENTRY
	_affix_start_world_pos = global_position
	_affix_waypoints.clear()

	_affix_socket_at_start = _detect_socket_at(global_position)


func _remove_held_affixed_link() -> void :
	assert (multiplayer.is_server())
	var dangle: DangleCable = curr_picked.get_parent()
	var affixed_link = dangle.get_parent()
	if not (affixed_link is TrayAffixedLink):
		return


	var held_plug: Plug = curr_picked as Plug
	var total_length: float = 0.0
	var sd: DangleCable = affixed_link._start_dangle
	var ed: DangleCable = affixed_link._end_dangle

	if sd != null:
		total_length += sd.cable_length
	if ed != null:
		total_length += ed.cable_length
	for i in range(1, affixed_link._waypoint_anchor_pos.size()):
		total_length += affixed_link._waypoint_anchor_pos[i - 1].distance_to(
			affixed_link._waypoint_anchor_pos[i])

	var color_variant: Color = held_plug.applied_color


	drop_curr_picked()


	affixed_link.remove_link.rpc()


	if held_plug.get_cable_make_scene() != null and total_length < 1000.0:
		_create_patch_cable_at_mouse(total_length, held_plug, color_variant)
	elif held_plug.ripped_cable_ps != null and total_length >= 1000.0:
		_create_ripped_spool_at_mouse(held_plug, color_variant, ceili(total_length))


func _create_patch_cable_at_mouse(length: float, plug: Plug, color: Color) -> void :
	var new_cable: GraphLinkCable = plug.get_cable_make_scene().instantiate()
	new_cable.color_variant = color
	new_cable.cable_length = length
	new_cable.product_name += " %s" % [ceili(length)]
	CurrentSession.game_world.component_nodes.add_child(new_cable, true)





	new_cable._set_peercl.rpc(length)
	new_cable.end_a.global_position = global_position
	new_cable.end_b.global_position = global_position
	new_cable.reposition(global_position)


func _create_ripped_spool_at_mouse(plug: Plug, _color: Color, rip_length: int) -> void :
	var ripped = plug.ripped_cable_ps.instantiate()
	CurrentSession.game_world.component_nodes.add_child(ripped, true)
	if ripped is Plug:
		(ripped as Plug).apply_color(_color)
	ripped.reposition(global_position)
	if "ripped_length" in ripped:
		ripped.ripped_length = rip_length


func _finalize_patch_cable(distance: float, spool: UnterminatedSpool) -> void :
	if distance <= 0.0:
		return
	elif not spool.can_affix(distance):
		show_hint.rpc(tr("Insufficient cable length"), Color(0.9, 0.1, 0.1))
		_reset_affix_state()
		return

	var test_plug = spool.end_termination_ps.instantiate()
	var plug: Plug = test_plug as Plug
	var make_scene = plug.get_cable_make_scene()
	test_plug.free()
	if make_scene == null:
		return

	spool.use_length(distance)


	if not Input.is_action_pressed("primary"):
		drop_curr_picked()
	cutting_clip.play()

	var inst = make_scene.instantiate()
	var cable: GraphLinkCable = inst as GraphLinkCable
	cable.cable_length = distance
	cable.color_variant = spool.applied_color
	cable.product_name += " %d" % ceili(distance)
	CurrentSession.game_world.component_nodes.add_child(cable, true)


	cable._set_peercl.rpc(distance)
	cable.end_a.global_position = _affix_start_world_pos
	cable.end_b.global_position = global_position
	cable.reposition(global_position)




	_plug_cable_end_when_ready(cable, cable.end_a as Plug, _affix_socket_at_start)
	_plug_cable_end_when_ready(cable, cable.end_b as Plug, _detect_socket_at(global_position))




func _detect_socket_at(world_pos: Vector2) -> Socket:
	var space_state: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	for hit in Cast2DIntersect.pointcast_detached(space_state, world_pos):
		if hit is Socket and not hit is KeystoneSocket and hit.connection == null:
			return hit
	return null





func _plug_cable_end_when_ready(cable: GraphLinkCable, end_plug: Plug, socket: Socket) -> void :
	if socket == null:
		return
	cable.cable_created.connect(
		func():
			if is_instance_valid(socket) and socket.connection == null\
			and socket.compatible_with(end_plug):
				end_plug.srv_handle_pickup(socket), 
		CONNECT_ONE_SHOT, 
	)





func _plug_dangle_end_when_ready(dangle: DangleCable, socket: Socket) -> void :
	if socket == null or not is_instance_valid(dangle):
		return
	var do_plug: = func():
		if is_instance_valid(socket) and socket.connection == null\
		and is_instance_valid(dangle.plug) and socket.compatible_with(dangle.plug):
			dangle.plug.srv_handle_pickup(socket)
	if dangle.plug != null:
		do_plug.call()
	else:
		dangle.cable_created.connect(do_plug, CONNECT_ONE_SHOT)


func _finalize_spool_affix() -> void :
	assert (multiplayer.is_server())
	assert (curr_picked is UnterminatedSpool)
	assert (_affix_waypoints.size() >= 2 and _affix_waypoints.size() % 2 == 0)

	var spool: UnterminatedSpool = curr_picked
	var affix_end_world_pos: Vector2 = global_position

	if not _check_affix_capacity(_affix_waypoints):
		_reset_affix_state()
		return

	var entry_d: float = _affix_start_world_pos.distance_to(_affix_waypoints[0].world_pos)
	var inter_d: float = _inter_tray_span_length(_affix_waypoints)
	var exit_d: float = _affix_waypoints.back().world_pos.distance_to(affix_end_world_pos)
	var total_needed: float = entry_d + inter_d + exit_d

	if not spool.can_affix(total_needed):
		show_hint.rpc(tr("Insufficient cable length"), Color(0.9, 0.1, 0.1))
		_reset_affix_state()
		return


	spool.use_length(total_needed)



	var spool_is_empty: bool = spool.remaining_length <= 0
	drop_curr_picked()



	var first_tray: CableTray = _affix_waypoints[0].tray
	var link: = first_tray.create_affixed_link(
		_affix_waypoints, 
		_affix_start_world_pos, 
		affix_end_world_pos, 
		spool.end_termination_ps.resource_path, 
		spool.start_termination_ps.resource_path, 
		spool.applied_color, 
		spool.color_plug_ends, 
		spool.cable_width, 
	)


	if link != null:
		_plug_dangle_end_when_ready(link._start_dangle, _affix_socket_at_start)
		_plug_dangle_end_when_ready(link._end_dangle, _detect_socket_at(affix_end_world_pos))


	if spool_is_empty:
		spool.queue_free()

	_reset_affix_state()





func _finalize_cable_affix() -> void :
	assert (multiplayer.is_server())
	assert (_affix_waypoints.size() >= 2 and _affix_waypoints.size() % 2 == 0)

	var cable: GraphLinkCable = _get_held_graph_cable()
	assert (cable != null)

	if not _check_affix_capacity(_affix_waypoints):
		_reset_affix_state()
		return

	var span: float = _inter_tray_span_length(_affix_waypoints)
	if span > cable.cable_length:
		show_hint.rpc(tr("Cable too short for this route"), Color(0.9, 0.1, 0.1))
		_reset_affix_state()
		return




	var held_plug: Plug = curr_picked as Plug
	var other_plug: Node2D = cable.end_a if cable.end_b == held_plug else cable.end_b
	var start_plug_path: String = held_plug.scene_file_path
	var end_plug_path: String = other_plug.scene_file_path





	var cable_color: Color = cable.cable_color
	var cable_width: float = cable.cable_width
	var color_plug_ends: bool = cable.cable_color != Color("ffffff")
	var original_cable_length: float = cable.cable_length



	held_plug.drop(Vector2.ZERO, true)
	curr_picked = null
	cable.queue_free()

	var affix_end_world_pos: Vector2 = global_position
	var first_tray: CableTray = _affix_waypoints[0].tray
	var link: = first_tray.create_affixed_link(
		_affix_waypoints, 
		_affix_start_world_pos, 
		affix_end_world_pos, 
		start_plug_path, 
		end_plug_path, 
		cable_color, 
		color_plug_ends, 
		cable_width, 
	)


	if link != null:
		_plug_dangle_end_when_ready(link._start_dangle, _affix_socket_at_start)
		_plug_dangle_end_when_ready(link._end_dangle, _detect_socket_at(affix_end_world_pos))



	var entry_d: float = _affix_start_world_pos.distance_to(
		_affix_waypoints[0].world_pos as Vector2)
	var exit_d: float = (_affix_waypoints.back().world_pos as Vector2).distance_to(
		affix_end_world_pos)
	var excess: float = original_cable_length - entry_d - span - exit_d

	if excess >= CABLE_AFFIX_EXCESS_MIN and held_plug.ripped_cable_ps != null:
		_create_ripped_spool_at_mouse(held_plug, cable_color, ceili(excess))

	_reset_affix_state()




func _finalize_keystone_punchdown(keystone: KeystoneSocket) -> void :
	assert (multiplayer.is_server())
	assert (curr_picked is UnterminatedSpool)
	assert (_affix_waypoints.size() >= 2 and _affix_waypoints.size() % 2 == 0)

	var spool: UnterminatedSpool = curr_picked
	var keystone_world_pos: Vector2 = keystone.punchdown_area.global_position

	var test_plug: Plug = spool.end_termination_ps.instantiate()
	var plug_compatible: bool = keystone.type in test_plug.compatibles
	test_plug.free()
	if not plug_compatible:
		show_hint.rpc(tr("Incompatible cable type"), Color(0.9, 0.1, 0.1))
		_reset_affix_state()
		return

	var last_exit_pos: Vector2 = (_affix_waypoints.back().area as Area2D).global_position
	if last_exit_pos.distance_to(keystone_world_pos) >= TrayAffixedLink.MAX_INTERTRAY_LENGTH:
		show_hint.rpc(tr("Punchdown too far from tray exit"), Color(0.9, 0.1, 0.1))
		_reset_affix_state()
		return

	var entry_d: float = _affix_start_world_pos.distance_to(_affix_waypoints[0].world_pos)
	var inter_d: float = _inter_tray_span_length(_affix_waypoints)
	var exit_d: float = _affix_waypoints.back().world_pos.distance_to(keystone_world_pos)
	var total_needed: float = entry_d + inter_d + exit_d

	if not spool.can_affix(total_needed):
		show_hint.rpc(tr("Insufficient cable length"), Color(0.9, 0.1, 0.1))
		_reset_affix_state()
		return

	if not _check_affix_capacity(_affix_waypoints):
		_reset_affix_state()
		return


	spool.use_length(total_needed)



	var spool_is_empty: bool = spool.remaining_length <= 0
	drop_curr_picked()


	var first_tray: CableTray = _affix_waypoints[0].tray
	first_tray.create_keystone_affix_link(
		_affix_waypoints, 
		_affix_start_world_pos, 
		keystone, 
		spool, 
	)


	if spool_is_empty:
		spool.queue_free()

	_reset_affix_state()





func _finalize_keystone_punchdown_reversed() -> void :
	assert (multiplayer.is_server())
	assert (curr_picked is UnterminatedSpool)
	assert (_affix_keystone_at_start != null)
	assert (_affix_waypoints.size() >= 2 and _affix_waypoints.size() % 2 == 0)

	var spool: UnterminatedSpool = curr_picked
	var reversed_wps: Array = _affix_waypoints.duplicate()
	reversed_wps.reverse()

	if not _check_affix_capacity(reversed_wps):
		_reset_affix_state()
		return

	var entry_d: float = _affix_start_world_pos.distance_to(reversed_wps.back().world_pos)
	var inter_d: float = _inter_tray_span_length(reversed_wps)
	var exit_d: float = reversed_wps[0].world_pos.distance_to(global_position)
	var total_needed: float = entry_d + inter_d + exit_d

	if not spool.can_affix(total_needed):
		show_hint.rpc(tr("Insufficient cable length"), Color(0.9, 0.1, 0.1))
		_reset_affix_state()
		return


	spool.use_length(total_needed)



	var spool_is_empty: bool = spool.remaining_length <= 0
	drop_curr_picked()

	var first_tray: CableTray = reversed_wps[0].tray
	first_tray.create_keystone_affix_link(
		reversed_wps, 
		global_position, 
		_affix_keystone_at_start, 
		spool, 
	)


	if spool_is_empty:
		spool.queue_free()

	_reset_affix_state()





func _finalize_keystone_to_keystone_punchdown(end_ks: KeystoneSocket) -> void :
	assert (multiplayer.is_server())
	assert (curr_picked is UnterminatedSpool)
	assert (_affix_keystone_at_start != null)
	assert (_affix_waypoints.size() >= 2 and _affix_waypoints.size() % 2 == 0)

	var spool: UnterminatedSpool = curr_picked
	var end_ks_world_pos: Vector2 = end_ks.punchdown_area.global_position


	var test_plug: Plug = spool.end_termination_ps.instantiate()
	var plug_compatible: bool = end_ks.type in test_plug.compatibles
	test_plug.free()
	if not plug_compatible:
		show_hint.rpc(tr("Incompatible cable type"), Color(0.9, 0.1, 0.1))
		_reset_affix_state()
		return


	var last_exit_pos: Vector2 = _affix_waypoints.back().world_pos
	if last_exit_pos.distance_to(end_ks_world_pos) >= TrayAffixedLink.MAX_INTERTRAY_LENGTH:
		show_hint.rpc(tr("Punchdown too far from tray exit"), Color(0.9, 0.1, 0.1))
		_reset_affix_state()
		return


	var entry_d: float = _affix_start_world_pos.distance_to(_affix_waypoints[0].world_pos)
	var inter_d: float = _inter_tray_span_length(_affix_waypoints)
	var exit_d: float = _affix_waypoints.back().world_pos.distance_to(end_ks_world_pos)
	var total_needed: float = entry_d + inter_d + exit_d

	if not spool.can_affix(total_needed):
		show_hint.rpc(tr("Insufficient cable length"), Color(0.9, 0.1, 0.1))
		_reset_affix_state()
		return

	if not _check_affix_capacity(_affix_waypoints):
		_reset_affix_state()
		return


	spool.use_length(total_needed)



	var spool_is_empty: bool = spool.remaining_length <= 0
	drop_curr_picked()

	var first_tray: CableTray = _affix_waypoints[0].tray
	first_tray.create_keystone_to_keystone_link(
		_affix_waypoints, 
		_affix_keystone_at_start, 
		end_ks, 
		spool, 
	)


	if spool_is_empty:
		spool.queue_free()

	_reset_affix_state()


func _reset_affix_state() -> void :
	_affix_state = SpoolAffixState.IDLE
	_affix_waypoints.clear()
	_affix_active_area = null
	_affix_keystone_at_start = null
	_affix_socket_at_start = null
	_cable_affix_limit = 0.0




func _check_affix_capacity(waypoints: Array) -> bool:
	var ci: = 0
	while ci + 1 < waypoints.size():
		var seg_tray: CableTray = waypoints[ci].tray
		var entry_area: Area2D = waypoints[ci].area as Area2D
		var cable_side: String = seg_tray._area_side(entry_area)
		var used_count: int = seg_tray._side_cols.get(cable_side, []).size()
		var max_capacity: int = seg_tray._side_max_columns(cable_side)
		if used_count >= max_capacity:
			show_hint.rpc(tr("Cable tray is full on this side"), Color(0.9, 0.1, 0.1))
			return false
		ci += 2
	return true














func _update_affix_monitoring() -> void :
	var result: Array = _detect_tray_area_at_mouse()
	var area: Area2D = result[0]
	var tray: CableTray = result[1]








	match _affix_state:
		SpoolAffixState.WAITING_FOR_ENTRY, SpoolAffixState.STARTED_FROM_PUNCHDOWN:
			if area == null:
				return

			if _affix_start_world_pos.distance_to(area.global_position) >= TrayAffixedLink.MAX_INTERTRAY_LENGTH:
				return
			_affix_waypoints.append({"area": area, "tray": tray, "world_pos": area.global_position})
			_affix_active_area = null
			_affix_state = SpoolAffixState.IN_TRAY

		SpoolAffixState.IN_TRAY:
			var entry_wp: Dictionary = _affix_waypoints.back()
			if area == null:

				if _affix_active_area == null:

					_affix_waypoints.pop_back()
					if not _affix_waypoints.is_empty():


						_affix_state = SpoolAffixState.OUT_TRAY
					else:
						_affix_state = SpoolAffixState.STARTED_FROM_PUNCHDOWN\
						if _affix_keystone_at_start != null\
						else SpoolAffixState.WAITING_FOR_ENTRY
				else:

					var new_pos: Vector2 = _affix_active_area.global_position
					if _cable_affix_limit > 0:
						var potential: float = _inter_tray_span_length(_affix_waypoints)\
						+ entry_wp.world_pos.distance_to(new_pos)
						if potential > _cable_affix_limit:
							return
					_affix_waypoints.append({"area": _affix_active_area, "tray": entry_wp.tray, "world_pos": new_pos})
					_affix_active_area = null
					_affix_state = SpoolAffixState.OUT_TRAY
			elif tray == entry_wp.tray:

				if area == entry_wp.area:
					_affix_active_area = null
				else:
					_affix_active_area = area



		SpoolAffixState.OUT_TRAY:
			if area == null:
				return
			var last_exit: Dictionary = _affix_waypoints.back()
			if tray == last_exit.tray:



				_affix_waypoints.pop_back()
				_affix_active_area = null
				_affix_state = SpoolAffixState.IN_TRAY
			else:

				var new_pos: Vector2 = area.global_position
				if last_exit.world_pos.distance_to(new_pos) >= TrayAffixedLink.MAX_INTERTRAY_LENGTH:
					return
				if _cable_affix_limit > 0:
					var potential: float = _inter_tray_span_length(_affix_waypoints)\
					+ last_exit.world_pos.distance_to(new_pos)
					if potential > _cable_affix_limit:
						return
				_affix_waypoints.append({"area": area, "tray": tray, "world_pos": new_pos})
				_affix_active_area = null
				_affix_state = SpoolAffixState.IN_TRAY



func _play_thud() -> void :
	var idx: int = randi() % 4
	var player: AudioStreamPlayer2D = thuds_audiostreams.get_child(idx)
	if player != null:
		player.play()





func _detect_tray_area_at_mouse() -> Array:
	var space_state: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var hits: Array = Cast2DIntersect.pointcast_detached(
		space_state, 
		global_position, 
		4294967295, 
	)
	for hit in hits:
		if hit is Area2D and hit.get_parent() is CableTray:
			return [hit, hit.get_parent() as CableTray]
	return [null, null]





func _detect_punchdown_area_at_mouse() -> Array:
	var space_state: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var hits: Array = Cast2DIntersect.pointcast_detached(
		space_state, 
		global_position, 
		4294967295, 
	)
	for hit in hits:
		if hit is Area2D and hit.name == "PunchdownArea"\
		and hit.get_parent() is KeystoneSocket:
			var ks: KeystoneSocket = hit.get_parent()
			if not ks.is_punched_down:
				return [hit, ks]
	return [null, null]




func _get_held_graph_cable() -> GraphLinkCable:
	if curr_picked is Plug:
		var c = curr_picked.get_parent()
		if c is GraphLinkCable:
			return c as GraphLinkCable
	return null





func _inter_tray_span_length(wps: Array) -> float:
	var total: = 0.0
	for i in range(1, wps.size()):
		total += (wps[i - 1].world_pos as Vector2).distance_to(wps[i].world_pos)
	return total



func _preview_inter_tray_length() -> float:
	return _inter_tray_span_length(_preview_waypoints)









func _preview_total_cable_length() -> float:
	var wps: Array = _preview_waypoints
	if wps.is_empty():
		return _preview_start_world_pos.distance_to(global_position)
	var entry_d: float = _preview_start_world_pos.distance_to(wps[0].world_pos)
	var inter_d: float = _preview_inter_tray_length()


	var cursor_d: float
	if wps.size() % 2 == 1 and _preview_active_area != null:
		cursor_d = (wps.back().world_pos as Vector2).distance_to(_preview_active_area.global_position)
	else:
		cursor_d = (wps.back().world_pos as Vector2).distance_to(global_position)
	return entry_d + inter_d + cursor_d




func _set_cable_total_label(lbl: Label, total_used: float) -> void :
	var ratio: float = total_used / _cable_affix_limit
	lbl.text = "%d / %d px" % [ceili(total_used), ceili(_cable_affix_limit)]
	if ratio >= 1.0:
		lbl.add_theme_color_override("font_color", Color(1.0, 0.2, 0.2))
	elif ratio >= 0.8:
		lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 0.2))
	else:
		lbl.remove_theme_color_override("font_color")




func _detect_punched_keystone_at_mouse() -> KeystoneSocket:
	var space_state: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var hits: Array = Cast2DIntersect.pointcast_detached(
		space_state, 
		global_position, 
		4294967295, 
	)
	for hit in hits:
		if hit is Area2D and hit.name == "PunchdownArea"\
		and hit.get_parent() is KeystoneSocket:
			var ks: KeystoneSocket = hit.get_parent()
			if ks.is_punched_down:
				return ks
	return null





func _update_punchdown_hover_highlight() -> void :
	var ks: KeystoneSocket = null
	if not _local_is_affixing and not (curr_picked is UnterminatedSpool):
		ks = _detect_punched_keystone_at_mouse()
	if ks == _punchdown_hover_ks:
		return

	if is_instance_valid(_punchdown_hover_ks):
		_punchdown_hover_ks.material = null
		_punchdown_hover_ks.modulate = Color.WHITE
	_punchdown_hover_ks = ks

	if _punchdown_hover_ks != null:
		var mat: = CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_punchdown_hover_ks.material = mat
		_punchdown_hover_ks.modulate = Color(2, 2, 2, 1)






func _update_spool_socket_highlight() -> void :
	var socket: Socket = null
	if curr_picked is UnterminatedSpool and (curr_picked as UnterminatedSpool).remaining_length > 0:
		var compatibles: Array = _get_spool_compatibles(curr_picked as UnterminatedSpool)
		var candidate: = _detect_socket_at(global_position)
		if candidate != null and not candidate.is_blocked and candidate.type in compatibles:
			socket = candidate
	if socket == _spool_socket_highlight:
		return
	if is_instance_valid(_spool_socket_highlight):
		_spool_socket_highlight.material = null
		_spool_socket_highlight.modulate = Color.WHITE
	_spool_socket_highlight = socket
	if _spool_socket_highlight != null:
		var mat: = CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_spool_socket_highlight.material = mat
		_spool_socket_highlight.modulate = Color(2, 2, 2, 1)




func _get_spool_compatibles(spool: UnterminatedSpool) -> Array:
	if is_instance_valid(_spool_compat_src) and spool == _spool_compat_src:
		return _spool_compatibles
	_spool_compat_src = spool
	_spool_compatibles = []
	if spool.end_termination_ps != null:
		var probe: Plug = spool.end_termination_ps.instantiate()
		if probe != null:
			_spool_compatibles = probe.compatibles.duplicate()
			probe.free()
	return _spool_compatibles







func _update_local_affix_preview() -> void :

	if not (curr_picked is UnterminatedSpool) and _get_held_graph_cable() == null:
		_stop_local_affix_preview()
		return

	var result: Array = _detect_tray_area_at_mouse()
	var area: Area2D = result[0]
	var tray: CableTray = result[1]

	match _preview_state:
		SpoolAffixState.WAITING_FOR_ENTRY, SpoolAffixState.STARTED_FROM_PUNCHDOWN:

			if area == null:
				return
			if _preview_start_world_pos.distance_to(area.global_position) >= TrayAffixedLink.MAX_INTERTRAY_LENGTH:
				return
			_preview_waypoints.append({"area": area, "tray": tray, "world_pos": area.global_position})
			_preview_active_area = null
			_preview_state = SpoolAffixState.IN_TRAY
			if _preview_in_patch_mode:
				_preview_in_patch_mode = false
			_play_thud()

		SpoolAffixState.IN_TRAY:
			var entry_wp: Dictionary = _preview_waypoints.back()
			if area == null:
				if _preview_active_area == null:

					_preview_waypoints.pop_back()
					if not _preview_waypoints.is_empty():


						_preview_state = SpoolAffixState.OUT_TRAY
					else:
						if _preview_from_punchdown:
							_preview_state = SpoolAffixState.STARTED_FROM_PUNCHDOWN
						else:
							_preview_in_patch_mode = true
							_preview_state = SpoolAffixState.WAITING_FOR_ENTRY
				else:

					var new_pos: Vector2 = _preview_active_area.global_position
					if _cable_affix_limit > 0:
						var potential: float = _inter_tray_span_length(_preview_waypoints)\
						+ entry_wp.world_pos.distance_to(new_pos)
						if potential > _cable_affix_limit:
							return
					_preview_waypoints.append({"area": _preview_active_area, "tray": entry_wp.tray, "world_pos": new_pos})
					_preview_active_area = null
					_preview_state = SpoolAffixState.OUT_TRAY
					_play_thud()
			elif tray == entry_wp.tray:
				if area == entry_wp.area:
					_preview_active_area = null
				else:
					_preview_active_area = area

		SpoolAffixState.OUT_TRAY:
			if area == null:
				return
			var last_exit: Dictionary = _preview_waypoints.back()
			if tray == last_exit.tray:


				_preview_waypoints.pop_back()
				_preview_active_area = null
				_preview_state = SpoolAffixState.IN_TRAY
				_play_thud()
			else:

				var new_pos: Vector2 = area.global_position
				if last_exit.world_pos.distance_to(new_pos) >= TrayAffixedLink.MAX_INTERTRAY_LENGTH:
					return
				if _cable_affix_limit > 0:
					var potential: float = _inter_tray_span_length(_preview_waypoints)\
					+ last_exit.world_pos.distance_to(new_pos)
					if potential > _cable_affix_limit:
						return
				_preview_waypoints.append({"area": area, "tray": tray, "world_pos": new_pos})
				_preview_active_area = null
				_preview_state = SpoolAffixState.IN_TRAY
				_play_thud()
















func _draw_affix_preview() -> void :

	var col: Color = _preview_color if _preview_color != Color("ffffff")\
	else Color(0.75, 0.75, 0.75, 1.0)
	const LINE_W: float = 3.5
	const DASH_LEN: float = 10.0

	var mouse_world: Vector2 = global_position
	var wps: Array = _preview_waypoints
	var d1: float




	if wps.is_empty():
		if _preview_state == SpoolAffixState.STARTED_FROM_PUNCHDOWN:
			_draw_preview_sag(_preview_start_world_pos, mouse_world, col, LINE_W)
		else:
			draw_dashed_line(to_local(_preview_start_world_pos), to_local(mouse_world), 
				col, LINE_W, DASH_LEN, true)
		d1 = _preview_start_world_pos.distance_to(mouse_world)
		if _cable_affix_limit <= 0.0:

			rulerlbl.text = "~ %d px" % [ceili(d1)]
			if _preview_in_patch_mode:
				if d1 >= PATCH_CABLE_MAX_LENGTH:
					rulerlbl.add_theme_color_override("font_color", Color(1.0, 0.2, 0.2))
				elif d1 > PATCH_CABLE_WARN_LENGTH:
					rulerlbl.add_theme_color_override("font_color", Color(1.0, 1.0, 0.2))
				else:
					rulerlbl.remove_theme_color_override("font_color")
			else:
				_apply_affix_length_color(rulerlbl, d1)
		_affix_len2_label.hide()
		return



	d1 = _preview_start_world_pos.distance_to(wps[0].world_pos)
	if _cable_affix_limit <= 0.0:
		rulerlbl.text = "~ %d px" % [ceili(d1)]
		_apply_affix_length_color(rulerlbl, d1)


	draw_dashed_line(to_local(_preview_start_world_pos), to_local(wps[0].world_pos), 
		col, LINE_W, DASH_LEN, true)


	var i: int = 0
	while i + 1 < wps.size():
		var ewp: Dictionary = wps[i]
		var xwp: Dictionary = wps[i + 1]
		_draw_tray_spine_route(ewp.tray, ewp.world_pos, xwp.world_pos, col, LINE_W + 1.0, 
			_preview_spine_x(ewp))


		if i + 2 < wps.size():
			draw_dashed_line(to_local(xwp.world_pos), to_local(wps[i + 2].world_pos), 
				col, LINE_W, DASH_LEN, true)
		i += 2




	var last_wp: Dictionary = wps.back()
	if wps.size() % 2 == 1:






		_affix_len2_label.hide()
		var lp_tray: CableTray = last_wp.tray
		if _preview_active_area != null:

			_draw_tray_spine_route(lp_tray, last_wp.world_pos, 
				_preview_active_area.global_position, col, LINE_W, 
				_preview_spine_x(last_wp))
		else:

			draw_circle(to_local(last_wp.world_pos), 4.0, col)
			var guide_end: Vector2 = lp_tray.clamp_to_secondary(mouse_world)
			draw_dashed_line(to_local(last_wp.world_pos), to_local(guide_end), 
				col, LINE_W, DASH_LEN, true)
	else:


		var snap_target: Vector2 = mouse_world
		if _cable_affix_limit <= 0.0:

			var pd_preview: Array = _detect_punchdown_area_at_mouse()
			if pd_preview[1] != null and pd_preview[1] == _preview_start_keystone:
				pd_preview = [null, null]
			if pd_preview[1] != null:
				snap_target = (pd_preview[0] as Area2D).global_position
		if _cable_affix_limit > 0.0:

			_affix_len2_label.hide()
		else:
			var d2: float = last_wp.world_pos.distance_to(snap_target)
			_affix_len2_label.text = "~ %d px" % [ceili(d2)]
			_apply_affix_length_color(_affix_len2_label, d2)
			_affix_len2_label.show()
		if snap_target != mouse_world:
			_draw_preview_sag(last_wp.world_pos, snap_target, col, LINE_W)
		else:
			draw_dashed_line(to_local(last_wp.world_pos), to_local(mouse_world), 
				col, LINE_W, DASH_LEN, true)









func _preview_spine_x(wp: Dictionary) -> float:
	var tray: CableTray = wp.tray
	var area: Area2D = wp.area as Area2D
	var side: String = tray._area_side(area)
	var col: int = tray._next_free_col(side)
	return tray._col_to_spine_offset(col, side)













func _draw_tray_spine_route(
	tray: CableTray, 
	from_w: Vector2, 
	to_w: Vector2, 
	col: Color, 
	line_w: float, 
	spine_offset: float, 
) -> void :
	var from_tray: Vector2 = tray.to_local(from_w)
	var to_tray: Vector2 = tray.to_local(to_w)
	var spine_a_tray: Vector2 = tray._make_spine_junction(spine_offset, tray._secondary(from_tray))
	var spine_b_tray: Vector2 = tray._make_spine_junction(spine_offset, tray._secondary(to_tray))

	draw_line(to_local(from_w), to_local(tray.to_global(spine_a_tray)), col, line_w, true)
	draw_line(to_local(tray.to_global(spine_a_tray)), to_local(tray.to_global(spine_b_tray)), col, line_w, true)
	draw_line(to_local(tray.to_global(spine_b_tray)), to_local(to_w), col, line_w, true)



func _draw_preview_sag(
	from_w: Vector2, to_w: Vector2, 
	col: Color, line_w: float, 
) -> void :
	var sag: float = from_w.distance_to(to_w) * TrayAffixedLink.INTER_TRAY_SAG_FACTOR
	var ctrl: Vector2 = (from_w + to_w) * 0.5 + Vector2(0.0, sag)
	const SEGS: int = 16
	var prev: Vector2 = to_local(from_w)
	for k in range(1, SEGS + 1):
		var t: float = float(k) / float(SEGS)
		var p: Vector2 = (1.0 - t) * (1.0 - t) * from_w\
		+ 2.0 * (1.0 - t) * t * ctrl\
		+ t * t * to_w
		var curr: Vector2 = to_local(p)
		draw_line(prev, curr, col, line_w, true)
		prev = curr
