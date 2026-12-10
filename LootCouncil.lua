-- AetherGuide/LootCouncil.lua
-- Loot council helper (4.5, Endgame pack): who in your guild needs what, from
-- everyone's loot wishlist (/ag wishlist, DungeonGear.lua; raid drops can go on
-- it too: /ag wishlist add <item>). Each AetherGuide in the guild shares its
-- character's wishlist when asked; officers can record who got an item, and
-- everyone sees how many items each player has had lately.
--   /ag council               the raid you're in (or on): each boss's drops
--                             someone wants, and who; else every wanted item
--   /ag council <item>        who wants this item (shift-click it)
--   /ag council give <name> <item>   (officers) record who got it
-- When a loot window opens in a raid, the drops someone wants are said in
-- chat with their names: in the raid first, then fewest items lately.
-- Only your guild sees your wishlist, and only with the setting on.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Social = Engine.Social
if not Social then return end

local LC = {}
Engine.LootCouncil = LC
LC.PER_MESSAGE = 25          -- item IDs per message
LC.RECENT = 30 * 86400       -- items given in this time count as "lately"
LC.KEEP_AWARDS = 300
LC.KEEP_WISHES = 45 * 86400  -- a wishlist not heard from in this long is dropped

Engine:RegisterSetting({
    key = "lootCouncil", section = "party", default = true,
    label = "Loot council helper",
    tooltip = "Share your loot wishlist with your guild and see who needs each drop in a raid (/ag council).",
})

local function On() return Engine:GetSetting("lootCouncil") ~= false end
local function Now() return (GetServerTime and GetServerTime()) or (time and time()) or os.time() end
local function Plain(v) return Engine.Plain(v) end
local Say = Social.Say

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------

