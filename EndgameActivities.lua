-- AetherGuide/EndgameActivities.lua
-- 9.0 work order 27, endgame and repeatable activity planning (9241-9250).
-- Built on the Endgame pack's guides (their quests, the quests each needs
-- first, groupSize, raidSize, repTurnins and the items steps ask for), the
-- endgame dashboard (EndgameProgress.lua: /ag endgame), raid readiness and
-- attunements (RaidReady.lua), the pre-raid list (PreRaid.lua), world boss
-- sightings (WorldBosses.lua), the world event cards (WorldEventIntel.lua),
-- the lockouts the game reports and the path at 60 (EndgamePlan.lua). It
-- never makes up a schedule, a timer or a price: what the game reports, what
-- the pack documents and what you enter are said apart.
--   * 9241 /ag endgame map: each attunement's quests with the quests they
--     need first; seen done in the game, marked done by you, open or waiting.
--   * 9242 /ag endgame week: goals that depend on a reset. A reset the game
--     reports (a lockout, the daily or weekly reset) has its time; anything
--     else is labelled as having no supported schedule.
--   * 9243 /ag endgame timers: lockouts from the game, your own world boss
--     sightings (no respawn time is claimed) and reminders you set
--     (/ag endgame remind 2h <text>), each with where it comes from.
--   * 9244 /ag endgame loadout: the supplies and gear each planned activity
--     asks for, side by side, against your bags (/ag endgame plan add <n>).
--   * 9245 /ag endgame currency: the items reputation hand-ins take, how many
--     you have and how many hand-ins they cover, one hand-in at a time. No
--     item is ever turned into another item, gold or reputation it doesn't
--     document.
--   * 9246 /ag endgame routes <item>: the solo, group and profession ways the
--     data documents to get an item.
--   * 9247 /ag events needs <name>: an event's entry requirements, met or not,
--     and why it can't be done right now.
--   * 9248 /ag endgame rewards: rewards you noted as waiting, ticked by you.
--     The game doesn't tell AetherGuide what's waiting.
--   * 9249 /ag endgame size: activities filtered by their documented group
--     size and the sizes you want; ones with no documented size listed apart.
--   * 9250 /ag endgame recap: per attunement, the quests seen done and what
--     still has to come first. /ag at60 points to it.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local EA = {}
E.EndgameActivities = EA

EA.MAX_CONFIRMED = 200   -- quests you marked done by hand
EA.MAX_REMINDERS = 20    -- your own reminders
EA.MAX_REWARDS = 30      -- rewards you noted as waiting
EA.MAX_PLAN = 12         -- planned activities
EA.MAX_TEXT = 80         -- characters of your own text kept
EA.SIZES = { 1, 5, 10, 20, 40 }

local function Plain(v) if E.Plain then return E.Plain(v) end return v end
local function Say(t) E:Print(t) end
local function Out(t) AetherGuide.Out("  " .. t) end
local function Now() return tonumber(Plain(GetServerTime and GetServerTime())) or (time and time()) or os.time() end
local function Done(q) return E.IsQuestDone and E:IsQuestDone(q) or false end

---------------------------------------------------------------------------
-- Saved: AetherGuideCharDB.endgameActivities = { confirmed = { [questId] =
-- true }, reminders = { { text, due, at } }, rewards = { { text, at,
-- claimed } }, plan = { guideId, ... }, sizes = { [size] = true } }. All of
-- it is what you entered, each part capped above.
---------------------------------------------------------------------------
local function Store(create)
    local cdb = AetherGuideCharDB
    if type(cdb) ~= "table" then return {} end
    if type(cdb.endgameActivities) ~= "table" then
        if not create then return {} end
        cdb.endgameActivities = {}
    end
    return cdb.endgameActivities
end
EA.Store = Store

local function Part(name, create)
    local s = Store(create)
    if type(s[name]) ~= "table" then
        if not create then return {} end
        s[name] = {}
    end
    return s[name]
end

