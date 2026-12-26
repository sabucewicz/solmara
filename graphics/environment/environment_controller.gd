class_name EnvironmentController
extends Node3D
## Master Atmosphere, Sky, Day/Night Cycle, Volumetric Fog, and GPU Tropical Rain
## controller for Solmara (Godot 4.8 Forward+, AgX tonemap, Vulkan 1.4).

signal time_changed(hours: float)
signal weather_changed(rain_enabled: bool, wetness: float)

const SKY_SHADER_PATH := "res://graphics/shaders/tropical_sky.gdshader"
const RAIN_STREAK_SHADER_PATH := "res://graphics/shaders/rain_streak.gdshader"
const RAIN_SPLASH_SHADER_PATH := "res://graphics/shaders/rain_splash.gdshader"

@export_range(0.0, 24.0, 0.01) var time_of_day: float = 18.65
@export var rain_enabled: bool = false
@export_range(0.0, 1.0, 0.01) var wetness: float = 0.42
@export var cycle_enabled: bool = false
@export_range(0.02, 4.0, 0.01) var cycle_hours_per_second: float = 0.35
@export var auto_register_graphics_settings: bool = true

var world_env: WorldEnvironment = null
var sun_light: DirectionalLight3D = null
var moon_light: DirectionalLight3D = null

var _env: Environment = null
var _sky_mat: ShaderMaterial = null
var _rain_rig: Node3D = null
var _rain_particles: GPUParticles3D = null
var _rain_process_mat: ParticleProcessMaterial = null
var _rain_streak_mat: ShaderMaterial = null
var _splash_particles: GPUParticles3D = null
var _splash_process_mat: ParticleProcessMaterial = null
var _splash_mat: ShaderMaterial = null
var _follow_camera: Camera3D = null

var _base_wetness: float = 0.42
var _current_rain: float = 0.0
var _target_rain: float = 0.0
var _current_wetness: float = 0.42
var _target_wetness: float = 0.42
var _current_wind: float = 0.32
var _target_wind: float = 0.32
var _current_night: float = 0.35
var _initialized: bool = false


func _ready() -> void:
	_base_wetness = wetness
	_current_wetness = wetness
	_target_wetness = wetness
	_current_rain = 1.0 if rain_enabled else 0.0
	_target_rain = _current_rain
	_current_wind = 0.85 if rain_enabled else 0.32
	_target_wind = _current_wind

	_setup_world_environment()
	_setup_lights()
	_setup_rain_system()
	_initialized = true

	_apply_atmosphere(true)

	if auto_register_graphics_settings and has_node("/root/GraphicsSettings"):
		var empty_vgi: Array[VoxelGI] = []
		get_node("/root/GraphicsSettings").call("register_scene_targets", world_env, sun_light, empty_vgi, self)


func _process(delta: float) -> void:
	if not _initialized:
		return

	var needs_update := false

	if cycle_enabled:
		time_of_day = fposmod(time_of_day + cycle_hours_per_second * delta, 24.0)
		needs_update = true
		time_changed.emit(time_of_day)

	if not is_equal_approx(_current_rain, _target_rain):
		var rain_rate := 0.55 if _target_rain > _current_rain else 0.45
		_current_rain = move_toward(_current_rain, _target_rain, rain_rate * delta)
		needs_update = true

	if not is_equal_approx(_current_wetness, _target_wetness):
		var wet_rate := 0.35 if _target_wetness > _current_wetness else 0.22
		_current_wetness = move_toward(_current_wetness, _target_wetness, wet_rate * delta)
		wetness = _current_wetness
		needs_update = true

	if not is_equal_approx(_current_wind, _target_wind):
		_current_wind = move_toward(_current_wind, _target_wind, 0.50 * delta)
		needs_update = true

	if needs_update:
		_apply_atmosphere(false)

	_update_rain_rig_position()


## Sets time of day in hours [0.0 .. 24.0) and immediately refreshes lighting, sky & fog.
func set_time_of_day(hours: float) -> void:
	time_of_day = fposmod(hours, 24.0)
	if _initialized:
		_apply_atmosphere(false)
	time_changed.emit(time_of_day)


## Golden hour coastal sunset preset (18:39, warm post-shower damp sheen).
func set_preset_sunset() -> void:
	cycle_enabled = false
	time_of_day = 18.65
	_base_wetness = 0.42
	wetness = 0.42
	_current_wetness = 0.42
	_target_wetness = 0.42
	rain_enabled = false
	_current_rain = 0.0
	_target_rain = 0.0
	_current_wind = 0.32
	_target_wind = 0.32
	if _initialized:
		_apply_atmosphere(true)
	time_changed.emit(time_of_day)
	weather_changed.emit(rain_enabled, _current_wetness)


