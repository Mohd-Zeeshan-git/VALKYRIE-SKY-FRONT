extends Node

## Combat audio. Every sound effect is synthesised into an AudioStreamWAV at
## runtime, so the repository carries no SFX assets. Hero voice lines are
## pre-generated WAVs (see tools/generate_voice.py) played on the Voice bus with
## an on-screen caption.
##
## Buses: Master -> SFX / Voice, each with a persistent linear volume.

signal voice_started(caption: String)

const RATE := 22050
const SFX_BUS := "SFX"
const VOICE_BUS := "Voice"
const MUSIC_BUS := "Music"
const VOICE_DIR := "res://assets/voice/"
## One 9.6 s / 24-beat loop at 150 BPM. Every stem is exactly this long, so
## the layers stay sample-aligned when the loop wraps.
const LOOP_SECONDS := 9.6
const LOOP_BPM := 150.0
const ENGAGE_RADIUS := 24.0
const TIER_FADE_SECONDS := 1.8
## Lines above 0 may preempt a bark that is still inside its cooldown.
const VOICE_PRIORITY_CALLOUT := 2

const VOICE_TEXT: Dictionary = {
	"kaida_switch": "KAIDA ON POINT",
	"kaida_ability": "FROST NOVA",
	"vulcan_switch": "VULCAN — LOCKED AND LOADED",
	"vulcan_ability": "PLASMA WALL UP",
	"nyx_switch": "NYX IN THE SHADOWS",
	"nyx_ability": "BLADE DASH",
	"echo_switch": "ECHO SIGHTED IN",
	"echo_ability": "GRAVITY LANCE",
	"anchor_down": "RIFT ANCHOR DESTROYED",
	"squad_down": "SQUAD DOWN — REDEPLOYING",
	"shield_break": "SHIELDS DOWN",
	"kaida_critical": "KAIDA CRITICAL",
	"vulcan_critical": "VULCAN CRITICAL",
	"nyx_critical": "NYX CRITICAL",
	"echo_critical": "ECHO CRITICAL",
	"vault_open": "RUNE VAULT OPENED",
	"raid_incoming": "PIRATE RAID INBOUND",
	"citadel_held": "CITADEL SECURED",
	"rift_complete": "RIFT RUN COMPLETE",
}

const VOICE_IDS: Array = [
	"kaida_switch", "kaida_ability", "vulcan_switch", "vulcan_ability",
	"nyx_switch", "nyx_ability", "echo_switch", "echo_ability",
	"anchor_down", "squad_down", "shield_break", "kaida_critical", "vulcan_critical",
	"nyx_critical", "echo_critical", "vault_open", "raid_incoming",
	"citadel_held", "rift_complete",
]

var _cache: Dictionary = {}
var _players: Array = []
var _cursor: int = 0
var _voice_player: AudioStreamPlayer
var _voice_cooldown: float = 0.0
var _voice_priority: int = 0
var _voice_guard: float = 0.0

# Music: four stems of a single loop, mixed on a continuous 0..2 level.
# 0 = pads only, 1 = groove joins, 2 = lead and top join. Layers fade in and
# out instead of whole loops crossfading.
var _stem_players: Array = []
var _stem_gains: Array = [1.0, 0.0, 0.0, 0.0]
# Storm ambience rides the Music bus so the mixer slider governs it too.
var _storm_player: AudioStreamPlayer
var _storm_level: float = 0.0
var _storm_target: float = 0.0
# Music ducking: the storm bed holds the score down, thunder adds an impulse.
var _duck: float = 0.0
var _duck_depth: float = 0.0
var _duck_hold: float = 0.0
var _storm_presence: float = 0.0
var _music_ready: bool = false
var _level: float = 0.0
var _target: float = 0.0
var _music_gain: float = 0.0
var _probe_timer: float = 0.0
var _forced_level: float = 0.0
var _music_requests: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_bus(SFX_BUS)
	_ensure_bus(VOICE_BUS)
	_ensure_bus(MUSIC_BUS)
	for i in 7:
		var player := AudioStreamPlayer.new()
		player.bus = SFX_BUS
		add_child(player)
		_players.append(player)
	_voice_player = AudioStreamPlayer.new()
	_voice_player.bus = VOICE_BUS
	add_child(_voice_player)
	apply_saved_volumes()
	# Building four stems is CPU work; defer it so the first frame is not stalled.
	call_deferred("_prepare_music")


