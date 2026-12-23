class_name PlayerPrefs
extends RefCounted
## Small choices remembered on this device: last address joined, gorilla color.

static var path := "user://player.cfg"

static func read(key: String, fallback: Variant) -> Variant:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return fallback
	return cfg.get_value("player", key, fallback)

static func write(key: String, value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load(path)   # keeps the other values, a missing file is fine
	cfg.set_value("player", key, value)
	cfg.save(path)
