extends Node

## Global game state, persistence and the input bus shared by touch HUD,
## keyboard and the current activity.

signal crystals_changed(total: int)
signal hero_changed(index: int)
signal toast(text: String)
signal mode_changed(mode: String)
signal objective_changed(text: String)
signal anchors_changed(done: int, total: int)
signal charge_changed(multiplier: float)
signal base_changed()
signal raid_state_changed(state: String, value: int)
signal action_requested(action: String)
signal move_input(vector: Vector2)
signal look_input(delta: Vector2)
signal storm_changed(active: bool)
signal shield_broken

const START_CRYSTALS := 150
const CHARGE_DECAY := 0.35
## Persistence format: v2 added the version tag, clamped loads and the atomic
## write. A file newer than this build is refused rather than half-read.
const SAVE_VERSION := 2
## Mirrors SkyCitadel.GRID. The smoke harness asserts the two still agree, so a
## board resized in one place cannot silently invalidate shared base codes.
const BASE_GRID := 12
## Mirrors SkyCitadel.BUILDINGS' keys, guarded by the same harness check.
const BASE_KINDS: Array = ["extractor", "turret", "laser"]
const BASE_CODE_VERSION := 1
## A full 12x12 board is 144 cells; a paste far past that is not a base code.
const BASE_CODE_MAX_CHARS := 4096

var crystals: int = START_CRYSTALS
var hero_index: int = 0
var weapon_charge: float = 1.0
var charge_timer: float = 0.0
var anchors_done: int = 0
var anchors_total: int = 3
var missions_cleared: int = 0
var best_rift_distance: int = 0
var input_locked: bool = false
var base_layout: Dictionary = {}
var current_mode: String = "archipelago"
var audio_master: float = 0.9
var audio_sfx: float = 0.85
var audio_voice: float = 1.0
var audio_music: float = 0.7

var _save_path := "user://skyfront.save"
## Set when the live save was unreadable and the backup was used, so the repair
## is written back once the rest of the state has been restored.
var _pending_repair: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_input_map()
	load_state()


func _process(delta: float) -> void:
	if weapon_charge > 1.0:
		charge_timer -= delta
		if charge_timer <= 0.0:
			weapon_charge = 1.0
			charge_changed.emit(weapon_charge)
			save_state()


## Save on every path a phone can take the game away: the window closing, the
## app being backgrounded, and the Android back gesture. Losing the last few
## seconds of progress because the player switched apps is not acceptable.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED \
			or what == NOTIFICATION_APPLICATION_FOCUS_OUT \
			or what == NOTIFICATION_WM_GO_BACK_REQUEST:
		save_state()


# --- economy ---------------------------------------------------------------

func add_crystals(amount: int) -> void:
	crystals = maxi(0, crystals + amount)
	crystals_changed.emit(crystals)


func spend_crystals(amount: int) -> bool:
	if crystals < amount:
		return false
	crystals -= amount
	crystals_changed.emit(crystals)
	return true


func add_weapon_charge(multiplier: float, seconds: float) -> void:
	weapon_charge = clampf(maxf(weapon_charge, multiplier), 1.0, 3.0)
	charge_timer = maxf(charge_timer, seconds)
	charge_changed.emit(weapon_charge)


# --- messaging -------------------------------------------------------------

func toast_msg(text: String) -> void:
	toast.emit(text)


func set_objective(text: String) -> void:
	objective_changed.emit(text)


func set_mode(mode: String) -> void:
	current_mode = mode
	mode_changed.emit(mode)


# --- Sky-Citadel base sharing ("Shadow Raid" codes) ------------------------

func export_base_code() -> String:
	var payload := {"v": BASE_CODE_VERSION, "cells": base_layout}
	return Marshalls.utf8_to_base64(JSON.stringify(payload))


## Loads a shared base only after it has been validated. A code is untrusted
## input: it arrives from the clipboard, so a wrong version, an oversized paste,
## out-of-bounds cells or an unknown building kind are refused instead of being
## handed to the citadel builder as if they were real structures.
func import_base_code(code: String) -> bool:
	var trimmed: String = code.strip_edges()
	if trimmed.is_empty() or trimmed.length() > BASE_CODE_MAX_CHARS:
		return false
	if trimmed.begins_with("VSKY-"):
		trimmed = trimmed.substr(5).strip_edges()
	if trimmed.is_empty():
		return false
	var decoded: String = Marshalls.base64_to_utf8(trimmed)
	if decoded.is_empty():
		return false
	var parsed: Variant = JSON.parse_string(decoded)
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	var data: Dictionary = parsed
	if int(data.get("v", 0)) != BASE_CODE_VERSION:
		return false
	if not data.has("cells") or typeof(data["cells"]) != TYPE_DICTIONARY:
		return false
	var raw: Dictionary = data["cells"]
	var clean: Dictionary = sanitise_layout(raw)
	# A code that carries cells but none of them validate is not a base the player
	# meant to load; refuse it rather than quietly wiping their own layout.
	if clean.is_empty() and not raw.is_empty():
		return false
	base_layout = clean
	base_changed.emit()
	save_state()
	return true


## Keeps only cells this build can actually build: two integer coordinates on
## the board and a kind from the citadel's own list. Everything else is dropped.
func sanitise_layout(raw: Dictionary) -> Dictionary:
	var clean: Dictionary = {}
	for key in raw.keys():
		if clean.size() >= BASE_GRID * BASE_GRID:
			break
		var parts: PackedStringArray = str(key).split(",")
		if parts.size() != 2:
			continue
		var xs: String = parts[0].strip_edges()
		var ys: String = parts[1].strip_edges()
		if not xs.is_valid_int() or not ys.is_valid_int():
			continue
		var x: int = int(xs)
		var y: int = int(ys)
		if x < 0 or y < 0 or x >= BASE_GRID or y >= BASE_GRID:
			continue
		var kind: String = str(raw[key])
		if not BASE_KINDS.has(kind):
			continue
		clean["%d,%d" % [x, y]] = kind
	return clean


