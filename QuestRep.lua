-- AetherGuide/QuestRep.lua
-- Quest reputation impact (7.0, 7014): how handing in a quest moves your
-- standing with a faction, and what the rest of your route adds up to.
--
-- The amounts come from what the add-on already has, never guessed:
--   * what the quest gave you when you handed it in before, on any of your
--     characters (QuestLearn.lua: gains and, since 7.0, losses), and
--   * the reputation packs' numbers (repQuests on a reputation guide,
--     repTurnins on its hand-in stops; the same data /ag reps uses).
-- Your standing is read from the game. Under a hand-in step: "Darnassus
-- +250: 7% of the way to Honored." /ag questrep [quest] explains one quest,
-- or, with no quest, what your route ahead gives each faction.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QRp = {}
E.QuestRep = QRp

QRp.NAMES = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
QRp.LOOK_AHEAD = 400

E:RegisterSetting({
    key = "questRepImpact", section = "quests", default = true,
    label = L["Quest reputation impact"],
    tooltip = L["Under a hand-in step, how far the quest's reputation takes you toward the next standing, when the amount is known. /ag questrep explains a quest or your route ahead."],
})

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Title(q) return E:QuestTitle(q) or ("#" .. tostring(q)) end
local function StandingName(s) return L[QRp.NAMES[s] or "Neutral"] end

---------------------------------------------------------------------------
-- The impact (pure)
---------------------------------------------------------------------------

-- r = { standing (1-8), current, maximum } (points into the standing and
-- its width). Returns { left (to the next standing), share (0-1 of that),
-- reaches (true when the amount reaches it), next (standing) } or nil. Pure.
function QRp.Impact(amount, r)
    amount = tonumber(amount)
    if not (amount and r and r.standing and r.current and r.maximum) then return nil end
    if amount < 0 then
        return { loss = true, share = math.min(1, -amount / math.max(1, r.maximum)), left = r.current }
    end
    if r.standing >= 8 then return { capped = true } end
    local left = math.max(0, r.maximum - r.current)
    return { left = left, share = left > 0 and math.min(1, amount / left) or 1, reaches = amount >= left, next = r.standing + 1 }
end

-- One faction line. Pure.
function QRp.Text(name, amount, r, learned)
    local sign = amount < 0 and tostring(amount) or ("+" .. amount)
    local head = ("%s %s"):format(name, sign) .. (learned and (" " .. L["(learned)"]) or "")
    local im = QRp.Impact(amount, r)
    if not im then return head end
    if im.capped then return head .. ": " .. L["you're already Exalted"] end
    if im.loss then return head .. ": " .. (L["it lowers your %s standing"]):format(StandingName(r.standing)) end
    if im.reaches then return head .. ": " .. (L["takes you to %s"]):format(StandingName(im.next)) end
    return head .. ": " .. (L["%d%% of the way to %s (%d to go)"]):format(math.floor(im.share * 100 + 0.5), StandingName(im.next), im.left)
end

