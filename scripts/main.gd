extends Node3D
## Permanent shell: local rig, session (same Wi-Fi or online), and which mode everyone is in.
## The host decides the mode. Clients load it first and confirm, then the host loads it,
## so the monster and other synced nodes already exist on every client when the host starts sending.

signal session_changed
signal people_changed            # someone's name or badges
signal admin_message(text: String)   # what became of the last thing done in the admin panel

enum Session { OFFLINE, JOINING, JOINED, HOSTING, OPENING }   # OPENING: waiting for an online code

const AVATAR := preload("res://scenes/PlayerAvatar.tscn")
const RIG := preload("res://scenes/PlayerRig.tscn")
const JOIN_TIMEOUT := 8.0
const REFUSE_DELAY := 0.5        # lets the reason arrive before the connection closes
const LOAD_TIMEOUT := 15.0
const HEAD_POSE_TIMEOUT := 10.0
const HEADSET_AUDIO := "Oculus Virtual Audio Device"
const MAX_NAME := 12
const TICKET_TRIES := 3
const TICKET_WAIT := 3.0

@export var lobby_mode: GameMode
@export var round_modes: Array[GameMode] = []   # the games the lobby computer offers, in order
@export var port := 7777   # UDP
@export var online_url := ""   # address of the code server (server/online), for example wss://name.workers.dev

@onready var players: Node3D = $Players
@onready var level_mount: Node3D = $Level

var round_mode: GameMode         # the game the next round will be
var session := Session.OFFLINE
var status := ""                 # one line shown on the lobby panel
var player_count := 1
var my_rgb: Array[int] = [5, 5, 5]   # 0 to 9 each, chosen at the lobby computer

var my_name := ""
var account: PlayerAccount
var _room := ""                   # name of this session, tickets only work inside it
var _salt := ""                   # the random part of it, chosen by the host
var _typed_code := ""             # the online code we joined with
var _people: Dictionary = {}      # peer id -> {name, ticket, id, badges}. id and badges only once the server confirmed them

var _slots: Dictionary = {1: 0}   # peer id -> spawn point index
var _colors: Dictionary = {}      # peer id -> Color, other players only
var _pending: Dictionary = {}     # peers that have not confirmed the current load
var _epoch := 0                   # changes whenever the session or the mode changes
var _changing := false
var _join_attempt := 0
var online_code := ""            # the code friends type while we host online
var _online: OnlinePeer           # the online connection in use or being opened
var _waiting_avatar: Node         # our offline avatar while a connection is being made

func _ready() -> void:
	add_to_group("session")
	round_mode = round_modes[0]
	_load_color()
	_load_name()
	account = PlayerAccount.new()
	account.url = online_url.replace("wss://", "https://").replace("ws://", "http://")
	add_child(account)
	account.changed.connect(people_changed.emit)
	account.get_ticket()              # tells us our own badges
	GameSettings.load_saved()
	var spawner := MultiplayerSpawner.new()
	spawner.name = "Spawner"
	add_child(spawner)
	spawner.spawn_path = ^"../Players"
	spawner.add_spawnable_scene(AVATAR.resource_path)

	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	var in_headset := xr != null and xr.is_initialized()
	if in_headset:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().use_xr = true
		_match_refresh_rate(xr)
		_use_headset_audio()
		xr.session_focussed.connect(_use_headset_audio)   # again after the link to the PC dropped
		xr.refresh_rate_changed.connect(func(_rate: float = 0.0) -> void: _match_refresh_rate(xr))
	else:
		print("OpenXR not initialized")

	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	ModeManager.mode_finished.connect(_on_mode_finished)
	ModeManager.mount = level_mount

	# One rig for the whole run, so hosting and joining never replace the player's camera.
	var rig := RIG.instantiate() as PlayerRig
	add_child(rig)
	rig.add_child(HandFeedback.new())
	add_child(AdminPanel.new())
	_spawn_avatar(1)

	ModeManager.fade_to(1.0, 0.0)
	ModeManager.cover()
	if in_headset:
		await _wait_for_head_pose(rig)
	if ModeManager.current == null:
		ModeManager.start_mode(lobby_mode, 0)

