-- AetherGuide/CharacterGrowth.lua
-- 7.0 phase 04, advanced character progression. This file holds /ag
-- character (the one command for the phase: other files add parts to it
-- with CharacterHub:Add) and four of the features:
--
--   * Character development tree (7031): /ag character tree, your
--     character as branches: level, abilities and training, talents,
--     equipment, professions and unlocks, each with what's done and what
--     comes next. Read from the character overview's parts (/ag me).
--   * Character power progression (7033): /ag character power, item level,
--     gear score, main stats, armor and resistances now, against when you
--     started keeping them and a level ago. Kept only with "Keep a
--     progression history" on (Gear section): a snapshot on each level
--     and after a gear change, newest 120, /ag character power clear.
--   * Alt progression comparison (7039): /ag character alts, your
--     characters side by side: level, item level, professions,
--     attunements and, with the history on, the levels seen in the last
--     week and days a level, from what this computer saw.
--   * Character achievement portfolio (7040): /ag character portfolio,
--     your milestones: levels, profession skill, item level, guides and
--     dungeons finished, attunements, plus your records (/ag records), the
--     survival journal and your own entries (/ag character portfolio add
--     <text>). Noted only with "Keep an achievement portfolio" on, newest
--     200, /ag character portfolio clear.
-- The dashboard's home has a "Your character" row with every part.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local CG = {}
E.CharacterGrowth = CG

CG.KEEP_POWER = 120       -- power snapshots kept per character
CG.KEEP_LEVELS = 60       -- level times kept per character (alts)
CG.KEEP_PORTFOLIO = 200   -- portfolio entries kept per character
CG.WEEK = 7 * 86400
CG.SKILL_STEPS = { 75, 150, 225, 300 }
CG.ILVL_STEP = 10
CG.SCHOOLS = { 2, 3, 4, 5, 6 } -- fire, nature, frost, shadow, arcane (UnitResistance index)

