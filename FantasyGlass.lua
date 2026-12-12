-- AetherGuide/FantasyGlass.lua
-- Works with Fantasy Glass UI through its public API (FantasyGlassUI_API, version 1),
-- when it's installed. Without it nothing here runs.
--
--   * The tracker takes the Fantasy Glass UI theme's border and accent colors, and
--     follows theme changes (/ag fgui turns this off and on).
--   * An info bar piece with the current step and distance.
--   * /fgui ag, an AetherGuide button on the Tools tab, and an "Ask the guide" answer.
--   * The tracker joins Fantasy Glass UI's move mode.
--   * A small handshake: AetherGuide notes what this Fantasy Glass UI can do and
--     greets it if it listens (Extensions.lua, AetherGuide.API.Hello/GetProduct).
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local function API()
    local fg = _G.FantasyGlassUI_API
    if type(fg) == "table" and (tonumber(fg.version) or 0) >= 1 then return fg end
    return nil
end

function Engine:IsFantasyGlassLinked()
    return API() ~= nil
end

local function MatchOn()
    return not (AetherGuideDB and AetherGuideDB.matchFantasyGlass == false)
end

-- Copy the theme's colors onto the tracker.
local function MatchTheme()
    -- The full look (colours, opacity, fonts) is in FantasyGlassLook.lua.
    local Look = Engine.FantasyGlassLook
    if Look then if MatchOn() then Look:Apply(true) end return end
    local fg = API()
    if not fg or not MatchOn() or type(fg.GetColor) ~= "function" then return end
    local ok, r, g, b = pcall(fg.GetColor, "border")
    if not ok or type(r) ~= "number" then
        ok, r, g, b = pcall(fg.GetColor, "accent")
    end
    if ok and type(r) == "number" and type(g) == "number" and type(b) == "number" then
        Engine:SyncExternalGlassTheme({ borderColor = { r, g, b, 0.70 } })
    end
end
Engine.MatchFantasyGlassTheme = MatchTheme

-- The tracker's own position is kept in AetherGuideDB.point. Moving it in Fantasy
-- Glass UI's move mode stops it with StopMovingOrSizing, so save from there too.
local function SavePosition(frame)
    if not AetherGuideDB or not frame or not frame.GetPoint then return end
    local point, _, relPoint, x, y = frame:GetPoint(1)
    if point and type(x) == "number" then
        AetherGuideDB.point = { point, "UIParent", relPoint or point, x, y }
    end
end

local registered = false
local function Register()
    if registered then return end
    local fg = API()
    if not fg then return end
    registered = true
    -- The handshake (8.0): note what this Fantasy Glass UI can do, and greet it
    -- with AetherGuide's side if it listens (Extensions.lua).
    if Engine.Extensions and Engine.Extensions.GreetFantasyGlass then
        pcall(Engine.Extensions.GreetFantasyGlass, Engine.Extensions, fg)
    end

    local tracker = _G.AetherGuideTrackerFrame

    -- Move mode. Registered before AetherGuide restores its own saved spot, so the
    -- spot AetherGuide saved last (from either way of moving it) wins.
    if tracker and type(fg.RegisterPanel) == "function" then
        if pcall(fg.RegisterPanel, tracker, "aetherguide", "AetherGuide") and hooksecurefunc then
            hooksecurefunc(tracker, "StopMovingOrSizing", SavePosition)
        end
    end

    if type(fg.RegisterInfoPiece) == "function" then
        pcall(fg.RegisterInfoPiece, "aetherguide:step", L["AetherGuide step"], function()
            local step = Engine:GetActiveStep()
            if not step then return nil end
            local text = Engine:DescribeStep(step)
            if not text then return nil end
            -- Cut on a whole letter: translations use letters longer than one byte.
            if #text > 48 then text = text:sub(1, 46):gsub("[\192-\255][\128-\191]*$", "") .. "..." end
            local yards = Engine.GetDistanceToStep and Engine:GetDistanceToStep(step)
            if yards and yards < 100000 then
                text = ("%s · %s"):format(text, L["%d yds"]:format(math.floor(yards + 0.5)))
            end
            return text
        end)
    end

    local function RunSlash(rest)
        if SlashCmdList and SlashCmdList["AETHERGUIDE"] then
            SlashCmdList["AETHERGUIDE"](rest or "")
        end
    end
    if type(fg.RegisterCommand) == "function" then
        pcall(fg.RegisterCommand, "ag", RunSlash, L["AetherGuide: show or hide the tracker (/fgui ag config for its settings)"])
    end
    if type(fg.RegisterToolWindow) == "function" then
        pcall(fg.RegisterToolWindow, "AetherGuide", function() RunSlash("") end)
    end
    if type(fg.RegisterGuideTopic) == "function" then
        pcall(fg.RegisterGuideTopic, {
            title = "AetherGuide",
            text = L["AetherGuide is a questing guide: it shows your next step, points the way and moves on by itself. Type /ag to show or hide it, /ag config for its settings, or click the guide name on the tracker to pick a route."],
            keys = "aetherguide quest questing guide leveling route tracker arrow",
            command = "/ag",
        })
    end
    if type(fg.OnThemeChanged) == "function" then
        pcall(fg.OnThemeChanged, MatchTheme)
    end
end

-- AetherGuide's own look: Gold trim. (A theme saved before 3.5 is often the
-- old blue default, so going back to it isn't what "AetherGuide's look"
-- means; /ag theme picks any other.)
local function OwnLook()
    local T = Engine.GlassThemes
    if not T then return end
    T:Apply(T.list[1])
end

-- The choice in settings (Tracker and display): Fantasy Glass UI's colors, or AetherGuide's
-- own look. Same saved value as /ag fgui.
Engine:RegisterSetting({
    key = "matchFantasyGlass", section = "display", default = true,
    label = L["Match Fantasy Glass UI"],
    tooltip = L["On: the tracker, arrow, dashboard and panels take your Fantasy Glass UI colours, opacity and fonts. Off: AetherGuide's own Gold trim look (/ag theme picks another). Only matters when Fantasy Glass UI is installed."],
    onChange = function(on)
        if on == false then OwnLook() else MatchTheme() end
    end,
})

-- Called by UI.lua when AetherGuide starts, just before it restores the tracker's spot.
function Engine.FantasyGlassBeforePosition()
    Register()
    MatchTheme()
end

-- /ag fgui: match the Fantasy Glass UI theme, or keep AetherGuide's own colors.
function Engine:ToggleFantasyGlassMatch()
    if not AetherGuideDB then return end
    AetherGuideDB.matchFantasyGlass = not MatchOn()
    if not API() then
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["Fantasy Glass UI isn't loaded, so there's no theme to match."])
        return
    end
    if MatchOn() then
        MatchTheme()
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["matching your Fantasy Glass UI theme."])
    else
        OwnLook()
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["using its own colours. Pick them in /ag config."])
    end
end

local integrationEvents=AetherGuide:EventFrame("FantasyGlass")
AetherGuide.SafeRegister(integrationEvents, "ADDON_LOADED")
integrationEvents:SetScript("OnEvent",Engine:Guard("Fantasy Glass late load",function(_,_,name)
    if name=="FantasyGlassUI" then Engine.FantasyGlassBeforePosition() end
end))
