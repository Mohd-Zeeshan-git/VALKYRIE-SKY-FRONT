extends Node

## Boots the sky, the HUD and the activity router. Every activity is a child of
## `world`; the environment and HUD persist between them.

var world: Node3D
var hud: SkyHUD
var current_mode_node: Node = null
var rune_overlay: RuneMatch = null
var world_environment: WorldEnvironment
var sun: DirectionalLight3D
var fill: DirectionalLight3D
var _quitting: bool = false
var _weather_tween: Tween


func _ready() -> void:
	# Quit through our own path so audio stops before the tree is torn down.
	get_tree().auto_accept_quit = false
	_build_environment()
	world = Node3D.new()
	world.name = "World"
	add_child(world)
	hud = SkyHUD.new()
	hud.name = "HUD"
	add_child(hud)
	Game.objective_changed.connect(_on_objective)
	Game.action_requested.connect(_on_action)
	Game.storm_changed.connect(_on_storm_changed)
	_open_archipelago()
	Game.toast_msg("VALKYRIE SKY-FRONT // SQUAD DEPLOYED — PRESS H FOR CONTROLS")
	if OS.has_environment("VSKY_AUTOQUIT"):
		_autoquit(float(OS.get_environment("VSKY_AUTOQUIT")))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_quit_game()


func _autoquit(seconds: float) -> void:
	await get_tree().create_timer(maxf(seconds, 0.1), true).timeout
	_quit_game()


## Save, release audio, then quit. Stopping playback before the tree is freed is
## what keeps the shutdown free of leaked audio playbacks.
func _quit_game() -> void:
	if _quitting:
		return
	_quitting = true
	Game.save_state()
	Audio._stop_all_players()
	await get_tree().create_timer(0.4, true).timeout
	get_tree().quit()


func _build_environment() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color("#0b1030")
	sky_material.sky_horizon_color = Color("#2e4b8f")
	sky_material.ground_horizon_color = Color("#1a2b52")
	sky_material.ground_bottom_color = Color("#070a18")
	sky_material.sun_angle_max = 18.0
	sky_material.sun_curve = 0.18
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.9
	environment.fog_enabled = true
	environment.fog_light_color = Color("#2b4278")
	environment.fog_density = 0.0035
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	world_environment = WorldEnvironment.new()
	world_environment.environment = environment
	add_child(world_environment)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -34, 0)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	add_child(sun)

	fill = DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-18, 140, 0)
	fill.light_energy = 0.35
	fill.light_color = Color("#7fb4ff")
	add_child(fill)


## Rift storms close the sky down: thicker fog, dimmer ambient and sun, a
## darker background, then all of it eases back when the anchor falls.
func _on_storm_changed(active: bool) -> void:
	if world_environment == null or world_environment.environment == null:
		return
	var environment: Environment = world_environment.environment
	if _weather_tween != null and _weather_tween.is_valid():
		_weather_tween.kill()
	_weather_tween = create_tween()
	_weather_tween.set_parallel(true)
	_weather_tween.tween_property(environment, "fog_density", 0.0085 if active else 0.0035, 2.5)
	_weather_tween.tween_property(environment, "fog_light_color",
			Color("#141d33") if active else Color("#2b4278"), 2.5)
	_weather_tween.tween_property(environment, "ambient_light_energy", 0.42 if active else 0.9, 2.5)
	_weather_tween.tween_property(environment, "background_energy_multiplier",
			0.45 if active else 1.0, 2.5)
	if sun != null:
		_weather_tween.tween_property(sun, "light_energy", 0.55 if active else 1.2, 2.5)


func _on_action(action: String) -> void:
	if rune_overlay != null:
		if action == "rune_done" or action == "mode_home":
			_close_rune()
		return
	match action:
		"mode_home":
			_open_archipelago()
		"mode_citadel":
			_open_citadel()
		"mode_rift":
			_open_rift()
		"mode_rune":
			_open_rune()


func _clear_mode() -> void:
	if current_mode_node != null and is_instance_valid(current_mode_node):
		current_mode_node.queue_free()
	current_mode_node = null
	for child in world.get_children():
		child.queue_free()


func _open_archipelago() -> void:
	_clear_mode()
	_resume()
	var archipelago := Archipelago.new()
	archipelago.name = "Archipelago"
	world.add_child(archipelago)
	current_mode_node = archipelago
	hud.set_mode("archipelago")
	Game.set_mode("archipelago")
	_capture_mouse(false)


func _open_citadel() -> void:
	_clear_mode()
	_resume()
	var citadel := SkyCitadel.new()
	citadel.name = "Citadel"
	world.add_child(citadel)
	current_mode_node = citadel
	hud.set_mode("citadel")
	Game.set_mode("citadel")
	_capture_mouse(false)


func _open_rift() -> void:
	_clear_mode()
	_resume()
	var rift := RiftRun.new()
	rift.name = "RiftRun"
	world.add_child(rift)
	current_mode_node = rift
	hud.set_mode("rift")
	Game.set_mode("rift")
	_capture_mouse(false)


func _open_rune() -> void:
	if rune_overlay != null:
		return
	rune_overlay = RuneMatch.new()
	add_child(rune_overlay)
	get_tree().paused = true
	Game.input_locked = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	hud.visible = false


func _close_rune() -> void:
	if rune_overlay == null:
		return
	rune_overlay.queue_free()
	rune_overlay = null
	get_tree().paused = false
	Game.input_locked = false
	hud.visible = true
	Game.toast_msg("RUNE VAULT CLOSED")


func _resume() -> void:
	get_tree().paused = false
	Game.input_locked = false
	hud.visible = true


func _capture_mouse(capture: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if capture:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	else:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if rune_overlay != null:
			_close_rune()
			return
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		else:
			if Game.current_mode == "archipelago":
				Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _on_objective(text: String) -> void:
	if hud != null and hud.objective_label != null:
		hud.objective_label.text = text
