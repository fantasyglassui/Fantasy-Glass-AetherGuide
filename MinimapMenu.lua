-- AetherGuide/MinimapMenu.lua
-- Minimap button menu (roadmap, 4.0): right-click the minimap button for the
-- things you reach for most: the dashboard, guides, settings, pause, your characters, why a
-- step skipped, import, and the bug report.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local MM = {}
Engine.MinimapMenu = MM

local function Run(word)
    local cmd = Engine.slashCommands and Engine.slashCommands[word]
    if cmd then pcall(cmd.fn, "", word) end
end

-- The menu's rows: { text, fn }. Rows for features that aren't there are left out.
function MM:Items()
    local items = {}
    local function add(text, fn) if fn then items[#items + 1] = { text = text, onClick = function() MM:Hide(); fn() end } end end
    add(L["Open the dashboard"], Engine.slashCommands.dashboard and function() Run("dashboard") end)
    add(L["Pick a guide"], Engine.OpenGuideMenu and function() Engine:OpenGuideMenu() end)
    add(L["Settings"], Engine.OpenSettings)
    add(Engine.IsPaused and Engine:IsPaused() and L["Carry on with the guide"] or L["Pause the guide"],
        Engine.SetPaused and function() Run("pause") end)
    add(L["Your characters"], Engine.slashCommands.alts and function() Run("alts") end)
    add(L["Why did this step skip?"], Engine.slashCommands.why and function() Run("why") end)
    add(L["Import a guide"], Engine.OpenImport)
    add(L["Report a problem"], Engine.OpenBugReport)
    -- 4.5: the first-run tour again (Tour.lua).
    add(L["Take the tour"], Engine.slashCommands.tour and function() Run("tour") end)
    return items
end

local panel
local function Ensure()
    if panel or not (Engine.Panels and Engine.ApplyGlassStyle) then return panel end
    local P = Engine.Panels
    panel = P:Create({ name = "AetherGuideMinimapMenu", key = "minimapMenu", title = "AetherGuide", width = 190, height = 9 * 18 + 36, strata = "DIALOG" })
    panel.list = P:List(panel, 9, 18)
    panel.list:SetPoint("TOPLEFT", 6, -30)
    panel.list:SetPoint("RIGHT", -6, 0)
    panel.list:SetHeight(9 * 18)
    return panel
end

function MM:Hide() if panel then panel:Hide() end end

-- Open beside the button (or close if open). Returns false when there's no
-- window to show (the caller then falls back to the import box).
function MM:Toggle(anchor)
    if not Ensure() then return false end
    if panel:IsShown() then panel:Hide() return true end
    local items = self:Items()
    panel.list:SetItems(items)
    panel:SetHeight(#items * 18 + 36)
    if anchor and panel.ClearAllPoints then
        panel:ClearAllPoints()
        panel:SetPoint("TOPRIGHT", anchor, "BOTTOMLEFT", 0, 0)
    end
    panel:Show()
    return true
end
