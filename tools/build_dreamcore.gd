extends SceneTree
## Builds the Dreamcore map: hills, houses and button objects.
## Run (not headless, the tile textures need a graphics driver): godot --xr-mode off --path . -s tools/build_dreamcore.gd
## It overwrites modes/dreamcore/dreamcore.tscn, house.tscn and the .res files in modes/dreamcore/built.
## Moving a house in the editor works, but the flat ground under it only follows if you change it here and rebuild.

const DIR := "res://modes/dreamcore/"
const OUT := DIR + "built/"
const CELL := 3.0
const SIDE := 121              # 360 m across, players can reach about 330 m of it
const CHUNK := 24              # squares along one piece of ground
const WALL_AT := 164.0

# x, z, direction the front door faces (degrees), wall colour
const HOUSES := [
	[0.0, -8.0, 0.0, Color(0.98, 0.93, 0.72)], [58.0, -34.0, -60.0, Color(0.98, 0.76, 0.80)], [-54.0, -44.0, 75.0, Color(0.72, 0.86, 0.97)],
	[12.0, -100.0, 10.0, Color(0.80, 0.93, 0.80)], [-100.0, 24.0, 100.0, Color(0.97, 0.80, 0.66)], [82.0, 50.0, -130.0, Color(0.85, 0.78, 0.95)],
	[-22.0, 84.0, 160.0, Color(0.95, 0.95, 0.93)]]
# name, x, z, direction it faces, where the smile sits, its tilt
const BUTTONS := [
	["Cake", -36.0, -104.0, 60.0, Vector3(0.0, 0.89, 0.13), Vector3(-42, 0, 0)],
	["Swing", 32.0, 76.0, 150.0, Vector3(0.9, 0.75, -0.03), Vector3.ZERO],
	["Phone", 108.0, 2.0, -95.0, Vector3(0.07, 1.0, 0.11), Vector3.ZERO],
	["TV", -96.0, -34.0, 70.0, Vector3(-0.08, 0.55, 0.27), Vector3.ZERO],
	["Door", 54.0, -88.0, -20.0, Vector3(0.0, 0.85, 0.035), Vector3.ZERO]]
const SPAWN := Vector2(0.0, 12.0)

var _pads: Array = []          # x, z, flat radius, blended radius, height
var _root: Node3D
var _prop: ShaderMaterial
var _meshes: Dictionary = {}

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	_make_materials()
	_take_meshes()
	for h: Array in HOUSES:
		_pads.append([h[0], h[1], 8.0, 20.0, _hills(h[0], h[1])])
	for b: Array in BUTTONS:
		_pads.append([b[1], b[2], 3.0, 9.0, _hills(b[1], b[2])])
	_pads.append([SPAWN.x, SPAWN.y, 2.5, 7.0, _hills(SPAWN.x, SPAWN.y)])
	_make_house()
	_make_map()
	quit()

# ---------------------------------------------------------------- shape of the land

func _hills(x: float, z: float) -> float:
	var h := 5.5 * sin(x * 0.043 + 0.6) * cos(z * 0.039 - 0.4) + 3.2 * sin(x * 0.021 - z * 0.057 + 1.9) + 1.6 * sin(x * 0.083 + z * 0.071)
	for p: Array in HOUSES:         # every house gets its own hill
		h += 7.0 * exp(-(Vector2(x - p[0], z - p[1]).length_squared()) / 1100.0)
	var d := Vector2(x, z).length()
	h += 26.0 * smoothstep(132.0, 178.0, d) - 20.0 * smoothstep(185.0, 420.0, d)
	h += 9.0 * smoothstep(170.0, 300.0, d) * sin(x * 0.019 + 0.5) * cos(z * 0.017)
	return h

func height(x: float, z: float) -> float:
	var h := _hills(x, z)
	for p: Array in _pads:
		var d := Vector2(x - p[0], z - p[1]).length()
		if d < p[3]:
			h = lerpf(p[4], h, smoothstep(p[2], p[3], d))
	return h

