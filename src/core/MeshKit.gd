class_name MeshKit
extends RefCounted

## Procedural, low-poly kitbashing helpers.
## Everything the game renders is built from these few primitives so the same
## pieces can be reused across the archipelago, the arena and the Sky-Citadel.

static var _materials: Dictionary = {}


static func material(color_hex: String, glow: float = 0.0, roughness: float = 0.8) -> StandardMaterial3D:
	var key: String = color_hex + "|" + str(glow) + "|" + str(roughness)
	if _materials.has(key):
		return _materials[key]
	var mat := StandardMaterial3D.new()
	var color := Color(color_hex)
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = 0.05
	if glow > 0.0:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = glow
	_materials[key] = mat
	return mat


static func box(parent: Node, size: Vector3, pos: Vector3, color_hex: String, glow: float = 0.0,
		rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	mesh_instance.mesh = box_mesh
	mesh_instance.material_override = material(color_hex, glow)
	mesh_instance.position = pos
	mesh_instance.rotation_degrees = rot_deg
	parent.add_child(mesh_instance)
	return mesh_instance


static func cylinder(parent: Node, top_radius: float, bottom_radius: float, height: float,
		pos: Vector3, color_hex: String, glow: float = 0.0) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = top_radius
	cyl.bottom_radius = bottom_radius
	cyl.height = height
	cyl.radial_segments = 10
	cyl.rings = 1
	mesh_instance.mesh = cyl
	mesh_instance.material_override = material(color_hex, glow)
	mesh_instance.position = pos
	parent.add_child(mesh_instance)
	return mesh_instance


static func sphere(parent: Node, radius: float, pos: Vector3, color_hex: String,
		glow: float = 0.0) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = 10
	s.rings = 6
	mesh_instance.mesh = s
	mesh_instance.material_override = material(color_hex, glow)
	mesh_instance.position = pos
	parent.add_child(mesh_instance)
	return mesh_instance


## Static collision body with a visible box mesh. Returns the body so callers
## can rotate/scale it or attach extra logic.
static func solid_box(parent: Node, size: Vector3, pos: Vector3, color_hex: String,
		glow: float = 0.0, rot_deg: Vector3 = Vector3.ZERO) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation_degrees = rot_deg
	# Remember what the surface looks like: dust and scuffs lift this colour
	# instead of always using one neutral grey.
	body.set_meta("surface_color", color_hex)
	parent.add_child(body)
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	shape.shape = box_shape
	body.add_child(shape)
	box(body, size, Vector3.ZERO, color_hex, glow)
	return body


## Colour a surface kicks up when something hits it: the surface's own colour
## lifted towards white, so dust still reads as dust rather than as paint. The
## collider or any ancestor may carry a `surface_color` hint; without one the
## neutral deck fallback is used.
static func surface_dust(collider: Object, fallback: String = "#cfd9ea") -> String:
	var base_hex: String = ""
	var node: Node = collider as Node
	while node != null:
		if node.has_meta("surface_color"):
			base_hex = str(node.get_meta("surface_color"))
			break
		node = node.get_parent()
	# The fallback is already a chosen dust colour, so it is returned as it is
	# rather than being lifted a second time.
	if base_hex == "":
		return fallback
	var pale: Color = Color(base_hex).lerp(Color(0.88, 0.91, 0.96), 0.62)
	return "#" + pale.to_html(false)


const DEBRIS_SCRIPT := preload("res://src/world/FloatingDebris.gd")
const WIND_SCRIPT := preload("res://src/world/FoliageWind.gd")


## A floating island: tapered disc, collision, a rocky underside, a shoreline lip
## and (unless `dress` is false) trees, bushes, grass, vines and drifting debris.
static func island(parent: Node, pos: Vector3, radius: float, color_hex: String,
		dress: bool = true, seed_value: int = 0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	body.add_to_group("islands")
	body.set_meta("surface_color", color_hex)
	parent.add_child(body)

	var shape := CollisionShape3D.new()
	var cyl_shape := CylinderShape3D.new()
	cyl_shape.radius = radius
	cyl_shape.height = 3.0
	shape.shape = cyl_shape
	shape.position = Vector3(0, -1.0, 0)
	body.add_child(shape)

	cylinder(body, radius, radius * 0.62, 3.0, Vector3(0, -1.0, 0), color_hex)
	cylinder(body, radius * 0.62, 0.6, radius * 0.9, Vector3(0, -3.4, 0), color_hex, 0.0)
	cylinder(body, radius * 0.98, radius * 0.99, 0.5, Vector3(0, 0.25, 0), "#4be0a4", 0.15)

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value if seed_value != 0 else int(pos.x * 977.0 + pos.z * 613.0 + radius * 31.0)
	_shoreline(body, radius, rng)
	if dress:
		_dress(body, radius, rng)
	return body


## Wet sand lip, half-buried rim boulders and one or two glowing aether falls.
static func _shoreline(body: Node3D, radius: float, rng: RandomNumberGenerator) -> void:
	cylinder(body, radius * 1.05, radius * 1.07, 0.14, Vector3(0, 0.43, 0), "#6d7f74", 0.05)
	for i in 5:
		var angle: float = rng.randf() * TAU
		var distance: float = radius * rng.randf_range(0.94, 1.03)
		var rock := sphere(body, rng.randf_range(0.7, 1.5),
				Vector3(cos(angle) * distance, rng.randf_range(0.2, 0.5),
				sin(angle) * distance), "#42566f")
		rock.scale = Vector3(1.35, 0.6, 1.0)
		rock.rotation_degrees = Vector3(0, rng.randf_range(0.0, 360.0), rng.randf_range(-10.0, 10.0))
	for i in (2 if radius > 17.0 else 1):
		var angle: float = rng.randf() * TAU
		var at := Vector3(cos(angle) * radius * 0.97, 0.0, sin(angle) * radius * 0.97)
		var fall := cylinder(body, 0.45, 0.75, 5.5, at + Vector3.DOWN * 2.8, "#7fe9ff", 1.1)
		fall.add_to_group("island_falls")
		var mist := sphere(body, 0.95, at + Vector3.DOWN * 5.4, "#9ff7ff", 1.6)
		mist.scale = Vector3(1.0, 0.45, 1.0)


static func _dress(body: Node3D, radius: float, rng: RandomNumberGenerator) -> void:
	var dressing := Node3D.new()
	dressing.name = "Dressing"
	dressing.add_to_group("island_dressing")
	body.add_child(dressing)

	var wind: FoliageWind = WIND_SCRIPT.new()
	wind.name = "Wind"
	body.add_child(wind)

	# Rock spurs and crystal veins under the disc.
	for i in 3:
		var angle: float = rng.randf() * TAU
		var distance: float = radius * rng.randf_range(0.2, 0.6)
		cylinder(dressing, radius * rng.randf_range(0.14, 0.22), 0.0,
				radius * rng.randf_range(0.32, 0.55),
				Vector3(cos(angle) * distance, -radius * 0.5, sin(angle) * distance), "#2f4157")
	for i in 2:
		var angle: float = rng.randf() * TAU
		var vein := crystal(dressing,
				Vector3(cos(angle) * radius * 0.72, -1.4, sin(angle) * radius * 0.72),
				rng.randf_range(0.6, 1.1), "#7fe9ff")
		vein.rotation_degrees = Vector3(0, rng.randf_range(0.0, 360.0), 0)

	# Trees around the rim, leaving the centre for portals, towers and temples.
	var tree_count: int = clampi(int(radius / 3.5), 3, 6)
	for i in tree_count:
		var angle: float = TAU * float(i) / float(tree_count) + rng.randf_range(-0.3, 0.3)
		var distance: float = radius * rng.randf_range(0.7, 0.9)
		_tree(dressing, Vector3(cos(angle) * distance, 0.5, sin(angle) * distance),
				rng.randf_range(0.85, 1.25), rng, wind)

	# Bushes and grass tufts.
	for i in 4:
		var angle: float = rng.randf() * TAU
		var distance: float = radius * rng.randf_range(0.62, 0.92)
		var bush := sphere(dressing, rng.randf_range(0.45, 0.85),
				Vector3(cos(angle) * distance, 0.66, sin(angle) * distance), "#2b8a63")
		bush.scale = Vector3(1.25, 0.7, 1.25)
	for i in 5:
		var angle: float = rng.randf() * TAU
		var distance: float = radius * rng.randf_range(0.55, 0.95)
		var base := Vector3(cos(angle) * distance, 0.5, sin(angle) * distance)
		for blade in 3:
			var height: float = rng.randf_range(0.4, 0.8)
			var pivot := Node3D.new()
			pivot.position = base + Vector3(rng.randf_range(-0.3, 0.3), 0.0,
					rng.randf_range(-0.3, 0.3))
			dressing.add_child(pivot)
			cylinder(pivot, 0.0, 0.06, height, Vector3(0, height * 0.5, 0), "#63d6a2", 0.1)
			wind.add_pivot(pivot, 0.16, rng.randf() * TAU)

	# Vines spilling over the lip.
	for i in 2:
		var angle: float = rng.randf() * TAU
		var length: float = rng.randf_range(1.6, 3.4)
		var pivot := Node3D.new()
		pivot.position = Vector3(cos(angle) * radius * 0.99, 0.38,
				sin(angle) * radius * 0.99)
		dressing.add_child(pivot)
		cylinder(pivot, 0.06, 0.02, length, Vector3(0, -length * 0.5, 0), "#2e7f5e")
		wind.add_pivot(pivot, 0.05, rng.randf() * TAU)

	# Drifting rock chunks just off the rim.
	for i in 2:
		var angle: float = rng.randf() * TAU
		var chunk := DEBRIS_SCRIPT.new() as Node3D
		chunk.position = Vector3(cos(angle) * radius * rng.randf_range(1.12, 1.28),
				rng.randf_range(-2.2, 0.2), sin(angle) * radius * rng.randf_range(1.12, 1.28))
		body.add_child(chunk)
		var rock := sphere(chunk, rng.randf_range(0.5, 1.0), Vector3.ZERO, "#3b4f68")
		rock.scale = Vector3(1.4, 0.8, 1.1)
		rock.rotation_degrees = Vector3(rng.randf_range(-20.0, 20.0),
				rng.randf_range(0.0, 360.0), 0)


## Layered conifer: tapered trunk, three canopy cones on wind pivots and an
## optional glow tip that rides the top canopy.
static func _tree(parent: Node3D, at: Vector3, size: float, rng: RandomNumberGenerator,
		wind: FoliageWind) -> void:
	var trunk_height: float = 1.5 * size
	cylinder(parent, 0.12 * size, 0.2 * size, trunk_height, at + Vector3.UP * trunk_height * 0.5,
			"#4a3f52")
	var top_pivot: Node3D = null
	for layer in 3:
		var width: float = (1.1 - float(layer) * 0.26) * size
		var pivot := Node3D.new()
		pivot.position = at + Vector3.UP * (trunk_height + float(layer) * 0.62 * size
				- 0.5 * size)
		parent.add_child(pivot)
		var canopy := cylinder(pivot, 0.0, width, 1.0 * size, Vector3(0, 0.5 * size, 0),
				"#2f9f72" if layer % 2 == 0 else "#3fbf87", 0.12)
		canopy.rotation_degrees.y = rng.randf_range(0.0, 360.0)
		wind.add_pivot(pivot, 0.07, rng.randf() * TAU)
		top_pivot = pivot
	if rng.randf() < 0.45 and top_pivot != null:
		sphere(top_pivot, 0.12 * size, Vector3(0, 1.0 * size, 0), "#9ff7ff", 2.2)


## Glowing pick-up crystal: two cones tip to tip.
static func crystal(parent: Node, pos: Vector3, scale_factor: float, color_hex: String) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	parent.add_child(root)
	var mesh_instance := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.0
	cyl.bottom_radius = 0.42 * scale_factor
	cyl.height = 1.5 * scale_factor
	cyl.radial_segments = 5
	cyl.rings = 1
	mesh_instance.mesh = cyl
	mesh_instance.material_override = material(color_hex, 1.6)
	mesh_instance.rotation_degrees = Vector3(180, 0, 0)
	mesh_instance.position = Vector3(0, 0.75 * scale_factor, 0)
	root.add_child(mesh_instance)
	var lower := MeshInstance3D.new()
	lower.mesh = cyl
	lower.material_override = mesh_instance.material_override
	lower.rotation_degrees = Vector3(180, 0, 0)
	lower.position = Vector3(0, -0.75 * scale_factor, 0)
	root.add_child(lower)
	return root


static func label3d(parent: Node, text: String, pos: Vector3, color_hex: String = "#ffffff",
		font_size: int = 40) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.position = pos
	label.font_size = font_size
	label.pixel_size = 0.008
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = false
	label.modulate = Color(color_hex)
	label.outline_size = 10
	label.outline_modulate = Color(0.02, 0.03, 0.07, 0.9)
	parent.add_child(label)
	return label


## Short-lived beam used for gunfire, grapples and ability rays. A unit box is
## stretched along its own axis, so the mesh, material and fade all come from the
## pooled "beam" buffer instead of being built and freed per shot.
static func beam(parent: Node, from: Vector3, to: Vector3, color_hex: String, width: float = 0.06,
		lifetime: float = 0.06) -> void:
	if from.is_equal_approx(to) or parent == null:
		return
	_ensure_ticker(parent)
	var length: float = from.distance_to(to)
	var slot: Dictionary = _slot(parent, "beam", "fx_beam", int(EFFECT_BUFFER_SIZE["beam"]))
	_paint(slot, color_hex, 1.0, 2.4, false)
	# Hold at full length for the beam's life, then snap shut over 0.12 s: the
	# same two beats the old tween played, now driven by the shared ticker.
	_launch(slot, (from + to) * 0.5, (from + to) * 0.5,
			Vector3(width, width, length), Vector3(0.01, 0.01, 0.01), 0.0, 0.12,
			maxf(lifetime, 0.01))
	var node: Node3D = slot["node"]
	if not is_instance_valid(node):
		return
	var aim: Vector3 = (to - from).normalized()
	if absf(aim.dot(Vector3.UP)) > 0.999:
		node.look_at(to, Vector3.FORWARD)
	else:
		node.look_at(to, Vector3.UP)


## Expanding sphere used to sell elemental reaction hits. The mesh, material and
## motion come from the pooled "dof" buffer, so a hit allocates nothing.
static func burst(parent: Node, pos: Vector3, color_hex: String, radius: float, lifetime: float = 0.35) -> void:
	if parent == null:
		return
	_ensure_ticker(parent)
	var slot: Dictionary = _slot(parent, "dof", "", int(EFFECT_BUFFER_SIZE["dof"]))
	_paint(slot, color_hex, 0.55, 2.0, false)
	_launch(slot, pos, pos, Vector3.ONE, Vector3(radius, radius * 0.75, radius), 0.0, lifetime)


## Directional impact: a hot flash plus a handful of shards thrown along the
## normal. Sells weapon hits without a particle system, and both the flash and
## the shards come out of the pool rather than being allocated per hit.
static func impact(parent: Node, pos: Vector3, color_hex: String,
		normal: Vector3 = Vector3.UP, count: int = 5, strength: float = 1.0) -> void:
	if parent == null:
		return
	_ensure_ticker(parent)
	var flash_slot: Dictionary = _slot(parent, "dof", "", int(EFFECT_BUFFER_SIZE["dof"]))
	_paint(flash_slot, color_hex, 1.0, 3.0, false)
	_launch(flash_slot, pos, pos, Vector3.ONE * (0.18 * strength),
			Vector3.ONE * (0.0018 * strength), 0.0, 0.16)
	var inward: Vector3 = -normal.normalized() if normal.length() > 0.01 else Vector3.UP
	for i in count:
		var slot: Dictionary = _slot(parent, "shard", "", int(EFFECT_BUFFER_SIZE["shard"]))
		_paint(slot, color_hex, 1.0, 3.0, false)
		var direction := Vector3(randf_range(-0.7, 0.7), randf_range(-0.2, 0.9),
				randf_range(-0.7, 0.7))
		if inward.length() > 0.01 and randf() < 0.5:
			direction += inward * 0.8
		direction = direction.normalized()
		var travel: float = randf_range(0.6, 1.3) * strength
		var life: float = randf_range(0.16, 0.3)
		_launch(slot, pos, pos + direction * travel, Vector3.ONE, Vector3.ONE * 0.1, 0.0, life)


## Expanding ground ring for landings, novas and death bursts. The unit torus and
## its material live in the pooled "ring" buffer and are re-scaled per use.
static func ring(parent: Node, pos: Vector3, color_hex: String, radius: float = 3.0,
		lifetime: float = 0.45) -> void:
	if parent == null:
		return
	_ensure_ticker(parent)
	var slot: Dictionary = _slot(parent, "ring", "fx_ring", int(EFFECT_BUFFER_SIZE["ring"]))
	_paint(slot, color_hex, 1.0, 2.2, false)
	_launch(slot, pos, pos, Vector3(0.25, 1.0, 0.25), Vector3(radius, 1.0, radius), 1.0, lifetime)


## Fixed ring buffers, one per effect family and group. A puff, mark, shard, flash,
## ring, beam or combat label re-uses a node, material and motion slot that already
## exists, so combat stops allocating and freeing mid-fight. Each buffer is exactly
## as deep as the family's node cap, so the group caps still hold and nothing
## accumulates.
const EFFECT_BUFFER_SIZE := {"dof": 32, "mark": 8, "shard": 48, "ring": 16, "beam": 24,
		"text": 12}
static var _buffers: Dictionary = {}
static var _cursors: Dictionary = {}
static var _ticker: Node = null
## Bumped for every effect that starts, so tests can meter spawns that reuse a
## pooled node instead of allocating a new one.
static var effect_serial: int = 0
## How many pooled meshes have ever had to be built. This must stop rising once
## a buffer is warm: it is the counter that proves combat is allocation-free.
static var pool_builds: int = 0


## One ticker advances every live pooled effect. A Tween is invalid once it
## finishes, so re-using one means allocating a fresh Tween anyway: this loop
## over ~150 slots costs nothing per frame and allocates nothing at all.
class EffectTicker extends Node:
	func _init() -> void:
		name = "MeshKitEffects"
		process_mode = Node.PROCESS_MODE_ALWAYS

	func _process(delta: float) -> void:
		for key in MeshKit._buffers.keys():
			for slot in MeshKit._buffers[key]:
				if bool(slot["active"]):
					MeshKit._advance(slot, delta)


static func _ensure_ticker(parent: Node) -> void:
	if _ticker != null and is_instance_valid(_ticker) and _ticker.is_inside_tree():
		return
	var tree: SceneTree = parent.get_tree()
	if tree == null or tree.root == null:
		return
	_ticker = EffectTicker.new()
	tree.root.add_child(_ticker)


## One immutable mesh per family, shared by every slot that uses it: geometry is
## scaled per effect, so the slots never need their own copy.
static var _mesh_cache: Dictionary = {}


static func _buffer_mesh(kind: String) -> Mesh:
	if _mesh_cache.has(kind):
		return _mesh_cache[kind]
	var mesh: Mesh
	match kind:
		"mark", "beam":
			var box := BoxMesh.new()
			box.size = Vector3.ONE
			mesh = box
		"shard":
			var shard := BoxMesh.new()
			shard.size = Vector3(0.05, 0.05, 0.2)
			mesh = shard
		"ring":
			var torus := TorusMesh.new()
			torus.inner_radius = 0.82
			torus.outer_radius = 1.0
			torus.rings = 18
			torus.ring_segments = 5
			mesh = torus
		_:
			var sphere := SphereMesh.new()
			sphere.radius = 1.0
			sphere.height = 2.0
			sphere.radial_segments = 12
			sphere.rings = 6
			mesh = sphere
	_mesh_cache[kind] = mesh
	return mesh


static func _new_slot(kind: String) -> Dictionary:
	var mat := StandardMaterial3D.new()
	var slot := {
		"kind": kind,
		"node": _make_node(kind, mat),
		"mat": mat,
		"group": "",
		"active": false,
		"age": 0.0,
		"duration": 0.0,
		"delay": 0.0,
		"tint": Color.WHITE,
		"from_pos": Vector3.ZERO,
		"to_pos": Vector3.ZERO,
		"from_scale": Vector3.ONE,
		"to_scale": Vector3.ONE,
		"from_alpha": 0.0,
		"to_alpha": 0.0,
	}
	var node: Node3D = slot["node"]
	node.visible = false
	_set_fade(node, 0.0)
	return slot


## Takes the next slot of a family/group buffer: it grows up to the cap, then
## overwrites the oldest live slot in ring order, so a burst of hits can never
## grow the scene past the cap.
static func _slot(parent: Node, kind: String, group: String, capacity: int) -> Dictionary:
	var key: String = kind + "|" + group
	if not _buffers.has(key):
		_buffers[key] = []
		_cursors[key] = 0
	var buffer: Array = _buffers[key]
	var cap: int = maxi(1, capacity)
	var slot: Dictionary = {}
	if buffer.size() < cap:
		slot = _new_slot(kind)
		buffer.append(slot)
	else:
		var cursor: int = int(_cursors[key])
		slot = buffer[cursor % buffer.size()]
		_cursors[key] = (cursor + 1) % buffer.size()
	_retire(slot)
	# A slot's node is freed when the scene it was parented to goes away (an
	# activity switch), so rebuild it in place rather than letting the buffer
	# shrink or handing a freed object to the next effect.
	if not is_instance_valid(slot.get("node")):
		slot["node"] = _make_node(kind, slot.get("mat"))
	var node: Node3D = slot["node"]
	if node.get_parent() != parent:
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		parent.add_child(node)
	slot["group"] = group
	node.visible = true
	node.top_level = true
	_set_fade(node, 0.0)
	node.rotation_degrees = Vector3.ZERO
	if group != "":
		node.add_to_group(group)
	return slot


static func _make_node(kind: String, mat: Variant) -> Node3D:
	pool_builds += 1
	if kind == "text":
		var label := Label3D.new()
		label.pixel_size = 0.008
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = false
		label.outline_size = 10
		label.outline_modulate = Color(0.02, 0.03, 0.07, 0.9)
		label.visible = false
		return label
	var node := MeshInstance3D.new()
	node.mesh = _buffer_mesh(kind)
	if mat is StandardMaterial3D:
		node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visible = false
	return node


## Every pooled node is a GeometryInstance3D (a Label3D included), so one
## `transparency` value fades a puff and a combat number the same way.
static func _set_fade(node: Node3D, value: float) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).transparency = value


## Stops a slot's motion, hides it and takes it out of its group, leaving the
## mesh for the next effect of that family.
static func _retire(slot: Dictionary) -> void:
	slot["active"] = false
	# Never cast before validating: a slot node outlives neither its scene nor
	# the frame its parent is freed in.
	if not is_instance_valid(slot.get("node")):
		return
	var node: Node3D = slot["node"]
	var group: String = str(slot.get("group", ""))
	if group != "":
		node.remove_from_group(group)
		slot["group"] = ""
	node.visible = false
	_set_fade(node, 0.0)


## Configures the slot's own material: alpha, glow and shading are set per use,
## so one pooled material serves a soft puff and a hot flash alike.
static func _paint(slot: Dictionary, color_hex: String, alpha: float, glow: float,
		unshaded: bool) -> void:
	if not slot.has("mat") or not is_instance_valid(slot.get("mat")):
		slot["mat"] = StandardMaterial3D.new()
	var mat: StandardMaterial3D = slot["mat"]
	mat.albedo_color = Color(Color(color_hex), alpha)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if unshaded:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.roughness = 0.8
	mat.metallic = 0.05
	mat.emission_enabled = glow > 0.0
	if glow > 0.0:
		mat.emission = Color(color_hex)
		mat.emission_energy_multiplier = glow


## Starts one pooled effect: origin and target position, start and end scale, and
## how long it takes. `delay` holds the slot still before it moves, which is how a
## beam keeps its full length for its lifetime and only then snaps shut. Every
## family moves linearly, so one code path covers puffs, marks, shards, rings,
## beams and combat labels.
static func _launch(slot: Dictionary, from_pos: Vector3, to_pos: Vector3,
		from_scale: Vector3, to_scale: Vector3, alpha_end: float, duration: float,
		delay: float = 0.0) -> void:
	if not is_instance_valid(slot.get("node")):
		return
	var node: Node3D = slot["node"]
	node.global_position = from_pos
	node.scale = from_scale
	_set_fade(node, 0.0)
	slot["from_pos"] = from_pos
	slot["to_pos"] = to_pos
	slot["from_scale"] = from_scale
	slot["to_scale"] = to_scale
	slot["from_alpha"] = 0.0
	slot["to_alpha"] = alpha_end
	slot["age"] = 0.0
	slot["duration"] = maxf(0.01, duration)
	slot["delay"] = maxf(0.0, delay)
	slot["active"] = true
	effect_serial += 1


static func _advance(slot: Dictionary, delta: float) -> void:
	if not is_instance_valid(slot.get("node")):
		slot["active"] = false
		return
	var node: Node3D = slot["node"]
	var duration: float = maxf(0.0001, float(slot["duration"]))
	var age: float = float(slot["age"]) + delta
	var held: float = maxf(0.0, float(slot["delay"]))
	var t: float = clampf((age - held) / duration, 0.0, 1.0)
	slot["age"] = age
	node.global_position = (slot["from_pos"] as Vector3).lerp(slot["to_pos"] as Vector3, t)
	node.scale = (slot["from_scale"] as Vector3).lerp(slot["to_scale"] as Vector3, t)
	_set_fade(node, lerpf(float(slot["from_alpha"]), float(slot["to_alpha"]), t))
	if age >= duration:
		slot["active"] = false
		_retire(slot)


## A small dust puff: a handful of soft motes that expand, drift and fade, used
## where a boot pushes off the ground. `strength` (0.15..1.4) sizes the puff
## rather than spawning more nodes, and `drift` carries it with the hero's
## motion so the dust trails behind instead of hanging in place. `group` and
## `limit` give a second source (a raider's slipstream) its own buffer, so a
## busy sky cannot evict the hero's own footsteps.
static func dust(parent: Node, pos: Vector3, color_hex: String = "#cfd9ea",
		strength: float = 1.0, drift: Vector3 = Vector3.ZERO,
		group: String = "dust", limit: int = 24) -> void:
	if parent == null:
		return
	_ensure_ticker(parent)
	var s: float = clampf(strength, 0.15, 1.4)
	for i in 3 + int(s * 6.0):
		var slot: Dictionary = _slot(parent, "dof", group, limit)
		_paint(slot, color_hex, 0.4, 0.0, true)
		var radius: float = 0.045 * s * randf_range(0.7, 1.3)
		var start: Vector3 = pos + Vector3(randf_range(-0.14, 0.14) * s, randf_range(0.0, 0.05),
				randf_range(-0.14, 0.14) * s)
		var out: Vector3 = Vector3(randf_range(-1.0, 1.0), randf_range(0.25, 0.8),
				randf_range(-1.0, 1.0)) * (0.22 * s) + drift * 0.05
		var life: float = randf_range(0.26, 0.46) * (0.8 + s * 0.4)
		_launch(slot, start, start + out, Vector3.ONE * radius,
				Vector3.ONE * radius * (1.6 + s), 1.0, life)


## Landing scuff: two flat smears that skate out along the deck plus a low spray
## of grit, all lying in the ground's own plane. `strength` scales with arrival
## speed, and `push` is the direction the hero arrived moving, so the marks
## smear the way the landing skidded.
static func scuff(parent: Node, pos: Vector3, strength: float = 1.0,
		color_hex: String = "#cfd9ea", push: Vector3 = Vector3.ZERO) -> void:
	if parent == null:
		return
	_ensure_ticker(parent)
	var s: float = clampf(strength, 0.2, 1.4)
	var flat := Vector3(push.x, 0.0, push.z)
	var yaw: float = atan2(flat.x, flat.z) if flat.length() > 0.01 else 0.0
	var along: Vector3 = flat.normalized() if flat.length() > 0.01 else Vector3.ZERO
	var sideways := Vector3(cos(yaw), 0.0, -sin(yaw))
	var life: float = 0.5 + 0.28 * s
	for side in [-1.0, 1.0]:
		var slot: Dictionary = _slot(parent, "mark", "scuff", int(EFFECT_BUFFER_SIZE["mark"]))
		_paint(slot, color_hex, 0.3, 0.0, true)
		var size := Vector3(0.18 + 0.1 * s, 0.012, 0.4 + 0.28 * s)
		var start: Vector3 = pos + sideways * (0.17 * side) + Vector3.UP * 0.014
		_launch(slot, start, start + along * (0.22 + 0.3 * s) + sideways * (0.12 * side),
				size, Vector3(size.x * 1.3, size.y, size.z * 1.45), 1.0, life)
	dust(parent, pos + Vector3.UP * 0.03, color_hex, s * 0.75, along, "dust", 24)


## Floating combat text that fades and cleans itself up. The text, colour and
## size are repainted onto a Label3D from the pooled "text" buffer, so a busy
## fight never builds a label and a tween per hit.
static func float_label(parent: Node, text: String, pos: Vector3, color_hex: String,
		font_size: int = 30, lifetime: float = 0.6) -> void:
	if parent == null:
		return
	_ensure_ticker(parent)
	var slot: Dictionary = _slot(parent, "text", "fx_text", int(EFFECT_BUFFER_SIZE["text"]))
	_paint_text(slot, text, color_hex, font_size)
	_launch(slot, pos, pos + Vector3.UP * 1.3, Vector3.ONE, Vector3.ONE, 1.0, lifetime)


## Repaints a pooled label for its next use.
static func _paint_text(slot: Dictionary, text: String, color_hex: String,
		font_size: int) -> void:
	if not is_instance_valid(slot.get("node")):
		return
	var label: Label3D = slot["node"]
	label.text = text
	label.font_size = font_size
	slot["tint"] = Color(color_hex)
	label.modulate = Color(color_hex)
