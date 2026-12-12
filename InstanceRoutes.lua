-- AetherGuide/InstanceRoutes.lua
-- 9.0 work order 19: dungeon navigation and encounter education, on top of
-- the walkthroughs (Walkthrough.lua), the dungeon companion (DungeonAtlas,
-- DungeonBriefing, DungeonIntel), instance mastery (InstanceMastery.lua),
-- the glossary (StepExperience, CombatReference) and the reset planner
-- (Planner.lua). Everything comes from the packs' data or the game, and
-- says so; nothing reads the combat log (closed on this client).
--   * Access card (9161): who the walkthrough is for (levels, side, group
--     size), what its own text says you need to get in, attunements, and
--     the way to the entrance from where you are.
--       /ag instance access [dungeon]
--   * Boss optionality (9162): each boss required, optional, not for you
--     or not on the way you picked (a way through from /ag instance routes).
--       /ag instance matrix [dungeon]
--   * Mechanic glossary links (9163): each word in a boss's documented
--     mechanics linked to its glossary entry, with your role's line.
--       /ag instance glossary [boss]
--   * Wipe recovery (9164): where to regroup (the documented entrance),
--     which bosses the add-on saw die this run and which is next. Text only.
--       /ag instance regroup [dungeon]
--   * Quest pickups (9165): the dungeon's quests picked up outside, where,
--     and which aren't in your log.
--       /ag instance pickups [dungeon]
--   * Loot eligibility (9166): where an item comes from, apart from who can
--     use it (level, class, armour kind the game says you know).
--       /ag instance eligible <item id or link>
--   * Route variants (9167): InstanceMastery's ways through now include
--     the simpler one from the walkthrough's own optional marks.
--   * Evidence cards (9168): for each mechanic summary, its source pack and
--     version, the build and review date the data records (or that it
--     records none), and your own pulls labelled as such.
--       /ag instance evidence [boss]
--   * Lockouts (9169): what the game showed about your lockout there, when.
--       /ag instance lockout [dungeon]
--   * Exit card (9170): the way out and on: the documented entrance, quests
--     to hand in and how far, your route's next step.
--       /ag instance exit [dungeon]
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local DD, IM = E.DungeonData, E.InstanceMastery
if not (DD and IM) then return end

local IR = {}
E.InstanceRoutes = IR
E.ActivityPages = E.ActivityPages or {}

IR.WIPE_SHOWN = 10 * 60      -- seconds the line under the step stays after a death inside

