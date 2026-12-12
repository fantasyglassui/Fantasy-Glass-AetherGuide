-- AetherGuide/DungeonBriefing.lua
-- 6.0 dungeon companion: before, during and after a dungeon. Built on the
-- walkthroughs (bosses, wings, tips), the pre-run quest list, the boss cards,
-- the loot wishlist and your saved runs.
--   * Briefing (6050): a short briefing before you go in: the dungeon's
--     level, the quests to take first and the ones in your log, its bosses,
--     your role's first card, your wishlist drops, your best time and what
--     to sort out before the door (repairs, bag space, food, ammo). A line
--     under the step on the way there; /ag briefing [dungeon] for all of it.
--   * Checklist (6055): the dungeon's quests and objectives for this run:
--     done, ready to hand in, in your log (with its objectives) or still to
--     take, the bosses still up and the wishlist drops left. A line under
--     the walkthrough's step; /ag checklist [dungeon]. With group sync on
--     (DungeonSync.lua), who else in the group needs each quest.
--   * After the dungeon (6056): when a run ends, what to do next: quests to
--     hand in and where, a trainer visit if you levelled, repairs, bag space,
--     wishlist drops still waiting, and the next step of your route.
--     /ag afterrun; a line under your step for a while.
-- All of it is also in the activity center (/ag dungeonprogress) and on the
-- dashboard's home under "Dungeon".
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local DD = E.DungeonData
if not DD then return end

local DC = {}
E.DungeonCompanion = DC
E.ActivityPages = E.ActivityPages or {}

DC.AFTER_FOR = 15 * 60  -- seconds the after-run line stays under your step
DC.LOW_DURABILITY = 50  -- percent: repair before you go in / after
DC.FEW_SLOTS = 4        -- free bag slots or fewer: make room

E:RegisterSetting({
    key = "dungeonBriefing", section = "party", default = true,
    label = L["Dungeon briefing and checklist"],
    tooltip = L["On the way to a dungeon, a short briefing under your step; inside, how many of its quests are done. /ag briefing and /ag checklist show all of it."],
})
E:RegisterSetting({
    key = "dungeonAfterTips", section = "party", default = true,
    label = L["What to do after a dungeon"],
    tooltip = L["When you leave a dungeon, say what to do next: quests to hand in, training, repairs and the next step of your route (/ag afterrun)."],
})

local function Plain(v) return E.Plain(v) end
local function Level() return DD.Level() end
local function Now() return (time and time()) or 0 end
local function Name(g) return g and (g.dungeon or g.title) or "?" end

local function OpenPage(page)
    if E.Adaptive and E.Adaptive.Open then E.Adaptive:Open(page) end
end
DC.OpenPage = OpenPage

---------------------------------------------------------------------------
-- The dungeon's quests
---------------------------------------------------------------------------
local function Matches(a, b)
    local PR = E.PreRun
    if PR and PR.Matches then return PR.Matches(a, b) end
    return type(a) == "string" and type(b) == "string" and a:lower() == b:lower()
end

