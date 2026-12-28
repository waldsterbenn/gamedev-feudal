shader_type spatial;
render_mode cull_disabled;

// Synty Nature-Biomes tree mesh: one surface, two textures. The body mesh
// carries vertex colors where blue masks the leaf cards (blue = 1) from bark
// (blue = 0); red/green are wind weights and are unused here.
uniform sampler2D leaf_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D trunk_texture : source_color, filter_linear_mipmap, repeat_enable;

void fragment() {
	vec3 leaf_color = texture(leaf_texture, UV).rgb;
	vec3 trunk_color = texture(trunk_texture, UV).rgb;
	ALBEDO = mix(trunk_color, leaf_color, COLOR.b);
	ROUGHNESS = 0.9;
}
