-- AetherGuide/DuoSync.lua
-- Group sync for duo and group routes (9.0 feature 5). When you're in a
-- party with someone else who uses AetherGuide, each of you can share the
-- guide you're on, your step and the quest progress of that step, so the
-- Glass tracker shows one short line per partner ("Tengenn: 2 steps
-- behind", "same step", "ahead by 1") with their objective in a tooltip,
-- a quiet "Wait for Tengenn" when they're behind on a kill or collect step
-- you're on together, and Today a small "Your group" card.
--
-- Builds on Comms.lua (its queue, its limit, and its hold in combat) and
-- Party.lua (who is in the group). Rules:
--   * Sent only with "Share my guide step with my group" (on by itself for
--     duo and group routes, off for others), only to the party, only out
--     of combat, at most once every DS.GAP seconds.
--   * Nothing that arrives moves your step. "Go to their step" acts only
--     on a click, out of combat.
--   * Partners are kept in memory for the session only, and forgotten when
--     they leave the group. Nothing here is saved.
--
-- Message (Comms kind "DY"), fields split by "^":
--   1^flag^guideId^step^steps^family^questId^objectives^title
--   flag: "s" my step, "h" my step and please send yours
--   objectives: "have/need,have/need" (at most DS.MAX_OBJ)
-- A first field other than "1" is a newer (or older) format: ignored, and
-- the line says they use another version.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E or not E.Comms or not E.Party then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Comms, Party = E.Comms, E.Party

local DS = {}
E.DuoSync = DS

DS.VERSION = "1"
DS.KIND = "DY"
DS.GAP = 4              -- seconds between two sends of ours
DS.REPLY_GAP = 10       -- seconds between two answers to "send yours"
DS.EXPIRE = 30 * 60     -- forget a partner quiet this long
DS.MAX_OBJ = 8
DS.MAX_STEPS = 9999
DS.CHANNELS = { PARTY = true, INSTANCE_CHAT = true }

DS.partners = {}        -- [name] = { guideId, idx, count, family, questId, objectives, title, time } or { other = true }

local function Now() return (GetTime and GetTime()) or os.time() end
local function Plain(v) return E.Plain(v) end

---------------------------------------------------------------------------
-- The setting
---------------------------------------------------------------------------
E:RegisterSetting({
    key = "duoSyncShare", section = "party", default = "auto",
    label = L["Share my guide step with my group"],
    tooltip = L["Sends your guide, step and quest progress to group members who use AetherGuide. Only to your group, never in combat. Nothing moves your step."],
    choices = {
        { value = "auto", label = L["On duo and group routes"] },
        { value = "on", label = L["Always"] },
        { value = "off", label = L["Never"] },
    },
    onChange = function() DS:SettingChanged() end,
})

-- The guide's route family: the campaign catalog's, else the purpose its
-- category gives ("group", "campaign"...). "" when neither knows.
function DS.Family(guide)
    if type(guide) ~= "table" then return "" end
    local c = E.CampaignCatalog
    local fam = type(c) == "table" and type(c.byId) == "table" and c.byId[guide.id] or nil
    if type(fam) ~= "string" and E.GuidePurpose then
        local ok, purpose = pcall(E.GuidePurpose, E, guide)
        fam = ok and purpose or nil
    end
    fam = type(fam) == "string" and fam:lower():gsub("[^%l]", "") or ""
    return fam:sub(1, 16)
end

-- A duo or group route: the group family, or a category that says so.
function DS.IsGroupRoute(guide)
    if type(guide) ~= "table" then return false end
    if DS.Family(guide) == "group" then return true end
    local GT = E.GuideTags
    if GT and GT.FromCategory then
        local ok, tags = pcall(GT.FromCategory, guide)
        if ok and type(tags) == "table" and tags.group then return true end
    end
    local lc = tostring(guide.category or ""):lower()
    return lc:find("duo route", 1, true) ~= nil or lc:find("group route", 1, true) ~= nil
end

-- Whether we share now: the setting, and for "auto" the guide's kind.
function DS:Sharing(guide)
    local v = E:GetSetting("duoSyncShare")
    if v == "off" or v == false then return false end
    if v == "on" or v == true then return true end
    if guide == nil then guide = select(3, E:GetActiveStep()) end
    return DS.IsGroupRoute(guide)
end

---------------------------------------------------------------------------
-- The message (pure)
---------------------------------------------------------------------------
local function Clean(s, max)
    s = tostring(s or ""):gsub("[%c|%^~]", " ")
    if max and #s > max then s = s:sub(1, max):gsub("[\192-\255][\128-\191]*$", "") end
    return s
end
DS.Clean = Clean

local function Whole(v, lo, hi)
    if type(v) ~= "string" or not v:match("^%d+$") or #v > 7 then return nil end
    local n = tonumber(v)
    if not n or n < lo or n > hi then return nil end
    return n
end

-- state = { flag, guideId, idx, count, family, questId, objectives = { {have, need} }, title }
function DS.Encode(state)
    local objs = {}
    for i, o in ipairs(state.objectives or {}) do
        if i > DS.MAX_OBJ then break end
        objs[#objs + 1] = ("%d/%d"):format(math.max(0, math.min(999, tonumber(o[1]) or 0)), math.max(0, math.min(999, tonumber(o[2]) or 0)))
    end
    local guideId = Clean(state.guideId, 60)
    local body = table.concat({ DS.VERSION, state.flag == "h" and "h" or "s", guideId,
        tostring(guideId ~= "" and math.max(0, math.min(DS.MAX_STEPS, math.floor(tonumber(state.idx) or 0))) or 0),
        tostring(guideId ~= "" and math.max(0, math.min(DS.MAX_STEPS, math.floor(tonumber(state.count) or 0))) or 0),
        Clean(state.family, 16):gsub("[^%l]", ""),
        tostring(Comms.QuestId(state.questId) or 0),
        table.concat(objs, ","), Clean(state.title, 50) }, "^")
    if #body + #DS.KIND + 1 > Comms.MAX_LEN then return nil end
    return body
end

-- The fields of a message, or nil and why ("version", "bad"). Pure.
function DS.Decode(payload)
    if type(payload) ~= "string" or payload == "" or #payload > Comms.MAX_LEN then return nil, "bad" end
    local f = {}
    for field in (payload .. "^"):gmatch("([^%^]*)%^") do f[#f + 1] = field end
    if f[1] ~= DS.VERSION then
        if f[1] and f[1]:match("^%d+$") then return nil, "version" end
        return nil, "bad"
    end
    if #f ~= 9 then return nil, "bad" end
    local flag = f[2]
    if flag ~= "s" and flag ~= "h" then return nil, "bad" end
    local guideId = f[3]
    if #guideId > 60 or (guideId ~= "" and not guideId:match("^[%w_%-%.:]+$")) then return nil, "bad" end
    local idx, count = Whole(f[4], 0, DS.MAX_STEPS), Whole(f[5], 0, DS.MAX_STEPS)
    if not idx or not count or idx > count then return nil, "bad" end
    if guideId ~= "" and idx < 1 then return nil, "bad" end
    if guideId == "" and (idx ~= 0 or count ~= 0) then return nil, "bad" end
    if #f[6] > 16 or not f[6]:match("^%l*$") then return nil, "bad" end
    local questId = f[7] == "0" and 0 or Comms.QuestId(f[7])
    if not questId or not f[7]:match("^%d+$") then return nil, "bad" end
    local objectives = {}
    if f[8] ~= "" then
        for pair in (f[8] .. ","):gmatch("([^,]*),") do
            local have, need = pair:match("^(%d+)/(%d+)$")
            have, need = Whole(have, 0, 999), Whole(need, 0, 999)
            if not have or not need or #objectives >= DS.MAX_OBJ then return nil, "bad" end
            objectives[#objectives + 1] = { have, need }
        end
    end
    if #f[9] > 50 or f[9]:find("[%c|~]") then return nil, "bad" end
    return { flag = flag, guideId = guideId, idx = idx, count = count, family = f[6], questId = questId,
        objectives = objectives, title = f[9] }
end

---------------------------------------------------------------------------
-- What we send
---------------------------------------------------------------------------
-- The quest objectives of a step: { { have, need, label, kind } }, for a
-- step that does a quest's objectives. Read from the game, Plain first.
function DS.Objectives(step)
    if type(step) ~= "table" or step.action ~= "COMPLETE" then return {} end
    local q = Comms.QuestId(step.questId)
    local api = C_QuestLog
    if not q or not (api and api.GetQuestObjectives) then return {} end
    local ok, raw = pcall(api.GetQuestObjectives, q)
    if not ok or type(raw) ~= "table" then return {} end
    local out = {}
    for _, o in ipairs(raw) do
        if #out >= DS.MAX_OBJ or type(o) ~= "table" then break end
        local have, need = tonumber(Plain(o.numFulfilled)), tonumber(Plain(o.numRequired))
        local done = Plain(o.finished) == true
        if not need or need ~= need or need < 0 then need = 1; have = done and 1 or 0 end
        if not have or have ~= have or have < 0 then have = done and need or 0 end
        local label = Plain(o.text)
        label = type(label) == "string" and label:gsub("^%s*%d+%s*/%s*%d+%s+", ""):gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "") or nil
        out[#out + 1] = { math.floor(math.min(have, 999)), math.floor(math.min(need, 999)), label = label,
            kind = type(Plain(o.type)) == "string" and Plain(o.type) or nil }
    end
    return out
end

function DS:State(flag)
    local step, idx, guide = E:GetActiveStep()
    if not guide then return { flag = flag, guideId = "", idx = 0, count = 0, family = "", questId = 0, objectives = {}, title = "" } end
    return { flag = flag, guideId = guide.id, idx = idx or 1, count = #(guide.steps or {}), family = DS.Family(guide),
        questId = step and step.action == "COMPLETE" and tonumber(step.questId) or 0,
        objectives = DS.Objectives(step), title = guide.title or "" }
end

local lastSent, lastBody, lastReply = -1000, nil, -1000
local pending, pendingFlag, timerOn = false, nil, false
DS.held = false

-- Send our state now when we may: the setting, a group, out of combat,
-- the gap since our last send. Returns true when it went in Comms' queue.
function DS:Flush()
    if not pending then return false end
    if not self:Sharing() then pending = false; return false end
    local channel = Comms:GroupChannel()
    if not channel or not DS.CHANNELS[channel] then pending = false; return false end
    if Comms.Held() then DS.held = true; return false end
    local now = Now()
    if now - lastSent < DS.GAP then
        local wait = DS.GAP - (now - lastSent)
        if not timerOn and C_Timer and C_Timer.After then
            timerOn = true
            C_Timer.After(wait + 0.05, E:Guard("duo sync", function() timerOn = false; DS:Flush() end))
        end
        return false
    end
    local flag = pendingFlag or "s"
    local body = DS.Encode(self:State(flag))
    pending, pendingFlag, DS.held = false, nil, false
    if not body or (flag == "s" and body == lastBody) then return false end
    -- Remembered only once it went out: a refused send is tried again.
    if not Comms:Send(DS.KIND, body, channel, nil, "duoSync") then return false end
    lastSent, lastBody = now, body
    return true
end

-- Ask for a send (after a step change, quest progress, joining a group).
-- flag "h" asks the others to send theirs too; force sends even unchanged.
function DS:Schedule(flag, force)
    if not self:Sharing() or not Comms:GroupChannel() then return false end
    pending = true
    if flag == "h" then pendingFlag = "h" end
    if force then lastBody = nil end
    return self:Flush()
end

function DS:SettingChanged()
    if self:Sharing() then self:Schedule("h", true) else pending, pendingFlag = false, nil; Comms:DropQueued({ [DS.KIND] = true }) end
    E:FireEvent("GROUP_STEPS_CHANGED")
end

---------------------------------------------------------------------------
-- What we hear
---------------------------------------------------------------------------
function DS:Heard(payload, sender, channel)
    if not DS.CHANNELS[channel or ""] or type(sender) ~= "string" then return false end
    if not Party:InGroup(sender) then return false end
    local state, why = DS.Decode(payload)
    if not state then
        if why == "version" then
            DS.partners[sender] = { other = true, time = Now() }
            E:FireEvent("GROUP_STEPS_CHANGED")
        end
        return false
    end
    state.time = Now()
    state.flag = nil
    DS.partners[sender] = state
    if payload:match("^1%^h%^") and self:Sharing() and Now() - lastReply >= DS.REPLY_GAP then
        lastReply = Now()
        self:Schedule("s", true)
    end
    E:FireEvent("GROUP_STEPS_CHANGED")
    return true
end

Comms:Register(DS.KIND, function(payload, sender, channel) DS:Heard(payload, sender, channel) end)

-- Forget partners who left or went quiet; everyone when we're not grouped.
function DS:Prune()
    local now, changed = Now(), false
    for name, p in pairs(self.partners) do
        if not Party:InGroup(name) or now - (p.time or 0) > DS.EXPIRE then self.partners[name] = nil; changed = true end
    end
    return changed
end

function DS:Clear()
    self.partners = {}
    pending, pendingFlag, timerOn, DS.held = false, nil, false, false
    lastSent, lastBody, lastReply = -1000, nil, -1000
end

---------------------------------------------------------------------------
-- What we show (pure on the partners and our step)
---------------------------------------------------------------------------
function DS.GuideName(p)
    local g = p.guideId ~= "" and E:GetGuide(p.guideId) or nil
    local title = g and g.title or (p.title ~= "" and p.title) or p.guideId
    return Clean(title, 50)
end

-- How many chapters guide b is after guide a in the same campaign family
-- (negative: before it), or nil when they aren't chapters of one campaign.
-- The chapters' own links (nextGuideId) first; else the campaign catalog's
-- family, same faction, in level order.
DS.MAX_CHAPTERS = 40
local function Walk(from, to)
    local id, seen = from, {}
    for n = 1, DS.MAX_CHAPTERS do
        local g = id and not seen[id] and E.GetGuide and E:GetGuide(id) or nil
        if not g then return nil end
        seen[id] = true
        id = g.nextGuideId
        if id == to then return n end
    end
end

local function CatalogOrder(a, b)
    local c = E.CampaignCatalog
    if type(c) ~= "table" or type(c.byId) ~= "table" or type(c.families) ~= "table" then return nil end
    local fam = c.byId[a]
    if type(fam) ~= "string" or c.byId[b] ~= fam or type(c.families[fam]) ~= "table" then return nil end
    local info = type(c.guides) == "table" and c.guides or {}
    local function Info(id) return type(info[id]) == "table" and info[id] or {} end
    local faction = Info(a).faction
    if Info(b).faction ~= faction then return nil end
    local list = {}
    for _, id in ipairs(c.families[fam]) do
        local i = Info(id)
        if i.faction == faction and tonumber(i.minLevel) then list[#list + 1] = id end
    end
    table.sort(list, function(x, y)
        local ix, iy = Info(x), Info(y)
        if ix.minLevel ~= iy.minLevel then return ix.minLevel < iy.minLevel end
        local mx, my = tonumber(ix.maxLevel) or 0, tonumber(iy.maxLevel) or 0
        if mx ~= my then return mx < my end
        return x < y
    end)
    local at, bt
    for i, id in ipairs(list) do
        if id == a then at = i end
        if id == b then bt = i end
    end
    return at and bt and (bt - at) or nil
end

function DS.ChapterDistance(a, b)
    if type(a) ~= "string" or type(b) ~= "string" or a == "" or b == "" then return nil end
    if a == b then return 0 end
    local n = Walk(a, b)
    if n then return n end
    n = Walk(b, a)
    if n then return -n end
    return CatalogOrder(a, b)
end

-- A chapter's short name ("Duskwood campaign"): the guide's, else the
-- catalog's, else its title.
function DS.ChapterName(p)
    local g = p.guideId ~= "" and E.GetGuide and E:GetGuide(p.guideId) or nil
    local c = E.CampaignCatalog
    local info = type(c) == "table" and type(c.guides) == "table" and c.guides[p.guideId] or nil
    local short = g and g.shortTitle or type(info) == "table" and info.shortTitle or nil
    if type(short) == "string" and short:match("%S") then return Clean(short, 50) end
    return DS.GuideName(p)
end

-- "same step", "2 steps behind", "ahead by 1", "1 chapter ahead (Duskwood
-- campaign, step 12)", "on <guide>"... for one partner against our step.
function DS.Relation(p, myGuide, myIdx)
    if p.other then return L["another AetherGuide version"] end
    if p.guideId == "" then return L["no guide picked"] end
    if myGuide and myGuide.id == p.guideId and myIdx then
        local d = p.idx - myIdx
        if d == 0 then return L["same step"] end
        if d == -1 then return L["1 step behind"] end
        if d < 0 then return (L["%d steps behind"]):format(-d) end
        return (L["ahead by %d"]):format(d)
    end
    local d = myGuide and DS.ChapterDistance(myGuide.id, p.guideId)
    if d and d ~= 0 then
        local rel
        if d == 1 then rel = L["1 chapter ahead"]
        elseif d > 1 then rel = (L["%d chapters ahead"]):format(d)
        elseif d == -1 then rel = L["1 chapter behind"]
        else rel = (L["%d chapters behind"]):format(-d) end
        return (L["%s (%s, step %d)"]):format(rel, DS.ChapterName(p), p.idx)
    end
    return (L["on %s"]):format(DS.GuideName(p))
end

-- What they're doing: their step from our copy of the guide, with their
-- objective counts (our words for them when we have the same quest).
function DS.StepText(p)
    if p.other or p.guideId == "" then return nil end
    local g = E:GetGuide(p.guideId)
    local step = g and g.steps and g.steps[p.idx]
    local what = step and E.DescribeStep and select(2, pcall(E.DescribeStep, E, step)) or nil
    if type(what) ~= "string" or what == "" then what = (L["step %d of %d"]):format(p.idx, p.count) end
    return Clean(what, 90), step
end

function DS.Objective(p)
    local what, step = DS.StepText(p)
    if not what then return nil end
    local lines = { (L["Their step: %s"]):format(what) }
    local q = p.questId > 0 and p.questId or (step and step.action == "COMPLETE" and Comms.QuestId(step.questId)) or nil
    local mine = q and DS.Objectives({ action = "COMPLETE", questId = q }) or {}
    for i, o in ipairs(p.objectives or {}) do
        local label = mine[i] and type(mine[i].label) == "string" and mine[i].label ~= "" and Clean(mine[i].label, 60)
            or (L["Objective %d"]):format(i)
        lines[#lines + 1] = (L["%s: %d / %d"]):format(label, o[1], o[2])
    end
    return table.concat(lines, "\n")
end

local function AllDone(objs)
    if #objs == 0 then return false end
    for _, o in ipairs(objs) do if o[1] < o[2] then return false end end
    return true
end

-- Kill and collect steps: a COMPLETE step whose quest has monster or item
-- objectives (any objective when the game doesn't say which kind).
function DS.KillOrCollect(step, mine)
    if type(step) ~= "table" or step.action ~= "COMPLETE" or not Comms.QuestId(step.questId) then return false end
    if #mine == 0 then return false end
    for _, o in ipairs(mine) do
        if o.kind == nil or o.kind == "monster" or o.kind == "item" then return true end
    end
    return false
end

-- Should we wait for this partner? We're on a kill or collect step of the
-- same guide and they're behind: on an earlier step, or on this one with
-- objectives left while ours are done.
function DS.ShouldWait(p, myStep, myIdx, myGuide, mine)
    if p.other or not myGuide or p.guideId ~= myGuide.id or not myIdx then return false end
    if not DS.KillOrCollect(myStep, mine) then return false end
    if p.idx < myIdx then return true end
    if p.idx == myIdx and AllDone(mine) and not AllDone(p.objectives or {}) then return true end
    return false
end

-- Can we offer "Go to their step"? Their guide is one we have, the step is
-- in it, and it isn't ours.
function DS.CanGo(p, myGuide, myIdx)
    if p.other or p.guideId == "" then return false end
    local g = E:GetGuide(p.guideId)
    if not g or p.idx < 1 or p.idx > #(g.steps or {}) then return false end
    if p.count ~= #g.steps then return false end
    return not (myGuide and myGuide.id == p.guideId and myIdx == p.idx)
end

-- The rows for the tracker and Today: { name, text, relation, tip, canGo },
-- sorted by name, and the "Wait for ..." hint (or nil).
function DS:Rows()
    if E:GetSetting("duoSyncShare") == "off" then return {}, nil end
    self:Prune()
    local step, idx, guide = E:GetActiveStep()
    local mine = DS.Objectives(step)
    local names = {}
    for name in pairs(self.partners) do names[#names + 1] = name end
    table.sort(names)
    local rows, waiting = {}, {}
    for _, name in ipairs(names) do
        local p = self.partners[name]
        local rel = DS.Relation(p, guide, idx)
        rows[#rows + 1] = { name = name, relation = rel, text = (L["%s: %s"]):format(name, rel),
            step = (DS.StepText(p)), tip = DS.Objective(p), canGo = DS.CanGo(p, guide, idx) }
        if DS.ShouldWait(p, step, idx, guide, mine) then waiting[#waiting + 1] = name end
    end
    local hint
    if #waiting == 1 then hint = (L["Wait for %s"]):format(waiting[1])
    elseif #waiting == 2 then hint = (L["Wait for %s"]):format((L["%s and %s"]):format(waiting[1], waiting[2]))
    elseif #waiting > 2 then hint = L["Wait for your group"] end
    return rows, hint
end

---------------------------------------------------------------------------
-- Go to their step (a click, out of combat)
---------------------------------------------------------------------------
function DS:GoTo(name)
    local p = self.partners[name]
    if not p then return false end
    if (InCombatLockdown and InCombatLockdown()) or Comms.Held() then
        AetherGuide.Out(L["Not in a fight. Try again after it."])
        return false
    end
    local _, idx, guide = E:GetActiveStep()
    if not DS.CanGo(p, guide, idx) then
        AetherGuide.Out(L["you don't have that guide, or the step isn't in it."])
        return false
    end
    if E:SelectGuide(p.guideId, p.idx) == false then return false end
    local g = E:GetGuide(p.guideId)
    AetherGuide.Out((L["went to step %d of %s."]):format(p.idx, g and g.title or p.guideId))
    return true
end

---------------------------------------------------------------------------
-- The Glass tracker: one line per partner, the wait hint
---------------------------------------------------------------------------
-- The tracker's own buttons for these lines, kept with the body's regions
-- (so its reset hides them) and reused draw after draw.
local function Take(G, body, n)
    body.duoPool = body.duoPool or {}
    local b = body.duoPool[n]
    if not b then
        b = G.Button(body)
        body.regions[#body.regions + 1] = b
        body.duoPool[n] = b
    end
    return b
end

-- Draws into the tracker's body from y; returns the y under it.
function DS.DrawTracker(G, body, y, width, record)
    local rows, hint = DS:Rows()
    if #rows == 0 then return y end
    record.group = {}
    y = y + 6
    local n = 0
    for _, row in ipairs(rows) do
        local goW = row.canGo and 104 or 0
        n = n + 1
        local line = Take(G, body, n)
        G.Style(line, row.text, nil, "plain", row.tip)
        line:EnableMouse(true)
        G.SetFont(line.label, 12, nil, true)
        line.label:SetTextColor(unpack(G.TONES.muted))
        line.label:ClearAllPoints()
        line.label:SetPoint("LEFT", line, "LEFT", 0, 0)
        line.label:SetPoint("RIGHT", line, "RIGHT", 0, 0)
        G.Place(line, body, 0, y, width - goW - (goW > 0 and 6 or 0), 20)
        if row.canGo then
            n = n + 1
            local go = Take(G, body, n)
            local name = row.name
            G.Style(go, L["Go to their step"], function() DS:GoTo(name) end, "button", (L["Go to %s's step"]):format(name))
            G.SetFont(go.label, 11, "bold")
            go.label:ClearAllPoints()
            go.label:SetPoint("LEFT", go, "LEFT", 8, 0)
            go.label:SetPoint("RIGHT", go, "RIGHT", -6, 0)
            G.Place(go, body, width - goW, y, goW, 20)
            G.FitLabel(go)
        end
        record.group[#record.group + 1] = { text = row.text, tip = row.tip, canGo = row.canGo }
        y = y + 22
    end
    if hint then
        y = G.Line(body, hint, 0, y + 2, width, 12, "caution", nil, true, 2)
        record.waitHint = hint
    end
    return y
end

-- The Today card ("Your group"): one line per partner and the step they're on;
-- "Go to <name>'s step" for at most two of them.
function DS:TodayCard(C)
    local rows, hint = self:Rows()
    if #rows == 0 or not (C and C.Card) then return nil end
    local lines, actions = {}, {}
    for _, row in ipairs(rows) do
        lines[#lines + 1] = { label = row.text, value = row.step }
        if row.canGo and #actions < 2 then
            local name = row.name
            actions[#actions + 1] = { label = (L["Go to %s's step"]):format(name), run = function() DS:GoTo(name) end }
        end
    end
    if hint then lines[#lines + 1] = { label = hint, tone = "muted" } end
    return C.Card(L["Your group"], lines, actions, nil, nil, "group-sync")
end

---------------------------------------------------------------------------
-- Hooks: when to send, the tracker, Today
---------------------------------------------------------------------------
E:RegisterCallback("STEP_CHANGED", function() DS:Schedule("s") end)
E:OnGameEvent("QUEST_LOG_UPDATE", "DuoSync", function()
    if next(DS.partners) or pending then DS:Schedule("s") end
end)
E:OnGameEvent("GROUP_ROSTER_UPDATE", "DuoSync", function()
    if not Comms:GroupChannel() then DS:Clear(); E:FireEvent("GROUP_STEPS_CHANGED"); return end
    if DS:Prune() then E:FireEvent("GROUP_STEPS_CHANGED") end
    DS:Schedule("h", true)
end)
E:OnGameEvent("PLAYER_ENTERING_WORLD", "DuoSync", function() DS:Schedule("h", true) end)
E:OnGameEvent("PLAYER_REGEN_ENABLED", "DuoSync", function() if pending then DS:Flush() end end)

local C = E.ConceptA
if C then
    C.GLASS_TRACKER_EXTRAS = C.GLASS_TRACKER_EXTRAS or {}
    C.GLASS_TRACKER_EXTRAS[#C.GLASS_TRACKER_EXTRAS + 1] = DS.DrawTracker
    if C.GlassToday then
        local base = C.GlassToday
        function C:GlassToday(g, i, step)
            local cards = base(self, g, i, step)
            local ok, card = pcall(DS.TodayCard, DS, self)
            if ok and card and type(cards) == "table" and #cards >= 5 then cards[#cards + 1] = card end
            return cards
        end
    end
    E:RegisterCallback("GROUP_STEPS_CHANGED", function()
        if C.frame and C.frame:IsShown() and C.tab == "home" and not (InCombatLockdown and InCombatLockdown()) and C.Render then
            pcall(C.Render, C)
        end
    end)
end
