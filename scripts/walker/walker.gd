class_name Walker
extends CharacterBody3D
## One player's walker. The server owns its state and moves it from the player's inputs; clients only
## show the replicated state (sync_position / sync_yaw / is_walking), smoothed between updates.

## Server only. A validated foot press from the owning player (WalkerInput.Foot value).
signal foot_pressed(foot: int)

const LOCAL_COLOR := Color(0.95, 0.6, 0.2)
const OTHER_COLOR := Color(0.45, 0.55, 0.7)
const SMOOTHING := 15.0
const SNAP_DISTANCE := 5.0

@export var config: WalkConfig = preload("res://config/walk_config.tres")

## Owning player's peer id; also the node name.
var peer_id := 1
## Replicated server -> clients.
var sync_position := Vector3.ZERO
## Replicated server -> clients. Facing around Y, radians.
var sync_yaw := 0.0
## Replicated server -> clients.
var is_walking := false
## Server only. Normalized walk direction on the ground plane (x, z).
var aim_direction := Vector2(0, -1)

var _stride_time_left := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


## Called by the spawner on server and clients before the walker enters the tree.
func setup(id: int, spawn_position: Vector3) -> void:
	peer_id = id
	name = str(id)
	position = spawn_position
	sync_position = spawn_position
	$WalkerInput.set_multiplayer_authority(id)


func _ready() -> void:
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


## Server only. Placeholder stride: every press walks one stride. NM-2312 replaces this with the
## alternating Q/E rhythm.
func apply_foot_press(foot: int) -> void:
	_stride_time_left = config.stride_duration
	foot_pressed.emit(foot)


func _physics_process(delta: float) -> void:
	if not Network.is_server():
		return
	var direction := Vector3(aim_direction.x, 0, aim_direction.y)
	_stride_time_left = maxf(_stride_time_left - delta, 0.0)
	is_walking = _stride_time_left > 0.0
	var speed := config.stride_distance / config.stride_duration if is_walking else 0.0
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
