-- AetherGuide/Tour.lua
-- First-run tour (roadmap 4.5 #100): after the welcome window closes the
-- first time, a small card walks you round the screen in four stops: the
-- tracker, the arrow, the dashboard and where to get help. Each stop sits
-- beside the part it talks about; Next moves on, Close ends it. It runs
-- once by itself; /ag tour runs it again any time.
-- 7.0 (#7097, #7098): the card also runs the chapters of Getting started
-- and the tutorials (Onboarding.lua): Tour:Run(stops, onDone). A stop with
-- check = function() moves on by itself once you've done what it asks
-- (its "try" line says what); Next still skips it.
-- 8.2 (8244): a stop with show = function() opens what it talks about
-- (a demonstration) when the card gets to it.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Tour = {}
Engine.Tour = Tour

-- Each stop: what it's about, the text, and the frame it sits beside.
Tour.STOPS = {
    { title = "The tracker", text = "Your step: what to do, where, and the objectives. Back, Skip and Steps are under it; the gear opens the dashboard and the minus makes it a slim bar.",
      target = function() return _G.AetherGuideTrackerFrame end },
    { title = "The arrow", text = "Points to the step and says how far it is. Drag it anywhere, right-click it to lock it. It turns into a tick when you're there.",
      target = function() return Engine.ArrowWindow and Engine.ArrowWindow.frame end },
    { title = "The dashboard", text = "Every guide, what you're on, your characters and settings in one window. Open it with the gear on the tracker, /ag dashboard, or the minimap button's right-click menu.",
      target = function() return _G.AetherGuideTrackerFrame end },
    { title = "Help", text = "/ag help lists every command, /ag faq answers common questions, /ag see makes things easier to see, and /ag bug makes a report for us. That's the tour: /ag tour shows it again.",
      target = function() return nil end },
}

function Tour:Card()
    if self.card then return self.card end
    if not (CreateFrame and UIParent and Engine.CreateGlassButton) then return nil end
    local c = CreateFrame("Frame", "AetherGuideTourCard", UIParent, "BackdropTemplate")
    c:SetSize(260, 120)
    c:SetFrameStrata("DIALOG")
    c:SetClampedToScreen(true)
    c:EnableMouse(true)
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(c, 0.96) end
    if Engine.RoundGlass then Engine.RoundGlass(c, 10) end
    c.title = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    c.title:SetPoint("TOPLEFT", 12, -10)
    c.count = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    c.count:SetPoint("TOPRIGHT", -12, -12)
    c.body = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    c.body:SetPoint("TOPLEFT", 12, -30)
    c.body:SetPoint("RIGHT", -12, 0)
    c.body:SetJustifyH("LEFT")
    if c.body.SetWordWrap then c.body:SetWordWrap(true) end
    c.next = Engine.CreateGlassButton(c, 80, 22, L["Next"])
    c.next:SetPoint("BOTTOMRIGHT", -10, 10)
    if Engine.StylePrimary then Engine.StylePrimary(c.next) end
    c.next:SetScript("OnClick", function() Tour:Next() end)
    c.close = Engine.CreateGlassButton(c, 70, 22, L["Close"])
    c.close:SetPoint("RIGHT", c.next, "LEFT", -6, 0)
    c.close:SetScript("OnClick", function() Tour:Stop() end)
    if Engine.Access and Engine.Access.StyleText then
        Engine.Access:StyleText(c.title); Engine.Access:StyleText(c.body)
    end
    c:Hide()
    if UISpecialFrames then table.insert(UISpecialFrames, "AetherGuideTourCard") end
    self.card = c
    return c
end

-- Beside the target: to its right, or its left when there's no room.
local function Place(c, target)
    c:ClearAllPoints()
    if target and target.IsShown and target:IsShown() and target.GetRight then
        local right = target:GetRight() or 0
        local room = (UIParent:GetWidth() or 0) - right
        if room > 280 then c:SetPoint("TOPLEFT", target, "TOPRIGHT", 12, 0)
        else c:SetPoint("TOPRIGHT", target, "TOPLEFT", -12, 0) end
    else
        c:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    end
end

function Tour:Stops() return self.stops or self.STOPS end

function Tour:Show(i)
    local stops = self:Stops()
    local stop = stops[i]
    if not stop then return self:Stop(true) end
    local c = self:Card()
    self.at = i
    if not c then return nil end
    c.title:SetText(L[stop.title])
    c.count:SetText(("%d / %d"):format(i, #stops))
    local body = L[stop.text]
    if stop.try then body = body .. "\n\n" .. (Engine.ThemeText and Engine:ThemeText("|cff66d9ff") or "|cff66d9ff") .. L["Try it:"] .. "|r " .. L[stop.try] end
    c.body:SetText(body)
    c.next:SetText(i == #stops and L["Done"] or L["Next"])
    -- 8.2 (8244): a demonstration stop opens the tool it talks about first.
    if type(stop.show) == "function" then pcall(stop.show) end
    local ok, target = pcall(stop.target)
    Place(c, ok and target or nil)
    c:SetHeight(64 + (c.body.GetStringHeight and c.body:GetStringHeight() or 40))
    c:Show()
    return c
end

function Tour:Start()
    if AetherGuideDB then AetherGuideDB.tourSeen = true end
    self.stops, self.onDone = nil, nil
    return self:Show(1)
end

-- Another set of stops on the same card; onDone runs when the last one's
-- Done is pressed (not on Close).
function Tour:Run(stops, onDone)
    if type(stops) ~= "table" or #stops == 0 then return nil end
    self.stops, self.onDone = stops, onDone
    return self:Show(1)
end

function Tour:Next() return self:Show((self.at or 0) + 1) end
function Tour:Stop(finished)
    local done = finished and self.onDone
    self.at, self.stops, self.onDone = nil, nil, nil
    if self.card then self.card:Hide() end
    if done then pcall(done) end
end

-- A stop that waits for you: moves on once its check is true.
function Tour:CheckStop()
    local stop = self.at and self:Stops()[self.at]
    if not (stop and type(stop.check) == "function") then return false end
    local ok, done = pcall(stop.check)
    if ok and done then self:Next(); return true end
    return false
end
if Engine.RegisterNavigationTask then
    Engine:RegisterNavigationTask("tourCheck", 1, function()
        local stop = Tour.at and Tour:Stops()[Tour.at]
        return stop ~= nil and type(stop.check) == "function"
    end, function() Tour:CheckStop() end)
end

Engine:RegisterSlash("tour", function() Tour:Start() end, L["a short walk round the tracker, the arrow and the dashboard"])

-- The first time the welcome window closes, the tour starts.
do
    local W = Engine.Welcome
    if W and W.ShowWelcome then
        local show = W.ShowWelcome
        function W:ShowWelcome(...)
            local f = show(self, ...)
            if f and f.HookScript and not f.agTour then
                f.agTour = true
                f:HookScript("OnHide", function()
                    if AetherGuideDB and not AetherGuideDB.tourSeen then Tour:Start() end
                end)
            end
            return f
        end
    end
end
