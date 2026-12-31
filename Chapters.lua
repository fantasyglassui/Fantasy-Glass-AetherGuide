-- The trusted Standard pack registers a small header and batches of source
-- for each record. Player imports never enter this loader.
local E=AetherGuide
local records={}
local C={published=0, batches=0, rows=0, cancelled=0, failed=0}
E.Chapters=C

function E:RegisterBundledChapter(name,revision,count,header,parts)
    local m=assert(self:GetModule(name),"chapter module missing")
    local id=header.id
    assert(m.state=="registered" and type(id)=="string" and not records[id],"duplicate or late chapter")
    assert(type(revision)=="string" and #revision>0 and type(count)=="number" and
        count>0 and count<=20000 and count%1==0 and #parts>0,"invalid chapter")
    local bytes=0
    for _,s in ipairs(parts) do bytes=bytes+#s end
    local r={module=m,header=header,id=id,revision=revision,count=count,parts=parts,bytes=bytes}
    records[id]=r
    m.chapters=m.chapters or {}
    m.chapters[#m.chapters+1]=id
    m.sourceBytes=m.sourceBytes+bytes
end

function C:Owns(g)
    local r=records[g.id]
    return r and r.guide==g and E:GetGuide(g.id)==g
end
function C:Info(id)
    local r=records[id]
    if not r then return end
    return {id=id,nextGuideId=r.header.nextGuideId,revision=r.revision,rows=r.count,bytes=r.bytes,prepared=r.draft and #r.draft.steps or 0,
        state=r.guide and "ready" or r.error and "failed" or r.draft and "preparing" or "registered",
        error=r.error}
end

function C:Discard(id)
    local r=records[id]
    if r and r.draft then
        r.draft,r.ids,r.part,r.layout=nil,nil,nil,nil
        self.cancelled=self.cancelled+1
    end
end

local function failed(r,why)
    r.draft,r.ids,r.part,r.layout=nil,nil,nil,nil
    r.error=tostring(why)
    C.failed=C.failed+1
    return true,false,r.error
end

local function checkLinks(r)
    local catalog=E.CampaignCatalog
    local m=r.module
    assert(catalog and catalog.byId and catalog.byId[r.id]==m.meta["X-AetherGuide-Family"],"CATALOG_MISMATCH")
    local nextID=r.header.nextGuideId
    if nextID then
        assert(nextID~=r.id and records[nextID] and catalog.byId[nextID],"UNKNOWN_HANDOFF")
    end
    assert(not E:GetGuide(r.id),"DUPLICATE_GUIDE")
end

-- Each step creates and validates at most 16 rows. No transaction or global
-- registry overlay is held across a frame boundary.
local function prepare(r,warm)
    if not r.draft then
        checkLinks(r)
        local g={steps={}}
        for k,v in pairs(r.header) do g[k]=v end
        r.draft,r.ids,r.part=g,{},1
    end
    local source=r.parts[r.part]
    if source then
        local compile=assert(loadstring or load,"DYNAMIC_COMPILER_UNAVAILABLE")
        local fn=assert(compile(source,"@"..r.id.."/"..r.part))
        local rows=fn()
        assert(type(rows)=="table" and #rows>0 and #rows<=16,"INVALID_BATCH")
        local batch={steps=rows}
        for k,v in pairs(r.header) do batch[k]=v end
        local valid,why=E:ValidateRouteData(batch)
        assert(valid,why)
        for _,row in ipairs(rows) do
            if row.stepId then
                assert(not r.ids[row.stepId],"DUPLICATE_STEP")
                r.ids[row.stepId]=true
            end
            r.draft.steps[#r.draft.steps+1]=row
        end
        if warm and E.PrepareChapterLayout and (r.layout or r.part==1) then
            local draft=r.draft
            local ok,layout=pcall(E.PrepareChapterLayout,E,draft,#draft.steps-#rows+1,r.layout)
            -- Precomputation is optional. A failed pass cannot poison the
            -- chapter or leave a partial identity cache behind.
            r.layout=ok and layout or nil
        else
            r.layout=nil
        end
        r.part=r.part+1
        C.batches=C.batches+1
        return false
    end
    local g=r.draft
    checkLinks(r)
    assert(#g.steps==r.count,"CHAPTER_LENGTH")
    -- Publish only after all rows and links passed. The registry queues its
    -- events until the chapter and its ownership record agree.
    local tx=E:BeginModuleTransaction({data=true})
    local ok,registered=pcall(E.RegisterGuide,E,g)
    if not ok or not registered then
        E:EndModuleTransaction(tx,false)
        error(registered or "PUBLICATION_FAILED")
    end
    r.guide,r.draft,r.ids,r.part=g,nil,nil,nil
    if r.layout then
        E:AdoptChapterLayout(g,r.layout)
        r.layout=nil
    end
    local m=r.module
    m.sourceBytes=m.sourceBytes-r.bytes
    m.releasedSourceBytes=(m.releasedSourceBytes or 0)+r.bytes
    r.parts,r.bytes=nil,0
    C.published,C.rows=C.published+1,C.rows+#g.steps
    E.dataRevision=(E.dataRevision or 0)+1
    if m.sourceBytes==0 then m.loaded,m.ran,m.state=true,true,"ready" end
    E:EndModuleTransaction(tx,true)
    return true
end

function E:StageChapter(id,warm)
    local r=records[id]
    if not r then return true,false,"MISSING_CHAPTER" end
    if self.saveBlocked then return true,false,"SAVE_BLOCKED" end
    if r.error then return true,false,r.error end
    if r.guide then
        if self:GetGuide(id)==r.guide then return true,true end
        return true,false,"CHAPTER_REPLACED"
    end
    if InCombatLockdown and InCombatLockdown() then return false,false,"COMBAT" end
    if self.moduleTransaction then return true,false,"NESTED_MODULE_EXECUTION" end
    local m=r.module
    if m.state=="failed" then return true,false,m.lastError end
    if not r.draft then
        local why=self:ModuleProblem(m)
        if why then return failed(r,why) end
        for _,dep in ipairs(m.deps) do
            if not self:GetModule(dep) or not self:GetModule(dep).loaded then
                local done,ok,err=self:StageModule(dep)
                if done and not ok then return failed(r,"DEPENDENCY "..dep..": "..tostring(err)) end
                return false
            end
        end
    end
    local ok,complete=pcall(prepare,r,warm)
    if not ok then return failed(r,complete) end
    return complete,complete
end

-- Existing synchronous callers need the selected guide before returning.
-- Complete only that record, reusing any passes already done in the queue.
function E:LoadChapter(id,retry)
    local r=records[id]
    if not r then return false,"MISSING_CHAPTER" end
    if retry then r.error=nil end
    repeat
        local done,ok,why=self:StageChapter(id)
        if done or why then return ok,why end
    until false
end

function C:StageFamily(m)
    for _,id in ipairs(m.chapters) do
        if not records[id].guide then
            local done,ok,why=E:StageChapter(id)
            if done and not ok then return true,false,why end
            if not m.loaded then return false end
        end
    end
    return true,true
end

-- A speculative handoff has no authority to select a guide. Leaving the
-- handoff cancels only our own subscription, preserving any other reader.
local ticket
local function handoff(g,step,i)
    if ticket then E:CancelLoad(ticket);ticket=nil end
    if not (g and step and i and (records[g.id] or (E.CampaignJourney and E.CampaignJourney:IsStarter(g)))
        and i>=#g.steps-1 and g.nextGuideId
        and records[g.nextGuideId] and not E:GetGuide(g.nextGuideId)) then return end
    if not debugprofilestop or E:JobBudget()<1 or (InCombatLockdown and InCombatLockdown()) then return end
    local ok,_,t=E:QueueChapter(g.nextGuideId,nil,true)
    if ok then ticket=t end
end
E:RegisterCallback("STEP_CHANGED",handoff)
E:RegisterCallback("GUIDE_COMPLETED",function() handoff() end)
