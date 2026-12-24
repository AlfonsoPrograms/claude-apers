extends Node3D
## The lobby computer. Every control is a physical key pressed with a hand.
## It only shows and changes what the session (main.gd) and VoiceChat hold.
## Local origin is on the floor, and the player stands on its +Z side.

enum Page { HOST, JOIN, NAME, COLOR, MIC, SETTINGS }

const PAGE_NAMES := ["HOST", "JOIN", "NAME", "COLOR", "MIC", "SETTINGS"]
const SLIDERS := {"master": "ALL SOUND", "hands": "HAND HITS", "voices": "FRIENDS", "mic": "MY MIC", "vibration": "VIBRATION"}
const ROWS := ["1234567890", "QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM."]
const KEY := 0.058
const PITCH := 0.066
const MAX_ENTRY := 15                 # long enough for a typed address

const GREEN := Color(0.35, 1.0, 0.45)
const DIM := Color(0.2, 0.6, 0.28)
const KEYCAP := Color(0.62, 0.6, 0.53)
const KEYCAP_SIDE := Color(0.36, 0.42, 0.46)
const GO := Color(0.14, 0.46, 0.24)
const STOP := Color(0.5, 0.17, 0.14)
const CASE := Color(0.5, 0.48, 0.42)

var page := Page.HOST
var entry := ""
var name_entry := ""

var _main: Node
var _entry_is_old := true             # remembered or already tried, replaced by the first letter typed
var _rgb: Array[int] = [5, 5, 5]
var _rgb_index := 0
var _deck: Node3D                     # keyboard surface, its +Z points out of the keys
var _title: Label3D
var _big: Label3D
var _text: Label3D
var _hint: Label3D
var _swatch: MeshInstance3D
var _badges: Array[Sprite3D] = []     # ours, on the NAME page
var _swatch_mat: StandardMaterial3D
var _start: PokeButton
var _leave: PokeButton
var _keys: Dictionary = {}            # key name -> PokeButton
var _settings: Node3D                 # the slider rows, only shown on their page
var _sliders: Dictionary = {}         # setting name -> PokeSlider
var _percents: Dictionary = {}        # setting name -> Label3D
var _click: AudioStreamPlayer3D
var _sample: AudioStreamPlayer3D
var _mic_timer := 0.0

func _ready() -> void:
	_main = get_tree().get_first_node_in_group("session")
	_build_case()
	_build_screen()
	_build_keys()
	_build_settings()
	VoiceChat.mic_mute_changed.connect(func(_muted: bool) -> void: _refresh())
	if _main == null:
		_text.text = "RUN THE GAME FROM MAIN.TSCN"
		return
	entry = LanAddress.last_code()
	_rgb = _main.my_rgb.duplicate()
	_main.session_changed.connect(_on_session_changed)
	_main.people_changed.connect(_refresh)
	if _main.session == _main.Session.JOINED:
		page = Page.JOIN
	_refresh()

func _process(delta: float) -> void:
	if page != Page.MIC:
		return
	_mic_timer -= delta
	if _mic_timer <= 0.0:
		_mic_timer = 0.15
		_refresh()

# ---------------------------------------------------------------- input

func press_key(key: String) -> void:
	match key:
		"HOST", "JOIN", "NAME", "COLOR", "MIC", "SETTINGS":
			page = PAGE_NAMES.find(key) as Page
			_rgb_index = 0
			_entry_is_old = true
			name_entry = _main.my_name
		"START":
			_main.start_round()
		"LEAVE":
			_main.leave()
		"DEL":
			_delete()
		"ENTER":
			_enter()
		_:
			_type(key)
	_refresh()

func _type(key: String) -> void:
	if page == Page.HOST and key == "O":
		_main.host_online()   # does nothing if already in a session
	elif page == Page.HOST and key.is_valid_int():
		_main.choose_round(key.to_int() - 1)
	elif page == Page.JOIN and _main.session == _main.Session.OFFLINE:
		if _entry_is_old:
			entry = ""
			_entry_is_old = false
		# Letters make a code, digits make a full address. Typing one kind drops the other.
		var is_letter := key.to_upper() != key.to_lower()
		if entry != "" and is_letter != (entry[0].to_upper() != entry[0].to_lower()):
			entry = ""
		if entry.length() < (OnlinePeer.CODE_LENGTH if is_letter else MAX_ENTRY):
			entry += key
	elif page == Page.NAME:
		name_entry = _main.clean_name(("" if _entry_is_old else name_entry) + key)
		_entry_is_old = false
	elif page == Page.COLOR and key.is_valid_int():
		_rgb[_rgb_index] = key.to_int()
		_rgb_index = (_rgb_index + 1) % 3
		_main.set_my_color(_rgb)

