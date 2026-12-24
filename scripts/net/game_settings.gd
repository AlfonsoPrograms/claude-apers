class_name GameSettings
extends RefCounted
## Player settings changed with the sliders on the lobby computer. Every value is 0..1 and is remembered on this device.
## Only this player hears or feels them. Mic level is the exception: it changes how loud friends hear you.

const HANDS_BUS := &"Hands"
const VOICES_BUS := &"Voices"
const DEFAULTS := {"master": 1.0, "hands": 0.8, "voices": 1.0, "mic": 0.5, "vibration": 1.0}

static var _values: Dictionary = DEFAULTS.duplicate()

## Reads the saved values and applies them. Called once when the game starts.
static func load_saved() -> void:
	for bus: StringName in [HANDS_BUS, VOICES_BUS]:
		if AudioServer.get_bus_index(bus) == -1:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
	var saved: Variant = PlayerPrefs.read("settings", {})
	for key: String in DEFAULTS:
		var v: Variant = saved.get(key) if saved is Dictionary else null
		_values[key] = clampf(v, 0.0, 1.0) if v is float or v is int else DEFAULTS[key]
		_apply(key)

static func get_value(key: String) -> float:
	return _values[key]

static func set_value(key: String, value: float) -> void:
	_values[key] = clampf(value, 0.0, 1.0)
	_apply(key)

static func save() -> void:
	PlayerPrefs.write("settings", _values)

## Multiplies the microphone. The middle of the slider is the normal level.
static func mic_gain() -> float:
	return _values["mic"] * 2.0

## Use this for every controller vibration, so the slider covers all of them.
static func vibrate(controller: XRController3D, strength: float, seconds: float) -> void:
	var amount: float = strength * _values["vibration"]
	if amount > 0.005:
		controller.trigger_haptic_pulse("haptic", 0.0, amount, seconds, 0.0)

static func _apply(key: String) -> void:
	var bus: StringName = {"master": &"Master", "hands": HANDS_BUS, "voices": VOICES_BUS}.get(key, &"")
	var idx := AudioServer.get_bus_index(bus) if bus != &"" else -1
	if idx == -1:
		return
	var v: float = _values[key]
	AudioServer.set_bus_mute(idx, v <= 0.0)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(v * v, 0.0001)))   # squared, so each step sounds even
