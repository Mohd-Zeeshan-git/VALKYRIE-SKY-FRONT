class_name HeroRig
extends Node3D

## Procedurally rigged hero built from primitives and animated by a layered
## motion stack rather than one pose lerp:
##   * a locomotion base blended by state weight (idle / run / air / glide) with
##     hip, knee and ankle joints solved from the stride phase,
##   * a footfall roll through heel strike, flat and toe-off that rocks each boot
##     over its own contact point instead of welding the sole to the surface,
##   * a spring-driven squash and stretch that keeps the rig's volume,
##   * anticipation on take-off and a crouched follow-through on landing,
##   * secondary cape motion whose tip trails the body,
##   * additive recoil, flinch and head aim.
## Every layer writes its own joints, so they combine instead of overwriting.

## Emitted the frame a boot plants, with the heel's world position and a 0..1
## strength from the hero's speed. Paired with `toe_off`, so the world can give
## the landing and the push their own sound and marks.
signal heel_strike(at: Vector3, strength: float)

## Emitted the frame a boot leaves its stance: the world position of the ball of
## that foot, and a 0..1 strength from the hero's speed. The rig owns no effects;
## the world layer turns this into dust at that point.
signal toe_off(at: Vector3, strength: float)

const ACCENT_GLOW := 0.8

## Stride timing: a walk cadence at low speed, quicker as the hero sprints.
const STRIDE_BASE := 7.5
const STRIDE_RANGE := 5.5
const HIP_SWING := 0.95
const KNEE_BEND := 1.15
const ARM_SWING := 0.72
const ELBOW_IDLE := 0.3
## How much of the leg's pitch the ankle cancels, keeping the boot on the ground.
const FOOT_LEVEL := 0.85
## Sole geometry in rig space (forward is -Z): how far the sole sits below the
## ankle joint, and how far the heel and the ball of the foot are from it.
const FOOT_SOLE := 0.03
const FOOT_HEEL := 0.13
const FOOT_BALL := 0.14
## Footfall roll: toes up onto the heel at touchdown, heel up over the ball at
## push-off, and the share of the stance each of those two rolls takes.
const HEEL_STRIKE := 0.26
const TOE_OFF := 0.5
const HEEL_STRIKE_END := 0.18
const TOE_OFF_START := 0.62
## Bone lengths of the leg chain, hip to knee and knee to ankle.
const LEG_THIGH := 0.42
const LEG_SHIN := 0.40
const STRETCH_STIFFNESS := 190.0
const STRETCH_DAMPING := 13.0
const CAPE_STIFFNESS := 95.0
const CAPE_DAMPING := 8.5
const TIP_STIFFNESS := 62.0
const TIP_DAMPING := 6.0
const FLINCH_STIFFNESS := 150.0
const FLINCH_DAMPING := 12.0

var hips: Node3D
var spine: Node3D
var neck: Node3D
var body: MeshInstance3D
var chest: MeshInstance3D
var plate: MeshInstance3D
var visor: MeshInstance3D
var crest: MeshInstance3D
var arm_l: Node3D
var arm_r: Node3D
var elbow_l: Node3D
var elbow_r: Node3D
var leg_l: Node3D
var leg_r: Node3D
var knee_l: Node3D
var knee_r: Node3D
var foot_l: Node3D
var foot_r: Node3D
var cape: Node3D
var cape_tip: Node3D
var thruster_l: MeshInstance3D
var thruster_r: MeshInstance3D

var _body_meshes: Array = []
var _accent_meshes: Array = []
## Per-hero silhouette layer (robe, drums, scarf, antenna), rebuilt when the
## squad changes hero. Tracked separately because it is replaced at runtime.
var _style_root: Node3D
var _style_body: Array = []
var _style_accent: Array = []
var _style: String = ""
## Armour primitives that went into the silhouette layer, counted before the
## merge composes them into one mesh.
var style_parts: int = 0
## Merged meshes and which material their single surface wears:
## `[MeshInstance3D, is_accent]`. Merging keeps one mesh per joint per material
## instead of one mesh per plate, which is the whole point of the budget.
var _palette_parts: Array = []
var _body_mat: StandardMaterial3D
var _accent_mat: StandardMaterial3D
var _body_color: Color = Color("#7fe9ff")

# Motion state.
var _stride: float = 0.0
var _breathe: float = 0.0
var _recoil: float = 0.0
var _bank: float = 0.0
var _w_run: float = 0.0
var _w_air: float = 0.0
var _w_glide: float = 0.0
var _stretch: float = 1.0
var _stretch_vel: float = 0.0
var _crouch: float = 0.0
var _flinch: float = 0.0
var _flinch_vel: float = 0.0
var _cape_ang: float = -0.12
var _cape_vel: float = 0.0
var _tip_ang: float = -0.2
var _tip_vel: float = 0.0
var _flare: float = 0.55
## How much of the current pose is being planted onto sampled ground (0..1).
var plant: float = 0.0
## Last slope solved per boot, in radians, already scaled by `plant`.
var ground_pitch_l: float = 0.0
var ground_pitch_r: float = 0.0
var ground_roll_l: float = 0.0
var ground_roll_r: float = 0.0
## Footfall roll per boot as (sole pitch, ankle lift) in radians and metres,
## already blended by the run and plant weights. The pitch follows the stance
## directly; the lift is eased because it moves the leg's IK target.
var foot_roll_l: Vector2 = Vector2.ZERO
var foot_roll_r: Vector2 = Vector2.ZERO
var _stance_l: float = -1.0
var _stance_r: float = -1.0
var _owner_rid: RID = RID()


func _ready() -> void:
	_build()
	set_palette(_body_color, "#8ff5ff")
	_resolve_owner()


