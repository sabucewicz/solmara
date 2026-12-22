shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;

// Solmara — Art Deco Glass Neon Tube Shader (Godot 4.8 Forward+, AgX-tuned)
// Fresnel-driven hot glowing core transitioning to deep saturated neon gas
// along tube edges, with vintage electrical flicker and automatic night scaling.

global uniform float solmara_night;
global uniform float solmara_rain;

uniform vec3 neon_color : source_color = vec3(1.0, 0.14, 0.48);
uniform vec3 core_color : source_color = vec3(1.0, 0.88, 0.94);
uniform float emission_strength : hint_range(0.0, 20.0) = 5.5;
uniform float flicker_amount : hint_range(0.0, 1.0) = 0.0;
uniform float flicker_speed : hint_range(0.1, 30.0) = 8.0;
uniform float min_day_glow : hint_range(0.0, 1.0) = 0.25;
uniform float core_power : hint_range(0.5, 6.0) = 2.0;

varying vec3 v_world_origin;

float hash11(float p) {
	float q = fract(p * 0.1031);
	q *= q + 33.33;
	q *= q + q;
	return fract(q);
}

void vertex() {
	v_world_origin = MODEL_MATRIX[3].xyz;
}

void fragment() {
	vec3 n_view = normalize(NORMAL);
	vec3 v_dir = normalize(VIEW);
	float ndotv = clamp(dot(n_view, v_dir), 0.0, 1.0);

	// Hot glass core at center, vivid saturated neon gas along tube edges
	float core_mask = pow(ndotv, core_power);
	float edge_boost = mix(1.18, 0.92, core_mask);
	vec3 gas_col = mix(neon_color * edge_boost, core_color, core_mask * 0.78);

	// Vintage electrical neon flicker (stuttered step-noise + subtle 60Hz hum)
	float flicker_mult = 1.0;
	if (flicker_amount > 0.001) {
		float seed = dot(v_world_origin, vec3(1.37, 2.91, 0.73));
		float t_step = floor(TIME * flicker_speed + seed * 5.0);
		float n_dip = hash11(t_step);
		float n_fast = hash11(floor(TIME * flicker_speed * 3.2 + seed * 11.0));
		float dip = (n_dip < 0.14) ? mix(0.12, 0.45, n_fast) : 1.0;
		float buzz = 0.94 + 0.06 * sin(TIME * 48.0 + seed * 19.0);
		flicker_mult = mix(1.0, dip * buzz, clamp(flicker_amount, 0.0, 1.0));
	}

	// Automatically scales from subtle daytime/sunset tube glow to radiant neon night
	float night = clamp(solmara_night, 0.0, 1.0);
	float rain = clamp(solmara_rain, 0.0, 1.0);
	float time_curve = mix(min_day_glow, 1.0, smoothstep(0.05, 0.72, night));
	float rain_pop = 1.0 + rain * 0.25;
	float final_energy = emission_strength * time_curve * rain_pop * flicker_mult;

	ALBEDO = mix(vec3(0.08, 0.08, 0.10), neon_color * 0.40, 0.45);
	EMISSION = gas_col * final_energy;
	ROUGHNESS = 0.08;
	METALLIC = 0.05;
	SPECULAR = 0.85;
}
