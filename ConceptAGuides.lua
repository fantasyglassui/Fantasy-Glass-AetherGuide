-- AetherGuide/ConceptAGuides.lua
-- Concept A: the guide browser (development overlay 9), inside the window.
--   @guides        recommended, all or favorite guides, filtered by kind,
--                  level and pack and by the words in the search box, six
--                  to a page
--   @guidefilters  the filters
--   @guidepreview  one guide: where you are in it, its next steps and
--                  points. Nothing changes until you press Select (or Load
--                  for an installed guide that isn't loaded yet).
-- The list is the usual dashboard's (Dashboard.lua D.Collect): only guides
-- for your faction and class, the ones you have, the installed ones not
-- loaded yet, and pack guides you don't have (never downloaded: the
-- preview says which pack and where to get it). Favorites are the guide
-- menu's own. Selecting goes through Engine:SelectGuide, which keeps your
-- place in the guide. The filters last for the session; nothing new is saved.
-- Opens from the Guides view, the dashboard's guide card, and (while the
-- Concept A dashboard is on) the tracker's guide name.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not C then return end
local U = C.U
local Safe, Str, Finite, Clamp = U.Safe, U.Str, U.Finite, U.Clamp
local Card = C.Card

C.GUIDE_PAGES = { ["@guides"] = true, ["@guidefilters"] = true, ["@guidepreview"] = true }
C.GUIDE_PAGE_SIZE = 6
C.GUIDE_QUERY_MAX = 80
C.GUIDE_MODES = { recommended = true, all = true, favorites = true }

local function D() return E.Dashboard end

function C:GuideFilters()
    self.guideFilter = self.guideFilter or { mode = "recommended", kind = "all", level = false, owned = true, query = "", pack = "all" }
    return self.guideFilter
end

