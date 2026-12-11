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
                      version = Engine.PRODUCT_VERSION, from = CS.Origin() }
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
    return #found > 0 and table.concat(found, " < ") or nil
end

function CS:Lines()
    local lines = {}
    for _, e in ipairs(self:Log()) do
        local ago = (type(e.at) == "number" and e.at > 0) and math.max(0, G.ServerTime() - e.at) or nil
        lines[#lines + 1] = ("%s %s%s%s%s%s"):format(e.event or "?", e.what or "?",
            e.combat and " (in combat)" or "",
            e.version and (" v" .. tostring(e.version)) or "",
            ago and (" %dm ago"):format(math.floor(ago / 60)) or "",
            e.from and (" from " .. e.from) or "")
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
        return text
    end
end

local events = AetherGuide:EventFrame("CombatSafety")
AetherGuide.SafeRegister(events, "ADDON_ACTION_BLOCKED")
AetherGuide.SafeRegister(events, "ADDON_ACTION_FORBIDDEN")
events:SetScript("OnEvent", Engine:Guard("combatSafety", function(_, event, addon, what)
    CS:Blocked(event, addon, what)
end))

Engine:RegisterSlash("combatcheck", function()
    local lines = CS:Lines()
    if #lines == 0 then
        return G.Say(L["nothing AetherGuide did has been blocked by the game."])
    end
    G.Say(L["the game blocked these (newest last):"])
    for _, l in ipairs(lines) do G.Say(l) end
end, L["list anything the game blocked AetherGuide from doing"])
