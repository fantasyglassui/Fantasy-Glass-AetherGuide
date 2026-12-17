-- AetherGuide/AccessProfiles.lua
-- 8.2 phase 14 (8140): accessibility profiles. Contrast, text size, the
-- size of AetherGuide's windows and how much the tracker shows (information
-- density), kept together as a profile you switch to in one go. Five come
-- with the add-on (Standard, Low vision, Colour-blind, Calm, Everything);
-- save your own from how things are now (at most AP.MAX, on this computer for
-- every character).
--   /ag see profiles             the list
--   /ag see profile <name>       switch to one
--   /ag see save <name>          keep how it looks now as a profile
--   /ag see forget <name>        delete one of yours
-- Switching keeps what you had, so /ag see profile back puts it back.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local APF = {}
E.AccessProfiles = APF

APF.MAX = 8
APF.NAME_MAX = 24
-- What a profile holds: settings, and "uiScale" (the windows' size).
APF.KEYS = { "accessTextScale", "accessLargeText", "accessHighContrast", "accessShapes", "accessMarks",
    "trackerUpcoming", "trackerNoteLines", "minimalMode", "stepReadingLevel", "reduceMotion", "uiScale" }
APF.SCALE_MIN, APF.SCALE_MAX = 0.75, 1.35

APF.BUILTIN = {
    { id = "standard", name = "Standard", detail = "How AetherGuide looks when you first use it.",
      values = { accessTextScale = 1, accessLargeText = false, accessHighContrast = false, accessShapes = false, accessMarks = true,
          trackerUpcoming = 3, trackerNoteLines = "all", minimalMode = false, stepReadingLevel = "standard", reduceMotion = false,
          uiScale = 1 } },
    { id = "lowvision", name = "Low vision", detail = "Big text, high contrast, bigger windows and fewer lines to read.",
      values = { accessTextScale = 1.4, accessLargeText = false, accessHighContrast = true, accessShapes = true, accessMarks = true,
          trackerUpcoming = 1, trackerNoteLines = "two", minimalMode = false, uiScale = 1.15 } },
    { id = "colourblind", name = "Colour-blind", detail = "Shapes and words wherever a colour means something.",
      values = { accessShapes = true, accessMarks = true } },
    { id = "calm", name = "Calm", detail = "Only the step and the arrow, short step text and no moving parts. Danger lines stay on Hardcore.",
      values = { trackerUpcoming = 1, trackerNoteLines = "none", minimalMode = true, stepReadingLevel = "expert", reduceMotion = true } },
    { id = "everything", name = "Everything", detail = "All the lines, the most upcoming steps and step text that explains more.",
      values = { trackerUpcoming = 5, trackerNoteLines = "all", minimalMode = false, stepReadingLevel = "beginner" } },
}

local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

function APF.CleanName(name)
    name = Trim(tostring(name or ""):gsub("[|;:\\]", ""))
    if name == "" then return nil end
    return name:sub(1, APF.NAME_MAX)
end

local isKey = {}
for _, k in ipairs(APF.KEYS) do isKey[k] = true end

-- Is v a value the setting can take? get(key) gives the setting's
-- definition (nil: unknown, refused). Pure.
function APF.ValueOK(key, v, def)
    if not isKey[key] then return false end
    if key == "uiScale" then return type(v) == "number" and v >= APF.SCALE_MIN and v <= APF.SCALE_MAX end
    if not def then return false end
    if def.choices and key ~= "accessTextScale" then
        for _, c in ipairs(def.choices) do if c.value == v then return true end end
        return false
    end
    local kind = def.default ~= nil and type(def.default) or nil
    if kind and type(v) ~= kind then return false end
    if type(v) == "number" and ((def.min and v < def.min) or (def.max and v > def.max)) then return false end
    return true
end

-- Only the values that are allowed. Pure (defs: key -> definition).
function APF.Clean(values, defs)
    local out, n = {}, 0
    for k, v in pairs(type(values) == "table" and values or {}) do
        if APF.ValueOK(k, v, defs and defs[k]) then out[k] = v; n = n + 1 end
    end
    return out, n
end

local function Defs()
    local out = {}
    for _, k in ipairs(APF.KEYS) do out[k] = E.GetSettingDef and E:GetSettingDef(k) or nil end
    return out
end

local function Glass() return type(AetherGuideDB) == "table" and type(AetherGuideDB.glass) == "table" and AetherGuideDB.glass or nil end

-- How things are now, as a profile's values.
function APF.Current()
    local out = {}
    for _, k in ipairs(APF.KEYS) do
        if k == "uiScale" then
            local g = Glass()
            out[k] = g and tonumber(g.scale) or 1
        elseif E.GetSettingDef and E:GetSettingDef(k) then
            out[k] = E:GetSetting(k)
        end
    end
    return APF.Clean(out, Defs())
end

-- Puts values in place; returns how many changed.
function APF.Apply(values)
    local clean = APF.Clean(values, Defs())
    local n = 0
    for _, k in ipairs(APF.KEYS) do
        local v = clean[k]
        if v ~= nil then
            if k == "uiScale" then
                local g = Glass()
                if not g or g.scale ~= v then
                    if E.SyncExternalGlassTheme then E:SyncExternalGlassTheme({ scale = v }) end
                    n = n + 1
                end
            elseif E:GetSetting(k) ~= v then
                E:SetSetting(k, v)
                n = n + 1
            end
        end
    end
    if E.Access and E.Access.Apply then pcall(E.Access.Apply, E.Access) end
    if E.RedrawTracker then pcall(E.RedrawTracker) end
    return n
end

---------------------------------------------------------------------------
-- Saved profiles: AetherGuideDB.accessProfiles = { list = { { name, values } }, back = values }
---------------------------------------------------------------------------
function APF:Data()
    local db = type(AetherGuideDB) == "table" and AetherGuideDB or nil
    if not db then self.mem = self.mem or { list = {} }; return self.mem end
    local d = db.accessProfiles
    if type(d) ~= "table" then d = { list = {} }; db.accessProfiles = d end
    if type(d.list) ~= "table" then d.list = {} end
    for i = #d.list, 1, -1 do
        local p = d.list[i]
        local name = type(p) == "table" and APF.CleanName(p.name)
        if not name or type(p.values) ~= "table" then table.remove(d.list, i) else p.name = name end
    end
    while #d.list > APF.MAX do table.remove(d.list, 1) end
    if d.back ~= nil and type(d.back) ~= "table" then d.back = nil end
    return d
end

-- A profile by name (yours first, then the built-in ones): { name, values, own }.
function APF:Find(name)
    local low = Trim(name):lower()
    if low == "" then return nil end
    for _, p in ipairs(self:Data().list) do
        if p.name:lower() == low then return { name = p.name, values = p.values, own = true } end
    end
    for _, b in ipairs(APF.BUILTIN) do
        if b.id == low or L[b.name]:lower() == low or b.name:lower() == low then return { name = L[b.name], values = b.values, id = b.id } end
    end
end

function APF:Use(name)
    local d = self:Data()
    if Trim(name):lower() == "back" then
        if not d.back then return nil, "back" end
        local back = d.back
        d.back = nil
        APF.Apply(back)
        d.active = nil
        return { name = L["what you had"] }
    end
    local p = self:Find(name)
    if not p then return nil, "name" end
    d.back = APF.Current()
    APF.Apply(p.values)
    d.active = p.name
    return p
end

function APF:Save(name)
    name = APF.CleanName(name)
    if not name then return nil, "name" end
    for _, b in ipairs(APF.BUILTIN) do
        if b.id == name:lower() or L[b.name]:lower() == name:lower() then return nil, "builtin" end
    end
    local d = self:Data()
    local p
    for _, o in ipairs(d.list) do if o.name:lower() == name:lower() then p = o end end
    if not p then
        if #d.list >= APF.MAX then return nil, "full" end
        p = { name = name }
        d.list[#d.list + 1] = p
    end
    p.values = APF.Current()
    d.active = p.name
    return p
end

function APF:Forget(name)
    local d = self:Data()
    local low = Trim(name):lower()
    for i, p in ipairs(d.list) do
        if p.name:lower() == low then
            table.remove(d.list, i)
            if d.active == p.name then d.active = nil end
            return true
        end
    end
    return false
end

-- What a profile changes, in words ("Text 140%, high contrast on, ...").
function APF.Describe(values)
    local parts = {}
    local v = values or {}
    if v.accessTextScale then parts[#parts + 1] = (L["text %d%%"]):format(math.floor(v.accessTextScale * 100 + 0.5)) end
    if v.uiScale then parts[#parts + 1] = (L["windows %d%%"]):format(math.floor(v.uiScale * 100 + 0.5)) end
    if v.accessHighContrast ~= nil then parts[#parts + 1] = v.accessHighContrast and L["high contrast"] or L["usual contrast"] end
    if v.accessShapes then parts[#parts + 1] = L["shapes on pins"] end
    if v.minimalMode then parts[#parts + 1] = L["only the step"]
    elseif v.trackerNoteLines then
        parts[#parts + 1] = ({ all = L["all lines"], two = L["two lines"], none = L["no extra lines"] })[v.trackerNoteLines] or ""
    end
    if v.trackerUpcoming then parts[#parts + 1] = (L["%d upcoming"]):format(v.trackerUpcoming) end
    if v.stepReadingLevel then parts[#parts + 1] = L[v.stepReadingLevel:gsub("^%l", string.upper)] end
    return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- A Knowledge Center page
---------------------------------------------------------------------------
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Head(text) return E:ThemeText("|cffffd966") .. text .. "|r" end
local function Dim(text) return "|cff99aabb" .. text .. "|r" end

E.ActivityPages = E.ActivityPages or {}
E.ActivityPages.seeprofiles = function(_, rows, open)
    Row(rows, L["‹ Knowledge Center"], function() open("knowledge") end)
    local d = APF:Data()
    Row(rows, Head(L["Easier to see: profiles"]), nil, L["Click one to switch to it. What you had is kept: Put back undoes it."])
    for _, b in ipairs(APF.BUILTIN) do
        local id = b.id
        Row(rows, "  " .. L[b.name] .. (d.active == L[b.name] and (" " .. Dim(L["(in use)"])) or "") .. "  " .. Dim(L[b.detail]),
            function() APF:Use(id); open("seeprofiles") end, APF.Describe(b.values))
    end
    for _, p in ipairs(d.list) do
        local name = p.name
        Row(rows, "  " .. name .. (d.active == name and (" " .. Dim(L["(in use)"])) or "") .. "  " .. Dim(L["yours"]),
            function() APF:Use(name); open("seeprofiles") end, APF.Describe(p.values))
    end
    if d.back then Row(rows, "  " .. L["Put back what you had"], function() APF:Use("back"); open("seeprofiles") end) end
    Row(rows, "  " .. Dim(L["Keep how it looks now: /ag see save <name>"]))
end

do
    local KC = E.KnowledgeCenter
    if KC and KC.TOOLS then
        table.insert(KC.TOOLS, math.max(1, #KC.TOOLS), { id = "seeprofiles", title = "Easier to see: profiles",
            detail = "Text size, contrast, window size and how much the tracker shows, switched in one go.",
            page = "seeprofiles", command = "/ag see profiles", words = "accessibility contrast scale density large text vision colour blind" })
    end
end

---------------------------------------------------------------------------
-- /ag see profile ... (added to Accessibility.lua's /ag see)
---------------------------------------------------------------------------
local WHY = {
    name = "No profile with that name. /ag see profiles lists them.",
    back = "There's nothing to put back.",
    builtin = "That name belongs to one that comes with AetherGuide. Pick another.",
    full = "You have the most profiles there can be. /ag see forget <name> deletes one.",
}

function APF:Command(word, more)
    local A = E.Access
    if A and A.ChartCommand and A:ChartCommand(word, more) then return true end
    if A and A.AlertCommand and A:AlertCommand(word, more) then return true end
    if word == "profiles" then
        local KC = E.KnowledgeCenter
        if KC and KC:OpenPage("seeprofiles") then return true end
        E:Print(L["Profiles (/ag see profile <name>):"])
        for _, b in ipairs(APF.BUILTIN) do AetherGuide.Out("  " .. L[b.name] .. " - " .. L[b.detail]) end
        for _, p in ipairs(self:Data().list) do AetherGuide.Out("  " .. p.name .. " - " .. APF.Describe(p.values)) end
        return true
    elseif word == "profile" then
        if Trim(more) == "" then return self:Command("profiles", "") end
        local p, why = self:Use(more)
        E:Print(p and (L["Now using: %s."]):format(p.name) or L[WHY[why] or WHY.name])
        return true
    elseif word == "save" then
        local p, why = self:Save(more)
        E:Print(p and (L["Saved as profile %s."]):format(p.name) or (why == "name" and L["Give it a name: /ag see save Evening"] or L[WHY[why]]))
        return true
    elseif word == "forget" then
        E:Print(self:Forget(more) and L["Profile deleted."] or L[WHY.name])
        return true
    end
    return false
end

do
    local c = E.slashCommands and E.slashCommands.see
    if c and not c.profilesWrapped then
        c.profilesWrapped = true
        local fn0 = c.fn
        c.fn = function(rest, ...)
            local word, more = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
            if APF:Command((word or ""):lower(), more or "") then return end
            local r = fn0(rest, ...)
            if (word or "") == "" then AetherGuide.Out(L["  Profiles for all of it at once: /ag see profiles."]) end
            return r
        end
        c.help = L["larger text, high contrast, colour-blind friendly pins, profiles (/ag see profiles), charts as tables and warning previews"]
    end
end
