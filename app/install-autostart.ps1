$ErrorActionPreference = "Stop"

$taskName = "BeyondZenithChargerOverlay"
$legacyTaskName = "ChargerRasenganSound"

$rootDir = Split-Path -Parent $PSScriptRoot
$vbsPath = Join-Path $rootDir "Launch Charger Overlay.vbs"

if (-not (Test-Path -LiteralPath $vbsPath)) {
    throw "Launcher not found: $vbsPath"
}

$userId = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name

# Clean up legacy task name if present
if (Get-ScheduledTask -TaskName $legacyTaskName -ErrorAction SilentlyContinue) {
    Unregister-ScheduledTask -TaskName $legacyTaskName -Confirm:$false -ErrorAction SilentlyContinue
}

$action = New-ScheduledTaskAction -Execute "wscript.exe" -Argument "`"$vbsPath`" --silent"
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $userId
$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -MultipleInstances IgnoreNew
$principal = New-ScheduledTaskPrincipal -UserId $userId -LogonType Interactive -RunLevel Limited

Register-ScheduledTask `
    -TaskName $taskName `
    -Action $action `
    -Trigger $trigger `
    -Settings $settings `
    -Principal $principal `
    -Description "Starts BeyondZenith Charger Overlay silently in the system tray when logging into Windows." `
    -Force | Out-Null

Write-Output "Scheduled task '$taskName' registered for '$userId'."
