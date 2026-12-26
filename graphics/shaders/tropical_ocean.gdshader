shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

// Solmara — Coastal Tropical Ocean Shader (Godot 4.8 Forward+, Reverse-Z depth)
// 5-wave analytic Gerstner swell supporting 360-degree Isla Solmara island coastlines
// (optional heightmap depth taper or radial bay taper + legacy +X shore taper),
// silky distant horizon fade for 300m mountain overlooks, micro-wave shimmer,
// Beer-Lambert turquoise depth absorption, lacy surf foam, and physical Fresnel.

global uniform float solmara_wind;
global uniform float solmara_rain;
global uniform float solmara_night;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform sampler2D heightmap_tex : filter_linear, repeat_disable;

uniform vec3 shallow_color : source_color = vec3(0.03, 0.66, 0.62);
uniform vec3 mid_color : source_color = vec3(0.012, 0.30, 0.42);
uniform vec3 deep_color : source_color = vec3(0.006, 0.072, 0.175);
uniform vec3 foam_color : source_color = vec3(0.95, 0.97, 0.99);
uniform vec3 sss_color : source_color = vec3(0.04, 0.72, 0.65);
uniform vec3 absorption_coeff = vec3(0.46, 0.135, 0.075);

uniform float wave_height_scale : hint_range(0.0, 2.5) = 1.0;
uniform float shore_taper_start = 18.0;
uniform float shore_taper_end = 34.0;
uniform bool use_island_radial_taper = false;
uniform bool use_heightmap_taper = false;
uniform float heightmap_world_size = 3600.0;
uniform float heightmap_min_y = -28.0;
uniform float heightmap_max_y = 320.0;
uniform float ocean_y = -1.10;
uniform float island_inner_radius = 1250.0;
uniform float island_outer_radius = 1950.0;
uniform float foam_depth : hint_range(0.1, 2.5) = 0.95;
uniform float refraction_strength : hint_range(0.0, 0.06) = 0.020;
uniform float base_roughness : hint_range(0.02, 0.25) = 0.055;
uniform float micro_normal_strength : hint_range(0.0, 1.0) = 0.22;
uniform float sss_strength : hint_range(0.0, 1.5) = 0.52;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying float v_crest_foam;
varying float v_wave_height;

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
	mat2 r = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 3; i++) {
		v += a * value_noise(q);
		q = r * q * 2.07 + vec2(9.1, 17.3);
		a *= 0.5;
	}
	return v;
}

// Multi-scale non-orthogonal micro-wave heightfield (breaks repetitive patterns from altitude)
float micro_wave_height(vec2 p, float t, float speed_mult) {
	mat2 r1 = mat2(vec2(0.848, -0.530), vec2(0.530, 0.848));
	mat2 r2 = mat2(vec2(0.423, -0.906), vec2(0.906, 0.423));
	vec2 uv1 = p * 0.88 + vec2(-0.58, 0.26) * t * speed_mult;
	vec2 uv2 = (r1 * p) * 1.72 + vec2(-0.38, -0.49) * t * speed_mult * 1.25;
	vec2 uv3 = (r2 * p) * 3.35 + vec2(0.32, -0.64) * t * speed_mult * 1.55;
	float h1 = value_noise(uv1) * 0.50;
	float h2 = value_noise(uv2) * 0.32;
	float h3 = value_noise(uv3) * 0.18;
	return h1 + h2 + h3;
}

vec3 gerstner_wave(
	vec2 xz,
	vec2 dir,
	float wavelength,
	float steepness,
	float speed_scale,
	float time_val,
	inout vec3 tangent,
	inout vec3 binormal,
	inout float crest_acc
) {
	float k = 6.2831853 / max(wavelength, 0.5);
	float c = sqrt(9.81 / k) * speed_scale;
	vec2 d = normalize(dir);
	float f = k * (dot(d, xz) - c * time_val);
	float a = steepness / k;

	float cos_f = cos(f);
	float sin_f = sin(f);

	tangent += vec3(
		-d.x * d.x * (steepness * sin_f),
		d.x * (steepness * cos_f),
		-d.x * d.y * (steepness * sin_f)
	);
	binormal += vec3(
		-d.x * d.y * (steepness * sin_f),
		d.y * (steepness * cos_f),
		-d.y * d.y * (steepness * sin_f)
	);

	crest_acc += max(sin_f, 0.0) * steepness;
	return vec3(d.x * (a * cos_f), a * sin_f, d.y * (a * cos_f));
}

