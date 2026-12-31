-- Review commands are explicit, short-lived and local to this UI session.
local E=AetherGuide
local C={}
E.Compatibility=C
local function clock()
    local fn=GetTime or time
    if type(fn)~="function" then return end
    local ok,n=pcall(fn)
    if ok and type(n)=="number" and n>=0 and n<math.huge then return n,fn end
end
local function say(s) E:Print(s) end
function C.Context()
    local c=AetherGuideCharDB or {}
    local at,source=clock()
    return {char=c,db=AetherGuideDB,owner=c.owner,id=c.activeGuideId,step=c.stepIndex,
        revision=E.registryRevision,at=at,source=source}
end
function C.Current(p)
    local c=AetherGuideCharDB
    if not p or not c or E.saveBlocked or E.reviewGuide or (InCombatLockdown and InCombatLockdown()) then return false end
    local now,source=clock()
    if not now or type(p.at)~="number" or source~=p.source then return false end
    local t=now-p.at
    return t>=0 and t<=120 and p.char==c and p.db==AetherGuideDB and p.owner==c.owner and
        p.id==c.activeGuideId and p.step==c.stepIndex and p.revision==E.registryRevision
end
-- Retain the last superseded skip decision for comparison, never replay it.
local previous
function C.BeforeRemap(db,id,first)
    previous={id=id,first=first,step=db.activeGuideId==id and db.stepIndex or (db.guideProgress or {})[id],
        skipped=type((db.skippedSteps or {})[id])=="table" and db.skippedSteps[id],
        groups=type((db.skipGroups or {})[id])=="table" and db.skipGroups[id]}
end
local pending
local function review(kind,signature,confirm,more)
    local old=pending
    pending=nil
    if confirm then
        if old and old.kind==kind and old.signature==signature and C.Current(old.context) then return old end
        say("Review expired, changed or unavailable in combat. Preview again.")
    elseif more then
        local p=C.Context()
        if C.Current(p) then
            pending={context=p,kind=kind,signature=signature,data=more}
        else say("Review again outside combat with writable saves.") end
    end
end

local function copy(t)
    if type(t)~="table" then return t end
    local out={}
    for k,v in pairs(t) do out[k]=v end
    return out
