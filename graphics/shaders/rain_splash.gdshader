shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, skip_vertex_transform;

// Solmara — Delicate Ground Rain Micro-Splash & Coastal Spray Shader (Godot 4.8 Forward+)
// Renders fine, wispy upward splash plumes & low misty spray skimming wet pavement.

global uniform float solmara_rain;

uniform vec3 splash_color : source_color = vec3(0.74, 0.84, 0.94);
uniform float splash_alpha : hint_range(0.0, 1.0) = 0.16;

varying float v_cam_dist;
varying float v_vert_alpha;

void vertex() {
	vec3 center_ws = MODEL_MATRIX[3].xyz;
	float scale_x = max(length(MODEL_MATRIX[0].xyz), 0.001);
	float scale_y = max(length(MODEL_MATRIX[1].xyz), 0.001);

	// Cylindrical Y-vertical billboard so splash plumes always stand upright on pavement
	vec3 to_cam = CAMERA_POSITION_WORLD - center_ws;
	v_cam_dist = length(to_cam);
	vec3 flat_to_cam = vec3(to_cam.x, 0.0, to_cam.z);
	vec3 fwd = (dot(flat_to_cam, flat_to_cam) > 0.0001) ? normalize(flat_to_cam) : vec3(0.0, 0.0, 1.0);
	vec3 right_ws = normalize(cross(vec3(0.0, 1.0, 0.0), fwd));

	vec3 world_vert = center_ws + right_ws * (VERTEX.x * scale_x) + vec3(0.0, 1.0, 0.0) * (VERTEX.y * scale_y);
	VERTEX = (VIEW_MATRIX * vec4(world_vert, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);

	v_vert_alpha = COLOR.a;
}

void fragment() {
	// Soft fan-shaped micro-splash plume (no harsh polka-dot circle!)
	float dx = abs(UV.x - 0.5) * 2.0;
	float dy = 1.0 - UV.y; // 0 at ground contact, 1 at top of spray
	float fan_width = mix(0.35, 1.0, smoothstep(0.0, 0.85, dy));
	float horiz = 1.0 - smoothstep(0.0, fan_width, dx);
	float vert = smoothstep(0.0, 0.20, dy) * pow(1.0 - smoothstep(0.25, 1.0, dy), 1.6);
	float shape = horiz * horiz * vert;

	float near_fade = smoothstep(1.2, 3.0, v_cam_dist);
	float far_fade = 1.0 - smoothstep(14.0, 26.0, v_cam_dist);

	ALBEDO = splash_color * COLOR.rgb;
	ALPHA = shape * splash_alpha * near_fade * far_fade * clamp(solmara_rain, 0.0, 1.0) * v_vert_alpha;
}
