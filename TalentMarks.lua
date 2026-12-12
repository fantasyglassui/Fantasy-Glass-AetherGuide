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
    local f = CreateFrame("Frame", nil, TM.Parent())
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
    local f = CreateFrame("Frame", nil, TM.Parent())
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
    local h = CreateFrame("Frame", nil, TM.Parent(), "BackdropTemplate")
    h:SetSize(320, 26)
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

---------------------------------------------------------------------------
-- WoW: Forever's own talent window (all three trees at once, Apply Changes)
-- has no names we can rely on, so it's found by its buttons: the shown
-- square buttons whose icon is one of your class's talent icons. Done once
-- when the window opens (a talent key or button, or a talent change), never
-- in combat; the window found is remembered for the next time.
---------------------------------------------------------------------------
TM.found = nil -- { window, buttons = { [tab] = { [index] = button } }, count, total }

function TM.Parent()
    local f = TM.found
    return (f and f.window) or PlayerTalentFrame or UIParent
end

local function Key(tex)
    if tex == nil then return nil end
    local P = AetherGuide.Plain
    tex = P(tex)
    if tex == nil then return nil end
    return tostring(tex):lower():gsub("^interface[/\\]icons[/\\]", "")
end

-- Your talents by icon: key -> { {tab, index, tier, column}, ... }; total.
function TM.Icons()
    local out, total = {}, 0
    if not (GetNumTalentTabs and GetNumTalents and GetTalentInfo) then return out, 0 end
    local P = AetherGuide.Plain
    for tab = 1, tonumber(P(GetNumTalentTabs())) or 0 do
        for i = 1, tonumber(P(GetNumTalents(tab))) or 0 do
            local ok, _, icon, tier, column = pcall(GetTalentInfo, tab, i)
            local k = ok and Key(icon)
            if k then
                out[k] = out[k] or {}
                table.insert(out[k], { tab = tab, index = i, tier = tonumber(P(tier)) or 0, column = tonumber(P(column)) or 0 })
                total = total + 1
            end
        end
    end
    return out, total
end

local ICON_FIELDS = { "icon", "Icon", "IconTexture", "iconTexture", "texture" }
local function ButtonKey(f, icons)
    for _, name in ipairs(ICON_FIELDS) do
        local t = rawget(f, name)
        if type(t) == "table" and t.GetTexture then
            local k = Key(t:GetTexture())
            if k and icons[k] then return k end
        end
    end
    if f.GetRegions then
        local regions = { f:GetRegions() }
        for _, r in ipairs(regions) do
            if r.GetObjectType and r:GetObjectType() == "Texture" and r.GetTexture then
                local k = Key(r:GetTexture())
                if k and icons[k] then return k end
            end
        end
    end
end

local function Top(f)
    local up = f
    for _ = 1, 12 do
        local p = up.GetParent and up:GetParent()
        if not p or p == UIParent then break end
        up = p
    end
    return up
end

