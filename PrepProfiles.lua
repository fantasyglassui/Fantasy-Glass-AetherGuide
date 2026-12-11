-- AetherGuide/PrepProfiles.lua
-- 7.0 phase 04, character preparation profiles (7038): one checklist per
-- kind of outing, from what each part of the add-on already checks.
--   /ag character prep questing   the departure checklist (/ag depart)
--   /ag character prep dungeon [name]  the dungeon briefing's checks: level,
--                                 quests to take first, repairs, bags and
--                                 supplies, your role, wishlist drops
--   /ag character prep raid       the raid readiness checks (/ag ready) and
--                                 the resistances the raid walkthroughs ask for
--   /ag character prep risky      the escape kit and readiness (/ag escapeprep)
-- Your own profiles, kept per character (six, fifteen lines each):
--   /ag character prep new fishing
--   /ag character prep add fishing <item> [count]   checked in your bags
--   /ag character prep add fishing <text>           ticked by hand
--   /ag character prep tick fishing <n> | reset fishing | delete fishing
-- Advice only: nothing is bought or moved.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local PP = {}
E.PrepProfiles = PP

PP.MAX = 6
PP.MAX_LINES = 15
PP.BUILTIN = { "questing", "dungeon", "raid", "risky" }

local function P(v) return E.Plain(v) end
local function CH() return E.CharacterHub end

---------------------------------------------------------------------------
-- Your own profiles (pure on the list)
---------------------------------------------------------------------------
local function Store()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.prepProfiles) ~= "table" then AetherGuideCharDB.prepProfiles = {} end
    return AetherGuideCharDB.prepProfiles
end
PP.Store = Store

function PP.Find(list, name)
    name = tostring(name or ""):lower()
    for i, p in ipairs(list) do if tostring(p.name):lower() == name then return p, i end end
end

