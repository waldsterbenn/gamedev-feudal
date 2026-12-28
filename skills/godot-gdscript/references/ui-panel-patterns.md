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

## Visual QA harness (windowed, fixed resolution)
The OS window size in `--script` mode is not reliable (tiling WMs override it), and
`--headless` has no renderer. Mount the UI scene in a fixed `SubViewport` (1152x648 is
the project's logical floor given only `stretch/mode=canvas_items` + `expand`), wait a
few frames, and save `subviewport.get_texture().get_image().save_png(path)`. Keep the
harness in the scratch directory so it does not enter the repo.
