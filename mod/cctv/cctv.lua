-- *****************************************************************************************
--
--		SCRIPT			:	cctv.lua
--		DESCRIPTION		:	CCTV police add-on for WD2 Extended (needs Nomad Scripthook).
--							Security cameras that see you commit a crime send the
--							footage to SFPD. Police are dispatched to the scene:
--							  - still there when they arrive -> they come after you
--							  - gone -> they patrol the area for a while, then forget
--							Destroy the camera before the footage uploads to stop it.
--							Masked crimes report a "masked suspect"; if a camera later
--							sees your face near the scene you are identified, and
--							while identified any camera that sees you calls the police.
--
--		DEBUG			:	Insert + C = list nearby cameras (for tuning)
--
-- *****************************************************************************************

export = {}

local function ADDON_LOG(msg)
  if AddonLog ~= nil then AddonLog("[CCTV] " .. msg) else print("CCTV: " .. msg) end
end

local function ADDON_SAFE(name, fn, ...)
  if AddonSafe ~= nil then return AddonSafe("CCTV " .. name, fn, ...) end
  local ok, err = pcall(fn, ...)
  if not ok then print("CCTV ERROR in " .. name .. ": " .. tostring(err)) end
  return ok, err
end

--Show text on screen. Uses Nomad Scripthook directly whenever it is loaded (WD2E's own
--detection is strict about file sizes and folders and can say "no" when it is installed),
--otherwise falls back to the game's own text drawing.
local function ADDON_SHOW(msg, seconds)
  if type(ScriptHook) == "table" and ScriptHook.ShowNotification ~= nil then
    if pcall(ScriptHook.ShowNotification, msg, seconds) then return true end
  end
  if DrawTextToScreen ~= nil then
    local plain = msg:gsub("<.->", ""):gsub("%[.-%]", "")
    pcall(DrawTextToScreen, plain, seconds, "white")
  end
  return false
end

local CRIMES = {
  assault = { label = "Assault",        level = 1, delay = 45, patrol = 60 },
  murder  = { label = "Murder",         level = 3, delay = 25, patrol = 120 },
  copdown = { label = "Assaulting a police officer", level = 3, delay = 15, patrol = 120 },
  copkill = { label = "Killing a police officer",    level = 4, delay = 10, patrol = 180 },
  sighting= { label = "Wanted suspect sighted",      level = 2, delay = 20, patrol = 60 },
}
local RANK = { assault = 1, sighting = 1, murder = 2, copdown = 2, copkill = 3 }

local function C_Default(name, value)
  if Globals.FREEROAM[name] == nil then Globals.FREEROAM[name] = value end
end

local function C_Notify(msg, seconds)
  ADDON_LOG("notify: " .. tostring(msg))
  ADDON_SHOW("<font size='25'>[CSS_RED][BULLETICON] CCTV [BULLETICON][CSS_END]\n" .. msg .. "</font>", seconds or 4)
  print("CCTV: " .. msg)
end

local function C_Player()
  local e = GetLocalPlayerEntityId()
  return e, GetEntityPosition(e, 0), GetEntityPosition(e, 1), GetEntityPosition(e, 2)
end

local function C_Dist2D(x1, y1, x2, y2)
  return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2)
end

local function C_Alive(e)
  if DoesEntityExist(e) == false then return false end
  if IsDead(e) == 1 then return false end
  return true
end

--Mask: WD2E MaskState 0 = automatic (game masks you in combat), 1 = always on, 2 = always off
local function C_MaskedForCrime()
  local s = Globals.FREEROAM.MaskState
  if s == 1 then return true end
  if s == 0 and Globals.FREEROAM.CCTV_AutoMaskCounts == 1 then return true end
  return false
end
local function C_MaskedNow()
  return Globals.FREEROAM.MaskState == 1
end

local function C_PoliceAlreadyOnYou()
  return Globals.FREEROAM.Felony_Combat == 1 or Globals.FREEROAM.Felony_Arrest == 1
      or Globals.FREEROAM.Felony_SFPD_State == 3
end

function export:LuaDependencies()
  return {}
end

function export:Create(cbox)
  cbox:RegisterGlobals("domino/freeroam/freeroam.globals.lua")
  cbox:RegisterBox("Domino/System/Timer_v2.lua")
  cbox:RegisterBox("Domino/System/PawnHealthMonitor_v3.lua")
  cbox:RegisterBox("Domino/System/inputlistenermonitor_cam.lua")
end

