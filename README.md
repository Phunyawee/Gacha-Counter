# Gacha Counter Overlay

A lightweight, always-on-top Windows PowerShell overlay for tracking **Rolls**, **Character/Weapon Pity (90/80)**, **50/50 & Guaranteed status**, and **5-Star Drop Logs** — built specifically for HoYo-style gacha games (Genshin Impact, Honkai: Star Rail, Zenless Zone Zero) and live streaming.

![Gacha Counter Overlay Preview](./preview.png)

---

## Features

- **Banner Mode Switcher:** Toggle between **Character Banner (90 pity)** and **Weapon Banner (80 pity)** with shared `Rolls` and independent pity tracking.
- **HoYo 50/50 & Guaranteed System:** Automatically switches banner status to `GUARANTEED` after `Lost 50/50`, and resets back to `50/50` after `Got Guaranteed 5★`. (Can also be toggled manually.)
- **Accurate 10-Pull Slot Picker:** Press `+10` normally — if a 5-star drops mid-10-pull, pick the exact pull position (`1–10`). Extra pulls automatically carry over to the next pity, and **double/triple 5-stars in the same 10-pull** are supported.
- **Misclick & Double-Stamp Protection:** Stamp buttons auto-lock when active pity is `0`, include a 1-second anti-bounce cooldown, and switch to `2nd 5★` mode when extra slots remain in a `+10`.
- **Used Rolls Per 5★ Tracking:** Tracks starting rolls, rolls spent per 5-star, and remaining rolls, resetting cleanly for the next 5-star.
- **5-Star Drop Log:** Compact single-line `Last 5★` preview on the main overlay, plus a pop-up log window and automatic export to `Gacha5StarLog.txt`.
- **Stream-Friendly Controls:**
  - **Screen Capture Exclusion:** Toggle `SetWindowDisplayAffinity` (`WDA_EXCLUDEFROMCAPTURE`) to hide the overlay from OBS/screen capture (or uncheck to show it on stream).
  - **Opacity Slider:** Adjust overlay transparency from `30%` to `100%`.
  - **Persistent State & Icon:** Saves settings, counters, logs, and copies your chosen wish icon locally (`wish_icon.*`).

---

## Project Structure

```text
Gacha Counter/
├── GachaCounterOverlay.ps1    # Main PowerShell Windows Forms application
├── Run_GachaCounter.bat       # Double-click launcher (hidden console)
├── preview.png                # (Optional) Screenshot for README preview
├── wish_icon.png              # Auto-copied icon when loaded via "Load PNG..."
├── GachaCounterConfig.json    # Auto-generated persistent state & settings
└── Gacha5StarLog.txt          # Auto-generated human-readable 5-star drop log
```

---

## Requirements

- **OS:** Windows 10 (version 2004 or newer recommended for screen-capture exclusion) / Windows 11
- **Runtime:** Windows PowerShell 5.1+ (built into Windows)
- **Game Display Mode:** **Borderless Windowed** or **Windowed** (so the overlay can float above the game without minimizing it)

---

## Quick Start

1. Download or clone this repository into a folder.
2. Double-click **`Run_GachaCounter.bat`** to launch the overlay.
3. Under **INITIAL VALUES**, enter your current `Rolls`, `Character` pity, and `Weapon` pity, then click **`Apply values`**.
4. *(Optional)* Click **`Load PNG...`** to set a custom wish icon, and adjust **`Opacity`** as needed.
5. Uncheck **`Hide this window from supported screen capture`** if you want OBS/viewers to see the overlay on stream.

---

## Usage Flow

1. **Pull first, then stamp:** Click `+1` or `+10` as you wish in-game.
2. **When a 5-Star drops:** Click **`★ Won 50/50`**, **`★ Lost 50/50`**, or **`★ Got Guaranteed 5★`**.
   - If your last pull was `+10`, select the exact drop slot (`1–10`).
   - Remaining pulls from that 10-pull carry over automatically.
3. **Double 5-Star in the same `+10`:** Click the **`2nd 5★`** stamp button and select the second slot (`slot+1` to `10`).
4. **Fix a mistake:** Open **`★ Log`** → **`Delete Selected`**, verify `Status`, and adjust values via **`Apply values`**.

---

## Safety Note

This tool is a standalone local Windows Forms GUI. It does **not** read game memory, inject DLLs, modify game files, intercept network traffic, or send automated inputs/macros.