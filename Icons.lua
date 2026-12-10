-- AetherGuide/Icons.lua
-- One icon set (roadmap 4.0, "Same icons everywhere" and "Screen reader
-- friendly text"): every picture AetherGuide shows in the tracker, the arrow,
-- menus and windows comes from this table, so the same thing always looks
-- the same. Each icon also has a plain word, used wherever text is copied,
-- read aloud or shown instead of the picture ("Words instead of icons").
--
-- Loaded before Theme.lua and UI.lua, which use it while they build.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Icons = {}
Engine.Icons = Icons

-- name -> { path, word }. Game textures only: nothing here is branded art.
Icons.SET = {
    accept   = { path = "Interface\\GossipFrame\\AvailableQuestIcon", word = "Quest to accept" },
    turnin   = { path = "Interface\\GossipFrame\\ActiveQuestIcon", word = "Quest to turn in" },
    arrow    = { path = "Interface\\Minimap\\MinimapArrow", word = "Direction arrow" },
    arrived  = { path = "Interface\\RaidFrame\\ReadyCheck-Ready", word = "You're there" },
    item     = { path = "Interface\\Icons\\INV_Misc_QuestionMark", word = "Quest item" },
    settings = { path = "Interface\\Icons\\INV_Misc_Gear_01", word = "Settings" },
    collapse = { path = "Interface\\Buttons\\UI-MinusButton-Up", word = "Make smaller" },
    expand   = { path = "Interface\\Buttons\\UI-PlusButton-Up", word = "Make bigger" },
    resize   = { path = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up", word = "Drag to resize" },
    resizeHi = { path = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight", word = "Drag to resize" },
    resizeDown = { path = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down", word = "Drag to resize" },
    questmob = { path = "Interface\\TargetingFrame\\PortraitQuestBadge", word = "Needed for a quest" },
    -- Step text icons (4.5): what a quest objective asks of you.
    kill     = { path = "Interface\\Cursor\\Attack", word = "Kill" },
    loot     = { path = "Interface\\Cursor\\Pickup", word = "Loot" },
    use      = { path = "Interface\\Cursor\\Interact", word = "Use" },
    talk     = { path = "Interface\\Cursor\\Speak", word = "Talk" },
}

-- The texture path for an icon (nil for an unknown name).
function Icons.Path(name)
    local i = Icons.SET[name]
    return i and i.path or nil
end

-- The plain word for an icon, translated.
function Icons.Word(name)
    local i = Icons.SET[name]
    return i and L[i.word] or nil
end

function Icons:WordsOn()
    return Engine.GetSetting and Engine:GetSetting("iconWords") == true
end

-- Inline icon for text: |T...|t, or "[word]" with "Words instead of icons" on.
function Icons:Markup(name, size, yOffset)
    local i = self.SET[name]
    if not i then return "" end
    if self:WordsOn() then return "[" .. L[i.word] .. "] " end
    size = size or 15
    return ("|T%s:%d:%d:0:%d|t "):format(i.path, size, size, yOffset or -1)
end

-- Every |T...|t in text becomes its word in brackets (or goes, when it isn't
-- one of ours), colour codes and links go: text a voice or a copy can use.
local byPath
function Icons.PlainText(text)
    if type(text) ~= "string" then return "" end
    if not byPath then
        byPath = {}
        for _, i in pairs(Icons.SET) do byPath[i.path:lower()] = i.word end
    end
    text = text:gsub("|T(.-)|t", function(spec)
        local path = (spec:match("^([^:]+)") or ""):lower()
        local word = byPath[path]
        return word and ("[" .. L[word] .. "] ") or ""
    end)
    text = text:gsub("|A.-|a", "")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = text:gsub("|H.-|h(.-)|h", "%1")
    text = text:gsub("[ \t]+", " ")
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end
Engine.PlainText = Icons.PlainText

Engine:RegisterSetting({
    key = "iconWords", section = "display", default = false,
    label = "Words instead of icons",
    tooltip = "Write what an icon means instead of showing it, in the tracker and in copied text.",
    onChange = function()
        if Engine.RedrawTracker then Engine.RedrawTracker() end
    end,
})
