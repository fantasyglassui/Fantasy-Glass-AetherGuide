-- AetherGuide/WorkspaceNav.lua
-- 8.2 phase 14 (8135): moving between workspaces (Workspaces.lua, 7.0).
-- A workspace can now hold the tracker's setup too, not only the
-- dashboard's panels, so one switch changes the whole layout for what
-- you're doing; and you can step through your workspaces and go back to
-- the one before.
--   /ag workspace save <name> [for <activity>] with tracker
--                               keep the tracker's setup in the workspace too
--   /ag workspace next | prev   the next or the one before, in your list
--   /ag workspace back          the workspace you used before this one
-- A key for "next workspace" is in Key Bindings, under AetherGuide. With
-- "Change with what you're doing" on, a workspace switched to by itself
-- keeps the tracker profile for that activity instead.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local W = E.Workspaces
if not W then return end
local WN = {}
E.WorkspaceNav = WN

WN.HISTORY = 10
WN.history = {}   -- workspaces used before, this session (newest last)

local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

-- Only tracker settings that exist and take that value. Pure but for the
-- settings' definitions.
function WN.CleanTracker(t)
    if type(t) ~= "table" then return nil end
    local out, any = {}, false
    for _, k in ipairs(W.TRACKER_KEYS) do
        local v = t[k]
        local def = E.GetSettingDef and E:GetSettingDef(k)
        if v ~= nil and def and (not E.SettingValueOK or E:SettingValueOK(def, v)) then out[k] = v; any = true end
    end
    return any and out or nil
end

local function TrackerNow()
    local out = {}
    for _, k in ipairs(W.TRACKER_KEYS) do
        if E.GetSettingDef and E:GetSettingDef(k) then out[k] = E:GetSetting(k) end
    end
    return out
end

local function Redraw()
    if E.RedrawTracker then pcall(E.RedrawTracker) end
    if E.RefreshTrackerChips then pcall(E.RefreshTrackerChips) end
end

-- Save: "with tracker" keeps the tracker's setup too.
local save0 = W.Save
function W:Save(name, activity, withTracker)
    local ok, w = save0(self, name, activity)
    if ok and type(w) == "table" then
        if withTracker then w.tracker = WN.CleanTracker(TrackerNow())
        elseif withTracker == false then w.tracker = nil end
    end
    return ok, w
end

-- Use: a workspace you pick (not one switched to by itself) puts its
-- tracker setup in place, and the one before is remembered for Back.
local use0 = W.Use
function W:Use(name, quiet, fromBack)
    local before = self:Data().active
    local ok = use0(self, name, quiet)
    if not ok then return ok end
    local w = self:Find(name)
    if not quiet and w then
        if before and before ~= w.name and not fromBack then
            WN.history[#WN.history + 1] = before
            while #WN.history > WN.HISTORY do table.remove(WN.history, 1) end
        end
        local t = WN.CleanTracker(w.tracker)
        if t then
            local busy = false
            for k, v in pairs(t) do if E:GetSetting(k) ~= v then E:SetSetting(k, v, true); busy = true end end
            if busy then Redraw() end
        end
    end
    return ok
end

-- The workspace delta steps away from the active one (1 next, -1 before).
-- Pure on the list and the active name.
function WN.Step(list, active, delta)
    if #list == 0 then return nil end
    local at = 0
    for i, w in ipairs(list) do if w.name == active then at = i end end
    if at == 0 then return delta < 0 and list[#list] or list[1] end
    return list[((at - 1 + delta) % #list) + 1]
end

function WN:Go(delta)
    local w = WN.Step(W:Data().list, W:Data().active, delta)
    if not w then E:Print(L["No workspaces yet. Set up the dashboard's panels, then /ag workspace save <name>."]); return nil end
    W:Use(w.name)
    return w
end

function WN:Back()
    while #WN.history > 0 do
        local name = table.remove(WN.history)
        if W:Find(name) then W:Use(name, false, true); return name end
    end
    E:Print(L["No workspace to go back to yet."])
end

-- /ag workspace next | prev | back | save ... with tracker
do
    local c = E.slashCommands and E.slashCommands.workspace
    if c and not c.navWrapped then
        c.navWrapped = true
        local fn0 = c.fn
        c.fn = function(rest, ...)
            local word, more = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
            word = (word or ""):lower()
            if word == "next" then return WN:Go(1)
            elseif word == "prev" or word == "previous" then return WN:Go(-1)
            elseif word == "back" then return WN:Back()
            elseif word == "save" then
                local base, with = more:match("^(.-)%s+[Ww][Ii][Tt][Hh]%s+[Tt][Rr][Aa][Cc][Kk][Ee][Rr]$")
                if base then
                    local name, act = base:match("^(.-)%s+for%s+(%S+)$")
                    name = name or base
                    local a
                    if act then
                        for _, x in ipairs(W.ACTIVITIES) do if x == act:lower() or W.ActivityLabel(x):lower() == act:lower() then a = x end end
                        if not a then E:Print(L["Activities: questing, dungeon, crafting, traveling, trading, battleground."]); return end
                    end
                    local ok, w = W:Save(name, a, true)
                    if ok then E:Print((L["Saved the dashboard's panels and the tracker's setup as %s."]):format(w.name))
                    else E:Print(L["Give it a name: /ag workspace save Dungeons for dungeon"]) end
                    return
                end
            end
            return fn0(rest, ...)
        end
        c.help = L["dashboard workspaces and tracker profiles for each activity: save (with tracker), use, next, prev, back, list, export, import"]
    end
end

-- The workspaces page: next, back, and which ones carry a tracker setup.
do
    local page0 = E.ActivityPages and E.ActivityPages.workspaces
    if page0 then
        E.ActivityPages.workspaces = function(page, rows, open)
            page0(page, rows, open)
            local list = W:Data().list
            -- After "‹ Knowledge Center" and the heading.
            local at = math.min(3, #rows + 1)
            for _, r in ipairs(rows) do
                for _, w in ipairs(list) do
                    if w.tracker and type(r.text) == "string" and r.text:find("  " .. w.name, 1, true) == 1 then
                        r.text = r.text .. " |cff99aabb" .. L["+ tracker"] .. "|r"
                    end
                end
            end
            if #list > 1 then
                table.insert(rows, at, { text = "  " .. L["Next workspace"], onClick = function() WN:Go(1); open("workspaces") end,
                    tooltip = L["Also on a key: Key Bindings, AetherGuide, Next workspace."] })
            end
            if #WN.history > 0 then
                table.insert(rows, at, { text = "  " .. (L["Back to %s"]):format(WN.history[#WN.history]), onClick = function() WN:Back(); open("workspaces") end })
            end
            table.insert(rows, #rows + 1, { text = "  |cff99aabb" .. L["Keep the tracker's setup too: /ag workspace save <name> with tracker"] .. "|r" })
        end
    end
end

