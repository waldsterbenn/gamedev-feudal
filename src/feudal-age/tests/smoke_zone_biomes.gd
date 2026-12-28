## smoke_zone_biomes.gd — headless check for zone extents + biome prop scatter.
## Run:  godot --path src/feudal-age --headless --script res://tests/smoke_zone_biomes.gd
## Exit: 0 = PASS, 1 = FAIL
##
## NOTE: in --script mode autoloads are not registered while the test compiles,
## so scripts that use EventBus/ServiceLocator (ZoneAnchor3D, ZoneBiomeDecorator)
## must be loaded at runtime — never referenced as identifiers in this file.
extends SceneTree

const MIN_ZONE_RADIUS: float = 20.0
const MIN_BUILDING_RING_RADIUS: float = 12.0
## Props per biome: forest 30+4+15=49, meadow 18+6+35=59, fen 14+12+25=51.
## Biomes are rolled procedurally now, so the expected count is looked up from
## the anchor's own zone_node.biome_id instead of a fixed per-id table.
const EXPECTED_PROPS_BY_BIOME := {"forest": 49, "meadow": 59, "fen": 51}
const ANCHOR_SCRIPT_PATH := "res://scripts/world/ZoneAnchor3D.gd"
const DECORATOR_SCRIPT_PATH := "res://scripts/world/ZoneBiomeDecorator.gd"

var _gc: Node = null
var _frames: int = 0
var _anchor_script: Script = null
var _decorator_script: Script = null

func _process(_delta: float) -> bool:
	if _anchor_script == null:
		_anchor_script = load(ANCHOR_SCRIPT_PATH) as Script
		if _anchor_script == null:
			_fail("ZoneAnchor3D.gd failed to load")
			return true
	if _decorator_script == null:
		_decorator_script = load(DECORATOR_SCRIPT_PATH) as Script
		if _decorator_script == null:
			_fail("ZoneBiomeDecorator.gd failed to load")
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
	if _frames < 5:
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

	var zone_radius: float = _script_const(_anchor_script, "ZONE_RADIUS")
	var building_ring_radius: float = _script_const(_anchor_script, "BUILDING_RING_RADIUS")
	var min_clear_radius: float = _script_const(_decorator_script, "MIN_CLEAR_RADIUS")
	if zone_radius < MIN_ZONE_RADIUS:
		_fail("ZONE_RADIUS %.1f < %.1f" % [zone_radius, MIN_ZONE_RADIUS])
		return
	if building_ring_radius < MIN_BUILDING_RING_RADIUS:
		_fail("BUILDING_RING_RADIUS %.1f < %.1f" % [building_ring_radius, MIN_BUILDING_RING_RADIUS])
		return

	var anchors: Array = []
	for child in container.get_children():
		if child.get_script() == _anchor_script:
			anchors.append(child)
	if anchors.size() != 5:
		_fail("Expected 5 zone anchors, found %d" % anchors.size())
		return

	for anchor in anchors:
		var shape: CylinderShape3D = anchor.collision_shape.shape
		if not is_equal_approx(shape.radius, zone_radius):
			_fail("Zone %d collision radius %.2f != %.2f" % [anchor.coordinator_id, shape.radius, zone_radius])
			return

	for i in anchors.size():
		for j in range(i + 1, anchors.size()):
			var a: Vector3 = anchors[i].global_position
			var b: Vector3 = anchors[j].global_position
			var distance: float = Vector2(a.x - b.x, a.z - b.z).length()
			if distance < 2.0 * zone_radius:
				_fail("Zones %d and %d are %.1f m apart; need >= %.1f m" % [
					anchors[i].coordinator_id, anchors[j].coordinator_id, distance, 2.0 * zone_radius])
				return

	var total_props: int = 0
	for anchor in anchors:
		var biome: Node = anchor.get_node_or_null("Biome")
		if biome == null:
			_fail("Zone %d has no Biome decorator" % anchor.coordinator_id)
			return
		var expected: int = EXPECTED_PROPS_BY_BIOME.get(anchor.zone_node.biome_id, -1)
		if expected < 0:
			_fail("Zone %d has unknown biome id %s" % [anchor.coordinator_id, anchor.zone_node.biome_id])
			return
		if biome.get_child_count() != expected:
			_fail("Zone %d expected %d biome props, found %d" % [anchor.coordinator_id, expected, biome.get_child_count()])
			return
		total_props += biome.get_child_count()
		for prop in biome.get_children():
			var dx: float = prop.global_position.x - anchor.global_position.x
			var dz: float = prop.global_position.z - anchor.global_position.z
			var offset: float = Vector2(dx, dz).length()
			if offset < min_clear_radius or offset > zone_radius:
				_fail("Zone %d prop at %.1f m outside [%.1f, %.1f]" % [
					anchor.coordinator_id, offset, min_clear_radius, zone_radius])
				return
			if not _has_material_override(prop):
				_fail("Zone %d prop %s has no material override" % [anchor.coordinator_id, prop.name])
				return
			if not _has_visible_mesh(prop):
				_fail("Zone %d prop %s has no visible MeshInstance3D" % [anchor.coordinator_id, prop.name])
				return

	print("SMOKE: zone extents ok — radius=%.1f ring=%.1f anchors=%d" % [
		zone_radius, building_ring_radius, anchors.size()])
	print("SMOKE: biomes ok — %d props across %d zones" % [total_props, anchors.size()])
	print("SMOKE: PASS")
	quit(0)

func _has_material_override(node: Node) -> bool:
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh != null:
			for surface in mesh_instance.mesh.get_surface_count():
				if mesh_instance.get_surface_override_material(surface) != null:
					return true
	for child in node.get_children():
		if _has_material_override(child):
			return true
	return false

func _has_visible_mesh(node: Node) -> bool:
	if node is MeshInstance3D and node.visible:
		return true
	for child in node.get_children():
		if _has_visible_mesh(child):
			return true
	return false

func _fail(reason: String) -> void:
	printerr("SMOKE: FAIL — " + reason)
	quit(1)
