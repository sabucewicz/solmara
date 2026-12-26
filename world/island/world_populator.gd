class_name IslandPopulator
extends Node3D
## Populates the entire 3.6 km x 3.6 km open-world tropical island (Isla Solmara)
## with downtown skyscrapers, harbor cranes & multi-color container stacks,
## colonial hillside villages, waterfront fishing stilt huts & boats, roadside
## diner/gas station, rotating cliff lighthouse, mountain summit radio tower,
## scenic cliff overlook, and 300m-chunked MultiMesh tropical forests & palms.

const IslandPropLibrary = preload("res://world/island/island_props.gd")

const HERO_EXCLUDE_MIN := Vector2(-50.0, -100.0)
const HERO_EXCLUDE_MAX := Vector2(60.0, 100.0)
const ROAD_CELL_SIZE := 40.0
const VEG_CHUNK_SIZE := 300.0

var _lib: IslandPropLibrary = null
var _data: Object = null
var _rng := RandomNumberGenerator.new()
var _populated: bool = false

# Fast spatial structures
var _road_grid: Dictionary = {}          # Vector2i -> Array[Dictionary] of road segments
var _placed_footprints: Array[Vector3] = []  # Vector3(x, z, radius)
var _footprint_grid: Dictionary = {}     # Vector2i -> Array[int] indices into _placed_footprints

# Distance-streamed groups & chunks
var _stream_groups: Array[Dictionary] = []  # {node: Node3D, center: Vector3, max_dist: float}
var _dynamic_lights: Array[Dictionary] = [] # {light: Light3D, base_energy: float, day_mult: float, rain_boost: float, base_fog: float}

# Animated landmark rigs
var _lighthouse_pivot: Node3D = null
var _summit_beacon_light: OmniLight3D = null
var _blink_time: float = 0.0
var _last_night: float = -1.0
var _last_rain: float = -1.0

# Population telemetry counts
var _stats: Dictionary = {}


func _ready() -> void:
	set_process(true)


func _process(delta: float) -> void:
	if not _populated:
		return

	# 1. Rotate Punta Faro lighthouse beacon smoothly 360 deg
	if _lighthouse_pivot != null and is_instance_valid(_lighthouse_pivot):
		_lighthouse_pivot.rotate_y(delta * 0.55)

	# 2. Blink Pico Solmara summit aviation warning beacon (1.6s smooth pulse)
	_blink_time += delta
	var pulse := 0.18 + 0.82 * pow(0.5 + 0.5 * sin(_blink_time * 3.9), 3.0)
	if _lib != null and _lib.beacon_red_mat != null:
		_lib.beacon_red_mat.emission_energy_multiplier = 2.0 + 7.5 * pulse
	if _summit_beacon_light != null and is_instance_valid(_summit_beacon_light):
		_summit_beacon_light.light_energy = 1.5 + 9.5 * pulse
	# Note: main.gd pushes live night/rain updates via update_night_lights() directly
	# (never call RenderingServer.global_shader_parameter_get at runtime).


## Populates the entire 3.6 km x 3.6 km island deterministically from IslandData.
func populate(data: Object) -> void:
	if _populated or data == null:
		return
	_populated = true
	_data = data
	_rng.seed = 20260711

	_lib = IslandPropLibrary.new()
	_lib.initialize()

	_stats = {
		"distrito_central": {"buildings": 0, "lamps": 0, "props": 0},
		"puerto_calma": {"buildings": 0, "cranes": 0, "containers": 0, "props": 0},
		"puerto_norte": {"buildings": 0, "boats": 0, "props": 0},
		"pueblo_vista": {"buildings": 0, "stalls": 0, "props": 0},
		"aldea_palmar": {"stilt_huts": 0, "houses": 0, "boats": 0, "props": 0},
		"valle_verde": {"buildings": 0, "poles": 0},
		"landmarks": {"punta_faro": 0, "pico_solmara": 0, "mirador_del_sol": 0},
		"vegetation": {"chunks": 0, "palms": 0, "broadleaf": 0, "pines": 0, "shrubs": 0, "rocks": 0},
		"total_buildings": 0,
		"total_multimesh_instances": 0,
		"total_dynamic_lights": 0,
	}

	_build_road_spatial_grid(_data.get_roads())

	# 1. Populate iconic landmarks & settlements first (reserves their footprints before vegetation!)
	_populate_landmarks()
	_populate_distrito_central()
	_populate_puerto_calma()
	_populate_puerto_norte()
	_populate_pueblo_vista()
	_populate_aldea_palmar()
	_populate_valle_verde()

	# 2. Populate 300m-chunked GPU-instanced MultiMesh vegetation & cliff boulders across the island
	_populate_island_vegetation()

	# Final totals & initial night sync
	_stats["total_dynamic_lights"] = _dynamic_lights.size() + (1 if _summit_beacon_light != null else 0)
	# Initial sunset lighting state (main.gd pushes live updates directly via update_night_lights)
	update_night_lights(0.35, 0.0)


## Distance-based streaming toggle per region detail group & 300m vegetation cell.
## Always keeps macro skyline skyscrapers, lighthouse, radio tower, mirador & gantry cranes visible!
func update_streaming(cam_pos: Vector3) -> void:
	if not _populated:
		return
	var cam_xz := Vector2(cam_pos.x, cam_pos.z)
	for entry in _stream_groups:
		var node: Node3D = entry["node"]
		if not is_instance_valid(node):
			continue
		var c: Vector3 = entry["center"]
		var max_d: float = entry["max_dist"]
		var d := cam_xz.distance_to(Vector2(c.x, c.z))
		var should_show := d <= max_d
		if node.visible != should_show:
			node.visible = should_show


func update_night_lights(night_factor: float, rain_factor: float) -> void:
	var n := clampf(night_factor, 0.0, 1.0)
	var r := clampf(rain_factor, 0.0, 1.0)
	_last_night = n
	_last_rain = r

	if _lib != null:
		_lib.update_emissives(n, r)

	var night_curve := smoothstep(0.05, 0.78, n)
	for entry in _dynamic_lights:
		var light: Light3D = entry["light"]
		if not is_instance_valid(light):
			continue
		var mult := lerpf(float(entry["day_mult"]), 1.0, night_curve) * (1.0 + r * float(entry["rain_boost"]))
		light.light_energy = float(entry["base_energy"]) * mult
		if entry.has("base_fog"):
			light.light_volumetric_fog_energy = float(entry["base_fog"]) * lerpf(1.0, 1.35, r)
		light.visible = light.light_energy > 0.05


func get_population_stats() -> Dictionary:
	return _stats.duplicate(true)


# ============================================================================
# SPATIAL ROAD HASH, TERRAIN CLEARANCE & FOOTPRINT RESERVATION
# ============================================================================

func _build_road_spatial_grid(roads: Array) -> void:
	_road_grid.clear()
	for rd in roads:
		var pts: Array = rd.get("points", [])
		var half_w: float = float(rd.get("width", 10.0)) * 0.5
		for i in range(pts.size() - 1):
			var p0 = pts[i]
			var p1 = pts[i + 1]
			var ax := float(p0[0])
			var az := float(p0[2])
			var bx := float(p1[0])
			var bz := float(p1[2])
			var seg := {"ax": ax, "az": az, "bx": bx, "bz": bz, "hw": half_w}
			var cx0 := int(floor((minf(ax, bx) - half_w - 22.0) / ROAD_CELL_SIZE))
			var cx1 := int(floor((maxf(ax, bx) + half_w + 22.0) / ROAD_CELL_SIZE))
			var cz0 := int(floor((minf(az, bz) - half_w - 22.0) / ROAD_CELL_SIZE))
			var cz1 := int(floor((maxf(az, bz) + half_w + 22.0) / ROAD_CELL_SIZE))
			for cx in range(cx0, cx1 + 1):
				for cz in range(cz0, cz1 + 1):
					var key := Vector2i(cx, cz)
					if not _road_grid.has(key):
						_road_grid[key] = []
					_road_grid[key].append(seg)


func _dist_to_seg_sq(px: float, pz: float, ax: float, az: float, bx: float, bz: float) -> float:
	var abx := bx - ax
	var abz := bz - az
	var len_sq := abx * abx + abz * abz
	if len_sq < 0.0001:
		return (px - ax) * (px - ax) + (pz - az) * (pz - az)
	var t := clampf(((px - ax) * abx + (pz - az) * abz) / len_sq, 0.0, 1.0)
	var dx := px - (ax + abx * t)
	var dz := pz - (az + abz * t)
	return dx * dx + dz * dz


func _road_edge_clearance(x: float, z: float) -> float:
	var cx := int(floor(x / ROAD_CELL_SIZE))
	var cz := int(floor(z / ROAD_CELL_SIZE))
	var min_clear := 9999.0
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var key := Vector2i(cx + dx, cz + dz)
			if not _road_grid.has(key):
				continue
			for seg in _road_grid[key]:
				var d := sqrt(_dist_to_seg_sq(x, z, seg["ax"], seg["az"], seg["bx"], seg["bz"])) - float(seg["hw"])
				if d < min_clear:
					min_clear = d
	return min_clear


