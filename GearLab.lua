-- AetherGuide/GearLab.lua
-- 8.1 phase 17, Aether Equipment Laboratory: /ag character lab, built on the
-- gear advisor (Gear.lua), the ways to an item (GearPaths.lua), gear sets,
-- the loot wishlist, the reward reference and planner, and your own price
-- scans. Every part says what's checked data and what's an estimate.
--
--   plan <item>       8161 what an item depends on: the quests before it,
--                     the boss and dungeon, the profession skill, recipe and
--                     materials (with what you have), reputation and level.
--   compare <a> <b>   8162 two loadouts (gear sets, or "worn") slot by slot
--                     with your scoring, optionally "as <profile>".
--   cost <item>       8163 gold and time for each way: auction and vendor
--                     prices you saw, materials at seen prices plus the
--                     trainer's fee, your own dungeon run times or your pace
--                     on quests. Drop chances aren't in the data: a drop's
--                     time is per run.
--   lasts [item]      8164 how long an item stays useful: the level of the
--                     next better one for the slot the add-on knows about
--                     (route rewards, dungeon drops, crafts, pre-raid).
--   instead <item>    8165 easier items for the same slot that come close.
--   enchants [slot]   8166 documented enchants (GearEnchants.lua).
--   weapons           8167 weapon upgrades you can reach as you level.
--   profile ...       8168 scoring profiles (GearProfiles.lua).
--   conflicts         8169 items you want that you can't all have: choices
--                     of one quest, quests that rule each other out, and
--                     the reward plan taking something else.
--   worth             8170 upgrades weighed by gain, how long they last and
--                     what they cost.
-- Nothing is saved here (profiles are, in GearProfiles.lua).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GL = {}
E.GearLab = GL