## Neon coastal night preset (22:36, glossy damp boulevard reflections).
func set_preset_night() -> void:
	cycle_enabled = false
	time_of_day = 22.6
	_base_wetness = 0.58
	wetness = 0.58
	_current_wetness = 0.58
	_target_wetness = 0.58
	rain_enabled = false
	_current_rain = 0.0
	_target_rain = 0.0
	_current_wind = 0.28
	_target_wind = 0.28
	if _initialized:
		_apply_atmosphere(true)
	time_changed.emit(time_of_day)
	weather_changed.emit(rain_enabled, _current_wetness)


## Convenience preset for stormy neon night (22:36 + heavy tropical downpour).
func set_preset_rain_night() -> void:
	cycle_enabled = false
	time_of_day = 22.6
	_base_wetness = 0.58
	set_rain_enabled(true, true)
	time_changed.emit(time_of_day)


## Convenience preset for bright sunny coastal afternoon (14:00).
func set_preset_day() -> void:
	cycle_enabled = false
	time_of_day = 14.0
	_base_wetness = 0.05
	wetness = 0.05
	_current_wetness = 0.05
	_target_wetness = 0.05
	rain_enabled = false
	_current_rain = 0.0
	_target_rain = 0.0
	_current_wind = 0.25
	_target_wind = 0.25
	if _initialized:
		_apply_atmosphere(true)
	time_changed.emit(time_of_day)
	weather_changed.emit(rain_enabled, _current_wetness)


## Enables or disables heavy tropical rain (smooth transition by default, or instant for captures).
func set_rain_enabled(enabled: bool, instant: bool = false) -> void:
	rain_enabled = enabled
	if enabled:
		_target_rain = 1.0
		_target_wetness = 0.98
		_target_wind = 0.85
	else:
		_target_rain = 0.0
		_target_wetness = _base_wetness
		_target_wind = 0.30

	if instant:
		_current_rain = _target_rain
		_current_wetness = _target_wetness
		_current_wind = _target_wind
		wetness = _current_wetness

	if _initialized:
		_apply_atmosphere(instant)
		if instant and enabled:
			_restart_rain_particles_warm()
	weather_changed.emit(rain_enabled, _current_wetness)


func toggle_rain(instant: bool = false) -> bool:
	set_rain_enabled(not rain_enabled, instant)
	return rain_enabled


## Toggles continuous real-time day/night cycle and returns the new state.
func toggle_cycle() -> bool:
	cycle_enabled = not cycle_enabled
	return cycle_enabled


func set_cycle_enabled(enabled: bool) -> void:
	cycle_enabled = enabled


## Anchors GPU rain emitters around the given camera (falls back to active viewport camera if null).
func set_follow_camera(cam: Camera3D) -> void:
	_follow_camera = cam
	_update_rain_rig_position()


## Registers this controller's WorldEnvironment, SunLight, and optional VoxelGIs with GraphicsSettings.
func register_with_graphics_settings(voxel_gis: Array[VoxelGI] = []) -> void:
	if has_node("/root/GraphicsSettings") and world_env != null:
		get_node("/root/GraphicsSettings").call("register_scene_targets", world_env, sun_light, voxel_gis, self)


## Adjusts rain particle density ratio (used optionally by GraphicsSettings presets).
func set_rain_quality_scale(ratio: float) -> void:
	var clamped := clampf(ratio, 0.25, 1.0)
	if _rain_particles != null:
		_rain_particles.amount_ratio = clamped
	if _splash_particles != null:
		_splash_particles.amount_ratio = clamped


## Returns formatted Polish HUD state summary for Solmara UI & telemetry.
func get_state_summary() -> Dictionary:
	var total_minutes := int(round(fposmod(time_of_day, 24.0) * 60.0)) % (24 * 60)
	var hh := int(total_minutes / 60)
	var mm := total_minutes % 60
	return {
		"time_hours": snappedf(time_of_day, 0.01),
		"time_string": "%02d:%02d" % [hh, mm],
		"phase_name": _get_phase_name_pl(time_of_day),
		"rain": rain_enabled,
		"rain_intensity": snappedf(_current_rain, 0.02),
		"wetness": snappedf(_current_wetness, 0.02),
		"wind": snappedf(_current_wind, 0.02),
		"night_factor": snappedf(_current_night, 0.02),
		"cycle_running": cycle_enabled,
	}


