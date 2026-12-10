-- AetherGuide/TalentMarks.lua
-- Marks on the game's talent window (class guides, 4.0): a gold ring on the
-- next talent of your spec, small numbers on the few after it, a line saying
-- "next: <talent> (rank r/m)" and a Spec button that cycles the builds.
--
-- The order comes from TalentOrder.lua. The window is the game's own
-- (Blizzard_TalentUI, loaded on demand): its update function is hooked once it
-- exists, and the marks are redrawn after every update, so a window opened
-- before the class guide's pack loaded gets its marks on the next update.
-- Without a class guide (pack not owned) nothing is drawn and the window
-- looks exactly as before. Nothing here spends points.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local TM = { hooked = false }
Engine.TalentMarks = TM

local EDGE_ART = "Interface\\AddOns\\AetherGuide\\Art\\RoundEdge"
local FILL_ART = "Interface\\AddOns\\AetherGuide\\Art\\RoundFill"
local SHOWN = 5 -- the next talent and the four after it

Engine:RegisterSetting({
    key = "talentMarks", section = "quests",
    label = "Mark the next talent",
    tooltip = "On the game's talent window, ring the next talent of your spec and number the few after it. Needs the class guides (Dungeons and classes pack).",
    default = true,
    onChange = function() if TM.Refresh then TM:Refresh() end end,
})

local function Gold()
    if Engine.HexRGB and Engine.EdgeHex then return Engine:HexRGB(Engine:EdgeHex()) end
    return 0.85, 0.68, 0.25
end

-- Which mark a talent button carries ("ring", a number as text, or nil).
local marks = {}
function TM:MarkOf(button) return button and marks[button] or nil end

local function Ring()
    if TM.ring then return TM.ring end
    local f = CreateFrame("Frame", nil, PlayerTalentFrame)
    f.edge = f:CreateTexture(nil, "OVERLAY")
    f.edge:SetTexture(EDGE_ART)
    f.edge:SetAllPoints(f)
    f.glow = f:CreateTexture(nil, "ARTWORK")
    f.glow:SetTexture(FILL_ART)
    f.glow:SetAllPoints(f)
    f:Hide()
    TM.ring = f
    return f
end

local numbers = {}
local function Number(i)
    if numbers[i] then return numbers[i] end
    local f = CreateFrame("Frame", nil, PlayerTalentFrame)
    f:SetSize(16, 16)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.text:SetPoint("CENTER", f, "CENTER", 0, 0)
    if Engine.RoundGlass then Engine.RoundGlass(f, "pill") end
    f:Hide()
    numbers[i] = f
    return f
end

