extends Node
## Manages Solmara graphics presets (Niskie / Wysokie / Ultra), SDFGI/VoxelGI toggles,
## volumetric fog / SSR / shadow scaling, and real-time 1080p performance & VRAM telemetry.

signal preset_changed(preset_name: String)
signal voxel_gi_toggled(enabled: bool)

enum Preset { LOW, HIGH, ULTRA }

const PRESET_NAMES := {
	Preset.LOW: "Niskie",
	Preset.HIGH: "Wysokie",
	Preset.ULTRA: "Ultra",
}

const PRESET_KEYS := {
	"low": Preset.LOW,
	"niskie": Preset.LOW,
	"high": Preset.HIGH,
	"wysokie": Preset.HIGH,
	"ultra": Preset.ULTRA,
}

var current_preset: Preset = Preset.HIGH
var voxel_gi_enabled: bool = false

var _world_env: WorldEnvironment = null
var _voxel_gi_nodes: Array[VoxelGI] = []
var _sun_light: DirectionalLight3D = null
var _env_controller: Node = null


func register_scene_targets(
	world_env: WorldEnvironment,
	sun_light: DirectionalLight3D = null,
	voxel_gis: Array[VoxelGI] = [],
	env_controller: Node = null
) -> void:
	_world_env = world_env
	_sun_light = sun_light
	_prune_voxel_gis()
	if not voxel_gis.is_empty():
		_voxel_gi_nodes = voxel_gis
	if env_controller != null:
		_env_controller = env_controller
	apply_preset(current_preset)


func register_voxel_gis(voxel_gis: Array[VoxelGI]) -> void:
	_voxel_gi_nodes = voxel_gis
	set_voxel_gi_enabled(voxel_gi_enabled)


func _prune_voxel_gis() -> void:
	var valid: Array[VoxelGI] = []
	for vgi in _voxel_gi_nodes:
		if is_instance_valid(vgi):
			valid.append(vgi)
	_voxel_gi_nodes = valid


func register_environment_controller(controller: Node) -> void:
	_env_controller = controller
	if controller != null:
		var env_node := controller.get("world_env") as WorldEnvironment
		var sun_node := controller.get("sun_light") as DirectionalLight3D
		if env_node != null:
			_world_env = env_node
		if sun_node != null:
			_sun_light = sun_node
	apply_preset(current_preset)


func set_preset_by_name(name_str: String) -> void:
	var key := name_str.strip_edges().to_lower()
	if PRESET_KEYS.has(key):
		apply_preset(PRESET_KEYS[key])


func get_preset_display_name() -> String:
	return PRESET_NAMES.get(current_preset, "Wysokie")


func set_voxel_gi_enabled(enabled: bool) -> void:
	voxel_gi_enabled = enabled
	_prune_voxel_gis()
	var allow_gi := current_preset != Preset.LOW
	for vgi in _voxel_gi_nodes:
		vgi.visible = enabled and allow_gi
	if _world_env != null and is_instance_valid(_world_env) and _world_env.environment != null:
		_world_env.environment.sdfgi_enabled = (not enabled) and allow_gi
	voxel_gi_toggled.emit(enabled)


func toggle_voxel_gi() -> bool:
	set_voxel_gi_enabled(not voxel_gi_enabled)
	return voxel_gi_enabled


