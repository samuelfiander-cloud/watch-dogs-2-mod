-- Offline test of hud.lua with WD2 engine functions stubbed.
--   luajit mod/tests/test_hud.lua mod/hud/hud.lua
local path = arg[1]
local disp, calls, notes = {}, 0, {}
Globals = { FREEROAM = { IsPlayerInAnyVehicle = 0, IsPlayerAiming = 0, Felony_Combat = 0, Felony_Search = 0, Felony_Arrest = 0,
                         PhotoMode = 0, InSecurityCamera = 0, RestState = 0 } }
DummyFunction = function() end
local cash, action = 1000, {}
function EnableDisplay(e, v) disp[e] = v; calls = calls + 1 end
function GetCash() return cash end
function PlayerIsDoingAction(n) return action[n] and 1 or 0 end
function GetLocalPlayerEntityId() return "player" end
function GetTimeOfDayHour() return 14 end
function GetTimeOfDayMinute() return 5 end
function isScripthookInstalled() return 1 end
ScriptHook = { ShowNotification = function(m) notes[#notes + 1] = (m:gsub("<.->", "")) end }
local function newbox() local b = {}; function b:Start() end; function b:Enable() end; function b:Disable() end; function b:ShutDown() end; return b end
local cbox = { RegisterGlobals = function() end, RegisterBox = function() end, CreateBox = function() return newbox() end }
dofile(path)
local G = setmetatable({}, { __index = export }); G:Create(cbox); G:Init(cbox); G:In()
local F = Globals.FREEROAM
local function run(seconds) for i = 1, math.floor(seconds * 10 + 0.5) do G[0].TimeElapsed(G[0]) end end
local function key(s) G[1].eventSignal = s; G[1].InputReceived(G[1]) end

-- calm on foot: clean screen
run(0.2)
assert(disp.Minimap == 0 and disp.Marker == 0 and disp.Reticle == 0 and disp.Consommable == 0 and disp.DistrictMonitoring == 0)
-- driving: minimap + markers, still no crosshair
F.IsPlayerInAnyVehicle = 1; run(0.2)
assert(disp.Minimap == 1 and disp.Marker == 1 and disp.Reticle == 0)
F.IsPlayerInAnyVehicle = 0; run(0.2); assert(disp.Minimap == 0)
-- aiming: crosshair + minimap, lingers 6 s after
F.IsPlayerAiming = 1; run(0.2); assert(disp.Reticle == 1 and disp.Minimap == 1 and disp.Consommable == 1)
F.IsPlayerAiming = 0; run(0.2); assert(disp.Reticle == 0 and disp.Minimap == 1, "minimap should linger")
run(6.5); assert(disp.Minimap == 0, "linger should end")
-- wanted: minimap on
F.Felony_Search = 1; run(0.2); assert(disp.Minimap == 1); F.Felony_Search = 0; run(7)
F.CCTV_Identified = 50; run(0.2); assert(disp.Minimap == 1); F.CCTV_Identified = 0; run(7); assert(disp.Minimap == 0)
-- quick look: everything for 8 s + info card
key("hud_peek"); run(0.2)
assert(disp.Minimap == 1 and disp.DistrictMonitoring == 1 and notes[#notes]:find("%$1,000") and notes[#notes]:find("14:05"), notes[#notes])
run(8.5); assert(disp.Minimap == 0)
-- cash popups
cash = 2250; run(0.6); assert(notes[#notes]:find("%+%$1,250"), notes[#notes])
cash = 2250 - 30000; run(0.6); assert(notes[#notes]:find("%-%$30,000"), notes[#notes])
-- photo mode: hands off, then re-applied afterwards
F.PhotoMode = 1; disp.Minimap = 1; local c = calls; run(1); assert(calls == c, "must not touch HUD during photo mode")
F.PhotoMode = 0; run(0.2); assert(disp.Minimap == 0, "re-applied after photo mode")
-- a WD2E feature turning the minimap back on gets corrected within ~3 s
disp.Minimap = 1; run(3.1); assert(disp.Minimap == 0)
-- toggle off restores everything
key("hud_toggle"); run(0.2)
for _, e in ipairs({ "Minimap", "Marker", "Reticle", "Consommable", "DistrictMonitoring" }) do assert(disp[e] == 1, e) end
key("hud_toggle"); run(0.2); assert(disp.Minimap == 0)
-- settings: always-on minimap
F.HUD_MinimapOnFoot = 1; run(0.2); assert(disp.Minimap == 1 and disp.Marker == 1)
assert(table.concat(notes, "|"):find("add%-ons loaded"), "welcome message")
-- WD2E's strict Scripthook check says no, but Scripthook is loaded: popups still show
isScripthookInstalled = function() return 0 end
local n = #notes; cash = cash + 500; run(0.6); assert(#notes > n and notes[#notes]:find("%+%$500"), notes[#notes])
io.write("ALL HUD TESTS PASSED\n")
