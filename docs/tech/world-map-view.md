# World Map View

- Toggle: `M` in management mode (`data/ui/keybindings.tres` → `map_view`; the
  foreman shortcut moved from `M` to `O` to free the key). `KeyboardZoneSelector`
  emits `EventBus.ui.map_view_toggled(is_open)` and gates all other management
  keys while the map is open.
- `UICoordinator` adds `UIState.MAP_VIEW`; `map_view_toggled(true)` →
  `open_zone_map()` (passes all `zone_anchors` and
  `WorldInitializer.area_width/area_height` to the map), `map_view_toggled(false)`
  / Esc / leaving management mode → `close_menus()`.
- `scripts/ui/zone_map_view.gd` (`ZoneMapView`, a `Control` child of
  `UICoordinator`, drawn entirely in `_draw()`) projects the play area XZ
  rectangle linearly into a fitted 4:3 map rect:
  `zone disc centre = map_rect.position + (x/area_w, z/area_h) * map_rect.size`,
  disc radius = `ZONE_RADIUS / area_w * map_rect.size.x`. Disc colours: forest
  green, meadow olive, fen teal; the selected zone gets a gold ring; each disc
  shows the zone name (two lines) and `#id`. A biome legend sits under the map.
- Side panel (`get_info_lines()`) lists the selected zone's data from its
  `ZoneNode`: name, biome, tier, residents, buildings,
  Timber/Berries/Mushrooms stock, per-resource fertility, canopy %, status
  (Stable / Food: N days left / FAMINE). Read-only view — the map never mutates
  game state.
- Input while open: click a disc or press `1-9` (zone-id order) to select;
  `Enter` opens the normal zone inspection for the selected zone; Esc closes
  the map. Data refreshes on `EventBus.day_ticked` (redraw while visible).
- Tests: `tests/smoke_zone_map_core.gd` (projection, marker records, picking,
  selection, info lines), `tests/smoke_zone_map_ui.gd` (boot wiring, 5 markers,
  inspect, close on leaving management), `tests/smoke_contextual_hints.gd`
  (hint states incl. MAP_VIEW).