func _nearest_road_facing_deg(x: float, z: float, fallback_deg: float = 0.0) -> float:
	var cx := int(floor(x / ROAD_CELL_SIZE))
	var cz := int(floor(z / ROAD_CELL_SIZE))
	var best_d2 := 999999.0
	var best_dir := Vector2.ZERO
	var found := false
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			var key := Vector2i(cx + dx, cz + dz)
			if not _road_grid.has(key):
				continue
			for seg in _road_grid[key]:
				var d2 := _dist_to_seg_sq(x, z, seg["ax"], seg["az"], seg["bx"], seg["bz"])
				if d2 < best_d2:
					best_d2 = d2
					# Closest point on segment -> vector pointing FROM building TOWARD road (+X local face)
					var ax: float = seg["ax"]
					var az: float = seg["az"]
					var bx: float = seg["bx"]
					var bz: float = seg["bz"]
					var abx := bx - ax
					var abz := bz - az
					var l2 := maxf(0.001, abx * abx + abz * abz)
					var t := clampf(((x - ax) * abx + (z - az) * abz) / l2, 0.0, 1.0)
					best_dir = Vector2(ax + abx * t - x, az + abz * t - z)
					found = true
	if not found or best_dir.length_squared() < 0.01:
		return fallback_deg
	# Local +X faces world direction (cos(ry), -sin(ry)) -> ry = atan2(-dz, dx)
	return rad_to_deg(atan2(-best_dir.y, best_dir.x))


func _is_inside_hero_zone(x: float, z: float) -> bool:
	if x >= HERO_EXCLUDE_MIN.x and x <= HERO_EXCLUDE_MAX.x and z >= HERO_EXCLUDE_MIN.y and z <= HERO_EXCLUDE_MAX.y:
		return true
	if _data != null and _data.has_method("is_inside_hero_avenida") and _data.is_inside_hero_avenida(x, z):
		return true
	return false


func _register_footprint(x: float, z: float, radius: float) -> void:
	var idx := _placed_footprints.size()
	_placed_footprints.append(Vector3(x, z, radius))
	var c0x := int(floor((x - radius - 20.0) / 50.0))
	var c1x := int(floor((x + radius + 20.0) / 50.0))
	var c0z := int(floor((z - radius - 20.0) / 50.0))
	var c1z := int(floor((z + radius + 20.0) / 50.0))
	for cx in range(c0x, c1x + 1):
		for cz in range(c0z, c1z + 1):
			var key := Vector2i(cx, cz)
			if not _footprint_grid.has(key):
				_footprint_grid[key] = []
			_footprint_grid[key].append(idx)


func _overlaps_footprint(x: float, z: float, radius: float, pad: float = 2.0) -> bool:
	var key := Vector2i(int(floor(x / 50.0)), int(floor(z / 50.0)))
	if not _footprint_grid.has(key):
		return false
	for idx: int in _footprint_grid[key]:
		var fp: Vector3 = _placed_footprints[idx]
		var min_d := fp.z + radius + pad
		var dx := x - fp.x
		var dz := z - fp.y
		if dx * dx + dz * dz < min_d * min_d:
			return true
	return false


func _can_place_structure(x: float, z: float, radius: float, max_slope: float = 24.0, road_pad: float = 3.2) -> bool:
	if _is_inside_hero_zone(x, z):
		return false
	var h: float = _data.get_height(x, z)
	if h <= float(_data.get_ocean_y()) + 0.45:
		return false
	if float(_data.get_slope_deg(x, z)) > max_slope:
		return false
	if _road_edge_clearance(x, z) < radius + road_pad:
		return false
	if _overlaps_footprint(x, z, radius, 2.2):
		return false
	return true


# ============================================================================
# NODE & MULTIMESH SPAWNING HELPERS
# ============================================================================

func _make_stream_group(group_name: String, center: Vector3, max_dist: float) -> Node3D:
	var n := Node3D.new()
	n.name = group_name
	add_child(n)
	if max_dist > 0.0:
		_stream_groups.append({"node": n, "center": center, "max_dist": max_dist})
	return n


func _apply_vis_and_shadow(node: Node, max_dist: float, cast_shadow: bool) -> void:
	if node is GeometryInstance3D:
		var gi := node as GeometryInstance3D
		if not cast_shadow:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if max_dist > 0.0:
			gi.visibility_range_end = max_dist
			gi.visibility_range_end_margin = minf(60.0, max_dist * 0.12)
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	for child in node.get_children():
		_apply_vis_and_shadow(child, max_dist, cast_shadow)


func _spawn_island_glb(
	parent: Node3D,
	glb_path: String,
	pos: Vector3,
	rot_y_deg: float = 0.0,
	scale_vec: Vector3 = Vector3.ONE,
	custom_overrides: Dictionary = {},
	vis_dist: float = 1600.0,
	cast_shadow: bool = true
) -> Node3D:
	var ps := _lib.load_scene(glb_path)
	if ps == null:
		push_warning("IslandPopulator: missing GLB " + glb_path)
		return null
	var inst := ps.instantiate() as Node3D
	inst.position = pos
	inst.rotation_degrees = Vector3(0.0, rot_y_deg, 0.0)
	inst.scale = scale_vec
	parent.add_child(inst)
	_lib.upgrade_scene_materials(inst, custom_overrides)
	_apply_vis_and_shadow(inst, vis_dist, cast_shadow)
	_stats["total_buildings"] = int(_stats["total_buildings"]) + 1
	return inst


