# Skyframes VR (Beholder) — Astrophotography Mosaic Planner

VR and Desktop astrophotography mosaic planner built with **Godot 4.7 (Forward+ Vulkan)** for **Meta Quest 3** (Quest Link / PCVR OpenXR) and **Windows Desktop 3D**.

---

## Quick Start: How to Launch for Testing

Both `godot.exe` and `godot_console.exe` are installed on `PATH`. Open PowerShell and choose one of the modes below:

### 1. Desktop 3D Testing (No VR Headset Needed)
```powershell
godot.exe --path d:\Code\Skyframes --xr-mode off
```
*Tip: Use `godot_console.exe` instead of `godot.exe` to keep a PowerShell console open with live status and ASTAP logs:*
```powershell
godot_console.exe --path d:\Code\Skyframes --xr-mode off
```

### 2. Meta Quest 3 VR Testing (via Quest Link / PCVR)
Before launching in VR, make sure Quest Link is active:
1. Open the **Meta Quest Link** desktop app on Windows → go to **Settings → General** and verify **OpenXR Runtime** is set to **Active (Oculus / Meta)**.
   - *(Optional, for AR Passthrough)*: Under **Settings → Beta**, enable **Developer Runtime Features** and **Passthrough over Meta Quest Link**.
2. Put on your **Quest 3**, connect via USB-C Link cable or Air Link, and launch **Quest Link** inside the headset so you are viewing the PCVR Link environment (not standalone Quest Home).
3. Launch the app from PowerShell:
   ```powershell
   godot.exe --path d:\Code\Skyframes
   ```
   *(Or use `godot_console.exe --path d:\Code\Skyframes` to watch logs in PowerShell.)*

### 3. Launch from the Godot Editor
```powershell
godot.exe --editor --path d:\Code\Skyframes
```
Press **F5** in the editor to run the main scene (`scenes/main.tscn`).

### 4. Run Automated Test Suites
```powershell
# Headless unit tests (AstroMath, Optics, Catalogs, MosaicSolver, HEALPix, N.I.N.A., ASTAP, i18n, User Isolation)
godot_console.exe --path d:\Code\Skyframes --headless --xr-mode off --script res://tests/run_tests.gd

# Full live Vulkan GPU End-to-End suite (Load card, Profile Gate, Loupe, Earth/Moon Globe, Ground landing, Settings, Multi-user skymaps)
godot_console.exe --path d:\Code\Skyframes --xr-mode off res://tests/gpu_e2e_test.tscn
```

---

## Main Operations Guide

### 1. Startup & Local User Profiles
1. When the app launches, the **Beholder Loading Card** appears in 3D while stars, deep-sky catalogs, and shaders initialize.
2. Next, the **User Profile Picker ("Who is Observing?")** opens automatically:
   - **Select an existing profile**: Click **Enter Observatory** on any profile card.
   - **Create a new profile**: Enter a **User Name** (clicking the field opens the built-in VR keyboard), pick one of the **6 celestial/Beholder emblems** or click **📷 Choose Picture...** to upload a `.png/.jpg/.jpeg/.webp` photo (auto-cropped into a circular portrait), and click **✓ Create & Enter Observatory**.
   - **Language quick-switch**: Click **EN** or **Suomi** in the top-right header right from the login screen.
   - **Edit / Delete**: Click **✎ Edit** or **✕** on any existing profile card.
3. **Switch users anytime**: Click your profile badge in the bottom-right footer bar, or open **`⚙ Settings` → `⇄ Switch / Manage Users`**.
4. **Strict per-user isolation**: Every user's settings, 3rd-party API keys/auth tokens, observation locations, optical presets, saved mosaics, and uploaded photographic sky maps are stored strictly separately under:
   ```text
   %APPDATA%\Godot\app_userdata\Skyframes VR\users\<user_id>\
   ├── avatar.png               # Circular 256×256 profile portrait
   ├── settings.json            # Language, theme, font, modules, audio, display objects
   ├── credentials.json         # Isolated 3rd-party API keys, N.I.N.A. token, Google Drive account
   ├── skymap_tiles/            # Private HEALPix photo sky map (visible ONLY to this user)
   ├── canvas_mosaics.json      # Saved multi-mosaic canvas layers
   ├── observer_locations.json  # Saved observation sites & active site
   ├── optics_presets.json      # Saved cameras, lenses, and reducers
   └── exports/                 # User-specific .skyframes.json & .nina.json exports
   ```

