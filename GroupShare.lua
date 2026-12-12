-- AetherGuide/GroupShare.lua
-- 9.0 cooperative tools and privacy (9251-9259), over GroupAdventure.lua's
-- channel (proto 2: every message has an id, and a repeated id is refused).
-- Everything here is something the player types: nothing is sent by itself,
-- nothing is sent while "Share adventure plans with your group" is off, no
-- chat is ever read or sent, and nothing that arrives changes your guide or
-- your picks until you accept it.
--   * Snapshot with picked fields (9251): /ag groupsync snapshot shows every
--     field you could share, which ones you picked and exactly what would
--     go out (names, realm and guild taken out as a bug report does).
--     snapshot pick|drop <field> chooses; snapshot send sends only what the
--     last preview showed (if it changed since, you see it again first).
--   * Objective offers (9252): /ag groupsync offer <quest> offers your group
--     a quest to share as an objective. An offer that arrives waits for
--     /ag groupsync offer accept and expires after GSH.OFFER_TTL.
--   * Availability (9256): /ag groupsync available <minutes> [activities]
--     says how long you can play and what you'd like to do; the checklist
--     shows what each member said, and "hasn't said" for the rest.
--   * Role cards (9257): /ag groupsync role tank|healer|damage, the roles
--     you pick. Others are shown only with the roles they picked: never
--     guessed from their class or talents.
--   * Completion confirmations (9258): /ag groupsync done <quest> tells the
--     group you finished it. Confirmations are kept apart from the progress
--     their shared quests show.
--   * Revoke (9259): /ag groupsync revoke stops all group sharing, takes
--     back messages still waiting to go out, asks the group to forget what
--     you sent, and clears what you were sent. What already reached others
--     can't be called back from their screens; it says so.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E or not E.GroupAdventure or not E.GroupPlans then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local GA, GP, Comms = E.GroupAdventure, E.GroupPlans, E.Comms

local GSH = {}
E.GroupShare = GSH

GSH.OFFER_TTL = 10 * 60     -- an objective offer waits this long
GSH.MAX_OFFERS = 8
GSH.MAX_VALUE = 80
GSH.MAX_MINUTES = 600
GSH.MAX_ACKS = 16

local function Say(text) E:Print(text) end
local function Out(text) AetherGuide.Out("  " .. text) end
local Now = GA.Now
local Clean = GA.Clean
local function Title(q) return E:QuestTitle(q) or (L["quest %d"]):format(tonumber(q) or 0) end
local function Plain(v) return E.Plain(v) end

-- What you share now, this session only (availability, roles, confirmations).
GSH.mine = { acks = {} }
GSH.offers = {}       -- objective offers waiting for you: { sender, q, at, expires }

---------------------------------------------------------------------------
-- 9251 Party sharing field selector
---------------------------------------------------------------------------
local function Zone()
    local z = GetRealZoneText and Plain(GetRealZoneText())
    if type(z) == "string" and z ~= "" then return z end
    if C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo then
        local m = Plain(C_Map.GetBestMapForUnit("player"))
        local info = m and C_Map.GetMapInfo(m)
        return type(info) == "table" and Plain(info.name) or nil
    end
end

