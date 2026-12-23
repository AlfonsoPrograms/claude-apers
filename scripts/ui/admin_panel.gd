class_name AdminPanel
extends Node3D
## The owner's panel. Works in the lobby and in every game mode.
## The Y button on the left controller (P on desktop) puts it in the air in front of you, and takes it away.
## Showing it needs the owner badge from the server, and so does everything it does.

enum Tab { PLAYERS, EVENTS }

const SIZE := Vector2(0.56, 0.46)
const DISTANCE := 0.42               # from the eyes
const DROP := 0.04                   # below the eyes
const CLOSE_DISTANCE := 2.5          # walking away closes it
const SIDES: Array[float] = [0.0, 60.0, -60.0, 100.0, -100.0, 180.0]   # degrees
const ROWS := 6
const EVENT_BUTTONS := 8
const BADGE := "og"
const TAG_SCALE := 0.42
const TAG_WIDTH := 0.38

const BACK := Color(0.07, 0.07, 0.1)
const EDGE := Color(0.8, 0.6, 0.2)
const PLAIN := Color(0.22, 0.24, 0.32)
const GIVE := Color(0.72, 0.5, 0.08)
const TAKE := Color(0.42, 0.13, 0.13)
const GO := Color(0.13, 0.36, 0.5)

var tab := Tab.PLAYERS

var _main: Node
var _rig: PlayerRig
var _tabs: Array[PokeButton] = []
var _rows: Array[Dictionary] = []    # {root, label, give, take, badges, peer}
var _give_all: PokeButton
var _events: Array[PokeButton] = []
var _event_ids: Array[String] = []
var _pages: Array[Node3D] = []
var _note: Label3D
var _busy := false

func _ready() -> void:
	_main = get_tree().get_first_node_in_group("session")
	hide()
	_build()
	_main.people_changed.connect(_refresh)
	_main.session_changed.connect(_refresh)
	ModeManager.mode_started.connect(func(_mode: GameMode) -> void: close())
	_main.admin_message.connect(func(text: String) -> void: _note.text = text)

func _process(_delta: float) -> void:
	if _rig == null or not is_instance_valid(_rig):
		_rig = get_tree().get_first_node_in_group("player_rig") as PlayerRig
		if _rig == null:
			return
		_rig.left_hand.button_pressed.connect(func(action: String) -> void:
			if action == "by_button":
				toggle())
	if visible and _rig.camera.global_position.distance_to(global_position) > CLOSE_DISTANCE:
		close()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_P:
		toggle()

func toggle() -> void:
	if visible:
		close()
	elif _main.account.is_owner() and not ModeManager.is_busy():
		_open()

func close() -> void:
	hide()

func _open() -> void:
	var forward := -_rig.camera.global_basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.01:
		forward = _rig.camera.global_basis.y   # looking straight down
		forward.y = 0.0
	forward = forward.normalized()
	for turn: float in SIDES:        # beside us when something is in the way, like the lobby computer
		if _place(forward.rotated(Vector3.UP, deg_to_rad(turn))):
			break
		if turn == SIDES[-1]:
			_place(forward)
	_note.text = ""
	show()
	_refresh()

# Returns false when it would be stuck in something there.
func _place(direction: Vector3) -> bool:
	global_position = _rig.camera.global_position + direction * DISTANCE + Vector3.DOWN * DROP
	look_at(_rig.camera.global_position, Vector3.UP, true)   # its front (+Z) faces us
	var box := BoxShape3D.new()
	box.size = Vector3(SIZE.x, SIZE.y, 0.08)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform = global_transform
	query.collision_mask = 1
	query.exclude = [_rig.get_rid()]
	if not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
		return false
	# Keys have no collision, and a push on the panel must not press one behind it
	for b: PokeButton in get_tree().get_nodes_in_group("poke_buttons"):
		var p := to_local(b.global_position)
		if not is_ancestor_of(b) and b.is_visible_in_tree() and absf(p.x) < SIZE.x * 0.5 + 0.1 and absf(p.y) < SIZE.y * 0.5 + 0.1 and absf(p.z) < 0.35:
			return false
	return true

# ---------------------------------------------------------------- content

