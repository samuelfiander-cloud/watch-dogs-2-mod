# Watch Dogs 2 Mod

Personal add-on built on top of **Watch Dogs 2 Extended** by HeySlickThatsMe
(https://www.nexusmods.com/watchdogs2/mods/82). For personal use only.

Source mod files (`patch3.fat` / `patch3.dat`) are attached to the `v1` release.

## Tools

`tools/wd2fat.py` — unpack/repack Watch Dogs 2 `.fat`/`.dat` archives (Python 3, no dependencies).

```
python tools/wd2fat.py unpack patch3.fat patch3.dat wd2e tools/known_names.txt
python tools/wd2fat.py pack   wd2e patch3.fat patch3.dat
```

Verified: unpack → pack reproduces the original WD2 Extended `patch3` byte-for-byte.
`tools/known_names.txt` holds 538 recovered file paths; other files keep their hash names under `__unknown/`.

Format reference: [Gibbed.Disrupt](https://github.com/gibbed/Gibbed.Disrupt) (zlib license).

## Add-on: Underwater swimming (experimental)

Press **B** (or hold **R3**) while swimming to dive. While diving the script takes over Marcus:
physics off, free 3D movement, a chase camera, a screen filter and a breath timer.

| | Keyboard | Gamepad |
|---|---|---|
| Dive / surface | B | hold R3 |
| Swim | W A S D | left stick |
| Steer | mouse | right stick |
| Up / down | Space / C or Left Ctrl | RB / LB |
| Fast | hold Left Shift | hold L3 |

Install: see `build/INSTALL.txt`.

### Settings
Add any of these lines to `WD2E_Config.txt` to change them (defaults shown):

```lua
Globals.FREEROAM.Underwater_Enabled = 1
Globals.FREEROAM.Underwater_Speed = 0.06          -- metres per frame
Globals.FREEROAM.Underwater_FastMultiplier = 2.2
Globals.FREEROAM.Underwater_VerticalSpeed = 0.05
Globals.FREEROAM.Underwater_MaxDepth = 40         -- metres below where you dived
Globals.FREEROAM.Underwater_Breath = 45           -- seconds, 0 = unlimited
Globals.FREEROAM.Underwater_MouseSensitivity = 0.75
Globals.FREEROAM.Underwater_PadSensitivity = 2.5
Globals.FREEROAM.Underwater_InvertPadY = 0
Globals.FREEROAM.Underwater_CameraDistance = 4.0
Globals.FREEROAM.Underwater_CameraHeight = 0.8
Globals.FREEROAM.Underwater_CameraFOV = 70
Globals.FREEROAM.Underwater_BodyTilt = 0          -- try 60 or -60 to lean Marcus while swimming
Globals.FREEROAM.Underwater_Filter = "adrenaline_loop"  -- "" for no filter
Globals.FREEROAM.Underwater_WaterLevel = -9999    -- set to the sea height to block diving on land
Globals.FREEROAM.Underwater_ShowDebug = 1
```

### Limits
WD2 has no underwater animations or underwater physics, so this is a scripted dive:
Marcus keeps his surface-swim pose, there is no seabed collision (only the max depth),
and there is no drowning damage (running out of air pushes you up).

### Rebuilding
```
python mod/build.py patch3_original.fat patch3_original.dat build
```
Offline logic test (stubs the engine): `luajit mod/tests/test_underwater.lua mod/underwater/underwater_swim.lua`
