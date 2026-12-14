extends Node
## Session networking (autoload "Network"): ENet dedicated server, client join/leave and peer tracking.
## The server is authoritative; clients only send inputs. A player that leaves is reported to
## MatchEvents as an elimination: QUIT when it sent a quit notice first, DISCONNECT otherwise.

enum Role { NONE, SERVER, CLIENT }

signal server_started(port: int)
## Client only.
signal connected_to_server
## Client only.
signal connection_failed
## Client only.
signal server_disconnected
## Server only.
signal player_joined(peer_id: int)
## Server only. Emitted after the elimination is reported; reason is a MatchEvents.Reason value.
signal player_left(peer_id: int, reason: int)

var config: WalkConfig = preload("res://config/walk_config.tres")
var role := Role.NONE

var _quit_notices := {}


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	# Closing the window counts as quitting: tell the server before the process exits.
	get_tree().set_auto_accept_quit(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_leave_and_quit()


func _leave_and_quit() -> void:
	await leave()
	get_tree().quit()


func is_server() -> bool:
	return role == Role.SERVER


func is_client() -> bool:
	return role == Role.CLIENT


func host(port: int = -1) -> Error:
	if port < 0:
		port = config.port
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, config.max_players)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	role = Role.SERVER
	_quit_notices.clear()
	Autoloads.events().reset()
	print("[server] listening on port %d, max %d players" % [port, config.max_players])
	server_started.emit(port)
	return OK


func join(address: String, port: int = -1) -> Error:
	if port < 0:
		port = config.port
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	role = Role.CLIENT
	print("[client] connecting to %s:%d" % [address, port])
	return OK


## Leaves the session on purpose. The server records this as a QUIT elimination.
func leave() -> void:
	if is_client() and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_quit_notice.rpc_id(1)
		# Give ENet a few polls to flush the reliable notice before the connection closes.
		for i in 3:
			await get_tree().process_frame
	close()


## Drops the connection without a quit notice (the server sees a DISCONNECT).
func close() -> void:
	role = Role.NONE
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


@rpc("any_peer", "call_remote", "reliable")
func _quit_notice() -> void:
	if is_server():
		_quit_notices[multiplayer.get_remote_sender_id()] = true


func _on_peer_connected(peer_id: int) -> void:
	if not is_server():
		return
	print("[server] player %d joined (%d/%d)" % [peer_id, multiplayer.get_peers().size(), config.max_players])
	player_joined.emit(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	if not is_server():
		return
	var reason: int = Autoloads.events_script().Reason.QUIT if _quit_notices.has(peer_id) else Autoloads.events_script().Reason.DISCONNECT
	_quit_notices.erase(peer_id)
	print("[server] player %d left (%s)" % [peer_id, Autoloads.events().reason_name(reason)])
	Autoloads.events().report_elimination(peer_id, reason)
	player_left.emit(peer_id, reason)


func _on_connected_to_server() -> void:
	print("[client] connected as player %d" % multiplayer.get_unique_id())
	connected_to_server.emit()


func _on_connection_failed() -> void:
	if not is_client():
		return
	close()
	connection_failed.emit()


func _on_server_disconnected() -> void:
	if not is_client():
		return
	close()
	server_disconnected.emit()
