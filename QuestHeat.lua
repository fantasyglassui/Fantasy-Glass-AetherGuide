-- AetherGuide/QuestHeat.lua
-- Quest objective heatmaps (7.0, 7017): on the world map, the places where
-- the most of your quests' objectives meet glow brighter. Built on the
-- places "quests to do together" (QuestCombos.lua) already knows, all from
-- checked data: your route's own steps, the packs' other spots for an
-- objective, and the quest's creatures in the NPC reference. The quests
-- counted are the unfinished ones in your log and, as a fainter part, the
-- objectives of quests your route takes next.
--   * Map setting: "Quest objective heatmap" (off until you turn it on).
--   * Hover a square on the map: the quests whose objectives are there.
--   * /ag combos heat: the busiest spots on your map in chat (and on, off).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QH = {}
E.QuestHeat = QH

QH.CELLS = 16          -- squares across the map
QH.AHEAD = 40          -- route steps looked at for objectives coming up
QH.MAX_CELLS = 120
QH.CACHE_SECONDS = 10

E:RegisterSetting({
    key = "questHeatmap", section = "map", default = false,
    label = L["Quest objective heatmap"],
    tooltip = L["On the world map, color the places where the most of your quests' objectives meet, from the add-on's checked location data. Hover a square for its quests."],
    onChange = function() if E.RefreshWorldMapPins then E:RefreshWorldMapPins() end end,
})

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function Title(q) return E:QuestTitle(q) or ("#" .. tostring(q)) end

---------------------------------------------------------------------------
-- Binning (pure)
---------------------------------------------------------------------------

