class_name WalkerInput
extends Node
## Sends the local player's aim direction and foot presses to the server, which applies them to the
## walker. Clients send inputs, never results. This node's authority is the owning peer, so the server
## only accepts these RPCs from that player.
## Mouse: captured while playing; moving it left/right turns the aim (aim_yaw), up/down tilts the
## camera (camera_pitch). Esc frees the cursor, a click captures it again.
## Once the walker is eliminated, Q/E switch the spectated walker (spectate_cycle) instead.

enum Foot { LEFT, RIGHT }

## Local player only, while spectating: step through living walkers (-1 previous, +1 next).
signal spectate_cycle(step: int)

## Resend an unchanged aim this often, seconds, in case an unreliable packet was lost.
const AIM_KEEPALIVE := 0.5
const MIN_PITCH := -1.0
const MAX_PITCH := 0.25

## Scripted tests set this to steer without a mouse. Zero means use the mouse.
var aim_override := Vector2.ZERO
## Local player's aim around Y, radians, same convention as Walker.rotation.y (0 = walk toward -Z).
var aim_yaw := 0.0
## Camera tilt, radians; negative looks down at the walker. Camera only, never sent.
var camera_pitch := -0.3

var _last_sent_aim := Vector2.ZERO
var _since_aim_sent := 0.0
var _local := false

@onready var walker: Walker = get_parent()


func _ready() -> void:
	_local = is_multiplayer_authority() and Autoloads.network().is_client()
	set_process_unhandled_input(_local)
	set_physics_process(_local)
	if _local:
		aim_yaw = walker.sync_yaw
		_capture_mouse(true)


func _exit_tree() -> void:
	if _local:
		_capture_mouse(false)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sensitivity := walker.config.mouse_sensitivity
		aim_yaw = wrapf(aim_yaw - event.relative.x * sensitivity, -PI, PI)
		camera_pitch = clampf(camera_pitch - event.relative.y * sensitivity, MIN_PITCH, MAX_PITCH)
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_capture_mouse(true)
	elif event.is_action_pressed("ui_cancel"):
		_capture_mouse(false)
	# is_action_pressed ignores key echo, so holding a key sends one press. The server also ignores
	# the same foot twice in a row, so repeating a key does nothing either.
	elif event.is_action_pressed("foot_left"):
		if walker.is_eliminated:
			spectate_cycle.emit(-1)
		else:
			press_foot(Foot.LEFT)
	elif event.is_action_pressed("foot_right"):
		if walker.is_eliminated:
			spectate_cycle.emit(1)
		else:
			press_foot(Foot.RIGHT)


## Client only.
func press_foot(foot: int) -> void:
	submit_foot.rpc_id(1, foot)


func _physics_process(delta: float) -> void:
	_since_aim_sent += delta
	if _since_aim_sent < 1.0 / walker.config.aim_send_rate:
		return
	var aim := _read_aim()
	if aim.is_equal_approx(_last_sent_aim) and _since_aim_sent < AIM_KEEPALIVE:
		return
	_last_sent_aim = aim
	_since_aim_sent = 0.0
	submit_aim.rpc_id(1, aim)


## Walk direction on the ground plane (x, z) from the mouse-driven aim yaw.
func _read_aim() -> Vector2:
	if aim_override != Vector2.ZERO:
		return aim_override.normalized()
	return yaw_to_aim(aim_yaw)


static func yaw_to_aim(yaw: float) -> Vector2:
	return Vector2(-sin(yaw), -cos(yaw))


func _capture_mouse(capture: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if capture else Input.MOUSE_MODE_VISIBLE


@rpc("authority", "call_remote", "unreliable_ordered")
func submit_aim(aim: Vector2) -> void:
	if not Autoloads.network().is_server() or not aim.is_finite() or aim.length_squared() < 0.0001:
		return
	walker.apply_aim(aim.normalized())


@rpc("authority", "call_remote", "reliable")
func submit_foot(foot: int) -> void:
	if not Autoloads.network().is_server() or (foot != Foot.LEFT and foot != Foot.RIGHT):
		return
	walker.apply_foot_press(foot)
