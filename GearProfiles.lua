-- AetherGuide/GearProfiles.lua
-- 8.1 phase 17, Aether Equipment Laboratory: class-specific equipment
-- scoring profiles (8168).
--
-- The gear advisor, the reward picker and the reward planner all score an
-- item with your class's stat weights (Rewards.lua). A profile is your own
-- copy of those weights for one activity (leveling, tank, healer, damage,
-- pvp), started from your class's and changed stat by stat:
--   /ag character lab profile                         your profiles
--   /ag character lab profile new <name> [activity]   make one
--   /ag character lab profile set <name> <stat> <n>   weigh a stat (0 to 10)
--   /ag character lab profile use <name> | off        score gear with it, or not
--   /ag character lab profile delete <name>
-- Profiles are kept per character (at most GPR.MAX). With none in use
-- nothing changes. The activity starting points are suggestions, not facts.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GPR = {}
E.GearProfiles = GPR

GPR.MAX = 6
GPR.MAX_WEIGHT = 10

local function P(v) return E.Plain(v) end
local function ClassFile() local c = UnitClass and select(2, UnitClass("player")); return P(c) end

-- The stats a profile can weigh: words players type, and the game's keys.
GPR.STATS = {
    { word = "strength", key = "ITEM_MOD_STRENGTH_SHORT" },
    { word = "agility", key = "ITEM_MOD_AGILITY_SHORT" },
    { word = "stamina", key = "ITEM_MOD_STAMINA_SHORT" },
    { word = "intellect", key = "ITEM_MOD_INTELLECT_SHORT" },
    { word = "spirit", key = "ITEM_MOD_SPIRIT_SHORT" },
    { word = "attack power", key = "ITEM_MOD_ATTACK_POWER_SHORT" },
    { word = "spell power", key = "ITEM_MOD_SPELL_POWER_SHORT" },
    { word = "healing", key = "ITEM_MOD_HEALING_DONE_SHORT" },
    { word = "mana regen", key = "ITEM_MOD_MANA_REGENERATION_SHORT" },
    { word = "defense", key = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT" },
    { word = "hit", key = "ITEM_MOD_HIT_RATING_SHORT" },
    { word = "crit", key = "ITEM_MOD_CRIT_RATING_SHORT" },
    { word = "armor", key = "RESISTANCE0_NAME" },
    { word = "dps", key = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT" },
}
GPR.ALIASES = { str = "strength", agi = "agility", sta = "stamina", stam = "stamina", int = "intellect",
    spi = "spirit", ap = "attack power", sp = "spell power", ["spell damage"] = "spell power", heal = "healing",
    mp5 = "mana regen", def = "defense", damage = "dps" }

local KEY_OF, WORD_OF = {}, {}
for _, s in ipairs(GPR.STATS) do KEY_OF[s.word], WORD_OF[s.key] = s.key, s.word end
GPR.KEY_OF, GPR.WORD_OF = KEY_OF, WORD_OF

-- The stat key for a word, or nil. Pure.
function GPR.StatKey(word)
    word = tostring(word or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    return KEY_OF[GPR.ALIASES[word] or word]
end

GPR.ACTIVITIES = { "leveling", "tank", "healer", "damage", "pvp" }
GPR.ACTIVITY_LABEL = { leveling = L["leveling"], tank = L["tanking"], healer = L["healing"], damage = L["dealing damage"], pvp = L["player versus player"] }

local function Round(v) return math.floor(v * 20 + 0.5) / 20 end
local function Clamp(v) return math.max(0, math.min(GPR.MAX_WEIGHT, Round(v))) end

-- Starting weights for an activity, from the class's usual ones. Pure.
function GPR.Preset(base, activity)
    local w = {}
    for k, v in pairs(base or {}) do w[k] = v end
    local function Mul(word, m, floor) local k = KEY_OF[word]; w[k] = Clamp(math.max((w[k] or 0) * m, floor or 0)) end
    local function Set(word, v) w[KEY_OF[word]] = Clamp(v) end
    if activity == "tank" then
        Mul("stamina", 2, 1); Mul("armor", 3, 0.05); Mul("agility", 1, 0.5); Set("defense", 1.5)
    elseif activity == "healer" then
        Mul("intellect", 1.2, 1); Mul("spirit", 1.2, 0.6); Set("healing", 0.8); Set("mana regen", 1.5)
        Set("strength", 0); Set("agility", 0); Set("attack power", 0)
    elseif activity == "damage" then
        Set("hit", 1); Set("crit", 1); Mul("stamina", 0.7)
    elseif activity == "pvp" then
        Mul("stamina", 1.6, 0.8)
    end
    for k, v in pairs(w) do if v == 0 then w[k] = nil end end
    return w
end

---------------------------------------------------------------------------
-- The saved profiles
---------------------------------------------------------------------------
function GPR.Store()
    if type(AetherGuideCharDB) ~= "table" then return { list = {} } end
    local s = AetherGuideCharDB.gearProfiles
    if type(s) ~= "table" then s = { list = {} }; AetherGuideCharDB.gearProfiles = s end
    if type(s.list) ~= "table" then s.list = {} end
    return s
end

function GPR.Find(store, name)
    name = tostring(name or ""):lower()
    for i, p in ipairs(store.list) do if tostring(p.name):lower() == name then return p, i end end
end

-- New profile: the profile, or nil and why. Pure on the store.
function GPR.New(store, name, activity, class, base)
    name = tostring(name or ""):gsub("|", ""):match("^%s*(.-)%s*$"):sub(1, 20)
    if name == "" or name:find("%s") then return nil, "name" end
    if GPR.Find(store, name) then return nil, "exists" end
    if #store.list >= GPR.MAX then return nil, "full" end
    activity = activity and activity ~= "" and activity:lower() or "leveling"
    if not GPR.ACTIVITY_LABEL[activity] then return nil, "activity" end
    local p = { name = name, activity = activity, class = class, w = GPR.Preset(base, activity) }
    store.list[#store.list + 1] = p
    return p
end

-- Weigh one stat: true, or false and why. Pure on the profile.
function GPR.SetWeight(p, word, value)
    local key = GPR.StatKey(word)
    if not key then return false, "stat" end
    value = tonumber(value)
    if not value or value < 0 or value > GPR.MAX_WEIGHT then return false, "value" end
    value = Clamp(value)
    p.w[key] = value > 0 and value or nil
    return true
end

-- The weights scoring uses for a class, or nil for the usual ones.
function E:StatWeightsOverride(classFile)
    local o = GPR.forced
    if o then return o.class == classFile and o.w or nil end
    if type(AetherGuideCharDB) ~= "table" or type(AetherGuideCharDB.gearProfiles) ~= "table" then return nil end
    local s = AetherGuideCharDB.gearProfiles
    local p = s.active and GPR.Find({ list = type(s.list) == "table" and s.list or {} }, s.active)
    if not p or p.class ~= classFile or type(p.w) ~= "table" then return nil end
    return p.w
end

-- Score with a given profile for the length of fn (the lab's comparisons).
function GPR.With(p, fn)
    local before = GPR.forced
    GPR.forced = p
    local ok, a, b = pcall(fn)
    GPR.forced = before
    if not ok then error(a, 0) end
    return a, b
end

function GPR.Active()
    local s = GPR.Store()
    return s.active and GPR.Find(s, s.active) or nil
end

---------------------------------------------------------------------------
-- In words
---------------------------------------------------------------------------
-- "stamina 2, strength 1, ..." most first. Pure.
function GPR.WeightText(w)
    local list = {}
    for k, v in pairs(w or {}) do list[#list + 1] = { word = WORD_OF[k] or k, v = v } end
    table.sort(list, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.word < b.word end)
    local parts = {}
    for _, x in ipairs(list) do parts[#parts + 1] = ("%s %s"):format(L[x.word] or x.word, (("%.2f"):format(x.v):gsub("0+$", ""):gsub("%.$", ""))) end
    return #parts > 0 and table.concat(parts, ", ") or L["nothing weighed"]
end

function GPR.Lines(store, class)
    local out = {}
    if #store.list == 0 then
        out[1] = L["No scoring profiles yet. Gear is scored with your class's usual stat weights."]
        out[2] = (L["Your class's usual weights: %s"]):format(GPR.WeightText(E:ClassStatWeights(class)))
    end
    for _, p in ipairs(store.list) do
        local on = store.active and tostring(store.active):lower() == p.name:lower()
        local head = ("%s (%s)%s"):format(p.name, GPR.ACTIVITY_LABEL[p.activity] or p.activity, on and (" - " .. L["in use"]) or "")
        if p.class and p.class ~= class then head = head .. " - " .. L["made for another class"] end
        out[#out + 1] = head
        out[#out + 1] = "  " .. GPR.WeightText(p.w)
    end
    out[#out + 1] = L["/ag character lab profile new <name> [leveling||tank||healer||damage||pvp], set <name> <stat> <number>, use <name>, off, delete <name>"]
    return out
end

local WHY = {
    name = L["Give the profile a one-word name: /ag character lab profile new tank tank."],
    exists = L["There's a profile with that name already."],
    full = L["That's as many as there can be: delete one first."],
    activity = L["Activities: leveling, tank, healer, damage or pvp."],
    stat = L["Stats: strength, agility, stamina, intellect, spirit, attack power, spell power, healing, mana regen, defense, hit, crit, armor, dps."],
    value = L["Give a number from 0 to 10."],
}

local function Forget()
    local QF = E.QuestForecast
    if QF then QF.cache = {} end
end

function GPR.Command(arg)
    local CH = E.CharacterHub
    local word, rest = CH.Split(arg)
    local s, class = GPR.Store(), ClassFile()
    if word == "" or word == "list" then return CH.Show("GearProfiles", L["Scoring profiles"], GPR.Lines(s, class)) end
    if word == "off" then
        s.active = nil; Forget()
        return E:Print(L["Gear is scored with your class's usual stat weights again."])
    end
    local name, more = CH.Split(rest)
    if word == "new" then
        local p, why = GPR.New(s, name, more ~= "" and more or nil, class, E:ClassStatWeights(class))
        if not p then return E:Print(WHY[why]) end
        return E:Print((L["New scoring profile %s for %s: %s. It's a starting point: change a stat with /ag character lab profile set %s <stat> <number>, then /ag character lab profile use %s."]):format(
            p.name, GPR.ACTIVITY_LABEL[p.activity], GPR.WeightText(p.w), p.name, p.name))
    end
    local p, idx = GPR.Find(s, name)
    if not p then return E:Print((L["No scoring profile called %s."]):format(name)) end
    if word == "set" then
        local value = more:match("([%d%.]+)%s*$")
        local stat = value and more:sub(1, #more - #value):match("^%s*(.-)%s*$") or more
        local ok, why = GPR.SetWeight(p, stat, value)
        if not ok then return E:Print(WHY[why]) end
        if s.active == p.name then Forget() end
        return E:Print((L["%s: %s"]):format(p.name, GPR.WeightText(p.w)))
    elseif word == "use" then
        if p.class and p.class ~= class then return E:Print(L["That profile was made for another class."]) end
        s.active = p.name; Forget()
        return E:Print((L["Gear is scored with %s now: upgrade marks, reward picks and the lab all use it."]):format(p.name))
    elseif word == "delete" then
        table.remove(s.list, idx)
        if s.active and s.active:lower() == p.name:lower() then s.active = nil; Forget() end
        return E:Print((L["Scoring profile %s deleted."]):format(p.name))
    elseif word == "show" then
        return CH.Show("GearProfiles", L["Scoring profiles"], { p.name, "  " .. GPR.WeightText(p.w) })
    end
    E:Print(L["/ag character lab profile new <name> [leveling||tank||healer||damage||pvp], set <name> <stat> <number>, use <name>, off, delete <name>"])
end
