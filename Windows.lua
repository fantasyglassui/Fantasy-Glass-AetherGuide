-- AetherGuide/Windows.lua
-- Reset one window (roadmap, 4.0): /ag reset <part> puts back just one
-- thing instead of everything (/ag reset alone still resets the tracker and
-- the minimap button together).
--   /ag reset tracker   place and size
--   /ag reset arrow     place and size
--   /ag reset minimap   the minimap button
--   /ag reset windows   every other AetherGuide window's place
--   /ag reset check     which open AetherGuide windows cover each other (9264)
--   /ag reset layout    every window back to its usual place, with undo
--   /ag reset undo      the places from before /ag reset layout
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

local PARTS = {
    tracker = function()
        if Engine.ResetTrackerLayout then Engine.ResetTrackerLayout() end
        return L["tracker moved back and set to its normal size."]
    end,
    arrow = function()
        if Engine.ResetArrowPosition then Engine:ResetArrowPosition() end
        if Engine.ArrowWindow and Engine.ArrowWindow.SetScale then Engine.ArrowWindow:SetScale(1) end
        return L["arrow moved back to the middle of the screen at its normal size."]
    end,
    minimap = function()
        if Engine.ResetMinimapButton then Engine.ResetMinimapButton() end
        return L["minimap button put back and shown."]
    end,
    windows = function()
        if AetherGuideDB then AetherGuideDB.panels = nil end
        return L["the other windows go back to their places the next time they open (or after /reload)."]
    end,
}

---------------------------------------------------------------------------
-- Layout check (9.0 9264): AetherGuide's windows that cover each other.
--   /ag reset check     which of its open windows overlap
--   /ag reset layout    every window back to its usual place, kept so
--   /ag reset undo      puts back the places from before the reset
-- Only AetherGuide's own windows are looked at, never the game's.
---------------------------------------------------------------------------
local WL = {}
Engine.WindowLayout = WL
WL.MIN_SHARE = 0.15      -- this much of the smaller window covered counts as overlapping
WL.SAVED = { "point", "size", "arrowPoint", "arrowScale", "panels" }

