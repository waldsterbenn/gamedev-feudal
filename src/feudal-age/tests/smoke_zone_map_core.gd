extends SceneTree
## Smoke: ZoneMapView pure logic — projection, marker records, picking,
## selection and the zone data panel. No GameCoordinator boot required.
## Run: godot --headless --path src/feudal-age --script res://tests/smoke_zone_map_core.gd

class FakeAnchor extends Node3D:
	var zone_node: ZoneNode

const MAP_SCRIPT_PATH := "res://scripts/ui/zone_map_view.gd"
const ZONE_NODE_PATH := "res://scripts/management/resources/ZoneNode.gd"

var _map: Control = null
var _stage: int = 0
var _a1: FakeAnchor = null
var _a2: FakeAnchor = null

func _process(_delta: float) -> bool:
	match _stage:
		0:
			var map_script: Script = load(MAP_SCRIPT_PATH) as Script
			if map_script == null:
				_fail("zone_map_view.gd failed to load")
				return true
			_map = map_script.new() as Control
			_map.size = Vector2(1152.0, 648.0)
			root.add_child(_map)

			# 1. Pure projection maths
			var rect := Rect2(10.0, 20.0, 320.0, 240.0)
			if _map.world_to_map_rect(Vector2(0.0, 0.0), Vector2(320.0, 240.0), rect) != Vector2(10.0, 20.0):
				_fail("world_to_map_rect origin mismatch")
				return true
			if _map.world_to_map_rect(Vector2(320.0, 240.0), Vector2(320.0, 240.0), rect) != Vector2(330.0, 260.0):
				_fail("world_to_map_rect far corner mismatch")
				return true
			if absf(_map.marker_radius_for(24.0, Vector2(320.0, 240.0), Rect2(0.0, 0.0, 640.0, 480.0)) - 48.0) > 0.01:
				_fail("marker_radius_for expected 48 px")
				return true

			# 2. Two synthetic zones, passed in reverse order
			var z1: ZoneNode = (load(ZONE_NODE_PATH) as Script).new() as ZoneNode
			z1.node_id = 1
			z1.node_name = "Alpha Hollow"
			z1.biome_id = "forest"
			z1.current_tier = ZoneNode.SettlementTier.WILDERNESS
			var z2: ZoneNode = (load(ZONE_NODE_PATH) as Script).new() as ZoneNode
			z2.node_id = 2
			z2.node_name = "Beta Fen"
			z2.biome_id = "fen"
			z2.current_tier = ZoneNode.SettlementTier.CAMP
			z2.fertilities = {"Timber": 0.45, "Cereals": 0.3, "Berries": 0.5, "Mushrooms": 0.6}
			z2.stockpile = {"Timber": 7, "Berries": 3, "Mushrooms": 2}
			_a1 = FakeAnchor.new()
			_a1.zone_node = z1
			root.add_child(_a1)
			_a1.global_position = Vector3(100.0, 0.0, 50.0)
			_a2 = FakeAnchor.new()
			_a2.zone_node = z2
			root.add_child(_a2)
			_a2.global_position = Vector3(200.0, 0.0, 150.0)
			_map.open_map([_a2, _a1], Vector2(320.0, 240.0), 24.0)
			_stage = 1
		1:
			if not _map.visible:
				_fail("map should be visible after open_map")
				return true
			var records: Array[Dictionary] = _map.get_marker_records()
			if records.size() != 2:
				_fail("expected 2 marker records, got %d" % records.size())
				return true
			if int(records[0]["zone_id"]) != 1 or int(records[1]["zone_id"]) != 2:
				_fail("marker records not sorted by zone id")
				return true
			var map_rect: Rect2 = _map._map_rect()
			var expected: Vector2 = _map.world_to_map_rect(Vector2(200.0, 150.0), Vector2(320.0, 240.0), map_rect)
			if (records[1]["pos"] as Vector2).distance_to(expected) > 0.01:
				_fail("marker position %s != projected %s" % [str(records[1]["pos"]), str(expected)])
				return true
			if int(_map.pick_zone_at(records[1]["pos"])) != 2:
				_fail("pick_zone_at marker centre should return zone 2")
				return true
			if int(_map.pick_zone_at(Vector2(-9999.0, -9999.0))) != -1:
				_fail("pick_zone_at empty space should return -1")
				return true
			if _map.get_selected_zone_id() != 1:
				_fail("first zone should be selected by default, got %d" % _map.get_selected_zone_id())
				return true
			if not _map.select_zone_by_index(1):
				_fail("select_zone_by_index(1) should succeed")
				return true
			if _map.get_selected_zone_id() != 2:
				_fail("select_zone_by_index(1) should select zone 2")
				return true
			_map.select_zone(99)
			if _map.get_selected_zone_id() != 2:
				_fail("unknown zone selection must be ignored")
				return true
			var joined: String = " | ".join(_map.get_info_lines())
			for needle in ["Name: Beta Fen", "Biome: fen", "Tier: Camp", "Residents: 0", "Timber: 7", "Mushrooms: 2", "Status: Stable"]:
				if not joined.contains(needle):
					_fail("info lines missing '%s' — got %s" % [needle, joined])
					return true
			_map.close_map()
			if _map.visible:
				_fail("map should hide after close_map")
				return true
			print("SMOKE: map projection/markers/info ok")
			print("SMOKE: PASS")
			quit(0)
			return true
	return false

func _fail(reason: String) -> void:
	printerr("SMOKE: FAIL — " + reason)
	quit(1)
