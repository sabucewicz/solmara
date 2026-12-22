class_name LookdevHUD
extends CanvasLayer
## Sleek neo-noir tropical lookdev HUD for Solmara (Godot 4.8 Forward+).
## Displays real-time performance/VRAM/environment telemetry, interactive graphics
## & lighting toggles, and a minimal bottom-left controls hint pill.

signal preset_requested(preset_name: String)
signal sunset_requested()
signal night_requested()
signal rain_toggled()
signal cycle_toggled()
signal voxel_gi_toggled()
signal next_camera_requested()

# Neo-Noir Tropical Palette
const COL_GLASS_BG := Color(0.032, 0.048, 0.086, 0.80)
const COL_GLASS_BG_SUBTLE := Color(0.028, 0.042, 0.076, 0.76)
const COL_SHADOW := Color(0.008, 0.012, 0.026, 0.50)

const COL_CORAL := Color(1.0, 0.48, 0.40, 1.0)
const COL_CORAL_SOFT := Color(1.0, 0.48, 0.40, 0.48)
const COL_CORAL_FILL := Color(0.98, 0.42, 0.36, 0.25)

const COL_CYAN := Color(0.26, 0.88, 0.95, 1.0)
const COL_CYAN_SOFT := Color(0.26, 0.88, 0.95, 0.42)
const COL_CYAN_FILL := Color(0.18, 0.78, 0.90, 0.23)

const COL_AMBER := Color(0.98, 0.76, 0.28, 1.0)
const COL_AMBER_FILL := Color(0.96, 0.72, 0.24, 0.22)

const COL_EMERALD := Color(0.24, 0.91, 0.62, 1.0)
const COL_INDIGO := Color(0.46, 0.58, 1.0, 1.0)
const COL_INDIGO_FILL := Color(0.36, 0.46, 0.96, 0.26)

const COL_TEXT_PRIMARY := Color(0.95, 0.965, 0.99, 1.0)
const COL_TEXT_SECONDARY := Color(0.69, 0.76, 0.85, 1.0)
const COL_TEXT_MUTED := Color(0.50, 0.58, 0.69, 1.0)

const COL_BTN_BG := Color(0.075, 0.105, 0.175, 0.76)
const COL_BTN_BG_HOVER := Color(0.125, 0.185, 0.290, 0.90)
const COL_BTN_BG_PRESSED := Color(0.98, 0.44, 0.38, 0.34)
const COL_BTN_BORDER := Color(0.44, 0.58, 0.74, 0.24)

const CONTROLS_HINT_TEXT := "PPM/Klik: Kamera • WASD+EQ+Shift: Lot • 1/2/3: Grafika • F1/F2/F3/F4: Czas/Deszcz • F5: GI • Tab: Widok • H: Ukryj HUD • F12: Zrzut"

# Scene Node References
@onready var hud_root: Control = get_node_or_null("HUDRoot") as Control

# Top-Left Telemetry Card
@onready var top_left_card: PanelContainer = get_node_or_null("HUDRoot/TopLeftCard") as PanelContainer
@onready var accent_dot: Panel = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/HeaderRow/AccentDot") as Panel
@onready var title_label: Label = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/HeaderRow/TitleLabel") as Label
@onready var subtitle_label: Label = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/HeaderRow/SubtitleLabel") as Label
@onready var camera_badge: PanelContainer = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/HeaderRow/CameraBadge") as PanelContainer
@onready var camera_label_node: Label = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/HeaderRow/CameraBadge/CamMargin/CameraLabel") as Label

@onready var top_divider: ColorRect = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/TopDivider") as ColorRect
@onready var bottom_divider: ColorRect = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/BottomDivider") as ColorRect

@onready var fps_label: Label = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/PerfRow/FpsLabel") as Label
@onready var frame_ms_label: Label = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/PerfRow/FrameMsLabel") as Label
@onready var gi_badge: PanelContainer = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/PerfRow/GiBadge") as PanelContainer
@onready var gi_label: Label = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/PerfRow/GiBadge/GiMargin/GiLabel") as Label

@onready var hw_gpu_label: Label = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/HwGpuLabel") as Label
@onready var vram_label: Label = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/VramLabel") as Label
@onready var render_stats_label: Label = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/RenderStatsLabel") as Label

