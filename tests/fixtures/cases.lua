-- The guide test fixture library (9.0, 9115): small, named cases a test can
-- put the harness in, instead of each test building its own. Each case:
--   id     its name
--   kind   "character", "quest" or "client"
--   doc    what it is and why a test wants it (one or two sentences)
--   apply  function(H, Engine) -> undo: sets the case up, returns a function
--          that puts things back
-- Use:
--   local Cases = dofile("tests/fixtures/cases.lua")
--   local undo = Cases.apply("forever_secret_values", H)
-- WoW: Forever only. The client cases copy what Forever does (secret values,
-- the closed combat log, the newer talent system); nothing here is game data.
local Cases = { list = {}, byId = {} }

local function add(c)
    Cases.list[#Cases.list + 1] = c
    Cases.byId[c.id] = c
end

-- Globals a case changes, saved so its undo can put them back.
local function saver(names)
    local saved = {}
    for _, n in ipairs(names) do saved[n] = { v = _G[n] } end
    return function() for n, s in pairs(saved) do _G[n] = s.v end end
end

local function character(id, doc, who)
    add({ id = id, kind = "character", doc = doc, apply = function(H)
        local p = H.player
        local old = { class = p.class, race = p.race, faction = p.faction, level = p.level }
        for k, v in pairs(who) do p[k] = v end
        return function() for k, v in pairs(old) do p[k] = v end end
    end })
end

character("alliance_human_warrior_10", "A level 10 Alliance human warrior: the harness's own character, for Alliance-only steps and the start of the campaign.",
    { faction = "Alliance", race = "Human", class = "WARRIOR", level = 10 })
character("horde_orc_shaman_30", "A level 30 Horde orc shaman: Horde-only steps, a class with its own quests, mid-campaign levels.",
    { faction = "Horde", race = "Orc", class = "SHAMAN", level = 30 })
character("horde_undead_mage_60", "A level 60 Horde undead mage: the level cap, where level-gated steps and the endgame guides apply.",
    { faction = "Horde", race = "Scourge", class = "MAGE", level = 60 })

-- Quest states, for quest 9115 (a number no real step uses in the tests).
Cases.QUEST = 9115
local function quest(id, doc, state)
    add({ id = id, kind = "quest", doc = doc, apply = function(H)
        local q = Cases.QUEST
        H.onQuest[q], H.readyQuests[q], H.completedQuests[q] = state.log, state.ready, state.done
        return function() H.onQuest[q], H.readyQuests[q], H.completedQuests[q] = nil, nil, nil end
    end })
end
quest("quest_not_taken", "Quest 9115 not picked up: an ACCEPT step is the one to do.", {})
quest("quest_in_log", "Quest 9115 in the log, objectives not done: the COMPLETE step is the one to do.", { log = true })
quest("quest_ready", "Quest 9115 in the log with its objectives done: the TURNIN step is the one to do.", { log = true, ready = true })
quest("quest_done", "Quest 9115 handed in: every step for it is done.", { done = true })

-- Client capabilities.
Cases.SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })
add({ id = "forever_secret_values", kind = "client",
    doc = "A client with secret values, like WoW: Forever: Cases.SECRET is a hidden value (Plain gives nil) and the combat log is closed to add-ons.",
    apply = function(_, Engine)
        local undo = saver({ "issecretvalue", "CombatLogGetCurrentEventInfo" })
        issecretvalue = function(v) return v == Cases.SECRET end
        CombatLogGetCurrentEventInfo = function() end
        if Engine and Engine.RecheckCapabilities then Engine:RecheckCapabilities() end
        return function() undo(); if Engine and Engine.RecheckCapabilities then Engine:RecheckCapabilities() end end
    end })
add({ id = "no_secret_values", kind = "client",
    doc = "A client without secret values: every value can be read, and the combat log is open (an older build).",
    apply = function(_, Engine)
        local undo = saver({ "issecretvalue", "CombatLogGetCurrentEventInfo" })
        issecretvalue = nil
        CombatLogGetCurrentEventInfo = function() end
        if Engine and Engine.RecheckCapabilities then Engine:RecheckCapabilities() end
        return function() undo(); if Engine and Engine.RecheckCapabilities then Engine:RecheckCapabilities() end end
    end })
add({ id = "trait_talents", kind = "client",
    doc = "Forever's talent system: one config with two visible nodes (Improved Fireball 2/5, Ignite 0/5) read through C_Traits; the old talent tabs give nothing.",
    apply = function(_, Engine)
        local undo = saver({ "C_ClassTalents", "C_Traits", "GetNumTalentTabs", "GetTalentInfo" })
        local nodes = { [1] = { name = "Improved Fireball", rank = 2, max = 5 }, [2] = { name = "Ignite", rank = 0, max = 5 } }
        C_ClassTalents = { GetActiveConfigID = function() return 7 end }
        C_Traits = {
            GetConfigInfo = function() return { treeIDs = { 1 } } end,
            GetTreeNodes = function() return { 1, 2 } end,
            GetNodeInfo = function(_, id) local n = nodes[id]; return { ID = id, posX = id, posY = 1, currentRank = n.rank, maxRanks = n.max, entryIDs = { id }, isVisible = true } end,
            GetEntryInfo = function(_, id) return { definitionID = id } end,
            GetDefinitionInfo = function(id) return { overrideName = nodes[id].name } end,
        }
        GetNumTalentTabs = function() return 0 end
        GetTalentInfo = function() return nil end
        if Engine and Engine.RecheckCapabilities then Engine:RecheckCapabilities() end
        return function() undo(); if Engine and Engine.RecheckCapabilities then Engine:RecheckCapabilities() end end
    end })
add({ id = "no_talent_system", kind = "client",
    doc = "A client with neither talent system: features that need talents must turn themselves off and nothing else.",
    apply = function(_, Engine)
        local undo = saver({ "C_ClassTalents", "C_Traits", "GetNumTalentTabs", "GetTalentInfo" })
        C_ClassTalents, C_Traits, GetNumTalentTabs, GetTalentInfo = nil, nil, nil, nil
        if Engine and Engine.RecheckCapabilities then Engine:RecheckCapabilities() end
        return function() undo(); if Engine and Engine.RecheckCapabilities then Engine:RecheckCapabilities() end end
    end })
add({ id = "no_tts", kind = "client",
    doc = "A client without text to speech (no C_VoiceChat): spoken steps must stay quiet without errors.",
    apply = function(_, Engine)
        local undo = saver({ "C_VoiceChat" })
        C_VoiceChat = nil
        if Engine and Engine.RecheckCapabilities then Engine:RecheckCapabilities() end
        return function() undo(); if Engine and Engine.RecheckCapabilities then Engine:RecheckCapabilities() end end
    end })

function Cases.apply(id, H)
    local c = assert(Cases.byId[id], "no fixture " .. tostring(id))
    return c.apply(H, H and H.Engine)
end

return Cases
