-- AetherGuide/GuildRoutes.lua
-- Shared guild routes (roadmap #199): officers push a route or a step to
-- everyone in the guild.
--   /ag gpush step    asks guildmates to go to the step you're on, in the
--                     guide you're on (they need that guide: pack guides
--                     are never sent)
--   /ag gpush route   sends the route you made yourself (route editor) to
--                     the guild; for any other guide it pushes the step
--   /ag gpush yes     takes the last push you were offered
-- Guildmates are always asked first, and pushes are only taken from
-- officers (Social.lua). Nothing leaves the game.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Social = Engine.Social
if not Social then return end

local GR = {}
Engine.GuildRoutes = GR

Engine:RegisterSetting({
    key = "guildPushes", section = "party",
    label = "Steps your guild's officers push",
    tooltip = "When a guild officer pushes a guide step to the guild, review it under Group adventures.",
    default = true,
})

local function On() return Engine:GetSetting("guildPushes") and true or false end
local Say = Social.Say

-- A step key that survives route updates (the same one step notes use).
function GR.Key(step, idx)
    local SN = Engine.StepNotes
    if SN and SN.Key then return SN.Key(step, idx) end
    if type(step) == "table" and step.questId then return ("%s:%s"):format(tostring(step.action or "STEP"), tostring(step.questId)) end
    return "#" .. tostring(idx)
end

-- Where a pushed step is in our copy of the guide: by key, else by number.
function GR.Find(guide, key, idx)
    for i, s in ipairs(guide and guide.steps or {}) do
        if key and key:sub(1, 1) ~= "#" and GR.Key(s, i) == key then return i end
    end
    if guide and idx and guide.steps[idx] then return idx end
    return nil
end

function GR:PushStep()
    local step, idx, guide = Engine:GetActiveStep()
    if not (guide and idx) then return false, L["No guide is active."] end
    local note = Engine.DescribeStep and select(2, pcall(Engine.DescribeStep, Engine, step)) or step and step.note
    if type(note) ~= "string" then note = step and step.note or "" end
    -- 11.0: the officer asked to push this step (SharingConsent.lua). It is
    -- the player's own send, not the "Steps your guild's officers push"
    -- option, which is about receiving them.
    if Engine.SharingConsent then Engine.SharingConsent:Act({ "GW" }, "GUILD") end
    local sent = Social:Send("GW", { "1", guide.id, GR.Key(step, idx), idx, Social.Clean(guide.title, 50), Social.Clean(note, 80) }, "GUILD", "guildPush")
    if not sent then return false, L["couldn't push your step to the guild: nothing was sent."] end
    return true
end

GR.offer = nil -- { sender, guideId, idx, title }

function GR:Accept()
    local o = self.offer
    self.offer = nil
    if not o then return false end
    local guide = Engine:GetGuide(o.guideId)
    local idx = guide and GR.Find(guide, o.key, o.idx)
    if not idx then Say(L["you don't have that guide, or the step isn't in it."]) return false end
    Engine:SelectGuide(o.guideId, idx)
    Say((L["went to step %d of %s."]):format(idx, guide.title or o.title))
    return true
end

function GR:Offered(sender, f)
    local x=Engine.ConnectedTrip and Engine.ConnectedTrip.expedition
    if x then
        if x:Receive(sender,f) then Say(L["Guild checkpoint available in Group adventures. Review with /ag journey trip group."]) end
        return
    end
    local guideId, key, idx, title, note = f[2], f[3], tonumber(f[4]), f[5], f[6]
    if not guideId or guideId == "" then return end
    local guide = Engine:GetGuide(guideId)
    if not guide then
        Say((L["%s pushed a step of %s to the guild, but you don't have that guide."]):format(sender, title ~= "" and title or guideId))
        return
    end
    local at = GR.Find(guide, key, idx)
    if not at then return end
    local _, myIdx, myGuide = Engine:GetActiveStep()
    if myGuide and myGuide.id == guideId and myIdx == at then return end -- already there
    self.offer = { sender = sender, guideId = guideId, key = key, idx = idx, title = title }
    local text = (L["%s (officer) asks the guild to go to step %d of %s: %s. Go there?"]):format(sender, at, guide.title or title, note ~= "" and note or "")
    if StaticPopup_Show and StaticPopupDialogs then
        StaticPopupDialogs.AETHERGUIDE_GUILD_PUSH = StaticPopupDialogs.AETHERGUIDE_GUILD_PUSH or {
            text = "%s", button1 = L["Go there"], button2 = L["No thanks"],
            OnAccept = function() GR:Accept() end, OnCancel = function() GR.offer = nil end,
            timeout = 60, whileDead = true, hideOnEscape = true, preferredIndex = 3,
        }
        StaticPopup_Show("AETHERGUIDE_GUILD_PUSH", text)
    else
        Say(text .. " " .. L["Type /ag gpush yes."])
    end
end

Social:Register("GW", function(f, sender)
    if not On() or f[1] ~= "1" or not Social:IsOfficer(sender) then return end
    if InCombatLockdown and InCombatLockdown() then return end
    GR:Offered(sender, f)
end)

Engine:RegisterSlash("gpush", function(rest)
    local cmd = ((rest or ""):match("^%s*(%S*)") or ""):lower()
    if cmd == "yes" then
        if not GR:Accept() and not GR.offer then return end
        return
    end
    if not Social:InGuild() then return Say(L["You're not in a guild."]) end
    if cmd ~= "step" and cmd ~= "route" then
        return Say(L["type /ag gpush step (the step you're on) or /ag gpush route (a route you made)."])
    end
    if not Social:IsOfficer() then return Say(L["only guild officers can do that."]) end
    local guide = Engine:GetActiveGuide()
    local Ed = Engine.RouteEditor
    if cmd == "route" and guide and Ed and Ed.IsOwn and Ed:IsOwn(guide.id) then
        local ok, res = Ed:Send(guide, "guild")
        return Say(ok and (L["sent %s to the guild. Guildmates are asked before it's added."]):format(guide.title or "?") or tostring(res))
    elseif cmd == "route" then
        Say(L["only routes you made can be sent; pushing the step you're on instead."])
    end
    local ok, err = GR:PushStep()
    Say(ok and L["pushed your step to the guild. Guildmates with this guide are asked to go there."] or err)
end, "officers: push the step you're on, or a route you made, to the guild")
