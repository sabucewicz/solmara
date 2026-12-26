class_name AvenidaDelSol
extends Node3D
## Solmara Benchmark District Slice: Avenida del Sol, Paseo Coral & Playa Solmara.
## Pass 2 Polished Edition — razor-sharp legible AgX neon signage, aligned streetlamp
## globes with rich volumetric halos, zero prop/planter clipping, carved limestone
## seawall, sleek coastal palms, seamless horizon ocean/beach/city continuation,
## muted background skyline hierarchy, and LOD/shadow optimizations for 80–100+ FPS.

const TEX_ROOT := "res://assets/textures/"
const PH_MODELS := "res://assets/models/polyhaven/"
const GEN_MODELS := "res://assets/models/generated/"
const SHADER_ROOT := "res://graphics/shaders/"

const OCEAN_Y := -1.10
const SIDEWALK_Y := 0.16
const ROAD_Y := 0.0

@export var island_mode: bool = true

var _built: bool = false
var _tex_cache: Dictionary = {}
var _shader_cache: Dictionary = {}
var _scene_cache: Dictionary = {}
var _mat_cache: Dictionary = {}
var _skyline_overrides: Dictionary = {}

# Shared lightweight procedural meshes (prevents duplicate allocations & draw-state churn)
var _mesh_lamp_bulb: SphereMesh = null
var _mesh_festoon_bulb: SphereMesh = null
var _mesh_planter_rim: CylinderMesh = null
var _mesh_planter_soil: CylinderMesh = null

# Dynamic night/rain lighting & emissive handles
var _street_lights: Array[Dictionary] = []
var _emissive_mats: Array[Dictionary] = []
var _voxel_gis: Array[VoxelGI] = []
var _camera_presets: Dictionary = {}
var _last_night: float = -1.0
var _last_rain: float = -1.0


func _ready() -> void:
	build_street()
	# Initial sunset lighting state; main.gd pushes live updates via update_night_lights()
	# (Never call RenderingServer.global_shader_parameter_get at runtime — it stalls the render thread!)
	update_night_lights(0.35, 0.0)


func build_street() -> void:
	if _built:
		return
	_built = true

	_init_shared_materials_and_meshes()
	_build_ground_and_road()
	_build_beach_and_ocean()
	_build_architecture_and_skyline()
	_build_seawall_and_promenade()
	_build_palms_and_foliage()
	_build_street_props_and_lighting()
	_build_beach_props_and_pier()
	_build_reflection_probes_and_gi()
	_build_camera_presets()


## Smoothly scales streetlamps, neon wall-wash pools, festoon bulbs & backlit signs
## between golden sunset (subtle warm glow) and deep rainy neon night (cinematic radiance).
func update_night_lights(night_factor: float, rain_factor: float) -> void:
	var n := clampf(night_factor, 0.0, 1.0)
	var r := clampf(rain_factor, 0.0, 1.0)
	_last_night = n
	_last_rain = r

	var night_curve := smoothstep(0.05, 0.78, n)
	for entry in _street_lights:
		var light: Light3D = entry["light"]
		if not is_instance_valid(light):
			continue
		var mult := lerpf(float(entry["day_mult"]), 1.0, night_curve) * (1.0 + r * float(entry["rain_boost"]))
		light.light_energy = float(entry["base_energy"]) * mult
		if entry.has("base_fog"):
			light.light_volumetric_fog_energy = float(entry["base_fog"]) * lerpf(1.0, 1.38, r)
		light.visible = light.light_energy > 0.03

	for m_entry in _emissive_mats:
		var mat: StandardMaterial3D = m_entry["mat"]
		if mat == null:
			continue
		var mult := lerpf(float(m_entry["day_mult"]), 1.0, night_curve) * (1.0 + r * float(m_entry["rain_boost"]))
		mat.emission_energy_multiplier = float(m_entry["base_energy"]) * mult


func get_voxel_gi_nodes() -> Array[VoxelGI]:
	return _voxel_gis.duplicate()


func get_camera_presets() -> Dictionary:
	return _camera_presets.duplicate(true)


func get_camera_preset(preset_name: String) -> Dictionary:
	if _camera_presets.has(preset_name):
		return _camera_presets[preset_name]
	return _camera_presets.get("sunset", {})


# ============================================================================
# RESOURCE, MATERIAL & LOD HELPERS
# ============================================================================

func _load_tex(rel_path: String) -> Texture2D:
	var full := TEX_ROOT + rel_path
	if _tex_cache.has(full):
		return _tex_cache[full]
	var tex: Texture2D = null
	if ResourceLoader.exists(full):
		tex = load(full) as Texture2D
	_tex_cache[full] = tex
	return tex


func _load_pbr_map(tex_folder: String, stem: String) -> Texture2D:
	for ext: String in [".png", ".jpg"]:
		var p: String = tex_folder + "/" + stem + ext
		if ResourceLoader.exists(TEX_ROOT + p):
			return _load_tex(p)
	return null


func _load_shader(fname: String) -> Shader:
	var full := SHADER_ROOT + fname
	if _shader_cache.has(full):
		return _shader_cache[full]
	var sh: Shader = null
	if ResourceLoader.exists(full):
		sh = load(full) as Shader
	_shader_cache[full] = sh
	return sh


func _load_model(path: String) -> PackedScene:
	if _scene_cache.has(path):
		return _scene_cache[path]
	var sc: PackedScene = null
	if ResourceLoader.exists(path):
		sc = load(path) as PackedScene
	_scene_cache[path] = sc
	return sc


func _make_stucco_mat(tex_folder: String, tint: Color, normal_scale: float = 0.82, weathering: float = 0.56, uv_mult: float = 1.0) -> Material:
	var sh := _load_shader("art_deco_stucco.gdshader")
	var diff := _load_pbr_map(tex_folder, "diff")
	var nor := _load_pbr_map(tex_folder, "nor_gl")
	var rgh := _load_pbr_map(tex_folder, "rough")
	if sh != null:
		var sm := ShaderMaterial.new()
		sm.shader = sh
		if diff: sm.set_shader_parameter(&"albedo_tex", diff)
		if nor: sm.set_shader_parameter(&"normal_tex", nor)
		if rgh: sm.set_shader_parameter(&"roughness_tex", rgh)
		sm.set_shader_parameter(&"base_tint", tint)
		sm.set_shader_parameter(&"uv_scale", Vector2(uv_mult, uv_mult))
		sm.set_shader_parameter(&"normal_scale", normal_scale)
		sm.set_shader_parameter(&"weathering_strength", weathering)
		sm.set_shader_parameter(&"base_grime_height", 1.2)
		return sm
	var std := StandardMaterial3D.new()
	std.albedo_color = tint
	std.albedo_texture = diff
	std.normal_enabled = nor != null
	std.normal_texture = nor
	std.roughness_texture = rgh
	std.roughness = 0.80
	return std


func _make_neon_mat(color: Color, core: Color, strength: float, flicker: float = 0.0, day_glow: float = 0.28) -> Material:
	var sh := _load_shader("neon_tube.gdshader")
	if sh != null:
		var sm := ShaderMaterial.new()
		sm.shader = sh
		sm.set_shader_parameter(&"neon_color", color)
		sm.set_shader_parameter(&"core_color", core)
		sm.set_shader_parameter(&"emission_strength", strength)
		sm.set_shader_parameter(&"flicker_amount", flicker)
		sm.set_shader_parameter(&"flicker_speed", 7.5)
		sm.set_shader_parameter(&"min_day_glow", day_glow)
		sm.set_shader_parameter(&"core_power", 2.0)
		return sm
	var std := StandardMaterial3D.new()
	std.albedo_color = color
	std.emission_enabled = true
	std.emission = color
	std.emission_energy_multiplier = strength
	return std


