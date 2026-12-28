# Procedural Zone Generation

## Goal

Replace the hardcoded 5-zone placement list in `WorldInitializer.gd` with a deterministic procedural generator that takes a game area width, game area height and zone count, and produces the zone manifests (position, biome, fertility, name) that boot builds the world from.

## Current context / assumptions

Repo root: `/home/lss/Projects/gamedev-feudal`. Godot project root: `src/feudal-age/` (Godot 4.7.2, binary `godot`).

What exists today (read these before starting):

- `src/feudal-age/scripts/world/WorldInitializer.gd` — `_ready()` iterates a hardcoded `zones_to_spawn` array of 5 dictionaries (`id`, `name`, `biome`, `pos`, `fertilities`, optional `initial_stockpile`, `initial_populants`). For each it builds a `ZoneNode`, calls `zone_coordinator.create_zone_anchor(id, pos)`, `anchor.initialize(zone_node)`, then spawns NPCs via `NPCCoordinator`.
- `src/feudal-age/scripts/world/ZoneCoordinator.gd` — `create_zone_anchor(id, global_pos)` instantiates `ZoneAnchor3D.tscn`, snaps `global_pos.y` to terrain height via `ServiceLocator.get_terrain_service().get_height()`, adds it to `ZoneContainer`, tracks it by id. It has no knowledge of layout.
- `src/feudal-age/scripts/world/ZoneAnchor3D.gd` — spatial zone anchor, `Area3D`. Constants: `ZONE_RADIUS = 24.0`, `BUILDING_RING_RADIUS = 14.0`, `BUILDING_SLOTS = 8`. Zones therefore need centres **≥ `2 * ZONE_RADIUS` = 48 m apart** and (so the zone disc stays inside the game area) **≥ `ZONE_RADIUS` = 24 m from the area border**. `ZoneNode` (the domain resource, `scripts/management/resources/ZoneNode.gd`) has no position field; position lives only on the anchor.
- `src/feudal-age/scripts/world/ZoneBiomeDecorator.gd` + `BiomeLibrary.gd` — each zone's biome id (`BiomeLibrary.FOREST = "forest"`, `MEADOW = "meadow"`, `FEN = "fen"`) selects a prop scatter table: forest 49 props, meadow 59 props, fen 51 props. `ZoneAnchor3D.initialize()` creates a child `Biome` decorator from `ZoneNode.biome_id` and `ZoneNode.node_id` (seed). Prop count depends **only** on `biome_id`.
- `src/feudal-age/scenes/world/World.tscn` — `World` root with children including `ZoneCoordinator`, `ZoneContainer`, `NPCCoordinator`, `NPCContainer`, `WorldInitializer` (no exported values written in the scene → script defaults apply), `KeyboardZoneSelector`. The scene is instanced as `WorldSimulation` under `GameCoordinator.tscn`.
- `src/feudal-age/scripts/world/keyboard_zone_selector.gd` — number keys 1–9 pick the Nth anchor in `ZoneContainer`; up to 9 zones are keyboard-selectable today.
- `src/feudal-age/scripts/terrainmanager/HeightMapGenerator.gd` — terrain is 2048×2048 m centred on the origin (`x,z ∈ [-1024, 1024]`), so areas like 160×120 anchored at the origin `(0..width, 0..height)` are fully covered. Terrain Y is 0..150.
- Headless smoke tests live in `src/feudal-age/tests/*.gd`: `extends SceneTree`, load `res://scenes/gamecoordinator/GameCoordinator.tscn` in `_process()` (NOT `_init()`), print `SMOKE: PASS` + `quit(0)` or `printerr("SMOKE: FAIL — ...")` + `quit(1)`.
- **Smoke-test contract that must keep passing unchanged**: `smoke_slice.gd`, `smoke_loop_closure.gd`, `smoke_npc_assigned_work.gd`, `smoke_building_capacity.gd` all boot the game and drive **zone id 1** as the player's starting camp. They assume zone 1 has: a woodcutter + an unskilled resident (2 residents), initial stockpile `{Timber: 30, Berries: 10, Mushrooms: 10}` (smoke_building_capacity asserts Berries 28 / Mushrooms 30 after one tick with founding provisions), and `fertilities` that yield Timber/Berries/Mushrooms > 0. `smoke_slice.gd` names zone 1 "Ironwood Hollow" only inside an error string, so the name is cosmetic. Do **not** edit these four tests.
- `tests/smoke_zone_biomes.gd` asserts 5 anchors, radius/ring constants, spacing ≥ 2×radius, and an exact per-id prop count `{1: 49, 2: 59, 3: 51, 4: 59, 5: 49}`. With procedural biomes the per-id map becomes wrong; Task 3 fixes it to key off each anchor's `zone_node.biome_id`.
- **In `--script` mode autoloads are not registered while the test compiles.** Scripts that reference `EventBus`/`ServiceLocator` at parse time (`ZoneAnchor3D`, `ZoneBiomeDecorator`, `ZoneCoordinator`, `WorldInitializer`) must be loaded at runtime by tests, or accessed via node properties. The new `ZoneGenerator.gd` must be a pure `RefCounted` with **no** references to `EventBus`, `ServiceLocator`, `ZoneAnchor3D` or other autoload-dependent classes — that is what makes it unit-testable. Do **not** reference `ZoneAnchor3D.ZONE_RADIUS` from `ZoneGenerator`; it carries its own `MIN_SPACING`/`EDGE_MARGIN` defaults and takes them as optional parameters (WorldInitializer passes the real radius-derived values).
- Validation gate for `.gd/.tscn/.tres`: `python skills/godot-gdscript/scripts/validate_godot.py <file>` (from repo root, one file per call, exit 0 = clean). It **errors** on `get_node("...")` string paths and on referencing `res://` paths that do not exist; it **warns** on untyped `var x =` and on `func` without `->` return type — write typed.
- Adding a new `class_name` requires one `godot --headless --path src/feudal-age --import` run before any `--script` test so the global class cache knows it.
- Git: never push to `master`; branch + PR. The working tree is currently on branch `feat/zone-biomes-vegetation` (6 commits ahead of `origin/master`, un-pushed, plus an untracked `.hermes/plans/2026-12-28_132039-zone-biomes.md`). This plan **stacks on that branch** because it relies on `BiomeLibrary.gd` / `ZoneBiomeDecorator.gd`. Do not commit plan files or `skills/` changes into feature commits.

