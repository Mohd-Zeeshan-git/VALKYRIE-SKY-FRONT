class_name SkyCitadel
extends Node3D

## Activity C — Sky-Citadel.
## Between missions this is a 3D base-building grid; during a raid it becomes an
## overhead card-defense battle against pirate fleets.

const GRID := 12
const CELL := 4.0
const MAX_WAVES := 5
const BUILDINGS: Dictionary = {
	"extractor": {"cost": 40, "name": "EXTRACTOR", "color": "#7cf5c8"},
	"turret": {"cost": 60, "name": "TURRET", "color": "#7fe9ff"},
	"laser": {"cost": 90, "name": "LASER", "color": "#c48cff"},
}

var cells: Dictionary = {}
var camera: Camera3D
var core: CitadelCore
var core_hp: float = 160.0
var status_line: String = "TAP A BUILDING, THEN TAP A GRID CELL"
var selected_building: String = "extractor"
var selected_card: String = ""
var raid_active: bool = false
var wave: int = 0
var raiders: Array = []
var energy: float = 0.0
var spawned_this_wave: int = 0
var wave_target: int = 0
var spawn_timer: float = 0.0
var between_waves: float = 0.0
var cursor_cell: Variant = null
var ghost: Node3D
var ghost_mesh: MeshInstance3D
var extractor_timer: float = 0.0
var exit_timer: float = 0.0
var core_sfx_timer: float = 0.0


func _ready() -> void:
	add_to_group("citadel")
	_build_camera()
	_build_platform()
	_build_core()
	_build_ghost()
	_rebuild_from_layout()
	Game.action_requested.connect(_on_action)
	Game.base_changed.connect(_rebuild_from_layout)
	Game.set_objective("SKY-CITADEL — BUILD EXTRACTORS, TURRETS AND LASERS · PRESS RAID TO DEFEND")
	if DisplayServer.get_name() != "headless":
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


# --- construction ----------------------------------------------------------

func _build_camera() -> void:
	camera = Camera3D.new()
	camera.fov = 56.0
	camera.position = Vector3(0, 41.0, 33.0)
	camera.current = true
	add_child(camera)
	camera.look_at(Vector3(0, 0, 0), Vector3.UP)


func _build_platform() -> void:
	var deck := MeshKit.solid_box(self, Vector3(GRID * CELL + 6.0, 2.0, GRID * CELL + 6.0),
			Vector3(0, -1.0, 0), "#1c2c42")
	deck.add_to_group("structures")
	MeshKit.box(self, Vector3(GRID * CELL + 6.4, 0.2, GRID * CELL + 6.4),
			Vector3(0, 0.02, 0), "#2c4560")
	var half: float = GRID * CELL * 0.5
	for i in GRID + 1:
		var offset: float = -half + float(i) * CELL
		MeshKit.box(self, Vector3(GRID * CELL, 0.05, 0.08), Vector3(0, 0.1, offset), "#3f7fa0", 0.7)
		MeshKit.box(self, Vector3(0.08, 0.05, GRID * CELL), Vector3(offset, 0.1, 0), "#3f7fa0", 0.7)
	for side in 4:
		var angle: float = TAU * float(side) / 4.0
		var pos := Vector3(cos(angle), 0, sin(angle)) * (half + 1.0)
		MeshKit.solid_box(self, Vector3(1.2, 3.2, 1.2), pos + Vector3.UP * 1.4, "#31567a")
		MeshKit.box(self, Vector3(1.4, 0.3, 1.4), pos + Vector3.UP * 3.1, "#7cf5c8", 1.4)
	MeshKit.label3d(self, "SKY-CITADEL", Vector3(0, 0.3, -half - 1.5), "#bfefff", 46)


func _build_core() -> void:
	core = CitadelCore.new()
	core.position = Vector3(0, 8.0, 0)
	add_child(core)
	core.damaged.connect(_on_core_damaged)
	core.core_destroyed.connect(_on_core_destroyed)


