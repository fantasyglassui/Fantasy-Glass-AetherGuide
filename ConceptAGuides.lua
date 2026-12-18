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
-- Modern Glass shows three a page, roomy (the whole name, on two lines if
-- it needs them), beside the preview, without scrolling.
C.GLASS_GUIDE_PAGE_SIZE = 3
local function PageSize() return C.modernGlass and C.GLASS_GUIDE_PAGE_SIZE or C.GUIDE_PAGE_SIZE end
C.GUIDE_QUERY_MAX = 80
C.GUIDE_MODES = {
    recommended = "Recommended for you",
    all = "All guides",
    favorites = "Favorites",
    started = "In progress",
}

local function D() return E.Dashboard end

function C:GuideFilters()
    -- Modern Glass opens on the Leveling tab: the main campaign, by level.
    self.guideFilter = self.guideFilter or { mode = self.modernGlass and "all" or "recommended", kind = self.modernGlass and "leveling" or "all",
        level = false, owned = not self.modernGlass, query = "", pack = "all" }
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
-- Campaign families are available for both loaded and on-demand guides.
local function IsMainLevelingRoute(entry)
    local catalog = E.CampaignCatalog
    local family = catalog and catalog.byId and catalog.byId[entry.id]
    if family then return family == "campaign" end
    return entry.id:match("^starter_") ~= nil
        or entry.addon == "AetherGuide_Campaign_Campaign"
        or entry.category == "Complete Campaign (12-60)"
end

