extends SceneTree
## Headless unit tests for the server's stop timer, off-road timer, warnings and spectator helpers.
## Run: godot --headless --path . -s res://tests/elimination_test.gd
## Prints "UNIT PASS <test>" / "UNIT FAIL <test>: <why>"; exit code 0 only when every test passes.

const TICK := 0.1
const Kind := EliminationTimers.Kind
const WALK_SPEED := 1.4  # stride_distance / stride_duration with the default stride tunables

var _failures := 0
var _current := ""
var _current_failed := false


func _initialize() -> void:
	for test in [
		"test_nothing_counts_before_arming",
		"test_start_grace_arms_an_idle_walker",
		"test_walking_keeps_the_stop_timer_at_zero",
		"test_stopping_starts_the_stop_timer",
		"test_stop_warnings_escalate_then_eliminate",
		"test_slow_pace_counts_as_stopping",
		"test_walking_again_resets_the_stop_timer",
		"test_walking_in_tight_circles_counts_as_stopping",
		"test_off_road_warnings_escalate_then_eliminate",
		"test_back_on_road_resets_the_off_road_timer",
		"test_timed_out_walker_stays_out",
		"test_warning_levels",
		"test_tunables_come_from_shared_config",
		"test_warning_and_eliminated_text",
		"test_spectator_picks_living_walkers",
		"test_elimination_reasons",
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
	config.min_pace = 0.5
	config.pace_window = 3.0
	config.stop_timeout = 10.0
	config.stop_warning_times = PackedFloat32Array([3.0, 6.0, 8.5])
	config.stop_start_grace = 20.0
	config.offroad_timeout = 10.0
	config.offroad_warning_times = PackedFloat32Array([0.5, 4.0, 7.0])
	return config


func _armed() -> EliminationTimers:
	var timers := EliminationTimers.new(_config())
	timers.arm()
	return timers


## Runs the timers for `seconds` with the walker moving at `speed` m/s along -Z (or around a circle of
## `radius` when it is above zero). Returns {pos, levels: [[stop, offroad]...], timed_out: Kind or -1}.
func _run(timers: EliminationTimers, seconds: float, speed: float, on_road := true, start := Vector3.ZERO, radius := 0.0) -> Dictionary:
	var pos := start
	var t := 0.0
	var levels := []
	var timed_out := -1
	var angle := 0.0
	while t < seconds - 0.0001:
		if radius > 0.0:
			angle += speed * TICK / radius
			pos = start + Vector3(sin(angle), 0, cos(angle)) * radius
		else:
			pos += Vector3(0, 0, -speed * TICK)
		var result := timers.update(TICK, pos, on_road)
		if result >= 0:
			timed_out = result
		var level := [timers.stop_level, timers.offroad_level]
		if levels.is_empty() or levels[-1] != level:
			levels.append(level)
		t += TICK
	return {"pos": pos, "levels": levels, "timed_out": timed_out}


func _check(condition: bool, message: String) -> void:
	if condition:
		return
	_failures += 1
	_current_failed = true
	print("UNIT FAIL %s: %s" % [_current, message])


# --- tests -----------------------------------------------------------------------------------------

func test_nothing_counts_before_arming() -> void:
	var timers := EliminationTimers.new(_config())
	var run := _run(timers, 15.0, 0.0, false)
	_check(not timers.armed, "standing on the grid does not arm the timers")
	_check(timers.stop_time == 0.0 and timers.offroad_time == 0.0, "no timer runs before arming")
	_check(run["timed_out"] == -1, "nobody is eliminated before arming")


func test_start_grace_arms_an_idle_walker() -> void:
	var timers := EliminationTimers.new(_config())
	_run(timers, 19.9, 0.0)
	_check(not timers.armed, "still unarmed just before the 20 s grace")
	_run(timers, 0.2, 0.0)
	_check(timers.armed, "the start grace arms an idle walker")
	var run := _run(timers, 14.0, 0.0)
	_check(run["timed_out"] == Kind.STOP, "an idle walker is eliminated after grace + pace window + stop timeout")


func test_walking_keeps_the_stop_timer_at_zero() -> void:
	var timers := _armed()
	var run := _run(timers, 60.0, WALK_SPEED)
	_check(timers.stop_time == 0.0 and timers.stop_level == 0, "walking at stride pace never starts the stop timer")
	_check(absf(timers.pace - WALK_SPEED) < 0.01, "pace is measured as %.2f m/s, expected %.2f" % [timers.pace, WALK_SPEED])
	_check(run["timed_out"] == -1, "a walking walker stays in")


func test_stopping_starts_the_stop_timer() -> void:
	var timers := _armed()
	var run := _run(timers, 10.0, WALK_SPEED)
	_run(timers, 1.0, 0.0, true, run["pos"])
	_check(timers.stop_time == 0.0, "1 s after stopping the pace over the 3 s window is still above minimum")
	_run(timers, 2.5, 0.0, true, run["pos"])
	_check(timers.stop_time > 0.0, "the stop timer runs once the pace falls below minimum")
	_check(timers.pace >= 0.0 and timers.pace < 0.5, "pace %.2f is below minimum" % timers.pace)


func test_stop_warnings_escalate_then_eliminate() -> void:
	var timers := _armed()
	var run := _run(timers, 30.0, 0.0)
	var stop_levels: Array = run["levels"].map(func(l: Array) -> int: return l[0])
	_check(stop_levels == [0, 1, 2, 3], "stop warnings escalate 1, 2, 3 before elimination, got %s" % [stop_levels])
	_check(run["timed_out"] == Kind.STOP, "the stop timer runs out")
	# Pace is unknown for the first window (3 s), then 10 s of stop timer.
	var fresh := _armed()
	_check(_run(fresh, 12.8, 0.0)["timed_out"] == -1, "still in just before pace window + stop timeout")
	_check(_run(fresh, 0.4, 0.0)["timed_out"] == Kind.STOP, "eliminated at pace window + stop timeout")


func test_slow_pace_counts_as_stopping() -> void:
	var timers := _armed()
	var run := _run(timers, 30.0, 0.3)
	_check(run["timed_out"] == Kind.STOP, "moving at 0.3 m/s, below the 0.5 m/s minimum pace, is eliminated")
	var late := _armed()
	_check(_run(late, 60.0, 0.56)["timed_out"] == -1, "late-stride pace (0.56 m/s) stays above minimum")


func test_walking_again_resets_the_stop_timer() -> void:
	var timers := _armed()
	var run := _run(timers, 10.0, 0.0)
	_check(timers.stop_level >= 2, "stopped long enough for two warnings")
	run = _run(timers, 4.0, WALK_SPEED, true, run["pos"])
	_check(timers.stop_time == 0.0 and timers.stop_level == 0, "walking again resets the stop timer and its warnings")
	_check(run["timed_out"] == -1, "recovering in time keeps the walker in")


func test_walking_in_tight_circles_counts_as_stopping() -> void:
	var timers := _armed()
	# Radius 0.3 m: the walker never gets further than 0.6 m from anywhere it was 3 s earlier.
	var run := _run(timers, 20.0, WALK_SPEED, true, Vector3.ZERO, 0.3)
	_check(run["timed_out"] == Kind.STOP, "circling on the spot does not count as pace")


func test_off_road_warnings_escalate_then_eliminate() -> void:
	var timers := _armed()
	var run := _run(timers, 12.0, WALK_SPEED, false)
	var offroad_levels: Array = run["levels"].map(func(l: Array) -> int: return l[1])
	_check(offroad_levels == [0, 1, 2, 3], "off-road warnings escalate 1, 2, 3, got %s" % [offroad_levels])
	_check(run["timed_out"] == Kind.OFF_ROAD, "the off-road timer runs out while walking off the road")
	var fresh := _armed()
	_check(_run(fresh, 9.8, WALK_SPEED, false)["timed_out"] == -1, "still in just before the off-road timeout")
	_check(_run(fresh, 0.3, WALK_SPEED, false)["timed_out"] == Kind.OFF_ROAD, "eliminated at the off-road timeout")


func test_back_on_road_resets_the_off_road_timer() -> void:
	var timers := _armed()
	var run := _run(timers, 8.0, WALK_SPEED, false)
	_check(timers.offroad_level == 3, "three warnings after 8 s off the road")
	run = _run(timers, 0.1, WALK_SPEED, true, run["pos"])
	_check(timers.offroad_time == 0.0 and timers.offroad_level == 0, "back on the road resets the off-road timer")
	run = _run(timers, 9.0, WALK_SPEED, false, run["pos"])
	_check(run["timed_out"] == -1, "a fresh off-road spell gets the full timeout again")


func test_timed_out_walker_stays_out() -> void:
	var timers := _armed()
	var run := _run(timers, 30.0, 0.0)
	_check(run["timed_out"] == Kind.STOP, "timed out")
	_check(timers.update(TICK, Vector3.ZERO, true) == -1, "a timeout is reported once")
	_check(timers.timed_out == Kind.STOP, "the walker stays out")


func test_warning_levels() -> void:
	var times := PackedFloat32Array([0.5, 4.0, 7.0])
	_check(EliminationTimers.warning_level(0.0, times) == 0, "no warning at zero")
	_check(EliminationTimers.warning_level(0.4, times) == 0, "no warning before the first time")
	_check(EliminationTimers.warning_level(0.5, times) == 1, "first warning at its time")
	_check(EliminationTimers.warning_level(7.5, times) == 3, "last warning")
	_check(EliminationTimers.warning_level(1.0, PackedFloat32Array([0.0])) == 1, "a zero warning time fires as soon as the timer runs")


func test_tunables_come_from_shared_config() -> void:
	var shared: WalkConfig = load("res://config/walk_config.tres")
	for property in ["min_pace", "pace_window", "stop_timeout", "stop_warning_times", "stop_start_grace", "watch_interval", "offroad_timeout", "offroad_warning_times"]:
		_check(property in shared, "walk_config.tres lacks %s" % property)
	_check(shared.stop_warning_times.size() >= 2, "stop timer gives escalating warnings")
	_check(shared.offroad_warning_times.size() >= 2, "off-road gives escalating warnings")
	for at in shared.stop_warning_times:
		_check(at < shared.stop_timeout, "stop warning at %.1f s comes before the timeout" % at)
	for at in shared.offroad_warning_times:
		_check(at < shared.offroad_timeout, "off-road warning at %.1f s comes before the timeout" % at)
	var walk_pace := shared.stride_distance / shared.stride_duration
	_check(shared.min_pace < walk_pace * shared.late_speed_factor, "a late stride still keeps minimum pace")
	var config := _config()
	config.stop_timeout = 4.0
	var timers := EliminationTimers.new(config)
	timers.arm()
	_check(_run(timers, 7.5, 0.0)["timed_out"] == Kind.STOP, "the stop timeout follows config.stop_timeout")


func test_warning_and_eliminated_text() -> void:
	var camera_script := load("res://scripts/walker/third_person_camera.gd")
	var config := _config()
	_check(camera_script.warning_text(0, 0, config) == "", "no banner without warnings")
	_check(camera_script.warning_text(2, 0, config) == "WARNING 2/3 - keep walking!", "stop warning text")
	_check(camera_script.warning_text(0, 1, config) == "WARNING 1/3 - get back on the road!", "off-road warning text")
	_check(camera_script.warning_text(1, 3, config).split("\n").size() == 2, "both warnings show at once")
	var reasons: Dictionary = load("res://scripts/match/match_events.gd").Reason
	_check(camera_script.eliminated_text(reasons.STOP_TIMEOUT) == "ELIMINATED - you stopped walking", "stop reason text")
	_check(camera_script.eliminated_text(reasons.OFF_ROAD) == "ELIMINATED - you left the road", "off-road reason text")
	_check(camera_script.spectate_hint(5) == "Spectating P5 - Q/E: switch player", "spectate hint")
	_check(camera_script.spectate_hint(0) == "Spectating - nobody left walking", "spectate hint with nobody left")


func test_spectator_picks_living_walkers() -> void:
	var camera_script := load("res://scripts/walker/third_person_camera.gd")
	_check(camera_script.pick_spectated([], 3, 0) == 0, "nobody to watch")
	_check(camera_script.pick_spectated([2, 5, 9], 0, 0) == 2, "starts with the first living walker")
	_check(camera_script.pick_spectated([2, 5, 9], 5, 0) == 5, "keeps watching a living walker")
	_check(camera_script.pick_spectated([2, 9], 5, 0) == 2, "moves on when the watched walker is out")
	_check(camera_script.pick_spectated([2, 5, 9], 9, 1) == 2, "E wraps to the first walker")
	_check(camera_script.pick_spectated([2, 5, 9], 2, -1) == 9, "Q wraps to the last walker")


func test_elimination_reasons() -> void:
	var events := load("res://scripts/match/match_events.gd")
	var reasons: Dictionary = events.Reason
	_check(reasons.DISCONNECT == 0 and reasons.QUIT == 1 and reasons.STOP_TIMEOUT == 2, "existing reason values keep their numbers")
	_check(events.reason_name(reasons.OFF_ROAD) == "OFF_ROAD", "off-road is its own elimination reason")
	_check(events.warning_name(events.Warning.OFF_ROAD) == "OFF_ROAD" and events.Warning.STOP == Kind.STOP, "warning kinds match EliminationTimers.Kind")
