shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, skip_vertex_transform;

// Solmara — Velocity-Aligned Cylindrical Billboard Rain Streak Shader (Godot 4.8 Forward+)
// Aligns every raindrop along its 3D fall velocity while facing the camera around
// the streak axis, with crisp HDR specular glint so streaks slice visibly through
// dark storm skies, streetlamp cones, and coastal neons without looking like snow.

global uniform float solmara_rain;

uniform vec3 rain_color : source_color = vec3(0.80, 0.89, 1.0);
uniform float rain_alpha : hint_range(0.0, 1.0) = 0.44;
uniform float hdr_lift : hint_range(0.5, 3.0) = 1.30;
uniform float near_fade_start = 2.6;
uniform float near_fade_end = 5.2;
uniform float far_fade_start = 16.0;
uniform float far_fade_end = 30.0;

varying float v_cam_dist;
varying float v_vert_alpha;

void vertex() {
	vec3 center_ws = MODEL_MATRIX[3].xyz;
	vec3 axis_y = MODEL_MATRIX[1].xyz;
	float scale_y = max(length(axis_y), 0.001);
	vec3 up_ws = axis_y / scale_y;
	float scale_x = max(length(MODEL_MATRIX[0].xyz), 0.001);

	vec3 to_cam_vec = CAMERA_POSITION_WORLD - center_ws;
	float dist_cam = length(to_cam_vec);
	vec3 to_cam = to_cam_vec / max(dist_cam, 0.001);

	vec3 side_raw = cross(up_ws, to_cam);
	vec3 right_ws = (dot(side_raw, side_raw) > 0.0001)
		? normalize(side_raw)
		: normalize(MODEL_MATRIX[0].xyz);

	vec3 world_vert = center_ws + right_ws * (VERTEX.x * scale_x) + up_ws * (VERTEX.y * scale_y);
	VERTEX = (VIEW_MATRIX * vec4(world_vert, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);

	v_cam_dist = dist_cam;
	v_vert_alpha = COLOR.a;
}

void fragment() {
	// Crisp slender core that survives 1080p TAA while tapering cleanly at ends
	float horiz = 1.0 - smoothstep(0.0, 0.5, abs(UV.x - 0.5));
	float core_w = pow(clamp(horiz, 0.0, 1.0), 1.35);
	float vert = pow(clamp(sin(UV.y * 3.14159265), 0.0, 1.0), 1.15);
	// Subtle bright specular rim / leading droplet bead catching lamps & neons
	float rim_sparkle = 1.0 + 0.45 * pow(clamp(horiz, 0.0, 1.0), 3.0) * smoothstep(0.10, 0.35, UV.y) * smoothstep(0.75, 0.30, UV.y);
	float mask = core_w * vert;

	float near_fade = smoothstep(near_fade_start, near_fade_end, v_cam_dist);
	float far_fade = 1.0 - smoothstep(far_fade_start, far_fade_end, v_cam_dist);
	float intensity = clamp(solmara_rain, 0.0, 1.0);

	ALBEDO = rain_color * COLOR.rgb * hdr_lift * rim_sparkle;
	ALPHA = clamp(mask * rain_alpha * near_fade * far_fade * intensity * v_vert_alpha, 0.0, 0.85);
}
