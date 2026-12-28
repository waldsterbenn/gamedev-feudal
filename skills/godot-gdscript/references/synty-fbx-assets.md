# Synty / POLYGON FBX structure and material recovery

How Synty pack models import into Godot and how to get their textures back without
guessing. Read this before wiring any new Synty asset class into a scene.

## Two pack families, two material strategies

| Family | Model | Material |
|--------|-------|----------|
| Vikings, Adventure, Knights | one mesh per FBX, single atlas | one opaque `StandardMaterial3D` on `Texture_01.png` (`albedo_texture`) |
| Nature Biomes (Meadow/Forest) | multi-LOD tree meshes + branch-card meshes | per-material textures, two-texture foliage shader, alpha-scissor branch cards |

Don't assume the Nature family works like the Vikings atlas — check the pack's
`MaterialList_*.txt` first (it lists prefab → mesh → slot names).

## Inspect a pack FBX in a scratch Godot project (never the repo)

Keeps `.godot/` and `.import` churn out of the game project and needs no editor:

```bash
S=~/.hermes/profiles/gamedev/cache/scratch/probe_pack
rm -rf "$S" && mkdir -p "$S" && cd "$S"
printf 'config_version=5\n[application]\nconfig/name="probe"\nconfig/features=PackedStringArray("4.7")\n' > project.godot
cp /path/to/pack/SM_Env_Tree_Birch_01.fbx .
godot --headless --path "$S" --import
godot --headless --path "$S" --script res://probe.gd
```

Probe script (prints the things that decide the integration):

```gdscript
extends SceneTree

func _process(_delta: float) -> bool:
	for path in ["res://SM_Env_Tree_Birch_01.fbx"]:
		var root: Node = (load(path) as PackedScene).instantiate()
		root.visible = false
		_walk(root)
		root.free()
	quit(0)
	return true

func _walk(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var mats: Array = []
		for i in mi.mesh.get_surface_count():
			var m: Material = mi.mesh.surface_get_material(i)
			mats.append(m.resource_name if m != null else "<none>")
		var arr := mi.mesh.surface_get_arrays(0)
		var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		var gb := {}
		for c in cols:
			var key := "%.1f,%.1f" % [c.g, c.b]
			gb[key] = gb.get(key, 0) + 1
		var b := mi.mesh.get_aabb()
		print("%s surfaces=%d mats=%s verts=%d gb=%s aabb=%.2f x %.2f x %.2f y_min=%.2f" % [
			node.name, mi.mesh.get_surface_count(), str(mats), arr[Mesh.ARRAY_VERTEX].size(), str(gb),
			b.size.x, b.size.y, b.size.z, b.position.y])
	for child in node.get_children():
		_walk(child)
```

What this revealed for Nature Biomes trees (the pattern to expect):

- **One FBX = 7 sibling `MeshInstance3D`**, one per LOD: `…_LOD0.._LOD3` and
  `…_Branches_LOD0.._Branches_LOD2` under a wrapper Node3D. **All are visible by
  default** → the scene shows every LOD stacked. Hide by node name: keep
  `ends_with("_LOD0")` (plus `Branches_LOD0`), hide everything containing `_LOD`
  that is not `_LOD0`. Node names, not surface/material names, identify them.
- **Imported material names are useless** (`lambert2051`), so per-surface
  material mapping must key off the node name (`to_lower().contains("branches")`).
- **Vertex color encodes the texture switch.** Body mesh colors are `(r, g, b)` with
  b ∈ {0, 1}: blue = 1 marks leaf cards, blue = 0 marks bark; r/g are wind weights.
  Branch-card meshes carry only r (alpha cards are separate meshes).
