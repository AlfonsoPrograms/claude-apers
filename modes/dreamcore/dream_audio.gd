class_name DreamAudio
extends HorrorAudio
## Dreamcore sounds. Reuses Chase's player pool and sound tools with its own small set of sounds.
## The two ambience loops are day (wind and a far-off hum) and night (a low drone).

const DAY_DB := -15.0
const NIGHT_DB := -10.0
const SILENT_DB := -60.0

func _build_slot_map() -> void:
	_slots = {
		&"ambience_bed": _synth_meadow(9.0),
		&"ambience_air": _synth_bunker_drone(8.0),
		&"heartbeat": _synth_heartbeat(1.12),
		&"step": _synth_thud(0.22, 70.0, 30.0, 0.5),
		&"scream": _add_echo(_synth_scream(1.5), 0.31, 0.42),
		&"catch": _synth_catch_stinger(1.2),
		&"whisper": _add_echo(_synth_whisper(1.35), 0.22, 0.3),
		&"tap": _synth_taps(1.6),
		&"groan": _add_echo(_synth_hull_groan(3.4), 0.36, 0.35),
		&"press": _add_echo(_synth_backwards_chime(1.7), 0.33, 0.45),
		&"siren": _synth_siren(9.0),
		&"smash": _add_echo(_synth_smash(1.3), 0.17, 0.3),
		&"scare": _synth_scare(1.7),
		&"song": _synth_music_box(),
		&"morning": _synth_chord(2.6, PackedFloat32Array([261.6, 329.6, 392.0, 523.3])),
		&"round_lose": _synth_chord(2.8, PackedFloat32Array([92.5, 98.0, 138.6])),
	}
	_ambience_base_db = DAY_DB
	_air_base_db = SILENT_DB

func set_night(night: float) -> void:
	_ambience_base_db = lerpf(DAY_DB, SILENT_DB, smoothstep(0.1, 0.7, night))   # the wind dies before the dark comes
	_air_base_db = lerpf(SILENT_DB, NIGHT_DB, smoothstep(0.4, 1.0, night))

func _synth_meadow(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var low := 0.0
	var fade := SAMPLE_RATE / 2
	for i in n:
		var t := float(i) / SAMPLE_RATE
		var u := float(i) / n
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.035 + 0.02 * sin(TAU * u * 2.0))
		# Whole numbers of cycles, so the loop has no seam
		var hum := sin(TAU * 110.0 * t) * 0.10 + sin(TAU * 165.0 * t) * 0.06 * (0.5 + 0.5 * sin(TAU * u * 3.0)) + sin(TAU * 220.0 * t + sin(TAU * u * 9.0) * 0.6) * 0.035
		var s := low * (0.9 + 0.5 * sin(TAU * u)) + hum
		out[i] = s * minf(minf(float(i), float(n - i)) / fade * 0.5 + 0.5, 1.0)
	return _make_wav(out, true)

