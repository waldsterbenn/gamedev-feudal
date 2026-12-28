# Visual verification of a Godot scene (rendered screenshots, no manual play)

Headless smoke tests prove structure, materials and counts — they cannot prove
that trees are textured, grounded, or the right size. When the acceptance
criterion is visual, render screenshots from a temporary windowed `SceneTree`
script and inspect them.

## Recipe

1. Write a temporary script in the project, e.g. `src/feudal-age/tests/_photo_zones.gd`.
2. Run it **without `--headless`** (needs a display: `DISPLAY`/`WAYLAND_DISPLAY`
   are set on the desktop; a window opens briefly). Always wrap in `timeout`.
3. Instantiate the main scene (`GameCoordinator.tscn`), wait `>= 5` frames for
   `_ready()` chains, add a `Camera3D`, `make_current()`, then pose it per shot.
4. Save the frame after `>= 2` frames of camera pose and inspect with vision.
5. Delete the script (and its `.uid`) afterwards; do not commit it.

```gdscript
extends SceneTree

var _gc: Node = null
var _frame: int = 0
var _camera: Camera3D = null
var _targets: Array = []
var _shot_index: int = 0

func _process(_delta: float) -> bool:
    if _gc == null:
        _gc = (load("res://scenes/gamecoordinator/GameCoordinator.tscn") as PackedScene).instantiate()
        root.add_child(_gc)
        return false
    _frame += 1
    if _frame == 5:
        var container: Node = _gc.get_node("WorldSimulation/ZoneContainer")
        for child in container.get_children():
            if child.get("collision_shape") != null:
                child.toggle_management_view(true)   # show selection rings in the shot
        _camera = Camera3D.new()
        _camera.fov = 60.0
        root.add_child(_camera)
        _camera.make_current()
        for zone_id in [1, 2, 3]:
            for c in container.get_children():
                if int(c.get("coordinator_id")) == zone_id:
                    _targets.append({"id": zone_id, "pos": c.global_position})
        return false
    if _frame > 5 and _shot_index < _targets.size():
        var shot: Dictionary = _targets[_shot_index]
        var target: Vector3 = shot["pos"]
        _camera.position = target + Vector3(0.0, 40.0, 44.0)   # high oblique clears hills
        _camera.look_at(target + Vector3(0.0, 2.0, 0.0), Vector3.UP)
        if _frame % 8 == 0:
            var img: Image = root.get_texture().get_image()
            img.save_png("/abs/path/scratch/zone_%d.png" % int(shot["id"]))
            print("PHOTO saved zone %d" % int(shot["id"]))
            _shot_index += 1
        return false
    if _frame > 5 and _shot_index >= _targets.size():
        quit(0)
        return true
    return false
```

```bash
timeout 150 godot --path src/feudal-age --script res://tests/_photo_zones.gd 2>&1 | grep PHOTO; echo "exit=$?"
```

Expected: one `PHOTO saved` line per target, `exit=0`, PNGs written to the
scratch dir. Then read them with vision (`vision_analyze`) and check the
acceptance items (textured? grounded? correct scale? no grey alpha cards?).

## 2D / Control overlays (no camera)

For CanvasLayer UI (map overlays, panels drawn in `_draw()`), skip the `Camera3D`; boot the GC, emit the UI signals that open the overlay, wait a couple of frames so `queue_redraw()` lands, then save `root.get_texture().get_image()`:

```gdscript
if _frame == 6:
    var bus: Node = root.get_node("EventBus")
    bus.ui.management_mode_changed.emit(true)
    bus.ui.map_view_toggled.emit(true)
    return false
if _frame == 10:
    root.get_texture().get_image().save_png("/abs/path/scratch/map_view.png")
    print("PHOTO saved map")
    quit(0)
    return true
```

### Verify drawn pixels programmatically when vision is unavailable

`_draw()` output is invisible to the node tree; instead of eyeballing the PNG, count pixels near the expected colours with PIL (subsample with step 2-3 for speed, allow a tolerance for anti-aliasing):

- Panel/map backgrounds match their literal constants (e.g. `Color(0.08, 0.12, 0.08)` → ~`(20, 31, 20)`).
- **Alpha-blended fills must be composited by hand**: a disc drawn `draw_circle(center, r, Color(c.r, c.g, c.b, 0.35))` over the map bg lands near `0.35 * c + 0.65 * bg` — search near that blend, not near `c`.
- A selection/accent ring or text produces rare colours (gold ring, outline) → check count > 0.
- The top-N most-common colours (Counter over the subsampled grid) quickly show whether the panel and discs rendered at all; a missing disc colour means a layout/marker bug, not a screenshot problem.

## Pitfalls

- **Early-exit guard.** Exit only when `_frame > 5 and _shot_index >= _targets.size()`.
  Without the `_frame > 5` guard an empty target list makes `0 >= 0` true on
  frame 1 and the script quits before the world exists (no error, no images).
- **Camera inside a hill gives a brown/green blur** with the HUD still on top.
  Use a high oblique (`target + (0, 40, 44)`), not a low shot; if a zone's
  terrain is tall, raise the camera rather than changing the target.
- **Screenshot size is the window/viewport size, not `--resolution`.** The
  captured PNG can be portrait or larger than requested; judge content, not
  pixels. Position by world coordinates, not pixel assumptions.
- **A windowed run re-imports textures** with `vram_texture = true`
  (s3tc/bptc) and rewrites the new assets' `.import` files plus generates
  missing `.uid` files. Commit those updates; don't revert them.
- **`--headless` cannot do this** (dummy renderer, no image). `get_viewport()
  .get_texture().get_image()` returns nothing useful there.
- Screenshots include UI (`Tab = Management mode`, message log) and actors;
  ignore those when judging the scattered props.
