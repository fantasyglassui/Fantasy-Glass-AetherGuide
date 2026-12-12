-- AetherGuide/WorldFeats.lua
-- 7.0 world feats (7030): optional AetherGuide exploration achievements,
-- next to the challenges (Challenges.lua). They aren't the game's
-- achievements: each one counts what the add-on already knows from the
-- game and your own records - areas explored (Atlas.lua), zones mastered,
-- story chains finished (Lore.lua), world secrets, chests and rares in your
-- discovery journal, passport stamps (Passport.lua) and world event quests.
-- Progress always shows. With "Keep world feats" on, a feat you reach is
-- written down with the date (per character, AetherGuideCharDB.worldFeats)
-- and said in chat once.
--   /ag worldfeats             your feats: earned, and the closest ones
--   /ag worldfeats all         every feat with its progress
--   /ag worldfeats on||off||clear
--   /ag worldfeats tree        how the feats lead to each other (FeatGraph.lua)
-- Feats nearly earned go to the Adventure Director (source "worldFeats").
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local WF = {}
E.WorldFeats = WF

E:RegisterSetting({
    key = "worldFeatRecords", section = "map", default = false,
    label = L["Keep world feats"],
    tooltip = L["Write down each AetherGuide exploration feat you reach, with the date, and say so in chat. Kept on this computer for this character. /ag worldfeats shows them."],
})

local function On() return E:GetSetting("worldFeatRecords") == true end
WF.On = On
local function WI() return E.World end
local function Now() return E.Now and E.Now() or ((time and time()) or 0) end

---------------------------------------------------------------------------
-- The feats: { id, name, text, fact, need, points }
---------------------------------------------------------------------------
WF.LIST = {
    { id = "areas25", fact = "areas", need = 25, points = 10, name = L["Wanderer"], text = L["Explore %d areas"] },
    { id = "areas150", fact = "areas", need = 150, points = 25, name = L["Pathfinder"], text = L["Explore %d areas"] },
    { id = "areas400", fact = "areas", need = 400, points = 50, name = L["World walker"], text = L["Explore %d areas"] },
    { id = "zones1", fact = "zonesExplored", need = 1, points = 10, name = L["Mapmaker"], text = L["Explore every area of %d zone"] },
    { id = "zones10", fact = "zonesExplored", need = 10, points = 25, name = L["Cartographer"], text = L["Explore every area of %d zones"] },
    { id = "cont1", fact = "continents", need = 1, points = 50, name = L["Continental"], text = L["Explore every area of %d continent"] },
    { id = "master1", fact = "mastered", need = 1, points = 10, name = L["Local hero"], text = L["Master %d zone"] },
    { id = "master5", fact = "mastered", need = 5, points = 25, name = L["Zone master"], text = L["Master %d zones"] },
    { id = "story1", fact = "stories", need = 1, points = 10, name = L["Storyteller"], text = L["Finish %d story chain"] },
    { id = "story5", fact = "stories", need = 5, points = 25, name = L["Loremaster's apprentice"], text = L["Finish %d story chains"] },
    { id = "secret3", fact = "secrets", need = 3, points = 10, name = L["Secret keeper"], text = L["Find %d world secrets"] },
    { id = "secret15", fact = "secrets", need = 15, points = 25, name = L["Keeper of mysteries"], text = L["Find %d world secrets"] },
    { id = "chest10", fact = "chests", need = 10, points = 10, name = L["Treasure seeker"], text = L["Open %d chests on known chest spots"] },
    { id = "rare5", fact = "rares", need = 5, points = 10, name = L["Rare hunter"], text = L["Kill %d rares"] },
    { id = "rare25", fact = "rares", need = 25, points = 25, name = L["Big game hunter"], text = L["Kill %d rares"] },
    { id = "stamp10", fact = "stamps", need = 10, points = 10, name = L["Traveller"], text = L["Collect %d passport stamps"] },
    { id = "towns20", fact = "towns", need = 20, points = 25, name = L["Innkeepers' friend"], text = L["Stamp %d towns in your passport"] },
    { id = "events3", fact = "events", need = 3, points = 10, name = L["Festival goer"], text = L["Do quests of %d world events"] },
    -- 8.2 collections (Collections.lua, Wardrobe.lua).
    { id = "mount1", fact = "mounts", need = 1, points = 10, name = L["Saddled up"], text = L["Have %d mount"] },
    { id = "mount3", fact = "mounts", need = 3, points = 25, name = L["Stable keeper"], text = L["Have %d mounts"] },
    { id = "pet3", fact = "pets", need = 3, points = 10, name = L["Pet friend"], text = L["Have %d companion pets"] },
    { id = "pet10", fact = "pets", need = 10, points = 25, name = L["Menagerie"], text = L["Have %d companion pets"] },
    { id = "look1", fact = "looks", need = 1, points = 10, name = L["Well dressed"], text = L["Have every piece of %d matching look"] },
    { id = "look3", fact = "looks", need = 3, points = 25, name = L["Wardrobe keeper"], text = L["Have every piece of %d matching looks"] },
}

