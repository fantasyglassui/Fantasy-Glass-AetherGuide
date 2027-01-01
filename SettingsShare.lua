-- AetherGuide/SettingsShare.lua
-- Settings backup and sharing (roadmap, 4.0): your settings and tracker look
-- as one line of text to keep or give to a friend.
--   /ag settings export        the text, ready to copy
--   /ag settings import <text> takes settings from a text (then /reload)
-- Only settings AetherGuide knows are taken; anything else in the text is
-- ignored, so a text can't set arbitrary saved data.
--
-- 9.0 personal data and portability:
--   /ag settings export map,display   only those sections (9271); a text
--                                     never holds history or character records,
--                                     nor any player's name
--   /ag settings import <text>        shows what differs first; keep, replace
--                                     or skip each, then apply (9272)
--   /ag settings schema               the formats this version reads and writes (9273)
--   a text carries a checksum, and one changed by accident is refused (9278)
--   /ag settings points|point|restore bounded rollback points (9280)
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SS = {}
Engine.SettingsShare = SS

SS.PREFIX = "AGS1:"      -- read: texts from before 9.0 (no checksum)
SS.PREFIX2 = "AGS2:"     -- 9.0 (9278): AGS2:<checksum>:<body>
SS.MAX_POINTS = 5        -- 9.0 (9280): rollback points kept
-- Tracker look keys copied with the settings (AetherGuideDB.glass).
SS.LOOK_KEYS = { "themeKey", "bgAlpha", "bgColor", "borderColor", "scale" }

---------------------------------------------------------------------------
-- A tiny, strict text format: key=value;key=value
--   b1 / b0     true / false
--   n<number>
--   s<text>     with \ ; = escaped as \\ \; \e
--   c<r>,<g>,<b>[,<a>]  a color
---------------------------------------------------------------------------
local function Esc(t) return (t:gsub("\\", "\\\\"):gsub(";", "\\;"):gsub("=", "\\e")) end
local function Unesc(t) return (t:gsub("\\(.)", function(c) return c == "e" and "=" or c end)) end

function SS.EncodeValue(v)
    local kind = type(v)
    if kind == "boolean" then return v and "b1" or "b0" end
    if kind == "number" then return "n" .. tostring(v) end
    if kind == "string" then return "s" .. Esc(v) end
    if kind == "table" and #v >= 3 and #v <= 4 then
        local parts = {}
        for i = 1, #v do
            if type(v[i]) ~= "number" then return nil end
            parts[i] = ("%.3f"):format(v[i]):gsub("0+$", ""):gsub("%.$", "")
        end
        return "c" .. table.concat(parts, ",")
    end
    return nil
end

