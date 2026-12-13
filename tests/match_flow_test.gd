extends SceneTree
## Headless unit tests for the match rules (winner, same-tick tie-break) and the HUD text.
## Run: godot --headless --path . -s res://tests/match_flow_test.gd

var _failures := 0


func _initialize() -> void:
	_check("match goes on with several alive", MatchRules.resolve([1, 2], {3: 5.0}), MatchRules.CONTINUE)
	_check("last alive wins", MatchRules.resolve([4], {3: 5.0}), 4)
	_check("same tick: furthest walker wins", MatchRules.resolve([], {2: 40.0, 3: 55.5}), 3)
	_check("same tick: equal distance has no winner", MatchRules.resolve([], {2: 40.0, 3: 40.005}), MatchRules.NO_WINNER)
	_check("same tick: a tie below the best does not matter", MatchRules.resolve([], {2: 10.0, 3: 50.0, 4: 10.0}), 3)
	_check("nobody left and nobody fell", MatchRules.resolve([], {}), MatchRules.NO_WINNER)
	_check("name", MatchRules.player_name(7), "P7")
	_check("lobby text", MatchHud.text_for(_flow(MatchFlow.State.LOBBY), 1).begins_with("Lobby: 1/2 ready"), true)
	_check("win text", MatchHud.text_for(_flow(MatchFlow.State.WIN_SCREEN), 1).begins_with("P9 wins!"), true)
	quit(1 if _failures > 0 else 0)


func _flow(state: int) -> MatchFlow:
	var flow := MatchFlow.new()
	flow.state = state
	flow.ready_peers = [1]
	flow.player_count = 2
	flow.winner_id = 9
	flow.winner_name = "P9"
	return flow


func _check(label: String, got: Variant, want: Variant) -> void:
	if got == want:
		print("UNIT PASS %s" % label)
	else:
		_failures += 1
		print("UNIT FAIL %s: got %s want %s" % [label, got, want])
