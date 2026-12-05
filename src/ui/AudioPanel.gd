class_name AudioPanel
extends Control

## Small audio mixer: linear master / SFX / voice sliders with live feedback,
## a test button per channel, and persistence through Game.save_state().

signal closed

var master_slider: HSlider
var sfx_slider: HSlider
var voice_slider: HSlider
var music_slider: HSlider
var master_value: Label
var sfx_value: Label
var voice_value: Label
var music_value: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.02, 0.06, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -220.0
	panel.offset_right = 220.0
	panel.offset_top = -178.0
	panel.offset_bottom = 178.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.08, 0.16, 0.97)
	style.border_color = Color("#bfefff")
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.corner_radius_top_left = 14
	style.corner_radius_top_right = 14
	style.corner_radius_bottom_left = 14
	style.corner_radius_bottom_right = 14
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 18
	style.content_margin_bottom = 18
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)

	var title := _label("AUDIO MIXER", 22, "#bfefff")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var hint := _label("M or ESC to close", 12, "#8fb8d8")
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(hint)

	var master_row := _build_row(column, "MASTER", Game.audio_master,
			func(value: float) -> void: Audio.set_master(value))
	master_slider = master_row[0]
	master_value = master_row[1]
	var sfx_row := _build_row(column, "SFX", Game.audio_sfx,
			func(value: float) -> void: Audio.set_sfx(value))
	sfx_slider = sfx_row[0]
	sfx_value = sfx_row[1]
	var voice_row := _build_row(column, "VOICE", Game.audio_voice,
			func(value: float) -> void: Audio.set_voice(value))
	voice_slider = voice_row[0]
	voice_value = voice_row[1]
	var music_row := _build_row(column, "MUSIC", Game.audio_music,
			func(value: float) -> void: Audio.set_music(value))
	music_slider = music_row[0]
	music_value = music_row[1]

	var test_row := HBoxContainer.new()
	test_row.add_theme_constant_override("separation", 8)
	column.add_child(test_row)
	var test_sfx := _button("TEST SFX")
	test_sfx.pressed.connect(func() -> void:
		Audio.play_sfx("reaction", -3.0)
		Audio.play_sfx("shot_ice", -6.0))
	test_row.add_child(test_sfx)
	var test_voice := _button("TEST VOICE")
	test_voice.pressed.connect(func() -> void: Audio.play_voice("kaida_ability"))
	test_row.add_child(test_voice)
	var close_button := _button("CLOSE")
	close_button.pressed.connect(_close)
	test_row.add_child(close_button)

	_refresh_labels()
	Audio.apply_saved_volumes()


func _label(text: String, size: int, color: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color(color))
	return label


## Returns [slider, value_label] so the caller can keep references.
func _build_row(parent: Container, text: String, initial: float, setter: Callable) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	var name_label := _label(text, 14, "#cfe4ff")
	name_label.custom_minimum_size = Vector2(70, 0)
	row.add_child(name_label)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = clampf(initial, 0.0, 1.0)
	slider.custom_minimum_size = Vector2(210, 26)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider)
	var value_label := _label("%d%%" % int(round(initial * 100.0)), 14, "#7fe9ff")
	value_label.custom_minimum_size = Vector2(50, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)

	slider.value_changed.connect(func(value: float) -> void:
		setter.call(value)
		_refresh_labels())
	slider.drag_ended.connect(func(_changed: bool) -> void:
		Audio.play_sfx("ui", -18.0)
		Game.save_state())
	return [slider, value_label]


func _button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 40)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 13)
	button.add_theme_color_override("font_color", Color("#eaf4ff"))
	button.add_theme_stylebox_override("normal", _style(Color(0.06, 0.11, 0.22, 0.9)))
	button.add_theme_stylebox_override("hover", _style(Color(0.12, 0.2, 0.36, 0.95)))
	button.add_theme_stylebox_override("pressed", _style(Color(0.18, 0.3, 0.5, 1.0)))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return button


func _style(bg: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = Color("#3f6f90")
	style.border_width_left = 1
	style.border_width_right = 1
	style.border_width_top = 1
	style.border_width_bottom = 1
	style.corner_radius_top_left = 7
	style.corner_radius_top_right = 7
	style.corner_radius_bottom_left = 7
	style.corner_radius_bottom_right = 7
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style


func _refresh_labels() -> void:
	if master_slider == null:
		return
	master_value.text = "%d%%" % int(round(master_slider.value * 100.0))
	sfx_value.text = "%d%%" % int(round(sfx_slider.value * 100.0))
	voice_value.text = "%d%%" % int(round(voice_slider.value * 100.0))
	music_value.text = "%d%%" % int(round(music_slider.value * 100.0))


func _close() -> void:
	Audio.play_sfx("ui", -14.0)
	Game.save_state()
	closed.emit()
