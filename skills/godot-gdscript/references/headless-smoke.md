# Headless smoke / SceneTree (`--script`) — reference

Use this pattern for any headless verification or data-layer probe.

## Why `_init()` fails for scene loads

In `extends SceneTree` (`godot --script ...`), autoload globals (`ServiceLocator`, `EventBus`) are not yet registered as GDScript identifiers when `_init()` runs, so any scene that contains scripts referencing them compiles-fails. Load scenes inside `_process()` (after the first frame, once autoloads are instantiated) and fetch autoloads from the tree root:

```gdscript
func _process(_delta: float) -> bool:
    if _gc == null:
        var s: PackedScene = load("res://scenes/gamecoordinator/GameCoordinator.tscn")
        _gc = s.instantiate()
        root.add_child(_gc)
        return false  # let _ready() chains complete
```

```gdscript
var service_locator: Node = root.get_node_or_null("ServiceLocator")
var api: Node = service_locator.get_management_service() if service_locator else null
```

## Driving the data layer deterministically

For reproducible assertions (e.g. `ManagementAPI.establish_camp()` + `assign_populant_to_node()` + manual tick loop):

1. Wait `>= 5` frames after `_gc` instantiation so `WorldInitializer._ready()` and `ManagementPopulantComponent._ready()` complete.
2. Read `api._registered_populants` to verify registrations (expect all IDs 1–N, not only key `0`).
3. Re-issue `recruit_populant_to_faction()` and `assign_populant_to_node()` through the public API (boot-time assignment may fail because component `_ready()` hasn't fired yet; the `NPC.gd` fix sets `character_id` before `add_child()`, so this is mainly defensive).
4. Set `manual_job_postings` on the zone (`{"woodcutter": 1}`) — this IS the player's desired count and the only assignment driver; completed buildings never auto-grab workers. Free workers (total minus all targets) act as builders automatically while construction is open. Check the live `get_total_job_slots()` / `_resolve_workforce_allocation()` implementation before writing allocation-dependent assertions — the model is gameplay-driven and has changed before.
5. Stop the GC's `Timer` (`for child in _gc.get_children(): if child is Timer: child.stop()`), then issue ticks manually via `_on_simulation_tick_elapsed()` rather than relying on real-time delays.
6. Assert `zone.stockpile.get("Timber", 0) > 0` after `>= 3` ticks; optionally assert `canopy_density < 1.0` for ecological-observable verification.
7. Call `quit(0)` on PASS, `quit(1)` on FAIL.

## UI scene smoke (instantiate panels/widgets headlessly)

UI panels can be smoke-tested from the same `extends SceneTree` script after the GC boot frame:

```gdscript
var menu_scene: PackedScene = load("res://scenes/ui/ZoneInspectionMenu.tscn")
_menu = menu_scene.instantiate()
root.add_child(_menu)                      # triggers _ready() synchronously
_menu.open_inspection_window(1)            # call the same entry the UI coordinator uses
var bar: ProgressBar = _menu.get_node("%FoodBar")
var title: Label = _menu.get_node("%FoodTitleLabel")
var section: Control = _menu.get_node("%FoodSection")
```

- `%UniqueName` nodes are reachable from outside with `get_node("%Name")`; no need to replicate the internal hierarchy.
- Refresh the panel after each manual tick the same way play does (`_on_day_ticked` fires off `EventBus.day_ticked`; calling `open_inspection_window(node_id)` re-queries the API directly and is deterministic).
- Assert the observable contract: `section.visible`, `bar.value` vs `bar.max_value` (including clamping above max), label text substrings (`"29 days until starvation"`, `"FAMINE"`), and color state via `label.has_theme_color_override("font_color")`.
- Drive state through the API/zone and re-open the panel per stage; do not reach into widget internals.
- A `match` stage-machine case label must sit at the same indent as sibling cases (`\t\t5:`, not `\t5:`); a mis-indented label fails with `Parse Error: Expected end of statement after expression, found ":"`. Run `godot --headless --script res://tests/<name>.gd` directly after editing — the project gate (`--headless --quit`) does not load `tests/` scripts.

## World-structure smoke (zones, spawned props, materials)

For anything WorldInitializer spawns, inspect the world tree after the GC boot frame (`_frames >= 5`):

```gdscript
var world: Node = _gc.get_node_or_null("WorldSimulation")
var container: Node3D = world.get_node_or_null("ZoneContainer")
for child in container.get_children():
    if child.get_script() == _anchor_script:   # NOT `child is ZoneAnchor3D` — see below
        anchors.append(child)
```

### Never reference autoload-dependent `class_name` scripts as identifiers

In `--script` mode the test file is compiled before autoloads exist. Writing
`ZoneAnchor3D.ZONE_RADIUS`, `child is ZoneAnchor3D`, or
`ZoneBiomeDecorator.MIN_CLEAR_RADIUS` makes GDScript also compile the dependent
script, which fails with:

```
SCRIPT ERROR: Compile Error: Identifier not found: EventBus
SCRIPT ERROR: Compile Error: Failed to compile depended scripts.
ERROR: Failed to load script "res://tests/<test>.gd" with error "Compilation failed"
```

Load the script at runtime instead and keep it in a typed var:

```gdscript
const ANCHOR_SCRIPT_PATH := "res://scripts/world/ZoneAnchor3D.gd"
var _anchor_script: Script = null

func _process(_delta: float) -> bool:
    if _anchor_script == null:
        _anchor_script = load(ANCHOR_SCRIPT_PATH) as Script
    ...

func _script_const(script: Script, key: String) -> float:
    var constants: Dictionary = script.get_script_constant_map()
    return float(constants.get(key, 0.0))
```

- Constants of a runtime-loaded script come from `get_script_constant_map()`;
  `script.ZONE_RADIUS` on a `Script` value is not a compile-time expression.
- Check instance type with `node.get_script() == _anchor_script` (compare the
  `Script` objects), not `is <ClassName>`.
- Use the script's `@onready` field (`anchor.collision_shape.shape`) instead of
  `anchor.get_node("CollisionShape3D").shape`: `validate_godot.py` flags
  `get_node()` string paths in scripts as an error ("Prefer @onready over
  get_node() string paths"). `get_node_or_null` is still accepted.
- After adding a new `class_name` script, run `godot --headless --path <proj>
  --import` once so `.godot/global_script_class_cache.cfg` knows it; otherwise a
  runtime `load()` of any script that references the new class fails with
  `Identifier "X" not declared in the current scope`.

- Assert structural invariants that would break the game if regressed: anchor count, effective `CollisionShape3D.shape.radius == ZONE_RADIUS`, pairwise XZ distance between anchors `>= 2 * ZONE_RADIUS`, and that `initialize()` left the expected child node (e.g. a `Biome` decorator) with the expected child count for the zone's biome (`{"forest": 49, "meadow": 59, "fen": 51}`, looked up via `anchor.zone_node.biome_id` — never a fixed per-id map, which breaks as soon as biomes or placement are procedurally rolled).
- Assert placement separately from count: `Vector2(prop.global_position.x - anchor.global_position.x, prop.global_position.z - anchor.global_position.z).length()` inside `[MIN_CLEAR_RADIUS, ZONE_RADIUS]`. Compare XZ only — terrain height differences are not a placement bug.
- Check the material actually landed: recurse for `MeshInstance3D` and require `get_surface_override_material(i) != null` for at least one surface. Atlas-textured Synty models look fine in the tree but render untextured without the override.
- Check visibility as well: multi-LOD FBX imports (Nature Biomes trees) stack every LOD, so require at least one **visible** `MeshInstance3D` per prop (catches a hiding rule that also hides `_LOD0`) and, for tree props, that nodes containing `_LOD` but not ending `_LOD0` are invisible.
- Counts derived from a data table: state the expected values as a literal map keyed by the field that actually determines them (e.g. biome id → prop count) so a change in the data table fails the test instead of silently re-deriving the expectation.
- Determinism: seed `RandomNumberGenerator` from a stable key per entity (`hash("zone_biome_%d" % zone_id)`) so the layout is reproducible and a count assertion is stable across runs.
- A prop that flips between PNG-atlas and magenta usually means the materials were not overridden, not that the FBX failed to import.

## Drawing-only (`_draw()`) UI controls

A Control that renders in `_draw()` (map overlays, custom HUD widgets) has no child nodes to assert on — the node tree proves nothing about what was drawn. Split the control into two testable layers:

- **Data/logic via public methods** called directly from `--script` tests: `get_marker_records()`, `get_info_lines()`, `pick_zone_at()`, `select_zone*()` and `static` projection helpers (`world_to_map_rect`, `marker_radius_for`). Static funcs are callable on an instance; a test can call `map._map_rect()` and compare a record's `pos` against `world_to_map_rect(...)`.
- **Visuals via the screenshot pixel check** in `references/visual-verification.md`.

Synthetic anchors without booting the game: declare a test-local inner class rather than instantiating the real autoload-bound scene:

```gdscript
class FakeAnchor extends Node3D:
    var zone_node: ZoneNode
```

`ZoneNode` itself is safe to use as an identifier (a pure Resource with no autoload deps), so `(load("res://scripts/management/resources/ZoneNode.gd") as Script).new() as ZoneNode` works at compile time; anchors just need a `zone_node` property and a `global_position`. Loading a UI script at runtime with `load("res://scripts/ui/...gd")` is fine even though it references `EventBus` in `_ready()` — autoloads exist by the time the test runs; only compile-time identifiers in the test file itself fail.

When a UI test drives state through screens, emit the `EventBus.ui.*` signals (`management_mode_changed`, `map_view_toggled`, `zone_deselected`) and call documented coordinator methods (`open_zone_map()`-style helpers, `inspect_selected_map_zone()`) instead of synthesising `InputEventKey`; compare `current_ui_state` against numeric constants matching the enum order in the test (`STATE_MAP_VIEW := 3`) rather than looking the enum up through the instance.

## Reusable repro scripts (kept in-tree, not temporary)

- `tests/smoke_slice.gd` — full slice smoke (`PASS` / exit 0).
- `tests/debug_populants.gd` — dumps registered count, qualifications, IDs, node assignments.
- `tests/debug_step.gd` — frame-level instrumentation of registration events.
- `tests/debug_invest_reg.gd` / `tests/debug_invest_cls.gd` / `tests/debug_invest_frames.gd` — narrow probes for future registration/debug work.

These are evidence files, not throwaway artifacts. Do not delete them.
