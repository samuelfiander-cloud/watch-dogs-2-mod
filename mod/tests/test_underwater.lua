-- Offline test of underwater_swim.lua with the WD2 engine functions stubbed out.
-- Run with any Lua 5.1 / LuaJIT:  luajit mod/tests/test_underwater.lua mod/underwater/underwater_swim.lua
local path = arg and arg[1] or "mod/underwater/underwater_swim.lua"
local log = {}
local function L(...) log[#log+1] = table.concat({...}, " ") end

Globals = { FREEROAM = { Wasted = 0 } }
DummyFunction = function() end
local P = { x = 100, y = 200, z = 0.3, pitch = 0, roll = 0, yaw = 90, physics = 1 }
local maps, cam, freed = {}, nil, 0
function GetLocalPlayerEntityId() return "player" end
function GetEntityPosition(e, a) local t = (e == "player") and P or cam; return ({t.x, t.y, t.z})[a + 1] end
function SetEntityPosition(e, x, y, z) local t = (e == "player") and P or cam; t.x, t.y, t.z = x, y, z end
function GetEntityAngle(e, a) local t = (e == "player") and P or cam; return ({t.pitch, t.roll, t.yaw})[a + 1] end
function SetEntityAngle(e, p, r, y) local t = (e == "player") and P or cam; t.pitch, t.roll, t.yaw = p, r, y end
function SetPhysicsEnabled(e, v) P.physics = v; L("physics", v) end
function SpawnEntityFromArchetype(a, x, y, z) cam = { x = x, y = y, z = z, pitch = 0, roll = 0, yaw = 0 }; return "cam" end
function RemoveEntity(e) if e == "cam" then cam = nil end end
function FixPlayerCamera(c, fov) assert(c == "cam" and cam, "camera missing") end
function FreePlayerCamera() freed = freed + 1 end
function RealignCameraBehind() end
function PushPlayerActionMap(n) maps[n] = true end
function PopPlayerActionMap(n) maps[n] = nil end
local fx = 0
function StartPostFxOnPlayer() fx = fx + 1 end
function isScripthookInstalled() return 1 end
ScriptHook = { ShowNotification = function(m) L("notify", (m:gsub("<.->", ""):gsub("\n", " "))) end }
print = function() end

local function newbox(kind)
  local b = {}
  function b:Start() self.running = true end
  function b:Enable() self.enabled = true end
  function b:Disable() self.enabled = false end
  function b:ShutDown() end
  function b:StartPostFX() b.fxOn = b.SequenceName end
  function b:StopPostFX() b.fxOn = nil end
  b.kind = kind
  return b
end
local cbox = { RegisterGlobals = function() end, RegisterBox = function() end,
               CreateBox = function(_, k) return newbox(k) end }

dofile(path)
local G = setmetatable({}, { __index = export })
G:Create(cbox); G:Init(cbox); G:In()
assert(G[2].enabled and G[2].Input[1] == "uw_toggle" and G[2].Input[2] == "uw_reset")

local function press(box, sig, x, y) box.eventSignal, box.XAxisValue, box.YAxisValue = sig, x or 0, y or 0; box.InputReceived(box) end
local function frame() local t = G[0]; if t.running then t.running = false; t.TimeElapsed(t) end end
local function second() local t = G[1]; if t.running then t.running = false; t.TimeElapsed(t) end end

-- 1. dive
press(G[2], "uw_toggle")
assert(G.Diving == 1 and P.physics == 0 and maps.underwater_swim and cam, "dive did not start")
assert(P.z < 0.3, "not under the surface")
-- 2. swim forward + down for 120 frames
for i = 1, 120 do press(G[3], "uw_forward"); press(G[3], "uw_down"); frame() end
local depth = 0.3 - P.z
assert(depth > 5, "should be well below the surface, depth=" .. depth)
assert(P.x ~= 100 or P.y ~= 200, "no horizontal movement")
-- forward at yaw 90 with the photo mode convention goes towards -X
assert(P.x < 100, "forward direction wrong")
-- 3. max depth clamp
for i = 1, 2000 do press(G[3], "uw_down"); frame() end
assert(math.abs(P.z - (0.3 - 15)) < 1e-6, "max depth not enforced, z=" .. P.z)
-- 4. camera follows behind and above
assert(cam and cam.z > P.z, "camera not above player")
-- 5. mouse steering changes yaw
local y0 = G.Yaw; press(G[3], "uw_mouse_move", 10, 0); frame(); assert(G.Yaw ~= y0, "mouse steering")
-- 5b. right stick steers; the same stick event from two key maps in one frame counts once
y0 = G.Yaw; press(G[3], "uw_pad_look", 1, 0); press(G[3], "uw_pad_look", 1, 0); frame()
assert(math.abs((y0 - G.Yaw) - 2.5) < 1e-6, "pad look should apply once per frame, got " .. (y0 - G.Yaw))
local p0 = G.Pitch; press(G[3], "uw_pad_look", 0, 1); frame(); assert(G.Pitch > p0, "stick up = look up")
y0 = G.Yaw; frame(); assert(G.Yaw == y0, "released stick must not keep turning")
-- 5c. left stick swims forward along the steering direction
local x0, y1 = P.x, P.y; press(G[3], "uw_pad_move", 0, 1); frame()
assert(P.x ~= x0 or P.y ~= y1, "left stick should move")
-- 5d. murky effect is on while diving
assert(G[4].fxOn == "underwater_murky", "murky effect should be playing")
-- 6. breath runs out -> surfaces
for i = 1, 60 do second() end
assert(G.Diving == 0 and P.physics == 1 and not maps.underwater_swim and cam == nil and freed == 1, "did not surface when out of air")
assert(math.abs(P.z - 0.3) < 1e-6, "not put back on the surface")
assert(G[4].fxOn == nil, "murky effect should stop when surfacing")
-- 7. dive again and swim up to the surface -> auto exit
press(G[2], "uw_toggle")
for i = 1, 40 do frame() end
for i = 1, 400 do press(G[3], "uw_up"); frame(); if G.Diving == 0 then break end end
assert(G.Diving == 0 and P.physics == 1, "swimming up did not surface")
-- 8. toggle key exits, but not on the same press (debounce)
press(G[2], "uw_toggle"); press(G[3], "uw_exit"); assert(G.Diving == 1, "debounce")
for i = 1, 30 do frame() end
press(G[3], "uw_exit"); assert(G.Diving == 0, "exit key")
-- 9. dying while diving restores physics
press(G[2], "uw_toggle"); Globals.FREEROAM.Wasted = 1; second()
assert(G.Diving == 0 and P.physics == 1, "death cleanup")
Globals.FREEROAM.Wasted = 0
-- 10. settings from WD2E_Config.txt win over defaults
Globals.FREEROAM.Underwater_Breath = 5
local G2 = setmetatable({}, { __index = export }); G2:Create(cbox); G2:Init(cbox)
assert(Globals.FREEROAM.Underwater_Breath == 5, "config override")

-- 11. exit works after 1 second even if the swim loop never ran
press(G[2], "uw_toggle"); assert(G.Diving == 1)
second(); press(G[3], "uw_exit"); assert(G.Diving == 0 and P.physics == 1, "time-based exit")
-- 12. watchdog: loop dead -> restart attempt -> dive stopped after 3 s, physics back
press(G[2], "uw_toggle"); G[0].running = false  -- loop "dies"
local realStart = G[0].Start; G[0].Start = function() end
second(); second(); second()
assert(G.Diving == 0 and P.physics == 1, "watchdog should stop a dead dive")
G[0].Start = realStart
-- 13. emergency reset always restores physics and controls
press(G[2], "uw_toggle"); local b = G[2]; b.eventSignal = "uw_reset"; b.InputReceived(b)
assert(G.Diving == 0 and P.physics == 1 and not maps.underwater_swim)
-- 14. camera failure: dive still works with the game camera
local realFix = FixPlayerCamera; FixPlayerCamera = function() error("camera boom") end
press(G[2], "uw_toggle"); assert(G.Diving == 1 and G.Camera == nil and P.physics == 0, "dive should survive camera error")
for i = 1, 30 do press(G[3], "uw_forward"); frame() end
assert(G.Frames >= 30, "loop should run without camera")
FixPlayerCamera = realFix; for i = 1, 10 do frame() end; press(G[3], "uw_exit"); assert(G.Diving == 0)
-- 15. key layer missing: dive still works
local realPush = PushPlayerActionMap; PushPlayerActionMap = function() error("no such action map") end
press(G[2], "uw_toggle"); assert(G.Diving == 1 and P.physics == 0)
PushPlayerActionMap = realPush; second(); press(G[2], "uw_toggle"); assert(G.Diving == 0)
-- 16. total failure mid-start rolls back
local realPhys = SetPhysicsEnabled; local n = 0
SetPhysicsEnabled = function(e, v) n = n + 1; if v == 0 then error("physics boom") end; realPhys(e, v) end
press(G[2], "uw_toggle")
assert(G.Diving == 0 and P.physics == 1 and not maps.underwater_swim, "failed start must roll back")
SetPhysicsEnabled = realPhys
io.write("ALL UNDERWATER TESTS PASSED\n")
for _, l in ipairs(log) do if l:find("notify") then io.write("  ", l, "\n") end end
