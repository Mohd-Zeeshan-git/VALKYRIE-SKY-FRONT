class_name Archipelago
extends Node3D

## Activity A — Open-Sky Archipelago.
## Procedural floating islands linked by energy rails, patrolled by rift raiders,
## guarded by three destructible rift anchors that spawn collapsing storms.

const ANCHOR_TOTAL := 3

var player: SkyHero
var anchors: Array = []
var island_defs: Array = []
var rng := RandomNumberGenerator.new()
var storm_active: bool = false
var storm_center: Vector3 = Vector3.ZERO
var storm_radius: float = 30.0
var storm_anchor: RiftAnchor = null
var storm_mesh: MeshInstance3D = null
var storm_tick: float = 0.0
var wind_front: WindFront
var bolt_light: OmniLight3D
var rain: GPUParticles3D
var rain_process: ParticleProcessMaterial
var splash: GPUParticles3D
var splash_process: ParticleProcessMaterial
const SCORCH_LIMIT := 8
var lightning_strikes: int = 0
var debris_chunks: Array = []
var critical_builds: Array = []
var _crit_time: float = 0.0
var _strike_cd: float = 0.0
var _was_crest: bool = false


func _ready() -> void:
	rng.seed = 0x5C1F2026
	Game.anchors_total = ANCHOR_TOTAL
	Game.anchors_done = mini(Game.anchors_done, ANCHOR_TOTAL)
	wind_front = WindFront.new()
	wind_front.name = "WindFront"
	add_child(wind_front)
	_build_archipelago()
	_spawn_player()
	_emit_objective()
	Game.anchors_changed.emit(Game.anchors_done, ANCHOR_TOTAL)


func _build_archipelago() -> void:
	MeshKit.island(self, Vector3.ZERO, 21.0, "#2d4d68", true, 1)
	island_defs.append({"pos": Vector3.ZERO, "radius": 21.0})
	_build_hub()

	for i in 8:
		var angle: float = TAU * float(i) / 8.0 + 0.16
		var distance: float = 66.0 + float(i % 3) * 19.0
		var pos := Vector3(cos(angle) * distance, sin(float(i) * 1.9) * 8.0 + 2.0, sin(angle) * distance)
		var radius: float = 13.0 + float(i % 4) * 2.4
		MeshKit.island(self, pos, radius, "#27455c", true, 100 + i)
		island_defs.append({"pos": pos, "radius": radius})
		_decorate_island(pos, radius, i)

	for index in [0, 2, 4, 6]:
		_rail_between(island_defs[0], island_defs[index + 1])

	_build_anchors()
	_build_rocks()


func _build_hub() -> void:
	var rift_portal := SkyPortal.new()
	rift_portal.mode = "rift"
	rift_portal.title = "RIFT RUN"
	rift_portal.color_hex = "#ffd166"
	rift_portal.position = Vector3(8.0, 0.5, 7.0)
	rift_portal.rotation_degrees.y = -35.0
	add_child(rift_portal)

	var rune_portal := SkyPortal.new()
	rune_portal.mode = "rune"
	rune_portal.title = "RUNE VAULT"
	rune_portal.color_hex = "#c48cff"
	rune_portal.position = Vector3(-8.5, 0.5, 6.0)
	rune_portal.rotation_degrees.y = 30.0
	add_child(rune_portal)

	var citadel_portal := SkyPortal.new()
	citadel_portal.mode = "citadel"
	citadel_portal.title = "SKY-CITADEL"
	citadel_portal.color_hex = "#7cf5c8"
	citadel_portal.position = Vector3(0.0, 0.5, -11.0)
	citadel_portal.rotation_degrees.y = 180.0
	add_child(citadel_portal)

	MeshKit.label3d(self, "VALKYRIE SKY-FRONT", Vector3(0, 7.0, -4.0), "#bfefff", 64)
	MeshKit.label3d(self, "H: CONTROLS", Vector3(0, 4.6, -4.0), "#8fb8d8", 30)


