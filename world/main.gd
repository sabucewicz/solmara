extends Node3D
## Stage 1 bootstrap scene controller — verifies Vulkan 1.4 RTX 3060 rendering,
## graphics presets, and automated screenshot/telemetry pipeline.

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun: DirectionalLight3D = $Sun
@onready var hud_label: Label = $HUD/Panel/Margin/InfoLabel


func _ready() -> void:
	GraphicsSettings.register_scene_targets(world_env, sun)
	_update_hud()


func _process(_delta: float) -> void:
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1:
				GraphicsSettings.apply_preset(GraphicsSettings.Preset.LOW)
			KEY_2:
				GraphicsSettings.apply_preset(GraphicsSettings.Preset.HIGH)
			KEY_3:
				GraphicsSettings.apply_preset(GraphicsSettings.Preset.ULTRA)
			KEY_ESCAPE:
				get_tree().quit()


func set_hud_visible(vis: bool) -> void:
	if has_node("HUD"):
		$HUD.visible = vis


func _update_hud() -> void:
	if hud_label == null:
		return
	var t := GraphicsSettings.get_telemetry()
	hud_label.text = "SOLMARA — Etap 1 (Bootstrap)\nGPU: %s\nRozdzielczosc: %s | Preset: %s (%s)\nFPS: %d | VRAM (Godot): %.1f MB | Draw calls: %d" % [
		t["gpu"], t["resolution"], t["preset"], t["gi_mode"], t["fps"], t["vram_total_mb"], t["draw_calls"]
	]
