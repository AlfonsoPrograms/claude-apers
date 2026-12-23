class_name HorrorMonsterModel
extends Node3D
## The Chase monster's body, modelled and animated in Blender (art/blender/build_monster.py).
## Runs on every peer from the replicated state and speed, so it needs no extra network traffic.

const MODEL_PATH := "res://models/monster/monster.glb"
const ATLAS_PATH := "res://models/monster/monster.png"
const LOOPS := ["dormant", "idle", "walk", "search", "chase"]

# Ground speed (m/s) each animation was made for. Played faster or slower to match, so feet don't slide.
const WALK_SPEED := 1.25
const SEARCH_SPEED := 0.64
const CHASE_SPEED := 3.1
const GALLOP_ABOVE := 2.2     # outside a chase it only drops to all fours above this speed
const LOOK_RANGE := 14.0

# The eyes ignore the fog and grow slightly with distance: in a dark hallway you see them first.
const EYE_SHADER := """
shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;
uniform vec3 tint : source_color = vec3(1.0, 0.72, 0.36);
uniform float power = 1.0;
varying float fade;
void vertex() {
	float d = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	VERTEX += NORMAL * clamp(d - 1.5, 0.0, 12.0) * 0.0035;
	fade = 1.0 - smoothstep(11.0, 17.0, d);
}
void fragment() {
	ALBEDO = tint * power * fade;
}
"""

var anim: AnimationPlayer
var skeleton: Skeleton3D

var _look: HeadLook
var _eye_mat: ShaderMaterial
var _eye_power := 0.2
var _eye_goal := 0.2
var _state := -1
var _one_shot := false

## Turns the head toward a point after the animation has posed it.
class HeadLook extends SkeletonModifier3D:
	var target := Vector3.INF
	var weight := 0.0
	var _dir := Vector3.BACK
	const MAX_ANGLE := 1.15

	func _process_modification_with_delta(delta: float) -> void:
		var sk := get_skeleton()
		var bone := sk.find_bone("head")
		weight = move_toward(weight, 1.0 if target.is_finite() else 0.0, delta * 5.0)
		var pose := sk.get_bone_global_pose(bone)
		var fwd := (pose.basis * sk.get_bone_global_rest(bone).basis.inverse() * Vector3.BACK).normalized()
		if weight <= 0.0:
			_dir = fwd
			return
		if target.is_finite():
			var to := (sk.global_transform.affine_inverse() * target - pose.origin).normalized()
			_dir = _dir.slerp(to, 1.0 - exp(-14.0 * delta)) if _dir.dot(to) > -0.99 else to
		if fwd.dot(_dir) < -0.99:
			return
		var turn := Quaternion(fwd, _dir.normalized()).normalized()
		var angle := turn.get_angle()
		if angle < 0.001:
			return
		turn = Quaternion(turn.get_axis().normalized(), minf(angle, MAX_ANGLE) * weight)
		pose.basis = Basis(turn) * pose.basis
		sk.set_bone_global_pose(bone, pose)

func _ready() -> void:
	var root := (load(MODEL_PATH) as PackedScene).instantiate()
	add_child(root)
	skeleton = root.find_children("*", "Skeleton3D", true, false)[0]
	anim = root.find_children("*", "AnimationPlayer", true, false)[0]
	for n in LOOPS:
		anim.get_animation(n).loop_mode = Animation.LOOP_LINEAR
	anim.playback_default_blend_time = 0.25
	anim.animation_finished.connect(func(_n: StringName) -> void: _one_shot = false)

	var skin := StandardMaterial3D.new()
	skin.albedo_texture = load(ATLAS_PATH)
	skin.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	skin.roughness = 0.9
	skin.metallic_specular = 0.25
	var shader := Shader.new()
	shader.code = EYE_SHADER
	_eye_mat = ShaderMaterial.new()
	_eye_mat.shader = shader
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var is_eyes := String(mi.name).contains("Eyes")
		mi.material_override = _eye_mat if is_eyes else skin
		mi.custom_aabb = AABB(Vector3(-1.4, -0.3, -1.4), Vector3(2.8, 2.7, 2.8))   # poses reach outside the rest shape
		if is_eyes:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_look = HeadLook.new()
	skeleton.add_child(_look)
	anim.play(&"dormant")

func _process(delta: float) -> void:
	_eye_power = move_toward(_eye_power, _eye_goal, delta * 4.0)
	_eye_mat.set_shader_parameter("power", _eye_power)
	_look.target = _nearest_head() if _state == HorrorMonster.State.CHASE or _one_shot else Vector3.INF

func show_state(state: int, speed: float) -> void:
	if state != _state:
		var was := _state
		_state = state
		match state:
			HorrorMonster.State.CHASE:
				_play_once(&"roar", 0.06)
			HorrorMonster.State.RECOVER:
				if was == HorrorMonster.State.CHASE:
					_play_once(&"attack", 0.05)
			HorrorMonster.State.DORMANT:
				_one_shot = false
		_eye_goal = _eye_power_for(state)
	if _one_shot:
		return

	var clip := &"idle"
	var rate := 1.0
	if state == HorrorMonster.State.DORMANT:
		clip = &"dormant"
	elif speed > 0.15:
		if state == HorrorMonster.State.CHASE or (speed > GALLOP_ABOVE and state != HorrorMonster.State.SEARCH):
			clip = &"chase"
			rate = speed / CHASE_SPEED
		elif state == HorrorMonster.State.SEARCH:
			clip = &"search"
			rate = speed / SEARCH_SPEED
		else:
			clip = &"walk"
			rate = speed / WALK_SPEED
	if anim.current_animation != clip:
		anim.play(clip)
	anim.speed_scale = clampf(rate, 0.5, 2.0)

func _play_once(clip: StringName, blend: float) -> void:
	_one_shot = true
	anim.speed_scale = 1.0
	anim.play(clip, blend)

func _eye_power_for(state: int) -> float:
	match state:
		HorrorMonster.State.DORMANT:
			return 0.12
		HorrorMonster.State.CHASE:
			return 1.6
		HorrorMonster.State.INVESTIGATE, HorrorMonster.State.SEARCH:
			return 1.0
	return 0.7

func _nearest_head() -> Vector3:
	var best := Vector3.INF
	var best_d := LOOK_RANGE
	for a in get_tree().get_nodes_in_group("avatars"):
		var p: Vector3 = a.head_vis.global_position
		var d := p.distance_to(global_position)
		if d < best_d:
			best_d = d
			best = p
	return best
