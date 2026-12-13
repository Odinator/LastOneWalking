extends Node3D
## Match world. The server spawns one walker per joined player on the start grid behind StartLine and
## despawns it when the player leaves; WalkerSpawner replicates both to every client.
## Must exist at /root/Main/World on server and clients before peers connect (see main.gd).

const WALKER_SCENE := preload("res://scenes/walker/walker.tscn")
const CAMERA_OFFSET := Vector3(0, 8, 8)

@export var config: WalkConfig = preload("res://config/walk_config.tres")

var _slots := {}  # peer_id -> start slot index

@onready var walkers: Node3D = $Walkers
@onready var spawner: MultiplayerSpawner = $WalkerSpawner
@onready var start_line: Marker3D = $StartLine
@onready var map: RoadMap = $Map
@onready var camera: Camera3D = $Camera


func _ready() -> void:
	spawner.spawn_function = _spawn_walker
	spawner.spawn_limit = config.max_players
	# Network only emits these on the server.
	Network.player_joined.connect(_on_player_joined)
	Network.player_left.connect(_on_player_left)


## Server-side off-road check: true while the position is within the road bounds.
func is_on_road(pos: Vector3) -> bool:
	return map.is_on_road(pos)


func get_walker(peer_id: int) -> Walker:
	return walkers.get_node_or_null(str(peer_id)) as Walker


## World position of a start slot: rows of config.start_columns behind the line (+Z, walkers face -Z).
func start_slot_position(slot: int) -> Vector3:
	var columns := maxi(config.start_columns, 1)
	var x := (slot % columns - (columns - 1) / 2.0) * config.start_spacing
	var z := (slot / columns) * config.start_spacing
	return start_line.to_global(Vector3(x, 0, z))


func _on_player_joined(peer_id: int) -> void:
	var slot := _free_slot()
	if slot < 0:
		push_warning("No free start slot for player %d" % peer_id)
		return
	_slots[peer_id] = slot
	spawner.spawn({"peer_id": peer_id, "position": start_slot_position(slot)})


func _on_player_left(peer_id: int, _reason: int) -> void:
	_slots.erase(peer_id)
	var walker := get_walker(peer_id)
	if walker:
		walker.queue_free()


func _free_slot() -> int:
	var used := _slots.values()
	for slot in config.max_players:
		if not used.has(slot):
			return slot
	return -1


func _spawn_walker(data: Dictionary) -> Node:
	var walker: Walker = WALKER_SCENE.instantiate()
	walker.setup(data["peer_id"], data["position"])
	return walker


# Placeholder follow camera for the local walker; NM-2312 owns the real third-person camera.
func _process(_delta: float) -> void:
	if not Network.is_client():
		return
	var walker := get_walker(multiplayer.get_unique_id())
	if walker:
		camera.global_position = walker.global_position + CAMERA_OFFSET
		camera.look_at(walker.global_position + Vector3.UP)
