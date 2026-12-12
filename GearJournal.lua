-- AetherGuide/GearJournal.lua
-- Equipment collection journal (7.0 #7046), built on the loot wishlist
-- (DungeonGear.lua) and your item goals (/ag goals item):
--   * Wanted: your wishlist drops and item goals, and whether you have them
--     (bags, bank or worn) or where they drop.
--   * Got: with the "Equipment journal" setting on (off until you turn it
--     on), equipment you loot is noted: every wishlist item, and other gear of
--     rare quality or better. Kept per character, the newest 200; clear it
--     with /ag wishlist journal clear. You can add one by hand too.
--   /ag wishlist journal              the journal
--   /ag wishlist journal add <item>   note an item you got
--   /ag wishlist journal clear        forget what was noted
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GJ = {}
E.GearJournal = GJ

GJ.MAX = 200
GJ.MIN_QUALITY = 3      -- rare
GJ.SAME = 5             -- seconds: the same item again this soon is the same loot

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Now() return (time and time()) or 0 end

E:RegisterSetting({ key = "gearJournal", section = "gear", default = false,
    label = L["Equipment journal"],
    tooltip = L["Note the equipment you loot: wishlist items and gear of rare quality or better. Kept per character, the newest 200 (/ag wishlist journal)."] })

local function Log()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.gearJournalLog) ~= "table" then AetherGuideCharDB.gearJournalLog = {} end
    return AetherGuideCharDB.gearJournalLog
end
GJ.Log = Log

