extends Node
## Server-side match event bus (autoload "MatchEvents"). Match logic listens to player_eliminated;
## anything that kills a walker (disconnect, quit, stop timer, off-road timer) calls report_elimination.
## EliminationWatch reports stop-timer and off-road warnings through report_warning.

## STOP_TIMEOUT covers stopping and falling below minimum pace. New values go at the end.
enum Reason { DISCONNECT, QUIT, STOP_TIMEOUT, OFF_ROAD }
## Which timer a warning is for (same values as EliminationTimers.Kind).
enum Warning { STOP, OFF_ROAD }

## Server only. Emitted once per player; reason is a Reason value.
signal player_eliminated(peer_id: int, reason: int)
## Server only. A walker's stop or off-road timer reached warning `level` (1 = first warning).
signal player_warned(peer_id: int, kind: int, level: int)

var _eliminated := {}


func report_elimination(peer_id: int, reason: int) -> void:
	if not Autoloads.network().is_server() or _eliminated.has(peer_id):
		return
	_eliminated[peer_id] = reason
	print("[match] player %d eliminated (%s)" % [peer_id, reason_name(reason)])
	player_eliminated.emit(peer_id, reason)


func report_warning(peer_id: int, kind: int, level: int) -> void:
	if not Autoloads.network().is_server() or _eliminated.has(peer_id):
		return
	print("[match] player %d warning %d (%s)" % [peer_id, level, warning_name(kind)])
	player_warned.emit(peer_id, kind, level)


func is_eliminated(peer_id: int) -> bool:
	return _eliminated.has(peer_id)


func reset() -> void:
	_eliminated.clear()


static func reason_name(reason: int) -> String:
	return Reason.keys()[reason] if reason >= 0 and reason < Reason.size() else str(reason)


static func warning_name(kind: int) -> String:
	return Warning.keys()[kind] if kind >= 0 and kind < Warning.size() else str(kind)
