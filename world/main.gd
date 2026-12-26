extends Node3D
## Solmara Open-World Coordinator Scene — Isla Solmara (3.6 km x 3.6 km)
## Integrates IslandTerrain, RoadNetwork, IslandPopulator, Hero AvenidaDelSol,
## EnvironmentController, GraphicsSettings, LookdevHUD (+ M Interactive Island Map),
## AmbientAudioController, and CaptureHarness.

const PRESET_ORDER := [
	"avenida_sunset",
	"avenida_night",
	"avenida_rain",
	"mirador_sunset",
	"mirador_night",
	"downtown_sunset",
	"pueblo_vista",
	"aldea_palmar",
	"puerto_calma",
	"puerto_norte",
	"punta_faro",
	"cala_esmeralda",
	"island_aerial",
]
const VOXEL_GI_CACHE_PATH := "res://world/street/street_voxel_gi_data.res"

@onready var env_controller: EnvironmentController = $EnvironmentController
@onready var island_terrain: IslandTerrain = $IslandTerrain
@onready var road_network: RoadNetwork = $RoadNetwork
@onready var populator: IslandPopulator = $IslandPopulator
@onready var street: AvenidaDelSol = $AvenidaDelSol
@onready var camera: Camera3D = $ShowcaseCamera
@onready var audio_ctrl: AmbientAudioController = $AmbientAudioController
@onready var hud: LookdevHUD = $LookdevHUD

var _island_data: IslandData = null
var _camera_presets: Dictionary = {}
var _camera_index: int = 0
var _camera_label: String = "Avenida del Sol — Zachód słońca"
var _mouse_captured: bool = false
var _yaw: float = 0.0
var _pitch: float = 0.0
var _move_speed: float = 18.0
var _velocity: Vector3 = Vector3.ZERO
var _last_probe_night: float = -1.0
var _voxel_gi_baked: bool = false
var _hud_accum: float = 0.0
var _stream_accum: float = 0.0
var _hud_forced_hidden: bool = false


func _ready() -> void:
	_island_data = IslandData.get_shared()

	# 1. Build 3.6 km Island Terrain, 25.8 km Road Network, Flagship Avenida del Sol, and Full Island Populator
	island_terrain.build_island_terrain(_island_data)
	road_network.build_roads(_island_data)
	if street.has_method("build_street"):
		street.build_street()
	populator.populate(_island_data)

	_build_island_camera_presets()

	# 2. Register GI/Environment & HUD map regions
	var voxel_gis := street.get_voxel_gi_nodes()
	_load_cached_voxel_gi(voxel_gis)
	env_controller.register_with_graphics_settings(voxel_gis)
	env_controller.set_follow_camera(camera)

	if hud != null:
		hud.set_map_bounds(_island_data.half_size)
		hud.set_map_regions(_island_data.get_all_regions())
		hud.reload_minimap_texture("res://assets/island/island_minimap.png")
		hud.preset_requested.connect(_on_preset_requested)
		hud.sunset_requested.connect(_on_sunset_requested)
		hud.night_requested.connect(_on_night_requested)
		hud.rain_toggled.connect(_on_rain_toggled)
		hud.cycle_toggled.connect(_on_cycle_toggled)
		hud.voxel_gi_toggled.connect(_on_voxel_gi_toggled)
		hud.next_camera_requested.connect(_on_next_camera_requested)
		hud.teleport_requested.connect(_on_teleport_requested)
		hud.map_toggled.connect(_on_map_toggled)

	GraphicsSettings.voxel_gi_toggled.connect(_on_graphics_voxel_gi_changed)

	# 3. Default startup: Golden Hour Sunset on Avenida del Sol
	env_controller.set_preset_sunset()
	_apply_camera_preset("avenida_sunset")
	_sync_world_lights_and_probes(true)
	populator.update_streaming(camera.global_position)
	_refresh_hud()


func _process(delta: float) -> void:
	var map_open := hud != null and hud.is_island_map_open()
	if not map_open:
		_update_free_camera(delta)

	var env_state := env_controller.get_state_summary()
	var night_f := float(env_state.get("night_factor", 0.35))
	var rain_f := float(env_state.get("rain_intensity", 0.0))

	street.update_night_lights(night_f, rain_f)
	populator.update_night_lights(night_f, rain_f)

	if absf(night_f - _last_probe_night) > 0.25:
		_refresh_reflection_probes()
		_last_probe_night = night_f

	_stream_accum += delta
	if _stream_accum >= 0.20:
		_stream_accum = 0.0
		island_terrain.update_streaming(camera.global_position)
		populator.update_streaming(camera.global_position)

	if audio_ctrl != null:
		var alt := camera.global_position.y - _island_data.ocean_y
		var coast_d := _island_data.estimate_coast_distance(camera.global_position)
		audio_ctrl.update_ambience(camera.global_position, rain_f, night_f, alt, coast_d)

	_hud_accum += delta
	if _hud_accum >= 0.08:
		_hud_accum = 0.0
		_refresh_hud()


