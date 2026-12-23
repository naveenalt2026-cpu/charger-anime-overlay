@echo off
setlocal
set "ROOT=%~dp0"
if exist "%ROOT%Launch Charger Overlay.vbs" (
    start "" /b wscript.exe "%ROOT%Launch Charger Overlay.vbs" %*
) else (
    start "" /b powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%ROOT%app\ChargerOverlayApp.ps1" %*
)
exit /b 0
