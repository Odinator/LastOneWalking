extends Camera3D
## Third-person camera for the local player's walker: sits behind and above the walker along the
## mouse aim (WalkerInput.aim_yaw / camera_pitch) and looks at it. Removed from every other walker.
## top_level, so the walker's own turning does not swing it; it follows the smoothed walker position.
## Also shows a small stride hint (next foot, window, stumble) and the server's stop / off-road warnings
## for the local player. Once the local walker is eliminated it becomes a spectator camera: it follows a
## living walker (Q/E switch, via WalkerInput.spectate_cycle) and says why the player is out.

const MatchEventsScript := preload("res://scripts/match/match_events.gd")
const WARNING_COLOR := Color(1.0, 0.3, 0.25)

## Metres from the pivot to the camera.
@export var distance := 5.5
## Pivot height above the walker's feet, metres.
@export var pivot_height := 1.7
## How quickly the pivot catches up with the walker; higher is tighter.
@export var follow_smoothing := 12.0

var _pivot := Vector3.ZERO
var _hint: Label
var _stamina_bar: ProgressBar
var _stamina_label: Label
var _warning: Label
## Peer id of the walker being spectated, 0 when not spectating anyone.
var _spectate_id := 0

@onready var walker: Walker = get_parent()
@onready var input: WalkerInput = walker.get_node("WalkerInput")


func _ready() -> void:
	if not walker.is_local() or Autoloads.network().is_server():
		queue_free()
		return
	top_level = true
	_pivot = walker.global_position + Vector3.UP * pivot_height
	make_current()
	_add_hint()
	input.spectate_cycle.connect(_on_spectate_cycle)


func _process(delta: float) -> void:
	var followed := _spectated_walker() if walker.is_eliminated else walker
	var target := followed.global_position + Vector3.UP * pivot_height
	_pivot = _pivot.lerp(target, 1.0 - exp(-follow_smoothing * delta))
	var orbit := Basis(Vector3.UP, input.aim_yaw) * Basis(Vector3.RIGHT, input.camera_pitch)
	global_position = _pivot + orbit * Vector3(0, 0, distance)
	look_at(_pivot)
	_stamina_bar.value = walker.stamina * 100.0
	_stamina_label.text = stamina_text(walker.stamina, walker.fatigue)
	if walker.is_eliminated:
		_hint.text = spectate_hint(_spectate_id)
		_warning.text = eliminated_text(walker.elimination_reason)
	else:
		_hint.text = stride_hint(walker.stride_phase, walker.last_foot)
		_warning.text = warning_text(walker.stop_warning, walker.offroad_warning, walker.config)


## Text for the stride hint label.
static func stride_hint(phase: int, last_foot: int) -> String:
	if phase == StrideRhythm.Phase.STUMBLING:
		return "Stumbled!"
	var next := "Q or E" if last_foot < 0 else ("E" if last_foot == WalkerInput.Foot.LEFT else "Q")
	if phase == StrideRhythm.Phase.LATE:
		return "Too slow - press %s!" % next
	return "Next foot: %s" % next


## Text for the stamina HUD label.
static func stamina_text(stamina: float, fatigue: float) -> String:
	return "Stamina %d%%   Fatigue %d%%" % [roundi(stamina * 100.0), roundi(fatigue * 100.0)]


## Text for the warning banner: one line per running warning, empty when there is none.
static func warning_text(stop_level: int, offroad_level: int, config: WalkConfig) -> String:
	var lines := PackedStringArray()
	if stop_level > 0:
		lines.append("WARNING %d/%d - keep walking!" % [stop_level, config.stop_warning_times.size()])
	if offroad_level > 0:
		lines.append("WARNING %d/%d - get back on the road!" % [offroad_level, config.offroad_warning_times.size()])
	return "
".join(lines)


## Banner text once the local walker is out; reason is a MatchEvents.Reason value.
static func eliminated_text(reason: int) -> String:
	if reason == MatchEventsScript.Reason.STOP_TIMEOUT:
		return "ELIMINATED - you stopped walking"
	if reason == MatchEventsScript.Reason.OFF_ROAD:
		return "ELIMINATED - you left the road"
	return "ELIMINATED"


