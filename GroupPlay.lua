-- AetherGuide/GroupPlay.lua
-- 10.0 group play, built on DuoSync.lua (the "DY" step message), Party.lua
-- ("Level together", the "S" status) and ZoneShop.lua:
--   * 10-601 Group progress: on a kill or collect step you share with your
--     party, the tracker adds up everyone's counts ("Group: 6 of 8") and
--     says, from the quest data's objective type, whether each of you still
--     needs your own count.
--   * 10-602 Catch up: when a partner on your guide is two or more steps
--     ahead, a line says how many of the steps between are quick (pick-ups
--     and hand-ins close together, travel); a click puts a waypoint on their
--     step. Nothing moves your step.
--   * 10-603 Who needs what: with "Share my zone shopping list with my
--     group" on (off until you turn it on, and only while your step is
--     shared), each member's zone shopping list goes to the party as item
--     ids and counts, and one card merges them.
--   * 10-604 One message family: "DG" carries what "S" and "DY" carried, in
--     one message. Members heard sending "DG" understand it; while anyone in
--     the group has only sent the older messages, the older ones go out
--     instead (and both are always read). Before anyone has answered, both go.
--   * 10-605 /ag duo debug: the last messages of this family sent and heard
--     (this session only, a few of each).
-- Rules: only to and from party members, never in combat (held until the
-- fight ends), nothing saved about other players, nothing moves your step.
--
-- "DG" message: <extras>~<DY body>
--   extras = version^d^p^level^action^headline
--     d: "1" the DY body is for duo sync (the sender shares it), "0" no
--     p: "1" the sender has "Level together" on, "0" no
--   The DY body is DuoSync's own message, as DuoSync encodes it; newer
--   fields there pass through unchanged. Extra fields after the sixth are
--   ignored, so later versions can add to the end.
-- "DB" message (shopping): version^zone^item:count,item:count (count 0: unknown)
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E or not E.Comms or not E.Party or not E.DuoSync then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Comms, Party, DS = E.Comms, E.Party, E.DuoSync

local GP = {}
E.GroupPlay = GP

GP.VERSION = "1"
GP.KIND = "DG"
GP.SHOP_KIND = "DB"
GP.GAP = 2              -- seconds between two sends of ours
GP.REPLY_GAP = 10
GP.SHOP_MAX = 10        -- items in one shopping message
GP.SHOP_ROWS = 8        -- rows the card shows
GP.LOG_MAX = 8          -- debug lines kept for each way
GP.HUB = 3              -- map percent: pick-ups and hand-ins this close are one hub
GP.CATCH_MIN = 2        -- steps ahead before the catch-up line shows
GP.SHOP_EXPIRE = 15 * 60 -- forget a member's list not sent again this long
GP.FAMILY = { S = true, H = true, DY = true, DG = true, DB = true }

GP.newer = {}           -- [name] = true: sent us "DG"
GP.older = {}           -- [name] = true: sent only "S" or "DY"
GP.shop = {}            -- [name] = { zone, items = { { id, n } }, time }
GP.log = { sent = {}, heard = {} }

local function Now() return (GetTime and GetTime()) or os.time() end
local function Plain(v) return E.Plain(v) end
local function Fighting() return InCombatLockdown and Plain(InCombatLockdown()) == true end
local function StepsOn() return E:GetSetting("partySteps") ~= false end
local function ShopOn() return E:GetSetting("duoSyncShop") == true end

---------------------------------------------------------------------------
-- Settings: one group (Level together, step sharing, shopping)
---------------------------------------------------------------------------
E:RegisterSetting({
    key = "duoSyncShop", section = "party", default = false,
    label = L["Share my zone shopping list with my group"],
    tooltip = L["With your guide step shared, sends the items your zone shopping list needs to group members who use AetherGuide, and shows one list of who needs what. Only to your group, never in combat."],
    onChange = function(on)
        if on then GP:ScheduleShop(true) else GP.shop = {}; Comms:DropQueued({ [GP.SHOP_KIND] = true }) end
        E:FireEvent("GROUP_STEPS_CHANGED")
    end,
})