Assumptions:

- "Game area height" = the Z extent (top-down map depth) and "width" = the X extent; Y always comes from the terrain service. The area rectangle is anchored at the origin: `x ∈ [0, area_width]`, `z ∈ [0, area_height]`.
- Defaults keep today's scale: `area_width = 160.0`, `area_height = 120.0`, `zone_count = 5`, fixed `generation_seed = 1337` (deterministic layout across runs and tests). 160×120 at 24 m margin / 48 m spacing packs a 3×2 grid = capacity 6, so 5 zones fit comfortably.
- Zone `id` stays 1..N (index + 1); id 1 is the player's starting zone and gets a fixed starter package (forest biome, fixed fertility, stockpile, 2 residents). Other zones get rolled biome + fertility from per-biome ranges.
- Zone names are procedurally combined from word lists and de-duplicated; no test depends on them.
- Placement algorithm: seeded dart throwing (minimum-distance rejection sampling) with a deterministic grid fallback for tight-but-feasible requests; requests that cannot fit at all return `[]` + `push_error` and boot logs an error and creates no zones (no crash).

## Architecture / proposed approach

Add `scripts/world/ZoneGenerator.gd` (`class_name ZoneGenerator extends RefCounted`): a pure function `generate(area_width, area_height, zone_count, generation_seed, min_spacing, edge_margin) -> Array[Dictionary]` that returns one manifest per zone (`id`, `name`, `pos: Vector3` with y = 0, `biome`, `fertilities`). `WorldInitializer.gd` exposes four `@export` parameters (`area_width`, `area_height`, `zone_count`, `generation_seed`), calls the generator in `_ready()`, overlays the fixed starting-camp package on zone id 1, and then runs today's existing anchor + NPC spawn loop over the generated manifests. `ZoneCoordinator`, `ZoneAnchor3D`, `ZoneNode`, biome decoration, and the management layer are untouched.

## Step-by-step tasks

### Task 0 — Branch and baseline gate

