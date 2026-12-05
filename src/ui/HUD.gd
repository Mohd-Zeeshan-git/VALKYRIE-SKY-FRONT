class_name SkyHUD
extends CanvasLayer

## Heads-up display shared by every activity. Touch-first, but every button is
## also bound to a keyboard key so the game is fully playable on desktop.

## Shield-break pulse: the bar itself blinks for a beat, with a tick on each
## blink, so the warning also carries when the screen is not being watched.
## The blink lives in the trough behind the fill, never in the fill itself: the
## cyan run is what says how much shield is left, so it must not be recoloured.
const SHIELD_PULSE_TIME := 0.6
const SHIELD_PULSE_BLINKS := 3.0
const SHIELD_BASE_COLOR := Color("#7fe9ff")
const BAR_TROUGH_COLOR := Color(0.03, 0.05, 0.1, 0.75)
const SHIELD_TROUGH_ALERT := Color(0.627, 0.086, 0.157, 0.75)
## Dim cyan, well short of the fill: the trough warming toward it says the
## shield is coming back without pretending to be shield that is already there.
const SHIELD_TROUGH_RECOVER := Color(0.071, 0.29, 0.369, 0.75)
## A shade under the usual base, used after a break so the empty bar sits visibly
## held through the regeneration delay instead of looking merely idle.
const SHIELD_TROUGH_HELD := Color(0.012, 0.022, 0.046, 0.75)
const SHIELD_TICK_TOP_PITCH := 1.24
const SHIELD_TICK_DB_FIRST := -14.0
const SHIELD_TICK_DB_LAST := -6.0

var mode: String = "archipelago"
var player_ref: SkyHero = null

var root: Control
var crystal_label: Label
var objective_label: Label
var charge_label: Label
var mode_label: Label
var toast_label: Label
var hint_label: Label
var health_bar: ProgressBar
var shield_bar: ProgressBar
var stamina_bar: ProgressBar
var hero_buttons: Array = []
var ability_button: Button
var combat_panel: Control
var citadel_panel: Control
var rift_panel: Control
var mode_panel: Control
var hero_panel: Control
var stick: TouchStick
var look_pad: TouchLook
var help_panel: Control
var toast_timer: float = 0.0
var cooldown_band: Label
var audio_button: Button
var audio_panel: AudioPanel
var caption_label: Label
var caption_timer: float = 0.0
var shield_fill: StyleBoxFlat
var shield_trough: StyleBoxFlat
var shield_pulse_timer: float = 0.0
var shield_pulse_ticks: int = 0
var shield_broken: bool = false
var shield_tick_pitches: Array = []
var shield_tick_gains: Array = []


func _ready() -> void:
	layer = 10
	_build_root()
	_build_look_pad()
	_build_stats()
	_build_mode_buttons()
	_build_hero_bar()
	_build_combat_panel()
	_build_citadel_panel()
	_build_rift_panel()
	_build_touch_controls()
	_build_help()
	_build_audio()
	Game.toast.connect(_on_toast)
	Game.crystals_changed.connect(_on_crystals)
	Game.mode_changed.connect(set_mode)
	Game.hero_changed.connect(_on_hero_changed)
	Audio.voice_started.connect(_on_voice_started)
	Game.shield_broken.connect(_on_shield_broken)
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area()
	set_mode("archipelago")


## Mobile cutouts: pull the whole HUD inside the display's safe area, so a notch,
## a punch-hole camera or a rounded corner cannot sit on the shield bar, the mode
## row or the thumbstick. Desktop and headless report a full-screen safe area, so
## this resolves to no inset at all there.
func _apply_safe_area() -> void:
	if root == null or not is_inside_tree():
		return
	var screen: Rect2i = DisplayServer.get_display_safe_area()
	var total: Vector2i = DisplayServer.screen_get_size()
	if screen.size.x <= 0 or screen.size.y <= 0 or total.x <= 0 or total.y <= 0:
		return
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 0.0
	root.offset_top = 0.0
	root.offset_right = 0.0
	root.offset_bottom = 0.0
	var left: int = maxi(0, screen.position.x)
	var top: int = maxi(0, screen.position.y)
	var right: int = maxi(0, total.x - screen.position.x - screen.size.x)
	var bottom: int = maxi(0, total.y - screen.position.y - screen.size.y)
	if left == 0 and top == 0 and right == 0 and bottom == 0:
		return
	# Safe area is reported in screen pixels; the HUD lays out in stretched
	# viewport units, so convert before applying it.
	var view: Vector2 = get_viewport().get_visible_rect().size
	var scale := Vector2(view.x / float(total.x), view.y / float(total.y))
	root.offset_left = float(left) * scale.x
	root.offset_top = float(top) * scale.y
	root.offset_right = -float(right) * scale.x
	root.offset_bottom = -float(bottom) * scale.y


