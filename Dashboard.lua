-- AetherGuide/Dashboard.lua
-- The dashboard (4.0): the tracker's gear opens one window with what you're
-- on, this session, a few quick switches, and three tabs: Guides (every guide
-- by kind, with search, a level filter and your progress in each),
-- Characters (Alts.lua's saved summary) and Settings (a card per section of
-- the settings window). /ag dashboard opens it too. The setting "Gear button
-- opens settings" keeps the old behaviour.
--
-- The window is made the first time it opens. UI.lua's gear asks
-- Engine.OnGearClick first (UI.lua is at its local limit, so the hook lives
-- here).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local C_AddOns = AetherGuide.AddOns or C_AddOns -- modules count as add-ons (Modules.lua)

local D = {}
Engine.Dashboard = D

D.WIDTH, D.HEIGHT = 860, 560
D.PACK_SITE = "aetherguide.fantasyglassui.com"

local function DB() return AetherGuideDB or {} end
local function CharDB() return AetherGuideCharDB or {} end
local function Plain(v) return Engine.Plain and Engine.Plain(v) or v end

Engine:RegisterSetting({
    key = "gearOpensSettings", section = "display", default = false,
    label = "Gear button opens settings",
    tooltip = "On: the gear on the tracker opens the settings window, as before. Off: it opens the dashboard, with your guides, characters and settings. /ag dashboard always opens the dashboard.",
})

---------------------------------------------------------------------------
-- Kinds of guide (the chips on the Guides tab)
---------------------------------------------------------------------------
D.KINDS = {
    { id = "foryou", label = L["For you"] },
    { id = "leveling", label = L["Leveling"] },
    { id = "class", label = L["Class"] },
    { id = "dungeons", label = L["Dungeons"] },
    { id = "professions", label = L["Professions"] },
    { id = "endgame", label = L["Endgame"] },
    { id = "exploring", label = L["Exploring"] },
    { id = "gold", label = L["Gold"] },
    { id = "collecting", label = L["Mounts and pets"] },
    { id = "pvp", label = L["Battlegrounds"] },
    { id = "events", label = L["World events"] },
    { id = "more", label = L["More"] },
}

-- Catalog categories, by kind. Anything else: starter and campaign routes
-- are leveling, the rest goes under More.
D.CATEGORY_KIND = {
    ["Class guides"] = "class",
    ["Dungeon walkthroughs"] = "dungeons", ["Dungeon quests"] = "dungeons",
    ["Professions"] = "professions", ["Crafting professions"] = "professions",
    ["Fishing and cooking"] = "professions", ["Gathering routes"] = "professions",
    ["Endgame pack"] = "endgame",
    ["Zone completionist: Eastern Kingdoms"] = "exploring", ["Zone completionist: Kalimdor"] = "exploring",
    ["Explorer and achievements"] = "exploring", ["Treasure and rare hunter"] = "exploring",
    ["Bounties and elite quests"] = "exploring",
    ["Zone completionist: Forever's new zones"] = "exploring", ["Secret quests"] = "exploring",
    ["Gold maker"] = "gold",
    ["Mounts and pets"] = "collecting",
    ["Battlegrounds"] = "pvp",
    ["World events"] = "events",
}
local KIND_OF_GUIDE_KIND = { class = "class", walkthrough = "dungeons", profession = "professions" }

function D.KindOf(g)
    local cat = tostring(g.category or "")
    local k = D.CATEGORY_KIND[cat] or KIND_OF_GUIDE_KIND[g.kind or ""]
    if k then return k end
    local lc = cat:lower()
    if lc:find("starter", 1, true) or lc:find("campaign", 1, true) or lc:find("route (12-60)", 1, true)
        or lc:find("leveling", 1, true) then
        return "leveling"
    end
    if lc:find("dungeon", 1, true) or lc:find("raid", 1, true) then return "dungeons" end
    if lc:find("profession", 1, true) then return "professions" end
    return "more"
end

-- The pack a guide comes with, in words ("Professions pack").
D.PACK_NAMES = {
    AetherGuide_Battlegrounds = L["Battlegrounds pack"],
    AetherGuide_DungeonsAndClasses = L["Dungeons and classes pack"],
    AetherGuide_Explorer = L["Explorer pack"],
    AetherGuide_ForeverExtras = L["Forever extras pack"],
    AetherGuide_Gold = L["Gold pack"],
    AetherGuide_MountsPets = L["Mounts and pets pack"],
    AetherGuide_Professions = L["Professions pack"],
    AetherGuide_Treasure = L["Treasure pack"],
    AetherGuide_WorldEvents = L["World events pack"],
    AetherGuide_Endgame = L["Endgame pack"],
}
function D.PackName(addon)
    if D.PACK_NAMES[addon] then return D.PACK_NAMES[addon] end
    local short = tostring(addon or ""):gsub("^AetherGuide_", "")
    return (L["%s pack"]):format(short)
end

---------------------------------------------------------------------------
-- The guides (pure enough to test)
---------------------------------------------------------------------------
local function Installed(name)
    if not (name and C_AddOns and C_AddOns.GetAddOnInfo) then return false end
    local ok, _, _, _, loadable, reason = pcall(C_AddOns.GetAddOnInfo, name)
    if not ok then return false end
    return loadable == true or reason == "DEMAND_LOADED"
end
D.Installed = Installed

local function PlayerClass()
    if not UnitClass then return nil end
    local _, file = UnitClass("player")
    file = Plain(file)
    return type(file) == "string" and file:upper() or nil
end
local function PlayerLevel() return tonumber(Plain(UnitLevel and UnitLevel("player"))) or 1 end
local function PlayerFaction() return Plain(UnitFactionGroup and UnitFactionGroup("player")) end

-- A class guide's class ("HUNTER"), from the guide or its id, or nil.
function D.ClassOf(g)
    if type(g.class) == "string" then return g.class:upper() end
    local c = tostring(g.id or ""):match("_class_(%a+)_")
    return c and c:upper() or nil
end

