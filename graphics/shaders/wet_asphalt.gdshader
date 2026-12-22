shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Solmara — Wet Asphalt Road Shader (Godot 4.8 Forward+)
// Features Poly Haven 2K PBR maps, world-space XZ planar mapping, organic gutter
// & depression puddle masking, 3-layer concentric raindrop ripples, and weathered
// procedural Art Deco boulevard road markings.

global uniform float solmara_wetness;
global uniform float solmara_rain;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec2 uv_scale = vec2(0.18, 0.18);
uniform bool use_world_uv = true;
uniform vec3 asphalt_tint : source_color = vec3(0.92, 0.93, 0.96);
uniform float normal_scale : hint_range(0.0, 2.5) = 1.25;
uniform float puddle_threshold : hint_range(0.0, 1.0) = 0.50;
uniform float puddle_edge_softness : hint_range(0.01, 0.30) = 0.085;
uniform float gutter_puddle_boost : hint_range(0.0, 1.0) = 0.44;
uniform float ripple_strength : hint_range(0.0, 1.5) = 0.38;

uniform float road_markings_enabled : hint_range(0.0, 1.0) = 1.0;
uniform float paint_wear : hint_range(0.0, 1.0) = 0.34;
uniform vec3 yellow_line_color : source_color = vec3(0.86, 0.61, 0.14);
uniform vec3 white_line_color : source_color = vec3(0.84, 0.85, 0.86);
uniform float crosswalk_z_near = -26.0;
uniform float crosswalk_z_far = 26.0;
uniform float road_half_width = 6.0;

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

