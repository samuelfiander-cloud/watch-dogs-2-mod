-- *****************************************************************************************
--
--		SCRIPT			:	houses.lua
--		DESCRIPTION		:	Buyable houses add-on for WD2 Extended.
--							WD2E's Smart House, Thruss Penthouse and CEO House
--							interiors stay locked until you buy them.
--
--		KEYBOARD		:	H (tap)  = buy the house you are at / set your home spawn point
--							H (hold) = travel to your home
--		GAMEPAD			:	LB + D-pad Left  = buy / set home spawn point
--							LB + D-pad Right = travel home
--
--		Ownership is saved to WD2_Houses.txt next to WD2E_Config.txt.
--
--		POLICE RAIDS	:	Identified by CCTV (cctv.lua) and you own a house? The police
--							know where you live: no travelling home, and if you go home
--							while they're watching, they move in after a short warning.
--
-- *****************************************************************************************

export = {}

local function ADDON_LOG(msg)
  if AddonLog ~= nil then AddonLog("[Houses] " .. msg) else print("Houses: " .. msg) end
end

local function ADDON_SAFE(name, fn, ...)
  if AddonSafe ~= nil then return AddonSafe("Houses " .. name, fn, ...) end
  local ok, err = pcall(fn, ...)
  if not ok then print("Houses ERROR in " .. name .. ": " .. tostring(err)) end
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

local CASH_CHUNK = 30000
local REMOVE_CASH_ITEM = "Items.12645602516295515460" --WD2E's "Remove Cash" reward, takes $30,000
local BOUGHT_SOUND = "soundbinary/2956026554.bnk"      --WD2E's "Bought" sound

local HOUSES = {
  { id = "SmartHouse", name = "Smart House", interior = "Smart House",
    x = 1552.020752, y = 1294.847900, z = 156.008011, check = "3D", radius = 60,
    mission = "MissionList.-9223372027348597470", missionName = "Lord of the Wi-Fis", price = 150000 },
  { id = "ThrussPenthouse", name = "Thruss Penthouse", interior = "Thruss Penthouse",
    x = 5.521526, y = 263.492798, z = 0, check = "2D", radius = 90,
    mission = "MissionList.-9223372026898251315", missionName = "Compromised Candidate", price = 240000 },
  { id = "CEOHouse", name = "CEO House", interior = "CEO House",
    x = 1479.131958, y = 1485.120850, z = 137.757599, check = "3D", radius = 60,
    mission = "MissionList.-9223372000673178674", missionName = "Home Investigation (Human Conditions DLC)", price = 300000, dlc2 = true },
}

local function H_Default(name, value)
  if Globals.FREEROAM[name] == nil then Globals.FREEROAM[name] = value end
end

local function H_Notify(msg, seconds)
  ADDON_LOG("notify: " .. tostring(msg))
  ADDON_SHOW("<font size='25'>[BULLETICON] REAL ESTATE [BULLETICON]\n" .. msg .. "</font>", seconds or 4)
  print("HOUSES: " .. msg)
end

local function H_Money(n)
  local s = tostring(math.floor(n))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  if out:sub(1, 1) == "," then out = out:sub(2) end
  return "$" .. out
end

local function H_Price(house)
  local p = Globals.FREEROAM["Houses_Price_" .. house.id] or house.price
  local chunks = math.max(1, math.ceil(p / CASH_CHUNK))
  return chunks * CASH_CHUNK, chunks
end

local function H_Distance(house)
  local e = GetLocalPlayerEntityId()
  local dx = house.x - GetEntityPosition(e, 0)
  local dy = house.y - GetEntityPosition(e, 1)
  if house.check == "2D" then return math.sqrt(dx * dx + dy * dy) end
  local dz = house.z - GetEntityPosition(e, 2)
  return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function H_StoryUnlocked(house)
  if house.dlc2 then
    return checkInteriorDLC2 ~= nil and checkInteriorDLC2(house.mission) == 1
  end
  return IsMissionPlayed(house.mission) == 1
end

local function H_SaveFilePath()
  local paths = { "WD2E_Config.txt", "../WD2E_Config.txt" }
  for _, p in ipairs(paths) do
    local f = io.open(p, "r")
    if f then
      f:close()
      return (p:gsub("WD2E_Config%.txt$", "WD2_Houses.txt"))
    end
  end
  return "WD2_Houses.txt"
end

local function H_PoliceOnYou()
  local F = Globals.FREEROAM
  return F.Felony_Combat == 1 or F.Felony_Search == 1 or F.Felony_Arrest == 1 or F.Felony_SFPD_State == 3
end

local function H_OwnsAny()
  for _, h in ipairs(HOUSES) do
    if Globals.FREEROAM.House_Owned[h.id] == 1 then return true end
  end
  return false
end

