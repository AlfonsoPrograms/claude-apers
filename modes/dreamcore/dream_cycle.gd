class_name DreamCycle
extends Node3D
## Sun, moon, sky, fog and how they change from day to night.
## `night` is 0 at day and 1 at night, with an orange dusk in between. `mood` rises with every pressed button.

const NIGHT_FOG := Color(0.022, 0.026, 0.05)

#                  sky top                      horizon and fog               clouds                       sun colour              sun  ambient colour             amb  fog from, to
const DAY := [Color(0.16, 0.47, 0.93), Color(0.72, 0.87, 1.0), Color(1.0, 1.0, 1.0), Color(1.0, 0.97, 0.88), 1.35, Color(0.66, 0.78, 0.95), 0.72, 90.0, 620.0]
const DUSK := [Color(0.30, 0.16, 0.36), Color(0.95, 0.42, 0.22), Color(0.85, 0.36, 0.33), Color(1.0, 0.45, 0.2), 0.75, Color(0.55, 0.35, 0.45), 0.42, 25.0, 170.0]
const NIGHT := [Color(0.004, 0.005, 0.014), NIGHT_FOG, Color(0.02, 0.02, 0.04), Color(0.5, 0.6, 1.0), 0.0, Color(0.30, 0.36, 0.62), 0.085, 2.0, 24.0]
# What the day turns into once four buttons are pressed
const SICK_DAY := [Color(0.62, 0.30, 0.36), Color(0.93, 0.70, 0.52), Color(0.80, 0.52, 0.50), Color(1.0, 0.70, 0.50), 0.95, Color(0.75, 0.55, 0.52), 0.55, 30.0, 230.0]
const WAKE := [Color(1.0, 1.0, 1.0), Color(1.0, 1.0, 1.0), Color(1.0, 1.0, 1.0), Color(1.0, 1.0, 1.0), 1.0, Color(1.0, 1.0, 1.0), 1.6, 0.0, 7.0]

const SUN_YAW := 38.0
const MOON_ENERGY := 0.10
const SHADOW_DISTANCE := 70.0

var night := 0.0
var mood := 0.0        # 0 to 1
var wake := 0.0        # 0 to 1, everything turns white

var _env: Environment
var _sun: DirectionalLight3D
var _moonlight: DirectionalLight3D
var _sky: ShaderMaterial
var _moon: MeshInstance3D
var _moon_face: MeshInstance3D
var _ground: ShaderMaterial
var _applied := Vector3(-1.0, -1.0, -1.0)

func _ready() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_DEPTH
	_env.fog_density = 1.0
	_env.fog_depth_curve = 1.0
	_env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)

	_sun = DirectionalLight3D.new()
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_sun.directional_shadow_max_distance = SHADOW_DISTANCE
	_sun.shadow_blur = 0.6
	_sun.shadow_normal_bias = 1.5
	add_child(_sun)
	_moonlight = DirectionalLight3D.new()
	_moonlight.light_color = Color(0.55, 0.65, 1.0)
	_moonlight.rotation_degrees = Vector3(-38.0, SUN_YAW + 150.0, 0.0)
	add_child(_moonlight)

	var dome := SphereMesh.new()
	dome.radius = 900.0
	dome.height = 1800.0
	dome.radial_segments = 48
	dome.rings = 24
	_sky = ShaderMaterial.new()
	_sky.shader = preload("res://modes/dreamcore/dream_sky.gdshader")
	_sky.set_shader_parameter("clouds", load("res://models/dream/clouds.png"))
	_plain(dome, _sky)
	_moon = _disc("res://models/dream/moon.png", 90.0, 780.0)
	_moon_face = _disc("res://models/dream/moon_face.png", 90.0, 775.0)
	_ground = load("res://modes/dreamcore/built/ground_material.res")
	_apply()

func _plain(mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi

func _disc(texture: String, size: float, distance: float) -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = load(texture)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.disable_fog = true
	var mi := _plain(quad, mat)
	var dir := Basis.from_euler(Vector3(deg_to_rad(-24.0), deg_to_rad(SUN_YAW + 150.0), 0.0)).z
	mi.position = dir * distance
	mi.look_at_from_position(mi.position, Vector3.ZERO, Vector3.UP, true)
	return mi

func _process(_delta: float) -> void:
	if _applied != Vector3(night, mood, wake):
		_apply()

static func _blend(a: Array, b: Array, t: float) -> Array:
	var out := []
	for i in a.size():
		out.append(lerp(a[i], b[i], t))
	return out

func _apply() -> void:
	_applied = Vector3(night, mood, wake)
	var day := _blend(DAY, SICK_DAY, mood)
	var k := _blend(day, DUSK, smoothstep(0.0, 0.5, night)) if night < 0.5 else _blend(DUSK, NIGHT, smoothstep(0.5, 1.0, night))
	if mood > 0.0 and night >= 0.5:
		k[8] = lerpf(k[8], k[8] - 7.0 * mood, smoothstep(0.8, 1.0, night))   # later nights close in further
	k = _blend(k, WAKE, wake)
	_sky.set_shader_parameter("top", k[0])
	_sky.set_shader_parameter("horizon", k[1])
	_sky.set_shader_parameter("cloud_tint", k[2])
	_sky.set_shader_parameter("cloud_amount", 1.0 - wake)
	_sun.light_color = k[3]
	_sun.light_energy = k[4]
	_sun.visible = _sun.light_energy > 0.01
	_sun.rotation_degrees = Vector3(lerpf(-48.0, -7.0, smoothstep(0.0, 0.75, night)), SUN_YAW, 0.0)
	_moonlight.light_energy = MOON_ENERGY * smoothstep(0.75, 1.0, night) * (1.0 - wake)
	_moonlight.visible = _moonlight.light_energy > 0.001
	_env.background_color = k[1]
	_env.ambient_light_color = k[5]
	_env.ambient_light_energy = k[6]
	_env.fog_light_color = k[1]
	_env.fog_depth_begin = k[7]
	_env.fog_depth_end = k[8]
	var up := smoothstep(0.55, 0.9, night) * (1.0 - wake)
	_moon.visible = up > 0.0
	(_moon.material_override as StandardMaterial3D).albedo_color = Color(1.0, 1.0 - 0.45 * mood, 1.0 - 0.5 * mood, up)
	_moon_face.visible = up > 0.0 and mood >= 0.5        # from the second button on, the moon smiles too
	(_moon_face.material_override as StandardMaterial3D).albedo_color.a = up
	_ground.set_shader_parameter("sick", mood)
