-- AetherGuide/DungeonPrep.lua
-- 7.0 phase 06: getting ready for a dungeon or raid, on top of the 6.0
-- briefing (DungeonBriefing), the boss cards (DungeonAtlas, RoleCards), the
-- raid checklists and consumables (RaidChecklist, Consumables) and group
-- sync (DungeonSync).
--   * Encounter preparation preview (7052): before you go in, one boss's
--     documented requirements against what you have: bosses before it,
--     the quests that need it, your role's tactics and checklist, wishlist
--     drops, your record and what's left to sort out.
--       /ag encounter prep [boss]   (any walkthrough's boss, by name)
--   * Dungeon role readiness (7054): how ready you are as a tank, a healer
--     and a damage dealer, each scored on its own (repairs, bags, food,
--     drinks, ammo, tactics, raid supplies, the raid checklist).
--       /ag role ready [dungeon]
--   * Consumable requirement planner (7055): a list of what to bring for
--     the encounters you pick: food, drinks, ammo, the pack's notes, raid
--     supplies for your role and each boss's checklist.
--       /ag briefing bring [dungeon][: boss, boss]
--   * Group preparation checklist (7059): with "Share preparation with your
--     group" on, a short summary (role, level, repairs, bags, food, drinks,
--     ammo, quests) goes to group members who use AetherGuide on a ready
--     check or when you ask, and theirs comes back. Off until you turn it on.
--       /ag groupsync prep [send|on|off]
-- Message (Comms.lua, the group channel only):
--   WP:1^iid^role^level^known^ok^met^total   your summary (bit masks, below)
--   WP:1^?                                   "send me yours"
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local DD = E.DungeonData
if not DD then return end

local DP = {}
E.DungeonPrep = DP
E.ActivityPages = E.ActivityPages or {}

DP.LOW_DURABILITY = 50    -- percent, as the briefing uses
DP.TANK_DURABILITY = 75   -- a tank takes the hits: repair sooner
DP.FEW_SLOTS = 4
DP.ROLES = { "tank", "healer", "damage" }
-- Consumables pack rows name endgame roles.
DP.PACK_ROLES = { tank = { tank = true }, healer = { healer = true }, damage = { melee = true, caster = true } }

local function Name(g) return g and (g.dungeon or g.title) or "?" end
local function Lower(s) return type(s) == "string" and s:lower() or "" end
local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Say(text) DD.Say(text) end
local function Now() return (time and time()) or 0 end
local function Mark(ok) return ok and E:ThemeText("|cff66ff99[x]|r ") or "[ ] " end
local function Format(s)
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(s) end
    return tostring(math.floor((tonumber(s) or 0) / 60)) .. "m"
end
local function Open(page)
    if E.Adaptive and E.Adaptive.Open then E.Adaptive:Open(page) end
end
local function IsRaid(g)
    return type(g) == "table" and (g.purpose == "raid_walkthrough" or (tonumber(g.raidSize) or 0) > 5)
end

local function Have(id)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not get then return nil end
    local ok, n = pcall(get, id, false)
    n = ok and E.Plain(n) or nil
    return type(n) == "number" and n or nil
end