end
local function changes()
    -- Only duplicate maps the repair functions actually edit.
    local d,c=copy(AetherGuideDB),copy(AetherGuideCharDB)
    local D=E.DataRepair
    local function steps(id)
        local g=E:GetGuide(id)
        if g and type(g.steps)=="table" then return #g.steps end
    end
    for _,key in ipairs({"glass","importedGuides","recordedGuides"}) do d[key]=copy(d[key]) end
    c.guideProgress=copy(c.guideProgress)
    local rows=D.RepairAccount(d,E.settingDefs)
    for _,s in ipairs(D.RepairCharacter(c,steps)) do rows[#rows+1]=s end
    local keys={}
    local function diff(a,b,prefix)
        for k,v in pairs(a) do
            if b[k]~=v then keys[#keys+1]=prefix.."."..tostring(k).." = "..tostring(v) end
        end
    end
    for _,key in ipairs({"guideProgress","importedGuides","recordedGuides","glass"}) do
        local x,y=AetherGuideDB,d
        if key=="guideProgress" then x,y=AetherGuideCharDB,c end
        if type(x[key])=="table" then diff(x[key],y[key],key);y[key]=x[key] end
    end
    diff(AetherGuideDB,d,"account")
    diff(AetherGuideCharDB,c,"character")
    table.sort(keys)
    return rows,keys,table.concat(rows,"\n").."\n"..table.concat(keys,"\n")
end
function C.Repair(rest)
    local action=(rest or ""):match("^%s*(.-)%s*$"):lower()
    if action=="cancel" then pending=nil;say("Repair cancelled.");return end
    local Q=E.Quarantine
    local db,c=AetherGuideDB,AetherGuideCharDB
    local who=E:CharacterKey()
    local restore=action=="restore" or action=="restore confirm"
    local found,why=Q.Check(db,c,who,0,nil,true)
    if why then pending=nil;say("Repair paused / "..why);return end
    if restore or #found>0 then
        local lines,ids={},{}
        for _,r in ipairs(restore and Q:List() or found) do
            if r.where=="account" or r.who==who then
                local key=tostring(r.where).." / "..tostring(r.sub).." / "..tostring(r.key)
                lines[#lines+1]=key:gsub("|","||")
                ids[#ids+1]=key.."="..tostring(r.value).."|"..tostring(r.whole)
            end
        end
        local kind=restore and "restore" or "quarantine"
        if #lines==0 then pending=nil;say("No entries to restore.");return end
        local token=table.concat(ids,"\n")
        if action=="apply" or action=="restore confirm" then
            if review(kind,token,true) then
                if restore then say("Restored "..Q.Restore(db,c,who).." available records.")
                else Q:Run();say("Set aside invalid entries. Run /ag repair to check remaining data.") end
            end
        else
            review(kind,token,false,true)
            for _,key in ipairs(lines) do say((restore and "Restore if vacant / " or "Set aside / ")..key) end
            if pending then say(restore and "/ag repair restore confirm" or "/ag repair apply") end
        end
        return
    end
    local rows,keys,signature=changes()
    if action=="apply" then
        if review("repair",signature,true) then E.DataRepair:Tell(E.DataRepair:Run(),false) end
        return
    end
    pending=nil
    if #rows==0 then say("Saved data checked. Nothing broken.");return end
    for _,s in ipairs(rows) do say("Proposed repair / "..s) end
    for _,s in ipairs(keys) do say(("Affected / "..s:match("^(.-) = ")):gsub("|","||")) end
    review("repair",signature,false,true)
    if pending then say("/ag repair apply to confirm or /ag repair cancel to leave unchanged.") end
end

function C.SafeMode(word,rest)
    local S=E.SafeMode
    local st=AetherGuideCharDB.safeMode
    local on=word=="on"
    if word=="cancel" then pending=nil;say("Safe mode review cancelled.");return end
    if on==S:On() then pending=nil;say("Safe mode is already "..word..".");return end
    local names=on and S:Others() or (st and st.addons)
    if type(names)~="table" then pending=nil;say("Check the saved add-on list.");return end
    for _,name in ipairs(names) do
        if S.Keep(name) then pending=nil;say("Cannot change a protected add-on.");return end
    end
    local signature=table.concat(names,"\n").."|"..tostring(E:GetSetting("liteMode")).."|"..tostring(st and st.lite)
    local kind="safemode "..word
    if rest:lower():match("^%s*%a+%s+confirm%s*$") then
        if review(kind,signature,true) then
            if on then return S:TurnOn(names) else return S:TurnOff() end
        end
        return
    end
    review(kind,signature,false,true)
    if pending then
        say((on and "Disable" or "Enable").." on this character / "..(#names>0 and table.concat(names,", ") or "none"))
        say((on and "Enable Lite" or "Restore Lite").." and reload. /ag "..kind.." confirm or /ag safemode cancel.")
    end
end

local function count(t)
    local n=0
    for _ in pairs(t) do n=n+1 end
    return n
end
function C.Workspace(word,text)
    local W=E.Workspaces
    if word=="cancel" then pending=nil;say("Workspace review cancelled.");return end
    if word=="apply" then
        local p=review("workspace",W:Export(true),true)
        if p then
            local ok,n=W:Import(p.data)
            say(ok and "Applied "..n.." layout parts." or "Layout unchanged.")
        end
        return
    end
    pending=nil
    local p=W:Parse(text)
    if not p then say("Cannot read this AGL1 layout.");return end
    local known={}
    for _,row in ipairs(E.DashboardPanels.Known()) do known[row.id]=true end
    local function panels(name,list)
        local parts={}
        for _,r in ipairs(list or {}) do
            parts[#parts+1]=r.id..(r.shown and "" or " (hidden)")..(known[r.id] and "" or " (unresolved)")
        end
        say(name.." / "..table.concat(parts,", "))
    end
    if p.panels then panels("Current character",p.panels) end
    for _,w in ipairs(p.workspaces) do panels(w.name,w.panels) end
    say(#p.workspaces.." workspaces, "..count(p.profiles).." profiles and "..count(p.settings).." tracker settings.")
    review("workspace",W:Export(true),false,text)
    if pending then say("Review complete. /ag workspace apply or /ag workspace cancel.") end
end

-- Cross-profile matches are advisory. No branch, skip or group state crosses.
function C.Route(from,index,dest)
    local s=from and from.steps[index]
    if not s or not s.questId then return {status="select a quest step"} end
    local q=s.questId
    local ev=E.CampaignAudit:Evidence(q)
    local stage=({held="COMPLETE",ready="TURNIN",open="ACCEPT"})[ev] or s.action
    local result={quest=q,stage=stage,evidence=ev,status="no equivalent action"}
    if not dest or not dest.steps then result.status="guide unavailable";return result end
    local picks=(AetherGuideCharDB.routeChoices or {})[dest.id] or {}
    local function eligible(t)
        return E:IsStepApplicable(t,dest,picks)
    end
    local hit
    if ev=="done" then stage="TURNIN" end
    for i,t in ipairs(dest.steps) do
        if t.questId==q and t.action==stage and eligible(t) then
            if hit then result.status="ambiguous";return result end
            hit=i
        end
    end
    if not hit then return result end
    if ev=="verify" or ev=="failed" then result.status="verify personal quest state";return result end
    if ev=="done" then
        repeat hit=hit+1 until not dest.steps[hit] or eligible(dest.steps[hit])
        if not dest.steps[hit] then result.status="review chapter end";return result end
        result.stage=dest.steps[hit].action
    end
    local t=dest.steps[hit]
    if t.choice~=s.choice or not E:IsStepApplicable(s,from,(AetherGuideCharDB.routeChoices or {})[from.id] or {})
        or E:IsStepSkipped(dest.id,hit) then result.status="check branch";return result end
    local issue=E.CampaignIntelligence:Block(dest,hit)
    if issue then result.status="check prerequisites";result.blocker=issue.text or issue.reason;return result end
    result.at=hit
    result.status="candidate"
    for i=1,hit-1 do
        local step=dest.steps[i]
        if step.questId and step.questId~=q and eligible(step) and E.CampaignAudit:Evidence(step.questId)~="done" then
            result.earlier=i;break
        end
    end
    return result
end

-- Keep the initial names only. The registry holds the original handler
-- in the command record, so the monitor never pins detached providers.
local registered
local function capture()
    local names={}
    for name,r in pairs(E.slashCommands) do names[#names+1]=name;r.original=r.fn end
    registered=table.concat(names," ")
end
function C.Commands()
    local n,issues=0,{}
    for name,r in pairs(E.slashCommands) do
        n=n+1
        if not r.help or type(r.fn)~="function" or E.slashWordsRegisteredTwice[name] or
            (r.original and r.original~=r.fn) then issues[#issues+1]=name end
    end
    for name in registered:gmatch("%S+") do if not E.slashCommands[name] then issues[#issues+1]=name end end
    table.sort(issues)
    return n,issues
end

E:RegisterSlash("compat",function(rest)
    local word,id=(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    if word=="route" then
        local c=AetherGuideCharDB
        if id=="" or not c.activeGuideId then say("Select a current guide and enter /ag compat route <guide ID>.");return end
        if InCombatLockdown and InCombatLockdown() then say("Review routes after combat.");return end
        local from=E:GetGuide(c.activeGuideId)
        if not E:GetGuide(id) then E:EnsureGuideLoaded(id) end
        local r=C.Route(from,c.stepIndex,E:GetGuide(id))
        say(r.status..(r.quest and (" / #"..r.quest.." "..r.evidence.." / "..r.stage) or "")..(r.at and (" at "..r.at) or ""))
        if r.blocker then say(tostring(r.blocker)) end
        if r.earlier then say("Check earlier objectives from "..r.earlier..".") end
        say("Guide and safety profile unchanged. Return / "..tostring(c.activeGuideId).." "..tostring(c.stepIndex))
    elseif word=="previous" then
        if not previous then say("No layout changed this session.");return end
        say(previous.id.." / previous step "..tostring(previous.step or 1)..", changes from "..previous.first)
        for i in pairs(previous.skipped or {}) do say("Previously skipped / "..tostring(i)) end
        say(count(previous.groups or {}).." old skip groups held for comparison.")
    elseif word=="api" then
        local names=E.API.CONTRACT
        say("Public API v"..E.API.VERSION.." / CheckRequirements tests optional services.")
        for i=1,#names,6 do say(table.concat(names,", ",i,math.min(i+5,#names))) end
        for _,d in ipairs(E.API.GetDeprecations()) do say(d.name.." -> "..d.replacement) end
        local events={}
        for event in pairs(E.API.EVENTS) do events[#events+1]=event end
        table.sort(events)
        say("Events / "..table.concat(events,", "))
    else
        local n,issues=C.Commands()
        say("/ag and /aetherguide / "..n.." registered words. Review "..#issues.." handlers.")
        for _,name in ipairs(issues) do say("/ag "..name) end
        say("/ag keys lists bindings. /ag compat api lists calls. /ag compat route <guide ID> checks a move.")
    end
end,E.L["review commands, keys, extension calls and route compatibility"])
capture()