-- Spec button: the next build, round and round.
local function CycleSpec()
    local TO = Engine.TalentOrder
    local builds = TO and TO:Builds()
    if not builds or #builds == 0 then return end
    local cur, at = TO:Spec(), 1
    for i, b in ipairs(builds) do if cur and b.id == cur.id then at = i end end
    TO:SetSpec(builds[at % #builds + 1].id)
    TM:Refresh()
end

local function SpecTooltip(btn)
    if not GameTooltip then return end
    local TO = Engine.TalentOrder
    local builds = TO and TO:Builds(true)
    GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
    GameTooltip:SetText(L["Talent spec"], 1, 0.85, 0.4, 1, true)
    GameTooltip:AddLine(L["Click for the next build. The ringed talent is the next one to take; the numbers show the order after it."], 1, 1, 1, true)
    if builds then GameTooltip:AddLine(TO.BuildList(builds, TO:Spec(true)), 0.8, 0.8, 0.8, true) end
    GameTooltip:AddLine(L["Also: /ag spec <name>."], 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
end

local function Header()
    if TM.header then return TM.header end
    local h = CreateFrame("Frame", nil, PlayerTalentFrame, "BackdropTemplate")
    h:SetSize(320, 26)
    -- Just above the window's title, clear of the trees.
    h:SetPoint("BOTTOMLEFT", PlayerTalentFrame, "TOPLEFT", 64, -8)
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(h, 0.85) end
    if Engine.RoundGlass then Engine.RoundGlass(h, "pill") end
    local fs = h:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", h, "LEFT", 12, 0)
    fs:SetPoint("RIGHT", h, "RIGHT", -120, 0)
    fs:SetJustifyH("LEFT")
    h.next = fs
    local btn = Engine.CreateGlassButton and Engine.CreateGlassButton(h, 108, 20, "") or CreateFrame("Button", nil, h)
    if Engine.RoundGlass then Engine.RoundGlass(btn, "pill") end
    if Engine.StylePrimary then Engine.StylePrimary(btn) end
    btn:SetPoint("RIGHT", h, "RIGHT", -3, 0)
    btn:SetScript("OnClick", function() CycleSpec() end)
    btn:SetScript("OnEnter", SpecTooltip)
    btn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    h.spec = btn
    h:Hide()
    TM.header = h
    return h
end

local function HideAll()
    for b in pairs(marks) do marks[b] = nil end
    if TM.ring then TM.ring:Hide() end
    for _, n in pairs(numbers) do n:Hide() end
    if TM.header then TM.header:Hide() end
end

-- The talent button showing talent `index` of the shown tree.
local function ButtonFor(index)
    for i = 1, tonumber(MAX_NUM_TALENTS) or 40 do
        local b = _G["PlayerTalentFrameTalent" .. i]
        if not b then break end
        local id = b.GetID and b:GetID() or i
        if id == index and (not b.IsShown or b:IsShown()) then return b end
    end
end

local function Place(f, b, inset)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", b, "TOPLEFT", -inset, inset)
    f:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", inset, -inset)
    if f.SetFrameLevel and b.GetFrameLevel then f:SetFrameLevel((b:GetFrameLevel() or 1) + 3) end
    f:Show()
end

function TM:Refresh()
    if not PlayerTalentFrame then return end
    HideAll()
    if not Engine:GetSetting("talentMarks") then return end
    local TO = Engine.TalentOrder
    if not (TO and TO:Builds()) then return end
    local spec = TO:Spec()
    if not spec then return end
    local r, g, b = Gold()

    local tab = PanelTemplates_GetSelectedTab and PanelTemplates_GetSelectedTab(PlayerTalentFrame) or 1
    for _, u in ipairs(TO:Upcoming(SHOWN)) do
        if u.tab == tab then
            local btn = ButtonFor(u.index)
            if btn and not marks[btn] then
                if u.order == 1 then
                    local ring = Ring()
                    ring.edge:SetVertexColor(r, g, b, 1)
                    ring.glow:SetVertexColor(r, g, b, 0.18)
                    Place(ring, btn, 5)
                    marks[btn] = "ring"
                else
                    local n = Number(u.order)
                    n.text:SetText(tostring(u.order))
                    n.text:SetTextColor(r, g, b)
                    if n.SetBackdropColor then n:SetBackdropColor(0.05, 0.04, 0.02, 0.85) end
                    if n.SetBackdropBorderColor then n:SetBackdropBorderColor(r, g, b, 1) end
                    n:ClearAllPoints()
                    n:SetPoint("TOPLEFT", btn, "TOPLEFT", -6, 6)
                    if n.SetFrameLevel and btn.GetFrameLevel then n:SetFrameLevel((btn:GetFrameLevel() or 1) + 4) end
                    n:Show()
                    marks[btn] = tostring(u.order)
                end
            end
        end
    end

    local h = Header()
    h.next:SetText(TO:NextText() or L["your build is complete."])
    h.next:SetTextColor(r, g, b)
    h.spec:SetText((L["Spec: %s"]):format(spec.name or spec.id))
    h:Show()
end

local function TryHook()
    if TM.hooked then return end
    if type(PlayerTalentFrame_Update) == "function" and hooksecurefunc then
        hooksecurefunc("PlayerTalentFrame_Update", Engine:Guard("talent marks", function() TM:Refresh() end))
        TM.hooked = true
    end
end

local function RefreshIfOpen()
    if PlayerTalentFrame and PlayerTalentFrame.IsShown and PlayerTalentFrame:IsShown() then TM:Refresh() end
end

Engine:RegisterCallback("TALENT_SPEC_CHANGED", RefreshIfOpen)

local events = AetherGuide:EventFrame("TalentMarks")
AetherGuide.SafeRegister(events, "ADDON_LOADED")
AetherGuide.SafeRegister(events, "PLAYER_LOGIN")
events:SetScript("OnEvent", Engine:Guard("talent marks", function(_, event, name)
    if event == "PLAYER_LOGIN" or name == "Blizzard_TalentUI" then TryHook() end
end))
TryHook()