@onready var time_label: Label = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/EnvRow/TimeLabel") as Label
@onready var weather_badge: PanelContainer = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/EnvRow/WeatherBadge") as PanelContainer
@onready var weather_label: Label = get_node_or_null("HUDRoot/TopLeftCard/CardMargin/CardVBox/EnvRow/WeatherBadge/WeatherMargin/WeatherLabel") as Label

# Top-Right Graphics & Scene Controls
@onready var preset_bar_panel: PanelContainer = get_node_or_null("HUDRoot/TopRightDock/PresetBarPanel") as PanelContainer
@onready var preset_tag_label: Label = get_node_or_null("HUDRoot/TopRightDock/PresetBarPanel/PresetMargin/PresetHBox/PresetTagLabel") as Label
@onready var btn_preset_low: Button = get_node_or_null("HUDRoot/TopRightDock/PresetBarPanel/PresetMargin/PresetHBox/BtnPresetLow") as Button
@onready var btn_preset_high: Button = get_node_or_null("HUDRoot/TopRightDock/PresetBarPanel/PresetMargin/PresetHBox/BtnPresetHigh") as Button
@onready var btn_preset_ultra: Button = get_node_or_null("HUDRoot/TopRightDock/PresetBarPanel/PresetMargin/PresetHBox/BtnPresetUltra") as Button

@onready var scene_bar_panel: PanelContainer = get_node_or_null("HUDRoot/TopRightDock/SceneBarPanel") as PanelContainer
@onready var btn_sunset: Button = get_node_or_null("HUDRoot/TopRightDock/SceneBarPanel/SceneMargin/SceneHBox/BtnSunset") as Button
@onready var btn_night: Button = get_node_or_null("HUDRoot/TopRightDock/SceneBarPanel/SceneMargin/SceneHBox/BtnNight") as Button
@onready var btn_rain: Button = get_node_or_null("HUDRoot/TopRightDock/SceneBarPanel/SceneMargin/SceneHBox/BtnRain") as Button
@onready var btn_cycle: Button = get_node_or_null("HUDRoot/TopRightDock/SceneBarPanel/SceneMargin/SceneHBox/BtnCycle") as Button
@onready var btn_voxel_gi: Button = get_node_or_null("HUDRoot/TopRightDock/SceneBarPanel/SceneMargin/SceneHBox/BtnVoxelGI") as Button
@onready var btn_camera: Button = get_node_or_null("HUDRoot/TopRightDock/SceneBarPanel/SceneMargin/SceneHBox/BtnCamera") as Button

# Bottom-Left Minimal Controls Hint Pill
@onready var bottom_hint_panel: PanelContainer = get_node_or_null("HUDRoot/BottomHintPanel") as PanelContainer
@onready var hint_label: Label = get_node_or_null("HUDRoot/BottomHintPanel/HintMargin/HintLabel") as Label

# Cached Reusable StyleBoxes (avoid per-frame allocations)
var _sb_btn_normal: StyleBoxFlat
var _sb_btn_hover: StyleBoxFlat
var _sb_btn_pressed: StyleBoxFlat

var _sb_active_coral: StyleBoxFlat
var _sb_active_coral_hover: StyleBoxFlat
var _sb_active_cyan: StyleBoxFlat
var _sb_active_cyan_hover: StyleBoxFlat
var _sb_active_amber: StyleBoxFlat
var _sb_active_amber_hover: StyleBoxFlat
var _sb_active_indigo: StyleBoxFlat
var _sb_active_indigo_hover: StyleBoxFlat

var _sb_badge_cyan: StyleBoxFlat
var _sb_badge_coral: StyleBoxFlat
var _sb_badge_muted: StyleBoxFlat
var _sb_badge_warm: StyleBoxFlat

# Smoothed Frame-Time Tracking (trimmed ring buffer rejects single-frame screenshot/compile stalls)
const FPS_WINDOW_SIZE := 12
var _delta_ring: PackedFloat32Array = PackedFloat32Array()
var _delta_cursor: int = 0
var _smoothed_ms: float = 0.0

# Cached UI Highlight States (only re-theme buttons when state changes)
var _active_preset_key: String = ""
var _state_sunset_active: bool = false
var _state_night_active: bool = false
var _state_rain_active: bool = false
var _state_cycle_active: bool = false
var _state_gi_mode: String = ""
var _state_weather_raining: int = -1


