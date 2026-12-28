class_name ZoneGenerator
extends RefCounted

## Procedural zone layout. Pure data, no scene nodes and no autoloads: given an
## area (X = width, Z = height; Y is resolved later from the terrain service)
## and a zone count, it returns one manifest Dictionary per zone:
##   {"id": int, "name": String, "pos": Vector3, "biome": String,
##    "fertilities": Dictionary, "populants": Array}
## Deterministic for a given seed.

## Zones must stay at least this far apart so their discs never overlap
## (default = 2 * ZoneAnchor3D.ZONE_RADIUS; callers may override).
const MIN_SPACING: float = 48.0
## A zone centre must sit at least this far from the area border so the whole
## zone disc stays inside the game area (default = ZoneAnchor3D.ZONE_RADIUS).
const EDGE_MARGIN: float = 24.0
const MAX_ATTEMPTS_PER_ZONE: int = 2000
const DEFAULT_SEED: int = 1337

const BIOME_IDS: Array = ["forest", "meadow", "fen"]

## Per-biome fertility ranges [min, max] per resource; rolled per zone so no
## two zones play identically.
const FERTILITY_RANGES: Dictionary = {
	"forest": {"Timber": [0.6, 0.9], "Cereals": [0.2, 0.4], "Berries": [0.3, 0.5], "Iron Ore": [0.25, 0.4], "Mushrooms": [0.3, 0.5]},
	"meadow": {"Timber": [0.4, 0.6], "Cereals": [0.4, 0.7], "Berries": [0.3, 0.6], "Iron Ore": [0.1, 0.25], "Mushrooms": [0.2, 0.4]},
	"fen": {"Timber": [0.3, 0.5], "Cereals": [0.2, 0.4], "Berries": [0.4, 0.6], "Iron Ore": [0.05, 0.2], "Mushrooms": [0.5, 0.7]},
}

const NAME_ROOTS: Array = [
	"Ironwood", "Millstone", "Ashfen", "Hadsten", "Tranbjerg", "Oakmere",
	"Blackmoor", "Thornby", "Elmstead", "Greyford", "Ravensholt", "Windmere",
]
const NAME_SUFFIXES: Array = [
	"Hollow", "Ridge", "Crossing", "Ford", "Reach", "Vale", "Barrow", "Stead",
]

## Residents scattered in every generated zone (WorldInitializer replaces zone
## 1's list with the starter camp package). Keeps the world populated so other
## zones are inhabited from boot.
const DEFAULT_POPULANTS: Array = [
	{"offset": Vector3(-1.0, 0.0, -1.5), "qualification": "forager"},
	{"offset": Vector3(2.5, 0.0, -0.5), "qualification": "unskilled"},
]

## Generates `zone_count` zone manifests inside a rectangle of
## `area_width` (X) x `area_height` (Z) anchored at the origin.
## Returns an empty array and pushes an error when the request cannot be
## satisfied: non-positive count, area smaller than the edge margins, or more
## zones than a min-spacing grid can hold.
func generate(
		area_width: float,
		area_height: float,
		zone_count: int,
		generation_seed: int = DEFAULT_SEED,
		min_spacing: float = MIN_SPACING,
		edge_margin: float = EDGE_MARGIN
	) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if zone_count <= 0:
		return result
	if area_width <= edge_margin * 2.0 or area_height <= edge_margin * 2.0:
		push_error("ZoneGenerator: area %.1fx%.1f too small for edge margin %.1f" % [
			area_width, area_height, edge_margin])
		return result
	var usable_w: float = area_width - edge_margin * 2.0
	var usable_h: float = area_height - edge_margin * 2.0
	var cols: int = int(floor(usable_w / min_spacing)) + 1
	var rows: int = int(floor(usable_h / min_spacing)) + 1
	if zone_count > cols * rows:
		push_error("ZoneGenerator: cannot place %d zones in %.0fx%.0f area (spacing %.1f, capacity %d)" % [
			zone_count, area_width, area_height, min_spacing, cols * rows])
		return result

	var rng := RandomNumberGenerator.new()
	rng.seed = generation_seed
	var points: Array[Vector2] = _place_points(
		area_width, area_height, zone_count, rng, min_spacing, edge_margin)
	if points.size() != zone_count:
		push_error("ZoneGenerator: placed %d of %d zones" % [points.size(), zone_count])
		return result

	var used_names: Dictionary = {}
	for index in points.size():
		var point: Vector2 = points[index]
		var zone_id: int = index + 1
		var biome_id: String = String(BIOME_IDS[rng.randi_range(0, BIOME_IDS.size() - 1)])
		result.append({
			"id": zone_id,
			"name": _unique_name(rng, used_names, zone_id),
			"pos": Vector3(point.x, 0.0, point.y),
			"biome": biome_id,
			"fertilities": _roll_fertilities(rng, biome_id),
			"populants": DEFAULT_POPULANTS.duplicate(true),
		})
	return result

