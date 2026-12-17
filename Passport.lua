-- AetherGuide/Passport.lua
-- 7.0 exploration passport (7024): a stamp for each notable place you
-- visit. With "Keep an exploration passport" on, a stamp is added (per
-- character, AetherGuideCharDB.passport, the newest PP.MAX kept) when you:
--   * enter a zone the add-on knows,
--   * walk into a town (Settlements.lua: the towns of the service data),
--   * stand by a world secret (MapSecrets.lua).
-- Turning it on also stamps the world secrets already in your discovery
-- journal. The places come from data the add-on already has: nothing is
-- made up, and a place without data can't be stamped.
--   /ag passport            your stamps, continent by continent, and the
--                           nearest one still to get
--   /ag passport <zone>     a zone's stamps, got and still to get
--   /ag passport on||off    start or stop stamping
--   /ag passport clear      forget every stamp
--   /ag passport add <place> 9.0 (9224): stamp a place by hand; it stays
--                           marked as yours and counts for no world feat
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local PP = {}
E.Passport = PP

PP.MAX = 600        -- stamps kept; the oldest go first
PP.TOWN_NEAR = 140  -- yards from a town's middle: you're in it
PP.SECRET_NEAR = 20 -- yards from a world secret
PP.SEEN_MAX = 2000  -- 9.0 (9228): stamps remembered after they leave the passport

E:RegisterSetting({
    key = "explorationPassport", section = "map", default = false,
    label = L["Keep an exploration passport"],
    tooltip = L["Add a stamp each time you enter a zone, walk into a town or reach a world secret for the first time. Kept on this computer for this character. /ag passport shows it."],
    onChange = function(on) if on then PP:FromJournal() end end,
})

local function On() return E:GetSetting("explorationPassport") == true end
PP.On = On
local function WI() return E.World end
local function Now() return E.Now and E.Now() or ((time and time()) or 0) end

PP.KIND_LABEL = { zone = L["Zone"], town = L["Town"], secret = L["World secret"] }
-- 9.0 (9224): where a stamp came from. Seen: the add-on saw you there.
-- Journal: your discovery journal had the find. Yours: you added it by
-- hand (/ag passport add), so nothing backs the visit. Older: made before
-- stamps said where they came from.
PP.SOURCE_LABEL = { observed = L["seen"], journal = L["from your journal"], manual = L["added by you"], older = L["older stamp"] }
PP.SOURCES = { "observed", "journal", "manual", "older" }
function PP.Source(stamp) return type(stamp) == "table" and PP.SOURCE_LABEL[stamp.src] and stamp.src or "older" end
-- A visit something backs up (not a stamp you added by hand).
function PP.Backed(stamp) return PP.Source(stamp) ~= "manual" end

---------------------------------------------------------------------------
-- The stamps
---------------------------------------------------------------------------
function PP:Data()
    if type(AetherGuideCharDB) ~= "table" then return nil end
    local d = AetherGuideCharDB.passport
    if type(d) ~= "table" then d = { stamps = {} }; AetherGuideCharDB.passport = d end
    if type(d.stamps) ~= "table" then d.stamps = {} end
    return d
end

function PP:Stamps() local d = self:Data(); return d and d.stamps or {} end

