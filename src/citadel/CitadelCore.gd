class_name CitadelCore
extends StaticBody3D

## The Sky-Core that pirate fleets fly in to destroy. Lose it and the raid is over.

signal damaged(hp: float, hp_max: float)
signal core_destroyed()

var hp: float = 160.0
var hp_max: float = 160.0
var crystal: Node3D
var label: Label3D
var active: bool = true


func _ready() -> void:
	add_to_group("citadel_core")
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 2.6
	shape.shape = sphere
	add_child(shape)
	crystal = MeshKit.crystal(self, Vector3.ZERO, 2.6, "#ffd166")
	MeshKit.cylinder(self, 3.4, 2.2, 0.7, Vector3(0, -3.4, 0), "#243a55", 0.2)
	MeshKit.cylinder(self, 2.6, 2.6, 0.2, Vector3(0, -2.9, 0), "#7fe9ff", 1.6)
	label = MeshKit.label3d(self, "SKY CORE 100%", Vector3(0, 4.2, 0), "#ffe9a8", 38)


func _process(delta: float) -> void:
	if crystal != null:
		crystal.rotate_y(delta * 0.7)


func take_damage(amount: float, _element: String = "", _from: Vector3 = Vector3.ZERO) -> void:
	if not active:
		return
	hp = maxf(0.0, hp - amount)
	damaged.emit(hp, hp_max)
	if label != null:
		label.text = "SKY CORE %d%%" % int(round(hp / hp_max * 100.0))
	MeshKit.burst(get_parent(), global_position, "#ff9a5c", 2.0, 0.2)
	if hp <= 0.0:
		active = false
		core_destroyed.emit()
		MeshKit.burst(get_parent(), global_position, "#ff5f7e", 12.0, 0.8)


func repair() -> void:
	hp = hp_max
	active = true
	if label != null:
		label.text = "SKY CORE 100%"
	damaged.emit(hp, hp_max)
