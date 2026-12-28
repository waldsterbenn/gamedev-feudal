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

## Reusable repro scripts (kept in-tree, not temporary)

- `tests/smoke_slice.gd` — full slice smoke (`PASS` / exit 0).
- `tests/debug_populants.gd` — dumps registered count, qualifications, IDs, node assignments.
- `tests/debug_step.gd` — frame-level instrumentation of registration events.
- `tests/debug_invest_reg.gd` / `tests/debug_invest_cls.gd` / `tests/debug_invest_frames.gd` — narrow probes for future registration/debug work.

These are evidence files, not throwaway artifacts. Do not delete them.
