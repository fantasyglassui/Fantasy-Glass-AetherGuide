-- AG2: bounded, deterministic typed data, no Lua evaluation. String bytes
-- are percent-escaped for control characters and %, preserving one-line copy.
local E=AetherGuide
local byte=string.byte
local legacy=E.ParseGuideString
local MAX_BYTES,MAX_NODES,MAX_DEPTH=8*1024*1024,400000,24
local function finite(n) return type(n)=="number" and n==n and n~=math.huge and n~=-math.huge end
-- Fixed byte escapes avoid a closure and a format operation per space
-- when projecting a whole chapter. No player or route strings are retained.
local escaped={["%"]="%25",[string.char(127)]="%7F"}
for i=0,32 do escaped[string.char(i)]=("%%%02X"):format(i) end
local function escape(s) return (s:gsub("[%%%z\001-\032\127]",escaped)) end
-- Only intern fixed, printable protocol words. No route text or imported
-- value enters a persistent cache. Keep the original AG2 node limits.
local tokens={}
for word in ("action questId zoneMapId note choice class race vendor minLevel pre preNeed "..
    "optional warn section radius x y level object objectName objective objectiveType "..
    "objectiveSlot npcId stepId ACCEPT COMPLETE TURNIN TRAVEL TRAIN GRIND FLY"):gmatch("%S+") do
    tokens[word]="s"..#word..":"..word
end
local function less(a,b)
    if type(a)==type(b) then return a<b end
    return type(a)<type(b)
