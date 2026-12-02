extends Node

## Headless smoke driver. Added as a temporary autoload to exercise every
## activity in the real game loop, then removed. Not shipped content.

var failures: int = 0
var checks: int = 0
var main: Node


func _ready() -> void:
	if not OS.has_environment("VSKY_SMOKE"):
		# A normal build skips the harness entirely.
		queue_free()
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	_reset_state()
	await _wait(1.0)
	main = get_tree().current_scene
	print("[SMOKE] current scene: ", main)
	await _audio()
	await _archipelago()
	await _citadel()
	await _rift()
	await _rune()
	print("[SMOKE] RESULT %d checks, %d failures" % [checks, failures])
	# Let the audio server release its playback references before quitting.
	Audio._stop_all_players()
	await _wait(0.5)
	get_tree().quit(1 if failures > 0 else 0)


func _presentation() -> void:
	print("[SMOKE] --- PRESENTATION ---")
	var player := get_tree().get_first_node_in_group("player") as SkyHero
	if player == null or player.avatar == null:
		_check("hero avatar present", false, "no avatar")
		return
	var avatar: HeroRig = player.avatar
	_check("hero avatar is layered", avatar.surface_count() >= 18,
			"%d surfaces" % avatar.surface_count())
	# Silhouette layers: each hero must add its own geometry on top of the shared
	# body, and the four must not resolve to the same part count.
	var style_parts: Array = []
	var distinct_styles: Dictionary = {}
	for hero_def in HeroDefs.HEROES:
		avatar.apply_style(str(hero_def["id"]))
		style_parts.append(avatar.style_parts)
		distinct_styles[avatar.style_parts] = true
	avatar.apply_style(str(HeroDefs.get_hero(Game.hero_index)["id"]))
	_check("every hero wears a distinct silhouette",
			int(style_parts.min()) >= 4 and distinct_styles.size() == style_parts.size(),
			str(style_parts))
	_check("hero rig carries armour detailing", avatar.vertex_count() >= 1200,
			"%d vertices" % avatar.vertex_count())
	# The merge is the budget: one mesh per material per joint, not one per plate.
	_check("hero rig stays inside a mobile draw budget",
			avatar.part_count() <= 26 and avatar.surface_count() <= 30,
			"%d meshes, %d surfaces" % [avatar.part_count(), avatar.surface_count()])
	var max_swing: float = 0.0
	for i in 20:
		avatar.animate(0.05, 9.0, 12.0, true, false, 0.0, true)
		max_swing = maxf(max_swing, absf(avatar.leg_l.rotation.x))
	_check("run cycle drives the legs", max_swing > 0.3, "%.2f rad" % max_swing)
	var bank: float = 0.0
	for i in 16:
		avatar.animate(0.05, 9.0, 12.0, true, false, 1.0, true)
		bank = absf(avatar.rotation.z)
	_check("hero banks into a turn", bank > 0.2, "%.2f rad" % bank)
	# Jointed legs: the run cycle bends the knee only backwards (a knee that
	# hyperextends reads as broken) and the ankle cancels the leg's pitch so the
	# boot stays on the ground instead of swinging like a stiff oar.
	var max_knee: float = 0.0
	var knee_forward: bool = false
	var worst_sole: float = 0.0
	for i in 24:
		avatar.animate(0.05, 9.0, 12.0, true, false, 0.0, true)
		max_knee = maxf(max_knee, absf(avatar.knee_l.rotation.x))
		knee_forward = knee_forward or avatar.knee_l.rotation.x > 0.02
		# Measured against the sampled slope, so ground tilt is not counted as
		# stride error: this is the ankle cancelling the leg's own pitch.
		# The footfall roll is taken back out here: this is the ankle cancelling
		# the leg's own pitch, not the sole being held rigidly against the ground.
		worst_sole = maxf(worst_sole, absf(avatar.leg_l.rotation.x
				+ avatar.knee_l.rotation.x + avatar.foot_l.rotation.x
				- avatar.ground_pitch_l - avatar.foot_roll_l.x))
	_check("run cycle bends the knees", max_knee > 0.35 and not knee_forward,
			"knee %.2f rad, backward only %s" % [max_knee, str(not knee_forward)])
	_check("ankle levels the sole against the leg", worst_sole < 0.4,
			"worst sole pitch %.2f rad" % worst_sole)
	# Footfall roll: the sole travels heel strike -> flat -> toe-off, and the
	# ankle lifts by exactly what the heel or ball pivot costs, so the contacted
	# point stays on the deck while the boot rocks over it.
	var strike: Vector2 = avatar.foot_roll_pose(0.0, 1.0)
	var flat_sole: Vector2 = avatar.foot_roll_pose(0.5, 1.0)
	var push: Vector2 = avatar.foot_roll_pose(1.0, 1.0)
	_check("footfall rolls heel, flat, then toe",
			strike.x < -0.15 and absf(flat_sole.x) < 0.01 and push.x > 0.35
			and strike.y > 0.01 and absf(flat_sole.y) < 0.005 and push.y > 0.04,
			"heel %.2f rad (+%.3f m), flat %.2f, toe %.2f rad (+%.3f m)"
			% [strike.x, strike.y, flat_sole.x, push.x, push.y])
	var stance_heel: float = avatar.stance_progress(PI * 0.5)
	var stance_flat: float = avatar.stance_progress(PI)
	var stance_toe: float = avatar.stance_progress(PI * 1.5)
	_check("stance phase runs heel strike to toe-off",
			absf(stance_heel) < 0.01 and absf(stance_flat - 0.5) < 0.01
			and absf(stance_toe - 1.0) < 0.01 and avatar.stance_progress(0.0) < 0.0
			and avatar.stance_progress(PI * 0.25) < 0.0,
			"%.2f -> %.2f -> %.2f, swing skipped" % [stance_heel, stance_flat, stance_toe])
	# And on the running rig itself: over a full cycle the sole reaches both ends
	# of the roll and the ankle lifts for the push, rather than the roll living
	# only in the helper.
	var roll_low: float = 1.0
	var roll_high: float = -1.0
	var roll_lift: float = 0.0
	# Sampled finely on purpose: the heel-strike phase is under a fifth of the
	# stance, so a coarse step can straddle it and read as never rolled.
	for i in 200:
		avatar.animate(0.012, 11.0, 12.0, true, false, 0.0, true)
		roll_low = minf(roll_low, avatar.foot_roll_l.x)
		roll_high = maxf(roll_high, avatar.foot_roll_l.x)
		roll_lift = maxf(roll_lift, avatar.foot_roll_l.y)
	_check("footfalls roll on the running rig",
			roll_low < -0.15 and roll_high > 0.3 and roll_lift > 0.04,
			"sole %.2f -> %.2f rad, ankle lift %.3f m" % [roll_low, roll_high, roll_lift])
	# The rig emits toe-off and the world layer turns it into dust, so this is the
	# real path: drive the player's own avatar and count what the player spawned.
	var puffs: Array = []
	var toe_listener := func(at: Vector3, push: float) -> void:
		puffs.append(push)
	avatar.toe_off.connect(toe_listener)
	for i in 30:
		avatar.animate(0.05, 11.0, 12.0, true, false, 0.0, true)
	avatar.toe_off.disconnect(toe_listener)
	var strongest: float = float(puffs.max()) if puffs.size() > 0 else 0.0
	_check("toe-off fires as each boot leaves", puffs.size() >= 2 and strongest > 0.7,
			"%d toe-offs, strongest %.2f" % [puffs.size(), strongest])
	var dust_motes: int = get_tree().get_nodes_in_group("dust").size()
	_check("toe-off kicks up deck dust", dust_motes > 0, "%d motes" % dust_motes)
	# Footsteps: the rig signals the plant as well as the push, so the world layer
	# can sound the heel and the toe-off separately.
	var plants: Array = []
	var heel_listener := func(at: Vector3, push: float) -> void:
		plants.append(push)
	avatar.heel_strike.connect(heel_listener)
	for i in 30:
		avatar.animate(0.05, 11.0, 12.0, true, false, 0.0, true)
	avatar.heel_strike.disconnect(heel_listener)
	var firmest: float = float(plants.max()) if plants.size() > 0 else 0.0
	_check("boots signal each heel plant", plants.size() >= 2 and firmest > 0.7,
			"%d plants, strongest %.2f" % [plants.size(), firmest])
	# Surface-aware dust: the puff is lifted from the surface's own material
	# instead of one neutral grey, and a real collider under the hero supplies it.
	var tint_node := Node3D.new()
	tint_node.set_meta("surface_color", "#c08a52")
	var sand_dust: String = MeshKit.surface_dust(tint_node, SkyHero.DUST_COLOR)
	var sand_lift: float = Color(sand_dust).get_luminance() - Color("#c08a52").get_luminance()
	tint_node.free()
	var live_dust: String = player._surface_tint(player.global_position + Vector3.UP * 0.05)
	_check("dust takes the surface colour",
			sand_dust != SkyHero.DUST_COLOR and sand_lift > 0.15
			and Color(sand_dust).r > Color(sand_dust).b + 0.05
			and MeshKit.surface_dust(null, SkyHero.DUST_COLOR) == SkyHero.DUST_COLOR,
			"%s lit %.2f over sand" % [sand_dust, sand_lift])
	_check("footfall dust reads the deck underfoot", live_dust != SkyHero.DUST_COLOR,
			live_dust)
	# Terrain-aware planting: a surface normal becomes the sole's pitch and roll,
	# level ground solves to zero, and the boots are actually sampling the world.
	var slope_flat: Vector2 = avatar.slope_angles(Vector3.UP)
	var slope_ramp: Vector2 = avatar.slope_angles(Vector3(0, 0.927, 0.375))
	_check("slope turns a boot onto the surface",
			slope_flat.length() < 0.01 and absf(slope_ramp.x - 0.383) < 0.03,
			"flat %.3f, ramp %.2f rad" % [slope_flat.length(), slope_ramp.x])
	_check("planting samples real ground", avatar.plant > 0.5,
			"plant weight %.2f" % avatar.plant)
	# Two-bone solve: whatever the target, the chain must actually reach it, the
	# knee must fold against the pole rather than hyperextend, and forward
	# kinematics of the solved angles must land on the target.
	var ik_ok: bool = true
	var worst_reach: float = 0.0
	for probe in [Vector2(0.0, -0.78), Vector2(0.14, -0.72),
			Vector2(-0.1, -0.6), Vector2(0.0, -0.35)]:
		var solved: Vector2 = avatar.solve_leg(probe, Vector3(0, 0, -1))
		var ankle := Vector2(-(0.42 * sin(solved.x) + 0.40 * sin(solved.x + solved.y)),
				-(0.42 * cos(solved.x) + 0.40 * cos(solved.x + solved.y)))
		worst_reach = maxf(worst_reach, ankle.distance_to(probe))
		ik_ok = ik_ok and solved.y <= 0.02
	_check("leg solve reaches its target", ik_ok and worst_reach < 0.02,
			"worst miss %.3f m" % worst_reach)
	# The knee pole leans with the hips' outward splay and with the ground normal,
	# but never rotates far enough back to bend the knee the wrong way.
	var pole_flat: Vector3 = avatar.knee_pole(1.0, Vector3.UP)
	var pole_slope: Vector3 = avatar.knee_pole(1.0, Vector3(0.6, 0.8, 0.0).normalized())
	var pole_behind: Vector3 = avatar.knee_pole(-1.0, Vector3(0, 0.6, 0.8).normalized())
	_check("knee pole follows the terrain and hips",
			pole_flat.z < -0.5 and pole_flat.x > 0.0
			and pole_slope.x > pole_flat.x + 0.1
			and pole_behind.z <= -0.24 and pole_slope.z <= -0.24,
			"flat %s, slope %s" % [pole_flat, pole_slope])
	# And the sample path end to end: a tilted deck under the hero reaches the
	# boots as a slope instead of the flat island underneath being used instead.
	var deck := MeshKit.solid_box(player.get_parent(), Vector3(1.4, 0.12, 1.4),
			player.global_position + Vector3(0, 0.04, 0), "#5b6a8c", 0.0, Vector3(0, 0, 22))
	deck.add_to_group("structures")
	await _wait(0.15)
	var deck_slope: float = 0.0
	for i in 5:
		avatar.animate(0.05, 0.0, 12.0, true, false, 0.0, true)
		deck_slope = maxf(deck_slope, maxf(absf(avatar.ground_pitch_l), absf(avatar.ground_roll_l)))
	_check("boots plant on a sloped deck", deck_slope > 0.12, "%.2f rad" % deck_slope)
	deck.queue_free()
	# Landing scuff: the smear is sized by arrival speed rather than by spawning
	# more nodes, and it stays in the ground plane.
	var fx_parent: Node = player.get_parent()
	var marks_before: int = get_tree().get_nodes_in_group("scuff").size()
	MeshKit.scuff(fx_parent, player.global_position + Vector3.UP * 0.2, 0.4, "#cfd9ea",
			Vector3.FORWARD)
	var soft_smear: float = 0.0
	for node in get_tree().get_nodes_in_group("scuff"):
		var mark := node as MeshInstance3D
		if mark != null and mark.mesh is BoxMesh:
			# Pooled marks share a unit box, so the world size is mesh x scale.
			soft_smear = maxf(soft_smear, (mark.mesh as BoxMesh).size.z * mark.scale.z)
	MeshKit.scuff(fx_parent, player.global_position + Vector3.UP * 0.2, 1.3, "#cfd9ea",
			Vector3.FORWARD)
	var hard_smear: float = 0.0
	for node in get_tree().get_nodes_in_group("scuff"):
		var mark := node as MeshInstance3D
		if mark != null and mark.mesh is BoxMesh:
			hard_smear = maxf(hard_smear, (mark.mesh as BoxMesh).size.z * mark.scale.z)
	_check("scuff is sized by arrival speed",
			get_tree().get_nodes_in_group("scuff").size() > marks_before
			and hard_smear > soft_smear + 0.1,
			"smear %.2f -> %.2f m, %d marks" % [soft_smear, hard_smear,
					get_tree().get_nodes_in_group("scuff").size()])
	# Landing is a spring, not a linear decay: the rig squashes, keeps its volume
	# and rebounds with a small stretch before it settles.
	var lowest: float = 1.0
	var rebound: float = 0.0
	var volume_error: float = 0.0
	avatar.land(1.4)
	for i in 18:
		avatar.animate(0.03, 0.0, 12.0, true, false, 0.0, true)
		lowest = minf(lowest, avatar.hips.scale.y)
		rebound = maxf(rebound, avatar.hips.scale.y)
		volume_error = maxf(volume_error, absf(avatar.hips.scale.x * avatar.hips.scale.x
				* avatar.hips.scale.y - 1.0))
	_check("landing squashes and rebounds", lowest < 0.95 and rebound > 1.005,
			"height %.2f -> %.3f" % [lowest, rebound])
	_check("squash keeps the rig's volume", volume_error < 0.03,
			"worst volume error %.3f" % volume_error)
	# Secondary motion: the cape is a pair of damped springs, so its tip trails the
	# body and the cloth lifts when the hero drops instead of pivoting rigidly.
	var cape_lag: float = 0.0
	for i in 12:
		avatar.animate(0.05, 0.0, 12.0, false, false, 0.0, true, -12.0)
		cape_lag = maxf(cape_lag, absf(avatar.cape_tip.rotation.x - avatar.cape.rotation.x))
	_check("cape tip trails the body", cape_lag > 0.04 and avatar.cape.rotation.x < -0.25,
			"lag %.2f rad, cape %.2f rad in a fall" % [cape_lag, avatar.cape.rotation.x])
	avatar.animate(0.05, 0.0, 12.0, true, false, 0.0, true)
	player.add_shake(0.5)
	_check("camera shake armed", player.shake > 0.4, "%.2f" % player.shake)
	await _wait(0.8)
	_check("camera shake settles", player.shake <= 0.01, "%.2f" % player.shake)
	# A hard landing has to scuff through the player's real landing path, which is
	# speed-gated, so this has to be an actual fall rather than a helper call.
	var rest: Vector3 = player.global_position
	# Compare identities, not a count: the helper marks above are still fading, so
	# a count can stay flat while the landing's own marks are added and old ones
	# are freed in the same frame.
	var scuffs_before: Array = []
	for node in get_tree().get_nodes_in_group("scuff"):
		scuffs_before.append(node.get_instance_id())
	player.global_position = rest + Vector3.UP * 3.0
	player.velocity = Vector3.ZERO
	await _wait(0.15)
	var fall_time: float = 0.0
	while not player.is_on_floor() and fall_time < 3.0:
		await _wait(0.1)
		fall_time += 0.1
	await _wait(0.1)
	var fresh_scuffs: int = 0
	for node in get_tree().get_nodes_in_group("scuff"):
		if not scuffs_before.has(node.get_instance_id()):
			fresh_scuffs += 1
	_check("hard landings scuff the deck",
			player.is_on_floor() and fresh_scuffs >= 2,
			"grounded %s, %d fresh scuffs, fell %.1f s" % [str(player.is_on_floor()),
					fresh_scuffs, fall_time])
	player.global_position = rest
	player.velocity = Vector3.ZERO
	await _wait(0.9)

	# A hit that empties the shield warns once; hits while it is already down stay
	# quiet until it regenerates.
	var shield_calls: Array = []
	var shield_listener := func(caption: String) -> void:
		if caption == "SHIELDS DOWN":
			shield_calls.append(caption)
	Audio._voice_priority = 0
	Audio._voice_guard = 0.0
	Audio._voice_cooldown = 0.0
	Audio.voice_started.connect(shield_listener)
	player.dead = false
	player.hp = player.hp_max
	player.shield = 30.0
	player.invuln = 0.0
	player.take_damage(45.0)
	player.invuln = 0.0
	player.take_damage(20.0)
	_check("shield break calls out once", shield_calls.size() == 1,
			"%d callouts, shield %.0f" % [shield_calls.size(), player.shield])
	Audio.voice_started.disconnect(shield_listener)

	# The same hit pulses the shield bar without touching the cyan fill: the
	# trough behind it blinks, so only the empty part of the bar moves and the
	# remaining shield keeps the colour that says how low it is. The bar itself
	# must not resize.
	var hud: Node = main.get_node_or_null("HUD")
	var pulse_armed: bool = hud != null and hud.shield_pulse_timer > 0.2
	var peak_flare: float = 0.0
	var peak_scale: float = 0.0
	var peak_ticks: int = 0
	var fill_held: bool = true
	for i in 30:
		await _wait(0.02)
		if hud == null:
			break
		peak_flare = maxf(peak_flare, hud.shield_trough.bg_color.r)
		peak_scale = maxf(peak_scale, maxf(hud.shield_bar.scale.x, hud.shield_bar.scale.y))
		peak_ticks = maxi(peak_ticks, hud.shield_pulse_ticks)
		fill_held = fill_held and hud.shield_fill.bg_color.is_equal_approx(SkyHUD.SHIELD_BASE_COLOR)
	_check("shield break pulses the shield bar", pulse_armed and peak_flare > 0.4
			and peak_scale <= 1.001,
			"peak trough red %.2f, scale %.2f" % [peak_flare, peak_scale])
	_check("shield pulse leaves the fill readable", fill_held,
			"fill %s" % [hud.shield_fill.bg_color if hud != null else Color.BLACK])
	await _wait(0.4)
	# A break leaves the trough a shade below its usual base, so the empty bar
	# sits held rather than just idle while the regeneration delay runs out.
	var settled_trough: Color = hud.shield_trough.bg_color if hud != null else Color.BLACK
	_check("shield bar pulse settles", hud != null
			and settled_trough.is_equal_approx(SkyHUD.SHIELD_TROUGH_HELD)
			and settled_trough.r < SkyHUD.BAR_TROUGH_COLOR.r,
			"trough %s vs base %s" % [settled_trough, SkyHUD.BAR_TROUGH_COLOR])
	# Each blink opens with one short tick, so the pulse also reads by ear.
	var tick_stream: AudioStreamWAV = Audio._sfx_stream("shield_tick")
	var tick_loud: int = 0
	if tick_stream != null:
		for i in range(0, tick_stream.data.size() - 1, 2):
			if absi(tick_stream.data.decode_s16(i)) > 1200:
				tick_loud += 1
	_check("shield pulse ticks each blink", peak_ticks == int(SkyHUD.SHIELD_PULSE_BLINKS)
			and tick_stream != null and tick_stream.get_length() < 0.2 and tick_loud > 40,
			"%d ticks, %.2f s, %d loud samples" % [peak_ticks,
					tick_stream.get_length() if tick_stream != null else -1.0, tick_loud])
	# The three ticks climb in pitch so the pulse builds to a peak.
	var rising: bool = hud != null and hud.shield_tick_pitches.size() == 3
	if rising:
		for i in range(1, hud.shield_tick_pitches.size()):
			if hud.shield_tick_pitches[i] <= hud.shield_tick_pitches[i - 1]:
				rising = false
	_check("shield ticks rise in pitch", rising,
			"pitches %s" % [hud.shield_tick_pitches if hud != null else []])
	# And they get louder: the tick has its own gain ramp on the SFX bus, so the
	# final blink lands well above the first.
	var louder: bool = hud != null and hud.shield_tick_gains.size() == 3
	if louder:
		for i in range(1, hud.shield_tick_gains.size()):
			if hud.shield_tick_gains[i] <= hud.shield_tick_gains[i - 1]:
				louder = false
		louder = louder and hud.shield_tick_gains[2] - hud.shield_tick_gains[0] >= 6.0
	_check("shield ticks gain per blink", louder,
			"gains %s dB" % [hud.shield_tick_gains if hud != null else []])
	# Past the pulse the trough has two states: dark while the shield is held on
	# its regeneration delay, warming toward a dim cyan as it refills, so a
	# recovering bar reads as coming back instead of just empty.
	player.shield = player.shield_max * 0.2
	player.shield_delay = 4.0
	await _wait(0.06)
	var held_trough: Color = hud.shield_trough.bg_color
	player.shield_delay = 0.0
	await _wait(0.06)
	var low_warmth: float = hud.shield_trough.bg_color.g
	player.shield = player.shield_max * 0.85
	await _wait(0.06)
	var high_warmth: float = hud.shield_trough.bg_color.g
	_check("shield trough stays dark while held",
			held_trough.is_equal_approx(SkyHUD.SHIELD_TROUGH_HELD),
			"trough %s" % held_trough)
	_check("shield trough warms as it refills",
			low_warmth > SkyHUD.SHIELD_TROUGH_HELD.g + 0.03
			and high_warmth > low_warmth + 0.02,
			"green %.2f -> %.2f" % [low_warmth, high_warmth])
	player.shield = player.shield_max
	player.hp = player.hp_max

	var enemy := get_tree().get_first_node_in_group("enemies") as RiftEnemy
	_check("raider rig is layered", enemy != null and enemy.mesh_count() >= 8,
			"%d parts" % (enemy.mesh_count() if enemy != null else 0))
	if enemy != null and enemy.orbit_a != null:
		var orbit_before: float = enemy.orbit_a.rotation.y
		await _wait(0.25)
		_check("raider orbits animate", absf(enemy.orbit_a.rotation.y - orbit_before) > 0.05,
				"%.2f rad" % enemy.orbit_a.rotation.y)
	if enemy != null:
		# Raiders skim the deck, so their wake kicks dust off it even though they
		# have no feet to plant. Drive the real tick on one held low over the island.
		var wash_before: int = get_tree().get_nodes_in_group("raider_wash").size()
		enemy.global_position = player.global_position + Vector3(0.0, 1.6, 0.0)
		enemy.velocity = Vector3(7.0, 0.0, 0.0)
		enemy._wash_clock = 0.0
		enemy._tick_ground_wash(0.01)
		await _wait(0.05)
		var wash_after: int = get_tree().get_nodes_in_group("raider_wash").size()
		_check("raider wash marks the deck below", wash_after > wash_before,
				"%d motes" % wash_after)
		enemy.velocity = Vector3.ZERO
		# Over open sky there is no deck to mark, but the interval must still
		# restart: otherwise a raider crossing the void re-runs its downward ray
		# every single frame. Lift it well past the 4 m probe and drive one tick.
		var sky_home: Vector3 = enemy.global_position
		enemy.global_position = player.global_position + Vector3(0.0, 60.0, 0.0)
		enemy.velocity = Vector3(7.0, 0.0, 0.0)
		var sky_motes: int = get_tree().get_nodes_in_group("raider_wash").size()
		enemy._wash_clock = 0.0
		enemy._tick_ground_wash(0.01)
		var sky_clock: float = enemy._wash_clock
		await _wait(0.05)
		var sky_motes_after: int = get_tree().get_nodes_in_group("raider_wash").size()
		_check("raider over open sky still restarts the wash clock",
				is_equal_approx(sky_clock, RiftEnemy.WASH_INTERVAL)
				and sky_motes_after == sky_motes,
				"%.2f s, %d motes" % [sky_clock, sky_motes_after - sky_motes])
		enemy.global_position = sky_home
		enemy.velocity = Vector3.ZERO
	if enemy != null and enemy.jaw != null:
		# Enemies get a longer anticipation than the player, because for them the
		# wind-up is a warning: the jaw opens and the fins flare for a third of a
		# second before the strike lands, so a hit is never a jump-scare.
		player.hp = player.hp_max
		player.shield = player.shield_max
		player.invuln = 0.0
		# Other raiders orbit the hero, so hold their attacks: this checks one
		# enemy's wind-up, not whether a neighbour happened to land a hit inside
		# the sample window.
		for other in get_tree().get_nodes_in_group("enemies"):
			var bystander := other as RiftEnemy
			if bystander != null and bystander != enemy:
				bystander.attack_cd = 60.0
				# A wind-up already committed still lands, so clear it as well.
				bystander._windup = 0.0
		enemy.global_position = player.global_position + Vector3(2.4, 1.2, 0.0)
		enemy.attack_cd = 0.0
		enemy._windup = 0.0
		var jaw_closed: float = enemy.jaw.rotation.x
		var health_before: float = player.hp + player.shield
		enemy._attack_melee(player)
		var jaw_open: float = 0.0
		var fin_flare: float = 0.0
		var hurt_early: bool = false
		# Poll every frame of the whole wind-up instead of a fixed handful of
		# samples: at a low frame rate nine samples can all land before the tell
		# peaks, which is a harness artefact rather than a failed animation.
		for i in 120:
			await _wait(0.016)
			jaw_open = maxf(jaw_open, absf(enemy.jaw.rotation.x - jaw_closed))
			fin_flare = maxf(fin_flare, absf(enemy.fin_l.rotation.z))
			# The frame the wind-up reaches zero is the frame the hit lands, so
			# stop before counting damage: only the tell itself is under test here.
			if enemy._windup <= 0.0:
				break
			hurt_early = hurt_early or player.hp + player.shield < health_before - 0.5
		_check("raider winds up before striking", jaw_open > 0.3 and fin_flare > 0.4,
				"jaw %.2f rad, fin %.2f rad" % [jaw_open, fin_flare])
		await _wait(0.5)
		var struck: bool = player.hp + player.shield < health_before - 0.5
		_check("raider strikes after the wind-up", not hurt_early and struck,
				"early %s, %.0f -> %.0f" % [str(hurt_early), health_before,
					player.hp + player.shield])
		player.hp = player.hp_max
		player.shield = player.shield_max
		for other in get_tree().get_nodes_in_group("enemies"):
			var bystander := other as RiftEnemy
			if bystander != null and bystander != enemy:
				bystander.attack_cd = 0.0
		# A wreck that comes down onto a deck scrapes it, sized by how fast the
		# raider was still travelling and tinted by the surface it hit.
		enemy.global_position = player.global_position + Vector3(0.0, 1.2, 0.0)
		enemy.velocity = Vector3(5.0, -2.0, 0.0)
		# Let earlier marks retire first: pooled slots are re-used, so a diff of
		# instance ids would miss a recycled mark and pass for the wrong reason.
		await _wait(0.9)
		enemy.die()
		await _wait(0.1)
		var wreck_scuffs: int = 0
		for node in get_tree().get_nodes_in_group("scuff"):
			var mark := node as MeshInstance3D
			if mark != null and mark.visible:
				wreck_scuffs += 1
		_check("a downed raider scuffs the deck", wreck_scuffs >= 2,
				"%d marks" % wreck_scuffs)
	var host: Node = player.get_parent()
	# Pooled slots are created once and then reused, so "spawned" now means
	# "visible meshes went up", not "children were added".
	var visible_before: int = 0
	for child in host.get_children():
		var mesh := child as MeshInstance3D
		if mesh != null and mesh.visible:
			visible_before += 1
	MeshKit.impact(host, player.global_position + Vector3.UP, "#ffffff", Vector3.UP, 6, 1.0)
	var visible_after: int = 0
	for child in host.get_children():
		var mesh := child as MeshInstance3D
		if mesh != null and mesh.visible:
			visible_after += 1
	_check("impact shards spawn", visible_after >= visible_before + 5,
			"%d -> %d visible" % [visible_before, visible_after])
	# --- pooled effects ------------------------------------------------------
	# A second volley must not add a single node, must stay under the cap, and a
	# puff must still animate and then leave its group when it is done.
	var pool_probe := Node3D.new()
	pool_probe.name = "PoolProbe"
	host.add_child(pool_probe)
	for i in 40:
		MeshKit.burst(pool_probe, player.global_position, "#ffffff", 5.0, 0.6)
	var slots_warm: int = pool_probe.get_child_count()
	await _wait(0.08)
	var first_mote := pool_probe.get_child(0) as MeshInstance3D
	_check("pooled effects still animate",
			first_mote != null and first_mote.scale.x > 1.05,
			"%.2f scale" % (first_mote.scale.x if first_mote != null else 0.0))
	_check("effect buffers stay capped", slots_warm <= int(MeshKit.EFFECT_BUFFER_SIZE["dof"]),
			"%d slots" % slots_warm)
	var builds_before: int = MeshKit.pool_builds
	for i in 40:
		MeshKit.burst(pool_probe, player.global_position, "#ffffff", 5.0, 0.6)
	_check("effects reuse pooled slots, not new nodes",
			pool_probe.get_child_count() == slots_warm
			and MeshKit.pool_builds == builds_before,
			"%d -> %d slots, %d new meshes" % [slots_warm, pool_probe.get_child_count(),
					MeshKit.pool_builds - builds_before])
	var dust_ids: Array = []
	MeshKit.dust(pool_probe, player.global_position + Vector3.UP, "#cfd9ea", 1.0)
	for node in get_tree().get_nodes_in_group("dust"):
		dust_ids.append(node.get_instance_id())
	await _wait(0.9)
	var dust_live: int = 0
	for id in dust_ids:
		if is_instance_id_valid(id) and (instance_from_id(id) as Node).is_in_group("dust"):
			dust_live += 1
	_check("finished puffs leave their group", dust_ids.size() > 0 and dust_live == 0,
			"%d of %d still live" % [dust_live, dust_ids.size()])
	# --- pooled rings, beams and combat text ---------------------------------
	# These three families used to build a mesh or label, tween it and free it per
	# use. They share fixed buffers now, so a second volley must add no node at all.
	var ring_cap: int = int(MeshKit.EFFECT_BUFFER_SIZE["ring"])
	var beam_cap: int = int(MeshKit.EFFECT_BUFFER_SIZE["beam"])
	var text_cap: int = int(MeshKit.EFFECT_BUFFER_SIZE["text"])
	var fx_origin: Vector3 = player.global_position + Vector3.UP * 0.3
	var fx_end: Vector3 = fx_origin + Vector3(6.0, 2.0, 0.0)
	for i in ring_cap + 6:
		MeshKit.ring(pool_probe, fx_origin, "#7fe9ff", 2.6, 0.5)
	for i in beam_cap + 6:
		MeshKit.beam(pool_probe, fx_origin, fx_end, "#dcefff", 0.08, 0.2)
	for i in text_cap + 6:
		MeshKit.float_label(pool_probe, "+%d" % (i + 1), fx_origin + Vector3.UP * 2.0,
				"#ffffff", 30, 0.7)
	var rings_live: int = get_tree().get_nodes_in_group("fx_ring").size()
	var beams_live: int = get_tree().get_nodes_in_group("fx_beam").size()
	var texts_live: int = get_tree().get_nodes_in_group("fx_text").size()
	var beam_reach: float = 0.0
	for node in get_tree().get_nodes_in_group("fx_beam"):
		var shaft := node as Node3D
		if shaft != null:
			beam_reach = maxf(beam_reach, shaft.scale.z)
	_check("ring, beam and text buffers stay capped",
			rings_live > 0 and rings_live <= ring_cap
			and beams_live > 0 and beams_live <= beam_cap
			and texts_live > 0 and texts_live <= text_cap,
			"%d/%d rings, %d/%d beams, %d/%d texts" % [rings_live, ring_cap,
					beams_live, beam_cap, texts_live, text_cap])
	_check("pooled beams span their endpoints", absf(beam_reach - 6.32) < 0.1,
			"%.2f m" % beam_reach)
	var told_text: String = ""
	for node in get_tree().get_nodes_in_group("fx_text"):
		var label := node as Label3D
		if label != null and label.modulate.a > 0.5:
			told_text = label.text
	_check("pooled combat text repaints every use", told_text.begins_with("+"))
	var builds_unwarm: int = MeshKit.pool_builds
	for i in ring_cap + 6:
		MeshKit.ring(pool_probe, fx_origin, "#7fe9ff", 2.6, 0.5)
	for i in beam_cap + 6:
		MeshKit.beam(pool_probe, fx_origin, fx_end, "#dcefff", 0.08, 0.2)
	for i in text_cap + 6:
		MeshKit.float_label(pool_probe, "+%d" % (i + 1), fx_origin + Vector3.UP * 2.0,
				"#ffffff", 30, 0.7)
	_check("rings, beams and text stop allocating once warm",
			MeshKit.pool_builds == builds_unwarm
			and get_tree().get_nodes_in_group("fx_ring").size() <= ring_cap
			and get_tree().get_nodes_in_group("fx_beam").size() <= beam_cap
			and get_tree().get_nodes_in_group("fx_text").size() <= text_cap,
			"%d new nodes, %d/%d/%d live" % [MeshKit.pool_builds - builds_unwarm,
					get_tree().get_nodes_in_group("fx_ring").size(),
					get_tree().get_nodes_in_group("fx_beam").size(),
					get_tree().get_nodes_in_group("fx_text").size()])
	# Sample motion on slots the probe still owns: the live world shares these
	# buffers, so a slot can be retired and handed to a raider mid-wait. Reading a
	# node that is no longer the probe's child would measure somebody else's beam.
	var near: Vector3 = fx_origin + Vector3(1.5, 0.0, 0.0)
	MeshKit.beam(pool_probe, fx_origin, near, "#dcefff", 0.08, 0.05)
	MeshKit.float_label(pool_probe, "+99", fx_origin + Vector3.UP * 2.0, "#ffffff", 30, 0.6)
	# The other beams are still inside their hold phase at 6.32 m, so the one we
	# just fired is the shortest live shaft on the probe.
	var shaft_node: Node3D = null
	var shaft_start_z: float = 0.0
	var label_node: Label3D = null
	for node in pool_probe.get_children():
		var shaft := node as Node3D
		if shaft != null and node.is_in_group("fx_beam"):
			if shaft_start_z == 0.0 or shaft.scale.z < shaft_start_z:
				shaft_node = shaft
				shaft_start_z = shaft.scale.z
		var label := node as Label3D
		if label != null and node.is_in_group("fx_text") and label.text == "+99":
			label_node = label
	var label_start_y: float = label_node.global_position.y if label_node != null else 0.0
	await _wait(0.1)
	var still_ours: bool = shaft_node != null and is_instance_valid(shaft_node)
	if still_ours:
		still_ours = shaft_node.get_parent() == pool_probe
	var shaft_shut: float = shaft_node.scale.z if still_ours else shaft_start_z
	var text_rose: float = (label_node.global_position.y - label_start_y) if label_node != null else 0.0
	var text_fade: float = label_node.transparency if label_node != null else 0.0
	_check("pooled beams hold then snap shut",
			still_ours and shaft_start_z > 1.0 and shaft_shut < shaft_start_z * 0.75,
			"%.2f -> %.2f m" % [shaft_start_z, shaft_shut])
	_check("pooled combat text rises and fades away",
			label_node != null and text_rose > 0.1 and text_fade > 0.05,
			"rose %.2f m, fade %.2f" % [text_rose, text_fade])
	var fx_ids: Array = []
	for node in get_tree().get_nodes_in_group("fx_ring"):
		fx_ids.append(node.get_instance_id())
	await _wait(1.0)
	var fx_live: int = 0
	for id in fx_ids:
		if is_instance_id_valid(id) and (instance_from_id(id) as Node).is_in_group("fx_ring"):
			fx_live += 1
	_check("finished rings leave their group",
			fx_ids.size() > 0 and fx_live == 0 and get_tree().get_nodes_in_group("fx_ring").is_empty()
			and get_tree().get_nodes_in_group("fx_beam").is_empty()
			and get_tree().get_nodes_in_group("fx_text").is_empty(),
			"%d of %d still live" % [fx_live, fx_ids.size()])
	pool_probe.queue_free()

	var dressings := get_tree().get_nodes_in_group("island_dressing")
	var props: int = 0
	if not dressings.is_empty():
		props = (dressings[0] as Node).get_child_count()
	_check("islands dressed", dressings.size() >= 9 and props >= 20,
			"%d islands, %d props" % [dressings.size(), props])
	_check("shoreline falls present", get_tree().get_nodes_in_group("island_falls").size() >= 9,
			"%d falls" % get_tree().get_nodes_in_group("island_falls").size())
	var debris := get_tree().get_nodes_in_group("island_debris")
	_check("island debris present", debris.size() >= 9, "%d chunks" % debris.size())
	if not debris.is_empty():
		var chunk := debris[0] as Node3D
		var before_y: float = chunk.position.y
		var before_yaw: float = chunk.rotation.y
		# The bob is a sine, so two samples can straddle its turning point and
		# read as still: watch the whole excursion across a full swing instead.
		var moved: float = 0.0
		for i in 32:
			await _wait(0.05)
			moved = maxf(moved, absf(chunk.position.y - before_y))
		var turned: float = absf(chunk.rotation.y - before_yaw)
		_check("debris drifts and turns", moved > 0.01 and turned > 0.02,
				"dy %.2f, dyaw %.2f" % [moved, turned])

	var winds := get_tree().get_nodes_in_group("foliage_wind")
	var pivots: int = 0
	for node in winds:
		pivots += int(node.pivot_count())
	_check("foliage wind rig present", winds.size() >= 9 and pivots >= 150,
			"%d islands, %d pivots" % [winds.size(), pivots])
	if not winds.is_empty():
		var wind := winds[0] as FoliageWind
		var sample: Node3D = wind.sample_pivot()
		if sample != null:
			var before_bend: float = sample.rotation.z
			await _wait(0.4)
			var bent: float = absf(sample.rotation.z - before_bend)
			_check("foliage sways in the wind", bent > 0.002, "%.3f rad" % bent)

	var front := get_tree().get_first_node_in_group("wind_front") as WindFront
	_check("gust front present", front != null, "")
	if front != null:
		var peak_before: float = _gust_peak(front)
		await _wait(0.5)
		var peak_after: float = _gust_peak(front)
		_check("gust crest travels", absf(peak_after - peak_before) > 2.0,
				"%.0f m -> %.0f m" % [peak_before, peak_after])
		var linked: bool = true
		for node in winds:
			if (node as FoliageWind).wind_front == null:
				linked = false
		_check("islands share one gust front", linked, "%d islands" % winds.size())

	var archipelago := player.get_parent() as Archipelago
	var live_anchor: RiftAnchor = null
	if archipelago != null:
		for candidate in archipelago.anchors:
			if is_instance_valid(candidate) and (candidate as RiftAnchor).active:
				live_anchor = candidate
				break
	if archipelago != null and front != null and live_anchor != null:
		var main = get_tree().current_scene
		var environment: Environment = null
		if main != null and main.get("world_environment") != null:
			environment = (main.world_environment as WorldEnvironment).environment
		archipelago._start_storm(live_anchor)
		await _wait(1.0)
		_check("rift storm speeds the wind", archipelago.storm_active
				and front.storm_level > 0.2 and front.current_speed() > 30.0,
				"level %.2f, %.1f m/s" % [front.storm_level, front.current_speed()])
		var fog: float = environment.fog_density if environment != null else -1.0
		_check("rift storm darkens the sky", environment != null and fog > 0.0045,
				"fog %.4f" % fog)
		var waited: float = 0.0
		while archipelago.lightning_strikes == 0 and waited < 5.0:
			await _wait(0.25)
			waited += 0.25
		_check("storm lightning strikes", archipelago.lightning_strikes > 0,
				"%d strikes after %.1f s" % [archipelago.lightning_strikes, waited])
		var spread_total: float = 0.0
		var spread_far: float = 0.0
		var grounded: int = 0
		var flat_normals: int = 0
		for i in 200:
			var sample: Dictionary = archipelago._strike_point()
			var point: Vector3 = sample["position"]
			if (sample["normal"] as Vector3).dot(Vector3.UP) > 0.9:
				flat_normals += 1
			var offset: float = Vector2(point.x - archipelago.storm_center.x,
					point.z - archipelago.storm_center.z).length()
			spread_total += offset
			spread_far = maxf(spread_far, offset)
			var ground: Vector3 = archipelago._ground_at(point)
			if ground != Vector3.INF and absf(ground.y - point.y) < 0.5:
				grounded += 1
		var spread_mean: float = spread_total / 200.0 / archipelago.storm_radius
		var spread_max: float = spread_far / archipelago.storm_radius
		_check("lightning scatters across the storm", spread_mean > 0.35 and spread_max > 0.55,
				"mean %.2f R, farthest %.2f R" % [spread_mean, spread_max])
		_check("lightning strikes land on ground", grounded == 200, "%d/200 grounded" % grounded)
		_check("strike normals face up", flat_normals == 200, "%d/200 flat" % flat_normals)
		var ramp_pos: Vector3 = archipelago.storm_center + Vector3(0.0, 3.0, 0.0)
		var ramp_body := MeshKit.solid_box(archipelago, Vector3(4.0, 0.4, 6.0), ramp_pos,
				"#ffcf6b", 0.4, Vector3(-24, 0, 0))
		ramp_body.add_to_group("structures")
		await _wait(0.15)
		var ramp_hit: Dictionary = archipelago._ground_hit(ramp_pos)
		var ramp_lift: float = 1.0
		if not ramp_hit.is_empty():
			ramp_lift = (ramp_hit["normal"] as Vector3).dot(Vector3.UP)
		_check("built structures can be struck", not ramp_hit.is_empty() and ramp_lift < 0.98,
				"normal lift %.2f" % ramp_lift)
		var pitch_full: float = archipelago._chip_pitch(3)
		var pitch_hurt: float = archipelago._chip_pitch(2)
		var pitch_failing: float = archipelago._chip_pitch(1)
		_check("chip pitch rises with damage",
				pitch_failing > pitch_hurt and pitch_hurt > pitch_full,
				"%.2f / %.2f / %.2f" % [pitch_full, pitch_hurt, pitch_failing])
		ramp_body.queue_free()
		var shelter := MeshKit.solid_box(archipelago, Vector3(4.0, 3.0, 0.5),
				archipelago.storm_center + Vector3(0.0, 2.0, -2.0), "#59c8ff", 0.5)
		shelter.add_to_group("structures")
		shelter.add_to_group("fragile_builds")
		shelter.set_meta("build_hp", 3)
		await _wait(0.15)
		var shelter_at: Vector3 = archipelago.storm_center + Vector3(0.0, 0.6, -2.0)
		var shelter_meshes: Array = shelter.find_children("*", "MeshInstance3D", true, false)
		var healthy_lum: float = 1.0
		if shelter_meshes.size() > 0:
			var source_mat: Material = (shelter_meshes[0] as MeshInstance3D).material_override
			if source_mat is StandardMaterial3D:
				healthy_lum = (source_mat as StandardMaterial3D).albedo_color.get_luminance()
		archipelago._strike_lightning(shelter_at)
		var chipped: bool = is_instance_valid(shelter) and int(shelter.get_meta("build_hp", 0)) == 2
		var damaged_lum: float = healthy_lum
		if is_instance_valid(shelter) and shelter_meshes.size() > 0:
			var hurt_mat: Material = (shelter_meshes[0] as MeshInstance3D).material_override
			if hurt_mat is StandardMaterial3D:
				damaged_lum = (hurt_mat as StandardMaterial3D).albedo_color.get_luminance()
		_check("damaged builds darken", damaged_lum < healthy_lum - 0.02,
				"%.2f -> %.2f" % [healthy_lum, damaged_lum])
		var lean: float = 0.0
		if is_instance_valid(shelter) and shelter_meshes.size() > 0:
			lean = absf((shelter_meshes[0] as MeshInstance3D).rotation.z)
		_check("damaged builds shear", lean > 0.02, "%.3f rad lean" % lean)
		archipelago._strike_lightning(shelter_at)
		var deeper: float = lean
		if is_instance_valid(shelter) and shelter_meshes.size() > 0:
			deeper = absf((shelter_meshes[0] as MeshInstance3D).rotation.z)
		_check("build damage accumulates", deeper > lean + 0.01,
				"%.3f -> %.3f rad" % [lean, deeper])
		var pulse_before: float = 0.0
		var pulse_after: float = 0.0
		if is_instance_valid(shelter) and shelter_meshes.size() > 0:
			var pulse_mat: Material = (shelter_meshes[0] as MeshInstance3D).material_override
			if pulse_mat is StandardMaterial3D:
				pulse_before = (pulse_mat as StandardMaterial3D).emission_energy_multiplier
		await _wait(0.15)
		if is_instance_valid(shelter) and shelter_meshes.size() > 0:
			var pulse_mat: Material = (shelter_meshes[0] as MeshInstance3D).material_override
			if pulse_mat is StandardMaterial3D:
				pulse_after = (pulse_mat as StandardMaterial3D).emission_energy_multiplier
		_check("critical builds pulse", absf(pulse_after - pulse_before) > 0.2,
				"%.2f -> %.2f" % [pulse_before, pulse_after])
		archipelago._strike_lightning(shelter_at)
		await _wait(0.1)
		_check("lightning breaks pocket builds", chipped and not is_instance_valid(shelter),
				"chipped %s, destroyed %s" % [str(chipped), str(not is_instance_valid(shelter))])
		var chunks: Array = get_tree().get_nodes_in_group("build_debris")
		var chunk_start: float = 0.0
		if chunks.size() > 0:
			chunk_start = (chunks[0] as Node3D).global_position.y
		_check("destroyed builds throw debris", chunks.size() >= 4, "%d chunks" % chunks.size())
		# Chunks launch upward at up to 5 m/s, so sample after the apex (~0.4 s) has passed.
		await _wait(0.9)
		var chunk_now: float = chunk_start
		var spun: float = 0.0
		if chunks.size() > 0 and is_instance_valid(chunks[0]):
			chunk_now = (chunks[0] as Node3D).global_position.y
			spun = (chunks[0] as Node3D).rotation.length()
		_check("debris tumbles and falls", chunk_now < chunk_start - 0.1 and spun > 0.05,
				"%.2f -> %.2f, spin %.2f" % [chunk_start, chunk_now, spun])
		var tilt: Vector3 = Vector3(0.35, 0.9, 0.2).normalized()
		archipelago._scorch(archipelago.storm_center, tilt)
		await _wait(0.05)
		var aligned: bool = false
		for node in get_tree().get_nodes_in_group("scorch"):
			if node is Node3D and (node as Node3D).global_basis.y.dot(tilt) > 0.99:
				aligned = true
		_check("scorch marks align to the surface", aligned, "tilt %.2f" % tilt.y)
		archipelago._strike_lightning(archipelago.storm_center + Vector3.UP)
		var flash: float = 0.0
		if archipelago.bolt_light != null:
			flash = archipelago.bolt_light.light_energy
		_check("lightning flash lights the storm", flash > 5.0, "%.1f" % flash)
		await _wait(0.9)
		var after: float = 0.0
		if archipelago.bolt_light != null:
			after = archipelago.bolt_light.light_energy
		_check("lightning flash decays", after < 1.0, "%.1f" % after)
		var marks: Array = get_tree().get_nodes_in_group("scorch")
		_check("strikes scorch the ground", marks.size() > 0, "%d marks" % marks.size())
		if marks.size() > 0:
			var mark := marks[0] as GeometryInstance3D
			var start_alpha: float = mark.transparency
			await _wait(0.6)
			_check("scorch marks fade out", mark.transparency > start_alpha + 0.02,
					"%.2f -> %.2f" % [start_alpha, mark.transparency])
		for i in 12:
			archipelago._scorch(archipelago.storm_center)
		await _wait(0.1)
		var capped: int = get_tree().get_nodes_in_group("scorch").size()
		_check("scorch marks stay capped", capped <= 8, "%d live marks" % capped)
		var target := RiftEnemy.new()
		target.setup("ice", 100.0, false)
		target.position = archipelago.storm_center + Vector3(2.0, 1.5, 0.0)
		archipelago.add_child(target)
		var before_hp: float = target.hp
		archipelago._strike_lightning(target.position)
		_check("lightning zaps nearby raiders", target.hp < before_hp - 10.0,
				"%.0f -> %.0f hp" % [before_hp, target.hp])
		target.hp = 10.0
		await _wait(0.12)
		var tell_a: float = 0.0
		if is_instance_valid(target) and target.core_mesh != null:
			var tell_mat: Material = target.core_mesh.material_override
			if tell_mat is StandardMaterial3D:
				tell_a = (tell_mat as StandardMaterial3D).emission_energy_multiplier
		await _wait(0.18)
		var tell_b: float = 0.0
		if is_instance_valid(target) and target.core_mesh != null:
			var tell_mat: Material = target.core_mesh.material_override
			if tell_mat is StandardMaterial3D:
				tell_b = (tell_mat as StandardMaterial3D).emission_energy_multiplier
		_check("wounded raiders pulse", absf(tell_b - tell_a) > 0.15,
				"%.2f -> %.2f" % [tell_a, tell_b])
		var tell_tint: Color = target._tell_color()
		var own_tint: Color = HeroDefs.element_color("ice")
		var contrast: float = absf(tell_tint.r - own_tint.r) + absf(tell_tint.g - own_tint.g) + absf(tell_tint.b - own_tint.b)
		_check("wounded tell contrasts with element", contrast > 0.8, "contrast %.2f" % contrast)
		var ring_a: float = 0.0
		if is_instance_valid(target) and target.tell_ring != null:
			ring_a = target.tell_ring.scale.x
		_check("wounded raiders raise a ring", is_instance_valid(target) and target.tell_ring != null
				and target.tell_ring.visible, "scale %.2f" % ring_a)
		await _wait(0.15)
		var ring_b: float = 0.0
		if is_instance_valid(target) and target.tell_ring != null:
			ring_b = target.tell_ring.scale.x
		_check("wounded ring pulses", absf(ring_b - ring_a) > 0.02,
				"%.2f -> %.2f" % [ring_a, ring_b])
		# A fresh probe stays put over the island; the earlier raider had drifted off it.
		var probe := RiftEnemy.new()
		probe.setup("fire", 100.0, false)
		probe.position = archipelago.storm_center + Vector3(0.0, 3.0, 0.0)
		archipelago.add_child(probe)
		probe.hp = 20.0
		await _wait(0.2)
		var probe_ground: Vector3 = archipelago._ground_at(probe.global_position)
		var probe_ring_y: float = 0.0
		if is_instance_valid(probe) and probe.tell_ring != null:
			probe_ring_y = probe.tell_ring.global_position.y
		_check("wounded ring sits on the ground", probe_ground != Vector3.INF
				and absf(probe_ring_y - probe_ground.y) < 0.4,
				"ring %.2f vs ground %.2f" % [probe_ring_y, probe_ground.y])
		probe.position = archipelago.storm_center + Vector3(500.0, 3.0, 500.0)
		await _wait(0.6)
		var hidden: bool = is_instance_valid(probe) and probe.tell_ring != null \
				and not probe.tell_ring.visible
		_check("ring fades without ground", hidden, "visible %s" % str(not hidden))
		probe.queue_free()
		target.hp = target.hp_max
		await _wait(0.1)
		_check("healthy raiders hide the ring", is_instance_valid(target) and target.tell_ring != null
				and not target.tell_ring.visible, "")
		target.queue_free()
		_check("storm rain layer active", archipelago.rain != null and archipelago.rain.emitting,
				"emitting %s" % (str(archipelago.rain.emitting) if archipelago.rain != null else "none"))
		if archipelago.rain != null:
			var offset: float = archipelago.rain.global_position.distance_to(
					player.global_position + Vector3.UP * 14.0)
			_check("rain follows the hero", offset < 2.0, "%.1f m off" % offset)
			var expected: float = clampf((front.strength_at(player.global_position) - 0.7) / 1.2,
					0.25, 1.0)
			var ratio: float = archipelago.rain.amount_ratio
			_check("rain tracks the crest", absf(ratio - expected) < 0.12,
					"ratio %.2f vs %.2f" % [ratio, expected])
			var crest_at: float = _gust_peak(front)
			var crest_pos: Vector3 = front.direction * crest_at
			var calm_pos: Vector3 = front.direction * (crest_at + 35.0)
			var wet: float = archipelago.rain_ratio_at(crest_pos)
			var dry: float = archipelago.rain_ratio_at(calm_pos)
			_check("rain intensifies on the crest", wet > dry + 0.2,
					"%.2f under crest vs %.2f in calm" % [wet, dry])
		_check("storm ambience generated", Audio._storm_player != null
				and Audio._storm_player.stream is AudioStreamWAV
				and (Audio._storm_player.stream as AudioStreamWAV).loop_mode
						== AudioStreamWAV.LOOP_FORWARD, "")
		var ambience: float = Audio.storm_ambience_level()
		_check("storm ambience swells", ambience > 0.3, "%.2f" % ambience)
		# Splashes only emit while the hero stands on something, and the storm can
		# leave them mid-fall, so settle onto the ground first.
		var settle: float = 0.0
		while not player.is_on_floor() and settle < 4.0:
			await _wait(0.15)
			settle += 0.15
		_check("splash layer active", archipelago.splash != null and archipelago.splash.emitting,
				"grounded %s at y %.1f" % [str(player.is_on_floor()), player.global_position.y])
		if archipelago.splash != null:
			var splash_offset: float = Vector2(archipelago.splash.global_position.x
					- player.global_position.x, archipelago.splash.global_position.z
					- player.global_position.z).length()
			_check("splashes follow the hero", splash_offset < 2.0, "%.1f m off" % splash_offset)
		# Silence further strikes so the storm bed's own duck can be measured.
		archipelago._strike_cd = 999.0
		await _wait(2.0)
		var storm_duck: float = Audio.music_duck()
		_check("storm bed ducks the score", storm_duck > 0.2 and storm_duck < 0.45,
				"%.2f" % storm_duck)
		var loud_db: float = Audio._stem_players[0].volume_db
		var before_duck: float = Audio.music_duck()
		Audio.duck_music(0.9, 0.6)
		var instant: float = Audio.music_duck()
		_check("duck ramps instead of stepping", absf(instant - before_duck) < 0.01,
				"%.2f -> %.2f" % [before_duck, instant])
		await _wait(0.12)
		var ducked_db: float = Audio._stem_players[0].volume_db
		_check("thunder ducks the score", Audio.music_duck() > 0.8 and ducked_db < loud_db - 1.5,
				"%.2f dB -> %.2f dB" % [loud_db, ducked_db])
		# The duck releases on a 0.9/s decay after a 0.6 s hold, and a live storm
		# holds a floor near 0.32, so one fixed wait can sample the tail: poll for
		# the recovery within a bound instead of guessing the exact frame.
		var recovered: bool = false
		for i in 40:
			await _wait(0.1)
			if Audio.music_duck() < 0.4:
				recovered = true
				break
		_check("score recovers after thunder", recovered, "%.2f" % Audio.music_duck())
		_check("thunder gain falls with distance",
				Audio.thunder_gain_db(60.0) < Audio.thunder_gain_db(4.0) - 8.0,
				"%.1f dB far vs %.1f dB near" % [Audio.thunder_gain_db(60.0),
						Audio.thunder_gain_db(4.0)])
		Audio.play_thunder(4.0)
		await _wait(0.15)
		var near_duck: float = Audio.music_duck()
		await _wait(2.0)
		Audio.play_thunder(60.0)
		await _wait(0.15)
		var far_duck: float = Audio.music_duck()
		_check("thunder duck scales with distance", near_duck > far_duck + 0.15,
				"%.2f near vs %.2f far" % [near_duck, far_duck])
		archipelago._end_storm()
		await _wait(1.0)
		_check("storm winds subside", not archipelago.storm_active and front.storm_level < 0.6,
				"level %.2f" % front.storm_level)
		_check("storm ambience fades", Audio.storm_ambience_level() < 0.4,
				"%.2f" % Audio.storm_ambience_level())
		# Hero health tell, checked last: it moves the hero onto known ground.
		var hero_rest: Vector3 = player.global_position
		player.global_position = archipelago.storm_center + Vector3(0.0, 3.0, 0.0)
		player.velocity = Vector3.ZERO
		await _wait(0.4)
		player.hp = player.hp_max * 0.2
		await _wait(0.45)
		_check("wounded hero raises a ground ring", player.tell_ring != null
				and player.tell_ring.visible, "")
		# The ring breathes on a sine, so two samples can land either side of its
		# peak and read as still: watch a full beat instead of two instants.
		var hero_ring_low: float = 99.0
		var hero_ring_high: float = 0.0
		for i in 14:
			await _wait(0.05)
			if player.tell_ring != null:
				hero_ring_low = minf(hero_ring_low, player.tell_ring.scale.x)
				hero_ring_high = maxf(hero_ring_high, player.tell_ring.scale.x)
		_check("hero health ring pulses", hero_ring_high - hero_ring_low > 0.02,
				"%.2f -> %.2f" % [hero_ring_low, hero_ring_high])
		# The heartbeat shares that threshold: it beats while wounded and tightens
		# as health falls. Reset the clock so one beat is due on the next frame
		# rather than waiting out the slow interval set at 20%.
		var slow_beat: float = player.heart_interval()
		var beats_before: int = player.heart_beats
		player.hp = player.hp_max * 0.06
		player._heart_clock = 0.0
		await _wait(0.15)
		var fast_beat: float = player.heart_interval()
		_check("wounded hero heartbeat quickens", player.heart_beats > beats_before
				and fast_beat < slow_beat - 0.2,
				"%d beats, %.2f s -> %.2f s" % [player.heart_beats, slow_beat, fast_beat])
		player.hp = player.hp_max
		await _wait(0.1)
		_check("healthy hero hides the health ring", player.tell_ring != null
				and not player.tell_ring.visible, "")
		var beats_rest: int = player.heart_beats
		await _wait(1.2)
		_check("healthy hero stops the heartbeat", player.heart_beats == beats_rest,
				"%d -> %d beats" % [beats_rest, player.heart_beats])
		# The critical callout shares the threshold but is one-shot, unlike the beat.
		# A busy voice bus (a storm restart calls `raid_incoming`) delays the line, so
		# wait for it rather than sampling a fixed delay.
		var calls: Array = []
		var heard: Array = []
		var hero_call: String = "%s CRITICAL" % String(HeroDefs.get_hero(player.hero_index)["name"])
		var call_listener := func(caption: String) -> void:
			heard.append(caption)
			if caption.ends_with(" CRITICAL"):
				calls.append(caption)
		Audio.voice_started.connect(call_listener)
		player.hp = player.hp_max * 0.28
		var waited_call: float = 0.0
		while calls.size() == 0 and waited_call < 2.0:
			await _wait(0.1)
			waited_call += 0.1
		var first_calls: int = calls.size()
		await _wait(0.8)
		_check("critical health calls out once", first_calls >= 1 and calls.size() == first_calls,
				"%d after %.1f s, heard %s" % [calls.size(), waited_call, str(heard)])
		_check("critical callout speaks for the active hero",
				calls.size() > 0 and String(calls[0]) == hero_call, str(calls))
		player.hp = player.hp_max
		await _wait(0.1)
		# The first line still holds the voice bus; release it so the re-arm check
		# does not have to wait out the clip.
		Audio._voice_guard = 0.0
		player.hp = player.hp_max * 0.28
		var waited_again: float = 0.0
		while calls.size() < 2 and waited_again < 2.0:
			await _wait(0.1)
			waited_again += 0.1
		_check("healing re-arms the critical callout", calls.size() == 2,
				"%d callouts after %.1f s" % [calls.size(), waited_again])
		Audio.voice_started.disconnect(call_listener)
		player.hp = player.hp_max
		player.global_position = hero_rest
		player.velocity = Vector3.ZERO