GSH.FIELDS = {
    { key = "level", label = L["Your level"], value = function()
        local n = tonumber(UnitLevel and Plain(UnitLevel("player")))
        return n and n > 0 and tostring(n) or nil
    end },
    { key = "class", label = L["Your class"], value = function() return UnitClass and Plain((UnitClass("player"))) or nil end },
    { key = "zone", label = L["The zone you're in"], value = Zone },
    { key = "route", label = L["The route and step you're on"], value = function()
        local _, idx, guide = E:GetActiveStep()
        if not guide then return nil end
        return (L["%s (step %d of %d)"]):format(tostring(guide.title or guide.id), tonumber(idx) or 0, #(guide.steps or {}))
    end },
    { key = "quests", label = L["The quests you picked to share"], value = function()
        local list = GP.Store().quests
        if #list == 0 then return nil end
        local ids = {}
        for _, q in ipairs(list) do ids[#ids + 1] = tostring(q) end
        return table.concat(ids, " ")
    end },
}
local FIELD = {}
for _, f in ipairs(GSH.FIELDS) do FIELD[f.key] = f end

-- The fields you picked: { [key] = true }, saved with your other group picks.
function GSH.Picked()
    local s = GP.Store()
    if type(s.fields) ~= "table" then s.fields = {} end
    for k in pairs(s.fields) do if not FIELD[k] then s.fields[k] = nil end end
    return s.fields
end

-- A value as it may go out: the bug report's redaction (your name, realm
-- and guild taken out), no codes or separators, cut to GSH.MAX_VALUE.
function GSH.Safe(v)
    if v == nil then return nil end
    local text = tostring(v)
    local R = E.Resilience
    if R and R.Redact then text = (R.Redact(text)) end
    text = Clean(text, GSH.MAX_VALUE)
    return text ~= "" and text or nil
end

-- { { key, label, picked, value } } for every field; value is what would
-- go out (nil when there's nothing to send). picked: { [key] = true }.
function GSH.Preview(picked)
    local rows = {}
    for _, f in ipairs(GSH.FIELDS) do
        local ok, v = pcall(f.value)
        rows[#rows + 1] = { key = f.key, label = f.label, picked = picked[f.key] == true, value = ok and GSH.Safe(v) or nil }
    end
    return rows
end

-- The message body from preview rows: only picked fields with a value. Pure.
function GSH.Encode(rows)
    local parts = {}
    for _, r in ipairs(rows) do
        if r.picked and r.value then parts[#parts + 1] = r.key .. ":" .. r.value end
    end
    local body = table.concat(parts, "~")
    if #body > GA.MAX_BODY.P then return nil end
    return body
end

-- { [key] = value } or nil when anything is malformed. Pure.
function GSH.Decode(body)
    local out = {}
    if type(body) ~= "string" or body == "" or #body > GA.MAX_BODY.P then return nil end
    for part in (body .. "~"):gmatch("([^~]*)~") do
        local k, v = part:match("^(%l+):(.+)$")
        if not k or not FIELD[k] or out[k] or #v > GSH.MAX_VALUE or v:find("[%c|%^~]") then return nil end
        if k == "level" and not (tonumber(v) and v:match("^%d+$") and tonumber(v) >= 1 and tonumber(v) <= 999) then return nil end
        if k == "quests" then
            local n = 0
            for q in v:gmatch("%S+") do
                n = n + 1
                if not Comms.QuestId(q) or n > GP.MAX_QUESTS then return nil end
            end
        end
        out[k] = v
    end
    return out
end

GSH.previewed = nil   -- the body the last preview showed

function GSH:ShowPreview()
    local rows = GSH.Preview(GSH.Picked())
    Say(L["What a snapshot would share (only the picked fields go):"])
    for _, r in ipairs(rows) do
        local mark = r.picked and "[x]" or "[ ]"
        local v = r.picked and (r.value or L["nothing to send"]) or L["not shared"]
        Out(("%s %s (%s): %s"):format(mark, r.label, r.key, v))
    end
    local body = GSH.Encode(rows)
    GSH.previewed = body
    if not body or body == "" then
        Out(L["Nothing is picked. /ag groupsync snapshot pick <field> adds one."])
    else
        Out(L["Nothing goes out until you type /ag groupsync snapshot send. Chat is never included."])
    end
    return body
end

-- Send what the last preview showed. Returns true, or false and why.
function GSH:SendSnapshot()
    local body = GSH.Encode(GSH.Preview(GSH.Picked()))
    if not body or body == "" then return false, L["Nothing is picked. /ag groupsync snapshot pick <field> adds one."] end
    if body ~= GSH.previewed then
        self:ShowPreview()
        return false, L["That's what would go out. Type /ag groupsync snapshot send again to send it."]
    end
    local ok, err = GA:Send("P", body, true)
    if not ok then return false, err end
    GSH.previewed = nil
    return true
end

GA:Handle("P", function(body, m)
    local fields = GSH.Decode(body)
    if not fields then return false end
    m.snapshot = { fields = fields, at = Now() }
    return true
end)

function GSH:SaySnapshot(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word, arg = word:lower(), arg:lower()
    if word == "pick" or word == "drop" then
        if not FIELD[arg] then
            local keys = {}
            for _, f in ipairs(GSH.FIELDS) do keys[#keys + 1] = f.key end
            return Say((L["Which field? One of: %s."]):format(table.concat(keys, ", ")))
        end
        GSH.Picked()[arg] = (word == "pick") or nil
        return self:ShowPreview()
    elseif word == "send" then
        local ok, err = self:SendSnapshot()
        if not ok then return Say(tostring(err)) end
        return Say(L["Your snapshot was sent to your group."])
    end
    self:ShowPreview()
    for _, it in ipairs(GA:Sorted()) do
        local s = it.m.snapshot
        if s then
            Say((L["%s shared:"]):format(it.name))
            for _, f in ipairs(GSH.FIELDS) do
                local v = s.fields[f.key]
                if v and f.key == "quests" then
                    local names = {}
                    for q in v:gmatch("%d+") do names[#names + 1] = Title(tonumber(q)) end
                    v = table.concat(names, ", ")
                end
                if v then Out(("%s: %s"):format(f.label, v)) end
            end
        end
    end
end

---------------------------------------------------------------------------
-- 9252 Expiring shared objective offers
---------------------------------------------------------------------------
function GSH:PruneOffers(now)
    now = now or Now()
    for i = #self.offers, 1, -1 do
        if now >= (self.offers[i].expires or 0) then table.remove(self.offers, i) end
    end
end

function GSH:Offer(q)
    if not GA.Feature("quests") then return false, L["Quest sharing is off: /ag groupsync share quests on (and /ag groupsync share on)."] end
    return GA:Send("X", tostring(q), true)
end

local function Has(list, q) for _, v in ipairs(list) do if v == q then return true end end return false end

-- An offer that arrived: kept until it's accepted, declined or expires.
function GSH:AddOffer(sender, q, now)
    now = now or Now()
    self:PruneOffers(now)
    if Has(GP.Store().quests, q) then return nil end
    for i = #self.offers, 1, -1 do
        local o = self.offers[i]
        if o.sender == sender and o.q == q then table.remove(self.offers, i) end
    end
    local o = { sender = sender, q = q, at = now, expires = now + GSH.OFFER_TTL }
    self.offers[#self.offers + 1] = o
    while #self.offers > GSH.MAX_OFFERS do table.remove(self.offers, 1) end
    return o
end

GA:Handle("X", function(body, m, sender)
    local q = body:match("^%d+$") and Comms.QuestId(body)
    if not q then return false end
    if not GA.Feature("quests") then return true end
    local o = GSH:AddOffer(sender, q)
    if o then
        Say((L["%s offers %s as a shared objective. /ag groupsync offer accept adds it; it expires in %d minutes."]):format(
            sender, Title(q), math.floor(GSH.OFFER_TTL / 60)))
    end
    return true
end)

-- Accept offer n (default the newest). Returns the quest, or nil and why.
function GSH:Accept(n)
    self:PruneOffers()
    n = tonumber(n) or #self.offers
    local o = self.offers[n]
    if not o then return nil, L["There's no waiting offer with that number (offers expire after 10 minutes)."] end
    local res = GP:ToggleQuest(o.q, false)
    if res == nil then return nil, (L["You share %d quests already: remove one first."]):format(GP.MAX_QUESTS) end
    -- Other offers of the same quest are answered by this one.
    for i = #self.offers, 1, -1 do if self.offers[i].q == o.q then table.remove(self.offers, i) end end
    GP:SendQuests(true)
    return o.q
end

function GSH:Decline(n)
    self:PruneOffers()
    n = tonumber(n) or #self.offers
    local o = self.offers[n]
    if not o then return nil end
    table.remove(self.offers, n)
    return o
end

function GSH:SayOffer(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = word:lower()
    if word == "accept" then
        local q, err = self:Accept(arg)
        if not q then return Say(err) end
        return Say((L["%s is now one of your shared objectives."]):format(Title(q)))
    elseif word == "decline" then
        local o = self:Decline(arg)
        if not o then return Say(L["There's no waiting offer with that number (offers expire after 10 minutes)."]) end
        return Say((L["Offer of %s from %s dropped."]):format(Title(o.q), o.sender))
    elseif word ~= "" then
        local q = GP.ParseQuest(word .. (arg ~= "" and (" " .. arg) or ""))
        if not q then return Say(L["Which quest? Use its number or a quest link: /ag groupsync offer 123."]) end
        local ok, err = self:Offer(q)
        if not ok then return Say(tostring(err)) end
        return Say((L["Offered %s to your group. They're asked before it's added."]):format(Title(q)))
    end
    self:PruneOffers()
    if #self.offers == 0 then return Say(L["No offers are waiting. /ag groupsync offer <quest> offers one to your group."]) end
    Say(L["Objective offers waiting for you:"])
    local t = Now()
    for i, o in ipairs(self.offers) do
        Out((L["%d. %s from %s (expires in %d min)"]):format(i, Title(o.q), o.sender, math.max(1, math.ceil((o.expires - t) / 60))))
    end
    Out(L["/ag groupsync offer accept [n] adds one; /ag groupsync offer decline [n] drops it."])
end

---------------------------------------------------------------------------
-- 9256 Group availability checklist
---------------------------------------------------------------------------
GSH.ACTIVITIES = {
    { key = "quests", label = L["quests"] }, { key = "dungeons", label = L["dungeons"] },
    { key = "gathering", label = L["gathering"] }, { key = "crafting", label = L["crafting"] },
    { key = "pvp", label = L["PvP"] }, { key = "exploring", label = L["exploring"] },
}
local ACT = {}
for _, a in ipairs(GSH.ACTIVITIES) do ACT[a.key] = a.label end

-- "45~quests dungeons" from minutes and keys. Pure.
function GSH.EncodeAvail(min, acts)
    return ("%d~%s"):format(min, table.concat(acts or {}, " "))
end

-- minutes, { keys } or nil when malformed. Pure.
function GSH.DecodeAvail(body)
    local min, rest = tostring(body or ""):match("^(%d+)~([%l ]*)$")
    min = tonumber(min)
    if not min or min > GSH.MAX_MINUTES then return nil end
    local acts, seen = {}, {}
    for k in rest:gmatch("%S+") do
        if not ACT[k] or seen[k] then return nil end
        seen[k] = true
        acts[#acts + 1] = k
    end
    return min, acts
end

-- "45 quests dungeons" -> minutes, keys, or nil and why. Pure.
function GSH.ParseAvail(text)
    local min, rest = tostring(text or ""):lower():match("^%s*(%d+)%s*(.-)%s*$")
    min = tonumber(min)
    if not min or min < 1 or min > GSH.MAX_MINUTES then return nil, (L["Say how many minutes, 1 to %d: /ag groupsync available 45 quests dungeons."]):format(GSH.MAX_MINUTES) end
    local acts, seen = {}, {}
    for k in rest:gmatch("[^%s,]+") do
        if not ACT[k] then
            local keys = {}
            for _, a in ipairs(GSH.ACTIVITIES) do keys[#keys + 1] = a.key end
            return nil, (L["Pick from: %s."]):format(table.concat(keys, ", "))
        end
        if not seen[k] then seen[k] = true; acts[#acts + 1] = k end
    end
    return min, acts
end

function GSH:SendAvail(force)
    local a = self.mine.avail
    if not a then return false end
    return GA:Send("V", GSH.EncodeAvail(a.min, a.acts), force)
end

GA:Handle("V", function(body, m)
    local min, acts = GSH.DecodeAvail(body)
    if not min then return false end
    m.avail = min > 0 and { min = min, acts = acts, at = Now() } or nil
    return true
end)

local function ActText(acts)
    local out = {}
    for _, k in ipairs(acts or {}) do out[#out + 1] = ACT[k] or k end
    return #out > 0 and table.concat(out, ", ") or L["anything"]
end

-- One line per player: what they said, or that they haven't. Nothing is
-- guessed. names: the group; members: GA.members. Pure apart from Now.
function GSH.Checklist(mine, names, members, now)
    now = now or Now()
    local rows = {}
    local function line(name, a)
        if not a then return (L["%s: hasn't said"]):format(name) end
        local left = a.min - math.floor((now - (a.at or now)) / 60)
        if left <= 0 then return (L["%s: said %d minutes, that time has passed"]):format(name, a.min) end
        return (L["%s: about %d minutes left; %s"]):format(name, left, ActText(a.acts))
    end
    rows[#rows + 1] = line(L["You"], mine)
    for _, name in ipairs(names or {}) do
        local m = (members or {})[name]
        rows[#rows + 1] = line(name, m and m.avail)
    end
    return rows
end

function GSH:SayAvailable(rest)
    local text = tostring(rest or "")
    if text:lower():match("^%s*clear%s*$") then
        self.mine.avail = nil
        GA:Send("V", GSH.EncodeAvail(0, {}), true)
        return Say(L["You no longer share how long you can play."])
    end
    if text:match("%S") then
        local min, acts = GSH.ParseAvail(text)
        if not min then return Say(acts) end
        self.mine.avail = { min = min, acts = acts, at = Now() }
        local ok, err = self:SendAvail(true)
        if not ok then return Say(tostring(err)) end
        return Say((L["Shared with your group: %d minutes; %s."]):format(min, ActText(acts)))
    end
    Say(L["Who can play, and for how long (only what each player said):"])
    for _, line in ipairs(GSH.Checklist(self.mine.avail, GA:GroupNames(), GA.members)) do Out(line) end
    Out(L["/ag groupsync available <minutes> [quests dungeons gathering crafting pvp exploring] shares yours; clear stops."])
end

---------------------------------------------------------------------------
-- 9257 Group role preference cards
---------------------------------------------------------------------------
GSH.ROLES = { { key = "tank", label = L["tank"] }, { key = "healer", label = L["healer"] }, { key = "damage", label = L["damage"] } }
local ROLE = {}
for _, r in ipairs(GSH.ROLES) do ROLE[r.key] = r.label end

-- { keys } or nil when malformed. Pure.
function GSH.DecodeRoles(body)
    local out, seen = {}, {}
    if not tostring(body or ""):match("^[%l ]*$") then return nil end
    for k in body:gmatch("%S+") do
        if not ROLE[k] or seen[k] then return nil end
        seen[k] = true
        out[#out + 1] = k
    end
    return out
end

local function RoleText(list)
    local out = {}
    for _, k in ipairs(list or {}) do out[#out + 1] = ROLE[k] or k end
    return table.concat(out, ", ")
end

-- Cards: the roles each player picked, or that they haven't. Never guessed
-- from class, talents or anything else. Pure.
function GSH.RoleCards(mine, names, members)
    local rows = {}
    local function line(name, list)
        if not list or #list == 0 then return (L["%s: hasn't picked a role"]):format(name) end
        return (L["%s: %s"]):format(name, RoleText(list))
    end
    rows[#rows + 1] = line(L["You"], mine)
    for _, name in ipairs(names or {}) do
        local m = (members or {})[name]
        rows[#rows + 1] = line(name, m and m.roles)
    end
    return rows
end

function GSH:SendRoles(force)
    if not self.mine.roles then return false end
    return GA:Send("Y", table.concat(self.mine.roles, " "), force)
end

GA:Handle("Y", function(body, m)
    local list = GSH.DecodeRoles(body)
    if not list then return false end
    m.roles = #list > 0 and list or nil
    return true
end)

function GSH:SayRole(rest)
    local text = tostring(rest or ""):lower()
    if text:match("^%s*clear%s*$") then
        self.mine.roles = {}
        self:SendRoles(true)
        self.mine.roles = nil
        return Say(L["You no longer share a role."])
    end
    if text:match("%S") then
        local list, seen = {}, {}
        for k in text:gmatch("[^%s,]+") do
            if not ROLE[k] then return Say(L["Pick from: tank, healer, damage."]) end
            if not seen[k] then seen[k] = true; list[#list + 1] = k end
        end
        self.mine.roles = list
        local ok, err = self:SendRoles(true)
        if not ok then return Say(tostring(err)) end
        return Say((L["Shared with your group: you'd play %s."]):format(RoleText(list)))
    end
    Say(L["Roles your group picked (only what each player chose):"])
    for _, line in ipairs(GSH.RoleCards(self.mine.roles, GA:GroupNames(), GA.members)) do Out(line) end
    Out(L["/ag groupsync role tank, healer or damage shares yours; clear stops."])
end

---------------------------------------------------------------------------
-- 9258 Party objective completion acknowledgments
---------------------------------------------------------------------------
GA:Handle("K", function(body, m)
    local q = body:match("^%d+$") and Comms.QuestId(body)
    if not q then return false end
    m.acks = m.acks or {}
    m.acks[q] = Now()
    local n, oldest, at = 0, nil, nil
    for k, t in pairs(m.acks) do n = n + 1; if not at or t < at then oldest, at = k, t end end
    if n > GSH.MAX_ACKS and oldest then m.acks[oldest] = nil end
    return true
end)

-- How a member stands with a quest: what their shared progress shows, and
-- whether they confirmed it themselves, kept apart. Pure.
function GSH.Progress(m, q)
    local rec = m and m.shared and m.shared[q] or nil
    return { seen = rec and GP.StateText(rec) or nil, confirmed = (m and m.acks and m.acks[q]) ~= nil }
end

function GSH:Confirm(q)
    local ok, err = GA:Send("K", tostring(q), true)
    if not ok then return false, err end
    self.mine.acks[q] = Now()
    return true
end

function GSH:SayDone(rest)
    if tostring(rest or ""):match("%S") then
        local q = GP.ParseQuest(rest)
        if not q then return Say(L["Which quest? Use its number or a quest link: /ag groupsync done 123."]) end
        local ok, err = self:Confirm(q)
        if not ok then return Say(tostring(err)) end
        return Say((L["Told your group you finished %s."]):format(Title(q)))
    end
    local qs, seen = {}, {}
    local function want(q) if not seen[q] then seen[q] = true; qs[#qs + 1] = q end end
    for _, q in ipairs(GP.Store().quests) do want(q) end
    local members = GA:Sorted()
    for _, it in ipairs(members) do
        for q in pairs(it.m.shared or {}) do want(q) end
        for q in pairs(it.m.acks or {}) do want(q) end
    end
    table.sort(qs)
    if #qs == 0 then return Say(L["No shared objectives yet. /ag groupsync done <quest> tells your group you finished one."]) end
    Say(L["Shared objectives: what progress shows, and who confirmed:"])
    for _, q in ipairs(qs) do
        Out(Title(q))
        for _, it in ipairs(members) do
            local p = GSH.Progress(it.m, q)
            if p.seen or p.confirmed then
                Out("  " .. (L["%s: progress shows %s; %s"]):format(it.name, p.seen or L["nothing shared"],
                    p.confirmed and L["confirmed done"] or L["not confirmed"]))
            end
        end
    end
end

---------------------------------------------------------------------------
-- 9259 Shared data revoke controls
---------------------------------------------------------------------------
-- Settings that send anything to the group.
GSH.SHARE_SETTINGS = { "groupAdventureShare", "groupShareQuests", "groupShareMaterials", "groupShareCollections",
    "groupShareOffers", "groupPrepShare", "partyLootShare", "dungeonGroupSync", "partySteps" }

-- What a member sent us, forgotten (they asked, or we revoke).
function GSH:ForgetFrom(name)
    local m = GA.members[name]
    if m then
        for k in pairs(m) do
            if k ~= "at" and k ~= "version" and k ~= "mask" and k ~= "reads" and k ~= "proto" and k ~= "hello" then m[k] = nil end
        end
    end
    for i = #self.offers, 1, -1 do if self.offers[i].sender == name then table.remove(self.offers, i) end end
    local GX = E.GroupExchange
    if GX and GX.offers then
        for i = #GX.offers, 1, -1 do if GX.offers[i].sender == name then table.remove(GX.offers, i) end end
    end
end

GA:Handle("U", function(body, m, sender)
    if body ~= "" then return false end
    GSH:ForgetFrom(sender)
    Say((L["%s stopped sharing and asked you to forget what they sent: done."]):format(sender))
    return true
end)

-- Stop sharing and clear what we hold. Returns { dropped, asked } for the
-- report.
function GSH:Revoke()
    local res = { dropped = Comms:DropQueued({ GA = true, GL = true, PL = true, S = true, WK = true, WQ = true, WH = true }) }
    if GA.On() and Comms:GroupChannel() then
        GA:ResetSent()
        res.asked = GA:Send("U", "", true) == true
    end
    for _, key in ipairs(self.SHARE_SETTINGS) do E:SetSetting(key, false) end
    local s = GP.Store()
    s.fields = {}
    self.previewed = nil
    self.mine = { acks = {} }
    self.offers = {}
    GA:Forget()
    GA.pending = {}
    local GX = E.GroupExchange
    if GX then GX.offers = {} end
    if E.Party and E.Party.Clear then E.Party:Clear() end
    if E.PartyLoot then E.PartyLoot.counts = {} end
    if E.DungeonPrep then E.DungeonPrep.members = {} end
    if E.DungeonSync then E.DungeonSync.members = {} end
    return res
end

function GSH:SayRevoke()
    local res = self:Revoke()
    Say(L["All group sharing is off, and what your group sent you is cleared."])
    if res.dropped > 0 then Out((L["%d messages still waiting to go out were taken back."]):format(res.dropped)) end
    Out(res.asked and L["Your group was asked to forget what you sent."]
        or L["You're not sharing in a group right now, so nobody could be asked to forget anything."])
    Out(L["What already reached others can't be taken back from their screens, and players on older versions or who left the group can't be asked."])
    Out(L["Your quest and material picks stay on your computer (/ag groupsync objectives clear removes them). Your guild card is separate: turn off the guild progress board in settings."])
    Out(L["/ag groupsync share on turns sharing on again."])
end

---------------------------------------------------------------------------
-- Wiring
---------------------------------------------------------------------------
GA:OnShare(function(force) GSH:SendAvail(force); GSH:SendRoles(force) end)

GA:AddWord("snapshot", function(rest) GSH:SaySnapshot(rest) end)
GA:AddWord("offer", function(rest) GSH:SayOffer(rest) end)
GA:AddWord("available", function(rest) GSH:SayAvailable(rest) end)
GA:AddWord("role", function(rest) GSH:SayRole(rest) end)
GA:AddWord("done", function(rest) GSH:SayDone(rest) end)
GA:AddWord("revoke", function() GSH:SayRevoke() end)

-- Waiting objective offers on the home section.
if GP.homeExtras then
    GP.homeExtras[#GP.homeExtras + 1] = function()
        GSH:PruneOffers()
        local out = {}
        for _, o in ipairs(GSH.offers) do
            out[#out + 1] = { text = (L["%s offers %s"]):format(o.sender, Title(o.q)),
                tip = function() return L["Objective offer"], { L["Click to see it. It's only added when you accept it."] } end,
                click = function() GSH:SayOffer("") end }
        end
        return out
    end
end
