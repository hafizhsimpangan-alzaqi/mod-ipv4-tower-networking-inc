extends ScreenApp

var proposal_item_scene: PackedScene = \
load("res://scenes/screen/apps/thesecretariat/proposal_item.tscn")
var tab_title_item_scene: PackedScene = \
load("res://scenes/screen/apps/thesecretariat/tab_title_item.tscn")
var floor_queue_scene: PackedScene = \
load("res://scenes/screen/apps/thesecretariat/floor_build_queue_item.tscn")
var proposal_directory_item_scene: PackedScene = \
load("res://scenes/screen/apps/thesecretariat/proposal_directory_item.tscn")

@onready var tab_container: TabContainer = $Main / TabContainer
@onready var proposals_container: Container = $Main / TabContainer / Proposals / SH / C
@onready var proposals_history_container: Container = $Main / TabContainer / History / VBoxContainer
@onready var floor_onboarding_container: Container = $"Main/TabContainer/Floor Build/VBoxContainer"
@onready var directory_container: Container = $Main / TabContainer / Directory / VBoxContainer

@onready var fbind_tr: TextureRect = $Control / FBInd
@onready var prind_tr: TextureRect = $Control / PropInd
var _rwn_floor_sel_idx: int = 0

func _decide_notification_hide():
	if prind_tr.visible or fbind_tr.visible:
		return

	launcher_notification_hide.emit()

func _update_proposals_history():
	NodeUtils.clear_and_free_children(proposals_history_container)

	if CurrentSession.game_world.propmod_controller == null or \
	CurrentSession.game_world.propmod_controller.history_proposal_count < 1:

		var lbl = Label.new()
		lbl.text = tr("No applied proposals")
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		proposals_history_container.add_child(lbl)
		return

	var tti = tab_title_item_scene.instantiate()
	tti.text = tr("Applied proposals")
	proposals_history_container.add_child(tti)

	for pm in CurrentSession.game_world.propmod_controller.mods:
		if pm.submitted:
			var i = proposal_item_scene.instantiate()
			i.proposal = pm
			proposals_history_container.add_child(i)

func _update_proposals():
	NodeUtils.clear_and_free_children(proposals_container)

	if CurrentSession.game_world.propmod_controller == null or \
	CurrentSession.game_world.propmod_controller.current_proposal_count < 1:

		var lbl = Label.new()
		lbl.text = tr("No proposals")
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		proposals_container.add_child(lbl)
		return

	var tti = tab_title_item_scene.instantiate()
	tti.text = tr("Active proposals")
	proposals_container.add_child(tti)

	for pm in CurrentSession.game_world.propmod_controller.mods:
		if pm.is_active_proposal and not pm.submitted:
			var i = proposal_item_scene.instantiate()
			i.proposal = pm
			proposals_container.add_child(i)

func _update_directory():
	NodeUtils.clear_and_free_children(directory_container)

	if CurrentSession.game_world.propmod_controller == null:
		var lbl = Label.new()
		lbl.text = tr("No proposals")
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		directory_container.add_child(lbl)
		return

	var tti = tab_title_item_scene.instantiate()
	tti.text = tr("All proposals")
	directory_container.add_child(tti)

	for pm in CurrentSession.game_world.propmod_controller.mods:
		var i = proposal_directory_item_scene.instantiate()
		i.proposal = pm
		directory_container.add_child(i)

func _rwn_add_free_floor_controls():
	if CurrentSession.game_world == null:
		return
	var title := Label.new()
	title.text = "Free Floor Builder (Floors: %d) [SHIFT+F]" % CurrentSession.game_world.locations.size()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	floor_onboarding_container.add_child(title)

	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.clip_text = true
	opt.add_item("Random Floor")
	opt.set_item_metadata(0, "")
	for p in OnboardingController.rwn_collect_floor_paths(CurrentSession.game_world):
		var idx := opt.item_count
		opt.add_item(OnboardingController.rwn_floor_label(p))
		opt.set_item_metadata(idx, p)
	if _rwn_floor_sel_idx >= 0 and _rwn_floor_sel_idx < opt.item_count:
		opt.select(_rwn_floor_sel_idx)
	opt.item_selected.connect(func(idx: int): _rwn_floor_sel_idx = idx)
	row.add_child(opt)

	var btn := Button.new()
	btn.text = "+ Build (Free)"
	btn.disabled = not multiplayer.is_server()
	btn.tooltip_text = "Build selected floor immediately (free, no limit)" if multiplayer.is_server() else tr("Host only.")
	btn.pressed.connect(func():
		var sfp := str(opt.get_selected_metadata())
		OnboardingController.rwn_build_free_floor(CurrentSession.game_world, sfp)
	)
	row.add_child(btn)

	floor_onboarding_container.add_child(row)
	floor_onboarding_container.add_child(HSeparator.new())

