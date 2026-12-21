class_name FlickerPanel
extends MeshInstance3D
## Emissive flicker at a low update rate. Much cheaper than a real shadow-casting light.

@export var base_energy := 1.6
@export var flicker_chance := 0.15
@export var dim_min := 0.05
@export var dim_max := 0.55
@export var update_hz := 12.0
@export var active_radius := 25.0
@export var linked_light: Light3D

var _mat: StandardMaterial3D
var _acc := 0.0
var _light_base := 1.0

func _ready() -> void:
	var src := get_active_material(0) as StandardMaterial3D
	_mat = (src.duplicate() as StandardMaterial3D) if src != null else StandardMaterial3D.new()
	_mat.emission_enabled = true
	material_override = _mat
	if linked_light != null:
		_light_base = linked_light.light_energy
	_acc = randf() / update_hz

func _process(delta: float) -> void:
	_acc += delta
	if _acc < 1.0 / update_hz:
		return
	_acc = 0.0
	var cam := get_viewport().get_camera_3d()
	if cam != null and cam.global_position.distance_to(global_position) > active_radius:
		return
	var f := 1.0
	if randf() < flicker_chance:
		f = randf_range(dim_min, dim_max)
	_mat.emission_energy_multiplier = base_energy * f
	if linked_light != null:
		linked_light.light_energy = _light_base * f
