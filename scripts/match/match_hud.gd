class_name MatchHud
extends CanvasLayer
## Client-only match screens, child of MatchFlow: lobby (press R to ready), countdown, walkers left
## while walking, and the win screen with the winner's name.

var _label: Label
var _flow: MatchFlow
var _buttons: HBoxContainer
var _start_button: Button
var _bot_button: Button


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

	_buttons = HBoxContainer.new()
	_buttons.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_buttons.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_buttons.offset_top = 120
	_buttons.add_theme_constant_override("separation", 12)
	_start_button = Button.new()
	_start_button.text = "Start (Enter)"
	_start_button.focus_mode = Control.FOCUS_NONE
	_start_button.pressed.connect(_start_now)
	_buttons.add_child(_start_button)
	_bot_button = Button.new()
	_bot_button.text = "Add bot (B)"
	_bot_button.focus_mode = Control.FOCUS_NONE
	_bot_button.pressed.connect(_add_bot)
	_buttons.add_child(_bot_button)
	add_child(_buttons)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if not Autoloads.network().is_client() or _flow.state != MatchFlow.State.LOBBY:
		return
	match event.keycode:
		KEY_R:
			_flow.set_ready(not _flow.ready_peers.has(multiplayer.get_unique_id()))
		KEY_ENTER, KEY_KP_ENTER:
			_start_now()
		KEY_B:
			_add_bot()


func _process(_delta: float) -> void:
	_label.text = text_for(_flow, multiplayer.get_unique_id() if Autoloads.network().is_client() else 0)
	var in_lobby: bool = Autoloads.network().is_client() and _flow.state == MatchFlow.State.LOBBY
	_buttons.visible = in_lobby
	_bot_button.visible = in_lobby and _host() != null


func _start_now() -> void:
	if Autoloads.network().is_client() and _flow.state == MatchFlow.State.LOBBY:
		_flow.request_start_now()


func _add_bot() -> void:
	var host := _host()
	if host != null and _flow.state == MatchFlow.State.LOBBY:
		host.add_bot()


## The Main node when this game hosts its own server (the only case where it can launch bots).
func _host() -> Node:
	var host := get_tree().get_first_node_in_group("host_controls")
	return host if host != null and host.can_add_bot() else null


static func text_for(flow: MatchFlow, me: int) -> String:
	match flow.state:
		MatchFlow.State.LOBBY:
			var mine := flow.ready_peers.has(me)
			return "Lobby: %d/%d ready (need %d players)\nPress R to %s, or Enter to start now" % [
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
