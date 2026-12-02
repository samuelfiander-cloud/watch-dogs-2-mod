-- *****************************************************************************************
--
--		SCRIPT			:	menu.lua
--		DESCRIPTION		:	Mod menu (trainer) for WD2 Extended. Needs Nomad Scripthook to see it.
--
--		OPEN / CLOSE	:	F7   |  gamepad: LB + D-pad Up
--		NAVIGATE		:	Up / Down arrows, Enter = select, Backspace = close
--							gamepad: D-pad Up / Down, A = select, B = close
--
-- *****************************************************************************************

export = {}

local function ADDON_LOG(msg)
  if AddonLog ~= nil then AddonLog("[Menu] " .. msg) else print("MENU: " .. msg) end
end

local function ADDON_SAFE(name, fn, ...)
  if AddonSafe ~= nil then return AddonSafe("Menu " .. name, fn, ...) end
  local ok, err = pcall(fn, ...)
  if not ok then print("MENU ERROR in " .. name .. ": " .. tostring(err)) end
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

local MAX_FOLLOWERS = 37682800                     --WD2E's own "max level" value
local FOLLOWERS_10K = "Items.9223372077818398534"  --10,000 followers reward
local CASH_10K = "Items.9223372048779332320"       --$10,000 reward
local TICK = 0.25

local function M_Notify(msg, seconds)
  ADDON_LOG("notify: " .. tostring(msg))
  ADDON_SHOW(msg, seconds or 2)
end

local function M_Followers()
  if GetFollowers == nil then return 0 end
  local ok, v = pcall(GetFollowers)
  return ok and (tonumber(v) or 0) or 0
end

local function M_Number(n)
  local s = tostring(math.floor(n))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  if out:sub(1, 1) == "," then out = out:sub(2) end
  return out
end

function export:LuaDependencies()
  return {}
end

function export:Create(cbox)
  cbox:RegisterGlobals("domino/freeroam/freeroam.globals.lua")
  cbox:RegisterBox("Domino/System/Timer_v2.lua")
  cbox:RegisterBox("Domino/System/inputlistenermonitor_cam.lua")
  cbox:RegisterBox("Domino/System/PawnHealthController.lua")
end

function export:Init(cbox)
  local l0
  self.Open = false
  self.Sel = 1
  self.Ticks = 0
  self.LastKey, self.LastKeyTime = nil, -1
  self.GodMode = false
  self.NoPolice = false
  self.CashLeft = 0
  self.FollowersLeft = 0
  self.MaxLevelRun = false

  self.Items = {
    { label = "God mode",                 kind = "toggle", get = function(s) return s.GodMode end,  set = function(s, v) s:SetGodMode(v) end },
    { label = "Infinite ammo",            kind = "toggle", flag = "Trainer_InfiniteAmmo" },
    { label = "No recoil",                kind = "toggle", flag = "Trainer_NoRecoil" },
    { label = "Infinite drone/jumper battery", kind = "toggle", flag = "Trainer_InfiniteBattery" },
    { label = "No drone cooldown",        kind = "toggle", flag = "Trainer_DroneCooldown" },
    { label = "Never wanted (no police)", kind = "toggle", get = function(s) return s.NoPolice end, set = function(s, v) s.NoPolice = v end },
    { label = "Clear police heat + CCTV", kind = "action", run = function(s) s:ClearHeat() end },
    { label = "+$100,000",                kind = "action", run = function(s) s.CashLeft = s.CashLeft + 10; M_Notify("Adding $100,000...", 2) end },
    { label = "+100,000 followers (XP)",  kind = "action", run = function(s) s.FollowersLeft = s.FollowersLeft + 10; M_Notify("Adding 100,000 followers...", 2) end },
    { label = "Max level: all research points (for every skill)", kind = "action", run = function(s) s:ToggleMaxLevel() end },
    { label = "Own every house",          kind = "action", run = function(s) s:AllHouses() end },
    { label = "Close menu",               kind = "action", run = function(s) s:Close() end },
  }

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
  if self.Open then ADDON_SAFE("close", PopPlayerActionMap, "addon_menu") end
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
  self.Welcome = 8 --show the 'loaded' message a couple of seconds after start
  l0 = self[1]
  l0.Player = GetLocalPlayerEntityId()
  l0.Input = { "menu_toggle", "menu_up", "menu_down", "menu_select", "menu_back" }
  l0:Enable()
  l0 = self[0]
  l0.Seconds = TICK
  l0:Start()
