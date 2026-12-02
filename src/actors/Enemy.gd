class_name RiftEnemy
extends CharacterBody3D

## Flying rift raider. Chases whatever target it is given, applies its element
## on contact, and reacts when a second element lands on it.

signal died(enemy: RiftEnemy)

var hp: float = 60.0
var hp_max: float = 60.0
var speed: float = 3.6
var damage: float = 9.0
var ranged: bool = false
var crystals_reward: int = 7
var element: String = "physical"
var target: Node3D = null
var target_override: Node3D = null
var hover_height: float = 1.5
var leash_center: Vector3 = Vector3.ZERO
var freeze_timer: float = 0.0
var slow_timer: float = 0.0
var attack_cd: float = 0.0
var dead: bool = false
var reach: float = 2.6
var elements: Dictionary = {}

var rig: Node3D
var core_mesh: MeshInstance3D
var eye_mesh: MeshInstance3D
var jaw: Node3D
var fin_l: Node3D
var fin_r: Node3D
var tail: Node3D
var orbit_a: Node3D
var orbit_b: Node3D
var base_color: String = "#ff5f7e"
var _orbit_time: float = 0.0
var _hit_pulse: float = 0.0
var _bank: float = 0.0
var _bank_vel: float = 0.0
var _windup: float = 0.0
var _wash_clock: float = 0.0
var _windup_kind: String = ""
var _windup_target: Node3D = null
var _dying: bool = false
var _death_time: float = 0.0
var _tell_time: float = 0.0
var _tell_mat: StandardMaterial3D
var tell_ring: MeshInstance3D
var _tell_ring_mat: StandardMaterial3D
var _ring_fade: float = 0.0

## Seconds of wind-up before a strike lands. Enemies are allowed a longer
## anticipation than the player, because for them it is a warning, not lag.
const WINDUP_TIME := 0.32
## Ground wash: raiders skim the deck instead of walking, so their slipstream
## kicks dust off whatever surface they pass low over. Speed-gated and timed, so
## a hovering raider marks the deck its wake crosses rather than the air around
## it, and kept on its own node budget so a raid cannot evict the hero's dust.
const WASH_SPEED := 4.0
const WASH_INTERVAL := 0.24
const WASH_COLOR := "#ffd6e4"
const WASH_BUDGET := 12


func setup(enemy_element: String, health: float, is_ranged: bool) -> void:
	element = enemy_element
	hp_max = health
	hp = health
	ranged = is_ranged


func _ready() -> void:
	add_to_group("enemies")
	leash_center = global_position
	_build_visuals()


