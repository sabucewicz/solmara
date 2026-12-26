class_name IslandData
extends RefCounted
## Single-source-of-truth runtime loader & spatial query engine for Isla Solmara
## (3600m x 3600m open-world island, 513x513 float32 heightmap, 30 roads, 14 regions).

const HEIGHTMAP_PATH := "res://assets/island/island_heightmap.bin"
const LAYOUT_PATH := "res://assets/island/island_layout.json"

const DEFAULT_WORLD_SIZE := 3600.0
const DEFAULT_HALF_SIZE := 1800.0
const DEFAULT_OCEAN_Y := -1.10
const DEFAULT_GRID_N := 513

static var _shared_instance: IslandData = null

var world_size: float = DEFAULT_WORLD_SIZE
var half_size: float = DEFAULT_HALF_SIZE
var ocean_y: float = DEFAULT_OCEAN_Y
var grid_n: int = DEFAULT_GRID_N
var cell_size: float = DEFAULT_WORLD_SIZE / float(DEFAULT_GRID_N - 1)
var min_height: float = -24.0
var max_height: float = 318.0
var total_road_km: float = 0.0

var _heights: PackedFloat32Array = PackedFloat32Array()
var _layout: Dictionary = {}
var _regions: Array = []
var _roads: Array = []
var _camera_presets: Dictionary = {}
var _loaded: bool = false


static func get_shared() -> IslandData:
	if _shared_instance == null:
		_shared_instance = IslandData.new()
	return _shared_instance


func _init() -> void:
	load_data()


func load_data() -> bool:
	if _loaded:
		return true

	# 1. Load island_layout.json
	if FileAccess.file_exists(LAYOUT_PATH):
		var jf := FileAccess.open(LAYOUT_PATH, FileAccess.READ)
		if jf != null:
			var parsed = JSON.parse_string(jf.get_as_text())
			jf.close()
			if parsed is Dictionary:
				_layout = parsed
				var w: Dictionary = _layout.get("world", {})
				world_size = float(w.get("size", DEFAULT_WORLD_SIZE))
				half_size = float(w.get("half_size", world_size * 0.5))
				ocean_y = float(w.get("ocean_y", DEFAULT_OCEAN_Y))
				grid_n = int(w.get("grid_size", DEFAULT_GRID_N))
				cell_size = world_size / float(max(1, grid_n - 1))
				min_height = float(w.get("min_height", -24.0))
				max_height = float(w.get("max_height", 318.0))
				total_road_km = float(w.get("total_road_km", 0.0))
				_regions = _layout.get("regions", [])
				_roads = _layout.get("roads", [])
				var cp = _layout.get("camera_presets", {})
				if cp is Dictionary:
					_camera_presets = cp
	else:
		push_error("IslandData: Missing " + LAYOUT_PATH)

	# 2. Load raw float32 little-endian 513x513 heightmap
	var expected_count := grid_n * grid_n
	if FileAccess.file_exists(HEIGHTMAP_PATH):
		var hf := FileAccess.open(HEIGHTMAP_PATH, FileAccess.READ)
		if hf != null:
			var raw := hf.get_buffer(hf.get_length())
			hf.close()
			if raw.size() == expected_count * 4:
				_heights = raw.to_float32_array()
			else:
				push_error("IslandData: Unexpected heightmap byte size %d (expected %d)" % [raw.size(), expected_count * 4])

	if _heights.size() != expected_count:
		_heights.resize(expected_count)
		_heights.fill(ocean_y - 6.0)

	_loaded = true
	return true


func get_ocean_y() -> float:
	return ocean_y


func get_heights_raw() -> PackedFloat32Array:
	return _heights


func get_height_at_grid(ix: int, iz: int) -> float:
	var cx := clampi(ix, 0, grid_n - 1)
	var cz := clampi(iz, 0, grid_n - 1)
	return _heights[cz * grid_n + cx]


