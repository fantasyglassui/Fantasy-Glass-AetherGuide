-- AetherGuide/Alts.lua
-- Alts dashboard (roadmap, 4.0): every character's level, where they are,
-- gold, professions, rested XP and the step they're on, in one window
-- (/ag alts). Builds on the character summary the pack manager keeps
-- account-wide (Packs.lua, AetherGuideDB.characters) and adds to it.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Packs = Engine.Packs
if not Packs then return end

local Alts = {}
Engine.Alts = Alts

-- Professions shown, in this order (English names, as Branches.lua reads them).
Alts.PROFESSIONS = {
    "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Leatherworking",
    "Mining", "Skinning", "Tailoring", "Cooking", "First Aid", "Fishing",
}

---------------------------------------------------------------------------
-- Pure helpers (tested)
---------------------------------------------------------------------------
-- 123456 copper -> "12g 34s 56c"; small amounts leave out the empty parts.
function Alts.FormatMoney(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    if g > 0 then return ("%dg %ds"):format(g, s) end
    if s > 0 then return ("%ds %dc"):format(s, c) end
    return ("%dc"):format(c)
end

-- Rested XP as a share of the level: 0-150 (the game caps rest at 1.5 levels).
function Alts.RestedPercent(rested, maxXP)
    rested, maxXP = tonumber(rested), tonumber(maxXP)
    if not rested or not maxXP or maxXP <= 0 then return 0 end
    return math.min(150, math.floor(rested * 100 / maxXP + 0.5))
end

local function ClassName(class)
    if type(class) ~= "string" then return "" end
    local names = LOCALIZED_CLASS_NAMES_MALE
    if type(names) == "table" and names[class] then return names[class] end
    return class:sub(1, 1) .. class:sub(2):lower()
end

-- First line: who and where.
function Alts.HeadLine(c)
    local parts = { (L["%s, level %s %s"]):format(c.name or c.key or "?", tostring(c.level or "?"), ClassName(c.class)) }
    if c.zone and c.zone ~= "" then parts[#parts + 1] = c.zone end
    if c.money then parts[#parts + 1] = Alts.FormatMoney(c.money) end
    return table.concat(parts, "  ·  ")
end

-- Second line: professions, rest and the guide.
function Alts.DetailLine(c)
    local parts = {}
    local profs = {}
    for _, p in ipairs(c.professions or {}) do profs[#profs + 1] = ("%s %d"):format(L[p.name] or p.name, p.rank or 0) end
    if #profs > 0 then parts[#parts + 1] = table.concat(profs, ", ") end
    local rested = Alts.RestedPercent(c.rested, c.maxXP)
    if rested > 0 and (c.level or 0) < 60 then parts[#parts + 1] = (L["%d%% rested"]):format(rested) end
    local att = Engine.RaidReady and Engine.RaidReady.AttunementLine and Engine.RaidReady.AttunementLine(c)
    if att then parts[#parts + 1] = att end
    if c.guideTitle then
        parts[#parts + 1] = c.done and (L["finished %s"]):format(c.guideTitle)
            or (L["%s, step %d of %d"]):format(c.guideTitle, c.step or 1, c.steps or 1)
    else
        parts[#parts + 1] = L["no guide picked"]
    end
    return table.concat(parts, "  ·  ")
end

-- Gold on every saved character, by realm: { realm = copper }, and the total.
function Alts.GoldByRealm(chars)
    local byRealm, total = {}, 0
    for _, c in ipairs(chars) do
        if c.money then
            local r = c.realm or "?"
            byRealm[r] = (byRealm[r] or 0) + c.money
            total = total + c.money
        end
    end
    return byRealm, total
end

---------------------------------------------------------------------------
-- What's saved for this character, on top of the pack manager's summary
---------------------------------------------------------------------------
function Alts:Extend(c)
    if type(c) ~= "table" then return c end
    if GetMoney then c.money = GetMoney() end
    local zone = (GetRealZoneText and GetRealZoneText()) or (GetZoneText and GetZoneText())
    if type(zone) == "string" and zone ~= "" then c.zone = zone end
    if UnitXPMax then c.maxXP = AetherGuide.Plain(UnitXPMax("player")) end
    if GetXPExhaustion then c.rested = GetXPExhaustion() or 0 end
    local B = Engine.Branches
    if B and B.ReadProfessions then
        local ok = pcall(B.ReadProfessions, B)
        if ok then
            local list = {}
            for _, name in ipairs(self.PROFESSIONS) do
                local rank = B:GetProfessionSkill(name)
                if rank and rank > 0 then list[#list + 1] = { name = name, rank = rank } end
            end
            c.professions = list
        end
    end
    return c
end

local saveCharacter = Packs.SaveCharacter
function Packs:SaveCharacter(...)
    local c = saveCharacter(self, ...)
    if c then Alts:Extend(c) end
    return c
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local panel

function Alts:Items()
    local items = {}
    local chars = Packs:Characters()
    local byRealm, total = Alts.GoldByRealm(chars)
    local realms = 0
    for _ in pairs(byRealm) do realms = realms + 1 end
    if total > 0 then
        items[#items + 1] = { text = AetherGuide:ThemeText("|cffffd966") .. (L["Gold on all characters: %s"]):format(Alts.FormatMoney(total)) .. "|r" }
        if realms > 1 then
            for realm, copper in pairs(byRealm) do
                items[#items + 1] = { text = ("  %s: %s"):format(realm, Alts.FormatMoney(copper)) }
            end
        end
        items[#items + 1] = { text = " " }
    end
    for _, c in ipairs(chars) do
        local tip = c.realm and ((L["Realm: %s"]):format(c.realm) .. "\n" .. (L["Forget this character with /ag alts forget %s"]):format(tostring(c.name))) or nil
        items[#items + 1] = { text = Alts.HeadLine(c), tooltip = tip }
        items[#items + 1] = { text = "   " .. AetherGuide:ThemeText("|cff99aabb") .. Alts.DetailLine(c) .. "|r", tooltip = tip }
    end
    if #chars == 0 then items[#items + 1] = { text = L["  |cff99aabbLog in on a character to see it here.|r"] } end
    return items
end

local function Refresh()
    if panel and panel:IsShown() then panel.list:SetItems(Alts:Items()) end
end
Alts.Refresh = Refresh

local function EnsurePanel()
    if panel or not (Engine.Panels and Engine.ApplyGlassStyle) then return panel end
    local P = Engine.Panels
    panel = P:Create({ name = "AetherGuideAltsPanel", key = "alts", title = L["Your characters"], width = 520, height = 330 })
    panel.list = P:List(panel, 16, 18)
    panel.list:SetPoint("TOPLEFT", 6, -30)
    panel.list:SetPoint("RIGHT", -6, 0)
    panel.list:SetHeight(16 * 18)
    panel:HookScript("OnShow", Refresh)
    return panel
end

function Alts:Toggle()
    if not EnsurePanel() then return false end
    if panel:IsShown() then panel:Hide() else panel:Show(); Refresh() end
    return true
end

-- Keep the summary current: gold, zone, professions and rest change often.
local events = AetherGuide:EventFrame("Alts")
for _, e in ipairs({ "PLAYER_MONEY", "ZONE_CHANGED_NEW_AREA", "SKILL_LINES_CHANGED", "PLAYER_UPDATE_RESTING" }) do
    AetherGuide.SafeRegister(events, e)
end
events:SetScript("OnEvent", Engine:Guard("alts", function()
    Packs:SaveCharacter()
    Refresh()
end))

Engine:RegisterSlash("alts", function(rest)
    local forget = (rest or ""):match("^[Ff]orget%s+(%S+)")
    if forget then
        local n = Packs:Forget(forget)
        AetherGuide.Out(n > 0 and (L["|cff66d9ffAetherGuide:|r forgot %s."]):format(forget)
            or (L["|cff66d9ffAetherGuide:|r no saved character called %s."]):format(forget))
        Refresh()
        return
    end
    Packs:SaveCharacter()
    if not Alts:Toggle() then
        for _, c in ipairs(Packs:Characters()) do
            AetherGuide.Out(Alts.HeadLine(c))
            AetherGuide.Out("   " .. Alts.DetailLine(c))
        end
    end
end, L["all your characters: level, where they are, gold, professions, rest and their step"])