func _decorate_island(pos: Vector3, radius: float, index: int) -> void:
	var surface: float = pos.y + 0.5
	for p in 4:
		var angle: float = TAU * float(p) / 4.0 + float(index) * 0.6
		var r: float = radius * 0.62
		var base := Vector3(pos.x + cos(angle) * r, surface, pos.z + sin(angle) * r)
		MeshKit.solid_box(self, Vector3(1.4, 4.4, 1.4), base + Vector3.UP * 2.2, "#3a5f7a", 0.2)
		MeshKit.box(self, Vector3(1.9, 0.3, 1.9), base + Vector3.UP * 4.5, "#7fe9ff", 1.4)
	if index % 3 == 0:
		_temple(pos, radius)
	for c in 2:
		var angle: float = rng.randf() * TAU
		var r: float = radius * rng.randf_range(0.2, 0.68)
		_add_crystal(Vector3(pos.x + cos(angle) * r, surface + 1.3, pos.z + sin(angle) * r))
	var guard_count: int = 2 if index % 2 == 0 else 1
	for g in guard_count:
		var angle: float = rng.randf() * TAU
		var r: float = radius * 0.45
		_spawn_enemy(Vector3(pos.x + cos(angle) * r, surface + 1.6, pos.z + sin(angle) * r), index % 3)


func _temple(pos: Vector3, radius: float) -> void:
	var surface: float = pos.y + 0.5
	var center := Vector3(pos.x, surface, pos.z)
	for side in 3:
		var angle: float = TAU * float(side) / 3.0
		var wall_pos := center + Vector3(cos(angle), 0, sin(angle)) * radius * 0.42 + Vector3.UP * 2.0
		MeshKit.solid_box(self, Vector3(7.0, 4.0, 0.6), wall_pos, "#35506e", 0.15, Vector3(0, -rad_to_deg(angle), 0))
	MeshKit.box(self, Vector3(9.0, 0.6, 9.0), center + Vector3.UP * 4.2, "#22334a", 0.3)
	_add_crystal(center + Vector3.UP * 1.6)
	_add_crystal(center + Vector3(1.6, 1.6, 0.4))


func _rail_between(a: Dictionary, b: Dictionary) -> void:
	var a_pos: Vector3 = a["pos"]
	var b_pos: Vector3 = b["pos"]
	var flat := b_pos - a_pos
	flat.y = 0.0
	flat = flat.normalized()
	# The island walkable top is +0.5; keep the rail deck flush with it so the
	# bridges are walkable without jumping.
	var start: Vector3 = a_pos + flat * (float(a["radius"]) - 2.0) + Vector3.UP * 0.3
	var finish: Vector3 = b_pos - flat * (float(b["radius"]) - 2.0) + Vector3.UP * 0.3
	var length: float = start.distance_to(finish)
	var body := MeshKit.solid_box(self, Vector3(3.2, 0.5, length), (start + finish) * 0.5, "#2f6f8f", 0.25)
	body.look_at(finish, Vector3.UP)
	body.add_to_group("rails")
	body.set_meta("start", start)
	body.set_meta("finish", finish)
	MeshKit.box(body, Vector3(1.1, 0.1, length), Vector3(0, 0.33, 0), "#7fe9ff", 2.2)


func _build_anchors() -> void:
	var slots: Array = [1, 4, 7]
	for slot in slots:
		var pos: Vector3 = island_defs[slot]["pos"]
		var surface: float = pos.y + 0.5
		if Game.anchors_done >= ANCHOR_TOTAL:
			MeshKit.box(self, Vector3(5.0, 0.4, 5.0), Vector3(pos.x, surface, pos.z), "#3b2a55", 0.3)
			continue
		var anchor := RiftAnchor.new()
		anchor.position = Vector3(pos.x, surface, pos.z)
		add_child(anchor)
		anchors.append(anchor)
		anchor.destroyed.connect(_on_anchor_destroyed)
		for g in 2:
			var angle: float = TAU * float(g) / 2.0 + 0.4
			_spawn_enemy(Vector3(pos.x + cos(angle) * 6.0, surface + 1.6, pos.z + sin(angle) * 6.0), 2)


