extends SceneTree
## Smoke: camp-start starvation leeway + food countdown bar.
## Verifies founding provisions on establish_camp, days-to-starvation in
## ManagementAPI inspection data, and the FoodBar/FoodValueLabel rendering.
## Stage-machine over _process (await does not resume in --script mode).

var _stage: int = 0
var _api: Node = null
var _zone: Resource = null
var _menu: Control = null
var _frames: int = 0
var _gc: Node = null

func _process(_delta: float) -> bool:
	_frames += 1
	match _stage:
		0:
			if _gc == null:
				var gc_scene: PackedScene = load("res://scenes/gamecoordinator/GameCoordinator.tscn")
				_gc = gc_scene.instantiate()
				root.add_child(_gc)
				return false
			if _frames < 8:
				return false
			var sl: Node = root.get_node_or_null("ServiceLocator")
			_api = sl.get_management_service() if sl else null
			if _api == null:
				_fail("ManagementAPI not registered")
				return true
			_zone = _gc.game_context.world_nodes[1]
			# Before camp: zone 1's authored 10 berries + 10 mushrooms.
			if _zone.stockpile.get("Berries", -1) != 10 or _zone.stockpile.get("Mushrooms", -1) != 10:
				_fail("pre-camp stockpile unexpected: %s" % str(_zone.stockpile))
				return true
			_stage = 1
		1:
			# Establish camp -> founding provisions (+40 rations: 20/20).
			_api.establish_camp(1)
			if _zone.stockpile.get("Berries", -1) != 30 or _zone.stockpile.get("Mushrooms", -1) != 30:
				_fail("founding provisions missing: %s (expected Berries 30, Mushrooms 30)" % str(_zone.stockpile))
				return true
			var data: Dictionary = _api.get_node_inspection_data(1)
			if data.get("food_days", -1) != 30:
				_fail("food_days before first tick: %s (expected 30 = 60 rations / 2 residents)" % str(data.get("food_days")))
				return true
			if data.get("food_total", -1) != 60:
				_fail("food_total: %s (expected 60)" % str(data.get("food_total")))
				return true
			print("SMOKE: founding provisions granted — 60 rations, 30 days runway for 2 residents")
			_stage = 2
		2:
			# One tick: 2 residents eat 2 berries -> 58 rations, net -2/day.
			_gc._on_simulation_tick_elapsed()
			var data: Dictionary = _api.get_node_inspection_data(1)
			if data.get("food_days", -1) != 29:
				_fail("food_days after 1 tick: %s (expected 29 = 58 / 2)" % str(data.get("food_days")))
				return true
			print("SMOKE: day tick consumption counted — 29 days remaining")
			_stage = 3
		3:
			# Food countdown UI: open the inspection panel, check the bar and
			# labels. With 29 days > 15 bar max, the bar is full. The value lives
			# in FoodValueLabel; FoodNoteLabel carries the "until starvation" line.
			var menu_scene: PackedScene = load("res://scenes/ui/ZoneInspectionMenu.tscn")
			_menu = menu_scene.instantiate()
			root.add_child(_menu)
			_menu.open_inspection_window(1)
			var section: Control = _menu.get_node("%FoodSection")
			var bar: ProgressBar = _menu.get_node("%FoodBar")
			var value: Label = _menu.get_node("%FoodValueLabel")
			var note: Label = _menu.get_node("%FoodNoteLabel")
			if not section.visible:
				_fail("food section hidden for an established camp")
				return true
			if bar.value != bar.max_value:
				_fail("bar not full at 29 days (value=%f max=%f)" % [bar.value, bar.max_value])
				return true
			if not value.text.contains("29 days"):
				_fail("food value wrong: '%s'" % value.text)
				return true
			if not note.text.contains("until starvation"):
				_fail("food note wrong: '%s'" % note.text)
				return true
			print("SMOKE: food bar full at 29 days — '%s %s'" % [value.text, note.text])
			_stage = 4
		4:
			# Low food: 5 rations at net -2/day -> 2 days, bar reads 2/15.
			_zone.stockpile["Berries"] = 5
			_zone.stockpile["Mushrooms"] = 0
			_gc._on_simulation_tick_elapsed()
			_menu.open_inspection_window(1)
			var bar: ProgressBar = _menu.get_node("%FoodBar")
			var value: Label = _menu.get_node("%FoodValueLabel")
			if _zone.get_food_days_remaining() != 1:
				# 5 - 2 eaten = 3 left, net -2/day -> 3/2 = 1 day
				_fail("low-food runway: %d (expected 1 = 3 rations / 2 per day)" % _zone.get_food_days_remaining())
				return true
			if bar.value != 1.0:
				_fail("bar value at 1 day: %f (expected 1.0)" % bar.value)
				return true
			if not value.text.contains("1 day"):
				_fail("food value at 1 day wrong: '%s'" % value.text)
				return true
			if not value.has_theme_color_override("font_color"):
				_fail("low-food warning not tinted (expected colour override on the value)")
				return true
			print("SMOKE: low-food countdown — '%s', bar %f/%f" % [value.text, bar.value, bar.max_value])
			_stage = 45
		45:
			# Stable supply: a producing forager keeps the pantry from
			# dwindling -> food_days = -1 and the countdown section hides.
			_force_complete("forager_hut")
			if not _api.adjust_job_target(1, "forager", 1):
				_fail("forager posting refused with a completed hut")
				return true
			_gc._on_simulation_tick_elapsed()
			var data: Dictionary = _api.get_node_inspection_data(1)
			if data.get("food_days", 0) != -1:
				_fail("food_days with producing forager: %s (expected -1 = stable)" % str(data.get("food_days")))
				return true
			_menu.open_inspection_window(1)
			var section: Control = _menu.get_node("%FoodSection")
			if section.visible:
				_fail("food countdown visible while supplies are stable")
				return true
			print("SMOKE: steady supply — countdown hidden (food_days=-1)")
			_stage = 5
		5:
			# Run out: famine latches, countdown hits 0 and reads FAMINE.
			_zone.stockpile["Berries"] = 0
			_zone.stockpile["Mushrooms"] = 0
			_gc._on_simulation_tick_elapsed()
			if not _zone.famine_latched:
				_fail("famine did not latch at 0 food")
				return true
			var data: Dictionary = _api.get_node_inspection_data(1)
			if data.get("food_days", -1) != 0:
				_fail("food_days during famine: %s (expected 0)" % str(data.get("food_days")))
				return true
			_menu.open_inspection_window(1)
			var bar: ProgressBar = _menu.get_node("%FoodBar")
			var value: Label = _menu.get_node("%FoodValueLabel")
			var famine_title: Label = _menu.get_node("%FamineTitle")
			if bar.value != 0.0:
				_fail("bar value during famine: %f (expected 0)" % bar.value)
				return true
			if not value.text.contains("0 days"):
				_fail("food value during famine wrong: '%s'" % value.text)
				return true
			if not famine_title.text.contains("FAMINE"):
				_fail("famine banner title wrong: '%s'" % famine_title.text)
				return true
			print("SMOKE: famine latched — countdown 0, '%s'" % famine_title.text)
			_stage = 6
		6:
			# Wilderness zone hides the food section (nobody eating yet).
			_menu.open_inspection_window(2)
			var section: Control = _menu.get_node("%FoodSection")
			if section.visible:
				_fail("food section visible in wilderness zone")
				return true
			print("SMOKE: food section hidden in wilderness")
			print("SMOKE: PASS")
			quit(0)
			return true
	return false

## Completes (ordering first if needed) the building of the given id.
func _force_complete(building_id: String) -> Resource:
	var bp: Resource = load("res://data/blueprints/%s.tres" % building_id)
	if bp == null:
		return null
	for building in _zone.buildings:
		if building.blueprint.building_id == building_id:
			building.is_completed = true
			building.construction_progress = building.blueprint.total_work_required
			_zone.building_completed.emit(_zone.node_id, building_id)
			return building
	_api.order_building(1, bp)
	for building in _zone.buildings:
		if building.blueprint.building_id == building_id:
			building.is_completed = true
			building.construction_progress = building.blueprint.total_work_required
			_zone.building_completed.emit(_zone.node_id, building_id)
			return building
	return null

func _fail(reason: String) -> void:
	print("SMOKE: FAIL — " + reason)
	quit(1)
