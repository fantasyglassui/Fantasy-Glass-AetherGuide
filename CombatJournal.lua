-- AetherGuide/CombatJournal.lua
-- 8.2 phase 05 (Aether Combat Knowledge), the part that learns from your
-- fights. Off until you turn it on ("Keep a combat journal", or
-- /ag combat journal on); while it's off nothing is read or kept.
--
--   * Combat performance journal (8043): each fight you're in, summed up
--     from the combat log the game gives every add-on: how long it took,
--     who fought you (up to four), what you killed, damage taken and dealt,
--     the kinds of magic that hit you, your lowest health, the enemy spells
--     that hurt most, the casts they began, your spells they resisted or
--     were immune to, and the casts you interrupted. This character only,
--     newest CJ.KEEP_FIGHTS fights. /ag combat journal.
--   * What you learn about enemies (8041, 8044): for each enemy you fight,
--     by name, for the account: its type (when you target it), the spells
--     it used on you and began casting, the magic it hit you with, and how
--     your spells fared against it (tries, full and partial resists,
--     immunities). Newest CJ.KEEP_ENEMIES enemies, a few spells each. The
--     enemy cards and the resistance list show these, labelled "seen by you".
--   * Post-encounter learning report (8048): after a fight, what stood out
--     and what to prepare next time (an interrupt for a caster, pulling one
--     at a time, another kind of magic, resting first). /ag combat last;
--     with "Tips after a fight" on, one line in chat after a fight that has
--     something to learn.
--
-- Read only: nothing here acts in combat or touches anything the game
-- protects. Everything stays on your computer; no character names are kept.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local CJ = {}
E.CombatJournal = CJ

CJ.KEEP_FIGHTS = 50      -- fights kept per character
CJ.KEEP_ENEMIES = 300    -- enemies kept for the account
CJ.SPELLS = 8            -- spells kept per enemy and list
CJ.FOES = 4              -- enemies kept per fight
CJ.TOP = 3               -- enemy spells and resisted spells kept per fight
CJ.MIN_SECONDS = 1       -- shorter fights with no damage aren't kept
CJ.TIP_AGAIN = 60        -- seconds between two chat tips
CJ.LOW = 0.35            -- health share that counts as a close fight
CJ.RESISTED = 0.3        -- share of resisted tries worth a word
CJ.RESIST_TRIES = 3      -- tries before a resist share counts
CJ.CASTS = 2             -- casts begun by one enemy worth a word

-- The combat log's flags (COMBATLOG_OBJECT_*).
CJ.HOSTILE = 0x40
CJ.NPC = 0x800

CJ.SCHOOLS = { [1] = "Physical", [2] = "Holy", [4] = "Fire", [8] = "Nature", [16] = "Frost", [32] = "Shadow", [64] = "Arcane" }

E:RegisterSetting({
    key = "combatJournal", section = "safety", default = false,
    label = "Keep a combat journal",
    tooltip = "Sum up each fight from the combat log: who fought you, what hurt, what was resisted and your lowest health, and learn what each enemy does. Kept on this computer, newest 50 fights and 300 enemies only.",
    onChange = function() CJ:Listen() end,
})
E:RegisterSetting({
    key = "combatJournalTips", section = "safety", default = true,
    label = "Tips after a fight",
    tooltip = "With the combat journal on, one line in chat after a fight that has something to learn from (/ag combat last).",
})

local function P(v) return E.Plain(v) end
local function Clock() return (time and time()) or os.time() end
local function Now() return P(GetTime and GetTime()) or 0 end

-- Is a bit set in a flags number? Pure (no bit library needed).
function CJ.HasFlag(flags, f)
    flags = tonumber(flags)
    if not flags then return false end
    return math.floor(flags / f) % 2 == 1
end

-- A school mask's name: "Fire", or "Mixed" for more than one. Pure.
function CJ.SchoolName(mask)
    mask = tonumber(mask)
    if not mask then return nil end
    return CJ.SCHOOLS[mask] or "Mixed"
end

---------------------------------------------------------------------------
-- One fight (pure, fed with combat log rows)
---------------------------------------------------------------------------
function CJ.NewFight(now)
    return { start = now or 0, foes = {}, taken = 0, done = 0, low = 1, schools = {}, spells = {}, casts = {},
        mine = {}, interrupts = 0, interrupted = {}, kills = 0, died = false }
