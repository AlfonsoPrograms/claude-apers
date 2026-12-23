extends Node3D
## Dreamcore: press five smiles on endless hills to wake up. Be inside a house when it gets dark.
## The host runs the clock and announces each change. Every device counts down and lights the world by itself.

signal finished(result: StringName)

enum Phase { DAY, DUSK, NIGHT, DAWN, WON, LOST }

const BUTTON_COUNT := 5
const DAY_LENGTH := 180.0            # each pressed button makes days shorter and nights longer
const DAY_LESS := 20.0
const DUSK_LENGTH := 40.0
const DUSK_LESS := 5.0
const NIGHT_LENGTH := 75.0
const NIGHT_MORE := 20.0
const DAWN_LENGTH := 20.0
const WIN_DELAY := 6.0
const LOSE_DELAY := 1.5
const SLEEP_DELAY := 1.25            # its face, before the dark
const PRESS_REACH := 3.5
const HEARTBEAT_FROM := 45.0

@onready var ground: DreamGround = $Ground
@onready var monster: DreamMonster = $Monster
@onready var cycle: DreamCycle = $Cycle
@onready var audio: DreamAudio = $Audio
@onready var _sleep_note: Label3D = $SleepRoom/Note

var phase: Phase = Phase.DAY
var pressed_count := 0
var time_left := DAY_LENGTH
var asleep: Array[int] = []          # caught tonight, waiting for dawn
var houses: Array[DreamHouse] = []
var buttons: Array[DreamButton] = []

var _phase_length := DAY_LENGTH
var _mood := 0.0
var _end_timer := -1.0
var _sleep_timer := -1.0
var _local_asleep := false
var _caught_at := Vector3.ZERO
var _camera: Camera3D
var _night := -1.0
var _slot := 0                       # our own number among the players
var _scare: DreamScare
var _admin_visit := DreamMonster.Visit.NONE   # asked for in the admin panel, waits for the dark

func _ready() -> void:
	_slot = ModeManager.get_slot() % 4
	for h in $Houses.get_children():
		houses.append(h as DreamHouse)
	for b in $Buttons.get_children():
		buttons.append(b as DreamButton)
	for i in buttons.size():
		buttons[i].poked.connect(func() -> void: _press.rpc_id(1, i))
		buttons[i].sing(audio.get_stream(&"song"))
	monster.configure(ground, houses, _gather_targets, _unpressed)
	monster.caught.connect(_on_caught)
	monster.broke_in.connect(func(house: int, window: int) -> void: _broke_in.rpc(house, window))
	monster.escape_over.connect(func() -> void: _show_beacons.rpc(false))
	monster.made_sound.connect(func(slot: StringName, at: Vector3) -> void: _sound.rpc(slot, at))
	monster.footstep.connect(func(at: Vector3) -> void: audio.play_at(&"step", at, 0.0, randf_range(0.85, 1.1), 60.0))
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	audio.start_ambience()
	_update_world()

# The mode manager calls these spots by number: first the start, then the sleep room, then the houses.
func get_spawn_points() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for s in $SpawnPoints.get_children():
		out.append(s as Node3D)
	for i in 4:
		out.append($SleepRoom.get_node("Sleep%d" % i) as Node3D)
	for h in houses:
		out.append(h.wake_point)
	return out

# ---------------------------------------------------------------- clock

func _process(delta: float) -> void:
	time_left = maxf(time_left - delta, 0.0)
	_mood = move_toward(_mood, minf(pressed_count / 4.0, 1.0), delta * 0.12)
	_update_world()
	_update_heartbeat()
	if phase == Phase.WON:
		cycle.wake = move_toward(cycle.wake, 1.0, delta / (WIN_DELAY - 1.5))
	if _sleep_timer > 0.0:
		_sleep_timer -= delta
		if _sleep_timer <= 0.0:
			ModeManager.move_to_spawn(4 + _slot)
	if _scare != null and _sleep_timer <= 0.0 and phase < Phase.WON and _ears().y < -40.0:
		_scare.queue_free()              # asleep by now, the screen is black
		_scare = null
		monster.unseen = false
	if not multiplayer.is_server():
		return
	if _end_timer > 0.0:
		_end_timer -= delta
		if _end_timer <= 0.0:
			monster.stop_syncing()
			finished.emit(&"won" if phase == Phase.WON else &"lost")
	elif phase < Phase.WON and time_left <= 0.0:
		_next_phase()

