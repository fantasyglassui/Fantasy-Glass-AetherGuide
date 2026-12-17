-- AetherGuide/BackFromBreak.lua
-- Back from a break (roadmap #132): log in after a week or more away and
-- AetherGuide works out where you are, checks your gear and gives a short
-- plan to catch up.
--
--   * Where you are: your route and step, and (from StartAnywhere.lua) a
--     better place to start if your level says you're off route.
--   * Gear: empty slots, broken or nearly broken items, and an upgrade
--     sitting in your bags (Gear.lua).
--   * The plan: quests in your log far below your level (worth dropping),
--     finished quests waiting to be handed in, how far you are under the
--     route's level and the best grinding spot if so, and your rested XP.
--
-- The time you were last on is saved per character. /ag back shows the card
-- any time.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local BB = {}
Engine.BackFromBreak = BB

BB.BREAK_DAYS = 7
BB.GREY = 6         -- a quest this many levels under you is hardly worth doing
BB.WORN = 0.2       -- under a fifth of its durability: nearly broken

Engine:RegisterSetting({
    key = "backFromBreak", section = "quests", default = true,
    label = L["Back from a break"],
    tooltip = L["When you log in after a week or more away, a short card: where you are on your route, your gear, and a plan to catch up. /ag back shows it any time."],
})

local function Now() return (time and time()) or os.time() end
local function Level() return UnitLevel and UnitLevel("player") or 1 end

-- Whole days between two times, or nil.
function BB.DaysAway(last, now)
    if not tonumber(last) or not tonumber(now) or now < last then return nil end
    return math.floor((now - last) / 86400)
end

---------------------------------------------------------------------------
-- The checks
---------------------------------------------------------------------------
local GEAR_SLOTS = { 1, 3, 5, 6, 7, 8, 9, 10, 16 } -- the slots most characters fill while leveling

function BB:Gear()
    local out = { empty = 0, broken = 0, worn = 0 }
    for _, s in ipairs(GEAR_SLOTS) do
        local link = GetInventoryItemLink and GetInventoryItemLink("player", s)
        if not link then out.empty = out.empty + 1 end
    end
    for s = 1, 18 do
        local cur, max = nil, nil
        if GetInventoryItemDurability then cur, max = GetInventoryItemDurability(s) end
        if tonumber(cur) and tonumber(max) and max > 0 then
            if cur <= 0 then out.broken = out.broken + 1 elseif cur / max < BB.WORN then out.worn = out.worn + 1 end
        end
    end
    if Engine.Gear and Engine.Gear.FindBagUpgrade then
        local ok, up = pcall(Engine.Gear.FindBagUpgrade, Engine.Gear)
        out.upgrade = ok and up or nil
    end
    return out
end

-- Quests in your log far under your level: { { id, title, level } }.
function BB:GreyQuests()
    local out, level = {}, Level()
    local num = C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetNumQuestLogEntries() or 0
    for i = 1, num do
        local info = C_QuestLog.GetInfo and C_QuestLog.GetInfo(i)
        if info and not info.isHeader and tonumber(info.level) and level - info.level >= BB.GREY then
            out[#out + 1] = { id = info.questID, title = info.title, level = info.level }
        end
    end
    return out
end

-- The card's lines.
-- What changed while you were away (5.0 #117): AetherGuide's version, guides
-- rebuilt since you last played (GuideChecks sources), and profession
-- cooldowns that came ready. since: the time you were last on. Pure but for
-- the engine tables it reads.
function BB:Changed(since, lastVersion)
    local out = {}
    local v = Engine.PRODUCT_VERSION
    if lastVersion and v and lastVersion ~= v then
        out[#out + 1] = (L["AetherGuide was updated from %s to %s: /ag changes says what's new."]):format(lastVersion, v)
    end
    local _, _, guide = Engine:GetActiveStep()
    local src = guide and Engine.guideChecks and Engine.guideChecks.sources and Engine.guideChecks.sources[guide.id]
    local fmt = date or (os and os.date)
    if src and src.built and since and fmt then
        local seen = fmt("!%Y-%m-%d", since)
        if tostring(src.built) > seen then
            out[#out + 1] = (L["Your guide was rebuilt on %s: steps you're on may have moved; /ag now finds your place."]):format(src.built)
        end
    end
    local CD = Engine.ProfCooldowns
    if CD and CD.Rows and AetherGuideDB and type(AetherGuideDB.profCooldowns) == "table" then
        local ready = {}
        for _, r in ipairs(CD.Rows(AetherGuideDB.profCooldowns)) do
            if r.readyAt <= Now() then ready[#ready + 1] = r.what end
        end
        if #ready > 0 then out[#out + 1] = (L["Ready while you were away: %s."]):format(table.concat(ready, ", ")) end
    end
    return out
end

function BB:Lines(days, since, lastVersion)
    local lines = {}
    if days then lines[#lines + 1] = (L["Welcome back! You've been away %d days. Here's where you are:"]):format(days) end
    for _, l in ipairs(self:Changed(since, lastVersion)) do lines[#lines + 1] = l end
    -- 6.0: the last day you played, from the adventure log (when it's on).
    local AS = Engine.AdventureStats
    if AS and AS.LastPlayedLine then
        local ok, last = pcall(AS.LastPlayedLine, AS)
        if ok and last then lines[#lines + 1] = last end
    end
    local step, idx, guide = Engine:GetActiveStep()
    if guide and idx then
        local what = (Engine.DescribeStep and step and Engine:DescribeStep(step)) or ""
        lines[#lines + 1] = (L["Route: %s, step %d (%s)."]):format(guide.title or guide.id, idx, what)
    end
    local SA = Engine.StartAnywhere
    if SA and SA.Suggest and SA.IsBetter then
        local ok, s = pcall(SA.Suggest, SA)
        if ok and s and SA:IsBetter(s, "check") then
            lines[#lines + 1] = (L["Your level fits %s better: /ag start moves you there."]):format(s.guide.title or s.guide.id)
        end
    end
    local gear = self:Gear()
    local g = {}
    if gear.empty > 0 then g[#g + 1] = (L["%d empty slots"]):format(gear.empty) end
    if gear.broken > 0 then g[#g + 1] = (L["%d broken items (repair first)"]):format(gear.broken) end
    if gear.worn > 0 then g[#g + 1] = (L["%d items nearly broken"]):format(gear.worn) end
    if gear.upgrade then g[#g + 1] = L["an upgrade in your bags"] end
    lines[#lines + 1] = #g > 0 and (L["Gear: "] .. table.concat(g, ", ") .. ".") or L["Gear: nothing missing or broken."]
    local grey = self:GreyQuests()
    if #grey > 0 then
        lines[#lines + 1] = (L["%d quests in your log are far under your level; drop them to make room."]):format(#grey)
    end
    if Engine.QuestBank then
        local bank = Engine.QuestBank:Banked()
        if #bank > 0 then lines[#lines + 1] = (L["%d finished quests are waiting to be handed in on your route (/ag bank)."]):format(#bank) end
    end
    if guide and tonumber(guide.minLevel) and Level() < guide.minLevel then
        local text = (L["You're %d levels under this part of the route."]):format(guide.minLevel - Level())
        local best = Engine.GrindSpots and Engine.GrindSpots:Best(1)[1]
        if best then text = text .. " " .. L["Grinding spot: "] .. Engine.GrindSpots.Describe(best) .. "." end
        lines[#lines + 1] = text
    end
    local pool = tonumber(GetXPExhaustion and GetXPExhaustion()) or 0
    if pool > 0 then lines[#lines + 1] = L["You have rested XP: monsters give double XP for a while (/ag rested)."] end
    return lines
end

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
function BB:Show(days, since, lastVersion)
    local lines = self:Lines(days, since, lastVersion)
    Say(lines[1] or "")
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
    return lines
end

---------------------------------------------------------------------------
-- When you log in
---------------------------------------------------------------------------
function BB:OnLogin(now)
    local cdb = AetherGuideCharDB
    if not cdb then return nil end
    now = now or Now()
    local days = BB.DaysAway(cdb.lastSeen, now)
    local since, lastVersion = cdb.lastSeen, cdb.lastVersion
    -- 9.0 (9300): the version played before this one, for the help cards on
    -- what changed (CommunityContent.lua). Kept for this session only.
    BB.fromVersion = lastVersion
    cdb.lastSeen = now
    cdb.lastVersion = Engine.PRODUCT_VERSION
    if days and days >= BB.BREAK_DAYS and Engine:GetSetting("backFromBreak") then
        if C_Timer and C_Timer.After then
            C_Timer.After(6, function() BB:Show(days, since, lastVersion) end)
        else
            BB:Show(days, since, lastVersion)
        end
        return days
    end
    return nil
end

local done = false
Engine:RegisterCallback("ENGINE_READY", function()
    if done then return end
    done = true
    BB:OnLogin()
end)
local events = AetherGuide:EventFrame("BackFromBreak")
AetherGuide.SafeRegister(events, "PLAYER_LOGOUT")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
events:SetScript("OnEvent", Engine:Guard("back from a break", function()
    if AetherGuideCharDB then AetherGuideCharDB.lastSeen = Now() end
end))

Engine:RegisterSlash("back", function()
    local lines = BB:Lines(nil)
    Say(L["catching up:"])
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
end, L["where you are on your route, your gear and a plan to catch up"])
