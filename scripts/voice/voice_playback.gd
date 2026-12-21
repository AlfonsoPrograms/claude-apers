class_name VoicePlayback
extends AudioStreamPlayer3D
## Plays one remote player's voice at their head. Created by VoiceChat.

static var _decode := PackedFloat32Array()

var _tuning: VoiceTuning
var _gen: AudioStreamGenerator
var _pb: AudioStreamGeneratorPlayback
var _queue: Array[PackedVector2Array] = []
var _fill := 0.0                 # estimated frames still waiting in the generator
var _first_queued_msec := 0
var _last_rx_msec := -100000
var _last_seq := -1
var _dot: MeshInstance3D
var level := 0.0

static func _ensure_table() -> void:
	if _decode.size() == 256:
		return
	_decode.resize(256)
	for b in 256:
		var q := b & 0x7F
		var a := (pow(256.0, float(q) / 127.0) - 1.0) / 255.0
		_decode[b] = -a if (b & 0x80) != 0 else a

func setup(tuning: VoiceTuning) -> void:
	_tuning = tuning

func _ready() -> void:
	_ensure_table()
	_gen = AudioStreamGenerator.new()
	_gen.mix_rate = _tuning.sample_rate
	_gen.buffer_length = 0.25
	stream = _gen
	attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	unit_size = _tuning.unit_size
	max_distance = _tuning.max_distance
	volume_db = _tuning.volume_db
	play()
	_pb = get_stream_playback() as AudioStreamGeneratorPlayback
	_build_dot()

func _build_dot() -> void:
	_dot = MeshInstance3D.new()
	var m := SphereMesh.new()
	m.radius = 0.025
	m.height = 0.05
	_dot.mesh = m
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.2, 1.0, 0.35)
	_dot.material_override = mat
	_dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dot.position = Vector3(0.0, 0.22, 0.0)
	_dot.visible = false
	add_child(_dot)

func push_packet(seq: int, data: PackedByteArray) -> void:
	if seq <= _last_seq and _last_seq - seq < 1000:
		return   # old or duplicate (a far-lower seq means the sender restarted)
	_last_seq = seq
	var frame := PackedVector2Array()
	frame.resize(data.size())
	var sum := 0.0
	for i in data.size():
		var s := _decode[data[i]]
		frame[i] = Vector2(s, s)
		sum += s * s
	level = maxf(level, clampf(sqrt(sum / float(data.size())) * 5.0, 0.0, 1.0))
	var now := Time.get_ticks_msec()
	if _queue.is_empty():
		_first_queued_msec = now
	_queue.append(frame)
	while _queue.size() > _tuning.max_queue_frames:
		_queue.pop_front()
	_last_rx_msec = now

func _process(delta: float) -> void:
	level = move_toward(level, 0.0, delta * 3.0)
	if _pb == null:
		return
	var now := Time.get_ticks_msec()
	_fill = maxf(_fill - delta * _gen.mix_rate, 0.0)

	# When the generator has run dry, wait until enough audio is queued before restarting
	if _fill <= 0.0 and not _queue.is_empty():
		var ready := _queue.size() >= _tuning.jitter_frames or now - _first_queued_msec > 90
		if not ready:
			_update_dot(now)
			return

	while not _queue.is_empty() and _pb.can_push_buffer(_queue[0].size()):
		var f: PackedVector2Array = _queue.pop_front()
		_pb.push_buffer(f)
		_fill += f.size()
	_update_dot(now)

func _update_dot(now: int) -> void:
	_dot.visible = now - _last_rx_msec < 200
