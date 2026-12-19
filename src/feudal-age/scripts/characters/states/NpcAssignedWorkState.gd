# ============================================================================
# LEGACY CODE — outside the Management module and Terrain generator.
# Retained for now; scheduled for refactor or removal. Do not extend.
# ============================================================================
extends StateNode
class_name NpcAssignedWorkState

## State entered when an NPC has been assigned to a ZoneNode by the ManagementAPI.
## Steers the NPC to their assigned workplace (job building, or the zone anchor
## for free builders), then works in place. Re-evaluates the target every day
## tick so reallocations (job changes, new buildings) send them somewhere new.

@export var move_speed: float = 1.5
@export var arrival_threshold: float = 1.2
## Minimum target shift (meters) that counts as a new workplace to walk to.
@export var retarget_threshold: float = 0.25

var _target_position: Vector3 = Vector3.ZERO
var _has_target: bool = false
var _arrived: bool = false
var _management_comp: ManagementPopulantComponent = null

func enter(_data: Dictionary = {}) -> void:
	_arrived = false
	_has_target = false
	_management_comp = owner.get_node_or_null("ManagementPopulantComponent")
	if not EventBus.day_ticked.is_connected(_on_day_changed):
		EventBus.day_ticked.connect(_on_day_changed)
	if _refresh_target():
		_set_walking_visual()
	elif _management_comp and not _management_comp.is_assigned():
		state_machine.change_state_by_path("Idle")

func exit() -> void:
	if EventBus.day_ticked.is_connected(_on_day_changed):
		EventBus.day_ticked.disconnect(_on_day_changed)

func physics_update(delta: float) -> void:
	var npc: NPC = owner as NPC
	if not npc:
		return

	# If we have no assignment any more, fall back to idle
	if _management_comp and not _management_comp.is_assigned():
		state_machine.change_state_by_path("Idle")
		return

	if not _has_target:
		npc.velocity = Vector3.ZERO
		return

	if _arrived:
		# Stand still at worksite
		npc.velocity = Vector3.ZERO
		return

	if _planar_distance(npc.global_position, _target_position) < arrival_threshold:
		_arrived = true
		npc.velocity = Vector3.ZERO
		if npc.visuals:
			npc.visuals.play_clip("Use_Item") # Work cycle at the worksite
		return

	# Navigate toward target on the horizontal plane
	var direction: Vector3 = _target_position - npc.global_position
	direction.y = 0.0
	direction = direction.normalized()

	if not npc.is_on_floor():
		npc.velocity.y += -9.8 * delta
	else:
		npc.velocity.y = 0.0

	npc.velocity.x = direction.x * move_speed
	npc.velocity.z = direction.z * move_speed

	if direction.length_squared() > 0.001:
		npc.look_at(npc.global_position + direction, Vector3.UP)

func _planar_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _set_walking_visual() -> void:
	var npc: NPC = owner as NPC
	if npc and npc.visuals:
		npc.visuals.play_clip("Walking_A", move_speed)

## Resolves the current workplace target from ManagementAPI.
## Returns true when a valid target was found.
func _refresh_target() -> bool:
	if not _management_comp:
		_has_target = false
		return false

	# Use the explicit workplace marker if one has been set
	if _management_comp.current_3d_workplace_target != null:
		_target_position = _management_comp.current_3d_workplace_target.global_position
		_has_target = true
		return true

	# Fallback: query ManagementAPI for assignment data
	var api = ServiceLocator.get_management_service()
	if api:
		var assignment: Dictionary = api.get_character_assignment(_management_comp.character_id)
		if assignment.has("work_target_position"):
			_target_position = assignment["work_target_position"]
			_has_target = true
			return true
	_has_target = false
	return false

func _on_day_changed(_new_day: int) -> void:
	# Re-evaluate target each day so workers respond to reallocation
	var previous_target: Vector3 = _target_position
	var had_target: bool = _has_target
	if not _refresh_target():
		return
	if not had_target or _planar_distance(previous_target, _target_position) > retarget_threshold:
		_arrived = false
		_set_walking_visual()
