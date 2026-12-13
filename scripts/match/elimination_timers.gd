class_name EliminationTimers
extends RefCounted
## Server-side stop timer and off-road timer for one walker. Pure logic (no nodes) so tests can drive it
## with fake time and positions; EliminationWatch feeds it the walker's position and road check.
## Pace = straight-line ground distance covered over the last config.pace_window seconds, per second.
## Below config.min_pace the stop timer runs, at or above it the timer resets. Off the road the off-road
## timer runs, back on the road it resets. Each timer passes its warning times (escalating levels 1..n),
## then runs out and the walker is out. Nothing counts until the walker is armed: by its first foot
## press, by arm() from match flow, or after config.stop_start_grace seconds.

enum Kind { STOP, OFF_ROAD }

var config: WalkConfig
var armed := false
## Measured pace in m/s; -1 until a full pace window has been recorded since arming.
var pace := -1.0
## Seconds below minimum pace in a row.
var stop_time := 0.0
## Seconds off the road in a row.
var offroad_time := 0.0
## Warnings passed so far on each timer, 0 = none.
var stop_level := 0
var offroad_level := 0
## Kind of the timer that ran out, -1 while the walker is still in.
var timed_out := -1

var _clock := 0.0
var _samples: Array[Vector3] = []  # (time, x, z), oldest first


func _init(walk_config: WalkConfig) -> void:
	config = walk_config


## Starts the timers. Pace is measured from this moment, so standing on the start grid before the first
## press does not count against the walker.
func arm() -> void:
	if armed:
		return
	armed = true
	_samples.clear()
	pace = -1.0


## Moves time forward with the walker's current position and road check. Returns the Kind whose timer
## ran out on this update, otherwise -1. Does nothing more once a timer has run out.
func update(delta: float, position: Vector3, on_road: bool) -> int:
	if timed_out >= 0:
		return -1
	_clock += delta
	if not armed and _clock >= config.stop_start_grace:
		arm()
	if not armed:
		return -1
	_record(position)
	if pace >= 0.0 and pace < config.min_pace:
		stop_time += delta
	else:
		stop_time = 0.0
	offroad_time = 0.0 if on_road else offroad_time + delta
	stop_level = warning_level(stop_time, config.stop_warning_times)
	offroad_level = warning_level(offroad_time, config.offroad_warning_times)
	if stop_time >= config.stop_timeout:
		timed_out = Kind.STOP
	elif offroad_time >= config.offroad_timeout:
		timed_out = Kind.OFF_ROAD
	return timed_out


## Number of warning times a running timer has reached; a timer at zero has no warnings.
static func warning_level(seconds: float, warning_times: PackedFloat32Array) -> int:
	if seconds <= 0.0:
		return 0
	var level := 0
	for at in warning_times:
		if seconds >= at:
			level += 1
	return level


func _record(position: Vector3) -> void:
	var now := Vector3(_clock, position.x, position.z)
	_samples.append(now)
	var window := maxf(config.pace_window, 0.01)
	# Keep one sample at or before the window start so the span covers the whole window.
	while _samples.size() > 2 and _samples[1].x <= _clock - window:
		_samples.pop_front()
	var oldest := _samples[0]
	var span := _clock - oldest.x
	if span < window - 0.0001:
		pace = -1.0
		return
	pace = Vector2(now.y - oldest.y, now.z - oldest.z).length() / span
