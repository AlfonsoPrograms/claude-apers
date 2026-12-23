class_name DreamHouse
extends Node3D
## A safe house. Players inside can't be caught, unless the monster broke in tonight (very rare).

const HALF := Vector2(4.0, 3.5)          # outer walls, from the middle
# Where the monster stands to look in, and the window it looks through (x, z)
const WINDOWS := [
	[Vector2(-2.4, 4.75), Vector2(-2.4, 3.4)], [Vector2(2.4, 4.75), Vector2(2.4, 3.4)], [Vector2(5.25, 1.4), Vector2(3.9, 1.4)],
	[Vector2(-2.2, -4.75), Vector2(-2.2, -3.4)], [Vector2(-5.25, -2.1), Vector2(-3.9, -2.1)], [Vector2(-5.25, 1.4), Vector2(-3.9, 1.4)]]
const LAMP_ENERGY := 1.5
const LAMP_COLOR := Color(1.0, 0.78, 0.48)
const BROKEN_COLOR := Color(1.0, 0.22, 0.12)   # dim and red after a break-in
const LANTERN_RANGE := 75.0
const LANTERN_SPOT := Vector3(0.0, 2.42, 4.6)
const BEACON_RANGE := 260.0              # while another house is broken, a big light over the roof says: come here
const BEACON_SPOT := Vector3(0.0, 8.0, 0.0)
const SHARDS := 26

@export var wall_color := Color.WHITE

@onready var _lamp: OmniLight3D = $Lamp
@onready var _clock: Label3D = $Clock
@onready var wake_point: Marker3D = $Wake

var _lantern: MeshInstance3D             # shines through the night fog, so a house can be found in the dark
var _night := -1.0
var _dip := 0.0
var broken_window := -1                  # index in WINDOWS
var _whole_shape: Shape3D
var _shards: MultiMeshInstance3D
var _shard_speed: Array[Vector3] = []
var _shard_time := 0.0

func _ready() -> void:
	($Mesh as MeshInstance3D).set_instance_shader_parameter("house_color", wall_color)
	var ball := SphereMesh.new()
	ball.radius = 0.16
	ball.height = 0.32
	ball.radial_segments = 10
	ball.rings = 5
	var shader := ShaderMaterial.new()
	shader.shader = preload("res://modes/dreamcore/dream_glow.gdshader")
	shader.set_shader_parameter("tint", Color(1.0, 0.8, 0.45))
	shader.set_shader_parameter("fade_from", LANTERN_RANGE * 0.45)
	shader.set_shader_parameter("fade_to", LANTERN_RANGE)
	shader.set_shader_parameter("fade_color", DreamCycle.NIGHT_FOG)
	_lantern = MeshInstance3D.new()
	_lantern.mesh = ball
	_lantern.material_override = shader
	_lantern.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lantern.visibility_range_end = LANTERN_RANGE
	_lantern.position = LANTERN_SPOT
	add_child(_lantern)
	set_night(0.0)

func _process(delta: float) -> void:
	if _dip > 0.0:
		_dip = maxf(_dip - delta * 0.5, 0.0)
		_apply()
	if _shard_time > 0.0:
		_shard_time -= delta
		_move_shards(delta)

func contains(p: Vector3) -> bool:
	var l := to_local(p)
	return absf(l.x) < HALF.x and absf(l.z) < HALF.y and l.y > -0.5 and l.y < 3.2

func set_night(night: float) -> void:
	if is_equal_approx(night, _night):
		return
	_night = night
	_apply()

# The lamp sinks and slowly comes back. One smooth dip, never a flicker.
func dip_light() -> void:
	_dip = 1.0
	_apply()

func is_safe() -> bool:
	return broken_window < 0

# The window bursts inwards. Players can climb out through it as well.
func break_window(index: int) -> void:
	broken_window = index
	var w: Vector2 = WINDOWS[index][1]
	var side_wall := absf(w.x) > 3.5
	($Mesh as MeshInstance3D).set_instance_shader_parameter("broken", Vector4(w.x, w.y, 1.0 if side_wall else 0.0, 1.0))
	for c in $Body.get_children():
		if String(c.name).begins_with("Pane") and Vector2(c.position.x, c.position.z).distance_to(w) < 0.3:
			(c as CollisionShape3D).set_deferred("disabled", true)
	var shape := $Body/Shape as CollisionShape3D
	_whole_shape = shape.shape
	var open := ConcavePolygonShape3D.new()
	var faces := (_whole_shape as ConcavePolygonShape3D).get_faces()
	var kept := PackedVector3Array()
	for i in range(0, faces.size(), 3):
		if not (_is_crossbar(faces[i], w, side_wall) and _is_crossbar(faces[i + 1], w, side_wall) and _is_crossbar(faces[i + 2], w, side_wall)):
			kept.append_array([faces[i], faces[i + 1], faces[i + 2]])
	open.set_faces(kept)
	shape.set_deferred("shape", open)
	_throw_shards(w, side_wall)
	_apply()

