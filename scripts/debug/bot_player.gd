extends Node
## Dummy player (added by main.gd for --bot). Runs as a normal client: readies up in the lobby, then
## walks the road centreline with perfectly timed alternating feet, so a solo developer gets a full
## match without other humans. It only sends the same inputs a person would (aim and foot presses).

## Metres past a barricade before the bot looks at the next one (clears the box and the walker's radius).
const PASSED_MARGIN := 3.0

var _rhythm: StrideRhythm
var _elapsed := 0.0
var _foot := 0
var _presses := 0
var _next_press := 0.0
var _next_ready := 0.0
var _last_state := -1


func _ready() -> void:
	_rhythm = StrideRhythm.new(Autoloads.network().config)


func _process(delta: float) -> void:
	_elapsed += delta
	if not Autoloads.network().is_client():
		return
	var world := get_tree().root.get_node_or_null("Main/World")
	if world == null:
		return
	var me := multiplayer.get_unique_id()
	var walker: Walker = world.get_node_or_null("Walkers/%d" % me)
	var flow: MatchFlow = world.get_node_or_null("MatchFlow")
	if walker == null or flow == null:
		return
	if flow.state != _last_state:
		_last_state = flow.state
		_presses = 0
		print("[bot %d] match state %s" % [me, MatchFlow.State.keys()[flow.state]])
	if flow.state == MatchFlow.State.LOBBY:
		if not flow.ready_peers.has(me) and _elapsed >= _next_ready:
			_next_ready = _elapsed + 1.0
			flow.set_ready(true)
		return
	if flow.state != MatchFlow.State.WALKING or walker.is_eliminated:
		return
	var input: WalkerInput = walker.get_node("WalkerInput")
	var map: RoadMap = world.get_node("Map")
	input.aim_override = aim_toward(walker.global_position, aim_target(map, Autoloads.network().config, map.progress_at(walker.global_position)))
	if _elapsed >= _next_press:
		input.press_foot(_foot)
		_foot = 1 - _foot
		# The server shortens strides as fatigue builds, so time each press from the current stride.
		_rhythm.fatigue = walker.fatigue
		_rhythm.stamina = walker.stamina
		_presses += 1
		_next_press = (_elapsed if _presses == 1 else _next_press) + press_gap(_rhythm, _presses == 1)


## Seconds from the previous press to the next. The first press lands mid-window before the stride ends;
## after that one press per stride keeps every press mid-window.
static func press_gap(rhythm: StrideRhythm, first: bool) -> float:
	var stride := rhythm.stride_duration()
	return stride - rhythm.timing_window() * 0.5 if first else stride


## Point on the road to steer at, `bot_lookahead` metres ahead of `progress`, in the open half of the road
## beside the next barricade (barricades fill one half and alternate sides, so the centreline is blocked).
static func aim_target(map: RoadMap, config: WalkConfig, progress: float) -> Vector3:
	var ahead := progress + config.bot_lookahead
	var index := maxi(ceili((progress - config.barricade_first - PASSED_MARGIN) / config.barricade_interval), 0)
	var side := 1.0 if index % 2 == 0 else -1.0  # side the barricade is on; same order as RoadMap
	var tangent := map.point_at(ahead + 0.5) - map.point_at(ahead - 0.5)
	var right := Vector3(-tangent.z, 0.0, tangent.x).normalized()
	return map.point_at(ahead) - right * side * config.road_width * 0.25


static func aim_toward(pos: Vector3, target: Vector3) -> Vector2:
	var toward := Vector2(target.x - pos.x, target.z - pos.z)
	return toward.normalized() if toward.length() > 0.1 else Vector2(0, -1)
