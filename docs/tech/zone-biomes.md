# Zone Extents & Biomes

## Zone extents
- `ZoneAnchor3D.ZONE_RADIUS = 24.0` m — applied in `_ready()` to the Area3D
  `CylinderShape3D` and to the selection ring (`TorusMesh`, `RING_THICKNESS` wide).
- `ZoneAnchor3D.BUILDING_RING_RADIUS = 14.0` m, `BUILDING_SLOTS = 8` — buildings
  sit on this ring; biome props start at 17 m.
- Zones must be at least `2 * ZONE_RADIUS` apart; `tests/smoke_zone_biomes.gd`
  and `tests/smoke_zone_layout.gd` assert this. Zone positions are generated
  procedurally at boot — see `docs/tech/zone-generation.md`.

## Biomes
- Ids and scatter entries live in `scripts/world/BiomeLibrary.gd` (`BIOMES`):
  `forest` (Vikings pines), `meadow` (Nature meadow tree + birch), `fen`
  (birch); unknown ids fall back to `meadow`.
- `ZoneNode.biome_id` carries the id per zone; `WorldInitializer.gd` sets it.
- `ZoneAnchor3D.initialize()` creates a child `ZoneBiomeDecorator` named
  `Biome` scattering props between 17 m and 23 m from the anchor, seeded by
  zone id (deterministic). Props are decoration only: no collision, no link to
  `canopy_density`.

## Vegetation assets and materials
- Pines, rocks, grass: Vikings atlas `EnvironmentMaterial.tres` (`Texture_01.png`).
- `SM_Env_Tree_Birch_01.fbx` / `SM_Env_Tree_Meadow_01.fbx` come from the
  Nature Biomes pack (`assets/Synthy/SynthyNatureBiomesMeadowForestPackage/.../
  Meadow_Source_Files/`), with their textures in `assets/textures/nature/`.
  Each FBX imports every LOD as a sibling mesh; the decorator keeps only
  `_LOD0` and hides the rest.
- Tree body meshes use `foliage_tree.gdshader` (leaf vs trunk chosen by vertex
  color blue); `Branches` meshes use alpha-scissor materials. Material sets are
  mapped per asset in `ZoneBiomeDecorator.MATERIAL_SETS`.
