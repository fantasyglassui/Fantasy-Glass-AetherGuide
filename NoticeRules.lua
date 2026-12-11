-- AetherGuide/NoticeRules.lua
-- 7.0 phase 10, #7095: rules for what AetherGuide tells you, and when.
--
-- Builds on the notices list (Personal.lua keeps the last 50 things
-- AetherGuide said, /ag notices). A rule says: notices (or suggestions)
-- with these words, under this condition, get this treatment:
--   hide       notices: kept in the list, not shown in chat
--              suggestions: left out of the list
--   highlight  notices: shown in a bright colour with a sound, and pinned
--              on the dashboard's Notices row
--   raise      suggestions: put higher
--   lower      suggestions: put lower
-- Conditions: always, in combat, in a dungeon or raid, in a group, while
-- resting, or under / from a level.
-- Rules are saved account wide (AetherGuideDB.noticeRuleList, at most 30).
--   /ag rules                       list them (and open the page)
--   /ag rules add hide flight path  hide notices with "flight path"
--   /ag rules add highlight rare when group
--   /ag rules add lower suggestions dungeon when level<20
--   /ag rules remove <n> | off <n> | on <n> | clear | test <text>
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local NR = {}
E.NoticeRules = NR

NR.MAX = 30
NR.ACTIONS = { hide = true, highlight = true, raise = true, lower = true }
NR.WHEN = { "always", "combat", "instance", "group", "resting" }
NR.WHEN_LABELS = { always = "always", combat = "in combat", instance = "in a dungeon or raid",
    group = "in a group", resting = "while resting" }
NR.ACTION_LABELS = { hide = "Hide", highlight = "Highlight", raise = "Raise", lower = "Lower" }
NR.RAISE = 1.5   -- score multiplier for raise (lower divides)
NR.HIGHLIGHT_COLOR = "|cffffd24a"

