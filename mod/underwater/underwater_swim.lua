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
--							Insert + B = emergency reset (if a dive ever gets stuck)
--		GAMEPAD			:	hold R3 = dive / surface,  left stick = swim,  right stick = steer,
--							RB = up,  LB = down,  hold L3 = fast
--
--		All settings can be overridden from WD2E_Config.txt, see README in the repo.
--
-- *****************************************************************************************

export = {}

local function LOG(msg)
  if AddonLog ~= nil then AddonLog("[Underwater] " .. msg) else print("UNDERWATER: " .. msg) end
end

local function SAFE(name, fn, ...)
  if AddonSafe ~= nil then return AddonSafe("Underwater " .. name, fn, ...) end
  local ok, err = pcall(fn, ...)
  if not ok then print("UNDERWATER ERROR in " .. name .. ": " .. tostring(err)) end
  return ok, err
end


local function UW_Default(name, value)
  if Globals.FREEROAM[name] == nil then
    Globals.FREEROAM[name] = value
  end
end

local function UW_Notify(msg, seconds)
  if isScripthookInstalled ~= nil and isScripthookInstalled() == 1 then
    ScriptHook.ShowNotification("<font size='25'>[BULLETICON] UNDERWATER [BULLETICON]\n" .. msg .. "</font>", seconds or 3)
  end
  LOG("notify: " .. msg)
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
  cbox:RegisterBox("Domino/System/PlayerPostFXController.lua")
end

function export:Init(cbox)
  local l0

  --Settings (only used when WD2E_Config.txt does not set them)
  UW_Default("Underwater_Enabled", 1)
  UW_Default("Underwater_Speed", 0.06)          --metres per frame
  UW_Default("Underwater_FastMultiplier", 2.2)  --Shift / L3
  UW_Default("Underwater_VerticalSpeed", 0.05)  --metres per frame for up / down keys
  UW_Default("Underwater_MaxDepth", 15)         --metres below the point where you dived (seabed is missing in places)
  UW_Default("Underwater_Breath", 45)           --seconds, 0 = unlimited
  UW_Default("Underwater_MouseSensitivity", 0.75)
  UW_Default("Underwater_PadSensitivity", 2.5)
  UW_Default("Underwater_InvertPadY", 0)
  UW_Default("Underwater_CameraDistance", 4.0)
  UW_Default("Underwater_CameraHeight", 0.8)
  UW_Default("Underwater_CameraFOV", 70)
  UW_Default("Underwater_BodyTilt", 0)          --degrees Marcus leans when swimming, try 60 or -60
  UW_Default("Underwater_Filter", "underwater_murky") --screen effect name, "" = none
  UW_Default("Underwater_FilterRetrigger", 0)   --1 = re-start the effect every second (for game effects that end quickly)
  UW_Default("Underwater_InvertPadMoveY", 0)
  UW_Default("Underwater_WaterLevel", -9999)    -- -9999 = dive from wherever you are
  UW_Default("Underwater_ShowDebug", 1)         --show surface height when diving (helps tuning)
  UW_Default("Underwater_CameraSmoothing", 0.35) --0..1, lower = smoother but laggier camera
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
  self.Seconds = 0
  self.LastFrames = 0
  self.DeadTicks = 0
  self.PadMoveX, self.PadMoveY, self.PadLookX, self.PadLookY = 0, 0, 0, 0
  self.MouseX, self.MouseY = 0, 0
  self.FilterOn = false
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

  --[4] murky water screen effect
  self[4] = cbox:CreateBox("Domino/System/PlayerPostFXController.lua")
  l0 = self[4]
  l0._graph = self
  l0.Played = DummyFunction
  l0.Stopped = DummyFunction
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
  l0.Input = { "uw_toggle", "uw_reset" }
  l0:Enable()
  LOG("ready")
end

function export:Event_Played()
end

-- *****************************************************************************************
-- Input
-- *****************************************************************************************

function export:CanExit()
  return self.Frames > 20 or self.Seconds >= 1
end

