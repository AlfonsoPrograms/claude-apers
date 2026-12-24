extends Node3D
## Room where players host, join, and return to after a round.

@warning_ignore("unused_signal")
signal finished(result: StringName)

@onready var spawn_points_root: Node3D = $SpawnPoints

func get_spawn_points() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for child in spawn_points_root.get_children():
		if child is Node3D:
			out.append(child)
	return out
