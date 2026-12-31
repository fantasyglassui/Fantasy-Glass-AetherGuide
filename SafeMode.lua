-- AetherGuide/SafeMode.lua
-- Safe mode (roadmap 4.5 #91): to find out whether another add-on is
-- clashing with AetherGuide, start with AetherGuide alone and only its
-- tracker and arrow.
--   /ag safemode        says what it would do
--   /ag safemode on     turns every other add-on off for this character,
--                       turns lite mode on (Lite.lua), and reloads
--   /ag safemode off    turns exactly those add-ons back on, puts lite mode
--                       back as it was, and reloads
-- While it's on, each login says so. The list is saved per character.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SM = {}
Engine.SafeMode = SM

local function Game() return C_AddOns or _G end
local function Me() return UnitName and Engine.Plain(UnitName("player")) or nil end

local function State()
    return AetherGuideCharDB and AetherGuideCharDB.safeMode
end
function SM:On() return type(State()) == "table" end

-- Never turned off: AetherGuide and its parts, and the game's own add-ons.
function SM.Keep(name)
    return type(name) ~= "string" or name:match("^AetherGuide") ~= nil or name:match("^Blizzard_") ~= nil
end

-- The other add-ons that are loaded now.
function SM:Others()
    local g = Game()
    local count = (g.GetNumAddOns and g.GetNumAddOns()) or 0
    local isLoaded = g.IsAddOnLoaded or _G.IsAddOnLoaded
    local out = {}
    for i = 1, count do
        local name = g.GetAddOnInfo and g.GetAddOnInfo(i)
        if not SM.Keep(name) and isLoaded then
            local ok, loaded = pcall(isLoaded, name)
            if ok and loaded then out[#out + 1] = name end
        end
    end
    table.sort(out)
    return out
end

local function Say(text) AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
SM.Say = Say

function SM:TurnOn(reviewed)
    if self:On() then Say(L["safe mode is already on. /ag safemode off ends it."]); return false end
    if InCombatLockdown and InCombatLockdown() then Say(L["not in combat. Try again after the fight."]); return false end
    local g = Game()
    local disable = g.DisableAddOn or _G.DisableAddOn
    if not disable then Say(L["this game client can't turn add-ons off from here. Use the AddOns list at the character screen."]); return false end
    local others = reviewed or self:Others()
    local me = Me()
    for _, name in ipairs(others) do pcall(disable, name, me) end
    AetherGuideCharDB.safeMode = { addons = others, lite = Engine:GetSetting("liteMode") == true }
    if Engine.Lite and not Engine.Lite:On() then Engine:SetSetting("liteMode", true) end
    Say((L["safe mode on: %d other add-ons turned off for this character. Reloading..."]):format(#others))
    if ReloadUI then ReloadUI() end
    return true
end

function SM:TurnOff()
    local st = State()
    if not st then Say(L["safe mode is off."]); return false end
    local g = Game()
    local enable = g.EnableAddOn or _G.EnableAddOn
    local me = Me()
    local n = 0
    for _, name in ipairs(st.addons or {}) do
        if enable and pcall(enable, name, me) then n = n + 1 end
    end
    AetherGuideCharDB.safeMode = nil
    if Engine.Lite and Engine.Lite:On() and not st.lite then Engine:SetSetting("liteMode", false) end
    Say((L["safe mode off: %d add-ons turned back on. Reloading..."]):format(n))
    if ReloadUI then ReloadUI() end
    return true
end

Engine:RegisterSlash("safemode", function(rest)
    local word = (rest or ""):lower():match("^%s*(%S*)")
    if Engine.Compatibility and (word=="on" or word=="off" or word=="cancel") then
        return Engine.Compatibility.SafeMode(word,rest)
    end
    if word == "on" then return SM:TurnOn() end
    if word == "off" then return SM:TurnOff() end
    if SM:On() then
        Say((L["safe mode is on: %d add-ons are off and lite mode is on. If the problem is gone, one of them clashes with AetherGuide. /ag safemode off puts them back."]):format(#(State().addons or {})))
        return
    end
    Say((L["safe mode turns off your %d other add-ons on this character and keeps only AetherGuide's tracker and arrow, to find a clash. /ag safemode on starts it (it reloads), /ag safemode off puts everything back."]):format(#SM:Others()))
end, L["start with AetherGuide alone to find a clash with another add-on (on, off)"])

Engine:RegisterCallback("ENGINE_READY", function()
    local st = State()
    if st then
        Say((L["safe mode is on: %d add-ons are off and lite mode is on. If the problem is gone, one of them clashes with AetherGuide. /ag safemode off puts them back."]):format(#(st.addons or {})))
    end
end)
