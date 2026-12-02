class_name RuneMatch
extends CanvasLayer

## Activity D2 — Rune Vault.
## A 30-second crystal-matching lock. Score charges weapon damage for the next
## missions (Game.weapon_charge), which is what makes vault runs worth doing.

const SIZE := 6
const DURATION := 32.0

var grid: Array = []
var selected: int = -1
var score: int = 0
var time_left: float = DURATION
var busy: bool = false
var finished: bool = false
var combo: int = 0
var exit_timer: float = 0.0
var board: RuneBoard
var timer_label: Label
var score_label: Label
var status_label: Label
var buff_label: Label
var panel: PanelContainer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 20
	Audio.request_music_level("rune", 2.0)
	_build_ui()
	_new_board()
	_refresh_labels()
	_clear_initial_matches()
	status_label.text = "TAP TWO ADJACENT CRYSTALS TO SWAP · MATCH 3+"


func _exit_tree() -> void:
	Audio.release_music_level("rune")


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.02, 0.06, 0.82)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)

	panel = PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -300.0
	panel.offset_right = 300.0
	panel.offset_top = -345.0
	panel.offset_bottom = 345.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.08, 0.16, 0.96)
	style.border_color = Color("#c48cff")
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.corner_radius_top_left = 16
	style.corner_radius_top_right = 16
	style.corner_radius_bottom_left = 16
	style.corner_radius_bottom_right = 16
	style.content_margin_left = 26
	style.content_margin_right = 26
	style.content_margin_top = 20
	style.content_margin_bottom = 20
	panel.add_theme_stylebox_override("panel", style)
	root.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)

	var title := _label("RUNE VAULT // CRYSTAL LOCK", 24, "#c48cff")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	column.add_child(header)
	timer_label = _label("0:32", 22, "#ffd166")
	timer_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(timer_label)
	score_label = _label("SCORE 0", 22, "#7fe9ff")
	score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	score_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(score_label)

	board = RuneBoard.new()
	board.cell_size = 58.0
	board.gap = 8.0
	board.custom_minimum_size = Vector2(6.0 * 66.0, 6.0 * 66.0)
	board.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	board.cell_pressed.connect(_on_cell_pressed)
	column.add_child(board)

	status_label = _label("TAP TWO ADJACENT CRYSTALS TO SWAP · MATCH 3+", 15, "#cfe4ff")
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(status_label)

	buff_label = _label("VAULT CHARGE: DMG x1.00", 16, "#ffd166")
	buff_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(buff_label)

	var close_button := Button.new()
	close_button.text = "CLOSE VAULT"
	close_button.custom_minimum_size = Vector2(0, 44)
	close_button.add_theme_font_size_override("font_size", 16)
	close_button.pressed.connect(_finish)
	column.add_child(close_button)


func _label(text: String, size: int, color: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color(color))
	return label


# --- grid logic -----------------------------------------------------------

func _new_board() -> void:
	grid.clear()
	for i in SIZE * SIZE:
		grid.append(randi() % RuneBoard.TYPES.size())
	board.setup(grid)


func _clear_initial_matches() -> void:
	var guard: int = 0
	while not _find_matches().is_empty() and guard < 60:
		guard += 1
		for index in _find_matches():
			grid[index] = randi() % RuneBoard.TYPES.size()
	board.setup(grid)


func _find_matches() -> Array:
	var matched: Dictionary = {}
	for row in SIZE:
		var run_start: int = 0
		for column in range(1, SIZE + 1):
			var same: bool = false
			if column < SIZE:
				var current: int = int(grid[row * SIZE + column])
				var previous: int = int(grid[row * SIZE + column - 1])
				same = current >= 0 and current == previous
			if not same:
				if column - run_start >= 3:
					for k in range(run_start, column):
						matched[row * SIZE + k] = true
				run_start = column
	for column in SIZE:
		var run_start: int = 0
		for row in range(1, SIZE + 1):
			var same: bool = false
			if row < SIZE:
				var current: int = int(grid[row * SIZE + column])
				var previous: int = int(grid[(row - 1) * SIZE + column])
				same = current >= 0 and current == previous
			if not same:
				if row - run_start >= 3:
					for k in range(run_start, row):
						matched[k * SIZE + column] = true
				run_start = row
	return matched.keys()


