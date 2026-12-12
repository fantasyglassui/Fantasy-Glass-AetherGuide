-- AetherGuide/CombatKnowledge.lua
-- 8.2 phase 05, Aether Combat Knowledge: what AetherGuide knows about the
-- enemies you fight, and how to get ready for them, under /ag combat.
-- Built on the danger score (StepDanger), the danger evidence
-- (DangerEvidence), the boss cards (RoleCards, DungeonAtlas), the Hardcore
-- guardian (HardcoreReadiness's escape checklist, the incident log), the
-- Class Academy (survival, your spellbook), the glossary (StepExperience)
-- and the Knowledge Center. The reference tables are in CombatReference.lua;
-- what is learned from your fights in CombatJournal.lua.
--
--   * Enemy cards (8041): /ag combat enemy [name], or your target. Its
--     documented level, rank and boss card (from the add-on's data, with its
--     confidence), what you saw it do (labelled, from the combat journal),
--     what has killed or nearly killed you, and its weak spots: the crowd
--     control that works on its kind, and the casts you interrupted.
--   * Preparation profiles (8042): /ag combat prep [kind or enemy]: what to
--     get ready for humanoids, beasts, undead..., elites, casters, groups.
--   * Combat journal (8043): /ag combat journal [on|off|clear].
--   * Resistances (8044): /ag combat resist [enemy]: what the boss cards say
--     about resistance, and what you saw resisted (labelled, with counts).
--   * Crowd control (8045): /ag combat cc [kind|all]: your class's ways to
--     hold an enemy, what each works on, and its limits; for your target,
--     what you and your group can use on it.
--   * Defensive abilities (8046): /ag combat defense [class], also
--     /ag academy defense: your class's abilities to take less damage, heal
--     or get away, and whether you know them.
--   * Difficulty (8047): /ag combat compare [enemy]: an enemy's documented
--     level against yours, the level it becomes comfortable and stops giving
--     experience, and your record; alone, the next steps of your route.
--   * After a fight (8048): /ag combat last [n].
--   * Elite checklist (8049): /ag combat elite [name], or your target, or
--     the elites on your step. A line under a step with elites says so.
--   * Combat words (8050): /ag combat terms; /ag explain <word> explains them.
-- Home section: order 95 ("Combat knowledge").
-- Saved: nothing here (the journal keeps its own, CombatJournal.lua).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local CK = {}
E.CombatKnowledge = CK

CK.AHEAD = 40          -- steps of your route looked at by /ag combat compare
CK.AHEAD_SHOW = 8      -- steps it lists
CK.MAX_LEVEL = 60
CK.SEARCH_SCAN = 40    -- reference enemies a knowledge search returns at most
CK.SEEN_SURE = 5       -- fights before what you saw counts as estimated

E:RegisterSetting({
    key = "combatEliteLine", section = "safety", default = true,
    label = "Elite checklist hint under the step",
    tooltip = "When a step's quest has elite enemies and you're on your own, a line under the step points to /ag combat elite, a checklist for the fight.",
})

local function P(v) return E.Plain(v) end
local function Lower(s) return tostring(s or ""):lower() end
local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function Level() return math.max(tonumber(P(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0) end
local function ClassFile()
    if not UnitClass then return nil end
    local _, c = UnitClass("player")
    c = P(c)
    return type(c) == "string" and c:upper() or nil
end
local function Race()
    if not UnitRace then return nil end
    local _, r = UnitRace("player")
    return P(r)
end
local function Pct(x) return math.floor((tonumber(x) or 0) * 100 + 0.5) end

local function Head(text)
    local CH = E.CharacterHub
    if CH and CH.Head then return CH.Head(text) end
    return text
end
local function Dim(text) return "|cff99aabb" .. tostring(text) .. "|r" end

-- Show lines (text or { text, onClick }) in the list window, or chat.
function CK.Show(key, title, lines)
    local CH = E.CharacterHub
    if CH and CH.Show then return CH.Show(key, title, lines) end
    E:Print(title)
    for _, l in ipairs(lines or {}) do AetherGuide.Out("  " .. (type(l) == "table" and (l.text or "") or tostring(l))) end
end

function CK.Link(text, rest) return { text = text, onClick = function() CK:Run(rest) end } end

local function Add(out, text, indent)
    local CA = E.ClassAcademy
    local lines = CA and CA.Wrap and CA.Wrap(text, 86) or { text }
    for i, l in ipairs(lines) do out[#out + 1] = (indent or "  ") .. (i > 1 and "  " or "") .. l end
end

---------------------------------------------------------------------------
-- Pure rules
---------------------------------------------------------------------------
-- The level at which an enemy of this level gives no experience to a player
-- of `level` (the game's grey level for kills). Pure.
function CK.GreyLevel(level)
    level = tonumber(level) or 1
    if level <= 5 then return 0 end
    if level <= 39 then return level - 5 - math.floor(level / 10) end
    if level <= 59 then return level - 1 - math.floor(level / 5) end
    return level - 9
end

CK.RANK_NAMES = { normal = "Normal", elite = "Elite", rare = "Rare", rareelite = "Rare elite", boss = "Boss" }
CK.DIFF_NAMES = { trivial = "Trivial", easy = "Easy", even = "Even", hard = "Hard", deadly = "Deadly" }
CK.DIFF_ORDER = { trivial = 1, easy = 2, even = 3, hard = 4, deadly = 5 }

-- An enemy's rank from the reference record or the game's classification. Pure.
function CK.RankOf(ref, classification)
    if classification then
        if classification == "worldboss" then return "boss" end
        if classification == "rareelite" or classification == "elite" or classification == "rare" then return classification end
        return "normal"
    end
    if type(ref) ~= "table" then return nil end
    if tonumber(ref.rank) == 3 then return "boss" end
    if ref.elite and ref.rare then return "rareelite" end
    if ref.elite or tonumber(ref.rank) == 1 then return "elite" end
    if ref.rare or tonumber(ref.rank) == 4 then return "rare" end
    if tonumber(ref.rank) == 2 then return "rareelite" end
    return "normal"
end

local function IsElite(rank) return rank == "elite" or rank == "rareelite" or rank == "boss" end
CK.IsElite = IsElite

-- How hard an enemy of level `top` and rank is for a player of `level`:
-- "trivial", "easy", "even", "hard" or "deadly", and the level gap. Pure.
function CK.Difficulty(top, rank, level)
    top, level = tonumber(top), tonumber(level) or 1
    if not top then return nil end
    if top < 0 or rank == "boss" then return "deadly", nil end
    local gap = top - level
    local eff = gap + (IsElite(rank) and 3 or 0) + (rank == "rare" and 1 or 0)
    if eff >= 5 then return "deadly", gap end
    if eff >= 3 then return "hard", gap end
    if eff >= -2 then return "even", gap end
    if top <= CK.GreyLevel(level) then return "trivial", gap end
    return "easy", gap
end

-- The first player level at which the enemy is no longer hard, and at which
-- it gives no experience. Either may be nil (a boss; past the level cap). Pure.
function CK.Ladder(top, rank, maxLevel)
    maxLevel = maxLevel or CK.MAX_LEVEL
    local comfy, grey
    if not tonumber(top) or rank == "boss" or tonumber(top) < 0 then return nil, nil end
    for lv = 1, maxLevel do
        local d = CK.Difficulty(top, rank, lv)
        if not comfy and CK.DIFF_ORDER[d] <= CK.DIFF_ORDER.even then comfy = lv end
        if not grey and d == "trivial" then grey = lv end
        if comfy and grey then break end
    end
    return comfy, grey
end

-- An NPC's ID from its GUID ("Creature-0-...-<id>-<spawn>"). Pure.
function CK.NpcIdFromGuid(guid)
    local kind, id = tostring(guid or ""):match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
    return nil
end

-- Sentences of documented text that mention resistance or immunity. Pure.
CK.RESIST_WORDS = { "resist", "immune" }
function CK.ResistNotes(texts)
    local out, seen = {}, {}
    for _, t in ipairs(texts or {}) do
        for sentence in (tostring(t) .. " "):gmatch("(.-[%.!?:])%s") do
            local low = sentence:lower()
            for _, w in ipairs(CK.RESIST_WORDS) do
                if low:find(w, 1, true) and not seen[sentence] then seen[sentence] = true; out[#out + 1] = Trim(sentence) end
            end
        end
    end
    return out
end

-- What you saw resisted, one line per kind of magic, most tried first. Pure.
-- r: the journal's { [school mask] = { t, r, p, i } }.
function CK.ResistRows(r)
    local CJ = E.CombatJournal
    local rows = {}
    for mask, x in pairs(type(r) == "table" and r or {}) do
        if type(x) == "table" and (tonumber(x.t) or 0) > 0 then
            rows[#rows + 1] = { mask = tonumber(mask), name = CJ and CJ.SchoolName(mask) or tostring(mask),
                t = x.t, r = x.r or 0, p = x.p or 0, i = x.i or 0, immune = (x.i or 0) >= x.t }
        end
    end
    table.sort(rows, function(a, b) if a.t ~= b.t then return a.t > b.t end return a.name < b.name end)
    return rows
end

function CK.ResistText(row)
    if row.immune then return (L["%s: immune every time (%d tries)"]):format(L[row.name], row.t) end
    local text = (L["%s: %d of %d fully resisted"]):format(L[row.name], row.r, row.t)
    if row.p > 0 then text = text .. ", " .. (L["%d partly"]):format(row.p) end
    if row.i > 0 then text = text .. ", " .. (L["%d immune"]):format(row.i) end
    return text
end

-- How sure what you saw is: a confidence 0..1 from the number of fights or tries.
function CK.SeenConfidence(n) return (tonumber(n) or 0) >= CK.SEEN_SURE and 0.5 or 0.3 end

-- Sorted keys of a { [k] = n } map, biggest first. Pure.
function CK.TopKeys(map, keep)
    local list = {}
    for k, n in pairs(type(map) == "table" and map or {}) do list[#list + 1] = { k = k, n = tonumber(n) or 0 } end
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return tostring(a.k) < tostring(b.k) end)
    local out = {}
    for i = 1, math.min(keep or #list, #list) do out[i] = list[i] end
    return out
end

---------------------------------------------------------------------------
-- Finding an enemy
---------------------------------------------------------------------------
local function DS() return E.DataSources end

function CK.NpcData(load)
    local D = DS()
    if D and D.NpcData then return D.NpcData(load) end
    local R = E.ReferenceWorld
    return R and R.npcs or nil
end

-- name (lower case) -> NPC ID for the reference enemies; built once, out of combat.
CK.names = nil
function CK:NameIndex(load)
    if self.names then return self.names end
    local npcs = CK.NpcData(load)
    if type(npcs) ~= "table" then return nil end
    local idx = {}
    for id, n in pairs(npcs) do
        if type(n) == "table" and type(n.name) == "string" then
            local k = n.name:lower()
            -- An enemy (no friendly faction) wins over a friendly NPC of the same name.
            local old = idx[k] and npcs[idx[k]]
            if not old or (old.friendlyToFaction and not n.friendlyToFaction) then idx[k] = id end
        end
    end
    self.names = idx
    return idx
end

-- The dungeon boss with this NPC ID or name: guide, index, boss.
function CK.FindBoss(npcId, name)
    local DD = E.DungeonData
    if not (DD and DD.Walkthroughs) then return nil end
    local low = Lower(name)
    for _, g in pairs(DD:Walkthroughs()) do
        for i, b in ipairs(g.bosses or {}) do
            if (npcId and tonumber(b.npcId) == npcId) or (low ~= "" and Lower(b.name) == low) then return g, i, b end
        end
    end
    return nil
end

-- What the game shows about a unit now, if it's an enemy NPC.
function CK.UnitInfo(unit)
    if not (UnitExists and P(UnitExists(unit))) then return nil end
    if UnitIsPlayer and P(UnitIsPlayer(unit)) then return nil end
    local name = P(UnitName and UnitName(unit))
    if type(name) ~= "string" or name == "" then return nil end
    local CR = E.CombatReference
    local level = tonumber(P(UnitLevel and UnitLevel(unit)))
    return {
        name = name, guid = P(UnitGUID and UnitGUID(unit)),
        npcId = CK.NpcIdFromGuid(P(UnitGUID and UnitGUID(unit))),
        level = level, rank = CK.RankOf(nil, P(UnitClassification and UnitClassification(unit)) or "normal"),
        type = CR and CR.TypeKey(P(UnitCreatureType and UnitCreatureType(unit))) or nil,
        hostile = UnitCanAttack and P(UnitCanAttack("player", unit)) and true or false,
    }
end

-- Everything known about one enemy: name, npcId, ref, live, boss, seen,
-- evidence. query: a name, an NPC ID, or "" / "target" for your target.
function CK:Enemy(query, load)
    query = Trim(query)
    local live
    if query == "" or Lower(query) == "target" then
        live = CK.UnitInfo("target") or CK.UnitInfo("mouseover")
        if not live then return nil end
    end
    local npcs = CK.NpcData(load)
    local id = live and live.npcId or tonumber(query)
    local name = live and live.name
    if not id and not name then
        local idx = self:NameIndex(load)
        id = idx and idx[Lower(query)]
    end
    local ref = id and type(npcs) == "table" and npcs[id] or nil
    if type(ref) ~= "table" then ref = nil end
    name = name or (ref and ref.name)
    local g, bi, boss = CK.FindBoss(id, name or query)
    if not name and boss then name, id = boss.name, id or tonumber(boss.npcId) end
    local CJ = E.CombatJournal
    local seen = CJ and CJ:Enemy(name or query)
    local DE = E.DangerEvidence
    local ok, stats = false, nil
    if DE and DE.Stats then ok, stats = pcall(DE.Stats, DE) end
    local evidence = ok and type(stats) == "table" and stats.enemies and stats.enemies[name or query] or nil
    if not name then
        if seen or evidence then name = query else return nil end
    end
    local e = { name = name, npcId = id, ref = ref, live = live, seen = seen, evidence = evidence }
    if boss then e.boss = { guide = g, index = bi, info = boss } end
    e.rank = (live and live.rank) or CK.RankOf(ref) or (boss and "boss") or (seen and seen.e and "elite") or (evidence and evidence.elite and "elite") or nil
    e.minLevel = ref and tonumber(ref.minLevel)
    e.maxLevel = (ref and tonumber(ref.maxLevel)) or (live and live.level) or (seen and tonumber(seen.l)) or (evidence and tonumber(evidence.level))
    e.type = (live and live.type) or (seen and seen.t) or nil
    return e
end

-- The boss card of an enemy: { tank, healer, damage } or nil.
function CK.BossCard(e)
    local RC = E.RoleCards
    if not (e and e.boss and RC and RC.Card) then return nil end
    local ok, card = pcall(RC.Card, RC, e.boss.guide, e.boss.info.npcId)
    return ok and card or nil
end

-- The documented texts about an enemy: its boss card and walkthrough tips.
function CK.Documented(e)
    local out = {}
    local card = CK.BossCard(e)
    if card then for _, r in ipairs({ "tank", "healer", "damage" }) do if card[r] then out[#out + 1] = card[r] end end end
    local DA = E.DungeonAtlas
    if e and e.boss and DA and DA.TipsFor then
        local ok, tips = pcall(DA.TipsFor, e.boss.guide.tips, e.boss.info.name)
        for _, t in ipairs(ok and tips or {}) do out[#out + 1] = t end
    end
    return out
end

local function MapName(m)
    local HG = E.HardcoreGuardian
    if HG and HG.MapName then return HG.MapName(m) end
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    return info and P(info.name) or ("#" .. tostring(m))
end

-- Zones the reference spawns are in (up to three).
function CK.Zones(ref)
    local out, seen = {}, {}
    local D = DS()
    local spots = D and D.ParseSpawns and D.ParseSpawns(ref and ref.spawns, 60) or {}
    for _, s in ipairs(spots) do
        if not seen[s.map] then seen[s.map] = true; out[#out + 1] = MapName(s.map) end
        if #out >= 3 then break end
    end
    return out
end

---------------------------------------------------------------------------
-- 8041 Enemy cards
---------------------------------------------------------------------------
function CK:CCThatWorks(typeKey, class)
    local CR, CA = E.CombatReference, E.ClassAcademy
    local out = {}
    if not CR then return out end
    for _, c in ipairs(CR.CCFor(class)) do
        if CR.Works(c, typeKey) then
            out[#out + 1] = { cc = c, known = CA and CA.Known and CA.Known(c.name) or nil }
        end
    end
    return out
end

-- The card's lines (plain text; the window adds links).
function CK:CardLines(e)
    local out = {}
    if not e then return out end
    local CR = E.CombatReference
    out[#out + 1] = Head(e.name)
    -- From the add-on's data.
    local doc = {}
    if e.ref then
        local lv = e.minLevel and e.maxLevel and e.minLevel ~= e.maxLevel and (L["levels %d to %d"]):format(e.minLevel, e.maxLevel)
            or (L["level %d"]):format(e.maxLevel or e.minLevel or 0)
        doc[#doc + 1] = ("%s, %s"):format(lv, L[CK.RANK_NAMES[CK.RankOf(e.ref)] or "Normal"]:lower())
        local zones = CK.Zones(e.ref)
        if #zones > 0 then doc[#doc + 1] = (L["Found in %s."]):format(table.concat(zones, ", ")) end
    end
    if e.boss then
        local DD = E.DungeonData
        doc[#doc + 1] = (L["Boss in %s."]):format(DD and DD.DungeonName and DD:DungeonName(tonumber(e.boss.guide.instanceId)) or e.boss.guide.title or "?")
        local card = CK.BossCard(e)
        if card then
            local DDn = DD and DD.ROLE_NAMES or {}
            for _, r in ipairs({ "tank", "healer", "damage" }) do
                if card[r] then doc[#doc + 1] = ("%s: %s"):format(DDn[r] or r, card[r]) end
            end
        else
            doc[#doc + 1] = L["No boss card for it yet."]
        end
    end
    if #doc > 0 then
        local c = e.npcId and E.EntityConfidence and E:EntityConfidence("npc", e.npcId)
        out[#out + 1] = Head(c and (L["From the add-on's data (%s)"]):format(E:ConfidenceLabel(c)) or L["From the add-on's data"])
        for _, t in ipairs(doc) do Add(out, t) end
    end
    -- From the game now.
    if e.live then
        local bits = {}
        if e.live.level then bits[#bits + 1] = e.live.level < 0 and L["level ??"] or (L["level %d"]):format(e.live.level) end
        bits[#bits + 1] = L[CK.RANK_NAMES[e.live.rank] or "Normal"]:lower()
        if e.live.type and CR then bits[#bits + 1] = L[CR.TYPE_NAMES[e.live.type]]:lower() end
        out[#out + 1] = Head(L["What the game shows now"])
        Add(out, table.concat(bits, ", "))
    end
    -- From your play.
    local s = e.seen
    local seenLines = {}
    if s then
        if s.t and CR and not e.live then seenLines[#seenLines + 1] = (L["Kind: %s."]):format(L[CR.TYPE_NAMES[s.t] or "?"]) end
        local spells = CK.TopKeys(s.s, 5)
        if #spells > 0 then
            local names = {}
            for _, x in ipairs(spells) do names[#names + 1] = ("%s (%d)"):format(x.k, x.n) end
            seenLines[#seenLines + 1] = (L["Used on you: %s."]):format(table.concat(names, ", "))
        end
        local casts = CK.TopKeys(s.cs, 4)
        if #casts > 0 then
            local names = {}
            for _, x in ipairs(casts) do names[#names + 1] = x.k end
            seenLines[#seenLines + 1] = (L["Casts spells you can interrupt: %s."]):format(table.concat(names, ", "))
        end
        local schools = CK.TopKeys(s.sc, 3)
        if #schools > 0 then
            local CJ = E.CombatJournal
            local names = {}
            for _, x in ipairs(schools) do names[#names + 1] = L[CJ.SchoolName(x.k) or "?"]:lower() end
            seenLines[#seenLines + 1] = (L["Its magic: %s."]):format(table.concat(names, ", "))
        end
        local rows = CK.ResistRows(s.r)
        if #rows > 0 then seenLines[#seenLines + 1] = (L["Your spells against it: %s."]):format(CK.ResistText(rows[1])) end
        seenLines[#seenLines + 1] = (L["Fought %d times, killed %d."]):format(s.f or 0, s.k or 0)
    end
    local ev = e.evidence
    if ev and ((ev.deaths or 0) + (ev.close or 0)) > 0 then
        seenLines[#seenLines + 1] = (L["It killed you %d times and nearly did %d times."]):format(ev.deaths or 0, ev.close or 0)
    end
    if #seenLines > 0 then
        out[#out + 1] = Head((L["Seen by you (%s)"]):format(E:ConfidenceLabel(CK.SeenConfidence(s and s.f))))
        for _, t in ipairs(seenLines) do Add(out, t) end
    end
    -- Weak spots: only rules of the game and what you saw.
    local weak = {}
    if e.rank == "boss" then
        weak[#weak + 1] = L["Bosses can't be held with crowd control."]
    elseif e.type and CR then
        local mine = {}
        for _, w in ipairs(self:CCThatWorks(e.type, ClassFile())) do
            if w.known ~= false then mine[#mine + 1] = w.cc.name end
        end
        if #mine > 0 then weak[#weak + 1] = (L["Your crowd control that works on its kind: %s."]):format(table.concat(mine, ", ")) end
    end
    if s and s.x and next(s.x) then
        local names = {}
        for _, x in ipairs(CK.TopKeys(s.x, 3)) do names[#names + 1] = x.k end
        weak[#weak + 1] = (L["You've interrupted its %s."]):format(table.concat(names, ", "))
    end
    if s and s.im and next(s.im) then
        local names = {}
        for _, x in ipairs(CK.TopKeys(s.im, 3)) do names[#names + 1] = x.k end
        weak[#weak + 1] = (L["Immune to your %s (seen by you)."]):format(table.concat(names, ", "))
    end
    for _, n in ipairs(CK.ResistNotes(CK.Documented(e))) do weak[#weak + 1] = (L["The boss card says: %s"]):format(n) end
    if #weak > 0 then
        out[#out + 1] = Head(L["Weak spots and limits"])
        for _, t in ipairs(weak) do Add(out, t) end
    end
    if not e.boss and not s then
        Add(out, Dim(L["Nothing is documented about what it does. Turn on the combat journal (/ag combat journal on) to learn it from your fights."]))
    end
    return out
end

function CK:ShowEnemy(arg)
    local e = self:Enemy(arg, true)
    if not e then
        if Trim(arg) == "" then return E:Print(L["Target an enemy, or name one: /ag combat enemy <name>."]) end
        return E:Print((L["Nothing known about %s yet."]):format(arg))
    end
    local lines = self:CardLines(e)
    local q = e.npcId or e.name
    lines[#lines + 1] = CK.Link(L["Get ready for it"], "prep " .. tostring(q))
    lines[#lines + 1] = CK.Link(L["How hard it is for you"], "compare " .. tostring(q))
    if IsElite(e.rank) and e.rank ~= "boss" then lines[#lines + 1] = CK.Link(L["Elite checklist"], "elite " .. tostring(q)) end
    if e.boss then lines[#lines + 1] = { text = L["Boss card and preparation"], onClick = function()
        local c = E.slashCommands and E.slashCommands.encounter
        if c then c.fn("prep " .. e.name) end
    end } end
    CK.Show("CombatEnemy", L["Enemy card"], lines)
end

---------------------------------------------------------------------------
-- 8042 Preparation profiles
---------------------------------------------------------------------------
-- The profile ids that fit an enemy: its kind, rank, level, casts. Pure on e.
function CK.ProfilesFor(e, level)
    local ids = {}
    if not e then return ids end
    if e.type and e.type ~= "critter" then ids[#ids + 1] = e.type end
    if e.rank == "boss" then ids[#ids + 1] = "boss"
    elseif e.rank == "elite" or e.rank == "rareelite" then ids[#ids + 1] = "elite" end
    if e.rank == "rare" or e.rank == "rareelite" then ids[#ids + 1] = "rare" end
    if e.maxLevel and level and e.maxLevel >= level + 3 then ids[#ids + 1] = "higher" end
    if e.seen and e.seen.cs and next(e.seen.cs) then ids[#ids + 1] = "caster" end
    return ids
end

function CK:PrepLines(arg)
    local CR = E.CombatReference
    local out = {}
    local id = CR and CR.ProfileId(arg)
    local ids, e
    if id then ids = { id }
    else
        e = self:Enemy(arg, true)
        ids = CK.ProfilesFor(e, Level())
    end
    if #ids == 0 then
        if Trim(arg) ~= "" and not e then out[#out + 1] = (L["No profile or enemy called %s."]):format(arg) end
        out[#out + 1] = Head(L["Preparation by kind of enemy"])
        for _, p in ipairs(CR and CR.PROFILES or {}) do out[#out + 1] = CK.Link("  " .. L[p.title], "prep " .. p.id) end
        return out
    end
    if e then out[#out + 1] = Head((L["Getting ready for %s"]):format(e.name)) end
    for _, pid in ipairs(ids) do
        local p = CR.PROFILE_BY_ID[pid]
        if p then
            out[#out + 1] = Head(L[p.title])
            for _, line in ipairs(p.lines) do Add(out, L[line]) end
        end
    end
    -- What you have for it.
    local class = ClassFile()
    local have = {}
    local typeKey = e and e.type or (id and CR.TYPE_NAMES[id] and id) or nil
    if typeKey and not (e and e.rank == "boss") then
        local names = {}
        for _, w in ipairs(self:CCThatWorks(typeKey, class)) do if w.known then names[#names + 1] = w.cc.name end end
        if #names > 0 then have[#have + 1] = (L["Your crowd control for it: %s."]):format(table.concat(names, ", ")) end
    end
    local CA = E.ClassAcademy
    if CR and class and CA and CA.Known then
        local ints, defs = {}, {}
        for _, i in ipairs(CR.InterruptsFor(class)) do if CA.Known(i.name) then ints[#ints + 1] = i.name end end
        for _, d in ipairs(CR.DefensiveFor(class, Race())) do if CA.Known(d.name) and (d.kind == "shield" or d.kind == "escape") then defs[#defs + 1] = d.name end end
        if #ints > 0 then have[#have + 1] = (L["Your interrupts: %s."]):format(table.concat(ints, ", ")) end
        if #defs > 0 then have[#have + 1] = (L["Your defenses: %s."]):format(table.concat(defs, ", ", 1, math.min(4, #defs))) end
    end
    if #have > 0 then
        out[#out + 1] = Head(L["What you have"])
        for _, t in ipairs(have) do Add(out, t) end
    end
    return out
end

---------------------------------------------------------------------------
-- 8044 Resistances
---------------------------------------------------------------------------
function CK:ResistLines(arg)
    local out = {}
    local CJ = E.CombatJournal
    if Trim(arg) ~= "" or (UnitExists and P(UnitExists("target"))) then
        local e = self:Enemy(arg, true)
        if e then
            out[#out + 1] = Head((L["Resistances: %s"]):format(e.name))
            local notes = CK.ResistNotes(CK.Documented(e))
            if #notes > 0 then
                out[#out + 1] = Head(L["Documented"])
                for _, n in ipairs(notes) do Add(out, n) end
            end
            local s = e.seen
            local rows = CK.ResistRows(s and s.r)
            if #rows > 0 or (s and s.im and next(s.im)) then
                local tries = 0
                for _, r in ipairs(rows) do tries = tries + r.t end
                out[#out + 1] = Head((L["Seen by you (%s)"]):format(E:ConfidenceLabel(tries >= 10 and 0.5 or 0.3)))
                for _, r in ipairs(rows) do Add(out, CK.ResistText(r)) end
                for _, x in ipairs(CK.TopKeys(s and s.im, CJ and CJ.SPELLS or 8)) do Add(out, (L["Immune to your %s (%d times)."]):format(x.k, x.n)) end
            end
            if #out == 1 then
                Add(out, L["Nothing is documented, and you haven't seen it resist anything."])
                if not (CJ and CJ:On()) then Add(out, L["The combat journal notes what enemies resist: /ag combat journal on."]) end
            end
            return out
        end
        if Trim(arg) ~= "" then out[#out + 1] = (L["Nothing known about %s yet."]):format(arg) end
    end
    -- The whole list.
    out[#out + 1] = Head(L["Resistances seen by you"])
    local list = {}
    for name, r in pairs(CJ and CJ:Enemies(false) or {}) do
        if type(r) == "table" and (r.im and next(r.im) or r.r and next(r.r)) then
            local t, n = 0, 0
            for _, x in pairs(r.r or {}) do t, n = t + (x.t or 0), n + (x.r or 0) + (x.i or 0) end
            list[#list + 1] = { name = name, rec = r, share = t > 0 and n / t or 1 }
        end
    end
    table.sort(list, function(a, b) if a.share ~= b.share then return a.share > b.share end return a.name < b.name end)
    for i = 1, math.min(12, #list) do
        local x = list[i]
        local rows = CK.ResistRows(x.rec.r)
        local text = rows[1] and CK.ResistText(rows[1]) or ""
        local name = x.name
        out[#out + 1] = { text = ("  %s: %s"):format(name, text), onClick = function() CK:Run("resist " .. name) end }
    end
    if #list == 0 then
        Add(out, (CJ and CJ:On()) and L["None yet: fight a few enemies with spells and they show here."]
            or L["The combat journal notes what enemies resist: /ag combat journal on."])
    end
    -- What the boss cards say.
    local DD, RC = E.DungeonData, E.RoleCards
    local docs = {}
    if DD and DD.Walkthroughs and RC then
        for _, g in pairs(DD:Walkthroughs()) do
            for _, b in ipairs(g.bosses or {}) do
                local ok, card = pcall(RC.Card, RC, g, b.npcId)
                if ok and card then
                    local notes = CK.ResistNotes({ card.tank, card.healer, card.damage })
                    if #notes > 0 then docs[#docs + 1] = ("%s: %s"):format(b.name or "?", notes[1]) end
                end
            end
        end
    end
    table.sort(docs)
    if #docs > 0 then
        out[#out + 1] = Head(L["What the boss cards say"])
        for _, t in ipairs(docs) do Add(out, t) end
    end
    return out
end

---------------------------------------------------------------------------
-- 8045 Crowd control
---------------------------------------------------------------------------
-- The classes in your group, other than yours: { [class] = true }.
function CK.GroupClasses()
    local out = {}
    local n = GetNumGroupMembers and tonumber(P(GetNumGroupMembers())) or 0
    if n <= 1 then return out end
    local raid = IsInRaid and P(IsInRaid())
    for i = 1, raid and n or (n - 1) do
        local unit = (raid and "raid" or "party") .. i
        if UnitClass and not (UnitIsUnit and P(UnitIsUnit(unit, "player"))) then
            local _, c = UnitClass(unit)
            c = P(c)
            if type(c) == "string" then out[c:upper()] = true end
        end
    end
    return out
end

local function TypesText(cc)
    local CR = E.CombatReference
    if not cc.types then return L["any enemy"] end
    local names = {}
    for _, t in ipairs(cc.types) do names[#names + 1] = L[CR.TYPE_NAMES[t]]:lower() end
    return table.concat(names, ", ")
end

function CK.CCLine(cc, known)
    local CR = E.CombatReference
    local head = cc.name
    if known == true then head = (L["%s (known)"]):format(head)
    elseif cc.talent then head = (L["%s (talent)"]):format(head) end
    local text = ("%s [%s; %s]: %s %s"):format(head, L[CR.KIND_NAMES[cc.kind] or cc.kind], TypesText(cc), L[cc.how], L[cc.limit])
    if cc.breaks then text = text .. " " .. L["Damage ends it."] end
    return text
end

function CK:CCLines(arg)
    local CR, CA = E.CombatReference, E.ClassAcademy
    local out = {}
    if not CR then return out end
    local word = Lower(Trim(arg))
    local class = ClassFile()
    local typeKey, e
    if word ~= "all" then
        typeKey = CR.TypeKey(word) or (CR.TYPE_NAMES[word] and word) or (CR.TYPE_NAMES[word:gsub("s$", "")] and word:gsub("s$", ""))
        if not typeKey and (word == "" or word == "target") then
            e = self:Enemy("", false)
            typeKey = e and e.type
        elseif not typeKey and word ~= "" then
            e = self:Enemy(word, true)
            typeKey = e and e.type
        end
    end
    if e then
        out[#out + 1] = Head((L["Crowd control on %s"]):format(e.name))
        if e.rank == "boss" then Add(out, L["Bosses can't be held with crowd control."]) end
        if not typeKey then Add(out, L["Its kind isn't known: target it to see."]) end
    elseif typeKey then
        out[#out + 1] = Head((L["Crowd control on %s"]):format(L[CR.TYPE_NAMES[typeKey]]:lower()))
    end
    local function List(forClass, onlyWorking)
        local n = 0
        for _, c in ipairs(CR.CCFor(forClass)) do
            local works = CR.Works(c, typeKey)
            if not onlyWorking or works ~= false then
                local known = forClass == class and CA and CA.Known and CA.Known(c.name) or nil
                Add(out, CK.CCLine(c, known) .. ((works == false) and (" " .. L["Not on this kind."]) or ""))
                n = n + 1
            end
        end
        return n
    end
    if word == "all" then
        for _, c in ipairs(CR.CLASS_ORDER) do
            out[#out + 1] = Head(L[CR.CLASS_NAMES[c]])
            List(c, false)
        end
    else
        out[#out + 1] = Head(L["Yours"])
        if class and List(class, typeKey ~= nil) == 0 then Add(out, L["None of yours works on it."]) end
        local group = CK.GroupClasses()
        local others = {}
        for _, c in ipairs(CR.CLASS_ORDER) do
            if group[c] and c ~= class then
                local names = {}
                for _, x in ipairs(CR.CCFor(c)) do if CR.Works(x, typeKey) ~= false and x.kind == "hold" then names[#names + 1] = x.name end end
                if #names > 0 then others[#others + 1] = ("%s: %s"):format(L[CR.CLASS_NAMES[c]], table.concat(names, ", ")) end
            end
        end
        if #others > 0 then
            out[#out + 1] = Head(L["Your group"])
            for _, t in ipairs(others) do Add(out, t) end
        end
        local s = e and e.seen
        if s and s.im and next(s.im) then
            local names = {}
            for _, x in ipairs(CK.TopKeys(s.im, 4)) do names[#names + 1] = x.k end
            Add(out, (L["Seen by you: immune to %s."]):format(table.concat(names, ", ")))
        end
    end
    out[#out + 1] = Head(L["Good to know"])
    for _, t in ipairs(CR.CC_LIMITS) do Add(out, L[t]) end
    if word ~= "all" then out[#out + 1] = CK.Link(L["Every class's crowd control"], "cc all") end
    return out
end

---------------------------------------------------------------------------
-- 8046 Defensive abilities
---------------------------------------------------------------------------
function CK:DefenseLines(arg)
    local CR, CA = E.CombatReference, E.ClassAcademy
    local out = {}
    if not CR then return out end
    local word = Trim(arg):upper()
    local class = ClassFile()
    for c, n in pairs(CR.CLASS_NAMES) do if Lower(L[n]) == Lower(word) or n:upper() == word then word = c end end
    local mine = not CR.DEFENSIVE[word] or word == class
    local show = CR.DEFENSIVE[word] and word or class
    if not show then return { L["Your class isn't known yet."] } end
    out[#out + 1] = Head((L["Defensive abilities: %s"]):format(L[CR.CLASS_NAMES[show] or show]))
    local list = CR.DefensiveFor(show, mine and Race() or nil)
    for _, kind in ipairs(CR.DEF_KIND_ORDER) do
        local rows = {}
        for _, d in ipairs(list) do
            if d.kind == kind then
                local status = mine and CA and CA.SpellStatus and CA.SpellStatus(d.name) or nil
                local name = status or (d.talent and (L["%s (talent)"]):format(d.name)) or d.name
                rows[#rows + 1] = ("%s: %s"):format(name, L[d.what])
            end
        end
        if #rows > 0 then
            out[#out + 1] = Head(L[CR.DEF_KIND_NAMES[kind]])
            for _, t in ipairs(rows) do Add(out, t) end
        end
    end
    if mine and CA and CA.MyEscapes then
        local esc = CA:MyEscapes(true)
        if #esc > 0 then
            out[#out + 1] = Head(L["From the Hardcore escapes guide"])
            for _, x in ipairs(esc) do Add(out, CA.EscapeLine(x)) end
        end
    end
    Add(out, Dim(L["Use them before your health is low: a shield at half health saves more than one at a tenth."]))
    if mine then out[#out + 1] = { text = L["Survival course in the Class academy"], onClick = function() CA:Run("survival") end } end
    return out
end

---------------------------------------------------------------------------
-- 8047 Difficulty against your level
---------------------------------------------------------------------------
function CK.DiffText(key, gap)
    local name = L[CK.DIFF_NAMES[key] or "?"]
    if not gap then return name end
    if gap > 0 then return (L["%s (%d levels above you)"]):format(name, gap) end
    if gap < 0 then return (L["%s (%d levels below you)"]):format(name, -gap) end
    return (L["%s (your level)"]):format(name)
end

function CK:CompareEnemy(e)
    local out = { Head((L["How hard %s is for you"]):format(e.name)) }
    local level = Level()
    local key, gap = CK.Difficulty(e.maxLevel, e.rank, level)
    if not key then
        Add(out, L["Its level isn't documented. Target it to see."])
    else
        local src = e.ref and L["the add-on's data"] or L["what the game showed"]
        Add(out, (L["Now: %s, from %s."]):format(CK.DiffText(key, gap), src))
        local comfy, grey = CK.Ladder(e.maxLevel, e.rank, (GetMaxPlayerLevel and tonumber(P(GetMaxPlayerLevel()))) or CK.MAX_LEVEL)
        if e.rank == "boss" then Add(out, L["A boss: take a full group whatever your level."])
        else
            if comfy and comfy > level then Add(out, (L["An even fight from level %d."]):format(comfy)) end
            if grey and grey > level then Add(out, (L["No experience from it from level %d."]):format(grey))
            elseif grey and grey <= level then Add(out, L["It gives you no experience any more."]) end
            if IsElite(e.rank) then Add(out, L["An elite counts as about three levels higher: most need a group."]) end
        end
    end
    local CJ = E.CombatJournal
    local rec = CJ and CJ.Against(CJ:Fights(), e.name)
    if rec and rec.n > 0 then
        out[#out + 1] = Head((L["Your record (%s)"]):format(E:ConfidenceLabel(CK.SeenConfidence(rec.n))))
        Add(out, (L["%d fights, about %d seconds each, lowest health %d%%, %d deaths."]):format(rec.n, rec.secs, Pct(rec.low), rec.deaths))
    end
    local ev = e.evidence
    if ev and ((ev.deaths or 0) + (ev.close or 0)) > 0 then
        Add(out, (L["It killed you %d times and nearly did %d times."]):format(ev.deaths or 0, ev.close or 0))
    end
    return out
end

-- The next steps of your route with monsters, each rated. { { idx, step, key, gap, top, elite, comfy } }.
function CK:Ahead()
    local SD = E.StepDanger
    local step, idx, guide = E:GetActiveStep()
    local out = {}
    if not (SD and guide and idx) then return out end
    local level = Level()
    for i = idx, math.min(#(guide.steps or {}), idx + CK.AHEAD) do
        local s = guide.steps[i]
        if type(s) == "table" and (not E.IsStepApplicable or E:IsStepApplicable(s)) then
            local risk = SD:Risk(s)
            if risk and tonumber(risk.maxLevel) then
                local rank = risk.elite and "elite" or "normal"
                local key, gap = CK.Difficulty(risk.maxLevel, rank, level)
                local comfy = CK.Ladder(risk.maxLevel, rank)
                out[#out + 1] = { idx = i, step = s, key = key, gap = gap, top = tonumber(risk.maxLevel), elite = risk.elite, comfy = comfy }
                if #out >= CK.AHEAD_SHOW then break end
            end
        end
    end
    return out
end

function CK:CompareLines(arg)
    if Trim(arg) ~= "" or (UnitExists and P(UnitExists("target"))) then
        local e = self:Enemy(arg, true)
        if e then return self:CompareEnemy(e) end
        if Trim(arg) ~= "" then return { (L["Nothing known about %s yet."]):format(arg) } end
    end
    local out = { Head(L["Enemies on your route ahead"]) }
    local rows = self:Ahead()
    for _, r in ipairs(rows) do
        local title = r.step.questId and E.QuestTitle and E:QuestTitle(r.step.questId) or (E.DescribeStep and E:DescribeStep(r.step)) or "?"
        local text = (L["Step %d, %s: monsters up to level %d%s, %s."]):format(r.idx, title, r.top, r.elite and (" " .. L["with elites"]) or "",
            CK.DiffText(r.key, r.gap):lower())
        if CK.DIFF_ORDER[r.key] >= CK.DIFF_ORDER.hard and r.comfy then text = text .. " " .. (L["Even from level %d."]):format(r.comfy) end
        Add(out, text)
    end
    if #rows == 0 then Add(out, L["No documented enemies in the next steps of your route."]) end
    Add(out, Dim(L["From the add-on's data: the levels of the monsters each quest needs. Not every enemy is listed."]))
    return out
end

---------------------------------------------------------------------------
-- 8049 Elite checklist
---------------------------------------------------------------------------
-- The checklist for an elite. facts = { level, elite = e, health, mana
-- (share or nil), group (members), escapes = { items from
-- HardcoreReadiness }, cc = { names that work }, interrupts = { names },
-- casts (the elite begins casts), deaths }. Returns { { ok, text } }. Pure.
function CK.EliteChecklist(f)
    local items = {}
    local function Item(ok, text) items[#items + 1] = { ok = ok, text = text } end
    local e = f.elite or {}
    local level = tonumber(f.level) or 1
    local top = tonumber(e.maxLevel)
    if top then
        local gap = top - level
        if e.rank == "boss" then Item(false, L["It's a boss: bring a full group."])
        elseif gap >= 0 then Item(false, (L["It is level %d and you are %d: elites at or above your level need a group."]):format(top, level))
        elseif gap >= -3 then Item(nil, (L["It is level %d and you are %d: hard alone."]):format(top, level))
        else Item(true, (L["It is level %d and you are %d."]):format(top, level)) end
    else
        Item(nil, L["Its level isn't known: target it to see."])
    end
    local group = tonumber(f.group) or 1
    if group > 1 then Item(true, (L["You're in a group of %d."]):format(group))
    else Item(top and top < level - 3 or nil, L["You're on your own."]) end
    if f.health then Item(f.health >= 0.9, (L["Health %d%%."]):format(Pct(f.health))) end
    if f.mana then Item(f.mana >= 0.8, (L["Mana %d%%."]):format(Pct(f.mana))) end
    for _, x in ipairs(f.escapes or {}) do
        if x.id ~= "health" then Item(x.ok, x.text) end
    end
    if e.rank ~= "boss" then
        if #(f.cc or {}) > 0 then Item(true, (L["Crowd control for its friends: %s."]):format(table.concat(f.cc, ", ")))
        elseif e.type then Item(nil, L["None of your crowd control works on its kind."]) end
    end
    if f.casts then
        if #(f.interrupts or {}) > 0 then Item(true, (L["It casts spells: your %s can stop them."]):format(f.interrupts[1]))
        else Item(nil, L["It casts spells: step out of its sight so it walks to you."]) end
    end
    if (f.deaths or 0) > 0 then Item(false, (L["It has killed you %d times before."]):format(f.deaths)) end
    return items
end

local function Share(cur, max)
    cur, max = tonumber(cur), tonumber(max)
    if not cur or not max or max <= 0 then return nil end
    return cur / max
end

function CK:EliteFacts(e, step)
    local CR, CA = E.CombatReference, E.ClassAcademy
    local class = ClassFile()
    local f = { level = Level(), elite = e }
    f.health = Share(P(UnitHealth and UnitHealth("player")), P(UnitHealthMax and UnitHealthMax("player")))
    local pt = UnitPowerType and P(UnitPowerType("player"))
    if pt == 0 then f.mana = Share(P(UnitPower and UnitPower("player", 0)), P(UnitPowerMax and UnitPowerMax("player", 0))) end
    f.group = GetNumGroupMembers and tonumber(P(GetNumGroupMembers())) or 1
    local HR = E.HardcoreReadiness
    if HR and HR.EscapeItems then
        local ok, items = pcall(HR.EscapeItems, HR, step, not (InCombatLockdown and InCombatLockdown()))
        f.escapes = ok and items or nil
    end
    f.cc, f.interrupts = {}, {}
    if CR and class and CA and CA.Known then
        if e and e.type then
            for _, w in ipairs(self:CCThatWorks(e.type, class)) do if w.known and w.cc.kind == "hold" then f.cc[#f.cc + 1] = w.cc.name end end
        end
        for _, i in ipairs(CR.InterruptsFor(class)) do if CA.Known(i.name) then f.interrupts[#f.interrupts + 1] = i.name end end
    end
    f.casts = e and e.seen and e.seen.cs and next(e.seen.cs) ~= nil or nil
    f.deaths = e and e.evidence and e.evidence.deaths or 0
    return f
end

function CK:EliteLines(arg)
    local out = {}
    local step = E:GetActiveStep()
    local e = self:Enemy(arg, true)
    if not e and Trim(arg) == "" then
        local SD = E.StepDanger
        local risk = SD and step and SD:Risk(step)
        if risk and risk.elite then
            e = { name = L["The elites on your step"], maxLevel = tonumber(risk.maxLevel), rank = "elite" }
        end
    end
    if not e then
        return { Trim(arg) == "" and L["Target an elite, or name one: /ag combat elite <name>."] or (L["Nothing known about %s yet."]):format(arg) }
    end
    out[#out + 1] = Head((L["Elite checklist: %s"]):format(e.name))
    if not IsElite(e.rank) then Add(out, (L["%s isn't an elite, as far as the data says."]):format(e.name)) end
    local items = CK.EliteChecklist(self:EliteFacts(e, step))
    local todo = 0
    for _, it in ipairs(items) do
        local mark = it.ok == true and "|cff66ff66[ok]|r" or it.ok == false and "|cffff6666[ ! ]|r" or "|cffcccccc[ ? ]|r"
        if it.ok == false then todo = todo + 1 end
        Add(out, mark .. " " .. it.text)
    end
    Add(out, todo == 0 and L["Ready as far as AetherGuide can tell."] or (L["%d things to sort out first."]):format(todo))
    if e.npcId or e.ref then out[#out + 1] = CK.Link(L["Enemy card"], "enemy " .. tostring(e.npcId or e.name)) end
    return out
end

-- A line under a step whose quest has elites, while you're on your own.
function CK:EliteNote(step)
    if not E:GetSetting("combatEliteLine") or type(step) ~= "table" or step.virtual then return nil end
    if step.dungeon then return nil end
    local SD = E.StepDanger
    if not (SD and SD.Risk) then return nil end
    local risk = SD:Risk(step)
    if not (risk and risk.elite) then return nil end
    local group = GetNumGroupMembers and tonumber(P(GetNumGroupMembers())) or 0
    if group > 1 then return nil end
    return E:ColorText("muted", L["Elites on this quest: /ag combat elite has a checklist."])
end
E:RegisterNoteLine("combatElite", function(step) return CK:EliteNote(step) end, 8)

---------------------------------------------------------------------------
-- 8043 / 8048 The journal and the last fight
---------------------------------------------------------------------------
function CK:JournalLines(arg)
    local CJ = E.CombatJournal
    local out = {}
    if not CJ then return out end
    local word = Lower(Trim(arg))
    if word == "on" and CJ.Available and not CJ:Available() then
        E:Print(L["This game client doesn't give add-ons the combat log, so the combat journal can't run here."])
        return nil
    end
    if word == "on" or word == "off" then
        E:SetSetting("combatJournal", word == "on")
        E:Print(word == "on" and L["Combat journal on: each fight is summed up from now on."] or L["Combat journal off. What it kept stays until you clear it."])
        return nil
    elseif word == "clear" then
        CJ:Clear()
        E:Print(L["Combat journal cleared."])
        return nil
    end
    out[#out + 1] = Head(L["Combat journal"])
    Add(out, CJ:On() and L["On: each fight is summed up. /ag combat journal off stops it."]
        or L["Off. /ag combat journal on sums up each fight from the combat log, on this computer only."])
    local fights = CJ:Fights()
    local s = CJ.Summary(fights)
    if s.n == 0 then
        Add(out, L["No fights kept yet."])
        return out
    end
    Add(out, (L["%d fights: about %d seconds and %d damage taken each, %d kills."]):format(s.n, s.secs, s.taken, s.kills))
    Add(out, (L["Lowest health %d%%; %d close fights; %d deaths."]):format(Pct(s.low), s.close, s.deaths))
    if #s.foes > 0 then
        out[#out + 1] = Head(L["Hardest hitters"])
        for _, f in ipairs(s.foes) do
            local name = f.n
            out[#out + 1] = { text = "  " .. (L["%s: %d damage a fight (%d fights)"]):format(name, f.avg, f.fights), onClick = function() CK:Run("enemy " .. name) end }
        end
    end
    out[#out + 1] = Head(L["Last fights"])
    for i = #fights, math.max(1, #fights - 4), -1 do
        local n = #fights - i + 1
        out[#out + 1] = CK.Link("  " .. CK.FightTitle(fights[i]), "last " .. n)
    end
    out[#out + 1] = CK.Link(L["Clear the journal"], "journal clear")
    return out
end

function CK.FightTitle(r)
    local names = {}
    for _, f in ipairs(r.foes or {}) do names[#names + 1] = (f.c or 1) > 1 and ("%s x%d"):format(f.n, f.c) or f.n end
    local text = (L["%s: %d seconds, lowest health %d%%"]):format(table.concat(names, ", "), r.secs or 0, Pct(r.low))
    if r.died then text = text .. " " .. L["(died)"] end
    return text
end

function CK:LastLines(arg)
    local CJ = E.CombatJournal
    local out = {}
    local fights = CJ and CJ:Fights() or {}
    local n = math.max(1, tonumber(Trim(arg)) or 1)
    local r = fights[#fights - n + 1]
    if not r then
        out[#out + 1] = Head(L["After the fight"])
        if not (CJ and CJ:On()) then Add(out, L["The combat journal is off. /ag combat journal on sums up your fights so they can be looked back on."])
        else Add(out, L["No fight kept yet."]) end
        Add(out, L["Your close calls and deaths: /ag survival last."])
        return out
    end
    out[#out + 1] = Head((L["After the fight: %s"]):format(CK.FightTitle(r)))
    Add(out, (L["Damage taken %d, dealt %d; %d kills."]):format(r.taken or 0, r.done or 0, r.kills or 0))
    for _, s in ipairs(r.spells or {}) do Add(out, (L["%s's %s hit you %d times for %d."]):format(s.by, s.n, s.c, s.d)) end
    local f = CJ.Findings(r, CJ:Context())
    if #f.good > 0 then
        out[#out + 1] = Head(L["What went well"])
        for _, t in ipairs(f.good) do Add(out, t) end
    end
    out[#out + 1] = Head(L["To prepare next time"])
    if #f.prep == 0 then Add(out, L["Nothing stood out."]) end
    for _, p in ipairs(f.prep) do Add(out, p.text) end
    Add(out, Dim(L["Seen by you: from the combat log of this fight."]))
    for _, foe in ipairs(r.foes or {}) do
        local name = foe.n
        out[#out + 1] = { text = (L["Enemy card: %s"]):format(name), onClick = function() CK:Run("enemy " .. name) end }
    end
    return out
end

---------------------------------------------------------------------------
-- 8050 Combat words
---------------------------------------------------------------------------
function CK:TermLines()
    local CR, SX = E.CombatReference, E.StepExperience
    local out = { Head(L["Combat words"]) }
    if not (CR and SX) then return out end
    for _, id in ipairs(CR.CombatTermIds(SX)) do
        local t = SX.TERM_BY_ID[id]
        if t then Add(out, L[t.text]) end
    end
    Add(out, Dim(L["/ag explain <word> explains one. With the step text set to beginner, these words are explained in your steps too."]))
    return out
end

---------------------------------------------------------------------------
-- /ag combat
---------------------------------------------------------------------------
CK.PARTS = {
    { word = "enemy", label = "Enemy card", help = "what's known about an enemy (/ag combat enemy [name]; your target without one)" },
    { word = "prep", label = "Get ready for an enemy", help = "what to prepare for a kind of enemy (/ag combat prep [undead||elite||caster||...] or an enemy)" },
    { word = "elite", label = "Elite checklist", help = "a checklist before fighting an elite (/ag combat elite [name])" },
    { word = "compare", label = "How hard it is for you", help = "an enemy's level against yours, or the enemies on your route ahead (/ag combat compare [name])" },
    { word = "cc", label = "Crowd control", help = "ways to hold an enemy, what they work on and their limits (/ag combat cc [kind||all])" },
    { word = "defense", label = "Defensive abilities", help = "your class's abilities to take less damage, heal or get away (/ag combat defense [class])" },
    { word = "resist", label = "Resistances", help = "what enemies resist, documented or seen by you (/ag combat resist [name])" },
    { word = "journal", label = "Combat journal", help = "your fights summed up (/ag combat journal [on||off||clear])" },
    { word = "last", label = "After the fight", help = "what to prepare after your last fight (/ag combat last [n])" },
    { word = "terms", label = "Combat words", help = "combat words explained" },
}

function CK:HomeLines()
    local out = { Head(L["Combat knowledge"]) }
    for _, p in ipairs(CK.PARTS) do out[#out + 1] = CK.Link("  " .. L[p.label], p.word) end
    local CJ = E.CombatJournal
    Add(out, Dim(CJ and CJ:On() and L["The combat journal is on."] or L["The combat journal is off: /ag combat journal on."]))
    return out
end

local SHOWN = {
    enemy = function(arg) CK:ShowEnemy(arg) end,
    prep = function(arg) CK.Show("CombatPrep", L["Get ready"], CK:PrepLines(arg)) end,
    elite = function(arg) CK.Show("CombatElite", L["Elite checklist"], CK:EliteLines(arg)) end,
    compare = function(arg) CK.Show("CombatCompare", L["How hard it is"], CK:CompareLines(arg)) end,
    cc = function(arg) CK.Show("CombatCC", L["Crowd control"], CK:CCLines(arg)) end,
    defense = function(arg) CK.Show("CombatDefense", L["Defensive abilities"], CK:DefenseLines(arg)) end,
    resist = function(arg) CK.Show("CombatResist", L["Resistances"], CK:ResistLines(arg)) end,
    journal = function(arg)
        local lines = CK:JournalLines(arg)
        if lines then CK.Show("CombatJournal", L["Combat journal"], lines) end
    end,
    last = function(arg) CK.Show("CombatLast", L["After the fight"], CK:LastLines(arg)) end,
    terms = function() CK.Show("CombatTerms", L["Combat words"], CK:TermLines()) end,
}
SHOWN.defence, SHOWN.target, SHOWN.words = SHOWN.defense, SHOWN.enemy, SHOWN.terms

function CK:Run(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = Lower(word)
    if word == "" then return CK.Show("CombatKnowledge", L["Combat knowledge"], self:HomeLines()) end
    local fn = SHOWN[word]
    if not fn then
        E:Print(L["Parts of /ag combat:"])
        for _, p in ipairs(CK.PARTS) do AetherGuide.Out(("  %s: %s"):format(p.word, L[p.help])) end
        return
    end
    local ok, err = pcall(fn, arg or "")
    if not ok and E.ReportError then E:ReportError("combat " .. word, err) end
end

E:RegisterSlash("combat", function(rest) CK:Run(rest) end,
    L["what's known about enemies and how to get ready: enemy cards, elites, crowd control, defenses, resistances, your combat journal (/ag combat [part])"])

-- /ag academy defense (the Class Academy's survival side).
local CA = E.ClassAcademy
if CA and CA.AddPart then
    CA:AddPart("defense", function(arg) CK.Show("CombatDefense", L["Defensive abilities"], CK:DefenseLines(arg)) end,
        L["your class's defensive abilities (/ag academy defense [class])"], L["Defensive abilities"])
end

---------------------------------------------------------------------------
-- The Knowledge Center: "enemy" and "combat"
---------------------------------------------------------------------------
local function Plain(lines)
    local out = {}
    for _, l in ipairs(lines or {}) do
        local t = type(l) == "table" and l.text or l
        if t then out[#out + 1] = (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", "")) end
    end
    return out
end

E:RegisterKnowledgeProvider("enemy", {
    search = function(query, limit)
        local out, seen = {}, {}
        limit = limit or 20
        local function Push(name, id, detail)
            if seen[name] or #out >= limit then return end
            seen[name] = true
            out[#out + 1] = { id = id or name, title = name, detail = detail, command = "/ag combat enemy " .. tostring(id or name) }
        end
        local CJ = E.CombatJournal
        for name in pairs(CJ and CJ:Enemies(false) or {}) do
            if Lower(name):find(query, 1, true) then Push(name, nil, L["Fought by you"]) end
        end
        local DE = E.DangerEvidence
        local ok, stats = false, nil
        if DE and DE.Stats then ok, stats = pcall(DE.Stats, DE) end
        for name in pairs(ok and type(stats) == "table" and stats.enemies or {}) do
            if Lower(name):find(query, 1, true) then Push(name, nil, L["Has hurt you"]) end
        end
        local npcs = CK.NpcData(false)
        local n = 0
        for id, r in pairs(type(npcs) == "table" and npcs or {}) do
            if type(r) == "table" and not r.friendlyToFaction and (r.elite or r.rare or (tonumber(r.rank) or 0) > 0)
                and type(r.name) == "string" and Lower(r.name):find(query, 1, true) then
                Push(r.name, id, (L["%s, level %d"]):format(L[CK.RANK_NAMES[CK.RankOf(r)] or "Normal"], tonumber(r.maxLevel) or 0))
                n = n + 1
                if n >= CK.SEARCH_SCAN then break end
            end
        end
        return out
    end,
    inspect = function(id)
        local e = CK:Enemy(tostring(id), false)
        return e and Plain(CK:CardLines(e)) or nil
    end,
})

E:RegisterKnowledgeProvider("combat", {
    search = function(query, limit)
        local CR = E.CombatReference
        local out = {}
        if not CR then return out end
        local function Push(id, title, detail, command)
            if #out < (limit or 20) then out[#out + 1] = { id = id, title = title, detail = detail, command = command } end
        end
        for _, c in ipairs(CR.CC) do
            if Lower(c.name):find(query, 1, true) then
                Push("cc:" .. c.name, c.name, (L["Crowd control (%s)"]):format(L[CR.CLASS_NAMES[c.class]]), "/ag combat cc all")
            end
        end
        for class, list in pairs(CR.DEFENSIVE) do
            for _, d in ipairs(list) do
                if Lower(d.name):find(query, 1, true) then
                    Push("def:" .. class .. ":" .. d.name, d.name, (L["Defensive ability (%s)"]):format(L[CR.CLASS_NAMES[class]]), "/ag combat defense " .. class:lower())
                end
            end
        end
        for _, p in ipairs(CR.PROFILES) do
            if Lower(L[p.title]):find(query, 1, true) or p.id:find(query, 1, true) then
                Push("prep:" .. p.id, (L["Fighting %s"]):format(L[p.title]:lower()), L["Preparation profile"], "/ag combat prep " .. p.id)
            end
        end
        return out
    end,
    inspect = function(id)
        local CR = E.CombatReference
        id = tostring(id or "")
        local cc = id:match("^cc:(.+)$")
        if cc then
            for _, c in ipairs(CR.CC) do if c.name == cc then return { CK.CCLine(c) } end end
        end
        local class, def = id:match("^def:(%u+):(.+)$")
        if def then
            for _, d in ipairs(CR.DEFENSIVE[class] or {}) do if d.name == def then return { ("%s: %s"):format(d.name, L[d.what]) } end end
        end
        local prep = id:match("^prep:(.+)$")
        if prep then return Plain(CK:PrepLines(prep)) end
        return nil
    end,
})
local KC = E.KnowledgeCenter
if KC and KC.KIND_LABELS then
    KC.KIND_LABELS.enemy = "Enemy"
    KC.KIND_LABELS.combat = "Combat knowledge"
end

---------------------------------------------------------------------------
-- Dashboard home (order 95) and the Adventure Director
---------------------------------------------------------------------------
CK.FRESH = 1800   -- seconds a fight stays worth a home line

local function Clock() return (time and time()) or os.time() end

-- The last fight's report, while it's fresh and has something to learn.
function CK:FreshLesson()
    local CJ = E.CombatJournal
    if not (CJ and CJ:On()) then return nil end
    local fights = CJ:Fights()
    local r = fights[#fights]
    if not r or not r.at or Clock() - r.at > CK.FRESH then return nil end
    local f = CJ.Findings(r, CJ:Context())
    if #f.prep == 0 then return nil end
    return r, f
end

function CK.HomeItems()
    local out = {}
    local r, f = CK:FreshLesson()
    if r then
        out[#out + 1] = { text = (L["Last fight: %d things to learn"]):format(#f.prep), click = function() CK:Run("last") end,
            tip = function() return L["After the fight"], { f.prep[1].text, L["Click for the whole report."] } end }
    end
    local step = E:GetActiveStep()
    if CK:EliteNote(step) then
        out[#out + 1] = { text = L["Elites ahead: checklist"], click = function() CK:Run("elite") end,
            tip = function() return L["Elite checklist"], { L["Your step's quest has elite enemies."] } end }
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "combatKnowledge", order = 95, head = L["Combat knowledge"], items = function() return CK.HomeItems() end })
end

E:RegisterOpportunitySource("combatLesson", function()
    local r, f = CK:FreshLesson()
    if not r then return {} end
    return { { id = "combatLesson:" .. tostring(r.at), kind = "learning", title = L["Learn from your last fight"],
        why = f.prep[1].text, minutes = 1, difficulty = 1, reward = 0.2, relevance = 0.6, verified = true,
        command = "/ag combat last" } }
end)
