-- AetherGuide/Workspaces.lua
-- 7.0 phase 10: making the interface fit what you're doing.
--
--   * Workspaces (#7091): save the dashboard's panels (DashboardPanels.lua:
--     which show and in what order) under a name, optionally for an
--     activity, and switch between them. Per character, at most 10.
--   * Tracker profiles (#7094): a tracker setup for each activity the side
--     panel knows (questing, dungeon, crafting, traveling, trading) plus
--     battlegrounds: one of the tracker presets (compact, standard,
--     detailed) or your own current setup. With "Change with what you're
--     doing" on, the tracker (and the dashboard, when a workspace is for
--     that activity) switches by itself; leaving the activity puts back
--     what you had. Focus mode wins: nothing switches while it's on.
--   * Sharing (#7099): your workspaces, tracker profiles and tracker
--     settings as one line of text (AGL1:...) to keep or give a friend.
--     Only known panels, activities, presets and tracker settings are read
--     back, each checked, so a text can't set anything else.
--   /ag workspace                      the page
--   /ag workspace save <name> [for <activity>]
--   /ag workspace use <name> | delete <name> | list
--   /ag workspace export | import <text>
--   /ag tracker auto [on|off]
--   /ag tracker for <activity> <compact|standard|detailed|mine|none>
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local W = {}
E.Workspaces = W

W.MAX = 10
W.NAME_MAX = 24
W.PREFIX = "AGL1:"
W.ACTIVITIES = { "questing", "dungeon", "crafting", "traveling", "trading", "battleground" }
W.ACTIVITY_LABELS = { questing = "Questing", dungeon = "Dungeon", crafting = "Crafting", traveling = "Traveling",
    trading = "Trading", battleground = "Battleground" }
-- Tracker settings a profile may hold.
W.TRACKER_KEYS = { "trackerWidth", "trackerUpcoming", "trackerChips", "trackerNoteLines", "trackerStepNumbers",
    "trackerQuestLevel", "fadeWhenAway", "trackerAutoCollapse", "minimalMode", "sidePanel", "combatFade", "hideInCombat" }
W.PRESETS = { "compact", "standard", "detailed" }
W.HOLD = 2      -- checks an activity must last before the tracker switches

local isActivity, isTrackerKey = {}, {}
for _, a in ipairs(W.ACTIVITIES) do isActivity[a] = true end
for _, k in ipairs(W.TRACKER_KEYS) do isTrackerKey[k] = true end
W.IsActivity, W.IsTrackerKey = isActivity, isTrackerKey

function W.ActivityLabel(a) return L[W.ACTIVITY_LABELS[a] or tostring(a)] end

---------------------------------------------------------------------------
-- Pure helpers
---------------------------------------------------------------------------
function W.CleanName(name)
    name = tostring(name or ""):gsub("[|;=\\:,]", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil end
    return name:sub(1, W.NAME_MAX)
end

function W.ValidPanelId(id) return type(id) == "string" and id:match("^[%w_%-%.]+$") ~= nil and #id <= 40 end

-- A copy of a panels list, only valid entries. Pure.
function W.CopyPanels(list)
    local out, seen = {}, {}
    for _, p in ipairs(type(list) == "table" and list or {}) do
        if type(p) == "table" and W.ValidPanelId(p.id) and not seen[p.id] and #out < 60 then
            seen[p.id] = true
            out[#out + 1] = { id = p.id, shown = p.shown ~= false }
        end
    end
    return out
end

-- "now:1,build:0" <-> { { id, shown } }. Pure.
function W.PanelsText(list)
    local parts = {}
    for _, p in ipairs(W.CopyPanels(list)) do parts[#parts + 1] = p.id .. ":" .. (p.shown and "1" or "0") end
    return table.concat(parts, ",")
end
function W.PanelsFromText(text)
    local out = {}
    for id, on in tostring(text or ""):gmatch("([^,:]+):([01])") do out[#out + 1] = { id = id, shown = on == "1" } end
    return W.CopyPanels(out)
end

-- The activity from the side panel's facts, battlegrounds and raids added. Pure.
function W.Activity(facts)
    facts = facts or {}
    local kind = facts.instanceType
    if kind == "pvp" or kind == "arena" then return "battleground" end
    if kind == "raid" then return "dungeon" end
    local SP = E.SidePanel
    local a = SP and SP.Context and SP.Context(facts) or "questing"
    return isActivity[a] and a or "questing"
end

-- One more check: the activity to switch to now, or nil. Pure on state
-- ({ current, candidate, count }), which it updates.
function W.Settle(state, seen, hold)
    hold = hold or W.HOLD
    if seen == state.current then state.candidate, state.count = nil, 0; return nil end
    if seen ~= state.candidate then state.candidate, state.count = seen, 0 end
    state.count = (state.count or 0) + 1
    if state.count >= hold then
        state.current, state.candidate, state.count = seen, nil, 0
        return seen
    end
    return nil
end

-- What a profile sets: { key = value }. profile = { preset = name } or
-- { settings = { key = value } }. Pure.
function W.ProfileValues(profile)
    if type(profile) ~= "table" then return nil end
    local out = {}
    if profile.preset then
        local TL = E.TrackerLayout
        local p = TL and TL.Preset and TL.Preset(profile.preset)
        if not p then return nil end
        for k, v in pairs(p.settings) do if isTrackerKey[k] then out[k] = v end end
    end
    if type(profile.settings) == "table" then
        for k, v in pairs(profile.settings) do if isTrackerKey[k] then out[k] = v end end
    end
    return next(out) and out or nil
end

-- What to set when switching: the target's values, and anything the last
-- profile changed that the target doesn't set goes back to base. Pure.
function W.Changes(base, target, current)
    local out = {}
    for k, v in pairs(target or {}) do if current[k] ~= v then out[k] = v end end
    for k, v in pairs(base or {}) do
        if (target == nil or target[k] == nil) and current[k] ~= v then out[k] = v end
    end
    return out
end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
-- AetherGuideCharDB.dashWorkspaces = { list = { { name, panels, activity } }, active = name }
function W:Data()
    local db = type(AetherGuideCharDB) == "table" and AetherGuideCharDB or nil
    if not db then self.mem = self.mem or { list = {} }; return self.mem end
    local d = db.dashWorkspaces
    if type(d) ~= "table" then d = { list = {} }; db.dashWorkspaces = d end
    if type(d.list) ~= "table" then d.list = {} end
    for i = #d.list, 1, -1 do
        local w = d.list[i]
        local name = type(w) == "table" and W.CleanName(w.name)
        if not name then table.remove(d.list, i)
        else
            w.name, w.panels = name, W.CopyPanels(w.panels)
            if not isActivity[w.activity] then w.activity = nil end
        end
    end
    while #d.list > W.MAX do table.remove(d.list, 1) end
    return d
end

-- AetherGuideDB.trackerProfileSets = { [activity] = { preset } or { settings } }
function W:Profiles()
    local db = type(AetherGuideDB) == "table" and AetherGuideDB or nil
    if not db then self.pmem = self.pmem or {}; return self.pmem end
    local p = db.trackerProfileSets
    if type(p) ~= "table" then p = {}; db.trackerProfileSets = p end
    for a, prof in pairs(p) do
        if not isActivity[a] or not W.ProfileValues(prof) then p[a] = nil end
    end
    return p
end

function W:Find(name)
    local low = tostring(name or ""):lower()
    for i, w in ipairs(self:Data().list) do if w.name:lower() == low then return w, i end end
end

function W:ForActivity(activity)
    for _, w in ipairs(self:Data().list) do if w.activity == activity then return w end end
end

---------------------------------------------------------------------------
-- Workspaces
---------------------------------------------------------------------------
local function DP() return E.DashboardPanels end

local function RefreshDashboard()
    local D = E.Dashboard
    if D and D.IsShown and D:IsShown() and D.Refresh then pcall(D.Refresh, D) end
end

function W:Save(name, activity)
    name = W.CleanName(name)
    if not name then return false, "name" end
    if activity ~= nil and not isActivity[activity] then return false, "activity" end
    local d = self:Data()
    local w = self:Find(name)
    if not w then
        if #d.list >= W.MAX then return false, "full" end
        w = { name = name }
        d.list[#d.list + 1] = w
    end
    local panels = DP() and DP():Get() or {}
    w.panels = W.CopyPanels(panels)
    if activity then
        for _, o in ipairs(d.list) do if o ~= w and o.activity == activity then o.activity = nil end end
        w.activity = activity
    end
    d.active = w.name
    return true, w
end

function W:Use(name, quiet)
    local w = self:Find(name)
    if not w then return false end
    if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.dashPanels = W.CopyPanels(w.panels) end
    self:Data().active = w.name
    RefreshDashboard()
    if not quiet then E:Print((L["Dashboard workspace: %s."]):format(w.name)) end
    return true
end

function W:Delete(name)
    local w, i = self:Find(name)
    if not w then return false end
    local d = self:Data()
    table.remove(d.list, i)
    if d.active == w.name then d.active = nil end
    return true
end

-- The next workspace after the active one (for the settings' choice row).
function W:Next()
    local list = self:Data().list
    if #list == 0 then return nil end
    local active = self:Data().active
    for i, w in ipairs(list) do
        if w.name == active then return list[i % #list + 1] end
    end
    return list[1]
end

---------------------------------------------------------------------------
-- Tracker profiles
---------------------------------------------------------------------------
E:RegisterSetting({
    key = "activityProfiles", section = "display", default = false,
    label = L["Change with what you're doing"],
    tooltip = L["Switch the tracker to the profile you set for questing, dungeons, crafting, traveling, trading or battlegrounds, and the dashboard to a workspace made for it. Leaving puts back what you had. Set them up with /ag workspace."],
    onChange = function(on)
        if not on then W:Leave() else W.state = { current = nil } ; W:Check(true) end
    end,
})

W.state = { current = nil }

local function Current()
    local out = {}
    for _, k in ipairs(W.TRACKER_KEYS) do
        if E:GetSettingDef(k) then out[k] = E:GetSetting(k) end
    end
    return out
end

local function Redraw()
    if E.RedrawTracker then pcall(E.RedrawTracker) end
    if E.RefreshTrackerChips then pcall(E.RefreshTrackerChips) end
end

-- What the tracker was before a profile changed it (put back on leaving).
local function Base(create)
    if type(AetherGuideDB) ~= "table" then return nil end
    if create and type(AetherGuideDB.trackerProfileBase) ~= "table" then AetherGuideDB.trackerProfileBase = Current() end
    return AetherGuideDB.trackerProfileBase
end

function W:SetProfile(activity, choice)
    if not isActivity[activity] then return false end
    local p = self:Profiles()
    if choice == "none" or choice == nil then p[activity] = nil; return true end
    if choice == "mine" then
        p[activity] = { settings = Current() }
        return true
    end
    for _, name in ipairs(W.PRESETS) do
        if name == choice then p[activity] = { preset = name }; return true end
    end
    return false
end

function W:ProfileLabel(activity)
    local prof = self:Profiles()[activity]
    if not prof then return L["no change"] end
    if prof.preset then return L[prof.preset] end
    return L["your own setup"]
end

-- The choice after this one: none, compact, standard, detailed, mine.
function W:CycleProfile(activity)
    local prof = self:Profiles()[activity]
    local order = { "none", "compact", "standard", "detailed", "mine" }
    local now = not prof and "none" or prof.preset or "mine"
    for i, c in ipairs(order) do
        if c == now then self:SetProfile(activity, order[i % #order + 1]); return order[i % #order + 1] end
    end
end

function W:Switch(activity)
    local target = W.ProfileValues(self:Profiles()[activity])
    local base = Base(target ~= nil)
    local changes = W.Changes(base, target, Current())
    local busy = false
    for k, v in pairs(changes) do
        if E:GetSettingDef(k) then E:SetSetting(k, v, true); busy = true end
    end
    if not target and type(AetherGuideDB) == "table" then AetherGuideDB.trackerProfileBase = nil end
    if busy then Redraw() end
    -- The dashboard: the workspace made for this activity; leaving it puts
    -- back the panels you had.
    local ws = self:ForActivity(activity)
    if ws then
        if self.prevPanels == nil and type(AetherGuideCharDB) == "table" then
            self.prevPanels = AetherGuideCharDB.dashPanels and W.CopyPanels(AetherGuideCharDB.dashPanels) or false
            self.prevActive = self:Data().active
        end
        self:Use(ws.name, true)
    elseif self.prevPanels ~= nil then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.dashPanels = self.prevPanels or nil end
        self:Data().active = self.prevActive
        self.prevPanels, self.prevActive = nil, nil
        RefreshDashboard()
    end
    return busy
end

-- Profiles off: put back what the tracker had.
function W:Leave()
    local base = Base(false)
    if base then
        for k, v in pairs(base) do if E:GetSettingDef(k) and E:GetSetting(k) ~= v then E:SetSetting(k, v, true) end end
        AetherGuideDB.trackerProfileBase = nil
        Redraw()
    end
    if self.prevPanels ~= nil then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.dashPanels = self.prevPanels or nil end
        self:Data().active = self.prevActive
        self.prevPanels, self.prevActive = nil, nil
        RefreshDashboard()
    end
    self.state = { current = nil }
end

function W:Check(now)
    if E:GetSetting("activityProfiles") ~= true then return end
    if E:GetSetting("focusMode") == true then return end
    if InCombatLockdown and InCombatLockdown() then return end
    local SP = E.SidePanel
    local facts = SP and SP.Facts and SP:Facts() or {}
    local seen = W.Activity(facts)
    local switch = W.Settle(self.state, seen, now and 1 or W.HOLD)
    if switch then self:Switch(switch) end
end

if E.RegisterNavigationTask then
    E:RegisterNavigationTask("activityProfiles", 5, function()
        return E:GetSetting("activityProfiles") == true
    end, function() W:Check(false) end)
end

---------------------------------------------------------------------------
-- Sharing (#7099)
---------------------------------------------------------------------------
-- The flat values to share: panels, workspaces, profiles, tracker settings.
function W:ExportValues(readOnly)
    local v = {}
    local workspaces,profiles
    if readOnly then
        local ws=AetherGuideCharDB.dashWorkspaces
        workspaces=type(ws)=="table" and type(ws.list)=="table" and ws.list or {}
        profiles=type(AetherGuideDB.trackerProfileSets)=="table" and AetherGuideDB.trackerProfileSets or {}
    else workspaces,profiles=self:Data().list,self:Profiles() end
    local D = DP()
    if D then v.panels = W.PanelsText(D:Get()) end
    for i, w in ipairs(workspaces) do
        v["ws." .. i .. ".name"] = w.name
        v["ws." .. i .. ".panels"] = W.PanelsText(w.panels)
        if w.activity then v["ws." .. i .. ".for"] = w.activity end
    end
    for a, prof in pairs(profiles) do
        if prof.preset then v["tp." .. a .. ".preset"] = prof.preset end
        for k, val in pairs(type(prof.settings) == "table" and prof.settings or {}) do
            if isTrackerKey[k] then v["tp." .. a .. "." .. k] = val end
        end
    end
    for k, val in pairs(Current()) do v["set." .. k] = val end
    return v
end

function W:Export(readOnly)
    local SS = E.SettingsShare
    if not SS then return nil end
    local text = SS.Encode(self:ExportValues(readOnly), {})
    return W.PREFIX .. text:sub(#SS.PREFIX + 1)
end

-- Keys a text may hold. Pure.
function W.AllowedKey(key)
    if key == "panels" then return true end
    local n, field = key:match("^ws%.(%d+)%.(%a+)$")
    if n then return tonumber(n) >= 1 and tonumber(n) <= W.MAX and (field == "name" or field == "panels" or field == "for") end
    local a, k = key:match("^tp%.(%a+)%.(%a+)$")
    if a then return isActivity[a] and (k == "preset" or isTrackerKey[k]) or false end
    local s = key:match("^set%.(%a+)$")
    if s then return isTrackerKey[s] or false end
    return false
end

-- A value for a tracker setting, checked against its definition.
local function SettingOk(key, v)
    local def = E:GetSettingDef(key)
    if not def then return false end
    if def.default ~= nil and type(v) ~= type(def.default) then return false end
    if def.choices then
        for _, c in ipairs(def.choices) do if c.value == v then return true end end
        return false
    end
    return true
end

-- text -> parsed { panels, workspaces, profiles, settings } or nil, why.
function W:Parse(text)
    local SS = E.SettingsShare
    if not SS then return nil, "unavailable" end
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text:sub(1, #W.PREFIX) ~= W.PREFIX then return nil, "prefix" end
    local allowed = setmetatable({}, { __index = function(_, k) return W.AllowedKey(k) or nil end })
    local values = SS.Decode(SS.PREFIX .. text:sub(#W.PREFIX + 1), allowed, {})
    if not values then return nil, "nothing" end
    local out = { workspaces = {}, profiles = {}, settings = {} }
    if type(values.panels) == "string" then out.panels = W.PanelsFromText(values.panels) end
    for i = 1, W.MAX do
        local name = W.CleanName(values["ws." .. i .. ".name"])
        if name then
            local act = values["ws." .. i .. ".for"]
            out.workspaces[#out.workspaces + 1] = { name = name, panels = W.PanelsFromText(values["ws." .. i .. ".panels"]),
                activity = isActivity[act] and act or nil }
        end
    end
    for _, a in ipairs(W.ACTIVITIES) do
        local preset = values["tp." .. a .. ".preset"]
        local prof
        if type(preset) == "string" then
            for _, p in ipairs(W.PRESETS) do if p == preset then prof = { preset = p } end end
        end
        for _, k in ipairs(W.TRACKER_KEYS) do
            local v = values["tp." .. a .. "." .. k]
            if v ~= nil and SettingOk(k, v) then
                prof = prof or {}
                prof.settings = prof.settings or {}
                prof.settings[k] = v
            end
        end
        if prof then out.profiles[a] = prof end
    end
    for _, k in ipairs(W.TRACKER_KEYS) do
        local v = values["set." .. k]
        if v ~= nil and SettingOk(k, v) then out.settings[k] = v end
    end
    return out
end

function W:Import(text)
    local p, why = self:Parse(text)
    if not p then return false, why end
    local n = 0
    if p.panels and #p.panels > 0 and type(AetherGuideCharDB) == "table" then AetherGuideCharDB.dashPanels = p.panels; n = n + 1 end
    local d = self:Data()
    for _, w in ipairs(p.workspaces) do
        local old = self:Find(w.name)
        if old then old.panels, old.activity = w.panels, w.activity; n = n + 1
        elseif #d.list < W.MAX then d.list[#d.list + 1] = w; n = n + 1 end
    end
    local profiles = self:Profiles()
    for a, prof in pairs(p.profiles) do profiles[a] = prof; n = n + 1 end
    for k, v in pairs(p.settings) do E:SetSetting(k, v, true); n = n + 1 end
    Redraw()
    RefreshDashboard()
    return n > 0, n
end

---------------------------------------------------------------------------
-- The dashboard's panel settings get workspace rows
---------------------------------------------------------------------------
do
    local D = DP()
    if D and D.Rows and not D.wsWrapped then
        D.wsWrapped = true
        local rows0 = D.Rows
        function D:Rows(...)
            local rows = rows0(self, ...)
            local extra = {
                { id = "panel:workspace", kind = "choice", section = "panels", label = L["Workspace"],
                  tip = L["Switch to another saved set of panels. Save one with the row below, or /ag workspace save <name>."],
                  text = function() return W:Data().active or L["none saved"] end,
                  click = function() local nx = W:Next(); if nx then W:Use(nx.name, true) end end },
                { id = "panel:wssave", kind = "action", section = "panels", label = L["Save these panels for what you're doing now"],
                  tip = L["Saves the panels below as a workspace named after the activity. With \"Change with what you're doing\" on, the dashboard switches to it by itself."],
                  button = L["Save"], run = function()
                      local SP = E.SidePanel
                      local a = W.Activity(SP and SP.Facts and SP:Facts() or {})
                      local ok = W:Save(W.ActivityLabel(a), a)
                      E:Print(ok and (L["Saved as the %s workspace."]):format(W.ActivityLabel(a)) or (L["You have %d workspaces, the most there can be. Delete one first."]):format(W.MAX))
                  end },
                { id = "panel:wsshare", kind = "action", section = "panels", label = L["Share your workspaces and tracker setup"],
                  tip = L["One line of text with your panels, workspaces, tracker profiles and tracker settings. /ag workspace import <text> reads it."],
                  button = L["Share"], run = function() W:ShowExport() end },
            }
            for i = #extra, 1, -1 do table.insert(rows, 1, extra[i]) end
            return rows
        end
    end
end

function W:ShowExport()
    local text = self:Export()
    if not text then return false end
    if E.OpenCopyText then E.OpenCopyText(L["Your AetherGuide layout"], text) else E:Print(text) end
    return true
end

---------------------------------------------------------------------------
-- The activity center's page
---------------------------------------------------------------------------
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Head(text) return E:ThemeText("|cffffd966") .. text .. "|r" end
local function Dim(text) return "|cff99aabb" .. text .. "|r" end

E.ActivityPages = E.ActivityPages or {}
E.ActivityPages.workspaces = function(_, rows, open)
    Row(rows, L["‹ Knowledge Center"], function() open("knowledge") end)
    Row(rows, Head(L["Dashboard workspaces"]), nil, L["Click one to switch to it."])
    local d = W:Data()
    if #d.list == 0 then Row(rows, "  " .. L["None yet. Set up the dashboard's panels, then /ag workspace save <name>."]) end
    for _, w in ipairs(d.list) do
        local name = w.name
        local text = "  " .. name .. (w.activity and (" " .. Dim((L["for %s"]):format(W.ActivityLabel(w.activity)))) or "")
            .. (d.active == name and (" " .. Dim(L["(in use)"])) or "")
        Row(rows, text, function() W:Use(name); open("workspaces") end)
    end
    local on = E:GetSetting("activityProfiles") == true
    Row(rows, Head(L["Tracker for each activity"]), nil, L["Click an activity to change what the tracker looks like there."])
    Row(rows, "  " .. (on and L["Changing with what you're doing: on"] or L["Changing with what you're doing: off"]),
        function() E:SetSetting("activityProfiles", not on); open("workspaces") end)
    for _, a in ipairs(W.ACTIVITIES) do
        local act = a
        Row(rows, ("  %s: %s"):format(W.ActivityLabel(a), W:ProfileLabel(a)) .. (W.state.current == a and (" " .. Dim(L["(now)"])) or ""),
            function() W:CycleProfile(act); open("workspaces") end,
            L["Click for the next choice: no change, compact, standard, detailed, or your own setup as it is now."])
    end
    Row(rows, Head(L["Share"]))
    Row(rows, "  " .. L["Copy your layout as text"], function() W:ShowExport() end)
    Row(rows, "  " .. Dim(L["Load one: /ag workspace import <text>"]))
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
local IMPORT_WHY = {
    prefix = "That text isn't an AetherGuide layout. Copy it again from /ag workspace export.",
    nothing = "That text holds nothing AetherGuide can use.",
}

local function ActivityFrom(word)
    word = tostring(word or ""):lower()
    for _, a in ipairs(W.ACTIVITIES) do
        if a == word or W.ActivityLabel(a):lower() == word then return a end
    end
    if word == "dungeons" or word == "raid" then return "dungeon" end
    if word == "pvp" or word == "bg" then return "battleground" end
end

E:RegisterSlash("workspace", function(rest)
    local raw = tostring(rest or "")
    local word, more = raw:match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    if word == "save" then
        local name, act = more:match("^(.-)%s+for%s+(%S+)$")
        name = name or more
        local a = act and ActivityFrom(act)
        if act and not a then E:Print(L["Activities: questing, dungeon, crafting, traveling, trading, battleground."]); return end
        local ok, why = W:Save(name, a)
        if ok then E:Print((L["Saved the dashboard's panels as %s."]):format(W.CleanName(name)))
        elseif why == "full" then E:Print((L["You have %d workspaces, the most there can be. Delete one first."]):format(W.MAX))
        else E:Print(L["Give it a name: /ag workspace save Dungeons for dungeon"]) end
    elseif word == "use" then
        if not W:Use(more) then E:Print(L["No workspace with that name."]) end
    elseif word == "delete" then
        E:Print(W:Delete(more) and L["Workspace deleted."] or L["No workspace with that name."])
    elseif word == "list" then
        local list = W:Data().list
        if #list == 0 then E:Print(L["No workspaces yet."]) end
        for _, w in ipairs(list) do E:Print("  " .. w.name .. (w.activity and (" (" .. W.ActivityLabel(w.activity) .. ")") or "")) end
    elseif word == "export" then
        W:ShowExport()
    elseif E.Compatibility and (word=="import" or word=="apply" or word=="cancel") then
        return E.Compatibility.Workspace(word,more)
    elseif word == "import" then
        local ok, n = W:Import(more)
        if ok then E:Print((L["Took %d parts of the layout."]):format(n))
        else E:Print(L[IMPORT_WHY[n] or IMPORT_WHY.nothing]) end
    elseif word ~= "" and W:Find(raw:match("^%s*(.-)%s*$")) then
        W:Use(raw:match("^%s*(.-)%s*$"))
    else
        local KC = E.KnowledgeCenter
        if not (KC and KC:OpenPage("workspaces")) then
            E:Print(L["/ag workspace save <name> [for <activity>], use <name>, delete <name>, list, export, import <text>"])
        end
    end
end, L["dashboard workspaces and tracker profiles for each activity: save, use, delete, list, export, import"])

-- /ag tracker auto | for <activity> <choice>: added to TrackerLayout's command.
do
    local c = E.slashCommands and E.slashCommands.tracker
    if c and not c.wsWrapped then
        c.wsWrapped = true
        local fn0 = c.fn
        c.fn = function(rest, ...)
            local word, more = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
            word = (word or ""):lower()
            if word == "auto" then
                local m = more:lower()
                local on = (m == "on") or (m ~= "off" and E:GetSetting("activityProfiles") ~= true)
                E:SetSetting("activityProfiles", on)
                E:Print(on and L["The tracker now changes with what you're doing."] or L["The tracker no longer changes by itself."])
                return
            elseif word == "for" then
                local act, choice = more:match("^(%S+)%s*(%S*)$")
                local a = ActivityFrom(act)
                if not a then E:Print(L["Activities: questing, dungeon, crafting, traveling, trading, battleground."]); return end
                choice = (choice or ""):lower()
                if choice == "" then E:Print(("%s: %s"):format(W.ActivityLabel(a), W:ProfileLabel(a))); return end
                if W:SetProfile(a, choice) then
                    E:Print((L["Tracker for %s: %s."]):format(W.ActivityLabel(a), W:ProfileLabel(a)))
                else
                    E:Print(L["Pick compact, standard, detailed, mine (your setup now) or none."])
                end
                return
            end
            return fn0(rest, ...)
        end
        c.help = L["set the tracker's size, layout and how much it shows: compact, standard or detailed; /ag tracker for dungeon compact, /ag tracker auto"]
    end
end
