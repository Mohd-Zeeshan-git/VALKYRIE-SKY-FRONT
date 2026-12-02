class_name SkyPortal
extends StaticBody3D

## An interactable gateway to another activity (Rift Run, Rune Vault, Citadel).

var mode: String = "rift"
var title: String = "RIFT RUN"
var color_hex: String = "#7fe9ff"
var hint: String = "PRESS E"


func _ready() -> void:
	add_to_group("interactables")
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 6.0, 1.0)
	shape.shape = box
	shape.position = Vector3(0, 3.0, 0)
	add_child(shape)
	MeshKit.box(self, Vector3(4.4, 0.4, 1.2), Vector3(0, 0.2, 0), color_hex, 0.5)
	MeshKit.box(self, Vector3(0.5, 6.0, 0.6), Vector3(-2.0, 3.0, 0), color_hex, 1.2)
	MeshKit.box(self, Vector3(0.5, 6.0, 0.6), Vector3(2.0, 3.0, 0), color_hex, 1.2)
	MeshKit.box(self, Vector3(4.4, 0.5, 0.6), Vector3(0, 6.0, 0), color_hex, 1.2)
	var veil := MeshKit.box(self, Vector3(3.6, 5.4, 0.12), Vector3(0, 3.0, 0), color_hex, 0.8)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color_hex, 0.35)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(color_hex)
	mat.emission_energy_multiplier = 1.2
	veil.material_override = mat
	MeshKit.label3d(self, title, Vector3(0, 6.9, 0), color_hex, 48)
	MeshKit.label3d(self, hint, Vector3(0, 1.3, 0), "#e8eefc", 26)


func _process(delta: float) -> void:
	rotate_y(delta * 0.2)


func interact(_player: Node) -> void:
	Game.toast_msg(title + " — LOADING")
	Game.action_requested.emit("mode_" + mode)
