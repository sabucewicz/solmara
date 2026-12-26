shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Solmara — Isla Solmara 3.6 km x 3.6 km 5-Biome Open-World Island Terrain Shader (Godot 4.8 Forward+)
// Supports RGBA splatmap (R=sand, G=tropical grass/forest, B=volcanic rock/cliff, A=rural dirt/urban apron),
// true world-space triplanar cliff projection (zero UV stretching on 300m mountains), multi-scale macro
// anti-tiling for aerial/mountain vistas, 360-degree animated shoreline wet sand swash, and rain wetness.

global uniform float solmara_wetness;
global uniform float solmara_rain;
global uniform float solmara_wind;

uniform sampler2D splatmap_tex : filter_linear, repeat_disable;

uniform sampler2D sand_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_rough : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_rough : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_rough : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform sampler2D dirt_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_rough : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform float world_size = 3600.0;
uniform float ocean_y = -1.10;
uniform float slope_rock_start : hint_range(0.0, 1.0) = 0.62;
uniform float slope_rock_end : hint_range(0.0, 1.0) = 0.84;

uniform float sand_uv_scale = 0.16;
uniform float grass_uv_scale = 0.14;
uniform float rock_uv_scale = 0.065;
uniform float dirt_uv_scale = 0.15;

uniform vec3 sand_tint : source_color = vec3(1.06, 0.96, 0.84);
uniform vec3 grass_tint : source_color = vec3(0.44, 0.92, 0.42);
uniform vec3 rock_tint : source_color = vec3(0.56, 0.54, 0.56);
uniform vec3 dirt_tint : source_color = vec3(0.78, 0.72, 0.64);

uniform float swash_height_offset = 0.62;
uniform float swash_wave_amp : hint_range(0.0, 0.30) = 0.11;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.15;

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
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 3; i++) {
		v += a * value_noise(q);
		q = rot * q * 2.05 + vec2(13.7, 9.2);
		a *= 0.5;
	}
	return v;
}

