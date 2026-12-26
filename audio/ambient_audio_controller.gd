class_name AmbientAudioController
extends Node
## Open-world spatial, altitude, and weather-reactive ambient soundscape controller
## for Isla Solmara (3.6 km x 3.6 km).
## Manages 4 seamlessly looping original stereo WAV beds:
##  - Ocean waves (warm around any low coastal beach/harbor/cove, fades into the distance in mountains > 45m)
##  - Tropical rain (smoothly fades from -60 dB dry to -7 dB heavy downpour)
##  - Night coastal hum (warms gently as night_factor rises, softens on high mountain peaks)
##  - Mountain breeze (swells softly above 45m elevation across Sierra de Oro ridges & peaks)

const OCEAN_WAV_PATH := "res://audio/sfx/ocean_waves_loop.wav"
const RAIN_WAV_PATH := "res://audio/sfx/tropical_rain_loop.wav"
const NIGHT_WAV_PATH := "res://audio/sfx/night_city_hum_loop.wav"
const MOUNTAIN_BREEZE_WAV_PATH := "res://audio/sfx/mountain_breeze_loop.wav"

const SILENT_DB := -60.0
const RAIN_MAX_DB := -7.0

@export var ocean_stream_path: String = OCEAN_WAV_PATH
@export var rain_stream_path: String = RAIN_WAV_PATH
@export var night_stream_path: String = NIGHT_WAV_PATH
@export var mountain_breeze_stream_path: String = MOUNTAIN_BREEZE_WAV_PATH
@export var audio_bus: StringName = &"Master"
@export_range(0.5, 12.0, 0.1) var volume_smoothing: float = 3.5

var ocean_player: AudioStreamPlayer = null
var rain_player: AudioStreamPlayer = null
var night_player: AudioStreamPlayer = null
var mountain_breeze_player: AudioStreamPlayer = null

var _target_ocean_db: float = -16.0
var _target_rain_db: float = SILENT_DB
var _target_night_db: float = -30.0
var _target_mountain_db: float = SILENT_DB

var _is_muted: bool = false
var _audio_active: bool = false
var _initialized: bool = false
var _last_camera_pos: Vector3 = Vector3.ZERO
var _last_rain_intensity: float = 0.0
var _last_night_factor: float = 0.35
var _last_altitude: float = 0.0
var _last_coast_distance: float = -1.0


func _ready() -> void:
	_audio_active = _detect_audio_driver_active()

	ocean_player = _setup_loop_player("OceanPlayer", ocean_stream_path, _target_ocean_db)
	rain_player = _setup_loop_player("RainPlayer", rain_stream_path, _target_rain_db)
	night_player = _setup_loop_player("NightHumPlayer", night_stream_path, _target_night_db)
	mountain_breeze_player = _setup_loop_player("MountainBreezePlayer", mountain_breeze_stream_path, _target_mountain_db)

	_initialized = true
	if _audio_active and not _is_muted:
		_start_players_safely()


func _process(delta: float) -> void:
	if not _initialized:
		return

	var effective_mute := _is_muted or not _audio_active or _is_master_bus_muted()
	var step := clampf(delta * volume_smoothing, 0.0, 1.0)

	if ocean_player != null:
		var goal_ocean := SILENT_DB if effective_mute else _target_ocean_db
		ocean_player.volume_db = lerpf(ocean_player.volume_db, goal_ocean, step)

	if rain_player != null:
		var goal_rain := SILENT_DB if effective_mute else _target_rain_db
		rain_player.volume_db = lerpf(rain_player.volume_db, goal_rain, step)

	if night_player != null:
		var goal_night := SILENT_DB if effective_mute else _target_night_db
		night_player.volume_db = lerpf(night_player.volume_db, goal_night, step)

	if mountain_breeze_player != null:
		var goal_mtn := SILENT_DB if effective_mute else _target_mountain_db
		mountain_breeze_player.volume_db = lerpf(mountain_breeze_player.volume_db, goal_mtn, step)


