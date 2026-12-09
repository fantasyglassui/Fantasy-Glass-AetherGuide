-- AetherGuide/RouteData.lua
-- Extra route data that guide packs hand to the engine (4.0): grinding spots,
-- quest chains and pictures of hard-to-find spots. The data isn't tied to one
-- guide, so a pack registers it once and every route can use it:
--
--   AetherGuide:RegisterRouteData({
--       grindSpots = { { m = uiMapId, x = 0-100, y = 0-100, lo = minLevel, hi = maxLevel,
--                        n = spawns, mobs = "Name, Name" }, ... },
--       chains = { { name = "Chain name", quests = { questId, ... } }, ... },
--       pictures = { addon = "AddOnFolder", folder = "Art\\Spots",
--                    have = { [key] = "file" }, hints = { [key] = "what to look for" } },
--   })
--
-- Nothing is shipped in the engine itself: GrindSpots.lua, QuestChains.lua
-- and SpotPictures.lua read whatever packs registered.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

local RD = { grindSpots = {}, chains = {}, chainOf = {}, pictures = {}, hints = {}, sources = 0 }
Engine.RouteData = RD

local function valid(n, lo, hi) return type(n) == "number" and n == n and n >= lo and n <= hi end

function AetherGuide:RegisterRouteData(data)
    if type(data) ~= "table" then return false end
    for _, s in ipairs(type(data.grindSpots) == "table" and data.grindSpots or {}) do
        if type(s) == "table" and tonumber(s.m) and valid(s.x, 0, 100) and valid(s.y, 0, 100)
            and tonumber(s.lo) and tonumber(s.hi) then
            RD.grindSpots[#RD.grindSpots + 1] = s
        end
    end
    for _, c in ipairs(type(data.chains) == "table" and data.chains or {}) do
        if type(c) == "table" and type(c.quests) == "table" and #c.quests >= 2 then
            RD.chains[#RD.chains + 1] = c
            for _, q in ipairs(c.quests) do
                if tonumber(q) and not RD.chainOf[q] then RD.chainOf[q] = c end
            end
        end
    end
    local p = data.pictures
    if type(p) == "table" and type(p.addon) == "string" then
        local folder = type(p.folder) == "string" and p.folder or "Art"
        for key, file in pairs(type(p.have) == "table" and p.have or {}) do
            if type(key) == "string" and type(file) == "string" then
                RD.pictures[key] = ("Interface\\AddOns\\%s\\%s\\%s"):format(p.addon, folder, file)
            end
        end
        for key, hint in pairs(type(p.hints) == "table" and p.hints or {}) do
            if type(key) == "string" and type(hint) == "string" then RD.hints[key] = hint end
        end
    end
    RD.sources = RD.sources + 1
    self:FireEvent("ROUTE_DATA_REGISTERED", data)
    return true
end

-- The chain a quest belongs to, or nil.
function RD:ChainFor(questId)
    return self.chainOf[tonumber(questId) or 0]
end