# Teleporting before the headset reports a position would drop the player by their real height.
func _wait_for_head_pose(rig: PlayerRig) -> void:
	var deadline := Time.get_ticks_msec() + int(HEAD_POSE_TIMEOUT * 1000.0)
	while rig.camera.position.is_zero_approx() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame

# Windows sends sound to its default device, which can be anything that is plugged in, even a gamepad.
# Quest Link has its own speakers and microphone, so those are chosen by name. Other headsets keep the default.
func _use_headset_audio() -> void:
	var speakers := _headset_device(AudioServer.get_output_device_list())
	if speakers != "" and AudioServer.output_device != speakers:
		AudioServer.output_device = speakers
	var microphone := _headset_device(AudioServer.get_input_device_list())
	if microphone != "" and AudioServer.input_device != microphone:
		AudioServer.input_device = microphone
	print("Headset speakers: %s, microphone: %s" % [speakers if speakers != "" else "Windows default", microphone if microphone != "" else "Windows default"])

static func _headset_device(devices: PackedStringArray) -> String:
	for device in devices:
		if device.contains(HEADSET_AUDIO):
			return device
	return ""

func _match_refresh_rate(xr: OpenXRInterface) -> void:
	_apply_rate(xr.get_display_refresh_rate())

func _apply_rate(rate: float) -> void:
	if rate > 0.0:
		Engine.physics_ticks_per_second = int(rate)

# Desktop shortcuts for the lobby computer.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_H:
			host()
		elif event.keycode == KEY_J:
			var last := LanAddress.last_code()
			join(last if last != "" else "127.0.0.1")
		elif event.keycode == KEY_ENTER:
			start_round()

# ---------------------------------------------------------------- lobby actions

func in_lobby() -> bool:
	return ModeManager.current == lobby_mode and not _changing

func can_start_round() -> bool:
	return in_lobby() and (session == Session.OFFLINE or session == Session.HOSTING)

func host() -> void:
	if session != Session.OFFLINE or not in_lobby():
		return
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, round_mode.max_players - 1)
	if err != OK:
		_set_status("Could not host. Is another copy already hosting on this device?")
		return
	_start_hosting(peer)

func host_online() -> void:
	if session != Session.OFFLINE or not in_lobby():
		return
	if online_url == "":
		_set_status("Online play is not set up yet.")
		return
	var peer := OnlinePeer.new()
	if peer.host(online_url) != OK:
		_set_status("Could not reach the online server.")
		return
	_online = peer
	session = Session.OPENING
	_set_status("Getting a code...")
	var deadline := Time.get_ticks_msec() + int(JOIN_TIMEOUT * 1000.0)
	while _online == peer and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING and Time.get_ticks_msec() < deadline:
		peer.poll()
		await get_tree().process_frame
	if _online != peer:
		return   # cancelled
	if peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		_end_session(peer.problem if peer.problem != "" else "Could not reach the online server.")
		return
	online_code = peer.code
	_start_hosting(peer)

func _start_hosting(peer: MultiplayerPeer) -> void:
	_clear_avatars()
	multiplayer.multiplayer_peer = peer
	session = Session.HOSTING
	_slots = {1: 0}
	_salt = PlayerAccount.random_salt()
	_room = PlayerAccount.room_name(online_code, _salt)
	_spawn_avatar(1)
	_introduce()
	_set_status("Your code. Give it to your friends.")

# typed: a 4-letter Wi-Fi code, a 5-letter online code or a full address
func join(typed: String) -> void:
	if session != Session.OFFLINE or not in_lobby():
		return
	if typed.length() == OnlinePeer.CODE_LENGTH and LanCode.uses_code_letters(typed):
		_join_online(typed)
		return
	var address := LanAddress.resolve(typed)
	if address == "":
		if LanAddress.mine() == "":
			_set_status("No network. Connect to Wi-Fi first.")
		else:
			_set_status("That is not a real code. Check the letters.")
		return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(address, port) != OK:
		_set_status("Could not start connecting.")
		return
	LanAddress.remember(address)
	_start_joining(peer)

func _join_online(code: String) -> void:
	if online_url == "":
		_set_status("Online play is not set up yet.")
		return
	var peer := OnlinePeer.new()
	if peer.join(online_url, code) != OK:
		_set_status("Could not reach the online server.")
		return
	_online = peer
	_typed_code = code
	_start_joining(peer)

