class_name TouchStick
extends Control

## Left-thumb virtual stick. Emits a normalised vector on Game.move_input.

var radius: float = 62.0
var knob: Vector2 = Vector2.ZERO
var touch_index: int = -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(190, 190)
	resized.connect(queue_redraw)


func _draw() -> void:
	var center: Vector2 = size * 0.5
	draw_circle(center, radius + 10.0, Color(0.04, 0.08, 0.16, 0.45))
	draw_arc(center, radius, 0.0, TAU, 48, Color(0.55, 0.9, 1.0, 0.35), 2.0)
	draw_arc(center, radius * 0.55, 0.0, TAU, 32, Color(0.55, 0.9, 1.0, 0.18), 2.0)
	draw_circle(center + knob, 27.0, Color(0.55, 0.95, 1.0, 0.72))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and touch_index == -1:
			touch_index = event.index
			knob = Vector2.ZERO
			queue_redraw()
		elif not event.pressed and event.index == touch_index:
			touch_index = -1
			knob = Vector2.ZERO
			Game.move_input.emit(Vector2.ZERO)
			queue_redraw()
	elif event is InputEventScreenDrag and event.index == touch_index:
		knob = (event.position - size * 0.5).limit_length(radius)
		Game.move_input.emit(knob / radius)
		queue_redraw()
