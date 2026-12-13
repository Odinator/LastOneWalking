class_name WalkerInput
extends Node
## Sends the local player's aim direction and foot presses to the server, which applies them to the
## walker. Clients send inputs, never results. This node's authority is the owning peer, so the server
## only accepts these RPCs from that player.

enum Foot { LEFT, RIGHT }

## Resend an unchanged aim this often, seconds, in case an unreliable packet was lost.
const AIM_KEEPALIVE := 0.5

## Scripted tests set this to steer without a mouse. Zero means use the mouse.
var aim_override := Vector2.ZERO

var _last_sent_aim := Vector2.ZERO
var _since_aim_sent := 0.0

@onready var walker: Walker = get_parent()


func _ready() -> void:
	var local := is_multiplayer_authority() and Network.is_client()
	set_process_unhandled_input(local)
	set_physics_process(local)


func _unhandled_input(event: InputEvent) -> void:
	# is_action_pressed ignores key echo, so holding a key sends one press.
	if event.is_action_pressed("foot_left"):
		press_foot(Foot.LEFT)
	elif event.is_action_pressed("foot_right"):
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


## Direction from the walker to the mouse on the ground plane.
func _read_aim() -> Vector2:
	if aim_override != Vector2.ZERO:
		return aim_override.normalized()
	var fallback := _last_sent_aim if _last_sent_aim != Vector2.ZERO else Vector2(0, -1)
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return fallback
	var mouse := get_viewport().get_mouse_position()
	var ground := Plane(Vector3.UP, walker.global_position.y)
	var hit: Variant = ground.intersects_ray(camera.project_ray_origin(mouse), camera.project_ray_normal(mouse))
	if hit == null:
		return fallback
	var flat := Vector2(hit.x - walker.global_position.x, hit.z - walker.global_position.z)
	return flat.normalized() if flat.length() > 0.1 else fallback


@rpc("authority", "call_remote", "unreliable_ordered")
func submit_aim(aim: Vector2) -> void:
	if not Network.is_server() or not aim.is_finite() or aim.length_squared() < 0.0001:
		return
	walker.apply_aim(aim.normalized())


@rpc("authority", "call_remote", "reliable")
func submit_foot(foot: int) -> void:
	if not Network.is_server() or (foot != Foot.LEFT and foot != Foot.RIGHT):
		return
	walker.apply_foot_press(foot)
