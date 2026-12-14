class_name MatchFlow
extends Node
## Match flow (node World/MatchFlow): LOBBY -> COUNTDOWN -> WALKING -> WIN_SCREEN -> LOBBY.
## The server owns the state: players mark themselves ready (key R, request_set_ready RPC), the countdown
## starts once everyone is ready (at least config.min_players_to_start), walking starts when it ends,
## and the match ends when one walker is left (rules in MatchRules). The state is pushed to every
## client, which shows it in MatchHud. Walkers that join while a match runs wait for the next lobby.

enum State { LOBBY, COUNTDOWN, WALKING, WIN_SCREEN }

## Both sides. Emitted when the state changes.
signal state_changed(state: int)

@export var config: WalkConfig = preload("res://config/walk_config.tres")

var state: int = State.LOBBY
## Peer ids that marked themselves ready (both sides).
var ready_peers: Array = []
## Lobby: connected players. Walking: walkers still alive (both sides).
var player_count := 0
## Countdown / win screen: seconds left when the state last changed (both sides, counted down locally).
var seconds_left := 0.0
## Win screen: winner's peer id (MatchRules.NO_WINNER for none) and name.
var winner_id := MatchRules.NO_WINNER
var winner_name := ""

var _alive := {}  # server: peer_id -> true while walking
var _fallen_this_tick := {}  # server: peer_id -> road progress at elimination
var _resolve_queued := false
var _forced_start := false  # server: countdown began from request_start, so one player is enough
var _timer := 0.0

@onready var world: Node = get_parent()
@onready var _watch: EliminationWatch = $"../EliminationWatch"


func _ready() -> void:
	if Autoloads.network().is_server():
		Autoloads.network().player_joined.connect(_on_player_joined)
		Autoloads.network().player_left.connect(func(_id: int, _reason: int) -> void: _on_roster_changed.call_deferred())
		Autoloads.events().player_eliminated.connect(_on_player_eliminated)
		_watch.active = false
	if DisplayServer.get_name() != "headless":
		add_child(MatchHud.new())


## Server only. Called by World for each walker it spawns.
func on_walker_spawned(walker: Walker) -> void:
	walker.can_walk = false
	_on_roster_changed.call_deferred()


## Client: mark yourself ready (or not).
func set_ready(value: bool) -> void:
	request_set_ready.rpc_id(1, value)


@rpc("any_peer", "call_remote", "reliable")
func request_set_ready(value: bool) -> void:
	if not Autoloads.network().is_server() or state != State.LOBBY:
		return
	var sender := multiplayer.get_remote_sender_id()
	if world.get_walker(sender) == null:
		return
	if value and not ready_peers.has(sender):
		ready_peers.append(sender)
	elif not value:
		ready_peers.erase(sender)
	_on_roster_changed()


## Client: start the countdown now, without waiting for the other players or the minimum player count.
func request_start_now() -> void:
	request_start.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func request_start() -> void:
	if not Autoloads.network().is_server() or state != State.LOBBY:
		return
	if world.get_walker(multiplayer.get_remote_sender_id()) == null:
		return
	_forced_start = true
	_enter(State.COUNTDOWN, config.countdown_seconds)


func _process(delta: float) -> void:
	if seconds_left > 0.0:
		seconds_left = maxf(seconds_left - delta, 0.0)
	if not Autoloads.network().is_server():
		return
	if state == State.COUNTDOWN or state == State.WIN_SCREEN:
		_timer -= delta
		if _timer <= 0.0:
			if state == State.COUNTDOWN:
				_start_walking()
			else:
				_back_to_lobby()


func _on_player_joined(peer_id: int) -> void:
	# World spawns the walker on the same signal; this peer needs the current state either way.
	_push_state.call_deferred(peer_id)


func _on_roster_changed() -> void:
	if not Autoloads.network().is_server():
		return
	var connected := _connected_ids()
	ready_peers = ready_peers.filter(func(id: int) -> bool: return connected.has(id))
	match state:
		State.LOBBY:
			if connected.size() >= config.min_players_to_start and ready_peers.size() == connected.size():
				_enter(State.COUNTDOWN, config.countdown_seconds)
				return
		State.COUNTDOWN:
			if connected.size() < (1 if _forced_start else config.min_players_to_start):
				_forced_start = false
				_enter(State.LOBBY, 0.0)
				return
		State.WALKING:
			return  # leaving mid-match arrives as an elimination
	_push_state()


func _connected_ids() -> Array:
	var ids := []
	for walker: Walker in world.walkers.get_children():
		if not walker.is_queued_for_deletion():
			ids.append(walker.peer_id)
	return ids


func _enter(new_state: int, seconds: float) -> void:
	state = new_state
	_timer = seconds
	seconds_left = seconds
	_push_state()


func _start_walking() -> void:
	_alive.clear()
	_fallen_this_tick.clear()
	Autoloads.events().reset()
	for id in _connected_ids():
		_alive[id] = true
		var walker: Walker = world.get_walker(id)
		walker.rhythm.reset_exertion()
		walker.can_walk = true
	_watch.active = true
	_watch.arm_all()
	print("[match] walking, %d players" % _alive.size())
	_enter(State.WALKING, 0.0)


func _on_player_eliminated(peer_id: int, _reason: int) -> void:
	if state != State.WALKING or not _alive.has(peer_id):
		return
	_alive.erase(peer_id)
	var walker: Walker = world.get_walker(peer_id)
	_fallen_this_tick[peer_id] = world.map.progress_at(walker.global_position) if walker else 0.0
	if not _resolve_queued:
		_resolve_queued = true
		_resolve.call_deferred()


## Runs once at the end of the frame, so every elimination of the same tick is in.
func _resolve() -> void:
	_resolve_queued = false
	var result := MatchRules.resolve(_alive.keys(), _fallen_this_tick)
	_fallen_this_tick.clear()
	if result == MatchRules.CONTINUE:
		_push_state()
		return
	winner_id = result
	winner_name = MatchRules.player_name(result) if result != MatchRules.NO_WINNER else ""
	_watch.active = false
	print("[match] over, winner=%s" % (winner_name if winner_name != "" else "none"))
	_enter(State.WIN_SCREEN, config.win_screen_seconds)


func _back_to_lobby() -> void:
	_forced_start = false
	ready_peers.clear()
	_alive.clear()
	Autoloads.events().reset()
	winner_id = MatchRules.NO_WINNER
	winner_name = ""
	world.respawn_all()
	_enter(State.LOBBY, 0.0)


## Server only. Sends the state to one peer, or to everyone when peer_id is 0.
func _push_state(peer_id := 0) -> void:
	player_count = _alive.size() if state == State.WALKING else _connected_ids().size()
	var data := {"ready": ready_peers, "count": player_count, "seconds": seconds_left, "winner": winner_id, "name": winner_name}
	if peer_id == 0:
		_sync_state.rpc(state, data)
		state_changed.emit(state)
	else:
		_sync_state.rpc_id(peer_id, state, data)


@rpc("authority", "call_remote", "reliable")
func _sync_state(new_state: int, data: Dictionary) -> void:
	state = new_state
	ready_peers = data["ready"]
	player_count = data["count"]
	seconds_left = data["seconds"]
	winner_id = data["winner"]
	winner_name = data["name"]
	state_changed.emit(state)
