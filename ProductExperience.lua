-- AetherGuide/ProductExperience.lua
-- 8.2 phase 25 (Aether Product Experience): one place that sets AetherGuide
-- up around you and keeps showing you the right thing next.
--
--   Setup (8241)          /ag setup wizard: what you like to do, how well you
--                         know the game, which parts of AetherGuide to keep
--                         on, suggested settings, then a tour. Also a chapter
--                         of Getting started (Onboarding.lua).
--   Experience (8243)     beginner, intermediate or expert. It is the step
--                         text's reading level (StepExperience.lua's
--                         "stepReadingLevel": beginner, standard, expert), not
--                         a second setting, and it also sets how much the
--                         help center explains, how many tools the home
--                         shows, which parts the setup suggests and whether
--                         tours are offered.
--   Your tools (8246)     a row on the dashboard's home (order 94) with the
--                         tools that fit now: the activities you picked, what
--                         you use most (with usage on) and where you are (a
--                         dungeon, a town, a group, a Hardcore character).
--                         /ag setup home also puts your activities' rows
--                         first on the home.
--   Suggestions (8248)    settings that suit your activities, experience
--                         and character, each with why; apply or skip each.
--                         Only settings that exist and differ from yours; the
--                         ones that keep a record say so.
--   What changed (8249)   after an update: the in-game changelog
--                         (Changes.lua) since the version you last played,
--                         your activities first, each line a click away from
--                         trying it, and parts of AetherGuide that are new.
--                         The What's new window gets a button for it.
--   Undo (9268)           /ag setup undo: the settings from before the
--                         setup back, progress untouched.
--   Your AetherGuide (8250) /ag setup: one page that brings the rest
--                         together (setup, parts on and off, experience,
--                         tour, help center, suggestions, what changed, what
--                         you use) and says the one thing to do next.
-- Saved (account wide) in AetherGuideDB.product with ProductSystems.lua:
-- activities, setup, recNo (skipped suggestions), lastVersion, updatedFrom,
-- newSeen, knownSystems, newSystems. Every table is keyed by a fixed list
-- (activities, systems, suggestions).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local PX = {}
E.ProductExperience = PX
local PS, PH = E.ProductSystems, E.ProductHelp

PX.HOME_ORDER = 94
PX.HOME_CHIPS = { beginner = 3, intermediate = 5, expert = 6 }
PX.LEVELS = { beginner = "beginner", intermediate = "standard", expert = "expert" }
PX.MODE_LABELS = { beginner = "Beginner", intermediate = "Intermediate", expert = "Expert" }
PX.MODE_TEXT = {
    beginner = "New to the game or to AetherGuide: game words explained, complicated steps explained by themselves, fewer tools at a time, and tours offered.",
    intermediate = "The usual step text, explanations when you click a step, and the tools that fit what you're doing.",
    expert = "Only the instruction in each step, every command in the help center, more tools on the home and no tours offered.",
}

local function Data() return PS:Data() end
local function Say(text) E:Print(text) end
local function Now() return (time and time()) or os.time() end
local RunWord = PH.RunWord

---------------------------------------------------------------------------
-- Experience level (8243): the step text's reading level
---------------------------------------------------------------------------
function PX:Mode()
    local SX = E.StepExperience
    local lv = SX and SX.Level and SX:Level() or E:GetSetting("stepReadingLevel")
    if lv == "beginner" then return "beginner" elseif lv == "expert" then return "expert" end
    return "intermediate"
end

function PX:SetMode(mode)
    local level = self.LEVELS[mode]
    if not level then return false end
    E:SetSetting("stepReadingLevel", level)
    E:FireEvent("PRODUCT_MODE_CHANGED", mode)
    return true
end

---------------------------------------------------------------------------
-- Activities you picked
---------------------------------------------------------------------------
local actById = {}
for _, a in ipairs(PS.ACTIVITIES) do actById[a.id] = a end

function PX:Activities()
    local d = Data()
    if type(d.activities) ~= "table" then d.activities = {} end
    return d.activities
end

function PX:ToggleActivity(id)
    if not actById[id] then return false end
    local a = self:Activities()
    if a[id] then a[id] = nil else a[id] = true end
    return true
end

local function Hardcore()
    if not E.IsHardcoreProfile then return false end
    local ok, yes = pcall(E.IsHardcoreProfile, E)
    return ok and yes and true or false
end

-- The systems the setup suggests: those of the activities you picked, the
-- Adventure Director and quest helpers always, safety for a Hardcore
-- character; nothing picked means everything. Beginners leave the advanced
-- ones out unless they picked them. Returns { id = true }.
function PX.Suggest(activities, mode, hardcore)
    local out, any = {}, false
    for _, a in ipairs(PS.ACTIVITIES) do
        if activities and activities[a.id] then
            any = true
            for _, id in ipairs(a.systems) do out[id] = true end
        end
    end
    if not any then
        for _, s in ipairs(PS.SYSTEMS) do
            if not (mode == "beginner" and s.advanced) then out[s.id] = true end
        end
        return out
    end
    out.director, out.quests = true, true
    if hardcore then out.safety = true end
    return out
end

function PX:SuggestedSystems()
    return PX.Suggest(self:Activities(), self:Mode(), Hardcore())
end

---------------------------------------------------------------------------
-- What fits now (8246)
---------------------------------------------------------------------------
-- Where you are and what you're like: { activities, mode, inInstance,
-- instanceType, resting, inGroup, level, hardcore, hasGuide }.
function PX:Context()
    local ctx = { activities = self:Activities(), mode = self:Mode(), hardcore = Hardcore() }
    if IsInInstance then
        local ok, inside, kind = pcall(IsInInstance)
        if ok then ctx.inInstance, ctx.instanceType = E.Plain(inside) and true or false, E.Plain(kind) end
    end
    if IsResting then ctx.resting = E.Plain(IsResting()) and true or false end
    if IsInGroup then ctx.inGroup = E.Plain(IsInGroup()) and true or false
    elseif GetNumGroupMembers then ctx.inGroup = (tonumber(E.Plain(GetNumGroupMembers())) or 0) > 0 end
    ctx.level = UnitLevel and tonumber(E.Plain(UnitLevel("player"))) or nil
    ctx.hasGuide = E.GetActiveGuide and E:GetActiveGuide() ~= nil or false
    ctx.playstyle = E:GetSetting("playstyle")
    return ctx
