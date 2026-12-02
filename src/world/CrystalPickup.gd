class_name CrystalPickup
extends Node3D

## Floating sky-crystal. Harvested by walking into it.

var amount: int = 12
var color_hex: String = "#7fe9ff"
var base_y: float = 0.0
var phase: float = 0.0


func _ready() -> void:
	add_to_group("pickups")
	base_y = position.y
	phase = randf() * TAU
	add_child(_visual())
	var area := Area3D.new()
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 1.7
	shape.shape = sphere
	area.add_child(shape)
	area.body_entered.connect(_on_body_entered)
	add_child(area)


func _visual() -> Node3D:
	var root := Node3D.new()
	var mesh_instance := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.0
	cyl.bottom_radius = 0.34
	cyl.height = 1.2
	cyl.radial_segments = 5
	mesh_instance.mesh = cyl
	var mat := MeshKit.material(color_hex, 1.8)
	mesh_instance.material_override = mat
	mesh_instance.position = Vector3(0, 0.6, 0)
	root.add_child(mesh_instance)
	var lower := MeshInstance3D.new()
	lower.mesh = cyl
	lower.material_override = mat
	lower.rotation_degrees = Vector3(180, 0, 0)
	lower.position = Vector3(0, -0.6, 0)
	root.add_child(lower)
	return root


func _process(delta: float) -> void:
	phase += delta
	position.y = base_y + sin(phase * 1.8) * 0.22
	rotate_y(delta * 1.4)


func _on_body_entered(body: Node3D) -> void:
	if body is SkyHero:
		Game.add_crystals(amount)
		MeshKit.burst(get_parent(), global_position, color_hex, 1.6, 0.25)
		Game.toast_msg("+%d SKY-CRYSTALS" % amount)
		queue_free()
