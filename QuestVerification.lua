-- Opt-in observations only. Saved locally, no collection of account details or network sharing.
local E=AetherGuide
local L=E.L or setmetatable({}, { __index = function(_, k) return k end })
local V={}; E.QuestVerification=V
local function data()
    if not AetherGuideDB then return nil end
    AetherGuideDB.questVerification=AetherGuideDB.questVerification or {maps={},observations={}}
    return AetherGuideDB.questVerification
end
function V:CaptureMaps()
    local d=data(); if not d then return 0 end
    local n=0
    for _,g in pairs(E:GetAllGuides()) do for _,s in ipairs(g.steps) do
        local m=s.zoneMapId
        if m and not d.maps[m] and C_Map and C_Map.GetMapInfo then
            local ok,info=pcall(C_Map.GetMapInfo,m)
            if ok and info and info.name then d.maps[m]=info.name; n=n+1 end
        end
    end end
    return n
end
function V:CaptureActive()
    local d=data(); local s,i,g=E:GetActiveStep(); if not d or not s or not s.questId or s.questId<=0 then return nil,"No quest step selected." end
    local q=s.questId; local title, map,x,y
    if C_QuestLog and C_QuestLog.GetTitleForQuestID then local ok,v=pcall(C_QuestLog.GetTitleForQuestID,q); if ok then title=v end end
    if C_QuestLog and C_QuestLog.GetNextWaypoint then
        local ok,m,a,b=pcall(C_QuestLog.GetNextWaypoint,q)
        if ok and type(m)=="number" and m>0 and type(a)=="number" and type(b)=="number" and a>=0 and a<=1 and b>=0 and b<=1 then map,x,y=m,a,b end
    end
    local build=GetBuildInfo and select(2,GetBuildInfo()) or "unknown"
    local record={questId=q,guideId=g.id,step=i,action=s.action,title=title,mapId=map,x=x,y=y,coordUnit="normalized",build=build,source="C_QuestLog.GetNextWaypoint"}
    -- 9.0 (9109): the step's content then, so a later change to the step marks this to check again.
    if E.StepContentFingerprint then local ok,fp=pcall(E.StepContentFingerprint,E,s); if ok then record.content=fp end end
    -- Only the returned server point, never a fallback authored coordinate.
    d.observations[g.id..":"..i]=record
    if map and C_Map and C_Map.GetMapInfo then local ok,info=pcall(C_Map.GetMapInfo,map); if ok and info and info.name then d.maps[map]=info.name end end
    return record
end
E:RegisterSlash("verifyquest",function(rest)
    local d=data(); if not d then return end
    if rest=="maps" then AetherGuide.Out("AetherGuide: captured "..V:CaptureMaps().." new map names from loaded routes.")
    elseif rest=="export" then if E.OpenVerificationExport then E.OpenVerificationExport(V:Export()) end
    elseif rest=="clear" then d.observations={}; d.maps={}; E:Print(L["verification observations cleared."])
    else local v,err=V:CaptureActive(); if not v then AetherGuide.Out("AetherGuide: "..err) else AetherGuide.Out("AetherGuide: saved quest "..v.questId..(v.mapId and (" waypoint "..v.mapId.." "..v.x..", "..v.y) or " (no live waypoint returned).")) end end
end,"capture active quest waypoint locally; maps collects map IDs; clear resets observations",true)

function V:Export()
    local d=data(); if not d then return "" end
    local function clean(v) return tostring(v or ""):gsub("[\t\r\n]"," ") end
    local rows={"kind\tmapId\tmapName\tquestId\tguideId\tstep\taction\tx\ty\tbuild\ttitle"}
    local function add(values) for i=1,11 do values[i]=clean(values[i]) end; rows[#rows+1]=table.concat(values,"\t") end
    local keys={}; for id in pairs(d.maps) do keys[#keys+1]=id end; table.sort(keys)
    for _,id in ipairs(keys) do add({"MAP",id,d.maps[id]}) end
    keys={}; for id in pairs(d.observations) do keys[#keys+1]=id end; table.sort(keys)
    for _,id in ipairs(keys) do local v=d.observations[id]; add({"OBS",v.mapId,d.maps[v.mapId or 0],v.questId,v.guideId,v.step,v.action,v.x and v.x*100,v.y and v.y*100,v.build,v.title}) end
    return table.concat(rows,"\n")
end
