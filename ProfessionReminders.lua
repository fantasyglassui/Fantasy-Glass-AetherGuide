-- AetherGuide/ProfessionReminders.lua
-- Profession reminders (4.5):
--   * First Aid: when your First Aid reaches the most your rank allows
--     (75, 150, 225), say how to get the next rank: a First Aid trainer
--     (Journeyman), the book Expert First Aid - Under Wraps and who sells it
--     (Expert), or the Triage quest, which the quest data gives from level 35
--     (Artisan). Checked when you level up or your skills change; said once
--     per rank and character.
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
    key = "firstAidReminder", section = "other", default = true,
    label = "First Aid rank reminder",
    tooltip = "When your First Aid reaches the most your rank allows, say how to learn the next rank.",
})

local function P(v) return Engine.Plain(v) end
local function Say(text) print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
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

local events = CreateFrame("Frame")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
AetherGuide.SafeRegister(events, "SKILL_LINES_CHANGED")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
local pending = false
events:SetScript("OnEvent", Engine:Guard("professionReminders", function()
    if pending then return end
    pending = true
    local function Run() pending = false; PR:CheckFirstAid() end
    if C_Timer and C_Timer.After then C_Timer.After(2, Engine:Guard("professionReminders", Run)) else Run() end
end))