-- The three rows next to each other in the settings, in this order.
function GP.GroupSettings()
    local defs = E.settingDefs
    if type(defs) ~= "table" then return end
    local order, found, first = { "partySteps", "duoSyncShare", "duoSyncShop" }, {}, nil
    for i, def in ipairs(defs) do
        for _, key in ipairs(order) do
            if def.key == key then found[key] = def; first = first or i end
        end
    end
    if not (found.partySteps and found.duoSyncShare and found.duoSyncShop) then return end
    for i = #defs, 1, -1 do
        local k = defs[i].key
        if k == "partySteps" or k == "duoSyncShare" or k == "duoSyncShop" then table.remove(defs, i) end
    end
    for n, key in ipairs(order) do table.insert(defs, first + n - 1, found[key]) end
    E.settingIndexDirty = true
end
GP.GroupSettings()

---------------------------------------------------------------------------
-- Debug log (10-605): session only, a few lines each way
---------------------------------------------------------------------------
local function Note(list, kind, who, payload)
    local text = tostring(payload or ""):gsub("[%c|]", " ")
    if #text > 60 then text = text:sub(1, 60):gsub("[\192-\255][\128-\191]*$", "") .. "..." end
    list[#list + 1] = { time = Now(), kind = kind, who = who, text = text }
    while #list > GP.LOG_MAX do table.remove(list, 1) end
end

local baseSend = Comms.Send
function Comms:Send(kind, payload, channel, target, replaceKey)
    local ok = baseSend(self, kind, payload, channel, target, replaceKey)
    if ok and GP.FAMILY[kind] then Note(GP.log.sent, kind, channel, payload) end
    return ok
end

---------------------------------------------------------------------------
-- Who understands what (10-604)
---------------------------------------------------------------------------
-- "new": everyone heard understands DG; "old": someone sent only the older
-- messages; "unknown": no one heard yet (both go).
function GP:Mode()
    local any = false
    for name in pairs(self.older) do
        if Party:InGroup(name) then return "old" end
    end
    for name in pairs(self.newer) do
        if Party:InGroup(name) then any = true; break end
    end
    return any and "new" or "unknown"
end

function GP:Prune()
    for _, t in ipairs({ self.newer, self.older, self.shop }) do
        for name in pairs(t) do if not Party:InGroup(name) then t[name] = nil end end
    end
    local now = Now()
    for name, s in pairs(self.shop) do
        if now - (s.time or 0) > GP.SHOP_EXPIRE then self.shop[name] = nil end
    end
end

function GP:Clear()
    self.newer, self.older, self.shop = {}, {}, {}
end

---------------------------------------------------------------------------
-- The DG message (pure)
---------------------------------------------------------------------------
local function Clean(s, max)
    s = tostring(s or ""):gsub("[%c|%^~]", " ")
    if max and #s > max then s = s:sub(1, max):gsub("[\192-\255][\128-\191]*$", "") end
    return s
end

-- extras = { duo, party, level, action, headline }; dy: DuoSync's body.
function GP.Encode(extras, dy)
    if type(dy) ~= "string" or dy == "" or dy:find("~", 1, true) then return nil end
    local head = table.concat({ GP.VERSION, extras.duo and "1" or "0", extras.party and "1" or "0",
        tostring(math.max(0, math.min(999, math.floor(tonumber(extras.level) or 0)))),
        Clean(extras.action, 12):gsub("[^%u_]", ""), "" }, "^")
    local room = Comms.MAX_LEN - #GP.KIND - 1 - #head - 1 - #dy
    if room < 0 then return nil end
    return head .. Clean(extras.headline, math.min(60, room)) .. "~" .. dy
end

-- The extras and the DY body, or nil and why. Pure.
function GP.Decode(payload)
    if type(payload) ~= "string" or payload == "" or #payload > Comms.MAX_LEN then return nil, "bad" end
    local head, dy = payload:match("^([^~]*)~([^~]*)$")
    if not head or dy == "" then return nil, "bad" end
    local f = {}
    for field in (head .. "^"):gmatch("([^%^]*)%^") do f[#f + 1] = field end
    if not (f[1] and f[1]:match("^%d+$")) then return nil, "bad" end
    if #f < 6 then return nil, f[1] ~= GP.VERSION and "version" or "bad" end
    if (f[2] ~= "0" and f[2] ~= "1") or (f[3] ~= "0" and f[3] ~= "1") then return nil, "bad" end
    if not f[4]:match("^%d+$") or #f[4] > 3 or not f[5]:match("^[%u_]*$") or #f[5] > 12 then return nil, "bad" end
    if #f[6] > 60 or f[6]:find("[%c|]") then return nil, "bad" end
    return { duo = f[2] == "1", party = f[3] == "1", level = tonumber(f[4]), action = f[5], headline = f[6] }, dy
end

---------------------------------------------------------------------------
-- Sending DG
---------------------------------------------------------------------------
local lastSent, lastBody, lastReply, pending, pendingFlag, timerOn = -1000, nil, -1000, false, nil, false

function GP:Extras()
    local step, idx, guide = E:GetActiveStep()
    local level = UnitLevel and tonumber(Plain(UnitLevel("player"))) or 0
    local headline = ""
    if step then
        headline = E:QuestTitle(step.questId) or step.title or ""
        if headline == "" and E.GetStepNote then
            local ok, note = pcall(E.GetStepNote, E, step, guide, idx)
            headline = ok and type(note) == "string" and note or ""
        end
    end
    -- 11.0: only what was turned on this session goes in (SharingConsent.lua).
    local SC = E.SharingConsent
    local duo = DS:Sharing() and (not SC or SC:Chosen("duoSync")) and true or false
    local party = StepsOn() and (not SC or SC:Chosen("partySteps")) and true or false
    return { duo = duo, party = party, level = level or 0,
        action = guide and (step and step.action or "DONE") or "", headline = headline }
end

function GP:Body(flag)
    local extras = self:Extras()
    if not extras.duo and not extras.party then return nil end
    local state = DS:State(flag)
    if not extras.duo then state.objectives = {} end
    return GP.Encode(extras, DS.Encode(state))
end

function GP:Flush()
    if not pending then return false end
    local channel = Comms:GroupChannel()
    if not channel or not DS.CHANNELS[channel] then pending = false; return false end
    if Comms.Held() then return false end
    local now = Now()
    if now - lastSent < GP.GAP then
        if not timerOn and C_Timer and C_Timer.After then
            timerOn = true
            C_Timer.After(GP.GAP - (now - lastSent) + 0.05, E:Guard("group play", function() timerOn = false; GP:Flush() end))
        end
        return false
    end
    local flag = pendingFlag or "s"
    pending, pendingFlag = false, nil
    local body = self:Body(flag)
    if not body or (flag == "s" and body == lastBody) then return false end
    -- Remembered only once it went out: a refused send is tried again.
    if not Comms:Send(GP.KIND, body, channel, nil, "groupPlay") then return false end
    lastSent, lastBody = now, body
    return true
end

function GP:Schedule(flag, force)
    if not (StepsOn() or DS:Sharing()) or not Comms:GroupChannel() then return false end
    pending = true
    if flag == "h" then pendingFlag = "h" end
    if force then lastBody = nil end
    return self:Flush()
end

-- The older senders, kept for members who only understand them.
local baseDSSchedule, baseSendStatus, baseHello = DS.Schedule, Party.SendStatus, Party.Hello
function DS:Schedule(flag, force)
    local mode, r = GP:Mode(), false
    if mode ~= "new" then r = baseDSSchedule(self, flag, force) end
    if mode ~= "old" then r = GP:Schedule(flag, force) or r end
    return r
end
function Party:SendStatus()
    local mode, r = GP:Mode(), false
    if mode ~= "new" then r = baseSendStatus(self) end
    if mode ~= "old" then r = GP:Schedule("s") or r end
    return r
end
function Party:Hello()
    -- "H" always goes: members with an older version answer it with "S", so
    -- we learn they need the older messages.
    if GP:Mode() ~= "old" then GP:Schedule("h", true) end
    baseHello(self)
end

---------------------------------------------------------------------------
-- Hearing
---------------------------------------------------------------------------
function GP:Heard(payload, sender, channel)
    if not DS.CHANNELS[channel or ""] or type(sender) ~= "string" or not Party:InGroup(sender) then return false end
    self.newer[sender], self.older[sender] = true, nil
    local extras, dy = GP.Decode(payload)
    if not extras then return false end
    if extras.duo then DS:Heard(dy, sender, channel) else self.shop[sender] = nil end
    local state = DS.Decode(dy)
    if extras.party and StepsOn() and state then
        if state.guideId == "" then
            Party.members[sender] = nil
        else
            Party.members[sender] = Party.ParseStatus({ "1", state.guideId, tostring(state.idx), tostring(state.count),
                extras.action, tostring(state.questId), tostring(extras.level), extras.headline }, Now())
            Party:CheckShare()
            E:FireEvent("PARTY_STATUS", sender, Party.members[sender])
        end
    elseif not extras.party then
        Party.members[sender] = nil
    end
    if dy:match("^%d+%^h%^") and Now() - lastReply >= GP.REPLY_GAP then
        lastReply = Now()
        self:Schedule("s", true)
        self:ScheduleShop(true)
    end
    E:FireEvent("GROUP_STEPS_CHANGED")
    return true
end
Comms:Register(GP.KIND, function(payload, sender, channel) GP:Heard(payload, sender, channel) end)

-- Every message of the family is noted for /ag duo debug; S and DY from
-- someone who never sent DG mark them as needing the older messages.
local baseReceive = Comms.Receive
function Comms:Receive(prefix, text, channel, sender)
    local p, t, c, s = Plain(prefix), Plain(text), Plain(channel), Plain(sender)
    if p == Comms.PREFIX and type(t) == "string" and type(s) == "string" and s ~= "" and not Comms:IsMe(s) then
        local kind, payload = t:match("^(%w+):(.*)$")
        if kind and GP.FAMILY[kind] then
            local name = Comms.ShortName(s)
            Note(GP.log.heard, kind, name, payload)
            if (kind == "S" or kind == "DY") and DS.CHANNELS[c or ""] and not GP.newer[name] and not GP.older[name]
                and Party:InGroup(name) then
                GP.older[name] = true
                -- They may have missed what went out only as DG.
                baseSendStatus(Party)
                baseDSSchedule(DS, "s", true)
            end
        end
    end
    return baseReceive(self, prefix, text, channel, sender)
end

---------------------------------------------------------------------------
-- 10-601 Group progress (pure but for the words)
---------------------------------------------------------------------------
-- mine = DS.Objectives(step); partners = { [name] = DS partner }. The
-- partners on the same quest with the same number of objectives count.
-- Returns nil, or { names = { sorted }, rows = { { have, need, label, kind } } }.
function GP.GroupProgress(questId, mine, partners)
    questId = tonumber(questId)
    if not questId or type(mine) ~= "table" or #mine == 0 then return nil end
    local names = {}
    for name, p in pairs(partners or {}) do
        if not p.other and p.questId == questId and type(p.objectives) == "table" and #p.objectives == #mine then
            names[#names + 1] = name
        end
    end
    if #names == 0 then return nil end
    table.sort(names)
    local rows = {}
    for i, o in ipairs(mine) do
        -- DY carries counts by position, not stable objective identifiers.
        -- Keep personal progress authoritative and qualify ambiguous matches.
        local r={have=math.min(o[1],o[2]),need=o[2],label=o.label,kind=o.kind,others={}}
        for _,name in ipairs(names) do
            local pair=partners[name].objectives[i]
            r.others[#r.others+1]={name=name,have=math.min(pair[1],pair[2]),need=pair[2]}
        end
        rows[#rows+1]=r
    end
    return { names = names, rows = rows }
end

-- What the quest data says about an objective: "kill", "item" or nil. Only
-- from the loaded quest facts (never loaded for this), with the game's own
-- objective type agreeing.
function GP.DataKind(questId, objective)
    local QM, QS = E.QuestMastery, E.QuestState
    local f = QM and QM.Facts and QM.Facts(questId)
    if type(f) ~= "table" or not (QS and QS.LogKind) then return nil end
    local kind = QS.LogKind({ kind = objective and objective.kind }, f)
    if kind == "kill" and f.k then return "kill" end
    if kind == "item" and f.i then return "item" end
    if objective and objective.kind == nil then
        if f.k and not f.i and not f.c then return "kill" end
        if f.i and not f.k and not f.c then return "item" end
    end
    return nil
end

GP.KIND_NOTE = {
    kill = L["Kills: a party kill near you usually counts for each of you, but each of you needs your own count."],
    item = L["Items: drops are per player, so each of you needs your own."],
}

-- Separate counts for a shared quest. A position is not proof of matching goals.
function GP:ProgressLines()
    if E:GetSetting("duoSyncShare") == "off" then return nil end
    local step = E:GetActiveStep()
    local mine = DS.Objectives(step)
    if not DS.KillOrCollect(step, mine) then return nil end
    local q = Comms.QuestId(step.questId)
    local prog = GP.GroupProgress(q, mine, DS.partners)
    if not prog then return nil end
    local lines, notes, seen = {}, {}, {}
    for i, r in ipairs(prog.rows) do
        local label = type(r.label) == "string" and r.label ~= "" and Clean(r.label, 40) or nil
        local text=(#prog.rows>1 and label) and (L["You %d/%d (%s)"]):format(r.have,r.need,label)
            or (L["You %d/%d"]):format(r.have,r.need)
        for n,peer in ipairs(r.others) do
            if n>2 then text=text.."  +"..(#r.others-2);break end
            local who=Clean(peer.name,24)
            if #prog.rows>1 or peer.need~=r.need then
                text=text.."  /  "..who.." #"..i.." "..peer.have.."/"..peer.need.." ?"
            else text=text.."  /  "..who.." "..peer.have.."/"..peer.need end
        end
        lines[#lines+1]=text
    end
    for _, o in ipairs(mine) do
        local kind = GP.DataKind(q, o)
        if kind and not seen[kind] then seen[kind] = true; notes[#notes + 1] = GP.KIND_NOTE[kind] end
    end
    return lines, notes, prog
end

---------------------------------------------------------------------------
-- 10-602 Catch up (pure on the steps)
---------------------------------------------------------------------------
GP.TRAVEL = { TRAVEL = true, FLY = true, HEARTH = true }

local function Near(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    if not a.zoneMapId or a.zoneMapId ~= b.zoneMapId then return false end
    local ax, ay, bx, by = tonumber(a.x), tonumber(a.y), tonumber(b.x), tonumber(b.y)
    if not (ax and ay and bx and by) then return false end
    return math.abs(ax - bx) <= GP.HUB and math.abs(ay - by) <= GP.HUB
end

local function Hub(s) return type(s) == "table" and (s.action == "ACCEPT" or s.action == "TURNIN") end

-- The steps from..to-1: { quick = n (pick-ups and hand-ins next to another
-- in the same hub), travel = n, todo = n, total = n }.
function GP.CatchUp(steps, from, to)
    local out = { quick = 0, travel = 0, todo = 0, total = 0 }
    if type(steps) ~= "table" then return out end
    for i = from, to - 1 do
        local s = steps[i]
        if type(s) == "table" then
            out.total = out.total + 1
            if GP.TRAVEL[s.action] then
                out.travel = out.travel + 1
            elseif Hub(s) and ((Hub(steps[i - 1]) and Near(s, steps[i - 1])) or (Hub(steps[i + 1]) and Near(s, steps[i + 1]))) then
                out.quick = out.quick + 1
            else
                out.todo = out.todo + 1
            end
        end
    end
    return out
end

-- The nearest partner ahead on our guide (at least GP.CATCH_MIN steps):
-- { name, idx, counts, text, tip } or nil.
function GP:CatchUpTip()
    if E:GetSetting("duoSyncShare") == "off" then return nil end
    local _, idx, guide = E:GetActiveStep()
    if not (guide and idx and type(guide.steps) == "table") then return nil end
    local bestName, bestIdx
    local names = {}
    for name in pairs(DS.partners) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        local p = DS.partners[name]
        if not p.other and p.guideId == guide.id and p.count == #guide.steps and p.idx - idx >= GP.CATCH_MIN
            and (not bestIdx or p.idx < bestIdx) then
            bestName, bestIdx = name, p.idx
        end
    end
    if not bestName then return nil end
    local c = GP.CatchUp(guide.steps, idx, bestIdx)
    local quick = c.quick + c.travel
    local text = quick > 0 and (L["Catch up with %s: %d steps, %d quick"]):format(bestName, c.total, quick)
        or (L["Catch up with %s: %d steps"]):format(bestName, c.total)
    local tip = (L["Quick: %d pick-ups and hand-ins close together, %d travel steps. To do: %d."]):format(c.quick, c.travel, c.todo)
        .. "\n" .. L["Click for a waypoint to their step. Your step doesn't move."]
    return { name = bestName, idx = bestIdx, counts = c, text = text, tip = tip }
end

function GP:WaypointTo(name)
    local p = DS.partners[name]
    local _, _, guide = E:GetActiveStep()
    local step = p and guide and p.guideId == guide.id and guide.steps[p.idx]
    if not step then return false end
    E:SetWaypoint(step, true)
    E.Out((L["Waypoint set to %s's step."]):format(name))
    return true
end

---------------------------------------------------------------------------
-- 10-603 Who needs what
---------------------------------------------------------------------------
-- Our zone list as { zone, items = { { id, n } } } (n 0: count unknown).
function GP.MyShop()
    local ZS, BL = E.ZoneShop, E.BuyList
    local card = ZS and ZS.card
    if not (card and type(card.list) == "table" and BL) then return nil end
    local items = {}
    for _, kind in ipairs({ "vendor", "auction" }) do
        for _, r in ipairs(card.list[kind] or {}) do
            if #items >= GP.SHOP_MAX then break end
            local id = Comms.QuestId(r.item)
            if id then
                local n = (not r.unknown) and BL.ToBuy(r) or 0
                if n ~= 0 or r.unknown then items[#items + 1] = { id, math.max(0, math.min(999, n or 0)) } end
            end
        end
    end
    return { zone = tonumber(card.zone) or 0, items = items }
end

function GP.EncodeShop(shop)
    local parts = {}
    for i, it in ipairs(shop and shop.items or {}) do
        if i > GP.SHOP_MAX then break end
        parts[#parts + 1] = ("%d:%d"):format(it[1], it[2])
    end
    return table.concat({ GP.VERSION, tostring(math.floor(tonumber(shop and shop.zone) or 0)), table.concat(parts, ",") }, "^")
end

function GP.DecodeShop(payload)
    if type(payload) ~= "string" or #payload > Comms.MAX_LEN then return nil end
    local v, zone, list = payload:match("^(%d+)%^(%d+)%^([%d:,]*)$")
    if v ~= GP.VERSION or #zone > 7 then return nil end
    local items = {}
    if list ~= "" then
        for pair in (list .. ","):gmatch("([^,]*),") do
            local id, n = pair:match("^(%d+):(%d+)$")
            id, n = Comms.QuestId(id), tonumber(n)
            if not id or not n or n > 999 or #items >= GP.SHOP_MAX then return nil end
            items[#items + 1] = { id, n }
        end
    end
    return { zone = tonumber(zone), items = items }
end

local shopLast, shopPending = nil, false
function GP:ScheduleShop(force)
    if not ShopOn() or not DS:Sharing() then return false end
    local channel = Comms:GroupChannel()
    if not channel or not DS.CHANNELS[channel] then return false end
    -- Only members who understand it: someone has sent DG.
    local any = false
    for name in pairs(self.newer) do if Party:InGroup(name) then any = true; break end end
    if not any then return false end
    if Comms.Held() then shopPending = true; return false end
    shopPending = false
    local body = GP.EncodeShop(GP.MyShop() or { zone = 0, items = {} })
    if not force and body == shopLast then return false end
    shopLast = body
    return Comms:Send(GP.SHOP_KIND, body, channel, nil, "groupShop") and true or false
end

Comms:Register(GP.SHOP_KIND, function(payload, sender, channel)
    if not DS.CHANNELS[channel or ""] or not Party:InGroup(sender) then return end
    local shop = GP.DecodeShop(payload)
    if not shop then return end
    if #shop.items == 0 then GP.shop[sender] = nil else shop.time = Now(); GP.shop[sender] = shop end
    E:FireEvent("GROUP_STEPS_CHANGED")
end, function() return ShopOn() end)

local function ItemName(id)
    local QM = E.QuestMastery
    if QM and QM.ItemName then return QM.ItemName(id) end
    local name = GetItemInfo and Plain((GetItemInfo(id)))
    return type(name) == "string" and name or (L["item %d"]):format(id)
end

-- Merged rows for one zone: mine = { zone, items } or nil; others =
-- { [name] = { zone, items } }. Returns nil (no partner's list for the zone)
-- or { zone, rows = { { id, who = { { name, n } } } } }, rows with the most
-- people first. Pure.
function GP.WhoNeeds(mine, others, me)
    local zone = mine and #mine.items > 0 and mine.zone or nil
    local names = {}
    for name in pairs(others or {}) do names[#names + 1] = name end
    table.sort(names)
    if not zone then
        for _, name in ipairs(names) do if #others[name].items > 0 then zone = others[name].zone; break end end
    end
    if not zone then return nil end
    local byId, rows, anyOther = {}, {}, false
    local function add(who, it)
        local row = byId[it[1]]
        if not row then row = { id = it[1], who = {} }; byId[it[1]] = row; rows[#rows + 1] = row end
        row.who[#row.who + 1] = { who, it[2] }
    end
    if mine and mine.zone == zone then for _, it in ipairs(mine.items) do add(me, it) end end
    for _, name in ipairs(names) do
        local s = others[name]
        if s.zone == zone then
            for _, it in ipairs(s.items) do add(name, it); anyOther = true end
        end
    end
    if not anyOther then return nil end
    table.sort(rows, function(a, b)
        if #a.who ~= #b.who then return #a.who > #b.who end
        return a.id < b.id
    end)
    return { zone = zone, rows = rows }
end

function GP:ShopView()
    if not ShopOn() then return nil end
    self:Prune()
    local merged = GP.WhoNeeds(GP.MyShop(), self.shop, L["You"])
    if not merged then return nil end
    local ZS = E.ZoneShop
    local lines = {}
    for i, row in ipairs(merged.rows) do
        if i > GP.SHOP_ROWS then break end
        local who = {}
        for _, w in ipairs(row.who) do
            who[#who + 1] = w[2] > 0 and (L["%s %d"]):format(w[1], w[2]) or (L["%s (some)"]):format(w[1])
        end
        lines[#lines + 1] = { label = ItemName(row.id), value = table.concat(who, ", ") }
    end
    local more = #merged.rows - #lines
    local name = ZS and ZS.ZoneName and ZS.ZoneName(merged.zone) or tostring(merged.zone)
    return { title = (L["Who needs what: %s"]):format(name), lines = lines, more = more, count = #merged.rows }
end

---------------------------------------------------------------------------
-- The tracker, the classic note line, Today
---------------------------------------------------------------------------
function GP.DrawTracker(G, body, y, width, record)
    if Fighting() then return y end
    local lines, notes = GP:ProgressLines()
    if lines then
        record.groupProgress = {}
        y = y + 4
        for _, text in ipairs(lines) do
            y = G.Line(body, text, 0, y, width, 12, "white", "bold", true, 2)
            record.groupProgress[#record.groupProgress + 1] = text
        end
        for _, text in ipairs(notes) do
            y = G.Line(body, text, 0, y, width, 11, "muted", nil, true, 2)
            record.groupProgress[#record.groupProgress + 1] = text
        end
    end
    local tip = GP:CatchUpTip()
    if tip then
        local b = G.Take(body, "button")
        local name = tip.name
        G.Style(b, tip.text, function() GP:WaypointTo(name) end, "button", tip.tip)
        G.SetFont(b.label, 11, "bold")
        b.label:ClearAllPoints()
        b.label:SetPoint("LEFT", b, "LEFT", 8, 0)
        b.label:SetPoint("RIGHT", b, "RIGHT", -6, 0)
        G.Place(b, body, 0, y + 4, width, 20)
        G.FitLabel(b)
        record.catchUp = tip.text
        y = y + 26
    end
    local shop = GP:ShopView()
    if shop then
        local b = G.Take(body, "button")
        local tipLines = {}
        for _, l in ipairs(shop.lines) do tipLines[#tipLines + 1] = l.label .. ": " .. l.value end
        if shop.more > 0 then tipLines[#tipLines + 1] = (L["and %d more"]):format(shop.more) end
        local text = (L["%s: %d items"]):format(shop.title, shop.count)
        G.Style(b, text, nil, "plain", table.concat(tipLines, "\n"))
        b:EnableMouse(true)
        G.SetFont(b.label, 12, nil, true)
        b.label:ClearAllPoints()
        b.label:SetPoint("LEFT", b, "LEFT", 0, 0)
        b.label:SetPoint("RIGHT", b, "RIGHT", 0, 0)
        G.Place(b, body, 0, y + 2, width, 20)
        record.whoNeeds = text
        y = y + 24
    end
    return y
end

function GP:NoteLine()
    local C = E.ConceptA
    if C and C.GlassTrackerActive and C:GlassTrackerActive() then return nil end
    if Fighting() then return nil end
    local out = {}
    local lines, notes = self:ProgressLines()
    for _, l in ipairs(lines or {}) do out[#out + 1] = l end
    for _, l in ipairs(notes or {}) do out[#out + 1] = l end
    local tip = self:CatchUpTip()
    if tip then out[#out + 1] = tip.text end
    if #out == 0 then return nil end
    return table.concat(out, "\n")
end
E:RegisterNoteLine("groupPlay", function() return GP:NoteLine() end, 81)

function GP:TodayCard(C)
    local shop = self:ShopView()
    if not shop or not (C and C.Card) then return nil end
    local lines = {}
    for _, l in ipairs(shop.lines) do lines[#lines + 1] = { label = l.label, value = l.value } end
    if shop.more > 0 then lines[#lines + 1] = { label = (L["and %d more"]):format(shop.more), tone = "muted" } end
    return C.Card(shop.title, lines, {}, nil, nil, "group-shop")
end

---------------------------------------------------------------------------
-- /ag duo
---------------------------------------------------------------------------
local function Ago(t) return math.max(0, math.floor(Now() - t)) end

function GP:DebugLines()
    local out = { (L["Group sync: messages for %s"]):format(({ new = L["new versions"], old = L["older versions"], unknown = L["no answer yet"] })[self:Mode()]) }
    for _, way in ipairs({ { "sent", L["Sent: none"], L["Sent %s to %s, %ds ago: %s"] },
        { "heard", L["Heard: none"], L["Heard %s from %s, %ds ago: %s"] } }) do
        local list = self.log[way[1]]
        if #list == 0 then out[#out + 1] = way[2] end
        for i = #list, 1, -1 do
            local m = list[i]
            out[#out + 1] = (way[3]):format(m.kind, tostring(m.who), Ago(m.time), m.text)
        end
    end
    return out
end

function GP.Slash(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    if word == "debug" then
        for _, line in ipairs(GP:DebugLines()) do E.Out(line) end
        return
    end
    if word == "shop" then
        local shop = GP:ShopView()
        if not ShopOn() then E.Out(L["Group shopping is off. Turn on \"Share my zone shopping list with my group\" in the settings."]); return end
        if not shop then E.Out(L["No one in your group has shared a shopping list for your zone yet."]); return end
        E.Out(shop.title)
        for _, l in ipairs(shop.lines) do E.Out("  " .. l.label .. ": " .. l.value) end
        if shop.more > 0 then E.Out("  " .. (L["and %d more"]):format(shop.more)) end
        return
    end
    if not Comms:GroupChannel() then E.Out(L["you're not in a group."]); return end
    if word == "catchup" then
        local tip = GP:CatchUpTip()
        if not tip then E.Out(L["No one in your group is two or more steps ahead of you on this guide."]); return end
        E.Out(tip.text)
        GP:WaypointTo(tip.name)
        return
    end
    local rows = DS:Rows()
    if #rows == 0 then E.Out(L["no one else in your group is using AetherGuide yet (or they haven't answered)."]) end
    for _, row in ipairs(rows) do E.Out(row.text) end
    for _, l in ipairs((GP:ProgressLines()) or {}) do E.Out(l) end
    local tip = GP:CatchUpTip()
    if tip then E.Out(tip.text) end
end
E:RegisterSlash("duo", GP.Slash, L["your group's steps; catchup sets a waypoint to the step ahead, shop shows who needs what, debug the last messages"])

---------------------------------------------------------------------------
-- Hooks
---------------------------------------------------------------------------
E:RegisterCallback("ZONE_SHOP_CHANGED", function() GP:ScheduleShop(false) end)
E:OnGameEvent("GROUP_ROSTER_UPDATE", "GroupPlay", function()
    if not Comms:GroupChannel() then GP:Clear() else GP:Prune() end
end)
E:OnGameEvent("PLAYER_REGEN_ENABLED", "GroupPlay", function()
    if pending then GP:Flush() end
    if shopPending then GP:ScheduleShop(true) end
end)

local C = E.ConceptA
if C then
    C.GLASS_TRACKER_EXTRAS = C.GLASS_TRACKER_EXTRAS or {}
    C.GLASS_TRACKER_EXTRAS[#C.GLASS_TRACKER_EXTRAS + 1] = GP.DrawTracker
    if C.GlassToday then
        local base = C.GlassToday
        function C:GlassToday(g, i, step)
            local cards = base(self, g, i, step)
            local ok, card = pcall(GP.TodayCard, GP, self)
            if ok and card and type(cards) == "table" and #cards >= 5 then cards[#cards + 1] = card end
            return cards
        end
    end
end

-- For tests: forget the send state.
function GP:Reset()
    self:Clear()
    self.log = { sent = {}, heard = {} }
    lastSent, lastBody, lastReply, pending, pendingFlag, timerOn = -1000, nil, -1000, false, nil, false
    shopLast, shopPending = nil, false
end