---------------------------------------------------------------------------
-- The facts, from what the add-on knows
---------------------------------------------------------------------------
function WF:Facts()
    local f = { areas = 0, zonesExplored = 0, continents = 0, mastered = 0, stories = 0, secrets = 0, chests = 0,
        rares = 0, stamps = 0, towns = 0, events = 0, mounts = 0, pets = 0, looks = 0 }
    local AT = E.Atlas
    local okZ, rows = pcall(function() return AT and AT:Zones() or {} end)
    if okZ and #rows > 0 then
        local s = AT.Summary(rows)
        f.areas, f.zonesExplored = s.explored, s.done
        for cont, c in pairs(s.conts) do if cont ~= 0 and c.zones > 0 and c.done >= c.zones then f.continents = f.continents + 1 end end
    end
    local cdb = type(AetherGuideCharDB) == "table" and AetherGuideCharDB or {}
    for _ in pairs(type(cdb.masteredZones) == "table" and cdb.masteredZones or {}) do f.mastered = f.mastered + 1 end
    local LO = E.Lore
    for _, c in ipairs(LO and LO.Chains and LO:Chains() or {}) do
        if #c.quests > 0 and c.done >= #c.quests then f.stories = f.stories + 1 end
    end
    local D = E.Discovery
    for _, e in ipairs(D and D:Log() or {}) do
        if e.kind == "secret" then f.secrets = f.secrets + 1
        elseif e.kind == "treasure" then f.chests = f.chests + 1
        elseif e.kind == "rare" and e.killed then f.rares = f.rares + 1 end
    end
    local PP = E.Passport
    for _, s in ipairs(PP and PP:Stamps() or {}) do
      -- 9.0 (9224): a stamp you added by hand backs no visit, so it earns no feat.
      if not (PP.Backed and not PP.Backed(s)) then
        f.stamps = f.stamps + 1
        if s.kind == "town" then f.towns = f.towns + 1 end
        if s.kind == "secret" then f.passportSecrets = (f.passportSecrets or 0) + 1 end
      end
    end
    if (f.passportSecrets or 0) > f.secrets then f.secrets = f.passportSecrets end
    local WE = E.WorldEventIntel
    if WE then
        for _, e in ipairs(WE:List()) do
            local g = E:GetGuide(e.id)
            local facts = g and WE.Facts(g, 60, function(q) return E:IsQuestDone(q) end)
            if facts and facts.done > 0 then f.events = f.events + 1 end
        end
    end
    local CO, WD = E.Collections, E.Wardrobe
    if CO and CO.Loaded and CO:Loaded() then
        pcall(function()
            for _, r in ipairs(CO:List(nil)) do
                if r.have then
                    if r.e.kind == "mount" then f.mounts = f.mounts + 1 elseif r.e.kind == "pet" then f.pets = f.pets + 1 end
                end
            end
            for _, r in ipairs(WD and WD:List() or {}) do if r.total > 0 and r.have >= r.total then f.looks = f.looks + 1 end end
        end)
    end
    return f
end

-- Each feat with its progress: { feat, have, need, share, earned (at or nil) }. Pure on facts and the earned set.
function WF.Progress(facts, earned)
    local out = {}
    for _, ft in ipairs(WF.LIST) do
        local have = facts[ft.fact] or 0
        out[#out + 1] = { feat = ft, have = math.min(have, ft.need), need = ft.need, share = math.min(1, have / ft.need),
            done = have >= ft.need, earned = earned and earned[ft.id] or nil }
    end
    return out
end

function WF.Text(ft) return (ft.text):format(ft.need) end

function WF:Data()
    if type(AetherGuideCharDB) ~= "table" then return nil end
    local d = AetherGuideCharDB.worldFeats
    if type(d) ~= "table" then d = { earned = {} }; AetherGuideCharDB.worldFeats = d end
    if type(d.earned) ~= "table" then d.earned = {} end
    return d
end

function WF:Earned()
    local d = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.worldFeats
    return type(d) == "table" and type(d.earned) == "table" and d.earned or {}
end

