class_name HorrorMonster
extends CharacterBody3D

## Server-authoritative monster AI for Chase mode.
## Replicates position, yaw, state, and speed to clients via MultiplayerSynchronizer.
## Stays off collision layer 1 so players cannot push off or grab it, and never drags players.

enum State { DORMANT, PATROL, INVESTIGATE, CHASE, SEARCH, RECOVER }

signal state_changed(new_state: int, old_state: int)
signal footstep_triggered(world_pos: Vector3, intensity: float)
signal player_caught(peer_id: int)
signal alerted(world_pos: Vector3)

const SEND_INTERVAL := 0.05 # 20 Hz replication
const CLIENT_SMOOTH := 16.0
const EYE_HEIGHT := 1.25
const GRAVITY := 12.0

@export var tuning: HorrorTuning

@onready var nav_agent: NavigationAgent3D = $NavigationAgent3D
@onready var visual: Node3D = $MonsterVisual
@onready var left_arm: Node3D = get_node_or_null("MonsterVisual/LeftArm")
@onready var right_arm: Node3D = get_node_or_null("MonsterVisual/RightArm")
@onready var eye_left: MeshInstance3D = get_node_or_null("MonsterVisual/EyeLeft")
@onready var eye_right: MeshInstance3D = get_node_or_null("MonsterVisual/EyeRight")

# Replicated from server (peer 1).
var net_pos := Vector3.ZERO
var net_yaw := 0.0
var net_state := int(State.DORMANT)
var net_speed := 0.0

var state: State = State.DORMANT
var escalation_level := 0

var _patrol_points: Array[Vector3] = []
var _last_patrol_idx := -1
var _target_provider: Callable
var _is_active_round := true

var _state_timer := 0.0
var _path_timer := 0.0
var _step_timer := 0.0
var _memory_timer := 0.0
var _telegraph_timer := 0.0
var _anim_phase := 0.0

var _interest_pos := Vector3.ZERO
var _interest_priority := 0
var _chased_peer := -1
var _recover_goal := Vector3.ZERO
var _search_angle := 0.0

var _ray_query: PhysicsRayQueryParameters3D
var _rng := RandomNumberGenerator.new()
var _snapped := false

