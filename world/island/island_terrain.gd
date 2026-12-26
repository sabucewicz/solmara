class_name IslandTerrain
extends Node3D
## 3600m x 3600m Chunked LOD Open-World Island Terrain + HeightMap Collision +
## Full-Island 360-degree Tropical Ocean for Isla Solmara (Godot 4.8 Forward+).

const CHUNKS_PER_AXIS := 12
const CHUNK_SIZE := 300.0
const TEX_ROOT := "res://assets/textures/"

const LOD0_SUBDIV := 40
const LOD1_SUBDIV := 16
const LOD2_SUBDIV := 8

var _data: IslandData = null
var _terrain_mat: Material = null
var _ocean_mat: Material = null
var _built: bool = false
var _chunk_count: int = 0
var _lod_mesh_count: int = 0


func _ready() -> void:
	build_island_terrain()


func get_island_data() -> IslandData:
	if _data == null:
		_data = IslandData.get_shared()
	return _data


func build_island_terrain(data: IslandData = null) -> void:
	if _built:
		return
	_built = true
	_data = data if data != null else IslandData.get_shared()

	_create_materials()
	_build_chunked_terrain()
	_build_heightmap_collision()
	_build_island_ocean()


func update_streaming(_cam_pos: Vector3) -> void:
	# Hardware visibility_range LODs handle per-chunk LOD switching on the GPU/SceneTree cleanly.
	pass


func get_stats() -> Dictionary:
	return {
		"chunks": _chunk_count,
		"lod_meshes": _lod_mesh_count,
		"world_size": _data.world_size if _data != null else 3600.0,
		"ocean_y": _data.ocean_y if _data != null else -1.10,
	}


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _create_materials() -> void:
	var terrain_sh_path := "res://graphics/shaders/island_terrain.gdshader"
	if ResourceLoader.exists(terrain_sh_path):
		var sm := ShaderMaterial.new()
		sm.shader = load(terrain_sh_path) as Shader
		sm.set_shader_parameter(&"world_size", _data.world_size)
		sm.set_shader_parameter(&"ocean_y", _data.ocean_y)

		var splat := _load_tex("res://assets/island/island_splatmap.png")
		if splat != null:
			sm.set_shader_parameter(&"splatmap_tex", splat)

		_bind_biome_maps(sm, "sand", "coast_sand_01")
		_bind_biome_maps(sm, "grass", "aerial_grass_rock")
		_bind_biome_maps(sm, "rock", "cliff_side")
		_bind_biome_maps(sm, "dirt", "gravel_road")
		_terrain_mat = sm
	else:
		var fb := StandardMaterial3D.new()
		fb.albedo_color = Color(0.28, 0.36, 0.22)
		fb.roughness = 0.85
		_terrain_mat = fb

	var ocean_sh_path := "res://graphics/shaders/tropical_ocean.gdshader"
	if ResourceLoader.exists(ocean_sh_path):
		var om := ShaderMaterial.new()
		om.shader = load(ocean_sh_path) as Shader
		om.set_shader_parameter(&"use_island_radial_taper", true)
		om.set_shader_parameter(&"use_heightmap_taper", false)
		om.set_shader_parameter(&"ocean_y", _data.ocean_y)
		om.set_shader_parameter(&"island_inner_radius", 1280.0)
		om.set_shader_parameter(&"island_outer_radius", 2050.0)
		om.set_shader_parameter(&"foam_depth", 0.92)
		om.set_shader_parameter(&"wave_height_scale", 0.88)
		_ocean_mat = om
	else:
		var ofb := StandardMaterial3D.new()
		ofb.albedo_color = Color(0.02, 0.28, 0.36)
		ofb.roughness = 0.08
		_ocean_mat = ofb


func _bind_biome_maps(sm: ShaderMaterial, prefix: String, folder: String) -> void:
	var alb := _load_tex(TEX_ROOT + folder + "/diff.jpg")
	var nor := _load_tex(TEX_ROOT + folder + "/nor_gl.png")
	var rgh := _load_tex(TEX_ROOT + folder + "/rough.jpg")
	if alb != null:
		sm.set_shader_parameter(StringName(prefix + "_albedo"), alb)
	if nor != null:
		sm.set_shader_parameter(StringName(prefix + "_normal"), nor)
	if rgh != null:
		sm.set_shader_parameter(StringName(prefix + "_rough"), rgh)


func _sample_visual_height(x: float, z: float) -> float:
	var h := _data.get_height(x, z)
	# Depress terrain cleanly ONLY beneath Stage 2 hero AvenidaDelSol wet road & sidewalks
	# (X in [-46.0, +13.0], Z in [-95.0, +95.0]) so Playa Solmara beach uses continuous IslandTerrain sand!
	if x >= -48.0 and x <= 14.5 and absf(z) <= 97.0:
		var bx := smoothstep(-48.0, -45.0, x) * (1.0 - smoothstep(12.5, 14.5, x))
		var bz := 1.0 - smoothstep(94.5, 97.0, absf(z))
		var dep := bx * bz * 0.28
		h -= dep
	return h


