class_name RuneBoard
extends Control

## Custom-drawn crystal grid. The matching logic lives in RuneMatch; this node
## only draws the gems and reports taps.

signal cell_pressed(index: int)

const SIZE := 6
const TYPES: Array = ["#7fdcff", "#ff8a4c", "#c48cff", "#ffd166"]

var cells: Array = []
var selected: int = -1
var cell_size: float = 68.0
var gap: float = 9.0
var pulse: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(SIZE * (cell_size + gap), SIZE * (cell_size + gap))


func setup(new_cells: Array) -> void:
	cells = new_cells.duplicate()
	queue_redraw()


func set_selected(index: int) -> void:
	selected = index
	queue_redraw()


func _process(delta: float) -> void:
	pulse += delta
	if selected >= 0:
		queue_redraw()


func _draw() -> void:
	var step: float = cell_size + gap
	var half: float = cell_size * 0.5
	for index in cells.size():
		var column: int = index % SIZE
		var row: int = index / SIZE
		var origin := Vector2(float(column) * step, float(row) * step)
		var outer := Rect2(origin, Vector2(cell_size, cell_size))
		draw_rect(outer, Color(0.04, 0.07, 0.14, 0.85))
		draw_rect(outer, Color(0.25, 0.4, 0.6, 0.35), false, 1.5)
		var type: int = int(cells[index])
		if type < 0:
			continue
		var color := Color(TYPES[type % TYPES.size()])
		var center: Vector2 = origin + Vector2(half, half)
		var radius: float = half - 7.0
		var diamond := PackedVector2Array([
			center + Vector2(0, -radius),
			center + Vector2(radius * 0.78, 0),
			center + Vector2(0, radius),
			center + Vector2(-radius * 0.78, 0),
		])
		var glow := color
		glow.a = 0.28
		draw_colored_polygon(diamond, glow)
		var inner := PackedVector2Array([
			center + Vector2(0, -radius * 0.82),
			center + Vector2(radius * 0.6, 0),
			center + Vector2(0, radius * 0.82),
			center + Vector2(-radius * 0.6, 0),
		])
		draw_colored_polygon(inner, color)
		draw_rect(Rect2(center - Vector2(6, 10), Vector2(4, 6)), Color(1, 1, 1, 0.55))
		if index == selected:
			var highlight: Color = Color(1, 1, 1, 0.65 + sin(pulse * 6.0) * 0.25)
			draw_rect(outer, highlight, false, 3.0)
			draw_rect(outer.grow(3.0), Color(0.7, 0.9, 1.0, 0.18))


func _gui_input(event: InputEvent) -> void:
	var pressed_position: Variant = null
	if event is InputEventScreenTouch and event.pressed:
		pressed_position = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pressed_position = event.position
	if pressed_position == null:
		return
	var index: int = _index_at(pressed_position as Vector2)
	if index >= 0:
		cell_pressed.emit(index)


func _index_at(point: Vector2) -> int:
	var step: float = cell_size + gap
	var column: int = int(floor(point.x / step))
	var row: int = int(floor(point.y / step))
	if column < 0 or row < 0 or column >= SIZE or row >= SIZE:
		return -1
	var within := Vector2(point.x - float(column) * step, point.y - float(row) * step)
	if within.x > cell_size or within.y > cell_size:
		return -1
	return row * SIZE + column
