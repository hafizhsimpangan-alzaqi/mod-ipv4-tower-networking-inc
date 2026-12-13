extends Node
class_name PropModController

signal new_proposals
signal proposals_updated

var batch_day_interval: int



var proposals_per_batch: int

var reroll_fee: int = 500

@export var initial_lock: PropMod = null

var mods: Array[PropMod]:
	get:
		var r: Array[PropMod] = []
		for c in get_children():
			if c is PropMod:
				r.append(c)
		return r

@rpc("authority", "call_local", "reliable")
func new_proposals_updated():
	new_proposals.emit()

@rpc("authority", "call_local", "reliable")
func ex_proposals_updated():
	proposals_updated.emit()

func _on_save_export(sv):
	sv["reroll_fee"] = reroll_fee
	sv["rerolls_ctr"] = _rerolls

func _on_save_import(sv):
	reroll_fee = sv.get("reroll_fee", 1000)
	if "rerolls_ctr" in sv:
		_rerolls = int(sv["rerolls_ctr"])


func _enter_tree():
	set_process_input(true)  # all-proposals; subclasses (packs/standard.gd) override _ready without super
	print("[all-proposals] ready | SHIFT+O show all | SHIFT+U restore")
	assert (get_parent() is GameWorld, "PropModController %s is not parented by GameWorld" % [get_path()])
	var _mp_sync = MultiplayerUtils.add_synchronizer_with_config(self, 
		{
			^".:reroll_fee": [true, false, true], 
		}, 
	)

	var _sv_control = SaveController.add_save_controller(self, 
	)

	if multiplayer.is_server():
		CurrentSession.game_world.server_day_elapsed.connect(_on_world_day_elapsed)
		ready.connect(__ready)


@rpc("any_peer", "call_local", "reliable")
func reroll_proposals():
	if not multiplayer.is_server():
		reroll_proposals.rpc_id(1)
	else:

		_shuffle_new_proposals()

		CurrentSession.game_world.modify_player_cash(
			- reroll_fee, 
			tr("secretariat RFP", "accounting_item"), 
			CreditTransaction.Category.PROPOSAL_PROCESSING, 
		)

		reroll_fee = reroll_fee + 500

func _shuffle_new_proposals(force_day_val: int = -1):
	var p_activs: Array = []
	for m in mods:
		if m.is_active_proposal and not m.locked:
			p_activs.append(m)
			m.proposed_on = -1

	if force_day_val >= 0:
		for m in mods:
			if m.force_once_on_day >= 0 and m.force_once_on_day == force_day_val:
				m.proposed_on = force_day_val
				p_activs.append(m)

	_try_make_new_candidates(CurrentSession.game_world.n_days, p_activs)
	if _rwn_all_orig_batch >= 0:
		_try_make_new_candidates(CurrentSession.game_world.n_days)  # all-proposals: refill what the reroll ignore-list skipped

var current_proposal_count: int:
	get:
		var c: int = 0
		for m in mods:
			if m.is_active_proposal:
				c += 1

		return c

var history_proposal_count: int:
	get:
		var c: int = 0
		for m in mods:
			if m.submitted:
				c += 1
		return c

var locked_proposal_count: int:
	get:
		var c: int = 0
		for m in mods:
			if m.locked:
				c += 1
		return c

func __ready():
	if not CurrentSession.loaded_from_save:

		_try_make_new_candidates(0)
		if initial_lock != null:
			lock(initial_lock.get_path())

var _rerolls: int = 0
var _rwn_all_orig_batch: int = -1  # all-proposals mode: original batch size, -1 = off

func _input(event):
	if not (event is InputEventKey and event.pressed and not event.echo and event.shift_pressed):
		return
	if event.keycode != KEY_O and event.keycode != KEY_U:
		return
	var fo = get_viewport().gui_get_focus_owner()
	if fo is LineEdit or fo is TextEdit:
		return
	get_viewport().set_input_as_handled()
	if event.keycode == KEY_O:
		rwn_show_all_proposals()
	else:
		rwn_restore_proposals()