func _unhandled_input(event: InputEvent) -> void:
	var map_open := hud != null and hud.is_island_map_open()

	if event is InputEventMouseButton and event.pressed:
		if map_open:
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_move_speed = clampf(_move_speed * 1.28, 6.0, 220.0)
			_refresh_hud()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_move_speed = clampf(_move_speed / 1.28, 6.0, 220.0)
			_refresh_hud()
		elif event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_LEFT:
			if not _mouse_captured:
				_set_mouse_captured(true)
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				_set_mouse_captured(false)

	elif event is InputEventMouseMotion and _mouse_captured and not map_open:
		var sens := 0.0022
		_yaw -= event.relative.x * sens
		_pitch = clampf(_pitch - event.relative.y * sens, deg_to_rad(-82.0), deg_to_rad(82.0))
		camera.rotation = Vector3(_pitch, _yaw, 0.0)

	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_M:
				if hud != null:
					hud.toggle_island_map()
			KEY_1:
				_on_preset_requested("low")
			KEY_2:
				_on_preset_requested("high")
			KEY_3:
				_on_preset_requested("ultra")
			KEY_F1:
				_on_sunset_requested()
			KEY_F2:
				_on_night_requested()
			KEY_F3:
				_on_rain_toggled()
			KEY_F4:
				_on_cycle_toggled()
			KEY_F5:
				_on_voxel_gi_toggled()
			KEY_TAB:
				if not map_open:
					_on_next_camera_requested()
			KEY_H:
				_hud_forced_hidden = not _hud_forced_hidden
				set_hud_visible(not _hud_forced_hidden)
			KEY_F12:
				_save_manual_screenshot()
			KEY_ESCAPE:
				if map_open:
					hud.set_island_map_open(false)
				elif _mouse_captured:
					_set_mouse_captured(false)
				else:
					get_tree().quit()


func _update_free_camera(delta: float) -> void:
	var dir := Vector3.ZERO
	var basis := camera.global_transform.basis
	if Input.is_action_pressed(&"move_forward"):
		dir -= basis.z
	if Input.is_action_pressed(&"move_back"):
		dir += basis.z
	if Input.is_action_pressed(&"move_left"):
		dir -= basis.x
	if Input.is_action_pressed(&"move_right"):
		dir += basis.x
	if Input.is_action_pressed(&"move_up"):
		dir += Vector3.UP
	if Input.is_action_pressed(&"move_down"):
		dir -= Vector3.UP

	var speed := _move_speed * (2.6 if Input.is_action_pressed(&"sprint") else 1.0)
	var target_vel := (dir.normalized() * speed) if dir.length_squared() > 0.0001 else Vector3.ZERO
	_velocity = _velocity.lerp(target_vel, clampf(delta * 10.0, 0.0, 1.0))
	if _velocity.length_squared() > 0.00001:
		camera.global_position += _velocity * delta
		camera.global_position.x = clampf(camera.global_position.x, -2100.0, 2100.0)
		camera.global_position.z = clampf(camera.global_position.z, -2100.0, 2100.0)
		var ground_y := maxf(_island_data.ocean_y + 0.6, _island_data.get_height(camera.global_position.x, camera.global_position.z) + 1.0)
		if camera.global_position.y < ground_y:
			camera.global_position.y = ground_y
		camera.global_position.y = minf(camera.global_position.y, 650.0)


func _set_mouse_captured(captured: bool) -> void:
	_mouse_captured = captured
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE)