func apply_preset(preset: Preset) -> void:
	current_preset = preset
	var vp := get_viewport()
	if vp == null:
		return

	var env: Environment = _world_env.environment if (_world_env != null and is_instance_valid(_world_env)) else null
	var sun_valid := _sun_light != null and is_instance_valid(_sun_light)
	var ctrl_valid := _env_controller != null and is_instance_valid(_env_controller)

	match preset:
		Preset.LOW:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 0.85
			vp.use_taa = false
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.positional_shadow_atlas_size = 2048
			RenderingServer.directional_shadow_atlas_set_size(2048, true)
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
			RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
			RenderingServer.environment_set_volumetric_fog_volume_size(48, 48)
			RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_LOW, true, 0.5, 2, 50.0, 200.0)
			if sun_valid:
				_sun_light.directional_shadow_max_distance = 160.0
			if ctrl_valid and _env_controller.has_method("set_rain_quality_scale"):
				_env_controller.call("set_rain_quality_scale", 0.55)
			if env != null:
				env.sdfgi_enabled = false
				env.ssr_enabled = false
				env.ssao_enabled = true
				env.ssil_enabled = false
				env.fog_enabled = true
				env.volumetric_fog_enabled = true
				env.volumetric_fog_detail_spread = 2.2
				env.volumetric_fog_length = 160.0
				env.volumetric_fog_temporal_reprojection_enabled = true
				env.glow_enabled = true
			for vgi in _voxel_gi_nodes:
				if is_instance_valid(vgi):
					vgi.visible = false

		Preset.HIGH:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 1.0
			vp.use_taa = true
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.positional_shadow_atlas_size = 4096
			RenderingServer.directional_shadow_atlas_set_size(4096, true)
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
			RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
			RenderingServer.environment_set_volumetric_fog_volume_size(64, 64)
			RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_MEDIUM, true, 0.5, 2, 50.0, 250.0)
			RenderingServer.environment_set_sdfgi_ray_count(RenderingServer.ENV_SDFGI_RAY_COUNT_16)
			RenderingServer.environment_set_sdfgi_frames_to_converge(RenderingServer.ENV_SDFGI_CONVERGE_IN_5_FRAMES)
			if sun_valid:
				_sun_light.directional_shadow_max_distance = 240.0
			if ctrl_valid and _env_controller.has_method("set_rain_quality_scale"):
				_env_controller.call("set_rain_quality_scale", 0.85)
			if env != null:
				env.sdfgi_enabled = not voxel_gi_enabled
				env.sdfgi_cascades = 4
				env.sdfgi_use_occlusion = true
				env.ssr_enabled = true
				env.ssr_max_steps = 64
				env.ssao_enabled = true
				env.ssil_enabled = false
				env.fog_enabled = true
				env.volumetric_fog_enabled = true
				env.volumetric_fog_detail_spread = 1.5
				env.volumetric_fog_length = 280.0
				env.volumetric_fog_temporal_reprojection_enabled = true
				env.glow_enabled = true
			for vgi in _voxel_gi_nodes:
				if is_instance_valid(vgi):
					vgi.visible = voxel_gi_enabled

		Preset.ULTRA:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 1.0
			vp.use_taa = true
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.msaa_3d = Viewport.MSAA_2X
			vp.positional_shadow_atlas_size = 8192
			RenderingServer.directional_shadow_atlas_set_size(4096, true)
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
			RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
			RenderingServer.environment_set_volumetric_fog_volume_size(96, 96)
			RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_HIGH, false, 0.5, 2, 50.0, 300.0)
			RenderingServer.environment_set_ssil_quality(RenderingServer.ENV_SSIL_QUALITY_HIGH, true, 0.5, 2, 50.0, 300.0)
			RenderingServer.environment_set_sdfgi_ray_count(RenderingServer.ENV_SDFGI_RAY_COUNT_32)
			RenderingServer.environment_set_sdfgi_frames_to_converge(RenderingServer.ENV_SDFGI_CONVERGE_IN_5_FRAMES)
			if sun_valid:
				_sun_light.directional_shadow_max_distance = 300.0
			if ctrl_valid and _env_controller.has_method("set_rain_quality_scale"):
				_env_controller.call("set_rain_quality_scale", 1.0)
			if env != null:
				env.sdfgi_enabled = not voxel_gi_enabled
				env.sdfgi_cascades = 6
				env.sdfgi_use_occlusion = true
				env.ssr_enabled = true
				env.ssr_max_steps = 128
				env.ssao_enabled = true
				env.ssil_enabled = true
				env.fog_enabled = true
				env.volumetric_fog_enabled = true
				env.volumetric_fog_detail_spread = 1.0
				env.volumetric_fog_length = 340.0
				env.volumetric_fog_temporal_reprojection_enabled = true
				env.glow_enabled = true
			for vgi in _voxel_gi_nodes:
				if is_instance_valid(vgi):
					vgi.visible = voxel_gi_enabled

	preset_changed.emit(get_preset_display_name())


func get_telemetry() -> Dictionary:
	var fps := Engine.get_frames_per_second()
	var frame_ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var video_mem_mb := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / (1024.0 * 1024.0)
	var tex_mem_mb := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / (1024.0 * 1024.0)
	var buf_mem_mb := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / (1024.0 * 1024.0)
	var draw_calls := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var primitives := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	var gpu_name := RenderingServer.get_video_adapter_name()
	var vp_size := get_viewport().get_visible_rect().size if get_viewport() != null else Vector2.ZERO
	var gi_label := "Off"
	if current_preset != Preset.LOW:
		gi_label = "VoxelGI" if voxel_gi_enabled else "SDFGI"
	return {
		"gpu": gpu_name,
		"resolution": "%dx%d" % [int(vp_size.x), int(vp_size.y)],
		"preset": get_preset_display_name(),
		"gi_mode": gi_label,
		"fps": fps,
		"frame_ms": snappedf(frame_ms, 0.01),
		"vram_total_mb": snappedf(video_mem_mb, 0.1),
		"vram_textures_mb": snappedf(tex_mem_mb, 0.1),
		"vram_buffers_mb": snappedf(buf_mem_mb, 0.1),
		"draw_calls": draw_calls,
		"primitives": primitives,
	}
