-- AetherGuide/GuideRatings.lua
-- Guide ratings (roadmap 4.5 #17): when you finish a guide, a notice above
-- the tracker asks how it was: Liked it or Not for me. Ratings are kept on
-- this computer (account-wide, one per guide) and listed in the text
-- /ag report show gives you to copy, so you can paste them to us. Nothing
-- is ever sent by itself. In the dashboard's Recently finished row, a
-- right-click on a guide changes your rating (liked, not for me, none).
-- The setting "Ask me to rate guides" turns the question off.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local GR = {}
Engine.GuideRatings = GR

GR.ICONS = {
    up = "Interface\\RaidFrame\\ReadyCheck-Ready",
    down = "Interface\\RaidFrame\\ReadyCheck-NotReady",
    none = "Interface\\RaidFrame\\ReadyCheck-Waiting",
}
GR.Now = function() return (time and time()) or os.time() end

Engine:RegisterSetting({
    key = "rateGuides", section = "other", default = true,
    label = "Ask me to rate guides",
    tooltip = "When you finish a guide, a notice above the tracker asks if you liked it. Ratings stay on this computer and are only in the text /ag report show gives you to copy.",
})

-- { [guideId] = { r = "up" or "down", at, title } }, account-wide.
function GR.All()
    if not AetherGuideDB then return {} end
    if type(AetherGuideDB.guideRatings) ~= "table" then AetherGuideDB.guideRatings = {} end
    return AetherGuideDB.guideRatings
end

-- "up", "down" or nil.
function GR.Get(id)
    local r = id and GR.All()[id]
    return type(r) == "table" and (r.r == "up" or r.r == "down") and r.r or nil
end

-- Rate a guide "up" or "down"; nil takes the rating off.
function GR:Set(id, rating, title)
    if type(id) ~= "string" or not AetherGuideDB then return end
    local all = self.All()
    if rating ~= "up" and rating ~= "down" then all[id] = nil; return end
    local g = Engine:GetGuide(id)
    all[id] = { r = rating, at = self.Now(), title = tostring(title or (g and g.title) or id) }
end

-- Right-click order: none, liked, not for me, none.
function GR:Cycle(id)
    local now = self.Get(id)
    local nxt = (now == nil and "up") or (now == "up" and "down") or nil
    self:Set(id, nxt)
    return nxt
end

function GR.Words(rating)
    if rating == "up" then return L["You liked it."] end
    if rating == "down" then return L["Not for you."] end
    return L["Not rated."]
end

---------------------------------------------------------------------------
-- The question when a guide ends
---------------------------------------------------------------------------
-- The notice: Liked it, Not for me, and Start over when the guide ended
-- without handing you on (Repeatable.lua offers that first; this takes its
-- place with all three).
function GR:Ask(guide)
    if type(guide) ~= "table" or not guide.id then return false end
    if Engine:GetSetting("rateGuides") == false or guide.repeatable or self.Get(guide.id) then return false end
    if not Engine.ShowRouteNotice then return false end
    local buttons = {
        { text = L["Liked it"], fn = function() GR:Set(guide.id, "up", guide.title) end },
        { text = L["Not for me"], fn = function() GR:Set(guide.id, "down", guide.title) end },
    }
    local cur = Engine.GetRouteNotice and Engine:GetRouteNotice()
    if cur and cur.id == "startover" and Engine.StartGuideOver then
        buttons[3] = { text = L["Start over"], fn = function() Engine:StartGuideOver(guide.id) end }
    end
    Engine:ShowRouteNotice({
        id = "rate",
        text = (L["You've finished %s. How was it?"]):format(tostring(guide.title or guide.id)),
        buttons = buttons,
        timeout = 60,
    })
    return true
end

-- FinishedGuides.lua says when a guide ends; the question waits a moment so
-- it comes after the guide's other news (the start-over offer, the next guide).
Engine:RegisterCallback("GUIDE_FINISHED_NOTED", function(guide)
    local function Ask() GR:Ask(guide) end
    if C_Timer and C_Timer.After then C_Timer.After(0.2, Engine:Guard("guide ratings", Ask)) else Ask() end
end)

---------------------------------------------------------------------------
-- The dashboard's Recently finished row: your rating, right-click to change
---------------------------------------------------------------------------
local FG = Engine.FinishedGuides
if FG and FG.Items then
    FG.tipLines[#FG.tipLines + 1] = function(id)
        return { { text = GR.Words(GR.Get(id)), color = GR.Get(id) and "gold" or "muted" },
                 { text = L["Right-click to change your rating."], color = "muted" } }
    end
    local items = FG.Items
    function FG.Items(entries)
        local out = items(entries)
        for _, item in ipairs(out) do
            local id = item.entry.id
            item.icon = GR.ICONS[GR.Get(id) or "none"]
            item.rightClick = function()
                GR:Cycle(id)
                local D = Engine.Dashboard
                if D and D:IsShown() then D:RefreshMain() end
            end
        end
        return out
    end
    local D = Engine.Dashboard
    if D and D.AddHomeSection then
        D:AddHomeSection({ id = "finished", order = 30, head = L["Recently finished"], items = FG.Items })
    end
end

---------------------------------------------------------------------------
-- In /ag report's text
---------------------------------------------------------------------------
-- One line per rated guide, newest first.
function GR:CopyLines()
    local list = {}
    for id, r in pairs(self.All()) do
        if type(r) == "table" and (r.r == "up" or r.r == "down") then list[#list + 1] = { id = id, r = r } end
    end
    table.sort(list, function(a, b)
        local ta, tb = tonumber(a.r.at) or 0, tonumber(b.r.at) or 0
        if ta ~= tb then return ta > tb end
        return a.id < b.id
    end)
    if #list == 0 then return nil end
    local lines = { ("AetherGuide guide ratings (%d)"):format(#list) }
    for _, x in ipairs(list) do
        local title = tostring(x.r.title or x.id):gsub("|", " ")
        local day = (date and x.r.at) and date("%Y-%m-%d", x.r.at) or "?"
        lines[#lines + 1] = ("%s | %s | %s | %s"):format(x.id, title, x.r.r == "up" and "liked" or "not for me", day)
    end
    return table.concat(lines, "\n")
end

local SR = Engine.StepReport
if SR and SR.CopyText then
    local copy = SR.CopyText
    function SR:CopyText(...)
        local text = copy(self, ...)
        local ok, more = pcall(GR.CopyLines, GR)
        if ok and more then text = text .. "\n\n" .. more end
        return text
    end
end