```bash
cd /home/lss/Projects/gamedev-feudal
git status --short
git switch -c feat/procedural-zone-generation
godot --headless --path src/feudal-age --quit; echo "boot=$?"
godot --headless --path src/feudal-age --script res://tests/smoke_zone_biomes.gd; echo "biomes=$?"
godot --headless --path src/feudal-age --script res://tests/smoke_slice.gd; echo "slice=$?"
```

Expected: `boot=0`, `biomes=0` (output ends `SMOKE: PASS`), `slice=0` (`SMOKE: PASS`). Untracked files shown by `git status` (the earlier plan file, modified `skills/`) must stay out of all commits; never `git add -A` / `git add .` — always add explicit paths.

### Task 1 — Write the failing unit test for `ZoneGenerator`

Create `src/feudal-age/tests/smoke_zone_generator.gd`:

```gdscript
## smoke_zone_generator.gd — headless check for procedural zone layout.
## Run:  godot --path src/feudal-age --headless --script res://tests/smoke_zone_generator.gd
## Exit: 0 = PASS, 1 = FAIL
##
## ZoneGenerator.gd is a pure RefCounted (no autoloads) and is loaded at runtime
## so this test also compiles before the class cache is refreshed.
extends SceneTree

const GENERATOR_SCRIPT := "res://scripts/world/ZoneGenerator.gd"
const EDGE_MARGIN: float = 24.0
const MIN_SPACING: float = 48.0

func _process(_delta: float) -> bool:
	var gen_script: Script = load(GENERATOR_SCRIPT) as Script
	if gen_script == null:
		_fail("ZoneGenerator.gd failed to load")
		return true
	var generator: RefCounted = gen_script.new()
	_verify(generator)
	return true

func _verify(generator: RefCounted) -> void:
	# 1. Default-style request (matches WorldInitializer defaults): 160x120, 5 zones.
	var zones: Array = generator.generate(160.0, 120.0, 5, 1337)
	if zones.size() != 5:
		_fail("generate(160,120,5,1337) returned %d zones" % zones.size())
		return

	var names: Dictionary = {}
	for i in zones.size():
		var zone: Dictionary = zones[i]
		if int(zone["id"]) != i + 1:
			_fail("zone at index %d has id %s" % [i, str(zone["id"])])
			return
		var pos: Vector3 = zone["pos"]
		if pos.x < EDGE_MARGIN or pos.x > 160.0 - EDGE_MARGIN or pos.z < EDGE_MARGIN or pos.z > 120.0 - EDGE_MARGIN:
			_fail("zone %d pos %s outside inset area [24,136]x[24,96]" % [i + 1, str(pos)])
			return
		if absf(pos.y) > 0.001:
			_fail("zone %d pos.y should be placeholder 0.0, got %.2f" % [i + 1, pos.y])
			return
		var biome: String = String(zone["biome"])
		if not ["forest", "meadow", "fen"].has(biome):
			_fail("zone %d unknown biome %s" % [i + 1, biome])
			return
		var fert: Dictionary = zone["fertilities"]
		for resource_name in ["Timber", "Cereals", "Berries", "Mushrooms"]:
			if not fert.has(resource_name):
				_fail("zone %d missing fertility %s" % [i + 1, resource_name])
				return
			var value: float = float(fert[resource_name])
			if value < 0.0 or value > 1.0:
				_fail("zone %d fertility %s = %.2f out of [0,1]" % [i + 1, resource_name, value])
				return
		var zone_name: String = String(zone["name"])
		if zone_name.is_empty():
			_fail("zone %d has empty name" % (i + 1))
			return
		if names.has(zone_name):
			_fail("duplicate zone name %s" % zone_name)
			return
		names[zone_name] = true

	# 2. Pairwise spacing >= 48 m.
	for i in zones.size():
		for j in range(i + 1, zones.size()):
			var a: Vector3 = zones[i]["pos"]
			var b: Vector3 = zones[j]["pos"]
			var distance: float = Vector2(a.x - b.x, a.z - b.z).length()
			if distance < MIN_SPACING - 0.001:
				_fail("zones %d and %d are %.2f m apart; need >= %.1f" % [i + 1, j + 1, distance, MIN_SPACING])
				return

	# 3. Determinism: same seed -> identical layout, different seed -> different.
	var again: Array = generator.generate(160.0, 120.0, 5, 1337)
	for i in zones.size():
		if zones[i]["pos"] != again[i]["pos"]:
			_fail("same seed produced different position at zone %d" % (i + 1))
			return
		if zones[i]["biome"] != again[i]["biome"]:
			_fail("same seed produced different biome at zone %d" % (i + 1))
			return
		if zones[i]["name"] != again[i]["name"]:
			_fail("same seed produced different name at zone %d" % (i + 1))
			return
	var other: Array = generator.generate(160.0, 120.0, 5, 4242)
	var differs: bool = false
	for i in other.size():
		if other[i]["pos"] != zones[i]["pos"]:
			differs = true
			break
	if not differs:
		_fail("different seed produced the identical layout")
		return

	# 4. Parametrisation: bigger area, more zones, different seed.
	var many: Array = generator.generate(400.0, 300.0, 10, 7)
	if many.size() != 10:
		_fail("generate(400,300,10,7) returned %d zones" % many.size())
		return
	for i in many.size():
		var p: Vector3 = many[i]["pos"]
		if p.x < EDGE_MARGIN or p.x > 400.0 - EDGE_MARGIN or p.z < EDGE_MARGIN or p.z > 300.0 - EDGE_MARGIN:
			_fail("10-zone layout zone %d pos %s outside inset area" % [i + 1, str(p)])
			return
	for i in many.size():
		for j in range(i + 1, many.size()):
			var a2: Vector3 = many[i]["pos"]
			var b2: Vector3 = many[j]["pos"]
			if Vector2(a2.x - b2.x, a2.z - b2.z).length() < MIN_SPACING - 0.001:
				_fail("10-zone layout zones %d and %d too close" % [i + 1, j + 1])
				return

	# 5. Infeasible / empty requests return [] (and log an error) without crashing.
	var impossible: Array = generator.generate(80.0, 80.0, 20, 1)
	if not impossible.is_empty():
		_fail("impossible request returned %d zones" % impossible.size())
		return
	var zero: Array = generator.generate(160.0, 120.0, 0, 1)
	if not zero.is_empty():
		_fail("zone_count 0 returned %d zones" % zero.size())
		return

	print("SMOKE: zone generator ok — 5-zone layout, spacing, determinism, 10-zone parametrisation, infeasible guard")
	print("SMOKE: PASS")
	quit(0)

func _fail(reason: String) -> void:
	printerr("SMOKE: FAIL — " + reason)
	quit(1)
```