func _body_box(parent: Node, size: Vector3, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := MeshKit.box(parent, size, pos, "#7290b8", 0.0, rot)
	_body_meshes.append(mesh)
	return mesh


func _accent_box(parent: Node, size: Vector3, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := MeshKit.box(parent, size, pos, "#7fe9ff", 1.0, rot)
	_accent_meshes.append(mesh)
	return mesh


func _build() -> void:
	hips = Node3D.new()
	hips.name = "Hips"
	hips.position = Vector3(0, 0.92, 0)
	add_child(hips)

	# The spine carries torso, head and arms, so it can twist against the hips
	# (the counter-rotation that stops the whole body turning as one block).
	spine = Node3D.new()
	spine.name = "Spine"
	spine.position = Vector3(0, 0.05, 0)
	hips.add_child(spine)

	# Torso: tapered chest, plate, belt and hip guard.
	body = MeshKit.cylinder(spine, 0.33, 0.26, 0.66, Vector3(0, 0.33, 0), "#7290b8")
	body.scale = Vector3(1.0, 1.0, 0.72)
	_body_meshes.append(body)
	chest = _body_box(spine, Vector3(0.5, 0.28, 0.16), Vector3(0, 0.45, -0.19))
	plate = _accent_box(spine, Vector3(0.3, 0.13, 0.07), Vector3(0, 0.47, -0.28))
	_body_box(spine, Vector3(0.46, 0.18, 0.34), Vector3(0, -0.02, 0))
	_body_box(spine, Vector3(0.32, 0.1, 0.3), Vector3(0, -0.1, 0.26))
	# Chest vents: three louvres that catch the accent light, so the torso reads
	# as machinery rather than a smooth capsule.
	for vent in 3:
		_accent_box(spine, Vector3(0.19 - 0.03 * float(vent), 0.022, 0.02),
				Vector3(0, 0.39 - 0.045 * float(vent), -0.246))
	# Armoured hip skirt: three overlapping tassets a side, fanned outward.
	for side in [-1.0, 1.0]:
		for tasset in 3:
			_body_box(spine, Vector3(0.17, 0.19, 0.035),
					Vector3(0.2 * side, -0.15 - 0.015 * float(tasset),
						-0.1 + 0.11 * float(tasset)),
					Vector3(0, -22.0 * side, 0))


	# Neck and head: its own joint so aim and flinch read on the head alone.
	neck = Node3D.new()
	neck.name = "Neck"
	neck.position = Vector3(0, 0.66, 0)
	spine.add_child(neck)
	var head := MeshKit.sphere(neck, 0.21, Vector3(0, 0.17, 0), "#c9d8ee")
	head.scale = Vector3(1.0, 1.04, 0.94)
	_body_meshes.append(head)
	visor = _accent_box(neck, Vector3(0.28, 0.09, 0.08), Vector3(0, 0.18, -0.17))
	crest = _accent_box(neck, Vector3(0.05, 0.2, 0.22), Vector3(0, 0.35, 0.03))
	# Collar ring under the head and two swept helmet fins: the neck stops being a
	# bare gap between the shoulders and the skull.
	var gorget := MeshKit.cylinder(spine, 0.2, 0.245, 0.1, Vector3(0, 0.62, 0), "#7290b8")
	gorget.scale = Vector3(1.0, 1.0, 0.85)
	_body_meshes.append(gorget)
	_accent_box(neck, Vector3(0.3, 0.028, 0.03), Vector3(0, 0.26, -0.17))
	for side in [-1.0, 1.0]:
		var helmet_fin := _accent_box(neck, Vector3(0.035, 0.16, 0.13),
				Vector3(0.19 * side, 0.28, 0.06), Vector3(0, 0, -18.0 * side))
		helmet_fin.name = "HelmetFin"

	# Pauldrons.
	for side in [-1.0, 1.0]:
		var pauldron := MeshKit.sphere(spine, 0.16, Vector3(0.36 * side, 0.5, 0), "#8fb6dd")
		pauldron.scale = Vector3(1.0, 0.78, 1.0)
		_body_meshes.append(pauldron)
		_accent_box(spine, Vector3(0.18, 0.05, 0.18), Vector3(0.4 * side, 0.6, 0))
		# Shoulder blade sweeping back off the pauldron.
		_accent_box(spine, Vector3(0.045, 0.22, 0.2), Vector3(0.42 * side, 0.66, 0.06),
				Vector3(14, 0, -12.0 * side))

	# Arms: shoulder, upper arm, elbow, forearm and hand.
	for side in [-1.0, 1.0]:
		var arm := Node3D.new()
		arm.name = "ArmL" if side > 0.0 else "ArmR"
		arm.position = Vector3(0.36 * side, 0.41, 0)
		spine.add_child(arm)
		_body_box(arm, Vector3(0.13, 0.32, 0.14), Vector3(0, -0.17, 0))
		var elbow := Node3D.new()
		elbow.name = "ElbowL" if side > 0.0 else "ElbowR"
		elbow.position = Vector3(0, -0.33, 0)
		arm.add_child(elbow)
		_body_box(elbow, Vector3(0.115, 0.3, 0.12), Vector3(0, -0.13, 0))
		_accent_box(elbow, Vector3(0.135, 0.05, 0.135), Vector3(0, 0.02, 0))
		# Forearm bracer with a raised edge, so the arm is not two plain tubes.
		_body_box(elbow, Vector3(0.145, 0.16, 0.155), Vector3(0, -0.1, 0))
		_accent_box(elbow, Vector3(0.15, 0.025, 0.16), Vector3(0, -0.19, 0))
		_body_box(elbow, Vector3(0.12, 0.12, 0.14), Vector3(0, -0.31, 0))
		_accent_box(elbow, Vector3(0.1, 0.02, 0.06), Vector3(0, -0.31, -0.06))
		if side > 0.0:
			arm_l = arm
			elbow_l = elbow
		else:
			arm_r = arm
			elbow_r = elbow

	# Legs: hip, thigh, knee, shin, ankle and boot.
	for side in [-1.0, 1.0]:
		var leg := Node3D.new()
		leg.name = "LegL" if side > 0.0 else "LegR"
		leg.position = Vector3(0.16 * side, 0.0, 0)
		hips.add_child(leg)
		_body_box(leg, Vector3(0.17, 0.42, 0.18), Vector3(0, -0.21, 0))
		var knee := Node3D.new()
		knee.name = "KneeL" if side > 0.0 else "KneeR"
		knee.position = Vector3(0, -0.42, 0)
		leg.add_child(knee)
		_body_box(knee, Vector3(0.15, 0.4, 0.16), Vector3(0, -0.2, 0))
		_accent_box(knee, Vector3(0.16, 0.05, 0.17), Vector3(0, -0.01, 0))
		# Knee cop and shin guard: a hard plate over the joint and a raised ridge
		# down the shin, which is what sells a leg as armoured.
		_body_box(knee, Vector3(0.17, 0.12, 0.1), Vector3(0, -0.02, -0.11))
		_accent_box(knee, Vector3(0.06, 0.16, 0.03), Vector3(0, -0.18, -0.09))
		var foot := Node3D.new()
		foot.name = "FootL" if side > 0.0 else "FootR"
		foot.position = Vector3(0, -0.4, 0)
		knee.add_child(foot)
		_body_box(foot, Vector3(0.22, 0.14, 0.34), Vector3(0, 0.04, -0.04))
		# Ankle ring and a steel toe cap: the boot gets a silhouette instead of a
		# single box, and the toe gives the foot plant a visible leading edge.
		_body_box(foot, Vector3(0.19, 0.06, 0.2), Vector3(0, 0.115, 0.02))
		_accent_box(foot, Vector3(0.21, 0.06, 0.05), Vector3(0, 0.0, -0.19))
		if side > 0.0:
			leg_l = leg
			knee_l = knee
			foot_l = foot
		else:
			leg_r = leg
			knee_r = knee
			foot_r = foot

	# Cape hinges at the shoulders; the tip adds a second segment of sway.
	cape = Node3D.new()
	cape.position = Vector3(0, 0.53, 0.17)
	spine.add_child(cape)
	_accent_box(cape, Vector3(0.46, 0.34, 0.04), Vector3(0, -0.16, 0.02))
	cape_tip = Node3D.new()
	cape_tip.position = Vector3(0, -0.3, 0.02)
	cape.add_child(cape_tip)
	_accent_box(cape_tip, Vector3(0.5, 0.32, 0.04), Vector3(0, -0.15, 0.03))
	_accent_box(cape_tip, Vector3(0.54, 0.3, 0.04), Vector3(0, -0.44, 0.06))

	# Jetpack with two downward thrusters.
	_body_box(spine, Vector3(0.38, 0.34, 0.18), Vector3(0, 0.33, 0.3))
	thruster_l = MeshKit.cylinder(spine, 0.0, 0.09, 0.24, Vector3(0.13, 0.1, 0.34), "#7fe9ff", 2.0)
	thruster_l.rotation_degrees = Vector3(180, 0, 0)
	thruster_r = MeshKit.cylinder(spine, 0.0, 0.09, 0.24, Vector3(-0.13, 0.1, 0.34), "#7fe9ff", 2.0)
	thruster_r.rotation_degrees = Vector3(180, 0, 0)
	# Back fins either side of the pack, angled out, plus a glow seam along it.
	for side in [-1.0, 1.0]:
		_accent_box(spine, Vector3(0.035, 0.3, 0.17), Vector3(0.215 * side, 0.36, 0.4),
				Vector3(0, 0, 16.0 * side))
	_accent_box(spine, Vector3(0.3, 0.02, 0.02), Vector3(0, 0.16, 0.395))
	_accent_meshes.append(thruster_l)
	_accent_meshes.append(thruster_r)

	_merge_static()
	set_palette(_body_color, "#8ff5ff")


## Bakes every still decoration on a joint into one mesh per material, while
## the four parts that animate on their own (the flash-tinted torso, the accent
## plate and the two flared thrusters) stay separate. Geometry is unchanged;
## only the number of draw calls drops.
func _merge_static() -> void:
	var keep: Array = [body, plate, thruster_l, thruster_r]
	for joint in [spine, neck, arm_l, arm_r, elbow_l, elbow_r, leg_l, leg_r,
			knee_l, knee_r, foot_l, foot_r, cape, cape_tip]:
		_merge_group(joint, keep)
	# These three were merged into the spine mesh, so the references must not
	# survive as pointers to freed nodes.
	chest = null
	visor = null
	crest = null


## One draw call per material per joint. `SurfaceTool` bakes each child's own
## transform into the vertices, so the merged result sits exactly where the
## separate plates did.
func _merge_group(parent: Node3D, keep: Array) -> void:
	if parent == null:
		return
	var tools: Array = [null, null]
	var counts: Array = [0, 0]
	var used: Array = []
	for child in parent.get_children():
		var mesh_instance := child as MeshInstance3D
		if mesh_instance == null or mesh_instance.mesh == null or keep.has(mesh_instance):
			continue
		var accent: bool = _accent_meshes.has(mesh_instance) or _style_accent.has(mesh_instance)
		var slot: int = 1 if accent else 0
		if tools[slot] == null:
			var tool := SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[slot] = tool
		(tools[slot] as SurfaceTool).append_from(mesh_instance.mesh, 0, mesh_instance.transform)
		counts[slot] = int(counts[slot]) + 1
		used.append(mesh_instance)
	for slot in 2:
		var tool := tools[slot] as SurfaceTool
		if tool == null or int(counts[slot]) == 0:
			continue
		var merged := MeshInstance3D.new()
		merged.name = "MergedAccent" if slot == 1 else "MergedArmour"
		merged.mesh = tool.commit()
		parent.add_child(merged)
		_palette_parts.append([merged, slot == 1])
	for mesh_instance in used:
		if mesh_instance.get_parent() != null:
			mesh_instance.get_parent().remove_child(mesh_instance)
		mesh_instance.free()
	_body_meshes.clear()
	_accent_meshes.clear()
	_style_body.clear()
	_style_accent.clear()


## Visible mesh instances on the rig. This is the draw-call estimate: every one
## is a node the renderer has to submit for the hero (and again for its shadow).
func part_count() -> int:
	return _collect_meshes(self).size()


## Surfaces across those meshes. Two surfaces of one mesh still cost two draws,
## so this is the number that actually tracks the renderer's work.
func surface_count() -> int:
	var total: int = 0
	for mesh_instance in _collect_meshes(self):
		total += (mesh_instance as MeshInstance3D).mesh.get_surface_count()
	return total


## Vertices on the rig, the measure of how much armour is still there after the
## merge has collapsed it into fewer meshes.
func vertex_count() -> int:
	var total: int = 0
	for mesh_instance in _collect_meshes(self):
		var mesh: Mesh = (mesh_instance as MeshInstance3D).mesh
		for surface in mesh.get_surface_count():
			var arrays: Array = mesh.surface_get_arrays(surface)
			if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] != null:
				total += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return total


func _collect_meshes(node: Node) -> Array:
	var found: Array = []
	for child in node.get_children():
		if child is MeshInstance3D:
			found.append(child)
		found.append_array(_collect_meshes(child))
	return found


## Per-hero silhouette so the squad reads as four characters rather than four
## recolours of one body: a mage's robe panels, a gunner's ammo drums and heavy
## greaves, a duelist's trailing scarf, a sniper's long antenna and optic.
## Idempotent — changing hero replaces the whole layer.
func apply_style(style: String) -> void:
	if style == _style and _style_root != null:
		return
	_style = style
	if _style_root != null and is_instance_valid(_style_root):
		if _style_root.get_parent() != null:
			_style_root.get_parent().remove_child(_style_root)
		_style_root.free()
	_style_body.clear()
	_style_accent.clear()
	_style_root = Node3D.new()
	_style_root.name = "Style"
	spine.add_child(_style_root)
	style_parts = 0
	match style:
		"kaida":
			# Robe: six long panels hanging off the hips, fanned and layered.
			for i in 6:
				var angle: float = -PI * 0.5 + PI * float(i) / 5.0
				var panel := _style_accent_box(Vector3(0.15, 0.62, 0.03),
						Vector3(cos(angle) * 0.26, -0.42, sin(angle) * 0.2),
						Vector3(0, rad_to_deg(angle) * 0.25, 0))
				panel.name = "RobePanel"
			_style_accent_box(Vector3(0.34, 0.1, 0.03), Vector3(0, -0.2, -0.24))
			# Shoulder fins and a floating focus shard above the pack.
			for side in [-1.0, 1.0]:
				_style_accent_box(Vector3(0.03, 0.34, 0.26),
						Vector3(0.44 * side, 0.62, 0.02), Vector3(0, 0, -26.0 * side))
			var shard := MeshKit.cylinder(_style_root, 0.0, 0.09, 0.36,
					Vector3(0, 0.78, 0.3), "#bff4ff", 1.8)
			_style_accent.append(shard)
		"vulcan":
			# Ammo drums on the pack and slab greaves over the shins.
			for side in [-1.0, 1.0]:
				var drum := MeshKit.cylinder(_style_root, 0.16, 0.16, 0.34,
						Vector3(0.27 * side, 0.3, 0.34), "#c9d8ee")
				drum.rotation_degrees = Vector3(90, 0, 0)
				_style_body.append(drum)
				_style_accent_box(Vector3(0.19, 0.05, 0.19), Vector3(0.27 * side, 0.3, 0.52))
				_style_body_box(Vector3(0.2, 0.3, 0.22), Vector3(0.16 * side, -0.26, 0))
			_style_body_box(Vector3(0.44, 0.14, 0.3), Vector3(0, 0.5, -0.2))
			_style_accent_box(Vector3(0.3, 0.03, 0.04), Vector3(0, 0.57, -0.34))
		"nyx":
			# Scarf: two ribbons hinged at the collar, trailing back and down.
			for i in 2:
				_style_accent_box(Vector3(0.13, 0.5 - 0.1 * float(i), 0.025),
						Vector3(-0.1 + 0.2 * float(i), -0.28, 0.28),
						Vector3(-20, 8.0 * float(i) - 4.0, 6))
			# Twin blade sheaths crossed on the back.
			for side in [-1.0, 1.0]:
				var sheath := _style_body_box(Vector3(0.06, 0.7, 0.05),
						Vector3(0.13 * side, 0.28, 0.34), Vector3(0, 0, 22.0 * side))
				sheath.name = "Sheath"
				_style_accent_box(Vector3(0.075, 0.06, 0.06), Vector3(0.29 * side, 0.56, 0.34))
			_style_accent_box(Vector3(0.24, 0.05, 0.03), Vector3(0, 0.4, -0.24))
		"echo":
			# Long antenna, side optic and a stiff targeting vane on the pack.
			var antenna := MeshKit.cylinder(_style_root, 0.0, 0.012, 0.7,
					Vector3(0.16, 0.85, 0.02), "#ffe9a8", 1.6)
			antenna.rotation_degrees = Vector3(0, 0, -8)
			_style_accent.append(antenna)
			var optic := MeshKit.cylinder(_style_root, 0.05, 0.06, 0.26,
					Vector3(0.2, 0.2, -0.16), "#ffd166", 1.2)
			optic.rotation_degrees = Vector3(90, 0, 0)
			_style_accent.append(optic)
			_style_body_box(Vector3(0.03, 0.34, 0.4), Vector3(-0.24, 0.42, 0.4), Vector3(0, 0, 18))
			_style_accent_box(Vector3(0.02, 0.06, 0.36), Vector3(-0.3, 0.6, 0.4), Vector3(0, 0, 18))
	style_parts = _style_body.size() + _style_accent.size()
	_merge_group(_style_root, [])
	# Entries that pointed into the replaced style layer are gone now.
	_palette_parts = _palette_parts.filter(func(entry): return is_instance_valid(entry[0]))
	set_palette(_body_color, Color(_accent_mat.emission).to_html(false) if _accent_mat != null else "#8ff5ff")


func _style_body_box(size: Vector3, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := MeshKit.box(_style_root, size, pos, "#7290b8", 0.0, rot)
	_style_body.append(mesh)
	return mesh


func _style_accent_box(size: Vector3, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := MeshKit.box(_style_root, size, pos, "#7fe9ff", 1.0, rot)
	_style_accent.append(mesh)
	return mesh


## Number of articulated joints, for tests and metering.
func joint_count() -> int:
	return 9


func set_palette(color: Color, accent_hex: String) -> void:
	_body_color = color
	if _body_mat == null:
		_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = color
	_body_mat.roughness = 0.45
	_body_mat.metallic = 0.15
	_body_mat.emission_enabled = true
	_body_mat.emission = color
	_body_mat.emission_energy_multiplier = 0.22
	if body != null:
		body.material_override = _body_mat
	if _accent_mat == null:
		_accent_mat = StandardMaterial3D.new()
	_accent_mat.albedo_color = Color(accent_hex)
	_accent_mat.roughness = 0.35
	_accent_mat.emission_enabled = true
	_accent_mat.emission = Color(accent_hex)
	_accent_mat.emission_energy_multiplier = ACCENT_GLOW
	for mesh in [plate, thruster_l, thruster_r]:
		if mesh != null:
			(mesh as MeshInstance3D).material_override = _accent_mat
	for part in _palette_parts:
		var merged := part[0] as MeshInstance3D
		if is_instance_valid(merged):
			merged.set_surface_override_material(0, _accent_mat if part[1] else _body_mat)


func flash() -> void:
	if _body_mat == null:
		return
	var tween := create_tween()
	tween.tween_property(_body_mat, "albedo_color", Color(1, 1, 1), 0.05)
	tween.tween_property(_body_mat, "albedo_color", _body_color, 0.2)


## Firing recoil: the firing arm kicks and the elbow folds, then the spring past
## the shoulder absorbs it. Layered on top of whatever the arms are doing.
func recoil() -> void:
	_recoil = 1.0


## Take-off anticipation. The legs snap straight and the rig stretches up, so
## the push-off reads as a transfer of energy rather than the feet simply
## leaving the ground. It starts on the input frame, never before it.
func jump() -> void:
	_stretch_vel += 3.0
	_crouch = maxf(_crouch, 0.35)


## Landing follow-through: `impact` scales the squash (1.0 is a normal jump
## height). Knees fold, the torso compresses and the head dips a beat later.
func land(impact: float = 1.0) -> void:
	var force: float = clampf(impact, 0.3, 2.0)
	_stretch_vel -= force * 3.4
	_crouch = minf(1.0, _crouch + force * 0.55)
	_flinch_vel += force * 0.9


## Taking a hit turns the head and chest away from the blow, then settles.
func flinch(amount: float = 1.0) -> void:
	_flinch_vel += clampf(amount, 0.2, 2.0) * 2.6


func _approach(current: float, target: float, delta: float, rate: float) -> float:
	return lerpf(current, target, 1.0 - exp(-rate * delta))


## One step of a damped spring, integrated with exponential damping so it stays
## stable at any frame length. Returns (value, velocity).
func _spring(value: float, velocity: float, target: float, stiffness: float,
		damping: float, delta: float) -> Vector2:
	velocity += (target - value) * stiffness * delta
	velocity *= exp(-damping * delta)
	return Vector2(value + velocity * delta, velocity)


## Procedural animation. `turning` is the yaw rate in radians/second,
## `vertical_speed` is the hero's Y velocity and `aim_pitch` their look pitch.
func animate(delta: float, planar_speed: float, top_speed: float, on_floor: bool,
		gliding: bool, turning: float, alive: bool, vertical_speed: float = 0.0,
		aim_pitch: float = 0.0) -> void:
	if not alive or arm_l == null:
		return
	_breathe += delta * 1.6
	var cadence: float = clampf(planar_speed / maxf(top_speed, 1.0), 0.0, 1.4)
	var moving: bool = on_floor and planar_speed > 0.3

	# State weights, damped so a jump or glide blends out of the run instead of
	# cutting to a new pose on one frame.
	_w_run = _approach(_w_run, 1.0 if moving else 0.0, delta, 9.0)
	_w_air = _approach(_w_air, 0.0 if on_floor else 1.0, delta, 6.0)
	_w_glide = _approach(_w_glide, 1.0 if gliding else 0.0, delta, 5.0)
	if moving:
		_stride += delta * (STRIDE_BASE + cadence * STRIDE_RANGE)

	var gait: float = _w_run * (1.0 - _w_glide)
	var swing_l: float = sin(_stride)
	var swing_r: float = sin(_stride + PI)

	# --- legs -------------------------------------------------------------
	# Hip swing carries the stride. The knee bends through the passing pose and
	# is straight at contact, so it never hyperextends: knee rotation is always
	# backwards (negative X), which is what stops the "straight-legged puppet".
	var hip_l: float = swing_l * HIP_SWING * gait + _w_air * 0.55 - _w_glide * 0.18
	var hip_r: float = swing_r * HIP_SWING * gait - _w_air * 0.3 + _w_glide * 0.1
	var knee_angle_l: float = -(KNEE_BEND * maxf(0.0, -cos(_stride)) * gait
			+ _w_air * 0.95 + _w_glide * 0.3)
	var knee_angle_r: float = -(KNEE_BEND * maxf(0.0, -cos(_stride + PI)) * gait
			+ _w_air * 0.35 + _w_glide * 0.22)
	# Landing crouch folds both knees and tips the hips forward.
	hip_l += _crouch * 0.45
	hip_r += _crouch * 0.45
	knee_angle_l -= _crouch * 0.85
	knee_angle_r -= _crouch * 0.85
	hips.position.y = 0.92 - _crouch * 0.16
	_pose_axis(leg_l, hip_l, delta, 16.0)
	_pose_axis(leg_r, hip_r, delta, 16.0)
	_pose_axis(knee_l, knee_angle_l, delta, 16.0)
	_pose_axis(knee_r, knee_angle_r, delta, 16.0)

	# --- foot planting ------------------------------------------------------
	# Each boot samples the ground beneath it. The pelvis drops to whichever boot
	# is lower, the other leg folds to reach its own ground, and each sole turns
	# onto that surface's normal, so the hero stands on slopes and pocket ramps
	# instead of only reading correctly on a flat deck.
	plant = _approach(plant, 1.0 if on_floor and not gliding else 0.0, delta, 10.0)
	var drop: float = 0.0
	ground_pitch_l = 0.0
	ground_pitch_r = 0.0
	ground_roll_l = 0.0
	ground_roll_r = 0.0
	# Footfall roll: each boot travels heel strike -> flat -> toe-off across its
	# stance. The roll state eases rather than switching on the stance edge, so
	# the sole relaxing as the foot leaves the deck does not pop.
	var stance_l: float = stance_progress(_stride)
	var stance_r: float = stance_progress(_stride + PI)
	var roll_weight: float = gait * plant
	var roll_l: Vector2 = foot_roll_pose(stance_l, roll_weight)
	var roll_r: Vector2 = foot_roll_pose(stance_r, roll_weight)
	# The pitch is taken straight from the stance: the boot pose is already
	# smoothed, and easing it again would flatten the short heel strike. The lift
	# drives the IK target, where a one-frame step would pop the knee, so that is
	# eased instead.
	var lift_ease: float = minf(1.0, delta * 45.0)
	foot_roll_l = Vector2(roll_l.x, lerpf(foot_roll_l.y, roll_l.y, lift_ease))
	foot_roll_r = Vector2(roll_r.x, lerpf(foot_roll_r.y, roll_r.y, lift_ease))
	# Toe-off is the frame a boot leaves its stance: the ball is still on the deck,
	# so that is the point the ground actually gets pushed. Only on real ground and
	# only while running, so a hero standing still never kicks up anything.
	if on_floor and plant > 0.5:
		var push: float = clampf(planar_speed / maxf(top_speed, 1.0), 0.0, 1.0)
		# Entering the stance is the heel strike, leaving it is the toe-off; the
		# hero's weight lands on the heel first and rolls off the ball last.
		if _stance_l < 0.0 and stance_l >= 0.0:
			heel_strike.emit(foot_l.to_global(Vector3(0.0, -FOOT_SOLE, FOOT_HEEL)), push)
		if _stance_r < 0.0 and stance_r >= 0.0:
			heel_strike.emit(foot_r.to_global(Vector3(0.0, -FOOT_SOLE, FOOT_HEEL)), push)
		if _stance_l >= 0.0 and stance_l < 0.0:
			toe_off.emit(foot_l.to_global(Vector3(0.0, -FOOT_SOLE, -FOOT_BALL)), push)
		if _stance_r >= 0.0 and stance_r < 0.0:
			toe_off.emit(foot_r.to_global(Vector3(0.0, -FOOT_SOLE, -FOOT_BALL)), push)
	_stance_l = stance_l
	_stance_r = stance_r
	if plant > 0.01 and on_floor:
		var hit_l: Dictionary = _ground_sample(-0.16)
		var hit_r: Dictionary = _ground_sample(0.16)
		var lift_l: float = clampf(to_local(hit_l["position"] as Vector3).y, -0.4, 0.45) \
				if not hit_l.is_empty() else 0.0
		var lift_r: float = clampf(to_local(hit_r["position"] as Vector3).y, -0.4, 0.45) \
				if not hit_r.is_empty() else 0.0
		# The pelvis follows the lower boot and never rises above its neutral
		# height, so the downhill leg can stay inside its reach; the boot on
		# higher ground is solved onto its own surface instead.
		var lowest: float = minf(lift_l, lift_r)
		drop = clampf(lowest, -0.28, 0.0) * plant
		# Feet that are planted take the ground correction; a swinging foot keeps
		# the lift the run cycle gave it. Standing still, both feet are planted.
		var contact_l: float = lerpf(1.0, clampf(-cos(_stride), 0.0, 1.0), gait)
		var contact_r: float = lerpf(1.0, clampf(-cos(_stride + PI), 0.0, 1.0), gait)
		# The roll lift raises the ankle by exactly what the heel or ball pivot
		# costs, so the contacted point stays on the deck and the knee folds to
		# absorb the difference.
		_solve_planted_leg(leg_l, knee_l, lift_l - drop + foot_roll_l.y,
				contact_l * plant, 1.0, hit_l)
		_solve_planted_leg(leg_r, knee_r, lift_r - drop + foot_roll_r.y,
				contact_r * plant, -1.0, hit_r)
		if not hit_l.is_empty():
			var slope_l: Vector2 = slope_angles(global_transform.basis.inverse()
					* (hit_l["normal"] as Vector3))
			ground_pitch_l = slope_l.x * plant
			ground_roll_l = slope_l.y * plant
		if not hit_r.is_empty():
			var slope_r: Vector2 = slope_angles(global_transform.basis.inverse()
					* (hit_r["normal"] as Vector3))
			ground_pitch_r = slope_r.x * plant
			ground_roll_r = slope_r.y * plant
	hips.position.y += drop

	# The ankle cancels most of the leg's pitch so the sole stays with the ground
	# through the step, the sampled slope then turns the sole onto the surface
	# itself, and the footfall roll rocks it over heel, sole and ball; in the air
	# the toes point instead.
	var ankle_l: float = -(leg_l.rotation.x + knee_l.rotation.x) * FOOT_LEVEL \
			* (1.0 - _w_air * 0.7) - _w_air * 0.22
	var ankle_r: float = -(leg_r.rotation.x + knee_r.rotation.x) * FOOT_LEVEL \
			* (1.0 - _w_air * 0.7) - _w_air * 0.22
	_pose_axis(foot_l, ankle_l + ground_pitch_l + foot_roll_l.x, delta, 18.0)
	_pose_axis(foot_r, ankle_r + ground_pitch_r + foot_roll_r.x, delta, 18.0)
	foot_l.rotation.z = lerpf(foot_l.rotation.z, ground_roll_l, minf(1.0, delta * 16.0))
	foot_r.rotation.z = lerpf(foot_r.rotation.z, ground_roll_r, minf(1.0, delta * 16.0))

	# --- arms ------------------------------------------------------------
	var arm_l_target: float = -swing_l * ARM_SWING * gait - _w_air * 0.8 - _w_glide * 1.15
	var arm_r_target: float = -swing_r * ARM_SWING * gait - _w_air * 0.8 - _w_glide * 1.15
	var elbow_target: float = ELBOW_IDLE + gait * 0.4 + _w_air * 0.55 + _w_glide * 0.3
	_pose_axis(arm_l, arm_l_target, delta, 14.0)
	_pose_axis(arm_r, arm_r_target, delta, 14.0)
	# The elbow lags the shoulder slightly: its weight is lower, so it arrives
	# after the upper arm rather than with it.
	_pose_axis(elbow_l, elbow_target * 0.85, delta, 10.0)
	_pose_axis(elbow_r, elbow_target, delta, 10.0)

	# --- torso, spine twist and head stabilisation -------------------------
	var lean: float = clampf(cadence * 0.2, 0.0, 0.26) if on_floor else 0.0
	rotation.x = lerp_angle(rotation.x, lean, minf(1.0, delta * 6.0))
	_bank = lerp_angle(_bank, clampf(-turning * 0.5, -0.38, 0.38), minf(1.0, delta * 6.0))
	rotation.z = _bank
	# Hips counter-roll against the bank so the torso stays over the feet.
	hips.rotation.z = -_bank * 0.3
	# The spine twists against the stride; the head cancels most of that twist so
	# the hero keeps looking where the player aims.
	var twist: float = swing_l * 0.16 * gait
	spine.rotation.y = lerp_angle(spine.rotation.y, twist, minf(1.0, delta * 10.0))
	neck.rotation.y = lerp_angle(neck.rotation.y, -spine.rotation.y * 0.7, minf(1.0, delta * 12.0))
	# Flinch: head and chest recoil, the head a beat after the chest.
	var flinch_state: Vector2 = _spring(_flinch, _flinch_vel, 0.0,
			FLINCH_STIFFNESS, FLINCH_DAMPING, delta)
	_flinch = flinch_state.x
	_flinch_vel = flinch_state.y
	spine.rotation.x = -_flinch * 0.22
	neck.rotation.x = _approach(neck.rotation.x,
			clampf(aim_pitch * 0.5, -0.45, 0.35) + sin(_breathe) * 0.012 - _flinch * 0.4,
			delta, 9.0)

	# --- weight: squash and stretch ---------------------------------------
	# The spring pulls the rig back to its neutral height, overshoots a little,
	# and x/z take the inverse square root of y, so the volume stays put and the
	# character compresses instead of inflating.
	_stretch_vel += (1.0 - _stretch) * STRETCH_STIFFNESS * delta
	_stretch_vel *= exp(-STRETCH_DAMPING * delta)
	_stretch += _stretch_vel * delta
	var height: float = clampf(_stretch, 0.82, 1.2)
	var width: float = 1.0 / sqrt(height)
	hips.scale = Vector3(width, height, width)
	_crouch = maxf(0.0, _crouch - delta * 2.6)

	# --- secondary motion: the cape ----------------------------------------
	# Both cape segments are damped springs rather than sine sway, so they react
	# to the hero's real acceleration: the tip lags the root (overlap) and the
	# whole cloth lifts when the hero drops.
	var trail: float = clampf(planar_speed / maxf(top_speed, 1.0), 0.0, 1.0)
	var rise: float = clampf(-vertical_speed / 14.0, -1.0, 1.0)
	var turn_sway: float = clampf(turning, -1.6, 1.6) * 0.1
	var cape_target: float = -0.12 - trail * 0.55 - rise * 0.22 - turn_sway \
			+ sin(_breathe * 0.8) * 0.04
	var cape_state: Vector2 = _spring(_cape_ang, _cape_vel, cape_target,
			CAPE_STIFFNESS, CAPE_DAMPING, delta)
	_cape_ang = cape_state.x
	_cape_vel = cape_state.y
	cape.rotation.x = _cape_ang
	var tip_state: Vector2 = _spring(_tip_ang, _tip_vel, _cape_ang * 1.25 - 0.05,
			TIP_STIFFNESS, TIP_DAMPING, delta)
	_tip_ang = tip_state.x
	_tip_vel = tip_state.y
	cape_tip.rotation.x = _tip_ang

	# --- additive: recoil, bob and thrusters -------------------------------
	_recoil = maxf(0.0, _recoil - delta * 6.0)
	arm_r.rotation.x += _recoil * 0.7
	arm_l.rotation.x += _recoil * 0.18
	elbow_r.rotation.x += _recoil * 0.55
	position.y = absf(sin(_stride)) * 0.045 * gait if on_floor else 0.0

	var flare_target: float = 1.6 if (gliding or not on_floor) else 0.55
	_flare = _approach(_flare, flare_target, delta, 8.0)
	thruster_l.scale = Vector3(1.0, _flare, 1.0)
	thruster_r.scale = Vector3(1.0, _flare, 1.0)


## Slope of a surface normal as the sole's (pitch, roll) in rig space. A flat
## normal solves to zero, so level ground leaves the boot exactly level.
func slope_angles(normal: Vector3) -> Vector2:
	if normal.length_squared() < 0.0001:
		return Vector2.ZERO
	var n: Vector3 = normal.normalized()
	return Vector2(atan2(n.z, n.y), -atan2(n.x, n.y))


## How far through its stance one boot is at `phase` radians of the stride: 0 at
## heel strike, 0.5 flat under the hips, 1 at toe-off. Negative while the foot
## is swinging, which is what keeps the roll off the airborne foot.
func stance_progress(phase: float) -> float:
	var p: float = fposmod(phase, TAU)
	# The stance runs from touchdown (leg furthest forward) to toe-off (furthest
	# back), which is where the contact weighting already peaks.
	if p < PI * 0.5 or p > PI * 1.5:
		return -1.0
	return (p - PI * 0.5) / PI


## Footfall roll for one boot as (sole pitch, ankle lift). `progress` comes from
## stance_progress() and `weight` blends the roll in with the run and the plant.
##   * heel strike: the toes come up and the boot rocks down onto its heel,
##   * flat: the sole lies on the surface through mid-stance,
##   * toe-off: the heel peels away and the boot rolls up over the ball.
## The lift is the height the ankle has to gain to keep the contacted point on
## the deck while the sole turns about it, so the boot rocks over its contact
## instead of rotating rigidly under the leg and driving through the floor.
func foot_roll_pose(progress: float, weight: float) -> Vector2:
	if progress < 0.0 or weight <= 0.001:
		return Vector2.ZERO
	var p: float = clampf(progress, 0.0, 1.0)
	var pitch: float = 0.0
	var pivot: float = 0.0
	if p < HEEL_STRIKE_END:
		# Eased out of the strike: the boot decelerates as the sole arrives.
		var t: float = 1.0 - p / HEEL_STRIKE_END
		pitch = -HEEL_STRIKE * t * t
		pivot = FOOT_HEEL
	elif p > TOE_OFF_START:
		# Eased into the push: the heel peels faster as the ball takes over.
		var t: float = (p - TOE_OFF_START) / (1.0 - TOE_OFF_START)
		pitch = TOE_OFF * t * t
		pivot = -FOOT_BALL
	var lift: float = FOOT_SOLE * cos(pitch) - pivot * sin(pitch) - FOOT_SOLE
	return Vector2(pitch * weight, lift * weight)


## Analytic two-bone solve for one leg. `target` is the ankle position in the
## leg's own space (x = forward/-Z offset, y = height), and `pole` gives the
## direction the knee should lead: in front of the chord folds it forward,
## behind folds it backward. Returns (hip angle, knee angle) in radians, with
## the knee angle always folding against the pole so it never hyperextends.
func solve_leg(target: Vector2, pole: Vector3) -> Vector2:
	var forward: float = -target.x
	var down: float = -target.y
	var reach: float = sqrt(forward * forward + down * down)
	reach = clampf(reach, absf(LEG_THIGH - LEG_SHIN) + 0.02, LEG_THIGH + LEG_SHIN - 0.004)
	var chord: float = atan2(forward, down)
	var cos_knee: float = clampf((LEG_THIGH * LEG_THIGH + LEG_SHIN * LEG_SHIN
			- reach * reach) / (2.0 * LEG_THIGH * LEG_SHIN), -1.0, 1.0)
	var cos_hip: float = clampf((LEG_THIGH * LEG_THIGH + reach * reach
			- LEG_SHIN * LEG_SHIN) / (2.0 * LEG_THIGH * reach), -1.0, 1.0)
	var bend: float = 1.0 if pole.z <= 0.0 else -1.0
	return Vector2(chord + bend * acos(cos_hip), -bend * (PI - acos(cos_knee)))


## Knee pole in rig space: forward along the hips, splayed outward per side, and
## tilted by the sampled ground normal, so on a slope the knee folds away from
## the surface the way a standing knee does rather than into it.
func knee_pole(side: float, normal_local: Vector3 = Vector3.UP) -> Vector3:
	var pole := Vector3(0.35 * side, 0.0, -1.0) + Vector3(normal_local.x, 0.0,
			normal_local.z) * 0.5
	# The knee must always lead forward: a pole that has rotated behind the leg
	# would fold the joint the wrong way.
	pole.z = minf(pole.z, -0.25)
	return pole.normalized()


## Pull one planted ankle onto its ground height with the two-bone solve, keeping
## the stride placement the animation chose and blending by `weight` (contact
## times plant), so a swinging foot is untouched.
func _solve_planted_leg(leg: Node3D, knee: Node3D, rise: float, weight: float,
		side: float, hit: Dictionary) -> void:
	if weight <= 0.01:
		return
	var a1: float = leg.rotation.x
	var a2: float = a1 + knee.rotation.x
	var stride_z: float = -(LEG_THIGH * sin(a1) + LEG_SHIN * sin(a2))
	var ankle_y: float = -(LEG_THIGH * cos(a1) + LEG_SHIN * cos(a2))
	var normal_local: Vector3 = Vector3.UP
	if not hit.is_empty():
		normal_local = global_transform.basis.inverse() * (hit["normal"] as Vector3)
	var solved: Vector2 = solve_leg(Vector2(stride_z, ankle_y + rise),
			knee_pole(side, normal_local))
	leg.rotation.x = lerpf(leg.rotation.x, solved.x, weight)
	knee.rotation.x = lerpf(knee.rotation.x, solved.y, weight)


## Raycast the ground under one boot, ignoring anything that is not walkable.
func _ground_sample(x_off: float) -> Dictionary:
	var from: Vector3 = to_global(Vector3(x_off, 0.55, 0.0))
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 1.5)
	query.collide_with_areas = false
	query.hit_from_inside = false
	if _owner_rid.is_valid():
		query.exclude = [_owner_rid]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	var collider: Object = hit["collider"]
	if not (collider is Node):
		return {}
	var node := collider as Node
	if node.is_in_group("islands") or node.is_in_group("structures"):
		return hit
	return {}


## The body this rig rides on, excluded from its own ground rays.
func _resolve_owner() -> void:
	var node: Node = get_parent()
	while node != null and not (node is CollisionObject3D):
		node = node.get_parent()
	if node is CollisionObject3D:
		_owner_rid = (node as CollisionObject3D).get_rid()


func _pose_axis(limb: Node3D, x: float, delta: float, rate: float) -> void:
	if limb == null:
		return
	limb.rotation.x = lerpf(limb.rotation.x, x, minf(1.0, delta * rate))