func repair() -> void:
	if broken_window < 0:
		return
	broken_window = -1
	($Mesh as MeshInstance3D).set_instance_shader_parameter("broken", Vector4.ZERO)
	for c in $Body.get_children():
		(c as CollisionShape3D).set_deferred("disabled", false)
	$Body/Shape.set_deferred("shape", _whole_shape)
	_shards.queue_free()
	_shards = null
	_shard_time = 0.0
	_apply()

func set_beacon(on: bool) -> void:
	var m := _lantern.material_override as ShaderMaterial
	_lantern.position = BEACON_SPOT if on else LANTERN_SPOT
	_lantern.scale = Vector3.ONE * (10.0 if on else 1.0)
	_lantern.visibility_range_end = BEACON_RANGE if on else LANTERN_RANGE
	m.set_shader_parameter("fade_from", _lantern.visibility_range_end * 0.45)
	m.set_shader_parameter("fade_to", _lantern.visibility_range_end)

static func _is_crossbar(v: Vector3, w: Vector2, side_wall: bool) -> bool:
	var d := (Vector2(v.x, v.z) - w).abs()
	return v.y > 0.4 and v.y < 2.0 and (d.x if side_wall else d.y) < 0.05 and (d.y if side_wall else d.x) < 0.72

func _throw_shards(w: Vector2, side_wall: bool) -> void:
	var prism := PrismMesh.new()
	prism.size = Vector3(0.16, 0.24, 0.012)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.82, 0.93, 0.95)
	mat.roughness = 0.15
	prism.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = prism
	mm.instance_count = SHARDS
	_shard_speed.clear()
	var inwards := -Vector3(signf(w.x), 0.0, 0.0) if side_wall else -Vector3(0.0, 0.0, signf(w.y))
	var along := Vector3(0.0, 0.0, 1.0) if side_wall else Vector3(1.0, 0.0, 0.0)
	for i in SHARDS:
		var at := Vector3(w.x, randf_range(0.6, 1.8), w.y) + along * randf_range(-0.6, 0.6)
		mm.set_instance_transform(i, Transform3D(Basis.from_euler(Vector3(randf(), randf(), randf()) * TAU).scaled(Vector3.ONE * randf_range(0.5, 1.2)), at))
		_shard_speed.append(inwards * randf_range(0.8, 4.0) + along * randf_range(-1.2, 1.2) + Vector3.UP * randf_range(-0.5, 1.6))
	_shards = MultiMeshInstance3D.new()
	_shards.multimesh = mm
	_shards.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shards)
	_shard_time = 1.5

func _move_shards(delta: float) -> void:
	for i in SHARDS:
		var t := _shards.multimesh.get_instance_transform(i)
		if t.origin.y <= 0.02:
			continue
		_shard_speed[i].y -= 9.8 * delta
		t.origin += _shard_speed[i] * delta
		t.basis = Basis(Vector3(0.6, 0.0, 0.8), 7.0 * delta) * t.basis
		if t.origin.y <= 0.02:
			t.origin.y = 0.015
			t.basis = Basis.from_euler(Vector3(PI * 0.5, randf() * TAU, 0.0)).scaled(Vector3.ONE * t.basis.get_scale().x)
		_shards.multimesh.set_instance_transform(i, t)

func set_clock(text: String) -> void:
	if not is_safe():
		text = "GET OUT"
	if _clock.text != text:
		_clock.text = text

func _apply() -> void:
	var on := smoothstep(0.35, 0.6, _night)
	_lamp.light_energy = LAMP_ENERGY * on * (1.0 - 0.8 * sin(_dip * PI)) * (1.0 if is_safe() else 0.45)
	_lamp.light_color = LAMP_COLOR if is_safe() else BROKEN_COLOR
	_lamp.visible = on > 0.0
	_lantern.visible = on > 0.0 and is_safe()
	(_lantern.material_override as ShaderMaterial).set_shader_parameter("power", on)