-- points = { { quest, x, y (0-100), weight (1 in your log, less for quests
-- ahead) } }. Returns cells { { cx, cy, x, y (the square's middle, 0-100),
-- heat (summed weight, each quest once), quests = { ids } } }, hottest
-- first, and the hottest heat. Pure.
function QH.Bin(points, cells)
    cells = cells or QH.CELLS
    local by, out = {}, {}
    for _, p in ipairs(points) do
        local x, y = tonumber(p.x), tonumber(p.y)
        if x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
            local cx = math.min(cells - 1, math.floor(x / 100 * cells))
            local cy = math.min(cells - 1, math.floor(y / 100 * cells))
            local key = cx * 1000 + cy
            local c = by[key]
            if not c then
                c = { cx = cx, cy = cy, x = (cx + 0.5) * 100 / cells, y = (cy + 0.5) * 100 / cells, heat = 0, quests = {}, has = {} }
                by[key] = c
                out[#out + 1] = c
            end
            if not c.has[p.quest] then
                c.has[p.quest] = p.weight or 1
                c.quests[#c.quests + 1] = p.quest
                c.heat = c.heat + (p.weight or 1)
            elseif (p.weight or 1) > c.has[p.quest] then
                c.heat = c.heat - c.has[p.quest] + (p.weight or 1)
                c.has[p.quest] = p.weight or 1
            end
        end
    end
    table.sort(out, function(a, b)
        if a.heat ~= b.heat then return a.heat > b.heat end
        if a.cy ~= b.cy then return a.cy < b.cy end
        return a.cx < b.cx
    end)
    for _, c in ipairs(out) do c.has = nil end
    return out, out[1] and out[1].heat or 0
end

---------------------------------------------------------------------------
-- The points for a map
---------------------------------------------------------------------------
QH.AHEAD_WEIGHT = 0.5

function QH:Points(map)
    local QC = E.QuestCombos
    local guide = E:GetActiveGuide()
    local out, inLog = {}, {}
    if not (QC and QC.Places) then return out end
    local Tidy = E.QuestLogTidy
    for _, e in ipairs(Tidy and Tidy.LogQuests and Tidy:LogQuests() or {}) do
        local q = tonumber(Plain(e.questID))
        if q then
            inLog[q] = true
            if not e.complete then
                for _, p in ipairs(QC:Places(q, guide)) do
                    if p.m == map then out[#out + 1] = { quest = q, x = p.x, y = p.y, weight = 1 } end
                end
            end
        end
    end
    local _, idx = E:GetActiveStep()
    if guide and idx then
        for i = idx, math.min(#guide.steps, idx + QH.AHEAD) do
            local s = guide.steps[i]
            local q = tonumber(s.questId)
            if q and not inLog[q] and s.action ~= "ACCEPT" and s.action ~= "TURNIN" and tonumber(s.zoneMapId) == map
                and tonumber(s.x) and tonumber(s.y) and E:IsStepApplicable(s) and not E:IsStepSkipped(guide.id, i) then
                out[#out + 1] = { quest = q, x = tonumber(s.x), y = tonumber(s.y), weight = QH.AHEAD_WEIGHT }
            end
        end
    end
    return out
end

function QH:Cells(map)
    local now = GetTime and GetTime() or 0
    local c = self.cache
    if c and c.map == map and now - c.at < QH.CACHE_SECONDS then return c.cells, c.top end
    local cells, top = QH.Bin(self:Points(map), QH.CELLS)
    self.cache = { map = map, at = now, cells = cells, top = top }
    return cells, top
end

local function Forget() QH.cache = nil end
local function Redraw()
    Forget()
    if E:GetSetting("questHeatmap") and WorldMapFrame and WorldMapFrame:IsShown() and E.RefreshWorldMapPins then
        E:RefreshWorldMapPins()
    end
end
E:OnGameEvent("QUEST_ACCEPTED", "QuestHeat", Redraw)
E:OnGameEvent("QUEST_TURNED_IN", "QuestHeat", Redraw)
E:OnGameEvent("QUEST_REMOVED", "QuestHeat", Redraw)
E:RegisterCallback("QUEST_GIVERS_READY", Forget)
E:RegisterCallback("ROUTE_CACHES_STALE", function(reason) if reason ~= "step" then Forget() end end)

---------------------------------------------------------------------------
-- On the world map (a layer of MapPins.lua's pins)
---------------------------------------------------------------------------
local squares = {}

local function Square(i, parent)
    local sq = squares[i]
    if sq then
        if sq:GetParent() ~= parent then sq:SetParent(parent) end
        return sq
    end
    sq = CreateFrame("Frame", nil, parent)
    sq.tex = sq:CreateTexture(nil, "BACKGROUND")
    sq.tex:SetAllPoints()
    sq:EnableMouse(true)
    sq:SetScript("OnEnter", function(self)
        if not (self.cell and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L["Quest objectives here"])
        for k, q in ipairs(self.cell.quests) do
            if k > 10 then GameTooltip:AddLine((L["%d more"]):format(#self.cell.quests - 10), 0.7, 0.7, 0.7); break end
            GameTooltip:AddLine(Title(q), 1, 1, 1)
        end
        GameTooltip:AddLine(L["From your route, the packs and the NPC reference."], 0.6, 0.7, 0.8, true)
        GameTooltip:Show()
    end)
    sq:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    squares[i] = sq
    return sq
end

function QH.Hide()
    for _, sq in ipairs(squares) do sq:Hide() end
end

function QH.Show(parent, map, width, height)
    if not E:GetSetting("questHeatmap") or not parent then return end
    local cells, top = QH:Cells(map)
    if top <= 0 then return end
    local w, h = width / QH.CELLS, height / QH.CELLS
    local level = parent.GetFrameLevel and parent:GetFrameLevel() or 1
    for i, c in ipairs(cells) do
        if i > QH.MAX_CELLS then break end
        local sq = Square(i, parent)
        sq.cell = c
        sq:SetFrameLevel(level)
        sq:SetSize(w, h)
        sq:ClearAllPoints()
        sq:SetPoint("TOPLEFT", parent, "TOPLEFT", c.cx * w, -c.cy * h)
        local share = c.heat / top
        -- Few quests: a faint yellow; the most: a strong orange-red.
        sq.tex:SetColorTexture(1, 0.85 - 0.6 * share, 0.1, 0.12 + 0.38 * share)
        sq:Show()
    end
end

if E.AddMapLayer then E:AddMapLayer({ id = "questHeat", show = QH.Show, hide = QH.Hide }) end

---------------------------------------------------------------------------
-- /ag combos heat (QuestCombos.lua hands this over)
---------------------------------------------------------------------------
function QH:Slash(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    if word == "on" or word == "off" then
        E:SetSetting("questHeatmap", word == "on")
        return Say(word == "on" and L["The quest objective heatmap is on: open the world map to see it."]
            or L["The quest objective heatmap is off."])
    end
    local QI = E.QuestIntel
    local map = QI and QI.Here and QI.Here()
    if not map then return Say(L["We can't tell which map you're on."]) end
    local cells = self:Cells(map)
    if #cells == 0 then return Say(L["No quest objectives we know of on this map."]) end
    Say((L["Where your quests' objectives meet in %s:"]):format(QI.MapName(map)))
    for i, c in ipairs(cells) do
        if i > 5 then break end
        local names = {}
        for k, q in ipairs(c.quests) do if k <= 4 then names[#names + 1] = Title(q) end end
        AetherGuide.Out(("  %d. (%.0f, %.0f): %s"):format(i, c.x, c.y, table.concat(names, ", ")))
    end
    if not E:GetSetting("questHeatmap") then Say(L["/ag combos heat on shows it on the world map."]) end
end
