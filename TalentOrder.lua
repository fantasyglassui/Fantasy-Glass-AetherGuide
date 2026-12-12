-- AetherGuide/TalentOrder.lua
-- Talent order (class guides, 4.0): which talent to take next, in order, for
-- the spec you picked.
--
-- The builds are data in the class guides (guide.talentBuilds, from the
-- Dungeons and classes pack): { id, name, default, picks }, where picks holds
-- one "<Tree>: <Talent>" per point, in the order to spend them. Nothing about
-- talents is written here: each pick is matched to the game's own talent data
-- by name, so a talent the game doesn't have (a Forever change) is skipped
-- and listed, never guessed at. The next picks come from the ranks you have:
-- points you spent elsewhere are left alone. The add-on never spends points.
--
-- The chosen spec is kept per character (AetherGuideCharDB.talentSpec).
-- A build may also carry a one-line desc and a role (tank, healer, damage),
-- shown where you pick it (SpecPicker.lua, the dashboard's Your build card).
-- TalentMarks.lua draws this on the game's talent window; Talents.lua names
-- the next talent in its reminder.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = Engine.Plain or function(v) return v end

local TO = {}
Engine.TalentOrder = TO

local function ClassFile()
    if not UnitClass then return nil end
    local _, file = UnitClass("player")
    file = Plain(file)
    return type(file) == "string" and file:upper() or nil
end

local function Faction()
    return UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil
end

-- The loaded class guide with builds for this character's class (your
-- faction's first; the builds are the same in both).
function TO:ClassGuide()
    local class = ClassFile()
    if not class then return nil end
    local faction, other = Faction(), nil
    for _, g in pairs(Engine:GetAllGuides() or {}) do
        if g.kind == "class" and type(g.talentBuilds) == "table" and #g.talentBuilds > 0
            and tostring(g.class or ""):upper() == class then
            if not g.faction or g.faction == "Both" or g.faction == faction then return g end
            other = other or g
        end
    end
    return other
end

-- The pack holding this class's guide, from the catalog (shown before the
-- pack loads). Entries name their class, or carry it in their id
-- ("pack_dc_class_mage_alliance").
local function CatalogAddon(class)
    local lower = "_" .. class:lower() .. "_"
    for id, e in pairs(Engine.AdaptiveCatalog or {}) do
        if type(e) == "table" and e.kind == "class" and e.addon then
            local c = e.class and tostring(e.class):upper()
            if c == class or (not c and (tostring(id) .. "_"):find(lower, 1, true)) then return e.addon end
        end
    end
end

