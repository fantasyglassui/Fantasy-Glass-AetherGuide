-- AGP1 stays readable by previous clients. Selection and approvals are
-- session-local and never attached to a character or a portable string.
local E=AetherGuide
local PC=E.PortableProgress
local proof,partial
local function stamp(g,upto)
    local fields={}
    for i=1,upto do fields[i]=E:StepContentFingerprint(g.steps[i]) end
    return E.SettingsShare.Checksum(table.concat(fields,";"))
end
local function position(r,c)
    local g=E:GetGuide(r.id)
    local prior=type(c.guideProgress)=="table" and c.guideProgress[r.id]
    local held
    if r.id==c.activeGuideId then held="current guide"
    elseif r.to then
        local s=g.steps[r.to]
        if not E:IsStepApplicable(s,g,(c.routeChoices or {})[r.id] or {}) then held="ineligible" end
        local layout=(c.routeLayouts or {})[r.id]
        if type(layout)=="table" then
            for i=1,r.to do
                if PC.Identity(g,i)~=layout[i] then held="review earlier changes";break end
            end
        end
    end
    return {prior=prior,held=held,state=r.state,to=r.to,id=r.id,
        layout=r.to and not held and stamp(g,r.to)}
end

function PC:Review(plan,text)
    local c=AetherGuideCharDB
    proof=nil
    if not c then return end
    local p={plan=plan,text=text,context=E.Compatibility.Context(),rows={}}
    for i,r in ipairs(plan.rows) do
        local item=position(r,c)
        r.held=item.held
        p.rows[i]=item
    end
    proof=p
end
local function valid(selection,rows)
    if selection==nil or selection=="" or selection=="all" then return true end
    if type(selection)~="string" or selection:find("[^%d,]") or selection:find(",,") or
        not selection:match("^%d") or not selection:match("%d$") then return end
    local chosen={}
    for num in selection:gmatch("%d+") do
        local i=tonumber(num)
        if not (rows[i] and rows[i].to and not rows[i].held) then return end
        chosen[i]=true
    end
    return chosen
end
function PC:ApplyReview(plan,c,selection)
    local p=proof
    proof=nil
    if not p or p.plan~=plan or c~=AetherGuideCharDB or not E.Compatibility.Current(p.context)
        or (c.guideProgress~=nil and type(c.guideProgress)~="table") then return 0,"stale" end
    local chosen=valid(selection,p.rows)
    if not chosen then return 0,"selection" end
    local rows=PC.Decode(p.text)
    PC.Check(rows,function(id)return E:GetGuide(id) end)
    local n,changes=0,{}
    for i,r in ipairs(rows) do
        local old=p.rows[i]
        if old.to and not old.held and (chosen==true or chosen[i]) then
            local now=position(r,c)
            if now.prior~=old.prior or now.held or old.to~=now.to or old.state~=now.state or
                old.layout~=now.layout then return 0,"stale" end
            changes[r.id]=now.to
            n=n+1
        end
    end
    if n>0 then
        c.guideProgress=c.guideProgress or {}
        for id,to in pairs(changes) do c.guideProgress[id]=to end
    end
    return n
end

local function display(title,lines)
    local text=table.concat(lines,"\n")
    if E.OpenCopyText and #lines>8 then E.OpenCopyText(title,text) else E.Out(text) end
end
local function label(s) return (s:gsub("|","||"):gsub("%c"," ")) end
function PC.ShowReview(plan,say)
    local lines={}
    for i,r in ipairs(plan.rows) do
        local state=r.state
        if state=="finished" then state="old end, now "..r.length.." steps. Verify personal credit"
        elseif r.to then state=state.." -> "..r.to end
        lines[i]=i..". "..label(r.id).." ("..r.index..") "..state..(r.held and " / held, "..r.held or "")
    end
    display("Guide progress review",lines)
    say("Only unique matches can move. /ag savedata progress apply 1,3 or apply all. Use cancel to discard.")
end

local function output(text,say)
    if E.OpenCopyText then E.OpenCopyText(E.L["Your guide progress"],text) else say(text) end
end
function PC.ReviewCommand(word,more,say)
    if word=="cancel" then
        proof,partial,PC.pending=nil,nil,nil
        say("Progress review cancelled.")
    elseif word=="export" then
        local previous=partial
        proof,partial,PC.pending=nil,nil,nil
        local rows,missing,bytes=PC.Collect(AetherGuideCharDB,function(id)return E:GetGuide(id) end)
        local text=PC.Encode(rows)
        local lines={}
        for i,r in ipairs(missing) do lines[i]=label(r.id).." ("..r.reason..")" end
        if more=="confirm" then
            if previous and previous.text==text and previous.list==table.concat(lines,"\n") and E.Compatibility.Current(previous.context) then
                output(text,say)
            else say("Export expired or changed. Review the export again.") end
        elseif #missing>0 or #rows==0 then
            say(#rows.." included, "..bytes.." bytes. "..#missing.." retained only in your original save. Retry after loading missing guides.")
            display("Omitted guide IDs",lines)
            if #rows>0 then
                partial={context=E.Compatibility.Context(),text=text,list=table.concat(lines,"\n")}
                say("/ag savedata progress export confirm copies the partial snapshot.")
            end
        else output(text,say) end
    elseif word=="apply" then
        local n,why=PC:Apply(PC.pending,nil,more)
        PC.pending=nil
        say(why and "Invalid selection or outdated preview. Import again to review." or
            "Updated "..n.." guide positions. Your current guide is unchanged.")
    elseif word=="import" then
        PC.pending,proof,partial=nil,nil,nil
        return false
    else return false end
    return true
end