func _build_chunked_terrain() -> void:
	var chunks_root := Node3D.new()
	chunks_root.name = "TerrainChunks"
	add_child(chunks_root)

	var half := _data.half_size
	_chunk_count = 0
	_lod_mesh_count = 0

	for cz in range(CHUNKS_PER_AXIS):
		for cx in range(CHUNKS_PER_AXIS):
			var x0 := -half + float(cx) * CHUNK_SIZE
			var z0 := -half + float(cz) * CHUNK_SIZE

			# Quick check: detect max elevation in chunk to skip far abyssal seabed chunks
			var max_h := -999.0
			for sz in range(5):
				for sx in range(5):
					var sample_x := x0 + CHUNK_SIZE * (float(sx) / 4.0)
					var sample_z := z0 + CHUNK_SIZE * (float(sz) / 4.0)
					max_h = maxf(max_h, _data.get_height(sample_x, sample_z))

			var center_dist := Vector2(x0 + CHUNK_SIZE * 0.5, z0 + CHUNK_SIZE * 0.5).length()
			if max_h < -14.5 and center_dist > 1750.0:
				continue

			var chunk_node := Node3D.new()
			chunk_node.name = "Chunk_%02d_%02d" % [cx, cz]
			chunks_root.add_child(chunk_node)
			_chunk_count += 1

			var has_land := max_h > (_data.ocean_y - 3.5)

			if has_land:
				# 3 seamless LOD tiers with vertical edge skirts preventing LOD seam cracks
				_add_chunk_lod(chunk_node, "LOD0", x0, z0, LOD0_SUBDIV, 0.0, 520.0, 1.4, true)
				_add_chunk_lod(chunk_node, "LOD1", x0, z0, LOD1_SUBDIV, 500.0, 1450.0, 2.8, false)
				_add_chunk_lod(chunk_node, "LOD2", x0, z0, LOD2_SUBDIV, 1420.0, 4800.0, 4.0, false)
			else:
				# Shallow coastal seabed needs only lightweight single mesh for ocean Beer-Lambert depth
				_add_chunk_lod(chunk_node, "Seabed", x0, z0, LOD2_SUBDIV, 0.0, 3200.0, 0.0, false)


func _add_chunk_lod(
	parent: Node3D,
	lod_name: String,
	x0: float,
	z0: float,
	subdiv: int,
	range_begin: float,
	range_end: float,
	skirt_depth: float,
	cast_shadow: bool
) -> void:
	var mesh := _build_chunk_mesh(x0, z0, CHUNK_SIZE, subdiv, skirt_depth)
	var mi := MeshInstance3D.new()
	mi.name = lod_name
	mi.mesh = mesh
	mi.material_override = _terrain_mat
	mi.visibility_range_begin = range_begin
	mi.visibility_range_end = range_end
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
	parent.add_child(mi)
	_lod_mesh_count += 1


