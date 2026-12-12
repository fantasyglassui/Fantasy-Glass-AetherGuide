-- Route simulator (see the end of this file). Shares the stand-in WoW API with engine_test.lua.
-- Loads Registry.lua and Core.lua against a small stand-in for the WoW API,
-- then checks step filters and the newer step types.

---------------------------------------------------------------------------
-- Stand-in WoW API
---------------------------------------------------------------------------
local frames = {}
function CreateFrame()
    local f = { events = {}, scripts = {} }
    function f:RegisterEvent(e) self.events[e] = true end
    function f:RegisterUnitEvent(e) self.events[e] = true end
    function f:SetScript(name, fn) self.scripts[name] = fn end
    table.insert(frames, f)
    return f
end

local function fire(event, ...)
    for _, f in ipairs(frames) do
        if f.events[event] and f.scripts.OnEvent then
            f.scripts.OnEvent(f, event, ...)
        end
    end
end

local player = { class = "WARRIOR", race = "Human", faction = "Alliance", level = 10, map = 1429, x = 0.5, y = 0.5 }
local items, completedQuests, onQuest, readyQuests, objectives = {}, {}, {}, {}, {}
local rewardTaken, numChoices, dialogQuestId = nil, 0, nil

function UnitClass() return "Warrior", player.class end
function UnitRace() return "Human", player.race end
function UnitFactionGroup() return player.faction end
function UnitLevel() return player.level end
function IsShiftKeyDown() return false end
function PlaySound() end
function GetQuestID() return dialogQuestId end
function GetNumQuestChoices() return numChoices end
function GetQuestReward(i) rewardTaken = i end

-- Quest reward choices: { link = { id, classID, subclassID, equipLoc, stats, price } }
local rewardChoices = {}
function GetQuestItemLink(kind, i) return kind == "choice" and rewardChoices[i] and rewardChoices[i].link or nil end
local function choiceByLink(link)
    for _, c in ipairs(rewardChoices) do if c.link == link then return c end end
end
C_Item_GetItemInfoInstant = function(link)
    local c = choiceByLink(link)
    if not c then return nil end
    return c.id, "type", "subtype", c.equipLoc or "INVTYPE_CHEST", 0, c.classID, c.subclassID
end
function GetItemStats(link) local c = choiceByLink(link); return c and c.stats end
function GetItemInfo(link)
    local c = choiceByLink(link)
    if not c then return nil end
    return link, link, 2, 20, 15, "", "", 1, c.equipLoc, 0, c.price or 0
end
function geterrorhandler() return function(msg) error(msg, 2) end end

C_QuestLog = {
    IsOnQuest = function(q) return onQuest[q] == true end,
    IsQuestFlaggedCompleted = function(q) return completedQuests[q] == true end,
    ReadyForTurnIn = function(q) return readyQuests[q] == true end,
    IsComplete = function(q) return readyQuests[q] == true end,
    GetQuestObjectives = function(q) return objectives[q] or {} end,
}
C_Item = { GetItemCount = function(id) return items[id] or 0 end,
           GetItemInfoInstant = function(link) return C_Item_GetItemInfoInstant(link) end }
C_Map = {
    GetBestMapForUnit = function() return player.map end,
    GetPlayerMapPosition = function() return { x = player.x, y = player.y } end,
    -- One continent; 1 map unit = 1000 yards.
    GetWorldPosFromMapPos = function(_, pos) return 0, { x = pos.x * 1000, y = pos.y * 1000 } end,
    CanSetUserWaypointOnMap = function() return false end,
}

---------------------------------------------------------------------------
-- Load the engine
---------------------------------------------------------------------------
-- Route logic files (branches, skips, level stops, start anywhere) play along too.
for _, file in ipairs({ "Registry.lua", "Foundation.lua", "Modules.lua", "Core.lua", "Development.lua", "Icons.lua", "Theme.lua", "Rewards.lua", "RouteNotice.lua", "Branches.lua",
                        "SkipChain.lua", "PerCharacter.lua", "StartAnywhere.lua", "LevelCheck.lua", "TrainerVisits.lua" }) do
    local chunk = assert(loadfile(file))
    chunk("AetherGuide", {})
