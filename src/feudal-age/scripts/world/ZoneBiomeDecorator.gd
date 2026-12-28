class_name ZoneBiomeDecorator
extends Node3D

## Deterministically scatters biome props (trees, rocks, ground cover) in the
## ring between the building ring and the zone boundary. Seed is the zone id,
## so the same zone always gets the same layout.

## Props stay clear of the building ring (BUILDING_RING_RADIUS + building
## footprint) and inside the zone boundary.
const MIN_CLEAR_RADIUS: float = ZoneAnchor3D.BUILDING_RING_RADIUS + 3.0
const MAX_RADIUS_INSET: float = 1.0

const ATLAS_MATERIAL := "res://assets/models/environment/EnvironmentMaterial.tres"
const FOLIAGE_TREE_BIRCH := "res://assets/models/environment/FoliageTreeBirch.tres"
const FOLIAGE_BRANCHES_BIRCH := "res://assets/models/environment/FoliageBranchesBirch.tres"
const FOLIAGE_TREE_MEADOW := "res://assets/models/environment/FoliageTreeMeadow.tres"
const FOLIAGE_BRANCHES_MEADOW := "res://assets/models/environment/FoliageBranchesMeadow.tres"

## Material set per asset scene: "default" for trunk/body meshes, "branches"
## for Meshes whose node name contains "Branches" (Nature-pack alpha cards).
const MATERIAL_SETS: Dictionary = {
	BiomeLibrary.TREE_PINE_A: {"default": ATLAS_MATERIAL},
	BiomeLibrary.TREE_PINE_B: {"default": ATLAS_MATERIAL},
	BiomeLibrary.ROCK: {"default": ATLAS_MATERIAL},
	BiomeLibrary.GRASS_PATCH_A: {"default": ATLAS_MATERIAL},
	BiomeLibrary.GRASS_PATCH_B: {"default": ATLAS_MATERIAL},
	BiomeLibrary.GRASS: {"default": ATLAS_MATERIAL},
	BiomeLibrary.TREE_BIRCH: {"default": FOLIAGE_TREE_BIRCH, "branches": FOLIAGE_BRANCHES_BIRCH},
	BiomeLibrary.TREE_MEADOW: {"default": FOLIAGE_TREE_MEADOW, "branches": FOLIAGE_BRANCHES_MEADOW},
}

var _material_cache: Dictionary = {}

## Clears previous props and scatters a fresh set for the given biome id.
func decorate(zone_id: int, biome_id: String) -> void:
	for child in get_children():
		child.queue_free()
	var biome: Dictionary = BiomeLibrary.get_biome(biome_id)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("zone_biome_%d" % zone_id)
	_scatter(biome["trees"], rng)
	_scatter(biome["rocks"], rng)
	_scatter(biome["cover"], rng)

func _scatter(entries: Array, rng: RandomNumberGenerator) -> void:
	var outer: float = ZoneAnchor3D.ZONE_RADIUS - MAX_RADIUS_INSET
	for entry in entries:
		var scene_path: String = entry["path"]
		if not ResourceLoader.exists(scene_path):
			push_warning("ZoneBiomeDecorator: missing asset " + scene_path)
			continue
		var scene: PackedScene = load(scene_path) as PackedScene
		if scene == null:
			push_warning("ZoneBiomeDecorator: failed to load " + scene_path)
			continue
		var material_set: Dictionary = MATERIAL_SETS.get(scene_path, {"default": ATLAS_MATERIAL})
		for i in int(entry["count"]):
			var instance: Node3D = scene.instantiate() as Node3D
			if instance == null:
				continue
			add_child(instance)
			var angle: float = rng.randf_range(0.0, TAU)
			# sqrt keeps placements uniform by area instead of clustering at the centre.
			var radius: float = sqrt(rng.randf_range(MIN_CLEAR_RADIUS * MIN_CLEAR_RADIUS, outer * outer))
			var world: Vector3 = global_position + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
			var terrain_service = ServiceLocator.get_terrain_service()
			if terrain_service != null:
				var height: float = terrain_service.get_height(world)
				if not is_nan(height):
					world.y = height
			var prop_scale: float = rng.randf_range(float(entry["scale_min"]), float(entry["scale_max"]))
			world.y += float(entry["y_offset"]) * prop_scale
			instance.position = world - global_position
			instance.rotation.y = rng.randf_range(0.0, TAU)
			instance.scale = Vector3.ONE * prop_scale
			_prepare_vegetation(instance, material_set)

## Hides every LOD mesh except _LOD0 and applies the asset's material set.
func _prepare_vegetation(root: Node, material_set: Dictionary) -> void:
	if root is MeshInstance3D:
		var mesh_instance := root as MeshInstance3D
		var node_name: String = String(mesh_instance.name)
		if node_name.contains("_LOD") and not node_name.ends_with("_LOD0"):
			mesh_instance.visible = false
		else:
			var key: String = "branches" if node_name.to_lower().contains("branches") else "default"
			var material: Material = _material(material_set.get(key, material_set["default"]))
			if material != null and mesh_instance.mesh != null:
				for surface in mesh_instance.mesh.get_surface_count():
					mesh_instance.set_surface_override_material(surface, material)
	for child in root.get_children():
		_prepare_vegetation(child, material_set)

func _material(path: String) -> Material:
	if not _material_cache.has(path):
		_material_cache[path] = load(path) as Material
	return _material_cache[path]