---

### 2. Navigating the Sticky Spatial Main UI
The Main UI floats as a row of **blue spherical icons** framed by top and bottom **Quest-3-style Grab Lines**:
- **Hover** any blue sphere to reveal its name underneath.
- **Click** a sphere to open its vertical container column below; click again (or click `—` on the column header) to minimize it. Multiple open columns spread out side-by-side so all active tools remain visible simultaneously.
- **Move & tilt the whole menu as one unit**: Grab the **Top or Bottom Grab Line** (or hold-drag any orb). In VR, while holding with the **Right Controller**, use the **Left Thumbstick** to adjust menu **pitch and yaw** and the **Right Thumbstick Y** to push/pull distance.

| Icon | Module | Main Purpose |
| :--- | :--- | :--- |
| **⊞** | **Mosaic Planner** | Optical train presets (Save/Edit/Remove), mosaic sizing, projections, overlap, PA & individual frame editing |
| **★** | **Target Catalog** | Search & filter 15,598 stars and 1,427 DSOs (type, constellation, magnitude, size) + Slew & Center |
| **▤** | **Sky Layers** | Save multiple mosaics onto the sky canvas with colors/notes, toggle visibility/lock, import/export JSON |
| **◎** | **ASTAP Map** | Plate-solve your finished astrophotography images locally with ASTAP and project them onto your private sky map |
| **⊕** | **Horizon & VR** | Observation site picker, 3D Earth & Moon Globes, Ground Transparency, UTC Date/Time Calendar, Passthrough & display toggles |
| **⚙** | **Settings** | Active profile switcher, Display Language (`English` / `Suomi`), Color Schemes, Fonts, Optional Modules, Audio & 3rd-Party APIs |
| **⌖** | **Framing Loupe** | Rightmost `2×`-wide square magnified viewport (`1×–6×`) with direct skymap drag for sub-arcminute mosaic positioning |
| **⌨** | **Keyboard** | Manually open/close the pop-up VR QWERTY keyboard or numeric keypad |
| **✕** | **Exit App** | Saves all active user data cleanly and exits the application |

---

### 3. Configuring Optics & Planning a Mosaic (`⊞ Mosaic Planner`)
1. **Optical Train**: Choose from pre-loaded cameras/lenses/reducers (default: *Fujifilm X-T3 + Canon EF 300mm f/2.8 + Viltrox 0.71×* = `213 mm`, `f/1.99`, `6.31° × 4.19°`) or edit dimensions/focal length/factor and click **+ Save**, **Update**, or **Remove** to persist your own gear.
2. **Positioning on the Sky**:
   - **Click any star/DSO or empty sky** to center the active mosaic there.
   - Toggle **Paint Rectangle on Sky** (or press **`P`** on Desktop) and drag directly across the celestial sphere to auto-fit a mosaic grid.
3. **Sizing Modes & Projections**:
   - Modes: *Painted Region*, *Angular Area (`W° × H°`)*, *Manual Grid (`Cols × Rows`)*, *Northern/Southern Hemisphere*, *Local Visible Hemisphere*, or *Full Sky (`360° × 180°`)*.
   - Projections: *Gnomonic*, *Rotated Spherical Bands*, *Azimuthal Equidistant*, or *Spherical Rings*.
   - Overlap: Switch between **Percent (`%`)** and **Pixels (`px`)** with Min / Target / Max controls.
4. **Individual Panel Edits**: Select any panel (`R1_C1`, etc.) in the *Individual Panel Editor* to fine-tune its individual RA, Dec, PA, or toggle it on/off.

---

### 4. Precision Positioning with the Framing Loupe (`⌖ Framing Loupe`)
1. Click the rightmost **`⌖`** orb (or press **`L`** on Desktop / **`A/X`** in VR) to open the `2×`-wide square **Framing Loupe**.
2. Choose **Aim Mode**: *Active Mosaic Center*, *Selected Panel*, or *Follow Pointer/Aim*, and set zoom (`1.0×`–`6.0×`, or scroll wheel over the Loupe).
3. **Drag the skymap directly inside the Loupe window** (Left-drag on Desktop or Trigger-drag in VR) to nudge the mosaic grid—or the currently selected panel—with sub-arcminute precision.
4. Use the fine-tune bar buttons (`◀ ▲ ▼ ▶`, `↺ -1°`, `↻ +1°`) for micro-steps and exact rotation adjustments.

