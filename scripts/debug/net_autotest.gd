extends Node
## Scripted session check driven by tools/net_smoke.ps1 (added by main.gd for --autotest/--autotest-peers).
## Server: waits for N players to join and walk, then for all of them to leave as eliminations with
##   their walkers despawned; exits 0, or 1 on timeout.
## Client: walks with alternating feet and a turning aim until it has seen every other walker move,
##   then leaves: --autotest-exit=quit sends the quit notice, --autotest-exit=drop just drops.
##   --autotest-exit=stop walks straight, then stops pressing until the server eliminates it;
##   --autotest-exit=offroad walks straight, then walks off the road until the server eliminates it.
##   Both then check the server ignores their foot presses and that they spectate, then quit.
## Lines starting with "SMOKE" are what the script checks.

const MOVE_THRESHOLD := 1.0
## Client: keep walking this long after seeing everyone move, so the others can see us move too.
const LINGER := 4.0
const CONVOY_MIN_GAP := 3.0
## Client: seconds of foot presses after elimination that must not move the body.
const DOWN_CHECK := 2.0
const DOWN_TOLERANCE := 0.2

var expect_peers := 2
var exit_mode := "quit"
var timeout := 60.0
var server_side := false

var _elapsed := 0.0
var _first_seen := {}  # peer_id -> first position seen
var _moved := {}  # peer_id -> true
var _joined := {}
var _eliminated := {}
var _foot := 0
var _next_press := 0.0
var _presses := 0
var _all_moved_at := -1.0
var _finished := false
var _convoy_logged := false
var _convoy_moved := false
var _convoy_first := {}
var _convoy_min_gap := INF
var _doomed := false  # client walked its last stretch and is waiting for elimination
var _seen_warnings := {}  # "kind level" -> true
var _doomed_count := 0  # set by --autotest-doomed: players that wait for a timer elimination
var _next_ready := 0.0
var _flow_logged := false
var _down_since := -1.0
var _down_position := Vector3.ZERO


func configure(args: Dictionary, is_server: bool) -> void:
	server_side = is_server
	expect_peers = int(args.get("autotest-peers", "2"))
	exit_mode = str(args.get("autotest-exit", "quit"))
	timeout = float(args.get("autotest-timeout", "60"))
	_doomed_count = int(args.get("autotest-doomed", "0"))


func _ready() -> void:
	if server_side:
		Autoloads.network().player_joined.connect(func(peer_id: int) -> void: _joined[peer_id] = true)
		Autoloads.events().player_eliminated.connect(_on_eliminated)
		Autoloads.events().player_warned.connect(_on_warned)


func _process(delta: float) -> void:
	if _finished:
		return
	_elapsed += delta
	if _elapsed > timeout:
		_finish(1, "FAIL timeout after %.0fs: joined=%d moved=%d eliminated=%d" % [timeout, _joined.size(), _moved.size(), _eliminated.size()])
		return
	var walkers := get_tree().root.get_node_or_null("Main/World/Walkers")
	if walkers == null:
		return
	_track_movement(walkers)
	_track_convoy(walkers)
	if server_side:
		_server_tick(walkers)
	else:
		_client_tick(walkers)


func _track_movement(walkers: Node) -> void:
	for walker in walkers.get_children():
		var peer_id := int(str(walker.name))
		if not _first_seen.has(peer_id):
			_first_seen[peer_id] = walker.global_position
		elif not _moved.has(peer_id) and walker.global_position.distance_to(_first_seen[peer_id]) > MOVE_THRESHOLD:
			_moved[peer_id] = true
			_log("%s saw walker %d move" % [_who(), peer_id])


## SMOKE checks: every client sees config.vehicle_count vehicles, they move, none comes near a walker.
func _track_convoy(walkers: Node) -> void:
	var vehicles := get_tree().root.get_node_or_null("Main/World/Convoy/Vehicles")
	if vehicles == null:
		return
	var expected: int = Autoloads.network().config.vehicle_count
	if vehicles.get_child_count() != expected:
		return
	if not _convoy_logged:
		_convoy_logged = true
		_log("%s sees %d vehicles" % [_who(), expected])
	for vehicle in vehicles.get_children():
		if not _convoy_first.has(vehicle.name):
			_convoy_first[vehicle.name] = vehicle.global_position
		elif not _convoy_moved and vehicle.global_position.distance_to(_convoy_first[vehicle.name]) > MOVE_THRESHOLD:
			_convoy_moved = true
			_log("%s saw vehicles move" % _who())
		for walker in walkers.get_children():
			if walker.is_eliminated:
				continue  # bodies stay where they fell
			var gap: float = vehicle.global_position.distance_to(walker.global_position)
			if gap < _convoy_min_gap:
				_convoy_min_gap = gap
				if gap < CONVOY_MIN_GAP:
					_log("FAIL %s vehicle %s within %.1f m of walker %s" % [_who(), vehicle.name, gap, walker.name])


func _server_tick(walkers: Node) -> void:
	if _eliminated.size() >= expect_peers and walkers.get_child_count() == 0:
		var all_moved := _joined.keys().all(func(peer_id: int) -> bool: return _moved.has(peer_id))
		if _joined.size() >= expect_peers and all_moved:
			_finish(0, "server PASS: %d players joined, walked, left and were despawned" % _joined.size())
		else:
			_finish(1, "FAIL server: players left before all walked (joined=%d moved=%d)" % [_joined.size(), _moved.size()])


