class_name GameMode
extends Resource

@export var id: StringName
@export var display_name := ""
@export_enum("lobby", "minigames", "horror", "sandbox") var section := "minigames"
@export var scene: PackedScene
@export var min_players := 1
@export var max_players := 4
@export var flashlight_available := false
@export var win_text := "You escaped!"
