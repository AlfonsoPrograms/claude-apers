class_name GorillaModel
extends Node3D
## Low-poly gorilla with a pixel texture, modelled in Blender (art/blender/build_gorilla.py).
## 11 draw calls: head, jaw, eyes, torso, butt, and per arm: upper arm, forearm, hand.
## PlayerAvatar calls update_pose() every frame with the replicated head and hand transforms.

signal chest_beat(hand: int)

const MODEL_PATH := "res://models/gorilla/gorilla.glb"
const ATLAS_PATH := "res://models/gorilla/gorilla.png"

const SHADER_CODE := """
shader_type spatial;
uniform sampler2D atlas : source_color, filter_nearest_mipmap, repeat_disable;
uniform vec3 fur_color : source_color = vec3(0.16, 0.17, 0.2);
uniform float glow : hint_range(0.0, 0.5) = 0.06;
void fragment() {
	// atlas alpha: 1 = tinted fur zone, 0 = fixed color zone (face, eyes, palms)
	vec4 t = texture(atlas, UV);
	vec3 base = mix(t.rgb, fur_color * t.rgb, step(0.5, t.a));
	ALBEDO = base;
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
	EMISSION = base * glow;
}
"""

# Proportions in meters (gorilla scale). Tweak these first if it looks off.
const NECK_DROP := 0.115
const SHOULDER_SIDE := 0.19
const SHOULDER_Y := -0.03
const SEG := 0.38            # rest length of each arm segment
const HAND_TILT := -0.45     # rotates hands about their X axis to match the controller grip pose
const FINGER_SPEED := 22.0   # how quickly fingers follow the buttons
const HOLD_CURL := 0.62         # how far fingers close around a carried item
const EYES_BASE := Vector3(0.0, 0.03, -0.125)
const JAW_PIVOT := Vector3(0.0, -0.045, -0.035)
const BUTT_BASE := Vector3(0.0, -0.31, 0.085)

@export var fur_color := Color(0.16, 0.17, 0.2): set = set_fur_color
@export var is_local := false: set = set_is_local
@export_range(0.0, 2.0) var jiggle := 1.0

var voice_level := 0.0   # 0..1, set by PlayerAvatar
var fingers := Vector4.ZERO   # how far closed, 0..1: left trigger, left grip, right trigger, right grip
var holding: Array[bool] = [false, false]   # keeps a hand closed around a carried item, even with the grip released
var fear := 0.0          # 0..1, optional extra panic (set from game code)

static var _shader: Shader
static var _meshes: Dictionary = {}   # part name -> Mesh, shared by every gorilla

var _mat: ShaderMaterial

var _head: Node3D
var _jaw: Node3D
var _eyes: MeshInstance3D
var _body: Node3D
var _torso: MeshInstance3D
var _butt_pivot: Node3D
var _upper: Array[MeshInstance3D] = []
var _fore: Array[MeshInstance3D] = []
var _hand: Array[Node3D] = []
var _hand_skel: Array[Skeleton3D] = []
var _curl := Vector4.ZERO
var _curl_shown := Vector4(-1.0, -1.0, -1.0, -1.0)
var _sfx: AudioStreamPlayer3D

var _t := 0.0
var _body_yaw := 0.0
var _body_basis := Basis.IDENTITY
var _prev_hp := Vector3.ZERO
var _prev_vel := Vector3.ZERO
var _vel := Vector3.ZERO
var _have_prev := false
var _butt_off := Vector3.ZERO
var _butt_vel := Vector3.ZERO
var _open := 0.0
var _pop := 0.0
var _blink_timer := 2.0
var _blink_phase := 0.0
var _beat := 0.0
var _beat_cd := 0.0
var _hand_init := false
var _prev_hand: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]

func _ready() -> void:
	_build()
	set_fur_color(fur_color)
	set_is_local(is_local)
	_blink_timer = randf_range(1.0, 4.0)

func set_fur_color(c: Color) -> void:
	fur_color = c
	if _mat != null:
		_mat.set_shader_parameter("fur_color", c)

