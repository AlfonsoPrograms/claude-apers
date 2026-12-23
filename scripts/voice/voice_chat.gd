extends Node
## Autoload "VoiceChat". Captures the microphone, sends voice over the multiplayer peer,
## and plays remote players' voices at their heads.

signal mic_mute_changed(muted: bool)

const BUS_NAME := "VoiceCapture"
const TUNING_PATH := "res://scripts/voice/voice_tuning.tres"
const LOOPBACK_ID := 0
const MU := 255.0
const LOG_RANGE := 5.545177444479562   # ln(256)

var tuning: VoiceTuning
var mic_muted := false
var loopback := false

var _mic_player: AudioStreamPlayer
var _capture: AudioEffectCapture
var _capturing := false
var _perm_ok := true
var _perm_timer := 0.0
var _rig_timer := 0.0
var local_level := 0.0

var _heads: Dictionary = {}        # peer id -> Node3D (head of that avatar)
var _players: Dictionary = {}      # peer id -> VoicePlayback
var _muted_peers: Dictionary = {}  # peer id -> true

var _seq := 0
var _mono := PackedFloat32Array()
var _acc := 0.0
var _acc_n := 0
var _phase := 0.0
var _gate_open := false
var _hang := 0
var _prev_frame := PackedByteArray()
var _have_prev := false

var _hooked_rig: PlayerRig
var _mute_label: Label3D

var _stat_tx := 0
var _stat_rx := 0
var _stat_timer := 0.0

func _ready() -> void:
	tuning = load(TUNING_PATH) as VoiceTuning if ResourceLoader.exists(TUNING_PATH) else VoiceTuning.new()
	if not bool(ProjectSettings.get_setting("audio/driver/enable_input", false)):
		push_warning("VoiceChat: turn on Project Settings > Audio > Driver > Enable Input, or the microphone will not work.")
	_setup_bus()
	_perm_ok = _has_mic_permission()
	if not _perm_ok:
		OS.request_permission("RECORD_AUDIO")

func _setup_bus() -> void:
	var idx := AudioServer.get_bus_index(BUS_NAME)
	if idx == -1:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, BUS_NAME)
		AudioServer.set_bus_mute(idx, true)   # you must not hear your own raw microphone
		var cap := AudioEffectCapture.new()
		cap.buffer_length = 0.5
		AudioServer.add_bus_effect(idx, cap)
	_capture = AudioServer.get_bus_effect(idx, 0) as AudioEffectCapture
	_mic_player = AudioStreamPlayer.new()
	_mic_player.stream = AudioStreamMicrophone.new()
	_mic_player.bus = BUS_NAME
	add_child(_mic_player)

func _has_mic_permission() -> bool:
	if OS.get_name() != "Android":
		return true
	for p in OS.get_granted_permissions():
		if String(p).ends_with("RECORD_AUDIO"):
			return true
	return false

func _is_networked() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer != null and not (peer is OfflineMultiplayerPeer) \
		and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func get_level(peer_id: int) -> float:
	var p := _players.get(peer_id) as VoicePlayback
	if p != null and is_instance_valid(p):
		return p.level
	return 0.0
# ---------------------------------------------------------------- public API

func register_avatar(peer_id: int, head: Node3D) -> void:
	_heads[peer_id] = head

func unregister_avatar(peer_id: int) -> void:
	_heads.erase(peer_id)
	if _players.has(peer_id):
		var p := _players[peer_id] as VoicePlayback
		if is_instance_valid(p):
			p.queue_free()
		_players.erase(peer_id)

func toggle_mic_mute() -> void:
	set_mic_muted(not mic_muted)

func set_mic_muted(muted: bool) -> void:
	mic_muted = muted
	_update_mute_label()
	mic_mute_changed.emit(muted)

func set_player_muted(peer_id: int, muted: bool) -> void:
	if muted:
		_muted_peers[peer_id] = true
	else:
		_muted_peers.erase(peer_id)

func toggle_loopback() -> void:
	loopback = not loopback
	print("Voice loopback: ", loopback)

# ---------------------------------------------------------------- main loop

func _process(delta: float) -> void:
	local_level = move_toward(local_level, 0.0, delta * 3.0)
	if not _perm_ok:
		_perm_timer -= delta
		if _perm_timer <= 0.0:
			_perm_timer = 1.0
			_perm_ok = _has_mic_permission()

	_rig_timer -= delta
	if _rig_timer <= 0.0:
		_rig_timer = 0.5
		_hook_local_rig()

	var want := _perm_ok and not mic_muted and (_is_networked() or loopback)
	if want != _capturing:
		_set_capturing(want)
	if _capturing:
		_pump_capture()

	if tuning.print_stats:
		_stat_timer += delta
		if _stat_timer >= 2.0:
			print("Voice tx %.1f KB/s, rx %.1f KB/s" % [_stat_tx / 2048.0, _stat_rx / 2048.0])
			_stat_tx = 0
			_stat_rx = 0
			_stat_timer = 0.0

func _set_capturing(on: bool) -> void:
	_capturing = on
	if on:
		_capture.clear_buffer()
		_mono.clear()
		_acc = 0.0
		_acc_n = 0
		_phase = 0.0
		_gate_open = false
		_hang = 0
		_have_prev = false
		_mic_player.play()
	else:
		_mic_player.stop()

