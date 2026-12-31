-- AetherGuide/RaidSignup.lua
-- Raid sign-up helper (roadmap #198): sign-ups and a role count, inside
-- the game.
--   Officers:  /ag signup new <raid and time>   e.g. new Molten Core, Friday 8pm
--              /ag signup close <n>
--   Everyone:  /ag signup                       the raids, role counts and names
--              /ag signup yes|maybe|no [tank|healer|dps] [n]
-- Without a number you answer the newest raid; your role is remembered per
-- character. Raids come only from officers (Social.lua). Nothing leaves the game.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Social = Engine.Social
if not Social then return end

local SU = {}
Engine.RaidSignup = SU

SU.KEEP = 5            -- raids kept
SU.KEEP_DAYS = 14

Engine:RegisterSetting({
    key = "raidSignups", section = "party",
    label = "Raid sign-ups",
    tooltip = "See the raids your guild's officers post and sign up with your role in /ag signup. Stays inside the game.",
    default = true,
})

local function On() return Engine:GetSetting("raidSignups") and true or false end
local function ServerNow() return (GetServerTime and GetServerTime()) or (time and time()) or os.time() end
local Say = Social.Say

SU.ANSWERS = { yes = true, maybe = true, no = true }
SU.ROLES = { tank = true, healer = true, dps = true }

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------
-- "yes healer 2" -> "yes", "healer", 2 (any order).
function SU.ParseAnswer(text)
    local answer, role, n
    for word in tostring(text or ""):lower():gmatch("%S+") do
        if SU.ANSWERS[word] then answer = word
        elseif SU.ROLES[word] then role = word
        elseif word == "heal" or word == "healer" or word == "heals" then role = "healer"
        elseif word == "damage" or word == "dd" then role = "dps"
        elseif tonumber(word) then n = tonumber(word) end
    end
    return answer, role, n
end

-- { tank = n, healer = n, dps = n, yes = n, maybe = n, no = n } for a raid's sign-ups.
function SU.Count(signups)
    local c = { tank = 0, healer = 0, dps = 0, yes = 0, maybe = 0, no = 0 }
    for _, s in pairs(signups or {}) do
        c[s.answer] = (c[s.answer] or 0) + 1
        if s.answer == "yes" and SU.ROLES[s.role] then c[s.role] = c[s.role] + 1 end
    end
    return c
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
function SU:Raids()
    local store = Social:Store("signups")
    store.raids = store.raids or {}
    local cutoff = ServerNow() - self.KEEP_DAYS * 86400
    for i = #store.raids, 1, -1 do
        if (store.raids[i].at or 0) < cutoff then table.remove(store.raids, i) end
    end
    return store.raids
end

function SU:Find(id)
    for i, r in ipairs(self:Raids()) do if r.id == id then return r, i end end
end

function SU:Add(raid)
    local raids = self:Raids()
    local old = self:Find(raid.id)
    if old then old.title, old.closed = raid.title, raid.closed; return old end
    raid.signups = raid.signups or {}
    table.insert(raids, raid)
    table.sort(raids, function(a, b) return (a.at or 0) < (b.at or 0) end)
    while #raids > self.KEEP do table.remove(raids, 1) end
    return raid
end

function SU:MyRole()
    local role = AetherGuideCharDB and AetherGuideCharDB.raidRole
    return SU.ROLES[role] and role or "dps"
end

function SU:SendRaid(r)
    Social:Send("GU", { "1", r.id, Social.Clean(r.title, 80), r.by or "", r.at or 0, r.closed and 1 or 0 }, "GUILD", "signupRaid" .. r.id)
end

function SU:SendAnswer(r)
    local mine = r.signups[Social:Me() or "?"]
    if not mine then return end
    local _, class = UnitClass and UnitClass("player")
    Social:Send("GUR", { "1", r.id, mine.answer, mine.role or "", class or "" }, "GUILD", "signupAnswer" .. r.id)
end

function SU:Items()
    local items = {}
    local raids = self:Raids()
    for n = #raids, 1, -1 do
        local r = raids[n]
        local c = SU.Count(r.signups)
        local head = (L["%d. %s%s: %d tanks, %d healers, %d dps (%d yes, %d maybe, %d no)"]):format(n, r.title,
            r.closed and (" " .. L["(closed)"]) or "", c.tank, c.healer, c.dps, c.yes, c.maybe, c.no)
        items[#items + 1] = { text = AetherGuide:ThemeText("|cffffd966") .. head .. "|r" }
        for _, answer in ipairs({ "yes", "maybe", "no" }) do
            local names = {}
            for name, s in pairs(r.signups) do
                if s.answer == answer then
                    names[#names + 1] = (answer == "yes" and s.role) and ("%s (%s)"):format(name, L[s.role] or s.role) or name
                end
            end
            table.sort(names)
            if #names > 0 then items[#items + 1] = { text = "   " .. (L[answer] or answer) .. ": " .. table.concat(names, ", ") } end
        end
    end
    if #items == 0 then items[1] = { text = L["No raids posted. Officers post one with /ag signup new <raid and time>."] } end
    return items
end

Social:Register("GU", function(f, sender)
    if not On() or f[1] ~= "1" or not Social:IsOfficer(sender) then return end
    local id, title, at = f[2], f[3], tonumber(f[5])
    if not (id and id:match("^%w+$") and title ~= "" and at) then return end
    local isNew = not SU:Find(id)
    SU:Add({ id = id, title = title, by = sender, at = at, closed = f[6] == "1" })
    if isNew and f[6] ~= "1" then
        Say((L["%s posted a raid: %s. Sign up with /ag signup yes, maybe or no."]):format(sender, title))
    end
    Social:Refresh("RaidSignup", SU:Items())
end)
Social:Register("GUR", function(f, sender)
    if not On() or f[1] ~= "1" then return end
    local r = SU:Find(f[2])
    if not r or r.closed or not SU.ANSWERS[f[3]] then return end
    r.signups[sender] = { answer = f[3], role = SU.ROLES[f[4]] and f[4] or nil, class = f[5] ~= "" and f[5] or nil }
    Social:Refresh("RaidSignup", SU:Items())
end)
Social:Register("GUQ", function()
    if not On() then return end
    Social.Answer("GUQ", function()
        for _, r in ipairs(SU:Raids()) do
            if r.by == Social:Me() or Social:IsOfficer() then SU:SendRaid(r) end
            SU:SendAnswer(r)
        end
    end)
end)
Engine:RegisterCallback("ENGINE_READY", function()
    Social.After(30, function() if On() and Social:InGuild() then Social:Send("GUQ", { "1" }) end end)
end)

Engine:RegisterSlash("signup", function(rest)
    rest = rest or ""
    if not Social:InGuild() then return Say(L["You're not in a guild."]) end
    if not On() then return Say(L["raid sign-ups are off. Turn on \"Raid sign-ups\" in the settings."]) end
    local cmd, args = rest:match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()
    if cmd == "new" or cmd == "close" then
        if not Social:IsOfficer() then return Say(L["only guild officers can do that."]) end
        if cmd == "new" then
            local title = Social.Clean(args, 80)
            if title == "" then return Say(L["type the raid and when, e.g. /ag signup new Molten Core, Friday 8pm"]) end
            local now = ServerNow()
            local r = SU:Add({ id = ("%x%x"):format(now, math.random and math.random(0, 255) or 0), title = title, by = Social:Me(), at = now })
            -- 11.0: an officer posting a raid is their own choice (SharingConsent.lua).
            if Engine.SharingConsent and Engine.SharingConsent.Act then Engine.SharingConsent:Act({ "GU" }, "GUILD") end
            SU:SendRaid(r)
            return Say((L["raid posted: %s."]):format(title))
        end
        local raids = SU:Raids()
        local r = raids[tonumber(args) or #raids]
        if not r then return Say(L["no such raid."]) end
        r.closed = true
        SU:SendRaid(r)
        return Say((L["sign-ups closed for %s."]):format(r.title))
    end
    local answer, role, n = SU.ParseAnswer(rest)
    if answer then
        local raids = SU:Raids()
        local r = raids[n or #raids]
        if not r then return Say(L["no such raid."]) end
        if r.closed then return Say((L["sign-ups for %s are closed."]):format(r.title)) end
        if role and AetherGuideCharDB then AetherGuideCharDB.raidRole = role end
        role = role or SU:MyRole()
        r.signups[Social:Me() or "?"] = { answer = answer, role = role }
        SU:SendAnswer(r)
        Social:Refresh("RaidSignup", SU:Items())
        return Say((L["you answered %s for %s, as %s."]):format(L[answer] or answer, r.title, L[role] or role))
    end
    Social:Send("GUQ", { "1" })
    Social:ShowList("RaidSignup", L["Raid sign-ups"], SU:Items())
end, "raid sign-ups and role counts (/ag signup yes||maybe||no [tank||healer||dps])")
--@L "tank"
--@L "healer"
--@L "dps"
--@L "yes"
--@L "maybe"
--@L "no"