func _build_ghost() -> void:
	ghost = Node3D.new()
	add_child(ghost)
	ghost_mesh = MeshKit.box(ghost, Vector3(3.4, 1.0, 3.4), Vector3(0, 0.6, 0), "#7cf5c8", 0.8)
	var beam := MeshKit.box(ghost, Vector3(0.16, 8.0, 0.16), Vector3(0, 4.6, 0), "#7cf5c8", 1.2)
	beam.name = "Beam"
	ghost.visible = false


# --- grid -----------------------------------------------------------------

func _grid_origin() -> Vector3:
	return Vector3(-GRID * CELL * 0.5, 0.0, -GRID * CELL * 0.5)


func _cell_center(cell: Vector2i) -> Vector3:
	var origin := _grid_origin()
	return origin + Vector3((float(cell.x) + 0.5) * CELL, 0.0, (float(cell.y) + 0.5) * CELL)


func _cell_key(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]


func _cell_from_mouse() -> Variant:
	return _cell_from_screen(get_viewport().get_mouse_position())


func _cell_from_screen(point: Vector2) -> Variant:
	if camera == null:
		return null
	var from: Vector3 = camera.project_ray_origin(point)
	var direction: Vector3 = camera.project_ray_normal(point)
	if absf(direction.y) < 0.001:
		return null
	var t: float = (0.2 - from.y) / direction.y
	if t <= 0.0:
		return null
	var world_point: Vector3 = from + direction * t
	var origin := _grid_origin()
	var x: int = int(floor((world_point.x - origin.x) / CELL))
	var z: int = int(floor((world_point.z - origin.z) / CELL))
	if x < 0 or z < 0 or x >= GRID or z >= GRID:
		return null
	return Vector2i(x, z)


func _process(delta: float) -> void:
	cursor_cell = _cell_from_mouse()
	_update_ghost()
	_update_economy(delta)
	if raid_active:
		_update_raid(delta)
	_update_core_state()
	core_sfx_timer = maxf(0.0, core_sfx_timer - delta)
	if exit_timer > 0.0:
		exit_timer -= delta
		if exit_timer <= 0.0:
			Game.action_requested.emit("mode_home")


func _update_ghost() -> void:
	if ghost == null:
		return
	if cursor_cell == null:
		ghost.visible = false
		return
	var cell: Vector2i = cursor_cell
	var occupied: bool = cells.has(cell)
	var affordable: bool = true
	if raid_active:
		affordable = energy >= float(_card_cost(selected_card))
	else:
		affordable = Game.crystals >= int(BUILDINGS[selected_building]["cost"])
	ghost.visible = affordable
	ghost.position = _cell_center(cell) + Vector3.UP * 0.1
	ghost.rotation.y += 0.02
	var color := "#7cf5c8" if (not occupied or raid_active) else "#ff5f7e"
	if ghost_mesh != null:
		ghost_mesh.material_override = MeshKit.material(color, 0.9)


func _update_economy(delta: float) -> void:
	extractor_timer -= delta
	if extractor_timer > 0.0:
		return
	extractor_timer = 1.6
	var amount: int = 0
	for cell in cells.keys():
		if cells[cell]["type"] == "extractor":
			amount += 1
			var node: Node3D = cells[cell]["node"]
			if is_instance_valid(node):
				node.rotate_y(0.4)
	if amount > 0:
		Game.add_crystals(amount)


func _update_core_state() -> void:
	if core != null and is_instance_valid(core):
		core_hp = core.hp


# --- input ----------------------------------------------------------------

func _on_action(action: String) -> void:
	match action:
		"build_extractor", "build_turret", "build_laser":
			if raid_active:
				Game.toast_msg("CANNOT BUILD DURING A RAID")
				return
			selected_building = action.substr(6)
			status_line = "%s SELECTED (%d) — TAP A GRID CELL" % [
				BUILDINGS[selected_building]["name"], BUILDINGS[selected_building]["cost"]]
			Game.toast_msg(status_line)
		"raid":
			_start_raid()
		"card_drone", "card_mech", "card_orbital":
			selected_card = action.substr(5)
			if not raid_active:
				Game.toast_msg("START A RAID TO DEPLOY CARDS")
				return
			status_line = "TAP A CELL TO DEPLOY %s (%d ENERGY)" % [
				selected_card.to_upper(), _card_cost(selected_card)]
			Game.toast_msg(status_line)
		"share_base":
			_share_base()
		"import_base":
			_load_base_code()


