class_name DreamMonster
extends Node3D
## The thing in the party hat. The host decides everything, the others only show what it sends.
## By day, once a button is pressed, it stands somewhere and watches. At night it hunts anyone outside
## and, now and then, looks through the window at someone inside. Very rarely it breaks that window and
## climbs in. Then it is slow enough to outrun, and everyone has to reach another house.

enum State { HIDDEN, STALK, SCREAM, HUNT, PROWL, PEEK, CATCH, LEAVE, BREAK_IN }
enum Visit { NONE, STARE, BREAK_IN }

signal caught(peer_id: int)
signal made_sound(slot: StringName, at: Vector3)   # host only
signal broke_in(house: int, window: int)           # host only
signal escape_over                                 # host only: everyone who ran is safe or caught
signal footstep(at: Vector3)                       # on every device

const SEND_INTERVAL := 0.05          # 20 Hz
const SMOOTHING := 16.0
const SNAP_DISTANCE := 14.0

# Hunting. Every pressed button adds SPEED_PER_BUTTON. A player's best leap is 8 m/s.
const RUN_SPEED := 16.0
const SPEED_PER_BUTTON := 2.0
const ACCELERATION := 22.0
const SPAWN_DISTANCE := 62.0
const SPAWN_MORE := 9.0              # per button from the third on, because it is faster then
const CLEAR_OF_PLAYERS := 45.0       # never appears closer than this to anybody
const CATCH_DISTANCE := 1.7
const DOORSTEP_GRACE := 1.0          # seconds outside before it notices
const SCREAM_TIME := 1.15
const CATCH_TIME := 1.1
const WALL_GAP := 0.85

# Visits, decided once every night
const STARE_CHANCE := 0.3
const BREAK_IN_CHANCE := 0.05        # not on the first night
const STARE_TIME := 2.2              # seconds somebody has to look at it before it goes (or comes in)
const STARE_LIMIT := 14.0
const LEAVE_DISTANCE := 45.0
const TV_WINDOW := 2                 # the television stands in front of this one

# After breaking in. Close behind you it slows down, far behind it catches up, so it stays on your heels.
const CLIMB_TIME := 2.4
const ESCAPE_SPEED_NEAR := 3.8
const ESCAPE_SPEED_FAR := 6.5
const ESCAPE_CATCH := 1.35
const INNER_DOOR := Vector2(1.95, -0.7)

# Watching by day
const RUSH_FROM_BUTTON := 3          # from here on, coming too close by day makes it attack
const RUSH_DISTANCE := 15.0
const RUSH_TIME := 5.0
const RUSH_WARNING := 2.0            # seconds of screaming before it runs, by day
const ADMIN_RUSH_TIME := 14.0
const GROWL_DISTANCE := 27.0         # from here it lets you hear that you are too close
const UNNOTICED_DISTANCE := 32.0     # if nobody has seen it by now it goes, instead of being walked into
const BUTTON_GAP := 27.0             # from RUSH_FROM_BUTTON on, it stays this far from buttons
const PATH_GAP := 20.0               # and this far from the straight way to them
const VANISH_DISTANCE := 17.0
const SEEN_ENOUGH := 1.2             # seconds somebody must have looked before it may disappear
const EDGE := 150.0

var stage := 0                       # buttons pressed so far
var state: State = State.HIDDEN

# Replicated from the host
var net_pos := Vector3.ZERO
var net_yaw := 0.0
var net_clip := -1                   # index in SmilerModel.CLIPS, -1 while it isn't there
var net_speed := 0.0

var model: SmilerModel
var unseen := false                  # on the device that is showing its face up close
var _ground: DreamGround
var _houses: Array[DreamHouse] = []
var _get_targets: Callable           # -> Array of {id, head, look, house}
var _lures: Callable                 # -> positions of the buttons not pressed yet
var _at_night := false
var _active := true
var _timer := 0.0
var _speed := 0.0
var _outside: Dictionary = {}        # peer id -> seconds outside
var _prey := -1
var _house: DreamHouse
var _window := 0
var _visit := Visit.NONE
var _visit_at := 0.0
var _night_time := 0.0
var _nights := 0
var _breaking := false
var _broken: DreamHouse              # broken into tonight
var _indoors := false
var _escape := false                 # the slow chase after breaking in
var _climb_from := Vector3.ZERO
var _goal := Vector3.ZERO
var _growled := false
var _seen := 0.0
var _unseen := 0.0
var _rush_left := 0.0                # above 0 while attacking by day
var _clip: StringName = &"stand"
var _step_timer := 0.0
var _shown := false