func _build_chunk_mesh(x0: float, z0: float, size: float, subdiv: int, skirt_depth: float) -> ArrayMesh:
	var n := subdiv + 1
	var main_verts := n * n
	var skirt_verts := (4 * n) if skirt_depth > 0.01 else 0
	var total_verts := main_verts + skirt_verts

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize(total_verts)
	norms.resize(total_verts)
	uvs.resize(total_verts)

	var step := size / float(subdiv)
	var half := _data.half_size
	var inv_world := 1.0 / _data.world_size

	var vi := 0
	for iz in range(n):
		var wz := z0 + float(iz) * step
		var v_uv := (wz + half) * inv_world
		for ix in range(n):
			var wx := x0 + float(ix) * step
			var wy := _sample_visual_height(wx, wz)
			verts[vi] = Vector3(wx, wy, wz)
			norms[vi] = _data.get_normal(wx, wz)
			uvs[vi] = Vector2((wx + half) * inv_world, v_uv)
			vi += 1

	var main_tris := subdiv * subdiv * 2
	var skirt_tris := (4 * subdiv * 2) if skirt_depth > 0.01 else 0
	var indices := PackedInt32Array()
	indices.resize((main_tris + skirt_tris) * 3)

	var ii := 0
	for iz in range(subdiv):
		var row := iz * n
		var next_row := (iz + 1) * n
		for ix in range(subdiv):
			var a := row + ix
			var b := a + 1
			var c := next_row + ix
			var d := c + 1
			# CW/CCW front-face (+Y upward normal in Godot)
			indices[ii] = a
			indices[ii + 1] = b
			indices[ii + 2] = c
			indices[ii + 3] = b
			indices[ii + 4] = d
			indices[ii + 5] = c
			ii += 6

	# Vertical edge skirts along all 4 chunk borders to eliminate LOD cracks from any angle
	if skirt_depth > 0.01:
		var s_base := main_verts
		# Top border (iz = 0, ix = 0..n-1)
		for ix in range(n):
			var src := ix
			verts[s_base + ix] = verts[src] - Vector3(0.0, skirt_depth, 0.0)
			norms[s_base + ix] = norms[src]
			uvs[s_base + ix] = uvs[src]
		for ix in range(subdiv):
			var t0 := ix
			var t1 := ix + 1
			var b0 := s_base + ix
			var b1 := s_base + ix + 1
			indices[ii] = t0; indices[ii + 1] = b0; indices[ii + 2] = t1
			indices[ii + 3] = t1; indices[ii + 4] = b0; indices[ii + 5] = b1
			ii += 6
		s_base += n

		# Bottom border (iz = subdiv, ix = 0..n-1)
		var bot_row := subdiv * n
		for ix in range(n):
			var src := bot_row + ix
			verts[s_base + ix] = verts[src] - Vector3(0.0, skirt_depth, 0.0)
			norms[s_base + ix] = norms[src]
			uvs[s_base + ix] = uvs[src]
		for ix in range(subdiv):
			var t0 := bot_row + ix
			var t1 := bot_row + ix + 1
			var b0 := s_base + ix
			var b1 := s_base + ix + 1
			indices[ii] = t0; indices[ii + 1] = t1; indices[ii + 2] = b0
			indices[ii + 3] = t1; indices[ii + 4] = b1; indices[ii + 5] = b0
			ii += 6
		s_base += n

		# Left border (ix = 0, iz = 0..n-1)
		for iz in range(n):
			var src := iz * n
			verts[s_base + iz] = verts[src] - Vector3(0.0, skirt_depth, 0.0)
			norms[s_base + iz] = norms[src]
			uvs[s_base + iz] = uvs[src]
		for iz in range(subdiv):
			var t0 := iz * n
			var t1 := (iz + 1) * n
			var b0 := s_base + iz
			var b1 := s_base + iz + 1
			indices[ii] = t0; indices[ii + 1] = t1; indices[ii + 2] = b0
			indices[ii + 3] = t1; indices[ii + 4] = b1; indices[ii + 5] = b0
			ii += 6
		s_base += n

		# Right border (ix = subdiv, iz = 0..n-1)
		for iz in range(n):
			var src := iz * n + subdiv
			verts[s_base + iz] = verts[src] - Vector3(0.0, skirt_depth, 0.0)
			norms[s_base + iz] = norms[src]
			uvs[s_base + iz] = uvs[src]
		for iz in range(subdiv):
			var t0 := iz * n + subdiv
			var t1 := (iz + 1) * n + subdiv
			var b0 := s_base + iz
			var b1 := s_base + iz + 1
			indices[ii] = t0; indices[ii + 1] = b0; indices[ii + 2] = t1
			indices[ii + 3] = t1; indices[ii + 4] = b0; indices[ii + 5] = b1
			ii += 6

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


func _build_heightmap_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "TerrainCollision"
	add_child(body)

	var col := CollisionShape3D.new()
	var shape := HeightMapShape3D.new()
	shape.map_width = _data.grid_n
	shape.map_depth = _data.grid_n
	shape.map_data = _data.get_heights_raw()
	col.shape = shape
	# HeightMapShape3D spans 1 unit per grid cell centered at origin; scale X/Z by cell_size!
	col.scale = Vector3(_data.cell_size, 1.0, _data.cell_size)
	body.add_child(col)


func _build_island_ocean() -> void:
	var ocean_root := Node3D.new()
	ocean_root.name = "IslandOcean"
	add_child(ocean_root)

	# 1. Inner high-resolution Gerstner ocean sheet (3400m x 3400m, 136x136 quads = 25m cells)
	var inner_plane := PlaneMesh.new()
	inner_plane.size = Vector2(3400.0, 3400.0)
	inner_plane.subdivide_width = 136
	inner_plane.subdivide_depth = 136

	var inner_mi := MeshInstance3D.new()
	inner_mi.name = "OceanInner"
	inner_mi.mesh = inner_plane
	inner_mi.position = Vector3(0.0, _data.ocean_y, 0.0)
	inner_mi.material_override = _ocean_mat
	inner_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ocean_root.add_child(inner_mi)

	# 2. Outer infinite-horizon ocean ring (4 huge seamless skirt strips from 1700m out to 6200m!)
	var skirt_strips := [
		["OceanNorth", Vector3(0.0, _data.ocean_y, -3950.0), Vector2(12400.0, 4500.0)],
		["OceanSouth", Vector3(0.0, _data.ocean_y, 3950.0), Vector2(12400.0, 4500.0)],
		["OceanWest", Vector3(-3950.0, _data.ocean_y, 0.0), Vector2(4500.0, 3400.0)],
		["OceanEast", Vector3(3950.0, _data.ocean_y, 0.0), Vector2(4500.0, 3400.0)],
	]
	for sp in skirt_strips:
		var pm := PlaneMesh.new()
		pm.size = sp[2]
		pm.subdivide_width = 16
		pm.subdivide_depth = 16
		var mi := MeshInstance3D.new()
		mi.name = sp[0]
		mi.mesh = pm
		mi.position = sp[1]
		mi.material_override = _ocean_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ocean_root.add_child(mi)