func _process(delta: float) -> void:
	if _voice_cooldown > 0.0:
		_voice_cooldown -= delta
	if _voice_guard > 0.0:
		_voice_guard = maxf(0.0, _voice_guard - delta)
		if _voice_guard <= 0.0:
			_voice_priority = 0
	if not _music_ready:
		return
	_music_gain = minf(1.0, _music_gain + delta * 0.45)
	_storm_level = move_toward(_storm_level, _storm_target, delta * 0.8)
	if _storm_player != null:
		_storm_player.volume_db = linear_to_db(maxf(_storm_level * _music_gain * 0.5, 0.0001))
	# Ducking follows storm presence (steady) rather than the crest, so the score
	# sits down for the whole storm; thunder then adds its own impulse on top.
	_storm_presence = move_toward(_storm_presence, 1.0 if _storm_target > 0.05 else 0.0,
			delta * 0.8)
	if _duck_hold > 0.0:
		_duck_hold -= delta
	else:
		_duck_depth = move_toward(_duck_depth, 0.0, delta * 0.9)
	var duck_target: float = clampf(maxf(_storm_presence * 0.32, _duck_depth), 0.0, 1.0)
	# 80 ms attack (95% of the way) so a crack fades the score in, never steps it down.
	if duck_target > _duck:
		_duck = lerpf(_duck, duck_target, 1.0 - exp(-delta / 0.026))
	else:
		_duck = move_toward(_duck, duck_target, delta * 0.9)
	_probe_timer -= delta
	if _probe_timer <= 0.0:
		_probe_timer = 0.4
		_refresh_combat_state()
	_level = move_toward(_level, _target, delta / TIER_FADE_SECONDS)
	_apply_music_mix()


# --- buses / mixer ---------------------------------------------------------

func _ensure_bus(bus_name: String) -> int:
	var index := AudioServer.get_bus_index(bus_name)
	if index != -1:
		return index
	AudioServer.add_bus()
	index = AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_send(index, "Master")
	return index


func apply_saved_volumes() -> void:
	_set_bus_linear(0, Game.audio_master)
	_set_bus_linear(_ensure_bus(SFX_BUS), Game.audio_sfx)
	_set_bus_linear(_ensure_bus(VOICE_BUS), Game.audio_voice)
	_set_bus_linear(_ensure_bus(MUSIC_BUS), Game.audio_music)


func _set_bus_linear(index: int, value: float) -> void:
	var level := clampf(value, 0.0, 1.0)
	AudioServer.set_bus_mute(index, level <= 0.001)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(level, 0.001)))


func set_master(value: float) -> void:
	Game.audio_master = clampf(value, 0.0, 1.0)
	_set_bus_linear(0, Game.audio_master)


func set_sfx(value: float) -> void:
	Game.audio_sfx = clampf(value, 0.0, 1.0)
	_set_bus_linear(_ensure_bus(SFX_BUS), Game.audio_sfx)


func set_voice(value: float) -> void:
	Game.audio_voice = clampf(value, 0.0, 1.0)
	_set_bus_linear(_ensure_bus(VOICE_BUS), Game.audio_voice)


func set_music(value: float) -> void:
	Game.audio_music = clampf(value, 0.0, 1.0)
	_set_bus_linear(_ensure_bus(MUSIC_BUS), Game.audio_music)


func _exit_tree() -> void:
	_stop_all_players()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_stop_all_players()


## Stop and detach every stream so the audio server releases its references
## before the tree is torn down (otherwise playing loops are reported as leaks).
func _stop_all_players() -> void:
	_music_ready = false
	_music_requests.clear()
	_forced_level = 0.0
	for player in _players:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	if _voice_player != null:
		_voice_player.stop()
		_voice_player.stream = null
	for player in _stem_players:
		if is_instance_valid(player):
			(player as AudioStreamPlayer).stop()
			(player as AudioStreamPlayer).stream = null
	_stem_players.clear()
	if _storm_player != null:
		_storm_player.stop()
		_storm_player.stream = null
	_storm_target = 0.0
	_storm_level = 0.0
	_voice_priority = 0
	_voice_guard = 0.0
	_duck = 0.0
	_duck_depth = 0.0
	_duck_hold = 0.0
	_storm_presence = 0.0


# --- playback --------------------------------------------------------------

func play_sfx(id: String, volume_db: float = -6.0, pitch: float = 1.0) -> void:
	var stream: AudioStreamWAV = _sfx_stream(id)
	if stream == null:
		return
	if _players.is_empty():
		return
	var player: AudioStreamPlayer = _players[_cursor % _players.size()]
	_cursor += 1
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = clampf(pitch * randf_range(0.96, 1.04), 0.4, 2.4)
	player.play()


## Returns true when the line actually started; a cooldown, a missing clip or a
## higher-priority line already speaking returns false, so one-shot callouts can
## keep their edge until they are heard. A `priority` above the line now playing
## preempts it and then holds the voice bus for the length of its own clip.
## An urgent combat warning: outranks ordinary barks, holds the voice bus for
## its whole clip, and pulls the score back under it so it is never masked.
func play_priority_callout(id: String) -> bool:
	if not play_voice(id, VOICE_PRIORITY_CALLOUT):
		return false
	duck_music(0.32, 1.4)
	return true