func _pump_capture() -> void:
	var avail := _capture.get_frames_available()
	if avail <= 0:
		return
	var in_rate := AudioServer.get_mix_rate()
	if avail > int(in_rate * 0.3):
		_capture.clear_buffer()   # fell far behind, drop it rather than lag
		return
	var buf := _capture.get_buffer(avail)
	var step := in_rate / float(tuning.sample_rate)
	var gain := tuning.input_gain * GameSettings.mic_gain()
	for v in buf:
		_acc += (v.x + v.y) * 0.5
		_acc_n += 1
		_phase += 1.0
		if _phase >= step:
			_phase -= step
			_mono.append(clampf(_acc / float(_acc_n) * gain, -1.0, 1.0))
			_acc = 0.0
			_acc_n = 0
	var frame := tuning.sample_rate * tuning.frame_ms / 1000
	while _mono.size() >= frame:
		_process_frame(_mono.slice(0, frame))
		_mono = _mono.slice(frame)

func _process_frame(samples: PackedFloat32Array) -> void:
	var sum := 0.0
	for s in samples:
		sum += s * s
	var rms := sqrt(sum / float(samples.size()))
	local_level = maxf(local_level, clampf(rms * 5.0, 0.0, 1.0))

	var speaking := false
	if rms >= tuning.gate_open_rms:
		_hang = tuning.hangover_frames
		speaking = true
	elif _gate_open and rms >= tuning.gate_close_rms:
		_hang = tuning.hangover_frames
		speaking = true
	elif _hang > 0:
		_hang -= 1
		speaking = true

	var data := _encode(samples)
	if speaking:
		if not _gate_open:
			_gate_open = true
			if _have_prev:
				_send(_prev_frame)   # pre-roll so the first syllable is not clipped
		_send(data)
	else:
		_gate_open = false
	_prev_frame = data
	_have_prev = true

func _encode(samples: PackedFloat32Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(samples.size())
	for i in samples.size():
		var x := samples[i]
		var a := minf(absf(x), 1.0)
		var q := int(log(1.0 + MU * a) / LOG_RANGE * 127.0)
		out[i] = q | (0x80 if x < 0.0 else 0)
	return out

# ---------------------------------------------------------------- network

func _send(data: PackedByteArray) -> void:
	_seq += 1
	_stat_tx += data.size()
	if loopback:
		_loopback_deliver(_seq, data)
	if not _is_networked():
		return
	if multiplayer.is_server():
		for id in multiplayer.get_peers():
			_voice_down.rpc_id(id, 1, _seq, data)
	else:
		_voice_up.rpc_id(1, _seq, data)

@rpc("any_peer", "call_remote", "unreliable")
func _voice_up(seq: int, data: PackedByteArray) -> void:
	if not multiplayer.is_server() or data.size() < 1 or data.size() > 1024:
		return
	var sender := multiplayer.get_remote_sender_id()
	_deliver(sender, seq, data)
	for id in multiplayer.get_peers():
		if id != sender:
			_voice_down.rpc_id(id, sender, seq, data)

@rpc("authority", "call_remote", "unreliable")
func _voice_down(sender: int, seq: int, data: PackedByteArray) -> void:
	if data.size() < 1 or data.size() > 1024:
		return
	_deliver(sender, seq, data)

func _deliver(sender: int, seq: int, data: PackedByteArray) -> void:
	if _muted_peers.has(sender):
		return
	_stat_rx += data.size()
	var p := _get_playback(sender)
	if p != null:
		p.push_packet(seq, data)

func _get_playback(id: int) -> VoicePlayback:
	if _players.has(id):
		var existing := _players[id] as VoicePlayback
		if is_instance_valid(existing):
			return existing
		_players.erase(id)
	var head := _heads.get(id) as Node3D
	if head == null or not is_instance_valid(head):
		return null
	var p := VoicePlayback.new()
	p.setup(tuning)
	p.bus = GameSettings.VOICES_BUS
	head.add_child(p)
	_players[id] = p
	return p

func _loopback_deliver(seq: int, data: PackedByteArray) -> void:
	await get_tree().create_timer(0.5).timeout
	if not loopback or _hooked_rig == null or not is_instance_valid(_hooked_rig):
		return
	if not _heads.has(LOOPBACK_ID) or not is_instance_valid(_heads[LOOPBACK_ID]):
		_heads[LOOPBACK_ID] = _hooked_rig.camera
	_deliver(LOOPBACK_ID, seq, data)

# ---------------------------------------------------------------- local rig hooks

func _hook_local_rig() -> void:
	if _hooked_rig != null and not is_instance_valid(_hooked_rig):
		_hooked_rig = null
		_mute_label = null
	var rig := get_tree().get_first_node_in_group("player_rig") as PlayerRig
	if rig == null or rig == _hooked_rig:
		return
	_hooked_rig = rig
	rig.left_hand.button_pressed.connect(_on_left_button)
	_update_mute_label()

func _on_left_button(action: String) -> void:
	if action == "primary_click":   # left thumbstick click
		toggle_mic_mute()

func _update_mute_label() -> void:
	if _hooked_rig == null or not is_instance_valid(_hooked_rig):
		return
	if _mute_label == null or not is_instance_valid(_mute_label):
		_mute_label = Label3D.new()
		_mute_label.text = "MIC OFF"
		_mute_label.font_size = 48
		_mute_label.pixel_size = 0.001
		_mute_label.modulate = Color(1.0, 0.25, 0.2)
		_mute_label.shaded = false
		_mute_label.no_depth_test = true
		_mute_label.render_priority = 100
		_mute_label.position = Vector3(-0.1, -0.12, -0.45)
		_hooked_rig.camera.add_child(_mute_label)
	_mute_label.visible = mic_muted
