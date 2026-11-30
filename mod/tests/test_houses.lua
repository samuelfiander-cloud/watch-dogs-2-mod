-- Offline test of houses.lua with WD2 engine functions stubbed.
-- Run from an empty folder (it writes WD2_Houses.txt there):
--   luajit <repo>/mod/tests/test_houses.lua <repo>/mod/houses/houses.lua
local path = arg[1]
local notes = {}
Globals = { FREEROAM = { Wasted = 0 } }
DummyFunction = function() end
local P = { 0, 0, 0, yaw = 0 }
local cash, rewards, physics, saves, sounds = 100000, 0, 1, 0, 0
local played = {}
function GetLocalPlayerEntityId() return "player" end
function GetEntityPosition(e, a) return P[a + 1] end
function SetEntityPosition(e, x, y, z) P[1], P[2], P[3] = x, y, z end
function GetEntityAngle(e, a) return P.yaw end
function SetEntityAngle(e, p, r, y) P.yaw = y end
function SetPhysicsEnabled(e, v) physics = v end
function RealignCameraBehind() end
function IsMissionPlayed(m) return played[m] and 1 or 0 end
function checkInteriorDLC2(m) return 0 end
function GetCash() return cash end
function ExecuteReward_V2(e, item) assert(item == "Items.12645602516295515460"); rewards = rewards + 1; cash = cash - 30000 end
function SaveTheGame() saves = saves + 1 end
local chases = {}
function FelonyStartChase(t, f, lvl, mode) chases[#chases + 1] = { f = f, lvl = lvl } end
function isScripthookInstalled() return 1 end
ScriptHook = { ShowNotification = function(m) notes[#notes + 1] = (m:gsub("<.->", ""):gsub("%[.-%]", ""):gsub("\n", " ")) end }
print = function() end
local function newbox() local b = {}; function b:Start() self.running = true end; function b:Enable() end
  function b:Disable() end; function b:ShutDown() end; function b:Play() sounds = sounds + 1 end; return b end
local cbox = { RegisterGlobals = function() end, RegisterBox = function() end, CreateBox = function() return newbox() end }
local function last() return notes[#notes] or "" end
local function tick(G) local t = G[0]; t.running = false; t.TimeElapsed(t) end
local function key(G, s) G[2].eventSignal = s; G[2].InputReceived(G[2]) end

os.remove("WD2_Houses.txt")
dofile(path)
local G = setmetatable({}, { __index = export }); G:Create(cbox); G:Init(cbox); G:In()

-- locked by default, other interiors untouched
assert(HouseAccess("Smart House") == 0 and HouseAccess("Thruss Penthouse") == 0 and HouseAccess("CEO House") == 0)
assert(HouseAccess("Nudle") == 1, "non-house interiors must stay open")

-- walk to Smart House before the story mission: no sale prompt, buying refused
P[1], P[2], P[3] = 1552, 1294, 156
tick(G); assert(#notes == 0, "no prompt before mission")
key(G, "house_action"); assert(last():find("not on the market"), last())

-- after mission: prompt shows price
played["MissionList.-9223372027348597470"] = true
P[1] = 3000; tick(G); P[1] = 1552; tick(G)
assert(last():find("FOR SALE") and last():find("%$150,000"), last())

-- not enough money
key(G, "house_action"); assert(last():find("Not enough cash"), last()); assert(rewards == 0)

-- buy
cash = 200000
key(G, "house_action")
assert(rewards == 5 and cash == 50000, "should charge 5 x 30k, rewards=" .. rewards)
assert(HouseAccess("Smart House") == 1 and HouseAccess("Thruss Penthouse") == 0)
assert(saves == 1 and sounds == 1 and last():find("You bought"), last())
tick(G) -- money check passes silently
assert(not last():find("Heads up"))

-- save file written and reloaded by a fresh session
local f = assert(io.open("WD2_Houses.txt", "r")); local txt = f:read("*a"); f:close()
assert(txt:find("House_Owned.SmartHouse = 1"))
Globals.FREEROAM.House_Owned = nil; Globals.FREEROAM.House_Spawn = nil; Globals.FREEROAM.House_HomeId = nil
local G2 = setmetatable({}, { __index = export }); G2:Create(cbox); G2:Init(cbox); G2:In()
assert(HouseAccess("Smart House") == 1, "ownership not reloaded")

-- set spawn inside, travel home from far away
P[1], P[2], P[3], P.yaw = 1560, 1300, 157.5, 42
key(G2, "house_action"); assert(last():find("Spawn point set"), last())
P[1], P[2], P[3] = -500, 900, 10
key(G2, "house_gohome")
assert(P[1] == 1560 and P[3] == 157.5 and P.yaw == 42 and physics == 0)
G2[1].TimeElapsed(G2[1]); assert(physics == 1, "physics restored after landing")

-- price setting rounds up to $30k steps
Globals.FREEROAM.Houses_Price_ThrussPenthouse = 100000
played["MissionList.-9223372026898251315"] = true
cash = 1000000; rewards = 0
P[1], P[2], P[3] = 5, 263, 300
key(G2, "house_action"); assert(rewards == 4 and last():find("%$120,000"), last())

-- ===== police raids =====
local F = Globals.FREEROAM
local function tick2(n) for i = 1, n do G2[0].TimeElapsed(G2[0]) end end
Globals.FREEROAM.Houses_Price_ThrussPenthouse = nil
Globals.FREEROAM.House_HomeId = "SmartHouse"
-- not identified: travel home works
P[1], P[2], P[3] = -500, 900, 10; key(G2, "house_gohome"); assert(P[1] == 1560); G2[1].TimeElapsed(G2[1])
-- identified by CCTV -> "they know where you live", travel home blocked
P[1], P[2], P[3] = -500, 900, 10
F.CCTV_Identified = 100; tick2(1)
assert(last():find("know where you live"), last())
key(G2, "house_gohome"); assert(P[1] == -500 and last():find("watching your home"), "travel home should be blocked")
-- walk up to the Smart House: stakeout warning, then raid after 12 s
P[1], P[2], P[3] = 1552, 1294, 156; tick2(1)
assert(last():find("staking out the Smart House"), last())
tick2(11); assert(#chases == 0, "not yet")
tick2(1); assert(#chases == 1 and chases[1].lvl == 3 and chases[1].f == 1 and last():find("POLICE RAID"), last())
-- cooldown: no second raid straight away
tick2(5); assert(#chases == 1)
-- leaving during the warning = slipped away
chases = {}; G2.RaidCooldown = 0; P[1] = -500; tick2(1); P[1] = 1552; tick2(1)
assert(last():find("staking out"), last()); tick2(3); P[1] = -500; tick2(1)
assert(last():find("slipped away") and #chases == 0, last())
-- police already chasing: can't travel home, no extra raid
F.Felony_Combat = 1; key(G2, "house_gohome"); assert(last():find("on your tail"), last()); F.Felony_Combat = 0
-- identification wears off -> stakeout lingers 120 s -> then over
F.CCTV_Identified = 0; tick2(119); key(G2, "house_gohome"); assert(P[1] == -500, "still watching during linger")
tick2(1); assert(last():find("stopped watching"), last())
key(G2, "house_gohome"); assert(P[1] == 1560, "travel home works again"); G2[1].TimeElapsed(G2[1])
-- raids switched off
F.Raid_Enabled = 0; F.CCTV_Identified = 100; P[1] = -500; key(G2, "house_gohome"); assert(P[1] == 1560)
F.Raid_Enabled = 1; F.CCTV_Identified = 0

-- feature switch off unlocks everything
Globals.FREEROAM.Houses_Enabled = 0
assert(HouseAccess("CEO House") == 1)
os.remove("WD2_Houses.txt")
io.write("ALL HOUSES TESTS PASSED\n")
