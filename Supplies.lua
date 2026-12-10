-- AetherGuide/Supplies.lua
-- Supplies before a long stretch (4.5):
--   * Ammo and reagents: under a long step (a trip, or a stretch of route
--     with no shopping stop for a while), a line when you're low on ammo for
--     your ranged weapon or on a reagent you carry.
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
    cache[key] = minutes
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
