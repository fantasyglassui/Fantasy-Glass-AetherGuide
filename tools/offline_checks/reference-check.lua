-- Compare the loaded addon to the pinned numeric reference extracts.
local dir=(arg and arg[1]) or "../DevelopmentChecks/references"
local function fields(line)
 local result={}
 for v in (line.."\t"):gmatch("(.-)\t") do result[#result+1]=v end
 return result
end
local function numbers(text)
 local result={}
 for v in text:gmatch("[^,]+") do result[#result+1]=assert(tonumber(v)) end
 return result
end
-- Read the twelve-column source ledger, including quoted reagent lists.
local function csv(line)
 local result,field,quoted={}, {},false
 local i=1
 while i<=#line do
  local c=line:sub(i,i)
  if c=='"' then
   if quoted and line:sub(i+1,i+1)=='"' then field[#field+1]='"';i=i+1
   else quoted=not quoted end
  elseif c=="," and not quoted then
   result[#result+1]=table.concat(field);field={}
  else field[#field+1]=c end
  i=i+1
 end
 assert(not quoted);result[#result+1]=table.concat(field);return result
end
local recipes={}
for line in io.lines(dir.."/../CraftingSources.csv") do
 local row=csv(line:gsub("\r$",""))
 if row[1]~="profession" then
  local skill=row[1];recipes[skill]=recipes[skill] or {}
  recipes[skill][#recipes[skill]+1]={start=tonumber(row[2]),target=tonumber(row[3]),spell=tonumber(row[4]),
      name=row[5],reagents=row[10]}
 end
end
local craftGuides,recipeStages=0,0
local function checkCraft(g,skill)
 local index,rank=1,1
 local stages=assert(recipes[skill])
 for _,s in ipairs(g.steps) do
  if s.action=="SKILL_TARGET" then
   local r=assert(stages[index],g.id)
   assert(r.start<=rank and rank<s.skillTarget and s.skillTarget<=r.target,g.id)
   assert(s.recipeId==r.spell and s.note:find("Make "..r.name.." until",1,true),g.id)
   assert(s.note:find("Each craft uses "..r.reagents..".",1,true),g.id)
   rank=s.skillTarget
   if rank==r.target then
    index=index+1;recipeStages=recipeStages+1
    if stages[index] then assert(stages[index].start==rank) end
   end
  end
 end
 assert(rank==300 and index==#stages+1,g.id);craftGuides=craftGuides+1
end
local refs={}
for line in io.lines(dir.."/EncounterIDs.tsv") do
 local r=fields(line);local id=tonumber(r[1]);refs[id]=refs[id] or {}
 refs[id][r[2]:lower():gsub("[^%w]","")]=numbers(r[3])
end
local aliases={Gelihast="Geilhast",["Kirtonos the Herald"]="Kirtonos",["Ras Frostwhisper"]="Ras Frostwhisperer"}
local total,alternates=0,0
AetherGuide={API_VERSION=1,RegisterModule=function() end}
function AetherGuide:RegisterGuide(g)
 local skill=g.id:match("^professions_crafting_(%a+)$") or (g.id=="professions_cooking_fish" and "cooking")
 if skill then checkCraft(g,skill) end
 if g.kind~="walkthrough" then return end
 local from=assert(refs[g.instanceId])
 for _,b in ipairs(g.bosses) do
  local key=b.encounterName or aliases[b.name] or b.name
  local ids=from[key:lower():gsub("[^%w]","")]
  if ids then
   assert(ids[1]==b.encounterId,key)
   assert(#ids==1+#(b.alternateEncounterIds or {}),key)
   for j=2,#ids do assert(ids[j]==b.alternateEncounterIds[j-1],key) end
   total=total+1;alternates=alternates+#ids-1
  else assert(not b.encounterId and b.npcId,key) end
 end
end
function AetherGuide:AddModuleChunk(_,name,src)
 if src:find("AetherGuide:RegisterGuide(",1,true) or name=="DungeonFloorData.lua" then
  assert((loadstring or load)(src,"@"..name))()
 end
end
local mod="../AetherGuide_Content/Modules/"
dofile(mod.."AetherGuide_DungeonsAndClasses.lua")
-- Built releases bundle the floor data inside AetherGuide_DungeonsAndClasses.
local floorFile = io.open(mod.."AetherGuide_DungeonFloorData.lua") if floorFile then floorFile:close() dofile(mod.."AetherGuide_DungeonFloorData.lua") end
dofile(mod.."AetherGuide_Professions.lua")
assert(craftGuides==7 and recipeStages==65)
print("65 recipe stages matched the source ledger for spell, rank interval and per-craft materials")
assert(total==221 and alternates==29)
local labels={["Infurnus"]="Magmatus",["Handler Ashka"]="War Handler Ashka",["The Butcher"]="The Baron",
              ["Overseer Mugg"]="Overlord Mugg",["Mana Elemental"]="Arcanic Enigma"}
local route,byFloor
local variantsByInstance={}
local paths,stops,points,routes,worst=0,0,0,0,0
local function checkCounts()
 for _,v in pairs(byFloor or {}) do
  assert(v.p==#v.floor.paths and v.s==#v.floor.stops,"unmatched geometry on "..v.floor.name)
 end
end
local function square(x) return x*x end
local function gap(x,y,a,b,c,d)
 local dx,dy=c-a,d-b
 local length=dx*dx+dy*dy
 local t=length>0 and math.max(0,math.min(1,((x-a)*dx+(y-b)*dy)/length)) or 0
 return square(x-a-t*dx)+square(y-b-t*dy)
end
for line in io.lines(dir.."/Floors.tsv") do
 local r=fields(line)
 if r[1]=="route" then
  checkCounts();routes=routes+1
  local instance=tonumber(r[2])
  variantsByInstance[instance]=(variantsByInstance[instance] or 0)+1
  route=assert(AetherGuide.DungeonFloors[instance][variantsByInstance[instance]])
  assert(route.approximate==(r[6]:match("^Approximate")~=nil))
  byFloor={};for _,f in ipairs(route.floors) do byFloor[f.id]={floor=f,p=0,s=0} end
 elseif r[1]=="floor" then
  local v=byFloor[tonumber(r[2])]
  if v then assert(v.floor.name==r[3]) end
 elseif r[1]=="path" then
  local v=assert(byFloor[tonumber(r[2])],route.name.." floor "..r[2]);v.p=v.p+1
  local p=assert(v.floor.paths[v.p]);local xy=numbers(r[4]);assert(p[1]==r[3])
  assert(math.abs(xy[1]*1000-p[2])<=0.501 and math.abs(xy[2]*1000-p[3])<=0.501)
  assert(math.abs(xy[#xy-1]*1000-p[#p-1])<=0.501 and math.abs(xy[#xy]*1000-p[#p])<=0.501)
  for i=1,#xy,2 do
   local dist=math.huge
   for j=2,#p-2,2 do dist=math.min(dist,gap(xy[i],xy[i+1],p[j]/1000,p[j+1]/1000,p[j+2]/1000,p[j+3]/1000)) end
   worst=math.max(worst,math.sqrt(dist));points=points+1
  end
  paths=paths+1
 elseif r[1]=="stop" then
  local v=assert(byFloor[tonumber(r[2])]);v.s=v.s+1
  local stop=assert(v.floor.stops[v.s])
  assert(stop[1]==(labels[r[4]] or r[4]) and stop[2]==r[3],r[4])
  assert(math.abs(tonumber(r[5])*1000-stop[3])<=0.501 and math.abs(tonumber(r[6])*1000-stop[4])<=0.501)
  stops=stops+1
 end
end
checkCounts()
assert(routes==38 and paths==127 and stops==297 and worst<0.0025+0.000708)
print(("%d encounter identities and %d variants matched the client extract"):format(total,alternates))
print(("%d routes, %d paths, %d stops and %d source vertices compared; largest point-to-path deviation %.6f normalized map units"):format(routes,paths,stops,points,worst))
