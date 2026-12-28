---
name: godot-gdscript
description: "Use this skill when working on any Godot 4.6 task — writing GDScript, creating or editing .tscn scene files, .tres resource files, or debugging scene load failures. Keywords: godot, gdscript, tscn, tres, scene, node, signal, CharacterBody2D, export, resource, instancing, state machine, component, object pool."
---

# Godot 4.6 — GDScript & Scene Authoring

## Standing preference (for this user)
Direct, terminal-first, concise. Verify with `python validate_godot.py` before presenting; report execution results (`PASS`, `FAIL`, exit code) rather than describing intent. No drive-by refactors; touch only what the task needs.

### First-class gate: never deliver uncompilable Godot code
Always verify `.gd`, `.tscn`, `.tres` with `python ./scripts/validate_godot.py` before committing or reporting. Confirm the headless gate (`godot --path src/feudal-age --headless --quit`) exits 0 and shows no `SCRIPT ERROR` or `Parse Error`. If it fails, fix before reporting — presenting broken scenes/scripts to the user breaks their manual test and wastes the verification cycle.

## MANDATORY: Validate After Every File Write

After writing or editing any `.tscn`, `.tres`, or `.gd` file, run:

```
python ./scripts/validate_godot.py <path/to/file>
```

Pass the changed files explicitly — but **one path per invocation**: the script only validates its FIRST argument, so `validate_godot.py file1.gd file2.tscn` silently skips everything after the first. Loop and check each exit code:

```bash
for f in <files>; do python3 skills/godot-gdscript/scripts/validate_godot.py "$f" || echo "FAIL $f"; done
```

