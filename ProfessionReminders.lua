-- AetherGuide/ProfessionReminders.lua
-- Profession reminders (4.5):
--   * First Aid: when your First Aid reaches the most your rank allows
--     (75, 150, 225), say how to get the next rank: a First Aid trainer
--     (Journeyman), the book Expert First Aid - Under Wraps and who sells it
--     (Expert), or the Triage quest, which the quest data gives from level 35
--     (Artisan). Checked when you level up or your skills change; said once
--     per rank and character.
--   * Professions on the way: when you pass within 60 yards of a trainer for
--     a profession you have while that profession is at the most your rank
--     allows (so you need training), say so once per trainer and session.
--     Trainers come from the reference data (AetherGuide_Services); which
--     profession they teach is read from their title.
-- The book, its sellers and the quest's level come from the data
-- (QuestieDB); names are shown in your language when the game has them.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local PR = {}
Engine.ProfessionReminders = PR

PR.BOOK = 16084                    -- Expert First Aid - Under Wraps
PR.BOOK_SELLERS = { 2805, 13476 }  -- its vendors in the data
PR.TRIAGE_LEVEL = 35               -- the Triage quests' minimum level in the data

Engine:RegisterSetting({
    key = "firstAidReminder", section = "professions", default = true,
    label = "First Aid rank reminder",
    tooltip = "When your First Aid reaches the most your rank allows, say how to learn the next rank.",
})

Engine:RegisterSetting({
    key = "professionTrainerNearby", section = "professions", default = true,
    label = "Say when you pass a trainer you need",
    tooltip = "When you pass a trainer for one of your professions and that profession is at the most your rank allows, say so in chat.",
})

local function P(v) return Engine.Plain(v) end
local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Level() return P(UnitLevel and UnitLevel("player")) or 1 end

local function Told(key)
    local db = AetherGuideCharDB
    local t = db and (type(db.professionReminders) == "table" and db.professionReminders) or PR.mem
    if not t then
        t = {}
        if db then db.professionReminders = t else PR.mem = t end
    end
    return t
end
PR.Told = Told

-- What to do next at this rank and cap. Pure: returns a kind or nil.
-- "trainer" (Journeyman), "book" (Expert), "triage" (Artisan), "wait" (too low for Triage).
function PR.FirstAidNext(rank, cap, level)
    rank, cap = tonumber(rank), tonumber(cap)
    if not rank or not cap or rank < cap then return nil end
    if cap == 75 then return "trainer" end
    if cap == 150 then return "book" end
    if cap == 225 then return (tonumber(level) or 1) >= PR.TRIAGE_LEVEL and "triage" or "wait" end
    return nil
end

local function BookName()
    local get = (C_Item and C_Item.GetItemNameByID) or nil
    local name = get and P(get(PR.BOOK))
    if not name and GetItemInfo then name = P(GetItemInfo(PR.BOOK)) end
    return name or "Expert First Aid - Under Wraps"
end

