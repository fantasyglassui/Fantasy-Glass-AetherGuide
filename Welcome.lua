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
W.NEWS_VERSION = "9.0"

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
    -- The first welcome keeps the settings as they are, for /ag setup undo (9268).
    local PX = Engine.ProductExperience
    if AetherGuideDB and AetherGuideDB.firstRun and PX and PX.KeepBeforeSetup then PX:KeepBeforeSetup() end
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
    L["Every step can show what backs it and where it came from (/ag report evidence); step reports export without your name, and a fix is tried on a copy first (/ag report fix)."],
    L["Steadier and quicker: big data loads a piece at a time, a feature that keeps failing turns itself off, and /ag perf live measures your logins, memory and frame times."],
    L["Leveling: the experience of the hand-ins ahead (/ag pace range), checkpoints that keep your place when the route changes (/ag campaign checkpoints) and careful Hardcore plans (/ag risk lock)."],
    L["Professions and gold: materials set aside for your projects (/ag reserve), fishing and gathering tools (/ag fishing) and endgame plans for your role (/ag endgame)."],
    L["Your data: its size, how long history is kept, and your progress to export or bring back (/ag savedata); settings to copy by section, sealed so a damaged copy shows (/ag settings export)."],
    L["Shared routes keep their author, licence and the game build they're for (/ag studio community); known issues and help after an update (/ag changes issues)."],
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

Engine:RegisterSlash("welcome", function() W:ShowWelcome() end, "the first-time setup again")
Engine:RegisterSlash("news", function() W:ShowNews() end, "what's new in this version")