func _enter_tree() -> void:
	set_multiplayer_authority(1)
	var cfg := SceneReplicationConfig.new()
	for p in [^".:net_pos", ^".:net_yaw", ^".:net_clip", ^".:net_speed"]:
		cfg.add_property(p)
		cfg.property_set_spawn(p, false)
		cfg.property_set_replication_mode(p, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	var sync_node := $MultiplayerSynchronizer as MultiplayerSynchronizer
	sync_node.replication_config = cfg
	sync_node.replication_interval = SEND_INTERVAL

func _ready() -> void:
	model = SmilerModel.new()
	add_child(model)
	hide()

func configure(ground: DreamGround, houses: Array[DreamHouse], targets: Callable, lures: Callable) -> void:
	_ground = ground
	_houses = houses
	_get_targets = targets
	_lures = lures

# ---------------------------------------------------------------- told by the mode (host only)

func begin_night(length: float) -> void:
	_at_night = true
	_rush_left = 0.0
	_nights += 1
	_night_time = 0.0
	_visit_at = length * randf_range(0.2, 0.45)
	var roll := randf()
	_visit = Visit.NONE
	if roll < BREAK_IN_CHANCE and _nights > 1:
		_visit = Visit.BREAK_IN
	elif roll < BREAK_IN_CHANCE + STARE_CHANCE:
		_visit = Visit.STARE
	_vanish(1.5)

func end_night() -> void:
	_at_night = false
	_escape = false
	_breaking = false
	_indoors = false
	_broken = null
	_vanish(_watch_pause())

func button_pressed(total: int) -> void:
	stage = total
	if not _at_night and _rush_left <= 0.0:
		_vanish(2.5)                 # shows itself moments later

# From the admin panel. It comes as soon as it isn't busy chasing somebody.
func visit_now(kind: Visit) -> void:
	_visit = kind
	_visit_at = 0.0
	if state == State.HIDDEN:
		_timer = minf(_timer, 0.5)
	elif state == State.PROWL or state == State.PEEK:
		_breaking = _breaking or kind == Visit.BREAK_IN
		_visit = Visit.NONE

func attack_now(targets: Array) -> bool:
	if state == State.SCREAM or state == State.HUNT or state == State.CATCH or state == State.BREAK_IN:
		return false
	var outside := targets.filter(func(t: Dictionary) -> bool: return t.house == null)
	if outside.is_empty():
		return false
	var prey: Dictionary = outside.pick_random()
	if not _at_night:
		_rush_left = ADMIN_RUSH_TIME
	_appear(_spot_around(prey.head, SPAWN_DISTANCE, targets, CLEAR_OF_PLAYERS))
	_scream(prey, RUSH_WARNING)
	return true

func watch_now(targets: Array) -> bool:
	if _rush_left > 0.0:
		return false
	_vanish(0.0)
	_start_watching(targets)
	return state == State.STALK

func stop() -> void:
	_active = false
	_vanish(0.0)

func stop_syncing() -> void:
	($MultiplayerSynchronizer as MultiplayerSynchronizer).public_visibility = false

func run_speed() -> float:
	return RUN_SPEED + SPEED_PER_BUTTON * stage

# ---------------------------------------------------------------- host

func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or _ground == null:
		return
	if _active:
		var targets: Array = _get_targets.call()
		_time_outside(targets, delta)
		_timer -= delta
		if _at_night or _rush_left > 0.0:
			_think_night(targets, delta)
		elif stage > 0 or state == State.STALK:
			_think_day(targets, delta)
	net_pos = global_position
	net_yaw = rotation.y
	net_speed = _speed
	net_clip = -1 if state == State.HIDDEN else SmilerModel.CLIPS.find(_clip)

func _time_outside(targets: Array, delta: float) -> void:
	var now: Dictionary = {}
	for t: Dictionary in targets:
		if t.house == null:
			now[t.id] = _outside.get(t.id, 0.0) + delta
	_outside = now

func _nearest_outside(targets: Array) -> Dictionary:
	var best := {}
	var best_d := INF
	for t: Dictionary in targets:
		if t.house == null and _outside.get(t.id, 0.0) >= DOORSTEP_GRACE:
			var d := _flat(t.head - global_position).length()
			if d < best_d or state == State.HIDDEN and randf() < 0.5:
				best_d = d
				best = t
	return best

func _find(targets: Array, id: int) -> Dictionary:
	for t: Dictionary in targets:
		if t.id == id:
			return t
	return {}

func _think_night(targets: Array, delta: float) -> void:
	_night_time += delta
	if not _at_night:
		_rush_left -= delta
		if _rush_left <= 0.0 and state != State.CATCH:
			_vanish(_watch_pause())
			return
	match state:
		State.HIDDEN:
			if _timer > 0.0:
				return
			var prey := _nearest_outside(targets)
			if not prey.is_empty():
				_appear(_spot_around(prey.head, SPAWN_DISTANCE + SPAWN_MORE * maxi(stage - 2, 0), targets, CLEAR_OF_PLAYERS))
				_scream(prey, SCREAM_TIME + 0.15 * stage)
			elif _visit != Visit.NONE:
				_visit_a_house(targets)
		State.SCREAM:
			var prey := _find(targets, _prey)
			if not prey.is_empty():
				_face(prey.head, delta, 8.0)
			if _timer <= 0.0:
				_set_state(State.HUNT, &"creep" if _escape else &"sprint")
				_speed = 0.0 if _escape else run_speed() * 0.5
		State.HUNT:
			_hunt(targets, delta)
		State.PROWL, State.PEEK:
			_prowl(targets, delta)
		State.LEAVE:
			_run_off(targets, delta)
		State.BREAK_IN:
			_climb_in(delta)
		State.CATCH:
			if _timer <= 0.0 and _escape:
				_set_state(State.HUNT, &"creep")     # the others are still running
			elif _timer <= 0.0:
				_vanish(2.5)
				if not _at_night:
					_rush_left = 0.0

func _hunt(targets: Array, delta: float) -> void:
	var prey := _nearest_outside(targets)
	var last := _find(targets, _prey)
	if prey.is_empty() and not last.is_empty() and last.house == null:
		prey = last                    # only just stepped out again
	if prey.is_empty():
		if _escape:
			escape_over.emit()
		_house = null if last.is_empty() else last.house
		_leave()                       # they made it inside
		return
	_prey = prey.id
	var away := _flat(prey.head - global_position).length()
	var top := lerpf(ESCAPE_SPEED_NEAR, ESCAPE_SPEED_FAR, clampf((away - 5.0) / 14.0, 0.0, 1.0)) if _escape else run_speed()
	_speed = move_toward(_speed, top, ACCELERATION * delta)
	_go(prey.head, _speed, delta, 9.0)
	if _flat(prey.head - global_position).length() < (ESCAPE_CATCH if _escape else CATCH_DISTANCE) and absf(prey.head.y - global_position.y) < 4.5:
		_face(prey.head, 1.0, 100.0)
		_speed = 0.0
		_set_state(State.CATCH, &"lunge", CATCH_TIME)
		caught.emit(prey.id)

# Rare, so that it means something: at most once a night, and most nights not at all.
func _visit_a_house(targets: Array) -> void:
	var occupied: Array[DreamHouse] = []
	for t: Dictionary in targets:
		if t.house != null and not occupied.has(t.house):
			occupied.append(t.house)
	if occupied.is_empty() or _night_time < _visit_at:
		_timer = 0.5
		return
	_house = occupied.pick_random()
	_breaking = _visit == Visit.BREAK_IN
	_visit = Visit.NONE
	_window = _pick_window(targets)
	_seen = 0.0
	_unseen = 0.0
	_appear(_spot_around(_house.global_position, 26.0, targets, 18.0))
	_set_state(State.PROWL, &"creep")

# To stare: the window most in view. To break in: the one that leaves the way out of the front door free.
func _pick_window(targets: Array) -> int:
	var best := 0
	var best_score := -INF
	for i in DreamHouse.WINDOWS.size():
		if _breaking and i == TV_WINDOW:
			continue
		var at: Vector2 = DreamHouse.WINDOWS[i][1]
		var score := randf() * 0.4
		var clear := INF
		for t: Dictionary in targets:
			if t.house != _house:
				continue
			var p := _to_house(_house, t.head)
			var look := _house.global_basis.inverse() * (t.look as Vector3)
			score += Vector2(look.x, look.z).dot((at - p).normalized()) + (1.0 if _room(at * 0.9) == _room(p) else -1.0)
			var way: Array[Vector2] = [p, Vector2(0.0, 3.4)]
			if _room(p) == 2:
				way = [p, INNER_DOOR, Vector2(0.0, 3.4)]
			for k in way.size() - 1:
				clear = minf(clear, Geometry2D.get_closest_point_to_segment(at, way[k], way[k + 1]).distance_to(at))
		if _breaking:
			score = clear
		if score > best_score:
			best_score = score
			best = i
	return best

func _prowl(targets: Array, delta: float) -> void:
	var prey := _nearest_outside(targets)
	if not prey.is_empty():
		_scream(prey, 0.75)
		return
	var window: Array = DreamHouse.WINDOWS[_window]
	if state == State.PROWL:
		_speed = 3.0
		var spot := _from_house(_house, window[0])
		_go(spot, _speed, delta, 5.0)
		if _flat(spot - global_position).length() < 0.25:
			_speed = 0.0
			_set_state(State.PEEK, &"peek", STARE_LIMIT)
		return
	var glass := _from_house(_house, window[1]) + Vector3.UP * 1.3
	_face(glass, delta, 6.0)
	for t: Dictionary in targets:
		if t.house == _house and (t.look as Vector3).dot((glass - t.head).normalized()) > 0.8:
			_seen += delta
			break
	# It waits to be noticed. Only if nobody looks for a while does it tap on the glass.
	var before := _unseen
	_unseen += delta
	if _seen == 0.0 and before < 4.0 and _unseen >= 4.0:
		made_sound.emit(&"tap", glass)
	if _seen > STARE_TIME or _timer <= 0.0:
		if _breaking:
			_break_in()
		else:
			_leave()

func _break_in() -> void:
	_breaking = false
	_escape = true
	_indoors = true
	_broken = _house
	_climb_from = global_position
	_speed = 0.0
	_set_state(State.BREAK_IN, &"creep", CLIMB_TIME)
	broke_in.emit(_houses.find(_house), _window)

func _climb_in(delta: float) -> void:
	var at: Vector2 = DreamHouse.WINDOWS[_window][1]
	var inside := _broken.to_global(Vector3(at.x - signf(at.x) * 1.0 if absf(at.x) > 3.5 else at.x, 0.0, at.y - signf(at.y) * 1.0 if absf(at.y) > 3.2 else at.y))
	var k := smoothstep(0.25, 1.0, 1.0 - _timer / CLIMB_TIME)
	_face(inside, delta, 8.0)
	_speed = 2.0
	global_position = _climb_from.lerp(inside, k) + Vector3.UP * sin(k * PI) * 0.35
	if _timer <= 0.0:
		_set_state(State.HUNT, &"creep")

# Runs off into the dark and is gone.
func _leave() -> void:
	_escape = false
	_breaking = false
	_goal = _spot_around(_house.global_position if _house != null else global_position, LEAVE_DISTANCE, _get_targets.call(), 25.0)
	_set_state(State.LEAVE, &"sprint", 7.0)

func _run_off(targets: Array, delta: float) -> void:
	var prey := _nearest_outside(targets)
	if not prey.is_empty():
		_scream(prey, 0.75)
		return
	_speed = move_toward(_speed, 11.0, ACCELERATION * delta)
	_go(_goal, _speed, delta, 9.0)
	if _timer <= 0.0 or _flat(_goal - global_position).length() < 1.0:
		_vanish(2.0 if _at_night else _watch_pause())

func _think_day(targets: Array, delta: float) -> void:
	if state == State.HIDDEN:
		if _timer <= 0.0:
			_start_watching(targets)
		return
	var near := {}
	var near_d := INF
	var looked_at := false
	var face := global_position + Vector3.UP * 3.0
	for t: Dictionary in targets:
		var d := _flat(t.head - global_position).length()
		if d < near_d:
			near_d = d
			near = t
		looked_at = looked_at or (t.look as Vector3).dot((face - t.head).normalized()) > 0.6 and _ground.can_see(t.head, face)
	if near.is_empty():
		_vanish(_watch_pause())
		return
	_face(near.head, delta, 3.0)
	if _seen <= 0.3 and near_d < UNNOTICED_DISTANCE:
		_vanish(_watch_pause())
		return
	if stage >= RUSH_FROM_BUTTON and near.house == null:
		if near_d < RUSH_DISTANCE:
			_rush_left = RUSH_TIME + RUSH_WARNING
			_scream(near, RUSH_WARNING)
			return
		if near_d < GROWL_DISTANCE and not _growled:
			_growled = true
			made_sound.emit(&"growl", global_position + Vector3.UP * 2.0)
	if stage < RUSH_FROM_BUTTON and near_d < VANISH_DISTANCE:
		made_sound.emit(&"whisper", near.head)
		_vanish(_watch_pause())
		return
	# Gone once every player has looked away from it
	_seen += delta if looked_at else 0.0
	_unseen = 0.0 if looked_at else _unseen + delta
	if _unseen > (0.5 if _seen > SEEN_ENOUGH else 14.0):
		_vanish(_watch_pause())

# Somewhere in view, preferably near a button nobody has pressed yet.
func _start_watching(targets: Array) -> void:
	_timer = 1.0
	if targets.is_empty():
		return
	var who: Dictionary = targets.pick_random()
	var lures: Array = _lures.call()
	var distance := lerpf(62.0, 46.0, clampf((stage - 1) / 2.0, 0.0, 1.0))
	var best := Vector3.INF
	var best_score := -INF
	for i in 40:
		var a := randf() * TAU
		var p := _ground.on_ground(who.head + Vector3(sin(a), 0.0, cos(a)) * distance * randf_range(0.95, 1.3))
		if _flat(p).length() > EDGE or _near_house(p, 3.0) or not _ground.can_see(who.head, p + Vector3.UP * 2.5):
			continue
		if _nearest_player(p, targets) < CLEAR_OF_PLAYERS * 0.9 or stage >= RUSH_FROM_BUTTON and _in_the_way(p, targets, lures):
			continue
		var score := randf() * 1.5 + p.y * 0.12 + (who.look as Vector3).dot((p - who.head).normalized())
		for l: Vector3 in lures:
			if _flat(l - p).length() < 40.0:
				score += 1.5
		if score > best_score:
			best_score = score
			best = p
	if not best.is_finite():
		return
	_appear(best)
	_growled = false
	_seen = 0.0
	_unseen = 0.0
	_face(who.head, 1.0, 100.0)
	_set_state(State.STALK, [&"stand", &"stare", &"wave"].pick_random())

func _nearest_player(p: Vector3, targets: Array) -> float:
	var best := INF
	for t: Dictionary in targets:
		best = minf(best, _flat(t.head - p).length())
	return best

# Every button must be reachable without walking into it.
func _in_the_way(p: Vector3, targets: Array, lures: Array) -> bool:
	for l: Vector3 in lures:
		if _flat(l - p).length() < BUTTON_GAP:
			return true
		for t: Dictionary in targets:
			if Geometry3D.get_closest_point_to_segment(_flat(p), _flat(t.head), _flat(l)).distance_to(_flat(p)) < PATH_GAP:
				return true
	return false

func _watch_pause() -> float:
	return randf_range(0.7, 1.3) * lerpf(20.0, 6.0, clampf((stage - 1) / 3.0, 0.0, 1.0))

func _scream(prey: Dictionary, duration: float) -> void:
	_prey = prey.id
	_speed = 0.0
	_face(prey.head, 1.0, 100.0)
	_set_state(State.SCREAM, &"unfold", duration)
	made_sound.emit(&"scream", global_position + Vector3.UP * 3.0)

func _set_state(new_state: State, clip: StringName, duration := 0.0) -> void:
	state = new_state
	_clip = clip
	_timer = duration

func _appear(at: Vector3) -> void:
	global_position = at
	_speed = 0.0

func _vanish(pause: float) -> void:
	state = State.HIDDEN
	_speed = 0.0
	_timer = pause

# ---------------------------------------------------------------- moving around

static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)