local function P(v) return E.Plain(v) end
local function Now() return (time and time()) or 0 end
local function Level() return math.max(tonumber(P(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0) end
local function ClassFile()
    local c = UnitClass and select(2, UnitClass("player"))
    return P(c)
end

---------------------------------------------------------------------------
-- /ag character: the parts
---------------------------------------------------------------------------
local CH = E.CharacterHub or { subs = {}, order = {} }
E.CharacterHub = CH

-- A part of /ag character: word, fn(rest), help text, label for the
-- dashboard row (nil leaves it off the row).
function CH:Add(word, fn, help, label)
    if type(word) ~= "string" or type(fn) ~= "function" then return false end
    if not self.subs[word] then self.order[#self.order + 1] = word end
    self.subs[word] = { fn = fn, help = help, label = label }
    return true
end

-- "set add tank 123" -> "set", "add tank 123". Pure.
function CH.Split(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    return (word or ""):lower(), arg or ""
end

function CH:Run(rest)
    local word, arg = CH.Split(rest)
    if word == "" then word = "tree" end
    local sub = self.subs[word]
    if not sub then
        E:Print(L["Parts of /ag character:"])
        for _, w in ipairs(self.order) do AetherGuide.Out(("  %s: %s"):format(w, self.subs[w].help or "")) end
        return
    end
    local ok, err = pcall(sub.fn, arg)
    if not ok and E.ReportError then E:ReportError("character " .. word, err) end
end

-- Show lines in the shared list window, or in chat without it.
function CH.Show(key, title, lines)
    local items = {}
    for _, l in ipairs(lines or {}) do
        items[#items + 1] = type(l) == "table" and l or { text = tostring(l) }
    end
    local S = E.Social
    if S and S.ShowList and E.ApplyGlassStyle and UIParent then
        return S:ShowList(key, title, items)
    end
    E:Print(title)
    for _, it in ipairs(items) do AetherGuide.Out("  " .. (it.text or "")) end
end

function CH.Head(text) return E:ThemeText("|cffffd966") .. text .. "|r" end

E:RegisterSlash("character", function(rest) CH:Run(rest) end,
    L["your character: tree, power, abilities, talents, gear, sets, resistances, prep, alts, portfolio (/ag character <part>)"])

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
E:RegisterSetting({
    key = "trackPower", section = "gear", default = false,
    label = L["Keep a progression history"],
    tooltip = L["Note your item level, main stats and resistances on each level and after gear changes, and when each of your characters levels, for /ag character power and /ag character alts. Kept on this computer, newest 120 only."],
})
E:RegisterSetting({
    key = "keepPortfolio", section = "gear", default = false,
    label = L["Keep an achievement portfolio"],
    tooltip = L["Note milestones as you reach them: levels, profession skill, item level, guides, dungeons and attunements, for /ag character portfolio. Kept on this computer, newest 200 only."],
})

---------------------------------------------------------------------------
-- 7031 Character development tree
---------------------------------------------------------------------------
-- facts = { level, xp share, abilities, trainAt, trainCost, trainNames,
--   spec, role, followed, picks, unspent, nextTalent, nextWhy, ilvl,
--   durability, wish, wishHere, sets = { { name, have, total } },
--   professions = { { name, rank } }, attune = { { name, done } },
--   weapon = { name, rank, max } }.
-- Returns { { depth, text, mark } }, mark "done", "next" or nil. Pure.
function CG.TreeNodes(f)
    f = f or {}
    local out = {}
    local function N(depth, text, mark) out[#out + 1] = { depth = depth, text = text, mark = mark } end
    local level = f.level or 1
    if level >= 60 then N(0, L["Level 60"], "done")
    else N(0, (L["Level %d, %d%% to %d"]):format(level, math.floor((f.xp or 0) * 100), level + 1)) end

    N(0, (L["Abilities: %d known"]):format(f.abilities or 0))
    if f.trainAt and f.trainAt <= level then
        N(1, (L["New spells waiting at your trainer (%s)"]):format(f.trainCost or "?"), "next")
    elseif f.trainAt then
        N(1, (L["Next training at level %d"]):format(f.trainAt), "next")
    elseif level < 60 then
        N(1, L["Open your class trainer once to learn when your next spells come"])
    end
    if f.trainNames and #f.trainNames > 0 then
        local names = {}
        for i = 1, math.min(4, #f.trainNames) do names[i] = f.trainNames[i] end
        N(2, (L["Then: %s"]):format(table.concat(names, ", ")))
    end

    if f.spec then
        N(0, (L["Talents: %s"]):format(f.spec) .. (f.role and (" (" .. f.role .. ")") or ""))
        if f.picks and f.picks > 0 then
            N(1, (L["%d of %d build points spent as the build says"]):format(f.followed or 0, f.picks), (f.followed or 0) >= f.picks and "done" or nil)
        end
        if (f.unspent or 0) > 0 then N(1, (L["%d points to spend"]):format(f.unspent), "next") end
        if f.nextTalent then
            N(1, (L["Next talent: %s"]):format(f.nextTalent), "next")
            if f.nextWhy then N(2, f.nextWhy) end
        end
    elseif level >= 10 then
        N(0, L["Talents: no build picked (/ag spec)"])
        if (f.unspent or 0) > 0 then N(1, (L["%d points to spend"]):format(f.unspent), "next") end
    end

    local gear = {}
    if f.ilvl then gear[#gear + 1] = (L["item level %d"]):format(math.floor(f.ilvl + 0.5)) end
    if f.durability then gear[#gear + 1] = (L["%d%% durability"]):format(math.floor(f.durability * 100 + 0.5)) end
    N(0, #gear > 0 and (L["Equipment: %s"]):format(table.concat(gear, ", ")) or L["Equipment"])
    if (f.wish or 0) > 0 then
        N(1, (L["Loot wishlist: %d items, %d in dungeons at your level"]):format(f.wish, f.wishHere or 0), (f.wishHere or 0) > 0 and "next" or nil)
    end
    for _, s in ipairs(f.sets or {}) do
        N(1, (L["Gear set %s: %d of %d"]):format(s.name, s.have, s.total), s.have >= s.total and "done" or nil)
    end
    if not f.sets or #f.sets == 0 then N(1, L["No gear sets yet (/ag character set new <name>)"]) end

    if f.professions and #f.professions > 0 then
        N(0, L["Professions"])
        for _, p in ipairs(f.professions) do
            local nextStep
            for _, s in ipairs(CG.SKILL_STEPS) do if p.rank < s then nextStep = s; break end end
            N(1, nextStep and (L["%s %d, next mark %d"]):format(p.name, p.rank, nextStep) or ("%s %d"):format(p.name, p.rank),
                not nextStep and "done" or nil)
        end
    else
        N(0, L["Professions: none yet"])
    end

    local unlocks = {}
    for _, a in ipairs(f.attune or {}) do unlocks[#unlocks + 1] = a end
    if #unlocks > 0 or f.weapon then
        N(0, L["Unlocks"])
        for _, a in ipairs(unlocks) do N(1, a.name, a.done and "done" or nil) end
        if f.weapon then
            N(1, (L["Weapon skill furthest behind: %s %d of %d"]):format(f.weapon.name, f.weapon.rank, f.weapon.max), "next")
        end
    end
    return out
end

-- The nodes as text lines. Pure.
function CG.TreeText(nodes)
    local out = {}
    for _, n in ipairs(nodes) do
        local mark = n.mark == "done" and ("|cff66ff99" .. L["[done]"] .. "|r ")
            or n.mark == "next" and ("|cffffd966" .. L["[next]"] .. "|r ") or ""
        local lead = n.depth == 0 and "" or (string.rep("   ", n.depth - 1) .. " - ")
        out[#out + 1] = lead .. mark .. n.text
    end
    return out
end

local function KnownAbilities()
    local AC = E.AbilityCenter
    if AC and AC.Known then
        local ok, list = pcall(AC.Known, AC)
        if ok and type(list) == "table" then return #list end
    end
    local SR = E.SpellRanks
    local n = 0
    if SR and SR.Known then for _ in pairs(SR:Known()) do n = n + 1 end end
    return n
end

function CG:TreeFacts()
    local f = { level = Level() }
    local xp, xpMax = tonumber(P(UnitXP and UnitXP("player"))), tonumber(P(UnitXPMax and UnitXPMax("player")))
    if xp and xpMax and xpMax > 0 then f.xp = xp / xpMax end
    f.abilities = KnownAbilities()
    local TC = E.TrainingCost
    if TC and TC.Next then
        local at, cost = TC:Next(f.level - 1)
        f.trainAt = at
        if cost then f.trainCost = (E.Guidance and E.Guidance.Money and E.Guidance.Money(cost)) or tostring(cost) end
        local AC = E.AbilityCenter
        if at and AC and AC.TrainerNames then f.trainNames = AC:TrainerNames(at) end
    end
    local TO = E.TalentOrder
    local spec = TO and TO.Spec and TO:Spec(true)
    if spec then
        f.spec = spec.name or spec.id
        f.role = TO.RoleText and TO.RoleText(spec)
        f.picks = #(spec.picks or {})
        f.followed = TO:Followed(spec)
        local u = TO:Upcoming(1, true)[1]
        if u then
            f.nextTalent = ("%s (%d/%d)"):format(u.name, u.rank, u.maxRank)
            local why = TO:Why(u.key)
            if why then f.nextWhy = E:PackText(why) end
        end
    end
    local T = E.Talents
    f.unspent = T and T.Unspent and T:Unspent() or 0
    local RR = E.RaidReady
    f.ilvl = RR and RR.AverageItemLevel and RR:AverageItemLevel()
    local HS = E.HardcoreStyle
    f.durability = HS and HS.Durability and HS.Durability()
    local DG = E.DungeonGear
    if DG and DG.Wishes then
        local DD = E.DungeonData
        local guides = DD and DD.Walkthroughs and DD:Walkthroughs() or {}
        local n, here = 0, 0
        for _, e in pairs(DG.Wishes()) do
            n = n + 1
            if type(e) == "table" and e.iid and DG.Suits(guides[e.iid], f.level) then here = here + 1 end
        end
        f.wish, f.wishHere = n, here
    end
    local GP = E.GearPaths
    if GP and GP.SetProgress then
        f.sets = {}
        for _, s in ipairs(GP:Sets()) do
            local have, total = GP:SetProgress(s)
            f.sets[#f.sets + 1] = { name = s.name, have = have, total = total }
        end
    end
    local B = E.Branches
    f.professions = {}
    for _, p in ipairs({ "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Leatherworking",
        "Mining", "Skinning", "Tailoring", "Cooking", "First Aid", "Fishing" }) do
        local s = B and B.GetProfessionSkill and B:GetProfessionSkill(p)
        if s and s > 0 then f.professions[#f.professions + 1] = { name = L[p] or p, rank = s } end
    end
    if RR and RR.LoadedAttunements then
        f.attune = {}
        for _, g in ipairs(RR:LoadedAttunements()) do
            f.attune[#f.attune + 1] = { name = tostring(g.title), done = RR:Finished(g) }
        end
    end
    local W = E.WeaponSkills
    local skills = W and W.Skills and W:Skills() or {}
    if skills[1] and (skills[1].rank or 0) < (skills[1].max or 0) then
        f.weapon = { name = tostring(skills[1].name), rank = skills[1].rank or 0, max = skills[1].max or 0 }
    end
    return f
end

function CG:ShowTree()
    local lines = CG.TreeText(CG.TreeNodes(self:TreeFacts()))
    table.insert(lines, 1, L["What's done and what comes next, branch by branch:"])
    CH.Show("CharacterTree", L["Character development"], lines)
end

CH:Add("tree", function() CG:ShowTree() end,
    L["your character as branches: abilities, talents, equipment, professions and unlocks"], L["Development"])

---------------------------------------------------------------------------
-- 7033 Character power progression
---------------------------------------------------------------------------
CG.STAT_NAMES = { L["Strength"], L["Agility"], L["Stamina"], L["Intellect"], L["Spirit"] }
CG.SCHOOL_NAMES = { [1] = L["Holy"], [2] = L["Fire"], [3] = L["Nature"], [4] = L["Frost"], [5] = L["Shadow"], [6] = L["Arcane"] }

local function PowerOn() return E:GetSetting("trackPower") == true end

local function PowerLog()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.powerLog) ~= "table" then AetherGuideCharDB.powerLog = {} end
    return AetherGuideCharDB.powerLog
end
CG.PowerLog = PowerLog

-- read = { level, ilvl, score, stat(i), armor, resist(i), items } (functions
-- or values). Returns a snapshot. Pure given read.
function CG.Snapshot(read, t)
    local s = { t = t or 0, lvl = read.level, il = read.ilvl and math.floor(read.ilvl * 10 + 0.5) / 10 or nil,
        sc = read.score and math.floor(read.score + 0.5) or nil, st = {}, ar = read.armor, rs = {} }
    for i = 1, 5 do s.st[i] = read.stat and read.stat(i) or 0 end
    for _, i in ipairs(CG.SCHOOLS) do s.rs[i] = read.resist and read.resist(i) or 0 end
    s.items = read.items
    return s
end

-- Did anything worth keeping change between two snapshots? Pure.
function CG.Changed(a, b)
    if not a or not b then return true end
    if a.lvl ~= b.lvl or a.il ~= b.il or a.sc ~= b.sc or a.ar ~= b.ar then return true end
    for i = 1, 5 do if (a.st[i] or 0) ~= (b.st[i] or 0) then return true end end
    for _, i in ipairs(CG.SCHOOLS) do if (a.rs[i] or 0) ~= (b.rs[i] or 0) then return true end end
    return false
end

-- Slots whose item changed: { slot, ... }. Pure.
function CG.SlotsChanged(a, b)
    local out = {}
    if not (a and b and a.items and b.items) then return out end
    for slot = 1, 19 do
        if (a.items[slot] or 0) ~= (b.items[slot] or 0) then out[#out + 1] = slot end
    end
    return out
end

-- Add a snapshot when something changed; only the newest keeps its item
-- list (the one before keeps the slots that changed). Pure on the log.
function CG.PushPower(log, s, keep)
    local last = log[#log]
    if last and not CG.Changed(last, s) then return false end
    if last then
        local changed = CG.SlotsChanged(last, s)
        if #changed > 0 then s.ch = changed end
        last.items = nil
    end
    log[#log + 1] = s
    while #log > (keep or CG.KEEP_POWER) do table.remove(log, 1) end
    return true
end

-- Differences b - a: { { label, from, to } } for item level, score, stats,
-- armor and resistances that moved. Pure.
function CG.PowerDiff(a, b)
    local out = {}
    if not (a and b) then return out end
    local function D(label, x, y) if x and y and x ~= y then out[#out + 1] = { label = label, from = x, to = y } end end
    D(L["Item level"], a.il, b.il)
    D(L["Gear score"], a.sc, b.sc)
    for i = 1, 5 do D(CG.STAT_NAMES[i], a.st and a.st[i], b.st and b.st[i]) end
    D(L["Armor"], a.ar, b.ar)
    for _, i in ipairs(CG.SCHOOLS) do D((L["%s resistance"]):format(CG.SCHOOL_NAMES[i]), a.rs and a.rs[i], b.rs and b.rs[i]) end
    return out
end

function CG.DiffText(diff, max)
    local parts = {}
    for i = 1, math.min(max or #diff, #diff) do
        local d = diff[i]
        local delta = d.to - d.from
        parts[#parts + 1] = ("%s %s%s"):format(d.label, delta > 0 and "+" or "", (math.floor(delta * 10 + 0.5) / 10))
    end
    return table.concat(parts, ", ")
end

local function GearScore()
    local G = E.Gear
    if not (G and G.Score and G.Equipped) then return nil end
    local class, total = ClassFile(), 0
    for slot = 1, 18 do
        local link = G.Equipped(slot)
        if link then
            local ok, s = pcall(G.Score, G, P(link), class, Level())
            if ok and s then total = total + s end
        end
    end
    return total
end

function CG:ReadPower()
    local RR = E.RaidReady
    local items = {}
    if GetInventoryItemID then
        for slot = 1, 19 do items[slot] = tonumber(P(GetInventoryItemID("player", slot))) or nil end
    end
    return CG.Snapshot({
        level = Level(),
        ilvl = RR and RR.AverageItemLevel and RR:AverageItemLevel(),
        score = GearScore(),
        stat = function(i)
            if not UnitStat then return 0 end
            local _, eff = UnitStat("player", i)
            return tonumber(P(eff)) or 0
        end,
        armor = UnitArmor and tonumber(P(select(2, UnitArmor("player")))) or nil,
        resist = function(i)
            if not UnitResistance then return 0 end
            local _, total = UnitResistance("player", i)
            return tonumber(P(total)) or 0
        end,
        items = items,
    }, Now())
end

function CG:NotePower()
    if not PowerOn() then return false end
    if InCombatLockdown and InCombatLockdown() then self.powerDirty = true; return false end
    self.powerDirty = false
    local ok, s = pcall(self.ReadPower, self)
    if not ok or not s then return false end
    local added = CG.PushPower(PowerLog(), s)
    if added then self:NoteAltProgress(s) end
    return added
end

-- The snapshot closest before a level (the last one at it or under).
function CG.AtLevel(log, level)
    local best
    for _, s in ipairs(log) do if (s.lvl or 0) <= level then best = s end end
    return best
end

function CG:PowerLines()
    local out = {}
    local now = self:ReadPower()
    local stats = {}
    for i = 1, 5 do stats[#stats + 1] = ("%s %d"):format(CG.STAT_NAMES[i], now.st[i] or 0) end
    out[#out + 1] = CH.Head(L["Now"])
    out[#out + 1] = (L["Level %d, item level %s, gear score %s"]):format(now.lvl or 0, now.il and tostring(now.il) or "?", now.sc and tostring(now.sc) or "?")
    out[#out + 1] = "  " .. table.concat(stats, ", ") .. (now.ar and (", " .. (L["Armor %d"]):format(now.ar)) or "")
    local res = {}
    for _, i in ipairs(CG.SCHOOLS) do if (now.rs[i] or 0) > 0 then res[#res + 1] = ("%s %d"):format(CG.SCHOOL_NAMES[i], now.rs[i]) end end
    if #res > 0 then out[#out + 1] = "  " .. (L["Resistances: %s"]):format(table.concat(res, ", ")) end
    out[#out + 1] = L["Gear score: your gear's stats times your class's stat weights, the same score the gear advisor uses."]
    local log = PowerLog()
    if not PowerOn() and #log == 0 then
        out[#out + 1] = L["Turn on \"Keep a progression history\" (Gear) to see how this changes over time."]
        return out
    end
    if #log == 0 then out[#out + 1] = L["Nothing noted yet: the first snapshot comes on your next level or gear change."]; return out end
    local first = log[1]
    local since = CG.PowerDiff(first, now)
    out[#out + 1] = CH.Head((L["Since level %d"]):format(first.lvl or 0))
    out[#out + 1] = #since > 0 and ("  " .. CG.DiffText(since)) or ("  " .. L["No change."])
    if (now.lvl or 1) > 1 then
        local ago = CG.AtLevel(log, (now.lvl or 1) - 1)
        if ago and ago ~= first then
            local d = CG.PowerDiff(ago, now)
            out[#out + 1] = CH.Head(L["Since a level ago"])
            out[#out + 1] = #d > 0 and ("  " .. CG.DiffText(d)) or ("  " .. L["No change."])
        end
    end
    out[#out + 1] = CH.Head(L["Latest changes"])
    for i = #log, math.max(2, #log - 7), -1 do
        local d = CG.PowerDiff(log[i - 1], log[i])
        if #d > 0 then
            local slots = ""
            if log[i].ch and #log[i].ch > 0 then slots = " " .. (L["(%d items changed)"]):format(#log[i].ch) end
            local when = date and date("%d %b", log[i].t or 0) or ""
            out[#out + 1] = ("  %s, %s: %s%s"):format(when, (L["level %d"]):format(log[i].lvl or 0), CG.DiffText(d, 4), slots)
        end
    end
    return out
end

CH:Add("power", function(arg)
    if arg:lower() == "clear" then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.powerLog = {} end
        E:Print(L["Progression history cleared for this character."])
        return
    end
    CH.Show("CharacterPower", L["Character power"], CG:PowerLines())
end, L["item level, gear score, stats and resistances, and how they changed (clear empties it)"], L["Power"])

-- A snapshot on each level, and after gear changes (checked every few
-- seconds, never in a fight).
E:OnGameEvent("PLAYER_LEVEL_UP", "CharacterGrowth", function() CG.powerDirty = true end)
E:OnGameEvent("PLAYER_EQUIPMENT_CHANGED", "CharacterGrowth", function() CG.powerDirty = true end)
E:OnGameEvent("PLAYER_ENTERING_WORLD", "CharacterGrowth", function() CG.powerDirty = true end)
E:RegisterNavigationTask("characterPower", 5, function() return CG.powerDirty == true and PowerOn() end, function()
    CG:NotePower()
    CG:CheckMilestones()
end)

---------------------------------------------------------------------------
-- 7039 Alt progression comparison
---------------------------------------------------------------------------
local function AltStore()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.altProgress) ~= "table" then AetherGuideDB.altProgress = {} end
    return AetherGuideDB.altProgress
end
CG.AltStore = AltStore

-- Note this character's item level, gear score and the time of a new level.
-- Pure on rec.
function CG.UpdateAlt(rec, s, t)
    rec.il, rec.sc, rec.updated = s.il, s.sc, t
    rec.levels = type(rec.levels) == "table" and rec.levels or {}
    if s.lvl and not rec.levels[s.lvl] then rec.levels[s.lvl] = t end
    local n, oldest = 0, nil
    for lvl in pairs(rec.levels) do n = n + 1; if not oldest or lvl < oldest then oldest = lvl end end
    if n > CG.KEEP_LEVELS and oldest then rec.levels[oldest] = nil end
    return rec
end

function CG:NoteAltProgress(s)
    local Packs = E.Packs
    local key = Packs and Packs.CharacterKey and Packs.CharacterKey()
    if not key then return end
    local store = AltStore()
    store[key] = CG.UpdateAlt(type(store[key]) == "table" and store[key] or {}, s, Now())
    local AC = E.AbilityCenter
    if AC and AC.Known then
        local ok, list = pcall(AC.Known, AC)
        if ok and type(list) == "table" then store[key].ab = #list end
    end
end

-- Levels seen in the last week and days a level (from consecutive levels
-- this computer saw). Pure.
function CG.Pace(levels, now)
    local week, list = 0, {}
    for lvl, t in pairs(type(levels) == "table" and levels or {}) do
        list[#list + 1] = { lvl = lvl, t = t }
        if now - t <= CG.WEEK then week = week + 1 end
    end
    table.sort(list, function(a, b) return a.lvl < b.lvl end)
    local sum, n = 0, 0
    for i = 2, #list do
        if list[i].lvl == list[i - 1].lvl + 1 and list[i].t >= list[i - 1].t then
            sum, n = sum + (list[i].t - list[i - 1].t), n + 1
        end
    end
    return week, n > 0 and (sum / n / 86400) or nil
end

-- Rows for the comparison: chars from the alts summary, progress from
-- AltStore. { { name, level, class, ilvl, ab, profs, attune, week, perLevel } },
-- highest level first. Pure.
function CG.AltRows(chars, progress, now)
    local out = {}
    for _, c in ipairs(chars or {}) do
        local p = progress and progress[c.key] or nil
        local week, perLevel
        if p then week, perLevel = CG.Pace(p.levels, now) end
        local profs = {}
        for _, x in ipairs(c.professions or {}) do profs[#profs + 1] = ("%s %d"):format(L[x.name] or x.name, x.rank or 0) end
        out[#out + 1] = { name = c.name or c.key or "?", level = c.level or 0, class = c.class, ilvl = p and p.il,
            ab = p and p.ab, profs = profs, attune = c.attunements, week = week, perLevel = perLevel }
    end
    table.sort(out, function(a, b)
        if a.level ~= b.level then return a.level > b.level end
        return tostring(a.name) < tostring(b.name)
    end)
    return out
end

function CG.AltLines(rows)
    local out = {}
    local best = {}
    for _, r in ipairs(rows) do
        if r.ilvl and (not best.ilvl or r.ilvl > best.ilvl) then best.ilvl = r.ilvl end
    end
    for _, r in ipairs(rows) do
        local parts = { (L["level %d"]):format(r.level) }
        if r.ilvl then parts[#parts + 1] = (L["item level %s"]):format(tostring(r.ilvl)) .. (r.ilvl == best.ilvl and #rows > 1 and (" " .. L["(highest)"]) or "") end
        if r.ab then parts[#parts + 1] = (L["%d abilities"]):format(r.ab) end
        if r.week and r.week > 0 then parts[#parts + 1] = (L["%d levels this week"]):format(r.week) end
        if r.perLevel then parts[#parts + 1] = (L["about %.1f days a level"]):format(r.perLevel) end
        out[#out + 1] = CH.Head(r.name) .. ": " .. table.concat(parts, ", ")
        if #r.profs > 0 then out[#out + 1] = "   " .. table.concat(r.profs, ", ") end
        local RR = E.RaidReady
        local att = RR and RR.AttunementLine and type(r.attune) == "table" and RR.AttunementLine({ attunements = r.attune })
        if att and att ~= "" then out[#out + 1] = "   " .. att end
    end
    return out
end

CH:Add("alts", function(arg)
    if arg:lower() == "clear" then
        if type(AetherGuideDB) == "table" then AetherGuideDB.altProgress = {} end
        E:Print(L["Progression notes for all characters cleared."])
        return
    end
    local Packs = E.Packs
    if Packs and Packs.SaveCharacter then pcall(Packs.SaveCharacter, Packs) end
    if PowerOn() then CG:NotePower() end
    local rows = CG.AltRows(Packs and Packs:Characters() or {}, AltStore(), Now())
    local lines = CG.AltLines(rows)
    if #rows == 0 then lines[1] = L["Log in on a character to see it here."] end
    lines[#lines + 1] = PowerOn() and L["Item level and pace come from what this computer saw while each character played."]
        or L["Turn on \"Keep a progression history\" (Gear) on each character to compare item level and pace."]
    CH.Show("CharacterAlts", L["Your characters compared"], lines)
end, L["your characters side by side: level, item level, professions, attunements and pace (clear empties it)"], L["Alts"])

---------------------------------------------------------------------------
-- 7040 Character achievement portfolio
---------------------------------------------------------------------------
local function PortfolioOn() return E:GetSetting("keepPortfolio") == true end

local function Portfolio()
    if type(AetherGuideCharDB) ~= "table" then return { list = {}, seen = {} } end
    local p = AetherGuideCharDB.portfolio
    if type(p) ~= "table" then p = {}; AetherGuideCharDB.portfolio = p end
    p.list = type(p.list) == "table" and p.list or {}
    p.seen = type(p.seen) == "table" and p.seen or {}
    return p
end
CG.Portfolio = Portfolio

-- Add a milestone once (by key). Newest last, capped. Pure on p.
function CG.AddMilestone(p, key, text, t, keep)
    if key and p.seen[key] then return false end
    if key then p.seen[key] = true end
    p.list[#p.list + 1] = { k = key, text = text, t = t }
    while #p.list > (keep or CG.KEEP_PORTFOLIO) do table.remove(p.list, 1) end
    return true
end

-- Milestones reached by these facts and not noted yet:
-- facts = { level, ilvl, professions = { { name, rank } }, attune = { { name, done } } }.
-- Returns { { key, text } }. Pure.
function CG.NewMilestones(seen, f)
    local out = {}
    local function Add(key, text) if not seen[key] then out[#out + 1] = { key = key, text = text } end end
    local level = tonumber(f.level) or 1
    for l = 10, 60, 10 do if level >= l then Add("level:" .. l, (L["Reached level %d"]):format(l)) end end
    if f.ilvl then
        local step = math.floor(f.ilvl / CG.ILVL_STEP) * CG.ILVL_STEP
        if step >= CG.ILVL_STEP then Add("ilvl:" .. step, (L["Item level %d"]):format(step)) end
    end
    for _, p in ipairs(f.professions or {}) do
        for _, s in ipairs(CG.SKILL_STEPS) do
            if (p.rank or 0) >= s then Add("skill:" .. p.key .. ":" .. s, ("%s %d"):format(p.name, s)) end
        end
    end
    for _, a in ipairs(f.attune or {}) do
        if a.done then Add("attune:" .. a.name, (L["Attuned: %s"]):format(a.name)) end
    end
    return out
end

function CG:CheckMilestones()
    if not PortfolioOn() then return 0 end
    local f = self:TreeFacts()
    local B = E.Branches
    f.professions = {}
    for _, name in ipairs({ "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Leatherworking",
        "Mining", "Skinning", "Tailoring", "Cooking", "First Aid", "Fishing" }) do
        local s = B and B.GetProfessionSkill and B:GetProfessionSkill(name)
        if s and s > 0 then f.professions[#f.professions + 1] = { key = name, name = L[name] or name, rank = s } end
    end
    local p, n = Portfolio(), 0
    for _, m in ipairs(CG.NewMilestones(p.seen, f)) do
        if CG.AddMilestone(p, m.key, m.text, Now()) then n = n + 1 end
    end
    return n
end

function CG:Note(key, text)
    if not PortfolioOn() then return false end
    return CG.AddMilestone(Portfolio(), key, text, Now())
end

E:RegisterCallback("GUIDE_FINISHED_NOTED", function(guide)
    if type(guide) == "table" and guide.id then
        CG:Note("guide:" .. tostring(guide.id), (L["Finished %s"]):format(tostring(guide.title or guide.id)))
    end
end)
E:RegisterCallback("DUNGEON_RUN_FINISHED", function(entry)
    if type(entry) == "table" and entry.name then
        CG:Note("dungeon:" .. tostring(entry.instanceId or entry.name), (L["First run of %s"]):format(tostring(entry.name)))
    end
end)
E:OnGameEvent("PLAYER_LEVEL_UP", "CharacterGrowthPortfolio", function() CG.powerDirty = CG.powerDirty or PortfolioOn() end)
E:OnGameEvent("SKILL_LINES_CHANGED", "CharacterGrowthPortfolio", function() if PortfolioOn() then CG.powerDirty = true end end)
-- Milestones need checking even with the power history off.
E:RegisterNavigationTask("characterPortfolio", 7, function() return CG.powerDirty == true and PortfolioOn() and not PowerOn() end, function()
    if InCombatLockdown and InCombatLockdown() then return end
    CG.powerDirty = false
    CG:CheckMilestones()
end)

function CG:PortfolioLines(all)
    local out = {}
    local p = Portfolio()
    out[#out + 1] = CH.Head(L["Milestones"])
    if #p.list == 0 then
        out[#out + 1] = PortfolioOn() and ("  " .. L["None noted yet: they come as you play."])
            or ("  " .. L["Turn on \"Keep an achievement portfolio\" (Gear) to note milestones as you reach them."])
    end
    local shown = 0
    for i = #p.list, 1, -1 do
        local m = p.list[i]
        local when = date and m.t and date("%d %b %Y", m.t) or ""
        out[#out + 1] = ("  %s  %s"):format(when, tostring(m.text))
        shown = shown + 1
        if not all and shown >= 15 then
            out[#out + 1] = "  " .. (L["%d more (/ag character portfolio all)"]):format(#p.list - shown)
            break
        end
    end
    local FG = E.FinishedGuides
    local fin = FG and FG.List and FG.List() or {}
    if #fin > 0 then
        out[#out + 1] = CH.Head((L["Guides finished: %d"]):format(#fin))
        for i = 1, math.min(5, #fin) do out[#out + 1] = "  " .. tostring(fin[i].title) end
    end
    local S = E.AdventureStats
    if S and S.RecordLines then
        local ok, rec = pcall(S.RecordLines, S)
        if ok and type(rec) == "table" and #rec > 0 then
            out[#out + 1] = CH.Head(L["Personal records"])
            for i = 1, math.min(6, #rec) do out[#out + 1] = "  " .. tostring(type(rec[i]) == "table" and rec[i].text or rec[i]) end
        end
    end
    local SH = E.SurvivalHistory
    if SH and SH.On and SH:On() then
        local sum = SH.Summary(SH:Store().events)
        out[#out + 1] = CH.Head(L["Survival"])
        out[#out + 1] = "  " .. (L["%d close calls survived, %d deaths, %d new zones"]):format(sum.close, sum.deaths, sum.newZones)
    end
    return out
end

CH:Add("portfolio", function(arg)
    local word, rest = CH.Split(arg)
    if word == "clear" then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.portfolio = nil end
        E:Print(L["Achievement portfolio cleared for this character."])
        return
    elseif word == "add" then
        local text = rest:gsub("|", ""):sub(1, 120)
        if text == "" then E:Print(L["Try: /ag character portfolio add Killed Hogger alone."]); return end
        CG.AddMilestone(Portfolio(), nil, text, Now())
        E:Print((L["Added to your portfolio: %s."]):format(text))
        return
    end
    CG:CheckMilestones()
    CH.Show("CharacterPortfolio", L["Achievement portfolio"], CG:PortfolioLines(word == "all"))
end, L["your milestones and records (add <text>, all, clear)"], L["Portfolio"])

---------------------------------------------------------------------------
-- The dashboard's home row and the side panel
---------------------------------------------------------------------------
function CG.HomeItems()
    local out = {}
    for _, w in ipairs(CH.order) do
        local sub = CH.subs[w]
        if sub.label then
            out[#out + 1] = { text = sub.label, click = function() CH:Run(w) end,
                tip = function() return sub.label, { sub.help or "" } end }
        end
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "character", order = 72, head = L["Your character"], items = CG.HomeItems })
end

local SP = E.SidePanel
if SP and SP.AddRows then
    SP:AddRows(function(context)
        if context == "dungeon" then
            return { { word = "character", rest = "prep dungeon", label = L["Prepare for the dungeon"] } }
        elseif context == "questing" then
            local T = E.Talents
            local rows = {}
            if T and T.Unspent and T:Unspent() > 0 then
                rows[#rows + 1] = { word = "character", rest = "talents", label = L["Talent builds"] }
            end
            rows[#rows + 1] = { word = "character", rest = "tree", label = L["Your character"] }
            return rows
        end
    end)
end
