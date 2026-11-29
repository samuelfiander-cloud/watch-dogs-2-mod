-- *****************************************************************************************
--
--		SCRIPT			:	underwater_swim.lua
--		DESCRIPTION		:	Experimental underwater swimming add-on for WD2 Extended.
--							Press the dive key while swimming to go under.
--							The script takes over Marcus' movement (physics off),
--							moves him in 3D, drives a chase camera, adds a screen
--							filter and a breath timer that pushes you back up.
--
--		KEYBOARD		:	B = dive / surface,  W/A/S/D = swim,  mouse = steer,
--							Space = up,  C or Left Ctrl = down,  Left Shift (hold) = fast
--		GAMEPAD			:	hold R3 = dive / surface,  left stick = swim,  right stick = steer,
--							RB = up,  LB = down,  hold L3 = fast
--
--		All settings can be overridden from WD2E_Config.txt, see README in the repo.
--
-- *****************************************************************************************

export = {}

local function UW_Default(name, value)
  if Globals.FREEROAM[name] == nil then
    Globals.FREEROAM[name] = value
  end
end

local function UW_Notify(msg, seconds)
  if isScripthookInstalled ~= nil and isScripthookInstalled() == 1 then
    ScriptHook.ShowNotification("<font size='25'>[BULLETICON] UNDERWATER [BULLETICON]\n" .. msg .. "</font>", seconds or 3)
  end
  print("UNDERWATER: " .. msg)
end

local function UW_Clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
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

  --Settings (only used when WD2E_Config.txt does not set them)
  UW_Default("Underwater_Enabled", 1)
  UW_Default("Underwater_Speed", 0.06)          --metres per frame
  UW_Default("Underwater_FastMultiplier", 2.2)  --Shift / L3
  UW_Default("Underwater_VerticalSpeed", 0.05)  --metres per frame for up / down keys
  UW_Default("Underwater_MaxDepth", 40)         --metres below the point where you dived
  UW_Default("Underwater_Breath", 45)           --seconds, 0 = unlimited
  UW_Default("Underwater_MouseSensitivity", 0.75)
  UW_Default("Underwater_PadSensitivity", 2.5)
  UW_Default("Underwater_InvertPadY", 0)
  UW_Default("Underwater_CameraDistance", 4.0)
  UW_Default("Underwater_CameraHeight", 0.8)
  UW_Default("Underwater_CameraFOV", 70)
  UW_Default("Underwater_BodyTilt", 0)          --degrees Marcus leans when swimming, try 60 or -60
  UW_Default("Underwater_Filter", "adrenaline_loop") --screen effect name, "" = none
  UW_Default("Underwater_WaterLevel", -9999)    -- -9999 = dive from wherever you are
  UW_Default("Underwater_ShowDebug", 1)         --show surface height when diving (helps tuning)
  Globals.FREEROAM.UnderwaterState = 0

  self.Diving = 0
  self.Frames = 0
  self.Fast = 0
  self.MoveForward = 0
  self.MoveRight = 0
  self.MoveUp = 0
  self.Yaw = 0
  self.Pitch = 0
  self.Breath = 0
  self.Camera = nil
  self.CameraArchetype = "{fa5e98d1-9887-491b-ad84-7c250e55c299}" --same free camera WD2E photo mode uses

  --[0] per-frame movement loop
  self[0] = cbox:CreateBox("Domino/System/Timer_v2.lua")
  l0 = self[0]
  l0._graph = self
  l0.Out = DummyFunction
  l0.Started = DummyFunction
  l0.Stopped = DummyFunction
  l0.Paused = DummyFunction
  l0.Resumed = DummyFunction
  l0.TimeElapsed = self.SwimLoop
  l0.LoopingEnded = DummyFunction
  l0.GotTime = DummyFunction

  --[1] once-per-second breath / effects loop
  self[1] = cbox:CreateBox("Domino/System/Timer_v2.lua")
  l0 = self[1]
  l0._graph = self
  l0.Out = DummyFunction
  l0.Started = DummyFunction
  l0.Stopped = DummyFunction
  l0.Paused = DummyFunction
  l0.Resumed = DummyFunction
  l0.TimeElapsed = self.BreathLoop
  l0.LoopingEnded = DummyFunction
  l0.GotTime = DummyFunction

  --[2] dive key (always listening)
  self[2] = cbox:CreateBox("Domino/System/inputlistenermonitor_cam.lua")
  l0 = self[2]
  l0._graph = self
  l0.Out = DummyFunction
  l0.Enabled = DummyFunction
  l0.Disabled = DummyFunction
  l0.InputReceived = self.TogglePressed

  --[3] swim controls (only while diving)
  self[3] = cbox:CreateBox("Domino/System/inputlistenermonitor_cam.lua")
  l0 = self[3]
  l0._graph = self
  l0.Out = DummyFunction
  l0.Enabled = DummyFunction
  l0.Disabled = DummyFunction
  l0.InputReceived = self.SwimInput
end