func rwn_show_all_proposals() -> void:
	if not multiplayer.is_server():
		print("[all-proposals] host only")
		return
	var available := 0
	var submitted := 0
	for m in mods:
		if m.submitted:
			submitted += 1
		elif m.can_be_proposed or m.is_active_proposal:
			available += 1
	if _rwn_all_orig_batch < 0:
		_rwn_all_orig_batch = proposals_per_batch
	proposals_per_batch = mods.size()
	_try_make_new_candidates(CurrentSession.game_world.n_days)
	new_proposals_updated.rpc()
	ex_proposals_updated.rpc()
	print("[all-proposals] Showing all: %d available, %d submitted (batch=%d)" % [available, submitted, proposals_per_batch])

func rwn_restore_proposals() -> void:
	if not multiplayer.is_server() or _rwn_all_orig_batch < 0:
		print("[all-proposals] Already in normal mode")
		return
	proposals_per_batch = _rwn_all_orig_batch
	_rwn_all_orig_batch = -1
	for m in mods:
		if m.is_active_proposal and not m.locked:
			m.proposed_on = -1
	_try_make_new_candidates(CurrentSession.game_world.n_days)
	new_proposals_updated.rpc()
	ex_proposals_updated.rpc()
	print("[all-proposals] Restored batch=%d" % proposals_per_batch)

func _try_make_new_candidates(init_day: int, ignores: Array = []):
	var count: int = proposals_per_batch - current_proposal_count
	print("[propmod] try making new cand: %s - %s = %s" % [
		proposals_per_batch, 
		current_proposal_count, 
		count
	])
	if count < 1:
		print("[propmod] no new candidates can be made, at proposal batch capacity")
		return

	var candidates: Array = []
	var _dbgs: Array = []
	for m in mods:
		if m.can_be_proposed:

			if ignores.has(m):

				continue


			candidates.append(m)
			_dbgs.append(m.name)

	print("PROPMOD candids: ", " ".join(_dbgs))
	_dbgs.clear()

	if len(candidates) < 1:

		print("[propmod] no new candidates can be made, not proposable candidates")
		return

	var cand_w: Array[int] = []
	for c in candidates:
		cand_w.append(c.weight)

	if len(candidates) > count:
		var sseed: int = CurrentSession.game_world.rng_seed + init_day + _rerolls
		print("[propmod] shuffle seed: %d %d %d" % [
			init_day, _rerolls, CurrentSession.game_world.rng_seed
		])
		var chosen_index = MathUtils.uniform_random_multi_selection_with_seed(
			cand_w, count, sseed
		)
		_rerolls += 1

		for k in chosen_index:
			candidates[k].proposed_on = init_day
			_dbgs.append(candidates[k].name)
	else:
		for c in candidates:
			c.proposed_on = init_day

	print("PROPMOD  choose: ", " ".join(_dbgs))

func _ensure_at_least_one_locked():
	if locked_proposal_count < 1:

		for m in mods:
			if m.is_active_proposal:
				m.locked = true
				break

func _on_world_day_elapsed(new_day: int):
	if not multiplayer.is_server():
		return


	if (new_day % batch_day_interval) == 0:
		print("[propmod] day = %d / %d - new batch" % [new_day, batch_day_interval])




		_shuffle_new_proposals(new_day)


	ex_proposals_updated.rpc()

@rpc("any_peer", "call_local", "reliable")
func submit(mod_path):

	if not multiplayer.is_server():

		submit.rpc_id(1, mod_path)
	else:

		var pm: PropMod = get_node(mod_path)
		if pm == null:
			push_error("invalid propmod %s" % [mod_path])
			return

		pm.locked = false
		pm.submit_and_apply()
		CurrentSession.game_world.game_stats.add_stat(GameStatistics.Stat.TOTAL_PROPOSALS_SUBMITTED)


		ex_proposals_updated.rpc()

@rpc("any_peer", "call_local", "reliable")
func lock(mod_path):

	if not multiplayer.is_server():

		lock.rpc_id(1, mod_path)
	else:
		if mod_path.is_empty():
			for m in mods:
				if not m.is_active_proposal:
					continue
				m.locked = false

			ex_proposals_updated.rpc()
			return


		var pm: PropMod = get_node(mod_path)
		if pm == null:
			push_error("invalid propmod %s" % [mod_path])
			return

		for m in mods:
			if not m.is_active_proposal:
				continue

			if m == pm:
				m.locked = true
			else:
				m.locked = false

		ex_proposals_updated.rpc()