func play_voice(id: String, priority: int = 0) -> bool:
	if not VOICE_TEXT.has(id):
		return false
	var urgent: bool = priority > _voice_priority
	if not urgent and (_voice_cooldown > 0.0 or _voice_guard > 0.0):
		return false
	var path: String = VOICE_DIR + id + ".wav"
	if not ResourceLoader.exists(path):
		return false
	var stream: Resource = load(path)
	if stream == null:
		return false
	_voice_player.stream = stream
	_voice_player.volume_db = 0.0
	_voice_player.play()
	_voice_cooldown = 0.5
	_voice_priority = priority
	# Hold the bus just short of the clip's end so an urgent call is never cut
	# off mid-word, then let ordinary barks back in.
	_voice_guard = maxf(0.0, (stream as AudioStream).get_length() - 0.15) if priority > 0 else 0.0
	voice_started.emit(VOICE_TEXT[id])
	return true


func voice_ids() -> Array:
	return VOICE_IDS.duplicate()


func sfx_ready(id: String) -> bool:
	return _sfx_stream(id) != null


func voice_ready(id: String) -> bool:
	return ResourceLoader.exists(VOICE_DIR + id + ".wav")


# --- music ---------------------------------------------------------------

## Direct override (tests/tools). Activities should use request_music_level so
## that a mode being freed cannot clear a tier another mode has claimed.
func force_music_level(level: float) -> void:
	if level <= 0.0:
		release_music_level("__direct")
	else:
		request_music_level("__direct", level)


## Claim a music tier for an activity: 1 = combat, 2 = surge. The highest
## active claim wins; releasing falls back to the next claim or proximity.
func request_music_level(owner_id: String, level: float) -> void:
	if level <= 0.0:
		release_music_level(owner_id)
		return
	_music_requests[owner_id] = clampf(level, 0.0, 2.0)
	_recompute_music_level()


func release_music_level(owner_id: String) -> void:
	if _music_requests.erase(owner_id):
		_recompute_music_level()


func _recompute_music_level() -> void:
	var highest := 0.0
	for value in _music_requests.values():
		highest = maxf(highest, float(value))
	_forced_level = highest
	if highest > 0.0:
		_target = maxf(_target, highest)
	else:
		_target = 0.0


func music_ready() -> bool:
	return _music_ready


## Storm bed level, 0..1. Generated on first use so clear-weather boot stays cheap.
func set_storm_ambience(level: float) -> void:
	_storm_target = clampf(level, 0.0, 1.0)
	if _storm_target > 0.01:
		_ensure_storm_ambience()


func storm_ambience_level() -> float:
	return _storm_level


## Push the score down for `seconds` at `depth` (0..1). Thunder calls this so a
## crack lands in a gap instead of fighting the music.
func duck_music(depth: float, seconds: float) -> void:
	_duck_depth = maxf(_duck_depth, clampf(depth, 0.0, 1.0))
	_duck_hold = maxf(_duck_hold, seconds)


func music_duck() -> float:
	return _duck


## A wounded hero's heart on the SFX bus. `intensity` (0..1) drives loudness and
## how far the score dips under each thump; the short hold lets the music rise
## back between beats, so the pulse reads as tempo instead of a volume drop.
func play_heartbeat(intensity: float) -> void:
	var level := clampf(intensity, 0.0, 1.0)
	play_sfx("heartbeat", lerpf(-18.0, -11.0, level))
	duck_music(lerpf(0.1, 0.36, level), 0.22)


## Thunder heard from `distance` metres: loud and ducking up close, faint and
## barely touching the score far away, with a little pitch sag over range.
func thunder_gain_db(distance: float) -> float:
	return lerpf(-4.0, -18.0, clampf(distance / 55.0, 0.0, 1.0))


func thunder_duck_depth(distance: float) -> float:
	return lerpf(0.6, 0.12, clampf(distance / 55.0, 0.0, 1.0))


func play_thunder(distance: float) -> void:
	var far: float = clampf(distance / 55.0, 0.0, 1.0)
	duck_music(thunder_duck_depth(distance), lerpf(1.7, 0.9, far))
	play_sfx("thunder", thunder_gain_db(distance),
			lerpf(1.05, 0.85, far) * randf_range(0.96, 1.04))


func _ensure_storm_ambience() -> void:
	if _storm_player != null:
		return
	var buffer := _music_buffer(6.0)
	var filtered := 0.0
	var low := 0.0
	for i in buffer.size():
		filtered = lerpf(filtered, randf_range(-1.0, 1.0), 0.18)
		low = lerpf(low, filtered, 0.02)
		var swell: float = 0.6 + 0.4 * sin(TAU * 2.0 * float(i) / float(buffer.size()))
		buffer[i] = (filtered * 0.45 + low * 2.4) * 0.3 * swell
	_fade_edges(buffer, 0.15)
	_storm_player = AudioStreamPlayer.new()
	_storm_player.bus = MUSIC_BUS
	_storm_player.stream = _to_music_stream(_normalise(buffer, 0.5))
	_storm_player.volume_db = -80.0
	add_child(_storm_player)
	_storm_player.play()


