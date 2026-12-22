shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Solmara — Wet Coastal Promenade / Sidewalk Shader (Godot 4.8 Forward+)
// Supports Poly Haven 2K paver/concrete PBR maps, world-space organic dampness,
// occasional sidewalk puddles, and raindrop ripples.

global uniform float solmara_wetness;
global uniform float solmara_rain;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec4 tint_color : source_color = vec4(0.95, 0.92, 0.87, 1.0);
uniform vec2 uv_scale = vec2(0.35, 0.35);
uniform bool use_world_uv = true;
uniform float normal_scale : hint_range(0.0, 2.0) = 1.0;
uniform float puddle_threshold : hint_range(0.0, 1.0) = 0.62;
uniform float puddle_edge_softness : hint_range(0.01, 0.30) = 0.09;
uniform float ripple_strength : hint_range(0.0, 1.5) = 0.35;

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

vec2 rain_ripple_layer(vec2 pos, float scale, float speed, float seed) {
	vec2 uv = pos * scale + vec2(seed * 11.3, seed * 23.9);
	vec2 cell = floor(uv);
	vec2 f = fract(uv);

	vec2 rnd = hash22(cell + vec2(seed * 5.9, seed * 17.1));
	float cycle = fract(TIME * speed + rnd.x * 6.2831);
	vec2 center = vec2(0.5) + (rnd - 0.5) * 0.24;
	vec2 diff = f - center;
	float dist = length(diff);
	if (dist < 0.001 || dist > 0.36) {
		return vec2(0.0);
	}

	float wave_front = cycle * 0.32;
	float delta = dist - wave_front;
	float envelope = exp(-delta * delta * 105.0) * (1.0 - cycle) * smoothstep(0.0, 0.08, cycle);
	envelope *= smoothstep(0.35, 0.20, dist);

	return (diff / dist) * (sin(delta * 42.0) * envelope);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 xz = v_world_pos.xz;
	vec2 sample_uv = use_world_uv ? (xz * uv_scale) : (UV * uv_scale);

	vec3 base_albedo = texture(albedo_tex, sample_uv).rgb * tint_color.rgb;
	vec3 tex_normal = texture(normal_tex, sample_uv).rgb * 2.0 - 1.0;
	tex_normal.xy *= normal_scale;
	float base_rough = clamp(texture(roughness_tex, sample_uv).g, 0.20, 1.0);

	// Subtle macro tonal patina across promenade slabs
	float patina = value_noise(xz * 0.19 + vec2(4.2, -3.1));
	base_albedo *= mix(0.90, 1.07, patina);

	float wet = clamp(solmara_wetness, 0.0, 1.0);
	float rain = clamp(solmara_rain, 0.0, 1.0);

	// Organic damp variation + occasional shallow sidewalk puddles
	float puddle_field = fbm3(xz * 0.22 + vec2(-6.1, 14.3));
	float damp_var = value_noise(xz * 0.45 + vec2(2.8, 7.5));
	float water_level = mix(1.18, puddle_threshold - 0.14, smoothstep(0.18, 1.0, wet));
	float puddle_mask = smoothstep(
		water_level - puddle_edge_softness,
		water_level + puddle_edge_softness,
		puddle_field
	) * smoothstep(0.18, 0.42, wet);

	float damp = clamp(wet * mix(0.75, 1.15, damp_var) + puddle_mask * 0.35, 0.0, 1.0);
	vec3 final_albedo = base_albedo * mix(1.0, 0.56, damp);
	final_albedo *= mix(1.0, 0.88, puddle_mask);

	float damp_rough = mix(base_rough, clamp(base_rough * 0.46, 0.22, 0.44), damp);
	float final_rough = mix(damp_rough, mix(0.055, 0.030, wet), puddle_mask);

	vec3 final_n = mix(normalize(tex_normal), vec3(0.0, 0.0, 1.0), puddle_mask * 0.94);

	if (rain > 0.02 && puddle_mask > 0.01) {
		float cam_dist = length(v_world_pos - CAMERA_POSITION_WORLD);
		float rip_fade = 1.0 - smoothstep(10.0, 28.0, cam_dist);
		mat2 rot = mat2(vec2(0.766, -0.643), vec2(0.643, 0.766));
		vec2 rip = rain_ripple_layer(xz, 3.65, 1.65, 3.1)
			+ rain_ripple_layer(rot * xz, 5.45, 2.05, 6.7) * 0.72;
		rip *= rain * ripple_strength * puddle_mask * rip_fade;
		final_n = normalize(vec3(final_n.xy + rip * 0.22, max(final_n.z, 0.55)));
	}

	ALBEDO = final_albedo;
	ROUGHNESS = final_rough;
	METALLIC = 0.0;
	SPECULAR = mix(0.46, 0.62, max(damp * 0.5, puddle_mask));
	NORMAL_MAP = final_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;
}