func _patch(x0: float, z0: float, n: int, cell: float, far := false) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in n + 1:
		for i in n + 1:
			var x := x0 + i * cell
			var z := z0 + j * cell
			var e := 1.0
			st.set_normal(Vector3(height(x - e, z) - height(x + e, z), 2.0 * e, height(x, z - e) - height(x, z + e)).normalized())
			var y := height(x, z)
			if far and maxf(absf(x), absf(z)) < 181.0:
				y -= 3.0        # tucked under the detailed ground
			st.add_vertex(Vector3(x, y, z))
	for j in n:
		for i in n:
			if far and maxf(absf(x0 + (i + 0.5) * cell), absf(z0 + (j + 0.5) * cell)) < 170.0:
				continue
			var a := j * (n + 1) + i
			for k in [a, a + 1, a + n + 1, a + 1, a + n + 2, a + n + 1]:
				st.add_index(k)
	return st.commit()

# ---------------------------------------------------------------- resources

func _save(res: Resource, file: String) -> Resource:
	ResourceSaver.save(res, OUT + file, ResourceSaver.FLAG_COMPRESS)
	res.take_over_path(OUT + file)
	return res

func _make_materials() -> void:
	var strip := (load("res://models/dream/tiles.png") as Texture2D).get_image()
	strip.convert(Image.FORMAT_RGB8)
	var slices: Array[Image] = []
	for i in strip.get_height() / 32:
		var img := strip.get_region(Rect2i(0, i * 32, 32, 32))
		img.generate_mipmaps()
		slices.append(img)
	var arr := Texture2DArray.new()
	arr.create_from_images(slices)
	_prop = ShaderMaterial.new()
	_prop.shader = load(DIR + "dream_prop.gdshader")
	_prop.set_shader_parameter("tiles", _save(arr, "tiles.res"))
	_save(_prop, "prop_material.res")
	var ground := ShaderMaterial.new()
	ground.shader = load(DIR + "dream_ground.gdshader")
	ground.set_shader_parameter("grass", load("res://models/dream/grass.png"))
	_save(ground, "ground_material.res")

func _take_meshes() -> void:
	var glb := (load("res://models/dream/dream_props.glb") as PackedScene).instantiate()
	for mi: MeshInstance3D in glb.find_children("*", "MeshInstance3D", true, false):
		var m := mi.mesh as ArrayMesh
		m = m.duplicate()
		for s in m.get_surface_count():
			m.surface_set_material(s, null if mi.name in [&"Smile", &"Balloon"] else _prop)
		_meshes[String(mi.name)] = _save(m, String(mi.name).to_lower() + ".res")
	glb.free()

# ---------------------------------------------------------------- scenes

func _add(parent: Node, node: Node, node_name: String, scene_root: Node) -> Node:
	node.name = node_name
	parent.add_child(node)
	node.owner = scene_root
	return node

func _mesh(parent: Node, mesh_name: String, scene_root: Node, node_name := "Mesh") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes[mesh_name]
	return _add(parent, mi, node_name, scene_root)

func _solid(parent: Node, mesh_name: String, scene_root: Node, surface: String) -> StaticBody3D:
	var body := _add(parent, StaticBody3D.new(), "Body", scene_root) as StaticBody3D
	body.set_meta("surface", surface)
	var cs := CollisionShape3D.new()
	cs.shape = _save((_meshes[mesh_name] as Mesh).create_trimesh_shape(), mesh_name.to_lower() + "_shape.res")
	_add(body, cs, "Shape", scene_root)
	return body

func _pane(body: Node, pos: Vector3, size: Vector3, scene_root: Node) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = pos
	_add(body, cs, "Pane%d" % body.get_child_count(), scene_root)