function export:ShutDown()
  if self.Diving == 1 then
    self:StopDive(0)
  end
  for k, v in pairs(self) do
    if type(v) == "table" and v.ShutDown ~= self.ShutDown and v ~= self._graph and v.ShutDown ~= nil then
      v:ShutDown()
    end
  end
end

function export:In()
  local l0
  l0 = self[2]
  l0.Player = GetLocalPlayerEntityId()
  l0.Input = "uw_toggle"
  l0:Enable()
end

function export:Event_Played()
end

-- *****************************************************************************************
-- Input
-- *****************************************************************************************

function export:TogglePressed()
  self = self._graph
  if Globals.FREEROAM.Underwater_Enabled ~= 1 then return end
  if self.Diving == 0 then
    self:StartDive()
  elseif self.Frames > 20 then
    self:StopDive(1)
  end
end

function export:SwimInput()
  local l0
  self = self._graph
  l0 = self[3]
  local sig = string.lower(l0.eventSignal or "")
  local speed = Globals.FREEROAM.Underwater_Speed
  local vspeed = Globals.FREEROAM.Underwater_VerticalSpeed

  if sig == "uw_exit" then
    if self.Frames > 20 then self:StopDive(1) end
  elseif sig == "uw_forward" then
    self.MoveForward = speed
  elseif sig == "uw_backward" then
    self.MoveForward = -speed
  elseif sig == "uw_left" then
    self.MoveRight = -speed
  elseif sig == "uw_right" then
    self.MoveRight = speed
  elseif sig == "uw_up" then
    self.MoveUp = vspeed
  elseif sig == "uw_down" then
    self.MoveUp = -vspeed
  elseif sig == "uw_fast_on" then
    self.Fast = 1
  elseif sig == "uw_fast_off" then
    self.Fast = 0
  elseif sig == "uw_mouse_move" then
    local sens = Globals.FREEROAM.Underwater_MouseSensitivity
    self.Yaw = self.Yaw - (l0.XAxisValue or 0) * sens
    self.Pitch = UW_Clamp(self.Pitch + (l0.YAxisValue or 0) * sens, -80, 80)
  elseif sig == "uw_pad_look" then
    local sens = Globals.FREEROAM.Underwater_PadSensitivity
    local y = l0.YAxisValue or 0
    if Globals.FREEROAM.Underwater_InvertPadY == 1 then y = -y end
    self.Yaw = self.Yaw - (l0.XAxisValue or 0) * sens
    self.Pitch = UW_Clamp(self.Pitch + y * sens, -80, 80)
  elseif sig == "uw_pad_move" then
    local x = l0.XAxisValue or 0
    local y = l0.YAxisValue or 0
    if math.abs(x) > 0.15 then self.MoveRight = x * speed end
    if math.abs(y) > 0.15 then self.MoveForward = y * speed end
  end
end

-- *****************************************************************************************
-- Start / stop
-- *****************************************************************************************

function export:StartDive()
  local l0
  local player = GetLocalPlayerEntityId()
  local px = GetEntityPosition(player, 0)
  local py = GetEntityPosition(player, 1)
  local pz = GetEntityPosition(player, 2)

  if Globals.FREEROAM.Wasted == 1 then return end

  local level = Globals.FREEROAM.Underwater_WaterLevel
  if level ~= -9999 then
    if math.abs(pz - level) > 3 then
      UW_Notify("You need to be swimming to dive.", 2)
      return
    end
    self.SurfaceZ = level
  else
    self.SurfaceZ = pz
  end

  self.Diving = 1
  self.Frames = 0
  self.Fast = 0
  self.MoveForward = 0
  self.MoveRight = 0
  self.MoveUp = 0
  self.PosX = px
  self.PosY = py
  self.PosZ = self.SurfaceZ - 1.5
  self.Yaw = GetEntityAngle(player, 2)
  self.Pitch = -20
  self.Breath = Globals.FREEROAM.Underwater_Breath
  Globals.FREEROAM.UnderwaterState = 1

  SetPhysicsEnabled(player, 0)
  SetEntityPosition(player, self.PosX, self.PosY, self.PosZ)

  --Chase camera
  RemoveEntity(self.Camera)
  self.Camera = SpawnEntityFromArchetype(self.CameraArchetype, px, py, pz + 2, 0, 0, self.Yaw)
  self:UpdateCamera()
  FixPlayerCamera(self.Camera, Globals.FREEROAM.Underwater_CameraFOV)

  --Swim controls
  PushPlayerActionMap("underwater_swim", "DominoOverlayControl")
  l0 = self[3]
  l0:Disable()
  l0.Player = player
  l0.Input = { "uw_exit", "uw_forward", "uw_backward", "uw_left", "uw_right", "uw_up", "uw_down",
               "uw_fast_on", "uw_fast_off", "uw_mouse_move", "uw_pad_look", "uw_pad_move" }
  l0:Enable()

  l0 = self[0]
  l0.Seconds = 0.0000001
  l0:Start()
  l0 = self[1]
  l0.Seconds = 1
  l0:Start()

  self:ApplyFilter()
  if Globals.FREEROAM.Underwater_ShowDebug == 1 then
    UW_Notify(string.format("Diving! Surface height %.2f", self.SurfaceZ), 3)
  else
    UW_Notify("Diving!", 2)
  end