func _start_joining(peer: MultiplayerPeer) -> void:
	session = Session.JOINING
	# Keeps our hands visible, but outside Players so the spawner doesn't treat it as networked.
	_waiting_avatar = players.get_node("1")
	players.remove_child(_waiting_avatar)
	add_child(_waiting_avatar)
	multiplayer.multiplayer_peer = peer
	_set_status("Connecting...")
	_join_attempt += 1
	var attempt := _join_attempt
	await get_tree().create_timer(JOIN_TIMEOUT).timeout
	if session == Session.JOINING and attempt == _join_attempt:
		_on_connection_failed()

func leave() -> void:
	if session != Session.OFFLINE:
		_end_session("You left the session.")

func choose_round(index: int) -> void:
	if can_start_round() and index >= 0 and index < round_modes.size():
		round_mode = round_modes[index]
		session_changed.emit()

func start_round() -> void:
	if can_start_round():
		_change_mode(round_mode, "")

# ---------------------------------------------------------------- connection events

func _on_peer_connected(id: int) -> void:
	if session != Session.HOSTING:
		return
	if not in_lobby():
		_refuse(id)   # a late joiner would miss the fuses, doors and downed players
		return
	var slot := 0
	while _slots.values().has(slot):
		slot += 1
	_slots[id] = slot
	_spawn_avatar(id)
	_welcome.rpc_id(id, slot, _salt)
	_player_color.rpc_id(id, 1, color_of(1))
	for other: int in _colors:
		_player_color.rpc_id(id, other, _colors[other])
	for other: int in _people:
		_player_info.rpc_id(id, other, _people[other].name, _people[other].ticket)
	_share_player_count()

# refuse_new_connections is not used: it leaves the other side believing it is connected.
func _refuse(id: int) -> void:
	_refused.rpc_id(id, "A round is running. Try again when it ends.")
	var peer := multiplayer.multiplayer_peer
	await get_tree().create_timer(REFUSE_DELAY).timeout
	if peer == multiplayer.multiplayer_peer and multiplayer.get_peers().has(id):
		peer.disconnect_peer(id)

func _on_peer_disconnected(id: int) -> void:
	if session != Session.HOSTING:
		return
	_pending.erase(id)
	_slots.erase(id)
	_colors.erase(id)
	_people.erase(id)
	var avatar := players.get_node_or_null(str(id))
	if avatar != null:
		avatar.queue_free()
	_share_player_count()

func _on_connected_to_server() -> void:
	_clear_avatars()   # the host spawns ours under our network id, then sends _welcome

func _on_connection_failed() -> void:
	if _online != null:
		_end_session.call_deferred(_online.problem if _online.problem != "" else "Could not reach the online server.")
	else:
		_end_session.call_deferred("Could not join. Same Wi-Fi? Is your friend hosting?")

func _on_server_disconnected() -> void:
	if _online != null and _online.problem != "":
		_end_session.call_deferred(_online.problem)
	else:
		_end_session.call_deferred("The online connection was lost." if session == Session.HOSTING else "The connection to the host was lost.")

func _end_session(message: String) -> void:
	if session == Session.OFFLINE:
		return
	var old_peer := multiplayer.multiplayer_peer
	session = Session.OFFLINE
	_epoch += 1
	_changing = false
	_pending.clear()
	_slots = {1: 0}
	_colors.clear()
	_people.clear()
	_room = ""
	_typed_code = ""
	player_count = 1
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if old_peer != null:
		old_peer.close()
	if _online != null and _online != old_peer:
		_online.close()   # was still getting a code
	_online = null
	online_code = ""
	_clear_avatars()
	_spawn_avatar(1)
	_set_status(message)
	if ModeManager.current != lobby_mode or ModeManager.is_busy():
		ModeManager.start_mode(lobby_mode, 0)

@rpc("authority", "call_remote", "reliable")
func _refused(reason: String) -> void:
	_end_session.call_deferred(reason)

