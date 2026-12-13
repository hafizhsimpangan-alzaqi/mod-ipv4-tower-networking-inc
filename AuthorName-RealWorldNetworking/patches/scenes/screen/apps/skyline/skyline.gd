extends ScreenApp

var _throbber_count: int = 0
var summoned_cabin_dst: int
var current_call_dst: int:
	get:
		var item_idx_list = $ScrollContainer / ItemList.get_selected_items()
		if item_idx_list.size() > 0:
			return int($ScrollContainer / ItemList.get_item_text(item_idx_list[0]))
		return -1

var current_floor: Location:
	get:
		return get_viewport().get_camera_2d().current_location

var current_call_fee: int:
	get:
		if current_call_dst > -1:

			return 1



		return 0

var current_call_time: float:
	get:
		if current_call_dst > -1:
			return CurrentSession.game_world.elevator_time_per_floor * (
				abs(current_floor.floor_num - current_call_dst)
			)
		return 0.0

func _ready():
	if CurrentSession.game_world != null:
		CurrentSession.game_world.location_array_updated.connect(_refresh_floorlist)

func _update_labels():
	$Label1.text = "Current Floor %d" % [current_floor.floor_num]
	$Label2.text = "Call fee: %d" % [current_call_fee]
	$Label3.text = "Est. wait time: %.2f seconds" % [current_call_time]

func _refresh_floorlist():
	if not is_inside_tree() or CurrentSession.game_world == null or get_viewport().get_camera_2d() == null:
		return
	$ScrollContainer / ItemList.clear()
	for l in CurrentSession.game_world.locations:
		if l == current_floor:
			$ScrollContainer / ItemList.add_item("(%d)" % [l.floor_num], null, false)
		else:
			$ScrollContainer / ItemList.add_item("%d" % [l.floor_num], null, true)

func _reset_all():
	set_process(false)
	_refresh_floorlist()
	$VFlowContainer / CallButton.text = "Call for Cabin"
	_throbber_count = 0
	_update_labels()

func launch():

	var cam = get_viewport().get_camera_2d()
	if not cam.camera_warped.is_connected(_reset_all):
		cam.camera_warped.connect(_reset_all)

	_reset_all()

func _process(_delta):

	if _throbber_count >= 60:
		_throbber_count = 0
		$VFlowContainer / CallButton.text = "Calling"

	if _throbber_count % 15 == 0:
		$VFlowContainer / CallButton.text += "."

	_throbber_count += 1

func _on_item_list_item_selected(_index):
	_update_labels()

func _on_call_button_pressed():
	if current_call_dst < 0:
		return

	CurrentSession.game_world.modify_player_cash(
		- current_call_fee, 
		"skyline %d -> %d" % [current_floor.floor_num, current_call_dst], 
			CreditTransaction.Category.OPEX, 
	)
	$VFlowContainer / CallButton.disabled = true
	$ScrollContainer / ItemList.mouse_filter = MouseFilter.MOUSE_FILTER_IGNORE
	$Timer.wait_time = current_call_time
	$Timer.one_shot = true
	$Timer.start()
	set_process(true)

func _on_timer_timeout():
	current_floor.elevator.instant_summon(current_call_dst)
	$ScrollContainer / ItemList.mouse_filter = MouseFilter.MOUSE_FILTER_STOP
	$VFlowContainer / CallButton.disabled = false


	toast("skyline cabin has arrived", 3)
	_reset_all()

func _on_exit_button_pressed():
	minimize()
