-- AetherGuide/BugReport.lua
-- 9.0 (feature 8): a bug report you can paste in a forum or Discord post.
-- /ag bug keeps its full report (Core.lua, with the blocked actions from
-- CombatSafety.lua and the private values taken out by Resilience.lua) and
-- puts a short summary of about ten lines at the top of it:
--   the add-on and game versions and which UI is on (Glass or classic),
--   the guide (id and title), the step number and what the step says,
--   the zone and your position, your level, class and faction,
--   the last three AetherGuide errors with their file and line
--   (ErrorCatch.lua, else the session's guarded errors), the last action
--   the game blocked and the last action bar taint mark, when there are any.
-- No character, realm or guild names: only class, level and faction, and the
-- summary goes through the same redaction as the report.
-- The copy window shows it selected for Ctrl+C, with "Copy short" (the
-- summary alone) and "Copy full" (summary and full report) (UI.lua).
-- "Report a problem" is in Tools > More (ConceptACards.lua) and in the
-- tracker menu's list, E.TrackerMenuItems (nil-safe: a menu that reads it
-- adds the entries it finds).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local BR = {}
E.BugReport = BR

BR.ERRORS = 3       -- errors in the summary
BR.LINE_MAX = 200   -- characters a summary line keeps
BR.HEADER = "AetherGuide bug summary"
BR.FULL_HEADER = "Full report:"

local function Plain(v)
    if E.Plain then return E.Plain(v) end
    return v
end

local function Safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
    return nil
end