func _get_phase_name_pl(hours: float) -> String:
	var h := fposmod(hours, 24.0)
	if h >= 5.0 and h < 7.5:
		return "Świt"
	elif h >= 7.5 and h < 11.5:
		return "Poranek"
	elif h >= 11.5 and h < 16.8:
		return "Popołudnie"
	elif h >= 16.8 and h < 19.2:
		return "Zachód słońca"
	elif h >= 19.2 and h < 20.4:
		return "Zmierzch"
	return "Noc"


func _setup_world_environment() -> void:
	world_env = get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world_env == null:
		world_env = WorldEnvironment.new()
		world_env.name = "WorldEnvironment"
		add_child(world_env)

	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY

	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	sky.process_mode = Sky.PROCESS_MODE_REALTIME

	_sky_mat = ShaderMaterial.new()
	var sky_shader := load(SKY_SHADER_PATH) as Shader
	if sky_shader != null:
		_sky_mat.shader = sky_shader
	sky.sky_material = _sky_mat
	_env.sky = sky

	# Ambient & Reflections driven directly by dynamic procedural coastal sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_sky_contribution = 0.85
	_env.ambient_light_energy = 1.0
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	# AgX Filmic Tonemapping (Godot 4.8 Forward+)
	_env.tonemap_mode = Environment.TONE_MAPPER_AGX
	_env.tonemap_exposure = 1.04
	_env.tonemap_white = 6.0

	# SDFGI Cascades (tuned for coastal street-level neon bounce at 60 FPS on RTX 3060)
	_env.sdfgi_enabled = true
	_env.sdfgi_cascades = 4
	_env.sdfgi_min_cell_size = 0.25
	_env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
	_env.sdfgi_use_occlusion = true
	_env.sdfgi_read_sky_light = true
	_env.sdfgi_bounce_feedback = 0.55
	_env.sdfgi_energy = 1.0
	_env.sdfgi_normal_bias = 1.1
	_env.sdfgi_probe_bias = 1.1

	# Screen-Space Reflections (essential for wet asphalt & coastal puddles)
	_env.ssr_enabled = true
	_env.ssr_max_steps = 64
	_env.ssr_fade_in = 0.12
	_env.ssr_fade_out = 2.0
	_env.ssr_depth_tolerance = 0.25

	# Screen-Space Ambient Occlusion
	_env.ssao_enabled = true
	_env.ssao_radius = 1.15
	_env.ssao_intensity = 1.65
	_env.ssao_power = 1.5
	_env.ssao_detail = 0.5
	_env.ssao_horizon = 0.06
	_env.ssao_light_affect = 0.15

	# Screen-Space Indirect Lighting (enabled on Ultra preset via GraphicsSettings)
	_env.ssil_enabled = false
	_env.ssil_radius = 4.5
	_env.ssil_intensity = 0.85
	_env.ssil_normal_rejection = 1.0

	# Distant Open-World Aerial Atmospheric Fog (3.6 km mountain & town vista depth)
	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	_env.fog_light_color = Color(0.95, 0.52, 0.36)
	_env.fog_light_energy = 1.0
	_env.fog_sun_scatter = 0.26
	_env.fog_density = 0.00038
	_env.fog_aerial_perspective = 0.72
	_env.fog_sky_affect = 0.45

	# Volumetric Coastal Fog
	_env.volumetric_fog_enabled = true
	_env.volumetric_fog_density = 0.0045
	_env.volumetric_fog_albedo = Color(0.92, 0.64, 0.48)
	_env.volumetric_fog_emission = Color(0.08, 0.06, 0.09)
	_env.volumetric_fog_emission_energy = 0.14
	_env.volumetric_fog_gi_inject = 1.0
	_env.volumetric_fog_anisotropy = 0.62
	_env.volumetric_fog_length = 280.0
	_env.volumetric_fog_detail_spread = 1.5
	_env.volumetric_fog_ambient_inject = 0.35
	_env.volumetric_fog_sky_affect = 0.26
	_env.volumetric_fog_temporal_reprojection_enabled = true
	_env.volumetric_fog_temporal_reprojection_amount = 0.90

	# Silky Optical Bloom / Glow (balanced for AgX + vivid Art Deco neons)
	_env.glow_enabled = true
	_env.glow_normalized = true
	_env.glow_intensity = 0.34
	_env.glow_strength = 0.88
	_env.glow_bloom = 0.10
	_env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	_env.glow_hdr_threshold = 1.12
	_env.glow_hdr_scale = 2.0
	_env.glow_hdr_luminance_cap = 14.0
	_env.set_glow_level(0, 0.0)
	_env.set_glow_level(1, 0.35)
	_env.set_glow_level(2, 0.78)
	_env.set_glow_level(3, 0.92)
	_env.set_glow_level(4, 0.62)
	_env.set_glow_level(5, 0.30)
	_env.set_glow_level(6, 0.10)

	# Gentle Filmic Color Contrast & Tropical Vibrance
	_env.adjustment_enabled = true
	_env.adjustment_brightness = 1.0
	_env.adjustment_contrast = 1.04
	_env.adjustment_saturation = 1.08

	world_env.environment = _env


