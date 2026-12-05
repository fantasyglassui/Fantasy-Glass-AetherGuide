-- AetherGuide/Welcome.lua
-- Two small windows, each shown once:
--   * first time AetherGuide runs: pick the tracker's look, place the arrow,
--     and pick a route (or let "Go there" above the tracker pick one);
--   * after updating to 3.6: what moved and what's new.
-- /ag welcome and /ag news show them again.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local W = {}
Engine.Welcome = W
W.NEWS_VERSION = "3.6"

local function Window(name, width)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f:SetSize(width, 100)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    Engine.ApplyGlassStyle(f, 0.95)
    Engine.AddHeaderBand(f, 32)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 14, -9)
    Engine:StyleTitle(title, 15)
    f.title = title
    f.y = -46
    f:Hide()
    if UISpecialFrames then UISpecialFrames[#UISpecialFrames + 1] = name end
    return f
end

local function Line(f, text, indent)
    local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("TOPLEFT", 16 + (indent or 0), f.y)
    fs:SetWidth(f:GetWidth() - 32 - (indent or 0))
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    f.y = f.y - math.max(14, fs:GetStringHeight() or 14) - 8
    return fs
end

local function Buttons(f, list)
    local x = 16
    local row = {}
    for _, b in ipairs(list) do
        local btn = Engine.CreateGlassButton(f, b.width or 110, 24, b.text)
        btn:SetPoint("TOPLEFT", x, f.y)
        btn:SetScript("OnClick", b.fn)
        if b.primary then Engine.StylePrimary(btn) end
        x = x + (b.width or 110) + 8
        row[#row + 1] = btn
    end
    f.y = f.y - 34
    return row
end

local function Finish(f)
    f:SetHeight(-f.y + 6)
end

---------------------------------------------------------------------------
-- First time
---------------------------------------------------------------------------
local welcome
function W:ShowWelcome()
    if not welcome then
        welcome = Window("AetherGuideWelcomeFrame", 420)
        welcome.title:SetText(L["Welcome to AetherGuide"])
        Line(welcome, L["How should the tracker look?"])
        local look = Buttons(welcome, {
            { text = L["Full tracker"], width = 130, fn = function()
                if AetherGuideDB then AetherGuideDB.compact = false end
                if Engine.ApplyCompactMode then Engine.ApplyCompactMode() end
            end },
            { text = L["Slim bar"], width = 130, fn = function()
                if AetherGuideDB then AetherGuideDB.compact = true end
                if Engine.ApplyCompactMode then Engine.ApplyCompactMode() end
            end },
        })
        welcome.look = look
        Line(welcome, L["The arrow is the ring in the middle of your screen. Drag it where you like, then right-click it to lock it there."])
        Line(welcome, L["Where to start: AetherGuide offers the best route for your level above the tracker. Click Go there, or pick a route yourself."])
        Buttons(welcome, {
            { text = L["Pick a route"], width = 130, fn = function()
                if Engine.OpenGuideMenu then Engine:OpenGuideMenu() end
            end },
            { text = L["Done"], width = 90, primary = true, fn = function() welcome:Hide() end },
        })
        Finish(welcome)
    end
    if AetherGuideDB then AetherGuideDB.firstRun = nil end
    if Engine.SetArrowLocked then Engine:SetArrowLocked(false) end
    welcome:Show()
    return welcome
end

---------------------------------------------------------------------------
-- After updating
---------------------------------------------------------------------------
local news
W.NEWS = {
    L["New in 3.6: dungeon floor diagrams and boss loot (/ag dungeonroute), bosses tracked by the game's encounter IDs, boss lists for Forever's new dungeons, and crafting guides from 1 to 300."],
    L["New in 3.5: more pages in the activity center (/ag adventure) for groups, battlegrounds, exploration, gold, events and travel, a guide check (/ag guidecheck) and a skill-up planner for crafting (/ag recipeplan)."],
    L["AetherGuide is now two folders: AetherGuide and, if you bought the campaign or packs, AetherGuide_Content. Delete the old AetherGuide_Starter, AetherGuide_Campaign and pack folders from Interface\\AddOns; AetherGuide lists any that are left in chat."],
    L["The arrow has its own window. Drag it anywhere, then right-click it to lock it. Next, and the quest item when a step has one, sit beside it."],
    L["The gear on the tracker opens settings. The minus button turns the tracker into a slim bar."],
    L["The next three steps show above the tracker's buttons, with how many you've killed or collected."],
    L["Faster leveling routes, step-by-step class quest walkthroughs, and short sessions as a campaign setting (Quests)."],
}
function W:ShowNews()
    if not news then
        news = Window("AetherGuideNewsFrame", 460)
        news.title:SetText((L["What's new in AetherGuide %s"]):format(W.NEWS_VERSION))
        for _, text in ipairs(W.NEWS) do Line(news, "|cffffd96a-|r " .. text, 0) end
        Buttons(news, { { text = L["Got it"], width = 100, primary = true, fn = function() news:Hide() end } })
        Finish(news)
    end
    if AetherGuideDB then AetherGuideDB.seenNews = W.NEWS_VERSION end
    news:Show()
    return news
end

-- At login: the welcome for a new player, the news for someone who updated.
function W:Check()
    if not AetherGuideDB then return end
    if AetherGuideDB.firstRun then
        self:ShowWelcome()
        AetherGuideDB.seenNews = W.NEWS_VERSION
    elseif AetherGuideDB.seenNews ~= W.NEWS_VERSION then
        self:ShowNews()
    end
end

Engine:RegisterCallback("ENGINE_READY", function()
    if C_Timer and C_Timer.After then C_Timer.After(3, function() W:Check() end) else W:Check() end
end)

Engine:RegisterSlash("welcome", function() W:ShowWelcome() end, "/ag welcome: the first-time setup again")
Engine:RegisterSlash("news", function() W:ShowNews() end, "/ag news: what's new in this version")
