-- AetherGuide/DashboardSettings.lua
-- Every setting, in the dashboard (5.0). The old standalone settings window
-- is gone: the dashboard's Settings view lists the sections, and a section
-- shows its rows with a switch, a choice, a slider or buttons right on the
-- row. This file is what those rows are (pure enough to test); Dashboard.lua
-- draws them.
--
-- A row: { id, kind, label, tip, section, ... } where kind is
--   "toggle"   get() -> on, set(on)
--   "choice"   text() -> the choice's name, click() moves to the next one
--   "slider"   get() -> value, set(value), min, max, step, text(value)
--   "buttons"  items = { { label, tip, run, color = { r, g, b } } }
--   "action"   button = "Text", run()
-- Rows come from: the Look section (glass opacity, tracker scale, border
-- tint, quick layouts, reset), the built-in rows below, every setting in
-- settingDefs (RegisterSetting) and every RegisterSettingAction.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local S = {}
E.DashboardSettings = S

local function DB() return AetherGuideDB end

-- A label from an older row that ended in a colon ("Smart travel:").
function S.Bare(text)
    text = tostring(text or "")
    return (text:gsub("%s*[:：]%s*$", ""))
end

---------------------------------------------------------------------------
-- The look: glass opacity, tracker scale, border tint, quick layouts
---------------------------------------------------------------------------
S.PRESETS = {
    { name = "Aether Cyan",     r = 0.45, g = 0.82, b = 1.00, a = 0.60 },
    { name = "Arcane Violet",   r = 0.72, g = 0.48, b = 1.00, a = 0.62 },
    { name = "Astral Gold",     r = 1.00, g = 0.82, b = 0.38, a = 0.60 },
    { name = "Emerald Crystal", r = 0.36, g = 0.92, b = 0.65, a = 0.60 },
    { name = "Frost White",     r = 0.88, g = 0.94, b = 1.00, a = 0.55 },
}

S.PROFILES = {
    { name = "Minimalist Glass", bgAlpha = 0.42, scale = 0.95, compact = true,
      borderColor = { 0.45, 0.82, 1.00, 0.45 } },
    { name = "Full Quest HUD", bgAlpha = 0.66, scale = 1.00, compact = false,
      borderColor = { 0.45, 0.82, 1.00, 0.60 } },
    { name = "High-Contrast Glass", bgAlpha = 0.88, scale = 1.05, compact = false,
      borderColor = { 1.00, 0.82, 0.38, 0.85 } },
}

S.OPACITY = { min = 0.20, max = 0.95, step = 0.05 }
S.SCALE = { min = 0.75, max = 1.35, step = 0.05 }

-- The glass settings now (the saved ones, or the default look).
function S.Glass()
    local get = E.GetGlassConfig
    local cfg = get and get() or nil
    return type(cfg) == "table" and cfg or {}
end

local function Glass()
    local db = DB()
    if not db then return nil end
    if type(db.glass) ~= "table" then
        -- Start from the look you have, so one change doesn't drop the rest.
        local now, copy = S.Glass(), {}
        for k, v in pairs(now) do copy[k] = type(v) == "table" and { unpack(v) } or v end
        db.glass = copy
    end
    return db.glass
end

-- Draw the tracker and every glass window again with the saved look.
function S.Apply()
    if E.ApplyLiveGlassTheme then E.ApplyLiveGlassTheme() end
end

-- A value on a slider's steps, within its ends. Pure.
function S.Snap(v, range)
    v = tonumber(v) or range.min
    v = math.max(range.min, math.min(range.max, v))
    local n = math.floor((v - range.min) / range.step + 0.5)
    return tonumber(("%.2f"):format(range.min + n * range.step))
end

function S:SetOpacity(v)
    local g = Glass()
    if not g then return nil end
    g.bgAlpha = S.Snap(v, S.OPACITY)
    S.Apply()
    return g.bgAlpha
end

function S:SetScale(v)
    local g = Glass()
    if not g then return nil end
    g.scale = S.Snap(v, S.SCALE)
    S.Apply()
    return g.scale
end

function S:SetTint(i)
    local p, g = S.PRESETS[i], Glass()
    if not (p and g) then return false end
    g.borderColor = { p.r, p.g, p.b, p.a }
    S.Apply()
    return true
