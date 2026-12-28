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
- Each manifest is `{id, name, pos, biome, fertilities, populants}`: ids are
  `1..N`; biome is rolled from `forest` / `meadow` / `fen`; fertilities are
  rolled per resource within per-biome ranges; names combine word lists and are
  de-duplicated; `populants` is a fixed list (one forager + one unskilled
  resident) so every zone is inhabited at boot.
- `scripts/world/WorldInitializer.gd` exposes `@export` parameters `area_width`
  (default 320), `area_height` (default 240), `zone_count` (default 5) and
  `generation_seed` (default 1337). Zone id 1 always gets the fixed starter
  package (forest biome, fixed fertility, stockpile, 2 residents incl. a
  woodcutter) so a fresh game is playable; all other zones use the generated
  biome/fertility and the generator's default residents.
- Tests: `tests/smoke_zone_generator.gd` (unit: bounds, spacing, determinism,
  parametrisation, infeasible guard), `tests/smoke_zone_layout.gd` (boot builds
  anchors matching the generator and the starter package).