-- Every guide this character could pick: loaded ones, installed ones not
-- loaded yet, and pack guides not installed (owned = false).
function D.Collect()
    local out, seen = {}, {}
    local faction, class = PlayerFaction(), PlayerClass()
    local experimental = Engine:GetSetting("experimentalRoutes")
    local function add(g, loaded, owned)
        if seen[g.id] or type(g.title) ~= "string" then return end
        local f = g.faction or "Both"
        if g.experimental and not experimental then return end
        if faction and f ~= "Both" and f ~= faction then return end
        local kind = D.KindOf(g)
        local gc = kind == "class" and D.ClassOf(g)
        if gc and class and gc ~= class then return end
        seen[g.id] = true
        out[#out + 1] = { id = g.id, title = g.title, category = g.category, kind = kind,
            minLevel = tonumber(g.minLevel), maxLevel = tonumber(g.maxLevel),
            blurb = g.description or g.summary or g.blurb,
            guide = loaded and g or nil, owned = owned, addon = g.addon }
    end
    for _, g in pairs(Engine:GetAllGuides()) do add(g, true, true) end
    if Engine.GetUnloadedGuides then
        for _, g in pairs(Engine:GetUnloadedGuides()) do add(g, false, true) end
    end
    for _, catalog in ipairs({ Engine.AdaptiveCatalog or {}, Engine.GuideCatalog or {} }) do
        for _, g in pairs(catalog) do
            if g.addon and not Installed(g.addon) then add(g, false, false) end
        end
    end
    return out
end