## Hint text while spectating `peer_id` (0 = nobody left to watch).
static func spectate_hint(peer_id: int) -> String:
	if peer_id <= 0:
		return "Spectating - nobody left walking"
	return "Spectating P%d - Q/E: switch player" % peer_id


## Walker to spectate among the living `alive` peer ids (ascending): keeps `current_id` if it is still
## alive, otherwise the first one; `step` moves to the previous (-1) or next (+1), wrapping. 0 if none.
static func pick_spectated(alive: Array, current_id: int, step: int) -> int:
	if alive.is_empty():
		return 0
	var index := alive.find(current_id)
	if index < 0:
		return alive[0]
	return alive[posmod(index + step, alive.size())]


func _alive_others() -> Array:
	var alive := []
	for other: Walker in walker.get_parent().get_children():
		if other != walker and not other.is_eliminated and not other.is_queued_for_deletion():
			alive.append(other.peer_id)
	alive.sort()
	return alive


## The spectated walker, or the local body when nobody else is walking.
func _spectated_walker() -> Walker:
	_spectate_id = pick_spectated(_alive_others(), _spectate_id, 0)
	if _spectate_id == 0:
		return walker
	return walker.get_parent().get_node(str(_spectate_id))


func _on_spectate_cycle(step: int) -> void:
	_spectate_id = pick_spectated(_alive_others(), _spectate_id, step)


func _add_hint() -> void:
	var layer := CanvasLayer.new()
	_hint = Label.new()
	_hint.name = "StrideHint"
	_hint.anchor_left = 0.5
	_hint.anchor_right = 0.5
	_hint.anchor_top = 1.0
	_hint.anchor_bottom = 1.0
	_hint.offset_left = -150
	_hint.offset_right = 150
	_hint.offset_top = -60
	_hint.offset_bottom = -20
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_font_size_override("font_size", 22)
	_hint.add_theme_color_override("font_outline_color", Color.BLACK)
	_hint.add_theme_constant_override("outline_size", 6)
	layer.add_child(_hint)
	_stamina_bar = ProgressBar.new()
	_stamina_bar.name = "StaminaBar"
	_stamina_bar.show_percentage = false
	_stamina_bar.anchor_left = 0.5
	_stamina_bar.anchor_right = 0.5
	_stamina_bar.anchor_top = 1.0
	_stamina_bar.anchor_bottom = 1.0
	_stamina_bar.offset_left = -150
	_stamina_bar.offset_right = 150
	_stamina_bar.offset_top = -95
	_stamina_bar.offset_bottom = -75
	layer.add_child(_stamina_bar)
	_stamina_label = Label.new()
	_stamina_label.name = "StaminaLabel"
	_stamina_label.anchor_left = 0.5
	_stamina_label.anchor_right = 0.5
	_stamina_label.anchor_top = 1.0
	_stamina_label.anchor_bottom = 1.0
	_stamina_label.offset_left = -150
	_stamina_label.offset_right = 150
	_stamina_label.offset_top = -120
	_stamina_label.offset_bottom = -96
	_stamina_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stamina_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_stamina_label.add_theme_constant_override("outline_size", 4)
	layer.add_child(_stamina_label)
	_warning = Label.new()
	_warning.name = "WarningBanner"
	_warning.anchor_left = 0.5
	_warning.anchor_right = 0.5
	_warning.offset_left = -300
	_warning.offset_right = 300
	_warning.offset_top = 40
	_warning.offset_bottom = 120
	_warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_warning.add_theme_font_size_override("font_size", 30)
	_warning.add_theme_color_override("font_color", WARNING_COLOR)
	_warning.add_theme_color_override("font_outline_color", Color.BLACK)
	_warning.add_theme_constant_override("outline_size", 8)
	layer.add_child(_warning)
	add_child(layer)
