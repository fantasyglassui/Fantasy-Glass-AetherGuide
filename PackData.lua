-- AetherGuide/PackData.lua
-- Facts a pack hands the engine besides its guides (4.0): which rare drops
-- what, which vendors sell treasures, writ and crate tables... A pack calls
-- AetherGuide:RegisterPackData(kind, table); features read Engine:PackData(kind)
-- and, when it's empty, ask for the pack with Engine:WantPackData(kind, addon),
-- which loads an installed load-on-demand pack outside combat.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

Engine.packData = Engine.packData or {}

-- Rows are merged by key: a later pack (or a newer version) replaces a row.
function Engine:RegisterPackData(kind, t)
    if type(kind) ~= "string" or type(t) ~= "table" then return false end
    local into = self.packData[kind] or {}
    self.packData[kind] = into
    for k, v in pairs(t) do into[k] = v end
    return true
end

function Engine:PackData(kind)
    return self.packData[kind] or {}
end

-- Is the add-on installed (loaded, or loadable on demand)?
function Engine:PackInstalled(addon)
    local A = C_AddOns
    if not (A and addon) then return false end
    if A.IsAddOnLoaded and A.IsAddOnLoaded(addon) then return true end
    if not A.GetAddOnInfo then return false end
    local ok, _, _, _, loadable, reason = pcall(A.GetAddOnInfo, addon)
    return ok and (loadable == true or reason == "DEMAND_LOADED") or false
end

-- The data of `kind`, loading `addon` first if nothing has registered it yet.
function Engine:WantPackData(kind, addon)
    local t = self.packData[kind]
    if (not t or next(t) == nil) and addon and self.LoadAdaptivePack and self:PackInstalled(addon) then
        self:LoadAdaptivePack(addon)
    end
    return self:PackData(kind)
end

-- Item ID from a link, "item:123" or a number.
function Engine.ItemIdOf(v)
    if type(v) == "number" then return v end
    if type(v) ~= "string" then return nil end
    return tonumber(v:match("item:(%d+)")) or tonumber(v:match("^%s*(%d+)%s*$"))
end

-- Realm name, for per-realm saved facts (prices, rares, stock).
function Engine.RealmKey()
    local r = GetRealmName and Engine.Plain(GetRealmName()) or nil
    return (type(r) == "string" and r ~= "") and r or "realm"
end

function Engine.Now()
    return (GetServerTime and GetServerTime()) or (time and time()) or os.time()
end

-- "2h 5m", "40m", "3 days".
function Engine.Ago(sec)
    sec = math.max(0, math.floor(tonumber(sec) or 0))
    local L = Engine.L or {}
    if sec >= 2 * 86400 then return (L["%d days"] or "%d days"):format(math.floor(sec / 86400)) end
    if sec >= 86400 then return L["a day"] or "a day" end
    local h, m = math.floor(sec / 3600), math.floor(sec / 60) % 60
    if h > 0 then return (L["%dh %dm"] or "%dh %dm"):format(h, m) end
    return (L["%dm"] or "%dm"):format(math.max(1, m))
end
