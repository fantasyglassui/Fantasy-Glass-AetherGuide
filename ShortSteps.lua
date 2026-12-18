-- AetherGuide/ShortSteps.lua
-- Shorter step text (roadmap 4.5 #87): for players who know the route, the
-- text under the step shows one line only, its first sentence, instead of
-- the full note and the extra lines features add under it. The step's name
-- and kind above it, the objectives and the arrow stay as they are; hover
-- the step list or turn the setting off to read everything again.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

local SS = {}
Engine.ShortSteps = SS

function SS:On() return Engine:GetSetting("shortSteps") == true end

-- The first sentence of the first line with words in it. Pure.
function SS.Short(text)
    if type(text) ~= "string" or text == "" then return text end
    local line
    for l in (text .. "\n"):gmatch("([^\n]*)\n") do
        if l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("%S") then line = l; break end
    end
    if not line then return "" end
    line = line:gsub("^%s+", ""):gsub("%s+$", "")
    local first = line:match("^(.-[%.!?])%s") or line
    -- Close a colour left open by the cut.
    local opened = select(2, first:gsub("|c%x%x%x%x%x%x%x%x", ""))
    local closed = select(2, first:gsub("|r", ""))
    if opened > closed then first = first .. "|r" end
    return first
end

-- The tracker's note: shortened as it's written, while the setting is on.
function SS:Hook()
    local p = Engine.trackerParts
    local fs = p and p.noteText
    if not fs or fs.agShortHooked or not fs.SetText then return false end
    local original = fs.SetText
    fs.SetText = function(self, text, ...)
        if SS:On() then text = SS.Short(text) end
        return original(self, text, ...)
    end
    fs.agShortHooked = true
    return true
end

local function Redraw()
    SS:Hook()
    if Engine.RedrawTracker then pcall(Engine.RedrawTracker) end
end

Engine:RegisterSetting({
    key = "shortSteps", section = "display", default = false,
    label = "Short step text",
    tooltip = "Shows one line under each step, its first sentence, for routes you already know. The extra lines under the step are left out too. The step list still has everything.",
    onChange = Redraw,
})

Engine:RegisterCallback("ENGINE_READY", function() SS:Hook() end)
-- The classic tracker is made the first time it is used (UI.lua, 10.0).
Engine:RegisterCallback("CLASSIC_TRACKER_BUILT", function() SS:Hook() end)
