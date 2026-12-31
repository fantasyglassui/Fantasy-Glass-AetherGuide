-- AetherGuide/Departure.lua
-- Departure checklist (6.0 #6074): a checklist before you head out of town.
--   * Repairs: your most worn piece of gear.
--   * Food and drinks, ammo and reagents (Supplies.lua's amounts).
--   * Bag space.
--   * Quests: pickups and hand-ins on your route right here that you
--     haven't done, and room in your quest log for the pickups ahead.
--   * Your Hearthstone: ready or not (just so you know).
-- /ag depart shows it any time. While you're in a town (TownVisit.lua) and
-- the route's next step is out of town, a line under the step says what's
-- left, and the list goes to chat once as you set off when something's
-- missing. Nothing is saved.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local DC = {}
E.Departure = DC

DC.REPAIR = 50     -- under this % is a miss
DC.FREE = 4        -- fewer free bag slots than this is a miss
DC.HERE = 120      -- yards: a route step this close counts as "right here"
DC.LOOK = 15       -- route steps looked at for pickups and hand-ins
DC.AHEAD = 40      -- route steps looked at for quest log room
DC.FAR = 400       -- yards: a step this far off means you're heading out
DC.KEEP = 5        -- seconds a checklist is kept for the tracker

E:RegisterSetting({
    key = "departureChecklist", section = "travel", default = true,
    label = L["Departure checklist"],
    tooltip = L["In town, when the route's next step is out of town, check repairs, food, bag space and quests before you go. /ag depart shows the list any time."],
})

---------------------------------------------------------------------------
-- The checklist (pure on its facts)
---------------------------------------------------------------------------
-- facts = { durability, free, food = { {kind, have, target} }, low = { {kind,
-- name, have} }, pickups = { names }, handins = { names }, logUsed, logMax,
-- pickupsAhead, hasHearth, hearthLeft (seconds) }.
-- Returns { { id, ok = true|false|nil (nil: just so you know), text, short } }.
function DC.Check(f)
    f = f or {}
    local out = {}
    local function Add(id, ok, text, short) out[#out + 1] = { id = id, ok = ok, text = text, short = short } end
    if f.durability then
        if f.durability < DC.REPAIR then
            Add("repair", false, (L["Repair first: your gear is at %d%%."]):format(f.durability), L["repair"])
        else
            Add("repair", true, (L["Gear at %d%%."]):format(f.durability))
        end
    end
    local food = f.food or {}
    if #food > 0 then
        local parts = {}
        for _, x in ipairs(food) do
            parts[#parts + 1] = (L["%d %s (you keep %d)"]):format(x.have or 0, x.kind == "water" and L["drinks"] or L["food"], x.target or 0)
        end
        Add("food", false, (L["Buy food and drinks: you have %s."]):format(table.concat(parts, ", ")), L["food"])
    elseif f.food then
        Add("food", true, L["Food and drinks: enough."])
    end
    local low = f.low or {}
    if #low > 0 then
        local parts = {}
        for _, x in ipairs(low) do parts[#parts + 1] = ("%s (%d)"):format(tostring(x.name), x.have or 0) end
        Add("supplies", false, (L["Low on %s."]):format(table.concat(parts, ", ")), L["supplies"])
    end
    if f.free then
        if f.free < DC.FREE then
            Add("bags", false, (L["Only %d bag slots free: sell or bank something (/ag trash)."]):format(f.free), L["bag space"])
        else
            Add("bags", true, (L["%d bag slots free."]):format(f.free))
        end
    end
    local function Names(list)
        local parts = {}
        for i = 1, math.min(3, #list) do parts[i] = tostring(list[i]) end
        if #list > 3 then parts[#parts + 1] = (L["%d more"]):format(#list - 3) end
        return table.concat(parts, ", ")
    end
    local pickups, handins = f.pickups or {}, f.handins or {}
    if #handins > 0 then
        Add("handins", false, (L["Hand in here first: %s."]):format(Names(handins)), L["hand-ins"])
    end
    if #pickups > 0 then
        Add("pickups", false, (L["Pick up here first: %s."]):format(Names(pickups)), L["pickups"])
    end
    local used, max = tonumber(f.logUsed), tonumber(f.logMax)
    if used and max then
        local need = tonumber(f.pickupsAhead) or 0
        if max - used < need then
            Add("log", false, (L["Quest log: %d of %d, and the route picks up %d more soon (/ag tidy)."]):format(used, max, need), L["quest log room"])
        else
            Add("log", true, (L["Quest log: %d of %d."]):format(used, max))
        end
    end
    if f.hasHearth == false then
        Add("hearth", nil, L["Your Hearthstone isn't in your bags."])
    elseif tonumber(f.hearthLeft) and f.hearthLeft > 0 then
        Add("hearth", nil, (L["Hearthstone ready in %d min."]):format(math.ceil(f.hearthLeft / 60)))
    elseif f.hasHearth then
        Add("hearth", nil, L["Hearthstone ready."])
    end
    return out
end

-- The misses, as one short list ("repair, food"). Pure.
function DC.Misses(items)
    local out = {}
    for _, it in ipairs(items or {}) do if it.ok == false then out[#out + 1] = it.short or it.id end end
    return out
end

---------------------------------------------------------------------------
-- Facts from the game
---------------------------------------------------------------------------
local function P(v) return E.Plain(v) end

local function Yards(c1, x1, y1, c2, x2, y2)
    if not (x1 and x2) or c1 ~= c2 then return nil end
    return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2)
end

local function QuestName(step)
    if E.QuestTitle and step.questId then
        local ok, n = pcall(E.QuestTitle, E, step.questId)
        if ok and type(n) == "string" and n ~= "" then return n end
    end
    if E.DescribeStep then
        local ok, n = pcall(E.DescribeStep, E, step)
        if ok and type(n) == "string" then return n end
    end
    return tostring(step.questId or "?")
end

-- Pickups and hand-ins on the route right here, and the pickups ahead.
function DC:RouteHere()
    local _, idx, guide = E:GetActiveStep()
    local out = { pickups = {}, handins = {}, ahead = 0 }
    if not (guide and idx and E.GetUpcomingSteps) then return out end
    local c, px, py = E:GetPlayerWorldPos()
    local QL = C_QuestLog or {}
    local seen = {}
    for n, i in ipairs(E:GetUpcomingSteps(guide, idx, DC.AHEAD, DC.AHEAD * 2)) do
        local s = guide.steps[i]
        local q = s and tonumber(s.questId)
        local pickup = q and s.action == "ACCEPT"
        local nearby = n <= DC.LOOK and c
        if q and (pickup or (nearby and s.action == "TURNIN")) and not seen[s.action .. q] then
            seen[s.action .. q] = true
            local on = QL.IsOnQuest and QL.IsOnQuest(q)
            local done = pickup and QL.IsQuestFlaggedCompleted and QL.IsQuestFlaggedCompleted(q)
            if s.action == "ACCEPT" and not on and not done then out.ahead = out.ahead + 1 end
            if nearby and ((pickup and not on and not done) or (not pickup and on)) then
                local sc, sx, sy = E:GetStepWorldPos(s)
                local d = Yards(c, px, py, sc, sx, sy)
                if d and d <= DC.HERE then
                    if s.action == "ACCEPT" and not on and not done then
                        out.pickups[#out.pickups + 1] = QuestName(s)
                    elseif s.action == "TURNIN" and on and QL.ReadyForTurnIn and QL.ReadyForTurnIn(q) then
                        out.handins[#out.handins + 1] = QuestName(s)
                    end
                end
            end
        end
    end
    return out
end

function DC:Facts()
    local f = {}
    local D = E.Dashboard
    local ok, v = pcall(function() return D and D.ReadRightNow and D.ReadRightNow() end)
    v = ok and v or {}
    f.durability, f.free, f.hasHearth, f.hearthLeft = v.durability, v.free, v.hasHearth, v.hearthLeft
    local SU = E.Supplies
    if SU then
        local okF, short = pcall(SU.FoodWater, SU)
        f.food = okF and type(short) == "table" and short or nil
        local okA, low = pcall(SU.LowAmmoReagents, SU)
        f.low = okA and type(low) == "table" and low or nil
    end
    local okR, here = pcall(self.RouteHere, self)
    if okR and here then f.pickups, f.handins, f.pickupsAhead = here.pickups, here.handins, here.ahead end
    local Tidy = E.QuestLogTidy
    if Tidy and Tidy.LogQuests and Tidy.MaxQuests then
        local okL, list = pcall(Tidy.LogQuests, Tidy)
        if okL and type(list) == "table" then f.logUsed, f.logMax = #list, Tidy:MaxQuests() end
    end
    return f
end

local cache = {}
function DC:Items(fresh)
    local now = GetTime and GetTime() or os.clock()
    local rev = E.routeRevision or 0
    if not fresh and cache.at and now - cache.at < DC.KEEP and cache.rev == rev then return cache.items end
    cache.at, cache.items, cache.rev = now, DC.Check(self:Facts()), rev
    return cache.items
end

-- Are you in town with the next step out of it?
function DC:HeadingOut()
    local TV = E.TownVisit
    if not (TV and TV.wasInTown) then return false end
    local step = E:GetActiveStep()
    if not step then return false end
    local d = E.GetDistanceToStep and E:GetDistanceToStep(step)
    if tonumber(d) and d > DC.FAR then return true end
    local mid = E.GetStepPoint and E:GetStepPoint(step)
    local here = C_Map and C_Map.GetBestMapForUnit and P(C_Map.GetBestMapForUnit("player"))
    return mid ~= nil and here ~= nil and mid ~= here
end

function DC:Show()
    local items = self:Items(true)
    E:Print(L["Before you head out:"])
    for _, it in ipairs(items) do
        local mark = E:ThemeText(it.ok == true and "|cff66ff99" .. L["ok"] .. "|r" or it.ok == false and "|cffffd966" .. L["to do"] .. "|r" or "|cff999999" .. L["note"] .. "|r")
        AetherGuide.Out(("  [%s] %s"):format(mark, it.text))
    end
    if #DC.Misses(items) == 0 then AetherGuide.Out("  " .. L["All set. Have a good trip."]) end
    return items
end

E:RegisterNoteLine("departure", function()
    if not E:GetSetting("departureChecklist") or not DC:HeadingOut() then return nil end
    local miss = DC.Misses(DC:Items())
    if #miss == 0 then return nil end
    return E:ThemeText("|cffffd966") .. (L["Before you head out: %s (/ag depart)."]):format(table.concat(miss, ", ")) .. "|r"
end, 38)

-- Once per town visit, as the route leads out of town with something missing.
DC.told = false
E:RegisterCallback("STEP_CHANGED", function()
    if DC.told or not E:GetSetting("departureChecklist") then return end
    local ok, out = pcall(DC.HeadingOut, DC)
    if not (ok and out) then return end
    local items = DC:Items(true)
    if #DC.Misses(items) == 0 then return end
    DC.told = true
    DC:Show()
end)
E:RegisterCallback("TOWN_LEFT", function() DC.told = false end)

E:RegisterSlash("depart", function() DC:Show() end,
    L["a checklist before you head out: repairs, food, bag space and quests"])

local SP = E.SidePanel
if SP and SP.AddRows then
    SP:AddRows(function(context)
        if context ~= "questing" and context ~= "traveling" then return nil end
        local TV = E.TownVisit
        if not (TV and TV.wasInTown) then return nil end
        local miss = DC.Misses(DC:Items())
        if #miss == 0 then return { { text = L["Ready to head out."] } } end
        return { { word = "depart", label = (L["Before you go (%d)"]):format(#miss) } }
    end)
end
