class_name IslandPropLibrary
extends RefCounted
## Shared PBR material library, shader binder, model cache, and MultiMesh mesh
## extractor for the 3.6 km x 3.6 km Isla Solmara open-world populator.

const TEX_ROOT := "res://assets/textures/"
const PH_MODELS := "res://assets/models/polyhaven/"
const GEN_MODELS := "res://assets/models/generated/"
const ISLAND_MODELS := "res://assets/models/generated_island/"
const SHADER_ROOT := "res://graphics/shaders/"

var _tex_cache: Dictionary = {}
var _shader_cache: Dictionary = {}
var _scene_cache: Dictionary = {}
var _mesh_cache: Dictionary = {}
var mat_cache: Dictionary = {}
var emissive_mats: Array[Dictionary] = []

var beacon_red_mat: StandardMaterial3D = null
var lighthouse_beacon_mat: StandardMaterial3D = null


func initialize() -> void:
	if not mat_cache.is_empty():
		return
	_build_materials()


func load_tex(rel_path: String) -> Texture2D:
	var full := TEX_ROOT + rel_path
	if _tex_cache.has(full):
		return _tex_cache[full]
	var tex: Texture2D = null
	if ResourceLoader.exists(full):
		tex = load(full) as Texture2D
	_tex_cache[full] = tex
	return tex


func load_pbr_map(tex_folder: String, stem: String) -> Texture2D:
	for ext: String in [".png", ".jpg"]:
		var p: String = tex_folder + "/" + stem + ext
		if ResourceLoader.exists(TEX_ROOT + p):
			return load_tex(p)
	return null


func load_shader(fname: String) -> Shader:
	var full := SHADER_ROOT + fname
	if _shader_cache.has(full):
		return _shader_cache[full]
	var sh: Shader = null
	if ResourceLoader.exists(full):
		sh = load(full) as Shader
	_shader_cache[full] = sh
	return sh


func load_scene(full_path: String) -> PackedScene:
	if _scene_cache.has(full_path):
		return _scene_cache[full_path]
	var sc: PackedScene = null
	if ResourceLoader.exists(full_path):
		sc = load(full_path) as PackedScene
	_scene_cache[full_path] = sc
	return sc


func resolve_polyhaven_path(model_id: String) -> String:
	var base_dir := PH_MODELS + model_id + "/"
	for suffix: String in ["_2k.gltf", "_1k.gltf", ".gltf"]:
		var candidate: String = base_dir + model_id + suffix
		if ResourceLoader.exists(candidate):
			return candidate
	return ""


func _register_emissive(mat: StandardMaterial3D, base_energy: float, day_mult: float = 0.34, rain_boost: float = 0.22) -> StandardMaterial3D:
	emissive_mats.append({
		"mat": mat,
		"base_energy": base_energy,
		"day_mult": day_mult,
		"rain_boost": rain_boost,
	})
	return mat


func _make_stucco(tex_folder: String, tint: Color, normal_scale: float = 0.78, weathering: float = 0.50, uv_mult: float = 1.0) -> Material:
	var sh := load_shader("art_deco_stucco.gdshader")
	var diff := load_pbr_map(tex_folder, "diff")
	var nor := load_pbr_map(tex_folder, "nor_gl")
	var rgh := load_pbr_map(tex_folder, "rough")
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