## Exact bilinearly interpolated terrain elevation at world (x, z).
func get_height(x: float, z: float) -> float:
	var fx := (x + half_size) / cell_size
	var fz := (z + half_size) / cell_size
	if fx <= 0.0 or fx >= float(grid_n - 1) or fz <= 0.0 or fz >= float(grid_n - 1):
		var cx := clampi(int(round(fx)), 0, grid_n - 1)
		var cz := clampi(int(round(fz)), 0, grid_n - 1)
		return _heights[cz * grid_n + cx]

	var x0 := int(floor(fx))
	var z0 := int(floor(fz))
	var x1 := mini(x0 + 1, grid_n - 1)
	var z1 := mini(z0 + 1, grid_n - 1)
	var tx := fx - float(x0)
	var tz := fz - float(z0)

	var row0 := z0 * grid_n
	var row1 := z1 * grid_n
	var h00 := _heights[row0 + x0]
	var h10 := _heights[row0 + x1]
	var h01 := _heights[row1 + x0]
	var h11 := _heights[row1 + x1]

	var hx0 := h00 + (h10 - h00) * tx
	var hx1 := h01 + (h11 - h01) * tx
	return hx0 + (hx1 - hx0) * tz


## Smooth world-space surface normal via central differences.
func get_normal(x: float, z: float) -> Vector3:
	var eps := maxf(2.0, cell_size * 0.5)
	var hl := get_height(x - eps, z)
	var hr := get_height(x + eps, z)
	var hd := get_height(x, z - eps)
	var hu := get_height(x, z + eps)
	return Vector3(hl - hr, 2.0 * eps, hd - hu).normalized()


## Surface slope angle in degrees [0..90].
func get_slope_deg(x: float, z: float) -> float:
	var n := get_normal(x, z)
	return rad_to_deg(acos(clampf(n.y, -1.0, 1.0)))


func is_inside_hero_avenida(x: float, z: float) -> bool:
	return x >= -14.0 and x <= 56.0 and absf(z) <= 96.0


func get_all_regions() -> Array:
	return _regions


func get_roads() -> Array:
	return _roads


func get_camera_presets() -> Dictionary:
	return _camera_presets


## Returns the highest-priority named Isla Solmara region covering `pos`,
## or a graceful Ocean / Countryside fallback.
func get_region_at(pos: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var best_score: float = -1e9
	var pos2 := Vector2(pos.x, pos.z)

	for r_raw in _regions:
		if not (r_raw is Dictionary):
			continue
		var r: Dictionary = r_raw
		var c = r.get("center", [0.0, 0.0, 0.0])
		var center2 := Vector2(float(c[0]), float(c[2]))
		var rad := maxf(20.0, float(r.get("radius", 120.0)))
		var dist := pos2.distance_to(center2)
		if dist <= rad:
			var prio := float(r.get("priority", 5.0))
			var score := prio * 100.0 - (dist / rad) * 40.0
			if score > best_score:
				best_score = score
				best = r

	if not best.is_empty():
		return best

	var h := get_height(pos.x, pos.z)
	if h <= ocean_y + 0.15:
		return {
			"id": "mar_solmara",
			"name": "Mar de Solmara",
			"subtitle": "Otwarte Wody Tropikalne",
			"center": [pos.x, ocean_y, pos.z],
			"radius": 500.0,
		}
	if h >= 120.0:
		return {
			"id": "sierra_de_oro",
			"name": "Sierra de Oro",
			"subtitle": "Górskie Pasma Tropikalne",
			"center": [-220.0, h, -440.0],
			"radius": 400.0,
		}
	return {
		"id": "isla_solmara",
		"name": "Isla Solmara",
		"subtitle": "Nadmorskie Wzgórza i Drogi",
		"center": [pos.x, h, pos.z],
		"radius": 400.0,
	}


## Approximate horizontal distance (meters) from `pos` to nearest ocean shoreline (capped at 400m).
func estimate_coast_distance(pos: Vector3) -> float:
	var h := get_height(pos.x, pos.z)
	if h <= ocean_y + 0.5:
		return 0.0
	var dirs := [
		Vector2(1.0, 0.0), Vector2(-1.0, 0.0), Vector2(0.0, 1.0), Vector2(0.0, -1.0),
		Vector2(0.707, 0.707), Vector2(-0.707, 0.707), Vector2(0.707, -0.707), Vector2(-0.707, -0.707),
	]
	for step_m: float in [25.0, 60.0, 110.0, 180.0, 270.0, 380.0]:
		for d: Vector2 in dirs:
			if get_height(pos.x + d.x * step_m, pos.z + d.y * step_m) <= ocean_y + 0.15:
				return step_m
	return 400.0
