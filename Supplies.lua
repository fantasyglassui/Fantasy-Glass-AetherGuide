-- AetherGuide/Supplies.lua
-- Supplies before a long stretch (4.5):
--   * Ammo and reagents: under a long step (a trip, or a stretch of route
--     with no shopping stop for a while), a line when you're low on ammo for
--     your ranged weapon or on a reagent you carry.
--   * Food and water: at the last shopping stop before a long stretch (or at
--     any merchant you open while on the route), a line when you carry less
--     food or water than you top up to. Not shown while "Shopping stops" is
--     on: then it's bought for you.
-- "Low" is under a quarter of the amount you top up to (/ag shop), so it
-- follows your own targets. The next shopping stop is the next route step
-- marked as a vendor (vendor = {...}, the same stops "Shopping stops" uses);
-- how far off it is comes from the route's time estimate (ClassTime). A route
-- that marks no vendors gets no "no shop for a while" guess.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SU = {}
Engine.Supplies = SU

SU.LOW_SHARE = 0.25     -- under this share of your target counts as low
SU.LONG = 30            -- minutes without a shopping stop that count as a long stretch
SU.LOOK = 150           -- steps looked ahead for the next shopping stop

Engine:RegisterSetting({
    key = "suppliesCheck", section = "gear", default = true,
    label = "Warn when low on ammo or reagents",
    tooltip = "Under a long trip, or before a long stretch with no shopping stop, say when you're low on ammo or a reagent you carry (under a quarter of what /ag shop tops up to).",
})

Engine:RegisterSetting({
    key = "foodWaterCheck", section = "gear", default = true,
    label = "Remind me to buy food and water",
    tooltip = "At the last shopping stop before a long stretch, or a merchant you open on the route, say when you carry less food or water than /ag shop tops up to.",
})

local function P(v) return Engine.Plain(v) end

---------------------------------------------------------------------------
-- The route ahead
---------------------------------------------------------------------------
-- Does a step stop at a vendor for this kind (any kind when kind is nil)?
function SU.SellsHere(step, kind)
    local v = type(step) == "table" and step.vendor
    if type(v) ~= "table" then return false end
    if not kind then return next(v) ~= nil end
    return v[kind] == true
end

