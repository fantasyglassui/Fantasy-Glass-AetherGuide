-- A role preview is private. Only a local encounter signal can change phase.
local E=AetherGuide
local T=E.ConnectedTrip
local B={}
T.boss=B
local cues={
    tank={"Keep the pilot in reach when the machine breaks.","Pick up Sneed when he emerges."},
    healer={"Prepare for fear and watch the tank.","Check the tank after fear."},
    damage={"Stay in the lumber room for the pilot.","Switch to Sneed when he appears."}
}
-- Mechanic rehearsals follow the authored DungeonExtras role cards. These
-- are conditional tactics, not predictions of a cast or a cooldown.
local drills={
    [36]={
        [646]={"Weapon switches near two thirds and one third","Keep defenses for the last weapon.","Top up the tank before each switch.","Expect a nearby stun at each switch."},
        [647]={"Frontal cleave","Turn the boss away from allies.","Stay out of the cleave and watch the tank.","Attack from behind."},
        [639]={"Helpers join late","Collect the helpers when they arrive.","Save mana for the extra damage.","Control or defeat the helpers first."}
    },
    [47]={
        [4428]={"Mind control","Keep the boss occupied.","Keep allies alive through the control.","Control the affected ally without killing them."},
        [4422]={"Enrage","Keep defenses for the enrage.","Watch for heavier tank damage at the end.","Finish the boss quickly during enrage."},
        [4421]={"Self-healing and helpers","Hold the boss through the heals.","Watch for damage from helpers.","Interrupt the heal."}
    },
    [48]={
        [4887]={"Trample","Expect damage at close range.","Watch the melee group during trample.","Stay at range when possible."},
        [4832]={"Sleep and mind blast","Keep some distance from the party.","Keep the group healthy during sleep.","Interrupt the casts."},
        [4829]={"Frenzy","Save defenses for the last part.","Prepare for the late spike on the tank.","Finish quickly during frenzy."}
    },
    [43]={
        [3671]={"Ranged casts and sleep","Use a corner to bring her closer.","Top up the tank before sleep.","Interrupt heals and lightning."},
        [3669]={"Snake form","Keep the snake facing away.","Check the tank for poison.","Interrupt heals."},
        [3654]={"Stun and sleep","Build threat before the stun.","Heal ahead of a possible sleep.","Spread out."}
    }
}
local roles={tank=2,healer=3,damage=4}
local function drill(g,b)
    local t=g and drills[tonumber(g.instanceId)]
    return t and b and t[tonumber(b.npcId)]
end
local function paired(g,b)
    return g and tonumber(g.instanceId)==36 and b and tonumber(b.npcId)==642
end
local function changed()
    if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
    E:FireEvent("TRIP_RUN_CHANGED")
end
function B:Clear()
    if self.phase then self.phase=nil;changed() end
end
function B:Current(g)
    local p=self.phase
    if not p or p.g~=g then return end
    local now=E.Now()
    if now<p.at or now-p.at>=180 then self:Clear();return end
    return p
end
function B:Action(g,index,role,pilot)
    local b=g and g.bosses and g.bosses[index]
    if not b then return end
    if paired(g,b) and cues[role] then return cues[role][pilot and 2 or 1] end
    local d=drill(g,b)
    if pilot and d then return d[roles[role]] end
    local c=E.RoleCards and E.RoleCards:Card(g,b.npcId)
    return c and c[role] or nil
end
function B:Line(g)
    local p=self:Current(g)
    if not p then return end
    return "Sneed   /   "..(self:Action(g,p.index,E.DungeonData:Role(),true) or "Check for the pilot before leaving.")
end

