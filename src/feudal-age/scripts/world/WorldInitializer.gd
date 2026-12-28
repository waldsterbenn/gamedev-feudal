# NOTE: This is a temporary measure and acts as a stand-in for a proper procedural world generator.
extends Node

@onready var zone_coordinator: ZoneCoordinator = $"../ZoneCoordinator"
@onready var npc_coordinator: NPCCoordinator = $"../NPCCoordinator"

func _ready() -> void:
	# Spawning data hardcoded as a temporary measure
	var zones_to_spawn = [
		{
			"id": 1,
			"name": "Ironwood Hollow",
			"biome": BiomeLibrary.FOREST,
			"pos": Vector3(10.0, 78.0, 10.0),
			"fertilities": {"Timber": 0.8, "Cereals": 0.3, "Berries": 0.5, "Iron Ore": 0.35, "Mushrooms": 0.4},
			"initial_stockpile": {"Timber": 30, "Berries": 10, "Mushrooms": 10},
			"initial_populants": [
				{"offset": Vector3(1.5, 0.0, 1.5), "qualification": "woodcutter"},
				{"offset": Vector3(-2.0, 0.0, 1.0), "qualification": "unskilled"}
			]
		},
		{
			"id": 2,
			"name": "Millstone Ridge",
			"biome": BiomeLibrary.MEADOW,
			"pos": Vector3(70.0, 78.0, 20.0),
			"fertilities": {"Timber": 0.6, "Cereals": 0.6, "Berries": 0.3, "Iron Ore": 0.2, "Mushrooms": 0.2},
			"initial_populants": [
				{"offset": Vector3(0.0, 0.0, 2.0), "qualification": "forager"}
			]
		},
		{
			"id": 3,
			"name": "Ashfen Crossing",
			"biome": BiomeLibrary.FEN,
			"pos": Vector3(0.0, 78.0, 60.0),
			"fertilities": {"Timber": 0.5, "Cereals": 0.4, "Berries": 0.6, "Iron Ore": 0.15, "Mushrooms": 0.6},
			"initial_populants": [
				{"offset": Vector3(-1.0, 0.0, -1.5), "qualification": "forager"},
				{"offset": Vector3(2.5, 0.0, -0.5), "qualification": "unskilled"}
			]
		},
		{
			"id": 4,
			"name": "Hadsten",
			"biome": BiomeLibrary.MEADOW,
			"pos": Vector3(65.0, 78.0, 85.0),
			"fertilities": {"Timber": 0.5, "Cereals": 0.4, "Berries": 0.6, "Iron Ore": 0.2, "Mushrooms": 0.6},
			"initial_populants": [
				{"offset": Vector3(-1.0, 0.0, -1.5), "qualification": "forager"},
				{"offset": Vector3(2.5, 0.0, -0.5), "qualification": "unskilled"}
			]
		},
		{
			"id": 5,
			"name": "Tranbjerg",
			"biome": BiomeLibrary.FOREST,
			"pos": Vector3(120.0, 78.0, 45.0),
			"fertilities": {"Timber": 0.5, "Cereals": 0.4, "Berries": 0.6, "Iron Ore": 0.3, "Mushrooms": 0.6},
			"initial_populants": [
				{"offset": Vector3(-1.0, 0.0, -1.5), "qualification": "forager"},
				{"offset": Vector3(2.5, 0.0, -0.5), "qualification": "unskilled"}
			]
		}
	]

	for data in zones_to_spawn:
		# 1. Create domain Resource for the zone
		var zone_node = ZoneNode.new()
		zone_node.node_id = data["id"]
		zone_node.node_name = data["name"]
		zone_node.biome_id = data.get("biome", BiomeLibrary.MEADOW)
		zone_node.fertilities = data["fertilities"]
		zone_node.current_tier = ZoneNode.SettlementTier.WILDERNESS
		if data.has("initial_stockpile"):
			zone_node.stockpile = data["initial_stockpile"].duplicate()

		# 2. Spawn visual anchor via ZoneCoordinator
		var zone_pos: Vector3 = data["pos"]
		var anchor = zone_coordinator.create_zone_anchor(data["id"], zone_pos)
		anchor.initialize(zone_node)

		# 3. Spawn NPCs via NPCCoordinator and link to Management Module
		if data.has("initial_populants"):
			for pop_data in data["initial_populants"]:
				# Anchor is snapped to terrain height; data "pos" y is only a placeholder.
				var spawn_pos: Vector3 = anchor.global_position + pop_data["offset"]
				var spawn_transform := Transform3D(Basis.IDENTITY, spawn_pos)
				
				# Coordinator instantiates physical Godot NPC scene and syncs IDs
				var npc: NPC = npc_coordinator.create_npc(spawn_transform)
				
				if npc:
					var pop_comp = npc.management_comp
					if pop_comp:
						pop_comp.qualification_profile = pop_data.get("qualification", "unskilled")
						
						# Sync domain assignment using the unified Coordinator ID
						var mgmt_api = ServiceLocator.get_management_service()
						if mgmt_api:
							mgmt_api.recruit_populant_to_faction(npc.id, "player")
							mgmt_api.assign_populant_to_node(npc.id, data["id"])