-- Index of the next shopping stop for a kind after idx, or nil.
function SU.NextStop(guide, idx, kind)
    if not (guide and guide.steps and idx) then return nil end
    for i = idx + 1, math.min(#guide.steps, idx + SU.LOOK) do
        local s = guide.steps[i]
        if SU.SellsHere(s, kind) and Engine:IsStepApplicable(s) and not Engine:IsStepSkipped(guide.id, i) then return i end
    end
    return nil
end

-- Does the route mark vendors at all? (no marks: no guesses)
local marks = setmetatable({}, { __mode = "k" })
function SU.MarksVendors(guide)
    if not (guide and guide.steps) then return false end
    if marks[guide] == nil then
        marks[guide] = false
        for _, s in ipairs(guide.steps) do
            if SU.SellsHere(s) then marks[guide] = true break end
        end
    end
    return marks[guide]
end

local cache = {}
-- Minutes until the next shopping stop for a kind: minutes, or nil when the
-- route doesn't mark vendors; math.huge when there's none in the look-ahead.
function SU:MinutesToShop(guide, idx, kind)
    if not SU.MarksVendors(guide) then return nil end
    local key = tostring(guide.id) .. ":" .. tostring(idx) .. ":" .. tostring(kind)
    if cache[key] ~= nil then return cache[key] end
    local stop = SU.NextStop(guide, idx, kind)
    local minutes = math.huge
    if stop and Engine.ClassTime and Engine.ClassTime.Minutes then
        local ok, m = pcall(Engine.ClassTime.Minutes, Engine.ClassTime, guide, idx, stop)
        minutes = ok and tonumber(m) or math.huge
    end
    AetherGuide.BoundedSet(cache, key, minutes, 256)
    return minutes
end
Engine:RegisterCallback("STEP_CHANGED", function() cache = {} end)

-- A long trip or a long stretch before the next shop?
function SU:IsLongStretch(step, guide, idx, kind)
    if Engine.Bags and Engine.Bags.IsLongTrip and Engine.Bags:IsLongTrip(step) then return true end
    local m = guide and idx and self:MinutesToShop(guide, idx, kind)
    return m ~= nil and m >= SU.LONG
end

---------------------------------------------------------------------------
-- What you carry
---------------------------------------------------------------------------
-- Is a count low against a target? Pure.
function SU.IsLow(have, target)
    target = tonumber(target) or 0
    if target <= 0 then return false end
    return (tonumber(have) or 0) < math.max(1, math.floor(target * SU.LOW_SHARE))
end

-- Reagents you carry, each with its count: { { id, count } }.
function SU:Reagents()
    local Shop = Engine.Shopping
    local counts, order = {}, {}
    local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local info = C_Container and C_Container.GetContainerItemInfo
    if not (Shop and numSlots and info) then return {} end
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, (P(numSlots(bag)) or 0) do
            local it = info(bag, slot)
            local id = it and P(it.itemID)
            if id and Shop:Classify(id) == "reagents" then
                if not counts[id] then order[#order + 1] = id end
                counts[id] = (counts[id] or 0) + (P(it.stackCount) or 1)
            end
        end
    end
    local out = {}
    for _, id in ipairs(order) do out[#out + 1] = { id = id, count = counts[id] } end
    return out
end

local function ItemName(id)
    return Engine.ItemName and Engine:ItemName(id) or ("item " .. tostring(id))
end

-- What you're low on: { { kind, name, have } } for ammo and reagents.
function SU:LowAmmoReagents()
    local Shop = Engine.Shopping
    if not Shop then return {} end
    local t = Shop:Targets()
    local out = {}
    if Shop:Wants("ammo") then
        local ammoKind = Shop:AmmoKind()
        local have = Shop:Have("ammo", ammoKind)
        if SU.IsLow(have, t.ammo) then
            out[#out + 1] = { kind = "ammo", name = ammoKind == 3 and L["bullets"] or L["arrows"], have = have }
        end
    end
    for _, r in ipairs(self:Reagents()) do
        if SU.IsLow(r.count, t.reagents) then
            out[#out + 1] = { kind = "reagents", name = ItemName(r.id), have = r.count }
        end
    end
    return out
end

local function List(low)
    local parts = {}
    for _, x in ipairs(low) do parts[#parts + 1] = ("%s (%d)"):format(x.name, x.have) end
    return table.concat(parts, ", ")
end

-- The line under a step, or nil.
function SU:AmmoLine(step, guide, idx)
    if not Engine:GetSetting("suppliesCheck") or type(step) ~= "table" then return nil end
    if SU.SellsHere(step, "ammo") or SU.SellsHere(step, "reagents") then return nil end -- you're at the shop
    local low = self:LowAmmoReagents()
    if #low == 0 then return nil end
    local kind = low[1].kind
    if not self:IsLongStretch(step, guide, idx, kind) then return nil end
    local m = guide and idx and self:MinutesToShop(guide, idx, kind)
    local text
    if m and m ~= math.huge then
        text = (L["Low on %s, and the next shopping stop is about %d min away."]):format(List(low), math.floor(m + 0.5))
    else
        text = (L["Low on %s before a long stretch."]):format(List(low))
    end
    return AetherGuide:ThemeText("|cffffd966") .. text .. "|r"
end

Engine:RegisterNoteLine("suppliesAmmo", function(step, guide, idx) return SU:AmmoLine(step, guide, idx) end, 46)

---------------------------------------------------------------------------
-- Food and water at the last stop
---------------------------------------------------------------------------
-- What you're short of: { { kind, have, target } } for food and water. Pure
-- on its input: have = { food = n, water = n }, targets, wants = { kind = bool }.
function SU.Short(have, targets, wants)
    local out = {}
    for _, kind in ipairs({ "water", "food" }) do
        local t = tonumber(targets[kind]) or 0
        if wants[kind] and t > 0 and (have[kind] or 0) < t then
            out[#out + 1] = { kind = kind, have = have[kind] or 0, target = t }
        end
    end
    return out
end

function SU:FoodWater()
    local Shop = Engine.Shopping
    if not Shop then return {} end
    local have, wants = {}, {}
    for _, kind in ipairs({ "food", "water" }) do
        wants[kind] = Shop:Wants(kind)
        have[kind] = wants[kind] and Shop:Have(kind) or 0
    end
    return SU.Short(have, Shop:Targets(), wants)
end

local NAMES = { food = L["food"], water = L["drinks"] }
local function ShortList(short)
    local parts = {}
    for _, x in ipairs(short) do parts[#parts + 1] = (L["%d %s (you keep %d)"]):format(x.have, NAMES[x.kind], x.target) end
    return table.concat(parts, ", ")
end

-- The food and water text when the next stop for them is far, or nil.
function SU:FoodWaterText(guide, idx)
    if not Engine:GetSetting("foodWaterCheck") or Engine:GetSetting("shoppingStops") == true then return nil end
    if not (guide and idx) then return nil end
    local short = self:FoodWater()
    if #short == 0 then return nil end
    -- The nearest next stop for any of the kinds you're short of.
    local m = math.huge
    for _, x in ipairs(short) do
        local mk = self:MinutesToShop(guide, idx, x.kind)
        if mk == nil then return nil end -- the route marks no vendors: no guess
        m = math.min(m, mk)
    end
    if m < SU.LONG then return nil end
    if m == math.huge then
        return (L["No food or drink stop on the route for a long while: you have %s."]):format(ShortList(short))
    end
    return (L["The next food or drink stop is about %d min away: you have %s."]):format(math.floor(m + 0.5), ShortList(short))
end

-- Under a shopping stop for food or water.
function SU:FoodLine(step, guide, idx)
    if not (SU.SellsHere(step, "food") or SU.SellsHere(step, "water")) then return nil end
    local text = self:FoodWaterText(guide, idx)
    return text and (AetherGuide:ThemeText("|cffffd966") .. text .. "|r") or nil
end

Engine:RegisterNoteLine("suppliesFood", function(step, guide, idx) return SU:FoodLine(step, guide, idx) end, 46)

-- At any merchant on the route: say it once in chat.
local merchantEvents = AetherGuide:EventFrame("Supplies")
AetherGuide.SafeRegister(merchantEvents, "MERCHANT_SHOW")
merchantEvents:SetScript("OnEvent", Engine:Guard("supplies", function()
    local _, idx, guide = Engine:GetActiveStep()
    local text = SU:FoodWaterText(guide, idx)
    if text then AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
end))
