class_name SkyHero
extends CharacterBody3D

## Third-person squad controller: sprint, jump/glide, grapple, hitscan combat,
## mid-fight hero swapping and instant pocket-building.

const GRAVITY := 24.0
const JUMP_SPEED := 8.4
const GLIDE_FALL := 2.6
const MAX_FALL := 38.0
const GRAPPLE_RANGE := 55.0
const GRAPPLE_SPEED := 26.0
const BUILD_COSTS := {"wall": 5, "ramp": 6, "pad": 4}
const MAX_BUILDS := 10
const HEALTH_TELL_RATIO := 0.3
## Deck dust and scuffs stay neutral, so they read as the ground being hit rather
## than as the hero's element.
const DUST_COLOR := "#cfd9ea"
## An arrival faster than this scrapes the deck; a softer one just settles.
const SCUFF_SPEED := 6.0
## Heartbeat spacing: slow as health crosses the threshold, fast near death.
const HEART_SLOW := 1.15
const HEART_FAST := 0.46

var hero_index: int = 0
var hp: float = 100.0
var hp_max: float = 100.0
var shield: float = 55.0
var shield_max: float = 55.0
var stamina: float = 100.0
var ability_cd: float = 0.0
var ability_cd_total: float = 1.0
var fire_cd: float = 0.0
var invuln: float = 0.0
var shield_delay: float = 0.0
var gliding: bool = false
var grappling: bool = false
var grapple_point: Vector3 = Vector3.ZERO
var grapple_timer: float = 0.0
var dead: bool = false

var touch_fire: bool = false
var touch_jump: bool = false
var touch_move: Vector2 = Vector2.ZERO
var look_yaw: float = 0.0
var look_pitch: float = -0.25

var rig: Node3D
var avatar: HeroRig
var shake: float = 0.0
var cam_yaw: Node3D
var cam_tilt: Node3D
var cam: Camera3D
var body_mesh: MeshInstance3D
var accent_mesh: MeshInstance3D
var wing_l: MeshInstance3D
var wing_r: MeshInstance3D
var rope: MeshInstance3D
var rope_mesh: ImmediateMesh
var burn_walls: Array = []
var builds: Array = []
var spawn_point: Vector3 = Vector3.ZERO
var look_sensitivity: float = 0.0028
var _cam_base := Vector3(0, 0.55, 4.9)
var _was_on_floor: bool = true
var _air_time: float = 0.0
var _fall_speed: float = 0.0
var _dip: float = 0.0
var _dip_vel: float = 0.0
var _fov_kick: float = 0.0
var _hitstop: float = 0.0
var tell_ring: MeshInstance3D
var _tell_ring_mat: StandardMaterial3D
var _tell_fade: float = 0.0
var _tell_time: float = 0.0
var _heart_clock: float = 0.0
var _step_sound_cd: float = 0.0
var heart_beats: int = 0
var _critical_called: bool = false


func _ready() -> void:
	add_to_group("player")
	spawn_point = global_position
	_build_body()
	_build_camera()
	_build_rope()
	Game.action_requested.connect(_on_action)
	Game.look_input.connect(_on_look)
	Game.move_input.connect(_on_move)
	_switch_hero(Game.hero_index, true)
	# The cursor stays visible until the player clicks the world, so HUD buttons
	# remain clickable on desktop and touch devices behave normally.


# --- construction ----------------------------------------------------------

func _build_body() -> void:
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.42
	capsule.height = 1.85
	shape.shape = capsule
	shape.position = Vector3(0, 0.93, 0)
	add_child(shape)

	rig = Node3D.new()
	add_child(rig)

	avatar = HeroRig.new()
	avatar.name = "Avatar"
	avatar.heel_strike.connect(_on_heel_strike)
	avatar.toe_off.connect(_on_toe_off)
	rig.add_child(avatar)
	body_mesh = avatar.body
	accent_mesh = avatar.plate

	wing_l = MeshKit.box(rig, Vector3(1.5, 0.06, 0.9), Vector3(0.85, 1.2, 0.35), "#8ff5ff", 1.2,
			Vector3(0, 0, -22))
	wing_r = MeshKit.box(rig, Vector3(1.5, 0.06, 0.9), Vector3(-0.85, 1.2, 0.35), "#8ff5ff", 1.2,
			Vector3(0, 0, 22))
	wing_l.visible = false
	wing_r.visible = false