-- Steps about this dungeon's quests, from its walkthrough and every loaded
-- guide (pickups marked with the dungeon, and the turn-ins of those quests).
-- Kept until the guide list changes. { [questId] = { steps = { {s, g} } } }, order.
local questCache = {}
function DC:QuestSteps(guide)
    local rev = E.registryRevision
    local c = questCache[guide.id]
    if c and c.rev == rev then return c.byQ, c.order end
    local name = Name(guide)
    local byQ, order = {}, {}
    local function add(s, g, inside)
        local q = tonumber(s.questId)
        if not q then return end
        local e = byQ[q]
        if not e then
            e = { steps = {} }
            byQ[q] = e
            order[#order + 1] = q
        end
        e.inside = e.inside or inside
        e.steps[#e.steps + 1] = { s, g }
    end
    for _, s in ipairs(guide.steps or {}) do
        if type(s) == "table" and s.questId then add(s, guide, true) end
    end
    local all = E.GetAllGuides and E:GetAllGuides() or {}
    for _, g in pairs(all) do
        if g ~= guide then
            for _, s in ipairs(g.steps or {}) do
                if type(s) == "table" and s.action == "ACCEPT" and s.questId and Matches(s.dungeon, name) then add(s, g, false) end
            end
        end
    end
    -- The turn-ins of those quests, wherever a guide has them.
    for _, g in pairs(all) do
        if g ~= guide then
            for _, s in ipairs(g.steps or {}) do
                if type(s) == "table" and s.action == "TURNIN" and byQ[tonumber(s.questId)] then add(s, g, false) end
            end
        end
    end
    E.BoundedSet(questCache, guide.id, { rev = rev, byQ = byQ, order = order }, 64)
    return byQ, order
end

-- What a quest's steps say: { questId, title, pickup, turnin, task, minLevel, inside, acceptStep, acceptGuide }.
-- Only quests with a step for this character. Pure on the steps (applies: fn(step)).
function DC.QuestInfo(q, e, applies)
    local info = { questId = q, inside = e.inside }
    local any = false
    for _, pair in ipairs(e.steps) do
        local s, g = pair[1], pair[2]
        if applies(s) then
            any = true
            if s.action == "ACCEPT" and not info.pickup then
                info.pickup, info.minLevel, info.acceptStep, info.acceptGuide = s.note, tonumber(s.minLevel), s, g
            elseif s.action == "TURNIN" and not info.turnin then
                info.turnin, info.turninStep = s.note, s
            elseif s.action == "COMPLETE" and not info.task then
                info.task = s.note
            end
        end
    end
    return any and info or nil
end

-- A quest's state: done, ready (to hand in), log, later (too low), take, or
-- none (no way to it in our data). api = { done, ready, onQuest } (fn(q)). Pure.
function DC.State(info, level, api)
    local q = info.questId
    if api.done(q) then return "done" end
    if api.ready(q) then return "ready" end
    if api.onQuest(q) then return "log" end
    if info.closed then return "none" end
    if info.minLevel and info.minLevel > (level or 0) then return "later" end
    if info.pickup then return "take" end
    return "none"
end

local function Api()
    return {
        done = function(q) return E.IsQuestDone and E:IsQuestDone(q) or false end,
        ready = function(q)
            if not C_QuestLog then return false end
            local f = C_QuestLog.ReadyForTurnIn or C_QuestLog.IsComplete
            local ok, r = pcall(f or function() return false end, q)
            return ok and Plain(r) == true or false
        end,
        onQuest = function(q)
            local ok, r = pcall(C_QuestLog and C_QuestLog.IsOnQuest or function() return false end, q)
            return ok and Plain(r) == true or false
        end,
    }
end
DC.Api = Api

local function LoadQuests(guide)
    -- The campaign's dungeon quests load on demand: /ag prerun loads them.
    if E.PreRun and E.PreRun.Missing then pcall(E.PreRun.Missing, E.PreRun, Name(guide), true) end
end

-- The dungeon's quests with their state: { info..., state, title }, by state.
DC.STATE_ORDER = { ready = 1, log = 2, take = 3, later = 4, done = 5, none = 6 }
function DC:Quests(guide, load)
    if load then LoadQuests(guide) end
    local byQ, order = self:QuestSteps(guide)
    local applies = function(s) return E:IsStepApplicable(s) end
    local api, level, out = Api(), Level(), {}
    for _, q in ipairs(order) do
        local info = DC.QuestInfo(q, byQ[q], applies)
        if info then
            if info.acceptStep and E.QuestAvailability then
                local ok, a = pcall(E.QuestAvailability, E, info.acceptStep, info.acceptGuide)
                if ok and a == "closed" then info.closed = true end
            end
            info.state = DC.State(info, level, api)
            if info.state ~= "none" then
                info.title = E:QuestTitle(q) or info.task or info.pickup or (L["Quest #%s"]):format(q)
                out[#out + 1] = info
            end
        end
    end
    table.sort(out, function(a, b)
        local sa, sb = DC.STATE_ORDER[a.state], DC.STATE_ORDER[b.state]
        if sa ~= sb then return sa < sb end
        return a.questId < b.questId
    end)
    return out
end

-- Counts: { take, log, ready, done, later, total }. Pure.
function DC.Count(quests)
    local n = { take = 0, log = 0, ready = 0, done = 0, later = 0, total = 0 }
    for _, q in ipairs(quests or {}) do
        n[q.state] = (n[q.state] or 0) + 1
        n.total = n.total + 1
    end
    return n
end

-- A quest's objectives from the game: { "3/8 Defias Pirate slain", ... }.
function DC.Objectives(q)
    local out = {}
    if not (C_QuestLog and C_QuestLog.GetQuestObjectives) then return out end
    local ok, list = pcall(C_QuestLog.GetQuestObjectives, q)
    if not ok or type(list) ~= "table" then return out end
    for _, o in ipairs(list) do
        local text = type(o) == "table" and Plain(o.text)
        if type(text) == "string" and text ~= "" then
            out[#out + 1] = (Plain(o.finished) == true and E:ThemeText("|cff66ff99") .. text .. "|r") or text
        end
    end
    return out
end

---------------------------------------------------------------------------
-- What to sort out before the door (and after)
---------------------------------------------------------------------------
local function Durability()
    local DF = E.DurabilityForecast
    if DF and DF.Lowest then
        local ok, v = pcall(DF.Lowest)
        if ok then return tonumber(v) end
    end
end

local function FreeSlots()
    local B = E.Bags
    if B and B.FreeSlots then
        local ok, v = pcall(B.FreeSlots, B)
        if ok then return tonumber(v) end
    end
end

-- The bring lines: pure on the facts { durability, freeSlots, short =
-- { "food (2)" }, low = { "arrows (40)" }, notes = { pack lines } }.
function DC.BringLines(f)
    local out = {}
    if f.durability and f.durability < DC.LOW_DURABILITY then
        out[#out + 1] = (L["Repair first: your most worn piece is at %d%%."]):format(f.durability)
    end
    if f.freeSlots and f.freeSlots <= DC.FEW_SLOTS then
        out[#out + 1] = (L["Make bag space: %d free slots."]):format(f.freeSlots)
    end
    if f.short and #f.short > 0 then out[#out + 1] = (L["Top up: %s."]):format(table.concat(f.short, ", ")) end
    if f.low and #f.low > 0 then out[#out + 1] = (L["Low on %s."]):format(table.concat(f.low, ", ")) end
    for _, n in ipairs(f.notes or {}) do out[#out + 1] = n end
    return out
end

local NAMES = { food = L["food"], water = L["drinks"] }
function DC:BringFacts(guide)
    local f = { durability = Durability(), freeSlots = FreeSlots(), short = {}, low = {}, notes = {} }
    local SU = E.Supplies
    if SU then
        local ok, short = pcall(SU.FoodWater, SU)
        for _, x in ipairs(ok and short or {}) do f.short[#f.short + 1] = ("%s (%d)"):format(NAMES[x.kind] or x.kind, x.have or 0) end
        local ok2, low = pcall(SU.LowAmmoReagents, SU)
        for _, x in ipairs(ok2 and low or {}) do f.low[#f.low + 1] = ("%s (%d)"):format(x.name, x.have or 0) end
    end
    -- The pack's own notes for this dungeon that say what to bring.
    local x = DD:Extras()
    local iid = guide and tonumber(guide.instanceId)
    for _, list in ipairs({ x and x.tank and x.tank[iid] or {}, x and x.master and x.master[iid] and x.master[iid].lines or {} }) do
        for _, line in ipairs(list) do
            if type(line) == "string" and line:lower():find("^bring") then f.notes[#f.notes + 1] = line end
        end
    end
    return f
end

---------------------------------------------------------------------------
-- Briefing (6050)
---------------------------------------------------------------------------
local function Format(s) return E.Pace and E.Pace.FormatTime and E.Pace.FormatTime(s) or tostring(math.floor((s or 0) / 60)) .. "m" end

-- The briefing's facts for a walkthrough.
function DC:BriefFacts(guide, load)
    local quests = self:Quests(guide, load)
    local n = DC.Count(quests)
    local bosses = {}
    for _, b in ipairs(guide.bosses or {}) do bosses[#bosses + 1] = b.name or "?" end
    local f = { name = Name(guide), minLevel = tonumber(guide.minLevel), maxLevel = tonumber(guide.maxLevel),
        level = Level(), take = n.take, log = n.log + n.ready, later = n.later, bosses = bosses, quests = quests }
    local WT = E.Walkthrough
    if WT and WT.WingNames then f.wings = WT.WingNames(guide) end
    local role = DD:Role()
    f.role = DD.ROLE_NAMES[role]
    local RC = E.RoleCards
    if RC and E:GetSetting("roleCards") ~= false then
        for _, b in ipairs(guide.bosses or {}) do
            local card = RC:Card(guide, b.npcId)
            if card and card[role] then f.card = ("%s: %s"):format(b.name or "?", card[role]); break end
        end
    end
    local DG = E.DungeonGear
    if DG and E:GetSetting("lootWishlist") ~= false then
        f.wishes = #DG:InDungeon(tonumber(guide.instanceId))
        local first = DG:ByBoss(guide)[1]
        f.wishBoss = first and first.boss.name
    end
    local RH = E.RunHistory
    local list = AetherGuideCharDB and AetherGuideCharDB.dungeonRuns
    local best = RH and RH.BestFor and RH.BestFor(list or {}, tonumber(guide.instanceId))
    f.best = best and best.seconds
    f.bring = DC.BringLines(self:BringFacts(guide))
    return f
end

-- The briefing as lines. Pure on the facts.
function DC.BriefLines(f)
    local out = {}
    if f.minLevel and f.maxLevel then
        local lvl = (L["Levels %d to %d; you're %d."]):format(f.minLevel, f.maxLevel, f.level or 0)
        if f.level and f.level < f.minLevel then lvl = lvl .. " " .. L["It will be hard at your level."] end
        out[#out + 1] = lvl
    end
    if (f.take or 0) > 0 or (f.log or 0) > 0 then
        out[#out + 1] = (L["Quests: %d to take before you go in, %d in your log."]):format(f.take or 0, f.log or 0)
    else
        out[#out + 1] = L["Quests: none to take or hand in here."]
    end
    if f.bosses and #f.bosses > 0 then
        local shown = {}
        for i = 1, math.min(4, #f.bosses) do shown[i] = f.bosses[i] end
        local more = #f.bosses > 4 and (L[" (+%d more)"]):format(#f.bosses - 4) or ""
        out[#out + 1] = (L["Bosses (%d): %s%s."]):format(#f.bosses, table.concat(shown, ", "), more)
    end
    if f.wings and #f.wings > 1 then out[#out + 1] = (L["Wings: %s. Agree on which ones first."]):format(table.concat(f.wings, ", ")) end
    if f.role then
        out[#out + 1] = f.card and (L["As %s: %s"]):format(f.role, f.card) or (L["Your role: %s (/ag role changes it)."]):format(f.role)
    end
    if f.wishes and f.wishes > 0 then
        out[#out + 1] = f.wishBoss and (L["Wishlist: %d drops here, the first from %s."]):format(f.wishes, f.wishBoss)
            or (L["Wishlist: %d drops here."]):format(f.wishes)
    end
    if f.best then out[#out + 1] = (L["Your best time here: %s."]):format(Format(f.best)) end
    for _, b in ipairs(f.bring or {}) do out[#out + 1] = (L["Before you go: %s"]):format(b) end
    return out
end

-- The short line under the step. Pure on the facts.
function DC.BriefShort(f)
    local parts = {}
    if (f.take or 0) > 0 then parts[#parts + 1] = (L["%d quests to take first"]):format(f.take) end
    if f.bosses and #f.bosses > 0 then parts[#parts + 1] = (L["%d bosses"]):format(#f.bosses) end
    if (f.wishes or 0) > 0 then parts[#parts + 1] = (L["%d wishlist drops"]):format(f.wishes) end
    if f.bring and #f.bring > 0 then parts[#parts + 1] = L["sort out your bags and gear first"] end
    if #parts == 0 then return nil end
    return (E:ThemeText(L["|cff99ccffBriefing for %s:|r %s. /ag briefing"])):format(f.name or "?", table.concat(parts, ", "))
end

local function Inside(guide)
    local WT = E.Walkthrough
    return WT and WT.IsInside and WT:IsInside(guide) or false
end

-- The dungeon a step is on the way to: a walkthrough's entrance (or its
-- first steps, outside), or a route step marked with a dungeon (not a pickup).
function DC:BriefFor(step, guide)
    if type(step) ~= "table" or type(guide) ~= "table" then return nil end
    if guide.kind == "walkthrough" then
        if Inside(guide) then return nil end
        return guide
    end
    if type(step.dungeon) == "string" and step.action ~= "ACCEPT" and step.action ~= "TURNIN" then
        local g = DD:GuideFor(step.dungeon)
        if g and not Inside(g) then return g end
    end
end

function DC:ShowBriefing(guide)
    DD.Say((L["briefing for %s:"]):format(Name(guide)))
    for _, line in ipairs(DC.BriefLines(self:BriefFacts(guide, true))) do AetherGuide.Out("  - " .. line) end
end

E:RegisterSlash("briefing", function(rest)
    rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    DD:Extras(true)
    -- 7.0: /ag briefing bring [dungeon][: boss, boss] (DungeonPrep.lua).
    local word, arg = rest:match("^(%S*)%s*(.-)$")
    if word and word:lower() == "bring" and E.DungeonPrep then return E.DungeonPrep:ShowBring(arg) end
    local g = rest ~= "" and DD:GuideFor(rest) or DD:Current()
    if not g then return DD.Say(L["which dungeon? Type /ag briefing <dungeon name>."]) end
    DC:ShowBriefing(g)
end, L["a short briefing for a dungeon (/ag briefing [dungeon]), or what to bring (/ag briefing bring [dungeon][: boss, boss])"])

---------------------------------------------------------------------------
-- Checklist (6055)
---------------------------------------------------------------------------
DC.STATE_TEXT = {
    ready = L["ready to hand in"], log = L["in your log"], take = L["not taken yet"],
    later = L["from level %d"], done = L["done"],
}

function DC.StateText(q)
    local t = DC.STATE_TEXT[q.state] or q.state
    if q.state == "later" then return t:format(q.minLevel or 0) end
    return t
end

-- Who else in the group needs a quest (DungeonSync.lua): "Anna, Bo" or nil.
local function Others(qid)
    local DS = E.DungeonSync
    return DS and DS.NeedsQuest and DS:NeedsQuest(qid) or nil
end

-- The checklist as rows { text, done }. Pure on its input:
-- quests (from DC:Quests), bosses = { { name, down } }, wishes = { "item (boss)" },
-- objectives = fn(q) -> { text }, others = fn(q) -> text|nil.
function DC.ChecklistRows(quests, bosses, wishes, objectives, others)
    local rows = {}
    local function add(text, done) rows[#rows + 1] = { text = text, done = done } end
    add(L["Quests"])
    if #quests == 0 then add("  " .. L["No quests for this dungeon in your guides."]) end
    for _, q in ipairs(quests) do
        local mark = (q.state == "done" or q.state == "ready") and E:ThemeText("|cff66ff99[x]|r ") or "[ ] "
        local line = ("  %s%s (%s)"):format(mark, q.title or "?", DC.StateText(q))
        local who = others and others(q.questId)
        if who then line = line .. " " .. (L["- also: %s"]):format(who) end
        add(line, q.state == "done" or q.state == "ready")
        if q.state == "log" then
            for _, o in ipairs(objectives and objectives(q.questId) or {}) do add("      " .. o) end
        elseif q.state == "take" and q.pickup then
            add("      " .. q.pickup)
        elseif q.state == "ready" and q.turnin then
            add("      " .. q.turnin)
        end
    end
    if bosses and #bosses > 0 then
        local down = 0
        for _, b in ipairs(bosses) do if b.down then down = down + 1 end end
        add((L["Bosses: %d of %d down"]):format(down, #bosses))
        for _, b in ipairs(bosses) do
            add(("  %s%s"):format(b.down and E:ThemeText("|cff66ff99[x]|r ") or "[ ] ", b.name or "?"), b.down)
        end
    end
    if wishes and #wishes > 0 then
        add(L["Wishlist drops"])
        for _, w in ipairs(wishes) do add("  [ ] " .. w) end
    end
    return rows
end

function DC:Checklist(guide, load)
    local quests = self:Quests(guide, load)
    local bosses = {}
    local WT = E.Walkthrough
    for i, b in ipairs(guide.bosses or {}) do bosses[#bosses + 1] = { name = b.name, down = WT and WT:IsKilled(guide, i) or false } end
    local wishes = {}
    local DG = E.DungeonGear
    if DG and E:GetSetting("lootWishlist") ~= false then
        local iid = tonumber(guide.instanceId)
        for _, it in ipairs(DG:InDungeon(iid)) do
            wishes[#wishes + 1] = ("%s (%s)"):format(E:ItemName(it.id), DD:BossName(iid, it.npc))
        end
    end
    return DC.ChecklistRows(quests, bosses, wishes, DC.Objectives, Others), quests
end

E:RegisterSlash("checklist", function(rest)
    rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    DD:Extras(true)
    local g = rest ~= "" and DD:GuideFor(rest) or DD:Current()
    if not g then return DD.Say(L["which dungeon? Type /ag checklist <dungeon name>."]) end
    DD.Say((L["checklist for %s:"]):format(Name(g)))
    for _, r in ipairs((DC:Checklist(g, true))) do AetherGuide.Out("  " .. r.text) end
end, L["the quests, bosses and wishlist drops for a dungeon run (/ag checklist [dungeon])"])

-- The short line under a walkthrough's step inside. Pure on the counts.
function DC.ChecklistShort(n, needing)
    if (n.total or 0) == 0 then return nil end
    local open = (n.log or 0) + (n.take or 0)
    local text = (E:ThemeText(L["|cff99ccffQuests here:|r %d of %d done"])):format((n.done or 0) + (n.ready or 0), n.total - (n.later or 0))
    if open > 0 and (n.log or 0) > 0 then text = text .. ", " .. (L["%d in your log"]):format(n.log) end
    if needing then text = text .. "; " .. needing end
    return text .. ". /ag checklist"
end

---------------------------------------------------------------------------
-- After the dungeon (6056)
---------------------------------------------------------------------------
-- The facts after a run, live.
function DC:AfterFacts(after)
    local g = after and (DD:Walkthroughs()[tonumber(after.iid)] or DD:GuideFor(after.name))
    local f = { name = after and after.name or (g and Name(g)) or "?", ready = {}, open = {}, levelFrom = after and after.level,
        levelTo = Level(), durability = Durability(), freeSlots = FreeSlots() }
    if g then
        for _, q in ipairs(self:Quests(g, false)) do
            if q.state == "ready" then f.ready[#f.ready + 1] = { title = q.title, where = q.turnin }
            elseif q.state == "log" then f.open[#f.open + 1] = q.title end
        end
        local DG = E.DungeonGear
        if DG and E:GetSetting("lootWishlist") ~= false then f.wishLeft = #DG:InDungeon(tonumber(g.instanceId)) end
        -- 9.0 (9170): the way out (InstanceRoutes.lua).
        local IR = E.InstanceRoutes
        if IR and IR.ExitLine then f.exit = IR.ExitLine(g) end
    end
    local step, idx, guide = E:GetActiveStep()
    if step and guide and guide.kind ~= "walkthrough" then
        local ok, text = pcall(E.DescribeStep or function() return nil end, E, step)
        f.nextStep = ok and type(text) == "string" and text or step.note
    end
    return f
end

-- The after-run lines. Pure on the facts.
function DC.AfterLines(f)
    local out = {}
    if #f.ready > 0 then
        local names = {}
        for _, r in ipairs(f.ready) do names[#names + 1] = r.title end
        out[#out + 1] = (L["Hand in %d quests: %s."]):format(#f.ready, table.concat(names, ", "))
        for _, r in ipairs(f.ready) do
            if r.where then out[#out + 1] = "  " .. r.where end
        end
    end
    if #f.open > 0 then out[#out + 1] = (L["Not finished yet: %s. Go back in, or drop them to make room."]):format(table.concat(f.open, ", ")) end
    if f.levelFrom and f.levelTo and f.levelTo > f.levelFrom then
        out[#out + 1] = (L["You reached level %d: new spells wait at your trainer (/ag training)."]):format(f.levelTo)
    end
    if f.durability and f.durability < DC.LOW_DURABILITY then
        out[#out + 1] = (L["Repair: your most worn piece is at %d%%."]):format(f.durability)
    end
    if f.freeSlots and f.freeSlots <= DC.FEW_SLOTS then
        out[#out + 1] = (L["Bags nearly full (%d free): sell or bank on the way."]):format(f.freeSlots)
    end
    if (f.wishLeft or 0) > 0 then
        out[#out + 1] = (L["%d wishlist drops still wait in %s (/ag wishlist here)."]):format(f.wishLeft, f.name)
    end
    if f.exit then out[#out + 1] = f.exit end
    if f.nextStep and f.nextStep ~= "" then out[#out + 1] = (L["Next on your route: %s"]):format(f.nextStep) end
    return out
end

-- The short line under your step. Pure on the facts.
function DC.AfterShort(f)
    local parts = {}
    if #f.ready > 0 then parts[#parts + 1] = (L["hand in %d quests"]):format(#f.ready) end
    if f.levelFrom and f.levelTo and f.levelTo > f.levelFrom then parts[#parts + 1] = L["visit your trainer"] end
    if f.durability and f.durability < DC.LOW_DURABILITY then parts[#parts + 1] = L["repair"] end
    if #parts == 0 then return nil end
    return (E:ThemeText(L["|cff99ccffAfter %s:|r %s. /ag afterrun"])):format(f.name, table.concat(parts, ", "))
end

local function After()
    local a = AetherGuideCharDB and AetherGuideCharDB.dungeonAfter
    return type(a) == "table" and a or nil
end
DC.After = After

function DC:ShowAfter(quiet)
    local a = After()
    if not a then
        if not quiet then DD.Say(L["no dungeon run to follow up yet. This shows after you leave one."]) end
        return
    end
    local lines = DC.AfterLines(self:AfterFacts(a))
    if #lines == 0 then
        if not quiet then DD.Say((L["after %s: nothing left to do. Carry on with your route."]):format(a.name or "?")) end
        return
    end
    DD.Say((L["after %s:"]):format(a.name or "?"))
    for _, line in ipairs(lines) do AetherGuide.Out("  - " .. line) end
end

E:RegisterSlash("afterrun", function() DC:ShowAfter(false) end,
    L["what to do after your last dungeon: hand-ins, training, repairs and your next step"])

E:RegisterCallback("DUNGEON_RUN_FINISHED", function(entry)
    if type(entry) ~= "table" or not AetherGuideCharDB then return end
    AetherGuideCharDB.dungeonAfter = { name = entry.name, iid = entry.instanceId, level = entry.level, at = Now() }
    if E:GetSetting("dungeonAfterTips") == false then return end
    -- A moment later, once the route is back and the quest log is read.
    local function show() DC:ShowAfter(true) end
    if C_Timer and C_Timer.After then C_Timer.After(3, E:Guard("dungeon after", show)) else show() end
end)

---------------------------------------------------------------------------
-- Lines under the step
---------------------------------------------------------------------------
local briefCache = { key = nil, text = nil, at = 0 }
E:RegisterNoteLine("dungeonBriefing", function(step, guide)
    if E:GetSetting("dungeonBriefing") == false then return nil end
    local g = DC:BriefFor(step, guide)
    if g then
        -- The briefing reads bags and gear: once every few seconds is plenty.
        local key = g.id
        local t = (GetTime and GetTime()) or 0
        if briefCache.key == key and t - briefCache.at < 5 then return briefCache.text end
        local ok, f = pcall(DC.BriefFacts, DC, g, false)
        local text = ok and DC.BriefShort(f) or nil
        briefCache.key, briefCache.text, briefCache.at = key, text and AetherGuide:ThemeText(text) or nil, t
        return briefCache.text
    end
    if type(guide) == "table" and guide.kind == "walkthrough" and Inside(guide) then
        local ok, quests = pcall(DC.Quests, DC, guide, false)
        if not ok then return nil end
        local needing
        local DS = E.DungeonSync
        if DS and DS.GroupNeedLine then needing = DS:GroupNeedLine(quests) end
        local text = DC.ChecklistShort(DC.Count(quests), needing)
        return text and AetherGuide:ThemeText(text) or nil
    end
end, 9)

E:RegisterNoteLine("dungeonAfter", function(_, guide)
    if E:GetSetting("dungeonAfterTips") == false then return nil end
    local a = After()
    if not a or Now() - (a.at or 0) > DC.AFTER_FOR then return nil end
    if type(guide) == "table" and guide.kind == "walkthrough" then return nil end
    if IsInInstance and IsInInstance() then return nil end
    local ok, f = pcall(DC.AfterFacts, DC, a)
    local text = ok and DC.AfterShort(f) or nil
    return text and AetherGuide:ThemeText(text) or nil
end, 8)

---------------------------------------------------------------------------
-- Activity center pages and the dashboard
---------------------------------------------------------------------------
local function GuideFromPage(page)
    local iid = tonumber(tostring(page):match(":(%d+)"))
    return iid and DD:Walkthroughs()[iid] or DD:Current()
end

local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end

E.ActivityPages.briefing = function(page, rows, open)
    local g = GuideFromPage(page)
    if not g then Row(rows, L["Pick a dungeon walkthrough, or stand on a step on the way to one."]) return end
    Row(rows, (L["Briefing for %s"]):format(Name(g)))
    for _, line in ipairs(DC.BriefLines(DC:BriefFacts(g, true))) do Row(rows, line) end
    Row(rows, L["Checklist for this run"], function() open("checklist:" .. g.instanceId) end)
    if E.ActivityPages.bring then Row(rows, L["What to bring"], function() open("bring:" .. g.instanceId) end) end
    if E.ActivityPages.roleready then Row(rows, L["Role readiness: tank, healer, damage"], function() open("roleready:" .. g.instanceId) end) end
end

E.ActivityPages.checklist = function(page, rows, open)
    local g = GuideFromPage(page)
    if not g then Row(rows, L["Pick a dungeon walkthrough, or stand on a step on the way to one."]) return end
    Row(rows, (L["Checklist for %s"]):format(Name(g)))
    for _, r in ipairs((DC:Checklist(g, true))) do Row(rows, r.text) end
    -- Group sync is opt-in (6.0 #10): in a group with it off, say how to
    -- turn it on; a click is the player's choice.
    local DS, Comms = E.DungeonSync, E.Comms
    if DS and DS.On and not DS.On() and Comms and Comms:GroupChannel() then
        Row(rows, L["Group sync is off. /ag groupsync on turns it on."], function() E:SetSetting("dungeonGroupSync", true) end)
    end
end

E.ActivityPages.after = function(_, rows)
    local a = After()
    if not a then Row(rows, L["no dungeon run to follow up yet. This shows after you leave one."]) return end
    Row(rows, (L["After %s"]):format(a.name or "?"))
    local lines = DC.AfterLines(DC:AfterFacts(a))
    if #lines == 0 then Row(rows, L["Nothing left to do. Carry on with your route."]) end
    for _, line in ipairs(lines) do Row(rows, line) end
end

if E.RunHistory and E.RunHistory.PageRows then
    E.ActivityPages.runs = function(page, rows, open) E.RunHistory:PageRows(page, rows, open) end
    E.ActivityPages.run = E.ActivityPages.runs
end

-- The dungeon companion's rows on the activity center's dungeon page.
function DC:MenuRows(rows, open)
    local g = DD:Current()
    if g then
        local iid = g.instanceId
        Row(rows, (L["Briefing for %s"]):format(Name(g)), function() open("briefing:" .. iid) end)
        Row(rows, (L["Checklist for %s"]):format(Name(g)), function() open("checklist:" .. iid) end)
        if E.ActivityPages.cards then Row(rows, (L["Boss cards for %s"]):format(Name(g)), function() open("cards:" .. iid) end) end
        if E.ActivityPages.instance then Row(rows, (L["Everything about %s"]):format(Name(g)), function() open("instance:" .. iid) end) end
    end
    -- 7.0 phase 06 pages (DungeonIntel.lua, DungeonPrep.lua, RaidJournal.lua).
    if E.ActivityPages.instance then Row(rows, L["Instance knowledge center: every dungeon and raid"], function() open("instance") end) end
    if E.ActivityPages.dplan then Row(rows, L["Your dungeon plan"], function() open("dplan") end) end
    if E.ActivityPages.lootplan then Row(rows, L["Loot plan: the runs that get your wishlist"], function() open("lootplan") end) end
    if E.ActivityPages.dstats then Row(rows, L["Dungeon efficiency"], function() open("dstats") end) end
    if E.ActivityPages.groupprep then Row(rows, L["Group preparation"], function() open("groupprep") end) end
    if E.ActivityPages.raidj then Row(rows, L["Raid journal"], function() open("raidj") end) end
    if E.ActivityPages.atlas then Row(rows, L["Dungeon atlas: every floor, boss and quest spot"], function() open("atlas") end) end
    Row(rows, L["Your dungeon runs"], function() open("runs") end)
    if After() then Row(rows, L["After your last dungeon"], function() open("after") end) end
end

-- The dashboard's home: chips for the dungeon you're on or near.
DC.ICON = "Interface\\Icons\\INV_Misc_Key_14"
function DC.HomeItems()
    local g = DD:Current()
    local out = {}
    local function chip(text, page, tipText)
        out[#out + 1] = { text = text, icon = DC.ICON,
            tip = function() return text, { { text = tipText, color = "muted" } } end,
            click = function()
                local D = E.Dashboard
                if D and D.Hide then D:Hide() end
                OpenPage(page)
            end }
    end
    if g then
        chip((L["Briefing: %s"]):format(Name(g)), "briefing:" .. g.instanceId, L["Quests, bosses, your role and what to bring."])
        chip(L["Checklist"], "checklist:" .. g.instanceId, L["The quests, bosses and wishlist drops for this run."])
        if E.ActivityPages.cards then chip(L["Boss cards"], "cards:" .. g.instanceId, L["A card per boss with tactics for your role."]) end
        if E.ActivityPages.instance then chip(L["Everything about it"], "instance:" .. g.instanceId, L["Maps, bosses, quests, loot, tips and preparation in one place."]) end
    else
        local DI = E.DungeonIntel
        local nextUp = DI and DI.NextPlanned and DI:NextPlanned()
        if nextUp then
            chip((L["Next on your plan: %s"]):format(DI.Name(nextUp.guide)), "instance:" .. nextUp.guide.instanceId,
                L["The next dungeon on your own plan (/ag dungeonplan list)."])
        end
    end
    local a = After()
    if a and Now() - (a.at or 0) <= DC.AFTER_FOR * 4 then
        chip((L["After %s"]):format(a.name or "?"), "after", L["Hand-ins, training, repairs and your next step."])
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "dungeon", order = 54, head = L["Dungeon"], items = DC.HomeItems })
end

-- For the side panel (SidePanel.lua): the checklist line inside a dungeon.
function DC:PanelLine()
    local g = DD:Current()
    if not g then return nil end
    local ok, quests = pcall(DC.Quests, DC, g, false)
    if not ok then return nil end
    local n = DC.Count(quests)
    if n.total == 0 then return nil end
    return (L["Quests: %d of %d done"]):format(n.done + n.ready, n.total - n.later)
end
