-- AetherGuide/GroupAdventure.lua
-- 8.3 Living Adventure, phase 12: group and social adventure tools. This
-- file is the shared part: the one message channel the group tools use
-- (on top of Comms.lua, beside dungeon sync's WK/WQ/WP and leveling
-- together's S/H/Q/A), and the compatibility check (8120).
--
-- Everything is off until the player turns it on ("Share adventure plans
-- with your group", or /ag groupsync share on), and then each kind of
-- information has its own switch (quests, materials, collections, offers).
-- Nothing is sent or taken in while a switch is off, and only what the
-- player picked goes out.
--
-- Messages (Comms.lua, the add-on's prefix, the group channel only):
--   GA:<proto>^<kind>^<body>     one short message (at most Comms.MAX_LEN)
--   GL:<piece of "<proto>^<kind>^<body>">   a long one in pieces (Comms:SendLong)
-- proto 2 (9.0, 9253/9254) puts a message id in front of the body:
--   GA:2^<kind>^<id>^<body>
-- The kinds 8.3 knew still go out as proto 1, so an 8.3 AetherGuide keeps
-- reading them; the kinds 9.0 added (GA.KIND_PROTO) need proto 2. The hello
-- says the newest format a player reads (its third field), and
-- /ag groupsync versions shows, per kind, who in the group can read it.
-- A proto 2 message whose id was already seen from that player is refused
-- (a replay), so a repeated offer can't be taken in twice; so is a long
-- message whose transfer id already came in whole.
-- kinds:
--   H  hello: "<add-on version>,<what this player takes in (bits)>[,...]"
--   A  "say hello and send what you share"
--   O  your chosen quests and objectives (GroupPlans.lua, 8111)
--   Q  "do you have these quests?" / R  the answers (8112)
--   M  material needs you picked (8118)     C  collection goals (8117)
--   W  a list of places (long, GroupExchange.lua, 8115)
--   G  a route draft revision (long, 8116)
--   9.0 (GroupShare.lua, all proto 2): P a snapshot of the fields you picked
--   (9251), X an objective offer (9252), V availability (9256), Y roles you
--   picked (9257), K "I finished this quest" (9258), U "forget what I sent"
--   (9259)
-- Every message is checked when it arrives: from someone in our group, on
-- the group channel, not too many at once from one player, not too long
-- for its kind, a format we know (a newer format is noted for the
-- compatibility check and otherwise ignored), and each kind's own decoder
-- refuses anything malformed. Refused messages are counted per player so
-- /ag groupsync check can say what's going wrong.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E or not E.Comms then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Comms = E.Comms

local GA = {}
E.GroupAdventure = GA

GA.PROTO = 2           -- the newest format this AetherGuide reads and sends
GA.MIN_PROTO = 1       -- the oldest it still reads
GA.GAP = 10            -- seconds between automatic messages of one kind
GA.MIN_GAP = 2         -- seconds between messages of one kind even when asked
GA.EXPIRE = 15 * 60    -- forget a member quiet this long
GA.MAX_MEMBERS = 8
GA.RATE_WINDOW = 10    -- at most RATE_MAX messages from one player in this many seconds
GA.RATE_MAX = 24
GA.HELLO_GAP = 30
-- Largest body per kind. Short kinds must also fit in one message.
GA.MAX_BODY = { H = 60, A = 0, O = 230, Q = 80, R = 230, M = 230, C = 230, W = 2400, G = 40000,
    P = 200, X = 40, V = 80, Y = 40, K = 60, U = 0 }
GA.LONG = { W = true, G = true }
-- The format a kind needs (and goes out in); kinds not listed use 1.
GA.KIND_PROTO = { P = 2, X = 2, V = 2, Y = 2, K = 2, U = 2 }
GA.SEEN_MAX = 64       -- message ids remembered per player
function GA.KindProto(kind) return GA.KIND_PROTO[kind] or 1 end
-- What each kind is, for the compatibility matrix.
GA.KIND_LABELS = {
    { kind = "H", label = L["hello and version"] }, { kind = "O", label = L["chosen quests"] },
    { kind = "Q", label = L["quest questions and answers"] }, { kind = "M", label = L["material needs"] },
    { kind = "C", label = L["collection goals"] }, { kind = "W", label = L["places"] },
    { kind = "G", label = L["route drafts"] }, { kind = "P", label = L["shared snapshots"] },
    { kind = "X", label = L["objective offers"] }, { kind = "V", label = L["availability"] },
    { kind = "Y", label = L["role preferences"] }, { kind = "K", label = L["completion confirmations"] },
    { kind = "U", label = L["requests to forget shared data"] },
}

-- What a player takes in, as bits in the hello.
GA.FEATURES = {
    { key = "quests", bit = 1, setting = "groupShareQuests", label = L["quests"] },
    { key = "materials", bit = 2, setting = "groupShareMaterials", label = L["materials"] },
    { key = "collections", bit = 4, setting = "groupShareCollections", label = L["collections"] },
    { key = "offers", bit = 8, setting = "groupShareOffers", label = L["places and route drafts"] },
    { key = "prep", bit = 16, setting = "groupPrepShare", label = L["preparation"] },
}

E:RegisterSetting({
    key = "groupAdventureShare", section = "party", default = false,
    label = L["Share adventure plans with your group"],
    tooltip = L["Lets you share the quests, materials, collection goals and places you pick with group members who use AetherGuide. Off until you turn it on: nothing is sent or taken in."],
    onChange = function(on) if on then GA:Hello(true) else GA:Forget() end end,
})
E:RegisterSetting({
    key = "groupShareQuests", section = "party", default = false,
    label = L["Share your chosen quests"],
    tooltip = L["Sends the quests you pick and how far along they are, and answers when your group asks which quests you have or can take."],
})
E:RegisterSetting({
    key = "groupShareMaterials", section = "party", default = false,
    label = L["Share material needs"],
    tooltip = L["Sends the materials you pick as needed, so group members can see what they could give you."],
})
E:RegisterSetting({
    key = "groupShareCollections", section = "party", default = false,
    label = L["Share collection goals"],
    tooltip = L["Sends your mount and pet goals, so the group can see which ones you chase together."],
})
E:RegisterSetting({
    key = "groupShareOffers", section = "party", default = false,
    label = L["Take places and drafts from your group"],
    tooltip = L["When a group member sends you places or a route draft, ask whether to keep it. You're always asked first."],
})

local function On() return E:GetSetting("groupAdventureShare") == true end
GA.On = On
function GA.Feature(key)
    if not On() then return false end
    for _, f in ipairs(GA.FEATURES) do
        if f.key == key then return E:GetSetting(f.setting) == true end
    end
    return false
end

local function Now() return (GetTime and GetTime()) or os.time() end
GA.Now = Now
local function Say(text) E:Print(text) end

-- Text safe to show and to put in a message: no separators, escape codes
-- or control characters, cut to max bytes on a whole character.
function GA.Clean(s, max)
    s = tostring(s or ""):gsub("[%c|%^~;,]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if max and #s > max then s = s:sub(1, max):gsub("[\192-\255][\128-\191]*$", "") end
    return s
end

---------------------------------------------------------------------------
-- Members: who shares with us
---------------------------------------------------------------------------
GA.members = {}   -- [name] = { at, proto, version, mask, newer, ... per kind }
GA.diag = {}      -- [name] = { ok, refused = { [reason] = n }, times = { } }
GA.seen = {}      -- [name] = { ids = { [id] = time }, order = { id } }: message ids heard (9254)

function GA:Forget()
    self.members = {}
    self.seen = {}
end

-- 9254: true when this id from this player came in before (and remember it
-- now). At most GA.SEEN_MAX ids per player and GA.MAX_MEMBERS * 2 players;
-- ids are forgotten after GA.EXPIRE.
function GA:SeenId(name, id, now)
    now = now or Now()
    local s = self.seen[name]
    if not s then
        local n = 0
        for k, v in pairs(self.seen) do
            n = n + 1
            if now - (v.last or 0) > GA.EXPIRE then self.seen[k] = nil; n = n - 1 end
        end
        if n >= GA.MAX_MEMBERS * 2 then self.seen = {} end
        s = { ids = {}, order = {} }
        self.seen[name] = s
    end
    s.last = now
    local at = s.ids[id]
    if at and now - at <= GA.EXPIRE then return true end
    s.ids[id] = now
    s.order[#s.order + 1] = id
    while #s.order > GA.SEEN_MAX do
        s.ids[table.remove(s.order, 1)] = nil
    end
    return false
end

local function CountKeys(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end

function GA:Member(name, create)
    local m = self.members[name]
    if m or not create then return m end
    if CountKeys(self.members) >= GA.MAX_MEMBERS then
        -- The one heard from least recently gives way.
        local oldest, at
        for k, v in pairs(self.members) do if not at or (v.at or 0) < at then oldest, at = k, v.at or 0 end end
        if oldest then self.members[oldest] = nil end
    end
    m = { at = Now() }
    self.members[name] = m
    return m
end

function GA:Prune()
    local t = Now()
    local Party = E.Party
    for name, m in pairs(self.members) do
        if t - (m.at or 0) > GA.EXPIRE or (Party and not Party:InGroup(name)) then self.members[name] = nil end
    end
    for name, d in pairs(self.diag) do
        if t - (d.last or 0) > GA.EXPIRE then self.diag[name] = nil end
    end
end

-- Members sorted by name: { { name, m } }.
function GA:Sorted()
    self:Prune()
    local out = {}
    for name, m in pairs(self.members) do out[#out + 1] = { name = name, m = m } end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

---------------------------------------------------------------------------
-- Checks on what arrives
---------------------------------------------------------------------------
local GROUP_CHANNEL = { PARTY = true, RAID = true, INSTANCE_CHAT = true }

function GA.FromGroup(sender, channel)
    if not GROUP_CHANNEL[channel] then return false end
    local Party = E.Party
    return Party == nil or Party:InGroup(sender) ~= nil
end

local function Diag(name)
    local d = GA.diag[name]
    if not d then
        if CountKeys(GA.diag) >= GA.MAX_MEMBERS * 2 then GA.diag = {} end
        d = { ok = 0, refused = {}, times = {} }
        GA.diag[name] = d
    end
    d.last = Now()
    return d
end

function GA:Refuse(name, reason)
    local d = Diag(name)
    d.refused[reason] = (d.refused[reason] or 0) + 1
    return false, reason
end

-- Not too many from one player: true when this one may be read.
function GA:RateOk(name, now)
    local d = Diag(name)
    now = now or Now()
    local keep = {}
    for _, t in ipairs(d.times) do if now - t < GA.RATE_WINDOW then keep[#keep + 1] = t end end
    d.times = keep
    if #keep >= GA.RATE_MAX then return false end
    keep[#keep + 1] = now
    return true
end

GA.handlers = {}  -- [kind] = fn(body, member, name) -> true when it was understood

function GA:Handle(kind, fn) self.handlers[kind] = fn end

-- One whole message ("<proto>^<kind>^<body>") from a player. long: it came
-- in pieces. Returns true when it was taken in, or false and why.
function GA:Receive(text, sender, channel, long)
    if not On() then return false, "off" end
    if type(text) ~= "string" or type(sender) ~= "string" or sender == "" then return false, "unreadable" end
    if not GA.FromGroup(sender, channel) then return self:Refuse(sender, "outside") end
    if not long and not self:RateOk(sender) then return self:Refuse(sender, "flood") end
    local proto, kind, body = text:match("^(%d+)%^(%u)%^(.*)$")
    proto = tonumber(proto)
    if not proto or proto < 1 or proto > 999 then return self:Refuse(sender, "unreadable") end
    if proto < GA.MIN_PROTO then return self:Refuse(sender, "incompatible") end
    if proto > GA.PROTO then
        -- A newer format: note it (the check says so) and read only the hello.
        local m = self:Member(sender, true)
        m.at, m.proto, m.newer = Now(), proto, true
        if kind ~= "H" then return self:Refuse(sender, "newer") end
    end
    local id
    if proto >= 2 and proto <= GA.PROTO then
        id, body = body:match("^(%w+)%^(.*)$")
        if not id or #id > 16 then return self:Refuse(sender, "unreadable") end
    end
    local max = GA.MAX_BODY[kind]
    if not max then return self:Refuse(sender, "unknown") end
    if proto < GA.KindProto(kind) then return self:Refuse(sender, "incompatible") end
    if #body > max then return self:Refuse(sender, "long") end
    if (GA.LONG[kind] == true) ~= (long == true) then return self:Refuse(sender, "unreadable") end
    local fn = self.handlers[kind]
    if not fn then return self:Refuse(sender, "unknown") end
    if id and self:SeenId(sender, kind .. id) then return self:Refuse(sender, "replay") end
    local m = self:Member(sender, true)
    local ok, understood = pcall(fn, body, m, sender, id)
    if not ok or not understood then return self:Refuse(sender, "invalid") end
    m.at = Now()
    m.proto = math.max(m.proto or 0, proto)
    if proto <= GA.PROTO then m.newer = nil end
    local d = Diag(sender)
    d.ok = d.ok + 1
    return true
end

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------
local lastSent = {}

-- Send one kind to the group. force: the player asked (a shorter wait).
-- Returns true, or false and why (text for the player).
function GA:Send(kind, body, force)
    if not On() then return false, L["Sharing adventure plans is off. /ag groupsync share on turns it on."] end
    if not Comms:Available() then return false, L["Sharing in game isn't available here."] end
    local ch = Comms:GroupChannel()
    if not ch then return false, L["You're not in a group."] end
    body = tostring(body or "")
    local max = GA.MAX_BODY[kind]
    if not max or #body > max then return false, L["That's too much to send at once."] end
    local t = Now()
    local gap = force and GA.MIN_GAP or GA.GAP
    if lastSent[kind] and t - lastSent[kind] < gap then
        -- What you share (not a one-off send): the newest goes out a moment later.
        if GA.STATE_KINDS[kind] then GA.pending[kind] = { body = body, force = force }; return true end
        return false, L["Just sent: wait a few seconds."]
    end
    GA.pending[kind] = nil
    local proto = GA.KindProto(kind)
    local text = proto >= 2 and ("%d^%s^%s^%s"):format(proto, kind, GA.NewId(), body) or ("%d^%s^%s"):format(proto, kind, body)
    local ok
    if GA.LONG[kind] then
        ok = Comms:SendLong("GL", text, ch)
    else
        ok = Comms:Send("GA", text, ch, nil, "groupAdventure" .. kind)
    end
    if not ok then return false, L["That's too much to send at once."] end
    lastSent[kind] = t
    return true
end

function GA:ResetSent() lastSent = {}; GA.pending = {} end

-- A message id: unique for this session and unlikely to repeat after a reload.
local idCount = 0
function GA.NewId()
    idCount = idCount + 1
    return ("%xz%x"):format(math.floor(Now() * 10) % 16777216, idCount)
end

-- Kinds that say what you share now: a newer one replaces one still waiting.
GA.STATE_KINDS = { O = true, M = true, C = true, H = true, R = true }
GA.pending = {}  -- [kind] = { body, force }

-- Send what waited for its turn. Returns how many are still waiting.
function GA:SendPending()
    local left = 0
    for kind, p in pairs(GA.pending) do
        if not On() then GA.pending[kind] = nil
        else
            local t = Now()
            local gap = p.force and GA.MIN_GAP or GA.GAP
            if not lastSent[kind] or t - lastSent[kind] >= gap then
                GA.pending[kind] = nil
                self:Send(kind, p.body, p.force)
            else
                left = left + 1
            end
        end
    end
    return left
end

if E.RegisterNavigationTask then
    E:RegisterNavigationTask("groupAdventure", 2, function() return next(GA.pending) ~= nil end, function() GA:SendPending() end)
end

function GA.Mask()
    local mask = 0
    for _, f in ipairs(GA.FEATURES) do
        if E:GetSetting(f.setting) == true then mask = mask + f.bit end
    end
    return mask
end

-- "<version>,<mask>,<newest format read>" (8.3 sent the first two only).
function GA.EncodeHello(version, mask, proto)
    local v = tostring(version or ""):match("^[%d%.]+") or ""
    return ("%s,%d,%d"):format(v:sub(1, 16), tonumber(mask) or 0, tonumber(proto) or GA.PROTO)
end

-- version, mask, newest format read (1 when not said); extra fields from
-- newer versions are skipped.
function GA.DecodeHello(body)
    local v, mask, rest = tostring(body or ""):match("^([%d%.]*),(%d+)(.*)$")
    mask = tonumber(mask)
    if not v or not mask or #v > 16 or mask > 65535 then return nil end
    local proto = tonumber((rest or ""):match("^,(%d+)")) or 1
    if proto < 1 or proto > 999 then return nil end
    return v, mask, proto
end

-- The parts that send what we share, run after a hello or a question.
GA.sharers = {}   -- { fn(force) }
function GA:OnShare(fn) self.sharers[#self.sharers + 1] = fn end

local lastHello = -1000
function GA:Hello(force)
    if not On() or not Comms:GroupChannel() then return false end
    local t = Now()
    if not force and t - lastHello < GA.HELLO_GAP then return false end
    lastHello = t
    lastSent.H = nil
    self:Send("H", GA.EncodeHello(E.PRODUCT_VERSION, GA.Mask(), GA.PROTO), true)
    for _, fn in ipairs(self.sharers) do pcall(fn, true) end
    return true
end

-- Say hello and ask everyone for what they share.
function GA:Ask()
    if not On() then return false end
    self:Hello(true)
    lastSent.A = nil
    return (self:Send("A", "", true))
end

GA:Handle("H", function(body, m, sender)
    local v, mask, proto = GA.DecodeHello(body)
    if not v then return false end
    m.version, m.mask, m.hello, m.reads = v, mask, Now(), proto
    local partner=E.ConnectedTrip and E.ConnectedTrip.partner
    if partner and partner.ProtocolChanged then partner:ProtocolChanged(sender,proto) end
    return true
end)

local answerPending = false
GA:Handle("A", function(body)
    if body ~= "" then return false end
    -- Answer a moment later, so several questions make one answer.
    if answerPending then return true end
    if C_Timer and C_Timer.After then
        answerPending = true
        C_Timer.After(2, E:Guard("group adventure", function() answerPending = false; GA:Hello(true) end))
    else
        GA:Hello(true)
    end
    return true
end)

Comms:Register("GA", function(payload, sender, channel) GA:Receive(payload, sender, channel, false) end, On)
Comms:Register("GL", function(payload, sender, channel)
    if not GA.FromGroup(sender, channel) then GA:Refuse(sender, "outside"); return end
    if not GA:RateOk(sender) then GA:Refuse(sender, "flood"); return end
    local text = Comms:Collect(sender, payload)
    if not text then return end
    -- 9254: a transfer that already came in whole is a replay.
    local tid = tostring(payload):match("^([%w]+)%^")
    if tid and GA:SeenId(sender, "L" .. tid) then GA:Refuse(sender, "replay"); return end
    GA:Receive(text, sender, channel, true)
end, On)

E:OnGameEvent("GROUP_ROSTER_UPDATE", "GroupAdventure", function()
    if not On() then return end
    GA:Prune()
    if Comms:GroupChannel() then GA:Hello(false) end
end)

---------------------------------------------------------------------------
-- 8120 Multiplayer compatibility check
---------------------------------------------------------------------------
-- "8.3.0" vs "8.2.1": -1, 0 or 1 on the numbers. Pure.
function GA.CompareVersions(a, b)
    local pa, pb = {}, {}
    for n in tostring(a or ""):gmatch("%d+") do pa[#pa + 1] = tonumber(n) end
    for n in tostring(b or ""):gmatch("%d+") do pb[#pb + 1] = tonumber(n) end
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x ~= y then return x < y and -1 or 1 end
    end
    return 0
end

local REASON_TEXT = {
    outside = L["not from your group"], flood = L["too many at once"], unreadable = L["unreadable"],
    newer = L["a newer format"], long = L["too long"], unknown = L["a kind this version doesn't know"],
    invalid = L["didn't pass the checks"], incompatible = L["a format that kind can't come in"],
    replay = L["repeats of a message already taken in"],
}

---------------------------------------------------------------------------
-- 9253 Group protocol compatibility matrix
---------------------------------------------------------------------------
-- Which format a member reads: what their hello said, or what we've seen.
function GA.Reads(m)
    if type(m) ~= "table" then return nil end
    return tonumber(m.reads) or tonumber(m.proto) or (m.version and 1) or nil
end

-- Rows per kind: { kind, label, proto, people = { { name, ok } } }; ok is
-- nil when we haven't heard from them. names: the group. Pure.
function GA.Matrix(members, names)
    local rows = {}
    for _, k in ipairs(GA.KIND_LABELS) do
        local need = GA.KindProto(k.kind)
        local row = { kind = k.kind, label = k.label, proto = need, people = {} }
        for _, name in ipairs(names or {}) do
            local reads = GA.Reads((members or {})[name])
            local ok
            if reads then ok = reads >= need end
            row.people[#row.people + 1] = { name = name, ok = ok }
        end
        rows[#rows + 1] = row
    end
    return rows
end

-- The matrix in words. Pure.
function GA.MatrixLines(rows, members, names)
    local out = { (L["This AetherGuide reads sharing formats %d to %d."]):format(GA.MIN_PROTO, GA.PROTO) }
    for _, name in ipairs(names or {}) do
        local reads = GA.Reads((members or {})[name])
        out[#out + 1] = reads and (L["%s reads formats up to %d."]):format(name, reads)
            or (L["%s hasn't said which formats they read."]):format(name)
    end
    for _, row in ipairs(rows) do
        local yes, no, unknown = {}, {}, {}
        for _, p in ipairs(row.people) do
            if p.ok == true then yes[#yes + 1] = p.name elseif p.ok == false then no[#no + 1] = p.name else unknown[#unknown + 1] = p.name end
        end
        local line = (L["%s (format %d)"]):format(row.label, row.proto)
        local bits = {}
        if #yes > 0 then bits[#bits + 1] = (L["read by %s"]):format(table.concat(yes, ", ")) end
        if #no > 0 then bits[#bits + 1] = (L["not by %s (they need an update)"]):format(table.concat(no, ", ")) end
        if #unknown > 0 then bits[#bits + 1] = (L["not known for %s"]):format(table.concat(unknown, ", ")) end
        if #bits > 0 then line = line .. ": " .. table.concat(bits, "; ") end
        out[#out + 1] = line
    end
    return out
end

function GA:SayVersions()
    self:Prune()
    local names = self:GroupNames()
    Say(L["Sharing formats in your group:"])
    for _, line in ipairs(GA.MatrixLines(GA.Matrix(self.members, names), self.members, names)) do
        AetherGuide.Out("  " .. line)
    end
end

-- What may get in the way of sharing. f = { on, channel, available,
-- queue, mine = { version, mask }, group = { names }, members = { [name] =
-- m }, diag = { [name] = d }, other = { dungeonSync, partySteps } }.
-- Returns { { text, bad } }. Pure.
function GA.Diagnose(f)
    local out = {}
    local function add(text, bad) out[#out + 1] = { text = text, bad = bad and true or nil } end
    if not f.available then add(L["Add-on messages aren't available on this client: nothing can be shared."], true) end
    if not f.on then add(L["Your sharing is off, so nothing is sent or taken in. /ag groupsync share on turns it on."], true) end
    if not f.channel then
        add(L["You're not in a group: sharing works with group members."], true)
        return out
    end
    if (f.queue or 0) > 20 then
        add((L["%d messages are waiting to go out: the game limits how fast add-ons may send, so shared plans arrive late."]):format(f.queue), true)
    end
    local mine = f.mine or {}
    local mineMask = tonumber(mine.mask) or 0
    for _, name in ipairs(f.group or {}) do
        local m = (f.members or {})[name]
        if not m or not m.version then
            if m and m.newer then
                add((L["%s uses a newer sharing format: update AetherGuide to share with them."]):format(name), true)
            else
                add((L["%s hasn't answered: they may not use AetherGuide, or their sharing is off."]):format(name), true)
            end
        else
            local cmp = GA.CompareVersions(m.version, mine.version)
            if m.newer or (m.proto or 0) > GA.PROTO then
                add((L["%s uses a newer sharing format (AetherGuide %s): update to share everything with them."]):format(name, m.version), true)
            elseif cmp < 0 then
                add((L["%s has an older AetherGuide (%s, you have %s): some shared plans may not reach them."]):format(name, m.version, tostring(mine.version)), false)
            elseif cmp > 0 then
                add((L["%s has a newer AetherGuide (%s, you have %s)."]):format(name, m.version, tostring(mine.version)), false)
            else
                add((L["%s: same version, sharing works."]):format(name), false)
            end
            local theyMiss, youMiss = {}, {}
            for _, feat in ipairs(GA.FEATURES) do
                local mineOn = math.floor(mineMask / feat.bit) % 2 == 1
                local theirsOn = math.floor((m.mask or 0) / feat.bit) % 2 == 1
                if mineOn and not theirsOn then theyMiss[#theyMiss + 1] = feat.label end
                if theirsOn and not mineOn then youMiss[#youMiss + 1] = feat.label end
            end
            if #theyMiss > 0 then add((L["  %s doesn't take in: %s."]):format(name, table.concat(theyMiss, ", ")), false) end
            if #youMiss > 0 then add((L["  %s shares %s, which you don't take in."]):format(name, table.concat(youMiss, ", ")), false) end
        end
        local d = (f.diag or {})[name]
        if d then
            local parts = {}
            for reason, n in pairs(d.refused or {}) do parts[#parts + 1] = ("%d %s"):format(n, REASON_TEXT[reason] or reason) end
            table.sort(parts)
            if #parts > 0 then add((L["  Messages from %s refused: %s."]):format(name, table.concat(parts, ", ")), true) end
        end
    end
    local other = f.other or {}
    if other.dungeonSync == false then add(L["Dungeon sync is off for you (/ag groupsync on)."], false) end
    if other.partySteps == false then add(L["Leveling together is off for you, so group members' steps aren't shown."], false) end
    return out
end

-- The group's names as the messages carry them.
function GA:GroupNames()
    local Party = E.Party
    local out = {}
    if not Party then return out end
    for _, unit in ipairs(Party:Units()) do
        local name, realm = UnitName(unit)
        name, realm = E.Plain(name), E.Plain(realm)
        if type(name) == "string" and name ~= "" then
            out[#out + 1] = (type(realm) == "string" and realm ~= "") and (name .. "-" .. realm) or name
        end
    end
    table.sort(out)
    return out
end

function GA:DiagnoseNow()
    self:Prune()
    return GA.Diagnose({
        on = On(), channel = Comms:GroupChannel(), available = Comms:Available(), queue = Comms:QueueLength(),
        mine = { version = E.PRODUCT_VERSION, mask = GA.Mask() }, group = self:GroupNames(),
        members = self.members, diag = self.diag,
        other = { dungeonSync = E:GetSetting("dungeonGroupSync") == true, partySteps = E:GetSetting("partySteps") ~= false },
    })
end

function GA:SayCheck()
    if On() and Comms:GroupChannel() then self:Ask() end
    Say(L["Group sharing check:"])
    for _, r in ipairs(self:DiagnoseNow()) do
        AetherGuide.Out("  " .. (r.bad and E:ColorText("warning", r.text) or r.text))
    end
    if On() and Comms:GroupChannel() then
        AetherGuide.Out("  " .. L["Asked the group again: type /ag groupsync check in a few seconds to see new answers."])
    end
end

---------------------------------------------------------------------------
-- What you share, and the switches
---------------------------------------------------------------------------
function GA:SayStatus()
    Say(On() and L["Sharing adventure plans is on. /ag groupsync share off turns it off."]
        or L["Sharing adventure plans is off. /ag groupsync share on turns it on."])
    for _, f in ipairs(GA.FEATURES) do
        local on = E:GetSetting(f.setting) == true
        AetherGuide.Out("  " .. (L["%s: %s (/ag groupsync share %s on||off)"]):format(f.label, on and L["on"] or L["off"], f.key))
    end
    local n = #self:Sorted()
    AetherGuide.Out("  " .. (L["Group members sharing with you: %d."]):format(n))
end

function GA:ShareCommand(rest)
    local a, b = tostring(rest or ""):lower():match("^%s*(%S*)%s*(%S*)")
    if a == "on" or a == "off" then
        E:SetSetting("groupAdventureShare", a == "on")
        return Say(a == "on" and L["Sharing adventure plans is on. Pick what to share: /ag groupsync share."]
            or L["Sharing adventure plans is off: nothing is sent or taken in."])
    end
    for _, f in ipairs(GA.FEATURES) do
        if a == f.key then
            if b ~= "on" and b ~= "off" then b = E:GetSetting(f.setting) == true and "off" or "on" end
            E:SetSetting(f.setting, b == "on")
            if b == "on" and not On() then Say(L["Also turn sharing on: /ag groupsync share on."]) end
            if On() then lastHello = -1000; self:Hello(true) end
            return Say((L["Sharing %s: %s."]):format(f.label, b == "on" and L["on"] or L["off"]))
        end
    end
    return self:SayStatus()
end

-- /ag groupsync words this phase adds (DungeonSync.lua hands them here).
GA.WORDS = {}
function GA:AddWord(word, fn) self.WORDS[word] = fn end
GA:AddWord("share", function(rest) GA:ShareCommand(rest) end)
GA:AddWord("check", function() GA:SayCheck() end)
GA:AddWord("versions", function() GA:SayVersions() end)

function GA:Command(word, rest)
    local fn = self.WORDS[word]
    if not fn then return false end
    fn(rest)
    return true
end
