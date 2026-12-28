class_name BiomeLibrary
extends RefCounted

## Data table of zone biomes. Each biome holds scatter entries; every entry is
## {"path": scene, "count": int, "scale_min": float, "scale_max": float,
##  "y_offset": float} where y_offset is the native-metre lift applied before
## scaling so the trunk base rests on the terrain.

const MEADOW := "meadow"
const FOREST := "forest"
const FEN := "fen"

# Asset scenes committed under res://assets/models/environment/.
const TREE_PINE_A := "res://assets/models/environment/SM_Env_Tree_Pine_01.fbx"
const TREE_PINE_B := "res://assets/models/environment/SM_Env_Tree_Pine_02.fbx"
const TREE_BIRCH := "res://assets/models/environment/SM_Env_Tree_Birch_01.fbx"
const TREE_MEADOW := "res://assets/models/environment/SM_Env_Tree_Meadow_01.fbx"
const ROCK := "res://assets/models/environment/SM_Env_Rock_01.fbx"
const GRASS_PATCH_A := "res://assets/models/environment/SM_Env_GrassPatch_01.fbx"
const GRASS_PATCH_B := "res://assets/models/environment/SM_Env_GrassPatch_02.fbx"
const GRASS := "res://assets/models/environment/SM_Env_Grass_01.fbx"

# The Nature trees import ~3x taller than the Vikings pines (meadow tree ~15 m
# tall, 17 m wide), so they get their own small scale ranges; their mesh origin
# sits above the trunk base (AABB bottom -1.0 m / -2.1 m), hence y_offset.
const BIOMES: Dictionary = {
	FOREST: {
		"trees": [
			{"path": TREE_PINE_A, "count": 18, "scale_min": 0.85, "scale_max": 1.25, "y_offset": 0.0},
			{"path": TREE_PINE_B, "count": 12, "scale_min": 0.85, "scale_max": 1.25, "y_offset": 0.0},
		],
		"rocks": [
			{"path": ROCK, "count": 4, "scale_min": 0.6, "scale_max": 1.1, "y_offset": 0.0},
		],
		"cover": [
			{"path": GRASS_PATCH_A, "count": 15, "scale_min": 0.6, "scale_max": 1.0, "y_offset": 0.0},
		],
	},
	MEADOW: {
		"trees": [
			{"path": TREE_MEADOW, "count": 8, "scale_min": 0.25, "scale_max": 0.35, "y_offset": 2.0},
			{"path": TREE_BIRCH, "count": 10, "scale_min": 0.45, "scale_max": 0.65, "y_offset": 1.0},
		],
		"rocks": [
			{"path": ROCK, "count": 6, "scale_min": 0.6, "scale_max": 1.1, "y_offset": 0.0},
		],
		"cover": [
			{"path": GRASS_PATCH_A, "count": 12, "scale_min": 0.6, "scale_max": 1.0, "y_offset": 0.0},
			{"path": GRASS_PATCH_B, "count": 12, "scale_min": 0.6, "scale_max": 1.0, "y_offset": 0.0},
			{"path": GRASS, "count": 11, "scale_min": 0.6, "scale_max": 1.0, "y_offset": 0.0},
		],
	},
	FEN: {
		"trees": [
			{"path": TREE_BIRCH, "count": 14, "scale_min": 0.45, "scale_max": 0.65, "y_offset": 1.0},
		],
		"rocks": [
			{"path": ROCK, "count": 12, "scale_min": 0.6, "scale_max": 1.0, "y_offset": 0.0},
		],
		"cover": [
			{"path": GRASS_PATCH_B, "count": 13, "scale_min": 0.6, "scale_max": 1.0, "y_offset": 0.0},
			{"path": GRASS, "count": 12, "scale_min": 0.6, "scale_max": 1.0, "y_offset": 0.0},
		],
	},
}

## Unknown ids fall back to MEADOW so a typo degrades gracefully.
static func get_biome(biome_id: String) -> Dictionary:
	return BIOMES.get(biome_id, BIOMES[MEADOW])