// Single raindrop ripple layer returning delicate tangent-space XY slope perturbation
vec2 rain_ripple_layer(vec2 pos, float scale, float speed, float seed) {
	vec2 uv = pos * scale + vec2(seed * 13.7, seed * 29.3);
	vec2 cell = floor(uv);
	vec2 f = uv - cell;

	vec2 rnd = hash22(cell + vec2(seed * 7.1, seed * 19.3));
	float cycle = fract(TIME * speed + rnd.x * 6.2831);
	// Drop spawns inside central region so expanding rings fade cleanly inside cell bounds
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

	float phase = delta * 42.0;
	float slope = sin(phase) * envelope;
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
	vec2 sample_uv = use_world_uv ? (xz * uv_scale) : (UV * uv_scale);

	vec3 base_albedo = texture(albedo_tex, sample_uv).rgb * asphalt_tint;
	vec3 tex_normal = texture(normal_tex, sample_uv).rgb * 2.0 - 1.0;
	tex_normal.xy *= normal_scale;
	float base_rough = clamp(texture(roughness_tex, sample_uv).g, 0.15, 1.0);

	// Subtle macro asphalt variation & tire-track polish along lanes
	float macro_var = value_noise(xz * 0.11);
	base_albedo *= mix(0.88, 1.08, macro_var);
	float tire_lane = exp(-pow(abs(abs(xz.x) - 2.05) * 1.65, 2.0));
	base_albedo *= mix(1.0, 0.90, tire_lane * 0.55);
	base_rough = mix(base_rough, base_rough * 0.86, tire_lane * 0.5);

	// --- Procedural Painted Road Markings in World XZ (road X in [-6, +6]) ---
	float paint_mask_yellow = 0.0;
	float paint_mask_white = 0.0;

	if (road_markings_enabled > 0.01 && abs(xz.x) <= road_half_width + 0.1) {
		float aa_x = max(fwidth(xz.x), 0.006);
		float aa_z = max(fwidth(xz.y), 0.006);

		// Crosswalk zones around Z = -26 and Z = +26
		float dz_near = abs(xz.y - crosswalk_z_near);
		float dz_far = abs(xz.y - crosswalk_z_far);
		float dz_cw = min(dz_near, dz_far);
		float in_cw_z = 1.0 - smoothstep(1.60 - aa_z, 1.60 + aa_z, dz_cw);
		float clear_of_cw = smoothstep(2.15 - aa_z, 2.25 + aa_z, dz_cw);

		// 1. Double Amber/Yellow Center Lines at X = +-0.14, width 0.09
		float d_center = abs(abs(xz.x) - 0.14);
		float yellow_raw = (1.0 - smoothstep(0.045 - aa_x, 0.045 + aa_x, d_center)) * clear_of_cw;

		// 2. Dashed White Edge / Parking Divider Lines at X = +-4.0
		float d_edge = abs(abs(xz.x) - 4.0);
		float edge_x = 1.0 - smoothstep(0.055 - aa_x, 0.055 + aa_x, d_edge);
		float dash_p = abs(fract(xz.y / 5.8 + 0.5) - 0.5) * 5.8;
		float dash_z = 1.0 - smoothstep(1.45 - aa_z, 1.45 + aa_z, dash_p);
		float dashed_raw = edge_x * dash_z * clear_of_cw;

		// 3. White Zebra Crosswalk Bars across X in [-5.4, +5.4], length 3.2m
		float cw_x_bounds = 1.0 - smoothstep(5.35 - aa_x, 5.45 + aa_x, abs(xz.x));
		float bar_p = abs(fract(xz.x / 0.95 + 0.5) - 0.5) * 0.95;
		float bar_x = 1.0 - smoothstep(0.24 - aa_x, 0.24 + aa_x, bar_p);
		float zebra_raw = in_cw_z * cw_x_bounds * bar_x;

		// Realistic paint weathering: asphalt porosity + tire wear + subtle cracks
		float wear_noise = fbm4(xz * 0.85 + vec2(5.2, 1.7));
		float fine_grit = value_noise(xz * 9.5);
		float asphalt_pores = smoothstep(0.22, 0.68, dot(base_albedo, vec3(0.333)) * 1.8 + fine_grit * 0.35);
		float wear_factor = clamp(
			1.0 - paint_wear * (0.45 + 0.55 * (1.0 - wear_noise)) - tire_lane * 0.28 * paint_wear,
			0.18,
			0.95
		) * mix(0.65, 1.0, asphalt_pores);

		paint_mask_yellow = clamp(yellow_raw * wear_factor * road_markings_enabled, 0.0, 0.92);
		paint_mask_white = clamp(max(dashed_raw, zebra_raw) * wear_factor * road_markings_enabled, 0.0, 0.90);
	}

	float any_paint = clamp(paint_mask_yellow + paint_mask_white, 0.0, 1.0);
	vec3 paint_albedo = mix(base_albedo, yellow_line_color, paint_mask_yellow);
	paint_albedo = mix(paint_albedo, white_line_color, paint_mask_white);
	// Subtle asphalt aggregate texture showing through paint
	float grain_mod = mix(0.88, 1.06, base_rough);
	vec3 dry_albedo = mix(base_albedo, paint_albedo * grain_mod, any_paint);
	float dry_rough = mix(base_rough, 0.56, any_paint * 0.65);

	// --- Organic Wetness & Gutter Puddle Mask ---
	float wet = clamp(solmara_wetness, 0.0, 1.0);
	float rain = clamp(solmara_rain, 0.0, 1.0);

	// Multi-octave organic road depressions + gutter pooling around abs(x) in [4.2, 5.8]
	// Road crown near center (x ~ 0) stays slightly elevated so textured damp asphalt
	// islands remain clearly visible even at solmara_rain = 1.0!
	float macro_puddle = fbm4(xz * 0.14 + vec2(3.7, -8.2));
	float micro_puddle = value_noise(xz * 0.58 - vec2(12.4, 4.1));
	float organic_depression = macro_puddle * 0.78 + micro_puddle * 0.22;

	float gutter_band = smoothstep(3.45, 4.45, abs(xz.x)) * (1.0 - smoothstep(5.65, 6.15, abs(xz.x)));
	float road_crown = exp(-pow(xz.x * 0.40, 2.0)) * 0.14;
	float puddle_field = organic_depression + gutter_band * gutter_puddle_boost - road_crown;

	// Puddle water level rises with wetness: gutters flood & organic lane puddles form while
	// ~45-55% elevated damp asphalt crown islands keep crisp Poly Haven grain & cracks exposed
	float water_level = mix(1.16, puddle_threshold - 0.035, smoothstep(0.08, 1.0, wet));
	float puddle_mask = smoothstep(
		water_level - puddle_edge_softness,
		water_level + puddle_edge_softness,
		puddle_field
	) * smoothstep(0.05, 0.22, wet);

	// Damp darkening (asphalt darkens strongly, road paint slightly less)
	float damp = clamp(wet * 1.10 + puddle_mask * 0.25, 0.0, 1.0);
	float asphalt_darken = mix(1.0, 0.44, damp);
	float paint_darken = mix(1.0, 0.68, damp);
	vec3 final_albedo = dry_albedo * mix(asphalt_darken, paint_darken, any_paint);
	// Slight cool deep absorption inside standing puddles
	final_albedo *= mix(1.0, 0.88, puddle_mask);

	// Smooth roughness transition: textured damp asphalt (0.22..0.38) vs mirror puddles (0.03..0.055)
	float damp_rough = mix(dry_rough, clamp(dry_rough * 0.46, 0.22, 0.38), damp);
	float puddle_rough = mix(0.055, 0.030, wet);
	float final_rough = mix(damp_rough, puddle_rough, puddle_mask);

	// Liquid puddle normal flattening + subtle high-frequency raindrop ripples
	vec3 flat_n = vec3(0.0, 0.0, 1.0);
	vec3 blended_n = mix(normalize(tex_normal), flat_n, puddle_mask * 0.94);

	if (rain > 0.02 && puddle_mask > 0.01) {
		float cam_dist = length(v_world_pos - CAMERA_POSITION_WORLD);
		float rip_fade = 1.0 - smoothstep(10.0, 32.0, cam_dist);
		vec2 rip_grad = compute_rain_ripples(xz, rain) * ripple_strength * puddle_mask * rip_fade;
		blended_n = normalize(vec3(blended_n.xy + rip_grad * 0.29, max(blended_n.z, 0.55)));
	}

	ALBEDO = final_albedo;
	ROUGHNESS = final_rough;
	METALLIC = 0.0;
	SPECULAR = mix(0.48, 0.64, max(damp * 0.55, puddle_mask));
	NORMAL_MAP = blended_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;
}