func _delete() -> void:
	if page == Page.JOIN:
		entry = "" if _entry_is_old else entry.left(-1)
		_entry_is_old = false
	elif page == Page.NAME:
		name_entry = name_entry.left(-1)
		_entry_is_old = false
	elif page == Page.COLOR:
		_rgb_index = 0

func _enter() -> void:
	match page:
		Page.HOST:
			_main.host()   # does nothing if already hosting, starting has its own key
		Page.JOIN:
			_main.join(entry)
			_entry_is_old = true   # after a wrong code, just type the next one
		Page.NAME:
			_main.set_my_name(name_entry)
			name_entry = _main.my_name
			_entry_is_old = true
		Page.MIC:
			VoiceChat.toggle_mic_mute()

# ---------------------------------------------------------------- screen

func _on_session_changed() -> void:
	if _main.session == _main.Session.JOINING or _main.session == _main.Session.JOINED:
		page = Page.JOIN
	elif _main.session == _main.Session.HOSTING and page == Page.JOIN:
		page = Page.HOST
	_refresh()

# "GAME:  1 [CHASE]   2  DREAMCORE", the brackets mark the chosen one
func _games() -> String:
	var parts: Array[String] = []
	for i in _main.round_modes.size():
		var m: GameMode = _main.round_modes[i]
		parts.append(("%d [%s]" if m == _main.round_mode else "%d  %s ") % [i + 1, m.display_name.to_upper()])
	return "GAME:  " + "  ".join(parts)

func _refresh() -> void:
	if _main == null:
		return
	var s: int = _main.session
	var offline: bool = s == _main.Session.OFFLINE
	var hosting: bool = s == _main.Session.HOSTING
	_big.text = ""
	_text.text = _main.status.to_upper()
	_swatch.visible = page == Page.COLOR
	_settings.visible = page == Page.SETTINGS
	_show_badges(_main.account.badges if page == Page.NAME else [])
	_title.text = "PARTY APERS   %s" % PAGE_NAMES[page]
	if hosting or s == _main.Session.JOINED:
		_title.text += "   %d/%d PLAYERS" % [_main.player_count, _main.round_mode.max_players]

	match page:
		Page.HOST:
			if hosting and _main.online_code != "":
				_big.text = _main.online_code
				_hint.text = "WORKS FROM ANYWHERE\n" + _games() + "\nGREEN KEY STARTS"
			elif hosting:
				var mine := LanAddress.mine()
				_big.text = LanCode.encode(mine) if mine != "" else "NO WI-FI"
				_hint.text = ("ADDRESS %s\n" % mine if mine != "" else "") + _games() + "\nGREEN KEY STARTS"
			elif offline:
				_hint.text = "ENTER: HOST ON WI-FI   O: HOST ONLINE\n" + _games() + "\nGREEN KEY: PLAY ALONE"
				if _text.text == "":
					_text.text = "WELCOME, %s" % _main.my_name
			elif s == _main.Session.OPENING:
				_hint.text = "RED KEY CANCELS"
			else:
				_hint.text = "YOU ARE IN A FRIEND'S ROOM\nRED KEY LEAVES"
		Page.JOIN:
			if offline:
				_big.text = entry if entry.length() >= LanCode.LENGTH else entry + "_".repeat(LanCode.LENGTH - entry.length())
				_hint.text = "TYPE YOUR FRIEND'S CODE, THEN ENTER"
			elif hosting:
				_hint.text = "YOU ARE HOSTING\nRED KEY CLOSES YOUR ROOM"
			else:
				_hint.text = "RED KEY LEAVES"
		Page.NAME:
			_big.text = name_entry if name_entry != "" else "_"
			_text.text = ""
			_hint.text = "SAVED. FRIENDS SEE IT ABOVE YOUR HEAD" if name_entry == _main.my_name else "ENTER SAVES THE NAME"
			if name_entry == _main.my_name and _entry_is_old:
				_hint.text = "TYPE A NEW NAME, THEN ENTER"
			_hint.text += "\nPLAYER ID %s" % _main.account.my_id().to_upper()
		Page.COLOR:
			_big.text = "%d %d %d" % _rgb
			_text.text = "RED  GREEN  BLUE"
			_hint.text = "TYPE A NUMBER FOR %s" % ["RED", "GREEN", "BLUE"][_rgb_index]
			_swatch_mat.albedo_color = _main.rgb_to_color(_rgb)
		Page.MIC:
			_big.text = "MIC OFF" if VoiceChat.mic_muted else "MIC ON"
			var bars := clampi(roundi(VoiceChat.local_level * 10.0), 0, 10)
			_text.text = "" if VoiceChat.mic_muted else "[" + "|".repeat(bars) + ".".repeat(10 - bars) + "]"
			_hint.text = "ENTER: TURN MIC %s" % ("ON" if VoiceChat.mic_muted else "OFF")
			if offline and not VoiceChat.mic_muted:
				_hint.text += "\nTHE LEVEL MOVES ONCE YOU ARE IN A ROOM"

		Page.SETTINGS:
			_text.text = ""
			_hint.text = ""
			for key: String in SLIDERS:
				(_sliders[key] as PokeSlider).value = GameSettings.get_value(key)
				_percents[key].text = "%d" % roundi(GameSettings.get_value(key) * 100.0)

	_big.font_size = 60 if _big.text.length() > 10 else 76 if _big.text.length() > 7 else 112 if page <= Page.JOIN and _big.text.length() == 5 else 150
	_start.lit = _main.can_start_round()
	_leave.lit = not offline
	for i in PAGE_NAMES.size():
		(_keys[PAGE_NAMES[i]] as PokeButton).lit = i == page

