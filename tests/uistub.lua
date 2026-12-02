-- Stand-in frames for tests that draw (world map, minimap, tracker panels).
-- After the harness has loaded the engine:
--
--   local UI = dofile("tests/uistub.lua")
--   UI.install()               -- richer CreateFrame, Minimap, WorldMapFrame...
--   UI.shown(region)           -- is it shown (and its parents)?
--
-- Unknown methods are no-ops, so add-on code can call anything the real
-- client has. Points, sizes, text and rotation are remembered for checks.
local UI = {}

local function newRegion(kind, parent)
    local r = { kind = kind, parent = parent, points = {}, scripts = {}, hooks = {}, shown = true,
                w = 0, h = 0, level = 1, children = {}, events = {} }
    local methods = {}
    function methods:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function methods:ClearAllPoints() self.points = {} end
    function methods:SetAllPoints(other) self.points = { { "ALL", other } }; if other then self.w, self.h = other.w, other.h end end
    function methods:SetSize(w, h) self.w, self.h = w, h end
    function methods:SetWidth(w) self.w = w end
    function methods:SetHeight(h) self.h = h end
    function methods:GetWidth() return self.w end
    function methods:GetHeight() return self.h end
    function methods:GetBottom() return self.bottom end
    function methods:Show() self.shown = true; if self.hooks.OnShow then for _, f in ipairs(self.hooks.OnShow) do f(self) end end end
    function methods:Hide() self.shown = false; if self.hooks.OnHide then for _, f in ipairs(self.hooks.OnHide) do f(self) end end end
    function methods:IsShown() return self.shown end
    function methods:SetScript(name, fn) self.scripts[name] = fn end
    function methods:HookScript(name, fn) self.hooks[name] = self.hooks[name] or {}; table.insert(self.hooks[name], fn) end
    function methods:GetFrameLevel() return self.level end
    function methods:SetFrameLevel(l) self.level = l end
    function methods:SetText(t) self.text = t end
    function methods:GetText() return self.text end
    function methods:SetRotation(a) self.rotation = a end
    function methods:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
    function methods:RegisterEvent(e) self.events[e] = true end
    function methods:CreateTexture() local t = newRegion("Texture", self); table.insert(self.children, t); return t end
    function methods:CreateFontString() local t = newRegion("FontString", self); table.insert(self.children, t); return t end
    return setmetatable(r, { __index = function(_, k) return methods[k] or function() end end })
end
UI.newRegion = newRegion

function UI.shown(r)
    while r do
        if not r.shown then return false end
        r = r.parent
    end
    return true
end

-- Shown textures under a frame (one level of children).
function UI.shownTextures(frame)
    local out = {}
    for _, c in ipairs(frame.children) do
        if c.kind == "Texture" and c.shown then out[#out + 1] = c end
    end
    return out
end

function UI.install()
    local oldCreate = CreateFrame
    UI.oldCreateFrame = oldCreate
    function CreateFrame(kind, name, parent)
        local f = newRegion(kind or "Frame", parent)
        if parent and parent.children then table.insert(parent.children, f) end
        if name then _G[name] = f end
        return f
    end
    Minimap = newRegion("Frame")
    Minimap.w, Minimap.h = 140, 140
    WorldMapFrame = newRegion("Frame")
    WorldMapFrame.shown = false
    WorldMapFrame.ScrollContainer = newRegion("Frame")
    WorldMapFrame.ScrollContainer.Child = newRegion("Frame")
    WorldMapFrame.ScrollContainer.Child.w, WorldMapFrame.ScrollContainer.Child.h = 1000, 700
    WorldMapFrame.mapId = 1429
    function WorldMapFrame:GetMapID() return self.mapId end
    GameTooltip = newRegion("Frame")
    function hooksecurefunc() end
    UIParent = newRegion("Frame")
end

return UI