Run:

```bash
godot --headless --path src/feudal-age --script res://tests/smoke_zone_generator.gd; echo "exit=$?"
```

Expected: `exit=1` with `SMOKE: FAIL — ZoneGenerator.gd failed to load`.

### Task 2 — Implement `ZoneGenerator.gd`

Create `src/feudal-age/scripts/world/ZoneGenerator.gd`:

```gdscript
class_name ZoneGenerator
extends RefCounted

## Procedural zone layout. Pure data, no scene nodes and no autoloads: given an
## area (X = width, Z = height; Y is resolved later from the terrain service)
## and a zone count, it returns one manifest Dictionary per zone:
##   {"id": int, "name": String, "pos": Vector3, "biome": String,
##    "fertilities": Dictionary}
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
	"forest": {"Timber": [0.6, 0.9], "Cereals": [0.2, 0.4], "Berries": [0.3, 0.5], "Mushrooms": [0.3, 0.5]},
	"meadow": {"Timber": [0.4, 0.6], "Cereals": [0.4, 0.7], "Berries": [0.3, 0.6], "Mushrooms": [0.2, 0.4]},
	"fen": {"Timber": [0.3, 0.5], "Cereals": [0.2, 0.4], "Berries": [0.4, 0.6], "Mushrooms": [0.5, 0.7]},
}

const NAME_ROOTS: Array = [
	"Ironwood", "Millstone", "Ashfen", "Hadsten", "Tranbjerg", "Oakmere",
	"Blackmoor", "Thornby", "Elmstead", "Greyford", "Ravensholt", "Windmere",
]
const NAME_SUFFIXES: Array = [
	"Hollow", "Ridge", "Crossing", "Ford", "Reach", "Vale", "Barrow", "Stead",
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
```

Refresh the class cache and verify:

