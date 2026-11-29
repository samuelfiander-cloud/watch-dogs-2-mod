  --ADD-ONS COMMON: log file shared by all add-ons (WD2_Addons_log.txt next to WD2E_Config.txt)
  if AddonLog == nil then
    AddonLogPath = "WD2_Addons_log.txt"
    for _, p in ipairs({ "WD2E_Config.txt", "../WD2E_Config.txt" }) do
      local cf = io.open(p, "r")
      if cf then cf:close(); AddonLogPath = (p:gsub("WD2E_Config%.txt$", "WD2_Addons_log.txt")); break end
    end
    local lf = io.open(AddonLogPath, "w")
    if lf then lf:write("WD2E add-ons log, started " .. os.date() .. "\n"); lf:close() end
    AddonLogCounts = {}
    AddonLog = function(msg)
      print("ADDON: " .. tostring(msg))
      local f = io.open(AddonLogPath, "a")
      if f then f:write(os.date("%H:%M:%S ") .. tostring(msg) .. "\n"); f:close() end
    end
    --run fn safely; log the first few errors of each kind instead of breaking the script
    AddonSafe = function(name, fn, ...)
      local ok, err = pcall(fn, ...)
      if not ok then
        AddonLogCounts[name] = (AddonLogCounts[name] or 0) + 1
        if AddonLogCounts[name] <= 3 then AddonLog("ERROR in " .. name .. ": " .. tostring(err)) end
      end
      return ok, err
    end
  end
  AddonLog("WD2E loaded. Scripthook detected = " .. tostring(Globals.FREEROAM.Scripthook_Activated) ..
           ", Scripthook setting = " .. tostring(Globals.FREEROAM.Scripthook_Compatibility))
