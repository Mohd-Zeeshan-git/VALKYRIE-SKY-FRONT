class_name WindFront
extends Node3D

## A travelling gust front for the archipelago. Foliage asks how strong the wind
## is at its position, so a crest sweeps across the islands in sequence instead
## of every island breathing at once.

const WAVELENGTH := 70.0
const BASE_SPEED := 26.0
const STORM_SPEED := 42.0

var direction := Vector3(1.0, 0.0, 0.35).normalized()
var storm_level: float = 0.0
var _storming: bool = false
var _distance: float = 0.0


func _ready() -> void:
	add_to_group("wind_front")


## Storms steepen the front and push it faster; the crest phase is integrated
## from speed, so ramping up never snaps the gust to a new position.
func set_storm(active: bool) -> void:
	_storming = active


func is_storming() -> bool:
	return _storming


func current_speed() -> float:
	return lerpf(BASE_SPEED, STORM_SPEED, storm_level)


func _process(delta: float) -> void:
	storm_level = move_toward(storm_level, 1.0 if _storming else 0.0, delta * 0.55)
	_distance += current_speed() * delta


## Wind strength at a world position: 0.55 in the calm, up to 1.9 in a storm.
func strength_at(world_position: Vector3) -> float:
	var along: float = world_position.x * direction.x + world_position.z * direction.z
	var wave: float = sin((along - _distance) * TAU / WAVELENGTH)
	var crest: float = pow(maxf(wave, 0.0), 2.0)
	return lerpf(0.55, 0.95, storm_level) + lerpf(0.55, 0.95, storm_level) * crest
