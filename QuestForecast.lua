-- AetherGuide/QuestForecast.lua
-- Quest reward forecasting (6.0, 6011): what a quest will give you before
-- you take it, compared with what you wear.
--
-- The rewards come from your quest log when you have the quest, from the
-- quest giver's window while you read the quest (both exact), and otherwise
-- from the reward reference (AetherGuide_Rewards: possible items, marked as
-- maybe different). Each item is weighed with the gear advisor (Gear.lua:
-- the class stat weights the reward picker uses) against what you wear.
--   * Under a pickup step: "Reward: Tail Spike, +12% over your legs."
--   * When a quest giver offers a quest with an upgrade: one line in chat.
--   * Hovering a step adds the comparison to the reward preview.
--   * /ag questrewards [quest] lists every reward and how it compares.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local QF = {}
E.QuestForecast = QF

E:RegisterSetting({
    key = "rewardForecast", section = "quests", default = true,
    label = L["Reward forecast"],
    tooltip = L["Under a quest's pickup step, say when its reward is an upgrade over what you wear. /ag questrewards lists every reward and how it compares."],
})
E:RegisterSetting({
    key = "rewardForecastChat", section = "quests", default = true,
    label = L["Reward forecast when you read a quest"],
    tooltip = L["When a quest giver offers a quest whose reward is an upgrade for you, say so in chat before you take it."],
})

local function Plain(v) return E.Plain(v) end
local function Say(text) E:Print(text) end

QF.SLOT_NAMES = {
    [1] = L["head"], [2] = L["neck"], [3] = L["shoulders"], [5] = L["chest"], [6] = L["waist"], [7] = L["legs"],
    [8] = L["feet"], [9] = L["wrists"], [10] = L["hands"], [11] = L["ring"], [12] = L["ring"], [13] = L["trinket"],
    [14] = L["trinket"], [15] = L["back"], [16] = L["main hand"], [17] = L["off hand"], [18] = L["ranged slot"],
}

---------------------------------------------------------------------------
-- Weighing one item
---------------------------------------------------------------------------

-- look = { info(item) -> name, link, equipLoc; compare(link) -> Gear:Compare
-- result; canUse(link) -> true/false/nil }. Returns { item, name, link,
-- verdict, slot, gain, req }; verdict is "upgrade", "later", "same",
-- "notyou", "other" or "loading". Pure on look.
function QF.Judge(item, look)
    local name, link, equipLoc = look.info(item)
    local out = { item = item, name = name, link = link }
    if not link then out.verdict = "loading"; return out end
    if not equipLoc or equipLoc == "" or equipLoc == "INVTYPE_NON_EQUIP" or equipLoc == "INVTYPE_BAG"
        or equipLoc == "INVTYPE_AMMO" or equipLoc == "INVTYPE_QUIVER" or equipLoc == "INVTYPE_TABARD"
        or equipLoc == "INVTYPE_BODY" then
        out.verdict = "other"; return out
    end
    if look.canUse(link) == false then out.verdict = "notyou"; return out end
    local c = look.compare(link)
    if not c then out.verdict = "same"; return out end
    out.slot, out.gain, out.req = c.slot, c.gain, c.reqLevel
    out.replaces = c.replaces
    out.verdict = c.wearable and "upgrade" or "later"
    return out
end

local function Pct(g) return math.floor((tonumber(g) or 0) * 100 + 0.5) end

-- One judged item as words. Pure.
function QF.Text(j)
    local what = j.link or j.name or (L["item #%s"]):format(tostring(j.item))
    local slot = QF.SLOT_NAMES[j.slot or 0] or L["gear"]
    if j.verdict == "upgrade" then
        if not j.replaces then return (L["%s: fills your empty %s slot"]):format(what, slot) end
        return (L["%s: +%d%% over your %s"]):format(what, Pct(j.gain), slot)
    elseif j.verdict == "later" then
        return (L["%s: an upgrade for your %s from level %d"]):format(what, slot, tonumber(j.req) or 0)
    elseif j.verdict == "same" then
        return (L["%s: no better than what you wear"]):format(what)
    elseif j.verdict == "notyou" then
        return (L["%s: not for your class"]):format(what)
    elseif j.verdict == "loading" then
        return (L["%s: still loading"]):format(what)
    end
    return what
end

-- The best upgrade among judged items, or nil. Pure.
function QF.Best(list)
    local best
    for _, j in ipairs(list) do
        if j.verdict == "upgrade" and (not best or (j.gain or 0) > (best.gain or 0)) then best = j end
    end
    return best