func _build_visuals() -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.2, 1.2, 1.2)
	shape.shape = box
	add_child(shape)

	rig = Node3D.new()
	add_child(rig)
	core_mesh = MeshKit.box(rig, Vector3(1.0, 0.66, 0.8), Vector3.ZERO, base_color)
	# Layered carapace: dorsal plate, belly plate and jaw.
	MeshKit.box(rig, Vector3(0.8, 0.16, 0.62), Vector3(0, 0.38, 0.02), "#2a3350")
	MeshKit.box(rig, Vector3(0.62, 0.12, 0.5), Vector3(0, -0.36, 0.0), "#2a3350")
	# Four stepped ridge plates and two swept shoulder blades, so the shell reads
	# as segmented armour instead of one smooth crate.
	for i in 4:
		var ridge := MeshKit.box(rig, Vector3(0.66 - 0.1 * float(i), 0.11, 0.17),
				Vector3(0, 0.44 - 0.015 * float(i), -0.24 + 0.19 * float(i)), "#3a4a6a")
		ridge.rotation_degrees = Vector3(-9, 0, 0)
	for side in [-1.0, 1.0]:
		var blade := MeshKit.box(rig, Vector3(0.56, 0.05, 0.26),
				Vector3(0.5 * side, 0.12, 0.22), "#8fb6dd", 0.5)
		blade.rotation_degrees = Vector3(6, 0, 17.0 * side)
		# Exhaust port throwing a little element glow under each tail fin.
		MeshKit.box(rig, Vector3(0.16, 0.1, 0.1), Vector3(0.3 * side, -0.12, 0.34),
				"#7fe9ff", 1.8)
	# The jaw, fins and tail are their own joints so the rig can open up before a
	# strike, flare on the wind-up and settle afterwards.
	jaw = Node3D.new()
	jaw.position = Vector3(0, -0.2, -0.3)
	rig.add_child(jaw)
	MeshKit.box(jaw, Vector3(0.5, 0.16, 0.3), Vector3(0, 0, -0.12), "#1b2238")
	# A row of teeth on the jaw, so the wind-up opens a mouth rather than a hinge.
	for i in 4:
		var tooth := MeshKit.box(jaw, Vector3(0.055, 0.1, 0.05),
				Vector3(-0.17 + 0.113 * float(i), -0.08, -0.21), "#e8eefc")
		tooth.rotation_degrees = Vector3(16, 0, 0)
	MeshKit.box(jaw, Vector3(0.42, 0.05, 0.06), Vector3(0, 0.02, -0.24), "#e8eefc", 0.8)
	eye_mesh = MeshKit.sphere(rig, 0.2, Vector3(0, 0.08, -0.42), "#ffe9a8", 2.2)
	for side in [-1.0, 1.0]:
		var fin_pivot := Node3D.new()
		fin_pivot.position = Vector3(0.42 * side, 0.18, 0.1)
		rig.add_child(fin_pivot)
		var fin := MeshKit.box(fin_pivot, Vector3(0.46, 0.08, 0.3), Vector3(0.24 * side, 0, 0),
				"#2a3350")
		fin.rotation_degrees = Vector3(0, 0, -18.0 * side)
		fin_pivot.rotation.z = -0.12 * side
		if side > 0.0:
			fin_l = fin_pivot
		else:
			fin_r = fin_pivot
		var horn := MeshKit.cylinder(rig, 0.0, 0.07, 0.34, Vector3(0.26 * side, 0.5, -0.2),
				"#3a4a6a")
		horn.rotation_degrees = Vector3(-16, 0, 0)
	tail = MeshKit.cylinder(rig, 0.0, 0.14, 0.3, Vector3(0, 0, 0.5), base_color, 1.4)
	tail.rotation_degrees = Vector3(90, 0, 0)
	# Two counter-rotating element motes so a raider's affinity reads in 3D.
	orbit_a = _orbit(rig, 0.72, 0.09)
	orbit_b = _orbit(rig, 0.95, 0.06)
	if element != "physical":
		var tint := HeroDefs.element_color(element)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = tint
		mat.emission_enabled = true
		mat.emission = tint
		mat.emission_energy_multiplier = 0.6
		core_mesh.material_override = mat


func _orbit(parent: Node, radius: float, size: float) -> Node3D:
	var pivot := Node3D.new()
	parent.add_child(pivot)
	var tint: Color = HeroDefs.element_color(element) if element != "physical" else Color(base_color)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.emission_enabled = true
	mat.emission = tint
	mat.emission_energy_multiplier = 1.8
	for i in 2:
		var angle: float = PI * float(i)
		var mote := MeshKit.sphere(pivot, size, Vector3(cos(angle) * radius, 0, sin(angle) * radius),
				"#ffffff")
		mote.material_override = mat
	return pivot


## Visible part count of the raider rig, for tests and metering.
func mesh_count() -> int:
	return rig.get_child_count() if rig != null else 0


