extends Node3D

## Root controller for the "Chase" horror mode.
## Implements the mode contract: get_spawn_points() and signal finished(result: StringName).
## Host-authoritative objectives, downed/revive state, monster AI, and director pacing.

signal finished(result: StringName)

enum RoundPhase { PLAYING, ESCAPE, WON, LOST }

@export var tuning: HorrorTuning

@onready var spawn_points_root: Node3D = $SpawnPoints
@onready var patrol_points_root: Node3D = $PatrolPoints
@onready var fuses_root: Node3D = $Fuses
@onready var sockets_root: Node3D = $Generator/Sockets
@onready var generator_node: Node3D = $Generator
@onready var exit_door: Node3D = $ExitDoor
@onready var exit_zone: Area3D = $ExitZone
@onready var exit_beacon: OmniLight3D = $ExitZone/ExitBeacon
@onready var room_lights_root: Node3D = $RoomLights
@onready var monster: HorrorMonster = $HorrorMonster
@onready var monster_spawn: Marker3D = $MonsterSpawn
@onready var audio: HorrorAudio = $HorrorAudio
@onready var director: HorrorDirector = $HorrorDirector

const VIGNETTE_SHADER := preload("res://modes/horror/proximity_vignette.gdshader")
const VIGNETTE_QUAD_NAME := "MonsterVignetteQuad"
const VIGNETTE_QUAD_DISTANCE := 0.22
const VIGNETTE_QUAD_SIZE := Vector2(2.0, 2.0)
const VIGNETTE_RENDER_PRIORITY := 126
const CARRIED_FUSE_NAME := "CarriedFuseVisual"

var round_phase: RoundPhase = RoundPhase.PLAYING
var fuses_inserted := 0
var generator_powered := false
var downed_peers: Array[int] = []

var _carried_by_peer: Dictionary = {}   # peer_id (int) -> Array[int] ([left_fuse_id, right_fuse_id], -1 empty)
var _collected_fuses: Dictionary = {}   # fuse_id (int) -> true
var _filled_sockets: Dictionary = {}    # socket_id (int) -> true
var _grace_until_by_peer: Dictionary = {} # peer_id (int) -> msec (int)
var _peer_last_reported_pos: Dictionary = {} # peer_id (int) -> Vector3

var _fuses: Array[HorrorInteractable] = []
var _sockets: Array[HorrorInteractable] = []
var _room_lights: Array[OmniLight3D] = []
var _light_base_energies: Array[float] = []
var _light_base_colors: Array[Color] = []
var _light_flicker_timers: Array[float] = []

var _local_rig: PlayerRig
var _local_fl: Flashlight
var _local_fl_base_energy := 3.0
var _local_carried_fuses: Array[int] = [-1, -1]
var _vignette_quad: MeshInstance3D
var _vignette_mat: ShaderMaterial
var _vignette_smooth := 0.0
var _vignette_phase := 0.0
var _fuse_hand_mesh: CylinderMesh
var _fuse_hand_mat: StandardMaterial3D
var _local_downed := false
var _local_revive_target_peer := -1
var _local_revive_progress := 0.0
var _local_revive_tick_timer := 0.0
var _noise_timer := 0.0
var _was_on_floor := true
var _prev_speed_y := 0.0
var _time := 0.0
var _exit_door_closed_y := 0.0
var _exit_door_open := false
var _solo_end_timer := -1.0
var _round_ending := false
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.randomize()
	if tuning == null:
		tuning = load("res://modes/horror/horror_tuning.tres") as HorrorTuning

	_fuse_hand_mesh = CylinderMesh.new()
	_fuse_hand_mesh.top_radius = 0.036
	_fuse_hand_mesh.bottom_radius = 0.036
	_fuse_hand_mesh.height = 0.16
	_fuse_hand_mat = StandardMaterial3D.new()
	_fuse_hand_mat.albedo_color = Color(0.18, 0.85, 1.0)
	_fuse_hand_mat.emission_enabled = true
	_fuse_hand_mat.emission = Color(0.18, 0.85, 1.0)
	_fuse_hand_mat.emission_energy_multiplier = 2.8

	monster.tuning = tuning
	audio.tuning = tuning
	director.tuning = tuning

	_collect_level_refs()
	_exit_door_closed_y = exit_door.position.y
	(exit_door as StaticBody3D).collision_layer |= 1   # players only collide with layer 1, without it they walk through
	exit_door.set_meta("surface", "metal")
	exit_beacon.visible = false
	exit_zone.body_entered.connect(_on_exit_zone_body_entered)

	var patrol_pts: Array[Vector3] = []
	for child in patrol_points_root.get_children():
		if child is Node3D:
			patrol_pts.append(child.global_position)

	monster.configure(patrol_pts, Callable(self, "_gather_player_targets"))
	monster.state_changed.connect(_on_monster_state_changed)
	monster.footstep_triggered.connect(_on_monster_footstep)
	monster.player_caught.connect(_on_server_player_caught)
	monster.alerted.connect(_on_monster_alerted)

	director.configure(Callable(self, "_gather_player_targets"))
	director.fakeout_requested.connect(_on_director_fakeout)
	director.escalation_pulse.connect(_on_director_escalation)
	director.monster_nudge_requested.connect(_on_director_nudge)

	audio.start_ambience()
	audio.attach_monster_breath(monster)

	monster.reset_to(monster_spawn.global_position)
	director.reset()
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)

