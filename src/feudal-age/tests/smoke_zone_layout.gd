## smoke_zone_layout.gd — headless check that boot builds zones from the
## procedural generator using WorldInitializer's exported parameters.
## Run:  godot --path src/feudal-age --headless --script res://tests/smoke_zone_layout.gd
## Exit: 0 = PASS, 1 = FAIL
##
## Autoload-dependent scripts (ZoneAnchor3D, WorldInitializer) are never
## referenced as identifiers here — the anchor script is compared by identity
## and constants are read from the script constant map; WorldInitializer
## parameters are read as node properties.
extends SceneTree

const ANCHOR_SCRIPT_PATH := "res://scripts/world/ZoneAnchor3D.gd"
const GENERATOR_SCRIPT_PATH := "res://scripts/world/ZoneGenerator.gd"
const STARTER_FERTILITIES := {"Timber": 0.8, "Cereals": 0.3, "Berries": 0.5, "Iron Ore": 0.35, "Mushrooms": 0.4}
const STARTER_STOCKPILE := {"Timber": 30, "Berries": 10, "Mushrooms": 10}

var _gc: Node = null
var _frames: int = 0
var _anchor_script: Script = null
var _generator_script: Script = null

func _process(_delta: float) -> bool:
	if _anchor_script == null:
		_anchor_script = load(ANCHOR_SCRIPT_PATH) as Script
		if _anchor_script == null:
			_fail("ZoneAnchor3D.gd failed to load")
			return true
	if _generator_script == null:
		_generator_script = load(GENERATOR_SCRIPT_PATH) as Script
		if _generator_script == null:
			_fail("ZoneGenerator.gd failed to load")
			return true
	if _gc == null:
		var gc_scene: PackedScene = load("res://scenes/gamecoordinator/GameCoordinator.tscn")
		if gc_scene == null:
			_fail("GameCoordinator.tscn failed to load")
			return true
		_gc = gc_scene.instantiate()
		root.add_child(_gc)
		return false
	_frames += 1
	if _frames < 6:
		return false
	_verify_and_quit()
	return true

func _script_const(script: Script, key: String) -> float:
	var constants: Dictionary = script.get_script_constant_map()
	return float(constants.get(key, 0.0))

func _verify_and_quit() -> void:
	var world: Node = _gc.get_node_or_null("WorldSimulation")
	if world == null:
		_fail("WorldSimulation missing under GameCoordinator")
		return
	var container: Node3D = world.get_node_or_null("ZoneContainer")
	if container == null:
		_fail("ZoneContainer missing under WorldSimulation")
		return
	var initializer: Node = world.get_node_or_null("WorldInitializer")
	if initializer == null:
		_fail("WorldInitializer missing under WorldSimulation")
		return

	var zone_radius: float = _script_const(_anchor_script, "ZONE_RADIUS")
	var area_width: float = float(initializer.area_width)
	var area_height: float = float(initializer.area_height)
	var zone_count: int = int(initializer.zone_count)
	var seed_value: int = int(initializer.generation_seed)

	var expected: Array = _generator_script.new().generate(
		area_width, area_height, zone_count, seed_value, zone_radius * 2.0, zone_radius)
	if expected.size() != zone_count:
		_fail("generator returned %d zones for WorldInitializer params (%dx%d, count %d)" % [
			expected.size(), int(area_width), int(area_height), zone_count])
		return

	var anchors: Array = []
	for child in container.get_children():
		if child.get_script() == _anchor_script:
			anchors.append(child)
	if anchors.size() != zone_count:
		_fail("Expected %d zone anchors, found %d" % [zone_count, anchors.size()])
		return

	for i in anchors.size():
		var anchor: Node = anchors[i]
		var exp: Dictionary = expected[i]
		var exp_pos: Vector3 = exp["pos"]
		var got: Vector3 = anchor.global_position
		if absf(got.x - exp_pos.x) > 0.01 or absf(got.z - exp_pos.z) > 0.01:
			_fail("Zone %d at (%.2f, %.2f), generator said (%.2f, %.2f)" % [
				i + 1, got.x, got.z, exp_pos.x, exp_pos.z])
			return
		if int(anchor.coordinator_id) != int(exp["id"]):
			_fail("Zone %d coordinator_id %d != generated id %d" % [i + 1, anchor.coordinator_id, int(exp["id"])])
			return
		if String(anchor.zone_node.node_name) != String(exp["name"]):
			_fail("Zone %d name %s != generated %s" % [i + 1, anchor.zone_node.node_name, exp["name"]])
			return
		if got.x < zone_radius - 0.01 or got.x > area_width - zone_radius + 0.01 or got.z < zone_radius - 0.01 or got.z > area_height - zone_radius + 0.01:
			_fail("Zone %d at (%.1f, %.1f) outside inset area" % [i + 1, got.x, got.z])
			return

	# Default world: starter package on zone 1, procedural content elsewhere.
	var starter: Node = null
	for anchor in anchors:
		if int(anchor.zone_node.node_id) == 1:
			starter = anchor
	if starter == null:
		_fail("Zone id 1 missing")
		return
	if starter.zone_node.biome_id != "forest":
		_fail("Starter zone biome %s != forest" % starter.zone_node.biome_id)
		return
	if starter.zone_node.fertilities != STARTER_FERTILITIES:
		_fail("Starter zone fertilities %s != %s" % [str(starter.zone_node.fertilities), str(STARTER_FERTILITIES)])
		return
	for stock_key in STARTER_STOCKPILE:
		if int(starter.zone_node.stockpile.get(stock_key, -1)) != int(STARTER_STOCKPILE[stock_key]):
			_fail("Starter zone stockpile %s = %s, expected %s" % [
				stock_key, str(starter.zone_node.stockpile.get(stock_key, -1)), str(STARTER_STOCKPILE[stock_key])])
			return
	if starter.zone_node.local_workers.size() != 2:
		_fail("Starter zone has %d residents, expected 2" % starter.zone_node.local_workers.size())
		return
	var has_woodcutter: bool = false
	for worker in starter.zone_node.local_workers:
		if String(worker.qualification) == "woodcutter":
			has_woodcutter = true
			break
	if not has_woodcutter:
		_fail("Starter zone has no woodcutter resident")
		return

	# Non-starter zones use the generated biome and are inhabited from boot.
	for i in anchors.size():
		var anchor2: Node = anchors[i]
		var exp2: Dictionary = expected[i]
		if int(anchor2.zone_node.node_id) != 1 and String(anchor2.zone_node.biome_id) != String(exp2["biome"]):
			_fail("Zone %d biome %s != generated %s" % [i + 1, anchor2.zone_node.biome_id, exp2["biome"]])
			return
		if anchor2.zone_node.local_workers.is_empty():
			_fail("Zone %d has no residents (generator populants not spawned)" % (i + 1))
			return

	print("SMOKE: zone layout ok — %d zones generated in %dx%d area, starter zone intact" % [
		anchors.size(), int(area_width), int(area_height)])
	print("SMOKE: PASS")
	quit(0)

func _fail(reason: String) -> void:
	printerr("SMOKE: FAIL — " + reason)
	quit(1)
