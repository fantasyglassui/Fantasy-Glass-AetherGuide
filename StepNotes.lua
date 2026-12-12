-- AetherGuide/StepNotes.lua
-- Your own step notes and bookmarks (roadmap, 4.0).
--   /ag note <text>    a note on the step you're on, shown under it
--   /ag note           clears that note
--   /ag mark           bookmarks the step you're on (again to remove it)
--   /ag marks          lists your bookmarks; /ag marks <n> jumps to one
-- Notes and bookmarks are kept account-wide, keyed by the step's quest and
-- action where it has one, so they stay on the right step when a route update
-- moves it.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SN = {}
Engine.StepNotes = SN

SN.MAX_NOTE = 200

-- A key for a step that survives route updates. Pure.
function SN.Key(step, idx)
    if type(step) ~= "table" then return nil end
    if step.questId then return ("%s:%s"):format(tostring(step.action or "STEP"), tostring(step.questId)) end
    return "#" .. tostring(idx)
end

local function Store(kind)
    if not AetherGuideDB then return nil end
    AetherGuideDB[kind] = AetherGuideDB[kind] or {}
    return AetherGuideDB[kind]
end

local function GuideTable(kind, guideId, create)
    local t = Store(kind)
    if not t then return nil end
    if create and not t[guideId] then t[guideId] = {} end
    return t[guideId]
end

function SN:GetNote(guide, step, idx)
    local t = guide and GuideTable("stepNotes", guide.id)
    return t and t[SN.Key(step, idx)] or nil
end

function SN:SetNote(guide, step, idx, text)
    local t = GuideTable("stepNotes", guide.id, true)
    if not t then return end
    text = type(text) == "string" and text:gsub("^%s+", ""):gsub("%s+$", "") or ""
    t[SN.Key(step, idx)] = text ~= "" and text:sub(1, SN.MAX_NOTE) or nil
end

function SN:IsMarked(guide, step, idx)
    local t = guide and GuideTable("stepMarks", guide.id)
    return t ~= nil and t[SN.Key(step, idx)] ~= nil
end

function SN:ToggleMark(guide, step, idx)
    local t = GuideTable("stepMarks", guide.id, true)
    if not t then return false end
    local key = SN.Key(step, idx)
    if t[key] then t[key] = nil; return false end
    t[key] = true
    return true
end

-- Bookmarked steps of a guide, in route order: { { idx, step }, ... }
function SN:Marks(guide)
    local out = {}
    local t = guide and GuideTable("stepMarks", guide.id)
    if not t then return out end
    for i, s in ipairs(guide.steps) do
        if t[SN.Key(s, i)] then out[#out + 1] = { idx = i, step = s } end
    end
    return out
end

Engine:RegisterNoteLine("myNote", function(step, guide, idx)
    local parts = {}
    if guide and SN:IsMarked(guide, step, idx) then parts[#parts + 1] = AetherGuide:ThemeText(L["|cffffd966Bookmarked.|r"]) end
    local note = guide and SN:GetNote(guide, step, idx)
    if note then parts[#parts + 1] = AetherGuide:ThemeText(L["|cffb6e3a1Your note:|r "]) .. note end
    if #parts == 0 then return nil end
    return table.concat(parts, " ")
end, 2)

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

local function Current()
    local step, idx, guide = Engine:GetActiveStep()
    if not (step and guide) then Say(L["No guide is active."]) return nil end
    return step, idx, guide
end

local function Redraw()
    local step, idx, guide = Engine:GetActiveStep()
    if guide then Engine:FireEvent("STEP_CHANGED", guide, step, idx) end
end

Engine:RegisterSlash("note", function(rest)
    local step, idx, guide = Current()
    if not step then return end
    SN:SetNote(guide, step, idx, rest)
    Say((rest or ""):match("%S") and L["note saved on this step."] or L["note cleared."])
    Redraw()
end, L["add your own note to the step you're on (/ag note with nothing after it clears it)"])

Engine:RegisterSlash("mark", function()
    local step, idx, guide = Current()
    if not step then return end
    Say(SN:ToggleMark(guide, step, idx) and L["step bookmarked. /ag marks lists your bookmarks."] or L["bookmark removed."])
    Redraw()
end, L["bookmark the step you're on, or remove its bookmark"])

Engine:RegisterSlash("marks", function(rest)
    local guide = Engine:GetActiveGuide()
    if not guide then return Say(L["No guide is active."]) end
    local marks = SN:Marks(guide)
    local n = tonumber((rest or ""):match("%d+"))
    if n then
        local m = marks[n]
        if not m then return Say(L["there's no bookmark with that number."]) end
        Engine:JumpToStep(m.idx)
        return
    end
    if #marks == 0 then return Say(L["no bookmarks in this guide yet. /ag mark bookmarks the step you're on."]) end
    Say(L["your bookmarks (type /ag marks <number> to go there):"])
    for i, m in ipairs(marks) do
        local note = Engine.GetStepNote and Engine:GetStepNote(m.step, guide, m.idx) or m.step.note or ""
        AetherGuide.Out(("  %d. %s"):format(i, (L["Step %d: %s"]):format(m.idx, note)))
    end
end, L["list your bookmarks, or go to one (/ag marks <number>)"])
