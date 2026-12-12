-- AetherGuide/Conflicts.lua
-- Conflict checker (roadmap 4.5 #92): names add-ons that do the same job as
-- a part of AetherGuide, so the two get in each other's way. Only add-ons
-- whose overlap is plain from what they do are listed (another step guide
-- with its own arrow, or automatic quest taking and handing in); nothing is
-- claimed about bugs. Add-ons known to work well alongside (Questie,
-- TomTom) are handled in OtherAddons.lua instead.
--   /ag conflicts      the list, with what to do
-- At login, if the list is new or has changed, one line says so (setting
-- "Warn about clashing add-ons"). /ag safemode helps find any others.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local CF = {}
Engine.Conflicts = CF

CF.GUIDE = "guide"
CF.AUTO = "auto"
-- Folder name, shown name, kind. check = a function for add-ons where only
-- one of their options overlaps (true when that option is on).
CF.KNOWN = {
    { addon = "Guidelime", name = "Guidelime", kind = CF.GUIDE },
    { addon = "RXPGuides", name = "RestedXP Guides", kind = CF.GUIDE },
    { addon = "ZygorGuidesViewerClassic", name = "Zygor Guides", kind = CF.GUIDE },
    { addon = "WoWPro", name = "WoW-Pro Guides", kind = CF.GUIDE },
    { addon = "TourGuide", name = "TourGuide", kind = CF.GUIDE },
    { addon = "AutoTurnIn", name = "AutoTurnIn", kind = CF.AUTO },
    { addon = "Leatrix_Plus", name = "Leatrix Plus", kind = CF.AUTO,
      check = function() return type(LeaPlusDB) == "table" and LeaPlusDB.AutomateQuests == "On" end },
}
CF.WHY = {
    guide = "is also a step-by-step guide with its own arrow. With both on you get two arrows and two sets of quest steps. Use one at a time.",
    auto = "also takes and hands in quests by itself. With AetherGuide's automatic quests on too, they can pick different rewards. Turn it off in one of them.",
}

local function Loaded(name)
    local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if not isLoaded then return false end
    local ok, loaded = pcall(isLoaded, name)
    return ok and loaded and true or false
end

-- The clashing add-ons loaded now: { { name, kind } ... }.
function CF:Find()
    local out = {}
    for _, k in ipairs(self.KNOWN) do
        if Loaded(k.addon) then
            local on = true
            if k.check then
                local ok, v = pcall(k.check)
                on = ok and v and true or false
            end
            if on then out[#out + 1] = { name = k.name, kind = k.kind, addon = k.addon } end
        end
    end
    return out
end

function CF.Line(c) return ("%s %s"):format(c.name, L[CF.WHY[c.kind]]) end

local function Say(text) AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

function CF:Report()
    local found = self:Find()
    if #found == 0 then
        Say(L["no add-ons known to clash with AetherGuide are on. Still seeing a problem? /ag safemode helps find it."])
        return found
    end
    Say(L["these add-ons do the same job as part of AetherGuide:"])
    for _, c in ipairs(found) do AetherGuide.Out("  " .. CF.Line(c)) end
    return found
end

-- At login: tell once when the list is new or different.
function CF:LoginCheck()
    if not Engine:GetSetting("conflictCheck") then return false end
    local found = self:Find()
    local names = {}
    for _, c in ipairs(found) do names[#names + 1] = c.addon end
    local key = table.concat(names, ",")
    local seen = AetherGuideDB and AetherGuideDB.conflictsSeen
    if AetherGuideDB then AetherGuideDB.conflictsSeen = key end
    if key == "" or key == seen then return false end
    Say((L["%d of your add-ons do the same job as part of AetherGuide and can get in its way. /ag conflicts says which."]):format(#found))
    return true
end

Engine:RegisterSetting({
    key = "conflictCheck", section = "other", default = true,
    label = L["Warn about clashing add-ons"],
    tooltip = L["At login, one line in chat when you have add-ons that do the same job as part of AetherGuide (another guide's arrow, or automatic quests). Only when the list changes."],
})

-- Handled safely (5.0 #135): while another add-on takes and hands in quests
-- by itself, AetherGuide's own automatic quests step aside, so the two never
-- pick different rewards or race for the same window. Read again every 30
-- seconds (an option can be turned off mid-session).
Engine:RegisterSetting({
    key = "conflictYield", section = "other", default = true,
    label = L["Step aside for other quest add-ons"],
    tooltip = L["While another add-on takes and hands in quests by itself, AetherGuide's own automatic quests stay off."],
})
CF.YIELD_EVERY = 30
local yieldAt, yielding = -100, nil
function CF:Yield(now)
    if Engine:GetSetting("conflictYield") == false then return nil end
    now = now or ((GetTime and GetTime()) or 0)
    if now - yieldAt >= self.YIELD_EVERY then
        yieldAt, yielding = now, nil
        for _, c in ipairs(self:Find()) do
            if c.kind == CF.AUTO then yielding = c.name; break end
        end
    end
    return yielding
end
function CF:ResetYield() yieldAt = -100 end

Engine:RegisterSlash("conflicts", function() CF:Report() end, L["add-ons that do the same job as part of AetherGuide"])
Engine:RegisterCallback("ENGINE_READY", function() CF:LoginCheck() end)
