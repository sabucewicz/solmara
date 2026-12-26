class_name IslandMapCanvas
extends Control
## Interactive 3.6 km x 3.6 km Isla Solmara vector + texture map canvas.
## Renders res://assets/island/island_minimap.png (or a polished nautical contour fallback),
## clickable region pins with smart non-overlapping labels, hover crosshair + coordinates,
## and a live glowing camera/player position & heading arrow.

signal location_selected(world_pos: Vector3, region_id: String)
signal region_hovered(region_id: String)

const COL_OCEAN_DEEP := Color(0.025, 0.062, 0.118, 1.0)
const COL_GRID := Color(0.32, 0.84, 0.94, 0.11)
const COL_CORAL := Color(1.0, 0.48, 0.40, 1.0)
const COL_CYAN := Color(0.26, 0.88, 0.95, 1.0)
const COL_AMBER := Color(0.99, 0.78, 0.30, 1.0)
const COL_EMERALD := Color(0.30, 0.92, 0.66, 1.0)
const COL_TEXT_WHITE := Color(0.96, 0.98, 1.0, 1.0)
const COL_TEXT_SILVER := Color(0.74, 0.82, 0.90, 1.0)

var map_half_extent: float = 1800.0
var minimap_texture: Texture2D = null
var regions: Array[Dictionary] = []

var player_world_pos: Vector3 = Vector3.ZERO
var player_yaw_rad: float = 0.0
var external_hovered_region_id: String = ""

var _mouse_inside: bool = false
var _mouse_local_pos: Vector2 = Vector2.ZERO
var _hovered_pin_index: int = -1
var _pin_label_rects: Array[Rect2] = []
var _pulse_time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clip_contents = true
	mouse_exited.connect(_on_mouse_exited)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_pulse_time = fmod(_pulse_time + delta * 2.4, TAU)
	queue_redraw()


func set_minimap_texture(tex: Texture2D) -> void:
	minimap_texture = tex
	queue_redraw()


func set_regions(region_list: Array[Dictionary]) -> void:
	regions = region_list
	_hovered_pin_index = -1
	queue_redraw()


func set_player_state(world_pos: Vector3, yaw_rad: float) -> void:
	player_world_pos = world_pos
	player_yaw_rad = yaw_rad
	if is_visible_in_tree():
		queue_redraw()


func set_external_hovered_region(region_id: String) -> void:
	if external_hovered_region_id == region_id:
		return
	external_hovered_region_id = region_id
	if is_visible_in_tree():
		queue_redraw()


func world_to_canvas(world_pos: Vector3) -> Vector2:
	var span := maxf(2.0 * map_half_extent, 1.0)
	var u := clampf((world_pos.x + map_half_extent) / span, 0.0, 1.0)
	var v := clampf((world_pos.z + map_half_extent) / span, 0.0, 1.0)
	return Vector2(u * size.x, v * size.y)


func canvas_to_world(local_pt: Vector2) -> Vector3:
	var u := clampf(local_pt.x / maxf(size.x, 1.0), 0.0, 1.0)
	var v := clampf(local_pt.y / maxf(size.y, 1.0), 0.0, 1.0)
	var wx := lerpf(-map_half_extent, map_half_extent, u)
	var wz := lerpf(-map_half_extent, map_half_extent, v)
	return Vector3(wx, 0.0, wz)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_mouse_inside = true
		_mouse_local_pos = mm.position
		var prev_idx := _hovered_pin_index
		_hovered_pin_index = _hit_test_pin(_mouse_local_pos)
		if _hovered_pin_index != prev_idx:
			var rid := str(regions[_hovered_pin_index].get("id", "")) if _hovered_pin_index >= 0 else ""
			region_hovered.emit(rid)
		queue_redraw()
		accept_event()

	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_mouse_local_pos = mb.position
			var hit_idx := _hit_test_pin(mb.position)
			if hit_idx >= 0 and hit_idx < regions.size():
				var r: Dictionary = regions[hit_idx]
				var rpos: Vector3 = r.get("pos", Vector3.ZERO)
				var rid: String = str(r.get("id", ""))
				location_selected.emit(rpos, rid)
			else:
				var world_pt := canvas_to_world(mb.position)
				location_selected.emit(world_pt, "")
			accept_event()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			accept_event()


func _on_mouse_exited() -> void:
	_mouse_inside = false
	if _hovered_pin_index != -1:
		_hovered_pin_index = -1
		region_hovered.emit("")
	queue_redraw()


