-- AetherGuide/CombatSafety.lua
-- Combat safety check (4.0). AetherGuide's two secure buttons (the quest
-- item button and the target button) are only changed out of combat; the
-- rest of the add-on uses plain frames, which combat never blocks
-- (tests/combat_safety_test.lua plays a fight through the whole add-on to
-- keep it that way). If the game still blocks something AetherGuide does,
-- this notices (ADDON_ACTION_BLOCKED), says so once, keeps the last few for
-- the bug report, and /ag combatcheck lists them.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local CS = {}
Engine.CombatSafety = CS

CS.KEEP = 10
local toldThisSession = false

function CS:Log()
    if not AetherGuideDB then return {} end
    AetherGuideDB.blockedActions = AetherGuideDB.blockedActions or {}
    return AetherGuideDB.blockedActions
end

-- The game blocked something. Only ours counts.
function CS:Blocked(event, addon, what)
    if addon ~= "AetherGuide" then return false end
    local log = self:Log()
    local combat = G.InCombat()
    log[#log + 1] = { what = tostring(what or "?"), event = event, combat = combat, at = G.ServerTime(),
                      version = CS.Version(), from = CS.Origin(), recent = CS.Recent() }
    while #log > self.KEEP do table.remove(log, 1) end
    if not toldThisSession then
        toldThisSession = true
        G.Say((combat and L["the game blocked something AetherGuide did in combat (%s). Please send us /ag bug."]
            or L["the game blocked something AetherGuide did (%s). Please send us /ag bug."]):format(tostring(what or "?")))
    end
    return true
end

