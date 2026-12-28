extends Node
## Builds the world's zones at boot from a procedural layout (ZoneGenerator)
## instead of a hand-written placement list.

## Procedural layout parameters. The generator places `zone_count` zone centres
## inside an `area_width` (X) x `area_height` (Z) rectangle anchored at the
## origin. Y is a placeholder: ZoneCoordinator snaps each anchor to terrain.
@export var area_width: float = 320.0
@export var area_height: float = 240.0
@export var zone_count: int = 5
## Fixed for reproducible worlds and smoke tests; change it for a new map.
@export var generation_seed: int = 1337

## Starter camp package overlaid on zone 1 so a fresh game is always playable.
## smoke_slice / smoke_loop_closure / smoke_building_capacity / smoke_npc_assigned_work
## rely on exactly these values for zone 1.
const START_ZONE_ID: int = 1
const START_ZONE_BIOME: String = "forest"
const START_ZONE_FERTILITIES: Dictionary = {"Timber": 0.8, "Cereals": 0.3, "Berries": 0.5, "Iron Ore": 0.35, "Mushrooms": 0.4}
const START_ZONE_STOCKPILE: Dictionary = {"Timber": 30, "Berries": 10, "Mushrooms": 10}
const START_ZONE_POPULANTS: Array = [
	{"offset": Vector3(1.5, 0.0, 1.5), "qualification": "woodcutter"},
	{"offset": Vector3(-2.0, 0.0, 1.0), "qualification": "unskilled"},
]

@onready var zone_coordinator: ZoneCoordinator = $"../ZoneCoordinator"
@onready var npc_coordinator: NPCCoordinator = $"../NPCCoordinator"

func _ready() -> void:
	var zones_to_spawn: Array[Dictionary] = ZoneGenerator.new().generate(
		area_width, area_height, zone_count, generation_seed,
		ZoneAnchor3D.ZONE_RADIUS * 2.0, ZoneAnchor3D.ZONE_RADIUS)
	if zones_to_spawn.is_empty():
		push_error("WorldInitializer: procedural zone generation returned no zones — check area_width/area_height/zone_count.")
		return

	for data in zones_to_spawn:
		# 1. Create the domain Resource for the zone
		var zone_node := ZoneNode.new()
		zone_node.node_id = int(data["id"])
		zone_node.node_name = String(data["name"])
		zone_node.biome_id = String(data["biome"])
		zone_node.fertilities = (data["fertilities"] as Dictionary).duplicate()
		zone_node.current_tier = ZoneNode.SettlementTier.WILDERNESS

		var populants: Array = (data["populants"] as Array).duplicate()
		if zone_node.node_id == START_ZONE_ID:
			zone_node.biome_id = START_ZONE_BIOME
			zone_node.fertilities = START_ZONE_FERTILITIES.duplicate()
			zone_node.stockpile = START_ZONE_STOCKPILE.duplicate()
			populants = START_ZONE_POPULANTS

		# 2. Spawn the visual anchor via ZoneCoordinator
		var anchor: ZoneAnchor3D = zone_coordinator.create_zone_anchor(zone_node.node_id, data["pos"])
		anchor.initialize(zone_node)

		# 3. Spawn NPCs via NPCCoordinator and link to the Management Module
		for pop_data in populants:
			# Anchor is snapped to terrain height; the generator's y is only a placeholder.
			var spawn_pos: Vector3 = anchor.global_position + pop_data["offset"]
			var spawn_transform := Transform3D(Basis.IDENTITY, spawn_pos)

			# Coordinator instantiates the physical Godot NPC scene and syncs IDs
			var npc: NPC = npc_coordinator.create_npc(spawn_transform)

			if npc:
				var pop_comp: ManagementPopulantComponent = npc.management_comp
				if pop_comp:
					pop_comp.qualification_profile = pop_data.get("qualification", "unskilled")

					# Sync domain assignment using the unified Coordinator ID
					var mgmt_api = ServiceLocator.get_management_service()
					if mgmt_api:
						mgmt_api.recruit_populant_to_faction(npc.id, "player")
						mgmt_api.assign_populant_to_node(npc.id, zone_node.node_id)
