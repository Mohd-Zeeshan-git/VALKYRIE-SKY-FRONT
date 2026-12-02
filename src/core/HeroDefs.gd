class_name HeroDefs
extends RefCounted

## Four-hero squad roster. Each hero has its own weapon profile, movement feel
## and one signature ability (the 4th hero's ability is the sniper ultimate).

const HEROES: Array = [
	{
		"id": "kaida",
		"name": "KAIDA",
		"role": "ICE MAGE",
		"element": "ice",
		"color": "#7fdcff",
		"accent": "#1b6fa8",
		"health": 100.0,
		"shield": 55.0,
		"speed": 6.4,
		"sprint": 9.4,
		"fire_rate": 0.30,
		"damage": 9.0,
		"range": 55.0,
		"ability": "FROST NOVA",
		"ability_cd": 8.0,
		"ability_desc": "Freeze every raider within 9m.",
	},
	{
		"id": "vulcan",
		"name": "VULCAN",
		"role": "HEAVY GUNNER",
		"element": "fire",
		"color": "#ff9a5c",
		"accent": "#a83a1b",
		"health": 145.0,
		"shield": 30.0,
		"speed": 5.6,
		"sprint": 8.2,
		"fire_rate": 0.14,
		"damage": 7.0,
		"range": 45.0,
		"ability": "PLASMA WALL",
		"ability_cd": 10.0,
		"ability_desc": "Slam a burning smoke wall that scorches attackers.",
	},
	{
		"id": "nyx",
		"name": "NYX",
		"role": "SHADOW DUELIST",
		"element": "lightning",
		"color": "#c48cff",
		"accent": "#5a2ba8",
		"health": 95.0,
		"shield": 45.0,
		"speed": 7.2,
		"sprint": 10.6,
		"fire_rate": 0.34,
		"damage": 8.0,
		"range": 40.0,
		"ability": "DASH-SLASH",
		"ability_cd": 6.0,
		"ability_desc": "Blink 11m forward, cutting everything in the path.",
	},
	{
		"id": "echo",
		"name": "ECHO",
		"role": "PLASMA SNIPER",
		"element": "gravity",
		"color": "#ffd166",
		"accent": "#8a6414",
		"health": 85.0,
		"shield": 70.0,
		"speed": 6.0,
		"sprint": 8.8,
		"fire_rate": 0.62,
		"damage": 15.0,
		"range": 110.0,
		"ability": "GRAVITY LANCE",
		"ability_cd": 12.0,
		"ability_desc": "Ultimate rail shot: pierces cover for heavy damage.",
	},
]

const REACTIONS: Array = [
	{"a": "ice", "b": "fire", "name": "SHATTER", "mult": 2.0, "radius": 4.0, "color": "#bfefff", "chain": false},
	{"a": "ice", "b": "lightning", "name": "SUPERCONDUCT", "mult": 1.6, "radius": 6.0, "color": "#9fe4ff", "chain": true},
	{"a": "fire", "b": "lightning", "name": "OVERLOAD", "mult": 2.3, "radius": 6.5, "color": "#ffb347", "chain": false},
	{"a": "ice", "b": "gravity", "name": "CRUSH", "mult": 1.8, "radius": 5.0, "color": "#d6c8ff", "chain": false},
	{"a": "fire", "b": "gravity", "name": "COLLAPSE", "mult": 2.1, "radius": 6.0, "color": "#ffcf8a", "chain": false},
	{"a": "gravity", "b": "lightning", "name": "SINGULARITY", "mult": 2.5, "radius": 7.0, "color": "#ffe9a8", "chain": true},
]

const ELEMENT_COLORS: Dictionary = {
	"ice": "#7fdcff",
	"fire": "#ff8a4c",
	"lightning": "#c48cff",
	"gravity": "#ffd166",
	"physical": "#e8eefc",
}


static func get_hero(index: int) -> Dictionary:
	return HEROES[clampi(index, 0, HEROES.size() - 1)]


static func hero_count() -> int:
	return HEROES.size()


static func element_color(element: String) -> Color:
	return Color(ELEMENT_COLORS.get(element, "#e8eefc"))


## Returns {} when the pair does not react (same element, or physical damage).
static func reaction(first: String, second: String) -> Dictionary:
	if first == "" or second == "" or first == second:
		return {}
	for entry in REACTIONS:
		if (entry["a"] == first and entry["b"] == second) or (entry["b"] == first and entry["a"] == second):
			return entry
	return {}