func _hit_test_pin(local_pt: Vector2) -> int:
	var best_idx := -1
	var best_dist := 19.0
	for i in range(regions.size()):
		var r: Dictionary = regions[i]
		var pin_pt := world_to_canvas(r.get("pos", Vector3.ZERO))
		var d := local_pt.distance_to(pin_pt)
		if d < best_dist:
			best_dist = d
			best_idx = i
	if best_idx >= 0:
		return best_idx

	# Also allow clicking directly on a pin's name pill
	for i in range(mini(_pin_label_rects.size(), regions.size())):
		if _pin_label_rects[i].has_point(local_pt):
			return i
	return -1


func _draw() -> void:
	if size.x <= 4.0 or size.y <= 4.0:
		return

	var full_rect := Rect2(Vector2.ZERO, size)
	var font := ThemeDB.fallback_font

	# 1. Minimap texture or clean stylized oceanic radar fallback
	if minimap_texture != null:
		draw_rect(full_rect, COL_OCEAN_DEEP, true)
		draw_texture_rect(minimap_texture, full_rect, false)
		# Subtle vignette frame overlay so glowing neo-noir pins pop crisply
		draw_rect(full_rect, Color(0.015, 0.025, 0.055, 0.14), true)
	else:
		_draw_fallback_nautical_backdrop(full_rect)

	# 2. Nautical coordinate grid (600 m spacing across 3.6 km)
	var divs := 6
	for i in range(1, divs):
		var frac := float(i) / float(divs)
		var x := frac * size.x
		var y := frac * size.y
		draw_line(Vector2(x, 0.0), Vector2(x, size.y), COL_GRID, 1.0, true)
		draw_line(Vector2(0.0, y), Vector2(size.x, y), COL_GRID, 1.0, true)

	# 3. Compass cardinal markers (N / S / E / W)
	_draw_compass_labels(font)

	# 4. Hover crosshair (when cursor is over open map area)
	if _mouse_inside and _hovered_pin_index < 0:
		draw_line(Vector2(_mouse_local_pos.x, 0.0), Vector2(_mouse_local_pos.x, size.y), Color(0.26, 0.88, 0.95, 0.22), 1.0)
		draw_line(Vector2(0.0, _mouse_local_pos.y), Vector2(size.x, _mouse_local_pos.y), Color(0.26, 0.88, 0.95, 0.22), 1.0)
		draw_arc(_mouse_local_pos, 7.0, 0.0, TAU, 24, Color(0.26, 0.88, 0.95, 0.78), 1.5, true)

	# 5. Region pins & crisp non-overlapping label pills
	_pin_label_rects.resize(regions.size())
	var hovered_idx_to_draw_top := -1
	for i in range(regions.size()):
		var r: Dictionary = regions[i]
		var rid := str(r.get("id", ""))
		var is_hov := (i == _hovered_pin_index) or (not external_hovered_region_id.is_empty() and rid == external_hovered_region_id)
		if is_hov:
			hovered_idx_to_draw_top = i
			# Still populate rect during first pass via helper
			_pin_label_rects[i] = _compute_pin_label_rect(font, r, world_to_canvas(r.get("pos", Vector3.ZERO)))
			continue
		_pin_label_rects[i] = _draw_region_pin(font, r, false)

	# Draw hovered pin on top for crisp legibility
	if hovered_idx_to_draw_top >= 0:
		_pin_label_rects[hovered_idx_to_draw_top] = _draw_region_pin(font, regions[hovered_idx_to_draw_top], true)

	# 6. Live glowing Player/Camera position & heading arrow
	_draw_player_marker()

	# 7. Scale bar (bottom-right) & interactive status readout (bottom-left)
	_draw_scale_bar(font)
	_draw_cursor_status_pill(font)

	# 8. Crisp inner rim border
	draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2(1.0, 1.0)), Color(0.28, 0.86, 0.94, 0.42), false, 1.5)


func _draw_fallback_nautical_backdrop(rect: Rect2) -> void:
	draw_rect(rect, COL_OCEAN_DEEP, true)
	var center := rect.size * 0.5
	var max_r := minf(rect.size.x, rect.size.y) * 0.42
	# Soft stylized sea-depth contours + subtle island silhouette hint until minimap PNG is generated
	draw_circle(center + Vector2(-18.0, -14.0), max_r * 0.92, Color(0.036, 0.095, 0.165, 0.85))
	draw_circle(center + Vector2(-24.0, -20.0), max_r * 0.72, Color(0.055, 0.145, 0.210, 0.72))
	draw_circle(center + Vector2(-26.0, -28.0), max_r * 0.50, Color(0.085, 0.195, 0.205, 0.55))
	draw_circle(center + Vector2(-32.0, -45.0), max_r * 0.24, Color(0.145, 0.235, 0.210, 0.48))
	for mult in [0.35, 0.62, 0.88]:
		draw_arc(center, max_r * mult, 0.0, TAU, 64, Color(0.28, 0.82, 0.92, 0.16), 1.0, true)


