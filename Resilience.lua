-- AetherGuide/Resilience.lua (9.0, client compatibility and resilience)
--
--   Turned off      a dashboard home row for the features AetherGuide turned
--                   off after repeated errors (Foundation.lua's isolation);
--                   a click turns one back on (9124)
--   Saved upgrade   what an upgrade of the saved data would change, worked
--                   out on a copy first; the real upgrade only runs when the
--                   copy upgraded cleanly and the data isn't from a newer
--                   AetherGuide (/ag savedata preview, 9126)
--   Client shapes   which parts of the game's interface this client has, as
--                   kinds only (no values), to copy for offline tests
--                   (/ag features api, tests/compat_fixture.lua, 9128)
--   Bug report      what a bug report sends, field by field, and what is
--                   taken out before it leaves: your character's name, realm
--                   and guild (/ag bug preview, 9129)
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local R = {}
E.Resilience = R

---------------------------------------------------------------------------
-- 9124: features turned off after errors, on the dashboard's home
---------------------------------------------------------------------------
-- { { owner, error } } of features off after repeated errors (not the ones
-- you turned off, nor those this client can't run), sorted.
function R.FailedFeatures()
    local out = {}
    for owner, d in pairs(E.disabledFeatures or {}) do
        if type(d) == "table" and not (d.chosen or d.capability or d.startup) then
            out[#out + 1] = { owner = tostring(owner), error = d.error }
        end
    end
    table.sort(out, function(a, b) return a.owner < b.owner end)
    return out
end

function R.HomeItems()
    local out = {}
    for _, f in ipairs(R.FailedFeatures()) do
        out[#out + 1] = {
            text = f.owner, icon = "Interface\\Icons\\INV_Misc_Gear_01",
            tip = function()
                return f.owner, { L["Turned off after repeated errors. The rest of AetherGuide keeps working."],
                    f.error and tostring(f.error):sub(1, 120) or nil, L["Click to turn it back on."] }
            end,
            click = function()
                if E:EnableFeature(f.owner) ~= false then E:Print((L["%s is back on."]):format(f.owner)) end
            end,
        }
    end
    return out
end

if E.Dashboard and E.Dashboard.AddHomeSection then
    E.Dashboard:AddHomeSection({ id = "turnedOff", order = 5, head = L["Turned off after errors"], items = R.HomeItems })
end

---------------------------------------------------------------------------
-- 9126: saved data upgrades, tried on a copy first
---------------------------------------------------------------------------
-- Each upgrade: { id, run = function(db, charDB) } changing the tables it is given.
R.UPGRADES = {
    { id = "look", run = function(db) if E.MigrateLook then E.MigrateLook(db) end end },
    { id = "settings", run = function(db, cdb) if E.MigrateMergedSettings then E:MigrateMergedSettings(db, cdb) end end },
    { id = "progress", run = function(_, cdb) E:MigrateDevelopmentState(cdb) end },
}
R.MAX_CHANGES = 200

local function Copy(t, seen)
    if type(t) ~= "table" then return t end
    seen = seen or {}
    if seen[t] then return seen[t] end
    local out = {}
    seen[t] = out
    for k, v in pairs(t) do out[Copy(k, seen)] = Copy(v, seen) end
    return out
end
R.Copy = Copy

local function KeyText(k) return type(k) == "string" and k or ("[" .. tostring(k) .. "]") end

-- What differs between a and b, as { { path, kind = added|changed|removed } }.
function R.Diff(a, b, path, out)
    out = out or {}
    for k, v in pairs(b) do
        if #out >= R.MAX_CHANGES then return out end
        local p = path and (path .. "." .. KeyText(k)) or KeyText(k)
        local old = a[k]
        if old == nil then out[#out + 1] = { path = p, kind = "added" }
        elseif type(old) == "table" and type(v) == "table" then R.Diff(old, v, p, out)
        elseif old ~= v then out[#out + 1] = { path = p, kind = "changed" } end
    end
    for k in pairs(a) do
        if #out >= R.MAX_CHANGES then return out end
        if b[k] == nil then out[#out + 1] = { path = path and (path .. "." .. KeyText(k)) or KeyText(k), kind = "removed" } end
    end
    return out
end

-- The upgrade, tried on copies of db and cdb (the real tables aren't touched):
-- { supported, error, account = changes, character = changes }.
function R.PreviewUpgrade(db, cdb)
    db = type(db) == "table" and db or {}
    cdb = type(cdb) == "table" and cdb or {}
    local result = { supported = true, account = {}, character = {} }
    if (E.FoundationSaves and E.FoundationSaves:Inspect(db,cdb,AetherGuideCalibrationDB))
        or (tonumber(cdb.developmentSaveSchema) or 0) > (E.SAVE_SCHEMA_VERSION or 0)
        or (tonumber(db.developmentSaveSchema) or 0) > (E.SAVE_SCHEMA_VERSION or 0) then
        result.supported = false
        return result
    end
    local a, c = Copy(db), Copy(cdb)
    for _, u in ipairs(R.UPGRADES) do
        local ok, err = pcall(u.run, a, c)
        if not ok then result.error = u.id .. ": " .. tostring(err); return result end
    end
    table.sort(R.Diff(db, a, nil, result.account), function(x, y) return x.path < y.path end)
    table.sort(R.Diff(cdb, c, nil, result.character), function(x, y) return x.path < y.path end)
    return result
end

-- The character's progress upgrade (Core.lua at login): only when the copy
-- upgraded cleanly and the data is a version this AetherGuide knows.
-- Returns true when it ran.
function R.UpgradeProgress()
    local cdb = AetherGuideCharDB
    if type(cdb) ~= "table" then return false end
    local preview = R.PreviewUpgrade(AetherGuideDB, cdb)
    R.lastPreview = preview
    if not preview.supported or preview.error then return false end
    E:MigrateDevelopmentState(cdb)
    return true
end

function R.PreviewLines()
    local p = R.PreviewUpgrade(AetherGuideDB, AetherGuideCharDB)
    local out = {}
    if not p.supported then
        out[#out + 1] = L["Your saved data is from a newer AetherGuide, so it isn't upgraded. Update the add-on."]
        return out
    end
    if p.error then
        out[#out + 1] = (L["The upgrade failed on a copy, so your saved data is left as it is: %s"]):format(p.error)
        return out
    end
    if #p.account + #p.character == 0 then
        out[#out + 1] = L["Your saved data is up to date: an upgrade would change nothing."]
        return out
    end
    local words = { added = L["added"], changed = L["changed"], removed = L["removed"] }
    for _, part in ipairs({ { L["Account"], p.account }, { L["This character"], p.character } }) do
        for i, c in ipairs(part[2]) do
            if i > 20 then out[#out + 1] = (L["... and %d more."]):format(#part[2] - 20); break end
            out[#out + 1] = ("%s: %s (%s)"):format(part[1], c.path, words[c.kind] or c.kind)
        end
    end
    return out
end

---------------------------------------------------------------------------
-- 9128: the shape of this client's interface, for offline tests
---------------------------------------------------------------------------
-- What is looked at: tables (each function in them is listed by name) and
-- single functions. Nothing is called except the events check.
R.API_TABLES = { "C_AddOns", "C_ClassTalents", "C_EventUtils", "C_GossipInfo", "C_Item", "C_Map", "C_NamePlate",
    "C_QuestLog", "C_Spell", "C_SuperTrack", "C_Timer", "C_Traits", "C_VoiceChat", "C_TooltipInfo", "C_AuctionHouse",
    "TooltipDataProcessor" }
R.API_FUNCTIONS = { "issecretvalue", "hooksecurefunc", "InCombatLockdown", "GetTalentInfo", "GetNumTalentTabs",
    "GetNumTalents", "CombatLogGetCurrentEventInfo", "debugprofilestop", "UnitName", "UnitLevel", "UnitClass",
    "UnitRace", "UnitFactionGroup", "GetBuildInfo", "GetAddOnMetadata", "UpdateAddOnMemoryUsage", "GetAddOnMemoryUsage",
    "GetNumAuctionItems" }
R.EVENTS = { "COMBAT_LOG_EVENT_UNFILTERED", "TRAIT_NODE_CHANGED", "TRAIT_CONFIG_UPDATED", "CHARACTER_POINTS_CHANGED",
    "PLAYER_TALENT_UPDATE", "QUEST_LOG_UPDATE", "NAME_PLATE_UNIT_ADDED", "ADDON_ACTION_BLOCKED" }

-- { tables = { name = { fn = true } | false }, functions = { name = bool },
--   events = { name = "open" | "closed" | "missing" }, capabilities = { name = bool } }
function R.CompatShape(env)
    env = env or _G
    local shape = { tables = {}, functions = {}, events = {}, capabilities = {} }
    for _, name in ipairs(R.API_TABLES) do
        local t = env[name]
        if type(t) == "table" then
            local fns = {}
            for k, v in pairs(t) do if type(k) == "string" and type(v) == "function" then fns[k] = true end end
            shape.tables[name] = fns
        else
            shape.tables[name] = false
        end
    end
    for _, name in ipairs(R.API_FUNCTIONS) do shape.functions[name] = type(env[name]) == "function" end
    local valid = env.C_EventUtils and env.C_EventUtils.IsEventValid
    for _, ev in ipairs(R.EVENTS) do
        local state = "open"
        if E.EventClosed(ev) then state = "closed"
        elseif valid then
            local ok, v = pcall(valid, ev)
            if ok and E.Plain(v) == false then state = "missing" end
        end
        shape.events[ev] = state
    end
    for _, c in ipairs(E:Capabilities()) do shape.capabilities[c.name] = c.has end
    return shape
end

local function SortedKeys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys)
    return keys
end

-- The shape as a Lua file for tests/fixtures/ (sorted, so two records of
-- the same client are the same text).
function R.CompatText(shape)
    shape = shape or R.CompatShape()
    local lines = { "-- AetherGuide client shape (/ag features api). Kinds only: no names, places or values.",
        ("return { build = %q,"):format(tostring(E.Plain(GetBuildInfo and select(4, GetBuildInfo())) or "?")) }
    lines[#lines + 1] = "  tables = {"
    for _, name in ipairs(SortedKeys(shape.tables)) do
        local fns = shape.tables[name]
        if fns then
            local parts = {}
            for _, fn in ipairs(SortedKeys(fns)) do parts[#parts + 1] = ("%s = true"):format(fn) end
            lines[#lines + 1] = ("    %s = { %s },"):format(name, table.concat(parts, ", "))
        else
            lines[#lines + 1] = ("    %s = false,"):format(name)
        end
    end
    lines[#lines + 1] = "  },"
    for _, part in ipairs({ "functions", "events", "capabilities" }) do
        local parts = {}
        for _, k in ipairs(SortedKeys(shape[part])) do
            local v = shape[part][k]
            parts[#parts + 1] = type(v) == "string" and ("%s = %q"):format(k, v) or ("%s = %s"):format(k, tostring(v))
        end
        lines[#lines + 1] = ("  %s = { %s },"):format(part, table.concat(parts, ", "))
    end
    lines[#lines + 1] = "}"
    return table.concat(lines, "\n")
end

---------------------------------------------------------------------------
-- 9129: what a bug report sends
---------------------------------------------------------------------------
-- The report's lines by what they start with: what each field holds.
R.REPORT_FIELDS = {
    { prefix = "AetherGuide bug report", label = L["Where to send it"] },
    { prefix = "AetherGuide ", label = L["Versions of AetherGuide, the content and Fantasy Glass UI"] },
    { prefix = "Game ", label = L["The game's version and build"] },
    { prefix = "Character:", label = L["Your level, race, class and faction"] },
    { prefix = "Where:", label = L["The zone, map number and your position on it"] },
    { prefix = "Guide:", label = L["The guide and step you're on"] },
    { prefix = "Step:", label = L["The step's action, quest and place"] },
    { prefix = "Note:", label = L["The step's note"] },
    { prefix = "Quest state:", label = L["Whether the step's quest is in your log or done"] },
    { prefix = "Tracker hidden by:", label = L["Add-ons that hid the tracker"] },
    { prefix = "AetherGuide memory", label = L["How much memory AetherGuide uses"] },
    { prefix = "Largest saved data:", label = L["The largest parts of AetherGuide's saved data"] },
    { prefix = "Module ", label = L["Parts of AetherGuide that failed to load, and why"] },
    { prefix = "Modules:", label = L["How many parts of AetherGuide loaded"] },
    { prefix = "Blocked by the game:", label = L["What the game blocked AetherGuide from doing"] },
}

-- What is taken out of every report: { what, value } for this character.
function R.Private()
    local out = {}
    local P = E.Plain
    local name = P(UnitName and UnitName("player"))
    if type(name) == "string" and #name > 1 then out[#out + 1] = { L["your character's name"], name, "<you>" } end
    local realm = P(GetRealmName and GetRealmName())
    if type(realm) == "string" and #realm > 1 then out[#out + 1] = { L["your realm"], realm, "<realm>" } end
    local guild = P(GetGuildInfo and GetGuildInfo("player"))
    if type(guild) == "string" and #guild > 1 then out[#out + 1] = { L["your guild"], guild, "<guild>" } end
    return out
end

local function Escape(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end

-- text with the private values replaced, and how many were.
function R.Redact(text)
    local n = 0
    text = tostring(text or "")
    for _, p in ipairs(R.Private()) do
        local c
        -- Whole words only: a name inside a longer word is left alone.
        text, c = text:gsub("%f[%w]" .. Escape(p[2]) .. "%f[%W]", p[3])
        n = n + c
    end
    return text, n
end

-- The report goes out without them.
local build = E.BuildBugReport
if build then
    function E:BuildBugReport(...)
        return (R.Redact(build(self, ...)))
    end
end

-- Each line of the report with the field it belongs to:
-- { { label, line } } plus the private values taken out.
function R.ReportFields(text)
    local rows, current = {}, nil
    local raw = build and build(E) or ""
    text = text or raw
    for line in tostring(text):gmatch("[^\n]+") do
        local field
        for _, f in ipairs(R.REPORT_FIELDS) do
            if line:sub(1, #f.prefix) == f.prefix then field = f.label; break end
        end
        current = field or current or L["Other details"]
        rows[#rows + 1] = { label = current, line = (R.Redact(line)) }
    end
    return rows
end

function R.PreviewText()
    local out = { L["A bug report holds only what's below. Nothing leaves your computer until you copy and send it."], "" }
    local last
    for _, r in ipairs(R.ReportFields()) do
        if r.label ~= last then out[#out + 1] = "== " .. r.label; last = r.label end
        out[#out + 1] = "   " .. r.line
    end
    out[#out + 1] = ""
    local private = R.Private()
    if #private > 0 then
        local names = {}
        for _, p in ipairs(private) do names[#names + 1] = p[1] end
        out[#out + 1] = (L["Taken out before it's shown: %s."]):format(table.concat(names, ", "))
    end
    return table.concat(out, "\n")
end
