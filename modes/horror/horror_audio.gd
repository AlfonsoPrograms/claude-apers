class_name HorrorAudio
extends Node3D

## Data-driven positional audio router for Chase mode.
## Assign real AudioStream assets to any slot in the Inspector to override
## the procedurally synthesized placeholders automatically.

const SAMPLE_RATE := 22050

@export var tuning: HorrorTuning

@export_group("Ambience & Heartbeat")
@export var ambience_bed: AudioStream
@export var ambience_air: AudioStream
@export var ambience_creak: AudioStream
@export var ambience_metal_groan: AudioStream
@export var ambience_distant_step: AudioStream
@export var heartbeat: AudioStream

@export_group("Monster")
@export var monster_breath: AudioStream
@export var monster_footstep: AudioStream
@export var monster_alert: AudioStream
@export var monster_search_growl: AudioStream
@export var monster_catch: AudioStream

@export_group("Objectives & Player")
@export var fuse_pickup: AudioStream
@export var fuse_insert: AudioStream
@export var generator_start: AudioStream
@export var generator_alarm: AudioStream
@export var exit_open: AudioStream
@export var player_revive_tick: AudioStream
@export var player_revived: AudioStream

@export_group("Blast Doors")
@export var blast_door_close: AudioStream
@export var blast_door_open: AudioStream
@export var blast_door_bang: AudioStream

@export_group("Scares & Stingers")
@export var scare_light_flicker: AudioStream
@export var scare_distant_bang: AudioStream
@export var scare_door_slam: AudioStream
@export var scare_whisper: AudioStream
@export var stinger_tension: AudioStream
@export var round_win: AudioStream
@export var round_lose: AudioStream

var _slots: Dictionary = {}
var _pool: Array[AudioStreamPlayer3D] = []
var _pool_index := 0

var _ambience_player: AudioStreamPlayer3D
var _air_player: AudioStreamPlayer3D
var _heartbeat_player: AudioStreamPlayer3D
var _generator_player: AudioStreamPlayer3D
var _alarm_player: AudioStreamPlayer3D
var _monster_breath_player: AudioStreamPlayer3D

var _duck_timer := 0.0
var _duck_duration := 0.01
var _duck_target_db := -18.0
var _ambience_base_db := -9.5
var _air_base_db := -15.0

func _ready() -> void:
	_build_slot_map()
	_build_pool()
	_build_persistent_players()

func _exit_tree() -> void:
	stop_all_loops()
	for p in _pool:
		if is_instance_valid(p):
			p.stop()
			p.stream = null
	_slots.clear()
	# The heartbeat hangs on the player's camera, which outlives this mode.
	if is_instance_valid(_heartbeat_player) and not is_ancestor_of(_heartbeat_player):
		_heartbeat_player.queue_free()

func _process(delta: float) -> void:
	if _duck_timer > 0.0:
		_duck_timer = maxf(_duck_timer - delta, 0.0)
		var duck_amt := _duck_target_db if _duck_timer > _duck_duration * 0.25 else lerpf(0.0, _duck_target_db, _duck_timer / maxf(_duck_duration * 0.25, 0.01))
		_ambience_player.volume_db = _ambience_base_db + duck_amt
		_air_player.volume_db = _air_base_db + duck_amt
	else:
		_ambience_player.volume_db = move_toward(_ambience_player.volume_db, _ambience_base_db, delta * 14.0)
		_air_player.volume_db = move_toward(_air_player.volume_db, _air_base_db, delta * 14.0)

func start_ambience() -> void:
	_ambience_player.stream = get_stream(&"ambience_bed")
	_ambience_player.volume_db = _ambience_base_db
	_ambience_player.play()
	_air_player.stream = get_stream(&"ambience_air")
	_air_player.volume_db = _air_base_db
	_air_player.play()

func stop_all_loops() -> void:
	for p in [_ambience_player, _air_player, _heartbeat_player, _generator_player, _alarm_player, _monster_breath_player]:
		if p != null and is_instance_valid(p):
			if p.playing:
				p.stop()
			p.stream = null