func _setup_lights() -> void:
	# Primary Sun DirectionalLight3D (LIGHT0 in sky shader)
	sun_light = get_node_or_null("SunLight") as DirectionalLight3D
	if sun_light == null:
		sun_light = DirectionalLight3D.new()
		sun_light.name = "SunLight"
		add_child(sun_light)

	sun_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun_light.directional_shadow_max_distance = 240.0
	sun_light.directional_shadow_blend_splits = true
	sun_light.directional_shadow_fade_start = 0.82
	sun_light.directional_shadow_split_1 = 0.06
	sun_light.directional_shadow_split_2 = 0.18
	sun_light.directional_shadow_split_3 = 0.44
	sun_light.shadow_bias = 0.04
	sun_light.shadow_normal_bias = 1.35
	sun_light.shadow_blur = 1.25
	sun_light.light_angular_distance = 0.65
	sun_light.light_volumetric_fog_energy = 1.45

	# Secondary Moon DirectionalLight3D (LIGHT1 in sky shader)
	moon_light = get_node_or_null("MoonLight") as DirectionalLight3D
	if moon_light == null:
		moon_light = DirectionalLight3D.new()
		moon_light.name = "MoonLight"
		add_child(moon_light)

	moon_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
	moon_light.shadow_enabled = false
	moon_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	moon_light.directional_shadow_max_distance = 180.0
	moon_light.directional_shadow_blend_splits = true
	moon_light.directional_shadow_fade_start = 0.80
	moon_light.directional_shadow_split_1 = 0.07
	moon_light.directional_shadow_split_2 = 0.20
	moon_light.directional_shadow_split_3 = 0.48
	moon_light.shadow_bias = 0.05
	moon_light.shadow_normal_bias = 1.5
	moon_light.shadow_blur = 2.0
	moon_light.light_angular_distance = 0.85
	moon_light.light_volumetric_fog_energy = 1.15


