class_name SoloSession
extends RefCounted
## Starts a local practice session: a headless server plus dummy bot clients as child processes of
## this game, so one person can start and test a match alone. Stop it with stop() (main.gd does when
## the player leaves or the game closes).

var port := 0
var _pids: Array[int] = []


## Launches the server and returns its port. Call spawn_bots() once it has had time to listen.
func start_server() -> int:
	port = Autoloads.network().config.port + 1 + randi() % 200
	_spawn(["--headless", "--", "--server", "--port=%d" % port])
	return port


func spawn_bots(count: int) -> void:
	for i in count:
		_spawn(["--headless", "--", "--connect=127.0.0.1:%d" % port, "--bot"])


func stop() -> void:
	for pid in _pids:
		OS.kill(pid)
	_pids.clear()


func _spawn(extra: PackedStringArray) -> void:
	var cmd := PackedStringArray()
	# Running from source needs the project path; an exported build is self-contained.
	if not OS.has_feature("template"):
		cmd.append_array(["--path", ProjectSettings.globalize_path("res://")])
	cmd.append_array(extra)
	var pid := OS.create_process(OS.get_executable_path(), cmd)
	if pid > 0:
		_pids.append(pid)
	else:
		printerr("[solo] could not start %s" % " ".join(extra))
