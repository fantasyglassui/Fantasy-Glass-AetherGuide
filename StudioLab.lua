-- Author scenarios are pure local facts. They do not write quest, partner,
-- profile, permission, navigation or playtest state.
local E=AetherGuide
local D,T,ed=E.StudioDesk,E.ConnectedTrip,E.RouteEditor
local A,V=D.author,D.trials
local SP=E.StudioPro
local function code(s)
    if s=="enUS" then return s end
    return SP.LocaleCode(s)
end
function A.Warning(s,locale)
    local original=s.warn
    if type(original)~="string" or original=="" then return end
    if locale=="enUS" then return original end
    local key="warn_"..(locale or "enUS")
    if type(s[key])=="string" and s[key]:find("%S") and s[key.."_src"]==SP.Checksum(original) then return s[key] end
    return original,s[key] and "Changed warning   /   Original shown" or "Missing translation   /   Original shown"
end
A.commands.language=function(s)
    local locale=code(s)
    if not locale then return false end
    A.locale=locale
    return true,"authorPreview"
end
A.commands.localize=function(s)
    local lang,k,v=s:match("^(%S+) +(%S+) *(.*)$")
    local locale=lang and code(lang)
    if not D:Attached() or not locale or locale=="enUS" or #v>1200 or v:find("[|%c]") then return false end
    local step=ed:Step()
    if not step then return false end
    if k=="note" then
        if not SP.SetTranslation(D.work,ed.sel,locale,v) then return false end
    elseif k=="warn" and step.warn then
        local key="warn_"..locale
        step[key]=v~="" and v or nil
        step[key.."_src"]=v~="" and SP.Checksum(step.warn) or nil
    else return false end
    A.locale=locale
    return D:Capture(),"authorPreview"
end
A.Page("authorPreview",function(row,act,open)
    local s=D:Attached() and ed:Step()
    if not s then row("Select a draft step.");return end
    row("Back to edited step",function() open("deskStep") end)
    local locale=A.locale or E.LOCALE or "enUS"
    local warn,status=A.Warning(s,locale)
    local key="note_"..locale
    local translated=s[key]
    if s[key.."_src"] and s[key.."_src"]~=SP.Checksum(s.note) then translated=nil end
    local note=translated or s.note or "Instructions missing"
    row("Step "..ed.sel.."   /   "..s.action.."   /   "..locale,A.Input("language"))
    row(A.Safe(note))
    if warn then row("Warning   /   "..A.Safe(warn)) end
    if status then row(status) end
    if s.fallback then row("Return   /   "..A.Safe(s.fallback)) end
    if #note>110 or warn and #warn>110 then row("Long text   /   Check wrapping in the current theme") end
    row("Translate note or warning   /   locale, note or warn, text",A.Input("localize"))
    if s.zoneMapId then row("Map "..s.zoneMapId.."   /   "..A.Safe(s.landmark or "Check arrival")) end
    for _,k in ipairs({"questId","itemId","count","instanceId","groupSize","minLevel","skillTarget","loopStart","preNeed"}) do
        if s[k] then row(k.."   /   "..s[k]) end
    end
    row("Simulate this draft",act(function() return V:Run() end,"deskTest"))
end)

local denied={permissions=true,permission=true,consent=true,autobuy=true,autoaccept=true,autoquest=true,
    autoturnin=true,autoequip=true,autocraft=true,autorun=true,autopick=true,autochoose=true,
    autoreward=true,script=true,macro=true,command=true,settings=true,allowautomation=true,
    private=true,privatenotes=true,rawrecording=true,chatlog=true,tester=true}
function V.Restricted(t)
    for k,v in pairs(t) do
        if type(k)=="string" and denied[k:lower()] and v~=false then return k end
        if type(v)=="table" then
            local key=V.Restricted(v)
            if key then return key end
        end
    end
end
function V.Policy(g)
    local blocked=V.Restricted(g)
    if blocked then return "Remove private or action-control field   /   "..A.Safe(blocked) end
    if g.requiredFeatures~=nil then return "Unsupported required features. Request a compatible edition." end
    for i,s in ipairs(g.steps) do
        local seen={}
        for _,q in ipairs(s.pre or {}) do
            if seen[q] then return "Step "..i.."   /   Repeated prerequisite #"..q end
            seen[q]=true
        end
        if s.action=="ACCEPT" and s.questId==155 and s.stepId=="accept" and not seen[142] then
            return "Step "..i.."   /   Check prerequisite #142 before #155."
        end
        if s.requiredFeatures~=nil then return "Step "..i.."   /   Required features unavailable." end
    end
end

