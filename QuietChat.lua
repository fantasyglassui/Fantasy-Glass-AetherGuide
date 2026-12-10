-- AetherGuide/QuietChat.lua
-- Chat helpers (5.0; "Quiet chat" before): one switch for all of
-- AetherGuide's chat tips. With it off, nothing AetherGuide (or one of its packs) prints reaches chat,
-- except the answer to an /ag command you typed and the few messages that
-- tell you how to fix something (they go through Quiet:Say).
--
-- How: the game's print goes through a print handler; ours looks at who
-- called print and drops it when the caller is an AetherGuide file. Other
-- add-ons' messages are never touched. Without a print handler (older
-- clients) print itself is wrapped the same way.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Quiet = {}
Engine.QuietChat = Quiet
Quiet.dropped = 0

-- The separate chat switches keep their own values: turning this back on
-- brings back exactly what was on before. The old quietChat key reads and
-- writes this one, the other way round (Registry.lua INVERTED_SETTINGS).
Engine:RegisterSetting({
    key = "chatHelpers", section = "display", default = true,
    label = L["Chat helpers"],
    tooltip = L["AetherGuide's tips and alerts in chat. Turn this off to silence all of them at once; the separate chat settings keep their values. Answers to /ag commands you type still show."],
})

local allow = 0 -- > 0 while a message is allowed through (an /ag command, Say)

function Quiet:On()
    if Engine:GetSetting("chatHelpers") == false then return true end
    return Engine.Streamer ~= nil and Engine.Streamer:On() and Engine.Streamer:Quiet()
end

-- Is this call stack (debugstack text) from one of AetherGuide's files? Pure.
function Quiet.FromUs(stack)
    if type(stack) ~= "string" then return false end
    for line in stack:gmatch("[^\n]+") do
        if not line:find("QuietChat%.lua") then
            if line:find("AddOns[/\\]AetherGuide") then return true end
        end
    end
    return false
end

-- Should a print right now be dropped?
function Quiet:Drop(stack)
    if allow > 0 or not self:On() then return false end
    if self.FromUs(stack) then
        self.dropped = self.dropped + 1
        return true
    end
    return false
end

local function Stack()
    if not debugstack then return nil end
    local ok, s = pcall(debugstack, 2, 12, 0)
    return ok and s or nil
end

-- Run fn with messages allowed through (an answer the player asked for).
function Quiet:Allow(fn, ...)
    allow = allow + 1
    local ok, err = pcall(fn, ...)
    allow = allow - 1
    if not ok then error(err, 0) end
end

-- A message that always shows: how to fix something that's wrong.
function Quiet:Say(msg)
    self:Allow(print, msg)
end

function Quiet:Install()
    if self.installed then return end
    self.installed = true
    if getprinthandler and setprinthandler then
        local old = getprinthandler()
        setprinthandler(function(...)
            if Quiet:Drop(Stack()) then return end
            return old(...)
        end)
    elseif type(print) == "function" then
        local old = print
        print = function(...)
            if Quiet:Drop(Stack()) then return end
            return old(...)
        end
    end
    -- Answers to /ag commands always show.
    if SlashCmdList and type(SlashCmdList.AETHERGUIDE) == "function" then
        local cmd = SlashCmdList.AETHERGUIDE
        SlashCmdList.AETHERGUIDE = function(...) return Quiet:Allow(cmd, ...) end
    end
end

Quiet:Install()