function PP.New(list, name)
    name = tostring(name or ""):gsub("|", ""):match("^%s*(.-)%s*$"):sub(1, 20):lower()
    if name == "" or name:find("%s") then return nil, "name" end
    for _, b in ipairs(PP.BUILTIN) do if b == name then return nil, "builtin" end end
    if PP.Find(list, name) then return nil, "exists" end
    if #list >= PP.MAX then return nil, "full" end
    local p = { name = name, lines = {} }
    list[#list + 1] = p
    return p
end

-- "<item link or id> [count]" or free text: a line, or nil. Pure.
function PP.ParseLine(text)
    text = tostring(text or ""):match("^%s*(.-)%s*$")
    if text == "" then return nil end
    local id = tonumber(text:match("item:(%d+)")) or tonumber(text:match("^(%d+)%s") or text:match("^(%d+)$"))
    if id then
        local n = tonumber(text:match("|r%s+(%d+)%s*$")) or tonumber(text:match("^%d+%s+(%d+)%s*$")) or 1
        return { id = id, n = math.max(1, math.min(1000, n)) }
    end
    return { text = text:gsub("|", ""):sub(1, 80) }
end

function PP.AddLine(p, line)
    if not line then return false, "line" end
    if #p.lines >= PP.MAX_LINES then return false, "full" end
    p.lines[#p.lines + 1] = line
    return true
end

-- A profile's lines as checklist items. count(id) gives how many you
-- carry. Pure given count.
function PP.CustomItems(p, count, name)
    local out = {}
    for i, l in ipairs(p.lines or {}) do
        if l.id then
            local have = count(l.id)
            local label = (name and name(l.id)) or ("#" .. l.id)
            out[#out + 1] = { ok = have >= (l.n or 1), text = (L["%s: %d of %d"]):format(label, have, l.n or 1), n = i }
        else
            out[#out + 1] = { ok = l.done and true or false, text = tostring(l.text), n = i, manual = true }
        end
    end
    return out
end

---------------------------------------------------------------------------
-- The built-in profiles
---------------------------------------------------------------------------
function PP:Questing()
    local DC = E.Departure
    if not DC then return { { text = L["The departure checklist isn't loaded."] } } end
    local out = {}
    for _, it in ipairs(DC:Items(true)) do out[#out + 1] = { ok = it.ok, text = it.text } end
    return out
end

function PP:Dungeon(want)
    local DD, DC = E.DungeonData, E.DungeonCompanion
    if not (DD and DC) then return { { text = L["The dungeon briefing needs the Dungeons and classes pack."] } } end
    pcall(DD.Extras, DD, true)
    local g = (want and want ~= "" and DD:GuideFor(want)) or DD:Current()
    if not g then
        local step = E:GetActiveStep()
        g = type(step) == "table" and step.dungeon and DD:GuideFor(step.dungeon) or nil
    end
    if not g then return { { text = L["Which dungeon? /ag character prep dungeon <name>."] } } end
    local ok, f = pcall(DC.BriefFacts, DC, g, true)
    if not ok or type(f) ~= "table" then return { { text = L["The briefing couldn't be read for this dungeon."] } } end
    local out = { { text = CH().Head(tostring(f.name or g.title)) } }
    if f.minLevel and f.level then
        out[#out + 1] = { ok = f.level >= f.minLevel, text = (L["Levels %d to %d; you're %d."]):format(f.minLevel, f.maxLevel or f.minLevel, f.level) }
    end
    if (f.take or 0) > 0 then
        out[#out + 1] = { ok = false, text = (L["Take %d quests for it first (/ag briefing)."]):format(f.take) }
    else
        out[#out + 1] = { ok = true, text = L["No quests left to take for it."] }
    end
    if f.role then out[#out + 1] = { text = (L["Your role: %s (/ag role)"]):format(f.role) } end
    if #(f.bring or {}) == 0 then
        out[#out + 1] = { ok = true, text = L["Repairs, bag space and supplies: fine."] }
    end
    for _, line in ipairs(f.bring or {}) do out[#out + 1] = { ok = false, text = line } end
    if (f.wishes or 0) > 0 then
        out[#out + 1] = { text = (L["%d drops on your wishlist here (/ag wishlist here)."]):format(f.wishes) }
    end
    return out
end

function PP:Raid()
    local out = {}
    local RR = E.RaidReady
    if RR and RR.Check then
        local ok, score, fixes = pcall(RR.Check, RR)
        if ok and score then
            out[#out + 1] = { ok = score >= 80, text = (L["Raid readiness %d/100 (/ag ready)."]):format(score) }
            for _, f in ipairs(fixes or {}) do out[#out + 1] = { ok = false, text = f } end
        end
    end
    local GP = E.GearPaths
    if GP and GP.ResistEncounters then
        local seen = {}
        for _, e in ipairs(GP.ResistEncounters(E:GetAllGuides() or {})) do
            if (e.lo or 0) >= 55 and not seen[e.school] then
                seen[e.school] = true
                local now = 0
                if UnitResistance then local _, t = UnitResistance("player", GP.SCHOOLS[e.school]); now = tonumber(P(t)) or 0 end
                out[#out + 1] = { text = (L["%s resistance %d: %s asks for it (/ag character resist)."]):format(GP.SCHOOL_LABEL[e.school], now,
                    e.boss and ("%s, %s"):format(e.boss, e.place) or e.place) }
            end
        end
    end
    if #out == 0 then out[1] = { text = L["The raid checks come with the Endgame pack."] } end
    return out
end

function PP:Risky()
    local HR = E.HardcoreReadiness
    if not HR then return { { text = L["The escape checklist isn't loaded."] } } end
    local out = {}
    local ok, score = pcall(HR.Check, HR)
    if ok and score then out[#out + 1] = { ok = score >= (HR.NEARLY or 60), text = (L["Readiness for the next stretch: %d/100 (/ag readiness)."]):format(score) } end
    local step = E:GetActiveStep()
    local ok2, items = pcall(HR.EscapeItems, HR, step, true)
    for _, it in ipairs(ok2 and items or {}) do out[#out + 1] = { ok = it.ok, text = it.text } end
    return out
end

local function Count(id)
    local n = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, false)) or (GetItemCount and GetItemCount(id)) or 0
    return tonumber(P(n)) or 0
end

function PP:Items(name, arg)
    if name == "questing" then return self:Questing() end
    if name == "dungeon" then return self:Dungeon(arg) end
    if name == "raid" then return self:Raid() end
    if name == "risky" then return self:Risky() end
    local p = PP.Find(Store(), name)
    if not p then return nil end
    return PP.CustomItems(p, Count, function(id) return E:ItemName(id) end), p
end

-- Items as list rows, with a summary first. Pure.
function PP.Rows(title, items)
    local rows, todo = {}, 0
    for _, it in ipairs(items) do if it.ok == false then todo = todo + 1 end end
    rows[#rows + 1] = { text = todo == 0 and (L["%s: all set."]):format(title) or (L["%s: %d to do."]):format(title, todo) }
    for _, it in ipairs(items) do
        local mark = it.ok == true and ("|cff66ff99" .. L["ok"] .. "|r") or it.ok == false and ("|cffffd966" .. L["to do"] .. "|r") or nil
        rows[#rows + 1] = { text = (mark and ("[" .. mark .. "] ") or "  ") .. it.text, n = it.n, manual = it.manual }
    end
    return rows, todo
end

local LABELS = { questing = L["Heading out"], dungeon = L["Dungeon"], raid = L["Raid"], risky = L["Risky stretch"] }

function PP:Show(name, arg)
    local items, p = self:Items(name, arg)
    if not items then return E:Print((L["No profile called %s. Profiles: %s."]):format(name, self:Names())) end
    local rows = PP.Rows(LABELS[name] or name, items)
    if p then
        for _, r in ipairs(rows) do
            if r.manual then
                local n = r.n
                r.onClick = function() local l = p.lines[n]; if l then l.done = not l.done or nil end; PP:Show(name) end
                r.tooltip = L["Click to tick or untick."]
            end
        end
    end
    CH().Show("PrepProfile", L["Preparation"], rows)
end

function PP:Names()
    local names = {}
    for _, b in ipairs(PP.BUILTIN) do names[#names + 1] = b end
    for _, p in ipairs(Store()) do names[#names + 1] = p.name end
    return table.concat(names, ", ")
end

local WHY = {
    name = L["Give the profile a one-word name: /ag character prep new fishing."],
    builtin = L["That name is one of the built-in profiles."],
    exists = L["There's a profile with that name already."],
    full = L["That's as many as there can be: delete one first."],
    line = L["Add an item (shift-click it, with a count) or a line of text."],
}

function PP:Command(arg)
    local C = CH()
    local word, rest = C.Split(arg)
    local list = Store()
    if word == "" then
        local lines = { L["Preparation profiles: one checklist per kind of outing."] }
        for _, b in ipairs(PP.BUILTIN) do lines[#lines + 1] = ("  %s: %s"):format(b, LABELS[b]) end
        for _, p in ipairs(list) do lines[#lines + 1] = ("  %s: %s"):format(p.name, (L["%d lines of your own"]):format(#p.lines)) end
        lines[#lines + 1] = L["/ag character prep <profile>, or new, add, tick, reset, delete for your own."]
        return C.Show("PrepProfile", L["Preparation"], lines)
    end
    if word == "new" then
        local p, why = PP.New(list, rest)
        if not p then return E:Print(WHY[why]) end
        return E:Print((L["New profile: %s. Add lines with /ag character prep add %s <item or text>."]):format(p.name, p.name))
    end
    if word == "add" or word == "tick" or word == "reset" or word == "delete" then
        local name, more = C.Split(rest)
        local p, idx = PP.Find(list, name)
        if not p then return E:Print((L["No profile called %s. Profiles: %s."]):format(name, self:Names())) end
        if word == "add" then
            local ok, why = PP.AddLine(p, PP.ParseLine(more))
            if not ok then return E:Print(WHY[why]) end
            return E:Print((L["Added to %s."]):format(p.name))
        elseif word == "tick" then
            local l = p.lines[tonumber(more) or 0]
            if not l then return E:Print(L["Which line? Give its number."]) end
            l.done = not l.done or nil
        elseif word == "reset" then
            for _, l in ipairs(p.lines) do l.done = nil end
        elseif word == "delete" then
            table.remove(list, idx)
            return E:Print((L["Profile %s deleted."]):format(p.name))
        end
        return self:Show(p.name)
    end
    self:Show(word, rest)
end

local function OnHub()
    local C = CH()
    if not C then return end
    C:Add("prep", function(arg) PP:Command(arg) end,
        L["checklists for questing, a dungeon, a raid, a risky stretch or your own (/ag character prep <profile>)"], L["Preparation"])
end
OnHub()