func _build_island_camera_presets() -> void:
	var h_mir := _island_data.get_height(95.0, -420.0)
	var h_pv := _island_data.get_height(-760.0, -290.0)
	var h_ap := _island_data.get_height(-1050.0, 360.0)
	var h_pn := _island_data.get_height(220.0, -1010.0)
	var h_pf := _island_data.get_height(920.0, -820.0)
	var h_ce := _island_data.get_height(-480.0, -1040.0)
	var h_vv := _island_data.get_height(-680.0, 240.0)

	_camera_presets = {
		"avenida_sunset": {
			"pos": Vector3(1.1, 1.75, 31.2),
			"target": Vector3(-4.2, 4.6, -18.0),
			"fov": 60.0,
			"label": "Avenida del Sol — Zachód słońca",
		},
		"avenida_night": {
			"pos": Vector3(-0.6, 1.65, -40.0),
			"target": Vector3(-3.2, 4.8, 12.0),
			"fov": 60.0,
			"label": "Avenida del Sol — Neonowa noc",
		},
		"avenida_rain": {
			"pos": Vector3(2.4, 1.15, 22.0),
			"target": Vector3(-7.2, 4.8, -15.0),
			"fov": 58.0,
			"label": "Avenida del Sol — Deszczowa noc",
		},
		"mirador_sunset": {
			"pos": Vector3(95.0, maxf(h_mir + 18.0, _island_data.get_height(95.0, -355.0) + 20.0), -355.0),
			"target": Vector3(-210.0, 14.0, 190.0),
			"fov": 64.0,
			"label": "Mirador del Sol — Panorama miasta (148 m)",
		},
		"mirador_night": {
			"pos": Vector3(95.0, maxf(h_mir + 18.0, _island_data.get_height(95.0, -355.0) + 20.0), -355.0),
			"target": Vector3(-210.0, 14.0, 190.0),
			"fov": 64.0,
			"label": "Mirador del Sol — Nocna panorama",
		},
		"downtown_sunset": {
			"pos": Vector3(-280.0, 9.5, 295.0),
			"target": Vector3(-348.0, 24.0, 185.0),
			"fov": 62.0,
			"label": "Distrito Central — Plaza de la Palma i wieżowce",
		},
		"pueblo_vista": {
			"pos": Vector3(-808.0, _island_data.get_height(-808.0, -218.0) + 14.0, -218.0),
			"target": Vector3(-760.0, h_pv + 6.0, -310.0),
			"fov": 60.0,
			"label": "Pueblo Vista — Górska wioska kolonialna",
		},
		"aldea_palmar": {
			"pos": Vector3(-1135.0, maxf(10.0, h_ap + 10.0), 435.0),
			"target": Vector3(-1035.0, h_ap + 2.5, 340.0),
			"fov": 60.0,
			"label": "Aldea Palmar — Wioska rybacka na palach",
		},
		"puerto_calma": {
			"pos": Vector3(55.0, 28.0, 1095.0),
			"target": Vector3(-220.0, 12.0, 860.0),
			"fov": 60.0,
			"label": "Puerto Calma — Port kontenerowy i suwnice",
		},
		"puerto_norte": {
			"pos": Vector3(365.0, h_pn + 22.0, -1185.0),
			"target": Vector3(185.0, h_pn + 4.0, -985.0),
			"fov": 60.0,
			"label": "Puerto Norte — Miasteczko portowe północy",
		},
		"punta_faro": {
			"pos": Vector3(845.0, h_pf + 24.0, -735.0),
			"target": Vector3(920.0, h_pf + 16.0, -820.0),
			"fov": 60.0,
			"label": "Punta Faro — Klif z latarnią morską",
		},
		"cala_esmeralda": {
			"pos": Vector3(-425.0, maxf(24.0, h_ce + 26.0), -1165.0),
			"target": Vector3(-480.0, 10.0, -960.0),
			"fov": 64.0,
			"label": "Cala Esmeralda — Turkusowa laguna i klify",
		},
		"valle_verde": {
			"pos": Vector3(-620.0, h_vv + 10.0, 295.0),
			"target": Vector3(-685.0, h_vv + 3.5, 235.0),
			"fov": 60.0,
			"label": "Valle Verde — Stacja Ruta 7 i Diner",
		},
		"island_aerial": {
			"pos": Vector3(880.0, 390.0, 1120.0),
			"target": Vector3(-200.0, 45.0, -240.0),
			"fov": 60.0,
			"label": "Isla Solmara — Panorama wyspy 3,6×3,6 km",
		},
	}
	# Legacy aliases for Stage 2 harness compatibility
	_camera_presets["sunset"] = _camera_presets["avenida_sunset"]
	_camera_presets["night"] = _camera_presets["avenida_night"]
	_camera_presets["rain_night"] = _camera_presets["avenida_rain"]


