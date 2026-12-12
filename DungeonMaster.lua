-- AetherGuide/DungeonMaster.lua
-- (roadmap, 4.5) Dungeon master: level 60 notes for each dungeon walkthrough,
-- from the Dungeons and classes pack (DungeonExtras.master):
--   * whether a level 60 can usually solo it (from its bosses' levels),
--   * which bosses are worth killing (a quest, a dungeon set piece, an epic)
--     and which nothing in the data needs,
--   * general pull tips, and how your class solos old dungeons.
-- At 58 and up the first lines show under the walkthrough's first step;
--   /ag master            all of it for this dungeon (or your walkthrough's)
-- Skips are only "nothing in our data needs this boss": the data doesn't say
-- which bosses open the way on, so we never claim a boss can be passed.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local DD = Engine.DungeonData
if not DD then return end

local DM = {}
Engine.DungeonMaster = DM

DM.MIN_LEVEL = 58

Engine:RegisterSetting({
    key = "dungeonMaster", section = "party", default = true,
    label = "Level 60 dungeon notes",
    tooltip = "From level 58, show under a dungeon walkthrough whether you can solo it and which bosses are worth killing.",
})

local function Plain(v) return Engine.Plain(v) end
local function Level() return math.max(Plain(UnitLevel and UnitLevel("player")) or 1, Engine.knownLevel or 0) end

-- This dungeon's notes: { level, solo, lines } or nil.
function DM:Notes(guide)
    local x = DD:Extras()
    local m = x and x.master
    return m and guide and m[tonumber(guide.instanceId)] or nil
end

-- The note line under a walkthrough's first step (or its entrance step). Pure on guide, step, level.
function DM:Line(guide, step, level)
    if Engine:GetSetting("dungeonMaster") == false or type(guide) ~= "table" or guide.kind ~= "walkthrough" then return nil end
    if (level or Level()) < self.MIN_LEVEL or not step then return nil end
    local n = self:Notes(guide)
    if not n or not n.lines then return nil end
    local first = Engine.FindApplicableStep and Engine:FindApplicableStep(guide, 1, 1)
    if not (step.action == "TRAVEL" or (first and guide.steps and guide.steps[first] == step)) then return nil end
    return AetherGuide:ThemeText(L["|cff99ccffAt 60:|r "]) .. table.concat(n.lines, " ")
end

Engine:RegisterNoteLine("dungeonMaster", function(step, guide) return DM:Line(guide, step) end, 13)

Engine:RegisterSlash("master", function()
    local x = DD:Need()
    if not x then return end
    local g = Engine.RoleCards and Engine.RoleCards.CurrentGuide and Engine.RoleCards.CurrentGuide()
    local n = g and DM:Notes(g)
    if g and not n then
        return DD.Say((L["no level 60 notes for %s yet."]):format(g.dungeon or g.title or "?"))
    end
    if n then
        DD.Say((L["%s at level 60:"]):format(g.dungeon or g.title))
        for _, line in ipairs(n.lines or {}) do AetherGuide.Out("  - " .. line) end
    else
        DD.Say(L["you're not on a dungeon walkthrough. Enter a dungeon that has one, or pick one from the guide list."])
    end
    for _, line in ipairs(x.masterGeneral or {}) do AetherGuide.Out("  - " .. line) end
    local class = UnitClass and Plain(select(2, UnitClass("player")))
    local solo = x.masterSolo and class and x.masterSolo[class]
    if solo then AetherGuide.Out("  - " .. AetherGuide:ThemeText(L["|cffffd966Soloing as your class:|r "]) .. solo) end
end, L["level 60 notes for this dungeon: soloing, and which bosses are worth killing"])