local function Sellers()
    local R = Engine.ReferenceWorld
    local G = Engine.Guidance
    if not (R and R.NPC) or (G and G.InCombat and G.InCombat()) then return nil end
    local names = {}
    for _, id in ipairs(PR.BOOK_SELLERS) do
        local ok, npc = pcall(R.NPC, R, id)
        if ok and npc and npc.name then names[#names + 1] = npc.name end
    end
    return #names > 0 and table.concat(names, L[" or "]) or nil
end

function PR:FirstAidText(kind)
    if kind == "trainer" then
        return L["your First Aid is at 75, the most an Apprentice can reach. A First Aid trainer teaches Journeyman."]
    elseif kind == "book" then
        local who = Sellers()
        if who then
            return (L["your First Aid is at 150, the most a Journeyman can reach. Expert comes from the book %s, sold by %s."]):format(BookName(), who)
        end
        return (L["your First Aid is at 150, the most a Journeyman can reach. Expert comes from the book %s."]):format(BookName())
    elseif kind == "triage" then
        return L["your First Aid is at 225, the most an Expert can reach. Artisan comes from the Triage quest (start with the Trauma quest in a capital)."]
    end
    return nil
end

function PR:CheckFirstAid()
    if not Engine:GetSetting("firstAidReminder") then return nil end
    local B = Engine.Branches
    if not (B and B.ReadProfessions) then return nil end
    B:ReadProfessions()
    local rank, cap = B:GetProfessionSkill("First Aid"), B:GetProfessionCap("First Aid")
    local kind = PR.FirstAidNext(rank, cap, Level())
    if not kind or kind == "wait" then return nil end
    local told = Told()
    local key = "firstAid:" .. tostring(cap)
    if told[key] then return nil end
    local text = self:FirstAidText(kind)
    if not text then return nil end
    told[key] = true
    Say(text)
    return kind
end

local events = AetherGuide:EventFrame("ProfessionReminders")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
AetherGuide.SafeRegister(events, "SKILL_LINES_CHANGED")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
local pending = false
events:SetScript("OnEvent", Engine:Guard("professionReminders", function()
    if pending then return end
    pending = true
    PR.read = nil -- skills may have changed: read them again before the next trainer check
    local function Run() pending = false; PR:CheckFirstAid() end
    if C_Timer and C_Timer.After then C_Timer.After(2, Engine:Guard("professionReminders", Run)) else Run() end
end))

---------------------------------------------------------------------------
-- Trainers on the way
---------------------------------------------------------------------------
PR.NEAR = 60       -- yards
PR.EVERY = 5       -- seconds between looks
PR.passed = {}     -- trainer npc id -> true (this session)

-- Words in a trainer's title (the data is in English) -> profession.
PR.TITLES = {
    { "alchem", "Alchemy" }, { "blacksmith", "Blacksmithing" }, { "armorsmith", "Blacksmithing" },
    { "weaponsmith", "Blacksmithing" }, { "enchant", "Enchanting" }, { "engineer", "Engineering" },
    { "herbalis", "Herbalism" }, { "leatherwork", "Leatherworking" }, { "leathercraft", "Leatherworking" },
    { "miner", "Mining" }, { "mining", "Mining" }, { "skinner", "Skinning" }, { "skinning", "Skinning" },
    { "tailor", "Tailoring" }, { "first aid", "First Aid" }, { "physician", "First Aid" },
    { "trauma surgeon", "First Aid" }, { "cook", "Cooking" }, { "fisherm", "Fishing" }, { "fishing", "Fishing" },
}

-- The profession a trainer's title is for, or nil. Pure.
function PR.TitleProfession(title)
    if type(title) ~= "string" then return nil end
    local t = title:lower()
    if t:find("riding", 1, true) or t:find("pet trainer", 1, true) then return nil end
    for _, e in ipairs(PR.TITLES) do
        if t:find(e[1], 1, true) then return e[2] end
    end
    return nil
end

local function WorldPos(mid, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and mid and x and y) then return nil end
    local v = CreateVector2D and CreateVector2D(x, y) or { x = x, y = y }
    local cont, world = C_Map.GetWorldPosFromMapPos(mid, v)
    if not world then return nil end
    return cont, P(world.x), P(world.y)
end

-- Trainers near you that you need: { { id, name, profession, rank, cap } }.
function PR:TrainersNear()
    local R = Engine.ReferenceWorld
    local B = Engine.Branches
    if not (R and R.Services and R.PlayerPoint and B) then return {} end
    local mid, px, py = R:PlayerPoint()
    if not mid then return {} end
    local pc, wx, wy = WorldPos(mid, px, py)
    if not wx then return {} end
    local side = UnitFactionGroup and P(UnitFactionGroup("player")) or nil
    local out = {}
    for _, s in ipairs(R:Services(mid, "trainer", side) or {}) do
        local prof = PR.TitleProfession(s[7])
        if prof and not PR.passed[s[1]] then
            local rank, cap = B:GetProfessionSkill(prof), B:GetProfessionCap(prof)
            if rank and cap and rank >= cap and cap < 300 then
                local c, tx, ty = WorldPos(mid, s[5] / 100, s[6] / 100)
                if tx and c == pc and math.sqrt((tx - wx) ^ 2 + (ty - wy) ^ 2) <= PR.NEAR then
                    out[#out + 1] = { id = s[1], name = s[2], title = s[7], profession = prof, rank = rank, cap = cap }
                end
            end
        end
    end
    return out
end

function PR:CheckTrainers()
    if not Engine:GetSetting("professionTrainerNearby") then return {} end
    local G = Engine.Guidance
    if (G and G.InCombat and G.InCombat()) or (UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player"))) then return {} end
    local found = self:TrainersNear()
    for _, t in ipairs(found) do
        PR.passed[t.id] = true
        local shown = L[t.profession] or t.profession
        Say((L["%s (%s) is nearby, and your %s is at %d of %d: time to train the next rank?"]):format(t.name, t.title,
            shown, t.rank, t.cap))
    end
    return found
end

Engine:RegisterNavigationTask("professionTrainers", PR.EVERY, function()
    return Engine:GetSetting("professionTrainerNearby") and true or false
end, function()
    if Engine.Branches and Engine.Branches.ReadProfessions and not PR.read then
        PR.read = true
        Engine.Branches:ReadProfessions()
    end
    local R = Engine.ReferenceWorld
    if R and R.DataReady and not R:DataReady("services") then return end
    PR:CheckTrainers()
end)
