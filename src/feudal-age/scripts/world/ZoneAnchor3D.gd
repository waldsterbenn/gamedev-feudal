extends Area3D
class_name ZoneAnchor3D

@export var zone_node: ZoneNode

@onready var collision_shape: CollisionShape3D = $CollisionShape3D
@onready var visual_mesh: MeshInstance3D = $VisualMesh

var coordinator_id: int = -1

## BuildingInstance -> spawned visual Node3D (filled by _spawn_building_visual)
var _building_visuals: Dictionary = {}

const ZONE_RADIUS: float = 24.0
const RING_THICKNESS: float = 0.35
const BUILDING_RING_RADIUS: float = 14.0
const BUILDING_SLOTS: int = 8
## Standing distance from a building's center: clear of its collision footprint
## (forager_hut box half-extent 1.7 m + NPC capsule radius) while still adjacent.
const WORKSTATION_STAND_DISTANCE: float = 2.6
const WORKER_SLOT_ANGLE: float = 0.55

func _ready() -> void:
	# Register in group so ManagementModeController can toggle all anchors at once
	add_to_group("zone_anchors")
	_apply_zone_extent()

	EventBus.ui.management_mode_changed.connect(_on_management_mode_changed)

	# Connect Area3D input event for click detection
	input_event.connect(_on_input_event)

	# Start in dormant state
	toggle_management_view(false)

## Applies ZONE_RADIUS to the collision shape and the selection ring so the
## scene file never carries a stale radius.
func _apply_zone_extent() -> void:
	var shape := collision_shape.shape as CylinderShape3D
	if shape != null:
		shape.radius = ZONE_RADIUS
	var ring_material: Material = null
	if visual_mesh.mesh is PrimitiveMesh:
		ring_material = (visual_mesh.mesh as PrimitiveMesh).material
	var ring := TorusMesh.new()
	ring.inner_radius = ZONE_RADIUS - RING_THICKNESS
	ring.outer_radius = ZONE_RADIUS
	ring.rings = 64
	ring.ring_segments = 6
	ring.material = ring_material
	visual_mesh.mesh = ring

func initialize(node: ZoneNode) -> void:
	zone_node = node
	_decorate_biome()
	
	# Register this zone into the shared FiefStateResource context
	var api = ServiceLocator.get_management_service()
	if api != null and api.game_coordinator != null:
		var ctx = api.game_coordinator.game_context
		if ctx != null:
			ctx.world_nodes[zone_node.node_id] = zone_node
			
	if not zone_node.building_completed.is_connected(_on_building_completed):
		zone_node.building_completed.connect(_on_building_completed)

	if not zone_node.building_ordered.is_connected(_on_building_ordered):
		zone_node.building_ordered.connect(_on_building_ordered)

## Creates (once) the child decorator and scatters props for the zone's biome.
func _decorate_biome() -> void:
	if zone_node == null:
		return
	var decorator: ZoneBiomeDecorator = get_node_or_null("Biome") as ZoneBiomeDecorator
	if decorator == null:
		decorator = ZoneBiomeDecorator.new()
		decorator.name = "Biome"
		add_child(decorator)
	decorator.decorate(zone_node.node_id, zone_node.biome_id)

func toggle_management_view(is_active: bool) -> void:
	if visual_mesh:
		visual_mesh.visible = is_active

	if is_active:
		collision_layer = 8 # Layer 4 (interaction)
		collision_mask = 0
	else:
		collision_layer = 0
		collision_mask = 0

## Handles mouse clicks on the anchor when management mode is active
func _on_input_event(_camera: Node, event: InputEvent, _position: Vector3, _normal: Vector3, _shape_idx: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if zone_node != null:
			EventBus.ui.zone_selected.emit(zone_node)

func _on_management_mode_changed(is_active: bool) -> void:
	toggle_management_view(is_active)

func _on_building_ordered(_node_id: int, building: BuildingInstance) -> void:
	_spawn_building_visual(building)

func _on_building_completed(node_id: int, building_id: String) -> void:
	EventBus.ui.message_logged.emit("Building completed in node %d: %s" % [node_id, building_id], "info")
	# Visual already spawned at order time (#70) — no second instance

## Instantiates the blueprint's primitive scene in-world at order time (#70)
func _spawn_building_visual(building: BuildingInstance) -> void:
	var path: String = building.blueprint.visual_scene_path
	if path == "" or not ResourceLoader.exists(path):
		return
	var scene = load(path)
	if scene == null:
		return
	var instance = scene.instantiate()
	add_child(instance)
	# Construction feedback (#70): bind the live instance so the visual
	# grows/solidifies with progress
	if instance.has_method("setup"):
		instance.setup(building)

	# Arrange buildings in a circle around the node anchor
	var building_index: int = zone_node.buildings.find(building)
	if building_index == -1:
		building_index = zone_node.buildings.size() - 1
	var angle: float = _building_angle(building_index)
	instance.position = Vector3(cos(angle) * BUILDING_RING_RADIUS, 0, sin(angle) * BUILDING_RING_RADIUS)
	_building_visuals[building] = instance

func _building_angle(building_index: int) -> float:
	return building_index * (2 * PI / float(BUILDING_SLOTS))

## World position of a building's visual (falls back to its ring slot around
## the anchor if no visual was spawned for it).
func get_building_world_position(building: BuildingInstance) -> Vector3:
	if building == null:
		return global_position
	if _building_visuals.has(building):
		var visual: Node3D = _building_visuals[building]
		if is_instance_valid(visual):
			return visual.global_position
	var building_index: int = zone_node.buildings.find(building) if zone_node else -1
	if building_index == -1:
		return global_position
	var angle: float = _building_angle(building_index)
	return global_position + Vector3(cos(angle) * BUILDING_RING_RADIUS, 0.0, sin(angle) * BUILDING_RING_RADIUS)

## World position an NPC assigned to this zone walks to: the workplace building
## they are assigned to (with a small per-worker offset so coworkers don't
## stack on the same point), or the zone anchor itself when they have no
## building assignment (e.g. free builders).
func get_workplace_position(character_id: int) -> Vector3:
	if zone_node:
		for building in zone_node.buildings:
			if building.assigned_worker_ids.has(character_id):
				var building_pos: Vector3 = get_building_world_position(building)
				# Stand on the camp-facing side of the building, clear of its
				# collision box; coworkers fan out by slot angle.
				var to_anchor: Vector3 = global_position - building_pos
				to_anchor.y = 0.0
				if to_anchor.length_squared() < 0.001:
					to_anchor = Vector3(1.0, 0.0, 0.0)
				to_anchor = to_anchor.normalized()
				var slot_index: int = building.assigned_worker_ids.find(character_id)
				var spread: float = (float(slot_index) - 0.5 * float(building.assigned_worker_ids.size() - 1)) * WORKER_SLOT_ANGLE
				var stand_dir: Vector3 = to_anchor.rotated(Vector3.UP, spread)
				return building_pos + stand_dir * WORKSTATION_STAND_DISTANCE
	# No building assignment: gather at the zone anchor, spread deterministically
	# by character id so residents do not occupy the exact same spot.
	var anchor_angle: float = float(character_id) * 2.399963
	var anchor_offset: Vector3 = Vector3(cos(anchor_angle), 0.0, sin(anchor_angle)) * 1.5
	return global_position + anchor_offset
