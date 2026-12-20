# GameRefCapture

Portable, zero-dependency Windows **Smart Auto Game Reference & QA Capture** mini-app.
Designed for capturing gameplay/UI/lighting references from games you own (e.g. *The Witcher 3*, *Ghost of Tsushima*, Unreal Engine 5 builds) and compiling them into a single compact `2×4` contact sheet (`~90%` fewer AI vision tokens).

## Usage
1. Copy this folder to any Windows laptop.
2. Double-click **`START_GameRef.bat`**.
3. Controls (global safe hotkeys — no conflict with Steam/Windows/UE):
   - **`Ctrl + Alt + R`** — Start / Pause Smart Auto Capture
   - **`Ctrl + Alt + S`** — Manual Snapshot right now
   - **`Ctrl + Alt + F`** — Finish, build `contact_sheet.png`, and open folder

## Output
Saves automatically under `./captures/<SessionName>/` right next to the app:
- `auto_01_*.png`, `snap_02_*.png`, ...
- `contact_sheet.png` (2×4 grid, bottom-left labels so top-left HUD stays clear)
- `session_meta.json`

> Strictly captures screen pixels for visual/design reference only. Does not inject into games or extract assets.