```bash
godot --headless --path src/feudal-age --import; echo "import=$?"
python skills/godot-gdscript/scripts/validate_godot.py src/feudal-age/scripts/world/ZoneGenerator.gd; echo "val=$?"
godot --headless --path src/feudal-age --script res://tests/smoke_zone_generator.gd; echo "exit=$?"
```

Expected: `import=0`; `val=0`; `exit=0` with the deliberate `ERROR: ZoneGenerator: cannot place 20 zones in 80x80 area (spacing 48.0, capacity 1)` line from the infeasible-guard check (that log line is expected), then `SMOKE: zone generator ok — ...` and `SMOKE: PASS`.

Commit:

```bash
git add src/feudal-age/scripts/world/ZoneGenerator.gd src/feudal-age/scripts/world/ZoneGenerator.gd.uid src/feudal-age/tests/smoke_zone_generator.gd src/feudal-age/tests/smoke_zone_generator.gd.uid
git commit -m "feat(zones): procedural zone generator (area width/height + zone count)"
```

(The `.uid` files are written by `--import`; commit them with their scripts.)

### Task 3 — Make `smoke_zone_biomes.gd` biome-driven (still green)

Edit `src/feudal-age/tests/smoke_zone_biomes.gd`:

1. Replace:

```gdscript
## Props per zone: forest 30+4+15=49, meadow 18+6+35=59, fen 14+12+25=51.
const EXPECTED_PROPS := {1: 49, 2: 59, 3: 51, 4: 59, 5: 49}
```

with:

```gdscript
## Props per biome: forest 30+4+15=49, meadow 18+6+35=59, fen 14+12+25=51.
## Biomes are rolled procedurally now, so the expected count is looked up from
## the anchor's own zone_node.biome_id instead of a fixed per-id table.
const EXPECTED_PROPS_BY_BIOME := {"forest": 49, "meadow": 59, "fen": 51}
```

2. Replace:

```gdscript
		var biome: Node = anchor.get_node_or_null("Biome")
		if biome == null:
			_fail("Zone %d has no Biome decorator (expected %d props)" % [anchor.coordinator_id, EXPECTED_PROPS.get(anchor.coordinator_id, 0)])
			return
		var expected: int = EXPECTED_PROPS.get(anchor.coordinator_id, -1)
```

with:

```gdscript
		var biome: Node = anchor.get_node_or_null("Biome")
		if biome == null:
			_fail("Zone %d has no Biome decorator" % anchor.coordinator_id)
			return
		var expected: int = EXPECTED_PROPS_BY_BIOME.get(anchor.zone_node.biome_id, -1)
		if expected < 0:
			_fail("Zone %d has unknown biome id %s" % [anchor.coordinator_id, anchor.zone_node.biome_id])
			return
```

3. Replace:

```gdscript
	print("SMOKE: biomes ok — %d props across 5 zones" % total_props)
```

with:

```gdscript
	print("SMOKE: biomes ok — %d props across %d zones" % [total_props, anchors.size()])
```

Verify (old `WorldInitializer` still has 5 zones with those biomes, so it must stay green):

```bash
python skills/godot-gdscript/scripts/validate_godot.py src/feudal-age/tests/smoke_zone_biomes.gd; echo "val=$?"
godot --headless --path src/feudal-age --script res://tests/smoke_zone_biomes.gd; echo "exit=$?"
```

Expected: `val=0`; `exit=0` with `SMOKE: zone extents ok — radius=24.0 ring=14.0 anchors=5`, `SMOKE: biomes ok — 267 props across 5 zones`, `SMOKE: PASS`.

Commit:

```bash
git add src/feudal-age/tests/smoke_zone_biomes.gd
git commit -m "test(zones): check biome prop counts by zone biome id"
```

### Task 4 — Write the failing integration test for the generated world

Create `src/feudal-age/tests/smoke_zone_layout.gd`:

```gdscript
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
const STARTER_FERTILITIES := {"Timber": 0.8, "Cereals": 0.3, "Berries": 0.5, "Mushrooms": 0.4}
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

	# Non-starter zones use the generated biome.
	for i in anchors.size():
		var anchor2: Node = anchors[i]
		var exp2: Dictionary = expected[i]
		if int(anchor2.zone_node.node_id) != 1 and String(anchor2.zone_node.biome_id) != String(exp2["biome"]):
			_fail("Zone %d biome %s != generated %s" % [i + 1, anchor2.zone_node.biome_id, exp2["biome"]])
			return

	print("SMOKE: zone layout ok — %d zones generated in %dx%d area, starter zone intact" % [
		anchors.size(), int(area_width), int(area_height)])
	print("SMOKE: PASS")
	quit(0)

func _fail(reason: String) -> void:
	printerr("SMOKE: FAIL — " + reason)
	quit(1)
```