func _next_phase() -> void:
	match phase:
		Phase.DAY:
			_set_phase.rpc(Phase.DUSK, DUSK_LENGTH - DUSK_LESS * pressed_count)
		Phase.DUSK:
			_set_phase.rpc(Phase.NIGHT, NIGHT_LENGTH + NIGHT_MORE * pressed_count)
			monster.begin_night(time_left)
			if _admin_visit != DreamMonster.Visit.NONE:
				_start_admin_visit()
		Phase.NIGHT:
			_end_night(DAWN_LENGTH)
		Phase.DAWN:
			_set_phase.rpc(Phase.DAY, DAY_LENGTH - DAY_LESS * pressed_count)

func _end_night(dawn: float) -> void:
	monster.end_night()
	_set_phase.rpc(Phase.DAWN, dawn)
	asleep.clear()

@rpc("authority", "call_local", "reliable")
func _set_phase(new_phase: int, length: float) -> void:
	phase = new_phase as Phase
	time_left = length
	_phase_length = length
	if phase == Phase.DUSK:
		audio.play_at(&"siren", _ears() + Vector3(60.0, 25.0, -70.0), 14.0, 1.0 - 0.06 * pressed_count, 400.0)
	elif phase == Phase.DAWN:
		for h in houses:
			h.repair()
			h.set_beacon(false)
		audio.play_at(&"morning", _ears(), -8.0)
		if _local_asleep:
			ModeManager.move_to_spawn(8 + houses.find(_nearest_house(_caught_at)))
			_sleep_note.text = ""
			_local_asleep = false

func night_amount() -> float:
	match phase:
		Phase.DUSK:
			return 1.0 - time_left / _phase_length
		Phase.NIGHT:
			return 1.0
		Phase.DAWN:
			return time_left / _phase_length
		Phase.LOST:
			return maxf(_night, 0.0)
	return 0.0 if phase == Phase.DAY else maxf(_night, 0.0)

func _update_world() -> void:
	var n := night_amount()
	cycle.mood = _mood
	if n != _night:
		_night = n
		cycle.night = n
		audio.set_night(n)
		monster.model.set_night(n)
		for h in houses:
			h.set_night(n)
	var s := ceili(time_left)
	var clock := "%d:%02d" % [s / 60, s % 60]
	for h in houses:
		h.set_clock(("DARK IN " if phase == Phase.DAY else "GET INSIDE " if phase == Phase.DUSK else "LIGHT IN " if phase == Phase.NIGHT else "") + (clock if phase < Phase.DAWN else ""))
	if _local_asleep:
		_sleep_note.text = "YOU ARE ASLEEP\nWAKING UP IN %s" % clock if phase == Phase.NIGHT else ""

# ---------------------------------------------------------------- admin panel (host only)

const ADMIN_DUSK := 4.0
const ADMIN_NIGHT := 60.0            # an event gets at least this much of the night

func get_admin_events() -> Array[Dictionary]:
	return [{"id": "break_in", "label": "BREAK IN"}, {"id": "stare", "label": "WINDOW STARE"}, {"id": "monster", "label": "SEND MONSTER"},
			{"id": "watch", "label": "DAY WATCHER"}, {"id": "night", "label": "MAKE IT NIGHT"}, {"id": "day", "label": "MAKE IT DAY"}]

