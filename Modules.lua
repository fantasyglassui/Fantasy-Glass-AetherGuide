-- AetherGuide/Modules.lua
-- Modules: parts of AetherGuide that used to be add-on folders of their own.
--
-- AetherGuide used to come as many folders (AetherGuide_Terrain01-08,
-- AetherGuide_NPC, AetherGuide_Campaign_Speed, a folder per guide pack...).
-- Now the free add-on is one folder and everything you buy is one more,
-- AetherGuide_Content. Each former folder is a module inside one of them:
--
--   AetherGuide:RegisterModule({ name = "AetherGuide_Terrain01", title = "...",
--       loadOnDemand = true, deps = { "AetherGuide_Campaign" },
--       meta = { Version = "3.0.4", ["X-Part-Of"] = "AetherGuide", ... } })
--   AetherGuide:AddModuleChunk("AetherGuide_Terrain01", "Map1411.lua", [==[ ...source... ]==])
--
-- A load-on-demand module keeps its files as text until something loads it,
-- so logging in doesn't pay for data you don't use; loading runs them in
-- order and lets the text go. A module that isn't load-on-demand runs its
-- chunks as soon as they're added.
--
-- AetherGuide.AddOns works like the game's C_AddOns, with the modules mixed
-- in as if they were add-ons: the engine's files say
--   local C_AddOns = AetherGuide.AddOns
-- and keep calling C_AddOns.LoadAddOn("AetherGuide_Campaign_Speed") and the
-- rest as before. Names that aren't modules go to the game's C_AddOns.
local Engine = AetherGuide
if not Engine then return end

local modules, order = {}, {}
Engine.modules = modules
Engine.moduleOrder = order

local function Game() return _G.C_AddOns end

local function clock() return debugprofilestop and debugprofilestop() or (GetTime and GetTime()*1000) or 0 end
local function fail(self,m,why)
    m.state="failed";m.loaded=false;m.ran=false;m.lastError=tostring(why);m.errors=(m.errors or 0)+1
    if self.ReportError then pcall(self.ReportError,self,"module "..m.name,m.lastError) end
    return false,m.lastError