func set_is_local(v: bool) -> void:
	is_local = v
	if _head != null:
		# your own head and torso would sit inside the camera; arms and hands stay visible
		_head.visible = not v
		_torso.visible = not v
		_butt_pivot.visible = not v

# ------------------------------------------------------------------ building

static func _load_meshes() -> void:
	var root := (load(MODEL_PATH) as PackedScene).instantiate()
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		_meshes[String(mi.name)] = mi.mesh
	root.free()

func _mesh_node(part: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes[part]
	return _set_up(mi)

func _set_up(mi: MeshInstance3D) -> MeshInstance3D:
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 45.0
	return mi

func _build() -> void:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER_CODE
	_mat = ShaderMaterial.new()
	_mat.shader = _shader
	_mat.set_shader_parameter("atlas", load(ATLAS_PATH))
	if _meshes.is_empty():
		_load_meshes()

	_head = Node3D.new()
	_head.name = "Head"
	add_child(_head)
	_head.add_child(_mesh_node("Head"))
	_jaw = Node3D.new()
	_jaw.position = JAW_PIVOT
	_head.add_child(_jaw)
	_jaw.add_child(_mesh_node("Jaw"))
	_eyes = _mesh_node("Eyes")
	_eyes.position = EYES_BASE
	_head.add_child(_eyes)

	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	_torso = _mesh_node("Torso")
	_body.add_child(_torso)
	_butt_pivot = Node3D.new()
	_butt_pivot.position = BUTT_BASE
	_body.add_child(_butt_pivot)
	_butt_pivot.add_child(_mesh_node("Butt"))

	var source := (load(MODEL_PATH) as PackedScene).instantiate()   # the hands have bones, so each gorilla gets its own
	for i in 2:
		var u := _mesh_node("UpperArm")
		var f := _mesh_node("Forearm")
		var skin := source.find_child("HandL" if i == 0 else "HandR", true, false) as MeshInstance3D
		var skel := skin.get_parent() as Skeleton3D
		_set_up(skin)
		skin.custom_aabb = AABB(Vector3(-0.17, -0.17, -0.2), Vector3(0.34, 0.34, 0.36))
		skel.get_parent().remove_child(skel)
		skel.owner = null
		skel.transform = Transform3D.IDENTITY
		var h := Node3D.new()
		h.add_child(skel)
		_hand_skel.append(skel)
		for n in [u, f, h]:
			add_child(n)
		_upper.append(u)
		_fore.append(f)
		_hand.append(h)
	source.free()

	_sfx = AudioStreamPlayer3D.new()
	_sfx.unit_size = 2.5
	_sfx.max_distance = 16.0
	add_child(_sfx)

# ------------------------------------------------------------------ per frame

func update_pose(head_xf: Transform3D, left_xf: Transform3D, right_xf: Transform3D, delta: float) -> void:
	if _head == null:
		return
	delta = maxf(delta, 0.0001)
	_t += delta
	_head.transform = head_xf
	_update_body(head_xf, delta)
	_update_face(delta)
	_update_arms(left_xf, right_xf, delta)
	_update_fingers(delta)

func _update_body(head_xf: Transform3D, delta: float) -> void:
	# Body yaw trails the head a little
	var fwd := -head_xf.basis.z
	fwd.y = 0.0
	if fwd.length() > 0.2:
		_body_yaw = lerp_angle(_body_yaw, atan2(-fwd.x, -fwd.z), 1.0 - exp(-7.0 * delta))
	var yaw_basis := Basis(Vector3.UP, _body_yaw)

	# Head velocity in world space drives lean, panting and the butt spring
	var hp := global_transform * head_xf.origin
	var raw := Vector3.ZERO
	var acc := Vector3.ZERO
	if _have_prev:
		raw = (hp - _prev_hp) / delta
	_vel = _vel.lerp(raw, 1.0 - exp(-10.0 * delta))
	if _have_prev:
		acc = ((_vel - _prev_vel) / delta).limit_length(25.0)
	_prev_hp = hp
	_prev_vel = _vel
	_have_prev = true

	var vel_local := global_transform.basis.inverse() * _vel
	var lean := clampf(vel_local.dot(-yaw_basis.z) * 0.07, -0.25, 0.5)
	var roll := clampf(vel_local.dot(yaw_basis.x) * 0.05, -0.25, 0.25)
	_body_basis = yaw_basis * Basis(Vector3.RIGHT, -lean) * Basis(Vector3.BACK, -roll)
	var neck := head_xf.origin + Vector3(0.0, -NECK_DROP, 0.0) + yaw_basis * Vector3(0.0, 0.0, 0.035)
	_body.transform = Transform3D(_body_basis, neck)

	_beat = maxf(_beat - delta * 4.0, 0.0)
	_torso.scale = Vector3.ONE * (1.0 + 0.012 * sin(_t * 1.9) + 0.07 * _beat)

	# Butt jiggle: damped spring pushed by body acceleration
	var acc_local := _body_basis.inverse() * (global_transform.basis.inverse() * acc)
	var force := -90.0 * _butt_off - 9.0 * _butt_vel - acc_local * 0.25
	_butt_vel += force * delta
	_butt_off += _butt_vel * delta
	_butt_off = _butt_off.limit_length(0.05)
	var amt := _butt_off.length() * jiggle
	_butt_pivot.position = BUTT_BASE + _butt_off * jiggle
	var sq := 1.0 + amt * 2.5
	_butt_pivot.scale = Vector3(1.0 / sqrt(sq), sq, 1.0 / sqrt(sq))

func _update_face(delta: float) -> void:
	var talk := clampf(voice_level * 1.6, 0.0, 1.0)
	var target := maxf(talk, fear * 0.8)
	var rate := 18.0 if target > _open else 7.0
	_open = lerpf(_open, target, 1.0 - exp(-rate * delta))
	var pant := clampf((_vel.length() - 2.5) * 0.08, 0.0, 0.12)
	_jaw.rotation.x = -(_open * 0.6 + pant * (0.5 + 0.5 * sin(_t * 13.0)))

	# Eyes pop when someone screams, blink otherwise
	var scare := maxf(smoothstep(0.55, 0.95, voice_level), fear)
	_pop = lerpf(_pop, scare, 1.0 - exp(-20.0 * delta))
	var blink := 1.0
	_blink_timer -= delta
	if _blink_timer <= 0.0:
		_blink_phase += delta / 0.14
		blink = 1.0 - sin(clampf(_blink_phase, 0.0, 1.0) * PI) * 0.92
		if _blink_phase >= 1.0:
			_blink_phase = 0.0
			_blink_timer = randf_range(1.8, 5.5)
	blink = lerpf(blink, 1.0, _pop)
	var s := 1.0 + 0.32 * _pop
	var shake := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), 0.0) * 0.004 * _pop
	_eyes.position = EYES_BASE + Vector3(0.0, 0.0, -0.014 * _pop) + shake
	_eyes.scale = Vector3(s, s * blink, s)