-- Near enough to your level (the guide menu's filter: 2 under to 3 over).
function D.Fits(e, level)
    level = level or PlayerLevel()
    if not e.minLevel and not e.maxLevel then return true end
    return level >= (e.minLevel or 1) - 2 and level <= (e.maxLevel or 60) + 3
end

-- Where you are in a guide: text, percent, finished.
function D.StateOf(e)
    local progress = CharDB().guideProgress or {}
    local idx = progress[e.id]
    if CharDB().activeGuideId == e.id then idx = CharDB().stepIndex or idx end
    local g = e.guide
    if not idx then return L["Not started"], 0, false end
    if not g then return L["Started"], 0, false end
    local steps = g.steps and #g.steps or 0
    if idx > steps then return L["Finished"], 100, true end
    local done, total = Engine:GetApplicableProgress(g, idx)
    if total == 0 or done >= total then return L["Finished"], 100, true end
    return (L["Step %d of %d"]):format(done + 1, total), math.floor(done / total * 100 + 0.5), false
end

local function HasAll(text, words)
    for _, w in ipairs(words) do
        if not text:find(w, 1, true) then return false end
    end
    return true
end
local function Words(query)
    if Engine.Search and Engine.Search.Words then return Engine.Search.Words(query) end
    local words = {}
    for w in tostring(query or ""):lower():gmatch("%S+") do words[#words + 1] = w end
    return words
end

-- Guides with a step that matches the search (Search.lua: quests, zones,
-- dungeons), for queries of three letters or more.
function D.StepHits(query)
    local hits = {}
    local S = Engine.Search
    if not (S and S.Find) or #(query or "") < 3 then return hits end
    local ok, results = pcall(S.Find, S, query, S.MAX_RESULTS)
    if ok and type(results) == "table" then
        for _, r in ipairs(results) do if r.guideId then hits[r.guideId] = true end end
    end
    return hits
end

-- What a kind shows. opts = { query, mine (level filter), level, active, hits }
local function Matches(e, kind, opts)
    if opts.words and #opts.words > 0 then
        local text = (tostring(e.title) .. " " .. tostring(e.category or "")):lower()
        if not (HasAll(text, opts.words) or (opts.hits and opts.hits[e.id])) then return false end
    end
    local fits = D.Fits(e, opts.level)
    if kind == "foryou" then
        -- Searching looks in every guide; otherwise what suits you now.
        if opts.words and #opts.words > 0 then return true end
        if e.id == opts.active then return true end
        -- Guides from packs you don't have show too, after yours (with a Pack badge).
        if not fits then return false end
        if e.kind ~= "leveling" and e.kind ~= "class" and e.kind ~= "dungeons" then return false end
        local _, _, finished = D.StateOf(e)
        return not finished
    end
    if e.kind ~= kind then return false end
    if opts.mine and not fits and e.id ~= opts.active then return false end
    return true
end

-- The guides one kind shows, sorted, and how many each kind has.
function D.Filter(entries, kind, opts)
    opts = opts or {}
    opts.level = opts.level or PlayerLevel()
    opts.active = opts.active or CharDB().activeGuideId
    opts.words = Words(opts.query)
    local counts, shown = {}, {}
    for _, k in ipairs(D.KINDS) do counts[k.id] = 0 end
    for _, e in ipairs(entries) do
        for _, k in ipairs(D.KINDS) do
            if Matches(e, k.id, opts) then counts[k.id] = counts[k.id] + 1 end
        end
        if Matches(e, kind, opts) then shown[#shown + 1] = e end
    end
    local level = opts.level
    table.sort(shown, function(a, b)
        if (a.id == opts.active) ~= (b.id == opts.active) then return a.id == opts.active end
        if a.owned ~= b.owned then return a.owned end
        local fa, fb = D.Fits(a, level), D.Fits(b, level)
        if fa ~= fb then return fa end
        local la, lb = a.minLevel or 0, b.minLevel or 0
        if la ~= lb then return la < lb end
        if a.title ~= b.title then return a.title < b.title end
        return a.id < b.id
    end)
    return shown, counts
end

function D.LevelText(e)
    if not e.minLevel and not e.maxLevel then return L["Any level"] end
    if (e.minLevel or 1) <= 1 and (e.maxLevel or 60) >= 60 then return L["Any level"] end
    return ("%d-%d"):format(e.minLevel or 1, e.maxLevel or 60)
end

function D.BlurbOf(e)
    if type(e.blurb) == "string" and e.blurb ~= "" then return e.blurb end
    return e.category and L[e.category] or ""
end

-- Why a pack guide can't be picked, and where to get it.
function D.PackNote(e)
    return (L["%s comes with the %s. Get guide packs at %s; once a pack is installed, its guides show here like the others."])
        :format(e.title, D.PackName(e.addon), D.PACK_SITE)
end

-- Pick a guide (the guide menu's call). Returns true, or false and why.
function D:Pick(e)
    if not e then return false end
    if not e.owned then return false, D.PackNote(e) end
    if Engine:SelectGuide(e.id) then
        self:Hide()
        return true
    end
    return false, L["That guide could not be loaded."]
end

---------------------------------------------------------------------------
-- What the left column shows (pure enough to test)
---------------------------------------------------------------------------
-- { title, step, pace, pct, next } for the guide you're on, or nil.
function D.Current()
    local step, idx, guide = Engine:GetActiveStep()
    if not guide then return nil end
    local done, total = Engine:GetApplicableProgress(guide, idx)
    local out = { title = guide.title or guide.id, pct = total > 0 and math.floor(done / total * 100 + 0.5) or 0 }
    if not step or total == 0 or done >= total then
        out.step, out.pct = L["Finished"], 100
    else
        out.step = (L["Step %d of %d"]):format(done + 1, total)
        local note = Engine.GetStepNote and Engine:GetStepNote(step, guide, idx) or step.note
        local text = (type(note) == "string" and note ~= "") and note
            or (Engine.DescribeStep and Engine:DescribeStep(step)) or ""
        out.next = (L["Next: %s"]):format(text)
    end
    local P = Engine.Pace
    if P and P.TimeToLevelText then
        local ok, text = pcall(P.TimeToLevelText, P, PlayerLevel() + 1)
        if ok then out.pace = text end
    end
    return out
end

-- Seconds played today: this session and today's logged ones (Pace.lua).
function D.PlayedToday()
    local P = Engine.Pace
    if not (P and P.SessionSeconds) then return nil end
    local s = P:Session()
    local total = P:SessionSeconds()
    local now = (time and time()) or 0
    local today = date and date("%Y-%m-%d", now)
    for _, e in ipairs(P.Log and P.Log() or {}) do
        if not (s and e.id == s.id) and e.date and date and date("%Y-%m-%d", e.date) == today then
            total = total + (tonumber(e.seconds) or 0)
        end
    end
    return total
end

-- The session numbers the engine has: { value, label } each. A number the
-- engine doesn't keep (its part isn't loaded) is left out.
function D.SessionStats()
    local stats = {}
    local P = Engine.Pace
    if P and P.Summary then
        local s = P:Summary()
        if not s.maxLevel then
            stats[#stats + 1] = { value = s.rate and P.FormatXP(s.rate) or "--", label = L["experience an hour"] }
        end
        stats[#stats + 1] = { value = P.FormatTime(D.PlayedToday() or 0), label = L["played today"] }
        if Engine.Rest then
            local session = P:Session()
            stats[#stats + 1] = { value = tostring(session and session.quests or 0), label = L["quests handed in"] }
        end
    end
    local T = Engine.Talents
    if T and T.Unspent and PlayerLevel() >= 10 then
        stats[#stats + 1] = { value = tostring(T:Unspent()), label = L["talent points to spend"] }
    end
    return stats
end

-- The quick switches: existing settings, read and changed the way their own
-- rows in the settings window do.
D.QUICK = {
    { label = L["Show the arrow"],
      get = function() return Engine:GetSetting("arrowShown") ~= false end,
      set = function(v) Engine:SetSetting("arrowShown", v) end },
    { label = L["Take and hand in quests"],
      get = function() return DB().autoInteract == true end,
      set = function(v) if AetherGuideDB then AetherGuideDB.autoInteract = v end end },
    { label = L["Compact tracker"],
      get = function() return DB().compact == true end,
      set = function(v)
          if AetherGuideDB then AetherGuideDB.compact = v end
          if Engine.ApplyCompactMode then Engine.ApplyCompactMode() end
      end },
    { label = L["Use Fantasy Glass UI's colors"],
      get = function() return Engine:GetSetting("matchFantasyGlass") ~= false end,
      set = function(v) Engine:SetSetting("matchFantasyGlass", v) end },
}

-- A line under each settings section's card.
D.SECTION_BLURBS = {
    look = L["Theme, see-through, size and layouts."],
    travel = L["Flights, boats, Hearthstone and Hardcore paths."],
    quests = L["Taking and handing in quests, rewards, smart order."],
    gear = L["Upgrade tips, the equip prompt and your bags."],
    map = L["The arrow, map pins and waypoints."],
    display = L["What the tracker shows, sounds, the minimap button."],
    party = L["Group steps and sharing."],
    other = L["Everything else."],
}

-- The Settings tab's cards: one per section, and your spec when the talent
-- order is there (Engine.TalentOrder).
function D.SettingsCards()
    local cards = {}
    for _, sec in ipairs(Engine.SETTING_SECTIONS or {}) do
        local id = sec.id
        cards[#cards + 1] = { title = L[sec.label], blurb = D.SECTION_BLURBS[id] or "",
            click = function() D:Hide(); Engine:ShowSettingsSection(id) end }
    end
    local TO = Engine.TalentOrder
    if TO then
        local blurb = L["The order to spend your talent points in."]
        for _, name in ipairs({ "Summary", "Line" }) do
            if type(TO[name]) == "function" then
                local ok, text = pcall(TO[name], TO)
                if ok and type(text) == "string" and text ~= "" then blurb = text; break end
            end
        end
        local open
        for _, name in ipairs({ "Open", "Toggle", "Show" }) do
            if type(TO[name]) == "function" then open = TO[name]; break end
        end
        cards[#cards + 1] = { title = L["Your spec"], blurb = blurb, spec = true,
            click = function() D:Hide(); if open then pcall(open, TO) end end }
    end
    return cards
end

-- The Characters tab's rows (Packs.lua / Alts.lua's saved summary).
function D.CharacterRows()
    local Packs = Engine.Packs
    if not Packs then return {} end
    pcall(Packs.SaveCharacter, Packs)
    local me = Packs.CharacterKey and Packs.CharacterKey()
    local rows = {}
    for _, c in ipairs(Packs:Characters()) do
        local step
        if not c.guideTitle then step = ""
        elseif c.done then step = L["Finished"]
        else step = (L["Step %d of %d"]):format(c.step or 1, c.steps or 1) end
        rows[#rows + 1] = { name = c.name or c.key, level = (L["Level %s"]):format(tostring(c.level or "?")),
            guide = c.guideTitle or L["No guide picked"], step = step, me = c.key == me, realm = c.realm }
    end
    return rows
end

-- "Thalwyn, level 23 Night Elf Hunter"
function D.WhoLine()
    local name = Plain(UnitName and UnitName("player")) or "?"
    local race = UnitRace and Plain((UnitRace("player"))) or nil
    local class = UnitClass and Plain((UnitClass("player"))) or nil
    local what = table.concat({ race or "", class or "" }, " "):gsub("^%s+", ""):gsub("%s+$", "")
    return (L["%s, level %d %s"]):format(tostring(name), PlayerLevel(), what)
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local frame, parts
local GOLD = { 1, 0.85, 0.42 }
local MUTED = { 0.70, 0.67, 0.59 }

local function Text(parent, template, size)
    local fs
    if Engine.Panels and Engine.Panels.Text then fs = Engine.Panels:Text(parent, template)
    else fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall"); fs:SetJustifyH("LEFT") end
    if size and fs.SetFont then
        local font, _, flags = fs:GetFont()
        if font then fs:SetFont(font, size, flags) end
    end
    return fs
end
local function Muted(fs) fs:SetTextColor(MUTED[1], MUTED[2], MUTED[3]); return fs end
local function Gold(fs) fs:SetTextColor(GOLD[1], GOLD[2], GOLD[3]); return fs end
local function Title(fs, size) if Engine.StyleTitle then Engine:StyleTitle(fs, size) else Gold(fs) end; return fs end

local function Card(parent, radius, alpha)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    Engine.ApplyGlassStyle(f, alpha or 0.92)
    Engine.RoundGlass(f, radius or 12)
    return f
end

-- A pill button; primary ones are filled with the theme's gold.
local function Pill(parent, w, h, label)
    local b = Engine.CreateGlassButton(parent, w, h, label)
    Engine.RoundGlass(b, "pill", true)
    return b
end
local function SetPrimary(b, on)
    if on then
        Engine.StylePrimary(b)
    else
        Engine.ApplyGlassStyle(b, 0.52)
        if b.label and b.label.SetTextColor then b.label:SetTextColor(1, 1, 1) end
    end
    b.primary = on and true or nil
end

-- A progress line: a dark track with a gold fill.
local function Bar(parent, height)
    local bg = parent:CreateTexture(nil, "ARTWORK")
    bg:SetHeight(height or 4)
    bg:SetColorTexture(0, 0, 0, 0.5)
    local fill = parent:CreateTexture(nil, "OVERLAY")
    fill:SetPoint("TOPLEFT", bg, "TOPLEFT", 0, 0)
    fill:SetPoint("BOTTOMLEFT", bg, "BOTTOMLEFT", 0, 0)
    fill:SetColorTexture(0.91, 0.73, 0.14, 1)
    bg.fill = fill
    function bg:SetPercent(pct, width)
        fill:SetWidth(math.max(1, (width or self:GetWidth() or 100) * math.max(0, math.min(100, pct or 0)) / 100))
        if (pct or 0) <= 0 then fill:Hide() else fill:Show() end
    end
    return bg
end

-- An on/off switch: a pill with a knob that sits right when on.
local function Switch(parent)
    local s = CreateFrame("Button", nil, parent, "BackdropTemplate")
    s:SetSize(36, 18)
    Engine.ApplyGlassStyle(s, 0.6)
    Engine.RoundGlass(s, "pill", true)
    local knob = CreateFrame("Frame", nil, s, "BackdropTemplate")
    knob:SetSize(12, 12)
    Engine.ApplyGlassStyle(knob, 1)
    Engine.RoundGlass(knob, "pill")
    s.knob = knob
    function s:SetOn(on)
        self.on = on and true or false
        knob:ClearAllPoints()
        if on then
            knob:SetPoint("RIGHT", self, "RIGHT", -3, 0)
            Engine.StylePrimary(self)
            knob:SetBackdropColor(0.08, 0.06, 0.03, 1)
        else
            knob:SetPoint("LEFT", self, "LEFT", 3, 0)
            Engine.ApplyGlassStyle(self, 0.6)
            knob:SetBackdropColor(MUTED[1], MUTED[2], MUTED[3], 1)
        end
    end
    return s
end

local function Tip(region, fn)
    region:SetScript("OnEnter", function(self)
        local title, body = fn()
        if not title then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(title, 1, 1, 1, 1, true)
        if body then GameTooltip:AddLine(body, 0.85, 0.82, 0.72, true) end
        GameTooltip:Show()
    end)
    region:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local TABS = { { id = "guides", label = L["Guides"] }, { id = "characters", label = L["Characters"] },
    { id = "settings", label = L["Settings"] } }
D.TABS = TABS

local function SavePosition(f)
    if not AetherGuideDB then return end
    AetherGuideDB.panels = AetherGuideDB.panels or {}
    local point, _, relPoint, x, y = f:GetPoint(1)
    AetherGuideDB.panels.dashboard = { point, relPoint, x, y }
end

-- The top pill: who you are, the tabs and close.
local function BuildPill()
    local pill = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    pill:SetHeight(46)
    pill:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    pill:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    Engine.ApplyGlassStyle(pill, 0.92)
    Engine.RoundGlass(pill, "pill")
    pill:EnableMouse(true)
    pill:RegisterForDrag("LeftButton")
    pill:SetScript("OnDragStart", function() if not DB().locked then frame:StartMoving() end end)
    pill:SetScript("OnDragStop", function() frame:StopMovingOrSizing(); SavePosition(frame) end)
    local mark = CreateFrame("Frame", nil, pill, "BackdropTemplate")
    mark:SetSize(34, 34)
    mark:SetPoint("LEFT", pill, "LEFT", 6, 0)
    Engine.ApplyGlassStyle(mark, 1)
    Engine.RoundGlass(mark, "pill")
    mark:SetBackdropColor(0.23, 0.165, 0.05, 1)
    local icon = mark:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 0)
    icon:SetTexture("Interface\\AddOns\\AetherGuide\\Art\\AetherGuideIcon")
    local name = Title(Text(pill, "GameFontNormal"), 14)
    name:SetPoint("TOPLEFT", mark, "TOPRIGHT", 10, -2)
    name:SetText("AetherGuide")
    local who = Muted(Text(pill, "GameFontHighlightSmall"))
    who:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -2)
    who:SetWordWrap(false)
    parts.who = who
    parts.tabs = {}
    local x = 250
    for i, t in ipairs(TABS) do
        local b = Pill(pill, 100, 28, t.label)
        b:SetPoint("LEFT", pill, "LEFT", x + (i - 1) * 106, 0)
        b.tabId = t.id
        b:SetScript("OnClick", function() D:SetTab(t.id) end)
        parts.tabs[i] = b
    end
    local close = Pill(pill, 28, 28, "x")
    close:SetPoint("RIGHT", pill, "RIGHT", -9, 0)
    close:SetScript("OnClick", function() D:Hide() end)
    Tip(close, function() return L["Close"], L["Escape closes it too."] end)
    parts.close = close
end

-- "You're on": the guide, the step, your pace and Carry on.
local function BuildCurrent(col)
    local c = Card(col, 14)
    c:SetPoint("TOPLEFT", col, "TOPLEFT", 0, 0)
    c:SetPoint("TOPRIGHT", col, "TOPRIGHT", 0, 0)
    c:SetHeight(200)
    local head = Muted(Text(c, "GameFontNormalSmall"))
    head:SetPoint("TOPLEFT", 14, -12)
    head:SetText(L["You're on"])
    local title = Title(Text(c, "GameFontNormal"), 15)
    title:SetPoint("TOPLEFT", 14, -30)
    title:SetPoint("RIGHT", c, "RIGHT", -14, 0)
    title:SetWordWrap(false)
    local step = Muted(Text(c, "GameFontHighlightSmall"))
    step:SetPoint("TOPLEFT", 14, -54)
    local pace = Muted(Text(c, "GameFontHighlightSmall"))
    pace:SetPoint("TOPRIGHT", c, "TOPRIGHT", -14, -54)
    pace:SetJustifyH("RIGHT")
    local bar = Bar(c, 5)
    bar:SetPoint("TOPLEFT", 14, -72)
    bar:SetPoint("TOPRIGHT", c, "TOPRIGHT", -14, -72)
    local nextText = Text(c, "GameFontHighlightSmall")
    nextText:SetPoint("TOPLEFT", 14, -86)
    nextText:SetPoint("RIGHT", c, "RIGHT", -14, 0)
    nextText:SetHeight(58)
    nextText:SetJustifyV("TOP")
    nextText:SetWordWrap(true)
    local go = Pill(c, 222, 28, L["Carry on"])
    go:SetPoint("BOTTOM", c, "BOTTOM", 0, 12)
    go:SetScript("OnClick", function() D:Hide() end)
    SetPrimary(go, true)
    parts.current = { card = c, title = title, step = step, pace = pace, bar = bar, next = nextText, go = go }
    return c
end

local function BuildSession(col, above)
    local c = Card(col, 14)
    c:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -8)
    c:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, -8)
    c:SetHeight(128)
    local head = Muted(Text(c, "GameFontNormalSmall"))
    head:SetPoint("TOPLEFT", 14, -12)
    head:SetText(L["This session"])
    local cells = {}
    for i = 1, 4 do
        local x, y = 14 + ((i - 1) % 2) * 112, -32 - math.floor((i - 1) / 2) * 44
        local value = Gold(Text(c, "GameFontNormalLarge"))
        value:SetPoint("TOPLEFT", x, y)
        local label = Muted(Text(c, "GameFontHighlightSmall"))
        label:SetPoint("TOPLEFT", x, y - 20)
        cells[i] = { value = value, label = label }
    end
    parts.session = { card = c, cells = cells }
    return c
end

local function BuildQuick(col, above)
    local c = Card(col, 14)
    c:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -8)
    c:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, -8)
    c:SetPoint("BOTTOM", col, "BOTTOM", 0, 0)
    local head = Muted(Text(c, "GameFontNormalSmall"))
    head:SetPoint("TOPLEFT", 14, -12)
    head:SetText(L["Quick settings"])
    local rows = {}
    for i, q in ipairs(D.QUICK) do
        local label = Text(c, "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", 14, -36 - (i - 1) * 30)
        label:SetText(q.label)
        local sw = Switch(c)
        sw:SetPoint("TOPRIGHT", c, "TOPRIGHT", -14, -33 - (i - 1) * 30)
        sw:SetScript("OnClick", function(self)
            q.set(not q.get())
            self:SetOn(q.get())
        end)
        rows[i] = { label = label, switch = sw, def = q }
    end
    parts.quick = { card = c, rows = rows }
