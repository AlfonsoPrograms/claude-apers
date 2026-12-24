class_name PlayerRig
extends CharacterBody3D

@export_group("Movement")
@export var max_jump_speed := 8.0
@export var launch_multiplier := 1.15
@export var velocity_limit := 0.2       # releases slower than this (m/s) give no launch
@export var history_size := 8
@export var gravity := 9.8
@export var air_drag := 0.3
@export var ground_friction := 8.0      # higher = grippier floor

@export_group("Body and hands")
@export var body_radius := 0.15
@export var body_height := 0.6
@export var body_center_below_head := 0.25   # eye height above floor = this + body_height / 2
@export var hand_radius := 0.05
@export var hand_offset := Vector3(0, 0, 0.05)   # sphere sits slightly behind the controller origin
@export_flags_3d_physics var world_mask := 1

@onready var origin: XROrigin3D = $XROrigin3D
@onready var camera: XRCamera3D = $XROrigin3D/XRCamera3D
@onready var left_hand: XRController3D = $XROrigin3D/LeftHand
@onready var right_hand: XRController3D = $XROrigin3D/RightHand
@onready var body_shape: CollisionShape3D = $CollisionShape3D

var locomotion_enabled := true
var debug_desktop := false
var debug_wish := Vector3.ZERO     # horizontal velocity requested by DesktopDebug
var debug_jump := false
@export var debug_jump_speed := 4.0
signal hand_hit(hand: int, speed: float, collider: Object, point: Vector3, normal: Vector3)
var _hand_was_touching: Array[bool] = [false, false]

var _hands: Array[XRController3D] = []
var _followers: Array[CharacterBody3D] = []
var _touching: Array[bool] = [false, false]
var _hand_seen: Array[bool] = [false, false]   # true once a controller has reported a position

var _history: Array[Vector3] = []
var _hist_idx := 0
var _avg := Vector3.ZERO
var _prev_pos := Vector3.ZERO
var _was_touching := false

func _ready() -> void:
	add_to_group("player_rig")
	motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
	collision_layer = 2
	collision_mask = world_mask

	var capsule := CapsuleShape3D.new()
	capsule.radius = body_radius
	capsule.height = maxf(body_height, body_radius * 2.0)
	body_shape.shape = capsule

	camera.current = true
	_hands = [left_hand, right_hand]
	for i in 2:
		_followers.append(_make_follower())
	reset_followers()

	_history.resize(history_size)
	_history.fill(Vector3.ZERO)
	_prev_pos = global_position

func _make_follower() -> CharacterBody3D:
	var f := CharacterBody3D.new()
	f.top_level = true             # must not inherit the body's movement
	f.collision_layer = 0          # nothing collides with it
	f.collision_mask = world_mask  # it only collides with the world
	f.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	var cs := CollisionShape3D.new()
	var s := SphereShape3D.new()
	s.radius = hand_radius
	cs.shape = s
	f.add_child(cs)
	add_child(f)
	return f

func _target(i: int) -> Vector3:
	if not _hand_seen[i]:
		if debug_desktop or _hands[i].get_has_tracking_data():
			_hand_seen[i] = true
		else:
			# A controller that is still asleep sits at the tracking origin, far below the
			# gorilla-sized player's floor. Hold the hand at the body until it wakes up.
			return body_shape.global_position
	return _hands[i].global_transform * hand_offset

# Call after teleporting the rig so followers don't drag through geometry.
# Each hand travels out from the body, so a floor or wall in between stops it on the player's side.
func reset_followers() -> void:
	for i in 2:
		_followers[i].global_position = body_shape.global_position
		_followers[i].move_and_collide(_target(i) - body_shape.global_position, false, 0.0000001, true)
	_prev_pos = global_position

# Teleports the rig so the bottom of its capsule rests at world position pos.
func teleport_to(pos: Vector3) -> void:
	var cam_local := origin.position + camera.position
	var bottom_offset_y := cam_local.y - body_center_below_head - body_height * 0.5
	global_position = Vector3(pos.x - cam_local.x, pos.y - bottom_offset_y, pos.z - cam_local.z)
	# Real arms hang lower than this body is tall. Start standing on the hands instead of
	# with them under the floor.
	if not debug_desktop:
		var lift := 0.0
		for i in 2:
			if _hands[i].get_has_tracking_data():
				lift = maxf(lift, pos.y + hand_radius - _target(i).y)
		global_position.y += lift
	body_shape.global_position = camera.global_position - Vector3(0, body_center_below_head, 0)
	velocity = Vector3.ZERO
	_was_touching = false
	_avg = Vector3.ZERO
	_history.fill(Vector3.ZERO)
	reset_followers()

# Read-only world position of controller hand i (0 = left, 1 = right).
func get_hand_world_position(i: int) -> Vector3:
	if i < 0 or i >= _hands.size():
		return global_position
	return _hands[i].global_position

# Hand as other players see it: stops at surfaces instead of clipping through
func hand_visual_xf(i: int) -> Transform3D:
	return Transform3D(_hands[i].transform.basis, origin.to_local(_followers[i].global_position))

func _move_followers(stick: bool, delta: float) -> void:
	delta = clampf(delta, 0.0005, 1.0)
	var extra := Vector3.DOWN * 2.0 * gravity * delta * delta if stick else Vector3.ZERO
	for i in 2:
		var f := _followers[i]
		var motion := (_target(i) - f.global_position) + extra
		var col := f.move_and_collide(motion, false, 0.0000001, true)
		var touching := col != null
		if touching and not _hand_was_touching[i]:
			hand_hit.emit(i, motion.length() / delta, col.get_collider(), col.get_position(), col.get_normal())
		_hand_was_touching[i] = touching
		_touching[i] = touching

func _physics_process(delta: float) -> void:
	# Capsule hangs under the headset, follows it in all axes
	body_shape.global_position = camera.global_position - Vector3(0, body_center_below_head, 0)

	if not locomotion_enabled:
		velocity = Vector3.ZERO
		debug_jump = false
		reset_followers()
		return

	_move_followers(true, delta)

	if debug_desktop:
		velocity.x = debug_wish.x
		velocity.z = debug_wish.z
		velocity.y -= gravity * delta
		if debug_jump and is_on_floor():
			velocity.y = debug_jump_speed
		debug_jump = false
		move_and_slide()
		reset_followers()    # keeps replicated hands where the simulated hands are
		return

	# Gap between where each touching hand is held and where your real hand is
	var movement := Vector3.ZERO
	var count := 0
	for i in 2:
		if _touching[i]:
			movement += _followers[i].global_position - _target(i)
			count += 1

	if count > 0:
		velocity = (movement / count) / delta
		_was_touching = true
	else:
		var launched := false
		if _was_touching:
			_was_touching = false
			launched = true
			if _avg.length() > velocity_limit:
				velocity = (_avg * launch_multiplier).limit_length(max_jump_speed)
			else:
				velocity = Vector3.ZERO

		velocity.y -= gravity * delta
		if not launched and is_on_floor():
			var k := exp(-ground_friction * delta)
			velocity.x *= k
			velocity.z *= k
		else:
			velocity *= 1.0 - air_drag * delta

	move_and_slide()
	_move_followers(false, delta)
	_store_velocity(delta)

func _store_velocity(delta: float) -> void:
	_hist_idx = (_hist_idx + 1) % history_size
	var cur := (global_position - _prev_pos) / delta
	_avg += (cur - _history[_hist_idx]) / float(history_size)
	_history[_hist_idx] = cur
	_prev_pos = global_position
