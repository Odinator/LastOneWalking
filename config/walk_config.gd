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
## Metres covered by one stride (about 3-4 steps). This is the stride length.
@export var stride_distance: float = 2.8
## Seconds before a stride ends in which a press of the other foot continues it smoothly. Earlier
## presses are ignored, so mashing both keys does not stack strides.
@export var timing_window: float = 1.0
## Seconds after a stride ends with no press of the other foot. The walker slows to late_speed_factor
## and can still recover with the other foot; after that they stumble.
@export var late_grace: float = 1.0
## Fraction of stride speed while late (window missed, not yet stumbled).
@export_range(0.0, 1.0) var late_speed_factor: float = 0.4
## Seconds a stumbling walker stands still and ignores foot presses.
@export var stumble_duration: float = 1.5

@export_group("Fatigue")
## Stamina (0..1) lost per second while the walker is moving.
@export var stamina_drain_rate: float = 0.008
## Stamina regained per second while standing or stumbling.
@export var stamina_regen_rate: float = 0.05
## Timing window factor at zero stamina (1.0 at full stamina). Tired walkers get less time to press.
@export_range(0.0, 1.0) var stamina_window_min_factor: float = 0.6
## Seconds of match time for fatigue to build from 0 to 1. Fatigue never recovers.
@export var fatigue_build_time: float = 600.0
## Stride duration factor at full fatigue (1.0 at none). Strides get shorter, so the tempo speeds up.
@export_range(0.1, 1.0) var fatigue_duration_min_factor: float = 0.6
## Late grace factor at full fatigue (1.0 at none). Shrinking grace makes a steady fixed-interval macro stumble.
@export_range(0.0, 1.0) var fatigue_late_grace_min_factor: float = 0.2
## Timing window factor at full fatigue (1.0 at none).
@export_range(0.1, 1.0) var fatigue_window_min_factor: float = 0.5

@export_group("Controls")
## Radians the aim turns per pixel of mouse movement.
@export var mouse_sensitivity: float = 0.003

@export_group("Road")
## Full width of the road in metres. Standing further than half of this from the centreline is off-road.
@export var road_width: float = 16.0
## Metres between sampled centreline points (mesh resolution and off-road query precision).
@export var road_sample_step: float = 2.0
## Metres between barricades along the road.
@export var barricade_interval: float = 40.0
## Distance along the road of the first barricade.
@export var barricade_first: float = 50.0
## Length of one barricade across the road. It sits flush with one side, alternating sides.
@export var barricade_length: float = 8.0

@export_group("Vehicles")
## Military vehicles in the convoy behind the pack.
@export var vehicle_count: int = 2
## Metres between the pack centre and the first vehicle.
@export var vehicle_follow_distance: float = 20.0
## Metres between consecutive vehicles.
@export var vehicle_spacing: float = 9.0
## Top speed in m/s; must exceed walking pace so vehicles can catch up.
@export var vehicle_max_speed: float = 6.0
## Catch-up speed per metre of gap (1/s).
@export var vehicle_catchup_gain: float = 1.5

@export_group("Stop timer")
## Minimum pace in m/s: straight-line ground distance covered over pace_window, divided by it. While a
## walker is below it (stopped, stumbling too often, stuck on a barricade, walking in tight circles) the
## stop timer runs; at or above it the timer resets.
@export var min_pace: float = 0.5
## Seconds of movement the pace is measured over.
@export var pace_window: float = 3.0
## Stop-timer seconds until the walker is eliminated.
@export var stop_timeout: float = 10.0
## Stop-timer seconds at which each escalating warning is given, ascending and below stop_timeout.
@export var stop_warning_times: PackedFloat32Array = PackedFloat32Array([3.0, 6.0, 8.5])
## Seconds after spawning before an idle walker's stop timer is armed. Their first foot press arms it
## sooner; match flow can arm everyone at the start.
@export var stop_start_grace: float = 20.0
## Seconds between server stop / off-road checks (keeps 64 road queries per tick cheap).
@export var watch_interval: float = 0.1

@export_group("Off-road")
## Off-road seconds until the walker is eliminated. Returning to the road resets the timer.
@export var offroad_timeout: float = 10.0
## Off-road seconds at which each escalating warning is given, ascending and below offroad_timeout.
@export var offroad_warning_times: PackedFloat32Array = PackedFloat32Array([0.5, 4.0, 7.0])

@export_group("Match")
## Players needed (all ready) before a match can start.
@export var min_players_to_start: int = 2
## Seconds of "3, 2, 1" between the last ready and the first step.
@export var countdown_seconds: float = 5.0
## Seconds the win screen shows before everyone returns to the lobby.
@export var win_screen_seconds: float = 10.0

@export_group("Solo practice")
## Dummy players the "Solo practice" button / --solo launches next to you (they keep the match at min_players_to_start).
@export var solo_bot_count: int = 3
## Seconds the local practice server gets to start listening before bots and the player connect.
@export var solo_server_wait: float = 1.5
## Bots aim at this point, metres further along the road centreline than they are.
@export var bot_lookahead: float = 8.0