end

-- The Guides tab: search, the level filter, kinds and the cards.
local GRID_COLS, CARD_H, CARD_GAP = 2, 76, 8
local function BuildGuides(panel)
    local p = CreateFrame("Frame", nil, panel)
    p:SetAllPoints(panel)
    local head = Title(Text(p, "GameFontNormal"), 16)
    head:SetPoint("TOPLEFT", 16, -16)
    head:SetText(L["Pick a guide"])
    local mine = Pill(p, 104, 26, L["For my level"])
    mine:SetPoint("TOPRIGHT", p, "TOPRIGHT", -14, -10)
    mine:SetScript("OnClick", function()
        if AetherGuideDB then AetherGuideDB.dashboardMine = not D:Mine() end
        D.offset = 0
        D:RefreshGuides()
    end)
    Tip(mine, function() return L["For my level"], L["Show only guides near your level."] end)
    local box = CreateFrame("Frame", nil, p, "BackdropTemplate")
    box:SetSize(240, 26)
    box:SetPoint("RIGHT", mine, "LEFT", -8, 0)
    Engine.ApplyGlassStyle(box, 0.8)
    Engine.RoundGlass(box, "pill")
    local edit = CreateFrame("EditBox", nil, box)
    edit:SetPoint("TOPLEFT", 12, -3)
    edit:SetPoint("BOTTOMRIGHT", -12, 3)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(60)
    if edit.SetFontObject and ChatFontNormal then edit:SetFontObject(ChatFontNormal) end
    local hint = Muted(Text(box, "GameFontDisableSmall"))
    hint:SetPoint("LEFT", 12, 0)
    hint:SetText(L["Search a zone, quest or dungeon"])
    local function SyncHint() if (edit:GetText() or "") == "" and not edit:HasFocus() then hint:Show() else hint:Hide() end end
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEditFocusGained", SyncHint)
    edit:SetScript("OnEditFocusLost", SyncHint)
    edit:SetScript("OnTextChanged", function(self)
        SyncHint()
        D:SetQuery(self:GetText() or "")
    end)
    p.chips = {}
    p.cards = {}
    local note = Muted(Text(p, "GameFontHighlightSmall"))
    note:SetPoint("BOTTOMLEFT", 16, 12)
    note:SetPoint("RIGHT", p, "RIGHT", -16, 0)
    note:SetWordWrap(true)
    p.note = note
    p.mine, p.search, p.hint = mine, edit, hint
    p:EnableMouseWheel(true)
    p:SetScript("OnMouseWheel", function(_, delta) D:Scroll(-(delta or 0)) end)
    parts.guides = p
    return p
