extends Node
## Automated exact-1080p screenshot & benchmark harness for Solmara.
## Invoked via CLI user args after `--`, e.g.:
##   -- --capture-dir=screenshots/stage2_pass2 --preset=high --gi=sdfgi --shots=sunset,night,rain_night,beach_sunset,alley_detail,overview,night_hud
##   -- --benchmark-dir=screenshots/stage2_pass2 --benchmark-all

var _active := false
var _capture_dir := "screenshots/stage2"
var _shots: PackedStringArray = PackedStringArray()
var _benchmark_all := false
var _preset_arg := "high"
var _gi_arg := "sdfgi"
var _keep_hud := false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg.begins_with("--capture-dir="):
			_active = true
			_capture_dir = arg.trim_prefix("--capture-dir=")
		elif arg.begins_with("--benchmark-dir="):
			_active = true
			_benchmark_all = true
			_capture_dir = arg.trim_prefix("--benchmark-dir=")
		elif arg.begins_with("--shots="):
			_shots = arg.trim_prefix("--shots=").split(",", false)
		elif arg.begins_with("--preset="):
			_preset_arg = arg.trim_prefix("--preset=")
		elif arg.begins_with("--gi="):
			_gi_arg = arg.trim_prefix("--gi=").to_lower()
		elif arg == "--with-hud":
			_keep_hud = true

	if _active:
		call_deferred("_run_harness")


func _run_harness() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + _capture_dir))
	var main := get_tree().current_scene
	if main == null:
		push_error("CaptureHarness: No current scene found.")
		get_tree().quit(1)
		return

	if main.has_method("set_hud_visible"):
		main.call("set_hud_visible", _keep_hud)

	# Allow scene initialization (street build, asset loading, shader warmup)
	await _wait_frames(35)

	GraphicsSettings.set_voxel_gi_enabled(_gi_arg == "voxelgi")
	GraphicsSettings.set_preset_by_name(_preset_arg)

	var report := {
		"gpu": RenderingServer.get_video_adapter_name(),
		"vendor": RenderingServer.get_video_adapter_vendor(),
		"api_version": RenderingServer.get_video_adapter_api_version(),
		"shots": [],
		"benchmarks": [],
	}

	if not _shots.is_empty():
		for shot_name in _shots:
			var show_hud := _keep_hud or (shot_name == "night_hud") or (shot_name == "map_overlay")
			if main.has_method("set_hud_visible"):
				main.call("set_hud_visible", show_hud)
			if main.has_method("configure_shot"):
				main.call("configure_shot", shot_name)
			# Let TAA, SDFGI cascades, volumetric fog temporal reprojection, SSR, and rain settle
			await _wait_frames(85)
			var metrics := await _measure_frames(60)
			var img := get_viewport().get_texture().get_image()
			var file_path := ProjectSettings.globalize_path("res://%s/%s_%s_%s.png" % [_capture_dir, shot_name, _preset_arg, _gi_arg])
			var err := img.save_png(file_path)
			metrics["shot"] = shot_name
			metrics["file"] = file_path
			metrics["image_size"] = "%dx%d" % [img.get_width(), img.get_height()]
			metrics["saved_ok"] = (err == OK)
			report["shots"].append(metrics)
			print("[CAPTURE] %s (%s/%s) | %s | FPS avg=%.1f min=%.1f 1%%low=%.1f | Frame=%.2f ms | VRAM=%.1f MB | DC=%d | Tris=%d" % [
				shot_name, _preset_arg, _gi_arg, metrics["image_size"],
				metrics["fps_avg"], metrics["fps_min"], metrics["fps_1pct_low"],
				metrics["frame_ms_avg"], metrics["vram_total_mb"], metrics["draw_calls"], metrics["primitives"]
			])

	if _benchmark_all:
		if main.has_method("set_hud_visible"):
			main.call("set_hud_visible", false)
		# Comprehensive 1080p matrix: Low / High / Ultra (SDFGI) + High (VoxelGI) + side-by-side comparison PNGs
		var matrix := [
			{"preset": "low", "gi": "sdfgi", "shot": "sunset", "save": false},
			{"preset": "low", "gi": "sdfgi", "shot": "night", "save": false},
			{"preset": "low", "gi": "sdfgi", "shot": "rain_night", "save": true},
			{"preset": "high", "gi": "sdfgi", "shot": "sunset", "save": false},
			{"preset": "high", "gi": "sdfgi", "shot": "night", "save": true},
			{"preset": "high", "gi": "sdfgi", "shot": "rain_night", "save": true},
			{"preset": "ultra", "gi": "sdfgi", "shot": "sunset", "save": false},
			{"preset": "ultra", "gi": "sdfgi", "shot": "night", "save": false},
			{"preset": "ultra", "gi": "sdfgi", "shot": "rain_night", "save": true},
			{"preset": "high", "gi": "voxelgi", "shot": "night", "save": true},
			{"preset": "high", "gi": "voxelgi", "shot": "rain_night", "save": true},
		]
		for item in matrix:
			var p: String = item["preset"]
			var g: String = item["gi"]
			var s: String = item["shot"]
			GraphicsSettings.set_voxel_gi_enabled(g == "voxelgi")
			GraphicsSettings.set_preset_by_name(p)
			if main.has_method("configure_shot"):
				main.call("configure_shot", s)
			await _wait_frames(85)
			var bm := await _measure_frames(90)
			bm["scenario"] = "%s_%s_%s" % [s, p, g]
			bm["shot"] = s
			bm["preset_key"] = p
			bm["gi_key"] = g
			if bool(item["save"]):
				var img := get_viewport().get_texture().get_image()
				var fp := ProjectSettings.globalize_path("res://%s/bench_%s.png" % [_capture_dir, bm["scenario"]])
				img.save_png(fp)
				bm["file"] = fp
				bm["image_size"] = "%dx%d" % [img.get_width(), img.get_height()]
			report["benchmarks"].append(bm)
			print("[BENCH] %s | %s | FPS avg=%.1f min=%.1f 1%%low=%.1f | Frame=%.2f ms | VRAM=%.1f MB (Tex=%.1f MB) | DC=%d | Tris=%d" % [
				bm["scenario"], bm["resolution"], bm["fps_avg"], bm["fps_min"], bm["fps_1pct_low"],
				bm["frame_ms_avg"], bm["vram_total_mb"], bm["vram_textures_mb"], bm["draw_calls"], bm["primitives"]
			])

	var suffix := "benchmark" if _benchmark_all else ("%s_%s" % [_preset_arg, _gi_arg])
	var json_path := ProjectSettings.globalize_path("res://%s/telemetry_%s.json" % [_capture_dir, suffix])
	var f := FileAccess.open(json_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "\t"))
		f.close()
		print("[CAPTURE] Telemetry written to: " + json_path)

	get_tree().quit(0)