func _apply_camera_preset(preset_name: String) -> void:
	var d: Dictionary = _camera_presets.get(preset_name, _camera_presets.get("avenida_sunset", {}))
	if d.is_empty():
		return
	var pos: Vector3 = d.get("pos", Vector3(1.1, 1.75, 31.2))
	var target: Vector3 = d.get("target", Vector3(-4.2, 4.6, -18.0))
	camera.fov = float(d.get("fov", 60.0))
	camera.look_at_from_position(pos, target, Vector3.UP)
	_yaw = camera.rotation.y
	_pitch = camera.rotation.x
	_velocity = Vector3.ZERO
	_camera_label = str(d.get("label", preset_name))
	var idx := PRESET_ORDER.find(preset_name)
	if idx >= 0:
		_camera_index = idx
	populator.update_streaming(camera.global_position)


func _sync_world_lights_and_probes(force_probes: bool = false) -> void:
	var env_state := env_controller.get_state_summary()
	var night_f := float(env_state.get("night_factor", 0.35))
	var rain_f := float(env_state.get("rain_intensity", 0.0))
	street.update_night_lights(night_f, rain_f)
	populator.update_night_lights(night_f, rain_f)
	if force_probes or absf(night_f - _last_probe_night) > 0.2:
		_refresh_reflection_probes()
		_last_probe_night = night_f


func _refresh_reflection_probes() -> void:
	var gi_node := street.get_node_or_null("ProbesAndGI")
	if gi_node == null:
		return
	for child in gi_node.get_children():
		if child is ReflectionProbe:
			var rp := child as ReflectionProbe
			rp.update_mode = ReflectionProbe.UPDATE_ALWAYS
			rp.call_deferred("set", "update_mode", ReflectionProbe.UPDATE_ONCE)


func _load_cached_voxel_gi(voxel_gis: Array[VoxelGI]) -> void:
	if not ResourceLoader.exists(VOXEL_GI_CACHE_PATH):
		return
	var cached := ResourceLoader.load(VOXEL_GI_CACHE_PATH) as VoxelGIData
	if cached == null:
		return
	for vgi in voxel_gis:
		if is_instance_valid(vgi):
			vgi.data = cached
			_voxel_gi_baked = true


func _ensure_voxel_gi_baked() -> void:
	var voxel_gis := street.get_voxel_gi_nodes()
	for vgi in voxel_gis:
		if not is_instance_valid(vgi):
			continue
		if vgi.data != null:
			_voxel_gi_baked = true
			continue
		if vgi.has_method("bake"):
			vgi.bake(street, false)
			_voxel_gi_baked = (vgi.data != null)
			if vgi.data != null:
				ResourceSaver.save(vgi.data, VOXEL_GI_CACHE_PATH)


func _on_graphics_voxel_gi_changed(enabled: bool) -> void:
	if enabled and not _voxel_gi_baked:
		_ensure_voxel_gi_baked()


# ============================================================================
# CAPTURE HARNESS & HUD API
# ============================================================================

func set_hud_visible(vis: bool) -> void:
	if hud != null:
		hud.set_hud_visible(vis)


func configure_shot(shot_name: String) -> void:
	if GraphicsSettings.voxel_gi_enabled and not _voxel_gi_baked:
		_ensure_voxel_gi_baked()
	if hud != null:
		hud.set_island_map_open(false)

	match shot_name:
		"sunset", "avenida_sunset":
			env_controller.set_preset_sunset()
			_apply_camera_preset("avenida_sunset")
		"night", "avenida_night":
			env_controller.set_preset_night()
			_apply_camera_preset("avenida_night")
		"rain_night", "avenida_rain":
			env_controller.set_preset_rain_night()
			_apply_camera_preset("avenida_rain")
		"mirador_sunset":
			env_controller.set_preset_sunset()
			_apply_camera_preset("mirador_sunset")
		"mirador_night":
			env_controller.set_preset_night()
			_apply_camera_preset("mirador_night")
		"downtown_sunset":
			env_controller.set_preset_sunset()
			_apply_camera_preset("downtown_sunset")
		"pueblo_vista":
			env_controller.set_preset_sunset()
			_apply_camera_preset("pueblo_vista")
		"aldea_palmar":
			env_controller.set_preset_sunset()
			_apply_camera_preset("aldea_palmar")
		"puerto_calma":
			env_controller.set_preset_night()
			_apply_camera_preset("puerto_calma")
		"puerto_norte":
			env_controller.set_preset_sunset()
			_apply_camera_preset("puerto_norte")
		"punta_faro":
			env_controller.set_preset_night()
			_apply_camera_preset("punta_faro")
		"cala_esmeralda":
			env_controller.set_preset_sunset()
			_apply_camera_preset("cala_esmeralda")
		"valle_verde":
			env_controller.set_preset_night()
			_apply_camera_preset("valle_verde")
		"island_aerial":
			env_controller.set_preset_sunset()
			_apply_camera_preset("island_aerial")
		"map_overlay":
			env_controller.set_preset_sunset()
			_apply_camera_preset("mirador_sunset")
			set_hud_visible(true)
			if hud != null:
				hud.set_island_map_open(true)
		_:
			env_controller.set_preset_sunset()
			_apply_camera_preset("avenida_sunset")

	_sync_world_lights_and_probes(true)
	populator.update_streaming(camera.global_position)
	_refresh_hud()