end

local function GuideCard(p, i)
    if p.cards[i] then return p.cards[i] end
    local c = CreateFrame("Button", nil, p, "BackdropTemplate")
    Engine.ApplyGlassStyle(c, 0.35)
    Engine.RoundGlass(c, 12, true)
    c:SetHeight(CARD_H)
    c.title = Title(Text(c, "GameFontNormal"), 13)
    c.title:SetPoint("TOPLEFT", 12, -10)
    c.title:SetWordWrap(false)
    c.levels = CreateFrame("Frame", nil, c, "BackdropTemplate")
    c.levels:SetSize(56, 18)
    c.levels:SetPoint("TOPRIGHT", c, "TOPRIGHT", -10, -8)
    Engine.ApplyGlassStyle(c.levels, 0.9)
    Engine.RoundGlass(c.levels, "pill")
    c.levelText = Text(c.levels, "GameFontHighlightSmall")
    c.levelText:SetPoint("CENTER", 0, 0)
    c.levelText:SetJustifyH("CENTER")
    c.pack = CreateFrame("Frame", nil, c, "BackdropTemplate")
    c.pack:SetSize(60, 18)
    c.pack:SetPoint("RIGHT", c.levels, "LEFT", -4, 0)
    Engine.ApplyGlassStyle(c.pack, 0.9)
    Engine.RoundGlass(c.pack, "pill")
    c.pack:SetBackdropColor(0.23, 0.165, 0.05, 1)
    c.packText = Gold(Text(c.pack, "GameFontHighlightSmall"))
    c.packText:SetPoint("CENTER", 0, 0)
    c.packText:SetJustifyH("CENTER")
    c.title:SetPoint("RIGHT", c.pack, "LEFT", -6, 0)
    c.blurb = Muted(Text(c, "GameFontHighlightSmall"))
    c.blurb:SetPoint("TOPLEFT", 12, -32)
    c.blurb:SetPoint("RIGHT", c, "RIGHT", -12, 0)
    c.blurb:SetWordWrap(false)
    c.state = Muted(Text(c, "GameFontHighlightSmall"))
    c.state:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -12, 9)
    c.state:SetJustifyH("RIGHT")
    c.state:SetWidth(96)
    c.bar = Bar(c, 4)
    c.bar:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 12, 14)
    c.bar:SetPoint("RIGHT", c.state, "LEFT", -8, 0)
    c:SetScript("OnClick", function(self)
        local ok, why = D:Pick(self.entry)
        if not ok and why and p.note then p.note:SetText(why) end
    end)
    Tip(c, function()
        local e = c.entry
        if not e then return nil end
        local body = D.LevelText(e) .. (e.category and ("  ·  " .. L[e.category]) or "")
        if not e.owned then body = body .. "\n\n" .. D.PackNote(e) end
        return e.title, body
    end)
    p.cards[i] = c
    return c
