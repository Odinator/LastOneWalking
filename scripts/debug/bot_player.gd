extends Node
## Dummy player (added by main.gd for --bot). Runs as a normal client: readies up in the lobby, then
## walks the road centreline with perfectly timed alternating feet, so a solo developer gets a full
## match without other humans. It only sends the same inputs a person would (aim and foot presses).

var _elapsed := 0.0
var _foot := 0
var _presses := 0
var _next_press := 0.0
var _next_ready := 0.0
var _last_state := -1


func _process(delta: float) -> void:
	_elapsed += delta
	if not Network.is_client():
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
	input.aim_override = _aim_along_road(world.get_node("Map"), walker.global_position)
	if _elapsed >= _next_press:
		input.press_foot(_foot)
		_foot = 1 - _foot
		# Same rhythm as the session smoke check: the first press lands mid-window, then one per stride.
		var config := Network.config
		_presses += 1
		if _presses == 1:
			_next_press = _elapsed + config.stride_duration - config.timing_window * 0.5
		else:
			_next_press += config.stride_duration


func _aim_along_road(map: RoadMap, pos: Vector3) -> Vector2:
	var target := map.point_at(map.progress_at(pos) + Network.config.bot_lookahead)
	var toward := Vector2(target.x - pos.x, target.z - pos.z)
	return toward.normalized() if toward.length() > 0.1 else Vector2(0, -1)