func _exit_tree() -> void:
	_clear_all_hand_fuses()
	if _vignette_quad != null and is_instance_valid(_vignette_quad):
		_vignette_quad.queue_free()
		_vignette_quad = null
	_disconnect_local_rig()
	if _local_fl != null and is_instance_valid(_local_fl):
		_local_fl.light_energy = _local_fl_base_energy
	if audio != null:
		audio.stop_all_loops()

func get_spawn_points() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for child in spawn_points_root.get_children():
		if child is Node3D:
			out.append(child)
	return out

func _process(delta: float) -> void:
	_time += delta
	_ensure_local_rig()
	_update_room_lights(delta)
	_update_exit_door(delta)
	_update_flashlight_flicker()
	_update_proximity_vignette(delta)
	_update_interactable_highlights()
	_update_heartbeat()
	_update_revive(delta)

	if _solo_end_timer > 0.0:
		_solo_end_timer -= delta
		if _solo_end_timer <= 0.0:
			_finish_round(round_phase)

func _physics_process(delta: float) -> void:
	if _local_rig == null or not is_instance_valid(_local_rig):
		return
	if _local_downed or round_phase == RoundPhase.WON or round_phase == RoundPhase.LOST:
		return
	_update_local_noise(delta)
	_check_local_exit_zone()

# --- Admin panel (host only) ---

func get_admin_events() -> Array[Dictionary]:
	return [{"id": "monster", "label": "SEND MONSTER"}, {"id": "light_flicker", "label": "FLICKER LIGHTS"}, {"id": "door_slam", "label": "DOOR SLAM"},
			{"id": "whisper", "label": "WHISPER"}, {"id": "distant_bang", "label": "LOUD BANG"}]

func run_admin_event(event: String) -> String:
	var targets := _gather_player_targets().filter(func(t: Dictionary) -> bool: return not t.downed)
	if targets.is_empty() or round_phase == RoundPhase.WON or round_phase == RoundPhase.LOST:
		return "NOT RIGHT NOW"
	var at: Vector3 = targets.pick_random().pos
	if event == "monster":
		monster.hear_noise(at, 1000.0, 3)
		return "IT HEARD SOMETHING"
	_rpc_play_fakeout.rpc(StringName(event), at + Vector3(_rng.randf_range(-4.0, 4.0), 1.0, _rng.randf_range(-4.0, 4.0)), false)
	return "DONE"

# --- Local rig wiring ---

func _ensure_local_rig() -> void:
	if _local_rig != null and is_instance_valid(_local_rig):
		return
	var rig := get_tree().get_first_node_in_group("player_rig") as PlayerRig
	if rig == null:
		return
	_local_rig = rig
	_local_rig.left_hand.button_pressed.connect(_on_hand_button_pressed.bind(0))
	_local_rig.right_hand.button_pressed.connect(_on_hand_button_pressed.bind(1))
	_local_fl = _local_rig.find_child("Flashlight", true, false) as Flashlight
	if _local_fl != null:
		_local_fl_base_energy = _local_fl.light_energy
	_ensure_vignette_quad()
	audio.attach_heartbeat_to(_local_rig.camera)

func _disconnect_local_rig() -> void:
	if _local_rig == null or not is_instance_valid(_local_rig):
		return
	if _local_rig.left_hand.button_pressed.is_connected(_on_hand_button_pressed):
		_local_rig.left_hand.button_pressed.disconnect(_on_hand_button_pressed)
	if _local_rig.right_hand.button_pressed.is_connected(_on_hand_button_pressed):
		_local_rig.right_hand.button_pressed.disconnect(_on_hand_button_pressed)
	_local_rig.locomotion_enabled = true
	_local_rig = null