func attach_monster_breath(monster_node: Node3D) -> void:
	if _monster_breath_player.get_parent() != monster_node:
		if _monster_breath_player.get_parent() != null:
			_monster_breath_player.get_parent().remove_child(_monster_breath_player)
		monster_node.add_child(_monster_breath_player)
		_monster_breath_player.position = Vector3(0.0, 1.15, 0.15)
	_monster_breath_player.stream = get_stream(&"monster_breath")
	_monster_breath_player.max_distance = tuning.monster_breath_max_dist if tuning else 20.0
	_monster_breath_player.volume_db = -6.0
	_monster_breath_player.play()

func attach_heartbeat_to(target: Node3D) -> void:
	if _heartbeat_player.get_parent() != target:
		if _heartbeat_player.get_parent() != null:
			_heartbeat_player.get_parent().remove_child(_heartbeat_player)
		target.add_child(_heartbeat_player)
		_heartbeat_player.position = Vector3(0.0, 0.0, -0.05)
	_heartbeat_player.stream = get_stream(&"heartbeat")
	if not _heartbeat_player.playing:
		_heartbeat_player.volume_db = -40.0
		_heartbeat_player.play()

func update_heartbeat(distance_to_monster: float) -> void:
	var start_d := tuning.heartbeat_start_dist if tuning else 13.0
	var max_d := tuning.heartbeat_max_dist if tuning else 1.8
	var min_db := tuning.heartbeat_min_db if tuning else -28.0
	var max_db := tuning.heartbeat_max_db if tuning else -4.0
	if distance_to_monster >= start_d:
		_heartbeat_player.volume_db = -48.0
		_heartbeat_player.pitch_scale = 0.85
		return
	var t := clampf(inverse_lerp(start_d, max_d, distance_to_monster), 0.0, 1.0)
	_heartbeat_player.volume_db = lerpf(min_db, max_db, t * t)
	_heartbeat_player.pitch_scale = lerpf(0.85, 1.75, t)

func start_generator_audio(world_pos: Vector3) -> void:
	_generator_player.global_position = world_pos
	_generator_player.stream = get_stream(&"generator_start")
	_generator_player.volume_db = -3.0
	_generator_player.play()

	_alarm_player.global_position = world_pos + Vector3(0.0, 1.2, 0.0)
	_alarm_player.stream = get_stream(&"generator_alarm")
	_alarm_player.volume_db = -7.5
	_alarm_player.play()

func duck_ambience(duration: float, amount_db: float) -> void:
	_duck_duration = maxf(duration, 0.05)
	_duck_timer = _duck_duration
	_duck_target_db = amount_db

func play_at(slot: StringName, world_pos: Vector3, volume_db := 0.0, pitch_scale := 1.0, max_distance := 22.0) -> void:
	var stream := get_stream(slot)
	if stream == null or _pool.is_empty():
		return
	var p := _pool[_pool_index]
	_pool_index = (_pool_index + 1) % _pool.size()
	p.stop()
	p.stream = stream
	p.global_position = world_pos
	p.volume_db = volume_db
	p.pitch_scale = pitch_scale
	p.max_distance = max_distance
	p.play()

func get_stream(slot: StringName) -> AudioStream:
	if _slots.has(slot):
		return _slots[slot]
	return null