func update_ambience(
	camera_pos: Vector3,
	rain_intensity: float,
	night_factor: float,
	altitude_above_sea: float = -999.0,
	coast_distance: float = -1.0
) -> void:
	_last_camera_pos = camera_pos
	var rain := clampf(rain_intensity, 0.0, 1.0)
	var night := clampf(night_factor, 0.0, 1.0)
	var alt := altitude_above_sea if altitude_above_sea > -900.0 else camera_pos.y
	_last_rain_intensity = rain
	_last_night_factor = night
	_last_altitude = alt
	_last_coast_distance = coast_distance

	# ------------------------------------------------------------------
	# 1. Ocean surf: island-wide coastal elevation + optional coast_distance
	# ------------------------------------------------------------------
	var ocean_db: float
	if coast_distance >= 0.0:
		# Explicit shoreline proximity across the 3.6 km island
		var horiz_t := clampf(1.0 - (coast_distance / 420.0), 0.0, 1.0)
		var horiz_curve := pow(horiz_t, 1.35)
		var base_surf := lerpf(-34.0, -8.8, horiz_curve)

		# Smooth elevation rolloff: warm below 14m, fading naturally above 45m in the mountains
		var mid_climb := _smoothstep_range(14.0, 45.0, alt)
		var mtn_fade := _smoothstep_range(45.0, 220.0, alt)
		ocean_db = base_surf - mid_climb * 10.0 - mtn_fade * 24.0
	else:
		# Elevation-driven coastal response everywhere around Isla Solmara:
		# Low coastal areas (alt < 14m: beaches, harbors, lagoons, coves) play warm surf;
		# climbing into Sierra de Oro (> 45m) fades surf naturally into the distance.
		var low_coast_db: float
		if alt <= 14.0:
			var shore_t := clampf((14.0 - maxf(alt, 0.0)) / 14.0, 0.0, 1.0)
			low_coast_db = lerpf(-14.5, -9.2, shore_t * shore_t * (3.0 - 2.0 * shore_t))
		elif alt <= 45.0:
			var climb_t := _smoothstep_range(14.0, 45.0, alt)
			low_coast_db = lerpf(-14.5, -28.5, climb_t)
		else:
			var mtn_t := _smoothstep_range(45.0, 260.0, alt)
			low_coast_db = lerpf(-28.5, -54.0, mtn_t)

		# Preserve subtle boulevard-to-beach shoreline gradient along Avenida del Sol (|X| < 35, |Z| < 95)
		var avenida_blend := (1.0 - _smoothstep_range(22.0, 42.0, absf(camera_pos.x))) * (
			1.0 - _smoothstep_range(75.0, 115.0, absf(camera_pos.z))
		) * (1.0 - _smoothstep_range(12.0, 22.0, alt))
		if avenida_blend > 0.001:
			var beach_t := clampf((camera_pos.x + 10.0) / 24.0, 0.0, 1.0)
			var beach_smooth := beach_t * beach_t * (3.0 - 2.0 * beach_t)
			var avenida_db := lerpf(-22.5, -8.5, beach_smooth)
			ocean_db = lerpf(low_coast_db, avenida_db, avenida_blend)
		else:
			ocean_db = low_coast_db

	# Subtle ducking during heavy downpour to preserve headroom
	ocean_db -= rain * 2.0
	_target_ocean_db = clampf(ocean_db, SILENT_DB, -6.0)

	# ------------------------------------------------------------------
	# 2. Mountain breeze & high-altitude air (swells softly above 45m)
	# ------------------------------------------------------------------
	if alt <= 22.0:
		_target_mountain_db = SILENT_DB
	elif alt <= 45.0:
		var pre_mtn := _smoothstep_range(22.0, 45.0, alt)
		_target_mountain_db = lerpf(SILENT_DB, -29.0, pre_mtn)
	else:
		var high_mtn := _smoothstep_range(45.0, 240.0, alt)
		_target_mountain_db = lerpf(-29.0, -14.0, high_mtn) + rain * 2.0
	_target_mountain_db = clampf(_target_mountain_db, SILENT_DB, -10.0)

	# ------------------------------------------------------------------
	# 3. Tropical rain: -60 dB dry -> -7 dB heavy tropical downpour
	# ------------------------------------------------------------------
	if rain <= 0.001:
		_target_rain_db = SILENT_DB
	else:
		var lin_dry := db_to_linear(SILENT_DB)
		var lin_wet := db_to_linear(RAIN_MAX_DB)
		var rain_lin := lerpf(lin_dry, lin_wet, pow(rain, 0.85))
		_target_rain_db = clampf(linear_to_db(maxf(rain_lin, 0.0001)), SILENT_DB, RAIN_MAX_DB)

	# ------------------------------------------------------------------
	# 4. Night coastal hum: warms gently with night_factor, softens on high peaks
	# ------------------------------------------------------------------
	var night_smooth := night * night * (3.0 - 2.0 * night)
	var peak_soften := _smoothstep_range(70.0, 220.0, alt) * 10.5
	var night_db := lerpf(-36.0, -14.0, night_smooth) - peak_soften - rain * 2.5
	_target_night_db = clampf(night_db, SILENT_DB, -10.0)

	if _audio_active and not _is_muted and _initialized:
		_start_players_safely()


func set_muted(muted: bool) -> void:
	_is_muted = muted


func is_muted() -> bool:
	return _is_muted


func is_audio_active() -> bool:
	return _audio_active


