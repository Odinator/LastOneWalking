<#
.SYNOPSIS
Session smoke check: starts a headless dedicated server and four headless clients, then checks that they
join and see each other's walkers move, and that the server decides every elimination: one client
quits, one drops, one stops walking (escalating stop warnings, then STOP_TIMEOUT) and one walks off the
road (escalating off-road warnings, then OFF_ROAD). The last two must see their warnings, stay down when
pressing feet after elimination, and spectate. Every walker is despawned once its player leaves.

.EXAMPLE
powershell -File tools/net_smoke.ps1 -Godot "C:\Tools\Godot_v4.3-stable_win64_console.exe"

Logs go to .scratch/net_smoke/. Exit code 0 = pass.
#>
param(
	[string]$Godot = $(if ($env:GODOT) { $env:GODOT } else { "godot" }),
	[int]$Port = 24690,
	[int]$TimeoutSec = 90
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$logs = Join-Path $root ".scratch/net_smoke"
New-Item -ItemType Directory -Force $logs | Out-Null

# A fresh checkout has no .godot/ class cache yet; class_name scripts need it.
& $Godot --headless --path $root --import 2>&1 | Out-Null

function Start-Godot([string]$name, [string[]]$userArgs) {
	$all = @("--headless", "--path", "`"$root`"", "--") + $userArgs
	$p = Start-Process -FilePath $Godot -ArgumentList $all -PassThru -NoNewWindow `
		-RedirectStandardOutput (Join-Path $logs "$name.out.log") `
		-RedirectStandardError (Join-Path $logs "$name.err.log")
	$null = $p.Handle  # keeps ExitCode readable after exit
	return $p
}

$clientNames = @("client_quit", "client_drop", "client_stop", "client_offroad")
$peers = $clientNames.Count
$server = Start-Godot "server" @("--server", "--port=$Port", "--autotest-peers=$peers", "--autotest-timeout=$TimeoutSec")
Start-Sleep -Seconds 2
$clients = @()
foreach ($name in $clientNames) {
	$exit = $name.Substring("client_".Length)
	$clients += Start-Godot $name @("--connect=127.0.0.1:$Port", "--autotest", "--autotest-peers=$peers", "--autotest-exit=$exit", "--autotest-doomed=2", "--autotest-timeout=$TimeoutSec")
}

$failures = @()
if (-not $server.WaitForExit(($TimeoutSec + 15) * 1000)) {
	$server.Kill()
	$failures += "server did not exit within $($TimeoutSec + 15)s"
} elseif ($server.ExitCode -ne 0) {
	$failures += "server exited with code $($server.ExitCode)"
}
foreach ($c in $clients) {
	if (-not $c.WaitForExit(10000)) { $c.Kill() }
}

$serverLog = Get-Content (Join-Path $logs "server.out.log") -Raw
foreach ($expected in @("SMOKE server PASS", "reason=QUIT", "reason=DISCONNECT", "reason=STOP_TIMEOUT", "reason=OFF_ROAD", "[match] walking", "[match] over")) {
	if ($serverLog -notmatch [regex]::Escape($expected)) { $failures += "server log lacks '$expected'" }
}
foreach ($kind in @("STOP", "OFF_ROAD")) {
	foreach ($level in 1..3) {
		if ($serverLog -notmatch "SMOKE server warned player=\d+ kind=$kind level=$level") { $failures += "server never gave $kind warning $level" }
	}
}
$doomed = @{ "client_stop" = @("STOP_TIMEOUT", "STOP"); "client_offroad" = @("OFF_ROAD", "OFF_ROAD") }
foreach ($name in $doomed.Keys) {
	$log = Get-Content (Join-Path $logs "$name.out.log") -Raw
	$reason, $kind = $doomed[$name]
	if ($log -notmatch "SMOKE client \d+ sees warning kind=$kind level=3") { $failures += "$name never saw its third $kind warning" }
	if ($log -notmatch "SMOKE client \d+ eliminated reason=$reason, spectating") { $failures += "$name was not eliminated for $reason and spectating" }
	if ($log -notmatch "SMOKE client \d+ stayed down after elimination") { $failures += "$name moved after elimination" }
}
foreach ($name in @("client_quit", "client_drop")) {
	$log = Get-Content (Join-Path $logs "$name.out.log") -Raw
	if ($log -match "SMOKE client \d+ eliminated") { $failures += "$name was eliminated by a timer before leaving" }
}
foreach ($name in $clientNames) {
	$log = Get-Content (Join-Path $logs "$name.out.log") -Raw
	if ($log -notmatch "SMOKE client \d+ saw $($peers - 1) other walkers move") { $failures += "$name never saw the other walkers move" }
	if ($log -notmatch "SMOKE client \d+ sees match state WALKING") { $failures += "$name never saw the match start (lobby ready, countdown, walking)" }
	if ($log -notmatch "SMOKE client \d+ sees \d+ vehicles") { $failures += "$name never saw the convoy vehicles" }
	if ($log -notmatch "SMOKE client \d+ saw vehicles move") { $failures += "$name never saw the vehicles move" }
	if ($log -match "SMOKE FAIL client \d+ vehicle") { $failures += "$name had a vehicle too close to a walker" }
}

foreach ($name in @("server") + $clientNames) {
	Write-Host "----- $name -----"
	Get-Content (Join-Path $logs "$name.out.log"), (Join-Path $logs "$name.err.log") | Write-Host
}
if ($failures.Count -gt 0) {
	Write-Host "NET SMOKE FAILED:" -ForegroundColor Red
	$failures | ForEach-Object { Write-Host " - $_" -ForegroundColor Red }
	exit 1
}
Write-Host "NET SMOKE PASSED" -ForegroundColor Green
exit 0
