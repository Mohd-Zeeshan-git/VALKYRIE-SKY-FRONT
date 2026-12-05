class_name RiftRun
extends Node3D

## Activity D1 — Rift Run.
## Escape a collapsing temple at speed: three lanes, jump low barriers, slide
## under high beams, and get as far as possible before three hits.

const LANES: Array = [-2.6, 0.0, 2.6]
const TILE_LENGTH := 7.0
const TILE_COUNT := 16
const START_SPEED := 24.0

var lane: int = 1
var speed: float = START_SPEED
var distance: float = 0.0
var goal: float = 900.0
var hits: int = 0
var height: float = 0.0
var jump_velocity: float = 0.0
var sliding: bool = false
var slide_timer: float = 0.0
var invuln: float = 0.0
var runner: Node3D
var rig: Node3D
var camera: Camera3D
var tiles: Array = []
var obstacles: Array = []
var spawn_distance: float = 0.0
var finished: bool = false
var exit_timer: float = 0.0
var completed: bool = false
var swipe_start: Vector2 = Vector2.ZERO
var swipe_active: bool = false


func _ready() -> void:
	add_to_group("rift")
	Audio.request_music_level("rift", 2.0)
	_build_camera()
	_build_corridor()
	_build_runner()
	Game.action_requested.connect(_on_action)
	Game.set_objective("RIFT RUN — A/D OR SWIPE TO DODGE · SPACE JUMP · CTRL SLIDE")
	status_line_scroll()


func _exit_tree() -> void:
	Audio.release_music_level("rift")


func status_line_scroll() -> void:
	Game.set_objective("RIFT RUN — A/D OR SWIPE TO DODGE · SPACE JUMP · CTRL SLIDE · REACH %d m" % int(goal))


# --- construction ----------------------------------------------------------

func _build_camera() -> void:
	camera = Camera3D.new()
	camera.fov = 78.0
	camera.current = true
	add_child(camera)


func _build_corridor() -> void:
	for i in TILE_COUNT:
		var tile := MeshKit.solid_box(self, Vector3(9.0, 0.6, TILE_LENGTH),
				Vector3(0, -0.3, -float(i) * TILE_LENGTH), "#20344c")
		tiles.append(tile)
		var strip := MeshKit.box(tile, Vector3(0.16, 0.06, TILE_LENGTH), Vector3(2.6, 0.34, 0), "#7fe9ff", 2.0)
		strip.name = "Strip"
	for side in 2:
		var x: float = -5.4 if side == 0 else 5.4
		MeshKit.solid_box(self, Vector3(0.5, 5.0, TILE_COUNT * TILE_LENGTH),
				Vector3(x, 2.0, -TILE_COUNT * TILE_LENGTH * 0.5), "#16283c")
		MeshKit.box(self, Vector3(0.2, 0.2, TILE_COUNT * TILE_LENGTH),
				Vector3(x - 0.3, 3.4, -TILE_COUNT * TILE_LENGTH * 0.5), "#ff6f91", 1.4)
	# Collapsing temple silhouettes in the distance.
	for i in 7:
		var z: float = -18.0 - float(i) * 14.0
		var x: float = -9.0 + float(i % 3) * 9.0
		MeshKit.box(self, Vector3(5.0, 12.0, 3.0), Vector3(x, 6.0, z - 26.0), "#182a3f", 0.1)
	MeshKit.label3d(self, "RIFT RUN", Vector3(0, 5.0, -14.0), "#ffd166", 58)


func _build_runner() -> void:
	runner = Node3D.new()
	runner.position = Vector3(0, 1.0, 0)
	add_child(runner)
	rig = Node3D.new()
	runner.add_child(rig)
	MeshKit.sphere(rig, 0.45, Vector3(0, 0.6, 0), "#e8eefc")
	MeshKit.box(rig, Vector3(0.9, 0.18, 0.6), Vector3(0, 1.28, 0), "#7fe9ff", 1.2)
	for side in 2:
		MeshKit.box(rig, Vector3(1.3, 0.05, 0.7), Vector3(1.05 if side == 0 else -1.05, 1.0, 0.2),
				"#c48cff", 1.4, Vector3(0, 0, -18 if side == 0 else 18))
	MeshKit.box(rig, Vector3(0.24, 0.7, 0.24), Vector3(0.28, 0.1, 0.0), "#ffd166")
	MeshKit.box(rig, Vector3(0.24, 0.7, 0.24), Vector3(-0.28, 0.1, 0.0), "#ffd166")