end

function S:ApplyProfile(i)
    local p, db = S.PROFILES[i], DB()
    if not (p and db) then return false end
    db.compact = p.compact
    db.glass = { bgAlpha = p.bgAlpha, scale = p.scale, profileName = p.name,
        borderColor = { p.borderColor[1], p.borderColor[2], p.borderColor[3], p.borderColor[4] } }
    S.Apply()
    if E.ApplyCompactMode then E.ApplyCompactMode() end
    return true
end

-- Back to the add-on's own look (the first glass theme) at its normal size.
function S:ResetTheme()
    local db = DB()
    if not db then return false end
    local T = E.GlassThemes
    if T and T.Reset then
        db.glass = { scale = 1.0 }
        T:Reset()
    else
        db.glass = { bgAlpha = 0.66, scale = 1.0, borderColor = { 0.45, 0.82, 1.0, 0.60 }, profileName = "Full Quest HUD" }
    end
    S.Apply()
    return true
end

local function Percent(v) return math.floor((tonumber(v) or 0) * 100 + 0.5) end

-- The Look section's own rows.
function S.LookRows()
    local tints, layouts = {}, {}
    for i, p in ipairs(S.PRESETS) do
        tints[i] = { label = "", tip = L[p.name], color = { p.r, p.g, p.b }, run = function() S:SetTint(i) end }
    end
    for i, p in ipairs(S.PROFILES) do
        layouts[i] = { label = L[p.name:match("^%S+")], tip = L[p.name], run = function() S:ApplyProfile(i) end }
    end
    return {
        { id = "look:opacity", kind = "slider", section = "look", min = S.OPACITY.min, max = S.OPACITY.max, step = S.OPACITY.step,
          label = S.Bare(L["Glass opacity: %d%%"]:gsub("%%d%%%%", "")),
          text = function(v) return L["Glass opacity: %d%%"]:format(Percent(v)) end,
          get = function() return S.Glass().bgAlpha or 0.66 end, set = function(v) S:SetOpacity(v) end },
        { id = "look:scale", kind = "slider", section = "look", min = S.SCALE.min, max = S.SCALE.max, step = S.SCALE.step,
          label = S.Bare(L["Tracker scale: %d%%"]:gsub("%%d%%%%", "")),
          text = function(v) return L["Tracker scale: %d%%"]:format(Percent(v)) end,
          get = function() return S.Glass().scale or 1.0 end, set = function(v) S:SetScale(v) end },
        { id = "look:tint", kind = "buttons", section = "look", label = S.Bare(L["Glass border tint:"]), items = tints },
        { id = "look:layouts", kind = "buttons", section = "look", label = S.Bare(L["Quick layout profiles:"]), items = layouts },
        { id = "look:reset", kind = "action", section = "look", label = L["Reset theme"], button = L["Reset theme"],
          run = function() S:ResetTheme() end },
    }
end

---------------------------------------------------------------------------
-- The built-in rows: older settings kept straight in AetherGuideDB
---------------------------------------------------------------------------
local function Flag(key, onByDefault, after)
    return function() local db = DB(); if onByDefault then return not (db and db[key] == false) end; return db ~= nil and db[key] == true end,
        function(on)
            local db = DB()
            if key == "autoPickReward" then E:SetRewardConsent(on)
            elseif db then db[key] = on and true or false end
            if after then pcall(after) end
            E:FireEvent("SETTING_CHANGED", key, on and true or false)
        end
end

local function Builtin(key, section, label, tip, onByDefault, after)
    local get, set = Flag(key, onByDefault, after)
    return { id = "builtin:" .. key, key = key, kind = "toggle", section = section, label = label, tip = tip, get = get, set = set }
end

