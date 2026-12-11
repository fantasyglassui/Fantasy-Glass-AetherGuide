-- AetherGuide/MailReminder.lua
-- Mail reminder (4.0). When the game says you have new mail and you walk
-- past a mailbox, AetherGuide tells you. Mailboxes come from QuestieDB
-- (AetherGuide_Guidance, which knows only some of them) and from every
-- mailbox you open, saved for all your characters.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local MR = {}
Engine.MailReminder = MR

MR.NEAR = 30         -- yards: the mailbox is right here
MR.AGAIN = 10 * 60   -- seconds before reminding again
MR.SAME = 10         -- yards: a mailbox you open this close to a known one is that one

Engine:RegisterSetting({
    key = "mailReminder", section = "travel", default = true,
    label = "Mail reminder",
    tooltip = "When you have new mail and walk past a mailbox, say so. Mailboxes you open are remembered.",
})

-- Known mailboxes on a map: { {x, y}, ... } in 0-1.
function MR:Boxes(map)
    local out = {}
    local d = G:Data()
    local list = d and d.mailboxes and d.mailboxes[map]
    if list then for i = 1, #list - 1, 2 do out[#out + 1] = { list[i] / 100, list[i + 1] / 100 } end end
    for _, p in ipairs(G:Learned("mailboxes")[map] or {}) do out[#out + 1] = { p[1], p[2] } end
    return out
end

-- A mailbox was opened here: remember it.
function MR:Opened()
    local map, x, y = G.MyMapPoint()
    if not map then return false end
    local w, h = G.MapYards(map)
    for _, b in ipairs(self:Boxes(map)) do
        if w and math.sqrt(((b[1] - x) * w) ^ 2 + ((b[2] - y) * h) ^ 2) <= self.SAME then return false end
    end
    local learned = G:Learned("mailboxes")
    learned[map] = learned[map] or {}
    table.insert(learned[map], { x, y })
    return true
end

-- The nearest known mailbox in yards, or nil.
function MR:Nearest()
    local map, x, y = G.MyMapPoint()
    if not map then return nil end
    local w, h = G.MapYards(map)
    if not w then return nil end
    local best
    for _, b in ipairs(self:Boxes(map)) do
        local d = math.sqrt(((b[1] - x) * w) ^ 2 + ((b[2] - y) * h) ^ 2)
        if not best or d < best then best = d end
    end
    return best
end

local lastSaid = -math.huge
function MR:Check(now)
    now = now or G.Now()
    if not Engine:GetSetting("mailReminder") or not (HasNewMail and HasNewMail()) then return false end
    if now - lastSaid < self.AGAIN then return false end
    local d = self:Nearest()
    if d and d <= self.NEAR then
        lastSaid = now
        G.Say(L["you have mail, and there's a mailbox right here."])
        return true
    end
    return false
end

local events = AetherGuide:EventFrame("MailReminder")
AetherGuide.SafeRegister(events, "MAIL_SHOW")
events:SetScript("OnEvent", Engine:Guard("mailReminder", function()
    MR:Opened()
    lastSaid = G.Now() -- you're at the mailbox already
end))
Engine:RegisterNavigationTask("mailReminder", 2, function() return Engine:GetSetting("mailReminder") ~= false and HasNewMail and HasNewMail() end, function() MR:Check() end)
