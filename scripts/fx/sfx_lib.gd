class_name SfxLib
extends RefCounted
## Small procedural sound bank so feedback works before real audio exists.
## To use a real file later, return load("res://audio/...") for that id in get_sound().

const RATE := 22050
static var _cache: Dictionary = {}

static func get_sound(id: StringName) -> AudioStreamWAV:
	if _cache.has(id):
		return _cache[id]
	var s: AudioStreamWAV
	match id:
		&"tap_concrete":
			s = _thud(0.16, 150.0, 70.0, 0.35, 11)
		&"tap_metal":
			s = _clank(0.38)
		&"tap_wood":
			s = _thud(0.14, 260.0, 140.0, 0.2, 7)
		&"tap_soft":
			s = _thud(0.12, 110.0, 60.0, 0.12, 5)
		&"chest_beat":
			s = _thud(0.3, 95.0, 36.0, 0.1, 3)
		_:
			s = _thud(0.15, 150.0, 70.0, 0.3, 1)
	_cache[id] = s
	return s

static func _thud(duration: float, f0: float, f1: float, noise: float, seed_v: int) -> AudioStreamWAV:
	var n := int(duration * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var phase := 0.0
	var lp := 0.0
	for i in n:
		var u := float(i) / float(n)
		phase += TAU * lerpf(f0, f1, u) / float(RATE)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.25)
		var env := exp(-u * 7.0) * minf(float(i) / 40.0, 1.0)
		buf[i] = (sin(phase) * (1.0 - noise) + lp * noise * exp(-u * 14.0)) * env * 0.9
	return _wav(buf)

static func _clank(duration: float) -> AudioStreamWAV:
	var n := int(duration * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var partials := [412.0, 683.0, 1117.0, 1740.0]
	for i in n:
		var t := float(i) / float(RATE)
		var u := float(i) / float(n)
		var s := 0.0
		for k in partials.size():
			s += sin(TAU * float(partials[k]) * t) * exp(-u * (6.0 + float(k) * 3.5)) / float(k + 1)
		var click := rng.randf_range(-1.0, 1.0) * exp(-u * 60.0)
		buf[i] = clampf(s * 0.7 + click * 0.5, -1.0, 1.0) * 0.8
	return _wav(buf)

static func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(roundf(clampf(samples[i], -1.0, 1.0) * 32767.0)))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = bytes
	return wav
