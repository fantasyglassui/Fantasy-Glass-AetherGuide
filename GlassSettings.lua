-- AetherGuide/GlassSettings.lua
-- 10.0 (10-205): the settings in the Modern Glass dashboard, in two parts.
--   Basic     the dozen settings players change most, first, each a button
--             that shows its value and changes it with a click.
--   Advanced  everything else, by section (Look, Travel, Quests, ...); a
--             section's page lists its rows a page at a time.
-- One search box over both: what matches in Basic first, then Advanced.
-- The rows are DashboardSettings.lua's (the same switches, choices,
-- sliders and buttons as the classic settings), so nothing is saved twice
-- and a change goes through the setting's own checks.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local C, G = E.ConceptA, E.GlassFrame
if not (C and G) then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GS = {}
E.GlassSettings = GS
local Card = C.Card
GS.PER_PAGE = 12
GS.HOME = "@settingshome"

-- The Basic settings, most used first (row ids from DashboardSettings).
-- A setting that isn't there (a part turned off, an older build) is left out.
GS.BASIC = {
    "builtin:autoInteract", "builtin:smartTravel", "setting:arrowShown", "setting:glassArrowAbove",
    "builtin:locked", "setting:accessTextScale", "setting:conceptATrackerScale", "setting:stepReadingLevel",
    "setting:combatFade", "builtin:soundEnabled", "builtin:showMinimap", "setting:dashboardOnLogin",
}
local basicSet = {}
for _, id in ipairs(GS.BASIC) do basicSet[id] = true end
function GS.IsBasic(row) return type(row) == "table" and basicSet[row.id] == true end

local function S() return E.DashboardSettings end

