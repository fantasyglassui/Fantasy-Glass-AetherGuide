-- AetherGuide/ConceptARoles.lua
-- Concept A: how each card is presented (development overlay 10). A card
-- still carries the same title, lines, buttons, map and progress the views
-- read from the other modules; this file gives it a role and works out its
-- layout, without making frames:
--   guidehero      the current guide with its picture and progress
--   recommend      what to do next: rows with where each idea comes from
--   timeline       steps numbered with the guide's own step numbers
--   risk           the danger list (never folds)
--   collection     progress rings for each kind of collection
--   journal        recent activity and recorded trades
--   professionlist professions with their icons and skill meters
--   professionhero the picked profession with its picture
--   materials      what a craft needs, with a meter when both counts are known
--   wallet         your gold with the gold picture
--   catalog        a guide in the browser, with the picture for its kind
--   guidepreview   one guide in the browser
--   directory      lists of places to go (guides, tools, dungeons)
--   settings       settings with their current value
--   map            a route preview; metric a progress card; detail the rest
-- Every number shown comes from the card; nothing is filled in.
-- C:PresentationPlan places the cards for the view: its own column shares
-- per view, rows as tall as their contents, the home view made tighter when
-- it would not fit and scrolling when it still doesn't.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not C then return end
local U = C.U
local Safe, Str, Finite, Clamp, Setting = U.Safe, U.Str, U.Finite, U.Clamp, U.Setting

C.PAGE_SUBTITLES = {
    home = L["Your adventure at a glance"], guides = L["Find, preview and continue guides"],
    routes = L["Guide points and travel planning"], quests = L["Objectives and quest details"],
    director = L["What to do next and planning"], dungeons = L["Instances, encounters and getting ready"],
    professions = L["Training, recipes, materials and projects"], gold = L["Your gold and what you've recorded"],
    collections = L["Collections, discoveries and reputation"], tools = L["Knowledge, guide making and tools"],
    analytics = L["Numbers from your own play"], settings = L["Look, controls and compatibility"],
}