func _make_pbr_textured(tex_folder: String, tint: Color, rough: float = 0.78, metal: float = 0.0, normal_scale: float = 0.9, uv_scale: Vector3 = Vector3.ONE, use_vertex_color: bool = false, double_sided: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.albedo_texture = load_pbr_map(tex_folder, "diff")
	var nor := load_pbr_map(tex_folder, "nor_gl")
	if nor != null:
		m.normal_enabled = true
		m.normal_texture = nor
		m.normal_scale = normal_scale
	var rgh := load_pbr_map(tex_folder, "rough")
	if rgh != null:
		m.roughness_texture = rgh
		m.roughness = 1.0
	else:
		m.roughness = rough
	var ao := load_pbr_map(tex_folder, "ao")
	if ao != null:
		m.ao_enabled = true
		m.ao_texture = ao
		m.ao_light_affect = 0.45
	m.metallic = metal
	m.uv1_scale = uv_scale
	m.vertex_color_use_as_albedo = use_vertex_color
	if double_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _make_std(color: Color, rough: float, metal: float = 0.0, tex_rel: String = "", double_sided: bool = false, alpha_blend: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if tex_rel != "":
		m.albedo_texture = load_tex(tex_rel)
	if double_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if alpha_blend:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _make_neon(color: Color, core: Color, strength: float, flicker: float = 0.0, day_glow: float = 0.26) -> Material:
	var sh := load_shader("neon_tube.gdshader")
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


func make_sign_mat(sign_tex_rel: String, night_energy: float = 2.15, day_mult: float = 0.36) -> StandardMaterial3D:
	var key := "sign::" + sign_tex_rel
	if mat_cache.has(key):
		return mat_cache[key]
	var tex := load_tex(sign_tex_rel)
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.albedo_color = Color(0.86, 0.86, 0.88)
	m.roughness = 0.20
	m.metallic = 0.06
	m.emission_enabled = true
	m.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	m.emission_texture = tex
	m.emission = Color(1.0, 1.0, 1.0)
	_register_emissive(m, night_energy, day_mult, 0.22)
	mat_cache[key] = m
	return m


func _build_materials() -> void:
	# 1. Stucco, Colonial Plaster & Carved Coastal Stone
	mat_cache["mat_stucco_cream"] = _make_stucco("beige_wall_001", Color(0.95, 0.91, 0.84), 0.76, 0.48)
	mat_cache["mat_stucco_coral"] = _make_stucco("clay_plaster", Color(1.02, 0.75, 0.66), 0.80, 0.52)
	mat_cache["mat_stucco_terracotta"] = _make_stucco("clay_plaster", Color(0.86, 0.52, 0.40), 0.84, 0.56)
	mat_cache["mat_stucco_ochre"] = _make_stucco("clay_plaster", Color(0.96, 0.80, 0.50), 0.80, 0.52)
	mat_cache["mat_stucco_teal"] = _make_stucco("blue_plaster_wall", Color(0.46, 0.80, 0.80), 0.82, 0.54)
	mat_cache["mat_stucco_mint"] = _make_stucco("blue_plaster_wall", Color(0.74, 0.94, 0.86), 0.74, 0.48)
	mat_cache["mat_limestone"] = _make_stucco("beige_wall_001", Color(0.86, 0.82, 0.75), 0.66, 0.45, 1.25)
	mat_cache["mat_seawall_stone"] = _make_stucco("coral_fort_wall_01", Color(0.89, 0.85, 0.79), 0.75, 0.48, 1.0)
	mat_cache["mat_cobblestone"] = _make_pbr_textured("cobblestone_pavement", Color(0.92, 0.89, 0.84), 0.82, 0.0, 0.95, Vector3(12.0, 12.0, 1.0))

	# 2. New Island PBR Materials (Terracotta Clay Roof, Corrugated Industrial Steel, Tinted Containers!)
	mat_cache["mat_roof_terracotta"] = _make_pbr_textured("clay_roof_tiles_02", Color(1.02, 0.92, 0.86), 0.78, 0.0, 1.05)
	mat_cache["mat_corrugated"] = _make_pbr_textured("corrugated_iron_02", Color(0.74, 0.78, 0.82), 0.50, 0.62, 0.95)
	mat_cache["mat_container"] = _make_pbr_textured("corrugated_iron_02", Color(1.0, 1.0, 1.0), 0.48, 0.42, 0.85, Vector3.ONE, true)
	mat_cache["mat_wood_weathered"] = _make_pbr_textured("bark_brown_02", Color(0.72, 0.64, 0.54), 0.86, 0.0, 0.70)
	mat_cache["mat_roof_thatch"] = _make_pbr_textured("bark_brown_02", Color(0.86, 0.74, 0.46), 0.94, 0.0, 0.95, Vector3(1.5, 1.5, 1.0), false, true)

	# 3. Metals, Paints, Glass & Coastal Props
	mat_cache["mat_concrete_dark"] = _make_std(Color(0.32, 0.34, 0.37), 0.84, 0.05)
	mat_cache["mat_roof_tar"] = _make_std(Color(0.18, 0.19, 0.21), 0.90, 0.0)
	mat_cache["mat_helipad"] = _make_std(Color(0.24, 0.26, 0.29), 0.82, 0.0)
	mat_cache["mat_trim_bronze"] = _make_std(Color(0.45, 0.33, 0.21), 0.28, 0.88)
	mat_cache["mat_trim_brass"] = _make_std(Color(0.84, 0.66, 0.32), 0.22, 0.94)
	mat_cache["mat_trim_chrome"] = _make_std(Color(0.88, 0.91, 0.94), 0.12, 0.97)
	mat_cache["mat_iron_dark"] = _make_std(Color(0.12, 0.13, 0.15), 0.38, 0.84)
	mat_cache["mat_glass_dark"] = _make_std(Color(0.06, 0.12, 0.16, 0.74), 0.06, 0.12, "", false, true)
	mat_cache["mat_glass_balcony"] = _make_std(Color(0.16, 0.36, 0.40, 0.44), 0.06, 0.10, "", true, true)
	mat_cache["mat_wood_teak"] = _make_std(Color(0.48, 0.30, 0.18), 0.56, 0.0)
	mat_cache["mat_crane_red"] = _make_std(Color(0.84, 0.25, 0.14), 0.38, 0.55)
	mat_cache["mat_tower_red"] = _make_std(Color(0.86, 0.17, 0.14), 0.38, 0.58)
	mat_cache["mat_tower_white"] = _make_std(Color(0.93, 0.93, 0.91), 0.46, 0.12)
	mat_cache["mat_hull_blue"] = _make_std(Color(0.16, 0.44, 0.58), 0.50, 0.05)
	mat_cache["mat_hull_red"] = _make_std(Color(0.74, 0.20, 0.18), 0.54, 0.05)
	mat_cache["mat_awning_stripe_teal"] = _make_std(Color(1.0, 1.0, 1.0), 0.86, 0.0, "fabrics/awning_stripe_teal.png", true)
	mat_cache["mat_awning_stripe_coral"] = _make_std(Color(1.0, 1.0, 1.0), 0.86, 0.0, "fabrics/awning_stripe_coral.png", true)
	mat_cache["mat_carpet_runner"] = _make_std(Color(0.09, 0.40, 0.42), 0.92, 0.0)

	# 4. Emissive Glass Blocks, Warm Soffits, Fountain Water, Lighthouse Core & Aviation Beacons
	var gb := _make_std(Color(0.46, 0.78, 0.82), 0.18, 0.06)
	gb.emission_enabled = true
	gb.emission = Color(0.32, 0.74, 0.80)
	mat_cache["mat_glass_block"] = _register_emissive(gb, 1.25, 0.20, 0.20)

	var sof := _make_std(Color(1.0, 0.92, 0.76), 0.24, 0.0)
	sof.emission_enabled = true
	sof.emission = Color(1.0, 0.80, 0.48)
	mat_cache["mat_soffit_warm"] = _register_emissive(sof, 2.8, 0.32, 0.18)

	var lamp_b := _make_std(Color(1.0, 0.88, 0.68), 0.20, 0.0)
	lamp_b.emission_enabled = true
	lamp_b.emission = Color(1.0, 0.74, 0.38)
	mat_cache["mat_lamp_bulb"] = _register_emissive(lamp_b, 5.4, 0.30, 0.22)

	var water := _make_std(Color(0.14, 0.74, 0.80, 0.86), 0.05, 0.04, "", false, true)
	water.emission_enabled = true
	water.emission = Color(0.08, 0.56, 0.64)
	mat_cache["mat_water_fountain"] = _register_emissive(water, 1.15, 0.22, 0.12)

	beacon_red_mat = _make_std(Color(1.0, 0.12, 0.10), 0.15, 0.0)
	beacon_red_mat.emission_enabled = true
	beacon_red_mat.emission = Color(1.0, 0.10, 0.08)
	beacon_red_mat.emission_energy_multiplier = 7.5
	mat_cache["mat_beacon_red"] = beacon_red_mat

	lighthouse_beacon_mat = _make_std(Color(1.0, 0.96, 0.84), 0.10, 0.0)
	lighthouse_beacon_mat.emission_enabled = true
	lighthouse_beacon_mat.emission = Color(1.0, 0.92, 0.68)
	mat_cache["mat_lighthouse_beacon"] = _register_emissive(lighthouse_beacon_mat, 9.5, 0.40, 0.20)

	# 5. Parallax Interior Windows & Glass Neon Tubes
	var win_sh := load_shader("parallax_window.gdshader")
	if win_sh != null:
		var wm := ShaderMaterial.new()
		wm.shader = win_sh
		wm.set_shader_parameter(&"room_grid", Vector2(1.0, 1.0))
		wm.set_shader_parameter(&"room_depth", 1.20)
		wm.set_shader_parameter(&"lit_probability", 0.58)
		wm.set_shader_parameter(&"emission_strength", 1.55)
		wm.set_shader_parameter(&"glass_roughness", 0.055)
		wm.set_shader_parameter(&"mullion_width", 0.026)
		mat_cache["mat_window_parallax"] = wm
	else:
		mat_cache["mat_window_parallax"] = _make_std(Color(0.12, 0.16, 0.22), 0.08, 0.2)

	mat_cache["mat_neon_coral"] = _make_neon(Color(1.0, 0.16, 0.44), Color(1.0, 0.86, 0.92), 5.6, 0.06, 0.26)
	mat_cache["mat_neon_cyan"] = _make_neon(Color(0.06, 0.88, 1.0), Color(0.84, 0.97, 1.0), 5.8, 0.04, 0.26)
	mat_cache["mat_neon_gold"] = _make_neon(Color(1.0, 0.70, 0.20), Color(1.0, 0.94, 0.80), 5.0, 0.0, 0.24)
	mat_cache["mat_neon_mint"] = _make_neon(Color(0.16, 0.96, 0.66), Color(0.84, 1.0, 0.92), 5.2, 0.05, 0.24)

	# 6. Botanical Palm Bark, Crownshaft, Coconut & Wind-Swayed Fronds
	mat_cache["mat_palm_bark"] = _make_pbr_textured("bark_brown_02", Color(0.94, 0.88, 0.80), 0.90, 0.0, 1.05)
	mat_cache["mat_palm_crown"] = _make_std(Color(0.22, 0.44, 0.18), 0.48, 0.0)
	mat_cache["mat_coconut"] = _make_std(Color(0.36, 0.25, 0.13), 0.72, 0.0)

	var frond_sh := load_shader("palm_frond.gdshader")
	var frond_alb := load_tex("foliage/palm_frond_albedo.png")
	var frond_nor := load_tex("foliage/palm_frond_normal.png")
	if frond_sh != null:
		var fm := ShaderMaterial.new()
		fm.shader = frond_sh
		if frond_alb: fm.set_shader_parameter(&"albedo_tex", frond_alb)
		if frond_nor: fm.set_shader_parameter(&"normal_tex", frond_nor)
		fm.set_shader_parameter(&"alpha_scissor_threshold", 0.42)
		fm.set_shader_parameter(&"invert_uv_y", true)
		fm.set_shader_parameter(&"sway_strength", 1.05)
		fm.set_shader_parameter(&"flutter_strength", 1.15)
		mat_cache["mat_palm_frond"] = fm
	else:
		var fm_std := _make_std(Color(1.0, 1.0, 1.0), 0.38, 0.0, "foliage/palm_frond_albedo.png", true)
		fm_std.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		fm_std.alpha_scissor_threshold = 0.42
		mat_cache["mat_palm_frond"] = fm_std

	# Default fallback sign material + game-ready island foliage, sidewalk & glowing lamp glass
	mat_cache["mat_sign_face"] = make_sign_mat("signs/sign_solmara_tower.png")

	var sw_sh := load_shader("wet_sidewalk.gdshader")
	if sw_sh != null:
		var swm := ShaderMaterial.new()
		swm.shader = sw_sh
		swm.set_shader_parameter(&"albedo_tex", load_pbr_map("concrete_pavers_02", "diff"))
		swm.set_shader_parameter(&"normal_tex", load_pbr_map("concrete_pavers_02", "nor_gl"))
		swm.set_shader_parameter(&"roughness_tex", load_pbr_map("concrete_pavers_02", "rough"))
		swm.set_shader_parameter(&"tint_color", Color(0.86, 0.85, 0.83, 1.0))
		swm.set_shader_parameter(&"uv_scale", Vector2(0.32, 0.32))
		swm.set_shader_parameter(&"use_world_uv", true)
		mat_cache["mat_sidewalk"] = swm
	else:
		mat_cache["mat_sidewalk"] = _make_pbr_textured("concrete_pavers_02", Color(0.82, 0.81, 0.79), 0.72, 0.0, 1.0)

	var lg := StandardMaterial3D.new()
	lg.albedo_color = Color(1.0, 0.86, 0.64, 0.82)
	lg.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lg.roughness = 0.22
	lg.emission_enabled = true
	lg.emission = Color(1.0, 0.72, 0.36)
	mat_cache["mat_lamp_glass"] = _register_emissive(lg, 2.2, 0.22, 0.30)

	var leaf_alb := load_tex("foliage/tropical_leaf_albedo.png")
	var pine_alb := load_tex("foliage/pine_bough_albedo.png")
	if frond_sh != null and leaf_alb != null:
		var lm := ShaderMaterial.new()
		lm.shader = frond_sh
		lm.set_shader_parameter(&"albedo_tex", leaf_alb)
		lm.set_shader_parameter(&"alpha_scissor_threshold", 0.40)
		lm.set_shader_parameter(&"invert_uv_y", true)
		lm.set_shader_parameter(&"sway_strength", 0.65)
		lm.set_shader_parameter(&"flutter_strength", 0.85)
		mat_cache["mat_tree_leaf"] = lm
	else:
		var lfb := _make_std(Color(0.20, 0.48, 0.18), 0.55, 0.0, "foliage/tropical_leaf_albedo.png", true)
		lfb.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		lfb.alpha_scissor_threshold = 0.40
		mat_cache["mat_tree_leaf"] = lfb

	if frond_sh != null and pine_alb != null:
		var pm := ShaderMaterial.new()
		pm.shader = frond_sh
		pm.set_shader_parameter(&"albedo_tex", pine_alb)
		pm.set_shader_parameter(&"alpha_scissor_threshold", 0.38)
		pm.set_shader_parameter(&"invert_uv_y", true)
		pm.set_shader_parameter(&"sway_strength", 0.45)
		pm.set_shader_parameter(&"flutter_strength", 0.55)
		mat_cache["mat_pine_needle"] = pm
	else:
		var pfb := _make_std(Color(0.14, 0.36, 0.16), 0.60, 0.0, "foliage/pine_bough_albedo.png", true)
		pfb.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		pfb.alpha_scissor_threshold = 0.38
		mat_cache["mat_pine_needle"] = pfb


func upgrade_scene_materials(root_node: Node, custom_overrides: Dictionary = {}) -> void:
	if root_node is MeshInstance3D:
		var mi := root_node as MeshInstance3D
		var mesh := mi.mesh
		if mesh != null:
			for s_idx in range(mesh.get_surface_count()):
				var orig := mesh.surface_get_material(s_idx)
				var mname := orig.resource_name if orig != null else ""
				if custom_overrides.has(mname):
					mi.set_surface_override_material(s_idx, custom_overrides[mname])
				elif mat_cache.has(mname):
					mi.set_surface_override_material(s_idx, mat_cache[mname])
	for child in root_node.get_children():
		upgrade_scene_materials(child, custom_overrides)


## Extracts a single Mesh (with upgraded surface materials baked onto the duplicate)
## from a .glb/.gltf scene for ultra-fast GPU-instanced MultiMeshInstance3D rendering.
func extract_mesh(full_path: String, node_name_filter: String = "", custom_overrides: Dictionary = {}) -> Mesh:
	var cache_key := "%s|%s|%d" % [full_path, node_name_filter, custom_overrides.hash()]
	if _mesh_cache.has(cache_key):
		return _mesh_cache[cache_key]
	var ps := load_scene(full_path)
	if ps == null:
		return null
	var root := ps.instantiate()
	var found := _find_mesh_instance(root, node_name_filter.to_lower())
	var out_mesh: Mesh = null
	if found != null and found.mesh != null:
		out_mesh = found.mesh.duplicate(false) as Mesh
		for s_idx in range(out_mesh.get_surface_count()):
			var orig := out_mesh.surface_get_material(s_idx)
			var mname := orig.resource_name if orig != null else ""
			if custom_overrides.has(mname):
				out_mesh.surface_set_material(s_idx, custom_overrides[mname])
			elif mat_cache.has(mname):
				out_mesh.surface_set_material(s_idx, mat_cache[mname])
	root.free()
	_mesh_cache[cache_key] = out_mesh
	return out_mesh


func _find_mesh_instance(node: Node, filter_lower: String) -> MeshInstance3D:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if filter_lower == "" or mi.name.to_lower().contains(filter_lower):
			return mi
	for child in node.get_children():
		var hit := _find_mesh_instance(child, filter_lower)
		if hit != null:
			return hit
	return null


func update_emissives(night_factor: float, rain_factor: float) -> void:
	var n := clampf(night_factor, 0.0, 1.0)
	var r := clampf(rain_factor, 0.0, 1.0)
	var night_curve := smoothstep(0.05, 0.78, n)
	for m_entry in emissive_mats:
		var mat: StandardMaterial3D = m_entry["mat"]
		if mat == null:
			continue
		var mult := lerpf(float(m_entry["day_mult"]), 1.0, night_curve) * (1.0 + r * float(m_entry["rain_boost"]))
		mat.emission_energy_multiplier = float(m_entry["base_energy"]) * mult
