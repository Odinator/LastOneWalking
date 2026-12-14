extends SceneTree
## Headless unit tests for the dummy bot player (steering past barricades, stride timing) and the
## --solo argument handling.
## Run: godot --headless --path . -s res://tests/bot_player_test.gd
## Prints "UNIT PASS <test>" / "UNIT FAIL <test>: <why>"; exit code 0 only when every test passes.

const BotPlayer := preload("res://scripts/debug/bot_player.gd")
const MainScript := preload("res://scripts/main.gd")

var _failures := 0
var _current := ""
var _current_failed := false
var _map: RoadMap


func _initialize() -> void:
	_map = RoadMap.new()
	root.add_child(_map)
	await process_frame  # let the map run _ready (generates the centreline and barricades)
	for test in [
		"test_aim_target_is_on_the_open_side_and_clear_of_every_barricade",
		"test_bot_steers_clear_while_driving_past_barricades",
		"test_press_gap_follows_the_fatigue_shortened_stride",
		"test_solo_argument_handling",
	]:
		_current = test
		_current_failed = false
		call(test)
		if not _current_failed:
			print("UNIT PASS %s" % test)
	quit(1 if _failures > 0 else 0)


func _check(condition: bool, why: String) -> void:
	if not condition:
		_current_failed = true
		_failures += 1
		print("UNIT FAIL %s: %s" % [_current, why])


## The barricade boxes the map built, as {body, half-extents}.
func _barricades() -> Array:
	return _map.get_node("Barricades").get_children()


func _inside_box(body: StaticBody3D, point: Vector3, pad: float) -> bool:
	var size: Vector3 = (body.get_child(0) as CollisionShape3D).shape.size
	var local := body.to_local(point)
	return absf(local.x) < size.x * 0.5 + pad and absf(local.z) < size.z * 0.5 + pad


func test_aim_target_is_on_the_open_side_and_clear_of_every_barricade() -> void:
	var config: WalkConfig = load("res://config/walk_config.tres")
	var barricades := _barricades()
	_check(barricades.size() >= 4, "map should have several barricades (%d)" % barricades.size())
	var progress := 0.0
	while progress < _map.road_length():
		var target := BotPlayer.aim_target(_map, config, progress)
		_check(_map.is_on_road(target), "target at %.0f m is off the road" % progress)
		for body in barricades:
			_check(not _inside_box(body, target, 0.5), "target at %.0f m is inside/touching %s" % [progress, body.name])
		progress += 1.0


## A walker heading straight for the target from a point beside the centreline never meets a barricade.
func test_bot_steers_clear_while_driving_past_barricades() -> void:
	var config: WalkConfig = load("res://config/walk_config.tres")
	var pos := _map.point_at(0.0)
	var barricades := _barricades()
	var steps := 0
	while _map.progress_at(pos) < _map.road_length() - 30.0 and steps < 20000:
		var aim := BotPlayer.aim_toward(pos, BotPlayer.aim_target(_map, config, _map.progress_at(pos)))
		pos += Vector3(aim.x, 0.0, aim.y) * 0.1
		steps += 1
		for body in barricades:
			if _inside_box(body, pos, 0.4):
				_check(false, "walker hit %s at %.0f m" % [body.name, _map.progress_at(pos)])
				return
	_check(steps < 20000, "bot never reached the end of the road")


func test_press_gap_follows_the_fatigue_shortened_stride() -> void:
	var config: WalkConfig = load("res://config/walk_config.tres")
	var rhythm := StrideRhythm.new(config)
	_check(is_equal_approx(BotPlayer.press_gap(rhythm, false), config.stride_duration), "fresh stride gap")
	_check(is_equal_approx(BotPlayer.press_gap(rhythm, true), config.stride_duration - rhythm.timing_window() * 0.5), "first press lands mid-window")
	rhythm.fatigue = 1.0
	var tired := BotPlayer.press_gap(rhythm, false)
	_check(is_equal_approx(tired, rhythm.stride_duration()), "gap must equal the server's current stride")
	_check(tired < config.stride_duration - 0.01, "fatigue should shorten the gap (%.2f s)" % tired)


func test_solo_argument_handling() -> void:
	_check(MainScript.solo_bots(MainScript.parse_user_args(PackedStringArray(["--solo"]))) == -1, "--solo alone uses the default")
	_check(MainScript.solo_bots(MainScript.parse_user_args(PackedStringArray(["--solo=5"]))) == 5, "--solo=5")
	_check(MainScript.solo_bots(MainScript.parse_user_args(PackedStringArray(["--solo=0"]))) == 0, "--solo=0")
	_check(MainScript.solo_bots(MainScript.parse_user_args(PackedStringArray(["--solo=x"]))) == -1, "--solo=x falls back")
	_check(MainScript.solo_bots(MainScript.parse_user_args(PackedStringArray(["--solo=-2"]))) == 0, "negative count clamps to 0")
	_check(MainScript.solo_bots({}) == -1, "no --solo")
