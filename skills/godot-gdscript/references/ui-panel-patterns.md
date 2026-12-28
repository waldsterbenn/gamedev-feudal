# UI panel patterns (Godot 4.7) — lessons from the ledger-sheet redesign

Concrete pitfalls hit while rebuilding `ZoneInspectionMenu` as a scrolling ledger panel.

## Buttons: `icon` has no size cap
`Button.icon` draws the texture at its native import size; Godot 4.7's `Button` has no
`icon_max_width` property (only `icon`, `icon_alignment`, `vertical_icon_alignment`,
`expand_icon`). An SVG imported at 48 px therefore renders 48 px inside a 20 px button and
inflates the row. For pixel control, author buttons with text only and add a child
`TextureRect` named `Icon` anchored inside the button:

- left icon: `anchor_top/bottom = 0.5`, `offset_left = pad`, offsets width `size`,
  `mouse_filter = 2`, `stretch_mode = 5` (`KEEP_ASPECT_CENTERED`); the button's stylebox
  needs `content_margin_left = pad + size + gap` so centered text clears the icon.
- centered icon (icon-only button, e.g. close): anchor all four to 0.5 and offset ±size/2.
- right icon (details chevron): `anchor_left/right = 1.0`, offsets `-pad-size .. -pad`,
  stylebox `content_margin_right = pad + size + gap`.

Set the icon tint from script via `button.find_child("Icon", true, false).modulate`
(disabled / ON-OFF states have no theme colour hook for a child node).

## Templates: a PanelContainer stacks all children
A `PanelContainer` fits every direct child to the same rect. A row template built as
`PanelContainer > Tile, Texts, Stepper` renders all three on top of each other. Wrap the
row content in a single `HBoxContainer` (`Box`) child. An overlay `Button` for row clicks
is the one case where a second direct child is wanted (it must be added last so it draws
above the content; set `mouse_filter = 2` on the content containers).

## Cloned rows: `find_child`, not `get_node` literals
Validator flags `get_node("Literal/Path")` inside `.gd`. After `template.duplicate()` use
`row.find_child("Name", true, false) as Label` (owned = false, because duplicates have no
scene owner). Give cloned rows explicit names (`Job_<key>`, `Blueprint_<i>`, `Progress_<i>`)
so scripts/tests can locate them; unique-name-in-owner (`%Foo`) cannot be used inside a
duplicated template.

## Styleboxes from the scene
To re-colour a chip or swap a selected style without hard-coding colours in script, read
the stylebox back from a node that carries it:

- template row: `template.get_theme_stylebox("panel")` (the default), plus a hidden
  `SelectedProbe` PanelContainer holding the selected variant; swap with
  `row.add_theme_stylebox_override("panel", style)`.
- duplicate once per row before mutating (`(bar.get_theme_stylebox("fill") as StyleBoxFlat).duplicate()`),
  otherwise every row shares the same StyleBox resource.

## Scroll behaviour
- `ScrollContainer` min height is 0, so it will shrink inside a full-height anchored panel
  and scroll instead of growing the panel — that is the fix for "panel grows off-screen".
- Detaching children (`remove_child` + `queue_free`) resets `scroll_vertical`. Save the
  offset before rebuilding a list and restore it after re-adding rows.
- Never rebuild rows on a refresh; update labels/bars in place. Rebuild only when the
  row set's signature (names/count) changes, then restore scroll.
- Mirrored stepper rows should display the API's posted `target`, not the tick-resolved
  `assigned` count: `adjust_job_target` updates the target immediately and assignment
  settles on the next day tick, so an assigned-based label gives no feedback until then.

## Cursor contract for management overlays
Rule: the mouse is VISIBLE whenever the management overlay, the inspection panel or the world
map is on screen; CAPTURED only in plain play.

- Only the management-mode toggle (`management_mode_controller`) sets `MOUSE_MODE_CAPTURED`.
  A UI-state helper (`UICoordinator._apply_mouse_mode()`) should only ever force
  `MOUSE_MODE_VISIBLE` when `management_active or current_ui_state != HUD_ONLY` — never capture.