@rpc("authority", "call_remote", "reliable")
func _welcome(slot: int, salt: String) -> void:
	if session != Session.JOINING:
		return
	session = Session.JOINED
	_set_status("Connected. Waiting for the host to start.")
	_submit_color.rpc_id(1, color_of(multiplayer.get_unique_id()))
	_room = PlayerAccount.room_name(_typed_code, salt)
	_introduce()
	ModeManager.move_to_spawn(slot)

func _share_player_count() -> void:
	_set_player_count(_slots.size())
	_set_player_count.rpc(_slots.size())

@rpc("authority", "call_remote", "reliable")
func _set_player_count(count: int) -> void:
	player_count = count
	session_changed.emit()

func _set_status(text: String) -> void:
	status = text
	session_changed.emit()

# ---------------------------------------------------------------- mode changes, decided by the host

func _on_mode_finished(mode: GameMode, result: StringName) -> void:
	if session == Session.JOINED or mode != round_mode:
		return   # clients stay black until the host moves everyone
	_change_mode(lobby_mode, mode.win_text if result == &"won" else "It got you. Try again?")

func _change_mode(mode: GameMode, message: String) -> void:
	if _changing:
		return
	_changing = true
	_epoch += 1
	var epoch := _epoch
	_pending.clear()
	for id: int in _slots:
		if id != 1:
			_pending[id] = true
	if not _pending.is_empty():
		_load_mode_on_client.rpc(mode.id, epoch, _slots, message)
	status = message

	await ModeManager.cover()
	var deadline := Time.get_ticks_msec() + int(LOAD_TIMEOUT * 1000.0)
	while epoch == _epoch and not _pending.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if epoch != _epoch:
		return
	for id: int in _pending.keys():
		push_warning("Peer %d did not load '%s' in time, disconnecting it." % [id, mode.id])
		multiplayer.multiplayer_peer.disconnect_peer(id)
	_pending.clear()

	if not await ModeManager.load_mode(mode, _slots.get(1, 0)) or epoch != _epoch:
		return
	if not multiplayer.get_peers().is_empty():
		_reveal_on_client.rpc(epoch)
	_changing = false
	session_changed.emit()
	ModeManager.reveal()

@rpc("authority", "call_remote", "reliable")
func _load_mode_on_client(mode_id: StringName, epoch: int, slots: Dictionary, message: String) -> void:
	if session != Session.JOINED:
		return
	var mode := lobby_mode
	for m in round_modes:
		if m.id == mode_id:
			mode = m
	_epoch = epoch
	status = message if message != "" else status
	if not await ModeManager.load_mode(mode, slots.get(multiplayer.get_unique_id(), 0)):
		return
	if epoch == _epoch and session == Session.JOINED:
		_client_loaded_mode.rpc_id(1, epoch)

@rpc("any_peer", "call_remote", "reliable")
func _client_loaded_mode(epoch: int) -> void:
	if session == Session.HOSTING and epoch == _epoch:
		_pending.erase(multiplayer.get_remote_sender_id())

@rpc("authority", "call_remote", "reliable")
func _reveal_on_client(epoch: int) -> void:
	if epoch == _epoch:
		ModeManager.reveal()

# ---------------------------------------------------------------- colors

static func rgb_to_color(rgb: Array[int]) -> Color:
	# Never fully black, or a player would vanish in the dark
	return Color(0.08 + rgb[0] * 0.1, 0.08 + rgb[1] * 0.1, 0.08 + rgb[2] * 0.1)

func color_of(id: int) -> Color:
	if session == Session.OFFLINE or session == Session.JOINING or id == multiplayer.get_unique_id():
		return rgb_to_color(my_rgb)
	return _colors.get(id, Color(0.55, 0.55, 0.55))

func set_my_color(rgb: Array[int]) -> void:
	my_rgb = rgb.duplicate()
	PlayerPrefs.write("rgb", my_rgb)
	var me := multiplayer.get_unique_id()
	_paint(me)
	if session == Session.HOSTING:
		_player_color.rpc(1, color_of(1))
	elif session == Session.JOINED:
		_submit_color.rpc_id(1, color_of(me))

func _load_color() -> void:
	var saved: Variant = PlayerPrefs.read("rgb", [])
	for i in 3:
		var valid: bool = saved is Array and saved.size() == 3 and saved[i] is int
		my_rgb[i] = clampi(saved[i], 0, 9) if valid else randi_range(1, 9)