-- One line: no line breaks, no colour codes or bars, at most LINE_MAX. Pure.
function BR.Clip(s, max)
    s = tostring(s or "")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", "/"):gsub("[\r\n\t]+", " ")
    s = s:gsub("%s%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    max = max or BR.LINE_MAX
    if #s > max then s = s:sub(1, max - 3) .. "..." end
    return s
end

local function AddOnVersion(name)
    local meta = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    return Safe(meta, name, "Version")
end

-- "Glass" when the Modern Glass tracker or dashboard is on, else "classic".
function BR.UIName()
    local C = E.ConceptA
    if not C then return "classic" end
    local tracker = C.GlassTrackerActive and Safe(C.GlassTrackerActive, C) == true
    if not tracker and C.TrackerEnabled then tracker = Safe(C.TrackerEnabled) == true end
    local dash = C.Enabled and Safe(C.Enabled) == true
    if tracker and dash then return "Glass" end
    if tracker then return "Glass tracker, classic dashboard" end
    if dash then return "Glass dashboard, classic tracker" end
    return "classic"
end

-- The last `max` errors, newest first: the error recorder's (file:line
-- first), then the session's guarded errors not already there. Pure on
-- the two lists ({ text, count } and { where, msg, count }).
function BR.LastErrors(recorded, session, max, short)
    max = max or BR.ERRORS
    local out, seen = {}, {}
    for i = #(recorded or {}), 1, -1 do
        local e = recorded[i]
        local text = type(e) == "table" and BR.Clip(e.text, 160) or ""
        if text ~= "" and not seen[text] then
            seen[text] = true
            out[#out + 1] = ((e.count or 1) > 1) and ("%s (x%d)"):format(text, e.count) or text
            if #out >= max then return out end
        end
    end
    for i = #(session or {}), 1, -1 do
        local e = session[i]
        if type(e) == "table" then
            local msg = short and short(e.msg) or e.msg
            local text = BR.Clip(msg, 160)
            if text ~= "" and not seen[text] then
                seen[text] = true
                local line = ("[%s] %s"):format(tostring(e.where or "?"), text)
                out[#out + 1] = ((e.count or 1) > 1) and ("%s (x%d)"):format(line, e.count) or line
                if #out >= max then return out end
            end
        end
    end
    return out
end

local function Last(list) return type(list) == "table" and list[#list] or nil end

-- The summary's facts, read from the game and the add-on (each through
-- Plain: a hidden value is left out).
function BR.Facts()
    local f = {}
    f.version = tostring(E.PRODUCT_VERSION or "?")
    f.build = tostring((E.BuildId and Safe(E.BuildId, E)) or AddOnVersion("AetherGuide") or "?")
    if GetBuildInfo then
        local version, build = Safe(GetBuildInfo)
        f.game, f.gameBuild = Plain(version), Plain(build)
    end
    f.ui = BR.UIName()
    local step, idx, guide = Safe(E.GetActiveStep, E)
    if type(guide) == "table" then
        f.guideId, f.guideTitle = guide.id, guide.title
        f.stepIndex, f.stepCount = idx, type(guide.steps) == "table" and #guide.steps or 0
    end
    if type(step) == "table" then
        f.stepText = (E.DescribeStep and Safe(E.DescribeStep, E, step)) or step.note or step.action
        f.questId = step.questId
    end
    local mapId = C_Map and C_Map.GetBestMapForUnit and Plain(Safe(C_Map.GetBestMapForUnit, "player"))
    if mapId then
        local info = C_Map.GetMapInfo and Safe(C_Map.GetMapInfo, mapId)
        f.mapId, f.zone = mapId, info and Plain(info.name)
        local pos = C_Map.GetPlayerMapPosition and Safe(C_Map.GetPlayerMapPosition, mapId, "player")
        local x, y = pos and Plain(pos.x), pos and Plain(pos.y)
        if type(x) == "number" and type(y) == "number" then f.x, f.y = x * 100, y * 100 end
    end
    f.level = Plain(UnitLevel and Safe(UnitLevel, "player"))
    if UnitClass then f.class = Plain(select(2, Safe(UnitClass, "player"))) end
    f.faction = Plain(UnitFactionGroup and Safe(UnitFactionGroup, "player"))
    local EC = E.ErrorCatch
    local recorded = EC and EC.List and Safe(EC.List, EC) or {}
    f.errors = BR.LastErrors(recorded, E.errorLog, BR.ERRORS, EC and EC.Short)
    local CS = E.CombatSafety
    if CS then
        f.blocked = CS.Lines and Last(Safe(CS.Lines, CS))
        f.taint = CS.BarLines and Last(Safe(CS.BarLines, CS))
    end
    return f
end

-- The summary lines from the facts. Pure.
function BR.SummaryLines(f)
    f = f or {}
    local out = { BR.HEADER }
    local function add(s) out[#out + 1] = BR.Clip(s) end
    add(("Add-on: AetherGuide %s (build %s) · Game %s (%s) · UI: %s"):format(f.version or "?", f.build or "?",
        tostring(f.game or "?"), tostring(f.gameBuild or "?"), f.ui or "classic"))
    if f.guideId then
        add(("Guide: %s · %s · step %s of %s"):format(tostring(f.guideId), tostring(f.guideTitle or "?"),
            tostring(f.stepIndex or "?"), tostring(f.stepCount or "?")))
        add(("Step: %s%s"):format(tostring(f.stepText or "-"), f.questId and (" (quest " .. tostring(f.questId) .. ")") or ""))
    else
        add("Guide: none selected")
    end
    if f.x and f.y then
        add(("Where: %s (map %s) at %.1f, %.1f"):format(tostring(f.zone or "?"), tostring(f.mapId or "?"), f.x, f.y))
    else
        add(("Where: %s (map %s)"):format(tostring(f.zone or "?"), tostring(f.mapId or "?")))
    end
    add(("Character: level %s %s, %s"):format(tostring(f.level or "?"), tostring(f.class or "?"), tostring(f.faction or "?")))
    if f.errors and #f.errors > 0 then
        for _, e in ipairs(f.errors) do add("Error: " .. e) end
    else
        add("Errors: none")
    end
    if f.blocked then add("Blocked: " .. f.blocked) end
    if f.taint then add("Taint: " .. f.taint) end
    return out
end

-- The short summary, as text, private values taken out.
function BR.ShortText()
    local text = table.concat(BR.SummaryLines(BR.Facts()), "\n")
    local R = E.Resilience
    if R and R.Redact then text = (R.Redact(text)) end
    return text
end

-- The full report keeps every line it had; the summary goes on top.
local build = E.BuildBugReport
if build then
    function E:BuildBugReport(...)
        local full = build(self, ...)
        local ok, short = pcall(BR.ShortText)
        if not ok or type(short) ~= "string" or type(full) ~= "string" then return full end
        return short .. "\n\n" .. BR.FULL_HEADER .. "\n" .. full
    end
end

-- The two texts the copy window's buttons give.
function BR.Texts()
    local full = E:BuildBugReport()
    local short = full:match("^(.-)\n\n" .. BR.FULL_HEADER:gsub("%p", "%%%0") .. "\n") or BR.ShortText()
    return short, full
end

-- "Report a problem": the report in the copy window.
function BR.Open()
    if E.OpenBugReport then return E.OpenBugReport() end
    if E.OpenCopyText then E.OpenCopyText(L["Bug report"], E:BuildBugReport()) end
end

-- The tracker menu's entries (a menu that reads E.TrackerMenuItems shows
-- them; nothing else depends on it).
E.TrackerMenuItems = E.TrackerMenuItems or {}
local function AddMenuItem(item)
    for _, it in ipairs(E.TrackerMenuItems) do if it.id == item.id then return end end
    E.TrackerMenuItems[#E.TrackerMenuItems + 1] = item
end
E.AddTrackerMenuItem = E.AddTrackerMenuItem or AddMenuItem
E.AddTrackerMenuItem({ id = "reportProblem", label = L["Report a problem"],
    tooltip = L["A short summary and the full report, ready to copy and paste in a post."], run = BR.Open })
