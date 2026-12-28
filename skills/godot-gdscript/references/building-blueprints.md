# Building `.tres` blueprints + `.tscn` scene convention — reference

Used by task #53 (`docs/wayfinder/findings/08-create-building-blueprints.md`). Keeps the pattern reproducible without re-inventing the format.

## `.tres` format (`BuildingData` resource)

Always use `format=3` and include the script `ExtResource`:

```
[gd_resource type="Resource" script_class="BuildingData" load_steps=2 format=3 uid="uid://bp_name_01"]
[ext_resource type="Script" path="res://scripts/management/resources/BuildingData.gd" id="1_script"]
[resource]
script = ExtResource("1_script")
building_id = "name"
display_name = "Display Name"
build_cost = {"Timber": 25}
total_work_required = 50.0
max_jobs = 2
job_type = "forager"
visual_scene_path = "res://scenes/world/buildings/name.tscn"
```

Rules:
- `building_id` (String) matches the `.tscn` scene file stem: `scenes/world/buildings/<id>.tscn`.
- `build_cost` is a `Dictionary` (key = resource name, value = int).
- `total_work_required` is float; `max_jobs` is int; `job_type` is the string key used by `ZoneNode.get_total_job_slots()`.
- `visual_scene_path` points at the in-world building scene spawned at ORDER time (not completion) — keep it in sync with `building_id`.
- Always validate new `.tres` files with `python validate_godot.py <path>`; `.uid` file warnings are expected.

## `.tscn` building scene convention

Root is `Node3D` named after the building (same as `.tscn` stem), with the `ConstructionVisual3D` script attached (`res://scripts/world/construction_visual_3d.gd`) and `atlas_material` pointing at the model's material `.tres`. Children:

- `Model` — the imported FBX PackedScene instance (probe the AABB first and scale the node so the footprint matches collision; see SKILL.md "Probe scale and shape").
- `StaticBody3D` named `PhysicsBody` (collision layer = 1 environment, mask = 0).
- `CollisionShape3D` inside `PhysicsBody` with a primitive `BoxShape3D` sized to the visual footprint.

The root script drives construction feedback: ghost (small, translucent) at order → grows + solidifies with `construction_progress` → opaque at completion. Keep the script generic — per-building identity lives in the `.tres` + scene composition, not in bespoke code.

## Integration points

- `zone_inspection_menu.gd`: the build button (or keyboard `B` via the `blueprint_order_requested` signal) applies the PANEL's selected blueprint and calls `api.order_building()` — the keyboard never picks the blueprint itself.
- `ZoneAnchor3D.gd`: on `building_ordered` (order time, not completion), loads `visual_scene_path`, instantiates, calls `setup(building)` to bind progress, and arranges buildings in a circle around the anchor. Nothing spawns on `building_completed` — the visual already exists.
- `ManagementAPI.gd`: `order_building()` deducts available resources (order-anytime), records `allocated_construction_resources`, and emits the shortfall toast; `adjust_job_target()` is the ONLY worker-assignment writer. `ZoneNode.process_management_tick()` handles construction progress and production.
- `keyboard_zone_selector.gd`: emits `zone_selected` + `blueprint_order_requested` / `blueprint_cycle_requested`; modifier keys (`G`/`Shift+G`, `F`/`Shift+F`) call `api.adjust_job_target()` with ±1.

This convention separates data (`.tres`) from logic (`ManagementAPI`/`ZoneNode`) and representation (`.tscn`), matching the component-based architecture rule.

## Adding a job type / production chain — integration checklist

Job categories are not data-driven: a new `job_type` must be wired by hand in every layer. Miss one and the job silently has no slots, no UI row, or no production. Touch all of:

1. **Blueprint** `data/blueprints/<id>.tres` (`job_type`, `max_jobs`, `build_cost`, `storage_caps`) plus `scenes/world/buildings/<id>.tscn` per the scene convention above. Storage caps stack over COMPLETED buildings; a resource with no cap entry is effectively uncapped via `_cap_room`.
2. **`scripts/management/JobPriorities.gd`** — add the job to `HIERARCHY`; array order is the priority weight, unknown jobs return 999.
3. **`scripts/management/resources/ZoneNode.gd`**
   - `get_total_job_slots()` — add the job to the literal list; targets clamp to `_building_capacity(job_type)` (no completed building = 0 slots).
   - `_resolve_workforce_allocation()` — add the job to the allocation loop (or a dedicated block like `foreman`) that fills `building.assigned_worker_ids` up to `max_jobs`; leftover workers default to builders.
   - `_execute_production_and_labor()` — production math. Extraction jobs use yield × fertility × `foreman_mult`, clamped to `_cap_room`; input-consuming craft jobs (e.g. Smithy `make_tool`) need their own step: verify input stockpile, deduct, add output clamped to `_cap_room`, halt on short input or full output (see `_process_make_tool`).
   - **Multi-job buildings:** a blueprint can host several job categories via `extra_job_types` (Forager Hut = `forager` + `iron_miner`). `_building_capacity` and allocation must use `_building_supports_job`, and `max_jobs` is shared across all categories hosted by one building — allocation must claim a free post before popping a worker (`_find_open_slot_building`).
   - Tick order: `_resolve_workforce_allocation` → `_deduct_sustenance_inventories` → `_process_construction_progress` → `_process_camp_organization` → `_execute_production_and_labor` → `_enforce_storage_caps` → `_update_famine_latch`.
4. **`scripts/management/ManagementAPI.gd`**
   - `get_node_inspection_data()` — add `job_assignments` and `job_caps` entries (the UI reads these; a missing entry means a hidden/absent row).
   - `_building_name_for(job_type)` — display name used in "build the X first" / slot-full toasts.
5. **`scripts/ui/zone_inspection_menu.gd`** (+ `scenes/ui/ZoneInspectionMenu.tscn`) — add the blueprint path to `BLUEPRINT_PATHS`, and a job label / post button wired to `_post_job(job, 1)`; gate visibility on `caps[job] > 0`.
6. **`scripts/world/keyboard_zone_selector.gd` + `scripts/ui/key_binding_set.gd` + `data/ui/keybindings.tres`** — per-job hotkey (±1 with Shift), if the job gets one.

Reserved keys: `_building_capacity` sums `max_jobs` over completed buildings by `job_type`, and housing is detected via `job_type == "housing"` + `housing_capacity > 0` — never reuse those keys for production jobs.
