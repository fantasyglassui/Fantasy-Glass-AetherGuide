-- AetherGuide/ClassAdvice.lua
-- Class advice from the class guides (Dungeons and classes pack): what to
-- skip alone, what to group for, and how to play. The data is
--   guide.advice = { all = { { kind = "skip"|"group"|"play", text = "..." }, ... },
--                    [buildId] = { ... } }
-- where buildId is a talent build's id (TalentOrder.lua). Shown as a few
-- short lines, labelled by kind, the build's own first: on the dashboard's
-- Your build card, in the spec picker (SpecPicker.lua), and with
-- /ag classtips in chat.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local CA = {}
E.ClassAdvice = CA

CA.CARD_LINES = 3   -- lines on the dashboard card
CA.PICKER_LINES = 4 -- lines in the spec picker

CA.LABELS = { skip = L["Skip:"], group = L["Group for:"], play = L["Tip:"] }
CA.COLORS = { skip = "|cffff9966", group = "|cff99ccff", play = "|cff66ff99" }

local function Kind(kind)
    kind = type(kind) == "string" and kind:lower() or nil
    return CA.LABELS[kind] and kind or "play"
end

-- The lines for a build: { { kind, text } }, the build's own first, then
-- the class's. Repeats and empty lines are left out; at most max. Pure.
function CA.Lines(advice, buildId, max)
    local out, seen = {}, {}
    if type(advice) ~= "table" then return out end
    max = tonumber(max) or math.huge
    local function add(list)
        for _, a in ipairs(type(list) == "table" and list or {}) do
            if #out >= max then return end
            local text = type(a) == "table" and a.text or a
            if type(text) == "string" then
                text = text:gsub("^%s+", ""):gsub("%s+$", "")
                if text ~= "" and not seen[text] then
                    seen[text] = true
                    out[#out + 1] = { kind = Kind(type(a) == "table" and a.kind), text = text }
                end
            end
        end
    end
    if buildId ~= nil and buildId ~= "all" then add(advice[buildId]) end
    add(advice.all)
    return out
end

-- "Skip: Alone, skip quests ..." (the label coloured unless plain). Pure.
function CA.Format(line, plain)
    if type(line) ~= "table" then return "" end
    local kind = Kind(line.kind)
    local label = CA.LABELS[kind]
    if not plain then label = CA.COLORS[kind] .. label .. "|r" end
    return label .. " " .. E:PackText(line.text)
end

-- The lines for your class and build (the picked one, or the default),
-- or for buildId. Doesn't load the pack. Empty without advice.
function CA:For(buildId, max)
    local TO = E.TalentOrder
    if not TO then return {} end
    local guide = TO:ClassGuide()
    if not guide or type(guide.advice) ~= "table" then return {} end
    if buildId == nil then
        local spec = TO:Spec(true)
        buildId = spec and spec.id
    end
    return CA.Lines(guide.advice, buildId, max)
end

-- The lines as text, one per line, or nil.
function CA:Text(buildId, max, plain)
    local lines = self:For(buildId, max)
    if #lines == 0 then return nil end
    local out = {}
    for i, line in ipairs(lines) do out[i] = CA.Format(line, plain) end
    return table.concat(out, "\n")
end

E:RegisterSlash("classtips", function()
    local TO = E.TalentOrder
    if TO and TO.Builds then TO:Builds() end -- loads the pack when it can
    local lines = CA:For(nil)
    if #lines == 0 then
        E:Print(L["The class tips come with the Dungeons and classes pack."])
        return
    end
    local spec = TO and TO:Spec(true)
    E:Print(spec and (L["Tips for %s:"]):format(spec.name or spec.id) or L["Class tips:"])
    for _, line in ipairs(lines) do AetherGuide.Out("  " .. CA.Format(line)) end
end, L["tips for your class and build: what to skip, what to group for, how to play"])