func _make_house() -> void:
	var h := Node3D.new()
	h.name = "House"
	h.set_script(load(DIR + "dream_house.gd"))
	_mesh(h, "House", h)
	var body := _solid(h, "House", h, "wood")
	for x in [-2.4, 2.4]:           # clear panes: you can look out, but only leave by the door
		_pane(body, Vector3(x, 1.2, 3.4), Vector3(1.4, 1.4, 0.06), h)
	_pane(body, Vector3(-2.2, 1.2, -3.4), Vector3(1.4, 1.4, 0.06), h)
	_pane(body, Vector3(3.9, 1.2, 1.4), Vector3(0.06, 1.4, 1.4), h)
	_pane(body, Vector3(-3.9, 1.2, 1.4), Vector3(0.06, 1.4, 1.4), h)
	_pane(body, Vector3(-3.9, 1.2, -2.1), Vector3(0.06, 1.4, 1.2), h)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0.4, 2.5, 0.6)
	lamp.light_color = Color(1.0, 0.78, 0.48)
	lamp.omni_range = 7.5
	lamp.omni_attenuation = 0.8
	lamp.light_energy = 0.0
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 32.0
	lamp.distance_fade_length = 10.0
	_add(h, lamp, "Lamp", h)
	var clock := Label3D.new()
	clock.position = Vector3(1.95, 2.42, -0.585)
	clock.pixel_size = 0.0035
	clock.font_size = 64
	clock.outline_size = 0
	clock.modulate = Color(0.75, 0.16, 0.14)
	_add(h, clock, "Clock", h)
	var wake := Marker3D.new()
	wake.position = Vector3(-1.2, 0.02, 1.6)
	_add(h, wake, "Wake", h)
	var ps := PackedScene.new()
	ps.pack(h)
	ResourceSaver.save(ps, DIR + "house.tscn")
	h.free()

func _place(node: Node3D, x: float, z: float, turn: float, lift: float) -> void:
	node.position = Vector3(x, height(x, z) + lift, z)
	node.rotation_degrees.y = turn

