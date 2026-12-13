class_name MatchHud
extends CanvasLayer
## Client-only match screens, child of MatchFlow: lobby (press R to ready), countdown, walkers left
## while walking, and the win screen with the winner's name.

var _label: Label
var _flow: MatchFlow


func _ready() -> void:
	_flow = get_parent()
	layer = 5
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_label.offset_top = 40
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 28)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 8)
	add_child(_label)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R \
			and Network.is_client() and _flow.state == MatchFlow.State.LOBBY:
		_flow.set_ready(not _flow.ready_peers.has(multiplayer.get_unique_id()))


func _process(_delta: float) -> void:
	_label.text = text_for(_flow, multiplayer.get_unique_id() if Network.is_client() else 0)


static func text_for(flow: MatchFlow, me: int) -> String:
	match flow.state:
		MatchFlow.State.LOBBY:
			var mine := flow.ready_peers.has(me)
			return "Lobby: %d/%d ready (need %d players)\nPress R to %s" % [
				flow.ready_peers.size(), flow.player_count, flow.config.min_players_to_start,
				"cancel ready" if mine else "get ready"]
		MatchFlow.State.COUNTDOWN:
			return "Starting in %d" % ceili(flow.seconds_left)
		MatchFlow.State.WALKING:
			return "%d walkers left" % flow.player_count
		_:
			if flow.winner_id == MatchRules.NO_WINNER:
				return "No winner\nBack to the lobby in %d" % ceili(flow.seconds_left)
			return "%s wins%s!\nBack to the lobby in %d" % [
				flow.winner_name, " (you)" if flow.winner_id == me else "", ceili(flow.seconds_left)]
