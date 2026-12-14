class_name Vehicle
extends Node3D
## Military vehicle. The server drives it (see VehicleConvoy); clients only show the replicated
## sync_position / sync_yaw, smoothed between updates.

const SMOOTHING := 10.0
const SNAP_DISTANCE := 10.0

@export var config: WalkConfig = preload("res://config/walk_config.tres")

## Replicated server -> clients.
var sync_position := Vector3.ZERO
## Replicated server -> clients. Facing around Y, radians.
var sync_yaw := 0.0


## Called by the spawner on server and clients before the vehicle enters the tree.
func setup(index: int, spawn_position: Vector3) -> void:
	name = "Vehicle%d" % index
	position = spawn_position
	sync_position = spawn_position


func _ready() -> void:
	$StateSync.replication_interval = config.state_send_interval


## Server only. Moves toward target at the given speed and turns to face the direction of travel.
func drive_toward(target: Vector3, speed: float, delta: float) -> void:
	var to_target := target - position
	to_target.y = 0.0
	var distance := to_target.length()
	if distance > 0.01:
		position += to_target / distance * minf(distance, speed * delta)
		var yaw := atan2(-to_target.x, -to_target.z)
		rotation.y = lerp_angle(rotation.y, yaw, 1.0 - exp(-4.0 * delta))
	sync_position = position
	sync_yaw = rotation.y


func _process(delta: float) -> void:
	if Autoloads.network().is_server():
		return
	var weight := 1.0 - exp(-SMOOTHING * delta)
	if position.distance_to(sync_position) > SNAP_DISTANCE:
		position = sync_position
	position = position.lerp(sync_position, weight)
	rotation.y = lerp_angle(rotation.y, sync_yaw, weight)
