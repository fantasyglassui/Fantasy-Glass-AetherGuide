-- AetherGuide/RecFeedback.lua
-- 7.0 phase 10, #7096: your say in the suggestions.
--
-- Every suggestion (E:Opportunities, Ascension.lua) can be dismissed, rated
-- or pushed up or down, alone or with every suggestion of its kind. The
-- ranking reads E.Ascension.feedback (-1..1 per id or "kind:<kind>") and
-- E.Ascension.dismissed (id -> when); this file keeps both in
-- AetherGuideCharDB.recFeedback, capped (oldest dropped), with a way to
-- clear them. Nothing is recorded unless you click or type it.
--   The activity center's Suggestions page lists them, a click opens one
--   with Do it, Good / Not for me, More / fewer like this and Dismiss.
--   /ag suggestions            the page
--   /ag suggestions clear      forget every rating and dismissal
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local RF = {}
E.RecFeedback = RF

RF.CAP = 200          -- ratings kept, and dismissals kept (each)
RF.STEP = 0.5         -- one "more like this" / "fewer like this"
RF.SHOW = 20          -- suggestions on the page

local Asc = E.Ascension or {}
E.Ascension = Asc

local function Now() return (time and time()) or os.time() end
local function Clamp(x) x = tonumber(x) or 0; if x < -1 then return -1 elseif x > 1 then return 1 end; return x end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
-- db = { scores = { key = -1..1 }, at = { key = time }, dismissed = { id = time } }
function RF.Fresh() return { scores = {}, at = {}, dismissed = {} } end

function RF.Valid(db)
    if type(db) ~= "table" then return RF.Fresh() end
    if type(db.scores) ~= "table" then db.scores = {} end
    if type(db.at) ~= "table" then db.at = {} end
    if type(db.dismissed) ~= "table" then db.dismissed = {} end
    for k, v in pairs(db.scores) do
        if type(k) ~= "string" or type(v) ~= "number" or v ~= v then db.scores[k] = nil else db.scores[k] = Clamp(v) end
    end
    for k, v in pairs(db.dismissed) do
        if type(k) ~= "string" then db.dismissed[k] = nil elseif type(v) ~= "number" then db.dismissed[k] = 0 end
    end
    return db
end

local function Count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end

-- Drop the oldest entries past cap: when(key) gives each key's time. Pure.
function RF.Cap(map, cap, when)
    local n = Count(map)
    if n <= cap then return 0 end
    local keys = {}
    for k in pairs(map) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b)
        local ta, tb = tonumber(when(a)) or 0, tonumber(when(b)) or 0
        if ta ~= tb then return ta < tb end
        return tostring(a) < tostring(b)
    end)
    local removed = 0
    for i = 1, n - cap do map[keys[i]] = nil; removed = removed + 1 end
    return removed
end

function RF:DB()
    if type(AetherGuideCharDB) ~= "table" then
        self.mem = self.mem or RF.Fresh()
        return self.mem
    end
    AetherGuideCharDB.recFeedback = RF.Valid(AetherGuideCharDB.recFeedback)
    return AetherGuideCharDB.recFeedback
end

-- The ranking reads the saved tables directly.
function RF:Bind()
    local db = self:DB()
    Asc.feedback = db.scores
    Asc.dismissed = db.dismissed
    return db
end

local function Trim(db)
    RF.Cap(db.scores, RF.CAP, function(k) return db.at[k] end)
    for k in pairs(db.at) do if db.scores[k] == nil then db.at[k] = nil end end
    RF.Cap(db.dismissed, RF.CAP, function(k) return db.dismissed[k] end)
end

---------------------------------------------------------------------------
-- What you can say
---------------------------------------------------------------------------
-- The key for an opportunity, or for its whole kind.
function RF.Key(o, wholeKind)
    if type(o) ~= "table" then return type(o) == "string" and o or nil end
    if wholeKind then return o.kind and ("kind:" .. tostring(o.kind)) or nil end
    return o.id and tostring(o.id) or nil
end

