class_name SmilerModel
extends Node3D
## The Dreamcore monster's body, modelled and animated in Blender (art/blender/build_smiler.py).
## It is built at half size and shown twice as large: 3.5 m tall.

const CLIPS: Array[StringName] = [&"stand", &"stare", &"wave", &"creep", &"sprint", &"unfold", &"lunge", &"peek"]
const ONE_SHOTS: Array[StringName] = [&"unfold", &"lunge"]
const CREEP_SPEED := 2.0      # ground speed (m/s) each animation was made for
const SPRINT_SPEED := 23.0
const SIZE := 2.0

var anim: AnimationPlayer
var watched := Vector3.INF     # the point the head turns to

var _skeleton: Skeleton3D
var _look: HorrorMonsterModel.HeadLook
var _glow: ShaderMaterial

func _ready() -> void:
	scale = Vector3.ONE * SIZE
	var root := (load("res://models/smiler/smiler.glb") as PackedScene).instantiate()
	add_child(root)
	_skeleton = root.find_children("*", "Skeleton3D", true, false)[0]
	anim = root.find_children("*", "AnimationPlayer", true, false)[0]
	for n in CLIPS:
		anim.get_animation(n).loop_mode = Animation.LOOP_NONE if n in ONE_SHOTS else Animation.LOOP_LINEAR
	anim.playback_default_blend_time = 0.15
	var skin := StandardMaterial3D.new()
	skin.albedo_texture = load("res://models/smiler/smiler.png")
	skin.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	skin.roughness = 0.75
	skin.metallic_specular = 0.2
	_glow = ShaderMaterial.new()
	_glow.shader = preload("res://modes/dreamcore/dream_glow.gdshader")
	_glow.set_shader_parameter("fade_color", DreamCycle.NIGHT_FOG)
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var is_glow := String(mi.name).contains("Glow")
		mi.material_override = _glow if is_glow else skin
		mi.custom_aabb = AABB(Vector3(-1.5, -0.4, -1.5), Vector3(3.0, 2.9, 3.0))   # poses reach outside the rest shape
		if is_glow:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_look = HorrorMonsterModel.HeadLook.new()
	_skeleton.add_child(_look)
	anim.play(&"stand")

func head_position() -> Vector3:
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(_skeleton.find_bone("head")).origin

func set_night(night: float) -> void:
	_glow.set_shader_parameter("power", lerpf(0.95, 0.85, night))
	_glow.set_shader_parameter("grow", lerpf(0.0, 0.0016, night))
	_glow.set_shader_parameter("fade_from", lerpf(500.0, 34.0, night))
	_glow.set_shader_parameter("fade_to", lerpf(900.0, 60.0, night))

func show_clip(clip: StringName, speed: float) -> void:
	_look.target = watched
	if anim.current_animation != clip and anim.assigned_animation != clip:
		anim.play(clip)
	match clip:
		&"creep":
			anim.speed_scale = clampf(speed / CREEP_SPEED, 0.4, 2.5)
		&"sprint":
			anim.speed_scale = clampf(speed / SPRINT_SPEED, 0.6, 1.5)
		_:
			anim.speed_scale = 1.0
