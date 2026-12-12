-- AetherGuide/Lore.lua
-- 6.0 world lore encyclopedia (6024): the story of the world, zone by zone.
-- Nothing here is written by the add-on: it gathers what's already shipped
-- and what you read in game.
--  * Each zone's history note (the Explorer pack's place notes, Places.lua).
--  * The story chains of the Explorer pack (the "Lore chains" guides): what
--    each one is about and how many of its quests you've done.
--  * The world secrets of the zone (MapSecrets.lua), as a count.
--  * The quests you've done in the zone, by name.
--  * With "Keep the quest stories you read" on: the text of each quest you
--    take and hand in, as the game shows it, kept for this character
--    (AetherGuideCharDB.loreLog, the newest LO.MAX).
--   /ag lore               the zone you're in
--   /ag lore <zone>        another zone
--   /ag lore read [page]   the quest stories you kept for this zone
--   /ag lore chains        every story chain, with how far you are
--   /ag lore all           the zones with a story to tell
--   /ag lore on||off||clear
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = E.Plain

local LO = {}
E.Lore = LO
LO.MAX = 200        -- quest stories kept; the oldest go first
LO.TEXT = 700       -- characters kept of each
LO.PAGE = 3         -- stories shown at a time

E:RegisterSetting({
    key = "loreJournal", section = "quests", default = false,
    label = L["Keep the quest stories you read"],
    tooltip = L["Keep the text of each quest you take and hand in, so /ag lore read can tell a zone's story again. Kept on this computer for this character."],
})

local function On() return E:GetSetting("loreJournal") == true end
local function DJ() return E.Discovery end
local function ZoneName(map) return (DJ() and DJ().ZoneName(map)) or ("#" .. tostring(map)) end
local function Faction()
    local f = UnitFactionGroup and Plain(UnitFactionGroup("player"))
    return f == "Horde" and "Horde" or "Alliance"
end