-- Where in AetherGuide the blocked call came from. The game names the call
-- UNKNOWN() when it can't tell, and the event arrives while that call is
-- still running, so the stack says which of our files and lines made it.
CS.ORIGIN_LINES = 4
function CS.Origin(stack)
    stack = stack or (debugstack and debugstack(3, 40, 0)) or ""
    local found, seen = {}, {}
    for file, line in tostring(stack):gmatch("AddOns[/\\](AetherGuide[%w_]*[/\\][^:%]\"]+):(%d+)") do
        local short = file:gsub("^AetherGuide[/\\]", ""):gsub("\\", "/") .. ":" .. line
        if not short:match("^CombatSafety%.lua") and not seen[short] then
            seen[short] = true
            found[#found + 1] = short
            if #found >= CS.ORIGIN_LINES then break end
        end
    end
    if #found == 0 then return nil end
    -- Only the way this event reached us (the event hub and the error guard):
    -- no AetherGuide code was running when the game blocked the call.
    local own = true
    for _, f in ipairs(found) do
        if not (f:match("^Registry%.lua:") or f:match("^Foundation%.lua:")) then own = false; break end
    end
    if own then return nil end
    -- What our code was calling when the game stopped it: the frames just
    -- above our first one (other add-ons' or the game's own files).
    local lines, firstOurs = {}, nil
    for l in tostring(stack):gmatch("[^\n]+") do
        lines[#lines + 1] = l
        if not firstOurs and l:find("AddOns[/\\]AetherGuide") and not l:find("CombatSafety%.lua") then firstOurs = #lines end
    end
    local called = {}
    for i = (firstOurs or 1) - 1, math.max(1, (firstOurs or 1) - 8), -1 do
        if #called >= 2 then break end
        local f, n
        if lines[i] and not lines[i]:find("AddOns[/\\]AetherGuide") then f, n = lines[i]:match("([%w_]+[/\\][%w_]+%.lua)%]?:(%d+)") end
        if f and n then table.insert(called, 1, f:gsub("\\", "/") .. ":" .. n) end
    end
    local out = table.concat(found, " < ")
    if #called > 0 then out = table.concat(called, " < ") .. " < " .. out end
    return out
end

-- The add-on's own version from its TOC (the engine number only changes at release).
function CS.Version()
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local v = get and get("AetherGuide", "Version")
    if type(v) == "string" and v ~= "" and not v:find("@", 1, true) then return v end
    return Engine.PRODUCT_VERSION
end

-- The parts of AetherGuide that ran in the 3 seconds before (newest first).
function CS.Recent()
    local list = Engine.RecentRuns and Engine.RecentRuns(3, 6) or {}
    for i = #list, 1, -1 do if tostring(list[i]):lower() == "combatsafety" then table.remove(list, i) end end
    return #list > 0 and table.concat(list, ", ") or nil
end

---------------------------------------------------------------------------
-- Action bar watch: the game's action bars must only be laid out by its own
-- code. If AetherGuide is anywhere on the stack when they are, that call is
-- what taints them (and gets them blocked later in combat): note where, once
-- per place, for /ag bug. Hooks run after the game's function and change
-- nothing in it.
---------------------------------------------------------------------------
CS.BAR_KEEP = 6
function CS:BarLog()
    if not AetherGuideDB then return {} end
    AetherGuideDB.barTouches = AetherGuideDB.barTouches or {}
    return AetherGuideDB.barTouches
end

-- Our files on a stack (nil when none). Pure.
function CS.OurFrames(stack)
    local found, seen = {}, {}
    for file, line in tostring(stack or ""):gmatch("AddOns[/\\](AetherGuide[%w_]*[/\\][^:%]\"]+):(%d+)") do
        local short = file:gsub("^AetherGuide[/\\]", ""):gsub("\\", "/") .. ":" .. line
        if not short:match("^CombatSafety%.lua") and not seen[short] then
            seen[short] = true
            found[#found + 1] = short
            if #found >= 6 then break end
        end
    end
    return #found > 0 and table.concat(found, " < ") or nil
end

function CS:BarTouched(what)
    local from = CS.OurFrames(debugstack and debugstack(2, 40, 0))
    if not from then return false end
    local log = self:BarLog()
    for _, e in ipairs(log) do if e.from == from then e.n = (e.n or 1) + 1; return true end end
    log[#log + 1] = { what = what, from = from, n = 1, at = G.ServerTime(), version = CS.Version() }
    while #log > CS.BAR_KEEP do table.remove(log, 1) end
    return true
end

function CS:WatchBars()
    if self.watching or not hooksecurefunc then return end
    self.watching = true
    if type(ActionBarController_UpdateAll) == "function" then
        hooksecurefunc("ActionBarController_UpdateAll", function() CS:BarTouched("ActionBarController_UpdateAll") end)
    end
    local SB = _G.StanceBar
    if type(SB) == "table" and type(SB.UpdateState) == "function" then
        hooksecurefunc(SB, "UpdateState", function() CS:BarTouched("StanceBar:UpdateState") end)
    end
    local EM = _G.EditModeManagerFrame
    if type(EM) == "table" and type(EM.UpdateActionBarLayout) == "function" then
        hooksecurefunc(EM, "UpdateActionBarLayout", function() CS:BarTouched("EditMode:UpdateActionBarLayout") end)
    end
end

function CS:BarLines()
    local out = {}
    for _, e in ipairs(self:BarLog()) do
        out[#out + 1] = ("%s from %s (x%d, v%s)"):format(tostring(e.what), tostring(e.from), e.n or 1, tostring(e.version or "?"))
    end
    return out
end

function CS:Lines()
    local lines = {}
    for _, e in ipairs(self:Log()) do
        local ago = (type(e.at) == "number" and e.at > 0) and math.max(0, G.ServerTime() - e.at) or nil
        lines[#lines + 1] = ("%s %s%s%s%s%s"):format(e.event or "?", e.what or "?",
            e.combat and " (in combat)" or "",
            e.version and (" v" .. tostring(e.version)) or "",
            ago and (" %dm ago"):format(math.floor(ago / 60)) or "",
            e.from and (" from " .. e.from) or "") .. (e.recent and (" · ran just before: " .. e.recent) or "")
    end
    return lines
end

-- Blocked actions go into the bug report too.
local build = Engine.BuildBugReport
if build then
    function Engine:BuildBugReport(...)
        local text = build(self, ...)
        local lines = CS:Lines()
        if type(text) == "string" and #lines > 0 then
            text = text .. "\nBlocked by the game:\n" .. table.concat(lines, "\n")
        end
        local bars = CS:BarLines()
        if type(text) == "string" and #bars > 0 then
            text = text .. "\nAetherGuide was running when the action bars were laid out:\n" .. table.concat(bars, "\n")
        end
        return text
    end
end

local events = AetherGuide:EventFrame("CombatSafety")
AetherGuide.SafeRegister(events, "ADDON_ACTION_BLOCKED")
AetherGuide.SafeRegister(events, "ADDON_ACTION_FORBIDDEN")
events:SetScript("OnEvent", Engine:Guard("combatSafety", function(_, event, addon, what)
    CS:Blocked(event, addon, what)
end))

---------------------------------------------------------------------------
-- 9.0 (9122): the combat boundary. What AetherGuide may not change in a
-- fight: a protected frame (its secure buttons) through any of the methods
-- below. Advice, the tracker and every plain frame update in combat as
-- usual; only these wait (Foundation.lua's OutOfCombat), and /ag combatcheck
-- lists what is waiting.
---------------------------------------------------------------------------
CS.PROTECTED_METHODS = { SetAttribute = true, Show = true, Hide = true, SetShown = true, SetPoint = true,
    ClearAllPoints = true, SetAllPoints = true, SetSize = true, SetWidth = true, SetHeight = true, SetParent = true,
    SetScale = true, EnableMouse = true, RegisterForClicks = true, SetFrameStrata = true, SetFrameLevel = true }
-- AetherGuide's own operations that touch a secure button (the keys they wait under).
CS.OPERATIONS = {
    arrowItem = L["the quest item button by the arrow"],
    questTarget = L["the target button's macro"],
}

-- Whether frame:method(...) may run now. A frame is protected when the game
-- says so (IsProtected), or when it is one of the add-on's secure buttons.
function CS.CanRunNow(frame, method)
    if not G.InCombat() then return true end
    if not CS.PROTECTED_METHODS[method] then return true end
    local protected = false
    if type(frame) == "table" and frame.IsProtected then
        local ok, p = pcall(frame.IsProtected, frame)
        protected = ok and Engine.Plain(p) == true
    end
    return not protected
end

-- Run fn now when frame:method may run now, otherwise once after the fight
-- (key: the latest call for a key wins). Returns true when it ran now.
function CS:Run(key, frame, method, fn)
    if CS.CanRunNow(frame, method) then fn(); return true end
    Engine:OutOfCombat(key, fn)
    return false
end

-- What's waiting for the fight to end, as lines.
function CS:WaitingLines()
    local out = {}
    for _, key in ipairs(Engine.CombatWaitingKeys and Engine:CombatWaitingKeys() or {}) do
        out[#out + 1] = (L["Waiting for the fight to end: %s."]):format(CS.OPERATIONS[key] or key)
    end
    return out
end

Engine:RegisterSlash("combatcheck", function()
    for _, l in ipairs(CS:WaitingLines()) do G.Say(l) end
    local lines = CS:Lines()
    if #lines == 0 then
        return G.Say(L["nothing AetherGuide did has been blocked by the game."])
    end
    G.Say(L["the game blocked these (newest last):"])
    for _, l in ipairs(lines) do G.Say(l) end
end, L["list anything the game blocked AetherGuide from doing"])

-- Start watching once the game's bars exist.
-- A new version starts with a clean list: what an older version did is
-- fixed or not, and old lines in /ag bug only hide new ones.
function CS:ForgetOlder()
    local now = CS.Version()
    if not AetherGuideDB then return end
    for _, key in ipairs({ "blockedActions", "barTouches" }) do
        local log = AetherGuideDB[key]
        if type(log) ~= "table" then
            AetherGuideDB[key] = nil
        else
            for i = #log, 1, -1 do
                local e = log[i]
                if type(e) ~= "table" or tostring(e.version) ~= tostring(now) then table.remove(log, i) end
            end
        end
    end
end

if Engine.RegisterCallback then Engine:RegisterCallback("ENGINE_READY", function() CS:ForgetOlder(); CS:WatchBars() end) end
