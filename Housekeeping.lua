-- AetherGuide/Housekeeping.lua
-- Looking after the add-on itself (roadmap, 4.0):
--   * Command help: a mistyped /ag command gets "Did you mean ...?".
--   * /ag perf: memory used, the parts that are loaded, and frame time when a
--     calibration session is running. Since 4.5 also processor time (CPU),
--     when the game's script profiling is on (it's off by default because it
--     slows every add-on a little; /ag perf says how to turn it on and off).
--   * /ag wipe: removes all of AetherGuide's saved data and reloads, after
--     you confirm with /ag wipe confirm.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local HK = {}
Engine.Housekeeping = HK

-- Commands UI.lua handles itself (the rest are in Engine.slashCommands).
HK.BUILT_IN = {
    "auto", "bug", "config", "discord", "export", "fgui", "gear", "help", "import", "inspect", "lock",
    "minimap", "rec", "reset", "rewards", "settings", "skip", "smart", "travel", "unskip", "validate",
}

-- Edit distance between two short words. Pure.
function HK.Distance(a, b)
    a, b = a:lower(), b:lower()
    local prev = {}
    for j = 0, #b do prev[j] = j end
    for i = 1, #a do
        local cur = { [0] = i }
        for j = 1, #b do
            local cost = a:sub(i, i) == b:sub(j, j) and 0 or 1
            cur[j] = math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
        end
        prev = cur
    end
    return prev[#b]
end

-- The command a mistyped word most likely meant, or nil.
function HK.Suggest(word, words)
    if type(word) ~= "string" or word == "" then return nil end
    word = word:lower()
    local best, bestD
    for _, w in ipairs(words) do
        local d = HK.Distance(word, w)
        -- A word that starts the same way counts as close ("alt" for "alts").
        if w:sub(1, #word) == word then d = math.min(d, 1) end
        if not bestD or d < bestD or (d == bestD and w < best) then best, bestD = w, d end
    end
    local allowed = #word <= 4 and 1 or 2
    if bestD and bestD <= allowed then return best end
    return nil
end

function HK:AllCommands()
    local words = {}
    for _, w in ipairs(self.BUILT_IN) do words[#words + 1] = w end
    for w, cmd in pairs(Engine.slashCommands or {}) do
        if not cmd.hidden then words[#words + 1] = w end
    end
    return words
end

-- Called by UI.lua for a command it doesn't know.
function Engine:SuggestCommand(raw)
    local word = type(raw) == "string" and raw:match("^(%S+)")
    local s = word and HK.Suggest(word, HK:AllCommands())
    if s then AetherGuide.Out((L["|cff66d9ffAetherGuide:|r did you mean |cffffd966/ag %s|r?"]):format(s)) end
    return s
end

---------------------------------------------------------------------------
-- /ag perf
---------------------------------------------------------------------------
function HK:PerfLines()
    local lines = {}
    if UpdateAddOnMemoryUsage and GetAddOnMemoryUsage then
        pcall(UpdateAddOnMemoryUsage)
        local total, parts = 0, {}
        local n = (C_AddOns and C_AddOns.GetNumAddOns and C_AddOns.GetNumAddOns()) or (GetNumAddOns and GetNumAddOns()) or 0
        for i = 1, n do
            local name = (C_AddOns and C_AddOns.GetAddOnInfo and C_AddOns.GetAddOnInfo(i)) or (GetAddOnInfo and GetAddOnInfo(i))
            if type(name) == "string" and name:find("^AetherGuide") then
                local ok, kb = pcall(GetAddOnMemoryUsage, name)
                if ok and tonumber(kb) and kb > 0 then
                    total = total + kb
                    parts[#parts + 1] = { name = name, kb = kb }
                end
            end
        end
        table.sort(parts, function(a, b) return a.kb > b.kb end)
        lines[#lines + 1] = (L["Memory: %.1f MB in %d loaded parts."]):format(total / 1024, #parts)
        for i = 1, math.min(5, #parts) do
            lines[#lines + 1] = ("  %s: %.1f MB"):format(parts[i].name, parts[i].kb / 1024)
        end
    end
    for _, line in ipairs(self:CpuLines()) do lines[#lines + 1] = line end
    local perf = Engine.calibrationPerformance
    if perf and perf.calls and perf.calls > 0 then
        lines[#lines + 1] = (L["Step checks: %d runs, %.2f ms on average, %.2f ms at most."]):format(perf.calls, perf.totalMs / perf.calls, perf.maxMs)
    else
        lines[#lines + 1] = L["For step-check timings, run a calibration session first."]
    end
    return lines
end

-- Processor time from the game's script profiler, for every loaded
-- AetherGuide part. Off unless the scriptProfile setting is on.
HK.loadedAt = GetTime and GetTime() or 0
function HK:CpuLines()
    local lines = {}
    local profiling = GetCVar and GetCVar("scriptProfile") == "1"
    if not (profiling and UpdateAddOnCPUUsage and GetAddOnCPUUsage) then
        lines[#lines + 1] = L["Processor time: off. To measure it, type /console scriptProfile 1 and /reload; turn it off afterwards with /console scriptProfile 0 and /reload, as it slows every add-on a little."]
        return lines
    end
    pcall(UpdateAddOnCPUUsage)
    local total, parts = 0, {}
    local n = (C_AddOns and C_AddOns.GetNumAddOns and C_AddOns.GetNumAddOns()) or (GetNumAddOns and GetNumAddOns()) or 0
    for i = 1, n do
        local name = (C_AddOns and C_AddOns.GetAddOnInfo and C_AddOns.GetAddOnInfo(i)) or (GetAddOnInfo and GetAddOnInfo(i))
        if type(name) == "string" and name:find("^AetherGuide") then
            local ok, ms = pcall(GetAddOnCPUUsage, name)
            if ok and tonumber(ms) and ms > 0 then
                total = total + ms
                parts[#parts + 1] = { name = name, ms = ms }
            end
        end
    end
    table.sort(parts, function(a, b) return a.ms > b.ms end)
    local minutes = math.max(1 / 60, ((GetTime and GetTime() or 0) - (self.loadedAt or 0)) / 60)
    lines[#lines + 1] = (L["Processor time: %.0f ms since the last reload, about %.1f ms a minute."]):format(total, total / minutes)
    for i = 1, math.min(3, #parts) do
        lines[#lines + 1] = ("  %s: %.0f ms"):format(parts[i].name, parts[i].ms)
    end
    return lines
end

Engine:RegisterSlash("perf", function()
    AetherGuide.Out(AetherGuide:ThemeText(L["|cff66d9ffAetherGuide, performance:|r"]))
    for _, line in ipairs(HK:PerfLines()) do AetherGuide.Out(line) end
    if Engine.Startup then AetherGuide.Out(Engine.Startup:Summary()) end
    if Engine.RuntimeHealth then Engine.RuntimeHealth:Command("") end
end, L["how much memory and time AetherGuide uses"])

---------------------------------------------------------------------------
-- /ag wipe
---------------------------------------------------------------------------
function HK:Wipe()
    AetherGuideDB, AetherGuideCharDB, AetherGuideCalibrationDB = nil, nil, nil
    _G.AetherGuideDB, _G.AetherGuideCharDB, _G.AetherGuideCalibrationDB = nil, nil, nil
end

Engine:RegisterSlash("wipe", function(rest)
    if (rest or ""):lower():match("^confirm") then
        HK:Wipe()
        AetherGuide.Out(AetherGuide:ThemeText(L["|cff66d9ffAetherGuide:|r all saved data removed. Reloading..."]))
        if ReloadUI then ReloadUI() end
        return
    end
    AetherGuide.Out(AetherGuide:ThemeText(L["|cffff6666AetherGuide:|r this removes all of AetherGuide's saved data on every character: settings, progress, splits and saved routes. It can't be undone. Type |cffffd966/ag wipe confirm|r to go ahead."]))
    -- 9.0 (9275): one kind of history can go on its own.
    AetherGuide.Out(L["To delete one kind of history only, and keep progress and settings: /ag savedata delete."])
end, L["remove all of AetherGuide's saved data (asks you to confirm)"])
