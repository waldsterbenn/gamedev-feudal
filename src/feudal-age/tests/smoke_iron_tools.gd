extends SceneTree
## Smoke: Iron Ore -> Tools production chain.
## Forager Hut hosts two jobs (forager + iron_miner); Smithy hosts make_tool,
## which slowly converts 2 Iron Ore -> 1 Tool (8 worker-days), stored and
## capped at 40 Tools.

var _stage: int = 0
var _frames: int = 0
var _gc: Node = null
var _api: Node = null
var _zone: Resource = null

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
			_stage = 1
		1:
			# Forager Hut enables BOTH forager and iron_miner posts (shared 2 posts).
			_api.establish_camp(1)
			var hut: Resource = _force_complete("forager_hut")
			if hut == null:
				_fail("forager_hut missing")
				return true
			if _zone._building_capacity("iron_miner") != 2:
				_fail("forager_hut must enable 2 iron_miner slots, got %d" % _zone._building_capacity("iron_miner"))
				return true
			if _zone._building_capacity("forager") != 2:
				_fail("forager capacity changed: %d" % _zone._building_capacity("forager"))
				return true
			if not _api.adjust_job_target(1, "iron_miner", 2):
				_fail("iron_miner posting refused with completed Forager Hut")
				return true
			_tick()
			# yield = roundi(2 * 3 * 0.35) = 2 Iron Ore; 2 residents ate 2 berries.
			var ore: int = _zone.stockpile.get("Iron Ore", 0)
			if ore != 2:
				_fail("iron ore yield wrong: %d (expected 2)" % ore)
				return true
			print("SMOKE: Forager Hut hosts 2 iron_miners — Iron Ore 0 -> %d" % ore)
			# Iron miners must walk to the Forager Hut, not the zone anchor.
			var miner_ids: Array = _zone._assigned_workers_by_job.get("iron_miner", [])
			if miner_ids.is_empty():
				_fail("no iron_miner assigned in allocation")
				return true
			var assignment: Dictionary = _api.get_character_assignment(miner_ids[0])
			if assignment.get("job_type", "") != "iron_miner":
				_fail("assignment job_type '%s' != iron_miner" % str(assignment.get("job_type", "")))
				return true
			# Untyped on purpose: naming ZoneAnchor3D would compile that script
			# in --script mode where the EventBus autoload is not an identifier.
			var anchor: Node = null
			for a in get_nodes_in_group("zone_anchors"):
				var a_node: Variant = a.get("zone_node")
				if a_node != null and a_node.node_id == 1:
					anchor = a
					break
			if anchor == null:
				_fail("zone anchor not found")
				return true
			var hut_pos: Vector3 = anchor.call("get_building_world_position", hut)
			var target: Vector3 = assignment.get("work_target_position", Vector3.ZERO)
			var planar: float = Vector2(target.x - hut_pos.x, target.z - hut_pos.z).length()
			if planar < 1.0 or planar > 4.0:
				_fail("iron miner target %.2f m from Forager Hut (expected workstation ~2.6 m), assignment=%s" % [planar, str(assignment)])
				return true
			print("SMOKE: iron miner walks to Forager Hut (target %.2f m from building)" % planar)
			_stage = 2
		2:
			# Iron Ore cap at 60 (from Forager Hut storage_caps).
			_zone.stockpile["Iron Ore"] = 59
			_tick()
			if _zone.stockpile.get("Iron Ore", -1) != 60:
				_fail("iron ore cap wrong: %s (expected 60)" % str(_zone.stockpile.get("Iron Ore")))
				return true
			print("SMOKE: Iron Ore capped at 60")
			_stage = 3
		3:
			# Smithy blueprint: 2 make_tool slots, Tools cap 40.
			var smithy: Resource = _force_complete("smithy")
			if smithy == null:
				_fail("smithy blueprint missing")
				return true
			if _zone._building_capacity("make_tool") != 2:
				_fail("smithy make_tool capacity %d != 2" % _zone._building_capacity("make_tool"))
				return true
			_api.adjust_job_target(1, "iron_miner", -2)
			if not _api.adjust_job_target(1, "make_tool", 2):
				_fail("make_tool posting refused with completed Smithy")
				return true
			_zone.stockpile["Iron Ore"] = 10
			_zone.stockpile["Tools"] = 0
			_zone.craft_progress = 0.0
			_tick()
			# Slow craft: 2 smiths add only 2 of 8 required progress after 1 day.
			if _zone.stockpile.get("Tools", 0) != 0:
				_fail("tool crafted too fast: Tools=%d after 1 tick" % _zone.stockpile.get("Tools", 0))
				return true
			if absf(_zone.craft_progress - 2.0) > 0.01:
				_fail("craft_progress %.2f != 2.0 after 1 tick with 2 smiths" % _zone.craft_progress)
				return true
			print("SMOKE: Make Tool is slow — 0 tools after 1 day (progress %.1f/8)" % _zone.craft_progress)
			_stage = 4
		4:
			# 3 more days reach 8 worker-days -> 1 Tool for 2 Iron Ore.
			for i in 3:
				_tick()
			if _zone.stockpile.get("Tools", -1) != 1:
				_fail("expected 1 Tool after 4 days with 2 smiths, got %d" % _zone.stockpile.get("Tools", -1))
				return true
			if _zone.stockpile.get("Iron Ore", -1) != 8:
				_fail("expected 8 Iron Ore after crafting (10 - 2), got %d" % _zone.stockpile.get("Iron Ore", -1))
				return true
			if int(_zone._get_assigned_count("make_tool")) != 2:
				_fail("make_tool workers %d != 2" % _zone._get_assigned_count("make_tool"))
				return true
			print("SMOKE: 2 smiths + 2 Iron Ore -> 1 Tool over 4 days")
			_stage = 5
		5:
			# Tools storage cap 40 halts crafting and ore consumption.
			_zone.stockpile["Tools"] = 39
			_zone.stockpile["Iron Ore"] = 10
			_zone.craft_progress = 0.0
			for i in 8:
				_tick()
			if _zone.stockpile.get("Tools", -1) != 40:
				_fail("tools cap wrong: %s (expected 40)" % str(_zone.stockpile.get("Tools")))
				return true
			if _zone.stockpile.get("Iron Ore", -1) != 8:
				_fail("ore kept draining at tool cap: %d (expected 8)" % _zone.stockpile.get("Iron Ore", -1))
				return true
			# Inspection API exposes the new fields.
			var data: Dictionary = _api.get_node_inspection_data(1)
			for key in ["iron_ore_stock", "tools_stock"]:
				if not data.has(key):
					_fail("inspection data missing %s" % key)
					return true
			if not data["job_assignments"].has("iron_miner") or not data["job_assignments"].has("make_tool"):
				_fail("inspection job_assignments missing new jobs")
				return true
			if not data["job_caps"].has("iron_miner") or not data["job_caps"].has("make_tool"):
				_fail("inspection job_caps missing new jobs")
				return true
			print("SMOKE: Tools capped at 40 — crafting halts at cap, ore no longer consumed")
			print("SMOKE: PASS")
			quit(0)
			return true
	return false

func _tick() -> void:
	_gc._on_simulation_tick_elapsed()

func _force_complete(building_id: String) -> Resource:
	var bp_path: String = "res://data/blueprints/" + building_id + ".tres"
	var bp: Resource = load(bp_path)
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
