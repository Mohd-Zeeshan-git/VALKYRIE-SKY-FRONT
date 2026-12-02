class_name FoliageWind
extends Node3D

## Shared, gusting wind for island foliage. Every canopy, grass blade and vine
## is parented to a pivot at its base; one manager bends them all in a single
## pass per island, so hundreds of plants cost no extra scripts.

var wind_front: WindFront = null

var _pivots: Array = []
var _amplitudes: Array = []
var _phases: Array = []
var _time: float = 0.0


func _ready() -> void:
	add_to_group("foliage_wind")
	wind_front = get_tree().get_first_node_in_group("wind_front") as WindFront


func add_pivot(pivot: Node3D, amplitude: float, phase: float) -> void:
	_pivots.append(pivot)
	_amplitudes.append(amplitude)
	_phases.append(phase)


func pivot_count() -> int:
	return _pivots.size()


func sample_pivot() -> Node3D:
	if _pivots.is_empty():
		return null
	return _pivots[0] as Node3D


func _process(delta: float) -> void:
	_time += delta
	# Island-wide strength: the travelling front when one exists, otherwise a
	# local breathing gust.
	var strength: float = 0.65 + 0.35 * sin(_time * 0.35)
	var lean := Vector3.ZERO
	if wind_front != null and is_instance_valid(wind_front):
		strength = wind_front.strength_at(global_position)
		var lean_amount: float = clampf(strength - 0.6, 0.0, 0.5) * 0.35
		lean = Vector3(wind_front.direction.z, 0.0, -wind_front.direction.x) * lean_amount
	for i in _pivots.size():
		var pivot := _pivots[i] as Node3D
		if pivot == null or not is_instance_valid(pivot):
			continue
		var phase: float = float(_phases[i])
		var amount: float = float(_amplitudes[i]) * strength
		pivot.rotation.x = sin(_time * 1.6 + phase) * amount + lean.x
		pivot.rotation.z = cos(_time * 1.15 + phase * 1.7) * amount * 0.7 + lean.z
