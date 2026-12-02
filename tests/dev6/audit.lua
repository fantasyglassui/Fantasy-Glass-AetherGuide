-- Offline evidence, not a live quest-database verifier. Can run after regression setup.
local E=AetherGuide
local out=assert(io.open(AUDIT_PATH,"w"))
local function clean(s) return tostring(s or ""):gsub("[\t\r\n]"," ") end
local function row(...) local t={...}; for i=1,#t do t[i]=clean(t[i]) end; out:write(table.concat(t,"\t"),"\n") end
row("guide_id","step","finding","detail")
local counts={}
local function issue(g,i,kind,detail) counts[kind]=(counts[kind] or 0)+1; row(g.id,i,kind,detail) end
local function compatible(a,b)
    for _,k in ipairs({"class","race","faction","choice"}) do
        if a[k] and b[k] then
            local left=type(a[k])=="table" and a[k] or {a[k]}
            local right=type(b[k])=="table" and b[k] or {b[k]}
            local found=false; for _,x in ipairs(left) do for _,y in ipairs(right) do if x==y then found=true end end end
            if not found then return false end
        end
    end
    return true
end
local guides,steps=0,0
for _,g in ipairs(E:GetOrderedGuides()) do
    if g.id~="dev_test" and g.id~="hc_test" and g.id~="accept_test" then
        guides=guides+1; steps=steps+#g.steps
        local seen={}; local accepts={}; local turns={}
        for i,s in ipairs(g.steps) do
            if s.questId and s.action=="ACCEPT" then accepts[s.questId]=accepts[s.questId] or {}; accepts[s.questId][#accepts[s.questId]+1]={i=i,s=s} end
            if s.questId and s.action=="TURNIN" then turns[s.questId]=turns[s.questId] or {}; turns[s.questId][#turns[s.questId]+1]={i=i,s=s} end
        end
        for i,s in ipairs(g.steps) do
            if s.zoneMapId and s.x and s.y and (s.x<=1 or s.y<=1) then issue(g,i,"EDGE_COORDINATE",("map %d: %s,%s; verify authored percent position"):format(s.zoneMapId,s.x,s.y)) end
            if s.gameWaypoint then issue(g,i,"GAME_WAYPOINT","Verify server returns correct map and normalized position for quest "..tostring(s.questId)) end
            if s.action=="ACCEPT" and s.pre then
                for _,q in ipairs(s.pre) do
                    local earlier,later=false,false
                    for _,t in ipairs(turns[q] or {}) do if compatible(s,t.s) then if t.i<i then earlier=true else later=true end end end
                    if not earlier then issue(g,i,later and "PREREQUISITE_LATER" or "PREREQUISITE_EXTERNAL",("quest %s needs %s; check choice/class and prior route"):format(s.questId,q)) end
                end
            end
            if (s.action=="TURNIN" or s.action=="COMPLETE") and s.questId then
                local prior=false
                for _,a in ipairs(accepts[s.questId] or {}) do if a.i<i and compatible(s,a.s) then prior=true; break end end
                if not prior then issue(g,i,"PICKUP_EXTERNAL_OR_LATER","Quest "..s.questId.."; verify earlier route or alternate pickup") end
            end
            if s.warn and g.category=="Hardcore-safe route (12-60)" then issue(g,i,"HARDCORE_WARNING","Verify route risk: "..s.warn) end
        end
        if g.nextGuideId then local n=E:GetGuide(g.nextGuideId); if not n or (n.faction~=g.faction and n.faction~="Both") then issue(g,0,"CHAIN_LINK",g.nextGuideId) end end
    end
end
out:close()
print("Campaign/starter audit:",guides,steps)
local keys={}; for k in pairs(counts) do keys[#keys+1]=k end; table.sort(keys); for _,k in ipairs(keys) do print(k,counts[k]) end
