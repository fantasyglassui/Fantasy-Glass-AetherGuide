-- AetherGuide/Search.lua
-- Search every guide: find any quest, zone or step in all the guides you
-- have and jump straight to it. /ag find <text>, or the search box under
-- the step list.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Search = {}
Engine.Search = Search

Search.MAX_RESULTS = 200

local ACTION_WORDS = { ACCEPT = L["Accept"], COMPLETE = L["Do"], TURNIN = L["Turn in"], TRAVEL = L["Go to"],
    FLY = L["Flight path"], HEARTH = L["Hearth"], TRAIN = L["Train"], GRIND = L["Level up"], BUY = L["Buy"] }

local zoneNames = {}
function Search.ZoneName(mapId)
    if not mapId then return nil end
    if zoneNames[mapId] == nil then
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapId)
        zoneNames[mapId] = info and info.name or false
    end
    return zoneNames[mapId] or nil
end

local function QuestTitle(qid)
    return Engine:QuestTitle(qid)
end

-- Words of the query, lower case. Every word must be found.
function Search.Words(query)
    local words = {}
    for w in tostring(query or ""):lower():gmatch("%S+") do words[#words + 1] = w end
    return words
end

local function HasAll(text, words)
    for _, w in ipairs(words) do
        if not text:find(w, 1, true) then return false end
    end
    return true
end

local function PlayerFaction()
    return UnitFactionGroup and UnitFactionGroup("player") or nil
end

-- Guides this character could use, the active one first, then by level.
function Search.OrderedGuides()
    local active = Engine:GetActiveGuide()
    local faction = PlayerFaction()
    local list = {}
    for _, g in pairs(Engine:GetAllGuides()) do
        if (not g.experimental or Engine:GetSetting("experimentalRoutes")) and (not faction or g.faction == "Both" or g.faction == faction) then list[#list + 1] = g end
    end
    table.sort(list, function(a, b)
        if (a == active) ~= (b == active) then return a == active end
        local la, lb = tonumber(a.minLevel) or 0, tonumber(b.minLevel) or 0
        if la ~= lb then return la < lb end
        return tostring(a.title) < tostring(b.title)
    end)
    return list
end

function Search.DescribeStep(step)
    if Engine.DescribeStep then
        local ok, text = pcall(Engine.DescribeStep, Engine, step)
        if ok and text then return text end
    end
    local verb = ACTION_WORDS[step.action] or step.action or L["Step"]
    local what = step.title or QuestTitle(step.questId) or step.note
    return what and (verb .. ": " .. what) or verb
end

-- Results: { guideId, guideTitle, idx (nil for the guide itself), text, zone }
function Search:Find(query, limit)
    local words = self.Words(query)
    local results = {}
    if #words == 0 then return results end
    limit = limit or self.MAX_RESULTS
    for _, g in ipairs(self.OrderedGuides()) do
        local guideText = (tostring(g.title) .. " " .. tostring(g.category or "")):lower()
        if HasAll(guideText, words) then
            results[#results + 1] = { guideId = g.id, guideTitle = g.title, text = L["Open this guide"] }
            if #results >= limit then return results end
        end
        for idx, step in ipairs(g.steps) do
            if Engine:IsStepApplicable(step) then
                local zone = self.ZoneName(step.zoneMapId)
                local hay = table.concat({
                    step.note or "", step.title or "", QuestTitle(step.questId) or "",
                    zone or "", step.dungeon or "", ACTION_WORDS[step.action] or "",
                    step.questId and ("#" .. step.questId) or "",
                }, " "):lower()
                if HasAll(hay, words) then
                    results[#results + 1] = { guideId = g.id, guideTitle = g.title, idx = idx,
                        text = self.DescribeStep(step), zone = zone, note = step.note }
                    if #results >= limit then return results end
                end
            end
        end
    end
    return results
end

-- Go to a result: the step (bringing it back if it was skipped) or the guide.
function Search:Go(r)
    if not (r and r.guideId and Engine:GetGuide(r.guideId)) then return false end
    if r.idx then
        local skipped = AetherGuideCharDB and AetherGuideCharDB.skippedSteps and AetherGuideCharDB.skippedSteps[r.guideId]
        if skipped then skipped[r.idx] = nil end
        return Engine:SelectGuide(r.guideId, r.idx)
    end
    return Engine:SelectGuide(r.guideId)
end

function Search.ResultLine(r)
    if not r.idx then return (AetherGuide:ThemeText("|cff66d9ff%s|r: %s")):format(r.guideTitle or r.guideId, r.text) end
    return (AetherGuide:ThemeText("|cff66d9ff%s|r %d: %s%s")):format(r.guideTitle or r.guideId, r.idx, r.text,
        r.zone and (AetherGuide:ThemeText(" |cff99aabb(") .. r.zone .. ")|r") or "")
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local panel

local function NewSearchBox(parent, width)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(width, 20)
    box:SetAutoFocus(false)
    box:SetMaxLetters(60)
    local hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("LEFT", 2, 0)
    hint:SetText(L["Search every guide (quest, zone, step)"])
    local function SyncHint() if box:GetText() == "" and not box:HasFocus() then hint:Show() else hint:Hide() end end
    box:HookScript("OnEditFocusGained", SyncHint)
    box:HookScript("OnEditFocusLost", SyncHint)
    box:HookScript("OnTextChanged", SyncHint)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box.SyncHint = SyncHint
    return box
end

local function Show(query)
    if not panel then return end
    local results = Search:Find(query)
    local items = {}
    for _, r in ipairs(results) do
        items[#items + 1] = {
            text = Search.ResultLine(r), result = r, tooltip = r.note,
            onClick = function(item) Search:Go(item.result) end,
        }
    end
    panel.results = results
    panel.list:SetItems(items)
    local n = #results
    if #Search.Words(query) == 0 then
        panel.status:SetText(L["Type a quest, zone or anything from a step."])
    elseif n == 0 then
        panel.status:SetText(L["Nothing found."])
    else
        panel.status:SetText((L["%s found. Click one to go there; scroll for more."]):format(
            n >= Search.MAX_RESULTS and (n .. "+") or tostring(n)))
    end
end

local function EnsurePanel()
    if panel or not (Engine.Panels and Engine.ApplyGlassStyle) then return panel end
    local P = Engine.Panels
    panel = P:Create({ name = "AetherGuideSearchPanel", key = "search", title = L["Search every guide"],
        width = 430, height = 300 })
    panel.box = NewSearchBox(panel, 400)
    panel.box:SetPoint("TOPLEFT", 16, -30)
    panel.box:SetScript("OnTextChanged", function(self, user)
        if self.SyncHint then self.SyncHint() end
        Show(self:GetText())
    end)
    panel.box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if panel.results and panel.results[1] then Search:Go(panel.results[1]) end
    end)
    panel.status = P:Text(panel, "GameFontNormalSmall")
    panel.status:SetPoint("TOPLEFT", 12, -56)
    panel.status:SetPoint("RIGHT", -12, 0)
    panel.list = P:List(panel, 12, 18)
    panel.list:SetPoint("TOPLEFT", 6, -74)
    panel.list:SetPoint("RIGHT", -6, 0)
    panel.list:SetHeight(12 * 18)
    return panel
end

function Search:Open(query, focus)
    if not EnsurePanel() then return false end
    panel:Show()
    if query then panel.box:SetText(query) end
    Show(panel.box:GetText())
    if focus ~= false and not query then panel.box:SetFocus() end
    return true
end

-- A search box under the step list.
local function AttachToStepList()
    local drawer = Engine.trackerParts and Engine.trackerParts.drawer or _G.AetherGuideStepDrawer
    if not drawer or Search.drawerBar or not Engine.ApplyGlassStyle then return end
    local bar = CreateFrame("Frame", nil, drawer, "BackdropTemplate")
    bar:SetHeight(26)
    bar:SetPoint("TOPLEFT", drawer, "BOTTOMLEFT", 0, -2)
    bar:SetPoint("TOPRIGHT", drawer, "BOTTOMRIGHT", 0, -2)
    Engine.ApplyGlassStyle(bar, 0.78)
    local box = NewSearchBox(bar, 10)
    box:SetPoint("LEFT", 12, 0)
    box:SetPoint("RIGHT", -8, 0)
    box:SetScript("OnEnterPressed", function(self)
        local text = self:GetText()
        self:ClearFocus()
        if text ~= "" then Search:Open(text) end
    end)
    box:HookScript("OnTextChanged", function(self, user)
        local text = self:GetText()
        if user and #text >= 3 then Search:Open(text, false) end
    end)
    Search.drawerBar = bar
end

Engine:RegisterCallback("ENGINE_READY", function() AttachToStepList() end)
-- The classic tracker is made the first time it is used (UI.lua, 10.0).
Engine:RegisterCallback("CLASSIC_TRACKER_BUILT", function() AttachToStepList() end)

Engine:RegisterSlash("find", function(rest)
    rest = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if rest == "" then
        if not Search:Open() then AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["type /ag find and what to look for."]) end
        return
    end
    -- Vendors and trainers it names, on the map (ServicePins.lua).
    if Engine.ServicePins then pcall(Engine.ServicePins.FromSearch, Engine.ServicePins, rest) end
    -- 10.0: the nearest vendors that sell what you named (VendorItems.lua).
    if Engine.VendorItems then pcall(Engine.VendorItems.Say, Engine.VendorItems, rest) end
    local results = Search:Find(rest)
    if #results == 0 then
        AetherGuide.Out((AetherGuide:ThemeText(L["|cff66d9ffAetherGuide:|r nothing found for \"%s\"."])):format(rest))
    else
        AetherGuide.Out((AetherGuide:ThemeText(L["|cff66d9ffAetherGuide:|r %d found for \"%s\"%s"])):format(#results, rest,
            #results > 5 and L[", the first 5:"] or ":"))
        for i = 1, math.min(5, #results) do AetherGuide.Out("  " .. Search.ResultLine(results[i])) end
    end
    Search:Open(rest)
end, "search every guide for a quest, zone or step")
