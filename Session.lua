-- AetherGuide/Session.lua
-- Small extras for each play session (roadmap, 4.0):
--   * Loot tracker: /ag loot shows what you've looted this session, what it
--     sells for at a vendor, the money you picked up, and gold an hour.
--   * Milestones: a small note the first time you reach a level step (10,
--     20 ... 60), take a flight, enter a dungeon or hand in 100 quests.
--     /ag milestones lists the ones you have.
--   * Daily tip: one short tip on your first login of the day.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local S = {}
Engine.Session = S

Engine:RegisterSetting({
    key = "milestones", section = "other", default = true,
    label = "Milestones",
    tooltip = "A short note in chat the first time you reach a milestone, like level 20 or your first dungeon.",
})
Engine:RegisterSetting({
    key = "dailyTip", section = "other", default = true,
    label = "Daily tip",
    tooltip = "One short AetherGuide tip on your first login of the day.",
})

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local clock = function() return (Engine.Away and Engine.Away.Clock or GetTime or os.clock)() end
local function Money(c)
    if Engine.Alts and Engine.Alts.FormatMoney then return Engine.Alts.FormatMoney(c) end
    return tostring(c) .. "c"
end

---------------------------------------------------------------------------
-- Loot tracker
---------------------------------------------------------------------------
S.loot = { items = {}, value = 0, money = 0, started = nil }

