-- Offline test of menu.lua with WD2 engine functions stubbed.
--   luajit mod/tests/test_menu.lua mod/menu/menu.lua
local path = arg[1]
local notes, maps, rewards, saves, vanished = {}, {}, {}, 0, 0
local followers, cash = 0, 0
local invincible = false
Globals = { FREEROAM = { Felony_Combat = 0, Felony_Search = 0, Felony_Arrest = 0,
  Trainer_InfiniteAmmo = false, Trainer_NoRecoil = false, Trainer_InfiniteBattery = false, Trainer_DroneCooldown = false } }
local F = Globals.FREEROAM
DummyFunction = function() end
function GetLocalPlayerEntityId() return "player" end
function isScripthookInstalled() return 1 end
ScriptHook = { ShowNotification = function(m) notes[#notes + 1] = m end }
function PushPlayerActionMap(n) maps[n] = true end
function PopPlayerActionMap(n) maps[n] = nil end
function GetFollowers() return followers end
function SaveTheGame() saves = saves + 1 end
function FelonyForceVanishAll() vanished = vanished + 1; F.Felony_Combat = 0 end
function ExecuteReward_V2(e, item) rewards[item] = (rewards[item] or 0) + 1
  if item == "Items.9223372077818398534" then followers = followers + 10000 end
  if item == "Items.9223372048779332320" then cash = cash + 10000 end end
local health = { SetInvincible = function(b) assert(b.Pawn == "player"); invincible = true end,
                 UnsetInvincible = function(b) invincible = false end }
Boxes = { ["health"] = health }
function PathID(p) assert(p == "Domino/System/PawnHealthController.lua"); return "health" end
local housesAll = 0
HousesGiveAll = function() housesAll = housesAll + 1 end
local function newbox() local b = {}; function b:Start() end; function b:Enable() end; function b:Disable() end; function b:ShutDown() end; return b end
local cbox = { RegisterGlobals = function() end, RegisterBox = function() end, CreateBox = function() return newbox() end }
print = function() end
dofile(path)
local G = setmetatable({}, { __index = export }); G:Create(cbox); G:Init(cbox); G:In()
local clock = 0
os = { clock = function() return clock end }
local function key(s) clock = clock + 1; G[1].eventSignal = s; G[1].InputReceived(G[1]) end
local function tick(n) for i = 1, n do G[0].TimeElapsed(G[0]) end end
local function last() return notes[#notes] or "" end
local function go(label) -- move selection to an item and select it
  for i, it in ipairs(G.Items) do if it.label:find(label, 1, true) then
    while G.Sel ~= i do key("menu_down") end
    key("menu_select"); return end end
  error("no item " .. label)
end

-- closed: navigation does nothing
key("menu_down"); assert(G.Sel == 1 and #notes == 0)
-- open
key("menu_toggle"); assert(G.Open and maps.addon_menu and last():find("MOD MENU") and last():find(">  God mode"), last())
-- duplicate key event from two key maps in the same instant counts once
G[1].eventSignal = "menu_down"; G[1].InputReceived(G[1]); G[1].InputReceived(G[1]); assert(G.Sel == 2, "dedupe")
key("menu_up"); assert(G.Sel == 1)
key("menu_up"); assert(G.Sel == #G.Items, "wraps around")
-- god mode on/off, re-applied over time
go("God mode"); assert(invincible and G.GodMode and last():find("God mode:  ON"), last())
invincible = false; tick(12); assert(invincible, "god mode re-applied")
go("God mode"); assert(not invincible and not G.GodMode)
-- WD2E trainer flags
go("Infinite ammo"); assert(F.Trainer_InfiniteAmmo == true)
go("No recoil"); assert(F.Trainer_NoRecoil == true)
go("Infinite drone"); assert(F.Trainer_InfiniteBattery == true)
go("No drone cooldown"); assert(F.Trainer_DroneCooldown == true)
go("Infinite ammo"); assert(F.Trainer_InfiniteAmmo == false)
-- never wanted
go("Never wanted"); F.Felony_Combat = 1; tick(1); assert(vanished == 1 and F.Felony_Combat == 0)
-- clear heat
F.CCTV_Identified = 200; go("Clear police heat")
assert(F.CCTV_Identified == 0 and F.CCTV_ClearNow == 1 and F.Raid_ClearNow == 1 and vanished == 2)
-- money and followers trickle in
go("+$100,000"); tick(20); assert(cash == 100000, "cash " .. cash)
go("+100,000 followers"); tick(5); assert(followers == 100000, "followers " .. followers)
-- max level runs until max, then saves
go("Max level"); assert(G.MaxLevelRun)
tick(2000)
assert(not G.MaxLevelRun and followers >= 37682800 and saves == 1, "max level " .. followers)
assert(notes[#notes]:find("MAX LEVEL") or table.concat(notes, "|"):find("MAX LEVEL"))
-- already max
go("Max level"); assert(not G.MaxLevelRun and last():find("Already at max") or table.concat(notes,"|"):find("Already at max"))
-- safety stop if followers don't increase
followers = 0; ExecuteReward_V2 = function() end
go("Max level"); tick(40); assert(not G.MaxLevelRun, "should stop when followers don't rise")
-- houses
go("Own every house"); assert(housesAll == 1)
-- close
go("Close menu"); assert(not G.Open and not maps.addon_menu)
key("menu_toggle"); key("menu_back"); assert(not G.Open)
-- startup 'loaded' message appears after a couple of seconds
local G2 = setmetatable({}, { __index = export }); G2:Create(cbox); G2:Init(cbox); G2:In()
G2[0].TimeElapsed(G2[0]); for i = 1, 10 do G2[0].TimeElapsed(G2[0]) end
assert(table.concat(notes, "|"):find("add%-ons loaded"), "welcome message")
-- WD2E's strict check says Scripthook is missing, but it IS loaded: menu still shows
isScripthookInstalled = function() return 0 end
local before = #notes; key("menu_toggle"); assert(#notes > before and last():find("MOD MENU"), "menu must show without WD2E detection")
key("menu_toggle")
-- Scripthook really missing: falls back to the game's own text drawing
local drawn = nil; DrawTextToScreen = function(t) drawn = t end
local sh = ScriptHook; ScriptHook = nil
key("menu_toggle"); assert(drawn and drawn:find("MOD MENU") and not drawn:find("<font"), "fallback text: " .. tostring(drawn))
ScriptHook = sh; key("menu_toggle")
io.write("ALL MENU TESTS PASSED\n")