- **Mixing two textures needs a small shader** (no `StandardMaterial3D` can do it):

  ```glsl
  shader_type spatial;
  render_mode cull_disabled;
  uniform sampler2D leaf_texture : source_color, filter_linear_mipmap, repeat_enable;
  uniform sampler2D trunk_texture : source_color, filter_linear_mipmap, repeat_enable;
  void fragment() {
  	vec3 leaf_color = texture(leaf_texture, UV).rgb;
  	vec3 trunk_color = texture(trunk_texture, UV).rgb;
  	ALBEDO = mix(trunk_color, leaf_color, COLOR.b);
  	ROUGHNESS = 0.9;
  }
  ```

  `COLOR` in the fragment is the interpolated vertex color. Leaf patches are
  opaque (the leaf cards are real geometry); only the `Branches` textures carry
  alpha → `StandardMaterial3D` with `transparency = 1` (alpha scissor),
  `cull_mode = 2` (disabled).
- **Sizes are in metres and inconsistent across packs.** Vikings pine ≈ 3.6 m;
  Nature birch ≈ 10.2 m tall (AABB bottom −1.0 m) and meadow tree ≈ 14.9 m tall,
  ~17 m wide (AABB bottom −2.1 m). Nature trees need a small scale range
  (0.25–0.65) plus a lift (`y_offset` × scale) so the trunk base sits on the
  terrain. `y_min < 0` means the origin is above the trunk base.
- **Triangles:** Nature meadow tree LOD0 ≈ 22k tris, birch ≈ 10k. Budget counts.

## Recover material→texture pairing from the Unity `.unitypackage`

When the pack's `MaterialList_*.txt` only gives slot names, the `.unitypackage`
(a gzip tar of `<guid>/asset` + `<guid>/pathname`) holds the real `.mat` files:

```bash
S=~/.hermes/profiles/gamedev/cache/scratch/pack_unity && mkdir -p "$S"
P=/path/to/Pack_Unity_2022_3.unitypackage
# 1. every pathname file tells you guid -> source path
tar xzf "$P" -C "$S" --wildcards '*/pathname'
# 2. find the material's guid dir
for f in $(grep -rl "Materials/Plants" "$S" --include=pathname); do
  echo "$(basename $(dirname $f)) $(cat $f)"; done | grep -E "Branches_01|Tree_Birch"
# 3. extract only that asset and read its texture guids
D=3ce12560278c75e42884a88304fe7223   # guid dir from step 2
tar xzf "$P" -C "$S" --wildcards "$D/asset"
grep -B2 'm_Texture: {fileID: 2800000' "$S/$D/asset" | grep -E '^    - _|m_Texture'
# 4. resolve each texture guid via its pathname file
cat "$S/<texture_guid>/pathname"
```

The `.mat` YAML names the slots: `_Leaf_Texture`, `_Trunk_Texture` (foliage),
plus `_AlphaClip: 1`, `_Cull: 0`. Resolving those two guids gives the exact
texture pair for each tree material — don't guess from filenames.

## Copying pack textures into the project

- Convert 1024/2048 TGA atlases to PNG — identical import, far smaller:
  `magick "$SRC/Branches_01.tga" "$DST/Branches_01.png"` (4 MB → 64–420 KB).
- After copying FBX/PNG, run `godot --headless --path src/feudal-age --import`
  once; commit the generated `.import`/`.uid` files alongside.
- `.gdshader` files are not checked by `validate_godot.py`; the headless boot
  gate (`--headless --quit`) is what catches shader compile errors.

## Pitfall checklist

- Hiding extra LOD nodes keeps them in memory — Unity/Godot pack trees ship all
  LODs in one FBX; count nodes, not just visible triangles.
- `_LOD` substring test must exempt `_LOD0` or you hide the mesh you wanted.
- Mapping material by surface name fails on FBX imports (`lambertNNNN`); map by
  node name and assert one visible mesh + at least one surface override in smoke.
- The vertex-color mask channel is inferred from probing, not from a rendered
  frame — say so when handing off, and include a manual check (flip `COLOR.b` if
  the trees render all-bark/all-leaf).