---------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------
-- Game text made plain: no colour codes or line breaks, one space at a time,
-- at most `max` characters. Pure.
function LO.Clean(text, max)
    if type(text) ~= "string" then return nil end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", " ")
    text = text:gsub("[%c]", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    max = max or LO.TEXT
    if #text > max then text = text:sub(1, max - 3):gsub("%s+%S*$", "") .. "..." end
    return text
end

-- A story chain's opening note: "Title, as a story: what it's about. 7
-- quests, in story order." gives "what it's about". Pure.
function LO.Intro(note)
    if type(note) ~= "string" then return nil end
    local body = note:match("as a story:%s*(.+)$") or note
    body = body:gsub("%s*%d+ quests?, in story order%.?%s*$", "")
    return body ~= "" and body or nil
end

---------------------------------------------------------------------------
-- The shipped story chains
---------------------------------------------------------------------------
function LO:Chains()
    local P = E.Places
    if P then P:EnsureData() end
    local faction = Faction()
    local out = {}
    for id, g in pairs(E:GetAllGuides() or {}) do
        if g.category == "Lore chains" and (g.faction == "Both" or g.faction == faction) and type(g.steps) == "table" then
            local first = g.steps[1]
            local quests, seen = {}, {}
            for _, s in ipairs(g.steps) do
                local q = tonumber(s.questId)
                if q and s.action == "ACCEPT" and not seen[q] then seen[q] = true; quests[#quests + 1] = q end
            end
            local done = 0
            for _, q in ipairs(quests) do if E:IsQuestDone(q) then done = done + 1 end end
            out[#out + 1] = { id = id, title = tostring(g.title or id):gsub("^Lore:%s*", ""),
                intro = first and LO.Intro(first.note), map = first and first.zoneMapId,
                quests = quests, done = done }
        end
    end
    table.sort(out, function(a, b) return a.title < b.title end)
    return out
end

function LO.ChainLine(c)
    if #c.quests == 0 then return c.title end
    if c.done >= #c.quests then return (L["%s: the whole story (%d quests)"]):format(c.title, #c.quests) end
    return (L["%s: %d of %d quests done"]):format(c.title, c.done, #c.quests)
end

---------------------------------------------------------------------------
-- The quest stories you read
---------------------------------------------------------------------------
function LO:Log()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.loreLog) ~= "table" then AetherGuideCharDB.loreLog = {} end
    return AetherGuideCharDB.loreLog
end

-- Keep a story { q, title, map, text, at }; a quest already kept is
-- replaced. Drops the oldest past `cap`. Pure on the list.
function LO.Keep(list, entry, cap)
    if type(entry) ~= "table" or not entry.q or not entry.text then return nil end
    for i = #list, 1, -1 do if list[i].q == entry.q then table.remove(list, i) end end
    list[#list + 1] = entry
    while #list > (cap or LO.MAX) do table.remove(list, 1) end
    return entry
end

LO.pending = {}

local function QuestId() return Plain(GetQuestID and GetQuestID()) end

function LO:OnDetail()
    if not On() then return end
    local q = tonumber(QuestId())
    if not q then return end
    local map = DJ() and DJ():CurrentZone()
    local n = 0
    for _ in pairs(self.pending) do n = n + 1 end
    if n >= 50 then self.pending = {} end
    self.pending[q] = { title = LO.Clean(Plain(GetTitleText and GetTitleText()), 120),
        text = LO.Clean(Plain(GetQuestText and GetQuestText()), LO.TEXT), map = map }
end

function LO:OnComplete()
    if not On() then return end
    local q = tonumber(QuestId())
    if not q then return end
    local p = self.pending[q] or { map = DJ() and DJ():CurrentZone() }
    self.pending[q] = p
    p.title = p.title or LO.Clean(Plain(GetTitleText and GetTitleText()), 120)
    p.reward = LO.Clean(Plain(GetRewardText and GetRewardText()), LO.TEXT)
end

function LO:OnTurnedIn(q)
    q = tonumber(q)
    local p = q and self.pending[q]
    if not p then return end
    self.pending[q] = nil
    if not On() then return end
    local text = p.text
    if p.reward then text = text and (text .. " ... " .. p.reward) or p.reward end
    text = LO.Clean(text, LO.TEXT * 2)
    if not text then return end
    LO.Keep(self:Log(), { q = q, title = p.title or (E.QuestTitle and E:QuestTitle(q)) or ("#" .. q), map = p.map,
        text = text, at = E.Now and E.Now() or 0 })
end

function LO:Stories(map)
    local out = {}
    for _, e in ipairs(self:Log()) do if e.map == map then out[#out + 1] = e end end
    return out
end

---------------------------------------------------------------------------
-- A zone's story
---------------------------------------------------------------------------
-- The quests you've done in a zone, by name (the zone's quest list from
-- Atlas.lua): names, how many done, how many there are.
function LO:DoneQuests(map)
    local MA = E.Mastery
    local qs = MA and MA.ZoneQuests and MA:ZoneQuests()[map] or {}
    local names = {}
    for _, q in ipairs(qs) do
        if E:IsQuestDone(q) then names[#names + 1] = (E.QuestTitle and E:QuestTitle(q)) or ("#" .. q) end
    end
    return names, #qs
end

function LO:ShowZone(map)
    local P = E.Places
    if P then P:EnsureData() end
    local any = false
    if P and P.notes[map] then
        P:ShowNote(map, E:GetSetting("narratePlaceNotes"))
        any = true
    else
        E:Print(ZoneName(map) .. ":")
    end
    for _, c in ipairs(self:Chains()) do
        if c.map == map then
            AetherGuide.Out("  " .. (L["Story: %s."]):format(LO.ChainLine(c)))
            if c.intro then AetherGuide.Out("    " .. c.intro) end
            any = true
        end
    end
    local names, total = self:DoneQuests(map)
    if #names > 0 then
        local shown = {}
        for i = 1, math.min(6, #names) do shown[i] = names[i] end
        local more = #names > 6 and (" " .. (L["and %d more"]):format(#names - 6)) or ""
        AetherGuide.Out("  " .. (L["From the quests you've done here (%d of %d): %s%s."]):format(#names, total, table.concat(shown, ", "), more))
        any = true
    end
    local MS = E.MapSecrets
    local secrets = MS and #MS:For(map) or 0
    if secrets > 0 then
        AetherGuide.Out("  " .. (L["%d world secrets here: /ag secrets."]):format(secrets))
        any = true
    end
    local stories = self:Stories(map)
    if #stories > 0 then
        AetherGuide.Out("  " .. (L["%d quest stories you kept here: /ag lore read."]):format(#stories))
        any = true
    elseif not On() then
        AetherGuide.Out("  " .. L["/ag lore on keeps the story of each quest you take, to read again here."])
    end
    if not any then E:Print(L["No story known for this place yet. Notes and story chains come with the Explorer and achievements pack."]) end
end

function LO:Read(map, page)
    local stories = self:Stories(map)
    if #stories == 0 then
        E:Print(On() and L["No quest stories kept here yet. They're kept as you take and hand in quests."]
            or L["No quest stories kept. /ag lore on keeps them from now on."])
        return
    end
    local pages = math.ceil(#stories / LO.PAGE)
    page = math.max(1, math.min(pages, page or 1))
    E:Print((L["%s, from your quests (page %d of %d):"]):format(ZoneName(map), page, pages))
    for i = (page - 1) * LO.PAGE + 1, math.min(#stories, page * LO.PAGE) do
        local e = stories[i]
        AetherGuide.Out("  " .. E:ThemeText("|cffffd966") .. tostring(e.title) .. "|r " .. tostring(e.text))
    end
    if page < pages then AetherGuide.Out("  " .. (L["/ag lore read %d for more."]):format(page + 1)) end
end

-- /ag lore (Places.lua owns the word; it hands the rest here).
function LO:Command(rest)
    rest = tostring(rest or "")
    local word, arg = rest:lower():match("^%s*(%S*)%s*(.-)%s*$")
    local D = DJ()
    if word == "on" or word == "off" then
        E:SetSetting("loreJournal", word == "on")
        E:Print(word == "on" and L["Quest stories are kept from now on: /ag lore read in a zone tells them again."]
            or L["Quest stories are no longer kept. The ones you have stay until /ag lore clear."])
        return
    end
    if word == "clear" then
        local log = self:Log()
        for i = #log, 1, -1 do log[i] = nil end
        E:Print(L["Your kept quest stories were cleared."])
        return
    end
    if word == "read" then
        local page = tonumber(arg)
        local map = (arg ~= "" and not page) and D:FindZone(arg) or D:CurrentZone()
        if not map then E:Print(L["No zone by that name."]); return end
        return self:Read(map, page)
    end
    if word == "chains" then
        local list = self:Chains()
        if #list == 0 then E:Print(L["No story chains known. They come with the Explorer and achievements pack."]); return end
        E:Print(L["The story chains for your side:"])
        for _, c in ipairs(list) do
            AetherGuide.Out(("  %s (%s)"):format(LO.ChainLine(c), c.map and ZoneName(c.map) or ""))
        end
        return
    end
    if word == "all" then
        local zones = {}
        local P = E.Places
        if P then P:EnsureData() end
        for map in pairs(P and P.notes or {}) do zones[map] = zones[map] or { map = map, note = true, chains = 0, stories = 0 } end
        for _, c in ipairs(self:Chains()) do
            if c.map then
                zones[c.map] = zones[c.map] or { map = c.map, chains = 0, stories = 0 }
                zones[c.map].chains = zones[c.map].chains + 1
            end
        end
        for _, e in ipairs(self:Log()) do
            if e.map then
                zones[e.map] = zones[e.map] or { map = e.map, chains = 0, stories = 0 }
                zones[e.map].stories = zones[e.map].stories + 1
            end
        end
        local list = {}
        for _, z in pairs(zones) do z.name = ZoneName(z.map); list[#list + 1] = z end
        if #list == 0 then E:Print(L["No story known yet. Notes and story chains come with the Explorer and achievements pack."]); return end
        table.sort(list, function(a, b) return a.name < b.name end)
        E:Print(L["Zones with a story (/ag lore <zone> to read one):"])
        for _, z in ipairs(list) do
            local bits = {}
            if z.note then bits[#bits + 1] = L["history"] end
            if z.chains > 0 then bits[#bits + 1] = (L["%d story chains"]):format(z.chains) end
            if z.stories > 0 then bits[#bits + 1] = (L["%d of your quest stories"]):format(z.stories) end
            AetherGuide.Out(("  %s: %s"):format(z.name, table.concat(bits, ", ")))
        end
        return
    end
    local map = rest:match("%S") and D:FindZone(rest) or D:CurrentZone()
    if not map then E:Print(L["No zone by that name."]); return end
    self:ShowZone(map)
end

E:OnGameEvent("QUEST_DETAIL", "Lore", function() LO:OnDetail() end)
E:OnGameEvent("QUEST_COMPLETE", "Lore", function() LO:OnComplete() end)
E:OnGameEvent("QUEST_TURNED_IN", "Lore", function(_, q) LO:OnTurnedIn(q) end)
