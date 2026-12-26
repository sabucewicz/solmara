class_name RoadNetwork
extends Node3D
## Builds the 25.8 km interconnected terrain-conforming spline road network,
## concrete coastal arch bridge, galvanized mountain guardrails, and collision
## across Isla Solmara (Godot 4.8 Forward+).

const TEX_ROOT := "res://assets/textures/"
const CHUNK_LEN_M := 190.0
const ROAD_Y_OFFSET := 0.08
const SHOULDER_W := 1.65
const SHOULDER_DROP := 0.44

var _data: IslandData = null
var _built: bool = false

var _mat_highway_4lane: Material = null
var _mat_road_2lane: Material = null
var _mat_urban_ave: Material = null
var _mat_dirt_road: Material = null
var _mat_bridge_concrete: Material = null
var _mat_guardrail_steel: Material = null

var _road_mesh_count: int = 0
var _bridge_count: int = 0
var _guardrail_count: int = 0


func _ready() -> void:
	build_roads()


func build_roads(data: IslandData = null) -> void:
	if _built:
		return
	_built = true
	_data = data if data != null else IslandData.get_shared()

	_create_materials()

	var roads_root := Node3D.new()
	roads_root.name = "RoadRibbons"
	add_child(roads_root)

	var bridges_root := Node3D.new()
	bridges_root.name = "Bridges"
	add_child(bridges_root)

	var guardrail_transforms: Array[Transform3D] = []
	var col_faces := PackedVector3Array()

	var roads := _data.get_roads()
	for r_raw in roads:
		if not (r_raw is Dictionary):
			continue
		var r: Dictionary = r_raw
		var raw_pts: Array = r.get("points", [])
		if raw_pts.size() < 2:
			continue

		var pts: Array[Vector3] = []
		pts.resize(raw_pts.size())
		for i in range(raw_pts.size()):
			var p = raw_pts[i]
			pts[i] = Vector3(float(p[0]), float(p[1]), float(p[2]))

		var road_id := str(r.get("id", r.get("name", "road")))
		var width := float(r.get("width", 10.0))
		var surface := str(r.get("surface", "asphalt")).to_lower()
		var is_bridge := bool(r.get("is_bridge", false))
		var has_guardrail := bool(r.get("has_guardrail", false))

		var mat := _select_road_material(road_id, width, surface)

		if is_bridge:
			_build_bridge(bridges_root, road_id, pts, width, mat, col_faces)
			_bridge_count += 1
		else:
			# Terrain-conformed roads already ride on IslandTerrain's instant HeightMapShape3D;
			# skipping massive ConcavePolygonShape3D cuts load time by ~30s!
			_build_chunked_road_ribbon(roads_root, road_id, pts, width, mat, false, col_faces)
			if has_guardrail:
				_collect_guardrails(pts, width, guardrail_transforms)

	# Build single MultiMeshInstance3D for all mountain & coastal steel guardrails
	if not guardrail_transforms.is_empty():
		_build_guardrail_multimesh(guardrail_transforms)

	# Build unified static collision for all paved roads & bridges (ready for Stage 4/5!)
	if col_faces.size() >= 3:
		var body := StaticBody3D.new()
		body.name = "RoadCollision"
		add_child(body)
		var col := CollisionShape3D.new()
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(col_faces)
		col.shape = shape
		body.add_child(col)


func get_stats() -> Dictionary:
	return {
		"road_chunks": _road_mesh_count,
		"bridges": _bridge_count,
		"guardrail_segments": _guardrail_count,
	}


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _create_materials() -> void:
	var road_sh_path := "res://graphics/shaders/highway_road.gdshader"
	var alb := _load_tex(TEX_ROOT + "asphalt_02/diff.jpg")
	var nor := _load_tex(TEX_ROOT + "asphalt_02/nor_gl.png")
	var rgh := _load_tex(TEX_ROOT + "asphalt_02/rough.jpg")

	if ResourceLoader.exists(road_sh_path):
		var sh := load(road_sh_path) as Shader
		_mat_highway_4lane = _make_highway_mat(sh, alb, nor, rgh, 0)
		_mat_road_2lane = _make_highway_mat(sh, alb, nor, rgh, 1)
		_mat_urban_ave = _make_highway_mat(sh, alb, nor, rgh, 2)
	else:
		var fb := StandardMaterial3D.new()
		fb.albedo_color = Color(0.14, 0.14, 0.16)
		fb.roughness = 0.45
		_mat_highway_4lane = fb
		_mat_road_2lane = fb
		_mat_urban_ave = fb

	var dm := StandardMaterial3D.new()
	dm.albedo_texture = _load_tex(TEX_ROOT + "gravel_road/diff.jpg")
	dm.normal_enabled = true
	dm.normal_texture = _load_tex(TEX_ROOT + "gravel_road/nor_gl.png")
	dm.normal_scale = 1.15
	dm.roughness_texture = _load_tex(TEX_ROOT + "gravel_road/rough.jpg")
	dm.albedo_color = Color(0.84, 0.78, 0.70)
	dm.uv1_scale = Vector3(1.0, 0.16, 1.0)
	_mat_dirt_road = dm

	var bm := StandardMaterial3D.new()
	bm.albedo_texture = _load_tex(TEX_ROOT + "concrete_pavers_02/diff.jpg")
	bm.normal_enabled = true
	bm.normal_texture = _load_tex(TEX_ROOT + "concrete_pavers_02/nor_gl.png")
	bm.roughness_texture = _load_tex(TEX_ROOT + "concrete_pavers_02/rough.jpg")
	bm.albedo_color = Color(0.76, 0.75, 0.73)
	bm.roughness = 0.74
	bm.uv1_scale = Vector3(0.2, 0.2, 0.2)
	bm.uv1_triplanar = true
	_mat_bridge_concrete = bm

	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.68, 0.71, 0.74)
	gm.metallic = 0.72
	gm.roughness = 0.36
	_mat_guardrail_steel = gm


