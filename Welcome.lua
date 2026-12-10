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
W.NEWS_VERSION = "4.5"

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
    L["The arrow shows more: a ring that fills as you finish objectives, a pulse when you arrive, red near danger, floor hints, and the way back to your body after a death."],
    L["The dashboard replays guides you finished, filters guides by tags, lists guides you can finish in under an hour, and has its own key in Key Bindings."],
    L["While questing: kill credit and quest loot left behind, hand-ins at one quest giver counted, chain progress, quest XP per minute, missed pickups and a full quest log warning."],
    L["Travel: walk or fly advice, when to wait for your Hearthstone, mount reminders, boat times on the map and when swimming is shorter."],
    L["Safety: a danger score and patrol warnings under the step, death reports (/ag deaths), and on Hardcore characters a safe spot for each step, a low health sound and an overpull warning."],
    L["Comfort: lite mode, safe mode, reduced motion, colour-blind palettes, a dyslexia-friendly font, sound cues, a left-handed layout, and /ag help lists every command by topic."],
    L["Settings have two new sections, Safety and hardcore and Professions, so each switch is where you'd look for it."],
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
