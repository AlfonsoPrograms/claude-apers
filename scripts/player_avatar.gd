extends Node3D

const RIG_SCENE := preload("res://scenes/PlayerRig.tscn")
const SEND_INTERVAL := 0.04   # 25 Hz
const SMOOTHING := 20.0

@onready var body_vis: Node3D = $Body
@onready var head_vis: Node3D = $Head
@onready var left_vis: Node3D = $LeftHand
@onready var right_vis: Node3D = $RightHand

# Replicated from the owner. Head and hands are relative to the avatar root.
var net_xf := Transform3D.IDENTITY
var net_head := Transform3D.IDENTITY
var net_left := Transform3D.IDENTITY
var net_right := Transform3D.IDENTITY
var net_fingers := Vector4.ZERO   # left trigger, left grip, right trigger, right grip
var net_flashlight := false       # lets the host's monster notice this player's light
var model: GorillaModel
var _flashlight: Flashlight
var _tag: NameTag                 # other players only

var rig: PlayerRig
var _owns_rig := false
var _is_local := false   # fixed at spawn, so our hands keep moving while a connection is being made
var _snapped := false

func _enter_tree() -> void:
	set_multiplayer_authority(name.to_int())
	var cfg := SceneReplicationConfig.new()
	for p in [^".:net_xf", ^".:net_head", ^".:net_left", ^".:net_right", ^".:net_fingers", ^".:net_flashlight"]:
		cfg.add_property(p)
		cfg.property_set_spawn(p, false)
		cfg.property_set_replication_mode(p, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	var sync_node := $MultiplayerSynchronizer as MultiplayerSynchronizer
	sync_node.replication_config = cfg
	sync_node.replication_interval = SEND_INTERVAL

func _ready() -> void:
	add_to_group("avatars")
	_is_local = is_multiplayer_authority()
	if _is_local:
		# main.gd normally provides the rig and keeps it when the avatar is replaced
		rig = get_tree().get_first_node_in_group("player_rig") as PlayerRig
		if rig == null:
			_owns_rig = true
			rig = RIG_SCENE.instantiate()
			# Not a child of this node, otherwise the avatar following the rig would loop
			get_tree().current_scene.add_child(rig)
			rig.add_child(HandFeedback.new())
		_flashlight = rig.find_child("Flashlight", true, false) as Flashlight
		body_vis.hide()
		head_vis.hide()   # camera would be inside it
		
	else:
		VoiceChat.register_avatar(name.to_int(), head_vis)
	model = GorillaModel.new()
	model.name = "GorillaModel"
	model.is_local = _is_local
	var session := get_tree().get_first_node_in_group("session")
	if session != null:
		model.fur_color = session.color_of(name.to_int())
	add_child(model)
	if not _is_local:
		_tag = NameTag.new()
		_tag.top_level = true
		_tag.hide()   # until we know where they are
		add_child(_tag)
		if session != null:
			set_tag(session.name_of(name.to_int()), session.badges_of(name.to_int()))
	for n in [body_vis, head_vis, left_vis, right_vis]:
		n.hide()   # old primitive gorilla, replaced by GorillaModel

func set_fur(color: Color) -> void:
	model.fur_color = color

func set_tag(player_name: String, badges: Array[String]) -> void:
	if _tag != null:
		_tag.show_player(player_name, badges)

func _exit_tree() -> void:
	VoiceChat.unregister_avatar(name.to_int())
	if _owns_rig and is_instance_valid(rig):
		rig.queue_free()

func _process(delta: float) -> void:
	if _is_local:
		if not is_instance_valid(rig):
			return
		global_transform = rig.origin.global_transform
		net_xf = global_transform
		net_head = rig.camera.transform
		net_left = rig.hand_visual_xf(0)
		net_right = rig.hand_visual_xf(1)
		net_fingers = _read_fingers()
		net_flashlight = _flashlight != null and _flashlight.is_flashlight_on
		head_vis.transform = net_head
		left_vis.transform = net_left
		right_vis.transform = net_right
		_update_model(delta)
	else:
		if not _snapped:
			if net_xf == Transform3D.IDENTITY:
				return   # nothing received yet
			global_transform = net_xf
			head_vis.transform = net_head
			left_vis.transform = net_left
			right_vis.transform = net_right
			_snapped = true
		var w := 1.0 - exp(-SMOOTHING * delta)
		global_transform = global_transform.interpolate_with(net_xf, w)
		head_vis.transform = head_vis.transform.interpolate_with(net_head, w)
		left_vis.transform = left_vis.transform.interpolate_with(net_left, w)
		right_vis.transform = right_vis.transform.interpolate_with(net_right, w)
		_place_body()
		_update_model(delta)
		_tag.follow(head_vis.global_position)
		_tag.show()

func _read_fingers() -> Vector4:
	if rig.debug_desktop:
		# mouse buttons are the triggers, Q and E the grips
		var held := Vector4(float(Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)), float(Input.is_physical_key_pressed(KEY_Q)),
				float(Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)), float(Input.is_physical_key_pressed(KEY_E)))
		return held
	return Vector4(rig.left_hand.get_float("trigger"), rig.left_hand.get_float("grip"),
			rig.right_hand.get_float("trigger"), rig.right_hand.get_float("grip"))

func _update_model(delta: float) -> void:
	var vc = get_node_or_null("/root/VoiceChat")
	if vc != null:
		model.voice_level = vc.local_level if _is_local else vc.get_level(name.to_int())
	model.fingers = net_fingers
	model.update_pose(head_vis.transform, left_vis.transform, right_vis.transform, delta)

func _place_body() -> void:
	# Torso hangs under the head and follows head yaw only
	body_vis.position = head_vis.position + Vector3(0, -0.45, 0)
	body_vis.rotation.y = head_vis.transform.basis.get_euler().y
