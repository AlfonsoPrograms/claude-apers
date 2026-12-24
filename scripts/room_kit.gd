@tool
class_name RoomKit
extends Node3D
## Greybox room generator. Add nodes of this type directly to your level scene (not as an
## instanced scene), set size and doorways, then tick "commit_now" to turn it into normal nodes.
## Walls sit INSIDE the room extents, so rooms placed edge to edge never overlap.

const BUILT := "_Built"

@export var size := Vector3(12.0, 2.3, 10.0)
@export var wall_thickness := 0.3
@export var door_width := 1.3
@export var door_height := 1.95

@export_group("Doorways")
## North is -Z, south is +Z, east is +X, west is -X.
@export var door_north := false
@export var door_south := false
@export var door_east := false
@export var door_west := false
## Doorway position along the wall, measured from the wall center (north/south: along X, east/west: along Z).
@export var offset_north := 0.0
@export var offset_south := 0.0
@export var offset_east := 0.0
@export var offset_west := 0.0

@export_group("Options")
@export var has_floor := true
@export var has_ceiling := true
## Leave off if your existing RoomLights logic drives the lighting.
@export var add_light := false
@export var light_color := Color(0.8, 0.85, 1.0)
@export var light_energy := 0.5
## Meshes farther than this from the camera are not drawn (0 disables). Saves draw calls on Quest.
@export var cull_distance := 16.0

@export_group("Commit")
## Tick once you are happy. Generated nodes become permanent so you can bake the navmesh and edit them.
@export var committed := false
@export var commit_now := false:
	set(v):
		if v:
			_commit()
		commit_now = false

var _sig := 0

func _ready() -> void:
	_rebuild()
	_sig = hash(_signature())

func _process(_delta: float) -> void:
	if not Engine.is_editor_hint():
		return
	var s := hash(_signature())
	if s != _sig:
		_sig = s
		_rebuild()

func _signature() -> Array:
	return [size, wall_thickness, door_width, door_height, door_north, door_south, door_east,
		door_west, offset_north, offset_south, offset_east, offset_west, has_floor, has_ceiling,
		add_light, light_color, light_energy, cull_distance, committed]

func _commit() -> void:
	if not Engine.is_editor_hint() or not is_inside_tree():
		return
	var scene_root := get_tree().edited_scene_root
	var built := get_node_or_null(BUILT)
	if scene_root == null or built == null:
		return
	_own(built, scene_root)
	committed = true

func _own(n: Node, scene_root: Node) -> void:
	n.owner = scene_root
	for c in n.get_children():
		_own(c, scene_root)

func _rebuild() -> void:
	if committed:
		return
	var old := get_node_or_null(BUILT)
	if old != null:
		remove_child(old)
		old.queue_free()

	var root := Node3D.new()
	root.name = BUILT
	add_child(root)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.16, 0.16, 0.18)
	mat.roughness = 0.95

	var sx := size.x
	var sz := size.z
	var h := size.y
	var t := wall_thickness

	if has_floor:
		_box(root, Vector3(0.0, -0.2, 0.0), Vector3(sx, 0.4, sz), mat)
	if has_ceiling:
		_box(root, Vector3(0.0, h + 0.15, 0.0), Vector3(sx, 0.3, sz), mat)

	_wall(root, true, Vector3(0.0, 0.0, -sz * 0.5 + t * 0.5), sx, door_north, offset_north, mat)
	_wall(root, true, Vector3(0.0, 0.0, sz * 0.5 - t * 0.5), sx, door_south, offset_south, mat)
	_wall(root, false, Vector3(-sx * 0.5 + t * 0.5, 0.0, 0.0), sz - 2.0 * t, door_west, offset_west, mat)
	_wall(root, false, Vector3(sx * 0.5 - t * 0.5, 0.0, 0.0), sz - 2.0 * t, door_east, offset_east, mat)

	if add_light:
		var l := OmniLight3D.new()
		l.position = Vector3(0.0, h - 0.4, 0.0)
		l.light_color = light_color
		l.light_energy = light_energy
		l.omni_range = maxf(sx, sz) * 0.6
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 14.0
		l.distance_fade_length = 4.0
		root.add_child(l)

func _wall(parent: Node3D, along_x: bool, center: Vector3, length: float, door: bool, door_off: float, mat: Material) -> void:
	var h := size.y
	if not door:
		_box(parent, center + Vector3(0.0, h * 0.5, 0.0), _sz(along_x, length, h), mat)
		return
	var dw := minf(door_width, length - 0.4)
	var dh := minf(door_height, h - 0.1)
	var half_range := maxf((length - dw) * 0.5, 0.0)
	var dc := clampf(door_off, -half_range, half_range)
	var a := -length * 0.5
	var b := length * 0.5
	var d0 := dc - dw * 0.5
	var d1 := dc + dw * 0.5
	if d0 - a > 0.01:
		_box(parent, center + _along(along_x, (a + d0) * 0.5) + Vector3(0.0, h * 0.5, 0.0), _sz(along_x, d0 - a, h), mat)
	if b - d1 > 0.01:
		_box(parent, center + _along(along_x, (d1 + b) * 0.5) + Vector3(0.0, h * 0.5, 0.0), _sz(along_x, b - d1, h), mat)
	var lintel := h - dh
	if lintel > 0.01:
		_box(parent, center + _along(along_x, dc) + Vector3(0.0, dh + lintel * 0.5, 0.0), _sz(along_x, dw, lintel), mat)

func _along(along_x: bool, t: float) -> Vector3:
	return Vector3(t, 0.0, 0.0) if along_x else Vector3(0.0, 0.0, t)

func _sz(along_x: bool, length: float, height: float) -> Vector3:
	return Vector3(length, height, wall_thickness) if along_x else Vector3(wall_thickness, height, length)

func _box(parent: Node3D, center: Vector3, bsize: Vector3, mat: Material) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = center
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = bsize
	cs.shape = shape
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = bsize
	mi.mesh = mesh
	mi.material_override = mat
	if cull_distance > 0.0:
		mi.visibility_range_end = cull_distance
	body.add_child(mi)
	parent.add_child(body)