func _paint(id: int) -> void:
	var avatar := players.get_node_or_null(str(id))
	if avatar != null:
		avatar.set_fur(color_of(id))

@rpc("any_peer", "call_remote", "reliable")
func _submit_color(color: Color) -> void:
	var id := multiplayer.get_remote_sender_id()
	if session != Session.HOSTING or not _slots.has(id):
		return
	_colors[id] = color.clamp(Color(0.08, 0.08, 0.08), Color(1.0, 1.0, 1.0))
	_paint(id)
	_player_color.rpc(id, _colors[id])

@rpc("authority", "call_remote", "reliable")
func _player_color(id: int, color: Color) -> void:
	_colors[id] = color
	_paint(id)

# ---------------------------------------------------------------- names and badges

static func clean_name(text: String) -> String:
	var out := ""
	for c in text.to_upper().left(MAX_NAME * 2):
		if c >= "A" and c <= "Z" or c >= "0" and c <= "9" or c == ".":
			out += c
	return out.left(MAX_NAME)

func _load_name() -> void:
	var saved: Variant = PlayerPrefs.read("name", "")
	my_name = clean_name(saved) if saved is String else ""
	if my_name == "":
		my_name = "APE%04d" % randi_range(0, 9999)
		PlayerPrefs.write("name", my_name)

func set_my_name(text: String) -> void:
	if clean_name(text) == "":
		return
	my_name = clean_name(text)
	PlayerPrefs.write("name", my_name)
	var me := multiplayer.get_unique_id()
	if _people.has(me):
		_tell_everyone(_people[me].ticket)
	people_changed.emit()

func name_of(id: int) -> String:
	return my_name if _is_me(id) else str(_people.get(id, {}).get("name", ""))

func badges_of(id: int) -> Array[String]:
	var none: Array[String] = []
	return account.badges if _is_me(id) else _people.get(id, {}).get("badges", none)

func _is_me(id: int) -> bool:
	return session == Session.OFFLINE or session == Session.JOINING or session == Session.OPENING or id == multiplayer.get_unique_id()

# Everyone in this session, the host first
func peers_here() -> Array[int]:
	var out: Array[int] = []
	for a in players.get_children():
		if not a.is_queued_for_deletion():
			out.append(String(a.name).to_int())
	out.sort()
	return out

# The name goes out at once, the proof of who we are follows when the server has answered.
func _introduce() -> void:
	var room := _room
	_tell_everyone("")
	for i in TICKET_TRIES:
		var ticket := await account.get_ticket(room, multiplayer.get_unique_id())
		if room != _room:
			return
		if ticket != "":
			_tell_everyone(ticket)
			return
		await get_tree().create_timer(TICKET_WAIT).timeout
		if room != _room:
			return

func _tell_everyone(ticket: String) -> void:
	if session == Session.HOSTING:
		_learn(1, my_name, ticket)
		_player_info.rpc(1, my_name, ticket)
	elif session == Session.JOINED:
		_learn(multiplayer.get_unique_id(), my_name, ticket)
		_submit_info.rpc_id(1, my_name, ticket)