end

local function ItemInfo(item)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return nil end
    local name, link, _, _, _, _, _, _, equipLoc = get(item)
    if not link and C_Item and C_Item.RequestLoadItemDataByID and tonumber(item) then
        pcall(C_Item.RequestLoadItemDataByID, tonumber(item))
    end
    return Plain(name), Plain(link), Plain(equipLoc)
end

QF.look = {
    info = ItemInfo,
    compare = function(link) return E.Gear and E.Gear.Compare and E.Gear:Compare(link) or nil end,
    canUse = function(link)
        local classFile = UnitClass and select(2, UnitClass("player"))
        local level = math.max(tonumber(Plain(UnitLevel and UnitLevel("player"))) or 1, E.knownLevel or 0)
        if not (classFile and E.CanClassUseItem) then return nil end
        return E:CanClassUseItem(link, classFile, level)
    end,
}

---------------------------------------------------------------------------
-- Where the rewards come from
---------------------------------------------------------------------------

-- From your quest log: { choices = {links}, items = {links}, money } or nil.
function QF.FromLog(q)
    if not (GetQuestLogIndexByID and SelectQuestLogEntry and GetQuestLogItemLink) then return nil end
    local idx = tonumber(Plain(GetQuestLogIndexByID(q)))
    if not idx or idx <= 0 then return nil end
    local before = GetQuestLogSelection and GetQuestLogSelection()
    SelectQuestLogEntry(idx)
    local r = { choices = {}, items = {}, money = tonumber(Plain(GetQuestLogRewardMoney and GetQuestLogRewardMoney())) or 0, exact = true }
    for i = 1, tonumber(Plain(GetNumQuestLogChoices and GetNumQuestLogChoices())) or 0 do
        local link = Plain(GetQuestLogItemLink("choice", i))
        if link then r.choices[#r.choices + 1] = link end
    end
    for i = 1, tonumber(Plain(GetNumQuestLogRewards and GetNumQuestLogRewards())) or 0 do
        local link = Plain(GetQuestLogItemLink("reward", i))
        if link then r.items[#r.items + 1] = link end
    end
    if before and before > 0 then SelectQuestLogEntry(before) end
    return r
end

-- From the quest giver's window (the quest you're reading).
function QF.FromWindow()
    if not GetQuestItemLink then return nil end
    local r = { choices = {}, items = {}, money = tonumber(Plain(GetRewardMoney and GetRewardMoney())) or 0, exact = true }
    for i = 1, tonumber(Plain(GetNumQuestChoices and GetNumQuestChoices())) or 0 do
        local link = Plain(GetQuestItemLink("choice", i))
        if link then r.choices[#r.choices + 1] = link end
    end
    for i = 1, tonumber(Plain(GetNumQuestRewards and GetNumQuestRewards())) or 0 do
        local link = Plain(GetQuestItemLink("reward", i))
        if link then r.items[#r.items + 1] = link end
    end
    return r
end

-- From the reward reference: possible items, not a promise.
function QF.FromData(q)
    local RP = E.RewardPreview
    local ids = RP and RP.FromData and RP:FromData(q)
    if not ids then return nil end
    local r = { choices = {}, items = {}, money = 0, exact = false }
    for _, id in ipairs(ids) do r.choices[#r.choices + 1] = id end
    return r
end

-- Every reward of a quest, weighed: { exact, choices = {judged}, items =
-- {judged}, money } or nil when nothing is known.
QF.CACHE_SECONDS = 10
QF.cache = {}
function QF:Forecast(q)
    q = tonumber(q)
    if not q or q <= 0 then return nil end
    local now = GetTime and GetTime() or 0
    local c = self.cache[q]
    if c and now - c.at < QF.CACHE_SECONDS then return c.f or nil end
    local r = QF.FromLog(q) or QF.FromData(q)
    local f = r and QF.Weigh(r, self.look) or false
    -- Items still loading are asked again next time.
    local loading = false
    for _, j in ipairs(f and f.choices or {}) do if j.verdict == "loading" then loading = true end end
    for _, j in ipairs(f and f.items or {}) do if j.verdict == "loading" then loading = true end end
    if not loading then E.BoundedSet(self.cache, q, { at = now, f = f }, 256) end
    return f or nil
end
local function Forget() QF.cache = {} end
E:OnGameEvent("PLAYER_EQUIPMENT_CHANGED", "QuestForecast", Forget)
E:OnGameEvent("PLAYER_LEVEL_UP", "QuestForecast", Forget)
E:OnGameEvent("QUEST_ACCEPTED", "QuestForecast", Forget)
E:RegisterCallback("ROUTE_CACHES_STALE", function(reason) if reason ~= "step" and reason ~= "zone" then Forget() end end)

function QF.Weigh(r, look)
    local out = { exact = r.exact, money = r.money, choices = {}, items = {} }
    for _, it in ipairs(r.choices) do out.choices[#out.choices + 1] = QF.Judge(it, look) end
    for _, it in ipairs(r.items) do out.items[#out.items + 1] = QF.Judge(it, look) end
    return out
end

local function All(f)
    local all = {}
    for _, j in ipairs(f.choices) do all[#all + 1] = j end
    for _, j in ipairs(f.items) do all[#all + 1] = j end
    return all
end

-- The slot a quest's reward would upgrade, as words, or nil (for the hidden
-- quest reasons).
function QF:UpgradeSlot(q)
    local f = self:Forecast(q)
    local best = f and QF.Best(All(f))
    return best and (QF.SLOT_NAMES[best.slot or 0] or L["gear"]) or nil
end

-- The line under a pickup step, or nil.
function QF:Line(step)
    if not E:GetSetting("rewardForecast") or type(step) ~= "table" or step.action ~= "ACCEPT" then return nil end
    local f = self:Forecast(step.questId)
    local best = f and QF.Best(All(f))
    if not best then return nil end
    local text = (L["Reward: %s."]):format(QF.Text(best))
    if not f.exact then text = text .. " " .. L["(from our data, may differ)"] end
    return E:ColorText("success", text)
end
E:RegisterNoteLine("rewardForecast", function(step) return QF:Line(step) end, 73)

-- Extra lines for the step tooltip's reward preview: { {text, r, g, b} }.
function QF:TooltipLines(q)
    if not E:GetSetting("rewardForecast") then return {} end
    local f = self:Forecast(q)
    local out = {}
    for _, j in ipairs(f and All(f) or {}) do
        if j.verdict == "upgrade" or j.verdict == "later" then
            out[#out + 1] = { QF.Text(j), 0.4, 1, 0.6 }
        end
    end
    return out
end

---------------------------------------------------------------------------
-- /ag questrewards and the quest giver's window
---------------------------------------------------------------------------
local function PrintForecast(q, f)
    Say((L["Rewards for %s%s:"]):format(E:QuestTitle(q) or ("#" .. q), f.exact and "" or (" " .. L["(from our data, may differ)"])))
    if #f.choices > 0 then
        AetherGuide.Out("  " .. (not f.exact and L["Possible items:"] or #f.choices > 1 and L["Choose one:"] or L["Items:"]))
        for _, j in ipairs(f.choices) do AetherGuide.Out("    " .. QF.Text(j)) end
    end
    if #f.items > 0 then
        AetherGuide.Out("  " .. L["You also get:"])
        for _, j in ipairs(f.items) do AetherGuide.Out("    " .. QF.Text(j)) end
    end
    if (f.money or 0) > 0 and E.Guidance and E.Guidance.Money then AetherGuide.Out("  " .. (L["Money: %s"]):format(E.Guidance.Money(f.money))) end
    if #f.choices + #f.items == 0 then AetherGuide.Out("  " .. L["No item reward."]) end
end

E:RegisterSlash("questrewards", function(rest)
    -- 7.0 (7016): /ag questrewards chains, chains that lead to an upgrade.
    if tostring(rest or ""):match("^%s*chains?%s*$") and E.QuestRewardChains then return E.QuestRewardChains:Print() end
    local QI = E.QuestIntel
    local q = QI and (QI.FindQuest(rest) or QI.StepQuest())
    if not q then return Say(L["Name a quest: /ag questrewards <quest name or id>."]) end
    local f = QF:Forecast(q)
    if not f then return Say((L["We don't know the rewards of %s."]):format(E:QuestTitle(q) or ("#" .. q))) end
    PrintForecast(q, f)
end, L["what a quest's rewards are and how they compare with what you wear"])

-- The chat line when a quest giver offers a quest with an upgrade, or nil.
function QF:OfferLine(f)
    local best = f and QF.Best(All(f))
    if not best then return nil end
    return (L["This quest's reward is an upgrade: %s."]):format(QF.Text(best))
end

E:OnGameEvent("QUEST_DETAIL", "QuestForecast", function()
    if not E:GetSetting("rewardForecastChat") then return end
    local r = QF.FromWindow()
    if not r then return end
    local line = QF:OfferLine(QF.Weigh(r, QF.look))
    if line then Say(line) end
end)