Run:

```bash
godot --headless --path src/feudal-age --script res://tests/smoke_zone_layout.gd; echo "exit=$?"
```

Expected: `exit=1` with `SMOKE: FAIL — Zone 1 at (10.00, 10.00), generator said (...)` (old hardcoded layout does not match the generator).

### Task 5 — Rewrite `WorldInitializer.gd` to use the generator

Overwrite `src/feudal-age/scripts/world/WorldInitializer.gd` with:

```gdscript
extends Node
## Builds the world's zones at boot from a procedural layout (ZoneGenerator)
## instead of a hand-written placement list.

## Procedural layout parameters. The generator places `zone_count` zone centres
## inside an `area_width` (X) x `area_height` (Z) rectangle anchored at the
## origin. Y is a placeholder: ZoneCoordinator snaps each anchor to terrain.
@export var area_width: float = 160.0
@export var area_height: float = 120.0
@export var zone_count: int = 5
## Fixed for reproducible worlds and smoke tests; change it for a new map.
@export var generation_seed: int = 1337

## Starter camp package overlaid on zone 1 so a fresh game is always playable.
## smoke_slice / smoke_loop_closure / smoke_building_capacity / smoke_npc_assigned_work
## rely on exactly these values for zone 1.
const START_ZONE_ID: int = 1
const START_ZONE_BIOME: String = "forest"
const START_ZONE_FERTILITIES: Dictionary = {"Timber": 0.8, "Cereals": 0.3, "Berries": 0.5, "Mushrooms": 0.4}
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

		var populants: Array = []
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
```

Verify:

```bash
python skills/godot-gdscript/scripts/validate_godot.py src/feudal-age/scripts/world/WorldInitializer.gd; echo "val=$?"
godot --headless --path src/feudal-age --script res://tests/smoke_zone_layout.gd; echo "layout=$?"
godot --headless --path src/feudal-age --script res://tests/smoke_zone_biomes.gd; echo "biomes=$?"
godot --headless --path src/feudal-age --script res://tests/smoke_slice.gd; echo "slice=$?"
```

Expected: `val=0`; `layout=0` with `SMOKE: zone layout ok — 5 zones generated in 160x120 area, starter zone intact` + `SMOKE: PASS`; `biomes=0` with `SMOKE: PASS`; `slice=0` with `SMOKE: PASS` (zone 1 starter package keeps the slice contract intact). If `layout` fails on the generated biome or name comparison, compare against the `ERROR:`/`SMOKE: FAIL` line printed — do not loosen the test.

Commit:

```bash
git add src/feudal-age/scripts/world/WorldInitializer.gd src/feudal-age/tests/smoke_zone_layout.gd src/feudal-age/tests/smoke_zone_layout.gd.uid
git commit -m "feat(zones): WorldInitializer builds zones from the procedural generator"
```

### Task 6 — Document the procedural layout

Edit `docs/tech/zone-biomes.md`: replace the line

```markdown
- Zones must be at least `2 * ZONE_RADIUS` apart; `tests/smoke_zone_biomes.gd`
  asserts this. `WorldInitializer.gd` holds the current 5-zone layout.
```

with:

```markdown
- Zones must be at least `2 * ZONE_RADIUS` apart; `tests/smoke_zone_biomes.gd`
  and `tests/smoke_zone_layout.gd` assert this. Zone positions are generated
  procedurally at boot — see `docs/tech/zone-generation.md`.
```

Create `docs/tech/zone-generation.md`:

```markdown
# Procedural Zone Generation

- `scripts/world/ZoneGenerator.gd` (`ZoneGenerator`, pure `RefCounted`, no
  autoloads) places `zone_count` zone centres in an `area_width` (X) ×
  `area_height` (Z) rectangle anchored at the origin, with Y left at 0 for
  `ZoneCoordinator` to snap to terrain. Signature:
  `generate(area_width, area_height, zone_count, generation_seed = 1337,
  min_spacing = 48.0, edge_margin = 24.0) -> Array[Dictionary]`.
- Constraints: centres are ≥ `edge_margin` from the area border (zone disc stays
  inside the area) and ≥ `min_spacing` apart (zone discs never overlap). Defaults
  are `ZoneAnchor3D.ZONE_RADIUS` and `2 * ZONE_RADIUS`; `WorldInitializer` passes
  those real values. Requesting more zones than a min-spacing grid can hold
  returns `[]` and pushes an error.
- Algorithm: seeded dart throwing (minimum-distance rejection sampling) with a
  deterministic shuffled-grid fallback for tight areas; same seed → same layout.
- Each manifest is `{id, name, pos, biome, fertilities}`: ids are `1..N`; biome
  is rolled from `forest` / `meadow` / `fen`; fertilities are rolled per resource
  within per-biome ranges; names combine word lists and are de-duplicated.
- `scripts/world/WorldInitializer.gd` exposes `@export` parameters `area_width`
  (default 160), `area_height` (default 120), `zone_count` (default 5) and
  `generation_seed` (default 1337). Zone id 1 always gets the fixed starter
  package (forest biome, fixed fertility, stockpile, 2 residents) so a fresh
  game is playable; all other zones use the generated biome/fertility.
- Tests: `tests/smoke_zone_generator.gd` (unit: bounds, spacing, determinism,
  parametrisation, infeasible guard), `tests/smoke_zone_layout.gd` (boot builds
  anchors matching the generator and the starter package).
```

Verify:

```bash
ls -l docs/tech/zone-biomes.md docs/tech/zone-generation.md
grep -n "procedural" docs/tech/zone-biomes.md
```

Expected: both files listed, and `zone-biomes.md` shows the new `procedural` line (docs are not GDScript, so the validator does not apply).

Commit:

```bash
git add docs/tech/zone-biomes.md docs/tech/zone-generation.md
git commit -m "docs(tech): procedural zone generation"
```

### Task 7 — Full regression gate and PR

```bash
cd /home/lss/Projects/gamedev-feudal
godot --headless --path src/feudal-age --quit; echo "boot=$?"
godot --headless --path src/feudal-age --script res://tests/smoke_zone_generator.gd; echo "gen=$?"
godot --headless --path src/feudal-age --script res://tests/smoke_zone_layout.gd; echo "layout=$?"
godot --headless --path src/feudal-age --script res://tests/smoke_zone_biomes.gd; echo "biomes=$?"
godot --headless --path src/feudal-age --script res://tests/smoke_slice.gd; echo "slice=$?"
godot --headless --path src/feudal-age --script res://tests/smoke_loop_closure.gd; echo "loop=$?"
godot --headless --path src/feudal-age --script res://tests/smoke_building_capacity.gd; echo "capacity=$?"
godot --headless --path src/feudal-age --script res://tests/smoke_npc_assigned_work.gd; echo "npcwork=$?"
```

Expected: every command prints `=0` and every smoke test prints `SMOKE: PASS` (the generator test also prints the deliberate `ERROR: ZoneGenerator: cannot place 20 zones...` guard line before PASS). If any of the four starter-dependent tests fails, the starter overrides in Task 5 are wrong — fix `WorldInitializer.gd`, never the test.

Push and open the PR (base `master`; the branch stacks on `feat/zone-biomes-vegetation`, so if that PR is still open the diff will include its commits until it merges — mention that in the PR body):

```bash
git push -u origin feat/procedural-zone-generation
gh pr create --base master --fill
```

Expected: `gh pr create` prints the PR URL.

## Tests / validation