func _enter_tree() -> void:
	set_multiplayer_authority(1)
	var sync_node := get_node_or_null("MultiplayerSynchronizer") as MultiplayerSynchronizer
	if sync_node == null:
		sync_node = MultiplayerSynchronizer.new()
		sync_node.name = "MultiplayerSynchronizer"
		add_child(sync_node)
	var cfg := SceneReplicationConfig.new()
	for p in [^".:net_pos", ^".:net_yaw", ^".:net_state", ^".:net_speed"]:
		cfg.add_property(p)
		cfg.property_set_spawn(p, false)
		cfg.property_set_replication_mode(p, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	sync_node.replication_config = cfg
	sync_node.replication_interval = SEND_INTERVAL

func _ready() -> void:
	# Layer 3 (bit value 4): intentionally NOT layer 1 so Gorilla Tag hands cannot push/climb monster.
	collision_layer = 4
	collision_mask = 1
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	_rng.randomize()

	_ray_query = PhysicsRayQueryParameters3D.new()
	_ray_query.collision_mask = 1 # Static world walls block LOS.
	_ray_query.collide_with_areas = false

	nav_agent.path_desired_distance = 0.45
	nav_agent.target_desired_distance = tuning.monster_waypoint_reach if tuning else 0.65

	net_pos = global_position
	net_yaw = rotation.y
	_state_timer = tuning.monster_calm_duration if tuning else 20.0

func configure(patrol_points: Array[Vector3], target_provider: Callable) -> void:
	_patrol_points = patrol_points
	_target_provider = target_provider

func set_round_active(active: bool) -> void:
	_is_active_round = active
	if not active:
		velocity = Vector3.ZERO

func set_escalation(level: int) -> void:
	escalation_level = maxi(level, 0)

func reset_to(spawn_pos: Vector3) -> void:
	global_position = spawn_pos
	velocity = Vector3.ZERO
	escalation_level = 0
	_chased_peer = -1
	_interest_priority = 0
	_memory_timer = 0.0
	_telegraph_timer = 0.0
	_step_timer = 0.0
	_is_active_round = true
	_set_state(State.DORMANT)
	_state_timer = tuning.monster_calm_duration if tuning else 20.0
	net_pos = global_position
	net_yaw = rotation.y
	net_state = int(state)
	net_speed = 0.0

func hear_noise(world_pos: Vector3, radius: float, priority: int) -> void:
	if not multiplayer.is_server() or not _is_active_round:
		return
	if state == State.DORMANT and priority < 3:
		return
	if state == State.RECOVER and priority < 3:
		return
	if global_position.distance_to(world_pos) > radius:
		return
	if state == State.CHASE and priority <= _interest_priority:
		return
	_interest_pos = world_pos
	_interest_priority = priority
	if state != State.CHASE:
		_set_state(State.INVESTIGATE)
		_set_nav_target(world_pos)

func _physics_process(delta: float) -> void:
	if multiplayer.is_server():
		_server_tick(delta)
	else:
		_client_interpolate(delta)

	_update_visuals(delta, net_speed if not multiplayer.is_server() else Vector2(velocity.x, velocity.z).length())
	_update_footsteps(delta, net_speed if not multiplayer.is_server() else Vector2(velocity.x, velocity.z).length())

func _server_tick(delta: float) -> void:
	if not _is_active_round:
		velocity = Vector3.ZERO
		net_speed = 0.0
		return

	var t := tuning
	var path_interval := 1.0 / clampf(t.monster_path_update_hz if t else 7.0, 5.0, 10.0)
	_path_timer -= delta
	_state_timer -= delta

	var targets := _gather_targets()
	var seen_target := _find_best_visible_target(targets)

	match state:
		State.DORMANT:
			velocity.x = 0.0
			velocity.z = 0.0
			if _state_timer <= 0.0:
				_pick_next_patrol_target()
				_set_state(State.PATROL)

		State.PATROL:
			if seen_target.size() > 0:
				_enter_chase(seen_target)
			elif _path_timer <= 0.0 and nav_agent.is_navigation_finished():
				velocity.x = 0.0
				velocity.z = 0.0
				if _state_timer <= 0.0:
					_pick_next_patrol_target()
					_state_timer = t.monster_patrol_wait if t else 2.0
			else:
				_move_along_nav(_speed_for(t.monster_patrol_speed if t else 1.45), delta, path_interval)

		State.INVESTIGATE:
			if seen_target.size() > 0:
				_enter_chase(seen_target)
			elif nav_agent.is_navigation_finished() or global_position.distance_to(_interest_pos) <= (t.monster_waypoint_reach if t else 0.65):
				_interest_priority = 0
				_search_angle = rotation.y
				_state_timer = t.monster_search_duration if t else 6.5
				_set_state(State.SEARCH)
			else:
				if _path_timer <= 0.0:
					_set_nav_target(_interest_pos)
					_path_timer = path_interval
				_move_along_nav(_speed_for(t.monster_investigate_speed if t else 2.05), delta, path_interval)

		State.CHASE:
			if _telegraph_timer > 0.0:
				_telegraph_timer -= delta
				velocity.x = 0.0
				velocity.z = 0.0
				_face_toward(_interest_pos, delta)
			else:
				if seen_target.size() > 0:
					_chased_peer = int(seen_target["peer_id"])
					_interest_pos = seen_target["pos"]
					_memory_timer = t.monster_memory_duration if t else 1.6
				else:
					_memory_timer -= delta
					if _memory_timer <= 0.0:
						_chased_peer = -1
						_interest_priority = 0
						_search_angle = rotation.y
						_state_timer = t.monster_search_duration if t else 6.5
						_set_state(State.SEARCH)

				if state == State.CHASE:
					if _path_timer <= 0.0:
						_set_nav_target(_interest_pos)
						_path_timer = path_interval
					_move_along_nav(_speed_for(t.monster_chase_speed if t else 2.6), delta, path_interval)
					_check_catch(targets)

		State.SEARCH:
			if seen_target.size() > 0:
				_enter_chase(seen_target)
			elif _state_timer <= 0.0:
				_pick_next_patrol_target()
				_set_state(State.PATROL)
			else:
				_search_angle += delta * 1.4
				var sweep_dir := Vector3(sin(_search_angle), 0.0, cos(_search_angle))
				_face_toward(global_position + sweep_dir, delta)
				velocity.x = sweep_dir.x * _speed_for(t.monster_search_speed if t else 1.65) * 0.45
				velocity.z = sweep_dir.z * _speed_for(t.monster_search_speed if t else 1.65) * 0.45

		State.RECOVER:
			if _state_timer <= 0.0 or nav_agent.is_navigation_finished():
				_pick_next_patrol_target()
				_set_state(State.PATROL)
			else:
				if _path_timer <= 0.0:
					_set_nav_target(_recover_goal)
					_path_timer = path_interval
				_move_along_nav(_speed_for(t.monster_recover_speed if t else 2.4), delta, path_interval)

	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = 0.0
	move_and_slide()

	net_pos = global_position
	net_yaw = rotation.y
	net_state = int(state)
	net_speed = Vector2(velocity.x, velocity.z).length()

func _client_interpolate(delta: float) -> void:
	if not _snapped:
		if net_pos == Vector3.ZERO:
			return
		global_position = net_pos
		rotation.y = net_yaw
		state = State.values()[clampi(net_state, 0, State.values().size() - 1)]
		_snapped = true
		return
	var w := 1.0 - exp(-CLIENT_SMOOTH * delta)
	global_position = global_position.lerp(net_pos, w)
	rotation.y = lerp_angle(rotation.y, net_yaw, w)
	var mapped: State = State.values()[clampi(net_state, 0, State.values().size() - 1)] as State
	if mapped != state:
		var old := state
		state = mapped
		state_changed.emit(int(state), int(old))

func _enter_chase(target: Dictionary) -> void:
	_chased_peer = int(target["peer_id"])
	_interest_pos = target["pos"]
	_interest_priority = 2
	_memory_timer = tuning.monster_memory_duration if tuning else 1.6
	_telegraph_timer = tuning.monster_alert_telegraph if tuning else 0.45
	_set_nav_target(_interest_pos)
	_set_state(State.CHASE)
	alerted.emit(global_position)

func _check_catch(targets: Array) -> void:
	var catch_r := tuning.monster_catch_radius if tuning else 0.58
	for entry in targets:
		if bool(entry.get("downed", false)) or bool(entry.get("grace", false)):
			continue
		var p: Vector3 = entry["pos"]
		var dx := p.x - global_position.x
		var dz := p.z - global_position.z
		var horiz := sqrt(dx * dx + dz * dz)
		if horiz <= catch_r and absf(p.y - global_position.y) < 1.35:
			var peer_id := int(entry["peer_id"])
			player_caught.emit(peer_id)
			_enter_recover(p)
			return

func _enter_recover(from_pos: Vector3) -> void:
	_chased_peer = -1
	_interest_priority = 0
	_state_timer = tuning.monster_recover_duration if tuning else 5.5
	_recover_goal = _find_farthest_patrol_point(from_pos)
	_set_nav_target(_recover_goal)
	_set_state(State.RECOVER)

func _set_state(new_state: State) -> void:
	if state == new_state:
		return
	var old := state
	state = new_state
	net_state = int(state)
	state_changed.emit(int(state), int(old))

func _speed_for(base_speed: float) -> float:
	var bonus := (tuning.monster_speed_per_fuse if tuning else 0.28) * float(escalation_level)
	return base_speed + bonus

func _move_along_nav(speed: float, delta: float, path_interval: float) -> void:
	if _path_timer <= 0.0:
		_path_timer = path_interval
	if nav_agent.is_navigation_finished():
		velocity.x = 0.0
		velocity.z = 0.0
		return
	var next_pt := nav_agent.get_next_path_position()
	var to_next := next_pt - global_position
	to_next.y = 0.0
	if to_next.length_squared() < 0.0025:
		velocity.x = 0.0
		velocity.z = 0.0
		return
	var dir := to_next.normalized()
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	_face_toward(global_position + dir, delta)

func _face_toward(world_pos: Vector3, delta: float) -> void:
	var dx := world_pos.x - global_position.x
	var dz := world_pos.z - global_position.z
	if dx * dx + dz * dz < 0.001:
		return
	var target_yaw := atan2(dx, dz)
	var turn := tuning.monster_turn_speed if tuning else 5.5
	rotation.y = lerp_angle(rotation.y, target_yaw, minf(turn * delta, 1.0))

func _set_nav_target(world_pos: Vector3) -> void:
	nav_agent.target_position = world_pos

func _pick_next_patrol_target() -> void:
	if _patrol_points.is_empty():
		return
	var idx := _rng.randi_range(0, _patrol_points.size() - 1)
	if _patrol_points.size() > 1 and idx == _last_patrol_idx:
		idx = (idx + 1) % _patrol_points.size()
	_last_patrol_idx = idx
	_set_nav_target(_patrol_points[idx])

func _find_farthest_patrol_point(from_pos: Vector3) -> Vector3:
	if _patrol_points.is_empty():
		return global_position
	var best := _patrol_points[0]
	var best_d := -1.0
	for p in _patrol_points:
		var d := p.distance_squared_to(from_pos)
		if d > best_d:
			best_d = d
			best = p
	return best

func _gather_targets() -> Array:
	if _target_provider.is_valid():
		var res: Variant = _target_provider.call()
		if res is Array:
			return res
	return []

func _find_best_visible_target(targets: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_dist := INF
	var half_angle_rad := deg_to_rad(tuning.monster_vision_half_angle_deg if tuning else 52.0)
	var base_range := tuning.monster_vision_range if tuning else 5.5
	var fl_range := tuning.monster_vision_range_flashlight if tuning else 11.5
	var fuse_bonus := (tuning.monster_vision_per_fuse if tuning else 0.8) * float(escalation_level)
	var close_r := tuning.monster_close_sense_radius if tuning else 1.35
	var forward := Vector3(sin(rotation.y), 0.0, cos(rotation.y))
	var space := get_world_3d().direct_space_state
	var eye_pos := global_position + Vector3(0.0, EYE_HEIGHT, 0.0)

	for entry in targets:
		if bool(entry.get("downed", false)) or bool(entry.get("grace", false)):
			continue
		var target_pos: Vector3 = entry["pos"]
		var to_target := target_pos - global_position
		var dist := Vector2(to_target.x, to_target.z).length()
		var max_r := (fl_range if bool(entry.get("flashlight_on", false)) else base_range) + fuse_bonus
		if dist > max_r:
			continue
		if dist > close_r:
			var flat := Vector3(to_target.x, 0.0, to_target.z).normalized()
			if acos(clampf(forward.dot(flat), -1.0, 1.0)) > half_angle_rad:
				continue
		if not _has_line_of_sight(space, eye_pos, target_pos + Vector3(0.0, 0.35, 0.0)):
			continue
		if dist < best_dist:
			best_dist = dist
			best = entry
	return best

func _has_line_of_sight(space: PhysicsDirectSpaceState3D, from_pos: Vector3, to_pos: Vector3) -> bool:
	_ray_query.from = from_pos
	_ray_query.to = to_pos
	var hit := space.intersect_ray(_ray_query)
	return hit.is_empty()

func _update_visuals(delta: float, speed: float) -> void:
	if visual == null:
		return
	var move_factor := clampf(speed / 2.2, 0.0, 1.2)
	_anim_phase += delta * lerpf(2.2, 7.8, move_factor)
	visual.position.y = absf(sin(_anim_phase)) * 0.045 * move_factor
	if left_arm != null:
		left_arm.rotation.x = sin(_anim_phase) * 0.42 * move_factor - 0.18
	if right_arm != null:
		right_arm.rotation.x = -sin(_anim_phase) * 0.42 * move_factor - 0.18

	var eye_power := 2.4
	if state == State.CHASE:
		eye_power = 6.5
	elif state == State.INVESTIGATE or state == State.SEARCH:
		eye_power = 4.0
	elif state == State.DORMANT:
		eye_power = 0.8
	for eye in [eye_left, eye_right]:
		if eye != null:
			var mat := eye.material_override as StandardMaterial3D
			if mat != null:
				mat.emission_energy_multiplier = move_toward(mat.emission_energy_multiplier, eye_power, delta * 12.0)

func _update_footsteps(delta: float, speed: float) -> void:
	if speed < 0.35 or not _is_active_round:
		_step_timer = 0.15
		return
	_step_timer -= delta
	if _step_timer <= 0.0:
		var base_int := tuning.monster_step_interval_base if tuning else 0.72
		_step_timer = clampf(base_int * (1.45 / maxf(speed, 0.5)), 0.28, 0.95)
		footstep_triggered.emit(global_position, clampf(speed / 3.0, 0.45, 1.0))
