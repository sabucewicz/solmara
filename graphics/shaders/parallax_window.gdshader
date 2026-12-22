shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Solmara — 2D-to-3D Parallax Interior Mapping Window Shader (Godot 4.8 Forward+)
// Performs tangent-space ray-box intersection behind reflective coastal glass,
// generating randomized lit/unlit Art Deco hotel & apartment rooms with recessed
// ceiling lights, back-wall decor, venetian blinds/curtains, and night response.

global uniform float solmara_night;
global uniform float solmara_wetness;

uniform vec2 room_grid = vec2(1.0, 1.0);
uniform float room_depth : hint_range(0.35, 3.0) = 1.15;
uniform float lit_probability : hint_range(0.0, 1.0) = 0.64;
uniform float emission_strength : hint_range(0.0, 5.0) = 1.50;
uniform float glass_roughness : hint_range(0.01, 0.25) = 0.06;
uniform vec3 glass_tint : source_color = vec3(0.032, 0.050, 0.072);
uniform float mullion_width : hint_range(0.0, 0.12) = 0.032;
uniform vec3 mullion_color : source_color = vec3(0.09, 0.095, 0.11);
uniform float blinds_chance : hint_range(0.0, 1.0) = 0.55;
uniform float room_seed_offset = 0.0;
uniform bool flip_vertical_uv = false;

varying vec3 v_world_pos;