function SS.DecodeValue(t)
    local tag, rest = t:sub(1, 1), t:sub(2)
    if tag == "b" then if rest == "1" then return true elseif rest == "0" then return false end; return nil end
    if tag == "n" then local n=tonumber(rest); if n and n==n and math.abs(n)<math.huge then return n end; return nil end
    if tag == "s" then return Unesc(rest) end
    if tag == "c" then
        local out = {}
        if rest:find(",,",1,true) or rest:sub(1,1)=="," or rest:sub(-1)=="," then return nil end
        for n in rest:gmatch("[^,]+") do local v=tonumber(n); if not v or v~=v or v<0 or v>1 then return nil end; out[#out + 1] = v end
        if #out >= 3 and #out <= 4 then return out end
    end
    return nil
end

-- Split on unescaped ; then on the first unescaped =.
local function Split(text, sep)
    local out, cur, i = {}, {}, 1
    while i <= #text do
        local c = text:sub(i, i)
        if c == "\\" then cur[#cur + 1] = text:sub(i, i + 1); i = i + 2
        elseif c == sep then out[#out + 1] = table.concat(cur); cur = {}; i = i + 1
        else cur[#cur + 1] = c; i = i + 1 end
    end
    out[#out + 1] = table.concat(cur)
    return out
end

-- 9.0 (9278): a checksum of a text (two Adler sums), eight hex digits. Pure.
function SS.Checksum(text)
    local a, b = 1, 0
    text = tostring(text or "")
    for i = 1, #text do a = (a + text:byte(i)) % 65521; b = (b + a) % 65521 end
    return ("%04x%04x"):format(b, a)
end

-- prefix .. checksum .. ":" .. body, and back: body, or nil and a reason
-- ("corrupt" when the checksum doesn't match). Pure.
function SS.Seal(prefix, body) return prefix .. SS.Checksum(body) .. ":" .. body end
function SS.Unseal(prefix, text)
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text:sub(1, #prefix) ~= prefix then return nil, "prefix" end
    local sum, body = text:sub(#prefix + 1):match("^(%x%x%x%x%x%x%x%x):(.*)$")
    if not sum then return nil, "corrupt" end
    if SS.Checksum(body) ~= sum:lower() then return nil, "corrupt" end
    return body
end

-- settings, look -> text. Pure.
function SS.Encode(settings, look)
    local parts = {}
    local keys = {}
    for k in pairs(settings) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local v = SS.EncodeValue(settings[k])
        if v then parts[#parts + 1] = Esc(k) .. "=" .. v end
    end
    local lk = {}
    for k in pairs(look or {}) do lk[#lk + 1] = k end
    table.sort(lk)
    for _, k in ipairs(lk) do
        local v = SS.EncodeValue(look[k])
        if v then parts[#parts + 1] = "look." .. Esc(k) .. "=" .. v end
    end
    return SS.PREFIX .. table.concat(parts, ";")
end

-- 9.0 (9278): the same, sealed with a checksum (what /ag settings export gives).
function SS.EncodeSealed(settings, look)
    return SS.Seal(SS.PREFIX2, SS.Encode(settings, look):sub(#SS.PREFIX + 1))
end

-- text -> settings, look (only the allowed keys), or nil and a reason. Pure.
function SS.Decode(text, allowed, lookAllowed)
    if type(text) ~= "string" then return nil, "empty" end
    if #text > 65536 then return nil, "too large" end
    allowed, lookAllowed = allowed or {}, lookAllowed or {}
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    local body, checked
    if text:sub(1, #SS.PREFIX2) == SS.PREFIX2 then
        local why
        body, why = SS.Unseal(SS.PREFIX2, text)
        if not body then return nil, why end
        checked = true
    elseif text:sub(1, #SS.PREFIX) == SS.PREFIX then
        body, checked = text:sub(#SS.PREFIX + 1), false
    else
        return nil, "prefix"
    end
    local settings, look, n, omitted = {}, {}, 0, {}
    for _, pair in ipairs(Split(body, ";")) do
        local kv = Split(pair, "=")
        if #kv == 2 then
            local key, value = Unesc(kv[1]), SS.DecodeValue(kv[2])
            local lookKey = key:match("^look%.(.+)$")
            if value ~= nil then
                if lookKey and lookAllowed[lookKey] then look[lookKey] = value; n = n + 1
                elseif not lookKey and allowed[key] then settings[key] = value; n = n + 1
                else omitted[#omitted+1]=key end
            else omitted[#omitted+1]=key end
        end
    end
    if n == 0 then return nil, "nothing" end
    return settings, look, checked, omitted
end

---------------------------------------------------------------------------
-- With the add-on's own settings
---------------------------------------------------------------------------
-- Text can carry preferences, never consent to spend, send, record or
-- relax Hardcore protections. Local rollback points still capture preferences.
local private={}
for k in ("autoPickReward autoInteract autoRepair shoppingTopUpMode sellGreys useRewardRules splitAnnounce objectiveChatChannel partySteps partyQuestShare partyLootShare partySplit duoSyncShop "..
    "routeOffers followLeader groupStepOffers mentorSteps dungeonGroupSync guildBoard guildRace guildEvents raidSignups guildPushes guildRares guildHelp guildNearby "..
    "hardcoreConservative hardcoreConfirm hardcoreAllowCaution guardianRulePreset conservativeLock deathSkip streamerMode levelScreenshots screenshotJournal"):gmatch("%S+") do private[k]=true end
local function portable(k)
    return not private[k] and not k:find("Share",1,true) and not k:match("^record")
end
local function scope()
    return Engine.CharacterSettings and Engine.CharacterSettings:IsOwn() and "character" or "account"
end
function SS:Allowed()
    local allowed, look = {}, {}
    for _, def in ipairs(Engine.settingDefs or {}) do if portable(def.key) then allowed[def.key] = true end end
    for _, k in ipairs(self.LOOK_KEYS) do look[k] = true end
    return allowed, look
end

---------------------------------------------------------------------------
-- 9.0 (9271): what goes in a text. Settings only - never a history, a
-- character's records or progress - and no text naming a player: values
-- holding your name, realm or guild, your other characters' names or your
-- group's are left out.
---------------------------------------------------------------------------
SS.TRACKER = "tracker"   -- the category of the tracker's look (LOOK_KEYS)

-- The categories a text can hold: { { id, label } }, settings sections first.
function SS:Categories()
    local seen, out = {}, {}
    for _, def in ipairs(Engine.settingDefs or {}) do
        local sec = Engine.GetSettingSection and Engine:GetSettingSection(def) or def.section or "other"
        if not seen[sec] then seen[sec] = true; out[#out + 1] = { id = sec } end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    out[#out + 1] = { id = SS.TRACKER }
    return out
end

-- "map, display" -> set, unknown words. Pure on the known ids.
function SS.ParseCategories(text, known)
    local set, bad, any = {}, {}, false
    for w in tostring(text or ""):lower():gmatch("[^,%s]+") do
        if known[w] then set[w] = true; any = true else bad[#bad + 1] = w end
    end
    return any and set or nil, bad
end

-- Names that must never leave in a text.
function SS.PrivateNames()
    local out = {}
    local function Add(n)
        n = Engine.Plain(n)
        if type(n) == "string" and #n > 2 then out[#out + 1] = n:lower() end
    end
    local R = Engine.Resilience
    for _, p in ipairs(R and R.Private and R.Private() or {}) do Add(p[2]) end
    if not (R and R.Private) and UnitName then Add(UnitName("player")) end
    local chars = type(AetherGuideDB) == "table" and AetherGuideDB.characters
    for key in pairs(type(chars) == "table" and chars or {}) do Add(tostring(key):match("^([^%-]+)")) end
    if UnitName then
        for i = 1, 4 do Add(UnitName("party" .. i)) end
        local n = GetNumGroupMembers and Engine.Plain(GetNumGroupMembers()) or 0
        for i = 1, math.min(40, tonumber(n) or 0) do Add(UnitName("raid" .. i)) end
    end
    return out
end

function SS.Safe(v, names)
    if type(v) ~= "string" then return true end
    local low = v:lower()
    for _, n in ipairs(names or {}) do if low:find(n, 1, true) then return false end end
    return true
end

-- cats: a set of categories, or nil for all. Returns the text and how many
-- values were left out for naming someone.
function SS:Export(cats)
    local settings = {}
    local names = SS.PrivateNames()
    local dropped = 0
    for _, def in ipairs(Engine.settingDefs or {}) do
        local sec = Engine.GetSettingSection and Engine:GetSettingSection(def) or def.section or "other"
        local v = AetherGuideDB and AetherGuideDB[def.key]
        if v ~= nil and v ~= def.default and (not cats or cats[sec]) then
            if portable(def.key) and SS.Safe(v, names) then settings[def.key] = v else dropped = dropped + 1 end
        end
    end
    local look = {}
    local g = AetherGuideDB and AetherGuideDB.glass
    if not cats or cats[SS.TRACKER] then
        for _, k in ipairs(self.LOOK_KEYS) do if type(g) == "table" and g[k] ~= nil and SS.Safe(g[k], names) then look[k] = g[k] end end
    end
    return SS.EncodeSealed(settings, look), dropped
end

-- Can a setting take this value from a text? Its kind, and one of its choices.
function SS.ValidSetting(def, v)
    if v == nil or not (def.default == nil or type(v) == type(def.default)) then return false end
    if def.choices then
        for _, c in ipairs(def.choices) do if c.value == v then return true end end
        return false
    end
    return true
end

function SS.ValidLook(k, v)
    return (k == "themeKey" and type(v) == "string") or ((k == "bgColor" or k == "borderColor") and type(v) == "table")
        or (k == "bgAlpha" and type(v) == "number" and v >= 0 and v <= 1) or (k == "scale" and type(v) == "number" and v >= 0.75 and v <= 1.35)
end

function SS:Import(text)
    local allowed, lookAllowed = self:Allowed()
    local settings, look = SS.Decode(text, allowed, lookAllowed)
    if not settings then return false, look end
    local n = 0
    -- Imported text is never a choice to share (SharingConsent.lua).
    local SC = Engine.SharingConsent
    local function apply()
        for _, def in ipairs(Engine.settingDefs or {}) do
            local v = settings[def.key]
            if SS.ValidSetting(def, v) then Engine:SetSetting(def.key, v); n = n + 1 end
        end
    end
    if SC and SC.NotAChoice then SC:NotAChoice(apply) else apply() end
    if next(look) and AetherGuideDB then
        AetherGuideDB.glass = type(AetherGuideDB.glass) == "table" and AetherGuideDB.glass or {}
        for k, v in pairs(look) do
            if SS.ValidLook(k, v) then AetherGuideDB.glass[k] = v; n = n + 1 end
        end
    end
    return n > 0, n
end

---------------------------------------------------------------------------
-- 9.0 (9272): an import shows what differs before anything changes
---------------------------------------------------------------------------
-- A plan: { rows = { { key, look = bool, label, mine, theirs, action } },
-- checked = the text's checksum was there and matched }. Rows are only the
-- values that differ; each starts as "replace". keep: your value stays.
-- skip: left out of this import, decided later.
local function Same(a, b)
    if type(a) == "table" and type(b) == "table" then
        if #a ~= #b then return false end
        for i = 1, #a do if a[i] ~= b[i] then return false end end
        return true
    end
    return a == b
end

local function Show(v)
    if type(v) == "table" then
        local parts = {}
        for i = 1, #v do parts[i] = ("%.2f"):format(tonumber(v[i]) or 0) end
        return "(" .. table.concat(parts, ", ") .. ")"
    end
    if v == nil then return L["not set"] end
    if type(v) == "boolean" then return v and L["on"] or L["off"] end
    return tostring(v)
end
SS.Show = Show

function SS:Plan(text)
    local allowed, lookAllowed = self:Allowed()
    local settings, look, checked, omitted = SS.Decode(text, allowed, lookAllowed)
    if not settings then return nil, look end
    local rows = {}
    for _, def in ipairs(Engine.settingDefs or {}) do
        local v = settings[def.key]
        if SS.ValidSetting(def, v) then
            local mine = Engine:GetSetting(def.key)
            if not Same(mine, v) then
                rows[#rows + 1] = { key = def.key, label = def.label and L[def.label] or def.key, mine = mine, theirs = v, action = "replace" }
            end
        end
    end
    local g = type(AetherGuideDB) == "table" and type(AetherGuideDB.glass) == "table" and AetherGuideDB.glass or {}
    local lk = {}
    for k in pairs(look) do lk[#lk + 1] = k end
    table.sort(lk)
    for _, k in ipairs(lk) do
        if SS.ValidLook(k, look[k]) and not Same(g[k], look[k]) then
            rows[#rows + 1] = { key = k, look = true, label = (L["Tracker look: %s"]):format(k), mine = g[k], theirs = look[k], action = "replace" }
        end
    end
    return { rows = rows, checked = checked, omitted=omitted, scope=scope(), context=Engine.Compatibility and Engine.Compatibility.Context() }
end

-- Set the action of rows "1,3" or "all". Returns how many changed. Pure on the plan.
function SS.Choose(plan, which, action)
    if not (plan and (action == "keep" or action == "replace" or action == "skip")) then return 0 end
    local n = 0
    which = tostring(which or ""):lower()
    if which == "" or which == "all" then
        for _, r in ipairs(plan.rows) do r.action = action; n = n + 1 end
        return n
    end
    for i in which:gmatch("%d+") do
        local r = plan.rows[tonumber(i)]
        if r then r.action = action; n = n + 1 end
    end
    return n
end

-- Apply the rows marked replace, all or none (a rollback point is kept first).
-- Returns ok, replaced, kept, skipped.
function SS:ApplyPlan(plan)
    if not plan or plan.used or (plan.context and not Engine.Compatibility.Current(plan.context)) or
        (plan.scope and plan.scope~=scope()) then return false end
    plan.used=true
    local values, look = {}, {}
    local kept, skipped = 0, 0
    for _, r in ipairs(plan.rows) do
        if r.action == "replace" then
            local mine
            if r.look then mine=(AetherGuideDB.glass or {})[r.key] else mine=Engine:GetSetting(r.key) end
            if not Same(mine,r.mine) or not portable(r.key) then return false end
            if r.look then look[r.key] = r.theirs else values[r.key] = { v = r.theirs } end
        elseif r.action == "keep" then kept = kept + 1
        else skipped = skipped + 1 end
    end
    local n = 0
    for _ in pairs(values) do n = n + 1 end
    for _ in pairs(look) do n = n + 1 end
    if n == 0 then return true, 0, kept, skipped end
    self:AddPoint(L["before an import"])
    local ok = self:Transact(values, look)
    return ok, ok and n or 0, kept, skipped
end

---------------------------------------------------------------------------
-- 9.0 (9280): rollback points, restored all or nothing
---------------------------------------------------------------------------
local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
end

function SS:Points()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.settingsPoints) ~= "table" then AetherGuideDB.settingsPoints = {} end
    return AetherGuideDB.settingsPoints
end

-- The settings as they are: { values = { [key] = value }, look = { ... } }.
function SS:Capture()
    local values, look = {}, {}
    local db = type(AetherGuideDB) == "table" and AetherGuideDB or {}
    for _, def in ipairs(Engine.settingDefs or {}) do
        if db[def.key] ~= nil then values[def.key] = Copy(db[def.key]) end
    end
    local g = type(db.glass) == "table" and db.glass or {}
    for _, k in ipairs(self.LOOK_KEYS) do if g[k] ~= nil then look[k] = Copy(g[k]) end end
    return { values = values, look = look }
end

-- Keep a point (the newest last, SS.MAX_POINTS at most). Returns it.
function SS:AddPoint(label)
    local list = self:Points()
    local p = self:Capture()
    p.at = (time and time()) or 0
    p.label = tostring(label or L["kept by you"]):gsub("[%c|]", " "):sub(1, 40)
    list[#list + 1] = p
    while #list > SS.MAX_POINTS do table.remove(list, 1) end
    return p
end

-- Set values ({ [key] = { v = value } }, a missing v clearing the setting)
-- and look keys, all or none: anything refused or failing puts every value
-- back as it was. Returns ok, the reason.
function SS:Transact(values, look)
    local db = AetherGuideDB
    if type(db) ~= "table" then return false, "no saved data" end
    local before = self:Capture()
    local defs = {}
    for _, def in ipairs(Engine.settingDefs or {}) do defs[def.key] = def end
    for key, w in pairs(values or {}) do
        local def = defs[key]
        if not def or (w.v ~= nil and Engine.SettingValueOK and not Engine:SettingValueOK(def, w.v)) then return false, key end
    end
    for k, v in pairs(look or {}) do if v ~= nil and not SS.ValidLook(k, v) then return false, k end end
    local ok, err = pcall(function()
        -- A saved rollback point puts values back: it is never a choice to share.
        local SC = Engine.SharingConsent
        local function apply()
            for key, w in pairs(values or {}) do
                if Engine:SetSetting(key, Copy(w.v)) == false then error(key) end
            end
        end
        if SC and SC.NotAChoice then SC:NotAChoice(apply) else apply() end
        if look and next(look) then
            db.glass = type(db.glass) == "table" and db.glass or {}
            for k, v in pairs(look) do db.glass[k] = Copy(v) end
        end
    end)
    if ok then return true end
    -- Put it all back.
    for _, def in ipairs(Engine.settingDefs or {}) do
        if not Same(db[def.key], before.values[def.key]) then db[def.key] = Copy(before.values[def.key]) end
    end
    if type(db.glass) == "table" then
        for _, k in ipairs(self.LOOK_KEYS) do db.glass[k] = Copy(before.look[k]) end
    end
    return false, err
end

-- Restore point n: every setting as it was then (the ones it didn't have
-- go back to their defaults), all or nothing. A point of now is kept first.
function SS:Restore(n)
    local list = self:Points()
    local p = list[tonumber(n) or 0]
    if type(p) ~= "table" or type(p.values) ~= "table" then return false, "none" end
    local values = {}
    local db = AetherGuideDB
    for _, def in ipairs(Engine.settingDefs or {}) do
        local want = p.values[def.key]
        if not Same(db[def.key], want) then values[def.key] = { v = Copy(want) } end
    end
    local look = {}
    for _, k in ipairs(self.LOOK_KEYS) do
        local g = type(db.glass) == "table" and db.glass[k] or nil
        if p.look and p.look[k] ~= nil and not Same(g, p.look[k]) then look[k] = p.look[k] end
    end
    local target = p
    self:AddPoint(L["before a restore"])
    local ok, why = self:Transact(values, look)
    if not ok then
        -- The point of now isn't needed: nothing changed.
        for i = #list, 1, -1 do if list[i] ~= target then table.remove(list, i); break end end
    end
    return ok, why
end

---------------------------------------------------------------------------
-- 9.0 (9273): the formats this version reads and writes
---------------------------------------------------------------------------
-- { { what, writes, reads, state } } where state says what has to happen.
function SS.SchemaRows(db, cdb)
    db = type(db) == "table" and db or {}
    cdb = type(cdb) == "table" and cdb or {}
    local rows = {}
    rows[#rows + 1] = { what = L["Settings text"], writes = "AGS2", reads = "AGS1, AGS2", state = L["AGS1 texts have no checksum: they're read, but can't be checked for damage."] }
    local PC = Engine.PortableProgress
    if PC then rows[#rows + 1] = { what = L["Guide progress snapshot"], writes = PC.PREFIX:sub(1, 4), reads = PC.PREFIX:sub(1, 4), state = L["Checked against the guides you have before it's used."] } end
    local mine = tonumber(cdb.developmentSaveSchema) or tonumber(db.developmentSaveSchema)
    local supported = Engine.SAVE_SCHEMA_VERSION or 0
    local state
    if not mine then state = L["Nothing saved yet: it starts at this version."]
    elseif mine > supported then state = L["From a newer AetherGuide: it isn't upgraded or changed. Update the add-on."]
    elseif mine < supported then state = L["Older: upgraded at login, tried on a copy first (/ag savedata preview)."]
    else state = L["Up to date."] end
    rows[#rows + 1] = { what = L["Saved progress"], writes = tostring(supported), reads = ("1-%d"):format(supported), mine = mine, state = state }
    local lv = tonumber(db.lookVersion)
    rows[#rows + 1] = { what = L["Tracker look"], writes = "2", reads = "1-2", mine = lv,
        state = (lv or 0) >= 2 and L["Up to date."] or L["Older: moved to the current look at login."] }
    return rows
end

function SS.SchemaLines()
    local out = {}
    for _, r in ipairs(SS.SchemaRows(AetherGuideDB, AetherGuideCharDB)) do
        local yours = r.mine and ((L[", yours %s"]):format(tostring(r.mine))) or ""
        out[#out + 1] = (L["%s: writes %s, reads %s%s. %s"]):format(r.what, r.writes, r.reads, yours, r.state)
    end
    return out
end

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

-- /ag settings export | import <text>: CharacterSettings.lua's /ag settings
-- hands these two words here.
local function KnownCategories()
    local known = {}
    for _, c in ipairs(SS:Categories()) do known[c.id] = true end
    return known
end

function SS:ShowPlan()
    local plan = self.pending
    if not plan then Say(L["no import waiting. /ag settings import <text> starts one."]); return end
    Say(L["Settings destination / %s"]:format(plan.scope))
    for _,k in ipairs(plan.omitted) do Say(L["Unknown or protected, skipped / %s"]:format(k:gsub("[^%w_.-]","?"):sub(1,80))) end
    if #plan.rows == 0 then Say(L["the text's settings are the same as yours: nothing to change."]); self.pending = nil; return end
    Say((L["the text would change %d settings (nothing has changed yet):"]):format(#plan.rows))
    if plan.checked == false then AetherGuide.Out("  " .. L["This is an older text without a checksum, so damage can't be ruled out."]) end
    local word = { replace = L["replace"], keep = L["keep yours"], skip = L["skip"] }
    for i, r in ipairs(plan.rows) do
        if i > 30 then AetherGuide.Out("  " .. (L["... and %d more."]):format(#plan.rows - 30)); break end
        AetherGuide.Out(("  %d. %s: %s -> %s [%s]"):format(i, r.label, Show(r.mine), Show(r.theirs), word[r.action]))
    end
    AetherGuide.Out("  " .. L["/ag settings keep, replace or skip <numbers or all>, then /ag settings apply (or cancel)."])
end

function SS:Command(word, more)
    more = tostring(more or "")
    if word == "export" then
        local cats
        if more:match("%S") then
            local bad
            cats, bad = SS.ParseCategories(more, KnownCategories())
            if not cats then
                local ids = {}
                for _, c in ipairs(SS:Categories()) do ids[#ids + 1] = c.id end
                Say((L["no such settings section. Pick from: %s."]):format(table.concat(ids, ", ")))
                return true
            end
            if #bad > 0 then Say((L["left out, not a settings section: %s."]):format(table.concat(bad, ", "))) end
        end
        local text, dropped = self:Export(cats)
        if dropped > 0 then Say((L["%d settings naming a player were left out."]):format(dropped)) end
        if Engine.OpenCopyText then Engine.OpenCopyText(L["Your AetherGuide settings"], text)
        else Say(text) end
        return true
    elseif word == "import" then
        self.pending=nil
        local plan, why = self:Plan(more)
        if not plan then
            if why == "corrupt" then Say(L["that text was changed or cut on the way (its checksum doesn't match), so nothing was taken. Copy it again."])
            else Say(L["that text doesn't hold AetherGuide settings. Copy it again from /ag settings export."]) end
            return true
        end
        self.pending = plan
        self:ShowPlan()
        return true
    elseif word == "keep" or word == "replace" or word == "skip" then
        if not self.pending then Say(L["no import waiting. /ag settings import <text> starts one."]); return true end
        SS.Choose(self.pending, more, word)
        self:ShowPlan()
        return true
    elseif word == "apply" then
        local plan = self.pending
        if not plan then Say(L["no import waiting. /ag settings import <text> starts one."]); return true end
        local ok, n, kept, skipped = self:ApplyPlan(plan)
        self.pending = nil
        if ok then Say((L["took %d settings, kept %d of yours, skipped %d. Type /reload to see them all. /ag settings restore %d undoes it."]):format(n, kept, skipped, #self:Points()))
        else Say(L["the import failed part way, so every setting was put back as it was."]) end
        return true
    elseif word == "cancel" then
        self.pending = nil
        Say(L["import cancelled: nothing changed."])
        return true
    elseif word == "schema" then
        for _, line in ipairs(SS.SchemaLines()) do Say(line) end
        return true
    elseif word == "point" then
        local p = self:AddPoint(more:match("%S") and more or nil)
        Say((L["rollback point kept: %s. /ag settings points lists them."]):format(p.label))
        return true
    elseif word == "points" then
        local list = self:Points()
        if #list == 0 then Say(L["no rollback points yet. /ag settings point keeps one; imports and restores keep one first."]); return true end
        Say((L["rollback points (the newest %d are kept):"]):format(SS.MAX_POINTS))
        for i, p in ipairs(list) do
            local when = Engine.Dates and Engine.Dates.DateTime and Engine.Dates:DateTime(p.at) or tostring(p.at)
            local n = 0
            for _ in pairs(p.values or {}) do n = n + 1 end
            AetherGuide.Out(("  %d. %s, %s (%d changed settings)"):format(i, p.label or "?", when, n))
        end
        AetherGuide.Out("  " .. L["/ag settings restore <n> puts every setting back as it was then."])
        return true
    elseif word == "restore" then
        local ok, why = self:Restore(more:match("%d+"))
        if ok then Say(L["settings restored. Type /reload to see them all."])
        elseif why == "none" then Say(L["no rollback point with that number. /ag settings points lists them."])
        else Say(L["the restore failed part way, so every setting was put back as it was."]) end
        return true
    end
    return false
end