func _build_rocks() -> void:
	for i in 26:
		var angle: float = rng.randf() * TAU
		var distance: float = rng.randf_range(25.0, 165.0)
		var pos := Vector3(cos(angle) * distance, rng.randf_range(-26.0, 26.0), sin(angle) * distance)
		var size: float = rng.randf_range(1.2, 4.5)
		MeshKit.cylinder(self, size * 0.4, size, size * 1.6, pos, "#1d3247")


func _add_crystal(pos: Vector3) -> void:
	var pickup := CrystalPickup.new()
	pickup.position = pos
	pickup.amount = 12
	pickup.color_hex = "#7fe9ff"
	add_child(pickup)


func _spawn_enemy(pos: Vector3, variant: int) -> void:
	var elements: Array = ["fire", "ice", "lightning"]
	var enemy := RiftEnemy.new()
	enemy.setup(elements[variant % elements.size()], 55.0 + float(variant) * 14.0, variant == 2)
	enemy.position = pos
	add_child(enemy)


func _spawn_player() -> void:
	player = SkyHero.new()
	player.position = Vector3(0.0, 2.8, 0.0)
	add_child(player)


func _emit_objective() -> void:
	if Game.anchors_done >= ANCHOR_TOTAL:
		Game.set_objective("ARCHIPELAGO SECURED · SKY-CITADEL [T] · RIFT RUN [R] · RUNE VAULT [Z]")
	else:
		Game.set_objective("DESTROY RIFT ANCHORS %d/%d · GLIDE [SPACE] · GRAPPLE [F] · BUILD [B/V/C]" % [
			Game.anchors_done, ANCHOR_TOTAL])


# --- storm ---------------------------------------------------------------

func _process(delta: float) -> void:
	_update_debris(delta)
	_update_critical_builds(delta)
	_update_storm(delta)


func _update_storm(delta: float) -> void:
	if not storm_active:
		for anchor in anchors:
			if is_instance_valid(anchor) and anchor.active:
				if player != null and anchor.global_position.distance_to(player.global_position) < 26.0:
					_start_storm(anchor)
					break
		return
	if storm_anchor == null or not is_instance_valid(storm_anchor) or not storm_anchor.active:
		_end_storm()
		return
	storm_radius = maxf(8.0, storm_radius - delta * 0.55)
	storm_center = storm_anchor.global_position
	if storm_mesh != null:
		storm_mesh.position = storm_center + Vector3.UP * 13.0
		storm_mesh.scale = Vector3(storm_radius, 26.0, storm_radius)
	_tick_lightning(delta)
	_update_rain()
	_update_splash()
	if wind_front != null and player != null:
		Audio.set_storm_ambience(wind_front.strength_at(player.global_position) * 0.55)
	storm_tick -= delta
	if storm_tick <= 0.0:
		storm_tick = 0.6
		if player == null:
			return
		if player.global_position.distance_to(storm_center) > storm_radius:
			player.take_damage(5.0)
			Game.set_objective("RIFT STORM COLLAPSING — GET INSIDE THE RING")
		else:
			Game.set_objective("RIFT STORM %d m · DESTROY THE ANCHOR" % int(round(storm_radius)))


func _start_storm(anchor: RiftAnchor) -> void:
	if anchor == null or not is_instance_valid(anchor) or not anchor.active:
		return
	storm_active = true
	storm_anchor = anchor
	storm_center = anchor.global_position
	storm_radius = 30.0
	storm_tick = 0.0
	_ensure_storm_mesh()
	storm_mesh.visible = true
	_ensure_rain()
	rain.emitting = true
	_ensure_splash()
	splash.emitting = true
	if wind_front != null:
		wind_front.set_storm(true)
	Game.storm_changed.emit(true)
	Game.toast_msg("RIFT STORM RISING — STAY INSIDE THE RING")
	Game.set_objective("RIFT STORM 30 m · DESTROY THE ANCHOR")


