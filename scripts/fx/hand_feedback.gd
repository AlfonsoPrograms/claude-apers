class_name HandFeedback
extends Node
## Tap sound, haptic pulse and a rare dust puff when a hand lands on a surface.
## PlayerAvatar adds this under the local PlayerRig.
## Tag a StaticBody3D (or any parent of it) with metadata "surface" = metal / wood / soft / concrete.
## Untagged surfaces count as concrete.

@export var min_speed := 0.35        # softer contacts are silent (m/s)
@export var max_speed := 5.0         # speed that gives full strength
@export var dust_min_speed := 2.6    # only hard slaps puff
@export var dust_cooldown := 0.3
@export var pool_size := 6
@export var max_distance := 20.0

var _rig: PlayerRig
var _players: Array[AudioStreamPlayer3D] = []
var _dust: Array[CPUParticles3D] = []
var _next := 0
var _next_dust := 0
var _dust_ready_at := 0.0

func _ready() -> void:
	_rig = get_parent() as PlayerRig
	if _rig == null:
		return
	for i in pool_size:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 2.0
		p.max_distance = max_distance
		p.bus = GameSettings.HANDS_BUS
		add_child(p)
		_players.append(p)
	for i in 3:
		var d := _make_dust()
		add_child(d)
		_dust.append(d)
	_rig.hand_hit.connect(_on_hand_hit)

func _on_hand_hit(hand: int, speed: float, collider: Object, point: Vector3, normal: Vector3) -> void:
	if speed < min_speed:
		return
	var k := clampf(inverse_lerp(min_speed, max_speed, speed), 0.0, 1.0)

	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	var surface := _surface_of(collider)
	p.stream = SfxLib.get_sound(StringName("tap_" + String(surface)))
	p.global_position = point
	p.volume_db = lerpf(-17.0, -5.0, k)
	p.pitch_scale = randf_range(0.92, 1.1) * (1.08 if hand == 0 else 1.0)
	p.play()

	if get_viewport().use_xr:
		var c := _rig.left_hand if hand == 0 else _rig.right_hand
		GameSettings.vibrate(c, lerpf(0.15, 0.9, k), 0.04 + 0.05 * k)

	var now := Time.get_ticks_msec() / 1000.0
	if speed >= dust_min_speed and now >= _dust_ready_at:
		_dust_ready_at = now + dust_cooldown
		var d := _dust[_next_dust]
		_next_dust = (_next_dust + 1) % _dust.size()
		d.global_position = point + normal * 0.02
		d.direction = normal
		d.restart()
		d.emitting = true

func _surface_of(collider: Object) -> StringName:
	var node := collider as Node
	while node != null:
		if node.has_meta("surface"):
			return StringName(str(node.get_meta("surface")))
		node = node.get_parent()
	return &"concrete"

func _make_dust() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = 6
	p.lifetime = 0.55
	p.explosiveness = 1.0
	p.spread = 70.0
	p.initial_velocity_min = 0.25
	p.initial_velocity_max = 0.7
	p.gravity = Vector3(0.0, -0.4, 0.0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.2
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := QuadMesh.new()
	quad.size = Vector2(0.05, 0.05)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.vertex_color_use_as_albedo = true
	quad.material = m
	p.mesh = quad
	var g := Gradient.new()
	g.set_color(0, Color(0.75, 0.77, 0.82, 0.5))
	g.set_color(1, Color(0.75, 0.77, 0.82, 0.0))
	p.color_ramp = g
	return p
