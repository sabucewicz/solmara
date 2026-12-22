shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Solmara — Coastal Art Deco Stucco & Plaster Shader (Godot 4.8 Forward+)
// Supports Poly Haven 2K plaster PBR maps, pastel architectural tinting,
// height-based coastal moisture/grime grounding near sidewalk (y < 1.2m),
// subtle salt/plaster weathering, and rain-damp facade sheen.

global uniform float solmara_wetness;
global uniform float solmara_rain;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec4 base_tint : source_color = vec4(0.97, 0.91, 0.84, 1.0);
uniform vec2 uv_scale = vec2(0.32, 0.32);
uniform float normal_scale : hint_range(0.0, 2.5) = 1.55;
uniform float weathering_strength : hint_range(0.0, 1.5) = 0.72;
uniform float base_grime_height : hint_range(0.2, 3.0) = 1.25;
uniform vec3 grime_color : source_color = vec3(0.30, 0.28, 0.25);

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash21_int(ivec2 p) {
	uvec2 q = uvec2(p) * uvec2(1597334677u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334677u;
	n = (n ^ (n >> 16u)) * 2246822519u;
	return float(n & 0x00FFFFFFu) / 16777216.0;
}

float value_noise(vec2 p) {
	vec2 fl = floor(p);
	ivec2 i = ivec2(fl);
	vec2 f = p - fl;
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21_int(i), hash21_int(i + ivec2(1, 0)), u.x),
		mix(hash21_int(i + ivec2(0, 1)), hash21_int(i + ivec2(1, 1)), u.x),
		u.y
	);
}

float fbm3(vec2 p) {
	vec2 q = p;
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		v += a * value_noise(q);
		q = q * 2.06 + vec2(7.3, 19.1);
		a *= 0.5;
	}
	return v;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 sample_uv = UV * uv_scale;

	vec3 base_albedo = texture(albedo_tex, sample_uv).rgb * base_tint.rgb;
	vec3 tex_normal = texture(normal_tex, sample_uv).rgb;
	float base_rough = clamp(texture(roughness_tex, sample_uv).g, 0.35, 1.0);

	// World-space planar coordinates for seamless weathering & streaks across facade walls
	float horiz_coord = (abs(v_world_normal.x) > abs(v_world_normal.z)) ? v_world_pos.z : v_world_pos.x;
	vec2 wall_p = vec2(horiz_coord, v_world_pos.y);

	// Multi-scale plaster humidity patina + fine tactile hand-troweled stucco stipple
	float macro_patina = fbm3(wall_p * 0.26 + vec2(4.1, -2.7));
	float mid_plaster = fbm3(wall_p * 1.65 - vec2(8.3, 5.2));
	float micro_stipple = value_noise(wall_p * 18.0 + vec2(2.7, 11.4));
	base_albedo *= mix(1.0 - 0.10 * weathering_strength, 1.0 + 0.06 * weathering_strength, macro_patina);
	base_albedo *= mix(0.95, 1.04, mid_plaster * 0.6 + micro_stipple * 0.4);

	// Height-based coastal grime & sidewalk splashback near bottom of walls (y < 1.25m)
	float grime_noise = fbm3(vec2(horiz_coord * 1.15, v_world_pos.y * 0.65));
	float dynamic_h = base_grime_height * mix(0.62, 1.24, grime_noise);
	float grime_mask = (1.0 - smoothstep(0.05, dynamic_h, v_world_pos.y))
		* clamp(weathering_strength, 0.0, 1.0);

	// Vertical rain runoff streaks + subtle horizontal ledge/cornice moisture banding
	float streak_n = fbm3(vec2(horiz_coord * 3.1, v_world_pos.y * 0.28));
	float fine_drip = value_noise(vec2(horiz_coord * 8.5, v_world_pos.y * 0.55));
	float ledge_band = smoothstep(0.62, 0.96, sin(v_world_pos.y * 1.75 + macro_patina * 2.1));
	float wall_streaks = (smoothstep(0.52, 0.84, streak_n) * 0.24 + fine_drip * ledge_band * 0.14)
		* clamp(weathering_strength, 0.0, 1.0);

	vec3 weathered_albedo = mix(base_albedo, base_albedo * grime_color * 1.65, grime_mask * 0.74);
	weathered_albedo *= (1.0 - wall_streaks * 0.40);

	// Rain-damp sheen & upward-ledge darkening driven by solmara_wetness
	float wet = clamp(solmara_wetness, 0.0, 1.0);
	float rain = clamp(solmara_rain, 0.0, 1.0);
	float up_facing = smoothstep(0.35, 0.85, v_world_normal.y);
	float damp_streaks = mix(0.62, 1.0, streak_n);
	float splash_boost = grime_mask * 0.45;
	float wall_wet = clamp(wet * (0.55 * damp_streaks + 0.45 * up_facing + splash_boost) + rain * 0.18, 0.0, 1.0);

	vec3 final_albedo = weathered_albedo * mix(1.0, 0.66, wall_wet);
	// Multi-scale plaster roughness breakup (+-0.09) so walls read as real plaster close up
	float rough_breakup = (mid_plaster - 0.5) * 0.16 + (micro_stipple - 0.5) * 0.06;
	float dry_rough = clamp(base_rough + rough_breakup + grime_mask * 0.12 - wall_streaks * 0.08, 0.36, 0.96);
	float wet_rough = clamp(mix(0.36, 0.18, up_facing) + rough_breakup * 0.5, 0.14, 0.55);
	float final_rough = mix(dry_rough, wet_rough, wall_wet);

	// Blend subtle fine-grain stucco micro-relief into Poly Haven plaster normal map
	float st_dx = value_noise((wall_p + vec2(0.025, 0.0)) * 18.0 + vec2(2.7, 11.4)) - micro_stipple;
	float st_dy = value_noise((wall_p + vec2(0.0, 0.025)) * 18.0 + vec2(2.7, 11.4)) - micro_stipple;
	vec3 unpacked_n = tex_normal * 2.0 - 1.0;
	unpacked_n.xy = unpacked_n.xy * normal_scale + vec2(st_dx, st_dy) * 0.45;
	vec3 final_n = normalize(unpacked_n);

	ALBEDO = final_albedo;
	ROUGHNESS = final_rough;
	METALLIC = 0.0;
	SPECULAR = mix(0.42, 0.62, wall_wet);
	NORMAL_MAP = final_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;
}
