-- AetherGuide/DashboardPanels.lua
-- Dashboard widgets (5.0 #106): pick which panels the dashboard's home shows
-- and in what order. Saved per character in AetherGuideCharDB.dashPanels as
-- a list of { id, shown }; panels a feature adds later (D:AddHomeSection)
-- come in at their usual place, shown. Change it in the dashboard's
-- Settings, under Dashboard panels (or the Customize button on the home).
-- Each panel can be Full or Compact, for each workspace on its own (9265).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local DP = {}
E.DashboardPanels = DP

-- The home's own panels, in their usual order.
DP.BUILTIN = {
    { id = "now", label = L["What you're doing"] },
    { id = "build", label = L["Your build"] },
    { id = "picks", label = L["Picks for this session"] },
    { id = "goals", label = L["Your goals"] },
    { id = "shelf", label = L["Favorites and recent"] },
}

-- Every panel there is now: the built-in ones, then the home sections
-- features add (Under an hour, Recently finished...). { { id, label } }.
function DP.Known()
    local out = {}
    for _, p in ipairs(DP.BUILTIN) do out[#out + 1] = { id = p.id, label = p.label } end
    local D = E.Dashboard
    for _, sec in ipairs(D and D.homeSections or {}) do
        out[#out + 1] = { id = sec.id, label = sec.head or sec.id }
    end
    return out
end

-- The panels in your order: { { id, label, shown, missing } }. Saved panels
-- that aren't there now are kept (missing = true) so a feature that's off
-- for a while keeps its place; new panels go after the one before them in
-- the usual order. Pure.
function DP.Layout(saved, known)
    known = known or {}
    local byId = {}
    for _, k in ipairs(known) do byId[k.id] = k end
    local out, seen = {}, {}
    for _, s in ipairs(type(saved) == "table" and saved or {}) do
        if type(s) == "table" and type(s.id) == "string" and not seen[s.id] then
            seen[s.id] = true
            local k = byId[s.id]
            out[#out + 1] = { id = s.id, label = k and k.label or s.id, shown = s.shown ~= false, missing = (k == nil) or nil }
        end
    end
    for i, k in ipairs(known) do
        if not seen[k.id] then
            seen[k.id] = true
            local at = 0
            for j = i - 1, 1, -1 do
                for n, o in ipairs(out) do if o.id == known[j].id then at = n; break end end
                if at > 0 then break end
            end
            table.insert(out, at + 1, { id = k.id, label = k.label, shown = true })
        end
    end
    return out
end

local function Saved()
    return type(AetherGuideCharDB) == "table" and AetherGuideCharDB.dashPanels or nil
end

local function Save(layout)
    if type(AetherGuideCharDB) ~= "table" then return end
    local list = {}
    for _, p in ipairs(layout) do list[#list + 1] = { id = p.id, shown = p.shown and true or false } end
    AetherGuideCharDB.dashPanels = list
end

function DP:Get() return DP.Layout(Saved(), DP.Known()) end

-- Only the panels there now, in order (the ones the settings list).
function DP:Present()
    local out = {}
    for _, p in ipairs(self:Get()) do if not p.missing then out[#out + 1] = p end end
    return out
end

function DP:IsShown(id)
    for _, p in ipairs(self:Get()) do if p.id == id then return p.shown end end
    return true
end

function DP:SetShown(id, on)
    local layout = self:Get()
    for _, p in ipairs(layout) do if p.id == id then p.shown = on and true or false end end
    Save(layout)
end

-- Move a panel up (-1) or down (+1) past the next panel that's there.
-- True when it moved.
function DP:Move(id, delta)
    local layout = self:Get()
    local at
    for i, p in ipairs(layout) do if p.id == id then at = i end end
    if not at or (delta ~= -1 and delta ~= 1) then return false end
    local to = at + delta
    while layout[to] and layout[to].missing do to = to + delta end
    if not layout[to] then return false end
    layout[at], layout[to] = layout[to], layout[at]
    Save(layout)
    return true
end

function DP:Reset()
    if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.dashPanels = nil end
end

---------------------------------------------------------------------------
-- How much each panel shows (9265): expanded (all that fits) or compact (a
-- few lines). Kept for each workspace on its own (Workspaces.lua), and for
-- the dashboard with no workspace, per character in
-- AetherGuideCharDB.dashDensity = { [workspace name, or ""] = { [panel] = "compact" } }.
---------------------------------------------------------------------------
DP.DENSITIES = { "expanded", "compact" }
DP.DENSITY_LABEL = { expanded = L["Full"], compact = L["Compact"] }
-- What compact keeps of a panel: picks, goal lines, rows of chips, chips in a home row.
DP.COMPACT = { picks = 2, goals = 2, shelf = 1, section = 3 }

-- The workspace in use ("" for none).
function DP.WorkspaceKey()
    local W = E.Workspaces
    local active = W and W.Data and W:Data().active
    if active and W:Find(active) then return active end
    return ""
end

local function DensityData()
    if type(AetherGuideCharDB) ~= "table" then DP.mem = DP.mem or {}; return DP.mem end
    local d = AetherGuideCharDB.dashDensity
    if type(d) ~= "table" then d = {}; AetherGuideCharDB.dashDensity = d end
    -- Only workspaces that still exist (and "" for none), only "compact" flags.
    local W = E.Workspaces
    for key, map in pairs(d) do
        if type(key) ~= "string" or type(map) ~= "table" or (key ~= "" and W and W.Find and not W:Find(key)) then d[key] = nil
        else
            local n = 0
            for id, v in pairs(map) do
                n = n + 1
                if v ~= "compact" or type(id) ~= "string" or n > 60 then map[id] = nil end
            end
        end
    end
    return d
end

function DP:Density(id, key)
    local map = DensityData()[key or DP.WorkspaceKey()]
    return (type(map) == "table" and map[id] == "compact") and "compact" or "expanded"
end

function DP:SetDensity(id, density, key)
    if type(id) ~= "string" or (density ~= "compact" and density ~= "expanded") then return false end
    local d = DensityData()
    key = key or DP.WorkspaceKey()
    local map = d[key] or {}
    map[id] = density == "compact" and "compact" or nil
    d[key] = next(map) and map or nil
    return true
end

function DP:ToggleDensity(id, key)
    local now = self:Density(id, key)
    self:SetDensity(id, now == "compact" and "expanded" or "compact", key)
    return self:Density(id, key)
end

-- How many of something a panel shows: full when expanded, at most the
-- compact count when compact. kind: "picks", "goals", "shelf", "section".
function DP:Limit(id, kind, full)
    if self:Density(id) ~= "compact" then return full end
    local most = DP.COMPACT[kind] or full
    return math.min(full or most, most)
end

-- The settings' rows for the panels (DashboardSettings.lua's shapes, and
-- "panel": a switch with up and down, and Full or Compact).
function DP:Rows()
    -- "Put back" first: with many panels the end of the list is out of sight.
    local out = { { id = "panel:reset", kind = "action", section = "panels", label = L["Put the panels back as they were"],
        button = L["Put back"], run = function() DP:Reset() end } }
    local list = self:Present()
    for i, p in ipairs(list) do
        out[#out + 1] = { id = "panel:" .. p.id, kind = "panel", section = "panels", panel = p.id, label = p.label,
            first = i == 1, last = i == #list,
            get = function() return DP:IsShown(p.id) end, set = function(on) DP:SetShown(p.id, on) end,
            move = function(delta) return DP:Move(p.id, delta) end,
            density = { text = function() return DP.DENSITY_LABEL[DP:Density(p.id)] end, toggle = function() return DP:ToggleDensity(p.id) end } }
    end
    return out
end