---------------------------------------------------------------------------
-- The facts (live)
---------------------------------------------------------------------------
-- What the checks read for a walkthrough: { level, minLevel, maxLevel, raid,
-- durability, freeSlots, notes, supplies, wants, food, water, low,
-- cards = { [role] = n }, bosses, tankNotes, take, consumables = { [role] =
-- { rows } }, checklist = { [role] = { done, total, boss } } }.
function DP:Facts(g, bossIndex)
    local f = { level = DD.Level(), minLevel = tonumber(g.minLevel), maxLevel = tonumber(g.maxLevel), raid = IsRaid(g),
        bosses = #(g.bosses or {}), cards = { tank = 0, healer = 0, damage = 0 }, consumables = {}, checklist = {}, notes = {} }
    local DC = E.DungeonCompanion
    if DC and DC.BringFacts then
        local ok, bf = pcall(DC.BringFacts, DC, g)
        if ok and bf then f.durability, f.freeSlots, f.notes = bf.durability, bf.freeSlots, bf.notes or {} end
    end
    local SU, Shop = E.Supplies, E.Shopping
    if SU and Shop then
        f.supplies = true
        f.wants = {}
        for _, kind in ipairs({ "food", "water" }) do
            local ok, w = pcall(Shop.Wants, Shop, kind)
            f.wants[kind] = ok and w and true or false
        end
        local ok, short = pcall(SU.FoodWater, SU)
        for _, x in ipairs(ok and short or {}) do f[x.kind] = { have = x.have, target = x.target } end
        local ok2, low = pcall(SU.LowAmmoReagents, SU)
        f.low = {}
        for _, x in ipairs(ok2 and low or {}) do f.low[#f.low + 1] = ("%s (%d)"):format(x.name or "?", x.have or 0) end
    end
    local RC = E.RoleCards
    for _, b in ipairs(g.bosses or {}) do
        local card = RC and RC:Card(g, b.npcId)
        local tac = type(b.tactics) == "table" and b.tactics or nil
        for _, r in ipairs(DP.ROLES) do
            if (card and card[r]) or (tac and tac[r]) then f.cards[r] = f.cards[r] + 1 end
        end
    end
    local x = DD:Extras()
    local iid = tonumber(g.instanceId)
    f.tankNotes = #(x and x.tank and x.tank[iid] or {})
    if DC and g.id then
        local ok, quests = pcall(DC.Quests, DC, g, false)
        if ok then f.take = DC.Count(quests).take or 0 end
    end
    -- Raid supplies for each role, from the Endgame pack.
    local data = g.id and E:PackData("consumables")[g.id]
    local CP = E.Consumables
    if type(data) == "table" and CP and CP.ForRoles then
        for _, r in ipairs(DP.ROLES) do
            local rows = {}
            for _, row in ipairs(data.items or {}) do
                if CP.ForRoles(row, DP.PACK_ROLES[r]) then
                    rows[#rows + 1] = { id = row.id, n = row.n or 1, have = Have(row.id), why = row.why, src = row.src }
                end
            end
            f.consumables[r] = rows
        end
    end
    -- The raid checklist of the boss (or the next one up), per role.
    local RCL = E.RaidChecklist
    local boss = bossIndex and g.bosses and g.bosses[bossIndex]
    if not boss and E.RaidTactics then boss = E.RaidTactics:NextBoss(g) end
    if RCL and type(boss) == "table" and type(boss.checklist) == "table" then
        local ticks = RCL:Ticks(boss.npcId or boss.name)
        for _, r in ipairs(DP.ROLES) do
            local lines = RCL.Lines(boss.checklist, r)
            local done, total = RCL.Count(lines, ticks, Now())
            f.checklist[r] = { done = done, total = total, boss = boss.name, lines = lines, ticks = ticks }
        end
    end
    return f
end

---------------------------------------------------------------------------
-- 7054 Role readiness (pure)
---------------------------------------------------------------------------
local ROLE_NAMES = DD.ROLE_NAMES

-- The checks for one role: { { key, text, ok } }; ok nil is information
-- that doesn't count. Pure on the facts.
function DP.RoleChecks(f, role)
    local out = {}
    local function add(key, ok, text) out[#out + 1] = { key = key, ok = ok, text = text } end
    if f.minLevel then
        local lo, hi = f.minLevel, f.maxLevel or f.minLevel
        if f.level >= lo then add("level", true, (L["Level %d: in range (%d to %d)."]):format(f.level, lo, hi))
        else add("level", false, (L["Level %d: under its range (%d to %d)."]):format(f.level, lo, hi)) end
    end
    if f.durability then
        local want = role == "tank" and DP.TANK_DURABILITY or DP.LOW_DURABILITY
        add("repair", f.durability >= want, (L["Gear at %d%% (%d%% or more as %s)."]):format(f.durability, want, ROLE_NAMES[role]))
    end
    if f.freeSlots then
        add("bags", f.freeSlots > DP.FEW_SLOTS, (L["%d free bag slots."]):format(f.freeSlots))
    end
    if f.supplies then
        if f.wants and f.wants.food then
            add("food", not f.food, f.food and (L["Food: %d of the %d you keep."]):format(f.food.have, f.food.target) or L["Food: stocked."])
        end
        -- Drinks matter most to a healer: they count for every role that keeps them.
        if f.wants and f.wants.water then
            local text = f.water and (L["Drinks: %d of the %d you keep."]):format(f.water.have, f.water.target) or L["Drinks: stocked."]
            if role == "healer" and f.water then text = text .. " " .. L["A healer drinks after most pulls."] end
            add("water", not f.water, text)
        end
        if f.low and #f.low > 0 then add("ammo", false, (L["Low on %s."]):format(table.concat(f.low, ", ")))
        elseif f.low then add("ammo", true, L["Ammo and reagents: stocked."]) end
    end
    if f.take and f.take > 0 then
        add("quests", false, (L["%d of its quests still to take before you go in."]):format(f.take))
    elseif f.take then
        add("quests", true, L["Its quests: nothing left to take."])
    end
    local rows = f.consumables and f.consumables[role]
    if rows and #rows > 0 then
        local got = 0
        for _, r in ipairs(rows) do if (r.have or 0) >= (r.n or 1) then got = got + 1 end end
        add("supplies", got == #rows, (L["Raid supplies for %s: %d of %d (/ag consumables)."]):format(ROLE_NAMES[role], got, #rows))
    end
    local cl = f.checklist and f.checklist[role]
    if cl and cl.total > 0 then
        add("checklist", cl.done == cl.total, (L["Checklist for %s: %d of %d ticked (/ag raidcheck)."]):format(cl.boss or "?", cl.done, cl.total))
    end
    if f.bosses and f.bosses > 0 then
        add("cards", nil, (L["Tactics for %s: %d of %d bosses (/ag bosscard)."]):format(ROLE_NAMES[role], f.cards and f.cards[role] or 0, f.bosses))
    end
    if role == "tank" and (f.tankNotes or 0) > 0 then
        add("pulls", nil, (L["Pull plan: %d notes for tanks (/ag tanktips)."]):format(f.tankNotes))
    end
    return out
end

-- Met and counted checks. Pure.
function DP.Score(checks)
    local met, total = 0, 0
    for _, c in ipairs(checks) do
        if c.ok ~= nil then
            total = total + 1
            if c.ok then met = met + 1 end
        end
    end
    return met, total
end

-- Your role first, then the others.
function DP.RoleOrder(mine)
    local out = { mine }
    for _, r in ipairs(DP.ROLES) do if r ~= mine then out[#out + 1] = r end end
    return out
end

function DP:RoleLines(g)
    local f = self:Facts(g)
    local out = {}
    for _, r in ipairs(DP.RoleOrder(DD:Role())) do
        local checks = DP.RoleChecks(f, r)
        local met, total = DP.Score(checks)
        out[#out + 1] = { head = true, text = (L["As %s: %d of %d ready"]):format(ROLE_NAMES[r], met, total), role = r }
        for _, c in ipairs(checks) do
            out[#out + 1] = { text = "  " .. (c.ok == nil and "    " or Mark(c.ok)) .. c.text }
        end
    end
    return out
end

E.ActivityPages.roleready = function(page, rows, open)
    local iid = tonumber(tostring(page):match("^roleready:(%d+)"))
    local g = iid and DD:Walkthroughs()[iid] or DD:Current()
    if not g then Row(rows, L["Pick a dungeon walkthrough, or stand on a step on the way to one."]) return end
    DD:Extras(true)
    Row(rows, (L["‹ %s"]):format(Name(g)), function() open("instance:" .. g.instanceId) end)
    Row(rows, (L["Role readiness for %s (from your bags and gear)"]):format(Name(g)))
    for _, l in ipairs(DP:RoleLines(g)) do Row(rows, l.text) end
    Row(rows, (L["Your role: %s. /ag role tank, healer or damage changes it."]):format(ROLE_NAMES[DD:Role()]))
end

-- /ag role ready [dungeon] (DungeonData.lua hands it here).
function DP:ShowRoles(rest)
    DD:Extras(true)
    rest = Trim(rest)
    local g = rest ~= "" and DD:GuideFor(rest) or DD:Current()
    if not g then return Say(L["which dungeon? Type /ag role ready <dungeon>."]) end
    Say((L["role readiness for %s:"]):format(Name(g)))
    for _, l in ipairs(self:RoleLines(g)) do AetherGuide.Out("  " .. l.text) end
end

---------------------------------------------------------------------------
-- 7052 Encounter preparation preview
---------------------------------------------------------------------------
-- The preview as lines and the count of requirements met. Pure on p:
-- { name, index, count, where, floor, before = { names still up },
--   quests = { { title, state } }, role, card, tactics = { all, mine },
--   checklist = { { text, ok } }, wishes = { names }, kills, avg, checks }.
local QUEST_OK = { log = true, ready = true, done = true }
local QUEST_TEXT = { log = L["in your log"], ready = L["ready to hand in"], done = L["done"], take = L["take it before you go in"],
    later = L["not yet at your level"] }

function DP.PreviewLines(p, fmt)
    fmt = fmt or Format
    local out, met, total = {}, 0, 0
    local function req(ok, text)
        total = total + 1
        if ok then met = met + 1 end
        out[#out + 1] = Mark(ok) .. text
    end
    local head = (L["%s, boss %d of %d"]):format(p.name or "?", p.index or 0, p.count or 0)
    if p.down then head = head .. " " .. L["(down)"] end
    out[#out + 1] = head
    if p.where then out[#out + 1] = (L["Where: %s"]):format(p.where) end
    if p.floor then out[#out + 1] = (L["Floor: %s"]):format(p.floor) end
    if p.before and #p.before > 0 then
        out[#out + 1] = (L["On the way, still up: %s (walkthrough order)."]):format(table.concat(p.before, ", "))
    elseif (p.index or 1) > 1 then
        out[#out + 1] = L["No boss before it is still up."]
    end
    if p.tactics and p.tactics.all then out[#out + 1] = (L["Everyone: %s"]):format(p.tactics.all) end
    if p.card then out[#out + 1] = (L["As %s: %s"]):format(p.role or "?", p.card)
    else out[#out + 1] = L["No tactics for your role on this boss yet."] end
    for _, q in ipairs(p.quests or {}) do
        req(QUEST_OK[q.state] == true, (L["Quest: %s (%s)"]):format(q.title or "?", QUEST_TEXT[q.state] or q.state))
    end
    for _, c in ipairs(p.checklist or {}) do req(c.ok, c.text) end
    for _, c in ipairs(p.checks or {}) do
        if c.ok ~= nil then req(c.ok, c.text) end
    end
    if p.wishes and #p.wishes > 0 then out[#out + 1] = (L["Wishlist drops: %s"]):format(table.concat(p.wishes, ", ")) end
    if (p.kills or 0) > 0 then
        out[#out + 1] = p.avg and (L["You've killed it %d times, about %s into the run."]):format(p.kills, fmt(p.avg))
            or (L["You've killed it %d times."]):format(p.kills)
    else
        out[#out + 1] = L["Not in your saved runs yet."]
    end
    table.insert(out, 2, (L["Ready: %d of %d checks met."]):format(met, total))
    return out, met, total
end

function DP:Preview(g, i)
    local b = g.bosses and g.bosses[i]
    if not b then return nil end
    local iid = tonumber(g.instanceId)
    local WT, DA = E.Walkthrough, E.DungeonAtlas
    local role = DD:Role()
    local p = { name = b.name, index = i, count = #g.bosses, role = ROLE_NAMES[role], where = b.where and L[b.where] or nil,
        down = WT and WT:IsKilled(g, i) or false, before = {}, quests = {}, checklist = {}, wishes = {} }
    if DA then
        local _, floor = DA.FloorOf(DA.Floors(iid), b.name)
        p.floor = floor and floor.name
    end
    for k = 1, i - 1 do
        if not (WT and WT:IsKilled(g, k)) then p.before[#p.before + 1] = g.bosses[k].name or "?" end
    end
    local RC = E.RoleCards
    local card = RC and RC:Card(g, b.npcId)
    local tac = type(b.tactics) == "table" and b.tactics or nil
    p.card = (card and card[role]) or (tac and tac[role]) or nil
    p.tactics = { all = tac and tac.all or nil }
    -- The quests that need it: the walkthrough's quest steps naming it, with their state.
    local DC = E.DungeonCompanion
    local states = {}
    if DC then
        local ok, quests = pcall(DC.Quests, DC, g, false)
        for _, q in ipairs(ok and quests or {}) do states[q.questId] = q end
    end
    local bname, seen = Lower(b.name), {}
    for _, s in ipairs(g.steps or {}) do
        local q = type(s) == "table" and tonumber(s.questId)
        if q and not seen[q] and s.action == "COMPLETE" and bname ~= "" and Lower(s.note):find(bname, 1, true) and E:IsStepApplicable(s) then
            seen[q] = true
            local info = states[q]
            if info then p.quests[#p.quests + 1] = { title = info.title, state = info.state } end
        end
    end
    local f = self:Facts(g, i)
    local cl = f.checklist[role]
    if cl then
        for _, l in ipairs(cl.lines or {}) do
            local at = cl.ticks and cl.ticks[l.key]
            local ok = at ~= nil and Now() - at < ((E.RaidChecklist and E.RaidChecklist.KEEP) or 0)
            p.checklist[#p.checklist + 1] = { text = l.text, ok = ok }
        end
        f.checklist[role] = nil -- listed line by line above
    end
    f.take = nil -- the quests that need this boss are listed above
    p.checks = DP.RoleChecks(f, role)
    local DG = E.DungeonGear
    if DG and E:GetSetting("lootWishlist") ~= false then
        for _, id in ipairs(DG:ForBoss(iid, b.npcId)) do p.wishes[#p.wishes + 1] = E:ItemName(id) or ("#" .. id) end
        for _, id in ipairs(type(b.loot) == "table" and b.loot or {}) do
            if DG:IsWished(id) then p.wishes[#p.wishes + 1] = E:ItemName(id) or ("#" .. id) end
        end
    end
    if DA then p.kills, p.avg = DA.Record(AetherGuideCharDB and AetherGuideCharDB.dungeonRuns, iid, b.name) end
    return DP.PreviewLines(p, Format)
end

-- The boss asked for: in the dungeon you're in or on first, then any walkthrough.
function DP.FindBoss(want)
    want = Lower(Trim(want))
    local cur = DD:Current()
    local WT = E.Walkthrough
    if want == "" then
        if not cur then return nil end
        for i = 1, #(cur.bosses or {}) do if not (WT and WT:IsKilled(cur, i)) then return cur, i end end
        return cur, 1
    end
    local function find(g)
        for i, b in ipairs(g and g.bosses or {}) do
            if Lower(b.name) == want or Lower(b.encounterName) == want then return i end
        end
        for i, b in ipairs(g and g.bosses or {}) do
            if Lower(b.name):find(want, 1, true) then return i end
        end
    end
    local i = find(cur)
    if i then return cur, i end
    local ids = {}
    for iid in pairs(DD:Walkthroughs()) do ids[#ids + 1] = iid end
    table.sort(ids)
    for _, iid in ipairs(ids) do
        local g = DD:Walkthroughs()[iid]
        i = find(g)
        if i then return g, i end
    end
end

E.ActivityPages.prep = function(page, rows, open)
    local iid, i = tostring(page):match("^prep:(%d+):(%d+)$")
    local g = iid and DD:Walkthroughs()[tonumber(iid)]
    i = tonumber(i)
    if not (g and i and g.bosses and g.bosses[i]) then Row(rows, L["Pick a dungeon walkthrough first."]) return end
    DD:Extras(true)
    Row(rows, (L["‹ Boss card for %s"]):format(g.bosses[i].name or "?"), function() open("card:" .. g.instanceId .. ":" .. i) end)
    Row(rows, L["Preparation preview (documented requirements and what you have)"])
    for _, line in ipairs((DP:Preview(g, i))) do Row(rows, line) end
    Row(rows, L["What to bring for it"], function() open("bring:" .. g.instanceId .. ":" .. i) end)
    if g.bosses[i + 1] then Row(rows, L["Next boss"], function() open("prep:" .. g.instanceId .. ":" .. (i + 1)) end) end
end

-- /ag encounter prep [boss] (DungeonAtlas.lua hands it here).
function DP:ShowPreview(rest)
    DD:Extras(true)
    local g, i = DP.FindBoss(rest)
    if not g then
        return Say(Trim(rest) ~= "" and (L["no boss called %s in the walkthroughs."]):format(Trim(rest))
            or L["which boss? Type /ag encounter prep <boss>."])
    end
    Open("prep:" .. g.instanceId .. ":" .. i)
    if not (E.Adaptive and E.Adaptive.Open) then
        for _, line in ipairs((self:Preview(g, i))) do AetherGuide.Out("  " .. line) end
    end
end

---------------------------------------------------------------------------
-- 7055 Consumable requirement planner
---------------------------------------------------------------------------
-- The list for the picked bosses: { { text, ok, tip } } (ok nil: a note).
-- f: the facts; picked = { boss tables }; role. Pure.
local BRING_WORDS = { "bring", "resist", "potion", "elixir", "flask", "antidote", "cure" }
function DP.BringItems(f, picked, role, name)
    name = name or function(id) return "#" .. tostring(id) end
    local out = {}
    local function add(text, ok, tip) out[#out + 1] = { text = text, ok = ok, tip = tip } end
    if f.durability then add((L["Repairs: gear at %d%%."]):format(f.durability), f.durability >= (role == "tank" and DP.TANK_DURABILITY or DP.LOW_DURABILITY)) end
    if f.freeSlots then add((L["Bag space: %d free slots."]):format(f.freeSlots), f.freeSlots > DP.FEW_SLOTS) end
    if f.supplies then
        if f.wants and f.wants.food then add(f.food and (L["Food: %d of the %d you keep."]):format(f.food.have, f.food.target) or L["Food: stocked."], not f.food) end
        if f.wants and f.wants.water then add(f.water and (L["Drinks: %d of the %d you keep."]):format(f.water.have, f.water.target) or L["Drinks: stocked."], not f.water) end
        if f.low and #f.low > 0 then add((L["Low on %s."]):format(table.concat(f.low, ", ")), false) end
    end
    for _, n in ipairs(f.notes or {}) do add(n, nil) end
    for _, r in ipairs(f.consumables and f.consumables[role] or {}) do
        local count = r.have and ("%d/%d"):format(r.have, r.n) or ("?/%d"):format(r.n)
        local text = ("%s %s"):format(count, name(r.id))
        if r.why then text = text .. ", " .. r.why end
        add(text, r.have ~= nil and r.have >= r.n, r.src and (L["Where to get it: %s"]):format(r.src) or nil)
    end
    for _, b in ipairs(picked or {}) do
        local cl = type(b.checklist) == "table" and b.checklist
        for _, key in ipairs({ "all", role }) do
            for _, text in ipairs(cl and cl[key] or {}) do add((L["For %s: %s"]):format(b.name or "?", text), nil) end
        end
        for _, text in ipairs(b.tips or {}) do add((L["For %s: %s"]):format(b.name or "?", text), nil) end
    end
    return out
end

-- The tips of a walkthrough about bringing something, by boss name. Pure.
function DP.BringTips(g, b)
    local out = {}
    local DA = E.DungeonAtlas
    local tips = DA and DA.TipsFor(g.tips, b.name) or {}
    for _, t in ipairs(tips) do
        local lt = t:lower()
        for _, w in ipairs(BRING_WORDS) do
            if lt:find(w, 1, true) then out[#out + 1] = t; break end
        end
    end
    return out
end

-- The bosses picked on the page: "1,3" -> { 1, 3 } (all when empty). Pure.
function DP.Picked(text, count)
    local out, seen = {}, {}
    for n in tostring(text or ""):gmatch("%d+") do
        n = tonumber(n)
        if n and n >= 1 and n <= (count or 0) and not seen[n] then seen[n] = true; out[#out + 1] = n end
    end
    table.sort(out)
    return out, seen
end

function DP:BringList(g, picks)
    local f = self:Facts(g)
    local bosses = {}
    for _, i in ipairs(picks) do
        local b = g.bosses[i]
        if b then bosses[#bosses + 1] = { name = b.name, checklist = b.checklist, tips = DP.BringTips(g, b) } end
    end
    local items = DP.BringItems(f, bosses, DD:Role(), function(id) return E:ItemName(id) or ("#" .. id) end)
    return items
end

E.ActivityPages.bring = function(page, rows, open)
    local iid, sel = tostring(page):match("^bring:(%d+):?([%d,]*)$")
    local g = iid and DD:Walkthroughs()[tonumber(iid)] or DD:Current()
    if not g then Row(rows, L["Pick a dungeon walkthrough, or stand on a step on the way to one."]) return end
    DD:Extras(true)
    local count = #(g.bosses or {})
    local picks, on = DP.Picked(sel, count)
    if #picks == 0 then for i = 1, count do picks[i] = i; on[i] = true end end
    Row(rows, (L["‹ %s"]):format(Name(g)), function() open("instance:" .. g.instanceId) end)
    Row(rows, (L["What to bring to %s as %s"]):format(Name(g), ROLE_NAMES[DD:Role()]))
    for _, it in ipairs(DP:BringList(g, picks)) do
        Row(rows, (it.ok == nil and "    " or Mark(it.ok)) .. it.text, nil, it.tip)
    end
    Row(rows, L["Encounters (click to add or leave out)"])
    for i, b in ipairs(g.bosses or {}) do
        local next = {}
        for k = 1, count do
            local want = on[k]
            if k == i then want = not want end
            if want then next[#next + 1] = k end
        end
        local target = #next > 0 and ("bring:" .. g.instanceId .. ":" .. table.concat(next, ",")) or ("bring:" .. g.instanceId)
        Row(rows, ("  %s%s"):format(Mark(on[i]), b.name or "?"), function() open(target) end)
    end
end

-- /ag briefing bring [dungeon][: boss, boss] (DungeonBriefing.lua hands it here).
function DP:ShowBring(rest)
    DD:Extras(true)
    local where, who = Trim(rest):match("^([^:]*):?(.*)$")
    where, who = Trim(where), Trim(who)
    local g = where ~= "" and DD:GuideFor(where) or DD:Current()
    if not g then return Say(L["which dungeon? Type /ag briefing bring <dungeon>."]) end
    local picks = {}
    for word in who:gmatch("[^,]+") do
        local w = Lower(Trim(word))
        for i, b in ipairs(g.bosses or {}) do
            if w ~= "" and Lower(b.name):find(w, 1, true) then picks[#picks + 1] = i; break end
        end
    end
    if #picks == 0 then for i = 1, #(g.bosses or {}) do picks[i] = i end end
    Say((L["what to bring to %s:"]):format(Name(g)))
    for _, it in ipairs(self:BringList(g, picks)) do AetherGuide.Out("  " .. (it.ok == nil and "" or Mark(it.ok)) .. it.text) end
end

---------------------------------------------------------------------------
-- 7059 Group preparation checklist (opt-in)
---------------------------------------------------------------------------
local Comms = E.Comms
DP.GAP = 10              -- seconds between summaries
DP.EXPIRE = 30 * 60      -- forget a member's summary after this
DP.MAX_MEMBERS = 40
DP.members = {}          -- [name] = { iid, role, level, known, ok, met, total, at }

E:RegisterSetting({
    key = "groupPrepShare", section = "party", default = false,
    label = L["Share preparation with your group"],
    tooltip = L["On a ready check, or when you ask, send group members who use AetherGuide a short summary of your preparation (role, level, repairs, bags, food, drinks, ammo, quests), and see theirs. Off until you turn it on: nothing is sent or taken in."],
    onChange = function(on) if not on then DP.members = {} end end,
})

local function On() return E:GetSetting("groupPrepShare") == true end
DP.On = On
local function Clock() return (GetTime and GetTime()) or os.time() end

-- Bits of the summary, in order.
DP.BITS = { "repair", "bags", "food", "water", "ammo", "quests" }
local ROLE_CODE = { tank = "t", healer = "h", damage = "d" }
local CODE_ROLE = { t = "tank", h = "healer", d = "damage" }

-- known and ok masks from role checks. Pure.
function DP.Masks(checks)
    local byKey = {}
    for _, c in ipairs(checks) do byKey[c.key] = c end
    local known, ok, bit = 0, 0, 1
    for _, k in ipairs(DP.BITS) do
        local c = byKey[k]
        if c and c.ok ~= nil then
            known = known + bit
            if c.ok then ok = ok + bit end
        end
        bit = bit * 2
    end
    return known, ok
end

function DP.EncodePrep(iid, role, level, known, ok, met, total)
    return ("1^%d^%s^%d^%d^%d^%d^%d"):format(tonumber(iid) or 0, ROLE_CODE[role] or "d", tonumber(level) or 0,
        known or 0, ok or 0, met or 0, total or 0)
end

-- { iid, role, level, known, ok, met, total } or nil. Pure, checked.
function DP.DecodePrep(payload)
    local iid, r, lvl, known, ok, met, total = tostring(payload or ""):match("^1%^(%d+)%^([thd])%^(%d+)%^(%d+)%^(%d+)%^(%d+)%^(%d+)$")
    if not iid then return nil end
    local max = 2 ^ #DP.BITS - 1
    known, ok, met, total, lvl = tonumber(known), tonumber(ok), tonumber(met), tonumber(total), tonumber(lvl)
    if known > max or ok > max or lvl > 100 or total > 50 or met > total then return nil end
    return { iid = tonumber(iid), role = CODE_ROLE[r], level = lvl, known = known, ok = ok, met = met, total = total }
end

-- Whether a bit is known and set: true, false or nil. Pure.
function DP.Bit(mask, known, k)
    local bit = 1
    for _, key in ipairs(DP.BITS) do
        if key == k then
            if math.floor(known / bit) % 2 == 0 then return nil end
            return math.floor(mask / bit) % 2 == 1
        end
        bit = bit * 2
    end
end

local BIT_TEXT = { repair = L["repairs"], bags = L["bag space"], food = L["food"], water = L["drinks"], ammo = L["ammo"], quests = L["quests"] }

-- A member's line. Pure.
function DP.MemberLine(name, m, dungeon)
    local missing = {}
    for _, k in ipairs(DP.BITS) do
        if DP.Bit(m.ok, m.known, k) == false then missing[#missing + 1] = BIT_TEXT[k] end
    end
    local text = (L["%s (%s, level %d): %d of %d ready"]):format(name, ROLE_NAMES[m.role] or "?", m.level or 0, m.met or 0, m.total or 0)
    if #missing > 0 then text = text .. "; " .. (L["to sort out: %s"]):format(table.concat(missing, ", ")) end
    if dungeon then text = text .. " (" .. dungeon .. ")" end
    return text
end

function DP:Mine()
    local g = DD:Current()
    local role = DD:Role()
    if not g then
        -- Outside a dungeon: the checks that don't need one.
        g = { bosses = {} }
    end
    local checks = DP.RoleChecks(self:Facts(g), role)
    local met, total = DP.Score(checks)
    local known, ok = DP.Masks(checks)
    return { iid = tonumber(g.instanceId) or 0, role = role, level = DD.Level(), known = known, ok = ok, met = met, total = total }
end

local lastSent = 0
function DP:Send(force)
    if not (On() and Comms) then return false end
    local ch = Comms:GroupChannel()
    if not ch then return false end
    local t = Clock()
    if not force and t - lastSent < DP.GAP then return false end
    lastSent = t
    local m = self:Mine()
    return Comms:Send("WP", DP.EncodePrep(m.iid, m.role, m.level, m.known, m.ok, m.met, m.total), ch, nil, "dungeonPrep")
end

function DP:Ask()
    if not (On() and Comms) then return false end
    local ch = Comms:GroupChannel()
    if not ch then return false end
    self:Send(true)
    return Comms:Send("WP", "1^?", ch, nil, "dungeonPrepAsk")
end

local function FromGroup(sender, channel)
    if channel ~= "PARTY" and channel ~= "INSTANCE_CHAT" and channel ~= "RAID" then return false end
    local Party = E.Party
    return Party == nil or Party:InGroup(sender) ~= nil
end

function DP:Prune()
    local t = Clock()
    local Party = E.Party
    for name, m in pairs(self.members) do
        if t - (m.at or 0) > DP.EXPIRE or (Party and not Party:InGroup(name)) then self.members[name] = nil end
    end
end

function DP:Heard(payload, sender, channel)
    if not On() or not FromGroup(sender, channel) then return false end
    if Comms and Comms.IsMe and Comms:IsMe(sender) then return false end
    if payload == "1^?" then
        if C_Timer and C_Timer.After then C_Timer.After(2, E:Guard("dungeon prep", function() DP:Send() end)) else DP:Send() end
        return true
    end
    local m = DP.DecodePrep(payload)
    if not m then return false end
    local name = Comms and Comms.ShortName and Comms.ShortName(sender) or sender
    if not self.members[name] then
        local n = 0
        for _ in pairs(self.members) do n = n + 1 end
        if n >= DP.MAX_MEMBERS then return false end
    end
    m.at = Clock()
    self.members[name] = m
    return true
end

if Comms then
    Comms:Register("WP", function(payload, sender, channel) DP:Heard(payload, sender, channel) end, On)
end

E:OnGameEvent("READY_CHECK", "DungeonPrep", function()
    if On() then DP:Send(true) end
end)

function DP:GroupLines()
    local out = {}
    local mine = self:Mine()
    out[#out + 1] = DP.MemberLine(L["You"], mine)
    self:Prune()
    local names = {}
    for name in pairs(self.members) do names[#names + 1] = name end
    table.sort(names)
    local byId = DD:Walkthroughs()
    for _, name in ipairs(names) do
        local m = self.members[name]
        local g = m.iid ~= 0 and byId[m.iid]
        out[#out + 1] = DP.MemberLine(name, m, (g and m.iid ~= mine.iid) and Name(g) or nil)
    end
    return out, #names
end

E.ActivityPages.groupprep = function(_, rows, open)
    Row(rows, L["Group preparation"])
    if not On() then
        Row(rows, L["Sharing is off. Click to turn it on: your summary goes to group members who use AetherGuide."],
            function() E:SetSetting("groupPrepShare", true); open("groupprep") end)
    end
    local lines, n = DP:GroupLines()
    for _, line in ipairs(lines) do Row(rows, line) end
    if On() then
        if n == 0 then Row(rows, L["Nobody in your group has shared their preparation yet."]) end
        Row(rows, L["Send yours and ask for theirs"], function() DP:Ask(); open("groupprep") end)
    end
end

-- /ag groupsync prep [send|on|off] (DungeonSync.lua hands it here).
function DP:GroupCommand(rest)
    local word = Lower(Trim(rest))
    if word == "on" or word == "off" then
        E:SetSetting("groupPrepShare", word == "on")
        return Say(word == "on" and L["Preparation sharing is on: your summary goes out on a ready check or when you ask."]
            or L["Preparation sharing is off: nothing is sent or taken in."])
    end
    if not On() then return Say(L["Preparation sharing is off. /ag groupsync prep on turns it on."]) end
    if word == "send" then
        if not (Comms and Comms:GroupChannel()) then return Say(L["you're not in a group."]) end
        -- 11.0: asking to send is the player's own choice (SharingConsent.lua).
        local SC = E.SharingConsent
        if SC and SC.Act then SC:Act({ "WP" }, Comms:GroupChannel()) end
        self:Ask()
        return Say(L["Your preparation was sent to your group."])
    end
    Say(L["group preparation:"])
    for _, line in ipairs((self:GroupLines())) do AetherGuide.Out("  " .. line) end
end
