class_name BurnWall
extends Node3D

## Vulcan's Plasma Wall: a temporary burning barricade that scorches raiders
## that drift too close. Blocks movement (StaticBody3D) and expires on its own.

var lifetime: float = 8.0
var tick: float = 0.0
var damage_per_tick: float = 4.0
var radius: float = 3.2


func _ready() -> void:
	var body := StaticBody3D.new()
	add_child(body)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(5.4, 3.0, 0.4)
	shape.shape = box
	body.add_child(shape)
	MeshKit.box(body, Vector3(5.4, 3.0, 0.4), Vector3.ZERO, "#ff5c33", 0.9)
	for i in 3:
		MeshKit.box(self, Vector3(1.5, 3.2, 0.5), Vector3(float(i - 1) * 1.8, 0.2, 0), "#ffb347", 1.8)
	MeshKit.burst(get_parent(), global_position, "#ff9a5c", 3.0, 0.3)


func _physics_process(delta: float) -> void:
	lifetime -= delta
	tick -= delta
	if tick <= 0.0:
		tick = 0.5
		for enemy in get_tree().get_nodes_in_group("enemies"):
			if enemy is Node3D and (enemy.global_position as Vector3).distance_to(global_position) < radius:
				if enemy.has_method("take_damage"):
					enemy.take_damage(damage_per_tick, "fire", global_position)
	if lifetime <= 0.0:
		queue_free()
