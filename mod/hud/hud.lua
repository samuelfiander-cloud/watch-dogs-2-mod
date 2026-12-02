-- *****************************************************************************************
--
--		SCRIPT			:	hud.lua
--		DESCRIPTION		:	GTA 6 style contextual HUD for WD2 Extended.
--							Clean screen when calm on foot; minimap appears when driving,
--							fighting, aiming or wanted; crosshair only while aiming;
--							GTA style "+$1,250" cash popups; tap Z for a quick look.
--
--		KEYBOARD		:	tap Z = quick look (full HUD + cash / time card for a few seconds)
--							hold Z = turn the GTA HUD on / off
--		GAMEPAD			:	LB + D-pad Down = quick look
--
--		WD2's HUD artwork can't be redrawn from scripts; this controls WHEN each
--		piece shows up.
--
-- *****************************************************************************************

export = {}

local function ADDON_LOG(msg)
  if AddonLog ~= nil then AddonLog("[HUD] " .. msg) else print("HUD: " .. msg) end
end

local function ADDON_SAFE(name, fn, ...)
  if AddonSafe ~= nil then return AddonSafe("HUD " .. name, fn, ...) end
  local ok, err = pcall(fn, ...)
  if not ok then print("HUD ERROR in " .. name .. ": " .. tostring(err)) end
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

local TICK = 0.1
local ELEMENTS = { "Minimap", "Marker", "Reticle", "Consommable", "DistrictMonitoring" }

local function U_Default(name, value)
  if Globals.FREEROAM[name] == nil then Globals.FREEROAM[name] = value end
end

local function U_Notify(msg, seconds)
  ADDON_LOG("notify: " .. tostring(msg))
  ADDON_SHOW(msg, seconds or 2)
end

local function U_Money(n)
  local neg = n < 0
  local s = tostring(math.floor(math.abs(n)))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  if out:sub(1, 1) == "," then out = out:sub(2) end
  return (neg and "-$" or "$") .. out
end

local function U_Cash()
  if GetCash == nil then return nil end
  local ok, v = pcall(GetCash)
  if ok then return tonumber(v) end
  return nil
end

function export:LuaDependencies()
  return {}
end

function export:Create(cbox)
  cbox:RegisterGlobals("domino/freeroam/freeroam.globals.lua")
  cbox:RegisterBox("Domino/System/Timer_v2.lua")
  cbox:RegisterBox("Domino/System/inputlistenermonitor_cam.lua")
end

function export:Init(cbox)
  local l0
  U_Default("HUD_Enabled", 1)
  U_Default("HUD_MinimapOnFoot", 0)     --1 = always show the minimap
  U_Default("HUD_Markers", 2)           --0 = never, 1 = always, 2 = only with the minimap
  U_Default("HUD_ReticleOnlyAiming", 1)
  U_Default("HUD_HideGadgets", 1)       --gadget/consumable widget only in combat
  U_Default("HUD_HidePopups", 1)        --district banner only on quick look
  U_Default("HUD_CashPopups", 1)
  U_Default("HUD_PeekTime", 8)          --seconds
  U_Default("HUD_CombatLinger", 6)      --seconds the HUD stays after combat / aiming ends

  self.Applied = {}
  self.Peek = 0
  self.Linger = 0
  self.Paused = false
  self.Ticks = 0
  self.LastCash = nil

  self[0] = cbox:CreateBox("Domino/System/Timer_v2.lua")
  l0 = self[0]
  l0._graph = self
  l0.Out = DummyFunction
  l0.Started = DummyFunction
  l0.Stopped = DummyFunction
  l0.Paused = DummyFunction
  l0.Resumed = DummyFunction
  l0.TimeElapsed = self.Loop
  l0.LoopingEnded = DummyFunction
  l0.GotTime = DummyFunction

  self[1] = cbox:CreateBox("Domino/System/inputlistenermonitor_cam.lua")
  l0 = self[1]
  l0._graph = self
  l0.Out = DummyFunction
  l0.Enabled = DummyFunction
  l0.Disabled = DummyFunction
  l0.InputReceived = self.KeyPressed
end

function export:ShutDown()
  self:RestoreAll()
  for k, v in pairs(self) do
    if type(v) == "table" and v.ShutDown ~= self.ShutDown and v ~= self._graph and v.ShutDown ~= nil then
      v:ShutDown()
    end
  end
end

function export:In()
  local l0
  ADDON_LOG("ready")
  ADDON_LOG("Scripthook API loaded: " .. tostring(type(ScriptHook) == "table") ..
            ", WD2E thinks Scripthook is installed: " .. tostring(isScripthookInstalled ~= nil and isScripthookInstalled() == 1))
  self.Welcome = 30 --ticks (3 s) until the 'loaded' message
  l0 = self[1]
  l0.Player = GetLocalPlayerEntityId()
  l0.Input = { "hud_peek", "hud_toggle" }
  l0:Enable()
  l0 = self[0]
  l0.Seconds = TICK
  l0:Start()
end

-- *****************************************************************************************

function export:Set(element, on)
  local v = on and 1 or 0
  if self.Applied[element] ~= v then
    EnableDisplay(element, v)
    self.Applied[element] = v
  end
end

--put back everything we hid
function export:RestoreAll()
  for _, e in ipairs(ELEMENTS) do
    if self.Applied[e] == 0 then EnableDisplay(e, 1) end
  end
  self.Applied = {}