func _build_camera() -> void:
	cam_yaw = Node3D.new()
	cam_yaw.position = Vector3(0, 1.55, 0)
	add_child(cam_yaw)
	cam_tilt = Node3D.new()
	cam_yaw.add_child(cam_tilt)
	cam = Camera3D.new()
	cam.fov = 76.0
	cam.position = Vector3(0, 0.55, 4.9)
	cam.current = true
	cam_tilt.add_child(cam)


func _build_rope() -> void:
	rope = MeshInstance3D.new()
	rope_mesh = ImmediateMesh.new()
	rope.mesh = rope_mesh
	rope.material_override = MeshKit.material("#8ff5ff", 2.0)
	rope.top_level = true
	add_child(rope)


# --- hero identity ---------------------------------------------------------

func _switch_hero(index: int, silent: bool = false) -> void:
	hero_index = clampi(index, 0, HeroDefs.hero_count() - 1)
	Game.hero_index = hero_index
	var hero := HeroDefs.get_hero(hero_index)
	var previous_ratio: float = 1.0
	if hp_max > 0.0:
		previous_ratio = hp / hp_max
	hp_max = float(hero["health"])
	shield_max = float(hero["shield"])
	hp = maxf(8.0, hp_max * previous_ratio) if not silent else hp_max
	shield = shield_max
	ability_cd_total = float(hero["ability_cd"])
	if avatar != null:
		avatar.set_palette(Color(hero["color"]), str(hero["accent"]))
		# Silhouette changes with the hero, so a swap is readable from shape alone
		# and not only from the colour of the armour.
		avatar.apply_style(str(hero["id"]))
	Game.hero_changed.emit(hero_index)
	if not silent:
		Audio.play_voice("%s_switch" % hero["id"])
		Game.toast_msg("%s ONLINE — %s" % [hero["name"], hero["role"]])
		MeshKit.burst(get_parent(), global_position + Vector3.UP * 1.1, hero["color"], 2.4, 0.3)


# --- main loop -------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if dead:
		return
	ability_cd = maxf(0.0, ability_cd - delta)
	fire_cd = maxf(0.0, fire_cd - delta)
	invuln = maxf(0.0, invuln - delta)
	_step_sound_cd = maxf(0.0, _step_sound_cd - delta)
	shield_delay = maxf(0.0, shield_delay - delta)
	if shield_delay <= 0.0 and shield < shield_max:
		shield = minf(shield_max, shield + 16.0 * delta)
	if is_on_floor():
		stamina = minf(100.0, stamina + 26.0 * delta)

	_apply_gravity(delta)
	_fall_speed = -velocity.y
	var previous_yaw: float = rig.rotation.y
	_apply_movement(delta)
	_handle_grapple(delta)
	move_and_slide()
	_update_glide_visual()
	_update_rope()
	_animate_avatar(delta, previous_yaw)

	if gliding:
		stamina -= 15.0 * delta
		if stamina <= 0.0:
			gliding = false
	if global_position.y < -80.0:
		_respawn()
	if _fire_down() and fire_cd <= 0.0:
		_shoot()


func _apply_gravity(delta: float) -> void:
	if grappling:
		return
	if is_on_floor():
		gliding = false
		return
	var wants_glide: bool = (Input.is_action_pressed("jump") or touch_jump) and stamina > 2.0 \
			and velocity.y < 0.0 and not Game.input_locked
	if wants_glide:
		gliding = true
	if gliding:
		velocity.y = maxf(velocity.y, -GLIDE_FALL)
	else:
		velocity.y = maxf(velocity.y - GRAVITY * delta, -MAX_FALL)


