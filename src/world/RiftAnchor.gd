class_name RiftAnchor
extends StaticBody3D

## A rift anchor: the fortified objective of an island. Shooting it opens the
## island's storm; destroying it secures the isle.

signal destroyed(anchor: RiftAnchor)

var hp: float = 240.0
var hp_max: float = 240.0
var active: bool = true
var crystal_node: Node3D
var label: Label3D
var ring: MeshInstance3D


func _ready() -> void:
	add_to_group("enemies")
	add_to_group("anchors")
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 2.2
	cylinder.height = 5.0
	shape.shape = cylinder
	shape.position = Vector3(0, 2.5, 0)
	add_child(shape)
	crystal_node = MeshKit.crystal(self, Vector3(0, 1.0, 0), 2.4, "#ff6f91")
	MeshKit.box(self, Vector3(5.0, 0.4, 5.0), Vector3(0, 0.2, 0), "#3b2a55", 0.6)
	ring = MeshKit.cylinder(self, 2.9, 2.9, 0.16, Vector3(0, 3.6, 0), "#ffb3c8", 2.0)
	label = MeshKit.label3d(self, "RIFT ANCHOR", Vector3(0, 6.0, 0), "#ffd4e0", 34)


func _process(delta: float) -> void:
	if crystal_node != null:
		crystal_node.rotate_y(delta * 0.8)
		crystal_node.position.y = 1.0 + sin(Time.get_ticks_msec() * 0.002) * 0.16
	if ring != null:
		ring.rotate_y(delta * 1.6)


func take_damage(amount: float, element: String = "", from: Vector3 = Vector3.ZERO) -> void:
	if not active:
		return
	hp -= amount
	if hp < 0.0:
		hp = 0.0
	if label != null:
		label.text = "RIFT ANCHOR\n%d%%" % int(round(hp / hp_max * 100.0))
	if hp <= 0.0:
		_shatter()


func _shatter() -> void:
	active = false
	remove_from_group("enemies")
	MeshKit.burst(get_parent(), global_position + Vector3.UP * 2.0, "#ff6f91", 8.0, 0.6)
	MeshKit.burst(get_parent(), global_position + Vector3.UP * 2.0, "#ffffff", 4.0, 0.4)
	Audio.play_sfx("boom", -6.0)
	Audio.play_voice("anchor_down")
	Game.add_crystals(55)
	Game.toast_msg("RIFT ANCHOR DESTROYED (+55)")
	destroyed.emit(self)
	queue_free()
