-- AetherGuide/Personal.lua
-- 5.0 phases 11 and 12: the interface and making it yours.
--
--   * One place for notices (#108): everything AetherGuide says in chat is
--     also kept in a list (the last 50, per character); /ag notices shows it.
--   * Quick search for everything (#102): /ag search <words> finds guides,
--     settings and commands in one go.
--   * Minimal mode (#105): only the step and the arrow: the extra lines under
--     the step are left out.
--   * Progress timeline (#107): /ag timeline, what you've finished, what
--     you're on and what's coming next on the route.
--   * Playstyle profiles (#111): casual, completionist, speed or hardcore
--     sets a few settings at once to suit how you play.
--   * Learns what you like (#112, #115): the kinds of guides you start are
--     counted on your computer only, and the dashboard's picks put one of
--     the kind you start most near the top.
--   * Reminders you choose (#119): /ag remind 30 check the auction house.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local P = {}
E.Personal = P
P.Now = function() return (time and time()) or os.time() end

---------------------------------------------------------------------------
-- One place for notices (108)
---------------------------------------------------------------------------

P.KEEP_NOTICES = 50

local function Notices()
    if type(AetherGuideCharDB) ~= "table" then return nil end
    if type(AetherGuideCharDB.notices) ~= "table" then AetherGuideCharDB.notices = {} end
    return AetherGuideCharDB.notices
end

function P:Note(text)
    local list = Notices()
    if not list or type(text) ~= "string" or text == "" then return end
    list[#list + 1] = { at = self.Now(), text = text }
    while #list > self.KEEP_NOTICES do table.remove(list, 1) end
end

local print0 = E.Print
function E:Print(text)
    pcall(P.Note, P, tostring(text))
    return print0(self, text)
end

E:RegisterSlash("notices", function(rest)
    local list = Notices() or {}
    if tostring(rest or ""):lower():find("^clear") then
        for i = #list, 1, -1 do list[i] = nil end
        print0(E, L["Notices cleared."])
        return
    end
    if #list == 0 then print0(E, L["No notices yet."]); return end
    print0(E, L["What AetherGuide said lately, newest last:"])
    for i = math.max(1, #list - 14), #list do
        local n = list[i]
        local ago = E.Ago and E.Ago(P.Now() - (n.at or 0)) or ""
        AetherGuide.Out(("  |cff999999%s|r %s"):format(ago, n.text))
    end
end, L["everything AetherGuide said lately, in one list (/ag notices clear)"])

---------------------------------------------------------------------------
-- Quick search (102)
---------------------------------------------------------------------------

-- Guides, settings and commands matching every word: { guides, settings, commands }.
function P.Search(text, guides, settings, commands)
    local words = {}
    for w in tostring(text or ""):lower():gmatch("%S+") do words[#words + 1] = w end
    local function Hit(s)
        s = tostring(s or ""):lower()
        for _, w in ipairs(words) do if not s:find(w, 1, true) then return false end end
        return #words > 0
    end
    local out = { guides = {}, settings = {}, commands = {} }
    for _, g in pairs(guides or {}) do
        if type(g) == "table" and Hit(g.title) then out.guides[#out.guides + 1] = g end
    end
    table.sort(out.guides, function(a, b) return tostring(a.title) < tostring(b.title) end)
    for _, def in pairs(settings or {}) do
        if type(def) == "table" and (Hit(def.label) or Hit(def.tooltip)) then out.settings[#out.settings + 1] = def end
    end
    table.sort(out.settings, function(a, b) return tostring(a.label) < tostring(b.label) end)
    for word, c in pairs(commands or {}) do
        if type(c) == "table" and not c.hidden and (Hit(word) or Hit(c.help)) then
            out.commands[#out.commands + 1] = { word = word, help = c.help }
        end
    end
    table.sort(out.commands, function(a, b) return a.word < b.word end)
    return out
end

local function SettingDefs()
    local out = {}
    for _, def in pairs(E.settingDefs or {}) do out[#out + 1] = def end
    return out
end

E:RegisterSlash("search", function(rest)
    if tostring(rest or ""):match("^%s*$") then E:Print(L["Type what to look for: /ag search flight"]); return end
    local r = P.Search(rest, E:GetAllGuides(), SettingDefs(), E.slashCommands)
    if #r.guides + #r.settings + #r.commands == 0 then E:Print(L["Nothing found."]); return end
    if #r.guides > 0 then
        E:Print((L["Guides (%d):"]):format(#r.guides))
        for i = 1, math.min(5, #r.guides) do AetherGuide.Out("  " .. tostring(r.guides[i].title)) end
    end
    if #r.settings > 0 then
        E:Print((L["Settings (%d):"]):format(#r.settings))
        for i = 1, math.min(5, #r.settings) do AetherGuide.Out("  " .. tostring(r.settings[i].label)) end
    end
    if #r.commands > 0 then
        E:Print((L["Commands (%d):"]):format(#r.commands))
        for i = 1, math.min(6, #r.commands) do
            local c = r.commands[i]
            AetherGuide.Out(("  /ag %s - %s"):format(c.word, tostring(c.help or "")))
        end
    end
end, L["find guides, settings and commands in one go"])

---------------------------------------------------------------------------
-- Minimal mode (105)
---------------------------------------------------------------------------

E:RegisterSetting({ key = "minimalMode", section = "display", default = false,
    label = L["Minimal mode"],
    tooltip = L["Only the step and the arrow: the extra lines under the step are left out."] })

local lines0 = E.GetNoteLines
if type(lines0) == "function" then
    function E:GetNoteLines(...)
        local lines = lines0(self, ...)
        if self:GetSetting("minimalMode") ~= true then return lines end
        -- Minimal mode leaves the extra lines out, but a Hardcore character
        -- keeps the danger ones (6.0 final #35, 9055). .all keeps the whole
        -- list, for a tracker look that sorts the lines itself.
        local out = { critical = {}, providers = {}, all = lines }
        local ids = type(lines.providers) == "table" and lines.providers or {}
        if self.KeepsCriticalLines and self:KeepsCriticalLines() and type(lines.critical) == "table" then
            for i, text in ipairs(lines) do
                if lines.critical[i] then
                    out[#out + 1] = text
                    out.critical[#out], out.providers[#out] = true, ids[i]
                end
            end
        end
        return out
    end
end

---------------------------------------------------------------------------
-- Progress timeline (107)
---------------------------------------------------------------------------

-- { done = { titles }, now = { title, step, steps }, next = { titles } }.
function P:Timeline(look)
    look = look or 3
    local out = { done = {}, next = {} }
    local FG = E.FinishedGuides
    local list = FG and FG.List and FG.List() or {}
    for i = math.min(#list, 3), 1, -1 do out.done[#out.done + 1] = list[i].title end
    local _, idx, g = E:GetActiveStep()
    if g then
        out.now = { title = g.title or g.id, step = idx, steps = #(g.steps or {}) }
        local n, seen = g.nextGuideId, 0
        while n and seen < look do
            local ng = E:GetGuide(n)
            if not ng then break end
            out.next[#out.next + 1] = ng.title or ng.id
            n, seen = ng.nextGuideId, seen + 1
        end
    end
    return out
end

E:RegisterSlash("timeline", function()
    local t = P:Timeline()
    for _, title in ipairs(t.done) do E:Print("  |cff66ff66" .. L["done"] .. "|r  " .. tostring(title)) end
    if t.now then
        E:Print(("  |cffffd966%s|r  %s (%s)"):format(L["now"], tostring(t.now.title), (L["step %d of %d"]):format(t.now.step or 0, t.now.steps)))
    else
        E:Print(L["No guide picked: /ag dashboard."])
    end
    for _, title in ipairs(t.next) do E:Print("  " .. L["next"] .. "  " .. tostring(title)) end
end, L["what you've finished, what you're on and what's coming next"])

---------------------------------------------------------------------------
-- Playstyle profiles (111)
---------------------------------------------------------------------------

P.PLAYSTYLES = {
    casual = { skipOutleveled = false, otherWays = true, beforeYouStart = true, guideSummary = true, missedQuestHelp = true },
    completionist = { skipOutleveled = false, otherWays = true, beforeYouStart = true, guideSummary = true, missedQuestHelp = true },
    speed = { skipOutleveled = true, otherWays = false, beforeYouStart = false, guideSummary = true, missedQuestHelp = false },
    hardcore = { skipOutleveled = false, otherWays = true, beforeYouStart = true, gearCheck = true, recordCloseCalls = true,
        hardcoreStyle = "careful" },
}

function P:ApplyPlaystyle(name)
    local set = self.PLAYSTYLES[name]
    if not set then return false end
    for key, value in pairs(set) do
        if E.GetSettingDef and E:GetSettingDef(key) then E:SetSetting(key, value) end
    end
    return true
end

E:RegisterSetting({ key = "playstyle", section = "other", default = "none",
    choices = { { value = "none", label = L["Not set"] }, { value = "casual", label = L["Casual"] },
        { value = "completionist", label = L["Completionist"] }, { value = "speed", label = L["Speed"] },
        { value = "hardcore", label = L["Hardcore"] } },
    label = L["How you play"],
    tooltip = L["Sets a few settings at once to suit how you play. You can still change each one after."],
    onChange = function(value) P:ApplyPlaystyle(value) end })

---------------------------------------------------------------------------
-- Learns what you like (112, 115)
---------------------------------------------------------------------------

local function Likes()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.guideLikes) ~= "table" then AetherGuideDB.guideLikes = {} end
    return AetherGuideDB.guideLikes
end
P.Likes = Likes

function P:NoteStart(g)
    if type(g) ~= "table" or type(g.category) ~= "string" then return end
    local likes = Likes()
    likes[g.category] = (likes[g.category] or 0) + 1
end

-- The kind of guide you start most, or nil (needs a few starts).
function P:Favourite(likes)
    likes = likes or Likes()
    local best, n = nil, 0
    for cat, c in pairs(likes) do if c > n then best, n = cat, c end end
    return n >= 3 and best or nil
end

-- Picks with one of your favourite kind moved up to second place. Pure.
function P.Reorder(picks, favourite)
    if not favourite or #picks < 3 then return picks end
    for i = 3, #picks do
        local e = picks[i] and picks[i].entry
        if e and e.category == favourite then
            local p = table.remove(picks, i)
            p.why = p.why or L["A kind of guide you often pick."]
            table.insert(picks, 2, p)
            break
        end
    end
    return picks
end

-- A step of another guide than the last one means you started (or went
-- back to) that guide. (Core's SelectGuide stays its own: tests/hooks_test.lua.)
local lastGuideId
E:RegisterCallback("STEP_CHANGED", function(g)
    if type(g) ~= "table" or g.id == lastGuideId then return end
    if lastGuideId ~= nil then P:NoteStart(g) end   -- not the guide picked up at login
    lastGuideId = g.id
end)

local function WrapPicks()
    local D = E.Dashboard
    if not (D and D.Picks) or D.likesWrapped then return end
    D.likesWrapped = true
    local base = D.Picks
    D.Picks = function(...)
        local picks = base(...)
        if type(picks) == "table" then return P.Reorder(picks, P:Favourite()) end
        return picks
    end
end
E:RegisterCallback("ENGINE_READY", WrapPicks)
WrapPicks()

---------------------------------------------------------------------------
-- Reminders you choose (119)
---------------------------------------------------------------------------

local function Reminders()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.reminders) ~= "table" then AetherGuideCharDB.reminders = {} end
    return AetherGuideCharDB.reminders
end
P.Reminders = Reminders

function P:Remind(minutes, text)
    minutes = tonumber(minutes)
    if not minutes or minutes <= 0 or minutes > 60 * 24 * 7 or type(text) ~= "string" or text == "" then return false end
    local list = Reminders()
    list[#list + 1] = { at = self.Now() + math.floor(minutes * 60), text = text }
    return true
end

-- The reminders that are due: removed from the list and returned.
function P:Due(now)
    now = now or self.Now()
    local due, list = {}, Reminders()
    for i = #list, 1, -1 do
        if (list[i].at or 0) <= now then table.insert(due, 1, table.remove(list, i)) end
    end
    return due
end

E:RegisterNavigationTask("reminders", 5, function() return #Reminders() > 0 end, function()
    for _, r in ipairs(P:Due()) do E:Print((L["Reminder: %s"]):format(r.text)) end
end)

E:RegisterSlash("remind", function(rest)
    local m, text = tostring(rest or ""):match("^%s*(%d+)%s+(.-)%s*$")
    if m and P:Remind(m, text) then
        E:Print((L["I'll remind you in %d minutes."]):format(tonumber(m)))
        return
    end
    local list = Reminders()
    if #list == 0 then E:Print(L["/ag remind 30 check the auction house: a reminder in 30 minutes."]); return end
    for _, r in ipairs(list) do
        E:Print((L["In %d min: %s"]):format(math.max(0, math.floor((r.at - P.Now()) / 60 + 0.5)), r.text))
    end
end, L["a reminder in so many minutes (/ag remind 30 check the auction house)"])