end

local function Chip(p, i)
    if p.chips[i] then return p.chips[i] end
    local b = Pill(p, 80, 24, "")
    b:SetScript("OnClick", function(self)
        if AetherGuideDB then AetherGuideDB.dashboardKind = self.kindId end
        D.offset = 0
        D:RefreshGuides()
    end)
    p.chips[i] = b
    return b
end

-- The Characters tab.
local CHAR_ROWS = 11
local function BuildCharacters(panel)
    local p = CreateFrame("Frame", nil, panel)
    p:SetAllPoints(panel)
    local head = Title(Text(p, "GameFontNormal"), 16)
    head:SetPoint("TOPLEFT", 16, -16)
    head:SetText(L["Your characters"])
    p.rows = {}
    for i = 1, CHAR_ROWS do
        local r = CreateFrame("Frame", nil, p, "BackdropTemplate")
        Engine.ApplyGlassStyle(r, 0.3)
        Engine.RoundGlass(r, 12)
        r:SetHeight(34)
        r:SetPoint("TOPLEFT", p, "TOPLEFT", 14, -46 - (i - 1) * 40)
        r:SetPoint("RIGHT", p, "RIGHT", -14, 0)
        r.name = Title(Text(r, "GameFontNormal"), 13)
        r.name:SetPoint("LEFT", 12, 0)
        r.name:SetWidth(150)
        r.name:SetWordWrap(false)
        r.level = Muted(Text(r, "GameFontHighlightSmall"))
        r.level:SetPoint("LEFT", 170, 0)
        r.guide = Text(r, "GameFontHighlightSmall")
        r.guide:SetPoint("LEFT", 250, 0)
        r.guide:SetPoint("RIGHT", r, "RIGHT", -140, 0)
        r.guide:SetWordWrap(false)
        r.step = Muted(Text(r, "GameFontHighlightSmall"))
        r.step:SetPoint("RIGHT", r, "RIGHT", -12, 0)
        r.step:SetJustifyH("RIGHT")
        p.rows[i] = r
    end
    p.empty = Muted(Text(p, "GameFontHighlightSmall"))
    p.empty:SetPoint("TOPLEFT", 16, -50)
    p.empty:SetText(L["Log in on a character to see it here."])
    p:EnableMouseWheel(true)
    p:SetScript("OnMouseWheel", function(_, delta)
        D.charOffset = math.max(0, (D.charOffset or 0) - (delta or 0))
        D:RefreshCharacters()
    end)
    parts.characters = p
    return p
end