func _ready() -> void:
	_build_styleboxes()
	_apply_neo_noir_styling()
	_configure_mouse_filters()
	_connect_buttons()
	_connect_graphics_settings_autoload()

	if hint_label != null:
		hint_label.text = CONTROLS_HINT_TEXT
	if camera_badge != null:
		camera_badge.visible = false

	# Initialize preset pill highlight from autoload if present
	var gs := _get_graphics_settings()
	if gs != null and gs.has_method("get_preset_display_name"):
		set_active_preset(str(gs.call("get_preset_display_name")))
	else:
		set_active_preset("high")

	_apply_gi_badge("SDFGI")
	_apply_weather_badge("Bezchmurnie", false)


func _process(delta: float) -> void:
	if delta <= 0.0001 or delta > 0.25:
		return
	var sample_ms := delta * 1000.0
	if _delta_ring.size() < FPS_WINDOW_SIZE:
		_delta_ring.append(sample_ms)
	else:
		_delta_ring[_delta_cursor] = sample_ms
		_delta_cursor = (_delta_cursor + 1) % FPS_WINDOW_SIZE
	_smoothed_ms = _compute_trimmed_mean_ms()


func _compute_trimmed_mean_ms() -> float:
	var n := _delta_ring.size()
	if n == 0:
		return 0.0
	var sorted: Array[float] = []
	sorted.resize(n)
	for i in range(n):
		sorted[i] = _delta_ring[i]
	sorted.sort()
	# Drop top 2 spikes & bottom 1 outlier once window is warm (prevents F12/capture_harness stalls from distorting FPS)
	var lo := 1 if n >= 5 else 0
	var hi := (n - 2) if n >= 6 else (n - 1 if n >= 4 else n)
	if hi <= lo:
		lo = 0
		hi = n
	var total := 0.0
	for i in range(lo, hi):
		total += sorted[i]
	return total / float(hi - lo)


func set_hud_visible(visible_flag: bool) -> void:
	visible = visible_flag


func is_hud_visible() -> bool:
	return visible


func set_active_preset(preset_name: String) -> void:
	var key := _normalize_preset_key(preset_name)
	if key == _active_preset_key:
		return
	_active_preset_key = key
	_apply_button_state(btn_preset_low, key == "low", "coral")
	_apply_button_state(btn_preset_high, key == "high", "coral")
	_apply_button_state(btn_preset_ultra, key == "ultra", "cyan")