func run_admin_event(event: String) -> String:
	if phase >= Phase.WON:
		return "THE ROUND IS OVER"
	var targets := _gather_targets()
	var someone_inside := targets.any(func(t: Dictionary) -> bool: return t.house != null)
	var someone_outside := targets.any(func(t: Dictionary) -> bool: return t.house == null)
	match event:
		"break_in", "stare":
			if not someone_inside:
				return "NOBODY IS IN A SAFE HOUSE"
			_admin_visit = DreamMonster.Visit.BREAK_IN if event == "break_in" else DreamMonster.Visit.STARE
			if phase != Phase.NIGHT:
				_set_phase.rpc(Phase.DUSK, ADMIN_DUSK)
				return "NIGHT FALLS, THEN IT COMES"
			_start_admin_visit()
			return "IT IS ON ITS WAY"
		"monster":
			if not someone_outside:
				return "EVERYONE IS INSIDE"
			return "HERE IT COMES" if monster.attack_now(targets) else "IT IS ALREADY HERE"
		"watch":
			if night_amount() > 0.3:
				return "ONLY BY DAY"
			return "IT IS WATCHING" if monster.watch_now(targets) else "NO GOOD SPOT, TRY AGAIN"
		"night":
			if phase == Phase.NIGHT:
				return "IT IS NIGHT ALREADY"
			_set_phase.rpc(Phase.DUSK, ADMIN_DUSK)
			return "NIGHT FALLS"
		"day":
			if phase == Phase.DAY or phase == Phase.DAWN:
				return "IT IS DAY ALREADY"
			_end_night(ADMIN_DUSK)
			return "THE SUN COMES UP"
	return "NOT RIGHT NOW"

func _start_admin_visit() -> void:
	if time_left < ADMIN_NIGHT:
		_set_phase.rpc(Phase.NIGHT, ADMIN_NIGHT)
	monster.visit_now(_admin_visit)
	_admin_visit = DreamMonster.Visit.NONE

# ---------------------------------------------------------------- buttons

@rpc("any_peer", "call_local", "reliable")
func _press(index: int) -> void:
	if not multiplayer.is_server() or phase >= Phase.WON or index < 0 or index >= buttons.size() or buttons[index].is_pressed:
		return
	var id := maxi(multiplayer.get_remote_sender_id(), 1)
	var avatar := _avatar(id)
	if asleep.has(id) or avatar == null or avatar.head_vis.global_position.distance_to(buttons[index].smile_position()) > PRESS_REACH:
		return
	_pressed.rpc(index, pressed_count + 1)
	monster.button_pressed(pressed_count)
	if pressed_count >= BUTTON_COUNT:
		_end.rpc(true)

@rpc("authority", "call_local", "reliable")
func _pressed(index: int, total: int) -> void:
	pressed_count = total
	buttons[index].set_pressed_look()
	audio.play_at(&"press", buttons[index].smile_position(), 2.0, 1.0 - 0.05 * total, 60.0)
	if total < BUTTON_COUNT:
		# The world notices: the wind stops, something groans under the hills, the lamps sink
		audio.duck_ambience(5.0, -40.0)
		audio.play_at(&"groan", _ears() + Vector3(0.0, -6.0, 8.0), 2.0 + total, 1.0 - 0.1 * total, 80.0)
		for h in houses:
			h.dip_light()

func _unpressed() -> Array:
	return buttons.filter(func(b: DreamButton) -> bool: return not b.is_pressed).map(func(b: DreamButton) -> Vector3: return b.global_position)

# ---------------------------------------------------------------- being caught

func _on_caught(id: int) -> void:
	if asleep.has(id) or phase >= Phase.WON:
		return
	asleep.append(id)
	var last := _everyone_asleep()
	_player_caught.rpc(id, monster.global_position, last)
	if last:
		_end.rpc(false)

@rpc("authority", "call_local", "reliable")
func _player_caught(id: int, at: Vector3, last: bool) -> void:
	var me := id == multiplayer.get_unique_id()
	if me:
		_jumpscare()
	else:
		audio.play_at(&"catch", at + Vector3.UP, 0.0, 1.0, 60.0)
	if me and not last:
		_caught_at = at
		_local_asleep = true
		_sleep_timer = SLEEP_DELAY

func _jumpscare() -> void:
	_ears()                              # finds the camera
	if _camera == null:
		return
	_scare = DreamScare.new()
	_scare.camera = _camera
	add_child(_scare)
	monster.unseen = true
	monster.hide()
	var rig := get_tree().get_first_node_in_group("player_rig") as PlayerRig
	if get_viewport().use_xr:
		GameSettings.vibrate(rig.left_hand, 1.0, 0.6)
		GameSettings.vibrate(rig.right_hand, 1.0, 0.6)
	audio.play_at(&"scare", _camera.global_position - _camera.global_basis.z, -7.0)

