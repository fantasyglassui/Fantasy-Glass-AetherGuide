-- No character APIs in the simulator. An omitted prerequisite is unknown.
local E=AetherGuide
local D=E.StudioDesk
local V={}
D.trials=V
local function fits(rule,x)
    if not rule then return true end
    if type(rule)~="table" then return rule==x end
    for _,value in ipairs(rule) do if value==x then return true end end
    return false
end
function V.Eligible(s,facts)
    local done,unknown=0,0
    for _,q in ipairs(s.pre or {}) do
        if facts[q]==true then done=done+1 elseif facts[q]==nil then unknown=unknown+1 end
    end
    local need=s.preNeed or #(s.pre or {})
    if done>=need then return "met" end
    if done+unknown>=need then return "verify" end
    return "missing"
end
function V.Next(g,w)
    if g.faction and g.faction~="Both" and g.faction~=w.side then return "faction" end
    if w.level<(g.minLevel or 1) or w.level>(g.maxLevel or 60) then return "level" end
    if w.hardcore then return "profile" end
    local facts=w.done or {}
    local taken,ready=w.taken or {},w.complete or {}
    local first
    for i,s in ipairs(g.steps) do
        if fits(s.faction,w.side) and fits(s.class,w.class) and fits(s.race,w.race) and fits(s.choice,w.choice) then
            local q=s.questId
            if q and q>0 and facts[q]~=true and (taken[q] or ready[q]) then
                if ready[q] and s.action=="TURNIN" then return "turnin",i end
                if taken[q] and not ready[q] and s.action=="COMPLETE" then return "continue",i end
            end
            if not first and s.action=="ACCEPT" and not facts[q] then first=i end
        end
    end
    if first then
        local s=g.steps[first]
        if w.level<(s.minLevel or 1) then return "level",first end
        local pre=V.Eligible(s,facts)
        if pre~="met" then return pre,first end
        for i=1,first-1 do
            local step=g.steps[i]
            if step.action=="CHECKLIST" and (step.groupSize or 0)>1 and fits(step.choice,w.choice)
                and fits(step.class,w.class) and fits(step.race,w.race) and fits(step.faction,w.side) then
                if not w.present then return "regroup",i end
                if not w.agreed then return "consent",i end
            end
        end
        return "accept",first
    end
    return "review"
end
local cases={
    {"Ready pair","consent",{}},{"Missing #142","missing",{prior=false}},
    {"Unknown #142","verify",{unknown=true}},{"Partner absent","regroup",{away=true}},
    {"Escort underway","continue",{taken=true}},{"Hand-in pending","turnin",{complete=true}},
    {"Horde","faction",{side="Horde"}},{"Level 13","level",{level=13}},
    {"Hardcore Duo","profile",{hardcore=true}}
}
function V.Suite(g)
    local out={passed=0,rows={}}
    for _,case in ipairs(cases) do
        local x=case[3]
        local who={level=x.level or 16,side=x.side or "Alliance",present=not x.away,hardcore=x.hardcore,
            done={},taken={[155]=x.taken},complete={[155]=x.complete}}
        if not x.unknown then who.done[142]=x.prior~=false end
        local code,i=V.Next(g,who)
        local ok=code==case[2]
        if case[2]=="consent" then
            who.agreed=true
            ok=ok and V.Next(g,who)=="accept"
        end
        if ok then out.passed=out.passed+1 elseif not out.first then out.first=case[1] end
        out.rows[#out.rows+1]=case[1].."   /   "..code..(i and " at step "..i or "")..(ok and "   OK" or "   Expected "..case[2])
    end
    return out
end
function V.Check(g)
    local seen={}
    if #g.steps==0 then return "Add a step first." end
    for i,s in ipairs(g.steps) do
        local prefix="Step "..i.."   /   "
        if s.stepId and seen[s.stepId] then return prefix.."Duplicate step identifier." end
        if s.stepId then seen[s.stepId]=true end
        if s.loopStart and (type(s.loopStart)~="number" or s.loopStart%1~=0 or s.loopStart<1 or s.loopStart>i) then return prefix.."Check the loop start." end
        if s.preNeed and (type(s.preNeed)~="number" or s.preNeed%1~=0 or s.preNeed<1 or s.preNeed>#(s.pre or {})) then return prefix.."Check the prerequisite count." end
        for _,q in ipairs(s.pre or {}) do
            if q==s.questId then return prefix.."A quest cannot require itself." end
        end
    end
    if V.Policy then
        local err=V.Policy(g)
        if err then return err end
    end
    local raw,err=E:ExportGuideToString(g)
    if not raw then return tostring(err) end
    local gf=E.GuideFormat.Validate(g)
    if not gf.ok then return "Review guide format   /   "..gf.errors.." errors." end
    return nil,raw,gf.warnings
end
function V:Run()
    if not D:Attached() or not E.ConnectedTrip:Available() then return false end
    local p=D.project
    local g=E:CopyRouteData(p.doc.guide)
    local err,raw,warnings=V.Check(g)
    local report={edit=p.edit,err=err,warnings=warnings}
    if raw then
        local check=E:ParseGuideString(raw)
        if not check or #check.steps~=#g.steps then report.err="The exported steps changed." end
        if p.sample=="core" and check then
            report.core=V.CoreSuite(check)
            if report.core.first then report.err="First difference   /   "..report.core.first end
        end
        local escort=false
        for _,s in ipairs(g.steps) do if s.action=="ACCEPT" and s.questId==155 then escort=true end end
        if escort then
            report.escort=V.Suite(g)
            if report.escort.first then report.err="First difference   /   "..report.escort.first end
        end
        if V.Audit then V.Audit(g,check,report,p.test) end
        local who={level=g.minLevel or 1,faction=g.faction=="Horde" and "Horde" or "Alliance",class="WARRIOR",race="Human"}
        local sim=E.GuideStudio.NewSim(g,who)
        local n=0
        while sim.idx and n<#g.steps do n=n+1;E.GuideStudio.SimNext(sim) end
        report.visited=n
        report.skipped=#g.steps-n
    end
    p.test=report
    D.release=nil
    return true
end
E.ActivityPages.deskTest=function(_,rows,open)
    local row=D.Rows(rows,open)
    row("Back to Studio projects",function() open("desk") end)
    local p=D:Attached() and D.project
    local t=p and p.test
    if not t or p.edit~=t.edit then row("Run tests on this edit first.");return end
    row("Edit "..p.edit.."   /   Simulation only")
    row(t.err or "Format and export checks passed")
    if t.exact then row("All fields retained through AG2 export and reopen") end
    if t.delta then row(t.delta) end
    for _,line in ipairs(t.loops or {}) do row(line) end
    if t.pair then
        row("Simulated leader and partner   /   "..t.pair.passed.." of 7 stages passed")
        for _,line in ipairs(t.pair.rows) do row(line) end
    end
    if t.visited then row("Sample warrior   /   "..t.visited.." visited   /   "..t.skipped.." skipped   /   "..t.warnings.." warnings") end
    if t.core then
        row("Attunement to the Core   /   "..t.core.passed.." of 8 cases passed")
        for _,text in ipairs(t.core.rows) do row(text) end
    end
    if t.escort then
        row("Westfall Escort   /   "..t.escort.passed.." of 9 cases passed")
        for _,text in ipairs(t.escort.rows) do row(text) end
    end
    if not t.err then row("Review release",function() if D.shelf:Prepare() then open("deskRelease") end end) end
end
