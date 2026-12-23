param(
    [switch]$KeepRunning,
    [switch]$RemoveShortcuts
)

$ErrorActionPreference = "Stop"

$taskNames = @("BeyondZenithChargerOverlay", "ChargerRasenganSound")

foreach ($name in $taskNames) {
    if (Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $name -Confirm:$false
        Write-Output "Unregistered scheduled task '$name'."
    }
}

if ($RemoveShortcuts) {
    $shortcutPaths = @(
        (Join-Path ([Environment]::GetFolderPath("Desktop")) "BeyondZenith Charger Overlay.lnk"),
        (Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\BeyondZenith Charger Overlay.lnk")
    )
    foreach ($lnk in $shortcutPaths) {
        if (Test-Path -LiteralPath $lnk) {
            Remove-Item -LiteralPath $lnk -Force -ErrorAction SilentlyContinue
            Write-Output "Removed shortcut '$lnk'."
        }
    }
}

if (-not $KeepRunning) {
    $procs = Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" |
        Where-Object {
            $_.ProcessId -ne $PID -and
            ($_.CommandLine -match 'ChargerOverlayApp\.ps1' -or $_.CommandLine -match 'charger-listener\.ps1')
        }

    if ($procs) {
        $procs | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        Write-Output "Stopped background overlay process(es)."
    }
}