function C.GuideResults(entries, f, opts)
    f, opts = f or {}, opts or {}
    local level = Finite(opts.level) or 1
    local starred = opts.starred or function() return false end
    local state = opts.state or function() return nil, nil, false end
    local words = {}
    for w in Str(f.query):lower():gmatch("%S+") do words[#words + 1] = w end
    local activeStarter = type(opts.active) == "string" and opts.active:match("^starter_") ~= nil
    local out = {}
    for _, e in ipairs(entries or {}) do
        local _, pct, finished = state(e)
        local started = (Finite(pct) or 0) > 0 and not finished
        local fav = starred(e.id) == true
        local near = Fits(e, level)
        local ok
        if f.mode == "favorites" then ok = fav
        elseif f.mode == "started" then ok = e.id == opts.active or started
        elseif f.mode == "all" then ok = true
        else
            ok = e.owned ~= false and not finished and (e.id == opts.active or started or fav or (e.kind == "leveling" and near))
        end
        ok = ok and (not f.owned or e.owned ~= false)
            and ((f.kind or "all") == "all" or e.kind == f.kind)
            and (not f.level or near)
            and ((f.pack or "all") == "all" or PackOf(e) == f.pack)
        if ok and opts.routeGroup then
            local main = IsMainLevelingRoute(e)
            -- On a starting zone, the other starting zones are other routes,
            -- not the next chapters of yours.
            if main and activeStarter and e.id ~= opts.active and e.id:match("^starter_") then main = false end
            ok = main == (opts.routeGroup == "campaign")
        end
        if ok and #words > 0 then
            local hay = (e.title .. " " .. Str(e.category) .. " " .. Str(e.blurb) .. " " .. Str(e.kind)):lower()
            for _, w in ipairs(words) do if not hay:find(w, 1, true) then ok = false; break end end
        end
        if ok then
            local rank = e.id == opts.active and 0 or finished and 5
                or (e.kind == "leveling" and near and started) and 1
                or (e.kind == "leveling" and near) and 2 or fav and 3 or 4
            out[#out + 1] = { entry = e, rank = rank, favorite = fav }
        end
    end
    local byLevel = opts.byLevel == true and f.kind == "leveling"
    table.sort(out, function(a, b)
        local x, y = a.entry, b.entry
        if byLevel then
            local xStart, yStart = Finite(x.minLevel) or math.huge, Finite(y.minLevel) or math.huge
            if xStart ~= yStart then return xStart < yStart end
            local xEnd, yEnd = Finite(x.maxLevel) or math.huge, Finite(y.maxLevel) or math.huge
            if xEnd ~= yEnd then return xEnd < yEnd end
        elseif a.rank ~= b.rank then
            return a.rank < b.rank
        end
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

-- Search and explicit pack filters can still find every leveling variant.
local function LevelingGroup(self, filters)
    if self.modernGlass and filters.mode == "all" and filters.kind == "leveling"
        and (filters.pack or "all") == "all" and not Str(filters.query):match("%S") then
        return self.levelingGroup or "campaign"
    end
end

function C:CurrentGuideResults()
    local filters = self:GuideFilters()
    local options = self:GuideOpts()
    options.byLevel = self.modernGlass
    options.routeGroup = LevelingGroup(self, filters)
    return C.GuideResults(self:GuideCatalog(), filters, options)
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
        self.levelingGroup = nil
        f.mode, f.kind, f.level, f.owned, f.query, f.pack = mode, kind or "all", false, mode ~= "all" or not self.modernGlass, "", "all"
        if self.search then self.search:SetText("") end
    end
    self.guidePage, self.guidePreview, self.guideBackTo = 1, nil, nil
    self.guidePageOpen = true
    self.tab = "guides"
    if not self:IsShown() then self:Show() end
    if C.Guided() and not self.modernGlass then return self:OpenEmbedded("@guides") end
    self:CloseEmbedded()
    return true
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
    if C.Guided() and not self.modernGlass then return self:OpenEmbedded("@guides") end
    self:CloseEmbedded()
    return true
end

C.GUIDE_FILTER_KEYS = { kind = true, level = true, owned = true, pack = true }
function C:GuideFilter(key, value)
    if not (C.GUIDE_FILTER_KEYS[key] and U.NotInFight()) then return false end
    local f = self:GuideFilters()
    f[key] = value
    if key == "kind" and f.mode == "recommended" and value ~= "all" then f.mode = "all" end
    self.guidePage = 1
    if C.Guided() and not self.modernGlass then return self:OpenEmbedded("@guides") end
    self:CloseEmbedded()
    return true
end

-- The page (of pageSize rows) that holds the first of these guide ids
-- found in the list; 1 when neither is there.
function C.ChapterPage(matches, pageSize, first, second)
    for _, id in ipairs({ first or false, second or false }) do
        if id then
            for i, m in ipairs(matches or {}) do
                if m.entry and m.entry.id == id then return math.floor((i - 1) / pageSize) + 1 end
            end
        end
    end
    return 1
end

function C:GuidePage(delta)
    self.guidePageOpen = nil
    self.guidePage = (self.guidePage or 1) + delta
    self.embedRows = nil
    self:Render()
end

-- A look at one guide; nothing changes.
function C:GuidePreview(id, backTo)
    if not (U.NotInFight() and self:FindGuideEntry(id)) then return false end
    self.guidePreview = id
    if backTo then self.guideBackTo = backTo
    elseif self.guideBackTo == "@unifiedsearch" then self.guideBackTo = nil end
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

-- A guide's name without the level range at its end ("Westfall, Redridge
-- & Darkshore (12-20)" -> "Westfall, Redridge & Darkshore"): Modern Glass
-- puts the range on the status line, so the whole name has the room. Pure.
function C.GuideShortTitle(title)
    if type(title) ~= "string" then return title end
    local short = title:gsub("%s*%(%d+%s*%-?%s*%d*%)%s*$", "")
    return short ~= "" and short or title
end

-- A list row's name: the guide's shortTitle (9.0) when it has one, else
-- its title without the level range. The detail card keeps the full title.
function C.GuideListTitle(e)
    local g = type(e) == "table" and (e.guide or e) or nil
    local short = type(e) == "table" and (type(e.shortTitle) == "string" and e.shortTitle
        or type(g) == "table" and type(g.shortTitle) == "string" and g.shortTitle) or nil
    if short and short:match("%S") then return short end
    return C.GuideShortTitle(type(e) == "table" and e.title or nil)
end

-- The guide's own description (its description field), or nil.
C.GUIDE_DESCRIPTION_MAX = 200
function C.GuideDescription(e)
    local g = type(e) == "table" and (e.guide or e) or nil
    local text = type(e) == "table" and (type(e.description) == "string" and e.description
        or type(g) == "table" and type(g.description) == "string" and g.description) or nil
    if not text then return nil end
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    return text
end

local function SearchWords(query)
    local out = {}
    for word in query:lower():gmatch("%S+") do out[#out + 1] = word end
    return out
end

local function Matches(haystack, words)
    haystack = haystack:lower()
    for _, word in ipairs(words) do
        if not haystack:find(word, 1, true) then return false end
    end
    return #words > 0
end

local function SavedIndex(id)
    local db = AetherGuideCharDB
    local progress = db and db.guideProgress
    return Finite(type(progress) == "table" and progress[id] or nil)
end

function C:FindGuideAndQuestMatches(query)
    local words = SearchWords(query)
    if #words == 0 then return {}, {} end
    local exactID = tonumber(query:match("^%s*#?(%d+)%s*$"))
    local active = ActiveId()
    local guides, quests, names, maps, located = {}, {}, {}, {}, {}
    if E.PrepareQuestNameSearch then Safe(E.PrepareQuestNameSearch, E) end
    for _, entry in ipairs(self:GuideCatalog()) do
        local g, saved = entry.guide, SavedIndex(entry.id)
        local activeGuide = entry.id == active
        local titleMatch = not exactID and Matches(entry.title, words)
        local guideMatch = titleMatch or (not exactID and Matches(entry.title .. " " .. Str(entry.category) .. " " .. Str(entry.blurb), words))
        local zoneMatch, seen = nil, {}
        for i, step in ipairs(g and g.steps or {}) do
            if type(step) == "table" then
                if not guideMatch and not zoneMatch and not exactID then
                    local map = step.zoneMapId
                    if map and maps[map] == nil then
                        local info = C_Map and Safe(C_Map.GetMapInfo, map)
                        maps[map] = type(info) == "table" and Str(info.name) or ""
                    end
                    local zone = map and maps[map] or ""
                    if zone ~= "" and Matches(entry.title .. " " .. zone, words) then zoneMatch = zone end
                end
                local q = tonumber(step.questId)
                local questAction = step.action == "ACCEPT" or step.action == "COMPLETE" or step.action == "TURNIN"
                if questAction and q and q > 0 and q % 1 == 0 and (not exactID or q == exactID) then
                    if names[q] == nil then names[q] = Str(Safe(E.QuestTitle, E, q, true)) end
                    local name = names[q]
                    if (exactID or Matches(name, words))
                        and (not E.IsStepApplicable or Safe(E.IsStepApplicable, E, step))
                        and not (E.IsStepSkipped and Safe(E.IsStepSkipped, E, entry.id, i)) then
                        local key = q
                        local old = seen[key]
                        -- Prefer the first match at or after the saved anchor.
                        if not old or (old.index < (saved or 1) and i >= (saved or 1)) then
                            local hit = { id = q, name = name ~= "" and name or ("#" .. q), entry = entry,
                                step = step, index = i, priority = activeGuide and 0 or (saved and 1 or 2) }
                            seen[key] = hit
                        end
                    end
                end
            end
        end
        for _, hit in pairs(seen) do quests[#quests + 1] = hit; located[hit.id] = true end
        if guideMatch or zoneMatch then
            guides[#guides + 1] = { entry = entry, zone = zoneMatch,
                priority = (titleMatch and 0 or 4) + (activeGuide and 0 or (saved and 1 or (entry.owned == false and 3 or 2))) }
        end
    end
    -- Reference-only results can open the existing quest dossier.
    if exactID then
        local name = names[exactID] or Str(Safe(E.QuestTitle, E, exactID, true))
        if not located[exactID] and name ~= "" then
            quests[#quests + 1] = { id = exactID, name = name, priority = 3 }
        end
    else
        for id, name in pairs(E.questNames or {}) do
            if not located[id] and type(name) == "string" and Matches(name, words) then
                quests[#quests + 1] = { id = id, name = name, priority = 3 }
            end
        end
    end
    table.sort(guides, function(a, b)
        if a.priority ~= b.priority then return a.priority < b.priority end
        if a.entry.title ~= b.entry.title then return a.entry.title < b.entry.title end
        return a.entry.id < b.entry.id
    end)
    table.sort(quests, function(a, b)
        if a.priority ~= b.priority then return a.priority < b.priority end
        if a.name ~= b.name then return a.name < b.name end
        local ga, gb = a.entry and a.entry.id or "", b.entry and b.entry.id or ""
        if ga ~= gb then return ga < gb end
        if a.id ~= b.id then return a.id < b.id end
        return (a.index or 0) < (b.index or 0)
    end)
    return guides, quests
end

function C:OpenUnifiedSearch(query)
    if not U.NotInFight() then return false end
    query = query:match("^%s*(.-)%s*$")
    -- Vendors and trainers it names, on the map (ServicePins.lua).
    if E.ServicePins then pcall(E.ServicePins.FromSearch, E.ServicePins, query) end
    local guides, quests = self:FindGuideAndQuestMatches(query)
    self.unifiedSearch = { query = query, guides = guides, quests = quests, page = 1 }
    return self:OpenEmbedded("@unifiedsearch", L["Guide and quest search"])
end

local function SearchStatus(entry)
    local saved = SavedIndex(entry.id)
    if entry.id == ActiveId() then return L["Active guide"] end
    if saved and saved > 1 then
        if entry.guide and saved > #entry.guide.steps then return L["Completed"] end
        local progress = (L["Saved step %d"]):format(saved)
        if not entry.guide then return C.GuideStatus(entry) .. "  ·  " .. progress end
        return progress
    end
    return C.GuideStatus(entry)
end

C.CARD_PAGES["@unifiedsearch"] = function()
    local search = C.unifiedSearch
    if not search then return { Card(L["Guide and quest search"], { L["Enter a guide, zone, quest name or quest ID."] }) } end
    local guides, quests = {}, {}
    local pageSize = math.min(6, C.MAX_ROWS)
    local pages = math.max(1, math.ceil(math.max(#search.guides, #search.quests) / pageSize))
    local first = (search.page - 1) * pageSize + 1
    for i = first, math.min(first + pageSize - 1, #search.guides) do
        local hit = search.guides[i]
        local entry = C:FindGuideEntry(hit.entry.id) or hit.entry
        guides[#guides + 1] = { label = entry.title, value = SearchStatus(entry), subtitle = hit.zone, run = function()
            C:GuidePreview(entry.id, "@unifiedsearch")
        end }
    end
    for i = first, math.min(first + pageSize - 1, #search.quests) do
        local hit = search.quests[i]
        quests[#quests + 1] = { label = hit.name, value = "#" .. hit.id, subtitle = hit.entry and hit.entry.title or L["Quest reference"], run = function()
            C.questSearchPreview = hit
            C:OpenEmbedded("@questsearchpreview", L["Quest step preview"])
        end }
    end
    local actions = {
        { label = L["Guide filters"], run = function() C:GuideSearch(search.query) end },
        { label = L["Knowledge Center"], run = function() C:OpenEmbedded("know:" .. search.query, L["Search"]) end },
    }
    if search.page > 1 then actions[#actions + 1] = { label = L["Previous page"], run = function() search.page = search.page - 1; C:Render() end } end
    if search.page < pages then actions[#actions + 1] = { label = L["Next page"], run = function() search.page = search.page + 1; C:Render() end } end
    if #guides == 0 then guides[1] = L["No guide matches on this page."] end
    if #quests == 0 then quests[1] = L["No matching steps in loaded guides on this page."] end
    local summary = { search.query, (L["Page %d of %d"]):format(search.page, pages) }
    return { Card(L["Guides"], guides, {}, nil, nil, nil, "guide"), Card(L["Quest steps"], quests, {}, nil, nil, nil, "quest"),
        Card(L["Guide and quest search"], summary, actions) }
end

local function ResolveQuestHit(hit)
    if not hit or not hit.entry then return end
    local entry = C:FindGuideEntry(hit.entry.id)
    local guide = entry and entry.guide
    if not guide or guide.steps[hit.index] ~= hit.step then return end
    if E.IsStepApplicable and not E:IsStepApplicable(hit.step) then return end
    if E.IsStepSkipped and E:IsStepSkipped(guide.id, hit.index) then return end
    return guide
end

C.CARD_PAGES["@questsearchpreview"] = function()
    local hit = C.questSearchPreview
    local guide = ResolveQuestHit(hit)
    local lines, actions = {}, {}
    if guide then
        lines = { guide.title, (L["Step %d"]):format(hit.index), C.Describe(hit.step) }
        if type(hit.step.note) == "string" and hit.step.note ~= "" then lines[#lines + 1] = hit.step.note end
        actions[1] = { label = L["Select this step"], run = function()
            if not U.NotInFight() or C.questSearchPreview ~= hit or not ResolveQuestHit(hit) then return end
            if Safe(E.SelectGuide, E, guide.id, hit.index) then C:Hide() end
        end }
    elseif hit and not hit.entry then
        lines = { hit.name, "#" .. hit.id, L["No matching step in the loaded guides."] }
        actions[1] = { label = L["Quest details"], run = function() C:Launch("quest", tostring(hit.id)) end }
    else
        lines[1] = L["That step is no longer available. Search again."]
    end
    actions[#actions + 1] = { label = L["Back"], run = function() C:OpenEmbedded("@unifiedsearch", L["Guide and quest search"]) end }
    return { Card(guide and hit.name or L["Quest step preview"], lines, actions) }
end

local function Header(f, count)
    local words = f.query ~= "" and f.query or L["none"]
    local packs = (f.pack or "all") == "all" and L["All packs"] or PackName(f.pack)
    return Card(L["Find a guide"], {
        L[C.GUIDE_MODES[f.mode] or C.GUIDE_MODES.all] .. "  ·  " .. KindName(f.kind) .. "  ·  " .. packs,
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
        { label = L["Back"], run = function() if C.Guided() then C:OpenEmbedded("@guides") else C:CloseEmbedded() end end },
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
    local pack = PackName(PackOf(e))
    local lines = { KindName(e.kind) .. "  ·  " .. LevelText(e), C.GuideStatus(e) .. "  ·  " .. pack }
    if C.modernGlass then
        -- One status line under the title: "Levels 12-20 • Installed" and
        -- where you are in it ("Not started", "45% done"); then the guide's
        -- own description, when it has one (no stand-in when it hasn't).
        local levels = LevelText(e)
        if levels:match("^%d") then levels = (L["Levels %s"]):format(levels) end
        local status = (L["%s • %s"]):format(levels, C.GuideStatus(e))
        if Str(stateText) ~= "" then status = (L["%s • %s"]):format(status, Str(stateText)) end
        lines = { status }
        -- 9.0: how long the rest takes you (TimePlan.lua), or that it can't say yet.
        local TP = E.TimePlan
        local timeLine = TP and e.owned ~= false and TP.CardLine(Safe(TP.For, TP, e))
        if timeLine then lines[#lines + 1] = timeLine end
        local description = C.GuideDescription(e)
        if description then lines[#lines + 1] = { label = description, tone = "body" } end
    else
        if Str(stateText) ~= "" then lines[#lines + 1] = Str(stateText) end
        local blurb = D() and D().BlurbOf and Str(Safe(D().BlurbOf, e)) or Str(e.blurb)
        if blurb ~= "" then lines[#lines + 1] = blurb end
    end
    local actions, favorite = {}, nil
    if e.owned == false then
        local note = D() and D().PackNote and Str(Safe(D().PackNote, e)) or ""
        if note ~= "" then lines[#lines + 1] = note end
        actions[1] = { label = L["Get more guides"], run = function() C:Classic("getmore") end }
    elseif not e.guide then
        actions[1] = { label = L["Load to preview"], run = function() C:LoadPreviewGuide(id) end }
    else
        local label = L["Select this guide"]
        if id == ActiveId() then
            label = L["Continue guide"]
        elseif C.modernGlass and e.kind == "leveling" then
            label = L["Start guide"]
        end
        actions[1] = { label = label, run = function() C:SelectPreviewGuide(id) end }
    end
    actions[#actions + 1] = { label = Starred(id) and L["Remove from favorites"] or L["Add to favorites"], favoriteAction = true,
        run = function() C:ToggleFavoriteGuide(id) end }
    if C.modernGlass then
        -- Modern Glass's Guides page: a star on the picture instead of the
        -- button (the same favorites); the page on its own keeps the button.
        local on = Starred(id)
        favorite = { on = on, tip = on and L["Remove from favorites"] or L["Add to favorites"],
            run = function() C:ToggleFavoriteGuide(id) end }
    end
    if e.guide and C.modernGlass then
        actions[#actions + 1] = { label = L["Items to buy"], run = function()
            C.guideShoppingBack = C.embedded
            C:OpenEmbedded("@guideshopping", L["Items to buy"])
        end }
    end
    actions[#actions + 1] = back
    local progress = (not C.modernGlass or e.guide) and Finite(pct) and Clamp(pct / 100, 0, 1) or nil
    -- Modern Glass: no empty bar on a guide you haven't started (the status says so).
    if C.modernGlass and progress == 0 then progress = nil end
    local out = { Card(e.title, lines, actions, progress, nil, nil, "guide") }
    out[1].presentation, out[1].art = "guidepreview", C.KIND_ART and C.KIND_ART[e.kind]
    out[1].favorite = favorite
    local g = e.guide
    if type(g) == "table" and type(g.steps) == "table" then
        -- From where you'd carry on.
        local progress = type(AetherGuideCharDB) == "table" and type(AetherGuideCharDB.guideProgress) == "table"
            and AetherGuideCharDB.guideProgress or {}
        local from = math.max(1, math.floor(Finite(progress[id]) or 1))
        if from > 1 and from <= #g.steps then lines[#lines + 1] = (L["Saved step %d"]):format(from) end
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
-- Items to buy for the quests ahead (QuestMastery:GuidePurchaseRows, the
-- lists and their words in BuyList.lua): vendor items first, then Auction
-- House items, each soonest first. When the game hadn't loaded some items
-- yet, the page is built once more when they arrive.
local function QuestsText(quests)
    local first = Safe(E.QuestTitle, E, quests[1]) or ("#" .. tostring(quests[1]))
    if #quests > 1 then return (L["%s and %d more"]):format(first, #quests - 1) end
    return first
end

function C.BuyRow(item)
    local BL = E.BuyList
    local quantity = BL.QuantityText(item)
    local source = BL.PlaceText(item)
    local titles = {}
    for k, q in ipairs(item.quests) do
        if k > 6 then titles[#titles] = (L["%s and %d more"]):format(titles[#titles], #item.quests - 5); break end
        titles[k] = Safe(E.QuestTitle, E, q) or ("#" .. tostring(q))
    end
    local tip = { (L["For %s"]):format(table.concat(titles, ", ")) }
    if item.need > 0 and not item.unknown then tip[#tip + 1] = (L["Have %d of %d"]):format(math.min(item.have, item.need), item.need) end
    -- 10.0: the bank, the vendor's town, "on the way", and a waypoint there.
    local bank = BL.HaveText and BL.HaveText(item)
    if bank then tip[#tip + 1] = bank end
    tip[#tip + 1] = source
    local where = source
    if item.town then where = item.town .. ": " .. where end
    if item.onWay then where = (L["%s, on the way"]):format(where) end
    local run
    if item.spot and BL.GoTo then
        run = function() BL.GoTo(item.spot) end
        tip[#tip + 1] = L["Click to set a waypoint to this vendor."]
    end
    return { label = item.name, subtitle = QuestsText(item.quests) .. "  \194\183  " .. where,
        value = quantity, icon = "bag", tip = table.concat(tip, "\n"), run = run }
end

C.CARD_PAGES["@guideshopping"] = function()
    local entry = C:FindGuideEntry(C.guidePreview)
    local guide = entry and entry.guide
    local qm = E.QuestMastery
    local from = math.max(1, math.floor(SavedIndex(C.guidePreview) or 1))
    if qm then
        qm.OnBuyListReady = function()
            if C.embedded == "@guideshopping" and C:IsShown() and not (InCombatLockdown and InCombatLockdown()) then C:Render() end
        end
    end
    local list = guide and qm and qm.GuidePurchaseRows and Safe(qm.GuidePurchaseRows, qm, guide, from)
    local back = { label = L["Back"], run = function()
        if C.guideShoppingBack then C:OpenEmbedded(C.guideShoppingBack) else C:CloseEmbedded() end
    end }
    local lines = { (L["From your saved step (%d) to the end of this guide: what its quests ask for that a vendor sells or the Auction House can have, needed soonest first."]):format(from) }
    if not list then
        lines[#lines + 1] = L["Quest item data is not available."]
    else
        if #list.vendor + #list.auction == 0 then lines[#lines + 1] = L["No purchase candidates found in the upcoming turn-ins."] end
        for _, line in ipairs(E.BuyList.CountLines(list)) do lines[#lines + 1] = line end
    end
    local out = { Card(guide and guide.title or L["Items to buy"], lines, { back }) }
    -- 10.0: vendor items by the town the vendor stands in, towns on the way first.
    local groups, byTown, later = {}, {}, {}
    for _, item in ipairs(list and list.vendor or {}) do
        local town = item.town or L["Buy from a vendor"]
        local g = byTown[town]
        if not g then
            g = { {}, town }
            byTown[town] = g
            later[#later + 1] = g
        end
        g[1][#g[1] + 1] = item
        if item.onWay and not g.onWay then g.onWay = true; g[2] = (L["%s, on the way"]):format(town) end
    end
    for _, g in ipairs(later) do if g.onWay then groups[#groups + 1] = g end end
    for _, g in ipairs(later) do if not g.onWay then groups[#groups + 1] = g end end
    groups[#groups + 1] = { list and list.auction or {}, L["Auction House"] }
    for _, group in ipairs(groups) do
        local items = group[1]
        for i = 1, #items, C.MAX_ROWS do
            local rows = {}
            for j = i, math.min(#items, i + C.MAX_ROWS - 1) do rows[#rows + 1] = C.BuyRow(items[j]) end
            out[#out + 1] = Card(group[2], rows)
        end
    end
    return out
end

-- Main Guides workspace: one compact selectable result list next to the
-- preview. Selection only changes the preview, never the active guide.
-- Honor the authored campaign link before suggesting a level-range match.
-- This only reads catalog and progress data; the preview owns load/select.
function C:NextLevelingGuide()
    local _, _, guide = self:Active()
    if guide then
        local handoff = Safe(E.CampaignHandoff, E, guide)
        if handoff and handoff.terminal then return end
        local id = handoff and handoff.id or guide.nextGuideId
        local seen = { [guide.id] = true }
        while id and not seen[id] do
            seen[id] = true
            local entry = self:FindGuideEntry(id)
            if not entry or entry.kind ~= "leveling" then break end
            local _, _, finished = StateOf(entry)
            if not finished then return entry, true, handoff and handoff.id == id and handoff.target end
            id = entry.guide and entry.guide.nextGuideId
        end
    end
    local level = Level()
    local levelGuide = guide and self:FindGuideEntry(guide.id)
    local floor = levelGuide and levelGuide.kind == "leveling" and (Finite(levelGuide.maxLevel) or level) or level
    local best, bestScore
    for _, entry in ipairs(self:GuideCatalog()) do
        if entry.kind == "leveling" and entry.owned ~= false and (not guide or entry.id ~= guide.id) then
            local low, high = Finite(entry.minLevel), Finite(entry.maxLevel)
            local _, _, finished = StateOf(entry)
            if low and high and not finished and high >= math.max(level, floor) then
                local score = math.abs(low - math.max(level, floor)) * 2 + (low > level and 1 or 0)
                if not bestScore or score < bestScore or (score == bestScore and entry.id < best.id) then
                    best, bestScore = entry, score
                end
            end
        end
    end
    return best, false
end

function C:NextLevelingCard()
    local entry, linked, target = self:NextLevelingGuide()
    if not entry then return end
    local lines = { { label = entry.title, subtitle = LevelText(entry) .. "  ·  " .. C.GuideStatus(entry) } }
    if target then lines[2] = (L["Required level: %d"]):format(target) end
    return Card(linked and L["Next campaign chapter"] or L["Leveling guide for your level"], lines, {
        { label = L["Preview guide"], run = function() self:GuidePreview(entry.id) end },
    })
end

function C:GuideLibraryCards()
    local f, matches = self:GuideFilters(), self:CurrentGuideResults()
    local levelingGroup = LevelingGroup(self, f)
    local pageSize = PageSize()
    local pages = math.max(1, math.ceil(#matches / pageSize))
    local featured, featuredLabel, requiredLevel
    local nextLeveling, linked, entryTarget
    if self.modernGlass and (f.kind == "leveling" or f.kind == "all") then
        nextLeveling, linked, entryTarget = self:NextLevelingGuide()
    end
    -- 10-106: the Leveling tab opens on the page that holds the chapter
    -- you're on (else the next one); a page you turn to is kept after that.
    local openPage
    if self.modernGlass and levelingGroup == "campaign" then
        openPage = C.ChapterPage(matches, pageSize, ActiveId(), nextLeveling and nextLeveling.id)
        if self.guidePageOpen then self.guidePage = openPage end
    end
    self.guidePageOpen = nil
    self.guidePage = math.floor(Clamp(Finite(self.guidePage) or 1, 1, pages))
    local first = (self.guidePage - 1) * pageSize + 1
    local last = math.min(#matches, first + pageSize - 1)
    if self.modernGlass and self.guidePage == 1 and f.mode == "all" and f.kind == "all"
        and not f.level and not f.owned and f.pack == "all" and f.query == "" then
        featured, requiredLevel = nextLeveling, entryTarget
        featuredLabel = linked and L["Next campaign chapter"] or L["Leveling guide for your level"]
    end
    -- The Leveling tab keeps its list in level order and opens on the next
    -- campaign chapter (or the one you're on), named in the preview's kicker.
    if self.modernGlass and levelingGroup == "campaign" and self.guidePage == (openPage or 1) then
        featuredLabel = linked and L["Next campaign chapter"] or L["Leveling guide for your level"]
        requiredLevel = entryTarget
        if not self.guidePreview and nextLeveling then self.guidePreview = nextLeveling.id end
    end
    local selected = featured and featured.id == self.guidePreview and featured.id or nil
    for j = first, last do
        if matches[j].entry.id == self.guidePreview then selected = self.guidePreview end
    end
    selected = selected or (featured and featured.id) or (matches[first] and matches[first].entry.id)
    self.guidePreview = selected
    local rows = {}
    local categoryIcons = { profession = "professions", dungeon = "dungeons", class = "star", endgame = "shield" }
    local function Artwork(e)
        if e.kind == "profession" or e.category == "profession" then return "GlassTailoring" end
        if e.kind == "leveling" then
            if e.id:find("stranglethorn", 1, true) then return "GlassHarbor" end
            if e.id:find("elwynn", 1, true) or e.id:find("teldrassil", 1, true) then return "GlassForest" end
        end
        return "GlassLibrary"
    end
    local function AddEntry(e, subtitle)
        local id = e.id
        local levels = LevelText(e)
        local title = e.title
        if self.modernGlass then
            -- The guide's short name ("Westfall campaign") when it has
            -- one, else the whole name; its level range goes on the status line.
            title = C.GuideListTitle(e)
        else
            title = title .. "  ·  " .. levels
        end
        if self.modernGlass and e.kind == "leveling" and not subtitle then
            -- The campaign's states, as the design names them.
            local _, _, completed = StateOf(e)
            if id == ActiveId() then subtitle = L["Current"]
            elseif completed then subtitle = L["Completed"]
            elseif nextLeveling and id == nextLeveling.id then subtitle = L["Next"]
            elseif levelingGroup == "campaign" then subtitle = L["Upcoming"] end
        end
        if self.modernGlass then
            subtitle = subtitle or SearchStatus(e)
            if levels:match("^%d") and subtitle ~= L["Current"] then subtitle = (L["%s • %s"]):format(subtitle, levels) end
        end
        rows[#rows + 1] = { label = (not self.modernGlass and id == selected and "> " or "") .. title,
            selected = id == selected, subtitle = self.modernGlass and subtitle or nil, wrap = self.modernGlass or nil,
            icon = categoryIcons[e.kind] or categoryIcons[e.category] or "guides",
            artwork = self.modernGlass and Artwork(e) or nil,
            tip = C.GuideStatus(e), run = function()
                if U.NotInFight() then C.guidePreview = id; C:Render() end
            end }
    end
    if featured then AddEntry(featured, featuredLabel) end
    for j = first, last do
        local e = matches[j].entry
        if not featured or e.id ~= featured.id then AddEntry(e) end
    end
    if #rows == 0 then rows[1] = L["No guides match"] end
    local header = Header(f, #matches)
    header.presentation = "detail"
    local listActions, pageActions = {}, nil
    if self.modernGlass and pages > 1 then
        -- Modern Glass: the pages turn with two small arrows at the list's foot.
        pageActions = {
            { label = "<", tip = L["Previous page"] .. "\n" .. (L["Page %d of %d"]):format(self.guidePage, pages),
                disabled = self.guidePage == 1, run = function() C:GuidePage(-1) end },
            { label = ">", tip = L["Next page"] .. "\n" .. (L["Page %d of %d"]):format(self.guidePage, pages),
                disabled = self.guidePage == pages, run = function() C:GuidePage(1) end },
        }
    elseif not self.modernGlass then
        listActions[#listActions + 1] = { label = L["Previous page"], run = function() C:GuidePage(-1) end }
        listActions[#listActions + 1] = { label = L["Next page"], run = function() C:GuidePage(1) end }
    end
    local filterActions
    if self.modernGlass then
        -- Filters: a small icon by the list's title.
        filterActions = { { label = "", icon = "filter", tip = L["Filters"],
            run = function() self:OpenEmbedded("@guidefilters") end } }
    end
    local listTitle = (pageActions or self.modernGlass) and L["Results"] or (L["Results"] .. "  ·  " .. (L["Page %d of %d"]):format(self.guidePage, pages))
    if self.modernGlass and levelingGroup then
        listTitle = levelingGroup == "other" and L["Other leveling routes"] or L["Main leveling campaign"]
        -- The page number goes with the arrows (their tips say it).
        if pages > 1 and not pageActions then listTitle = listTitle .. "  ·  " .. (L["Page %d of %d"]):format(self.guidePage, pages) end
    end
    local list = Card(listTitle, rows, listActions, nil, nil, nil, "guide")
    list.presentation = "directory"
    if self.modernGlass then
        list.titleActions, list.pageActions = filterActions, pageActions
        list.pageText = pageActions and (L["Page %d of %d"]):format(self.guidePage, pages) or nil
    else
        list.titleActions = pageActions
    end
    local out = { header }
    if self.modernGlass then
        -- The library banner and its five tabs: Leveling (the main campaign),
        -- In progress, Favorites, All guides and Other routes (Hardcore,
        -- speed and the other leveling routes). A search or a pack filter
        -- shows under the title.
        header.title = L["Guide library"]
        header.lines = {}
        if f.query ~= "" then header.lines[#header.lines + 1] = L["Search"] .. " · " .. f.query end
        if f.pack ~= "all" then header.lines[#header.lines + 1] = PackName(f.pack) end
        local plain = f.pack == "all" and f.query == ""
        local function filter(label, mode, kind, group)
            return { label = label, selected = plain and f.mode == mode and f.kind == kind
                    and (group == nil or (levelingGroup or "campaign") == group),
                run = function()
                    if not U.NotInFight() then return end
                    self:OpenGuideBrowser(mode, kind)
                    self.levelingGroup = group
                    self.guidePage, self.guidePreview, self.guidePageOpen = 1, nil, true
                    self:Render()
                end }
        end
        header.actions = {
            filter(L["Leveling"], "all", "leveling", "campaign"),
            filter(L["In progress"], "started", "all"),
            filter(L["Favorites"], "favorites", "all"),
            filter(L["All guides"], "all", "all"),
            filter(L["Other routes"], "all", "leveling", "other"),
        }
        out[2] = list
    end
    if selected then
        local preview = C.CARD_PAGES["@guidepreview"]()
        -- Back is unnecessary in the main workspace; keep select/load/star.
        table.remove(preview[1].actions)
        if self.modernGlass then
            local detail = preview[1]
            local entry = self:FindGuideEntry(selected)
            -- The star on the picture takes the favorites button's place.
            for j = #detail.actions, 1, -1 do
                if detail.actions[j].favoriteAction then table.remove(detail.actions, j) end
            end
            -- The name in full; its levels are on the status line under it.
            detail.title = C.GuideShortTitle(detail.title)
            detail.glassArtwork = entry and Artwork(entry) or "GlassLibrary"
            if (featured and featured.id == selected) or (featuredLabel and nextLeveling and nextLeveling.id == selected) then
                detail.kicker = featuredLabel
                if requiredLevel then
                    table.insert(detail.lines, 1, (L["Required level: %d"]):format(requiredLevel))
                end
            end
            local saved = SavedIndex(selected)
            if saved and saved > 1 and preview[2] and list then
                if entry and entry.guide and saved <= #entry.guide.steps then
                    detail.actions[1].label = L["Resume at step %d"]:format(saved)
                end
            end
            -- The one blue action: continue, load, start or get the pack.
            if detail.actions[1] then detail.actions[1].primary = true end
            out[3] = detail
        else
            out[2], out[3] = preview[1], list
            for j = 2, #preview do out[#out + 1] = preview[j] end
        end
    else
        local empty = Card(L["No guides match"], { L["Try All guides, other words or fewer filters."] }, {})
        out[2], out[3] = self.modernGlass and list or empty, self.modernGlass and empty or list
    end
    return out
end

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