-- The Settings tab.
local function BuildSettings(panel)
    local p = CreateFrame("Frame", nil, panel)
    p:SetAllPoints(panel)
    local head = Title(Text(p, "GameFontNormal"), 16)
    head:SetPoint("TOPLEFT", 16, -16)
    head:SetText(L["Settings"])
    p.cards = {}
    local all = Pill(p, 120, 26, L["All settings"])
    all:SetPoint("TOPRIGHT", p, "TOPRIGHT", -14, -10)
    all:SetScript("OnClick", function() D:Hide(); Engine.OpenSettings() end)
    parts.settings = p
    return p
end

local function SettingsCard(p, i)
    if p.cards[i] then return p.cards[i] end
    local c = CreateFrame("Button", nil, p, "BackdropTemplate")
    Engine.ApplyGlassStyle(c, 0.35)
    Engine.RoundGlass(c, 12, true)
    c:SetSize(182, 74)
    local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
    c:SetPoint("TOPLEFT", p, "TOPLEFT", 14 + col * 190, -46 - row * 82)
    c.title = Title(Text(c, "GameFontNormal"), 13)
    c.title:SetPoint("TOPLEFT", 12, -12)
    c.blurb = Muted(Text(c, "GameFontHighlightSmall"))
    c.blurb:SetPoint("TOPLEFT", 12, -32)
    c.blurb:SetPoint("RIGHT", c, "RIGHT", -10, 0)
    c.blurb:SetHeight(32)
    c.blurb:SetJustifyV("TOP")
    c.blurb:SetWordWrap(true)
    c:SetScript("OnClick", function(self) if self.def then self.def.click() end end)
    p.cards[i] = c
    return c
end

local function Build()
    if frame then return frame end
    parts = {}
    frame = CreateFrame("Frame", "AetherGuideDashboard", UIParent)
    frame:SetSize(D.WIDTH, D.HEIGHT)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    local saved = DB().panels and DB().panels.dashboard
    if type(saved) == "table" and saved[1] then
        frame:SetPoint(saved[1], UIParent, saved[2] or saved[1], tonumber(saved[3]) or 0, tonumber(saved[4]) or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    end
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "AetherGuideDashboard") end
    BuildPill()
    local col = CreateFrame("Frame", nil, frame)
    col:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -54)
    col:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    col:SetWidth(250)
    local cur = BuildCurrent(col)
    local ses = BuildSession(col, cur)
    BuildQuick(col, ses)
    local panel = Card(frame, 14)
    panel:SetPoint("TOPLEFT", frame, "TOPLEFT", 258, -54)
    panel:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    parts.panel = panel
    BuildGuides(panel)
    BuildCharacters(panel)
    BuildSettings(panel)
    frame:SetScript("OnHide", function()
        if parts.guides and parts.guides.search then parts.guides.search:ClearFocus() end
    end)
    frame:Hide()
    return frame
end

---------------------------------------------------------------------------
-- Filling it in
---------------------------------------------------------------------------
function D:Mine() return DB().dashboardMine ~= false end
function D:Kind()
    local k = DB().dashboardKind
    for _, def in ipairs(self.KINDS) do if def.id == k then return k end end
    return "foryou"
end
function D:Tab()
    local t = DB().dashboardTab
    for _, def in ipairs(TABS) do if def.id == t then return t end end
    return "guides"
end

function D:RefreshLeft()
    if not parts then return end
    parts.who:SetText(D.WhoLine())
    local c, cur = parts.current, D.Current()
    if cur then
        c.title:SetText(cur.title)
        c.step:SetText(cur.step)
        c.pace:SetText(cur.pace or "")
        c.next:SetText(cur.next or "")
        c.bar:SetPercent(cur.pct, 222)
    else
        c.title:SetText(L["No guide yet"])
        c.step:SetText("")
        c.pace:SetText("")
        c.next:SetText(L["Pick one from the guides on the right."])
        c.bar:SetPercent(0, 222)
    end
    local stats = D.SessionStats()
    for i, cell in ipairs(parts.session.cells) do
        local s = stats[i]
        cell.value:SetText(s and s.value or "")
        cell.label:SetText(s and s.label or "")
    end
    if #stats == 0 then parts.session.card:Hide() else parts.session.card:Show() end
    for _, r in ipairs(parts.quick.rows) do r.switch:SetOn(r.def.get()) end
end

-- Titles match at once; steps (quests, zones) a moment after typing stops,
-- since that looks through every loaded guide.
function D:SetQuery(q)
    q = q or ""
    self.query = q
    self.offset = 0
    self.hits = nil
    self:RefreshGuides()
    if #q < 3 then return end
    local function Look()
        if self.query ~= q then return end
        self.hits = D.StepHits(q)
        self:RefreshGuides()
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.3, Look) else Look() end
end

function D:Scroll(rows)
    self.offset = math.max(0, (self.offset or 0) + (rows or 0))
    self:RefreshGuides()
end

-- The guides the tab shows now (for tests too).
function D:Shown()
    self.entries = self.entries or D.Collect()
    return D.Filter(self.entries, self:Kind(), { query = self.query, mine = self:Mine(), hits = self.hits })
end

