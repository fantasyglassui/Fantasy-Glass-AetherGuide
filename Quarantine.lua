-- AetherGuide/Quarantine.lua
-- Damaged data repair (5.0 #138). At load, the lists AetherGuide keeps in
-- saved data (progress, favorites, goals, reminders, notices, checkpoints,
-- close calls, farm sessions, fishing, profession prices...) are checked
-- against what they should hold. An entry of the wrong kind isn't deleted
-- and doesn't break anything: it's set aside in AetherGuideDB.quarantine,
-- with the time, and one chat line says what was set aside. Everything else
-- stays as it is.
--
--   /ag repair            checks again, and lists what's set aside
--   /ag repair restore    puts what was set aside back where it was
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local Q = {}
E.Quarantine = Q
Q.MAX = 200 -- records kept; the oldest go first

-- What each sub-table holds. list: entries 1..n of type `entry`; map: keys of
-- type `key` (when given) with values of type `entry`.
Q.SCHEMA = {
    account = {
        favoriteGuides = { kind = "map", key = "string", entry = "boolean" },
        fishing = { kind = "map", key = "string", entry = "table" },
        profPrices = { kind = "map", entry = "table" },
        characters = { kind = "map", key = "string", entry = "table" },
        guidance = { kind = "map", key = "string", entry = "table" },
        myPins = { kind = "map", entry = "table" },
        caveImports = { kind = "map", key = "string", entry = "table" },
    },
    character = {
        guideProgress = { kind = "map", key = "string", entry = "number" },
        skippedSteps = { kind = "map", entry = "table" },
        finishedGuides = { kind = "list", entry = "table" },
        goals = { kind = "list", entry = "table" },
        mySteps = { kind = "list", entry = "table" },
        reminders = { kind = "list", entry = "table" },
        notices = { kind = "list", entry = "table" },
        checkpoints = { kind = "list", entry = "table" },
        closeCalls = { kind = "list", entry = "table" },
        farmSessions = { kind = "list", entry = "table" },
        collectGoals = { kind = "list", entry = "string" },
        gearJournalLog = { kind = "list", entry = "table" },
    },
}

local function Sorted(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys)
    return keys
end

local function BadEntry(rule, k, v)
    if rule.kind == "list" then return type(k) ~= "number" or type(v) ~= rule.entry end
    return (rule.key and type(k) ~= rule.key) or type(v) ~= rule.entry
end

-- Check one saved table (db) against a schema part; wrong entries go into
-- out (records). where: "account" or "character"; who: the character key.
-- Pure apart from the tables given.
function Q.CheckTable(db, part, where, who, now, out)
    out = out or {}
    if type(db) ~= "table" then return out end
    for _, sub in ipairs(Sorted(part)) do
        local rule, t = part[sub], db[sub]
        if t ~= nil and type(t) ~= "table" then
            out[#out + 1] = { at = now, where = where, who = who, sub = sub, whole = true, value = t }
            db[sub] = nil
        elseif t ~= nil then
            if rule.kind == "list" then
                local keep, n = {}, 0
                for k in pairs(t) do if type(k) == "number" and k >= 1 and k == math.floor(k) then n = math.max(n, k) end end
                for k, v in pairs(t) do
                    if BadEntry(rule, k, v) then
                        out[#out + 1] = { at = now, where = where, who = who, sub = sub, key = k, value = v }
                    end
                end
                for i = 1, n do
                    local v = t[i]
                    if v ~= nil and type(v) == rule.entry then keep[#keep + 1] = v end
                end
                local changed = false
                for k in pairs(t) do if keep[k] ~= t[k] then changed = true end end
                if changed then
                    for k in pairs(t) do t[k] = nil end
                    for i, v in ipairs(keep) do t[i] = v end
                end
            else
                local bad = {}
                for k, v in pairs(t) do if BadEntry(rule, k, v) then bad[#bad + 1] = k end end
                for _, k in ipairs(bad) do
                    out[#out + 1] = { at = now, where = where, who = who, sub = sub, key = k, value = t[k] }
                    t[k] = nil
                end
            end
        end
    end
    return out
end

-- The kind of value under each saved key (SavedShapes.lua, 6.0 final #37):
-- a value of a kind that key never holds (text where a list belongs, a list
-- where a number belongs) is set aside whole; inside a record, a field of the
-- wrong kind is set aside on its own. Pure apart from the tables given.
local function Allowed(kinds, v)
    return kinds == nil or (" " .. kinds .. " "):find(" " .. type(v) .. " ", 1, true) ~= nil
end
function Q.CheckShapes(db, shapes, where, who, now, out)
    out = out or {}
    if type(db) ~= "table" or type(shapes) ~= "table" then return out end
    for _, key in ipairs(Sorted(shapes)) do
        local shape, v = shapes[key], db[key]
        if v ~= nil and type(shape) == "table" then
            if not Allowed(shape.kinds, v) then
                out[#out + 1] = { at = now, where = where, who = who, sub = key, whole = true, value = v }
                db[key] = nil
            elseif type(v) == "table" and type(shape.fields) == "table" then
                for _, f in ipairs(Sorted(shape.fields)) do
                    local fv = v[f]
                    if fv ~= nil and not Allowed(shape.fields[f], fv) then
                        out[#out + 1] = { at = now, where = where, who = who, sub = key, key = f, value = fv }
                        v[f] = nil
                    end
                end
            end
        end
    end
    return out
end

-- Check both saved tables; what's set aside is added to db.quarantine.
-- Returns the new records. Pure apart from the tables given.
function Q.Check(db, cdb, who, now, schema)
    schema = schema or Q.SCHEMA
    local shapes = (schema == Q.SCHEMA) and E.SavedShapes or schema.shapes
    local found = {}
    if type(shapes) == "table" then
        Q.CheckShapes(db, shapes.account, "account", who, now, found)
        Q.CheckShapes(cdb, shapes.character, "character", who, now, found)
    end
    Q.CheckTable(db, schema.account, "account", who, now, found)
    Q.CheckTable(cdb, schema.character, "character", who, now, found)
    if #found > 0 and type(db) == "table" then
        if type(db.quarantine) ~= "table" then db.quarantine = {} end
        local q = db.quarantine
        for _, r in ipairs(found) do q[#q + 1] = r end
        while #q > Q.MAX do table.remove(q, 1) end
    end
    return found
end

-- Put set-aside records back (this account's, and this character's).
-- Returns how many went back. A list entry goes back at its old place
-- (or the end); a map entry only where nothing has taken its key since.
function Q.Restore(db, cdb, who)
    if type(db) ~= "table" or type(db.quarantine) ~= "table" then return 0 end
    local n, left = 0, {}
    for _, r in ipairs(db.quarantine) do
        local target = type(r) == "table" and (r.where == "account" and db or (r.where == "character" and r.who == who and cdb)) or nil
        local done = false
        if type(target) == "table" and type(r.sub) == "string" then
            if r.whole then
                if target[r.sub] == nil or (type(target[r.sub]) == "table" and next(target[r.sub]) == nil) then
                    target[r.sub] = r.value; done = true
                end
            else
                local t = target[r.sub]
                if t == nil then t = {}; target[r.sub] = t end
                if type(t) == "table" then
                    if type(r.key) == "number" and r.key >= 1 and r.key == math.floor(r.key) then
                        table.insert(t, math.min(r.key, #t + 1), r.value); done = true
                    elseif t[r.key] == nil then
                        t[r.key] = r.value; done = true
                    end
                end
            end
        end
        if done then n = n + 1 elseif type(r) == "table" then left[#left + 1] = r end
    end
    db.quarantine = left
    return n
end

-- One plain line for what was just set aside, or nil. Pure.
function Q.Summary(found)
    if type(found) ~= "table" or #found == 0 then return nil end
    local subs, seen = {}, {}
    for _, r in ipairs(found) do
        if not seen[r.sub] then seen[r.sub] = true; subs[#subs + 1] = r.sub end
    end
    return (L["%d broken saved entries (%s) were set aside, not deleted. /ag repair lists them; /ag repair restore puts them back."])
        :format(#found, table.concat(subs, ", "))
end

-- A short description of a record, for /ag repair. Pure.
function Q.Describe(r)
    local value = type(r.value) == "table" and L["a list"] or tostring(r.value)
    if #value > 30 then value = value:sub(1, 27) .. "..." end
    local place = r.whole and r.sub or ("%s[%s]"):format(r.sub, tostring(r.key))
    return ("%s (%s): %s"):format(place, r.where == "account" and L["account"] or tostring(r.who or "?"), value)
end

local function Who() return E.CharacterKey and E:CharacterKey() or nil end
local function Now() return time and time() or os.time() end

function Q:Run()
    local ok, found = pcall(Q.Check, AetherGuideDB, AetherGuideCharDB, Who(), Now())
    if not ok then
        if E.ReportError then E:ReportError("checking saved data", found) end
        return {}
    end
    return found
end

function Q:List()
    local q = type(AetherGuideDB) == "table" and AetherGuideDB.quarantine
    return type(q) == "table" and q or {}
end

local function Say(text) AetherGuide.Out(E:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

-- Called by /ag repair (DataRepair.lua): restore, or list what's set aside.
function Q:Slash(rest)
    if tostring(rest or ""):lower():match("^%s*restore") then
        local n = Q.Restore(AetherGuideDB, AetherGuideCharDB, Who())
        Say(n > 0 and (L["%d set-aside entries were put back."]):format(n) or L["nothing set aside to put back."])
        return true
    end
    local found = Q:Run()
    local line = Q.Summary(found)
    if line then Say(line) end
    local list = Q:List()
    if #list > 0 then
        Say((L["set aside (%d):"]):format(#list))
        for i = math.max(1, #list - 9), #list do
            local r = list[i]
            local when = E.Dates and E.Dates.DateTime and E.Dates:DateTime(r.at) or tostring(r.at)
            AetherGuide.Out("  " .. when .. " " .. Q.Describe(r))
        end
    end
    return false
end

-- At load, before anything reads the lists. Core.lua calls this first thing
-- when the saved variables arrive (it reads some of them itself); the event
-- below is the fallback.
function Q:RunEarly()
    if Q.checked then return end
    Q.checked = true
    Q.found = Q:Run()
end
local events = E:EventFrame("Quarantine")
E.SafeRegister(events, "ADDON_LOADED")
events:SetScript("OnEvent", E:Guard("saved data check", function(_, _, name)
    if name ~= ADDON_NAME then return end
    Q:RunEarly()
end))
E:RegisterCallback("ENGINE_READY", function()
    local line = Q.Summary(Q.found)
    if line then Say(line) end
    Q.found = nil
end)
