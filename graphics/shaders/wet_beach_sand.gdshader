shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Solmara — Coastal Wet Beach Sand Shader (Godot 4.8 Forward+)
// Uses Poly Haven coast_sand_01 2K PBR textures with animated height-based
// shoreline swash zone darkening & glossy sunset reflections plus rain dampness.

global uniform float solmara_wetness;
global uniform float solmara_rain;
global uniform float solmara_wind;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec2 uv_scale = vec2(0.22, 0.22);
uniform bool use_world_uv = true;
uniform vec3 dry_tint : source_color = vec3(1.03, 0.98, 0.90);
uniform float normal_scale : hint_range(0.0, 2.0) = 1.0;
uniform float swash_height = 0.55;
uniform float swash_wave_amp : hint_range(0.0, 0.35) = 0.13;
uniform float swash_roughness : hint_range(0.04, 0.25) = 0.10;

varying vec3 v_world_pos;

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

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 xz = v_world_pos.xz;
	vec2 sample_uv = use_world_uv ? (xz * uv_scale) : (UV * uv_scale);

	vec3 base_albedo = texture(albedo_tex, sample_uv).rgb * dry_tint;
	vec3 tex_normal = texture(normal_tex, sample_uv).rgb * 2.0 - 1.0;
	tex_normal.xy *= normal_scale;
	float base_rough = clamp(texture(roughness_tex, sample_uv).g, 0.35, 1.0);

	// Subtle large-scale beach tone undulation
	float beach_var = value_noise(xz * 0.09 + vec2(2.3, -5.7));
	base_albedo *= mix(0.92, 1.07, beach_var);

	// Animated shoreline swash oscillation (y < swash_height + wave wash)
	float wave_noise = value_noise(vec2(xz.y * 0.075, TIME * 0.12));
	float wash_speed = mix(0.85, 1.35, clamp(solmara_wind, 0.0, 1.0));
	float wash_osc = sin(TIME * wash_speed + xz.y * 0.11 + wave_noise * 3.2) * swash_wave_amp;
	float dynamic_swash_y = swash_height + wash_osc;

	// Broad damp swash band + slick glossy lower water-film zone
	float swash_damp = 1.0 - smoothstep(dynamic_swash_y - 0.18, dynamic_swash_y + 0.28, v_world_pos.y);
	float swash_gloss = 1.0 - smoothstep(dynamic_swash_y - 0.30, dynamic_swash_y + 0.05, v_world_pos.y);

	// Subtle rain wetness across upper dry beach
	float rain_wet = clamp(solmara_wetness * 0.48 + solmara_rain * 0.24, 0.0, 0.72);
	float total_damp = clamp(max(swash_damp, rain_wet), 0.0, 1.0);

	// Wet shoreline sand darkens smoothly (* 0.52) and becomes glossy (0.08..0.16)
	vec3 final_albedo = base_albedo * mix(1.0, 0.52, total_damp);

	float rain_rough = mix(base_rough, clamp(base_rough * 0.58, 0.32, 0.55), rain_wet);
	float glossy_film = mix(0.16, clamp(swash_roughness, 0.08, 0.14), swash_gloss);
	float final_rough = mix(rain_rough, glossy_film, swash_damp);

	// Subtle dry quartz micro-glints on sunlit upper sand
	float sparkle = step(0.985, hash21_int(ivec2(floor(xz * 26.0)))) * (1.0 - total_damp);
	final_rough = mix(final_rough, 0.22, sparkle * 0.65);

	// Smooth water film slightly flattens sand grain normal in lowest swash zone
	vec3 final_n = normalize(mix(normalize(tex_normal), vec3(0.0, 0.0, 1.0), swash_gloss * 0.72));

	ALBEDO = final_albedo;
	ROUGHNESS = final_rough;
	METALLIC = 0.0;
	SPECULAR = mix(0.42, 0.65, max(swash_damp, rain_wet * 0.5));
	NORMAL_MAP = final_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;
}