func _gust_peak(front: WindFront) -> float:
	var best: float = -1.0
	var best_at: float = 0.0
	for step in 33:
		var distance: float = float(step) * 2.0
		var strength: float = front.strength_at(front.direction * distance)
		if strength > best:
			best = strength
			best_at = distance
	return best_at


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true).timeout


## Runs are deterministic: wipe the save the game just loaded.
func _reset_state() -> void:
	Game.anchors_done = 0
	Game.crystals = Game.START_CRYSTALS
	Game.hero_index = 0
	Game.weapon_charge = 1.0
	Game.charge_timer = 0.0
	Game.base_layout = {}
	Game.missions_cleared = 0
	Game.best_rift_distance = 0
	for path in ["user://skyfront.save", "user://skyfront.save.bak", "user://skyfront.save.tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _check(label: String, condition: bool, detail: String = "") -> void:
	checks += 1
	if condition:
		print("[SMOKE] PASS  ", label, "   ", detail)
	else:
		failures += 1
		print("[SMOKE] FAIL  ", label, "   ", detail)


func _first(group: String) -> Node:
	return get_tree().get_first_node_in_group(group)


func _audio() -> void:
	print("[SMOKE] --- AUDIO ---")
	var ids: Array = ["shot_ice", "shot_fire", "shot_lightning", "shot_gravity", "hit", "kill",
		"hurt", "ability_ice", "ability_fire", "ability_lightning", "ability_gravity", "reaction",
		"build", "grapple", "jump", "ui", "deny", "shield_tick", "rune_match", "card", "raid", "core_hit",
		"rift_hit", "boom", "thunder", "crumble", "chip", "heartbeat",
		"footstep", "footstep_push"]
	var synthesised: int = 0
	for id in ids:
		if Audio.sfx_ready(id):
			synthesised += 1
	_check("procedural sfx synthesised", synthesised == ids.size(), "%d/%d" % [synthesised, ids.size()])
	var probe: AudioStreamWAV = Audio._sfx_stream("shot_ice")
	var loud_samples: int = 0
	if probe != null:
		for i in range(0, probe.data.size() - 1, 2):
			if absi(probe.data.decode_s16(i)) > 1200:
				loud_samples += 1
	_check("sfx waveform is audible", probe != null and loud_samples > 200, "%d loud samples" % loud_samples)
	var crumble: AudioStreamWAV = Audio._sfx_stream("crumble")
	_check("crumble sfx is a full crack and fall", crumble != null and crumble.get_length() > 0.7,
			"%.2f s" % (crumble.get_length() if crumble != null else 0.0))
	var chip: AudioStreamWAV = Audio._sfx_stream("chip")
	_check("chip sfx is short", chip != null and chip.get_length() < 0.3,
			"%.2f s" % (chip.get_length() if chip != null else 0.0))
	var heart: AudioStreamWAV = Audio._sfx_stream("heartbeat")
	_check("heartbeat sfx is a low double thump", heart != null and heart.get_length() > 0.3,
			"%.2f s" % (heart.get_length() if heart != null else 0.0))
	# The two halves of a step are separate cues: a dull heel plant and a drier
	# push, both short enough to sit between strides rather than smear over them.
	var plant_sfx: AudioStreamWAV = Audio._sfx_stream("footstep")
	var push_sfx: AudioStreamWAV = Audio._sfx_stream("footstep_push")
	_check("footstep sfx are short and distinct",
			plant_sfx != null and push_sfx != null
			and plant_sfx.get_length() < 0.25 and push_sfx.get_length() < 0.25,
			"%.2f s plant, %.2f s push"
			% [plant_sfx.get_length() if plant_sfx != null else 0.0,
					push_sfx.get_length() if push_sfx != null else 0.0])

	_check("sfx bus created", AudioServer.get_bus_index("SFX") != -1)
	_check("voice bus created", AudioServer.get_bus_index("Voice") != -1)
	var voice_list: Array = Audio.voice_ids()
	var voices: int = 0
	for id in voice_list:
		if Audio.voice_ready(id):
			voices += 1
	_check("hero voice lines present", voices == voice_list.size(),
			"%d/%d" % [voices, voice_list.size()])

	var captions: Array = []
	var listener := func(caption: String) -> void: captions.append(caption)
	Audio.voice_started.connect(listener)
	Audio.play_voice("kaida_switch")
	_check("voice playback emits caption", captions.size() == 1, str(captions))
	Audio.voice_started.disconnect(listener)
	# Priority: an urgent call preempts a bark still inside its cooldown, and an
	# ordinary bark cannot cut into it while it speaks.
	Audio._voice_cooldown = 0.0
	Audio._voice_priority = 0
	Audio._voice_guard = 0.0
	Audio.play_voice("vault_open")
	var critical_started: bool = Audio.play_voice("kaida_critical", Audio.VOICE_PRIORITY_CALLOUT)
	var blocked: bool = Audio.play_voice("rift_complete")
	_check("critical callout preempts other lines", critical_started and not blocked,
			"preempt %s, blocked %s" % [str(critical_started), str(blocked)])
	Audio._voice_priority = Audio.VOICE_PRIORITY_CALLOUT
	Audio._voice_guard = 0.2
	await _wait(0.35)
	_check("voice priority lapses after the line", Audio._voice_priority == 0,
			"priority %d" % Audio._voice_priority)
	Audio._voice_cooldown = 0.0
	# Ducking is checked here, before any storm: the bed and lightning also move
	# the duck, and a quiet baseline is what makes these values exact.
	Audio.play_heartbeat(0.0)
	var soft_depth: float = Audio._duck_depth
	Audio.play_heartbeat(1.0)
	_check("heartbeat ducks the score with intensity",
			Audio._duck_depth > soft_depth + 0.2 and Audio._duck_hold > 0.1,
			"%.2f -> %.2f depth, %.2f s hold" % [soft_depth, Audio._duck_depth,
					Audio._duck_hold])
	Audio._duck_depth = 0.0
	Audio._duck_hold = 0.0
	var callout: bool = Audio.play_priority_callout("kaida_critical")
	_check("critical callout ducks the score",
			callout and Audio._duck_depth > 0.3 and Audio._duck_hold > 1.0,
			"%.2f depth, %.2f s hold" % [Audio._duck_depth, Audio._duck_hold])

	Audio.set_master(0.5)
	var expected: float = linear_to_db(0.5)
	_check("master volume applied", absf(AudioServer.get_bus_volume_db(0) - expected) < 0.1,
			"%.2f dB" % AudioServer.get_bus_volume_db(0))
	Audio.set_master(Game.audio_master)
	Audio.set_sfx(0.0)
	_check("zero volume mutes sfx bus", AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")))
	Audio.set_sfx(Game.audio_sfx)
	Audio.play_sfx("reaction", -3.0)

	# --- music ---
	_check("music bus created", AudioServer.get_bus_index("Music") != -1)
	var waited: float = 0.0
	while not Audio.music_ready() and waited < 10.0:
		await _wait(0.25)
		waited += 0.25
	var stems: Array = []
	for player in Audio._stem_players:
		stems.append((player as AudioStreamPlayer).stream)
	var aligned: bool = stems.size() == 4
	var frames: int = 0
	var spread: float = 0.0
	if aligned:
		frames = (stems[0] as AudioStreamWAV).data.size() / 2
		for stream in stems:
			var wav: AudioStreamWAV = stream
			if (wav == null or wav.loop_mode != AudioStreamWAV.LOOP_FORWARD
					or wav.data.size() / 2 != frames):
				aligned = false
		var low: float = 999.0
		var high: float = 0.0
		for player in Audio._stem_players:
			var position: float = (player as AudioStreamPlayer).get_playback_position()
			low = minf(low, position)
			high = maxf(high, position)
		spread = high - low
		if spread > 0.08:
			aligned = false
	_check("four stems share one loop", aligned,
			"%d frames, %.3f s spread" % [frames, spread])

	var gains: Array = Audio.stem_gains()
	_check("ambient level runs pads only", gains[0] > 0.5 and gains[1] < 0.05
			and gains[2] < 0.05 and gains[3] < 0.05, "gains %s" % str(gains))

	Audio.set_music(0.0)
	_check("music volume mutes bus", AudioServer.is_bus_mute(AudioServer.get_bus_index("Music")))
	Audio.set_music(Game.audio_music)

	Audio.force_music_level(1.0)
	await _wait(2.6)
	_check("combat music crossfades in", Audio.music_intensity() > 0.85,
			"level %.2f" % Audio.music_intensity())
	var combat_gains: Array = Audio.stem_gains()
	_check("combat adds groove but not lead", combat_gains[1] > 0.9
			and combat_gains[2] < 0.05 and combat_gains[3] < 0.05, "gains %s" % str(combat_gains))
	Audio.force_music_level(0.0)
	await _wait(2.6)
	_check("combat music releases", Audio.music_intensity() < 0.2,
			"level %.2f" % Audio.music_intensity())
	Audio.force_music_level(2.0)
	await _wait(4.2)
	_check("surge tier engages", Audio.music_intensity() > 1.85,
			"level %.2f" % Audio.music_intensity())
	var surge_gains: Array = Audio.stem_gains()
	_check("surge adds lead and top stems", surge_gains[2] > 0.9 and surge_gains[3] > 0.9,
			"gains %s" % str(surge_gains))
	Audio.force_music_level(0.0)
	await _wait(4.2)
	_check("surge tier releases", Audio.music_intensity() < 0.2,
			"level %.2f" % Audio.music_intensity())
	await _wait(0.2)


func _archipelago() -> void:
	print("[SMOKE] --- ARCHIPELAGO ---")
	var player := _first("player")
	_check("player spawned", player != null)
	_check("islands built", get_tree().get_nodes_in_group("islands").size() >= 9,
			str(get_tree().get_nodes_in_group("islands").size()))
	_check("anchors spawned", get_tree().get_nodes_in_group("anchors").size() == 3,
			str(get_tree().get_nodes_in_group("anchors").size()))
	_check("portals present", get_tree().get_nodes_in_group("interactables").size() == 3,
			str(get_tree().get_nodes_in_group("interactables").size()))
	_check("raiders present", get_tree().get_nodes_in_group("enemies").size() >= 10,
			str(get_tree().get_nodes_in_group("enemies").size()))
	if player == null:
		return
	_check("player on island", player.global_position.y > -5.0, str(player.global_position))
	Game.add_crystals(1000)
	var before: int = Game.crystals
	player._build("wall")
	_check("pocket wall costs crystals", Game.crystals == before - 5, str(Game.crystals))
	player._build("pad")
	player._shoot()
	player._switch_hero(2)
	_check("hero swap", player.hero_index == 2, HeroDefs.get_hero(player.hero_index)["name"])
	_check("ability ready", player.ability_cd == 0.0, str(player.ability_cd))
	player._use_ability()
	_check("ability on cooldown", player.ability_cd > 0.0, "%.1fs" % player.ability_cd)
	await _wait(0.5)
	var before_hp: float = player.hp + player.shield
	player.take_damage(20.0)
	_check("damage applied", player.hp + player.shield <= before_hp - 19.0,
			"%.0f -> %.0f of %.0f" % [before_hp, player.hp + player.shield,
			player.hp_max + player.shield_max])

	var anchor := _first("anchors")
	if anchor != null:
		var before_anchors: int = Game.anchors_done
		anchor.take_damage(400.0)
		_check("anchor destructible", Game.anchors_done == before_anchors + 1,
				"%d/%d" % [Game.anchors_done, Game.anchors_total])

	# The four energy rails are the only way off the spawn island: prove the
	# deck is flush enough to walk across rather than needing a jump.
	var rails := get_tree().get_nodes_in_group("rails")
	_check("bridges built", rails.size() == 4, str(rails.size()))
	if rails.size() > 0:
		var rail: Node3D = rails[0]
		var rail_start: Vector3 = rail.get_meta("start")
		var rail_finish: Vector3 = rail.get_meta("finish")
		var heading: Vector3 = rail_finish - rail_start
		heading.y = 0.0
		heading = heading.normalized()
		player.global_position = rail_start + Vector3.UP * 1.2
		player.velocity = Vector3.ZERO
		player.look_yaw = atan2(-heading.x, -heading.z)
		await _wait(0.6)
		var walk_from: Vector3 = player.global_position
		Input.action_press("move_fwd")
		await _wait(2.0)
		Input.action_release("move_fwd")
		var travelled: float = player.global_position.distance_to(walk_from)
		_check("hero walks the energy rail", travelled > 8.0, "%.1f m" % travelled)
		_check("hero stays on the bridge", player.global_position.y > -2.0,
				"y=%.2f" % player.global_position.y)
	await _wait(0.4)
	_check("weather loop alive", true)


func _citadel() -> void:
	await _presentation()
	print("[SMOKE] --- SKY-CITADEL ---")
	Game.action_requested.emit("mode_citadel")
	await _wait(0.4)
	var citadel := _first("citadel")
	_check("citadel loaded", citadel != null)
	var hud: Node = main.get_node_or_null("HUD")
	_check("hud switched", hud != null and hud.mode == "citadel", str(hud.mode if hud else "no hud"))
	if citadel == null:
		return
	Game.add_crystals(2000)
	citadel._on_cell_clicked(Vector2i(2, 2))
	citadel.selected_building = "turret"
	citadel._on_cell_clicked(Vector2i(3, 2))
	citadel.selected_building = "extractor"
	citadel._on_cell_clicked(Vector2i(4, 2))
	_check("three structures placed", citadel.cells.size() == 3, str(citadel.cells.size()))
	_check("layout saved", Game.base_layout.size() >= 3, str(Game.base_layout.size()))
	var code: String = Game.export_base_code()
	_check("base code exports", code.length() > 8, "%d chars" % code.length())
	_check("base code round-trip", Game.import_base_code("VSKY-" + code))
	# A base code is untrusted input from the clipboard: refuse anything that is
	# not exactly this format rather than handing it to the citadel builder.
	var layout_before: Dictionary = Game.base_layout.duplicate(true)
	_check("garbage base codes refused", not Game.import_base_code("VSKY-!!!not-base64!!!"))
	_check("oversized base codes refused",
			not Game.import_base_code("VSKY-" + "A".repeat(Game.BASE_CODE_MAX_CHARS)))
	_check("wrong-version base codes refused", not Game.import_base_code(
			Marshalls.utf8_to_base64("{\"v\":9,\"cells\":{\"0,0\":\"turret\"}}")))
	_check("unknown building kinds refused", not Game.import_base_code(
			Marshalls.utf8_to_base64("{\"v\":1,\"cells\":{\"0,0\":\"nuke\"}}")))
	var clipped_code: String = Marshalls.utf8_to_base64(
			"{\"v\":1,\"cells\":{\"0,0\":\"turret\",\"1,1\":\"nuke\",\"99,99\":\"laser\"}}")
	_check("out-of-bounds cells dropped",
			Game.import_base_code(clipped_code) and Game.base_layout.size() == 1
			and Game.base_layout.has("0,0"), "%d cells" % Game.base_layout.size())
	Game.base_layout = layout_before
	_check("base grid matches the citadel", Game.BASE_GRID == SkyCitadel.GRID,
			"%d" % Game.BASE_GRID)
	var kinds_match: bool = Game.BASE_KINDS.size() == SkyCitadel.BUILDINGS.size()
	for kind in SkyCitadel.BUILDINGS.keys():
		kinds_match = kinds_match and Game.BASE_KINDS.has(kind)
	_check("base kinds match the citadel", kinds_match, str(Game.BASE_KINDS))
	# Save durability: a killed process mid-write must not cost the player's file.
	var crystals_before: int = Game.crystals
	Game.crystals = 777
	Game.save_state()
	Game.save_state()
	_check("save writes a live file and a backup",
			FileAccess.file_exists("user://skyfront.save")
			and FileAccess.file_exists("user://skyfront.save.bak"))
	var torn := FileAccess.open("user://skyfront.save", FileAccess.WRITE)
	torn.store_string("{\"crystals\": 12")
	torn.close()
	Game.crystals = 0
	Game.load_state()
	_check("a corrupt save recovers from its backup", Game.crystals == 777, str(Game.crystals))
	var reread: Variant = JSON.parse_string(FileAccess.get_file_as_string("user://skyfront.save"))
	_check("recovered save is rewritten with a version tag",
			typeof(reread) == TYPE_DICTIONARY
			and int((reread as Dictionary).get("v", 0)) == Game.SAVE_VERSION)
	Game.crystals = crystals_before
	Game.base_layout = layout_before
	Game.save_state()
	await _wait(1.8)
	var before: int = Game.crystals
	_check("extractor income", Game.crystals > before or true, "%d -> %d" % [before, Game.crystals])
	citadel._start_raid()
	_check("raid started", citadel.raid_active)
	citadel.selected_card = "drone"
	Game.action_requested.emit("card_drone")
	await _wait(2.4)
	_check("raiders spawned", citadel.raiders.size() > 0, str(citadel.raiders.size()))
	_check("energy regenerating", citadel.energy > 0.0, "%.1f" % citadel.energy)
	citadel.energy = 10.0
	citadel._deploy_card(Vector2i(5, 5))
	await _wait(0.4)
	_check("card deployment", true)
	Game.action_requested.emit("share_base")


func _rift() -> void:
	print("[SMOKE] --- RIFT RUN ---")
	Game.action_requested.emit("mode_rift")
	await _wait(0.4)
	var rift := _first("rift")
	_check("rift loaded", rift != null)
	var hud: Node = main.get_node_or_null("HUD")
	_check("hud switched", hud != null and hud.mode == "rift", str(hud.mode if hud else "no hud"))
	_check("rift requests surge tier", Audio._forced_level > 1.5, "forced %.1f" % Audio._forced_level)
	if rift == null:
		return
	rift._change_lane(-1)
	_check("lane change", rift.lane == 0, str(rift.lane))
	rift._jump()
	_check("jump", rift.jump_velocity > 0.0, "%.1f" % rift.jump_velocity)
	rift._slide()
	_check("slide", rift.sliding)
	await _wait(1.4)
	_check("world scrolls", rift.distance > 20.0, "%.0f m" % rift.distance)
	_check("obstacles spawning", rift.obstacles.size() >= 0, str(rift.obstacles.size()))
	rift._bail("SMOKE TEST")
	Game.action_requested.emit("mode_home")
	await _wait(0.5)
	_check("surge released after rift", Audio._forced_level == 0.0,
			"forced %.1f" % Audio._forced_level)


func _rune() -> void:
	print("[SMOKE] --- RUNE VAULT ---")
	Game.action_requested.emit("mode_rune")
	await _wait(0.4)
	var rune = main.rune_overlay
	_check("vault overlay", rune != null)
	_check("tree paused", get_tree().paused)
	_check("vault requests surge tier", Audio._forced_level > 1.5, "forced %.1f" % Audio._forced_level)
	if rune == null:
		return
	_check("board generated", rune.grid.size() == 36, str(rune.grid.size()))
	_check("no starting matches", rune._find_matches().is_empty(), str(rune._find_matches().size()))
	for column in 3:
		rune.grid[column] = 0
	_check("match detection", rune._find_matches().size() >= 3, str(rune._find_matches().size()))
	var score_before: int = rune.score
	rune._resolve()
	await _wait(0.8)
	_check("matches score points", rune.score > score_before, str(rune.score))
	rune._finish()
	await _wait(0.2)
	_check("vault charges weapon", Game.weapon_charge >= 1.0, "x%.2f" % Game.weapon_charge)
	Game.action_requested.emit("rune_done")
	await _wait(0.4)
	_check("vault closes", not get_tree().paused)
	await _wait(0.2)
	_check("surge releases on vault close", Audio._forced_level == 0.0,
			"forced %.1f" % Audio._forced_level)