function export:TogglePressed()
  local box = self
  self = self._graph
  local sig = string.lower(box.eventSignal or "uw_toggle")
  if sig == "uw_reset" then
    LOG("emergency reset pressed (diving=" .. tostring(self.Diving) .. ")")
    self:StopDive(1)
    return
  end
  if Globals.FREEROAM.Underwater_Enabled ~= 1 then return end
  if self.Diving == 0 then
    self:StartDive()
  elseif self:CanExit() then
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
    if self.Diving == 1 and self:CanExit() then self:StopDive(1) end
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
  --sticks and mouse: keep the latest value, applied once per frame in SwimStep
  --(the same input can arrive from two key maps in one frame)
  elseif sig == "uw_mouse_move" then
    self.MouseX, self.MouseY = l0.XAxisValue or 0, l0.YAxisValue or 0
  elseif sig == "uw_pad_look" then
    self.PadLookX, self.PadLookY = l0.XAxisValue or 0, l0.YAxisValue or 0
  elseif sig == "uw_pad_move" then
    self.PadMoveX, self.PadMoveY = l0.XAxisValue or 0, l0.YAxisValue or 0
  end
end

-- *****************************************************************************************
-- Start / stop
-- *****************************************************************************************

function export:StartDive()
  local ok = SAFE("StartDive", self.StartDiveInner, self)
  if not ok then
    UW_Notify("[CSS_RED]Dive failed to start.[CSS_END] Details in WD2_Addons_log.txt", 4)
    self:StopDive(0) --undo whatever got done
  end
end

function export:StartDiveInner()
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
  LOG(string.format("dive start at %.2f %.2f %.2f", px, py, pz))

  self.Diving = 1
  self.Frames = 0
  self.Seconds = 0
  self.LastFrames = 0
  self.DeadTicks = 0
  self.Fast = 0
  self.MoveForward = 0
  self.MoveRight = 0
  self.MoveUp = 0
  self.StartX, self.StartY, self.StartZ = px, py, pz
  self.PosX = px
  self.PosY = py
  self.PosZ = self.SurfaceZ - 1.5
  self.Yaw = GetEntityAngle(player, 2)
  self.Pitch = -20
  self.Breath = Globals.FREEROAM.Underwater_Breath
  Globals.FREEROAM.UnderwaterState = 1

  --1) controls + loops first, so movement and the exit key always work
  SAFE("push key layer", PushPlayerActionMap, "underwater_swim", "DominoOverlayControl")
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

  --2) take over Marcus
  SetPhysicsEnabled(player, 0)
  SetEntityPosition(player, self.PosX, self.PosY, self.PosZ)

  --3) chase camera (optional: if it fails we keep the game camera)
  local camOk = SAFE("camera", function()
    if self.Camera ~= nil then RemoveEntity(self.Camera) end
    self.Camera = SpawnEntityFromArchetype(self.CameraArchetype, px, py, pz + 2, 0, 0, self.Yaw)
    self.CamX, self.CamY, self.CamZ = nil, nil, nil
    self:UpdateCamera()
    FixPlayerCamera(self.Camera, Globals.FREEROAM.Underwater_CameraFOV)
  end)
  if not camOk then self.Camera = nil end

  SAFE("filter", self.ApplyFilter, self)
  if Globals.FREEROAM.Underwater_ShowDebug == 1 then
    UW_Notify(string.format("Diving! Surface height %.2f", self.SurfaceZ), 3)
  else
    UW_Notify("Diving!", 2)
  end
end

function export:StopDive(showMessage)
  local l0
  local player = GetLocalPlayerEntityId()
  local wasDiving = self.Diving == 1
  self.Diving = 0
  Globals.FREEROAM.UnderwaterState = 0

  --every step on its own so one failure can't leave you stuck
  SAFE("stop: listener", function() self[3]:Disable() end)
  SAFE("stop: key layer", PopPlayerActionMap, "underwater_swim")
  SAFE("stop: camera", function()
    FreePlayerCamera()
    if self.Camera ~= nil then
      RemoveEntity(self.Camera)
      self.Camera = nil
    end
  end)
  if wasDiving then
    --back on the surface where you are, facing the way you swam
    SAFE("stop: position", function()
      SetEntityPosition(player, self.PosX or GetEntityPosition(player, 0), self.PosY or GetEntityPosition(player, 1), self.SurfaceZ or GetEntityPosition(player, 2))
      SetEntityAngle(player, 0, 0, self.Yaw or GetEntityAngle(player, 2))
    end)
  end
  SAFE("stop: filter", self.StopFilter, self)
  SAFE("stop: physics", SetPhysicsEnabled, player, 1)
  SAFE("stop: realign", RealignCameraBehind, player)
  LOG("dive stopped (was diving=" .. tostring(wasDiving) .. ", frames=" .. tostring(self.Frames) .. ")")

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
  SAFE("SwimLoop", self.SwimStep, self)
