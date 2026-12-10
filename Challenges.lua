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
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Ch = {}
Engine.Challenges = Ch

Ch.MILESTONES = { 10, 20, 30, 40, 50, 60 }

local function Say(text) print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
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
    if Ch.FromPlayer(index) then Ch:Break(L["took mail from another player"]) end
end

local hooked = false
function Ch:HookActions()
    if hooked or not hooksecurefunc then return end
    hooked = true
    local function hook(tbl, name, why)
        if tbl and type(tbl[name]) == "function" then
            if tbl == _G then
                hooksecurefunc(name, Engine:Guard("self-found", function() Ch:Break(why) end))
            else
                hooksecurefunc(tbl, name, Engine:Guard("self-found", function() Ch:Break(why) end))
            end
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

Engine:RegisterSlash("challenges", function()
    Say(L["your challenges on this character:"])
    for _, line in ipairs(Ch:Lines()) do print("  " .. line) end
end, "your challenges: self-found, no deaths, deathless dungeons and level times")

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
        if ERR_TRADE_COMPLETE and text == ERR_TRADE_COMPLETE then Ch:Break(L["traded with another player"]) end
    end
end))