func _end_storm() -> void:
	storm_active = false
	storm_anchor = null
	storm_radius = 30.0
	if storm_mesh != null:
		storm_mesh.visible = false
	if rain != null:
		rain.emitting = false
	if splash != null:
		splash.emitting = false
	Audio.set_storm_ambience(0.0)
	_was_crest = false
	_strike_cd = 0.0
	if wind_front != null:
		wind_front.set_storm(false)
	Game.storm_changed.emit(false)
	_emit_objective()


func _exit_tree() -> void:
	if storm_active:
		_end_storm()


## Lightning rides the crest: a strike fires when the gust front's peak sweeps
## over the storm, with a cooldown so it stays an accent rather than a strobe.
func _tick_lightning(delta: float) -> void:
	_strike_cd = maxf(0.0, _strike_cd - delta)
	if wind_front == null:
		return
	var crest: bool = wind_front.strength_at(storm_center) > 1.55
	var rising: bool = crest and not _was_crest
	_was_crest = crest
	if rising and _strike_cd <= 0.0:
		var strike: Dictionary = _strike_point()
		_strike_lightning(strike["position"], strike["normal"])


## Strikes land inside the collapsing ring, uniform by area, then drop onto the
## island underneath so bolts end on ground instead of at a fixed altitude.
## Samples over open sky are resampled; if none hit, the anchor's ground is used.
func _strike_point() -> Dictionary:
	for attempt in 6:
		var angle: float = rng.randf_range(0.0, TAU)
		var radius: float = sqrt(rng.randf()) * storm_radius
		var ground: Dictionary = _ground_hit(storm_center + Vector3(cos(angle) * radius, 0.0,
				sin(angle) * radius))
		if not ground.is_empty():
			return ground
	var anchor_ground: Dictionary = _ground_hit(storm_center)
	if not anchor_ground.is_empty():
		return anchor_ground
	return {"position": storm_center, "normal": Vector3.UP}


## Island surface under an XZ position as `{position, normal}`, or `{}` over sky.
func _ground_hit(xz: Vector3) -> Dictionary:
	var from: Vector3 = xz + Vector3.UP * 50.0
	var to: Vector3 = xz + Vector3.DOWN * 70.0
	# Step past hits that aren't ground (rails, portals, the anchor): a single
	# intersect_ray only reports the first body, which need not be the island.
	for attempt in 8:
		var query := PhysicsRayQueryParameters3D.create(from, to)
		query.collide_with_areas = false
		if storm_anchor != null and is_instance_valid(storm_anchor):
			query.exclude = [storm_anchor.get_rid()]
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return {}
		var collider: Object = hit["collider"]
		if collider is Node and _is_strike_surface(collider as Node):
			return {"position": hit["position"], "normal": hit["normal"]}
		from = (hit["position"] as Vector3) - Vector3.UP * 0.05
	return {}


## What a bolt can land on: islands plus anything built on them. The group may
## sit on the body or on an ancestor, so pocket pads and citadel cell roots work.
func _is_strike_surface(node: Node) -> bool:
	var walk: Node = node
	var depth: int = 0
	while walk != null and depth < 8:
		if walk.is_in_group("islands") or walk.is_in_group("structures"):
			return true
		walk = walk.get_parent()
		depth += 1
	return false


## Island surface height under an XZ position, or Vector3.INF over open sky.
func _ground_at(xz: Vector3) -> Vector3:
	var ground: Dictionary = _ground_hit(xz)
	return (ground["position"] as Vector3) if not ground.is_empty() else Vector3.INF