func _apply_movement(delta: float) -> void:
	var input := Vector2.ZERO
	if not Game.input_locked:
		input = Input.get_vector("move_left", "move_right", "move_fwd", "move_back")
		if input.length() < 0.12:
			input = touch_move
	if grappling:
		return
	var hero := HeroDefs.get_hero(hero_index)
	var sprinting: bool = Input.is_action_pressed("sprint") and stamina > 2.0 and is_on_floor()
	var speed: float = float(hero["sprint"]) if sprinting else float(hero["speed"])
	if sprinting:
		stamina = maxf(0.0, stamina - 18.0 * delta)
	if gliding:
		speed *= 1.2
	var direction := Basis(Vector3.UP, look_yaw) * Vector3(input.x, 0.0, input.y)
	if direction.length() > 0.08:
		direction = direction.normalized()
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
		rig.rotation.y = lerp_angle(rig.rotation.y, atan2(-direction.x, -direction.z), 12.0 * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, 26.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 26.0 * delta)
		if _fire_down():
			rig.rotation.y = lerp_angle(rig.rotation.y, look_yaw, 14.0 * delta)


func _handle_grapple(delta: float) -> void:
	if not grappling:
		return
	grapple_timer -= delta
	var to_point: Vector3 = grapple_point - (global_position + Vector3.UP * 1.2)
	if grapple_timer <= 0.0 or to_point.length() < 2.0:
		grappling = false
		return
	velocity = to_point.normalized() * GRAPPLE_SPEED


func _update_glide_visual() -> void:
	var show_wings: bool = gliding
	wing_l.visible = show_wings
	wing_r.visible = show_wings
	if show_wings:
		var flutter: float = sin(Time.get_ticks_msec() * 0.012) * 6.0
		wing_l.rotation_degrees.z = -22.0 + flutter
		wing_r.rotation_degrees.z = 22.0 - flutter
		rig.rotation.x = lerp_angle(rig.rotation.x, -0.35, 0.15)
	else:
		rig.rotation.x = lerp_angle(rig.rotation.x, 0.0, 0.15)


func _animate_avatar(delta: float, previous_yaw: float) -> void:
	if avatar == null:
		return
	var hero := HeroDefs.get_hero(hero_index)
	var planet_speed: float = Vector2(velocity.x, velocity.z).length()
	var turn_rate: float = wrapf(rig.rotation.y - previous_yaw, -PI, PI) / maxf(delta, 0.0001)
	var on_floor: bool = is_on_floor()
	# Hit-stop: a very short slow-down of the rig on impact sells the weight of a
	# hit without delaying input, because nothing but the animation clock slows.
	_hitstop = maxf(0.0, _hitstop - delta)
	var anim_delta: float = delta * (0.25 if _hitstop > 0.0 else 1.0)
	avatar.animate(anim_delta, planet_speed, float(hero["sprint"]), on_floor, gliding,
			turn_rate, not dead, velocity.y, look_pitch)
	if on_floor:
		if not _was_on_floor and _air_time > 0.2:
			# The landing squash scales with how fast the hero arrived.
			avatar.land(clampf(_fall_speed / 12.0, 0.4, 1.8))
			add_shake(0.14)
			_dip_vel -= 1.4
			MeshKit.ring(get_parent(), global_position + Vector3.UP * 0.06, str(hero["color"]), 2.6, 0.45)
			# Only a hard arrival scrapes the deck; a hop just settles.
			if _fall_speed > SCUFF_SPEED:
				var deck: Vector3 = global_position + Vector3.UP * 0.05
				MeshKit.scuff(get_parent(), deck,
						clampf(_fall_speed / 18.0, 0.35, 1.3), _surface_tint(deck),
						Vector3(velocity.x, 0.0, velocity.z))
		_air_time = 0.0
	else:
		_air_time += delta
	_was_on_floor = on_floor


## Deck dust kicked up by the boot leaving the ground at toe-off. The strength
## follows the hero's speed, so a walk barely marks the ground and a sprint
## spits it up behind them. The dust takes the deck's own colour, so sand, a
## cyan pocket wall and a citadel plate each throw their own debris.
func _on_toe_off(at: Vector3, strength: float) -> void:
	var push: float = clampf(strength, 0.0, 1.0)
	Audio.play_sfx("footstep_push", lerpf(-26.0, -16.0, push), lerpf(0.92, 1.06, push))
	MeshKit.dust(get_parent(), at, _surface_tint(at), 0.3 + strength * 0.85,
			Vector3(velocity.x, 0.0, velocity.z))


