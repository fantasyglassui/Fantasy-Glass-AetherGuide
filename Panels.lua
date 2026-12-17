-- AetherGuide/Panels.lua
-- Small glass windows for features (pace, search, packs, flight paths): a
-- movable frame with a title and a close button, and a plain list that
-- scrolls with the mouse wheel. Windows are made the first time they open,
-- so nothing here touches the game's frames while the add-on loads.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

local Panels = {}
Engine.Panels = Panels

-- Every font string a panel makes, so the larger text option can reach them.
Panels.texts = {}

function Panels:Text(parent, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    self.texts[#self.texts + 1] = fs
    if Engine.Access and Engine.Access.StyleText then Engine.Access:StyleText(fs) end
    return fs
end

local function SavePosition(f, key)
    if not (AetherGuideDB and key) then return end
    AetherGuideDB.panels = AetherGuideDB.panels or {}
    local point, _, relPoint, x, y = f:GetPoint(1)
    AetherGuideDB.panels[key] = { point, relPoint, x, y }
end

local function RestorePosition(f, key, default)
    local saved = AetherGuideDB and AetherGuideDB.panels and AetherGuideDB.panels[key]
    f:ClearAllPoints()
    if type(saved) == "table" and saved[1] then
        f:SetPoint(saved[1], UIParent, saved[2] or saved[1], tonumber(saved[3]) or 0, tonumber(saved[4]) or 0)
    else
        f:SetPoint(unpack(default or { "CENTER", UIParent, "CENTER", 0, 0 }))
    end
end

Panels.RestorePosition = RestorePosition

-- opts = { name, key, title, width, height, point = { ... }, escCloses = true }
function Panels:Create(opts)
    local f = CreateFrame("Frame", opts.name, UIParent, "BackdropTemplate")
    f:SetSize(opts.width or 300, opts.height or 200)
    f:SetFrameStrata(opts.strata or "MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not (AetherGuideDB and AetherGuideDB.locked) then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition(self, opts.key)
    end)
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(f, opts.alpha or 0.9) end

    f.title = self:Text(f, "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 10, -9)
    f.title:SetPoint("RIGHT", -30, 0)
    f.title:SetText(Engine:ColorText("accent",opts.title or "AetherGuide"))

    if Engine.CreateGlassButton then
        f.closeBtn = Engine.CreateGlassButton(f, 18, 18, "x")
        f.closeBtn:SetPoint("TOPRIGHT", -6, -6)
        f.closeBtn:SetScript("OnClick", function() f:Hide() end)
    end

    RestorePosition(f, opts.key, opts.point)
    -- Every window made, for the layout check (Windows.lua, 9264).
    self.made = self.made or {}
    self.made[#self.made + 1] = { key = opts.key, title = opts.title, frame = f, point = opts.point }
    if opts.escCloses ~= false and opts.name and type(UISpecialFrames) == "table" then
        table.insert(UISpecialFrames, opts.name)
    end
    f:Hide()
    return f
end

-- A list of rows that scrolls with the mouse wheel.
-- items = { { text = "...", onClick = fn, tooltip = "..." }, ... }
function Panels:List(parent, numRows, rowHeight)
    local list = CreateFrame("Frame", nil, parent)
    list:EnableMouseWheel(true)
    list.rows, list.items, list.offset = {}, {}, 0
    rowHeight = rowHeight or 18
    list.rowHeight = rowHeight
    for i = 1, numRows do
        local row = CreateFrame("Button", nil, list)
        row:SetHeight(rowHeight)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight)
        row:SetPoint("TOPRIGHT", 0, -(i - 1) * rowHeight)
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        Engine:Tint(hl, "SetColorTexture", "highlight", 0.22)
        row.text = self:Text(row)
        row.text:SetPoint("LEFT", 4, 0)
        row.text:SetPoint("RIGHT", -4, 0)
        row.text:SetWordWrap(false)
        row:SetScript("OnClick", function(r)
            if r.item and r.item.onClick then r.item.onClick(r.item) end
        end)
        row:SetScript("OnEnter", function(r)
            if not (r.item and r.item.tooltip and GameTooltip) then return end
            GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
            GameTooltip:SetText(r.item.tooltip, nil, nil, nil, nil, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        list.rows[i] = row
    end

    function list:Refresh()
        local maxOffset = math.max(0, #self.items - #self.rows)
        self.offset = math.max(0, math.min(self.offset, maxOffset))
        for i, row in ipairs(self.rows) do
            local item = self.items[i + self.offset]
            row.item = item
            if item then
                row.text:SetText(item.text or "")
                row:Show()
            else
                row:Hide()
            end
        end
    end
    function list:SetItems(items)
        self.items = items or {}
        self.offset = 0
        self:Refresh()
    end
    list:SetScript("OnMouseWheel", function(self, delta)
        self.offset = self.offset - delta * 3
        self:Refresh()
    end)
    return list
end
