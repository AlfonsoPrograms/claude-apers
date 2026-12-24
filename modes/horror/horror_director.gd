class_name HorrorDirector
extends Node

## Server-side pacing director for Chase mode.
## Runs tension waves (Calm -> Buildup -> Peak -> Relief), schedules directional fake-outs,
## enforces minimum gaps between major scares, and prevents dead moments.

enum WavePhase { CALM, BUILDUP, PEAK, RELIEF }

signal fakeout_requested(kind: StringName, world_pos: Vector3, target_peer_id: int, duck_before: bool)
signal escalation_pulse(level: int)
signal monster_nudge_requested(world_pos: Vector3, radius: float, priority: int)

@export var tuning: HorrorTuning

var phase: WavePhase = WavePhase.CALM
var tension := 0.0
var escalation := 0

var _phase_timer := 0.0
var _check_timer := 0.0
var _major_scare_cooldown := 0.0
var _time_since_last_cue := 0.0
var _target_provider: Callable
var _active := true
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	reset()

func configure(target_provider: Callable) -> void:
	_target_provider = target_provider

func set_active(is_active: bool) -> void:
	_active = is_active

func reset() -> void:
	phase = WavePhase.CALM
	tension = 0.0
	escalation = 0
	_phase_timer = tuning.monster_calm_duration if tuning else 20.0
	_check_timer = 1.5
	_major_scare_cooldown = _phase_timer
	_time_since_last_cue = 0.0
	_active = true

func notify_fuse_inserted(new_escalation: int, generator_pos: Vector3) -> void:
	if not multiplayer.is_server():
		return
	escalation = new_escalation
	var t := tuning
	tension = clampf(tension + (t.director_tension_per_fuse if t else 0.22), 0.0, 1.0)
	_time_since_last_cue = 0.0
	escalation_pulse.emit(escalation)
	monster_nudge_requested.emit(generator_pos, t.noise_fuse_insert_radius if t else 32.0, 3)
	if phase == WavePhase.CALM:
		phase = WavePhase.BUILDUP
		_phase_timer = (t.director_buildup_duration if t else 26.0) * 0.5
		_major_scare_cooldown = 4.0

func notify_monster_event() -> void:
	_time_since_last_cue = 0.0

func _process(delta: float) -> void:
	if not _active or not multiplayer.is_server():
		return

	var t := tuning
	_phase_timer -= delta
	_check_timer -= delta
	_major_scare_cooldown = maxf(_major_scare_cooldown - delta, 0.0)
	_time_since_last_cue += delta

	_advance_wave(delta, t)

	if _check_timer <= 0.0:
		_check_timer = t.director_check_interval if t else 2.5
		_evaluate_cues(t)

func _advance_wave(delta: float, t: HorrorTuning) -> void:
	var floor_t := clampf(float(escalation) * (t.director_tension_per_fuse if t else 0.22), 0.0, 0.72)
	match phase:
		WavePhase.CALM:
			tension = move_toward(tension, floor_t, delta * 0.05)
			if _phase_timer <= 0.0:
				phase = WavePhase.BUILDUP
				_phase_timer = t.director_buildup_duration if t else 26.0
				_major_scare_cooldown = 2.0
		WavePhase.BUILDUP:
			tension = move_toward(tension, minf(floor_t + 0.55, 0.92), delta * 0.04)
			if _phase_timer <= 0.0:
				phase = WavePhase.PEAK
				_phase_timer = t.director_peak_duration if t else 10.0
		WavePhase.PEAK:
			tension = move_toward(tension, 1.0, delta * 0.12)
			if _phase_timer <= 0.0:
				phase = WavePhase.RELIEF
				_phase_timer = t.director_relief_duration if t else 16.0
		WavePhase.RELIEF:
			tension = move_toward(tension, floor_t, delta * 0.07)
			if _phase_timer <= 0.0:
				phase = WavePhase.BUILDUP
				_phase_timer = t.director_buildup_duration if t else 26.0

func _evaluate_cues(t: HorrorTuning) -> void:
	var targets := _gather_active_targets()
	if targets.is_empty():
		return
	var target: Dictionary = targets[_rng.randi_range(0, targets.size() - 1)]
	var peer_id := int(target["peer_id"])
	var p_pos: Vector3 = target["pos"]

	# Keep the calm opening quiet except for subtle ambient light flicker cues.
	if phase == WavePhase.CALM:
		if _time_since_last_cue >= (t.director_no_dead_moment_timeout if t else 11.0):
			_emit_fakeout(&"light_flicker", p_pos, peer_id, false, t)
		return

	var no_dead_timeout := t.director_no_dead_moment_timeout if t else 11.0
	var min_gap := t.director_min_major_scare_gap if t else 14.0

	if phase == WavePhase.PEAK and _major_scare_cooldown <= 0.0:
		var roll := _rng.randf()
		var kind := &"door_slam" if roll < 0.45 else (&"distant_bang" if roll < 0.85 else &"light_flicker")
		_emit_fakeout(kind, p_pos, peer_id, true, t)
		_major_scare_cooldown = min_gap
		# Softly nudge monster toward general area (far enough to stay fair).
		var nudge_pos := _random_offset_pos(p_pos, 9.0, 14.0)
		monster_nudge_requested.emit(nudge_pos, 26.0, 1)
		return

	if _time_since_last_cue >= no_dead_timeout:
		var subtle_roll := _rng.randf()
		if subtle_roll < 0.42:
			_emit_fakeout(&"whisper", p_pos, peer_id, false, t)
		elif subtle_roll < 0.78:
			_emit_fakeout(&"light_flicker", p_pos, peer_id, false, t)
		elif _major_scare_cooldown <= 0.0:
			_emit_fakeout(&"distant_bang", p_pos, peer_id, true, t)
			_major_scare_cooldown = min_gap
		else:
			_emit_fakeout(&"whisper", p_pos, peer_id, false, t)

func _emit_fakeout(kind: StringName, player_pos: Vector3, peer_id: int, duck_before: bool, t: HorrorTuning) -> void:
	var min_d := t.director_fakeout_min_dist if t else 5.0
	var max_d := t.director_fakeout_max_dist if t else 11.5
	var pos := player_pos
	if kind == &"whisper":
		pos = _random_offset_pos(player_pos, 2.2, 4.0)
	elif kind != &"light_flicker":
		pos = _random_offset_pos(player_pos, min_d, max_d)
	_time_since_last_cue = 0.0
	fakeout_requested.emit(kind, pos, peer_id, duck_before)

func _random_offset_pos(origin: Vector3, min_d: float, max_d: float) -> Vector3:
	var angle := _rng.randf_range(0.0, TAU)
	var dist := _rng.randf_range(min_d, max_d)
	return Vector3(origin.x + cos(angle) * dist, origin.y + 0.5, origin.z + sin(angle) * dist)

func _gather_active_targets() -> Array:
	if not _target_provider.is_valid():
		return []
	var res: Variant = _target_provider.call()
	if not (res is Array):
		return []
	var out: Array = []
	for item in res:
		if not bool(item.get("downed", false)):
			out.append(item)
	return out