func _update_arms(left_xf: Transform3D, right_xf: Transform3D, delta: float) -> void:
	for i in 2:
		var hx := left_xf if i == 0 else right_xf
		var side := -1.0 if i == 0 else 1.0
		var shoulder := _body.transform * Vector3(side * SHOULDER_SIDE, SHOULDER_Y, 0.0)
		var hand_pos := hx.origin
		var to_hand := hand_pos - shoulder
		var d := maxf(to_hand.length(), 0.001)
		var dir := to_hand / d
		var half := d * 0.5
		var h := 0.0
		if half < SEG:
			h = sqrt(SEG * SEG - half * half)
		# Elbow bends outward, back and down; beyond full reach the arm just stretches
		var pole := _body_basis * Vector3(side * 0.9, -0.45, 0.55)
		pole -= dir * pole.dot(dir)
		if pole.length() < 0.01:
			pole = _body_basis * Vector3(side, 0.0, 0.0)
		pole = pole.normalized()
		var elbow := shoulder + to_hand * 0.5 + pole * h
		_place_segment(_upper[i], shoulder, elbow, pole)
		_place_segment(_fore[i], elbow, hand_pos, pole)
		_hand[i].transform = Transform3D(hx.basis.orthonormalized() * Basis(Vector3.RIGHT, HAND_TILT), hand_pos)

	# Chest beat: a fast hand near the chest, moving toward it
	var chest := _body.transform * Vector3(0.0, -0.14, -0.09)
	_beat_cd = maxf(_beat_cd - delta, 0.0)
	for i in 2:
		var p := (left_xf if i == 0 else right_xf).origin
		var v := Vector3.ZERO
		if _hand_init:
			v = (p - _prev_hand[i]) / delta
		_prev_hand[i] = p
		if _beat_cd <= 0.0 and p.distance_to(chest) < 0.2 and v.length() > 1.8 and v.dot(chest - p) > 0.0:
			_beat_cd = 0.3
			_beat = 1.0
			_sfx.stream = SfxLib.get_sound(&"chest_beat")
			_sfx.pitch_scale = randf_range(0.9, 1.0)
			_sfx.volume_db = -1.0
			_sfx.global_position = global_transform * chest
			_sfx.play()
			chest_beat.emit(i)
	_hand_init = true

