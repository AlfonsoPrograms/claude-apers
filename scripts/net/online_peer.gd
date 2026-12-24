class_name OnlinePeer
extends MultiplayerPeerExtension
## Plays over the internet through the small code server in server/online.
## Works like ENetMultiplayerPeer: the host is peer 1 and clients only talk to the host.
## Everything travels over one WebSocket, which needs no port forwarding and no plugin.
## Packets are gathered and sent about 30 times a second, because the free server counts messages.

const PROTOCOL := 1            # must match server/online/src/worker.js
const CODE_LENGTH := 5         # Wi-Fi codes have 4 letters, so the length tells them apart
const HEADER := 9
const SEND_INTERVAL_MSEC := 33
const KEEP_ALIVE_MSEC := 2000
const SILENCE_MSEC := 15000    # headset asleep or network gone
const CONGESTED_BYTES := 24000 # waiting data above this means old voice and positions are not worth sending
const BUFFER_BYTES := 1 << 20
const CLOSE_REASONS := {
	4001: "Your game and the online server are different versions.",
	4003: "That room is full.",
	4004: "No room with that code. Check the letters.",
	4010: "The host left.",
	4011: "You were disconnected. Join again with the same code.",
}

var code := ""                 # set once a hosted room is open
var problem := ""              # why the connection ended, for the player to read

var _ws := WebSocketPeer.new()
var _status := MultiplayerPeer.CONNECTION_DISCONNECTED
var _id := 1
var _target := 0
var _mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _channel := 0
var _refusing := false
var _incoming: Array[Dictionary] = []
var _outgoing := PackedByteArray()
var _heard: Dictionary = {}    # peer id -> when we last got anything from it
var _next_send := 0
var _last_send := 0

func host(url: String) -> Error:
	_id = 1
	return _open("%s/host?v=%d" % [url, PROTOCOL])

func join(url: String, room_code: String) -> Error:
	_id = randi_range(2, 0x7fffffff)
	return _open("%s/join/%s?v=%d&id=%d" % [url, room_code.to_upper(), PROTOCOL, _id])

func _open(url: String) -> Error:
	_ws.inbound_buffer_size = BUFFER_BYTES
	_ws.outbound_buffer_size = BUFFER_BYTES
	_ws.max_queued_packets = 4096
	var err := _ws.connect_to_url(url)
	if err == OK:
		_status = MultiplayerPeer.CONNECTION_CONNECTING
	return err

# ---------------------------------------------------------------- traffic

func _poll() -> void:
	if _status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	_ws.poll()
	while _ws.get_available_packet_count() > 0:
		var data := _ws.get_packet()
		if _ws.was_string_packet():
			_on_control(data.get_string_from_utf8())
		else:
			_unpack(data)
		if _status == MultiplayerPeer.CONNECTION_DISCONNECTED:
			return   # a signal above ended the session
	if _ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		_lost(CLOSE_REASONS.get(_ws.get_close_code(), ""))
		return
	if _status != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	var now := Time.get_ticks_msec()
	for id: int in _heard.keys():
		if now - _heard[id] > SILENCE_MSEC:
			if _id == 1:
				_heard[id] = now   # asked once, the server confirms with "left"
				_disconnect_peer(id, false)
			else:
				_lost("")
				return
	if _outgoing.is_empty() and now - _last_send > KEEP_ALIVE_MSEC:
		_append(0, 0, PackedByteArray())
	if now >= _next_send:
		_flush()

func _on_control(text: String) -> void:
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary:
		return
	if data.has("hosted"):
		code = str(data["hosted"])
		_status = MultiplayerPeer.CONNECTION_CONNECTED
	elif data.has("joined"):
		_status = MultiplayerPeer.CONNECTION_CONNECTED
		_heard[1] = Time.get_ticks_msec()
		peer_connected.emit(1)
	elif data.has("peer"):
		var id := int(data["peer"])
		_heard[id] = Time.get_ticks_msec()
		peer_connected.emit(id)
	elif data.has("left"):
		var id := int(data["left"])
		if _heard.erase(id):
			_incoming = _incoming.filter(func(p: Dictionary) -> bool: return p["from"] != id)
			peer_disconnected.emit(id)

