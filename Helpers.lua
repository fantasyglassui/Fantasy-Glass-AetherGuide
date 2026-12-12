-- AetherGuide/Helpers.lua
-- Help when you might be stuck (roadmap, 4.0):
--   * Stuck helper: if you've been on the same step for a long while without
--     getting closer, a line under it offers what to do next (why it's
--     waiting, skip, or the bug report).
--   * Auction search for buy steps: at the auction house, when the step asks
--     you to buy an item, /ag ah (or the line under the step) searches for it.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Hp = {}
Engine.Helpers = Hp

Hp.STUCK_AFTER = 600   -- seconds on one step
Hp.CLOSER = 25         -- yards: getting this much closer counts as progress

Engine:RegisterSetting({
    key = "stuckHelper", section = "quests", default = true,
    label = "Help when a step takes long",
    tooltip = "If you've been on the same step for ten minutes without getting closer, say what you can do next.",
})

local clock = function() return (Engine.Away and Engine.Away.Clock or GetTime or os.clock)() end

---------------------------------------------------------------------------
-- Stuck helper
---------------------------------------------------------------------------
Hp.watch = nil -- { key, since, best }

-- Has the player been stuck? Pure: watch state, now, current distance.
-- Returns the new state and whether it counts as stuck.
function Hp.Track(watch, key, now, dist)
    if not watch or watch.key ~= key then
        return { key = key, since = now, best = dist }, false
    end
    if dist and (not watch.best or dist < watch.best - Hp.CLOSER) then
        watch.best, watch.since = dist, now
    end
    return watch, (now - watch.since) >= Hp.STUCK_AFTER
end

function Hp:StuckLine(step, guide, idx)
    if not Engine:GetSetting("stuckHelper") or not (step and guide) then return nil end
    if Engine.IsPaused and Engine:IsPaused() then return nil end
    if step.action == "GRIND" or (Engine.Adaptive and Engine.Adaptive:IsAction(step.action)) then return nil end
    local key = guide.id .. ":" .. tostring(idx)
    local stuck
    self.watch, stuck = Hp.Track(self.watch, key, clock(), Engine:GetDistanceToStep(step))
    if not stuck then return nil end
    return AetherGuide:ThemeText(L["|cffffd966Taking a while?|r |cffffd966/ag why|r says what this step waits for, |cffffd966Skip|r moves on, and |cffffd966/ag bug|r tells us if it's wrong."])
end

Engine:RegisterNoteLine("stuck", function(step, guide, idx) return Hp:StuckLine(step, guide, idx) end, 95)

---------------------------------------------------------------------------
-- Auction search for buy steps
---------------------------------------------------------------------------
Hp.atAuction = false

function Hp:BuyItemName(step)
    if not (step and step.action == "BUY" and step.itemId) then return nil end
    local name = Engine.ItemName and Engine:ItemName(step.itemId)
    if type(name) == "string" and name ~= "" and not name:find("^item #") then return name end
    return nil
end

-- Search the auction house for a name, on old and new auction UIs.
function Hp:Search(name)
    if not name then return false end
    if BrowseName and BrowseName.SetText and AuctionFrameBrowse_Search then
        BrowseName:SetText(name)
        AuctionFrameBrowse_Search()
        return true
    end
    local search = AuctionHouseFrame and AuctionHouseFrame.SearchBar
    if search and search.SearchBox and search.SearchBox.SetText and search.StartSearch then
        search.SearchBox:SetText(name)
        search:StartSearch()
        return true
    end
    if QueryAuctionItems then
        QueryAuctionItems(name)
        return true
    end
    return false
end

function Hp:AuctionLine(step)
    if not self.atAuction then return nil end
    local name = self:BuyItemName(step)
    if not name then return nil end
    return AetherGuide:ThemeText("|cff7fd1ff") .. (L["At the auction house: type /ag ah to search for %s."]):format(name) .. "|r"
end

Engine:RegisterNoteLine("auction", function(step) return Hp:AuctionLine(step) end, 4)

Engine:RegisterSlash("ah", function()
    local step = Engine:GetActiveStep()
    local name = Hp:BuyItemName(step)
    local say = function(t) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. t) end
    if not name then return say(L["the step you're on doesn't ask you to buy anything."]) end
    if not Hp.atAuction then return say((L["open the auction house first, then type /ag ah to search for %s."]):format(name)) end
    if not Hp:Search(name) then say((L["couldn't search here; look for %s yourself."]):format(name)) end
end, L["at the auction house, search for the item the step asks you to buy"])

local events = AetherGuide:EventFrame("Helpers")
AetherGuide.SafeRegister(events, "AUCTION_HOUSE_SHOW")
AetherGuide.SafeRegister(events, "AUCTION_HOUSE_CLOSED")
events:SetScript("OnEvent", Engine:Guard("helpers", function(_, event)
    Hp.atAuction = event == "AUCTION_HOUSE_SHOW"
end))

---------------------------------------------------------------------------
-- Hearthstone bind advice (4.0): when you're at an innkeeper the route binds
-- your hearthstone at later, and you aren't bound there yet, say so, so you
-- can bind now and save a trip.
---------------------------------------------------------------------------
Hp.BIND_NEAR = 30 -- yards from the route's bind spot

