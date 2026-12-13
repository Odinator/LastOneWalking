class_name StrideRhythm
extends RefCounted
## Server-side stride state for one walker. Q/E alternate feet: one accepted press walks one stride
## (config.stride_duration seconds, config.stride_distance metres, about 3-4 steps). The other foot
## pressed in the last config.timing_window seconds of a stride queues the next stride, so walking
## continues smoothly. Missing it puts the walker in LATE (slowed, config.late_speed_factor) for
## config.late_grace seconds, where a press of the other foot still recovers; after that they stumble
## and stand still for config.stumble_duration.
## The same foot twice in a row is always ignored, also across a stumble, so holding or repeating one
## key walks one stride at most. Pure logic (no nodes) so tests can drive it with fake time.

enum Phase { IDLE, STRIDING, LATE, STUMBLING }
enum Result { STARTED, QUEUED, IGNORED_SAME_FOOT, IGNORED_EARLY, IGNORED_STUMBLING, IGNORED_INVALID }

## Floor for phase lengths so a zero tunable cannot stall advance().
const MIN_PHASE := 0.05

var config: WalkConfig
var phase := Phase.IDLE
## Foot of the last accepted press (WalkerInput.Foot value), -1 before the first press.
var last_foot := -1
## Seconds left in the current phase (stride, late grace or stumble). Zero when idle.
var time_left := 0.0
## Strides walked back to back without dropping into LATE.
var chained_strides := 0

var _queued := false


func _init(walk_config: WalkConfig) -> void:
	config = walk_config


## Applies one foot press and returns a Result. Only STARTED and QUEUED change state.
func press(foot: int) -> Result:
	if foot != 0 and foot != 1:
		return Result.IGNORED_INVALID
	if phase == Phase.STUMBLING:
		return Result.IGNORED_STUMBLING
	if foot == last_foot:
		return Result.IGNORED_SAME_FOOT
	match phase:
		Phase.STRIDING:
			# Too early, or the next stride is already queued.
			if _queued or time_left > config.timing_window:
				return Result.IGNORED_EARLY
			last_foot = foot
			_queued = true
			return Result.QUEUED
		_:  # IDLE or LATE
			last_foot = foot
			chained_strides = 0
			_set_phase(Phase.STRIDING, config.stride_duration)
			return Result.STARTED


## Moves time forward, carrying leftover time across phase changes.
func advance(delta: float) -> void:
	while delta > 0.0 and phase != Phase.IDLE:
		var step := minf(delta, time_left)
		time_left -= step
		delta -= step
		if time_left > 0.0:
			return
		_end_phase()


## Fraction of full stride speed the walker moves at right now.
func speed_factor() -> float:
	match phase:
		Phase.STRIDING:
			return 1.0
		Phase.LATE:
			return config.late_speed_factor
	return 0.0


func is_moving() -> bool:
	return speed_factor() > 0.0


## True while a press of the other foot would continue the stride.
func is_window_open() -> bool:
	return (phase == Phase.STRIDING and not _queued and time_left <= config.timing_window) or phase == Phase.LATE


func _end_phase() -> void:
	match phase:
		Phase.STRIDING:
			if _queued:
				_queued = false
				chained_strides += 1
				_set_phase(Phase.STRIDING, config.stride_duration)
			else:
				_set_phase(Phase.LATE, config.late_grace)
		Phase.LATE:
			_set_phase(Phase.STUMBLING, config.stumble_duration)
		Phase.STUMBLING:
			_set_phase(Phase.IDLE, 0.0)


func _set_phase(next: Phase, duration: float) -> void:
	phase = next
	time_left = 0.0 if next == Phase.IDLE else maxf(duration, MIN_PHASE)
