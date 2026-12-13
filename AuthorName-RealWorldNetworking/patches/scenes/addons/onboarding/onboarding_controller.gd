extends Node
class_name OnboardingController

signal floor_queue_updated
signal request_new_floor
signal state_restored

var next_qid: int = 0:
	get:
		next_qid = (next_qid + 1) % 1000000
		return next_qid

@export var floor_queue: Array
@export_range(1, 10) var floor_max_days_in_queue: int = 3

var rq_counter: int = -1

enum FloorQueueKey{
	SCENE_FILE_PATH, 
	FINAL_DATE, 
	QUEUE_ID, 
}

func get_floorq_index(qid: int) -> int:
	var popidx: int = -1
	for idx in range(len(floor_queue)):
		if floor_queue[idx][FloorQueueKey.QUEUE_ID] == qid:
			popidx = idx
			break

	return popidx

@rpc("any_peer", "call_remote", "reliable")
func accept_floor_in_queue(qid: int):
	if not multiplayer.is_server():
		accept_floor_in_queue.rpc_id(1, qid)
		return

	var popidx: int = get_floorq_index(qid)
	if popidx < 0:

		push_error("invalid floor_ref %s" % [qid])
		return

	_pop_floor_q(popidx)
	floor_queue_updated.emit()

func add_floorsfp_to_queue(
	floor_sfp: String, 
):

	if not CurrentSession.game_world.is_state_restored:
		await CurrentSession.game_world.saved_state_restored

	assert (CurrentSession.game_world.is_state_restored)

	var qid: int = next_qid

	var fdate = CurrentSession.game_world.n_days + floor_max_days_in_queue
	if floor_max_days_in_queue < 1:
		fdate = -1

	floor_queue.append({
		FloorQueueKey.SCENE_FILE_PATH: floor_sfp, 
		FloorQueueKey.FINAL_DATE: fdate, 
		FloorQueueKey.QUEUE_ID: qid, 
	})


	var tc: int = 0
	for fq in floor_queue:
		if fq[FloorQueueKey.QUEUE_ID] == qid:
			tc = tc + 1

	assert (tc == 1)

func _on_save_export(save_obj):
	save_obj["floor_queue"] = []
	save_obj["rq_counter"] = rq_counter
	for fq in floor_queue:
		save_obj["floor_queue"].append(fq)

func _on_save_import(save_obj):
	for fq in save_obj["floor_queue"]:
		var do: Dictionary = {}
		for k in fq:
			do[int(k)] = fq[k]
		next_qid = do[FloorQueueKey.QUEUE_ID]
		floor_queue.append(do)

	if not CurrentSession.game_world.is_state_restored:
		await CurrentSession.game_world.saved_state_restored

	rq_counter = save_obj.get("rq_counter", CurrentSession.game_world.n_days)
	state_restored.emit()

func _ready():
	set_process_input(true)
	print("[rwn-floor] ready | SHIFT+F build free floor")
	next_qid = 0
	CurrentSession.game_world.server_day_elapsed.connect(_on_world_day_elapsed)

	if not CurrentSession.loaded_from_save:
		rq_counter = 0

const _RWN_DEFAULT_FLOORS: Array[String] = [
	"res://scenes/locations/2026_beta/essential_floor/datacenter_expanded.tscn",
	"res://scenes/locations/2026_beta/essential_floor/datacenter.tscn",
	"res://scenes/locations/2026_beta/essential_floor/mountable_rack_datacenter.tscn",
	"res://scenes/locations/company_datacenter/random_floor.tscn",
]

func _input(event):
	if not (event is InputEventKey and event.pressed and not event.echo and event.shift_pressed):
		return
	if event.keycode != KEY_F:
		return
	var fo = get_viewport().gui_get_focus_owner()
	if fo is LineEdit or fo is TextEdit:
		return
	get_viewport().set_input_as_handled()
	rwn_build_free_floor(CurrentSession.game_world)

static func rwn_floor_label(sfp: String) -> String:
	var base := sfp.get_file().get_basename()
	if base.begins_with("variant_"):
		var parent_dir := sfp.get_base_dir().get_file()
		return "%s (%s)" % [parent_dir.replace("_", " ").capitalize(), base.replace("_", " ").capitalize()]
	return base.replace("_", " ").capitalize()

