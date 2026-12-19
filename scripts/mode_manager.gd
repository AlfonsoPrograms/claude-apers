extends Node

signal mode_started(mode: GameMode)
signal mode_ended(mode: GameMode)

const DEFAULT_FADE_DURATION := 0.35
const FADE_QUAD_NAME := "ModeFadeQuad"
const FADE_QUAD_DISTANCE := 0.2
const FADE_QUAD_SIZE := Vector2(2.0, 2.0)
const FADE_RENDER_PRIORITY := 127

var mount: Node
var current: GameMode

var _instance: Node
var _transitioning := false
var _next_spawn_index := 0

func start_mode(mode: GameMode) -> void:
	if mode == null:
		push_warning("ModeManager.start_mode called with null mode.")
		return
	if mode.scene == null:
		push_warning("ModeManager.start_mode called with mode missing scene: %s" % [mode.id])
		return
	if _transitioning:
		push_warning("ModeManager.start_mode ignored while transition is already running.")
		return

	_transitioning = true
	var rigs := _get_rigs()
	_set_rigs_frozen(rigs, true)

	await fade_to(1.0, DEFAULT_FADE_DURATION)

	_unload_current(true)

	current = mode
	_next_spawn_index = 0
	var target_parent := mount if is_instance_valid(mount) else get_tree().current_scene
	if not is_instance_valid(mount):
		push_warning("ModeManager.mount is not set; falling back to current_scene.")

	_instance = mode.scene.instantiate()
	target_parent.add_child(_instance)

	var spawns := _read_spawn_points(_instance)
	rigs = _get_rigs()
	for i in rigs.size():
		var rig := rigs[i]
		if spawns.size() > 0:
			var sp := spawns[i % spawns.size()]
			rig.teleport_to(sp.global_position)

	_set_flashlight(mode.flashlight_available)

	await fade_to(0.0, DEFAULT_FADE_DURATION)

	_set_rigs_frozen(rigs, false)
	_transitioning = false
	mode_started.emit(mode)

func end_mode() -> void:
	_unload_current(false)

# Places a rig spawned after a mode is already active (e.g., pressing H/J after boot).
func prepare_rig(rig: PlayerRig) -> void:
	if rig == null or not is_instance_valid(rig):
		return
	if _instance != null and is_instance_valid(_instance):
		var spawns := _read_spawn_points(_instance)
		if spawns.size() > 0:
			var sp := spawns[_next_spawn_index % spawns.size()]
			_next_spawn_index += 1
			rig.teleport_to(sp.global_position)
	if current != null:
		_set_flashlight_for_rig(rig, current.flashlight_available)

# Fades the VR-safe camera-parented unshaded black quad (CanvasLayer is invisible in VR).
func fade_to(target_alpha: float, duration: float) -> void:
	target_alpha = clampf(target_alpha, 0.0, 1.0)
	var quads := _ensure_fade_quads()
	if quads.is_empty():
		return

	var start_alphas: Array[float] = []
	for q in quads:
		var mat := q.material_override as StandardMaterial3D
		start_alphas.append(mat.albedo_color.a)
		if target_alpha > 0.001 or mat.albedo_color.a > 0.001:
			q.visible = true

	if duration <= 0.001:
		for q in quads:
			_apply_quad_alpha(q, target_alpha)
		return

	var elapsed := 0.0
	while elapsed < duration:
		await get_tree().process_frame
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

func _set_flashlight_for_rig(rig: PlayerRig, available: bool) -> void:
	var fl := rig.find_child("Flashlight", true, false) as Flashlight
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