func _build_root() -> void:
	root = Control.new()
	root.name = "HUDRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)


# --- helper factories ------------------------------------------------------

func _label(text: String, size: int, color: String = "#e8eefc") -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color(color))
	label.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.08, 0.9))
	label.add_theme_constant_override("outline_size", 6)
	return label


func _bar(color: Color, width: float) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.max_value = 100.0
	bar.value = 100.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(width, 14)
	var bg := StyleBoxFlat.new()
	bg.bg_color = BAR_TROUGH_COLOR
	bg.corner_radius_top_left = 6
	bg.corner_radius_top_right = 6
	bg.corner_radius_bottom_left = 6
	bg.corner_radius_bottom_right = 6
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.corner_radius_top_left = 6
	fill.corner_radius_top_right = 6
	fill.corner_radius_bottom_left = 6
	fill.corner_radius_bottom_right = 6
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _button(text: String, action: String, min_size: Vector2, accent: Color) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = min_size
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 14)
	button.add_theme_color_override("font_color", Color("#eaf4ff"))
	button.add_theme_color_override("font_hover_color", Color("#ffffff"))
	button.add_theme_color_override("font_pressed_color", Color("#ffffff"))
	button.add_theme_stylebox_override("normal", _style(Color(0.05, 0.09, 0.18, 0.78), accent))
	button.add_theme_stylebox_override("hover", _style(Color(0.1, 0.18, 0.32, 0.9), accent))
	button.add_theme_stylebox_override("pressed", _style(Color(0.16, 0.28, 0.46, 0.95), accent))
	var empty := StyleBoxEmpty.new()
	button.add_theme_stylebox_override("focus", empty)
	button.pressed.connect(func() -> void:
		if action != "":
			Audio.play_sfx("ui", -16.0)
		Game.action_requested.emit(action))
	return button