---------------------------------------------------------------------------
-- Rules (pure parts are tested)
---------------------------------------------------------------------------
-- A rule: { words = "text", action, target = "notice"|"suggestion", when, minLevel, maxLevel, off }
function NR.Valid(rule)
    if type(rule) ~= "table" or not NR.ACTIONS[rule.action] then return nil end
    local words = tostring(rule.words or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if words == "" or #words > 60 then return nil end
    local target = (rule.action == "raise" or rule.action == "lower") and "suggestion"
        or (rule.target == "suggestion" and "suggestion" or "notice")
    if rule.action == "highlight" then target = "notice" end
    local when = "always"
    for _, w in ipairs(NR.WHEN) do if rule.when == w then when = w end end
    local out = { words = words, action = rule.action, target = target, when = when, off = rule.off and true or nil }
    local lo, hi = tonumber(rule.minLevel), tonumber(rule.maxLevel)
    if lo and lo >= 1 and lo <= 60 then out.minLevel = math.floor(lo) end
    if hi and hi >= 1 and hi <= 60 then out.maxLevel = math.floor(hi) end
    return out
end

-- "/ag rules add ..." text -> rule, or nil and why. Pure.
--   <hide|highlight|raise|lower> [suggestions|notices] <words> [when <condition>]
--   condition: combat, instance (dungeon, raid), group (party), resting, level<N, level>N
function NR.Parse(text)
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local action, rest = text:match("^(%a+)%s*(.-)$")
    action = action and action:lower()
    if not (action and NR.ACTIONS[action]) then return nil, "action" end
    local rule = { action = action }
    local first, after = rest:match("^(%a+)%s*(.-)$")
    first = first and first:lower()
    if first == "suggestions" or first == "suggestion" then rule.target = "suggestion"; rest = after
    elseif first == "notices" or first == "notice" then rule.target = "notice"; rest = after end
    local words, cond = rest:match("^(.-)%s+when%s+(.+)$")
    if not words then words = rest end
    rule.words = words
    if cond then
        cond = cond:lower():gsub("%s+", "")
        local lt, gt = cond:match("^level<(%d+)$"), cond:match("^level>(%d+)$")
        if lt then rule.maxLevel = tonumber(lt) - 1
        elseif gt then rule.minLevel = tonumber(gt) + 1
        elseif cond == "combat" or cond == "incombat" then rule.when = "combat"
        elseif cond == "instance" or cond == "dungeon" or cond == "raid" then rule.when = "instance"
        elseif cond == "group" or cond == "party" then rule.when = "group"
        elseif cond == "resting" or cond == "rested" or cond == "inn" or cond == "city" then rule.when = "resting"
        elseif cond ~= "always" then return nil, "when" end
    end
    local v = NR.Valid(rule)
    if not v then return nil, "words" end
    return v
end

-- Does a rule hold now? state = { combat, instance, group, resting, level }. Pure.
function NR.Holds(rule, state)
    if rule.off then return false end
    state = state or {}
    local level = tonumber(state.level)
    if rule.minLevel and level and level < rule.minLevel then return false end
    if rule.maxLevel and level and level > rule.maxLevel then return false end
    if rule.when == "always" or not rule.when then return true end
    return state[rule.when] and true or false
end

-- Does text have every word of the rule? Pure.
function NR.Matches(rule, text)
    text = tostring(text or ""):lower()
    for w in rule.words:gmatch("%S+") do
        if not text:find(w, 1, true) then return false end
    end
    return true
end

-- The rule that decides a notice: hide wins over highlight. Pure.
function NR.ForNotice(rules, text, state)
    local hit
    for i, r in ipairs(rules or {}) do
        if r.target == "notice" and NR.Holds(r, state) and NR.Matches(r, text) then
            if r.action == "hide" then return r, i end
            hit = hit or r
        end
    end
    return hit
end

-- Suggestions after the rules: hidden ones out, raised and lowered ones
-- rescored and the list sorted again. Pure (state given).
function NR.ApplyToSuggestions(rules, list, state)
    local active = {}
    for _, r in ipairs(rules or {}) do
        if r.target == "suggestion" and NR.Holds(r, state) then active[#active + 1] = r end
    end
    if #active == 0 then return list end
    local out = {}
    for _, o in ipairs(list or {}) do
        local hay = table.concat({ tostring(o.title or ""), tostring(o.kind or ""), tostring(o.why or ""), tostring(o.source or "") }, " ")
        local keep, mult = true, 1
        for _, r in ipairs(active) do
            if NR.Matches(r, hay) then
                if r.action == "hide" then keep = false
                elseif r.action == "raise" then mult = mult * NR.RAISE
                elseif r.action == "lower" then mult = mult / NR.RAISE end
            end
        end
        if keep then
            if mult ~= 1 and tonumber(o.score) then o.score = o.score * mult end
            out[#out + 1] = o
        end
    end
    table.sort(out, function(a, b)
        local sa, sb = tonumber(a.score) or 0, tonumber(b.score) or 0
        if sa ~= sb then return sa > sb end
        return tostring(a.id) < tostring(b.id)
    end)
    return out
end

-- A rule in words: "Hide notices with "flight path" in combat".
function NR.Describe(r)
    local what = r.target == "suggestion" and L["suggestions"] or L["notices"]
    local text = (L["%s %s with \"%s\""]):format(L[NR.ACTION_LABELS[r.action]], what, r.words)
    if r.when and r.when ~= "always" then text = text .. " " .. L[NR.WHEN_LABELS[r.when]] end
    if r.maxLevel then text = text .. " " .. (L["up to level %d"]):format(r.maxLevel) end
    if r.minLevel then text = text .. " " .. (L["from level %d"]):format(r.minLevel) end
    if r.off then text = text .. " " .. L["(off)"] end
    return text
end

---------------------------------------------------------------------------
-- Saved rules and the game's state
---------------------------------------------------------------------------
function NR:Rules()
    if type(AetherGuideDB) ~= "table" then self.mem = self.mem or {}; return self.mem end
    local list = AetherGuideDB.noticeRuleList
    if type(list) ~= "table" then list = {}; AetherGuideDB.noticeRuleList = list end
    for i = #list, 1, -1 do
        local v = NR.Valid(list[i])
        if v then list[i] = v else table.remove(list, i) end
    end
    while #list > NR.MAX do table.remove(list, 1) end
    return list
end

function NR:Add(rule)
    local v = NR.Valid(rule)
    if not v then return false end
    local list = self:Rules()
    for _, r in ipairs(list) do
        if r.words == v.words and r.action == v.action and r.target == v.target and r.when == v.when then return false, "same" end
    end
    if #list >= NR.MAX then return false, "full" end
    list[#list + 1] = v
    return true, #list
end

function NR:Remove(n)
    local list = self:Rules()
    if not list[n] then return false end
    table.remove(list, n)
    return true
end

function NR:Toggle(n, on)
    local r = self:Rules()[n]
    if not r then return false end
    if on == nil then on = r.off and true or false end
    r.off = (not on) and true or nil
    return true
end

function NR:Clear()
    local list = self:Rules()
    for i = #list, 1, -1 do list[i] = nil end
end

function NR.State()
    local inInstance, kind = false, nil
    if IsInInstance then inInstance, kind = IsInInstance() end
    inInstance = E.Plain(inInstance)
    kind = E.Plain(kind)
    local grouped = (IsInGroup and E.Plain(IsInGroup())) or ((GetNumGroupMembers and (tonumber(E.Plain(GetNumGroupMembers())) or 0)) or 0) > 0
    return {
        combat = (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and E.Plain(UnitAffectingCombat("player"))) or false,
        instance = inInstance and (kind == "party" or kind == "raid") or false,
        group = grouped and true or false,
        resting = IsResting and E.Plain(IsResting()) or false,
        level = tonumber(E.Plain(UnitLevel and UnitLevel("player"))) or 1,
    }
end

---------------------------------------------------------------------------
-- Notices: hooked in front of E:Print (Personal.lua keeps the list)
---------------------------------------------------------------------------
NR.stats = { hidden = 0, highlighted = 0 }

local function LastNotice()
    local list = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.notices
    return type(list) == "table" and list[#list] or nil
end

do
    local print1 = E.Print
    function E:Print(text, ...)
        local rules = NR:Rules()
        if #rules == 0 or type(text) ~= "string" then return print1(self, text, ...) end
        local KC = E.KnowledgeCenter
        local plain = KC and KC.Plain(text) or text
        local ok, rule = pcall(NR.ForNotice, rules, plain, NR.State())
        if not ok or not rule then return print1(self, text, ...) end
        if rule.action == "hide" then
            NR.stats.hidden = NR.stats.hidden + 1
            local P = E.Personal
            if P and P.Note then
                pcall(P.Note, P, text)
                local n = LastNotice()
                if n and n.text == text then n.hidden = true end
            end
            return
        end
        -- highlight
        NR.stats.highlighted = NR.stats.highlighted + 1
        local before = LastNotice()
        local r = print1(self, NR.HIGHLIGHT_COLOR .. plain .. "|r", ...)
        local n = LastNotice()
        if n and n ~= before then n.text, n.highlight = text, true end
        if E.PlayWarningSound then pcall(E.PlayWarningSound) end
        return r
    end
end

-- Suggestions: the rules apply to E:Opportunities.
do
    local opps0 = E.Opportunities
    if type(opps0) == "function" then
        function E:Opportunities(ctx, ...)
            local list = opps0(self, ctx, ...)
            local rules = NR:Rules()
            if #rules == 0 then return list end
            local ok, out = pcall(NR.ApplyToSuggestions, rules, list, NR.State())
            return ok and out or list
        end
    end
end

---------------------------------------------------------------------------
-- The dashboard's Notices row and the activity center's page
---------------------------------------------------------------------------
-- Newest first: { { i, text, at, hidden, highlight } }, only some if filter.
function NR.Recent(filter, n)
    local list = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.notices or {}
    local out = {}
    for i = #list, 1, -1 do
        local e = list[i]
        if type(e) == "table" and (not filter or filter(e)) then
            out[#out + 1] = { i = i, text = e.text, at = e.at, hidden = e.hidden, highlight = e.highlight }
            if n and #out >= n then break end
        end
    end
    return out
end

-- The first words of a notice, for a rule made from it.
function NR.Gist(text, n)
    local words = {}
    local KC = E.KnowledgeCenter
    text = KC and KC.Plain(text) or tostring(text or "")
    text = text:gsub("^AetherGuide:%s*", "")
    for w in text:gmatch("[%a']+") do
        if #w > 2 then words[#words + 1] = w:lower() end
        if #words >= (n or 3) then break end
    end
    return table.concat(words, " ")
end

local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Head(text) return E:ThemeText("|cffffd966") .. text .. "|r" end
local function Dim(text) return "|cff99aabb" .. text .. "|r" end
local function Ago(at) return E.Ago and at and E.Ago(((time and time()) or os.time()) - at) or "" end

E.ActivityPages = E.ActivityPages or {}

E.ActivityPages.notices = function(_, rows, open)
    Row(rows, L["‹ Knowledge Center"], function() open("knowledge") end)
    Row(rows, Head(L["Your rules"]), nil, L["Rules decide which notices show in chat, which stand out, and which suggestions come first."])
    local rules = NR:Rules()
    if #rules == 0 then Row(rows, "  " .. L["No rules yet. Click a notice below to make one, or type /ag rules add."]) end
    for i, r in ipairs(rules) do
        local n = i
        Row(rows, ("  %d. %s"):format(i, NR.Describe(r)), function() open("noticerule:" .. n) end)
    end
    Row(rows, Head(L["What AetherGuide said lately"]), nil, L["Click one to make a rule from it."])
    local list = NR.Recent(nil, 50)
    if #list == 0 then Row(rows, "  " .. L["No notices yet."]) end
    for _, e in ipairs(list) do
        local i = e.i
        local mark = e.hidden and Dim(L["hidden"] .. " ") or (e.highlight and (NR.HIGHLIGHT_COLOR .. "* |r") or "")
        Row(rows, "  " .. mark .. Dim(Ago(e.at)) .. " " .. tostring(e.text), function() open("notice:" .. i) end, tostring(e.text))
    end
    if #list > 0 then
        Row(rows, L["Clear the notices"], function()
            local all = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.notices
            if type(all) == "table" then for k = #all, 1, -1 do all[k] = nil end end
            open("notices")
        end)
    end
end

E.ActivityPages.notice = function(page, rows, open)
    local i = tonumber(tostring(page or ""):match("^notice:(%d+)"))
    local list = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.notices or {}
    local e = i and list[i]
    Row(rows, L["‹ Notices and rules"], function() open("notices") end)
    if type(e) ~= "table" then Row(rows, L["That notice is gone."]); return end
    Row(rows, tostring(e.text), nil, tostring(e.text))
    local gist = NR.Gist(e.text)
    if gist == "" then return end
    for _, v in ipairs({ { "hide", "always" }, { "hide", "combat" }, { "hide", "instance" }, { "highlight", "always" } }) do
        local action, when = v[1], v[2]
        local rule = { action = action, words = gist, when = when }
        Row(rows, "> " .. NR.Describe(NR.Valid(rule)), function()
            local ok, why = NR:Add(rule)
            if ok then E:Print(L["Rule added."]) elseif why == "full" then E:Print((L["You have %d rules, the most there can be. Remove one first."]):format(NR.MAX))
            else E:Print(L["You already have that rule."]) end
            open("notices")
        end)
    end
    Row(rows, Dim((L["Other words: /ag rules add hide %s"]):format(gist)))
end

E.ActivityPages.noticerule = function(page, rows, open)
    local n = tonumber(tostring(page or ""):match("^noticerule:(%d+)"))
    local r = n and NR:Rules()[n]
    Row(rows, L["‹ Notices and rules"], function() open("notices") end)
    if not r then Row(rows, L["That rule is gone."]); return end
    Row(rows, Head(NR.Describe(r)))
    Row(rows, r.off and L["Turn it on"] or L["Turn it off"], function() NR:Toggle(n); open("noticerule:" .. n) end)
    Row(rows, L["Remove it"], function() NR:Remove(n); open("notices") end)
    Row(rows, Dim((L["Hidden this session: %d. Highlighted: %d."]):format(NR.stats.hidden, NR.stats.highlighted)))
end

-- On the dashboard's home: the latest highlighted notices (or the latest
-- ones), a click opens the list.
do
    local D = E.Dashboard
    if D and D.AddHomeSection then
        D:AddHomeSection({ id = "notices", order = 82, head = L["Notices"],
            items = function()
                local list = NR.Recent(function(e) return e.highlight end, 3)
                if #list == 0 then list = NR.Recent(function(e) return not e.hidden end, 2) end
                local out = {}
                local KC = E.KnowledgeCenter
                for _, e in ipairs(list) do
                    local text = KC and KC.Plain(e.text) or tostring(e.text)
                    local i = e.i
                    out[#out + 1] = { text = text, icon = "Interface\\Icons\\INV_Letter_15",
                        tip = function() return L["Notices"], { text, Ago(e.at), L["Click for every notice and your rules."] } end,
                        click = function() if KC then KC:OpenPage("notice:" .. i) end end,
                        rightClick = function() if KC then KC:OpenPage("notices") end end }
                end
                return out
            end })
    end
end

---------------------------------------------------------------------------
-- /ag rules
---------------------------------------------------------------------------
local WHY = {
    action = "Start with hide, highlight, raise or lower: /ag rules add hide flight path",
    words = "Say which words the notice or suggestion has: /ag rules add highlight rare",
    when = "After when: combat, instance, group, resting, level<20 or level>40.",
}

E:RegisterSlash("rules", function(rest)
    local word, more = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    local n = tonumber(more)
    if word == "add" then
        local rule, why = NR.Parse(more)
        if not rule then E:Print(L[WHY[why] or WHY.action]); return end
        local ok, res = NR:Add(rule)
        if ok then E:Print((L["Rule %d: %s."]):format(res, NR.Describe(rule)))
        elseif res == "full" then E:Print((L["You have %d rules, the most there can be. Remove one first."]):format(NR.MAX))
        else E:Print(L["You already have that rule."]) end
        return
    elseif (word == "remove" or word == "delete") and n then
        E:Print(NR:Remove(n) and L["Rule removed."] or L["No rule with that number."])
        return
    elseif (word == "off" or word == "on") and n then
        E:Print(NR:Toggle(n, word == "on") and (word == "on" and L["Rule on."] or L["Rule off."]) or L["No rule with that number."])
        return
    elseif word == "clear" then
        NR:Clear()
        E:Print(L["Every rule removed."])
        return
    elseif word == "test" and more ~= "" then
        local rule = NR.ForNotice(NR:Rules(), more, NR.State())
        E:Print(rule and ((L["Right now: %s."]):format(NR.Describe(rule))) or L["No rule touches that right now."])
        return
    end
    local KC = E.KnowledgeCenter
    if KC and KC:OpenPage("notices") then return end
    local rules = NR:Rules()
    if #rules == 0 then E:Print(L["No rules yet. /ag rules add hide flight path"]); return end
    for i, r in ipairs(rules) do E:Print(("%d. %s"):format(i, NR.Describe(r))) end
end, L["rules for notices and suggestions: /ag rules add hide||highlight||raise||lower <words> [when combat||instance||group||resting||level<N>]"])