# ---------------------------------------------------------------- construction

func _show_badges(badges: Array) -> void:
	for s in _badges:
		s.queue_free()
	_badges.clear()
	for b: String in badges:
		var texture := NameTag.badge_texture(b)
		if texture == null:
			continue
		var s := Sprite3D.new()
		s.texture = texture
		s.pixel_size = 0.0036
		s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		s.shaded = false
		s.position = Vector3(0, 0.735, -0.16)
		add_child(s)
		_badges.append(s)
	for i in _badges.size():
		_badges[i].position.x = (i - (_badges.size() - 1) * 0.5) * 0.14

func _build_case() -> void:
	# Solid parts stay well below the keys, so typing never pushes the player around.
	_box(Vector3(1.0, 0.2, 0.66), Vector3(0, 0.1, -0.05), Color(0.2, 0.22, 0.25), true)
	_box(Vector3(0.62, 0.46, 0.26), Vector3(0, 0.8, -0.3), CASE, true)
	_box(Vector3(0.2, 0.4, 0.16), Vector3(0, 0.4, -0.3), CASE * 0.8, true)

	_deck = Node3D.new()
	_deck.position = Vector3(0, 0.4, 0.06)
	_deck.rotation_degrees.x = -50.0
	add_child(_deck)
	var slab := _box(Vector3(0.98, 0.38, 0.05), Vector3(0, 0, -0.045), CASE, false)
	slab.reparent(_deck, false)

func _build_screen() -> void:
	_box(Vector3(0.56, 0.4, 0.01), Vector3(0, 0.8, -0.168), Color(0.015, 0.035, 0.02), false)
	_title = _label(Vector3(0, 0.965, -0.16), 24, DIM)
	_big = _label(Vector3(0, 0.85, -0.16), 150, GREEN)
	_text = _label(Vector3(0, 0.735, -0.16), 26, GREEN)
	_hint = _label(Vector3(0, 0.655, -0.16), 22, DIM)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.width = 520.0

	var ball := SphereMesh.new()
	ball.radius = 0.035
	ball.height = 0.07
	ball.radial_segments = 24
	ball.rings = 12
	_swatch_mat = StandardMaterial3D.new()
	_swatch_mat.roughness = 0.9
	_swatch = MeshInstance3D.new()
	_swatch.mesh = ball
	_swatch.material_override = _swatch_mat
	_swatch.position = Vector3(0.21, 0.85, -0.14)
	add_child(_swatch)

