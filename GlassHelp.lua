-- AetherGuide/GlassHelp.lua
-- 10.0 (10-204): a help page for each Modern Glass page (Today, Guides,
-- Tools, the tracker and the tracker's Settings menu), in the dashboard in
-- the Glass look. The words are ProductHelp.lua's PH.GLASS; a "?" opens
-- them: in the dashboard's header (for the page you're on), on the tracker
-- beside Settings, and as Help in the tracker's Settings menu. Each page
-- can show the Glass tour again (GlassWelcome.lua) and has the full help
-- center a click away.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local C, G = E.ConceptA, E.GlassFrame
if not (C and G) then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GH = {}
E.GlassHelp = GH
local Card = C.Card

local function Fighting() return C.U and C.U.Fighting and C.U.Fighting() or false end

-- The help page for a dashboard tab (anything else on the dashboard is a
-- tool of the Tools page).
GH.FOR_TAB = { home = "today", guides = "guides", tools = "tools" }
function GH.PageFor(tab) return GH.FOR_TAB[tab] or "tools" end

-- The page's cards: what it's for, a line for each part, then the actions.
function GH.Cards(id)
    local PH = E.ProductHelp
    local page = PH and PH.GlassPage and PH:GlassPage(id)
    if not page then return { Card(L["Help"], { L["This page couldn't be read. /ag bug has the details."] }) } end
    local lines = { { label = page.about, tone = "body" } }
    for _, text in ipairs(page.lines) do lines[#lines + 1] = text end
    local fromTracker = id == "tracker" or id == "trackermenu"
    local actions = {
        { label = fromTracker and L["Close"] or L["Back"], primary = true, run = function()
            if fromTracker then C:Hide() else C:CloseEmbedded() end
        end },
    }
    local GW = E.GlassWelcome
    if page.tour and GW then
        actions[#actions + 1] = { label = L["Show the tour again"], run = function() GW:StartTour(true) end }
    end
    if PH.OpenFrom then
        local back = { label = page.title, run = function() GH:Open(id) end }
        actions[#actions + 1] = { label = L["Help center"], run = function()
            if Fighting() then return end
            C:Hide()
            PH:OpenFrom(id == "trackermenu" and "tracker" or id == "today" and "dashboard" or id == "guides" and "leveling"
                or id == "tools" and "tools" or "tracker", back)
        end }
    end
    local card = Card(page.title, lines, actions, nil, nil, "help", "guide")
    card.kicker = L["Help"]
    return { card }
end

for _, id in ipairs({ "today", "guides", "tools", "tracker", "trackermenu" }) do
    local key = "@help:" .. id
    C.CARD_PAGES[key] = function() return GH.Cards(id) end
    C.EMBED_TITLES[key] = L["Help"]
end

-- Open a page's help in the dashboard (not in a fight).
function GH:Open(id)
    if Fighting() then
        if C.Notify then C:Notify(L["Not in a fight. Try again after it."]) end
        return false
    end
    if id == "tracker" or id == "trackermenu" then
        if C.glassMenu then C.glassMenu:Hide() end
        C:SetTab("home")
    end
    C:OpenEmbedded("@help:" .. id, L["Help"])
    if not C:IsShown() then C:Show() end
    self.last = id
    return true
end

-- The "?" in the dashboard's header: help for the page you're on.
function GH:OpenForDashboard()
    return self:Open(GH.PageFor(C.tab))
end

-- The older help button of the dashboard (C:OpenHelp): the Glass pages.
do
    local base = C.OpenHelp
    function C:OpenHelp(...)
        if self.modernGlass and C.Enabled() then return GH:OpenForDashboard() end
        if base then return base(self, ...) end
    end
end