func update_telemetry(telemetry: Dictionary, env_state: Dictionary = {}, camera_label: String = "") -> void:
	var t := telemetry if telemetry != null else {}
	var e := env_state if env_state != null else {}

	# --- 1. Live Smoothed FPS & Frame Time ---
	var raw_fps := float(t.get("fps", 0.0))
	var raw_ms := float(t.get("frame_ms", 0.0))
	var display_fps: float
	var display_ms: float

	if _delta_ring.size() >= 4 and _smoothed_ms > 0.01:
		display_ms = _smoothed_ms
		display_fps = 1000.0 / _smoothed_ms
		# Gently reconcile with Engine FPS once Engine has stabilized (> 5 FPS)
		if raw_fps > 5.0 and absf(raw_fps - display_fps) < display_fps * 0.25:
			display_fps = lerpf(display_fps, raw_fps, 0.25)
	else:
		display_fps = raw_fps
		display_ms = raw_ms if raw_ms > 0.0 else ((1000.0 / raw_fps) if raw_fps > 0.0 else 0.0)

	if fps_label != null:
		fps_label.text = "%d FPS" % int(round(display_fps))
		fps_label.add_theme_color_override("font_color", _fps_color(display_fps))
	if frame_ms_label != null:
		frame_ms_label.text = "%.1f ms" % display_ms

	# --- 2. Hardware & Resolution ---
	var gpu_name := str(t.get("gpu", "GPU")).strip_edges()
	if gpu_name.is_empty():
		gpu_name = RenderingServer.get_video_adapter_name()
	var res_str := str(t.get("resolution", "")).strip_edges()
	if res_str.is_empty():
		var vp := get_viewport()
		var sz := vp.get_visible_rect().size if vp != null else Vector2(1920, 1080)
		res_str = "%dx%d" % [int(sz.x), int(sz.y)]
	if hw_gpu_label != null:
		hw_gpu_label.text = "%s  •  %s" % [gpu_name, res_str]

	# --- 3. VRAM & Draw Calls / Triangles ---
	var vram_total := float(t.get("vram_total_mb", 0.0))
	var vram_tex := float(t.get("vram_textures_mb", 0.0))
	if vram_label != null:
		vram_label.text = "VRAM: %.1f MB  •  Tekstury: %.1f MB" % [vram_total, vram_tex]

	var draw_calls := int(t.get("draw_calls", 0))
	var triangles := int(t.get("triangles", t.get("primitives", 0)))
	if render_stats_label != null:
		render_stats_label.text = "Draw Calls: %d  •  Trójkąty: %s" % [draw_calls, _format_compact_count(triangles)]

	# --- 4. Active Graphics Preset & GI Mode ---
	var preset_str := str(t.get("preset", ""))
	if not preset_str.is_empty():
		set_active_preset(preset_str)

	var gi_mode := str(t.get("gi_mode", e.get("gi_mode", ""))).strip_edges()
	if gi_mode.is_empty():
		gi_mode = "SDFGI"
	_apply_gi_badge(gi_mode)

	# --- 5. Camera View Badge ---
	var cam_text := camera_label.strip_edges()
	if camera_badge != null and camera_label_node != null:
		if cam_text.is_empty():
			camera_badge.visible = false
		else:
			camera_badge.visible = true
			camera_label_node.text = cam_text

	# --- 6. Environment State (Time, Weather, Day/Night Cycle) ---
	var time_display := _resolve_time_display(e)
	if time_label != null:
		time_label.text = time_display

	var rain_intensity := _resolve_rain_intensity(e)
	var is_raining := rain_intensity > 0.08 or bool(e.get("is_raining", e.get("raining", false)))
	var weather_text := _resolve_weather_label(e, rain_intensity, is_raining)
	_apply_weather_badge(weather_text, is_raining)

	# Update interactive scene toggle button highlights
	var hour := _resolve_hour_value(e)
	var night_factor := _resolve_night_factor(e, hour)
	var is_night := night_factor >= 0.65
	var is_sunset := (not is_night) and (hour >= 17.0 and hour <= 20.25)
	var is_cycle := bool(e.get("cycle_enabled", e.get("cycle_active", e.get("auto_cycle", e.get("time_cycle", false)))))

	if is_sunset != _state_sunset_active:
		_state_sunset_active = is_sunset
		_apply_button_state(btn_sunset, is_sunset, "coral")
	if is_night != _state_night_active:
		_state_night_active = is_night
		_apply_button_state(btn_night, is_night, "indigo")
	if is_raining != _state_rain_active:
		_state_rain_active = is_raining
		_apply_button_state(btn_rain, is_raining, "cyan")
	if is_cycle != _state_cycle_active:
		_state_cycle_active = is_cycle
		_apply_button_state(btn_cycle, is_cycle, "amber")


# ------------------------------------------------------------------------------
# Button Handlers & Signals
# ------------------------------------------------------------------------------

func _connect_buttons() -> void:
	if btn_preset_low != null:
		btn_preset_low.pressed.connect(_on_preset_pressed.bind("low"))
	if btn_preset_high != null:
		btn_preset_high.pressed.connect(_on_preset_pressed.bind("high"))
	if btn_preset_ultra != null:
		btn_preset_ultra.pressed.connect(_on_preset_pressed.bind("ultra"))

	if btn_sunset != null:
		btn_sunset.pressed.connect(func() -> void: sunset_requested.emit())
	if btn_night != null:
		btn_night.pressed.connect(func() -> void: night_requested.emit())
	if btn_rain != null:
		btn_rain.pressed.connect(func() -> void: rain_toggled.emit())
	if btn_cycle != null:
		btn_cycle.pressed.connect(func() -> void: cycle_toggled.emit())
	if btn_voxel_gi != null:
		btn_voxel_gi.pressed.connect(_on_voxel_gi_pressed)
	if btn_camera != null:
		btn_camera.pressed.connect(func() -> void: next_camera_requested.emit())


func _on_preset_pressed(preset_key: String) -> void:
	set_active_preset(preset_key)
	# If main.gd hasn't connected preset_requested, directly apply via GraphicsSettings autoload
	if preset_requested.get_connections().is_empty():
		var gs := _get_graphics_settings()
		if gs != null and gs.has_method("set_preset_by_name"):
			gs.call("set_preset_by_name", preset_key)
	preset_requested.emit(preset_key)


