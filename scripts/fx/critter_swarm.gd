class_name CritterSwarm
extends MultiMeshInstance3D
## A few rats that idle near their homes, scatter when a player gets close, then creep back.

@export var count := 8
@export var area := Vector2(4.0, 4.0)
@export var spook_radius := 2.2
@export var active_radius := 22.0
@export var flee_speed := 3.2
@export var flee_time := 0.7
@export var hide_time := 5.0

var _home := PackedVector3Array()
var _pos := PackedVector3Array()
var _dir := PackedVector3Array()
var _yaw := PackedFloat32Array()
var _flee := PackedFloat32Array()
var _hide := PackedFloat32Array()
var _rng := RandomNumberGenerator.new()
var _t := 0.0

func _ready() -> void:
	_rng.randomize()
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.04
	mesh.height = 0.16
	mesh.radial_segments = 6
	mesh.rings = 2
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.09, 0.08)
	mat.roughness = 1.0
	mesh.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	multimesh = mm
	visibility_range_end = active_radius + 4.0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for i in count:
		var p := Vector3(_rng.randf_range(-area.x, area.x) * 0.5, 0.04, _rng.randf_range(-area.y, area.y) * 0.5)
		_home.append(p)
		_pos.append(p)
		_dir.append(Vector3.ZERO)
		_yaw.append(_rng.randf() * TAU)
		_flee.append(0.0)
		_hide.append(0.0)
		_apply(i)

func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var c := to_local(cam.global_position)
	if c.length() > active_radius + area.length():
		return   # nobody nearby, sleep
	_t += delta
	for i in count:
		var to_me := Vector3(c.x - _pos[i].x, 0.0, c.z - _pos[i].z)
		if _flee[i] <= 0.0 and _hide[i] <= 0.0 and to_me.length() < spook_radius:
			_dir[i] = (-to_me).normalized().rotated(Vector3.UP, _rng.randf_range(-0.6, 0.6))
			_flee[i] = flee_time
			_hide[i] = hide_time
		if _flee[i] > 0.0:
			_flee[i] -= delta
			_hide[i] -= delta
			_pos[i] += _dir[i] * flee_speed * delta
			_yaw[i] = atan2(_dir[i].x, _dir[i].z)
		elif _hide[i] > 0.0:
			_hide[i] -= delta            # frozen, hiding
		else:
			var to_home := _home[i] - _pos[i]
			if to_home.length() > 0.05:
				var step := to_home.normalized()
				_pos[i] += step * 0.6 * delta
				_yaw[i] = atan2(step.x, step.z)
			else:
				_yaw[i] += sin(_t * 2.0 + float(i)) * 0.4 * delta   # idle twitch
		_apply(i)

func _apply(i: int) -> void:
	var b := Basis(Vector3.UP, _yaw[i]) * Basis(Vector3.RIGHT, PI * 0.5)
	multimesh.set_instance_transform(i, Transform3D(b, _pos[i]))
