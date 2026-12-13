# LastOneWalking

Instructions for every coding agent (Claude, Codex, Copilot, Gemini). CLAUDE.md and .gemini/settings.json point here.

## Run and test
- Godot 4.3. Server: `godot --headless --path . -- --server`. Client: `godot --path .` (or `-- --connect=host:port`).
- Unit tests: `godot --headless --path . -s res://tests/stride_rhythm_test.gd`, `godot --headless --path . -s res://tests/elimination_test.gd` and `godot --headless --path . -s res://tests/bot_player_test.gd` (exit 0 = pass).
- Session smoke check: `powershell -File tools/net_smoke.ps1 -Godot <godot console exe>`.
- Road map check: `godot --headless --path . -s tools/road_map_check.gd` (road bounds query, start slots, barricade gaps; exit 1 on failure).
- Networking layout and rules: [docs/agents/networking.md](docs/agents/networking.md).