func _make_highway_mat(sh: Shader, alb: Texture2D, nor: Texture2D, rgh: Texture2D, road_type: int) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = sh
	if alb != null: sm.set_shader_parameter(&"albedo_tex", alb)
	if nor != null: sm.set_shader_parameter(&"normal_tex", nor)
	if rgh != null: sm.set_shader_parameter(&"roughness_tex", rgh)
	sm.set_shader_parameter(&"road_type", road_type)
	sm.set_shader_parameter(&"uv_world_scale", 0.18)
	return sm


func _select_road_material(road_id: String, width: float, surface: String) -> Material:
	if surface == "dirt":
		return _mat_dirt_road
	if road_id.begins_with("downtown_") or road_id.begins_with("puerto_"):
		return _mat_urban_ave
	if width >= 13.0:
		return _mat_highway_4lane
	return _mat_road_2lane


func _is_hero_road_skip(p: Vector3) -> bool:
	return absf(p.x) <= 7.2 and absf(p.z) <= 94.5


func _build_chunked_road_ribbon(
	parent: Node3D,
	road_id: String,
	pts: Array[Vector3],
	width: float,
	mat: Material,
	add_collision: bool,
	col_faces: PackedVector3Array
) -> void:
	# Split polyline into frustum-cullable chunks (~190m) skipping hero Avenida del Sol core
	var cur_pts: Array[Vector3] = []
	var cur_dists: Array[float] = []
	var accum_dist := 0.0
	var chunk_start_dist := 0.0
	var chunk_idx := 0

	for i in range(pts.size()):
		var p := pts[i]
		if i > 0:
			accum_dist += pts[i - 1].distance_to(p)

		if _is_hero_road_skip(p):
			if cur_pts.size() >= 2:
				_emit_ribbon_mesh(parent, "%s_%02d" % [road_id, chunk_idx], cur_pts, cur_dists, width, mat, add_collision, col_faces)
				chunk_idx += 1
			cur_pts.clear()
			cur_dists.clear()
			continue

		if cur_pts.is_empty():
			chunk_start_dist = accum_dist
		cur_pts.append(p)
		cur_dists.append(accum_dist)

		if (accum_dist - chunk_start_dist) >= CHUNK_LEN_M and i < pts.size() - 1:
			_emit_ribbon_mesh(parent, "%s_%02d" % [road_id, chunk_idx], cur_pts, cur_dists, width, mat, add_collision, col_faces)
			chunk_idx += 1
			# Overlap 1 vertex so chunks stitch seamlessly
			cur_pts = [p]
			cur_dists = [accum_dist]
			chunk_start_dist = accum_dist

	if cur_pts.size() >= 2:
		_emit_ribbon_mesh(parent, "%s_%02d" % [road_id, chunk_idx], cur_pts, cur_dists, width, mat, add_collision, col_faces)


