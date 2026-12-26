shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Solmara — Continuous Spline-Draped Wet Asphalt Highway & Mountain Road Shader (Godot 4.8 Forward+)
// Uses UV.x (0.0 left edge .. 1.0 right edge, shoulder skirt outside [0,1]) and UV.y (spline meters)
// for crisp anti-aliased worn markings across 4-lane highways, 2-lane mountain roads, and urban avenues,
// combined with world-space asphalt tiling, organic puddles, and fine raindrop ripples.

global uniform float solmara_wetness;
global uniform float solmara_rain;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

// 0 = 4-lane highway, 1 = 2-lane coastal/mountain road, 2 = urban avenue
uniform int road_type : hint_range(0, 2) = 0;
uniform float uv_world_scale = 0.18;
uniform vec3 asphalt_tint : source_color = vec3(0.92, 0.93, 0.96);
uniform vec3 shoulder_color : source_color = vec3(0.38, 0.35, 0.31);
uniform float normal_scale : hint_range(0.0, 2.5) = 1.22;
uniform float puddle_threshold : hint_range(0.0, 1.0) = 0.54;
uniform float puddle_edge_softness : hint_range(0.01, 0.30) = 0.085;
uniform float gutter_puddle_boost : hint_range(0.0, 1.0) = 0.40;
uniform float ripple_strength : hint_range(0.0, 1.5) = 0.34;
uniform float paint_wear : hint_range(0.0, 1.0) = 0.32;
uniform vec3 yellow_line_color : source_color = vec3(0.88, 0.62, 0.14);
uniform vec3 white_line_color : source_color = vec3(0.86, 0.87, 0.88);

varying vec3 v_world_pos;

float hash21_int(ivec2 p) {
	uvec2 q = uvec2(p) * uvec2(1597334677u, 3812015801u);
	uint n = (q.x ^ q.y) * 1597334677u;
	n = (n ^ (n >> 16u)) * 2246822519u;
	return float(n & 0x00FFFFFFu) / 16777216.0;
}

vec2 hash22(vec2 p) {
	ivec2 ip = ivec2(floor(p));
	return vec2(hash21_int(ip), hash21_int(ip + ivec2(1013, 2741)));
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

float fbm4(vec2 p) {
	vec2 q = p;
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		v += a * value_noise(q);
		q = rot * q * 2.04 + vec2(11.3, 27.9);
		a *= 0.5;
	}
	return v;
}

vec2 rain_ripple_layer(vec2 pos, float scale, float speed, float seed) {
	vec2 uv = pos * scale + vec2(seed * 13.7, seed * 29.3);
	vec2 cell = floor(uv);
	vec2 f = uv - cell;

	vec2 rnd = hash22(cell + vec2(seed * 7.1, seed * 19.3));
	float cycle = fract(TIME * speed + rnd.x * 6.2831);
	vec2 center = vec2(0.5) + (rnd - 0.5) * 0.24;
	vec2 diff = f - center;
	float dist = length(diff);
	if (dist < 0.002 || dist > 0.35) {
		return vec2(0.0);
	}

	float wave_front = cycle * 0.33;
	float delta = dist - wave_front;
	float envelope = exp(-delta * delta * 105.0) * (1.0 - cycle) * smoothstep(0.0, 0.08, cycle);
	envelope *= smoothstep(0.35, 0.20, dist);

	float slope = sin(delta * 42.0) * envelope;
	return (diff / dist) * slope;
}