--Used by the patched interiors_core.lua: 1 = interior may load
HouseAccess = function(interiorName)
  if Globals.FREEROAM.Houses_Enabled ~= 1 then return 1 end
  for _, h in ipairs(HOUSES) do
    if h.interior == interiorName then
      if Globals.FREEROAM.House_Owned[h.id] == 1 then return 1 end
      return 0
    end
  end
  return 1
end

function export:LuaDependencies()
  return {}
end

function export:Create(cbox)
  cbox:RegisterGlobals("domino/freeroam/freeroam.globals.lua")
  cbox:RegisterBox("Domino/System/Timer_v2.lua")
  cbox:RegisterBox("Domino/System/inputlistenermonitor_cam.lua")
  cbox:RegisterBox("Domino/System/PlaySound_v2.lua")
end

function export:Init(cbox)
  local l0
  H_Default("Houses_Enabled", 1)
  H_Default("Houses_Price_SmartHouse", 150000)
  H_Default("Houses_Price_ThrussPenthouse", 240000)
  H_Default("Houses_Price_CEOHouse", 300000)
  H_Default("Raid_Enabled", 1)
  H_Default("Raid_Delay", 12)            --seconds of warning at home before police move in
  H_Default("Raid_StakeoutLinger", 120)  --seconds police keep watching after you stop being identified
  H_Default("Raid_HeatLevel", 3)
  H_Default("Raid_Cooldown", 120)        --seconds between raids
  if type(Globals.FREEROAM.House_Owned) ~= "table" then Globals.FREEROAM.House_Owned = {} end
  if type(Globals.FREEROAM.House_Spawn) ~= "table" then Globals.FREEROAM.House_Spawn = {} end

  self.SavePath = H_SaveFilePath()
  self:LoadOwnership()
  local houses = self
  HousesGiveAll = function() --used by the mod menu
    for _, h in ipairs(HOUSES) do Globals.FREEROAM.House_Owned[h.id] = 1 end
    houses:SaveOwnership()
  end
  self.Near = {}
  self.PendingCheck = nil
  self.Teleporting = 0
  self.Stakeout = 0
  self.RaidTimer = nil
  self.RaidHouse = nil
  self.RaidCooldown = 0
  self.WatchNotified = false

  --[0] 1 second proximity loop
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

  --[1] teleport landing timer (gives physics back once the house has streamed in)
  self[1] = cbox:CreateBox("Domino/System/Timer_v2.lua")
  l0 = self[1]
  l0._graph = self
  l0.Out = DummyFunction
  l0.Started = DummyFunction
  l0.Stopped = DummyFunction
  l0.Paused = DummyFunction
  l0.Resumed = DummyFunction
  l0.TimeElapsed = self.Landed
  l0.LoopingEnded = DummyFunction
  l0.GotTime = DummyFunction

  --[2] keys
  self[2] = cbox:CreateBox("Domino/System/inputlistenermonitor_cam.lua")
  l0 = self[2]
  l0._graph = self
  l0.Out = DummyFunction
  l0.Enabled = DummyFunction
  l0.Disabled = DummyFunction
  l0.InputReceived = self.KeyPressed

  --[3] purchase sound
  self[3] = cbox:CreateBox("Domino/System/PlaySound_v2.lua")
  l0 = self[3]
  l0._graph = self
  l0.Out = DummyFunction
  l0.Started = DummyFunction
  l0.Finished = DummyFunction
end

function export:ShutDown()
  if self.Teleporting == 1 then SetPhysicsEnabled(GetLocalPlayerEntityId(), 1) end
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
  l0.Input = { "house_action", "house_gohome" }
  l0:Enable()
  l0 = self[0]
  l0.Seconds = 1
  l0:Start()
end

-- *****************************************************************************************
-- Saving
-- *****************************************************************************************

function export:LoadOwnership()
  local f = io.open(self.SavePath, "r")
  if not f then return end
  local src = f:read("*a")
  f:close()
  local chunk = loadstring(src, "@" .. self.SavePath)
  if chunk then
    local ok, err = pcall(chunk)
    if not ok then print("HOUSES: could not read save file: " .. tostring(err)) end
  end
  if type(Globals.FREEROAM.House_Owned) ~= "table" then Globals.FREEROAM.House_Owned = {} end
  if type(Globals.FREEROAM.House_Spawn) ~= "table" then Globals.FREEROAM.House_Spawn = {} end
end