end

local function Bump(t, k, n) if k then t[k] = (t[k] or 0) + (n or 1) end end

-- Casts begun by an enemy before it joined the fight (a caster opens with
-- a spell): counted once it does.
CJ.PENDING = 20
local function CastRec(fight, name, spell, n)
    local k = tostring(spell) .. "\1" .. tostring(name)
    local c = fight.casts[k]
    if not c then c = { n = tostring(spell), by = name, c = 0 }; fight.casts[k] = c end
    c.c = c.c + (n or 1)
end

local function Foe(fight, guid, name)
    if not guid then return nil end
    local f = fight.foes[guid]
    if not f then
        f = { name = name or "?", dmg = 0, hit = 0, casts = {}, spells = {}, killed = false }
        fight.foes[guid] = f
        local p = fight.pending and fight.pending[guid]
        if p then
            fight.pending[guid], fight.npending = nil, (fight.npending or 1) - 1
            for spell, n in pairs(p) do Bump(f.casts, spell, n); CastRec(fight, f.name, spell, n) end
        end
    end
    return f
end

local DAMAGE = { SPELL_DAMAGE = true, SPELL_PERIODIC_DAMAGE = true, RANGE_DAMAGE = true, DAMAGE_SHIELD = true }
local MISSED = { SPELL_MISSED = true, SPELL_PERIODIC_MISSED = true, RANGE_MISSED = true }