func _on_voxel_gi_pressed() -> void:
	if voxel_gi_toggled.get_connections().is_empty():
		var gs := _get_graphics_settings()
		if gs != null and gs.has_method("set_voxel_gi_enabled"):
			var current := bool(gs.get("voxel_gi_enabled"))
			gs.call("set_voxel_gi_enabled", not current)
	voxel_gi_toggled.emit()


func _connect_graphics_settings_autoload() -> void:
	var gs := _get_graphics_settings()
	if gs == null:
		return
	if gs.has_signal("preset_changed"):
		gs.connect("preset_changed", _on_autoload_preset_changed)
	if gs.has_signal("voxel_gi_toggled"):
		gs.connect("voxel_gi_toggled", _on_autoload_voxel_gi_toggled)


func _on_autoload_preset_changed(preset_display_name: String) -> void:
	set_active_preset(preset_display_name)
	var gs := _get_graphics_settings()
	if gs != null:
		var vgi := bool(gs.get("voxel_gi_enabled"))
		var key := _normalize_preset_key(preset_display_name)
		var gi_str := "VoxelGI" if vgi else ("Off" if key == "low" else "SDFGI")
		_apply_gi_badge(gi_str)


func _on_autoload_voxel_gi_toggled(enabled: bool) -> void:
	var gi_str := "VoxelGI" if enabled else ("Off" if _active_preset_key == "low" else "SDFGI")
	_apply_gi_badge(gi_str)


func _get_graphics_settings() -> Node:
	return get_node_or_null("/root/GraphicsSettings")


# ------------------------------------------------------------------------------
# Neo-Noir Glass Styling
# ------------------------------------------------------------------------------

func _build_styleboxes() -> void:
	_sb_btn_normal = _make_pill_style(COL_BTN_BG, COL_BTN_BORDER, 1, 7)
	_sb_btn_hover = _make_pill_style(COL_BTN_BG_HOVER, Color(0.28, 0.88, 0.95, 0.68), 1, 7)
	_sb_btn_pressed = _make_pill_style(COL_BTN_BG_PRESSED, COL_CORAL, 1, 7)

	_sb_active_coral = _make_pill_style(COL_CORAL_FILL, Color(1.0, 0.52, 0.44, 0.92), 1, 7)
	_sb_active_coral_hover = _make_pill_style(Color(0.98, 0.45, 0.38, 0.36), COL_CORAL, 1, 7)

	_sb_active_cyan = _make_pill_style(COL_CYAN_FILL, Color(0.30, 0.90, 0.96, 0.92), 1, 7)
	_sb_active_cyan_hover = _make_pill_style(Color(0.22, 0.82, 0.94, 0.35), COL_CYAN, 1, 7)

	_sb_active_amber = _make_pill_style(COL_AMBER_FILL, Color(0.99, 0.78, 0.32, 0.92), 1, 7)
	_sb_active_amber_hover = _make_pill_style(Color(0.98, 0.74, 0.26, 0.34), COL_AMBER, 1, 7)

	_sb_active_indigo = _make_pill_style(COL_INDIGO_FILL, Color(0.54, 0.66, 1.0, 0.92), 1, 7)
	_sb_active_indigo_hover = _make_pill_style(Color(0.42, 0.54, 0.98, 0.38), COL_INDIGO, 1, 7)

	_sb_badge_cyan = _make_pill_style(Color(0.14, 0.52, 0.62, 0.28), Color(0.28, 0.86, 0.94, 0.58), 1, 6, 8.0, 2.0)
	_sb_badge_coral = _make_pill_style(Color(0.72, 0.28, 0.26, 0.28), Color(1.0, 0.50, 0.42, 0.65), 1, 6, 8.0, 2.0)
	_sb_badge_muted = _make_pill_style(Color(0.12, 0.16, 0.24, 0.65), Color(0.48, 0.56, 0.68, 0.32), 1, 6, 8.0, 2.0)
	_sb_badge_warm = _make_pill_style(Color(0.68, 0.44, 0.18, 0.24), Color(0.98, 0.72, 0.36, 0.52), 1, 6, 8.0, 2.0)