## The heel planting is the loud half of a step; the toe-off that follows is the
## quiet release. Volume and pitch follow the hero's speed, and a short shared
## cooldown stops a sprint's two boots from stacking into one clipped hit.
func _on_heel_strike(_at: Vector3, strength: float) -> void:
	if _step_sound_cd > 0.0:
		return
	_step_sound_cd = 0.05
	var weight: float = clampf(strength, 0.0, 1.0)
	Audio.play_sfx("footstep", lerpf(-25.0, -13.0, weight), lerpf(0.9, 1.08, weight))


## The colour the surface under `at` kicks up, read from the deck's own material
## so a boot on sand, a pocket ramp and a citadel plate do not all throw the same
## grey. Surfaces that carry no colour fall back to the neutral deck hint.
func _surface_tint(at: Vector3) -> String:
	var from: Vector3 = at + Vector3.UP * 0.5
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 1.4)
	query.collide_with_areas = false
	query.exclude = [get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return DUST_COLOR
	return MeshKit.surface_dust(hit["collider"], DUST_COLOR)


func add_shake(amount: float) -> void:
	shake = minf(shake + amount, 0.6)


## Below 30% health the hero advertises it in the world, not just on the HUD:
## a breathing ring under the feet that fades in as health drops and away again
## when there is nothing to sit on mid-glide.
func _update_health_tell(delta: float) -> void:
	_tell_time += delta
	var wounded: bool = not dead and hp_max > 0.0 and hp / hp_max <= HEALTH_TELL_RATIO
	if wounded and tell_ring == null:
		_ensure_tell_ring()
	if tell_ring == null:
		return
	if not wounded:
		_tell_fade = 0.0
		tell_ring.visible = false
		return
	var beat: float = 0.5 + 0.5 * sin(_tell_time * 5.4)
	var grounded: bool = _project_tell_ring()
	_tell_fade = move_toward(_tell_fade, 1.0 if grounded else 0.0, delta * 3.5)
	tell_ring.visible = _tell_fade > 0.01
	tell_ring.scale = Vector3(1.0 + beat * 0.22, 1.0, 1.0 + beat * 0.22)
	_tell_ring_mat.albedo_color.a = (0.22 + beat * 0.4) * _tell_fade


## A flat danger ring under the hero, sized to sit just outside the boots.
func _ensure_tell_ring() -> void:
	tell_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.0
	torus.outer_radius = 1.18
	torus.rings = 22
	torus.ring_segments = 4
	tell_ring.mesh = torus
	_tell_ring_mat = StandardMaterial3D.new()
	_tell_ring_mat.albedo_color = Color(1.0, 0.3, 0.26, 0.5)
	_tell_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_tell_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tell_ring.material_override = _tell_ring_mat
	tell_ring.visible = false
	add_child(tell_ring)


## Drop the ring onto the deck or island below, stepping past rails and props.
func _project_tell_ring() -> bool:
	var from: Vector3 = global_position + Vector3.UP * 2.0
	var to: Vector3 = global_position + Vector3.DOWN * 14.0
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


## Below 30% the heart starts beating on the SFX bus and quickens as health
## falls, ducking the score on each thump so it lands as a pulse rather than
## a loop. Healing past the threshold stops it on the next frame.
func _update_heartbeat(delta: float) -> void:
	if dead or health_fraction() > HEALTH_TELL_RATIO:
		_heart_clock = 0.0
		return
	_heart_clock -= delta
	if _heart_clock > 0.0:
		return
	_heart_clock = heart_interval()
	heart_beats += 1
	Audio.play_heartbeat(heart_urgency())


## Seconds between beats: slow at the threshold, fast as the hero fades.
func heart_interval() -> float:
	return lerpf(HEART_SLOW, HEART_FAST, heart_urgency())


## 0 at the 30% threshold, 1 at zero health.
func heart_urgency() -> float:
	return clampf((HEALTH_TELL_RATIO - health_fraction()) / HEALTH_TELL_RATIO, 0.0, 1.0)


## One callout per wound on the same 30% threshold: the first frame health falls
## below it, mission control speaks once. Healing back above it re-arms the line,
## so a second wound calls out again; the heartbeat keeps running separately.
func _update_critical_callout() -> void:
	var critical: bool = not dead and health_fraction() <= HEALTH_TELL_RATIO
	if not critical:
		_critical_called = false
		return
	if _critical_called:
		return
	# Hold the edge only once the line is heard: the voice bus has a cooldown, and
	# a call dropped behind another bark should retry instead of vanishing.
	if Audio.play_priority_callout("%s_critical" % str(HeroDefs.get_hero(hero_index)["id"])):
		_critical_called = true


func _process(delta: float) -> void:
	_update_health_tell(delta)
	_update_heartbeat(delta)
	_update_critical_callout()
	if cam == null:
		return
	_update_camera(delta)


## Camera feel, in three layers that never fight: trauma shake (squared, so a
## small hit is a tremor and a big one rattles), a spring dip under the camera on
## landing, and a lens that opens with speed and kicks on each shot.
func _update_camera(delta: float) -> void:
	if shake > 0.0:
		shake = maxf(0.0, shake - delta * 2.2)
	var trauma: float = shake * shake
	var clock: float = Time.get_ticks_msec() * 0.001
	var jitter := Vector3(sin(clock * 41.0) * 0.6 + sin(clock * 23.0) * 0.4,
			sin(clock * 53.0 + 1.7) * 0.6 + sin(clock * 29.0) * 0.4, 0.0)
	_dip_vel += -_dip * 130.0 * delta
	_dip_vel *= exp(-13.0 * delta)
	_dip += _dip_vel * delta
	var target: Vector3 = _cam_base + jitter * trauma * 0.26 + Vector3(0, _dip, 0)
	cam.position = cam.position.lerp(target, minf(1.0, delta * 14.0))
	# A little roll keeps the shake from reading as a flat 2D wobble.
	cam_tilt.rotation.z = sin(clock * 37.0) * trauma * 0.045
	var speed_ratio: float = clampf(Vector2(velocity.x, velocity.z).length() / 14.0, 0.0, 1.3)
	var fov_target: float = 76.0 + speed_ratio * 5.0 + (4.0 if gliding else 0.0) + _fov_kick
	cam.fov = lerpf(cam.fov, fov_target, minf(1.0, delta * 3.0))
	_fov_kick = maxf(0.0, _fov_kick - delta * 40.0)


func _update_rope() -> void:
	rope_mesh.clear_surfaces()
	if not grappling:
		return
	rope_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	rope_mesh.surface_add_vertex(global_position + Vector3.UP * 1.4)
	rope_mesh.surface_add_vertex(grapple_point)
	rope_mesh.surface_end()


func _fire_down() -> bool:
	return touch_fire or Input.is_action_pressed("fire")


# --- input -----------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		_on_look(event.relative)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED and not Game.input_locked:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _on_look(delta: Vector2) -> void:
	if Game.input_locked or dead:
		return
	look_yaw -= delta.x * look_sensitivity
	look_pitch = clampf(look_pitch - delta.y * look_sensitivity, -1.15, 0.78)
	cam_yaw.rotation.y = look_yaw
	cam_tilt.rotation.x = look_pitch


func _on_move(vector: Vector2) -> void:
	touch_move = vector


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if event.is_action("jump") and not Game.input_locked:
		if is_on_floor():
			velocity.y = JUMP_SPEED
			Audio.play_sfx("jump", -16.0)
			if avatar != null:
				avatar.jump()
	if event.is_action("hero_1"):
		_switch_hero(0)
	elif event.is_action("hero_2"):
		_switch_hero(1)
	elif event.is_action("hero_3"):
		_switch_hero(2)
	elif event.is_action("hero_4"):
		_switch_hero(3)
	elif event.is_action("ability"):
		_use_ability()
	elif event.is_action("grapple"):
		_start_grapple()
	elif event.is_action("build_wall"):
		_build("wall")
	elif event.is_action("build_ramp"):
		_build("ramp")
	elif event.is_action("build_pad"):
		_build("pad")
	elif event.is_action("interact"):
		_interact()


func _on_action(action: String) -> void:
	if dead:
		return
	match action:
		"jump", "jump_down":
			touch_jump = true
			if is_on_floor() and not Game.input_locked:
				velocity.y = JUMP_SPEED
				Audio.play_sfx("jump", -16.0)
				if avatar != null:
					avatar.jump()
		"jump_up":
			touch_jump = false
		"ability":
			_use_ability()
		"grapple":
			_start_grapple()
		"build_wall":
			_build("wall")
		"build_ramp":
			_build("ramp")
		"build_pad":
			_build("pad")
		"interact":
			_interact()
		"fire_down":
			touch_fire = true
		"fire_up":
			touch_fire = false
		"hero_0":
			_switch_hero(0)
		"hero_1":
			_switch_hero(1)
		"hero_2":
			_switch_hero(2)
		"hero_3":
			_switch_hero(3)


# --- combat ----------------------------------------------------------------

func _shoot() -> void:
	var hero := HeroDefs.get_hero(hero_index)
	fire_cd = float(hero["fire_rate"])
	rig.rotation.y = look_yaw
	var origin: Vector3 = cam.global_position
	var forward: Vector3 = -cam.global_transform.basis.z
	var target_point: Vector3 = origin + forward * float(hero["range"])
	var query := PhysicsRayQueryParameters3D.create(origin, target_point)
	query.collide_with_areas = false
	query.exclude = [get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	var end_point: Vector3 = target_point
	if not hit.is_empty():
		end_point = hit["position"]
		var collider: Object = hit["collider"]
		if collider != null and collider.has_method("take_damage"):
			var dealt: float = float(hero["damage"]) * Game.weapon_charge
			collider.take_damage(dealt, hero["element"], origin)
			Audio.play_sfx("hit", -18.0, 1.2)
	Audio.play_sfx("shot_%s" % hero["element"], -11.0)
	MeshKit.beam(get_parent(), origin + forward * 0.9, end_point, hero["color"], 0.055, 0.05)
	MeshKit.burst(get_parent(), origin + forward * 1.0, hero["color"], 0.35, 0.12)
	if not hit.is_empty():
		MeshKit.impact(get_parent(), end_point, str(hero["color"]), -forward, 5, 0.9)
	add_shake(0.07)
	_fov_kick = minf(_fov_kick + 1.2, 6.0)
	if avatar != null:
		avatar.recoil()


func _use_ability() -> void:
	if ability_cd > 0.0 or Game.input_locked:
		return
	var hero := HeroDefs.get_hero(hero_index)
	var element: String = hero["element"]
	var color: String = hero["color"]
	ability_cd = float(hero["ability_cd"])
	ability_cd_total = ability_cd
	rig.rotation.y = look_yaw
	add_shake(0.3)
	_fov_kick = minf(_fov_kick + 3.0, 6.0)
	match element:
		"ice":
			_frost_nova(color)
		"fire":
			_plasma_wall(color)
		"lightning":
			_dash_slash(color)
		"gravity":
			_gravity_lance(color)
	Audio.play_sfx("ability_%s" % element, -7.0)
	Audio.play_voice("%s_ability" % hero["id"])
	Game.toast_msg("%s — %s" % [hero["name"], hero["ability"]])


func _enemies_in_radius(center: Vector3, radius: float) -> Array:
	var found: Array = []
	for node in get_tree().get_nodes_in_group("enemies"):
		if node is Node3D:
			if (node.global_position as Vector3).distance_to(center) <= radius:
				found.append(node)
	return found


func _frost_nova(color: String) -> void:
	var center: Vector3 = global_position
	MeshKit.burst(get_parent(), center + Vector3.UP, color, 9.0, 0.5)
	MeshKit.ring(get_parent(), center + Vector3.UP * 0.08, color, 9.0, 0.55)
	for enemy in _enemies_in_radius(center, 9.0):
		enemy.take_damage(18.0, "ice", center)
		if enemy.has_method("freeze"):
			enemy.freeze(2.6)


func _plasma_wall(color: String) -> void:
	var forward: Vector3 = -cam.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right: Vector3 = forward.cross(Vector3.UP).normalized()
	var center: Vector3 = global_position + forward * 5.0
	for i in 3:
		var offset: Vector3 = right * (float(i) - 1.0) * 2.6
		var wall := preload("res://src/combat/BurnWall.gd").new()
		wall.position = center + offset + Vector3.UP * 1.4
		wall.look_at(center + offset + forward, Vector3.UP)
		get_parent().add_child(wall)
		burn_walls.append(wall)
	MeshKit.burst(get_parent(), center + Vector3.UP, color, 4.0, 0.35)
	if burn_walls.size() > 6:
		var old = burn_walls.pop_front()
		if is_instance_valid(old):
			old.queue_free()


func _dash_slash(color: String) -> void:
	var forward: Vector3 = -cam.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var start: Vector3 = global_position
	var finish: Vector3 = start + forward * 11.0
	var query := PhysicsRayQueryParameters3D.create(start + Vector3.UP, finish + Vector3.UP)
	query.exclude = [get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		finish = (hit["position"] as Vector3) - forward * 1.2
	for enemy in _enemies_in_radius((start + finish) * 0.5, 7.0):
		var to: Vector3 = (enemy.global_position as Vector3) - start
		var along: float = to.dot(forward)
		if along >= -1.0 and along <= 12.0:
			enemy.take_damage(34.0, "lightning", start)
	MeshKit.beam(get_parent(), start + Vector3.UP, finish + Vector3.UP, color, 0.4, 0.18)
	MeshKit.burst(get_parent(), finish + Vector3.UP, color, 2.2, 0.25)
	global_position = finish
	velocity = forward * 6.0
	invuln = maxf(invuln, 0.35)


func _gravity_lance(color: String) -> void:
	var origin: Vector3 = cam.global_position
	var forward: Vector3 = -cam.global_transform.basis.z
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if not (enemy is Node3D):
			continue
		var to: Vector3 = (enemy.global_position - origin)
		var along: float = to.dot(forward)
		if along < 0.0 or along > 95.0:
			continue
		var closest: Vector3 = origin + forward * along
		if closest.distance_to(enemy.global_position) <= 2.6:
			enemy.take_damage(72.0 * Game.weapon_charge, "gravity", origin)
	MeshKit.beam(get_parent(), origin + forward * 0.8, origin + forward * 95.0, color, 0.5, 0.35)
	MeshKit.burst(get_parent(), origin + forward * 6.0, color, 3.5, 0.3)


func _start_grapple() -> void:
	if Game.input_locked or dead:
		return
	if grappling:
		grappling = false
		return
	var origin: Vector3 = cam.global_position
	var forward: Vector3 = -cam.global_transform.basis.z
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * GRAPPLE_RANGE)
	query.exclude = [get_rid()]
	query.collide_with_areas = false
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		Game.toast_msg("NO ANCHOR IN RANGE")
		return
	grapple_point = hit["position"] as Vector3
	grappling = true
	grapple_timer = 1.5
	gliding = false
	Audio.play_sfx("grapple", -9.0)
	Game.toast_msg("GRAPPLE LOCKED")


func _interact() -> void:
	for node in get_tree().get_nodes_in_group("interactables"):
		if node is Node3D and (node.global_position as Vector3).distance_to(global_position) < 4.5:
			if node.has_method("interact"):
				node.interact(self)
				return
	Game.toast_msg("NOTHING TO INTERACT WITH")
	# The vault / portals are close to spawn; show a hint when nearby.
	for node in get_tree().get_nodes_in_group("interactables"):
		if node is Node3D and (node.global_position as Vector3).distance_to(global_position) < 12.0:
			Game.toast_msg("MOVE CLOSER AND PRESS E")
			return


# --- pocket building -------------------------------------------------------

func _build(kind: String) -> void:
	if Game.input_locked:
		return
	var cost: int = BUILD_COSTS.get(kind, 5)
	if not Game.spend_crystals(cost):
		Game.toast_msg("NEED %d CRYSTALS" % cost)
		return
	var forward: Vector3 = -cam.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var place_at: Vector3 = global_position + forward * 4.0
	var ground: Variant = _ground_below(place_at)
	if ground == null:
		Game.toast_msg("NO SURFACE TO BUILD ON")
		Game.add_crystals(cost)
		return
	var y: float = float(ground)
	var node: Node3D
	match kind:
		"wall":
			node = MeshKit.solid_box(get_parent(), Vector3(4.0, 3.0, 0.5),
					Vector3(place_at.x, y + 1.5, place_at.z), "#59c8ff", 0.5)
			(node as Node3D).rotation.y = look_yaw
			var glow := MeshKit.box(node, Vector3(4.2, 0.18, 0.66), Vector3(0, 1.2, 0), "#c8f4ff", 2.0)
			glow.rotation = Vector3.ZERO
		"ramp":
			node = MeshKit.solid_box(get_parent(), Vector3(4.0, 0.4, 6.0),
					Vector3(place_at.x, y + 1.1, place_at.z), "#ffcf6b", 0.4, Vector3(-24, 0, 0))
			(node as Node3D).rotation.y = look_yaw
		"pad":
			node = _make_pad(Vector3(place_at.x, y + 0.25, place_at.z))
		_:
			node = _make_pad(Vector3(place_at.x, y + 0.25, place_at.z))
	Audio.play_sfx("build", -8.0)
	(node as Node).add_to_group("structures")
	# Lightning can break what you hide behind: three strikes bring a build down.
	(node as Node).add_to_group("fragile_builds")
	(node as Node).set_meta("build_hp", 3)
	builds.append(node)
	while builds.size() > MAX_BUILDS:
		var old = builds.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	Game.toast_msg("%s DEPLOYED" % kind.to_upper())


func _make_pad(at: Vector3) -> Node3D:
	var pad := Node3D.new()
	pad.position = at
	get_parent().add_child(pad)
	var base := MeshKit.solid_box(pad, Vector3(2.6, 0.4, 2.6), Vector3.ZERO, "#7cf5c8", 0.6)
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(2.6, 1.2, 2.6)
	shape.shape = box_shape
	shape.position = Vector3(0, 0.6, 0)
	base.add_child(shape)
	var area := Area3D.new()
	var area_shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 1.6
	cylinder.height = 1.4
	area_shape.shape = cylinder
	area.add_child(area_shape)
	pad.add_child(area)
	area.body_entered.connect(_on_pad_touched)
	MeshKit.cylinder(pad, 1.3, 1.3, 0.08, Vector3(0, 0.28, 0), "#c8fff0", 2.0)
	return pad


func _on_pad_touched(body: Node3D) -> void:
	if body is CharacterBody3D and body != self:
		(body as CharacterBody3D).velocity.y = 17.0
		Game.toast_msg("BOUNCE PAD")


func _ground_below(from: Vector3) -> Variant:
	var query := PhysicsRayQueryParameters3D.create(from + Vector3.UP * 4.0, from + Vector3.DOWN * 12.0)
	query.exclude = [get_rid()]
	query.collide_with_areas = false
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return null
	var collider: Object = hit["collider"]
	if collider is StaticBody3D and (collider as StaticBody3D).is_in_group("islands"):
		return (hit["position"] as Vector3).y
	if collider is StaticBody3D:
		return (hit["position"] as Vector3).y
	return null


# --- damage ----------------------------------------------------------------

func take_damage(amount: float, element: String = "", from: Vector3 = Vector3.ZERO) -> void:
	if dead or invuln > 0.0:
		return
	shield_delay = 4.0
	var shield_before: float = shield
	var remaining: float = amount
	if shield > 0.0:
		var absorbed: float = minf(shield, remaining)
		shield -= absorbed
		remaining -= absorbed
	hp -= remaining
	# A hit that empties the shield speaks up once. A killing blow stays quiet so
	# it does not swallow the squad-down line that follows.
	if shield_before > 0.0 and shield <= 0.0 and hp > 0.0:
		Audio.play_priority_callout("shield_break")
		Game.shield_broken.emit()
	invuln = 0.25
	Audio.play_sfx("hurt", -13.0)
	add_shake(0.22)
	_hitstop = 0.05
	if avatar != null:
		avatar.flash()
		avatar.flinch(1.0)
	if hp <= 0.0:
		_respawn()


func _respawn() -> void:
	dead = true
	grappling = false
	gliding = false
	hp = hp_max
	shield = shield_max
	stamina = 100.0
	global_position = spawn_point + Vector3.UP * 2.0
	velocity = Vector3.ZERO
	dead = false
	invuln = 1.5
	add_shake(0.45)
	Game.add_crystals(-15)
	Audio.play_voice("squad_down")
	Game.toast_msg("SQUAD DOWN — REDEPLOYED (-15 CRYSTALS)")
	MeshKit.burst(get_parent(), spawn_point + Vector3.UP, "#7fe9ff", 4.0, 0.4)


func health_fraction() -> float:
	return clampf(hp / maxf(hp_max, 1.0), 0.0, 1.0)


func shield_fraction() -> float:
	return clampf(shield / maxf(shield_max, 1.0), 0.0, 1.0)