end

function export:ApplySticks()
  local F = Globals.FREEROAM
  --mouse
  if self.MouseX ~= 0 or self.MouseY ~= 0 then
    self.Yaw = self.Yaw - self.MouseX * F.Underwater_MouseSensitivity
    self.Pitch = UW_Clamp(self.Pitch + self.MouseY * F.Underwater_MouseSensitivity, -80, 80)
  end
  --right stick: steer
  local lx, ly = self.PadLookX, self.PadLookY
  if F.Underwater_InvertPadY == 1 then ly = -ly end
  if math.abs(lx) > 0.12 then self.Yaw = self.Yaw - lx * F.Underwater_PadSensitivity end
  if math.abs(ly) > 0.12 then self.Pitch = UW_Clamp(self.Pitch + ly * F.Underwater_PadSensitivity, -80, 80) end
  --left stick: swim
  local mx, my = self.PadMoveX, self.PadMoveY
  if F.Underwater_InvertPadMoveY == 1 then my = -my end
  local speed = F.Underwater_Speed
  if math.abs(mx) > 0.15 then self.MoveRight = mx * speed end
  if math.abs(my) > 0.15 then self.MoveForward = my * speed end
  --mouse deltas are per event; sticks keep sending while held
  self.MouseX, self.MouseY = 0, 0
  self.PadLookX, self.PadLookY, self.PadMoveX, self.PadMoveY = 0, 0, 0, 0
end

function export:SwimStep()
  self.Frames = self.Frames + 1
  self:ApplySticks()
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

  if self.Camera ~= nil then
    self:UpdateCamera()
    FixPlayerCamera(self.Camera, Globals.FREEROAM.Underwater_CameraFOV)
  end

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
  self.Seconds = self.Seconds + 1

  if Globals.FREEROAM.Wasted == 1 then
    self:StopDive(0)
    return
  end

  --watchdog: the per-frame loop must be running
  if self.Frames == self.LastFrames then
    self.DeadTicks = self.DeadTicks + 1
    LOG("swim loop not running (frames=" .. self.Frames .. ", check " .. self.DeadTicks .. ")")
    if self.DeadTicks == 1 then
      SAFE("restart loop", function() local t = self[0]; t.Seconds = 0.0000001; t:Start() end)
    elseif self.DeadTicks >= 3 then
      UW_Notify("[CSS_RED]Dive stopped:[CSS_END] swim loop isn't running. Details in WD2_Addons_log.txt", 4)
      self:StopDive(0)
      return
    end
  else
    self.DeadTicks = 0
  end
  self.LastFrames = self.Frames

  SAFE("filter", self.ApplyFilter, self)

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
  if fx == nil or fx == "" then return end
  if Globals.FREEROAM.Underwater_FilterRetrigger == 1 then
    StartPostFxOnPlayer(GetLocalPlayerEntityId(), fx, self, "Event_Played")
  elseif not self.FilterOn then
    local b = self[4]
    b.PlayerEntity = GetLocalPlayerEntityId()
    b.SequenceName = fx
    b:StartPostFX()
    self.FilterOn = true
  end
end

function export:StopFilter()
  if self.FilterOn then
    self.FilterOn = false
    self[4]:StopPostFX()
  end
end

function export:UpdateCamera()
  if self.Camera == nil then return end
  local dist = Globals.FREEROAM.Underwater_CameraDistance
  local pitch = math.rad(self.Pitch)
  local yaw = math.rad(self.Yaw + 90)
  local tx = self.PosX - math.cos(pitch) * math.cos(yaw) * dist
  local ty = self.PosY - math.cos(pitch) * math.sin(yaw) * dist
  local tz = self.PosZ - math.sin(pitch) * dist + Globals.FREEROAM.Underwater_CameraHeight
  --smooth the camera to hide stutter
  local a = UW_Clamp(Globals.FREEROAM.Underwater_CameraSmoothing or 1, 0.05, 1)
  if self.CamX == nil then
    self.CamX, self.CamY, self.CamZ = tx, ty, tz
  else
    self.CamX = self.CamX + (tx - self.CamX) * a
    self.CamY = self.CamY + (ty - self.CamY) * a
    self.CamZ = self.CamZ + (tz - self.CamZ) * a
  end
  SetEntityPosition(self.Camera, self.CamX, self.CamY, self.CamZ)
  SetEntityAngle(self.Camera, self.Pitch % 360, 0, self.Yaw)
end

_compilerVersion = 4
