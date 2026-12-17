-- AetherGuide/Collections.lua
-- Mount collection planner (7.0 #7044), companion pet planner (#7045), rare
-- item tracker (#7048), collection routes (#7049) and completion forecast
-- (#7050). Everything comes from the Mounts and pets pack's guides (and the
-- Treasure pack's rare drop lists for /ag want); nothing is invented:
--   * mounts: your first and epic mount quests (race filters), class mount
--     chains, rare mount drops (luck = { itemId }), other cities' mounts
--     (repGoal; repReward and sells on newer packs);
--   * pets: what vendors sell (BUY steps), what drops (luck), what quests
--     give (rewardItems on newer packs, the "Reward:" note on older ones).
-- Whether you have one: the item in your bags or bank, the game's mount or
-- pet journal when it answers, the quest done, or a drop you got (/ag luck).
--   /ag collect                  mounts and pets: how many you have, what's next
--   /ag collect mounts | pets    every one, with what it needs
--   /ag collect goal <n|name>    add one to (or take it off) your collection goals
--   /ag collect rare             rare drops you want or chase, by zone
--   /ag collect want <n|name>    put a drop on /ag want (alerts when its rare is near)
--   /ag collect route [mounts|pets] [all]   your goals (or that kind) in the
--                                quickest order; adds them to /ag trip
--   /ag collect forecast         what's left for your goals: levels,
--                                reputation, gold, drops and travel (estimates)
-- 8.2 adds atlas, dupes, about, prep, plan, events, zones, here, adventure
-- (Completionist.lua) and looks (Wardrobe.lua) through CO.SUBS.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local CO = {}
E.Collections = CO

CO.PACK = "AetherGuide_MountsPets"
CO.MAX_GOALS = 20
CO.SPEED = 7          -- yards a second on foot, for the travel estimate
CO.SHOW = 10          -- rows per kind in chat

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end

---------------------------------------------------------------------------
-- The catalog (pure on the guides)
---------------------------------------------------------------------------
local function SideOf(g) return g.faction end

local function Point(s)
    local map, x, y = E:GetStepPoint(s)
    if map then return { map = map, x = x, y = y } end
end

-- { entries = { e }, byKey = { [key] = e } }. e = { key, kind = "mount"|"pet",
-- how = "quest"|"class"|"drop"|"reputation"|"vendor", name, itemId, items,
-- quests, guide, idx, step, level, dungeon, rep = { factionId, standing },
-- luck, detail, faction }.
function CO.Catalog(guides)
    local out, byKey = {}, {}
    local function Add(e)
        local old = byKey[e.key]
        if old then
            -- A farm guide for the same drop is the better one to open.
            if e.preferGuide then old.guide, old.idx, old.step = e.guide, e.idx, e.step end
            return old
        end
        byKey[e.key] = e
        out[#out + 1] = e
        return e
    end
    local ids = {}
    for gid, g in pairs(guides or {}) do
        if type(g) == "table" and g.pack == "mounts_pets" and type(g.steps) == "table" then ids[#ids + 1] = gid end
    end
    table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
    for _, gid in ipairs(ids) do
        local g = guides[gid]
        local id = tostring(g.id)
        local isMount, isPet = id:find("^mounts_") ~= nil, id:find("^pets_") ~= nil
        local farm = id:find("_farm_") ~= nil
        if id:find("_40$") or id:find("_60$") then
            -- Your first and epic mount: one entry, its quests per race.
            local quests = {}
            for _, s in ipairs(g.steps) do
                if s.action == "TURNIN" and s.questId and not s.optional then quests[#quests + 1] = { id = s.questId, step = s } end
            end
            Add({ key = "mount:guide:" .. id, kind = "mount", how = "quest", name = g.title, guide = g, idx = 1,
                step = g.steps[1], level = g.minLevel, quests = quests, detail = g.steps[1] and g.steps[1].note, faction = SideOf(g) })
        elseif isMount and g.steps[1] and g.steps[1].class then
            local quests = {}
            for _, s in ipairs(g.steps) do
                if s.action == "TURNIN" and s.questId then quests[#quests + 1] = { id = s.questId, step = s } end
            end
            Add({ key = "mount:guide:" .. id, kind = "mount", how = "class", name = g.title, guide = g, idx = 1,
                step = g.steps[1], level = g.minLevel, quests = quests, last = quests[#quests], detail = g.steps[1].note,
                faction = SideOf(g), class = g.steps[1].class })
        end
        if isMount or isPet then
            local kind = isMount and "mount" or "pet"
            for idx, s in ipairs(g.steps) do
                if type(s) == "table" then
                    local luck = type(s.luck) == "table" and s.luck
                    if luck and tonumber(luck.itemId) then
                        Add({ key = kind .. ":item:" .. luck.itemId, kind = kind, how = "drop", name = luck.name,
                            itemId = tonumber(luck.itemId), luck = luck, guide = g, idx = idx, step = s,
                            level = s.minLevel or g.minLevel, dungeon = s.dungeon, detail = s.note, faction = SideOf(g),
                            preferGuide = farm or nil })
                    elseif isPet and s.action == "BUY" and tonumber(s.itemId) then
                        Add({ key = "pet:item:" .. s.itemId, kind = "pet", how = "vendor",
                            name = type(s.note) == "string" and s.note:match("^Buy (.-) from ") or nil,
                            itemId = tonumber(s.itemId), guide = g, idx = idx, step = s, level = s.minLevel,
                            detail = s.note, faction = SideOf(g) })
                    elseif isPet and s.action == "TURNIN" and s.questId and (type(s.rewardItems) == "table" or (type(s.note) == "string" and s.note:find("Reward: "))) then
                        local items = type(s.rewardItems) == "table" and s.rewardItems or nil
                        local name = type(s.note) == "string" and s.note:match("Reward: (.-)%.$") or nil
                        Add({ key = items and ("pet:item:" .. items[1]) or ("pet:quest:" .. s.questId), kind = "pet", how = "quest",
                            name = name, itemId = items and tonumber(items[1]) or nil, items = items,
                            quests = { { id = s.questId, step = s } }, last = { id = s.questId, step = s },
                            guide = g, idx = idx, step = s, level = s.minLevel or g.minLevel, dungeon = s.dungeon,
                            detail = s.note, faction = SideOf(g) })
                    elseif isMount and type(s.repGoal) == "table" and not s.questId
                        and (type(s.sells) == "table" or type(s.repReward) == "table" or (type(s.note) == "string" and s.note:find("^At exalted with"))) then
                        local rr = type(s.repReward) == "table" and s.repReward or s.repGoal
                        local fid = tonumber(rr.factionId or s.repGoal.factionId)
                        Add({ key = "mount:rep:" .. tostring(fid) .. ":" .. (s.race and table.concat(s.race, ",") or ""), kind = "mount",
                            how = "reputation", rep = { factionId = fid, standing = tonumber(rr.standing) or 8 },
                            items = type(s.sells) == "table" and s.sells or nil, guide = g, idx = idx, step = s,
                            level = s.minLevel or g.minLevel, detail = s.note, faction = SideOf(g) })
                    end
                end
            end
        end
    end
    for _, e in ipairs(out) do e.preferGuide = nil end
    return { entries = out, byKey = byKey }
end

local cache
function CO:Data()
    local rev = E.registryRevision or 0
    if cache and cache.rev == rev then return cache.data end
    cache = { rev = rev, data = CO.Catalog(E:GetAllGuides()) }
    return cache.data
end

function CO:Loaded()
    local packs = E.GetPacks and E:GetPacks() or {}
    return packs.mounts_pets ~= nil
end

function CO:Ensure()
    if self:Loaded() then return true end
    if E.LoadAdaptivePack then
        local ok = E:LoadAdaptivePack(CO.PACK)
        if ok then cache = nil end
        return ok and self:Loaded()
    end
    return false
end

---------------------------------------------------------------------------
-- What fits you, and whether you have it
---------------------------------------------------------------------------
local function Side() return UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil end
local function Level() return (UnitLevel and tonumber(Plain(UnitLevel("player")))) or 1 end
local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end

local function StepFits(s)
    return type(s) == "table" and E:IsStepApplicable({ class = s.class, race = s.race, faction = s.faction })
end

-- Is it for this character (side, class, race)?
function CO.Fits(e, side)
    side = side or Side()
    if e.faction and e.faction ~= "Both" and side and e.faction ~= side then return false end
    if e.class and not StepFits({ class = e.class }) then return false end
    if e.quests and e.how == "quest" and e.kind == "mount" then
        for _, q in ipairs(e.quests) do if StepFits(q.step) then return true end end
        return false
    end
    return StepFits(e.step)
end

local function Count(id)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not (get and id) then return 0 end
    local ok, n = pcall(get, id, true)
    n = ok and tonumber(Plain(n)) or 0
    return n or 0
end
CO.Count = Count

-- The game's own journal, where it answers: true, false or nil.
local function Journal(e)
    if not e.itemId then return nil end
    if e.kind == "mount" and C_MountJournal and C_MountJournal.GetMountFromItem and C_MountJournal.GetMountInfoByID then
        local ok, owned = pcall(function()
            local mid = Plain(C_MountJournal.GetMountFromItem(e.itemId))
            if type(mid) ~= "number" then return nil end
            return Plain(select(11, C_MountJournal.GetMountInfoByID(mid)))
        end)
        if ok and type(owned) == "boolean" then return owned end
    elseif e.kind == "pet" and C_PetJournal and C_PetJournal.GetPetInfoByItemID and C_PetJournal.GetNumCollectedInfo then
        local ok, n = pcall(function()
            local species = Plain(select(13, C_PetJournal.GetPetInfoByItemID(e.itemId)))
            if type(species) ~= "number" then return nil end
            return Plain(C_PetJournal.GetNumCollectedInfo(species))
        end)
        if ok and type(n) == "number" then return n > 0 end
    end
    return nil
end

local function LuckGot(id)
    local d = type(AetherGuideCharDB) == "table" and type(AetherGuideCharDB.dropLuck) == "table" and AetherGuideCharDB.dropLuck[id]
    return type(d) == "table" and d.got ~= nil, type(d) == "table" and tonumber(d.attempts) or 0
end

-- 9.0 (9238): acquisitions you confirmed yourself (/ag collect got), per
-- character: { [key] = { at } }, at most CO.MAX_CONFIRMED. The game shows
-- only this character's bags, bank and, where it answers, its journal, so
-- a collectible held elsewhere can only be known when you say so.
CO.MAX_CONFIRMED = 200
local function Confirmed()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.collectConfirmed) ~= "table" then AetherGuideCharDB.collectConfirmed = {} end
    return AetherGuideCharDB.collectConfirmed
end
CO.Confirmed = Confirmed

-- Toggle your own confirmation: true when added, false when taken back,
-- nil when full. Pure on the map.
function CO.Confirm(map, key, at, max)
    if map[key] then map[key] = nil; return false end
    local n = 0
    for _ in pairs(map) do n = n + 1 end
    if n >= (max or CO.MAX_CONFIRMED) then return nil end
    map[key] = { at = at or 0 }
    return true
end

-- How you're known to have it: "bags" (bags or bank), "journal", "luck"
-- (a drop you noted), "quest" (its quest is done), "confirmed" (you said
-- so) or nil. have: optional stand-ins for tests.
function CO.HasHow(e, have)
    have = have or {}
    local count, done, journal = have.count or Count, have.done or Done, have.journal or Journal
    local ids = {}
    if e.itemId then ids[#ids + 1] = e.itemId end
    for _, id in ipairs(e.items or {}) do ids[#ids + 1] = id end
    for _, id in ipairs(ids) do
        if count(id) > 0 then return "bags" end
    end
    if journal(e) == true then return "journal" end
    if e.itemId and (have.luck or LuckGot)(e.itemId) then return "luck" end
    if e.how == "class" and e.last and done(e.last.id) then return "quest" end
    if e.how == "quest" then
        for _, q in ipairs(e.quests or {}) do
            if (e.kind ~= "mount" or StepFits(q.step)) and done(q.id) then return "quest" end
        end
    end
    local conf = have.confirmed or Confirmed()
    if type(conf) == "table" and conf[e.key] then return "confirmed" end
    return nil
end

-- Do you have it? true / false. have: optional stand-ins for tests.
function CO.Has(e, have)
    return CO.HasHow(e, have) ~= nil
end

local function Standing(fid)
    local r = fid and E.RepProgress and E.RepProgress.Read(fid)
    return r
end

-- What it needs that you don't have yet: { text } (empty: ready). Pure but
-- for the reads passed in. me = { level, rep = function(fid) -> r }.
function CO.Needs(e, me)
    local out = {}
    if e.level and me.level < e.level then out[#out + 1] = (L["level %d"]):format(e.level) end
    if e.rep then
        local r = me.rep(e.rep.factionId)
        local RCN = E.RepCenter and E.RepCenter.NAMES or {}
        if not r or r.standing < e.rep.standing then
            local name = (r and r.name) or (L["faction #%d"]):format(e.rep.factionId or 0)
            out[#out + 1] = (L["%s with %s"]):format(L[RCN[e.rep.standing] or "Exalted"], name)
        end
    end
    return out
end

local function Me() return { level = Level(), rep = Standing } end

-- 9.0 (9237): owning a mount isn't riding it. What the data documents
-- about riding: the first mount quest gets you riding (the Mounts and pets
-- pack's first-mount guides say so), the epic mount quest comes with epic
-- riding (the pack's own note: not confirmed in game), and the other
-- cities' vendors' notes say "you need riding skill too". Riding is known
-- when that quest is done or you've been seen riding (Travel.lua notes your
-- mounted speed); else it's unknown, never assumed.
-- me = { owned (how or nil), firstDone, epicDone, seenRiding, level }.
-- { owned, riding = "known"|"unknown", why, needs = { texts } }. Pure.
function CO.Riding(e, me)
    me = me or {}
    local out = { owned = me.owned, needs = {} }
    if me.firstDone then out.riding, out.why = "known", L["your first mount quest is done, and it teaches riding"]
    elseif me.seenRiding then out.riding, out.why = "known", L["you've been seen riding"]
    else out.riding, out.why = "unknown", L["the game hasn't shown that you can ride"] end
    local gid = type(e.guide) == "table" and tostring(e.guide.id or "") or ""
    local detail = type(e.detail) == "string" and e.detail or (type(e.step) == "table" and type(e.step.note) == "string" and e.step.note) or ""
    if gid:find("_60$") then
        if not me.epicDone then
            out.needs[#out.needs + 1] = L["epic riding: the pack says it comes with the epic mount quest at level 60 (not confirmed in game)"]
        end
    elseif gid:find("_40$") then
        if not me.firstDone then out.needs[#out.needs + 1] = L["riding: the first mount quest at level 40 teaches it"] end
    elseif detail:lower():find("riding skill", 1, true) then
        if out.riding ~= "known" then out.needs[#out.needs + 1] = L["riding skill: the pack's note says you need it"] end
    elseif e.kind == "mount" then
        out.needs[#out.needs + 1] = L["which riding it needs isn't in the data"]
    end
    return out
end

-- Your riding facts for CO.Riding.
function CO:RidingFacts(e)
    local me = { owned = CO.HasHow(e), level = Level() }
    local T = E.Travel
    local run = T and T.constants and T.constants.RUN_SPEED or 7
    me.seenRiding = T and T.Speed and (tonumber(T:Speed()) or 0) > run or false
    local side = Side()
    for _, x in ipairs(self:Data().entries) do
        local gid = type(x.guide) == "table" and tostring(x.guide.id or "") or ""
        if x.how == "quest" and x.kind == "mount" and (not x.faction or x.faction == side) then
            local fits = false
            for _, q in ipairs(x.quests or {}) do if StepFits(q.step) and Done(q.id) then fits = true end end
            if fits and gid:find("_40$") then me.firstDone = true end
            if fits and gid:find("_60$") then me.epicDone = true end
        end
    end
    return me
end

function CO.Name(e)
    if e.itemId then
        local n = E:ItemName(e.itemId)
        if type(n) == "string" and not n:find("^item #") then return n end
    end
    if e.name then return e.name end
    if e.how == "reputation" and e.rep then
        local r = Standing(e.rep.factionId)
        return (L["%s mounts"]):format((r and r.name) or (L["faction #%d"]):format(e.rep.factionId or 0))
    end
    return e.key
end

CO.HOW = { quest = L["quest"], class = L["class quests"], drop = L["drop"], reputation = L["reputation"], vendor = L["vendor"] }

-- Entries of a kind ("mount", "pet" or nil for both) for you, with have,
-- needs and a line. Have ones last.
function CO:List(kind, have)
    local me, out = Me(), {}
    for _, e in ipairs(self:Data().entries) do
        if (not kind or e.kind == kind) and CO.Fits(e) then
            local row = { e = e, have = CO.Has(e, have), needs = CO.Needs(e, me) }
            out[#out + 1] = row
        end
    end
    table.sort(out, CO.Before)
    return out
end

-- Not had first; ready before locked; then by level and name. Pure.
function CO.Before(a, b)
    if a.have ~= b.have then return not a.have end
    local ra, rb = #a.needs == 0, #b.needs == 0
    if ra ~= rb then return ra end
    local la, lb = a.e.level or 0, b.e.level or 0
    if la ~= lb then return la < lb end
    return tostring(a.e.name or a.e.key) < tostring(b.e.name or b.e.key)
end

function CO.Line(row, n)
    local e = row.e
    local parts = { CO.Name(e) .. " (" .. (CO.HOW[e.how] or e.how) .. ")" }
    if row.have then parts[#parts + 1] = L["you have it"]
    elseif #row.needs > 0 then parts[#parts + 1] = (L["needs %s"]):format(table.concat(row.needs, ", "))
    else parts[#parts + 1] = L["you can get it now"] end
    if e.dungeon and not row.have then parts[#parts + 1] = (L["in %s"]):format(e.dungeon) end
    if e.how == "drop" and not row.have and e.itemId then
        local _, tries = LuckGot(e.itemId)
        if tries and tries > 0 then parts[#parts + 1] = (L["%d attempts so far"]):format(tries) end
    end
    if CO:IsGoal(e.key) then parts[#parts + 1] = L["on your goals"] end
    return (n and (n .. ". ") or "") .. table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- Your collection goals (per character, at most 20)
---------------------------------------------------------------------------
local function Goals()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.collectGoals) ~= "table" then AetherGuideCharDB.collectGoals = {} end
    return AetherGuideCharDB.collectGoals
end
CO.Goals = Goals

function CO:IsGoal(key)
    for _, k in ipairs(Goals()) do if k == key then return true end end
    return false
end

-- Add or remove a goal: true when added, false when removed, nil when full. Pure on list.
function CO.Toggle(list, key, max)
    for i, k in ipairs(list) do
        if k == key then table.remove(list, i); return false end
    end
    if #list >= (max or CO.MAX_GOALS) then return nil end
    list[#list + 1] = key
    return true
end

-- Your goals as list rows (entries the loaded data still has).
function CO:GoalRows(have)
    local me, out = Me(), {}
    local data = self:Data()
    for _, key in ipairs(Goals()) do
        local e = data.byKey[key]
        if e then out[#out + 1] = { e = e, have = CO.Has(e, have), needs = CO.Needs(e, me) } end
    end
    return out
end

-- The entry you mean: a number from the last list shown, or a name.
CO.last = {}
function CO:Pick(arg)
    local n = tonumber(arg)
    if n then return self.last[n] and self.last[n].e or nil end
    arg = tostring(arg or ""):lower():match("^%s*(.-)%s*$")
    if arg == "" then return nil end
    local best
    for _, e in ipairs(self:Data().entries) do
        if CO.Fits(e) then
            local name = tostring(CO.Name(e)):lower()
            if name == arg then return e end
            if not best and name:find(arg, 1, true) then best = e end
        end
    end
    return best
end

---------------------------------------------------------------------------
-- Rare item tracker (#7048): drops you want or chase, by zone
---------------------------------------------------------------------------
local function ZoneName(map)
    local LM = E.Landmarks
    return (LM and LM.MapName and LM.MapName(map)) or (L["map %d"]):format(map or 0)
end

-- { { zone, items = { { id, name, rares = { names }, timer, attempts, have, wanted, goal } } } }.
function CO:RareItems(have)
    local count = (have and have.count) or Count
    local RW, R = E.RareWatch, E.Rares
    local items, order = {}, {}
    local function Item(id, name)
        id = tonumber(id)
        if not id then return nil end
        local it = items[id]
        if not it then
            it = { id = id, name = name, rares = {}, mobs = {}, zones = {}, attempts = select(2, LuckGot(id)) or 0 }
            items[id] = it
            order[#order + 1] = id
        end
        it.name = it.name or name
        return it
    end
    if RW and RW.Wanted then
        for id, name in pairs(RW:Wanted()) do
            local it = Item(id, type(name) == "string" and name or nil)
            if it then it.wanted = true end
        end
    end
    local data = self:Data()
    for _, key in ipairs(Goals()) do
        local e = data.byKey[key]
        if e and e.how == "drop" and e.itemId then
            local it = Item(e.itemId, e.name)
            it.goal = true
            it.entry = e
        end
    end
    for _, id in ipairs(order) do
        local it = items[id]
        it.have = count(id) > 0
        local entry = it.entry
        if not entry then
            for _, e in ipairs(data.entries) do if e.itemId == id and e.how == "drop" then entry = e; break end end
        end
        if entry then
            it.entry = entry
            local map = entry.step and entry.step.zoneMapId
            if map then it.zones[map] = true end
            if entry.dungeon then it.dungeon = entry.dungeon end
        end
        if RW and RW.CarriersOf then
            for npc in pairs(RW:CarriersOf(id)) do
                local en = R and R.Entry and R:Entry(npc)
                if en then
                    it.rares[#it.rares + 1] = en.name
                    for m in pairs(en.zones or {}) do it.zones[m] = true end
                    if en.timer and not it.timer then it.timer = ("%s: %s"):format(en.name, en.timer) end
                end
            end
            table.sort(it.rares)
        end
    end
    local byZone, zones = {}, {}
    for _, id in ipairs(order) do
        local it = items[id]
        local name = it.name or E:ItemName(id)
        it.name = name
        local zone
        for m in pairs(it.zones) do
            local z = ZoneName(m)
            if not zone or z < zone then zone = z end
        end
        zone = it.dungeon or zone or L["Where it drops isn't known yet"]
        if not byZone[zone] then byZone[zone] = {}; zones[#zones + 1] = zone end
        table.insert(byZone[zone], it)
    end
    table.sort(zones)
    local out = {}
    for _, z in ipairs(zones) do
        table.sort(byZone[z], function(a, b) return tostring(a.name) < tostring(b.name) end)
        out[#out + 1] = { zone = z, items = byZone[z] }
    end
    return out
end

function CO.RareLine(it)
    local parts = { it.name }
    if it.have then parts[#parts + 1] = L["you have it"] end
    if #it.rares > 0 then parts[#parts + 1] = (L["rares: %s"]):format(table.concat(it.rares, ", ", 1, math.min(3, #it.rares))) end
    if it.timer then parts[#parts + 1] = it.timer end
    if it.attempts and it.attempts > 0 then parts[#parts + 1] = (L["%d attempts so far"]):format(it.attempts) end
    local tags = {}
    if it.wanted then tags[#tags + 1] = L["wanted"] end
    if it.goal then tags[#tags + 1] = L["goal"] end
    if #tags > 0 then parts[#parts + 1] = "(" .. table.concat(tags, ", ") .. ")" end
    return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- Routes (#7049): compatible goals as one trip
---------------------------------------------------------------------------
local function World(p)
    local T = E.Travel
    return p and T and T.ToWorld and T.ToWorld(p.map, p.x, p.y) or nil
end

-- 9.0 (9239): rows to suggest, without what you're seen to have already:
-- a row you have, and a row for an item you have through another entry
-- (the same mount or pet listed twice), each left out unless again = true.
-- Returns kept rows and how many were left out. Pure on rows.
function CO.Suppress(rows, again)
    local held = {}
    for _, r in ipairs(rows or {}) do
        if r.have then
            if r.e.itemId then held[r.e.itemId] = true end
            for _, id in ipairs(r.e.items or {}) do held[tonumber(id) or 0] = true end
        end
    end
    local out, left, seen = {}, 0, {}
    for _, r in ipairs(rows or {}) do
        local dup = r.e.itemId and (held[r.e.itemId] or seen[r.e.itemId])
        if not again and (r.have or dup) then left = left + 1
        else
            out[#out + 1] = r
            if r.e.itemId then seen[r.e.itemId] = true end
        end
    end
    return out, left
end

-- Rows worth a trip now: not had, nothing missing, with a place; dungeon
-- and raid stops only with all; again = true keeps the ones you have.
-- Pure on rows.
function CO.Routable(rows, all, again)
    local out = {}
    for _, r in ipairs((CO.Suppress(rows, again))) do
        if (again or not r.have) and #r.needs == 0 and (all or not r.e.dungeon) and r.e.step then out[#out + 1] = r end
    end
    return out
end

-- The stops in the quickest order from you: those on your continent first
-- (compatible), the rest after. { stops }, { seconds, far, left }.
function CO:Route(rows, me)
    me = me or (E.Travel and E.Travel.PlayerWorld and E.Travel:PlayerWorld())
    local stops, seen = {}, {}
    for _, r in ipairs(rows) do
        local p = Point(r.e.step)
        local key = p and ("%d:%.0f:%.0f"):format(p.map, p.x * 200, p.y * 200)
        if p and not seen[key] then
            seen[key] = true
            stops[#stops + 1] = { name = CO.Name(r.e), map = p.map, x = p.x, y = p.y, w = World(p), e = r.e }
        elseif p then
            for _, s in ipairs(stops) do
                if ("%d:%.0f:%.0f"):format(s.map, s.x * 200, s.y * 200) == key then s.name = s.name .. ", " .. CO.Name(r.e); break end
            end
        end
    end
    local near, far = {}, {}
    for _, s in ipairs(stops) do
        if me and s.w and s.w.cont == me.cont then near[#near + 1] = s else far[#far + 1] = s end
    end
    local pts = { [0] = me }
    for i, s in ipairs(near) do pts[i] = s.w end
    local function cost(i, j)
        local a, b = pts[i], pts[j]
        if not (a and b) then return 1e6 end
        return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) / CO.SPEED
    end
    local IT = E.Itinerary
    local order = {}
    if IT and IT.Order and #near > 0 then order = IT.Order(#near, cost) else for i = 1, #near do order[i] = i end end
    local out, prev, total = {}, 0, 0
    for _, i in ipairs(order) do
        local sec = cost(prev, i)
        if sec < 1e6 then total = total + sec; near[i].seconds = sec end
        out[#out + 1] = near[i]
        prev = i
    end
    for _, s in ipairs(far) do out[#out + 1] = s end
    local max = IT and IT.MAX or 12
    local left = 0
    while #out > max do out[#out] = nil; left = left + 1 end
    return out, { seconds = total, far = #far, left = left }
end

local function FormatTime(s)
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(s) end
    return ("%dm"):format(math.max(1, math.floor(s / 60 + 0.5)))
end

function CO:RouteLines(route, sum)
    local out = {}
    for k, s in ipairs(route) do
        local line = ("%d. %s, %s"):format(k, s.name, ZoneName(s.map))
        if s.seconds then line = line .. " - " .. (L["about %s on foot"]):format(FormatTime(s.seconds)) end
        out[#out + 1] = line
    end
    local tail = {}
    if sum.seconds > 0 then tail[#tail + 1] = (L["about %s on foot, straight lines (the trip times flights and boats)"]):format(FormatTime(sum.seconds)) end
    if sum.far > 0 then tail[#tail + 1] = (L["%d on another continent, last"]):format(sum.far) end
    if sum.left > 0 then tail[#tail + 1] = (L["%d more after these"]):format(sum.left) end
    if #tail > 0 then out[#out + 1] = table.concat(tail, "; ") .. "." end
    return out
end

function CO:ToTrip(route)
    local IT = E.Itinerary
    if not (IT and IT.AddStops) then return 0 end
    local list = {}
    for _, s in ipairs(route) do list[#list + 1] = { name = s.name, map = s.map, x = s.x, y = s.y } end
    return IT:AddStops(list)
end

---------------------------------------------------------------------------
-- Forecast (#7050): what's left, as estimates
---------------------------------------------------------------------------
-- { left, levels, rep = { [fid] = { points, name, standing } }, buy, priced,
--   gold, drops, attempts, quests, seconds, far }. me/have/price: stand-ins
-- for tests (price(id) -> copper or nil). Pure on its inputs.
function CO.Forecast(rows, me, have, price, route)
    local f = { left = 0, levels = 0, rep = {}, buy = 0, priced = 0, gold = 0, drops = 0, attempts = 0, quests = 0,
        dungeons = 0 }
    local done = (have and have.done) or Done
    for _, r in ipairs(rows) do
        if not r.have then
            local e = r.e
            f.left = f.left + 1
            if e.level and me.level < e.level then f.levels = math.max(f.levels, e.level - me.level) end
            if e.rep then
                local rr = me.rep(e.rep.factionId)
                local RCt = E.RepCenter
                local pts = rr and RCt and RCt.Left(rr, e.rep.standing)
                local cur = f.rep[e.rep.factionId]
                if not cur then
                    f.rep[e.rep.factionId] = { points = pts, name = rr and rr.name, standing = e.rep.standing }
                end
            end
            if e.how == "vendor" and e.itemId then
                f.buy = f.buy + 1
                local p = price and price(e.itemId)
                if p then f.priced = f.priced + 1; f.gold = f.gold + p end
            elseif e.how == "drop" then
                f.drops = f.drops + 1
                if e.itemId then f.attempts = f.attempts + (select(2, ((have and have.luck) or LuckGot)(e.itemId)) or 0) end
            elseif e.how == "quest" or e.how == "class" then
                for _, q in ipairs(e.quests or {}) do
                    if (e.kind ~= "mount" or e.how == "class" or StepFits(q.step)) and not done(q.id) then f.quests = f.quests + 1 end
                end
            end
            if e.dungeon then f.dungeons = f.dungeons + 1 end
        end
    end
    if route then f.seconds, f.far = route.seconds, route.far end
    return f
end

local function Money(c)
    if E.Workshop and E.Workshop.Money then return E.Workshop.Money(c) end
    return ("%dg"):format(math.floor(c / 10000))
end

function CO.ForecastLines(f)
    local out = {}
    if f.left == 0 then return { L["Nothing left: you have them all."] } end
    out[#out + 1] = (L["%d left to collect. Estimates from the data and your own play:"]):format(f.left)
    if f.levels > 0 then out[#out + 1] = (L["Levels: %d more for the highest one."]):format(f.levels) end
    for _, r in pairs(f.rep) do
        local name = r.name or L["a faction you haven't met"]
        local RCt = E.RepCenter
        local standing = RCt and RCt.NAMES[r.standing] or "Exalted"
        if r.points and r.points > 0 then
            out[#out + 1] = (L["Reputation: %d with %s to %s (/ag reps route %s)."]):format(r.points, name, L[standing], name)
        elseif not r.points then
            out[#out + 1] = (L["Reputation: %s with %s."]):format(L[standing], name)
        end
    end
    if f.quests > 0 then out[#out + 1] = (L["Quests: %d turn-ins left."]):format(f.quests) end
    if f.buy > 0 then
        if f.priced > 0 then
            out[#out + 1] = (L["Buying: %d items, about %s for the %d with a price you've seen."]):format(f.buy, Money(f.gold), f.priced)
        else
            out[#out + 1] = (L["Buying: %d items; no price seen yet (visit the vendor or the auction house)."]):format(f.buy)
        end
    end
    if f.drops > 0 then
        out[#out + 1] = (L["Drops: %d, %d attempts so far. The data has no drop chances, so how long they take isn't said."]):format(f.drops, f.attempts)
    end
    if f.dungeons > 0 then out[#out + 1] = (L["%d need a dungeon or raid run."]):format(f.dungeons) end
    if f.seconds and f.seconds > 0 then
        out[#out + 1] = (L["Travel: about %s on foot between the ones you can do now (straight lines)."]):format(FormatTime(f.seconds))
    end
    if f.far and f.far > 0 then out[#out + 1] = (L["%d on another continent."]):format(f.far) end
    return out
end

local function PriceOf(id)
    local WS = E.Workshop
    if WS and WS.Price then
        local ok, p = pcall(WS.Price, id)
        if ok and type(p) == "number" then return p end
    end
    return nil
end

function CO:ForecastFor(rows)
    local _, sum = self:Route(CO.Routable(rows))
    return CO.Forecast(rows, Me(), nil, PriceOf, sum)
end

---------------------------------------------------------------------------
-- Pages, the command and the shared layers
---------------------------------------------------------------------------
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end

local function GoTo(e)
    local A = E.Adaptive
    if A and A.Interrupt and e.guide and e.idx then
        local ok = pcall(A.Interrupt, A, e.guide, e.idx)
        if ok then return true end
    end
    return e.guide and E:SelectGuide(e.guide.id)
end

local function Tip(row)
    local e = row.e
    local lines = {}
    if e.detail then lines[#lines + 1] = e.detail end
    if #row.needs > 0 then lines[#lines + 1] = (L["Needs %s."]):format(table.concat(row.needs, ", ")) end
    lines[#lines + 1] = L["Click to add it to your goals or take it off."]
    return table.concat(lines, "\n")
end

local function KindRows(kind, rows, open, page)
    if not CO:Ensure() then Row(rows, L["This needs the Mounts and pets pack."]); return end
    local list = CO:List(kind)
    local have = 0
    for _, r in ipairs(list) do if r.have then have = have + 1 end end
    Row(rows, (L["You have %d of %d for your character."]):format(have, #list))
    for _, r in ipairs(list) do
        local x = r
        Row(rows, CO.Line(x), function()
            CO.Toggle(Goals(), x.e.key)
            open(page)
        end, Tip(x))
    end
end

E.ActivityPages = E.ActivityPages or {}
E.ActivityPages.collect = function(_, rows, open)
    if not CO:Ensure() then Row(rows, L["This needs the Mounts and pets pack."]); return end
    for _, kind in ipairs({ "mount", "pet" }) do
        local list = CO:List(kind)
        local have = 0
        for _, r in ipairs(list) do if r.have then have = have + 1 end end
        local label = kind == "mount" and L["Mounts: you have %d of %d"] or L["Companion pets: you have %d of %d"]
        Row(rows, label:format(have, #list), function() open(kind == "mount" and "collectmounts" or "collectpets") end)
    end
    Row(rows, (L["Your collection goals: %d"]):format(#Goals()), function() open("collectgoals") end)
    Row(rows, L["Rare drops you want or chase"], function() open("collectrare") end)
end
E.ActivityPages.collectmounts = function(page, rows, open)
    Row(rows, L["‹ Collections"], function() open("collect") end)
    KindRows("mount", rows, open, page)
end
E.ActivityPages.collectpets = function(page, rows, open)
    Row(rows, L["‹ Collections"], function() open("collect") end)
    KindRows("pet", rows, open, page)
end
E.ActivityPages.collectgoals = function(page, rows, open)
    Row(rows, L["‹ Collections"], function() open("collect") end)
    if not CO:Ensure() then Row(rows, L["This needs the Mounts and pets pack."]); return end
    local list = CO:GoalRows()
    if #list == 0 then Row(rows, L["No goals yet. Click a mount or pet to add it."]); return end
    for _, r in ipairs(list) do
        local x = r
        Row(rows, CO.Line(x), function() GoTo(x.e) end, L["Click to go there with its guide."])
    end
    for _, line in ipairs(CO.ForecastLines(CO:ForecastFor(list))) do Row(rows, line) end
    local route, sum = CO:Route(CO.Routable(list))
    if #route > 0 then
        Row(rows, (L["Put the %d you can get now on your trip (/ag trip)"]):format(#route), function()
            Say((L["%d stops added to your trip. /ag trip go starts it."]):format(CO:ToTrip(route)))
        end, table.concat(CO:RouteLines(route, sum), "\n"))
    end
end
E.ActivityPages.collectrare = function(_, rows, open)
    Row(rows, L["‹ Collections"], function() open("collect") end)
    local groups = CO:RareItems()
    if #groups == 0 then Row(rows, L["No rare drops on your list. /ag want <item> or /ag collect want <n> adds one."]); return end
    for _, g in ipairs(groups) do
        Row(rows, g.zone)
        for _, it in ipairs(g.items) do Row(rows, "   " .. CO.RareLine(it)) end
    end
end

local function Open(page)
    local A = E.Adaptive
    if A and A.Open and E.Panels then return pcall(A.Open, A, page) end
    return false
end

local function PrintList(list, head)
    Say(head)
    CO.last = {}
    for i, r in ipairs(list) do
        CO.last[i] = r
        if i <= CO.SHOW * 3 then AetherGuide.Out("  " .. CO.Line(r, i)) end
    end
    AetherGuide.Out("  " .. L["/ag collect goal <n> adds one to your goals."])
end

function CO:Slash(rest)
    rest = tostring(rest or "")
    local word, arg = rest:match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    -- 8.2: more words from Completionist.lua and Wardrobe.lua.
    local sub = CO.SUBS and CO.SUBS[word]
    if sub then return sub(arg or "", rest) end
    if word == "rare" then
        if Open("collectrare") then return end
        local groups = CO:RareItems()
        if #groups == 0 then return Say(L["No rare drops on your list. /ag want <item> or /ag collect want <n> adds one."]) end
        Say(L["Rare drops you want or chase, by zone:"])
        for _, g in ipairs(groups) do
            AetherGuide.Out("  " .. g.zone)
            for _, it in ipairs(g.items) do AetherGuide.Out("    " .. CO.RareLine(it)) end
        end
        return
    end
    if not CO:Ensure() then return Say(L["This needs the Mounts and pets pack."]) end
    if word == "mounts" or word == "mount" or word == "pets" or word == "pet" then
        local kind = word:find("^mount") and "mount" or "pet"
        return PrintList(CO:List(kind), kind == "mount" and L["Mounts, the ones you can get first:"] or L["Companion pets, the ones you can get first:"])
    elseif word == "goal" or word == "goals" then
        if arg == "" then
            local list = CO:GoalRows()
            if #list == 0 then return Say(L["No goals yet. Try /ag collect mounts, then /ag collect goal <n>."]) end
            return PrintList(list, L["Your collection goals:"])
        end
        local e = CO:Pick(arg)
        if not e then return Say(L["Which one? /ag collect mounts or /ag collect pets lists them with numbers."]) end
        local added = CO.Toggle(Goals(), e.key)
        if added == nil then return Say(L["That's 20 goals already: take one off first."]) end
        return Say((added and L["Added to your collection goals: %s."] or L["Taken off your collection goals: %s."]):format(CO.Name(e)))
    elseif word == "want" then
        local e = CO:Pick(arg)
        local RW = E.RareWatch
        if not (e and e.itemId and RW and RW.Toggle) then return Say(L["Which drop? /ag collect mounts or /ag collect pets lists them with numbers."]) end
        local on = RW:Toggle(e.itemId, CO.Name(e))
        return Say((on and L["%s is on your wanted list."] or L["%s is no longer on your wanted list."]):format(CO.Name(e)))
    elseif word == "route" then
        local all = arg:lower():find("all") ~= nil
        local again = arg:lower():find("again") ~= nil
        local kind = arg:lower():find("mount") and "mount" or (arg:lower():find("pet") and "pet") or nil
        local rows = kind and CO:List(kind) or CO:GoalRows()
        if not kind and #rows == 0 then rows = CO:List(nil) end
        local _, left = CO.Suppress(rows, again)
        local route, sum = CO:Route(CO.Routable(rows, all, again))
        if #route == 0 then return Say(L["Nothing you can get now has a place on the map. /ag collect forecast says what's missing."]) end
        Say(L["Collection route, the quickest order from here:"])
        for _, l in ipairs(CO:RouteLines(route, sum)) do AetherGuide.Out("  " .. l) end
        if left > 0 then AetherGuide.Out("  " .. (L["%d you have already are left out (/ag collect route again takes them too)."]):format(left)) end
        return Say((L["%d stops added to your trip. /ag trip go starts it."]):format(CO:ToTrip(route)))
    elseif word == "forecast" then
        local rows = CO:GoalRows()
        local head = L["Your collection goals:"]
        if #rows == 0 then rows = CO:List(nil); head = L["Every mount and pet for your character:"] end
        Say(head)
        for _, l in ipairs(CO.ForecastLines(CO:ForecastFor(rows))) do AetherGuide.Out("  " .. l) end
        return
    end
    if Open("collect") then return end
    for _, kind in ipairs({ "mount", "pet" }) do
        local list = CO:List(kind)
        local have = 0
        for _, r in ipairs(list) do if r.have then have = have + 1 end end
        Say(((kind == "mount" and L["Mounts: you have %d of %d"]) or L["Companion pets: you have %d of %d"]):format(have, #list))
        local nextOne = list[1]
        if nextOne and not nextOne.have then AetherGuide.Out("  " .. CO.Line(nextOne)) end
    end
end

E:RegisterSlash("collect", function(rest) CO:Slash(rest) end,
    L["mounts and pets: what you have, what they need, goals, routes and a forecast (/ag collect mounts, pets, rare, route, forecast)"])

if E.RegisterOpportunitySource then
    -- Your collection goals you can get now, nearest first; without goals,
    -- a pet or mount a vendor sells near you.
    E:RegisterOpportunitySource("collections", function()
        if not CO:Loaded() then return {} end
        local rows = CO.Routable(CO:GoalRows())
        local fromGoals = #rows > 0
        if not fromGoals then
            for _, r in ipairs(CO.Routable(CO:List(nil))) do
                if r.e.how == "vendor" or r.e.how == "reputation" then rows[#rows + 1] = r end
            end
        end
        local route = CO:Route(rows)
        local out = {}
        for i, s in ipairs(route) do
            if i > 3 then break end
            local e = s.e
            out[#out + 1] = { id = "collect:" .. e.key, kind = "collection", title = (L["Collect %s"]):format(CO.Name(e)),
                why = fromGoals and L["On your collection goals."] or L["Sold near you."],
                minutes = s.seconds and math.max(5, math.floor(s.seconds / 60 + 5)) or 30,
                difficulty = e.how == "drop" and 2 or 1, reward = e.kind == "mount" and 0.7 or 0.4,
                relevance = fromGoals and 0.9 or 0.3, verified = e.how ~= "drop",
                command = "/ag collect route" }
        end
        return out
    end)
end

if E.RegisterKnowledgeProvider then
    for _, kind in ipairs({ "mount", "pet" }) do
        local k = kind
        E:RegisterKnowledgeProvider(k, {
            search = function(query, limit)
                local out = {}
                if not CO:Loaded() then return out end
                for _, e in ipairs(CO:Data().entries) do
                    if e.kind == k and CO.Fits(e) then
                        local name = tostring(CO.Name(e))
                        if name:lower():find(query, 1, true) then
                            out[#out + 1] = { id = e.key, title = name, detail = CO.HOW[e.how] or e.how,
                                command = k == "mount" and "/ag collect mounts" or "/ag collect pets" }
                            if #out >= (limit or 20) then break end
                        end
                    end
                end
                return out
            end,
            inspect = function(key)
                local e = CO:Data().byKey[key]
                if not e then return nil end
                local row = { e = e, have = CO.Has(e), needs = CO.Needs(e, Me()) }
                local lines = { CO.Line(row) }
                if e.detail then lines[#lines + 1] = e.detail end
                if e.guide then lines[#lines + 1] = (L["Guide: %s"]):format(e.guide.title) end
                return lines
            end,
        })
    end
end

-- The dashboard's home: your collection goals still to get.
local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "collections", order = 73, head = L["Collection goals"], items = function()
        local out = {}
        if not CO:Loaded() then return out end
        for _, r in ipairs(CO:GoalRows()) do
            if #out >= 4 then break end
            if not r.have then
                local x = r
                out[#out + 1] = { text = CO.Name(x.e), icon = x.e.kind == "mount" and "Interface\\Icons\\Ability_Mount_RidingHorse" or "Interface\\Icons\\INV_Box_PetCarrier_01",
                    tip = function()
                        local lines = { CO.Line(x) }
                        if x.e.detail then lines[#lines + 1] = x.e.detail end
                        lines[#lines + 1] = L["Click to go there with its guide."]
                        return CO.Name(x.e), lines
                    end,
                    click = function() GoTo(x.e) end }
            end
        end
        return out
    end })
end

-- A row on the activity center's home.
E.ActivityHomeRows = E.ActivityHomeRows or {}
table.insert(E.ActivityHomeRows, function(rows, open)
    rows[#rows + 1] = { text = L["Collections: mounts, pets and rare drops"], onClick = function() open("collect") end }
end)