func _apply_neo_noir_styling() -> void:
	# Main glass panels
	if top_left_card != null:
		top_left_card.add_theme_stylebox_override(
			"panel",
			_make_glass_card_style(COL_GLASS_BG, COL_CORAL_SOFT, 10, 2)
		)
	if preset_bar_panel != null:
		preset_bar_panel.add_theme_stylebox_override(
			"panel",
			_make_glass_card_style(COL_GLASS_BG, COL_CYAN_SOFT, 9, 2)
		)
	if scene_bar_panel != null:
		scene_bar_panel.add_theme_stylebox_override(
			"panel",
			_make_glass_card_style(COL_GLASS_BG_SUBTLE, Color(0.32, 0.78, 0.88, 0.30), 9, 1)
		)
	if bottom_hint_panel != null:
		bottom_hint_panel.add_theme_stylebox_override(
			"panel",
			_make_glass_card_style(COL_GLASS_BG_SUBTLE, Color(0.56, 0.72, 0.86, 0.26), 8, 1)
		)

	# Glowing coral accent dot next to SOLMARA title
	if accent_dot != null:
		var dot_sb := StyleBoxFlat.new()
		dot_sb.bg_color = COL_CORAL
		dot_sb.set_corner_radius_all(5)
		dot_sb.shadow_color = Color(1.0, 0.45, 0.38, 0.65)
		dot_sb.shadow_size = 5
		accent_dot.add_theme_stylebox_override("panel", dot_sb)

	# Dividers
	if top_divider != null:
		top_divider.color = Color(1.0, 0.52, 0.44, 0.34)
	if bottom_divider != null:
		bottom_divider.color = Color(0.30, 0.84, 0.92, 0.24)

	# Typography colors & sizes
	_style_label(title_label, 15, COL_TEXT_PRIMARY)
	_style_label(subtitle_label, 13, COL_CYAN)
	_style_label(camera_label_node, 11, COL_CYAN)
	_style_label(fps_label, 22, COL_EMERALD)
	_style_label(frame_ms_label, 13, COL_TEXT_SECONDARY)
	_style_label(gi_label, 11, COL_CYAN)
	_style_label(hw_gpu_label, 12, COL_TEXT_SECONDARY)
	_style_label(vram_label, 12, COL_TEXT_SECONDARY)
	_style_label(render_stats_label, 12, COL_TEXT_SECONDARY)
	_style_label(time_label, 13, COL_TEXT_PRIMARY)
	_style_label(weather_label, 11, COL_TEXT_PRIMARY)
	_style_label(preset_tag_label, 11, COL_TEXT_MUTED)
	_style_label(hint_label, 12, Color(0.76, 0.83, 0.91, 0.92))

	if camera_badge != null:
		camera_badge.add_theme_stylebox_override("panel", _sb_badge_cyan)

	# Base styling for all interactive pill buttons
	for btn in _all_buttons():
		if btn == null:
			continue
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.add_theme_font_size_override("font_size", 12)
		_apply_button_state(btn, false, "coral")


func _configure_mouse_filters() -> void:
	if hud_root != null:
		hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE

	for container_path in [
		"HUDRoot/TopLeftCard/CardMargin",
		"HUDRoot/TopLeftCard/CardMargin/CardVBox",
		"HUDRoot/TopLeftCard/CardMargin/CardVBox/HeaderRow",
		"HUDRoot/TopLeftCard/CardMargin/CardVBox/PerfRow",
		"HUDRoot/TopLeftCard/CardMargin/CardVBox/EnvRow",
		"HUDRoot/TopRightDock",
		"HUDRoot/TopRightDock/PresetBarPanel/PresetMargin",
		"HUDRoot/TopRightDock/PresetBarPanel/PresetMargin/PresetHBox",
		"HUDRoot/TopRightDock/SceneBarPanel/SceneMargin",
		"HUDRoot/TopRightDock/SceneBarPanel/SceneMargin/SceneHBox",
		"HUDRoot/BottomHintPanel/HintMargin",
	]:
		var ctrl := get_node_or_null(container_path) as Control
		if ctrl != null:
			ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Stop clicks on visible panels & buttons so mouse-look is never triggered by HUD clicks
	for panel in [top_left_card, preset_bar_panel, scene_bar_panel, bottom_hint_panel]:
		if panel != null:
			panel.mouse_filter = Control.MOUSE_FILTER_STOP

	for btn in _all_buttons():
		if btn != null:
			btn.mouse_filter = Control.MOUSE_FILTER_STOP