-- The windows to look at: { { id, label, frame } } for those made so far.
function WL.Windows()
    local out = {}
    local function Add(id, label, f) if f then out[#out + 1] = { id = id, label = label, frame = f } end end
    Add("tracker", L["Tracker"], _G.AetherGuideTrackerFrame)
    Add("arrow", L["Arrow"], Engine.ArrowWindow and Engine.ArrowWindow.frame)
    Add("dashboard", L["Dashboard"], _G.AetherGuideDashboard)
    Add("sidepanel", L["Side panel"], _G.AetherGuideSidePanel)
    for _, w in ipairs(Engine.Panels and Engine.Panels.made or {}) do
        Add("panel:" .. tostring(w.key or w.title), tostring(w.title or w.key or "?"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), w.frame)
    end
    return out
end

-- A shown window's place on the screen: { l, b, w, h } or nil.
function WL.Rect(f)
    if not (f and f.IsShown and f:IsShown()) then return nil end
    local l, b = f.GetLeft and f:GetLeft(), f.GetBottom and f:GetBottom()
    local w, h = f.GetWidth and f:GetWidth(), f.GetHeight and f:GetHeight()
    l, b, w, h = tonumber(l), tonumber(b), tonumber(w), tonumber(h)
    if not (l and b and w and h) or w <= 0 or h <= 0 then return nil end
    local s = tonumber(f.GetEffectiveScale and f:GetEffectiveScale()) or 1
    return { l = l * s, b = b * s, w = w * s, h = h * s }
end

-- Pairs of rects that overlap by at least minShare of the smaller one:
-- { { a = i, b = j, area, share } }, most covered first. Pure.
function WL.Overlaps(rects, minShare)
    minShare = minShare or WL.MIN_SHARE
    local out = {}
    for i = 1, #rects do
        for j = i + 1, #rects do
            local a, b = rects[i], rects[j]
            if a and b then
                local x = math.min(a.l + a.w, b.l + b.w) - math.max(a.l, b.l)
                local y = math.min(a.b + a.h, b.b + b.h) - math.max(a.b, b.b)
                if x > 0 and y > 0 then
                    local area = x * y
                    local share = area / math.min(a.w * a.h, b.w * b.h)
                    if share >= minShare then out[#out + 1] = { a = i, b = j, area = area, share = share } end
                end
            end
        end
    end
    table.sort(out, function(p, q) if p.share ~= q.share then return p.share > q.share end; return p.a < q.a end)
    return out
end

-- The open windows that overlap now: { { first, second, share } } (labels).
function WL:Check()
    local wins, rects, list = self.Windows(), {}, {}
    for _, w in ipairs(wins) do
        local r = WL.Rect(w.frame)
        if r then rects[#rects + 1] = r; list[#list + 1] = w end
    end
    local out = {}
    for _, o in ipairs(WL.Overlaps(rects)) do
        local a, b = list[o.a], list[o.b]
        -- The side panel sits beside the tracker on purpose.
        if not ((a.id == "tracker" and b.id == "sidepanel") or (a.id == "sidepanel" and b.id == "tracker")) then
            out[#out + 1] = { first = a.label, second = b.label, share = o.share, ids = { a.id, b.id } }
        end
    end
    return out
end

local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
end

-- Put every window back where it starts, keeping the places it had so
-- WL:Undo can put them back. Returns the places kept.
function WL:Reset()
    local db = AetherGuideDB
    if type(db) ~= "table" then return nil end
    local kept = {}
    for _, k in ipairs(WL.SAVED) do kept[k] = Copy(db[k]) end
    db.layoutUndo = { at = (time and time()) or os.time(), values = kept }
    if Engine.ResetTrackerLayout then pcall(Engine.ResetTrackerLayout) end
    if Engine.ResetArrowPosition then pcall(Engine.ResetArrowPosition, Engine) end
    if Engine.ArrowWindow and Engine.ArrowWindow.SetScale then pcall(Engine.ArrowWindow.SetScale, Engine.ArrowWindow, 1) end
    db.panels = nil
    self:Place()
    return kept
end

-- Put the windows where the saved places say (after a reset or an undo).
function WL:Place()
    local P = Engine.Panels
    for _, w in ipairs(P and P.made or {}) do
        if P.RestorePosition then pcall(P.RestorePosition, w.frame, w.key, w.point) end
    end
    local dash = _G.AetherGuideDashboard
    if dash and dash.ClearAllPoints then
        local saved = AetherGuideDB and AetherGuideDB.panels and AetherGuideDB.panels.dashboard
        dash:ClearAllPoints()
        if type(saved) == "table" and saved[1] then
            dash:SetPoint(saved[1], UIParent, saved[2] or saved[1], tonumber(saved[3]) or 0, tonumber(saved[4]) or 0)
        else
            dash:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
        end
    end
end

function WL:CanUndo()
    local u = AetherGuideDB and AetherGuideDB.layoutUndo
    return type(u) == "table" and type(u.values) == "table"
end

-- The places from before the last reset, back. True when there was one.
function WL:Undo()
    if not self:CanUndo() then return false end
    local db = AetherGuideDB
    local kept = db.layoutUndo.values
    for _, k in ipairs(WL.SAVED) do db[k] = Copy(kept[k]) end
    db.layoutUndo = nil
    local tracker = _G.AetherGuideTrackerFrame
    local p = db.point
    if tracker and type(p) == "table" and #p == 5 then
        tracker:ClearAllPoints()
        tracker:SetPoint(p[1], UIParent, p[3], p[4], p[5])
    end
    if tracker and type(db.size) == "table" and tonumber(db.size.w) and tonumber(db.size.h) then
        tracker:SetSize(tonumber(db.size.w), tonumber(db.size.h))
    end
    if Engine.ApplyCompactMode then pcall(Engine.ApplyCompactMode) end
    local AW = Engine.ArrowWindow
    if AW and AW.Restore then pcall(AW.Restore, AW) end
    self:Place()
    return true
end

-- The lines /ag reset check prints.
function WL:CheckLines()
    local list = self:Check()
    if #list == 0 then return { L["none of AetherGuide's open windows cover each other."] } end
    local out = { L["these AetherGuide windows cover each other:"] }
    for _, o in ipairs(list) do
        out[#out + 1] = "  " .. (L["%s and %s (%d%% of the smaller one)"]):format(o.first, o.second, math.floor(o.share * 100 + 0.5))
    end
    out[#out + 1] = "  " .. L["Drag one aside, or /ag reset layout puts them all back (/ag reset undo puts them back again)."]
    return out
end

PARTS.check = function()
    local lines = WL:CheckLines()
    for i = 2, #lines do AetherGuide.Out(lines[i]) end
    return lines[1]
end
PARTS.layout = function()
    WL:Reset()
    return L["every window moved back to its usual place. /ag reset undo puts them back where they were."]
end
PARTS.undo = function()
    if WL:Undo() then return L["the windows are back where they were before the reset."] end
    return L["there's no layout reset to undo."]
end

function Engine.ResetPart(part)
    local fn = PARTS[part]
    if not fn then
        return Say(L["/ag reset tracker, arrow, minimap or windows puts back just that; /ag reset check finds windows that cover each other, /ag reset layout puts them all back and /ag reset undo undoes that; /ag reset alone resets the tracker and minimap button."])
    end
    Say(fn())
end

-- In the settings, under Look: check, reset and undo.
Engine:RegisterSettingAction({ id = "layoutCheck", section = "look", label = "Windows that cover each other",
    tooltip = "Checks whether AetherGuide's open windows overlap, and says which.", button = "Check",
    run = function() for _, line in ipairs(WL:CheckLines()) do Say(line) end end })
Engine:RegisterSettingAction({ id = "layoutReset", section = "look", label = "Put every window back",
    tooltip = "Moves the tracker, the arrow and every AetherGuide window back to its usual place. You can undo it.", button = "Put back",
    run = function() Say(PARTS.layout()) end })
Engine:RegisterSettingAction({ id = "layoutUndo", section = "look", label = "Undo putting the windows back",
    tooltip = "Puts the windows back where they were before.", button = "Undo",
    shown = function() return WL:CanUndo() end,
    run = function() Say(PARTS.undo()) end })