func _face(point: Vector3, delta: float, turn_speed: float) -> void:
	var to := _flat(point - global_position)
	if to.length_squared() > 0.01:
		rotation.y = rotate_toward(rotation.y, atan2(to.x, to.z), turn_speed * delta)

func _go(goal: Vector3, speed: float, delta: float, turn_speed: float) -> void:
	var next := _route(goal)
	var to := _flat(next - global_position)
	_face(next, delta, turn_speed)
	var p := global_position + to.limit_length(speed * delta)
	for h in _houses:
		if not (_indoors and h == _broken):
			p = _push_out(h, p)
	global_position = _ground.on_ground(p)
	if _indoors:
		global_position.y = maxf(global_position.y, _broken.global_position.y)

# 0 outside, 1 the front room, 2 the back room
static func _room(p: Vector2) -> int:
	if absf(p.x) > DreamHouse.HALF.x or absf(p.y) > DreamHouse.HALF.y:
		return 0
	return 1 if p.y > INNER_DOOR.y else 2

# The next point to run to, through the doors of the broken house if need be.
func _route(goal: Vector3) -> Vector3:
	if _broken == null:
		return _way_around(goal)
	var here := _to_house(_broken, global_position)
	var to := _to_house(_broken, goal)
	var there := _room(to)
	if _indoors and here.y > 4.5:
		_indoors = false
	if not _indoors:
		if there == 0:
			return _way_around(goal)
		var porch := _from_house(_broken, Vector2(0.0, 4.6))
		if _flat(porch - global_position).length() > 0.4:
			return _way_around(porch)
		_indoors = true
	var room := 1 if here.y > INNER_DOOR.y else 2
	if room == there:
		return goal
	if room == 2 or there == 2:            # through the inner door
		var side := -1.0 if room == 2 else 1.0
		var ready := absf(here.x - INNER_DOOR.x) < 0.4 and absf(here.y - INNER_DOOR.y) < 0.75
		return _from_house(_broken, INNER_DOOR + Vector2(0.0, 0.65 * (-side if ready else side)))
	return _from_house(_broken, Vector2(0.0, 4.7 if absf(here.x) < 0.3 else 2.9))

