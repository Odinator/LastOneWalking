extends Camera3D
## Third-person camera for the local player's walker: sits behind and above the walker along the
## mouse aim (WalkerInput.aim_yaw / camera_pitch) and looks at it. Removed from every other walker.
## top_level, so the walker's own turning does not swing it; it follows the smoothed walker position.
## Also shows a small stride hint (next foot, window, stumble) for the local player.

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

@onready var walker: Walker = get_parent()
@onready var input: WalkerInput = walker.get_node("WalkerInput")


func _ready() -> void:
	if not walker.is_local() or Network.is_server():
		queue_free()
		return
	top_level = true
	_pivot = walker.global_position + Vector3.UP * pivot_height
	make_current()
	_add_hint()


func _process(delta: float) -> void:
	var target := walker.global_position + Vector3.UP * pivot_height
	_pivot = _pivot.lerp(target, 1.0 - exp(-follow_smoothing * delta))
	var orbit := Basis(Vector3.UP, input.aim_yaw) * Basis(Vector3.RIGHT, input.camera_pitch)
	global_position = _pivot + orbit * Vector3(0, 0, distance)
	look_at(_pivot)
	_hint.text = stride_hint(walker.stride_phase, walker.last_foot)
	_stamina_bar.value = walker.stamina * 100.0
	_stamina_label.text = stamina_text(walker.stamina, walker.fatigue)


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
	add_child(layer)