function S.BuiltinRows()
    return {
        Builtin("autoSuggestZone", "quests", S.Bare(L["Zone auto-suggest:"]), "When you enter a zone, offer a guide for it if you have one.", true),
        Builtin("autoInteract", "quests", S.Bare(L["Take and hand in route quests:"]),
            "Accept and turn in the route's quests when you talk to a quest giver. Hold Shift to do it yourself.", false),
        Builtin("autoPickReward", "quests", S.Bare(L["Auto-pick quest rewards:"]),
            "Take the best reward for your class when a route quest offers a choice", false),
        Builtin("smartTravel", "travel", S.Bare(L["Smart travel:"]),
            "Suggest flight paths, boats, zeppelins and your Hearthstone when they're quicker than running", true,
            function() if E.ResetTravelHint then E:ResetTravelHint() end end),
        Builtin("gearAdvisor", "gear", S.Bare(L["Gear advisor:"]),
            "Mark upgrades in item tooltips and offer to equip upgrades from your bags", true),
        Builtin("autoWaypoint", "map", S.Bare(L["Auto-pin waypoints:"]), "Put a waypoint on the map for each new step.", true),
        Builtin("locked", "display", S.Bare(L["Lock tracker position:"]), "Stop the tracker from being moved or resized by accident.", false),
        Builtin("soundEnabled", "display", S.Bare(L["Step audio chimes:"]), "Play a short sound when a step is done.", true),
        Builtin("showMinimap", "display", S.Bare(L["Minimap button:"]), "Show AetherGuide's button by the minimap.", true,
            function() if E.ApplyMinimapVisibility then E.ApplyMinimapVisibility() end end),
    }
end
-- Older name: the window's own rows ({ label, tip, section }).
E.settingsBuiltinRows = S.BuiltinRows()

---------------------------------------------------------------------------
-- Rows from RegisterSetting and RegisterSettingAction
---------------------------------------------------------------------------
function S.DefRow(def)
    local row = { id = "setting:" .. tostring(def.key), key = def.key, def = def, label = L[def.label],
        tip = def.tooltip, section = E:GetSettingSection(def) }
    if def.choices then
        row.kind = "choice"
        row.text = function() return E:SettingChoiceLabel(def) end
        row.click = function() E:SetSetting(def.key, E:NextSettingChoice(def)) end
    else
        row.kind = "toggle"
        row.get = function() return E:GetSetting(def.key) and true or false end
        row.set = function(on) E:SetSetting(def.key, on and true or false) end
    end
    return row
end

function S.ActionRow(a)
    local known = false
    for _, sec in ipairs(E.SETTING_SECTIONS or {}) do if sec.id == a.section then known = true end end
    return { id = "action:" .. a.id, kind = "action", section = known and a.section or "other",
        label = L[a.label or a.id], tip = a.tooltip, button = L[a.button or "Change"], run = a.run, shown = a.shown }
end

-- A row's control can be used now (an action may hide itself).
local function Visible(row)
    if type(row.shown) ~= "function" then return true end
    local ok, on = pcall(row.shown)
    return ok and on and true or false
end

---------------------------------------------------------------------------
-- Pinned commands (9263): the /ag commands you use most, pinned from the
-- Commands section (or /ag panel pin <word>), at the top of that section,
-- in the side panel and in a row on the dashboard's home. Each says when it
-- won't do much now (not in a group, not in an instance, in combat, its part
-- of AetherGuide turned off); that is advice only, the command still runs.
-- Pinning only runs a command when you click it. Saved account wide in
-- AetherGuideDB.pinnedCommands, at most S.PIN_MAX words.
---------------------------------------------------------------------------
S.PIN_MAX = 8
S.GROUP_WORDS = { party = true, sendstep = true, groupsync = true, raidcheck = true, signup = true, council = true }
S.INSTANCE_WORDS = { bosscard = true, encounter = true, instance = true }
S.NOT_IN_COMBAT = { keys = true, reset = true, safemode = true, repair = true }

local function Known(word)
    local Help = E.SlashHelp
    return type(word) == "string" and Help and Help:Line(word) ~= nil
end

-- The pinned words, cleaned: known commands, no repeats, at most PIN_MAX.
function S.Pins()
    local db = DB()
    local list = db and db.pinnedCommands
    if type(list) ~= "table" then return {} end
    local out, seen = {}, {}
    for _, w in ipairs(list) do
        if type(w) == "string" and not seen[w] and Known(w) and #out < S.PIN_MAX then seen[w] = true; out[#out + 1] = w end
    end
    if db then db.pinnedCommands = out end
    return out
end

