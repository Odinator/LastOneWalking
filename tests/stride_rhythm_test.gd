extends SceneTree
## Headless unit tests for the stride rhythm, mouse aim and stride hint.
## Run: godot --headless --path . -s res://tests/stride_rhythm_test.gd
## Prints "UNIT PASS <test>" / "UNIT FAIL <test>: <why>"; exit code 0 only when every test passes.

const TICK := 1.0 / 60.0
const LEFT := WalkerInput.Foot.LEFT
const RIGHT := WalkerInput.Foot.RIGHT
const Phase := StrideRhythm.Phase
const Result := StrideRhythm.Result

var _failures := 0
var _current := ""
var _current_failed := false


func _initialize() -> void:
	for test in [
		"test_one_press_walks_one_stride_of_about_two_seconds",
		"test_alternating_presses_walk_continuously",
		"test_repeating_one_key_walks_one_stride_at_most",
		"test_held_key_echo_is_not_a_press",
		"test_early_press_is_ignored",
		"test_mashing_both_keys_queues_one_stride",
		"test_missed_window_slows_then_stumbles",
		"test_late_press_recovers",
		"test_stumbling_ignores_presses_and_keeps_alternation",
		"test_invalid_foot_is_ignored",
		"test_tunables_come_from_shared_config",
		"test_mouse_yaw_maps_to_walk_direction",
		"test_stride_hint_text",
		"test_stamina_drains_while_walking_and_regenerates_standing",
		"test_low_stamina_narrows_window",
		"test_fatigue_builds_and_shortens_stride_and_window",
		"test_fixed_interval_macro_eventually_stumbles",
		"test_fatigue_config_and_hud_text",
		"test_reset_exertion_clears_lobby_fatigue",
	]:
		_current = test
		_current_failed = false
		call(test)
		if not _current_failed:
			print("UNIT PASS %s" % test)
	print("UNIT %s: %d failure(s)" % ["PASSED" if _failures == 0 else "FAILED", _failures])
	quit(0 if _failures == 0 else 1)


# --- helpers ---------------------------------------------------------------------------------------

func _config() -> WalkConfig:
	var config := WalkConfig.new()
	config.stride_duration = 2.0
	config.stride_distance = 2.8
	config.timing_window = 1.0
	config.late_grace = 1.0
	config.late_speed_factor = 0.4
	config.stumble_duration = 1.5
	# Fatigue and stamina off so the rhythm tests above see fixed timing.
	config.stamina_drain_rate = 0.0
	config.fatigue_build_time = 1.0e9
	return config


func _tiring_config() -> WalkConfig:
	var config := _config()
	var shared: WalkConfig = load("res://config/walk_config.tres")
	for property in ["stamina_drain_rate", "stamina_regen_rate", "stamina_window_min_factor", "fatigue_build_time", "fatigue_duration_min_factor", "fatigue_window_min_factor"]:
		config.set(property, shared.get(property))
	return config


## Runs the rhythm for `seconds`, pressing feet at the given times ({time: foot}). Returns
## {distance, results: [Result...], min_speed_after: float (lowest speed factor after `steady_from`)}.
func _simulate(rhythm: StrideRhythm, seconds: float, presses: Array, steady_from := INF) -> Dictionary:
	var config := rhythm.config
	var speed := config.stride_distance / config.stride_duration
	var distance := 0.0
	var results := []
	var min_speed := INF
	var next := 0
	var t := 0.0
	while t < seconds:
		while next < presses.size() and presses[next][0] <= t + 0.0001:
			results.append(rhythm.press(presses[next][1]))
			next += 1
		distance += speed * rhythm.speed_factor() * TICK
		if t >= steady_from:
			min_speed = minf(min_speed, rhythm.speed_factor())
		rhythm.advance(TICK)
		t += TICK
	return {"distance": distance, "results": results, "min_speed": min_speed}


func _check(condition: bool, message: String) -> void:
	if condition:
		return
	_failures += 1
	_current_failed = true
	print("UNIT FAIL %s: %s" % [_current, message])


# --- tests -----------------------------------------------------------------------------------------

