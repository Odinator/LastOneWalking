class_name Autoloads
extends RefCounted
## Autoload lookup by path. Scripts that run under `godot -s` (unit tests, tools) compile before the
## autoloads are registered, so the bare identifiers Network / MatchEvents do not exist there.

static func events_script() -> Script:
	return load("res://scripts/match/match_events.gd")


static func network() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("Network")


static func events() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("MatchEvents")
