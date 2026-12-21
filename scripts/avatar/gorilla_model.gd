class_name GorillaModel
extends Node3D
## Procedural low-poly gorilla. About 12 draw calls: head, jaw, eyes, torso, butt,
## and per arm: upper arm, forearm, elbow, hand.
## PlayerAvatar calls update_pose() every frame with the replicated head and hand transforms.

signal chest_beat(hand: int)

const SHADER_CODE := """
shader_type spatial;
uniform vec3 fur_color : source_color = vec3(0.16, 0.17, 0.2);
uniform float glow : hint_range(0.0, 0.5) = 0.06;
void fragment() {
	// vertex alpha: 1 = tinted fur zone, 0 = fixed color zone (face, eyes, pads)
	vec3 fixed_col = pow(COLOR.rgb, vec3(2.2));
	vec3 base = mix(fixed_col, fur_color * COLOR.rgb, COLOR.a);
	ALBEDO = base;
	ROUGHNESS = 0.9;
	EMISSION = base * glow;
}
"""

# Proportions in meters (gorilla scale). Tweak these first if it looks off.
const NECK_DROP := 0.115
const SHOULDER_SIDE := 0.19
const SHOULDER_Y := -0.03
const SEG := 0.38            # rest length of each arm segment
const UPPER_R := 0.05
const FORE_R := 0.045
const HAND_TILT := -0.45     # rotates hands about their X axis to match the controller grip pose
const EYES_BASE := Vector3(0.0, 0.03, -0.125)
const JAW_PIVOT := Vector3(0.0, -0.045, -0.035)
const BUTT_BASE := Vector3(0.0, -0.31, 0.085)

@export var fur_color := Color(0.16, 0.17, 0.2): set = set_fur_color
@export var is_local := false: set = set_is_local
@export_range(0.0, 2.0) var jiggle := 1.0

var voice_level := 0.0   # 0..1, set by PlayerAvatar
var fear := 0.0          # 0..1, optional extra panic (set from game code)

static var _shader: Shader

# Merges primitive meshes into one ArrayMesh with per-vertex colors.
class MB:
	var st := SurfaceTool.new()
	var count := 0

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	func add(mesh: PrimitiveMesh, xf: Transform3D, col: Color) -> void:
		var arr := mesh.get_mesh_arrays()
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var idx_v = arr[Mesh.ARRAY_INDEX]
		var idx: PackedInt32Array = idx_v if idx_v != null else PackedInt32Array()
		var nb := xf.basis.inverse().transposed()
		for i in verts.size():
			st.set_color(col)
			st.set_normal((nb * norms[i]).normalized())
			st.add_vertex(xf * verts[i])
		if idx.is_empty():
			for i in verts.size():
				st.add_index(count + i)
		else:
			for i in idx:
				st.add_index(count + i)
		count += verts.size()

	func build() -> ArrayMesh:
		return st.commit()

var _mat: ShaderMaterial
var _usphere: SphereMesh

var _head: Node3D
var _jaw: Node3D
var _eyes: MeshInstance3D
var _body: Node3D
var _torso: MeshInstance3D
var _butt_pivot: Node3D
var _upper: Array[MeshInstance3D] = []
var _fore: Array[MeshInstance3D] = []
var _elbow: Array[MeshInstance3D] = []
var _hand: Array[MeshInstance3D] = []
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

static func _fur(shade: float) -> Color:
	return Color(shade, shade, shade, 1.0)

static func _flat(r: float, g: float, b: float) -> Color:
	return Color(r, g, b, 0.0)

func _ell(mb: MB, pos: Vector3, size: Vector3, col: Color) -> void:
	mb.add(_usphere, Transform3D(Basis.from_scale(size), pos), col)

