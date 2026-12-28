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
		var populants: Array = zone.get("populants", [])
		if populants.is_empty():
			_fail("zone %d has no initial populants" % (i + 1))
			return
		for pop in populants:
			if not pop.has("offset") or not pop.has("qualification"):
				_fail("zone %d populant entry malformed: %s" % [i + 1, str(pop)])
				return
			if not ["forager", "unskilled", "woodcutter"].has(String(pop["qualification"])):
				_fail("zone %d populant unknown qualification %s" % [i + 1, str(pop["qualification"])])
				return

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