end

--another WD2E feature (photo mode, cameras, resting, respray) is driving the HUD
function export:SpecialMode()
  local F = Globals.FREEROAM
  return F.PhotoMode == 1 or F.InSecurityCamera == 1 or F.RestState == 1 or F.Respraying == 1
end

function export:Wanted()
  local F = Globals.FREEROAM
  return F.Felony_Combat == 1 or F.Felony_Search == 1 or F.Felony_Arrest == 1
      or (F.CCTV_Identified ~= nil and F.CCTV_Identified > 0)
end

function export:Aiming()
  if Globals.FREEROAM.IsPlayerAiming == 1 then return true end
  return PlayerIsDoingAction ~= nil and PlayerIsDoingAction(4) == 1
end

function export:Loop_Body()
  local l0
  self = self._graph
  l0 = self[0]
  l0.Seconds = TICK
  l0:Start()
  local F = Globals.FREEROAM
  self.Ticks = self.Ticks + 1

  if self.Welcome ~= nil then
    self.Welcome = self.Welcome - 1
    if self.Welcome <= 0 then
      self.Welcome = nil
      U_Notify("<font size='24'>[BULLETICON] WD2E add-ons loaded [BULLETICON]</font>\nHouses, CCTV police, GTA HUD", 6)
    end
  end

  if F.HUD_Enabled ~= 1 then
    if next(self.Applied) ~= nil then self:RestoreAll() end
    return
  end

  if self:SpecialMode() then
    self.Paused = true
    return
  end
  if self.Paused then
    self.Paused = false
    self.Applied = {} --other script restored/changed things: re-apply everything
  end

  if self.Peek > 0 then self.Peek = self.Peek - TICK end
  local aiming = self:Aiming()
  local combat = aiming or self:Wanted() or PlayerIsDoingAction ~= nil and PlayerIsDoingAction(1) == 1
  if combat then self.Linger = F.HUD_CombatLinger elseif self.Linger > 0 then self.Linger = self.Linger - TICK end
  local peek = self.Peek > 0
  local hot = combat or self.Linger > 0
  local vehicle = F.IsPlayerInAnyVehicle == 1

  local minimap = vehicle or hot or peek or F.HUD_MinimapOnFoot == 1
  local markers = (F.HUD_Markers == 1) or (F.HUD_Markers == 2 and minimap)
  local reticle = (F.HUD_ReticleOnlyAiming ~= 1) or aiming
  local gadgets = (F.HUD_HideGadgets ~= 1) or hot or peek
  local popups = (F.HUD_HidePopups ~= 1) or peek

  --every 3 s re-send hidden pieces in case a WD2E feature switched them back on
  if self.Ticks % 30 == 0 then
    for e, v in pairs(self.Applied) do if v == 0 then self.Applied[e] = nil end end
  end

  self:Set("Minimap", minimap)
  self:Set("Marker", markers)
  self:Set("Reticle", reticle)
  self:Set("Consommable", gadgets)
  self:Set("DistrictMonitoring", popups)

  --GTA style cash popups (checked twice a second)
  if F.HUD_CashPopups == 1 and self.Ticks % 5 == 0 then
    local cash = U_Cash()
    if cash ~= nil then
      if self.LastCash ~= nil and cash ~= self.LastCash then
        local d = cash - self.LastCash
        if math.abs(d) >= 10 then
          if d > 0 then
            U_Notify("<font size='34'>[CSS_GREEN]+" .. U_Money(d) .. "[CSS_END]</font>", 2)
          else
            U_Notify("<font size='34'>[CSS_RED]" .. U_Money(d) .. "[CSS_END]</font>", 2)
          end
        end
      end
      self.LastCash = cash
    end
  end
end

function export:KeyPressed_Body()
  local l0
  self = self._graph
  l0 = self[1]
  local sig = string.lower(l0.eventSignal or "")
  local F = Globals.FREEROAM
  if sig == "hud_toggle" then
    if F.HUD_Enabled == 1 then
      F.HUD_Enabled = 0
      U_Notify("GTA HUD off", 2)
    else
      F.HUD_Enabled = 1
      self.Applied = {}
      U_Notify("GTA HUD on", 2)
    end
  elseif sig == "hud_peek" and F.HUD_Enabled == 1 then
    self.Peek = F.HUD_PeekTime
    local cash = U_Cash()
    local h, m = GetTimeOfDayHour(), GetTimeOfDayMinute()
    local status = "Clean"
    if self:Wanted() then status = "[CSS_RED]WANTED[CSS_END]" end
    if F.CCTV_Identified ~= nil and F.CCTV_Identified > 0 then status = "[CSS_RED]Identified by CCTV[CSS_END]" end
    U_Notify(string.format("<font size='32'>%s</font>\n<font size='24'>%02d:%02d   |   %s</font>",
      cash and U_Money(cash) or "", tonumber(h) or 0, tonumber(m) or 0, status), F.HUD_PeekTime)
  end
end

-- error-logging wrappers for engine callbacks
function export:Loop(...) local g = self._graph or self; ADDON_SAFE("Loop", g.Loop_Body, self, ...) end
function export:KeyPressed(...) local g = self._graph or self; ADDON_SAFE("KeyPressed", g.KeyPressed_Body, self, ...) end

_compilerVersion = 4
