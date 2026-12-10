-- AetherGuide/SpellRanks.lua
-- Spell rank reminder (roadmap, 4.0): after training, a line under the step
-- names action bar buttons that still cast an old rank of a spell you know a
-- higher rank of, so you can drag the new one on.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SR = {}
Engine.SpellRanks = SR

SR.ACTION_SLOTS = 120

Engine:RegisterSetting({
    key = "spellRankReminder", section = "quests", default = true,
    label = "Point out old spell ranks",
    tooltip = "After training, say which action bar buttons still cast an old rank of a spell.",
    onChange = function() SR:Scan() end,
})

-- "Rank 3" (in any language: the number is what counts) -> 3, else nil. Pure.
function SR.RankNumber(text)
    if type(text) ~= "string" then return nil end
    return tonumber(text:match("(%d+)"))
end

-- Buttons on an old rank. known = { name = highestRank }, bar = { { name,
-- rank } ... }. Returns { { name, rank, best } ... } once per spell. Pure.
function SR.Outdated(known, bar)
    local out, seen = {}, {}
    for _, b in ipairs(bar) do
        local best = b.name and known[b.name]
        if best and b.rank and b.rank < best and not seen[b.name] then
            seen[b.name] = true
            out[#out + 1] = { name = b.name, rank = b.rank, best = best }
        end
    end
    table.sort(out, function(a, c) return a.name < c.name end)
    return out
end

---------------------------------------------------------------------------
-- Reading the spellbook and the bars
---------------------------------------------------------------------------
local function SpellRank(id)
    if GetSpellSubtext then
        local ok, t = pcall(GetSpellSubtext, id)
        if ok then return SR.RankNumber(t) end
    end
    return nil
end

function SR:Known()
    local known = {}
    if not (GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemName) then return known end
    local book = BOOKTYPE_SPELL or "spell"
    for tab = 1, GetNumSpellTabs() do
        local _, _, offset, count = GetSpellTabInfo(tab)
        for i = (offset or 0) + 1, (offset or 0) + (count or 0) do
            local ok, name, sub = pcall(GetSpellBookItemName, i, book)
            local rank = ok and SR.RankNumber(sub)
            if name and rank and rank > (known[name] or 0) then known[name] = rank end
        end
    end
    return known
end

function SR:Bar()
    local bar = {}
    if not GetActionInfo then return bar end
    for slot = 1, self.ACTION_SLOTS do
        local kind, id = GetActionInfo(slot)
        if kind == "spell" and id then
            local name = GetSpellInfo and GetSpellInfo(id)
            local rank = SpellRank(id)
            if name and rank then bar[#bar + 1] = { name = name, rank = rank } end
        end
    end
    return bar
end

SR.outdated = {}
function SR:Scan()
    if not Engine:GetSetting("spellRankReminder") then self.outdated = {} return self.outdated end
    self.outdated = SR.Outdated(self:Known(), self:Bar())
    return self.outdated
end

function SR:NoteLine()
    if not Engine:GetSetting("spellRankReminder") or #self.outdated == 0 then return nil end
    local parts = {}
    for i = 1, math.min(3, #self.outdated) do
        local o = self.outdated[i]
        parts[#parts + 1] = (L["%s (rank %d, you know rank %d)"]):format(o.name, o.rank, o.best)
    end
    local more = #self.outdated > 3 and (L[" and %d more"]):format(#self.outdated - 3) or ""
    return AetherGuide:ThemeText(L["|cffffd966Old ranks on your bars:|r "]) .. table.concat(parts, ", ") .. more .. "."
end

Engine:RegisterNoteLine("spellRanks", function() return SR:NoteLine() end, 65)

local events = AetherGuide:EventFrame("SpellRanks")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB", "LEARNED_SPELL_IN_SKILL_LINE", "ACTIONBAR_SLOT_CHANGED" }) do
    AetherGuide.SafeRegister(events, e)
end
local pending = false
events:SetScript("OnEvent", Engine:Guard("spellRanks", function()
    -- Bars change a slot at a time while you drag: look once things settle.
    if pending then return end
    if C_Timer and C_Timer.After then
        pending = true
        C_Timer.After(0.5, function() pending = false; SR:Scan() end)
    else
        SR:Scan()
    end
end))
