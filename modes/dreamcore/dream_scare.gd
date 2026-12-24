class_name DreamScare
extends Node3D
## The last thing you see when it gets you: its face, right in front of yours.
## Only the caught player sees it. The face moves, the camera never does, and nothing flashes.

const FROM := 2.6                    # metres in front of the eyes
const TO := 0.70
const RUSH_TIME := 0.16
const LEAN := 0.16                   # keeps coming closer after that, slowly
const FOLLOW := 9.0                  # stays in view when the player looks away
const BIGGER := 1.6                  # fills the view without coming uncomfortably close
const CHIN := 0.3                    # from the head bone up to the middle of the face
const LAYER := 1 << 9                # its own light, so the grass and walls stay dark

var camera: Camera3D
var _model: SmilerModel
var _light: OmniLight3D
var _time := 0.0
var _dir := Vector3.FORWARD

func _ready() -> void:
	process_priority = 100               # after the animation has posed the head
	_model = SmilerModel.new()
	add_child(_model)
	_model.scale *= BIGGER
	_model.set_night(0.0)
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		mi.layers = LAYER
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.82, 0.7)
	_light.light_energy = 0.42
	_light.light_specular = 0.0
	_light.omni_range = 3.0
	_light.light_cull_mask = LAYER
	add_child(_light)
	_dir = -camera.global_basis.z
	_place()

func _process(delta: float) -> void:
	if not is_instance_valid(camera):
		queue_free()
		return
	_time += delta
	_dir = _dir.slerp(-camera.global_basis.z, 1.0 - exp(-FOLLOW * delta)).normalized()
	_place()

func _place() -> void:
	var eyes := camera.global_position
	var near := lerpf(FROM, TO, 1.0 - pow(1.0 - minf(_time / RUSH_TIME, 1.0), 3.0)) - LEAN * maxf(_time - RUSH_TIME, 0.0)
	var face := eyes + _dir * maxf(near, 0.5) + Vector3(sin(_time * 53.0), sin(_time * 67.0), 0.0) * 0.012   # it trembles
	_model.watched = eyes
	_model.show_clip(&"lunge", 0.0)
	_model.global_rotation = Vector3(0.0, atan2(-_dir.x, -_dir.z), 0.0)
	_model.global_position += face + Vector3.DOWN * CHIN - _model.head_position()
	_light.global_position = eyes + _dir * 0.1 + Vector3.DOWN * 0.4      # lit from below
