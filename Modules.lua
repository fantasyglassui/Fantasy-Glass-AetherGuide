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
function Engine:LoadModule(name,seen)
    local m=modules[name];if not m then return false,"MISSING: "..tostring(name) end
    if m.state=="ready" then return true end
    if m.state=="failed" then return false,m.lastError end
    if m.state=="loading" or (seen and seen[name]) then return false,"CIRCULAR: "..name end
    if self.moduleTransaction then return false,"NESTED_MODULE_EXECUTION: "..name end
    if InCombatLockdown and InCombatLockdown() then return false,"COMBAT" end
    local min=m.meta["X-AetherGuide-MinEngine"]
    if min and (not tonumber(min) or tonumber(min)>(self.ENGINE_VERSION or 0)) then return fail(self,m,"INCOMPATIBLE_ENGINE") end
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
    -- Compile every chunk before executing any of them (chunks the staged
    -- loader compiled in earlier frames are already there).
    for i,c in ipairs(m.chunks) do
        if not compiled[i] then
            local ok,fn,err=pcall(compile,c[2],"@"..name.."/"..c[1])
            if not ok or not fn then m.compiled=nil;return fail(self,m,ok and err or fn) end
            compiled[i]=fn
        end
    end
    m.compiled=nil
    -- A data module only adds reference tables: the saved variables are
    -- snapshotted at their top level, not table by table (9042).
    local began,tx=pcall(self.BeginModuleTransaction,self,{data=m.meta["X-AetherGuide-Data"]=="1"})
    if not began then return fail(self,m,tx) end
    m.compileMs=math.max(0,clock()-start)
    local executeStart=clock()
    for i,fn in ipairs(compiled) do
        local ok,err=pcall(fn,name,m);compiled[i]=false
        if not ok then self:EndModuleTransaction(tx,false);return fail(self,m,err) end
    end
    -- 9.0 (9119): staged activation. The guides the module brought are
    -- checked before they count; one that fails undoes the whole module, so
    -- whatever was there before (an older copy of the pack) stays as it was.
    local bad=self:ValidateStagedGuides(tx)
    if bad then self:EndModuleTransaction(tx,false);return fail(self,m,"VALIDATION: "..bad) end
    m.state="ready";m.loaded=true;m.ran=true;m.durationMs=math.max(0,clock()-start)
    self.dataRevision=(self.dataRevision or 0)+1 -- reference data changed; derived results are stale
    m.executeMs=math.max(0,clock()-executeStart);m.releasedSourceBytes=m.sourceBytes
    m.memoryKB=math.max(0,(collectgarbage and collectgarbage("count") or 0)-memBefore)
    m.chunks={};m.sourceBytes=0
    self:EndModuleTransaction(tx,true)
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
-- and once all of a module's chunks are compiled, runs them (in order, in
-- its transaction). So a big module (the NPC data: 30 chunks) is compiled
-- over many frames instead of in one. Engine.moduleStages counts the steps.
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
    local m = modules[name]
    if not m then return true, false, "MISSING: " .. tostring(name) end
    if m.state == "ready" then return true, true end
    if m.state == "failed" then return true, false, m.lastError end
    if InCombatLockdown and InCombatLockdown() then return false end
    local target = NextToStage(name) or m
    local compile = _G.loadstring or _G.load
    target.compiled = target.compiled or {}
    for i, c in ipairs(target.chunks) do
        if not target.compiled[i] then
            if not compile then break end
            local ok, fn = pcall(compile, c[2], "@" .. target.name .. "/" .. c[1])
            if ok and fn then
                target.compiled[i] = fn
                self.moduleStages.compiles = self.moduleStages.compiles + 1
                return false
            end
            break -- LoadModule reports the error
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
local function step()
    local job = pending[1]
    if not job then return true end
    local finished, ok, why = Engine:StageModule(job.name)
    if finished then
        table.remove(pending, 1)
        if job.done then pcall(job.done, ok, why) end
    end
    return #pending == 0
end
function Engine:QueueModule(name, done)
    if not modules[name] or (done ~= nil and type(done) ~= "function") then return false, "INVALID_REQUEST" end
    if not self.AddJob then return false, "TIMER_UNAVAILABLE" end
    if #pending >= 64 then return false, "QUEUE_FULL" end
    for _, job in ipairs(pending) do
        if job.name == name and not done then return true end      -- already on its way
    end
    pending[#pending + 1] = { name = name, done = done }
    self:AddJob("modules", step, { owner = "Modules", noCombat = true })
    return true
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
    for i = 1, g.GetNumAddOns() do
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