Do NOT use `--all` as a gate: it sweeps vendored addons (`addons/terrain_3d`, etc.) and legacy test scripts, reporting dozens of pre-existing errors — it always exits 1 and hides whether YOUR files are clean. The validator exits 1 on errors for scoped runs, so call it directly (not piped — `cmd | tail` returns tail's exit code, masking failure).

```
python skills/godot-gdscript/scripts/validate_godot.py --all
``` (diagnostic only, not a pass/fail gate)

**Do not present the file to the user until validation passes with zero errors.**
If validation fails, fix all errors and re-run before continuing.

---

## TSCN Scene Files — Exact Format

### File header (always line 1)
```
[gd_scene load_steps=2 format=3 uid="uid://abc123"]
```
- `format=3` is mandatory — Godot 4 only
- `load_steps` = number of `ext_resource` + `sub_resource` entries + 1
- `uid` is optional, Godot adds it on first save — omit if unknown

### External resources
```
[ext_resource type="Script" path="res://scripts/player.gd" id="1"]
[ext_resource type="PackedScene" path="res://scenes/bullet.tscn" id="2"]
[ext_resource type="Texture2D" path="res://art/player.png" id="3"]
```
- `type` must be exact: `Script`, `PackedScene`, `Texture2D`, `AudioStream`, `FontFile`, etc.
- IDs must be unique strings — keep them simple: `"1"`, `"2"` etc.

### Internal sub-resources
```
[sub_resource type="CapsuleShape2D" id="CapsuleShape2D_1"]
radius = 16.0
height = 48.0
```

### Nodes
```
[node name="Player" type="CharacterBody2D"]
script = ExtResource("1")

[node name="Sprite2D" type="Sprite2D" parent="."]
texture = ExtResource("3")

[node name="CollisionShape2D" type="CollisionShape2D" parent="."]
shape = SubResource("CapsuleShape2D_1")

[node name="Gun" type="Node2D" parent="."]

[node name="Muzzle" type="Marker2D" parent="Gun"]
```

### Node parenting rules — most common source of errors
- Root node: **no `parent=` key at all**
- Direct child of root: `parent="."`
- Grandchild of root: `parent="ChildName"`
- Great-grandchild: `parent="ChildName/GrandchildName"`
- **Never** include the root node's own name in any parent path

---

## GDScript — Strict Rules

### Type everything — no exceptions
```gdscript
# CORRECT
var speed: float = 200.0
var health: int = 100
var target: Node2D
var items: Array[Item] = []

func get_damage() -> int:
    return _damage

func move_to(pos: Vector2) -> void:
    global_position = pos

@onready var sprite: Sprite2D = $Sprite2D
@onready var hitbox: Area2D = %Hitbox
```

### Script section order
```gdscript
class_name PlayerController
extends CharacterBody2D

# 1. signals
# 2. enums
# 3. constants
# 4. exports (@export var name: type = value)
# 5. public vars
# 6. private vars (underscore prefix)
# 7. onready (@onready var name: type = value)
# 8. built-in callbacks (_ready, _process, _physics_process)
# 9. public functions
# 10. private functions (_die)
```

### Signals — Godot 4 Syntax Only
```gdscript
signal health_changed(new_health: int)
health_changed.emit(_health)
button.pressed.connect(_on_button_pressed)
```

---

## Advanced Architectural Patterns

### 1. State Machine
Decouple logic into discrete state nodes. Disable processing on inactive states.

```gdscript
# state_machine.gd
class_name StateMachine extends Node
@export var initial_state: State
var current_state: State
var states: Dictionary = {}

func _ready() -> void:
    for child in get_children():
        if child is State:
            states[child.name] = child
            child.state_machine = self
            child.process_mode = Node.PROCESS_MODE_DISABLED
    if initial_state:
        transition_to(initial_state.name)

func transition_to(state_name: StringName, msg: Dictionary = {}) -> void:
    if current_state:
        current_state.exit()
        current_state.process_mode = Node.PROCESS_MODE_DISABLED
    current_state = states[state_name]
    current_state.process_mode = Node.PROCESS_MODE_INHERIT
    current_state.enter(msg)
```

### 2. EventBus (Global Singleton)
Use a global `EventBus.gd` autoload for decoupled communication.

```gdscript
# EventBus.gd (Autoload)
extends Node
signal player_died
signal gold_changed(amount: int)
```

### 3. Resource-based Data
Use `.tres` files for configuration. Always duplicate resources for runtime modification.

```gdscript
@export var base_stats: CharacterStats
var stats: CharacterStats

func _ready() -> void:
    stats = base_stats.duplicate() # Avoid modifying the .tres file directly
```

### 4. Component System
Decompose complex nodes into single-responsibility components (e.g., `HealthComponent`, `MovementController`).

```gdscript
# health_component.gd
class_name HealthComponent extends Node
signal died
@export var max_health: int = 100
var current_health: int

func take_damage(amount: int) -> void:
    current_health -= amount
    if current_health <= 0:
        died.emit()
```

### 5. Object Pooling
Reuse frequently spawned objects (projectiles, enemies) to avoid GC hitches.

```gdscript
# object_pool.gd
var _available: Array[Node] = []
func get_instance() -> Node:
    if _available.is_empty():
        return pooled_scene.instantiate()
    return _available.pop_back()
```

---

## Performance & Best Practices

### Do's
- **Cache node references**: Use `@onready` for persistent lookups.
- **Type everything**: Static typing enables compiler optimizations.
- **Use signals**: Prefer signals for "downward" or cross-branch communication.
- **Object Pooling**: Essential for high-frequency entities.
- **Disable Processing**: Use `set_process(false)` for nodes off-screen or inactive.

### Don'ts
- **Don't use `get_node()` or `$` in `_process()`**: It's an expensive string lookup.
- **Don't put logic in Resources**: Resources should be data containers.
- **Don't use `free()`**: Always use `queue_free()` for safe removal.
- **Don't ignore Collision Layers**: Systematically use Layers and Masks for performance.

### UI status / warning widgets (this project's convention)
- **Derive the condition in the domain model, render in the UI.** Compute derived states like days-to-starvation on the domain resource (e.g. `ZoneNode.get_food_days_remaining()` returning `-1` for stable) and expose them through the API inspection dictionary; the UI only reads fields and writes visibility/value/text. Never recompute game rules inside the panel script.
- **Warning bars/progressbars appear only when the risk is pending**, not permanently with a reassuring state. Gate visibility on the numbers (net change negative / threshold crossed / danger state latched); hide when the situation is stable or the zone is dormant. A full bar labelled "no problems" is noise the user explicitly does not want — build the hidden-when-safe behavior into the first version.
- **Countdown semantics:** use the net per-day rate (production − consumption), not gross consumption — a producing camp is not starving. Handle the pre-first-tick case with a safe fallback (`-residents`) and expose "stable" as a distinct sentinel value rather than a huge number.

---

## Project Copying & Slice Workflow

When duplicating a Godot project (e.g., `cp -r slice1 slice2`), the `.godot/` folder **must be deleted** before the copy is opened or run. The `.godot/global_script_class_cache.cfg` caches absolute paths from the source project, causing class-resolution errors such as:

```
SCRIPT ERROR: Parse Error: Class "ThirdPersonControler3D" hides a global script class.
```

Fix:
```bash
rm -rf src/new-slice/.godot
```

Then run a headless import pass:
```bash
godot --path ./src/new-slice --editor --quit --headless
```

## 3D Asset Import (FBX) Pitfalls

### Texture path mismatches
FBX files often embed hard-coded texture filenames. If the copied texture does not match exactly, Godot logs:

```
ERROR: Can't open file from path 'res://.../TEX_Characters_White.png'.
```

Fix: rename the texture on disk to match the embedded name, or update the FBX import settings to point to the correct file.

### Animations may be bind pose only
Use a headless `SceneTree` debug script to inspect imported FBX content before assuming animations are usable. Declare the probe's frame callback as `func _process(_delta: float) -> bool:` returning `false` — `extends SceneTree` declares `_process(float) -> bool`, and a `void` override fails with "The function signature doesn't match the parent".

### Probe scale and shape before writing building scenes
POLYGON/Synty FBX import as single-mesh + AnimationPlayer nodes at RAW pack scale, and scale is inconsistent across asset classes — a building model can be twice the intended footprint while a prop is a third of it. Before writing a `.tscn` wrapper, run a throwaway headless probe that loads the FBX, finds the MeshInstance3D, and prints `mesh.get_aabb()`; then size the `Model` node's transform so the visual footprint matches the collision extents you author. Never eyeball scales from filenames.

The same probe doubles as the scale inspector — extend `_inspect` to print the AABB when the node is a MeshInstance3D (`mesh.get_aabb()` gives position offset + size; both matter for placement and collision sizing).

```gdscript
extends SceneTree

func _process(_delta: float) -> bool:
    var scene: PackedScene = load("res://assets/char/model.fbx")
    var instance: Node = scene.instantiate()
    _inspect(instance, 0)
    instance.queue_free()
    quit()
    return false

func _inspect(node: Node, depth: int) -> void:
    var indent: String = "  ".repeat(depth)
    print(indent + node.name + " (" + node.get_class() + ")")
    if node is AnimationPlayer:
        var anim_player: AnimationPlayer = node as AnimationPlayer
        var anims: PackedStringArray = anim_player.get_animation_list()
        print(indent + "  Animations [" + str(anims.size()) + "]: " + str(anims))
        for anim_name in anims:
            var anim: Animation = anim_player.get_animation(anim_name)
            print(indent + "    '" + anim_name + "': length=" + str(anim.length)
                  + ", tracks=" + str(anim.get_track_count()))
    for child in node.get_children():
        _inspect(child, depth + 1)
```

### Looping imported animations
Imported FBX animations do not loop by default. Set the loop mode in `_ready()`:

```gdscript
var anim: Animation = _animation_player.get_animation("Take 001")
if anim:
    anim.loop_mode = Animation.LOOP_LINEAR
```

### Triggering asset reimport headlessly
After adding new FBX/PNG assets, force Godot to generate `.import` files without opening the GUI:

```bash
godot --path ./src/my-project --editor --quit --headless
```

### Synty pack models: identify the family before wiring materials

Synty packs are NOT uniform. Vikings/Adventure/Knights FBX = one mesh + single
opaque atlas (`Texture_01.png`, one `StandardMaterial3D`). Nature Biomes FBX =
**7 sibling `MeshInstance3D` per tree** (`…_LOD0..3`, `…_Branches_LOD0..2`), all
visible by default, useless imported material names (`lambertNNNN`), and a
vertex-color-masked leaf/trunk shader. Rules that save a broken first attempt:

- Hide every node whose name contains `_LOD` and does not end with `_LOD0`;
  identify branch-card meshes by node name (`contains("branches")`), never by
  surface/material name.
- Check the pack's `MaterialList_*.txt` for slot names, then recover the exact
texture pair from the `.unitypackage` (`.mat` YAML `_Leaf_Texture` /
  `_Trunk_Texture` guids) instead of guessing from filenames.
- Probe FBX structure in a throwaway scratch Godot project (minimal
  `project.godot` + `--import` + headless probe) so the game repo's `.godot`
  cache is never touched; print node names, surface material names, vertex
  color distribution and `mesh.get_aabb()`.
- Nature trees are 10–15 m native (vs 3.6 m pines) with the AABB bottom below
the origin — give them their own scale range and `y_offset`.

Full recipe, shader and `.unitypackage` extraction commands:
`references/synty-fbx-assets.md`.

## Pitfalls

- `OS.find_keycode_from_string()` takes BARE keycode names ("E", "ESCAPE", "TAB", "F12") — `KEY_`-prefixed strings return `KEY_NONE` (verified on 4.7.2). Same for `.tres` keybinding configs: store bare names. `OS.get_keycode_string()` output also has no `KEY_` prefix. Modifier enums: only `KEY_SHIFT` / `KEY_CTRL` / `KEY_ALT` exist — `KEY_SHIFT_LEFT` / `KEY_SHIFT_RIGHT` / `KEY_CTRL_LEFT` are NOT declared and fail at parse time; detect the modifier with `Input.is_key_pressed(KEY_SHIFT)`.
- Slash-properties like `surface_material_override/0` are READ-ONLY as subscripts — `mesh.surface_material_override/0 = mat` fails with "Only identifier, attribute access, and subscription access can be used as assignment target". Use the accessors: `mesh.set_surface_override_material(0, mat)` and `mesh.get_surface_override_material(0)`. When a shared `.tres` material needs per-instance mutation (e.g. ghost alpha), `duplicate()` it and assign the copy — mutating the shared resource recolors every instance in the scene.
- Adding a new `class_name` script and running `--headless --quit` immediately → `Could not find type "X" in current scope` parse errors. The global class cache (`.godot/global_script_class_cache.cfg`) only updates on an editor/import scan: run `godot --path <proj> --headless --import` (or `--editor --quit`) once after adding new `class_name` scripts, then re-run the gate and any `--script` tests that rely on the class cache. Commit the generated `.uid` next to the new script.
- `pgrep -f "godot --path <proj>"` matches its own Hermes shell wrapper command line (the pattern string appears in `bash -c ...`) — kills your own command with SIGKILL instead of the game. Verify with `pgrep -af` (shows the actual process args) or check `ps -p <pid>` before killing.
- Don't use `global` incorrectly in GDScript 4 — `global` references an external variable; declaring one uses `var`. Incorrect use (`global _frames` inside a function when `_frames` is declared at module level) causes parse errors.
- Don't use `?:` ternary syntax — GDScript 4 uses `if-else` expressions (`value if condition else other`), not C-style ternary. `quit(ok ? 0 : 1)` fails at parse time; replace with explicit `if ok: ... else: ...` blocks.
- Broken `.tscn` `.gd` references — after renaming/moving scripts (`NpcPeasant.gd` → `NPC.gd`), grep all `.tscn` (`grep -r 'old_name' src/feudal-age/scenes/`) and patch the `ext_resource` path before opening the scene in the editor. A missing script produces "Failed loading resource" and "Cannot set object script" errors.
- Changing a shared gameplay constant or starting-state value (starting stockpile, ration/food constants, establishment grants) breaks existing smoke tests that assert exact numbers (`smoke_building_capacity.gd` hardcodes starting Berries/Mushrooms and per-tick totals). Grep `tests/` for the affected resource names and re-derive every downstream expected number; updating only your new test leaves the suite red.
- `validate_godot.py` false-positives on path templates: a literal like `load("res://data/blueprints/%s.tres" % id)` is reported as "Referenced file does not exist". Build the path by concatenation (`var p: String = "res://data/blueprints/" + id + ".tres"`) and the check passes.
- Before blaming your change for a failing test, run that test on an unmodified tree: `git worktree add /tmp/base origin/master`, run the test there (`godot --path /tmp/base/src/feudal-age ...`), then `git worktree remove --force /tmp/base`. Note that a fresh worktree has no `.godot/` cache, so script-mode autoload/class errors can differ from the main checkout — judge regressions by "fails on both" not by identical error text. Some repo tests (e.g. `test_keyboard_hud`, `smoke_npc_animation`) already fail on master; report them as pre-existing rather than chasing them.
- **One gameplay dimension, one source of truth.** A size/radius authored as a script const AND serialized in the `.tscn` (collision shape radius, mesh radius, ring) drifts the moment someone edits one of them. Keep the const on the script and apply it in `_ready()` to `collision_shape.shape` and the mesh (`CylinderShape3D.radius`, `TorusMesh.inner_radius/outer_radius`), so the scene file holds only placeholder numbers. Sub-resources of an instanced scene are shared between instances — writing the same value from every instance is safe, but per-instance differences need `duplicate()`.
- **`Mesh` has no `material` property — cast.** `visual_mesh.mesh.material` fails to type-check when `mesh` is typed as `Mesh`; only `PrimitiveMesh` declares `material`. Use `if visual_mesh.mesh is PrimitiveMesh: mat = (visual_mesh.mesh as PrimitiveMesh).material`.
- **TDD red step in Godot may be a parse error, not an assertion.** A smoke test that references a const or `class_name` that does not exist yet fails to parse (`Invalid access to property or key 'X'` / `Could not find type`), which still counts as red but looks nothing like `SMOKE: FAIL — ...`. When planning or reporting a staged TDD sequence, say explicitly which red output is expected at each stage (parse error vs assertion), and create new `class_name` scripts before the test that references them. The project gate (`--headless --quit`) does not load `tests/`; run the smoke script directly after every edit.
- **Smoke-assert the requirement, not the literal.** Assert `ZONE_RADIUS >= MIN` and derived invariants (anchor spacing `>= 2 * radius`, prop distance within `[MIN_CLEAR, RADIUS]`, exact prop counts keyed by the domain field that actually determines them — e.g. `zone_node.biome_id` → 49/59/51 — not by instance id) rather than only `const == 24.0` — the requirement survives retuning, a snapshot of a number does not, and a per-id map breaks the moment biomes/placement are procedurally rolled.
- **Replacing hardcoded spawn/boot data with a generator: keep the generator pure and preserve the starter fixture.** Put placement/roll logic in a `RefCounted` with no `EventBus`/`ServiceLocator`/`ZoneAnchor3D` references (carry constraint defaults like min spacing/edge margin as constants and accept them as optional parameters; the wiring node passes the real radius-derived values) so a `--script` smoke test can `load()` and call it directly — and so the validator/compile order never drags autoloads into the test. Keep a fixed exported seed default for reproducible layouts, and overlay the starter/fixture package on id 1 in the wiring layer (`WorldInitializer`) rather than inside the generator, so smoke tests that drive id 1's residents/stockpile keep passing untouched. Write the integration smoke test to assert boot output equals the generator output for the node's exported parameter values — if the old hardcoded layout is still there it fails as red. Before deleting the hand-written list, inventory what the old data furnished OUTSIDE the starter zone: grep `tests/` for every boot fixture they rely on (e.g. a housing-cap check needs a registered resident assigned to a zone other than id 1) and have the generator emit those too (e.g. a `populants` list per manifest) — otherwise every id-1 test stays green and a suite member fails late with "no external populant available".
- **Plan-time inventory before adding a UI state or hotkey.** A new overlay/state touches four things that silently drift: the `UIState` enum + `change_ui_state()` reset/show block, the keybinding table (pick an unused key — inventory `keybindings.tres` AND the player input actions first; both the `.tres` and `KeyBindingSet` defaults carry entries), the contextual-hints state list, and every smoke test that asserts exact hint counts/strings (update those tests in the same plan, TDD-style, not after). Also gate frame-polling input handlers (`KeyboardZoneSelector._process`) on the overlay-open flag so gameplay keys (1-9/Enter/E) cannot leak through while the overlay owns them.
- **Only the integration test should read exported defaults.** Unit/`--script` tests take explicit arbitrary numbers (e.g. `generate(160, 120, 5, 1337)`); the boot integration test reads the node's own `@export` values so retuning a default (doubling area size, changing zone count) never invalidates the unit suite. Any comment claiming "matches the defaults" goes stale on retune — phrase the unit-test comment as "a representative request" instead.
- **Scene `load_steps` after adding a resource: ask the validator, don't do arithmetic.** Adding an `ext_resource` / `sub_resource` to a `.tscn` (e.g. a new UI node's script) makes a hand-incremented `load_steps` wrong — the existing header can already disagree with the ext+sub+1 count, and a plan's "+1" is only a guess. Run `python skills/godot-gdscript/scripts/validate_godot.py <scene>.tscn` and set the header to the exact number it reports (`Fix: load_steps=N`); it exits 1 until you do. New `ext_resource` lines without a `uid` are accepted.
- **Reassigning an existing hotkey to free a key for a new overlay.** Both `data/ui/keybindings.tres` and `KeyBindingSet`'s `@export` defaults carry the mapping; button/panel labels derive from `get_display()` (no label edit needed), but code comments and smoke-test assertions name the literal letter (`# M / Shift+M = foreman`) and must be updated. Grep the action name and the old letter across `scripts/`, `tests/` and `data/` before committing.
- Always validate before claiming — `validate_godot.py` catches format/load-steps errors; `.uid` warnings are normal and don't block. Report `PASS`, exit code, and any warnings honestly — don't invent a clean pass.