func _build_multimesh_node(
	parent: Node3D,
	node_name: String,
	mesh: Mesh,
	transforms: Array[Transform3D],
	colors: Array[Color] = [],
	vis_dist: float = 900.0,
	cast_shadow: bool = false
) -> MultiMeshInstance3D:
	if mesh == null or transforms.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var use_col := colors.size() == transforms.size() and not colors.is_empty()
	mm.use_colors = use_col
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		if use_col:
			mm.set_instance_color(i, colors[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	if not cast_shadow:
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if vis_dist > 0.0:
		mmi.visibility_range_end = vis_dist
		mmi.visibility_range_end_margin = minf(60.0, vis_dist * 0.12)
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	parent.add_child(mmi)
	_stats["total_multimesh_instances"] = int(_stats["total_multimesh_instances"]) + transforms.size()
	return mmi


func _add_omni_light(parent: Node3D, pos: Vector3, color: Color, energy: float, range_m: float, day_mult: float = 0.20, fog_e: float = 1.4) -> OmniLight3D:
	var om := OmniLight3D.new()
	om.position = pos
	om.light_color = color
	om.light_energy = energy
	om.omni_range = range_m
	om.omni_attenuation = 1.25
	om.shadow_enabled = false
	om.light_volumetric_fog_energy = fog_e
	parent.add_child(om)
	_dynamic_lights.append({
		"light": om,
		"base_energy": energy,
		"day_mult": day_mult,
		"rain_boost": 0.30,
		"base_fog": fog_e,
	})
	return om


# ============================================================================
# 1. ICONIC ALWAYS-VISIBLE ISLAND LANDMARKS (PUNTA FARO, PICO SOLMARA, MIRADOR)
# ============================================================================

func _populate_landmarks() -> void:
	var lm_root := _make_stream_group("IslandLandmarks", Vector3.ZERO, 0.0)  # Always visible across entire 3.6 km island!

	# --- A. PUNTA FARO LIGHTHOUSE (920, ~48, -820) with Rotating Volumetric Beacon! ---
	var lh_x := 920.0
	var lh_z := -820.0
	var lh_y: float = _data.get_height(lh_x, lh_z)
	_spawn_island_glb(lm_root, IslandPropLibrary.ISLAND_MODELS + "lighthouse_solmara.glb", Vector3(lh_x, lh_y - 0.25, lh_z), -35.0, Vector3.ONE, {}, 0.0, true)
	_register_footprint(lh_x, lh_z, 15.0)

	# Real Rotating Lighthouse Beacon Rig inside glass lantern room (Y + 28.1m)
	_lighthouse_pivot = Node3D.new()
	_lighthouse_pivot.name = "LighthouseBeaconPivot"
	_lighthouse_pivot.position = Vector3(lh_x, lh_y + 27.95, lh_z)
	lm_root.add_child(_lighthouse_pivot)

	var beam := SpotLight3D.new()
	beam.name = "LighthouseRotatingSpot"
	beam.light_color = Color(1.0, 0.92, 0.68)
	beam.light_energy = 32.0
	beam.spot_range = 420.0
	beam.spot_angle = 17.0
	beam.spot_attenuation = 0.55
	beam.light_volumetric_fog_energy = 14.0
	beam.shadow_enabled = false
	beam.rotation_degrees = Vector3(-5.0, 0.0, 0.0)
	_lighthouse_pivot.add_child(beam)
	_dynamic_lights.append({"light": beam, "base_energy": 32.0, "day_mult": 0.15, "rain_boost": 0.45, "base_fog": 14.0})

	# Warm lantern room halo OmniLight illuminating the red/white striped lighthouse tower at night
	_add_omni_light(lm_root, Vector3(lh_x, lh_y + 27.95, lh_z), Color(1.0, 0.88, 0.60), 14.0, 68.0, 0.18, 2.8)
	_add_omni_light(lm_root, Vector3(lh_x - 8.0, lh_y + 10.0, lh_z + 10.0), Color(0.75, 0.84, 1.0), 6.5, 45.0, 0.12, 1.2)
	_stats["landmarks"]["punta_faro"] = 1

	# --- B. PICO SOLMARA SUMMIT RADIO TOWER (-220, ~315, -440) with Blinking Red Aviation Beacon! ---
	var rt_x := -220.0
	var rt_z := -440.0
	var rt_y: float = _data.get_height(rt_x, rt_z)
	_spawn_island_glb(lm_root, IslandPropLibrary.ISLAND_MODELS + "radio_tower_summit.glb", Vector3(rt_x, rt_y - 0.3, rt_z), 18.0, Vector3.ONE, {}, 0.0, true)
	_register_footprint(rt_x, rt_z, 13.0)

	_summit_beacon_light = OmniLight3D.new()
	_summit_beacon_light.name = "SummitAviationBeacon"
	_summit_beacon_light.position = Vector3(rt_x, rt_y + 52.3, rt_z)
	_summit_beacon_light.light_color = Color(1.0, 0.14, 0.10)
	_summit_beacon_light.light_energy = 10.0
	_summit_beacon_light.omni_range = 42.0
	_summit_beacon_light.light_volumetric_fog_energy = 3.5
	_summit_beacon_light.shadow_enabled = false
	lm_root.add_child(_summit_beacon_light)
	_stats["landmarks"]["pico_solmara"] = 1

	# --- C. MIRADOR DEL SOL OVERLOOK (95, ~148, -420) oriented South (+Z) gazing over Solmara City! ---
	var mr_x := 95.0
	var mr_z := -420.0
	var mr_y: float = _data.get_height(mr_x, mr_z)
	# Local +X is cliff viewing deck -> rot_y = -90 deg rotates local +X to world +Z (South toward Avenida & Downtown!)
	_spawn_island_glb(lm_root, IslandPropLibrary.ISLAND_MODELS + "mirador_overlook.glb", Vector3(mr_x, mr_y + 0.15, mr_z), -90.0, Vector3.ONE, {}, 0.0, true)
	_register_footprint(mr_x, mr_z, 18.0)
	_add_omni_light(lm_root, Vector3(mr_x - 5.5, mr_y + 3.1, mr_z + 2.0), Color(1.0, 0.78, 0.44), 4.5, 18.0, 0.22, 1.5)
	_add_omni_light(lm_root, Vector3(mr_x + 5.5, mr_y + 3.1, mr_z + 2.0), Color(1.0, 0.78, 0.44), 4.5, 18.0, 0.22, 1.5)
	_stats["landmarks"]["mirador_del_sol"] = 1


# ============================================================================
# 2. DISTRITO CENTRAL — METROPOLITAN DOWNTOWN SKYLINE, PLAZA & STREETLAMPS
# ============================================================================

func _populate_distrito_central() -> void:
	var dc_center := Vector3(-335.0, 0.4, 160.0)
	var skyline_always := _make_stream_group("DistritoCentralSkyscrapers", dc_center, 0.0)  # Iconic skyscrapers always visible!
	var bldg_group := _make_stream_group("DistritoCentralMidrise", dc_center, 1680.0)
	var detail_group := _make_stream_group("DistritoCentralDetail", dc_center, 720.0)

	# 1. Central Landmark: Plaza de la Palma at (-345, y, 205) inside block X[-410..-280] Z[140..270]!
	var px := -345.0
	var pz := 205.0
	var py: float = _data.get_height(px, pz)
	var plaza_mi := MeshInstance3D.new()
	plaza_mi.name = "PlazaDeLaPalmaDeck"
	var pbox := BoxMesh.new()
	pbox.size = Vector3(88.0, 0.35, 88.0)
	plaza_mi.mesh = pbox
	plaza_mi.material_override = _lib.mat_cache["mat_cobblestone"]
	plaza_mi.position = Vector3(px, py + 0.05, pz)
	plaza_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bldg_group.add_child(plaza_mi)

	_spawn_island_glb(bldg_group, IslandPropLibrary.ISLAND_MODELS + "plaza_fountain.glb", Vector3(px, py + 0.18, pz), 0.0, Vector3.ONE, {}, 1200.0, true)
	_register_footprint(px, pz, 46.0)
	_stats["distrito_central"]["buildings"] += 1

	# Warm Plaza de la Palma illumination + ringed royal palms & wooden benches!
	_add_omni_light(detail_group, Vector3(px, py + 5.5, pz), Color(0.28, 0.88, 0.96), 7.5, 28.0, 0.22, 1.8)
	var bench_mesh := _lib.extract_mesh(_lib.resolve_polyhaven_path("painted_wooden_bench"))
	var royal_mesh := _lib.extract_mesh(IslandPropLibrary.GEN_MODELS + "palm_tall_royal.glb")
	var plaza_palm_xforms: Array[Transform3D] = []
	var plaza_bench_xforms: Array[Transform3D] = []
	for i in range(8):
		var a := (float(i) / 8.0) * TAU + 0.2
		var p_pos := Vector3(px + cos(a) * 26.0, py + 0.18, pz + sin(a) * 26.0)
		plaza_palm_xforms.append(Transform3D(Basis(Vector3.UP, a + 0.5).scaled(Vector3.ONE * 1.05), p_pos))
		var b_pos := Vector3(px + cos(a) * 14.5, py + 0.22, pz + sin(a) * 14.5)
		plaza_bench_xforms.append(Transform3D(Basis(Vector3.UP, -a + PI * 0.5).scaled(Vector3.ONE * 1.15), b_pos))
	_build_multimesh_node(detail_group, "PlazaRoyalPalms", royal_mesh, plaza_palm_xforms, [], 950.0, true)
	_build_multimesh_node(detail_group, "PlazaBenches", bench_mesh, plaza_bench_xforms, [], 350.0, false)
	_stats["distrito_central"]["props"] += 16

	# 2. Fill Downtown City Blocks between Grid Avenues:
	# N-S avenues at X = -540, -410, -280, -150 (plus hero edge -56)
	# E-W avenues at Z = -120, +10, +140, +270, +400 (bounds Z=-180..+500)
	var x_blocks := [[-610.0, -540.0], [-540.0, -410.0], [-410.0, -280.0], [-280.0, -150.0], [-150.0, -64.0]]
	var z_blocks := [[-175.0, -120.0], [-120.0, 10.0], [10.0, 140.0], [140.0, 270.0], [270.0, 400.0], [400.0, 495.0]]

	var tower_sign_ov := {"mat_sign_face": _lib.make_sign_mat("signs/sign_solmara_tower.png", 2.4, 0.36)}
	var core_center := Vector2(-340.0, 160.0)

	for xb in x_blocks:
		var bx0: float = xb[0]
		var bx1: float = xb[1]
		var bw := bx1 - bx0
		for zb in z_blocks:
			var bz0: float = zb[0]
			var bz1: float = zb[1]
			var bd := bz1 - bz0
			# Reserve center of Plaza de la Palma block!
			if bx0 == -410.0 and bz0 == 140.0:
				continue

			# Crisp wet concrete paver urban block slab under every Distrito Central block (zero bare dirt!)
			var slab_w := maxf(24.0, bw - 14.5)
			var slab_d := maxf(24.0, bd - 14.5)
			var slab_cx := 0.5 * (bx0 + bx1)
			var slab_cz := 0.5 * (bz0 + bz1)
			var slab_y: float = _data.get_height(slab_cx, slab_cz)
			if slab_y > float(_data.get_ocean_y()) + 0.3:
				var slab_mi := MeshInstance3D.new()
				var sbox := BoxMesh.new()
				sbox.size = Vector3(slab_w, 0.36, slab_d)
				slab_mi.mesh = sbox
				slab_mi.material_override = _lib.mat_cache["mat_sidewalk"]
				slab_mi.position = Vector3(slab_cx, slab_y + 0.02, slab_cz)
				slab_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				slab_mi.visibility_range_end = 1500.0
				bldg_group.add_child(slab_mi)

			var nx_sub := 2 if bw >= 100.0 else 1
			var nz_sub := 2 if bd >= 95.0 else 1
			for ix in range(nx_sub):
				for iz in range(nz_sub):
					var cx := bx0 + bw * ((float(ix) + 0.5) / float(nx_sub)) + _rng.randf_range(-4.0, 4.0)
					var cz := bz0 + bd * ((float(iz) + 0.5) / float(nz_sub)) + _rng.randf_range(-4.0, 4.0)
					var d_core := Vector2(cx, cz).distance_to(core_center)
					var yaw := float(_rng.randi_range(0, 3)) * 90.0

					# Select architectural silhouette by distance from Downtown Financial Core!
					var glb_path := ""
					var fp_r := 16.0
					var target_parent: Node3D = bldg_group
					var vis_d := 1600.0
					var ov: Dictionary = {}
					var sc_y := _rng.randf_range(0.92, 1.14)

					if d_core < 185.0 and bw >= 100.0 and bd >= 95.0:
						var pick := _rng.randi() % 3
						if pick == 0:
							glb_path = IslandPropLibrary.ISLAND_MODELS + "skyscraper_artdeco_tall.glb"
							fp_r = 18.0
						elif pick == 1:
							glb_path = IslandPropLibrary.ISLAND_MODELS + "skyscraper_glass_curved.glb"
							fp_r = 18.0
						else:
							glb_path = IslandPropLibrary.ISLAND_MODELS + "skyscraper_hotel_twin.glb"
							fp_r = 20.0
							ov = tower_sign_ov
						target_parent = skyline_always
						vis_d = 0.0  # Always visible skyline!
					elif d_core < 305.0 and _rng.randf() < 0.42 and bw >= 100.0:
						glb_path = IslandPropLibrary.ISLAND_MODELS + ("skyscraper_hotel_twin.glb" if _rng.randf() < 0.55 else "skyscraper_glass_curved.glb")
						fp_r = 19.0
						if glb_path.ends_with("twin.glb"):
							ov = tower_sign_ov
						target_parent = skyline_always
						vis_d = 0.0
						sc_y = _rng.randf_range(0.76, 0.96)
					else:
						var m_pick := _rng.randi() % 4
						if m_pick == 0:
							glb_path = IslandPropLibrary.ISLAND_MODELS + "midrise_city_block_a.glb"
							fp_r = 14.0
						elif m_pick == 1:
							glb_path = IslandPropLibrary.ISLAND_MODELS + "midrise_city_block_b.glb"
							fp_r = 13.0
						elif m_pick == 2:
							glb_path = IslandPropLibrary.GEN_MODELS + "casa_coral.glb"
							fp_r = 13.0
						else:
							glb_path = IslandPropLibrary.GEN_MODELS + "cafe_palma.glb"
							fp_r = 13.5
						sc_y = _rng.randf_range(0.92, 1.08)

					if not _can_place_structure(cx, cz, fp_r, 18.0, 3.5):
						continue
					var cy: float = _data.get_height(cx, cz)
					var cast_sh := d_core < 290.0 or cx > -220.0
					_spawn_island_glb(target_parent, glb_path, Vector3(cx, cy - 0.15, cz), yaw, Vector3(1.0, sc_y, 1.0), ov, vis_d, cast_sh)
					_register_footprint(cx, cz, fp_r)
					_stats["distrito_central"]["buildings"] += 1

	# 3. Avenue Streetlamps every ~34m along Downtown Grid (game-ready ~220-tri Art Deco lamp LOD with glowing frosted lantern!)
	var lamp_mesh := _lib.extract_mesh(IslandPropLibrary.ISLAND_MODELS + "boulevard_lamp_lod.glb")
	var bulb_mesh := SphereMesh.new()
	bulb_mesh.radius = 0.08
	bulb_mesh.height = 0.16
	bulb_mesh.radial_segments = 6
	bulb_mesh.rings = 3
	bulb_mesh.material = _lib.mat_cache["mat_lamp_bulb"]

	var lamp_xforms: Array[Transform3D] = []
	var bulb_xforms: Array[Transform3D] = []
	var lamp_scale := 1.18
	var ns_xs := [-540.0, -410.0, -280.0, -150.0]
	var ew_zs := [-120.0, 10.0, 140.0, 270.0, 400.0]

	for ax: float in ns_xs:
		var z := -155.0
		while z <= 485.0:
			var near_ix := false
			for ez: float in ew_zs:
				if absf(z - ez) < 13.0:
					near_ix = true
					break
			if not near_ix:
				for side: float in [-1.0, 1.0]:
					var lx := ax + side * 7.6
					if not _is_inside_hero_zone(lx, z):
						var ly: float = _data.get_height(lx, z)
						if ly > float(_data.get_ocean_y()) + 0.35:
							var yaw_rad := 0.0 if side < 0.0 else PI
							lamp_xforms.append(Transform3D(Basis(Vector3.UP, yaw_rad).scaled(Vector3.ONE * lamp_scale), Vector3(lx, ly, z)))
							bulb_xforms.append(Transform3D(Basis.IDENTITY, Vector3(lx, ly + 3.18 * lamp_scale, z)))
			z += 36.0

	for ez: float in ew_zs:
		var x := -595.0
		while x <= -75.0:
			var near_ix := false
			for ax: float in ns_xs:
				if absf(x - ax) < 13.0:
					near_ix = true
					break
			if not near_ix:
				for side: float in [-1.0, 1.0]:
					var lz := ez + side * 7.6
					if not _is_inside_hero_zone(x, lz):
						var ly: float = _data.get_height(x, lz)
						if ly > float(_data.get_ocean_y()) + 0.35:
							var yaw_rad := PI * 0.5 if side < 0.0 else -PI * 0.5
							lamp_xforms.append(Transform3D(Basis(Vector3.UP, yaw_rad).scaled(Vector3.ONE * lamp_scale), Vector3(x, ly, lz)))
							bulb_xforms.append(Transform3D(Basis.IDENTITY, Vector3(x, ly + 3.18 * lamp_scale, lz)))
			x += 36.0

	_build_multimesh_node(detail_group, "DowntownStreetLamps", lamp_mesh, lamp_xforms, [], 560.0, false)
	_build_multimesh_node(detail_group, "DowntownLampBulbs", bulb_mesh, bulb_xforms, [], 620.0, false)
	_stats["distrito_central"]["lamps"] = lamp_xforms.size()

	# Only 5 strategic non-shadow intersection accent lights across downtown (fast FPS + vivid night glow!)
	for pt in [Vector2(-410.0, 140.0), Vector2(-280.0, 140.0), Vector2(-280.0, 270.0), Vector2(-150.0, 140.0), Vector2(-410.0, 10.0)]:
		var ly: float = _data.get_height(pt.x, pt.y)
		_add_omni_light(detail_group, Vector3(pt.x, ly + 7.5, pt.y), Color(1.0, 0.74, 0.42), 7.5, 32.0, 0.25, 1.8)


# ============================================================================
# 3. PUERTO CALMA — INDUSTRIAL PORT, GANTRY CRANES & 4-COLOR CONTAINER YARD
# ============================================================================

func _populate_puerto_calma() -> void:
	var pc_center := Vector3(-210.0, 0.2, 800.0)
	var cranes_always := _make_stream_group("PuertoCalmaCranes", pc_center, 0.0)  # Towering port cranes always visible!
	var bldg_group := _make_stream_group("PuertoCalmaBuildings", pc_center, 1650.0)
	var detail_group := _make_stream_group("PuertoCalmaDetail", pc_center, 720.0)

	# Concrete Harbor Quay Apron Deck across Puerto Calma (eliminates bare dirt under port cranes/containers!)
	var quay_mi := MeshInstance3D.new()
	quay_mi.name = "PuertoCalmaConcreteQuay"
	var qbox := BoxMesh.new()
	qbox.size = Vector3(560.0, 0.40, 470.0)
	quay_mi.mesh = qbox
	quay_mi.material_override = _lib.mat_cache["mat_sidewalk"]
	quay_mi.position = Vector3(-215.0, 0.06, 804.0)
	quay_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	quay_mi.visibility_range_end = 2200.0
	bldg_group.add_child(quay_mi)

	# 1. 4 Towering Ship-to-Shore Gantry Cranes right on Southern Quay Edge (Z = 1032, boom over -8.2m channel!)
	for cx: float in [-430.0, -305.0, -180.0, -55.0]:
		var cz := 1032.0
		var cy: float = _data.get_height(cx, cz)
		if cy > float(_data.get_ocean_y()) + 0.1:
			# Local +X overhanging boom -> rot_y = -90 deg projects boom straight South (+Z) over shipping channel!
			_spawn_island_glb(cranes_always, IslandPropLibrary.ISLAND_MODELS + "harbor_gantry_crane.glb", Vector3(cx, cy, cz), -90.0, Vector3.ONE, {}, 0.0, true)
			_register_footprint(cx, cz, 16.0)
			_stats["puerto_calma"]["cranes"] += 1

	# 2. 6 Industrial Harbor Warehouses with PUERTO CALMA • MUELLE 4 Signage!
	var wh_sign_ov := {"mat_sign_face": _lib.make_sign_mat("signs/sign_puerto_calma.png", 1.85, 0.42)}
	var wh_spots := [
		Vector3(-475.0, 0.0, 745.0), Vector3(-345.0, 0.0, 745.0),
		Vector3(-215.0, 0.0, 745.0), Vector3(-85.0, 0.0, 745.0),
		Vector3(-475.0, 0.0, 922.0), Vector3(-215.0, 0.0, 922.0),
	]
	for sp: Vector3 in wh_spots:
		if _can_place_structure(sp.x, sp.z, 19.0, 14.0, 3.0):
			var wy: float = _data.get_height(sp.x, sp.z)
			_spawn_island_glb(bldg_group, IslandPropLibrary.ISLAND_MODELS + "harbor_warehouse.glb", Vector3(sp.x, wy - 0.1, sp.z), 0.0, Vector3.ONE, wh_sign_ov, 1500.0, true)
			_register_footprint(sp.x, sp.z, 20.0)
			_stats["puerto_calma"]["buildings"] += 1

	# 3. Stacked ISO 40ft Shipping Containers (Single-Draw-Call MultiMesh, 4 Maritime Colors!)
	var cont_mesh := _lib.extract_mesh(IslandPropLibrary.ISLAND_MODELS + "shipping_container.glb")
	var cont_xforms: Array[Transform3D] = []
	var cont_colors: Array[Color] = []
	var palette := [
		Color(0.76, 0.24, 0.18),  # Rust Red
		Color(0.18, 0.38, 0.64),  # Harbor Blue
		Color(0.20, 0.56, 0.44),  # Seafoam Green
		Color(0.84, 0.60, 0.18),  # Industrial Ochre
	]

	var yard_zones := [
		Rect2(-390.0, 895.0, 90.0, 75.0),
		Rect2(-130.0, 895.0, 90.0, 75.0),
		Rect2(-390.0, 580.0, 100.0, 46.0),
		Rect2(-240.0, 580.0, 95.0, 46.0),
	]
	for yz: Rect2 in yard_zones:
		var x := yz.position.x + 8.0
		while x < yz.end.x - 6.0:
			var z := yz.position.y + 8.0
			while z < yz.end.y - 8.0:
				if _road_edge_clearance(x, z) > 8.0 and not _overlaps_footprint(x, z, 7.0, 1.5):
					var base_y: float = _data.get_height(x, z)
					if base_y > float(_data.get_ocean_y()) + 0.35:
						var stack_h := _rng.randi_range(1, 3)
						for lvl in range(stack_h):
							var rot_y := 0.0 if _rng.randf() < 0.85 else PI
							var jitter := _rng.randf_range(-0.12, 0.12)
							var t := Transform3D(Basis(Vector3.UP, rot_y), Vector3(x + jitter, base_y + float(lvl) * 2.61, z))
							cont_xforms.append(t)
							cont_colors.append(palette[_rng.randi() % palette.size()])
				z += 15.0
			x += 3.2 if _rng.randf() < 0.55 else 6.8

	_build_multimesh_node(bldg_group, "PuertoCalmaContainers", cont_mesh, cont_xforms, cont_colors, 1100.0, true)
	_stats["puerto_calma"]["containers"] = cont_xforms.size()

	# 4. Harbor Crates, Barrels & Concrete Barriers (MultiMesh) + Industrial Flood Lights
	var crate_mesh := _lib.extract_mesh(_lib.resolve_polyhaven_path("wooden_crate_01"), "wooden_crate_01")
	var barrel_mesh := _lib.extract_mesh(_lib.resolve_polyhaven_path("wooden_barrels_01"), "barrel01")
	var barrier_mesh := _lib.extract_mesh(_lib.resolve_polyhaven_path("concrete_road_barrier"))
	var crate_xf: Array[Transform3D] = []
	var barrel_xf: Array[Transform3D] = []
	var barrier_xf: Array[Transform3D] = []

	for i in range(44):
		var px := _rng.randf_range(-470.0, 20.0)
		var pz := _rng.randf_range(680.0, 1005.0)
		if _road_edge_clearance(px, pz) < 4.0:
			continue
		var py: float = _data.get_height(px, pz)
		if py < float(_data.get_ocean_y()) + 0.3:
			continue
		var yaw := _rng.randf_range(0.0, TAU)
		if i % 3 == 0:
			crate_xf.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * 1.75), Vector3(px, py, pz)))
		elif i % 3 == 1:
			barrel_xf.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * 1.15), Vector3(px, py, pz)))
		else:
			barrier_xf.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * 1.2), Vector3(px, py, pz)))

	_build_multimesh_node(detail_group, "HarborCrates", crate_mesh, crate_xf, [], 280.0, false)
	_build_multimesh_node(detail_group, "HarborBarrels", barrel_mesh, barrel_xf, [], 260.0, false)
	_build_multimesh_node(detail_group, "HarborBarriers", barrier_mesh, barrier_xf, [], 340.0, false)
	_stats["puerto_calma"]["props"] = crate_xf.size() + barrel_xf.size() + barrier_xf.size()

	for lx: float in [-410.0, -270.0, -135.0, -25.0]:
		var ly: float = _data.get_height(lx, 960.0)
		_add_omni_light(detail_group, Vector3(lx, ly + 22.0, 965.0), Color(1.0, 0.80, 0.50), 22.0, 105.0, 0.22, 2.2)
		_add_omni_light(detail_group, Vector3(lx, ly + 18.0, 825.0), Color(0.86, 0.92, 1.0), 14.0, 90.0, 0.18, 1.8)


