class_name TouchLook
extends Control

## Right-half swipe area: camera look for touch, forwarded on Game.look_input.

var touch_index: int = -1
var last_position: Vector2 = Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and touch_index == -1:
			touch_index = event.index
			last_position = event.position
		elif not event.pressed and event.index == touch_index:
			touch_index = -1
	elif event is InputEventScreenDrag and event.index == touch_index:
		Game.look_input.emit(event.position - last_position)
		last_position = event.position