-- Add a stamp { key, kind, name, map, at, level, src } unless its key is
-- there, or was (`seen`: keys of stamps that have left the passport, 9228);
-- drops the oldest past cap, remembering its key. Returns the stamp when
-- it's new. Pure on the tables.
function PP.Add(list, stamp, cap, seen)
    if type(stamp) ~= "table" or not stamp.key then return nil end
    for _, s in ipairs(list) do if s.key == stamp.key then return nil end end
    if type(seen) == "table" and seen[stamp.key] then return nil end
    list[#list + 1] = stamp
    while #list > (cap or PP.MAX) do
        local gone = table.remove(list, 1)
        if type(seen) == "table" and type(gone) == "table" and gone.key then seen[gone.key] = gone.at or true end
    end
    return stamp
end

function PP:Seen()
    local d = self:Data()
    if not d then return nil end
    if type(d.seen) ~= "table" then d.seen = {} end
    return d.seen
end

-- Keys use the same ids as the encyclopedia's places (WorldBook.lua).
function PP.ZoneKey(map) return "zone:" .. tostring(map) end
function PP.TownKey(t) return "town:" .. t.key end
function PP.SecretKey(map, i) return ("secret:%d:%d"):format(map, i) end

function PP:HasStamp(key)
    for _, s in ipairs(self:Stamps()) do if s.key == key then return true end end
    return false
end

function PP:Stamp(kind, key, name, map, src)
    if not On() and src ~= "manual" then return nil end
    local d = self:Data()
    if not d then return nil end
    local s = PP.Add(d.stamps, { key = key, kind = kind, name = tostring(name or "?"):gsub("[%c|]", " "):sub(1, 80),
        map = map, at = Now(), level = E.Plain(UnitLevel and UnitLevel("player")), src = src or "observed" }, nil, self:Seen())
    if s then
        E:Print((L["Passport stamp: %s (%s)."]):format(s.name, PP.KIND_LABEL[kind] or kind))
        E:FireEvent("PASSPORT_STAMP", s)
    end
    return s
end

-- The world secrets your discovery journal already has.
function PP:FromJournal()
    local D, MS = E.Discovery, E.MapSecrets
    if not (D and MS) then return 0 end
    local d = self:Data()
    if not d then return 0 end
    local n = 0
    for _, e in ipairs(D:Log()) do
        if e.kind == "secret" and e.map then
            for i, s in ipairs(MS:For(e.map)) do
                if e.key == ("secret:%d:%.1f:%.1f"):format(e.map, s.x, s.y) then
                    if PP.Add(d.stamps, { key = PP.SecretKey(e.map, i), kind = "secret", name = s.name, map = e.map, at = e.at, level = e.level, src = "journal" }, nil, self:Seen()) then n = n + 1 end
                end
            end
        end
    end
    return n
end

---------------------------------------------------------------------------
-- Noticing a visit (every few seconds, only with the passport on)
---------------------------------------------------------------------------
function PP:Check()
    if not On() then return end
    local D = E.Discovery
    local zone = D and D:CurrentZone()
    if zone and D:KnownZones()[zone] then self:Stamp("zone", PP.ZoneKey(zone), WI().ZoneName(zone), zone) end
    local map, x, y = WI().Here()
    if not (map and x) then return end
    local ST = E.Settlements
    if ST then
        local w, h = WI().MapYards(map)
        for _, t in ipairs(ST:ForMap(map)) do
            if WI().Dist(x, y, t.x, t.y, w, h) <= PP.TOWN_NEAR then self:Stamp("town", PP.TownKey(t), ST.Name(t), map) end
        end
    end
    local MS = E.MapSecrets
    local smap = MS and MS.CurrentZone and MS:CurrentZone()
    if smap then
        local me = D and D.Me()
        for i, s in ipairs(MS:For(smap)) do
            local d = me and D.Yards(D.World(smap, s.x, s.y), me)
            if d and d <= PP.SECRET_NEAR then self:Stamp("secret", PP.SecretKey(smap, i), s.name, smap) end
        end
    end
end

---------------------------------------------------------------------------
-- What there is to stamp
---------------------------------------------------------------------------
-- Every stamp there is for your side: { { key, kind, name, map, x, y } }.
function PP:Possible()
    local out = {}
    local D = E.Discovery
    for map in pairs(D and D:KnownZones() or {}) do
        out[#out + 1] = { key = PP.ZoneKey(map), kind = "zone", name = WI().ZoneName(map), map = map }
    end
    local ST = E.Settlements
    local side = WI().Side()
    for _, t in ipairs(ST and ST:All() or {}) do
        if ST.Friendly(t, side) then
            out[#out + 1] = { key = PP.TownKey(t), kind = "town", name = ST.Name(t), map = t.map, x = t.x, y = t.y }
        end
    end
    local MS = E.MapSecrets
    if MS then MS:EnsureData() end
    for map, list in pairs(MS and MS.spots or {}) do
        for i, s in ipairs(list) do
            out[#out + 1] = { key = PP.SecretKey(map, i), kind = "secret", name = s.name, map = map, x = s.x, y = s.y }
        end
    end
    return out
end

-- Counts by group: { [group] = { got, total, kinds = { [kind] = { got, total } } } }. Pure.
function PP.Tally(possible, got, groupOf)
    local out = {}
    for _, p in ipairs(possible or {}) do
        local g = groupOf(p)
        local t = out[g] or { got = 0, total = 0, kinds = {} }
        out[g] = t
        local k = t.kinds[p.kind] or { got = 0, total = 0 }
        t.kinds[p.kind] = k
        t.total, k.total = t.total + 1, k.total + 1
        if got[p.key] then t.got, k.got = t.got + 1, k.got + 1 end
    end
    return out
end

-- 9.0 (9224): add a stamp by hand, for a place the data knows. It is kept
-- as yours: shown apart and left out of world feats.
function PP:Award(text)
    local W = WI()
    local best, bs
    for _, p in ipairs(self:Possible()) do
        local sc = W.Match(p.name, text)
        if sc and (not bs or sc > bs) then best, bs = p, sc end
    end
    if not best then return nil, L["No place by that name to stamp."] end
    if self:HasStamp(best.key) then return nil, (L["%s is already stamped."]):format(best.name) end
    local s = self:Stamp(best.kind, best.key, best.name, best.map, "manual")
    if not s then return nil, (L["%s was stamped before, so it isn't stamped again."]):format(best.name) end
    return s
end

-- Counts by source: { observed = n, journal = n, manual = n, older = n }. Pure.
function PP.SourceCounts(stamps)
    local out = { observed = 0, journal = 0, manual = 0, older = 0 }
    for _, s in ipairs(stamps or {}) do local k = PP.Source(s); out[k] = out[k] + 1 end
    return out
end

function PP.SourcesText(counts)
    local bits = {}
    for _, k in ipairs(PP.SOURCES) do
        if (counts[k] or 0) > 0 then bits[#bits + 1] = ("%s %d"):format(PP.SOURCE_LABEL[k], counts[k]) end
    end
    return table.concat(bits, ", ")
end

function PP:GotSet()
    local got = {}
    for _, s in ipairs(self:Stamps()) do got[s.key] = s end
    return got
end

-- The nearest stamp you haven't got on your map (a town or a secret): p, yards.
function PP:NearestLeft()
    local map, x, y = WI().Here()
    if not (map and x) then return nil end
    local got = self:GotSet()
    local zone = E.Discovery and E.Discovery:CurrentZone()
    local w, h = WI().MapYards(map)
    local best, bd
    for _, p in ipairs(self:Possible()) do
        if p.x and (p.map == map or p.map == zone) and not got[p.key] then
            local d = WI().Dist(x, y, p.x, p.y, w, h)
            if not bd or d < bd then best, bd = p, d end
        end
    end
    return best, bd
end

-- A line for the zone card: "Passport: 3 of 5 stamps here."
function PP:ZoneLine(map)
    if not On() and #self:Stamps() == 0 then return nil end
    local got, n, total = self:GotSet(), 0, 0
    for _, p in ipairs(self:Possible()) do
        if p.map == map then total = total + 1; if got[p.key] then n = n + 1 end end
    end
    if total == 0 then return nil end
    return (L["Passport: %d of %d stamps here."]):format(n, total)
end

local function KindsText(kinds)
    local bits = {}
    for _, k in ipairs({ "zone", "town", "secret" }) do
        local c = kinds[k]
        if c then bits[#bits + 1] = ("%s %d/%d"):format(PP.KIND_LABEL[k], c.got, c.total) end
    end
    return table.concat(bits, ", ")
end

function PP:Show()
    local stamps = self:Stamps()
    local got = self:GotSet()
    local possible = self:Possible()
    if #stamps == 0 then
        if not On() then E:Print(L["Your passport is empty. /ag passport on starts stamping the places you visit."])
        else E:Print(L["No stamps yet. Enter a zone, walk into a town or find a world secret."]) end
        return
    end
    local all = PP.Tally(possible, got, function() return 1 end)[1] or { got = 0, total = 0, kinds = {} }
    E:Print((L["Your passport: %d stamps of %d (%s)."]):format(#stamps, all.total, KindsText(all.kinds)))
    AetherGuide.Out("  " .. (L["Where they came from: %s."]):format(PP.SourcesText(PP.SourceCounts(stamps))))
    local by = PP.Tally(possible, got, function(p) return WI().Continent(p.map) end)
    local conts = {}
    for c in pairs(by) do conts[#conts + 1] = c end
    table.sort(conts, function(a, b) return by[a].got > by[b].got end)
    for _, c in ipairs(conts) do
        if by[c].got > 0 then AetherGuide.Out(("  %s: %s"):format(c == 0 and L["Elsewhere"] or WI().ZoneName(c), KindsText(by[c].kinds))) end
    end
    local recent = {}
    for i = #stamps, math.max(1, #stamps - 4), -1 do
        local st = stamps[i]
        recent[#recent + 1] = PP.Backed(st) and st.name or ("%s (%s)"):format(st.name, PP.SOURCE_LABEL.manual)
    end
    AetherGuide.Out("  " .. (L["Latest: %s."]):format(table.concat(recent, ", ")))
    local p, yards = self:NearestLeft()
    if p then AetherGuide.Out("  " .. (L["Nearest still to get: %s (%s), about %d yards."]):format(p.name, PP.KIND_LABEL[p.kind], math.floor(yards / 10 + 0.5) * 10)) end
    if not On() then AetherGuide.Out("  " .. L["Stamping is off: /ag passport on to keep adding."]) end
end

function PP:ShowZone(map)
    local got = self:GotSet()
    local have, left = {}, {}
    for _, p in ipairs(self:Possible()) do
        if p.map == map then
            local name = ("%s (%s)"):format(p.name, PP.KIND_LABEL[p.kind])
            if got[p.key] then
                if not PP.Backed(got[p.key]) then name = ("%s (%s, %s)"):format(p.name, PP.KIND_LABEL[p.kind], PP.SOURCE_LABEL.manual) end
                have[#have + 1] = name
            else left[#left + 1] = name end
        end
    end
    E:Print((L["%s: %d of %d stamps."]):format(WI().ZoneName(map), #have, #have + #left))
    if #have > 0 then AetherGuide.Out("  " .. (L["Got: %s."]):format(table.concat(have, ", "))) end
    if #left > 0 then AetherGuide.Out("  " .. (L["Still to get: %s."]):format(table.concat(left, ", "))) end
end

E:RegisterSlash("passport", function(rest)
    rest = tostring(rest or "")
    local word = rest:lower():match("^%s*(%S*)")
    if word == "on" or word == "off" then
        E:SetSetting("explorationPassport", word == "on")
        E:Print(word == "on" and L["Passport on: zones, towns and world secrets are stamped as you visit them."]
            or L["Passport off. Your stamps stay until /ag passport clear."])
        return
    end
    if word == "add" then
        local s, why = PP:Award((rest:gsub("^%s*%S+%s*", "")))
        if s then E:Print((L["Stamp added by hand: %s. It shows as yours and doesn't count toward world feats."]):format(s.name))
        else E:Print(why) end
        return
    end
    if word == "clear" then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.passport = nil end
        E:Print(L["Passport cleared."])
        return
    end
    if word ~= "" then
        local map = E.Discovery and E.Discovery:FindZone(rest)
        if not map then E:Print(L["No zone by that name."]); return end
        return PP:ShowZone(map)
    end
    PP:Show()
end, L["your exploration passport: stamps for the zones, towns and world secrets you visit (/ag passport on starts it)"])

if E.RegisterSettingAction then
    E:RegisterSettingAction({ id = "passportClear", section = "map", label = L["Clear the exploration passport"],
        tooltip = L["Forget every stamp in this character's passport."], button = L["Clear"], run = function()
            if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.passport = nil end
        end })
end

if E.RegisterNavigationTask then
    E:RegisterNavigationTask("passport", 5, On, function()
        local ok, err = pcall(PP.Check, PP)
        if not ok then E:ReportError("passport", err) end
    end)
end