func _process(delta: float) -> void:
	if _dying:
		_animate_death(delta)
		return
	if dead or rig == null:
		return
	_orbit_time += delta
	if orbit_a != null:
		orbit_a.rotation.y = _orbit_time * 2.1
		orbit_a.rotation.x = sin(_orbit_time * 0.8) * 0.4
	if orbit_b != null:
		orbit_b.rotation.y = -_orbit_time * 1.6
		orbit_b.rotation.z = cos(_orbit_time * 0.9) * 0.45
	# Bank into lateral drift as a damped spring, so a direction change rolls into
	# the turn and settles instead of snapping to a new angle.
	var lateral: float = velocity.dot(rig.global_transform.basis.x)
	_bank_vel += (clampf(-lateral * 0.06, -0.5, 0.5) - _bank) * 120.0 * delta
	_bank_vel *= exp(-11.0 * delta)
	_bank += _bank_vel * delta
	rig.rotation.z = _bank
	# Nose down into a dive and up when climbing, so its flight follows an arc.
	rig.rotation.x = lerpf(rig.rotation.x, clampf(velocity.y * 0.05, -0.3, 0.3),
			minf(1.0, delta * 5.0))
	# Hit squash keeps its volume: y compresses, x and z spread by the inverse
	# square root rather than the rig simply scaling down.
	_hit_pulse = maxf(0.0, _hit_pulse - delta * 5.0)
	var squash: float = 1.0 - _hit_pulse * 0.14
	var spread: float = 1.0 / sqrt(squash)
	rig.scale = Vector3(spread, squash, spread)
	# Wind-up: the jaw opens and the fins flare before a strike lands, so the
	# attack reads a third of a second early instead of arriving unannounced.
	var charge: float = 0.0
	if _windup > 0.0:
		# Fast out, slow in: the jaw and fins are mostly open by the first third
		# of the tell, then ease to full extension, so the warning reads early
		# rather than peaking exactly as the hit lands.
		var t: float = clampf(_windup / WINDUP_TIME, 0.0, 1.0)
		charge = 1.0 - t * t
	if jaw != null:
		jaw.rotation.x = lerpf(jaw.rotation.x, -charge * 0.55, minf(1.0, delta * 14.0))
	if fin_l != null:
		fin_l.rotation.z = lerpf(fin_l.rotation.z, -0.12 - charge * 0.5, minf(1.0, delta * 12.0))
	if fin_r != null:
		fin_r.rotation.z = lerpf(fin_r.rotation.z, 0.12 + charge * 0.5, minf(1.0, delta * 12.0))
	if tail != null:
		tail.rotation.z = sin(_orbit_time * 2.4) * 0.12
	_tick_ground_wash(delta)
	_update_low_health(delta)


## The low dust a raider drags off the deck as it skims it, sized by how fast it
## is travelling and tinted by the surface below. This is the raider's side of
## the hero's footfalls: the deck reacts to something moving low over it, even
## though a raider has no feet to plant.
func _tick_ground_wash(delta: float) -> void:
	_wash_clock = maxf(0.0, _wash_clock - delta)
	if _wash_clock > 0.0:
		return
	var flat: float = Vector2(velocity.x, velocity.z).length()
	if flat < WASH_SPEED:
		return
	# Reset the timer before looking for a deck, so a raider crossing open sky
	# raycasts once per interval instead of every frame. Finding nothing is a
	# valid answer for this tick, not a reason to re-ask next frame.
	_wash_clock = WASH_INTERVAL
	var deck: Dictionary = _deck_below()
	if deck.is_empty():
		return
	var push: float = clampf(flat / 14.0, 0.0, 1.0)
	MeshKit.dust(get_parent(), (deck["position"] as Vector3) + Vector3.UP * 0.02,
			MeshKit.surface_dust(deck["collider"], WASH_COLOR), 0.22 + push * 0.5,
			Vector3(velocity.x, 0.0, velocity.z), "raider_wash", WASH_BUDGET)


## The walkable surface under the raider, stepping past rails and props the same
## way the wounded ring does. Empty over open sky.
func _deck_below() -> Dictionary:
	var from: Vector3 = global_position
	var to: Vector3 = global_position + Vector3.DOWN * 4.0
	for attempt in 4:
		var query := PhysicsRayQueryParameters3D.create(from, to)
		query.collide_with_areas = false
		query.exclude = [get_rid()]
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return {}
		var collider: Object = hit["collider"]
		if collider is Node and ((collider as Node).is_in_group("islands")
				or (collider as Node).is_in_group("structures")
				or (collider as Node).is_in_group("rails")):
			return hit
		from = (hit["position"] as Vector3) - Vector3.UP * 0.05
		to = from + Vector3.DOWN * 4.0
	return {}


## Death: the wreck keeps tumbling out of the sky for a beat, shrinking into its
## own burst, so a kill has follow-through instead of the model vanishing.
func _animate_death(delta: float) -> void:
	_death_time += delta
	rig.rotation.x += delta * 6.0
	rig.rotation.z += delta * 4.0
	rig.position.y -= delta * (1.6 + _death_time * 7.0)
	rig.scale = rig.scale.lerp(Vector3(0.15, 0.15, 0.15), minf(1.0, delta * 4.0))
	if _death_time > 0.55:
		queue_free()