-- An item link and count out of a "You receive loot" line. Pure.
-- pattern: the game's LOOT_ITEM_SELF / LOOT_ITEM_SELF_MULTIPLE with %s / %d.
function S.ParseLoot(msg, single, multiple)
    local function toPattern(fmt)
        local p = fmt:gsub("([%%%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
        p = p:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
        return "^" .. p .. "$"
    end
    if multiple then
        local link, n = msg:match(toPattern(multiple))
        if link then return link, tonumber(n) or 1 end
    end
    if single then
        local link = msg:match(toPattern(single))
        if link then return link, 1 end
    end
    return nil
end

-- Copper in a money line like "You loot 1 Gold, 2 Silver, 3 Copper". Pure.
function S.ParseMoney(msg)
    local total = 0
    local g = msg:match("(%d+)%s*" .. (GOLD_AMOUNT and GOLD_AMOUNT:match("%%d%s*(.+)") or "Gold"))
    local s = msg:match("(%d+)%s*" .. (SILVER_AMOUNT and SILVER_AMOUNT:match("%%d%s*(.+)") or "Silver"))
    local c = msg:match("(%d+)%s*" .. (COPPER_AMOUNT and COPPER_AMOUNT:match("%%d%s*(.+)") or "Copper"))
    total = (tonumber(g) or 0) * 10000 + (tonumber(s) or 0) * 100 + (tonumber(c) or 0)
    return total
end

local function SellPrice(link)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return 0 end
    local info = { get(link) }
    return tonumber(info[11]) or 0
end

function S:AddLoot(link, count)
    self.loot.started = self.loot.started or clock()
    local name = link:match("%[(.-)%]") or link
    local it = self.loot.items[name] or { count = 0, link = link }
    it.count = it.count + count
    self.loot.items[name] = it
    self.loot.value = self.loot.value + SellPrice(link) * count
end

function S:AddMoney(copper)
    self.loot.started = self.loot.started or clock()
    self.loot.money = self.loot.money + copper
end

function S:GoldPerHour()
    local started = self.loot.started
    if not started then return nil end
    local seconds = clock() - started
    if seconds < 300 then return nil end
    return (self.loot.value + self.loot.money) * 3600 / seconds
end

Engine:RegisterSlash("loot", function(rest)
    if (rest or ""):lower():match("^reset") then
        S.loot = { items = {}, value = 0, money = 0 }
        return Say(L["loot tracker cleared."])
    end
    local n = 0
    for _ in pairs(S.loot.items) do n = n + 1 end
    Say((L["this session: %d kinds of items worth %s at a vendor, and %s in coins."]):format(n, Money(S.loot.value), Money(S.loot.money)))
    local rate = S:GoldPerHour()
    if rate then AetherGuide.Out("  " .. (L["About %s an hour."]):format(Money(rate))) end
    local list = {}
    for name, it in pairs(S.loot.items) do list[#list + 1] = { name = name, it = it } end
    table.sort(list, function(a, b) return a.it.count > b.it.count end)
    for i = 1, math.min(8, #list) do AetherGuide.Out(("  %dx %s"):format(list[i].it.count, list[i].it.link)) end
end, L["what you've looted this session and gold an hour (/ag loot reset clears it)"])

---------------------------------------------------------------------------
-- Milestones
---------------------------------------------------------------------------
S.MILESTONES = {
    level10 = "Level 10", level20 = "Level 20", level30 = "Level 30", level40 = "Level 40",
    level50 = "Level 50", level60 = "Level 60", flight = "Your first flight",
    dungeon = "Your first dungeon", quests100 = "100 quests handed in",
}
S.ORDER = { "level10", "level20", "level30", "level40", "level50", "level60", "flight", "dungeon", "quests100" }

local function Got()
    if not AetherGuideCharDB then return {} end
    AetherGuideCharDB.milestones = AetherGuideCharDB.milestones or {}
    return AetherGuideCharDB.milestones
end

-- Returns true the first time a milestone is reached. quiet: note it without
-- a chat line (the level-up card already says the level).
function S:Reach(id, quiet)
    local got = Got()
    if got[id] or not S.MILESTONES[id] then return false end
    got[id] = (time and time()) or 0
    if Engine:GetSetting("milestones") and not quiet then
        Say((L["milestone: %s!"]):format(L[S.MILESTONES[id]]))
    end
    return true
end

function S:CheckLevel(level)
    local quiet = Engine:GetSetting("levelUpCard") == true
    for _, l in ipairs({ 10, 20, 30, 40, 50, 60 }) do
        if level >= l then self:Reach("level" .. l, quiet) end
    end
end

Engine:RegisterSlash("milestones", function()
    local got, any = Got(), false
    Say(L["your milestones:"])
    for _, id in ipairs(S.ORDER) do
        if got[id] then any = true; AetherGuide.Out("  " .. L[S.MILESTONES[id]]) end
    end
    if not any then AetherGuide.Out("  " .. L["None yet. They come as you play."]) end
end, L["the milestones this character has reached"])

---------------------------------------------------------------------------
-- Daily tip
---------------------------------------------------------------------------
S.TIPS = {
    "Right-click a step in the step list to see why it was skipped or ticked off.",
    "/ag alts shows every character: level, gold, professions and their step.",
    "/ag note <text> puts your own note on a step.",
    "/ag pause stops the guide moving on until you type it again.",
    "Right-click a guide in the guide menu to make it a favorite.",
    "Set a key for \"Target a quest monster\" in Key Bindings, under AetherGuide.",
    "/ag goal 30 shows how long level 30 should take at your pace.",
    "/ag settings export gives you your settings as text to keep or share.",
    "Right-click the minimap button for a menu of common actions.",
    "/ag why explains the step you're on and the ones passed just before it.",
}

-- Today's tip, the same one all day. Pure: day number.
function S.TipFor(day) return S.TIPS[(day % #S.TIPS) + 1] end

function S:MaybeTip()
    if not Engine:GetSetting("dailyTip") or not AetherGuideDB then return end
    local day = math.floor(((time and time()) or 0) / 86400)
    if AetherGuideDB.lastTipDay == day then return end
    local first = AetherGuideDB.lastTipDay == nil
    AetherGuideDB.lastTipDay = day
    -- The very first login has the welcome to read; tips start the next day.
    if first then return end
    Say((L["tip: %s"]):format(L[S.TipFor(day)]))
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = AetherGuide:EventFrame("Session")
for _, e in ipairs({ "CHAT_MSG_LOOT", "CHAT_MSG_MONEY", "PLAYER_LEVEL_UP", "PLAYER_ENTERING_WORLD", "PLAYER_CONTROL_LOST", "QUEST_TURNED_IN" }) do
    AetherGuide.SafeRegister(events, e)
end
local tipped = false
events:SetScript("OnEvent", Engine:Guard("session", function(_, event, a)
    if event == "CHAT_MSG_LOOT" and type(a) == "string" then
        local link, n = S.ParseLoot(a, LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE)
        if link then S:AddLoot(link, n) end
    elseif event == "CHAT_MSG_MONEY" and type(a) == "string" then
        local c = S.ParseMoney(a)
        if c > 0 then S:AddMoney(c) end
    elseif event == "PLAYER_LEVEL_UP" then
        S:CheckLevel(tonumber(a) or 0)
    elseif event == "PLAYER_CONTROL_LOST" then
        if C_Timer and C_Timer.After then
            C_Timer.After(1, function() if UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player")) then S:Reach("flight") end end)
        end
    elseif event == "QUEST_TURNED_IN" then
        local done = Engine.completedQuests
        local n = 0
        for _ in pairs(done or {}) do n = n + 1 end
        if n >= 100 then S:Reach("quests100") end
    elseif event == "PLAYER_ENTERING_WORLD" then
        if IsInInstance then
            local inside, kind = IsInInstance()
            if inside and kind == "party" then S:Reach("dungeon") end
        end
        if not tipped then tipped = true; S:MaybeTip() end
    end
end))