func _wait_frames(count: int) -> void:
	for _i in range(count):
		await get_tree().process_frame


func _measure_frames(count: int) -> Dictionary:
	var frame_times_ms: Array[float] = []
	frame_times_ms.resize(count)
	var prev_us := Time.get_ticks_usec()
	for i in range(count):
		await get_tree().process_frame
		var now_us := Time.get_ticks_usec()
		frame_times_ms[i] = float(now_us - prev_us) / 1000.0
		prev_us = now_us

	var sum_ms := 0.0
	var max_ms := 0.0
	for dt in frame_times_ms:
		sum_ms += dt
		if dt > max_ms:
			max_ms = dt

	var sorted_ms := frame_times_ms.duplicate()
	sorted_ms.sort()
	var idx_99 := clampi(int(ceil(float(count) * 0.99)) - 1, 0, count - 1)
	var p99_ms: float = sorted_ms[idx_99]
	var avg_ms := sum_ms / maxf(1.0, float(count))

	var t := GraphicsSettings.get_telemetry()
	t["fps_avg"] = snappedf(1000.0 / maxf(0.01, avg_ms), 0.1)
	t["fps_min"] = snappedf(1000.0 / maxf(0.01, max_ms), 0.1)
	t["fps_1pct_low"] = snappedf(1000.0 / maxf(0.01, p99_ms), 0.1)
	t["frame_ms_avg"] = snappedf(avg_ms, 0.02)
	return t
