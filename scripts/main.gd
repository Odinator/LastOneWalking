extends Node
## Entry point. Runs the dedicated server when headless, exported with the dedicated_server feature or
## launched with --server; otherwise shows the join menu (or joins straight away with --connect).
## User arguments go after "--":
##   godot --headless --path . -- --server [--port=24680]
##   godot --path . -- --connect=127.0.0.1:24680
##   godot --path . -- --solo[=bots]   (local practice: own server plus dummy bot players)
##   godot --headless --path . -- --connect=127.0.0.1:24680 --bot   (one dummy player)

const WORLD_SCENE := preload("res://scenes/world/world.tscn")
const NetAutotest := preload("res://scripts/debug/net_autotest.gd")
const BotPlayer := preload("res://scripts/debug/bot_player.gd")

var args := {}
var world: Node
var solo: SoloSession

@onready var menu: CanvasLayer = $Menu
@onready var address_edit: LineEdit = $Menu/Panel/Box/Address
@onready var port_edit: LineEdit = $Menu/Panel/Box/Port
@onready var join_button: Button = $Menu/Panel/Box/Join
@onready var solo_button: Button = $Menu/Panel/Box/Solo
@onready var status_label: Label = $Menu/Panel/Box/Status


func _ready() -> void:
	args = parse_user_args(OS.get_cmdline_user_args())
	port_edit.text = str(Autoloads.network().config.port)
	join_button.pressed.connect(_on_join_pressed)
	solo_button.pressed.connect(_start_solo.bind(0))
	add_to_group("host_controls")
	Autoloads.network().connected_to_server.connect(_on_connected)
	Autoloads.network().connection_failed.connect(_back_to_menu.bind("Could not reach the server."))
	Autoloads.network().server_disconnected.connect(_back_to_menu.bind("Disconnected from the server."))

	var server := wants_server()
	if args.has("autotest") or args.has("autotest-peers"):
		var autotest := NetAutotest.new()
		autotest.configure(args, server)
		add_child(autotest)

	if args.has("bot"):
		add_child(BotPlayer.new())

	if server:
		_start_server(int(args.get("port", Autoloads.network().config.port)))
	elif args.has("solo"):
		_start_solo(solo_bots(args))
	elif args.has("connect"):
		var target: PackedStringArray = str(args["connect"]).rsplit(":", true, 1)
		_join(target[0], int(target[1]) if target.size() > 1 else Autoloads.network().config.port)


func wants_server() -> bool:
	if args.has("connect"):
		return false
	return args.has("server") or OS.has_feature("dedicated_server") or DisplayServer.get_name() == "headless"


## Bot count asked for by "--solo=N"; -1 (use WalkConfig.solo_bot_count) for "--solo" alone or a bad value.
static func solo_bots(parsed_args: Dictionary) -> int:
	var value := str(parsed_args.get("solo", ""))
	return maxi(int(value), 0) if value.is_valid_int() else -1


## "--key=value" -> {key: value}; "--flag" -> {flag: ""}.
static func parse_user_args(user_args: PackedStringArray) -> Dictionary:
	var out := {}
	for arg in user_args:
		if not arg.begins_with("--"):
			continue
		var pair := arg.substr(2).split("=", true, 1)
		out[pair[0]] = pair[1] if pair.size() > 1 else ""
	return out


func _start_server(port: int) -> void:
	menu.hide()
	var err: int = Autoloads.network().host(port)
	if err != OK:
		printerr("[server] could not listen on port %d: %s" % [port, error_string(err)])
		get_tree().quit(1)
		return
	_load_world()


func _join(address: String, port: int) -> void:
	# The world must exist before the server starts replicating walkers to us.
	_load_world()
	var err: int = Autoloads.network().join(address, port)
	if err != OK:
		_back_to_menu("Could not start the client: %s" % error_string(err))
		return
	join_button.disabled = true
	status_label.text = "Connecting to %s:%d..." % [address, port]


## Hosts a local server, spawns dummy bots, then joins like any other player. The Host game button
## starts with no bots (add them and start from the lobby); bots < 0 uses WalkConfig.solo_bot_count.
func _start_solo(bots: int = -1) -> void:
	if solo != null:
		return
	solo = SoloSession.new()
	var port := solo.start_server()
	join_button.disabled = true
	solo_button.disabled = true
	status_label.text = "Starting server..."
	await get_tree().create_timer(Autoloads.network().config.solo_server_wait).timeout
	solo.spawn_bots(bots if bots >= 0 else Autoloads.network().config.solo_bot_count)
	_join("127.0.0.1", port)


## True while this game hosts its own server (Host game / --solo), so it can launch bots for it.
func can_add_bot() -> bool:
	return solo != null and solo.port > 0


func add_bot() -> void:
	if can_add_bot():
		solo.spawn_bots(1)


func _stop_solo() -> void:
	if solo != null:
		solo.stop()
		solo = null
	solo_button.disabled = false


func _exit_tree() -> void:
	_stop_solo()


func _on_join_pressed() -> void:
	var address := address_edit.text.strip_edges()
	if address.is_empty() or not port_edit.text.is_valid_int():
		status_label.text = "Enter a server address and port."
		return
	_join(address, int(port_edit.text))


func _on_connected() -> void:
	menu.hide()


func _back_to_menu(message: String) -> void:
	_unload_world()
	_stop_solo()
	join_button.disabled = false
	status_label.text = message
	menu.show()


func _load_world() -> void:
	_unload_world()
	world = WORLD_SCENE.instantiate()
	world.name = "World"
	add_child(world)


func _unload_world() -> void:
	if world:
		remove_child(world)
		world.queue_free()
		world = null