void vertex() {
	vec3 world_base = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;

	// Compute coastal wave tapering across all 360 degrees of Isla Solmara (or legacy Stage 2 +X shore)
	float shore_taper = 1.0;
	if (use_heightmap_taper) {
		vec2 h_uv = (world_base.xz + vec2(heightmap_world_size * 0.5)) / max(heightmap_world_size, 1.0);
		if (h_uv.x >= 0.0 && h_uv.x <= 1.0 && h_uv.y >= 0.0 && h_uv.y <= 1.0) {
			float h_norm = textureLod(heightmap_tex, h_uv, 0.0).r;
			float bed_y = mix(heightmap_min_y, heightmap_max_y, h_norm);
			float water_col = max(0.0, ocean_y - bed_y);
			shore_taper = smoothstep(0.35, 6.5, water_col);
		}
	} else if (use_island_radial_taper) {
		float r_island = length(world_base.xz);
		// Keep bays, lagoons & harbors calm (< 0.14m crest so low quays never clip), swell offshore
		shore_taper = mix(0.14, 1.0, smoothstep(island_inner_radius, island_outer_radius, r_island));
	} else {
		shore_taper = smoothstep(shore_taper_start, shore_taper_end, world_base.x);
	}

	float wind = clamp(solmara_wind, 0.0, 1.2);
	float rain = clamp(solmara_rain, 0.0, 1.0);
	float amp_mult = mix(0.52, 1.32, clamp(wind + rain * 0.25, 0.0, 1.0)) * wave_height_scale;
	amp_mult *= mix(0.06, 1.0, shore_taper);
	float spd_mult = mix(0.82, 1.28, wind);

	vec3 T = vec3(1.0, 0.0, 0.0);
	vec3 B = vec3(0.0, 0.0, 1.0);
	float crest = 0.0;
	vec3 disp = vec3(0.0);

	// 5 non-harmonic Gerstner swells softened gracefully in distant horizon (> 220m from camera)
	// so 6.4 km vistas from 318m mountains stay silky with zero vertex aliasing
	float vert_cam_dist = length(world_base - CAMERA_POSITION_WORLD);
	float horizon_soften = 1.0 - 0.68 * smoothstep(220.0, 1150.0, vert_cam_dist);
	float w_amp = amp_mult * horizon_soften;
	disp += gerstner_wave(world_base.xz, vec2(-0.92, 0.39), 26.0, 0.075 * w_amp, spd_mult, TIME, T, B, crest);
	disp += gerstner_wave(world_base.xz, vec2(-0.80, -0.60), 15.8, 0.068 * w_amp, spd_mult, TIME, T, B, crest);
	disp += gerstner_wave(world_base.xz, vec2(-0.98, 0.16), 9.4, 0.060 * w_amp, spd_mult, TIME, T, B, crest);
	disp += gerstner_wave(world_base.xz, vec2(-0.68, 0.73), 5.6, 0.052 * w_amp, spd_mult, TIME, T, B, crest);
	disp += gerstner_wave(world_base.xz, vec2(-0.74, -0.67), 3.2, 0.044 * w_amp, spd_mult, TIME, T, B, crest);

	// Convert world displacement back to object space cleanly
	vec3 obj_disp = (inverse(MODEL_MATRIX) * vec4(disp, 0.0)).xyz;
	VERTEX += obj_disp;

	vec3 world_norm = normalize(cross(B, T));
	NORMAL = normalize((inverse(MODEL_MATRIX) * vec4(world_norm, 0.0)).xyz);

	v_world_pos = world_base + disp;
	v_world_normal = world_norm;
	v_crest_foam = crest;
	v_wave_height = disp.y;
}

