class_name PokeButton
extends Node3D
## A key pressed by pushing a hand into its front face (local +Z). It sinks under the hand.
## It only reads hand positions. It has no collision, so it can't affect hand movement.
## On desktop, look at it and left click.

signal pressed

const REARM_DISTANCE := 0.035    # how far out a hand must lift before it can press again
const PRESS_DISTANCE := 0.012
const DEPTH_BEHIND := 0.12
const THICKNESS := 0.022
const TRAVEL := 0.014
const REPEAT_GUARD := 0.08       # one key at a time, even when both hands land together

static var _last_press_msec := -1000
static var _meshes: Dictionary = {}      # shared, so the renderer can draw equal keys together
static var _materials: Dictionary = {}

var size := Vector2(0.06, 0.06)
var text := "":
	set(value):
		text = value
		if _label != null:
			_label.text = value
var color := Color(0.6, 0.58, 0.5)
var font_size := 30
var lit := false:                        # shows an active page or an available action
	set(value):
		if lit != value:
			lit = value
			_apply_look()

var _cap: MeshInstance3D
var _label: Label3D
var _armed: Array[bool] = [false, false]
var _rig: PlayerRig

func _ready() -> void:
	add_to_group("poke_buttons")
	if not _meshes.has(size):
		var box := BoxMesh.new()
		box.size = Vector3(size.x, size.y, THICKNESS)
		_meshes[size] = box
	_cap = MeshInstance3D.new()
	_cap.mesh = _meshes[size]
	_cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_cap)
	_label = Label3D.new()
	_label.text = text
	_label.font_size = font_size
	_label.outline_size = 0
	_label.pixel_size = 0.001
	_label.shaded = false
	_label.position.z = THICKNESS * 0.5 + 0.001
	_cap.add_child(_label)
	_apply_look()

func _apply_look() -> void:
	if _cap == null:
		return
	var id := [color, lit]
	if not _materials.has(id):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.8
		if lit:
			m.emission_enabled = true
			m.emission = color
			m.emission_energy_multiplier = 0.9
		_materials[id] = m
	_cap.material_override = _materials[id]
	_label.modulate = Color.WHITE if lit or color.get_luminance() < 0.5 else Color(0.08, 0.08, 0.08)

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		_armed = [false, false]   # must be approached again once it shows
		return
	if _rig == null or not is_instance_valid(_rig):
		_rig = get_tree().get_first_node_in_group("player_rig") as PlayerRig
		if _rig == null:
			return
		_rig.right_hand.button_pressed.connect(_on_right_button)
	var depth := 0.0
	if not _rig.debug_desktop:   # simulated hands hang near the floor, desktop clicks instead
		for i in 2:
			var p := to_local(_rig.get_hand_world_position(i))
			if _is_over(p) and p.z > -DEPTH_BEHIND:
				depth = minf(depth, p.z - PRESS_DISTANCE)
			if _update_hand(i, p):
				_press(i)
	depth = maxf(depth, -TRAVEL)
	# Follows the hand down at once, springs back up over a few frames
	_cap.position.z = depth if depth < _cap.position.z else move_toward(_cap.position.z, depth, delta * 0.15)

func _is_over(p: Vector3) -> bool:
	return absf(p.x) <= size.x * 0.5 and absf(p.y) <= size.y * 0.5

# Returns true when this hand has just pressed the key.
func _update_hand(i: int, p: Vector3) -> bool:
	if p.z > REARM_DISTANCE:
		_armed[i] = true
	elif _armed[i] and p.z <= PRESS_DISTANCE:
		_armed[i] = false   # one press per push, even if the hand slides on to another key
		return _is_over(p) and p.z > -DEPTH_BEHIND
	return false

func _on_right_button(action: String) -> void:
	if action != "trigger_click" or not _rig.debug_desktop or not is_visible_in_tree():
		return
	var from := to_local(_rig.camera.global_position)
	var dir := to_local(_rig.camera.global_position - _rig.camera.global_basis.z) - from
	if from.z <= 0.0 or dir.z >= -0.001:
		return
	if _is_over(from + dir * (-from.z / dir.z)):
		_cap.position.z = -TRAVEL
		_press(1)

func _press(hand: int) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_press_msec < int(REPEAT_GUARD * 1000.0):
		return
	_last_press_msec = now
	if get_viewport().use_xr:
		var c := _rig.left_hand if hand == 0 else _rig.right_hand
		GameSettings.vibrate(c, 0.5, 0.04)
	pressed.emit()
