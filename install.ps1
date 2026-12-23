<#
.SYNOPSIS
    BeyondZenith Charger Overlay — Zero-Warning 1-Line Quick Installer for Windows 10/11.
.DESCRIPTION
    Usage:
      irm https://naveenalt2026-cpu.github.io/install-charger.ps1 | iex
#>

$ErrorActionPreference = "Stop"

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
} catch { }

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$DownloadUrl = "https://github.com/naveenalt2026-cpu/charger-anime-overlay/releases/latest/download/BeyondZenith-Charger-Overlay.zip"
$InstallDir  = Join-Path $env:LOCALAPPDATA "BeyondZenith\ChargerOverlay"
$TempZip     = Join-Path $env:TEMP ("BeyondZenith-Charger-Overlay-" + [Guid]::NewGuid().ToString("N") + ".zip")

Write-Host ""
Write-Host "  BeyondZenith Charger Overlay — Quick Installer" -ForegroundColor Cyan
Write-Host "  ----------------------------------------------" -ForegroundColor DarkGray
Write-Host ""

function Download-WithProgress([string]$Url, [string]$OutFile) {
    $req = [System.Net.HttpWebRequest]::Create($Url)
    $req.AllowAutoRedirect = $true
    $req.UserAgent = "BeyondZenith-Installer/1.1"
    $req.Timeout = 30000
    $req.ReadWriteTimeout = 30000

    $resp = $req.GetResponse()
    try {
        $totalBytes = $resp.ContentLength
        $stream = $resp.GetResponseStream()
        try {
            $fs = [System.IO.File]::Create($OutFile)
            try {
                $buffer = New-Object byte[] 262144
                $downloaded = [int64]0
                $sw = [System.Diagnostics.Stopwatch]::StartNew()
                $lastDraw = -200

                while (($read = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                    $fs.Write($buffer, 0, $read)
                    $downloaded += $read
                    $elapsedMs = $sw.ElapsedMilliseconds

                    if (($elapsedMs - $lastDraw) -ge 150) {
                        $lastDraw = $elapsedMs
                        $dlMb = $downloaded / 1MB
                        $speed = if ($elapsedMs -gt 0) { $dlMb / ($elapsedMs / 1000.0) } else { 0 }

                        if ($totalBytes -gt 0) {
                            $pct = [math]::Min(100, [int](($downloaded * 100.0) / $totalBytes))
                            $totMb = $totalBytes / 1MB
                            $filled = [int]([math]::Round(($pct / 100.0) * 20))
                            $bar = ("#" * $filled) + ("-" * (20 - $filled))
                            $line = ("      [{0}] {1,3}%   {2,6:F1} / {3:F1} MB   ({4:F1} MB/s)   " -f $bar, $pct, $dlMb, $totMb, $speed)
                        } else {
                            $line = ("      Downloaded {0:F1} MB   ({1:F1} MB/s)   " -f $dlMb, $speed)
                        }
                        Write-Host ("`r" + $line) -NoNewline -ForegroundColor Gray
                    }
                }

                $finalMb = $downloaded / 1MB
                $finalSec = [math]::Max(0.1, $sw.Elapsed.TotalSeconds)
                $avgSpeed = $finalMb / $finalSec
                $finalBar = "#" * 20
                Write-Host ("`r      [{0}] 100%   {1,6:F1} / {2:F1} MB   ({3:F1} MB/s)   " -f $finalBar, $finalMb, $finalMb, $avgSpeed) -ForegroundColor Green
            } finally {
                $fs.Dispose()
            }
        } finally {
            $stream.Dispose()
        }
    } finally {
        $resp.Dispose()
    }
}

try {
    Write-Host "[1/4] Downloading latest release..." -ForegroundColor White
    Download-WithProgress -Url $DownloadUrl -OutFile $TempZip

    Write-Host "[2/4] Extracting to $InstallDir..." -ForegroundColor White

    # Stop any running instance so files can be safely updated
    $procs = Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object {
            $_.ProcessId -ne $PID -and
            ($_.CommandLine -match 'ChargerOverlayApp\.ps1' -or $_.CommandLine -match 'charger-listener\.ps1')
        }
    if ($procs) {
        $procs | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Milliseconds 400
    }

    # Preserve existing user config on upgrade
    $existingConfigPath = Join-Path $InstallDir "config.json"
    $savedConfig = $null
    if (Test-Path -LiteralPath $existingConfigPath) {
        try { $savedConfig = Get-Content -LiteralPath $existingConfigPath -Raw } catch { }
    }

    New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null

    $zip = [System.IO.Compression.ZipFile]::OpenRead($TempZip)
    try {
        foreach ($entry in $zip.Entries) {
            if ([string]::IsNullOrEmpty($entry.Name)) { continue }
            $rel = $entry.FullName -replace "^BeyondZenith-Charger-Overlay/", ""
            if ([string]::IsNullOrWhiteSpace($rel)) { continue }
            $destPath = Join-Path $InstallDir ($rel -replace "/", "\")
            $destParent = Split-Path -Parent $destPath
            if (-not (Test-Path -LiteralPath $destParent)) {
                New-Item -ItemType Directory -Force -Path $destParent | Out-Null
            }
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $destPath, $true)
        }
    } finally {
        $zip.Dispose()
    }

    if ($null -ne $savedConfig) {
        Set-Content -LiteralPath $existingConfigPath -Value $savedConfig -Encoding UTF8
    }

    Write-Host "[3/4] Creating Desktop & Start Menu shortcuts..." -ForegroundColor White
    $vbsPath = Join-Path $InstallDir "Launch Charger Overlay.vbs"
    $icoPath = Join-Path $InstallDir "app\beyondzenith.ico"
    $wsh = New-Object -ComObject WScript.Shell

    $shortcutTargets = @(
        (Join-Path ([Environment]::GetFolderPath("Desktop")) "BeyondZenith Charger Overlay.lnk"),
        (Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\BeyondZenith Charger Overlay.lnk")
    )
    foreach ($lnkPath in $shortcutTargets) {
        $sc = $wsh.CreateShortcut($lnkPath)
        $sc.TargetPath = "wscript.exe"
        $sc.Arguments = "`"$vbsPath`""
        $sc.WorkingDirectory = $InstallDir
        $sc.Description = "BeyondZenith Charger Overlay — Anime power-up on charger plug-in"
        if (Test-Path -LiteralPath $icoPath) {
            $sc.IconLocation = "$icoPath,0"
        }
        $sc.Save()
    }

    Write-Host "[4/4] Launching BeyondZenith Charger Overlay..." -ForegroundColor White
    Start-Process -FilePath "wscript.exe" -ArgumentList "`"$vbsPath`"" -WorkingDirectory $InstallDir

    Write-Host ""
    Write-Host "  Done! Installed to: $InstallDir" -ForegroundColor Green
    Write-Host "  Shortcuts added to your Desktop and Start Menu. You can close this window." -ForegroundColor Gray
    Write-Host ""
}
catch {
    Write-Host ""
    Write-Host "  Install failed: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "  Manual download: https://github.com/naveenalt2026-cpu/charger-anime-overlay/releases/latest" -ForegroundColor Yellow
    Write-Host ""
}
finally {
    if (Test-Path -LiteralPath $TempZip) {
        Remove-Item -LiteralPath $TempZip -Force -ErrorAction SilentlyContinue
    }
}
