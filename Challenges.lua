-- AetherGuide/Challenges.lua
-- Bragging-rights challenges (roadmap #128) and the self-found challenge
-- (roadmap #131), kept per character. Nothing here changes what you can do:
-- it notes what you did and tells you when you're about to break a rule.
--
--   * Self-found: /ag selffound on starts it. Buying or selling on the
--     auction house, finishing a trade, or taking items or money another
--     player mailed you breaks it (with what and at which level). Opening the
--     auction house, a trade or your mail with it on gives a warning first,
--     and buy steps say to get the item another way.
--   * No deaths: deaths since you started the challenges.
--   * Deathless dungeons: each dungeon you've run with no deaths (from the
--     dungeon run history: a stay of over two minutes).
--   * Level marathon: your played time when you reached levels 10, 20 ... 60,
--     and your best on any character, to beat on the next one.
-- /ag challenges shows the checklist.
--
-- Adventure challenges (6.0): optional goals you set for a zone, started
-- where you stand and checked as you play (AetherGuideCharDB.challenges.adventures):
--   * deathless: no deaths in the zone until you reach its top level;
--   * explore:   every area of the zone, without dying there;
--   * quests:    every quest of the zone; rares: every rare of the zone;
--   * mastery:   the whole zone (Atlas.lua's zone mastery);
--   * nohearth:  no hearthstone until you reach the zone's top level;
--   * lore:      every story place of the zone (8.3, StoryPlaces.lua).
-- /ag challenges start <kind> starts one in your zone, /ag challenges drop <n>
-- gives one up, /ag challenges clear forgets the finished ones. The tracker
-- shows the ones for the zone you're in under the step.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Ch = {}
Engine.Challenges = Ch

Ch.MILESTONES = { 10, 20, 30, 40, 50, 60 }
Ch.SUB = {}     -- more /ag challenges words: word -> fn(rest)
Ch.EXTRA = {}   -- more lines for /ag challenges: fn() -> lines

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Now() return (time and time()) or 0 end
local function Level() return Engine.Plain(UnitLevel and UnitLevel("player")) or 1 end
local function Format(s)
    if Engine.Pace and Engine.Pace.FormatTime then return Engine.Pace.FormatTime(s) end
    s = math.floor(s or 0)
    return ("%dh %02dm"):format(math.floor(s / 3600), math.floor(s % 3600 / 60))
end

-- This character's record (AetherGuideCharDB.challenges).
function Ch:Data()
    if type(AetherGuideCharDB) ~= "table" then return nil end
    local d = AetherGuideCharDB.challenges
    if type(d) ~= "table" then
        d = { started = Now(), startLevel = Level(), deaths = 0, deathless = {}, played = {} }
        AetherGuideCharDB.challenges = d
    end
    d.deathless, d.played = d.deathless or {}, d.played or {}
    return d
end

-- Best played time per milestone on any character (AetherGuideDB).
function Ch:Best()
    if type(AetherGuideDB) ~= "table" then return {} end
    AetherGuideDB.challengeBest = AetherGuideDB.challengeBest or {}
    return AetherGuideDB.challengeBest
end

---------------------------------------------------------------------------
-- Self-found
---------------------------------------------------------------------------
function Ch:SelfFound()
    local d = self:Data()
    return d and d.selfFound or nil
end

function Ch:StartSelfFound()
    local d = self:Data()
    if not d then return false end
    d.selfFound = { since = Level(), at = Now() }
    return true
end

function Ch:StopSelfFound()
    local d = self:Data()
    if d then d.selfFound = nil end
end

-- Break the challenge (once): `why` says what happened.
function Ch:Break(why)
    local sf = self:SelfFound()
    if not sf or sf.broken then return false end
    sf.broken, sf.brokenLevel, sf.brokenAt = why, Level(), Now()
    Say((L["self-found challenge broken at level %d: %s."]):format(sf.brokenLevel, why))
    return true
end

function Ch:Warn(what)
    local sf = self:SelfFound()
    if sf and not sf.broken then
        Say((L["self-found is on: %s will break it."]):format(what))
    end
end

-- A mail is from another player when it can be answered and isn't from a GM
-- (auction house, NPC and system mail can't be answered).
function Ch.FromPlayer(index)
    if not GetInboxHeaderInfo then return false end
    local _, _, sender, _, money, cod, _, hasItem, _, _, _, canReply, isGM = GetInboxHeaderInfo(index)
    if not canReply or isGM or not sender then return false end
    return (money or 0) > 0 or (hasItem and hasItem ~= 0) or (cod or 0) > 0
end

local function OnTakeMail(index)
    if Ch.FromPlayer(index) then Ch:Seen("nomail", L["took mail from another player"]) end
end

-- Something a challenge may care about happened (kind: noah, notrade,
-- nomail): it breaks self-found, and your own challenge rules
-- (ChallengeRules.lua) note it through Ch.OnSeen.
function Ch:Seen(kind, why)
    self:Break(why)
    if type(self.OnSeen) == "function" then
        local ok, err = pcall(self.OnSeen, kind, why)
        if not ok and Engine.ReportError then Engine:ReportError("challenges", err) end
    end
end

local hooked = false
function Ch:HookActions()
    if hooked or not hooksecurefunc then return end
    hooked = true
    local function hook(tbl, name, why)
        if tbl and type(tbl[name]) == "function" then
            local fn = Engine:Guard("self-found", function() Ch:Seen("noah", why) end)
            if tbl == _G then hooksecurefunc(name, fn) else hooksecurefunc(tbl, name, fn) end
        end
    end
    local bought, sold = L["bought on the auction house"], L["sold on the auction house"]
    hook(_G, "PlaceAuctionBid", bought)
    hook(_G, "StartAuction", sold)
    hook(_G, "PostAuction", sold)
    hook(C_AuctionHouse, "PlaceBid", bought)
    hook(C_AuctionHouse, "ConfirmCommoditiesPurchase", bought)
    hook(C_AuctionHouse, "PostItem", sold)
    hook(C_AuctionHouse, "PostCommodity", sold)
    for _, name in ipairs({ "TakeInboxItem", "TakeInboxMoney", "AutoLootMailItem" }) do
        if type(_G[name]) == "function" then
            hooksecurefunc(name, Engine:Guard("self-found", OnTakeMail))
        end
    end
end

-- Buy steps: with self-found on, say to get the item without the auction house.
Engine:RegisterNoteLine("selfFound", function(step)
    local sf = Ch:SelfFound()
    if not (sf and not sf.broken and step and step.action == "BUY") then return nil end
    return AetherGuide:ThemeText("|cff7fd1ff") .. L["Self-found: buy it from a vendor, make it or find it. Not the auction house."] .. "|r"
end, 5)

---------------------------------------------------------------------------
-- Deaths, dungeons, levels
---------------------------------------------------------------------------
function Ch:OnDeath()
    local d = self:Data()
    if d then d.deaths = (d.deaths or 0) + 1 end
end

function Ch:OnRun(entry)
    local d = self:Data()
    if not (d and entry and entry.name) then return end
    if (entry.deaths or 0) == 0 then
        local best = d.deathless[entry.name]
        if not best or (entry.seconds or 0) < best then d.deathless[entry.name] = entry.seconds or 0 end
    end
end

-- Hook the run history so every finished run is seen.
local RH = Engine.RunHistory
if RH and RH.Finish then
    local finish = RH.Finish
    RH.Finish = function(self, ...)
        local e = finish(self, ...)
        if e then
            local ok, err = pcall(Ch.OnRun, Ch, e)
            if not ok and Engine.ReportError then Engine:ReportError("challenges", err) end
        end
        return e
    end
end

Ch.waitingFor = nil
function Ch:OnLevel(level)
    for _, m in ipairs(self.MILESTONES) do
        if m == level then
            self.waitingFor = level
            if RequestTimePlayed then RequestTimePlayed() end
            return true
        end
    end
    return false
end

-- TIME_PLAYED_MSG: total played seconds; note it for the milestone we asked for.
function Ch:OnPlayed(total)
    local level = self.waitingFor
    self.waitingFor = nil
    local d = self:Data()
    if not (level and d and tonumber(total)) then return end
    d.played[level] = d.played[level] or tonumber(total)
    local best = self:Best()
    local was = best[level]
    if not was or d.played[level] < was then
        best[level] = d.played[level]
        if was then Say((L["level %d in %s played: your best yet."]):format(level, Format(d.played[level]))) end
    end
end

---------------------------------------------------------------------------
-- Adventure challenges (6.0)
---------------------------------------------------------------------------
Ch.MAX_ADVENTURES = 20  -- kept; the oldest finished ones go first
Ch.MAX_ACTIVE = 5
Ch.HEARTHSTONE_SPELL = 8690

-- kind = { needsTop (the zone's top level), failOnDeath, part (zone mastery part), hearth }
Ch.KINDS = {
    deathless = { needsTop = true, failOnDeath = true },
    explore = { part = "explore", failOnDeath = true },
    quests = { part = "quests" },
    rares = { part = "rares" },
    mastery = { part = "mastery" },
    nohearth = { needsTop = true, hearth = true },
    lore = { part = "lore" },   -- 8.3: every story place of the zone (StoryPlaces.lua)
}
Ch.KIND_ORDER = { "deathless", "explore", "quests", "rares", "mastery", "nohearth", "lore" }

-- Parts other files count ({ done, total } for a zone), next to zone mastery's.
Ch.PARTS = Ch.PARTS or {}
function Ch.RegisterPart(name, fn)
    if type(name) ~= "string" or type(fn) ~= "function" then return false end
    Ch.PARTS[name] = fn
    return true
end

function Ch.AdventureText(a, zone)
    zone = zone or "?"
    if a.kind == "deathless" then return (L["No deaths in %s until level %d"]):format(zone, a.top or 0)
    elseif a.kind == "explore" then return (L["Explore all of %s without dying there"]):format(zone)
    elseif a.kind == "quests" then return (L["Every quest in %s"]):format(zone)
    elseif a.kind == "rares" then return (L["Every rare in %s"]):format(zone)
    elseif a.kind == "mastery" then return (L["Master %s"]):format(zone)
    elseif a.kind == "nohearth" then return (L["No hearthstone from %s until level %d"]):format(zone, a.top or 0)
    elseif a.kind == "lore" then return (L["Find every story place in %s"]):format(zone)
    end
    return tostring(a.kind)
end

function Ch:Adventures()
    local d = self:Data()
    if not d then return {} end
    d.adventures = type(d.adventures) == "table" and d.adventures or {}
    return d.adventures
end

-- New challenge { kind, map, top, started, startLevel, status = "on" }, or
-- nil and why. facts = { level, top (zone's top level), parts = { explore,
-- quests, rares = { done, total } } }. Pure.
function Ch.NewAdventure(kind, map, facts, now)
    local def = Ch.KINDS[kind]
    if not def then return nil, "kind" end
    if not map then return nil, "zone" end
    facts = facts or {}
    local a = { kind = kind, map = map, started = now or 0, startLevel = facts.level or 1, status = "on" }
    if def.needsTop then
        if not facts.top then return nil, "levels" end
        if (facts.level or 1) >= facts.top then return nil, "past" end
        a.top = facts.top
    end
    if def.part and def.part ~= "mastery" then
        local p = facts.parts and facts.parts[def.part]
        if not (p and p.total > 0) then return nil, "data" end
        if p.done >= p.total then return nil, "done" end
    elseif def.part == "mastery" then
        if not facts.share then return nil, "data" end
        if facts.share >= 1 then return nil, "done" end
    end
    return a
end

-- Is a running challenge done or broken now? facts = { level, died = map
-- where you died, hearth = true, parts, share }. Returns "done", "failed"
-- and why, or nil. Pure.
function Ch.Judge(a, facts)
    if type(a) ~= "table" or a.status ~= "on" then return nil end
    local def = Ch.KINDS[a.kind]
    if not def then return nil end
    facts = facts or {}
    if def.failOnDeath and facts.died and facts.died == a.map then return "failed", "died" end
    if def.hearth and facts.hearth then return "failed", "hearth" end
    if def.needsTop and (facts.level or 0) >= (a.top or math.huge) then return "done" end
    if def.part == "mastery" then
        if facts.share and facts.share >= 1 then return "done" end
    elseif def.part then
        local p = facts.parts and facts.parts[def.part]
        if p and p.total > 0 and p.done >= p.total then return "done" end
    end
    return nil
end

-- Keep the list to its size: the oldest finished go first. Pure on the list.
function Ch.Trim(list, cap)
    cap = cap or Ch.MAX_ADVENTURES
    local i = 1
    while #list > cap and i <= #list do
        if list[i].status ~= "on" then table.remove(list, i) else i = i + 1 end
    end
end

local function ZoneName(map)
    local DJ = Engine.Discovery
    return (DJ and DJ.ZoneName(map)) or ("#" .. tostring(map))
end

local function ZoneFacts(map)
    local facts = { level = Level() }
    local ZL = Engine.ZoneLevels
    if ZL and ZL.Range then
        local _, high = ZL:Range(map)
        facts.top = high
    end
    local MA = Engine.Mastery
    if MA and MA.Parts then
        local ok, parts = pcall(MA.Parts, MA, map)
        if ok then
            facts.parts = parts
            facts.share = MA.Score(parts)
        end
    end
    for name, fn in pairs(Ch.PARTS) do
        local ok, p = pcall(fn, map)
        if ok and type(p) == "table" then
            local parts = {}
            for k, v in pairs(facts.parts or {}) do parts[k] = v end
            parts[name] = p
            facts.parts = parts
        end
    end
    return facts
end

function Ch:Active()
    local out = {}
    for i, a in ipairs(self:Adventures()) do if a.status == "on" then out[#out + 1] = { a = a, n = i } end end
    return out
end

Ch.WHY = { died = L["you died there"], hearth = L["you used your hearthstone"] }

-- Check the running challenges; `extra` adds what just happened (died, hearth).
function Ch:CheckAdventures(extra)
    local active = self:Active()
    if #active == 0 then return end
    local byMap = {}
    for _, r in ipairs(active) do
        local a = r.a
        local facts = byMap[a.map]
        if not facts then facts = ZoneFacts(a.map); byMap[a.map] = facts end
        local f = {}
        for k, v in pairs(facts) do f[k] = v end
        for k, v in pairs(extra or {}) do f[k] = v end
        local result, why = Ch.Judge(a, f)
        if result then
            a.status, a.why, a.endedAt, a.endLevel = result, why, Now(), Level()
            local text = Ch.AdventureText(a, ZoneName(a.map))
            if result == "done" then
                Say((L["challenge done: %s."]):format(text))
            else
                Say((L["challenge broken: %s (%s)."]):format(text, Ch.WHY[why] or tostring(why)))
            end
        end
    end
end

function Ch:StartAdventure(kind)
    local DJ = Engine.Discovery
    local map = DJ and DJ:CurrentZone()
    if #self:Active() >= Ch.MAX_ACTIVE then return nil, L["You have five challenges going: finish or drop one first."] end
    for _, r in ipairs(self:Active()) do
        if r.a.kind == kind and r.a.map == map then return nil, L["That challenge is already going here."] end
    end
    local a, why = Ch.NewAdventure(kind, map, map and ZoneFacts(map), Now())
    if not a then
        local text = ({ kind = L["Pick one of: deathless, explore, quests, rares, mastery, nohearth."],
            zone = L["Your zone can't be read here."],
            levels = L["No level range is known for this zone."],
            past = L["You're already past this zone's levels."],
            data = L["Nothing is known to count for that here."],
            done = L["You've done that here already."] })[why]
        return nil, text or why
    end
    local list = self:Adventures()
    list[#list + 1] = a
    Ch.Trim(list)
    return a
end

function Ch:AdventureLines()
    local out = {}
    local list = self:Adventures()
    for i, a in ipairs(list) do
        local text = ("%d. %s"):format(i, Ch.AdventureText(a, ZoneName(a.map)))
        if a.status == "done" then
            text = text .. " - |cff7fff7f" .. (L["done at level %d"]):format(a.endLevel or 0) .. "|r"
        elseif a.status == "failed" then
            text = text .. " - |cffff7f7f" .. (L["broken: %s"]):format(Ch.WHY[a.why] or tostring(a.why)) .. "|r"
        else
            local MA = Engine.Mastery
            local def = Ch.KINDS[a.kind]
            local extra = def and def.part and Ch.PARTS[def.part]
            local ok, ep = false, nil
            if extra then ok, ep = pcall(extra, a.map) end
            local p = (ok and type(ep) == "table" and ep) or (def and def.part and def.part ~= "mastery" and MA and MA:Parts(a.map)[def.part])
            if p then text = text .. " - " .. ("%d/%d"):format(p.done, p.total)
            elseif def and def.needsTop then text = text .. " - " .. (L["level %d of %d"]):format(Level(), a.top or 0) end
        end
        out[#out + 1] = text
    end
    return out
end

-- Under the step: the running challenges for the zone you're in.
Engine:RegisterNoteLine("adventureChallenge", function()
    local active = Ch:Active()
    if #active == 0 then return nil end
    local DJ = Engine.Discovery
    local map = DJ and DJ:CurrentZone()
    local here = {}
    for _, r in ipairs(active) do if r.a.map == map then here[#here + 1] = r.a end end
    if #here == 0 then return nil end
    local text = (L["Challenge: %s"]):format(Ch.AdventureText(here[1], ZoneName(map)))
    if #here > 1 then text = text .. " " .. (L["(and %d more)"]):format(#here - 1) end
    return AetherGuide:ThemeText("|cffffd966") .. text .. "|r"
end, 6)

local function Check(extra)
    local ok, err = pcall(Ch.CheckAdventures, Ch, extra)
    if not ok and Engine.ReportError then Engine:ReportError("adventure challenges", err) end
end
Ch.CheckAll = Check

Engine:OnGameEvent("PLAYER_DEAD", "AdventureChallenges", function()
    local DJ = Engine.Discovery
    Check({ died = DJ and DJ:CurrentZone() or -1 })
end)
Engine:OnGameEvent("PLAYER_LEVEL_UP", "AdventureChallenges", function(_, level) Check({ level = tonumber(level) }) end)
Engine:OnGameEvent("QUEST_TURNED_IN", "AdventureChallenges", function() Check() end)
Engine:OnGameEvent("UNIT_SPELLCAST_SUCCEEDED", "AdventureChallenges", function(_, unit, _, spell)
    if unit == "player" and tonumber(Engine.Plain(spell)) == Ch.HEARTHSTONE_SPELL and #Ch:Active() > 0 then Check({ hearth = true }) end
end)
if Engine.RegisterNavigationTask then
    Engine:RegisterNavigationTask("adventureChallenges", 30, function() return #Ch:Active() > 0 end, function() Check() end)
end

---------------------------------------------------------------------------
-- The checklist
---------------------------------------------------------------------------
function Ch:Lines()
    local d = self:Data()
    if not d then return {} end
    local out = {}
    local ok, no = "|cff7fff7f" .. L["done"] .. "|r", "|cffff7f7f" .. L["not yet"] .. "|r"
    local sf = d.selfFound
    if not sf then
        out[#out + 1] = L["Self-found: off. /ag selffound on starts it."]
    elseif sf.broken then
        out[#out + 1] = (L["Self-found since level %d: broken at level %d (%s)."]):format(sf.since or 1, sf.brokenLevel or 0, sf.broken)
    else
        out[#out + 1] = (L["Self-found since level %d: clean."]):format(sf.since or 1)
    end
    out[#out + 1] = (L["No deaths since level %d: %s"]):format(d.startLevel or 1,
        (d.deaths or 0) == 0 and ok or (L["%d deaths"]):format(d.deaths))
    local names = {}
    for name in pairs(d.deathless) do names[#names + 1] = name end
    table.sort(names)
    out[#out + 1] = (L["Dungeons run with no deaths: %d"]):format(#names) .. (#names > 0 and (" (" .. table.concat(names, ", ") .. ")") or "")
    local best = self:Best()
    for _, m in ipairs(self.MILESTONES) do
        local mine = d.played[m]
        local line = (L["Level %d: %s"]):format(m, mine and Format(mine) or no)
        if best[m] and best[m] ~= mine then line = line .. " " .. (L["(best on any character %s)"]):format(Format(best[m])) end
        out[#out + 1] = line
    end
    return out
end

Engine:RegisterSlash("challenges", function(rest)
    rest = tostring(rest or "")
    local word, arg = rest:lower():match("^%s*(%S*)%s*(.-)%s*$")
    -- Your own challenge rules add words here (ChallengeRules.lua); they get
    -- the rest as typed, case kept.
    if Ch.SUB[word] then return Ch.SUB[word](rest:match("^%s*%S*%s*(.-)%s*$") or "") end
    if word == "start" then
        if arg == "" then
            Say(L["start one in the zone you're in: /ag challenges start deathless, explore, quests, rares, mastery or nohearth."])
            AetherGuide.Out("  " .. L["Or lore: find every story place of the zone (/ag lore places)."])
            return
        end
        local a, why = Ch:StartAdventure(arg)
        if not a then Say(why); return end
        Say((L["challenge started: %s. Good luck."]):format(Ch.AdventureText(a, ZoneName(a.map))))
        return
    end
    if word == "drop" then
        local list = Ch:Adventures()
        local n = tonumber(arg)
        local a = n and list[n]
        if not (a and a.status == "on") then Say(L["No running challenge with that number. /ag challenges lists them."]); return end
        table.remove(list, n)
        Say((L["challenge dropped: %s."]):format(Ch.AdventureText(a, ZoneName(a.map))))
        return
    end
    if word == "clear" then
        local list = Ch:Adventures()
        for i = #list, 1, -1 do if list[i].status ~= "on" then table.remove(list, i) end end
        Say(L["finished challenges cleared."])
        return
    end
    Check()
    Say(L["your challenges on this character:"])
    for _, line in ipairs(Ch:Lines()) do AetherGuide.Out("  " .. line) end
    local adv = Ch:AdventureLines()
    if #adv > 0 then
        Say(L["your adventure challenges:"])
        for _, line in ipairs(adv) do AetherGuide.Out("  " .. line) end
    else
        AetherGuide.Out("  " .. L["Adventure challenges: /ag challenges start deathless, explore, quests, rares, mastery or nohearth, in the zone you're in."])
    end
    for _, fn in ipairs(Ch.EXTRA) do
        local ok, lines = pcall(fn)
        if ok and type(lines) == "table" then for _, line in ipairs(lines) do AetherGuide.Out("  " .. line) end end
    end
    if Engine.Feats then AetherGuide.Out("  " .. L["Make your own feats and campaigns: /ag feats."]) end
end, L["your challenges: self-found, no deaths, level times and adventure challenges (/ag challenges start <kind>)"])

Engine:RegisterSlash("selffound", function(rest)
    rest = (rest or ""):lower()
    if rest == "on" then
        if Ch:StartSelfFound() then
            Ch:HookActions()
            Say((L["self-found challenge started at level %d: no auction house, no trades, no mail from other players."]):format(Level()))
        end
    elseif rest == "off" then
        Ch:StopSelfFound()
        Say(L["self-found challenge stopped."])
    else
        Say(Ch:Lines()[1] or L["Self-found: off. /ag selffound on starts it."])
    end
end, "self-found challenge: /ag selffound on||off, or the status")

local events = AetherGuide:EventFrame("Challenges")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_DEAD", "PLAYER_LEVEL_UP", "TIME_PLAYED_MSG", "AUCTION_HOUSE_SHOW",
    "TRADE_SHOW", "MAIL_SHOW", "UI_INFO_MESSAGE" }) do
    AetherGuide.SafeRegister(events, e)
end
events:SetScript("OnEvent", Engine:Guard("challenges", function(_, event, a, b)
    if event == "PLAYER_LOGIN" then
        Ch:Data()
        if Ch:SelfFound() then Ch:HookActions() end
    elseif event == "PLAYER_DEAD" then
        Ch:OnDeath()
    elseif event == "PLAYER_LEVEL_UP" then
        Ch:OnLevel(tonumber(a))
    elseif event == "TIME_PLAYED_MSG" then
        Ch:OnPlayed(a)
    elseif event == "AUCTION_HOUSE_SHOW" then
        Ch:Warn(L["buying or selling here"])
    elseif event == "TRADE_SHOW" then
        Ch:Warn(L["finishing this trade"])
    elseif event == "MAIL_SHOW" then
        Ch:Warn(L["taking items or money another player sent"])
    elseif event == "UI_INFO_MESSAGE" then
        -- (messageType, text) on current clients, (text) on old ones.
        local text = type(b) == "string" and b or a
        if ERR_TRADE_COMPLETE and text == ERR_TRADE_COMPLETE then Ch:Seen("notrade", L["traded with another player"]) end
    end
end))
