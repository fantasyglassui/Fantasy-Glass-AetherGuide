-- AetherGuide/Wardrobe.lua
-- 8.2 wardrobe planner (8107), the honest version for this game. The game
-- keeps no collection of appearances and has no way to change how an item
-- looks, so a look counts while the piece is in your bags, your bank or on
-- you (and on your other characters, as the game showed their bags and bank).
-- The looks come from the Mounts and pets pack's "Matching looks while
-- leveling" guides: real item sets and pieces that share a name and an armor
-- type. Each step carries look = { set, slot, armor, level, itemSet } on
-- newer packs; older packs say the same in the step's note, which is read
-- instead. Nothing is invented: where a piece comes from is the guide's step.
--   /ag collect looks                 every look: pieces you have, whether you can wear it
--   /ag collect looks <n|name>        one look piece by piece, with where each comes from
--   /ag collect looks goal <n|name>   wish for a look (its missing pieces join your
--                                     collection plan); again takes it off
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local WD = {}
E.Wardrobe = WD

WD.MAX_GOALS = 10
WD.SLOTS = { "head", "shoulders", "chest", "wrists", "hands", "waist", "legs", "feet" }
-- Which armor you can wear comes from the game: the armor skills this
-- character knows (Cloth, Leather, Mail, Plate), matched by the names the
-- game itself gives those armor kinds. No rule of our own about classes or
-- levels, so it's right for WoW: Forever whatever its rules are.
WD.ARMOR_SUBCLASS = { cloth = 1, leather = 2, mail = 3, plate = 4 }
WD.ARMOR_WORD = { cloth = L["cloth"], leather = L["leather"], mail = L["mail"], plate = L["plate"] }

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end
local function CO() return E.Collections end

---------------------------------------------------------------------------
-- The looks (pure on the guides)
---------------------------------------------------------------------------
-- What a step's note says on older packs: "Name (slot, level n), part of the
-- X set (armor; ...)" or "part of the "...of Y" armor look". Pure.
function WD.ParseNote(note)
    if type(note) ~= "string" then return nil end
    local slot, lvl, rest = note:match("^.- %(([%a ]+), level (%d+)%), part of (.+)$")
    if not rest then return nil end
    local set, armor = rest:match("^the (.-) set %((%a+);")
    if not set then set, armor = rest:match("^(The .-) set %((%a+);") end
    if set then return { set = set, slot = slot, armor = armor, level = tonumber(lvl), itemSet = true } end
    set, armor = rest:match('^the "(.-)" (%a+) look')
    if not set then set, armor = rest:match("^the (.-) (%a+) look") end
    if set then return { set = set, slot = slot, armor = armor, level = tonumber(lvl) } end
    return nil
end

local function StepLook(s)
    if type(s.look) == "table" and s.look.set then return s.look end
    return WD.ParseNote(s.note)
end

