extends Node3D

@warning_ignore("unused_signal")
signal finished(result: StringName)

@onready var spawn_points_root: Node3D = $SpawnPoints

func get_spawn_points() -> Array[Node3D]:
	var result: Array[Node3D] = []
	for child in spawn_points_root.get_children():
		if child is Node3D:
			result.append(child)
	return result