- `src/feudal-age/tests/smoke_zone_generator.gd` — unit test for the pure generator: default-style request (160×120, 5 zones) returns 5 manifests with ids 1..5, positions in the inset area `[24,136]×[24,96]`, valid biomes, 4 fertilities each in `[0,1]`, unique non-empty names, pairwise spacing ≥ 48 m; same seed → identical layout and different seed → different layout; 10-zone request in 400×300 respects bounds and spacing; infeasible 80×80/20 and `zone_count = 0` return `[]`.
- `src/feudal-age/tests/smoke_zone_layout.gd` — integration: booted world has `zone_count` anchors whose XZ positions, ids, names and (non-starter) biomes equal `ZoneGenerator.generate()` for the `WorldInitializer` parameter values; every anchor lies inside the inset area; zone 1 carries the starter package (forest biome, `{Timber 0.8, Cereals 0.3, Berries 0.5, Mushrooms 0.4}`, stockpile `{30, 10, 10}`, 2 residents incl. a woodcutter).
- `src/feudal-age/tests/smoke_zone_biomes.gd` — updated to look up expected prop counts from `anchor.zone_node.biome_id` (49/59/51) instead of fixed per-id counts.
- Full regression gate in Task 7: headless boot + all smoke tests (including the four untouched starter-dependent ones).
- Every edited/created `.gd`/`.tscn`/`.tres` passes `python skills/godot-gdscript/scripts/validate_godot.py <file>` (exit 0).

## Execution notes (deviations observed while running the plan)

- `smoke_building_capacity.gd` needs an **external populant** (a registered resident not assigned to zone 1) to exercise the housing cap. The plan's generated zones had no residents outside the starter zone, so the test failed with `SMOKE: FAIL — no external populant available to test the housing cap`. Fix: `ZoneGenerator` now emits a `"populants"` list per manifest (`DEFAULT_POPULANTS`: one forager + one unskilled with the old zone offsets), `WorldInitializer` spawns it for every zone and still overrides zone 1 with the starter package; `tests/smoke_zone_generator.gd` asserts every manifest has valid populants; `tests/smoke_zone_layout.gd` asserts every non-starter zone is inhabited. Matches the old hand-written world (zones 2–5 all had residents).
- `smoke_zone_layout.gd` red step: before `WorldInitializer.gd` declares the exported params, the test fails on `Invalid access to property or key 'area_width'` (a script error, exit code 0 rather than 1). That is expected; the test is still red until the initializer is rewritten.
- Generated `.uid` files for the new test/script appear only after `godot --headless --path src/feudal-age --import`; run it before committing `smoke_zone_layout.gd.uid`.
- Validator reports false-positive `Function missing return type` warnings for multi-line function signatures (the `-> ReturnType` line is checked per-line). Exit code stays 0.
- `tests/smoke_zone_biomes.gd` prop total changes from 267 to 257 because biomes are now rolled procedurally (seed 1337 gives a different biome mix); the test checks counts per biome id so it remains valid.

## Risks, tradeoffs, and open questions

- **Packing capacity vs. rejection sampling.** The feasibility check uses a min-spacing grid capacity (`cols × rows`), which is sufficient but not optimal — a hex packing could fit slightly more zones than allowed. Acceptable: it guarantees the deterministic fallback can always succeed. Revisit only if a level design needs denser packing.
- **Grid fallback is less organic.** For areas near capacity the layout snaps to a shuffled grid instead of dart-throwing; it still respects all constraints.
- **Player spawn is static.** `World.tscn` places `Player` at `(6.67, 78, 36.81)`; with procedural zones the player may start away from zone 1. Out of scope here — a follow-up could spawn the player at the starter anchor. Note it in the PR rather than widening this change.
- **Keyboard selector covers only 9 zones.** `keyboard_zone_selector.gd` binds number keys 1–9; `zone_count` > 9 yields zones that cannot be picked by number key (mouse click still works). `generate()` itself supports more zones.
- **Deterministic default seed** (1337) means every new game uses the same layout; changing `generation_seed` (or wiring a random seed later) yields a new map. Tests rely on the fixed default.
- **Terrain constraints not considered.** Zones are placed by area geometry only; the terrain spans 2048×2048 m so the default area is fully covered, but a future generator might also avoid water/steep slopes using `TerrainManager.get_normal()`.
- **`smoke_slice.gd`'s `ZONE_NAME = "Ironwood Hollow"`** is now stale (cosmetic only: used in an error string). Left untouched on purpose so the regression signal stays honest; a later cleanup can drop the constant.
- **Starter-zone overrides live in `WorldInitializer`** rather than the generator. This keeps gameplay/population rules out of the pure layout function and preserves the existing smoke-test contract; if multiple starting factions are added later, the starter package should become data (e.g. a dictionary keyed by start id) instead of a single constant set.