end

-- *****************************************************************************************
-- Menu
-- *****************************************************************************************

function export:IsOn(item)
  if item.flag then return Globals.FREEROAM[item.flag] == true end
  return item.get(self) == true
end

function export:Show()
  local lines = { "<font size='26'>[BULLETICON] MOD MENU [BULLETICON]</font><font size='20'>" }
  for i, it in ipairs(self.Items) do
    local text = it.label
    if it.kind == "toggle" then text = text .. ":  " .. (self:IsOn(it) and "ON" or "off") end
    if it.label:find("Max level") and self.MaxLevelRun then text = text .. "  (running - select to stop)" end
    if i == self.Sel then
      lines[#lines + 1] = "[CSS_RED]>  " .. text .. "[CSS_END]"
    else
      lines[#lines + 1] = "    " .. text
    end
  end
  lines[#lines + 1] = "</font>"
  M_Notify(table.concat(lines, "\n"), 3)
end

function export:Close()
  if not self.Open then return end
  self.Open = false
  ADDON_SAFE("pop layer", PopPlayerActionMap, "addon_menu")
  M_Notify("Mod menu closed", 1)
end

function export:KeyPressed()
  local box = self
  self = self._graph
  local sig = string.lower(box.eventSignal or "")
  --the same key can arrive from two key maps: ignore an instant repeat
  local now = (os ~= nil and os.clock ~= nil) and os.clock() or self.Ticks
  if sig == self.LastKey and now - self.LastKeyTime < 0.05 then return end
  self.LastKey, self.LastKeyTime = sig, now

  if sig == "menu_toggle" then
    if self.Open then self:Close() else
      self.Open = true
      ADDON_SAFE("push layer", PushPlayerActionMap, "addon_menu", "DominoOverlayControl")
      self:Show()
    end
    return
  end
  if not self.Open then return end
  if sig == "menu_up" then
    self.Sel = self.Sel - 1
    if self.Sel < 1 then self.Sel = #self.Items end
    self:Show()
  elseif sig == "menu_down" then
    self.Sel = self.Sel + 1
    if self.Sel > #self.Items then self.Sel = 1 end
    self:Show()
  elseif sig == "menu_back" then
    self:Close()
  elseif sig == "menu_select" then
    local it = self.Items[self.Sel]
    if it.kind == "toggle" then
      local v = not self:IsOn(it)
      if it.flag then Globals.FREEROAM[it.flag] = v else it.set(self, v) end
      ADDON_LOG(it.label .. " = " .. tostring(v))
    else
      it.run(self)
    end
    if self.Open then self:Show() end
  end
end

-- *****************************************************************************************
-- Cheats
-- *****************************************************************************************

function export:Health(method)
  local b = Boxes[PathID("Domino/System/PawnHealthController.lua")]
  b.Pawn = GetLocalPlayerEntityId()
  b.PawnList = nil
  b._graph = self
  b.Out = DummyFunction
  b[method](b)
end

function export:SetGodMode(on)
  self.GodMode = on
  ADDON_SAFE("god mode", self.Health, self, on and "SetInvincible" or "UnsetInvincible")
end

function export:ClearHeat()
  local F = Globals.FREEROAM
  if FelonyForceVanishAll ~= nil then ADDON_SAFE("vanish", FelonyForceVanishAll) end
  F.CCTV_Identified = 0
  F.CCTV_ClearNow = 1   --cctv.lua drops its open reports
  F.Raid_ClearNow = 1   --houses.lua ends any stakeout
  M_Notify("Police heat, CCTV reports and stakeouts cleared.", 2)
end

function export:ToggleMaxLevel()
  if self.MaxLevelRun then
    self.MaxLevelRun = false
    M_Notify("Max level stopped at " .. M_Number(M_Followers()) .. " followers.", 3)
  elseif M_Followers() >= MAX_FOLLOWERS then
    M_Notify("Already at max level. Spend your research points in the skill menu.", 3)
  else
    self.MaxLevelRun = true
    self.MaxLevelGiven = 0
    self.MaxLevelLast = M_Followers()
    M_Notify("Levelling up to max... (about 2 minutes, select again to stop)", 4)
  end
end

function export:AllHouses()
  if HousesGiveAll == nil then
    M_Notify("Houses add-on isn't running.", 2)
    return
  end
  HousesGiveAll()
  M_Notify("You now own every house.", 2)
end

function export:Loop()
  local l0
  local box = self
  self = self._graph
  l0 = self[0]
  l0.Seconds = TICK
  l0:Start()
  ADDON_SAFE("loop", self.Step, self)
end

function export:Step()
  local F = Globals.FREEROAM
  self.Ticks = self.Ticks + 1
  local player = GetLocalPlayerEntityId()

  --god mode: re-apply every 3 s (dying, respawning or cutscenes can reset it)
  if self.GodMode and self.Ticks % 12 == 0 then
    self:Health("SetInvincible")
  end

  --never wanted
  if self.NoPolice and (F.Felony_Combat == 1 or F.Felony_Search == 1 or F.Felony_Arrest == 1) then
    if FelonyForceVanishAll ~= nil then FelonyForceVanishAll() end
  end

  --money / followers, a few rewards per tick so the game isn't flooded
  if self.CashLeft > 0 then
    ExecuteReward_V2(player, CASH_10K, 1)
    self.CashLeft = self.CashLeft - 1
  end
  if self.FollowersLeft > 0 then
    for i = 1, math.min(5, self.FollowersLeft) do
      ExecuteReward_V2(player, FOLLOWERS_10K, 1)
      self.FollowersLeft = self.FollowersLeft - 1
    end
  end
  if self.MaxLevelRun then
    local f = M_Followers()
    if f >= MAX_FOLLOWERS then
      self.MaxLevelRun = false
      if SaveTheGame ~= nil then SaveTheGame() end
      M_Notify("MAX LEVEL! Open the skill menu and unlock everything.", 5)
    else
      for i = 1, 10 do ExecuteReward_V2(player, FOLLOWERS_10K, 1) end
      self.MaxLevelGiven = self.MaxLevelGiven + 10
      if self.Ticks % 20 == 0 then
        --safety: stop if followers aren't going up, or after far more than max should need
        if f <= self.MaxLevelLast or self.MaxLevelGiven > 5000 then
          self.MaxLevelRun = false
          ADDON_LOG("max level stopped: followers " .. f .. ", rewards given " .. self.MaxLevelGiven)
          M_Notify("Levelling stopped - followers aren't going up (" .. M_Number(f) .. ").", 4)
        else
          self.MaxLevelLast = f
          M_Notify(string.format("Levelling up... %d%%", math.floor(f * 100 / MAX_FOLLOWERS)), 2)
        end
      end
    end
  end

  if self.Welcome ~= nil then
    self.Welcome = self.Welcome - 1
    if self.Welcome <= 0 then
      self.Welcome = nil
      M_Notify("<font size='24'>[BULLETICON] WD2E add-ons loaded [BULLETICON]</font>\nF7 = mod menu", 6)
    end
  end

  --keep the menu on screen while open
  if self.Open and self.Ticks % 10 == 0 then self:Show() end
end

_compilerVersion = 4