## Wounded raiders advertise it: below 30% health the core breathes a red ember
## glow, so the player can pick which enemy is about to die.
func _update_low_health(delta: float) -> void:
	_tell_time += delta
	var wounded: bool = hp_max > 0.0 and hp / hp_max <= 0.3
	if wounded and tell_ring == null:
		_ensure_tell_ring()
	if wounded and tell_ring != null:
		var beat: float = 0.5 + 0.5 * sin(_tell_time * 8.0)
		# Fade rather than hover: over open sky there is nothing to sit on.
		var grounded: bool = _project_tell_ring()
		_ring_fade = move_toward(_ring_fade, 1.0 if grounded else 0.0, delta * 3.5)
		tell_ring.visible = _ring_fade > 0.01
		tell_ring.scale = Vector3(1.0 + beat * 0.35, 1.0, 1.0 + beat * 0.35)
		_tell_ring_mat.albedo_color.a = (0.25 + beat * 0.45) * _ring_fade
	elif tell_ring != null:
		_ring_fade = 0.0
		tell_ring.visible = false
	if not wounded or core_mesh == null:
		return
	var current: Material = core_mesh.material_override
	if _tell_mat == null or current != _tell_mat:
		# Duplicate first: physical raiders share a cached kit material.
		var source: StandardMaterial3D = null
		if current is StandardMaterial3D:
			source = (current as StandardMaterial3D).duplicate() as StandardMaterial3D
		else:
			source = StandardMaterial3D.new()
		_tell_mat = source
		_tell_mat.emission_enabled = true
		_tell_mat.emission = _tell_color()
		core_mesh.material_override = _tell_mat
	_tell_mat.emission_energy_multiplier = 1.8 + sin(_tell_time * 8.0) * 0.9


## Sit the ring on whatever is below the raider instead of a fixed offset, so it
## lies on islands and citadel deck rather than hovering over dips or the void.
func _project_tell_ring() -> bool:
	var from: Vector3 = global_position + Vector3.UP * 2.0
	var to: Vector3 = global_position + Vector3.DOWN * 14.0
	# Skip props and rails: step down until something walkable is hit.
	for attempt in 6:
		var query := PhysicsRayQueryParameters3D.create(from, to)
		query.collide_with_areas = false
		query.exclude = [get_rid()]
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return false
		var collider: Object = hit["collider"]
		if collider is Node and ((collider as Node).is_in_group("islands")
				or (collider as Node).is_in_group("structures")):
			tell_ring.global_position = (hit["position"] as Vector3) + Vector3.UP * 0.06
			tell_ring.global_rotation = Vector3.ZERO
			return true
		from = (hit["position"] as Vector3) - Vector3.UP * 0.05
	return false


## A flat ring under a wounded raider, breathing in size and alpha.
func _ensure_tell_ring() -> void:
	tell_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.85
	torus.outer_radius = 1.0
	torus.rings = 20
	torus.ring_segments = 4
	tell_ring.mesh = torus
	_tell_ring_mat = StandardMaterial3D.new()
	_tell_ring_mat.albedo_color = Color(1.0, 0.92, 0.7, 0.5)
	_tell_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_tell_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tell_ring.material_override = _tell_ring_mat
	tell_ring.position = Vector3(0.0, -1.4, 0.0)
	tell_ring.visible = false
	add_child(tell_ring)


## The low-health tell is chosen to sit opposite the raider's element, so a
## wounded fire raider pulses cyan rather than red-on-red.
func _tell_color() -> Color:
	match element:
		"fire":
			return Color("#4fd8ff")
		"ice":
			return Color("#ff8a3c")
		"lightning":
			return Color("#ff4fd8")
		"physical":
			return Color("#7cff6b")
	var base: Color = HeroDefs.element_color(element)
	return Color(1.0 - base.r, 1.0 - base.g, 1.0 - base.b)