-- Every row of every section, keyed by id, in section order.
function GS.AllRows()
    local out, byId = {}, {}
    local DS = S()
    if not DS then return out, byId end
    for _, sec in ipairs(E.SETTING_SECTIONS or {}) do
        for _, r in ipairs(DS.Rows(sec.id)) do
            if r.id and not byId[r.id] then byId[r.id] = r; out[#out + 1] = r end
        end
    end
    return out, byId
end

function GS.Basic()
    local _, byId = GS.AllRows()
    local out = {}
    for _, id in ipairs(GS.BASIC) do if byId[id] then out[#out + 1] = byId[id] end end
    return out
end

-- A section's rows that aren't in Basic.
function GS.Advanced(section)
    local DS = S()
    local out = {}
    for _, r in ipairs(DS and DS.Rows(section) or {}) do
        if not GS.IsBasic(r) then out[#out + 1] = r end
    end
    return out
end

-- The search, split: { basic = rows, advanced = rows }.
function GS.Search(query)
    local DS = S()
    local found = { basic = {}, advanced = {} }
    for _, r in ipairs(DS and DS.Search(query) or {}) do
        if GS.IsBasic(r) then found.basic[#found.basic + 1] = r else found.advanced[#found.advanced + 1] = r end
    end
    return found
end

local function OnOff(v) return v and L["On"] or L["Off"] end

-- A row's value in words.
function GS.Value(row)
    local ok, v = true, nil
    if row.kind == "toggle" and row.get then ok, v = pcall(row.get); v = ok and OnOff(v) or nil
    elseif row.kind == "choice" and row.text then ok, v = pcall(row.text)
    elseif row.kind == "slider" and row.get then
        local okGet, now = pcall(row.get)
        if okGet and row.text then ok, v = pcall(row.text, now) else v = okGet and tostring(now) or nil end
        -- A slider's own text holds its name ("Glass opacity: 66%"): the value is after the colon.
        if type(v) == "string" then v = v:match("[:：]%s*(.-)%s*$") or v end
    end
    return ok and type(v) == "string" and v ~= "" and v or nil
end

-- The next value of a slider: one step on, back to the start after the end.
function GS.NextSlider(row, now)
    local step, lo, hi = tonumber(row.step) or 0.05, tonumber(row.min) or 0, tonumber(row.max) or 1
    local v = (tonumber(now) or lo) + step
    if v > hi + step / 2 then v = lo end
    return math.floor(v / step + .5) * step
end

-- Do what a click on the row does.
function GS.Click(row)
    if C.U and C.U.Fighting and C.U.Fighting() then return false end
    local ok, err = true, nil
    if row.kind == "toggle" and row.get and row.set then
        local okGet, now = pcall(row.get)
        ok, err = pcall(row.set, not (okGet and now))
    elseif row.kind == "choice" and row.click then ok, err = pcall(row.click)
    elseif row.kind == "slider" and row.get and row.set then
        local okGet, now = pcall(row.get)
        ok, err = pcall(row.set, GS.NextSlider(row, okGet and now))
    elseif row.kind == "action" and row.run then ok, err = pcall(row.run)
    end
    if not ok and E.ReportError then E:ReportError("setting " .. tostring(row.id), err) end
    if C.Render then C:Render() end
    return ok
end

local function Tip(row)
    local tip = row.tip or (row.def and row.def.tooltip)
    return type(tip) == "string" and L[tip] or nil
end

-- The lines a row gives a card: one button, or one for each of a row of
-- buttons (the Look section's tints and layouts).
function GS.Lines(row, out, where)
    out = out or {}
    local label = tostring(row.label or "")
    if where then label = where .. " · " .. label end
    if row.kind == "buttons" then
        for _, item in ipairs(row.items or {}) do
            local it = item
            local name = (it.label and it.label ~= "") and it.label or it.tip or ""
            out[#out + 1] = { label = label .. ": " .. tostring(name), tip = it.tip, run = function()
                if C.U and C.U.Fighting and C.U.Fighting() then return end
                if it.run then pcall(it.run) end
                if C.Render then C:Render() end
            end }
        end
        return out
    end
    local value = GS.Value(row)
    if row.kind == "action" then value = row.button end
    out[#out + 1] = { label = value and (label .. ": " .. value) or label, tip = Tip(row), run = function() GS.Click(row) end }
    return out
end

local function SectionLabel(id)
    local DS = S()
    return DS and DS.SectionLabel and DS.SectionLabel(id) or tostring(id)
end

-- The settings' first page: the search, Basic, then Advanced's sections.
function GS.HomeCards()
    local cards = {}
    local q = GS.query
    if type(q) == "string" and q:match("%S") then
        local found = GS.Search(q)
        local back = { label = L["Clear search"], run = function() GS.query = nil; C:Render() end }
        if #found.basic + #found.advanced == 0 then
            local SSe = E.SettingsSearch
            cards[1] = Card(L["Settings"], { SSe and SSe.Explain and SSe.Explain(q) or q }, { back })
            return cards
        end
        if #found.basic > 0 then
            local lines = {}
            for _, r in ipairs(found.basic) do GS.Lines(r, lines) end
            local card = Card(L["Basic"], lines, { back }, nil, nil, "settings-basic")
            card.kicker = (L["Settings matching \"%s\""]):format(q)
            cards[#cards + 1] = card
        end
        if #found.advanced > 0 then
            local lines = {}
            for i, r in ipairs(found.advanced) do
                if i > GS.PER_PAGE * 2 then break end
                GS.Lines(r, lines, SectionLabel(r.section))
            end
            local card = Card(L["Advanced"], lines, #found.basic == 0 and { back } or {}, nil, nil, "settings-advanced")
            card.kicker = #found.basic == 0 and (L["Settings matching \"%s\""]):format(q) or nil
            if #found.advanced > GS.PER_PAGE * 2 then
                card.lines[#card.lines + 1] = (L["%d more: use more words to find fewer."]):format(#found.advanced - GS.PER_PAGE * 2)
            end
            cards[#cards + 1] = card
        end
        return cards
    end
    -- Basic: the buttons three to a row (the window's card buttons).
    local basic = {{label=L["Appearance and accessibility"],run=function() E.RemasterStyle:Open() end}}
    for _, r in ipairs(GS.Basic()) do GS.Lines(r, basic) end
    local first = Card(L["Basic"], { L["The settings most players change. Click one to change it."] }, basic, nil, nil, "settings-basic")
    first.kicker = L["Settings"]
    cards[1] = first
    local sections = {}
    for _, sec in ipairs(E.SETTING_SECTIONS or {}) do
        local n = #GS.Advanced(sec.id)
        if n > 0 then
            local id = sec.id
            sections[#sections + 1] = { label = L[sec.label] .. "   ·   " .. n, run = function() GS:OpenSection(id) end }
        end
    end
    local advanced = Card(L["Advanced"], { L["Everything else, by section."] }, sections, nil, nil, "settings-advanced")
    cards[2] = advanced
    return cards
end

-- One Advanced section, a page at a time.
function GS.SectionCards(id)
    local rows = GS.Advanced(id)
    local pages = math.max(1, math.ceil(#rows / GS.PER_PAGE))
    local page = math.max(1, math.min(tonumber(GS.page) or 1, pages))
    GS.page = page
    local lines = {}
    for i = (page - 1) * GS.PER_PAGE + 1, math.min(page * GS.PER_PAGE, #rows) do GS.Lines(rows[i], lines) end
    if #lines == 0 then lines[1] = L["This page has nothing to show yet."] end
    local actions = { { label = L["All settings"], primary = true, run = function() GS:OpenHome() end } }
    if pages > 1 then
        actions[#actions + 1] = { label = L["Previous page"], disabled = page <= 1, run = function() GS.page = page - 1; C:Render() end }
        actions[#actions + 1] = { label = L["Next page"], disabled = page >= pages, run = function() GS.page = page + 1; C:Render() end }
    end
    local card = Card(SectionLabel(id), lines, actions, pages > 1 and page / pages or nil, nil, "settings-section")
    card.kicker = pages > 1 and (L["Advanced"] .. " · " .. (L["Page %d of %d"]):format(page, pages)) or L["Advanced"]
    return { card }
end

C.CARD_PAGES[GS.HOME] = function() return GS.HomeCards() end
C.EMBED_TITLES[GS.HOME] = L["Settings"]
-- The search box over the settings (the window's own box under the header).
C.INPUT_PAGES[GS.HOME] = { label = L["Find a setting"], initial = function() return GS.query or "" end,
    submit = function(text)
        GS.query = text ~= "" and text or nil
        C.embedRows = nil
        C:Render()
        return true
    end }

local function SectionKey(id) return "@settingsadv/" .. id end
local function Known(id)
    for _, sec in ipairs(E.SETTING_SECTIONS or {}) do if sec.id == id then return sec end end
end

function GS:OpenHome()
    if C.U and C.U.Fighting and C.U.Fighting() then return false end
    C:SetTab("tools")
    C:OpenEmbedded(GS.HOME, L["Settings"])
    return C:Show()
end

function GS:OpenSection(id)
    local sec = Known(id)
    if not sec or #GS.Advanced(id) == 0 then return self:OpenHome() end
    local key = SectionKey(id)
    if not C.CARD_PAGES[key] then
        C.CARD_PAGES[key] = function() return GS.SectionCards(id) end
        C.EMBED_TITLES[key] = L[sec.label]
    end
    if C.embedded ~= key then GS.page = 1 end
    if C.tab ~= "tools" then C:SetTab("tools") end
    C:OpenEmbedded(key, L[sec.label])
    return C:Show()
end

-- Every way into the settings (the gear, the Tools page, /ag config, a
-- section from the tracker's menu) comes here in the Glass look; the
-- older "All settings" page too.
do
    local base = C.OpenRegisteredSettings
    function C:OpenRegisteredSettings(id, ...)
        do
            if id then return GS:OpenSection(id) end
            return GS:OpenHome()
        end
        if base then return base(self, id, ...) end
    end
    local open = C.OpenEmbedded
    function C:OpenEmbedded(key, title, ...)
        if key == "@allsettings" then key, title = GS.HOME, L["Settings"] end
        return open(self, key, title, ...)
    end
end