-- The picture for a kind of guide (Dashboard.lua's kinds).
C.KIND_ART = { leveling = C.ART_GUIDE, class = C.ART_GUIDE, endgame = C.ART_GUIDE, events = C.ART_GUIDE, more = C.ART_GUIDE,
    dungeons = C.ART_WORLD, exploring = C.ART_WORLD, collecting = C.ART_WORLD, pvp = C.ART_WORLD,
    professions = C.ART_PROFESSION, gold = C.ART_GOLD }

-- The role of each home card, by its name (it can be moved).
C.HOME_ROLES = { guide = "guidehero", director = "recommend", route = "map", quest = "timeline", profession = "professionhero",
    risk = "risk", collection = "collection", activity = "journal", pinned = "directory" }

-- Roles by place for the views whose cards don't move.
C.VIEW_ROLES = {
    guides = { "guidehero", "recommend", "directory", "detail", "detail", "detail" },
    routes = { "map", "timeline", "detail", "directory" },
    quests = { "directory", "detail", "timeline", "guidehero", "detail", "risk", "detail" },
    director = { "directory", "detail", "guidehero", "risk", "detail" },
    dungeons = { "directory", "dungeonhero", "detail", "detail" },
    collections = { "directory", "detail", "collection", "directory", "directory", "directory" },
    tools = { "directory", "directory", "directory", "directory" },
    analytics = { "metric", "directory", "journal", "detail", "detail", "detail" },
    settings = { "settings", "detail", "directory", "directory" },
    gold = { "wallet", "journal", "directory", "recommend", "detail", "journal", "materials", "metric" },
    profoverview = { "professionlist", "professionhero", "timeline", "materials", "map", "professionlist", "recommend", "directory" },
    proftab = { "professionhero", "directory", "directory", "directory" },
    profmarkets = { "directory", "directory", "materials", "directory" },
    profcustom = { "map", "timeline", "directory", "directory" },
}

-- The banner picture behind a role, if it has one.
C.ROLE_BANNERS = { professionhero = C.ART_PROFESSION, wallet = C.ART_GOLD, dungeonhero = C.ART_WORLD }

-- Rows that sit on their own plate (and get an icon or a number).
C.STRUCTURED = { goalgrid = true, recommend = true, timeline = true, risk = true, journal = true, directory = true, professionlist = true,
    materials = true, settings = true }

local ROLE_ICONS = { goalgrid = "star", recommend = "star", risk = "risk", journal = "clock", directory = "guides", materials = "bag",
    professionlist = "professions", settings = "settings" }

function C:PanelRole(d)
    if type(d.presentation) == "string" then return d.presentation end
    if d.map then return "map" end
    if type(d.metrics) == "table" and #d.metrics > 0 then return "collection" end
    if d.progress ~= nil then return "metric" end
    return "detail"
end

-- A line of a card as the renderer needs it. Pure.
function C.LineModel(v, role, index)
    local t = type(v) == "table" and v or { label = v }
    local label, sub = Str(t.label), Str(t.subtitle)
    local run = type(t.run) == "function" and t.run or nil
    local icon = t.icon
    if icon == nil and C.STRUCTURED[role] then icon = ROLE_ICONS[role] end
    local tip = type(t.tip) == "string" and t.tip ~= "" and t.tip or (label .. (sub ~= "" and ("\n" .. sub) or ""))
    return { label = label, subtitle = sub, icon = icon, run = run, tip = tip,
        number = (role == "timeline" or role == "map") and label ~= "" and (Finite(t.number) or (type(v) == "table" and index or nil)) or nil,
        selected = t.selected == true, progress = Finite(t.progress), value = Str(t.value), tone = t.tone }
end

-- How tall a text is at this width: the game's measure when there is one,
-- else a guess from the letters (UTF-8 aware). Returns height, lines,
-- line height. For layout only.
function C:TextMeasure(value, width, size, maxLines)
    value = type(value) == "string" and value or ""
    width, size, maxLines = math.max(32, Finite(width) or 32), Clamp(Finite(size) or 13, 8, 72), math.floor(Clamp(Finite(maxLines) or 6, 1, 100))
    local A = E.Access
    local mult = A and A.ScaleFor and Safe(A.ScaleFor, Setting("accessTextScale"), C:LargeText()) or (C:LargeText() and 1.25 or 1)
    mult = Clamp(mult, 1, 1.5)
    local lineH = math.ceil(size * 1.18 * mult)
    local lines = 0
    local m = self.measureText
    if m and value ~= "" then
        m:SetWidth(width)
        m:SetText(value)
        local h = Finite(Safe(m.GetStringHeight, m))
        if h and h > 0 then lines = math.max(1, math.ceil(h / lineH)) end
    end
    if lines == 0 then
        local per = math.max(6, math.floor(width / (size * 0.56 * mult)))
        for s in (value .. "\n"):gmatch("(.-)\n") do
            local _, cont = s:gsub("[\128-\191]", "")
            lines = lines + math.max(1, math.ceil((#s - cont) / per))
        end
    end
    lines = math.min(maxLines, math.max(1, lines))
    return lines * lineH, lines, lineH
end

-- The layout of one card at width w: rows, picture, rings, map, progress
-- and buttons, in card coordinates. tight: the smaller home layout. No frames.
function C:PanelMeasure(d, w, tight)
    local role = self:PanelRole(d)
    local spec = { role = role, rows = {}, w = w, h = 42, top = 36, actionCount = 0 }
    if d.collapsed then return spec end
    local home = self.tab == "home" and not self.embedded
    local small = home or tight
    local inset = 12
    local y = small and 35 or 38
    spec.top = y
    local art = C:ArtOn()
    local pictured = role == "guidehero" or role == "guidepreview" or role == "catalog"
    if art and pictured and w >= 260 then
        local catalog = role == "catalog"
        spec.art = d.art or (catalog and C.KIND_ART[d.kind]) or C.ART_GUIDE
        spec.artW = math.min(catalog and 85 or 144, math.floor(w * (catalog and 0.27 or 0.31)))
        spec.artH = catalog and 60 or (tight and 60 or (small and 76 or 82))
    end
    spec.banner = d.banner or C.ROLE_BANNERS[role]
    local rows = d.lines or {}
    if role == "collection" and type(d.metrics) == "table" and #d.metrics > 0 then
        spec.metricCount = math.min(w >= 310 and 3 or 2, #d.metrics)
        spec.ringY, spec.ringH = y, tight and 64 or (small and 77 or 92)
        y = y + spec.ringH + 3
        -- The total, and any kinds without a ring of their own.
        local keep = { rows[1] }
        for j = spec.metricCount + 1, #d.metrics do
            local m = d.metrics[j]
            keep[#keep + 1] = m.label .. ": " .. m.done .. " / " .. m.total
        end
        rows = keep
    end
    local rowX = inset + (spec.art and spec.artW + 12 or 0)
    local rowW = w - rowX - inset
    local structured = C.STRUCTURED[role] == true
    local base = C.RowHeight() - 1
    local big = role == "guidehero" or role == "guidepreview" or role == "catalog" or role == "wallet"
        or role == "professionhero" or role == "dungeonhero"
    -- Goal tiles (overlay 11): side by side, two or three across when there's room.
    local cols, gap = 1, 8
    if role == "goalgrid" then
        cols = w >= 610 and 3 or (w >= 330 and 2 or 1)
        rowW = math.floor((w - 2 * inset - (cols - 1) * gap) / cols)
    end
    local sideMap = d.map and d.sideRoute and w >= 340 and #rows > 0
    if sideMap then
        spec.mapX, spec.mapW = inset, math.floor((w - 2 * inset - 8) * 0.55)
        rowX = spec.mapX + spec.mapW + 8
        rowW = w - rowX - inset
    end
    local rowTop, rowH = y, 0
    for j = 1, math.min(#rows, C.MAX_ROWS) do
        local r = C.LineModel(rows[j], role, j)
        local fullObjective = role == "guidehero" and d.fullObjective and j == 3
        if fullObjective then
            if spec.art then y = math.max(y, spec.top + spec.artH + 7) end
            rowX, rowW = inset, w - 2 * inset
        end
        local size = big and j == 1 and (small and 16 or 17) or (small and 12 or 13)
        local left = (r.icon or r.number) and 28 or 4
        local right = r.run and 20 or 4
        if r.value ~= "" then
            if rowW >= 155 then
                r.valueW = math.min(92, math.floor(rowW * 0.37))
                right = right + r.valueW + 5
            elseif r.subtitle == "" then
                r.subtitle, r.value, r.stackedValue = r.value, "", true
            else
                r.label, r.value = r.label .. "  ·  " .. r.value, ""
            end
        end
        local avail = math.max(40, rowW - left - right)
        local maxLines = (role == "guidehero" and j == 1) and 3 or (tight and 1 or (small and 2 or ((role == "detail" or role == "guidepreview") and 4 or 3)))
        if fullObjective then maxLines = tight and 3 or 6 end
        local th, lines, lh = self:TextMeasure(r.label, avail, size, maxLines)
        local sh, sl = 0, 0
        if r.subtitle ~= "" and (not tight or r.stackedValue) then sh, sl = self:TextMeasure(r.subtitle, avail, 11, small and 1 or 2) end
        local pad = fullObjective and 6 or (structured and 3 or 1)
        local body = th + (sh > 0 and sh + 2 or 0) + (r.progress and 9 or 0)
        r.x, r.y, r.w = rowX, y, rowW
        r.h = math.max(structured and base + 3 or base, body + pad * 2)
        r.pad, r.left, r.right, r.size, r.textH, r.maxLines, r.subH, r.subLines, r.lineH = pad, left, right, size, th, lines, sh, sl, lh
        r.structured = structured and not fullObjective
        if fullObjective then r.selected = false end
        spec.rows[j] = r
        if cols > 1 then
            -- In the grid: next column, or a new row as tall as its tallest tile.
            local c = (j - 1) % cols
            r.x, r.y = rowX + c * (rowW + gap), rowTop
            rowH = math.max(rowH, r.h)
            if c == cols - 1 or j == math.min(#rows, C.MAX_ROWS) then
                for k = j - c, j do spec.rows[k].h = rowH end
                rowTop = rowTop + rowH + gap
                y, rowH = rowTop, 0
            end
        else
            y = y + r.h + (structured and 3 or 1)
        end
    end
    if spec.art then y = math.max(y, spec.top + spec.artH + 7) end
    if d.map then
        spec.mapY = sideMap and spec.top or y
        spec.mapH = math.floor(Clamp(Finite(d.mapHeight) or 140, 84, 270))
        if tight then spec.mapH = 84 end
        y = math.max(y, spec.mapY + spec.mapH + 7)
    end
    if d.progress ~= nil and role ~= "collection" then
        spec.progressY = y + 3
        spec.progressH = role == "guidehero" and 15 or 9
        y = y + spec.progressH + 10
    end
    spec.actionCount = math.min(#(d.actions or {}), C.MAX_ACTIONS)
    local cols = (spec.actionCount <= 1 or w < 300) and 1 or 2
    if w >= 500 and spec.actionCount >= 3 then cols = math.min(spec.actionCount, 3) end
    -- Guided mode: a label too long for its half of the card gets the whole width.
    if C.Guided() and cols > 1 then
        local slot = math.floor((w - 24 - (cols - 1) * 6) / cols)
        for j = 1, spec.actionCount do
            local a = d.actions[j]
            if a and #Str(a.label) * 7 > slot - 16 then cols = 1; break end
        end
    end
    spec.actionCols, spec.actionRows = cols, math.ceil(spec.actionCount / cols)
    y = y + (spec.actionRows > 0 and spec.actionRows * 29 + 5 or 0)
    spec.h = math.max(84, y + 9)
    return spec
end

-- Column shares, row by row, for each view (the last row repeats).
C.VIEW_SHARES = {
    home = { { .49, .51 }, { .46, .27, .27 }, { .30, .41, .29 }, { 1 } },
    profoverview = { { .34, .66 }, { .31, .31, .38 }, { .34, .34, .32 } },
    gold = { { .43, .57 }, { .33, .36, .31 }, { .34, .33, .33 } },
    guides = { { .45, .55 }, { .45, .55 } },
    routes = { { .55, .45 }, { .50, .50 } }, quests = { { .45, .55 }, { .50, .50 } },
    director = { { .45, .55 }, { .50, .50 } }, dungeons = { { .45, .55 }, { .50, .50 } },
    collections = { { .42, .58 }, { .5, .5 } }, settings = { { .56, .44 }, { .56, .44 } },
    analytics = { { .46, .54 }, { .5, .5 }, { .5, .5 } }, tools = { { .5, .5 } }, proftab = { { .45, .55 }, { .50, .50 } }, profrecipes = { { .45, .55 }, { .50, .50 } }, profplanner = { { .45, .55 }, { .50, .50 } }, profmaterials = { { .45, .55 }, { .50, .50 } }, profmarkets = { { .45, .55 }, { .50, .50 } }, profcustom = { { .55, .45 }, { .50, .50 } },
    ["@guides"] = { { .66, .34 }, { .333, .334, .333 } }, ["@guidepreview"] = { { .62, .38 }, { 1 } },
    page = { { .58, .42 }, { .5, .5 } },
}
-- Keep the mockup row composition when the dashboard needs tighter cards.
C.TIGHT_SHARES = { home = { { .49, .51 }, { .46, .27, .27 }, { .30, .41, .29 }, { 1 } } }
-- On a narrow window: two across at most.
C.NARROW_SHARES = {
    home = { { .5, .5 }, { .5, .5 } }, profoverview = { { .34, .66 }, { .5, .5 }, { .56, .44 } },
    gold = { { .43, .57 }, { .5, .5 } }, ["@guides"] = { { .66, .34 }, { .5, .5 } },
}

function C:ViewKey()
    if self.embedded then
        if C.VIEW_SHARES[self.embedded] then return self.embedded end
        return C.GUIDE_PAGES and C.GUIDE_PAGES[self.embedded] and "@guides" or "page"
    end
    if self.tab == "professions" then
        if self.profTab == "recipes" then return "profrecipes" end
        if self.profTab == "planner" then return "profplanner" end
        if self.profTab == "materials" then return "profmaterials" end
        if self.profTab == "markets" then return "profmarkets" end
        if self.profTab == "custom" then return "profcustom" end
        return self.profTab == "overview" and "profoverview" or "proftab"
    end
    return self.tab
end

-- Where each card goes: { x, y, w, h, measure, index } per card, and the
-- height of it all. viewport: the visible height; the home view is made
-- tighter when it would not fit; a view shorter than the window shares the
-- rest of the height (a page inside the window keeps its own size). Fit
-- says whether it fits without scrolling.
function C:PresentationPlan(cards, width, columns, viewport)
    viewport = Finite(viewport)
    if viewport and viewport <= 0 then viewport = nil end
    width = math.max(1, math.floor(Finite(width) or 260))
    columns = math.floor(Clamp(Finite(columns) or 3, 1, 3))
    local key = self:ViewKey()
    local narrow = width < 730 or columns < 3
    local shares = (narrow and C.NARROW_SHARES[key]) or C.VIEW_SHARES[key] or C.VIEW_SHARES.page
    if self.modernGlass and key == "home" then
        shares = narrow and { {1}, {0.42, 0.58}, {1}, {0.5, 0.5} }
            or { {1}, {0.25, 0.45, 0.30}, {0.55, 0.45} }
    elseif self.modernGlass and key == "guides" then
        shares = { {1}, {0.43, 0.57} }
    elseif self.modernGlass and key == "tools" then
        shares = narrow and { {1}, {0.5, 0.5} } or { {1}, {1, 1, 1} }
    end
    local aligned = key == "home" or key == "gold" or key == "profoverview" or key == "dungeons" or key == "profrecipes" or key == "profplanner" or key == "profmaterials" or key == "profmarkets" or key == "profcustom" or key == "collections" or key == "quests" or key == "director" or key == "analytics"
    local weighted = false -- view shares, rather than implicit card weights, define the paired dashboard
    local gutter = 12
    local function Build(tight)
        local plan, rows = {}, {}
        local shares = (tight and not self.modernGlass and not narrow and C.TIGHT_SHARES[key]) or shares
        local y, first, g = 0, 1, 1
        while first <= #cards and first <= C.MAX_CARDS do
            local weights = width < 540 and { 1 } or shares[math.min(g, #shares)]
            g = g + 1
            local count = math.min(#weights, #cards - first + 1, C.MAX_CARDS - first + 1, narrow and 2 or 3, columns)
            -- A card's own share (or, on home, its name's) for the whole row
            -- when any card has one; else the view's shares.
            local wts, total, own = {}, 0, false
            for k = 1, count do
                local d = cards[first + k - 1]
                if Finite(d.weight) or (weighted and first > 1 and C.WIDE_CARDS[d.key]) then own = true end
            end
            for k = 1, count do
                local d = cards[first + k - 1]
                wts[k] = own and (Finite(d.weight) or (weighted and C.WIDE_CARDS[d.key]) or 1) or weights[k]
                wts[k] = Clamp(Finite(wts[k]) or 1, 0.25, 4)
                total = total + wts[k]
            end
            local avail = width - (count - 1) * gutter
            local x, h, row = 0, 0, {}
            for k = 1, count do
                local minimum = math.min(220, math.floor(avail / count))
                local w = k == count and (width - x) or minimum + math.floor((avail - count * minimum) * wts[k] / total)
                local d = cards[first + k - 1]
                local m = self:PanelMeasure(d, w, tight)
                local e = { x = x, y = y, w = w, h = m.h, measure = m, index = first + k - 1 }
                row[#row + 1] = e
                h = math.max(h, m.h)
                x = x + w + gutter
            end
            for _, e in ipairs(row) do
                if aligned and not cards[e.index].collapsed then e.h = h end
                plan[e.index] = e
            end
            rows[#rows + 1] = { entries = row, y = y, h = h }
            first = first + count
            y = y + h + gutter
        end
        return plan, rows, math.max(1, y - gutter)
    end
    local plan, rows, total = Build(false)
    local tight = false
    if key == "home" and viewport and total > viewport and width < 540 then
        plan, rows, total = Build(true)
        tight = true
    end
    -- Shorter than the window: the rows share the rest (not on a page).
    if viewport and total < viewport and not self.embedded and #rows > 0 and not C.Guided() then
        local extra = viewport - total
        local each = math.floor(extra / #rows)
        local shift = 0
        for j, r in ipairs(rows) do
            local add = each + (j == #rows and (extra - each * #rows) or 0)
            for _, e in ipairs(r.entries) do
                e.y = e.y + shift
                if not cards[e.index].collapsed then e.h = math.max(e.h, r.h) + add end
            end
            shift = shift + add
        end
        total = viewport
    end
    -- A map uses the height it was given (up to 90 more), not empty space.
    for _, e in pairs(plan) do
        local m = e.measure
        if m.mapY and e.h > m.h then
            local grow = math.min(90, e.h - m.h)
            m.mapH = m.mapH + grow
            if m.progressY then m.progressY = m.progressY + grow end
            m.h = m.h + grow
        end
    end
    return plan, total, (not viewport) or total <= viewport, tight
end

---------------------------------------------------------------------------
-- Roles for the view's cards (copies: the cards read stay as they were)
---------------------------------------------------------------------------
local function Copy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end

function C:ComposeView(cards)
    local out = {}
    local key = self:ViewKey()
    local roles = C.VIEW_ROLES[key]
    for j, d in ipairs(cards or {}) do
        if j > C.MAX_CARDS then break end
        local v = Copy(d)
        if not v.presentation then
            if key == "home" then v.presentation = C.HOME_ROLES[v.key]
            elseif roles then v.presentation = roles[j] end
        end
        -- A collection card without counts is just text.
        if v.presentation == "collection" and not (type(v.metrics) == "table" and #v.metrics > 0) then v.presentation = "detail" end
        if v.presentation == "professionhero" and C.prof then v.iconKey = v.iconKey or C.prof end
        out[j] = v
    end
    return out
end

-- The game's own icons when the atlas is off (high contrast, art off).
C.PROFESSION_ICONS = { Herbalism = "Trade_Herbalism", Alchemy = "Trade_Alchemy", Mining = "Trade_Mining",
    Skinning = "INV_Misc_Pelt_Wolf_01", Enchanting = "Trade_Engraving", Engineering = "Trade_Engineering",
    Tailoring = "Trade_Tailoring", Cooking = "INV_Misc_Food_15", Fishing = "Trade_Fishing", ["First Aid"] = "Spell_Holy_SealOfSacrifice",
    Blacksmithing = "Trade_BlackSmithing", Jewelcrafting = "INV_Misc_Gem_01", Inscription = "INV_Scroll_01",
    Leatherworking = "Trade_LeatherWorking",
    star = "INV_Misc_Spyglass_02", risk = "Ability_Warrior_Revenge", clock = "INV_Misc_PocketWatch_01", bag = "INV_Misc_Bag_10",
    guides = "INV_Misc_Book_11", quests = "INV_Misc_Note_01", gold = "INV_Misc_Coin_01", professions = "Trade_BlackSmithing",
    settings = "INV_Misc_Gear_01", dungeons = "INV_Sword_04" }

-- The rail: the view you're on stands out; the others are quiet lines.
function C:PaintNavigation(b, selected)
    self:Paint(b, "button", selected)
    if self:ArtOn() and not selected then
        self:Gradient(b, "button", false, false)
        b:SetBackdropColor(0, 0, 0, 0.05)
        b:SetBackdropBorderColor(0, 0, 0, 0)
        if b.conceptAShine then b.conceptAShine:Hide() end
    end
    if b.navRule then b.navRule:SetShown(self:ArtOn() and not selected) end
end
