# Networking and session scaffold

Godot 4.3 project, ENet, authoritative dedicated server. Up to 64 players (`WalkConfig.max_players`).

## Run
- Dedicated server: `godot --headless --path . -- --server [--port=24680]` (headless without `--connect` also starts the server).
- Client: `godot --path .` shows the join menu; `godot --path . -- --connect=127.0.0.1:24680` joins directly.
- Host a game (no second person needed): the menu's "Host game" button starts your own server and joins it with no bots. In the lobby press Enter (or the Start button) to start the countdown alone (`MatchFlow.request_start`, forces a start below `min_players_to_start`), and B (or Add bot) to launch another bot. `godot --path . -- --solo[=bots]` hosts with `solo_bot_count` (or N) bots already added. `SoloSession` (`scripts/debug/solo_session.gd`) starts a headless server on a random port plus `WalkConfig.solo_bot_count` headless dummy clients (`--bot`, `scripts/debug/bot_player.gd`: readies up, follows the road centreline, presses feet on the stride rhythm), then joins; the child processes are killed when you leave. Press R to ready up.
- First run on a fresh checkout: `godot --headless --path . --import` builds the `class_name` cache in `.godot/`.
- Session smoke check: `powershell -File tools/net_smoke.ps1 -Godot <godot console exe>` (or set `GODOT`). One server and four clients; checks join, cross-client movement, QUIT, DISCONNECT, STOP_TIMEOUT and OFF_ROAD eliminations with escalating warnings, spectating, despawn.

## Layout
- `config/walk_config.gd` / `.tres`: every tunable (`WalkConfig`). Add new groups here, not constants in code.
- `scripts/net/network.gd` (autoload `Network`): host/join/leave/close, `role`, server signals `player_joined(peer_id)` and `player_left(peer_id, reason)`.
- `scripts/match/match_events.gd` (autoload `MatchEvents`): `report_elimination(peer_id, reason)` and the `player_eliminated(peer_id, reason)` signal; `Reason` = DISCONNECT, QUIT, STOP_TIMEOUT, OFF_ROAD (append new values). Reported once per player, server only. `report_warning(peer_id, kind, level)` / `player_warned` for stop and off-road warnings.
- `scenes/main.tscn` + `scripts/main.gd`: launch mode, join menu. `World` lives at `/root/Main/World` on every peer; clients load it before connecting.
- `scenes/world/world.tscn` + `scripts/world/world.gd`: `Map` (placeholder ground), `StartLine` start grid, `Walkers` + `WalkerSpawner` (custom spawn function, data `{peer_id, position}`).
- `scenes/walker/walker.tscn`: `Walker` (server moves it; `StateSync` replicates `sync_position`, `sync_yaw`, `is_walking`, `stride_phase`, `last_foot`; clients smooth toward them), `WalkerInput` (authority = owning peer; captured-mouse aim; RPCs `submit_aim(Vector2)` and `submit_foot(Foot)` to the server) and `Camera` (`third_person_camera.gd`, local player only, with the stride hint).
- `scripts/walker/stride_rhythm.gd` (`StrideRhythm`): server-side Q/E stride state (IDLE, STRIDING, LATE, STUMBLING), pure logic driven by `Walker`. Server signals `Walker.foot_pressed(foot)` and `Walker.stumbled`.
- Unit tests: `godot --headless --path . -s res://tests/stride_rhythm_test.gd` and `-s res://tests/elimination_test.gd` (exit 0 = pass).

## Vehicles
- `Convoy` in `world.tscn` (`scripts/vehicle/vehicle_convoy.gd`) spawns `config.vehicle_count` vehicles on the server via `VehicleSpawner`. It records the pack centre's path as a trail and holds vehicle i at `vehicle_follow_distance + i * vehicle_spacing` metres behind along that trail. `Vehicle` (`scenes/vehicle/vehicle.tscn`) replicates `sync_position` / `sync_yaw`; clients interpolate. Tunables: `Vehicles` group in `WalkConfig`.

## Rules
- Clients send inputs only. Game state changes run where `Network.is_server()` is true.
- Something that kills a player calls `MatchEvents.report_elimination`; it never frees the walker directly unless the player left.

## Test map
- `scripts/world/road_map.gd` (`RoadMap`, node `World/Map`): builds ground, road surface and alternating barricades at load from `CONTROL_POINTS` (curved centreline) and the `Road` group in `WalkConfig`.
- Server query: `World.is_on_road(pos)` (also `RoadMap.distance_from_centerline`, `progress_at`, `point_at`, `road_length`). Off-road = further than `road_width / 2` from the centreline.
- The start grid sits on the road at `StartLine` (origin, walkers face -Z).

## Stop timer, off-road and elimination
- `World/EliminationWatch` (`scripts/match/elimination_watch.gd`, server only) runs every `watch_interval` s. Per living walker it feeds position and `World.is_on_road` into `EliminationTimers` (`scripts/match/elimination_timers.gd`, pure logic, unit-tested).
- Pace = straight-line distance over `pace_window` s. Below `min_pace` the stop timer runs (stopped, too slow, stuck, circling); at or above it resets. Off the road the off-road timer runs; back on it resets. Warning levels at `stop_warning_times` / `offroad_warning_times`, elimination at `stop_timeout` / `offroad_timeout` (`Stop timer` and `Off-road` groups in `WalkConfig`).
- Timers arm on the walker's first accepted foot press or after `stop_start_grace` s. Match flow can call `EliminationWatch.arm_all()` at the start and set `active = false` to pause.
- Quit and disconnect are eliminated by `Network` straight away, no warnings; the walker is despawned.
- `World` calls `Walker.eliminate(reason)` on `player_eliminated`: the walker ignores input, stops, loses collision and lies down grey. Replicated: `stop_warning`, `offroad_warning`, `is_eliminated`, `elimination_reason`. The convoy follows the rearmost living walker.
- The owning client's camera shows the warning banner; once eliminated it spectates a living walker (Q/E switch, `WalkerInput.spectate_cycle`).

## Match flow
- `World/MatchFlow` (`scripts/match/match_flow.gd`): `LOBBY -> COUNTDOWN -> WALKING -> WIN_SCREEN -> LOBBY`. Server owns the state and pushes it to clients (`_sync_state`); `MatchHud` (client only) shows it.
- Lobby: each player presses R (`MatchFlow.set_ready` -> `request_set_ready` RPC). When everyone is ready and at least `min_players_to_start` are connected, a `countdown_seconds` countdown runs (it falls back to the lobby if players drop below the minimum). Walkers ignore foot presses (`Walker.can_walk`) and `EliminationWatch` is paused until walking starts.
- Walking ends when one walker is left. Win screen shows `P<id> wins!` for `win_screen_seconds`, then walkers are respawned on the start grid and everyone returns to the lobby. Players joining mid-match wait for the next lobby (they cannot walk).
- Same-tick rule (`scripts/match/match_rules.gd`): eliminations are collected until the end of the frame. If nobody is left alive, the walker who got furthest along the road (`RoadMap.progress_at` at elimination) wins; distances within 1 cm of each other mean no winner ("No winner").
- Tunables: `Match` group in `WalkConfig`. Unit test: `godot --headless --path . -s res://tests/match_flow_test.gd`; the full lobby-to-winner flow is covered by `tools/net_smoke.ps1` (clients ready up, see WALKING, server logs `[match] walking` / `[match] over`).