func _setup_rain_system() -> void:
	_rain_rig = get_node_or_null("RainRig") as Node3D
	if _rain_rig == null:
		_rain_rig = Node3D.new()
		_rain_rig.name = "RainRig"
		add_child(_rain_rig)

	# --- 1. Primary Elongated Translucent GPU Rain Streaks ---
	_rain_particles = GPUParticles3D.new()
	_rain_particles.name = "RainParticles"
	_rain_particles.amount = 4200
	_rain_particles.lifetime = 0.88
	_rain_particles.preprocess = 0.65
	_rain_particles.fixed_fps = 60
	_rain_particles.interpolate = true
	_rain_particles.local_coords = false
	_rain_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain_particles.visibility_aabb = AABB(Vector3(-42.0, -34.0, -42.0), Vector3(84.0, 62.0, 84.0))
	_rain_particles.emitting = false

	_rain_process_mat = ParticleProcessMaterial.new()
	_rain_process_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_rain_process_mat.emission_box_extents = Vector3(12.5, 2.0, 12.5)
	_rain_process_mat.particle_flag_align_y = true
	_rain_process_mat.direction = Vector3(-0.18, -1.0, 0.12)
	_rain_process_mat.spread = 3.5
	_rain_process_mat.initial_velocity_min = 21.0
	_rain_process_mat.initial_velocity_max = 28.0
	_rain_process_mat.gravity = Vector3(-3.2, -16.0, 1.8)
	_rain_process_mat.scale_min = 0.80
	_rain_process_mat.scale_max = 1.32

	var rain_alpha_grad := Gradient.new()
	rain_alpha_grad.offsets = PackedFloat32Array([0.0, 0.12, 0.82, 1.0])
	rain_alpha_grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.0),
		Color(1.0, 1.0, 1.0, 0.95),
		Color(1.0, 1.0, 1.0, 0.88),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	var rain_grad_tex := GradientTexture1D.new()
	rain_grad_tex.gradient = rain_alpha_grad
	_rain_process_mat.color_ramp = rain_grad_tex
	_rain_particles.process_material = _rain_process_mat

	var streak_mesh := QuadMesh.new()
	streak_mesh.size = Vector2(0.014, 0.96)
	_rain_streak_mat = ShaderMaterial.new()
	var streak_shader := load(RAIN_STREAK_SHADER_PATH) as Shader
	if streak_shader != null:
		_rain_streak_mat.shader = streak_shader
	streak_mesh.material = _rain_streak_mat
	_rain_particles.draw_pass_1 = streak_mesh
	_rain_rig.add_child(_rain_particles)

	# --- 2. Secondary Ground Splash & Coastal Rain Mist ---
	_splash_particles = GPUParticles3D.new()
	_splash_particles.name = "RainSplashParticles"
	_splash_particles.amount = 650
	_splash_particles.lifetime = 0.20
	_splash_particles.preprocess = 0.25
	_splash_particles.fixed_fps = 60
	_splash_particles.interpolate = true
	_splash_particles.local_coords = false
	_splash_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_splash_particles.visibility_aabb = AABB(Vector3(-34.0, -6.0, -34.0), Vector3(68.0, 16.0, 68.0))
	_splash_particles.emitting = false

	_splash_process_mat = ParticleProcessMaterial.new()
	_splash_process_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_splash_process_mat.emission_box_extents = Vector3(13.5, 0.02, 13.5)
	_splash_process_mat.direction = Vector3(0.0, 1.0, 0.0)
	_splash_process_mat.spread = 18.0
	_splash_process_mat.initial_velocity_min = 0.35
	_splash_process_mat.initial_velocity_max = 0.85
	_splash_process_mat.gravity = Vector3(-0.4, -3.5, 0.2)
	_splash_process_mat.scale_min = 0.65
	_splash_process_mat.scale_max = 1.25

	var splash_scale_curve := Curve.new()
	splash_scale_curve.add_point(Vector2(0.0, 0.35))
	splash_scale_curve.add_point(Vector2(0.45, 1.0))
	splash_scale_curve.add_point(Vector2(1.0, 1.35))
	var splash_scale_tex := CurveTexture.new()
	splash_scale_tex.curve = splash_scale_curve
	_splash_process_mat.scale_curve = splash_scale_tex

	var splash_grad := Gradient.new()
	splash_grad.offsets = PackedFloat32Array([0.0, 0.20, 0.72, 1.0])
	splash_grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.0),
		Color(1.0, 1.0, 1.0, 0.70),
		Color(1.0, 1.0, 1.0, 0.30),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	var splash_grad_tex := GradientTexture1D.new()
	splash_grad_tex.gradient = splash_grad
	_splash_process_mat.color_ramp = splash_grad_tex
	_splash_particles.process_material = _splash_process_mat

	var splash_mesh := QuadMesh.new()
	splash_mesh.size = Vector2(0.11, 0.085)
	_splash_mat = ShaderMaterial.new()
	var splash_shader := load(RAIN_SPLASH_SHADER_PATH) as Shader
	if splash_shader != null:
		_splash_mat.shader = splash_shader
	splash_mesh.material = _splash_mat
	_splash_particles.draw_pass_1 = splash_mesh
	_rain_rig.add_child(_splash_particles)


func _restart_rain_particles_warm() -> void:
	if _rain_particles != null:
		_rain_particles.emitting = true
		_rain_particles.restart()
	if _splash_particles != null:
		_splash_particles.emitting = true
		_splash_particles.restart()


func _update_rain_rig_position() -> void:
	if _rain_rig == null:
		return
	var cam := _follow_camera
	if cam == null or not is_instance_valid(cam):
		var vp := get_viewport()
		if vp != null:
			cam = vp.get_camera_3d()
	if cam == null:
		return

	var cam_pos := cam.global_position
	var fwd := -cam.global_basis.z
	var fwd_xz := Vector3(fwd.x, 0.0, fwd.z)
	if fwd_xz.length_squared() > 0.001:
		fwd_xz = fwd_xz.normalized()
	else:
		fwd_xz = Vector3(0.0, 0.0, -1.0)

	if _rain_particles != null:
		_rain_particles.global_position = Vector3(
			cam_pos.x + fwd_xz.x * 7.5,
			cam_pos.y + 12.5,
			cam_pos.z + fwd_xz.z * 7.5
		)
	if _splash_particles != null:
		# Snap micro-splashes to road/terrain elevation directly ahead of viewer across 318m island;
		# automatically suppress ground splashes when flying high above terrain
		var splash_xz := Vector3(cam_pos.x + fwd_xz.x * 7.0, cam_pos.y, cam_pos.z + fwd_xz.z * 7.0)
		var ground_y := 0.05
		var show_splash := _current_rain > 0.03
		if show_splash:
			var w3d := get_world_3d()
			if w3d != null and w3d.direct_space_state != null:
				var query := PhysicsRayQueryParameters3D.create(
					Vector3(splash_xz.x, cam_pos.y + 4.0, splash_xz.z),
					Vector3(splash_xz.x, cam_pos.y - 26.0, splash_xz.z)
				)
				var hit := w3d.direct_space_state.intersect_ray(query)
				if not hit.is_empty():
					ground_y = (hit["position"] as Vector3).y + 0.04
				elif cam_pos.y > 18.0:
					show_splash = false
				else:
					ground_y = maxf(-1.05, cam_pos.y - 1.75)
			elif cam_pos.y > 18.0:
				show_splash = false
		_splash_particles.emitting = show_splash
		_splash_particles.global_position = Vector3(splash_xz.x, ground_y, splash_xz.z)