end

function export:StopDive(showMessage)
  local l0
  local player = GetLocalPlayerEntityId()
  self.Diving = 0
  Globals.FREEROAM.UnderwaterState = 0

  l0 = self[3]
  l0:Disable()
  PopPlayerActionMap("underwater_swim")

  FreePlayerCamera()
  if self.Camera ~= nil then
    RemoveEntity(self.Camera)
    self.Camera = nil
  end

  --Put Marcus back on the surface before giving physics back
  SetEntityPosition(player, self.PosX or GetEntityPosition(player, 0), self.PosY or GetEntityPosition(player, 1), self.SurfaceZ or GetEntityPosition(player, 2))
  SetEntityAngle(player, 0, 0, self.Yaw or GetEntityAngle(player, 2))
  SetPhysicsEnabled(player, 1)
  RealignCameraBehind(player)

  if showMessage == 1 then UW_Notify("Surfaced.", 1) end
end

-- *****************************************************************************************
-- Loops
-- *****************************************************************************************

function export:SwimLoop()
  local l0
  self = self._graph
  if self.Diving ~= 1 then return end
  l0 = self[0]
  l0.Seconds = 0.0000001
  l0:Start()

  self.Frames = self.Frames + 1
  local player = GetLocalPlayerEntityId()
  local mult = 1
  if self.Fast == 1 then mult = Globals.FREEROAM.Underwater_FastMultiplier end

  --Direction from steering (same maths as WD2E photo mode)
  local pitch = math.rad(self.Pitch)
  local yaw = math.rad(self.Yaw + 90)
  local fx = math.cos(pitch) * math.cos(yaw)
  local fy = math.cos(pitch) * math.sin(yaw)
  local fz = math.sin(pitch)
  local rx = math.cos(yaw - math.pi / 2)
  local ry = math.sin(yaw - math.pi / 2)

  local f = self.MoveForward * mult
  local r = self.MoveRight * mult
  local u = self.MoveUp * mult
  self.PosX = self.PosX + fx * f + rx * r
  self.PosY = self.PosY + fy * f + ry * r
  self.PosZ = self.PosZ + fz * f + u

  --Limits
  local bottom = self.SurfaceZ - Globals.FREEROAM.Underwater_MaxDepth
  if self.PosZ < bottom then self.PosZ = bottom end
  if self.PosZ > self.SurfaceZ - 0.6 then
    if (f ~= 0 or u > 0) and self.Frames > 30 then
      self:StopDive(1) --swam up to the surface
      return
    end
    self.PosZ = self.SurfaceZ - 0.6
  end

  SetEntityPosition(player, self.PosX, self.PosY, self.PosZ)
  local tilt = 0
  if f ~= 0 then tilt = Globals.FREEROAM.Underwater_BodyTilt end
  SetEntityAngle(player, tilt, 0, self.Yaw)

  self:UpdateCamera()
  FixPlayerCamera(self.Camera, Globals.FREEROAM.Underwater_CameraFOV)

  --Consume movement, keys re-send every frame while held
  self.MoveForward = 0
  self.MoveRight = 0
  self.MoveUp = 0
end

function export:BreathLoop()
  local l0
  self = self._graph
  if self.Diving ~= 1 then return end
  l0 = self[1]
  l0.Seconds = 1
  l0:Start()

  if Globals.FREEROAM.Wasted == 1 then
    self:StopDive(0)
    return
  end

  self:ApplyFilter()

  if Globals.FREEROAM.Underwater_Breath > 0 then
    self.Breath = self.Breath - 1
    if self.Breath == 10 then
      UW_Notify("[CSS_RED]Running out of air![CSS_END] 10 seconds left", 2)
    elseif self.Breath == 5 then
      UW_Notify("[CSS_RED]5 seconds of air left![CSS_END]", 2)
    elseif self.Breath <= 0 then
      UW_Notify("Out of air!", 2)
      self:StopDive(0)
    end
  end
end

function export:ApplyFilter()
  local fx = Globals.FREEROAM.Underwater_Filter
  if fx ~= nil and fx ~= "" then
    StartPostFxOnPlayer(GetLocalPlayerEntityId(), fx, self, "Event_Played")
  end
end

function export:UpdateCamera()
  if self.Camera == nil then return end
  local dist = Globals.FREEROAM.Underwater_CameraDistance
  local pitch = math.rad(self.Pitch)
  local yaw = math.rad(self.Yaw + 90)
  local cx = self.PosX - math.cos(pitch) * math.cos(yaw) * dist
  local cy = self.PosY - math.cos(pitch) * math.sin(yaw) * dist
  local cz = self.PosZ - math.sin(pitch) * dist + Globals.FREEROAM.Underwater_CameraHeight
  SetEntityPosition(self.Camera, cx, cy, cz)
  SetEntityAngle(self.Camera, self.Pitch % 360, 0, self.Yaw)
end

_compilerVersion = 4