func music_intensity() -> float:
	return _level


func _prepare_music() -> void:
	var started := Time.get_ticks_msec()
	# Build every stem first, then start them in the same frame so their
	# playback positions stay locked together across loops.
	var stems: Array = [_build_pads(), _build_groove(), _build_lead(), _build_top()]
	for i in stems.size():
		var player := AudioStreamPlayer.new()
		player.bus = MUSIC_BUS
		player.stream = _to_music_stream(stems[i])
		player.volume_db = -80.0
		add_child(player)
		_stem_players.append(player)
	for player in _stem_players:
		(player as AudioStreamPlayer).play()
	_music_ready = true
	_apply_music_mix()
	print("[AUDIO] procedural music built in %d ms" % (Time.get_ticks_msec() - started))


func _refresh_combat_state() -> void:
	_target = _forced_level
	if _forced_level >= 2.0:
		return
	if get_tree().paused:
		return
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	for node in get_tree().get_nodes_in_group("enemies"):
		if node is RiftEnemy and is_instance_valid(node):
			if (node as Node3D).global_position.distance_to(player.global_position) < ENGAGE_RADIUS:
				_target = maxf(_target, 1.0)
				return


func _apply_music_mix() -> void:
	if not _music_ready or _stem_players.size() < 4:
		return
	# The stems are additive, so plain smoothstep fades are enough; each layer
	# enters across a 0.5-level window rather than switching bus on/off.
	var pad_gain: float = 0.85
	var groove_gain: float = smoothstep(0.40, 0.95, _level)
	var lead_gain: float = smoothstep(1.05, 1.60, _level)
	var top_gain: float = smoothstep(1.40, 1.95, _level)
	_stem_gains = [pad_gain, groove_gain, lead_gain, top_gain]
	var master: float = _music_gain * 0.55
	var duck_gain: float = 1.0 - _duck * 0.6
	for i in _stem_players.size():
		var gain: float = float(_stem_gains[i]) * master * duck_gain
		(_stem_players[i] as AudioStreamPlayer).volume_db = linear_to_db(maxf(gain, 0.0001))


## Layer gains (pads, groove, lead, top) for tests and metering.
func stem_gains() -> Array:
	return _stem_gains.duplicate()


func _build_pads() -> PackedFloat32Array:
	var buffer := _music_buffer(LOOP_SECONDS)
	var chords: Array = [
		[110.0, 164.81, 261.63, 329.63],
		[87.31, 174.61, 220.0, 261.63],
		[130.81, 196.0, 261.63, 392.0],
		[98.0, 146.83, 246.94, 293.66],
	]
	var slot: float = LOOP_SECONDS / float(chords.size())
	for i in chords.size():
		var chord: Array = chords[i]
		var start: float = float(i) * slot
		for note in chord:
			_music_pad(buffer, start, slot * 0.96, float(note), 0.07, 0.9, 0.9)
		_music_pluck(buffer, start + 0.6, float(chord[2]) * 2.0, 0.05)
		_music_pluck(buffer, start + 1.5, float(chord[1]) * 2.0, 0.04)
	_music_wind(buffer, 0.018)
	# Just enough seam smoothing to hide the noise bed's discontinuity.
	_fade_edges(buffer, 0.02)
	return _normalise(buffer, 0.45)


func _build_groove() -> PackedFloat32Array:
	var buffer := _music_buffer(LOOP_SECONDS)
	var beat: float = 60.0 / LOOP_BPM
	var steps: int = int(round(LOOP_SECONDS / beat))
	var bass_pattern: Array = [55.0, 55.0, 65.41, 82.41, 55.0, 55.0, 73.42, 82.41]
	for step in steps:
		var start: float = float(step) * beat
		_music_kick(buffer, start)
		_music_hat(buffer, start + beat * 0.5)
		_music_bass(buffer, start, beat * 0.42, float(bass_pattern[step % bass_pattern.size()]), 0.16)
	_fade_edges(buffer, 0.02)
	return _normalise(buffer, 0.45)


func _build_lead() -> PackedFloat32Array:
	var buffer := _music_buffer(LOOP_SECONDS)
	var beat: float = 60.0 / LOOP_BPM
	var steps: int = int(round(LOOP_SECONDS / beat))
	var arp_notes: Array = [220.0, 261.63, 329.63, 440.0, 523.25, 440.0, 329.63, 261.63]
	for step in steps:
		var start: float = float(step) * beat
		if step % 4 == 1 or step % 4 == 3:
			_music_snare(buffer, start)
		for sub in 4:
			var note: float = float(arp_notes[(step * 4 + sub) % arp_notes.size()])
			_music_arp(buffer, start + beat * 0.25 * float(sub), note, 0.05)
	_fade_edges(buffer, 0.02)
	return _normalise(buffer, 0.45)


