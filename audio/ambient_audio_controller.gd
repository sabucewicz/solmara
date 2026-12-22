class_name AmbientAudioController
extends Node
## Spatial and weather-reactive ambient soundscape controller for Solmara.
## Manages 3 seamlessly looping original stereo WAV beds:
##  - Ocean waves (louder near beach X > 6, softer near hotel X < -6)
##  - Tropical rain (smoothly fades from -60 dB dry to -7 dB heavy downpour)
##  - Night coastal hum (warms up gently as night_factor rises)

const OCEAN_WAV_PATH := "res://audio/sfx/ocean_waves_loop.wav"
const RAIN_WAV_PATH := "res://audio/sfx/tropical_rain_loop.wav"
const NIGHT_WAV_PATH := "res://audio/sfx/night_city_hum_loop.wav"

const SILENT_DB := -60.0
const RAIN_MAX_DB := -7.0

@export var ocean_stream_path: String = OCEAN_WAV_PATH
@export var rain_stream_path: String = RAIN_WAV_PATH
@export var night_stream_path: String = NIGHT_WAV_PATH
@export var audio_bus: StringName = &"Master"
@export_range(0.5, 12.0, 0.1) var volume_smoothing: float = 3.5

var ocean_player: AudioStreamPlayer = null
var rain_player: AudioStreamPlayer = null
var night_player: AudioStreamPlayer = null

var _target_ocean_db: float = -18.0
var _target_rain_db: float = SILENT_DB
var _target_night_db: float = -30.0

var _is_muted: bool = false
var _audio_active: bool = false
var _initialized: bool = false
var _last_camera_pos: Vector3 = Vector3.ZERO
var _last_rain_intensity: float = 0.0
var _last_night_factor: float = 0.35


func _ready() -> void:
	_audio_active = _detect_audio_driver_active()

	ocean_player = _setup_loop_player("OceanPlayer", ocean_stream_path, _target_ocean_db)
	rain_player = _setup_loop_player("RainPlayer", rain_stream_path, _target_rain_db)
	night_player = _setup_loop_player("NightHumPlayer", night_stream_path, _target_night_db)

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


func update_ambience(camera_pos: Vector3, rain_intensity: float, night_factor: float) -> void:
	_last_camera_pos = camera_pos
	var rain := clampf(rain_intensity, 0.0, 1.0)
	var night := clampf(night_factor, 0.0, 1.0)
	_last_rain_intensity = rain
	_last_night_factor = night

	# 1. Ocean surf: rises smoothly approaching the beach (X > 6.0), softens near hotel (X < -6.0)
	var beach_t := clampf((camera_pos.x + 10.0) / 24.0, 0.0, 1.0)
	var beach_smooth := beach_t * beach_t * (3.0 - 2.0 * beach_t)
	var ocean_db := lerpf(-25.0, -8.5, beach_smooth)

	# Gentle attenuation when camera climbs high above the boulevard
	var altitude_t := clampf((camera_pos.y - 18.0) / 45.0, 0.0, 1.0)
	ocean_db -= altitude_t * 7.5
	# Subtle ducking during heavy downpour to preserve headroom
	ocean_db -= rain * 2.0
	_target_ocean_db = clampf(ocean_db, SILENT_DB, -6.0)

	# 2. Tropical rain: -60 dB dry -> -7 dB heavy tropical downpour (perceptual curve)
	if rain <= 0.001:
		_target_rain_db = SILENT_DB
	else:
		var lin_dry := db_to_linear(SILENT_DB)
		var lin_wet := db_to_linear(RAIN_MAX_DB)
		var rain_lin := lerpf(lin_dry, lin_wet, pow(rain, 0.85))
		_target_rain_db = clampf(linear_to_db(maxf(rain_lin, 0.0001)), SILENT_DB, RAIN_MAX_DB)

	# 3. Night coastal hum: warms gently as night_factor rises, subtly fuller near boulevard/hotel
	var night_smooth := night * night * (3.0 - 2.0 * night)
	var city_t := clampf((8.0 - camera_pos.x) / 18.0, 0.0, 1.0)
	var night_db := lerpf(-36.0, -14.5, night_smooth) + city_t * 2.0 - rain * 2.5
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
		"ocean_db": snappedf(ocean_player.volume_db, 0.1) if ocean_player != null else SILENT_DB,
		"rain_db": snappedf(rain_player.volume_db, 0.1) if rain_player != null else SILENT_DB,
		"night_db": snappedf(night_player.volume_db, 0.1) if night_player != null else SILENT_DB,
		"rain_intensity": snappedf(_last_rain_intensity, 0.01),
		"night_factor": snappedf(_last_night_factor, 0.01),
	}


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
	for player in [ocean_player, rain_player, night_player]:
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
