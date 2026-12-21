@tool
extends EditorScript
## One-time level generator. Reads chase.tscn, rebuilds the layout, writes chase_v2.tscn.

const SRC := "res://modes/horror/chase.tscn"
const DST := "res://modes/horror/chase_v2.tscn"

const H := 2.3
const T := 0.3
const DOOR_W := 1.3
const DOOR_H := 1.95
const VENT_W := 0.68
const VENT_H := 0.72
const EXIT_W := 1.8
const CULL := 26.0

var _bm := BoxMesh.new()
var _wall_mat: StandardMaterial3D
var _prop_mat: StandardMaterial3D

func _r(id: String, label: String, x: float, z: float, sx: float, sz: float, doors: Array, col: Color) -> Dictionary:
	return {"id": id, "label": label, "c": Vector2(x, z), "s": Vector2(sx, sz), "doors": doors, "col": col}

# door = [side N/S/E/W, offset in meters from the wall center, optional kind "door"/"vent"/"exit"]
func _rooms() -> Array:
	return [
		_r("A1", "ColdStorage", -18, -15, 12, 10, [["E", 0.0], ["S", 0.0]], Color(0.55, 0.68, 0.95)),
		_r("A2", "NorthHall", 0, -15, 24, 10, [["W", 0.0], ["E", -2.0], ["S", -6.0], ["S", 6.0, "vent"]], Color(0.78, 0.78, 0.88)),
		_r("A3", "Boiler", 18, -15, 12, 10, [["W", -2.0], ["S", 0.0]], Color(1.0, 0.58, 0.34)),
		_r("B1", "Maintenance", -18, -5, 12, 10, [["N", 0.0], ["E", 2.0], ["S", 2.0]], Color(0.95, 0.72, 0.48)),
		_r("B2", "SecurityHub", -6, -5, 12, 10, [["N", 0.0], ["W", 2.0], ["E", 0.0], ["S", 0.0]], Color(0.85, 0.88, 1.0)),
		_r("B3", "ServerRoom", 6, -5, 12, 10, [["W", 0.0], ["E", -2.0], ["S", -2.0], ["N", 0.0, "vent"]], Color(0.6, 0.8, 1.0)),
		_r("B4", "EastLab", 18, -5, 12, 10, [["N", 0.0], ["W", -2.0], ["S", 4.0, "vent"]], Color(0.58, 0.92, 0.78)),
		_r("C1", "Medical", -18, 5, 12, 10, [["N", 2.0], ["E", 0.0], ["S", 0.0]], Color(0.68, 0.95, 0.92)),
		_r("C2", "Storage", -6, 5, 12, 10, [["N", 0.0], ["W", 0.0], ["E", 2.0], ["S", 0.0]], Color(0.9, 0.8, 0.6)),
		_r("C3", "Generator", 6, 5, 12, 10, [["N", -2.0], ["W", 2.0], ["E", 0.0], ["S", 2.0, "vent"]], Color(1.0, 0.82, 0.56)),
		_r("C4", "LabB", 18, 5, 12, 10, [["W", 0.0], ["S", 0.0], ["N", 4.0, "vent"]], Color(0.7, 0.9, 0.7)),
		_r("D1", "Dorms", -18, 15, 12, 10, [["N", 0.0], ["E", 0.0]], Color(0.8, 0.7, 0.9)),
		_r("D2", "EntryHall", 0, 15, 24, 10, [["W", 0.0], ["N", -6.0], ["E", 0.0], ["N", 8.0, "vent"]], Color(0.75, 0.84, 1.0)),
		_r("D3", "ExitHall", 18, 15, 12, 10, [["N", 0.0], ["W", 0.0], ["S", 0.0, "exit"]], Color(0.7, 0.95, 0.8)),
		_r("AIR", "Airlock", 18, 21.6, 4.8, 3.2, [["N", 0.0, "exit"]], Color(0.5, 1.0, 0.6)),
	]

func _opening(kind: String) -> Vector2:
	match kind:
		"vent": return Vector2(VENT_W, VENT_H)
		"exit": return Vector2(EXIT_W, DOOR_H)
		_: return Vector2(DOOR_W, DOOR_H)