-- The machine and pilot have separate NPC IDs and one walkthrough entry.
-- An unmatched pilot or vanished target never closes the encounter.
function B:Signal(g,encounter,name,npc)
    local w=E.Walkthrough
    if g and tonumber(g.instanceId)==36 then
        for i,b in ipairs(g.bosses or {}) do
            if paired(g,b) then
                if npc==642 then
                    local kills=w:Run(g).localKills
                    if not (kills and kills[i]) and not self:Current(g) then
                        local p={g=g,index=i,at=E.Now()}
                        self.phase=p
                        changed()
                        if C_Timer and C_Timer.After then
                            C_Timer.After(180,function() if B.phase==p and not B:Current(g) then B:Clear() end end)
                        end
                    end
                    return
                elseif npc==643 then
                    if not self:Current(g) then return end
                    self:Clear()
                    return w:BossDown(g,nil,nil,642)
                elseif not npc and (name==b.name or name=="Sneed") then
                    -- A successful end tied to this boss by name is explicit.
                    self:Clear()
                    return w:BossDown(g,encounter,b.name,nil)
                end
                break
            end
        end
    end
    return w:BossDown(g,encounter,name,npc)
end
function B:Inspect(run,i,role,pilot)
    if not T:Available() or run~=T.run or not run or run.owner~=AetherGuideCharDB then return false end
    local g=run.g
    local b=g.bosses and g.bosses[i]
    if not b or not cues[role] or (pilot and not paired(g,b) and not drill(g,b)) then return false end
    self.selection={run=run,index=i,role=role,pilot=pilot}
    return true
end
E.ActivityPages.tripBoss=function(_,rows,open)
    local function row(text,fn) rows[#rows+1]={text=text,onClick=fn} end
    row("Back to run readiness",function() open("tripRun") end)
    local r=T.run
    if not T:Available() or not r or r.owner~=AetherGuideCharDB then row("Compare a dungeon before reviewing a boss.");return end
    local g=r.g
    local s=B.selection
    local function select(i,role,pilot)
        return function() if B:Inspect(r,i,role,pilot) then open("tripBoss") end end
    end
    if s and s.run==r then
        local b=g.bosses[s.index]
        row("Practice   /   "..b.name.."   /   "..s.role)
        if b.where then row(b.where) end
        row(B:Action(g,s.index,s.role,s.pilot) or "No verified role instruction. Review the encounter mechanics.")
        if paired(g,b) then
            row(s.pilot and "Rehearse the machine" or "Rehearse the pilot",select(s.index,s.role,not s.pilot))
            row("One encounter. Check your own quest #2040 separately.")
        elseif drill(g,b) then
            row(drill(g,b)[1])
            row(s.pilot and "Return to pull plan" or "Practice mechanic",select(s.index,s.role,not s.pilot))
        end
        for _,role in ipairs({"tank","healer","damage"}) do row("Preview "..role,select(s.index,role,s.pilot)) end
        row("Open encounter card",function() open("card:"..g.instanceId..":"..s.index) end)
    end
    for i,b in ipairs(g.bosses or {}) do
        row(i.."   "..b.name,select(i,E.DungeonData:Role(),false))
    end
end
function B:Target()
    local raid=T.expedition and T.expedition:Cue()
    if raid then return raid end
    local r=T.recovery
    local a=r and r.live
    if not a or not a.g or r:Note()~=a.p or r:Inside(a.p)~=a.g then return end
    local phase=self:Line(a.g)
    if phase then return phase end
    local guid=UnitGUID and E.Plain(UnitGUID("target"))
    local id=type(guid)=="string" and tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
    if not id or a.p.kills[id] then return end
    for i,b in ipairs(a.g.bosses or {}) do
        if tonumber(b.npcId)==id then
            local text=self:Action(a.g,i,E.DungeonData:Role(),drill(a.g,b)~=nil)
            if text then return b.name.."   /   "..text end
        end
    end
end
E:OnGameEvent("PLAYER_TARGET_CHANGED","TripBoss",function()
    if T.recovery and T.recovery.live and E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
end)
local function clear() B:Clear() end
E:OnGameEvent("PLAYER_ENTERING_WORLD","TripBoss",clear)
E:OnGameEvent("PLAYER_LOGOUT","TripBoss",clear)
E:RegisterCallback("WALKTHROUGH_BOSS_DOWN",function(g)
    if B.phase and B.phase.g==g then clear() end
end)