# ============================================================================
# 4. PUERTO NORTE — NORTHERN HARBOR TOWN, MARISCOS BAHÍA & FISHING BOATS
# ============================================================================

func _populate_puerto_norte() -> void:
	var pn_center := Vector3(220.0, 1.2, -1010.0)
	var bldg_group := _make_stream_group("PuertoNorteBuildings", pn_center, 1650.0)
	var detail_group := _make_stream_group("PuertoNorteDetail", pn_center, 720.0)
	var ocean_y: float = float(_data.get_ocean_y())

	# 1. Hero Waterfront Seafood Bar: MARISCOS BAHÍA (cantina with sign_puerto_norte.png!)
	var mb_x := 250.0
	var mb_z := -1055.0
	if _can_place_structure(mb_x, mb_z, 11.0, 18.0, 2.5):
		var mby: float = _data.get_height(mb_x, mb_z)
		var mb_ov := {"mat_sign_face": _lib.make_sign_mat("signs/sign_puerto_norte.png", 2.25, 0.38)}
		_spawn_island_glb(bldg_group, IslandPropLibrary.ISLAND_MODELS + "village_cantina.glb", Vector3(mb_x, mby - 0.1, mb_z), 90.0, Vector3.ONE, mb_ov, 1500.0, true)
		_register_footprint(mb_x, mb_z, 11.5)
		_add_omni_light(detail_group, Vector3(mb_x, mby + 4.5, mb_z - 9.0), Color(0.24, 0.90, 0.88), 6.2, 22.0, 0.25, 1.6)
		_stats["puerto_norte"]["buildings"] += 1

	# 2. Harbor Town Buildings: midrise_city_block_b + colorful coastal village houses!
	var placed_town := 0
	for attempt in range(110):
		if placed_town >= 24:
			break
		var tx := _rng.randf_range(10.0, 435.0)
		var tz := _rng.randf_range(-1135.0, -880.0)
		var is_mid := placed_town < 7 and _rng.randf() < 0.45
		var fp_r := 13.5 if is_mid else 7.8
		if not _can_place_structure(tx, tz, fp_r, 18.0, 3.2):
			continue
		var ty: float = _data.get_height(tx, tz)
		var yaw := _nearest_road_facing_deg(tx, tz, 90.0)
		var glb := ""
		if is_mid:
			glb = IslandPropLibrary.ISLAND_MODELS + "midrise_city_block_b.glb"
		else:
			glb = IslandPropLibrary.ISLAND_MODELS + ("village_house_a.glb" if _rng.randf() < 0.55 else "village_house_b.glb")
		_spawn_island_glb(bldg_group, glb, Vector3(tx, ty - 0.15, tz), yaw, Vector3.ONE, {}, 1450.0, placed_town < 12)
		_register_footprint(tx, tz, fp_r)
		placed_town += 1
		_stats["puerto_norte"]["buildings"] += 1

	# 3. Waterfront Market Stalls & Moored Wooden Fishing Boats at water edge!
	var stall_mesh := _lib.extract_mesh(IslandPropLibrary.ISLAND_MODELS + "market_stall.glb")
	var stall_xf: Array[Transform3D] = []
	for i in range(6):
		var sx := 145.0 + float(i) * 28.0
		var sz := -1095.0
		var sy: float = _data.get_height(sx, sz)
		if sy > ocean_y + 0.35 and _road_edge_clearance(sx, sz) > 3.5:
			stall_xf.append(Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(sx, sy, sz)))
	_build_multimesh_node(detail_group, "PuertoNorteStalls", stall_mesh, stall_xf, [], 420.0, false)
	_stats["puerto_norte"]["props"] += stall_xf.size()

	# Moor 10 wooden fishing boats right along the Puerto Norte harbor quay basin (Z ~ -1178..-1205, deep water!)
	var boat_count := 0
	for bx_i in range(18):
		if boat_count >= 10:
			break
		var bx := 35.0 + float(bx_i) * 24.0 + _rng.randf_range(-4.0, 4.0)
		var bz := -1164.0
		while bz > -1225.0:
			var h: float = _data.get_height(bx, bz)
			if h < ocean_y - 0.6:
				var moor_z := bz - _rng.randf_range(5.0, 14.0)
				var yaw := _rng.randf_range(-28.0, 28.0) + (180.0 if _rng.randf() < 0.5 else 0.0)
				_spawn_island_glb(detail_group, IslandPropLibrary.ISLAND_MODELS + "fishing_boat_wooden.glb", Vector3(bx, ocean_y + 0.08, moor_z), yaw, Vector3.ONE, {}, 680.0, false)
				boat_count += 1
				break
			bz -= 4.0
	_stats["puerto_norte"]["boats"] = boat_count


