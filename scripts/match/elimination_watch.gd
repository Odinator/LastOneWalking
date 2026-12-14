class_name EliminationWatch
extends Node
## Server-side elimination rules for walking (node World/EliminationWatch). Every config.watch_interval
## seconds it feeds each living walker's position and road check (World.is_on_road) into that walker's
## EliminationTimers, mirrors the warning levels onto the walker (replicated to clients) and reports
## warnings and timeouts to MatchEvents. Quit and disconnect are reported by Network, without warnings.

@export var config: WalkConfig = preload("res://config/walk_config.tres")

## Server only. Match flow can pause the watch (lobby, countdown) without touching the timers.
var active := true

var _timers := {}  # peer_id -> EliminationTimers
var _since_check := 0.0

@onready var world: Node = get_parent()


## Server only. Arms every living walker's timers now (match start) instead of waiting for their first
## foot press or the start grace.
func arm_all() -> void:
	for walker in world.walkers.get_children():
		_timers_for(walker).arm()


## Server only. The timers of one walker, or null before the watch has seen it.
func get_timers(peer_id: int) -> EliminationTimers:
	return _timers.get(peer_id)


func _physics_process(delta: float) -> void:
	if not Autoloads.network().is_server() or not active:
		return
	_since_check += delta
	if _since_check < config.watch_interval:
		return
	var step := _since_check
	_since_check = 0.0
	for walker: Walker in world.walkers.get_children():
		if walker.is_eliminated or walker.is_queued_for_deletion():
			continue
		_check(walker, _timers_for(walker), step)
	_prune()


func _check(walker: Walker, timers: EliminationTimers, step: float) -> void:
	var pos := walker.global_position
	var ran_out := timers.update(step, pos, world.is_on_road(pos))
	if timers.stop_level > walker.stop_warning:
		Autoloads.events().report_warning(walker.peer_id, Autoloads.events_script().Warning.STOP, timers.stop_level)
	if timers.offroad_level > walker.offroad_warning:
		Autoloads.events().report_warning(walker.peer_id, Autoloads.events_script().Warning.OFF_ROAD, timers.offroad_level)
	walker.stop_warning = timers.stop_level
	walker.offroad_warning = timers.offroad_level
	if ran_out == EliminationTimers.Kind.STOP:
		Autoloads.events().report_elimination(walker.peer_id, Autoloads.events_script().Reason.STOP_TIMEOUT)
	elif ran_out == EliminationTimers.Kind.OFF_ROAD:
		Autoloads.events().report_elimination(walker.peer_id, Autoloads.events_script().Reason.OFF_ROAD)


func _timers_for(walker: Walker) -> EliminationTimers:
	var timers: EliminationTimers = _timers.get(walker.peer_id)
	if timers == null:
		timers = EliminationTimers.new(config)
		_timers[walker.peer_id] = timers
		walker.foot_pressed.connect(func(_foot: int) -> void: timers.arm())
	return timers


## Forgets walkers that left or were eliminated.
func _prune() -> void:
	for peer_id in _timers.keys():
		var walker: Walker = world.get_walker(peer_id)
		if walker == null or walker.is_eliminated:
			_timers.erase(peer_id)