func _refresh_hud() -> void:
	if hud == null:
		return
	var reg := _island_data.get_region_at(camera.global_position)
	var loc := {
		"region_name": str(reg.get("name", "Isla Solmara")),
		"region_subtitle": str(reg.get("subtitle", "")),
		"altitude_m": maxf(0.0, camera.global_position.y - _island_data.ocean_y),
		"world_pos": camera.global_position,
		"yaw_rad": _yaw,
		"fly_speed": _move_speed,
	}
	hud.update_telemetry(GraphicsSettings.get_telemetry(), env_controller.get_state_summary(), _camera_label, loc)


func _save_manual_screenshot() -> void:
	var dir_path := ProjectSettings.globalize_path("res://screenshots/manual")
	DirAccess.make_dir_recursive_absolute(dir_path)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var out_path := "%s/solmara_%s.png" % [dir_path, stamp]
	var img := get_viewport().get_texture().get_image()
	if img.save_png(out_path) == OK:
		print("[Solmara] Zapisano zrzut ekranu: " + out_path)


# ============================================================================
# HUD / MAP / HOTKEY HANDLERS
# ============================================================================

func _on_preset_requested(preset_name: String) -> void:
	GraphicsSettings.set_preset_by_name(preset_name)
	_refresh_hud()


func _on_sunset_requested() -> void:
	env_controller.set_preset_sunset()
	_sync_world_lights_and_probes(true)
	_refresh_hud()


func _on_night_requested() -> void:
	env_controller.set_preset_night()
	_sync_world_lights_and_probes(true)
	_refresh_hud()


func _on_rain_toggled() -> void:
	env_controller.toggle_rain(false)
	_sync_world_lights_and_probes(false)
	_refresh_hud()


func _on_cycle_toggled() -> void:
	env_controller.toggle_cycle()
	_refresh_hud()


func _on_voxel_gi_toggled() -> void:
	var next_state := not GraphicsSettings.voxel_gi_enabled
	if next_state and not _voxel_gi_baked:
		_ensure_voxel_gi_baked()
	GraphicsSettings.set_voxel_gi_enabled(next_state)
	_refresh_hud()


func _on_next_camera_requested() -> void:
	_camera_index = (_camera_index + 1) % PRESET_ORDER.size()
	_apply_camera_preset(PRESET_ORDER[_camera_index])
	_refresh_hud()


func _on_map_toggled(is_open: bool) -> void:
	if is_open and _mouse_captured:
		_set_mouse_captured(false)
	_refresh_hud()


func _on_teleport_requested(world_pos: Vector3, region_id: String) -> void:
	# If the destination matches a curated scenic camera preset, jump directly to its hero angle!
	var preset_map := {
		"avenida_del_sol": "avenida_sunset",
		"distrito_central": "downtown_sunset",
		"puerto_calma": "puerto_calma",
		"mirador_del_sol": "mirador_sunset",
		"pueblo_vista": "pueblo_vista",
		"valle_verde": "valle_verde",
		"aldea_palmar": "aldea_palmar",
		"cala_esmeralda": "cala_esmeralda",
		"puerto_norte": "puerto_norte",
		"punta_faro": "punta_faro",
	}
	if preset_map.has(region_id):
		_apply_camera_preset(preset_map[region_id])
	else:
		var ground := maxf(_island_data.ocean_y + 4.0, _island_data.get_height(world_pos.x, world_pos.z))
		var target_pos := Vector3(world_pos.x, ground + 18.0, world_pos.z)
		var look_target := Vector3(0.0, ground + 2.0, 0.0)
		if target_pos.distance_to(look_target) < 10.0:
			look_target = target_pos + Vector3(0.0, -4.0, -40.0)
		camera.look_at_from_position(target_pos, look_target, Vector3.UP)
		_yaw = camera.rotation.y
		_pitch = camera.rotation.x
		_velocity = Vector3.ZERO
		var reg := _island_data.get_region_at(target_pos)
		_camera_label = str(reg.get("name", "Isla Solmara"))
		populator.update_streaming(camera.global_position)
	_refresh_hud()
