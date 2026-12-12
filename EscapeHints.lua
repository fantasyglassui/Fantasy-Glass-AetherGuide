-- AetherGuide/EscapeHints.lua
-- Hardcore escapes (roadmap, 4.0): when your health drops low in a fight, say
-- which of your escapes are ready right now ("Way out: Vanish, Sprint"), in
-- the order the class's escape guide gives. The list comes from that guide
-- (guide.escapes in the Dungeons and classes pack: a spell ID of rank 1 or an
-- item ID, the level, and a race for racial ones); the game says whether you
-- know each spell, whether it's off cooldown and whether the potion is in
-- your bags. Advice only: it never casts anything.
--
-- Off by default (it loads the pack at login). /ag escape on turns it on;
-- /ag escape lists your escapes at any time.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local EH = {}
Engine.EscapeHints = EH

EH.LOW = 0.35     -- health share that brings up the hint
EH.SAFE = 0.60    -- back above this: the next drop hints again
EH.SHOW = 3       -- escapes named at most

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function P(v) return Engine.Plain(v) end

Engine:RegisterSetting({
    key = "escapeHints", section = "safety",
    label = "Name your escapes when health is low",
    tooltip = "In a fight, when your health drops low, name the escapes you have ready (from the Dungeons and classes pack's Hardcore escapes guide). Loads that pack at login.",
    default = false,
    onChange = function(value) if value then EH:Load() end end,
})

local function Who()
    local class = UnitClass and select(2, UnitClass("player"))
    local race = UnitRace and select(2, UnitRace("player"))
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    return P(class), P(race), P(faction)
end

function EH:GuideId()
    local class, _, faction = Who()
    if not class or not faction then return nil end
    return ("pack_dc_escape_%s_%s"):format(class:lower(), faction:lower())
end

-- The escape list for this character, from whichever loaded guide has one.
function EH:List()
    local class = Who()
    local id = self:GuideId()
    local g = id and Engine:GetGuide(id)
    if g and type(g.escapes) == "table" then return g.escapes end
    for _, guide in pairs(Engine:GetAllGuides() or {}) do
        if type(guide.escapes) == "table" and guide.class == class then return guide.escapes end
    end
    return nil
end

-- Load the pack that has the list (never in combat).
function EH:Load()
    if self:List() then return true end
    if InCombatLockdown and InCombatLockdown() then return false end
    local id = self:GuideId()
    return id and Engine.EnsureGuideLoaded and Engine:EnsureGuideLoaded(id) or false
end

-- Is this escape usable now? Pure apart from the game calls.
-- Returns usable (known and ready), known.
function EH.State(e, level, race)
    if type(e) ~= "table" then return false, false end
    if e.race and e.race ~= race then return false, false end
    if e.level and (tonumber(level) or 1) < e.level then return false, false end
    if e.itemId then
        local count = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(e.itemId))
            or (GetItemCount and GetItemCount(e.itemId)) or 0
        if (P(count) or 0) < 1 then return false, false end
        local start, duration = 0, 0
        if C_Container and C_Container.GetItemCooldown then start, duration = C_Container.GetItemCooldown(e.itemId)
        elseif GetItemCooldown then start, duration = GetItemCooldown(e.itemId) end
        start, duration = P(start) or 0, P(duration) or 0
        return start == 0 or duration <= 1.5, true
    end
    if not e.spellId then return false, false end
    local known
    if IsPlayerSpell then known = P(IsPlayerSpell(e.spellId)) end
    if not known and IsSpellKnown then known = P(IsSpellKnown(e.spellId)) end
    if not known then return false, false end
    local start, duration = 0, 0
    if C_Spell and C_Spell.GetSpellCooldown then
        local info = C_Spell.GetSpellCooldown(e.spellId)
        if type(info) == "table" then start, duration = info.startTime, info.duration end
    elseif GetSpellCooldown then
        start, duration = GetSpellCooldown(e.spellId)
    end
    start, duration = P(start) or 0, P(duration) or 0
    -- The global cooldown (1.5 seconds) doesn't count as not ready.
    return start == 0 or duration <= 1.5, true
end

-- Names of the escapes ready now, in the guide's order.
function EH:Ready(list)
    list = list or self:List()
    if not list then return {} end
    local _, race = Who()
    local level = UnitLevel and P(UnitLevel("player")) or 1
    local out = {}
    for _, e in ipairs(list) do
        if #out >= self.SHOW then break end
        if EH.State(e, level, race) then out[#out + 1] = e end
    end
    return out
end

local function Names(list)
    local t = {}
    for i, e in ipairs(list) do t[i] = e.name or "?" end
    return table.concat(t, ", ")
end

-- Health watch: one hint per drop. Pure on its inputs for tests.
function EH.Watch(warned, share, fighting)
    if not share then return warned, false end
    if warned and share >= EH.SAFE then return false, false end
    if not warned and fighting and share <= EH.LOW then return true, true end
    return warned, false
end

EH.warned = false
function EH:OnHealth()
    if not Engine:GetSetting("escapeHints") then return end
    local hp, max = P(UnitHealth and UnitHealth("player")), P(UnitHealthMax and UnitHealthMax("player"))
    if not hp or not max or max <= 0 then return end
    if UnitIsDeadOrGhost and AetherGuide.Plain(UnitIsDeadOrGhost("player")) then self.warned = false return end
    local fighting = UnitAffectingCombat and P(UnitAffectingCombat("player"))
    local show
    self.warned, show = EH.Watch(self.warned, hp / max, fighting)
    if not show then return end
    local ready = self:Ready()
    if #ready == 0 then return end
    local text = L["Way out: "] .. Names(ready)
    if UIErrorsFrame and UIErrorsFrame.AddMessage then UIErrorsFrame:AddMessage(text, 1, 0.82, 0.2) end
    Say(text .. ". " .. (ready[1].when or ""))
    self.last = text
end

Engine:RegisterSlash("escape", function(rest)
    rest = (rest or ""):lower()
    if rest == "on" or rest == "off" then
        Engine:SetSetting("escapeHints", rest == "on")
        if rest == "on" then EH:Load() end
        return Say(rest == "on" and L["escape hints on: your ready escapes are named when your health drops low."]
            or L["escape hints off."])
    end
    EH:Load()
    local list = EH:List()
    if not list then return Say(L["the Hardcore escapes are in the Dungeons and classes pack."]) end
    local _, race = Who()
    local level = UnitLevel and P(UnitLevel("player")) or 1
    Say(L["your escapes, in the order to reach for them:"])
    for _, e in ipairs(list) do
        local ready, known = EH.State(e, level, race)
        if known or (not e.race or e.race == race) then
            local mark = ready and L["ready"] or known and L["not ready"]
                or (e.level and level < e.level and (L["from level %d"]):format(e.level)) or L["not known"]
            AetherGuide.Out(("  %s (%s): %s"):format(e.name or "?", mark, e.when or ""))
        end
    end
end, L["your escapes from a bad pull (/ag escape on names the ready ones when your health drops low)"])

local events = AetherGuide:EventFrame("EscapeHints")
AetherGuide.SafeRegister(events, "UNIT_HEALTH")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", Engine:Guard("escapeHints", function(_, event, unit)
    if event == "PLAYER_ENTERING_WORLD" then
        if Engine:GetSetting("escapeHints") then EH:Load() end
    elseif unit == "player" then
        EH:OnHealth()
    end
end))