func test_one_press_walks_one_stride_of_about_two_seconds() -> void:
	var rhythm := StrideRhythm.new(_config())
	_check(rhythm.press(LEFT) == Result.STARTED, "first press should start a stride")
	_simulate(rhythm, 1.9, [])
	_check(rhythm.phase == Phase.STRIDING and rhythm.speed_factor() == 1.0, "still striding at full speed at 1.9 s")
	rhythm.advance(0.15)
	_check(rhythm.phase != Phase.STRIDING, "stride should end at about 2 s")


func test_alternating_presses_walk_continuously() -> void:
	var rhythm := StrideRhythm.new(_config())
	var presses := []
	# Strides chain back to back: after the first press at 0 s, press 0.5 s before each 2 s stride ends
	# (1.5 s, 3.5 s, 5.5 s ...), inside the 1 s timing window.
	presses.append([0.0, LEFT])
	for i in range(1, 11):
		presses.append([i * 2.0 - 0.5, RIGHT if i % 2 == 1 else LEFT])
	var run := _simulate(rhythm, 20.0, presses, 0.0)
	_check(run["min_speed"] == 1.0, "speed dropped below full while alternating (min %.2f)" % run["min_speed"])
	_check(rhythm.chained_strides >= 8, "expected at least 8 chained strides, got %d" % rhythm.chained_strides)
	_check(run["distance"] > 2.8 * 9, "walked only %.1f m in 20 s" % run["distance"])
	_check(not run["results"].has(Result.IGNORED_SAME_FOOT), "alternating presses were refused as same foot")


func test_repeating_one_key_walks_one_stride_at_most() -> void:
	var config := _config()
	var rhythm := StrideRhythm.new(config)
	var presses := []
	for i in 60:
		presses.append([i * 0.25, LEFT])
	var run := _simulate(rhythm, 15.0, presses)
	var accepted: Array = run["results"].filter(func(r: int) -> bool: return r == Result.STARTED or r == Result.QUEUED)
	_check(accepted.size() == 1, "only the first press may be accepted, got %d" % accepted.size())
	var max_distance := config.stride_distance + config.stride_distance / config.stride_duration * config.late_speed_factor * config.late_grace
	_check(run["distance"] <= max_distance + 0.05, "walked %.2f m, more than one stride (%.2f m)" % [run["distance"], max_distance])
	_check(not rhythm.is_moving(), "walker should be standing after repeating one key")


func test_held_key_echo_is_not_a_press() -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_Q
	event.pressed = true
	_check(event.is_action_pressed("foot_left"), "Q press should map to foot_left")
	event.echo = true
	_check(not event.is_action_pressed("foot_left"), "held-key echo must not count as a foot press")


func test_early_press_is_ignored() -> void:
	var rhythm := StrideRhythm.new(_config())
	rhythm.press(LEFT)
	rhythm.advance(0.5)
	_check(rhythm.press(RIGHT) == Result.IGNORED_EARLY, "press 1.5 s before the stride ends should be ignored")
	_check(rhythm.last_foot == LEFT, "an ignored press must not change the last foot")
	rhythm.advance(0.7)
	_check(rhythm.is_window_open(), "window should be open 0.8 s before the end")
	_check(rhythm.press(RIGHT) == Result.QUEUED, "press inside the window should queue the next stride")


func test_mashing_both_keys_queues_one_stride() -> void:
	var rhythm := StrideRhythm.new(_config())
	rhythm.press(LEFT)
	rhythm.advance(1.2)
	_check(rhythm.press(RIGHT) == Result.QUEUED, "first other-foot press queues")
	_check(rhythm.press(LEFT) == Result.IGNORED_EARLY, "a second press while queued is ignored")
	_check(rhythm.last_foot == RIGHT, "queued foot stays the last foot")


func test_missed_window_slows_then_stumbles() -> void:
	var config := _config()
	var rhythm := StrideRhythm.new(config)
	rhythm.press(LEFT)
	rhythm.advance(2.2)
	_check(rhythm.phase == Phase.LATE, "missing the window should make the walker late")
	_check(is_equal_approx(rhythm.speed_factor(), config.late_speed_factor), "late walker should be slowed")
	_check(rhythm.is_moving(), "late walker still moves, slowly")
	rhythm.advance(1.0)
	_check(rhythm.phase == Phase.STUMBLING, "missing the late grace should stumble")
	_check(rhythm.speed_factor() == 0.0, "stumbling walker stands still")
	rhythm.advance(1.6)
	_check(rhythm.phase == Phase.IDLE, "stumble should end after stumble_duration")


