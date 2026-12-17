-- AetherGuide/DataIntelView.lua
-- 8.0 phase 24: the reference data screens under /ag studio data, how sure
-- a step's spot is (8235), and learning where NPCs stand (off by default).
--
--   /ag studio data                    overview, with buttons for the rest
--   /ag studio data conflicts [kind]   8232 where sources or guides disagree
--   /ag studio data missing [kind]     8234 what needs looking into
--   /ag studio data coverage           8240 how complete the data is
--   /ag studio data compare <kind> <id> [end]   8236 every spot, grouped
--   /ag studio data used <kind> <id>   8239 guides and steps that use it
--   /ag studio data links <kind> <id>  8231 what it's linked to
--   /ag studio data history            8237 changes between versions
--   /ag studio data export             8238 corrections to paste for us
--   /ag studio data note <kind> <id> <text>   add your own correction
--   /ag studio data profile [id||auto] 8233 which game version's data to use
--   /ag studio data verify             9011 the quest facts against the Forever data
--   /ag studio data sources            9015 where each dataset comes from; quarantine
--   /ag studio data clear              delete what you saw, notes, history
-- Kinds: quest, npc, item, object, place, zone, recipe.
--
-- How sure a step's spot is: a pickup or hand-in step whose sources don't
-- agree shows "~" before the distance, and a line under the step says
-- "This spot: Estimated" (setting "Say how sure a step's spot is", on).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local DS, DI, Leg = E.DataSources, E.DataIntel, E.DataLayer
if not (DS and DI and Leg) then return end
local DV = {}
E.DataIntelView = DV

local function Plain(v) return E.Plain(v) end
local function Say(text) if E.Print then E:Print(text) else AetherGuide.Out("AetherGuide: " .. tostring(text)) end end
local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function Color(code, text) return (E.ThemeText and E:ThemeText("|cff" .. code) or ("|cff" .. code)) .. text .. "|r" end

E:RegisterSetting({
    key = "learnNpcPlaces", section = "other", default = false,
    label = "Learn where NPCs stand",
    tooltip = "When you talk to an NPC, keep where it stood and which quests it gave or took, on this computer only (at most 400 spots). The guide's data screens compare it with the data, and you can send the differences to us.",
})
E:RegisterSetting({
    key = "dataConfidenceHints", section = "display", default = true,
    label = "Say how sure a step's spot is",
    tooltip = "When the sources don't agree on where a quest is taken or handed in, show ~ before the distance and say so under the step.",
})

DV.KIND = { quest = "Quest", npc = "NPC", item = "Item", object = "Object", place = "Place", zone = "Zone",
            recipe = "Recipe", spell = "Spell" }
DV.SOURCE = { routes = "Guides", questnames = "Quest list", npcdata = "NPC data", pointref = "Reviewed spots",
              rewards = "Reward list", dungeons = "Dungeons pack", professions = "Professions pack",
              verification = "Your quest checks", game = "The game", seen = "What you saw" }
DV.FIELD = { place = "Spot", endPlace = "Hand-in spot", name = "Name", level = "Level", minLevel = "Level needed",
             giver = "Quest giver", turnIn = "Hand-in NPC", quality = "Quality", side = "Side" }

function DV.KindWord(kind) return L[DV.KIND[kind] or tostring(kind)] end
function DV.SourceWord(sid)
    local s = tostring(sid)
    local base, guide = s:match("^(%a+): (.+)$")
    if base and DV.SOURCE[base] then return L[DV.SOURCE[base]] .. " (" .. guide .. ")" end
    return DV.SOURCE[s] and L[DV.SOURCE[s]] or s
end
function DV.FieldWord(field, kind)
    if field == "place" and kind == "quest" then return L["Pickup spot"] end
    return DV.FIELD[field] and L[DV.FIELD[field]] or tostring(field)
end