# --- persistence -----------------------------------------------------------

## Writes through a temporary file, keeps the previous save as a `.bak` and only
## then swaps the new one in. A crash, a full disk or a killed process mid-write
## costs the last change rather than the entire progress file.
func save_state() -> void:
	var data := {
		"v": SAVE_VERSION,
		"crystals": crystals,
		"hero_index": hero_index,
		"weapon_charge": weapon_charge,
		"anchors_done": anchors_done,
		"missions_cleared": missions_cleared,
		"best_rift_distance": best_rift_distance,
		"base_layout": base_layout,
		"audio_master": audio_master,
		"audio_sfx": audio_sfx,
		"audio_voice": audio_voice,
		"audio_music": audio_music,
	}
	var payload: String = JSON.stringify(data)
	var save_name: String = _save_path.get_file()
	var tmp_name: String = save_name + ".tmp"
	var file := FileAccess.open("user://" + tmp_name, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(payload)
	file.close()
	# Absolute paths: DirAccess' relative calls resolve against the process
	# directory, not the opened data folder, on every platform this ships to.
	var save_abs: String = ProjectSettings.globalize_path(_save_path)
	var tmp_abs: String = ProjectSettings.globalize_path("user://" + tmp_name)
	if FileAccess.file_exists(_save_path):
		DirAccess.copy_absolute(save_abs, save_abs + ".bak")
	var swapped: bool = DirAccess.rename_absolute(tmp_abs, save_abs) == OK
	if not swapped:
		# Some data directories refuse renames; overwrite in place rather than
		# losing the save altogether.
		var direct := FileAccess.open(_save_path, FileAccess.WRITE)
		if direct == null:
			return
		direct.store_string(payload)
		direct.close()
		DirAccess.remove_absolute(tmp_abs)


## Reads one save file and answers {} for anything unreadable, unparsable or
## written by a newer build. Missing `v` is accepted as the original format, so
## existing players keep their progress across the upgrade.
func _read_save(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var data: Dictionary = parsed
	var version: int = int(data.get("v", 1))
	if version < 1 or version > SAVE_VERSION:
		return {}
	return data


func load_state() -> void:
	var data: Dictionary = _read_save(_save_path)
	if data.is_empty():
		# A torn or corrupt file is not a reason to lose everything: fall back to
		# the previous save and rewrite the live file from it.
		data = _read_save(_save_path + ".bak")
		if not data.is_empty():
			_pending_repair = true
	if data.is_empty():
		return
	crystals = maxi(0, int(data.get("crystals", START_CRYSTALS)))
	hero_index = clampi(int(data.get("hero_index", 0)), 0, HeroDefs.hero_count() - 1)
	weapon_charge = clampf(float(data.get("weapon_charge", 1.0)), 1.0, 3.0)
	anchors_done = clampi(int(data.get("anchors_done", 0)), 0, anchors_total)
	missions_cleared = maxi(0, int(data.get("missions_cleared", 0)))
	best_rift_distance = maxi(0, int(data.get("best_rift_distance", 0)))
	audio_master = clampf(float(data.get("audio_master", 0.9)), 0.0, 1.0)
	audio_sfx = clampf(float(data.get("audio_sfx", 0.85)), 0.0, 1.0)
	audio_voice = clampf(float(data.get("audio_voice", 1.0)), 0.0, 1.0)
	audio_music = clampf(float(data.get("audio_music", 0.7)), 0.0, 1.0)
	var layout: Variant = data.get("base_layout", {})
	if typeof(layout) == TYPE_DICTIONARY:
		base_layout = sanitise_layout(layout)
	if _pending_repair:
		_pending_repair = false
		save_state()


# --- input -----------------------------------------------------------------

## Actions are declared in code so the project file stays portable and every
## binding is documented in one place (keyboard + desktop testing).
func _build_input_map() -> void:
	_add_keys("move_fwd", [KEY_W, KEY_UP])
	_add_keys("move_back", [KEY_S, KEY_DOWN])
	_add_keys("move_left", [KEY_A, KEY_LEFT])
	_add_keys("move_right", [KEY_D, KEY_RIGHT])
	_add_keys("jump", [KEY_SPACE])
	_add_keys("sprint", [KEY_SHIFT])
	_add_keys("ability", [KEY_Q])
	_add_keys("grapple", [KEY_F])
	_add_keys("build_wall", [KEY_B])
	_add_keys("build_ramp", [KEY_V])
	_add_keys("build_pad", [KEY_C])
	_add_keys("interact", [KEY_E])
	_add_keys("hero_1", [KEY_1])
	_add_keys("hero_2", [KEY_2])
	_add_keys("hero_3", [KEY_3])
	_add_keys("hero_4", [KEY_4])
	_add_keys("mode_citadel", [KEY_T])
	_add_keys("mode_rift", [KEY_R])
	_add_keys("mode_rune", [KEY_Z])
	_add_keys("mode_home", [KEY_Y])
	_add_keys("help", [KEY_H])
	_add_keys("audio", [KEY_M])
	_add_mouse("fire", MOUSE_BUTTON_LEFT)


func _add_keys(action: String, keys: Array) -> void:
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action, 0.2)
	for key in keys:
		var event := InputEventKey.new()
		event.physical_keycode = key
		InputMap.action_add_event(action, event)


func _add_mouse(action: String, button: MouseButton) -> void:
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action, 0.2)
	var event := InputEventMouseButton.new()
	event.button_index = button
	InputMap.action_add_event(action, event)
