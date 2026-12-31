-- Comparisons are local previews. No swap, training, respec or equipment action.
local E=AetherGuide
local T=E.ConnectedTrip
local B=T.town
local function ids(s)
    if not s or not s:match("^%d[%d,]*$") or s:find(",,") or s:sub(-1)=="," then return end
    local out={}
    for n in s:gmatch("%d+") do
        local id=tonumber(n)
        if #out==12 or not B.Int(id,9999999) or id==0 then return end
        out[#out+1]=id
    end
    return out
end
B.commands.gear=function(p,a)
    local left,right=a:match("^(%S+) +(%S+)$")
    local x,y=ids(left),ids(right)
    if not x or not y or #x~=#y then return false end
    p.sets={x,y}
    return true,"townCharacter"
end
local function item(id,class,level)
    local info=E.Gear.ItemFacts(id)
    local read=C_Item and C_Item.GetItemStats or GetItemStats
    if not info or not info.name or not read or E:CanClassUseItem(id,class,level)~=true then return end
    local ok,stats=pcall(read,id)
    if not ok or type(stats)~="table" or not next(stats) then return end
    local eligibility=E.Gear:Eligible(id)
    if not eligibility or eligibility.ok==false then return end
    return info.equipLoc,stats,eligibility.ok
end
function B.CompareSets(sets,class,level,read)
    if type(sets)~="table" or not class or not level then return end
    local base=E:ClassStatWeights(class)
    local heal=E.GearProfiles.Preset(base,"healer")
    local out={leveling={0,0},healing={0,0},delta={}}
    local slots={}
    for i=1,2 do
        if type(sets[i])~="table" or #sets[i]==0 or #sets[i]>12 then return end
        local seen={}
        for _,id in ipairs(sets[i]) do
            if not B.Int(id,9999999) or id==0 then return end
            local slot,stats,ok=(read or item)(id,class,level)
            if slot=="INVTYPE_ROBE" then slot="INVTYPE_CHEST" end
            if not slot or seen[slot] or ok==false or type(stats)~="table" then return end
            if slot:find("WEAPON") or slot=="INVTYPE_SHIELD" or slot=="INVTYPE_HOLDABLE" then return end
            if not ok then out.verify=true end
            seen[slot]=true
            slots[slot]=(slots[slot] or 0)+(i==1 and 1 or -1)
            for k,v in pairs(stats) do
                v=E.Plain(v)
                if type(k)~="string" or type(v)~="number" or not (math.abs(v)<1000000) then return end
                out.leveling[i]=out.leveling[i]+v*(base[k] or 0)
                out.healing[i]=out.healing[i]+v*(heal[k] or 0)
                out.delta[k]=(out.delta[k] or 0)+v*(i==2 and 1 or -1)
            end
        end
    end
    for _,diff in pairs(slots) do if diff~=0 then return end end
    return out
end
local function compare(p,row)
    row("Compare two armor sets   /   /ag journey trip gear IDS_A IDS_B",B.Input("gear"))
    row("Use comma-separated item IDs. Match slots once per side.")
    if not p.sets then return end
    local _,class=UnitClass("player")
    local result=B.CompareSets(p.sets,E.Plain(class),E.Plain(UnitLevel("player")))
    if not result then row("Check item data, matching slots and eligibility before comparing.");return end
    row("A   "..table.concat(p.sets[1],", ").."     B   "..table.concat(p.sets[2],", "))
    if result.verify then row("Preview only. Verify proficiency and class restrictions.") end
    for _,role in ipairs({"leveling","healing"}) do
        local a,b=unpack(result[role])
        row(("%s   /   A %.2f   B %.2f   /   %s"):format(role,a,b,
            math.abs(b-a)<.005 and "Tied" or (a>b and "A leads" or "B leads")))
    end
    local keys={}
    for k,v in pairs(result.delta) do if v~=0 then keys[#keys+1]=k end end
    table.sort(keys)
    for _,k in ipairs(keys) do
        row(("B versus A   /   %s   %+.1f"):format(_G[k] or k:gsub("ITEM_MOD_",""):gsub("_SHORT",""),result.delta[k]))
    end
    row("Class and healing presets only. Review set bonuses, effects and unique items separately.")
    row("Refresh after item data loads",function() return "townCharacter" end)
end
local function plan(b)
    if not b or type(b.picks)~="table" or #b.picks==0 or #b.picks>51 then return end
    local list={}
    for i,k in ipairs(b.picks) do
        if not B.Text(k,100) then return end
        list[i]=E.TalentPlanner.LevelOf(i)..". "..k
    end
    return table.concat(list,"\n")
end
B.BuildText=plan
local function academy(what)
    return function() E.ClassAcademy:Run(what);return true end
end
B.Page("townCharacter",function(p,row)
    local L=E.ClassAcademy
    local ct=E.ClassTimeline
    local builds=E.TalentOrder:Builds() or {}
    local abilities,cd=ct:Rows(true)
    local waiting,nextUp=ct.Split(abilities or {},L.Level())
    row(E.LevelingProfiles:Current().name.."   /   Level "..L.Level().."   /   Profile unchanged")
    row(nextUp and ("Next at "..nextUp.level.."   /   "..ct.RowText(nextUp,cd)) or "Review your class timeline")
    if #waiting>0 then row("Check with trainer   /   "..ct.RowText(waiting[1],cd)) end
    row("Training and protected gold",function() return "tripFunds" end)
    row("Abilities and ranks",academy("timeline"))
    row("Class resources",academy("resources"))
    local lesson=L:Recommended()[1]
    if lesson then row("Academy   /   "..lesson.lesson.title,function() L:Open(lesson.lesson.id,1);return true end) end
    compare(p,row)
    local tp=E.TalentPlanner
    local chosen=tp:Target("",true)
    row("Point order   /   "..(chosen and chosen.name or "Choose a build to preview"))
    local list={}
    if tp:Plan() then list[1]=tp:Target("plan",true) end
    for _,b in ipairs(builds) do list[#list+1]=b end
    for _,b in ipairs(list) do
        local alt=b
        local diff
        for i,k in ipairs(alt.picks or {}) do
            if not chosen or chosen.picks[i]~=k then diff=tp.LevelOf(i);break end
        end
        if not diff and chosen and #chosen.picks>#alt.picks then diff=tp.LevelOf(#alt.picks+1) end
        row((alt.name or alt.id).."   /   "..(diff and ("Differs at level "..diff) or "Matches through this plan"),academy("sim "..alt.id))
        if E.OpenCopyText and plan(alt) then
            row("Copy point order   /   "..alt.name,function()
                E.OpenCopyText(alt.name,plan(alt))
                return true
            end)
        end
    end
    row("Edit a personal plan",academy("plan"))
    row("/ag academy plan add NAME   /   /ag academy plan undo")
end)
