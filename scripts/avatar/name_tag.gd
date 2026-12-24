class_name NameTag
extends Node3D
## A player's name with their badges next to it, floating above their head. Always turned towards us.

const HEIGHT := 0.34                 # above the middle of the head
const PIXEL := 0.0011                # size of one font pixel
const BADGE_PIXEL := 0.0062
const GAP := 0.03
const VISIBLE_TO := 30.0

static var _textures: Dictionary = {}

var width := 0.0                     # of everything together, unscaled

var _label: Label3D
var _badges: Array[Sprite3D] = []

static func badge_texture(badge: String) -> Texture2D:
	if not _textures.has(badge):
		var path := "res://models/badges/%s.png" % badge
		_textures[badge] = load(path) if badge.is_valid_filename() and ResourceLoader.exists(path) else null
	return _textures[badge]

func _ready() -> void:
	_label = Label3D.new()
	_label.pixel_size = PIXEL
	_label.font_size = 72
	_label.outline_size = 16
	_label.outline_modulate = Color(0.05, 0.05, 0.07)
	_label.shaded = false
	_label.visibility_range_end = VISIBLE_TO
	add_child(_label)

func show_player(player_name: String, badges: Array[String]) -> void:
	_label.text = player_name
	for b in _badges:
		b.queue_free()
	_badges.clear()
	# Measured from the font, because the label only updates its own box a frame later
	var name_width := ThemeDB.fallback_font.get_string_size(player_name, HORIZONTAL_ALIGNMENT_LEFT, -1, _label.font_size).x * PIXEL
	var total := name_width
	for b in badges:
		var texture := badge_texture(b)
		if texture == null:
			continue               # a badge this version of the game doesn't know
		var s := Sprite3D.new()
		s.texture = texture
		s.pixel_size = BADGE_PIXEL
		s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		s.shaded = false
		s.visibility_range_end = VISIBLE_TO
		add_child(s)
		_badges.append(s)
		total += GAP + texture.get_width() * BADGE_PIXEL
	width = total
	var x := -total * 0.5
	_label.position.x = x + name_width * 0.5
	x += name_width
	for s in _badges:
		var w := s.texture.get_width() * BADGE_PIXEL
		s.position.x = x + GAP + w * 0.5
		x += GAP + w

func follow(head: Vector3) -> void:
	global_position = head + Vector3.UP * HEIGHT
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var away := global_position - camera.global_position
	away.y = 0.0
	if away.length_squared() > 0.001:
		global_basis = Basis.looking_at(away)
