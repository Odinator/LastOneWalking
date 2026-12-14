class_name VehicleConvoy
extends Node3D
## Server-driven convoy that follows the walker pack. Records the rearmost walker's path as a trail and
## places vehicle i at config.vehicle_follow_distance + i * vehicle_spacing metres behind that walker
## along the trail, so vehicles follow curves and never end up inside walkers or each other.
## VehicleSpawner replicates the vehicles to clients.

const VEHICLE_SCENE := preload("res://scenes/vehicle/vehicle.tscn")
const TRAIL_STEP := 1.0
## Rear walker must have advanced this far from the start grid before the trail records real movement.
const GRID_TOLERANCE := 1.0

@export var config: WalkConfig = preload("res://config/walk_config.tres")

var _trail: Array[Vector3] = []  # oldest first; last entry is the rear walker
var _grid_rear_z := -INF

@onready var vehicles: Node3D = $Vehicles
@onready var spawner: MultiplayerSpawner = $VehicleSpawner


func _ready() -> void:
	spawner.spawn_function = _spawn_vehicle
	if Autoloads.network().is_server():
		_spawn_all.call_deferred()


func _spawn_all() -> void:
	var origin: Vector3 = get_parent().start_slot_position(0)
	var rows := ceili(config.max_players / float(maxi(config.start_columns, 1)))
	var back := rows * config.start_spacing
	_trail = [origin + Vector3(0, 0, back)]
	for i in config.vehicle_count:
		var pos := origin + Vector3(0, 0, back + config.vehicle_follow_distance + i * config.vehicle_spacing)
		spawner.spawn({"index": i, "position": pos})


func _spawn_vehicle(data: Dictionary) -> Node:
	var vehicle: Vehicle = VEHICLE_SCENE.instantiate()
	vehicle.setup(data["index"], data["position"])
	return vehicle


## Position of the rearmost living walker (furthest back along the start heading), or null when nobody
## is walking. Eliminated walkers' bodies are left behind.
func _pack_rear() -> Variant:
	var rear: Variant = null
	for walker in get_parent().walkers.get_children():
		if walker.is_eliminated:
			continue
		if rear == null or walker.position.z > rear.z:
			rear = walker.position
	return rear


func _physics_process(delta: float) -> void:
	if not Autoloads.network().is_server() or _trail.is_empty():
		return
	var rear: Variant = _pack_rear()
	if rear == null:
		return
	if rear.z >= _grid_rear_z - GRID_TOLERANCE:
		# Still on the start grid (players joining): keep the trail as a straight line back from the rear.
		_grid_rear_z = maxf(_grid_rear_z, rear.z)
		_trail = [rear + Vector3(0, 0, 60), rear]
	elif _trail[-1].distance_to(rear) >= TRAIL_STEP:
		_trail.append(rear)
		_trim_trail(config.vehicle_follow_distance + config.vehicle_count * config.vehicle_spacing + 10.0)
	for vehicle in vehicles.get_children():
		var index := int(vehicle.name.trim_prefix("Vehicle"))
		var target := _point_behind(config.vehicle_follow_distance + index * config.vehicle_spacing)
		# Proportional speed: catches up when far behind, eases off as it reaches its slot.
		var gap: float = vehicle.position.distance_to(target)
		vehicle.drive_toward(target, minf(gap * config.vehicle_catchup_gain, config.vehicle_max_speed), delta)


## Point `distance` metres back along the trail from the pack head. Past the oldest point the trail
## extends straight back (+Z, opposite the walkers' initial heading).
func _point_behind(distance: float) -> Vector3:
	var remaining := distance
	var i := _trail.size() - 1
	while i > 0:
		var segment := _trail[i].distance_to(_trail[i - 1])
		if remaining <= segment:
			return _trail[i].lerp(_trail[i - 1], remaining / maxf(segment, 0.001))
		remaining -= segment
		i -= 1
	return _trail[0] + Vector3(0, 0, remaining)


func _trim_trail(max_length: float) -> void:
	var length := 0.0
	for i in range(_trail.size() - 1, 0, -1):
		length += _trail[i].distance_to(_trail[i - 1])
		if length > max_length:
			_trail = _trail.slice(i - 1)
			return
