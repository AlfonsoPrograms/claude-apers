extends Node

signal mode_started(mode: GameMode)
signal mode_ended(mode: GameMode)
signal mode_finished(mode: GameMode, result: StringName)   # the mode says its round is over

const DEFAULT_FADE_DURATION := 0.35
const FADE_QUAD_NAME := "ModeFadeQuad"
const FADE_QUAD_DISTANCE := 0.2
const FADE_QUAD_SIZE := Vector2(2.0, 2.0)
const FADE_RENDER_PRIORITY := 127

var mount: Node
var current: GameMode

var _instance: Node
var _busy := false
var _slot := 0
var _generation := 0   # counts loads and moves, so an older one stops when a newer one starts
var _fade_id := 0      # the newest fade wins

# Fades out, swaps the mode, fades back in.
func start_mode(mode: GameMode, slot: int = 0) -> void:
	if await load_mode(mode, slot):
		await reveal()

# Fades out and swaps the mode, leaving the screen black and movement frozen until reveal().
# slot picks the spawn point, so each player gets their own.
# Returns false if the mode is invalid or a newer load replaced this one.
func load_mode(mode: GameMode, slot: int = 0) -> bool:
	if mode == null or mode.scene == null:
		push_warning("ModeManager.load_mode called without a mode or scene.")
		return false
	_generation += 1
	var gen := _generation
	await cover()
	if gen != _generation:
		return false

	_unload_current(true)
	current = mode
	var target_parent := mount if is_instance_valid(mount) else get_tree().current_scene
	if not is_instance_valid(mount):
		push_warning("ModeManager.mount is not set; falling back to current_scene.")
	_instance = mode.scene.instantiate()
	_slot = slot
	target_parent.add_child(_instance)
	if _instance.has_signal("finished"):
		_instance.connect("finished", func(result: StringName) -> void: mode_finished.emit(mode, result))

	_place_rigs(slot)
	_set_flashlight(mode.flashlight_available)
	return true

# Freezes movement and fades to black.
func cover() -> void:
	_busy = true
	_set_rigs_frozen(_get_rigs(), true)
	await fade_to(1.0, DEFAULT_FADE_DURATION)

# Puts the player at their spawn point, gives movement back and fades in.
func reveal() -> void:
	var gen := _generation
	# Physics needs a step before the new floor can stop anything. Placing again here also
	# uses where the hands are now, not where they were when loading began.
	await get_tree().physics_frame
	await get_tree().physics_frame
	if gen != _generation:
		return
	_place_rigs(_slot)
	_set_rigs_frozen(_get_rigs(), false)   # settles while the screen is still dark
	await fade_to(0.0, DEFAULT_FADE_DURATION)
	if gen != _generation:
		return   # another load started while fading in
	_busy = false
	mode_started.emit(current)

# Moves the local player to a spawn point of the running mode, behind a fade.
func move_to_spawn(slot: int) -> void:
	_generation += 1
	var gen := _generation
	await cover()
	if gen != _generation:
		return
	_slot = slot
	await reveal()

# The root of the running mode's scene.
func get_mode_node() -> Node:
	return _instance if is_instance_valid(_instance) else null

# The spawn point this player was given last. When a mode starts, that is the player's own number.
func get_slot() -> int:
	return _slot

# True from the start of a fade out until movement is given back.
func is_busy() -> bool:
	return _busy

func end_mode() -> void:
	_unload_current(false)

func _place_rigs(slot: int) -> void:
	var spawns := _read_spawn_points(_instance)
	if spawns.is_empty():
		return
	for rig in _get_rigs():
		rig.teleport_to(spawns[slot % spawns.size()].global_position)

# Fades the VR-safe camera-parented unshaded black quad (CanvasLayer is invisible in VR).
func fade_to(target_alpha: float, duration: float) -> void:
	target_alpha = clampf(target_alpha, 0.0, 1.0)
	_fade_id += 1
	var id := _fade_id
	var quads := _ensure_fade_quads()
	if quads.is_empty():
		return

	var start_alphas: Array[float] = []
	for q in quads:
		var mat := q.material_override as StandardMaterial3D
		start_alphas.append(mat.albedo_color.a)
		if target_alpha > 0.001 or mat.albedo_color.a > 0.001:
			q.visible = true

	if duration <= 0.001 or start_alphas.all(func(a: float) -> bool: return is_equal_approx(a, target_alpha)):
		for q in quads:
			_apply_quad_alpha(q, target_alpha)
		return

	var elapsed := 0.0
	while elapsed < duration:
		await get_tree().process_frame
		if id != _fade_id:
			return
		elapsed += get_process_delta_time()
		var t := clampf(elapsed / duration, 0.0, 1.0)
		for i in quads.size():
			var q := quads[i]
			if is_instance_valid(q):
				_apply_quad_alpha(q, lerpf(start_alphas[i], target_alpha, t))

	for q in quads:
		if is_instance_valid(q):
			_apply_quad_alpha(q, target_alpha)

func _unload_current(keep_black: bool) -> void:
	if _instance != null and is_instance_valid(_instance):
		var parent := _instance.get_parent()
		if parent != null:
			parent.remove_child(_instance)
		_instance.queue_free()
		_instance = null
	_set_flashlight(false)
	if current != null:
		var ended := current
		current = null
		mode_ended.emit(ended)
	if not keep_black:
		var quads := _ensure_fade_quads()
		for q in quads:
			_apply_quad_alpha(q, 0.0)

func _get_rigs() -> Array[PlayerRig]:
	var result: Array[PlayerRig] = []
	for node in get_tree().get_nodes_in_group("player_rig"):
		var rig := node as PlayerRig
		if rig != null and is_instance_valid(rig):
			result.append(rig)
	return result

func _set_rigs_frozen(rigs: Array[PlayerRig], frozen: bool) -> void:
	for rig in rigs:
		if is_instance_valid(rig):
			rig.set_physics_process(not frozen)

func _read_spawn_points(level: Node) -> Array[Node3D]:
	var out: Array[Node3D] = []
	if level != null and level.has_method("get_spawn_points"):
		var raw: Variant = level.call("get_spawn_points")
		if raw is Array:
			for item in raw:
				if item is Node3D:
					out.append(item)
	return out

func _set_flashlight(available: bool) -> void:
	for node in get_tree().get_nodes_in_group("flashlight"):
		var fl := node as Flashlight
		if fl != null and is_instance_valid(fl):
			fl.is_flashlight_available = available

func _ensure_fade_quads() -> Array[MeshInstance3D]:
	var quads: Array[MeshInstance3D] = []
	for rig in _get_rigs():
		if rig.camera == null or not is_instance_valid(rig.camera):
			continue
		var existing := rig.camera.get_node_or_null(FADE_QUAD_NAME) as MeshInstance3D
		if existing == null:
			existing = _create_fade_quad()
			rig.camera.add_child(existing)
		quads.append(existing)
	return quads

func _create_fade_quad() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = FADE_QUAD_NAME
	var quad := QuadMesh.new()
	quad.size = FADE_QUAD_SIZE
	mi.mesh = quad
	mi.position = Vector3(0.0, 0.0, -FADE_QUAD_DISTANCE)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
	mat.no_depth_test = true
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.render_priority = FADE_RENDER_PRIORITY
	mi.material_override = mat
	return mi

func _apply_quad_alpha(quad: MeshInstance3D, alpha: float) -> void:
	var mat := quad.material_override as StandardMaterial3D
	var c := mat.albedo_color
	c.a = alpha
	mat.albedo_color = c
	quad.visible = alpha > 0.001
