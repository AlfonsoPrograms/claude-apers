class_name HorrorInteractable
extends Node3D

## Lightweight proximity + grip_click interactable (no physics grabbing).
## Used for fuse pickups and generator fuse sockets.

enum Kind { FUSE, SOCKET }

@export var kind: Kind = Kind.FUSE
@export var item_id := 0

@onready var visual: Node3D = get_node_or_null("Visual")
@onready var highlight_mesh: MeshInstance3D = get_node_or_null("Highlight")

var active := true
var filled := false
var _highlighted := false

func set_active_state(is_active: bool) -> void:
	active = is_active
	if visual != null:
		visual.visible = is_active
	if not is_active and highlight_mesh != null:
		highlight_mesh.visible = false

func set_filled_state(is_filled: bool) -> void:
	filled = is_filled
	var indicator := get_node_or_null("Indicator") as MeshInstance3D
	if indicator != null:
		var mat := indicator.material_override as StandardMaterial3D
		if mat != null:
			var c := Color(0.15, 0.95, 0.35) if is_filled else Color(0.95, 0.38, 0.1)
			mat.albedo_color = c
			mat.emission = c

func set_highlighted(on: bool) -> void:
	if _highlighted == on:
		return
	_highlighted = on
	if highlight_mesh != null:
		highlight_mesh.visible = on and active