function export:Init(cbox)
  local l0
  C_Default("CCTV_Enabled", 1)
  C_Default("CCTV_CameraRange", 35)          --metres a camera can see
  C_Default("CCTV_ViewCone", 140)            --degrees, 0 = cameras see all around
  C_Default("CCTV_YawOffset", 0)             --fix camera facing if cones look wrong
  C_Default("CCTV_CameraNames", { "securitycamera", "cctv" }) --entity name patterns
  C_Default("CCTV_UploadTime", 6)            --seconds to destroy the camera before footage is sent
  C_Default("CCTV_FindRadius", 60)           --police find you if you are this close to the scene on arrival
  C_Default("CCTV_PatrolRadius", 120)        --area police patrol afterwards
  C_Default("CCTV_ResponseMultiplier", 1.0)  --scale all response times
  C_Default("CCTV_IdentifiedTime", 300)      --seconds police know your face
  C_Default("CCTV_LinkRadius", 150)          --unmasked near the scene of a masked crime = identified
  C_Default("CCTV_SightingCooldown", 90)
  C_Default("CCTV_AutoMaskCounts", 1)        --automatic mask setting counts as masked during crimes
  C_Default("CCTV_InMissions", 0)            --also run during story missions
  C_Default("CCTV_PoliceFaction", 1)         --1 = SFPD
  C_Default("CCTV_ChaseStart", 2)            --FelonyStartChase start mode
  C_Default("CCTV_NPCRange", 60)
  Globals.FREEROAM.CCTV_Identified = 0

  self.Reports = {}
  self.Victims = {}
  self.SightingCooldown = 0
  self.WarnedNoScripthook = false
  self.MonitorSlots = { civ = { first = 100, count = 120 }, cop = { first = 300, count = 80 } }

  --[0] 1 second report loop, [1] 2.5 second NPC monitor refresh
  for i = 0, 1 do
    self[i] = cbox:CreateBox("Domino/System/Timer_v2.lua")
    l0 = self[i]
    l0._graph = self
    l0.Out = DummyFunction
    l0.Started = DummyFunction
    l0.Stopped = DummyFunction
    l0.Paused = DummyFunction
    l0.Resumed = DummyFunction
    l0.LoopingEnded = DummyFunction
    l0.GotTime = DummyFunction
  end
  self[0].TimeElapsed = self.Loop
  self[1].TimeElapsed = self.RefreshMonitors

  --[2] debug key
  self[2] = cbox:CreateBox("Domino/System/inputlistenermonitor_cam.lua")
  l0 = self[2]
  l0._graph = self
  l0.Out = DummyFunction
  l0.Enabled = DummyFunction
  l0.Disabled = DummyFunction
  l0.InputReceived = self.DebugScan

  --health monitors: civilians and cops
  for kind, slot in pairs(self.MonitorSlots) do
    for i = 1, slot.count do
      local b = cbox:CreateBox("Domino/System/PawnHealthMonitor_v3.lua")
      self[slot.first + i] = b
      b._graph = self
      b.Enabled = DummyFunction
      b.Disabled = DummyFunction
      b.Damaged = DummyFunction
      b.AllDead = DummyFunction
      b.IsUnderwater = DummyFunction
      b.DeadChecked = DummyFunction
      b.HealthChecked = DummyFunction
      if kind == "civ" then
        b.Killed = self.CivKilled
        b.DBNO = self.CivDowned
      else
        b.Killed = self.CopKilled
        b.DBNO = self.CopDowned
      end
    end
  end
end

function export:ShutDown()
  for k, v in pairs(self) do
    if type(v) == "table" and v.ShutDown ~= self.ShutDown and v ~= self._graph and v.ShutDown ~= nil then
      v:ShutDown()
    end
  end
end

function export:In()
  local l0
  ADDON_LOG("ready")
  l0 = self[2]
  l0.Player = GetLocalPlayerEntityId()
  l0.Input = "cctv_debug"
  l0:Enable()
  l0 = self[0]
  l0.Seconds = 1
  l0:Start()
  l0 = self[1]
  l0.Seconds = 2.5
  l0:Start()
end

function export:Active()
  if Globals.FREEROAM.CCTV_Enabled ~= 1 then return false end
  if type(ScriptHook) ~= "table" or ScriptHook.GetEntitiesInRange == nil then
    if not self.WarnedNoScripthook then
      self.WarnedNoScripthook = true
      print("CCTV: Nomad Scripthook not found, CCTV police add-on disabled")
    end
    return false
  end
  if Globals.FREEROAM.InMission == 1 and Globals.FREEROAM.CCTV_InMissions ~= 1 then return false end
  return true
