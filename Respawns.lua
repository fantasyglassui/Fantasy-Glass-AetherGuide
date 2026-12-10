-- AetherGuide/Respawns.lua
-- Respawn timers learned in game (4.0). When you or your group kill a quest
-- monster, AetherGuide notes the time and the spot. When a new one of the
-- same kind turns up there later (seen by target, mouse-over or nameplate),
-- the time between is one sample. After a few samples, quest steps say how
-- long those monsters usually take to come back. Saved for all characters.
-- Only monsters: objects (herbs, chests, quest items on the ground) can't be
-- seen coming back, so they aren't timed.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local RS = {}
Engine.Respawns = RS

RS.NEAR = 80          -- yards: a new monster this close to a kill may be its respawn
RS.MIN = 15           -- seconds: anything sooner was already there
RS.MAX = 30 * 60      -- seconds: after this, we can't tell
RS.KEEP = 9           -- samples kept per monster
RS.SHOW_AFTER = 3     -- samples before a time is shown

Engine:RegisterSetting({
    key = "respawnTimers", section = "quests", default = true,
    label = "Respawn timers",
    tooltip = "Learn how long quest monsters take to come back, from the ones you kill, and show it under the quest's steps.",
})

local pending = {}   -- kills waiting for their respawn: { npc, t, world }
local seen = {}      -- guid -> true: monsters already seen alive
local seenCount = 0
RS.pending = pending
local function Mark(guid)
    if seen[guid] then return end
    seenCount = seenCount + 1
    if seenCount > 5000 then for k in pairs(seen) do seen[k] = nil end; seenCount = 1 end
    seen[guid] = true
end

local function Samples(npc)
    local t = G:Learned("respawns")
    t[npc] = t[npc] or {}
    return t[npc]
end

-- Middle value. Pure.
function RS.Median(list)
    if not list or #list == 0 then return nil end
    local s = {}
    for i, v in ipairs(list) do s[i] = v end
    table.sort(s)
    local n = #s
    if n % 2 == 1 then return s[(n + 1) / 2] end
    return (s[n / 2] + s[n / 2 + 1]) / 2
end

local questMobs -- npc -> true, every monster some quest wants
local function IsQuestMob(npc)
    if not questMobs then
        local d = G:Data()
        if not d then return false end
        questMobs = {}
        for _, ids in pairs(d.questMobs or {}) do for _, id in ipairs(ids) do questMobs[id] = true end end
    end
    return questMobs[npc] == true
end