func _card_cost(card: String) -> int:
	match card:
		"drone":
			return 3
		"mech":
			return 6
		"orbital":
			return 8
	return 0


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if cursor_cell != null:
				_on_cell_clicked(cursor_cell)
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(-2.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(2.0)
	elif event is InputEventScreenTouch and event.pressed:
		cursor_cell = _cell_from_screen(event.position)
		if cursor_cell != null:
			_on_cell_clicked(cursor_cell)


func _zoom(amount: float) -> void:
	if camera == null:
		return
	var factor: float = clampf((camera.position.y + amount) / camera.position.y, 0.75, 1.25)
	camera.position *= factor
	camera.look_at(Vector3(0, 0, 0), Vector3.UP)


func _on_cell_clicked(cell: Vector2i) -> void:
	if raid_active:
		_deploy_card(cell)
		return
	if cells.has(cell):
		Audio.play_sfx("deny", -12.0)
		Game.toast_msg("CELL OCCUPIED")
		return
	var definition: Dictionary = BUILDINGS[selected_building]
	if not Game.spend_crystals(int(definition["cost"])):
		Audio.play_sfx("deny", -12.0)
		Game.toast_msg("NEED %d CRYSTALS" % int(definition["cost"]))
		return
	_create_building(cell, selected_building)
	Game.base_layout[_cell_key(cell)] = selected_building
	Game.save_state()
	Audio.play_sfx("build", -8.0)
	Game.toast_msg("%s ONLINE" % definition["name"])
	status_line = "BUILT %s — %d CRYSTALS LEFT" % [definition["name"], Game.crystals]


# --- buildings -------------------------------------------------------------

func _create_building(cell: Vector2i, type: String) -> void:
	var center := _cell_center(cell)
	var root := Node3D.new()
	root.position = center
	root.add_to_group("structures")
	add_child(root)
	var color: String = BUILDINGS[type]["color"]
	match type:
		"extractor":
			MeshKit.solid_box(root, Vector3(3.4, 0.5, 3.4), Vector3(0, 0.25, 0), "#243a55")
			MeshKit.cylinder(root, 1.4, 1.6, 1.2, Vector3(0, 1.1, 0), color, 0.5)
			MeshKit.box(root, Vector3(2.6, 0.16, 0.4), Vector3(0, 1.8, 0), color, 1.2)
		"turret":
			MeshKit.solid_box(root, Vector3(3.0, 0.6, 3.0), Vector3(0, 0.3, 0), "#243a55")
			MeshKit.cylinder(root, 1.0, 1.2, 1.2, Vector3(0, 1.3, 0), color, 0.4)
			MeshKit.box(root, Vector3(0.5, 0.5, 2.6), Vector3(0, 2.0, -0.6), "#e8eefc")
			MeshKit.sphere(root, 0.4, Vector3(0, 2.0, -2.0), color, 1.6)
		"laser":
			MeshKit.solid_box(root, Vector3(3.2, 0.6, 3.2), Vector3(0, 0.3, 0), "#243a55")
			MeshKit.cylinder(root, 0.4, 0.8, 3.6, Vector3(0, 2.2, 0), "#3b2a55", 0.4)
			MeshKit.sphere(root, 0.9, Vector3(0, 4.3, 0), color, 1.8)
			MeshKit.cylinder(root, 1.8, 1.8, 0.14, Vector3(0, 4.3, 0), color, 2.0)
	cells[cell] = {"type": type, "node": root, "cd": 0.0, "cell": cell}


func _rebuild_from_layout() -> void:
	for cell in cells.keys():
		var node: Node3D = cells[cell]["node"]
		if is_instance_valid(node):
			node.queue_free()
	cells.clear()
	for key in Game.base_layout.keys():
		var parts: PackedStringArray = str(key).split(",")
		if parts.size() != 2:
			continue
		var cell := Vector2i(int(parts[0]), int(parts[1]))
		if cell.x < 0 or cell.y < 0 or cell.x >= GRID or cell.y >= GRID:
			continue
		var type: String = str(Game.base_layout[key])
		if BUILDINGS.has(type):
			_create_building(cell, type)
	status_line = "BASE LOADED — %d STRUCTURES · TAP RAID TO DEFEND" % cells.size()


# --- raid -----------------------------------------------------------------

func _start_raid() -> void:
	if raid_active:
		return
	raid_active = true
	Audio.request_music_level("citadel", 1.0)
	wave = 0
	energy = 4.0
	between_waves = 0.8
	spawn_timer = 0.0
	spawned_this_wave = 0
	wave_target = 0
	selected_card = "drone"
	if core != null and is_instance_valid(core):
		core.repair()
	Audio.play_sfx("raid", -8.0)
	Audio.play_voice("raid_incoming")
	Game.toast_msg("RAID INBOUND — DEPLOY CARDS WITH REGENERATING ENERGY")
	status_line = "WAVE 0/5 · DRONE SELECTED"


func _begin_wave() -> void:
	wave += 1
	wave_target = 3 + wave * 2
	spawned_this_wave = 0
	spawn_timer = 0.4
	Game.toast_msg("PIRATE WAVE %d/%d" % [wave, MAX_WAVES])
	status_line = "WAVE %d/%d INBOUND" % [wave, MAX_WAVES]


func _spawn_raider() -> void:
	if raiders.size() > 22:
		return
	var angle: float = randf() * TAU
	var distance: float = GRID * CELL * 0.62
	var spawn_position := Vector3(cos(angle) * distance, 2.0 + randf() * 3.0, sin(angle) * distance)
	var raider := RiftEnemy.new()
	raider.setup(["fire", "lightning", "ice"][wave % 3], 40.0 + float(wave) * 14.0, wave >= 3)
	raider.target_override = core
	raider.speed = 2.8 + float(wave) * 0.28
	raider.damage = 4.0 + float(wave)
	raider.crystals_reward = 3
	raider.reach = 3.6
	raider.hover_height = 0.0
	raider.position = spawn_position
	add_child(raider)
	raider.died.connect(_on_raider_died)
	raiders.append(raider)
	spawned_this_wave += 1


func _on_raider_died(raider: RiftEnemy) -> void:
	raiders.erase(raider)


func _update_raid(delta: float) -> void:
	energy = minf(10.0, energy + delta * 1.2)
	if between_waves > 0.0:
		between_waves -= delta
		if between_waves <= 0.0:
			_begin_wave()
		return
	spawn_timer -= delta
	if spawned_this_wave < wave_target and spawn_timer <= 0.0:
		spawn_timer = 0.85
		_spawn_raider()
	elif spawned_this_wave >= wave_target and raiders.is_empty():
		_finish_wave()
	_update_defenses(delta)


func _update_defenses(delta: float) -> void:
	for cell in cells.keys():
		var entry: Dictionary = cells[cell]
		entry["cd"] = float(entry["cd"]) - delta
		if float(entry["cd"]) > 0.0:
			continue
		var node: Node3D = entry["node"]
		if not is_instance_valid(node):
			continue
		match str(entry["type"]):
			"turret":
				var target: RiftEnemy = _nearest_raider(node.global_position, 26.0)
				if target != null:
					entry["cd"] = 0.75
					target.take_damage(16.0, "", node.global_position)
					MeshKit.beam(get_parent(), node.global_position + Vector3.UP * 2.0,
							target.global_position, "#7fe9ff", 0.12, 0.1)
			"laser":
				var zapped: bool = false
				for raider in raiders:
					if is_instance_valid(raider) and raider.global_position.distance_to(node.global_position) < 12.0:
						raider.take_damage(7.0, "lightning", node.global_position)
						zapped = true
				if zapped:
					entry["cd"] = 0.55
					MeshKit.burst(get_parent(), node.global_position + Vector3.UP * 4.0, "#c48cff", 11.0, 0.3)


func _nearest_raider(from: Vector3, max_distance: float) -> RiftEnemy:
	var best: RiftEnemy = null
	var best_distance: float = max_distance
	for raider in raiders:
		if not is_instance_valid(raider):
			continue
		var distance: float = raider.global_position.distance_to(from)
		if distance < best_distance:
			best_distance = distance
			best = raider
	return best


func _finish_wave() -> void:
	if wave >= MAX_WAVES:
		_victory()
		return
	between_waves = 3.2
	status_line = "WAVE %d CLEARED — NEXT WAVE IN 3s" % wave
	Game.toast_msg("WAVE %d CLEARED" % wave)
	Game.add_crystals(15)


func _victory() -> void:
	raid_active = false
	Audio.release_music_level("citadel")
	selected_card = ""
	var reward: int = 120 + wave * 20
	Game.add_crystals(reward)
	Game.missions_cleared += 1
	Game.save_state()
	Audio.play_voice("citadel_held")
	Game.toast_msg("CITADEL HELD — +%d CRYSTALS" % reward)
	status_line = "CITADEL SECURED · %d STRUCTURES" % cells.size()
	Game.set_objective("CITADEL SECURED — RETURN TO THE ARCHIPELAGO [Y]")


func _on_core_damaged(hp: float, hp_max: float) -> void:
	if core_sfx_timer <= 0.0:
		core_sfx_timer = 0.35
		Audio.play_sfx("core_hit", -11.0)
	if raid_active:
		status_line = "WAVE %d/5 · CORE %d%% · ENERGY %d" % [wave, int(hp / hp_max * 100.0), int(energy)]


func _on_core_destroyed() -> void:
	raid_active = false
	Audio.release_music_level("citadel")
	selected_card = ""
	for raider in raiders:
		if is_instance_valid(raider):
			raider.queue_free()
	raiders.clear()
	energy = 0.0
	Game.toast_msg("SKY CORE DOWN — RAID LOST, REBUILD AND RETRY")
	status_line = "CORE DESTROYED · TAP RAID TO TRY AGAIN"


func _exit_tree() -> void:
	Audio.release_music_level("citadel")


# --- cards ----------------------------------------------------------------

func _deploy_card(cell: Vector2i) -> void:
	if selected_card == "":
		Game.toast_msg("SELECT A CARD FIRST")
		return
	var cost: int = _card_cost(selected_card)
	if energy < float(cost):
		Audio.play_sfx("deny", -12.0)
		Game.toast_msg("NEED %d ENERGY" % cost)
		return
	energy -= float(cost)
	var center := _cell_center(cell)
	match selected_card:
		"drone":
			_spawn_ally(center, "drone")
		"mech":
			_spawn_ally(center, "mech")
		"orbital":
			MeshKit.beam(get_parent(), center + Vector3.UP * 40.0, center, "#ff9a5c", 1.6, 0.5)
			MeshKit.burst(get_parent(), center + Vector3.UP, "#ff9a5c", 12.0, 0.55)
			for raider in raiders.duplicate():
				if is_instance_valid(raider) and raider.global_position.distance_to(center) < 9.0:
					raider.take_damage(60.0, "fire", center)
	Audio.play_sfx("card", -8.0)
	Game.toast_msg("%s DEPLOYED" % selected_card.to_upper())


func _spawn_ally(at: Vector3, kind: String) -> void:
	var ally := AllyDrone.new()
	ally.kind = kind
	ally.position = at + Vector3.UP * (1.2 if kind == "drone" else 0.4)
	add_child(ally)
	var ring := MeshKit.cylinder(self, 2.0, 2.0, 0.1, at + Vector3.UP * 0.15, "#7cf5c8", 1.6)
	var tween := create_tween()
	tween.tween_property(ring, "scale", Vector3(2.4, 1.0, 2.4), 0.4)
	tween.tween_callback(ring.queue_free)


# --- base sharing ---------------------------------------------------------

func _share_base() -> void:
	var code: String = "VSKY-" + Game.export_base_code()
	DisplayServer.clipboard_set(code)
	Game.toast_msg("BASE CODE COPIED (%d CHARS) — PASTE IT ANYWHERE" % code.length())
	status_line = "BASE CODE COPIED TO CLIPBOARD"


func _load_base_code() -> void:
	var code: String = DisplayServer.clipboard_get()
	if code.strip_edges() == "":
		Game.toast_msg("CLIPBOARD EMPTY — COPY A BASE CODE FIRST")
		return
	if Game.import_base_code(code.strip_edges()):
		Game.toast_msg("BASE CODE LOADED")
	else:
		Game.toast_msg("INVALID BASE CODE")
