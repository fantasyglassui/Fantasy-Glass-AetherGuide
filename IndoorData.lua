-- AetherGuide/IndoorData.lua
-- Known cave and building entrances and floors (5.0 #47). CaveEntrance.lua
-- and Floors.lua learn the way in and the floor of a step when you do it.
-- This file lets that knowledge be shared, so the hints work the first time:
--   * packs ship it with RegisterRouteData:
--       AetherGuide:RegisterRouteData({
--           entrances = { ["1429:48.9:41.6"] = { m = uiMapId, x = 0-100, y = 0-100 } },
--           floors = { ["1429:48.9:41.6"] = uiMapId },
--           indoorCodes = { "AGC1 ...", ... },  -- lines from /ag caves export
--       })
--     (keys are step spots as Guidance.SpotKey makes them);
--   * /ag caves export prints what this account has learned, as short lines;
--   * /ag caves import <line> adds a line someone shared (kept for the account).
-- What you learned yourself comes first, then imports, then what packs ship.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local ID = { shipped = { entrances = {}, floors = {} } }
E.IndoorData = ID
ID.PREFIX = "AGC1"
ID.LINE = 230 -- characters per exported line (chat takes 255)

local function Num(v, lo, hi) v = tonumber(v); return v and v == v and v >= lo and v <= hi and v or nil end
local function ValidKey(k) return type(k) == "string" and k:match("^%d+:%-?[%d%.]+:%-?[%d%.]+$") ~= nil end

-- A clean entrance { map, x (0-1), y (0-1) } from pack form (m, x, y in
-- 0-100) or saved form (map, x, y in 0-1), or nil. Pure.
function ID.Entrance(e)
    if type(e) ~= "table" then return nil end
    if e.m then
        local m, x, y = Num(e.m, 1, 1e6), Num(e.x, 0, 100), Num(e.y, 0, 100)
        return m and x and y and { map = m, x = x / 100, y = y / 100 } or nil
    end
    local m, x, y = Num(e.map, 1, 1e6), Num(e.x, 0, 1), Num(e.y, 0, 1)
    return m and x and y and { map = m, x = x, y = y } or nil
end

-- Read one exported line into { entrances, floors }, or nil. Pure.
-- Form: "AGC1 e1429:48.9:41.6=1429,45.0,50.0;f1429:48.9:41.6=1430;..."
function ID.Decode(line)
    if type(line) ~= "string" then return nil end
    local body = line:match("^%s*" .. ID.PREFIX .. "%s+(.-)%s*$")
    if not body then return nil end
    local out, n = { entrances = {}, floors = {} }, 0
    for part in body:gmatch("[^;]+") do
        local kind, key, val = part:match("^%s*([ef])([^=]+)=(.+)$")
        if kind == "e" and ValidKey(key) then
            local m, x, y = val:match("^(%d+),([%d%.]+),([%d%.]+)$")
            local e = ID.Entrance({ m = m, x = x, y = y })
            if e then out.entrances[key] = e; n = n + 1 end
        elseif kind == "f" and ValidKey(key) then
            local m = Num(val, 1, 1e6)
            if m then out.floors[key] = m; n = n + 1 end
        end
    end
    return n > 0 and out or nil
end

-- Lines for a set of entrances and floors, each one importable alone. Pure.
function ID.Encode(entrances, floors, width)
    width = width or ID.LINE
    local parts = {}
    local function Sorted(t)
        local keys = {}
        for k in pairs(t or {}) do if ValidKey(k) then keys[#keys + 1] = k end end
        table.sort(keys)
        return keys
    end
    for _, k in ipairs(Sorted(entrances)) do
        local e = ID.Entrance(entrances[k])
        if e then parts[#parts + 1] = ("e%s=%d,%.1f,%.1f"):format(k, e.map, e.x * 100, e.y * 100) end
    end
    for _, k in ipairs(Sorted(floors)) do
        local m = Num(floors[k], 1, 1e6)
        if m then parts[#parts + 1] = ("f%s=%d"):format(k, m) end
    end
    local lines, cur = {}, nil
    for _, p in ipairs(parts) do
        if cur and #cur + 1 + #p > width then lines[#lines + 1] = cur; cur = nil end
        cur = cur and (cur .. ";" .. p) or (ID.PREFIX .. " " .. p)
    end
    if cur then lines[#lines + 1] = cur end
    return lines
end

-- Add decoded data into a store { entrances, floors }; returns how many. Pure.
function ID.Merge(store, data)
    local n = 0
    for k, e in pairs(type(data) == "table" and type(data.entrances) == "table" and data.entrances or {}) do
        local c = ValidKey(k) and ID.Entrance(e)
        if c then store.entrances[k] = c; n = n + 1 end
    end
    for k, m in pairs(type(data) == "table" and type(data.floors) == "table" and data.floors or {}) do
        m = ValidKey(k) and Num(m, 1, 1e6)
        if m then store.floors[k] = m; n = n + 1 end
    end
    return n
end

-- Pack data (RegisterRouteData). Returns how many were added.
function ID:Register(data)
    if type(data) ~= "table" then return 0 end
    local n = ID.Merge(self.shipped, data)
    for _, line in ipairs(type(data.indoorCodes) == "table" and data.indoorCodes or {}) do
        n = n + ID.Merge(self.shipped, ID.Decode(line) or {})
    end
    return n
end

local register = E.RegisterRouteData
function E:RegisterRouteData(data)
    ID:Register(data)
    if register then return register(self, data) end
    return type(data) == "table"
end

local function Imports()
    if type(AetherGuideDB) ~= "table" then return nil end
    if type(AetherGuideDB.caveImports) ~= "table" then AetherGuideDB.caveImports = {} end
    local t = AetherGuideDB.caveImports
    t.entrances = type(t.entrances) == "table" and t.entrances or {}
    t.floors = type(t.floors) == "table" and t.floors or {}
    return t
end

-- The known value for a spot that isn't learned: an import, then a pack's.
-- kind: "entrances" or "floors".
function ID:Known(kind, key)
    if not key then return nil end
    local imp = Imports()
    return (imp and imp[kind][key]) or self.shipped[kind][key]
end

-- Learned on this account: { entrances, floors }.
local function Learned()
    local G = E.Guidance
    if not G then return {}, {} end
    return G:Learned("entrances"), G:Learned("floors")
end

local function Count(t) local n = 0; for _ in pairs(t or {}) do n = n + 1 end; return n end
local function Say(text) AetherGuide.Out(E:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

E:RegisterSlash("caves", function(rest)
    rest = tostring(rest or "")
    local word = rest:lower():match("^%s*(%S*)")
    if word == "export" then
        local ent, fl = Learned()
        local lines = ID.Encode(ent, fl)
        if #lines == 0 then Say(L["nothing learned yet: do steps inside caves and buildings first."]); return end
        Say((L["%d ways in and %d floors learned. Share these lines (anyone can add them with /ag caves import):"]):format(Count(ent), Count(fl)))
        for _, line in ipairs(lines) do AetherGuide.Out(line) end
        return
    end
    if word == "import" then
        local data = ID.Decode(rest:match("^%s*%S+%s+(.*)$"))
        local imp = Imports()
        if not data or not imp then Say(L["That line couldn't be read. It starts with AGC1."]); return end
        Say((L["%d places added."]):format(ID.Merge(imp, data)))
        return
    end
    if word == "clear" then
        if type(AetherGuideDB) == "table" then AetherGuideDB.caveImports = nil end
        Say(L["Imported places were removed."])
        return
    end
    local ent, fl = Learned()
    local imp = Imports() or { entrances = {}, floors = {} }
    Say((L["ways in and floors: %d learned, %d imported, %d from packs. /ag caves export shares yours; /ag caves import adds a shared line."])
        :format(Count(ent) + Count(fl), Count(imp.entrances) + Count(imp.floors), Count(ID.shipped.entrances) + Count(ID.shipped.floors)))
end, L["cave and building entrances and floors: what's known, export and import"])
