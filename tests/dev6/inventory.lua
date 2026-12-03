local E=AetherGuide
local f=assert(io.open(AUDIT_PATH..".steps.tsv","w"))
local function join(t) local out={}; for _,v in ipairs(type(t)=="table" and t or {t}) do out[#out+1]=tostring(v) end; return table.concat(out,",") end
local function row(t) for i=1,17 do t[i]=tostring(t[i] or ""):gsub("[\t\r\n]"," ") end; f:write(table.concat(t,"\t"),"\n") end
row({"guide_id","step","faction","action","quest_id","map_id","x","y","unit","game_waypoint","min_level","pre","pre_need","objective","objective_slot","note","class"})
for _,g in ipairs(E:GetOrderedGuides()) do for i,s in ipairs(g.steps) do
    row({g.id,i,g.faction,s.action,s.questId,s.zoneMapId,s.x,s.y,s.coordUnit or "percent",s.gameWaypoint and "yes" or "",s.minLevel,join(s.pre),s.preNeed,s.objective,s.objectiveSlot,s.note,join(s.class)})
end end
f:close()
