-- AetherGuide/StepTips.lua
-- Community step tips (roadmap #297): tips players leave on a step for
-- other AetherGuide users in their guild and group, shown under the note.
--   /ag tip <text>      leave a tip on the step you're on (sent to your
--                       guild and group; /ag tip alone takes yours back)
--   /ag tips            the tips on this step
--   /ag tips mute <name> / unmute <name>   hide someone's tips
-- Tips travel only over the game's add-on channel, between guildmates and
-- group members; there's no web service. When you start a guide, your guild
-- and group are asked for their tips on it. Tips are kept account-wide,
-- keyed like step notes so they stay on the right step after route updates.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Social = Engine.Social
if not Social then return end

local Tips = {}
Engine.StepTips = Tips

Tips.MAX_TEXT = 140
Tips.PER_STEP = 5       -- tips kept per step
Tips.SHOWN = 2          -- shown under the note
Tips.ANSWER = 15        -- our own tips sent when someone asks about a guide
Tips.FROM = { GUILD = true, PARTY = true, RAID = true, INSTANCE_CHAT = true }

Engine:RegisterSetting({
    key = "stepTips", section = "party",
    label = "Step tips from your guild and group",
    tooltip = "Show tips guildmates and group members left on a step under its note, and share yours with /ag tip. Stays inside the game.",
    default = true,
})

local function On() return Engine:GetSetting("stepTips") and true or false end
local function Now() return (time and time()) or os.time() end
local Say = Social.Say

local function Key(step, idx)
    local SN = Engine.StepNotes
    if SN and SN.Key then return SN.Key(step, idx) end
    return "#" .. tostring(idx)
end
Tips.Key = Key

-- Redraw the tracker (the same way step notes do).
local function Redraw()
    local step, idx, guide = Engine:GetActiveStep()
    if guide then Engine:FireEvent("STEP_CHANGED", guide, step, idx) end
end

local function Store()
    if not AetherGuideDB then return {} end
    AetherGuideDB.communityTips = AetherGuideDB.communityTips or {}
    return AetherGuideDB.communityTips
end

local function Muted()
    if not AetherGuideDB then return {} end
    AetherGuideDB.communityTipsMuted = AetherGuideDB.communityTipsMuted or {}
    return AetherGuideDB.communityTipsMuted
end