end
function Engine:RegisterModule(def)
    assert(type(def)=="table" and type(def.name)=="string" and def.name~="","invalid module")
    if modules[def.name] then error("Duplicate module: "..def.name) end
    local m={name=def.name,title=def.title or def.name,notes=def.notes,meta=def.meta or {},deps=def.deps or {},chunks={},sourceBytes=0,state="registered",loadOnDemand=not not def.loadOnDemand}
    modules[m.name]=m;order[#order+1]=m.name
    -- The only eager bundled module is the starter marker; actual files are in the TOC.
    if not m.loadOnDemand then m.state="ready";m.loaded=true;m.ran=true end
    return m
end
function Engine:AddModuleChunk(name,chunkName,src)
    local m=assert(modules[name],"unregistered module")
    assert(type(chunkName)=="string" and type(src)=="string","invalid chunk")
    assert(m.state=="registered","module chunks must be registered before loading")
    for _,c in ipairs(m.chunks) do assert(c[1]~=chunkName,"duplicate module chunk") end
    m.chunks[#m.chunks+1]={chunkName,src};m.sourceBytes=m.sourceBytes+#src
end
function Engine:GetModule(name) return modules[name] end
-- 9.0 (9288) Pack dependency manifests. A data pack's TOC says which
-- revision it is and which revisions of other reference packs it needs:
--   ## X-AetherGuide-Revision: 3
--   ## X-AetherGuide-Requires: AetherGuide_NPC>=2, AetherGuide_QuestNames
-- (build_modules.py copies both into the module's meta). A pack whose
-- needs aren't met isn't loaded ("INCOMPATIBLE_PACK: ..."), so data from
-- two packs that don't fit together is never mixed. A pack with no revision
-- line counts as revision 0. tools/pack_requires.py checks the same outside
-- the game.
-- "A>=2, B" into { { name = "A", min = 2 }, { name = "B", min = 0 } }, or nil and why. Pure.
function Engine.ParsePackRequires(text)
    local out = {}
    if text == nil then return out end
    for part in (tostring(text) .. ","):gmatch("([^,]*),") do
        part = part:gsub("^%s+", ""):gsub("%s+$", "")
        if part ~= "" then
            local name, min = part:match("^([%w_]+)%s*>=%s*(%d+)$")
            if not name then name = part:match("^([%w_]+)$"); min = 0 end
            if not name then return nil, "can't read '" .. part .. "'" end
            out[#out + 1] = { name = name, min = tonumber(min) }
        end
    end
    return out
end
-- A pack's revision: a whole number from its meta, 0 without one, nil when it isn't there at all.
function Engine:PackRevision(name)
    local m = modules[name]
    local v
    if m then v = m.meta["X-AetherGuide-Revision"]
    else
        local A = self.AddOns
        local info = A and A.GetAddOnMetadata and A.GetAddOnMetadata(name, "Title")
        if info == nil then return nil end
        v = A.GetAddOnMetadata(name, "X-AetherGuide-Revision")
    end
    return tonumber(v) or 0
end
-- Why a module can't go in next to the packs that are there, or nil.
function Engine:PackRequirementProblem(m)
    local list, err = Engine.ParsePackRequires(m.meta and m.meta["X-AetherGuide-Requires"])
    if not list then return "X-AetherGuide-Requires: " .. err end
    for _, r in ipairs(list) do
        local rev = self:PackRevision(r.name)
        if rev == nil then return r.name .. " is not installed" end
        if rev < r.min then return ("%s is revision %d, needs %d or later"):format(r.name, rev, r.min) end
    end
    return nil
end
-- Preflight dependencies before preparing the first batch. A malformed
-- dependency graph must not leave half-prepared modules in the queue.
function Engine:ModuleProblem(m,visiting,checked)
    if not m then return "MISSING_MODULE" end
    visiting,checked=visiting or {},checked or {}
    if visiting[m] then return "CIRCULAR: "..m.name end
    if checked[m] or m.state=="ready" then return end
    if m.state=="failed" then return m.lastError end
    local min=m.meta["X-AetherGuide-MinEngine"]
    if min and (not tonumber(min) or tonumber(min)>(self.ENGINE_VERSION or 0)) then return "INCOMPATIBLE_ENGINE" end
    local why=self:PackRequirementProblem(m)
    if why then return "INCOMPATIBLE_PACK: "..why end
    visiting[m]=true
    for _,dep in ipairs(m.deps) do
        local err=self:ModuleProblem(modules[dep],visiting,checked)
        if err then return "DEPENDENCY "..dep..": "..err end
    end
    visiting[m],checked[m]=nil,true
end

-- Generated reference tables have no registrations or callbacks. Prepare them
-- outside the live registry, then publish only the fields owned by that pack.
-- Other modules, including Experimental, keep the full transaction below.
local projections={
    AetherGuide_NPC="npcs", AetherGuide_Services="services", AetherGuide_Risk="risks",
    AetherGuide_Transport="transport", AetherGuide_QuestFacts="QuestFactsData",
    AetherGuide_Guidance="GuidanceData", AetherGuide_VendorItems="VendorItemsData",
    AetherGuide_Rewards="EndgameRewardCandidates", AetherGuide_QuestNames="questNames",
}
local function projection(m)
    if m.meta["X-AetherGuide-Data"]~="1" or #m.deps>0 then return end
    return projections[m.name] or (m.name:match("^AetherGuide_Terrain0[1-8]$") and "terrain")
end

local function prepare(self,m,a,i,compile)
    local c=m.chunks[i]
    local fn,why=compile("local AetherGuide=...\n"..c[2],"@"..m.name.."/"..c[1])
    if not fn then error(why,0) end
    if not a[1] then
        local p={ReferenceWorld={}}
        if projection(m)=="terrain" then
            local r=p.ReferenceWorld
            r.terrain,r.gates={},{}
            r.RegisterTerrainCompressed=self.ReferenceWorld.RegisterTerrainCompressed
            r.RegisterGates=self.ReferenceWorld.RegisterGates
        elseif projection(m)=="questNames" then
            p.questNames,p.questLevels={},{}
            p.RegisterQuestNames=self.RegisterQuestNames
            p.RegisterQuestLevels=self.RegisterQuestLevels
        end
        a[1]=p
    end
    fn(a[1])
    a[i]=a[1]
end

local function merge(dest,src)
    for k,v in pairs(src) do rawset(dest,k,v) end
end

-- This step cannot yield. Validate destinations before changing any field.
local function publish(self,m,a)
    local p,k,r=a[1],projection(m),self.ReferenceWorld
    local w=p.ReferenceWorld
    local data=p[k] or w[k]
    assert(type(data)=="table" and next(data),"missing data for "..k)
    if k=="QuestFactsData" or k=="GuidanceData" then
        local fields=k=="GuidanceData" and "mailboxes zoneLevels questMobs escorts wanderers gather"
            or "questFacts questItems questObjects escortPaths escortFoes questRep questLinks"
        for f in fields:gmatch("%S+") do assert(type(data[f])=="table","missing "..f) end
    elseif k=="VendorItemsData" then
        assert(type(data.sets)=="string" and type(data.items)=="string")
    end
    if k=="terrain" then
        assert(type(r.terrain)=="table" and type(r.gates)=="table" and type(w.gates)=="table")
        for mid,gates in pairs(w.gates) do
            assert(type(gates)=="table" and (not r.gates[mid] or type(r.gates[mid])=="table"))
        end
        merge(r.terrain,data)
        for mid,gates in pairs(w.gates) do
            if r.gates[mid] then merge(r.gates[mid],gates) else rawset(r.gates,mid,gates) end
        end
    elseif k=="questNames" then
        assert(type(self.questNames)=="table" and type(self.questLevels)=="table" and next(p.questLevels))
        merge(self.questNames,data)
        merge(self.questLevels,p.questLevels)
    elseif k=="EndgameRewardCandidates" then
        assert(type(p.GuideRewardIndex)=="table")
        self.EndgameRewardCandidates,self.GuideRewardIndex=data,p.GuideRewardIndex
    elseif k=="services" then
        -- Older development projections lack the repair index. TownVisit
        -- can look up full NPC flags when the index is absent.
        assert(w.repairNPCs==nil or type(w.repairNPCs)=="table")
        r.services,r.repairNPCs=data,w.repairNPCs
    elseif k=="risks" then
        assert(type(w.patrols)=="table")
        r.risks,r.patrols=data,w.patrols
    elseif k=="transport" or k=="npcs" then
        r[k]=data
    elseif self[k] then
        assert(type(self[k])=="table")
        merge(self[k],data)
    else
        self[k]=data
    end
end

function Engine:LoadModule(name,seen)
    if self.saveBlocked then return false,"SAVE_BLOCKED" end
    local m=modules[name];if not m then return false,"MISSING: "..tostring(name) end
    if m.state=="ready" then return true end
    if m.state=="failed" then return false,m.lastError end
    if m.state=="loading" or (seen and seen[name]) then return false,"CIRCULAR: "..name end
    if self.moduleTransaction then return false,"NESTED_MODULE_EXECUTION: "..name end
    if InCombatLockdown and InCombatLockdown() then return false,"COMBAT" end
    if m.chapters then
        for _,id in ipairs(m.chapters) do
            local ok,why=self:LoadChapter(id)
            if not ok then return false,why end
        end
        return true
    end
    local min=m.meta["X-AetherGuide-MinEngine"]
    if min and (not tonumber(min) or tonumber(min)>(self.ENGINE_VERSION or 0)) then return fail(self,m,"INCOMPATIBLE_ENGINE") end
    local packProblem=self:PackRequirementProblem(m)
    if packProblem then return fail(self,m,"INCOMPATIBLE_PACK: "..packProblem) end
    seen=seen or {};seen[name]=true;m.state="loading"
    for _,dep in ipairs(m.deps) do
        local ok,why=self:LoadModule(dep,seen)
        if not ok then seen[name]=nil;if why=="COMBAT" then m.state="registered";return false,why end;return fail(self,m,"DEPENDENCY "..dep..": "..tostring(why)) end
    end
    seen[name]=nil
    local compile=_G.loadstring or _G.load
    if not compile then return fail(self,m,"DYNAMIC_COMPILER_UNAVAILABLE") end
    if #m.chunks==0 then return fail(self,m,"EMPTY_MODULE") end
    local start=clock();local compiled=m.compiled or {}
    local memBefore=collectgarbage and collectgarbage("count") or 0
    m.compiled=nil
    local tx,executeStart
    if projection(m) then
        -- Synchronous demand may arrive between two prepared batches.
        for i=#compiled+1,#m.chunks do
            local ok,why=pcall(prepare,self,m,compiled,i,compile)
            if not ok then return fail(self,m,why) end
        end
        executeStart=clock()
        m.compileMs=math.max(0,executeStart-start)
        local ok,why=pcall(publish,self,m,compiled)
        if not ok then return fail(self,m,why) end
    else
        -- Compile every chunk before executing any of them (chunks the staged
        -- loader compiled in earlier frames are already there).
        for i,c in ipairs(m.chunks) do
            if not compiled[i] then
                local ok,fn,err=pcall(compile,c[2],"@"..name.."/"..c[1])
                if not ok or not fn then m.compiled=nil;return fail(self,m,ok and err or fn) end
                compiled[i]=fn
            end
        end
        -- A data module only adds reference tables: the saved variables are
        -- snapshotted at their top level, not table by table (9042).
        local began
        began,tx=pcall(self.BeginModuleTransaction,self,{data=m.meta["X-AetherGuide-Data"]=="1"})
        if not began then return fail(self,m,tx) end
        m.compileMs=math.max(0,clock()-start)
        executeStart=clock()
        for i,fn in ipairs(compiled) do
            local ok,err=pcall(fn,name,m);compiled[i]=false
            if not ok then self:EndModuleTransaction(tx,false);return fail(self,m,err) end
        end
        -- 9.0 (9119): staged activation. The guides the module brought are
        -- checked before they count; one that fails undoes the whole module, so
        -- whatever was there before (an older copy of the pack) stays as it was.
        local checked,bad=pcall(self.ValidateStagedGuides,self,tx)
        if not checked or bad then self:EndModuleTransaction(tx,false);return fail(self,m,"VALIDATION: "..tostring(bad)) end
    end
    m.state="ready";m.loaded=true;m.ran=true;m.durationMs=math.max(0,clock()-start)
    self.dataRevision=(self.dataRevision or 0)+1 -- reference data changed; derived results are stale
    m.executeMs=math.max(0,clock()-executeStart);m.releasedSourceBytes=m.sourceBytes
    m.memoryKB=math.max(0,(collectgarbage and collectgarbage("count") or 0)-memBefore)
    m.chunks={};m.sourceBytes=0
    if tx then self:EndModuleTransaction(tx,true) end
    return true
end
-- The first problem with a guide registered since tx began (nil: all fine).
function Engine:ValidateStagedGuides(tx)
    if not (tx and tx.guides and self.ValidateRouteData) then return nil end
    local ids={}
    for id in pairs(tx.guides) do if not tx.guidesBefore[id] then ids[#ids+1]=id end end
    table.sort(ids)
    for _,id in ipairs(ids) do
        local ok,err=self:ValidateRouteData(tx.guides[id])
        if not ok then return tostring(id)..": "..tostring(err) end
    end
    return nil
end
-- Optional queue for callers that don't need the module right away. Modules
-- load one at a time through the job queue (Foundation.lua), within the
-- frame's time budget and never in combat; each keeps its own transaction.
-- Staged (9042): each step does one piece of work, in dependency order: it
-- compiles one chunk of the first module (or dependency) that isn't ready,
-- preparing pure data privately. It commits only when all chunks are ready.
-- Ordinary modules still run all functions in order inside a transaction.
local pending = {}
Engine.moduleStages = { compiles = 0, runs = 0 }
-- The first module in dependency order that isn't ready (deps first).
local function NextToStage(name, seen)
    local m = modules[name]
    if not m or m.state ~= "registered" then return nil end
    seen = seen or {}
    if seen[name] then return nil end
    seen[name] = true
    for _, dep in ipairs(m.deps) do
        local d = modules[dep]
        if d and d.state == "registered" then return NextToStage(dep, seen) or d end
    end
    return m
end
-- One piece of work for module `name`; true when it is loaded (or failed).
function Engine:StageModule(name)
    if self.saveBlocked then return true,false,"SAVE_BLOCKED" end
    local m = modules[name]
    if not m then return true, false, "MISSING: " .. tostring(name) end
    if m.state == "ready" then return true, true end
    if m.state == "failed" then return true, false, m.lastError end
    if InCombatLockdown and InCombatLockdown() then return false end
    local why=self:ModuleProblem(m)
    if why then return true,false,why end
    local target = NextToStage(name) or m
    if target.chapters then
        local done,ok,err=self.Chapters:StageFamily(target)
        if target~=m and done and ok then return false end
        return done,ok,err
    end
    local compile = _G.loadstring or _G.load
    local a=target.compiled or {}
    target.compiled=a
    local i=#a+1
    if i<=#target.chunks and compile then
        local c=target.chunks[i]
        local ok,value
        if projection(target) then
            ok,value=pcall(prepare,self,target,a,i,compile)
            if not ok then
                target.compiled=nil
                local _,err=fail(self,target,value)
                if target~=m then err="DEPENDENCY "..target.name..": "..err end
                return true,false,err
            end
        else
            ok,value=pcall(compile,c[2],"@"..target.name.."/"..c[1])
            if ok and value then a[i]=value end
        end
        if a[i] then
            self.moduleStages.compiles=self.moduleStages.compiles+1
            return false
        end
    end
    self.moduleStages.runs = self.moduleStages.runs + 1
    local ok, why = self:LoadModule(target.name)
    if target ~= m then
        if not ok and why ~= "COMBAT" then return true, false, "DEPENDENCY " .. target.name .. ": " .. tostring(why) end
        return false
    end
    if why == "COMBAT" then return false end
    return true, ok, why
end
-- One queue entry per subject. Tickets distinguish independent subscribers,
-- including a view that closes while another one still needs the same data.
local subscribers={}
local function remove(job)
    for i,v in ipairs(pending) do if v==job then table.remove(pending,i); return end end
end
local function notify(job,ok,why)
    remove(job)
    local readers=job.readers
    job.readers={}
    for _,s in ipairs(readers) do
        if subscribers[s] then
            subscribers[s]=nil
            if s.done then pcall(s.done,ok,why) end
        end
    end
end

local function speculative(job)
    for _,s in ipairs(job.readers) do if not s.idle then return false end end
    return true
end
local function step()
    local job=pending[1]
    if not job then return true end
    if speculative(job) then
        if not debugprofilestop or Engine:JobBudget()<1 then
            Engine.Chapters:Discard(job.name)
            notify(job,false,"PREFETCH_CANCELLED")
            return #pending==0
        end
        for i=2,#pending do
            if not speculative(pending[i]) then
                table.insert(pending,1,table.remove(pending,i))
                job=pending[1]
                break
            end
        end
    end
    local fn=job.chapter and Engine.StageChapter or Engine.StageModule
    local ran,finished,ok,why=pcall(fn,Engine,job.name,job.chapter==true)
    if not ran then notify(job,false,tostring(finished))
    elseif finished then notify(job,ok,why)
    elseif pending[1]==job then
        table.remove(pending,1)
        pending[#pending+1]=job
    end
    return #pending==0
end

local function enqueue(name,done,chapter,idle)
    if Engine.FoundationRecovery and Engine.FoundationRecovery.closed then return false,"CLOSED" end
    if Engine.saveBlocked then return false,"SAVE_BLOCKED" end
    if type(name)~="string" or (done~=nil and type(done)~="function") then return false,"INVALID_REQUEST" end
    if chapter then
        if not Engine.Chapters or not Engine.Chapters:Info(name) then return false,"MISSING_CHAPTER" end
    elseif not modules[name] then return false,"INVALID_REQUEST" end
    if not Engine.AddJob or not CreateFrame then return false,"TIMER_UNAVAILABLE" end
    local job
    for _,item in ipairs(pending) do
        if item.name==name and item.chapter==chapter then job=item;break end
    end
    local status=job and "joined" or "queued"
    if not job then
        if #pending>=64 and not idle then
            for _,old in ipairs(pending) do
                if speculative(old) then
                    Engine.Chapters:Discard(old.name)
                    notify(old,false,"PREFETCH_CANCELLED")
                    break
                end
            end
        end
        if #pending>=64 then return false,"QUEUE_FULL" end
        if #pending==0 and Engine.runningJobName~="modules" and
            not Engine:AddJob("modules",step,{owner="Modules",noCombat=true,oncePerFrame=true}) then
            return false,"SCHEDULER_UNAVAILABLE"
        end
        job={name=name,chapter=chapter,readers={}}
        pending[#pending+1]=job
    end
    if #job.readers>=64 then return false,"TOO_MANY_READERS" end
    local ticket={done=done,idle=idle}
    subscribers[ticket]=job
    job.readers[#job.readers+1]=ticket
    return true,status,ticket
end

function Engine:QueueModule(name,done) return enqueue(name,done,false,false) end
function Engine:QueueChapter(id,done,idle) return enqueue(id,done,true,idle) end

function Engine:CancelLoad(ticket)
    local job=subscribers[ticket]
    if not job then return false end
    subscribers[ticket]=nil
    for i,v in ipairs(job.readers) do if v==ticket then table.remove(job.readers,i);break end end
    if #job.readers==0 then
        remove(job)
        if job.chapter then self.Chapters:Discard(job.name)
        elseif modules[job.name] then modules[job.name].compiled=nil end
        if #pending==0 and self.runningJobName~="modules" then self:CancelJob("modules") end
    end
    return true
end
function Engine:PendingLoads() return #pending end
-- During teardown do not notify old readers or begin a replacement load.
function Engine:CancelPendingLoads()
    local tickets={}
    for ticket in pairs(subscribers) do tickets[#tickets+1]=ticket end
    for _,ticket in ipairs(tickets) do self:CancelLoad(ticket) end
end
function Engine:ModuleHealth()
    local rows={};for _,name in ipairs(order) do local m=modules[name];rows[#rows+1]={name=name,state=m.state,memoryKB=m.memoryKB,sourceBytes=m.sourceBytes,durationMs=m.durationMs,compileMs=m.compileMs,executeMs=m.executeMs,releasedSourceBytes=m.releasedSourceBytes,error=m.lastError} end;return rows
end

---------------------------------------------------------------------------
-- AetherGuide.AddOns: C_AddOns with the modules mixed in.
---------------------------------------------------------------------------
local A = {}
Engine.AddOns = A

local function GameCount()
    local g = Game()
    return (g and g.GetNumAddOns and g.GetNumAddOns()) or 0
end

function A.GetNumAddOns() return GameCount() + #order end

local function ModuleInfo(m)
    if m.loaded then return m.name, m.title, m.notes or "", true, nil, "INSECURE", false end
    return m.name, m.title, m.notes or "", false, m.state=="failed" and "FAILED" or "DEMAND_LOADED", "INSECURE", false
end

function A.GetAddOnInfo(which)
    if type(which) == "string" then
        local m = modules[which]
        if m then return ModuleInfo(m) end
        local g = Game()
        if g and g.GetAddOnInfo then return g.GetAddOnInfo(which) end
        return nil
    end
    local n = GameCount()
    if type(which) == "number" and which > n then
        local m = modules[order[which - n]]
        if m then return ModuleInfo(m) end
        return nil
    end
    local g = Game()
    if g and g.GetAddOnInfo then return g.GetAddOnInfo(which) end
    return nil
end

function A.GetAddOnMetadata(name, field)
    local m = modules[name]
    if m then
        if field == "Title" then return m.title end
        if field == "Notes" then return m.notes end
        return m.meta[field]
    end
    local g = Game()
    local get = (g and g.GetAddOnMetadata) or _G.GetAddOnMetadata
    if get then return get(name, field) end
    return nil
end

function A.IsAddOnLoaded(name)
    local m = modules[name]
    if m then return m.loaded == true end
    local g = Game()
    local is = (g and g.IsAddOnLoaded) or _G.IsAddOnLoaded
    if is then return is(name) end
    return false
end

function A.IsAddOnLoadOnDemand(name)
    local m = modules[name]
    if m then return m.loadOnDemand end
    local g = Game()
    if g and g.IsAddOnLoadOnDemand then return g.IsAddOnLoadOnDemand(name) end
    return false
end

-- Returns loaded, reason (as C_AddOns.LoadAddOn does).
function A.LoadAddOn(name)
    if modules[name] then
        local ok, why = Engine:LoadModule(name)
        if ok then return true end
        return false, why
    end
    local g = Game()
    if g and g.LoadAddOn then return g.LoadAddOn(name) end
    return false, "MISSING"
end

---------------------------------------------------------------------------
-- Old folders: when a module is also installed as its own add-on folder
-- (left from before 3.2), say once which folders can go.
---------------------------------------------------------------------------
function Engine:LeftoverFolders()
    local g = Game()
    local out = {}
    if not (g and g.GetNumAddOns and g.GetAddOnInfo) then return out end
    -- A client answering nothing (or a hidden value) lists no folders (9056).
    local n = tonumber(Engine.Plain(g.GetNumAddOns())) or 0
    for i = 1, n do
        local name = g.GetAddOnInfo(i)
        if name and modules[name] then out[#out + 1] = name end
    end
    table.sort(out)
    return out
end

-- Folders that were parts of AetherGuide before 3.2 and aren't any more
-- (packs that became part of the campaign).
Engine.RETIRED_FOLDERS = { "AetherGuide_GroupDuo", "AetherGuide_ShortSessions" }

-- At login, once a session: name the old folders that can be deleted.
function Engine:OldFolderNotice()
    local list = self:LeftoverFolders()
    local g = Game()
    for _, name in ipairs(self.RETIRED_FOLDERS) do
        if g and g.GetAddOnInfo then
            local ok, found = pcall(g.GetAddOnInfo, name)
            if ok and found then list[#list + 1] = name end
        end
    end
    if #list == 0 then return list end
    table.sort(list)
    local L = self.L or {}
    local head = (L["AetherGuide is now two folders, AetherGuide and AetherGuide_Content. You can delete these old folders from Interface\\AddOns:"]
        or "AetherGuide is now two folders, AetherGuide and AetherGuide_Content. You can delete these old folders from Interface\\AddOns:")
    if print then
        AetherGuide.Out((self.ThemeText and self:ThemeText("|cff66d9ffAetherGuide:|r ") or "AetherGuide: ") .. head .. " " .. table.concat(list, ", "))
    end
    return list
end

if Engine.RegisterCallback then
    Engine:RegisterCallback("ENGINE_READY", function() Engine:OldFolderNotice() end)
end
