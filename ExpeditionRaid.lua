-- Shared entry points. Opening a review neither changes the route nor joins a group.
local E=AetherGuide
local T,P=E.ConnectedTrip,E.JourneyGoals
local R,B=P.raids,T.town
local X={}
T.expedition=X
B.commands.group=function(_,a) return a=="","expeditions" end
B.Page("expeditions",function(_,row)
    local _,chapter,i=T:Anchor()
    if type(chapter)=="table" then row("Solo return   /   "..chapter.title.."   /   Step "..i) end
    local function link(s,page) row(s,function() return page end) end
    if T.run and T.run.owner==AetherGuideCharDB then link("Review selected dungeon","tripRun") end
    row("Dungeon   /   Enter fare, training (copper) and name",B.Input("run"))
    link("Raid visits and lockouts","raidVisits")
    link("Encounter coverage by role and optional bosses","expRaid")
    link("Mounts, pets and personal evidence","expJournal")
    link("Track appearances, rares and discoveries","expWatch")
    link("Reputation choices and event deadlines","expStanding")
    link("Friends and volunteers","tripSocial")
    link("Guild seats and deliveries","expGuild")
    link("Shared route and field reports","expShared")
end)

function X.Optional(g)
    local set={}
    for _,s in ipairs(g and g.steps or {}) do
        if s.action=="BOSS" and s.optional and s.bossIndex then set[s.bossIndex]=true end
    end
    return set
end
function X.Gaps(b)
    local a={}
    for _,role in ipairs({"tank","healer","damage"}) do
        if not (b.tactics and b.tactics[role]) then a[#a+1]=role end
    end
    return a
end
B.Page("expRaid",function(_,row)
    E:LoadEndgame()
    E.DungeonData:Extras(true)
    row("Raid tactics by role   /   Confirm assignments before the pull")
    for _,key in ipairs(R.ids) do
        local g=R:Find(key)
        if g then
            local k=key
            row(g.dungeon,function() return R:Preview(k,"damage") and "raidCard" end)
            for i,b in ipairs(g.bosses) do
                local gaps=X.Gaps(b)
                if #gaps>0 then
                    local n=i
                    row(b.name.."   /   "..table.concat(gaps,", "),function()
                        if R:Preview(k,gaps[1]) then R.card.index=n;return "raidBoss" end
                    end)
                end
            end
        else row(key.."   /   Data unavailable") end
    end
    row("Optional dungeon encounters   /   Review quests and loot before agreeing to skip")
    local a={}
    for _,g in pairs(E:GetAllGuides()) do
        if g.kind=="walkthrough" and g.purpose~="raid_walkthrough" then
            local choices=X.Optional(g)
            for i,b in ipairs(g.bosses or {}) do
                if choices[i] then a[#a+1]=(g.dungeon or g.title).."   /   "..b.name end
            end
        end
    end
    table.sort(a)
    for _,s in ipairs(a) do row(s) end
end)

-- The player supplies the phase. No health threshold or timer guesses.
local cues={
    ground={tank="Face Onyxia away from the raid.",healer="Keep the main tank covered.",damage="Attack from the flank."},
    air={tank="Collect loose whelps.",healer="Cover the whelp tank.",damage="Follow the assigned air target."},
    landing={tank="Re-establish threat on Onyxia.",healer="Cover the landing tank.",damage="Wait for the tank to regain threat."}
}
local function live(v)
    if not v or v~=R.accepted or v.key~="onyxia_s_lair" or v.kills[1] or v~=R:Current()
        or E.saveBlocked or E.FoundationRecovery.closed or (v.untilTime and E.Now()>=v.untilTime) then return false end
    local inside,id=E.Walkthrough:CurrentInstance()
    return inside and id==249
end
function X:Phase(key)
    R.phase=nil
    local v=R.accepted
    if cues[key] and live(v) then R.phase={visit=v,role=v.role,key=key} end
    if E.MarkNoteLinesDirty then E.MarkNoteLinesDirty() end
    return R.phase~=nil or key=="clear"
end
function X:Cue()
    local p=R.phase
    if not p then return end
    if not live(p.visit) or p.role~=p.visit.role then R.phase=nil;return end
    return "Onyxia   /   "..p.key.."   /   "..cues[p.key][p.role]
end
E:RegisterSlash("phase",function(rest)
    if not X:Phase((rest or ""):lower()) then E:Print(E.L["Check the current Onyxia visit. Use ground, air, landing or clear."]) end
end,"role cue for Onyxia (/ag phase ground, air, landing or clear)")
for _,event in ipairs({"ENCOUNTER_START","ENCOUNTER_END","PLAYER_DEAD","PLAYER_REGEN_ENABLED","PLAYER_LOGOUT"}) do
    E:OnGameEvent(event,"ExpeditionPhase",function() if R.phase then X:Phase("clear") end end)
end
E:OnGameEvent("PLAYER_ENTERING_WORLD","ExpeditionRejoin",function()
    R.observed=nil
    local v=R.accepted
    local g=v and R:Find(v.key)
    if not g then R:Pause();return end
    local inside,id=E.Walkthrough:CurrentInstance()
    if not inside or id~=g.instanceId then R:Pause() else R.phase=nil end
end)