func _make_map() -> void:
	_root = Node3D.new()
	_root.name = "Dreamcore"
	_root.set_script(load(DIR + "dreamcore_mode.gd"))
	var ground := _add(_root, StaticBody3D.new(), "Ground", _root) as StaticBody3D
	ground.set_script(load(DIR + "dream_ground.gd"))
	ground.set_meta("surface", "soft")
	var heights := PackedFloat32Array()
	var half := (SIDE - 1) * CELL * 0.5
	for j in SIDE:
		for i in SIDE:
			heights.append(height(i * CELL - half, j * CELL - half))
	ground.set("cell", CELL)
	ground.set("side", SIDE)
	ground.set("heights", heights)
	var mat := load(OUT + "ground_material.res")
	var n := (SIDE - 1) / CHUNK
	for j in n:
		for i in n:
			var id := "Hill%d%d" % [i, j]
			var m := _patch(i * CHUNK * CELL - half, j * CHUNK * CELL - half, CHUNK, CELL)
			m.surface_set_material(0, mat)
			var mi := MeshInstance3D.new()
			mi.mesh = _save(m, id.to_lower() + ".res")
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_add(ground, mi, id, _root)
			var cs := CollisionShape3D.new()
			cs.shape = _save(m.create_trimesh_shape(), id.to_lower() + "_shape.res")
			_add(ground, cs, id + "Shape", _root)
	var far := _patch(-540.0, -540.0, 60, 18.0, true)
	far.surface_set_material(0, mat)
	var fm := MeshInstance3D.new()
	fm.mesh = _save(far, "far_hills.res")
	fm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(_root, fm, "FarHills", _root)
	var edge := _add(_root, StaticBody3D.new(), "Edge", _root) as StaticBody3D   # clear wall on the outer hills
	edge.set_meta("surface", "soft")
	for i in 32:
		var a := TAU * i / 32.0
		_pane(edge, Vector3(sin(a) * WALL_AT, 20.0, cos(a) * WALL_AT), Vector3(34.0, 90.0, 2.0), _root)
		(edge.get_child(i) as Node3D).rotation.y = a

	var houses := _add(_root, Node3D.new(), "Houses", _root)
	var house := load(DIR + "house.tscn") as PackedScene
	for i in HOUSES.size():
		var h := house.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE) as Node3D
		_add(houses, h, "House%d" % i, _root)
		_place(h, HOUSES[i][0], HOUSES[i][1], HOUSES[i][2], 0.1)
		h.set("wall_color", HOUSES[i][3])

	var buttons := _add(_root, Node3D.new(), "Buttons", _root)
	for b: Array in BUTTONS:
		var o := _add(buttons, Node3D.new(), b[0], _root) as Node3D
		o.set_script(load(DIR + "dream_button.gd"))
		_place(o, b[1], b[2], b[3], 0.0)
		_mesh(o, b[0], _root)
		_solid(o, b[0], _root, "wood")
		var smile := _mesh(o, "Smile", _root, "Smile")
		smile.position = b[4]
		smile.rotation_degrees = b[5]
		var balloon := _mesh(o, "Balloon", _root, "Balloon")
		balloon.position = Vector3(0.0, 11.0, -0.6)
		balloon.scale = Vector3.ONE * 1.6
		var string := MeshInstance3D.new()
		var line := BoxMesh.new()
		line.size = Vector3(0.025, 9.6, 0.025)
		string.mesh = line
		string.position = Vector3(0.0, 4.9, -0.6)
		string.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_add(o, string, "String", _root)

	var spawns := _add(_root, Node3D.new(), "SpawnPoints", _root)
	for i in 4:
		var s := _add(spawns, Marker3D.new(), "Spawn%d" % i, _root) as Marker3D
		var x: float = SPAWN.x + (i - 1.5) * 1.2
		s.position = Vector3(x, height(x, SPAWN.y) + 0.05, SPAWN.y)
	var sign := _add(_root, Node3D.new(), "Sign", _root) as Node3D
	_place(sign, 2.6, 8.6, 20.0, 0.0)
	_mesh(sign, "Sign", _root)
	_solid(sign, "Sign", _root, "wood")
	var text := Label3D.new()
	text.text = "PRESS ALL 5 SMILES TO WAKE UP\n(FOLLOW THE BALLOONS)\n\nBE INSIDE A HOUSE BEFORE DARK"
	text.pixel_size = 0.0018
	text.font_size = 56
	text.outline_size = 0
	text.modulate = Color(0.15, 0.1, 0.12)
	text.position = Vector3(0.0, 0.8, 0.08)
	_add(sign, text, "Text", _root)

	var room := _add(_root, Node3D.new(), "SleepRoom", _root) as Node3D
	room.position = Vector3(0.0, -80.0, 0.0)
	_mesh(room, "SleepRoom", _root)
	_solid(room, "SleepRoom", _root, "concrete")
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0.0, 2.4, 0.0)
	lamp.light_color = Color(0.95, 1.0, 0.92)
	lamp.light_energy = 1.3
	lamp.omni_range = 7.0
	_add(room, lamp, "Lamp", _root)
	var note := Label3D.new()
	note.position = Vector3(0.0, 1.45, -2.97)
	note.pixel_size = 0.004
	note.font_size = 64
	note.outline_size = 0
	note.modulate = Color(0.25, 0.3, 0.35)
	_add(room, note, "Note", _root)
	for i in 4:
		var s := _add(room, Marker3D.new(), "Sleep%d" % i, _root) as Marker3D
		s.position = Vector3((i - 1.5) * 1.0, 0.03, 1.2)

	var monster := _add(_root, Node3D.new(), "Monster", _root)
	monster.set_script(load(DIR + "dream_monster.gd"))
	_add(monster, MultiplayerSynchronizer.new(), "MultiplayerSynchronizer", _root)
	var cycle := _add(_root, Node3D.new(), "Cycle", _root)
	cycle.set_script(load(DIR + "dream_cycle.gd"))
	var audio := _add(_root, Node3D.new(), "Audio", _root)
	audio.set_script(load(DIR + "dream_audio.gd"))
	var ps := PackedScene.new()
	ps.pack(_root)
	print("saved: ", error_string(ResourceSaver.save(ps, DIR + "dreamcore.tscn")))
	_root.free()
