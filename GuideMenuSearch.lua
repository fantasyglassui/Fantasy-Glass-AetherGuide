-- AetherGuide/GuideMenuSearch.lua
-- Faster guide menu (roadmap 4.0):
--   * Search waits until you pause typing, then rebuilds the list once.
--   * Every word you type must match, in any order, against the guide's
--     name, category and faction; a number finds guides for that level
--     ("elwynn 8", "horde 30").
--   * A faction button beside the level filter: your faction only (as
--     before) or every faction, to plan for an alt. Remembered per account.
-- The menu itself stays in UI.lua.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local GM = {}
Engine.GuideMenu = GM
GM.DELAY = 0.15

-- Lower-case text a guide is searched by, kept per guide table.
local cache = setmetatable({}, { __mode = "k" })
local function TextOf(g)
    local key = (g.title or "") .. "\1" .. (g.category or "") .. "\1" .. (g.faction or "")
    local c = cache[g]
    if c and c.key == key then return c.text end
    local faction = g.faction or "Both"
    local text = table.concat({ g.title or "", g.category or "", faction == "Both" and "alliance horde" or faction }, " "):lower()
    cache[g] = { key = key, text = text }
    return text
end

-- Does a guide match the typed text? Pure.
function GM.Matches(g, query)
    local text
    for w in tostring(query or ""):lower():gmatch("%S+") do
        local n = tonumber(w)
        if n then
            if not ((g.minLevel or 1) <= n and n <= (g.maxLevel or 60)) then
                text = text or TextOf(g)
                if not text:find(w, 1, true) then return false end
            end
        else
            text = text or TextOf(g)
            if not text:find(w, 1, true) then return false end
        end
    end
    return true
end

-- " (Horde)" after a guide for the other faction when every faction shows.
function GM.FactionTag(g)
    if not GM:AllFactions() then return "" end
    local f = g.faction
    if not f or f == "Both" then return "" end
    local mine = UnitFactionGroup and UnitFactionGroup("player")
    if f == mine then return "" end
    return AetherGuide:ThemeText(" |cff8899aa(" .. L[f] .. ")|r")
end

function GM:AllFactions()
    return AetherGuideDB ~= nil and AetherGuideDB.guideMenuAllFactions == true
end

function GM:SetAllFactions(on)
    if AetherGuideDB then AetherGuideDB.guideMenuAllFactions = on and true or nil end
    self:SyncButton()
    if Engine.RebuildGuideMenu then Engine.RebuildGuideMenu() end
end

-- Run fn once typing pauses; a newer call replaces an older one.
local token = 0
function GM:Later(fn)
    token = token + 1
    local mine = token
    if not (C_Timer and C_Timer.After) then return fn() end
    C_Timer.After(self.DELAY, function() if mine == token then fn() end end)
end

function GM:SyncButton()
    if self.button then
        self.button:SetText(self:AllFactions() and L["Faction: all"] or L["Faction: yours"])
    end
end

function GM:Create()
    local level, menu = Engine.guideMenuLevelButton, _G.AetherGuideMenu
    if self.button or not (level and menu and Engine.CreateGlassButton) then return self.button end
    level:SetWidth(168)
    local b = Engine.CreateGlassButton(menu, 88, 20, "")
    b:SetPoint("LEFT", level, "RIGHT", 4, 0)
    b:SetScript("OnClick", function() GM:SetAllFactions(not GM:AllFactions()) end)
    b:SetScript("OnEnter", function(btn)
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
        GameTooltip:SetText(L["Show guides for your faction, or for every faction (to plan an alt)."], 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.button = b
    self:SyncButton()
    return b
end

GM:Create()
-- The classic tracker (and its guide menu) is made the first time it is used (UI.lua, 10.0).
Engine:RegisterCallback("CLASSIC_TRACKER_BUILT", function() GM:Create() end)