func _client_tick(walkers: Node) -> void:
	if not Autoloads.network().is_client():
		return
	var me := multiplayer.get_unique_id()
	var walker := walkers.get_node_or_null(str(me))
	if walker == null:
		return
	var input: WalkerInput = walker.get_node("WalkerInput")
	var flow: MatchFlow = get_tree().root.get_node("Main/World/MatchFlow")
	if flow.state == MatchFlow.State.LOBBY:
		if not flow.ready_peers.has(me) and _elapsed >= _next_ready:
			_next_ready = _elapsed + 1.0
			flow.set_ready(true)
		return
	if not _flow_logged:
		_flow_logged = true
		_log("client %d sees match state %s" % [me, MatchFlow.State.keys()[flow.state]])
	if flow.state == MatchFlow.State.COUNTDOWN:
		return
	if walker.is_eliminated:
		_eliminated_tick(walker, input)
		return
	_track_own_warnings(walker)
	if exit_mode == "stop" or exit_mode == "offroad":
		# Straight up the road, so only the tested rule can eliminate this walker.
		input.aim_override = Vector2(0, -1)
		if _doomed and exit_mode == "offroad":
			input.aim_override = _away_from_road(walker.global_position)
	else:
		input.aim_override = Vector2(sin(_elapsed * 0.5), -cos(_elapsed * 0.5))
	if _elapsed >= _next_press and not (_doomed and exit_mode == "stop"):
		input.press_foot(_foot)
		_foot = 1 - _foot
		# Strides chain back to back, so each press lands in the middle of the timing window before the
		# current stride ends: first gap stride - window/2, then one press per stride_duration.
		var config: WalkConfig = Autoloads.network().config
		_presses += 1
		if _presses == 1:
			_next_press = _elapsed + config.stride_duration - config.timing_window * 0.5
		else:
			_next_press += config.stride_duration

	var others_moved := _moved.keys().filter(func(peer_id: int) -> bool: return peer_id != me).size()
	if _all_moved_at < 0.0 and _moved.has(me) and others_moved >= expect_peers - 1:
		_all_moved_at = _elapsed
		_log("client %d saw %d other walkers move" % [me, others_moved])
	if _all_moved_at >= 0.0 and _elapsed - _all_moved_at > LINGER:
		if exit_mode == "stop" or exit_mode == "offroad":
			if not _doomed:
				_doomed = true
				_log("client %d %s" % [me, "stops walking" if exit_mode == "stop" else "walks off the road"])
		elif _others_eliminated(walkers) >= _doomed_count:
			# Stay in until the timed-out players are down, or the last one standing would end the match
			# before their timers ran out.
			_leave()


func _others_eliminated(walkers: Node) -> int:
	return walkers.get_children().filter(func(w: Node) -> bool: return w.is_eliminated).size()


func _track_own_warnings(walker: Walker) -> void:
	for pair in [["STOP", walker.stop_warning], ["OFF_ROAD", walker.offroad_warning]]:
		var key: String = "%s %d" % pair
		if pair[1] > 0 and not _seen_warnings.has(key):
			_seen_warnings[key] = true
			_log("client %d sees warning kind=%s level=%d" % [multiplayer.get_unique_id(), pair[0], pair[1]])


## Direction from the nearest centreline point to the walker, on the ground plane.
func _away_from_road(pos: Vector3) -> Vector2:
	var map: RoadMap = get_tree().root.get_node("Main/World/Map")
	var offset := pos - map.point_at(map.progress_at(pos))
	var away := Vector2(offset.x, offset.z)
	return away.normalized() if away.length() > 0.1 else Vector2(1, 0)


## Eliminated client: keeps pressing feet (the server must ignore them), checks the body stays put and
## the camera spectates, then quits.
func _eliminated_tick(walker: Walker, input: WalkerInput) -> void:
	var me := multiplayer.get_unique_id()
	if _down_since < 0.0:
		_down_since = _elapsed
		_down_position = walker.global_position
		var camera := walker.get_node_or_null("Camera")
		var watching: int = camera._spectated_walker().peer_id if camera else -1
		_log("client %d eliminated reason=%s, spectating P%d" % [me, Autoloads.events().reason_name(walker.elimination_reason), watching])
	if _elapsed >= _next_press:
		input.press_foot(_foot)
		_foot = 1 - _foot
		_next_press = _elapsed + 0.4
	if _elapsed - _down_since < DOWN_CHECK:
		return
	var moved := walker.global_position.distance_to(_down_position)
	if moved > DOWN_TOLERANCE:
		_log("FAIL client %d moved %.2f m after elimination" % [me, moved])
	else:
		_log("client %d stayed down after elimination" % me)
	_leave()


func _leave() -> void:
	_finished = true
	_log("client %d leaving (%s)" % [multiplayer.get_unique_id(), exit_mode])
	if exit_mode == "drop":
		Autoloads.network().close()
	else:
		await Autoloads.network().leave()
	get_tree().quit(0)


func _on_eliminated(peer_id: int, reason: int) -> void:
	_eliminated[peer_id] = reason
	_log("server eliminated player=%d reason=%s" % [peer_id, Autoloads.events().reason_name(reason)])


func _on_warned(peer_id: int, kind: int, level: int) -> void:
	_log("server warned player=%d kind=%s level=%d" % [peer_id, Autoloads.events().warning_name(kind), level])


func _finish(code: int, message: String) -> void:
	_finished = true
	_log(message)
	get_tree().quit(code)


func _who() -> String:
	return "server" if server_side else "client %d" % multiplayer.get_unique_id()


func _log(message: String) -> void:
	print("SMOKE %s" % message)
