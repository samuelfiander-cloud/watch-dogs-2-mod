# Watch Dogs 2 Mod

Personal add-ons built on top of **Watch Dogs 2 Extended** by HeySlickThatsMe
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

## Add-on: Buyable houses

WD2E's **Smart House**, **Thruss Penthouse** and **CEO House** (Human Conditions DLC) interiors are
locked until you buy them. A house goes on sale after its story mission; walk up to it to see the price.

| | Keyboard | Gamepad |
|---|---|---|
| Buy / set spawn point | tap H at the house | LB + D-pad Left |
| Travel home | hold H | LB + D-pad Right |

Money is taken with WD2E's own "Remove Cash" reward ($30,000 each), so prices go in $30,000 steps.
Ownership and spawn points are saved to `WD2_Houses.txt` next to `WD2E_Config.txt`
(shared by all save slots; delete it to reset).

```lua
Globals.FREEROAM.Houses_Enabled = 1
Globals.FREEROAM.Houses_Price_SmartHouse = 150000
Globals.FREEROAM.Houses_Price_ThrussPenthouse = 240000
Globals.FREEROAM.Houses_Price_CEOHouse = 300000
```

### Police raids
If CCTV has identified you and you own a house, police watch your home: travel home is blocked (also
during any police chase), and arriving at an owned house starts a `Raid_Delay` second stakeout
warning before a chase at `Raid_HeatLevel`. They keep watching `Raid_StakeoutLinger` seconds after
identification ends.

```lua
Globals.FREEROAM.Raid_Enabled = 1
Globals.FREEROAM.Raid_Delay = 12
Globals.FREEROAM.Raid_StakeoutLinger = 120
Globals.FREEROAM.Raid_HeatLevel = 3
Globals.FREEROAM.Raid_Cooldown = 120
```

## Add-on: CCTV police (needs Nomad Scripthook)

Security cameras that see you kill a civilian, down/kill a cop or assault someone send the
footage to SFPD after `CCTV_UploadTime` seconds; destroy the camera first to stop it. Police are
then dispatched to the scene: if you're within `CCTV_FindRadius` when they arrive they chase you,
otherwise they patrol `CCTV_PatrolRadius` for a while and forget. Unmasked crimes identify you
(`CCTV_IdentifiedTime`), and while identified any camera that sees your face calls the police.
Masked crimes report a masked suspect; being seen unmasked near the scene identifies you.

Cameras are found by entity name (`CCTV_CameraNames`) and see you inside a view cone
(`CCTV_ViewCone`); there is no wall/line-of-sight check. **Insert + C** shows a debug readout.

```lua
Globals.FREEROAM.CCTV_Enabled = 1
Globals.FREEROAM.CCTV_CameraRange = 35
Globals.FREEROAM.CCTV_ViewCone = 140            -- 0 = cameras see all around
Globals.FREEROAM.CCTV_YawOffset = 0
Globals.FREEROAM.CCTV_CameraNames = { "securitycamera", "cctv" }
Globals.FREEROAM.CCTV_UploadTime = 6
Globals.FREEROAM.CCTV_FindRadius = 60
Globals.FREEROAM.CCTV_PatrolRadius = 120
Globals.FREEROAM.CCTV_ResponseMultiplier = 1.0
Globals.FREEROAM.CCTV_IdentifiedTime = 300
Globals.FREEROAM.CCTV_LinkRadius = 150
Globals.FREEROAM.CCTV_SightingCooldown = 90
Globals.FREEROAM.CCTV_AutoMaskCounts = 1        -- WD2E "automatic" mask counts as masked during crimes
Globals.FREEROAM.CCTV_InMissions = 0
```

## Add-on: GTA style HUD

Controls when WD2's HUD pieces appear (the artwork itself can't be changed from scripts):
minimap and markers only when driving, aiming, fighting or wanted (lingers `HUD_CombatLinger` s),
crosshair only while aiming, gadget widget and district banner hidden, GTA-style cash popups.
**Tap Z** (LB + D-pad Down) for a quick look with a cash / time / wanted card; **hold Z** toggles the mode.
It steps aside during WD2E photo mode, security cameras, resting and respraying.

```lua
Globals.FREEROAM.HUD_Enabled = 1
Globals.FREEROAM.HUD_MinimapOnFoot = 0   -- 1 = always show minimap
Globals.FREEROAM.HUD_Markers = 2         -- 0 never, 1 always, 2 with minimap
Globals.FREEROAM.HUD_ReticleOnlyAiming = 1
Globals.FREEROAM.HUD_HideGadgets = 1
Globals.FREEROAM.HUD_HidePopups = 1
Globals.FREEROAM.HUD_CashPopups = 1
Globals.FREEROAM.HUD_PeekTime = 8
Globals.FREEROAM.HUD_CombatLinger = 6
```

## Add-on: Mod menu

**F7** (LB + D-pad Up) opens a Scripthook-notification menu; arrows / D-pad to move, Enter / A to select,
Backspace / B to close. Items: god mode (`PawnHealthController` SetInvincible, re-applied every 3 s),
WD2E's trainer flags (infinite ammo, no recoil, infinite battery, no drone cooldown), never wanted,
clear heat (felony + CCTV + stakeout), +$100k, +100k followers, max level (10k-follower rewards until
WD2E's max of 37,682,800, which gives research points for every skill; stops itself if followers stop
rising), and own every house.

## Log file

All add-ons write `WD2_Addons_log.txt` next to `WD2E_Config.txt`: start-up info (Scripthook detected or not),
each add-on's "ready" line, every on-screen message, and any error with the reason.

### Rebuilding
```
python mod/build.py patch3_original.fat patch3_original.dat build
```
Checks (need Python + `pip install lupa`, or any LuaJIT):
```
python mod/tests/verify_build.py patch3_original.fat patch3_original.dat build
luajit mod/tests/test_houses.lua mod/houses/houses.lua   # run from an empty folder
luajit mod/tests/test_cctv.lua mod/cctv/cctv.lua
luajit mod/tests/test_hud.lua mod/hud/hud.lua
```