vec2 compute_rain_ripples(vec2 world_xz, float rain) {
	mat2 r1 = mat2(vec2(0.7986, -0.6018), vec2(0.6018, 0.7986));
	mat2 r2 = mat2(vec2(0.2924, -0.9563), vec2(0.9563, 0.2924));

	vec2 g = vec2(0.0);
	g += rain_ripple_layer(world_xz, 3.25, 1.55, 1.0);
	g += rain_ripple_layer(r1 * world_xz, 4.75, 1.88, 2.7) * 0.78;
	g += rain_ripple_layer(r2 * world_xz, 6.85, 2.25, 5.3) * 0.55;
	return g * rain;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 xz = v_world_pos.xz;
	vec2 tex_uv = xz * uv_world_scale;

	float u = UV.x;
	float dist_m = UV.y;
	float aa_u = max(fwidth(u), 0.0015);
	float aa_m = max(fwidth(dist_m), 0.012);

	vec3 base_albedo = texture(albedo_tex, tex_uv).rgb * asphalt_tint;
	vec3 tex_normal = texture(normal_tex, tex_uv).rgb * 2.0 - 1.0;
	tex_normal.xy *= normal_scale;
	float base_rough = clamp(texture(roughness_tex, tex_uv).g, 0.18, 1.0);

	// Macro aggregate variation & realistic tire-rut wear along travel lanes
	float macro_var = value_noise(xz * 0.095);
	base_albedo *= mix(0.88, 1.08, macro_var);

	float tire_lane = 0.0;
	if (road_type == 0) {
		// 4-lane highway wheel tracks
		float d1 = min(abs(u - 0.185), abs(u - 0.395));
		float d2 = min(abs(u - 0.605), abs(u - 0.815));
		tire_lane = exp(-pow(min(d1, d2) * 18.0, 2.0));
	} else {
		// 2-lane coastal/mountain road or urban avenue wheel tracks
		float d = min(abs(u - 0.29), abs(u - 0.71));
		tire_lane = exp(-pow(d * 11.0, 2.0));
	}
	base_albedo *= mix(1.0, 0.90, tire_lane * 0.55);
	base_rough = mix(base_rough, base_rough * 0.86, tire_lane * 0.50);

	// Shoulder skirt blend outside UV.x in [0.0, 1.0] (connects cleanly to terrain)
	float outside_dist = max(0.0, max(-u, u - 1.0));
	float shoulder_mask = smoothstep(0.0, 0.045, outside_dist);
	float road_edge_dust = (1.0 - smoothstep(0.0, 0.075, min(abs(u), abs(1.0 - u))))
		* smoothstep(0.28, 0.78, value_noise(xz * 0.72));
	float in_road_bounds = 1.0 - smoothstep(0.0, 0.015, outside_dist);

	// --- Crisp Anti-Aliased Spline Road Markings ---
	float paint_yellow = 0.0;
	float paint_white = 0.0;

	if (in_road_bounds > 0.01) {
		float line_scale = (road_type == 1) ? 1.38 : 1.0;

		// 1. Double amber-yellow centerline at UV.x = 0.5
		float center_sep = 0.0115 * line_scale;
		float center_hw = 0.0052 * line_scale;
		float d_center = abs(abs(u - 0.5) - center_sep);
		float yellow_raw = 1.0 - smoothstep(center_hw - aa_u, center_hw + aa_u, d_center);

		// 2. Solid crisp white outer edge lines at UV.x = 0.08 and UV.x = 0.92
		float edge_hw = 0.0058 * line_scale;
		float d_edge = min(abs(u - 0.08), abs(u - 0.92));
		float white_edge = 1.0 - smoothstep(edge_hw - aa_u, edge_hw + aa_u, d_edge);

		// 3. Dashed white lane dividers (4-lane highway at 0.29 & 0.71; urban avenue at 0.22 & 0.78)
		float white_dash = 0.0;
		if (road_type == 0) {
			float d_lane = min(abs(u - 0.29), abs(u - 0.71));
			float lane_u = 1.0 - smoothstep(0.0052 - aa_u, 0.0052 + aa_u, d_lane);
			float dash_p = abs(fract(dist_m / 9.0 + 0.5) - 0.5) * 9.0;
			float lane_m = 1.0 - smoothstep(1.65 - aa_m, 1.65 + aa_m, dash_p);
			white_dash = lane_u * lane_m;
		} else if (road_type == 2) {
			float d_lane = min(abs(u - 0.22), abs(u - 0.78));
			float lane_u = 1.0 - smoothstep(0.0050 - aa_u, 0.0050 + aa_u, d_lane);
			float dash_p = abs(fract(dist_m / 5.8 + 0.5) - 0.5) * 5.8;
			float lane_m = 1.0 - smoothstep(1.30 - aa_m, 1.30 + aa_m, dash_p);
			white_dash = lane_u * lane_m;
		}

		// Authentic weathering so tarmac grain & dampness show through paint
		float wear_noise = fbm4(xz * 0.78 + vec2(4.1, -2.9));
		float fine_grit = value_noise(xz * 9.2);
		float pores = smoothstep(0.20, 0.66, dot(base_albedo, vec3(0.333)) * 1.85 + fine_grit * 0.35);
		float wear_factor = clamp(
			1.0 - paint_wear * (0.42 + 0.58 * (1.0 - wear_noise)) - tire_lane * 0.24 * paint_wear,
			0.22,
			0.95
		) * mix(0.68, 1.0, pores);

		paint_yellow = clamp(yellow_raw * wear_factor * in_road_bounds, 0.0, 0.92);
		paint_white = clamp(max(white_edge, white_dash) * wear_factor * in_road_bounds, 0.0, 0.90);
	}

	float any_paint = clamp(paint_yellow + paint_white, 0.0, 1.0);
	vec3 paint_alb = mix(base_albedo, yellow_line_color, paint_yellow);
	paint_alb = mix(paint_alb, white_line_color, paint_white);
	float grain_mod = mix(0.88, 1.06, base_rough);
	vec3 dry_albedo = mix(base_albedo, paint_alb * grain_mod, any_paint);
	float dry_rough = mix(base_rough, 0.56, any_paint * 0.65);

	// Blend shoulder gravel/curb skirt outside road edges
	float dusty_factor = clamp(shoulder_mask + road_edge_dust * 0.42, 0.0, 1.0);
	vec3 gravel_alb = shoulder_color * mix(0.84, 1.14, value_noise(xz * 1.8));
	dry_albedo = mix(dry_albedo, gravel_alb, dusty_factor);
	dry_rough = mix(dry_rough, 0.88, dusty_factor);

	// --- Organic Wet Asphalt Puddles & Fine Raindrop Ripples ---
	float wet = clamp(solmara_wetness, 0.0, 1.0);
	float rain = clamp(solmara_rain, 0.0, 1.0);

	float macro_puddle = fbm4(xz * 0.13 + vec2(3.7, -8.2));
	float micro_puddle = value_noise(xz * 0.56 - vec2(12.4, 4.1));
	float organic_dep = macro_puddle * 0.78 + micro_puddle * 0.22;

	// Gutters pool near outer lanes (UV.x around 0.06..0.18 and 0.82..0.94); crown stays elevated
	float dist_from_center = abs(u - 0.5);
	float gutter_band = smoothstep(0.28, 0.39, dist_from_center) * (1.0 - smoothstep(0.45, 0.51, dist_from_center));
	float road_crown = exp(-pow(dist_from_center * 4.8, 2.0)) * 0.15;
	float puddle_field = organic_dep + gutter_band * gutter_puddle_boost - road_crown;

	float water_level = mix(1.16, puddle_threshold - 0.03, smoothstep(0.08, 1.0, wet));
	float puddle_mask = smoothstep(
		water_level - puddle_edge_softness,
		water_level + puddle_edge_softness,
		puddle_field
	) * smoothstep(0.05, 0.22, wet) * (1.0 - shoulder_mask);

	float damp = clamp(wet * 1.10 + puddle_mask * 0.25, 0.0, 1.0);
	float asphalt_darken = mix(1.0, 0.44, damp);
	float paint_darken = mix(1.0, 0.68, damp);
	vec3 final_albedo = dry_albedo * mix(asphalt_darken, paint_darken, any_paint);
	final_albedo *= mix(1.0, 0.88, puddle_mask);

	float damp_rough = mix(dry_rough, clamp(dry_rough * 0.46, 0.22, 0.38), damp);
	float puddle_rough = mix(0.055, 0.030, wet);
	float final_rough = mix(damp_rough, puddle_rough, puddle_mask);

	vec3 flat_n = vec3(0.0, 0.0, 1.0);
	vec3 blended_n = mix(normalize(tex_normal), flat_n, puddle_mask * 0.94);

	if (rain > 0.02 && puddle_mask > 0.01) {
		float cam_dist = length(v_world_pos - CAMERA_POSITION_WORLD);
		float rip_fade = 1.0 - smoothstep(10.0, 32.0, cam_dist);
		vec2 rip_grad = compute_rain_ripples(xz, rain) * ripple_strength * puddle_mask * rip_fade;
		blended_n = normalize(vec3(blended_n.xy + rip_grad * 0.28, max(blended_n.z, 0.55)));
	}

	ALBEDO = final_albedo;
	ROUGHNESS = final_rough;
	METALLIC = 0.0;
	SPECULAR = mix(0.48, 0.64, max(damp * 0.55, puddle_mask));
	NORMAL_MAP = blended_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;
}