## One GPU particle system for the whole storm: a box above the hero emitting
## thin streaks. Amount and slant follow the gust front, and the node rides the
## player so the layer stays local without a second emitter per island.
func _ensure_rain() -> void:
	if rain != null:
		return
	rain = GPUParticles3D.new()
	rain.name = "Rain"
	rain.amount = 900
	rain.lifetime = 1.4
	rain.preprocess = 0.6
	rain.emitting = false
	rain.local_coords = false
	rain.visibility_aabb = AABB(Vector3(-40.0, -24.0, -40.0), Vector3(80.0, 48.0, 80.0))
	rain_process = ParticleProcessMaterial.new()
	rain_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	rain_process.emission_box_extents = Vector3(26.0, 2.0, 26.0)
	rain_process.direction = Vector3(0.0, -1.0, 0.0)
	rain_process.spread = 3.0
	rain_process.initial_velocity_min = 26.0
	rain_process.initial_velocity_max = 34.0
	rain_process.gravity = Vector3(0.0, -18.0, 0.0)
	rain_process.scale_min = 0.6
	rain_process.scale_max = 1.2
	rain.process_material = rain_process
	var streak := BoxMesh.new()
	streak.size = Vector3(0.022, 0.55, 0.022)
	var streak_mat := StandardMaterial3D.new()
	streak_mat.albedo_color = Color(0.72, 0.86, 1.0, 0.34)
	streak_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	streak_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	streak_mat.disable_receive_shadows = true
	streak.material = streak_mat
	rain.draw_pass_1 = streak
	add_child(rain)


## Rain density for a position: thin in the calm, full under the crest.
func rain_ratio_at(world_position: Vector3) -> float:
	if wind_front == null:
		return 0.25
	return clampf((wind_front.strength_at(world_position) - 0.7) / 1.2, 0.25, 1.0)


func _update_rain() -> void:
	if rain == null or player == null or not is_instance_valid(player):
		return
	rain.global_position = player.global_position + Vector3.UP * 14.0
	if wind_front == null:
		return
	rain.amount_ratio = rain_ratio_at(player.global_position)
	var wind: Vector3 = wind_front.direction
	rain_process.direction = Vector3(-wind.x * 0.35, -1.0, -wind.z * 0.35).normalized()


## Splash rings where the rain lands: a ground-hugging emitter under the hero,
## only while they are standing on something.
func _ensure_splash() -> void:
	if splash != null:
		return
	splash = GPUParticles3D.new()
	splash.name = "Splash"
	splash.amount = 260
	splash.lifetime = 0.32
	splash.preprocess = 0.2
	splash.emitting = false
	splash.local_coords = false
	splash.visibility_aabb = AABB(Vector3(-24.0, -4.0, -24.0), Vector3(48.0, 12.0, 48.0))
	splash_process = ParticleProcessMaterial.new()
	splash_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	splash_process.emission_box_extents = Vector3(15.0, 0.05, 15.0)
	splash_process.direction = Vector3(0.0, 1.0, 0.0)
	splash_process.spread = 55.0
	splash_process.initial_velocity_min = 1.0
	splash_process.initial_velocity_max = 2.4
	splash_process.gravity = Vector3(0.0, -7.0, 0.0)
	splash_process.scale_min = 0.5
	splash_process.scale_max = 1.1
	splash.process_material = splash_process
	var ring := TorusMesh.new()
	ring.inner_radius = 0.06
	ring.outer_radius = 0.12
	ring.rings = 8
	ring.ring_segments = 3
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(0.78, 0.9, 1.0, 0.42)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material = ring_mat
	splash.draw_pass_1 = ring
	add_child(splash)


func _update_splash() -> void:
	if splash == null or player == null or not is_instance_valid(player):
		return
	if not player.is_on_floor():
		splash.emitting = false
		return
	splash.emitting = true
	splash.global_position = Vector3(player.global_position.x, player.global_position.y + 0.08,
			player.global_position.z)
	splash.amount_ratio = rain_ratio_at(player.global_position) * 0.85