void fragment() {
	float wind = clamp(solmara_wind, 0.0, 1.0);
	float rain = clamp(solmara_rain, 0.0, 1.0);
	float night = clamp(solmara_night, 0.0, 1.0);
	float speed_mult = mix(0.65, 1.55, wind);

	// 1. Dual-layer scrolling procedural micro-wave normal perturbation
	float eps = 0.09;
	vec2 p = v_world_pos.xz;
	float h0 = micro_wave_height(p, TIME, speed_mult);
	float hx = micro_wave_height(p + vec2(eps, 0.0), TIME, speed_mult);
	float hz = micro_wave_height(p + vec2(0.0, eps), TIME, speed_mult);
	vec2 micro_grad = vec2(h0 - hx, h0 - hz) / eps;

	// Subtle high-frequency raindrop surface chop when raining
	if (rain > 0.03) {
		float rh0 = value_noise(p * 6.5 + vec2(TIME * 7.2, -TIME * 5.8));
		float rhx = value_noise((p + vec2(0.04, 0.0)) * 6.5 + vec2(TIME * 7.2, -TIME * 5.8));
		float rhz = value_noise((p + vec2(0.0, 0.04)) * 6.5 + vec2(TIME * 7.2, -TIME * 5.8));
		micro_grad += vec2(rh0 - rhx, rh0 - rhz) * (4.5 * rain);
	}

	// Distance-based attenuation past ~30..180m so 6.4 km horizon stays silky from 300m mountains
	float cam_dist = length(v_world_pos - CAMERA_POSITION_WORLD);
	float dist_atten = 1.0 - smoothstep(28.0, 180.0, cam_dist);
	float normal_amp = micro_normal_strength * mix(0.85, 1.40, wind) * dist_atten;

	// Soften Gerstner macro-normal smoothly toward distant horizon to prevent repetitive banding
	vec3 macro_n = normalize(mix(v_world_normal, vec3(0.0, 1.0, 0.0), smoothstep(75.0, 340.0, cam_dist) * 0.72));
	vec3 world_n = normalize(macro_n + vec3(micro_grad.x * normal_amp, 0.0, micro_grad.y * normal_amp));
	vec3 view_n = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);
	NORMAL = view_n;

	// 2. View-space & World-space depth reconstruction (Godot 4.8 Forward+ Reverse-Z)
	float depth_raw = texture(depth_texture, SCREEN_UV).x;
	float surface_view_z = -VERTEX.z;
	float ray_dist = 36.0;
	float vertical_depth = 20.0;

	if (depth_raw > 0.000015) {
		vec4 bed_view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth_raw, 1.0);
		if (abs(bed_view.w) > 0.00001) {
			bed_view.xyz /= bed_view.w;
			float scene_view_z = -bed_view.z;
			ray_dist = max(0.0, scene_view_z - surface_view_z);
			vec4 bed_world = INV_VIEW_MATRIX * vec4(bed_view.xyz, 1.0);
			vertical_depth = max(0.0, v_world_pos.y - bed_world.y);
		}
	}

	// 3. Safe Refracted Seabed Sampling (prevents foreground object bleed)
	vec2 ref_offset = micro_grad * (refraction_strength * 0.14 * clamp(vertical_depth, 0.0, 1.5) * dist_atten);
	vec2 ref_uv = clamp(SCREEN_UV + ref_offset, vec2(0.002), vec2(0.998));
	float ref_depth_raw = texture(depth_texture, ref_uv).x;
	bool valid_refract = true;
	if (ref_depth_raw > 0.000015) {
		vec4 ref_view = INV_PROJECTION_MATRIX * vec4(ref_uv * 2.0 - 1.0, ref_depth_raw, 1.0);
		if (abs(ref_view.w) > 0.00001) {
			ref_view.xyz /= ref_view.w;
			if (-ref_view.z < surface_view_z - 0.05) {
				valid_refract = false;
			}
		}
	}
	vec2 final_screen_uv = valid_refract ? ref_uv : SCREEN_UV;
	vec3 screen_rgb = texture(screen_texture, final_screen_uv).rgb;

	// Subtle sunlit seabed caustics in shallow water
	float caustic_vis = exp(-vertical_depth * 0.75) * (1.0 - night * 0.85) * (1.0 - rain * 0.5);
	float c1 = value_noise(p * 1.45 + vec2(TIME * 0.45, -TIME * 0.32));
	float c2 = value_noise(p * 1.85 - vec2(TIME * 0.38, TIME * 0.51));
	float caustic = pow(clamp(1.0 - abs(c1 - c2) * 2.4, 0.0, 1.0), 3.0);
	screen_rgb *= (1.0 + caustic * 0.42 * caustic_vis);

	// 4. Beer-Lambert Depth Absorption & Jewel-like Tropical Color Stratification
	vec3 transmittance = exp(-ray_dist * absorption_coeff);
	float shallow_t = exp(-vertical_depth * 0.36);
	float mid_t = exp(-vertical_depth * 0.095);
	vec3 water_volume = mix(deep_color, mix(mid_color, shallow_color, shallow_t), mid_t);

	// 5. Organic Lacy Shoreline Surf Foam (2 receding animated FBM-warped wave bands) + Crest Foam
	float foam_n1 = fbm3(p * 0.38 + vec2(TIME * 0.16, -TIME * 0.11));
	float foam_n2 = fbm3(p * 1.15 - vec2(TIME * 0.28, TIME * 0.18));
	float foam_lace = value_noise(p * 3.2 + vec2(foam_n1 * 2.4, -foam_n2 * 2.4));

	// Warp shoreline depth organically so foam fingers lap irregularly onto wet sand
	float organic_depth = max(0.0, vertical_depth + (foam_n1 - 0.5) * 0.46 + (foam_n2 - 0.5) * 0.18);
	float shore_env = 1.0 - smoothstep(0.02, foam_depth * 1.25, organic_depth);

	// Band 1: Primary rolling surf ribbon with lacy cutouts
	float wave_a = sin(organic_depth * 9.5 - TIME * 1.95 + foam_n1 * 5.2);
	float band_a = smoothstep(0.32, 0.85, wave_a) * shore_env * smoothstep(0.30, 0.72, foam_n2 * 0.6 + foam_lace * 0.4);
	// Band 2: Receding delicate secondary foam veil
	float wave_b = sin(organic_depth * 16.5 - TIME * 2.75 - foam_n2 * 4.0);
	float band_b = smoothstep(0.46, 0.90, wave_b) * (1.0 - smoothstep(0.0, foam_depth * 0.85, organic_depth))
		* smoothstep(0.36, 0.78, foam_lace);
	// Irregular lacy swash edge right where water meets sand
	float edge_contact = (1.0 - smoothstep(0.0, 0.24, organic_depth))
		* smoothstep(0.24, 0.68, foam_n2 * 0.55 + foam_lace * 0.45 + 0.14);
	float shore_foam = clamp(max(max(band_a * 0.85, band_b * 0.65), edge_contact), 0.0, 1.0);

	float crest_foam = smoothstep(0.18, 0.36, v_crest_foam + (foam_lace - 0.5) * 0.16)
		* smoothstep(0.30, 0.95, wind + rain * 0.25) * 0.72 * dist_atten;
	float foam_mask = clamp(shore_foam + crest_foam, 0.0, 1.0);

	// 6. Physical Fresnel (F0 = 0.02), Tropical In-Scatter & Subsurface Crest Glow
	float ndotv = clamp(dot(view_n, normalize(VIEW)), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - ndotv, 5.0);

	// Physically-motivated internal emerald-turquoise water scatter prevents warm sunset
	// orange light from turning tropical water muddy brown while keeping night ocean deep indigo
	float day_scatter = (1.0 - smoothstep(0.45, 0.95, night)) * (1.0 - rain * 0.48);
	vec3 tropical_inscatter = mix(vec3(0.008, 0.085, 0.135), vec3(0.032, 0.34, 0.33), shallow_t * 0.75 + mid_t * 0.25)
		* day_scatter * (1.0 - fresnel * 0.82) * (1.0 - foam_mask) * 0.42;

	float sss_mask = clamp(v_wave_height * 1.45 + 0.20, 0.0, 1.0)
		* pow(1.0 - ndotv, 2.0)
		* (1.0 - foam_mask)
		* day_scatter;
	vec3 sss_term = sss_color * sss_mask * sss_strength * 0.38;

	vec3 refracted_term = screen_rgb * transmittance * (1.0 - fresnel) * (1.0 - foam_mask);
	vec3 body_albedo = water_volume * (1.0 - transmittance * 0.82);

	ALBEDO = mix(body_albedo, foam_color, foam_mask);
	EMISSION = refracted_term + tropical_inscatter + sss_term;
	ROUGHNESS = mix(
		clamp(base_roughness + wind * 0.045 + rain * 0.035, 0.04, 0.14),
		0.68,
		foam_mask
	);
	METALLIC = 0.0;
	SPECULAR = mix(0.58, 0.32, foam_mask);
	// Soft anti-aliased shoreline transition
	ALPHA = smoothstep(0.0, 0.055, vertical_depth + foam_mask * 0.045);
}