# Two throats at once: a child's scream over something much larger
func _synth_scream(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	var a := 0.0
	var b := 0.0
	for i in n:
		var u := float(i) / n
		var t := float(i) / SAMPLE_RATE
		a += TAU * (780.0 + 420.0 * sin(u * PI) + 70.0 * sin(TAU * 31.0 * t)) / SAMPLE_RATE
		b += TAU * (118.0 - 40.0 * u) / SAMPLE_RATE
		var hi := signf(sin(a)) * 0.35 + sin(a * 2.01) * 0.35
		var lo := clampf(sin(b) * 3.0 + sin(b * 2.02) * 1.5, -1.0, 1.0)
		var env := minf(u * 14.0, 1.0) * pow(1.0 - u, 0.6)
		out[i] = clampf((hi * 0.45 + lo * 0.4 + rng.randf_range(-1.0, 1.0) * 0.16) * env, -1.0, 1.0) * 0.85
	return _make_wav(out, false)

# Everything at once, right in your face
func _synth_scare(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var a := 0.0
	var b := 0.0
	var c := 0.0
	for i in n:
		var u := float(i) / n
		var t := float(i) / SAMPLE_RATE
		a += TAU * (1240.0 - 380.0 * u + 160.0 * sin(TAU * 43.0 * t)) / SAMPLE_RATE
		b += TAU * (1315.0 - 300.0 * u + 120.0 * sin(TAU * 37.0 * t)) / SAMPLE_RATE
		c += TAU * (74.0 - 24.0 * u) / SAMPLE_RATE
		var s := signf(sin(a)) * 0.22 + sin(b) * 0.3 + clampf(sin(c) * 3.0, -1.0, 1.0) * 0.4 + rng.randf_range(-1.0, 1.0) * 0.22
		out[i] = clampf(s * minf(t * 250.0, 1.0) * pow(1.0 - u, 0.7), -1.0, 1.0) * 0.9
	return _make_wav(out, false)

func _synth_smash(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	for i in n:
		var t := float(i) / SAMPLE_RATE
		out[i] = rng.randf_range(-1.0, 1.0) * exp(-t * 16.0) * 0.7 + sin(TAU * 95.0 * t) * exp(-t * 20.0) * 0.5
	for k in 34:                      # pieces landing
		var at := int(pow(rng.randf(), 1.6) * 0.85 * duration * SAMPLE_RATE)
		var f := rng.randf_range(2300.0, 5600.0)
		var loud := rng.randf_range(0.08, 0.28)
		for i in mini(2600, n - at):
			var t := float(i) / SAMPLE_RATE
			out[at + i] += (sin(TAU * f * t) + sin(TAU * f * 1.51 * t) * 0.6) * exp(-t * 48.0) * loud
	return _make_wav(out, false)

# Fingernails on glass, in threes
func _synth_taps(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for start: float in [0.0, 0.16, 0.32, 0.95, 1.11, 1.27]:
		var at := int(start * SAMPLE_RATE)
		for i in mini(1800, n - at):
			var t := float(i) / SAMPLE_RATE
			out[at + i] += (sin(TAU * 2150.0 * t) * 0.5 + sin(TAU * 3340.0 * t) * 0.3) * exp(-t * 95.0) * 0.7
	return _make_wav(out, false)

func _synth_backwards_chime(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / SAMPLE_RATE
		var u := float(i) / n
		var env := exp(-(1.0 - u) * 5.0) * minf((1.0 - u) * 40.0, 1.0)
		out[i] = (sin(TAU * 523.3 * t) + sin(TAU * 622.3 * t) * 0.8 + sin(TAU * 740.0 * t) * 0.7 + sin(TAU * 65.4 * t) * 1.2) * env * 0.26
	return _make_wav(out, false)

# A tired town siren somewhere over the hills
func _synth_siren(duration: float) -> AudioStreamWAV:
	var n := int(duration * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var p := 0.0
	for i in n:
		var u := float(i) / n
		p += TAU * (190.0 + 150.0 * sin(u * PI)) / SAMPLE_RATE
		out[i] = (sin(p) * 0.5 + sin(p * 1.503) * 0.3 + sin(p * 2.0) * 0.12) * sin(u * PI) * 0.6
	return _make_wav(out, false)

# A slow lullaby, slightly out of tune
func _synth_music_box() -> AudioStreamWAV:
	var notes := [72, 76, 79, 76, 74, 77, 74, 71, 72, 76, 79, 84, 83, 79, 0, 0]
	var beat := 0.55
	var n := int(notes.size() * beat * SAMPLE_RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for k in notes.size():
		if notes[k] == 0:
			continue
		var f := 440.0 * pow(2.0, (notes[k] - 69) / 12.0) * (1.0 + 0.006 * sin(k * 2.3))
		var at := int(k * beat * SAMPLE_RATE)
		for i in int(1.5 * SAMPLE_RATE):
			var t := float(i) / SAMPLE_RATE
			out[(at + i) % n] += (sin(TAU * f * t) + sin(TAU * f * 3.01 * t) * 0.25 * exp(-t * 6.0)) * exp(-t * 3.2) * 0.3
	return _make_wav(out, true)