- Exiting management mode (Tab) while a panel/map is open must close that overlay through the
  decoupled signals (`EventBus.ui.zone_deselected.emit()` for INSPECTING_NODE,
  `map_view_toggled.emit(false)` for MAP_VIEW) *before* the toggle captures the mouse. A direct
  `close_menus()` skips `ContextualKeyHints`' reset because it ignores `management_mode_changed`
  while its own state is INSPECTING_NODE.
- Panels/maps opened while management mode is already off (direct calls, tests) still need the
  cursor, which is why the state helper forces VISIBLE on every `change_ui_state()`.
- Buttons built with `focus_mode = 0` let Tab reach `_unhandled_input` and toggle management mode,
  so a Tab press with the panel open closes the panel — keep that exit path clean (above).

Probe it with injected keys in a windowed run: `--headless` has no renderer and its dummy window
is 64x64, so neither mouse state nor layout sizes are meaningful there.

```gdscript
func _tap(code: Key) -> void:            # press now, release on the next frame
	var ev: InputEventKey = InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	Input.parse_input_event(ev)

# after each step print Input.mouse_mode (0 visible, 1 hidden, 2 captured),
# UICoordinator.current_ui_state, panel.visible and map.visible:
#   start -> Tab -> inspect_zone(1) -> Tab -> Tab -> M -> Tab -> Tab -> panel -> M
```

Expected: `mouse_mode = 0` for management-on, panel-open and map-open; `2` only right after the
Tab that closed the overlay. A captured cursor with a visible panel is the bug this probes for.

## Before disabling a button, read what the action actually does
`ManagementAPI.order_building()` states it in its own body — orders are allowed ANYTIME: it
pays what is in stock, queues the building, and builders gather the shortfall. A panel that
disabled Order when `timber < cost` hid the core loop and was reported as a bug by the user.
Check the action's implementation (partial payment, queued requirements, auto-assignment)
before binding `disabled` to an affordability precondition. Keep the button enabled and put the
gap in the cost chip (red) + a tooltip that says what happens ("Missing N timber — builders will
gather it"). Only disable when the action genuinely cannot run (no blueprints, wrong tier), and
then the tooltip must say why.

## Visual QA harness (windowed, fixed resolution)
The OS window size in `--script` mode is not reliable (tiling WMs override it), and
`--headless` has no renderer. Mount the UI scene in a fixed `SubViewport` (1152x648 is
the project's logical floor given only `stretch/mode=canvas_items` + `expand`), wait a
few frames, and save `subviewport.get_texture().get_image().save_png(path)`. Keep the
harness in the scratch directory so it does not enter the repo.

## Click-to-freelook cameras steal the cursor from UI clicks
A third-person camera controller often captures the mouse on *any* mouse button press
inside `_input()` (e.g. the vendored `addons/3d_controls_toolkit/ThirdPersonControler3D.gd`:
`if Handle_Mouse_Capture and event is InputEventMouseButton: Input.mouse_mode = CAPTURED`).
`_input` runs before GUI input, so clicking a panel row captures the cursor even while the
panel is visible and the mouse is "supposed" to be free — then the next key press that
re-enters the UI state makes it visible again ("mouse keeps disappearing").

Do not rely on `Input.mouse_mode` alone. Put the camera controller in a group
(`groups=["freelook_controllers"]` in its scene) and, from the UI coordinator's single
mouse-mode function, toggle its exported capture flag while any UI owns the mouse:

```gdscript
for controller in get_tree().get_nodes_in_group(FREELOOK_GROUP):
    if controller.get("Handle_Mouse_Capture") != null:
        controller.set("Handle_Mouse_Capture", not ui_owns_mouse)
```

The addon's motion handler already gates on `Input.mouse_mode == CAPTURED`, so suppressing
the capture also stops the camera rotation. Re-enable it when returning to normal play.