local function CleanText(t)
    t = tostring(t or ""):gsub("[%c|]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if #t > EA.MAX_TEXT then t = t:sub(1, EA.MAX_TEXT):gsub("[\192-\255][\128-\191]*$", "") end
    return t
end
EA.CleanText = CleanText

---------------------------------------------------------------------------
-- Activities: the Endgame pack's guides for your side
---------------------------------------------------------------------------
-- Group size a guide documents: raidSize, or the largest step groupSize.
-- nil when it says none. Pure.
function EA.GroupSize(g)
    if type(g) ~= "table" then return nil end
    local n = tonumber(g.raidSize) or tonumber(g.groupSize)
    if n then return n end
    for _, s in ipairs(type(g.steps) == "table" and g.steps or {}) do
        local s2 = tonumber(s.groupSize)
        if s2 and (not n or s2 > n) then n = s2 end
    end
    return n
end

-- The reset a guide depends on: "lockout" (a raid), or what it says itself
-- (g.reset = "daily" or "weekly"), or nil. Pure.
function EA.ResetKind(g)
    if type(g) ~= "table" then return nil end
    if g.reset == "daily" or g.reset == "weekly" then return g.reset end
    if g.purpose == "raid_walkthrough" or tonumber(g.instanceId) and tonumber(g.raidSize) then return "lockout" end
    return nil
end

function EA.Activity(g)
    return { id = g.id, title = tostring(g.title or g.id), purpose = g.purpose, size = EA.GroupSize(g),
        reset = EA.ResetKind(g), dungeon = g.dungeon, guide = g }
end

local function Side() return Plain(UnitFactionGroup and UnitFactionGroup("player")) or "Alliance" end

-- The pack's guides for your side, sorted by title. load: load each one's
-- steps (asked for by a command, never in the background).
function EA:Guides(load)
    local side, out, seen = Side(), {}, {}
    local all = {}
    for id, g in pairs(E.GetUnloadedGuides and E:GetUnloadedGuides() or {}) do all[id] = g end
    for id, g in pairs(E:GetAllGuides() or {}) do all[id] = g end
    for id, g in pairs(all) do
        if type(g) == "table" and (g.pack == "endgame" or tostring(id):find("^endgame_")) and not seen[id]
            and (g.faction == nil or g.faction == "Both" or g.faction == side) then
            seen[id] = true
            local full = E:GetGuide(id)
            if not full and load and E.EnsureGuideLoaded and not (InCombatLockdown and InCombatLockdown()) then
                pcall(E.EnsureGuideLoaded, E, id); full = E:GetGuide(id)
            end
            out[#out + 1] = full or g
        end
    end
    table.sort(out, function(a, b) return tostring(a.title or a.id) < tostring(b.title or b.id) end)
    return out
end

function EA:Activities(load)
    local out = {}
    for _, g in ipairs(self:Guides(load)) do out[#out + 1] = EA.Activity(g) end
    return out
end

---------------------------------------------------------------------------
-- 9241 Attunement checkpoint map
---------------------------------------------------------------------------
-- A quest's name from its step note ("Group quest: Accept Dragonkin Menace
-- from Helendis Riverhorn." gives "Dragonkin Menace"). Pure.
function EA.NoteName(s)
    local note = type(s) == "table" and type(s.note) == "string" and s.note or ""
    note = note:gsub("^Group quest:%s*", "")
    return note:match("^Accept (.-) from ") or note:match("^Turn in (.-) to ") or nil
end

-- The quests of a guide in order, each { questId, title, pre = { ids },
-- preNeed, optional, state = "observed" | "confirmed" | "open" | "waiting",
-- missing = { ids still to come first } }. look = { done(q): the game
-- counts it done; confirmed(q): you marked it; name(q, step) }. A quest
-- the game counts done is "observed" even when you marked it too; your
-- mark never hides what the game says. Pure.
function EA.Checkpoints(guide, look)
    look = look or {}
    local done = look.done or function() return false end
    local confirmed = look.confirmed or function() return false end
    local nodes, by = {}, {}
    for i, s in ipairs(type(guide) == "table" and type(guide.steps) == "table" and guide.steps or {}) do
        local q = tonumber(s.questId)
        if q and (s.action == "ACCEPT" or s.action == "TURNIN" or s.action == "ATTUNE") then
            local n = by[q]
            if not n then
                n = { questId = q, idx = i, pre = {}, seenPre = {}, optional = s.optional == true }
                by[q] = n; nodes[#nodes + 1] = n
            end
            n.title = n.title or (look.name and look.name(q, s)) or EA.NoteName(s)
            if not s.optional then n.optional = false end
            if type(s.pre) == "table" then
                for _, p in ipairs(s.pre) do
                    p = tonumber(p)
                    if p and not n.seenPre[p] then n.seenPre[p] = true; n.pre[#n.pre + 1] = p end
                end
                n.preNeed = tonumber(s.preNeed) or n.preNeed
            end
        end
    end
    local function met(q)
        local n = by[q]
        if n and n.state then return n.state == "observed" or n.state == "confirmed" end
        return done(q) == true or confirmed(q) == true
    end
    for _, n in ipairs(nodes) do
        n.seenPre = nil
        n.title = n.title or ((L["quest %d"]):format(n.questId))
        if done(n.questId) == true then n.state = "observed"
        elseif confirmed(n.questId) == true then n.state = "confirmed" end
    end
    for _, n in ipairs(nodes) do
        if not n.state then
            local have, missing = 0, {}
            for _, p in ipairs(n.pre) do if met(p) then have = have + 1 else missing[#missing + 1] = p end end
            local need = math.min(n.preNeed or #n.pre, #n.pre)
            n.missing = missing
            n.state = have >= need and "open" or "waiting"
        end
    end
    return nodes
end

EA.STATE_WORDS = {
    observed = L["seen done in the game"], confirmed = L["marked done by you"],
    open = L["open"], waiting = L["waiting"],
}

-- One line per checkpoint. Pure.
function EA.CheckpointLines(nodes)
    local names = {}
    for _, n in ipairs(nodes) do names[n.questId] = n.title end
    local out = {}
    for _, n in ipairs(nodes) do
        local mark = (n.state == "observed" and "x") or (n.state == "confirmed" and "~") or " "
        local text = ("[%s] %s (%d): %s"):format(mark, n.title, n.questId, EA.STATE_WORDS[n.state] or n.state)
        if n.state == "waiting" and n.missing and #n.missing > 0 then
            local need = {}
            for i, p in ipairs(n.missing) do
                if i > 3 then break end
                need[#need + 1] = names[p] or ((L["quest %d"]):format(p))
            end
            text = text .. ". " .. (L["First: %s"]):format(table.concat(need, ", "))
        end
        if n.optional then text = text .. " " .. L["(optional)"] end
        out[#out + 1] = text
    end
    return out
end

function EA:Look()
    local c = Part("confirmed", false)
    return {
        done = Done,
        confirmed = function(q) return c[q] == true end,
        name = function(q) local t = E.QuestTitle and E:QuestTitle(q); return type(t) == "string" and t ~= "" and t or nil end,
    }
end

function EA:Attunements(load)
    local out = {}
    for _, g in ipairs(self:Guides(load)) do
        if g.purpose == "attunement" or g.purpose == "dungeon_key" then out[#out + 1] = g end
    end
    return out
end

-- Mark a quest done (or not) by hand. Returns true when it was taken.
function EA:Confirm(q, on)
    q = tonumber(q)
    if not q or q <= 0 or q % 1 ~= 0 then return false end
    local c = Part("confirmed", on)
    if on then
        if not c[q] then
            local n = 0
            for _ in pairs(c) do n = n + 1 end
            if n >= EA.MAX_CONFIRMED then return false end
        end
        c[q] = true
    else
        c[q] = nil
    end
    return true
end

---------------------------------------------------------------------------
-- 9250 Progression recap
---------------------------------------------------------------------------
-- Per guide: { title, total, observed, confirmed, open, waiting, next =
-- the first open checkpoint }. Optional quests don't count. Pure.
function EA.Recap(guides, look)
    local out = {}
    for _, g in ipairs(guides or {}) do
        if type(g.steps) == "table" then
            local r = { id = g.id, title = tostring(g.title or g.id), total = 0, observed = 0, confirmed = 0, open = 0, waiting = 0 }
            for _, n in ipairs(EA.Checkpoints(g, look)) do
                if not n.optional then
                    r.total = r.total + 1
                    r[n.state] = r[n.state] + 1
                    if n.state == "open" and not r.next then r.next = n end
                end
            end
            if r.total > 0 then out[#out + 1] = r end
        end
    end
    return out
end

function EA.RecapLine(r)
    local text = (L["%s: %d of %d quests seen done"]):format(r.title, r.observed, r.total)
    if r.confirmed > 0 then text = text .. ", " .. (L["%d marked done by you"]):format(r.confirmed) end
    if r.observed + r.confirmed >= r.total then return text .. ". " .. L["Nothing left that the guide documents."] end
    text = text .. ". " .. (L["%d still to do (%d waiting on others)"]):format(r.open + r.waiting, r.waiting)
    if r.next then text = text .. ". " .. (L["Next: %s"]):format(r.next.title) end
    return text
end

---------------------------------------------------------------------------
-- 9242 Weekly objective board, 9243 cooldown notes
---------------------------------------------------------------------------
-- What the game reports: { lockouts = { [name] = seconds left }, daily =
-- seconds or nil, weekly = seconds or nil, sightings = { { name, seen,
-- killed } } }. Every value through Plain; a hidden one is left out.
function EA:GameLook()
    local look = { lockouts = {}, sightings = {} }
    if GetNumSavedInstances and GetSavedInstanceInfo then
        local okCount, count = pcall(GetNumSavedInstances)
        local n = okCount and tonumber(Plain(count)) or 0
        for i = 1, math.min(n, 60) do
            local ok, name, _, reset, _, locked = pcall(GetSavedInstanceInfo, i)
            name, reset, locked = Plain(name), tonumber(Plain(reset)), Plain(locked)
            if ok and type(name) == "string" and reset and reset > 0 and locked == true then look.lockouts[name] = reset end
        end
    end
    if GetQuestResetTime then
        local ok, s = pcall(GetQuestResetTime)
        s = ok and tonumber(Plain(s))
        if s and s > 0 then look.daily = s end
    end
    if C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset then
        local ok, s = pcall(C_DateAndTime.GetSecondsUntilWeeklyReset)
        s = ok and tonumber(Plain(s))
        if s and s > 0 then look.weekly = s end
    end
    local WB = E.WorldBosses
    local log = AetherGuideDB and AetherGuideDB.worldBossLog
    if WB and WB.Watched and type(log) == "table" then
        for id, name in pairs(WB:Watched()) do
            local e = log[id]
            if type(e) == "table" then look.sightings[#look.sightings + 1] = { name = tostring(name), seen = e.seen, killed = e.killed } end
        end
        table.sort(look.sightings, function(a, b) return a.name < b.name end)
    end
    return look
end

-- The board: { { title, reset, schedule = "game" | "unsupported", status,
-- secs } }. A raid's row has a time only when the game reports a lockout
-- for it; a daily or weekly goal only when the game reports that reset.
-- Nothing is guessed. Pure.
function EA.WeeklyBoard(acts, look)
    look = look or {}
    local out = {}
    for _, a in ipairs(acts or {}) do
        local row = { title = a.title, reset = a.reset, id = a.id }
        if a.reset == "lockout" then
            local secs = a.dungeon and look.lockouts and look.lockouts[a.dungeon]
            row.schedule = "game"
            if type(secs)=="number" and secs>0 then row.status, row.secs = "locked", secs else row.status = "verify" end
        elseif (a.reset == "daily" or a.reset == "weekly") and look[a.reset] then
            row.schedule, row.status, row.secs = "game", "resets", look[a.reset]
        else
            row.schedule, row.status = "unsupported", "unknown"
        end
        out[#out + 1] = row
    end
    table.sort(out, function(x, y)
        if x.schedule ~= y.schedule then return x.schedule == "game" end
        if (x.secs or math.huge) ~= (y.secs or math.huge) then return (x.secs or math.huge) < (y.secs or math.huge) end
        return x.title < y.title
    end)
    return out
end

-- Goals that depend on a reset: raids, the world bosses, anything that
-- documents a reset, and whatever you planned.
function EA:BoardActivities()
    local planned = {}
    for _, id in ipairs(Part("plan", false)) do planned[id] = true end
    local out = {}
    for _, a in ipairs(self:Activities(false)) do
        if a.reset or a.purpose == "world_bosses" or planned[a.id] then out[#out + 1] = a end
    end
    return out
end

local function Dur(secs)
    local EC = E.EventCountdown
    if EC and EC.Duration then return EC.Duration(secs) end
    local WB = E.WorldBosses
    if WB and WB.Ago then return WB.Ago(secs) end
    return tostring(math.floor((secs or 0) / 60)) .. "m"
end
EA.Dur = Dur

function EA.BoardLine(r)
    if r.status == "locked" then return (L["%s: saved, the game says it resets in %s"]):format(r.title, Dur(r.secs)) end
    if r.status == "verify" then return (L["%s: Check lockout"]):format(r.title) end
    if r.status == "resets" then
        return (r.reset == "daily" and L["%s: the daily reset is in %s (from the game)"] or L["%s: the weekly reset is in %s (from the game)"]):format(r.title, Dur(r.secs))
    end
    return (L["%s: no supported schedule. AetherGuide doesn't guess when it comes back."]):format(r.title)
end

-- Notes with where each comes from: { text, source = "game" | "sighting" |
-- "reminder", secs (time left; nil when there's no timer) }. Pure.
function EA.CooldownNotes(look, reminders, now)
    look, now = look or {}, now or 0
    local out = {}
    for name, secs in pairs(look.lockouts or {}) do
        out[#out + 1] = { source = "game", secs = secs, text = (L["%s lockout resets in %s"]):format(name, Dur(secs)) }
    end
    for _, s in ipairs(look.sightings or {}) do
        local last = s.killed or s.seen
        if last then
            out[#out + 1] = { source = "sighting", text = (s.killed and L["%s: you saw it killed %s ago. No respawn time is documented."]
                or L["%s: you saw it alive %s ago. No respawn time is documented."]):format(s.name, Dur(math.max(0, now - last))) }
        end
    end
    for _, r in ipairs(reminders or {}) do
        local left = (tonumber(r.due) or now) - now
        out[#out + 1] = { source = "reminder", secs = math.max(0, left), text = left > 0 and (L["%s: in %s"]):format(r.text, Dur(left))
            or (L["%s: due now"]):format(r.text) }
    end
    table.sort(out, function(a, b)
        if (a.secs ~= nil) ~= (b.secs ~= nil) then return a.secs ~= nil end
        if a.secs and b.secs and a.secs ~= b.secs then return a.secs < b.secs end
        return a.text < b.text
    end)
    return out
end

EA.SOURCE_WORDS = { game = L["from the game"], sighting = L["your sighting"], reminder = L["your reminder"] }

-- "90m", "2h", "3d" or a number of minutes into seconds. Pure.
function EA.ParseDuration(text)
    local n, unit = tostring(text or ""):lower():match("^%s*(%d+)%s*([mhd]?)%s*$")
    n = tonumber(n)
    if not n or n <= 0 then return nil end
    local secs = n * ((unit == "h" and 3600) or (unit == "d" and 86400) or 60)
    if secs > 30 * 86400 then return nil end
    return secs
end

function EA:AddReminder(text, secs, now)
    text = CleanText(text)
    if text == "" or not secs then return false end
    local list = Part("reminders", true)
    if #list >= EA.MAX_REMINDERS then table.remove(list, 1) end
    now = now or Now()
    list[#list + 1] = { text = text, due = now + secs, at = now }
    return true
end

---------------------------------------------------------------------------
-- 9244 Loadout worksheet
---------------------------------------------------------------------------
-- What a guide asks you to bring: { { itemId, need, kind = "supply" |
-- "gear" } }: ACQUIRE and BUY steps (the most asked at once), EQUIP steps.
-- applies(step) leaves out steps not for you. Pure.
function EA.GuideItems(g, applies)
    local by, out = {}, {}
    for _, s in ipairs(type(g) == "table" and type(g.steps) == "table" and g.steps or {}) do
        local id = tonumber(s.itemId)
        if id and (not applies or applies(s)) and (s.action == "ACQUIRE" or s.action == "BUY" or s.action == "EQUIP") then
            local kind = s.action == "EQUIP" and "gear" or "supply"
            local need = kind == "gear" and 1 or math.max(1, tonumber(s.count) or 1)
            local e = by[id]
            if not e then e = { itemId = id, need = need, kind = kind }; by[id] = e; out[#out + 1] = e
            else e.need = math.max(e.need, need); if kind == "gear" then e.kind = "gear" end end
        end
    end
    table.sort(out, function(a, b) return a.itemId < b.itemId end)
    return out
end

-- The worksheet: one row per item over the activities: { itemId, kind, by
-- = { { title, need } }, most (the most one activity asks), total (all of
-- them one after another), have, short (what you lack for the biggest
-- one) }. have(itemId) is nil when the game can't say. Pure.
function EA.Loadout(activities, have)
    local rows, by = {}, {}
    for _, a in ipairs(activities or {}) do
        for _, it in ipairs(a.items or {}) do
            local r = by[it.itemId]
            if not r then r = { itemId = it.itemId, kind = it.kind, by = {}, most = 0, total = 0 }; by[it.itemId] = r; rows[#rows + 1] = r end
            if it.kind == "gear" then r.kind = "gear" end
            r.by[#r.by + 1] = { title = a.title, need = it.need }
            r.most = math.max(r.most, it.need)
            r.total = r.total + it.need
        end
    end
    for _, r in ipairs(rows) do
        local h = have and have(r.itemId)
        r.have = tonumber(h)
        r.short = r.have and math.max(0, r.most - r.have) or nil
    end
    table.sort(rows, function(a, b)
        if a.kind ~= b.kind then return a.kind == "gear" end
        if #a.by ~= #b.by then return #a.by > #b.by end
        return a.itemId < b.itemId
    end)
    return rows
end

local function Have(id)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not get then return nil end
    local ok, n = pcall(get, id, true)
    return ok and tonumber(Plain(n)) or nil
end
EA.Have = Have

function EA:Planned()
    local out = {}
    for _, id in ipairs(Part("plan", false)) do
        local g = E:GetGuide(id)
        if not g and E.EnsureGuideLoaded and not (InCombatLockdown and InCombatLockdown()) then pcall(E.EnsureGuideLoaded, E, id); g = E:GetGuide(id) end
        if g then out[#out + 1] = g end
    end
    return out
end

function EA:SetPlanned(id, on)
    local list = Part("plan", true)
    for i, v in ipairs(list) do if v == id then if not on then table.remove(list, i) end; return true end end
    if not on then return false end
    if #list >= EA.MAX_PLAN then return false end
    list[#list + 1] = id
    return true
end

---------------------------------------------------------------------------
-- 9245 Currency acquisition and spending
---------------------------------------------------------------------------
-- The hand-ins guides document (step.repTurnins = { { questId, factionId,
-- rep, items = { { itemId, count } } } }): { { questId, factionId, rep,
-- items, title } }, each once. Pure.
function EA.Turnins(guides)
    local out, seen = {}, {}
    for _, g in ipairs(guides or {}) do
        for _, s in ipairs(type(g.steps) == "table" and g.steps or {}) do
            for _, t in ipairs(type(s.repTurnins) == "table" and s.repTurnins or {}) do
                local q = tonumber(t.questId)
                if q and not seen[q] and type(t.items) == "table" and #t.items > 0 then
                    seen[q] = true
                    local items = {}
                    for _, it in ipairs(t.items) do
                        local id, n = tonumber(it[1] or it.itemId), tonumber(it[2] or it.count)
                        if id and n and n > 0 then items[#items + 1] = { itemId = id, count = n } end
                    end
                    if #items > 0 then
                        out[#out + 1] = { questId = q, factionId = tonumber(t.factionId), rep = tonumber(t.rep), items = items, title = tostring(g.title or g.id) }
                    end
                end
            end
        end
    end
    return out
end

-- Per item ("currency"): { itemId, have, uses = { questId, ... } }; per
-- hand-in: { questId, rep, times (hand-ins your bags cover now; nil when
-- the game can't count an item), limit (the item that runs out first) }.
-- Two items are never added together or swapped one for another, and an
-- item counts toward each hand-in on its own (the same Runecloth can't pay
-- for two hand-ins at once, so the times aren't summed). Pure.
function EA.CurrencyPlan(turnins, have)
    local items, byItem, rows = {}, {}, {}
    for _, t in ipairs(turnins or {}) do
        local times, limit, unknown = nil, nil, false
        for _, it in ipairs(t.items) do
            local c = byItem[it.itemId]
            if not c then
                local h = have and have(it.itemId)
                c = { itemId = it.itemId, have = tonumber(h), uses = {} }
                byItem[it.itemId] = c; items[#items + 1] = c
            end
            c.uses[#c.uses + 1] = t.questId
            if c.have == nil then unknown = true
            else
                local k = math.floor(c.have / it.count)
                if not times or k < times then times, limit = k, it.itemId end
            end
        end
        rows[#rows + 1] = { questId = t.questId, rep = t.rep, factionId = t.factionId, items = t.items, title = t.title,
            times = not unknown and times or nil, limit = limit }
    end
    table.sort(items, function(a, b) return a.itemId < b.itemId end)
    return { items = items, turnins = rows }
end

---------------------------------------------------------------------------
-- 9246 Alternative route matrix
---------------------------------------------------------------------------
EA.EFFORT_SIZE = { [2] = 5, [3] = 10 }

-- facts = { preraid = { e, src, rep } (the pack's pre-raid row), links =
-- E:EntityLinks("item", id), names = function(kind, id), groupSize =
-- function(questId) (from the guides) }. { solo = { texts }, group = {
-- texts }, profession = { texts } }; a column with nothing documented is
-- empty. A quest counts as group when a guide marks it with a group size. Pure.
function EA.RouteMatrix(facts)
    facts = facts or {}
    local m = { solo = {}, group = {}, profession = {} }
    local seen = {}
    local function add(col, text) if text and not seen[col .. text] then seen[col .. text] = true; table.insert(m[col], text) end end
    local name = facts.names or function(kind, id) return kind .. " " .. tostring(id) end
    local size = facts.groupSize or function() return nil end
    local p = facts.preraid
    if type(p) == "table" then
        local e = tonumber(p.e) or 2
        local src = tostring(p.src or "")
        if e == 1 then add("solo", (L["quest reward: %s"]):format(src))
        elseif e == 4 or p.rep then add("solo", (L["reputation reward: %s"]):format(src))
        else add("group", (L["dungeon drop (%d players): %s"]):format(EA.EFFORT_SIZE[e] or 5, src)) end
    end
    for _, l in ipairs(facts.links or {}) do
        if l.rel == "rewardOf" then
            local n = size(l.id)
            if n and n > 1 then add("group", (L["quest reward (group of %d): %s"]):format(n, name("quest", l.id)))
            else add("solo", (L["quest reward: %s"]):format(name("quest", l.id))) end
        elseif l.rel == "droppedBy" then add("group", (L["dropped by %s"]):format(name("npc", l.id)))
        elseif l.rel == "soldBy" then add("solo", (L["sold by %s"]):format(name("npc", l.id)))
        elseif l.rel == "madeBy" then add("profession", (L["crafted: %s"]):format(name("recipe", l.id))) end
    end
    return m
end

EA.COLUMNS = { { "solo", L["Solo"] }, { "group", L["Group"] }, { "profession", L["Profession"] } }

---------------------------------------------------------------------------
-- 9247 Event participation prerequisite card
---------------------------------------------------------------------------
-- facts = WorldEventIntel's WE.Facts for the event's guide; look = { level,
-- side, faction (the guide's), calendarRead (the calendar answered), cal
-- (its entry: { on, secs }) }. Rows { text, state = "met" | "unmet" |
-- "info" | "unknown" }. Pure.
function EA.EventCard(facts, look)
    look = look or {}
    local rows = {}
    local function add(state, text) rows[#rows + 1] = { state = state, text = text } end
    local cal = look.cal
    if cal and cal.on then add("met", (L["On now, %s left."]):format(Dur(cal.secs or 0)))
    elseif cal then add("unmet", (L["Not on now: it starts in %s."]):format(Dur(cal.secs or 0)))
    elseif look.calendarRead then add("unmet", L["Not on the calendar for the next few months, so it can't be done now."])
    else add("unknown", L["The calendar couldn't be read, so AetherGuide can't tell whether it's on."]) end
    if look.faction and look.faction ~= "Both" then
        add(look.faction == look.side and "met" or "unmet", (L["For the %s only."]):format(L[look.faction] or look.faction))
    end
    facts = facts or {}
    if facts.minLevel then
        add((look.level or 0) >= facts.minLevel and "met" or "unmet", (L["Its quests start at level %d (you're %d)."]):format(facts.minLevel, look.level or 0))
    elseif #(facts.quests or {}) == 0 then
        add("info", L["Its guide has no quests, so no level is documented."])
    end
    if #(facts.dungeons or {}) > 0 then add("info", (L["It goes into %s: bring a group."]):format(table.concat(facts.dungeons, ", "))) end
    if (facts.items or 0) > 0 then add("info", (L["%d of its quests need an item to start."]):format(facts.items)) end
    if #(facts.quests or {}) > 0 then
        add(facts.open > 0 and "met" or "info", (L["%d of %d quests done, %d open at your level."]):format(facts.done or 0, #facts.quests, facts.open or 0))
    end
    return rows
end

EA.STATE_MARK = { met = "+", unmet = "-", info = "*", unknown = "?" }

---------------------------------------------------------------------------
-- 9248 Reward claim checklist
---------------------------------------------------------------------------
function EA:Rewards() return Part("rewards", false) end

function EA:AddReward(text, now)
    text = CleanText(text)
    if text == "" then return false end
    local list = Part("rewards", true)
    if #list >= EA.MAX_REWARDS then
        -- Make room by forgetting the oldest one you ticked; never one still waiting.
        local gone = false
        for i, r in ipairs(list) do if r.claimed then table.remove(list, i); gone = true; break end end
        if not gone then return false end
    end
    list[#list + 1] = { text = text, at = now or Now(), claimed = false }
    return true
end

function EA:SetClaimed(n, on)
    local r = Part("rewards", false)[tonumber(n) or 0]
    if not r then return false end
    r.claimed = on and true or false
    return true
end

function EA:RemoveReward(n)
    local list = Part("rewards", false)
    n = tonumber(n)
    if not (n and list[n]) then return false end
    table.remove(list, n)
    return true
end

-- Lines: waiting ones first, then claimed. Pure.
function EA.RewardLines(list, now)
    local out = {}
    for pass = 1, 2 do
        for i, r in ipairs(list or {}) do
            if (pass == 1) == (r.claimed ~= true) then
                out[#out + 1] = ("%d. [%s] %s (%s)"):format(i, r.claimed and "x" or " ", r.text,
                    (L["noted %s ago"]):format(Dur(math.max(0, (now or 0) - (r.at or now or 0)))))
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 9249 Group-size eligibility filter
---------------------------------------------------------------------------
-- The size bucket a group size falls in (1, 5, 10, 20, 40). Pure.
function EA.Bucket(n)
    n = tonumber(n)
    if not n then return nil end
    for _, s in ipairs(EA.SIZES) do if n <= s then return s end end
    return EA.SIZES[#EA.SIZES]
end

-- allowed = { [bucket] = true } or nil (every size). Returns kept, hidden,
-- unknown (no documented size: never hidden, never guessed). Pure.
function EA.FilterBySize(acts, allowed)
    local kept, hidden, unknown = {}, {}, {}
    local any = allowed and next(allowed) ~= nil
    for _, a in ipairs(acts or {}) do
        local b = EA.Bucket(a.size)
        if not b then unknown[#unknown + 1] = a
        elseif not any or allowed[b] then kept[#kept + 1] = a
        else hidden[#hidden + 1] = a end
    end
    return kept, hidden, unknown
end

-- "solo 5 40" into { [1] = true, [5] = true, [40] = true }; "all" clears. Pure.
function EA.ParseSizes(text)
    local out, any = {}, false
    for w in tostring(text or ""):lower():gmatch("%S+") do
        if w == "all" then return {} end
        local n = (w == "solo" and 1) or tonumber(w)
        local b = n and EA.Bucket(n)
        if b and b == n then out[b] = true; any = true end
    end
    return any and out or nil
end

function EA:Sizes() return Part("sizes", false) end
function EA:SetSizes(set)
    local s = Store(true)
    s.sizes = (set and next(set)) and set or nil
end

local function SizeText(n)
    if not n then return L["group size not documented"] end
    if n <= 1 then return L["solo"] end
    return (L["%d players"]):format(n)
end
EA.SizeText = SizeText

---------------------------------------------------------------------------
-- Commands: /ag endgame <word>, /ag events needs <name>
---------------------------------------------------------------------------
local function ActLine(i, a)
    local parts = { SizeText(a.size) }
    if a.reset == "lockout" then parts[#parts + 1] = L["raid lockout"] end
    return ("%d. %s (%s)"):format(i, a.title, table.concat(parts, ", "))
end

local function Pick(list, arg)
    local n = tonumber(arg)
    if n then return list[n] end
    arg = tostring(arg or ""):lower()
    if arg == "" then return nil end
    for _, x in ipairs(list) do
        local t = tostring(x.title or ""):lower()
        if x.id == arg or t == arg then return x end
    end
    for _, x in ipairs(list) do if tostring(x.title or ""):lower():find(arg, 1, true) then return x end end
end

local function ItemFromText(text)
    text = tostring(text or "")
    return tonumber(text:match("item:(%d+)")) or tonumber(text:match("^%s*(%d+)%s*$"))
end

local Words = {}
EA.Words = Words

function Words.list()
    local acts = EA:Activities(false)
    if #acts == 0 then return Say(L["No Endgame pack guides here. Is the Endgame pack installed?"]) end
    Say(L["Endgame activities:"])
    for i, a in ipairs(acts) do Out(ActLine(i, a)) end
    Out(L["/ag endgame plan add <number> plans one; /ag endgame size filters them by group size."])
end

function Words.map(arg)
    local list = EA:Attunements(true)
    if #list == 0 then return Say(L["No attunement guides here. Is the Endgame pack installed?"]) end
    local g = Pick(list, arg)
    if not g then
        Say(L["Attunements and keys (/ag endgame map <number>):"])
        for i, x in ipairs(list) do Out(("%d. %s"):format(i, tostring(x.title))) end
        return
    end
    Say((L["%s, quest by quest:"]):format(tostring(g.title)))
    for _, line in ipairs(EA.CheckpointLines(EA.Checkpoints(g, EA:Look()))) do Out(line) end
    Out(L["[x] the game counts it done, [~] you marked it (/ag endgame confirm <quest id>)."])
end

function Words.confirm(arg)
    if EA:Confirm(arg, true) then return Say((L["Quest %s marked done by you."]):format(tostring(arg))) end
    Say(L["Give a quest id: /ag endgame confirm <quest id>."])
end

function Words.unconfirm(arg)
    if EA:Confirm(arg, false) then return Say((L["Your mark on quest %s is gone."]):format(tostring(arg))) end
    Say(L["Give a quest id: /ag endgame unconfirm <quest id>."])
end

function Words.recap()
    local rows = EA.Recap(EA:Attunements(true), EA:Look())
    if #rows == 0 then return Say(L["No attunement guides here. Is the Endgame pack installed?"]) end
    Say(L["Your unlocks so far:"])
    for _, r in ipairs(rows) do Out(EA.RecapLine(r)) end
end

function Words.week()
    local rows = EA.WeeklyBoard(EA:BoardActivities(), EA:GameLook())
    if #rows == 0 then return Say(L["No raids or reset goals here. Is the Endgame pack installed?"]) end
    Say(L["Goals that depend on a reset:"])
    for _, r in ipairs(rows) do Out(EA.BoardLine(r)) end
end

function Words.timers()
    local notes = EA.CooldownNotes(EA:GameLook(), Part("reminders", false), Now())
    if #notes == 0 then return Say(L["No timers: no lockouts, sightings or reminders. /ag endgame remind 2h <text> sets one."]) end
    Say(L["Timers and notes, with where each comes from:"])
    for _, n in ipairs(notes) do Out(("%s [%s]"):format(n.text, EA.SOURCE_WORDS[n.source])) end
end

function Words.remind(arg)
    local word = tostring(arg or ""):lower():match("^%s*(%S*)")
    if word == "clear" then Store(true).reminders = nil; return Say(L["Your reminders are cleared."]) end
    local when, text = tostring(arg or ""):match("^%s*(%S+)%s+(.+)$")
    local secs = EA.ParseDuration(when)
    if secs and EA:AddReminder(text, secs) then return Say((L["Reminder set for %s from now."]):format(Dur(secs))) end
    Say(L["Use /ag endgame remind 90m <text> (m, h or d, up to 30 days), or remind clear."])
end

function Words.plan(arg)
    local verb, rest = tostring(arg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    verb = verb:lower()
    if verb == "add" or verb == "remove" then
        local a = Pick(EA:Activities(false), rest)
        if not a then return Say(L["No activity by that number or name. /ag endgame list shows them."]) end
        if EA:SetPlanned(a.id, verb == "add") then
            return Say(verb == "add" and (L["%s is in your plan."]):format(a.title) or (L["%s is out of your plan."]):format(a.title))
        end
        return Say(verb == "add" and (L["Your plan is full (%d activities)."]):format(EA.MAX_PLAN) or L["That one isn't in your plan."])
    end
    if verb == "clear" then Store(true).plan = nil; return Say(L["Your plan is cleared."]) end
    local planned = EA:Planned()
    if #planned == 0 then return Say(L["Nothing planned. /ag endgame plan add <number> (from /ag endgame list)."]) end
    Say(L["Your planned activities:"])
    for i, g in ipairs(planned) do Out(ActLine(i, EA.Activity(g))) end
end

function Words.loadout()
    local planned = EA:Planned()
    if #planned == 0 then return Say(L["Nothing planned. /ag endgame plan add <number> (from /ag endgame list)."]) end
    local acts = {}
    for _, g in ipairs(planned) do
        acts[#acts + 1] = { title = tostring(g.title or g.id), items = EA.GuideItems(g, function(s) return E:IsStepApplicable(s) end) }
    end
    local rows = EA.Loadout(acts, Have)
    if #rows == 0 then return Say(L["Your planned activities name no supplies or gear."]) end
    Say(L["What your planned activities ask you to bring:"])
    for i, r in ipairs(rows) do
        if i > 20 then Out((L["and %d more"]):format(#rows - 20)); break end
        local who = {}
        for _, b in ipairs(r.by) do who[#who + 1] = ("%s %d"):format(b.title, b.need) end
        Out((L["%s (%s): you have %s, most at once %d. %s"]):format(E:ItemName(r.itemId), r.kind == "gear" and L["gear"] or L["supply"],
            r.have and tostring(r.have) or "?", r.most, table.concat(who, "; ")))
    end
end

function Words.currency()
    local plan = EA.CurrencyPlan(EA.Turnins(EA:Guides(true)), Have)
    if #plan.turnins == 0 then return Say(L["No documented hand-ins here. Is the Endgame pack installed?"]) end
    Say(L["Items reputation hand-ins take, and what yours cover:"])
    for _, c in ipairs(plan.items) do
        Out((L["%s: you have %s, used by %d hand-ins"]):format(E:ItemName(c.itemId), c.have and tostring(c.have) or "?", #c.uses))
    end
    local shown = 0
    for _, t in ipairs(plan.turnins) do
        if (t.times or 0) > 0 and shown < 10 then
            shown = shown + 1
            Out((L["Quest %d (%s): %d hand-ins from your bags, +%s reputation each as documented"]):format(t.questId, t.title, t.times, tostring(t.rep or "?")))
        end
    end
    Out(L["Each hand-in is counted on its own: one item can't pay for two."])
end

function Words.routes(arg)
    local id = ItemFromText(arg)
    if not id then return Say(L["Name an item: /ag endgame routes <item id or link>."]) end
    local data = E.WantPackData and E:WantPackData("preraid", "AetherGuide_Endgame") or nil
    local sizes = {}
    for _, g in ipairs(EA:Guides(false)) do
        for _, s in ipairs(type(g.steps) == "table" and g.steps or {}) do
            if tonumber(s.questId) and tonumber(s.groupSize) then sizes[tonumber(s.questId)] = tonumber(s.groupSize) end
        end
    end
    local m = EA.RouteMatrix({ preraid = type(data) == "table" and data[id] or nil,
        links = E.EntityLinks and E:EntityLinks("item", id) or {},
        groupSize = function(q) return sizes[q] end,
        names = function(kind, x)
            local r = E.Entity and E:Entity(kind, x)
            local n = r and r.name
            if kind == "quest" and E.QuestTitle then n = E:QuestTitle(x) or n end
            return type(n) == "string" and n or (kind .. " " .. tostring(x))
        end })
    Say((L["Ways to get %s:"]):format(E:ItemName(id)))
    for _, col in ipairs(EA.COLUMNS) do
        local list = m[col[1]]
        Out(("%s: %s"):format(col[2], #list > 0 and table.concat(list, "; ") or L["nothing documented"]))
    end
end

function Words.rewards(arg)
    local verb, rest = tostring(arg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    verb = verb:lower()
    if verb == "add" then
        if EA:AddReward(rest) then return Say(L["Noted. Tick it with /ag endgame rewards claim <number> when you have it."]) end
        return Say(L["Give the reward's name, and keep the list under its limit."])
    elseif verb == "claim" or verb == "unclaim" then
        if EA:SetClaimed(rest, verb == "claim") then return Words.rewards("") end
        return Say(L["No reward with that number."])
    elseif verb == "remove" then
        if EA:RemoveReward(rest) then return Words.rewards("") end
        return Say(L["No reward with that number."])
    elseif verb == "clear" then
        Store(true).rewards = nil
        return Say(L["Your reward list is cleared."])
    end
    local list = EA:Rewards()
    Say(L["Rewards you noted as waiting. The game doesn't tell AetherGuide what's waiting, so this is only what you entered."])
    if #list == 0 then return Out(L["Nothing noted. /ag endgame rewards add <text>."]) end
    for _, l in ipairs(EA.RewardLines(list, Now())) do Out(l) end
end

function Words.size(arg)
    if tostring(arg or ""):match("%S") then
        local set = EA.ParseSizes(arg)
        if not set then return Say(L["Use /ag endgame size solo, 5, 10, 20 or 40 (any of them), or size all."]) end
        EA:SetSizes(set)
    end
    local set = EA:Sizes()
    local kept, hidden, unknown = EA.FilterBySize(EA:Activities(false), set)
    local words = {}
    for _, s in ipairs(EA.SIZES) do if set[s] then words[#words + 1] = SizeText(s) end end
    Say(#words > 0 and (L["Activities for %s:"]):format(table.concat(words, ", ")) or L["Activities of every group size:"])
    for i, a in ipairs(kept) do Out(ActLine(i, a)) end
    if #unknown > 0 then
        Say(L["No documented group size (check them yourself):"])
        for _, a in ipairs(unknown) do Out(a.title) end
    end
    if #hidden > 0 then Out((L["%d hidden by your group sizes. /ag endgame size all shows them."]):format(#hidden)) end
end

-- Runs one of the words. True when it was one.
function EA:Command(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local fn = Words[(word or ""):lower()]
    if not fn then return false end
    fn(arg)
    return true
end

local base = E.slashCommands and E.slashCommands.endgame
if base then
    local fn = base.fn
    base.fn = function(rest, ...)
        if EA:Command(rest) then return end
        return fn(rest, ...)
    end
    base.help = L["endgame dashboard; list, map, recap, week, timers, remind, plan, loadout, currency, routes, rewards, size (/ag endgame <word>)"]
end

-- 9247: /ag events needs <name>.
local WE = E.WorldEventIntel
if WE and WE.Command then
    local cmd = WE.Command
    function WE:Command(rest)
        local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
        if word:lower() ~= "needs" then return cmd(self, rest) end
        if arg == "" then E:Print(L["Name an event: /ag events needs <name>."]); return true end
        local e = self:Find(arg)
        if not e then E:Print(L["No world event guide by that name. /ag events guides lists them."]); return true end
        Say((L["%s: what it asks of you"]):format(e.title))
        for _, r in ipairs(EA:EventRows(e)) do Out(("%s %s"):format(EA.STATE_MARK[r.state], r.text)) end
        return true
    end
end

function EA:EventRows(e)
    local WE2 = E.WorldEventIntel
    if E.EnsureGuideLoaded and not E:GetGuide(e.id) and not (InCombatLockdown and InCombatLockdown()) then pcall(E.EnsureGuideLoaded, E, e.id) end
    local g = E:GetGuide(e.id) or e.guide
    local level = tonumber(Plain(UnitLevel and UnitLevel("player"))) or 1
    local by = WE2 and WE2.Calendar and WE2:Calendar() or {}
    local cal = WE2 and WE2.CalendarFor and WE2.CalendarFor(e.title, by) or nil
    local facts = WE2 and WE2.Facts and WE2.Facts(g, level, Done) or {}
    return EA.EventCard(facts, { level = level, side = Side(), faction = g and g.faction, cal = cal, calendarRead = next(by) ~= nil or (C_Calendar ~= nil and E.EventCountdown ~= nil) })
end