func _build_top() -> PackedFloat32Array:
	var buffer := _music_buffer(LOOP_SECONDS)
	var beat: float = 60.0 / LOOP_BPM
	var steps: int = int(round(LOOP_SECONDS / beat))
	for step in steps:
		if step % 2 == 0:
			_music_arp(buffer, float(step) * beat, 659.25 if step % 4 == 0 else 880.0, 0.04)
	_music_shimmer(buffer, 880.0, 0.008)
	_fade_edges(buffer, 0.02)
	return _normalise(buffer, 0.45)


func _music_buffer(seconds: float) -> PackedFloat32Array:
	var buffer := PackedFloat32Array()
	buffer.resize(maxi(1, int(RATE * seconds)))
	return buffer


func _music_pad(buffer: PackedFloat32Array, start: float, duration: float, frequency: float,
		amplitude: float, attack: float, release: float) -> void:
	var first := int(start * RATE)
	var count := int(duration * RATE)
	var attack_samples := int(attack * RATE)
	var release_samples := int(release * RATE)
	var phase := 0.0
	var detune_phase := 0.0
	for i in count:
		var index := first + i
		if index < 0 or index >= buffer.size():
			continue
		var envelope := 1.0
		if i < attack_samples:
			envelope = float(i) / float(maxi(attack_samples, 1))
		var remaining := count - i
		if remaining < release_samples:
			envelope = minf(envelope, float(remaining) / float(maxi(release_samples, 1)))
		phase += TAU * frequency / RATE
		detune_phase += TAU * (frequency * 1.004) / RATE
		buffer[index] += (sin(phase) * 0.6 + sin(detune_phase) * 0.4) * amplitude * envelope


func _music_pluck(buffer: PackedFloat32Array, start: float, frequency: float, amplitude: float) -> void:
	var first := int(start * RATE)
	var count := int(0.7 * RATE)
	var phase := 0.0
	for i in count:
		var index := first + i
		if index < 0 or index >= buffer.size():
			continue
		var t := float(i) / float(count)
		phase += TAU * frequency / RATE
		buffer[index] += sin(phase) * amplitude * pow(1.0 - t, 3.0)


func _music_wind(buffer: PackedFloat32Array, amplitude: float) -> void:
	var filtered := 0.0
	for i in buffer.size():
		filtered = lerpf(filtered, randf_range(-1.0, 1.0), 0.006)
		var swell := 0.6 + 0.4 * sin(TAU * 2.0 * float(i) / float(buffer.size()))
		buffer[i] += filtered * amplitude * swell


func _music_kick(buffer: PackedFloat32Array, start: float) -> void:
	var first := int(start * RATE)
	var count := int(0.2 * RATE)
	var phase := 0.0
	for i in count:
		var index := first + i
		if index < 0 or index >= buffer.size():
			continue
		var t := float(i) / float(count)
		phase += TAU * lerpf(150.0, 45.0, t) / RATE
		buffer[index] += sin(phase) * 0.55 * pow(1.0 - t, 2.5)


func _music_hat(buffer: PackedFloat32Array, start: float) -> void:
	var first := int(start * RATE)
	var count := int(0.05 * RATE)
	var filtered := 0.0
	for i in count:
		var index := first + i
		if index < 0 or index >= buffer.size():
			continue
		var t := float(i) / float(count)
		filtered = lerpf(filtered, randf_range(-1.0, 1.0), 0.7)
		buffer[index] += filtered * 0.1 * pow(1.0 - t, 3.0)


func _music_bass(buffer: PackedFloat32Array, start: float, duration: float, frequency: float,
		amplitude: float) -> void:
	var first := int(start * RATE)
	var count := int(duration * RATE)
	var phase := 0.0
	for i in count:
		var index := first + i
		if index < 0 or index >= buffer.size():
			continue
		var t := float(i) / float(count)
		phase += TAU * frequency / RATE
		var triangle: float = absf(fmod(phase / TAU, 1.0) * 4.0 - 2.0) - 1.0
		var envelope := minf(t / 0.02, 1.0) * pow(1.0 - t, 1.6)
		buffer[index] += triangle * amplitude * envelope


func _music_stab(buffer: PackedFloat32Array, start: float, amplitude: float) -> void:
	for frequency in [220.0, 261.63, 329.63]:
		var first := int(start * RATE)
		var count := int(0.34 * RATE)
		var phase := 0.0
		for i in count:
			var index := first + i
			if index < 0 or index >= buffer.size():
				continue
			var t := float(i) / float(count)
			phase += TAU * float(frequency) / RATE
			buffer[index] += sin(phase) * amplitude * pow(1.0 - t, 2.2)


