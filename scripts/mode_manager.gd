extends Node

signal mode_started(mode: GameMode)
signal mode_ended(mode: GameMode)

var current: GameMode
var _instance: Node

func start_mode(mode: GameMode) -> void:
	end_mode()
	current = mode
	_instance = mode.scene.instantiate()
	get_tree().current_scene.add_child(_instance)
	_set_flashlight(mode.flashlight_available)
	mode_started.emit(mode)

func end_mode() -> void:
	if _instance:
		_instance.queue_free()
		_instance = null
	_set_flashlight(false)
	if current:
		var ended := current
		current = null
		mode_ended.emit(ended)

func _set_flashlight(available: bool) -> void:
	var fl := get_tree().get_first_node_in_group("flashlight") as Flashlight
	if fl:
		fl.is_flashlight_available = available