func _on_hand_button_pressed(action: String, hand_idx: int) -> void:
	if action != "grip_click" or _local_downed or round_phase == RoundPhase.WON or round_phase == RoundPhase.LOST:
		return
	if _local_rig == null or not is_instance_valid(_local_rig):
		return
	var hand_pos := _local_rig.get_hand_world_position(hand_idx)
	var range_m := tuning.interact_range if tuning else 0.62

	if _local_carried_fuses[hand_idx] < 0:
		for fuse in _fuses:
			if fuse.active and hand_pos.distance_to(fuse.global_position) <= range_m:
				_rpc_request_pickup_fuse.rpc_id(1, fuse.item_id, hand_idx)
				return
	else:
		for socket in _sockets:
			if not socket.filled and hand_pos.distance_to(socket.global_position) <= range_m:
				_rpc_request_insert_fuse.rpc_id(1, socket.item_id, hand_idx)
				return

# --- Noise emission ---

func _update_local_noise(delta: float) -> void:
	_noise_timer -= delta
	var horiz_speed := Vector2(_local_rig.velocity.x, _local_rig.velocity.z).length()
	var on_floor := _local_rig.is_on_floor()
	var hard_land := on_floor and not _was_on_floor and _prev_speed_y < -2.6
	_was_on_floor = on_floor
	_prev_speed_y = _local_rig.velocity.y

	var speed_thr := tuning.noise_speed_threshold if tuning else 2.2
	var launch_thr := tuning.noise_launch_speed if tuning else 4.8
	if _noise_timer <= 0.0 and (horiz_speed >= speed_thr or hard_land):
		_noise_timer = tuning.noise_emit_interval if tuning else 0.35
		var is_loud := hard_land or horiz_speed >= launch_thr
		var radius := (tuning.noise_launch_radius if tuning else 13.0) if is_loud else (tuning.noise_run_radius if tuning else 7.5)
		_rpc_report_noise.rpc_id(1, _local_rig.camera.global_position, radius, 2 if is_loud else 1)

# --- Objectives RPCs ---

