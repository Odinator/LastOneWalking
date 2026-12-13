class_name WalkConfig
extends Resource
## Balance tunables for the walk, kept in one resource (res://config/walk_config.tres) so they can be
## tuned without code changes. Later cards add their own groups here (stride rhythm, fatigue, stop timer).

@export_group("Session")
## UDP port the dedicated server listens on.
@export var port: int = 24680
## Maximum connected players. The dedicated server itself is not a player.
@export var max_players: int = 64
## Start grid: walkers per row behind the start line.
@export var start_columns: int = 8
## Start grid: metres between neighbouring start slots.
@export var start_spacing: float = 1.5
## How often a client may send its aim direction, per second.
@export var aim_send_rate: float = 20.0
## How often the server sends walker state to clients, in seconds.
@export var state_send_interval: float = 0.05

@export_group("Stride")
## Seconds one foot press keeps the walker moving.
@export var stride_duration: float = 2.0
## Metres covered by one stride (about 3-4 steps).
@export var stride_distance: float = 2.8