## Headless SceneTree (`--script`) smoke / debug patterns

When running `godot --path <proj> --headless --script res://tests/<name>.gd`, autoload globals (`ServiceLocator`, `EventBus`) are NOT available as GDScript identifiers at compile time in the custom `SceneTree`. Load them at runtime from the root:

```gdscript
var service_locator: Node = root.get_node_or_null("ServiceLocator")
var api: Node = service_locator.get_management_service() if service_locator else null
```

Always load project scenes (`GameCoordinator.tscn`, etc.) inside `_process()`, not `_init()` — the autoload registration completes during the first process frame. For deterministic data-layer driving (e.g. establishing a camp, assigning a worker, running ticks), call `_run_data_layer_setup()` after a small frame delay (`_frames_waited >= 5`) and stop the GC's real-time timer (`get_children()` loop finding `Timer`) before issuing ticks manually.

When a smoke test asserts resource production growth, read the current allocation model FIRST (read `get_total_job_slots()` / `_resolve_workforce_allocation()` before writing allocation-dependent assertions — it is gameplay-driven and has changed before). Assignment is driven solely by the player's targets (`zone.manual_job_postings`); completed buildings never auto-grab workers, and every free worker (total minus all targets) acts as a builder while construction is open. A stalled stockpile usually means all workers are target-locked (nothing free to build/gather), not broken production code. Assert production growth with explicit targets set and room to spare, assert construction gathering with targets zeroed, and sequence smoke assertions to mirror the player flow rather than asserting everything after one setup burst.