-- One load attempt per class a session (a pack you don't have stays absent).
local tried = {}

-- The builds for this character's class, loading the class guide's pack when
-- needed; nil when there's no class guide (pack not owned).
function TO:Builds(noLoad)
    local g = self:ClassGuide()
    local class = ClassFile()
    if not g and not noLoad and class and not tried[class] and Engine.LoadAdaptivePack then
        local addon = CatalogAddon(class)
        if addon then
            local combat = InCombatLockdown and InCombatLockdown()
            if not combat then
                tried[class] = true
                pcall(Engine.LoadAdaptivePack, Engine, addon)
                g = self:ClassGuide()
            end
        end
    end
    return g and g.talentBuilds or nil, g
end

local function CharDB() return AetherGuideCharDB end

local function Find(builds, want)
    if type(want) ~= "string" then return nil end
    local w = want:lower():gsub("^%s+", ""):gsub("%s+$", "")
    for _, b in ipairs(builds) do
        if tostring(b.id):lower() == w or tostring(b.name or ""):lower() == w then return b end
    end
end

-- The chosen build, or the class guide's default.
function TO:Spec(noLoad)
    local builds = self:Builds(noLoad)
    if not builds then return nil end
    local db = CharDB()
    local chosen = db and Find(builds, db.talentSpec)
    if chosen then return chosen end
    for _, b in ipairs(builds) do if b.default then return b end end
    return builds[1]
end

-- The build this character picked (nil until one is picked: TO:Spec then
-- falls back to the class guide's default).
function TO:Chosen(noLoad)
    local builds = self:Builds(noLoad)
    local db = CharDB()
    return builds and db and Find(builds, db.talentSpec) or nil
end

-- A build's roles as the pack gives them ("tank", "healer", "damage";
-- "tank/damage" for one that does both), or an empty list.
local ROLE_NAMES = { tank = L["Tank"], healer = L["Healer"], damage = L["Damage"] }
function TO.Roles(b)
    local out = {}
    for word in tostring(b and b.role or ""):lower():gmatch("%a+") do
        if ROLE_NAMES[word] then out[#out + 1] = ROLE_NAMES[word] end
    end
    return out
end
function TO.RoleText(b)
    local roles = TO.Roles(b)
    return #roles > 0 and table.concat(roles, L[" or "]) or nil
end

-- How many of a build's points you have already spent the way it says
-- (its picks in order, counted up to your ranks).
function TO:Followed(spec)
    spec = spec or self:Spec(true)
    if not spec then return 0 end
    local map = self:Locate(spec)
    local want, n = {}, 0
    for _, key in ipairs(spec.picks or {}) do
        local t = map[key]
        if t then
            local w = (want[key] or 0) + 1
            want[key] = w
            if t.rank >= w then n = n + 1 end
        end
    end
    return n
end

function TO:SetSpec(id)
    local builds = self:Builds()
    local b = builds and Find(builds, id)
    if not b then return false end
    local db = CharDB()
    if not db then return false end
    db.talentSpec = b.id
    Engine:FireEvent("TALENT_SPEC_CHANGED", b.id)
    return true
end

-- Where each talent sits in the game's talent window, by "<Tree>: <Talent>",
-- and the current spec's picks the game doesn't have.
local function TabName(tab)
    local a, b = GetTalentTabInfo(tab)
    a, b = Plain(a), Plain(b)
    -- Some clients put a tree id first.
    if type(a) == "number" and type(b) == "string" then return b end
    return type(a) == "string" and a or nil
end

-- WoW: Forever's talent window is built on the newer talent system (nodes in
-- a config, C_Traits), and the old GetTalentInfo gives nothing there. Every
-- talent you can see, read from it: { name, rank, maxRank, nodeID, x, y }.
-- rank counts points you've placed but not applied yet, so the marks move as
-- you click.
function TO.TraitTalents()
    local out = {}
    local CT, T = C_ClassTalents, C_Traits
    if not (CT and CT.GetActiveConfigID and T and T.GetConfigInfo and T.GetTreeNodes and T.GetNodeInfo
            and T.GetEntryInfo and T.GetDefinitionInfo) then return out end
    local ok, configID = pcall(CT.GetActiveConfigID)
    configID = ok and Plain(configID) or nil
    if not configID then return out end
    local okc, info = pcall(T.GetConfigInfo, configID)
    local trees = okc and type(info) == "table" and info.treeIDs or {}
    for _, treeID in ipairs(trees) do
        local okn, nodes = pcall(T.GetTreeNodes, treeID)
        for _, nodeID in ipairs(okn and nodes or {}) do
            local oki, node = pcall(T.GetNodeInfo, configID, nodeID)
            if oki and type(node) == "table" and node.isVisible ~= false then
                local entryID = (type(node.activeEntry) == "table" and node.activeEntry.entryID)
                    or (type(node.entryIDs) == "table" and node.entryIDs[1])
                local oke, entry, okd, d = false, nil, false, nil
                if entryID then oke, entry = pcall(T.GetEntryInfo, configID, entryID) end
                local def = oke and type(entry) == "table" and entry.definitionID
                if def then okd, d = pcall(T.GetDefinitionInfo, def) end
                local name = okd and type(d) == "table" and Plain(d.overrideName)
                local spell = okd and type(d) == "table" and Plain(d.spellID)
                if (not name or name == "") and spell then
                    if C_Spell and C_Spell.GetSpellName then name = Plain(C_Spell.GetSpellName(spell))
                    elseif GetSpellInfo then name = Plain((GetSpellInfo(spell))) end
                end
                if type(name) == "string" and name ~= "" then
                    -- 9.0 (9048): the arrows out of this node (its edges' target nodes).
                    local edges = {}
                    for _, e in ipairs(type(node.visibleEdges) == "table" and node.visibleEdges or {}) do
                        local t = type(e) == "table" and tonumber(Plain(e.targetNode))
                        if t then edges[#edges + 1] = t end
                    end
                    out[#out + 1] = { name = name, nodeID = nodeID, edges = edges,
                        rank = tonumber(Plain(node.currentRank)) or tonumber(Plain(node.ranksPurchased)) or 0,
                        maxRank = tonumber(Plain(node.maxRanks)) or 1,
                        x = tonumber(Plain(node.posX)) or 0, y = tonumber(Plain(node.posY)) or 0 }
                end
            end
        end
    end
    return out
end

function TO:Locate(spec)
    local map, missing = {}, {}
    spec = spec or self:Spec(true)
    if not (GetNumTalentTabs and GetNumTalents and (tonumber(Plain(GetNumTalentTabs())) or 0) > 0
            and (tonumber(Plain(GetNumTalents(1))) or 0) > 0) then
        -- The newer talent system: which tree a talent is in comes from the
        -- build's own picks ("<Tree>: <Talent>").
        local treeOf, order = {}, {}
        for _, key in ipairs(spec and spec.picks or {}) do
            local tree, name = tostring(key):match("^(.-): (.+)$")
            if tree and not treeOf[name] then
                treeOf[name] = tree
                if not order[tree] then order[#order + 1] = tree; order[tree] = #order end
            end
        end
        for _, t in ipairs(TO.TraitTalents()) do
            local tree = treeOf[t.name]
            if tree then
                map[tree .. ": " .. t.name] = { tab = order[tree], index = t.nodeID, nodeID = t.nodeID, tier = t.y,
                    column = t.x, rank = t.rank, maxRank = t.maxRank, name = t.name, tree = tree }
            end
        end
    end
    if GetNumTalentTabs and GetTalentTabInfo and GetNumTalents and GetTalentInfo then
        for tab = 1, tonumber(GetNumTalentTabs()) or 0 do
            local tree = TabName(tab)
            if tree then
                for i = 1, tonumber(GetNumTalents(tab)) or 0 do
                    local name, _, tier, column, rank, maxRank = GetTalentInfo(tab, i)
                    name = Plain(name)
                    if type(name) == "string" and name ~= "" then
                        map[tree .. ": " .. name] = { tab = tab, index = i, tier = tier, column = column,
                            rank = tonumber(Plain(rank)) or 0, maxRank = tonumber(Plain(maxRank)) or 0, name = name, tree = tree }
                    end
                end
            end
        end
    end
    local seen = {}
    for _, key in ipairs(spec and spec.picks or {}) do
        if not map[key] and not seen[key] then seen[key] = true; missing[#missing + 1] = key end
    end
    return map, missing
end

-- The next n build picks you haven't taken yet, in order. A talent the build
-- wants k points in counts as taken up to your current rank; picks for a
-- talent the game lacks, or beyond its ranks in the game, are skipped.
function TO:Upcoming(n, noLoad)
    local out = {}
    local spec = self:Spec(noLoad)
    if not spec then return out end
    local map = self:Locate(spec)
    local want = {}
    n = n or 5
    for k, key in ipairs(spec.picks or {}) do
        local t = map[key]
        if t then
            local w = (want[key] or 0) + 1
            want[key] = w
            if w <= t.maxRank and t.rank < w then
                out[#out + 1] = { key = key, name = t.name, tree = t.tree, tab = t.tab, index = t.index, nodeID = t.nodeID,
                    tier = t.tier, column = t.column, rank = w, maxRank = t.maxRank, order = #out + 1, pick = k }
                if #out >= n then break end
            end
        end
    end
    return out
end

-- Why a talent is in the build (5.0 #95): the build's own line for it
-- (build.why = { ["Tree: Talent"] = "..." }), or nil.
function TO:Why(key, spec)
    spec = spec or self:Spec(true)
    local why = spec and type(spec.why) == "table" and spec.why[key]
    return type(why) == "string" and why or nil
end

function TO:NextText(noLoad)
    local u = self:Upcoming(1, noLoad)[1]
    if not u then return nil end
    local text = (L["next: %s (rank %d/%d)"]):format(u.name, u.rank, u.maxRank)
    local why = self:Why(u.key)
    if why then text = text .. " " .. (L["Why: %s"]):format(Engine:PackText(why)) end
    return text
end

-- One line for the dashboard's spec card: "Frost, next: Improved Frostbolt
-- (3/5)". Doesn't load the class guide's pack; nil without builds.
function TO:Summary()
    local spec = self:Spec(true)
    if not spec then return nil end
    local name = spec.name or spec.id
    local u = self:Upcoming(1, true)[1]
    if not u then return (L["%s, build complete."]):format(name) end
    return (L["%s, next: %s (%d/%d)"]):format(name, u.name, u.rank, u.maxRank)
end

-- Open the game's talent window (where the next talent is marked).
-- The talent window has had several names across game clients: try each way of
-- opening it, and only say it opened when one of them is really shown.
TO.FRAMES = { "PlayerTalentFrame", "TalentFrame", "PlayerSpellsFrame", "ClassTalentFrame" }
TO.ADDONS = { "Blizzard_TalentUI", "Blizzard_PlayerSpells", "Blizzard_ClassTalentUI" }
TO.BUTTONS = { "TalentMicroButton", "PlayerSpellsMicroButton" }

function TO.Shown()
    for _, name in ipairs(TO.FRAMES) do
        local f = _G[name]
        if type(f) == "table" and f.IsShown and f:IsShown() then return f end
    end
    -- WoW: Forever's own window, once the talent marks have found it.
    local TM = Engine.TalentMarks
    local w = TM and TM.found and TM.found.window
    if w and w.IsShown and w:IsShown() then return w end
end

-- On WoW: Forever an add-on must not open the talent window itself: the
-- game's window layout then runs as the add-on's, it lays out the action bars
-- too, and those bars are blocked in the next fight (ADDON_ACTION_BLOCKED
-- MainActionBar:SetPointBase). Pressing N or the bar button is the game's own,
-- and the marks find the window then.
function TO.MayOpen() return issecretvalue == nil end

function TO:Open()
    if TO.Shown() then return true end
    if not TO.MayOpen() then
        if Engine.TalentMarks and Engine.TalentMarks.Look then Engine.TalentMarks:Look() end
        AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["Press N to open your talent window; the next talent of your build is marked there."])
        return false
    end
    if InCombatLockdown and InCombatLockdown() then
        AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["The game doesn't let add-ons open the talent window in combat. Press N, or try again after the fight."])
        return false
    end
    local tries = {
        function() if ToggleTalentFrame then ToggleTalentFrame() end end,
        function()
            local U = PlayerSpellsUtil
            if U and U.OpenToClassTalentsTab then U.OpenToClassTalentsTab()
            elseif U and U.ToggleClassTalentFrame then U.ToggleClassTalentFrame() end
        end,
        function()
            local addons = Engine.AddOns or C_AddOns
            if addons and addons.LoadAddOn then
                for _, a in ipairs(TO.ADDONS) do pcall(addons.LoadAddOn, a) end
            end
            for _, name in ipairs(TO.FRAMES) do
                local f = _G[name]
                if type(f) == "table" and ShowUIPanel then pcall(ShowUIPanel, f) end
                if TO.Shown() then return end
            end
        end,
        function()
            for _, name in ipairs(TO.BUTTONS) do
                local b = _G[name]
                if type(b) == "table" and b.Click then b:Click(); if TO.Shown() then return end end
            end
        end,
    }
    for _, try in ipairs(tries) do
        pcall(try)
        if TO.Shown() then return true end
        -- It may be Forever's own window, which has no name to check: look for it.
        if Engine.TalentMarks and Engine.TalentMarks.Scan then
            pcall(Engine.TalentMarks.Scan, Engine.TalentMarks)
            if TO.Shown() then Engine.TalentMarks:Refresh(); return true end
        end
    end
    -- WoW: Forever's own window has none of those names: the marks look for it.
    if Engine.TalentMarks and Engine.TalentMarks.Look then Engine.TalentMarks:Look() end
    AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["Couldn't open the talent window from here. Press N to open it; the next talent of your build is marked there."])
    return false
end

local function Say(msg)
    AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. msg)
end

local function BuildList(builds, spec)
    local parts = {}
    for _, b in ipairs(builds) do
        local label = ("%s (%s)"):format(b.name or b.id, b.id)
        if spec and b.id == spec.id then label = label .. " " .. L["[yours]"] end
        parts[#parts + 1] = label
    end
    return table.concat(parts, ", ")
end
TO.BuildList = BuildList

Engine:RegisterSlash("spec", function(rest)
    local builds = TO:Builds()
    if not builds then
        Say(L["the talent builds for your class come with the Dungeons and classes pack."])
        return
    end
    rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if rest ~= "" then
        if TO:SetSpec(rest) then
            local next = TO:NextText()
            Say((L["your spec is now %s."]):format(TO:Spec().name or TO:Spec().id) .. (next and (" " .. next) or ""))
        else
            Say((L["no build called %s. Builds: %s."]):format(rest, BuildList(builds, TO:Spec())))
        end
        return
    end
    -- No name: the picker (SpecPicker.lua), or the list in chat without it.
    if Engine.SpecPicker and Engine.SpecPicker:Open() then return end
    local spec = TO:Spec()
    Say((L["your spec: %s. Builds: %s."]):format(spec.name or spec.id, BuildList(builds, spec)))
    Say(L["type /ag spec <name> to change it. The next talent is marked on your talent window (N)."])
end, "your talent spec: list the builds, or pick one (/ag spec <name>)")