func _compute_sun_direction(hours: float) -> Vector3:
	# Smooth 24h coastal solar arc calibrated so 18.65h places the sun at ~8.2 deg elevation
	# over the (+X, -Z) ocean horizon shining obliquely onto the Art Deco facades at -X.
	var angle := (fposmod(hours, 24.0) - 12.6) * (TAU / 24.0)
	var sin_elev := clampf(0.152 + 0.72 * cos(angle), -0.88, 0.92)
	var cos_elev := sqrt(maxf(0.0, 1.0 - sin_elev * sin_elev))

	var hx := 0.69 + 0.16 * cos(angle)
	var hz := -0.72 * sin(angle)
	var h_vec := Vector2(hx, hz)
	if h_vec.length_squared() < 0.0001:
		h_vec = Vector2(0.7, -0.7).normalized()
	else:
		h_vec = h_vec.normalized()

	return Vector3(h_vec.x * cos_elev, sin_elev, h_vec.y * cos_elev).normalized()


func _compute_moon_direction(sun_dir: Vector3) -> Vector3:
	# Rises gracefully over the (+X, -Z) coastal ocean bay after sunset (~32 deg at 22.6h)
	var moon_sin_elev := clampf(-sun_dir.y * 0.96 + 0.075, -0.60, 0.72)
	var moon_cos_elev := sqrt(maxf(0.0, 1.0 - moon_sin_elev * moon_sin_elev))
	var mh := Vector2(0.64, -0.77).normalized()
	return Vector3(mh.x * moon_cos_elev, moon_sin_elev, mh.y * moon_cos_elev).normalized()


func _orient_directional_light(light: DirectionalLight3D, dir_to_source: Vector3) -> void:
	if light == null:
		return
	# DirectionalLight3D illuminates along -Z, so looking from +dir_to_source toward origin
	# ensures LIGHT0_DIRECTION / LIGHT1_DIRECTION in sky shader equals +dir_to_source!
	var pos := dir_to_source * 100.0
	var up := Vector3.UP if absf(dir_to_source.y) < 0.98 else Vector3.FORWARD
	light.look_at_from_position(pos, Vector3.ZERO, up)


