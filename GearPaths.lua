-- AetherGuide/GearPaths.lua
-- 7.0 phase 04, equipment:
--
--   * Equipment acquisition graph (7032): /ag character gear <item>, every
--     way to the item the add-on knows, each with what it needs: dungeon and
--     raid drops (the Dungeons and classes and Endgame packs), the pre-raid
--     list (with its reputation), quest rewards (the reward reference: a
--     listed reward, not confirmed), recipes that make it (the Professions
--     pack, with where the recipe comes from), vendors you saw sell it and
--     auction prices from your own scans. Checked data and estimates are
--     marked apart; nothing is guessed.
--   * Equipment set planner (7036): named gear sets of your own,
--     /ag character set ..., filled by hand, from your loot wishlist, the
--     pre-raid plan or what you wear now. Each set shows what you have and
--     the best way to each missing piece, and "goals" turns the missing
--     pieces into item goals (/ag goals).
--   * Resistance equipment planner (7037): /ag character resist, the
--     encounters whose tactics in the add-on's walkthroughs name a
--     resistance, your resistance to each school now, and the items in the
--     add-on's data whose stats (from the game) carry it, with their paths.
--     Only encounters the data documents are listed.
-- The "item" knowledge provider (universal search) and the "gear"
-- opportunity source (dungeons at your level with items on your lists).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GP = {}
E.GearPaths = GP

GP.MAX_SETS = 8
GP.MAX_ITEMS = 20
GP.RESIST_ITEMS = 6      -- items listed per school
GP.AHEAD = 5             -- levels ahead an item may need for the resistance list
GP.BEHIND = 15           -- and how far under your level it may be
GP.REQUEST = 300         -- items asked from the server at most per look

