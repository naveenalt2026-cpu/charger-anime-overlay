# BeyondZenith Charger Overlay

A full-screen, transparent, audio-synced anime power-up overlay for **Windows 10 / 11** whenever you plug in your laptop charger — featuring **Goku (Super Saiyan Blue)** and **Naruto (Rasengan)**.

- **Try the interactive browser demo:** https://naveenalt2026-cpu.github.io/experiments/charger-overlay/
- **Latest Release ZIP:** https://github.com/naveenalt2026-cpu/charger-anime-overlay/releases/latest/download/BeyondZenith-Charger-Overlay.zip
- **Instagram:** [@beyoundzenith](https://www.instagram.com/beyoundzenith/)

---

## Option 1: Quick Install (Recommended — Zero Security Warning)

Open **Windows PowerShell** (`Win + R` → type `powershell` → Enter) or **Windows Terminal**, paste this command, and hit Enter:

```powershell
irm https://naveenalt2026-cpu.github.io/install-charger.ps1 | iex
```

The installer shows a live download progress bar (`%`, `MB`, and `MB/s`), extracts to `%LOCALAPPDATA%\BeyondZenith\ChargerOverlay`, creates custom-icon **Desktop** and **Start Menu** shortcuts, and launches the Control Panel automatically — with **no Windows security warning**.

## Option 2: Manual ZIP Download

1. Download **`BeyondZenith-Charger-Overlay.zip`** from the [Latest Release](https://github.com/naveenalt2026-cpu/charger-anime-overlay/releases/latest) (do **not** use *Code → Download ZIP*, which omits the media packs).
2. **Tip to skip the Windows warning:** Right-click the ZIP → **Properties** → check **Unblock** → **Apply** → **OK**.
3. Right-click the ZIP → **Extract All...** into any folder you want to keep.
4. Double-click **`Launch Charger Overlay.vbs`** (or `Start Charger Overlay.bat`).

---

## What's New in v1.1.0

- **Clearer Global Settings UI:** `Charger Plug-In Trigger` (Active / Paused) and `Start with Windows` now live inside a dedicated full-width **Global Settings** card so they clearly apply to whichever mode you select.
- **Helpful Hover Tooltips:** Hover over any mode card, Preview button, toggle, or action button for a styled dark tooltip explaining exactly what it does.
- **Custom App Icon:** Added `app/beyondzenith.ico` for crisp Desktop, Start Menu, and System Tray icons.
- **1-Line Streaming Installer:** `install.ps1` / `install-charger.ps1` with live download progress (`%`, `MB`, `MB/s`), automatic shortcut creation, and clean upgrade support (preserves your saved `config.json`).

---

## Uninstalling

1. Open the Control Panel (or right-click the system tray icon) and click **Uninstall** — this removes the Windows startup task and Desktop/Start Menu shortcuts and exits.
2. Delete `%LOCALAPPDATA%\BeyondZenith\ChargerOverlay` (or wherever you extracted the ZIP).

---

*Fan-made hobby project by [@beyoundzenith](https://www.instagram.com/beyoundzenith/).*