-- Add delta (-1..1) to a key's score. The new score.
function RF:Nudge(key, delta)
    if type(key) ~= "string" then return nil end
    local db = self:Bind()
    local v = Clamp((db.scores[key] or 0) + (tonumber(delta) or 0))
    if math.abs(v) < 0.01 then db.scores[key], db.at[key] = nil, nil
    else db.scores[key], db.at[key] = v, Now() end
    Trim(db)
    return db.scores[key] or 0
end

-- A rating: 1 (not for me) .. 5 (great), 3 is neutral.
function RF.RatingScore(stars)
    stars = math.floor(tonumber(stars) or 3)
    if stars < 1 then stars = 1 elseif stars > 5 then stars = 5 end
    return (stars - 3) / 2
end

function RF:Rate(o, stars)
    local key = RF.Key(o)
    if not key then return nil end
    local db = self:Bind()
    local v = RF.RatingScore(stars)
    if v == 0 then db.scores[key], db.at[key] = nil, nil
    else db.scores[key], db.at[key] = v, Now() end
    Trim(db)
    return v
end

function RF:More(o, wholeKind) return self:Nudge(RF.Key(o, wholeKind), RF.STEP) end
function RF:Fewer(o, wholeKind) return self:Nudge(RF.Key(o, wholeKind), -RF.STEP) end

function RF:Dismiss(o)
    local key = RF.Key(o)
    if not key then return false end
    local db = self:Bind()
    db.dismissed[key] = Now()
    Trim(db)
    return true
end

function RF:Restore(id)
    local db = self:Bind()
    if id then db.dismissed[id] = nil; return end
    for k in pairs(db.dismissed) do db.dismissed[k] = nil end
end

function RF:Clear()
    local db = self:Bind()
    for k in pairs(db.scores) do db.scores[k] = nil end
    for k in pairs(db.at) do db.at[k] = nil end
    for k in pairs(db.dismissed) do db.dismissed[k] = nil end
end

function RF:Counts()
    local db = self:Bind()
    return Count(db.scores), Count(db.dismissed)
end

