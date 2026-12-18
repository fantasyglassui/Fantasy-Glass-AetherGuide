-- Stand-in frames for tests that draw (world map, minimap, tracker panels).
-- After the harness has loaded the engine:
--
--   local UI = dofile("tests/uistub.lua")
--   UI.install()               -- richer CreateFrame, Minimap, WorldMapFrame...
--   UI.shown(region)           -- is it shown (and its parents)?
--
-- Unknown methods are no-ops, so add-on code can call anything the real
-- client has. Points, sizes, text and rotation are remembered for checks.
local UI = {}

local function newRegion(kind, parent)
    local r = { kind = kind, parent = parent, points = {}, scripts = {}, hooks = {}, shown = true,
                w = 0, h = 0, level = 1, children = {}, events = {} }
    local methods = {}
    function methods:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function methods:ClearAllPoints() self.points = {} end
    function methods:SetAllPoints(other) self.points = { { "ALL", other } }; if other then self.w, self.h = other.w, other.h end end
    function methods:SetSize(w, h) self.w, self.h = w, h end
    function methods:SetWidth(w) self.w = w end
    function methods:SetHeight(h) self.h = h end
    function methods:GetWidth() return self.w end
    function methods:GetHeight() return self.h end
    function methods:GetBottom() return self.bottom end
    function methods:Show() self.shown = true; if self.hooks.OnShow then for _, f in ipairs(self.hooks.OnShow) do f(self) end end end
    function methods:Hide() self.shown = false; if self.hooks.OnHide then for _, f in ipairs(self.hooks.OnHide) do f(self) end end end
    function methods:IsShown() return self.shown end
    function methods:SetShown(v) if v then self:Show() else self:Hide() end end
    function methods:SetScript(name, fn) self.scripts[name] = fn end
    function methods:HookScript(name, fn) self.hooks[name] = self.hooks[name] or {}; table.insert(self.hooks[name], fn) end
    function methods:GetFrameLevel() return self.level end
    function methods:SetFrameLevel(l) self.level = l end
    function methods:SetText(t) self.text = t end
    function methods:GetText() return self.text end
    function methods:SetRotation(a) self.rotation = a end
    function methods:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
    function methods:RegisterEvent(e) self.events[e] = true end
    function methods:SetAttribute(k, v) self.attrs = self.attrs or {}; self.attrs[k] = v end
    function methods:GetAttribute(k) return self.attrs and self.attrs[k] end
    function methods:CreateTexture() local t = newRegion("Texture", self); table.insert(self.children, t); return t end
    -- The game allows at most three mask textures on one texture.
    function methods:AddMaskTexture(m)
        self.masks = self.masks or {}
        if #self.masks >= 3 then error("Texture:AddMaskTexture(): Texture already has the maximum number of mask textures (3)") end
        self.masks[#self.masks + 1] = m
    end
    function methods:RemoveMaskTexture(m)
        for i, x in ipairs(self.masks or {}) do if x == m then table.remove(self.masks, i); break end end
    end
    function methods:CreateFontString() local t = newRegion("FontString", self); table.insert(self.children, t); return t end
    -- Unknown methods (Capitalised names) are no-ops; unknown fields are nil.
    local noop = function() end
    return setmetatable(r, { __index = function(_, k)
        return methods[k] or (type(k) == "string" and k:match("^%u") and noop) or nil
    end })
end
UI.newRegion = newRegion

function UI.shown(r)
    while r do
        if not r.shown then return false end
        r = r.parent
    end
    return true
end

-- Shown textures under a frame (one level of children).
function UI.shownTextures(frame)
    local out = {}
    for _, c in ipairs(frame.children) do
        if c.kind == "Texture" and c.shown then out[#out + 1] = c end
    end
    return out
end

function UI.install()
    local oldCreate = CreateFrame
    UI.oldCreateFrame = oldCreate
    function CreateFrame(kind, name, parent)
        local f = newRegion(kind or "Frame", parent)
        if parent and parent.children then table.insert(parent.children, f) end
        if name then _G[name] = f end
        return f
    end
    Minimap = newRegion("Frame")
    Minimap.w, Minimap.h = 140, 140
    WorldMapFrame = newRegion("Frame")
    WorldMapFrame.shown = false
    WorldMapFrame.ScrollContainer = newRegion("Frame")
    WorldMapFrame.ScrollContainer.Child = newRegion("Frame")
    WorldMapFrame.ScrollContainer.Child.w, WorldMapFrame.ScrollContainer.Child.h = 1000, 700
    WorldMapFrame.mapId = 1429
    function WorldMapFrame:GetMapID() return self.mapId end
    GameTooltip = newRegion("Frame")
    function hooksecurefunc() end
    UIParent = newRegion("Frame")
end

---------------------------------------------------------------------------
-- The whole add-on at once (tests/load_all_test.lua): frames that get game
-- events, timers that run when asked, and the rest of the game UI the
-- add-on's files touch while loading.
---------------------------------------------------------------------------
local eventFrames, timers = {}, {}
function UI.fire(event, ...)
    for _, f in ipairs(eventFrames) do
        if (f.events[event] or f.allEvents) and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
end
function UI.runTimers(rounds)
    for _ = 1, rounds or 1 do
        local due = timers
        timers = {}
        for _, t in ipairs(due) do
            if not t.cancelled then
                t.fn(t)
                if t.repeating then timers[#timers + 1] = t end
            end
        end
        for _, f in ipairs(eventFrames) do
            if f.scripts.OnUpdate and f.shown then f.scripts.OnUpdate(f, 0.5) end
        end
    end
end

function UI.installFull()
    UI.install()
    local base = CreateFrame
    local function frame(kind, name, parent, template)
        local f = base(kind, name, parent)
        f.template = template
        f.RegisterUnitEvent = function(self, e) self.events[e] = true end
        f.UnregisterEvent = function(self, e) self.events[e] = nil end
        f.RegisterAllEvents = function(self) self.allEvents = true end
        f.IsEventRegistered = function(self, e) return self.events[e] == true end
        f.GetName = function() return name end
        f.GetParent = function(self) return self.parent end
        f.GetChildren = function(self) return unpack(self.children) end
        f.GetNumChildren = function(self) return #self.children end
        f.GetScript = function(self, n) return self.scripts[n] end
        f.GetFontString = function(self)
            self.fs = self.fs or newRegion("FontString", self)
            return self.fs
        end
        f.GetCenter = function() return 500, 400 end
        f.GetLeft = function() return 400 end
        f.GetRight = function() return 600 end
        f.GetTop = function() return 500 end
        f.GetBottom = function() return 300 end
        f.GetScale = function() return 1 end
        f.GetEffectiveScale = function() return 1 end
        f.GetAlpha = function() return 1 end
        f.GetStringWidth = function(self) return #(self.text or "") * 6 end
        f.GetStringHeight = function() return 12 end
        f.GetNumPoints = function(self) return #self.points end
        f.GetPoint = function(self, i) local p = self.points[i or 1]; if p then return unpack(p) end end
        f.GetFont = function() return "Fonts\\FRIZQT__.TTF", 12, "" end
        f.GetTextColor = function() return 1, 1, 1, 1 end
        f.GetBackdropColor = function() return 0, 0, 0, 1 end
        f.GetBackdropBorderColor = function() return 1, 1, 1, 1 end
        f.GetVerticalScroll = function() return 0 end
        f.GetVerticalScrollRange = function() return 0 end
        f.GetValue = function(self) return self.value or 0 end
        f.SetValue = function(self, v) self.value = v; if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, v) end end
        f.GetMinMaxValues = function() return 0, 1 end
        f.GetChecked = function(self) return self.checked end
        f.SetChecked = function(self, v) self.checked = v end
        f.IsVisible = function(self) return UI.shown(self) end
        f.IsMouseOver = function() return false end
        f.HasFocus = function() return false end
        f.GetNumLetters = function(self) return #(self.text or "") end
        f.IsForbidden = function() return false end
        f.GetObjectType = function() return kind or "Frame" end
        f.CreateAnimationGroup = function() return newRegion("AnimationGroup") end
        f.CreateMaskTexture = function(self) return newRegion("MaskTexture", self) end
        f.CreateLine = function(self) local l = newRegion("Line", self); table.insert(self.children, l); return l end
        eventFrames[#eventFrames + 1] = f
        return f
    end
    CreateFrame = frame
    for _, n in ipairs({ "UIParent", "Minimap", "WorldMapFrame", "GameTooltip" }) do
        local old = _G[n]
        local f = frame("Frame", n)
        for k, v in pairs(old) do if f[k] == nil or k == "shown" or k == "w" or k == "h" then f[k] = v end end
        f.ScrollContainer = old.ScrollContainer
        _G[n] = f
    end
    function WorldMapFrame:GetMapID() return self.mapId end
    WorldMapFrame.mapId = 1429
    Minimap.w, Minimap.h = 140, 140
    ItemRefTooltip = frame("Frame", "ItemRefTooltip")
    ShoppingTooltip1 = frame("Frame", "ShoppingTooltip1")
    QuestFrame = frame("Frame", "QuestFrame")
    GossipFrame = frame("Frame", "GossipFrame")
    MerchantFrame = frame("Frame", "MerchantFrame")
    ChatFrame1 = frame("Frame", "ChatFrame1")
    DEFAULT_CHAT_FRAME = ChatFrame1
    GameFontNormal, GameFontHighlight, GameFontNormalSmall, GameFontHighlightSmall, GameFontDisable =
        {}, {}, {}, {}, {}
    STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
    SlashCmdList = SlashCmdList or {}
    StaticPopupDialogs = StaticPopupDialogs or {}
    StaticPopup_Show = function() return frame("Frame") end
    StaticPopup_Hide = function() end
    UISpecialFrames = UISpecialFrames or {}
    NUM_BAG_SLOTS = 4
    BACKPACK_CONTAINER = 0
    RAID_CLASS_COLORS = setmetatable({}, { __index = function() return { r = 1, g = 1, b = 1, colorStr = "ffffffff" } end })
    function hooksecurefunc(a, b, c)
        if type(a) == "table" then
            local old = a[b]
            if type(old) == "function" then a[b] = function(...) local r = { old(...) }; c(...); return unpack(r) end end
        elseif type(_G[a]) == "function" then
            local old = _G[a]
            _G[a] = function(...) local r = { old(...) }; b(...); return unpack(r) end
        end
    end
    C_Timer = {
        After = function(_, fn) timers[#timers + 1] = { fn = function() fn() end } end,
        NewTimer = function(_, fn) local t = { fn = fn, Cancel = function(self) self.cancelled = true end }; timers[#timers + 1] = t; return t end,
        NewTicker = function(_, fn) local t = { fn = fn, repeating = true, Cancel = function(self) self.cancelled = true end }; timers[#timers + 1] = t; return t end,
    }
    local clock = 1000
    function GetTime() clock = clock + 0.25; return clock end
    function time() return 1764633600 end
    function date(fmt) return os.date(fmt, 1764633600) end
    function GetLocale() return "enUS" end
    function GetRealmName() return "Testrealm" end
    function UnitName(unit) if unit == "player" then return "Tester" end end
    function UnitGUID() return "Player-1-00000001" end
    function UnitXP() return 100 end
    function UnitXPMax() return 1000 end
    function GetXPExhaustion() return nil end
    function UnitExists(unit) return unit == "player" end
    function UnitIsDeadOrGhost() return false end
    function UnitAffectingCombat() return false end
    function UnitPowerType() return 0 end
    function UnitOnTaxi() return false end
    function IsInGroup() return false end
    function IsInRaid() return false end
    function IsInGuild() return false end
    function IsInInstance() return false, "none" end
    function GetNumGroupMembers() return 0 end
    function InCombatLockdown() return false end
    function GetMoney() return 100000 end
    function GetCoinTextureString(c) return tostring(c) end
    function GetPlayerFacing() return 0 end
    function GetZoneText() return "Elwynn Forest" end
    function GetSubZoneText() return "" end
    function GetRealZoneText() return "Elwynn Forest" end
    function GetMinimapZoneText() return "Elwynn Forest" end
    function GetBindingKey() return nil end
    function GetBindLocation() return "Goldshire" end
    function GetBuildInfo() return "1.16.1", "1", "Dec 1 2026", 16001 end
    function GetAddOnMetadata() return "2.0.0" end
    function IsAddOnLoaded() return false end
    function GetNumAddOns() return 0 end
    function GetCVar() return "0" end
    function GetCVarBool() return false end
    function SetCVar() end
    function PlaySoundFile() end
    function GetScreenWidth() return 1920 end
    function GetScreenHeight() return 1080 end
    function GetCursorPosition() return 0, 0 end
    function GetMinimapShape() return "ROUND" end
    function IsIndoors() return false end
    function IsAltKeyDown() return false end
    function IsControlKeyDown() return false end
    function GetNumQuestLogEntries() return 0, 0 end
    function GetQuestLogTitle() return nil end
    function GetNumSkillLines() return 0 end
    function GetProfessions() return nil end
    function GetNumFactions() return 0 end
    function GetContainerNumSlots() return 0 end
    function GetMerchantNumItems() return 0 end
    function CanMerchantRepair() return false end
    function GetRepairAllCost() return 0, false end
    function CloseDropDownMenus() end
    function ToggleDropDownMenu() end
    function ChatFrame_AddMessageEventFilter() end
    function Mixin(o, ...) for _, m in ipairs({ ... }) do for k, v in pairs(m) do o[k] = v end end return o end
    function CreateVector2D(x, y) return { x = x, y = y, GetXY = function(self) return self.x, self.y end } end
    function strtrim(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end
    function strsplit(sep, s, n)
        local out, pat = {}, "([^" .. sep .. "]*)"
        for piece in (s .. sep):gmatch(pat .. sep) do out[#out + 1] = piece end
        return unpack(out)
    end
    function wipe(t) for k in pairs(t) do t[k] = nil end return t end
    tinsert, tremove, strlower, strupper, strfind, strsub, format, strlen, strmatch, gsub =
        table.insert, table.remove, string.lower, string.upper, string.find, string.sub, string.format,
        string.len, string.match, string.gsub
    bit = bit or { band = function(a, b) return a % (b + 1) end }
    C_Container = {
        GetContainerNumSlots = function() return 0 end,
        GetContainerItemInfo = function() return nil end,
        GetContainerItemID = function() return nil end,
        GetContainerNumFreeSlots = function() return 16, 0 end,
    }
    C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() return true end }
    C_AddOns = { IsAddOnLoaded = function() return false end, GetAddOnMetadata = function() return "2.0.0" end,
                 GetNumAddOns = function() return 0 end, GetAddOnInfo = function() return nil end }
    C_Map.GetMapInfo = function(id) return { mapID = id, name = "Elwynn Forest", mapType = 3, parentMapID = 1415 } end
    C_Map.GetMapPosFromWorldPos = function(_, pos) return 1429, CreateVector2D(pos.x / 1000, pos.y / 1000) end
    C_Map.GetBestMapForUnit = C_Map.GetBestMapForUnit or function() return 1429 end
    C_Map.SetUserWaypoint = function() end
    C_Map.ClearUserWaypoint = function() end
    C_Map.HasUserWaypoint = function() return false end
    C_SuperTrack = { SetSuperTrackedUserWaypoint = function() end }
    C_QuestLog.GetNumQuestLogEntries = function() return 0, 0 end
    C_QuestLog.GetInfo = function() return nil end
    C_QuestLog.GetTitleForQuestID = function(q) return "Quest " .. tostring(q) end
    C_QuestLog.GetLogIndexForQuestID = function() return nil end
    C_QuestLog.GetQuestIDForLogIndex = function() return nil end
    C_QuestLog.IsPushableQuest = function() return false end
    C_TaxiMap = { GetTaxiNodesForMap = function() return {} end, GetAllTaxiNodes = function() return {} end }
    C_NamePlate = { GetNamePlates = function() return {} end, GetNamePlateForUnit = function() return nil end }
    C_Reputation = { GetFactionDataByID = function() return nil end }
    C_Item.GetItemNameByID = function() return nil end
    C_Item.GetItemInfo = function() return nil end
    C_TooltipInfo = nil
    TooltipDataProcessor = { AddTooltipPostCall = function() end }
    Enum = Enum or {}
    Enum.TooltipDataType = Enum.TooltipDataType or { Unit = 2, Item = 0, Object = 33 }
    Enum.TooltipDataLineType = Enum.TooltipDataLineType or { QuestObjective = 8, QuestTitle = 17, QuestPlayer = 18 }
    AetherGuideDB, AetherGuideCharDB = nil, nil
end

-- A TOC file line without its inline directives ("Locales/deDE.lua
-- [AllowLoadTextLocale deDE]"), and whether the game loads it for this text
-- locale (10.0: each language file loads only for its own language).
function UI.tocLine(line, locale)
    line = line:gsub("\r", "")
    local file, rest = line:match("^([^%[]-)%s*(%[.*)$")
    if not file then return line, true end
    local ok = true
    for name, values in rest:gmatch("%[%s*([%w]+)%s+([^%]]*)%]") do
        if name:lower() == "allowloadtextlocale" then
            ok = false
            for v in values:gmatch("[^,%s]+") do if v == locale then ok = true end end
        end
    end
    return file, ok
end

-- The files the TOC lists, in order: those the game loads for the client's
-- language (GetLocale()), or every one with all = true.
function UI.tocFiles(all)
    local files = {}
    local locale = GetLocale and GetLocale() or "enUS"
    for line in io.lines("AetherGuide.toc") do
        local file, ok = UI.tocLine(line, locale)
        if file ~= "" and not file:match("^#") and file:match("%.lua$") and (ok or all) then files[#files + 1] = file end
    end
    return files
end

-- Load add-on files the way the game does (one shared private table), after
-- installFull. Errors, raised or reported, are collected in UI.errors.
UI.errors = {}
function UI.loadAddon(files)
    function geterrorhandler() return function(msg) UI.errors[#UI.errors + 1] = tostring(msg) end end
    local NS = {}
    for _, file in ipairs(files or UI.tocFiles()) do
        local chunk = assert(loadfile(file))
        local ok, err = pcall(chunk, "AetherGuide", NS)
        if not ok then UI.errors[#UI.errors + 1] = file .. ": " .. tostring(err) end
    end
    return AetherGuide
end

-- Modern Glass is the primary look (ConceptA.lua C.PRIMARY). Tests of the
-- classic dashboard and tracker switch back to them, as a player can.
function UI.classicLook()
    AetherGuide:SetSetting("conceptADashboard", false)
    AetherGuide:SetSetting("conceptATracker", false)
    UI.runTimers(2)
end

-- Log in: the events the game sends, then a few timer rounds.
function UI.login()
    UI.fire("ADDON_LOADED", "AetherGuide")
    UI.fire("PLAYER_LOGIN")
    UI.fire("PLAYER_ENTERING_WORLD", true, false)
    UI.runTimers(5)
    -- The staged work after the first frame (6.0 final #28): the route hint, the
    -- note lines and the background jobs, a frame at a time.
    if AetherGuide and AetherGuide.RunJobsOnce then
        for _ = 1, 80 do AetherGuide:RunJobsOnce(0.016) end
    end
end

return UI