# ============================================================================
# 5. PUEBLO VISTA — HILLSIDE COLONIAL VILLAGE, CHAPEL, CANTINA & PLAZA
# ============================================================================

func _populate_pueblo_vista() -> void:
	var pv_c := Vector3(-760.0, 64.0, -290.0)
	var bldg_group := _make_stream_group("PuebloVistaBuildings", pv_c, 1650.0)
	var detail_group := _make_stream_group("PuebloVistaDetail", pv_c, 720.0)

	var py: float = _data.get_height(pv_c.x, pv_c.z)
	# Cobblestone Village Plaza Slab centered at (-760, 64, -290)
	var plaza := MeshInstance3D.new()
	plaza.name = "PuebloVistaPlaza"
	var pbm := BoxMesh.new()
	pbm.size = Vector3(34.0, 0.32, 34.0)
	plaza.mesh = pbm
	plaza.material_override = _lib.mat_cache["mat_cobblestone"]
	plaza.position = Vector3(pv_c.x, py + 0.04, pv_c.z)
	plaza.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bldg_group.add_child(plaza)

	# 1. Iglesia San Mateo (Chapel) on West edge of plaza facing East (+X) across cobblestones!
	var ch_x := pv_c.x - 24.0
	var ch_z := pv_c.z
	var ch_y: float = _data.get_height(ch_x, ch_z)
	_spawn_island_glb(bldg_group, IslandPropLibrary.ISLAND_MODELS + "village_chapel.glb", Vector3(ch_x, ch_y - 0.15, ch_z), 0.0, Vector3.ONE, {}, 1650.0, true)
	_register_footprint(ch_x, ch_z, 14.0)
	_stats["pueblo_vista"]["buildings"] += 1

	# 2. Cantina El Mirador facing North/East on South side of plaza with neon sign!
	var ct_x := pv_c.x + 6.0
	var ct_z := pv_c.z + 24.0
	var ct_y: float = _data.get_height(ct_x, ct_z)
	var cantina_ov := {"mat_sign_face": _lib.make_sign_mat("signs/sign_cantina_mirador.png", 2.15, 0.38)}
	_spawn_island_glb(bldg_group, IslandPropLibrary.ISLAND_MODELS + "village_cantina.glb", Vector3(ct_x, ct_y - 0.15, ct_z), 90.0, Vector3.ONE, cantina_ov, 1500.0, true)
	_register_footprint(ct_x, ct_z, 11.0)
	_add_omni_light(detail_group, Vector3(pv_c.x, py + 5.2, pv_c.z), Color(1.0, 0.78, 0.44), 7.0, 28.0, 0.24, 1.6)
	_stats["pueblo_vista"]["buildings"] += 1

	# 3. 6 Colorful Village Market Stalls lining the cobblestone plaza
	var stall_mesh := _lib.extract_mesh(IslandPropLibrary.ISLAND_MODELS + "market_stall.glb")
	var stall_xf: Array[Transform3D] = []
	for i in range(6):
		var a := -1.1 + float(i) * 0.46
		var sx := pv_c.x + cos(a) * 14.5
		var sz := pv_c.z + sin(a) * 14.5
		var sy: float = _data.get_height(sx, sz)
		stall_xf.append(Transform3D(Basis(Vector3.UP, -a + PI), Vector3(sx, sy + 0.14, sz)))
	_build_multimesh_node(detail_group, "PuebloVistaMarketStalls", stall_mesh, stall_xf, [], 450.0, false)
	_stats["pueblo_vista"]["stalls"] = stall_xf.size()

	# 4. ~18 Whitewashed & Ochre Hillside Village Houses stepping around Pueblo Vista (r = 34..122m)
	_register_footprint(pv_c.x, pv_c.z, 22.0)  # Keep plaza open
	var house_count := 0
	for attempt in range(140):
		if house_count >= 19:
			break
		var ang := _rng.randf_range(0.0, TAU)
		var rad := _rng.randf_range(34.0, 122.0)
		var hx := pv_c.x + cos(ang) * rad
		var hz := pv_c.z + sin(ang) * rad
		if not _can_place_structure(hx, hz, 7.6, 28.0, 3.0):
			continue
		var hy: float = _data.get_height(hx, hz)
		# Orient cleanly toward nearest village lane (fallback: facing village plaza)
		var to_plaza_deg := rad_to_deg(atan2(-(pv_c.z - hz), pv_c.x - hx))
		var yaw := _nearest_road_facing_deg(hx, hz, to_plaza_deg)
		var glb := IslandPropLibrary.ISLAND_MODELS + ("village_house_a.glb" if (house_count % 2 == 0) else "village_house_b.glb")
		_spawn_island_glb(bldg_group, glb, Vector3(hx, hy - 0.35, hz), yaw, Vector3.ONE, {}, 1450.0, house_count < 10)
		_register_footprint(hx, hz, 7.8)
		house_count += 1
		_stats["pueblo_vista"]["buildings"] += 1


