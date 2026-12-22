extends Node3D
## Solmara Stage 2 Master Coordinator Scene — Avenida del Sol (Look-Dev Benchmark)
## Integrates EnvironmentController, AvenidaDelSol, GraphicsSettings, LookdevHUD,
## AmbientAudioController, smooth Free-Fly / Preset Camera, and CaptureHarness.

const PRESET_ORDER := ["sunset", "night", "rain_night", "beach_sunset", "alley_detail", "overview"]
const VOXEL_GI_CACHE_PATH := "res://world/street/street_voxel_gi_data.res"

@onready var env_controller: EnvironmentController = $EnvironmentController
@onready var street: AvenidaDelSol = $AvenidaDelSol
@onready var camera: Camera3D = $ShowcaseCamera
@onready var audio_ctrl: AmbientAudioController = $AmbientAudioController
@onready var hud: LookdevHUD = $LookdevHUD

var _camera_index: int = 0
var _camera_label: String = "Avenida del Sol — Zachód słońca"
var _mouse_captured: bool = false
var _yaw: float = 0.0
var _pitch: float = 0.0
var _move_speed: float = 9.0
var _velocity: Vector3 = Vector3.ZERO
var _last_probe_night: float = -1.0
var _voxel_gi_baked: bool = false
var _hud_accum: float = 0.0
var _hud_forced_hidden: bool = false


func _ready() -> void:
	# Ensure street is built and register GI/environment targets with GraphicsSettings
	if street.has_method("build_street"):
		street.build_street()

	var voxel_gis := street.get_voxel_gi_nodes()
	_load_cached_voxel_gi(voxel_gis)
	env_controller.register_with_graphics_settings(voxel_gis)
	env_controller.set_follow_camera(camera)

	# Default startup mood: Golden Hour Sunset (post-shower damp boulevard)
	env_controller.set_preset_sunset()
	_apply_camera_preset("sunset")
	_sync_street_and_probes(true)

	# Connect HUD signals cleanly
	if hud != null:
		hud.preset_requested.connect(_on_preset_requested)
		hud.sunset_requested.connect(_on_sunset_requested)
		hud.night_requested.connect(_on_night_requested)
		hud.rain_toggled.connect(_on_rain_toggled)
		hud.cycle_toggled.connect(_on_cycle_toggled)
		hud.voxel_gi_toggled.connect(_on_voxel_gi_toggled)
		hud.next_camera_requested.connect(_on_next_camera_requested)

	GraphicsSettings.voxel_gi_toggled.connect(_on_graphics_voxel_gi_changed)
	_refresh_hud()


func _process(delta: float) -> void:
	_update_free_camera(delta)

	var env_state := env_controller.get_state_summary()
	var night_f := float(env_state.get("night_factor", 0.35))
	var rain_f := float(env_state.get("rain_intensity", 0.0))

	street.update_night_lights(night_f, rain_f)
	if absf(night_f - _last_probe_night) > 0.25:
		_refresh_reflection_probes()
		_last_probe_night = night_f

	if audio_ctrl != null:
		audio_ctrl.update_ambience(camera.global_position, rain_f, night_f)

	_hud_accum += delta
	if _hud_accum >= 0.08:
		_hud_accum = 0.0
		_refresh_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_LEFT:
			if not _mouse_captured:
				_set_mouse_captured(true)
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				_set_mouse_captured(false)

	elif event is InputEventMouseMotion and _mouse_captured:
		var sens := 0.0022
		_yaw -= event.relative.x * sens
		_pitch = clampf(_pitch - event.relative.y * sens, deg_to_rad(-82.0), deg_to_rad(82.0))
		camera.rotation = Vector3(_pitch, _yaw, 0.0)

	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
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
				_on_next_camera_requested()
			KEY_H:
				_hud_forced_hidden = not _hud_forced_hidden
				set_hud_visible(not _hud_forced_hidden)
			KEY_F12:
				_save_manual_screenshot()
			KEY_ESCAPE:
				if _mouse_captured:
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
		camera.global_position.y = clampf(camera.global_position.y, -0.5, 85.0)


func _set_mouse_captured(captured: bool) -> void:
	_mouse_captured = captured
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE)


func _apply_camera_preset(preset_name: String) -> void:
	var d := street.get_camera_preset(preset_name)
	if d.is_empty():
		return
	var pos: Vector3 = d.get("pos", Vector3(1.8, 1.75, 34.0))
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


func _sync_street_and_probes(force_probes: bool = false) -> void:
	var env_state := env_controller.get_state_summary()
	var night_f := float(env_state.get("night_factor", 0.35))
	var rain_f := float(env_state.get("rain_intensity", 0.0))
	street.update_night_lights(night_f, rain_f)
	if force_probes or absf(night_f - _last_probe_night) > 0.2:
		_refresh_reflection_probes()
		_last_probe_night = night_f


func _refresh_reflection_probes() -> void:
	var gi_node := street.get_node_or_null("GIAndReflections")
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
			print("[Solmara] Baking StreetVoxelGI (SUBDIV_128) on first VoxelGI activation...")
			vgi.bake(street, false)
			_voxel_gi_baked = (vgi.data != null)
			if vgi.data != null:
				ResourceSaver.save(vgi.data, VOXEL_GI_CACHE_PATH)
				print("[Solmara] Saved VoxelGIData cache to: " + VOXEL_GI_CACHE_PATH)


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

	match shot_name:
		"sunset", "boulevard_hero":
			env_controller.set_preset_sunset()
			_apply_camera_preset("sunset")
		"night":
			env_controller.set_preset_night()
			_apply_camera_preset("night")
		"rain_night":
			env_controller.set_preset_rain_night()
			_apply_camera_preset("rain_night")
		"rain_sunset":
			env_controller.set_preset_sunset()
			env_controller.set_rain_enabled(true, true)
			_apply_camera_preset("sunset")
		"beach_sunset":
			env_controller.set_preset_sunset()
			_apply_camera_preset("beach_sunset")
		"alley_detail":
			env_controller.set_preset_night()
			_apply_camera_preset("alley_detail")
		"overview":
			env_controller.set_preset_sunset()
			_apply_camera_preset("overview")
		"night_hud":
			env_controller.set_preset_night()
			_apply_camera_preset("night")
			set_hud_visible(true)
		_:
			env_controller.set_preset_sunset()
			_apply_camera_preset("sunset")

	_sync_street_and_probes(true)
	_refresh_hud()


func _refresh_hud() -> void:
	if hud == null:
		return
	hud.update_telemetry(GraphicsSettings.get_telemetry(), env_controller.get_state_summary(), _camera_label)


func _save_manual_screenshot() -> void:
	var dir_path := ProjectSettings.globalize_path("res://screenshots/manual")
	DirAccess.make_dir_recursive_absolute(dir_path)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var out_path := "%s/solmara_%s.png" % [dir_path, stamp]
	var img := get_viewport().get_texture().get_image()
	if img.save_png(out_path) == OK:
		print("[Solmara] Zapisano zrzut ekranu: " + out_path)


# ============================================================================
# HUD / HOTKEY HANDLERS
# ============================================================================

func _on_preset_requested(preset_name: String) -> void:
	GraphicsSettings.set_preset_by_name(preset_name)
	_refresh_hud()


func _on_sunset_requested() -> void:
	env_controller.set_preset_sunset()
	_sync_street_and_probes(true)
	_refresh_hud()


func _on_night_requested() -> void:
	env_controller.set_preset_night()
	_sync_street_and_probes(true)
	_refresh_hud()


func _on_rain_toggled() -> void:
	env_controller.toggle_rain(false)
	_sync_street_and_probes(false)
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