# --- loop -----------------------------------------------------------------

func _process(delta: float) -> void:
	if finished:
		exit_timer -= delta
		if exit_timer <= 0.0:
			Game.action_requested.emit("mode_home")
		return
	_handle_keys()
	invuln = maxf(0.0, invuln - delta)
	if sliding:
		slide_timer -= delta
		if slide_timer <= 0.0:
			sliding = false
			rig.scale = Vector3.ONE
	else:
		rig.scale = rig.scale.lerp(Vector3.ONE, 0.2)

	height += jump_velocity * delta
	jump_velocity -= 32.0 * delta
	if height <= 0.0:
		height = 0.0
		jump_velocity = 0.0
	speed = clampf(START_SPEED + distance * 0.022, START_SPEED, 44.0)
	distance += speed * delta

	runner.position.x = lerp(runner.position.x, float(LANES[lane]), 12.0 * delta)
	runner.position.y = 1.0 + height
	rig.rotation.z = lerp(rig.rotation.z, (runner.position.x - float(LANES[lane])) * -0.35, 0.1)
	rig.rotation.x = lerp(rig.rotation.x, -0.12 + minf(height, 2.0) * 0.12, 0.12)

	_scroll_ground(delta)
	_spawn_obstacles()
	_move_obstacles(delta)
	_check_obstacles()
	_update_camera(delta)

	if distance >= goal:
		_complete()


func _handle_keys() -> void:
	if Input.is_action_just_pressed("move_left"):
		_change_lane(-1)
	if Input.is_action_just_pressed("move_right"):
		_change_lane(1)
	if Input.is_action_just_pressed("jump"):
		_jump()
	if Input.is_action_just_pressed("sprint") or Input.is_key_pressed(KEY_CTRL):
		_slide()
	if Input.is_action_just_pressed("mode_home"):
		_bail("ESCAPED THE RIFT")


func _on_action(action: String) -> void:
	match action:
		"rift_left":
			_change_lane(-1)
		"rift_right":
			_change_lane(1)
		"rift_jump":
			_jump()
		"rift_slide":
			_slide()


func _unhandled_input(event: InputEvent) -> void:
	if finished:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			swipe_start = event.position
			swipe_active = true
		elif swipe_active:
			swipe_active = false
			_resolve_swipe(event.position - swipe_start)
	elif event is InputEventScreenDrag and swipe_active:
		if (event.position - swipe_start).length() > 55.0:
			swipe_active = false
			_resolve_swipe(event.position - swipe_start)


func _resolve_swipe(delta: Vector2) -> void:
	if delta.length() < 35.0:
		return
	if absf(delta.x) > absf(delta.y):
		_change_lane(1 if delta.x > 0.0 else -1)
	elif delta.y < 0.0:
		_jump()
	else:
		_slide()


func _change_lane(direction: int) -> void:
	lane = clampi(lane + direction, 0, LANES.size() - 1)


func _jump() -> void:
	if height <= 0.05:
		jump_velocity = 13.5
		Audio.play_sfx("jump", -14.0)


func _slide() -> void:
	if sliding:
		return
	sliding = true
	slide_timer = 0.62
	rig.scale = Vector3(1.0, 0.5, 1.0)


func _scroll_ground(delta: float) -> void:
	for tile in tiles:
		var node: Node3D = tile
		node.position.z += speed * delta
		if node.position.z > TILE_COUNT * TILE_LENGTH * 0.5:
			node.position.z -= TILE_COUNT * TILE_LENGTH