-- Sums by faction. entries = { { name, amount } }. Returns { { name,
-- amount, quests } }, biggest first. Pure.
function QRp.Sum(entries)
    local by, out = {}, {}
    for _, e in ipairs(entries) do
        local s = by[e.name]
        if not s then s = { name = e.name, amount = 0, quests = 0 }; by[e.name] = s; out[#out + 1] = s end
        s.amount, s.quests = s.amount + e.amount, s.quests + 1
    end
    table.sort(out, function(a, b) if a.amount ~= b.amount then return a.amount > b.amount end; return a.name < b.name end)
    return out
end

---------------------------------------------------------------------------
-- Amounts and standings in the game
---------------------------------------------------------------------------
local packIndex, packRev
-- { [quest] = { { factionId, rep } } } from the reputation guides.
function QRp:PackRep()
    local rev = E.registryRevision
    if packIndex and packRev == rev then return packIndex end
    local out = {}
    local function Add(q, fid, rep)
        q, fid, rep = tonumber(q), tonumber(fid), tonumber(rep)
        if not (q and fid and rep) then return end
        out[q] = out[q] or {}
        for _, e in ipairs(out[q]) do if e.factionId == fid then return end end
        table.insert(out[q], { factionId = fid, rep = rep })
    end
    for _, g in pairs(E.GetAllGuides and E:GetAllGuides() or {}) do
        if type(g) == "table" then
            for _, row in ipairs(type(g.repQuests) == "table" and g.repQuests or {}) do
                if type(row) == "table" then Add(row[1] or row.questId, g.reputationFactionId, row[2] or row.rep) end
            end
            for _, s in ipairs(type(g.steps) == "table" and g.steps or {}) do
                for _, row in ipairs(type(s.repTurnins) == "table" and s.repTurnins or {}) do
                    if type(row) == "table" then Add(row.questId, row.factionId, row.rep) end
                end
            end
        end
    end
    packIndex, packRev = out, rev
    return out
end

-- Your standings by faction name: { [name] = { id, standing, current, maximum } }
-- (read again at most every few seconds).
local stCache, stAt
function QRp.Standings()
    local now = GetTime and GetTime() or 0
    if stCache and stAt and now - stAt < 5 then return stCache end
    local out = {}
    local function Put(name, id, standing, lo, hi, value)
        name, id, standing, lo, hi, value = Plain(name), Plain(id), Plain(standing), Plain(lo), Plain(hi), Plain(value)
        if type(name) ~= "string" or not tonumber(standing) or not tonumber(lo) or not tonumber(hi) or not tonumber(value) then return end
        out[name] = { id = tonumber(id), name = name, standing = tonumber(standing), current = value - lo, maximum = hi - lo }
    end
    if C_Reputation and C_Reputation.GetNumFactions and C_Reputation.GetFactionDataByIndex then
        for i = 1, tonumber(Plain(C_Reputation.GetNumFactions())) or 0 do
            local ok, d = pcall(C_Reputation.GetFactionDataByIndex, i)
            if ok and type(d) == "table" and not Plain(d.isHeader) then
                Put(d.name, d.factionID, d.reaction, d.currentReactionThreshold, d.nextReactionThreshold, d.currentStanding)
            end
        end
    elseif GetNumFactions and GetFactionInfo then
        for i = 1, tonumber(Plain(GetNumFactions())) or 0 do
            local name, _, standing, lo, hi, value, _, _, isHeader, _, hasRep, _, _, id = GetFactionInfo(i)
            if not Plain(isHeader) or Plain(hasRep) then Put(name, id, standing, lo, hi, value) end
        end
    end
    stCache, stAt = out, now
    return out
end

local function NameOf(fid, standings)
    for name, r in pairs(standings) do if r.id == fid then return name, r end end
    local RP = E.RepProgress
    local r = RP and RP.Read and RP.Read(fid)
    if r and r.name then return r.name, r end
    return nil
end

-- What a quest gives: { { name, amount, learned, r } } (r: your standing).
function QRp:For(q, standings)
    q = tonumber(q)
    local out, seen = {}, {}
    if not q then return out end
    standings = standings or QRp.Standings()
    local store = AetherGuideDB and AetherGuideDB.questLearn
    local e = type(store) == "table" and store[q]
    if type(e) == "table" and type(e.rep) == "table" then
        local names = {}
        for name in pairs(e.rep) do names[#names + 1] = name end
        table.sort(names)
        for _, name in ipairs(names) do
            local n = tonumber(e.rep[name])
            if n then
                seen[name] = true
                out[#out + 1] = { name = name, amount = n, learned = true, r = standings[name] }
            end
        end
    end
    for _, p in ipairs(self:PackRep()[q] or {}) do
        local name, r = NameOf(p.factionId, standings)
        name = name or ("#" .. p.factionId)
        if not seen[name] then
            seen[name] = true
            out[#out + 1] = { name = name, amount = p.rep, learned = false, r = r }
        end
    end
    return out
end

-- The text lines for a quest: { strings }.
function QRp:Lines(q)
    local out = {}
    for _, f in ipairs(self:For(q)) do out[#out + 1] = QRp.Text(f.name, f.amount, f.r, f.learned) end
    return out
end

-- What the route ahead gives each faction: sums, and how many hand-ins
-- ahead have no amount we know.
function QRp:Ahead()
    local _, idx, guide = E:GetActiveStep()
    local entries, unknown = {}, 0
    if not (guide and idx) then return {}, 0 end
    local standings = QRp.Standings()
    for i = idx, math.min(#guide.steps, idx + QRp.LOOK_AHEAD) do
        local s = guide.steps[i]
        local q = tonumber(s.questId)
        if q and s.action == "TURNIN" and E:IsStepApplicable(s) and not E:IsStepSkipped(guide.id, i)
            and not (E.IsQuestDone and E:IsQuestDone(q)) then
            local list = self:For(q, standings)
            if #list == 0 then unknown = unknown + 1 end
            for _, f in ipairs(list) do entries[#entries + 1] = { name = f.name, amount = f.amount } end
        end
    end
    local sums = QRp.Sum(entries)
    for _, s in ipairs(sums) do s.r = standings[s.name] end
    return sums, unknown
end

E:RegisterNoteLine("questRep", function(step)
    if not E:GetSetting("questRepImpact") or type(step) ~= "table" or step.action ~= "TURNIN" then return nil end
    local list = QRp:For(step.questId)
    local parts = {}
    for _, f in ipairs(list) do
        if f.r then parts[#parts + 1] = QRp.Text(f.name, f.amount, f.r, false) end
    end
    if #parts == 0 then return nil end
    return E:ColorText("muted", (L["Reputation: %s."]):format(table.concat(parts, "; ")))
end, 15)

E:RegisterSlash("questrep", function(rest)
    rest = tostring(rest or "")
    local QI = E.QuestIntel
    if rest:match("%S") then
        local q = QI and QI.FindQuest(rest)
        if not q then return Say(L["Name a quest: /ag questrep <quest name or id>."]) end
        local lines = QRp:Lines(q)
        if #lines == 0 then
            return Say((L["We don't know what reputation %s gives. Hand it in once and it's learned."]):format(Title(q)))
        end
        Say((L["Reputation from %s:"]):format(Title(q)))
        for _, line in ipairs(lines) do AetherGuide.Out("  " .. line) end
        return
    end
    local sums, unknown = QRp:Ahead()
    if #sums == 0 then
        Say(L["No reputation we know of from the hand-ins ahead on your route."])
    else
        Say(L["Reputation from the hand-ins ahead on your route:"])
        for _, s in ipairs(sums) do
            AetherGuide.Out("  " .. QRp.Text(s.name, s.amount, s.r, false) .. " " .. (L["(%d quests)"]):format(s.quests))
        end
    end
    if unknown > 0 then
        Say((L["%d hand-ins ahead have no amount we know yet: hand them in once and they're learned."]):format(unknown))
    end
end, L["how a quest's reputation moves your standing; with no quest, what your route ahead gives each faction"])