local function P(v) return E.Plain(v) end
local function Level() return math.max(tonumber(P(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0) end
local function ClassFile() local c = UnitClass and select(2, UnitClass("player")); return P(c) end
local function Faction() return UnitFactionGroup and P(UnitFactionGroup("player")) or nil end
local function CH() return E.CharacterHub end
local function Money(c)
    local G = E.Guidance
    return G and G.Money and G.Money(c) or tostring(c)
end

local function ItemId(text)
    if type(text) == "number" then return text end
    if type(text) ~= "string" then return nil end
    return tonumber(text:match("item:(%d+)")) or tonumber(text:match("^%s*(%d+)%s*$"))
end
GP.ItemId = ItemId

local function Name(id) return E:ItemName(id) end

local function EquipLoc(id)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not get then return nil end
    local ok, _, _, _, loc = pcall(get, id)
    return ok and P(loc) or nil
end

local function SlotLabel(id)
    local loc = EquipLoc(id)
    local g = loc and _G and _G[loc]
    return type(g) == "string" and g ~= "" and g or nil
end

---------------------------------------------------------------------------
-- 7032 Paths to an item
---------------------------------------------------------------------------
-- A path: { kind = "drop"|"raid"|"preraid"|"quest"|"craft"|"vendor"|"auction",
--   text, needs = { "..." }, verified, lo (level), done, rank }, plus what it
--   came from for the equipment lab (GearLab.lua): iid, npc, hi (drop), guide,
--   boss (raid), rep (preraid), q (quest), spell, recipe, skill (craft),
--   vendor (vendor), price, age (auction).

-- Quest ids that list an item as a reward: built once from the reference.
local rewardIndexOf, rewardIndexFor
function GP.RewardQuests(index, id)
    if index ~= rewardIndexFor then
        rewardIndexOf, rewardIndexFor = {}, index
        for q, ids in pairs(index or {}) do
            for _, i in ipairs(type(ids) == "table" and ids or {}) do
                local list = rewardIndexOf[i]
                if not list then list = {}; rewardIndexOf[i] = list end
                list[#list + 1] = q
            end
        end
        for _, list in pairs(rewardIndexOf) do table.sort(list) end
    end
    return rewardIndexOf[id] or {}
end

-- Recipes that make an item: { { spell, recipe } }. Pure on data.
function GP.Recipes(data, id)
    local out = {}
    for spell, r in pairs(data and data.recipes or {}) do
        if type(r) == "table" and r.makes == id then out[#out + 1] = { spell = spell, recipe = r } end
    end
    table.sort(out, function(a, b) return (a.recipe.from or 0) < (b.recipe.from or 0) end)
    return out
end

-- Raid and dungeon walkthrough bosses that list the item: { { guide, boss } }.
function GP.GuideDrops(guides, id)
    local out = {}
    for _, g in pairs(guides or {}) do
        if g.kind == "walkthrough" then
            for _, b in ipairs(g.bosses or {}) do
                for _, i in ipairs(type(b.loot) == "table" and b.loot or {}) do
                    if i == id then out[#out + 1] = { guide = g, boss = b }; break end
                end
            end
        end
    end
    table.sort(out, function(a, b) return tostring(a.guide.id) < tostring(b.guide.id) end)
    return out
end

-- Easiest first: what you can do at your level, then checked before estimates.
local ORDER = { drop = 1, raid = 3, craft = 2, quest = 2, preraid = 3, vendor = 2, auction = 4 }
function GP.Rank(paths, level)
    for _, p in ipairs(paths) do
        local r = ORDER[p.kind] or 5
        if p.lo and p.lo > (level or 60) then r = r + 3 end
        if p.done then r = r + 6 end
        if p.verified == false then r = r + 0.5 end
        p.rank = r
    end
    table.sort(paths, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return tostring(a.text) < tostring(b.text)
    end)
    return paths
end

local STANDINGS = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

-- Every known path to an item. load: may load packs (an explicit command, out of combat).
GP.cache = {}
GP.CACHE_FOR = 30   -- seconds a lookup is kept (tooltips, search, the Director)

function GP:Paths(id, load)
    id = tonumber(id)
    if not id then return {} end
    local now = P(GetTime and GetTime()) or 0
    local c = self.cache[id]
    if not load and c and now - c.at < GP.CACHE_FOR and c.rev == E.registryRevision then return c.paths end
    local paths = self:FindPaths(id, load)
    self.cache[id] = { at = now, paths = paths, rev = E.registryRevision }
    local n = 0
    for _ in pairs(self.cache) do n = n + 1 end
    if n > 200 then self.cache = { [id] = self.cache[id] } end
    return paths
end

function GP:FindPaths(id, load)
    local out = {}
    local combat = InCombatLockdown and InCombatLockdown()
    load = load and not combat
    local level = Level()
    local DD = E.DungeonData
    if DD then
        if load then pcall(DD.Extras, DD, true) end
        local guides = DD:Walkthroughs()
        for _, src in ipairs(DD:Sources(id)) do
            local g = guides[src[1]]
            local lo, hi = g and tonumber(g.minLevel), g and tonumber(g.maxLevel)
            local needs = {}
            if lo then needs[#needs + 1] = (L["a dungeon for levels %d to %d"]):format(lo, hi or lo) end
            out[#out + 1] = { kind = "drop", verified = true, lo = lo, hi = hi, iid = src[1], npc = src[2],
                text = (L["Drops from %s"]):format(DD:SourceText(src)), needs = needs,
                dungeon = DD:DungeonName(src[1]) }
        end
    end
    local seenRaid = {}
    for _, d in ipairs(GP.GuideDrops(E:GetAllGuides() or {}, id)) do
        local where = tostring(d.guide.dungeon or d.guide.title or "?")
        local key = where .. ":" .. tostring(d.boss.name)
        local inSources = false
        for _, p in ipairs(out) do if p.kind == "drop" and p.dungeon == where then inSources = true end end
        if not seenRaid[key] and not inSources then
            seenRaid[key] = true
            local lo = tonumber(d.guide.minLevel)
            out[#out + 1] = { kind = "raid", verified = true, lo = lo, guide = d.guide, boss = d.boss,
                text = (L["Drops from %s in %s"]):format(tostring(d.boss.name or "?"), where),
                needs = lo and { (L["from level %d"]):format(lo) } or {} }
        end
    end
    local pre = (load and E.WantPackData and E:WantPackData("preraid", "AetherGuide_Endgame")) or (E.PackData and E:PackData("preraid"))
    local row = type(pre) == "table" and pre[id]
    if type(row) == "table" and (not row.side or row.side == Faction()) then
        local needs = {}
        if type(row.rep) == "table" then
            local fname = "#" .. tostring(row.rep[1])
            if GetFactionInfoByID then
                local ok, n = pcall(GetFactionInfoByID, row.rep[1])
                if ok and P(n) then fname = P(n) end
            end
            needs[#needs + 1] = (L["%s with %s"]):format(L[STANDINGS[row.rep[2]] or "Exalted"], fname)
        end
        local PR = E.PreRaid
        local how = PR and PR.EFFORT and L[PR.EFFORT[row.e or 2] or "dungeon"] or ""
        out[#out + 1] = { kind = "preraid", verified = true, lo = 58, needs = needs, rep = row.rep,
            text = (L["Pre-raid list: %s"]):format(how .. (row.src and (": " .. tostring(row.src)) or "")) }
    end
    if load and not E.GuideRewardIndex and E.ReferenceWorld and E.ReferenceWorld.Load then
        pcall(E.ReferenceWorld.Load, E.ReferenceWorld, "AetherGuide_Rewards")
    end
    local QL = C_QuestLog or {}
    for i, q in ipairs(GP.RewardQuests(E.GuideRewardIndex, id)) do
        if i > 4 then break end
        local title = E.QuestTitle and E:QuestTitle(q) or ("#" .. q)
        local done = QL.IsQuestFlaggedCompleted and QL.IsQuestFlaggedCompleted(q) or false
        out[#out + 1] = { kind = "quest", verified = false, done = done or nil, q = q,
            text = (L["Quest reward: %s"]):format(tostring(title)),
            needs = { done and L["you have done this quest"] or L["a listed reward choice, not confirmed"] } }
    end
    local PD = E.ProfData
    if PD then
        if load and PD.Ensure then pcall(PD.Ensure, PD) end
        local RS = E.RecipeSources
        for _, r in ipairs(GP.Recipes(PD.data, id)) do
            local prof = r.recipe.profession and (L[r.recipe.profession] or r.recipe.profession) or L["a profession"]
            local needs = { ("%s %d"):format(prof, r.recipe.from or 1) }
            local B = E.Branches
            local skill = B and B.GetProfessionSkill and r.recipe.profession and B:GetProfessionSkill(r.recipe.profession)
            if skill then needs[#needs + 1] = (L["you have %d"]):format(skill) end
            if RS and RS.Sources then
                local ok, list = pcall(RS.Sources, PD.data, r.spell, nil, Faction())
                if ok and type(list) == "table" and list[1] then
                    needs[#needs + 1] = (L["recipe: %s"]):format(RS.Text(list[1]))
                end
            end
            out[#out + 1] = { kind = "craft", verified = true, spell = r.spell, recipe = r.recipe, skill = skill, text = (L["Crafted: %s"]):format(tostring(r.recipe.name or r.spell)), needs = needs }
        end
    end
    local VS = E.VendorStock
    for _, e in ipairs(VS and VS.List and VS:List(id) or {}) do
        out[#out + 1] = { kind = "vendor", verified = true, vendor = e,
            text = (L["Sold by %s"]):format(tostring(e.vendor or "?")),
            needs = { L["in limited stock: you saw it there yourself"] } }
        break
    end
    local AP = E.AuctionPrices
    if AP and AP.Price then
        local ok, price, age = pcall(AP.Price, AP, id)
        if ok and price then
            out[#out + 1] = { kind = "auction", verified = false, price = price, age = age,
                text = (L["Auction house: about %s"]):format(Money(price)),
                needs = { (L["from your own scans, %d days old"]):format(age or 0) } }
        end
    end
    return GP.Rank(out, level)
end

-- The graph as lines: the item, then each path and what it needs. Pure.
function GP.GraphLines(name, slot, paths)
    local out = { name .. (slot and (" (" .. slot .. ")") or "") }
    if #paths == 0 then
        out[#out + 1] = "   " .. L["No way to get it is in the add-on's data. Shift-click it on /ag wishlist add or ask your guild."]
        return out
    end
    for i, p in ipairs(paths) do
        local mark = p.verified == false and (" |cff999999" .. L["(estimate)"] .. "|r") or ""
        local done = p.done and (" " .. L["(done)"]) or ""
        out[#out + 1] = (" %d. %s%s%s"):format(i, p.text, done, mark)
        for _, n in ipairs(p.needs or {}) do out[#out + 1] = "      " .. L["needs:"] .. " " .. n end
    end
    return out
end

function GP:Graph(id, load)
    local paths = self:Paths(id, load)
    return GP.GraphLines(Name(id), SlotLabel(id), paths), paths
end

-- The best path in a few words, or nil.
function GP:BestText(id)
    local p = self:Paths(id)[1]
    return p and p.text or nil
end

---------------------------------------------------------------------------
-- 7036 Gear sets
---------------------------------------------------------------------------
local function Sets()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.gearSets) ~= "table" then AetherGuideCharDB.gearSets = {} end
    return AetherGuideCharDB.gearSets
end
function GP:Sets() return Sets() end

function GP.FindSet(sets, name)
    name = tostring(name or ""):lower()
    for i, s in ipairs(sets) do if tostring(s.name):lower() == name then return s, i end end
end

-- New set: the set, or nil and why. Pure on sets.
function GP.NewSet(sets, name)
    name = tostring(name or ""):gsub("|", ""):match("^%s*(.-)%s*$"):sub(1, 24)
    if name == "" or name:find("%s") then return nil, "name" end
    if GP.FindSet(sets, name) then return nil, "exists" end
    if #sets >= GP.MAX_SETS then return nil, "full" end
    local s = { name = name, items = {} }
    sets[#sets + 1] = s
    return s
end

-- Add an item once: true, or false and why. Pure on the set.
function GP.AddItem(set, id)
    if not id then return false, "item" end
    for _, i in ipairs(set.items) do if i == id then return false, "there" end end
    if #set.items >= GP.MAX_ITEMS then return false, "full" end
    set.items[#set.items + 1] = id
    return true
end

function GP.RemoveItem(set, id)
    for i, x in ipairs(set.items) do if x == id then table.remove(set.items, i); return true end end
    return false
end

local function Count(id)
    local n = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, true)) or (GetItemCount and GetItemCount(id, true)) or 0
    return tonumber(P(n)) or 0
end

local function Worn(id)
    if not GetInventoryItemID then return false end
    for s = 1, 19 do if tonumber(P(GetInventoryItemID("player", s))) == id then return true end end
    return false
end

-- "worn", "have" or "missing". have(id) and worn(id) can be given for tests.
function GP.State(id, worn, have)
    if (worn or Worn)(id) then return "worn" end
    if (have or Count)(id) > 0 then return "have" end
    return "missing"
end

function GP:SetProgress(set, worn, have)
    local got = 0
    for _, id in ipairs(set.items or {}) do
        if GP.State(id, worn, have) ~= "missing" then got = got + 1 end
    end
    return got, #(set.items or {})
end

-- Missing items of a set as item goals (Goals.lua): how many were added.
-- Pure on the goal list.
function GP.ToGoals(set, goals, max, state)
    local n = 0
    for _, id in ipairs(set.items) do
        if (state or GP.State)(id) == "missing" then
            local there = false
            for _, g in ipairs(goals) do if g.kind == "item" and g.what == id then there = true end end
            if not there then
                if #goals >= (max or 8) then return n, true end
                goals[#goals + 1] = { kind = "item", what = id, target = 1 }
                n = n + 1
            end
        end
    end
    return n, false
end

function GP:SetLines(set)
    local got, total = self:SetProgress(set)
    local out = { CH().Head((L["%s: %d of %d"]):format(set.name, got, total)) }
    local states = { worn = L["worn"], have = L["in your bags or bank"], missing = L["missing"] }
    for i, id in ipairs(set.items) do
        local st = GP.State(id)
        local slot = SlotLabel(id)
        local line = ("  %d. %s%s: %s"):format(i, Name(id), slot and (" (" .. slot .. ")") or "", states[st])
        if st == "missing" then
            local best = self:BestText(id)
            line = line .. " - " .. (best or L["no known way in the add-on's data"])
        end
        out[#out + 1] = line
    end
    if total == 0 then out[#out + 1] = "  " .. (L["Empty. /ag character set add %s <item>, or fill %s wishlist, preraid or worn."]):format(set.name, set.name) end
    return out
end

local function Fill(set, from)
    local ids = {}
    if from == "wishlist" then
        local DG = E.DungeonGear
        for id in pairs(DG and DG.Wishes and DG.Wishes() or {}) do ids[#ids + 1] = id end
        table.sort(ids)
    elseif from == "worn" then
        if GetInventoryItemID then
            for s = 1, 18 do local id = tonumber(P(GetInventoryItemID("player", s))); if id then ids[#ids + 1] = id end end
        end
    elseif from == "preraid" then
        local PR = E.PreRaid
        if PR and PR.Rows then
            local rows = PR:Rows(PR:Role(""))
            for _, r in ipairs(PR.Plan(PR.BySlot(rows))) do ids[#ids + 1] = r.id end
        end
    else
        return nil
    end
    local n = 0
    for _, id in ipairs(ids) do if GP.AddItem(set, id) then n = n + 1 end end
    return n
end

local WHY = {
    name = L["Give the set a one-word name: /ag character set new tank."],
    exists = L["There's a set with that name already."],
    full = L["That's as many as there can be: remove one first."],
    item = L["Which item? Shift-click it or give its ID."],
    there = L["It's in the set already."],
}

local SET_ACTIONS = { add = true, remove = true, fill = true, goals = true, delete = true }

function GP:SetCommand(arg)
    local C = CH()
    local word, rest = C.Split(arg)
    local sets = Sets()
    if word == "new" then
        local s, why = GP.NewSet(sets, rest)
        if not s then return E:Print(WHY[why]) end
        return E:Print((L["New gear set: %s. Add items with /ag character set add %s <item>."]):format(s.name, s.name))
    end
    if word == "" then
        if #sets == 0 then return E:Print(L["No gear sets yet. /ag character set new <name> makes one."]) end
        local lines = {}
        for _, s in ipairs(sets) do
            for _, l in ipairs(self:SetLines(s)) do lines[#lines + 1] = l end
        end
        lines[#lines + 1] = L["/ag character set add||remove||fill||goals||delete <set> ..."]
        return C.Show("GearSets", L["Gear sets"], lines)
    end
    if not SET_ACTIONS[word] then
        local shown = GP.FindSet(sets, word)
        if not shown then return E:Print((L["No gear set called %s."]):format(word)) end
        return C.Show("GearSets", L["Gear sets"], self:SetLines(shown))
    end
    local setName, more = C.Split(rest)
    local set, idx = GP.FindSet(sets, setName)
    if not set then return E:Print((L["No gear set called %s."]):format(setName)) end
    if word == "add" or word == "remove" then
        local id = ItemId(more)
        if not id then return E:Print(WHY.item) end
        if word == "add" then
            local ok, why = GP.AddItem(set, id)
            if not ok then return E:Print(WHY[why]) end
            E:Print((L["%s is in %s. Best way: %s"]):format(Name(id), set.name, self:BestText(id) or L["no known way in the add-on's data"]))
        else
            GP.RemoveItem(set, id)
            E:Print((L["%s is out of %s."]):format(Name(id), set.name))
        end
    elseif word == "fill" then
        local n = Fill(set, more:lower())
        if not n then return E:Print(L["Fill from: wishlist, preraid or worn."]) end
        E:Print((L["Added %d items to %s."]):format(n, set.name))
    elseif word == "goals" then
        local G = E.Goals
        if not G then return end
        local n, full = GP.ToGoals(set, G.List(), G.MAX)
        E:Print((L["%d missing items of %s are now goals (/ag goals)."]):format(n, set.name) .. (full and (" " .. L["Your goal list is full."]) or ""))
    elseif word == "delete" then
        table.remove(sets, idx)
        E:Print((L["Gear set %s deleted."]):format(set.name))
    end
end

---------------------------------------------------------------------------
-- 7037 Resistances
---------------------------------------------------------------------------
GP.SCHOOLS = { fire = 2, nature = 3, frost = 4, shadow = 5, arcane = 6 }
GP.SCHOOL_ORDER = { "fire", "nature", "frost", "shadow", "arcane" }
GP.SCHOOL_LABEL = { fire = L["Fire"], nature = L["Nature"], frost = L["Frost"], shadow = L["Shadow"], arcane = L["Arcane"] }

-- Schools a text names as "<school> resistance". Pure.
function GP.SchoolsIn(text)
    local out = {}
    if type(text) ~= "string" then return out end
    local low = text:lower()
    for _, s in ipairs(GP.SCHOOL_ORDER) do
        if low:find(s .. " resistance", 1, true) then out[#out + 1] = s end
    end
    return out
end

local function Texts(v, into)
    if type(v) == "string" then into[#into + 1] = v
    elseif type(v) == "table" then
        if type(v.text) == "string" then into[#into + 1] = v.text end
        for _, x in pairs(v) do if x ~= v.text then Texts(x, into) end end
    end
    return into
end

-- Encounters whose walkthrough text names a resistance:
-- { { school, boss, place, text } }, each boss and school once. Pure on guides.
function GP.ResistEncounters(guides)
    local out, seen = {}, {}
    local function Add(school, boss, place, text, lo)
        local key = school .. ":" .. tostring(place) .. ":" .. tostring(boss)
        if seen[key] then return end
        seen[key] = true
        out[#out + 1] = { school = school, boss = boss, place = place, text = text, lo = lo }
    end
    for _, g in pairs(guides or {}) do
        if g.kind == "walkthrough" then
            local place = tostring(g.dungeon or g.title or g.id)
            for _, b in ipairs(g.bosses or {}) do
                for _, t in ipairs(Texts({ b.tactics, b.checklist, b.note, b.tips }, {})) do
                    for _, s in ipairs(GP.SchoolsIn(t)) do Add(s, tostring(b.name or "?"), place, t, tonumber(g.minLevel)) end
                end
            end
            for _, t in ipairs(Texts(g.tips, {})) do
                for _, s in ipairs(GP.SchoolsIn(t)) do Add(s, nil, place, t, tonumber(g.minLevel)) end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.school ~= b.school then return a.school < b.school end
        if a.place ~= b.place then return a.place < b.place end
        return tostring(a.boss) < tostring(b.boss)
    end)
    return out
end

-- An item's resistance to a school (from the game's stats), or 0.
local function Resist(id, school)
    if not GetItemStats then return 0 end
    local DD = E.DungeonData
    local link = DD and DD.Link and DD.Link(id) or ("item:" .. id)
    local ok, stats = pcall(GetItemStats, link)
    if not ok or type(stats) ~= "table" then return 0 end
    return tonumber(P(stats["RESISTANCE" .. GP.SCHOOLS[school] .. "_NAME"])) or 0
end
GP.Resist = Resist

-- Items to check: the dungeon loot you can use near your level, raid
-- loot, the pre-raid list, your wishlist and sets, and what you wear.
function GP:ResistCandidates(level, class)
    local ids, seen = {}, {}
    local function Add(id) id = tonumber(id); if id and not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
    local DD, DG = E.DungeonData, E.DungeonGear
    local x = DD and DD:Extras()
    for id, rec in pairs(x and x.items or {}) do
        local req = rec[2] or 0
        if (not DG or DG.ClassMayUse(rec, class)) and req <= level + GP.AHEAD and req >= level - GP.BEHIND then Add(id) end
    end
    for _, g in pairs(E:GetAllGuides() or {}) do
        if g.kind == "walkthrough" then
            for _, b in ipairs(g.bosses or {}) do for _, i in ipairs(type(b.loot) == "table" and b.loot or {}) do Add(i) end end
        end
    end
    for id in pairs(E.PackData and E:PackData("preraid") or {}) do Add(id) end
    for id in pairs(DG and DG.Wishes and DG.Wishes() or {}) do Add(id) end
    for _, s in ipairs(Sets()) do for _, id in ipairs(s.items) do Add(id) end end
    if GetInventoryItemID then for s = 1, 18 do Add(P(GetInventoryItemID("player", s))) end end
    return ids
end

-- The best items for a school: { { id, value } }, most first. resist(id, school)
-- and usable(id) can be given for tests. Pure given those.
function GP.BestFor(ids, school, resist, usable, n)
    local out = {}
    for _, id in ipairs(ids) do
        local v = (resist or Resist)(id, school)
        if v > 0 and (not usable or usable(id)) then out[#out + 1] = { id = id, value = v } end
    end
    table.sort(out, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.id < b.id end)
    for i = #out, (n or GP.RESIST_ITEMS) + 1, -1 do out[i] = nil end
    return out
end

local function Usable(id)
    local class = ClassFile()
    local DD = E.DungeonData
    local ok, can = pcall(E.CanClassUseItem, E, DD and DD.Link(id) or ("item:" .. id), class, Level())
    return not ok or can ~= false
end

function GP:ResistLines(want)
    local out = {}
    local enc = GP.ResistEncounters(E:GetAllGuides() or {})
    local bySchool = {}
    for _, e in ipairs(enc) do
        bySchool[e.school] = bySchool[e.school] or {}
        table.insert(bySchool[e.school], e)
    end
    if #enc == 0 then
        out[1] = L["No encounter in the loaded walkthroughs asks for a resistance. The raid walkthroughs come with the Endgame pack; dungeon ones with the Dungeons and classes pack."]
        return out
    end
    local ids = self:ResistCandidates(Level(), ClassFile())
    out[#out + 1] = L["Encounters whose tactics name a resistance, your resistance now, and items in the add-on's data that carry it (stats from the game):"]
    for _, school in ipairs(GP.SCHOOL_ORDER) do
        local list = bySchool[school]
        if list and (not want or want == school) then
            local now = 0
            if UnitResistance then local _, t = UnitResistance("player", GP.SCHOOLS[school]); now = tonumber(P(t)) or 0 end
            out[#out + 1] = CH().Head((L["%s resistance: you have %d"]):format(GP.SCHOOL_LABEL[school], now))
            local names = {}
            for _, e in ipairs(list) do names[#names + 1] = e.boss and ("%s (%s)"):format(e.boss, e.place) or e.place end
            out[#out + 1] = "  " .. (L["For: %s"]):format(table.concat(names, ", "))
            local best = GP.BestFor(ids, school, nil, Usable)
            if #best == 0 then
                out[#out + 1] = "  " .. L["No item you can use in the add-on's data carries it, or the items are still loading."]
            end
            for _, b in ipairs(best) do
                local how = self:BestText(b.id)
                local worn = Worn(b.id) and (" " .. L["(worn)"]) or ""
                out[#out + 1] = ("  +%d %s%s: %s"):format(b.value, Name(b.id), worn, how or L["no known way in the add-on's data"])
            end
            local PD = E.ProfData
            local enchants = {}
            for _, r in pairs(PD and PD.data.recipes or {}) do
                local n = type(r) == "table" and r.name
                if type(n) == "string" and n:lower():find(school .. " resistance", 1, true) then enchants[#enchants + 1] = n end
            end
            table.sort(enchants)
            if #enchants > 0 then
                out[#out + 1] = "  " .. (L["Recipes: %s"]):format(table.concat(enchants, ", ", 1, math.min(3, #enchants)))
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- /ag character gear, set, resist
---------------------------------------------------------------------------
local function WithItems(ids, fn)
    local DD = E.DungeonData
    if DD and DD.WithItems then return DD.WithItems(ids, fn) end
    fn()
end

local function OnHub()
    local C = CH()
    if not C then return end
    C:Add("gear", function(arg)
        local id = ItemId(arg)
        if not id then
            local PA = E.AuctionPrices
            id = PA and PA.Find and PA:Find(arg) or nil
        end
        if not id then
            local hits = GP.provider.search(tostring(arg):lower(), 1)
            id = hits[1] and hits[1].id
        end
        if not id then return E:Print(L["Which item? /ag character gear <item> (shift-click it, its ID or its name)."]) end
        WithItems({ id }, function()
            local lines = GP:Graph(id, true)
            C.Show("GearPaths", L["Ways to get it"], lines)
        end)
    end, L["every known way to an item and what each needs (/ag character gear <item>)"], L["Gear paths"])
    C:Add("set", function(arg) GP:SetCommand(arg) end,
        L["your own gear sets: new, add, remove, fill (wishlist, preraid, worn), goals, delete"], L["Gear sets"])
    C:Add("resist", function(arg)
        if not (InCombatLockdown and InCombatLockdown()) then
            if E.LoadEndgame then pcall(E.LoadEndgame, E) end
            local DD = E.DungeonData
            if DD then pcall(DD.Extras, DD, true) end
        end
        local want = arg ~= "" and arg:lower() or nil
        if want and not GP.SCHOOLS[want] then want = nil end
        local ids = GP:ResistCandidates(Level(), ClassFile())
        for i = #ids, GP.REQUEST + 1, -1 do ids[i] = nil end
        WithItems(ids, function()
            C.Show("ResistPlanner", L["Resistance gear"], GP:ResistLines(want))
        end)
    end, L["resistance gear for the encounters the walkthroughs name (/ag character resist [fire||nature||frost||shadow||arcane])"], L["Resistances"])
end
OnHub()

---------------------------------------------------------------------------
-- Knowledge: items
---------------------------------------------------------------------------
-- Names to search: { [id] = name } from what the add-on keeps.
function GP:KnownNames()
    local out = {}
    local function Add(id, name) id = tonumber(id); if id and type(name) == "string" and name ~= "" and not out[id] then out[id] = name end end
    local PD = E.ProfData
    for id, n in pairs(PD and PD.data.itemNames or {}) do Add(id, n) end
    local AP = E.AuctionPrices
    local b = AP and AP.Book and AP:Book()
    for id, n in pairs(b and b.names or {}) do Add(id, n) end
    for _, r in ipairs(type(E.EndgameRewardCandidates) == "table" and E.EndgameRewardCandidates or {}) do Add(r.itemId, r.name) end
    local function Cached(id)
        local get = (C_Item and C_Item.GetItemNameByID) or nil
        local n = get and get(id) or (GetItemInfo and GetItemInfo(id))
        Add(id, P(n))
    end
    local DG = E.DungeonGear
    for id in pairs(DG and DG.Wishes and DG.Wishes() or {}) do Cached(id) end
    for _, s in ipairs(Sets()) do for _, id in ipairs(s.items) do Cached(id) end end
    return out
end

GP.provider = {
    search = function(query, limit)
        local out = {}
        local id = tonumber(query) or ItemId(query)
        if id then out[1] = { kind = "item", id = id, title = Name(id), command = "/ag character gear " .. id, score = 1 } end
        for i, n in pairs(GP:KnownNames()) do
            if #out >= (limit or 20) then break end
            if i ~= id and n:lower():find(query, 1, true) then
                out[#out + 1] = { kind = "item", id = i, title = n, detail = GP:BestText(i), command = "/ag character gear " .. i }
            end
        end
        return out
    end,
    inspect = function(id) return (GP:Graph(tonumber(id))) end,
}
E:RegisterKnowledgeProvider("item", GP.provider)

---------------------------------------------------------------------------
-- Opportunities: dungeons at your level with items on your lists
---------------------------------------------------------------------------
-- Wanted items by dungeon: { [iid] = { ids } } for drops in dungeons that
-- suit the level. paths(id) gives the paths. Pure given paths.
function GP.ByDungeon(ids, paths, level)
    local out = {}
    for _, id in ipairs(ids) do
        for _, p in ipairs(paths(id)) do
            if p.kind == "drop" and p.iid and (not p.lo or p.lo <= level + 3) then
                out[p.iid] = out[p.iid] or { name = p.dungeon, ids = {} }
                table.insert(out[p.iid].ids, id)
                break
            end
        end
    end
    return out
end

function GP:Wanted()
    local ids, seen = {}, {}
    local DG = E.DungeonGear
    for id in pairs(DG and DG.Wishes and DG.Wishes() or {}) do if not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
    for _, s in ipairs(Sets()) do
        for _, id in ipairs(s.items) do
            if not seen[id] and GP.State(id) == "missing" then seen[id] = true; ids[#ids + 1] = id end
        end
    end
    table.sort(ids)
    return ids
end

E:RegisterOpportunitySource("gear", function(ctx)
    local level = tonumber(ctx and ctx.level) or Level()
    local DD = E.DungeonData
    local guides = DD and DD:Walkthroughs() or {}
    local out = {}
    local function Drops(id)
        local list = {}
        for _, src in ipairs(DD and DD:Sources(id) or {}) do
            local g = guides[src[1]]
            list[#list + 1] = { kind = "drop", iid = src[1], lo = g and tonumber(g.minLevel), dungeon = DD:DungeonName(src[1]) }
        end
        return list
    end
    for iid, d in pairs(GP.ByDungeon(GP:Wanted(), Drops, level)) do
        local g = guides[iid]
        local hi = g and tonumber(g.maxLevel)
        local n = #d.ids
        out[#out + 1] = { id = "gear:" .. iid, kind = "dungeon",
            title = (L["Run %s: %d items you want"]):format(tostring(d.name or iid), n),
            why = (L["%s and more drop there."]):format(Name(d.ids[1])),
            difficulty = 2, reward = math.min(1, 0.4 + 0.15 * n),
            relevance = (hi and hi < level) and 0.4 or 0.85, verified = true,
            command = "/ag wishlist here " .. tostring(d.name or iid) }
    end
    return out
end)