end
local function encode(value)
    local out,seen,nodes={}, {},0
    local function put(v,d)
        nodes=nodes+1; assert(nodes<=MAX_NODES and d<=MAX_DEPTH,"Route complexity limit")
        local t=type(v)
        if t=="string" and tokens[v] then
            out[#out+1]=tokens[v]
        elseif t=="string" or t=="number" then
            assert(t~="number" or finite(v),"Nonfinite number")
            local s=t=="string" and escape(v) or ("%.17g"):format(v)
            out[#out+1]=(t=="string" and "s" or "n")..#s..":"..s
        elseif t=="boolean" then out[#out+1]=v and "t" or "f"
        elseif t=="table" then
            assert(not seen[v],"Cyclic route data"); seen[v]=true
            local keys,strings={},true
            for k in pairs(v) do
                if type(k)~="string" then assert(finite(k),"Unsupported key");strings=false end
                keys[#keys+1]=k
            end
            if strings then table.sort(keys) else table.sort(keys,less) end
            out[#out+1]="m"..#keys..":"
            for _,k in ipairs(keys) do put(k,d+1); put(v[k],d+1) end
            seen[v]=nil
        else error("Unsupported route value: "..t) end
    end
    put(value,0); local body=table.concat(out); assert(#body<=MAX_BYTES,"Route too large"); return body
end
local function decode(body)
    assert(#body<=MAX_BYTES,"Route too large")
    local pos,nodes=1,0
    local function length()
        local stop=body:find(":",pos,true); assert(stop and stop-pos<=9,"Invalid length")
        local digits=body:sub(pos,stop-1); assert(digits:match("^%d+$"),"Invalid length")
        pos=stop+1; return tonumber(digits)
    end
    local function get(d)
        nodes=nodes+1; assert(nodes<=MAX_NODES and d<=MAX_DEPTH,"Route complexity limit")
        local tag=body:sub(pos,pos); pos=pos+1
        if tag=="t" then return true elseif tag=="f" then return false end
        if tag=="s" or tag=="n" then
            local n=length(); assert(n<=#body-pos+1,"Truncated route")
            local s=body:sub(pos,pos+n-1); pos=pos+n
            if tag=="n" then local v=tonumber(s); assert(finite(v),"Invalid number"); return v end
            return (s:gsub("%%(%x%x)",function(h) return string.char(tonumber(h,16)) end))
        elseif tag=="m" then
            local n=length(); assert(n<=MAX_NODES,"Too many fields"); local t={}
            for _=1,n do local k=get(d+1); assert(type(k)=="string" or finite(k),"Invalid key"); assert(t[k]==nil,"Duplicate key"); t[k]=get(d+1) end
            return t
        end
        error("Unknown route token")
    end
    local v=get(0); assert(pos==#body+1,"Trailing route data"); return v
end
local function checksum(s)
    local a,b=1,0
    for i=1,#s do a=(a+s:byte(i))%65521; b=(b+a)%65521 end
    return ("%04x%04x"):format(b,a)
end
function E:StableStepIdentity(step)
    if type(step.stepId)=="string" and step.stepId~="" then return "id:"..step.stepId end
    return self:StepContentFingerprint(step)
end

-- Verification tracks edits even when an authored step keeps its ID.
-- Fields that only name a part of the guide (section, Modern Glass's Guide
-- sections) are not what the step is: adding or renaming one never moves
-- or rewinds anyone's saved place.
E.STEP_NAME_ONLY_FIELDS={section=true}
function E:StepContentFingerprint(step)
    if step.section~=nil then
        local copy={}
        for k,v in pairs(step) do if not E.STEP_NAME_ONLY_FIELDS[k] then copy[k]=v end end
        step=copy
    end
    local body=encode(step)
    local a,b=0,0
    local n=#body
    -- Eight bytes a pass (6.0 final #28): the same two sums as one byte at a time, with fewer calls.
    local i=1
    for _=1,(n-n%8)/8 do
        local v1,v2,v3,v4,v5,v6,v7,v8=byte(body,i,i+7); i=i+8
        -- Preserve both original rolling sums. Reducing after at most
        -- three bytes keeps every integer below 2^53 on Lua 5.1 doubles.
        a=(((a*131+v1)*131+v2)*131+v3)%2147483647
        b=(((b*137+v1)*137+v2)*137+v3)%2147483629
        a=(((a*131+v4)*131+v5)*131+v6)%2147483647
        b=(((b*137+v4)*137+v5)*137+v6)%2147483629
        a=((a*131+v7)*131+v8)%2147483647
        b=((b*137+v7)*137+v8)%2147483629
    end
    for j=i,n do local v=byte(body,j); a=(a*131+v)%2147483647; b=(b*137+v)%2147483629 end
    return ("data:%d:%08x:%08x"):format(n,a,b)
end
local actions={LEARN_PROFESSION=true,TRAIN_RANK=true,SKILL_TARGET=true,GATHER_LOOP=true,GATHER=true,CRAFT=true,LEARN_RECIPE=true,EVENT_WAIT=true,HANDIN=true,CHECKLIST=true,ACQUIRE=true,EQUIP=true,REPUTATION=true,ATTUNE=true,INSTANCE=true,BOSS=true,ENCHANT=true,ACCEPT=true,COMPLETE=true,TURNIN=true,TRAVEL=true,HEARTH=true,GRIND=true,BUY=true,TRAIN=true,FLY=true}
local function array(t,limit)
    if type(t)~="table" or #t>limit then return false end
    local n=0; for k in pairs(t) do if not finite(k) or k%1~=0 or k<1 or k>#t then return false end; n=n+1 end
    return n==#t
end
local function integer(v,min,max) return finite(v) and v%1==0 and v>=min and v<=max end
local adaptive={LEARN_PROFESSION=true,TRAIN_RANK=true,SKILL_TARGET=true,GATHER_LOOP=true,GATHER=true,CRAFT=true,LEARN_RECIPE=true,EVENT_WAIT=true,HANDIN=true}
function E:ValidateWaypoint(s)
    local max=(s.coordUnit or "percent")=="percent" and 100 or 1
    if s.coordUnit and s.coordUnit~="percent" and s.coordUnit~="normalized" then return false end
    if s.x==nil and s.y==nil then
        if s.action=="BOSS" and integer(s.bossIndex,1,1000) and s.zoneMapId==nil and not s.gameWaypoint then return true end
        if s.gameWaypoint==true and integer(s.questId,1,2147483647) then return s.zoneMapId==nil or integer(s.zoneMapId,1,2147483647) end
        return adaptive[s.action] and s.zoneMapId==nil and not s.gameWaypoint or false
    end
    return integer(s.zoneMapId,1,2147483647) and finite(s.x) and finite(s.y) and s.x>=0 and s.x<=max and s.y>=0 and s.y<=max
end
local function validate(g,old)
    assert(type(g)=="table" and type(g.id)=="string" and #g.id<=200 and g.id~="" and not g.id:find("[%c|]"),"Invalid guide ID")
    assert(type(g.title)=="string" and g.title~="" and #g.title<=2000,"Invalid title")
    assert(array(g.steps,20000) and #g.steps>0,"Invalid step array")
    assert(g.faction==nil or g.faction=="Alliance" or g.faction=="Horde" or g.faction=="Both","Invalid faction")
    for _,k in ipairs({"category","nextGuideId","kind","pack","purpose"}) do assert(g[k]==nil or type(g[k])=="string","Invalid "..k) end
    assert(g.minLevel==nil or integer(g.minLevel,1,255),"Invalid minimum level")
    assert(g.maxLevel==nil or integer(g.maxLevel,g.minLevel or 1,255),"Invalid maximum level")
    local choices={}
    if g.choices~=nil then
        assert(array(g.choices,100),"Invalid choices")
        local groups={}
        for _,c in ipairs(g.choices) do
            assert(type(c)=="table" and type(c.group)=="string" and not groups[c.group] and array(c.options,100) and #c.options>0,"Invalid choice group")
            groups[c.group]=true
            for _,o in ipairs(c.options) do assert(type(o)=="table" and type(o.id)=="string" and not choices[o.id],"Invalid choice option"); choices[o.id]=true end
        end
    end
    for i,s in ipairs(g.steps) do
        local function check(ok,msg) if not ok then error("Step "..i..": "..msg,2) end end
        check(type(s)=="table" and actions[s.action],"invalid action")
        check(s.stepId==nil or (type(s.stepId)=="string" and #s.stepId>0 and #s.stepId<=200),"invalid stable step ID")
        local quest=s.action=="ACCEPT" or s.action=="COMPLETE" or s.action=="TURNIN"
        check(not quest or integer(s.questId,1,2147483647),"invalid quest ID")
        check(s.questId==nil or integer(s.questId,0,2147483647),"invalid quest ID")
        local unit=s.coordUnit or "percent"; check(unit=="percent" or unit=="normalized","invalid coordinate unit")
        local max=unit=="percent" and 100 or 1
        if s.bossIndex~=nil then check(s.action=="BOSS" and g.kind=="walkthrough" and type(g.bosses)=="table" and integer(s.bossIndex,1,#g.bosses),"invalid walkthrough boss") end
        check(E:ValidateWaypoint(s),"invalid map or coordinates")
        check(s.stageTarget==nil or (integer(s.stageTarget,1,1000) and type(s.skillName)=="string" and #s.skillName>0),"invalid stage target")
        check(s.oneTime==nil or type(s.oneTime)=="boolean","invalid one-time marker")
        check(s.recipeId==nil or integer(s.recipeId,1,2147483647),"invalid recipe ID")
        if adaptive[s.action] then
            if s.action=="LEARN_PROFESSION" or s.action=="TRAIN_RANK" or s.action=="SKILL_TARGET" or s.action=="GATHER_LOOP" then check(type(s.skillName)=="string" and #s.skillName>0,"missing skill name") end
            if s.action=="SKILL_TARGET" or s.action=="GATHER_LOOP" then check(integer(s.skillTarget,1,1000),"invalid skill target") end
            if s.action=="TRAIN_RANK" then check(integer(s.skillCap,1,1000),"invalid skill cap") end
            if s.action=="GATHER" or s.action=="CRAFT" or s.action=="HANDIN" then check(integer(s.itemId,1,2147483647),"missing item ID") end
            if s.action=="HANDIN" then check(integer(s.questId,1,2147483647),"missing hand-in quest") end
            if s.loopStart~=nil then check(integer(s.loopStart,1,i),"invalid loop start") end
            if s.eventQuests~=nil then check(array(s.eventQuests,100) and #s.eventQuests>0,"invalid event quests");for _,q in ipairs(s.eventQuests) do check(integer(q,1,2147483647),"invalid event quest") end end
        end
        for _,k in ipairs({"note","title","objective","warn","hearth","dungeon","itemName","objectiveType","objectName"}) do check(s[k]==nil or type(s[k])=="string","invalid "..k) end
        for _,k in ipairs({"level","minLevel","itemId","count","objectiveSlot","reward","gossipOptionId","groupSize","item","object","minSkill"}) do check(s[k]==nil or integer(s[k],1,2147483647),"invalid "..k) end
        for _,k in ipairs({"class","race","faction","choice"}) do
            local v=s[k]
            if v~=nil then
                local list=type(v)=="table" and v or {v}; check(array(list,100) and #list>0,"invalid "..k)
                for _,val in ipairs(list) do check(type(val)=="string" and (k~="choice" or choices[val]),"invalid "..k) end
            end
        end
        for _,k in ipairs({"pre","excl"}) do if s[k]~=nil then check(array(s[k],1000),"invalid "..k); for _,q in ipairs(s[k]) do check(integer(q,1,2147483647),"invalid prerequisite ID") end end end
        for _,k in ipairs({"optional","gameWaypoint"}) do check(s[k]==nil or type(s[k])=="boolean","invalid "..k) end
        check(s.radius==nil or (finite(s.radius) and s.radius>=0),"invalid radius")
        if s.rep~=nil then check(type(s.rep)=="table" and integer(s.rep.factionId or s.rep[1],1,2147483647),"invalid reputation") end
        if s.vendor~=nil then check(type(s.vendor)=="table","invalid vendor") end
        if s.rewardByClass~=nil then check(type(s.rewardByClass)=="table","invalid rewards"); for k,v in pairs(s.rewardByClass) do check(type(k)=="string" and integer(v,1,100),"invalid class reward") end end
        check(s.preNeed==nil or (s.pre and integer(s.preNeed,0,#s.pre)),"invalid prerequisite count")
        check(old or s.action~="GRIND" or s.level~=nil,"GRIND requires level")
        check(old or s.action~="BUY" or s.itemId~=nil,"BUY requires item ID")
        check((s.action~="ACQUIRE" and s.action~="EQUIP") or integer(s.itemId,1,2147483647),"item action requires item ID")
        check(s.action~="ATTUNE" or integer(s.questId,1,2147483647),"ATTUNE requires quest ID")
        check(s.action~="REPUTATION" or (integer(s.factionId,1,2147483647) and (s.standing==nil or integer(s.standing,1,8))),"invalid reputation target")
        check(s.instanceId==nil or integer(s.instanceId,1,2147483647),"invalid instance ID")
    end
    return g
end
-- The same typed text for other shared things (challenge definitions):
-- encode(value) -> text, decode(text) -> value (errors on bad input), checksum(text).
E.ShareCodec={encode=encode,decode=decode,checksum=checksum}
function E:CopyRouteData(data) return decode(encode(data)) end
function E:ValidateRouteData(g) local ok,res=pcall(validate,g,false); if ok then return true end; return false,tostring(res) end
function E:ExportGuideToString(g)
    local ok,res=pcall(function() validate(g,false); local body=encode(g); return "AG2:"..checksum(body)..":"..body end)
    if ok then return res end; return nil,tostring(res)
end
function E:ParseGuideString(raw)
    if type(raw)~="string" or #raw>MAX_BYTES+32 then return nil,"Invalid or oversized guide string" end
    raw=raw:gsub("^%s+","") -- AG2 payload can end in literal whitespace; do not trim it.
    local ok,res=pcall(function()
        if raw:sub(1,4)=="AG2:" then
            local sum,body=raw:match("^AG2:(%x%x%x%x%x%x%x%x):(.*)$")
            assert(sum and checksum(body)==sum:lower(),"Invalid AG2 checksum")
            return validate(decode(body),false)
        end
        local g,err=legacy(self,raw); assert(g,err); return validate(g,true)
    end)
    if ok then return res end; return nil,tostring(res)
end
function E:ExportGuideToLua(g)
    local function literal(v,d)
        if type(v)=="string" then return ("%q"):format(v) end
        -- Every number exactly (9.0, 9039): tostring keeps 14 digits only.
        if type(v)=="number" then local s=tostring(v); if tonumber(s)~=v then s=("%.17g"):format(v) end; return s end
        if type(v)~="table" then return tostring(v) end
        local keys={}; for k in pairs(v) do keys[#keys+1]=k end
        table.sort(keys,function(a,b) if type(a)==type(b) then return a<b end return type(a)<type(b) end)
        local out={"{"}; for _,k in ipairs(keys) do out[#out+1]=string.rep("  ",d+1).."["..literal(k,d+1).."] = "..literal(v[k],d+1).."," end
        out[#out+1]=string.rep("  ",d).."}"; return table.concat(out,"\n")
    end
    local ok,res=pcall(function() validate(g,false); return "AetherGuide:RegisterGuide("..literal(self:CopyRouteData(g),0)..")" end)
    if ok then return res end; return nil,tostring(res)
end
