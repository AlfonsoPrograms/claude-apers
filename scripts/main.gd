extends Node3D

const AVATAR := preload("res://scenes/PlayerAvatar.tscn")
const PORT := 7777

@export var start_mode: GameMode

@onready var players: Node3D = $Players
@onready var level_mount: Node3D = $Level

func _ready() -> void:
	var spawner := MultiplayerSpawner.new()
	spawner.name = "Spawner"
	add_child(spawner)
	spawner.spawn_path = ^"../Players"
	spawner.add_spawnable_scene(AVATAR.resource_path)
	players.child_entered_tree.connect(_on_player_avatar_entered)

	var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
	if xr and xr.is_initialized():
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		get_viewport().use_xr = true
		_match_refresh_rate(xr)
		xr.refresh_rate_changed.connect(func(): _match_refresh_rate(xr))
	else:
		print("OpenXR not initialized")

	ModeManager.mount = level_mount
	if start_mode != null:
		ModeManager.start_mode(start_mode)

func _on_player_avatar_entered(node: Node) -> void:
	# Wait two frames so PlayerAvatar, PlayerRig, and DesktopDebug finish initializing.
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(node):
		return
	var avatar_rig: Variant = node.get("rig")
	if avatar_rig is PlayerRig and is_instance_valid(avatar_rig):
		ModeManager.prepare_rig(avatar_rig as PlayerRig)

func _match_refresh_rate(xr: OpenXRInterface) -> void:
	_apply_rate(xr.get_display_refresh_rate())

func _apply_rate(rate: float) -> void:
	if rate > 0.0:
		Engine.physics_ticks_per_second = int(rate)
# Temporary test controls (keyboard on PC). Replace with your lobby UI later.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_H:
			host()
		elif event.keycode == KEY_J:
			join("127.0.0.1")

func host() -> void:
	var peer := ENetMultiplayerPeer.new()
	peer.create_server(PORT)
	multiplayer.multiplayer_peer = peer
	multiplayer.peer_connected.connect(_spawn_avatar)
	multiplayer.peer_disconnected.connect(_remove_avatar)
	_spawn_avatar(1)

func join(ip: String) -> void:
	var peer := ENetMultiplayerPeer.new()
	peer.create_client(ip, PORT)
	multiplayer.multiplayer_peer = peer

func _spawn_avatar(id: int) -> void:
	var a := AVATAR.instantiate()
	a.name = str(id)   # the avatar reads its authority from its name
	players.add_child(a, true)

func _remove_avatar(id: int) -> void:
	var n := players.get_node_or_null(str(id))
	if n:
		n.queue_free()