func _make_std_pbr(color: Color, rough: float, metal: float = 0.0, tex_rel: String = "", double_sided: bool = false, alpha_blend: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if tex_rel != "":
		m.albedo_texture = _load_tex(tex_rel)
	if double_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if alpha_blend:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _register_emissive(mat: StandardMaterial3D, base_energy: float, day_mult: float = 0.35, rain_boost: float = 0.20) -> StandardMaterial3D:
	_emissive_mats.append({
		"mat": mat,
		"base_energy": base_energy,
		"day_mult": day_mult,
		"rain_boost": rain_boost,
	})
	return mat


func _init_shared_materials_and_meshes() -> void:
	# Shared procedural meshes
	_mesh_lamp_bulb = SphereMesh.new()
	_mesh_lamp_bulb.radius = 0.088
	_mesh_lamp_bulb.height = 0.176
	_mesh_lamp_bulb.radial_segments = 10
	_mesh_lamp_bulb.rings = 6

	_mesh_festoon_bulb = SphereMesh.new()
	_mesh_festoon_bulb.radius = 0.040
	_mesh_festoon_bulb.height = 0.080
	_mesh_festoon_bulb.radial_segments = 8
	_mesh_festoon_bulb.rings = 4

	_mesh_planter_rim = CylinderMesh.new()
	_mesh_planter_rim.top_radius = 0.96
	_mesh_planter_rim.bottom_radius = 1.02
	_mesh_planter_rim.height = 0.20
	_mesh_planter_rim.radial_segments = 16

	_mesh_planter_soil = CylinderMesh.new()
	_mesh_planter_soil.top_radius = 0.84
	_mesh_planter_soil.bottom_radius = 0.86
	_mesh_planter_soil.height = 0.215
	_mesh_planter_soil.radial_segments = 12

	# 1. Architectural 2K PBR Stucco & Refined Coastal Stone materials
	_mat_cache["mat_stucco_cream"] = _make_stucco_mat("beige_wall_001", Color(0.96, 0.92, 0.85), 0.78, 0.52)
	_mat_cache["mat_stucco_coral"] = _make_stucco_mat("clay_plaster", Color(1.04, 0.76, 0.67), 0.82, 0.55)
	_mat_cache["mat_stucco_terracotta"] = _make_stucco_mat("clay_plaster", Color(0.86, 0.53, 0.41), 0.85, 0.60)
	_mat_cache["mat_stucco_teal"] = _make_stucco_mat("blue_plaster_wall", Color(0.46, 0.82, 0.82), 0.84, 0.56)
	_mat_cache["mat_stucco_mint"] = _make_stucco_mat("blue_plaster_wall", Color(0.74, 0.95, 0.88), 0.75, 0.50)
	# Harmonious architectural travertine stone (softer contrast on building pilasters & sills)
	_mat_cache["mat_limestone"] = _make_stucco_mat("beige_wall_001", Color(0.86, 0.82, 0.75), 0.65, 0.45, 1.35)
	# Carved weathered coastal coral-limestone for seawall, steps, curbs & planters
	_mat_cache["mat_seawall_stone"] = _make_stucco_mat("coral_fort_wall_01", Color(0.90, 0.86, 0.80), 0.74, 0.48, 1.0)

	# 2. Architectural Metals, Glass & Shared Prop Materials
	_mat_cache["mat_concrete_dark"] = _make_std_pbr(Color(0.30, 0.32, 0.35), 0.85, 0.05)
	_mat_cache["mat_roof_tar"] = _make_std_pbr(Color(0.18, 0.19, 0.21), 0.90, 0.0)
	_mat_cache["mat_trim_bronze"] = _make_std_pbr(Color(0.45, 0.33, 0.21), 0.28, 0.88)
	_mat_cache["mat_trim_brass"] = _make_std_pbr(Color(0.84, 0.66, 0.32), 0.22, 0.94)
	_mat_cache["mat_trim_chrome"] = _make_std_pbr(Color(0.88, 0.91, 0.94), 0.12, 0.97)
	_mat_cache["mat_iron_dark"] = _make_std_pbr(Color(0.11, 0.12, 0.14), 0.38, 0.84)
	_mat_cache["mat_glass_dark"] = _make_std_pbr(Color(0.06, 0.12, 0.16, 0.72), 0.06, 0.12, "", false, true)
	_mat_cache["mat_glass_balcony"] = _make_std_pbr(Color(0.16, 0.36, 0.40, 0.44), 0.06, 0.10, "", true, true)
	_mat_cache["mat_carpet_runner"] = _make_std_pbr(Color(0.09, 0.40, 0.42), 0.92, 0.0)
	_mat_cache["mat_wood_teak"] = _make_std_pbr(Color(0.50, 0.32, 0.19), 0.56, 0.0)
	_mat_cache["mat_soil"] = _make_std_pbr(Color(0.22, 0.16, 0.12), 0.96, 0.0)

	# Shared warm lamp bulb, frosted lantern glass & festoon bulb emissive materials
	var lamp_b := _make_std_pbr(Color(1.0, 0.90, 0.72), 0.18, 0.0)
	lamp_b.emission_enabled = true
	lamp_b.emission = Color(1.0, 0.76, 0.40)
	_mat_cache["mat_lamp_bulb"] = _register_emissive(lamp_b, 6.2, 0.28, 0.25)

	var lamp_g := StandardMaterial3D.new()
	lamp_g.albedo_color = Color(1.0, 0.86, 0.64, 0.78)
	lamp_g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lamp_g.roughness = 0.22
	lamp_g.metallic = 0.04
	lamp_g.emission_enabled = true
	lamp_g.emission = Color(1.0, 0.70, 0.34)
	_mat_cache["mat_lamp_glass"] = _register_emissive(lamp_g, 1.85, 0.22, 0.30)

	var fest_b := _make_std_pbr(Color(1.0, 0.92, 0.74), 0.20, 0.0)
	fest_b.emission_enabled = true
	fest_b.emission = Color(1.0, 0.76, 0.36)
	_mat_cache["mat_festoon_bulb"] = _register_emissive(fest_b, 4.8, 0.36, 0.18)

	# Frosted backlit glass-block tower material
	var gb := _make_std_pbr(Color(0.46, 0.78, 0.82), 0.18, 0.06)
	gb.emission_enabled = true
	gb.emission = Color(0.32, 0.74, 0.80)
	_mat_cache["mat_glass_block"] = _register_emissive(gb, 1.15, 0.18, 0.18)

	# Warm recessed marquee/lobby soffit light strips
	var sof := _make_std_pbr(Color(1.0, 0.92, 0.76), 0.24, 0.0)
	sof.emission_enabled = true
	sof.emission = Color(1.0, 0.80, 0.48)
	_mat_cache["mat_soffit_warm"] = _register_emissive(sof, 2.6, 0.32, 0.18)

	# 3. 2D-to-3D Parallax Interior Windows (hero buildings + calmer skyline variant)
	var win_sh := _load_shader("parallax_window.gdshader")
	if win_sh != null:
		var wm := ShaderMaterial.new()
		wm.shader = win_sh
		wm.set_shader_parameter(&"room_grid", Vector2(1.0, 1.0))
		wm.set_shader_parameter(&"room_depth", 1.25)
		wm.set_shader_parameter(&"lit_probability", 0.66)
		wm.set_shader_parameter(&"emission_strength", 1.65)
		wm.set_shader_parameter(&"glass_roughness", 0.05)
		wm.set_shader_parameter(&"mullion_width", 0.025)
		_mat_cache["mat_window_parallax"] = wm

		var swm := ShaderMaterial.new()
		swm.shader = win_sh
		swm.set_shader_parameter(&"room_grid", Vector2(1.0, 1.0))
		swm.set_shader_parameter(&"room_depth", 1.15)
		swm.set_shader_parameter(&"lit_probability", 0.40)
		swm.set_shader_parameter(&"emission_strength", 1.15)
		swm.set_shader_parameter(&"glass_roughness", 0.08)
		swm.set_shader_parameter(&"mullion_width", 0.03)
		_mat_cache["mat_skyline_window"] = swm
	else:
		_mat_cache["mat_window_parallax"] = _make_std_pbr(Color(0.12, 0.16, 0.22), 0.08, 0.2)
		_mat_cache["mat_skyline_window"] = _mat_cache["mat_window_parallax"]

	# 4. Sculpted Glass Neon Tubes (AgX-tuned saturated colors)
	_mat_cache["mat_neon_coral"] = _make_neon_mat(Color(1.0, 0.16, 0.44), Color(1.0, 0.86, 0.92), 5.8, 0.08, 0.28)
	_mat_cache["mat_neon_cyan"] = _make_neon_mat(Color(0.06, 0.88, 1.0), Color(0.84, 0.97, 1.0), 6.0, 0.05, 0.28)
	_mat_cache["mat_neon_gold"] = _make_neon_mat(Color(1.0, 0.70, 0.20), Color(1.0, 0.94, 0.80), 5.2, 0.0, 0.26)
	_mat_cache["mat_neon_mint"] = _make_neon_mat(Color(0.16, 0.96, 0.66), Color(0.84, 1.0, 0.92), 5.4, 0.06, 0.26)

	# 5. Woven Coastal Fabrics & Backlit Transit Poster (CRITICAL: EMISSION_OP_MULTIPLY so darks stay dark!)
	_mat_cache["mat_awning_stripe_teal"] = _make_std_pbr(Color(1.0, 1.0, 1.0), 0.86, 0.0, "fabrics/awning_stripe_teal.png", true)
	_mat_cache["mat_awning_stripe_coral"] = _make_std_pbr(Color(1.0, 1.0, 1.0), 0.86, 0.0, "fabrics/awning_stripe_coral.png", true)
	_mat_cache["mat_fabric_umbrella"] = _make_std_pbr(Color(1.0, 1.0, 1.0), 0.82, 0.0, "fabrics/umbrella_stripe_coral.png", true)
	_mat_cache["mat_fabric_towel"] = _make_std_pbr(Color(0.94, 0.92, 0.86), 0.92, 0.0)

	var poster := _make_std_pbr(Color(0.92, 0.92, 0.92), 0.18, 0.0, "signs/poster_solmara_transit.png")
	poster.emission_enabled = true
	poster.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	poster.emission_texture = poster.albedo_texture
	poster.emission = Color(1.0, 1.0, 1.0)
	_mat_cache["mat_poster_transit"] = _register_emissive(poster, 0.78, 0.42, 0.14)

	# 6. Botanical Palm Bark, Crownshaft, Coconut & Wind-Swayed Fronds
	var bark := StandardMaterial3D.new()
	bark.albedo_texture = _load_pbr_map("bark_brown_02", "diff")
	bark.normal_enabled = true
	bark.normal_texture = _load_pbr_map("bark_brown_02", "nor_gl")
	bark.normal_scale = 1.05
	bark.roughness_texture = _load_pbr_map("bark_brown_02", "rough")
	bark.ao_enabled = true
	bark.ao_texture = _load_pbr_map("bark_brown_02", "ao")
	bark.albedo_color = Color(0.94, 0.88, 0.80)
	_mat_cache["mat_palm_bark"] = bark
	_mat_cache["mat_palm_crown"] = _make_std_pbr(Color(0.22, 0.44, 0.18), 0.48, 0.0)
	_mat_cache["mat_coconut"] = _make_std_pbr(Color(0.36, 0.25, 0.13), 0.72, 0.0)

	var frond_sh := _load_shader("palm_frond.gdshader")
	var frond_alb := _load_tex("foliage/palm_frond_albedo.png")
	var frond_nor := _load_tex("foliage/palm_frond_normal.png")
	if frond_sh != null:
		var fm := ShaderMaterial.new()
		fm.shader = frond_sh
		if frond_alb: fm.set_shader_parameter(&"albedo_tex", frond_alb)
		if frond_nor: fm.set_shader_parameter(&"normal_tex", frond_nor)
		fm.set_shader_parameter(&"alpha_scissor_threshold", 0.42)
		fm.set_shader_parameter(&"invert_uv_y", true)
		fm.set_shader_parameter(&"sway_strength", 1.05)
		fm.set_shader_parameter(&"flutter_strength", 1.15)
		_mat_cache["mat_palm_frond"] = fm
	else:
		var fm_std := _make_std_pbr(Color(1.0, 1.0, 1.0), 0.38, 0.0, "foliage/palm_frond_albedo.png", true)
		fm_std.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		fm_std.alpha_scissor_threshold = 0.42
		fm_std.normal_enabled = frond_nor != null
		fm_std.normal_texture = frond_nor
		_mat_cache["mat_palm_frond"] = fm_std

	# 7. Dedicated Muted Background Skyline Material Overrides (keeps visual focus on hero foreground!)
	_skyline_overrides = {
		"mat_stucco_cream": _make_stucco_mat("beige_wall_001", Color(0.56, 0.55, 0.58), 0.45, 0.35),
		"mat_stucco_coral": _make_stucco_mat("clay_plaster", Color(0.58, 0.50, 0.50), 0.45, 0.35),
		"mat_stucco_teal": _make_stucco_mat("blue_plaster_wall", Color(0.36, 0.46, 0.52), 0.45, 0.35),
		"mat_limestone": _make_stucco_mat("beige_wall_001", Color(0.50, 0.50, 0.53), 0.45, 0.35),
		"mat_window_parallax": _mat_cache["mat_skyline_window"],
		"mat_neon_gold": _make_neon_mat(Color(1.0, 0.72, 0.28), Color(1.0, 0.90, 0.72), 2.8, 0.0, 0.15),
		"mat_neon_cyan": _make_neon_mat(Color(0.14, 0.84, 0.96), Color(0.80, 0.95, 1.0), 2.8, 0.0, 0.15),
		"mat_neon_coral": _make_neon_mat(Color(0.98, 0.32, 0.50), Color(1.0, 0.84, 0.88), 2.8, 0.0, 0.15),
	}


func _make_sign_face_mat(sign_tex_rel: String, night_energy: float = 2.15, day_mult: float = 0.36) -> StandardMaterial3D:
	var tex := _load_tex(sign_tex_rel)
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	# Matte charcoal enamel stays deep dark even under grazing sunset light; EMISSION_OP_MULTIPLY lights ONLY neon letters!
	m.albedo_color = Color(0.84, 0.84, 0.86)
	m.roughness = 0.88
	m.metallic = 0.02
	m.metallic_specular = 0.16
	m.emission_enabled = true
	m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	m.emission_texture = tex
	m.emission = Color(1.0, 1.0, 1.0)
	return _register_emissive(m, night_energy, day_mult, 0.22)


func _upgrade_glb_materials(root_node: Node, custom_overrides: Dictionary = {}) -> void:
	if root_node is MeshInstance3D:
		var mi := root_node as MeshInstance3D
		var mesh := mi.mesh
		if mesh != null:
			for s_idx in range(mesh.get_surface_count()):
				var orig := mesh.surface_get_material(s_idx)
				var mname := orig.resource_name if orig != null else ""
				if custom_overrides.has(mname):
					mi.set_surface_override_material(s_idx, custom_overrides[mname])
				elif _mat_cache.has(mname):
					mi.set_surface_override_material(s_idx, _mat_cache[mname])
	for child in root_node.get_children():
		_upgrade_glb_materials(child, custom_overrides)


func _apply_lod_and_shadow(node: Node, max_dist: float = 0.0, cast_shadow: bool = true) -> void:
	if node is GeometryInstance3D:
		var gi := node as GeometryInstance3D
		if not cast_shadow:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if max_dist > 0.0:
			gi.visibility_range_end = max_dist
			gi.visibility_range_end_margin = minf(12.0, max_dist * 0.18)
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	for child in node.get_children():
		_apply_lod_and_shadow(child, max_dist, cast_shadow)


func _spawn_glb(
	parent: Node3D,
	glb_name: String,
	pos: Vector3,
	rot_y_deg: float = 0.0,
	scale_vec: Vector3 = Vector3.ONE,
	custom_overrides: Dictionary = {},
	max_dist: float = 0.0,
	cast_shadow: bool = true
) -> Node3D:
	var ps := _load_model(GEN_MODELS + glb_name)
	if ps == null:
		push_warning("Missing generated GLB: " + glb_name)
		return null
	var inst := ps.instantiate() as Node3D
	inst.position = pos
	inst.rotation_degrees = Vector3(0.0, rot_y_deg, 0.0)
	inst.scale = scale_vec
	parent.add_child(inst)
	_upgrade_glb_materials(inst, custom_overrides)
	if max_dist > 0.0 or not cast_shadow:
		_apply_lod_and_shadow(inst, max_dist, cast_shadow)
	return inst


func _spawn_polyhaven(
	parent: Node3D,
	model_id: String,
	pos: Vector3,
	rot_y_deg: float = 0.0,
	scale_vec: Vector3 = Vector3.ONE,
	keep_filter: String = "",
	hide_substr: String = "",
	inner_offset: Vector3 = Vector3.ZERO,
	max_dist: float = 0.0,
	cast_shadow: bool = true
) -> Node3D:
	var base_dir := PH_MODELS + model_id + "/"
	var chosen_path := ""
	for suffix: String in ["_2k.gltf", "_1k.gltf", ".gltf"]:
		var candidate: String = base_dir + model_id + suffix
		if ResourceLoader.exists(candidate):
			chosen_path = candidate
			break
	if chosen_path == "":
		push_warning("Missing Poly Haven glTF for: " + model_id)
		return null
	var ps := _load_model(chosen_path)
	if ps == null:
		return null

	var wrapper := Node3D.new()
	wrapper.name = model_id
	wrapper.position = pos
	wrapper.rotation_degrees = Vector3(0.0, rot_y_deg, 0.0)
	wrapper.scale = scale_vec
	parent.add_child(wrapper)

	var inst := ps.instantiate() as Node3D
	inst.position = inner_offset
	wrapper.add_child(inst)

	if keep_filter != "" or hide_substr != "":
		_filter_nodes_recursive(inst, keep_filter, hide_substr)
	if max_dist > 0.0 or not cast_shadow:
		_apply_lod_and_shadow(inst, max_dist, cast_shadow)
	return wrapper


func _filter_nodes_recursive(node: Node, keep_filter: String, hide_substr: String) -> void:
	for child in node.get_children():
		if child is Node3D:
			var cname := child.name.to_lower()
			var should_hide := false
			if hide_substr != "" and cname.contains(hide_substr.to_lower()):
				should_hide = true
			if keep_filter != "" and not cname.contains(keep_filter.to_lower()):
				if child is MeshInstance3D or child.get_child_count() == 0:
					should_hide = true
			if should_hide:
				child.visible = false
			else:
				_filter_nodes_recursive(child, keep_filter, hide_substr)


func _add_box_mesh(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, node_name: String = "Box", cast_shadow: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	if not cast_shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_plane_mesh(parent: Node3D, size: Vector2, subdiv_w: int, subdiv_d: int, pos: Vector3, mat: Material, node_name: String = "Plane", cast_shadow: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var pm := PlaneMesh.new()
	pm.size = size
	pm.subdivide_width = subdiv_w
	pm.subdivide_depth = subdiv_d
	mi.mesh = pm
	mi.material_override = mat
	mi.position = pos
	if not cast_shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


# ============================================================================
# 1. BOULEVARD WET ASPHALT, SIDEWALKS, CURBS & EXTENDED CITY GROUND
# ============================================================================

func _build_ground_and_road() -> void:
	var group := Node3D.new()
	group.name = "RoadAndSidewalks"
	add_child(group)

	var asphalt_mat: Material
	var ash := _load_shader("wet_asphalt.gdshader")
	if ash != null:
		var sm := ShaderMaterial.new()
		sm.shader = ash
		sm.set_shader_parameter(&"albedo_tex", _load_pbr_map("asphalt_02", "diff"))
		sm.set_shader_parameter(&"normal_tex", _load_pbr_map("asphalt_02", "nor_gl"))
		sm.set_shader_parameter(&"roughness_tex", _load_pbr_map("asphalt_02", "rough"))
		sm.set_shader_parameter(&"uv_scale", Vector2(0.18, 0.18))
		sm.set_shader_parameter(&"use_world_uv", true)
		sm.set_shader_parameter(&"road_half_width", 6.0)
		sm.set_shader_parameter(&"crosswalk_z_near", -26.0)
		sm.set_shader_parameter(&"crosswalk_z_far", 26.0)
		sm.set_shader_parameter(&"puddle_threshold", 0.48)
		sm.set_shader_parameter(&"gutter_puddle_boost", 0.48)
		asphalt_mat = sm
	else:
		asphalt_mat = _make_std_pbr(Color(0.16, 0.17, 0.19), 0.35)

	# In island_mode, Avenida del Sol spans Z = -96..+96 and joins IslandTerrain + RoadNetwork seamlessly!
	var road_len := 192.0 if island_mode else 480.0
	var road_subdiv_z := 40 if island_mode else 96
	_add_plane_mesh(group, Vector2(12.2, road_len), 12, road_subdiv_z, Vector3(0.0, ROAD_Y, 0.0), asphalt_mat, "AvenidaDelSolAsphalt", false)

	var sidewalk_mat: Material
	var ssh := _load_shader("wet_sidewalk.gdshader")
	if ssh != null:
		var sm := ShaderMaterial.new()
		sm.shader = ssh
		sm.set_shader_parameter(&"albedo_tex", _load_pbr_map("concrete_pavers_02", "diff"))
		sm.set_shader_parameter(&"normal_tex", _load_pbr_map("concrete_pavers_02", "nor_gl"))
		sm.set_shader_parameter(&"roughness_tex", _load_pbr_map("concrete_pavers_02", "rough"))
		sm.set_shader_parameter(&"tint_color", Color(0.95, 0.91, 0.85, 1.0))
		sm.set_shader_parameter(&"uv_scale", Vector2(0.36, 0.36))
		sm.set_shader_parameter(&"use_world_uv", true)
		sm.set_shader_parameter(&"puddle_threshold", 0.60)
		sidewalk_mat = sm
	else:
		sidewalk_mat = _make_std_pbr(Color(0.75, 0.72, 0.67), 0.65)

	_add_box_mesh(group, Vector3(5.6, 0.36, road_len), Vector3(-8.8, SIDEWALK_Y - 0.18, 0.0), sidewalk_mat, "WestSidewalk", false)
	_add_box_mesh(group, Vector3(6.6, 0.36, road_len), Vector3(9.3, SIDEWALK_Y - 0.18, 0.0), sidewalk_mat, "EastPromenade", false)

	# Carved Coastal Limestone Curbs
	var curb_mat: Material = _mat_cache["mat_seawall_stone"]
	_add_box_mesh(group, Vector3(0.24, 0.19, road_len), Vector3(-6.05, 0.085, 0.0), curb_mat, "WestCurb", false)
	_add_box_mesh(group, Vector3(0.24, 0.19, road_len), Vector3(6.05, 0.085, 0.0), curb_mat, "EastCurb", false)

	# West backing concrete apron (trimmed strictly to X=-46..-11.5 in island_mode so Distrito Central streets sit cleanly behind!)
	if island_mode:
		_add_box_mesh(group, Vector3(35.0, 0.30, 192.0), Vector3(-29.0, SIDEWALK_Y - 0.16, 0.0), sidewalk_mat, "WestCityGround", false)
	else:
		_add_box_mesh(group, Vector3(230.0, 0.30, 680.0), Vector3(-126.5, SIDEWALK_Y - 0.16, 0.0), sidewalk_mat, "WestCityGround", false)

	# Manhole Covers & Storm Drains (culled cleanly at 55–65m, no shadow casting!)
	for zm: float in [-42.0, -20.0, -2.0, 16.0, 36.0, 56.0]:
		var xm: float = -2.4 if int(absf(zm)) % 4 == 0 else 2.6
		_spawn_polyhaven(group, "water_manhole_cover", Vector3(xm, ROAD_Y + 0.005, zm), 15.0 * zm, Vector3(1.15, 1.0, 1.15), "", "", Vector3.ZERO, 60.0, false)

	for zd: float in [-48.0, -30.0, -12.0, 6.0, 24.0, 42.0, 60.0]:
		_spawn_glb(group, "storm_drain_grate.glb", Vector3(-5.66, ROAD_Y + 0.006, zd), 0.0, Vector3.ONE, {}, 55.0, false)
		_spawn_glb(group, "storm_drain_grate.glb", Vector3(5.66, ROAD_Y + 0.006, zd), 0.0, Vector3.ONE, {}, 55.0, false)


# ============================================================================
# 2. SCULPTED SANDY BEACH (WITH COASTAL HEADLANDS) & HORIZON-SPANNING OCEAN
# ============================================================================

func _beach_height(x: float, z: float) -> float:
	# Beyond |Z| > 115m, gently curve the shoreline seaward (+X headland peninsula)
	# so the beach flows naturally into coastal coves & headlands instead of a flat square edge!
	var abs_z := absf(z)
	var headland_push := smoothstep(105.0, 290.0, abs_z) * 44.0
	var x_eff := x - headland_push

	var base_y: float
	if x_eff <= 14.5:
		var t := clampf((x_eff - 12.0) / 2.5, 0.0, 1.0)
		base_y = lerpf(-0.34, -0.36, t)
	elif x_eff <= 33.0:
		var t := (x_eff - 14.5) / 18.5
		base_y = lerpf(-0.36, OCEAN_Y, pow(t, 1.18))
	elif x_eff <= 56.0:
		var t := (x_eff - 33.0) / 23.0
		base_y = lerpf(OCEAN_Y, -4.35, pow(t, 1.08))
	else:
		var t := clampf((x_eff - 56.0) / 40.0, 0.0, 1.0)
		base_y = lerpf(-4.35, -6.2, t)

	# Rise soft sandy coastal headland dunes far out at |Z| > 165m
	var headland_rise := smoothstep(155.0, 320.0, abs_z) * (1.0 - smoothstep(40.0, 92.0, x)) * 2.2
	var dune := (sin(z * 0.055 + x * 0.14) * 0.08 + cos(z * 0.13 - x * 0.09) * 0.05) * smoothstep(12.2, 16.5, x_eff) * (1.0 - smoothstep(28.0, 42.0, x_eff))
	var shore_curve := sin(z * 0.032 + 0.6) * 0.12 * smoothstep(22.0, 33.0, x_eff) * (1.0 - smoothstep(38.0, 52.0, x_eff))
	return base_y + dune + shore_curve + headland_rise


func _build_beach_and_ocean() -> void:
	if island_mode:
		# IslandTerrain owns the seamless 3.6km beach sand & 360-degree ocean in full island mode
		return
	var group := Node3D.new()
	group.name = "BeachAndOcean"
	add_child(group)

	# 1. Sculpted Subdivided Beach Terrain Mesh (X=12..120, Z=-340..+340 with curved headlands)
	var nx := 46
	var nz := 124
	var x_min := 12.0
	var x_max := 120.0
	var z_min := -340.0
	var z_max := 340.0

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var grid: Array = []
	for ix in range(nx + 1):
		var tx := float(ix) / float(nx)
		var x := lerpf(x_min, x_max, pow(tx, 1.35))
		var row: Array[Vector3] = []
		for iz in range(nz + 1):
			var tz := (float(iz) / float(nz)) * 2.0 - 1.0
			var z := signf(tz) * z_max * pow(absf(tz), 1.25)
			row.append(Vector3(x, _beach_height(x, z), z))
		grid.append(row)

	for ix in range(nx):
		for iz in range(nz):
			var p00: Vector3 = grid[ix][iz]
			var p10: Vector3 = grid[ix + 1][iz]
			var p01: Vector3 = grid[ix][iz + 1]
			var p11: Vector3 = grid[ix + 1][iz + 1]

			var verts: Array[Vector3] = [p00, p10, p11, p00, p11, p01]
			for p: Vector3 in verts:
				var eps := 0.40
				var hx := _beach_height(p.x + eps, p.z) - _beach_height(p.x - eps, p.z)
				var hz := _beach_height(p.x, p.z + eps) - _beach_height(p.x, p.z - eps)
				var nrm := Vector3(-hx, 2.0 * eps, -hz).normalized()
				st.set_normal(nrm)
				st.set_uv(Vector2(p.x * 0.22, p.z * 0.22))
				st.add_vertex(p)

	st.generate_tangents()
	var beach_mesh := st.commit()

	var sand_mat: Material
	var bsh := _load_shader("wet_beach_sand.gdshader")
	if bsh != null:
		var sm := ShaderMaterial.new()
		sm.shader = bsh
		sm.set_shader_parameter(&"albedo_tex", _load_pbr_map("coast_sand_01", "diff"))
		sm.set_shader_parameter(&"normal_tex", _load_pbr_map("coast_sand_01", "nor_gl"))
		sm.set_shader_parameter(&"roughness_tex", _load_pbr_map("coast_sand_01", "rough"))
		sm.set_shader_parameter(&"uv_scale", Vector2(0.24, 0.24))
		sm.set_shader_parameter(&"use_world_uv", true)
		sm.set_shader_parameter(&"swash_height", OCEAN_Y + 0.28)
		sm.set_shader_parameter(&"swash_wave_amp", 0.14)
		sm.set_shader_parameter(&"swash_roughness", 0.09)
		sand_mat = sm
	else:
		sand_mat = _make_std_pbr(Color(0.86, 0.78, 0.64), 0.78)

	var beach_mi := MeshInstance3D.new()
	beach_mi.name = "PlayaSolmaraSand"
	beach_mi.mesh = beach_mesh
	beach_mi.material_override = sand_mat
	beach_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	group.add_child(beach_mi)

	# 2. Horizon-Spanning Tropical Ocean Mesh (X=27..2200, Z=-1800..+1800 — ZERO cutoff corners!)
	var ocean_mat: Material
	var osh := _load_shader("tropical_ocean.gdshader")
	if osh != null:
		var om := ShaderMaterial.new()
		om.shader = osh
		om.set_shader_parameter(&"shore_taper_start", 31.0)
		om.set_shader_parameter(&"shore_taper_end", 44.0)
		om.set_shader_parameter(&"wave_height_scale", 1.0)
		om.set_shader_parameter(&"foam_depth", 0.88)
		ocean_mat = om
	else:
		ocean_mat = _make_std_pbr(Color(0.04, 0.36, 0.42), 0.08)

	var ost := SurfaceTool.new()
	ost.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ox_n := 78
	var oz_n := 118
	var ox_coords: Array[float] = []
	for ix in range(ox_n + 1):
		var t := float(ix) / float(ox_n)
		# Dense near-shore Gerstner waves (X=27..130), expanding cleanly to X=2200 horizon!
		ox_coords.append(27.0 + 2173.0 * pow(t, 2.85))
	var oz_coords: Array[float] = []
	for iz in range(oz_n + 1):
		var t := (float(iz) / float(oz_n)) * 2.0 - 1.0
		var s := signf(t)
		# Fine Z density across hero beach (-120..+120), stretching seamlessly to ±1800m horizon!
		oz_coords.append(s * 1800.0 * pow(absf(t), 2.35))

	for ix in range(ox_n):
		var x0 := ox_coords[ix]
		var x1 := ox_coords[ix + 1]
		for iz in range(oz_n):
			var z0 := oz_coords[iz]
			var z1 := oz_coords[iz + 1]
			var q: Array[Vector3] = [
				Vector3(x0, OCEAN_Y, z0),
				Vector3(x1, OCEAN_Y, z0),
				Vector3(x1, OCEAN_Y, z1),
				Vector3(x0, OCEAN_Y, z0),
				Vector3(x1, OCEAN_Y, z1),
				Vector3(x0, OCEAN_Y, z1),
			]
			for v: Vector3 in q:
				ost.set_normal(Vector3.UP)
				ost.set_uv(Vector2(v.x * 0.05, v.z * 0.05))
				ost.add_vertex(v)

	var ocean_mi := MeshInstance3D.new()
	ocean_mi.name = "TropicalOcean"
	ocean_mi.mesh = ost.commit()
	ocean_mi.material_override = ocean_mat
	ocean_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	group.add_child(ocean_mi)


# ============================================================================
# 3. HERO ART DECO ARCHITECTURE, RAZOR-SHARP NEON SIGNS & METROPOLIS SKYLINE
# ============================================================================

func _build_architecture_and_skyline() -> void:
	var group := Node3D.new()
	group.name = "ArchitectureAndSkyline"
	add_child(group)

	# --- HERO SHOWCASE WEST FACADES (X = -11.5 facing +X) ---
	# 1. Casa Coral North (Z = -51.5)
	_spawn_glb(group, "casa_coral.glb", Vector3(-11.5, SIDEWALK_Y, -51.5))

	# 2. HOTEL SOLMARA — Crown Jewel (Z = -26.0)
	_spawn_glb(group, "hotel_solmara.glb", Vector3(-11.5, SIDEWALK_Y, -26.0))
	_spawn_glb(
		group, "neon_blade_sign.glb",
		Vector3(-11.48, SIDEWALK_Y + 11.4, -20.2),
		0.0, Vector3(1.05, 1.12, 1.05),
		{"mat_sign_face": _make_sign_face_mat("signs/sign_hotel_solmara.png", 2.25, 0.36)}
	)
	for sz: float in [-27.6, -24.4]:
		for sx: float in [-10.9, -9.4]:
			var post := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.030
			cyl.bottom_radius = 0.036
			cyl.height = 0.92
			post.mesh = cyl
			post.material_override = _mat_cache["mat_trim_brass"]
			post.position = Vector3(sx, SIDEWALK_Y + 0.46, sz)
			post.visibility_range_end = 55.0
			post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			group.add_child(post)

	# 3. CLUB BRISA — Sultry Coastal Nightclub & Lounge (Z = -2.0)
	_spawn_glb(group, "club_brisa.glb", Vector3(-11.5, SIDEWALK_Y, -2.0))
	_spawn_glb(
		group, "neon_roof_sign.glb",
		Vector3(-9.18, SIDEWALK_Y + 5.18, -2.0),
		0.0, Vector3(0.84, 0.80, 0.84),
		{"mat_sign_face": _make_sign_face_mat("signs/sign_brisa_lounge.png", 2.30, 0.38)}
	)

	# 4. CAFÉ PALMA — 5-Arch Colonnade Café (Z = +20.5)
	_spawn_glb(group, "cafe_palma.glb", Vector3(-11.5, SIDEWALK_Y, 20.5))
	# Mounted flush IN FRONT OF the central 2nd-floor balcony fascia (X=-10.30) — ZERO railing occlusion!
	_spawn_glb(
		group, "neon_roof_sign.glb",
		Vector3(-10.30, SIDEWALK_Y + 5.12, 20.5),
		0.0, Vector3(0.42, 0.44, 0.68),
		{"mat_sign_face": _make_sign_face_mat("signs/sign_cafe_palma.png", 2.15, 0.38)}
	)

	# 5. CASA CORAL South + BAHÍA 24H Corner Bodega (Z = +44.5)
	_spawn_glb(group, "casa_coral.glb", Vector3(-11.5, SIDEWALK_Y, 44.5))
	_spawn_glb(
		group, "neon_roof_sign.glb",
		Vector3(-11.12, SIDEWALK_Y + 4.48, 41.2),
		0.0, Vector3(0.66, 0.54, 0.76),
		{"mat_sign_face": _make_sign_face_mat("signs/sign_bahia_24h.png", 2.15, 0.38)}
	)

	# Atmospheric recessed courtyard alley walls & iron gates closing alley sightlines cleanly!
	for za: float in [-12.5, 8.2, 33.0]:
		_add_box_mesh(group, Vector3(0.6, 8.2, 4.4), Vector3(-21.5, SIDEWALK_Y + 4.1, za), _mat_cache["mat_stucco_terracotta"], "AlleyBackWall", false)
		_add_box_mesh(group, Vector3(0.18, 2.8, 3.6), Vector3(-20.9, SIDEWALK_Y + 1.4, za), _mat_cache["mat_iron_dark"], "AlleyGate", false)

	# --- CONTINUATION BOULEVARD BLOCKS (only immediate hero edges in island_mode so highway & Distrito Central connect cleanly!) ---
	_spawn_glb(group, "cafe_palma.glb", Vector3(-11.5, SIDEWALK_Y, -75.5), 0.0, Vector3.ONE, {}, 0.0, false)
	_spawn_glb(group, "club_brisa.glb", Vector3(-11.5, SIDEWALK_Y, 66.5), 0.0, Vector3.ONE, {}, 0.0, false)
	if not island_mode:
		_spawn_glb(group, "hotel_solmara.glb", Vector3(-11.5, SIDEWALK_Y, -101.0), 0.0, Vector3.ONE, {}, 0.0, false)
		_spawn_glb(group, "casa_coral.glb", Vector3(-11.5, SIDEWALK_Y, -126.0), 0.0, Vector3.ONE, _skyline_overrides, 0.0, false)
		_spawn_glb(group, "hotel_solmara.glb", Vector3(-11.5, SIDEWALK_Y, 91.5), 0.0, Vector3.ONE, {}, 0.0, false)
		_spawn_glb(group, "casa_coral.glb", Vector3(-11.5, SIDEWALK_Y, 116.0), 0.0, Vector3.ONE, _skyline_overrides, 0.0, false)

		# Standalone Stage 2 skyline & boulevard vista caps (replaced by real Distrito Central & mountains in island_mode!)
		var skyline_specs := [
			["skyline_tower_a.glb", Vector3(-52.0, 0.0, -98.0), 0.0, Vector3(1.12, 1.24, 1.12)],
			["skyline_tower_b.glb", Vector3(-64.0, 0.0, -64.0), 90.0, Vector3(1.08, 1.04, 1.05)],
			["skyline_tower_a.glb", Vector3(-50.0, 0.0, -34.0), 0.0, Vector3(1.02, 1.12, 1.02)],
			["skyline_tower_b.glb", Vector3(-78.0, 0.0, -14.0), 0.0, Vector3(1.22, 1.30, 1.18)],
			["skyline_tower_a.glb", Vector3(-56.0, 0.0, 12.0), 90.0, Vector3(0.98, 1.08, 0.98)],
			["skyline_tower_b.glb", Vector3(-52.0, 0.0, 40.0), 0.0, Vector3(1.05, 0.98, 1.05)],
			["skyline_tower_a.glb", Vector3(-76.0, 0.0, 58.0), 0.0, Vector3(1.20, 1.34, 1.20)],
			["skyline_tower_b.glb", Vector3(-58.0, 0.0, 86.0), 90.0, Vector3(1.12, 1.12, 1.08)],
			["skyline_tower_a.glb", Vector3(-88.0, 0.0, -52.0), 0.0, Vector3(1.28, 1.42, 1.24)],
			["skyline_tower_a.glb", Vector3(-68.0, 0.0, 122.0), 0.0, Vector3(1.16, 1.20, 1.16)],
			["skyline_tower_b.glb", Vector3(-18.0, 0.0, -162.0), 14.0, Vector3(1.15, 0.88, 1.15)],
			["skyline_tower_a.glb", Vector3(-2.0, 0.0, -186.0), -12.0, Vector3(1.10, 1.05, 1.10)],
			["skyline_tower_b.glb", Vector3(16.0, 0.0, -206.0), 25.0, Vector3(1.20, 0.72, 1.15)],
			["skyline_tower_a.glb", Vector3(-34.0, 0.0, -198.0), 0.0, Vector3(1.25, 1.28, 1.25)],
			["skyline_tower_b.glb", Vector3(-16.0, 0.0, 162.0), -14.0, Vector3(1.15, 0.86, 1.15)],
			["skyline_tower_a.glb", Vector3(2.0, 0.0, 188.0), 12.0, Vector3(1.10, 1.02, 1.10)],
			["skyline_tower_b.glb", Vector3(18.0, 0.0, 208.0), -22.0, Vector3(1.18, 0.70, 1.12)],
			["skyline_tower_a.glb", Vector3(-34.0, 0.0, 198.0), 0.0, Vector3(1.22, 1.24, 1.22)],
		]
		for spec in skyline_specs:
			_spawn_glb(group, spec[0], spec[1], spec[2], spec[3], _skyline_overrides, 0.0, false)


# ============================================================================
# 4. CARVED LIMESTONE SEAWALL, BEACH STAIRS & ART DECO BUS SHELTER
# ============================================================================

func _build_seawall_and_promenade() -> void:
	var group := Node3D.new()
	group.name = "SeawallAndPromenade"
	add_child(group)

	var seawall_ov := {
		"mat_limestone": _mat_cache["mat_seawall_stone"],
		"mat_stucco_cream": _mat_cache["mat_limestone"],
	}

	# Extended continuous carved limestone seawall from Z=-163 to +163
	var seg_centers := [
		-163.0, -155.0, -147.0, -139.0, -131.0, -123.0, -115.0,
		-107.0, -99.0, -91.0, -83.0, -75.0, -67.0, -59.0, -51.0, -43.0, -35.0, -27.0, -19.0, -11.0,
		3.0, 11.0, 19.0,
		39.0, 47.0, 55.0, 63.0, 71.0, 79.0, 87.0, 95.0, 103.0,
		111.0, 119.0, 127.0, 135.0, 143.0, 151.0, 159.0,
	]
	for zs: float in seg_centers:
		if island_mode and absf(zs) > 95.0:
			continue
		var cast_sh := absf(zs) < 75.0
		_spawn_glb(group, "seawall_segment.glb", Vector3(12.5, 0.0, zs), 0.0, Vector3.ONE, seawall_ov, 0.0, cast_sh)
	# Exact 6m filler seawall bay between Z=+23 and South Stairs (+29)
	_spawn_glb(group, "seawall_segment.glb", Vector3(12.5, 0.0, 26.0), 0.0, Vector3(1.0, 1.0, 0.75), seawall_ov, 0.0, true)

	# Wide Carved Stone Beach Stairs at Z = -4.0 and Z = +32.0
	_spawn_glb(group, "seawall_stairs.glb", Vector3(12.5, 0.0, -4.0), 0.0, Vector3.ONE, seawall_ov)
	_spawn_glb(group, "seawall_stairs.glb", Vector3(12.5, 0.0, 32.0), 0.0, Vector3.ONE, seawall_ov)

	# Illuminated Art Deco 'SOLMARA TRANSIT' Bus Shelter on Paseo Coral
	_spawn_glb(group, "bus_shelter_solmara.glb", Vector3(8.6, SIDEWALK_Y, 12.5))
	_add_night_omni(group, Vector3(8.6, SIDEWALK_Y + 2.30, 13.8), Color(0.76, 0.90, 1.0), 2.2, 9.0, 0.30, 0.25, 1.2)


# ============================================================================
# 5. SLEEK BOTANICAL PALM TREES, STONE PLANTER BEDS & TROPICAL UNDERGROWTH
# ============================================================================

func _add_palm_planter_bed(parent: Node3D, pos: Vector3, seed_idx: int) -> void:
	var rim := MeshInstance3D.new()
	rim.mesh = _mesh_planter_rim
	rim.material_override = _mat_cache["mat_seawall_stone"]
	rim.position = pos + Vector3(0.0, 0.10, 0.0)
	rim.visibility_range_end = 95.0
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(rim)

	var soil := MeshInstance3D.new()
	soil.mesh = _mesh_planter_soil
	soil.material_override = _mat_cache["mat_soil"]
	soil.position = pos + Vector3(0.0, 0.105, 0.0)
	soil.visibility_range_end = 85.0
	soil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(soil)

	# Only populate lush undergrowth inside hero zone (|Z| < 65) with clean LOD cull & no tiny shadows!
	if absf(pos.z) < 62.0:
		var f_var := "fern_02_b" if (seed_idx % 2 == 0) else "fern_02_c"
		var f_off := Vector3.ZERO if (seed_idx % 2 == 0) else Vector3(-1.0, 0.0, 0.0)
		_spawn_polyhaven(parent, "fern_02", pos + Vector3(0.38, 0.19, 0.24), float(seed_idx * 47), Vector3(1.08, 1.08, 1.08), f_var, "", f_off, 52.0, false)
		_spawn_polyhaven(parent, "calathea_orbifolia_01", pos + Vector3(-0.34, 0.19, -0.26), float(seed_idx * 73), Vector3(1.25, 1.25, 1.25), "calathea_orbifolia_01_b", "", Vector3.ZERO, 48.0, false)


func _build_palms_and_foliage() -> void:
	var group := Node3D.new()
	group.name = "PalmsAndFoliage"
	add_child(group)

	# 1. Promenade Palm Row along Paseo Coral (X = +10.2) — tuned spacing for clean sunset/beach framing!
	var prom_zs := [-112.0, -96.0, -78.0, -64.0, -52.0, -40.0, -29.5, -14.5, 4.0, 21.0, 42.0, 54.0, 66.0, 82.0, 100.0, 118.0]
	var palm_pool := ["palm_curved_a.glb", "palm_tall_royal.glb", "palm_curved_b.glb"]
	for i in range(prom_zs.size()):
		var zp: float = prom_zs[i]
		var p_pos := Vector3(10.2, SIDEWALK_Y, zp)
		_add_palm_planter_bed(group, p_pos, i)
		var glb: String = palm_pool[i % palm_pool.size()]
		var yaw := 15.0 + float((i * 53) % 140) - 70.0
		var sc := 0.94 + 0.14 * float((i * 37) % 10) / 10.0
		_spawn_glb(group, glb, p_pos + Vector3(0.0, 0.14, 0.0), yaw, Vector3(sc, sc, sc), {}, 0.0, absf(zp) < 75.0)

	# 2. West Boulevard Accent Palms (X = -7.35 so planter rings sit 100% solidly on sidewalk pavers with zero curb overhang)
	var west_palms := [
		[-88.0, "palm_tall_royal.glb", -12.0, 1.02],
		[-62.5, "palm_tall_royal.glb", -15.0, 1.04],
		[-39.2, "palm_curved_a.glb", 22.0, 0.98],
		[-12.5, "palm_tall_royal.glb", -10.0, 1.06],
		[8.2, "palm_curved_a.glb", 35.0, 0.96],
		[33.2, "palm_tall_royal.glb", -18.0, 1.04],
		[56.0, "palm_curved_b.glb", 12.0, 1.00],
		[82.0, "palm_tall_royal.glb", -16.0, 1.02],
	]
	for idx in range(west_palms.size()):
		var wp = west_palms[idx]
		var p_pos := Vector3(-7.35, SIDEWALK_Y, wp[0])
		_add_palm_planter_bed(group, p_pos, idx + 40)
		_spawn_glb(group, wp[1], p_pos + Vector3(0.0, 0.14, 0.0), wp[2], Vector3(wp[3], wp[3], wp[3]), {}, 0.0, absf(wp[0]) < 75.0)

	# 3. Leaning Beachfront Palms on Playa Solmara & Distant Headland Silhouettes
	var beach_palms := [
		[17.5, -48.0, "palm_curved_b.glb", 8.0, 0.98],
		[17.8, -32.0, "palm_curved_b.glb", -10.0, 0.94],
		[20.2, -19.5, "palm_curved_a.glb", 16.0, 1.04],
		[16.2, -9.5, "palm_curved_b.glb", -6.0, 0.92],
		[19.0, 3.0, "palm_curved_a.glb", 22.0, 1.02],
		[16.4, 14.5, "palm_curved_b.glb", -18.0, 0.96],
		[20.4, 24.5, "palm_curved_a.glb", 10.0, 1.06],
		[16.8, 38.0, "palm_curved_b.glb", 20.0, 0.94],
		[19.2, 52.0, "palm_curved_a.glb", -14.0, 1.00],
		# Distant headland palm silhouettes fading into sunset coastal fog
		[24.0, 88.0, "palm_curved_b.glb", 14.0, 1.05],
		[30.0, 118.0, "palm_curved_a.glb", -10.0, 1.10],
		[26.0, -86.0, "palm_curved_b.glb", -15.0, 1.05],
		[32.0, -116.0, "palm_curved_a.glb", 12.0, 1.08],
	]
	for bp in beach_palms:
		var bx: float = bp[0]
		var bz: float = bp[1]
		var by := _beach_height(bx, bz)
		_spawn_glb(group, bp[2], Vector3(bx, by - 0.05, bz), bp[3], Vector3(bp[4], bp[4], bp[4]), {}, 0.0, absf(bz) < 70.0)

	# 4. Coastal Shrubs tucked along seawall foot (culled at 60m, no shadow casting)
	for zs: float in [-38.0, -24.0, -12.0, 6.0, 18.0, 40.0, 54.0]:
		var sx := 13.45
		var sy := _beach_height(sx, zs)
		_spawn_polyhaven(group, "shrub_01", Vector3(sx, sy - 0.03, zs), 90.0, Vector3(1.1, 1.2, 1.2), "", "", Vector3(0.55, 0.0, 0.0), 60.0, false)


# ============================================================================
# 6. STREET PROPS, CAFÉ PATIO, ALLEY DRESSING & CINEMATIC LIGHTING
# ============================================================================

func _add_night_spot(
	parent: Node3D, pos: Vector3, color: Color, energy: float,
	range_m: float, spot_angle: float, cast_shadow: bool,
	day_mult: float = 0.28, rain_boost: float = 0.34, fog_energy: float = 2.6
) -> SpotLight3D:
	var sp := SpotLight3D.new()
	sp.position = pos
	sp.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	sp.light_color = color
	sp.light_energy = energy
	sp.spot_range = range_m
	sp.spot_angle = spot_angle
	sp.spot_attenuation = 1.12
	sp.spot_angle_attenuation = 0.52
	sp.light_volumetric_fog_energy = fog_energy
	sp.shadow_enabled = cast_shadow
	if cast_shadow:
		sp.shadow_bias = 0.05
		sp.shadow_blur = 1.6
		sp.distance_fade_enabled = true
		sp.distance_fade_begin = 46.0
		sp.distance_fade_shadow = 42.0
		sp.distance_fade_length = 18.0
	parent.add_child(sp)
	_street_lights.append({
		"light": sp,
		"base_energy": energy,
		"day_mult": day_mult,
		"rain_boost": rain_boost,
		"base_fog": fog_energy,
	})
	return sp


func _add_night_omni(
	parent: Node3D, pos: Vector3, color: Color, energy: float,
	range_m: float, day_mult: float = 0.25, rain_boost: float = 0.34, fog_energy: float = 1.55
) -> OmniLight3D:
	var om := OmniLight3D.new()
	om.position = pos
	om.light_color = color
	om.light_energy = energy
	om.omni_range = range_m
	om.omni_attenuation = 1.30
	om.shadow_enabled = false
	om.light_volumetric_fog_energy = fog_energy
	parent.add_child(om)
	_street_lights.append({
		"light": om,
		"base_energy": energy,
		"day_mult": day_mult,
		"rain_boost": rain_boost,
		"base_fog": fog_energy,
	})
	return om


func _add_street_lamp(parent: Node3D, pos: Vector3, rot_y: float, cast_shadow: bool, add_spot: bool = true) -> void:
	var lamp_scale := 1.18
	var lamp_inst := _spawn_polyhaven(parent, "street_lamp_01", pos, rot_y, Vector3(lamp_scale, lamp_scale, lamp_scale), "", "", Vector3.ZERO, 130.0, cast_shadow)
	if lamp_inst != null:
		# Illuminate Poly Haven's real built-in lantern glass & filament bulb slots directly!
		_upgrade_glb_materials(lamp_inst, {
			"street_lamp_01_glass": _mat_cache["mat_lamp_glass"],
			"street_lamp_01_bulb": _mat_cache["mat_lamp_bulb"],
		})

	var bulb_y := pos.y + 3.16 * lamp_scale
	if add_spot:
		var fog_e := 2.85 if cast_shadow else 2.15
		_add_night_spot(
			parent,
			Vector3(pos.x, bulb_y - 0.14, pos.z),
			Color(1.0, 0.72, 0.40),
			8.4 if cast_shadow else 6.6,
			18.0,
			68.0,
			cast_shadow,
			0.28,
			0.36,
			fog_e
		)


func _build_street_props_and_lighting() -> void:
	var group := Node3D.new()
	group.name = "StreetPropsAndLighting"
	add_child(group)

	# 1. Boulevard Ornate Streetlamps (6 central shadow-casting hero spots + peripheral spots + distant beacons!)
	var west_lamps := [
		[-118.0, false, false], [-94.0, false, false], [-68.0, false, true], [-50.0, false, true],
		[-32.0, true, true], [-14.0, true, true], [4.0, true, true], [22.0, false, true],
		[40.0, false, true], [58.0, false, true], [84.0, false, false], [112.0, false, false],
	]
	for wl in west_lamps:
		_add_street_lamp(group, Vector3(-6.55, SIDEWALK_Y, wl[0]), 0.0, wl[1], wl[2])

	var east_lamps := [
		[-112.0, false, false], [-86.0, false, false], [-60.0, false, true], [-42.0, false, true],
		[-24.0, true, true], [-6.0, false, true], [12.0, true, true], [30.0, true, true],
		[48.0, false, true], [66.0, false, true], [92.0, false, false], [120.0, false, false],
	]
	for el in east_lamps:
		_add_street_lamp(group, Vector3(6.55, SIDEWALK_Y, el[0]), 180.0, el[1], el[2])

	# 2. Seaside Wooden Benches along Paseo Coral (all >= 2.8m clear of every palm planter!)
	for zb: float in [-46.0, -34.5, -21.5, -9.8, 0.8, 25.0, 48.0]:
		_spawn_polyhaven(group, "painted_wooden_bench", Vector3(11.05, SIDEWALK_Y, zb), -90.0, Vector3(1.12, 1.12, 1.12), "", "", Vector3.ZERO, 95.0, true)

	# 3. Café Palma Outdoor Bistro Patio (table & chair sets + cleanly tucked under-awning festoon bulbs!)
	var patio_spots := [
		Vector3(-9.7, SIDEWALK_Y, 12.2),
		Vector3(-9.7, SIDEWALK_Y, 16.4),
		Vector3(-9.7, SIDEWALK_Y, 20.5),
		Vector3(-9.7, SIDEWALK_Y, 24.6),
		Vector3(-9.7, SIDEWALK_Y, 28.8),
		Vector3(-12.6, SIDEWALK_Y, 14.2),
		Vector3(-12.6, SIDEWALK_Y, 22.6),
		Vector3(-12.6, SIDEWALK_Y, 26.8),
	]
	for i in range(patio_spots.size()):
		_spawn_polyhaven(group, "outdoor_table_chair_set_01", patio_spots[i], 90.0 + float((i % 3) * 14 - 14), Vector3(1.06, 1.06, 1.06), "", "", Vector3.ZERO, 80.0, true)

	# Warm hanging festoon bulbs cleanly tucked UNDER the colonnade awnings (X=-10.85, Y=2.55, Z=11.4..29.6 — zero awning clipping!)
	for k in range(14):
		var t := float(k) / 13.0
		var zf := lerpf(11.4, 29.6, t)
		var sag := sin(fmod(t * 4.0, 1.0) * PI) * 0.12
		var mi := MeshInstance3D.new()
		mi.mesh = _mesh_festoon_bulb
		mi.material_override = _mat_cache["mat_festoon_bulb"]
		mi.position = Vector3(-10.85, SIDEWALK_Y + 2.55 - sag, zf)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 70.0
		group.add_child(mi)

	# 4. Potted Tropical Plants flanking entrances & café arcade (clean LOD cull)
	var potted1_pos := [
		Vector3(-10.8, SIDEWALK_Y, -30.2), Vector3(-10.8, SIDEWALK_Y, -21.8),
		Vector3(-10.8, SIDEWALK_Y, -5.8), Vector3(-10.8, SIDEWALK_Y, 1.8),
		Vector3(-11.0, SIDEWALK_Y, 10.2), Vector3(-11.0, SIDEWALK_Y, 30.8),
	]
	for p1: Vector3 in potted1_pos:
		_spawn_polyhaven(group, "potted_plant_01", p1, 25.0, Vector3(1.12, 1.12, 1.12), "", "", Vector3.ZERO, 72.0, false)

	var potted2_pos := [
		Vector3(-10.6, SIDEWALK_Y, -28.0), Vector3(-10.6, SIDEWALK_Y, -24.0),
		Vector3(-10.8, SIDEWALK_Y, 14.3), Vector3(-10.8, SIDEWALK_Y, 18.4),
		Vector3(-10.8, SIDEWALK_Y, 22.6), Vector3(-10.8, SIDEWALK_Y, 26.7),
		Vector3(7.4, SIDEWALK_Y, 9.6), Vector3(7.4, SIDEWALK_Y, 15.6),
	]
	for p2: Vector3 in potted2_pos:
		_spawn_polyhaven(group, "potted_plant_02", p2, -15.0, Vector3(1.10, 1.10, 1.10), "", "", Vector3.ZERO, 68.0, false)

	# 5. Urban Street Furniture — AUDITED >= 3.0m CLEARANCE FROM EVERY PALM PLANTER!
	# West planters sit at Z = [-62.5, -39.2, -12.5, +8.2, +33.2, +56.0]
	for zt: float in [-35.5, -9.0, 4.8, 36.8]:
		_spawn_polyhaven(group, "metal_trash_can", Vector3(-6.75, SIDEWALK_Y, zt), 15.0, Vector3.ONE, "", "rust", Vector3(-0.5, 0.0, 0.0), 75.0, true)
	for zt: float in [-18.5, 16.5, 36.5]:
		_spawn_polyhaven(group, "metal_trash_can", Vector3(7.1, SIDEWALK_Y, zt), 180.0, Vector3.ONE, "", "rust", Vector3(-0.5, 0.0, 0.0), 75.0, true)

	# Fire hydrants >= 3.4m clear of all palm planters
	_spawn_polyhaven(group, "fire_hydrant", Vector3(-6.50, SIDEWALK_Y, 11.8), 90.0, Vector3(1.05, 1.05, 1.05), "", "aged", Vector3(0.3, 0.0, 0.0), 65.0, true)
	_spawn_polyhaven(group, "fire_hydrant", Vector3(-6.50, SIDEWALK_Y, -43.0), 90.0, Vector3(1.05, 1.05, 1.05), "", "aged", Vector3(0.3, 0.0, 0.0), 65.0, true)

	# Utility Boxes neatly against alley side walls
	_spawn_polyhaven(group, "utility_box_01", Vector3(-11.2, SIDEWALK_Y, 8.2), 90.0, Vector3(1.08, 1.08, 1.08), "", "", Vector3.ZERO, 65.0, false)
	_spawn_polyhaven(group, "utility_box_01", Vector3(-11.2, SIDEWALK_Y, -12.6), 90.0, Vector3(1.08, 1.08, 1.08), "", "", Vector3.ZERO, 65.0, false)

	# Wall Sconces on Café Palma piers & alleyway walls (NO detached floating bulbs!)
	for zs: float in [10.0, 14.2, 18.4, 22.6, 26.8, 31.0]:
		_spawn_polyhaven(group, "industrial_wall_sconce", Vector3(-11.45, SIDEWALK_Y + 2.55, zs), 90.0, Vector3(1.22, 1.22, 1.22), "", "", Vector3.ZERO, 55.0, false)
	_spawn_polyhaven(group, "industrial_wall_sconce", Vector3(-13.8, SIDEWALK_Y + 2.85, 7.05), 0.0, Vector3(1.25, 1.25, 1.25), "", "", Vector3.ZERO, 55.0, false)
	_spawn_polyhaven(group, "industrial_wall_sconce", Vector3(-13.8, SIDEWALK_Y + 2.85, -11.05), 180.0, Vector3(1.25, 1.25, 1.25), "", "", Vector3.ZERO, 55.0, false)

	# Exterior AC Units mounted on alley walls
	_spawn_polyhaven(group, "exterior_aircon_unit", Vector3(-14.2, SIDEWALK_Y + 3.8, 9.2), 180.0, Vector3(1.08, 1.08, 1.08), "", "rusted", Vector3(0.5, 0.0, 0.0), 65.0, false)
	_spawn_polyhaven(group, "exterior_aircon_unit", Vector3(-16.0, SIDEWALK_Y + 6.4, 9.2), 180.0, Vector3(1.08, 1.08, 1.08), "", "rusted", Vector3(0.5, 0.0, 0.0), 65.0, false)
	_spawn_polyhaven(group, "exterior_aircon_unit", Vector3(-14.5, SIDEWALK_Y + 4.2, -13.7), 0.0, Vector3(1.08, 1.08, 1.08), "", "rusted", Vector3(0.5, 0.0, 0.0), 65.0, false)

	# Security Cameras guarding entrances
	_spawn_polyhaven(group, "security_camera_01", Vector3(-11.4, SIDEWALK_Y + 3.9, 5.2), 55.0, Vector3(1.08, 1.08, 1.08), "", "", Vector3.ZERO, 45.0, false)
	_spawn_polyhaven(group, "security_camera_01", Vector3(-11.4, SIDEWALK_Y + 3.8, 35.8), 125.0, Vector3(1.08, 1.08, 1.08), "", "", Vector3.ZERO, 45.0, false)

	# 6. Vivid Architectural Neon Wall-Wash & Wet-Asphalt Reflection Accent Pools (non-shadow)
	# Hotel Solmara coral blade wash + warm gold lobby entrance + cyan tower crown
	_add_night_omni(group, Vector3(-8.2, SIDEWALK_Y + 10.6, -20.2), Color(1.0, 0.22, 0.48), 8.2, 20.0, 0.26, 0.40, 1.85)
	_add_night_omni(group, Vector3(-9.0, SIDEWALK_Y + 3.5, -26.0), Color(1.0, 0.76, 0.44), 6.2, 15.0, 0.32, 0.28, 1.50)
	_add_night_omni(group, Vector3(-8.6, SIDEWALK_Y + 20.5, -26.0), Color(0.14, 0.88, 1.0), 5.8, 17.5, 0.22, 0.32, 1.50)

	# Club Brisa electric cyan & hot magenta marquee wash pouring straight onto wet puddles!
	_add_night_omni(group, Vector3(-7.4, SIDEWALK_Y + 5.6, -2.0), Color(0.10, 0.88, 1.0), 8.4, 18.5, 0.28, 0.42, 2.0)
	_add_night_omni(group, Vector3(-9.4, SIDEWALK_Y + 3.3, -2.0), Color(1.0, 0.18, 0.56), 6.2, 14.5, 0.28, 0.38, 1.65)

	# Café Palma warm golden arcade & patio glow + mint cornice accent
	_add_night_omni(group, Vector3(-9.2, SIDEWALK_Y + 3.0, 15.2), Color(1.0, 0.75, 0.36), 4.8, 12.5, 0.35, 0.26, 1.35)
	_add_night_omni(group, Vector3(-9.2, SIDEWALK_Y + 3.0, 25.4), Color(1.0, 0.75, 0.36), 4.8, 12.5, 0.35, 0.26, 1.35)
	_add_night_omni(group, Vector3(-8.8, SIDEWALK_Y + 6.4, 20.5), Color(0.28, 0.96, 0.68), 3.8, 13.5, 0.26, 0.28, 1.25)

	# Casa Coral / Bahía 24H turquoise bodega storefront & frosted stairwell glow
	_add_night_omni(group, Vector3(-8.5, SIDEWALK_Y + 4.4, 41.0), Color(0.18, 0.92, 0.88), 5.6, 15.0, 0.28, 0.34, 1.50)
	_add_night_omni(group, Vector3(-9.2, SIDEWALK_Y + 11.0, 51.0), Color(0.36, 0.84, 0.88), 4.4, 14.5, 0.24, 0.28, 1.30)
	_add_night_omni(group, Vector3(-8.5, SIDEWALK_Y + 4.4, -55.0), Color(0.18, 0.92, 0.88), 5.0, 14.5, 0.28, 0.30, 1.40)

	# Moody warm alley bounce right below alley sconces (X=-13.8)
	_add_night_omni(group, Vector3(-13.8, SIDEWALK_Y + 2.6, 8.0), Color(1.0, 0.64, 0.30), 3.6, 9.5, 0.32, 0.28, 1.55)
	_add_night_omni(group, Vector3(-13.8, SIDEWALK_Y + 2.6, -12.4), Color(0.95, 0.56, 0.34), 3.4, 9.5, 0.32, 0.28, 1.55)


# ============================================================================
# 7. BEACH PROPS, COASTAL ROCK HEADLANDS & MODULAR WOODEN PIER
# ============================================================================

func _build_beach_props_and_pier() -> void:
	var group := Node3D.new()
	group.name = "BeachPropsAndPier"
	add_child(group)

	# 1. Beach Lounger & Striped Scalloped Umbrella Sets on warm dry sand
	var lounger_coords := [
		[19.2, -25.0, -8.0],
		[21.0, -14.5, 6.0],
		[19.8, -1.5, -5.0],
		[21.4, 9.0, 8.0],
		[19.5, 19.5, -10.0],
		[21.2, 29.5, 5.0],
	]
	for lc in lounger_coords:
		var lx: float = lc[0]
		var lz: float = lc[1]
		var ly := _beach_height(lx, lz)
		_spawn_glb(group, "beach_lounger_set.glb", Vector3(lx, ly - 0.04, lz), lc[2], Vector3.ONE, {}, 135.0, true)

	# 2. Poly Haven Modular Wooden Pier extending out into the surf (Z = +44.0)
	var pier_root := Node3D.new()
	pier_root.name = "SolmaraWoodenPier"
	pier_root.position = Vector3(17.5, OCEAN_Y - 1.32, 44.0)
	group.add_child(pier_root)

	for seg_i in range(3):
		var seg_x := float(seg_i) * 8.65
		var p_node := _spawn_polyhaven(
			pier_root, "modular_wooden_pier",
			Vector3(seg_x, 0.0, 0.0),
			-90.0, Vector3(1.15, 1.05, 1.05),
			"section_0", "", Vector3.ZERO, 0.0, seg_i < 2
		)
		if p_node != null:
			_filter_nodes_recursive(p_node, "", "section_05")
			_filter_nodes_recursive(p_node, "", "poles")
			_filter_nodes_recursive(p_node, "", "planks")

	var pier_tip_pos := Vector3(44.5, OCEAN_Y + 1.85, 44.0)
	var pier_bulb := MeshInstance3D.new()
	pier_bulb.mesh = _mesh_lamp_bulb
	pier_bulb.material_override = _mat_cache["mat_lamp_bulb"]
	pier_bulb.position = pier_tip_pos
	pier_bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	group.add_child(pier_bulb)
	_add_night_omni(group, pier_tip_pos, Color(1.0, 0.74, 0.36), 5.0, 15.0, 0.32, 0.25, 1.45)

	# 3. Coastal Rock Headland Formations framing North & South coves (shadow off on distant rocks!)
	_spawn_polyhaven(group, "coast_rocks_01", Vector3(33.0, OCEAN_Y - 0.12, -58.0), 32.0, Vector3(0.32, 0.65, 0.32), "", "", Vector3.ZERO, 0.0, false)
	_spawn_polyhaven(group, "coast_rocks_02", Vector3(42.0, OCEAN_Y - 0.15, -108.0), -18.0, Vector3(0.45, 0.85, 0.45), "", "", Vector3.ZERO, 0.0, false)
	_spawn_polyhaven(group, "coast_rocks_02", Vector3(32.0, OCEAN_Y - 0.10, 68.0), 115.0, Vector3(0.34, 0.68, 0.34), "", "", Vector3.ZERO, 0.0, false)
	_spawn_polyhaven(group, "coast_rocks_01", Vector3(46.0, OCEAN_Y - 0.10, 118.0), -42.0, Vector3(0.48, 0.90, 0.48), "", "", Vector3.ZERO, 0.0, false)


# ============================================================================
# 8. STRATEGIC REFLECTION PROBES & TOGGLEABLE VOXELGI
# ============================================================================

func _build_reflection_probes_and_gi() -> void:
	var gi_group := Node3D.new()
	gi_group.name = "ProbesAndGI"
	add_child(gi_group)

	var probe_specs := [
		["ReflectionProbeNorth", Vector3(-1.0, 4.5, -34.0), Vector3(32.0, 18.0, 46.0)],
		["ReflectionProbeCenter", Vector3(-1.0, 4.5, -2.0), Vector3(32.0, 18.0, 44.0)],
		["ReflectionProbeSouth", Vector3(-1.0, 4.5, 30.0), Vector3(32.0, 18.0, 46.0)],
		["ReflectionProbeBeach", Vector3(16.0, 5.0, 4.0), Vector3(36.0, 18.0, 96.0)],
	]
	for ps in probe_specs:
		var rp := ReflectionProbe.new()
		rp.name = ps[0]
		rp.position = ps[1]
		rp.size = ps[2]
		rp.update_mode = ReflectionProbe.UPDATE_ONCE
		rp.box_projection = true
		rp.enable_shadows = false
		rp.intensity = 0.92
		rp.blend_distance = 6.0
		rp.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
		gi_group.add_child(rp)

	var vgi := VoxelGI.new()
	vgi.name = "StreetVoxelGI"
	vgi.position = Vector3(-4.0, 14.0, 0.0)
	vgi.size = Vector3(68.0, 34.0, 130.0)
	vgi.subdiv = VoxelGI.SUBDIV_128
	vgi.visible = false
	gi_group.add_child(vgi)
	_voxel_gis.append(vgi)


# ============================================================================
# 9. SIX REFINED CINEMATIC SHOWCASE CAMERA PRESETS
# ============================================================================

func _build_camera_presets() -> void:
	var cam_root := Node3D.new()
	cam_root.name = "CameraPresets"
	add_child(cam_root)

	var defs := {
		"sunset": {
			"pos": Vector3(1.1, 1.75, 31.2),
			"target": Vector3(-4.0, 4.7, -18.0),
			"fov": 60.0,
			"label": "Avenida del Sol — Zachód słońca",
		},
		"boulevard_hero": {
			"pos": Vector3(1.1, 1.75, 31.2),
			"target": Vector3(-4.0, 4.7, -18.0),
			"fov": 60.0,
			"label": "Avenida del Sol — Hero Boulevard",
		},
		"night": {
			"pos": Vector3(-0.6, 1.65, -40.0),
			"target": Vector3(-3.2, 4.8, 12.0),
			"fov": 60.0,
			"label": "Avenida del Sol — Neonowa noc",
		},
		"rain_night": {
			"pos": Vector3(2.4, 1.15, 22.0),
			"target": Vector3(-7.2, 4.8, -15.0),
			"fov": 58.0,
			"label": "Avenida del Sol — Deszczowa noc",
		},
		"beach_sunset": {
			"pos": Vector3(11.35, 2.35, -23.5),
			"target": Vector3(24.0, 1.0, 22.0),
			"fov": 61.0,
			"label": "Paseo Coral & Plaża — Zachód słońca",
		},
		"alley_detail": {
			"pos": Vector3(-4.4, 1.65, 13.5),
			"target": Vector3(-10.8, 2.6, 4.5),
			"fov": 56.0,
			"label": "Detale — Café Palma & Club Brisa",
		},
		"overview": {
			"pos": Vector3(29.0, 16.5, -48.0),
			"target": Vector3(-4.0, 4.2, 4.0),
			"fov": 56.0,
			"label": "Panorama dzielnicy — Solmara",
		},
	}

	_camera_presets = defs
	for key in defs.keys():
		var d: Dictionary = defs[key]
		var m := Marker3D.new()
		m.name = key
		cam_root.add_child(m)
		m.look_at_from_position(d["pos"], d["target"], Vector3.UP)
		m.set_meta("target", d["target"])
		m.set_meta("fov", d["fov"])
		m.set_meta("label", d["label"])
