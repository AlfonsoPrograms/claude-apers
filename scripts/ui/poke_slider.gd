class_name PokeSlider
extends Node3D
## A slider dragged by holding a hand against it and moving sideways. Local +Z faces the player.
## Like PokeButton it only reads hand positions, so it can't affect hand movement.
## On desktop, look at it and hold left click.

signal changed(value: float)
signal released

const TOUCH_DISTANCE := 0.09      # hand center to the track. The hand's own radius stops it at about 0.04
const LET_GO_DISTANCE := 0.12
const DEPTH_BEHIND := 0.1
const STEP := 0.05
const DESKTOP := 2

static var _busy: Array[bool] = [false, false, false]   # a hand holds one slider at a time

var width := 0.24
var row_height := 0.054
var value := 0.0:
	set(v):
		value = v
		_show_value()

var _rig: PlayerRig
var _held_by := -1
var _knob: MeshInstance3D
var _fill: MeshInstance3D
var _knob_mat: StandardMaterial3D

func _ready() -> void:
	_bar(Vector3(width, 0.008, 0.004), Color(0.1, 0.28, 0.14))
	_fill = _bar(Vector3(1.0, 0.01, 0.006), Color(0.35, 1.0, 0.45))
	_knob = _bar(Vector3(0.018, 0.036, 0.014), Color(0.62, 0.95, 0.68))
	_knob_mat = _knob.material_override
	_show_value()
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree():
			_let_go())

func _exit_tree() -> void:
	_let_go()

func _bar(size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

func _show_value() -> void:
	if _knob == null:
		return
	_knob.position.x = (value - 0.5) * width
	_fill.scale.x = maxf(value * width, 0.0001)
	_fill.position.x = (value - 1.0) * width * 0.5

func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	if _rig == null or not is_instance_valid(_rig):
		_rig = get_tree().get_first_node_in_group("player_rig") as PlayerRig
		if _rig == null:
			return
		_rig.right_hand.button_pressed.connect(_on_right_button)
		_rig.right_hand.button_released.connect(_on_right_released)
	if _held_by == DESKTOP:
		_drag_to(_look_point())
		return
	if _rig.debug_desktop:
		return
	if _held_by == -1:
		for i in 2:
			var p := to_local(_rig.get_hand_world_position(i))
			if not _busy[i] and p.z < TOUCH_DISTANCE and p.z > -DEPTH_BEHIND and _is_over(p):
				_grab(i)
				break
	if _held_by != -1:
		var p := to_local(_rig.get_hand_world_position(_held_by))
		if p.z > LET_GO_DISTANCE or absf(p.y) > 0.15 or absf(p.x) > width * 0.5 + 0.12:
			_let_go()
		else:
			_drag_to(p)

func _is_over(p: Vector3) -> bool:
	return absf(p.x) <= width * 0.5 + 0.025 and absf(p.y) <= row_height * 0.5

func _drag_to(p: Vector3) -> void:
	if not p.is_finite():
		return
	var v := snappedf(clampf(p.x / width + 0.5, 0.0, 1.0), STEP)
	if not is_equal_approx(v, value):
		value = v
		if _held_by < 2 and get_viewport().use_xr:
			GameSettings.vibrate(_rig.left_hand if _held_by == 0 else _rig.right_hand, 0.3, 0.02)
		changed.emit(v)

func _grab(who: int) -> void:
	_held_by = who
	_busy[who] = true
	_knob_mat.albedo_color = Color.WHITE

func _let_go() -> void:
	if _held_by == -1:
		return
	_busy[_held_by] = false
	_held_by = -1
	_knob_mat.albedo_color = Color(0.62, 0.95, 0.68)
	released.emit()

# Where the desktop camera is looking on this slider's plane
func _look_point() -> Vector3:
	var from := to_local(_rig.camera.global_position)
	var dir := to_local(_rig.camera.global_position - _rig.camera.global_basis.z) - from
	return from + dir * (-from.z / dir.z) if from.z > 0.0 and dir.z < -0.001 else Vector3.INF

func _on_right_button(action: String) -> void:
	if action == "trigger_click" and _rig.debug_desktop and is_visible_in_tree() and _held_by == -1 and not _busy[DESKTOP]:
		var p := _look_point()
		if p.is_finite() and _is_over(p):
			_grab(DESKTOP)

func _on_right_released(action: String) -> void:
	if action == "trigger_click" and _held_by == DESKTOP:
		_let_go()
