shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

// Solmara — Coastal Palm Frond Shader (Godot 4.8 Forward+)
// Wind-driven frond sway & leaflet tip flutter anchored cleanly at the crown root,
// natural palm chlorophyll variation, wet glossy rain sheen, and warm sunset
// subsurface BACKLIGHT translucency.

global uniform float solmara_wind;
global uniform float solmara_wetness;
global uniform float solmara_rain;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;

uniform float alpha_scissor_threshold : hint_range(0.0, 1.0) = 0.45;
uniform vec3 tint_color : source_color = vec3(0.92, 1.0, 0.84);
uniform vec3 tip_tint : source_color = vec3(1.06, 1.02, 0.82);
uniform vec3 backlight_color : source_color = vec3(0.32, 0.42, 0.14);
uniform float normal_scale : hint_range(0.0, 2.0) = 0.9;
uniform float sway_strength : hint_range(0.0, 2.5) = 1.0;
uniform float flutter_strength : hint_range(0.0, 2.5) = 1.0;
uniform bool invert_uv_y = false;

varying float v_frond_t;
varying float v_palm_hash;

float hash21(vec2 p) {
	vec2 q = fract(p * vec2(127.1, 311.7));
	q += dot(q, q + 34.53);
	return fract(q.x * q.y);
}

void vertex() {
	float frond_t = clamp(invert_uv_y ? (1.0 - UV.y) : UV.y, 0.0, 1.0);
	v_frond_t = frond_t;

	vec3 obj_origin = MODEL_MATRIX[3].xyz;
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_palm_hash = hash21(floor(obj_origin.xz * 0.65) + vec2(3.1, 7.4));

	float wind = clamp(solmara_wind, 0.0, 1.3);
	float phase = dot(obj_origin.xz, vec2(0.43, 0.29)) + dot(world_pos.xz, vec2(0.18, -0.22));

	// Slow coastal gust envelope + rhythmic tropical breeze
	float gust = 0.72 + 0.28 * sin(TIME * 0.68 + obj_origin.z * 0.08 + obj_origin.x * 0.06);
	float eff_wind = (0.18 + wind * 0.95) * gust;

	// Root (frond_t = 0) stays locked to crown; tip (frond_t = 1) sways gracefully
	float tip_w = pow(frond_t, 1.65);
	float edge_w = abs(UV.x - 0.5) * 2.0;

	// Primary rolling coastal frond sway (predominantly shoreward/along boulevard)
	float sway_a = sin(TIME * (1.35 + wind * 1.15) + phase);
	float sway_b = cos(TIME * (0.92 + wind * 0.75) + phase * 1.37);
	vec3 world_offset = vec3(
		(sway_a * 0.24 - eff_wind * 0.14) * eff_wind,
		(sway_b * 0.14 - abs(sway_a) * 0.05) * eff_wind,
		(sway_b * 0.18 + eff_wind * 0.08) * eff_wind
	) * tip_w * sway_strength;

	// Secondary high-frequency leaflet flutter along frond edges & tips
	float flut_phase = TIME * (4.4 + wind * 4.8) + dot(world_pos, vec3(2.3, 1.7, 2.9));
	float flut = sin(flut_phase) * cos(flut_phase * 0.63 + 1.4);
	world_offset += vec3(0.025, 0.065, 0.030) * flut * (0.35 + edge_w * 0.65) * tip_w * eff_wind * flutter_strength;

	// Apply world-space offset converted cleanly to object space
	vec3 local_offset = (inverse(MODEL_MATRIX) * vec4(world_offset, 0.0)).xyz;
	VERTEX += local_offset;
}

void fragment() {
	vec4 tex_col = texture(albedo_tex, UV);
	ALPHA = tex_col.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor_threshold;

	// Natural per-palm chlorophyll variation & sun-kissed frond tips
	vec3 palm_var = mix(vec3(0.86, 0.95, 0.80), vec3(1.06, 1.04, 0.90), v_palm_hash);
	vec3 tip_grad = mix(tint_color, tip_tint, smoothstep(0.35, 1.0, v_frond_t) * 0.55);
	vec3 base_albedo = tex_col.rgb * COLOR.rgb * tip_grad * palm_var;

	// Wet tropical foliage darkens slightly and develops crisp glossy sheen
	float wet = clamp(solmara_wetness + solmara_rain * 0.25, 0.0, 1.0);
	ALBEDO = base_albedo * mix(1.0, 0.74, wet);
	ROUGHNESS = mix(0.50, 0.15, wet);
	METALLIC = 0.0;
	SPECULAR = mix(0.45, 0.74, wet);

	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_scale;

	// Warm sunset subsurface glow shining through coastal palm fronds
	BACKLIGHT = backlight_color * mix(1.0, 0.78, wet);
}