end

-- Rank systems for now. Pure: systems, ctx, isOn(id), useWeight(id) -> 0..1.
-- Returns { { system, score, why = { reasons } } } for systems on, best first.
function PX.Rank(systems, ctx, isOn, useWeight)
    ctx = ctx or {}
    local out = {}
    local picked = {}
    for _, a in ipairs(PS.ACTIVITIES) do
        if ctx.activities and ctx.activities[a.id] then
            for _, id in ipairs(a.systems) do picked[id] = picked[id] or a end
        end
    end
    for i, s in ipairs(systems) do
        if not isOn or isOn(s.id) then
            local score, why = 0, {}
            local function Add(n, reason) score = score + n; if reason then why[#why + 1] = reason end end
            if picked[s.id] then Add(3, (L["You picked %s."]):format(L[picked[s.id].label])) end
            local w = useWeight and useWeight(s.id) or 0
            if w >= 0.3 then Add(3 * w, L["You use it often."]) elseif w > 0 then Add(w) end
            local id = s.id
            if ctx.inInstance and (ctx.instanceType == "party" or ctx.instanceType == "raid") and id == "dungeons" then
                Add(4, ctx.instanceType == "raid" and L["You're in a raid."] or L["You're in a dungeon."])
            end
            if ctx.inInstance and (ctx.instanceType == "pvp" or ctx.instanceType == "arena") and id == "events" then
                Add(3, L["You're in a battleground."])
            end
            if ctx.resting and not ctx.inInstance and (id == "professions" or id == "gold") then Add(1.5, L["You're in town."]) end
            if ctx.inGroup and id == "group" then Add(2, L["You're in a group."]) end
            if ctx.hardcore and id == "safety" then Add(3, L["This is a Hardcore character."]) end
            local lv = tonumber(ctx.level)
            if lv and lv < 20 and (id == "quests" or id == "director") then Add(1) end
            if lv and lv >= 58 and (id == "dungeons" or id == "gold" or id == "events") then Add(1, L["You're at the level cap, or close."]) end
            if ctx.hasGuide and id == "director" then Add(0.5) end
            out[#out + 1] = { system = s, score = score - i * 0.001, why = why }
        end
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    return out
end

function PX:Ranked(ctx)
    return PX.Rank(PS.SYSTEMS, ctx or self:Context(), function(id) return PS:IsOn(id) end, function(id) return PS:UseWeight(id) end)
end

---------------------------------------------------------------------------
-- Suggested settings (8248)
---------------------------------------------------------------------------
-- { id, key, value, system (only while it's on), why, records (keeps a
--   record on this computer), when = function(ctx) }.
local function Picked(id) return function(ctx) return ctx.activities and ctx.activities[id] == true end end
local function ModeIs(m) return function(ctx) return ctx.mode == m end end
local function HardcoreToo(ctx) return ctx.hardcore or (ctx.activities and ctx.activities.hardcore == true) end
PX.RECS = {
    { id = "beginnerHelp", key = "stepContextHelp", value = true, when = ModeIs("beginner"), why = "A short line under the step on how to do it." },
    { id = "beginnerMistakes", key = "stepMistakes", value = true, when = ModeIs("beginner"), why = "A warning before a mistake the route knows about." },
    { id = "beginnerPreview", key = "stepPreviews", value = true, when = ModeIs("beginner"), why = "The quest item's icon and what to kill or loot, under the step." },
    { id = "expertTip", key = "dailyTip", value = false, when = ModeIs("expert"), why = "You know your way around: no daily tip." },
    { id = "expertSure", key = "stepConfidence", value = true, when = ModeIs("expert"), why = "A small word under the step: how sure the route is about it." },
    { id = "questAhead", key = "stepPreview", value = true, when = Picked("questing"), why = "The next steps under the tracker, so you can plan ahead." },
    { id = "questDirector", key = "directorNote", value = true, system = "director", when = Picked("questing"), why = "What's worth doing now, under the step." },
    { id = "dungeonBrief", key = "dungeonBriefing", value = true, system = "dungeons", when = Picked("dungeons"), why = "A briefing and checklist when you enter a dungeon." },
    { id = "dungeonRoles", key = "roleCards", value = true, system = "dungeons", when = Picked("dungeons"), why = "Boss cards for your role." },
    { id = "dungeonQuests", key = "preRunReminder", value = true, system = "dungeons", when = Picked("dungeons"), why = "A reminder of the quests to take before a dungeon." },
    { id = "dungeonJournal", key = "encounterJournal", value = true, system = "dungeons", records = true, when = Picked("dungeons"), why = "Notes on each boss fight you see." },
    { id = "profGather", key = "gatheringDetours", value = true, system = "professions", when = Picked("professions"), why = "Herbs and ore on your way." },
    { id = "profVendors", key = "recipeVendorPins", value = true, system = "professions", when = Picked("professions"), why = "Recipe vendors on the map." },
    { id = "profLedger", key = "professionLedger", value = true, system = "professions", records = true, when = Picked("professions"), why = "What your professions cost and earn." },
    { id = "goldSure", key = "priceConfidence", value = true, system = "gold", when = Picked("gold"), why = "How sure each price is." },
    { id = "goldVendor", key = "vendorTripLine", value = true, system = "gold", when = Picked("gold"), why = "One vendor stop for everything you need to buy and sell." },
    { id = "goldWealth", key = "wealthHistory", value = true, system = "gold", records = true, when = Picked("gold"), why = "A daily record of your gold." },
    { id = "exploreMap", key = "mapUnexplored", value = true, system = "travel", when = Picked("exploring"), why = "Unexplored areas on the map." },
    { id = "exploreStory", key = "zoneStoryLine", value = true, system = "travel", when = Picked("exploring"), why = "The zone's story under the step." },
    { id = "exploreJournal", key = "discoveryJournal", value = true, system = "travel", records = true, when = Picked("exploring"), why = "A journal of what you discover." },
    { id = "explorePassport", key = "explorationPassport", value = true, system = "travel", records = true, when = Picked("exploring"), why = "Stamps for the places you visit." },
    { id = "rareAlerts", key = "rareSpawnAlerts", value = true, system = "events", when = Picked("collecting"), why = "Alerts for rares across zones." },
    { id = "eventAlerts", key = "eventReminders", value = true, system = "events", when = Picked("collecting"), why = "Reminders for world events." },
    { id = "wantedDrops", key = "wantedDrops", value = true, system = "events", when = Picked("collecting"), why = "An alert when something you want can drop nearby." },
    { id = "groupAhead", key = "groupQuestAhead", value = true, system = "group", when = Picked("group"), why = "Say when a group quest is coming up." },
    { id = "groupBar", key = "groupBar", value = true, system = "group", when = Picked("group"), why = "Group buttons above the tracker." },
    { id = "groupLoot", key = "partyLootLine", value = true, system = "group", when = Picked("group"), why = "Who still needs quest items." },
    { id = "storyLine", key = "storyLine", value = true, system = "quests", when = Picked("story"), why = "A short story line under quest steps." },
    { id = "storyChronicle", key = "chronicleKeep", value = true, system = "story", records = true, when = Picked("story"), why = "Your adventure as a journal." },
    { id = "hcHazards", key = "hazardMap", value = true, system = "safety", when = HardcoreToo, why = "Dangerous places on the world map." },
    { id = "hcReady", key = "readinessCheck", value = true, system = "safety", when = HardcoreToo, why = "A readiness check before risky steps." },
    { id = "hcRecovery", key = "recoveryRoute", value = true, system = "safety", when = HardcoreToo, why = "The safest way back after a death or a run." },
    { id = "hcPrep", key = "guardianPrep", value = true, system = "safety", when = HardcoreToo, why = "A warning about supplies before risky steps." },
    { id = "hcChains", key = "guardianChains", value = true, system = "safety", when = HardcoreToo, why = "A warning when a quest leads to a dangerous one." },
    { id = "hcLowHealth", key = "lowHealthSound", value = true, when = HardcoreToo, why = "A sound at low health." },
    { id = "hcOverpull", key = "overpullWarning", value = true, when = HardcoreToo, why = "A warning when too many enemies attack you." },
    { id = "hcEscape", key = "escapeHints", value = true, when = HardcoreToo, why = "Your escapes named when health is low." },
    { id = "routesRecord", key = "recordRoutes", value = true, system = "studio", records = true, when = Picked("routes"), why = "Lets you record your play as a route (/ag rec start)." },
}

-- The suggestions that apply now: { rec, label, current }, in list order.
-- Pure on ctx plus the settings and the saved skips.
function PX:Recommendations(ctx)
    ctx = ctx or self:Context()
    local no = Data().recNo
    local out = {}
    for _, r in ipairs(self.RECS) do
        local def = E:GetSettingDef(r.key)
        if def and not (type(no) == "table" and no[r.id]) and (not r.system or PS:IsOn(r.system)) then
            local ok, yes = pcall(r.when, ctx)
            if ok and yes and E:GetSetting(r.key) ~= r.value and E:SettingValueOK(def, r.value) then
                out[#out + 1] = { rec = r, label = def.label, current = E:GetSetting(r.key) }
            end
        end
    end
    return out
end

function PX:ApplyRec(id)
    for _, r in ipairs(self.RECS) do
        if r.id == id and E:GetSettingDef(r.key) then E:SetSetting(r.key, r.value); return true end
    end
    return false
end

function PX:SkipRec(id)
    for _, r in ipairs(self.RECS) do
        if r.id == id then
            local d = Data()
            if type(d.recNo) ~= "table" then d.recNo = {} end
            d.recNo[id] = true
            return true
        end
    end
    return false
end

function PX:ApplyAllRecs(ctx)
    local n = 0
    for _, x in ipairs(self:Recommendations(ctx)) do if self:ApplyRec(x.rec.id) then n = n + 1 end end
    return n
end

local function RecText(x)
    local r = x.rec
    local word = r.value == true and L["turn on"] or r.value == false and L["turn off"] or tostring(r.value)
    local text = ("%s: %s. %s"):format(L[x.label], word, L[r.why])
    if r.records then text = text .. " " .. L["(Keeps a record on this computer.)"] end
    return text
end
PX.RecText = RecText

---------------------------------------------------------------------------
-- What changed (8249)
---------------------------------------------------------------------------
local VN = E.VersionNumber

-- At login: note an update since the last version you played.
function PX:NoteVersion(current)
    current = current or E.PRODUCT_VERSION
    local d = Data()
    local last = d.lastVersion
    if last == nil and type(AetherGuideDB) == "table" and not AetherGuideDB.firstRun and type(AetherGuideDB.seenNews) == "string" then
        last = AetherGuideDB.seenNews   -- before 8.2: the last What's new you saw
    end
    local a, b = VN(last), VN(current)
    if a and b and a < b then
        d.updatedFrom = last
        d.newSeen = nil
        if type(d.knownSystems) == "table" then
            local new = {}
            for _, s in ipairs(PS.SYSTEMS) do if not d.knownSystems[s.id] then new[s.id] = true end end
            d.newSystems = next(new) and new or nil
        end
    end
    d.lastVersion = current
    d.knownSystems = {}
    for _, s in ipairs(PS.SYSTEMS) do d.knownSystems[s.id] = true end
end

-- Is there something new you haven't looked at?
function PX:HasNews()
    local d = Data()
    return d.updatedFrom ~= nil and d.newSeen ~= d.lastVersion
end

-- The changelog lines since a version: { version, text, word, system, mine, off },
-- your activities' lines first. Pure on Changes.VERSIONS and the systems.
function PX:Changes(from, activities)
    local CH = E.Changes
    local fromN = VN(from) or 0
    activities = activities or self:Activities()
    local mineSys = {}
    for _, a in ipairs(PS.ACTIVITIES) do
        if activities[a.id] then for _, id in ipairs(a.systems) do mineSys[id] = true end end
    end
    local out = {}
    for _, e in ipairs(CH and CH.VERSIONS or {}) do
        local v = VN(e[1]) or 0
        if v > fromN then
            for _, line in ipairs(e[2]) do
                local word, sys
                for w in line:gmatch("/ag (%w+)") do
                    if E.slashCommands and E.slashCommands[w] then
                        word = word or w
                        sys = sys or PS:ForWord(w)
                    end
                end
                out[#out + 1] = { version = e[1], text = line, word = word, system = sys,
                    mine = sys and mineSys[sys] or false, off = sys and PS:IsOff(sys) or false, n = #out }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.mine ~= b.mine then return a.mine end
        return a.n < b.n
    end)
    return out
end

---------------------------------------------------------------------------
-- The setup (8241)
---------------------------------------------------------------------------
function PX:SetupDone() return Data().setup == true end

function PX:FinishSetup()
    Data().setup = true
    E:FireEvent("PRODUCT_SETUP_DONE")
end

-- Put your activities' rows first on the dashboard home (after its own panels).
function PX:ArrangeHome()
    local DP = E.DashboardPanels
    if not (DP and DP.Get) or type(AetherGuideCharDB) ~= "table" then return false end
    local layout = DP:Get()
    local builtin = {}
    for _, p in ipairs(DP.BUILTIN or {}) do builtin[p.id] = true end
    local rank = {}
    for i, r in ipairs(self:Ranked()) do rank[r.system.id] = i end
    local mine = PX.Suggest(self:Activities(), self:Mode(), Hardcore())
    local function Key(p, i)
        if builtin[p.id] then return 0, i end
        if p.id == "productHome" then return 1, i end
        local sys = PS:ForHome(p.id)
        if sys and mine[sys] and next(self:Activities()) then return 2, (rank[sys] or 99) * 1000 + i end
        return 3, i
    end
    local keyed = {}
    for i, p in ipairs(layout) do
        local a, b = Key(p, i)
        keyed[#keyed + 1] = { p = p, a = a, b = b }
    end
    table.sort(keyed, function(x, y) if x.a ~= y.a then return x.a < y.a end return x.b < y.b end)
    local list = {}
    for _, k in ipairs(keyed) do list[#list + 1] = { id = k.p.id, shown = k.p.shown and true or false } end
    AetherGuideCharDB.dashPanels = list
    return true
end

---------------------------------------------------------------------------
-- Undo the first-run setup (9.0 9268). When the setup starts (the wizard,
-- the first welcome or a suggested setting applied), the settings as they
-- are are kept once in AetherGuideDB.onboardingUndo: every setting's value,
-- the tracker's look (full or slim), which parts are on, the activities you
-- picked and the order of the dashboard's home. /ag setup undo (or the row
-- in the setup, or under Other in the settings) puts all of that back.
-- Progress is never touched: your guides and steps, Getting started and
-- tour ticks, and the setup being done all stay.
---------------------------------------------------------------------------
local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
end

function PX:UndoData()
    local u = type(AetherGuideDB) == "table" and AetherGuideDB.onboardingUndo
    return type(u) == "table" and type(u.settings) == "table" and u or nil
end
function PX:CanUndoSetup() return self:UndoData() ~= nil end

-- Keep things as they are, unless a setup already kept them (and hasn't
-- finished: a setup run again after finishing keeps them again).
function PX:KeepBeforeSetup(again)
    local db = AetherGuideDB
    if type(db) ~= "table" then return false end
    local u = self:UndoData()
    if u and not (again and u.finished) then return false end
    local settings, nils = {}, {}
    for _, def in ipairs(E.settingDefs or {}) do
        local v = db[def.key]
        if v == nil then nils[def.key] = true elseif type(v) ~= "table" then settings[def.key] = v end
    end
    local d = Data()
    db.onboardingUndo = { at = Now(), settings = settings, nils = nils, compact = db.compact == true,
        off = Copy(type(d.off) == "table" and d.off or {}), activities = Copy(type(d.activities) == "table" and d.activities or {}),
        panels = type(AetherGuideCharDB) == "table" and Copy(AetherGuideCharDB.dashPanels) or nil }
    return true
end

-- What undoing would change: { { key, label, now, was } } for settings,
-- and whether the look, the parts or the home order differ.
function PX:UndoChanges()
    local u = self:UndoData()
    if not u then return nil end
    local out = {}
    for _, def in ipairs(E.settingDefs or {}) do
        local was
        if u.settings[def.key] ~= nil then was = u.settings[def.key] elseif u.nils[def.key] then was = nil else was = AetherGuideDB[def.key] end
        if (u.settings[def.key] ~= nil or u.nils[def.key]) and AetherGuideDB[def.key] ~= was then
            out[#out + 1] = { key = def.key, label = def.label, now = AetherGuideDB[def.key], was = was }
        end
    end
    local d = Data()
    local function Same(a, b)
        for k, v in pairs(a or {}) do if (b or {})[k] ~= v then return false end end
        for k, v in pairs(b or {}) do if (a or {})[k] ~= v then return false end end
        return true
    end
    return out, { look = (AetherGuideDB.compact == true) ~= u.compact, parts = not Same(d.off, u.off),
        activities = not Same(d.activities, u.activities) }
end

-- Put everything kept back. Returns how many settings changed, or nil
-- when there's nothing to undo.
function PX:UndoSetup()
    local u = self:UndoData()
    if not u then return nil end
    local changes = self:UndoChanges()
    local n = 0
    -- Values put back are not a new choice to share (SharingConsent.lua):
    -- they can turn sharing off, never on, as /ag undo does.
    local SC = E.SharingConsent
    local function putBack()
        for _, c in ipairs(changes) do
            E:SetSetting(c.key, c.was)
            n = n + 1
        end
    end
    if SC and SC.NotAChoice then SC:NotAChoice(putBack) else putBack() end
    local db = AetherGuideDB
    if (db.compact == true) ~= u.compact then
        db.compact = u.compact
        if E.ApplyCompactMode then pcall(E.ApplyCompactMode) end
    end
    local d = Data()
    d.off = Copy(u.off or {})
    d.activities = Copy(u.activities or {})
    PS:Apply()
    E:FireEvent("PRODUCT_SYSTEM_CHANGED")
    if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.dashPanels = Copy(u.panels) end
    db.onboardingUndo = nil
    local D = E.Dashboard
    if D and D.Refresh then pcall(D.Refresh, D) end
    if E.RedrawTracker then pcall(E.RedrawTracker) end
    return n
end

do
    -- A suggested setting applied outside the wizard keeps things first too.
    local apply0 = PX.ApplyRec
    function PX:ApplyRec(id)
        self:KeepBeforeSetup()
        return apply0(self, id)
    end
    local finish0 = PX.FinishSetup
    function PX:FinishSetup()
        local u = self:UndoData()
        if u then u.finished = true end
        return finish0(self)
    end
end

---------------------------------------------------------------------------
-- The one thing to do next (8250)
---------------------------------------------------------------------------
-- { { id, text, page or run } }, most useful first.
function PX:NextSteps()
    local out = {}
    local mode = self:Mode()
    if not self:SetupDone() then
        out[#out + 1] = { id = "setup", text = L["Set AetherGuide up your way"], page = "psetup:1" }
    end
    if self:HasNews() then
        out[#out + 1] = { id = "news", text = (L["See what changed since %s"]):format(tostring(Data().updatedFrom)), page = "pnew" }
    end
    if mode ~= "expert" and not (PH:Toured("all")) then
        out[#out + 1] = { id = "tour", text = L["Take the tour of your tools"], run = function() PH:Tour() end }
    end
    local recs = #self:Recommendations()
    if recs > 0 then
        out[#out + 1] = { id = "recs", text = (L["%d settings suggested for you"]):format(recs), page = "product:recs" }
    end
    local ins = PS:Insights()
    if ins.tracking and not ins.early and #ins.unused > 0 then
        out[#out + 1] = { id = "usage", text = (L["%d parts you never use"]):format(#ins.unused), page = "product:usage" }
    end
    local O = E.Onboarding
    if mode == "beginner" and O and O.NextChapter then
        local c = O:NextChapter()
        if c then
            local cid = c.id
            out[#out + 1] = { id = "chapter", text = (L["Getting started: %s"]):format(L[c.title]), run = function() O:Run(cid) end }
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------
E.ActivityPages = E.ActivityPages or {}
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Head(text) return E:ThemeText("|cffffd966") .. text .. "|r" end
local function Dim(text) return E:ThemeText("|cff99aabb") .. text .. "|r" end
local function Good(text) return E:ThemeText("|cff66dd66") .. text .. "|r" end
local TICK, OPEN = "[x] ", "[ ] "

local function Act(step, open)
    if step.page then open(step.page) elseif step.run then step.run() end
end

-- Your AetherGuide: the hub.
local function Hub(rows, open)
    Row(rows, L["‹ Activity center"], function() open("home") end)
    Row(rows, Head(L["Your AetherGuide"]), nil, L["Set it up, choose its parts, get help and see what's new, in one place."])
    local nexts = PX:NextSteps()
    for i = 1, math.min(3, #nexts) do
        local step = nexts[i]
        Row(rows, Good(L["Next:"]) .. " " .. step.text, function() Act(step, open) end)
    end
    local on = PS:OnList()
    local mode = PX:Mode()
    Row(rows, Head(L["Set it up"]))
    Row(rows, "  " .. (PX:SetupDone() and L["Set it up again"] or L["Set it up your way"]), function() open("psetup:1") end,
        L["What you like to do, how well you know the game and which parts to keep on."])
    Row(rows, "  " .. (L["Parts of AetherGuide: %d of %d on"]):format(#on, #PS.SYSTEMS), function() open("product:tools") end)
    Row(rows, "  " .. (L["Experience: %s"]):format(L[PX.MODE_LABELS[mode]]), function() open("product:mode") end, L[PX.MODE_TEXT[mode]])
    Row(rows, "  " .. (L["Suggested settings (%d)"]):format(#PX:Recommendations()), function() open("product:recs") end)
    Row(rows, "  " .. L["Put your activities first on the dashboard home"], function()
        if PX:ArrangeHome() then Say(L["Your activities come first on the dashboard home now. Customize on the home changes it."]) end
    end)
    Row(rows, Head(L["Learn"]))
    Row(rows, "  " .. L["Tour of your tools"], function() PH:Tour() end)
    Row(rows, "  " .. L["Help center"], function() open("phelp") end)
    Row(rows, "  " .. L["Getting started and tutorials"], function() open("onboarding") end)
    Row(rows, "  " .. L["What's new for you"], function() open("pnew") end)
    Row(rows, "  " .. L["What you use"], function() open("product:usage") end)
end

local function ToolsPage(rows, open)
    Row(rows, L["‹ Your AetherGuide"], function() open("product") end)
    Row(rows, Head(L["Parts of AetherGuide"]), nil,
        L["Click one to turn it off or on. Off takes away its commands, home rows, lines under the step and timers. Your guide, the arrow and the danger lines always stay."])
    PS:Rows(rows, open, "product:tools")
    Row(rows, Dim(L["Turn everything on"]), function() PS:AllOn(); open("product:tools") end)
end

local function ModePage(rows, open)
    Row(rows, L["‹ Your AetherGuide"], function() open("product") end)
    Row(rows, Head(L["How well do you know the game?"]), nil, L["The same choice as the step text's reading level in the settings."])
    local mode = PX:Mode()
    for _, m in ipairs({ "beginner", "intermediate", "expert" }) do
        local mm = m
        Row(rows, (mode == m and TICK or OPEN) .. L[PX.MODE_LABELS[m]] .. "  " .. Dim(L[PX.MODE_TEXT[m]]), function()
            PX:SetMode(mm); open("product:mode")
        end)
    end
end

local function RecsPage(rows, open, back)
    local recs = PX:Recommendations()
    if #recs == 0 then
        Row(rows, Dim(L["Nothing to suggest: your settings already suit what you told AetherGuide."]))
        return
    end
    Row(rows, "  " .. Good(L["Apply them all"]), function() PX:ApplyAllRecs(); open(back) end)
    for _, x in ipairs(recs) do
        local id = x.rec.id
        Row(rows, "  " .. RecText(x), function() PX:ApplyRec(id); open(back) end, L["Click to apply it."])
        Row(rows, "      " .. Dim(L["Not for me"]), function() PX:SkipRec(id); open(back) end)
    end
end

local function UsagePage(rows, open)
    Row(rows, L["‹ Your AetherGuide"], function() open("product") end)
    local ins = PS:Insights()
    Row(rows, Head(L["What you use"]), nil, L["Only a count per part of AetherGuide, kept on this computer."])
    if not ins.tracking then
        Row(rows, "  " .. L["Off. Turn on \"Notice which tools you use\" to see what you use and what you never tried."], function()
            E:SetSetting("usageInsights", true); open("product:usage")
        end, L["Click to turn it on."])
        return
    end
    Row(rows, "  " .. Dim((L["Counting for %d days. Click to stop."]):format(ins.days)), function()
        E:SetSetting("usageInsights", false); open("product:usage")
    end)
    if #ins.used > 0 then Row(rows, Head(L["Most used"])) end
    for i, u in ipairs(ins.used) do
        if i > 6 then break end
        local sid = u.system.id
        Row(rows, ("  %s  %s"):format(L[u.system.label], Dim((L["%d times"]):format(u.n))), function() PH:Open(sid) end)
    end
    if #ins.lately > 0 then
        Row(rows, Head(L["Not lately"]))
        for _, s in ipairs(ins.lately) do Row(rows, "  " .. L[s.label]) end
    end
    if #ins.unused > 0 then
        Row(rows, Head(ins.early and L["Not used yet"] or L["Never used"]), nil,
            ins.early and L["It's early: give it a week before turning anything off."] or nil)
        for _, s in ipairs(ins.unused) do
            local sid = s.id
            Row(rows, "  " .. L[s.label] .. "  " .. Dim(L["Show me"]), function() PH:Demo(sid) end, L[s.blurb])
            if not ins.early then Row(rows, "      " .. Dim(L["Turn it off"]), function() PS:Set(sid, false); open("product:usage") end) end
        end
    end
    Row(rows, Dim(L["Forget the counts"]), function() PS:ClearUsage(); open("product:usage") end)
end

E.ActivityPages.product = function(page, rows, open)
    local sub = page:match("^product:(.+)$")
    if sub == "tools" then return ToolsPage(rows, open)
    elseif sub == "mode" then return ModePage(rows, open)
    elseif sub == "recs" then
        Row(rows, L["‹ Your AetherGuide"], function() open("product") end)
        Row(rows, Head(L["Suggested settings"]), nil, L["Settings that suit what you like to do and how well you know the game."])
        return RecsPage(rows, open, "product:recs")
    elseif sub == "usage" then return UsagePage(rows, open)
    end
    return Hub(rows, open)
end

-- The setup, five pages.
PX.SETUP_STEPS = 5
E.ActivityPages.psetup = function(page, rows, open)
    local n = tonumber(page:match("^psetup:(%d+)")) or 1
    local function Nav(next, label)
        Row(rows, Good(label or L["Next ›"]), function() open("psetup:" .. next) end)
    end
    Row(rows, L["‹ Your AetherGuide"], function() open("product") end)
    PX:KeepBeforeSetup(n == 1)
    if n == 1 then
        Row(rows, Head((L["Setup %d of %d: what do you like to do?"]):format(1, PX.SETUP_STEPS)), nil, L["Pick as many as you like. Click again to unpick."])
        local a = PX:Activities()
        for _, act in ipairs(PS.ACTIVITIES) do
            local id = act.id
            Row(rows, (a[id] and TICK or OPEN) .. L[act.label], function() PX:ToggleActivity(id); open("psetup:1") end)
        end
        Nav(2)
    elseif n == 2 then
        Row(rows, Head((L["Setup %d of %d: how well do you know the game?"]):format(2, PX.SETUP_STEPS)))
        local mode = PX:Mode()
        for _, m in ipairs({ "beginner", "intermediate", "expert" }) do
            local mm = m
            Row(rows, (mode == m and TICK or OPEN) .. L[PX.MODE_LABELS[m]] .. "  " .. Dim(L[PX.MODE_TEXT[m]]), function() PX:SetMode(mm); open("psetup:2") end)
        end
        local def = E:GetSettingDef("playstyle")
        if def and def.choices then
            Row(rows, Head(L["How you play"]), nil, L[def.tooltip or ""])
            local cur = E:GetSetting("playstyle")
            for _, c in ipairs(def.choices) do
                local v = c.value
                Row(rows, (cur == v and TICK or OPEN) .. c.label, function() E:SetSetting("playstyle", v); open("psetup:2") end)
            end
        end
        Nav(3)
    elseif n == 3 then
        Row(rows, Head((L["Setup %d of %d: which parts to keep on?"]):format(3, PX.SETUP_STEPS)), nil,
            L["Parts you turn off go quiet: no commands, home rows, lines under the step or timers. Turn them back on any time."])
        local sug = PX:SuggestedSystems()
        Row(rows, "  " .. Good(L["Use the suggestion"]), function() PS:SetOnly(sug); open("psetup:3") end,
            L["Keeps on the parts for what you picked, and turns the rest off."])
        PS:Rows(rows, open, "psetup:3", sug)
        Nav(4)
    elseif n == 4 then
        Row(rows, Head((L["Setup %d of %d: suggested settings"]):format(4, PX.SETUP_STEPS)))
        RecsPage(rows, open, "psetup:4")
        Nav(5)
    else
        PX:FinishSetup()
        Row(rows, Head(L["All set"]), nil, L["/ag setup brings you back here any time."])
        Row(rows, "  " .. L["Take the tour of your tools"], function() PH:Tour() end)
        Row(rows, "  " .. L["Put your activities first on the dashboard home"], function()
            if PX:ArrangeHome() then Say(L["Your activities come first on the dashboard home now. Customize on the home changes it."]) end
        end)
        Row(rows, "  " .. L["Help center"], function() open("phelp") end)
        Row(rows, "  " .. L["Your AetherGuide"], function() open("product") end)
        if PX:CanUndoSetup() then
            Row(rows, "  " .. L["Undo: put my settings back as they were before the setup"], function()
                local n = PX:UndoSetup()
                if n then Say((L["Settings put back as they were before the setup (%d changed). Your guides and progress are as they were."]):format(n)) end
                open("product")
            end, L["Your guides, steps and Getting started stay as they are."])
        end
    end
end

-- What changed for you.
E.ActivityPages.pnew = function(page, rows, open)
    local d = Data()
    Row(rows, L["‹ Your AetherGuide"], function() open("product") end)
    local from = d.updatedFrom
    d.newSeen = d.lastVersion
    if not from then
        Row(rows, Head(L["What's new for you"]))
        Row(rows, Dim(L["No update since you started using AetherGuide. /ag changes lists what each version brought."]))
        return
    end
    Row(rows, Head((L["What changed since %s"]):format(tostring(from))), nil, L["The parts you picked come first. Click a line to try it."])
    for id in pairs(type(d.newSystems) == "table" and d.newSystems or {}) do
        local s = PS:Get(id)
        if s then
            Row(rows, "  " .. Good(L["New:"]) .. " " .. L[s.label] .. "  " .. Dim(L[s.blurb]), function() PH:Open(id) end)
        end
    end
    local list = PX:Changes(from)
    if #list == 0 then Row(rows, Dim(L["No notes for this version here yet. The website has the full changelog."])) end
    for _, c in ipairs(list) do
        local line = c
        local tip = line.word and ((L["Click to try it: /ag %s"]):format(line.word)) or nil
        if line.off then tip = (L["%s is turned off: click to turn it on."]):format(L[PS:Get(line.system).label]) end
        Row(rows, "  " .. (line.mine and Good("*") .. " " or "") .. L[line.text] .. "  " .. Dim(line.version),
            (line.word or line.off) and function()
                if line.off then PS:Set(line.system, true) end
                if line.word then RunWord(line.word) end
            end or nil, tip)
    end
end

---------------------------------------------------------------------------
-- Your tools on the dashboard's home (8246), order 94
---------------------------------------------------------------------------
function PX.HomeItems()
    local out = {}
    local mode = PX:Mode()
    local max = PX.HOME_CHIPS[mode] or 5
    local KC = E.KnowledgeCenter
    local nx = PX:NextSteps()[1]
    if nx and (nx.id == "setup" or nx.id == "news") then
        local step = nx
        out[#out + 1] = { text = step.text, tip = function() return L["Your AetherGuide"], { L["Click to open it."] } end,
            click = function()
                if step.page and KC then KC:OpenPage(step.page) elseif step.run then step.run() end
            end }
    end
    local ranked = PX:Ranked()
    for _, r in ipairs(ranked) do
        if #out >= max then break end
        if r.score > 0.5 or #out < 2 then
            local s = r.system
            local lines = { L[s.blurb] }
            for _, why in ipairs(r.why) do lines[#lines + 1] = why end
            if mode == "expert" then lines[#lines + 1] = "/ag " .. (s.main or s.words[1]) end
            out[#out + 1] = { text = L[s.label], tip = function() return L[s.label], lines end,
                click = function() RunWord(s.main or s.words[1]) end,
                rightClick = function() PH:Open(s.id) end }
        end
    end
    return out
end

do
    local D = E.Dashboard
    if D and D.AddHomeSection then
        D:AddHomeSection({ id = "productHome", order = PX.HOME_ORDER, head = L["Your tools"], items = function() return PX.HomeItems() end })
    end
end

---------------------------------------------------------------------------
-- /ag setup
---------------------------------------------------------------------------
local function OpenPage(page)
    local KC = E.KnowledgeCenter
    return KC and KC:OpenPage(page) or false
end
PX.OpenPage = OpenPage

local function PrintHub()
    Say(L["Your AetherGuide:"])
    for _, step in ipairs(PX:NextSteps()) do Say("  " .. L["Next:"] .. " " .. step.text) end
    local on = PS:OnList()
    Say("  " .. (L["Parts of AetherGuide: %d of %d on"]):format(#on, #PS.SYSTEMS) .. " (/ag setup tools)")
    Say("  " .. (L["Experience: %s"]):format(L[PX.MODE_LABELS[PX:Mode()]]) .. " (/ag setup mode)")
    Say("  " .. L["/ag setup wizard, tour, help <words>, tips, new, usage, home"])
end

local function SetupCommand(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    if word == "" then
        if not OpenPage("product") then PrintHub() end
    elseif word == "wizard" or word == "again" then
        if not OpenPage("psetup:1") then Say(L["The setup needs the activity center: type /ag activities, then /ag setup again."]) end
    elseif word == "tools" or word == "parts" then
        if arg == "all" then PS:AllOn(); return Say(L["Every part of AetherGuide is on."]) end
        if not OpenPage("product:tools") then
            for _, s in ipairs(PS.SYSTEMS) do Say(("  %s %s (%s)"):format(PS:IsOn(s.id) and "[x]" or "[ ]", L[s.label], s.id)) end
        end
    elseif word == "on" or word == "off" then
        local s = PS:Find(arg)
        if not s then return Say(L["Which part? /ag setup tools lists them."]) end
        PS:Set(s.id, word == "on")
        Say((word == "on" and L["%s is on."] or L["%s is off. /ag setup on %s brings it back."]):format(L[s.label], s.id))
    elseif word == "mode" then
        local m = arg:lower()
        if m == "standard" then m = "intermediate" end
        if PX.LEVELS[m] then
            PX:SetMode(m)
            return Say((L["Experience set to %s. %s"]):format(L[PX.MODE_LABELS[m]], L[PX.MODE_TEXT[m]]))
        end
        if not OpenPage("product:mode") then
            Say((L["Experience: %s. /ag setup mode beginner, intermediate or expert."]):format(L[PX.MODE_LABELS[PX:Mode()]]))
        end
    elseif word == "tour" then
        if arg ~= "" then
            local s = PS:Find(arg)
            if not s then return Say(L["Which part? /ag setup tools lists them."]) end
            return PH:Demo(s.id)
        end
        PH:Tour()
    elseif word == "help" then
        if arg == "" then
            if not OpenPage("phelp") then Say(L["/ag setup help <words> searches the help."]) end
            return
        end
        local s = PS:Get(arg:lower())
        if s then
            if OpenPage("phelp:" .. s.id) then return end
            Say(L[s.label] .. ":")
            for _, line in ipairs(PH:Lines(s.id)) do Say("  " .. line) end
            return
        end
        local lines = PH:SearchLines(arg)
        if #lines == 0 then return Say((L["No help found for \"%s\". /ag help lists every command."]):format(arg)) end
        for _, line in ipairs(lines) do Say(line) end
    elseif word == "tips" or word == "suggestions" then
        if arg == "all" then return Say((L["%d settings changed."]):format(PX:ApplyAllRecs())) end
        if not OpenPage("product:recs") then
            local recs = PX:Recommendations()
            if #recs == 0 then return Say(L["Nothing to suggest: your settings already suit what you told AetherGuide."]) end
            for _, x in ipairs(recs) do Say("  " .. RecText(x)) end
            Say(L["/ag setup tips all applies them."])
        end
    elseif word == "new" then
        if not OpenPage("pnew") then
            local d = Data()
            for _, c in ipairs(PX:Changes(d.updatedFrom or d.lastVersion)) do Say("  " .. L[c.text]) end
            d.newSeen = d.lastVersion
        end
    elseif word == "usage" then
        if arg == "on" or arg == "off" then
            E:SetSetting("usageInsights", arg == "on")
            return Say(arg == "on" and L["AetherGuide counts which parts you use, on this computer only."] or L["AetherGuide stopped counting which parts you use."])
        elseif arg == "clear" then
            PS:ClearUsage()
            return Say(L["The counts are forgotten."])
        end
        if not OpenPage("product:usage") then
            local ins = PS:Insights()
            if not ins.tracking then return Say(L["Counting is off: /ag setup usage on."]) end
            for _, u in ipairs(ins.used) do Say(("  %s: %d"):format(L[u.system.label], u.n)) end
            for _, s in ipairs(ins.unused) do Say("  " .. (L["%s: never used"]):format(L[s.label])) end
        end
    elseif word == "home" then
        if PX:ArrangeHome() then Say(L["Your activities come first on the dashboard home now. Customize on the home changes it."]) end
    elseif word == "undo" then
        local n = PX:UndoSetup()
        if not n then return Say(L["Nothing to undo: the setup hasn't changed your settings."]) end
        Say((L["Settings put back as they were before the setup (%d changed). Your guides and progress are as they were."]):format(n))
    else
        Say(L["/ag setup, or: wizard, tools, on <part>, off <part>, mode, tour [part], help <words>, tips, new, usage, home, undo."])
    end
end

E:RegisterSlash("setup", SetupCommand,
    L["your AetherGuide: set it up (or undo it), its parts, your experience level, tours, help, suggested settings and what's new"])

---------------------------------------------------------------------------
-- Joining the rest: Getting started, the Knowledge Center, the activity
-- center, the What's new window, login
---------------------------------------------------------------------------
do
    local O = E.Onboarding
    if O and O.CHAPTERS and O.byId and not O.byId.setup then
        local ch = { id = "setup", title = "Set it up your way", blurb = "What you like to do, how well you know the game and which parts to keep on.",
            done = function() return PX:SetupDone() end,
            stops = {
                { title = "Set it up your way", text = "Tell AetherGuide what you like to do and how well you know the game. It suggests which parts to keep on and which settings suit you.",
                  try = "Type /ag setup wizard.", check = function() return PX:SetupDone() end,
                  show = function() OpenPage("psetup:1") end },
            } }
        table.insert(O.CHAPTERS, 2, ch)
        O.byId.setup = ch
    end
    local KC = E.KnowledgeCenter
    if KC and KC.TOOLS then
        local have = false
        for _, t in ipairs(KC.TOOLS) do if t.id == "product" then have = true end end
        if not have then
            table.insert(KC.TOOLS, 1, { id = "product", title = "Your AetherGuide", detail = "Set it up, choose its parts, get help and see what's new.",
                page = "product", words = "setup wizard help center tools parts modes beginner expert what's new usage" })
        end
    end
    E.ActivityHomeRows = E.ActivityHomeRows or {}
    table.insert(E.ActivityHomeRows, function(rows, open)
        Row(rows, L["Your AetherGuide: setup, parts, help and what's new"], function() open("product") end)
    end)
    local W = E.Welcome
    if W and W.ShowNews and not W.pxWrapped then
        W.pxWrapped = true
        local news0 = W.ShowNews
        function W:ShowNews(...)
            local f = news0(self, ...)
            if f and not f.pxButton and E.CreateGlassButton then
                local b = E.CreateGlassButton(f, 170, 24, L["What changed for you"])
                b:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 124, 16)
                b:SetScript("OnClick", function() f:Hide(); OpenPage("pnew") end)
                f.pxButton = b
            end
            return f
        end
    end
end

E:RegisterCallback("ENGINE_READY", function() PX:NoteVersion() end)

E:RegisterSettingAction({ id = "setupUndo", section = "other", label = "Undo the first-run setup",
    tooltip = "Puts your settings, the tracker's look, the parts that are on and the home's order back as they were before the setup. Your guides and progress stay.",
    button = "Undo", shown = function() return PX:CanUndoSetup() end,
    run = function()
        local n = PX:UndoSetup()
        if n then Say((L["Settings put back as they were before the setup (%d changed). Your guides and progress are as they were."]):format(n)) end
    end })