## Carried items go under this node. The palm faces -Y, the fingers point to -Z.
func get_hand(i: int) -> Node3D:
	return _hand[i]

func _update_fingers(delta: float) -> void:
	var target := fingers
	for i in 2:
		if holding[i]:
			target[i * 2] = HOLD_CURL
			target[i * 2 + 1] = HOLD_CURL
	_curl = _curl.lerp(target, 1.0 - exp(-FINGER_SPEED * delta))
	if _curl.distance_to(_curl_shown) < 0.002:
		return
	_curl_shown = _curl
	for i in 2:
		var trigger := _curl[i * 2]
		var grip := _curl[i * 2 + 1]
		var thumb := maxf(grip, trigger * 0.45)   # trigger alone brings the thumb in for a pinch
		var inward := 1.0 if i == 0 else -1.0
		_bend(i, "index1", Vector3.RIGHT, -1.25 * trigger)
		_bend(i, "index2", Vector3.RIGHT, -1.45 * trigger)
		_bend(i, "outer1", Vector3.RIGHT, -1.25 * grip)
		_bend(i, "outer2", Vector3.RIGHT, -1.45 * grip)
		_bend(i, "thumb1", Vector3(-0.75, inward, 0.0).normalized(), 0.75 * thumb)
		_bend(i, "thumb2", Vector3(-0.35, inward, 0.0).normalized(), 0.95 * thumb)

# Turns a finger bone around an axis given in the hand's own space (x across, y up, z toward the wrist)
func _bend(hand: int, bone_name: String, axis: Vector3, angle: float) -> void:
	var skel := _hand_skel[hand]
	var bone := skel.find_bone(bone_name)
	var parent := skel.get_bone_global_rest(skel.get_bone_parent(bone)).basis.get_rotation_quaternion()
	var rest := skel.get_bone_rest(bone).basis.get_rotation_quaternion()
	skel.set_bone_pose_rotation(bone, parent.inverse() * Quaternion(axis, angle) * parent * rest)

func _place_segment(node: Node3D, a: Vector3, b: Vector3, pole: Vector3) -> void:
	# The mesh is SEG long along +Y with +X on the outside of the elbow
	var v := b - a
	var seg_len := v.length()
	if seg_len < 0.001:
		node.visible = false
		return
	node.visible = true
	var y := v / seg_len
	var x := pole - y * pole.dot(y)
	if x.length() < 0.01:
		x = y.cross(Vector3.FORWARD if absf(y.z) < 0.95 else Vector3.RIGHT)
	x = x.normalized()
	node.transform = Transform3D(Basis(x, y * (seg_len / SEG), x.cross(y)), (a + b) * 0.5)
