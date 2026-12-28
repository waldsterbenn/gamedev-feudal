extends SceneTree
## Smoke: ZoneMapView wired into UICoordinator (boots GameCoordinator).
## Run: godot --headless --path src/feudal-age --script res://tests/smoke_zone_map_ui.gd

const STATE_HUD_ONLY := 0
const STATE_INSPECTING_NODE := 1
const STATE_MAP_VIEW := 3

var _gc: Node = null
var _frames: int = 0
var _stage: int = 0
var _ui: Node = null
var _map: Control = null
var _event_bus: Node = null

func _process(_delta: float) -> bool:
	match _stage:
		0:
			var scene: PackedScene = load("res://scenes/gamecoordinator/GameCoordinator.tscn") as PackedScene
			if scene == null:
				_fail("GameCoordinator.tscn failed to load")
				return true
			_gc = scene.instantiate()
			root.add_child(_gc)
			_stage = 1
			return false
		1:
			_frames += 1
			if _frames < 6:
				return false
			_ui = _gc.get_node("WorldSimulation/UICoordinator")
			_map = _ui.get_node_or_null("ZoneMapView") as Control
			_event_bus = root.get_node("EventBus")
			if _map == null:
				_fail("ZoneMapView node missing under UICoordinator")
				return true
			if _map.visible:
				_fail("map must start hidden")
				return true
			if int(_ui.current_ui_state) != STATE_HUD_ONLY:
				_fail("UI should start in HUD_ONLY, got %s" % str(_ui.current_ui_state))
				return true
			_event_bus.ui.management_mode_changed.emit(true)
			_event_bus.ui.map_view_toggled.emit(true)
			_stage = 2
			return false
		2:
			if int(_ui.current_ui_state) != STATE_MAP_VIEW or not _map.visible:
				_fail("map_view_toggled(true) should enter MAP_VIEW and show the map")
				return true
			var records: Array[Dictionary] = _map.get_marker_records()
			if records.size() != 5:
				_fail("expected 5 zone markers, got %d" % records.size())
				return true
			var names: Dictionary = {}
			for rec in records:
				var zone_name: String = String(rec["name"])
				if zone_name == "" or String(rec["biome"]) == "":
					_fail("marker record missing name/biome: %s" % str(rec))
					return true
				names[zone_name] = true
			if names.size() != 5:
				_fail("zone names are not unique")
				return true
			_map.select_zone(1)
			var joined: String = " | ".join(_map.get_info_lines())
			for needle in ["Name: ", "Biome: forest", "Tier: Wilderness", "Residents: 2"]:
				if not joined.contains(needle):
					_fail("starter zone info missing '%s' — got %s" % [needle, joined])
					return true
			for i in records.size():
				if not _map.select_zone_by_index(i):
					_fail("select_zone_by_index(%d) failed" % i)
					return true
				if not "|".join(_map.get_info_lines()).contains("Name: "):
					_fail("zone index %d produced no info lines" % i)
					return true
			_map.select_zone(1)
			_ui.inspect_selected_map_zone()
			_stage = 3
			return false
		3:
			if int(_ui.current_ui_state) != STATE_INSPECTING_NODE:
				_fail("inspect_selected_map_zone should open INSPECTING_NODE, got %s" % str(_ui.current_ui_state))
				return true
			if _map.visible:
				_fail("map should hide when inspection opens")
				return true
			_event_bus.ui.zone_deselected.emit()
			_event_bus.ui.map_view_toggled.emit(true)
			_stage = 4
			return false
		4:
			if int(_ui.current_ui_state) != STATE_MAP_VIEW:
				_fail("map should reopen in MAP_VIEW")
				return true
			_event_bus.ui.management_mode_changed.emit(false)
			_stage = 5
			return false
		5:
			if int(_ui.current_ui_state) != STATE_HUD_ONLY or _map.visible:
				_fail("leaving management mode must close the map")
				return true
			print("SMOKE: zone map UI ok — 5 zones, selection, inspect, close")
			print("SMOKE: PASS")
			quit(0)
			return true
	return false

func _fail(reason: String) -> void:
	printerr("SMOKE: FAIL — " + reason)
	quit(1)