func get_mix_state() -> Dictionary:
	return {
		"audio_active": _audio_active,
		"muted": _is_muted,
		"ocean_target_db": snappedf(_target_ocean_db, 0.1),
		"rain_target_db": snappedf(_target_rain_db, 0.1),
		"night_target_db": snappedf(_target_night_db, 0.1),
		"mountain_breeze_target_db": snappedf(_target_mountain_db, 0.1),
		"ocean_db": snappedf(ocean_player.volume_db, 0.1) if ocean_player != null else SILENT_DB,
		"rain_db": snappedf(rain_player.volume_db, 0.1) if rain_player != null else SILENT_DB,
		"night_db": snappedf(night_player.volume_db, 0.1) if night_player != null else SILENT_DB,
		"mountain_breeze_db": snappedf(mountain_breeze_player.volume_db, 0.1) if mountain_breeze_player != null else SILENT_DB,
		"rain_intensity": snappedf(_last_rain_intensity, 0.01),
		"night_factor": snappedf(_last_night_factor, 0.01),
		"altitude_m": snappedf(_last_altitude, 0.1),
		"coast_distance": snappedf(_last_coast_distance, 0.1),
	}


func _smoothstep_range(edge0: float, edge1: float, x: float) -> float:
	if edge1 <= edge0:
		return 1.0 if x >= edge1 else 0.0
	var t := clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


func _setup_loop_player(node_name: String, stream_path: String, initial_db: float) -> AudioStreamPlayer:
	var player := get_node_or_null(node_name) as AudioStreamPlayer
	if player == null:
		player = AudioStreamPlayer.new()
		player.name = node_name
		add_child(player)

	player.bus = _resolve_bus_name(audio_bus)
	player.volume_db = SILENT_DB if (not _audio_active or _is_muted) else initial_db
	player.autoplay = false

	var wav := _load_looping_wav(stream_path)
	if wav != null:
		player.stream = wav
	return player


func _load_looping_wav(res_path: String) -> AudioStreamWAV:
	if res_path.is_empty():
		return null

	var stream: AudioStream = null
	if ResourceLoader.exists(res_path):
		var loaded := ResourceLoader.load(res_path)
		if loaded is AudioStreamWAV:
			stream = (loaded as AudioStreamWAV).duplicate()

	if stream == null and FileAccess.file_exists(res_path):
		# Godot 4.4+ direct WAV loader fallback (works even before .import cache is built)
		stream = AudioStreamWAV.load_from_file(res_path)

	if stream == null or not (stream is AudioStreamWAV):
		push_warning("AmbientAudioController: could not load WAV stream at '%s'." % res_path)
		return null

	var wav := stream as AudioStreamWAV
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0

	var frame_count := _compute_wav_frame_count(wav)
	if frame_count > 0:
		wav.loop_end = frame_count
	return wav


func _compute_wav_frame_count(wav: AudioStreamWAV) -> int:
	if wav == null:
		return 0
	if wav.format == AudioStreamWAV.FORMAT_16_BITS or wav.format == AudioStreamWAV.FORMAT_8_BITS:
		var bytes_per_sample := 2 if wav.format == AudioStreamWAV.FORMAT_16_BITS else 1
		var channels := 2 if wav.stereo else 1
		var frame_bytes := bytes_per_sample * channels
		if frame_bytes > 0 and wav.data.size() > 0:
			return wav.data.size() / frame_bytes
	# Fallback for compressed WAV formats (IMA ADPCM / QOA)
	var length_s := wav.get_length()
	if length_s > 0.0 and wav.mix_rate > 0:
		return int(round(length_s * float(wav.mix_rate)))
	return 0


func _start_players_safely() -> void:
	if not _audio_active:
		return
	for player in [ocean_player, rain_player, night_player, mountain_breeze_player]:
		if player != null and player.stream != null and not player.playing:
			player.play()


func _detect_audio_driver_active() -> bool:
	var display_name := DisplayServer.get_name().to_lower()
	if display_name == "headless":
		return false
	var driver_name := AudioServer.get_driver_name().to_lower()
	if driver_name.is_empty() or driver_name == "dummy":
		return false
	if AudioServer.get_bus_count() <= 0:
		return false
	return true


func _is_master_bus_muted() -> bool:
	if AudioServer.get_bus_count() <= 0:
		return true
	var idx := AudioServer.get_bus_index(audio_bus)
	if idx < 0:
		idx = 0
	return AudioServer.is_bus_mute(idx)


func _resolve_bus_name(requested: StringName) -> StringName:
	if AudioServer.get_bus_count() <= 0:
		return &"Master"
	if AudioServer.get_bus_index(requested) >= 0:
		return requested
	return &"Master"
