-- Multiplayer sandbox simulator (9.0, 9260): replays add-on messages as if
-- they came from other players, with synthetic damage, delays and repeats,
-- all offline and repeatable from a seed.
--
--   local Sandbox = dofile("tests/group_sandbox.lua")
--   local sb = Sandbox.new({ seed = 7, deliver = function(sender, text, channel) ... end,
--       setTime = function(t) now = t end, start = now })
--   sb:add(0, "Anna", "GA:2^X^ab^10")      -- at 0 seconds after start
--   sb:duplicate(5); sb:delay(4, 120); sb:malform(20)
--   local report = sb:run()                 -- { delivered, errors = { text }, duplicates, malformed }
--
-- deliver is called inside pcall: any error is a failure the test reports.
local Sandbox = {}
Sandbox.__index = Sandbox

function Sandbox.new(opts)
    local self = setmetatable({}, Sandbox)
    self.seed = (opts.seed or 1) % 2147483647
    if self.seed == 0 then self.seed = 1 end
    self.deliver, self.setTime, self.start = opts.deliver, opts.setTime, opts.start or 0
    self.list, self.seq = {}, 0
    return self
end

-- Park-Miller: the same seed gives the same run on every machine.
function Sandbox:rand(n)
    self.seed = (self.seed * 16807) % 2147483647
    return (self.seed % n) + 1
end

function Sandbox:add(at, sender, text, channel, tag)
    self.seq = self.seq + 1
    self.list[#self.list + 1] = { at = at, sender = sender, text = text, channel = channel or "PARTY", seq = self.seq, tag = tag }
    return self.list[#self.list]
end

-- count copies of random messages, each a little later (or at once).
function Sandbox:duplicate(count)
    local base = #self.list
    for _ = 1, count do
        if base == 0 then return end
        local m = self.list[self:rand(base)]
        self:add(m.at + self:rand(30) - 1, m.sender, m.text, m.channel, "duplicate")
    end
end

-- count random messages held back up to maxDelay seconds (they may now
-- arrive after messages sent later).
function Sandbox:delay(count, maxDelay)
    for _ = 1, count do
        if #self.list == 0 then return end
        local m = self.list[self:rand(#self.list)]
        m.at = m.at + self:rand(maxDelay)
        m.delayed = true
    end
end

local JUNK = { "^", "~", ":", ",", ";", "|", "\0", "\255", "%", "nan", "-1", "1e309", "99999999999", "", " ", "\n", "|T:0|t", "\195" }

Sandbox.MUTATORS = {
    function(sb, t) return t:sub(1, sb:rand(#t)) end,                                   -- cut short
    function(sb, t) local i = sb:rand(#t); return t:sub(1, i - 1) .. JUNK[sb:rand(#JUNK)] .. t:sub(i + 1) end, -- one byte replaced
    function(sb, t) local i = sb:rand(#t); return t:sub(1, i) .. JUNK[sb:rand(#JUNK)] .. t:sub(i + 1) end,     -- junk put in
    function(sb, t) return (t:gsub("^(%w+:)%d+", "%1" .. ({ "0", "9", "999", "-2", "x" })[sb:rand(5)])) end,  -- another format
    function(sb, t) return (t:gsub("^(%w+:%d+%^%u%^)%w+%^", "%1")) end,                  -- the id left out
    function(sb, t) return (t:gsub("%d+", function() return JUNK[11 + sb:rand(3)] end)) end, -- numbers broken
    function(sb, t) return t .. string.rep("A", 200 + sb:rand(200)) end,                 -- too long
    function(sb, t) return (t:gsub("%^.*$", "^")) end,                                    -- body gone
    function(sb, t) return (t:gsub("^%w+:", "") ) end,                                    -- no kind
}

-- count damaged copies of random messages.
function Sandbox:malform(count)
    local base = #self.list
    for _ = 1, count do
        if base == 0 then return end
        local m = self.list[self:rand(base)]
        local fn = Sandbox.MUTATORS[self:rand(#Sandbox.MUTATORS)]
        local text = fn(self, m.text)
        if text ~= m.text then self:add(m.at + self:rand(20), m.sender, text, m.channel, "malformed") end
    end
end

-- Deliver everything in time order (ties: the order they were added).
function Sandbox:run()
    table.sort(self.list, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.seq < b.seq end)
    local report = { delivered = 0, errors = {}, duplicates = 0, malformed = 0, delayed = 0 }
    for _, m in ipairs(self.list) do
        if self.setTime then self.setTime(self.start + m.at) end
        local ok, err = pcall(self.deliver, m.sender, m.text, m.channel)
        report.delivered = report.delivered + 1
        if m.tag == "duplicate" then report.duplicates = report.duplicates + 1 end
        if m.tag == "malformed" then report.malformed = report.malformed + 1 end
        if m.delayed then report.delayed = report.delayed + 1 end
        if not ok then report.errors[#report.errors + 1] = ("%s from %s: %s"):format(m.text:sub(1, 60), m.sender, tostring(err)) end
    end
    return report
end

return Sandbox