func _style(bg: Color, accent: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = accent
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.corner_radius_top_left = 8
	style.corner_radius_top_right = 8
	style.corner_radius_bottom_left = 8
	style.corner_radius_bottom_right = 8
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style


# --- panels ----------------------------------------------------------------

func _build_stats() -> void:
	var panel := VBoxContainer.new()
	panel.anchor_left = 0.0
	panel.anchor_top = 0.0
	panel.anchor_right = 0.0
	panel.anchor_bottom = 0.0
	panel.offset_left = 22.0
	panel.offset_top = 16.0
	panel.offset_right = 560.0
	panel.offset_bottom = 240.0
	panel.add_theme_constant_override("separation", 4)
	root.add_child(panel)

	var title := _label("VALKYRIE SKY-FRONT", 24, "#bfefff")
	panel.add_child(title)
	mode_label = _label("MODE // ARCHIPELAGO", 13, "#8fb8d8")
	panel.add_child(mode_label)
	crystal_label = _label("◆ 150 SKY-CRYSTALS", 20, "#7cf5c8")
	panel.add_child(crystal_label)
	charge_label = _label("", 14, "#ffd166")
	panel.add_child(charge_label)

	health_bar = _bar(Color("#ff5f7e"), 300)
	panel.add_child(health_bar)
	shield_bar = _bar(SHIELD_BASE_COLOR, 300)
	panel.add_child(shield_bar)
	shield_fill = shield_bar.get_theme_stylebox("fill") as StyleBoxFlat
	shield_trough = shield_bar.get_theme_stylebox("background") as StyleBoxFlat
	stamina_bar = _bar(Color("#ffd166"), 300)
	panel.add_child(stamina_bar)

	objective_label = _label("", 15, "#cfe4ff")
	objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective_label.custom_minimum_size = Vector2(520, 0)
	panel.add_child(objective_label)

	cooldown_band = _label("", 14, "#ffe9a8")
	panel.add_child(cooldown_band)


func _build_mode_buttons() -> void:
	mode_panel = HBoxContainer.new()
	mode_panel.anchor_left = 1.0
	mode_panel.anchor_right = 1.0
	mode_panel.anchor_top = 0.0
	mode_panel.anchor_bottom = 0.0
	mode_panel.offset_left = -430.0
	mode_panel.offset_right = -20.0
	mode_panel.offset_top = 16.0
	mode_panel.offset_bottom = 62.0
	mode_panel.alignment = BoxContainer.ALIGNMENT_END
	mode_panel.add_theme_constant_override("separation", 6)
	root.add_child(mode_panel)
	mode_panel.add_child(_button("SKY [Y]", "mode_home", Vector2(96, 40), Color("#7fe9ff")))
	mode_panel.add_child(_button("RIFT [R]", "mode_rift", Vector2(96, 40), Color("#ffd166")))
	mode_panel.add_child(_button("RUNE [Z]", "mode_rune", Vector2(96, 40), Color("#c48cff")))
	mode_panel.add_child(_button("CITADEL [T]", "mode_citadel", Vector2(110, 40), Color("#7cf5c8")))


func _build_hero_bar() -> void:
	hero_panel = VBoxContainer.new()
	hero_panel.anchor_left = 1.0
	hero_panel.anchor_right = 1.0
	hero_panel.anchor_top = 0.5
	hero_panel.anchor_bottom = 0.5
	hero_panel.offset_left = -188.0
	hero_panel.offset_right = -22.0
	hero_panel.offset_top = -132.0
	hero_panel.offset_bottom = 132.0
	hero_panel.add_theme_constant_override("separation", 8)
	root.add_child(hero_panel)
	for i in HeroDefs.hero_count():
		var hero := HeroDefs.get_hero(i)
		var button := _button("%d %s" % [i + 1, hero["name"]], "hero_%d" % i,
				Vector2(160, 58), Color(hero["color"]))
		button.add_theme_font_size_override("font_size", 13)
		hero_panel.add_child(button)
		hero_buttons.append(button)


func _build_combat_panel() -> void:
	combat_panel = GridContainer.new()
	combat_panel.columns = 4
	combat_panel.anchor_left = 1.0
	combat_panel.anchor_right = 1.0
	combat_panel.anchor_top = 1.0
	combat_panel.anchor_bottom = 1.0
	combat_panel.offset_left = -430.0
	combat_panel.offset_right = -20.0
	combat_panel.offset_top = -176.0
	combat_panel.offset_bottom = -20.0
	combat_panel.add_theme_constant_override("h_separation", 6)
	combat_panel.add_theme_constant_override("v_separation", 6)
	root.add_child(combat_panel)

	var fire := _button("FIRE", "", Vector2(96, 74), Color("#ff5f7e"))
	fire.add_theme_font_size_override("font_size", 18)
	fire.button_down.connect(func() -> void: Game.action_requested.emit("fire_down"))
	fire.button_up.connect(func() -> void: Game.action_requested.emit("fire_up"))
	combat_panel.add_child(fire)
	var jump_button := _button("JUMP\nHOLD = GLIDE", "", Vector2(96, 74), Color("#7fe9ff"))
	jump_button.add_theme_font_size_override("font_size", 11)
	jump_button.button_down.connect(func() -> void: Game.action_requested.emit("jump_down"))
	jump_button.button_up.connect(func() -> void: Game.action_requested.emit("jump_up"))
	combat_panel.add_child(jump_button)
	combat_panel.add_child(_button("GRAPPLE\n[F]", "grapple", Vector2(96, 74), Color("#8ff5ff")))
	ability_button = _button("ABILITY\n[Q]", "ability", Vector2(96, 74), Color("#ffd166"))
	ability_button.add_theme_font_size_override("font_size", 13)
	combat_panel.add_child(ability_button)
	combat_panel.add_child(_button("WALL 5\n[B]", "build_wall", Vector2(96, 66), Color("#59c8ff")))
	combat_panel.add_child(_button("RAMP 6\n[V]", "build_ramp", Vector2(96, 66), Color("#ffcf6b")))
	combat_panel.add_child(_button("PAD 4\n[C]", "build_pad", Vector2(96, 66), Color("#7cf5c8")))
	combat_panel.add_child(_button("USE\n[E]", "interact", Vector2(96, 66), Color("#e8eefc")))


func _build_citadel_panel() -> void:
	citadel_panel = GridContainer.new()
	citadel_panel.columns = 5
	citadel_panel.anchor_left = 1.0
	citadel_panel.anchor_right = 1.0
	citadel_panel.anchor_top = 1.0
	citadel_panel.anchor_bottom = 1.0
	citadel_panel.offset_left = -560.0
	citadel_panel.offset_right = -20.0
	citadel_panel.offset_top = -230.0
	citadel_panel.offset_bottom = -20.0
	citadel_panel.add_theme_constant_override("h_separation", 6)
	citadel_panel.add_theme_constant_override("v_separation", 6)
	root.add_child(citadel_panel)
	citadel_panel.add_child(_button("EXTRACTOR\n40", "build_extractor", Vector2(100, 62), Color("#7cf5c8")))
	citadel_panel.add_child(_button("TURRET\n60", "build_turret", Vector2(100, 62), Color("#7fe9ff")))
	citadel_panel.add_child(_button("LASER\n90", "build_laser", Vector2(100, 62), Color("#c48cff")))
	citadel_panel.add_child(_button("RAID\nSTART", "raid", Vector2(100, 62), Color("#ff5f7e")))
	citadel_panel.add_child(_button("RETURN\n[Y]", "mode_home", Vector2(100, 62), Color("#8fb8d8")))
	citadel_panel.add_child(_button("DRONE\n3", "card_drone", Vector2(100, 62), Color("#7fe9ff")))
	citadel_panel.add_child(_button("MECH\n6", "card_mech", Vector2(100, 62), Color("#ffd166")))
	citadel_panel.add_child(_button("ORBITAL\n8", "card_orbital", Vector2(100, 62), Color("#ff9a5c")))
	citadel_panel.add_child(_button("SHARE\nBASE", "share_base", Vector2(100, 62), Color("#bfefff")))
	citadel_panel.add_child(_button("LOAD\nCODE", "import_base", Vector2(100, 62), Color("#bfefff")))


func _build_rift_panel() -> void:
	rift_panel = HBoxContainer.new()
	rift_panel.anchor_left = 1.0
	rift_panel.anchor_right = 1.0
	rift_panel.anchor_top = 1.0
	rift_panel.anchor_bottom = 1.0
	rift_panel.offset_left = -520.0
	rift_panel.offset_right = -20.0
	rift_panel.offset_top = -110.0
	rift_panel.offset_bottom = -20.0
	rift_panel.alignment = BoxContainer.ALIGNMENT_END
	rift_panel.add_theme_constant_override("separation", 6)
	root.add_child(rift_panel)
	rift_panel.add_child(_button("◀\nLEFT", "rift_left", Vector2(92, 80), Color("#7fe9ff")))
	rift_panel.add_child(_button("▶\nRIGHT", "rift_right", Vector2(92, 80), Color("#7fe9ff")))
	rift_panel.add_child(_button("JUMP\n[SPACE]", "rift_jump", Vector2(92, 80), Color("#7cf5c8")))
	rift_panel.add_child(_button("SLIDE\n[CTRL]", "rift_slide", Vector2(92, 80), Color("#ffd166")))
	rift_panel.add_child(_button("BAIL\n[Y]", "mode_home", Vector2(92, 80), Color("#ff5f7e")))


func _build_look_pad() -> void:
	# Added first so every button above it stays tappable.
	look_pad = TouchLook.new()
	look_pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	look_pad.anchor_left = 0.35
	look_pad.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(look_pad)


func _build_touch_controls() -> void:
	stick = TouchStick.new()
	stick.anchor_left = 0.0
	stick.anchor_top = 1.0
	stick.anchor_right = 0.0
	stick.anchor_bottom = 1.0
	stick.offset_left = 24.0
	stick.offset_right = 214.0
	stick.offset_top = -214.0
	stick.offset_bottom = -24.0
	root.add_child(stick)

	hint_label = _label("CLICK WORLD TO AIM · Q ABILITY · 1-4 HEROES · B/V/C BUILD · E INTERACT · T/R/Z MODES · ESC CURSOR",
			12, "#8fb8d8")
	hint_label.anchor_left = 0.0
	hint_label.anchor_right = 1.0
	hint_label.anchor_top = 1.0
	hint_label.anchor_bottom = 1.0
	hint_label.offset_left = 240.0
	hint_label.offset_right = -560.0
	hint_label.offset_top = -34.0
	hint_label.offset_bottom = -10.0
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(hint_label)

	toast_label = _label("", 20, "#ffffff")
	toast_label.anchor_left = 0.0
	toast_label.anchor_right = 1.0
	toast_label.anchor_top = 1.0
	toast_label.anchor_bottom = 1.0
	toast_label.offset_left = 240.0
	toast_label.offset_right = -240.0
	toast_label.offset_top = -92.0
	toast_label.offset_bottom = -44.0
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.modulate = Color(1, 1, 1, 0)
	root.add_child(toast_label)

	var crosshair := _label("+", 26, "#bfefff")
	crosshair.anchor_left = 0.5
	crosshair.anchor_right = 0.5
	crosshair.anchor_top = 0.5
	crosshair.anchor_bottom = 0.5
	crosshair.offset_left = -12.0
	crosshair.offset_right = 12.0
	crosshair.offset_top = -20.0
	crosshair.offset_bottom = 8.0
	crosshair.modulate = Color(1, 1, 1, 0.55)
	crosshair.name = "Crosshair"
	root.add_child(crosshair)


func _build_help() -> void:
	help_panel = Control.new()
	help_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	help_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	help_panel.visible = false
	root.add_child(help_panel)
	var background := ColorRect.new()
	background.color = Color(0.01, 0.02, 0.05, 0.88)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	help_panel.add_child(background)
	var text := RichTextLabel.new()
	text.bbcode_enabled = true
	text.set_anchors_preset(Control.PRESET_FULL_RECT)
	text.offset_left = 60.0
	text.offset_top = 40.0
	text.offset_right = -60.0
	text.offset_bottom = -40.0
	text.add_theme_font_size_override("normal_font_size", 18)
	text.text = """
[center][color=#bfefff][font_size=30]VALKYRIE SKY-FRONT[/font_size][/color]
[color=#8fb8d8]one package · four activities · offline[/color][/center]

[color=#7fe9ff]FLIGHT & COMBAT[/color]
[code]WASD / joystick   move            SHIFT   sprint (stamina)
SPACE             jump; hold in the air to glide
F                 grapple to any surface
MOUSE / right drag  aim & fire (hold LMB or FIRE button)
1 2 3 4           swap hero mid-combo        Q   signature ability[/code]

[color=#7fe9ff]POCKET-BUILDING[/color]
[code]B  energy wall (5)     V  ramp (6)     C  bounce pad (4)[/code]
Cover is temporary — build it, break line of sight, push.

[color=#7fe9ff]ACTIVITIES[/color]
[code]Y  Sky Archipelago (open world)      R  Rift Run (runner)
Z  Rune Vault (match-3 lock)          T  Sky-Citadel (base + card defense)[/code]

[color=#7fe9ff]SYSTEM[/color]
[code]H  this panel      M  audio mixer      ESC  free the mouse cursor      E  interact[/code]

[color=#ffd166]ELEMENTAL REACTIONS[/color] ice + fire = SHATTER · ice + lightning = SUPERCONDUCT
fire + lightning = OVERLOAD · gravity + anything = COLLAPSE / SINGULARITY

[center][color=#8fb8d8]Press H to close[/color][/center]
"""
	help_panel.add_child(text)


func _build_audio() -> void:
	audio_button = _button("AUDIO [M]", "", Vector2(96, 34), Color("#bfefff"))
	audio_button.anchor_left = 1.0
	audio_button.anchor_right = 1.0
	audio_button.anchor_top = 0.0
	audio_button.anchor_bottom = 0.0
	audio_button.offset_left = -118.0
	audio_button.offset_right = -22.0
	audio_button.offset_top = 70.0
	audio_button.offset_bottom = 104.0
	audio_button.add_theme_font_size_override("font_size", 12)
	audio_button.pressed.connect(toggle_audio_panel)
	root.add_child(audio_button)

	audio_panel = AudioPanel.new()
	audio_panel.visible = false
	audio_panel.closed.connect(func() -> void: audio_panel.visible = false)
	root.add_child(audio_panel)

	caption_label = _label("", 18, "#ffe9a8")
	caption_label.anchor_left = 0.0
	caption_label.anchor_right = 1.0
	caption_label.anchor_top = 1.0
	caption_label.anchor_bottom = 1.0
	caption_label.offset_left = 240.0
	caption_label.offset_right = -240.0
	caption_label.offset_top = -136.0
	caption_label.offset_bottom = -104.0
	caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption_label.modulate = Color(1, 1, 1, 0)
	root.add_child(caption_label)


func toggle_audio_panel() -> void:
	if audio_panel == null:
		return
	audio_panel.visible = not audio_panel.visible
	if audio_panel.visible:
		help_panel.visible = false
	Audio.play_sfx("ui", -12.0)


func _on_voice_started(caption: String) -> void:
	if caption_label == null:
		return
	caption_label.text = caption
	caption_label.modulate = Color(1, 1, 1, 1)
	caption_timer = 2.4


func _on_shield_broken() -> void:
	if shield_bar == null or shield_trough == null:
		return
	shield_pulse_timer = SHIELD_PULSE_TIME
	shield_pulse_ticks = 1
	shield_broken = true
	shield_tick_pitches.clear()
	shield_tick_gains.clear()
	shield_trough.bg_color = BAR_TROUGH_COLOR
	_play_shield_tick()


## One tick per blink, each a step higher and louder so the three blinks build.
## The tick keeps its own gain curve on the SFX bus, so the user's SFX volume
## still governs it while the last blink lands well above the first.
func _play_shield_tick() -> void:
	var step: float = float(shield_pulse_ticks - 1) / maxf(SHIELD_PULSE_BLINKS - 1.0, 1.0)
	var pitch: float = lerpf(1.0, SHIELD_TICK_TOP_PITCH, step)
	var volume_db: float = lerpf(SHIELD_TICK_DB_FIRST, SHIELD_TICK_DB_LAST, step)
	shield_tick_pitches.append(pitch)
	shield_tick_gains.append(volume_db)
	Audio.play_sfx("shield_tick", volume_db, pitch)


func _settle_shield_pulse() -> void:
	if shield_trough != null:
		shield_trough.bg_color = SHIELD_TROUGH_HELD if shield_broken else BAR_TROUGH_COLOR


## After a break the trough has two states: while the shield is held down, still
## waiting out its regeneration delay, it stays at the deeper held colour; once it
## starts refilling it warms from there toward a dim cyan in step with the
## recovery, so the bar reads as coming back rather than merely empty. The pulse
## owns the trough while it runs, so warning and recovery never fight over it.
func _update_shield_trough(hero: SkyHero) -> void:
	if shield_trough == null or shield_pulse_timer > 0.0:
		return
	var recovered: bool = hero.shield >= hero.shield_max - 0.01
	if recovered:
		shield_broken = false
	var cold: Color = SHIELD_TROUGH_HELD if shield_broken else BAR_TROUGH_COLOR
	var refilling: bool = not recovered and hero.shield_delay <= 0.0
	var warmth: float = hero.shield_fraction() if refilling else 0.0
	shield_trough.bg_color = cold.lerp(SHIELD_TROUGH_RECOVER, warmth)


# --- state -----------------------------------------------------------------

func set_mode(new_mode: String) -> void:
	mode = new_mode
	if mode_label != null:
		mode_label.text = "MODE // " + new_mode.to_upper()
	if combat_panel != null:
		combat_panel.visible = new_mode == "archipelago"
		citadel_panel.visible = new_mode == "citadel"
		rift_panel.visible = new_mode == "rift"
		hero_panel.visible = new_mode == "archipelago"
		mode_panel.visible = new_mode == "archipelago"
		hint_label.visible = new_mode == "archipelago"
		stick.visible = new_mode == "archipelago"
		look_pad.visible = new_mode == "archipelago"
		if health_bar != null:
			health_bar.visible = new_mode == "archipelago"
			shield_bar.visible = new_mode == "archipelago"
			stamina_bar.visible = new_mode == "archipelago"


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("help"):
		help_panel.visible = not help_panel.visible
		audio_panel.visible = false
	elif event.is_action_pressed("audio"):
		toggle_audio_panel()


func _on_crystals(total: int) -> void:
	if crystal_label != null:
		crystal_label.text = "◆ %d SKY-CRYSTALS" % total


func _on_hero_changed(index: int) -> void:
	for i in hero_buttons.size():
		hero_buttons[i].modulate = Color(1, 1, 1, 1) if i == index else Color(0.75, 0.8, 0.9, 0.85)


func _on_toast(text: String) -> void:
	toast_label.text = text
	toast_label.modulate = Color(1, 1, 1, 1)
	toast_timer = 2.6


func _process(delta: float) -> void:
	player_ref = get_tree().get_first_node_in_group("player") as SkyHero
	if player_ref != null and is_instance_valid(player_ref):
		health_bar.max_value = player_ref.hp_max
		health_bar.value = player_ref.hp
		shield_bar.max_value = player_ref.shield_max
		shield_bar.value = player_ref.shield
		_update_shield_trough(player_ref)
		stamina_bar.value = player_ref.stamina
		ability_button.text = "ABILITY\n[Q]" if player_ref.ability_cd <= 0.0 \
				else "ABILITY\n%.1fs" % player_ref.ability_cd
		for i in hero_buttons.size():
			var hero := HeroDefs.get_hero(i)
			if i == player_ref.hero_index:
				var ready_text := "READY" if player_ref.ability_cd <= 0.0 else "%.1fs" % player_ref.ability_cd
				hero_buttons[i].text = "%d %s\n%s" % [i + 1, hero["name"], ready_text]
			else:
				hero_buttons[i].text = "%d %s\n%s" % [i + 1, hero["name"], hero["role"]]
	crystal_label.text = "◆ %d SKY-CRYSTALS" % Game.crystals
	charge_label.text = "" if Game.weapon_charge <= 1.001 \
			else "RUNE CHARGE · DMG x%.2f · %ds" % [Game.weapon_charge, int(Game.charge_timer)]
	if toast_timer > 0.0:
		toast_timer -= delta
		toast_label.modulate.a = clampf(toast_timer / 0.7, 0.0, 1.0)
	if caption_timer > 0.0:
		caption_timer -= delta
		caption_label.modulate.a = clampf(caption_timer / 0.6, 0.0, 1.0)
	if shield_pulse_timer > 0.0:
		shield_pulse_timer = maxf(0.0, shield_pulse_timer - delta)
		if shield_pulse_timer <= 0.0:
			_settle_shield_pulse()
		else:
			# Three quick blinks of the trough behind the fill: only the empty
			# part of the bar flares, so the cyan run that carries the remaining
			# shield — and how little is left — stays exactly as readable as it
			# was before the hit. Size and position are untouched, and each blink
			# opens with a tick so the pulse also reads without looking at the bar.
			var progress: float = 1.0 - shield_pulse_timer / SHIELD_PULSE_TIME
			var blink: float = absf(sin(progress * PI * SHIELD_PULSE_BLINKS))
			shield_trough.bg_color = BAR_TROUGH_COLOR.lerp(SHIELD_TROUGH_ALERT, blink)
			var due: int = 1 + int(progress * SHIELD_PULSE_BLINKS)
			while shield_pulse_ticks < due and shield_pulse_ticks < int(SHIELD_PULSE_BLINKS):
				shield_pulse_ticks += 1
				_play_shield_tick()
	_update_cooldowns()


func _update_cooldowns() -> void:
	var citadel := get_tree().get_first_node_in_group("citadel")
	if mode == "citadel" and citadel != null:
		cooldown_band.text = "CORE %d%% · WAVE %d/5 · ENERGY %d · RAIDERS %d" % [
			int(citadel.core_hp), citadel.wave, int(citadel.energy), citadel.raiders.size()]
		objective_label.text = citadel.status_line
	elif mode == "rift":
		var rift := get_tree().get_first_node_in_group("rift")
		if rift != null:
			cooldown_band.text = "DISTANCE %d / %d m · HITS %d/3 · SPEED %d" % [
				int(rift.distance), int(rift.goal), rift.hits, int(rift.speed)]
			objective_label.text = "RIFT RUN — SWIPE / A-D TO SWITCH LANES, JUMP LOW BARRIERS, SLIDE UNDER HIGH ONES"
		else:
			cooldown_band.text = ""
	else:
		var anchor_text := "ANCHORS %d/%d" % [Game.anchors_done, Game.anchors_total]
		cooldown_band.text = anchor_text + "  ·  " + (
			"DMG x%.2f" % Game.weapon_charge if Game.weapon_charge > 1.001 else "NO RUNE BUFF")


func _on_objective(text: String) -> void:
	objective_label.text = text