-- What you said about one: "Rated good", "More of this kind"... or nil.
function RF:Said(o)
    local db = self:Bind()
    local parts = {}
    local own = db.scores[RF.Key(o) or ""]
    if own then parts[#parts + 1] = own > 0 and L["you liked this"] or L["you marked this not for you"] end
    local kind = db.scores[RF.Key(o, true) or ""]
    if kind then parts[#parts + 1] = kind > 0 and L["more of this kind"] or L["fewer of this kind"] end
    if #parts == 0 then return nil end
    return table.concat(parts, ", ")
end

-- API for other features (the Adventure Director, the side panel...).
function E:DismissOpportunity(o) return RF:Dismiss(o) end
function E:RateOpportunity(o, stars) return RF:Rate(o, stars) end
function E:PrioritizeOpportunity(o, up, wholeKind)
    if up then return RF:More(o, wholeKind) end
    return RF:Fewer(o, wholeKind)
end

E:RegisterCallback("ENGINE_READY", function() RF:Bind() end)

---------------------------------------------------------------------------
-- The Suggestions page (activity center)
---------------------------------------------------------------------------
RF.shown = {}   -- the last list, by number (this session only)

local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Head(text) return E:ThemeText("|cffffd966") .. text .. "|r" end
local function Dim(text) return "|cff99aabb" .. text .. "|r" end

function RF.Context()
    local level = tonumber(E.Plain(UnitLevel and UnitLevel("player"))) or 1
    local map, x, y
    if C_Map and C_Map.GetBestMapForUnit then
        map = E.Plain(C_Map.GetBestMapForUnit("player"))
    end
    local G = E.Goals
    return { level = level, map = map, x = x, y = y, goals = G and G.List and G:List() or nil, limit = RF.SHOW }
end

-- One suggestion's line: title, minutes and whether it's an estimate.
function RF.Line(o)
    local parts = { tostring(o.title) }
    if tonumber(o.minutes) then parts[#parts + 1] = Dim((L["about %d min"]):format(math.floor(o.minutes + 0.5))) end
    if o.verified == false then parts[#parts + 1] = Dim(L["estimate"]) end
    return table.concat(parts, "  ")
end

E.ActivityPages = E.ActivityPages or {}

E.ActivityPages.suggestions = function(_, rows, open)
    RF:Bind()
    Row(rows, L["‹ Knowledge Center"], function() open("knowledge") end)
    local ok, list = pcall(E.Opportunities, E, RF.Context())
    list = ok and list or {}
    RF.shown = list
    Row(rows, Head(L["Suggestions for you"]), nil, L["Click one to do it, rate it or dismiss it. Your answers change what comes first."])
    if #list == 0 then
        Row(rows, L["No suggestions right now. They come from your guides, goals and the other parts of AetherGuide as they're loaded."])
    end
    for i, o in ipairs(list) do
        local n = i
        Row(rows, ("%d. %s"):format(i, RF.Line(o)), function() open("suggestion:" .. n) end, o.why)
    end
    local rated, dismissed = RF:Counts()
    if dismissed > 0 then
        Row(rows, (L["Bring back the %d you dismissed"]):format(dismissed), function() RF:Restore(); open("suggestions") end)
    end
    if rated + dismissed > 0 then
        Row(rows, L["Forget all my ratings and dismissals"], function() RF:Clear(); open("suggestions") end)
    end
end

E.ActivityPages.suggestion = function(page, rows, open)
    local n = tonumber(tostring(page or ""):match("^suggestion:(%d+)"))
    local o = n and RF.shown[n]
    Row(rows, L["‹ Suggestions"], function() open("suggestions") end)
    if not o then Row(rows, L["That suggestion is gone. Open the list again."]); return end
    Row(rows, Head(tostring(o.title)))
    if o.why then Row(rows, "  " .. tostring(o.why), nil, tostring(o.why)) end
    if tonumber(o.minutes) then Row(rows, "  " .. (L["Takes about %d min."]):format(math.floor(o.minutes + 0.5))) end
    if o.verified == false then Row(rows, "  " .. L["This is an estimate, not checked data."]) end
    local said = RF:Said(o)
    if said then Row(rows, "  " .. Dim((L["You said: %s."]):format(said))) end
    local page0 = page
    if o.command then
        Row(rows, "> " .. (L["Do it: %s"]):format(o.command), function()
            local KC = E.KnowledgeCenter
            if KC then KC.RunCommand(o.command) end
        end)
    end
    Row(rows, L["Good suggestion"], function() RF:Rate(o, 5); E:Print(L["Noted: more like this."]); open(page0) end)
    Row(rows, L["Not for me"], function() RF:Rate(o, 1); E:Print(L["Noted: it goes lower in the list."]); open(page0) end)
    if o.kind then
        local kind = tostring(o.kind)
        Row(rows, (L["More suggestions like this (%s)"]):format(kind), function() RF:More(o, true); open(page0) end)
        Row(rows, (L["Fewer suggestions like this (%s)"]):format(kind), function() RF:Fewer(o, true); open(page0) end)
    end
    Row(rows, L["Dismiss it"], function() RF:Dismiss(o); E:Print(L["Dismissed. Bring it back from the Suggestions page."]); open("suggestions") end)
end

E:RegisterSlash("suggestions", function(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    if word == "clear" then
        RF:Clear()
        E:Print(L["Your ratings and dismissals are cleared."])
        return
    end
    local KC = E.KnowledgeCenter
    if KC and KC:OpenPage("suggestions") then return end
    local ok, list = pcall(E.Opportunities, E, RF.Context())
    if not ok or #list == 0 then E:Print(L["No suggestions right now."]); return end
    for i = 1, math.min(5, #list) do E:Print(("%d. %s"):format(i, KC and KC.Plain(RF.Line(list[i])) or tostring(list[i].title))) end
end, L["what to do next, ranked; rate or dismiss them to change the order (/ag suggestions clear)"])