func _physics_process(delta: float) -> void:
	if dead:
		return
	attack_cd = maxf(0.0, attack_cd - delta)
	freeze_timer = maxf(0.0, freeze_timer - delta)
	slow_timer = maxf(0.0, slow_timer - delta)
	_tick_elements(delta)
	# Resolve any committed wind-up before anything else: once a raider has
	# telegraphed a strike, that strike lands on schedule even if it loses sight
	# of the target mid-swing.
	_tick_windup(delta)

	var current_target: Node3D = target_override
	if current_target == null or not is_instance_valid(current_target):
		current_target = null
		var player := get_tree().get_first_node_in_group("player") as Node3D
		# Leash: only engage a hero who comes near this raider's post.
		if player != null and player.global_position.distance_to(leash_center) < 34.0:
			current_target = player
	if current_target == null:
		_idle_hover(delta)
		return
	if current_target.has_method("get") and current_target.get("dead") == true:
		return
	var goal: Vector3 = current_target.global_position + Vector3.UP * hover_height
	var to_goal: Vector3 = goal - global_position
	var distance: float = to_goal.length()
	var move_speed: float = speed
	if freeze_timer > 0.0:
		move_speed = 0.0
	elif slow_timer > 0.0:
		move_speed *= 0.45

	var desired := Vector3.ZERO
	if distance > reach and move_speed > 0.0:
		desired = to_goal.normalized() * move_speed
	elif ranged and distance < 30.0 and distance > 5.0 and move_speed > 0.0:
		# Snipers keep their distance.
		desired = -to_goal.normalized() * move_speed * 0.7
	velocity = velocity.lerp(desired, 6.0 * delta)
	move_and_slide()

	if desired.length() > 0.1:
		rig.rotation.y = lerp_angle(rig.rotation.y, atan2(-desired.x, -desired.z), 6.0 * delta)
	rig.rotation.y += delta * 0.6
	rig.position.y = sin(Time.get_ticks_msec() * 0.003 + leash_center.x) * 0.12

	if attack_cd <= 0.0 and freeze_timer <= 0.0:
		if ranged and distance < 28.0 and distance > 3.0:
			_attack_ranged(current_target, distance)
		elif distance <= reach + 0.6:
			_attack_melee(current_target)


func _idle_hover(delta: float) -> void:
	var to_home: Vector3 = (leash_center + Vector3.UP * hover_height) - global_position
	if to_home.length() > 1.5:
		velocity = velocity.lerp(to_home.normalized() * speed * 0.55, 4.0 * delta)
	else:
		velocity = velocity.lerp(Vector3.ZERO, 4.0 * delta)
	move_and_slide()
	rig.rotation.y += delta * 0.45
	rig.position.y = sin(Time.get_ticks_msec() * 0.002 + leash_center.z) * 0.14


## Both attacks are telegraphed: the raider commits to a wind-up here and the
## strike lands in `_tick_windup` when it completes, which is also when the jaw
## is fully open. `attack_cd` already carries the wind-up, so the cadence holds.
func _attack_melee(current_target: Node3D) -> void:
	attack_cd = 1.15 + WINDUP_TIME
	_windup = WINDUP_TIME
	_windup_kind = "melee"
	_windup_target = current_target


func _attack_ranged(current_target: Node3D, distance: float) -> void:
	attack_cd = 1.9 + WINDUP_TIME
	_windup = WINDUP_TIME
	_windup_kind = "ranged"
	_windup_target = current_target


func _tick_windup(delta: float) -> void:
	if _windup <= 0.0:
		return
	_windup = maxf(0.0, _windup - delta)
	if _windup > 0.0:
		return
	var victim: Node3D = _windup_target
	var kind: String = _windup_kind
	_windup_target = null
	_windup_kind = ""
	if victim == null or not is_instance_valid(victim) or dead:
		return
	if victim.has_method("get") and victim.get("dead") == true:
		return
	var distance: float = victim.global_position.distance_to(global_position)
	if kind == "melee" and distance <= reach + 1.6:
		if victim.has_method("take_damage"):
			victim.take_damage(damage, element, global_position)
		MeshKit.beam(get_parent(), global_position, victim.global_position + Vector3.UP, base_color, 0.12, 0.12)
	elif kind == "ranged" and distance < 30.0:
		if victim.has_method("take_damage"):
			victim.take_damage(damage * 0.7, element, global_position)
		MeshKit.beam(get_parent(), global_position, victim.global_position + Vector3.UP, base_color, 0.09, 0.16)