-- Each participant advances through their own state. A partner can veto a
-- start or interrupt it, but cannot supply the evidence for the other role.
function V.Pair(g,who,other)
    local q=155
    if who.done[q]==true then return "finished" end
    if who.taken[q] and not who.complete[q] and (not other.present or not who.present) then return "regroup" end
    local facts={done=who.done,level=who.level,side=who.side,class=who.class,race=who.race,
        taken=who.taken,complete=who.complete,present=who.present and other.present,
        agreed=who.agreed and other.agreed,hardcore=who.hardcore,choice=who.choice}
    if not who.taken[q] and not who.complete[q] and facts.agreed and other.done[142]~=true then facts.agreed=false end
    return V.Next(g,facts)
end
function V.PairSuite(g)
    local function player()
        return {level=16,side="Alliance",class="WARRIOR",race="Human",present=true,agreed=true,
            done={[142]=true},taken={},complete={}}
    end
    local a,b=player(),player()
    b.class="PRIEST"
    local report={passed=0,rows={}}
    local function stage(label,left,right)
        local one,i=V.Pair(g,a,b)
        local two,j=V.Pair(g,b,a)
        if one==left and two==right then report.passed=report.passed+1
        elseif not report.first then report.first=label end
        report.rows[#report.rows+1]=label.."   /   Leader "..one.." "..(i or "").."   /   Partner "..two.." "..(j or "")
    end
    b.present=false;stage("Late arrival","regroup","regroup")
    b.present=true;b.agreed=false;stage("Waiting","consent","consent")
    b.agreed=true;stage("Ready","accept","accept")
    a.taken[155]=true;b.taken[155]=true;b.present=false;stage("Disconnected","regroup","regroup")
    b.present=true;a.complete[155]=true;stage("One objective","turnin","continue")
    a.done[155]=true;b.complete[155]=true;stage("Individual receipt","finished","turnin")
    b.done[155]=true;stage("Return","finished","finished")
    return report
end
function V.Lap(g,i,skill,leave)
    local s=g.steps[i]
    if not s or s.action~="GATHER_LOOP" then return end
    if leave then return "return" end
    if not skill or not s.skillTarget then return "verify" end
    if skill>=s.skillTarget then return "exit",i+1 end
    if not s.loopStart or s.loopStart>=i then return "verify" end
    return "repeat",s.loopStart
end
function V.Audit(g,check,report,previous)
    if not check or E.ShareCodec.encode(check)~=E.ShareCodec.encode(g) then
        report.err="Fields changed in the AG2 round trip.";return
    end
    report.exact=true
    report.stamp=E:StepContentFingerprint(g)
    report.loops={}
    for i,s in ipairs(g.steps) do
        if s.action=="GATHER_LOOP" then
            local a,j=V.Lap(g,i,s.skillTarget-1)
            local b=V.Lap(g,i,s.skillTarget)
            if a~="repeat" or b~="exit" or V.Lap(g,i,nil,true)~="return" then
                report.err="Step "..i.."   /   Set an earlier loop start and an exit."
            else
                report.loops[#report.loops+1]="Step "..i.."   /   Below "..s.skillTarget.." return to "..j.."   /   At target exit   /   Early return available"
            end
        end
    end
    if report.escort then
        report.pair=V.PairSuite(g)
        if report.pair.first and not report.err then report.err="Check both participants   /   "..report.pair.first end
    end
    for _,k in ipairs({"escort","pair","core"}) do
        local old=previous and previous[k]
        local run=report[k]
        if old and run and old.rows and run.rows then
            for i,line in ipairs(run.rows) do
                if old.rows[i]~=line then report.delta="Changed since edit "..previous.edit.."   /   "..line;return end
            end
        end
    end
    if previous and previous.err~=report.err then report.delta="Previous check   /   "..(previous.err or "Passed") end
end
function V.Profile(id,q,level)
    local g=E:GetGuide(id)
    if not g then E:EnsureGuideLoaded(id);g=E:GetGuide(id) end
    for i,s in ipairs(g and g.steps or {}) do
        if s.action=="ACCEPT" and s.questId==q then
            local min=s.minLevel or g.minLevel
            return min,level>=min and "eligible by level" or "level held",i
        end
    end
end
A.Page("authorTest",function(row,act)
    row("Isolated scenarios   /   No observed playthroughs recorded")
    if D:Attached() then row("Run current draft",act(function() return V:Run() end,"deskTest")) end
    row("Gann's Reclamation   /   #843   /   Horde at level 20")
    for _,key in ipairs({"duo","hardcoreduo"}) do
        local min,state,i=V.Profile(key.."_horde_stonetalon_20_30",843,20)
        row(key.."   /   "..(min and "Step "..i.."   /   Minimum "..min.."   /   "..state or "Check content pack"))
    end
    row("These are authored thresholds. Verify game eligibility separately.")
end)