function D:RefreshGuides()
    if not (parts and parts.guides) then return end
    local p = parts.guides
    local shown, counts = self:Shown()
    local kind = self:Kind()
    SetPrimary(p.mine, self:Mine())
    -- The kind chips, wrapping onto a second row when they don't fit.
    local x, y, n, maxW = 14, -46, 0, (D.WIDTH - 258) - 28
    for _, def in ipairs(self.KINDS) do
        local count = counts[def.id] or 0
        if def.id == "foryou" or def.id == kind or count > 0 or def.id == "leveling" or def.id == "class"
            or def.id == "dungeons" or def.id == "professions" then
            n = n + 1
            local b = Chip(p, n)
            b.kindId = def.id
            b:SetText(("%s  %d"):format(def.label, count))
            local w = math.max(60, (b.label and b.label.GetStringWidth and b.label:GetStringWidth() or 60) + 24)
            if x + w > 14 + maxW then x, y = 14, y - 30 end
            b:SetWidth(w)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", p, "TOPLEFT", x, y)
            x = x + w + 6
            SetPrimary(b, def.id == kind)
            b:Show()
        end
    end
    for i = n + 1, #p.chips do p.chips[i]:Hide() end
    -- The cards: two columns, scrolled a row at a time with the mouse wheel.
    local top = y - 34
    local visibleRows = math.max(1, math.floor((D.HEIGHT - 54 + top - 34) / (CARD_H + CARD_GAP)))
    local per = visibleRows * GRID_COLS
    local maxOffset = math.max(0, math.ceil(#shown / GRID_COLS) - visibleRows)
    self.offset = math.min(self.offset or 0, maxOffset)
    local first = (self.offset or 0) * GRID_COLS
    local cardW = math.floor(((D.WIDTH - 258) - 28 - CARD_GAP) / GRID_COLS)
    local active = CharDB().activeGuideId
    for i = 1, per do
        local e = shown[first + i]
        local c = GuideCard(p, i)
        if e then
            local col, row = (i - 1) % GRID_COLS, math.floor((i - 1) / GRID_COLS)
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", p, "TOPLEFT", 14 + col * (cardW + CARD_GAP), top - row * (CARD_H + CARD_GAP))
            c:SetWidth(cardW)
            c.entry = e
            c.title:SetText(e.title)
            c.levelText:SetText(D.LevelText(e))
            c.levels:SetWidth(math.max(44, (c.levelText:GetStringWidth() or 30) + 16))
            if e.owned then
                c.pack:Hide()
                c.pack:SetWidth(1)
            else
                c.packText:SetText(L["Pack"])
                c.pack:SetWidth(math.max(40, (c.packText:GetStringWidth() or 30) + 16))
                c.pack:Show()
            end
            c.blurb:SetText(D.BlurbOf(e))
            local text, pct = D.StateOf(e)
            c.state:SetText(text)
            c.bar:SetPercent(pct, cardW - 24 - 104)
            c.current = e.id == active
            if c.current then
                c:SetBackdropColor(1, 0.85, 0.42, 0.10)
                c:SetBackdropBorderColor(0.91, 0.73, 0.14, 1)
            else
                Engine.ApplyGlassStyle(c, 0.35)
            end
            c:Show()
        else
            c.entry = nil
            c:Hide()
        end
    end
    for i = per + 1, #p.cards do p.cards[i]:Hide() end
    if #shown == 0 then
        p.note:SetText(self.query and self.query ~= "" and L["No guides match that search."]
            or L["No guides of this kind for your level. Turn off For my level to see them all."])
    elseif #shown > per then
        p.note:SetText((L["%d-%d of %d guides. Scroll for more."]):format(first + 1, math.min(#shown, first + per), #shown))
    else
        p.note:SetText("")
    end
    self.visibleCards = per
end

function D:RefreshCharacters()
    if not (parts and parts.characters) then return end
    local p = parts.characters
    local rows = D.CharacterRows()
    self.charOffset = math.min(self.charOffset or 0, math.max(0, #rows - CHAR_ROWS))
    for i, r in ipairs(p.rows) do
        local c = rows[i + self.charOffset]
        if c then
            r.name:SetText(c.name)
            r.level:SetText(c.level)
            r.guide:SetText(c.guide)
            r.step:SetText(c.step)
            if c.me then r:SetBackdropBorderColor(0.91, 0.73, 0.14, 1) else Engine.ApplyGlassStyle(r, 0.3) end
            r:Show()
        else
            r:Hide()
        end
    end
    if #rows == 0 then p.empty:Show() else p.empty:Hide() end
end

function D:RefreshSettings()
    if not (parts and parts.settings) then return end
    local p = parts.settings
    local cards = D.SettingsCards()
    for i, def in ipairs(cards) do
        local c = SettingsCard(p, i)
        c.def = def
        c.title:SetText(def.title)
        c.blurb:SetText(def.blurb)
        c:Show()
    end
    for i = #cards + 1, #p.cards do p.cards[i]:Hide() end
end

function D:SetTab(id)
    local ok = false
    for _, def in ipairs(TABS) do if def.id == id then ok = true end end
    if not ok then id = "guides" end
    if AetherGuideDB then AetherGuideDB.dashboardTab = id end
    self.tab = id
    if not parts then return end
    for _, b in ipairs(parts.tabs) do SetPrimary(b, b.tabId == id) end
    parts.guides:SetShown(id == "guides")
    parts.characters:SetShown(id == "characters")
    parts.settings:SetShown(id == "settings")
    if id == "guides" then self:RefreshGuides()
    elseif id == "characters" then self:RefreshCharacters()
    else self:RefreshSettings() end
end

function D:Refresh()
    if not (frame and frame:IsShown()) then return end
    self:RefreshLeft()
    self:SetTab(self:Tab())
end

function D:IsShown() return frame ~= nil and frame:IsShown() end

function D:Show()
    Build()
    self.entries = nil -- packs may have loaded since
    self.offset = 0
    frame:Show()
    self:RefreshLeft()
    self:SetTab(self:Tab())
    return true
end

function D:Hide()
    if frame then frame:Hide() end
end

function D:Toggle()
    if self:IsShown() then self:Hide() else self:Show() end
    return true
end

D.Frame = function() return frame end
D.Parts = function() return parts end

---------------------------------------------------------------------------
-- The gear, /ag dashboard, and keeping it current
---------------------------------------------------------------------------
-- UI.lua's gear asks this first: true when the dashboard took the click.
function Engine.OnGearClick()
    if Engine:GetSetting("gearOpensSettings") == true then return false end
    D:Toggle()
    return true
end
-- The gear's tooltip: what a click opens.
function Engine.GearTooltip()
    if Engine:GetSetting("gearOpensSettings") == true then
        return L["Settings"], L["Look, map and arrow, quests, gear, party and more."]
    end
    return L["Dashboard"], L["Your guides, characters and settings."]
end

Engine:RegisterSlash("dashboard", function()
    D:Toggle()
end, L["the dashboard: what you're on, every guide, your characters and settings"])

Engine:RegisterCallback("STEP_CHANGED", function() if D:IsShown() then D:Refresh() end end)
Engine:RegisterCallback("SETTING_CHANGED", function() if D:IsShown() then D:RefreshLeft() end end)
Engine:RegisterCallback("GUIDE_REGISTERED", function() D.entries = nil end)
Engine:RegisterCallback("GLASS_THEME_APPLIED", function() if D:IsShown() then D:Refresh() end end)
