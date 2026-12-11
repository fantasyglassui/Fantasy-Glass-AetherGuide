-- AetherGuide/SettingsSearch.lua
-- Settings search and explanations (roadmap 4.0). 5.0: the settings live in
-- the dashboard (DashboardSettings.lua draws its rows, Dashboard.lua has the
-- "Find a setting" box); this keeps the small search helpers other files
-- and tests use:
--   * Words / Matches: does a setting's name, section or line have every word.
--   * Tip: a row's one-line explanation.
--   * Find: every setting row that matches, from every section.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Search = {}
Engine.SettingsSearch = Search
Search.query = ""

-- Words the Look section answers to (its sliders and colours aren't switches).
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

-- The explanation for a setting row (built-in, registered or an action).
function Search.Tip(row)
    local tip = row and (row.tip or (row.def and row.def.tooltip))
    return tip and L[tip] or nil
end

-- What the settings say when nothing matches. Pure.
function Search.Explain(query)
    return (L["No settings match \"%s\". Try a shorter word, or clear the search to see every section."]):format(
        tostring(query or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

function Search:Clear() self.query = "" end
function Search:SetQuery(text) self.query = text or "" end

-- Every setting row that matches the query (or the one set), from every section.
function Search:Find(query)
    local S = Engine.DashboardSettings
    if not S then return {} end
    return S.Search(query or self.query)
end