-- A wishlist as messages: { "id,id,...", ... }.
function LC.Chunks(ids, per)
    per = per or LC.PER_MESSAGE
    local out, cur = {}, {}
    for _, id in ipairs(ids) do
        cur[#cur + 1] = tostring(id)
        if #cur >= per then out[#out + 1] = table.concat(cur, ","); cur = {} end
    end
    if #cur > 0 or #out == 0 then out[#out + 1] = table.concat(cur, ",") end
    return out
end

function LC.ParseIds(text)
    local out = {}
    for id in tostring(text or ""):gmatch("%d+") do out[#out + 1] = tonumber(id) end
    return out
end

-- Items given to a player since `since`.
function LC.Received(awards, name, since)
    local n = 0
    for _, a in ipairs(awards or {}) do
        if a.name == name and (a.at or 0) >= since then n = n + 1 end
    end
    return n
end

-- Who wants an item: { { name, class, inRaid, received, at } }, in the raid
-- first, then fewest items lately, then who wished first.
function LC.Who(wants, id, awards, inRaid, now)
    local out = {}
    for name, w in pairs(wants or {}) do
        if type(w.ids) == "table" and w.ids[id] then
            out[#out + 1] = { name = name, class = w.class, inRaid = inRaid and inRaid[name] or false,
                received = LC.Received(awards, name, (now or Now()) - LC.RECENT), at = w.ids[id] }
        end
    end
    table.sort(out, function(a, b)
        if a.inRaid ~= b.inRaid then return a.inRaid end
        if a.received ~= b.received then return a.received < b.received end
        if a.at ~= b.at then return a.at < b.at end
        return a.name < b.name
    end)
    return out
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
function LC:Store()
    local s = Social:Store("council")
    s.wants = s.wants or {}
    s.awards = s.awards or {}
    return s
end

-- Your own wishlist: { id, ... } and { [id] = time }.
function LC:Mine()
    local DG = Engine.DungeonGear
    local w = DG and DG.Wishes and DG.Wishes() or {}
    local ids, at = {}, {}
    for id, e in pairs(w) do
        if tonumber(id) then ids[#ids + 1] = tonumber(id); at[tonumber(id)] = type(e) == "table" and e.at or 0 end
    end
    table.sort(ids)
    return ids, at
end

function LC:SendMine()
    if not On() or not Social:InGuild() then return end
    local ids = self:Mine()
    local chunks = LC.Chunks(ids)
    local _, class = nil, nil
    if UnitClass then _, class = UnitClass("player") end
    for i, c in ipairs(chunks) do
        Social:Send("LW", { "1", i, #chunks, Plain(class) or "", c }, "GUILD", "council" .. i)
    end
end

-- A wishlist message from a guild member.
function LC:Receive(f, sender)
    if not On() or f[1] ~= "1" or not sender then return end
    local part, total = tonumber(f[2]), tonumber(f[3])
    if not part or not total or total < 1 or part > total or total > 40 then return end
    local s = self:Store()
    local w = s.wants[sender]
    if part == 1 or not w then
        local old = w and w.ids or {}
        w = { ids = {}, class = f[4] ~= "" and f[4] or nil }
        w.old = old
        s.wants[sender] = w
    end
    w.heard = Now()
    for _, id in ipairs(LC.ParseIds(f[5])) do
        w.ids[id] = (w.old and w.old[id]) or Now()
    end
    if part == total then w.old = nil end
end

function LC:Award(name, id, at, by)
    local s = self:Store()
    for _, a in ipairs(s.awards) do
        if a.name == name and a.id == id and math.abs((a.at or 0) - at) < 60 then return false end
    end
    table.insert(s.awards, { name = name, id = id, at = at, by = by })
    while #s.awards > LC.KEEP_AWARDS do table.remove(s.awards, 1) end
    local w = s.wants[name]
    if w and w.ids then w.ids[id] = nil end
    return true
end

function LC:Forget()
    local s, cutoff = self:Store(), Now() - LC.KEEP_WISHES
    for name, w in pairs(s.wants) do if (w.heard or 0) < cutoff then s.wants[name] = nil end end
end

-- Names in your raid or party: { [name] = true }.
function LC:Group()
    local out = {}
    local short = Engine.Comms and Engine.Comms.ShortName or function(n) return n end
    if GetNumGroupMembers and GetRaidRosterInfo and IsInRaid and Plain(IsInRaid()) then
        for i = 1, Plain(GetNumGroupMembers()) or 0 do
            local name = Plain(GetRaidRosterInfo(i))
            if type(name) == "string" then out[short(name)] = true end
        end
    end
    local me = Social:Me()
    if me then out[me] = true end
    return out
end

-- Everyone's wishes, yours included (it may not have come back over the guild channel).
function LC:Wants()
    local s = self:Store()
    local all = {}
    for k, v in pairs(s.wants) do all[k] = v end
    local me = Social:Me()
    if me then
        local ids, at = self:Mine()
        local w = { ids = {} }
        for _, id in ipairs(ids) do w.ids[id] = at[id] end
        if UnitClass then w.class = Plain(select(2, UnitClass("player"))) end
        all[me] = w
    end
    return all
end

function LC:WhoLine(id)
    local who = LC.Who(self:Wants(), id, self:Store().awards, self:Group())
    if #who == 0 then return nil end
    local parts = {}
    for _, w in ipairs(who) do
        local bits = {}
        if not w.inRaid then bits[#bits + 1] = L["not here"] end
        if w.received > 0 then bits[#bits + 1] = (L["%d lately"]):format(w.received) end
        parts[#parts + 1] = w.name .. (#bits > 0 and (" (" .. table.concat(bits, ", ") .. ")") or "")
    end
    return table.concat(parts, ", ")
end

local function Link(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local ok, _, link = pcall(get or function() end, id)
    return (ok and Plain(link)) or (Engine.ItemName and Engine:ItemName(id)) or ("#" .. id)
end

function LC:Items()
    local items = {}
    local g = Engine.RaidChecklist and Engine.RaidChecklist:Guide()
    if g and type(g.bosses) == "table" then
        items[#items + 1] = { text = AetherGuide:ThemeText("|cffffd966") .. (L["%s: drops someone in your guild wants"]):format(g.dungeon or g.title or "?") .. "|r" }
        for _, b in ipairs(g.bosses) do
            for _, id in ipairs(b.loot or {}) do
                local line = self:WhoLine(id)
                if line then items[#items + 1] = { text = ("  %s: %s - %s"):format(b.name or "?", Link(id), line) } end
            end
        end
    else
        items[#items + 1] = { text = AetherGuide:ThemeText("|cffffd966") .. L["Every item someone in your guild wants:"] .. "|r" }
        local seen, ids = {}, {}
        for _, w in pairs(self:Wants()) do
            for id in pairs(w.ids or {}) do if not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
        end
        table.sort(ids)
        for _, id in ipairs(ids) do items[#items + 1] = { text = ("  %s - %s"):format(Link(id), self:WhoLine(id) or "") } end
    end
    if #items == 1 then items[#items + 1] = { text = L["Nobody's wishlist has these drops yet. Add one with /ag wishlist add <item>."] } end
    return items
end

-- Loot window in a raid: who wants each drop.
function LC:LootOpened()
    if not On() or not (IsInRaid and Plain(IsInRaid())) or not (GetNumLootItems and GetLootSlotLink) then return end
    local said = {}
    for slot = 1, Plain(GetNumLootItems()) or 0 do
        local link = Plain(GetLootSlotLink(slot))
        local id = Engine.ItemIdOf and Engine.ItemIdOf(link)
        local line = id and self:WhoLine(id)
        if line then
            said[#said + 1] = id
            Say((L["%s: wanted by %s"]):format(link, line))
        end
    end
    return said
end

Social:Register("LW", function(f, sender) LC:Receive(f, sender) end)
-- Someone asks for wishlists. Everyone in the guild answers, so answer at
-- most once a minute, however many ask (one answer covers them all).
LC.ANSWER_GAP = 60
local answering, answeredAt = false, nil
function LC:Asked(now)
    if not On() or answering then return false end
    now = now or Now()
    if answeredAt and now - answeredAt < LC.ANSWER_GAP then return false end
    answering, answeredAt = true, now
    Social.After(1 + (math.random and math.random() * 8 or 0), function() answering = false; LC:SendMine() end)
    return true
end
Social:Register("LWQ", function() LC:Asked() end)
Social:Register("LA", function(f, sender)
    if not On() or f[1] ~= "1" or not Social:IsOfficer(sender) then return end
    local id, at = tonumber(f[3]), tonumber(f[4])
    if f[2] and f[2] ~= "" and id and at then LC:Award(f[2], id, at, sender) end
end)
Engine:RegisterCallback("ENGINE_READY", function()
    Social.After(45, function()
        if On() and Social:InGuild() then LC:Forget(); LC:SendMine(); Social:Send("LWQ", { "1" }) end
    end)
end)

Engine:RegisterSlash("council", function(rest)
    rest = rest or ""
    if not Social:InGuild() then return Say(L["You're not in a guild."]) end
    if not On() then return Say(L["the loot council helper is off. Turn on \"Loot council helper\" in the settings."]) end
    local name, item = rest:match("^%s*give%s+(%S+)%s+(.+)$")
    if name then
        if not Social:IsOfficer() then return Say(L["only guild officers can do that."]) end
        local id = Engine.ItemIdOf and Engine.ItemIdOf(item)
        if not id then return Say(L["which item? Shift-click it or give its ID."]) end
        local at = Now()
        LC:Award(name, id, at, Social:Me())
        Social:Send("LA", { "1", name, id, at }, "GUILD")
        return Say((L["recorded: %s got %s."]):format(name, Link(id)))
    end
    local id = Engine.ItemIdOf and Engine.ItemIdOf(rest)
    if id then return Say((L["%s: wanted by %s"]):format(Link(id), LC:WhoLine(id) or L["nobody yet"])) end
    if Engine.LoadEndgame then pcall(Engine.LoadEndgame, Engine) end
    LC:SendMine()
    Social:Send("LWQ", { "1" })
    Social:ShowList("LootCouncil", L["Loot council"], LC:Items())
end, L["who in your guild needs each raid drop (/ag council [item] || give <name> <item>)"])

local frame = AetherGuide:EventFrame("LootCouncil")
LC.frame = frame
AetherGuide.SafeRegister(frame, "LOOT_OPENED")
frame:SetScript("OnEvent", Engine:Guard("lootCouncil", function() LC:LootOpened() end))