-- Every guide you could pick (D.Collect), read again when the guides change.
function C:GuideCatalog()
    local rev = E.registryRevision
    if self.guideCatalog and self.guideCatalogRev == rev then return self.guideCatalog end
    local out = {}
    local d = D()
    local list = d and d.Collect and Safe(d.Collect)
    if type(list) ~= "table" then
        -- Without the dashboard: the loaded guides for your faction only.
        list = {}
        local faction = UnitFactionGroup and Safe(UnitFactionGroup, "player")
        for _, g in ipairs(Safe(E.GetOrderedGuides, E) or {}) do
            if type(g) == "table" and g.kind ~= "class" and (not g.faction or g.faction == "Both" or g.faction == faction) then
                list[#list + 1] = { id = g.id, title = g.title, category = g.category, kind = "more", guide = g, owned = true,
                    minLevel = Finite(g.minLevel), maxLevel = Finite(g.maxLevel) }
            end
        end
    end
    local seen = {}
    for _, e in ipairs(list) do
        if type(e) == "table" and type(e.id) == "string" and type(e.title) == "string" and not seen[e.id] then
            seen[e.id] = true
            out[#out + 1] = e
        end
    end
    self.guideCatalog, self.guideCatalogRev = out, rev
    return out
end

function C:FindGuideEntry(id)
    for _, e in ipairs(self:GuideCatalog()) do if e.id == id then return e end end
    return nil
end

local function Starred(id)
    local d = D()
    return d and d.IsStarred and Safe(d.IsStarred, id) == true or false
end

local function StateOf(e)
    local d = D()
    if not (d and d.StateOf) then return nil, nil, false end
    return Safe(d.StateOf, e)
end

-- Near your level (the guide menu's own test: 2 under to 3 over).
local function Fits(e, level)
    local d = D()
    if d and d.Fits then return Safe(d.Fits, e, level) == true end
    if not e.minLevel and not e.maxLevel then return true end
    return level >= (e.minLevel or 1) - 2 and level <= (e.maxLevel or 60) + 3
end

-- The pack an entry comes with ("" for AetherGuide itself).
local function PackOf(e) return type(e.addon) == "string" and e.addon or "" end

-- The guides that pass the filters, best first. opts = { level, active,
-- starred(id), state(e) -> text, pct, finished }. Recommended: the guide
-- you're on, guides you've started and not finished, leveling guides for
-- your level and your favorites; uninstalled packs never. Pure but for opts.
function C.GuideResults(entries, f, opts)
    f, opts = f or {}, opts or {}
    local level = Finite(opts.level) or 1
    local starred = opts.starred or function() return false end
    local state = opts.state or function() return nil, nil, false end
    local words = {}
    for w in Str(f.query):lower():gmatch("%S+") do words[#words + 1] = w end
    local out = {}
    for _, e in ipairs(entries or {}) do
        local _, pct, finished = state(e)
        local started = (Finite(pct) or 0) > 0 and not finished
        local fav = starred(e.id) == true
        local near = Fits(e, level)
        local ok
        if f.mode == "favorites" then ok = fav
        elseif f.mode == "all" then ok = true
        else
            ok = e.owned ~= false and not finished and (e.id == opts.active or started or fav or (e.kind == "leveling" and near))
        end
        ok = ok and (not f.owned or e.owned ~= false)
            and ((f.kind or "all") == "all" or e.kind == f.kind)
            and (not f.level or near)
            and ((f.pack or "all") == "all" or PackOf(e) == f.pack)
        if ok and #words > 0 then
            local hay = (e.title .. " " .. Str(e.category) .. " " .. Str(e.blurb) .. " " .. Str(e.kind)):lower()
            for _, w in ipairs(words) do if not hay:find(w, 1, true) then ok = false; break end end
        end
        if ok then
            local rank = e.id == opts.active and 0 or started and 1 or finished and 5
                or (e.kind == "leveling" and near) and 2 or fav and 3 or 4
            out[#out + 1] = { entry = e, rank = rank, favorite = fav }
        end
    end
    table.sort(out, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        local x, y = a.entry, b.entry
        if (x.owned ~= false) ~= (y.owned ~= false) then return x.owned ~= false end
        if x.title ~= y.title then return x.title < y.title end
        return x.id < y.id
    end)
    return out
end

local function Level() return Finite(UnitLevel and Safe(UnitLevel, "player")) or 1 end
local function ActiveId()
    local _, _, g = C:Active()
    return g and g.id
end

-- What GuideResults needs to know about you (for the guide wizard too).
function C:GuideOpts()
    return { level = Level(), active = ActiveId(), starred = Starred, state = StateOf }
end

function C:CurrentGuideResults()
    return C.GuideResults(self:GuideCatalog(), self:GuideFilters(),
        { level = Level(), active = ActiveId(), starred = Starred, state = StateOf })
end

---------------------------------------------------------------------------
-- Opening and filtering
---------------------------------------------------------------------------
-- mode: recommended, all or favorites (the other filters start over); kind
-- to show one kind of guide straight away.
function C:OpenGuideBrowser(mode, kind)
    if not U.NotInFight() then return false end
    local f = self:GuideFilters()
    if C.GUIDE_MODES[mode] then
        f.mode, f.kind, f.level, f.owned, f.query, f.pack = mode, kind or "all", false, true, "", "all"
        if self.search then self.search:SetText("") end
    end
    self.guidePage, self.guidePreview, self.guideBackTo = 1, nil, nil
    self.tab = "guides"
    if not self:IsShown() then self:Show() end
    return self:OpenEmbedded("@guides")
end

function C.BrowseAction(label, mode, kind)
    return { label = label, run = function() C:OpenGuideBrowser(mode, kind) end }
end

function C:GuideSearch(q)
    if not U.NotInFight() then return false end
    local f = self:GuideFilters()
    f.query = Str(q):sub(1, C.GUIDE_QUERY_MAX)
    if f.query:match("%S") then f.mode = "all" end
    self.guidePage = 1
    self.tab = "guides"
    return self:OpenEmbedded("@guides")
end

C.GUIDE_FILTER_KEYS = { kind = true, level = true, owned = true, pack = true }
function C:GuideFilter(key, value)
    if not (C.GUIDE_FILTER_KEYS[key] and U.NotInFight()) then return false end
    local f = self:GuideFilters()
    f[key] = value
    if key == "kind" and f.mode == "recommended" and value ~= "all" then f.mode = "all" end
    self.guidePage = 1
    return self:OpenEmbedded("@guides")
end

function C:GuidePage(delta)
    self.guidePage = (self.guidePage or 1) + delta
    self.embedRows = nil
    self:Render()
end

-- A look at one guide; nothing changes.
function C:GuidePreview(id)
    if not (U.NotInFight() and self:FindGuideEntry(id)) then return false end
    self.guidePreview = id
    return self:OpenEmbedded("@guidepreview")
end

-- An installed guide that isn't loaded: loaded now, through the guide
-- loader (CampaignLoader.lua), on this click only. Your guide stays.
function C:LoadPreviewGuide(id)
    if not U.NotInFight() or self.guidePreview ~= id then return false end
    local e = self:FindGuideEntry(id)
    if not e or e.owned == false then return self:PageFail(L["That guide comes with a pack you don't have."]) end
    if not e.guide and E.EnsureGuideLoaded then Safe(E.EnsureGuideLoaded, E, id) end
    self.guideCatalog = nil
    e = self:FindGuideEntry(id)
    if not (e and e.guide) then return self:PageFail(L["That guide could not be loaded."]) end
    self.embedRows = nil
    self:Render()
    return true
end

-- Select it: Engine:SelectGuide, which picks up where you left off.
function C:SelectPreviewGuide(id)
    if not U.NotInFight() or self.guidePreview ~= id then return false end
    local e = self:FindGuideEntry(id)
    if not (e and e.owned ~= false and e.guide) then return self:PageFail(L["Load the guide first."]) end
    if Safe(E.SelectGuide, E, id) == true then
        self.guidePreview = nil
        self:Hide()
        return true
    end
    return self:PageFail(L["That guide could not be loaded."])
end

function C:ToggleFavoriteGuide(id)
    local d = D()
    if not (d and d.ToggleStar and self:FindGuideEntry(id)) then return false end
    Safe(d.ToggleStar, d, id)
    self.embedRows = nil
    self:Render()
    return true
end

---------------------------------------------------------------------------
-- The pages (cards)
---------------------------------------------------------------------------
local function KindName(id)
    local d = D()
    for _, k in ipairs(d and d.KINDS or {}) do if k.id == id then return k.label end end
    return id == "all" and L["All kinds"] or Str(id)
end

local function LevelText(e)
    local d = D()
    if d and d.LevelText then return Str(Safe(d.LevelText, e)) end
    return L["Any level"]
end

local function PackName(addon)
    if addon == "" then return "AetherGuide" end
    local d = D()
    return d and d.PackName and Str(Safe(d.PackName, addon)) or addon
end

-- Loaded, installed but not loaded, or a pack you don't have.
function C.GuideStatus(e)
    if e.owned == false then return L["Pack not installed"] end
    if e.unloaded or not e.guide then return L["Installed, not loaded"] end
    return L["Loaded"]
end

local MODE_NAMES = { recommended = L["Recommended for you"], all = L["All guides"], favorites = L["Favorites"] }

local function Header(f, count)
    local words = f.query ~= "" and f.query or L["none"]
    local packs = (f.pack or "all") == "all" and L["All packs"] or PackName(f.pack)
    return Card(L["Find a guide"], {
        MODE_NAMES[f.mode] .. "  ·  " .. KindName(f.kind) .. "  ·  " .. packs,
        (L["Your level: %d"]):format(Level()) .. "  ·  " .. (f.level and L["Near your level"] or L["Any level"]),
        (L["Search: %s"]):format(words) .. "  ·  " .. (L["%d guides"]):format(count),
    }, {
        C.BrowseAction(L["Recommended for you"], "recommended"), C.BrowseAction(L["All guides"], "all"),
        C.BrowseAction(L["Favorites"], "favorites"),
        { label = L["Filters"], run = function() C:OpenEmbedded("@guidefilters") end },
    }, nil, nil, nil, "guide")
end

C.CARD_PAGES = C.CARD_PAGES or {}
C.EMBED_TITLES["@guidefilters"] = L["Find a guide"]
C.EMBED_TITLES["@guidepreview"] = L["Find a guide"]

C.CARD_PAGES["@guides"] = function()
    local f = C:GuideFilters()
    local matches = C:CurrentGuideResults()
    local size = C.GUIDE_PAGE_SIZE
    local pages = math.max(1, math.ceil(#matches / size))
    C.guidePage = math.floor(Clamp(C.guidePage or 1, 1, pages))
    local page = C.guidePage
    local out = { Header(f, #matches),
        Card(L["Results"], { (L["Page %d of %d"]):format(page, pages), L["Preview a guide before you switch to it."] }, {
            { label = L["Previous page"], run = function() C:GuidePage(-1) end },
            { label = L["Next page"], run = function() C:GuidePage(1) end },
            { label = L["Back"], run = function() C:CloseEmbedded() end },
        }, pages > 1 and page / pages or nil) }
    if #matches == 0 then
        out[3] = Card(L["No guides match"], { L["Try All guides, other words or fewer filters."] },
            { C.BrowseAction(L["All guides"], "all"), { label = L["Filters"], run = function() C:OpenEmbedded("@guidefilters") end } })
        return out
    end
    local why = { [0] = L["Your guide now"], [1] = L["You started it"], [2] = L["Fits your level"], [3] = L["Favorite"] }
    for j = (page - 1) * size + 1, math.min(#matches, page * size) do
        local r = matches[j]
        local e = r.entry
        local id = e.id
        local stateText, pct = StateOf(e)
        local lines = { KindName(e.kind) .. "  ·  " .. LevelText(e), C.GuideStatus(e) .. (why[r.rank] and ("  ·  " .. why[r.rank]) or "") }
        if Str(stateText) ~= "" then lines[#lines + 1] = Str(stateText) end
        local d = Card((r.favorite and "* " or "") .. e.title, lines,
            { { label = L["Preview"], run = function() C:GuidePreview(id) end } },
            Finite(pct) and Clamp(pct / 100, 0, 1) or nil, nil, nil, "guide")
        -- Illustrated with the picture for its kind (ConceptARoles.lua).
        d.presentation, d.kind = "catalog", e.kind
        out[#out + 1] = d
    end
    return out
end

-- The pack filter's choices: the packs the guides come with.
function C:GuidePacks()
    local seen, out = {}, {}
    for _, e in ipairs(self:GuideCatalog()) do
        local p = PackOf(e)
        if not seen[p] then seen[p] = true; out[#out + 1] = p end
    end
    table.sort(out)
    return out
end

C.CARD_PAGES["@guidefilters"] = function()
    local f = C:GuideFilters()
    local function Mark(on, text) return (on and "> " or "") .. text end
    local kinds = { { label = Mark(f.kind == "all", L["All kinds"]), run = function() C:GuideFilter("kind", "all") end } }
    for _, k in ipairs(D() and D().KINDS or {}) do
        if k.id ~= "foryou" then
            local id = k.id
            kinds[#kinds + 1] = { label = Mark(f.kind == id, k.label), run = function() C:GuideFilter("kind", id) end }
        end
    end
    local packs = { { label = Mark((f.pack or "all") == "all", L["All packs"]), run = function() C:GuideFilter("pack", "all") end } }
    for _, p in ipairs(C:GuidePacks()) do
        local id = p
        packs[#packs + 1] = { label = Mark(f.pack == id, PackName(id)), run = function() C:GuideFilter("pack", id) end }
    end
    local out = { Card(L["Filters"], {
        L["Only guides for your faction and class are listed."],
        L["Level"] .. ": " .. (f.level and L["Near your level"] or L["Any level"]),
        L["Show"] .. ": " .. (f.owned and L["Guides you have"] or L["Also packs you don't have"]),
    }, {
        { label = L["Level"], run = function() C:GuideFilter("level", not f.level) end },
        { label = L["Show"], run = function() C:GuideFilter("owned", not f.owned) end },
        C.BrowseAction(L["Clear filters"], "all"),
        { label = L["Back"], run = function() C:OpenEmbedded("@guides") end },
    }) }
    for i = 1, #kinds, C.MAX_ROWS do
        local lines = {}
        for j = i, math.min(i + C.MAX_ROWS - 1, #kinds) do lines[#lines + 1] = kinds[j] end
        out[#out + 1] = Card(L["Kind of guide"], lines, {})
    end
    for i = 1, math.min(#packs, C.MAX_ROWS * 3), C.MAX_ROWS do
        local lines = {}
        for j = i, math.min(i + C.MAX_ROWS - 1, #packs) do lines[#lines + 1] = packs[j] end
        out[#out + 1] = Card(L["Pack"], lines, {})
    end
    return out
end

C.CARD_PAGES["@guidepreview"] = function()
    local e = C:FindGuideEntry(C.guidePreview)
    -- Back to where the preview was opened from (the browser, or the guide wizard).
    local back = { label = L["Back"], run = function() C:OpenEmbedded(C.guideBackTo or "@guides") end }
    if not e then return { Card(L["That guide isn't in the list any more."], {}, { back }) } end
    local id = e.id
    local stateText, pct = StateOf(e)
    local lines = { KindName(e.kind) .. "  ·  " .. LevelText(e), C.GuideStatus(e) .. "  ·  " .. PackName(PackOf(e)) }
    if Str(stateText) ~= "" then lines[#lines + 1] = Str(stateText) end
    local blurb = D() and D().BlurbOf and Str(Safe(D().BlurbOf, e)) or Str(e.blurb)
    if blurb ~= "" then lines[#lines + 1] = blurb end
    local actions = {}
    if e.owned == false then
        local note = D() and D().PackNote and Str(Safe(D().PackNote, e)) or ""
        if note ~= "" then lines[#lines + 1] = note end
        actions[1] = { label = L["Get more guides"], run = function() C:Classic("getmore") end }
    elseif not e.guide then
        actions[1] = { label = L["Load to preview"], run = function() C:LoadPreviewGuide(id) end }
    else
        actions[1] = { label = id == ActiveId() and L["Continue guide"] or L["Select this guide"], run = function() C:SelectPreviewGuide(id) end }
    end
    actions[#actions + 1] = { label = Starred(id) and L["Remove from favorites"] or L["Add to favorites"], run = function() C:ToggleFavoriteGuide(id) end }
    actions[#actions + 1] = back
    local out = { Card(e.title, lines, actions, Finite(pct) and Clamp(pct / 100, 0, 1) or nil, nil, nil, "guide") }
    out[1].presentation, out[1].art = "guidepreview", C.KIND_ART and C.KIND_ART[e.kind]
    local g = e.guide
    if type(g) == "table" and type(g.steps) == "table" then
        -- From where you'd carry on.
        local progress = type(AetherGuideCharDB) == "table" and type(AetherGuideCharDB.guideProgress) == "table"
            and AetherGuideCharDB.guideProgress or {}
        local from = math.max(1, math.floor(Finite(progress[id]) or 1))
        local steps = {}
        for _, r in ipairs(C:Steps(g, from, 5)) do steps[#steps + 1] = { label = C.Describe(r.step), number = r.index } end
        if #steps == 0 then steps[1] = L["No steps ahead."] end
        out[#out + 1] = Card(L["Next steps"], steps, {}, nil, nil, nil, "quest")
        out[#out].presentation = "timeline"
        local map = C:RoutePoints(g, from)
        if #map.points > 0 then
            local d = Card(L["Route preview"], { L["Where the next steps are. Not a checked walking path."] }, {}, nil, map, nil, "route")
            d.mapHeight = 190
            out[#out + 1] = d
        end
    else
        out[#out + 1] = Card(L["Next steps"], { e.owned == false and L["The steps show once the pack is installed."]
            or L["Load the guide to see its steps."] }, {})
    end
    return out
end

---------------------------------------------------------------------------
-- On the Guides view
---------------------------------------------------------------------------
function C:RecommendedCard()
    local matches = C.GuideResults(self:GuideCatalog(), { mode = "recommended", kind = "all", owned = true, query = "", pack = "all" },
        { level = Level(), active = ActiveId(), starred = Starred, state = StateOf })
    local lines = {}
    for j = 1, math.min(4, #matches) do
        local e = matches[j].entry
        local id = e.id
        lines[#lines + 1] = { label = e.title .. "  ·  " .. LevelText(e), run = function() C:GuidePreview(id) end }
    end
    if #lines == 0 then lines[1] = L["Nothing to recommend yet. Browse all guides."] end
    return Card(L["Recommended for you"], lines, { C.BrowseAction(L["Recommended for you"], "recommended"),
        C.BrowseAction(L["All guides"], "all"), C.BrowseAction(L["Favorites"], "favorites") }, nil, nil, nil, "guide")
end

C.GUIDE_KIND_SHORTCUTS = { "leveling", "dungeons", "professions", "collecting", "gold", "endgame" }
function C:KindsCard()
    local lines = {}
    for _, id in ipairs(C.GUIDE_KIND_SHORTCUTS) do
        local k = id
        lines[#lines + 1] = { label = KindName(k), run = function() C:OpenGuideBrowser("all", k) end }
    end
    return Card(L["Kinds of guide"], lines, { { label = L["Filters"], run = function() C:OpenGuideBrowser("all"); C:OpenEmbedded("@guidefilters") end },
        { label = L["Get more guides"], run = function() C:Classic("getmore") end } }, nil, nil, nil, "guide")
end

---------------------------------------------------------------------------
-- The tracker's guide name: with the Concept A dashboard on, a click opens
-- the browser instead of the tracker's own menu. Added after the
-- tracker's own click (HookScript), and nothing while Concept A is off.
---------------------------------------------------------------------------
function C:SelectorClicked()
    if not C.Enabled() or U.Fighting() then return false end
    local p = E.trackerParts
    if p and p.menu and p.menu:IsShown() then p.menu:Hide() end
    -- Guided mode: the guide wizard.
    if C.Guided() and self.OpenGoalWizard then return self:OpenGoalWizard() end
    return self:OpenGuideBrowser("recommended")
end

function C:HookGuideSelector()
    local p = E.trackerParts
    if self.selectorHooked or not (p and p.selector and p.selector.HookScript) then return end
    self.selectorHooked = true
    p.selector:HookScript("OnClick", function() C:SelectorClicked() end)
end
E:RegisterCallback("ENGINE_READY", function() C:HookGuideSelector() end)
C:HookGuideSelector()