-- A coloured bar for a share 0..1 (a texture in the text), and the percent.
function DV.Bar(frac, width)
    frac = math.max(0, math.min(1, tonumber(frac) or 0))
    width = width or 80
    local on = math.floor(frac * width + 0.5)
    local parts = {}
    if on > 0 then parts[#parts + 1] = ("|TInterface\\Buttons\\WHITE8X8:8:%d:0:0:8:8:0:8:0:8:90:200:120|t"):format(on) end
    if width - on > 0 then parts[#parts + 1] = ("|TInterface\\Buttons\\WHITE8X8:8:%d:0:0:8:8:0:8:0:8:70:70:80|t"):format(width - on) end
    return table.concat(parts) .. (" %d%%"):format(math.floor(frac * 100 + 0.5))
end

local function Share(n, total) return total > 0 and n / total or 0 end

---------------------------------------------------------------------------
-- 8235: how sure a step's spot is
---------------------------------------------------------------------------
DV.markCache = setmetatable({}, { __mode = "k" })

-- "verified", "estimated", "unverified" or nil for a pickup or hand-in step
-- (nil: no answer yet, or not a step with a spot to judge). Kept per step
-- until the merged records change.
function DV.StepLevel(step)
    if type(step) ~= "table" or not step.questId or not Leg.STEP_PLACE[step.action] then return nil end
    if not (step.x and step.y) then return nil end      -- no spot of its own to judge
    local hit = DV.markCache[step]
    if hit and hit.gen == Leg.generation then return hit.level end
    if not DS:Index(false) then return nil end
    local c = E:StepConfidence(step)
    local level = c and E:ConfidenceLevel(c) or nil
    DV.markCache[step] = { gen = Leg.generation, level = level }
    return level
end

function DV.HintsOn() return not E.GetSetting or E:GetSetting("dataConfidenceHints") ~= false end

-- The tracker's distance box (UI.lua): "~120 yds" when the spot isn't sure.
function E:DistanceMark(key, text)
    if not DV.HintsOn() or type(text) ~= "string" or text == "" then return key, text end
    if not (type(key) == "number" or (type(key) == "string" and key:match("^m%d+$"))) then return key, text end
    local level = DV.StepLevel(self:GetActiveStep())
    if level and level ~= "verified" then return tostring(key) .. "~", "~" .. text end
    return key, text
end

function DV.NoteLine(step)
    -- With "step confidence" on (StepExperience.lua) every step says it already.
    if not DV.HintsOn() or (E.GetSetting and E:GetSetting("stepConfidence") == true) then return nil end
    local level = DV.StepLevel(step)
    if not level or level == "verified" then return nil end
    local r = E:Entity("quest", step.questId)
    local field = Leg.STEP_PLACE[step.action]
    local word = E:ConfidenceLabel(field and r and r.fieldConfidence[field] or 0)
    local why
    if r and r.conflicts[field] then why = L["the sources don't agree on it, so look around if nobody is there."]
    else why = L["no source confirms it yet."] end
    return Color("bbbbbb", (L["This spot: %s; %s"]):format(word, why))
end
if E.RegisterNoteLine then E:RegisterNoteLine("dataConfidence", function(step) return DV.NoteLine(step) end, 21) end

---------------------------------------------------------------------------
-- What you saw: where NPCs stood when you talked to them (off by default)
---------------------------------------------------------------------------
function DV.PlayerSpot()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
    local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
    map = ok and Plain(map)
    if type(map) ~= "number" then return nil end
    local ok2, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")
    if not (ok2 and type(pos) == "table") then return nil end
    local x, y
    if pos.GetXY then x, y = pos:GetXY() else x, y = pos.x, pos.y end
    x, y = Plain(x), Plain(y)
    if type(x) ~= "number" or type(y) ~= "number" or (x == 0 and y == 0) then return nil end
    return map, x * 100, y * 100
end

-- The NPC you're talking to: its id and name, or nil (players, objects).
function DV.TalkingTo()
    if not UnitGUID then return nil end
    local ok, guid = pcall(UnitGUID, "npc")
    guid = ok and Plain(guid)
    if type(guid) ~= "string" then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
    if kind ~= "Creature" then return nil end
    local name
    if UnitName then
        local ok2, n = pcall(UnitName, "npc")
        name = ok2 and Plain(n) or nil
    end
    return tonumber(id), type(name) == "string" and name or nil
end

function DV.Saw(event)
    if not DS.SightingsOn() then return end
    if InCombatLockdown and InCombatLockdown() then return end
    local npc, name = DV.TalkingTo()
    if not npc then return end
    local m, x, y = DV.PlayerSpot()
    if not m then return end
    DS:AddSighting("npc:" .. npc, { m = m, x = x, y = y, npc = npc, name = name })
    if (event == "QUEST_DETAIL" or event == "QUEST_COMPLETE") and GetQuestID then
        local ok, q = pcall(GetQuestID)
        q = ok and tonumber(Plain(q))
        if q and q > 0 then
            DS:AddSighting((event == "QUEST_DETAIL" and "qs:" or "qe:") .. q, { m = m, x = x, y = y, npc = npc, name = name })
        end
    end
end

if E.OnGameEvent then
    for _, ev in ipairs({ "GOSSIP_SHOW", "QUEST_DETAIL", "QUEST_GREETING", "QUEST_PROGRESS", "QUEST_COMPLETE",
                          "MERCHANT_SHOW", "TRAINER_SHOW", "TAXIMAP_OPENED" }) do
        pcall(E.OnGameEvent, E, ev, "DataSightings", function(event) DV.Saw(event) end)
    end
    -- Each session, once the guides are read: compare the shipped data with
    -- the last version kept (DataIntel.lua).
    pcall(E.OnGameEvent, E, "PLAYER_ENTERING_WORLD", "DataHistory", function() DI:ScheduleHistory() end)
end

---------------------------------------------------------------------------
-- Screens
---------------------------------------------------------------------------
local function Studio() return E.StudioPro end

function DV.Show(name, title, lines, buttons)
    local SP = Studio()
    if SP and SP.Show then return SP.Show(name, title, { lines }, buttons) end
    for _, l in ipairs(lines) do AetherGuide.Out(l) end
end

function DV.Head(kind, id, name)
    return Color("ffd966", ("%s %s"):format(DV.KindWord(kind), tostring(name or id))) ..
        (name and tostring(name) ~= tostring(id) and Color("999999", (" (%s)"):format(tostring(id))) or "")
end

function DV.OverviewLines()
    local ix = DS:Fresh(true)
    local prof = E:DataProfile()
    local lines = {
        (L["Data for: %s"]):format(prof.label or prof.id) .. (prof.interface and (" (" .. prof.interface .. ")") or ""),
        (L["Guides read: %d guides, %d steps."]):format(ix.guides, ix.steps),
    }
    local names = {}
    for _, sid in ipairs(E:EntitySources()) do names[#names + 1] = DV.SourceWord(sid) end
    lines[#lines + 1] = (L["Sources: %s."]):format(table.concat(names, ", "))
    if not DS.NpcData(false) then lines[#lines + 1] = Color("999999", L["The NPC data isn't loaded yet; the screens load it when you open them out of combat."]) end
    local _, conflicts = E:EntityConflicts({ limit = 0 })
    local _, missing = E:MissingEntities({ limit = 0 })
    lines[#lines + 1] = " "
    lines[#lines + 1] = (L["Disagreements: %d"]):format(conflicts)
    lines[#lines + 1] = (L["Needs looking into: %d"]):format(missing)
    local cov = E:EntityCoverage()
    for _, k in ipairs(cov.kinds) do
        if k.total > 0 then
            lines[#lines + 1] = ("%s: %s"):format(DV.KindWord(k.kind), DV.Bar(Share(k.verified, k.total), 60)) ..
                Color("999999", (L[" %d of %d sure"]):format(k.verified, k.total))
        end
    end
    local seen = DS.Sightings(false)
    local n = 0
    for _ in pairs(seen or {}) do n = n + 1 end
    lines[#lines + 1] = " "
    lines[#lines + 1] = DS.SightingsOn() and (L["Learning where NPCs stand: on (%d spots kept)."]):format(n)
        or (L["Learning where NPCs stand: off (%d spots kept). Turn it on in the settings to check the data as you play."]):format(n)
    return lines
end

function DV:ShowOverview()
    DS.NpcData(true)
    DV.Show("AetherGuideDataOverview", L["Reference data"], DV.OverviewLines(), {
        { L["Disagreements"], function() DV:ShowConflicts() end },
        { L["Missing"], function() DV:ShowMissing() end },
        { L["Coverage"], function() DV:ShowCoverage() end },
        { L["History"], function() DV:ShowHistory() end },
        { L["Sources"], function() DV:ShowSources() end },
        { L["Corrections"], function() DV:Export() end },
    })
end

function DV.ConflictLines(list, total)
    local lines = { (L["%d disagreements, most used first."]):format(total), " " }
    for _, c in ipairs(list) do
        lines[#lines + 1] = DV.Head(c.kind, c.id, c.name) .. Color("999999", (L[", %d steps, %s"]):format(c.uses,
            c.confidence and E:ConfidenceLabel(c.confidence) or L["Unverified"]))
        for _, f in ipairs(c.fields) do
            local vals = {}
            for _, v in ipairs(f.values) do vals[#vals + 1] = DV.SourceWord(v.source) .. " " .. tostring(v.value) end
            lines[#lines + 1] = "   " .. DV.FieldWord(f.field, c.kind) .. ": " .. table.concat(vals, "; ")
        end
    end
    if total == 0 then lines[#lines + 1] = L["No disagreements: every source says the same."] end
    return lines
end

function DV:ShowConflicts(kind)
    DS.NpcData(true)
    local list, total = E:EntityConflicts({ kind = kind })
    DV.Show("AetherGuideDataConflicts", L["Where the data disagrees"], DV.ConflictLines(list, total), {
        { L["Guides affected"], function()
            local ents = {}
            for i = 1, math.min(#list, 40) do ents[#ents + 1] = { kind = list[i].kind, id = list[i].id } end
            DV:ShowAffected(ents, L["Guides with disagreements"])
        end },
    })
end

function DV.MissingLines(list, total)
    local lines = { (L["%d things the guides use need looking into, most used first."]):format(total), " " }
    for _, m in ipairs(list) do
        local why = {}
        for _, w in ipairs(m.why) do why[#why + 1] = L[DI.WHY[w] or w] end
        lines[#lines + 1] = DV.Head(m.kind, m.id, m.name) .. Color("999999", (L[", %d steps"]):format(m.uses))
        lines[#lines + 1] = "   " .. table.concat(why, ", ")
    end
    if total == 0 then lines[#lines + 1] = L["Nothing missing: every quest, object and place has what it needs."] end
    return lines
end

function DV:ShowMissing(kind)
    DS.NpcData(true)
    local list, total = E:MissingEntities({ kind = kind })
    DV.Show("AetherGuideDataMissing", L["What needs looking into"], DV.MissingLines(list, total))
end

-- The coverage as tables (9266): the same numbers as the bars, by kind,
-- by zone and by profession. Pure. Returns { { title, columns, rows } }.
function DV.CoverageTables(cov)
    local A = E.Access
    local P = A and A.Percent or function(a, b) return b > 0 and ("%d%%"):format(math.floor(a / b * 100 + 0.5)) or "0%" end
    local kinds = {}
    for _, k in ipairs(cov.kinds or {}) do
        if k.total > 0 then
            kinds[#kinds + 1] = { DV.KindWord(k.kind), tostring(k.total), k.kind ~= "place" and P(k.named, k.total) or "-",
                P(k.placed, k.total), P(k.verified, k.total) }
        end
    end
    local zones = {}
    for _, z in ipairs(cov.zones or {}) do
        zones[#zones + 1] = { tostring(z.name), tostring(z.quests), P(z.placed, z.quests), P(z.verified, z.quests) }
    end
    local profs = {}
    for _, p in ipairs(cov.professions or {}) do
        profs[#profs + 1] = { tostring(p.name), tostring(p.recipes), P(p.withReagents, p.recipes), P(p.sourced, p.recipes) }
    end
    local out = { { title = L["By kind"], rows = kinds, columns = { { label = L["Kind"] }, { label = L["Total"], right = true },
        { label = L["named"], right = true }, { label = L["placed"], right = true }, { label = L["sure"], right = true } } } }
    if #zones > 0 then
        out[#out + 1] = { title = L["Quests by zone (placed, sure)"], rows = zones, columns = { { label = L["Zone"] },
            { label = L["Quests"], right = true }, { label = L["placed"], right = true }, { label = L["sure"], right = true } } }
    end
    if #profs > 0 then
        out[#out + 1] = { title = L["Recipes by profession (materials known, where to get them)"], rows = profs, columns = {
            { label = L["Profession"] }, { label = L["Recipes"], right = true }, { label = L["materials"], right = true },
            { label = L["sources"], right = true } } }
    end
    return out
end

function DV.CoverageLines(cov)
    local A = E.Access
    if A and A.ChartText and A:ChartText() then
        local lines = {}
        for i, t in ipairs(DV.CoverageTables(cov)) do
            if i > 1 then lines[#lines + 1] = " " end
            lines[#lines + 1] = Color("ffd966", t.title)
            for _, l in ipairs(A.TableLines(t.columns, t.rows)) do lines[#lines + 1] = l end
        end
        return lines
    end
    local lines = { Color("ffd966", L["By kind"]) }
    for _, k in ipairs(cov.kinds) do
        if k.total > 0 then
            lines[#lines + 1] = ("%s (%d)"):format(DV.KindWord(k.kind), k.total)
            lines[#lines + 1] = "   " .. (k.kind ~= "place" and (L["named"] .. " " .. DV.Bar(Share(k.named, k.total), 50) .. "   ") or "") ..
                L["placed"] .. " " .. DV.Bar(Share(k.placed, k.total), 50) .. "   " ..
                L["sure"] .. " " .. DV.Bar(Share(k.verified, k.total), 50)
        end
    end
    lines[#lines + 1] = " "
    lines[#lines + 1] = Color("ffd966", L["Quests by zone (placed, sure)"])
    for _, z in ipairs(cov.zones) do
        lines[#lines + 1] = ("%s (%d)  "):format(tostring(z.name), z.quests) .. DV.Bar(Share(z.placed, z.quests), 50) ..
            "  " .. DV.Bar(Share(z.verified, z.quests), 50)
    end
    if #cov.professions > 0 then
        lines[#lines + 1] = " "
        lines[#lines + 1] = Color("ffd966", L["Recipes by profession (materials known, where to get them)"])
        for _, p in ipairs(cov.professions) do
            lines[#lines + 1] = ("%s (%d)  "):format(p.name, p.recipes) .. DV.Bar(Share(p.withReagents, p.recipes), 50) ..
                "  " .. DV.Bar(Share(p.sourced, p.recipes), 50)
        end
    end
    return lines
end

function DV:ShowCoverage()
    DS.NpcData(true)
    DV.Show("AetherGuideDataCoverage", L["How complete the data is"], DV.CoverageLines(E:EntityCoverage()))
end

function DV.CompareLines(res)
    local lines = { DV.Head(res.kind, res.id, E:EntityName(res.kind, res.id)) ..
        (res.which == "end" and Color("999999", " " .. L["(hand-in)"]) or "") }
    if not res.best then
        lines[#lines + 1] = L["No source gives a spot for it."]
        return lines
    end
    lines[#lines + 1] = (L["Best spot: %s, %s."]):format(DI.SpotText(res.best.map, res.best.x, res.best.y), res.best.label)
    if res.flagged then lines[#lines + 1] = Color("ff7777", L["The sources give different spots."]) end
    lines[#lines + 1] = " "
    for i, g in ipairs(res.groups) do
        local who = {}
        for _, s in ipairs(g.sources) do who[#who + 1] = DV.SourceWord(s) end
        lines[#lines + 1] = ("%d. %s  %s"):format(i, DI.SpotText(g.map, g.x, g.y), table.concat(who, ", ")) ..
            (g.onlySpawns and Color("999999", " " .. L["(one of its spawns)"]) or "")
    end
    return lines
end

function DV.UsedLines(kind, id, used, total)
    local lines = { DV.Head(kind, id, E:EntityName(kind, id)), (L["Used by %d steps in %d guides."]):format(total, #used), " " }
    for _, u in ipairs(used) do
        local steps = {}
        for i = 1, math.min(#u.steps, 12) do steps[#steps + 1] = tostring(u.steps[i]) end
        if #u.steps > 12 then steps[#steps + 1] = "..." end
        lines[#lines + 1] = tostring(u.title or u.guide) .. (u.own and Color("999999", " " .. L["(yours)"]) or "")
        lines[#lines + 1] = "   " .. L["steps"] .. " " .. table.concat(steps, ", ")
    end
    return lines
end

function DV:ShowAffected(ents, title)
    local list = E:AffectedGuides(ents)
    local lines = { (L["%d guides use these."]):format(#list), " " }
    for _, a in ipairs(list) do
        lines[#lines + 1] = tostring(a.title or a.guide) .. Color("999999", (L[", %d steps"]):format(#a.steps))
        lines[#lines + 1] = "   " .. table.concat(a.because, ", ", 1, math.min(#a.because, 6)) .. (#a.because > 6 and ", ..." or "")
    end
    DV.Show("AetherGuideDataAffected", title or L["Guides affected"], lines)
end

DV.REL = { giver = "Quest giver", turnIn = "Hand-in NPC", item = "Item it uses", object = "Object", zone = "Zone",
           after = "Comes after", reward = "Reward", gives = "Gives", takes = "Takes", drops = "Drops",
           droppedBy = "Dropped by", usedBy = "Used by", rewardOf = "Reward from", sells = "Sells", soldBy = "Sold by",
           teaches = "Teaches", taughtBy = "Taught by", makes = "Makes", madeBy = "Made by", quest = "Quest", ["in"] = "In" }

function DV.LinkLines(kind, id)
    local lines = { DV.Head(kind, id, E:EntityName(kind, id)) }
    local r = E:Entity(kind, id)
    if r then lines[#lines + 1] = (L["How sure: %s"]):format(E:ConfidenceLabel(r.confidence)) end
    lines[#lines + 1] = " "
    local links = E:EntityLinks(kind, id)
    for _, l in ipairs(links) do
        lines[#lines + 1] = L[DV.REL[l.rel] or l.rel] .. ": " .. DV.KindWord(l.kind) .. " " .. E:EntityName(l.kind, l.id) ..
            Color("999999", " (" .. tostring(l.id) .. ")")
    end
    if #links == 0 then lines[#lines + 1] = L["Nothing linked to it in the data."] end
    return lines
end

function DV.HistoryLines(h)
    local lines = { Color("ffd966", L["Versions"]) }
    for i = #h.versions, 1, -1 do
        local v = h.versions[i]
        lines[#lines + 1] = (L["%s: %d records, %d changed"]):format(tostring(v.label), v.count or 0, v.changed or 0) ..
            Color("999999", " " .. (date and date("%Y-%m-%d", v.at or 0) or ""))
    end
    if #h.versions == 0 then lines[#lines + 1] = L["Nothing kept yet: the first version is kept after you log in."] end
    lines[#lines + 1] = " "
    lines[#lines + 1] = Color("ffd966", L["Latest changes"])
    local WHAT = { name = L["name or level"], place = L["spot"], both = L["name and spot"] }
    for i = #h.changes, math.max(1, #h.changes - 60), -1 do
        local c = h.changes[i]
        lines[#lines + 1] = ("%s %s: %s (%s > %s)"):format(DV.KindWord(c.kind), E:EntityName(c.kind, c.id), WHAT[c.what] or tostring(c.what),
            tostring(c.from), tostring(c.to)) .. Color("999999", " " .. tostring(c.now or ""))
    end
    if #h.changes == 0 then lines[#lines + 1] = L["No changes between the versions kept."] end
    return lines
end

function DV:ShowHistory()
    local h = E:DataHistory()
    DV.Show("AetherGuideDataHistory", L["How the data changed"], DV.HistoryLines(h), {
        { L["Guides affected"], function()
            local last = h.versions[#h.versions]
            local ents = {}
            for _, c in ipairs(h.changes) do
                if last and c.to == last.label and #ents < 60 then ents[#ents + 1] = { kind = c.kind, id = c.id } end
            end
            DV:ShowAffected(ents, L["Guides the last changes touch"])
        end },
        { L["Check now"], function()
            local entry, changes = DI:RecordHistory(true)
            Say((L["data checked: %d records, %d changed since the last check."]):format(entry and entry.count or 0, changes and #changes or 0))
            DV:ShowHistory()
        end },
    })
end

function DV:Export()
    DS.NpcData(true)
    local text, n = E:CorrectionText()
    if n == 0 then
        Say(L["no corrections yet. Turn on \"Learn where NPCs stand\", report a wrong place with the step's report button, or add a note: /ag studio data note quest 123 your words."])
    end
    if E.OpenCopyText then E.OpenCopyText(L["Data corrections to paste for us"], text) else AetherGuide.Out(text) end
    return text
end

-- 9011: the quest facts checked against the Forever quest list, NPC data
-- and maps; the log can be copied.
DV.WHY = { unknownQuest = "Quest not in the Forever quest list or NPC data",
    unknownLinkedQuest = "Linked quest not in the Forever quest list or NPC data",
    unknownNpc = "NPC not in the Forever NPC data", unknownMap = "Not a Forever map", badSpot = "Spot off the map",
    unknownItem = "Objective item not described", unknownObject = "Objective object not described",
    noName = "No name", badStanding = "Standing outside 1-8", badShape = "Record of the wrong shape" }

function DV.VerifyLines(res)
    local lines = { (L["Quest facts: %d records, %s."]):format(res.total,
        res.countsOK and L["the same counts as shipped"] or L["the counts differ from what shipped"]) }
    for _, tbl in ipairs(DI.REFERENCE_TABLES) do
        local n, want = res.counts[tbl] or 0, DI.REFERENCE_COUNTS[tbl]
        lines[#lines + 1] = ("   %s: %d"):format(tbl, n) .. (want ~= n and Color("ff7777", (L[" (shipped %d)"]):format(want or 0)) or "")
    end
    lines[#lines + 1] = " "
    lines[#lines + 1] = (L["Not supported by the other Forever data: %d records (%d problems)."]):format(res.records, res.unsupportedCount)
    local whys = {}
    for why in pairs(res.byWhy) do whys[#whys + 1] = why end
    table.sort(whys)
    for _, why in ipairs(whys) do lines[#lines + 1] = ("   %s: %d"):format(L[DV.WHY[why] or why], res.byWhy[why]) end
    if res.unsupportedCount == 0 then lines[#lines + 1] = L["Every record matches the Forever data."] end
    if not (res.checked and res.checked.npc) then lines[#lines + 1] = Color("999999", L["The NPC data isn't loaded, so NPCs weren't checked."]) end
    return lines
end

function DV:ShowVerify()
    if InCombatLockdown and InCombatLockdown() then return Say(L["leave combat first."]) end
    local res = E:VerifyReferenceData()
    DV.Show("AetherGuideDataVerify", L["Reference data check"], DV.VerifyLines(res), {
        { L["Copy the log"], function()
            local text = DI.AuditText(res)
            if E.OpenCopyText then E.OpenCopyText(L["Reference data check"], text) else AetherGuide.Out(text) end
        end },
    })
    return res
end

-- 9015: where each dataset comes from, and what's quarantined.
DV.QUARANTINE = { noDataset = "names no dataset", unknownDataset = "its dataset isn't registered",
    noSource = "no source given", noVersion = "no version given", noScope = "no scope given",
    noLicence = "no licence given", otherBuild = "for another game version" }

function DV.SourcesLines()
    local rows, quarantined = E:DataProvenance()
    local lines = {}
    for _, r in ipairs(rows) do
        lines[#lines + 1] = Color("ffd966", tostring(r.source or r.id)) ..
            (r.quarantined and Color("ff7777", " " .. L["(quarantined)"]) or "")
        lines[#lines + 1] = "   " .. (L["Version: %s"]):format(tostring(r.version or "?"))
        lines[#lines + 1] = "   " .. (L["Covers: %s"]):format(tostring(r.scope or "?"))
        lines[#lines + 1] = "   " .. (L["Licence: %s"]):format(tostring(r.licence or "?"))
        local used = {}
        for _, sid in ipairs(r.sources) do used[#used + 1] = DV.SourceWord(sid) end
        if #used > 0 then lines[#lines + 1] = "   " .. (L["Used by: %s"]):format(table.concat(used, ", ")) end
    end
    lines[#lines + 1] = " "
    if #quarantined == 0 then
        lines[#lines + 1] = L["Nothing quarantined: every dataset says where it comes from and fits this game version."]
    else
        lines[#lines + 1] = (L["Quarantined (left out of every record): %d"]):format(#quarantined)
        for _, q in ipairs(quarantined) do
            lines[#lines + 1] = "   " .. DV.SourceWord(q.source) .. ": " .. L[DV.QUARANTINE[q.reason] or tostring(q.reason)]
        end
    end
    return lines
end

function DV:ShowSources()
    DV.Show("AetherGuideDataSources", L["Where the data comes from"], DV.SourcesLines())
end

---------------------------------------------------------------------------
-- /ag studio data
---------------------------------------------------------------------------
DV.HELP = {
    L["/ag studio data: the reference data guides use, where it disagrees, what's missing and how complete it is"],
    L["/ag studio data compare||used||links <kind> <id>: one quest, NPC, item, object or place"],
    L["/ag studio data history||export||note <kind> <id> <text>||profile||clear"],
    L["/ag studio data verify||sources: check the quest facts against the Forever data; where each dataset comes from"],
}

local KINDS = { quest = true, npc = true, item = true, object = true, place = true, zone = true, recipe = true, spell = true }

-- "quest 12" -> "quest", 12 (place ids stay text).
function DV.ParseEntity(text)
    local kind, id, rest = Trim(text):match("^(%a+)%s+(%S+)%s*(.-)$")
    kind = kind and kind:lower()
    if not (kind and KINDS[kind]) then return nil end
    return kind, tonumber(id) or id, rest
end

function DV:Command(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    if word == "" then return DV:ShowOverview() end
    if word == "conflicts" or word == "disagreements" then return DV:ShowConflicts(KINDS[arg] and arg or nil) end
    if word == "missing" or word == "queue" then return DV:ShowMissing(KINDS[arg] and arg or nil) end
    if word == "coverage" then return DV:ShowCoverage() end
    if word == "history" then return DV:ShowHistory() end
    if word == "verify" or word == "check" then return DV:ShowVerify() end
    if word == "sources" or word == "provenance" then return DV:ShowSources() end
    if word == "export" or word == "corrections" then return DV:Export() end
    if word == "clear" then
        if type(AetherGuideDB) == "table" then
            AetherGuideDB.dataSightings, AetherGuideDB.dataCorrections, AetherGuideDB.dataHistory = nil, nil, nil
        end
        E:ForgetEntities()
        return Say(L["what you saw, your data notes and the data history are deleted."])
    end
    if word == "profile" then
        local id = Trim(arg):lower()
        if id == "" then
            local p = E:DataProfile()
            local all = {}
            for _, d in ipairs(DS.PROFILES) do all[#all + 1] = d.id end
            return Say((L["data for %s (%s). Others: %s; auto goes back to this game's own."]):format(tostring(p.label), p.id, table.concat(all, ", ")))
        end
        if E:SetDataProfile(id ~= "auto" and id or nil) then return Say((L["data for %s."]):format(tostring(E:DataProfile().label))) end
        return Say(L["no data profile with that name."])
    end
    local kind, id, extra = DV.ParseEntity(arg)
    if word == "compare" or word == "used" or word == "links" or word == "note" then
        if not kind then return Say(L["say what: quest 123, npc 456, item 789, object 12, place <id> or zone 1429."]) end
        DS.NpcData(true)
        if word == "compare" then
            return DV.Show("AetherGuideDataCompare", L["Spots compared"], DV.CompareLines(E:ComparePositions(kind, id, extra == "end" and "end" or nil)))
        elseif word == "used" then
            local used, total = E:GuidesUsing(kind, id)
            return DV.Show("AetherGuideDataUsed", L["Guides that use it"], DV.UsedLines(kind, id, used, total))
        elseif word == "links" then
            return DV.Show("AetherGuideDataLinks", L["What it's linked to"], DV.LinkLines(kind, id))
        end
        local c = DI:AddCorrection(kind, id, extra)
        if not c then return Say(L["add a few words: /ag studio data note quest 123 the giver stands by the well."]) end
        return Say(L["note kept. /ag studio data export gives everything to paste for us."])
    end
    Say(L["reference data tools:"])
    for _, line in ipairs(DV.HELP) do AetherGuide.Out("  " .. line) end
end

-- Under /ag studio (StudioPublish.lua): "data" comes here, the rest goes on.
do
    local SP = Studio()
    if SP and SP.Command and not SP.dataCommand then
        SP.dataCommand = true
        local command = SP.Command
        function SP:Command(rest)
            local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
            if (word or ""):lower() == "data" then return DV:Command(arg) end
            return command(self, rest)
        end
        if type(SP.HELP) == "table" then SP.HELP[#SP.HELP + 1] = DV.HELP[1] end
    end
end

-- The coverage chart's table for /ag see chart coverage (9266).
if E.Access and E.Access.RegisterChart then
    E.Access:RegisterChart("coverage", { label = "How complete the data is", data = function()
        local t = DV.CoverageTables(E:EntityCoverage())[1]
        return t.columns, t.rows
    end })
end