func _refresh() -> void:
	if not visible:
		return
	for i in _tabs.size():
		_tabs[i].lit = i == tab
		_pages[i].visible = i == tab
	var peers: Array[int] = _main.peers_here()
	for i in ROWS:
		var row := _rows[i]
		row.root.visible = i < peers.size()
		if i >= peers.size():
			continue
		var id := peers[i]
		var badges: Array[String] = _main.badges_of(id)
		row.peer = id
		row.tag.show_player(_main.name_of(id), badges)
		var fit := minf(TAG_SCALE, TAG_WIDTH / maxf(row.tag.width, 0.01))
		row.tag.scale = Vector3.ONE * fit
		row.tag.position.x = -0.26 + row.tag.width * fit * 0.5   # left aligned
		row.give.visible = not badges.has(BADGE)
		row.take.visible = badges.has(BADGE)
	var events: Array[Dictionary] = _main.admin_events()
	_event_ids.clear()
	for i in EVENT_BUTTONS:
		_events[i].visible = i < events.size()
		if i < events.size():
			_events[i].text = events[i].label
			_event_ids.append(events[i].id)

func _give(row: Dictionary, on: bool) -> void:
	await _change([row.peer], on)

func _change(peers: Array, on: bool) -> void:
	if _busy:
		return
	_busy = true
	_note.text = "ASKING THE SERVER..."
	for id: int in peers:
		await _main.give_badge(id, BADGE, on)
	_busy = false

func _on_give_all() -> void:
	var missing: Array = _main.peers_here().filter(func(id: int) -> bool: return not _main.badges_of(id).has(BADGE))
	if missing.is_empty():
		_note.text = "EVERYONE HAS IT ALREADY"
	else:
		_change(missing, true)

func _on_event(i: int) -> void:
	if i < _event_ids.size():
		_note.text = "..."
		_main.run_admin_event(_event_ids[i])

# ---------------------------------------------------------------- construction

func _build() -> void:
	_plate(SIZE + Vector2(0.02, 0.02), -0.034, EDGE)
	_plate(SIZE, -0.028, BACK)
	for i in 2:
		_tabs.append(_button(self, ["PLAYERS", "EVENTS"][i], Vector2(-0.17 + i * 0.16, 0.19), Vector2(0.15, 0.05), PLAIN, 28, func() -> void:
			tab = i as Tab
			_note.text = ""
			_refresh()))
		var page := Node3D.new()
		add_child(page)
		_pages.append(page)
	_button(self, "CLOSE", Vector2(0.2, 0.19), Vector2(0.12, 0.05), TAKE, 26, close)
	_note = Label3D.new()
	_note.font_size = 24
	_note.outline_size = 0
	_note.pixel_size = 0.001
	_note.shaded = false
	_note.modulate = Color(1.0, 0.85, 0.45)
	_note.position = Vector3(0, -0.205, -0.02)
	add_child(_note)

	for i in ROWS:
		var root := Node3D.new()
		root.position.y = 0.125 - i * 0.047
		_pages[0].add_child(root)
		var tag := NameTag.new()
		root.add_child(tag)
		tag.position.z = -0.018
		var row := {"root": root, "tag": tag, "peer": 0}
		row.give = _button(root, "GIVE OG", Vector2(0.2, 0), Vector2(0.12, 0.04), GIVE, 24, func() -> void: _give(row, true))
		row.take = _button(root, "TAKE OG", Vector2(0.2, 0), Vector2(0.12, 0.04), TAKE, 24, func() -> void: _give(row, false))
		_rows.append(row)
	_give_all = _button(_pages[0], "GIVE OG TO EVERYONE HERE", Vector2(0, -0.165), Vector2(0.36, 0.04), GIVE, 24, _on_give_all)
	for i in EVENT_BUTTONS:
		_events.append(_button(_pages[1], "", Vector2(-0.13 + (i % 2) * 0.26, 0.115 - (i / 2) * 0.072), Vector2(0.24, 0.056), GO, 26, _on_event.bind(i)))

func _plate(size: Vector2, z: float, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(size.x, size.y, 0.006)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.z = z
	add_child(mi)

func _button(parent: Node, text: String, at: Vector2, size: Vector2, color: Color, font_size: int, action: Callable) -> PokeButton:
	var b := PokeButton.new()
	b.text = text
	b.size = size
	b.color = color
	b.font_size = font_size
	b.position = Vector3(at.x, at.y, 0.0)
	parent.add_child(b)
	b.lit = true                     # readable in the dark
	b.pressed.connect(action)
	return b