// Multi-scale anti-tiled planar PBR sample (blends near crisp detail + far rotated macro scale)
void sample_planar_biome(
	sampler2D alb_tex,
	sampler2D nrm_tex,
	sampler2D rgh_tex,
	vec2 xz,
	float scale,
	float far_blend,
	out vec3 out_alb,
	out vec2 out_nxy,
	out float out_rgh
) {
	vec2 uv_near = xz * scale;
	out_alb = texture(alb_tex, uv_near).rgb;
	vec3 n_near = texture(nrm_tex, uv_near).rgb * 2.0 - 1.0;
	out_nxy = n_near.xy;
	out_rgh = clamp(texture(rgh_tex, uv_near).g, 0.20, 1.0);

	if (far_blend > 0.01) {
		mat2 rot = mat2(vec2(0.7986, -0.6018), vec2(0.6018, 0.7986));
		vec2 uv_far = (rot * xz) * (scale * 0.24) + vec2(17.3, -9.1);
		vec3 alb_far = texture(alb_tex, uv_far).rgb;
		vec3 n_far = texture(nrm_tex, uv_far).rgb * 2.0 - 1.0;
		float rgh_far = clamp(texture(rgh_tex, uv_far).g, 0.20, 1.0);

		out_alb = mix(out_alb, alb_far, far_blend * 0.68);
		out_nxy = mix(out_nxy, n_far.xy * 0.65, far_blend * 0.72);
		out_rgh = mix(out_rgh, rgh_far, far_blend * 0.65);
	}
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 wp = v_world_pos;
	vec3 wn = normalize(v_world_normal);
	vec2 xz = wp.xz;

	float cam_dist = length(wp - CAMERA_POSITION_WORLD);
	float far_blend = smoothstep(35.0, 210.0, cam_dist);

	// 1. Sample 3.6 km x 3.6 km island RGBA splatmap
	vec2 splat_uv = clamp((xz + vec2(world_size * 0.5)) / max(world_size, 1.0), vec2(0.0005), vec2(0.9995));
	vec4 splat = texture(splatmap_tex, splat_uv);

	// Macro anti-tiling & organic biome-boundary breakup noise
	float macro_large = fbm3(xz * 0.0065 + vec2(4.2, -7.8));
	float macro_mid = fbm3(xz * 0.032 - vec2(11.3, 5.6));
	float macro_var = macro_large * 0.62 + macro_mid * 0.38;

	// Normalize splatmap weights cleanly
	float w_sum = splat.r + splat.g + splat.b + splat.a;
	vec4 w_norm = (w_sum > 0.001) ? (splat / w_sum) : vec4(0.0, 1.0, 0.0, 0.0);

	// Automatic slope-driven volcanic cliff rock (world_normal.y < slope_rock_end)
	float slope_bias = (macro_mid - 0.5) * 0.14 * (1.0 - smoothstep(0.55, 0.92, wn.y));
	float slope_rock = 1.0 - smoothstep(slope_rock_start, slope_rock_end, wn.y + slope_bias);

	float w_sand = w_norm.r * (1.0 - slope_rock);
	float w_grass = w_norm.g * (1.0 - slope_rock);
	float w_dirt = w_norm.a * (1.0 - slope_rock);
	float w_rock = clamp(w_norm.b * (1.0 - slope_rock) + slope_rock, 0.0, 1.0);

	// Re-normalize final 4 biome weights
	float total_w = max(w_sand + w_grass + w_rock + w_dirt, 0.0001);
	w_sand /= total_w;
	w_grass /= total_w;
	w_rock /= total_w;
	w_dirt /= total_w;

	// 2. Branch-culled planar sampling for Sand, Grass, Dirt
	vec3 planar_albedo = vec3(0.0);
	vec2 planar_nxy = vec2(0.0);
	float planar_rough = 0.0;
	float planar_weight = w_sand + w_grass + w_dirt;

	if (w_sand > 0.005) {
		vec3 s_alb; vec2 s_nxy; float s_rgh;
		sample_planar_biome(sand_albedo, sand_normal, sand_rough, xz, sand_uv_scale, far_blend, s_alb, s_nxy, s_rgh);
		s_alb *= sand_tint * mix(0.92, 1.07, macro_mid);
		planar_albedo += s_alb * w_sand;
		planar_nxy += s_nxy * w_sand;
		planar_rough += s_rgh * w_sand;
	}

	if (w_grass > 0.005) {
		vec3 g_alb; vec2 g_nxy; float g_rgh;
		sample_planar_biome(grass_albedo, grass_normal, grass_rough, xz, grass_uv_scale, far_blend, g_alb, g_nxy, g_rgh);
		// Lush tropical hillside chlorophyll variation (rich emerald valleys -> sun-warmed upland slopes)
		float elev_t = smoothstep(15.0, 210.0, wp.y);
		vec3 lush_var = mix(vec3(0.86, 1.03, 0.82), vec3(1.06, 0.96, 0.78), macro_var * 0.75 + elev_t * 0.25);
		g_alb *= grass_tint * lush_var;
		planar_albedo += g_alb * w_grass;
		planar_nxy += g_nxy * w_grass;
		planar_rough += clamp(g_rgh + (macro_mid - 0.5) * 0.14, 0.48, 0.96) * w_grass;
	}

	if (w_dirt > 0.005) {
		vec3 d_alb; vec2 d_nxy; float d_rgh;
		sample_planar_biome(dirt_albedo, dirt_normal, dirt_rough, xz, dirt_uv_scale, far_blend, d_alb, d_nxy, d_rgh);
		d_alb *= dirt_tint * mix(0.88, 1.08, macro_var);
		planar_albedo += d_alb * w_dirt;
		planar_nxy += d_nxy * w_dirt;
		planar_rough += d_rgh * w_dirt;
	}

	// Build planar world-space normal perturbation cleanly aligned with terrain slope
	vec3 planar_world_n = wn;
	if (planar_weight > 0.005) {
		vec2 avg_nxy = (planar_nxy / planar_weight) * normal_strength;
		vec3 ref_t = (abs(wn.y) > 0.08) ? normalize(vec3(wn.y, -wn.x, 0.0)) : vec3(0.0, 0.0, 1.0);
		vec3 ref_b = normalize(cross(ref_t, wn));
		planar_world_n = normalize(wn + ref_t * avg_nxy.x - ref_b * avg_nxy.y);
	}

	// 3. True World-Space Triplanar Projection for Volcanic Cliffs & Mountain Rock
	vec3 rock_alb_final = vec3(0.0);
	float rock_rgh_final = 0.85;
	vec3 rock_world_n = wn;

	if (w_rock > 0.005) {
		vec3 tri_w = pow(abs(wn), vec3(4.5));
		tri_w /= max(tri_w.x + tri_w.y + tri_w.z, 0.0001);

		// Constant UV scale avoids camera-distance derivative mipmap blowup on tall mountains!
		float r_scale = rock_uv_scale;
		float r_macro_scale = rock_uv_scale * 0.28;
		vec3 r_alb = vec3(0.0);
		float r_rgh = 0.0;
		vec3 nx_ws = wn;
		vec3 ny_ws = wn;
		vec3 nz_ws = wn;

		if (tri_w.x > 0.02) {
			vec2 uvx = wp.zy * r_scale;
			vec3 alb_x = texture(rock_albedo, uvx).rgb;
			vec2 nx = (texture(rock_normal, uvx).rg * 2.0 - 1.0) * normal_strength;
			float rgh_x = clamp(texture(rock_rough, uvx).g, 0.30, 1.0);
			if (far_blend > 0.02) {
				vec2 uvx_m = wp.zy * r_macro_scale + vec2(7.3, -4.1);
				alb_x = mix(alb_x, texture(rock_albedo, uvx_m).rgb, far_blend * 0.62);
				nx = mix(nx, (texture(rock_normal, uvx_m).rg * 2.0 - 1.0) * normal_strength, far_blend * 0.68);
			}
			r_alb += alb_x * tri_w.x;
			r_rgh += rgh_x * tri_w.x;
			nx_ws = vec3(wn.x, wn.y + nx.y, wn.z + nx.x);
		}
		if (tri_w.y > 0.02) {
			vec2 uvy = wp.xz * r_scale;
			vec3 alb_y = texture(rock_albedo, uvy).rgb;
			vec2 ny = (texture(rock_normal, uvy).rg * 2.0 - 1.0) * normal_strength;
			float rgh_y = clamp(texture(rock_rough, uvy).g, 0.30, 1.0);
			if (far_blend > 0.02) {
				vec2 uvy_m = wp.xz * r_macro_scale + vec2(-5.2, 8.7);
				alb_y = mix(alb_y, texture(rock_albedo, uvy_m).rgb, far_blend * 0.62);
				ny = mix(ny, (texture(rock_normal, uvy_m).rg * 2.0 - 1.0) * normal_strength, far_blend * 0.68);
			}
			r_alb += alb_y * tri_w.y;
			r_rgh += rgh_y * tri_w.y;
			ny_ws = vec3(wn.x + ny.x, wn.y, wn.z - ny.y);
		}
		if (tri_w.z > 0.02) {
			vec2 uvz = wp.xy * r_scale;
			vec3 alb_z = texture(rock_albedo, uvz).rgb;
			vec2 nz = (texture(rock_normal, uvz).rg * 2.0 - 1.0) * normal_strength;
			float rgh_z = clamp(texture(rock_rough, uvz).g, 0.30, 1.0);
			if (far_blend > 0.02) {
				vec2 uvz_m = wp.xy * r_macro_scale + vec2(3.9, 6.4);
				alb_z = mix(alb_z, texture(rock_albedo, uvz_m).rgb, far_blend * 0.62);
				nz = mix(nz, (texture(rock_normal, uvz_m).rg * 2.0 - 1.0) * normal_strength, far_blend * 0.68);
			}
			r_alb += alb_z * tri_w.z;
			r_rgh += rgh_z * tri_w.z;
			nz_ws = vec3(wn.x + nz.x, wn.y + nz.y, wn.z);
		}

		// Volcanic geological strata banding along mountain elevation + bold macro cliff weathering
		float strata = sin(wp.y * 0.22 + macro_large * 5.8) * 0.5 + 0.5;
		float crevice = fbm3(vec2(wp.x + wp.z, wp.y * 1.4) * 0.022);
		float alt_bleach = smoothstep(140.0, 300.0, wp.y);
		vec3 strata_tint = mix(vec3(0.72, 0.69, 0.68), vec3(1.14, 1.10, 1.04), strata * 0.58 + alt_bleach * 0.28 + crevice * 0.14);
		rock_alb_final = r_alb * rock_tint * strata_tint * mix(0.78, 1.18, macro_var);
		rock_rgh_final = clamp(r_rgh + (macro_mid - 0.5) * 0.16, 0.35, 0.96);
		rock_world_n = normalize(nx_ws * tri_w.x + ny_ws * tri_w.y + nz_ws * tri_w.z);
	}

	// Combine planar biomes and triplanar cliff rock
	vec3 final_albedo = planar_albedo + rock_alb_final * w_rock;
	float final_rough = planar_rough + rock_rgh_final * w_rock;
	vec3 final_world_n = normalize(mix(planar_world_n, rock_world_n, w_rock));

	// 4. Automatic 360-Degree Shoreline Wet Swash Zone (v_world_pos.y < ocean_y + 0.62)
	float wave_n = value_noise(vec2((xz.x - xz.y) * 0.055, TIME * 0.14));
	float wash_speed = mix(0.85, 1.35, clamp(solmara_wind, 0.0, 1.0));
	float wash_osc = sin(TIME * wash_speed + (xz.x + xz.y) * 0.075 + wave_n * 3.4) * swash_wave_amp;
	float swash_limit = ocean_y + swash_height_offset + wash_osc;

	float swash_damp = 1.0 - smoothstep(swash_limit - 0.20, swash_limit + 0.26, wp.y);
	float swash_gloss = 1.0 - smoothstep(swash_limit - 0.34, swash_limit + 0.04, wp.y);
	float is_submerged = 1.0 - smoothstep(ocean_y - 0.25, ocean_y + 0.05, wp.y);

	// 5. Global Rain & Wetness Response (wet cliffs, damp dirt, darkened tropical grass)
	float wet = clamp(solmara_wetness, 0.0, 1.0);
	float rain = clamp(solmara_rain, 0.0, 1.0);
	float env_wet = clamp(wet * 0.85 + rain * 0.22, 0.0, 1.0);
	float rain_patch = mix(0.72, 1.0, macro_mid);

	// Biome-specific darkening & sheen in rain
	float rain_darken = mix(1.0, 0.66, env_wet * (0.45 * w_sand + 0.68 * w_grass + 0.85 * w_dirt + 0.92 * w_rock) * rain_patch);
	float swash_darken = mix(1.0, 0.50, swash_damp);
	final_albedo *= min(rain_darken, swash_darken);

	float rain_target_rough = w_sand * 0.42 + w_grass * 0.36 + w_dirt * 0.26 + w_rock * 0.22;
	float wet_rough = mix(final_rough, min(final_rough, rain_target_rough), env_wet * rain_patch * 0.85);
	float swash_rough = mix(0.15, 0.085, swash_gloss) * mix(1.0, 1.6, w_rock);
	// Submerged seafloor stays softly matte so ocean refraction looks natural
	float shore_rough = mix(wet_rough, clamp(swash_rough, 0.08, 0.26), swash_damp * (1.0 - is_submerged * 0.75));
	final_rough = shore_rough;

	// Smooth thin water film flattens sand grain normal in glossy shoreline swash
	float film_flatten = swash_gloss * (1.0 - is_submerged) * (1.0 - w_rock * 0.75) * 0.68;
	final_world_n = normalize(mix(final_world_n, wn, film_flatten));

	ALBEDO = final_albedo;
	ROUGHNESS = clamp(final_rough, 0.075, 0.98);
	METALLIC = 0.0;
	SPECULAR = mix(0.42, 0.66, max(swash_damp * (1.0 - is_submerged), env_wet * (w_rock * 0.7 + w_dirt * 0.5)));
	NORMAL = normalize((VIEW_MATRIX * vec4(final_world_n, 0.0)).xyz);
}