---------------------------------------------------------------------------
-- Keeping tips (pure on the table it's given; tested)
---------------------------------------------------------------------------
-- One tip per author per step (a new one replaces theirs); newest first;
-- at most PER_STEP, keeping our own. Returns true if it changed anything.
function Tips.Put(list, from, text, at, mine)
    for i, t in ipairs(list) do
        if t.from == from then
            if t.text == text then return false end
            table.remove(list, i)
            break
        end
    end
    table.insert(list, 1, { from = from, text = text, at = at, mine = mine or nil })
    while #list > Tips.PER_STEP do
        local drop = #list
        for i = #list, 1, -1 do if not list[i].mine then drop = i; break end end
        table.remove(list, drop)
    end
    return true
end

function Tips:List(guideId, key, create)
    local s = Store()
    if create and not s[guideId] then s[guideId] = {} end
    local g = s[guideId]
    if not g then return nil end
    if create and not g[key] then g[key] = {} end
    return g[key]
end

function Tips:Add(guideId, key, from, text, mine)
    text = Social.Clean(text, self.MAX_TEXT)
    if text == "" or not guideId or not key then return false end
    return Tips.Put(self:List(guideId, key, true), from, text, Now(), mine)
end

function Tips:Remove(guideId, key, from)
    local list = self:List(guideId, key)
    for i, t in ipairs(list or {}) do
        if t.from == from then table.remove(list, i); return true end
    end
    return false
end

-- Tips to show for a step: not muted, newest first.
function Tips:For(guideId, key)
    local out, muted = {}, Muted()
    for _, t in ipairs(self:List(guideId, key) or {}) do
        if not muted[t.from] then out[#out + 1] = t end
    end
    return out
end

---------------------------------------------------------------------------
-- Sending and hearing
---------------------------------------------------------------------------
local function Channels()
    local out = {}
    if Social:InGuild() then out[#out + 1] = "GUILD" end
    local group = Engine.Comms and Engine.Comms:GroupChannel()
    if group then out[#out + 1] = group end
    return out
end

function Tips:Send(guideId, key, text)
    local sentAny = false
    for _, ch in ipairs(Channels()) do
        sentAny = Social:Send("TP", { "1", guideId, key, text }, ch) or sentAny
    end
    return sentAny
end

local asked = {}   -- guides we asked about this session
local answered = {} -- [guideId] = time we last answered
function Tips:Ask(guideId)
    if not On() or not guideId or asked[guideId] then return false end
    asked[guideId] = true
    for _, ch in ipairs(Channels()) do Social:Send("TPQ", { "1", guideId }, ch) end
    return true
end

function Tips:Answer(guideId, channel)
    local clock = (GetTime and GetTime()) or 0
    if answered[guideId] and clock - answered[guideId] < 60 then return 0 end
    answered[guideId] = clock
    local n = 0
    for key, list in pairs(Store()[guideId] or {}) do
        for _, t in ipairs(list) do
            if t.mine and n < self.ANSWER then
                n = n + 1
                Social:Send("TP", { "1", guideId, key, t.text }, channel)
            end
        end
    end
    return n
end

Social:Register("TP", function(f, sender)
    if not On() or f[1] ~= "1" or Muted()[sender] then return end
    local guideId, key, text = f[2], f[3], f[4]
    if not (guideId and guideId:match("^[%w_%-]+$") and key and #key <= 40) then return end
    local changed
    if Social.Clean(text) == "" then changed = Tips:Remove(guideId, key, sender) -- they took it back
    else changed = Tips:Add(guideId, key, sender, text) end
    if changed then
        local _, idx, guide = Engine:GetActiveStep()
        if guide and guide.id == guideId and Key(guide.steps[idx], idx) == key then Redraw() end
    end
end, Tips.FROM)

Social:Register("TPQ", function(f, sender, channel)
    if not On() or f[1] ~= "1" or not f[2] then return end
    local guideId = f[2]
    -- Only guides we have tips for, and one answer a minute per guide and channel.
    if not (guideId:match("^[%w_%-]+$") and #guideId <= 60 and next(Store()[guideId] or {})) then return end
    Social.Answer("TPQ:" .. guideId .. ":" .. tostring(channel), function() Tips:Answer(guideId, channel) end)
end, Tips.FROM)

Engine:RegisterCallback("STEP_CHANGED", function(guide)
    if guide and guide.id then Social.After(5, function() Tips:Ask(guide.id) end) end
end)

---------------------------------------------------------------------------
-- Under the note, and the commands
---------------------------------------------------------------------------
function Tips:NoteLine(step, guide, idx)
    if not (On() and guide and step) then return nil end
    local list = self:For(guide.id, Key(step, idx))
    if #list == 0 then return nil end
    local lines = {}
    for i = 1, math.min(self.SHOWN, #list) do
        local t = list[i]
        lines[#lines + 1] = AetherGuide:ThemeText("|cff99ccff") .. (t.mine and L["Your tip: %s"] or (L["Tip from %s: %s"])):format(
            t.mine and t.text or t.from, t.text) .. "|r"
    end
    if #list > self.SHOWN then lines[#lines + 1] = (L["%d more tips: /ag tips"]):format(#list - self.SHOWN) end
    return table.concat(lines, "\n")
end
Engine:RegisterNoteLine("stepTips", function(step, guide, idx) return Tips:NoteLine(step, guide, idx) end, 79)

Engine:RegisterSlash("tip", function(rest)
    local step, idx, guide = Engine:GetActiveStep()
    if not (guide and step) then return Say(L["No guide is active."]) end
    local key, me = Key(step, idx), Social:Me() or "?"
    local text = Social.Clean(rest, Tips.MAX_TEXT)
    if text == "" then
        if Tips:Remove(guide.id, key, me) then
            Tips:Send(guide.id, key, "")
            Redraw()
            return Say(L["your tip on this step is gone (guildmates who have it keep their copy)."])
        end
        return Say(L["type /ag tip <text> to leave a tip on this step for your guild and group."])
    end
    Tips:Add(guide.id, key, me, text, true)
    Redraw()
    if Tips:Send(guide.id, key, text) then
        Say(L["tip saved and shared with your guild and group."])
    else
        Say(L["tip saved. It's shared when you're in a guild or group."])
    end
end, "leave a tip on the step you're on for your guild and group (/ag tip alone takes it back)")

Engine:RegisterSlash("tips", function(rest)
    local cmd, name = (rest or ""):match("^%s*(%S*)%s*(%S*)")
    cmd = (cmd or ""):lower()
    if (cmd == "mute" or cmd == "unmute") and name ~= "" then
        name = name:sub(1, 1):upper() .. name:sub(2):lower()
        Muted()[name] = cmd == "mute" or nil
        return Say((cmd == "mute" and L["%s's tips are hidden."] or L["%s's tips show again."]):format(name))
    end
    local step, idx, guide = Engine:GetActiveStep()
    if not (guide and step) then return Say(L["No guide is active."]) end
    local list = Tips:For(guide.id, Key(step, idx))
    if #list == 0 then return Say(L["no tips on this step yet. Leave one with /ag tip <text>."]) end
    Say(L["tips on this step, newest first:"])
    for _, t in ipairs(list) do
        AetherGuide.Out(("  %s: %s%s"):format(t.from, t.text, date and t.at and (" (" .. date("%b %d", t.at) .. ")") or ""))
    end
end, "the tips your guild and group left on this step (/ag tips mute <name> hides someone's)")
