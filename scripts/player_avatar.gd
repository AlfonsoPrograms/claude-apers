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
var model: GorillaModel

var rig: PlayerRig
var _snapped := false

func _enter_tree() -> void:
	set_multiplayer_authority(name.to_int())
	var cfg := SceneReplicationConfig.new()
	for p in [^".:net_xf", ^".:net_head", ^".:net_left", ^".:net_right"]:
		cfg.add_property(p)
		cfg.property_set_spawn(p, false)
		cfg.property_set_replication_mode(p, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	var sync_node := $MultiplayerSynchronizer as MultiplayerSynchronizer
	sync_node.replication_config = cfg
	sync_node.replication_interval = SEND_INTERVAL

func _ready() -> void:
	if is_multiplayer_authority():
		rig = RIG_SCENE.instantiate()
		# Not a child of this node, otherwise the avatar following the rig would loop
		get_tree().current_scene.add_child(rig)
		rig.add_child(HandFeedback.new())
		body_vis.hide()
		head_vis.hide()   # camera would be inside it
		
	else:
		VoiceChat.register_avatar(name.to_int(), head_vis)
	model = GorillaModel.new()
	model.name = "GorillaModel"
	model.is_local = is_multiplayer_authority()
	model.fur_color = Color.from_hsv(fposmod(float(name.to_int()) * 0.173, 1.0), 0.6, 0.75)
	add_child(model)
	for n in [body_vis, head_vis, left_vis, right_vis]:
		n.hide()   # old primitive gorilla, replaced by GorillaModel

func _exit_tree() -> void:
	VoiceChat.unregister_avatar(name.to_int())
	if rig and is_instance_valid(rig):
		rig.queue_free()

func _process(delta: float) -> void:
	if is_multiplayer_authority():
		if rig == null:
			return
		global_transform = rig.origin.global_transform
		net_xf = global_transform
		net_head = rig.camera.transform
		net_left = rig.hand_visual_xf(0)
		net_right = rig.hand_visual_xf(1)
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

func _update_model(delta: float) -> void:
	var vc = get_node_or_null("/root/VoiceChat")
	if vc != null:
		model.voice_level = vc.local_level if is_multiplayer_authority() else vc.get_level(name.to_int())
	model.update_pose(head_vis.transform, left_vis.transform, right_vis.transform, delta)

func _place_body() -> void:
	# Torso hangs under the head and follows head yaw only
	body_vis.position = head_vis.position + Vector3(0, -0.45, 0)
	body_vis.rotation.y = head_vis.transform.basis.get_euler().y