func _music_snare(buffer: PackedFloat32Array, start: float) -> void:
	var first := int(start * RATE)
	var count := int(0.14 * RATE)
	var filtered := 0.0
	var phase := 0.0
	for i in count:
		var index := first + i
		if index < 0 or index >= buffer.size():
			continue
		var t := float(i) / float(count)
		filtered = lerpf(filtered, randf_range(-1.0, 1.0), 0.5)
		phase += TAU * lerpf(220.0, 140.0, t) / RATE
		buffer[index] += (filtered * 0.2 + sin(phase) * 0.11) * pow(1.0 - t, 3.0)


func _music_arp(buffer: PackedFloat32Array, start: float, frequency: float, amplitude: float) -> void:
	var first := int(start * RATE)
	var count := int(0.16 * RATE)
	var phase := 0.0
	for i in count:
		var index := first + i
		if index < 0 or index >= buffer.size():
			continue
		var t := float(i) / float(count)
		phase += TAU * frequency / RATE
		var sample: float = sin(phase) * 0.7 + sin(phase * 2.0) * 0.3
		buffer[index] += sample * amplitude * pow(1.0 - t, 4.0)


func _music_shimmer(buffer: PackedFloat32Array, frequency: float, amplitude: float) -> void:
	var count := buffer.size()
	var phase := 0.0
	for i in count:
		var t := float(i) / float(count)
		phase += TAU * frequency / RATE
		var tremolo := 0.55 + 0.45 * sin(TAU * 3.0 * t)
		buffer[i] += sin(phase) * amplitude * tremolo


func _fade_edges(buffer: PackedFloat32Array, seconds: float) -> void:
	var count := int(seconds * RATE)
	for i in count:
		var factor := float(i) / float(maxi(count, 1))
		buffer[i] *= factor
		var index := buffer.size() - 1 - i
		if index >= 0:
			buffer[index] *= factor