func _update_floor_onboardings():
	NodeUtils.clear_and_free_children(floor_onboarding_container)
	_rwn_add_free_floor_controls()

	if CurrentSession.game_world.onboarding_controller == null or \
	CurrentSession.game_world.onboarding_controller.floor_queue.size() < 1:
		var lbl = Label.new()
		lbl.text = tr("No floor onboardings")
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		floor_onboarding_container.add_child(lbl)
		fbind_tr.hide()
		_decide_notification_hide()
		return

	fbind_tr.show()
	var tti = tab_title_item_scene.instantiate()
	tti.text = tr("Floor users onboarding list")
	floor_onboarding_container.add_child(tti)
	launcher_notification_show.emit()

	var floor_queue = CurrentSession.game_world.onboarding_controller.floor_queue
	for idx in range(len(floor_queue)):
		var i = floor_queue_scene.instantiate()
		i.fq_ref = floor_queue[idx]
		floor_onboarding_container.add_child(i)

func launch():
	if CurrentSession.game_world == null:
		toast(tr("Secretariat not available"), 3)
		minimize()
		return

	if CurrentSession.game_world.propmod_controller != null:
		_update_proposals()

	_update_floor_onboardings()

	_update_rfp_fee()

func _update_new_proposals(shownoti: bool = true):

	if shownoti:
		BaseUI.get_instance().display_notification(tr("New proposals from The Secretariat"))
	_update_all_proposals()

func _update_all_proposals():
	_update_proposals()
	_update_proposals_history()

	if CurrentSession.game_world.propmod_controller == null or \
	CurrentSession.game_world.propmod_controller.current_proposal_count < 1:
		prind_tr.hide()
		_decide_notification_hide()
	else:
		launcher_notification_show.emit()
		prind_tr.show()

	_update_rfp_fee()

func _update_rfp_fee():
	if CurrentSession.game_world.propmod_controller == null:
		$Main / TabContainer / Proposals / SH / P.hide()
	else:
		$Main / TabContainer / Proposals / SH / P.show()
		$Main / TabContainer / Proposals / SH / P / H / V.text = "%d" % [
			CurrentSession.game_world.propmod_controller.reroll_fee
		]

func _ready():
	fbind_tr.hide()
	prind_tr.hide()
	tab_container.set_tab_title(0, tr("Floor build"))
	tab_container.set_tab_title(1, tr("Proposals"))
	tab_container.set_tab_title(2, tr("Proposal Catalog"))
	tab_container.set_tab_title(3, tr("History"))

	_update_all_proposals()
	if CurrentSession.game_world.propmod_controller != null:
		_update_directory()
	if CurrentSession.game_world.propmod_controller != null:
		CurrentSession.game_world.propmod_controller.new_proposals.connect(_update_new_proposals)
		CurrentSession.game_world.propmod_controller.proposals_updated.connect(_update_all_proposals)

	_update_floor_onboardings()
	if CurrentSession.game_world.onboarding_controller != null:
		CurrentSession.game_world.onboarding_controller.floor_queue_updated.connect(_update_floor_onboardings)
	CurrentSession.game_world.location_array_updated.connect(_update_floor_onboardings)

	if multiplayer.is_server():
		$Main / TabContainer / Proposals / SH / P / H / RFP.disabled = false
		$Main / TabContainer / Proposals / SH / P / H / RFP.tooltip_text = tr("Re-roll proposals.")
	else:
		$Main / TabContainer / Proposals / SH / P / H / RFP.disabled = true
		$Main / TabContainer / Proposals / SH / P / H / RFP.tooltip_text = tr("RFP can only be made by host.")

func _on_tab_container_tab_clicked(tab):
	if tab == 0:
		_update_floor_onboardings()
	elif tab == 1:
		_update_new_proposals(false)
		_update_rfp_fee()
	elif tab == 2:
		_update_directory()
	elif tab == 3:
		_update_proposals_history()


func _on_rfp_pressed():
	CurrentSession.game_world.propmod_controller.reroll_proposals()
	_update_all_proposals()
	var twn: Tween = create_tween()
	twn.tween_interval(0.03)
	twn.tween_callback(_scroll_prop_to_bottom)

func _scroll_prop_to_bottom():
	$Main / TabContainer / Proposals.scroll_vertical = \
	$Main / TabContainer / Proposals.get_v_scroll_bar().max_value + 10000000