@rpc("any_peer", "call_local", "reliable")
func _rpc_request_pickup_fuse(fuse_id: int, hand_idx: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var h := clampi(hand_idx, 0, 1)
	var hands := _get_peer_hands(sender)
	if hands[h] >= 0 or _collected_fuses.has(fuse_id) or downed_peers.has(sender):
		return
	_collected_fuses[fuse_id] = true
	hands[h] = fuse_id
	_carried_by_peer[sender] = hands
	var pos := _get_fuse_pos(fuse_id)
	monster.hear_noise(pos, tuning.noise_fuse_pickup_radius if tuning else 6.0, 1)
	_rpc_fuse_picked_up.rpc(fuse_id, sender, h, pos)

@rpc("authority", "call_local", "reliable")
func _rpc_fuse_picked_up(fuse_id: int, peer_id: int, hand_idx: int, pos: Vector3) -> void:
	for fuse in _fuses:
		if fuse.item_id == fuse_id:
			fuse.set_active_state(false)
			break
	if peer_id == _local_peer_id():
		_local_carried_fuses[clampi(hand_idx, 0, 1)] = fuse_id
	_set_hand_fuse_visual(peer_id, clampi(hand_idx, 0, 1), true)
	audio.play_at(&"fuse_pickup", pos, -4.0, 1.0, 14.0)

@rpc("any_peer", "call_local", "reliable")
func _rpc_request_insert_fuse(socket_id: int, hand_idx: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var h := clampi(hand_idx, 0, 1)
	var hands := _get_peer_hands(sender)
	if hands[h] < 0 or _filled_sockets.has(socket_id) or downed_peers.has(sender):
		return
	hands[h] = -1
	_carried_by_peer[sender] = hands
	_filled_sockets[socket_id] = true
	fuses_inserted += 1
	var sock_pos := _get_socket_pos(socket_id)
	monster.set_escalation(fuses_inserted)
	director.notify_fuse_inserted(fuses_inserted, sock_pos)
	_rpc_fuse_inserted.rpc(socket_id, sender, h, fuses_inserted, sock_pos)

	var req := tuning.fuses_required if tuning else 3
	if fuses_inserted >= req and not generator_powered:
		generator_powered = true
		round_phase = RoundPhase.ESCAPE
		_rpc_generator_started.rpc(generator_node.global_position)

@rpc("authority", "call_local", "reliable")
func _rpc_fuse_inserted(socket_id: int, peer_id: int, hand_idx: int, total: int, pos: Vector3) -> void:
	fuses_inserted = total
	for socket in _sockets:
		if socket.item_id == socket_id:
			socket.set_filled_state(true)
			break
	if peer_id == _local_peer_id():
		_local_carried_fuses[clampi(hand_idx, 0, 1)] = -1
	_set_hand_fuse_visual(peer_id, clampi(hand_idx, 0, 1), false)
	audio.play_at(&"fuse_insert", pos, 0.0, 1.0, 26.0)

@rpc("authority", "call_local", "reliable")
func _rpc_generator_started(gen_pos: Vector3) -> void:
	generator_powered = true
	round_phase = RoundPhase.ESCAPE
	_exit_door_open = true
	exit_beacon.visible = true
	audio.start_generator_audio(gen_pos)
	audio.play_at(&"exit_open", exit_door.global_position, -2.0, 1.0, 26.0)

# --- Noise / Monster / Director RPCs ---

@rpc("any_peer", "call_local", "unreliable")
func _rpc_report_noise(world_pos: Vector3, radius: float, priority: int) -> void:
	if not multiplayer.is_server():
		return
	monster.hear_noise(world_pos, radius, priority)

func _on_monster_state_changed(new_state: int, _old_state: int) -> void:
	if new_state == int(HorrorMonster.State.SEARCH):
		audio.play_at(&"monster_search_growl", monster.global_position, -4.0, _rng.randf_range(0.92, 1.08), 22.0)

func _on_monster_footstep(world_pos: Vector3, intensity: float) -> void:
	var max_d := tuning.monster_step_max_dist if tuning else 24.0
	var vol_db := lerpf(-14.0, -4.0, intensity)
	audio.play_at(&"monster_footstep", world_pos, vol_db, _rng.randf_range(0.86, 1.12), max_d)

func _on_monster_alerted(world_pos: Vector3) -> void:
	director.notify_monster_event()
	_rpc_monster_alert.rpc(world_pos)

@rpc("authority", "call_local", "reliable")
func _rpc_monster_alert(world_pos: Vector3) -> void:
	audio.play_at(&"monster_alert", world_pos, -1.0, 1.0, 28.0)

func _on_director_fakeout(kind: StringName, world_pos: Vector3, _target_peer_id: int, duck_before: bool) -> void:
	_rpc_play_fakeout.rpc(kind, world_pos, duck_before)

@rpc("authority", "call_local", "reliable")
func _rpc_play_fakeout(kind: StringName, world_pos: Vector3, duck_before: bool) -> void:
	if duck_before:
		var duck_dur := tuning.director_pre_scare_duck_duration if tuning else 0.65
		var duck_db := tuning.director_duck_db if tuning else -18.0
		audio.duck_ambience(duck_dur, duck_db)
		await get_tree().create_timer(duck_dur * 0.75).timeout
		if not is_inside_tree():
			return

	match kind:
		&"light_flicker":
			_flicker_nearest_light(world_pos, 1.4)
			audio.play_at(&"scare_light_flicker", world_pos, -6.0, _rng.randf_range(0.9, 1.15), 18.0)
		&"distant_bang":
			audio.play_at(&"scare_distant_bang", world_pos, -3.0, _rng.randf_range(0.88, 1.08), 26.0)
		&"door_slam":
			audio.play_at(&"scare_door_slam", world_pos, -2.0, _rng.randf_range(0.9, 1.08), 24.0)
		&"whisper":
			audio.play_at(&"scare_whisper", world_pos, -8.0, _rng.randf_range(0.92, 1.1), 10.0)

func _on_director_escalation(_level: int) -> void:
	_rpc_escalation_stinger.rpc()

@rpc("authority", "call_local", "reliable")
func _rpc_escalation_stinger() -> void:
	audio.play_at(&"stinger_tension", generator_node.global_position, -3.0, 1.0, 32.0)
	for i in _light_flicker_timers.size():
		_light_flicker_timers[i] = maxf(_light_flicker_timers[i], 1.1)

func _on_director_nudge(world_pos: Vector3, radius: float, priority: int) -> void:
	monster.hear_noise(world_pos, radius, priority)

# --- Downed, Revive, Win/Loss ---

func _on_server_player_caught(peer_id: int) -> void:
	if not multiplayer.is_server() or downed_peers.has(peer_id):
		return
	downed_peers.append(peer_id)
	_rpc_player_downed.rpc(peer_id)

	_end_round_if_all_down(0)

# Without this, a round could never end once the last standing player disconnected.
func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	downed_peers.erase(peer_id)
	for fuse_id: int in _get_peer_hands(peer_id):
		if fuse_id >= 0:
			_collected_fuses.erase(fuse_id)
			_rpc_fuse_returned.rpc(fuse_id)
	_carried_by_peer.erase(peer_id)
	_end_round_if_all_down(peer_id)

# A leaving player's fuse goes back where it was found, so the round can still be won.
@rpc("authority", "call_local", "reliable")
func _rpc_fuse_returned(fuse_id: int) -> void:
	for fuse in _fuses:
		if fuse.item_id == fuse_id:
			fuse.set_active_state(true)
			audio.play_at(&"fuse_pickup", fuse.global_position, -4.0, 0.8, 14.0)
			break

# leaving_peer: a player whose avatar may still exist this frame (0 for none).
func _end_round_if_all_down(leaving_peer: int) -> void:
	if _round_ending or round_phase == RoundPhase.WON or round_phase == RoundPhase.LOST:
		return
	for entry in _gather_player_targets():
		if int(entry["peer_id"]) != leaving_peer and not bool(entry.get("downed", false)):
			return
	monster.set_round_active(false)
	director.set_active(false)
	_rpc_round_over.rpc(int(RoundPhase.LOST))

@rpc("authority", "call_local", "reliable")
func _rpc_player_downed(peer_id: int) -> void:
	if not downed_peers.has(peer_id):
		downed_peers.append(peer_id)
	if peer_id == _local_peer_id():
		_local_downed = true
		if _local_rig != null and is_instance_valid(_local_rig):
			_local_rig.locomotion_enabled = false
			audio.play_at(&"monster_catch", _local_rig.camera.global_position, 0.0, 1.0, 16.0)
		var fade_a := tuning.downed_fade_alpha if tuning else 0.86
		var fade_d := tuning.downed_fade_duration if tuning else 0.45
		ModeManager.fade_to(fade_a, fade_d)

func _update_revive(delta: float) -> void:
	if _local_downed or _local_rig == null or not is_instance_valid(_local_rig) or downed_peers.is_empty():
		_local_revive_progress = 0.0
		_local_revive_target_peer = -1
		return
	var rev_range := tuning.revive_range if tuning else 0.65
	var rev_dur := tuning.revive_duration if tuning else 3.0
	var h0 := _local_rig.get_hand_world_position(0)
	var h1 := _local_rig.get_hand_world_position(1)
	var found_peer := -1
	var found_pos := Vector3.ZERO

	var players_node := get_tree().current_scene.get_node_or_null("Players")
	if players_node != null:
		for avatar in players_node.get_children():
			var pid := avatar.name.to_int()
			if not downed_peers.has(pid) or pid == _local_peer_id():
				continue
			var head := avatar.get_node_or_null("Head") as Node3D
			var target_pos: Vector3 = head.global_position if head else avatar.global_position
			if h0.distance_to(target_pos) <= rev_range or h1.distance_to(target_pos) <= rev_range:
				found_peer = pid
				found_pos = target_pos
				break

	if found_peer < 0:
		_local_revive_target_peer = -1
		_local_revive_progress = 0.0
		return

	if found_peer != _local_revive_target_peer:
		_local_revive_target_peer = found_peer
		_local_revive_progress = 0.0
		_local_revive_tick_timer = 0.0

	_local_revive_progress += delta
	_local_revive_tick_timer -= delta
	if _local_revive_tick_timer <= 0.0:
		_local_revive_tick_timer = 0.65
		var pitch := lerpf(0.9, 1.35, clampf(_local_revive_progress / rev_dur, 0.0, 1.0))
		audio.play_at(&"player_revive_tick", found_pos, -6.0, pitch, 10.0)

	if _local_revive_progress >= rev_dur:
		_local_revive_progress = 0.0
		_local_revive_target_peer = -1
		_rpc_request_revive.rpc_id(1, found_peer)

@rpc("any_peer", "call_local", "reliable")
func _rpc_request_revive(target_peer: int) -> void:
	if not multiplayer.is_server() or not downed_peers.has(target_peer):
		return
	downed_peers.erase(target_peer)
	var grace_ms := int((tuning.revive_grace_duration if tuning else 3.0) * 1000.0)
	_grace_until_by_peer[target_peer] = Time.get_ticks_msec() + grace_ms
	_rpc_player_revived.rpc(target_peer)

@rpc("authority", "call_local", "reliable")
func _rpc_player_revived(peer_id: int) -> void:
	downed_peers.erase(peer_id)
	var pos: Vector3 = monster.global_position
	var players_node := get_tree().current_scene.get_node_or_null("Players")
	if players_node != null:
		var av := players_node.get_node_or_null(str(peer_id)) as Node3D
		if av != null:
			pos = av.global_position
	audio.play_at(&"player_revived", pos, -3.0, 1.0, 14.0)
	if peer_id == _local_peer_id():
		_local_downed = false
		if _local_rig != null and is_instance_valid(_local_rig):
			_local_rig.locomotion_enabled = true
		ModeManager.fade_to(0.0, tuning.revive_fade_duration if tuning else 0.6)

func _on_exit_zone_body_entered(body: Node3D) -> void:
	if round_phase != RoundPhase.ESCAPE:
		return
	if body is PlayerRig:
		_rpc_request_escape.rpc_id(1)

func _check_local_exit_zone() -> void:
	if round_phase != RoundPhase.ESCAPE:
		return
	if _local_rig.camera.global_position.z >= exit_zone.global_position.z - 0.9 and absf(_local_rig.camera.global_position.x - exit_zone.global_position.x) < 1.9:
		_rpc_request_escape.rpc_id(1)

@rpc("any_peer", "call_local", "reliable")
func _rpc_request_escape() -> void:
	if not multiplayer.is_server() or round_phase != RoundPhase.ESCAPE:
		return
	round_phase = RoundPhase.WON
	monster.set_round_active(false)
	director.set_active(false)
	_rpc_round_over.rpc(int(RoundPhase.WON))

@rpc("authority", "call_local", "reliable")
func _rpc_round_over(phase_int: int) -> void:
	if _round_ending:
		return
	_round_ending = true
	var end_phase := RoundPhase.WON if phase_int == int(RoundPhase.WON) else RoundPhase.LOST
	round_phase = end_phase
	if _local_rig != null and is_instance_valid(_local_rig):
		_local_rig.locomotion_enabled = false
		var slot := &"round_win" if end_phase == RoundPhase.WON else &"round_lose"
		audio.play_at(slot, _local_rig.camera.global_position, -2.0, 1.0, 16.0)
	var delay := (tuning.win_exit_delay if tuning else 2.5) if end_phase == RoundPhase.WON else (tuning.solo_downed_delay if tuning else 2.4)
	await ModeManager.fade_to(1.0, tuning.end_fade_duration if tuning else 1.1)
	if not is_inside_tree():
		return
	_solo_end_timer = maxf(delay - (tuning.end_fade_duration if tuning else 1.1), 0.1)

func _finish_round(end_phase: RoundPhase) -> void:
	audio.stop_all_loops()
	monster.stop_syncing()   # clients unload before the host does
	finished.emit(&"won" if end_phase == RoundPhase.WON else &"lost")

# --- Visuals & feedback ---

func _collect_level_refs() -> void:
	_fuses.clear()
	for child in fuses_root.get_children():
		if child is HorrorInteractable:
			_fuses.append(child)
	_sockets.clear()
	for child in sockets_root.get_children():
		if child is HorrorInteractable:
			_sockets.append(child)
			child.set_filled_state(false)
	_room_lights.clear()
	_light_base_energies.clear()
	_light_base_colors.clear()
	_light_flicker_timers.clear()
	for child in room_lights_root.get_children():
		if child is OmniLight3D:
			_room_lights.append(child)
			_light_base_energies.append(child.light_energy)
			_light_base_colors.append(child.light_color)
			_light_flicker_timers.append(0.0)

func _update_room_lights(delta: float) -> void:
	var flicker_hz := minf(tuning.room_flicker_max_hz if tuning else 2.6, 3.0)
	var pulse_hz := minf(tuning.emergency_pulse_hz if tuning else 0.75, 3.0)
	var emer_red := Color(1.0, 0.14, 0.10)
	for i in _room_lights.size():
		var light := _room_lights[i]
		var base_e := _light_base_energies[i]
		if generator_powered:
			var pulse := 0.45 + 0.55 * (0.5 + 0.5 * sin(TAU * pulse_hz * _time + float(i) * 0.7))
			light.light_color = _light_base_colors[i].lerp(emer_red, 0.94)
			light.light_energy = base_e * 2.1 * pulse
		elif _light_flicker_timers[i] > 0.0:
			_light_flicker_timers[i] = maxf(_light_flicker_timers[i] - delta, 0.0)
			var wave := sin(TAU * flicker_hz * _time + float(i) * 1.9)
			light.light_color = _light_base_colors[i]
			light.light_energy = base_e * (0.15 if wave < -0.15 else 1.15)
		else:
			# Subtle slow ballast hum keeps the facility feeling alive without strobing.
			var hum := 0.9 + 0.1 * sin(TAU * (0.35 + float(i) * 0.07) * _time + float(i))
			light.light_color = _light_base_colors[i]
			light.light_energy = base_e * hum

func _flicker_nearest_light(world_pos: Vector3, duration: float) -> void:
	var best_i := -1
	var best_d := INF
	for i in _room_lights.size():
		var d := _room_lights[i].global_position.distance_squared_to(world_pos)
		if d < best_d:
			best_d = d
			best_i = i
	if best_i >= 0:
		_light_flicker_timers[best_i] = duration

func _update_exit_door(delta: float) -> void:
	if not _exit_door_open:
		return
	var target_y := _exit_door_closed_y + (tuning.exit_door_open_height if tuning else 2.05)
	var speed := tuning.exit_door_open_speed if tuning else 1.15
	exit_door.position.y = move_toward(exit_door.position.y, target_y, speed * delta)

func _update_flashlight_flicker() -> void:
	if _local_fl == null or not is_instance_valid(_local_fl):
		return
	if not _local_fl.is_flashlight_on:
		_local_fl.light_energy = _local_fl_base_energy
		return
	var start_d := tuning.flashlight_flicker_start_dist if tuning else 7.0
	var max_d := tuning.flashlight_flicker_max_dist if tuning else 1.8
	var d := _local_rig.camera.global_position.distance_to(monster.global_position)
	if d >= start_d:
		_local_fl.light_energy = _local_fl_base_energy
		return
	var intensity := clampf(inverse_lerp(start_d, max_d, d), 0.0, 1.0)
	var hz := minf(lerpf(1.2, tuning.flashlight_flicker_max_hz if tuning else 2.8, intensity), 3.0)
	var min_fac := tuning.flashlight_flicker_min_factor if tuning else 0.22
	var osc := 0.5 + 0.5 * sin(TAU * hz * _time)
	var dip := lerpf(1.0, min_fac, intensity * (1.0 - osc))
	_local_fl.light_energy = _local_fl_base_energy * dip

func _update_interactable_highlights() -> void:
	if _local_rig == null or not is_instance_valid(_local_rig) or _local_downed:
		return
	var h0 := _local_rig.get_hand_world_position(0)
	var h1 := _local_rig.get_hand_world_position(1)
	var range_m := tuning.interact_range if tuning else 0.62
	var can_pickup := _local_carried_fuses[0] < 0 or _local_carried_fuses[1] < 0
	var can_insert := _local_carried_fuses[0] >= 0 or _local_carried_fuses[1] >= 0
	for fuse in _fuses:
		var reach := (_local_carried_fuses[0] < 0 and h0.distance_to(fuse.global_position) <= range_m) or (_local_carried_fuses[1] < 0 and h1.distance_to(fuse.global_position) <= range_m)
		fuse.set_highlighted(can_pickup and fuse.active and reach)
	for socket in _sockets:
		var reach := (_local_carried_fuses[0] >= 0 and h0.distance_to(socket.global_position) <= range_m) or (_local_carried_fuses[1] >= 0 and h1.distance_to(socket.global_position) <= range_m)
		socket.set_highlighted(can_insert and not socket.filled and reach)

func _ensure_vignette_quad() -> void:
	if _local_rig == null or not is_instance_valid(_local_rig) or _local_rig.camera == null:
		return
	var existing := _local_rig.camera.get_node_or_null(VIGNETTE_QUAD_NAME) as MeshInstance3D
	if existing != null:
		_vignette_quad = existing
		_vignette_mat = existing.material_override as ShaderMaterial
		return
	var mi := MeshInstance3D.new()
	mi.name = VIGNETTE_QUAD_NAME
	var q := QuadMesh.new()
	q.size = VIGNETTE_QUAD_SIZE
	mi.mesh = q
	mi.position = Vector3(0.0, 0.0, -VIGNETTE_QUAD_DISTANCE)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	var sm := ShaderMaterial.new()
	sm.shader = VIGNETTE_SHADER
	sm.render_priority = VIGNETTE_RENDER_PRIORITY
	mi.material_override = sm
	_local_rig.camera.add_child(mi)
	_vignette_quad = mi
	_vignette_mat = sm

func _update_proximity_vignette(delta: float) -> void:
	if _vignette_quad == null or not is_instance_valid(_vignette_quad) or _vignette_mat == null:
		return
	if _local_rig == null or not is_instance_valid(_local_rig):
		return
	var start_d := tuning.vignette_start_dist if tuning else 11.5
	var max_d := tuning.vignette_max_dist if tuning else 1.6
	var d := _local_rig.camera.global_position.distance_to(monster.global_position)
	var target := clampf(inverse_lerp(start_d, max_d, d), 0.0, 1.0)
	if monster.state == HorrorMonster.State.CHASE and d < start_d:
		var boost := tuning.vignette_chase_boost if tuning else 0.22
		target = clampf(target + boost * (0.4 + 0.6 * target), 0.0, 1.0)
	_vignette_smooth = move_toward(_vignette_smooth, target, delta * 2.2)

	if _vignette_smooth <= 0.005:
		_vignette_quad.visible = false
		return
	_vignette_quad.visible = true
	var max_hz := minf(tuning.vignette_pulse_max_hz if tuning else 2.2, 3.0)
	var hz := lerpf(0.75, max_hz, _vignette_smooth)
	_vignette_phase = fmod(_vignette_phase + delta * hz, 1.0)
	var pulse := 0.5 + 0.5 * sin(TAU * _vignette_phase)
	_vignette_mat.set_shader_parameter("intensity", _vignette_smooth)
	_vignette_mat.set_shader_parameter("pulse", pulse)
	_vignette_mat.set_shader_parameter("grain_strength", tuning.vignette_grain_strength if tuning else 0.16)
	_vignette_mat.set_shader_parameter("max_alpha", tuning.vignette_max_alpha if tuning else 0.86)
	_vignette_mat.set_shader_parameter("noise_time", _time)

func _get_peer_hands(peer_id: int) -> Array:
	if not _carried_by_peer.has(peer_id):
		return [-1, -1]
	return _carried_by_peer[peer_id]

func _set_hand_fuse_visual(peer_id: int, hand_idx: int, show: bool) -> void:
	# Attach to the gorilla's visible hands so both local player and teammates see exactly one fuse per hand.
	var players_node := get_tree().current_scene.get_node_or_null("Players")
	if players_node == null:
		return
	var av := players_node.get_node_or_null(str(peer_id))
	if av == null:
		return
	av.model.holding[hand_idx] = show
	_toggle_fuse_child(av.model.get_hand(hand_idx), show, Vector3(0.0, -0.055, -0.045))

func _toggle_fuse_child(parent_node: Node3D, show: bool, local_pos: Vector3) -> void:
	if parent_node == null:
		return
	var existing := parent_node.get_node_or_null(CARRIED_FUSE_NAME) as MeshInstance3D
	if show:
		if existing == null:
			existing = MeshInstance3D.new()
			existing.name = CARRIED_FUSE_NAME
			existing.mesh = _fuse_hand_mesh
			existing.material_override = _fuse_hand_mat
			existing.position = local_pos
			existing.rotation = Vector3(0.0, 0.0, PI * 0.5)   # lies across the palm
			existing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent_node.add_child(existing)
		existing.visible = true
	elif existing != null:
		existing.visible = false

func _clear_all_hand_fuses() -> void:
	var players_node := get_tree().current_scene.get_node_or_null("Players")
	if players_node != null:
		for av in players_node.get_children():
			for i in 2:
				av.model.holding[i] = false
				var n: Node = av.model.get_hand(i).get_node_or_null(CARRIED_FUSE_NAME)
				if n != null:
					n.queue_free()

func _update_heartbeat() -> void:
	if _local_rig == null or not is_instance_valid(_local_rig):
		return
	audio.update_heartbeat(_local_rig.camera.global_position.distance_to(monster.global_position))

# --- Helpers ---

func _gather_player_targets() -> Array:
	var out: Array = []
	var players_node := get_tree().current_scene.get_node_or_null("Players")
	if players_node == null:
		return out
	var now_ms := Time.get_ticks_msec()
	for avatar in players_node.get_children():
		var pid := avatar.name.to_int()
		var pos: Vector3 = avatar.global_position
		var fl_on := false
		if pid == _local_peer_id() and _local_rig != null and is_instance_valid(_local_rig):
			pos = _local_rig.camera.global_position
			fl_on = _local_fl != null and _local_fl.is_flashlight_on
		else:
			var head := avatar.get_node_or_null("Head") as Node3D
			if head != null:
				pos = head.global_position
			fl_on = avatar.net_flashlight
		_peer_last_reported_pos[pid] = pos
		var grace := _grace_until_by_peer.has(pid) and int(_grace_until_by_peer[pid]) > now_ms
		out.append({
			"peer_id": pid,
			"pos": pos,
			"downed": downed_peers.has(pid),
			"grace": grace,
			"flashlight_on": fl_on,
		})
	return out

func _get_fuse_pos(fuse_id: int) -> Vector3:
	for f in _fuses:
		if f.item_id == fuse_id:
			return f.global_position
	return global_position

func _get_socket_pos(socket_id: int) -> Vector3:
	for s in _sockets:
		if s.item_id == socket_id:
			return s.global_position
	return generator_node.global_position

func _local_peer_id() -> int:
	if multiplayer.has_multiplayer_peer():
		return multiplayer.get_unique_id()
	return 1
