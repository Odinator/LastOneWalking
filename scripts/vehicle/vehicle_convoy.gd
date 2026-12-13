class_name VehicleConvoy
extends Node3D
## Server-driven convoy that follows the walker pack. Records the pack centre's path as a trail and
## places vehicle i at config.vehicle_follow_distance + i * vehicle_spacing metres behind the pack
## along that trail, so vehicles follow curves and never end up inside walkers or each other.
## VehicleSpawner replicates the vehicles to clients.

const VEHICLE_SCENE := preload("res://scenes/vehicle/vehicle.tscn")
const TRAIL_STEP := 1.0

@export var config: WalkConfig = preload("res://config/walk_config.tres")

var _trail: Array[Vector3] = []  # oldest first; last entry is the pack head

@onready var vehicles: Node3D = $Vehicles
@onready var spawner: MultiplayerSpawner = $VehicleSpawner


func _ready() -> void:
	spawner.spawn_function = _spawn_vehicle
	if Network.is_server():
		_spawn_all.call_deferred()


func _spawn_all() -> void:
	var origin: Vector3 = get_parent().start_slot_position(0)
	var rows := ceili(config.max_players / float(maxi(config.start_columns, 1)))
	var back := rows * config.start_spacing
	_trail = [origin]
	for i in config.vehicle_count:
		var pos := origin + Vector3(0, 0, back + config.vehicle_follow_distance + i * config.vehicle_spacing)
		spawner.spawn({"index": i, "position": pos})


func _spawn_vehicle(data: Dictionary) -> Node:
	var vehicle: Vehicle = VEHICLE_SCENE.instantiate()
	vehicle.setup(data["index"], data["position"])
	return vehicle


## Pack centre, or null when nobody is walking.
func _pack_center() -> Variant:
	var sum := Vector3.ZERO
	var count := 0
	for walker in get_parent().walkers.get_children():
		sum += walker.position
		count += 1
	if count == 0:
		return null
	return sum / count


func _physics_process(delta: float) -> void:
	if not Network.is_server() or _trail.is_empty():
		return
	var center: Variant = _pack_center()
	if center == null:
		return
	if _trail[-1].distance_to(center) >= TRAIL_STEP:
		_trail.append(center)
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