## A dark ring where the bolt struck, fading out over five seconds. Capped at
## eight concurrent marks so a long storm can't accumulate geometry.
func _scorch(at: Vector3, normal: Vector3 = Vector3.UP) -> void:
	var marks: Array = get_tree().get_nodes_in_group("scorch")
	if marks.size() >= SCORCH_LIMIT:
		for old in marks:
			if is_instance_valid(old):
				# Leave the group now: queue_free() is deferred, so the old mark would
				# otherwise still count as live and be picked again by the next strike.
				(old as Node).remove_from_group("scorch")
				(old as Node).queue_free()
				break
	var mark := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.55
	torus.outer_radius = 1.0
	torus.rings = 16
	torus.ring_segments = 4
	mark.mesh = torus
	var char_mat := StandardMaterial3D.new()
	char_mat.albedo_color = Color(0.11, 0.09, 0.07, 0.75)
	char_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	char_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	char_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mark.material_override = char_mat
	mark.top_level = true
	add_child(mark)
	var up: Vector3 = normal.normalized()
	if up.is_zero_approx():
		up = Vector3.UP
	var side: Vector3 = up.cross(Vector3.FORWARD)
	if side.length() < 0.01:
		side = up.cross(Vector3.RIGHT)
	side = side.normalized()
	mark.basis = Basis(side, up, side.cross(up))
	mark.global_position = at + up * 0.06
	mark.scale = Vector3(2.6, 1.0, 2.6)
	mark.add_to_group("scorch")
	var fade := mark.create_tween()
	fade.tween_property(mark, "transparency", 1.0, 5.0)
	fade.tween_callback(mark.queue_free)


## A strike is a weapon: raiders caught at the impact take elemental damage.
func _zap_raiders(at: Vector3) -> void:
	for node in get_tree().get_nodes_in_group("enemies"):
		if not (node is RiftEnemy) or not is_instance_valid(node):
			continue
		var raider := node as RiftEnemy
		if raider.global_position.distance_to(at) > 5.5:
			continue
		raider.take_damage(22.0, "lightning", at)


## A build is cover, not immunity: each nearby strike chips it and the third
## shatters it, leaving the player exposed if they were sheltering.
func _zap_structures(at: Vector3) -> void:
	for node in get_tree().get_nodes_in_group("fragile_builds"):
		if not (node is Node3D) or not is_instance_valid(node):
			continue
		var build := node as Node3D
		if build.global_position.distance_to(at) > 4.5:
			continue
		var hp: int = int(build.get_meta("build_hp", 3)) - 1
		build.set_meta("build_hp", hp)
		_tint_build(build, hp)
		_deform_build(build, hp)
		if hp == 1:
			critical_builds.append({"node": build, "mats": build.get_meta("build_glow_mats", [])})
		MeshKit.burst(self, build.global_position, "#8fd6ff", 2.2, 0.25)
		if hp > 0:
			Audio.play_sfx("chip", -11.0, _chip_pitch(hp))
			continue
		MeshKit.burst(self, build.global_position + Vector3.UP, "#ffcf6b", 4.0, 0.4)
		_spawn_build_debris(build)
		Audio.play_sfx("crumble", -9.0, rng.randf_range(0.9, 1.1))
		build.remove_from_group("structures")
		build.remove_from_group("fragile_builds")
		build.queue_free()


## Damage reads on the build itself: the mesh darkens toward ember red and its
## glow dies as hits land, so failing cover is visible before it shatters.
## Materials are duplicated per mesh — the kit caches them globally.
func _tint_build(build: Node3D, hp: int) -> void:
	var health: float = clampf(float(hp) / 3.0, 0.0, 1.0)
	var glow_mats: Array = []
	for child in build.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := child as MeshInstance3D
		var source: Material = mesh_instance.material_override
		if source == null:
			source = mesh_instance.get_active_material(0)
		var tinted: StandardMaterial3D
		if source is StandardMaterial3D:
			tinted = (source as StandardMaterial3D).duplicate()
		else:
			tinted = StandardMaterial3D.new()
		tinted.albedo_color = tinted.albedo_color.lerp(Color(0.45, 0.12, 0.08), 1.0 - health)
		tinted.albedo_color = tinted.albedo_color.darkened((1.0 - health) * 0.4)
		if tinted.emission_enabled:
			tinted.emission_energy_multiplier *= maxf(health, 0.2)
		if health <= 0.34:
			# Critical: warm ember glow that the pulse loop then breathes.
			tinted.emission_enabled = true
			tinted.emission = Color(1.0, 0.62, 0.35)
			glow_mats.append(tinted)
		mesh_instance.material_override = tinted
	build.set_meta("build_glow_mats", glow_mats)


