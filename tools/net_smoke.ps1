<#
.SYNOPSIS
Session smoke check: starts a headless dedicated server and two headless clients, then checks that both
clients join and see each other's walkers move, and that the server reports each leave as an
elimination (one client quits, the other drops) and despawns its walker.

.EXAMPLE
powershell -File tools/net_smoke.ps1 -Godot "C:\Tools\Godot_v4.3-stable_win64_console.exe"

Logs go to .scratch/net_smoke/. Exit code 0 = pass.
#>
param(
	[string]$Godot = $(if ($env:GODOT) { $env:GODOT } else { "godot" }),
	[int]$Port = 24690,
	[int]$TimeoutSec = 60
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

$server = Start-Godot "server" @("--server", "--port=$Port", "--autotest-peers=2", "--autotest-timeout=$TimeoutSec")
Start-Sleep -Seconds 2
$clients = @(
	(Start-Godot "client_quit" @("--connect=127.0.0.1:$Port", "--autotest", "--autotest-peers=2", "--autotest-exit=quit", "--autotest-timeout=$TimeoutSec")),
	(Start-Godot "client_drop" @("--connect=127.0.0.1:$Port", "--autotest", "--autotest-peers=2", "--autotest-exit=drop", "--autotest-timeout=$TimeoutSec"))
)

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
foreach ($expected in @("SMOKE server PASS", "reason=QUIT", "reason=DISCONNECT")) {
	if ($serverLog -notmatch [regex]::Escape($expected)) { $failures += "server log lacks '$expected'" }
}
foreach ($name in @("client_quit", "client_drop")) {
	$log = Get-Content (Join-Path $logs "$name.out.log") -Raw
	if ($log -notmatch "SMOKE client \d+ saw 1 other walkers move") { $failures += "$name never saw the other walker move" }
	if ($log -notmatch "SMOKE client \d+ sees \d+ vehicles") { $failures += "$name never saw the convoy vehicles" }
	if ($log -notmatch "SMOKE client \d+ saw vehicles move") { $failures += "$name never saw the vehicles move" }
	if ($log -match "SMOKE FAIL client \d+ vehicle") { $failures += "$name had a vehicle too close to a walker" }
}

foreach ($name in @("server", "client_quit", "client_drop")) {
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
