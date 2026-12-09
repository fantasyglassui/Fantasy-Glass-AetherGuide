-- AetherGuide/SettingsSearch.lua
-- Settings search and explanations (roadmap 4.0):
--   * A search box at the top of the settings window. Type a word and the
--     window lists every setting, from every section, whose name, section or
--     explanation has it; the sections they come from light up on the left.
--   * Every setting explains itself in one line when you point at it: the
--     window's own rows (lock, sound, minimap...) get theirs here.
-- The window itself and how it opens stay in UI.lua.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Search = {}
Engine.SettingsSearch = Search
Search.query = ""

-- Words the Look page answers to (its sliders and colours aren't rows).
Search.LOOK_WORDS = { "Glass Opacity", "Tracker Scale", "Glass Border Tint", "Quick Layout Profiles",
    "theme", "colour", "color", "opacity", "scale", "size" }

-- Lower-case words of a query. Pure.
function Search.Words(query)
    local out = {}
    for w in tostring(query or ""):lower():gmatch("%S+") do out[#out + 1] = w end
    return out
end

-- Does text have every word? Pure.
function Search.Matches(text, words)
    text = tostring(text or ""):lower()
    for _, w in ipairs(words) do
        if not text:find(w, 1, true) then return false end
    end
    return true
end

function Search:Active()
    return #Search.Words(self.query) > 0
end

-- The explanation for a row of the window (built-in or registered).
function Search.Tip(row)
    local tip = row and (row.tip or (row.def and row.def.tooltip))
    return tip and L[tip] or nil
end

-- Rows from every section that match the query, and the sections they're in.
-- sections: the window's visible sections; rowsOf(id): that section's rows.
function Search:Rows(sections, rowsOf)
    local words = Search.Words(self.query)
    local out = { rows = {}, sections = {} }
    for _, sec in ipairs(sections or {}) do
        local secName = L[sec.label or sec.id or ""]
        if sec.id == "look" then
            local text = secName
            for _, w in ipairs(self.LOOK_WORDS) do text = text .. " " .. L[w] end
            if Search.Matches(text, words) then out.sections.look = true end
        end
        for _, row in ipairs(rowsOf(sec.id)) do
            local label = row.label and row.label.GetText and row.label:GetText() or ""
            if Search.Matches(table.concat({ label, Search.Tip(row) or "", secName }, " "), words) then
                out.rows[#out.rows + 1] = row
                out.sections[sec.id] = true
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- The box
---------------------------------------------------------------------------
local box, hint, empty

function Search:ShowEmpty(on)
    if not empty then return end
    if on then
        empty:SetText(self.Explain(self.query))
        empty:Show()
    else
        empty:Hide()
    end
end

-- What the window says when nothing matches. Pure.
function Search.Explain(query)
    return (L["No settings match \"%s\". Try a shorter word, or clear the search to see every section."]):format(
        tostring(query or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

function Search:Clear()
    self.query = ""
    if box and box:GetText() ~= "" then box:SetText("") end
    if empty then empty:Hide() end
end

function Search:SetQuery(text)
    self.query = text or ""
    if hint then hint:SetShown(self.query == "") end
    if empty then empty:Hide() end
    if Engine.LayoutSettings then Engine.LayoutSettings() end
end

function Search:Create()
    local dialog = _G.AetherGuideSettingsDialog
    if box or not dialog then return box end
    box = CreateFrame("EditBox", "AetherGuideSettingsSearch", dialog, "InputBoxTemplate")
    box:SetSize(150, 20)
    box:SetPoint("TOPRIGHT", dialog, "TOPRIGHT", -16, -6)
    box:SetAutoFocus(false)
    box:SetMaxLetters(40)
    box:SetScript("OnTextChanged", function(b) Search:SetQuery(b:GetText()) end)
    box:SetScript("OnEscapePressed", function(b)
        if b:GetText() ~= "" then b:SetText("") else b:ClearFocus() end
    end)
    box:SetScript("OnEnterPressed", function(b) b:ClearFocus() end)
    box:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Search settings"])
        GameTooltip:AddLine(L["Finds a setting in any section by its name or what it does."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    box:SetScript("OnLeave", function() GameTooltip:Hide() end)

    hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("LEFT", box, "LEFT", 2, 0)
    hint:SetText(L["Search settings"])

    empty = dialog:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    empty:SetPoint("TOPLEFT", dialog, "TOPLEFT", 142, -48)
    empty:SetPoint("RIGHT", dialog, "RIGHT", -18, 0)
    empty:SetJustifyH("LEFT")
    empty:Hide()

    -- A fresh window starts with no search.
    dialog:HookScript("OnHide", function() Search:Clear() end)
    self.box = box
    return box
end

-- Built-in rows that don't explain themselves yet get their one line.
function Search:ExplainBuiltinRows()
    for _, row in ipairs(Engine.settingsBuiltinRows or {}) do
        local btn, tip = row.btn, row.tip
        local has = btn and btn.GetScript and btn:GetScript("OnEnter")
        if btn and tip and not has then
            btn:SetScript("OnEnter", function(b)
                GameTooltip:SetOwner(b, "ANCHOR_TOP")
                GameTooltip:SetText(L[tip], 1, 1, 1, 1, true)
                GameTooltip:Show()
            end)
            btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
    end
end

Search:Create()
Search:ExplainBuiltinRows()
