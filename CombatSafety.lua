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
    log[#log + 1] = { what = tostring(what or "?"), event = event, combat = G.InCombat(), at = G.ServerTime(),
                      version = Engine.PRODUCT_VERSION }
    while #log > self.KEEP do table.remove(log, 1) end
    if not toldThisSession then
        toldThisSession = true
        G.Say(L["the game blocked something AetherGuide did in combat (%s). Please send us /ag bug."]:format(tostring(what or "?")))
    end
    return true
end

function CS:Lines()
    local lines = {}
    for _, e in ipairs(self:Log()) do
        lines[#lines + 1] = ("%s %s%s"):format(e.event or "?", e.what or "?", e.combat and " (in combat)" or "")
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
end, L["list anything the game blocked AetherGuide from doing in combat"])
