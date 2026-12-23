# BeyondZenith Charger Overlay

A full-screen, transparent, audio-synced anime power-up overlay for **Windows 10 / 11** whenever you plug in your laptop charger — featuring **Goku (Super Saiyan Blue)** and **Naruto (Rasengan)**.

- **Try the interactive browser demo:** https://naveenalt2026-cpu.github.io/experiments/charger-overlay/
- **Download latest Windows ZIP:** https://github.com/naveenalt2026-cpu/charger-anime-overlay/releases/latest/download/BeyondZenith-Charger-Overlay-v1.0.zip
- **Instagram:** [@beyoundzenith](https://www.instagram.com/beyoundzenith/)

---

## Highlights

- **Zero Dependencies:** Built on native Windows PowerShell 5.1, WPF, Win32 layered windows, and `waveOut` — no Python, Node.js, or installer needed.
- **Zero-Lag Audio-Clock Sync:** Preloads both animations and audio into RAM, keeps your default speaker/Bluetooth endpoint warm via CoreAudio, gates Frame 0 on hardware Sample #0, and drives video directly from the audio hardware clock.
- **Non-Intrusive Full-Screen Overlay:** Click-through (`WS_EX_TRANSPARENT | WS_EX_NOACTIVATE`), always-on-top, DWM-transition-disabled overlay that never steals focus from games or apps.
- **Modern Dark Control Panel + System Tray:** Pick your animation, preview immediately, see live AC/battery status, pause/resume anytime, and toggle **Start with Windows** in one click.
- **Portable:** Works from any extracted folder with zero hardcoded paths.

---

## Download & Use (3 Easy Steps)

1. **Download & Extract**
   Download `BeyondZenith-Charger-Overlay-v1.0.zip` from the [Latest Release](https://github.com/naveenalt2026-cpu/charger-anime-overlay/releases/latest) (do **not** use *Code → Download ZIP*, which omits the media packs). Right-click the ZIP → **Extract All...** to any folder you want to keep.
2. **Launch**
   Double-click **`Launch Charger Overlay.vbs`** (or `Start Charger Overlay.bat` as a fallback). The dark BeyondZenith control panel opens automatically while preloading the HD frames into RAM (~1–2 seconds).
3. **Pick, Preview & Auto-Start**
   - Choose **Goku — Super Saiyan Blue** or **Naruto — Rasengan**.
   - Click **Preview** to trigger the full-screen overlay + sound right away.
   - Toggle **Start with Windows** so it launches silently in your system tray every time you log in.
   - Close (`×`) the window to keep it listening quietly in the system tray — now plug in your charger!

---

## CLI Options (Optional)

```powershell
# Start minimized directly to the system tray (used by Windows auto-start)
powershell -NoProfile -ExecutionPolicy Bypass -STA -File ".\app\ChargerOverlayApp.ps1" --silent

# Play a one-shot preview and exit
powershell -NoProfile -ExecutionPolicy Bypass -STA -File ".\app\ChargerOverlayApp.ps1" --test goku
powershell -NoProfile -ExecutionPolicy Bypass -STA -File ".\app\ChargerOverlayApp.ps1" --test naruto

# Smoke-test compilation, WPF UI, and asset headers
powershell -NoProfile -ExecutionPolicy Bypass -STA -File ".\app\ChargerOverlayApp.ps1" --smoke-test
```

## Windows Security Notice

Because this is a free, unsigned open-source hobby project, Windows may show an *"Open File — Security Warning"* dialog the first time you double-click `Launch Charger Overlay.vbs`. All source code is plain-text and readable inside `app/ChargerOverlayApp.ps1`, `app/install-autostart.ps1`, and `app/uninstall-autostart.ps1`.

## Uninstalling

1. Open the Control Panel (or right-click the tray icon) and turn **Start with Windows** off, then click **Quit App** (or run `app/uninstall-autostart.ps1`).
2. Delete the extracted folder. No registry junk is left behind.

---

*Note: Source repository excludes the large binary media packs (`assets/*.bin`, `assets/*.wav`); download the ready-to-run release ZIP from [Releases](https://github.com/naveenalt2026-cpu/charger-anime-overlay/releases/latest). Fan-made hobby project by [@beyoundzenith](https://www.instagram.com/beyoundzenith/).*