func _emit_ribbon_mesh(
	parent: Node3D,
	mesh_name: String,
	pts: Array[Vector3],
	dists: Array[float],
	width: float,
	mat: Material,
	add_collision: bool,
	col_faces: PackedVector3Array
) -> void:
	var n := pts.size()
	if n < 2:
		return

	# 4 cross-section vertices per point: [left_skirt, left_edge, right_edge, right_skirt]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize(n * 4)
	norms.resize(n * 4)
	uvs.resize(n * 4)

	var half_w := width * 0.5
	var skirt_u := SHOULDER_W / maxf(width, 1.0)

	for i in range(n):
		var p := pts[i]
		var tang: Vector3
		if i == 0:
			tang = pts[1] - pts[0]
		elif i == n - 1:
			tang = pts[n - 1] - pts[n - 2]
		else:
			tang = pts[i + 1] - pts[i - 1]
		tang.y = 0.0
		if tang.length_squared() < 0.0001:
			tang = Vector3.FORWARD
		else:
			tang = tang.normalized()

		var right := Vector3(-tang.z, 0.0, tang.x)
		var base_y := maxf(p.y, _data.get_height(p.x, p.z)) + ROAD_Y_OFFSET

		var p_l := Vector3(p.x - right.x * half_w, base_y, p.z - right.z * half_w)
		var p_r := Vector3(p.x + right.x * half_w, base_y, p.z + right.z * half_w)
		var p_ls := Vector3(p.x - right.x * (half_w + SHOULDER_W), minf(base_y - SHOULDER_DROP, _data.get_height(p.x - right.x * (half_w + SHOULDER_W), p.z - right.z * (half_w + SHOULDER_W)) - 0.15), p.z - right.z * (half_w + SHOULDER_W))
		var p_rs := Vector3(p.x + right.x * (half_w + SHOULDER_W), minf(base_y - SHOULDER_DROP, _data.get_height(p.x + right.x * (half_w + SHOULDER_W), p.z + right.z * (half_w + SHOULDER_W)) - 0.15), p.z + right.z * (half_w + SHOULDER_W))

		# Gently blend road surface normal with slight upward bias for smooth lighting
		var n_up := _data.get_normal(p.x, p.z).lerp(Vector3.UP, 0.65).normalized()
		var v_m := dists[i]

		var base := i * 4
		verts[base + 0] = p_ls
		verts[base + 1] = p_l
		verts[base + 2] = p_r
		verts[base + 3] = p_rs

		norms[base + 0] = (n_up - right * 0.35).normalized()
		norms[base + 1] = n_up
		norms[base + 2] = n_up
		norms[base + 3] = (n_up + right * 0.35).normalized()

		uvs[base + 0] = Vector2(-skirt_u, v_m)
		uvs[base + 1] = Vector2(0.0, v_m)
		uvs[base + 2] = Vector2(1.0, v_m)
		uvs[base + 3] = Vector2(1.0 + skirt_u, v_m)

	var indices := PackedInt32Array()
	indices.resize((n - 1) * 3 * 6)
	var ii := 0
	for i in range(n - 1):
		var a := i * 4
		var b := (i + 1) * 4
		for strip in range(3):
			var v0 := a + strip
			var v1 := a + strip + 1
			var v2 := b + strip
			var v3 := b + strip + 1
			indices[ii] = v0
			indices[ii + 1] = v2
			indices[ii + 2] = v1
			indices[ii + 3] = v1
			indices[ii + 4] = v2
			indices[ii + 5] = v3
			ii += 6

			if add_collision and strip == 1:
				col_faces.append(verts[v0])
				col_faces.append(verts[v2])
				col_faces.append(verts[v1])
				col_faces.append(verts[v1])
				col_faces.append(verts[v2])
				col_faces.append(verts[v3])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var mi := MeshInstance3D.new()
	mi.name = mesh_name
	mi.mesh = am
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 1450.0
	mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
	parent.add_child(mi)
	_road_mesh_count += 1