func test_late_press_recovers() -> void:
	var rhythm := StrideRhythm.new(_config())
	rhythm.press(LEFT)
	rhythm.advance(2.5)
	_check(rhythm.press(RIGHT) == Result.STARTED, "other foot while late starts a new stride")
	_check(rhythm.speed_factor() == 1.0, "recovered stride is full speed")
	_check(rhythm.chained_strides == 0, "a late recovery resets the chain")


func test_stumbling_ignores_presses_and_keeps_alternation() -> void:
	var rhythm := StrideRhythm.new(_config())
	rhythm.press(LEFT)
	rhythm.advance(3.5)
	_check(rhythm.press(RIGHT) == Result.IGNORED_STUMBLING, "presses while stumbling are ignored")
	rhythm.advance(2.0)
	_check(rhythm.phase == Phase.IDLE, "stumble over")
	_check(rhythm.press(LEFT) == Result.IGNORED_SAME_FOOT, "same foot stays refused after a stumble")
	_check(rhythm.press(RIGHT) == Result.STARTED, "other foot starts walking again")


func test_invalid_foot_is_ignored() -> void:
	var rhythm := StrideRhythm.new(_config())
	_check(rhythm.press(7) == Result.IGNORED_INVALID, "unknown foot value is ignored")
	_check(rhythm.phase == Phase.IDLE, "invalid press changes nothing")


func test_tunables_come_from_shared_config() -> void:
	var shared: WalkConfig = load("res://config/walk_config.tres")
	for property in ["stride_duration", "stride_distance", "timing_window", "late_grace", "late_speed_factor", "stumble_duration", "mouse_sensitivity"]:
		_check(property in shared, "walk_config.tres lacks %s" % property)
	_check(shared.stride_duration >= 1.5 and shared.stride_duration <= 2.5, "stride lasts about 2 s")
	_check(shared.timing_window > 0.0 and shared.timing_window < shared.stride_duration, "timing window sits inside the stride")
	var config := _config()
	config.stride_duration = 3.0
	var rhythm := StrideRhythm.new(config)
	rhythm.press(LEFT)
	rhythm.advance(2.5)
	_check(rhythm.phase == Phase.STRIDING, "stride length in time follows config.stride_duration")


func test_mouse_yaw_maps_to_walk_direction() -> void:
	_check(WalkerInput.yaw_to_aim(0.0).is_equal_approx(Vector2(0, -1)), "yaw 0 walks toward -Z")
	_check(WalkerInput.yaw_to_aim(-PI / 2).is_equal_approx(Vector2(1, 0)), "turning right (negative yaw) walks toward +X")
	# Walker.rotation.y uses atan2(-x, -z) of the aim; it must round-trip to the same yaw.
	var aim := WalkerInput.yaw_to_aim(0.7)
	_check(is_equal_approx(atan2(-aim.x, -aim.y), 0.7), "aim yaw round-trips to walker facing")


func test_stride_hint_text() -> void:
	var camera_script := load("res://scripts/walker/third_person_camera.gd")
	_check(camera_script.stride_hint(Phase.IDLE, -1) == "Next foot: Q or E", "hint before first press")
	_check(camera_script.stride_hint(Phase.STRIDING, LEFT) == "Next foot: E", "hint after Q")
	_check(camera_script.stride_hint(Phase.LATE, RIGHT) == "Too slow - press Q!", "hint when late")
	_check(camera_script.stride_hint(Phase.STUMBLING, RIGHT) == "Stumbled!", "hint when stumbling")


func test_stamina_drains_while_walking_and_regenerates_standing() -> void:
	var rhythm := StrideRhythm.new(_tiring_config())
	rhythm.press(LEFT)
	rhythm.advance(1.0)
	_check(rhythm.stamina < 1.0, "stamina should drain while striding")
	rhythm.advance(10.0)
	rhythm.advance(10.0)
	_check(rhythm.phase == Phase.IDLE, "walker should be standing")
	_check(rhythm.stamina > 0.9, "stamina should regenerate while standing (got %.2f)" % rhythm.stamina)