func _to_house(h: DreamHouse, p: Vector3) -> Vector2:
	var l := h.to_local(p)
	return Vector2(l.x, l.z)

func _from_house(h: DreamHouse, p: Vector2) -> Vector3:
	return h.to_global(Vector3(p.x, 0.0, p.y))

func _near_house(p: Vector3, margin: float) -> bool:
	for h in _houses:
		var l := _to_house(h, p).abs() - DreamHouse.HALF
		if l.x < margin and l.y < margin:
			return true
	return false

func _push_out(h: DreamHouse, p: Vector3) -> Vector3:
	var l := _to_house(h, p)
	var half := DreamHouse.HALF + Vector2(WALL_GAP, WALL_GAP)
	var room := half - l.abs()
	if room.x <= 0.0 or room.y <= 0.0:
		return p
	if room.x < room.y:
		l.x = half.x * (1.0 if l.x >= 0.0 else -1.0)
	else:
		l.y = half.y * (1.0 if l.y >= 0.0 else -1.0)
	return _from_house(h, l)

# The goal itself, or the corner to run past first when a house is in between.
func _way_around(goal: Vector3) -> Vector3:
	for h in _houses:
		if _flat(h.global_position - global_position).length() > _flat(goal - global_position).length() + 12.0:
			continue
		var from := _to_house(h, global_position)
		var to := _to_house(h, _push_out(h, goal))
		if not _crosses(from, to):
			if _to_house(h, goal) != to and _near_house(goal, WALL_GAP):
				return _from_house(h, to)
			continue
		var c := DreamHouse.HALF + Vector2(WALL_GAP, WALL_GAP) * 1.15
		var best := to
		var best_d := INF
		var corners: Array[Vector2] = [c, Vector2(-c.x, c.y), -c, Vector2(c.x, -c.y)]   # in order around the house
		for i in 4:
			var corner := corners[i]
			if from.distance_to(corner) < 0.05 or _crosses(from, corner):
				continue
			var rest := corner.distance_to(to)
			if _crosses(corner, to):    # one more corner to go. Real lengths, or it would turn back halfway
				rest = INF
				for next: Vector2 in [corners[(i + 1) % 4], corners[(i + 3) % 4]]:
					if not _crosses(next, to):
						rest = minf(rest, corner.distance_to(next) + next.distance_to(to))
			var d := from.distance_to(corner) + rest
			if d < best_d:
				best_d = d
				best = corner
		return _from_house(h, best)
	return goal