static func rwn_collect_floor_paths(gw) -> Array[String]:
	var res: Array[String] = []
	var seen: Dictionary = {}
	for p in _RWN_DEFAULT_FLOORS:
		if ResourceLoader.exists(p) and not seen.has(p):
			seen[p] = true
			res.append(p)
	if gw != null:
		for fb in gw.floor_builders:
			for p in fb.spawn_paths:
				var sp := str(p)
				if not sp.is_empty() and ResourceLoader.exists(sp) and not seen.has(sp):
					seen[sp] = true
					res.append(sp)
	return res

static func rwn_build_free_floor(gw, sfp: String = "") -> bool:
	if gw == null:
		print("[rwn-floor] ERROR: no game world")
		return false
	if not gw.multiplayer.is_server():
		print("[rwn-floor] host only")
		return false
	var chosen := sfp
	if chosen.is_empty():
		var pool: Array[String] = []
		var seen: Dictionary = {}
		for fb in gw.floor_builders:
			for p in fb.spawn_paths:
				var sp := str(p)
				if not sp.is_empty() and ResourceLoader.exists(sp) and not seen.has(sp):
					seen[sp] = true
					pool.append(sp)
		if pool.size() > 0:
			chosen = pool[randi() % pool.size()]
		else:
			var defaults := rwn_collect_floor_paths(gw)
			if defaults.size() > 0:
				chosen = defaults[0]
	if chosen.is_empty() or not ResourceLoader.exists(chosen):
		print("[rwn-floor] ERROR: no valid floor scene (%s)" % chosen)
		return false
	var floor_num: int = gw.locations.size()
	gw.add_location(chosen)
	gw._update_locations_array()
	if gw.onboarding_controller != null:
		gw.onboarding_controller.floor_queue_updated.emit()
	print("[rwn-floor] Added floor %d (%s) [%s]" % [floor_num, rwn_floor_label(chosen), chosen])
	return true

func get_early_accept_bonus(qid: int):
	return get_early_accept_bonus_with_index(get_floorq_index(qid))

func get_early_accept_bonus_with_index(idx: int):
	var fq = floor_queue[idx]
	if fq[FloorQueueKey.FINAL_DATE] < 0:
		return 0

	var day_delta = fq[FloorQueueKey.FINAL_DATE] - CurrentSession.game_world.n_days
	return roundi(day_delta * CurrentSession.game_world.play_options.early_floorbuild_bonus_factor)

func _pop_floor_q(idx: int):
	if rq_counter < 0:
		await state_restored

	if idx < 0 or idx >= len(floor_queue):
		push_warning("pop_floor_q called with invalid index: %d" % [idx])
		return

	var eabonus: int = get_early_accept_bonus_with_index(idx)
	if eabonus > 0:
		CurrentSession.game_world.modify_player_cash(
			eabonus, 
			tr("early-build bonus", "accounting_item"), 
			CreditTransaction.Category.PETTY, 
		)

	var fq = floor_queue.pop_at(idx)
	CurrentSession.game_world.add_location(fq[FloorQueueKey.SCENE_FILE_PATH])

	var _rwn_tries: int = 0
	while len(floor_queue) < 1:
		_rwn_tries += 1
		if _rwn_tries > 64:
			break
		rq_counter += 1
		request_new_floor.emit(rq_counter)

func _on_world_day_elapsed(new_day: int):
	if not multiplayer.is_server():
		return

	var idx_to_pop: Array[int] = []

	for idx in range(len(floor_queue)):
		if floor_queue[idx][FloorQueueKey.FINAL_DATE] == new_day:

			idx_to_pop.append(idx)

	idx_to_pop.reverse()

	for idx in idx_to_pop:
		_pop_floor_q(idx)

	floor_queue_updated.emit()

func signal_queue_has_increased():
	broadcast_sound_notification.rpc()
	floor_queue_updated.emit()

@rpc("authority", "call_local", "reliable")
func broadcast_sound_notification():
	BaseUI.get_instance().display_notification(
		tr("New floor onboardings from The Secretariat")
	)
	$AudioStreamPlayer.play()

func _on_multiplayer_synchronizer_delta_synchronized():
	floor_queue_updated.emit()