func _build_keys() -> void:
	for r in ROWS.size():
		var row: String = ROWS[r]
		for i in row.length():
			var x := (i - (row.length() - 1) * 0.5) * PITCH
			_key(row[i], row[i], Vector2(x, 0.132 - r * PITCH), Vector2(KEY, KEY), KEYCAP, 30)
	_key("DEL", "DEL", Vector2(-0.115, -0.132), Vector2(0.16, KEY), KEYCAP_SIDE, 28)
	_key("ENTER", "ENTER", Vector2(0.08, -0.132), Vector2(0.22, KEY), KEYCAP_SIDE, 28)
	for i in PAGE_NAMES.size():
		_key(PAGE_NAMES[i], PAGE_NAMES[i], Vector2(0.42, 0.135 - i * 0.054), Vector2(0.1, 0.047), KEYCAP_SIDE, 24 if PAGE_NAMES[i].length() < 7 else 18)
	_start = _key("START", "START", Vector2(-0.42, 0.062), Vector2(0.1, 0.14), GO, 28)
	_leave = _key("LEAVE", "LEAVE", Vector2(-0.42, -0.095), Vector2(0.1, 0.1), STOP, 26)

	_click = AudioStreamPlayer3D.new()
	_click.stream = SfxLib.get_sound(&"tap_wood")
	_click.volume_db = -10.0
	_deck.add_child(_click)
	_sample = AudioStreamPlayer3D.new()
	_sample.unit_size = 2.0
	_sample.volume_db = -5.0   # same as a hard slap
	_deck.add_child(_sample)

func _build_settings() -> void:
	_settings = Node3D.new()
	_settings.position = Vector3(0, 0, -0.16)
	_settings.visible = false
	add_child(_settings)
	var i := 0
	for key: String in SLIDERS:
		var y := 0.905 - i * 0.058
		var name_label := _label(Vector3(-0.26, y, -0.16), 26, GREEN)
		name_label.text = SLIDERS[key]
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_label.reparent(_settings)
		var percent := _label(Vector3(0.245, y, -0.16), 26, GREEN)
		percent.reparent(_settings)
		_percents[key] = percent
		var s := PokeSlider.new()
		s.position = Vector3(0.08, y, 0.0)
		_settings.add_child(s)
		_sliders[key] = s
		s.changed.connect(_on_slider.bind(key))
		s.released.connect(GameSettings.save)
		i += 1

func _on_slider(value: float, key: String) -> void:
	GameSettings.set_value(key, value)
	_percents[key].text = "%d" % roundi(value * 100.0)
	# Each step plays a sample at the new level: a slap for hand hits, a tick for the others
	_sample.bus = {"hands": GameSettings.HANDS_BUS, "voices": GameSettings.VOICES_BUS}.get(key, &"Master")
	_sample.stream = SfxLib.get_sound(&"tap_concrete" if key == "hands" else &"tap_wood")
	if key != "mic" and key != "vibration":
		_sample.play()

func _key(id: String, text: String, pos: Vector2, size: Vector2, color: Color, font_size: int) -> PokeButton:
	var b := PokeButton.new()
	b.text = text
	b.size = size
	b.color = color
	b.font_size = font_size
	b.position = Vector3(pos.x, pos.y, 0.0)
	_deck.add_child(b)
	b.pressed.connect(func() -> void:
		_click.pitch_scale = randf_range(1.5, 1.7)
		_click.play()
		press_key(id))
	_keys[id] = b
	return b

func _label(pos: Vector3, font_size: int, color: Color) -> Label3D:
	var l := Label3D.new()
	l.font_size = font_size
	l.outline_size = 0
	l.pixel_size = 0.001
	l.shaded = false
	l.modulate = color
	l.position = pos
	add_child(l)
	return l

func _box(size: Vector3, pos: Vector3, color: Color, solid: bool) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	if solid:
		var body := StaticBody3D.new()
		body.set_meta("surface", "metal")
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		body.add_child(cs)
		mi.add_child(body)
	return mi