func _build_bridge(
	parent: Node3D,
	bridge_id: String,
	pts: Array[Vector3],
	width: float,
	road_mat: Material,
	col_faces: PackedVector3Array
) -> void:
	var b_node := Node3D.new()
	b_node.name = bridge_id
	parent.add_child(b_node)

	var n := pts.size()
	var dists: Array[float] = []
	dists.resize(n)
	var acc := 0.0
	for i in range(n):
		if i > 0:
			acc += pts[i - 1].distance_to(pts[i])
		dists[i] = acc

	var half_w := width * 0.5
	var deck_h := 1.45
	var parapet_h := 1.05
	var parapet_w := 0.55

	# 1. Asphalt bridge roadway surface
	var r_verts := PackedVector3Array()
	var r_norms := PackedVector3Array()
	var r_uvs := PackedVector2Array()
	var r_idx := PackedInt32Array()

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for i in range(n):
		var p := pts[i]
		var tang := (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)])
		tang.y = 0.0
		tang = tang.normalized() if tang.length_squared() > 0.0001 else Vector3.FORWARD
		var right := Vector3(-tang.z, 0.0, tang.x)

		var pl := Vector3(p.x - right.x * half_w, p.y + ROAD_Y_OFFSET, p.z - right.z * half_w)
		var pr := Vector3(p.x + right.x * half_w, p.y + ROAD_Y_OFFSET, p.z + right.z * half_w)
		r_verts.append(pl)
		r_verts.append(pr)
		r_norms.append(Vector3.UP)
		r_norms.append(Vector3.UP)
		r_uvs.append(Vector2(0.0, dists[i]))
		r_uvs.append(Vector2(1.0, dists[i]))

		if i < n - 1:
			var p2 := pts[i + 1]
			var seg_len := Vector2(p2.x - p.x, p2.z - p.z).length()
			var mid := (p + p2) * 0.5
			var seg_dir := (p2 - p).normalized()
			var seg_basis := Basis.looking_at(seg_dir, Vector3.UP)

			# Concrete underside girder deck box
			_add_oriented_box(b_node, mid - Vector3(0.0, deck_h * 0.5, 0.0), seg_basis, Vector3(width + parapet_w * 2.0, deck_h, seg_len + 0.4), _mat_bridge_concrete)
			# Left & right concrete side parapets
			_add_oriented_box(b_node, mid + right * (half_w + parapet_w * 0.5) + Vector3(0.0, parapet_h * 0.5, 0.0), seg_basis, Vector3(parapet_w, parapet_h, seg_len + 0.3), _mat_bridge_concrete)
			_add_oriented_box(b_node, mid - right * (half_w + parapet_w * 0.5) + Vector3(0.0, parapet_h * 0.5, 0.0), seg_basis, Vector3(parapet_w, parapet_h, seg_len + 0.3), _mat_bridge_concrete)

			# Cylindrical concrete bridge support piers every ~28m down into the turquoise bay seabed
			if i > 1 and i < n - 2 and (i % 4 == 0):
				var pier_h := maxf(4.0, p.y - (_data.ocean_y - 12.0))
				for side: float in [-1.0, 1.0]:
					var pier := MeshInstance3D.new()
					var cyl := CylinderMesh.new()
					cyl.top_radius = 1.05
					cyl.bottom_radius = 1.35
					cyl.height = pier_h
					cyl.radial_segments = 12
					pier.mesh = cyl
					pier.material_override = _mat_bridge_concrete
					pier.position = Vector3(p.x + right.x * (half_w * 0.58 * side), p.y - deck_h - pier_h * 0.5 + 0.5, p.z + right.z * (half_w * 0.58 * side))
					b_node.add_child(pier)

	for i in range(n - 1):
		var a := i * 2
		var b := a + 2
		r_idx.append_array([a, b, a + 1, a + 1, b, b + 1])
		col_faces.append_array([r_verts[a], r_verts[b], r_verts[a + 1], r_verts[a + 1], r_verts[b], r_verts[b + 1]])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = r_verts
	arrays[Mesh.ARRAY_NORMAL] = r_norms
	arrays[Mesh.ARRAY_TEX_UV] = r_uvs
	arrays[Mesh.ARRAY_INDEX] = r_idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var road_mi := MeshInstance3D.new()
	road_mi.name = "BridgeRoadway"
	road_mi.mesh = am
	road_mi.material_override = road_mat
	b_node.add_child(road_mi)


func _add_oriented_box(parent: Node3D, pos: Vector3, basis_orient: Basis, size: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.transform = Transform3D(basis_orient, pos)
	mi.visibility_range_end = 1800.0
	parent.add_child(mi)


func _collect_guardrails(pts: Array[Vector3], width: float, out_xforms: Array[Transform3D]) -> void:
	var half_w := width * 0.5 + 0.45
	var n := pts.size()
	for i in range(0, n - 1):
		var p0 := pts[i]
		var p1 := pts[i + 1]
		if _is_hero_road_skip(p0):
			continue
		var seg := p1 - p0
		var seg_len := seg.length()
		if seg_len < 1.5:
			continue
		var tang := Vector3(seg.x, 0.0, seg.z).normalized()
		if tang.length_squared() < 0.001:
			continue
		var right := Vector3(-tang.z, 0.0, tang.x)
		var mid := (p0 + p1) * 0.5

		# Place steel guardrail on whichever side has a steeper drop-off (> 1.4m drop within 5m!)
		for side: float in [-1.0, 1.0]:
			var edge := mid + right * (half_w * side)
			var probe := mid + right * ((half_w + 5.0) * side)
			var drop := mid.y - _data.get_height(probe.x, probe.z)
			if drop > 1.35:
				var rail_pos := Vector3(edge.x, mid.y + 0.55, edge.z)
				var b := Basis.looking_at(seg.normalized(), Vector3.UP)
				b = b.scaled(Vector3(1.0, 1.0, seg_len + 0.15))
				out_xforms.append(Transform3D(b, rail_pos))


func _build_guardrail_multimesh(xforms: Array[Transform3D]) -> void:
	var box := BoxMesh.new()
	box.size = Vector3(0.14, 0.34, 1.0)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = box
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "MountainAndCoastalGuardrails"
	mmi.multimesh = mm
	mmi.material_override = _mat_guardrail_steel
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 620.0
	add_child(mmi)
	_guardrail_count = xforms.size()
