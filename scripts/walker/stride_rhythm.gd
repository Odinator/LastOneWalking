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

## Stamina 0..1; drains while moving, regenerates otherwise.
var stamina := 1.0
## Match-long fatigue 0..1; follows elapsed time and never drops.
var fatigue := 0.0
## Seconds this rhythm has been advanced (match time for the walker).
var elapsed := 0.0

var _queued := false


func _init(walk_config: WalkConfig) -> void:
	config = walk_config


## Stride length in seconds right now: fatigue shortens it.
func stride_duration() -> float:
	return maxf(config.stride_duration * lerpf(1.0, config.fatigue_duration_min_factor, fatigue), MIN_PHASE)


## Seconds after a stride ends in which the other foot still recovers. Full when rested, shrinks with fatigue.
func late_grace() -> float:
	return config.late_grace * lerpf(1.0, config.fatigue_late_grace_min_factor, fatigue)


## Seconds before a stride ends in which the other foot continues it. Low stamina and fatigue narrow it.
func timing_window() -> float:
	var factor := lerpf(config.stamina_window_min_factor, 1.0, stamina) * lerpf(1.0, config.fatigue_window_min_factor, fatigue)
	return minf(config.timing_window * factor, stride_duration())


## Walking speed in m/s while striding: one stride_distance per current stride duration.
func stride_speed() -> float:
	return config.stride_distance / stride_duration()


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
			if _queued or time_left > timing_window():
				return Result.IGNORED_EARLY
			last_foot = foot
			_queued = true
			return Result.QUEUED
		_:  # IDLE or LATE
			last_foot = foot
			chained_strides = 0
			_set_phase(Phase.STRIDING, stride_duration())
			return Result.STARTED


## Moves time forward, carrying leftover time across phase changes.
func advance(delta: float) -> void:
	_update_exertion(delta)
	while delta > 0.0 and phase != Phase.IDLE:
		var step := minf(delta, time_left)
		time_left -= step
		delta -= step
		if time_left > 0.0:
			return
		_end_phase()


## Fresh stamina and no fatigue. MatchFlow calls this when walking starts so lobby and
## countdown time do not count as match time.
func reset_exertion() -> void:
	stamina = 1.0
	fatigue = 0.0
	elapsed = 0.0


func _update_exertion(delta: float) -> void:
	elapsed += delta
	fatigue = clampf(elapsed / maxf(config.fatigue_build_time, 0.01), 0.0, 1.0)
	var rate := -config.stamina_drain_rate if is_moving() else config.stamina_regen_rate
	stamina = clampf(stamina + rate * delta, 0.0, 1.0)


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
	return (phase == Phase.STRIDING and not _queued and time_left <= timing_window()) or phase == Phase.LATE


func _end_phase() -> void:
	match phase:
		Phase.STRIDING:
			if _queued:
				_queued = false
				chained_strides += 1
				_set_phase(Phase.STRIDING, stride_duration())
			else:
				_set_phase(Phase.LATE, late_grace())
		Phase.LATE:
			_set_phase(Phase.STUMBLING, config.stumble_duration)
		Phase.STUMBLING:
			_set_phase(Phase.IDLE, 0.0)


func _set_phase(next: Phase, duration: float) -> void:
	phase = next
	time_left = 0.0 if next == Phase.IDLE else maxf(duration, MIN_PHASE)
