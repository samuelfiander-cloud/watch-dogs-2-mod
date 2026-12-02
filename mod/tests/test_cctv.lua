-- Offline test of cctv.lua with WD2 engine + Scripthook functions stubbed.
--   luajit mod/tests/test_cctv.lua mod/cctv/cctv.lua
local path = arg[1]
local notes, chases = {}, {}
Globals = { FREEROAM = { MaskState = 2, InMission = 0, Felony_Combat = 0, Felony_Arrest = 0, Felony_SFPD_State = 0 } }
DummyFunction = function() end
local ENT = { player = { x = 0, y = 0, z = 0, yaw = 0, name = "player" } }
local function spawn(id, t) ENT[id] = t end
function GetLocalPlayerEntityId() return "player" end
function GetEntityPosition(e, a) local t = ENT[e]; return ({ t.x, t.y, t.z })[a + 1] end
function GetEntityAngle(e, a) return ENT[e].yaw end
function GetEntityName(e) return ENT[e].name end
function DoesEntityExist(e) return ENT[e] ~= nil and not ENT[e].gone end
function IsDead(e) return (ENT[e] and ENT[e].dead) and 1 or 0 end
function FelonyStartChase(t, f, lvl, mode) chases[#chases + 1] = { f = f, lvl = lvl } end
function isScripthookInstalled() return 1 end
ScriptHook = {
  ShowNotification = function(m) notes[#notes + 1] = (m:gsub("<.->", ""):gsub("%[.-%]", ""):gsub("\n", " ")) end,
  GetEntitiesInRange = function(x, y, z, r) local out = {}
    for id, t in pairs(ENT) do if not t.gone and math.sqrt((t.x - x) ^ 2 + (t.y - y) ^ 2 + (t.z - z) ^ 2) <= r then out[#out + 1] = id end end
    return out end,
}
local groups = { [0] = {}, [1] = {}, [3] = {}, [9] = {} }
CAIAgentManager_GetInstance = function() return { GetAIAgentsOfGroupFromLUA_v2 = function(_, h, g) return groups[g] or {} end } end
print = function() end

local function newbox() local b = {}; function b:Start() self.running = true end
  function b:Enable() self.enabled = true end; function b:Disable() self.enabled = false end; function b:ShutDown() end; return b end
local cbox = { RegisterGlobals = function() end, RegisterBox = function() end, CreateBox = function() return newbox() end }
dofile(path)
local G = setmetatable({}, { __index = export }); G:Create(cbox); G:Init(cbox); G:In()
local function sec(n) for i = 1, (n or 1) do local t = G[0]; t.TimeElapsed(t) end end
local function refresh() G[1].TimeElapsed(G[1]) end
local function last() return notes[#notes] or "" end
local function boxFor(npc) for k, v in pairs(G) do if type(k) == "number" and type(v) == "table" and v.Pawn == npc then return v end end end
local function hit(npc, how, attacker) local b = assert(boxFor(npc), "no monitor on " .. npc); b.Attacker = attacker or "player"; b[how](b) end
local function reset() G.Reports = {}; G.Victims = {}; Globals.FREEROAM.CCTV_Identified = 0; chases = {}; notes = {}; G.SightingCooldown = 0 end

-- world: camera 10 m north of player, facing south (towards player).  yaw+90 convention: yaw=180 -> faces -Y
spawn("cam1", { x = 0, y = 10, z = 3, yaw = 180, name = "SF.SecurityCamera_Wall_01" })
for i = 1, 5 do spawn("civ" .. i, { x = i, y = 0, z = 0, yaw = 0, name = "civ" }); table.insert(groups[0], "civ" .. i) end
spawn("cop1", { x = -2, y = 0, z = 0, yaw = 0, name = "cop" }); table.insert(groups[1], "cop1")
spawn("gang1", { x = 3, y = 3, z = 0, yaw = 0, name = "gang" }); table.insert(groups[0], "gang1"); table.insert(groups[9], "gang1")
refresh()
assert(boxFor("civ1") and boxFor("cop1") and not boxFor("gang1"), "monitors should cover civilians and cops, not gangs")
assert(#G:CamerasSeeingPlayer() == 1, "camera should see player")

-- 1. someone else's kill does not count
hit("civ1", "Killed", "civ2"); assert(#G.Reports == 0)
-- 2. unmasked murder on camera, player stays -> identified, police find you at level 3
hit("civ1", "Killed"); assert(#G.Reports == 1 and last():find("Murder caught on camera"), last())
sec(6); assert(G.Reports[1].phase == "dispatch" and Globals.FREEROAM.CCTV_Identified > 0, "should be identified after upload")
sec(25); assert(#chases == 1 and chases[1].lvl == 3 and chases[1].f == 1, "police should find you")
assert(#G.Reports == 0)
reset()
-- 3. destroy the camera during upload -> nothing happens
hit("civ2", "Killed"); ENT.cam1.dead = true; sec(1)
assert(#G.Reports == 0 and last():find("Camera destroyed") and Globals.FREEROAM.CCTV_Identified == 0, last())
ENT.cam1.dead = false; reset()
-- 4. out of view (camera facing away) -> safe
ENT.cam1.yaw = 0; hit("civ3", "Killed"); assert(#G.Reports == 0, "behind the camera should be safe"); ENT.cam1.yaw = 180
-- 5. commit, leave the area -> patrol -> forget
hit("civ4", "DBNO"); sec(6)
ENT.player.x = 500; sec(45)
assert(G.Reports[1] and G.Reports[1].phase == "patrol" and #chases == 0, "should be patrolling")
sec(60); assert(#G.Reports == 0 and #chases == 0 and last():find("stopped searching"), last())
-- 6. commit, leave, come back during patrol -> caught (they know your face)
reset(); ENT.player.x = 0
hit("civ5", "Killed"); sec(6); ENT.player.x = 500; sec(25)
assert(G.Reports[1].phase == "patrol"); ENT.player.x = 80; sec(1)
assert(#chases == 1 and last():find("patrol spotted"), last())
-- 7. masked crime: not identified; unmasked person near scene isn't recognised by patrol
reset(); ENT.player.x = 0; spawn("civ6", { x = 1, y = 1, z = 0, yaw = 0, name = "civ" }); groups[0] = { "civ6" }; refresh()
Globals.FREEROAM.MaskState = 1
hit("civ6", "Killed"); sec(6)
assert(Globals.FREEROAM.CCTV_Identified == 0 and last():find("masked suspect"), last())
ENT.player.x = 500; Globals.FREEROAM.MaskState = 2; sec(25)
assert(G.Reports[1].phase == "patrol"); ENT.player.x = 90; sec(3)
assert(#chases == 0, "unmasked, unknown face should not be recognised")
-- ... wearing the mask near the scene -> patrol recognises the masked suspect
Globals.FREEROAM.MaskState = 1; sec(1); assert(#chases == 1, "masked suspect spotted")
-- 8. masked crime, then a camera sees your face near the scene -> identified
reset(); ENT.player.x = 0; spawn("civ7", { x = 1, y = 1, z = 0, yaw = 0, name = "civ" }); groups[0] = { "civ7" }; refresh()
Globals.FREEROAM.MaskState = 1; hit("civ7", "Killed"); sec(6)
Globals.FREEROAM.MaskState = 2; sec(1)
assert(Globals.FREEROAM.CCTV_Identified > 0 and G.Reports[1].masked == false, "face match should identify")
-- 9. identified: a later camera sighting calls the police
reset(); Globals.FREEROAM.CCTV_Identified = 100; ENT.player.x = 0; sec(1)
assert(#G.Reports == 1 and G.Reports[1].kind == "sighting" and last():find("recognised you"), last())
sec(20); assert(#chases == 1 and chases[1].lvl == 2)
-- 10. down then kill the same cop = one worse crime, not a spree
reset(); groups[0] = {}; refresh()
hit("cop1", "DBNO"); hit("cop1", "Killed")
assert(#G.Reports == 1 and G.Reports[1].kind == "copkill" and G.Reports[1].level == 4, "level " .. tostring(G.Reports[1] and G.Reports[1].level))
-- 11. two victims = spree escalates
spawn("civ8", { x = 1, y = 2, z = 0, yaw = 0, name = "civ" }); groups[0] = { "civ8" }; refresh(); hit("civ8", "Killed")
assert(G.Reports[1].level == 5)
-- 12. police already chasing -> no duplicate chase
sec(6); Globals.FREEROAM.Felony_Combat = 1; sec(15); assert(#chases == 0); Globals.FREEROAM.Felony_Combat = 0
-- 13. no scripthook -> off
reset(); local savedSH = ScriptHook; ScriptHook = nil
spawn("civ9", { x = 1, y = 3, z = 0, yaw = 0, name = "civ" }); groups[0] = { "civ9" }
hit("civ8", "Killed"); assert(#G.Reports == 0)
ScriptHook = savedSH
-- 14. WD2E's strict Scripthook check says "no" but Scripthook is loaded -> CCTV still works
isScripthookInstalled = function() return 0 end
spawn("civ10", { x = 1, y = 4, z = 0, yaw = 0, name = "civ" }); groups[0] = { "civ10" }; refresh()
hit("civ10", "Killed"); assert(#G.Reports == 1, "CCTV must not depend on WD2E's detection")
io.write("ALL CCTV TESTS PASSED\n")
