class_name FloatingDebris
extends Node3D

## A small rock chunk drifting beside a floating island. The motion is derived
## from its position so every island's debris is deterministic on load.

var base_y: float = 0.0
var bob_speed: float = 0.8
var bob_height: float = 0.3
var spin: float = 0.25
var _time: float = 0.0


func _ready() -> void:
	add_to_group("island_debris")
	base_y = position.y
	bob_speed = 0.55 + absf(position.x + position.z) * 0.02
	bob_height = 0.18 + absf(position.z) * 0.012
	spin = 0.28 if position.x >= 0.0 else -0.28
	_time = position.x * 0.3 + position.z * 0.2


func _process(delta: float) -> void:
	_time += delta
	position.y = base_y + sin(_time * bob_speed) * bob_height
	rotation.y += spin * delta
	rotation.x = sin(_time * bob_speed * 0.7) * 0.16
