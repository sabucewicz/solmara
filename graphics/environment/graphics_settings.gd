extends Node
## Manages Solmara graphics presets (Niskie / Wysokie / Ultra), SDFGI/VoxelGI toggles,
## and real-time 1080p performance & VRAM telemetry.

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


func register_scene_targets(world_env: WorldEnvironment, sun_light: DirectionalLight3D = null, voxel_gis: Array[VoxelGI] = []) -> void:
	_world_env = world_env
	_sun_light = sun_light
	_voxel_gi_nodes = voxel_gis
	apply_preset(current_preset)


func set_preset_by_name(name_str: String) -> void:
	var key := name_str.strip_edges().to_lower()
	if PRESET_KEYS.has(key):
		apply_preset(PRESET_KEYS[key])


func get_preset_display_name() -> String:
	return PRESET_NAMES.get(current_preset, "Wysokie")


func set_voxel_gi_enabled(enabled: bool) -> void:
	voxel_gi_enabled = enabled
	for vgi in _voxel_gi_nodes:
		if is_instance_valid(vgi):
			vgi.visible = enabled
	if _world_env != null and _world_env.environment != null:
		# When VoxelGI is active, keep SDFGI off unless Ultra explicitly blends them;
		# in fact Godot blends VoxelGI over SDFGI cleanly, or we compare SDFGI vs VoxelGI directly.
		_world_env.environment.sdfgi_enabled = (not enabled) and (current_preset != Preset.LOW)
	voxel_gi_toggled.emit(enabled)


func apply_preset(preset: Preset) -> void:
	current_preset = preset
	var vp := get_viewport()
	if vp == null:
		return

	var env: Environment = _world_env.environment if (_world_env != null) else null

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
			if env != null:
				env.sdfgi_enabled = false
				env.ssr_enabled = false
				env.ssao_enabled = true
				env.ssil_enabled = false
				env.volumetric_fog_enabled = true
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
			if env != null:
				env.sdfgi_enabled = not voxel_gi_enabled
				env.sdfgi_cascades = 4
				env.sdfgi_use_occlusion = true
				env.ssr_enabled = true
				env.ssr_max_steps = 64
				env.ssao_enabled = true
				env.ssil_enabled = false
				env.volumetric_fog_enabled = true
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
			if env != null:
				env.sdfgi_enabled = not voxel_gi_enabled
				env.sdfgi_cascades = 6
				env.sdfgi_use_occlusion = true
				env.ssr_enabled = true
				env.ssr_max_steps = 128
				env.ssao_enabled = true
				env.ssil_enabled = true
				env.volumetric_fog_enabled = true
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
	return {
		"gpu": gpu_name,
		"resolution": "%dx%d" % [int(vp_size.x), int(vp_size.y)],
		"preset": get_preset_display_name(),
		"gi_mode": "VoxelGI" if voxel_gi_enabled else ("SDFGI" if current_preset != Preset.LOW else "Off"),
		"fps": fps,
		"frame_ms": snappedf(frame_ms, 0.01),
		"vram_total_mb": snappedf(video_mem_mb, 0.1),
		"vram_textures_mb": snappedf(tex_mem_mb, 0.1),
		"vram_buffers_mb": snappedf(buf_mem_mb, 0.1),
		"draw_calls": draw_calls,
		"primitives": primitives,
	}
