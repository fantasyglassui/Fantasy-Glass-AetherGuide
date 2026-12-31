-- Author-side rehearsals use only the draft and synthetic quest states.
local E=AetherGuide
local D,T=E.StudioDesk,E.ConnectedTrip
local V=D.trials
local function template(side)
    if not side then return end
    E:LoadEndgame()
    local src=E:GetGuide("endgame_"..side:lower().."_molten_core")
    if not src or src.faction~=side then return end
    local steps={}
    for _,s in ipairs(src.steps) do
        if s.questId==7848 then
            steps[#steps+1]={stepId="core-"..s.action:lower(),action=s.action,questId=7848,
                zoneMapId=s.zoneMapId,x=s.x,y=s.y,dungeon=s.dungeon,note=s.note,minLevel=s.minLevel}
        end
    end
    if #steps~=3 or steps[1].action~="ACCEPT" or steps[2].action~="COMPLETE" or steps[3].action~="TURNIN" then return end
    local s=steps[2]
    table.insert(steps,2,{stepId="group",action="CHECKLIST",zoneMapId=s.zoneMapId,x=s.x,y=s.y,
        note="Check the group's route to the Core Fragment. Confirm the return trip before going in.",groupSize=2})
    return steps
end
function D:CoreDraft()
    if not T:Available() then return false end
    local steps=template(E.JourneyGoals.Side())
    if not steps or not self:New("Attunement to the Core") then
        E:Print(E.L["Check the Endgame pack, faction, draft slots and any unsaved editor changes."])
        return false
    end
    self.work.minLevel=55
    self.work.steps=steps
    E.RouteEditor.sel=1
    if not self:Capture() then return false end
    self.project.sample="core"
    self.undo={}
    return true
end
local cases={
    {"Alliance pickup","Alliance","accept"},
    {"Horde pickup","Horde","accept"},
    {"Below pickup level","Alliance","level",54},
    {"Accepted, group check","Horde","regroup",60,"held"},
    {"Need personal agreement","Alliance","consent",60,"present"},
    {"Fragment outstanding","Horde","continue",60,"agreed"},
    {"Hand-in pending","Alliance","turnin",60,"ready"},
    {"Already turned in","Horde","finished",60,"done"},
}
-- Limit to one quest and its adjacent preparation. No unrelated pickup
-- should become the suggested next action of this isolated scenario.
function V.Trace(g,q,w)
    local start,finish,where
    local segment={steps={},faction=g.faction,minLevel=g.minLevel,maxLevel=g.maxLevel}
    for i,s in ipairs(g.steps) do
        if s.questId==q then
            if s.action=="ACCEPT" then start=i
            elseif s.action=="COMPLETE" then where=i
            elseif s.action=="TURNIN" then finish=i end
        end
    end
    if not start or not finish or not where or start>=where or where>=finish then return "sequence" end
    if w.done[q] then return "finished" end
    if w.complete[q] and not w.taken[q] then return "verify" end
    local indices={}
    for i=start,finish do
        local s=g.steps[i]
        if s.questId==q then
            segment.steps[#segment.steps+1]=s
            indices[#indices+1]=i
        end
    end
    local code,i=V.Next(segment,w)
    if code=="continue" then
        for j=start+1,where-1 do
            local s=g.steps[j]
            if s.action=="CHECKLIST" and (s.groupSize or 0)>1 then
                if not w.present then return "regroup",j end
                if not w.agreed then return "consent",j end
            end
        end
    end
    return code,indices[i]
end
function V.CoreSuite(g)
    local results={rows={},passed=0}
    for _,spec in ipairs(cases) do
        local stage=spec[5]
        local w={side=spec[2],level=spec[4] or 60,done={[7848]=stage=="done"},
            taken={[7848]=stage~=nil},complete={[7848]=stage=="ready"},
            present=stage=="present" or stage=="agreed",agreed=stage=="agreed"}
        local code,i=V.Trace(g,7848,w)
        local ok=code==spec[3]
        if ok then results.passed=results.passed+1 elseif not results.first then results.first=spec[1] end
        results.rows[#results.rows+1]=spec[1].."   /   "..code..(i and " at step "..i or "")..(ok and "   OK" or "   Expected "..spec[3])
    end
    return results
end
E.ActivityPages.deskCases=function(_,rows,open)
    local row,act=D.Rows(rows,open)
    row("Back to Studio",function() open("desk") end)
    if not D:Attached() or not T:Available() then return end
    local g=D.work
    local sel=E.RouteEditor:Step()
    local q=sel and sel.questId
    row("Pick a quest   /   Preview the first action by faction and stage.")
    row("Level 60 Human or Orc warrior. Eligibility uses the draft only.")
    if q and q>0 then
        row("Quest #"..q.."   /   Unknown prerequisite history")
        for _,side in ipairs({"Alliance","Horde"}) do
            for _,stage in ipairs({"pickup","held","ready","finished"}) do
                local w={side=side,level=60,class="WARRIOR",race=side=="Horde" and "Orc" or "Human",
                    done={[q]=stage=="finished"},taken={[q]=stage~="pickup"},complete={[q]=stage=="ready"}}
                local code,i=V.Trace(g,q,w)
                local line=side.."   /   "..stage.."   /   "..code
                if i then row(line.."   /   Inspect step "..i,act(function() return D:Select(i) end,"deskStep"))
                elseif code=="sequence" then row("Review the order of pickup, objective and hand-in.");break
                else row(line) end
            end
        end
    end
    for i,s in ipairs(g.steps) do
        if s.action=="ACCEPT" and s.questId and s.questId>0 then
            local j=i
            row("Test quest #"..s.questId.."   /   Step "..i,act(function() return D:Select(j) end,"deskCases"))
        end
    end
    row("Run format, simulation and release checks",act(function() return V:Run() end,"deskTest"))
end