-- Feed one combat log row (already plain values, 1-based like
-- CombatLogGetCurrentEventInfo) into a fight. me / pet: your GUIDs; health:
-- your health share now (or nil). Returns true when the row was about this
-- fight. Pure.
function CJ.Feed(fight, ev, me, pet, health)
    if type(fight) ~= "table" or type(ev) ~= "table" or not me then return false end
    local sub = ev[2]
    local src, srcName, srcFlags, dst, dstName, dstFlags = ev[4], ev[5], ev[6], ev[8], ev[9], ev[10]
    local fromMe = src == me or (pet and src == pet)
    local toMe = dst == me
    local foeSrc = not fromMe and CJ.HasFlag(srcFlags, CJ.HOSTILE) and CJ.HasFlag(srcFlags, CJ.NPC)
    local foeDst = not toMe and dst ~= pet and CJ.HasFlag(dstFlags, CJ.HOSTILE) and CJ.HasFlag(dstFlags, CJ.NPC)

    if sub == "UNIT_DIED" then
        local f = fight.foes[dst]
        if f and not f.killed then f.killed = true; fight.kills = fight.kills + 1; return true end
        if toMe then fight.died = true; return true end
        return false
    end
    -- An enemy hurting you.
    if foeSrc and toMe then
        local f = Foe(fight, src, srcName)
        local amount, school, spell
        if sub == "SWING_DAMAGE" then amount, school = tonumber(ev[12]), 1
        elseif DAMAGE[sub] then amount, school, spell = tonumber(ev[15]), tonumber(ev[17]) or tonumber(ev[14]), ev[13] end
        if amount then
            f.dmg, f.hit = f.dmg + amount, f.hit + 1
            fight.taken = fight.taken + amount
            Bump(fight.schools, school, amount)
            if spell then
                local k = tostring(spell)
                local s = fight.spells[k .. "\1" .. tostring(f.name)]
                if not s then s = { n = k, by = f.name, c = 0, d = 0, s = school }; fight.spells[k .. "\1" .. tostring(f.name)] = s end
                s.c, s.d = s.c + 1, s.d + amount
                Bump(f.spells, k)
            end
            if health and health < fight.low then fight.low = health end
            return true
        end
        if sub == "SPELL_AURA_APPLIED" and ev[15] == "DEBUFF" and ev[13] then
            Bump(f.spells, tostring(ev[13]))
            return true
        end
        return sub == "SWING_MISSED" or MISSED[sub] or false
    end
    -- An enemy you're fighting starts a cast (worth an interrupt).
    if foeSrc and sub == "SPELL_CAST_START" and src and ev[13] then
        local f = fight.foes[src]
        if f then
            Bump(f.casts, tostring(ev[13]))
            CastRec(fight, f.name, ev[13])
        else
            fight.pending = fight.pending or {}
            if not fight.pending[src] then
                if (fight.npending or 0) >= CJ.PENDING then return false end
                fight.pending[src], fight.npending = {}, (fight.npending or 0) + 1
            end
            Bump(fight.pending[src], tostring(ev[13]))
        end
        return true
    end
    -- You (or your pet) acting on an enemy.
    if fromMe and foeDst then
        local f = Foe(fight, dst, dstName)
        if sub == "SPELL_INTERRUPT" then
            fight.interrupts = fight.interrupts + 1
            if ev[16] then fight.interrupted[#fight.interrupted + 1] = { n = tostring(ev[16]), by = f.name } end
            return true
        end
        if sub == "SWING_DAMAGE" then fight.done = fight.done + (tonumber(ev[12]) or 0); return true end
        local spell, school = ev[13], tonumber(ev[14])
        if not spell or src ~= me then
            if DAMAGE[sub] then fight.done = fight.done + (tonumber(ev[15]) or 0) end
            return DAMAGE[sub] or false
        end
        local key = tostring(spell) .. "\1" .. tostring(f.name)
        local m = fight.mine[key]
        if not m then m = { n = tostring(spell), by = f.name, s = school, t = 0, r = 0, p = 0, i = 0 }; fight.mine[key] = m end
        if DAMAGE[sub] then
            fight.done = fight.done + (tonumber(ev[15]) or 0)
            m.t = m.t + 1
            if (tonumber(ev[18]) or 0) > 0 then m.p = m.p + 1 end
            return true
        elseif MISSED[sub] then
            m.t = m.t + 1
            if ev[15] == "RESIST" then m.r = m.r + 1 elseif ev[15] == "IMMUNE" then m.i = m.i + 1 end
            return true
        elseif sub == "SPELL_AURA_APPLIED" and ev[15] == "DEBUFF" then
            m.t = m.t + 1
            return true
        end
        return false
    end
    return false
end

local function Sorted(map, field, keep)
    local out = {}
    for _, v in pairs(map) do out[#out + 1] = v end
    table.sort(out, function(a, b)
        if (a[field] or 0) ~= (b[field] or 0) then return (a[field] or 0) > (b[field] or 0) end
        return tostring(a.n or a.name) < tostring(b.n or b.name)
    end)
    while keep and #out > keep do out[#out] = nil end
    return out
end

-- The fight's record to keep, or nil when it had no enemy. Pure.
-- info: { [guid] = { level, elite, type } } seen during the fight.
function CJ.Finish(fight, now, at, map, info)
    if type(fight) ~= "table" or not next(fight.foes) then return nil end
    local secs = math.max(0, (now or fight.start) - fight.start)
    if secs < CJ.MIN_SECONDS and fight.taken == 0 and fight.done == 0 then return nil end
    -- Enemies by name: several wolves are one line.
    local byName = {}
    for guid, f in pairs(fight.foes) do
        local r = byName[f.name]
        if not r then r = { n = f.name, c = 0, d = 0, k = 0 }; byName[f.name] = r end
        r.c, r.d = r.c + 1, r.d + f.dmg
        if f.killed then r.k = r.k + 1 end
        local i = info and info[guid]
        if i then r.l, r.e, r.t = r.l or i.level, r.e or i.elite or nil, r.t or i.type end
    end
    local count = 0
    for _ in pairs(fight.foes) do count = count + 1 end
    local resisted = {}
    for _, m in pairs(fight.mine) do
        if (m.r + m.i) > 0 then resisted[#resisted + 1] = { n = m.n, by = m.by, s = m.s, t = m.t, r = m.r, i = m.i } end
    end
    table.sort(resisted, function(a, b) return (a.r + a.i) > (b.r + b.i) end)
    while #resisted > CJ.TOP do resisted[#resisted] = nil end
    local interrupted = {}
    for i = 1, math.min(CJ.TOP, #fight.interrupted) do interrupted[i] = fight.interrupted[i] end
    return {
        at = at, secs = math.floor(secs + 0.5), map = map, count = count,
        foes = Sorted(byName, "d", CJ.FOES), kills = fight.kills,
        taken = fight.taken, done = fight.done, low = math.floor(fight.low * 100 + 0.5) / 100, died = fight.died or nil,
        schools = fight.schools, spells = Sorted(fight.spells, "d", CJ.TOP), casts = Sorted(fight.casts, "c", CJ.TOP),
        resisted = resisted, interrupts = fight.interrupts, interrupted = interrupted,
    }
end

---------------------------------------------------------------------------
-- What you learn about enemies (pure on the table)
---------------------------------------------------------------------------
-- Keep at most keep keys of a { [k] = n } map, the biggest. Pure.
function CJ.Trim(map, keep)
    local list = {}
    for k, n in pairs(map) do list[#list + 1] = { k = k, n = tonumber(n) or 0 } end
    if #list <= keep then return map end
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return tostring(a.k) < tostring(b.k) end)
    for i = keep + 1, #list do map[list[i].k] = nil end
    return map
end

local function Rec(enemies, name, at)
    local r = enemies[name]
    if type(r) ~= "table" then r = { f = 0, k = 0 }; enemies[name] = r end
    r.at = at
    return r
end

-- Merge one fight into the enemy map. fight: the live fight (for every
-- spell, not just the top ones); record: CJ.Finish's result. Pure.
function CJ.Learn(enemies, fight, record, at)
    if type(enemies) ~= "table" or type(fight) ~= "table" or type(record) ~= "table" then return enemies end
    local done = {}
    for _, f in pairs(fight.foes) do
        local r = Rec(enemies, f.name, at)
        if not done[f.name] then r.f = (r.f or 0) + 1; done[f.name] = true end
        if f.killed then r.k = (r.k or 0) + 1 end
        if next(f.spells) then
            r.s = r.s or {}
            for k, n in pairs(f.spells) do Bump(r.s, k, n) end
            CJ.Trim(r.s, CJ.SPELLS)
        end
        if next(f.casts) then
            r.cs = r.cs or {}
            for k, n in pairs(f.casts) do Bump(r.cs, k, n) end
            CJ.Trim(r.cs, CJ.SPELLS)
        end
    end
    for _, s in pairs(fight.spells) do
        local r = enemies[s.by]
        if r and s.s and s.s ~= 1 then r.sc = r.sc or {}; Bump(r.sc, s.s, s.d) end
    end
    for _, m in pairs(fight.mine) do
        local r = enemies[m.by]
        if r and m.t > 0 then
            if m.s and m.s ~= 1 then
                r.r = r.r or {}
                local key = tostring(m.s)
                local x = r.r[key] or { t = 0, r = 0, p = 0, i = 0 }
                x.t, x.r, x.p, x.i = x.t + m.t, x.r + m.r, x.p + m.p, x.i + m.i
                r.r[key] = x
            end
            if m.i > 0 then r.im = r.im or {}; Bump(r.im, m.n, m.i); CJ.Trim(r.im, CJ.SPELLS) end
        end
    end
    for _, x in ipairs(fight.interrupted) do
        local r = enemies[x.by]
        if r then r.x = r.x or {}; Bump(r.x, x.n); CJ.Trim(r.x, CJ.SPELLS) end
    end
    for _, foe in ipairs(record.foes or {}) do
        local r = enemies[foe.n]
        if r then
            if foe.l then r.l = foe.l end
            if foe.e then r.e = true end
            if foe.t then r.t = foe.t end
        end
    end
    return enemies
end

-- Keep the newest keep enemies. Pure.
function CJ.CapEnemies(enemies, keep)
    local list = {}
    for name, r in pairs(enemies) do list[#list + 1] = { name = name, at = type(r) == "table" and tonumber(r.at) or 0 } end
    if #list <= keep then return 0 end
    table.sort(list, function(a, b) if a.at ~= b.at then return a.at > b.at end return a.name < b.name end)
    for i = keep + 1, #list do enemies[list[i].name] = nil end
    return #list - keep
end

---------------------------------------------------------------------------
-- The journal's summary (8043, pure)
---------------------------------------------------------------------------
-- fights: newest last. Returns { n, secs (average), taken (average), low
-- (lowest), close (fights under CJ.LOW), deaths, kills, foes = { top
-- enemies by damage per fight } }. Pure.
function CJ.Summary(fights)
    local out = { n = 0, secs = 0, taken = 0, low = 1, close = 0, deaths = 0, kills = 0, foes = {} }
    local per = {}
    for _, r in ipairs(fights or {}) do
        out.n = out.n + 1
        out.secs, out.taken = out.secs + (r.secs or 0), out.taken + (r.taken or 0)
        out.kills = out.kills + (r.kills or 0)
        if r.died then out.deaths = out.deaths + 1 end
        if (r.low or 1) < CJ.LOW then out.close = out.close + 1 end
        if (r.low or 1) < out.low then out.low = r.low end
        for _, f in ipairs(r.foes or {}) do
            local p = per[f.n] or { n = f.n, fights = 0, d = 0 }
            p.fights, p.d = p.fights + 1, p.d + (f.d or 0)
            per[f.n] = p
        end
    end
    if out.n > 0 then out.secs, out.taken = math.floor(out.secs / out.n + 0.5), math.floor(out.taken / out.n + 0.5) end
    for _, p in pairs(per) do p.avg = math.floor(p.d / p.fights + 0.5); out.foes[#out.foes + 1] = p end
    table.sort(out.foes, function(a, b) if a.avg ~= b.avg then return a.avg > b.avg end return a.n < b.n end)
    while #out.foes > 5 do out.foes[#out.foes] = nil end
    return out
end

-- Your fights against one enemy: { n, secs, low, deaths }. Pure.
function CJ.Against(fights, name)
    local out = { n = 0, secs = 0, low = 1, deaths = 0 }
    for _, r in ipairs(fights or {}) do
        for _, f in ipairs(r.foes or {}) do
            if f.n == name then
                out.n = out.n + 1
                out.secs = out.secs + (r.secs or 0)
                if (r.low or 1) < out.low then out.low = r.low end
                if r.died then out.deaths = out.deaths + 1 end
                break
            end
        end
    end
    if out.n > 0 then out.secs = math.floor(out.secs / out.n + 0.5) end
    return out
end

---------------------------------------------------------------------------
-- Post-encounter learning report (8048, pure)
---------------------------------------------------------------------------
-- ctx: { interrupts = { names you know }, usual = your usual fight seconds
-- (or nil), cc = { names of your crowd control } }.
-- Returns { good = { text }, prep = { { id, text } } }. Pure.
function CJ.Findings(r, ctx)
    ctx = ctx or {}
    local good, prep = {}, {}
    local function Prep(id, text) prep[#prep + 1] = { id = id, text = text } end
    if type(r) ~= "table" then return { good = good, prep = prep } end
    local low = r.low or 1
    if r.died then
        Prep("died", L["You died in this fight. Rest to full first next time, and decide early when to leave."])
    elseif low < CJ.LOW then
        Prep("low", (L["Your health went down to %d%%. Start at full health, and keep a potion or bandage ready."]):format(math.floor(low * 100 + 0.5)))
    end
    if (r.count or 0) >= 3 then
        Prep("many", (L["%d enemies fought you at once. Pull one at a time, and look for walkers before you start."]):format(r.count))
        if ctx.cc and #ctx.cc > 0 then Prep("hold", (L["Hold one out of the fight with %s."]):format(ctx.cc[1])) end
    end
    for _, c in ipairs(r.casts or {}) do
        if (c.c or 0) >= CJ.CASTS then
            if ctx.interrupts and #ctx.interrupts > 0 then
                Prep("cast:" .. c.n, (L["%s cast %s %d times: %s can stop it."]):format(c.by, c.n, c.c, ctx.interrupts[1]))
            else
                Prep("cast:" .. c.n, (L["%s cast %s %d times: step out of its sight so it walks to you."]):format(c.by, c.n, c.c))
            end
            break
        end
    end
    for _, x in ipairs(r.resisted or {}) do
        if (x.i or 0) > 0 then
            Prep("immune:" .. x.n, (L["%s is immune to your %s."]):format(x.by, x.n))
        elseif (x.t or 0) >= CJ.RESIST_TRIES and (x.r or 0) / x.t >= CJ.RESISTED then
            Prep("resist:" .. x.n, (L["%s resisted your %s %d of %d times: another kind of magic may land better."]):format(x.by, x.n, x.r, x.t))
        end
    end
    -- Magic that hurt most.
    local total, top, topMask = r.taken or 0, 0, nil
    for mask, d in pairs(r.schools or {}) do
        if tonumber(mask) ~= 1 and d > top then top, topMask = d, tonumber(mask) end
    end
    if topMask and total > 0 and top / total >= 0.5 then
        Prep("school", (L["Most of the damage was %s: resistance to it helps against this enemy."]):format(L[CJ.SchoolName(topMask)]:lower()))
    end
    if ctx.usual and ctx.usual > 0 and (r.secs or 0) >= 2 * ctx.usual and (r.secs or 0) >= 20 then
        Prep("long", (L["This fight took %d seconds, about twice your usual. Check the enemy's level against yours, and your gear's condition."]):format(r.secs))
    end
    for _, f in ipairs(r.foes or {}) do
        if f.e then Prep("elite", (L["%s is an elite: /ag combat elite has a checklist."]):format(f.n)); break end
    end
    if (r.interrupts or 0) > 0 then good[#good + 1] = (L["You stopped %d casts."]):format(r.interrupts) end
    if not r.died and low >= 0.6 and (r.kills or 0) > 0 then good[#good + 1] = L["A clean fight: you kept most of your health."] end
    return { good = good, prep = prep }
end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
-- AetherGuideCharDB.combatFights: this character's fights, newest last.
-- (Not "combatJournal": that's the setting's name.)
function CJ:Store()
    if type(AetherGuideCharDB) ~= "table" then return nil end
    if type(AetherGuideCharDB.combatFights) ~= "table" then AetherGuideCharDB.combatFights = {} end
    return AetherGuideCharDB.combatFights
end

function CJ:Enemies(create)
    if type(AetherGuideDB) ~= "table" then return create and {} or nil end
    local t = AetherGuideDB.combatEnemies
    if type(t) ~= "table" then
        if not create then return nil end
        t = {}; AetherGuideDB.combatEnemies = t
    end
    return t
end

function CJ:Fights()
    local s = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.combatFights
    return type(s) == "table" and s or {}
end

-- What you've learned about one enemy (by name), or nil.
function CJ:Enemy(name)
    local t = self:Enemies(false)
    local r = t and name and t[name]
    return type(r) == "table" and r or nil
end

function CJ:Clear()
    if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.combatFights = nil end
    if type(AetherGuideDB) == "table" then AetherGuideDB.combatEnemies = nil end
    self.last = nil
end

-- 9.0 (9121): the journal reads the combat log, which this client may close
-- to add-ons (secret values). Then it stays off whatever the setting says.
if E.NeedsCapabilities then E:NeedsCapabilities("CombatJournal", { "combatLog" }) end
function CJ:Available() return not E.FeatureAvailable or E:FeatureAvailable("CombatJournal") end
function CJ:On() return E:GetSetting("combatJournal") == true and self:Available() end

---------------------------------------------------------------------------
-- Listening (only while it's on)
---------------------------------------------------------------------------
CJ.fight, CJ.info = nil, nil

local function HealthShare()
    local hp, max = P(UnitHealth and UnitHealth("player")), P(UnitHealthMax and UnitHealthMax("player"))
    if not hp or not max or max <= 0 then return nil end
    return hp / max
end

local function MapId()
    local m = C_Map and C_Map.GetBestMapForUnit and P(C_Map.GetBestMapForUnit("player"))
    return tonumber(m)
end

-- Note what the game shows about a unit you're fighting: level, elite, type.
function CJ:SeeUnit(unit)
    if not (self.fight and UnitGUID) then return end
    local guid = P(UnitGUID(unit))
    if not guid or not self.fight.foes[guid] then return end
    local CR = E.CombatReference
    local class = P(UnitClassification and UnitClassification(unit))
    self.info = self.info or {}
    self.info[guid] = {
        level = tonumber(P(UnitLevel and UnitLevel(unit))),
        elite = class == "elite" or class == "rareelite" or class == "worldboss",
        type = CR and CR.TypeKey(P(UnitCreatureType and UnitCreatureType(unit))) or nil,
    }
end

function CJ:Start()
    self.fight, self.info = CJ.NewFight(Now()), {}
end

function CJ.FillRow(t, ...)
    local n = select("#", ...)
    for i = 1, 20 do
        if i <= n then t[i] = P((select(i, ...))) else t[i] = nil end
    end
    return t
end

function CJ:OnLog()
    if not (self.fight and CombatLogGetCurrentEventInfo) then return end
    self.me = self.me or P(UnitGUID and UnitGUID("player"))
    -- One table reused for every row (a fight sends many); Feed keeps none of it.
    local ev = CJ.row
    if not ev then ev = {}; CJ.row = ev end
    CJ.FillRow(ev, CombatLogGetCurrentEventInfo())
    local pet = UnitGUID and P(UnitGUID("pet")) or nil
    local health = ev[8] == self.me and HealthShare() or nil
    local fresh = ev[4] == self.me and ev[8] and not self.fight.foes[ev[8]]
    if CJ.Feed(self.fight, ev, self.me, pet, health) and fresh then
        self:SeeUnit("target")
    end
end

function CJ:Stop()
    local fight = self.fight
    self.fight = nil
    if not fight then return nil end
    local rec = CJ.Finish(fight, Now(), Clock(), MapId(), self.info)
    self.info = nil
    if not rec then return nil end
    local s = self:Store()
    if not s then return rec end
    s[#s + 1] = rec
    while #s > CJ.KEEP_FIGHTS do table.remove(s, 1) end
    local enemies = self:Enemies(true)
    CJ.Learn(enemies, fight, rec, rec.at)
    CJ.CapEnemies(enemies, CJ.KEEP_ENEMIES)
    self.last = rec
    self:Tip(rec)
    E:FireEvent("COMBAT_JOURNAL_FIGHT", rec)
    return rec
end

-- Your usual fight length: the middle of your last fights, or nil.
function CJ.Usual(fights)
    local t = {}
    for _, r in ipairs(fights or {}) do if (r.secs or 0) > 0 then t[#t + 1] = r.secs end end
    if #t < 5 then return nil end
    table.sort(t)
    return t[math.floor(#t / 2) + 1]
end

-- The context the report needs, read from the game and the reference.
function CJ:Context()
    local CR, CA = E.CombatReference, E.ClassAcademy
    local class = CA and CA.ClassFile and CA.ClassFile()
    local ctx = { interrupts = {}, cc = {}, usual = CJ.Usual(self:Fights()) }
    if CR and class then
        for _, i in ipairs(CR.InterruptsFor(class)) do
            if CA.Known(i.name) then ctx.interrupts[#ctx.interrupts + 1] = i.name end
        end
        for _, c in ipairs(CR.CCFor(class)) do
            if c.kind == "hold" and CA.Known(c.name) then ctx.cc[#ctx.cc + 1] = c.name end
        end
    end
    return ctx
end

CJ.tipAt = nil
function CJ:Tip(rec)
    if not E:GetSetting("combatJournalTips") then return end
    local f = CJ.Findings(rec, self:Context())
    if #f.prep == 0 then return end
    local now = Now()
    if self.tipAt and now - self.tipAt < CJ.TIP_AGAIN then return end
    self.tipAt = now
    E:Print((L["That fight has something to learn from: %s (/ag combat last)."]):format(f.prep[1].text))
end

function CJ:Listen()
    local on = self:On()
    if on and not self.listening then
        self.listening = true
        E:OnGameEvent("COMBAT_LOG_EVENT_UNFILTERED", "CombatJournal", function() CJ:OnLog() end)
        E:OnGameEvent("PLAYER_REGEN_DISABLED", "CombatJournal", function() CJ:Start() end)
        E:OnGameEvent("PLAYER_REGEN_ENABLED", "CombatJournal", function() CJ:Stop() end)
        E:OnGameEvent("PLAYER_TARGET_CHANGED", "CombatJournal", function() CJ:SeeUnit("target") end)
        E:OnGameEvent("PLAYER_DEAD", "CombatJournal", function() if CJ.fight then CJ.fight.died = true end end)
    elseif not on and self.listening then
        self.listening = false
        for _, ev in ipairs({ "COMBAT_LOG_EVENT_UNFILTERED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
            "PLAYER_TARGET_CHANGED", "PLAYER_DEAD" }) do E:OffGameEvent(ev, "CombatJournal") end
        self.fight, self.info = nil, nil
    end
end

E:RegisterCallback("ENGINE_READY", function() CJ:Listen() end)