Always validate smoke scripts (`tests/smoke_slice.gd`) and repro instruments (`tests/debug_populants.gd`, `tests/debug_step.gd`) with `python ./skills/godot-gdscript/scripts/validate_godot.py <file>`. Keep debug scripts in-tree (`tests/debug_invest_*.gd`) rather than deleting them — they are the reproducible evidence for any future registration or tick-economy bug.

See `references/headless-smoke.md` for the full smoke-test recipe (data-layer seeding, tick loop, assertions, exit 0/1). See `references/building-blueprints.md` for the building blueprint/scene convention and the per-layer checklist for adding a job type or production chain.
Smoke scripts must not reference autoload-dependent `class_name` scripts as identifiers (`child is ZoneAnchor3D`, `ZoneAnchor3D.ZONE_RADIUS`) — `--script` compiles the test before autoloads exist and fails with `Compile Error: Identifier not found: EventBus`. Load the script at runtime, compare `child.get_script()`, and read constants via `get_script_constant_map()`.

See `references/headless-smoke.md` for the full smoke-test recipe (data-layer seeding, tick loop, world-structure/prop/material assertions, exit 0/1).

For visual acceptance, render screenshots from a temporary windowed SceneTree script (camera + `root.get_texture().get_image().save_png()`); recipe, 2D/Control overlay variant and pixel-sampling fallback are in `references/visual-verification.md`.

## Validation Checks Reference (validate_godot.py)
- Ensures `format=3` (Godot 4).
- Matches `load_steps` to resource count.
- Verifies all `ExtResource`/`SubResource` IDs.
- Blocks GDScript keywords in TSCN/TRES files.
- Enforces strict typing and return arrows `->` in GDScript.
- Blocks Godot 3 patterns (`yield`, `connect("string")`).
- **Errors** on `get_node("string/path")` inside `.gd` (use `$Path`, `@onready`, or typed refs) and on any `res://...` literal in the checked file whose target does not exist on disk; **warns** (not fails) on untyped `var x =` and `func` without `->`. So code written in a plan must use typed locals/returns and existing `res://` paths to pass at exit 0.
- The validator does not parse `.gdshader` or docs (`.md`); skip it for those and use a `ls`/`grep` existence check instead.
- Script location: `skills/godot-gdscript/scripts/validate_godot.py` (repo `skills/` dir, symlinked into the gamedev profile's skills).