GL.AHEAD = 20         -- levels ahead the lab looks for items
GL.BEHIND = 5         -- and how far under your level
GL.REQUEST = 300      -- items asked from the game at most per look
GL.MIN_GAIN = 0.05    -- an upgrade is 5% better (the gear advisor's rule)
GL.MIN_POINTS = 0.5
GL.SHARE = 0.85       -- a substitute is at least this good as the item it stands in for
GL.CAP = 60
GL.BACK = 6           -- quests followed back through prerequisites
GL.QUEST_STEPS = 3    -- route steps a quest takes: take it, do it, hand it in
GL.SHOW = 8
GL.ROAD = 6           -- weapon upgrades listed per slot

-- Confidence of the lab's numbers (DataLayer words).
GL.SURE, GL.ESTIMATE, GL.GUESS = 0.9, 0.5, 0.2

local function P(v) return E.Plain(v) end
local function Level() return math.max(tonumber(P(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0) end
local function ClassFile() local c = UnitClass and select(2, UnitClass("player")); return P(c) end
local function CH() return E.CharacterHub end
local function Money(c)
    local G = E.Guidance
    if G and G.Money then return G.Money(c) end
    return ("%dg %ds %dc"):format(math.floor(c / 10000), math.floor(c / 100) % 100, c % 100)
end
GL.Money = Money
local function Label(c) return E:ConfidenceLabel(c) end
local function Title(q) return E.QuestTitle and E:QuestTitle(q) or ("#" .. tostring(q)) end

GL.GROUP = {
    INVTYPE_HEAD = "head", INVTYPE_NECK = "neck", INVTYPE_SHOULDER = "shoulder", INVTYPE_CHEST = "chest",
    INVTYPE_ROBE = "chest", INVTYPE_WAIST = "waist", INVTYPE_LEGS = "legs", INVTYPE_FEET = "feet",
    INVTYPE_WRIST = "wrist", INVTYPE_HAND = "hands", INVTYPE_FINGER = "finger", INVTYPE_TRINKET = "trinket",
    INVTYPE_CLOAK = "back", INVTYPE_2HWEAPON = "mainhand", INVTYPE_WEAPONMAINHAND = "mainhand",
    INVTYPE_WEAPON = "mainhand", INVTYPE_WEAPONOFFHAND = "offhand", INVTYPE_SHIELD = "offhand",
    INVTYPE_HOLDABLE = "offhand", INVTYPE_RANGED = "ranged", INVTYPE_RANGEDRIGHT = "ranged",
    INVTYPE_THROWN = "ranged", INVTYPE_RELIC = "ranged",
}
GL.GROUP_ORDER = { "head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist", "legs", "feet",
    "finger", "trinket", "mainhand", "offhand", "ranged" }
GL.GROUP_SLOTS = { head = { 1 }, neck = { 2 }, shoulder = { 3 }, chest = { 5 }, waist = { 6 }, legs = { 7 },
    feet = { 8 }, wrist = { 9 }, hands = { 10 }, finger = { 11, 12 }, trinket = { 13, 14 }, back = { 15 },
    mainhand = { 16 }, offhand = { 17 }, ranged = { 18 } }
GL.GROUP_LABEL = { head = L["head"], neck = L["neck"], shoulder = L["shoulders"], chest = L["chest"],
    waist = L["waist"], legs = L["legs"], feet = L["feet"], wrist = L["wrists"], hands = L["hands"],
    finger = L["rings"], trinket = L["trinkets"], back = L["back"], mainhand = L["main hand"],
    offhand = L["off hand"], ranged = L["ranged slot"] }
GL.WEAPON_GROUPS = { "mainhand", "offhand", "ranged" }

-- How hard a way is, on the gear paths' scale (lower is easier). Pure.
function GL.Rank(kind, at, level)
    local GP = E.GearPaths
    if GP and GP.Rank then return GP.Rank({ { kind = kind, lo = at, text = "" } }, level)[1].rank end
    return 5
end

local function Better(new, old)
    return new >= old * (1 + GL.MIN_GAIN) and new - old >= GL.MIN_POINTS
end
GL.Better = Better

---------------------------------------------------------------------------
-- 8161 Dependencies (pure parts)
---------------------------------------------------------------------------

-- The quests to do for q, prerequisites first, leaving out what's done.
-- pre(q) -> { ids }, done(q) -> bool. Pure.
function GL.QuestChain(q, pre, done, max)
    max = max or GL.BACK
    local out, seen = {}, {}
    local function Walk(x, depth)
        x = tonumber(x)
        if not x or seen[x] then return end
        seen[x] = true
        if depth < max then
            for _, p in ipairs(pre(x) or {}) do Walk(p, depth + 1) end
        end
        if not done(x) then out[#out + 1] = x end
    end
    Walk(q, 0)
    return out
end

-- What one way to an item needs: { { group, text, ok } }. group is "quest",
-- "boss", "craft", "materials", "reputation", "level" or "gold"; ok is true
-- when you have it already. look supplies the game's side. Pure given look.
function GL.Needs(p, look)
    local out = {}
    local function Add(group, text, ok) out[#out + 1] = { group = group, text = text, ok = ok and true or false } end
    if p.lo and p.lo > look.level then Add("level", (L["level %d (you're %d)"]):format(p.lo, look.level), false) end
    if p.kind == "quest" and p.q then
        local chain = look.chain(p.q)
        if #chain == 0 then Add("quest", (L["%s: done"]):format(look.title(p.q)), true) end
        for i, q in ipairs(chain) do
            local state = look.questState and look.questState(q) or nil
            Add("quest", ("%d. %s%s"):format(i, look.title(q), state and (" (" .. state .. ")") or ""), false)
        end
        Add("quest", L["It's a listed reward; the quest may offer it as one choice of several."], true)
    elseif p.kind == "drop" then
        Add("boss", look.dropText(p), false)
    elseif p.kind == "raid" then
        Add("boss", (L["%s in %s"]):format(tostring(p.boss and p.boss.name or "?"), tostring(p.guide and (p.guide.dungeon or p.guide.title) or "?")), false)
    elseif p.kind == "craft" then
        local r = p.recipe or {}
        local prof = r.profession and (L[r.profession] or r.profession) or L["a profession"]
        local need = tonumber(r.from) or 1
        local have = tonumber(p.skill)
        Add("craft", have and (L["%s %d (you have %d)"]):format(prof, need, have) or (L["%s %d (you don't have it)"]):format(prof, need), have and have >= need)
        local src = look.recipeFrom and look.recipeFrom(p.spell)
        if src then Add("craft", (L["recipe: %s"]):format(src), false) end
        for _, m in ipairs(look.reagents(p.spell, r.makes) or {}) do
            local got = look.have(m.id)
            local where = got < m.count and look.source(m.id) or nil
            Add("materials", ("%d %s (%d)%s"):format(m.count, look.name(m.id), got, where and (": " .. where) or ""), got >= m.count)
        end
    elseif p.kind == "preraid" then
        for _, n in ipairs(p.needs or {}) do Add("reputation", n, false) end
    elseif p.kind == "vendor" or p.kind == "auction" then
        Add("gold", p.text, false)
    end
    return out
end

GL.GROUP_HEAD = { level = L["Level"], quest = L["Quests"], boss = L["Boss"], craft = L["Crafting"],
    materials = L["Materials"], reputation = L["Reputation"], gold = L["Gold"] }

-- The plan as lines. Pure given look.
function GL.PlanLines(name, paths, look)
    local out = { name }
    if #paths == 0 then
        out[2] = "  " .. L["No way to get it is in the add-on's data."]
        return out
    end
    for i, p in ipairs(paths) do
        if i > 4 then out[#out + 1] = "  " .. (L["... and %d more ways: /ag character gear shows them all."]):format(#paths - 4); break end
        local sure = p.verified == false and GL.ESTIMATE or GL.SURE
        out[#out + 1] = ("%d. %s - %s%s"):format(i, p.text, Label(sure), p.done and (" " .. L["(done)"]) or "")
        local last
        for _, n in ipairs(GL.Needs(p, look)) do
            if n.group ~= last then out[#out + 1] = "   " .. (GL.GROUP_HEAD[n.group] or n.group) .. ":"; last = n.group end
            out[#out + 1] = "     " .. (n.ok and "[x] " or "[ ] ") .. n.text
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 8163 Cost (pure)
---------------------------------------------------------------------------

-- Gold and time for one way: { gold, goldConf, minutes, minutesConf, notes = {} }.
-- gold in copper; nil when the data can't say. Pure given look.
function GL.Cost(p, look)
    local c = { notes = {} }
    if p.kind == "auction" and p.price then
        c.gold, c.goldConf = p.price, GL.ESTIMATE
        c.notes[#c.notes + 1] = (L["from your own scans, %d days old"]):format(p.age or 0)
    elseif p.kind == "vendor" then
        local price = look.vendorPrice(p)
        if price then c.gold, c.goldConf = price, GL.SURE end
        c.notes[#c.notes + 1] = L["sold in limited stock"]
    elseif p.kind == "craft" then
        local mats = look.reagents(p.spell, p.recipe and p.recipe.makes) or {}
        local cost = #mats > 0 and look.craftCost(mats) or nil
        local fee = look.trainerCost(p.spell)
        if cost then
            c.gold, c.goldConf = cost + (fee or 0), GL.ESTIMATE
            c.notes[#c.notes + 1] = L["materials at prices you saw"]
        elseif #mats > 0 then
            c.notes[#c.notes + 1] = L["some materials have no price you saw: scan the auction house"]
        end
        if fee then c.notes[#c.notes + 1] = (L["recipe from the trainer: %s"]):format(Money(fee)) end
        local have, need = tonumber(p.skill), tonumber(p.recipe and p.recipe.from) or 1
        if not have or have < need then c.notes[#c.notes + 1] = L["the profession skill takes time of its own"] end
    elseif p.kind == "drop" or p.kind == "raid" then
        local m, runs = look.runMinutes(p)
        if m then
            c.minutes, c.minutesConf = m, GL.ESTIMATE
            c.notes[#c.notes + 1] = (L["a run, from your %d runs there"]):format(runs or 1)
        else
            c.minutes, c.minutesConf = look.guessMinutes, GL.GUESS
            c.notes[#c.notes + 1] = L["a run, a rough guess until you've run it"]
        end
        c.notes[#c.notes + 1] = L["drop chances aren't in the data: it may take more runs"]
    elseif p.kind == "quest" and p.q then
        local n = #look.chain(p.q)
        local per = look.stepSeconds()
        if n > 0 and per then
            c.minutes, c.minutesConf = n * GL.QUEST_STEPS * per / 60, GL.ESTIMATE
            c.notes[#c.notes + 1] = (L["%d quests at your usual pace"]):format(n)
        elseif n > 0 then
            c.notes[#c.notes + 1] = (L["%d quests; the time shows once the add-on has seen your pace"]):format(n)
        end
    elseif p.kind == "preraid" then
        c.notes[#c.notes + 1] = L["reputation or a dungeon: no time in the data"]
    end
    return c
end

function GL.CostText(c)
    local parts = {}
    if c.gold then parts[#parts + 1] = ("%s (%s)"):format(Money(c.gold), Label(c.goldConf)) end
    if c.minutes then parts[#parts + 1] = (L["about %d min (%s)"]):format(math.floor(c.minutes + 0.5), Label(c.minutesConf)) end
    if #parts == 0 then parts[1] = L["no cost in the data"] end
    return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- 8164 / 8165 / 8167 Items against items (pure)
---------------------------------------------------------------------------
-- An item record: { id, slot (group), score, at (level you can have it),
-- kind, how, rank }.

-- The first better item for the same slot, and the levels until it. item.at
-- is when you start using it. Returns next or nil, levels (to GL.CAP or the
-- horizon when there's none), outdated (a better one is there already). Pure.
function GL.NextUpgrade(item, cands, level, horizon)
    local from = math.max(item.at or 1, level or 1)
    local best, outdated
    for _, c in ipairs(cands) do
        if c.id ~= item.id and c.slot == item.slot and c.score and Better(c.score, item.score or 0) then
            local at = c.at or 1
            if at <= from then
                if not outdated or c.score > outdated.score then outdated = c end
            elseif not best or at < best.at or (at == best.at and c.score > best.score) then
                best = c
            end
        end
    end
    if best then return best, best.at - from, outdated end
    return nil, math.max(0, math.min(GL.CAP, horizon or GL.CAP) - from), outdated
end

-- Easier items for the same slot, at least share of the target's score:
-- easiest first, then the best. Pure.
function GL.Alternatives(target, cands, share)
    share = share or GL.SHARE
    local out = {}
    for _, c in ipairs(cands) do
        if c.id ~= target.id and c.slot == target.slot and c.score and c.score >= (target.score or 0) * share
            and ((c.rank or 9) < (target.rank or 9) or (c.at or 1) < (target.at or 1)) then
            out[#out + 1] = c
        end
    end
    table.sort(out, function(a, b)
        if (a.rank or 9) ~= (b.rank or 9) then return (a.rank or 9) < (b.rank or 9) end
        if a.score ~= b.score then return a.score > b.score end
        return a.id < b.id
    end)
    return out
end

-- Weapon upgrades in level order: { [group] = { records } }, each better than
-- the one before (starting from what you wear). current = { [group] = score }. Pure.
function GL.Roadmap(cands, current, groups, max)
    local out = {}
    for _, g in ipairs(groups or GL.WEAPON_GROUPS) do
        local list = {}
        for _, c in ipairs(cands) do if c.slot == g and c.score then list[#list + 1] = c end end
        table.sort(list, function(a, b)
            if (a.at or 1) ~= (b.at or 1) then return (a.at or 1) < (b.at or 1) end
            if a.score ~= b.score then return a.score > b.score end
            return a.id < b.id
        end)
        local best, road = current and current[g] or 0, {}
        for _, c in ipairs(list) do
            if Better(c.score, best) then
                road[#road + 1] = c
                best = c.score
                if #road >= (max or GL.ROAD) then break end
            end
        end
        out[g] = road
    end
    return out
end

---------------------------------------------------------------------------
-- 8162 Loadouts (pure)
---------------------------------------------------------------------------
-- items = { { id, slot, score } }: the best one per slot (two for rings
-- and trinkets) counts. Returns rows { slot, a = {ids}, b = {ids}, sa, sb }
-- in slot order and the totals. Pure.
local function Best(items, slot)
    local list = {}
    for _, it in ipairs(items) do if it.slot == slot then list[#list + 1] = it end end
    table.sort(list, function(x, y) if x.score ~= y.score then return x.score > y.score end return x.id < y.id end)
    local n = (slot == "finger" or slot == "trinket") and 2 or 1
    local ids, sum = {}, 0
    for i = 1, math.min(n, #list) do ids[#ids + 1] = list[i].id; sum = sum + (list[i].score or 0) end
    return ids, sum
end

-- 9.0 (9048): a two-handed weapon leaves the off hand empty, so a loadout
-- holds either the best two-hander or the best one-hander with the best
-- off-hand item, whichever scores more. { mainhand = { ids, sum },
-- offhand = { ids, sum } }. Pure.
function GL.Hands(items)
    local two, one = {}, {}
    for _, it in ipairs(items) do
        if it.slot == "mainhand" then
            if it.twoHand then two[#two + 1] = it else one[#one + 1] = it end
        end
    end
    local function Top(list)
        local best
        for _, it in ipairs(list) do
            if not best or (it.score or 0) > (best.score or 0) or ((it.score or 0) == (best.score or 0) and it.id < best.id) then best = it end
        end
        return best
    end
    local t, o = Top(two), Top(one)
    local oids, osum = Best(items, "offhand")
    local withOff = (o and o.score or 0) + osum
    if t and (t.score or 0) >= withOff then
        return { mainhand = { { t.id }, t.score or 0 }, offhand = { {}, 0 } }
    end
    return { mainhand = { o and { o.id } or {}, o and o.score or 0 }, offhand = { oids, osum } }
end

function GL.CompareLoadouts(a, b)
    local rows, ta, tb = {}, 0, 0
    local ha, hb = GL.Hands(a), GL.Hands(b)
    for _, slot in ipairs(GL.GROUP_ORDER) do
        local ia, sa = Best(a, slot)
        local ib, sb = Best(b, slot)
        if ha[slot] then ia, sa = ha[slot][1], ha[slot][2] end
        if hb[slot] then ib, sb = hb[slot][1], hb[slot][2] end
        if #ia > 0 or #ib > 0 then
            rows[#rows + 1] = { slot = slot, a = ia, b = ib, sa = sa, sb = sb }
            ta, tb = ta + sa, tb + sb
        end
    end
    return rows, ta, tb
end

---------------------------------------------------------------------------
-- 8169 Conflicts (pure)
---------------------------------------------------------------------------
-- wanted = { [itemId] = why }; index = { [quest] = { itemIds } } (the reward
-- reference); excl(q) -> { quests it rules out }; plan = { [quest] = itemId };
-- exact(q) -> nil or { choices = { [itemId] = true }, fixed = { [itemId] = true } }
-- from your quest log. Returns { { kind = "choice"|"excl"|"plan", quests,
-- items, sure } }. Pure.
function GL.Conflicts(wanted, index, excl, plan, exact)
    local out = {}
    local byQuest, quests = {}, {}
    for q, ids in pairs(index or {}) do
        for _, id in ipairs(type(ids) == "table" and ids or {}) do
            if wanted[id] then
                if not byQuest[q] then byQuest[q] = {}; quests[#quests + 1] = q end
                table.insert(byQuest[q], id)
            end
        end
    end
    table.sort(quests)
    for _, q in ipairs(quests) do
        local items = byQuest[q]
        table.sort(items)
        local ex = exact and exact(q)
        if #items >= 2 then
            if ex then
                local chosen = {}
                for _, id in ipairs(items) do if ex.choices[id] then chosen[#chosen + 1] = id end end
                if #chosen >= 2 then out[#out + 1] = { kind = "choice", quests = { q }, items = chosen, sure = true } end
            else
                out[#out + 1] = { kind = "choice", quests = { q }, items = items, sure = false }
            end
        end
        local planned = plan and plan[q]
        if planned and not wanted[planned] and not (ex and ex.fixed[items[1]]) then
            out[#out + 1] = { kind = "plan", quests = { q }, items = { items[1] }, planned = planned, sure = false }
        end
    end
    local seen = {}
    for _, q in ipairs(quests) do
        for _, o in ipairs(excl and excl(q) or {}) do
            local key = math.min(q, o) .. ":" .. math.max(q, o)
            if byQuest[o] and not seen[key] then
                seen[key] = true
                out[#out + 1] = { kind = "excl", quests = { math.min(q, o), math.max(q, o) },
                    items = { byQuest[math.min(q, o)][1], byQuest[math.max(q, o)][1] }, sure = true }
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 8170 Worth (pure)
---------------------------------------------------------------------------
-- rows = { { id, gain (score points), lasts (levels), gold (copper or nil),
-- minutes (or nil) } }. value = gain x levels; cost in hours = minutes plus
-- gold at your gold per hour (when known). Sorted by value per hour of cost,
-- then value. Pure.
function GL.Worth(rows, goldPerHour)
    for _, r in ipairs(rows) do
        r.value = (r.gain or 0) * math.max(1, r.lasts or 1)
        local hours = (r.minutes or 0) / 60
        if r.gold and goldPerHour and goldPerHour > 0 then hours = hours + r.gold / goldPerHour end
        r.hours = hours
        r.per = r.value / (hours + 0.25)
    end
    table.sort(rows, function(a, b)
        if math.abs(a.per - b.per) > 1e-9 then return a.per > b.per end
        if a.value ~= b.value then return a.value > b.value end
        return a.id < b.id
    end)
    return rows
end

---------------------------------------------------------------------------
-- The game's side
---------------------------------------------------------------------------
local function ItemInfo(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return nil end
    local ok, name, link, _, _, req, _, _, _, equipLoc = pcall(get, id)
    if not ok then return nil end
    return P(name), P(link), tonumber(P(req)) or 0, P(equipLoc)
end
GL.ItemInfo = ItemInfo

local function Count(id)
    local n = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, true)) or (GetItemCount and GetItemCount(id, true)) or 0
    return tonumber(P(n)) or 0
end

local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end

local function Pre()
    local QG = E.QuestGraph
    local look = QG and QG.Look and QG:Look()
    return look and look.pre or function() return {} end
end

-- Your seconds per route step, over every guide you played with the pace log.
function GL.StepSeconds()
    local log = AetherGuideDB and AetherGuideDB.paceLog
    if type(log) ~= "table" then return nil end
    local s, n = 0, 0
    for _, zones in pairs(log) do
        if type(zones) == "table" then
            for _, e in pairs(zones) do
                if type(e) == "table" then s, n = s + (tonumber(e.seconds) or 0), n + (tonumber(e.steps) or 0) end
            end
        end
    end
    if n < 30 then return nil end
    return s / n
end

function GL.Look()
    local PD, DD, DI, QG = E.ProfData, E.DungeonData, E.DungeonIntel, E.QuestGraph
    local pre = Pre()
    local level = Level()
    local function Chain(q) return GL.QuestChain(q, pre, Done) end
    return {
        level = level,
        chain = Chain,
        title = Title,
        questState = function(q)
            local st = QG and QG.State and QG.State(q)
            return st == "active" and L["in your quest log"] or st == "route" and L["on your route"] or nil
        end,
        dropText = function(p)
            local where = DD and DD.SourceText and DD:SourceText({ p.iid, p.npc }) or tostring(p.dungeon or "?")
            if p.lo then where = where .. " " .. (L["(levels %d to %d)"]):format(p.lo, p.hi or p.lo) end
            return where
        end,
        recipeFrom = function(spell)
            local RS = E.RecipeSources
            if not (RS and RS.Sources and PD and spell) then return nil end
            local ok, list = pcall(RS.Sources, PD.data, spell, nil, UnitFactionGroup and P(UnitFactionGroup("player")) or nil)
            return ok and type(list) == "table" and list[1] and RS.Text(list[1]) or nil
        end,
        reagents = function(spell, made)
            if not PD then return nil end
            local list = PD:Reagents(spell, made)
            return list
        end,
        have = Count,
        name = function(id) return PD and PD:ItemName(id) or E:ItemName(id) end,
        source = function(id)
            if not (PD and PD.Source) then return nil end
            local ok, text = pcall(PD.Source, PD, id)
            return ok and type(text) == "string" and text or nil
        end,
        vendorPrice = function(p)
            local VS = E.VendorStock
            local id = p.vendor and p.vendor.item or p.item
            return VS and VS.Price and id and VS:Price(id) or nil
        end,
        craftCost = function(mats)
            local PM = E.ProfMarket
            if not (PM and PM.CraftCost) then return nil end
            local ok, c = pcall(PM.CraftCost, PM, mats)
            return ok and c or nil
        end,
        trainerCost = function(spell)
            local t = PD and spell and PD.data.recipeTrainers and PD.data.recipeTrainers[spell]
            return type(t) == "table" and tonumber(t.cost) or nil
        end,
        runMinutes = function(p)
            if not DI or not DI.RunTime then return nil end
            local g = p.guide
            if not g and p.iid and DD then g = DD:Walkthroughs()[p.iid] end
            if not g then return nil end
            local m, n = DI:RunTime(g)
            return m and m / 60 or nil, n
        end,
        guessMinutes = (DI and DI.GUESS_MINUTES) or 45,
        stepSeconds = GL.StepSeconds,
    }
end

-- Paths to an item with the item id filled in (vendor price lookups).
local function Paths(id)
    local GP = E.GearPaths
    if not GP then return {} end
    local paths = GP:Paths(id, not (InCombatLockdown and InCombatLockdown()))
    for _, p in ipairs(paths) do p.item = id end
    return paths
end

local function WithItems(ids, fn)
    local DD = E.DungeonData
    if DD and DD.WithItems then return DD.WithItems(ids, fn) end
    fn()
end

local function FindItem(arg)
    local GP = E.GearPaths
    local id = GP and GP.ItemId(arg)
    if not id and E.AuctionPrices and E.AuctionPrices.Find then id = E.AuctionPrices:Find(arg) end
    if not id and GP and GP.provider and arg ~= "" then
        local hits = GP.provider.search(tostring(arg):lower(), 1)
        id = hits[1] and hits[1].id
    end
    return id
end
GL.FindItem = FindItem

-- An item as a record: { id, slot, score, req, name, link } or nil.
function GL.Record(id, at, kind, how)
    local name, link, req, loc = ItemInfo(id)
    local slot = loc and GL.GROUP[loc]
    if not link or not slot then return nil end
    local class, level = ClassFile(), Level()
    local G = E.Gear
    local score = G and G.Score and G:Score(link, class, math.max(level, req)) or E:ScoreItemForClass(link, class, math.max(level, req))
    if not score or score <= 0 then return nil end
    at = math.max(tonumber(at) or 1, req)
    return { id = id, slot = slot, score = score, req = req, at = at, kind = kind, how = how, name = name, link = link,
        rank = kind and GL.Rank(kind, at, level) or nil, twoHand = loc == "INVTYPE_2HWEAPON" or nil }
end

-- Items the lab weighs: { { id, at, kind, how } }, nearest levels first.
function GL:Pool()
    local level, class = Level(), ClassFile()
    local byId, list = {}, {}
    local function Add(id, at, kind, how)
        id = tonumber(id)
        if not id then return end
        local e = byId[id]
        if e then
            if (at or 1) < (e.at or 1) then e.at, e.kind, e.how = at, kind, how end
            return
        end
        e = { id = id, at = at, kind = kind, how = how }
        byId[id] = e
        list[#list + 1] = e
    end
    local RP = E.RewardPlanner
    local quests = RP and (RP.quests or (RP.RouteQuests and select(1, RP:RouteQuests()))) or {}
    for _, q in ipairs(quests) do
        for _, it in ipairs(q.items or {}) do Add(it.id, q.level, "quest", (L["Quest reward: %s"]):format(Title(q.id))) end
    end
    local DD, DG = E.DungeonData, E.DungeonGear
    local x = DD and DD:Extras()
    if x then
        local guides = DD:Walkthroughs()
        for id, rec in pairs(x.items or {}) do
            local req = tonumber(rec[2]) or 0
            if req <= level + GL.AHEAD and req >= level - GL.BEHIND and (not DG or DG.ClassMayUse(rec, class)) then
                local src = DD:Sources(id)[1]
                local g = src and guides[src[1]]
                local lo = g and tonumber(g.minLevel) or req
                Add(id, math.max(req, lo), "drop", src and (L["Drops from %s"]):format(DD:SourceText(src)) or nil)
            end
        end
    end
    local PD = E.ProfData
    local B = E.Branches
    for _, r in pairs(PD and PD.data.recipes or {}) do
        if type(r) == "table" and r.makes and r.profession then
            local have = B and B.GetProfessionSkill and B:GetProfessionSkill(r.profession)
            local prof = L[r.profession] or r.profession
            Add(r.makes, 1, "craft", (L["Crafted: %s (%s %d)"]):format(tostring(r.name), prof, r.from or 1)
                .. (have and "" or (" - " .. L["not your profession"])))
        end
    end
    if level >= 50 then
        for id in pairs(E.PackData and E:PackData("preraid") or {}) do Add(id, 58, "preraid", L["Pre-raid list"]) end
    end
    local GP = E.GearPaths
    for _, id in ipairs(GP and GP.Wanted and GP:Wanted() or {}) do Add(id, level, "wish", L["on your lists"]) end
    table.sort(list, function(a, b)
        local da, db = math.abs((a.at or level) - level), math.abs((b.at or level) - level)
        if da ~= db then return da < db end
        return a.id < b.id
    end)
    for i = #list, GL.REQUEST + 1, -1 do list[i] = nil end
    return list
end

function GL.PoolIds(pool)
    local ids = {}
    for _, e in ipairs(pool) do ids[#ids + 1] = e.id end
    return ids
end

-- The pool as records (items not loaded or not for you are left out).
function GL.Records(pool)
    local out = {}
    for _, e in ipairs(pool) do
        local r = GL.Record(e.id, e.at, e.kind ~= "wish" and e.kind or nil, e.how)
        if r then
            if e.kind == "wish" then
                local GP = E.GearPaths
                local best = GP and GP:Paths(e.id)[1]
                r.kind, r.how, r.rank = best and best.kind, best and best.text or e.how, best and best.rank or 9
            end
            out[#out + 1] = r
        end
    end
    return out
end

-- What you wear, scored: { [group] = { { id, link, score } } } and the lower
-- score per group (the one an upgrade would replace).
function GL.Worn()
    local class, level = ClassFile(), Level()
    local G = E.Gear
    local by, low = {}, {}
    for group, slots in pairs(GL.GROUP_SLOTS) do
        by[group] = {}
        for _, s in ipairs(slots) do
            local link = GetInventoryItemLink and P(GetInventoryItemLink("player", s))
            local score = 0
            if link then score = (G and G.Score and G:Score(link, class, level)) or 0 end
            if link then
                local id = tonumber(link:match("item:(%d+)"))
                by[group][#by[group] + 1] = { id = id, link = link, score = score, slot = group }
            end
            if not low[group] or score < low[group] then low[group] = score end
        end
    end
    return by, low
end

local function RecName(r) return r.link or r.name or E:ItemName(r.id) end

---------------------------------------------------------------------------
-- The parts
---------------------------------------------------------------------------
function GL:PlanCommand(arg)
    local id = FindItem(arg)
    if not id then return E:Print(L["Which item? /ag character lab plan <item> (shift-click it, its ID or its name)."]) end
    WithItems({ id }, function()
        local lines = GL.PlanLines(E:ItemName(id), Paths(id), GL.Look())
        CH().Show("GearLabPlan", L["What it takes"], lines)
    end)
end

function GL.CostLines(name, paths, look)
    local out = { name }
    if #paths == 0 then out[2] = "  " .. L["No way to get it is in the add-on's data."]; return out end
    for i, p in ipairs(paths) do
        if i > 6 then break end
        local c = GL.Cost(p, look)
        out[#out + 1] = ("%d. %s: %s"):format(i, p.text, GL.CostText(c))
        for _, n in ipairs(c.notes) do out[#out + 1] = "     " .. n end
    end
    out[#out + 1] = L["Estimates come from your own prices, runs and pace; they change as you play."]
    return out
end

function GL:CostCommand(arg)
    local id = FindItem(arg)
    if not id then return E:Print(L["Which item? /ag character lab cost <item>."]) end
    WithItems({ id }, function()
        CH().Show("GearLabCost", L["What it costs"], GL.CostLines(E:ItemName(id), Paths(id), GL.Look()))
    end)
end

-- With the pool loaded: fn(records).
function GL:WithPool(fn)
    if not (InCombatLockdown and InCombatLockdown()) then
        local DD, PD = E.DungeonData, E.ProfData
        if DD then pcall(DD.Extras, DD, true) end
        if PD and PD.Ensure then pcall(PD.Ensure, PD) end
    end
    local pool = self:Pool()
    WithItems(GL.PoolIds(pool), function() fn(GL.Records(pool), pool) end)
end

local function LastsText(item, nextUp, levels, outdated)
    if outdated then
        return (L["%s is better already (%s)."]):format(RecName(outdated), outdated.how or "?")
    end
    if nextUp then
        return (L["about %d levels: %s from level %d (%s)."]):format(levels, RecName(nextUp), nextUp.at, nextUp.how or "?")
    end
    return (L["at least %d levels: no better one is in the add-on's data that far."]):format(levels)
end

function GL:LastsCommand(arg)
    local id = arg ~= "" and FindItem(arg) or nil
    if arg ~= "" and not id then return E:Print(L["Which item? /ag character lab lasts [item]."]) end
    local level = Level()
    self:WithPool(function(recs)
        local out = { (L["How long it stays useful (%s: the level of the next better item the add-on knows for the slot)."]):format(Label(GL.ESTIMATE)) }
        local horizon = level + GL.AHEAD
        if id then
            local r = GL.Record(id, nil)
            if not r then out[#out + 1] = L["That item isn't one you can wear, or it's still loading: try again in a moment."]
            else
                local nextUp, levels, outdated = GL.NextUpgrade(r, recs, level, horizon)
                out[#out + 1] = RecName(r) .. ": " .. LastsText(r, nextUp, levels, outdated)
            end
        else
            local worn = GL.Worn()
            for _, g in ipairs(GL.GROUP_ORDER) do
                for _, w in ipairs(worn[g] or {}) do
                    local r = { id = w.id, slot = g, score = w.score, at = level }
                    local nextUp, levels, outdated = GL.NextUpgrade(r, recs, level, horizon)
                    out[#out + 1] = ("%s, %s: %s"):format(GL.GROUP_LABEL[g], w.link, LastsText(r, nextUp, levels, outdated))
                end
            end
            if #out == 1 then out[#out + 1] = L["You aren't wearing anything to weigh."] end
        end
        CH().Show("GearLabLasts", L["How long gear lasts"], out)
    end)
end

function GL:InsteadCommand(arg)
    local id = FindItem(arg)
    if not id then return E:Print(L["Which item? /ag character lab instead <item>."]) end
    local level = Level()
    self:WithPool(function(recs)
        local paths = Paths(id)
        local best = paths[1]
        local target = GL.Record(id, best and best.lo, best and best.kind, best and best.text)
        local out = {}
        if not target then
            out[1] = L["That item isn't one you can wear, or it's still loading: try again in a moment."]
        else
            target.rank = best and best.rank or 9
            out[1] = (L["%s (%s). Easier items for the slot that come within %d%% of it:"]):format(RecName(target), target.how or L["no known way"], math.floor(GL.SHARE * 100))
            local alts = GL.Alternatives(target, recs)
            for i, a in ipairs(alts) do
                if i > GL.SHOW then out[#out + 1] = "  " .. (L["... and %d more."]):format(#alts - GL.SHOW); break end
                local share = target.score > 0 and math.floor(a.score / target.score * 100 + 0.5) or 100
                out[#out + 1] = ("  %s: %d%%, %s%s"):format(RecName(a), share, a.how or "?",
                    a.at > level and (" " .. (L["(from level %d)"]):format(a.at)) or "")
            end
            if #alts == 0 then out[#out + 1] = "  " .. L["None in the add-on's data."] end
        end
        CH().Show("GearLabInstead", L["Easier items"], out)
    end)
end

function GL:WeaponsCommand()
    local level = Level()
    self:WithPool(function(recs)
        local _, low = GL.Worn()
        local road = GL.Roadmap(recs, low, GL.WEAPON_GROUPS)
        local out = { (L["Weapon upgrades as you level, each better than the last (%s: from route rewards, dungeon drops, crafts and your lists)."]):format(Label(GL.ESTIMATE)) }
        for _, g in ipairs(GL.WEAPON_GROUPS) do
            local list = road[g]
            if #list > 0 then
                out[#out + 1] = CH().Head(GL.GROUP_LABEL[g])
                local prev = low[g] or 0
                for _, r in ipairs(list) do
                    local gain = prev > 0 and (L["+%d%%"]):format(math.floor((r.score - prev) / prev * 100 + 0.5)) or L["new"]
                    out[#out + 1] = ("  %s %d: %s (%s) - %s"):format(L["level"], r.at, RecName(r), gain, r.how or "?")
                    prev = r.score
                end
            end
        end
        if #out == 1 then out[#out + 1] = (L["No better weapon for you is in the add-on's data up to level %d."]):format(level + GL.AHEAD) end
        CH().Show("GearLabWeapons", L["Weapon roadmap"], out)
    end)
end

-- Items of a loadout: a gear set's items or what you wear.
function GL.LoadoutIds(word)
    if tostring(word):lower() == "worn" then
        local ids = {}
        if GetInventoryItemID then
            for s = 1, 18 do local id = tonumber(P(GetInventoryItemID("player", s))); if id then ids[#ids + 1] = id end end
        end
        return ids, L["what you wear"]
    end
    local GP = E.GearPaths
    local set = GP and GP.FindSet(GP:Sets(), word)
    if not set then return nil end
    local ids = {}
    for _, id in ipairs(set.items) do ids[#ids + 1] = id end
    return ids, set.name
end

function GL.CompareLines(na, nb, rows, ta, tb, name)
    local out = { (L["%s against %s, with %s:"]):format(na, nb, name) }
    for _, r in ipairs(rows) do
        local function Names(ids)
            local t = {}
            for _, id in ipairs(ids) do t[#t + 1] = E:ItemName(id) end
            return #t > 0 and table.concat(t, ", ") or "-"
        end
        local mark = r.sa > r.sb and "<" or r.sb > r.sa and ">" or "="
        out[#out + 1] = ("  %s: %s (%.1f) %s %s (%.1f)"):format(GL.GROUP_LABEL[r.slot], Names(r.a), r.sa, mark, Names(r.b), r.sb)
    end
    local diff = ta > 0 and math.floor((tb - ta) / ta * 100 + 0.5) or nil
    out[#out + 1] = (L["Total: %.1f against %.1f%s"]):format(ta, tb, diff and (" (" .. (diff >= 0 and "+" or "") .. diff .. "%)") or "")
    out[#out + 1] = L["Scores weigh each item's stats; set bonuses and effects on use aren't counted."]
    return out
end

function GL:CompareCommand(arg)
    local C = CH()
    local a, rest = C.Split(arg)
    local b, more = C.Split(rest)
    local profileName = more:match("^as%s+(%S+)")
    local ia, na = GL.LoadoutIds(a)
    local ib, nb = GL.LoadoutIds(b)
    if not ia or not ib or a == "" or b == "" then
        return E:Print(L["Compare two loadouts: /ag character lab compare <set or worn> <set or worn> [as <profile>]."])
    end
    local GPR = E.GearProfiles
    local profile = profileName and GPR and GPR.Find(GPR.Store(), profileName)
    if profileName and not profile then return E:Print((L["No scoring profile called %s."]):format(profileName)) end
    local all = {}
    for _, id in ipairs(ia) do all[#all + 1] = id end
    for _, id in ipairs(ib) do all[#all + 1] = id end
    WithItems(all, function()
        local function Run()
            local function Recs(ids)
                local out = {}
                for _, id in ipairs(ids) do
                    local name, link, _, loc = ItemInfo(id)
                    local slot = loc and GL.GROUP[loc]
                    if link and slot then
                        local G = E.Gear
                        out[#out + 1] = { id = id, slot = slot, score = (G and G:Score(link, ClassFile(), Level())) or 0,
                            twoHand = loc == "INVTYPE_2HWEAPON" or nil }
                    end
                end
                return out
            end
            return Recs(ia), Recs(ib)
        end
        local ra, rb
        if profile then ra, rb = GPR.With(profile, Run) else ra, rb = Run() end
        local rows, ta, tb = GL.CompareLoadouts(ra, rb)
        local scoring = profile and profile.name or (GPR and GPR.Active() and GPR.Active().name) or L["your class's usual weights"]
        C.Show("GearLabCompare", L["Loadouts compared"], GL.CompareLines(na, nb, rows, ta, tb, scoring))
    end)
end

-- What you want: { [itemId] = why }.
function GL.WantedItems()
    local out = {}
    local DG, GP, G = E.DungeonGear, E.GearPaths, E.Goals
    for id in pairs(DG and DG.Wishes and DG.Wishes() or {}) do out[id] = "wishlist" end
    for _, s in ipairs(GP and GP:Sets() or {}) do
        for _, id in ipairs(s.items) do if GP.State(id) == "missing" then out[id] = out[id] or ("set " .. s.name) end end
    end
    for _, g in ipairs(G and G.List and G.List() or {}) do
        if g.kind == "item" and tonumber(g.what) then out[tonumber(g.what)] = out[tonumber(g.what)] or "goal" end
    end
    return out
end

-- From your quest log: choices and fixed rewards as item id sets, or nil.
local function Exact(q)
    local QF = E.QuestForecast
    local r = QF and QF.FromLog and QF.FromLog(q)
    if not r then return nil end
    local out = { choices = {}, fixed = {} }
    local function Id(link) return tonumber(tostring(link):match("item:(%d+)")) end
    for _, l in ipairs(r.choices) do local id = Id(l); if id then out.choices[id] = true end end
    for _, l in ipairs(r.items) do local id = Id(l); if id then out.fixed[id] = true end end
    return out
end

function GL.ConflictLines(list)
    local out = {}
    for _, c in ipairs(list) do
        local names = {}
        for _, id in ipairs(c.items) do names[#names + 1] = E:ItemName(id) end
        local sure = Label(c.sure and GL.SURE or GL.ESTIMATE)
        if c.kind == "choice" then
            out[#out + 1] = (L["%s: %s are offered by one quest; you can take only one (%s)."]):format(Title(c.quests[1]), table.concat(names, " and "), sure)
        elseif c.kind == "excl" then
            out[#out + 1] = (L["%s (%s) and %s (%s): the quests rule each other out, so you can have only one (%s)."]):format(
                names[1], Title(c.quests[1]), names[2], Title(c.quests[2]), sure)
        elseif c.kind == "plan" then
            out[#out + 1] = (L["%s: your reward plan takes %s, but your lists want %s (%s). /ag rewards plan, or pick by hand."]):format(
                Title(c.quests[1]), E:ItemName(c.planned), names[1], sure)
        end
    end
    if #out == 0 then out[1] = L["No conflicts: the items on your wishlist, gear sets and goals don't compete for one quest's reward."] end
    return out
end

function GL:ConflictsCommand()
    if not E.GuideRewardIndex and E.ReferenceWorld and E.ReferenceWorld.Load and not (InCombatLockdown and InCombatLockdown()) then
        pcall(E.ReferenceWorld.Load, E.ReferenceWorld, "AetherGuide_Rewards")
    end
    local QG = E.QuestGraph
    local plan = AetherGuideCharDB and AetherGuideCharDB.rewardPlan or {}
    local list = GL.Conflicts(GL.WantedItems(), E.GuideRewardIndex or {},
        function(q) return QG and QG.RulesOut and QG:RulesOut(q) or {} end, plan, Exact)
    CH().Show("GearLabConflicts", L["Reward conflicts"], GL.ConflictLines(list))
end

-- Rows for worth: wanted items and the upgrades the pool has near your level.
function GL:WorthCommand()
    local level = Level()
    self:WithPool(function(recs)
        local _, low = GL.Worn()
        local look = GL.Look()
        local wanted = GL.WantedItems()
        local rows = {}
        for _, r in ipairs(recs) do
            local cur = low[r.slot] or 0
            if (wanted[r.id] or r.at <= level + 3) and Better(r.score, cur) then
                local _, lasts = GL.NextUpgrade(r, recs, level, level + GL.AHEAD)
                local paths = Paths(r.id)
                local cheapest
                for _, p in ipairs(paths) do
                    local c = GL.Cost(p, look)
                    if (c.gold or c.minutes) and (not cheapest or (c.minutes or 0) + (c.gold or 0) / 10000 < (cheapest.minutes or 0) + (cheapest.gold or 0) / 10000) then
                        cheapest = c; cheapest.text = p.text
                    end
                end
                rows[#rows + 1] = { id = r.id, rec = r, gain = r.score - cur, lasts = lasts,
                    gold = cheapest and cheapest.gold, minutes = cheapest and cheapest.minutes, cost = cheapest,
                    how = cheapest and cheapest.text or r.how }
            end
        end
        local MT = E.MoneyTrend
        local gph = MT and MT.PerHour and MT:PerHour() or nil
        if gph and gph <= 0 then gph = nil end
        GL.Worth(rows, gph)
        local out = { (L["Upgrades by what they give for what they cost (%s): gain x levels it lasts, per hour of time and gold."]):format(Label(GL.ESTIMATE)) }
        if not gph then out[#out + 1] = L["Gold isn't turned into time until the add-on has seen how much you earn an hour."] end
        for i, r in ipairs(rows) do
            if i > GL.SHOW then out[#out + 1] = "  " .. (L["... and %d more."]):format(#rows - GL.SHOW); break end
            local cost = r.cost and GL.CostText(r.cost) or L["no cost in the data"]
            out[#out + 1] = ("%d. %s (%s): +%.1f for about %d levels; %s; %s"):format(i, RecName(r.rec), GL.GROUP_LABEL[r.rec.slot],
                r.gain, r.lasts, tostring(r.how or "?"), cost)
        end
        if #rows == 0 then out[#out + 1] = L["No upgrade near your level is in the add-on's data."] end
        CH().Show("GearLabWorth", L["Upgrades worth it"], out)
    end)
end

---------------------------------------------------------------------------
-- /ag character lab
---------------------------------------------------------------------------
GL.PARTS = {
    { word = "plan", help = L["what an item takes: quests, boss, crafting, materials (plan <item>)"] },
    { word = "compare", help = L["two loadouts slot by slot (compare <set or worn> <set or worn> [as <profile>])"] },
    { word = "cost", help = L["gold and time for each way to an item (cost <item>)"] },
    { word = "lasts", help = L["how many levels your gear or an item stays useful (lasts [item])"] },
    { word = "instead", help = L["easier items that come close to one that's hard to get (instead <item>)"] },
    { word = "enchants", help = L["the enchants the data documents for what you wear (enchants [slot])"] },
    { word = "weapons", help = L["weapon upgrades you can reach as you level"] },
    { word = "profile", help = L["your own stat weights by activity (profile help)"] },
    { word = "conflicts", help = L["wanted items you can't all have from quest rewards"] },
    { word = "worth", help = L["upgrades by gain, how long they last and what they cost"] },
}

function GL:Run(arg)
    local C = CH()
    local word, rest = C.Split(arg)
    if word == "plan" then return self:PlanCommand(rest)
    elseif word == "cost" then return self:CostCommand(rest)
    elseif word == "lasts" then return self:LastsCommand(rest)
    elseif word == "instead" then return self:InsteadCommand(rest)
    elseif word == "weapons" then return self:WeaponsCommand()
    elseif word == "compare" then return self:CompareCommand(rest)
    elseif word == "conflicts" then return self:ConflictsCommand()
    elseif word == "worth" then return self:WorthCommand()
    elseif word == "enchants" then
        local GE = E.GearEnchants
        return GE and C.Show("GearLabEnchants", L["Enchants"], GE:Lines(rest ~= "" and rest:lower() or nil))
    elseif word == "profile" then
        local GPR = E.GearProfiles
        return GPR and GPR.Command(rest)
    end
    local rows = { L["Equipment lab: /ag character lab <part>"] }
    for _, p in ipairs(GL.PARTS) do
        rows[#rows + 1] = { text = ("  %s: %s"):format(p.word, p.help), onClick = function() GL:Run(p.word) end }
    end
    C.Show("GearLab", L["Equipment lab"], rows)
end

local function OnHub()
    local C = CH()
    if not C then return end
    C:Add("lab", function(arg) GL:Run(arg) end,
        L["the equipment lab: plan, compare, cost, lasts, instead, enchants, weapons, profile, conflicts, worth"], L["Equipment lab"])
end
OnHub()