-- With the setting on: write down the feats reached and say so. Returns the new ones.
function WF:Check()
    if not On() then return {} end
    local d = self:Data()
    if not d then return {} end
    local new = {}
    for _, p in ipairs(WF.Progress(self:Facts(), d.earned)) do
        if p.done and not d.earned[p.feat.id] then
            d.earned[p.feat.id] = Now()
            new[#new + 1] = p.feat
            E:Print((L["Feat reached: %s (%s), %d points."]):format(p.feat.name, WF.Text(p.feat), p.feat.points))
        end
    end
    if #new > 0 then E:FireEvent("WORLD_FEAT", new) end
    return new
end

function WF.Points(progress)
    local have, total = 0, 0
    for _, p in ipairs(progress) do
        total = total + p.feat.points
        if p.done then have = have + p.feat.points end
    end
    return have, total
end

-- The unearned feats closest to done, best first. Pure.
function WF.Closest(progress, n)
    local out = {}
    for _, p in ipairs(progress) do if not p.done and p.have > 0 then out[#out + 1] = p end end
    table.sort(out, function(a, b) if a.share ~= b.share then return a.share > b.share end; return a.feat.id < b.feat.id end)
    while #out > (n or 3) do table.remove(out) end
    return out
end

local function Line(p)
    local mark = p.done and L["done"] or ("%d/%d"):format(p.have, p.need)
    local when = p.earned and (" - " .. (L["%s ago"]):format(E.Ago(Now() - p.earned))) or ""
    return ("%s: %s (%s)%s"):format(p.feat.name, WF.Text(p.feat), mark, when)
end

E:RegisterSlash("worldfeats", function(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    if word == "on" or word == "off" then
        E:SetSetting("worldFeatRecords", word == "on")
        if word == "on" then
            E:Print(L["World feats on: the ones you reach are written down."])
            WF:Check()
        else
            E:Print(L["World feats off. The ones written down stay until /ag worldfeats clear."])
        end
        return
    end
    if word == "tree" and WF.ShowGraph then return WF:ShowGraph() end
    if word == "clear" then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.worldFeats = nil end
        E:Print(L["Your world feats were cleared."])
        return
    end
    local progress = WF.Progress(WF:Facts(), WF:Earned())
    local have, total = WF.Points(progress)
    local done = 0
    for _, p in ipairs(progress) do if p.done then done = done + 1 end end
    E:Print((L["World feats: %d of %d, %d of %d points."]):format(done, #progress, have, total))
    if word == "all" then
        for _, p in ipairs(progress) do AetherGuide.Out("  " .. Line(p)) end
    else
        for _, p in ipairs(progress) do if p.done then AetherGuide.Out("  " .. Line(p)) end end
        local close = WF.Closest(progress, 3)
        if #close > 0 then
            AetherGuide.Out("  " .. L["Closest:"])
            for _, p in ipairs(close) do AetherGuide.Out("    " .. Line(p)) end
        end
        AetherGuide.Out("  " .. L["/ag worldfeats all lists every feat."])
    end
    if not On() then AetherGuide.Out("  " .. L["Progress counts from what's known; /ag worldfeats on writes down the date of each one you reach."]) end
end, L["world feats: optional AetherGuide exploration achievements (/ag worldfeats on keeps them)"])

E:RegisterOpportunitySource("worldFeats", function()
    local out = {}
    local ok, facts = pcall(WF.Facts, WF)
    if not ok then return out end
    for _, p in ipairs(WF.Closest(WF.Progress(facts, WF:Earned()), 2)) do
        if p.share >= 0.6 then
            out[#out + 1] = { id = "feat:" .. p.feat.id, kind = "collection",
                title = (L["%d more for the feat %s"]):format(p.need - p.have, p.feat.name),
                why = WF.Text(p.feat), minutes = 30, reward = 0.3, relevance = 0.4, verified = true, command = "/ag worldfeats" }
        end
    end
    return out
end)

if E.RegisterSettingAction then
    E:RegisterSettingAction({ id = "worldFeatsClear", section = "map", label = L["Clear world feats"],
        tooltip = L["Forget the dates of the world feats this character reached."], button = L["Clear"],
        run = function() if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.worldFeats = nil end end })
end

local pending = false
local function Soon()
    if not On() or pending then return end
    pending = true
    local run = function()
        pending = false
        local ok, err = pcall(WF.Check, WF)
        if not ok then E:ReportError("world feats", err) end
    end
    if C_Timer and C_Timer.After then C_Timer.After(3, run) else run() end
end
E:RegisterCallback("DISCOVERY_ADDED", Soon)
E:RegisterCallback("PASSPORT_STAMP", Soon)
E:OnGameEvent("QUEST_TURNED_IN", "WorldFeats", Soon)
E:OnGameEvent("ZONE_CHANGED_NEW_AREA", "WorldFeats", Soon)
