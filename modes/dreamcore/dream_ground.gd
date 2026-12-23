class_name DreamGround
extends StaticBody3D
## The hills. Keeps the heights the mesh was made from, so the monster can walk on them
## without asking the physics engine.

@export var cell := 3.0
@export var side := 0                    # points along one edge
@export var heights: PackedFloat32Array

func height_at(x: float, z: float) -> float:
	var half := (side - 1) * cell * 0.5
	var fx := clampf((x + half) / cell, 0.0, side - 1.001)
	var fz := clampf((z + half) / cell, 0.0, side - 1.001)
	var i := int(fx)
	var j := int(fz)
	fx -= i
	fz -= j
	var a := heights[j * side + i]
	var b := heights[j * side + i + 1]
	var c := heights[(j + 1) * side + i]
	var d := heights[(j + 1) * side + i + 1]
	# The same two triangles the mesh uses
	if fx + fz <= 1.0:
		return a + (b - a) * fx + (c - a) * fz
	return d + (c - d) * (1.0 - fx) + (b - d) * (1.0 - fz)

func on_ground(p: Vector3) -> Vector3:
	return Vector3(p.x, height_at(p.x, p.z), p.z)

# True if no hill blocks the line between two points.
func can_see(from: Vector3, to: Vector3) -> bool:
	var steps := int(from.distance_to(to) / 4.0)
	for i in range(1, steps):
		var p := from.lerp(to, float(i) / steps)
		if height_at(p.x, p.z) > p.y:
			return false
	return true
