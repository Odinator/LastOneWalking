extends Node
## Server-side match event bus (autoload "MatchEvents"). Match logic listens to player_eliminated;
## anything that kills a walker (disconnect, quit, stop timer, ...) calls report_elimination.

enum Reason { DISCONNECT, QUIT, STOP_TIMEOUT }

## Server only. Emitted once per player; reason is a Reason value.
signal player_eliminated(peer_id: int, reason: int)

var _eliminated := {}


func report_elimination(peer_id: int, reason: int) -> void:
	if not Network.is_server() or _eliminated.has(peer_id):
		return
	_eliminated[peer_id] = reason
	print("[match] player %d eliminated (%s)" % [peer_id, reason_name(reason)])
	player_eliminated.emit(peer_id, reason)


func is_eliminated(peer_id: int) -> bool:
	return _eliminated.has(peer_id)


func reset() -> void:
	_eliminated.clear()


static func reason_name(reason: int) -> String:
	return Reason.keys()[reason] if reason >= 0 and reason < Reason.size() else str(reason)