func _build_slot_map() -> void:
	_slots = {
		&"ambience_bed": ambience_bed if ambience_bed else _synth_bunker_drone(8.0),
		&"ambience_air": ambience_air if ambience_air else _synth_duct_howl(6.0),
		&"ambience_creak": ambience_creak if ambience_creak else _synth_pipe_creak(2.4),
		&"ambience_metal_groan": ambience_metal_groan if ambience_metal_groan else _synth_hull_groan(3.6),
		&"ambience_distant_step": ambience_distant_step if ambience_distant_step else _add_echo(_synth_thud(0.45, 72.0, 30.0, 0.65), 0.34, 0.42),
		&"heartbeat": heartbeat if heartbeat else _synth_heartbeat(1.12),
		&"monster_breath": monster_breath if monster_breath else _synth_breath(2.8),
		&"monster_footstep": monster_footstep if monster_footstep else _add_echo(_synth_thud(0.34, 64.0, 28.0, 0.55), 0.19, 0.25),
		&"monster_alert": monster_alert if monster_alert else _add_echo(_synth_shriek(1.05), 0.24, 0.38),
		&"monster_search_growl": monster_search_growl if monster_search_growl else _add_echo(_synth_growl(1.5), 0.28, 0.3),
		&"monster_catch": monster_catch if monster_catch else _synth_catch_stinger(1.2),
		&"fuse_pickup": fuse_pickup if fuse_pickup else _synth_chime(0.28, 520.0, 780.0),
		&"fuse_insert": fuse_insert if fuse_insert else _add_echo(_synth_breaker_insert(0.7), 0.28, 0.32),
		&"generator_start": generator_start if generator_start else _synth_generator_spinup(3.2),
		&"generator_alarm": generator_alarm if generator_alarm else _synth_alarm(2.2),
		&"exit_open": exit_open if exit_open else _add_echo(_synth_door_slide(1.6, 68.0), 0.32, 0.32),
		&"player_revive_tick": player_revive_tick if player_revive_tick else _synth_chime(0.18, 360.0, 420.0),
		&"player_revived": player_revived if player_revived else _synth_chime(0.55, 392.0, 587.3),
		&"blast_door_close": blast_door_close if blast_door_close else _add_echo(_synth_blast_slam(0.85), 0.26, 0.38),
		&"blast_door_open": blast_door_open if blast_door_open else _add_echo(_synth_door_slide(1.05, 86.0), 0.24, 0.28),
		&"blast_door_bang": blast_door_bang if blast_door_bang else _add_echo(_synth_bang(0.9), 0.27, 0.44),
		&"scare_light_flicker": scare_light_flicker if scare_light_flicker else _synth_buzz(0.38),
		&"scare_distant_bang": scare_distant_bang if scare_distant_bang else _add_echo(_synth_bang(1.2), 0.36, 0.48),
		&"scare_door_slam": scare_door_slam if scare_door_slam else _add_echo(_synth_thud(0.55, 95.0, 26.0, 0.9), 0.31, 0.46),
		&"scare_whisper": scare_whisper if scare_whisper else _add_echo(_synth_whisper(1.35), 0.22, 0.3),
		&"stinger_tension": stinger_tension if stinger_tension else _add_echo(_synth_stinger(1.65), 0.32, 0.35),
		&"round_win": round_win if round_win else _synth_chord(2.2, PackedFloat32Array([261.6, 329.6, 392.0])),
		&"round_lose": round_lose if round_lose else _synth_chord(2.8, PackedFloat32Array([92.5, 98.0, 138.6])),
	}

func _build_pool() -> void:
	var pool_size := tuning.audio_pool_size if tuning else 14
	for i in pool_size:
		var p := AudioStreamPlayer3D.new()
		p.name = "PoolPlayer%d" % i
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.unit_size = 3.2
		p.max_distance = 26.0
		p.panning_strength = 1.0
		add_child(p)
		_pool.append(p)

func _build_persistent_players() -> void:
	_ambience_player = AudioStreamPlayer3D.new()
	_ambience_player.name = "AmbienceBed"
	_ambience_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	add_child(_ambience_player)

	_air_player = AudioStreamPlayer3D.new()
	_air_player.name = "AmbienceAir"
	_air_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	add_child(_air_player)

	_heartbeat_player = AudioStreamPlayer3D.new()
	_heartbeat_player.name = "Heartbeat"
	_heartbeat_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	add_child(_heartbeat_player)

	_generator_player = AudioStreamPlayer3D.new()
	_generator_player.name = "GeneratorStart"
	_generator_player.unit_size = 5.0
	_generator_player.max_distance = 32.0
	add_child(_generator_player)

	_alarm_player = AudioStreamPlayer3D.new()
	_alarm_player.name = "GeneratorAlarm"
	_alarm_player.unit_size = 4.8
	_alarm_player.max_distance = 36.0
	add_child(_alarm_player)

	_monster_breath_player = AudioStreamPlayer3D.new()
	_monster_breath_player.name = "MonsterBreath"
	_monster_breath_player.unit_size = 2.8
	_monster_breath_player.max_distance = 22.0
	add_child(_monster_breath_player)

# --- Procedural 16-bit mono PCM WAV placeholders ---