function export:SaveOwnership()
  local lines = { "-- Buyable houses add-on save file. Delete it to reset all houses.",
                  "Globals.FREEROAM.House_Owned = {}", "Globals.FREEROAM.House_Spawn = {}" }
  for _, h in ipairs(HOUSES) do
    if Globals.FREEROAM.House_Owned[h.id] == 1 then
      lines[#lines + 1] = string.format("Globals.FREEROAM.House_Owned.%s = 1", h.id)
    end
    local s = Globals.FREEROAM.House_Spawn[h.id]
    if type(s) == "table" then
      lines[#lines + 1] = string.format("Globals.FREEROAM.House_Spawn.%s = {%.6f, %.6f, %.6f, %.3f}", h.id, s[1], s[2], s[3], s[4])
    end
  end
  if Globals.FREEROAM.House_HomeId ~= nil then
    lines[#lines + 1] = string.format("Globals.FREEROAM.House_HomeId = %q", Globals.FREEROAM.House_HomeId)
  end
  local f = io.open(self.SavePath, "w")
  if not f then
    H_Notify("[CSS_RED]Could not write " .. self.SavePath .. "[CSS_END]\nYour purchase will be lost when you quit.", 6)
    return false
  end
  f:write(table.concat(lines, "\n") .. "\n")
  f:close()
  return true
end

-- *****************************************************************************************
-- Loop: "for sale" / "welcome home" prompts
-- *****************************************************************************************

function export:Loop_Body()
  local l0
  self = self._graph
  l0 = self[0]
  l0.Seconds = 1
  l0:Start()
  if Globals.FREEROAM.Houses_Enabled ~= 1 then return end

  --check last purchase actually took the money
  if self.PendingCheck ~= nil then
    if GetCash() >= self.PendingCheck then
      H_Notify("[CSS_RED]Heads up:[CSS_END] the money for that house did not seem to leave your account.", 5)
    end
    self.PendingCheck = nil
  end

  self:RaidTick()

  for _, h in ipairs(HOUSES) do
    local inside = H_Distance(h) < h.radius
    if inside and not self.Near[h.id] then
      self.Near[h.id] = true
      if Globals.FREEROAM.House_Owned[h.id] == 1 then
        if self.RaidTimer == nil then --a stakeout warning matters more
          H_Notify("Welcome home: " .. h.name .. "\nTap H to set your spawn point here.", 4)
        end
      elseif H_StoryUnlocked(h) then
        H_Notify("[CSS_RED]FOR SALE[CSS_END]: " .. h.name .. "\n" .. H_Money(H_Price(h)) .. "  -  tap H to buy", 6)
      end
    elseif not inside and self.Near[h.id] then
      self.Near[h.id] = nil
    end
  end
end

-- *****************************************************************************************
-- Keys
-- *****************************************************************************************

function export:KeyPressed_Body()
  local l0
  self = self._graph
  if Globals.FREEROAM.Houses_Enabled ~= 1 then return end
  l0 = self[2]
  local sig = string.lower(l0.eventSignal or "")
  if sig == "house_action" then
    self:Action()
  elseif sig == "house_gohome" then
    self:GoHome()
  end
end

function export:Action()
  for _, h in ipairs(HOUSES) do
    if H_Distance(h) < h.radius then
      if Globals.FREEROAM.House_Owned[h.id] == 1 then
        self:SetSpawn(h)
      else
        self:Buy(h)
      end
      return
    end
  end
end

function export:Buy(h)
  local l0
  if not H_StoryUnlocked(h) then
    H_Notify(h.name .. " is not on the market yet.\nFinish the story mission '" .. h.missionName .. "' first.", 5)
    return
  end
  local price, chunks = H_Price(h)
  local cash = GetCash()
  if cash < price then
    H_Notify("Not enough cash for " .. h.name .. ".\nPrice " .. H_Money(price) .. ", you have " .. H_Money(cash) .. ".", 5)
    return
  end
  for i = 1, chunks do
    ExecuteReward_V2(GetLocalPlayerEntityId(), REMOVE_CASH_ITEM, 1)
  end
  self.PendingCheck = cash
  Globals.FREEROAM.House_Owned[h.id] = 1
  if Globals.FREEROAM.House_HomeId == nil then Globals.FREEROAM.House_HomeId = h.id end
  self:SetSpawn(h, true)
  SaveTheGame()
  l0 = self[3]
  l0.SoundId = BOUGHT_SOUND
  l0:Play()
  H_Notify("You bought the " .. h.name .. " for " .. H_Money(price) .. "!\nHold H anywhere to travel home.", 6)
end

-- *****************************************************************************************
-- Police raids (needs the CCTV add-on to identify you)
-- *****************************************************************************************

function export:PoliceWatching()
  if Globals.FREEROAM.Raid_Enabled ~= 1 then return false end
  local id = Globals.FREEROAM.CCTV_Identified
  return (id ~= nil and id > 0) or self.Stakeout > 0
end

function export:RaidTick()
  local F = Globals.FREEROAM
  if F.Raid_ClearNow == 1 then --mod menu: clear heat
    F.Raid_ClearNow = 0
    self.Stakeout = 0
    self.RaidTimer = nil
    self.WatchNotified = false
  end
  if F.Raid_Enabled ~= 1 then return end
  if self.RaidCooldown > 0 then self.RaidCooldown = self.RaidCooldown - 1 end

  local identified = F.CCTV_Identified ~= nil and F.CCTV_Identified > 0
  local owns = H_OwnsAny()
  if identified and owns then
    self.Stakeout = F.Raid_StakeoutLinger
    if not self.WatchNotified then
      self.WatchNotified = true
      H_Notify("[CSS_RED]Police know where you live.[CSS_END]\nThey're watching your home - stay away for a while.", 5)
    end
  elseif self.Stakeout > 0 then
    self.Stakeout = self.Stakeout - 1
    if self.Stakeout == 0 and self.RaidTimer == nil then
      self.WatchNotified = false
      H_Notify("Police stopped watching your home.", 3)
    end
  end

  --at one of your houses while they're watching?
  local here = nil
  for _, h in ipairs(HOUSES) do
    if F.House_Owned[h.id] == 1 and H_Distance(h) < h.radius then here = h; break end
  end

  if self.RaidTimer ~= nil then
    if here == nil then
      self.RaidTimer = nil
      H_Notify("You slipped away before they moved in.", 3)
    elseif H_PoliceOnYou() then
      self.RaidTimer = nil --already a chase going on
    else
      self.RaidTimer = self.RaidTimer - 1
      if self.RaidTimer <= 0 then
        self.RaidTimer = nil
        self.RaidCooldown = F.Raid_Cooldown
        H_Notify("[CSS_RED]POLICE RAID![CSS_END] They're moving in on the " .. here.name .. "!", 4)
        FelonyStartChase(GetLocalPlayerEntityId(), F.CCTV_PoliceFaction or 1, F.Raid_HeatLevel, F.CCTV_ChaseStart or 2)
      end
    end
  elseif here ~= nil and self:PoliceWatching() and self.RaidCooldown <= 0 and not H_PoliceOnYou() then
    self.RaidTimer = F.Raid_Delay
    self.RaidHouse = here.id
    H_Notify("[CSS_RED]Cops are staking out the " .. here.name .. "![CSS_END]\nGet out within " .. F.Raid_Delay .. "s or they move in.", 5)
  end
end

function export:SetSpawn(h, silent)
  local e = GetLocalPlayerEntityId()
  Globals.FREEROAM.House_Spawn[h.id] = { GetEntityPosition(e, 0), GetEntityPosition(e, 1), GetEntityPosition(e, 2), GetEntityAngle(e, 2) }
  Globals.FREEROAM.House_HomeId = h.id
  local saved = self:SaveOwnership()
  if not silent and saved then
    H_Notify("Spawn point set. " .. h.name .. " is now your home.\nHold H anywhere to come back here.", 4)
  end
end

function export:GoHome()
  local l0
  local id = Globals.FREEROAM.House_HomeId
  local s = id and Globals.FREEROAM.House_Spawn[id]
  if id == nil or Globals.FREEROAM.House_Owned[id] ~= 1 or type(s) ~= "table" then
    H_Notify("You don't own a home yet.", 3)
    return
  end
  if self.Teleporting == 1 then return end
  if Globals.FREEROAM.Wasted == 1 then return end
  if H_PoliceOnYou() then
    H_Notify("You can't go home with the police on your tail.", 3)
    return
  end
  if self:PoliceWatching() then
    H_Notify("[CSS_RED]Police are watching your home.[CSS_END]\nGoing there now would walk you straight into them.", 4)
    return
  end
  self.Teleporting = 1
  local e = GetLocalPlayerEntityId()
  SetPhysicsEnabled(e, 0)
  SetEntityPosition(e, s[1], s[2], s[3])
  SetEntityAngle(e, 0, 0, s[4])
  RealignCameraBehind(e)
  l0 = self[1]
  l0.Seconds = 2.5
  l0:Start()
end

function export:Landed_Body()
  local l0
  self = self._graph
  local id = Globals.FREEROAM.House_HomeId
  local s = id and Globals.FREEROAM.House_Spawn[id]
  local e = GetLocalPlayerEntityId()
  if type(s) == "table" then SetEntityPosition(e, s[1], s[2], s[3]) end
  SetPhysicsEnabled(e, 1)
  self.Teleporting = 0
end

-- error-logging wrappers for engine callbacks
function export:Loop(...) local g = self._graph or self; ADDON_SAFE("Loop", g.Loop_Body, self, ...) end
function export:Landed(...) local g = self._graph or self; ADDON_SAFE("Landed", g.Landed_Body, self, ...) end
function export:KeyPressed(...) local g = self._graph or self; ADDON_SAFE("KeyPressed", g.KeyPressed_Body, self, ...) end

_compilerVersion = 4