func _normalise(buffer: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var highest := 0.0001
	for sample in buffer:
		highest = maxf(highest, absf(sample))
	var gain := peak / highest
	for i in buffer.size():
		buffer[i] = clampf(buffer[i] * gain, -1.0, 1.0)
	return buffer


func _to_music_stream(samples: PackedFloat32Array) -> AudioStreamWAV:
	var stream := _to_stream(samples)
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = samples.size()
	return stream


# --- synthesis -------------------------------------------------------------

func _sfx_stream(id: String) -> AudioStreamWAV:
	if _cache.has(id):
		return _cache[id] as AudioStreamWAV
	var samples := _build(id)
	if samples.is_empty():
		return null
	var stream := _to_stream(samples)
	_cache[id] = stream
	return stream


func _build(id: String) -> PackedFloat32Array:
	match id:
		"shot_ice":
			var ice := _buffer(0.24)
			_add_tone(ice, 0.0, 0.16, 1500.0, 2100.0, "sine", 0.42, 2.4)
			_add_tone(ice, 0.0, 0.1, 2600.0, 3200.0, "sine", 0.22, 3.0)
			_add_noise(ice, 0.0, 0.06, 0.16, 4.0)
			return ice
		"shot_fire":
			var fire := _buffer(0.22)
			_add_noise(fire, 0.0, 0.16, 0.5, 3.4)
			_add_tone(fire, 0.0, 0.18, 320.0, 80.0, "square", 0.4, 2.0)
			return fire
		"shot_lightning":
			var zap := _buffer(0.18)
			_add_tone(zap, 0.0, 0.11, 1100.0, 220.0, "saw", 0.36, 2.2)
			_add_noise(zap, 0.0, 0.09, 0.34, 4.0)
			return zap
		"shot_gravity":
			var lance := _buffer(0.34)
			_add_tone(lance, 0.0, 0.32, 260.0, 70.0, "sine", 0.55, 1.6)
			_add_noise(lance, 0.0, 0.12, 0.18, 3.0)
			return lance
		"chip":
			var chip := _buffer(0.18)
			_add_noise(chip, 0.0, 0.05, 0.5, 5.0)
			_add_tone(chip, 0.0, 0.07, 1600.0, 520.0, "square", 0.2, 3.4)
			_add_tone(chip, 0.02, 0.1, 120.0, 70.0, "sine", 0.22, 3.0)
			return chip
		"crumble":
			var crumble := _buffer(0.8)
			_add_noise(crumble, 0.0, 0.09, 0.6, 4.0)
			_add_tone(crumble, 0.0, 0.12, 1200.0, 320.0, "square", 0.25, 3.0)
			_add_noise(crumble, 0.05, 0.6, 0.34, 1.6)
			_add_tone(crumble, 0.18, 0.22, 140.0, 60.0, "sine", 0.3, 2.2)
			_add_noise(crumble, 0.42, 0.3, 0.22, 2.2)
			return crumble
		"thunder":
			var thunder := _buffer(2.6)
			_add_noise(thunder, 0.0, 2.2, 0.5, 1.6)
			_add_noise(thunder, 0.28, 1.4, 0.28, 2.4)
			_add_tone(thunder, 0.0, 1.8, 68.0, 30.0, "sine", 0.45, 1.2)
			_add_tone(thunder, 0.1, 0.45, 160.0, 55.0, "sine", 0.2, 2.0)
			return thunder
		"hit":
			var hit := _buffer(0.1)
			_add_tone(hit, 0.0, 0.07, 620.0, 280.0, "square", 0.24, 3.0)
			_add_noise(hit, 0.0, 0.05, 0.3, 5.0)
			return hit
		"kill":
			var kill := _buffer(0.4)
			_add_tone(kill, 0.0, 0.34, 190.0, 55.0, "sine", 0.5, 2.0)
			_add_noise(kill, 0.0, 0.2, 0.34, 2.6)
			return kill
		"hurt":
			var hurt := _buffer(0.22)
			_add_tone(hurt, 0.0, 0.16, 300.0, 140.0, "square", 0.3, 2.4)
			_add_noise(hurt, 0.0, 0.12, 0.3, 3.4)
			return hurt
		"heartbeat":
			# One lub-dub: a low body thump, then a softer closing tap.
			var heart := _buffer(0.42)
			_add_tone(heart, 0.0, 0.2, 92.0, 40.0, "sine", 0.7, 2.0)
			_add_noise(heart, 0.0, 0.05, 0.14, 4.0)
			_add_tone(heart, 0.19, 0.17, 80.0, 38.0, "sine", 0.4, 2.2)
			_add_noise(heart, 0.19, 0.04, 0.09, 4.5)
			return heart
		"ability_ice":
			var nova := _buffer(0.7)
			_add_tone(nova, 0.0, 0.62, 2300.0, 720.0, "sine", 0.36, 1.8)
			_add_tone(nova, 0.06, 0.5, 3400.0, 2600.0, "sine", 0.16, 2.0)
			_add_noise(nova, 0.0, 0.3, 0.2, 2.6)
			return nova
		"ability_fire":
			var wall := _buffer(0.65)
			_add_noise(wall, 0.0, 0.58, 0.48, 2.0)
			_add_tone(wall, 0.0, 0.5, 130.0, 55.0, "sine", 0.45, 2.0)
			return wall
		"ability_lightning":
			var dash := _buffer(0.42)
			_add_tone(dash, 0.0, 0.34, 1500.0, 240.0, "saw", 0.32, 1.8)
			_add_noise(dash, 0.0, 0.24, 0.3, 2.8)
			return dash
		"ability_gravity":
			var gravity := _buffer(0.8)
			_add_tone(gravity, 0.0, 0.74, 120.0, 34.0, "sine", 0.6, 1.5)
			_add_noise(gravity, 0.0, 0.4, 0.2, 2.2)
			return gravity
		"reaction":
			var reaction := _buffer(0.6)
			_add_tone(reaction, 0.0, 0.5, 340.0, 48.0, "sine", 0.55, 1.8)
			_add_noise(reaction, 0.0, 0.3, 0.35, 2.4)
			_add_tone(reaction, 0.0, 0.24, 900.0, 500.0, "square", 0.18, 2.6)
			return reaction
		"build":
			var build := _buffer(0.3)
			_add_tone(build, 0.0, 0.1, 200.0, 260.0, "square", 0.26, 2.0)
			_add_tone(build, 0.12, 0.14, 300.0, 420.0, "square", 0.24, 2.0)
			return build
		"grapple":
			var rope := _buffer(0.3)
			_add_tone(rope, 0.0, 0.26, 420.0, 1300.0, "sine", 0.28, 0.8)
			_add_noise(rope, 0.0, 0.1, 0.12, 3.0)
			return rope
		"jump":
			var jump := _buffer(0.16)
			_add_tone(jump, 0.0, 0.12, 480.0, 820.0, "sine", 0.2, 2.4)
			return jump
		"land":
			var land := _buffer(0.16)
			_add_tone(land, 0.0, 0.12, 180.0, 70.0, "sine", 0.3, 2.4)
			return land
		"footstep":
			# Heel plant: a dull body thump under a short scuff of grit.
			var step := _buffer(0.13)
			_add_tone(step, 0.0, 0.1, 165.0, 62.0, "sine", 0.34, 3.2)
			_add_noise(step, 0.0, 0.07, 0.16, 4.5)
			return step
		"footstep_push":
			# Toe-off: drier grit with a small rising tick, quieter than the plant
			# because the push is the release after the step.
			var toe := _buffer(0.15)
			_add_noise(toe, 0.0, 0.11, 0.2, 3.6)
			_add_tone(toe, 0.0, 0.07, 210.0, 340.0, "sine", 0.16, 3.4)
			return toe
		"ui":
			var ui := _buffer(0.08)
			_add_tone(ui, 0.0, 0.06, 900.0, 1150.0, "sine", 0.16, 3.0)
			return ui
		"shield_tick":
			# One crisp blip per blink of the shield-bar pulse.
			var tick := _buffer(0.09)
			_add_tone(tick, 0.0, 0.045, 1850.0, 2350.0, "sine", 0.22, 3.6)
			_add_tone(tick, 0.0, 0.05, 2900.0, 3200.0, "tri", 0.07, 4.0)
			return tick
		"deny":
			var deny := _buffer(0.16)
			_add_tone(deny, 0.0, 0.12, 200.0, 130.0, "square", 0.18, 2.0)
			return deny
		"rune_match":
			var match_sound := _buffer(0.34)
			_add_tone(match_sound, 0.0, 0.3, 1046.0, 1046.0, "sine", 0.22, 2.2)
			_add_tone(match_sound, 0.0, 0.3, 1568.0, 1568.0, "sine", 0.14, 2.2)
			return match_sound
		"rune_deny":
			var rune_deny := _buffer(0.2)
			_add_tone(rune_deny, 0.0, 0.16, 170.0, 120.0, "square", 0.2, 2.2)
			return rune_deny
		"card":
			var card := _buffer(0.32)
			_add_tone(card, 0.0, 0.26, 300.0, 1400.0, "sine", 0.28, 1.2)
			_add_noise(card, 0.0, 0.12, 0.16, 3.0)
			return card
		"raid":
			var raid := _buffer(0.9)
			_add_tone(raid, 0.0, 0.4, 320.0, 560.0, "square", 0.24, 1.4)
			_add_tone(raid, 0.42, 0.42, 320.0, 560.0, "square", 0.24, 1.4)
			return raid
		"core_hit":
			var core_hit := _buffer(0.26)
			_add_tone(core_hit, 0.0, 0.22, 150.0, 60.0, "sine", 0.42, 2.0)
			_add_noise(core_hit, 0.0, 0.1, 0.2, 3.4)
			return core_hit
		"rift_hit":
			var rift_hit := _buffer(0.3)
			_add_noise(rift_hit, 0.0, 0.24, 0.45, 2.4)
			_add_tone(rift_hit, 0.0, 0.2, 260.0, 80.0, "saw", 0.3, 2.0)
			return rift_hit
		"boom":
			var boom := _buffer(0.8)
			_add_tone(boom, 0.0, 0.7, 220.0, 40.0, "sine", 0.62, 1.6)
			_add_noise(boom, 0.0, 0.4, 0.4, 2.0)
			return boom
		_:
			return PackedFloat32Array()


func _buffer(duration: float) -> PackedFloat32Array:
	var buffer := PackedFloat32Array()
	buffer.resize(maxi(1, int(RATE * duration)))
	return buffer


func _add_tone(buffer: PackedFloat32Array, start: float, duration: float, f0: float, f1: float,
		wave: String, amplitude: float, decay: float, noise_mix: float = 0.0) -> void:
	var start_index := int(start * RATE)
	var count := int(duration * RATE)
	var phase := 0.0
	var filtered := 0.0
	for i in count:
		var index := start_index + i
		if index < 0 or index >= buffer.size():
			continue
		var t := float(i) / float(maxi(count, 1))
		var frequency: float = lerpf(f0, f1, t)
		phase += TAU * frequency / RATE
		var sample := 0.0
		match wave:
			"square":
				sample = 1.0 if sin(phase) > 0.0 else -1.0
			"saw":
				sample = fmod(phase / TAU, 1.0) * 2.0 - 1.0
			"tri":
				sample = absf(fmod(phase / TAU, 1.0) * 4.0 - 2.0) - 1.0
			_:
				sample = sin(phase)
		if noise_mix > 0.0:
			filtered = lerpf(filtered, randf_range(-1.0, 1.0), 0.25)
			sample = lerpf(sample, filtered, noise_mix)
		var attack := clampf(t / 0.08, 0.0, 1.0)
		var envelope := attack * pow(maxf(1.0 - t, 0.0), decay)
		buffer[index] += sample * amplitude * envelope


func _add_noise(buffer: PackedFloat32Array, start: float, duration: float, amplitude: float,
		decay: float) -> void:
	var start_index := int(start * RATE)
	var count := int(duration * RATE)
	var filtered := 0.0
	for i in count:
		var index := start_index + i
		if index < 0 or index >= buffer.size():
			continue
		var t := float(i) / float(maxi(count, 1))
		filtered = lerpf(filtered, randf_range(-1.0, 1.0), 0.32)
		var envelope := pow(maxf(1.0 - t, 0.0), decay)
		buffer[index] += filtered * amplitude * envelope


func _to_stream(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		var sample: float = clampf(samples[i], -1.0, 1.0)
		data.encode_s16(i * 2, int(sample * 32000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = data
	return stream
