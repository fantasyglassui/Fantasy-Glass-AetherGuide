-- AetherGuide 8.0 (8146): the guide format, checked the same way in the game
-- and outside it.
--
--   GF.Validate(guide) checks a guide table against the route format
--   (docs/GUIDE-FORMAT.md) and returns a report:
--     { ok = true when nothing is wrong enough to stop it loading,
--       errors = n, warnings = n, notes = n,
--       problems = { { severity = 3 error | 2 warning | 1 note,
--                      step = step number or nil, field = "name" or nil,
--                      text = "plain words" }, ... } }
--   Errors come from the same rules the route codec uses for import and
--   export (E:ValidateRouteData in RouteCodec.lua), so a guide that passes
--   here also imports, exports and shares. Every error is listed, not only
--   the first: a failing step is set aside and the check runs again, up to
--   GF.MAX_ERRORS times. Warnings and notes are softer: an unknown class, a
--   step id used twice, a field AetherGuide doesn't read (a typo?).
--
-- This file needs nothing but RouteCodec.lua, so tools/validate_guide.lua
-- loads the two of them with lua5.1 to check a guide file outside the game.
-- In the game AetherGuide.API.ValidateGuide adds the shared guide checks
-- (DataLayer.lua) on top.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GF = E.GuideFormat or {}
E.GuideFormat = GF
GF.MAX_ERRORS = 50
GF.MAX_NOTES = 100

-- Every action a step can have.
GF.ACTIONS = {
    "ACCEPT", "COMPLETE", "TURNIN", "TRAVEL", "FLY", "HEARTH", "TRAIN", "GRIND", "BUY",
    "LEARN_PROFESSION", "TRAIN_RANK", "SKILL_TARGET", "GATHER_LOOP", "GATHER", "CRAFT", "LEARN_RECIPE",
    "EVENT_WAIT", "HANDIN", "CHECKLIST", "ACQUIRE", "EQUIP", "REPUTATION", "ATTUNE", "INSTANCE", "BOSS", "ENCHANT",
}

-- Every step field AetherGuide reads. Anything else is a note: probably a
-- typo. A route's own data goes under names starting with x_, and
-- translated notes are note_<locale> (note_deDE): neither is flagged.
GF.STEP_FIELDS = {}
for _, k in ipairs({
    "action", "questId", "zoneMapId", "x", "y", "coordUnit", "radius", "gameWaypoint",
    "note", "title", "noteTpl", "noteArgs", "noteKey", "warn", "picture", "questTitle",
    "objective", "objectiveType", "objectiveSlot", "mobs", "mobIds", "objects", "objectIds",
    "class", "race", "faction", "choice", "profession", "minSkill", "rep",
    "pre", "preNeed", "excl", "minLevel", "level", "optional", "oneTime",
    "itemId", "item", "itemName", "count", "object", "objectName", "vendor", "useItem",
    "reward", "rewardByClass", "gossipOptionId", "hearth", "learn",
    "groupSize", "group", "elite", "dungeon", "instanceId", "bossIndex", "walkthroughClear", "underwater",
    "npcId", "npcName", "stepId",
    "skillName", "skillTarget", "skillCap", "stageTarget", "loopStart", "eventQuests", "recipeId",
    "factionId", "standing", "repGoal", "repReward", "sells", "weaponSkills",
    "verified", "confidence", "luck", "wing", "repTurnins", "rewardItems", "look",
    -- DEV14 campaign travel (Core.lua, Travel.lua, CampaignContinuity.lua): the map a
    -- flight or Hearthstone step lands on, a bind that must be near the step's inn,
    -- and an entrance the arrow can't route to.
    "arrivalMapId", "bindNearStep", "manualEntrance",
    -- The name of the part of the guide this step starts (a place: "Goldshire");
    -- it runs until the next step with a section (Modern Glass's Guide sections).
    "section",
}) do GF.STEP_FIELDS[k] = true end
GF.SECTION_MAX, GF.DESCRIPTION_MAX, GF.SHORT_TITLE_MAX = 40, 200, 40

-- A short text: a string with something in it, at most max letters (UTF-8
-- letters, not bytes, so a translated name counts as it reads). Pure.
function GF.ShortText(v, max)
    if type(v) ~= "string" or not v:match("%S") then return false end
    local letters = select(2, v:gsub("[^\128-\191]", ""))
    return letters <= max
end

GF.GUIDE_FIELDS = {}
for _, k in ipairs({
    "id", "title", "category", "faction", "minLevel", "maxLevel", "nextGuideId", "steps",
    "kind", "pack", "purpose", "autoSelect", "choices", "repeatable", "experimental",
    "instanceId", "mapIds", "bosses", "tips", "summary", "description", "blurb", "class",
    "version", "author", "addon", "extension", "themeKey", "notes", "repaired", "protected",
    "entrance", "dungeon", "wing", "encounterRoster", "raidSize", "eventTitle", "rewards", "talentBuilds", "advice",
    "escapes", "reputationFactionId", "repQuests", "tameables", "flips", "worldBosses",
    -- A shared route's publishing details (StudioPublish.lua) and where a community
    -- route kept under its own id came from (9.0, 9299).
    "publish", "source",
    -- DEV14: the level the last campaign chapter leads to (Core.lua, QuestXP.lua).
    "campaignLevelGoal",
    -- 9.0: a short name for lists ("Westfall campaign"); the title stays the full name.
    "shortTitle",
}) do GF.GUIDE_FIELDS[k] = true end

local function WholeNumber(v, lo, hi) return type(v) == "number" and v == v and v % 1 == 0 and v >= lo and v <= hi end

GF.CLASSES = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, PRIEST = true,
    SHAMAN = true, MAGE = true, WARLOCK = true, DRUID = true }