func _collapse() -> void:
	for column in SIZE:
		var survivors: Array = []
		for row in range(SIZE - 1, -1, -1):
			var value: int = int(grid[row * SIZE + column])
			if value >= 0:
				survivors.append(value)
		var row_index: int = SIZE - 1
		for value in survivors:
			grid[row_index * SIZE + column] = value
			row_index -= 1
		while row_index >= 0:
			grid[row_index * SIZE + column] = randi() % RuneBoard.TYPES.size()
			row_index -= 1


func _adjacent(first: int, second: int) -> bool:
	var first_column: int = first % SIZE
	var first_row: int = first / SIZE
	var second_column: int = second % SIZE
	var second_row: int = second / SIZE
	return absi(first_column - second_column) + absi(first_row - second_row) == 1


func _swap(first: int, second: int) -> void:
	var temporary: int = int(grid[first])
	grid[first] = grid[second]
	grid[second] = temporary


func _on_cell_pressed(index: int) -> void:
	if finished or busy:
		return
	if selected < 0:
		selected = index
		board.set_selected(selected)
		return
	if selected == index:
		selected = -1
		board.set_selected(-1)
		return
	if not _adjacent(selected, index):
		selected = index
		board.set_selected(selected)
		return
	var first: int = selected
	selected = -1
	board.set_selected(-1)
	_swap(first, index)
	if _find_matches().is_empty():
		_swap(first, index)
		board.setup(grid)
		Audio.play_sfx("rune_deny", -12.0)
		status_label.text = "NO MATCH — SWAP MUST CREATE A LINE OF 3"
		return
	board.setup(grid)
	_resolve()


func _resolve() -> void:
	busy = true
	combo = 0
	while true:
		var matches: Array = _find_matches()
		if matches.is_empty():
			break
		combo += 1
		score += matches.size() * 10 * combo
		Audio.play_sfx("rune_match", -8.0, 1.0 + float(combo) * 0.05)
		for index in matches:
			grid[index] = -1
		board.setup(grid)
		status_label.text = "COMBO x%d — %d CRYSTALS CHARGED" % [combo, matches.size()]
		_refresh_labels()
		await get_tree().create_timer(0.15, true).timeout
		_collapse()
		board.setup(grid)
		await get_tree().create_timer(0.15, true).timeout
	busy = false
	selected = -1
	board.set_selected(-1)
	_refresh_labels()


# --- loop -----------------------------------------------------------------

func _process(delta: float) -> void:
	if finished:
		return
	time_left = maxf(0.0, time_left - delta)
	if time_left <= 0.0:
		_finish()
		return
	_refresh_labels()


func _refresh_labels() -> void:
	var seconds: int = int(ceil(time_left))
	timer_label.text = "%d:%02d" % [seconds / 60, seconds % 60]
	score_label.text = "SCORE %d" % score
	buff_label.text = "VAULT CHARGE: DMG x%.2f" % _buff_value()


func _buff_value() -> float:
	return clampf(1.0 + float(score) / 2600.0, 1.0, 3.0)


func _finish() -> void:
	if finished:
		return
	finished = true
	busy = true
	var buff: float = _buff_value()
	Game.add_weapon_charge(buff, 90.0)
	Game.add_crystals(20 + int(score / 40.0))
	Game.missions_cleared += 1
	Game.save_state()
	status_label.text = "VAULT OPENED — WEAPON DAMAGE x%.2f FOR 90s" % buff
	buff_label.text = "RUN COMPLETE · SCORE %d" % score
	Audio.play_voice("vault_open")
	Game.toast_msg("RUNE VAULT OPENED — DMG x%.2f" % buff)
	get_tree().create_timer(2.6, true).timeout.connect(func() -> void:
		Game.action_requested.emit("rune_done"))