func _make_wav(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var count := samples.size()
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	for i in count:
		var s := clampf(samples[i], -1.0, 1.0)
		var v := int(roundf(s * 32767.0))
		bytes.encode_s16(i * 2, v)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.stereo = false
	wav.mix_rate = SAMPLE_RATE
	wav.data = bytes
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = count
	return wav

func _add_echo(wav: AudioStreamWAV, delay_sec: float, feedback: float) -> AudioStreamWAV:
	var src := wav.data
	var n := src.size() / 2
	var d := maxi(int(delay_sec * SAMPLE_RATE), 1)
	var tail := mini(d * 2, SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n + tail)
	for i in n:
		out[i] = float(src.decode_s16(i * 2)) / 32767.0
	for i in range(d, n + tail):
		out[i] = clampf(out[i] + out[i - d] * feedback, -1.0, 1.0)
	return _make_wav(out, false)

# Deep beating sub-bass + detuned tritone metallic bunker groan (zero harsh hiss).
func _synth_bunker_drone(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		# Frequencies chosen as exact cycles over 8s so loop seam is seamless.
		var sub := sin(TAU * 32.0 * t) * 0.42 + sin(TAU * 32.5 * t) * 0.36
		var tritone := sin(TAU * 55.0 * t) * 0.22 + sin(TAU * 77.75 * t) * 0.16 + sin(TAU * 110.25 * t) * 0.08
		var drift := 0.58 + 0.42 * sin(TAU * 0.125 * t)
		var pulse := 0.72 + 0.28 * sin(TAU * 0.375 * t)
		var raw := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, raw, 0.018)
		lp2 = lerpf(lp2, lp, 0.06)
		buf[i] = (sub + tritone * drift + lp2 * 0.65) * 0.38 * pulse
	return _make_wav(buf, true)

# Hollow eerie vent howl sweeping slowly through air ducts.
func _synth_duct_howl(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 101
	var lp := 0.0
	var hp := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var cutoff := 0.06 + 0.12 * (0.5 + 0.5 * sin(TAU * (1.0 / duration) * t))
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), cutoff)
		hp = lerpf(hp, lp, 0.022)
		var moan := sin(TAU * (148.0 + 18.0 * sin(TAU * (1.0 / duration) * t)) * t) * 0.07
		var swell := 0.45 + 0.55 * sin(TAU * (1.0 / duration) * t)
		buf[i] = ((lp - hp) * 1.4 + moan) * 0.20 * swell
	return _make_wav(buf, true)