func _all_buttons() -> Array[Button]:
	return [
		btn_preset_low,
		btn_preset_high,
		btn_preset_ultra,
		btn_sunset,
		btn_night,
		btn_rain,
		btn_cycle,
		btn_voxel_gi,
		btn_camera,
	]


func _apply_button_state(btn: Button, active: bool, accent: String = "coral") -> void:
	if btn == null:
		return
	if active:
		var sb_act := _sb_active_coral
		var sb_hov := _sb_active_coral_hover
		var txt_col := Color(1.0, 0.96, 0.94, 1.0)
		match accent:
			"cyan":
				sb_act = _sb_active_cyan
				sb_hov = _sb_active_cyan_hover
				txt_col = Color(0.92, 0.99, 1.0, 1.0)
			"amber":
				sb_act = _sb_active_amber
				sb_hov = _sb_active_amber_hover
				txt_col = Color(1.0, 0.97, 0.88, 1.0)
			"indigo":
				sb_act = _sb_active_indigo
				sb_hov = _sb_active_indigo_hover
				txt_col = Color(0.94, 0.96, 1.0, 1.0)
		btn.add_theme_stylebox_override("normal", sb_act)
		btn.add_theme_stylebox_override("hover", sb_hov)
		btn.add_theme_stylebox_override("pressed", _sb_btn_pressed)
		btn.add_theme_color_override("font_color", txt_col)
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	else:
		btn.add_theme_stylebox_override("normal", _sb_btn_normal)
		btn.add_theme_stylebox_override("hover", _sb_btn_hover)
		btn.add_theme_stylebox_override("pressed", _sb_btn_pressed)
		btn.add_theme_color_override("font_color", Color(0.81, 0.87, 0.94, 1.0))
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		btn.add_theme_color_override("font_pressed_color", Color.WHITE)


func _apply_gi_badge(gi_mode: String) -> void:
	if gi_mode == _state_gi_mode:
		return
	_state_gi_mode = gi_mode
	if gi_label != null:
		gi_label.text = "GI: %s" % gi_mode
	var lower := gi_mode.to_lower()
	var is_voxel := lower.contains("voxel")
	var is_off := lower == "off" or lower == "wył" or lower == "none"

	if gi_badge != null and gi_label != null:
		if is_voxel:
			gi_badge.add_theme_stylebox_override("panel", _sb_badge_coral)
			gi_label.add_theme_color_override("font_color", COL_CORAL)
		elif is_off:
			gi_badge.add_theme_stylebox_override("panel", _sb_badge_muted)
			gi_label.add_theme_color_override("font_color", COL_TEXT_MUTED)
		else:
			gi_badge.add_theme_stylebox_override("panel", _sb_badge_cyan)
			gi_label.add_theme_color_override("font_color", COL_CYAN)

	if btn_voxel_gi != null:
		btn_voxel_gi.text = "F5 %s" % ("VoxelGI" if is_voxel else "GI")
		_apply_button_state(btn_voxel_gi, is_voxel, "coral")


func _apply_weather_badge(weather_text: String, is_raining: bool) -> void:
	if weather_label != null:
		weather_label.text = weather_text
	var rain_flag := 1 if is_raining else 0
	if rain_flag == _state_weather_raining:
		return
	_state_weather_raining = rain_flag
	if weather_badge != null and weather_label != null:
		if is_raining:
			weather_badge.add_theme_stylebox_override("panel", _sb_badge_cyan)
			weather_label.add_theme_color_override("font_color", COL_CYAN)
		else:
			weather_badge.add_theme_stylebox_override("panel", _sb_badge_warm)
			weather_label.add_theme_color_override("font_color", Color(0.99, 0.84, 0.62, 1.0))


func _make_glass_card_style(bg: Color, border: Color, radius: int, top_border: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_width_top = top_border
	sb.set_corner_radius_all(radius)
	sb.shadow_color = COL_SHADOW
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0.0, 4.0)
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 1.0
	return sb


func _make_pill_style(
	bg: Color,
	border: Color,
	border_w: int,
	radius: int,
	pad_x: float = 10.0,
	pad_y: float = 5.0
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 1.0
	return sb


func _style_label(lbl: Label, font_size: int, color: Color) -> void:
	if lbl == null:
		return
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)


