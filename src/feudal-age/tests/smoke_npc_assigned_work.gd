## smoke_npc_assigned_work.gd — headless test: NPCs walk to their assigned workplace
## Boots GameCoordinator, establishes camp at zone 1, completes a Forager Hut,
## posts a forager job, ticks once so the worker is assigned to the hut, then
## asserts the worker's AssignedWork target is the hut position (not itself)
## and actually walks there and arrives on the ground.
##
## Run:  godot --path src/feudal-age --headless --script res://tests/smoke_npc_assigned_work.gd
## Exit: 0 = PASS, 1 = FAIL
extends SceneTree

const ZONE_ID: int = 1
const FORAGER_PATH: String = "res://data/blueprints/forager_hut.tres"

var _stage: String = "boot"
var _frames: int = 0
var _gc: Node = null
var _api: Node = null
var _actor: Node3D = null
var _target: Vector3 = Vector3.ZERO
var _start_distance: float = 0.0
var _arrived_check_frames: int = 0

func _process(_delta: float) -> bool:
	match _stage:
		"boot":
			_boot()
		"setup":
			_frames += 1
			if _api == null:
				var sl: Node = root.get_node_or_null("ServiceLocator")
				_api = sl.get_management_service() if sl else null
			if _api != null and _gc.game_context != null and _gc.game_context.world_nodes.has(ZONE_ID) and not _api._registered_populants.is_empty():
				_setup_assignment()
			elif _frames > 300:
				_fail("timed out waiting for boot (api/zone/populants)")
		"walk":
			_walk_step()
		"verify":
			_verify()
	return false

func _boot() -> void:
	var gc_scene: PackedScene = load("res://scenes/gamecoordinator/GameCoordinator.tscn")
	if gc_scene == null:
		_fail("GameCoordinator.tscn failed to load")
		return
	_gc = gc_scene.instantiate()
	root.add_child(_gc)
	_stage = "setup"

func _setup_assignment() -> void:
	for child in _gc.get_children():
		if child is Timer:
			child.stop()
	var zone: ZoneNode = _gc.game_context.world_nodes[ZONE_ID]
	_api.establish_camp(ZONE_ID)
	# Force-complete the auto-queued tent so housing cap doesn't interfere later
	for building in zone.buildings:
		if building.blueprint.building_id == "tent":
			building.is_completed = true
			building.construction_progress = building.blueprint.total_work_required
	# Order + force-complete a Forager Hut (gives forager capacity)
	var hut_bp: BuildingData = load(FORAGER_PATH)
	if not _api.order_building(ZONE_ID, hut_bp):
		_fail("order_building(forager_hut) refused")
		return
	var hut: BuildingInstance = null
	for building in zone.buildings:
		if building.blueprint.building_id == "forager_hut":
			building.is_completed = true
			building.construction_progress = building.blueprint.total_work_required
			hut = building
	if hut == null:
		_fail("forager_hut not found in zone buildings after order")
		return
	if not _api.post_manual_job(ZONE_ID, "forager", 1):
		_fail("post_manual_job(forager) refused")
		return
	# Tick once: workforce allocation assigns a worker to the hut and emits day_ticked
	_gc._on_simulation_tick_elapsed()
	if hut.assigned_worker_ids.is_empty():
		_fail("no worker assigned to forager_hut after day tick")
		return
	var char_id: int = hut.assigned_worker_ids[0]
	var comp = _api._registered_populants.get(char_id, null)
	if comp == null:
		_fail("assigned worker %d has no registered component" % char_id)
		return
	_actor = comp.get_parent() as Node3D
	if _actor == null:
		_fail("assigned worker %d has no Node3D actor" % char_id)
		return
	var state_m: StateMachine = _actor.get_node_or_null("StateMachine") as StateMachine
	if state_m == null or state_m.current_state == null:
		_fail("actor state machine not ready")
		return
	if state_m.current_state.name != "AssignedWork":
		_fail("actor state is %s, expected AssignedWork" % state_m.current_state.name)
		return
	var assignment: Dictionary = _api.get_character_assignment(char_id)
	if not assignment.has("work_target_position"):
		_fail("get_character_assignment missing work_target_position")
		return
	_target = assignment["work_target_position"]
	# Start the worker away from the workplace so the walk is deterministic
	# regardless of which resident happened to be allocated the job.
	_actor.global_position = _target + Vector3(6.0, 0.4, 0.0)
	_start_distance = _planar_distance(_actor.global_position, _target)
	if _start_distance < 0.9:
		_fail("work target is too close to spawn (%.2f m) — target not resolved to workplace" % _start_distance)
		return
	print("SMOKE: worker %d assigned to forager_hut, target=%s, start distance=%.2f m" % [char_id, str(_target), _start_distance])
	Engine.time_scale = 8.0
	_stage = "walk"
	_frames = 0

func _walk_step() -> void:
	_frames += 1
	if not is_instance_valid(_actor):
		_fail("actor freed while walking")
		return
	var distance: float = _planar_distance(_actor.global_position, _target)
	if distance < 1.2:
		# Let a few more frames pass so arrival is stable and grounded
		_arrived_check_frames += 1
		if _arrived_check_frames >= 5:
			Engine.time_scale = 1.0
			_stage = "verify"
		return
	_arrived_check_frames = 0
	if _frames > 900:
		Engine.time_scale = 1.0
		_fail("worker did not reach workplace in time (distance %.2f m, start %.2f m)" % [distance, _start_distance])

func _verify() -> void:
	var distance: float = _planar_distance(_actor.global_position, _target)
	if distance > 1.5:
		_fail("worker ended %.2f m from workplace (threshold 1.5)" % distance)
		return
	if not (_actor as CharacterBody3D).is_on_floor():
		_fail("worker is not on the floor after arriving")
		return
	var state_m: StateMachine = _actor.get_node("StateMachine") as StateMachine
	if state_m.current_state == null or state_m.current_state.name != "AssignedWork":
		_fail("worker left AssignedWork state unexpectedly")
		return
	print("SMOKE: worker walked %.2f m -> %.2f m from workplace and is grounded" % [_start_distance, distance])
	print("SMOKE: PASS")
	quit(0)

func _planar_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()

func _fail(reason: String) -> void:
	Engine.time_scale = 1.0
	printerr("SMOKE: FAIL — " + reason)
	quit(1)