## Dart throwing: sample random points in the inset rectangle, accept one when
## it is at least `min_spacing` from every accepted point. Falls back to a
## deterministic grid when the area is too tight for random placement.
func _place_points(
		area_width: float,
		area_height: float,
		zone_count: int,
		rng: RandomNumberGenerator,
		min_spacing: float,
		edge_margin: float
	) -> Array[Vector2]:
	var points: Array[Vector2] = []
	var min_sq: float = min_spacing * min_spacing
	for _i in zone_count:
		var placed: bool = false
		for _attempt in MAX_ATTEMPTS_PER_ZONE:
			var candidate := Vector2(
				rng.randf_range(edge_margin, area_width - edge_margin),
				rng.randf_range(edge_margin, area_height - edge_margin))
			var ok: bool = true
			for other in points:
				if candidate.distance_squared_to(other) < min_sq:
					ok = false
					break
			if ok:
				points.append(candidate)
				placed = true
				break
		if not placed:
			return _grid_points(area_width, area_height, zone_count, rng, min_spacing, edge_margin)
	return points

## Deterministic fallback: a grid whose axis steps are >= min_spacing, shuffled
## with the seeded RNG so the subset is not biased to one corner. Requires
## zone_count <= cols * rows (checked in generate()).
func _grid_points(
		area_width: float,
		area_height: float,
		zone_count: int,
		rng: RandomNumberGenerator,
		min_spacing: float,
		edge_margin: float
	) -> Array[Vector2]:
	var usable_w: float = area_width - edge_margin * 2.0
	var usable_h: float = area_height - edge_margin * 2.0
	var cols: int = int(floor(usable_w / min_spacing)) + 1
	var rows: int = int(floor(usable_h / min_spacing)) + 1
	var step_x: float = usable_w / float(cols - 1) if cols > 1 else 0.0
	var step_z: float = usable_h / float(rows - 1) if rows > 1 else 0.0
	var grid: Array[Vector2] = []
	for row in rows:
		for col in cols:
			var x: float = edge_margin + (col * step_x if cols > 1 else usable_w * 0.5)
			var z: float = edge_margin + (row * step_z if rows > 1 else usable_h * 0.5)
			grid.append(Vector2(x, z))
	for i in range(grid.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Vector2 = grid[i]
		grid[i] = grid[j]
		grid[j] = tmp
	var picked: Array[Vector2] = []
	for i in zone_count:
		picked.append(grid[i])
	return picked

func _unique_name(rng: RandomNumberGenerator, used_names: Dictionary, zone_id: int) -> String:
	for _attempt in 12:
		var root: String = String(NAME_ROOTS[rng.randi_range(0, NAME_ROOTS.size() - 1)])
		var suffix: String = String(NAME_SUFFIXES[rng.randi_range(0, NAME_SUFFIXES.size() - 1)])
		var candidate: String = "%s %s" % [root, suffix]
		if not used_names.has(candidate):
			used_names[candidate] = true
			return candidate
	var fallback: String = "Zone %d" % zone_id
	used_names[fallback] = true
	return fallback

func _roll_fertilities(rng: RandomNumberGenerator, biome_id: String) -> Dictionary:
	var fertilities: Dictionary = {}
	var ranges: Dictionary = FERTILITY_RANGES.get(biome_id, FERTILITY_RANGES["meadow"])
	for resource_name in ranges:
		var bounds: Array = ranges[resource_name]
		fertilities[resource_name] = snappedf(
			rng.randf_range(float(bounds[0]), float(bounds[1])), 0.05)
	return fertilities