end

-- *****************************************************************************************
-- Cameras
-- *****************************************************************************************

function export:IsCamera(e)
  local ok, name = pcall(GetEntityName, e)
  if not ok or type(name) ~= "string" then return false end
  name = string.lower(name)
  for _, p in ipairs(Globals.FREEROAM.CCTV_CameraNames) do
    if string.find(name, string.lower(p), 1, true) then return true end
  end
  return false
end

--Cameras (alive) that can see the player right now
function export:CamerasSeeingPlayer()
  local _, px, py, pz = C_Player()
  local range = Globals.FREEROAM.CCTV_CameraRange
  local seen = {}
  local list = ScriptHook.GetEntitiesInRange(px, py, pz, range) or {}
  for _, e in pairs(list) do
    if self:IsCamera(e) and C_Alive(e) then
      local cx, cy, cz = GetEntityPosition(e, 0), GetEntityPosition(e, 1), GetEntityPosition(e, 2)
      local dx, dy = px - cx, py - cy
      local d = math.sqrt(dx * dx + dy * dy)
      local inView = d <= range and math.abs(pz - cz) < 25
      local cone = Globals.FREEROAM.CCTV_ViewCone
      if inView and cone > 0 and cone < 360 and d > 1 then
        local yaw = math.rad(GetEntityAngle(e, 2) + 90 + Globals.FREEROAM.CCTV_YawOffset)
        local dot = (dx * math.cos(yaw) + dy * math.sin(yaw)) / d
        if dot > 1 then dot = 1 elseif dot < -1 then dot = -1 end
        inView = math.deg(math.acos(dot)) <= cone / 2
      end
      if inView then seen[#seen + 1] = e end
    end
  end
  return seen
end

-- *****************************************************************************************
-- Crimes
-- *****************************************************************************************

function export:CivKilled_Body() local box = self; self = self._graph; self:Crime("murder", box) end
function export:CivDowned_Body() local box = self; self = self._graph; self:Crime("assault", box) end
function export:CopKilled_Body() local box = self; self = self._graph; self:Crime("copkill", box) end
function export:CopDowned_Body() local box = self; self = self._graph; self:Crime("copdown", box) end

function export:Crime(kind, box)
  if not self:Active() then return end
  if box.Attacker ~= GetLocalPlayerEntityId() then return end
  local victim = box.Pawn
  --a downed victim that is then killed only counts once, at the worse crime
  local prev = victim and self.Victims[victim]
  if prev and RANK[prev] >= RANK[kind] then return end
  if victim then self.Victims[victim] = kind end

  local cams = self:CamerasSeeingPlayer()
  if #cams == 0 then return end --out of view = safe

  local _, px, py, pz = C_Player()
  local masked = C_MaskedForCrime()
  local info = CRIMES[kind]

  --merge with a recent report nearby (a crime spree is one bigger report)
  for _, r in ipairs(self.Reports) do
    if (r.phase == "upload" or r.phase == "dispatch") and C_Dist2D(r.x, r.y, px, py) < 80 then
      if RANK[kind] > RANK[r.kind] then r.kind = kind end
      if prev then
        r.level = math.max(r.level, info.level)                  --same victim, worse crime
      else
        r.level = math.min(5, math.max(r.level, info.level) + 1) --another victim
      end
      r.masked = r.masked and masked
      for _, c in ipairs(cams) do r.cams[#r.cams + 1] = c end
      if r.phase == "dispatch" then
        r.timer = math.min(r.timer, math.floor(CRIMES[r.kind].delay * Globals.FREEROAM.CCTV_ResponseMultiplier))
      end
      return
    end
  end

  local r = { kind = kind, level = info.level, masked = masked, cams = cams,
              x = px, y = py, z = pz, phase = "upload", timer = Globals.FREEROAM.CCTV_UploadTime, age = 0 }
  self.Reports[#self.Reports + 1] = r
  C_Notify(info.label .. " caught on camera!\nDestroy the camera in " .. r.timer .. "s or the footage goes to SFPD.", 4)
end

function export:Identify(reason)
  local already = Globals.FREEROAM.CCTV_Identified > 0
  Globals.FREEROAM.CCTV_Identified = Globals.FREEROAM.CCTV_IdentifiedTime
  self.SightingCooldown = Globals.FREEROAM.CCTV_SightingCooldown
  if not already then
    C_Notify(reason or "Police identified you from CCTV.\nCameras that see your face will report you.", 5)
  end
end

function export:StartPolice(level)
  if C_PoliceAlreadyOnYou() then return end
  FelonyStartChase(GetLocalPlayerEntityId(), Globals.FREEROAM.CCTV_PoliceFaction, level, Globals.FREEROAM.CCTV_ChaseStart)
end

-- *****************************************************************************************
-- Loops
-- *****************************************************************************************

function export:Loop_Body()
  local l0
  self = self._graph
  l0 = self[0]
  l0.Seconds = 1
  l0:Start()
  if not self:Active() then return end

  if Globals.FREEROAM.CCTV_ClearNow == 1 then --mod menu: clear heat
    Globals.FREEROAM.CCTV_ClearNow = 0
    self.Reports = {}
    Globals.FREEROAM.CCTV_Identified = 0
  end

  local _, px, py, pz = C_Player()
  local mult = Globals.FREEROAM.CCTV_ResponseMultiplier
  local needScan = Globals.FREEROAM.CCTV_Identified > 0
  for _, r in ipairs(self.Reports) do
    if r.masked then needScan = true end
  end
  local seenNow = needScan and self:CamerasSeeingPlayer() or {}
  local maskedNow = C_MaskedNow()

  if self.SightingCooldown > 0 then self.SightingCooldown = self.SightingCooldown - 1 end

  local keep = {}
  for _, r in ipairs(self.Reports) do
    r.age = r.age + 1
    local done = false
    local dist = C_Dist2D(r.x, r.y, px, py)

    --masked suspect seen unmasked near the scene -> identified
    if r.masked and r.phase ~= "upload" and #seenNow > 0 and not maskedNow and dist < Globals.FREEROAM.CCTV_LinkRadius then
      r.masked = false
      self:Identify("CCTV matched your face to the masked suspect.\nPolice know who you are.")
    end

    if r.phase == "upload" then
      local alive = 0
      for _, c in ipairs(r.cams) do if C_Alive(c) then alive = alive + 1 end end
      if alive == 0 then
        C_Notify("Camera destroyed. The footage never made it to the police.", 3)
        done = true
      else
        r.timer = r.timer - 1
        if r.timer <= 0 then
          r.phase = "dispatch"
          r.timer = math.max(1, math.floor(CRIMES[r.kind].delay * mult))
          if r.masked then
            C_Notify("Footage of a masked suspect sent to SFPD.\nPolice on the way to the scene, ETA " .. r.timer .. "s.", 5)
          else
            self:Identify(nil)
            C_Notify("Footage sent to SFPD. They saw your face.\nPolice on the way to the scene, ETA " .. r.timer .. "s.", 5)
          end
        end
      end
    elseif r.phase == "dispatch" then
      r.timer = r.timer - 1
      if r.timer <= 0 then
        if dist < Globals.FREEROAM.CCTV_FindRadius then
          C_Notify("Police arrived and found you!", 3)
          self:StartPolice(r.level)
          done = true
        else
          r.phase = "patrol"
          r.timer = math.floor(CRIMES[r.kind].patrol * mult)
          C_Notify("Police reached the scene. They're patrolling the area.", 4)
        end
      end
    elseif r.phase == "patrol" then
      --they are looking for a masked suspect, or for you if they know your face
      local recognised = (r.masked and C_MaskedNow()) or (not r.masked)
      if dist < Globals.FREEROAM.CCTV_PatrolRadius and recognised then
        C_Notify("A patrol spotted you near the scene!", 3)
        self:StartPolice(r.level)
        done = true
      else
        r.timer = r.timer - 1
        if r.timer <= 0 then
          C_Notify("Police stopped searching the area.", 3)
          done = true
        end
      end
    end
    if not done then keep[#keep + 1] = r end
  end
  self.Reports = keep

  --identified: any camera that sees your face calls it in
  if Globals.FREEROAM.CCTV_Identified > 0 then
    Globals.FREEROAM.CCTV_Identified = Globals.FREEROAM.CCTV_Identified - 1
    if #seenNow > 0 and not maskedNow and self.SightingCooldown <= 0 and #self.Reports == 0 and not C_PoliceAlreadyOnYou() then
      self.SightingCooldown = Globals.FREEROAM.CCTV_SightingCooldown
      local r = { kind = "sighting", level = CRIMES.sighting.level, masked = false, cams = seenNow,
                  x = px, y = py, z = pz, phase = "dispatch",
                  timer = math.max(1, math.floor(CRIMES.sighting.delay * mult)), age = 0 }
      self.Reports[#self.Reports + 1] = r
      C_Notify("A camera recognised you. Police are on the way, ETA " .. r.timer .. "s.", 4)
    end
    if Globals.FREEROAM.CCTV_Identified == 0 then
      C_Notify("The police have lost interest in you, for now.", 3)
    end
  end
end

function export:FillMonitors(slot, list, px, py)
  local n = 0
  for i = 1, #list do
    local e = list[i]
    if n >= slot.count then break end
    if C_Dist2D(GetEntityPosition(e, 0), GetEntityPosition(e, 1), px, py) < Globals.FREEROAM.CCTV_NPCRange then
      n = n + 1
      local b = self[slot.first + n]
      b.Pawn = e
      b:Disable()
      b:Enable()
    end
  end
  for i = n + 1, slot.count do
    local b = self[slot.first + i]
    if b.Pawn ~= nil then b:Disable(); b.Pawn = nil end
  end
end

function export:RefreshMonitors_Body()
  local l0
  self = self._graph
  l0 = self[1]
  l0.Seconds = 2.5
  l0:Start()
  if not self:Active() then return end
  local _, px, py = C_Player()
  local mgr = CAIAgentManager_GetInstance()
  local gangs = mgr:GetAIAgentsOfGroupFromLUA_v2("Human", 9, "", 0, 0) or {}
  local isGang = {}
  for _, g in ipairs(gangs) do isGang[g] = true end
  local civ = {}
  for _, e in ipairs(mgr:GetAIAgentsOfGroupFromLUA_v2("Human", 0, "", 0, 2) or {}) do
    if not isGang[e] then civ[#civ + 1] = e end
  end
  local cops = {}
  for _, grp in ipairs({ 1, 3 }) do
    for _, e in ipairs(mgr:GetAIAgentsOfGroupFromLUA_v2("Human", grp, "", 0, 0) or {}) do cops[#cops + 1] = e end
  end
  self:FillMonitors(self.MonitorSlots.civ, civ, px, py)
  self:FillMonitors(self.MonitorSlots.cop, cops, px, py)
  --forget victims that no longer exist
  for v, _ in pairs(self.Victims) do
    if DoesEntityExist(v) == false then self.Victims[v] = nil end
  end
end

-- *****************************************************************************************
-- Debug: Insert + C
-- *****************************************************************************************

function export:DebugScan_Body()
  self = self._graph
  if type(ScriptHook) ~= "table" or ScriptHook.GetEntitiesInRange == nil then
    C_Notify("CCTV needs Nomad Scripthook, and it isn't loaded.", 4)
    return
  end
  local _, px, py, pz = C_Player()
  local list = ScriptHook.GetEntitiesInRange(px, py, pz, Globals.FREEROAM.CCTV_CameraRange) or {}
  local cams, other = 0, {}
  for _, e in pairs(list) do
    if self:IsCamera(e) then
      cams = cams + 1
    else
      local ok, name = pcall(GetEntityName, e)
      if ok and type(name) == "string" and string.find(string.lower(name), "cam", 1, true) and #other < 4 then
        other[#other + 1] = name
      end
    end
  end
  local seeing = #self:CamerasSeeingPlayer()
  local msg = string.format("Cameras in range: %d, watching you: %d\nIdentified: %ds  Reports: %d",
    cams, seeing, Globals.FREEROAM.CCTV_Identified, #self.Reports)
  if #other > 0 then msg = msg .. "\nOther 'cam' objects: " .. table.concat(other, ", ") end
  C_Notify(msg, 8)
end

-- error-logging wrappers for engine callbacks
function export:Loop(...) local g = self._graph or self; ADDON_SAFE("Loop", g.Loop_Body, self, ...) end
function export:RefreshMonitors(...) local g = self._graph or self; ADDON_SAFE("RefreshMonitors", g.RefreshMonitors_Body, self, ...) end
function export:CivKilled(...) local g = self._graph or self; ADDON_SAFE("CivKilled", g.CivKilled_Body, self, ...) end
function export:CivDowned(...) local g = self._graph or self; ADDON_SAFE("CivDowned", g.CivDowned_Body, self, ...) end
function export:CopKilled(...) local g = self._graph or self; ADDON_SAFE("CopKilled", g.CopKilled_Body, self, ...) end
function export:CopDowned(...) local g = self._graph or self; ADDON_SAFE("CopDowned", g.CopDowned_Body, self, ...) end
function export:DebugScan(...) local g = self._graph or self; ADDON_SAFE("DebugScan", g.DebugScan_Body, self, ...) end

_compilerVersion = 4
