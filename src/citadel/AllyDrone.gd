class_name AllyDrone
extends Node3D

## Summon card unit: a drone or mech that hunts the nearest raider until it
## expires. Cheap enough to deploy several per wave.

var kind: String = "drone"
var damage: float = 11.0
var speed: float = 10.0
var lifetime: float = 14.0
var attack_interval: float = 0.7
var attack_cd: float = 0.0
var target: RiftEnemy = null
var rig: Node3D
var color_hex: String = "#7fe9ff"


func _ready() -> void:
	add_to_group("allies")
	rig = Node3D.new()
	add_child(rig)
	if kind == "mech":
		color_hex = "#ffd166"
		damage = 24.0
		speed = 5.0
		lifetime = 18.0
		attack_interval = 1.0
		MeshKit.solid_box(self, Vector3(2.0, 1.6, 2.0), Vector3(0, 0.4, 0), "#2a3350")
		MeshKit.box(rig, Vector3(1.4, 1.2, 1.4), Vector3(0, 2.0, 0), color_hex, 0.6)
		MeshKit.box(rig, Vector3(0.3, 0.3, 1.2), Vector3(0.9, 2.2, -0.6), "#ffffff", 1.2)
		MeshKit.sphere(rig, 0.28, Vector3(0, 2.7, -0.3), "#ff5f7e", 2.0)
	else:
		MeshKit.box(rig, Vector3(1.2, 0.5, 1.2), Vector3.ZERO, color_hex, 0.5)
		MeshKit.box(rig, Vector3(0.2, 0.2, 1.6), Vector3(0, 0.1, 0), "#c8fff0", 1.5)
		MeshKit.sphere(rig, 0.22, Vector3(0, -0.1, -0.5), "#ffd166", 2.0)


func _process(delta: float) -> void:
	lifetime -= delta
	if lifetime <= 0.0:
		MeshKit.burst(get_parent(), global_position, color_hex, 1.4, 0.25)
		queue_free()
		return
	attack_cd -= delta
	if target == null or not is_instance_valid(target):
		target = _nearest_raider()
	if target != null and is_instance_valid(target):
		var to_target: Vector3 = target.global_position - global_position
		var distance: float = to_target.length()
		if distance > 3.2:
			global_position += to_target.normalized() * speed * delta
		if distance < 18.0 and attack_cd <= 0.0:
			attack_cd = attack_interval
			target.take_damage(damage, "", global_position)
			MeshKit.beam(get_parent(), global_position, target.global_position, color_hex, 0.09, 0.1)
	rig.rotation.y += delta * 2.2
	rig.position.y = sin(Time.get_ticks_msec() * 0.004) * 0.15


func _nearest_raider() -> RiftEnemy:
	var best: RiftEnemy = null
	var best_distance: float = 1e9
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy is RiftEnemy and is_instance_valid(enemy):
			var distance: float = (enemy as RiftEnemy).global_position.distance_to(global_position)
			if distance < best_distance:
				best_distance = distance
				best = enemy
	return best