func _apply_atmosphere(_immediate: bool) -> void:
	var sun_dir := _compute_sun_direction(time_of_day)
	var moon_dir := _compute_moon_direction(sun_dir)
	var sun_y := sun_dir.y

	# Smooth atmospheric regime weights
	var day_w := smoothstep(-0.04, 0.34, sun_y)
	var sunset_w := smoothstep(-0.12, 0.05, sun_y) * (1.0 - smoothstep(0.14, 0.42, sun_y))
	var night_w := 1.0 - smoothstep(-0.10, 0.30, sun_y)
	var deep_night_w := 1.0 - smoothstep(-0.14, 0.02, sun_y)
	var rain := clampf(_current_rain, 0.0, 1.0)
	var wet := clampf(_current_wetness, 0.0, 1.0)
	var wind := clampf(_current_wind, 0.0, 1.0)
	_current_night = night_w

	# 1. Update Solmara global shader parameters
	RenderingServer.global_shader_parameter_set(&"solmara_wetness", wet)
	RenderingServer.global_shader_parameter_set(&"solmara_rain", rain)
	RenderingServer.global_shader_parameter_set(&"solmara_night", night_w)
	RenderingServer.global_shader_parameter_set(&"solmara_wind", wind)

	# 2. Orient & Shade SunLight (LIGHT0)
	_orient_directional_light(sun_light, sun_dir)
	var sun_above := smoothstep(-0.045, 0.04, sun_y)
	var sun_col_low := Color(1.0, 0.44, 0.16)
	var sun_col_golden := Color(1.0, 0.68, 0.36)
	var sun_col_day := Color(1.0, 0.96, 0.90)
	var sun_col := sun_col_low.lerp(sun_col_golden, smoothstep(0.0, 0.15, sun_y))
	sun_col = sun_col.lerp(sun_col_day, smoothstep(0.14, 0.46, sun_y))
	sun_col = sun_col.lerp(Color(0.68, 0.75, 0.86), rain * 0.65)
	sun_light.light_color = sun_col

	var base_sun_energy := lerpf(2.25, 2.95, smoothstep(0.14, 0.55, sun_y)) * sun_above
	sun_light.light_energy = base_sun_energy * lerpf(1.0, 0.22, rain)
	var sun_active := sun_y > -0.045 and sun_light.light_energy > 0.02
	sun_light.visible = sun_active
	sun_light.shadow_enabled = sun_active
	sun_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY if sun_active else DirectionalLight3D.SKY_MODE_LIGHT_ONLY

	# 3. Orient & Shade MoonLight (LIGHT1 — shadow caster only once sun sets)
	_orient_directional_light(moon_light, moon_dir)
	var moon_above := smoothstep(-0.02, 0.10, moon_dir.y)
	moon_light.light_color = Color(0.50, 0.68, 1.0).lerp(Color(0.38, 0.50, 0.70), rain * 0.5)
	moon_light.light_energy = 0.24 * deep_night_w * moon_above * lerpf(1.0, 0.48, rain)
	var moon_active := deep_night_w > 0.04 and moon_above > 0.01
	moon_light.visible = moon_active
	moon_light.shadow_enabled = moon_active and (not sun_active)
	moon_light.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY if moon_active else DirectionalLight3D.SKY_MODE_LIGHT_ONLY

	# 4. Update Procedural Tropical Sky Shader Uniforms
	if _sky_mat != null:
		var eff_sunset_glow := lerpf(0.45, 1.26, clampf(sunset_w * 1.18 + 0.25 * day_w, 0.0, 1.0)) * lerpf(1.0, 0.35, rain)
		var eff_clouds := clampf(lerpf(0.36, 0.46, sunset_w) + rain * 0.46, 0.15, 0.94)
		var eff_storm := clampf(rain * 0.88, 0.0, 0.94)
		var eff_city_glow := lerpf(0.18, 0.85, night_w) * lerpf(1.0, 0.55, rain)
		var eff_stars := clampf(deep_night_w * 1.0 + sunset_w * 0.08, 0.0, 1.0) * (1.0 - rain * 0.96)

		_sky_mat.set_shader_parameter(&"use_explicit_celestial_dirs", true)
		_sky_mat.set_shader_parameter(&"explicit_sun_dir", sun_dir)
		_sky_mat.set_shader_parameter(&"explicit_moon_dir", moon_dir)
		_sky_mat.set_shader_parameter(&"sunset_glow", eff_sunset_glow)
		_sky_mat.set_shader_parameter(&"cloud_coverage", eff_clouds)
		_sky_mat.set_shader_parameter(&"storm_darkness", eff_storm)
		_sky_mat.set_shader_parameter(&"city_horizon_glow", eff_city_glow)
		_sky_mat.set_shader_parameter(&"star_visibility", eff_stars)

	# 5. Update WorldEnvironment Dynamic Parameters (never overwriting GraphicsSettings enable flags)
	if _env != null:
		# Moody neo-noir night ambient contrast vs lush luminous golden sunset
		_env.ambient_light_sky_contribution = lerpf(0.86, 0.64, deep_night_w)
		_env.ambient_light_energy = lerpf(1.02, 0.48, deep_night_w) * lerpf(1.0, 0.84, rain)

		var target_exposure := lerpf(0.94, 1.03, sunset_w)
		target_exposure = lerpf(target_exposure, 1.06, deep_night_w)
		target_exposure *= lerpf(1.0, 0.97, rain)
		_env.tonemap_exposure = target_exposure

		# Distant Open-World Aerial Atmospheric Fog (3.6 km mountain silhouettes & coastal horizon)
		var aerial_day := Color(0.62, 0.78, 0.90)
		var aerial_sunset := Color(0.95, 0.52, 0.36)
		var aerial_night := Color(0.045, 0.085, 0.175)
		var aerial_col := aerial_night.lerp(aerial_day, day_w).lerp(aerial_sunset, clampf(sunset_w * 1.12, 0.0, 1.0))
		var aerial_storm := Color(0.055, 0.085, 0.135).lerp(Color(0.32, 0.38, 0.44), day_w * 0.75)
		_env.fog_light_color = aerial_col.lerp(aerial_storm, rain * 0.78)
		_env.fog_light_energy = lerpf(1.0, 0.52, deep_night_w) * lerpf(1.0, 0.85, rain)
		_env.fog_sun_scatter = lerpf(0.26, 0.0, maxf(deep_night_w, rain * 0.85))
		var clear_aerial_density := lerpf(0.00018, 0.00022, sunset_w)
		clear_aerial_density = lerpf(clear_aerial_density, 0.00038, deep_night_w)
		_env.fog_density = lerpf(clear_aerial_density, 0.00125, rain)
		_env.fog_aerial_perspective = lerpf(0.72, 0.48, rain)
		_env.fog_sky_affect = lerpf(0.45, 0.65, rain)

		# Volumetric Coastal Fog (scaled cleanly for 280-340m open-world distance:
		# luminous golden shafts & glowing night lamp halos without washing out 300m mountains!)
		var fog_col_day := Color(0.76, 0.86, 0.93)
		var fog_col_sunset := Color(0.92, 0.46, 0.24)
		var fog_col_night := Color(0.075, 0.13, 0.25)
		var fog_col := fog_col_night.lerp(fog_col_day, day_w).lerp(fog_col_sunset, clampf(sunset_w * 1.12, 0.0, 1.0))
		var fog_col_storm := Color(0.055, 0.085, 0.145).lerp(Color(0.28, 0.33, 0.40), day_w * 0.75)
		_env.volumetric_fog_albedo = fog_col.lerp(fog_col_storm, rain * 0.78)

		var fog_emit_sunset := Color(0.18, 0.06, 0.03)
		var fog_emit_night := Color(0.012, 0.022, 0.048)
		_env.volumetric_fog_emission = fog_emit_night.lerp(fog_emit_sunset, sunset_w * (1.0 - rain * 0.78))
		_env.volumetric_fog_emission_energy = lerpf(0.04, 0.10, rain)

		var clear_fog_density := lerpf(0.00075, 0.00115, sunset_w)
		clear_fog_density = lerpf(clear_fog_density, 0.0028, deep_night_w)
		_env.volumetric_fog_density = lerpf(clear_fog_density, 0.0082, rain)
		_env.volumetric_fog_anisotropy = lerpf(0.66, 0.70, maxf(deep_night_w, rain))
		_env.volumetric_fog_gi_inject = lerpf(1.0, 1.45, clampf(night_w * 0.75 + rain * 0.40, 0.0, 1.0))
		_env.volumetric_fog_sky_affect = lerpf(lerpf(0.04, 0.06, sunset_w), 0.28, rain)

		# Silky Bloom / Glow scaling
		_env.glow_intensity = lerpf(0.26, 0.35, sunset_w)
		_env.glow_intensity = lerpf(_env.glow_intensity, 0.46, deep_night_w) + rain * 0.06
		_env.glow_bloom = lerpf(0.08, 0.14, night_w) + rain * 0.03

	# 6. Update GPU Rain Particles & Color Tinting
	if _rain_particles != null and _splash_particles != null:
		var emit_now := rain > 0.03
		_rain_particles.emitting = emit_now
		_splash_particles.emitting = emit_now

		if _rain_process_mat != null:
			var wind_x := -0.14 - wind * 0.24
			var wind_z := 0.06 + wind * 0.14
			_rain_process_mat.direction = Vector3(wind_x, -1.0, wind_z).normalized()
			_rain_process_mat.gravity = Vector3(wind_x * 16.0, -17.0, wind_z * 16.0)

		var rain_tint_day := Color(0.88, 0.93, 0.99)
		var rain_tint_sunset := Color(1.0, 0.82, 0.66)
		var rain_tint_night := Color(0.76, 0.87, 1.0)
		var rain_tint := rain_tint_night.lerp(rain_tint_day, day_w).lerp(rain_tint_sunset, sunset_w * 0.85)
		if _rain_streak_mat != null:
			_rain_streak_mat.set_shader_parameter(&"rain_color", rain_tint)
			_rain_streak_mat.set_shader_parameter(&"rain_alpha", lerpf(0.28, 0.38, night_w))
			_rain_streak_mat.set_shader_parameter(&"hdr_lift", lerpf(1.20, 1.34, night_w))
		if _splash_mat != null:
			_splash_mat.set_shader_parameter(&"splash_color", rain_tint)
			_splash_mat.set_shader_parameter(&"splash_alpha", lerpf(0.14, 0.22, night_w))
