class_name Walker
extends CharacterBody3D
## One player's walker. The server owns its state and moves it from the player's inputs; clients only
## show the replicated state (sync_position / sync_yaw / is_walking / stride_phase / last_foot),
## smoothed between updates. Stride rules live in StrideRhythm; only the server runs it.

## Server only. A foot press the stride rhythm accepted (WalkerInput.Foot value).
signal foot_pressed(foot: int)
## Server only. The walker missed the timing window and the late grace, and stumbled.
signal stumbled

const LOCAL_COLOR := Color(0.95, 0.6, 0.2)
const OTHER_COLOR := Color(0.45, 0.55, 0.7)
const SMOOTHING := 15.0
const SNAP_DISTANCE := 5.0
## Forward lean of the body while stumbling, radians (client visual only).
const STUMBLE_LEAN := 0.6

@export var config: WalkConfig = preload("res://config/walk_config.tres")

## Owning player's peer id; also the node name.
var peer_id := 1
## Replicated server -> clients.
var sync_position := Vector3.ZERO
## Replicated server -> clients. Facing around Y, radians.
var sync_yaw := 0.0
## Replicated server -> clients.
var is_walking := false
## Replicated server -> clients. StrideRhythm.Phase value.
var stride_phase: int = StrideRhythm.Phase.IDLE
## Replicated server -> clients. Foot of the last accepted press, -1 before the first one.
var last_foot := -1
## Replicated server -> clients. Stamina 0..1 and match-long fatigue 0..1 (see StrideRhythm).
var stamina := 1.0
var fatigue := 0.0
## Server only. Normalized walk direction on the ground plane (x, z).
var aim_direction := Vector2(0, -1)
## Server only. Stride state, validated against the owning player's foot presses.
var rhythm: StrideRhythm

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


## Called by the spawner on server and clients before the walker enters the tree.
func setup(id: int, spawn_position: Vector3) -> void:
	peer_id = id
	name = str(id)
	position = spawn_position
	sync_position = spawn_position
	$WalkerInput.set_multiplayer_authority(id)


func _ready() -> void:
	rhythm = StrideRhythm.new(config)
	$StateSync.replication_interval = config.state_send_interval
	$NameLabel.text = "P%d" % peer_id
	var material := StandardMaterial3D.new()
	material.albedo_color = LOCAL_COLOR if is_local() else OTHER_COLOR
	$Body.material_override = material


func is_local() -> bool:
	return peer_id == multiplayer.get_unique_id()


## Server only.
func apply_aim(aim: Vector2) -> void:
	aim_direction = aim


## Server only. Checks the press against the stride rhythm; held, repeated, early or stumbling presses
## change nothing.
func apply_foot_press(foot: int) -> StrideRhythm.Result:
	var result := rhythm.press(foot)
	if result == StrideRhythm.Result.STARTED or result == StrideRhythm.Result.QUEUED:
		last_foot = rhythm.last_foot
		foot_pressed.emit(foot)
	return result


func _physics_process(delta: float) -> void:
	if not Network.is_server():
		return
	var direction := Vector3(aim_direction.x, 0, aim_direction.y)
	var was_stumbling := stride_phase == StrideRhythm.Phase.STUMBLING
	rhythm.advance(delta)
	stride_phase = rhythm.phase
	is_walking = rhythm.is_moving()
	if stride_phase == StrideRhythm.Phase.STUMBLING and not was_stumbling:
		stumbled.emit()
	stamina = rhythm.stamina
	fatigue = rhythm.fatigue
	var speed := rhythm.stride_speed() * rhythm.speed_factor()
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	velocity.y = 0.0 if is_on_floor() else velocity.y - _gravity * delta
	move_and_slide()
	rotation.y = atan2(-direction.x, -direction.z)
	sync_position = position
	sync_yaw = rotation.y


func _process(delta: float) -> void:
	if Network.is_server():
		return
	var weight := 1.0 - exp(-SMOOTHING * delta)
	# Snap on big jumps (e.g. a late joiner spawned at the start slot sees the current position).
	if position.distance_to(sync_position) > SNAP_DISTANCE:
		position = sync_position
	position = position.lerp(sync_position, weight)
	rotation.y = lerp_angle(rotation.y, sync_yaw, weight)
	var lean := -STUMBLE_LEAN if stride_phase == StrideRhythm.Phase.STUMBLING else 0.0
	$Body.rotation.x = lerpf($Body.rotation.x, lean, weight * 0.5)