Engine:RegisterSetting({
    key = "bindAdvice", section = "travel", default = true,
    label = "Hearthstone bind advice",
    tooltip = "When you're at an inn the route binds your hearthstone at later, say so, so you can bind it now.",
})

-- The next bind step ahead of idx that you're close to, or nil.
function Hp:BindAhead(guide, idx)
    if not guide then return nil end
    for i = (idx or 1) + 1, math.min(#guide.steps, (idx or 1) + 60) do
        local s = guide.steps[i]
        if s.action == "HEARTH" and s.hearth == "SET" and Engine:IsStepApplicable(s) then
            local d = Engine:GetDistanceToStep(s)
            if d and d <= Hp.BIND_NEAR then return s, i end
            return nil
        end
    end
    return nil
end

function Hp:BindLine(step, guide, idx)
    if not Engine:GetSetting("bindAdvice") or not guide or (step and step.action == "HEARTH") then return nil end
    local s, i = self:BindAhead(guide, idx)
    if not s then return nil end
    -- Already bound here? The game names your home by its subzone (the inn's town).
    local bound = GetBindLocation and GetBindLocation()
    local here = GetSubZoneText and GetSubZoneText()
    if bound and here and here ~= "" and bound == here then return nil end
    return AetherGuide:ThemeText("|cff7fd1ff") .. (L["The route makes this inn your home later (step %d). Bind your hearthstone now to save the trip."]):format(i) .. "|r"
end

Engine:RegisterNoteLine("bindAdvice", function(step, guide, idx) return Hp:BindLine(step, guide, idx) end, 72)

---------------------------------------------------------------------------
-- Quest log in route order (4.0): the game doesn't let add-ons reorder its
-- quest log, so /ag order lists the quests you have in the order the route
-- will finish them, with where each is next done, and the ones it won't.
---------------------------------------------------------------------------
-- quests = { [id] = title }. Returns { { id, title, idx, action } ... } in
-- route order, and the ids the route doesn't finish. Pure.
function Hp.RouteOrder(guide, quests, fromIdx)
    local ordered, seen = {}, {}
    for i = math.max(1, fromIdx or 1), #(guide and guide.steps or {}) do
        local s = guide.steps[i]
        local q = s.questId
        if q and quests[q] and not seen[q] and (s.action == "COMPLETE" or s.action == "TURNIN") and Engine:IsStepApplicable(s) then
            seen[q] = true
            ordered[#ordered + 1] = { id = q, title = quests[q], idx = i, action = s.action }
        end
    end
    local rest = {}
    for q, title in pairs(quests) do if not seen[q] then rest[#rest + 1] = { id = q, title = title } end end
    table.sort(rest, function(a, b) return tostring(a.title) < tostring(b.title) end)
    return ordered, rest
end

function Hp:QuestLog()
    local out = {}
    local num = C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetNumQuestLogEntries()
        or (GetNumQuestLogEntries and GetNumQuestLogEntries()) or 0
    for i = 1, num do
        if C_QuestLog and C_QuestLog.GetInfo then
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.questID then out[info.questID] = info.title end
        elseif GetQuestLogTitle then
            local title, _, _, isHeader, _, _, _, id = GetQuestLogTitle(i)
            if id and not isHeader then out[id] = title end
        end
    end
    return out
end

Engine:RegisterSlash("order", function()
    local say = function(t) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. t) end
    local _, idx, guide = Engine:GetActiveStep()
    if not guide then return say(L["No guide is active."]) end
    local ordered, rest = Hp.RouteOrder(guide, Hp:QuestLog(), idx)
    if #ordered == 0 and #rest == 0 then return say(L["your quest log is empty."]) end
    say(L["your quests in the order the route does them:"])
    for n, q in ipairs(ordered) do
        local what = q.action == "TURNIN" and L["hand in"] or L["finish"]
        AetherGuide.Out(("  %d. %s (%s, %s)"):format(n, tostring(q.title), what, (L["step %d"]):format(q.idx)))
    end
    if #rest > 0 then
        AetherGuide.Out("  " .. L["Not on the route from here (/ag tidy can help you drop them):"])
        for _, q in ipairs(rest) do AetherGuide.Out("    " .. tostring(q.title)) end
    end
end, L["your quests in the order the route will do them"])

---------------------------------------------------------------------------
-- Breath warning (4.0): a step can say its objective is underwater
-- (step.underwater = true); the line then says how long your breath lasts.
-- A Water Breathing effect or a shapeshift that breathes is not tracked.
---------------------------------------------------------------------------
Hp.BREATH_SECONDS = 60

function Hp:BreathLine(step)
    if not (step and step.underwater) then return nil end
    -- Water.lua (4.5) learns your real breath from the game's breath bar.
    local learned = Engine.Water and Engine.Water.BreathSeconds()
    return AetherGuide:ThemeText(L["|cff7fd1ffUnderwater:|r about %d seconds of breath. Surface when the bar runs low."]):format(learned or Hp.BREATH_SECONDS)
end

Engine:RegisterNoteLine("breath", function(step) return Hp:BreathLine(step) end, 14)