function TM:Scan()
    if not EnumerateFrames or (InCombatLockdown and InCombatLockdown()) then return nil end
    local icons, total = TM.Icons()
    if total == 0 then return nil end
    local P = AetherGuide.Plain
    local byKey, tops = {}, {}
    local f = EnumerateFrames()
    while f do
        local forbidden = f.IsForbidden and f:IsForbidden()
        if not forbidden and f.IsVisible and f:IsVisible() and f.GetSize then
            local w, h = f:GetSize()
            w, h = tonumber(P(w)), tonumber(P(h))
            if w and h and w >= 18 and w <= 72 and math.abs(w - h) <= 4 then
                local ok, k = pcall(ButtonKey, f, icons)
                if ok and k then
                    byKey[k] = byKey[k] or {}
                    table.insert(byKey[k], f)
                    local t = Top(f); tops[t] = (tops[t] or 0) + 1
                end
            end
        end
        f = EnumerateFrames(f)
    end
    -- The window: the one holding most of the matches (the spellbook or an
    -- action bar can show a talent's icon too).
    local window, most = nil, 0
    for t, n in pairs(tops) do if n > most then window, most = t, n end end
    if not window or most < 3 then return nil end
    local found = { window = window, buttons = {}, count = 0, total = total }
    local function Left(b) return tonumber(P(b.GetLeft and b:GetLeft())) or 0 end
    local function TopY(b) return tonumber(P(b.GetTop and b:GetTop())) or 0 end
    for k, list in pairs(byKey) do
        local mine = {}
        for _, b in ipairs(list) do if Top(b) == window then mine[#mine + 1] = b end end
        local talents = icons[k]
        -- Same icon more than once: trees go left to right, tiers top down.
        table.sort(mine, function(a, b) if math.abs(Left(a) - Left(b)) > 2 then return Left(a) < Left(b) end return TopY(a) > TopY(b) end)
        table.sort(talents, function(a, b)
            if a.tab ~= b.tab then return a.tab < b.tab end
            if a.column ~= b.column then return a.column < b.column end
            return a.tier < b.tier
        end)
        for i, t in ipairs(talents) do
            local b = mine[i]
            if b then
                found.buttons[t.tab] = found.buttons[t.tab] or {}
                found.buttons[t.tab][t.index] = b
                found.count = found.count + 1
            end
        end
    end
    TM.found = found
    if window.HookScript and not TM.hookedWindow then
        TM.hookedWindow = window
        window:HookScript("OnShow", function() TM:Refresh() end)
        window:HookScript("OnHide", function() HideAll() end)
    end
    return found
end

-- For the bug report: what the marks found.
function TM:ReportLine()
    local f = TM.found
    if not f then return "Talent window: not found yet" end
    local name = f.window.GetName and f.window:GetName() or "(no name)"
    return ("Talent window: %s, %d of %d talent buttons found"):format(tostring(name), f.count, f.total)
end

local function ForeverRefresh()
    local f = TM.found
    if not (f and f.window and f.window.IsShown and f.window:IsShown()) then return false end
    HideAll()
    if not Engine:GetSetting("talentMarks") then return true end
    local TO = Engine.TalentOrder
    local spec = TO and TO:Builds() and TO:Spec()
    if not spec then return true end
    local r, g, b = Gold()
    for _, u in ipairs(TO:Upcoming(SHOWN)) do
        local btn = f.buttons[u.tab] and f.buttons[u.tab][u.index]
        if btn and not marks[btn] then
            if u.order == 1 then
                local ring = Ring()
                ring:SetParent(f.window)
                ring.edge:SetVertexColor(r, g, b, 1)
                ring.glow:SetVertexColor(r, g, b, 0.18)
                Place(ring, btn, 5)
                marks[btn] = "ring"
            else
                local n = Number(u.order)
                n:SetParent(f.window)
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
    local h = Header()
    h:SetParent(f.window)
    h:ClearAllPoints()
    h:SetPoint("BOTTOMLEFT", f.window, "TOPLEFT", 64, -8)
    h.next:SetText(TO:NextText() or L["your build is complete."])
    h.next:SetTextColor(r, g, b)
    h.spec:SetText((L["Spec: %s"]):format(spec.name or spec.id))
    h:Show()
    return true
end

-- The window just opened (or might have): look for it shortly after.
function TM:Look()
    if not (C_Timer and C_Timer.After) then return end
    C_Timer.After(0.2, Engine:Guard("talent marks", function()
        local f = TM.found
        if not (f and f.window and f.window:IsShown()) then TM:Scan() end
        TM:Refresh()
    end))
end

function TM:Refresh()
    if ForeverRefresh() then return end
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
    h:SetParent(PlayerTalentFrame)
    h:ClearAllPoints()
    -- Just above the window's title, clear of the trees.
    h:SetPoint("BOTTOMLEFT", PlayerTalentFrame, "TOPLEFT", 64, -8)
    h.next:SetText(TO:NextText() or L["your build is complete."])
    h.next:SetTextColor(r, g, b)
    h.spec:SetText((L["Spec: %s"]):format(spec.name or spec.id))
    h:Show()
end

local function TryHook()
    if hooksecurefunc and not TM.hookedOpen then
        TM.hookedOpen = true
        local look = function() TM:Look() end
        if type(ToggleTalentFrame) == "function" then hooksecurefunc("ToggleTalentFrame", look) end
        for _, name in ipairs({ "TalentMicroButton", "PlayerSpellsMicroButton" }) do
            local b = _G[name]
            if type(b) == "table" and b.HookScript then b:HookScript("OnClick", look) end
        end
    end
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
AetherGuide.SafeRegister(events, "CHARACTER_POINTS_CHANGED")
AetherGuide.SafeRegister(events, "PLAYER_TALENT_UPDATE")
events:SetScript("OnEvent", Engine:Guard("talent marks", function(_, event, name)
    if event == "CHARACTER_POINTS_CHANGED" or event == "PLAYER_TALENT_UPDATE" then
        local f = TM.found
        if f and f.window and f.window:IsShown() then TM:Refresh() else TM:Look() end
        return
    end
    if event == "PLAYER_LOGIN" or name == "Blizzard_TalentUI" then TryHook() end
end))
TryHook()

-- /ag talentscan: look for the talent window now and say what was found, and
-- describe the frame under the mouse (hover a talent first) so a report can
-- show how the window is built.
local function Describe(f)
    local P = AetherGuide.Plain
    local out = {}
    local chain, up = {}, f
    for _ = 1, 6 do
        if not up then break end
        local n = up.GetName and up:GetName()
        chain[#chain + 1] = (n and tostring(n)) or ("(" .. tostring(up.GetObjectType and up:GetObjectType() or "?") .. ")")
        up = up.GetParent and up:GetParent()
    end
    out[#out + 1] = "Under the mouse: " .. table.concat(chain, " < ")
    local w, h = f.GetSize and f:GetSize()
    out[#out + 1] = ("Size %s x %s"):format(tostring(P(w)), tostring(P(h)))
    local fields = {}
    for k, v in pairs(f) do
        if type(k) == "string" and type(v) == "table" and v.GetTexture then fields[#fields + 1] = k .. "=" .. tostring(P(v:GetTexture())) end
        if type(k) == "string" and (type(v) == "number" or type(v) == "string") and #fields < 16 then fields[#fields + 1] = k .. ":" .. tostring(v) end
    end
    if #fields > 0 then out[#out + 1] = "Fields: " .. table.concat(fields, ", ", 1, math.min(#fields, 16)) end
    if f.GetRegions then
        local tex = {}
        for _, r in ipairs({ f:GetRegions() }) do
            if r.GetObjectType and r:GetObjectType() == "Texture" and r.GetTexture then tex[#tex + 1] = tostring(P(r:GetTexture())) end
        end
        if #tex > 0 then out[#out + 1] = "Textures: " .. table.concat(tex, ", ", 1, math.min(#tex, 8)) end
    end
    return out
end

function TM:ScanLines()
    local lines = {}
    local icons, total = TM.Icons()
    local sample = {}
    for k in pairs(icons) do sample[#sample + 1] = k; if #sample >= 3 then break end end
    lines[#lines + 1] = ("Talents read: %d (icons like %s)"):format(total, table.concat(sample, ", "))
    TM.found = nil
    local ok, err = pcall(TM.Scan, TM)
    if not ok then lines[#lines + 1] = "Scan failed: " .. tostring(err) end
    lines[#lines + 1] = TM:ReportLine()
    local focus = (GetMouseFoci and (GetMouseFoci() or {})[1]) or (GetMouseFocus and GetMouseFocus())
    if focus then
        local ok2, d = pcall(Describe, focus)
        if ok2 then for _, l in ipairs(d) do lines[#lines + 1] = l end end
    end
    if TM.found then TM:Refresh() end
    return lines
end

Engine:RegisterSlash("talentscan", function()
    local lines = TM:ScanLines()
    TM.lastScan = lines
    for _, l in ipairs(lines) do AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. l) end
end, L["look for the talent window now (hover a talent first) and say what was found"])
