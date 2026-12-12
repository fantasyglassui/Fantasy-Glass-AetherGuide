-- AetherGuide/FriendProgress.lua
-- Friend progress (4.5): your friends' levels and where they are, from the
-- game's friends list: a "Friends" card in the dashboard's Settings view
-- and /ag friends. Nothing is sent; the game already knows this.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local FP = {}
Engine.FriendProgress = FP

FP.CARD_NAMES = 3

Engine:RegisterSetting({
    key = "friendsCard", section = "party",
    label = "Friends on the dashboard",
    tooltip = "Show a Friends card in the dashboard with your friends' levels and zones, from your friends list.",
    default = true,
})

local function P(v) return Engine.Plain(v) end

-- Friends from the game: { name, level, class, zone, online }.
function FP:List()
    local out = {}
    local C = C_FriendList
    if C and C.GetNumFriends and C.GetFriendInfoByIndex then
        local n = P(C.GetNumFriends()) or 0
        for i = 1, n do
            local info = C.GetFriendInfoByIndex(i)
            if type(info) == "table" and P(info.name) then
                out[#out + 1] = { name = P(info.name), level = tonumber(P(info.level)) or 0, class = P(info.className),
                    zone = P(info.area), online = P(info.connected) and true or false }
            end
        end
    elseif GetNumFriends and GetFriendInfo then
        for i = 1, (P(GetNumFriends()) or 0) do
            local name, level, class, area, connected = GetFriendInfo(i)
            if P(name) then
                out[#out + 1] = { name = P(name), level = tonumber(P(level)) or 0, class = P(class), zone = P(area), online = P(connected) and true or false }
            end
        end
    end
    return FP.Sort(out)
end

-- Online first, then highest level, then by name. Pure.
function FP.Sort(list)
    table.sort(list, function(a, b)
        if a.online ~= b.online then return a.online end
        if a.level ~= b.level then return a.level > b.level end
        return a.name < b.name
    end)
    return list
end

-- "Anna  24 Mage  Elwynn Forest" (offline friends greyed). Pure.
function FP.Line(f)
    local head = f.level > 0 and ("%s  %d %s"):format(f.name, f.level, f.class or "") or f.name
    head = head:gsub("%s+$", "")
    if not f.online then return AetherGuide:ThemeText("|cff99aabb") .. head .. "  " .. L["(offline)"] .. "|r" end
    if f.zone and f.zone ~= "" then return head .. "  " .. AetherGuide:ThemeText("|cff8899aa") .. f.zone .. "|r" end
    return head
end

-- The card's blurb: "2 online: Anna 24 (Elwynn Forest), Bo 12 (Westfall)". Pure.
function FP.Blurb(list)
    local on = {}
    for _, f in ipairs(list) do if f.online then on[#on + 1] = f end end
    if #list == 0 then return L["Your friends list is empty."] end
    if #on == 0 then return L["No friends online."] end
    local parts = {}
    for i = 1, math.min(#on, FP.CARD_NAMES) do
        local f = on[i]
        parts[i] = (f.zone and f.zone ~= "") and ("%s %d (%s)"):format(f.name, f.level, f.zone) or ("%s %d"):format(f.name, f.level)
    end
    local text = (L["%d online: %s"]):format(#on, table.concat(parts, ", "))
    if #on > FP.CARD_NAMES then text = text .. ", ..." end
    return text
end

function FP:Show()
    if C_FriendList and C_FriendList.ShowFriends then pcall(C_FriendList.ShowFriends) end
    local items = {}
    for _, f in ipairs(self:List()) do items[#items + 1] = { text = FP.Line(f) } end
    if #items == 0 then items[1] = { text = L["Your friends list is empty."] } end
    local S = Engine.Social
    if S then return S:ShowList("Friends", L["Friends"], items) end
    for _, it in ipairs(items) do AetherGuide.Out("  " .. it.text) end
end

-- The dashboard's Settings view gets a Friends card.
local D = Engine.Dashboard
if D and D.SettingsCards then
    local cards = D.SettingsCards
    D.SettingsCards = function(query, ...)
        local list = cards(query, ...)
        local q = type(query) == "string" and query:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
        local title, blurb = L["Friends"], FP.Blurb(FP:List())
        local match = q == "" or title:lower():find(q, 1, true) or (blurb or ""):lower():find(q, 1, true)
        if Engine:GetSetting("friendsCard") ~= false and match then
            -- Before the spec card, which stays last.
            local at = (list[#list] and list[#list].spec) and #list or #list + 1
            table.insert(list, at, { title = title, blurb = blurb, friends = true,
                click = function() if D.Hide then D:Hide() end; FP:Show() end })
        end
        return list
    end
end

local f = AetherGuide:EventFrame("FriendProgress")
AetherGuide.SafeRegister(f, "FRIENDLIST_UPDATE")
f:SetScript("OnEvent", Engine:Guard("friends", function()
    local S = Engine.Social
    if S then
        local items = {}
        for _, fr in ipairs(FP:List()) do items[#items + 1] = { text = FP.Line(fr) } end
        S:Refresh("Friends", items)
    end
end))

Engine:RegisterSlash("friends", function() FP:Show() end, "your friends' levels and zones")