func _unpack(data: PackedByteArray) -> void:
	var at := 0
	while at + HEADER <= data.size():
		var from := data.decode_s32(at)
		var info := data[at + 4]
		var length := data.decode_u32(at + 5)
		at += HEADER
		if at + length > data.size():
			return
		if _heard.has(from):
			_heard[from] = Time.get_ticks_msec()
			if length > 0:   # empty ones only say "still here"
				_incoming.append({"from": from, "mode": info & 3, "channel": info >> 2, "data": data.slice(at, at + length)})
		at += length

func _append(target: int, info: int, data: PackedByteArray) -> void:
	var at := _outgoing.size()
	_outgoing.resize(at + HEADER)
	_outgoing.encode_s32(at, target)
	_outgoing[at + 4] = info
	_outgoing.encode_u32(at + 5, data.size())
	_outgoing.append_array(data)

func _flush() -> void:
	if _outgoing.is_empty() or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	_last_send = Time.get_ticks_msec()
	_next_send = _last_send + SEND_INTERVAL_MSEC
	if _ws.send(_outgoing) == OK:
		_outgoing.clear()
	elif _outgoing.size() > BUFFER_BYTES:
		_lost("Your internet connection is too slow.")

func _lost(reason: String) -> void:
	problem = reason
	_close()

# ---------------------------------------------------------------- MultiplayerPeer

func _close() -> void:
	if _status == MultiplayerPeer.CONNECTION_CONNECTED:
		_flush()
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	_ws.close()
	_heard.clear()
	_incoming.clear()
	_outgoing.clear()
	# The goodbye still has to leave after nobody polls this peer any more
	var ws := _ws
	var tree := Engine.get_main_loop() as SceneTree
	for i in 60:
		if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			return
		ws.poll()
		await tree.process_frame

func _disconnect_peer(peer: int, _force: bool) -> void:
	if _id == 1:
		_flush()   # whatever we told them last arrives first
		_ws.send_text(JSON.stringify({"kick": peer}))
	else:
		_close()

func _put_packet_script(data: PackedByteArray) -> Error:
	if _status != MultiplayerPeer.CONNECTION_CONNECTED:
		return ERR_UNCONFIGURED
	if _mode != MultiplayerPeer.TRANSFER_MODE_RELIABLE and _ws.get_current_outbound_buffered_amount() > CONGESTED_BYTES:
		return OK
	_append(_target, _mode | (_channel << 2), data)
	return OK

func _get_packet_script() -> PackedByteArray:
	return _incoming.pop_front()["data"] if not _incoming.is_empty() else PackedByteArray()

func _get_available_packet_count() -> int:
	return _incoming.size()

func _get_packet_peer() -> int:
	return _incoming[0]["from"] if not _incoming.is_empty() else 0

func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return _incoming[0]["mode"] if not _incoming.is_empty() else MultiplayerPeer.TRANSFER_MODE_RELIABLE

func _get_packet_channel() -> int:
	return _incoming[0]["channel"] if not _incoming.is_empty() else 0

func _get_max_packet_size() -> int:
	return 1 << 18

func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _status

func _get_unique_id() -> int:
	return _id

func _is_server() -> bool:
	return _id == 1

func _is_server_relay_supported() -> bool:
	return true

func _set_target_peer(peer: int) -> void:
	_target = peer

func _set_transfer_mode(mode: MultiplayerPeer.TransferMode) -> void:
	_mode = mode

func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode

func _set_transfer_channel(channel: int) -> void:
	_channel = clampi(channel, 0, 63)

func _get_transfer_channel() -> int:
	return _channel

func _set_refuse_new_connections(refuse: bool) -> void:
	_refusing = refuse

func _is_refusing_new_connections() -> bool:
	return _refusing
