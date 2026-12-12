-- AetherGuide/ZoneStories.lua
-- 7.0 Aether Living World: zone story completion (7074). How far you are in
-- the documented storylines of each zone and region: the story chains the
-- Explorer pack ships (Lore.lua's "Lore chains" guides), counted from the
-- quests you've handed in. Nothing is written here: the chains, their order
-- and their quests are the pack's.
--   /ag lore stories            every region and zone with a story, and how far you are
--   /ag lore stories <zone>     that zone's stories: done, how many quests, the next one
--   /ag lore stories next       point the arrow at the next quest of a story here
-- When a story is finished you're told once (and it goes in your chronicle
-- when that's on). The next quest of a story in your zone is offered to the
-- Adventure Director; the stories are in universal search. With "Zone story
-- under the step" on, a line under the step says how far you are here.
-- Nothing is saved here.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local LO = E.Lore
if not LO then return end

local ZS = {}
E.ZoneStories = ZS

ZS.CACHE = 30     -- seconds the story list is kept between looks

E:RegisterSetting({
    key = "zoneStoryLine", section = "display", default = false,
    label = L["Zone story under the step"],
    tooltip = L["A line under the step: how far you are in the stories of the zone you're in, from the Explorer pack's story chains. /ag lore stories shows them all."],
})

local function P(v) return E.Plain(v) end
local function Now() return (time and time()) or os.time() end
local function Clock() return (GetTime and P(GetTime())) or os.clock() end
local function ZoneName(map) return (E.Discovery and E.Discovery.ZoneName(map)) or ("#" .. tostring(map)) end
local function Pct(a, b) if not b or b <= 0 then return 0 end return math.floor(a * 100 / b + 0.5) end

---------------------------------------------------------------------------
-- The stories (pure parts first)
---------------------------------------------------------------------------
-- The first quest of a chain you haven't handed in. Pure: isDone(q).
function ZS.NextQuest(chain, isDone)
    for _, q in ipairs(chain.quests or {}) do
        if not isDone(q) then return q end
    end
    return nil
end

-- Zones from chains: { { map, chains = {}, done, total, qdone, qtotal } },
-- most finished first. Pure.
function ZS.ByZone(chains)
    local by, out = {}, {}
    for _, c in ipairs(chains) do
        if c.map and #c.quests > 0 then
            local z = by[c.map]
            if not z then z = { map = c.map, chains = {}, done = 0, total = 0, qdone = 0, qtotal = 0 }; by[c.map] = z; out[#out + 1] = z end
            z.chains[#z.chains + 1] = c
            z.total = z.total + 1
            if c.done >= #c.quests then z.done = z.done + 1 end
            z.qdone, z.qtotal = z.qdone + c.done, z.qtotal + #c.quests
        end
    end
    table.sort(out, function(a, b)
        local sa, sb = a.qdone / a.qtotal, b.qdone / b.qtotal
        if sa ~= sb then return sa > sb end
        return a.map < b.map
    end)
    return out
end

-- Zones grouped by region (parent map): { { region, name, zones, done, total, qdone, qtotal } }. Pure: parentOf(map) -> id, name.
function ZS.ByRegion(zones, parentOf)
    local by, out = {}, {}
    for _, z in ipairs(zones) do
        local id, name = parentOf(z.map)
        id = id or 0
        local r = by[id]
        if not r then r = { region = id, name = name or L["Other places"], zones = {}, done = 0, total = 0, qdone = 0, qtotal = 0 }; by[id] = r; out[#out + 1] = r end
        r.zones[#r.zones + 1] = z
        r.done, r.total = r.done + z.done, r.total + z.total
        r.qdone, r.qtotal = r.qdone + z.qdone, r.qtotal + z.qtotal
    end
    table.sort(out, function(a, b) return tostring(a.name) < tostring(b.name) end)
    return out
end

-- Chains finished now that weren't in `known` ({ [id] = time }). Pure.
function ZS.NewlyDone(chains, known)
    local out = {}
    for _, c in ipairs(chains) do
        if #c.quests > 0 and c.done >= #c.quests and not known[c.id] then out[#out + 1] = c end
    end
    return out
end

---------------------------------------------------------------------------
-- Live
---------------------------------------------------------------------------
ZS.cache = nil
function ZS:Chains()
    local now = Clock()
    if self.cache and now - self.cache.at < ZS.CACHE then return self.cache.list end
    local ok, list = pcall(LO.Chains, LO)
    list = ok and list or {}
    self.cache = { at = now, list = list }
    return list
end
function ZS:Forget() self.cache = nil end

function ZS:Zones() return ZS.ByZone(self:Chains()) end

local function Parent(map)
    local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    local parent = type(info) == "table" and P(info.parentMapID) or nil
    if not parent or parent == 0 then return nil end
    local pinfo = C_Map.GetMapInfo(parent)
    return parent, type(pinfo) == "table" and P(pinfo.name) or nil
end

function ZS:Regions() return ZS.ByRegion(self:Zones(), Parent) end

function ZS:Zone(map)
    for _, z in ipairs(self:Zones()) do if z.map == map then return z end end
    return nil
end

local function Done(q) return E:IsQuestDone(q) end

-- The ACCEPT step of a chain's next quest (for where it starts).
function ZS:NextStep(chain)
    local q = ZS.NextQuest(chain, Done)
    if not q then return nil end
    local g = E.GetGuide and E:GetGuide(chain.id)
    for _, s in ipairs(g and g.steps or {}) do
        if s.action == "ACCEPT" and tonumber(s.questId) == q then return s, q end
    end
    return nil, q
end

local function QuestName(q) return (E.QuestTitle and E:QuestTitle(q)) or ("#" .. tostring(q)) end

function ZS.ChainLine(c)
    if c.done >= #c.quests then return (L["%s: done (%d quests)"]):format(c.title, #c.quests) end
    return (L["%s: %d of %d quests"]):format(c.title, c.done, #c.quests)
end

-- Note a story finished, once. What's finished at login is learned quietly
-- (kept in memory only), so only a story you finish now is announced.
ZS.known = nil
function ZS:Check(quiet)
    self:Forget()
    local seed = self.known == nil
    self.known = self.known or {}
    local fresh = ZS.NewlyDone(self:Chains(), self.known)
    local turned = self.turned or {}
    self.turned = {}
    for _, c in ipairs(fresh) do
        self.known[c.id] = true
        -- Only a story the quest you just handed in finished is news (a pack
        -- loaded later brings stories you'd already finished).
        local mine = false
        for _, q in ipairs(c.quests) do if turned[q] then mine = true; break end end
        if mine and not (seed or quiet) then
            E:Print((L["Story finished: %s. You've done all %d of its quests."]):format(c.title, #c.quests))
            if E.ChronicleAdd then E:ChronicleAdd("story", (L["Finished the story %s"]):format(c.title), { map = c.map }) end
        end
    end
    return fresh
end

-- How many stories you've finished, of how many.
function ZS:Totals()
    local done, total = 0, 0
    for _, z in ipairs(self:Zones()) do done, total = done + z.done, total + z.total end
    return done, total
end

ZS.dirty = false
ZS.turned = {}
E:OnGameEvent("QUEST_TURNED_IN", "ZoneStories", function(_, q)
    q = tonumber(P(q))
    if q then ZS.turned[q] = true end
    ZS.dirty = true
end)
E:RegisterNavigationTask("zoneStories", 3, function() return ZS.dirty end, function()
    ZS.dirty = false
    local ok, err = pcall(ZS.Check, ZS)
    if not ok and E.ReportError then E:ReportError("zone stories", err) end
end)
E:RegisterCallback("ENGINE_READY", function()
    if E.AddJob then
        E:AddJob("zoneStories", function() pcall(ZS.Check, ZS, true); return true end, { owner = "ZoneStories" })
    else
        pcall(ZS.Check, ZS, true)
    end
end)

---------------------------------------------------------------------------
-- /ag lore stories (Lore.lua owns /ag lore; this adds a word)
---------------------------------------------------------------------------
function ZS:ShowAll()
    local regions = self:Regions()
    if #regions == 0 then E:Print(L["No story chains known. They come with the Explorer and achievements pack."]); return end
    local done, total = 0, 0
    for _, r in ipairs(regions) do done, total = done + r.done, total + r.total end
    E:Print((L["Your stories: %d of %d finished."]):format(done, total))
    for _, r in ipairs(regions) do
        AetherGuide.Out("  " .. E:ThemeText("|cffffd966") .. (L["%s: %d of %d stories, %d%% of their quests"]):format(r.name, r.done, r.total, Pct(r.qdone, r.qtotal)) .. "|r")
        for _, z in ipairs(r.zones) do
            AetherGuide.Out("    " .. (L["%s: %d of %d stories (%d of %d quests)"]):format(ZoneName(z.map), z.done, z.total, z.qdone, z.qtotal))
        end
    end
    AetherGuide.Out("  " .. L["/ag lore stories <zone> for one zone; /ag lore <zone> for its history."])
end

function ZS:ShowZone(map)
    local z = self:Zone(map)
    if not z then E:Print((L["No story chains known for %s."]):format(ZoneName(map))); return end
    E:Print((L["The stories of %s: %d of %d finished."]):format(ZoneName(map), z.done, z.total))
    for _, c in ipairs(z.chains) do
        AetherGuide.Out("  " .. ZS.ChainLine(c))
        if c.intro then AetherGuide.Out("    " .. c.intro) end
        local _, q = self:NextStep(c)
        if q then AetherGuide.Out("    " .. (L["Next: %s."]):format(QuestName(q))) end
    end
    if z.done < z.total then AetherGuide.Out("  " .. L["/ag lore stories next points the arrow at where the next one starts."]) end
end

-- The next unfinished story quest in a zone, with where it starts.
function ZS:NextHere(map)
    local z = map and self:Zone(map)
    for _, c in ipairs(z and z.chains or {}) do
        if c.done < #c.quests then
            local s, q = self:NextStep(c)
            if q then return c, q, s end
        end
    end
    return nil
end

function ZS:PointNext()
    local DJ = E.Discovery
    local map = DJ and DJ:CurrentZone()
    local c, q, s = self:NextHere(map)
    if not c then E:Print(L["No unfinished story here."]); return false end
    local m, x, y
    if s and E.GetStepPoint then m, x, y = E:GetStepPoint(s) end
    local MP = E.MyPins
    if m and MP and MP:PointAt(m, x, y, QuestName(q)) then
        E:Print((L["The arrow points at where %s starts (%s)."]):format(QuestName(q), c.title))
        return true
    end
    E:Print((L["Next in %s: %s. Where it starts isn't known."]):format(c.title, QuestName(q)))
    return false
end

local command = LO.Command
function LO:Command(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    if (word or ""):lower() == "stories" then
        if arg == "" then return ZS:ShowAll() end
        if arg:lower() == "next" then return ZS:PointNext() end
        local map = E.Discovery and E.Discovery:FindZone(arg)
        if not map then E:Print(L["No zone by that name."]); return end
        return ZS:ShowZone(map)
    end
    return command(self, rest)
end

---------------------------------------------------------------------------
-- Under the step, the Adventure Director, search, the dashboard
---------------------------------------------------------------------------
local lineCache = {}
E:RegisterNoteLine("zoneStory", function()
    if E:GetSetting("zoneStoryLine") ~= true then return nil end
    local DJ = E.Discovery
    local map = DJ and DJ:CurrentZone()
    if not map then return nil end
    local now = Clock()
    local c = lineCache[map]
    if c and now - c.at < ZS.CACHE then return c.text end
    local z = ZS:Zone(map)
    local text
    if z and z.done < z.total then
        text = E:ThemeText("|cffe6cc80") .. (L["Stories here: %d of %d finished (%d of %d quests)"]):format(z.done, z.total, z.qdone, z.qtotal) .. "|r"
    end
    E.BoundedSet(lineCache, map, { at = now, text = text }, 32)
    return text
end, 82)

if E.RegisterOpportunitySource then
    E:RegisterOpportunitySource("zoneStories", function(ctx)
        local DJ = E.Discovery
        local map = DJ and DJ:CurrentZone()
        local z = map and ZS:Zone(map)
        local out = {}
        for _, c in ipairs(z and z.chains or {}) do
            if c.done < #c.quests then
                local _, q = ZS:NextStep(c)
                if q and not (C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q)) then
                    out[#out + 1] = { id = "story:" .. tostring(c.id), kind = "story",
                        title = (L["Continue the story %s: %s"]):format(c.title, QuestName(q)),
                        why = (L["%d of %d quests done in this story, here in your zone"]):format(c.done, #c.quests),
                        minutes = 15, difficulty = 1, reward = 0.4, relevance = 0.5 + 0.4 * (c.done / #c.quests),
                        verified = false, command = "/ag lore stories next" }
                end
            end
        end
        return out
    end)
end

if E.RegisterKnowledgeProvider then
    E:RegisterKnowledgeProvider("story", {
        search = function(query, limit)
            local out = {}
            for _, c in ipairs(ZS:Chains()) do
                if #out >= (limit or 10) then break end
                if c.title:lower():find(query, 1, true) or (c.map and ZoneName(c.map):lower():find(query, 1, true)) then
                    out[#out + 1] = { id = c.id, title = c.title, detail = ZS.ChainLine(c),
                        command = c.map and ("/ag lore stories " .. ZoneName(c.map)) or "/ag lore stories" }
                end
            end
            return out
        end,
        inspect = function(id)
            for _, c in ipairs(ZS:Chains()) do
                if c.id == id then
                    local lines = { ZS.ChainLine(c) }
                    if c.intro then lines[#lines + 1] = c.intro end
                    local _, q = ZS:NextStep(c)
                    if q then lines[#lines + 1] = (L["Next: %s."]):format(QuestName(q)) end
                    return lines
                end
            end
        end,
    })
end

function ZS.HomeItems()
    local DJ = E.Discovery
    local map = DJ and DJ:CurrentZone()
    local z = map and ZS:Zone(map)
    if not z then return {} end
    local out = {}
    for _, c in ipairs(z.chains) do
        if #out >= 4 then break end
        if c.done < #c.quests then
            out[#out + 1] = { text = ("%s %d/%d"):format(c.title, c.done, #c.quests),
                tip = function()
                    local lines = { c.intro }
                    local _, q = ZS:NextStep(c)
                    if q then lines[#lines + 1] = (L["Next: %s."]):format(QuestName(q)) end
                    return c.title, lines
                end,
                click = function() ZS:ShowZone(map) end }
        end
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "zoneStories", order = 81, head = L["Stories in this zone"], items = function() return ZS.HomeItems() end })
end