# ============================================================================
# 6. ALDEA PALMAR — WESTERN FISHING VILLAGE, STILT HUTS & BOATS
# ============================================================================

func _populate_aldea_palmar() -> void:
	var ap_c := Vector3(-1050.0, 2.2, 360.0)
	var bldg_group := _make_stream_group("AldeaPalmarBuildings", ap_c, 1600.0)
	var detail_group := _make_stream_group("AldeaPalmarDetail", ap_c, 720.0)
	var ocean_y: float = float(_data.get_ocean_y())

	# 1. 9 Waterfront Fishing Stilt Huts perched right along the sandy shoreline (stilts reach -3.5m!)
	var hut_count := 0
	for step_i in range(26):
		if hut_count >= 9:
			break
		var hz := 255.0 + float(step_i) * 8.5 + _rng.randf_range(-2.5, 2.5)
		# Scan westward from X=-1030 toward ocean until hitting shoreline band (h in [-0.75..+1.8m])
		var hx := -1030.0
		while hx > -1220.0:
			var h: float = _data.get_height(hx, hz)
			if h <= 1.75 and h >= ocean_y + 0.15:
				if _road_edge_clearance(hx, hz) > 6.5 and not _overlaps_footprint(hx, hz, 6.2, 2.5):
					# Face west (-X -> rot_y = 180) looking out over sunset ocean!
					_spawn_island_glb(bldg_group, IslandPropLibrary.ISLAND_MODELS + "fishing_stilt_hut.glb", Vector3(hx, maxf(h, ocean_y + 0.4), hz), 180.0 + _rng.randf_range(-18.0, 18.0), Vector3.ONE, {}, 1350.0, true)
					_register_footprint(hx, hz, 6.5)
					hut_count += 1
					break
			hx -= 6.0
	_stats["aldea_palmar"]["stilt_huts"] = hut_count

	# 2. 6 Inland Fisherman Cottages
	var house_count := 0
	for attempt in range(70):
		if house_count >= 6:
			break
		var hx := _rng.randf_range(-1105.0, -970.0)
		var hz := _rng.randf_range(265.0, 455.0)
		if not _can_place_structure(hx, hz, 7.2, 20.0, 3.0):
			continue
		var hy: float = _data.get_height(hx, hz)
		var yaw := _nearest_road_facing_deg(hx, hz, 180.0)
		var glb := IslandPropLibrary.ISLAND_MODELS + ("village_house_a.glb" if (house_count % 2 == 0) else "village_house_b.glb")
		_spawn_island_glb(bldg_group, glb, Vector3(hx, hy - 0.15, hz), yaw, Vector3.ONE, {}, 1350.0, false)
		_register_footprint(hx, hz, 7.4)
		house_count += 1
	_stats["aldea_palmar"]["houses"] = house_count

	# 3. 8 Wooden Fishing Boats moored in shallow surf at ocean_y + Crates & Barrels!
	var boat_count := 0
	for step_i in range(22):
		if boat_count >= 8:
			break
		var bz := 260.0 + float(step_i) * 10.0 + _rng.randf_range(-3.0, 3.0)
		var bx := -1050.0
		while bx > -1260.0:
			var h: float = _data.get_height(bx, bz)
			if h < ocean_y - 0.45 and h > ocean_y - 3.0:
				var yaw := _rng.randf_range(-40.0, 40.0)
				_spawn_island_glb(detail_group, IslandPropLibrary.ISLAND_MODELS + "fishing_boat_wooden.glb", Vector3(bx, ocean_y + 0.08, bz), yaw, Vector3.ONE, {}, 680.0, false)
				boat_count += 1
				break
			bx -= 7.0
	_stats["aldea_palmar"]["boats"] = boat_count

	var crate_mesh := _lib.extract_mesh(_lib.resolve_polyhaven_path("wooden_crate_01"), "wooden_crate_01")
	var barrel_mesh := _lib.extract_mesh(_lib.resolve_polyhaven_path("wooden_barrels_01"), "barrel01")
	var c_xf: Array[Transform3D] = []
	var b_xf: Array[Transform3D] = []
	for i in range(18):
		var px := _rng.randf_range(-1110.0, -1010.0)
		var pz := _rng.randf_range(295.0, 430.0)
		var py: float = _data.get_height(px, pz)
		if py > ocean_y + 0.35 and _road_edge_clearance(px, pz) > 3.5:
			if i % 2 == 0:
				c_xf.append(Transform3D(Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * 1.5), Vector3(px, py, pz)))
			else:
				b_xf.append(Transform3D(Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * 1.1), Vector3(px, py, pz)))
	_build_multimesh_node(detail_group, "AldeaCrates", crate_mesh, c_xf, [], 250.0, false)
	_build_multimesh_node(detail_group, "AldeaBarrels", barrel_mesh, b_xf, [], 250.0, false)
	_stats["aldea_palmar"]["props"] = c_xf.size() + b_xf.size()

	var vy: float = _data.get_height(ap_c.x, ap_c.z)
	_add_omni_light(detail_group, Vector3(ap_c.x - 18.0, vy + 4.5, ap_c.z), Color(1.0, 0.74, 0.38), 6.0, 26.0, 0.22, 1.5)