end
-- Tools that drive the simulator (tools/leveling_bench.lua) load more engine files here.
for _, file in ipairs(SIM_EXTRA_FILES or {}) do assert(loadfile(file))("AetherGuide", {}) end
local Engine = AetherGuide
fire("ADDON_LOADED", "AetherGuide")
fire("PLAYER_LOGIN")
-- SIM_TRAINER_VISITS=1 plays with the "Trainer visits" setting on (off by default).
if os.getenv("SIM_TRAINER_VISITS") == "1" then AetherGuideDB = AetherGuideDB or {}; AetherGuideDB.trainerVisits = true end

---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Route simulator
--
-- Plays every route with a pretend character: at each step it goes to the
-- step's spot and does what the step says (takes the quest, finishes it, turns
-- it in, reaches the level, opens the trainer or flight map...), then lets the
-- engine decide what comes next, with closest task first on. A step the
-- engine won't move on from is reported as stuck and skipped. Any Lua error
-- fails the run. Guides for both factions are played as each (the Horde run
-- is marked "(Horde)"). Dungeon walkthroughs are played twice: by a character
-- who has none of the quests they list from outside, and by one who brings
-- them all ("(with its quests)"), where each brought quest must have a step
-- played, not passed.
--
-- Usage, from the repo root:
--   lua5.1 tests/simulate.lua                         (the free starter routes)
--   lua5.1 tests/simulate.lua path/to/Alliance_Campaign_12_60.lua ...
--
-- SIM_SWITCH=<n>: in every guide with route choices, after n steps switch
-- each choice to its next option (Branches.lua, as the path picker does),
-- play n more steps, then switch back. Each switch back must return to the
-- place you left that path; any place lost is reported and fails the run.
-- Don't load the campaign's sim_choices.lua with it (that replaces the
-- add-on's own choice check). SIM_STRICT=1 plays in strict route order
-- instead of closest task first.
-- SIM_TRAINER_VISITS=1 keeps the class trainer visits on the route (the
-- "Trainer visits" setting; off by default, which skips them).
-- SIM_TSV=<file>: also write one tab-separated line per run to <file>
-- (route, steps played, stuck, turn-ins done, turn-ins wanted, end level,
-- walking, steps by hand) for tools/route_regression.py, which compares two
-- revisions of the routes. Walking is straight lines between the spots of
-- steps played on the same map, in yards (GuideMapDimensions.lua), or in
-- map units for a map it has no size for.
---------------------------------------------------------------------------
local errors = {}
geterrorhandler = function() return function(msg) errors[#errors + 1] = tostring(msg) end end
print = function() end -- keep the add-on's chat lines out of the report
-- Hooks for tools that drive the simulator (tools/leveling_bench.lua):
-- SIM_OUT replaces the report's writer, SIM_AFTER_PLAY(result) hears each
-- route played (the character is still set up as it), and with SIM_NO_EXIT
-- the run returns its totals instead of exiting.
local out = SIM_OUT or io.write

local tsvPath = os.getenv("SIM_TSV")
local tsv = tsvPath and tsvPath ~= "" and assert(io.open(tsvPath, "w")) or nil
local files = { ... }
if #files == 0 then
    for line in io.lines("AetherGuide_Starter/AetherGuide_Starter.toc") do
        if line:match("%.lua$") then files[#files + 1] = "AetherGuide_Starter/" .. line end
    end
end
for _, f in ipairs(files) do assert(loadfile(f))("AetherGuide_Sim", {}) end
if tsv then assert(loadfile("GuideMapDimensions.lua"))("AetherGuide", {}) end

local HEROES = {
    Alliance = { class = "WARRIOR", race = "Human" },
    Horde = { class = "WARRIOR", race = "Orc" },
}

local function reset(faction)
    for _, t in ipairs({ completedQuests, onQuest, readyQuests, objectives }) do
        for k in pairs(t) do t[k] = nil end
    end
    Engine.completedQuests = {}
    local hero = HEROES[faction] or HEROES.Alliance
    player.class, player.race, player.faction, player.level = hero.class, hero.race, faction, 1
    Engine.knownLevel = nil
    AetherGuideCharDB.guideProgress, AetherGuideCharDB.skippedSteps = {}, {}
end

local walked, was = 0, nil
local function act(step)
    if step.zoneMapId and step.x then
        if tsv and step.y then
            if was and was.map == step.zoneMapId then
                local dim = Engine.GuideMapDimensions and Engine.GuideMapDimensions[step.zoneMapId] or { 100, 100 }
                walked = walked + math.sqrt(((step.x - was.x) / 100 * dim[1]) ^ 2 + ((step.y - was.y) / 100 * dim[2]) ^ 2)
            end
            was = { map = step.zoneMapId, x = step.x, y = step.y }
        end
        player.map, player.x, player.y = step.zoneMapId, step.x / 100, step.y / 100
    end
    local q, a = step.questId, step.action
    if tonumber(step.minLevel) and player.level < step.minLevel then player.level = step.minLevel end
    if a == "ACCEPT" then onQuest[q] = true
    elseif a == "COMPLETE" then if onQuest[q] then readyQuests[q] = true end
    elseif a == "TURNIN" then
        if onQuest[q] then onQuest[q], readyQuests[q], completedQuests[q] = nil, nil, true end
        fire("QUEST_TURNED_IN", q)
    elseif a == "GRIND" then
        player.level = math.max(player.level, tonumber(step.level) or player.level)
        fire("PLAYER_LEVEL_UP", player.level)
    elseif a == "TRAIN" then fire("TRAINER_CLOSED")
    elseif a == "FLY" then fire("TAXIMAP_OPENED")
    elseif a == "HEARTH" then
        if step.hearth == "SET" then fire("HEARTHSTONE_BOUND") else fire("UNIT_SPELLCAST_SUCCEEDED", "player", "", 8690) end
    elseif a == "BUY" and step.itemId then items[step.itemId] = tonumber(step.count) or 1
    end
    Engine:EvaluateProgress()
end

local function where(guide, idx)
    local s = guide.steps[idx] or {}
    return ("%s #%d %s %s"):format(guide.id, idx, tostring(s.action), tostring(s.questId or ""))
end

-- Every first guide of a chain (one no other guide's nextGuideId points to).
local pointed = {}
for _, g in pairs(Engine:GetAllGuides()) do if g.nextGuideId then pointed[g.nextGuideId] = true end end
local starts = {}
for id, g in pairs(Engine:GetAllGuides()) do
    if not pointed[id] and g.faction ~= "Both" or (not pointed[id] and g.faction == "Both") then starts[#starts + 1] = g end
end
table.sort(starts, function(a, b) return a.id < b.id end)

local switchAt = tonumber(os.getenv("SIM_SWITCH") or "")
if (os.getenv("SIM_STRICT") or "") ~= "" then AetherGuideDB.smartOrder = false end
local B = Engine.Branches
local totalSwitches, lostPlaces = 0, {}

-- SIM_SWITCH: switch the active guide's path n steps in, and back n steps
-- later. Returns true when it switched (the step to play has changed).
local function MaybeSwitch(guide, inGuide, switched)
    if not (switchAt and B and B:GuideHasChoices(guide)) then return false end
    local n = (inGuide[guide.id] or 0) + 1
    inGuide[guide.id] = n
    local st = switched[guide.id]
    local cdb = AetherGuideCharDB
    if n == switchAt and not st then
        st = { orig = {}, place = cdb.guideProgress[guide.id] }
        switched[guide.id] = st
        for _, group in ipairs(guide.choices) do
            local cur = B:GetChoice(guide, group)
            st.orig[group.group] = cur
            local opts = group.options or {}
            for i, o in ipairs(opts) do
                if o.id == cur then
                    B:SetChoice(guide, group.group, (opts[i % #opts + 1] or o).id)
                    break
                end
            end
        end
        totalSwitches = totalSwitches + 1
        return true
    elseif n == 2 * switchAt and st and not st.back then
        st.back = true
        for group, id in pairs(st.orig) do B:SetChoice(guide, group, id) end
        totalSwitches = totalSwitches + 1
        -- Back where you left that path, or further on only past steps
        -- that are done (a quest both paths share, done on the other one),
        -- or that closest task first passes anyway (a flight path or optional
        -- pickup with quests after it already in your log).
        local now = cdb.guideProgress[guide.id]
        local ok = now == st.place or (Engine:GetActiveGuide() or {}).id ~= guide.id
        -- The passed point (steps before your last turn-ins count as passed)
        -- counts too, unless it comes from a quest several paths share.
        local passed = Engine.passedPoint[guide.id] or 0
        local passedStep = guide.steps[passed]
        if passedStep and B:IsQuestOnSeveralPaths(guide, passedStep.questId) then passed = 0 end
        if not ok and now and st.place and now > st.place then
            ok = true
            for i = st.place, now - 1 do
                if not (B:IsStepDoneForPath(guide, i) or i < passed
                    or (Engine:IsSmartOrderOn() and Engine.MovedPast(Engine, guide, i))) then
                    ok = false
                    if os.getenv("SIM_VERBOSE") then out(("    not done: %s\n"):format(where(guide, i))) end
                end
            end
        end
        if not ok then
            lostPlaces[#lostPlaces + 1] = ("%s: left at step %s, came back to %s"):format(guide.id, tostring(st.place), tostring(now))
        end
        return true
    end
    return false
end

-- Steps the simulator can't play: endgame steps you confirm with Next
-- (EndgameProgress.lua), and profession, item and hand-in steps that finish
-- from your skill, bags or a turn-in (AdaptiveProgress.lua). It moves past
-- them and counts them apart from stuck steps.
local BY_HAND = { CHECKLIST = true, ACQUIRE = true, EQUIP = true, REPUTATION = true, ATTUNE = true,
    INSTANCE = true, BOSS = true, ENCHANT = true,
    LEARN_PROFESSION = true, TRAIN_RANK = true, SKILL_TARGET = true, GATHER_LOOP = true, GATHER = true,
    CRAFT = true, LEARN_RECIPE = true, EVENT_WAIT = true, HANDIN = true }
local totalStuck, totalSteps, totalByHand = 0, 0, 0

-- Quests a walkthrough lists objectives or turn-ins for but doesn't give you:
-- the ones you bring from your route. Only those this character can have.
local function broughtQuests(guide)
    local given, out = {}, {}
    for _, st in ipairs(guide.steps) do
        if st.action == "ACCEPT" and st.questId and Engine:IsStepApplicable(st) then given[st.questId] = true end
    end
    for _, st in ipairs(guide.steps) do
        local q = st.questId
        if q and (st.action == "COMPLETE" or st.action == "TURNIN") and not given[q] and Engine:IsStepApplicable(st) then
            out[q] = true
        end
    end
    return out
end

-- Plays one chain of guides from `first` as a character of `faction`. With
-- `bring`, the character arrives with the walkthrough's quests from outside,
-- and each of them must have one of its steps played (none passed unplayed).
local function play(first, faction, label, bring)
    reset(faction)
    walked, was = 0, nil
    player.level = math.max(1, tonumber(first.minLevel) or 1)
    local brought = bring and broughtQuests(first) or {}
    for q in pairs(brought) do onQuest[q] = true end
    Engine:SelectGuide(first.id)
    local seen, stuck, moves, byHand = {}, {}, 0, 0
    local inGuide, switched = {}, {}
    local played = {}
    if B then AetherGuideCharDB.routeChoices, AetherGuideCharDB.pathProgress = {}, {} end
    local guard = 0
    while guard < 20000 do
        guard = guard + 1
        local step, idx, guide = Engine:GetActiveStep()
        if not guide or not step then break end
        if MaybeSwitch(guide, inGuide, switched) then
            -- Steps come round again after a switch; that isn't being stuck.
            for k in pairs(seen) do if seen[k] > 0 then seen[k] = 0 end end
            step, idx, guide = Engine:GetActiveStep()
            if not guide or not step then break end
        end
        local key = guide.id .. "#" .. idx
        seen[key] = (seen[key] or 0) + 1
        if seen[key] > 2 then
            stuck[#stuck + 1] = where(guide, idx)
            Engine:SkipStep()
            seen[key] = -1000
        elseif BY_HAND[step.action] and seen[key] == 1 then
            Engine:NextStep()
            byHand, moves = byHand + 1, moves + 1
        else
            if step.questId and (step.action == "COMPLETE" or step.action == "TURNIN") then played[step.questId] = true end
            act(step)
            moves = moves + 1
        end
    end
    local unplayed = {}
    for q in pairs(brought) do
        if not played[q] then unplayed[#unplayed + 1] = q end
    end
    table.sort(unplayed)
    for _, q in ipairs(unplayed) do stuck[#stuck + 1] = ("%s quest %d you brought: its steps were passed, not played"):format(first.id, q) end
    totalStuck, totalSteps, totalByHand = totalStuck + #stuck, totalSteps + moves, totalByHand + byHand
    -- How many of the route's turn-ins (for this character) were actually done.
    local want, got, g = 0, 0, first
    local seenGuides = {}
    while g and not seenGuides[g.id] do
        seenGuides[g.id] = true
        for si, st in ipairs(g.steps) do
            if st.action == "TURNIN" and Engine:IsStepApplicable(st) and not st.optional then
                want = want + 1
                if completedQuests[st.questId] then got = got + 1
                elseif os.getenv("SIM_VERBOSE") then out(("    not turned in: %s #%d quest %d\n"):format(g.id, si, st.questId)) end
            end
        end
        g = g.nextGuideId and Engine:GetGuide(g.nextGuideId)
    end
    out(("%-45s %5d steps played, %3d stuck, %4d/%-4d turn-ins done, ends at level %d%s\n"):format(
        first.id .. label, moves, #stuck, got, want, player.level, byHand > 0 and (", %d by hand or skill"):format(byHand) or ""))
    if tsv then
        tsv:write(("%s\t%d\t%d\t%d\t%d\t%d\t%.0f\t%d\n"):format(first.id .. label, moves, #stuck, got, want, player.level, walked, byHand))
    end
    for i = 1, math.min(8, #stuck) do out("    stuck: " .. stuck[i] .. "\n") end
    if #stuck > 8 then out(("    ... and %d more\n"):format(#stuck - 8)) end
    if SIM_AFTER_PLAY then
        SIM_AFTER_PLAY({ first = first, faction = faction, label = label, moves = moves, stuck = #stuck, stuckList = stuck,
            got = got, want = want, level = player.level, byHand = byHand })
    end
end

-- Guides for both factions are played as each. Dungeon walkthroughs are also
-- played by a character who brings the quests they list from outside.
for _, first in ipairs(starts) do
    local factions = first.faction == "Both" and { "Alliance", "Horde" } or { first.faction == "Horde" and "Horde" or "Alliance" }
    for _, faction in ipairs(factions) do
        local label = (first.faction == "Both" and faction == "Horde") and " (Horde)" or ""
        play(first, faction, label)
        if first.kind == "walkthrough" then play(first, faction, label .. " (with its quests)", true) end
    end
end

if switchAt then
    out(("\n%d path switches, %d places lost\n"):format(totalSwitches, #lostPlaces))
    for i = 1, math.min(8, #lostPlaces) do out("    lost: " .. lostPlaces[i] .. "\n") end
end
out(("\n%d steps played, %d stuck, %d Lua errors%s\n"):format(totalSteps, totalStuck, #errors,
    totalByHand > 0 and (", %d by hand or skill"):format(totalByHand) or ""))
for i = 1, math.min(5, #errors) do out("  error: " .. errors[i] .. "\n") end
if tsv then tsv:close() end
local failedSwitch = switchAt and (#lostPlaces > 0 or totalStuck > 0)
if SIM_NO_EXIT then return { steps = totalSteps, stuck = totalStuck, errors = #errors, errorList = errors, failed = failedSwitch } end
os.exit((#errors == 0 and not failedSwitch) and 0 or 1)