-- A kill: the monster's GUID. now (seconds), where (world point) for tests.
function RS:Killed(guid, now, where)
    local npc = G.NpcId(guid)
    if not npc or not IsQuestMob(npc) then return false end
    where = where or G.Me()
    if not where then return false end
    Mark(guid)
    pending[#pending + 1] = { npc = npc, t = now or G.Now(), world = where }
    if #pending > 40 then table.remove(pending, 1) end
    return true
end

-- A monster seen alive. If it's new and near a kill of its kind, that's a sample.
function RS:Saw(guid, now, where)
    guid = Engine.Plain(guid)
    if not guid or seen[guid] then return nil end
    Mark(guid)
    local npc = G.NpcId(guid)
    if not npc then return nil end
    now = now or G.Now()
    where = where or G.Me()
    for i = #pending, 1, -1 do
        local p = pending[i]
        local age = now - p.t
        if age > RS.MAX then
            table.remove(pending, i)
        elseif p.npc == npc and age >= RS.MIN then
            local yards = G.Yards(p.world, where)
            if yards and yards <= RS.NEAR then
                table.remove(pending, i)
                local list = Samples(npc)
                list[#list + 1] = math.floor(age + 0.5)
                while #list > RS.KEEP do table.remove(list, 1) end
                return age
            end
        end
    end
    return nil
end

-- Usual respawn time of a monster in seconds, and how many samples, or nil.
function RS:Time(npc)
    local list = G:Learned("respawns")[npc]
    if not list or #list < RS.SHOW_AFTER then return nil end
    return RS.Median(list), #list
end

Engine:RegisterNoteLine("respawnTimers", function(step)
    if not Engine:GetSetting("respawnTimers") or not step or step.action ~= "COMPLETE" or not step.questId then return nil end
    local d = G:Data()
    local mobs = d and d.questMobs and d.questMobs[step.questId]
    if not mobs then return nil end
    for _, npc in ipairs(mobs) do
        local t, n = RS:Time(npc)
        if t then
            local info = Engine.ReferenceWorld and Engine.ReferenceWorld.npcs and Engine.ReferenceWorld.npcs[npc]
            local name = info and info.name or L["They"]
            return L["%s come back after about %s (you've seen it %d times)."]:format(name, G.Duration(t), n)
        end
    end
end, 13)

-- Time since the last kill (4.5): for quests that want only one or two
-- kinds of monster (a named spawn, a rare objective), how long ago you last
-- killed one of them this session, next to the learned respawn time.
RS.SINCE_KINDS = 2

Engine:RegisterSetting({
    key = "spawnSince", section = "quests", default = true,
    label = "Time since the last kill",
    tooltip = "For quests that need one named monster, say how long ago you killed the last one, so you know when to expect it back.",
})

-- Most recent kill of any of these monsters: npc, seconds ago. Pure over pending.
function RS:LastKill(npcs, now)
    now = now or G.Now()
    local best, bestNpc
    for _, p in ipairs(pending) do
        for _, npc in ipairs(npcs) do
            if p.npc == npc and (not best or p.t > best) then best, bestNpc = p.t, npc end
        end
    end
    if not best or now - best > RS.MAX then return nil end
    return bestNpc, now - best
end

Engine:RegisterNoteLine("spawnSince", function(step)
    if not Engine:GetSetting("spawnSince") or not Engine:GetSetting("respawnTimers") then return nil end
    if not step or step.action ~= "COMPLETE" or not step.questId then return nil end
    local d = G:Data()
    local mobs = d and d.questMobs and d.questMobs[step.questId]
    if not mobs or #mobs == 0 or #mobs > RS.SINCE_KINDS then return nil end
    local npc, ago = RS:LastKill(mobs)
    if not npc then return nil end
    local usual = RS:Time(npc)
    if usual and usual > ago then
        return L["Last one killed %s ago; back in about %s."]:format(G.Duration(ago), G.Duration(usual - ago))
    end
    return L["Last one killed %s ago."]:format(G.Duration(ago))
end, 13.5)

local function Look(unit)
    if not (UnitExists and UnitExists(unit)) then return end
    if UnitIsDead and Engine.Plain(UnitIsDead(unit)) then return end
    RS:Saw(UnitGUID and UnitGUID(unit))
end

local events = AetherGuide:EventFrame("Respawns")
AetherGuide.SafeRegister(events, "COMBAT_LOG_EVENT_UNFILTERED")
AetherGuide.SafeRegister(events, "PLAYER_TARGET_CHANGED")
AetherGuide.SafeRegister(events, "UPDATE_MOUSEOVER_UNIT")
AetherGuide.SafeRegister(events, "NAME_PLATE_UNIT_ADDED")
events:SetScript("OnEvent", Engine:Guard("respawns", function(_, event, unit)
    if not Engine:GetSetting("respawnTimers") then return end
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        if not CombatLogGetCurrentEventInfo then return end
        local _, sub, _, _, _, _, _, dest = CombatLogGetCurrentEventInfo()
        if Engine.Plain(sub) == "PARTY_KILL" then RS:Killed(Engine.Plain(dest)) end
    elseif event == "PLAYER_TARGET_CHANGED" then Look("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then Look("mouseover")
    elseif event == "NAME_PLATE_UNIT_ADDED" and unit then Look(unit) end
end))