-- Note an item: { id, at, how = "wishlist"|"loot"|"hand", zone }. The newest
-- last, the oldest dropped past max; the same item within GJ.SAME seconds
-- is one entry. Pure on the list. Returns true when noted.
function GJ.Add(list, id, how, at, zone, max)
    id = tonumber(id)
    if not id then return false end
    local last = list[#list]
    if last and last.id == id and math.abs((at or 0) - (last.at or 0)) <= GJ.SAME then
        if how == "wishlist" then last.how = how end
        return false
    end
    list[#list + 1] = { id = id, at = at, how = how, zone = zone }
    while #list > (max or GJ.MAX) do table.remove(list, 1) end
    return true
end

-- Is this loot for the journal? Wishlist items always; else equipment of
-- the quality or better. info = { quality, equipLoc }. Pure.
function GJ.Worth(info, wished)
    if wished then return true end
    if type(info) ~= "table" then return false end
    local loc = info.equipLoc
    if type(loc) ~= "string" or loc == "" or loc == "INVTYPE_BAG" or loc == "INVTYPE_AMMO" or loc == "INVTYPE_QUIVER" then return false end
    return (tonumber(info.quality) or 0) >= GJ.MIN_QUALITY
end

local function Info(id)
    if not GetItemInfo then return nil end
    local ok, _, _, quality, _, _, _, _, _, equipLoc = pcall(GetItemInfo, id)
    if not ok then return nil end
    return { quality = Plain(quality), equipLoc = Plain(equipLoc) }
end

local function ZoneHere()
    local name = GetRealZoneText and Plain(GetRealZoneText())
    return type(name) == "string" and name ~= "" and name or nil
end

-- Wishlist items being taken off right now (DungeonGear removes them as it sees the loot).
GJ.justWished = {}
local DG = E.DungeonGear
if DG and DG.Looted then
    local base = DG.Looted
    function DG:Looted(link)
        local id = DG.ItemId and DG.ItemId(link)
        if id and DG.Wishes and DG.Wishes()[id] then GJ.justWished[id] = Now() end
        return base(self, link)
    end
end

local function Wished(id)
    if DG and DG.Wishes and DG.Wishes()[id] then return true end
    local t = GJ.justWished[id]
    return t ~= nil and Now() - t <= GJ.SAME
end

function GJ:Looted(id)
    if not E:GetSetting("gearJournal") then return false end
    local wished = Wished(id)
    if not GJ.Worth(Info(id), wished) then return false end
    return GJ.Add(Log(), id, wished and "wishlist" or "loot", Now(), ZoneHere())
end

E:OnGameEvent("CHAT_MSG_LOOT", "GearJournal", function(_, msg)
    if not E:GetSetting("gearJournal") then return end
    local RP = E.RouteProfit
    local id = RP and RP.ParseLoot and RP.ParseLoot(Plain(msg))
    if id then
        -- After DungeonGear has had its look at the same line.
        if C_Timer and C_Timer.After then C_Timer.After(0, E:Guard("gear journal", function() GJ:Looted(id) end))
        else GJ:Looted(id) end
    end
end)

---------------------------------------------------------------------------
-- What you want
---------------------------------------------------------------------------
local function Count(id)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    local n = get and tonumber(Plain(get(id, true))) or 0
    if (n or 0) == 0 and IsEquippedItem then
        local ok, worn = pcall(IsEquippedItem, id)
        if ok and Plain(worn) then return 1 end
    end
    return n or 0
end

-- { { id, from = "wishlist"|"goal", have, where } }, not-had first. count: stand-in for tests.
function GJ.Wanted(wishes, goals, count, where)
    local out, seen = {}, {}
    count = count or Count
    for id, w in pairs(wishes or {}) do
        id = tonumber(id)
        if id and not seen[id] then
            seen[id] = true
            out[#out + 1] = { id = id, from = "wishlist", have = count(id) > 0, where = where and where(id, w) or nil }
        end
    end
    for _, g in ipairs(goals or {}) do
        local id = type(g) == "table" and g.kind == "item" and tonumber(g.what)
        if id and not seen[id] then
            seen[id] = true
            out[#out + 1] = { id = id, from = "goal", have = count(id) > 0, where = where and where(id) or nil }
        end
    end
    table.sort(out, function(a, b)
        if a.have ~= b.have then return not a.have end
        return a.id < b.id
    end)
    return out
end

local function WhereFrom(id, w)
    local DD = E.DungeonData
    if not DD then return nil end
    if type(w) == "table" and w.iid and DD.SourceText then
        local ok, t = pcall(DD.SourceText, DD, { w.iid, w.npc })
        if ok then return t end
    end
    local src = DD.Sources and DD:Sources(id)[1]
    if src and DD.SourceText then
        local ok, t = pcall(DD.SourceText, DD, src)
        if ok then return t end
    end
    return nil
end

function GJ:WantedRows()
    local wishes = DG and DG.Wishes and DG.Wishes() or {}
    local goals = E.Goals and E.Goals.List and E.Goals.List() or {}
    return GJ.Wanted(wishes, goals, nil, WhereFrom)
end

local function Date(at)
    if date and at then return date("%Y-%m-%d", at) end
    return "?"
end

function GJ.WantedLine(r)
    local parts = { E:ItemName(r.id) }
    if r.have then parts[#parts + 1] = L["you have it"] elseif r.where then parts[#parts + 1] = r.where end
    parts[#parts + 1] = r.from == "goal" and L["item goal"] or L["wishlist"]
    return table.concat(parts, ", ")
end

function GJ.GotLine(e)
    local text = ("%s, %s"):format(E:ItemName(e.id), Date(e.at))
    if e.zone then text = text .. ", " .. e.zone end
    if e.how == "wishlist" then text = text .. " " .. L["(from your wishlist)"] end
    return text
end

---------------------------------------------------------------------------
-- The page and the command
---------------------------------------------------------------------------
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end

E.ActivityPages = E.ActivityPages or {}
E.ActivityPages.gearjournal = function(_, rows)
    local wanted = GJ:WantedRows()
    Row(rows, (L["Wanted: %d"]):format(#wanted), nil, L["Your loot wishlist (/ag wishlist) and item goals (/ag goals item)."])
    for _, r in ipairs(wanted) do Row(rows, "   " .. GJ.WantedLine(r)) end
    local log = Log()
    Row(rows, (L["Got: %d"]):format(#log), nil, L["Noted while the Equipment journal setting is on."])
    if not E:GetSetting("gearJournal") then Row(rows, "   " .. L["The Equipment journal setting is off: turn it on to note what you loot."]) end
    for i = #log, math.max(1, #log - 40), -1 do Row(rows, "   " .. GJ.GotLine(log[i])) end
end

function GJ:Slash(rest)
    rest = tostring(rest or "")
    local word, arg = rest:match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    if word == "clear" then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.gearJournalLog = {} end
        return Say(L["Your equipment journal is cleared."])
    elseif word == "add" then
        local id = E.ItemIdOf and E.ItemIdOf(arg) or tonumber(arg)
        if not id then return Say(L["Which item? Shift-click it or give its ID: /ag wishlist journal add <item>."]) end
        GJ.Add(Log(), id, "hand", Now(), ZoneHere())
        return Say((L["Noted in your equipment journal: %s."]):format(E:ItemName(id)))
    end
    local A = E.Adaptive
    if A and A.Open and E.Panels and pcall(A.Open, A, "gearjournal") then return end
    local wanted = GJ:WantedRows()
    Say((L["Wanted: %d"]):format(#wanted))
    for i, r in ipairs(wanted) do if i <= 15 then AetherGuide.Out("  " .. GJ.WantedLine(r)) end end
    local log = Log()
    Say((L["Got: %d"]):format(#log))
    if not E:GetSetting("gearJournal") then AetherGuide.Out("  " .. L["The Equipment journal setting is off: turn it on to note what you loot."]) end
    for i = #log, math.max(1, #log - 14), -1 do AetherGuide.Out("  " .. GJ.GotLine(log[i])) end
end

if E.RegisterKnowledgeProvider then
    E:RegisterKnowledgeProvider("equipment", {
        search = function(query, limit)
            local out, seen = {}, {}
            local function Try(id, detail)
                if seen[id] then return end
                seen[id] = true
                local name = E:ItemName(id)
                if name:lower():find(query, 1, true) then
                    out[#out + 1] = { id = id, title = name, detail = detail, command = "/ag wishlist journal" }
                end
            end
            for _, r in ipairs(GJ:WantedRows()) do
                if #out >= (limit or 20) then break end
                Try(r.id, r.from == "goal" and L["item goal"] or L["wishlist"])
            end
            local log = Log()
            for i = #log, 1, -1 do
                if #out >= (limit or 20) then break end
                Try(log[i].id, L["in your equipment journal"])
            end
            return out
        end,
    })
end

-- A row on the activity center's home.
E.ActivityHomeRows = E.ActivityHomeRows or {}
table.insert(E.ActivityHomeRows, function(rows, open)
    rows[#rows + 1] = { text = L["Equipment journal: wanted and got"], onClick = function() open("gearjournal") end }
end)