local function Name(g) return g and (g.dungeon or g.title) or "?" end
local function Lower(s) return type(s) == "string" and s:lower() or "" end
local function Row(rows, text, fn) rows[#rows + 1] = { text = text, onClick = fn } end
local function Say(text) DD.Say(text) end
local function Pct(v) return math.floor((tonumber(v) or 0) * 10 + 0.5) / 10 end
local function Text(t) return type(t) == "table" and t.text or t end
local function Open(page) if E.Adaptive and E.Adaptive.Open then E.Adaptive:Open(page) end end
local function MapName(m)
    local info = m and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    local n = type(info) == "table" and E.Plain(info.name) or nil
    return type(n) == "string" and n or ("#" .. tostring(m))
end
IR.MapName = MapName
local function Dur(s)
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(s) end
    return ("%dm"):format(math.max(1, math.floor((tonumber(s) or 0) / 60 + 0.5)))
end
local function Me()
    local level = DD.Level and DD.Level() or nil
    local _, class = nil, nil
    if UnitClass then _, class = UnitClass("player") end
    return { level = level, faction = UnitFactionGroup and E.Plain(UnitFactionGroup("player")) or nil, class = E.Plain(class) }
end
local function Applies(s) return E:IsStepApplicable(s) end

---------------------------------------------------------------------------
-- The way to a spot from where you are: seconds and how, or nil.
---------------------------------------------------------------------------
local function WayFrom(start, map, x, y)
    local Tr = E.Travel
    if not (Tr and Tr.ToWorld and start and map and x and y) then return nil end
    local goal = Tr.ToWorld(map, x / 100, y / 100)
    if not goal or goal.cont ~= start.cont then return nil end
    local ok, plan = pcall(Tr.Plan, Tr, start, goal, Tr:Context())
    local d = Tr.Dist and Tr.Dist(start, goal)
    if ok and plan then
        local hint = Tr.FirstHint and Tr:FirstHint(plan, start)
        return { seconds = plan.cost, how = hint and hint.text or nil }
    end
    local speed = Tr.Speed and Tr:Speed() or 7
    return d and { seconds = d / speed } or nil
end
IR.WayFrom = WayFrom

---------------------------------------------------------------------------
-- 9161 Access card
---------------------------------------------------------------------------
IR.ENTRY_WORDS = { "to enter", "key", "attunement", "attuned", "you need" }

-- The walkthrough's own sentences about getting in. Pure.
function IR.EntrySayings(g)
    local out = {}
    for _, t in ipairs(g.tips or {}) do
        local text = Text(t)
        if type(text) == "string" then
            local low = text:lower()
            for _, w in ipairs(IR.ENTRY_WORDS) do
                if low:find(w, 1, true) then out[#out + 1] = text; break end
            end
        end
    end
    return out
end

-- f = { name, minLevel, maxLevel, level, faction (the guide's), mine,
-- raidSize, said = { text }, attune = { { title, done } }, entrance = { zone,
-- x, y } or nil, way = { seconds, how } or nil }. Pure.
function IR.AccessLines(f)
    local out = {}
    if f.minLevel and f.maxLevel then
        local where = ""
        if f.level and f.level < f.minLevel then where = (L[" You're %d: below it."]):format(f.level)
        elseif f.level and f.level > f.maxLevel then where = (L[" You're %d: above it."]):format(f.level)
        elseif f.level then where = (L[" You're %d: in it."]):format(f.level) end
        out[#out + 1] = (L["The walkthrough is for levels %d to %d.%s"]):format(f.minLevel, f.maxLevel, where)
    end
    if f.faction and f.faction ~= "Both" then
        out[#out + 1] = (f.mine and f.mine ~= f.faction) and (L["This walkthrough is for the %s side, not yours."]):format(f.faction)
            or (L["This walkthrough is for the %s side."]):format(f.faction)
    end
    out[#out + 1] = f.raidSize and (L["Made for a raid of up to %d."]):format(f.raidSize) or L["Made for a dungeon group."]
    for _, s in ipairs(f.said or {}) do out[#out + 1] = (L["The walkthrough says: %s"]):format(s) end
    for _, a in ipairs(f.attune or {}) do
        out[#out + 1] = (a.done and L["[x] Attunement: %s (done)."] or L["[ ] Attunement: %s (not done yet)."]):format(a.title or "?")
    end
    if #(f.said or {}) == 0 and #(f.attune or {}) == 0 then
        out[#out + 1] = L["No key, attunement or other entry rule in the add-on's data for it."]
    end
    if f.entrance then
        out[#out + 1] = (L["Entrance (documented): %s %.1f, %.1f."]):format(f.entrance.zone, f.entrance.x, f.entrance.y)
        if f.way then
            out[#out + 1] = (L["From here: about %s."]):format(Dur(f.way.seconds)) .. (f.way.how and (" " .. f.way.how) or "")
        else
            out[#out + 1] = L["From here: no way worked out (another continent, or your spot can't be read)."]
        end
    else
        out[#out + 1] = L["No entrance in the data for it."]
    end
    return out
end

function IR:AccessFacts(g)
    local me = Me()
    local f = { name = Name(g), minLevel = tonumber(g.minLevel), maxLevel = tonumber(g.maxLevel), level = me.level,
        faction = g.faction, mine = me.faction, raidSize = tonumber(g.raidSize), said = IR.EntrySayings(g), attune = {} }
    if IM.IsRaid(g) and IM.RaidPrepFacts then
        local ok, rf = pcall(IM.RaidPrepFacts, IM, g)
        if ok and rf then for _, a in ipairs(rf.attune or {}) do f.attune[#f.attune + 1] = { title = a.title, done = a.done } end end
    end
    local e = g.entrance
    if e and e.zoneMapId and e.x and e.y then
        f.entrance = { zone = MapName(e.zoneMapId), x = Pct(e.x), y = Pct(e.y) }
        f.way = WayFrom(E.Travel and E.Travel:PlayerWorld(), e.zoneMapId, e.x, e.y)
    end
    return f
end

---------------------------------------------------------------------------
-- 9162 Boss optionality
---------------------------------------------------------------------------
IR.STATE_TEXT = { required = L["required"], optional = L["optional"], unavailable = L["not for you"], off = L["not on this way"] }
IR.WHY_TEXT = { notyou = L["its step isn't for your character (side, class or level)"], nostep = L["the walkthrough has no step for it"],
    data = L["the data marks it as not in the game"] }

-- { { i, name, state, why } } for one way through (bosses = the way's list,
-- or nil for all). marks = IM.BossMarks. Pure.
function IR.Matrix(g, marks, bosses)
    local on
    if bosses then on = {}; for _, i in ipairs(bosses) do on[i] = true end end
    local out = {}
    for i, b in ipairs(g.bosses or {}) do
        local row = { i = i, name = b.name or "?" }
        if marks.unavailable[i] then row.state, row.why = "unavailable", marks.unavailable[i]
        elseif on and not on[i] then row.state = "off"
        elseif marks.optional[i] then row.state = "optional"
        else row.state = "required" end
        out[#out + 1] = row
    end
    return out
end

function IR.MatrixLines(rows)
    local out, n = {}, { required = 0, optional = 0, unavailable = 0, off = 0 }
    for _, r in ipairs(rows) do
        n[r.state] = n[r.state] + 1
        local line = ("%d. %s: %s"):format(r.i, r.name, IR.STATE_TEXT[r.state])
        if r.why then line = line .. " (" .. (IR.WHY_TEXT[r.why] or r.why) .. ")" end
        out[#out + 1] = line
    end
    out[#out + 1] = (L["%d required, %d optional, %d not for you, %d not on this way."]):format(n.required, n.optional, n.unavailable, n.off)
    return out
end

---------------------------------------------------------------------------
-- 9163 Mechanic glossary links
---------------------------------------------------------------------------
IR.ROLE_KEYS = { "tank", "healer", "damage" }

-- The glossary words in a boss's documented mechanics: { { term, explain,
-- from, role } }, each word once. tips = the walkthrough's tips about the
-- boss. role = "tank"|"healer"|"damage". SX = the glossary. Pure.
function IR.MechanicLinks(b, tips, role, SX)
    local out, seen = {}, {}
    if not (SX and SX.GLOSSARY and SX.Names) then return out end
    local tactics = type(b.tactics) == "table" and b.tactics or {}
    local texts = {}
    if type(tactics.all) == "string" then texts[#texts + 1] = tactics.all end
    for _, k in ipairs(IR.ROLE_KEYS) do if type(tactics[k]) == "string" then texts[#texts + 1] = tactics[k] end end
    for _, t in ipairs(tips or {}) do texts[#texts + 1] = t end
    local mine = type(tactics[role]) == "string" and tactics[role] or nil
    for _, text in ipairs(texts) do
        local low = " " .. text:lower() .. " "
        for _, t in ipairs(SX.GLOSSARY) do
            if not seen[t.id] then
                for _, w in ipairs(t.words or {}) do
                    if SX.Names(low, w) then
                        seen[t.id] = true
                        local roleLine
                        if mine and SX.Names(" " .. mine:lower() .. " ", w) then roleLine = mine end
                        out[#out + 1] = { term = t.id, word = w, explain = L[t.text], from = text, role = roleLine or mine }
                        break
                    end
                end
            end
        end
    end
    return out
end

function IR.LinkLines(links, roleName)
    local out = {}
    for _, l in ipairs(links) do
        out[#out + 1] = ("[%s] %s"):format(l.word, l.explain)
        out[#out + 1] = "  " .. (L["In this fight: %s"]):format(l.from)
        out[#out + 1] = "  " .. (l.role and (L["For you (%s): %s"]):format(roleName or "?", l.role) or L["No line for your role in the data."])
        out[#out + 1] = "  " .. (L["More: /ag explain %s"]):format(l.word)
    end
    if #out == 0 then out[1] = L["No glossary words in this boss's documented mechanics."] end
    return out
end

---------------------------------------------------------------------------
-- 9164 Wipe recovery
---------------------------------------------------------------------------
-- f = { name, entrance = { zone, x, y } or nil, down = { names }, next = { name, where } or nil }. Pure.
function IR.RecoveryLines(f)
    local out = {}
    if f.entrance then
        out[#out + 1] = (L["Regroup at the entrance (documented): %s %.1f, %.1f. Run back from where the game puts you."]):format(
            f.entrance.zone, f.entrance.x, f.entrance.y)
    else
        out[#out + 1] = L["No regroup spot in the data: meet where the group last was safe."]
    end
    if #f.down > 0 then
        out[#out + 1] = (L["Seen down this run: %s. They usually stay down while the instance is kept; if it reset, they're back."]):format(table.concat(f.down, ", "))
    else
        out[#out + 1] = L["No boss seen down this run yet."]
    end
    if f.next then
        out[#out + 1] = (L["Next boss still up: %s%s."]):format(f.next.name, f.next.where and (", " .. f.next.where) or "")
    else
        out[#out + 1] = L["Every listed boss is down."]
    end
    out[#out + 1] = L["Before the next pull: everyone back inside, buffs and mana up, then go again."]
    return out
end

function IR:RecoveryFacts(g)
    local e = g.entrance
    local f = { name = Name(g), down = {}, entrance = (e and e.zoneMapId and e.x and e.y) and { zone = MapName(e.zoneMapId), x = Pct(e.x), y = Pct(e.y) } or nil }
    local WT = E.Walkthrough
    for i, b in ipairs(g.bosses or {}) do
        if WT and WT.IsKilled and WT:IsKilled(g, i) then f.down[#f.down + 1] = b.name or "?"
        elseif not f.next then f.next = { name = b.name or "?", where = b.where } end
    end
    return f
end

IR.lastDeath = nil -- { iid, at }
E:OnGameEvent("PLAYER_DEAD", "InstanceRoutes", function()
    local WT = E.Walkthrough
    local inside, iid = false, nil
    if WT and WT.CurrentInstance then inside, iid = WT:CurrentInstance() end
    if inside and iid then IR.lastDeath = { iid = tonumber(iid), at = (time and time()) or 0 } end
end)

function IR.DeathLine(d, g, now)
    if not (d and g and tonumber(g.instanceId) == d.iid) then return nil end
    if (now or 0) - (d.at or 0) > IR.WIPE_SHOWN then return nil end
    return (L["After a death in %s: /ag instance regroup says where to meet and what's still up."]):format(Name(g))
end

E:RegisterNoteLine("instanceRegroup", function(_, guide)
    if not (guide and guide.kind == "walkthrough") then return nil end
    return IR.DeathLine(IR.lastDeath, guide, (time and time()) or 0)
end, 17)

---------------------------------------------------------------------------
-- 9165 Quest pickups
---------------------------------------------------------------------------
IR.ACCEPTED = { log = true, ready = true, done = true }

-- The dungeon's quests picked up outside it: { { title, state, accepted,
-- zone, x, y, giver } }, not yet accepted first. Pure (mapName names maps).
function IR.Pickups(quests, g, mapName)
    mapName = mapName or MapName
    local inside = {}
    for _, m in ipairs(type(g.mapIds) == "table" and g.mapIds or {}) do inside[m] = true end
    local out = {}
    for _, q in ipairs(quests or {}) do
        local s = q.acceptStep
        if s and not (s.zoneMapId and inside[s.zoneMapId]) then
            out[#out + 1] = { title = q.title or ("#" .. tostring(q.questId)), state = q.state, accepted = IR.ACCEPTED[q.state] == true,
                zone = s.zoneMapId and mapName(s.zoneMapId) or nil, x = tonumber(s.x), y = tonumber(s.y), giver = q.pickup }
        end
    end
    table.sort(out, function(a, b)
        if a.accepted ~= b.accepted then return not a.accepted end
        return a.title < b.title
    end)
    return out
end

function IR.PickupLines(list)
    local out = {}
    for _, p in ipairs(list) do
        local where = p.zone and (p.x and p.y and ("%s %.1f, %.1f"):format(p.zone, p.x, p.y) or p.zone) or L["no spot in the data"]
        local flag
        if p.accepted then flag = L["in your log or done"]
        elseif p.state == "later" then flag = L["not in your log; your level is too low for it yet"]
        else flag = L["not in your log"] end
        out[#out + 1] = ("%s%s - %s (%s)"):format(p.accepted and "[x] " or "[ ] ", p.title, where, flag)
        if p.giver and not p.accepted then out[#out + 1] = "  " .. p.giver end
    end
    if #out == 0 then out[1] = L["No quest for this dungeon is picked up outside it, in your guides."] end
    return out
end

---------------------------------------------------------------------------
-- 9166 Loot eligibility
---------------------------------------------------------------------------
IR.ARMOR = { [1] = "cloth", [2] = "leather", [3] = "mail", [4] = "plate" }
IR.ARMOR_TEXT = { cloth = L["cloth"], leather = L["leather"], mail = L["mail"], plate = L["plate"] }

local function ClassName(file)
    local n = LOCALIZED_CLASS_NAMES_MALE and E.Plain(LOCALIZED_CLASS_NAMES_MALE[file])
    if type(n) == "string" and n ~= "" then return n end
    return file:sub(1, 1) .. file:sub(2):lower()
end

-- rec = the pack's item record { quality, level, slot, class, subclass,
-- classMask }, sources = { { dungeon, boss } } (names), me = { level, class,
-- armor = { cloth = true, ... } or nil }. Returns lines. Pure.
function IR.EligibilityLines(id, rec, sources, me, bits)
    local out = { L["Where it comes from:"] }
    if #(sources or {}) == 0 then out[#out + 1] = "  " .. L["No source in the add-on's loot data."] end
    for _, s in ipairs(sources or {}) do
        out[#out + 1] = "  " .. (s.boss and (L["Drops from %s in %s."]):format(s.boss, s.dungeon) or (L["Drops in %s (not from a boss)."]):format(s.dungeon))
    end
    out[#out + 1] = L["Who can use it:"]
    if type(rec) ~= "table" then
        out[#out + 1] = "  " .. L["No use restrictions in the add-on's data for this item."]
        return out
    end
    local need = tonumber(rec[2]) or 0
    if need > 1 then
        if me.level and me.level < need then out[#out + 1] = "  " .. (L["Needs level %d; you're %d."]):format(need, me.level)
        else out[#out + 1] = "  " .. (L["Needs level %d: you have it."]):format(need) end
    end
    local mask = tonumber(rec[6]) or -1
    if mask ~= -1 and bits then
        local list, mine = {}, false
        local files = {}
        for file in pairs(bits) do files[#files + 1] = file end
        table.sort(files)
        for _, file in ipairs(files) do
            local b = bits[file]
            if math.floor(mask / b) % 2 == 1 then
                list[#list + 1] = ClassName(file)
                if file == me.class then mine = true end
            end
        end
        out[#out + 1] = "  " .. (L["Only for: %s."]):format(table.concat(list, ", ")) .. " " .. (mine and L["Yours is one of them."] or L["Not your class."])
    else
        out[#out + 1] = "  " .. L["Any class."]
    end
    local kind = tonumber(rec[4]) == 4 and IR.ARMOR[tonumber(rec[5]) or -1] or nil
    if kind then
        if type(me.armor) ~= "table" then
            out[#out + 1] = "  " .. (L["It's %s; the game didn't say whether you can wear it."]):format(IR.ARMOR_TEXT[kind])
        elseif me.armor[kind] then
            out[#out + 1] = "  " .. (L["It's %s: you can wear it."]):format(IR.ARMOR_TEXT[kind])
        else
            out[#out + 1] = "  " .. (L["It's %s: the game says you can't wear it yet."]):format(IR.ARMOR_TEXT[kind])
        end
    elseif tonumber(rec[4]) == 2 then
        out[#out + 1] = "  " .. L["A weapon: whether you can use its kind depends on your weapon skills, which aren't checked here."]
    end
    out[#out + 1] = L["Dropping in a dungeon you run doesn't mean you can use it: both parts above count."]
    return out
end

function IR:Eligibility(arg)
    local id = tonumber(tostring(arg or ""):match("item:(%d+)") or tostring(arg or ""):match("^%s*(%d+)%s*$"))
    if not id then return { L["Which item? /ag instance eligible <item id or link>."] } end
    local x = DD:Extras(true)
    local rec = x and x.items and x.items[id]
    local sources = {}
    for _, src in ipairs(DD:Sources(id)) do
        local boss = src[2] ~= 0 and DD:BossName(src[1], src[2]) or nil
        sources[#sources + 1] = { dungeon = DD:DungeonName(src[1]), boss = boss }
    end
    local me = Me()
    local WD = E.Wardrobe
    if WD and WD.KnownArmor then local ok, known = pcall(WD.KnownArmor); me.armor = ok and known or nil end
    local out = { (L["%s:"]):format((E.ItemName and E:ItemName(id)) or ("#" .. id)) }
    for _, l in ipairs(IR.EligibilityLines(id, rec, sources, me, E.DungeonGear and E.DungeonGear.CLASS_BITS)) do out[#out + 1] = l end
    return out
end

---------------------------------------------------------------------------
-- 9168 Evidence cards
---------------------------------------------------------------------------
-- The mechanic summaries of a boss, each with where it comes from:
-- { { text, label, source, version, build, reviewed } }. pack = the pack's
-- registration (or nil). Pure.
function IR.EvidenceCards(g, b, pack, tips)
    local out = {}
    local tactics = type(b.tactics) == "table" and b.tactics or {}
    local build = b.build or g.build or (pack and pack.build)
    local reviewed = b.reviewed or g.reviewed or (pack and pack.reviewed)
    local function add(label, text)
        if type(text) == "string" and text ~= "" then
            out[#out + 1] = { label = label, text = text, source = pack and (pack.title or pack.id) or g.pack, version = pack and pack.version,
                build = build, reviewed = reviewed }
        end
    end
    add(L["Everyone"], tactics.all)
    add(L["tank"], tactics.tank); add(L["healer"], tactics.healer); add(L["damage dealer"], tactics.damage)
    if b.where then add(L["Where"], b.where) end
    for _, t in ipairs(tips or {}) do add(L["Tip"], t) end
    return out
end

function IR.EvidenceLines(cards, client, journal)
    local out = {}
    for _, c in ipairs(cards) do
        out[#out + 1] = ("%s: %s"):format(c.label, c.text)
        local src = c.source and (c.version and ("%s %s"):format(c.source, c.version) or c.source) or L["unknown source"]
        out[#out + 1] = "  " .. (L["Source: %s. Build: %s. Last review: %s."]):format(src, c.build and tostring(c.build) or L["not recorded"],
            c.reviewed and tostring(c.reviewed) or L["not recorded"])
        if c.build and client and tostring(c.build) ~= tostring(client) then
            out[#out + 1] = "  " .. (L["Recorded on build %s; you're on %s: check it again."]):format(tostring(c.build), tostring(client))
        end
    end
    if #cards == 0 then out[1] = L["No mechanic summary in the data for this boss."] end
    if journal then
        out[#out + 1] = (L["Your own pulls (learned from your play): %d, %d kills, %d wipes."]):format(journal.pulls or 0, journal.kills or 0, journal.wipes or 0)
    end
    return out
end

local function PackOf(g)
    local packs = E.GetPacks and E:GetPacks() or {}
    return g.pack and packs[g.pack] and (function() local p = {}; for k, v in pairs(packs[g.pack]) do p[k] = v end; p.id = g.pack; return p end)() or nil
end
IR.PackOf = PackOf

local function ClientBuild()
    local GR = E.GuideReliability
    return GR and GR.ClientBuild and GR.ClientBuild() or nil
end

---------------------------------------------------------------------------
-- 9170 Exit card
---------------------------------------------------------------------------
function IR.ExitLine(g)
    local e = g and g.entrance
    if not (e and e.zoneMapId and e.x and e.y) then return nil end
    return (L["Out: the walkthrough's entrance in %s %.1f, %.1f (documented)."]):format(MapName(e.zoneMapId), Pct(e.x), Pct(e.y))
end

-- f = { exit (line or nil), turnins = { { title, where, zone, x, y, way } }, open = { titles }, nextStep }. Pure.
function IR.ExitLines(f)
    local out = { f.exit or L["No entrance in the data, so no documented way out: leave by the portal you came in through."] }
    if #f.turnins > 0 then
        out[#out + 1] = L["Hand in next:"]
        for _, t in ipairs(f.turnins) do
            local spot = t.zone and (t.x and ("%s %.1f, %.1f"):format(t.zone, t.x, t.y) or t.zone) or L["no spot in the data"]
            local line = "  " .. t.title .. " - " .. spot
            if t.way then line = line .. " " .. (L["(about %s from the entrance)"]):format(Dur(t.way.seconds)) end
            out[#out + 1] = line
            if t.where then out[#out + 1] = "    " .. t.where end
        end
    else
        out[#out + 1] = L["Nothing from this dungeon to hand in."]
    end
    if #f.open > 0 then out[#out + 1] = (L["Still open inside: %s."]):format(table.concat(f.open, ", ")) end
    if f.nextStep and f.nextStep ~= "" then out[#out + 1] = (L["Then your route: %s"]):format(f.nextStep) end
    return out
end

function IR:ExitFacts(g)
    local f = { exit = IR.ExitLine(g), turnins = {}, open = {} }
    local DC = E.DungeonCompanion
    local quests = {}
    if DC then local ok, list = pcall(DC.Quests, DC, g, false); quests = ok and list or {} end
    local e = g.entrance
    local Tr = E.Travel
    local from = e and e.zoneMapId and Tr and Tr.ToWorld and Tr.ToWorld(e.zoneMapId, (e.x or 0) / 100, (e.y or 0) / 100) or nil
    for _, q in ipairs(quests) do
        if q.state == "ready" then
            local s = q.turninStep
            local t = { title = q.title, where = q.turnin }
            if s and s.zoneMapId then
                t.zone, t.x, t.y = MapName(s.zoneMapId), tonumber(s.x), tonumber(s.y)
                if t.x and t.y then t.way = WayFrom(from, s.zoneMapId, t.x, t.y) end
            end
            f.turnins[#f.turnins + 1] = t
        elseif q.state == "log" then
            f.open[#f.open + 1] = q.title
        end
    end
    local step, _, guide = E:GetActiveStep()
    if step and guide and guide.kind ~= "walkthrough" then
        local ok, text = pcall(E.DescribeStep or function() return nil end, E, step)
        f.nextStep = ok and type(text) == "string" and text or step.note
    end
    return f
end

---------------------------------------------------------------------------
-- Pages and /ag instance words
---------------------------------------------------------------------------
local function Lines(rows, title, lines)
    Row(rows, title)
    for _, l in ipairs(lines) do Row(rows, l) end
end

local function GuidePage(prefix, title, build)
    E.ActivityPages[prefix] = function(page, rows, open)
        DD:Extras(true)
        local g = IM.GuideFromPage(page, prefix)
        if not g then return IM.Picker(rows, open, prefix, title) end
        Row(rows, (L["‹ %s"]):format(Name(g)), function() open("instance:" .. g.instanceId) end)
        build(g, rows, open, page)
    end
end

GuidePage("iraccess", L["Getting in: pick a dungeon or raid"], function(g, rows)
    Lines(rows, (L["Getting into %s"]):format(Name(g)), IR.AccessLines(IR:AccessFacts(g)))
end)

GuidePage("irmatrix", L["Bosses by need: pick a dungeon or raid"], function(g, rows, open, page)
    local key = tostring(page):match("^irmatrix:%d+:(.+)$") or "full"
    local options = IM.RouteOptions(g, IM:RouteInfo(g))
    local chosen = options[1]
    for _, o in ipairs(options) do if o.key == key then chosen = o end end
    local marks = IM.BossMarks(g, Applies)
    Lines(rows, (L["Bosses in %s, the way: %s"]):format(Name(g), chosen and chosen.title or "?"), IR.MatrixLines(IR.Matrix(g, marks, chosen and chosen.bosses)))
    Row(rows, L["Other ways through:"])
    for _, o in ipairs(options) do
        if o ~= chosen then Row(rows, "  " .. o.title, function() open("irmatrix:" .. g.instanceId .. ":" .. o.key) end) end
    end
end)

GuidePage("irregroup", L["After a wipe: pick a dungeon or raid"], function(g, rows)
    Lines(rows, (L["Regrouping in %s"]):format(Name(g)), IR.RecoveryLines(IR:RecoveryFacts(g)))
end)

GuidePage("irpickups", L["Quests to pick up first: pick a dungeon or raid"], function(g, rows)
    local DC = E.DungeonCompanion
    local quests = {}
    if DC then local ok, list = pcall(DC.Quests, DC, g, true); quests = ok and list or {} end
    Lines(rows, (L["Quests for %s picked up outside"]):format(Name(g)), IR.PickupLines(IR.Pickups(quests, g)))
end)

GuidePage("irlockout", L["Lockouts: pick a dungeon or raid"], function(g, rows)
    local P = E.Planner
    local list = P and P.Lockouts and P:Lockouts() or {}
    Lines(rows, (L["Your lockout for %s"]):format(Name(g)), P and P.LockoutFor and P.LockoutFor(list, Name(g)) or {})
end)

GuidePage("irexit", L["The way out: pick a dungeon or raid"], function(g, rows)
    Lines(rows, (L["Leaving %s"]):format(Name(g)), IR.ExitLines(IR:ExitFacts(g)))
end)

local function BossPage(prefix, build)
    E.ActivityPages[prefix] = function(page, rows, open)
        DD:Extras(true)
        local iid, i = tostring(page):match("^" .. prefix .. ":(%d+):(%d+)")
        local g = iid and DD:Walkthroughs()[tonumber(iid)]
        local b = g and g.bosses and g.bosses[tonumber(i)]
        if not b then Row(rows, L["Pick a boss: /ag instance glossary <boss> or /ag instance evidence <boss>."]) return end
        Row(rows, (L["‹ %s"]):format(Name(g)), function() open("instance:" .. g.instanceId) end)
        build(g, b, rows)
    end
end

local function TipsAbout(g, b)
    local DA = E.DungeonAtlas
    return DA and DA.TipsFor and DA.TipsFor(g.tips, b.name or "") or {}
end

BossPage("irglossary", function(g, b, rows)
    local role = DD:Role()
    local links = IR.MechanicLinks(b, TipsAbout(g, b), role, E.StepExperience)
    Lines(rows, (L["The words in %s's mechanics"]):format(b.name or "?"), IR.LinkLines(links, DD.ROLE_NAMES[role]))
end)

BossPage("irevidence", function(g, b, rows)
    local journal = IM.JournalFor and IM.JournalFor(IM.Journal(false), b) or nil
    Lines(rows, (L["Where %s's mechanics come from"]):format(b.name or "?"),
        IR.EvidenceLines(IR.EvidenceCards(g, b, PackOf(g), TipsAbout(g, b)), ClientBuild(), journal))
end)

IM.WORDS.access, IM.WORDS.matrix, IM.WORDS.regroup = "iraccess", "irmatrix", "irregroup"
IM.WORDS.pickups, IM.WORDS.lockout, IM.WORDS.exit = "irpickups", "irlockout", "irexit"

local function BossCommand(prefix)
    return function(arg)
        local DP = E.DungeonPrep
        local g, i
        if DP and DP.FindBoss then g, i = DP.FindBoss(arg) end
        if not g then
            Say(arg ~= "" and (L["no boss called %s in the walkthroughs."]):format(arg) or L["which boss? Name one after the word."])
            return
        end
        Open(prefix .. ":" .. g.instanceId .. ":" .. i)
    end
end
IM.COMMANDS.glossary = BossCommand("irglossary")
IM.COMMANDS.evidence = BossCommand("irevidence")
IM.COMMANDS.eligible = function(arg)
    for _, l in ipairs(IR:Eligibility(arg)) do AetherGuide.Out("  " .. l) end
end