@rpc("any_peer", "call_remote", "reliable")
func _submit_info(player_name: String, ticket: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	if session != Session.HOSTING or not _slots.has(id):
		return
	_learn(id, player_name, ticket)
	_player_info.rpc(id, _people[id].name, _people[id].ticket)

@rpc("authority", "call_remote", "reliable")
func _player_info(id: int, player_name: String, ticket: String) -> void:
	if id != multiplayer.get_unique_id():
		_learn(id, player_name, ticket)

func _learn(id: int, player_name: String, ticket: String) -> void:
	var known: Dictionary = _people.get(id, {})
	var same: bool = ticket != "" and known.get("ticket", "") == ticket
	var none: Array[String] = []
	_people[id] = {"name": clean_name(player_name), "ticket": ticket.left(200),
			"id": known.id if same else "", "badges": known.badges if same else none}
	_show_person(id)
	if not same and ticket != "" and not _is_me(id):
		_look_up(id)

# Every device asks the server itself, so no player, not even the host, can hand out fake badges.
func _look_up(id: int) -> void:
	var room := _room
	var ticket: String = _people[id].ticket
	var found := {}
	for i in TICKET_TRIES:
		found = await account.check(ticket, room, id)
		if room != _room or _people.get(id, {}).get("ticket", "") != ticket:
			return
		if not found.is_empty():
			break
		await get_tree().create_timer(TICKET_WAIT).timeout
		if room != _room or _people.get(id, {}).get("ticket", "") != ticket:
			return
	if found.is_empty():
		return
	_people[id].id = found.id
	_people[id].badges = found.badges
	_show_person(id)

func _show_person(id: int) -> void:
	var avatar := players.get_node_or_null(str(id))
	if avatar != null:
		avatar.set_tag(name_of(id), badges_of(id))
	people_changed.emit()

# ---------------------------------------------------------------- admin panel, for the owner only

# The account id of a player, "" while the server has not confirmed them
func account_of(id: int) -> String:
	return account.id if _is_me(id) else str(_people.get(id, {}).get("id", ""))

func give_badge(id: int, badge: String, on: bool) -> void:
	var player := account_of(id)
	var who := name_of(id)
	if player == "":
		admin_message.emit("%s HAS NO INTERNET ID YET" % who)
		return
	if not await account.give(player, badge, on):
		admin_message.emit("THE SERVER DID NOT ANSWER. TRY AGAIN")
		return
	admin_message.emit(("%s NOW HAS THE %s BADGE" if on else "%s LOST THE %s BADGE") % [who, badge.to_upper()])
	if session == Session.JOINED:
		_ask_badges_again.rpc_id(1, id)
	else:
		_ask_badges_again(id)

@rpc("any_peer", "call_remote", "reliable")
func _ask_badges_again(id: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if session == Session.JOINED or sender != 0 and not badges_of(sender).has(PlayerAccount.OWNER):
		return
	if session == Session.HOSTING:
		_badges_changed.rpc(id)
	_badges_changed(id)

@rpc("authority", "call_remote", "reliable")
func _badges_changed(id: int) -> void:
	if _is_me(id):
		account.get_ticket()
	elif _people.has(id) and _people[id].ticket != "":
		_look_up(id)

# [{id, label}] for what can happen right now. A mode adds its own with get_admin_events().
func admin_events() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if in_lobby():
		for m in round_modes:
			out.append({"id": "play:" + m.id, "label": "PLAY " + m.display_name.to_upper()})
	elif ModeManager.current != lobby_mode:
		var mode := ModeManager.get_mode_node()
		if mode != null and mode.has_method("get_admin_events"):
			out.append_array(mode.get_admin_events())
		out.append({"id": "end", "label": "END ROUND"})
	return out

func run_admin_event(event: String) -> void:
	if not account.is_owner():
		return
	if session == Session.JOINED:
		_request_admin_event.rpc_id(1, event)
	else:
		admin_message.emit(_do_admin_event(event))

@rpc("any_peer", "call_remote", "reliable")
func _request_admin_event(event: String) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if session == Session.HOSTING and badges_of(sender).has(PlayerAccount.OWNER):
		_admin_result.rpc_id(sender, _do_admin_event(event))

@rpc("authority", "call_remote", "reliable")
func _admin_result(text: String) -> void:
	admin_message.emit(text)

func _do_admin_event(event: String) -> String:
	if not admin_events().any(func(e: Dictionary) -> bool: return e.id == event) or _changing:
		return "NOT RIGHT NOW"
	if event.begins_with("play:"):
		for i in round_modes.size():
			if "play:" + round_modes[i].id == event:
				choose_round(i)
				start_round()
		return "STARTING"
	var mode := ModeManager.get_mode_node()
	if event == "end":
		mode.monster.stop_syncing()
		_change_mode(lobby_mode, "The round was ended.")
		return "ENDING THE ROUND"
	return mode.run_admin_event(event)

# ---------------------------------------------------------------- avatars

func _spawn_avatar(id: int) -> void:
	var a := AVATAR.instantiate()
	a.name = str(id)   # the avatar reads its authority from its name
	players.add_child(a, true)

func _clear_avatars() -> void:
	if is_instance_valid(_waiting_avatar):
		_waiting_avatar.queue_free()
	_waiting_avatar = null
	for a in players.get_children():
		players.remove_child(a)
		a.queue_free()