-- { entries = { e }, byKey, sets = { { name, armor, itemSet, level, pieces = { e } } } }.
-- e is shaped like a Collections entry (kind "look"), so its have/needs
-- helpers work on it. Pure.
function WD.Catalog(guides)
    local entries, byKey, sets, setBy = {}, {}, {}, {}
    local ids = {}
    for gid, g in pairs(guides or {}) do
        if type(g) == "table" and tostring(g.id or gid):find("^looks_") and type(g.steps) == "table" then ids[#ids + 1] = gid end
    end
    table.sort(ids, function(a, b) return tostring(a) < tostring(b) end)
    for _, gid in ipairs(ids) do
        local g = guides[gid]
        for idx, s in ipairs(g.steps) do
            local look = type(s) == "table" and tonumber(s.itemId) and StepLook(s)
            if look then
                local key = "look:item:" .. s.itemId
                local e = byKey[key]
                if not e then
                    local luck = type(s.luck) == "table" and s.luck or nil
                    e = { key = key, kind = "look", how = s.action == "BUY" and "vendor" or "drop", itemId = tonumber(s.itemId),
                        name = (luck and luck.name) or (type(s.note) == "string" and s.note:match("^(.-) %(")) or nil,
                        guide = g, idx = idx, step = s, level = tonumber(look.level) or s.minLevel, dungeon = s.dungeon,
                        luck = luck, detail = s.note, faction = g.faction,
                        look = { set = look.set, slot = look.slot, armor = look.armor, itemSet = look.itemSet and true or nil } }
                    byKey[key] = e
                    entries[#entries + 1] = e
                    local sk = look.set .. "|" .. tostring(look.armor)
                    local set = setBy[sk]
                    if not set then
                        set = { key = sk, name = look.set, armor = look.armor, itemSet = look.itemSet and true or nil, pieces = {}, factions = {} }
                        setBy[sk] = set
                        sets[#sets + 1] = set
                    end
                    set.pieces[#set.pieces + 1] = e
                    if not set.level or (e.level or 99) < set.level then set.level = e.level end
                    e.set = set
                end
                if g.faction then e.set.factions[g.faction] = true end
            end
        end
    end
    local order = {}
    for i, sl in ipairs(WD.SLOTS) do order[sl] = i end
    for _, set in ipairs(sets) do
        table.sort(set.pieces, function(a, b)
            local oa, ob = order[a.look.slot] or 99, order[b.look.slot] or 99
            if oa ~= ob then return oa < ob end
            return a.itemId < b.itemId
        end)
    end
    table.sort(sets, function(a, b)
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
        return a.name < b.name
    end)
    return { entries = entries, byKey = byKey, sets = sets, setBy = setBy }
end

local cache
function WD:Data()
    local rev = E.registryRevision or 0
    if cache and cache.rev == rev then return cache.data end
    cache = { rev = rev, data = WD.Catalog(E:GetAllGuides()) }
    return cache.data
end

-- The armor kinds this character knows, from the game's skill list:
-- { cloth = true, ... }, or nil when the game can't tell us.
function WD.KnownArmor()
    if not (GetNumSkillLines and GetSkillLineInfo and GetItemSubClassInfo) then return nil end
    local names = {}
    for kind, sub in pairs(WD.ARMOR_SUBCLASS) do
        local n = Plain(GetItemSubClassInfo(4, sub))
        if type(n) == "string" and n ~= "" then names[n:lower()] = kind end
    end
    local known, any = {}, false
    for i = 1, (tonumber(Plain(GetNumSkillLines())) or 0) do
        local name, header = GetSkillLineInfo(i)
        name = Plain(name)
        if not Plain(header) and type(name) == "string" then
            local lower = name:lower()
            for n, kind in pairs(names) do
                -- "Plate Mail" is the plate skill's name in some languages.
                if lower == n or lower:find(n, 1, true) == 1 then
                    if kind ~= "mail" or not lower:find(names.plate or "\0", 1, true) then
                        known[kind] = true; any = true
                    end
                end
            end
        end
    end
    return any and known or nil
end

-- Can you wear it? true, false, or nil when the game didn't say. Pure
-- when given the known armor table.
function WD.CanWear(known, armor)
    if type(known) ~= "table" or not armor then return nil end
    return known[armor] == true
end

-- Is the set for your side? Pure.
function WD.ForSide(set, side)
    if not side or not next(set.factions or {}) then return true end
    return set.factions[side] or set.factions.Both or false
end

---------------------------------------------------------------------------
-- What you have
---------------------------------------------------------------------------
-- Pieces of a set you have: rows { e, have }, and the count. have: stand-ins.
function WD.SetRows(set, have)
    local rows, n = {}, 0
    local C = CO()
    for _, e in ipairs(set.pieces) do
        local got = C and C.Has(e, have) or false
        if got then n = n + 1 end
        rows[#rows + 1] = { e = e, have = got, needs = {} }
    end
    return rows, n
end

local function Side() return UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil end

-- Sets for your side with have counts: { set, have, total, wear }.
function WD:List(have)
    local known = WD.KnownArmor()
    local out = {}
    for _, set in ipairs(self:Data().sets) do
        if WD.ForSide(set, Side()) then
            local _, n = WD.SetRows(set, have)
            out[#out + 1] = { set = set, have = n, total = #set.pieces, wear = WD.CanWear(known, set.armor) }
        end
    end
    return out
end

function WD.SetLine(r, n)
    local set = r.set
    local parts = { set.name .. " (" .. (WD.ARMOR_WORD[set.armor] or tostring(set.armor))
        .. (set.itemSet and (", " .. L["item set"]) or "") .. ")" }
    parts[#parts + 1] = (L["%d of %d pieces"]):format(r.have, r.total)
    if r.wear == false then parts[#parts + 1] = L["you can't wear this armor yet"] end
    if set.level then parts[#parts + 1] = (L["from level %d"]):format(set.level) end
    if WD:IsGoal(set.key) then parts[#parts + 1] = L["wished for"] end
    return (n and (n .. ". ") or "") .. table.concat(parts, ", ")
end

function WD.PieceLine(row)
    local e = row.e
    local where = e.dungeon or (E.World and e.step and e.step.zoneMapId and E.World.ZoneName(e.step.zoneMapId)) or "?"
    local how = e.how == "vendor" and L["sold by a vendor"] or L["drop"]
    return ("%s %s (%s): %s, %s"):format(row.have and "|cff66ff66+|r" or "|cffff6666-|r", tostring(e.name), tostring(e.look.slot), how, where)
end

---------------------------------------------------------------------------
-- Looks you wish for (per character)
---------------------------------------------------------------------------
local function Goals()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.wardrobeGoals) ~= "table" then AetherGuideCharDB.wardrobeGoals = {} end
    return AetherGuideCharDB.wardrobeGoals
end
WD.Goals = Goals

function WD:IsGoal(key)
    for _, k in ipairs(Goals()) do if k == key then return true end end
    return false
end

-- The missing pieces of the looks you wish for, as Collections-style rows.
function WD:GoalRows(have)
    local out = {}
    local data = self:Data()
    local C = CO()
    local level = (UnitLevel and tonumber(Plain(UnitLevel("player")))) or 1
    for _, key in ipairs(Goals()) do
        local set = data.setBy[key]
        if set then
            for _, row in ipairs((WD.SetRows(set, have))) do
                row.needs = C and C.Needs(row.e, { level = level, rep = function() return nil end }) or {}
                row.wardrobe = true
                out[#out + 1] = row
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- The command (/ag collect looks ...)
---------------------------------------------------------------------------
WD.last = {}
function WD:Pick(arg)
    local n = tonumber(arg)
    local list = self:List()
    if n then return (self.last[n] or list[n] or {}).set end
    local best, bs
    local WI = E.World
    for _, r in ipairs(list) do
        local s = WI and WI.Match(r.set.name, arg) or (r.set.name:lower():find(tostring(arg):lower(), 1, true) and 0.5)
        if s and (not bs or s > bs) then best, bs = r.set, s end
    end
    return best
end

function WD:Slash(arg)
    local C = CO()
    if C and not C:Ensure() then return Say(L["This needs the Mounts and pets pack."]) end
    arg = tostring(arg or "")
    local word, rest = arg:match("^%s*(%S*)%s*(.-)%s*$")
    if word:lower() == "goal" then
        local set = self:Pick(rest)
        if not set then return Say(L["Which look? /ag collect looks lists them with numbers."]) end
        local added = C and C.Toggle(Goals(), set.key, WD.MAX_GOALS)
        if added == nil then return Say(L["That's 10 looks already: take one off first."]) end
        return Say((added and L["You wish for %s: its missing pieces join /ag collect plan."] or L["%s is off your wished-for looks."]):format(set.name))
    end
    if word ~= "" then
        local set = self:Pick(arg)
        if not set then return Say(L["Which look? /ag collect looks lists them with numbers."]) end
        local rows, n = WD.SetRows(set)
        Say(("%s: %s"):format(set.name, (L["%d of %d pieces"]):format(n, #rows)))
        for _, r in ipairs(rows) do AetherGuide.Out("  " .. WD.PieceLine(r)) end
        if set.itemSet then AetherGuide.Out("  " .. L["A real item set: its bonuses are on the item tooltip."]) end
        return
    end
    local list = self:List()
    if #list == 0 then return Say(L["No looks in the loaded data."]) end
    Say(L["Matching looks (this game keeps no appearances: a piece counts while you have it):"])
    WD.last = {}
    for i, r in ipairs(list) do
        WD.last[i] = r
        AetherGuide.Out("  " .. WD.SetLine(r, i))
    end
    AetherGuide.Out("  " .. L["/ag collect looks <n> shows its pieces; /ag collect looks goal <n> wishes for it."])
end

-- Universal search: looks by name.
if E.RegisterKnowledgeProvider then
    E:RegisterKnowledgeProvider("look", {
        search = function(query, limit)
            local out = {}
            local C = CO()
            if not (C and C:Loaded()) then return out end
            for _, set in ipairs(WD:Data().sets) do
                if set.name:lower():find(tostring(query):lower(), 1, true) then
                    out[#out + 1] = { id = set.key, title = set.name, detail = WD.ARMOR_WORD[set.armor] or set.armor,
                        command = "/ag collect looks " .. set.name }
                    if #out >= (limit or 20) then break end
                end
            end
            return out
        end,
        inspect = function(key)
            local set = WD:Data().setBy[key]
            if not set then return nil end
            local rows, n = WD.SetRows(set)
            local lines = { (L["%d of %d pieces"]):format(n, #rows) }
            for _, r in ipairs(rows) do lines[#lines + 1] = WD.PieceLine(r) end
            return lines
        end,
    })
end
