-- AetherGuide/Comms.lua
-- Talking to other players' AetherGuide (party step sharing, route sharing).
-- Messages go out through one queue that stays well under the game's limit
-- for add-on messages, and long messages are cut into pieces and put back
-- together on the other side.
--
-- Wire format: "<kind>:<payload>". kind is a short word ("S" status,
-- "R" a route piece...). Features register a handler per kind.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

local Comms = {}
Engine.Comms = Comms

Comms.PREFIX = "AetherGuide"     -- at most 16 characters
Comms.MAX_LEN = 250              -- the game allows 255 bytes per message
Comms.BURST = 6                  -- messages we may send at once...
Comms.PER_SECOND = 1             -- ...then this many a second

local handlers = {}
local queue = {}
local tokens = Comms.BURST
local lastRefill = nil
local ticker = nil

local function Now()
    if GetTime then return GetTime() end
    return os.time()
end

-- Our own name, without realm, to ignore our own messages.
local function MyName()
    return UnitName and UnitName("player") or nil
end

-- "Name-Realm" -> "Name" for players on our realm.
function Comms.ShortName(sender)
    if type(sender) ~= "string" then return sender end
    if Ambiguate then
        local ok, short = pcall(Ambiguate, sender, "none")
        if ok and type(short) == "string" then return short end
    end
    return (sender:gsub("%-.*$", ""))
end

function Comms:IsMe(sender)
    return sender ~= nil and self.ShortName(sender) == MyName()
end

-- A quest id from another player's message: a whole number in the range
-- quest ids use, or nil (text like "nan", "1e309", "-1" or "1.5" is refused).
function Comms.QuestId(v)
    local n = tonumber(v)
    if type(n) ~= "number" or n ~= n or n < 1 or n > 1e6 or n ~= math.floor(n) then return nil end
    return n
end