---

### 5. Saving Layers & Exporting to N.I.N.A. (`▤ Sky Layers`)
- Click **Save to Sky Canvas** to store the current mosaic as a persistent color-coded layer on your sky map (with notes, Show/Hide, Lock/Unlock, Edit, and Slew controls).
- Click **Export .json** (native `.skyframes.json`) or **Export N.I.N.A.** (`.nina.json` compatible with **N.I.N.A. 3.x Advanced Sequencer** `DeepSkyObjectContainer` / `CenterAndRotate`). Files are saved to both your user `exports/` directory and `Documents/Skyframes/`.
- Click **Import .json / N.I.N.A.** to load saved Skyframes or N.I.N.A. sequences back onto the sky dome.

---

### 6. Building Your Private Photographic Sky Map (`◎ ASTAP Map`)
1. Make sure local **ASTAP** is installed (`C:\Program Files\astap\astap_cli.exe` is auto-detected along with installed star databases like `D80`, `G05`, `W08`, or set the path in `◎ ASTAP Map` / `⚙ Settings`).
2. **Choose how to solve**:
   - **Automatic / Hemisphere-Neutral Solve**: Select **Search Sky** (*All-Sky (Both Hemispheres)*, *Around Current Sky View (±35°)*, *Around Mosaic Target (±25°)*, *Northern Hemisphere*, or *Southern Hemisphere*) and click **Import Photo & Solve (ASTAP)**. Leave **FoV Hint = `0.0°` (Auto)** to sweep wide-field, telephoto, and deep-sky scales (works for cropped photos and unknown lenses).
   - **Guided Sky Placement (Recommended for fast ~0.5–3s solving of cropped or tricky images)**: Click **◎ Place & Scale on Sky...** (or **◎ Place Last Photo on Sky** after a failed solve) to project a translucent preview of your photo directly onto the 3D sky dome.
     - **Move**: Left-click/drag on the sky (Desktop) or Right Trigger-drag (VR), or click **Snap to Sky View** / **Snap to Target**.
     - **Scale & Rotate**: Use the **Scale FoV** / **Rotate PA** sliders (or `Shift+Scroll` / `[` `]` / `Q` `E` on Desktop; Right Thumbstick in VR) to roughly match background stars/DSOs, then click **✓ Solve Placed Region (ASTAP)**. ASTAP automatically brackets ±45–80% around your rough scale.
3. Watch live ASTAP output in the log box (cancel anytime). Once solved, the photo is GPU-baked into your private equal-area **HEALPix** tile pyramid (`≤ 2.00"/px`, zero polar pinching) and rendered directly on the celestial dome.
4. Toggle **Show Photo Sky Map** and adjust its **Opacity** slider, or double-click any solved photo in the list to slew directly to it.

---

### 7. Observation Site, 3D Earth & Moon Globes, Date/Time & Passthrough (`⊕ Horizon & VR`)
- **Locations**: Pick from 33 pre-loaded observatories, dark-sky reserves, and remote hosting observatories, or enter custom coordinates and click **Save New / Update / Remove**.
- **Interactive 3D Earth & Moon Globe**:
  - Click **Open Earth Globe** to summon the 4K NASA satellite Earth globe + illuminated NASA LRO Moon globe next to it.
  - Toggle layers in the Horizon column: **Day/Night**, **Light Pollution (Bortle)**, **Live Satellite Clouds**, **NOAA Aurora Oval**, **Observatories**, **Remote Observatories**, **3D Site Info Cards**, and **Moon Globe**.
  - **Hover** over sites to read live 3D Info Cards (elevation, Bortle class, clear nights, Sun/Moon altitude, Open-Meteo cloud cover); **click** anywhere on Earth to set your observation location.
  - **Spin** the globe with Grip / Right-stick (VR) or Right-drag (Desktop).
- **Descend to Observation Site Ground**:
  - Click **Close Earth Globe**—the Earth smoothly expands beneath your feet (`R = 120 m`, oriented with geographic North matching the compass) and locks the sky to the real local horizon at that site.
  - Adjust **Ground Transparency (`0–100%`)** in the Horizon column to fade the ground and view stars below the horizon.