# ------------------------------------------------------------------------------
# Defensive Telemetry & Environment Formatters
# ------------------------------------------------------------------------------

func _fps_color(fps: float) -> Color:
	if fps >= 60.0:
		return COL_EMERALD
	if fps >= 45.0:
		return COL_AMBER
	return COL_CORAL


func _normalize_preset_key(name_str: String) -> String:
	var low := name_str.strip_edges().to_lower()
	if low == "low" or low == "niskie" or low == "0":
		return "low"
	if low == "ultra" or low == "2":
		return "ultra"
	return "high"


func _format_compact_count(value: int) -> String:
	if value >= 1_000_000:
		return "%.2fM" % (float(value) / 1_000_000.0)
	if value >= 1_000:
		return "%.1fk" % (float(value) / 1_000.0)
	return str(value)


func _resolve_hour_value(e: Dictionary) -> float:
	for k in ["time_hours", "time_of_day", "hour", "hours", "time"]:
		if e.has(k) and (e[k] is float or e[k] is int):
			return fposmod(float(e[k]), 24.0)
	return 18.65  # Default Solmara lookdev sunset (~18:39)


func _resolve_night_factor(e: Dictionary, hour: float) -> float:
	for k in ["night_factor", "night"]:
		if e.has(k) and (e[k] is float or e[k] is int):
			return clampf(float(e[k]), 0.0, 1.0)
	if hour >= 20.5 or hour < 5.25:
		return 1.0
	if hour >= 19.0:
		return clampf((hour - 19.0) / 1.5, 0.0, 1.0)
	if hour <= 6.5:
		return clampf((6.5 - hour) / 1.25, 0.0, 1.0)
	return 0.0


func _resolve_rain_intensity(e: Dictionary) -> float:
	for k in ["rain_intensity", "rain"]:
		if e.has(k):
			if e[k] is bool:
				return 1.0 if bool(e[k]) else 0.0
			if e[k] is float or e[k] is int:
				return clampf(float(e[k]), 0.0, 1.0)
	if bool(e.get("is_raining", e.get("raining", false))):
		return 1.0
	return 0.0


func _resolve_time_display(e: Dictionary) -> String:
	# If caller passes a pre-formatted combined string containing "—" or "-", use it directly
	for full_key in ["time_display", "time_label", "time_text"]:
		if e.has(full_key):
			var s := str(e[full_key]).strip_edges()
			if not s.is_empty() and (s.contains("—") or s.contains("-")):
				return s

	var clock_str := ""
	for ck in ["clock", "time_str", "time_clock", "time_label"]:
		if e.has(ck):
			var s := str(e[ck]).strip_edges()
			if not s.is_empty():
				clock_str = s
				break

	var hour := _resolve_hour_value(e)
	if clock_str.is_empty():
		var total_minutes := int(round(hour * 60.0)) % (24 * 60)
		var hh := total_minutes / 60
		var mm := total_minutes % 60
		clock_str = "%02d:%02d" % [hh, mm]

	var phase := ""
	for pk in ["phase_label", "period_label", "phase", "period", "time_of_day_label", "tod_label", "mood_label"]:
		if e.has(pk):
			var s := str(e[pk]).strip_edges()
			if not s.is_empty():
				phase = s
				break

	if phase.is_empty():
		phase = _hour_to_polish_phase(hour)

	return "%s — %s" % [clock_str, phase]


func _hour_to_polish_phase(hour: float) -> String:
	if hour >= 5.0 and hour < 7.5:
		return "Świt"
	if hour >= 7.5 and hour < 11.5:
		return "Poranek"
	if hour >= 11.5 and hour < 16.5:
		return "Popołudnie"
	if hour >= 16.5 and hour < 18.0:
		return "Złota godzina"
	if hour >= 18.0 and hour < 19.75:
		return "Zachód słońca"
	if hour >= 19.75 and hour < 21.25:
		return "Zmierzch"
	return "Noc"


func _resolve_weather_label(e: Dictionary, rain_intensity: float, is_raining: bool) -> String:
	for wk in ["weather_label", "weather", "weather_text"]:
		if e.has(wk):
			var s := str(e[wk]).strip_edges()
			if not s.is_empty():
				return s
	if rain_intensity >= 0.45 or is_raining:
		return "Tropikalny deszcz"
	if rain_intensity > 0.08:
		return "Przelotny deszcz"
	return "Bezchmurnie"
