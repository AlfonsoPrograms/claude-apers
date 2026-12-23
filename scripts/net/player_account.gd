class_name PlayerAccount
extends Node
## Who this device is, and which badges players have. Badges live on the server in server/online.
## A player proves who they are to a room with a ticket, which only works in that room and for that player.
## Without internet everything still works, just without badges.

signal changed                       # our own badges are known or different

const OWNER := "owner"
const NO_ROOM := "00000000000000000000000000000000"
const TIMEOUT := 8.0

var url := ""                        # https address of the server
var id := ""                         # empty until the server has answered
var badges: Array[String] = []

static func my_key() -> String:
	var key: Variant = PlayerPrefs.read("key", "")
	if not key is String or (key as String).length() != 64 or not (key as String).is_valid_hex_number():
		key = Crypto.new().generate_random_bytes(32).hex_encode()
		PlayerPrefs.write("key", key)
	return key

static func id_of(key: String) -> String:
	return key.sha256_text().left(20)

static func random_salt() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()

# The code we typed ourselves is part of the name, so a dishonest host can't pass our ticket off in someone else's room.
static func room_name(code: String, salt: String) -> String:
	return ("%s.%s" % [code.to_upper(), salt]).sha256_text().left(32)

static func my_id() -> String:
	return id_of(my_key())

func is_owner() -> bool:
	return badges.has(OWNER)

# Returns our ticket for a room, "" if the server can't be reached. Also updates our own badges.
func get_ticket(room := NO_ROOM, peer := 1) -> String:
	var r := await _post("/ticket", {"key": my_key(), "room": room, "peer": peer})
	if not r.has("ticket"):
		return ""
	id = str(r.id)
	badges = _read_badges(r)
	changed.emit()
	return str(r.ticket)

# Returns {id, badges} for someone else's ticket, {} if it is not real.
func check(ticket: String, room: String, peer: int) -> Dictionary:
	var r := await _post("/check", {"ticket": ticket, "room": room, "peer": peer})
	return {"id": str(r.id), "badges": _read_badges(r)} if r.has("id") else {}

func give(player_id: String, badge: String, on: bool) -> bool:
	return (await _post("/badge", {"key": my_key(), "to": player_id, "badge": badge, "on": on})).has("id")

static func _read_badges(r: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if r.get("badges") is Array:
		for b: Variant in r.badges:
			out.append(str(b))
	return out

func _post(path: String, body: Dictionary) -> Dictionary:
	if url == "":
		return {}
	var http := HTTPRequest.new()
	http.timeout = TIMEOUT
	http.use_threads = true          # connecting must not hold up a frame
	http.body_size_limit = 8192
	add_child(http)
	var answer := {}
	if http.request(url + path, ["Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify(body)) == OK:
		var r: Array = await http.request_completed
		var parser := JSON.new()
		if r[0] == HTTPRequest.RESULT_SUCCESS and r[1] == 200 and parser.parse((r[3] as PackedByteArray).get_string_from_utf8()) == OK and parser.data is Dictionary:
			answer = parser.data
	http.queue_free()
	return answer
