-- AetherGuide/HardcoreReadiness.lua
-- 6.0 #6025 Expedition readiness score and #6027 Escape preparation checklist.
--
--   * Readiness (/ag readiness): one score out of 100 for the next stretch
--     of your route (the next 30 steps that apply to you), from
--       level     30  the highest quest level ahead against yours
--       gear      30  durability and item level (the 5.0 gear check's numbers)
--       supplies  15  food, drink, ammo, reagents and bag room (Supplies.lua)
--       escapes   25  the escape checklist below
--     with what to fix first, and the stretch's risk (/ag risk, 4.0).
--   * Escape checklist (/ag escapeprep): your class escapes ready (the
--     Dungeons and classes pack's Hardcore escapes guide, EscapeHints.lua),
--     potions and bandages in your bags, your Hearthstone, a safe spot for
--     the step (SafeSpot.lua) and your health. Before a risky step a line
--     names what's missing.
-- On a Hardcore character both show on the dashboard (a Hardcore row) and
-- in the side panel while questing. Advice only.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local HR = {}
E.HardcoreReadiness = HR

HR.STRETCH = 30          -- steps ahead that make the next stretch
HR.READY = 80            -- this score or more: ready
HR.NEARLY = 60           -- this or more: nearly ready
HR.HEARTHSTONE = 6948
HR.KEEP_FOR = 5          -- seconds the bag count is kept
HR.WEIGHTS = { level = 30, gear = 30, supplies = 15, escapes = 25 }

E:RegisterSetting({ key = "readinessCheck", section = "safety", default = false, hardcoreOnly = true,
    label = L["Readiness before risky steps"],
    tooltip = L["Before a risky step, a line when you're not ready for it (level, gear, supplies, escapes), and what's missing from your escape kit. On by itself for Hardcore characters. /ag readiness and /ag escapeprep say more."] })

local function P(v) return E.Plain(v) end
local function Now() return P(GetTime and GetTime()) or 0 end
local function Clamp(x) return math.max(0, math.min(1, x)) end
local function Level() return math.max(P(UnitLevel and UnitLevel("player")) or 1, E.knownLevel or 0) end

local function Hardcore()
    local SW = E.SafeWay
    return SW and SW.IsHardcore and SW:IsHardcore() or false
end
HR.Hardcore = Hardcore

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------

-- Share of the level part: full at or over the need, nothing 3 levels under.
function HR.LevelShare(level, need)
    level, need = tonumber(level), tonumber(need)
    if not (level and need) or level >= need then return 1 end
    return Clamp(1 - (need - level) / 3)
end

-- Shares of durability (0-1) and item level against your level. Either may be nil.
function HR.GearShares(durability, avgItemLevel, level)
    local d = durability and Clamp((durability - 0.1) / 0.4) or nil
    local i
    if avgItemLevel and level then
        local gap = level - avgItemLevel
        i = Clamp(1 - (gap - 3) / 8)
    end
    return d, i
end

-- parts: { { key, weight, share (0-1, or nil when unknown), fix } }.
-- Returns the score (0-100, or nil with nothing known) and the fixes,
-- the ones that lose most first. Pure.
function HR.Score(parts)
    local got, total, fixes = 0, 0, {}
    for _, p in ipairs(parts or {}) do
        if p.share then
            got, total = got + p.weight * p.share, total + p.weight
            if p.share < 1 and p.fix then fixes[#fixes + 1] = { text = p.fix, lost = p.weight * (1 - p.share) } end
        end
    end
    if total == 0 then return nil, fixes end
    table.sort(fixes, function(a, b) return a.lost > b.lost end)
    return math.floor(got / total * 100 + 0.5), fixes
end

function HR.Verdict(score)
    if not score then return L["Not enough is known to score this."] end
    if score >= HR.READY then return L["Ready."] end
    if score >= HR.NEARLY then return L["Nearly ready: fix the first thing below."] end
    return L["Not ready: fix these before you go on."]
end

-- items: { { id, ok = true|false|nil (unknown), text } }. Returns ready, known, missing items. Pure.
function HR.Kit(items)
    local ready, known, missing = 0, 0, {}
    for _, it in ipairs(items or {}) do
        if it.ok ~= nil then
            known = known + 1
            if it.ok then ready = ready + 1 else missing[#missing + 1] = it end
        end
    end
    return ready, known, missing
end

---------------------------------------------------------------------------
-- Reading the game
---------------------------------------------------------------------------
local function Instant(id)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get then return nil end
    local ok, itemID, _, _, _, _, classID, subclassID = pcall(get, id)
    if not ok then return nil end
    return P(classID), P(subclassID)
end

local function ItemName(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name = get and P(get(id))
    return type(name) == "string" and name or ("#" .. tostring(id))
end

-- Potions (consumable subclass 1) and bandages (subclass 7) in your bags:
-- { potions = n, potionNames = { }, bandages = n }, and (8.1) food and drink
-- (5), elixirs and flasks (2, 3) and scrolls (4) as food, elixirs, scrolls.
local kit, kitAt
function HR:BagKit()
    if kit and Now() - (kitAt or 0) < HR.KEEP_FOR then return kit end
    local out = { potions = 0, bandages = 0, potionNames = {}, food = 0, elixirs = 0, scrolls = 0 }
    local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local info = C_Container and C_Container.GetContainerItemInfo
    local seen = {}
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, (numSlots and numSlots(bag)) or 0 do
            local id, count
            if info then
                local i = info(bag, slot)
                if i then id, count = P(i.itemID), P(i.stackCount) end
            elseif GetContainerItemInfo then
                local tex, c, _, _, _, _, _, _, _, itemID = GetContainerItemInfo(bag, slot)
                if tex then id, count = P(itemID), P(c) end
            end
            if id then
                local class, sub = Instant(id)
                if class == 0 and sub == 1 then
                    out.potions = out.potions + (count or 1)
                    if not seen[id] then seen[id] = true; out.potionNames[#out.potionNames + 1] = ItemName(id) end
                elseif class == 0 and sub == 7 then
                    out.bandages = out.bandages + (count or 1)
                elseif class == 0 and sub == 5 then           -- 8.1: food and drink, elixirs, scrolls
                    out.food = out.food + (count or 1)
                elseif class == 0 and (sub == 2 or sub == 3) then
                    out.elixirs = out.elixirs + (count or 1)
                elseif class == 0 and sub == 4 then
                    out.scrolls = out.scrolls + (count or 1)
                end
            end
        end
    end
    kit, kitAt = out, Now()
    return out
end

-- Seconds left on the Hearthstone, or 0; nil when it isn't in your bags.
function HR:Hearth()
    local count = (C_Item and C_Item.GetItemCount) or GetItemCount
    local have = count and P(count(HR.HEARTHSTONE))
    if have ~= nil and have < 1 then return nil end
    local cd = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if not cd then return 0 end
    local ok, start, duration = pcall(cd, HR.HEARTHSTONE)
    start, duration = ok and P(start), ok and P(duration)
    if start and duration and start > 0 and duration > 1.5 then return math.max(0, start + duration - Now()) end
    return 0
end

local function Format(seconds)
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(seconds) end
    return ("%dm"):format(math.floor((seconds or 0) / 60 + 0.5))
end

local function HealthShare()
    local hp, max = P(UnitHealth and UnitHealth("player")), P(UnitHealthMax and UnitHealthMax("player"))
    if not hp or not max or max <= 0 then return nil end
    return hp / max
end

---------------------------------------------------------------------------
-- The escape checklist (6027)
---------------------------------------------------------------------------
function HR:EscapeItems(step, load)
    local items = {}
    local EH = E.EscapeHints
    if EH and load then EH:Load() end
    local list = EH and EH.List and EH:List()
    if list then
        local race = UnitRace and P(select(2, UnitRace("player")))
        local level = Level()
        local ready, waiting = {}, {}
        for _, e in ipairs(list) do
            local ok, known = EH.State(e, level, race)
            if ok then ready[#ready + 1] = e.name or "?" elseif known then waiting[#waiting + 1] = e.name or "?" end
        end
        if #ready > 0 then
            items[#items + 1] = { id = "escapes", ok = true, text = (L["Class escapes ready: %s"]):format(table.concat(ready, ", ", 1, math.min(3, #ready))) }
        elseif #waiting > 0 then
            items[#items + 1] = { id = "escapes", ok = false, short = L["no class escape ready"],
                text = (L["No class escape ready yet (%s on cooldown)"]):format(table.concat(waiting, ", ")) }
        else
            items[#items + 1] = { id = "escapes", ok = false, short = L["no class escape known"], text = L["No class escape known yet"] }
        end
    else
        items[#items + 1] = { id = "escapes", text = L["Class escapes: the Dungeons and classes pack lists them (/ag escape)"] }
    end
    local bag = self:BagKit()
    if bag.potions > 0 then
        items[#items + 1] = { id = "potion", ok = true, text = (L["Potions: %d (%s)"]):format(bag.potions, table.concat(bag.potionNames, ", ", 1, math.min(3, #bag.potionNames))) }
    else
        items[#items + 1] = { id = "potion", ok = false, short = L["no potions"], text = L["No potions in your bags"] }
    end
    if bag.bandages > 0 then
        items[#items + 1] = { id = "bandage", ok = true, text = (L["Bandages: %d"]):format(bag.bandages) }
    else
        items[#items + 1] = { id = "bandage", ok = false, short = L["no bandages"], text = L["No bandages in your bags"] }
    end
    local hs = self:Hearth()
    if hs == nil then
        items[#items + 1] = { id = "hearth", ok = false, short = L["no Hearthstone"], text = L["No Hearthstone in your bags"] }
    elseif hs > 0 then
        items[#items + 1] = { id = "hearth", ok = false, short = L["Hearthstone on cooldown"], text = (L["Hearthstone ready in %s"]):format(Format(hs)) }
    else
        items[#items + 1] = { id = "hearth", ok = true, text = L["Hearthstone ready"] }
    end
    local SS = E.SafeSpot
    local spot = SS and SS.ForStep and step and SS:ForStep(step)
    if spot then
        items[#items + 1] = { id = "wayout", ok = true, text = SS.Text and SS.Text(spot) or L["A safe spot is known for this step"] }
    else
        local SW = E.SafeWay
        local opts = SW and SW.Options and SW:Options() or {}
        if #opts > 0 then
            items[#items + 1] = { id = "wayout", ok = true, text = (L["A way out: %s"]):format(opts[1].text) }
        else
            items[#items + 1] = { id = "wayout", ok = false, short = L["no way out known"], text = L["No safe spot or way out known here yet (/ag safe)"] }
        end
    end
    local share = HealthShare()
    if share then
        if share >= 0.9 then items[#items + 1] = { id = "health", ok = true, text = L["Health full"] }
        else items[#items + 1] = { id = "health", ok = false, short = L["rest first"], text = (L["Rest first: %d%% health"]):format(math.floor(share * 100 + 0.5)) } end
    end
    return items
end

---------------------------------------------------------------------------
-- The readiness score (6025)
---------------------------------------------------------------------------

-- The highest quest level in the next stretch, and its step.
function HR:Need(guide, idx)
    if not (guide and guide.steps) then return nil end
    local need, at, n = nil, nil, 0
    for i = idx or 1, #guide.steps do
        local s = guide.steps[i]
        if E:IsStepApplicable(s) and not E:IsStepSkipped(guide.id, i) then
            n = n + 1
            if s.questId and (s.action == "ACCEPT" or s.action == "COMPLETE") then
                local ql = E.QuestLevel and E:QuestLevel(s.questId)
                if ql and (not need or ql > need) then need, at = ql, i end
            end
            if n >= HR.STRETCH then break end
        end
    end
    return need, at
end

function HR:Parts(guide, idx, step)
    local W, level, parts = HR.WEIGHTS, Level(), {}
    local need = guide and self:Need(guide, idx)
    parts[#parts + 1] = { key = "level", weight = W.level, share = need and HR.LevelShare(level, need) or nil,
        fix = need and (L["Quests up to level %d ahead (you're %d): level a little first, or do them later."]):format(need, level) }
    local HS, RR = E.HardcoreStyle, E.RaidReady
    local dur = HS and HS.Durability and HS.Durability()
    local avg = RR and RR.AverageItemLevel and RR:AverageItemLevel()
    local d, i = HR.GearShares(dur, avg, level)
    parts[#parts + 1] = { key = "gear", weight = W.gear / 2, share = d,
        fix = dur and (L["Repair: your gear is at %d%%."]):format(math.floor(dur * 100 + 0.5)) }
    parts[#parts + 1] = { key = "itemLevel", weight = W.gear / 2, share = i,
        fix = avg and (L["Your gear is %d item levels behind your level: /ag dungeongear and quest rewards help."]):format(math.floor(level - avg + 0.5)) }
    local SU = E.Supplies
    if SU and E.Shopping then
        local problems = {}
        local ok, short = pcall(SU.FoodWater, SU)
        if ok and #short > 0 then problems[#problems + 1] = L["food and drink"] end
        local ok2, low = pcall(SU.LowAmmoReagents, SU)
        if ok2 then for _, x in ipairs(low) do problems[#problems + 1] = x.name end end
        local B = E.Bags
        local free = B and B.FreeSlots and B:FreeSlots()
        if free and free <= 2 then problems[#problems + 1] = L["bag room"] end
        parts[#parts + 1] = { key = "supplies", weight = W.supplies, share = Clamp(1 - #problems / 3),
            fix = #problems > 0 and (L["Stock up: %s (/ag shop)."]):format(table.concat(problems, ", ")) or nil }
    end
    local ready, known, missing = HR.Kit(self:EscapeItems(step))
    if known > 0 then
        local names = {}
        for _, m in ipairs(missing) do names[#names + 1] = m.short or m.text end
        parts[#parts + 1] = { key = "escapes", weight = W.escapes, share = ready / known,
            fix = #names > 0 and (L["Escape kit: %s (/ag escapeprep)."]):format(table.concat(names, ", ")) or nil }
    end
    return parts
end

-- score, fixes, risk rating of the stretch (or nil), steps looked at.
local checked
function HR:Check()
    local c = checked
    if c and Now() - c.at < HR.KEEP_FOR then return c.score, c.fixes, c.risk, c.n end
    local step, idx, guide = E:GetActiveStep()
    local score, fixes = HR.Score(self:Parts(guide, idx, step))
    local risk, n
    local HC = E.HardcoreCompanion
    if guide and HC and HC.Rate then
        local ok, r, _, _, _, count = pcall(HC.Rate, HC, guide, idx)
        if ok then risk, n = r, count end
    end
    checked = { at = Now(), score = score, fixes = fixes, risk = risk, n = n }
    return score, fixes, risk, n
end

local RISK = { low = L["low"], medium = L["medium"], high = L["high"] }

E:RegisterSlash("readiness", function()
    local score, fixes, risk = HR:Check()
    if not score then return E:Print(HR.Verdict(nil)) end
    E:Print((L["Readiness for the next stretch: %d/100. %s"]):format(score, HR.Verdict(score)))
    if risk then AetherGuide.Out("  " .. (L["The stretch's risk: %s (/ag risk)."]):format(RISK[risk] or risk)) end
    for i = 1, math.min(4, #fixes) do AetherGuide.Out(("  %d. %s"):format(i, fixes[i].text)) end
end, L["how ready you are for the next part of the route: level, gear, supplies and escapes"])

E:RegisterSlash("escapeprep", function()
    local step = E:GetActiveStep()
    local items = HR:EscapeItems(step, true)
    local ready, known = HR.Kit(items)
    E:Print((L["Escape kit: %d of %d ready."]):format(ready, known))
    for _, it in ipairs(items) do
        local mark = it.ok == true and L["ready"] or it.ok == false and L["missing"] or L["unknown"]
        AetherGuide.Out(("  [%s] %s"):format(mark, it.text))
    end
end, L["a checklist of the escape tools to carry before a risky part"])

---------------------------------------------------------------------------
-- Lines before a risky step
---------------------------------------------------------------------------
local function Risky(step)
    if type(step) ~= "table" or not step.questId or not (step.action == "ACCEPT" or step.action == "COMPLETE") then return false end
    local SD = E.StepDanger
    if SD and SD.Rate then
        local ok, rating = pcall(SD.Rate, SD, step)
        if ok and rating == "high" then return true end
    end
    return step.elite == true or (tonumber(step.groupSize) or 1) > 1
end
HR.Risky = Risky

HR.lines = {}
local function Cached(key, fn)
    local c = HR.lines[key]
    if c and Now() - c.at < 10 then return c.text or nil end
    local text = fn()
    HR.lines[key] = { at = Now(), text = text or false }
    return text
end

E:RegisterNoteLine("readinessCheck", function(step)
    if not E:HardcoreOnly("readinessCheck") or not Risky(step) then return nil end
    return Cached("ready:" .. tostring(step), function()
        local score, fixes = HR:Check()
        if not score or score >= HR.NEARLY then return nil end
        local first = fixes[1] and (" " .. fixes[1].text) or ""
        return E:ThemeText("|cffffcc66") .. (L["Not ready for this one: %d/100.%s /ag readiness"]):format(score, first) .. "|r"
    end)
end, 19)

E:RegisterNoteLine("escapePrep", function(step)
    if not E:HardcoreOnly("readinessCheck") or not Risky(step) then return nil end
    return Cached("kit:" .. tostring(step), function()
        local _, _, missing = HR.Kit(HR:EscapeItems(step))
        local names = {}
        for _, m in ipairs(missing) do if m.id ~= "health" then names[#names + 1] = m.short or m.text end end
        if #names == 0 then return nil end
        return (L["Before this: %s. /ag escapeprep"]):format(table.concat(names, ", "))
    end)
end, 20)

E:RegisterCallback("STEP_CHANGED", function() HR.lines = {}; checked = nil end)
E:OnGameEvent("BAG_UPDATE_DELAYED", "HardcoreReadiness", function() kit = nil; checked = nil; HR.lines = {} end)

---------------------------------------------------------------------------
-- The dashboard's Hardcore row and the side panel
---------------------------------------------------------------------------

-- The dashboard chips: { text, tip, click }. Only on Hardcore characters.
function HR.Items()
    if not Hardcore() then return {} end
    local function Run(word) return function() local c = E.slashCommands and E.slashCommands[word]; if c and c.fn then c.fn("") end end end
    local out = {}
    local score, fixes = HR:Check()
    if score then
        out[#out + 1] = { text = (L["Ready %d/100"]):format(score), click = Run("readiness"),
            tip = function()
                local lines = { HR.Verdict(score) }
                for i = 1, math.min(3, #fixes) do lines[#lines + 1] = fixes[i].text end
                return L["Readiness for the next stretch"], lines
            end }
    end
    local step = E:GetActiveStep()
    local ready, known = HR.Kit(HR:EscapeItems(step))
    if known > 0 then
        out[#out + 1] = { text = (L["Escape kit %d/%d"]):format(ready, known), click = Run("escapeprep"),
            tip = function()
                local lines = {}
                for _, it in ipairs(HR:EscapeItems(step)) do lines[#lines + 1] = it.text end
                return L["Escape kit"], lines
            end }
    end
    local SH = E.SurvivalHistory
    if SH and SH:On() then
        local sum = SH.Summary(SH:Store().events)
        out[#out + 1] = { text = (L["Close calls %d"]):format(sum.close), click = Run("survival"),
            tip = function() return L["Survival history"], { (L["%d close calls and %d deaths noted."]):format(sum.close, sum.deaths) } end }
    end
    local HM = E.HazardMap
    if HM then
        local near = HM:Near(HM.NEAR_YARDS)
        if #near > 0 then
            out[#out + 1] = { text = (L["Danger near %d"]):format(#near), click = Run("hazards"),
                tip = function() return L["Dangerous places near you"], { HM.Text(near[1]) } end }
        end
    end
    local RC = E.RecoveryRoute
    if RC and RC.Fresh and RC:Fresh() then
        out[#out + 1] = { text = L["Back to the route"], click = Run("saferoute"),
            tip = function() return L["Back to the route"], { L["The safest way back after a death or a run."] } end }
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "hardcore", order = 53, head = L["Hardcore"], items = HR.Items })
end

local SP = E.SidePanel
if SP and SP.Rows and SP.Info and not SP.hardcoreHooked then
    SP.hardcoreHooked = true
    local baseInfo, baseRows = SP.Info, SP.Rows
    function SP:Info(context, step)
        local info = baseInfo(self, context, step)
        if context == "questing" and Hardcore() then
            local ok, score = pcall(HR.Check, HR)
            if ok then info.readiness = score end
            local RC = E.RecoveryRoute
            info.recover = RC and RC.Fresh and RC:Fresh() or nil
        end
        return info
    end
    function SP.Rows(context, info)
        local rows = baseRows(context, info)
        if context == "questing" and info and (info.readiness or info.recover) then
            if info.readiness then rows[#rows + 1] = { text = (L["Ready: %d/100"]):format(info.readiness) } end
            rows[#rows + 1] = { word = "readiness", label = L["Readiness"] }
            rows[#rows + 1] = { word = "escapeprep", label = L["Escape kit"] }
            if info.recover then rows[#rows + 1] = { word = "saferoute", label = L["Back to the route"] } end
        end
        return rows
    end
end