# ============================================================================
# 7. VALLE VERDE — RUTA 7 GAS STATION & DINER, RURAL HOUSES & ELECTRICITY POLES
# ============================================================================

func _populate_valle_verde() -> void:
	var vv_c := Vector3(-680.0, 18.0, 240.0)
	var bldg_group := _make_stream_group("ValleVerdeBuildings", vv_c, 1600.0)
	var detail_group := _make_stream_group("ValleVerdeDetail", vv_c, 720.0)

	# 1. Hero Roadside Stop: Estación Ruta 7 & Diner El Sol right beside the crossroads!
	var gas_placed := false
	var gas_candidates := [
		Vector2(-650.0, 212.0), Vector2(-710.0, 212.0), Vector2(-650.0, 268.0),
		Vector2(-712.0, 268.0), Vector2(-642.0, 240.0), Vector2(-718.0, 240.0),
	]
	for cand: Vector2 in gas_candidates:
		if _can_place_structure(cand.x, cand.y, 15.0, 16.0, 3.0):
			var gy: float = _data.get_height(cand.x, cand.y)
			var yaw := _nearest_road_facing_deg(cand.x, cand.y, 0.0)
			var gas_ov := {"mat_sign_face": _lib.make_sign_mat("signs/sign_ruta7_gas.png", 2.30, 0.38)}
			_spawn_island_glb(bldg_group, IslandPropLibrary.ISLAND_MODELS + "gas_station_diner.glb", Vector3(cand.x, gy - 0.1, cand.y), yaw, Vector3.ONE, gas_ov, 1550.0, true)
			_register_footprint(cand.x, cand.y, 16.5)
			_add_omni_light(detail_group, Vector3(cand.x, gy + 5.2, cand.y), Color(1.0, 0.84, 0.56), 7.5, 26.0, 0.25, 1.8)
			_stats["valle_verde"]["buildings"] += 1
			gas_placed = true
			break
	if not gas_placed:
		var gy: float = _data.get_height(-646.0, 210.0)
		var gas_ov := {"mat_sign_face": _lib.make_sign_mat("signs/sign_ruta7_gas.png", 2.30, 0.38)}
		_spawn_island_glb(bldg_group, IslandPropLibrary.ISLAND_MODELS + "gas_station_diner.glb", Vector3(-646.0, gy - 0.1, 210.0), 180.0, Vector3.ONE, gas_ov, 1550.0, true)
		_register_footprint(-646.0, 210.0, 16.5)
		_stats["valle_verde"]["buildings"] += 1

	# 2. 7 Cozy Countryside Valley Houses
	var h_cnt := 0
	for attempt in range(70):
		if h_cnt >= 7:
			break
		var ang := _rng.randf_range(0.0, TAU)
		var rad := _rng.randf_range(38.0, 108.0)
		var hx := vv_c.x + cos(ang) * rad
		var hz := vv_c.z + sin(ang) * rad
		if not _can_place_structure(hx, hz, 7.6, 20.0, 3.5):
			continue
		var hy: float = _data.get_height(hx, hz)
		var yaw := _nearest_road_facing_deg(hx, hz, 0.0)
		var glb := IslandPropLibrary.ISLAND_MODELS + ("village_house_b.glb" if (h_cnt % 2 == 0) else "village_house_a.glb")
		_spawn_island_glb(bldg_group, glb, Vector3(hx, hy - 0.2, hz), yaw, Vector3.ONE, {}, 1400.0, h_cnt < 4)
		_register_footprint(hx, hz, 8.0)
		h_cnt += 1
		_stats["valle_verde"]["buildings"] += 1

	# 3. Rural Wooden Electricity Poles (GPU-instanced MultiMesh extracted from preset_02_pole + crossarm!)
	var ep_path := _lib.resolve_polyhaven_path("modular_electricity_poles")
	var pole_mesh := _lib.extract_mesh(ep_path, "preset_02_pole")
	var arm_mesh := _lib.extract_mesh(ep_path, "preset_02_connection_large_01")
	var pole_xf: Array[Transform3D] = []
	var arm_xf: Array[Transform3D] = []
	var ocean_y: float = float(_data.get_ocean_y())

	for rd in _data.get_roads():
		var rname: String = str(rd.get("name", ""))
		if not (rname.contains("Valle Verde") or rname.contains("Aldea Palmar") or rname.contains("Pueblo Vista") or rname.contains("Carretera Oeste")):
			continue
		var pts: Array = rd.get("points", [])
		var hw: float = float(rd.get("width", 8.0)) * 0.5
		var accum := 0.0
		for i in range(pts.size() - 1):
			var p0 = pts[i]
			var p1 = pts[i + 1]
			var a := Vector2(float(p0[0]), float(p0[2]))
			var b := Vector2(float(p1[0]), float(p1[2]))
			var seg_len := a.distance_to(b)
			accum += seg_len
			if accum < 58.0:
				continue
			accum = 0.0
			var dir := (b - a).normalized()
			var perp := Vector2(-dir.y, dir.x)
			var pos2 := a + perp * (hw + 3.6)
			if _is_inside_hero_zone(pos2.x, pos2.y) or _overlaps_footprint(pos2.x, pos2.y, 2.0, 1.0):
				continue
			var py: float = _data.get_height(pos2.x, pos2.y)
			if py < ocean_y + 0.6 or float(_data.get_slope_deg(pos2.x, pos2.y)) > 26.0:
				continue
			var yaw_rad := atan2(-dir.y, dir.x)
			pole_xf.append(Transform3D(Basis(Vector3.UP, yaw_rad).scaled(Vector3(1.15, 1.25, 1.15)), Vector3(pos2.x, py - 0.15, pos2.y)))
			arm_xf.append(Transform3D(Basis(Vector3.UP, yaw_rad).scaled(Vector3(1.15, 1.15, 1.15)), Vector3(pos2.x, py + 6.95, pos2.y)))

	var pole_group := _make_stream_group("RuralElectricityPoles", Vector3(-760.0, 20.0, 120.0), 1150.0)
	_build_multimesh_node(pole_group, "ElectricityPoleShafts", pole_mesh, pole_xf, [], 650.0, false)
	_build_multimesh_node(pole_group, "ElectricityPoleCrossarms", arm_mesh, arm_xf, [], 550.0, false)
	_stats["valle_verde"]["poles"] = pole_xf.size()


# ============================================================================
# 8. CHUNKED 300m MULTIMESH ISLAND VEGETATION & CLIFF BOULDERS
# ============================================================================

func _fbm_cluster(x: float, z: float) -> float:
	var n1 := sin(x * 0.011 + z * 0.008) * cos(x * 0.007 - z * 0.013)
	var n2 := sin(x * 0.027 - z * 0.021 + 1.4) * 0.5
	return clampf(0.5 + 0.35 * n1 + 0.25 * n2, 0.0, 1.0)


