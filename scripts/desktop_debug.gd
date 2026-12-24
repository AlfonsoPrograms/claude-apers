extends Node
# Child of PlayerRig. Does nothing when a headset is running.

@export var eye_height := 1.6
@export var walk_speed := 3.0
@export var sprint_multiplier := 2.0
@export var mouse_sensitivity := 0.0025
@export var hand_side := 0.25
@export var hand_down := 0.5
@export var hand_forward := 0.4

var rig: PlayerRig
var _yaw := 0.0
var _pitch := 0.0
var _active := false

func _ready() -> void:
	rig = get_parent() as PlayerRig
	await rig.ready          # the rig's @onready nodes are not set until its own _ready
	if rig.get_viewport().use_xr:
		return
	_active = true
	rig.debug_desktop = true
	rig.camera.position = Vector3(0, eye_height, 0)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	print("Desktop debug: WASD move, Shift sprint, Space jump, mouse look, LMB right trigger, RMB left trigger, E/Q grips, F1 flashlight availability, Esc free mouse")

func _physics_process(_delta: float) -> void:
	if not _active:
		return
	var dir := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W): dir.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S): dir.y += 1.0
	if Input.is_physical_key_pressed(KEY_A): dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D): dir.x += 1.0
	var speed := walk_speed
	if Input.is_physical_key_pressed(KEY_SHIFT):
		speed *= sprint_multiplier
	var yaw_basis := Basis(Vector3.UP, _yaw)
	rig.debug_wish = yaw_basis * Vector3(dir.x, 0.0, dir.y).normalized() * speed
	if Input.is_physical_key_pressed(KEY_SPACE):
		rig.debug_jump = true

func _process(_delta: float) -> void:
	if not _active:
		return
	rig.camera.rotation = Vector3(_pitch, _yaw, 0.0)
	# Simulated hands sit in front of and below the head, turning with it
	var yb := Basis(Vector3.UP, _yaw)
	var head := rig.camera.position
	rig.left_hand.transform = Transform3D(yb, head + yb * Vector3(-hand_side, -hand_down, -hand_forward))
	rig.right_hand.transform = Transform3D(yb, head + yb * Vector3(hand_side, -hand_down, -hand_forward))

func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

	if event is InputEventMouseMotion and captured:
		_yaw -= event.relative.x * mouse_sensitivity
		_pitch = clampf(_pitch - event.relative.y * mouse_sensitivity, -1.5, 1.5)

	elif event is InputEventMouseButton:
		if not captured:
			if event.pressed:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED   # first click only recaptures
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			_fire(rig.right_hand, "trigger_click", event.pressed)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_fire(rig.left_hand, "trigger_click", event.pressed)

	elif event is InputEventKey:
		match event.keycode:
			KEY_E: _fire(rig.right_hand, "grip_click", event.pressed)
			KEY_Q: _fire(rig.left_hand, "grip_click", event.pressed)
			KEY_ESCAPE:
				if event.pressed:
					Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			KEY_F1:
				if event.pressed:
					_toggle_flashlight_available()
			KEY_M:
				if event.pressed:
					VoiceChat.toggle_mic_mute()
			KEY_L:
				if event.pressed:
					VoiceChat.toggle_loopback()

# Emits the same signals a real controller would
func _fire(hand: XRController3D, action: String, pressed: bool) -> void:
	if pressed:
		hand.button_pressed.emit(action)
	else:
		hand.button_released.emit(action)

func _toggle_flashlight_available() -> void:
	var fl := get_tree().get_first_node_in_group("flashlight") as Flashlight
	if fl:
		fl.is_flashlight_available = not fl.is_flashlight_available
		print("Flashlight available: ", fl.is_flashlight_available)