## One hit from failing, a build's glow breathes so the last strike is telegraphed
## before it arrives.
func _update_critical_builds(delta: float) -> void:
	_crit_time += delta
	if critical_builds.is_empty():
		return
	var pulse: float = 2.6 + sin(_crit_time * 9.0) * 1.9
	for entry in critical_builds.duplicate():
		# Read untyped: a freed node can't be assigned to a typed variable, and that
		# error would abort this loop before the stale entry is pruned.
		var raw: Variant = entry["node"]
		if raw == null or not is_instance_valid(raw):
			critical_builds.erase(entry)
			continue
		var build := raw as Node3D
		if int(build.get_meta("build_hp", 0)) > 1:
			critical_builds.erase(entry)
			continue
		for mat in entry["mats"]:
			if mat is StandardMaterial3D:
				(mat as StandardMaterial3D).emission_energy_multiplier = pulse


## Hits knock a build out of true: each panel leans from its base transform and
## loses height, so failing cover reads structurally, not only by colour.
func _deform_build(build: Node3D, hp: int) -> void:
	var meshes: Array = build.find_children("*", "MeshInstance3D", true, false)
	if not build.has_meta("build_base"):
		var bases: Array = []
		for piece in meshes:
			bases.append((piece as Node3D).transform)
		build.set_meta("build_base", bases)
	var bases: Array = build.get_meta("build_base")
	var damage: float = clampf(1.0 - float(hp) / 3.0, 0.0, 1.0)
	for i in mini(meshes.size(), bases.size()):
		var mesh_node := meshes[i] as MeshInstance3D
		var base_xform: Transform3D = bases[i]
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var basis: Basis = base_xform.basis.rotated(Vector3.BACK, deg_to_rad(7.0) * damage * side)
		basis = basis.scaled_local(Vector3(1.0, 1.0 - damage * 0.1, 1.0))
		var offset: Vector3 = base_xform.origin + Vector3(side * damage * 0.06,
				-damage * 0.1 * (1.0 + float(i % 3)), 0.0)
		mesh_node.transform = Transform3D(basis, offset)


## A destroyed build breaks into tumbling chunks instead of vanishing: each is a
## mesh with its own gravity, spin and fade, so the hit reads as collapse.
func _spawn_build_debris(build: Node3D) -> void:
	var origin: Vector3 = build.global_position
	for i in 5:
		var chunk := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(rng.randf_range(0.4, 0.9), rng.randf_range(0.25, 0.5),
				rng.randf_range(0.4, 0.8))
		chunk.mesh = box
		var chunk_mat := StandardMaterial3D.new()
		chunk_mat.albedo_color = Color("#59c8ff") if i % 2 == 0 else Color("#ffcf6b")
		chunk_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		chunk.material_override = chunk_mat
		chunk.add_to_group("build_debris")
		add_child(chunk)
		chunk.global_position = origin + Vector3(rng.randf_range(-0.7, 0.7),
				rng.randf_range(0.3, 1.6), rng.randf_range(-0.7, 0.7))
		debris_chunks.append({
			"node": chunk,
			"velocity": Vector3(rng.randf_range(-4.0, 4.0), rng.randf_range(2.0, 5.0),
					rng.randf_range(-4.0, 4.0)),
			"spin": Vector3(rng.randf_range(-6.0, 6.0), rng.randf_range(-6.0, 6.0),
					rng.randf_range(-6.0, 6.0)),
			"life": 1.6,
		})