func _crosses(a: Vector2, b: Vector2) -> bool:
	var half := DreamHouse.HALF + Vector2(WALL_GAP, WALL_GAP) * 0.98
	var box := AABB(Vector3(-half.x, -1.0, -half.y), Vector3(half.x * 2.0, 2.0, half.y * 2.0))
	return box.intersects_segment(Vector3(a.x, 0.0, a.y), Vector3(b.x, 0.0, b.y)) != null

# On the ground, that far from the centre, away from houses, and with that much room to every player.
func _spot_around(center: Vector3, distance: float, targets := [], room := 0.0) -> Vector3:
	var p := center
	var best := center
	var best_room := -1.0
	for i in 40:
		var a := randf() * TAU
		p = _ground.on_ground(center + Vector3(sin(a), 0.0, cos(a)) * distance)
		if _flat(p).length() > EDGE or _near_house(p, 3.0):
			continue
		var free := _nearest_player(p, targets)
		if free >= room:
			return p
		if free > best_room:
			best_room = free
			best = p
	return best if best_room >= 0.0 else p

# ---------------------------------------------------------------- everyone

func _process(delta: float) -> void:
	if _ground == null:
		return
	var there := net_clip >= 0 and net_clip < SmilerModel.CLIPS.size()
	if not multiplayer.is_server() and there:
		if not _shown or global_position.distance_to(net_pos) > SNAP_DISTANCE:
			global_position = net_pos
			rotation.y = net_yaw
		var w := 1.0 - exp(-SMOOTHING * delta)
		global_position = global_position.lerp(net_pos, w)
		rotation.y = lerp_angle(rotation.y, net_yaw, w)
	_shown = there
	visible = there and not unseen
	if not there:
		return
	var clip := SmilerModel.CLIPS[net_clip]
	var running := clip == &"sprint" or clip == &"creep"
	# On all fours it follows the slope
	var ahead := global_transform.basis.z
	var rise := _ground.height_at(global_position.x + ahead.x, global_position.z + ahead.z) - _ground.height_at(global_position.x - ahead.x, global_position.z - ahead.z)
	model.rotation.x = lerp_angle(model.rotation.x, -atan2(rise, 2.0) if running else 0.0, 1.0 - exp(-10.0 * delta))
	model.watched = Vector3.INF if clip == &"wave" else _nearest_head()
	model.show_clip(clip, net_speed)
	if clip == &"sprint" or clip == &"creep" and net_speed > 3.5:
		_step_timer -= delta
		if _step_timer <= 0.0:
			_step_timer = 0.15 if clip == &"sprint" else 0.24
			footstep.emit(global_position)

func _nearest_head() -> Vector3:
	var best := Vector3.INF
	var best_d := 90.0
	for a in get_tree().get_nodes_in_group("avatars"):
		var p: Vector3 = a.head_vis.global_position
		var d := p.distance_to(global_position)
		if d < best_d:
			best_d = d
			best = p
	return best