vec4 hash43(vec3 p) {
	vec4 p4 = fract(vec4(p.xyzx) * vec4(0.1031, 0.1030, 0.0973, 0.1099));
	p4 += dot(p4, p4.wzxy + 33.33);
	return fract((p4.xxyz + p4.yzzw) * p4.zywx);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 g_uv = UV * room_grid;
	vec2 cell_uv = fract(g_uv);
	vec2 cell_id_uv = floor(g_uv);

	// Reconstruct consistent world-space center of this window cell so both
	// individual quads, MultiMeshes, and merged facade meshes get unique rooms
	vec2 d_uv_x = dFdx(g_uv);
	vec2 d_uv_y = dFdy(g_uv);
	float det = d_uv_x.x * d_uv_y.y - d_uv_x.y * d_uv_y.x;
	vec3 cell_world_center = v_world_pos;
	if (abs(det) > 0.000001) {
		vec3 dpx = dFdx(v_world_pos);
		vec3 dpy = dFdy(v_world_pos);
		vec3 dp_du = (dpx * d_uv_y.y - dpy * d_uv_x.y) / det;
		vec3 dp_dv = (-dpx * d_uv_y.x + dpy * d_uv_x.x) / det;
		cell_world_center = v_world_pos - dp_du * (cell_uv.x - 0.5) - dp_dv * (cell_uv.y - 0.5);
	}
	vec3 room_key = floor(cell_world_center + vec3(0.37, 0.37, 0.37))
		+ vec3(cell_id_uv * 17.0, room_seed_offset * 31.0);
	vec4 rnd = hash43(room_key);
	vec4 rnd2 = hash43(room_key + vec3(19.3, 7.1, 41.7));

	// Construct robust view-space tangent basis with ceiling guaranteed at top (+Y world)
	vec3 n_view = normalize(NORMAL);
	vec3 up_view = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	vec3 up_safe = (abs(dot(n_view, up_view)) > 0.98)
		? normalize((VIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz)
		: up_view;

	vec3 t_fb = normalize(cross(up_safe, n_view));
	vec3 down_fb = normalize(cross(t_fb, n_view));

	bool has_tangents = (dot(TANGENT, TANGENT) > 0.25) && (dot(BINORMAL, BINORMAL) > 0.25);
	vec3 right_dir = has_tangents ? normalize(TANGENT) : t_fb;
	vec3 down_dir = has_tangents ? normalize(BINORMAL) : down_fb;

	bool invert_y = flip_vertical_uv;
	if (has_tangents && dot(down_dir, up_safe) > 0.0) {
		down_dir = -down_dir;
		invert_y = !invert_y;
	}
	if (invert_y) {
		cell_uv.y = 1.0 - cell_uv.y;
	}

	// Architectural frame / mullion border
	float edge_x = min(cell_uv.x, 1.0 - cell_uv.x);
	float edge_y = min(cell_uv.y, 1.0 - cell_uv.y);
	float frame_mask = 1.0 - smoothstep(mullion_width * 0.85, mullion_width * 1.15, min(edge_x, edge_y));

	// Ray-box intersection into room box [0,1] x [0,1] x [0, room_depth]
	vec3 view_dir = normalize(VIEW);
	vec3 ray_in = -view_dir;
	vec3 rd = vec3(
		dot(ray_in, right_dir),
		dot(ray_in, down_dir),
		max(dot(ray_in, -n_view), 0.02)
	);
	rd.x = (abs(rd.x) < 0.0001) ? 0.0001 : rd.x;
	rd.y = (abs(rd.y) < 0.0001) ? 0.0001 : rd.y;

	vec3 ro = vec3(cell_uv.x, cell_uv.y, 0.0);
	float tx = ((rd.x > 0.0 ? 1.0 : 0.0) - ro.x) / rd.x;
	float ty = ((rd.y > 0.0 ? 1.0 : 0.0) - ro.y) / rd.y;
	float tz = room_depth / rd.z;

	float t_hit = min(min(tx, ty), tz);
	vec3 hit = clamp(ro + rd * t_hit, vec3(0.0), vec3(1.0, 1.0, room_depth));
	float depth_n = hit.z / max(room_depth, 0.01);

	// Per-room lighting personality (~55-70% lit)
	bool is_lit = rnd.x < lit_probability;
	vec3 room_light_col = vec3(1.0, 0.72, 0.38); // Warm tungsten 2700K
	bool is_tv_room = false;
	if (rnd.y > 0.52 && rnd.y <= 0.78) {
		room_light_col = vec3(1.0, 0.84, 0.58); // Cozy amber 3100K
	} else if (rnd.y > 0.78 && rnd.y <= 0.90) {
		room_light_col = vec3(1.0, 0.44, 0.36); // Coral Art Deco lounge lamp
	} else if (rnd.y > 0.90) {
		room_light_col = vec3(0.36, 0.76, 1.0); // Cool cyan-blue TV / modern room
		is_tv_room = true;
	}

	float tv_flicker = is_tv_room
		? (0.86 + 0.14 * sin(TIME * 3.7 + rnd.z * 25.0) * sin(TIME * 8.3 + rnd.w * 40.0))
		: 1.0;
	float room_intensity = mix(0.68, 1.32, rnd.z) * tv_flicker;

	// Shade hit interior surface (ceiling, floor, back wall, or side wall)
	vec3 interior_col = vec3(0.0);
	vec3 wall_tint = mix(vec3(0.92, 0.86, 0.78), vec3(0.84, 0.88, 0.90), rnd2.x);
	float lamp_z = mix(0.35, 0.62, rnd2.y);

	if (tz <= tx && tz <= ty) {
		// Back wall
		float v_grad = mix(1.08, 0.48, hit.y);
		float h_falloff = 1.0 - 0.35 * abs(hit.x - 0.5) * 2.0;
		// Subtle framed art / headboard / doorway silhouette
		float art_box = step(0.28, hit.x) * step(hit.x, 0.72) * step(0.22, hit.y) * step(hit.y, 0.56);
		float door_box = step(0.66, hit.x) * step(hit.x, 0.88) * step(0.36, hit.y);
		float decor = (rnd2.z > 0.45) ? (1.0 - art_box * 0.28) : (1.0 - door_box * 0.32);
		float baseboard = (hit.y > 0.88) ? 0.62 : 1.0;
		interior_col = wall_tint * v_grad * h_falloff * decor * baseboard * 0.72;
	} else if (ty < tx && ty < tz) {
		if (rd.y < 0.0) {
			// Ceiling with recessed Art Deco ceiling light fixture
			float d_lamp = length(vec2((hit.x - 0.5) * 1.1, (depth_n - lamp_z) * 1.1));
			float fixture_core = 1.0 - smoothstep(0.08, 0.16, d_lamp);
			float fixture_halo = exp(-d_lamp * 3.4) * 0.75;
			float ceil_ao = mix(0.65, 1.0, smoothstep(0.0, 0.25, min(hit.x, 1.0 - hit.x)));
			interior_col = wall_tint * (0.42 + fixture_halo) * ceil_ao + vec3(2.4) * fixture_core;
		} else {
			// Warm wood / carpet floor illuminated from above
			float d_pool = length(vec2(hit.x - 0.5, depth_n - lamp_z));
			float pool = 0.40 + 0.65 * exp(-d_pool * 2.2);
			vec3 floor_tone = mix(vec3(0.46, 0.30, 0.18), vec3(0.36, 0.34, 0.32), rnd2.w);
			interior_col = floor_tone * pool * mix(0.85, 0.45, depth_n);
		}
	} else {
		// Left & right side walls with depth & corner AO
		float v_grad = mix(1.0, 0.45, hit.y);
		float depth_ao = mix(0.95, 0.52, depth_n);
		float corner_ao = smoothstep(0.0, 0.15, min(hit.y, 1.0 - hit.y));
		float baseboard = (hit.y > 0.88) ? 0.65 : 1.0;
		interior_col = wall_tint * v_grad * depth_ao * mix(0.72, 1.0, corner_ao) * baseboard * 0.65;
	}

	// Optional venetian blinds or side curtain silhouettes right behind glass
	float dressing_trans = 1.0;
	if (rnd.w < blinds_chance) {
		if (rnd2.x < 0.62) {
			// Half-lowered horizontal venetian blinds
			float blind_drop = mix(0.18, 0.54, rnd2.y);
			if (cell_uv.y < blind_drop) {
				float slat = 0.5 + 0.5 * sin(cell_uv.y * 135.0);
				dressing_trans = mix(0.16, 0.46, smoothstep(0.35, 0.75, slat));
			}
		} else {
			// Art Deco side drapes framing left and right edges
			float drape_w = mix(0.12, 0.24, rnd2.z);
			float side_d = min(cell_uv.x, 1.0 - cell_uv.x);
			float folds = 0.88 + 0.12 * sin(cell_uv.x * 55.0);
			float drape_mask = 1.0 - smoothstep(drape_w * 0.72, drape_w * 1.12, side_d);
			dressing_trans = mix(1.0, 0.22 * folds, drape_mask);
		}
	}

	// Combine lit vs unlit room radiance
	vec3 lit_radiance = interior_col * room_light_col * room_intensity * dressing_trans;
	vec3 unlit_radiance = interior_col * vec3(0.04, 0.055, 0.085) * dressing_trans;
	vec3 room_radiance = is_lit ? lit_radiance : unlit_radiance;

	// Exterior glossy coastal glass Fresnel (reflects sunset, palms & street neons)
	float ndotv = clamp(dot(n_view, view_dir), 0.0, 1.0);
	float fresnel = 0.04 + 0.96 * pow(1.0 - ndotv, 4.5);

	// Smoothly brighten interior visibility from golden sunset into neon night
	float night_scale = mix(0.24, 1.75, smoothstep(0.04, 0.82, clamp(solmara_night, 0.0, 1.0)));
	vec3 final_emission = room_radiance * emission_strength * night_scale * (1.0 - fresnel * 0.72) * (1.0 - frame_mask);

	float wet_glaze = clamp(solmara_wetness, 0.0, 1.0);
	ALBEDO = mix(glass_tint, mullion_color, frame_mask);
	EMISSION = final_emission;
	ROUGHNESS = mix(mix(glass_roughness, glass_roughness * 0.75, wet_glaze), 0.48, frame_mask);
	METALLIC = mix(0.14, 0.35, frame_mask);
	SPECULAR = mix(0.88, 0.50, frame_mask);
}