func _update_debris(delta: float) -> void:
	for entry in debris_chunks.duplicate():
		var node: MeshInstance3D = entry["node"]
		if not is_instance_valid(node):
			debris_chunks.erase(entry)
			continue
		var life: float = float(entry["life"]) - delta
		entry["life"] = life
		var velocity: Vector3 = entry["velocity"]
		velocity.y -= 14.0 * delta
		entry["velocity"] = velocity
		node.global_position += velocity * delta
		node.rotation += (entry["spin"] as Vector3) * delta
		if life < 0.6:
			node.transparency = clampf(1.0 - life / 0.6, 0.0, 1.0)
		if life <= 0.0:
			debris_chunks.erase(entry)
			node.queue_free()


## A build about to fail cracks higher: pitch rises as its HP drops, so the
## third strike sounds imminent rather than identical to the first.
func _chip_pitch(hp: int) -> float:
	return 1.28 - 0.11 * float(clampi(hp, 1, 3)) + rng.randf_range(-0.03, 0.03)


func _ensure_bolt_light() -> void:
	if bolt_light != null:
		return
	bolt_light = OmniLight3D.new()
	bolt_light.light_energy = 0.0
	bolt_light.omni_range = 90.0
	bolt_light.light_color = Color("#cfe6ff")
	bolt_light.shadow_enabled = false
	add_child(bolt_light)


func _strike_lightning(at: Vector3, normal: Vector3 = Vector3.UP) -> void:
	_strike_cd = 2.2
	lightning_strikes += 1
	_ensure_bolt_light()
	bolt_light.global_position = at + Vector3.UP * 20.0
	bolt_light.light_energy = 9.0
	var flash := create_tween()
	flash.tween_property(bolt_light, "light_energy", 1.5, 0.08)
	flash.tween_property(bolt_light, "light_energy", 7.0, 0.06)
	flash.tween_property(bolt_light, "light_energy", 0.0, 0.35)
	var point: Vector3 = at + Vector3.UP * 34.0
	for i in 6:
		var next: Vector3 = at + Vector3.UP * (34.0 - 6.0 * float(i + 1)) + Vector3(
				rng.randf_range(-3.0, 3.0), 0.0, rng.randf_range(-3.0, 3.0))
		MeshKit.beam(self, point, next, "#dcefff", 0.35, 0.1)
		point = next
	MeshKit.burst(self, at + Vector3.UP * 0.3, "#cfe6ff", 3.5, 0.3)
	_scorch(at, normal)
	_zap_raiders(at)
	_zap_structures(at)
	var listener: Vector3 = storm_center
	if player != null and is_instance_valid(player):
		listener = player.global_position
	Audio.play_thunder(at.distance_to(listener))


func _ensure_storm_mesh() -> void:
	if storm_mesh != null:
		return
	storm_mesh = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 1.0
	cyl.radial_segments = 44
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	storm_mesh.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.3, 0.42, 0.17)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = Color("#ff4d6d")
	mat.emission_energy_multiplier = 0.9
	storm_mesh.material_override = mat
	add_child(storm_mesh)


# --- objectives ----------------------------------------------------------

func _on_anchor_destroyed(anchor: RiftAnchor) -> void:
	if anchor == storm_anchor:
		_end_storm()
	Game.anchors_done = mini(Game.anchors_done + 1, ANCHOR_TOTAL)
	Game.anchors_changed.emit(Game.anchors_done, ANCHOR_TOTAL)
	Game.save_state()
	if Game.anchors_done >= ANCHOR_TOTAL:
		Game.missions_cleared += 1
		Game.add_crystals(150)
		Game.toast_msg("ARCHIPELAGO SECURED — CITADEL RAID UNLOCKED (+150)")
		Game.save_state()
	_emit_objective()