- **Arbitrary Date & Time Calendar**: Pick any UTC year, month, day, hour, or minute (or scrub the 24h slider / toggle **Play Sidereal Time**) to inspect the sky, local horizon, Earth day/night terminator, and Moon phase at any past or future date.
- **Map Passthrough (Quest 3 AR)**: Toggle **Map Passthrough** in the bottom footer bar (or Horizon column) and slide **Opacity (`0–100%`)** to blend the celestial map over your real surroundings.

---

### 8. Settings, Languages, Themes & 3rd-Party Connections (`⚙ Settings`)
- **Active User Profile**: View your portrait/name or click **⇄ Switch / Manage Users**.
- **Language**: Switch live between **English** and **Suomi (Finnish)** (extensible by dropping new `<code>.json` files into `data/locales/` or `user://locales/`).
- **Appearance**: Choose from 4 live color schemes (*Deep Space Blue*, *Astronomer Red Night Vision*, *Beholder Brass & Indigo*, *Obsidian Slate*), Font Family (*Sans*, *Serif*, *Monospace*), Text Scale (`85–135%`), Panel Opacity, and Selective HDR Bloom.
- **Optional Modules**: Show or hide individual spatial orbs/modules (*Catalog*, *Sky Layers*, *ASTAP*, *Horizon*, *Loupe*, *Earth/Moon Globe*, *Live Feeds*, *Auto VR Keyboard*).
- **Audio & Displayed Objects**: Configure UI sounds/observatory ambience and star magnitude limits, constellations, equatorial grid, DSO ellipses/labels, and panel coordinates.
- **3rd-Party Connections (Per-User)**: Configure local ASTAP path, N.I.N.A. Advanced API URL & Auth Token, live weather/aurora feeds, Astrometry.net API Key, SIMBAD/CDS, and Google Drive Account & Sync Folder, then click **Test Configured Connections**.

---

## Controls Cheat Sheet

### Meta Quest 3 Touch Controllers (VR)
| Input | Action |
| :--- | :--- |
| **Right Trigger** | Click blue orbs / Click UI widgets / Drag Grab Lines / Select sky target / Drag to paint mosaic (when Paint Mode ON) / Drag skymap inside Framing Loupe |
| **Right or Left Grip** | Grab & move Main UI (while pointing at Grab Lines or orbs) / Spin Earth Globe / Rotate celestial sphere (Equatorial mode) |
| **Left Thumbstick** | **While grabbing Main UI with Right hand**: Tilt UI **Pitch & Yaw** · Otherwise: Smooth seated sky rotation (or spin Earth Globe) |
| **Right Thumbstick Y** | **Pointing at UI**: Scroll hovered column · **While grabbing UI**: Push/pull UI distance · **In sky**: Framing Loupe zoom (`1×–6×`) |
| **Left B / Y** | Hide / Show VR Control Panel |
| **Right B / Y** | Re-center VR Cockpit in front of gaze |
| **A / X** | Toggle Framing Loupe |

### Windows Desktop 3D Mode
| Input | Action |
| :--- | :--- |
| **Right-Drag** (or Arrow Keys) | Look around the celestial sphere (or spin Earth Globe while open) |
| **Mouse Wheel** | Zoom main camera FoV (or zoom Framing Loupe when hovering Loupe viewport) |
| **Left-Click / Drag** | Select DSO or center mosaic · Paint rectangle when Paint Mode ON · Drag skymap inside Loupe · Drag Top/Bottom Grab Lines to move UI |
| **`P`** | Toggle Paint Rectangle Mode |
| **`L`** | Toggle Framing Loupe |
| **`Tab`** | Hide / Show Main UI Panel |

---

## Troubleshooting
- **Black screen or `sync_action_sets` errors when starting in VR**: Your Quest 3 is connected over USB but **Quest Link** is not active yet. Open the Meta Quest Link PC app, confirm Meta/Oculus is set as the active OpenXR Runtime, enter Quest Link inside the headset, and relaunch. To test on Desktop without VR, always pass `--xr-mode off`.
- **ASTAP didn't solve an image**: Verify `C:\Program Files\astap\astap_cli.exe` and an ASTAP star database (e.g., `D50`/`D80`/`G05`) are installed, check the live log box in `◎ ASTAP Map`, and try setting an approximate vertical **FoV Hint (°)** if the image has no EXIF metadata.
- **Resetting local test/user data**: User profiles live in `%APPDATA%\Godot\app_userdata\Skyframes VR\users\`. You can delete individual profiles inside the Startup Profile Picker (`✕`) or inspect/back up that folder directly.