# Boxes for one wall as [center_along, length, y_center, height]
func _wall_parts(length: float, openings: Array) -> Array:
	var parts: Array = []
	openings.sort_custom(func(a, b): return a[0] < b[0])
	var cursor := -length * 0.5
	for o in openings:
		var w: float = o[1]
		var h: float = o[2]
		var p0: float = o[0]
		var pos := clampf(p0, -length * 0.5 + w * 0.5 + 0.2, length * 0.5 - w * 0.5 - 0.2)
		var left := pos - w * 0.5
		if left - cursor > 0.01:
			parts.append([(cursor + left) * 0.5, left - cursor, H * 0.5, H])
		if H - h > 0.01:
			parts.append([pos, w, h + (H - h) * 0.5, H - h])
		cursor = pos + w * 0.5
	var end := length * 0.5
	if end - cursor > 0.01:
		parts.append([(cursor + end) * 0.5, end - cursor, H * 0.5, H])
	return parts

func _append(st: SurfaceTool, b: Array) -> void:
	_bm.size = b[1]
	st.append_from(_bm, 0, Transform3D(Basis.IDENTITY, b[0]))

func _build_room(geometry: Node3D, room: Dictionary, rng: RandomNumberGenerator, avoid: Array) -> void:
	var c: Vector2 = room["c"]
	var s: Vector2 = room["s"]
	var boxes: Array = []
	var prop_boxes: Array = []
	var by_side := {"N": [], "S": [], "E": [], "W": []}
	for d in room["doors"]:
		var kind: String = d[2] if d.size() > 2 else "door"
		var dim := _opening(kind)
		by_side[d[0]].append([float(d[1]), dim.x, dim.y])

	for side in ["N", "S"]:
		var zc := (c.y - s.y * 0.5 + T * 0.5) if side == "N" else (c.y + s.y * 0.5 - T * 0.5)
		for p in _wall_parts(s.x, by_side[side]):
			boxes.append([Vector3(c.x + p[0], p[2], zc), Vector3(p[1], p[3], T)])
	for side in ["W", "E"]:
		var xc := (c.x - s.x * 0.5 + T * 0.5) if side == "W" else (c.x + s.x * 0.5 - T * 0.5)
		for p in _wall_parts(s.y - 2.0 * T, by_side[side]):
			boxes.append([Vector3(xc, p[2], c.y + p[0]), Vector3(T, p[3], p[1])])

	var pillars := {"A2": [Vector2(-4, -16.5), Vector2(5, -13.5)], "D2": [Vector2(3, 13), Vector2(6, 17)]}
	if pillars.has(room["id"]):
		for pv in pillars[room["id"]]:
			boxes.append([Vector3(pv.x, H * 0.5, pv.y), Vector3(1.4, H, 1.4)])

	if room["id"] != "AIR":
		var count := 5 if s.x > 20.0 else 3
		var placed: Array = []
		for i in count:
			for attempt in 24:
				var p := Vector2(
					c.x + rng.randf_range(-(s.x * 0.5 - 2.4), s.x * 0.5 - 2.4),
					c.y + rng.randf_range(-(s.y * 0.5 - 2.4), s.y * 0.5 - 2.4))
				var ok := true
				for a in avoid:
					if p.distance_to(a) < 1.9:
						ok = false
						break
				if ok:
					for a in placed:
						if p.distance_to(a) < 1.9:
							ok = false
							break
				if ok:
					var sz := Vector3(rng.randf_range(0.7, 1.5), rng.randf_range(0.35, 1.1), rng.randf_range(0.6, 1.4))
					prop_boxes.append([Vector3(p.x, sz.y * 0.5, p.y), sz])
					placed.append(p)
					break

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for b in boxes:
		_append(st, b)
	var mesh := st.commit()
	if not prop_boxes.is_empty():
		var pst := SurfaceTool.new()
		pst.begin(Mesh.PRIMITIVE_TRIANGLES)
		for b in prop_boxes:
			_append(pst, b)
		mesh = pst.commit(mesh)
	mesh.surface_set_material(0, _wall_mat)
	if mesh.get_surface_count() > 1:
		mesh.surface_set_material(1, _prop_mat)

	var body := StaticBody3D.new()
	body.name = "Room_%s_%s" % [room["id"], room["label"]]
	body.collision_layer = 1
	body.collision_mask = 0
	geometry.add_child(body, true)
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = mesh
	mi.visibility_range_end = CULL
	body.add_child(mi, true)
	for b in boxes + prop_boxes:
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = b[1]
		cs.shape = shape
		cs.position = b[0]
		body.add_child(cs, true)