func _draw_compass_labels(font: Font) -> void:
	if font == null:
		return
	var col := Color(0.76, 0.88, 0.96, 0.72)
	var n_col := COL_CORAL
	draw_string(font, Vector2(size.x * 0.5 - 4.0, 18.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, n_col)
	draw_string(font, Vector2(size.x * 0.5 - 4.0, size.y - 8.0), "S", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
	draw_string(font, Vector2(9.0, size.y * 0.5 + 4.0), "W", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
	draw_string(font, Vector2(size.x - 18.0, size.y * 0.5 + 4.0), "E", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)


func _compute_pin_label_rect(font: Font, r: Dictionary, pin_pt: Vector2) -> Rect2:
	var label_text := str(r.get("name", "Punkt"))
	var font_size := 11
	var text_sz := font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size) if font != null else Vector2(84.0, 14.0)
	var pill_w := text_sz.x + 12.0
	var pill_h := 18.0
	var anchor := str(r.get("label_offset", "above"))

	var origin: Vector2
	match anchor:
		"below":
			origin = Vector2(pin_pt.x - pill_w * 0.5, pin_pt.y + 10.0)
		"left":
			origin = Vector2(pin_pt.x - pill_w - 11.0, pin_pt.y - pill_h * 0.5)
		"right":
			origin = Vector2(pin_pt.x + 11.0, pin_pt.y - pill_h * 0.5)
		_:
			origin = Vector2(pin_pt.x - pill_w * 0.5, pin_pt.y - pill_h - 10.0)

	# Keep pills inside canvas edges cleanly
	origin.x = clampf(origin.x, 8.0, maxf(8.0, size.x - pill_w - 8.0))
	origin.y = clampf(origin.y, 24.0, maxf(24.0, size.y - pill_h - 32.0))
	return Rect2(origin, Vector2(pill_w, pill_h))


func _draw_region_pin(font: Font, r: Dictionary, hovered: bool) -> Rect2:
	var pin_pt := world_to_canvas(r.get("pos", Vector3.ZERO))
	var accent := _category_color(str(r.get("category", "city")))
	var label_rect := _compute_pin_label_rect(font, r, pin_pt)

	# Outer glow ring
	if hovered:
		var pulse_r := 14.0 + 2.5 * sin(_pulse_time * 2.0)
		draw_circle(pin_pt, pulse_r, Color(accent.r, accent.g, accent.b, 0.24))
		draw_arc(pin_pt, pulse_r, 0.0, TAU, 28, Color(accent.r, accent.g, accent.b, 0.90), 1.6, true)
	else:
		draw_circle(pin_pt, 9.5, Color(accent.r, accent.g, accent.b, 0.16))

	# Pin core + bright center dot
	var core_r := 6.0 if hovered else 4.8
	draw_circle(pin_pt, core_r + 1.6, Color(0.02, 0.035, 0.07, 0.92))
	draw_circle(pin_pt, core_r, accent)
	draw_circle(pin_pt, 2.0 if hovered else 1.5, COL_TEXT_WHITE)

	# Label pill
	var bg_col := Color(0.045, 0.072, 0.135, 0.94) if hovered else Color(0.025, 0.040, 0.078, 0.80)
	var border_col := accent if hovered else Color(accent.r, accent.g, accent.b, 0.52)
	draw_rect(label_rect, bg_col, true)
	draw_rect(label_rect, border_col, false, 1.4 if hovered else 1.0)

	if font != null:
		var label_text := str(r.get("name", "Punkt"))
		var text_col := COL_TEXT_WHITE if hovered else Color(0.88, 0.93, 0.98, 0.94)
		var text_pos := Vector2(label_rect.position.x + 6.0, label_rect.position.y + 13.0)
		draw_string(font, text_pos, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, text_col)

	return label_rect


func _draw_player_marker() -> void:
	var pt := world_to_canvas(player_world_pos)
	# Camera forward on top-down map: +X = East (Right), -Z = North (Up)
	# Godot Camera3D forward is (-sin(yaw), 0, -cos(yaw))
	var fwd := Vector2(-sin(player_yaw_rad), -cos(player_yaw_rad)).normalized()
	var right := Vector2(-fwd.y, fwd.x)

	# Subtle animated sonar pulse ring
	var pulse_phase := fmod(_pulse_time / TAU, 1.0)
	var ring_r := lerpf(10.0, 26.0, pulse_phase)
	var ring_a := (1.0 - pulse_phase) * 0.55
	draw_arc(pt, ring_r, 0.0, TAU, 32, Color(COL_CYAN.r, COL_CYAN.g, COL_CYAN.b, ring_a), 1.6, true)

	# View-cone wedge
	var cone_pts := PackedVector2Array()
	cone_pts.append(pt)
	var cone_len := 30.0
	var half_fov := deg_to_rad(25.0)
	var steps := 10
	for s in range(steps + 1):
		var a := lerpf(-half_fov, half_fov, float(s) / float(steps))
		var dir_v := fwd.rotated(a)
		cone_pts.append(pt + dir_v * cone_len)
	draw_colored_polygon(cone_pts, Color(COL_CYAN.r, COL_CYAN.g, COL_CYAN.b, 0.22))

	# Crisp directional chevron arrow with dark shadow outline
	var tip := pt + fwd * 13.0
	var wing_l := pt - fwd * 8.5 - right * 7.5
	var notch := pt - fwd * 3.8
	var wing_r := pt - fwd * 8.5 + right * 7.5

	var shadow_offset := Vector2(0.0, 1.8)
	var shadow_poly := PackedVector2Array([
		tip + shadow_offset, wing_r + shadow_offset, notch + shadow_offset, wing_l + shadow_offset
	])
	draw_colored_polygon(shadow_poly, Color(0.01, 0.02, 0.05, 0.85))

	var arrow_poly := PackedVector2Array([tip, wing_r, notch, wing_l])
	draw_colored_polygon(arrow_poly, COL_CORAL)
	draw_polyline(PackedVector2Array([tip, wing_r, notch, wing_l, tip]), COL_TEXT_WHITE, 1.6, true)
	draw_circle(pt, 2.6, COL_CYAN)


func _draw_scale_bar(font: Font) -> void:
	if font == null:
		return
	# 600 m bar = 1/6 of 3600 m width
	var bar_px := (600.0 / maxf(2.0 * map_half_extent, 1.0)) * size.x
	var x1 := size.x - 16.0
	var x0 := x1 - bar_px
	var y := size.y - 16.0
	var bg := Rect2(x0 - 8.0, y - 18.0, bar_px + 16.0, 24.0)
	draw_rect(bg, Color(0.02, 0.035, 0.072, 0.78), true)
	draw_rect(bg, Color(0.32, 0.82, 0.92, 0.34), false, 1.0)
	draw_line(Vector2(x0, y), Vector2(x1, y), COL_CYAN, 2.0)
	draw_line(Vector2(x0, y - 4.0), Vector2(x0, y + 2.0), COL_CYAN, 1.5)
	draw_line(Vector2(x1, y - 4.0), Vector2(x1, y + 2.0), COL_CYAN, 1.5)
	draw_string(font, Vector2(x0 + 4.0, y - 5.0), "600 m", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, COL_TEXT_SILVER)


func _draw_cursor_status_pill(font: Font) -> void:
	if font == null:
		return
	var msg: String
	var accent := COL_CYAN
	if _hovered_pin_index >= 0 and _hovered_pin_index < regions.size():
		var r: Dictionary = regions[_hovered_pin_index]
		var rname := str(r.get("name", ""))
		var rsub := str(r.get("subtitle", ""))
		msg = "Teleport: %s — %s" % [rname, rsub] if not rsub.is_empty() else "Teleport: %s" % rname
		accent = _category_color(str(r.get("category", "city")))
	elif _mouse_inside:
		var wp := canvas_to_world(_mouse_local_pos)
		msg = "Kliknij, aby przenieść: X %d m, Z %d m" % [int(round(wp.x)), int(round(wp.z))]
	else:
		msg = "Kliknij pinezkę lub dowolny punkt na wyspie, aby teleportować"

	var text_sz := font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
	var pill := Rect2(12.0, size.y - 32.0, minf(text_sz.x + 16.0, size.x - 150.0), 22.0)
	draw_rect(pill, Color(0.022, 0.036, 0.072, 0.86), true)
	draw_rect(pill, Color(accent.r, accent.g, accent.b, 0.50), false, 1.0)
	draw_string(font, Vector2(pill.position.x + 8.0, pill.position.y + 15.0), msg, HORIZONTAL_ALIGNMENT_LEFT, int(pill.size.x - 14.0), 11, COL_TEXT_WHITE)


func _category_color(category: String) -> Color:
	match category.to_lower():
		"port", "harbor", "nature", "lagoon", "beach":
			return COL_CYAN
		"peak", "mountain", "viewpoint", "landmark", "lighthouse":
			return COL_AMBER
		"village", "town", "valley":
			return COL_EMERALD
		_:
			return COL_CORAL