@rpc("authority", "call_local", "reliable")
func _broke_in(house: int, window: int) -> void:
	var at := houses[house].to_global(Vector3(DreamHouse.WINDOWS[window][1].x, 1.2, DreamHouse.WINDOWS[window][1].y))
	houses[house].break_window(window)
	audio.play_at(&"smash", at, 4.0, 1.0, 90.0)
	audio.play_at(&"scream", at, 0.0, 0.9, 120.0)
	_show_beacons(true)

# Lights over the roofs of the houses that are still safe
@rpc("authority", "call_local", "reliable")
func _show_beacons(on: bool) -> void:
	for h in houses:
		h.set_beacon(on and h.is_safe())

func _everyone_asleep() -> bool:
	for a in get_tree().get_nodes_in_group("avatars"):
		if not a.is_queued_for_deletion() and not asleep.has(String(a.name).to_int()):
			return false
	return true

func _on_peer_disconnected(id: int) -> void:
	if not multiplayer.is_server():
		return
	asleep.erase(id)
	_end_if_all_asleep.call_deferred()   # the avatar is removed first

func _end_if_all_asleep() -> void:
	if phase < Phase.WON and not asleep.is_empty() and _everyone_asleep():
		_end.rpc(false)

@rpc("authority", "call_local", "reliable")
func _end(won: bool) -> void:
	phase = Phase.WON if won else Phase.LOST
	_sleep_timer = -1.0
	if multiplayer.is_server():
		monster.stop() if won else monster.set_deferred("_active", false)
		_end_timer = WIN_DELAY if won else LOSE_DELAY
	if won:
		audio.duck_ambience(WIN_DELAY + 1.0, -50.0)
	if won or _scare == null:
		audio.play_at(&"morning" if won else &"round_lose", _ears(), -4.0)

@rpc("authority", "call_local", "reliable")
func _sound(slot: StringName, at: Vector3) -> void:
	if slot == &"scream":
		# Brought closer, in the same direction: from its real distance it would be too quiet to notice
		var to := at - _ears()
		audio.play_at(slot, _ears() + to.normalized() * minf(to.length(), 9.0 + to.length() * 0.07), 5.0, randf_range(0.92, 1.05) - 0.04 * pressed_count, 220.0)
	elif slot == &"growl":
		audio.play_at(&"groan", at, 12.0, 1.7, 90.0)
	else:
		audio.play_at(slot, at, -2.0, randf_range(0.9, 1.1), 16.0)

# ---------------------------------------------------------------- players

func _gather_targets() -> Array:
	var out := []
	for a in get_tree().get_nodes_in_group("avatars"):
		var id := String(a.name).to_int()
		if a.is_queued_for_deletion() or asleep.has(id):
			continue
		var head: Transform3D = a.head_vis.global_transform
		if head.origin.y < -40.0:
			continue   # still on the way back from the sleep room
		out.append({"id": id, "head": head.origin, "look": -head.basis.z.normalized(), "house": _safe_house_with(head.origin)})
	return out

func _house_with(p: Vector3) -> DreamHouse:
	for h in houses:
		if h.contains(p):
			return h
	return null

func _safe_house_with(p: Vector3) -> DreamHouse:
	var h := _house_with(p)
	return h if h != null and h.is_safe() else null

func _nearest_house(p: Vector3) -> DreamHouse:
	var best := houses[0]
	for h in houses:
		if h.global_position.distance_squared_to(p) < best.global_position.distance_squared_to(p):
			best = h
	return best

func _avatar(id: int) -> Node3D:
	for a in get_tree().get_nodes_in_group("avatars"):
		if String(a.name) == str(id) and not a.is_queued_for_deletion():
			return a
	return null

func _ears() -> Vector3:
	if _camera == null or not is_instance_valid(_camera):
		var rig := get_tree().get_first_node_in_group("player_rig") as PlayerRig
		if rig == null:
			return Vector3.ZERO
		_camera = rig.camera
		audio.attach_heartbeat_to(_camera)
	return _camera.global_position

func _update_heartbeat() -> void:
	var d := _ears().distance_to(monster.global_position)
	# Scaled to the short range the shared heartbeat was tuned for in Chase
	audio.update_heartbeat(d * 13.0 / HEARTBEAT_FROM if monster.visible and phase < Phase.WON and _night > 0.5 else 99.0)
