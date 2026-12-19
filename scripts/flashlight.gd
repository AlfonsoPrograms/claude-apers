class_name Flashlight
extends SpotLight3D

signal state_changed(is_on: bool)

@export var left_controller: XRController3D    # assign LeftHand
@export var right_controller: XRController3D   # assign RightHand
@export var trigger_action := "trigger_click"

# Set by your game mode logic (e.g. true when horror mode starts)
var is_flashlight_available := false:
	set(value):
		is_flashlight_available = value
		if not value and is_flashlight_on:
			is_flashlight_on = false   # taken away while on, force it off

var is_flashlight_on := false:
	set(value):
		if value and not is_flashlight_available:
			value = false              # cannot switch on when unavailable
		if value == is_flashlight_on:
			return
		is_flashlight_on = value
		visible = value
		state_changed.emit(value)

func _ready() -> void:
	add_to_group("flashlight")
	visible = false
	left_controller.button_pressed.connect(_on_button_pressed.bind(left_controller))
	right_controller.button_pressed.connect(_on_button_pressed.bind(right_controller))

func _on_button_pressed(action: String, controller: XRController3D) -> void:
	if action != trigger_action:
		return
	if is_flashlight_available:
		is_flashlight_on = not is_flashlight_on
	else:
		if get_viewport().use_xr:
			controller.trigger_haptic_pulse("haptic", 0.0, 0.3, 0.08, 0.0)