func _ucyl(top: float, bottom: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = 1.0
	c.radial_segments = 8
	c.rings = 1
	return c

func _single(mesh: PrimitiveMesh, col: Color) -> ArrayMesh:
	var mb := MB.new()
	mb.add(mesh, Transform3D.IDENTITY, col)
	return mb.build()

func _mesh_node(mesh: Mesh) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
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

	_usphere = SphereMesh.new()
	_usphere.radius = 0.5
	_usphere.height = 1.0
	_usphere.radial_segments = 10
	_usphere.rings = 5

	_head = Node3D.new()
	_head.name = "Head"
	add_child(_head)
	_head.add_child(_mesh_node(_build_head()))
	_jaw = Node3D.new()
	_jaw.position = JAW_PIVOT
	_head.add_child(_jaw)
	_jaw.add_child(_mesh_node(_build_jaw()))
	_eyes = _mesh_node(_build_eyes())
	_eyes.position = EYES_BASE
	_head.add_child(_eyes)

	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	_torso = _mesh_node(_build_torso())
	_body.add_child(_torso)
	_butt_pivot = Node3D.new()
	_butt_pivot.position = BUTT_BASE
	_body.add_child(_butt_pivot)
	_butt_pivot.add_child(_mesh_node(_build_butt()))

	var upper_mesh := _single(_ucyl(0.45, 0.5), _fur(0.9))
	var fore_mesh := _single(_ucyl(0.4, 0.5), _fur(0.85))
	var elbow_mesh := _single(_usphere, _fur(0.9))
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var u := _mesh_node(upper_mesh)
		var f := _mesh_node(fore_mesh)
		var e := _mesh_node(elbow_mesh)
		var h := _mesh_node(_build_hand(side))
		for n in [u, f, e, h]:
			add_child(n)
		_upper.append(u)
		_fore.append(f)
		_elbow.append(e)
		_hand.append(h)

	_sfx = AudioStreamPlayer3D.new()
	_sfx.unit_size = 2.5
	_sfx.max_distance = 16.0
	add_child(_sfx)

func _build_head() -> ArrayMesh:
	var mb := MB.new()
	_ell(mb, Vector3(0.0, 0.0, 0.0), Vector3(0.25, 0.24, 0.26), _fur(1.0))                 # skull
	_ell(mb, Vector3(0.0, 0.1, 0.03), Vector3(0.09, 0.09, 0.2), _fur(0.8))                 # crest
	_ell(mb, Vector3(0.0, 0.045, -0.1), Vector3(0.2, 0.06, 0.09), _fur(0.65))              # brow
	_ell(mb, Vector3(0.0, -0.02, -0.105), Vector3(0.17, 0.15, 0.08), _flat(0.62, 0.5, 0.42))   # face
	_ell(mb, Vector3(0.0, -0.04, -0.14), Vector3(0.12, 0.07, 0.075), _flat(0.52, 0.42, 0.35))  # muzzle
	_ell(mb, Vector3(-0.022, -0.04, -0.176), Vector3(0.02, 0.012, 0.012), _flat(0.07, 0.05, 0.05))
	_ell(mb, Vector3(0.022, -0.04, -0.176), Vector3(0.02, 0.012, 0.012), _flat(0.07, 0.05, 0.05))
	_ell(mb, Vector3(0.0, -0.072, -0.115), Vector3(0.085, 0.035, 0.06), _flat(0.3, 0.04, 0.06)) # inside of mouth
	_ell(mb, Vector3(-0.128, -0.005, 0.01), Vector3(0.03, 0.06, 0.05), _fur(0.9))          # ears
	_ell(mb, Vector3(0.128, -0.005, 0.01), Vector3(0.03, 0.06, 0.05), _fur(0.9))
	return mb.build()

func _build_jaw() -> ArrayMesh:
	var mb := MB.new()
	_ell(mb, Vector3(0.0, -0.032, -0.075), Vector3(0.11, 0.05, 0.095), _flat(0.5, 0.4, 0.34))
	return mb.build()

func _build_eyes() -> ArrayMesh:
	var mb := MB.new()
	for sx in [-1.0, 1.0]:
		_ell(mb, Vector3(sx * 0.05, 0.0, 0.0), Vector3(0.065, 0.065, 0.05), _flat(0.96, 0.96, 0.92))      # white
		_ell(mb, Vector3(sx * 0.05, 0.0, -0.018), Vector3(0.036, 0.036, 0.03), _flat(0.03, 0.03, 0.04))   # pupil
		_ell(mb, Vector3(sx * 0.043, 0.01, -0.032), Vector3(0.012, 0.012, 0.01), _flat(1.0, 1.0, 1.0))    # glint
	return mb.build()

func _build_torso() -> ArrayMesh:
	var mb := MB.new()
	_ell(mb, Vector3(0.0, -0.15, 0.0), Vector3(0.34, 0.36, 0.27), _fur(0.95))              # chest and belly
	_ell(mb, Vector3(0.0, -0.04, 0.07), Vector3(0.3, 0.18, 0.2), _fur(0.8))                # back hump
	_ell(mb, Vector3(0.0, -0.1, -0.095), Vector3(0.2, 0.2, 0.07), _flat(0.82, 0.72, 0.6))  # chest patch
	_ell(mb, Vector3(-SHOULDER_SIDE, SHOULDER_Y, 0.0), Vector3(0.13, 0.13, 0.13), _fur(1.0))
	_ell(mb, Vector3(SHOULDER_SIDE, SHOULDER_Y, 0.0), Vector3(0.13, 0.13, 0.13), _fur(1.0))
	return mb.build()

func _build_butt() -> ArrayMesh:
	var mb := MB.new()
	_ell(mb, Vector3(-0.07, 0.0, 0.0), Vector3(0.15, 0.15, 0.15), _fur(0.9))
	_ell(mb, Vector3(0.07, 0.0, 0.0), Vector3(0.15, 0.15, 0.15), _fur(0.9))
	_ell(mb, Vector3(0.0, 0.01, 0.0), Vector3(0.14, 0.13, 0.14), _fur(0.9))
	return mb.build()

func _build_hand(side: float) -> ArrayMesh:
	var mb := MB.new()
	_ell(mb, Vector3.ZERO, Vector3(0.11, 0.055, 0.13), _fur(0.8))                           # palm
	for k in 4:
		_ell(mb, Vector3(-0.0375 + 0.025 * float(k), 0.005, -0.075), Vector3(0.034, 0.034, 0.04), _fur(0.65))  # knuckles
	_ell(mb, Vector3(side * 0.06, 0.0, -0.03), Vector3(0.04, 0.035, 0.06), _fur(0.75))     # thumb
	_ell(mb, Vector3(0.0, -0.025, -0.01), Vector3(0.085, 0.02, 0.1), _flat(0.2, 0.19, 0.19))  # pad
	return mb.build()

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
		var elbow := shoulder + to_hand * 0.5 + pole.normalized() * h
		_place_segment(_upper[i], shoulder, elbow, UPPER_R)
		_place_segment(_fore[i], elbow, hand_pos, FORE_R)
		_elbow[i].position = elbow
		_elbow[i].scale = Vector3.ONE * (FORE_R * 2.3)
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

func _place_segment(node: Node3D, a: Vector3, b: Vector3, radius: float) -> void:
	var v := b - a
	var seg_len := v.length()
	if seg_len < 0.001:
		node.visible = false
		return
	node.visible = true
	var y := v / seg_len
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x := y.cross(ref).normalized()
	var z := x.cross(y)
	node.transform = Transform3D(Basis(x * radius * 2.0, y * seg_len, z * radius * 2.0), (a + b) * 0.5)