func _spawn_obstacles() -> void:
	if distance < spawn_distance:
		return
	spawn_distance = distance + 11.0 + randf() * 6.0
	var obstacle_lane: int = randi() % LANES.size()
	var types: Array = ["low", "high", "full", "low", "high"]
	var kind: String = types[randi() % types.size()]
	# Never block every lane: leave at least one lane clear.
	if kind == "full" and randf() < 0.55:
		kind = "low"
	var z: float = -95.0
	var node: Node3D
	if kind == "low":
		node = MeshKit.solid_box(self, Vector3(2.2, 1.0, 1.0), Vector3(float(LANES[obstacle_lane]), 0.5, z), "#ff6f91", 0.5)
	elif kind == "high":
		node = MeshKit.solid_box(self, Vector3(2.2, 1.4, 1.0), Vector3(float(LANES[obstacle_lane]), 2.6, z), "#c48cff", 0.5)
	else:
		node = MeshKit.solid_box(self, Vector3(2.2, 3.0, 1.0), Vector3(float(LANES[obstacle_lane]), 1.5, z), "#ffd166", 0.5)
	obstacles.append({"node": node, "lane": obstacle_lane, "type": kind})


func _move_obstacles(delta: float) -> void:
	for entry in obstacles.duplicate():
		var node: Node3D = entry["node"]
		if not is_instance_valid(node):
			obstacles.erase(entry)
			continue
		node.position.z += speed * delta
		if node.position.z > 16.0:
			node.queue_free()
			obstacles.erase(entry)


func _check_obstacles() -> void:
	for entry in obstacles.duplicate():
		var node: Node3D = entry["node"]
		if not is_instance_valid(node):
			continue
		if int(entry["lane"]) != lane or absf(node.position.z) > 1.5:
			continue
		var kind: String = entry["type"]
		var safe: bool = false
		if kind == "low":
			safe = height > 1.1
		elif kind == "high":
			safe = sliding
		if safe:
			continue
		_hit(node)
		obstacles.erase(entry)


func _hit(node: Node3D) -> void:
	if invuln > 0.0:
		return
	invuln = 1.1
	hits += 1
	Audio.play_sfx("rift_hit", -8.0)
	speed = maxf(START_SPEED, speed - 5.0)
	MeshKit.burst(self, node.position + Vector3.UP, "#ff6f91", 3.0, 0.35)
	MeshKit.float_label(self, "HIT %d/3" % hits, Vector3(0, 3.5, -2.0), "#ff6f91", 48, 0.8)
	if hits >= 3:
		_bail("RIFT SWALLOWED YOU")


func _update_camera(delta: float) -> void:
	var target_position := Vector3(runner.position.x * 0.55, 4.6 + height * 0.5, 9.2)
	camera.position = camera.position.lerp(target_position, 8.0 * delta)
	camera.look_at(Vector3(runner.position.x * 0.35, 1.4 + height * 0.4, -7.0), Vector3.UP)


func _complete() -> void:
	completed = true
	var reward: int = 70 + int(distance / 12.0)
	Game.add_crystals(reward)
	Game.best_rift_distance = maxi(Game.best_rift_distance, int(distance))
	Game.missions_cleared += 1
	Game.save_state()
	Audio.play_voice("rift_complete")
	Game.toast_msg("RIFT RUN COMPLETE — +%d CRYSTALS" % reward)
	_finish_run(2.8)


func _bail(reason: String) -> void:
	if finished:
		return
	var reward: int = int(distance / 16.0)
	Game.add_crystals(reward)
	Game.best_rift_distance = maxi(Game.best_rift_distance, int(distance))
	Game.save_state()
	Game.toast_msg("%s — %d m · +%d CRYSTALS" % [reason, int(distance), reward])
	_finish_run(2.4)


func _finish_run(delay: float) -> void:
	finished = true
	exit_timer = delay
	Game.set_objective("RIFT RUN OVER — %d m · BEST %d m" % [int(distance), Game.best_rift_distance])