func _tick_elements(delta: float) -> void:
	var expired: Array = []
	for key in elements.keys():
		elements[key] = float(elements[key]) - delta
		if float(elements[key]) <= 0.0:
			expired.append(key)
	for key in expired:
		elements.erase(key)


## Returns the reaction dictionary that fired (or {}). Public so the HUD and
## ability code can surface combo names.
func apply_element(incoming: String) -> Dictionary:
	if incoming == "" or incoming == "physical":
		return {}
	var reaction: Dictionary = {}
	for key in elements.keys():
		if key != incoming and float(elements[key]) > 0.0:
			reaction = HeroDefs.reaction(key, incoming)
			break
	if reaction.is_empty():
		elements[incoming] = 2.6
		return {}
	elements.clear()
	var burst_color: String = reaction["color"]
	var radius: float = reaction["radius"]
	MeshKit.burst(get_parent(), global_position, burst_color, radius, 0.45)
	MeshKit.float_label(get_parent(), reaction["name"], global_position + Vector3.UP * 2.0, burst_color, 56, 0.95)
	Audio.play_sfx("reaction", -7.0)
	var bonus: float = float(reaction["mult"]) * 8.0
	hp -= bonus
	if reaction["chain"]:
		for other in get_tree().get_nodes_in_group("enemies"):
			if other != self and other is Node3D and (other.global_position as Vector3).distance_to(global_position) < radius:
				if other.has_method("take_damage"):
					other.take_damage(10.0, "", global_position)
	if reaction["name"] == "CRUSH" or reaction["name"] == "COLLAPSE" or reaction["name"] == "SHATTER":
		freeze_timer = maxf(freeze_timer, 1.2)
	if hp <= 0.0:
		die()
	return reaction


func freeze(seconds: float) -> void:
	freeze_timer = maxf(freeze_timer, seconds)
	elements["ice"] = maxf(float(elements.get("ice", 0.0)), seconds)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#bfefff")
	mat.emission_enabled = true
	mat.emission = Color("#7fdcff")
	mat.emission_energy_multiplier = 0.8
	if is_instance_valid(core_mesh):
		core_mesh.material_override = mat


func take_damage(amount: float, incoming_element: String = "", from: Vector3 = Vector3.ZERO) -> void:
	if dead:
		return
	apply_element(incoming_element)
	if dead:
		return
	hp -= amount
	_hit_pulse = 1.0
	if from != Vector3.ZERO:
		MeshKit.impact(get_parent(), global_position, base_color,
				(global_position - from).normalized(), 4, 0.8)
	MeshKit.float_label(get_parent(), str(int(round(amount))), global_position + Vector3.UP * 1.6, "#ffffff", 30)
	var tween := create_tween()
	if core_mesh != null and core_mesh.material_override is StandardMaterial3D:
		var mat: StandardMaterial3D = core_mesh.material_override
		var original: Color = mat.albedo_color
		tween.tween_property(mat, "albedo_color", Color(1, 1, 1), 0.04)
		tween.tween_property(mat, "albedo_color", original, 0.14)
	if hp <= 0.0:
		die()


func die() -> void:
	if dead:
		return
	dead = true
	_dying = true
	_death_time = 0.0
	_windup = 0.0
	remove_from_group("enemies")
	# Stop colliding immediately: the wreck is a visual, not an obstacle.
	collision_layer = 0
	collision_mask = 0
	set_physics_process(false)
	MeshKit.burst(get_parent(), global_position, base_color, 3.0, 0.4)
	MeshKit.ring(get_parent(), global_position, base_color, 3.2, 0.4)
	# A wreck that comes down onto a deck scrapes it, sized by how fast the raider
	# was still travelling and tinted by the surface it hit; over open sky there
	# is nothing to mark.
	var deck: Dictionary = _deck_below()
	if not deck.is_empty():
		MeshKit.scuff(get_parent(), (deck["position"] as Vector3) + Vector3.UP * 0.02,
				clampf(0.4 + Vector2(velocity.x, velocity.z).length() / 16.0, 0.4, 1.1),
				MeshKit.surface_dust(deck["collider"], WASH_COLOR),
				Vector3(velocity.x, 0.0, velocity.z))
	Audio.play_sfx("kill", -9.0)
	Game.add_crystals(crystals_reward)
	died.emit(self)
