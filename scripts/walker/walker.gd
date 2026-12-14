class_name Walker
extends CharacterBody3D
## One player's walker. The server owns its state and moves it from the player's inputs; clients only
## show the replicated state (sync_position / sync_yaw / is_walking / stride_phase / last_foot),
## smoothed between updates. Stride rules live in StrideRhythm; only the server runs it.
## EliminationWatch sets the warning levels; eliminate() turns the walker into a body on the road that
## ignores input, and its player spectates (see third_person_camera.gd).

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
const ELIMINATED_COLOR := Color(0.25, 0.25, 0.25)
## Height of the body's centre once it lies on the road (client visual only).
const FALLEN_HEIGHT := 0.35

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
## Replicated server -> clients. Stop-timer warning level, 0 = none (EliminationTimers.stop_level).
var stop_warning := 0
## Replicated server -> clients. Off-road warning level, 0 = none.
var offroad_warning := 0
## Replicated server -> clients. True once the server eliminated this walker.
var is_eliminated := false
## Replicated server -> clients. MatchEvents.Reason value, -1 while the walker is in.
var elimination_reason := -1
## Server only. False in the lobby and countdown (MatchFlow): foot presses are ignored.
var can_walk := true
## Server only. Normalized walk direction on the ground plane (x, z).
var aim_direction := Vector2(0, -1)
## Server only. Stride state, validated against the owning player's foot presses.
var rhythm: StrideRhythm

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _shown_eliminated := false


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
## change nothing. An eliminated walker ignores every press.
func apply_foot_press(foot: int) -> StrideRhythm.Result:
	if is_eliminated or not can_walk:
		return StrideRhythm.Result.IGNORED_INVALID
	var result := rhythm.press(foot)
	if result == StrideRhythm.Result.STARTED or result == StrideRhythm.Result.QUEUED:
		last_foot = rhythm.last_foot
		foot_pressed.emit(foot)
	return result


## Server only. Kills the walker: it stops where it is, ignores input and no longer blocks others.
## Called by World when MatchEvents reports the elimination.
func eliminate(reason: int) -> void:
	if is_eliminated:
		return
	is_eliminated = true
	elimination_reason = reason
	is_walking = false
	stride_phase = StrideRhythm.Phase.IDLE
	stop_warning = 0
	offroad_warning = 0
	velocity = Vector3.ZERO
	$Collision.set_deferred("disabled", true)


func _physics_process(delta: float) -> void:
	if not Autoloads.network().is_server() or is_eliminated:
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
	if Autoloads.network().is_server():
		return
	var weight := 1.0 - exp(-SMOOTHING * delta)
	# Snap on big jumps (e.g. a late joiner spawned at the start slot sees the current position).
	if position.distance_to(sync_position) > SNAP_DISTANCE:
		position = sync_position
	position = position.lerp(sync_position, weight)
	rotation.y = lerp_angle(rotation.y, sync_yaw, weight)
	if is_eliminated:
		_show_fallen(weight)
		return
	var lean := -STUMBLE_LEAN if stride_phase == StrideRhythm.Phase.STUMBLING else 0.0
	$Body.rotation.x = lerpf($Body.rotation.x, lean, weight * 0.5)


## Client visual: the body falls flat on the road and turns grey.
func _show_fallen(weight: float) -> void:
	if not _shown_eliminated:
		_shown_eliminated = true
		$Body.material_override.albedo_color = ELIMINATED_COLOR
		$Nose.hide()
		$NameLabel.text = "P%d (out)" % peer_id
		$Collision.disabled = true
	$Body.rotation.x = lerpf($Body.rotation.x, -PI / 2, weight * 0.3)
	$Body.position.y = lerpf($Body.position.y, FALLEN_HEIGHT, weight * 0.3)