-- optIn (6.0 #10): a function that says whether the player has turned the
-- feature on. A kind registered with one is never sent and never handed to
-- its handler while it says no, so nothing goes out or comes in by default.
local gates = {}
function Comms:Register(kind, fn, optIn)
    handlers[kind] = fn
    gates[kind] = type(optIn) == "function" and optIn or nil
end

-- Whether messages of this kind may go out or be taken in now.
function Comms:Allowed(kind)
    local gate = gates[kind]
    if not gate then return true end
    local ok, on = pcall(gate)
    return ok and on == true
end

-- The channel that reaches our group: PARTY for a normal group (also our
-- sub-group in a raid), INSTANCE_CHAT for a dungeon-finder group.
function Comms:GroupChannel()
    if not IsInGroup then return nil end
    local home = LE_PARTY_CATEGORY_HOME and AetherGuide.Plain(IsInGroup(LE_PARTY_CATEGORY_HOME))
    local inst = LE_PARTY_CATEGORY_INSTANCE and AetherGuide.Plain(IsInGroup(LE_PARTY_CATEGORY_INSTANCE))
    if home == nil and inst == nil then home = AetherGuide.Plain(IsInGroup()) end
    if home then return "PARTY" end
    if inst then return "INSTANCE_CHAT" end
    return nil
end

function Comms:Available()
    return C_ChatInfo ~= nil and C_ChatInfo.SendAddonMessage ~= nil
end

local function Refill()
    local now = Now()
    if lastRefill then
        tokens = math.min(Comms.BURST, tokens + (now - lastRefill) * Comms.PER_SECOND)
    end
    lastRefill = now
end

-- Send what the limit allows now. Returns how many are still waiting.
-- The game forbids add-on messages at times (in combat in an instance, and
-- whenever it says chat is locked down); trying anyway is reported against us
-- as a forbidden action. Those times, messages wait in the queue.
function Comms.Held()
    local P = AetherGuide.Plain
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
        if ok and P(locked) then return true end
    end
    if InCombatLockdown and InCombatLockdown() then return true end
    if UnitAffectingCombat and P(UnitAffectingCombat("player")) then return true end
    return false
end

function Comms:Pump()
    Refill()
    if #queue > 0 and Comms.Held() then return #queue end
    while #queue > 0 and tokens >= 1 do
        local msg = table.remove(queue, 1)
        local policy = Engine.SharingConsent
        -- Revoking sends one empty forget request after disabling data sharing.
        -- It still requires the same session and the original audience grant.
        local forget = msg.kind=="GA" and msg.text:match("^GA:2%^U%^%x+z%x+%^$")
        if (forget or self:Allowed(msg.kind)) and (not policy or (msg.grant and policy:Check(msg.kind,msg.channel,msg.target,msg.text:sub(#msg.kind+2))==msg.grant))
            and C_ChatInfo and C_ChatInfo.SendAddonMessage then
            tokens = tokens - 1
            pcall(C_ChatInfo.SendAddonMessage, self.PREFIX, msg.text, msg.channel, msg.target)
        end
    end
    if #queue == 0 and ticker then
        ticker:Cancel()
        ticker = nil
    end
    local policy = Engine.SharingConsent
    if policy and policy.Drained then policy:Drained() end
    return #queue
end

local function EnsureTicker()
    if ticker or #queue == 0 then return end
    if C_Timer and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(0.25, Engine:Guard("comms send", function() Comms:Pump() end))
    end
end

-- Queue one message. replaceKey: a newer message with the same key replaces
-- one still waiting (so only the latest step update goes out).
function Comms:Send(kind, payload, channel, target, replaceKey)
    if not self:Available() or not channel or not self:Allowed(kind) then return false end
    local policy = Engine.SharingConsent
    local grant = policy and policy:Check(kind,channel,target,payload)
    if policy and not grant then
        if policy.Refused then pcall(policy.Refused, policy, kind, channel) end
        return false
    end
    local text = kind .. ":" .. (payload or "")
    if #text > self.MAX_LEN then return false end
    if replaceKey then
        for _, msg in ipairs(queue) do
            if msg.key == replaceKey then
                msg.text, msg.channel, msg.target, msg.kind, msg.grant = text, channel, target, kind, grant
                return true
            end
        end
    end
    if #queue >= 500 then return false end
    queue[#queue + 1] = { text = text, channel = channel, target = target, key = replaceKey, kind=kind, grant=grant }
    self:Pump()
    EnsureTicker()
    return true
end

function Comms:QueueLength() return #queue end

-- Whether a message of this kind to this audience is still waiting.
function Comms:Queued(kind, channel, target)
    for _, msg in ipairs(queue) do
        if msg.kind == kind and msg.channel == channel and msg.target == target then return true end
    end
    return false
end

-- 9.0 (9259): take back messages of these kinds ({ GA = true }) that are
-- still waiting to go out. Returns how many were dropped. What already went
-- out can't be called back.
function Comms:DropQueued(kinds)
    local n = 0
    for i = #queue, 1, -1 do
        local kind = queue[i].text:match("^(%w+):")
        if kind and kinds[kind] then table.remove(queue, i); n = n + 1 end
    end
    return n
end

-- For tests: forget the queue and the send budget.
function Comms:Reset()
    queue = {}
    tokens = self.BURST
    lastRefill = nil
end

---------------------------------------------------------------------------
-- Long messages: cut into numbered pieces ("<id>^<n>^<total>^<data>").
---------------------------------------------------------------------------
local PIECE = Comms.MAX_LEN - 40
local MAX_PIECES = 200
local incoming = {} -- [sender .. id] = { parts, got, total, started }
local nextId = 0

function Comms:SendLong(kind, data, channel, target)
    if not self:Available() or not channel then return false end
    local total = math.max(1, math.ceil(#data / PIECE))
    if total > MAX_PIECES or #queue + total > 500 then return false end
    nextId = nextId + 1
    local id = ("%x_%x"):format(math.floor(Now()) % 16777216, nextId)
    id = id:gsub("_", "z")
    for n = 1, total do
        local piece = data:sub((n - 1) * PIECE + 1, n * PIECE)
        self:Send(kind, ("%s^%d^%d^%s"):format(id, n, total, piece), channel, target)
    end
    return true, total
end

-- Put a piece in place. Returns the whole text once every piece is in.
function Comms:Collect(sender, payload)
    local id, n, total, data = payload:match("^([%w]+)%^(%d+)%^(%d+)%^(.*)$")
    n, total = tonumber(n), tonumber(total)
    if not id or not n or not total or total < 1 or total > MAX_PIECES or n < 1 or n > total or #id > 24 or #data > PIECE then return nil end
    local now = Now()
    for key, t in pairs(incoming) do
        if now - t.last > 120 or now - t.started > 900 then incoming[key] = nil end
    end
    local key = tostring(sender) .. ":" .. id
    local t = incoming[key]
    if not t then
        -- One transfer at a time from each player.
        for k in pairs(incoming) do
            if k:sub(1, #tostring(sender) + 1) == tostring(sender) .. ":" then incoming[k] = nil end
        end
        -- At most 32 transfers at once. When full, the one heard from least
        -- recently gives way, so a flood can't keep a real route out.
        local count, oldestKey, oldest = 0, nil, nil
        for k, other in pairs(incoming) do
            count = count + 1
            if not oldest or other.last < oldest then oldestKey, oldest = k, other.last end
        end
        if count >= 32 and oldestKey then incoming[oldestKey] = nil end
        t = { parts = {}, got = 0, total = total, started = now, last = now }
        incoming[key] = t
    end
    if t.total ~= total then return nil end
    if t.parts[n] and t.parts[n] ~= data then incoming[key] = nil; return nil end
    if not t.parts[n] then
        t.last = now
        t.parts[n] = data
        t.got = t.got + 1
    end
    if t.got < t.total then return nil end
    incoming[key] = nil
    return table.concat(t.parts)
end

function Comms:CancelTransfers()
    for i = #queue, 1, -1 do if queue[i].text:match("^R:") then table.remove(queue, i) end end
    incoming = {}
end

function Comms:TransferProgress()
    local queued, receiving, total = 0, 0, 0
    for _, msg in ipairs(queue) do if msg.text:match("^R:") then queued = queued + 1 end end
    for _, t in pairs(incoming) do receiving = receiving + t.got; total = total + t.total end
    return queued, receiving, total
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
function Comms:Receive(prefix, text, channel, sender)
    -- Values from a chat event can be secret on newer clients: Plain gives nil.
    prefix, text = Engine.Plain(prefix), Engine.Plain(text)
    channel, sender = Engine.Plain(channel), Engine.Plain(sender)
    if prefix ~= self.PREFIX or type(text) ~= "string" or type(sender) ~= "string" or sender == "" then return end
    if self:IsMe(sender) then return end
    local kind, payload = text:match("^(%w+):(.*)$")
    local fn = kind and handlers[kind]
    if fn and self:Allowed(kind) then fn(payload, self.ShortName(sender), channel) end
end

if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    C_ChatInfo.RegisterAddonMessagePrefix(Comms.PREFIX)
end

local f = AetherGuide:EventFrame("Comms")
AetherGuide.SafeRegister(f, "CHAT_MSG_ADDON")
f:SetScript("OnEvent", Engine:Guard("comms", function(_, _, prefix, text, channel, sender)
    Comms:Receive(prefix, text, channel, sender)
end))
