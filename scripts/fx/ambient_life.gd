class_name AmbientLife
extends Node
## Random creaks, groans and distant steps around the local player.
## Stays silent when tension is high so the director's scares land.

const SLOTS := [&"ambience_creak", &"ambience_metal_groan", &"ambience_distant_step"]
const WEIGHTS := [0.5, 0.2, 0.3]

@export var min_interval := 6.0
@export var max_interval := 15.0
@export var min_dist := 6.0
@export var max_dist := 16.0
@export var quiet_tension := 0.8

var _audio: HorrorAudio
var _director: HorrorDirector
var _timer := 4.0
var _last := -1
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	var chase := get_parent()
	_audio = chase.get_node_or_null("HorrorAudio") as HorrorAudio
	_director = chase.get_node_or_null("HorrorDirector") as HorrorDirector

func _process(delta: float) -> void:
	if _audio == null:
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = _rng.randf_range(min_interval, max_interval)
	if _director != null and _director.tension > quiet_tension:
		_timer = 2.0
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var i := _pick()
	_last = i
	var ang := _rng.randf_range(0.0, TAU)
	var dist := _rng.randf_range(min_dist, max_dist)
	var pos := cam.global_position + Vector3(cos(ang) * dist, 0.0, sin(ang) * dist)
	_audio.play_at(StringName(SLOTS[i]), pos, _rng.randf_range(-14.0, -8.0), _rng.randf_range(0.85, 1.15), 28.0)

func _pick() -> int:
	var r := _rng.randf()
	var acc := 0.0
	var pick := SLOTS.size() - 1
	for i in SLOTS.size():
		acc += float(WEIGHTS[i])
		if r <= acc:
			pick = i
			break
	if pick == _last:
		pick = (pick + 1) % SLOTS.size()
	return pick
