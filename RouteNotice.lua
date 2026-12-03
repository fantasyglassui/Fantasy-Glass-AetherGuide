-- AetherGuide/RouteNotice.lua
-- A small glass bar above the tracker for route news that needs an answer:
-- "Start here?", "Skipped 3 quests (Undo)", "This route has a choice".
-- One notice at a time; a newer one replaces the older. Without the tracker
-- (tests, or the UI failed to load) notices are kept in Engine.lastNotice only.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

local bar, text, buttons
local current

local function Build()
    if bar then return bar end
    local tracker = _G and _G.AetherGuideTrackerFrame
    if not (tracker and UIParent and Engine.CreateGlassButton and Engine.ApplyGlassStyle) then return nil end
    bar = CreateFrame("Frame", "AetherGuideRouteNotice", tracker, "BackdropTemplate")
    bar:SetHeight(46)
    -- Above the tracker, clear of the zone suggestion bar (28 high, 4 above).
    bar:SetPoint("BOTTOMLEFT", tracker, "TOPLEFT", 0, 36)
    bar:SetPoint("BOTTOMRIGHT", tracker, "TOPRIGHT", 0, 36)
    Engine.ApplyGlassStyle(bar, 0.92)
    bar:SetFrameStrata("MEDIUM")
    bar:Hide()

    text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", 8, -6)
    text:SetPoint("RIGHT", -8, 0)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(true)
    text:SetMaxLines(2)

    buttons = {}
    for i = 1, 3 do
        local b = Engine.CreateGlassButton(bar, 74, 18, "")
        if i == 1 then
            b:SetPoint("BOTTOMRIGHT", -6, 4)
        else
            b:SetPoint("RIGHT", buttons[i - 1], "LEFT", -4, 0)
        end
        b:Hide()
        buttons[i] = b
    end
    return bar
end

-- Show a notice. opts = { id, text, buttons = { { text, fn }, ... } (up to 3,
-- shown right to left), timeout = seconds (optional) }. Clicking any button
-- closes the notice after running its fn.
function Engine:ShowRouteNotice(opts)
    if type(opts) ~= "table" then return end
    current = opts
    self.lastNotice = opts
    if not Build() then return end
    text:SetText(opts.text or "")
    for i, b in ipairs(buttons) do
        local def = opts.buttons and opts.buttons[i]
        if def then
            b:SetText(def.text)
            b:SetScript("OnClick", Engine:Guard("notice " .. tostring(opts.id), function()
                Engine:HideRouteNotice(opts.id)
                if def.fn then def.fn() end
            end))
            b:Show()
        else
            b:Hide()
        end
    end
    bar:Show()
    if opts.timeout and C_Timer and C_Timer.After then
        C_Timer.After(opts.timeout, function()
            if current == opts then Engine:HideRouteNotice(opts.id) end
        end)
    end
end

-- Hide the notice (only if it's the one with this id, when an id is given).
function Engine:HideRouteNotice(id)
    if id and current and current.id ~= id then return end
    current = nil
    self.lastNotice = nil
    if bar then bar:Hide() end
end

function Engine:GetRouteNotice()
    return current
end
