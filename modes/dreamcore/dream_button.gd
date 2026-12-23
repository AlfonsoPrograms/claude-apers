class_name DreamButton
extends Node3D
## One of the five things that don't belong here, with a smile to press and a balloon to find it by.
## Slap the smile with a hand. On desktop, look at it from close by and left click.

signal poked

const PRESS_RADIUS := 0.21
const REARM_RADIUS := 0.32
const CLICK_RANGE := 3.5
const PULSE_HZ := 0.4

var is_pressed := false

@onready var _smile: MeshInstance3D = $Smile
@onready var _balloon: MeshInstance3D = $Balloon
@onready var _string: MeshInstance3D = $String

var _mat: StandardMaterial3D
var _rig: PlayerRig
var _armed: Array[bool] = [false, false]
var _song: AudioStreamPlayer3D
var _time := 0.0
var _rise := 0.0
var _balloon_home := Vector3.ZERO
var _string_home := Vector3.ZERO

func _ready() -> void:
	_mat = StandardMaterial3D.new()
	_mat.albedo_texture = load("res://models/dream/smile.png")
	_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_mat.emission_enabled = true
	_mat.emission_texture = _mat.albedo_texture
	_mat.roughness = 1.0
	_smile.material_override = _mat
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.93, 0.16, 0.2)
	red.roughness = 0.35
	red.emission_enabled = true       # still readable against the sky
	red.emission = Color(0.35, 0.03, 0.05)
	_balloon.material_override = red
	_balloon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var thread := StandardMaterial3D.new()
	thread.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	thread.albedo_color = Color(0.9, 0.9, 0.9)
	_string.material_override = thread
	_balloon_home = _balloon.position
	_string_home = _string.position
	_time = position.x                 # so they don't all sway together

func _exit_tree() -> void:
	if is_instance_valid(_rig) and _rig.right_hand.button_pressed.is_connected(_on_right_button):
		_rig.right_hand.button_pressed.disconnect(_on_right_button)

# A quiet tune that leads you here
func sing(stream: AudioStream) -> void:
	_song = AudioStreamPlayer3D.new()
	_song.stream = stream
	_song.unit_size = 3.0
	_song.max_distance = 48.0
	_song.volume_db = -7.0
	_song.position.y = 1.0
	add_child(_song)
	_song.play(randf() * stream.get_length())

func smile_position() -> Vector3:
	return _smile.global_position

func set_pressed_look() -> void:
	is_pressed = true
	_mat.uv1_offset = Vector3(0.5, 0.0, 0.0)   # the other half of the texture: not smiling any more
	_mat.emission_energy_multiplier = 0.0
	_smile.scale.z = 0.35
	if _song != null:
		_song.stop()

func _process(delta: float) -> void:
	_time += delta
	if is_pressed:
		if _balloon.visible:
			_rise += delta
			var up := Vector3(sin(_rise * 0.4) * _rise * 0.25, _rise * _rise * 0.35 + _rise * 0.5, 0.0)
			_balloon.position = _balloon_home + up
			_string.position = _string_home + up
			if _rise > 18.0:
				_balloon.hide()
				_string.hide()
		return
	_balloon.position = _balloon_home + Vector3(sin(_time * 0.7) * 0.35, sin(_time * 0.5) * 0.12, cos(_time * 0.6) * 0.25)
	_mat.emission_energy_multiplier = 0.45 + 0.25 * sin(_time * TAU * PULSE_HZ)
	if _rig == null or not is_instance_valid(_rig):
		_rig = get_tree().get_first_node_in_group("player_rig") as PlayerRig
		if _rig == null:
			return
		_rig.right_hand.button_pressed.connect(_on_right_button)
	if _rig.debug_desktop:
		return   # simulated hands hang near the floor, desktop clicks instead
	for i in 2:
		var d := _rig.get_hand_world_position(i).distance_to(smile_position())
		if d > REARM_RADIUS:
			_armed[i] = true
		elif d < PRESS_RADIUS and _armed[i]:
			_armed[i] = false
			if get_viewport().use_xr:
				GameSettings.vibrate(_rig.left_hand if i == 0 else _rig.right_hand, 0.9, 0.25)
			poked.emit()

func _on_right_button(action: String) -> void:
	if action != "trigger_click" or not _rig.debug_desktop or is_pressed:
		return
	var to := smile_position() - _rig.camera.global_position
	if to.length() < CLICK_RANGE and to.normalized().dot(-_rig.camera.global_basis.z) > 0.96:
		poked.emit()