func test_low_stamina_narrows_window() -> void:
	var config := _tiring_config()
	var rhythm := StrideRhythm.new(config)
	var full := rhythm.timing_window()
	rhythm.stamina = 0.0
	_check(is_equal_approx(rhythm.timing_window(), full * config.stamina_window_min_factor), "empty stamina should narrow the window to the min factor")
	rhythm.stamina = 1.0
	rhythm.press(LEFT)
	rhythm.advance(rhythm.stride_duration() - 0.9)
	rhythm.stamina = 0.0
	_check(rhythm.press(RIGHT) == Result.IGNORED_EARLY, "tired walker should miss a press a fresh one would catch")
	rhythm.stamina = 1.0
	_check(rhythm.press(RIGHT) == Result.QUEUED, "fresh walker catches the same press")


func test_fatigue_builds_and_shortens_stride_and_window() -> void:
	var config := _tiring_config()
	var rhythm := StrideRhythm.new(config)
	var duration0 := rhythm.stride_duration()
	var window0 := rhythm.timing_window()
	rhythm.advance(config.fatigue_build_time / 2.0)
	_check(rhythm.fatigue > 0.45 and rhythm.fatigue < 0.55, "fatigue should be about half at half the build time, got %.2f" % rhythm.fatigue)
	rhythm.stamina = 1.0
	var duration_half := rhythm.stride_duration()
	var window_half := rhythm.timing_window()
	rhythm.advance(config.fatigue_build_time)
	rhythm.stamina = 1.0
	_check(is_equal_approx(rhythm.fatigue, 1.0), "fatigue caps at 1")
	_check(duration0 > duration_half and duration_half > rhythm.stride_duration(), "stride should keep shortening")
	_check(window0 > window_half and window_half > rhythm.timing_window(), "window should keep narrowing")
	_check(rhythm.stride_speed() > config.stride_distance / config.stride_duration, "shorter strides keep the stride distance, so pace rises")


func test_fixed_interval_macro_eventually_stumbles() -> void:
	var config := _tiring_config()
	var rhythm := StrideRhythm.new(config)
	# A macro tuned to a fresh walker: press at 0 s, then alternate feet every stride_duration from 1.5 s
	# (inside the window).
	var t := 0.0
	var next_press := 0.0
	var foot := LEFT
	var first_stumble := -1.0
	while t < config.fatigue_build_time * 2.0 and first_stumble < 0.0:
		if t >= next_press:
			rhythm.press(foot)
			foot = RIGHT if foot == LEFT else LEFT
			next_press = 1.5 if next_press == 0.0 else next_press + config.stride_duration
		rhythm.advance(TICK)
		t += TICK
		if rhythm.phase == Phase.STUMBLING:
			first_stumble = t
	_check(first_stumble > 0.0, "a fixed-interval macro never stumbled")
	_check(first_stumble > 30.0, "macro stumbled too early (%.0f s); fatigue should build slowly" % first_stumble)
	_check(first_stumble < config.fatigue_build_time, "macro should stumble before fatigue is full (%.0f s)" % first_stumble)


func test_fatigue_config_and_hud_text() -> void:
	var shared: WalkConfig = load("res://config/walk_config.tres")
	for property in ["stamina_drain_rate", "stamina_regen_rate", "stamina_window_min_factor", "fatigue_build_time", "fatigue_duration_min_factor", "fatigue_window_min_factor"]:
		_check(property in shared, "walk_config.tres lacks %s" % property)
	var camera_script := load("res://scripts/walker/third_person_camera.gd")
	_check(camera_script.stamina_text(0.5, 0.25) == "Stamina 50%   Fatigue 25%", "stamina HUD text")


func test_reset_exertion_clears_lobby_fatigue() -> void:
	var rhythm := StrideRhythm.new(_tiring_config())
	rhythm.press(LEFT)
	rhythm.advance(300.0)
	_check(rhythm.fatigue > 0.0, "fatigue should build over 300 s")
	rhythm.reset_exertion()
	_check(rhythm.fatigue == 0.0, "reset_exertion should clear fatigue")
	_check(rhythm.stamina == 1.0, "reset_exertion should refill stamina")
	_check(rhythm.elapsed == 0.0, "reset_exertion should clear elapsed match time")
	var flow_source := FileAccess.get_file_as_string("res://scripts/match/match_flow.gd")
	_check(flow_source.contains("rhythm.reset_exertion()"), "MatchFlow._start_walking should reset each walker's exertion")