func _populate_island_vegetation() -> void:
	var veg_root := Node3D.new()
	veg_root.name = "IslandVegetationChunks"
	add_child(veg_root)

	# Extract game-ready (~280-900 tri) GPU-instanced botanical meshes with PBR & wind shaders!
	# (Replaces 1.6M-17M tri offline Poly Haven scatter trees to keep 60+ FPS across the entire 3.6 km island!)
	var m_palm_a := _lib.extract_mesh(IslandPropLibrary.GEN_MODELS + "palm_curved_a.glb")
	var m_palm_b := _lib.extract_mesh(IslandPropLibrary.GEN_MODELS + "palm_curved_b.glb")
	var m_palm_r := _lib.extract_mesh(IslandPropLibrary.GEN_MODELS + "palm_tall_royal.glb")
	var m_tree_1 := _lib.extract_mesh(IslandPropLibrary.ISLAND_MODELS + "tropical_tree_a.glb")
	var m_tree_2 := _lib.extract_mesh(IslandPropLibrary.ISLAND_MODELS + "tropical_tree_b.glb")
	var m_tree_s := _lib.extract_mesh(IslandPropLibrary.ISLAND_MODELS + "tropical_tree_b.glb")
	var m_pine := _lib.extract_mesh(IslandPropLibrary.ISLAND_MODELS + "mountain_pine.glb")
	var m_shrub := _lib.extract_mesh(_lib.resolve_polyhaven_path("shrub_01"))
	var m_fern := _lib.extract_mesh(_lib.resolve_polyhaven_path("fern_02"), "fern_02_b")
	var m_rock1 := _lib.extract_mesh(_lib.resolve_polyhaven_path("coast_rocks_01"))
	var m_rock2 := _lib.extract_mesh(_lib.resolve_polyhaven_path("coast_rocks_02"))

	var ocean_y: float = float(_data.get_ocean_y())

	# 12 x 12 spatial chunks of 300m x 300m covering [-1800..+1800]
	for cx_i in range(-6, 6):
		for cz_i in range(-6, 6):
			var x0 := float(cx_i) * VEG_CHUNK_SIZE
			var z0 := float(cz_i) * VEG_CHUNK_SIZE
			var x1 := x0 + VEG_CHUNK_SIZE
			var z1 := z0 + VEG_CHUNK_SIZE
			var ccx := 0.5 * (x0 + x1)
			var ccz := 0.5 * (z0 + z1)

			# Quick water-only ocean chunk skip (probe 9 points)
			var has_land := false
			for sx in [0.15, 0.5, 0.85]:
				for sz in [0.15, 0.5, 0.85]:
					if float(_data.get_height(lerpf(x0, x1, sx), lerpf(z0, z1, sz))) > ocean_y + 0.1:
						has_land = true
						break
				if has_land:
					break
			if not has_land:
				continue

			var xf_palm_a: Array[Transform3D] = []
			var xf_palm_b: Array[Transform3D] = []
			var xf_palm_r: Array[Transform3D] = []
			var xf_tree_1: Array[Transform3D] = []
			var xf_tree_2: Array[Transform3D] = []
			var xf_tree_s: Array[Transform3D] = []
			var xf_pine: Array[Transform3D] = []
			var xf_shrub: Array[Transform3D] = []
			var xf_fern: Array[Transform3D] = []
			var xf_rock1: Array[Transform3D] = []
			var xf_rock2: Array[Transform3D] = []

			# Deterministic jittered sampling (~210 candidate spots per 300m land chunk -> lush tropical forest!)
			for s in range(210):
				var px := _rng.randf_range(x0 + 4.0, x1 - 4.0)
				var pz := _rng.randf_range(z0 + 4.0, z1 - 4.0)
				if _is_inside_hero_zone(px, pz):
					continue
				# Keep dense downtown core & harbor container yards clean of wild forest!
				if px >= -615.0 and px <= -58.0 and pz >= -175.0 and pz <= 495.0:
					continue
				if px >= -500.0 and px <= 75.0 and pz >= 560.0 and pz <= 1045.0:
					continue

				var py: float = _data.get_height(px, pz)
				if py < ocean_y + 0.25:
					continue
				var slope: float = float(_data.get_slope_deg(px, pz))
				var road_clr := _road_edge_clearance(px, pz)
				if road_clr < 3.4:
					continue
				if _overlaps_footprint(px, pz, 2.6, 2.0):
					continue

				var yaw := _rng.randf_range(0.0, TAU)

				# 1. Steep rocky coastal cliffs -> weathered boulders
				if slope > 28.0 and py < 65.0 and _rng.randf() < 0.20:
					var rsc := _rng.randf_range(0.14, 0.28)
					var xf_r := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(rsc, rsc * 1.45, rsc)), Vector3(px, py - 0.6, pz))
					if _rng.randf() < 0.5:
						xf_rock1.append(xf_r)
					else:
						xf_rock2.append(xf_r)
					continue

				# 2. High-Altitude Mountain Peaks (> 175m, alpine slopes up to 42 deg!) -> Mountain Pines!
				if py >= 175.0 and py < 306.0 and slope < 42.0:
					if _fbm_cluster(px, pz) > 0.34 and _rng.randf() < 0.62:
						var sc := _rng.randf_range(0.75, 1.15)
						xf_pine.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), Vector3(px, py - 0.45, pz)))
					continue

				if slope > 31.0:
					continue

				# 3. Beaches, Lagoons & Low Coastal Belts (height 0.25..10.5m, slope < 22 deg) -> Tropical Palms!
				if py < 10.5 and slope < 22.0:
					if _fbm_cluster(px, pz) > 0.32 or road_clr < 16.0:
						var sc := _rng.randf_range(0.88, 1.18)
						var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * sc), Vector3(px, py - 0.12, pz))
						var r_p := _rng.randi() % 3
						if r_p == 0: xf_palm_a.append(xf)
						elif r_p == 1: xf_palm_b.append(xf)
						else: xf_palm_r.append(xf)
					if road_clr < 16.0 and _rng.randf() < 0.28:
						xf_shrub.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * _rng.randf_range(0.9, 1.3)), Vector3(px, py - 0.08, pz)))
					continue

				# 4. Lush Green Tropical Slopes (height 5..255m, slope < 30 deg) -> Broadleaf Island Trees + Occasional Palms!
				if py >= 5.0 and py < 255.0 and slope < 30.0:
					var cl := _fbm_cluster(px, pz)
					if cl > 0.34:
						if py < 34.0 and _rng.randf() < 0.22:
							var psc := _rng.randf_range(0.92, 1.16)
							xf_palm_a.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * psc), Vector3(px, py - 0.15, pz)))
						else:
							var tsc := _rng.randf_range(1.55, 2.35)
							var txf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * tsc), Vector3(px, py - 0.25, pz))
							var pick := _rng.randi() % 3
							if pick == 0: xf_tree_1.append(txf)
							elif pick == 1: xf_tree_2.append(txf)
							else: xf_tree_s.append(txf)
					# Undergrowth shrubs & ferns near roads and forest clearings
					if road_clr < 20.0 and _rng.randf() < 0.45:
						if _rng.randf() < 0.55:
							xf_shrub.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * _rng.randf_range(0.9, 1.35)), Vector3(px, py - 0.08, pz)))
						else:
							xf_fern.append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * _rng.randf_range(1.1, 1.65)), Vector3(px, py - 0.05, pz)))

			var total_trees := xf_palm_a.size() + xf_palm_b.size() + xf_palm_r.size() + xf_tree_1.size() + xf_tree_2.size() + xf_tree_s.size() + xf_pine.size()
			var total_under := xf_shrub.size() + xf_fern.size()
			var total_rocks := xf_rock1.size() + xf_rock2.size()
			if total_trees + total_under + total_rocks == 0:
				continue

			var chunk_center := Vector3(ccx, float(_data.get_height(ccx, ccz)), ccz)
			_stats["vegetation"]["chunks"] += 1

			if total_trees > 0:
				var t_node := Node3D.new()
				t_node.name = "VegTrees_%d_%d" % [cx_i, cz_i]
				veg_root.add_child(t_node)
				_stream_groups.append({"node": t_node, "center": chunk_center, "max_dist": 980.0})
				# Shadow casting off on distant MultiMesh forests keeps street FPS super high!
				_build_multimesh_node(t_node, "PalmsA", m_palm_a, xf_palm_a, [], 920.0, false)
				_build_multimesh_node(t_node, "PalmsB", m_palm_b, xf_palm_b, [], 920.0, false)
				_build_multimesh_node(t_node, "PalmsRoyal", m_palm_r, xf_palm_r, [], 920.0, false)
				_build_multimesh_node(t_node, "IslandTree1", m_tree_1, xf_tree_1, [], 900.0, false)
				_build_multimesh_node(t_node, "IslandTree2", m_tree_2, xf_tree_2, [], 900.0, false)
				_build_multimesh_node(t_node, "SmallTree", m_tree_s, xf_tree_s, [], 850.0, false)
				_build_multimesh_node(t_node, "MountainPines", m_pine, xf_pine, [], 950.0, false)

				_stats["vegetation"]["palms"] += xf_palm_a.size() + xf_palm_b.size() + xf_palm_r.size()
				_stats["vegetation"]["broadleaf"] += xf_tree_1.size() + xf_tree_2.size() + xf_tree_s.size()
				_stats["vegetation"]["pines"] += xf_pine.size()

			if total_under > 0:
				var u_node := Node3D.new()
				u_node.name = "VegUnder_%d_%d" % [cx_i, cz_i]
				veg_root.add_child(u_node)
				_stream_groups.append({"node": u_node, "center": chunk_center, "max_dist": 340.0})
				_build_multimesh_node(u_node, "Shrubs", m_shrub, xf_shrub, [], 260.0, false)
				_build_multimesh_node(u_node, "Ferns", m_fern, xf_fern, [], 220.0, false)
				_stats["vegetation"]["shrubs"] += total_under

			if total_rocks > 0:
				var r_node := Node3D.new()
				r_node.name = "CliffRocks_%d_%d" % [cx_i, cz_i]
				veg_root.add_child(r_node)
				_stream_groups.append({"node": r_node, "center": chunk_center, "max_dist": 950.0})
				_build_multimesh_node(r_node, "Rocks01", m_rock1, xf_rock1, [], 880.0, false)
				_build_multimesh_node(r_node, "Rocks02", m_rock2, xf_rock2, [], 880.0, false)
				_stats["vegetation"]["rocks"] += total_rocks
