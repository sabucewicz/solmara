extends Node
## Automated screenshot & 1080p benchmark harness for Solmara.
## Invoked via user CLI args after `--`, e.g.:
##   -- --capture-dir=screenshots/stage2 --preset=high --shots=sunset,night,rain
## Or full benchmark sweep:
##   -- --benchmark-dir=screenshots/stage2 --benchmark-all

var _active := false
var _capture_dir := "screenshots/stage1"
var _shots: PackedStringArray = PackedStringArray()
var _benchmark_all := false
var _preset_arg := "high"
var _gi_arg := "sdfgi"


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

	if _active:
		call_deferred("_run_harness")


func _run_harness() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + _capture_dir))
	var main := get_tree().current_scene
	if main == null:
		push_error("CaptureHarness: No current scene found.")
		get_tree().quit(1)
		return

	# Ensure UI debug HUD does not clutter beauty screenshots unless explicitly requested
	if main.has_method("set_hud_visible"):
		main.call("set_hud_visible", false)

	GraphicsSettings.set_voxel_gi_enabled(_gi_arg == "voxelgi")
	GraphicsSettings.set_preset_by_name(_preset_arg)

	var report := {
		"gpu": RenderingServer.get_video_adapter_name(),
		"vendor": RenderingServer.get_video_adapter_vendor(),
		"api_version": RenderingServer.get_video_adapter_api_version(),
		"shots": [],
		"benchmarks": [],
	}

	if _shots.is_empty():
		_shots = PackedStringArray(["default"])

	for shot_name in _shots:
		if main.has_method("configure_shot"):
			main.call("configure_shot", shot_name)
		# Let shaders, TAA, SDFGI cascades, SSR, and rain particles converge
		await _wait_frames(55)
		var metrics := await _measure_frames(45)
		var file_path := ProjectSettings.globalize_path("res://%s/%s_%s_%s.png" % [_capture_dir, shot_name, _preset_arg, _gi_arg])
		var img := get_viewport().get_texture().get_image()
		var err := img.save_png(file_path)
		metrics["shot"] = shot_name
		metrics["file"] = file_path
		metrics["saved_ok"] = (err == OK)
		report["shots"].append(metrics)
		print("[CAPTURE] %s | FPS avg=%.1f min=%.1f 1%%low=%.1f | VRAM=%.1f MB | DC=%d | Tris=%d | file=%s" % [
			shot_name, metrics["fps_avg"], metrics["fps_min"], metrics["fps_1pct_low"],
			metrics["vram_total_mb"], metrics["draw_calls"], metrics["primitives"], file_path
		])

	if _benchmark_all:
		for preset_key in ["low", "high", "ultra"]:
			GraphicsSettings.set_voxel_gi_enabled(false)
			GraphicsSettings.set_preset_by_name(preset_key)
			if main.has_method("configure_shot"):
				main.call("configure_shot", "rain_night")
			await _wait_frames(50)
			var bm := await _measure_frames(90)
			bm["scenario"] = "rain_night_" + preset_key + "_sdfgi"
			report["benchmarks"].append(bm)
			print("[BENCH] %s | FPS avg=%.1f min=%.1f 1%%low=%.1f | Frame=%.2f ms | VRAM=%.1f MB | DC=%d" % [
				bm["scenario"], bm["fps_avg"], bm["fps_min"], bm["fps_1pct_low"],
				bm["frame_ms_avg"], bm["vram_total_mb"], bm["draw_calls"]
			])

	var json_path := ProjectSettings.globalize_path("res://%s/telemetry_%s_%s.json" % [_capture_dir, _preset_arg, _gi_arg])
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