function S.IsPinned(word)
    for _, w in ipairs(S.Pins()) do if w == word then return true end end
    return false
end

-- Pin or unpin a word: true, or false and why ("unknown", "full").
function S.SetPinned(word, on)
    word = tostring(word or ""):lower():gsub("^%s*/?ag%s+", ""):gsub("^%s+", ""):gsub("%s+$", "")
    local db = DB()
    if not db then return false, "unknown" end
    local pins = S.Pins()
    if on then
        if not Known(word) then return false, "unknown" end
        if S.IsPinned(word) then return true end
        if #pins >= S.PIN_MAX then return false, "full" end
        pins[#pins + 1] = word
    else
        for i = #pins, 1, -1 do if pins[i] == word then table.remove(pins, i) end end
    end
    db.pinnedCommands = pins
    E:FireEvent("PINNED_COMMANDS_CHANGED")
    return true
end
function S.TogglePin(word) return S.SetPinned(word, not S.IsPinned(word)) end

-- Where you are, for the hints: { combat, group, instance }.
function S.PinContext()
    local P = E.Plain
    local inside = IsInInstance and P(IsInInstance())
    return {
        combat = InCombatLockdown and P(InCombatLockdown()) == true or false,
        group = IsInGroup and P(IsInGroup()) == true or false,
        instance = inside == true,
    }
end

-- Why a command won't do much now, or nil. ctx: S.PinContext(). Pure but
-- for which parts of AetherGuide are on.
function S.Availability(word, ctx)
    ctx = ctx or {}
    local PS = E.ProductSystems
    local sys = PS and PS.ForWord and PS:ForWord(word)
    if sys and PS:IsOff(sys) then
        return (L["Turned off: /ag setup on %s turns it back on."]):format(sys)
    end
    if ctx.combat and S.NOT_IN_COMBAT[word] then return L["Waits until the fight is over."] end
    if S.GROUP_WORDS[word] and not ctx.group then return L["Only does something in a group."] end
    if S.INSTANCE_WORDS[word] and not ctx.instance then return L["Only does something in a dungeon or raid."] end
    return nil
end

-- Run a command as if typed.
function S.RunCommand(word)
    local run = SlashCmdList and SlashCmdList.AETHERGUIDE
    if run then run(word) end
end

-- The pinned commands with their hints: { { word, label, help, hint } }.
function S.Palette(ctx)
    ctx = ctx or S.PinContext()
    local Help = E.SlashHelp
    local out = {}
    for _, w in ipairs(S.Pins()) do
        out[#out + 1] = { word = w, label = "/ag " .. w, help = Help and Help:Line(w) or "", hint = S.Availability(w, ctx) }
    end
    return out
end

-- The Commands section: every /ag command, by topic, with a Run button (the
-- same as typing it; one that needs more words says what to add). Pinned
-- commands come first, with their hints; each row can be pinned or unpinned.
function S.CommandRows()
    local out = {}
    local Help = E.SlashHelp
    if not Help then return out end
    local ctx = S.PinContext()
    local topicOf = {}
    for _, t in ipairs(Help:Topics()) do for _, word in ipairs(t.words) do topicOf[word] = t end end
    local function Row(word, t, pinned)
        local line = Help:Line(word) or ""
        local hint = pinned and S.Availability(word, ctx) or nil
        return { id = "cmd:" .. word, kind = "action", section = "commands",
            label = "/ag " .. word, button = L["Run"],
            tip = (pinned and ((hint or L["Pinned"]) .. "  ·  ") or "") .. L[t.label] .. ": " .. line,
            pinned = pinned or nil, hint = hint,
            pin = { get = function() return S.IsPinned(word) end, toggle = function() return S.TogglePin(word) end },
            run = function() S.RunCommand(word) end }
    end
    local pinned = {}
    for _, w in ipairs(S.Pins()) do
        if topicOf[w] then pinned[w] = true; out[#out + 1] = Row(w, topicOf[w], true) end
    end
    for _, t in ipairs(Help:Topics()) do
        for _, word in ipairs(t.words) do
            if not pinned[word] then out[#out + 1] = Row(word, t, false) end
        end
    end
    return out
end

-- One section's rows, in order: its own (Look), built-in, registered, actions.
function S.Rows(section)
    local out = {}
    if section == "commands" then return S.CommandRows() end
    if section == "look" then
        for _, r in ipairs(S.LookRows()) do out[#out + 1] = r end
    end
    for _, r in ipairs(S.BuiltinRows()) do
        if r.section == section then out[#out + 1] = r end
    end
    for _, def in ipairs(E.settingDefs or {}) do
        if E:GetSettingSection(def) == section then out[#out + 1] = S.DefRow(def) end
    end
    for _, a in ipairs(E.settingActions or {}) do
        local r = S.ActionRow(a)
        if r.section == section and Visible(r) then out[#out + 1] = r end
    end
    return out
end

function S.SectionLabel(id)
    for _, sec in ipairs(E.SETTING_SECTIONS or {}) do
        if sec.id == id then return L[sec.label] end
    end
    return tostring(id)
end

-- How many rows each section has: { [id] = n }.
function S.Counts()
    local out = {}
    for _, sec in ipairs(E.SETTING_SECTIONS or {}) do out[sec.id] = #S.Rows(sec.id) end
    return out
end

-- Words the Look rows answer to besides their names.
S.LOOK_WORDS = { "theme", "colour", "color", "opacity", "see-through", "scale", "size", "tint", "layout" }

-- Every row in every section with all the words in its name, line or
-- section, in section order. Pure but for the settings it reads.
function S.Search(query)
    local words = {}
    for w in tostring(query or ""):lower():gmatch("%S+") do words[#words + 1] = w end
    if #words == 0 then return {} end
    local out, seen = {}, {}
    for _, sec in ipairs(E.SETTING_SECTIONS or {}) do
        local where = L[sec.label]
        for _, r in ipairs(S.Rows(sec.id)) do
            local hay = { r.label or "", r.tip and L[r.tip] or "", where, r.button or "" }
            if sec.id == "look" then hay[#hay + 1] = table.concat(S.LOOK_WORDS, " ") end
            local text = table.concat(hay, " "):lower()
            local all = true
            for _, w in ipairs(words) do if not text:find(w, 1, true) then all = false; break end end
            if all and not seen[r.id] then seen[r.id] = true; out[#out + 1] = r end
        end
    end
    return out
end

-- The pinned commands on the dashboard's home, after Favorites and recent.
do
    local D = E.Dashboard
    if D and D.AddHomeSection then
        D:AddHomeSection({ id = "pinnedCommands", order = 12, head = L["Pinned commands"], items = function()
            local out = {}
            for _, p in ipairs(S.Palette()) do
                local pal = p
                out[#out + 1] = { text = pal.label .. (pal.hint and " *" or ""), icon = "Interface\\Icons\\INV_Misc_Note_01",
                    tip = function()
                        local lines = { { text = pal.help } }
                        if pal.hint then lines[#lines + 1] = { text = pal.hint, color = "gold" } end
                        return pal.label, lines
                    end,
                    click = function() S.RunCommand(pal.word) end,
                    rightClick = function() S.SetPinned(pal.word, false); if D.Refresh then D:Refresh() end end }
            end
            return out
        end })
    end
end
E:RegisterCallback("PINNED_COMMANDS_CHANGED", function()
    local SP = E.SidePanel
    if SP and SP.Refresh then pcall(SP.Refresh, SP) end
end)

---------------------------------------------------------------------------
-- The inspector, as actions in Other
---------------------------------------------------------------------------
E:RegisterSettingAction({ id = "inspector", section = "other", label = "Step inspector and route audit",
    tooltip = "The step you're on in detail: its quest, NPC, map and spot.", button = "Inspector",
    run = function() if E.OpenInspector then E.OpenInspector(false) end end })
E:RegisterSettingAction({ id = "validate", section = "other", label = "Validate routes",
    tooltip = "Checks every guide you have for steps with a missing spot or quest.", button = "Validate routes",
    run = function() if E.OpenInspector then E.OpenInspector(true) end end })
E:RegisterSettingAction({ id = "bugreport", section = "other", label = "Bug report",
    tooltip = "What to copy into a bug report: your version, guide and step.", button = "Bug report",
    run = function() if E.OpenBugReport then E.OpenBugReport() end end })