# Slow eerie metallic pipe creak with faint cavernous echo.
func _synth_pipe_creak(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var phase := 0.0
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		var jitter := sin(TAU * 17.0 * t) * 28.0 + sin(TAU * 6.0 * t) * 45.0
		var freq := lerpf(320.0, 165.0, u) + jitter
		phase += TAU * maxf(freq, 40.0) / float(SAMPLE_RATE)
		var env := sin(PI * u) * (0.55 + 0.45 * absf(sin(TAU * 2.4 * t)))
		buf[i] = (sin(phase) * 0.5 + sin(phase * 1.92) * 0.35 + sin(phase * 3.1) * 0.15) * env * 0.35
	return _add_echo(_make_wav(buf, false), 0.31, 0.38)

# Massive distant bending-steel bunker groan.
func _synth_hull_groan(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 202
	var lp := 0.0
	var p1 := 0.0
	var p2 := 0.0
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		var f := lerpf(96.0, 48.0, u) + sin(TAU * 1.8 * t) * 6.0
		p1 += TAU * f / float(SAMPLE_RATE)
		p2 += TAU * (f * 1.414) / float(SAMPLE_RATE) # tritone groan
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.05)
		var env := sin(PI * u) * sin(PI * minf(u * 1.4, 1.0))
		buf[i] = (sin(p1) * 0.55 + sin(p2) * 0.32 + lp * 0.4) * env * 0.52
	return _add_echo(_make_wav(buf, false), 0.42, 0.42)

func _synth_heartbeat(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var val := 0.0
		if t < 0.24:
			var e := sin(PI * (t / 0.24)) * exp(-t * 10.5)
			val += (sin(TAU * 48.0 * t) + sin(TAU * 96.0 * t) * 0.2) * e * 0.95
		var t2 := t - 0.25
		if t2 >= 0.0 and t2 < 0.20:
			var e2 := sin(PI * (t2 / 0.20)) * exp(-t2 * 13.0)
			val += sin(TAU * 43.0 * t2) * e2 * 0.72
		buf[i] = val
	return _make_wav(buf, true)

func _synth_breath(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var lp := 0.0
	var hp := 0.0
	for i in n:
		var t := float(i) / float(SAMPLE_RATE)
		var raw := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, raw, 0.10)
		hp = lerpf(hp, lp, 0.014)
		var rasp := lp - hp
		var phase := fmod(t / duration, 1.0)
		var env := 0.0
		if phase < 0.40:
			env = sin(PI * (phase / 0.40)) * 0.62
		elif phase > 0.48 and phase < 0.95:
			env = sin(PI * ((phase - 0.48) / 0.47)) * 1.0
		var rattle := 0.7 + 0.3 * sin(TAU * 21.0 * t)
		var growl := sin(TAU * (50.0 + 11.0 * sin(TAU * 2.6 * t)) * t) * 0.28
		buf[i] = (rasp * 2.2 * rattle + growl) * env * 0.70
	return _make_wav(buf, true)

func _synth_thud(duration: float, f_start: float, f_end: float, noise_mix: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 19
	var phase := 0.0
	var lp := 0.0
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		var freq := lerpf(f_start, f_end, u)
		phase += TAU * freq / float(SAMPLE_RATE)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.15)
		var env := exp(-u * 6.5) * minf(t * 220.0, 1.0)
		buf[i] = (sin(phase) * (1.0 - noise_mix * 0.4) + lp * noise_mix) * env * 0.92
	return _make_wav(buf, false)

func _synth_blast_slam(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	var lp := 0.0
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.22)
		var slide := sin(TAU * 85.0 * t) * (1.0 - minf(u * 2.2, 1.0)) * 0.45
		var slam_u := maxf(u - 0.34, 0.0)
		var slam := 0.0
		if u >= 0.34:
			slam = (sin(TAU * 58.0 * slam_u) * 0.8 + sin(TAU * 145.0 * slam_u) * 0.45 + lp * 0.9) * exp(-slam_u * 8.5)
		buf[i] = clampf(slide + slam, -1.0, 1.0) * 0.88
	return _make_wav(buf, false)

func _synth_shriek(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 505
	var p1 := 0.0
	var p2 := 0.0
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		var f := lerpf(190.0, 88.0, u) + sin(TAU * 22.0 * t) * 16.0
		p1 += TAU * f / float(SAMPLE_RATE)
		p2 += TAU * (f * 2.41) / float(SAMPLE_RATE)
		var env := minf(u * 14.0, 1.0) * pow(1.0 - u, 1.4)
		var grit := rng.randf_range(-1.0, 1.0) * 0.38
		buf[i] = clampf((sin(p1) * 0.65 + sin(p2) * 0.35 + grit) * 1.45, -1.0, 1.0) * env * 0.78
	return _make_wav(buf, false)

func _synth_growl(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 808
	var lp := 0.0
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.09)
		var mod := 0.6 + 0.4 * sin(TAU * 11.0 * t)
		var env := sin(PI * u)
		buf[i] = (sin(TAU * 56.0 * t) * 0.58 + sin(TAU * 84.0 * t) * 0.25 + lp * 0.62) * mod * env * 0.78
	return _make_wav(buf, false)

func _synth_catch_stinger(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 666
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		var sub := sin(TAU * lerpf(85.0, 28.0, u) * t) * exp(-u * 3.2)
		var screech := (sin(TAU * 311.0 * t) + sin(TAU * 329.0 * t) + sin(TAU * 466.0 * t)) * 0.28 * exp(-u * 2.2)
		var crash := rng.randf_range(-1.0, 1.0) * exp(-u * 8.5) * 0.55
		buf[i] = clampf((sub * 0.72 + screech + crash), -1.0, 1.0) * 0.88
	return _make_wav(buf, false)

func _synth_chime(duration: float, f1: float, f2: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		var freq := f1 if u < 0.4 else f2
		var env := exp(-u * 4.5) * minf(t * 180.0, 1.0)
		buf[i] = (sin(TAU * freq * t) * 0.7 + sin(TAU * freq * 2.0 * t) * 0.2) * env * 0.55
	return _make_wav(buf, false)

func _synth_breaker_insert(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		var clunk := sin(TAU * lerpf(160.0, 50.0, minf(u * 4.0, 1.0)) * t) * exp(-u * 10.0)
		var hum := sin(TAU * lerpf(90.0, 180.0, u) * t) * minf(u * 4.0, 1.0) * (1.0 - u) * 0.45
		var spark := rng.randf_range(-1.0, 1.0) * exp(-u * 16.0) * 0.4
		buf[i] = (clunk * 0.75 + hum + spark) * 0.8
	return _make_wav(buf, false)

func _synth_generator_spinup(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var phase := 0.0
	for i in n:
		var u := float(i) / float(n)
		var freq := lerpf(36.0, 118.0, u * u)
		phase += TAU * freq / float(SAMPLE_RATE)
		var env := minf(u * 6.0, 1.0) * (0.7 + 0.3 * u)
		buf[i] = (sin(phase) * 0.65 + sin(phase * 2.0) * 0.25 + sin(phase * 0.5) * 0.25) * env * 0.55
	return _make_wav(buf, false)

func _synth_alarm(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		var pulse := 0.0
		if u < 0.58:
			pulse = sin(PI * (u / 0.58))
		var freq := lerpf(195.0, 155.0, u)
		var sig := sin(TAU * freq * t) * 0.55 + sin(TAU * freq * 1.5 * t) * 0.25
		buf[i] = sig * pulse * 0.42
	return _make_wav(buf, true)

func _synth_door_slide(duration: float, base_freq: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 314
	var lp := 0.0
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.14)
		var env := sin(PI * u)
		var scrape := sin(TAU * base_freq * t) * 0.42 + lp * 0.72
		buf[i] = scrape * env * 0.66
	return _make_wav(buf, false)

func _synth_buzz(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		var stutter := 1.0 if sin(TAU * 22.0 * t) > -0.2 else 0.1
		var buzz := sin(TAU * 120.0 * t) * 0.5 + sin(TAU * 240.0 * t) * 0.35 + sin(TAU * 360.0 * t) * 0.2
		buf[i] = buzz * stutter * (1.0 - u) * 0.48
	return _make_wav(buf, false)

func _synth_bang(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 999
	var lp := 0.0
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.2)
		var ring := (sin(TAU * 112.0 * t) + sin(TAU * 168.5 * t) * 0.6) * exp(-u * 3.8)
		var hit := lp * exp(-u * 11.0) * 1.15
		buf[i] = clampf((ring * 0.5 + hit), -1.0, 1.0) * 0.85
	return _make_wav(buf, false)

func _synth_whisper(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var lp := 0.0
	var hp := 0.0
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		var raw := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, raw, 0.26)
		hp = lerpf(hp, lp, 0.095)
		var syll := 0.3 + 0.7 * absf(sin(TAU * 2.9 * t))
		var env := sin(PI * u) * syll
		buf[i] = (lp - hp) * 2.35 * env * 0.65
	return _make_wav(buf, false)

func _synth_stinger(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		var env := minf(u * 3.0, 1.0) * pow(1.0 - u, 1.25)
		var sig := sin(TAU * 69.3 * t) * 0.45 + sin(TAU * 73.4 * t) * 0.45 + sin(TAU * 146.8 * t) * 0.22
		buf[i] = sig * env * 0.68
	return _make_wav(buf, false)

func _synth_chord(duration: float, freqs: PackedFloat32Array) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var inv := 1.0 / maxf(float(freqs.size()), 1.0)
	for i in n:
		var u := float(i) / float(n)
		var t := float(i) / float(SAMPLE_RATE)
		var s := 0.0
		for f in freqs:
			s += sin(TAU * f * t)
		var env := minf(u * 8.0, 1.0) * pow(1.0 - u, 1.2)
		buf[i] = s * inv * env * 0.45
	return _make_wav(buf, false)