func _slab(parent: Node3D, slab_name: String, pos: Vector3, size: Vector3, mat: Material) -> void:
	var body := StaticBody3D.new()
	body.name = slab_name
	body.position = pos
	body.collision_mask = 0
	parent.add_child(body, true)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	body.add_child(mi, true)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs, true)

func _clear(n: Node) -> void:
	if n == null:
		return
	for c in n.get_children():
		n.remove_child(c)
		c.free()

func _marker(parent: Node, marker_name: String, pos: Vector3) -> void:
	var m := Marker3D.new()
	m.name = marker_name
	m.position = pos
	parent.add_child(m, true)

func _set_pos(root: Node, path: String, pos: Vector3) -> void:
	var n := root.get_node_or_null(path) as Node3D
	if n == null:
		push_warning("Missing node, not moved: " + path)
		return
	n.position = pos

func _own_all(n: Node, root: Node) -> void:
	for c in n.get_children():
		if c.owner == null:
			c.owner = root
		_own_all(c, root)

func _run() -> void:
	var src := load(SRC) as PackedScene
	if src == null:
		push_error("Could not load " + SRC)
		return
	var root := src.instantiate()
	var geometry := root.get_node_or_null("NavigationRegion3D/Geometry") as Node3D
	var region := root.get_node_or_null("NavigationRegion3D") as NavigationRegion3D
	var ceilings := root.get_node_or_null("Ceilings") as Node3D
	if geometry == null or region == null or ceilings == null:
		push_error("chase.tscn is missing NavigationRegion3D/Geometry or Ceilings. Nothing written.")
		root.free()
		return

	_wall_mat = StandardMaterial3D.new()
	_wall_mat.albedo_color = Color(0.2, 0.21, 0.23)
	_wall_mat.roughness = 0.88
	_prop_mat = StandardMaterial3D.new()
	_prop_mat.albedo_color = Color(0.26, 0.19, 0.13)
	_prop_mat.roughness = 0.85
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.14, 0.15, 0.17)
	floor_mat.roughness = 0.92
	var air_floor_mat := StandardMaterial3D.new()
	air_floor_mat.albedo_color = Color(0.1, 0.2, 0.14)
	air_floor_mat.roughness = 0.8
	var ceil_mat := StandardMaterial3D.new()
	ceil_mat.albedo_color = Color(0.09, 0.1, 0.12)
	ceil_mat.roughness = 0.95

	var rooms := _rooms()
	var by_id := {}
	for r in rooms:
		by_id[r["id"]] = r

	var spawns := [Vector3(-4.6, 0.05, 14.2), Vector3(-3.3, 0.05, 14.2), Vector3(-4.6, 0.05, 15.8), Vector3(-3.3, 0.05, 15.8)]
	var fuses := {
		"Fuse1": Vector3(-21.5, 0.44, -18.0), "Fuse2": Vector3(21.5, 0.44, -18.0),
		"Fuse3": Vector3(21.5, 0.44, -8.0), "Fuse4": Vector3(-21.5, 0.44, 8.0),
		"Fuse5": Vector3(-21.5, 0.44, 18.0)}
	var gen_pos := Vector3(6, 0, 4.5)
	var monster_pos := Vector3(-16, 0.05, -17)

	var patrol: Array = []
	for r in rooms:
		if r["id"] == "AIR":
			continue
		var c: Vector2 = r["c"]
		var s: Vector2 = r["s"]
		if s.x > 20.0:
			patrol.append(Vector3(c.x - 6.0, 0.05, c.y))
			patrol.append(Vector3(c.x + 6.0, 0.05, c.y))
		else:
			patrol.append(Vector3(c.x, 0.05, c.y))

	var avoid: Array = []
	for p in spawns:
		avoid.append(Vector2(p.x, p.z))
	for k in fuses:
		avoid.append(Vector2(fuses[k].x, fuses[k].z))
	avoid.append(Vector2(gen_pos.x, gen_pos.z))
	avoid.append(Vector2(monster_pos.x, monster_pos.z))
	for p in patrol:
		avoid.append(Vector2(p.x, p.z))

	# Geometry, ceilings
	_clear(geometry)
	_clear(ceilings)
	_slab(geometry, "FloorMain", Vector3(0, -0.2, 0), Vector3(48, 0.4, 40), floor_mat)
	_slab(geometry, "FloorAirlock", Vector3(18, -0.2, 21.6), Vector3(4.8, 0.4, 3.2), air_floor_mat)
	_slab(ceilings, "CeilingMain", Vector3(0, 2.45, 0), Vector3(48, 0.3, 40), ceil_mat)
	_slab(ceilings, "CeilingAirlock", Vector3(18, 2.45, 21.6), Vector3(4.8, 0.3, 3.2), ceil_mat)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	for r in rooms:
		_build_room(geometry, r, rng, avoid)
	_slab(geometry, "GeneratorBody", Vector3(gen_pos.x, 0.55, gen_pos.z), Vector3(1.8, 1.1, 0.9), _prop_mat)

	# Markers and objectives
	var sp := root.get_node_or_null("SpawnPoints")
	_clear(sp)
	for i in spawns.size():
		_marker(sp, "Spawn%d" % (i + 1), spawns[i])
	var pp := root.get_node_or_null("PatrolPoints")
	_clear(pp)
	for i in patrol.size():
		_marker(pp, "Patrol%d" % (i + 1), patrol[i])
	_set_pos(root, "MonsterSpawn", monster_pos)
	_set_pos(root, "HorrorMonster", monster_pos)
	_set_pos(root, "Generator", gen_pos)
	for k in fuses:
		_set_pos(root, "Fuses/" + k, fuses[k])
	_set_pos(root, "ExitDoor", Vector3(18, 0.975, 20.0))
	_set_pos(root, "ExitZone", Vector3(18, 0.8, 21.6))
	_set_pos(root, "DustMotes_South", Vector3(-6, 1.1, 14))
	_set_pos(root, "DustMotes_Center", Vector3(6, 1.1, -5))

	# Lights
	var lights := root.get_node_or_null("RoomLights") as Node3D
	if lights != null:
		var existing := {
			"Light_ColdStorage": "A1", "Light_NorthCorridor": "A2", "Light_Boiler": "A3",
			"Light_Maintenance": "B1", "Light_SecurityHub": "B2", "Light_EastLab": "B4",
			"Light_Medical": "C1", "Light_Generator": "C3", "Light_Entry": "D2"}
		for n in existing:
			var l := lights.get_node_or_null(n) as Node3D
			if l == null:
				push_warning("Light not found: " + n)
				continue
			var c: Vector2 = by_id[existing[n]]["c"]
			l.position = Vector3(c.x, 2.05, c.y)
		var added := {
			"Light_ServerRoom": "B3", "Light_Storage": "C2", "Light_LabB": "C4",
			"Light_Dorms": "D1", "Light_ExitHall": "D3"}
		var template := lights.get_node_or_null("Light_Maintenance") as OmniLight3D
		for n in added:
			var room: Dictionary = by_id[added[n]]
			var c: Vector2 = room["c"]
			var l: OmniLight3D
			if template != null:
				l = template.duplicate() as OmniLight3D
			else:
				l = OmniLight3D.new()
				l.light_energy = 0.28
				l.omni_range = 6.0
			l.name = n
			l.shadow_enabled = false
			l.light_color = room["col"]
			l.position = Vector3(c.x, 2.05, c.y)
			lights.add_child(l, true)

	# Fresh navigation mesh (bake it in the editor after this script runs)
	var nm := NavigationMesh.new()
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_height = 1.5
	nm.agent_radius = 0.3
	nm.agent_max_climb = 0.25
	region.navigation_mesh = nm

	_own_all(root, root)

	var known := ["WorldEnvironment", "Ceilings", "Generator", "ExitDoor", "ExitZone", "Fuses", "SpawnPoints",
		"PatrolPoints", "MonsterSpawn", "RoomLights", "DustMotes_South", "DustMotes_Center", "HorrorMonster",
		"HorrorAudio", "HorrorDirector", "NavigationRegion3D"]
	var untouched: Array = []
	for c in root.get_children():
		if not known.has(str(c.name)):
			untouched.append(str(c.name))

	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err == OK:
		err = ResourceSaver.save(packed, DST)
	root.free()
	if err != OK:
		push_error("Saving failed, error code %d" % err)
		return
	EditorInterface.get_resource_filesystem().scan()
	print("Wrote ", DST)
	if not untouched.is_empty():
		print("NOT moved, check by hand (still at old positions): ", untouched)