local QUEST = { ACCEPT = true, COMPLETE = true, TURNIN = true }

local function Add(report, severity, step, field, text)
    if severity == 3 then
        report.errors = report.errors + 1
    elseif severity == 2 then
        report.warnings = report.warnings + 1
    else
        report.notes = report.notes + 1
        if report.notes > GF.MAX_NOTES then return end
    end
    report.problems[#report.problems + 1] = { severity = severity, step = step, field = field, text = text }
end

-- A shallow copy of the guide with its own list of steps, so failing steps
-- can be set aside without touching the author's table.
local function Working(guide)
    local g = {}
    for k, v in pairs(guide) do g[k] = v end
    if type(guide.steps) == "table" then
        g.steps = {}
        for i, s in ipairs(guide.steps) do g.steps[i] = s end
    end
    return g
end

-- A step that always passes, put in place of one that failed.
local SET_ASIDE = { action = "TRAVEL", zoneMapId = 1, x = 50, y = 50 }

-- Guide-level messages from the codec, and what to clear to check on.
local GUIDE_ERRORS = {
    { "Invalid guide ID", "id", "x" }, { "Invalid title", "title", "x" },
    { "Invalid faction", "faction" }, { "Invalid category", "category" }, { "Invalid nextGuideId", "nextGuideId" },
    { "Invalid kind", "kind" }, { "Invalid pack", "pack" }, { "Invalid purpose", "purpose" },
    { "Invalid minimum level", "minLevel" }, { "Invalid maximum level", "maxLevel" },
    { "Invalid choices", "choices" }, { "Invalid choice group", "choices" }, { "Invalid choice option", "choices" },
}

local function CodecErrors(guide, report)
    local validate = E.ValidateRouteData
    if type(validate) ~= "function" then return end
    local g = Working(guide)
    for _ = 1, GF.MAX_ERRORS do
        local ok, err = validate(E, g)
        if ok then return end
        err = tostring(err or ""):gsub("^.-:%d+: ", "")
        local idx, msg = err:match("^Step (%d+): (.+)$")
        idx = tonumber(idx)
        if idx and g.steps and g.steps[idx] then
            Add(report, 3, idx, nil, msg)
            g.steps[idx] = SET_ASIDE
        else
            local field, fill
            for _, row in ipairs(GUIDE_ERRORS) do
                if err:find(row[1], 1, true) then field, fill = row[2], row[3]; break end
            end
            Add(report, 3, nil, field, err)
            if not field then return end
            g[field] = fill
        end
    end
end

local function List(v) if type(v) == "table" then return v end return { v } end

local function SoftChecks(guide, report)
    for k in pairs(guide) do
        if type(k) == "string" and not GF.GUIDE_FIELDS[k] and not k:match("^x_") and not k:match("^notes_%a%a%a%a$") then
            Add(report, 1, nil, k, (L["The guide has a field AetherGuide doesn't read: %s. Check the spelling, or start your own fields with x_."]):format(k))
        end
    end
    if guide.minLevel == nil or guide.maxLevel == nil then
        Add(report, 1, nil, "minLevel", L["The guide has no level range (minLevel and maxLevel), so it can't be suggested for a level."])
    end
    if guide.campaignLevelGoal ~= nil and not WholeNumber(guide.campaignLevelGoal, 2, 60) then
        Add(report, 2, nil, "campaignLevelGoal", L["campaignLevelGoal is a level from 2 to 60."])
    end
    if guide.description ~= nil and not GF.ShortText(guide.description, GF.DESCRIPTION_MAX) then
        Add(report, 2, nil, "description", (L["description is a short text of at most %d letters."]):format(GF.DESCRIPTION_MAX))
    end
    if guide.shortTitle ~= nil and not GF.ShortText(guide.shortTitle, GF.SHORT_TITLE_MAX) then
        Add(report, 2, nil, "shortTitle", (L["shortTitle is a short name of at most %d letters."]):format(GF.SHORT_TITLE_MAX))
    end
    if guide.nextGuideId ~= nil and guide.nextGuideId == guide.id then
        Add(report, 2, nil, "nextGuideId", L["The guide names itself as the next guide."])
    end
    local ids = {}
    for i, s in ipairs(type(guide.steps) == "table" and guide.steps or {}) do
        if type(s) == "table" then
            for k in pairs(s) do
                if type(k) == "string" and not GF.STEP_FIELDS[k] and not k:match("^x_") and not k:match("^note_%a%a%a%a$") then
                    Add(report, 1, i, k, (L["A field AetherGuide doesn't read: %s. Check the spelling, or start your own fields with x_."]):format(k))
                end
            end
            if s.arrivalMapId ~= nil then
                if not WholeNumber(s.arrivalMapId, 1, 1e7) then
                    Add(report, 2, i, "arrivalMapId", L["arrivalMapId is a map ID (a whole number)."])
                elseif s.action ~= "FLY" and s.action ~= "HEARTH" then
                    Add(report, 2, i, "arrivalMapId", L["arrivalMapId only counts on a FLY or HEARTH step."])
                end
            end
            if s.bindNearStep ~= nil then
                if type(s.bindNearStep) ~= "boolean" then
                    Add(report, 2, i, "bindNearStep", L["bindNearStep is true or false."])
                elseif s.action ~= "HEARTH" or s.hearth ~= "SET" then
                    Add(report, 2, i, "bindNearStep", L["bindNearStep only counts on a HEARTH step with hearth = \"SET\"."])
                end
            end
            if s.manualEntrance ~= nil and type(s.manualEntrance) ~= "boolean" then
                Add(report, 2, i, "manualEntrance", L["manualEntrance is true or false."])
            end
            if s.section ~= nil and not GF.ShortText(s.section, GF.SECTION_MAX) then
                Add(report, 2, i, "section", (L["section is the name of a place, at most %d letters."]):format(GF.SECTION_MAX))
            end
            if s.class ~= nil then
                for _, c in ipairs(List(s.class)) do
                    if type(c) == "string" and not GF.CLASSES[c] then
                        Add(report, 2, i, "class", (L["Unknown class %s: use the game's upper-case names (WARRIOR, MAGE...)."]):format(c))
                    end
                end
            end
            if type(s.stepId) == "string" then
                if ids[s.stepId] then
                    Add(report, 2, i, "stepId", (L["Step id %s is also used by step %d; each step needs its own."]):format(s.stepId, ids[s.stepId]))
                else
                    ids[s.stepId] = i
                end
            end
            if QUEST[s.action] and (s.note == nil or s.note == "") and s.noteTpl == nil then
                Add(report, 1, i, "note", L["A quest step without a note: players see only the quest name."])
            end
            if s.zoneMapId == 1600 or s.placeholder then
                Add(report, 2, i, "zoneMapId", L["A placeholder spot: put in the real map and position."])
            end
        end
    end
end

-- The report for one guide table. Never raises an error.
function GF.Validate(guide)
    local report = { ok = false, errors = 0, warnings = 0, notes = 0, problems = {} }
    if type(guide) ~= "table" then
        Add(report, 3, nil, nil, L["A guide is a table: { id = ..., title = ..., steps = { ... } }."])
        return report
    end
    local ok, err = pcall(function()
        CodecErrors(guide, report)
        -- 9.0 (9286, found by tools/fuzz_guides.lua): a guide that passes the
        -- codec's field rules can still hold something that can't be written
        -- out (a function, a table inside itself, a key that isn't text or a
        -- number, a number that isn't finite) in a field the rules don't
        -- look at. It would fail to export, share or register, so it's an error.
        local SC = E.ShareCodec
        if report.errors == 0 and SC and SC.encode then
            local wrote, why = pcall(SC.encode, guide)
            if not wrote then
                Add(report, 3, nil, nil, (L["The guide holds data that can't be written out or shared: %s."]):format((tostring(why):gsub("^.-:%d+: ", ""))))
            end
        end
        SoftChecks(guide, report)
    end)
    if not ok then Add(report, 3, nil, nil, tostring(err)) end
    table.sort(report.problems, function(a, b)
        local sa, sb = a.step or 0, b.step or 0
        if sa ~= sb then return sa < sb end
        return a.severity > b.severity
    end)
    report.ok = report.errors == 0
    return report
end

-- One line per problem, for chat and for the offline tool.
function GF.Lines(report, max)
    local out = {}
    local word = { L["note"], L["warning"], L["error"] }
    for _, p in ipairs(report and report.problems or {}) do
        if max and #out >= max then break end
        local where = p.step and (L["step %d"]):format(p.step) or L["guide"]
        out[#out + 1] = ("%s, %s: %s"):format(where, word[p.severity] or "?", tostring(p.text))
    end
    return out
end
