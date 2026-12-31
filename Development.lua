-- Shared engine services; loaded after Core and before feature modules.
local E = AetherGuide
local L = E.L
local function copy(t)
    if type(t) ~= "table" then return t end
    local out = {}; for k,v in pairs(t) do out[k] = copy(v) end; return out
end
function E:GetApplicableProgress(g, anchor, indices)
    if not g then return 0,0 end
    local db = AetherGuideCharDB or {}
    anchor = anchor or (db.guideProgress or {})[g.id] or 1
    local done, total = 0,0
    for _,i in ipairs(indices or self:GetApplicableIndices(g)) do
        total=total+1
        if i<anchor or self:IsStepSkipped(g.id,i) then done=done+1 end
    end
    return done,total
end
local ordered, revision
function E:GetOrderedGuides()
    if revision == self.registryRevision and ordered then return ordered end
    ordered = {}; revision = self.registryRevision
    for _,g in pairs(self:GetAllGuides()) do ordered[#ordered+1]=g end
    local function priority(g)
        if g.category == "Starter Zones (Free)" then return 1 end
        if g.category == "Complete Campaign (12-60)" then return 2 end
        return 3
    end
    table.sort(ordered,function(a,b)
        if priority(a) ~= priority(b) then return priority(a)<priority(b) end
        if (a.minLevel or 1) ~= (b.minLevel or 1) then return (a.minLevel or 1)<(b.minLevel or 1) end
        return a.id<b.id
    end)
    return ordered
end
local questIndex, questRevision
function E:GetQuestRouteEntries(qid)
    if questRevision ~= self.registryRevision or not questIndex then
        questIndex = {}; questRevision = self.registryRevision
        for _,g in ipairs(self:GetOrderedGuides()) do
            for i,s in ipairs(g.steps) do
                if s.questId and s.questId>0 and (not g.experimental or self:GetSetting("experimentalRoutes")) then
                    local list=questIndex[s.questId] or {}; questIndex[s.questId]=list
                    list[#list+1]={guide=g,idx=i}
                end
            end
        end
    end
    return questIndex[tonumber(qid)] or {}
end
function E:RouteChoiceKey(g)
    local parts={}
    for _,group in ipairs(g.choices or {}) do
        local key=tostring(group.group); local pick=tostring(self.Branches:GetChoice(g,group))
        parts[#parts+1]=#key..":"..key..#pick..":"..pick
    end
    return table.concat(parts)
end
function E:RestoreChoiceProgress(g,oldKey,oldApplicable)
    local db=AetherGuideCharDB; if not db then return end
    db.choiceProgress=db.choiceProgress or {}; db.choiceProgress[g.id]=db.choiceProgress[g.id] or {}
    db.guideProgress=db.guideProgress or {}; db.skippedSteps=db.skippedSteps or {}; db.skipGroups=db.skipGroups or {}
    local states=db.choiceProgress[g.id]
    local anchor=db.guideProgress[g.id] or 1
    states[oldKey]={anchor=anchor,skipped=copy(db.skippedSteps[g.id]),groups=copy(db.skipGroups[g.id])}
    local key=self:RouteChoiceKey(g); local saved=states[key]
    local first=#g.steps+1
    for i,s in ipairs(g.steps) do if oldApplicable[i]~=self:IsStepApplicable(s) then first=i; break end end
    db.guideProgress[g.id]=saved and saved.anchor or math.min(anchor,first)
    db.skippedSteps[g.id]=saved and copy(saved.skipped) or nil
    db.skipGroups[g.id]=saved and copy(saved.groups) or nil
    self.lastSkipped=nil
    self:ClearStepFlags(g.id); self.passedPoint[g.id]=nil
    if db.activeGuideId==g.id then self:SelectGuide(g.id) end
end
-- 9.0 (9034): a route you edit keeps your place. Before the edited copy goes
-- in, the layout your progress points into is noted (only when you have
-- progress in it); after, ReconcileRouteLayout moves your step, skipped
-- steps and path places with their steps, and rewinds to the first changed
-- step where one is gone. Returns true when there was progress to carry.
function E:NoteRouteLayoutBeforeEdit(g)
    local db=AetherGuideCharDB
    if not (db and type(g)=="table" and type(g.steps)=="table" and g.id) then return false end
    local has=db.activeGuideId==g.id or (type(db.guideProgress)=="table" and db.guideProgress[g.id]~=nil)
        or (type(db.skippedSteps)=="table" and db.skippedSteps[g.id]~=nil)
    if not has then return false end
    db.routeLayouts=db.routeLayouts or {}
    db.routeLayouts[g.id]=self:RouteLayoutOf(g)
    return true
end
function E:CarryRouteProgress(g)
    if not g then return end
    self:ReconcileRouteLayout(g)
end
function E:ResetEditedRouteProgress(id)
    local db=AetherGuideCharDB; if not db then return end
    for _,key in ipairs({"guideProgress","skippedSteps","skipGroups","choiceProgress","routeChoices","repeatLaps","routeLayouts"}) do
        if type(db[key])=="table" then db[key][id]=nil end
    end
    self:ClearStepFlags(id); self.passedPoint[id]=nil; self.lastSkipped=nil
end
-- db: the character's saved table (AetherGuideCharDB unless a copy is given:
-- the dry run of SavedUpgrade.lua, 9126).
function E:MigrateDevelopmentState(db)
    db=db or AetherGuideCharDB; if not db then return end
    if (tonumber(db.developmentSaveSchema) or 0)>=self.SAVE_SCHEMA_VERSION then return end
    for _,k in ipairs({"guideProgress","skippedSteps","skipGroups","choiceProgress","routeChoices","routeLayouts"}) do
        if type(db[k])~="table" then db[k]={} end
    end
    db.stepIndex=math.max(1,math.floor(tonumber(db.stepIndex) or 1))
    for id,v in pairs(db.guideProgress) do db.guideProgress[id]=math.max(1,math.floor(tonumber(v) or 1)) end
    db.developmentSaveSchema=self.SAVE_SCHEMA_VERSION
end
-- Cache the data that determines an unkeyed step's identity. Counting
-- fields alone misses substitutions and in-place edits to prerequisites.
-- Rows in the same guide usually share their field names. Share just
-- the key order while building, never the values. No guide or player data
-- is interned globally. A different iteration order forces a fresh check.
local shapeKey={}
local function snapshot(row,shapes)
    local values,node,n={},shapes,0
    for key,value in pairs(row) do
        local child=node[key]
        if not child then child={};node[key]=child end
        node=child
        n=n+1
        values[n]=type(value)=="table" and snapshot(value,shapes) or value
    end
    local keys=node[shapeKey]
    if not keys then
        keys={}
        for key in pairs(row) do keys[#keys+1]=key end
        node[shapeKey]=keys
    end
    -- Put the shared key list last. Each field and its key now use
    -- the same index when we check a saved position.
    values[n+1]=keys
    return values
end
local function matches(row,fields)
    local keys,n=fields[#fields],0
    for k,v in pairs(row) do
        n=n+1
        if keys[n]~=k then return false end
        local before=fields[n]
        if before~=v and not (type(v)=="table" and type(before)=="table" and matches(v,before)) then
            return false
        end
    end
    return #keys==n
end
-- Keep verified layouts for visited Standard chapters. Only the 19
-- bundled chapter records can own these entries. The weak keys allow
-- released guides to go away. Other guides keep the two-entry policy.
local visited=setmetatable({}, {__mode="k"})
local function owned(self,g)
    return self.Chapters and self.Chapters.Owns and self.Chapters:Owns(g)
end
local layoutMemo=setmetatable({}, {__mode="kv"})
local latest,previous
local function touch(g,memo)
    if latest and latest[g]==memo then return end
    if previous and previous[g]==memo then latest,previous=previous,latest;return end
    previous,latest=latest,setmetatable({[g]=memo},{__mode="k"})
end
local function remember(self,step,shapes,fields)
    local id=self:StableStepIdentity(step)
    if type(step.stepId)=="string" and step.stepId~="" then
        -- Sticky until a full rebuild. A removed or changed ID must still
        -- invalidate a jump even when it lies between its endpoints.
        fields.hasIds=true
        return id,step.stepId
    end
    return id,snapshot(step,shapes or {})
end
local function current(step,data)
    if step.stepId and type(step.stepId)=="string" and step.stepId~="" then return data==step.stepId end
    return type(data)=="table" and matches(step,data)
end
-- Checkpoints can use the already computed identity after checking this
-- row. Never trust a saved layout, a table reference or an index alone.
function E:RouteStepIdentity(g,i)
    local step=g.steps[i]
    if not step then return end
    local m=visited[g] or layoutMemo[g]
    if m and m.revision==self.registryRevision and m.steps==g.steps and m.refs[i]==step
        and current(step,m.fields[i]) then return m.ids[i] end
    return self:StableStepIdentity(step)
end
-- A direct jump within a registered campaign chapter replaces the
-- cursor. There is no other progress to remap on this path. Check the
-- complete saved order, both endpoints and any dynamic destination.
-- Editors, restores, changed registrations and skips always reconcile.
function E:CanMoveInChapter(g,idx)
    local m=visited[g] or layoutMemo[g]
    local db=AetherGuideCharDB
    local id=g.id
    if not m or m.steps~=g.steps or m.n~=#g.steps or m.revision~=self.registryRevision
        or not db or db.activeGuideId~=id or not db.guideProgress or db.guideProgress[id]~=db.stepIndex
        or not self.Chapters or not self.Chapters.Info or not self.Chapters:Info(id) or self.reviewGuide
        or (AetherGuideDB and AetherGuideDB.importedGuides and AetherGuideDB.importedGuides[id])
        or (db.skippedSteps and db.skippedSteps[id]~=nil)
        or (db.skipGroups and db.skipGroups[id]~=nil)
        or (db.choiceProgress and db.choiceProgress[id]~=nil) then return false end
    local old=db.routeLayouts and db.routeLayouts[id]
    if type(old)~="table" or #old~=m.n or not g.steps[idx] or not g.steps[db.stepIndex] then return false end
    local refs,ids,fields=m.refs,m.ids,m.fields
    local keyed=fields.hasIds
    for i,s in ipairs(g.steps) do
        if refs[i]~=s or ids[i]~=old[i] then return false end
        if (s.stepId or (keyed and type(fields[i])=="string")) and not current(s,fields[i]) then return false end
    end
    return current(g.steps[db.stepIndex],m.fields[db.stepIndex]) and current(g.steps[idx],m.fields[idx])
end
local function layoutIds(self,g,saved,persist)
    local memo=visited[g] or layoutMemo[g]
    local steps=g.steps
    -- Registrations elsewhere no longer invalidate this entire chapter.
    -- Always compare every live field before adopting the new revision.
    local bundled=owned(self,g)
    local valid=memo and (memo.revision==self.registryRevision or bundled)
        and memo.steps==steps and memo.n==#steps
    if valid then
        touch(g,memo)
        local ids,refs,fields=memo.ids,memo.refs,memo.fields
        local same=type(saved)=="table" and #saved==memo.n
        for i,step in ipairs(steps) do
            if refs[i]~=step then valid=false;break end
            if not current(step,fields[i]) then
                -- A changed field count means a structural edit. Recheck
                -- the layout. For substitutions only re-encode the changed row.
                if type(fields[i])=="table" then
                    local n=0
                    for _ in pairs(step) do n=n+1 end
                    if not bundled and n+1~=#fields[i] then valid=false;break end
                end
                ids[i],fields[i]=remember(self,step,nil,fields)
            end
            if same and saved[i]~=ids[i] then same=false end
        end
        if valid then
            memo.revision=self.registryRevision
            if bundled and persist then visited[g]=memo end
            return ids,same
        end
    end
    local ids,refs,fields,shapes={}, {}, {}, {}
    for i,step in ipairs(steps) do
        ids[i],fields[i]=remember(self,step,shapes,fields)
        refs[i]=step
    end
    layoutMemo[g]={revision=self.registryRevision,steps=steps,n=#steps,ids=ids,refs=refs,fields=fields}
    if bundled and (persist or visited[g]) then visited[g]=layoutMemo[g] end
    touch(g,layoutMemo[g])
    return ids
end
-- Prepare identity work alongside each batch of a queued handoff.
-- An unpublished draft owns its private state until registration succeeds.
function E:PrepareChapterLayout(g,first,state)
    state=state or {steps=g.steps,ids={},refs={},fields={},shapes={}}
    for i=first,#g.steps do
        local step=g.steps[i]
        state.ids[i],state.fields[i]=remember(self,step,state.shapes,state.fields)
        state.refs[i]=step
    end
    state.n=#g.steps
    return state
end
function E:AdoptChapterLayout(g,state)
    if not state or state.steps~=g.steps or state.n~=#g.steps or not owned(self,g) then return end
    state.shapes=nil
    state.revision=self.registryRevision
    layoutMemo[g]=state
    touch(g,state)
end
local function copyLayout(ids)
    local out={}
    for i,id in ipairs(ids) do out[i]=id end
    return out
end
function E:RouteLayoutOf(g)
    return copyLayout(layoutIds(self,g))
end
-- Stable identities persist independently of array position. Rewind at the first
-- changed position rather than declaring newly inserted tasks completed.
function E:ReconcileRouteLayout(g)
    if g and self.reviewGuide==g.id then return end
    local db=AetherGuideCharDB
    if not db or not self.StableStepIdentity or not g then return end
    db.routeLayouts=db.routeLayouts or {}
    local old=db.routeLayouts[g.id]
    local new,unchanged=layoutIds(self,g,old,true)
    if unchanged then return end
    if type(old)~="table" then db.routeLayouts[g.id]=copyLayout(new);return end
    local first=1
    while first<=#old and first<=#new and old[first]==new[first] do first=first+1 end
    if first>#old and first>#new then return end
    db.routeLayouts[g.id]=copyLayout(new)
    if self.Compatibility then self.Compatibility.BeforeRemap(db,g.id,first) end
    if self.InvalidateApplicableIndices then self:InvalidateApplicableIndices(g) end
    local locations,counts,oldCounts={},{},{}
    for i,key in ipairs(new) do locations[key]=i; counts[key]=(counts[key] or 0)+1 end
    for _,key in ipairs(old) do oldCounts[key]=(oldCounts[key] or 0)+1 end
    local function remap(list)
        if type(list)~="table" then return nil end
        local out={}
        for i,value in pairs(list) do
            local key=old[i]
            if value==true and key and counts[key]==1 and oldCounts[key]==1 then out[locations[key]]=true end
        end
        return out
    end
    -- A place moves with its step when that step is still in the route exactly
    -- once; otherwise it goes back to the first step that changed.
    local function anchor(i)
        i=tonumber(i) or 1
        if i~=i or i==math.huge or i==-math.huge then i=1 end
        i=math.max(1,math.min(math.floor(i),#old+1))
        local key=old[i]
        local target
        if key and counts[key]==1 and oldCounts[key]==1 then target=locations[key]
        elseif i>#old then target=#new+1
        else target=math.max(1,math.min(i,first,#new+1)) end
        -- A moved anchor must not silently pass a newly inserted step or a
        -- previously unpassed step that moved ahead of it. Completed routes
        -- also reopen at the first genuinely new or ambiguous step.
        local passed={}
        for j=1,i-1 do
            local k=old[j]
            if k and oldCounts[k]==1 and counts[k]==1 then passed[k]=true end
        end
        for j=first,target-1 do
            if not passed[new[j]] then return j end
        end
        return target
    end
    local id=g.id
    if db.guideProgress and db.guideProgress[id] then db.guideProgress[id]=anchor(db.guideProgress[id]) end
    if db.activeGuideId==id then db.stepIndex=anchor(db.stepIndex) end
    if db.skippedSteps then db.skippedSteps[id]=remap(db.skippedSteps[id]) end
    if db.skipGroups then db.skipGroups[id]=nil end -- plans contain positional dependencies; never reuse stale ones
    for _,state in pairs((db.choiceProgress or {})[id] or {}) do
        if type(state)=="table" then
            state.anchor=anchor(state.anchor); state.skipped=remap(state.skipped); state.groups=nil
        end
    end
    -- Each route path's own place (Branches.lua) moves the same way.
    for _,place in pairs(type(db.pathProgress)=="table" and type(db.pathProgress[id])=="table" and db.pathProgress[id] or {}) do
        if type(place)=="table" and place.step then place.step=anchor(place.step) end
    end
    db.levelStopsDismissed=nil
    self:ClearStepFlags(id); self.passedPoint[id]=nil; self.lastSkipped=nil
    self:FireEvent("ROUTE_LAYOUT_CHANGED",g,first)
end
function E:SaveRouteLayouts()
    local db=AetherGuideCharDB; if not db then return end
    for id in pairs(db.guideProgress or {}) do local g=self:GetGuide(id); if g then self:ReconcileRouteLayout(g) end end
end
-- Something to do every few seconds, without an OnUpdate that runs every
-- frame: a C_Timer ticker (an OnUpdate on frame only where there are no timers).
-- Returns a handle with :Cancel().
function E.Every(seconds,fn,frame)
    local function tick(...)
        if E.saveBlocked or (E.FoundationRecovery and E.FoundationRecovery.closed) then return end
        return fn(...)
    end
    if C_Timer and C_Timer.NewTicker then
        local ticker=C_Timer.NewTicker(seconds,tick)
        return ticker
    end
    frame=frame or (CreateFrame and AetherGuide:EventFrame("Development")); if not frame then return {Cancel=function() end} end
    local acc=0
    frame:SetScript("OnUpdate",function(_,e) acc=acc+(e or 0); if acc>=seconds then acc=0; tick() end end)
    return {Cancel=function() frame:SetScript("OnUpdate",nil) end}
end
-- Shared bounded navigation scheduler: no catch-up burst after a long frame.
E.ESSENTIAL_TASKS={tracker=true,trackerWhere=true,trackerLayout=true,trackerFade=true}
local navTasks,navFrame={},nil
function E:NavigationTiming()
    local out={}
    for id,task in pairs(navTasks) do if task.samples then out[#out+1]={id=id,calls=task.samples,totalMs=task.totalMs,maxMs=task.maxMs} end end
    table.sort(out,function(a,b)return a.id<b.id end);return out
end
function E:ResetNavigationTiming()
    for _,task in pairs(navTasks) do task.samples=nil;task.totalMs=nil;task.maxMs=nil end
end
function E:RegisterNavigationTask(id,interval,active,fn)
    assert(type(id)=="string" and type(interval)=="number" and interval>0 and type(fn)=="function")
    navTasks[id]={interval=interval,active=active,fn=fn,elapsed=0}
    if not navFrame and CreateFrame then
        navFrame=AetherGuide:EventFrame("Development")
        navFrame:SetScript("OnUpdate",function(_,dt) E:RunNavigationTasks(dt) end)
    end
end
-- Lighter while flying (4.0): on a flight path, fast tasks run no more than
-- once a second; nothing you can act on changes much up there.
E.TAXI_MIN_INTERVAL=1
-- Runs every frame for every task, so it makes no new closure each time.
-- 5.0: tasks that run every half second or slower also stretch by the load
-- factor (Performance.lua: slow game, standing still, low-resource mode);
-- faster ones (the arrow) stay as they are so turning on the spot stays smooth.
local loadFactor, factorAge = 1, 1
local function RunTask(task,dt,onTaxi)
    if task.active and not task.active() then task.elapsed=0; return end
    task.elapsed=task.elapsed+(dt or 0)
    local interval=task.interval
    if onTaxi and interval<E.TAXI_MIN_INTERVAL then interval=E.TAXI_MIN_INTERVAL end
    if interval>=0.5 then interval=interval*loadFactor end
    if task.elapsed>=interval then
        task.elapsed=0
        if E.engineeringTiming and debugprofilestop then
            local start=debugprofilestop();task.fn();local elapsed=math.max(0,debugprofilestop()-start)
            task.samples=(task.samples or 0)+1;task.totalMs=(task.totalMs or 0)+elapsed;task.maxMs=math.max(task.maxMs or 0,elapsed)
        else task.fn() end
    end
end
function E:RunNavigationTasks(dt)
    if self.saveBlocked or (self.FoundationRecovery and self.FoundationRecovery.closed) then return end
    local onTaxi=UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player"))
    factorAge=factorAge+(dt or 0)
    if factorAge>=0.5 then
        factorAge=0
        if self.LoadFactor then local ok,f=pcall(self.LoadFactor,self); loadFactor=ok and tonumber(f) or 1 end
    end
    -- 8.2 (8242): timers of a system the player turned off (ProductSystems.lua) wait.
    local paused=self.pausedNavigationTasks
    -- 9.0 (9124): a timer that keeps failing is turned off like a feature
    -- (Foundation.lua's FeatureFailed), so it can't throw every frame; the
    -- tracker's own timers are only reported.
    local off=self.disabledFeatures
    for id,task in pairs(navTasks) do
        local ok,err=true,nil
        if not (paused and paused[id]) and not (off and off[id]) then ok,err=pcall(RunTask,task,dt,onTaxi) end
        if not ok then
            if self.ESSENTIAL_TASKS[id] or not self.FeatureFailed then self:ReportError("navigation "..id,err)
            else self:FeatureFailed(id,err,"navigation "..id) end
        end
    end
end
-- Cache static-only applicable indices by character identity and guide revision.
-- Dynamic extension conditions (choice/skill/reputation) are evaluated on every call.
local staticCache=setmetatable({}, {__mode="k"})
function E:GetApplicableIndices(g)
    if not g or not g.steps then return {} end
    local class=UnitClass and select(2,UnitClass("player")); local race=UnitRace and select(2,UnitRace("player"));local side=UnitFactionGroup and UnitFactionGroup("player")
    local key=tostring(class)..":"..tostring(race)..":"..tostring(side)..":"..tostring(self.TrainerVisits and self.TrainerVisits.Enabled())
    local r=staticCache[g]
    if not r or r.key~=key or r.revision~=self.registryRevision or r.steps~=g.steps or r.len~=#g.steps then
        r={key=key,revision=self.registryRevision,steps=g.steps,len=#g.steps,static={},dynamic={},all={}};staticCache[g]=r
        for i,step in ipairs(g.steps) do
            local dynamic=self.CampaignEligibility and self.CampaignEligibility:Dynamic(step); for field in pairs(self.stepConditions or {}) do if step[field]~=nil then dynamic=true;break end end
            if dynamic then r.dynamic[#r.dynamic+1]=i elseif self:IsStepApplicable(step) then r.static[#r.static+1]=i end
        end
    end
    local result={};for _,i in ipairs(r.static) do result[#result+1]=i end
    for _,i in ipairs(r.dynamic) do if self:IsStepApplicable(g.steps[i]) then result[#result+1]=i end end
    if #r.dynamic>0 then table.sort(result) end
    return result
end
function E:InvalidateApplicableIndices(g)
    if g then staticCache[g]=nil else staticCache=setmetatable({}, {__mode="k"}) end
    -- Steps were skipped or the filters changed: the route's caches are stale too (6.0 final #02).
    if self.RouteChanged then self:RouteChanged("route") end
end
local pending=false
function E:RequestProgressEvaluation()
    if pending then return end
    if not (C_Timer and C_Timer.After) then self:EvaluateProgress(); return end
    pending=true
    C_Timer.After(0.1,self:Guard("batched progress",function() pending=false; self:EvaluateProgress() end))
end
function E:NeedsCampaignForResume()
    local id=AetherGuideCharDB and AetherGuideCharDB.activeGuideId
    return id and not self:GetGuide(id) or false
end
function E:IsHardcoreProfile(g)
    if self.LevelingProfiles and self.LevelingProfiles:Hardcore() then return true end
    if C_GameRules and C_GameRules.IsHardcoreActive then
        local ok,hc=pcall(C_GameRules.IsHardcoreActive)
        if ok and E.Plain(hc)==true then return true end
    end
    g=g or self:GetActiveGuide()
    return self:GetSetting("hardcoreConservative")~=false and g and (g.category=="Hardcore-safe route (12-60)" or g.category=="Hardcore duo route (12-60)") or false
end
E:RegisterSetting({key="hardcoreConservative",section="safety",default=true,label="Extra-careful Hardcore mode",tooltip="In hardcore guides, don't take or hand in quests for you, and keep the steps in strict order."})
E:RegisterNoteLine("hardcoreProfile",function(s,g)
    if not E:IsHardcoreProfile(g) then return end
    local P=AetherGuide.Plain; local health=P(UnitHealth and UnitHealth("player")); local max=P(UnitHealthMax and UnitHealthMax("player"))
    if health and max and max>0 and health/max<0.5 then return AetherGuide:ThemeText("|cffff6666")..L["Hardcore: low health. Recover before continuing."].."|r" end
    if s.warn or s.dungeon then return AetherGuide:ThemeText("|cffffcc66")..L["Hardcore: check the danger, and whether you need a group, before going on."].."|r" end
end,5)
E:RegisterSlash("transfers",function(rest)
    if not E.Comms then return end
    if rest=="cancel" then E.Comms:CancelTransfers(); E:Print(L["local transfers cancelled."]); return end
    local q,r,t=E.Comms:TransferProgress(); AetherGuide.Out(("AetherGuide: %d queued, %d/%d received"):format(q,r,t))
end,"Transfer status; /ag transfers cancel",true)

-- Risk advice is intentionally advisory; no movement or combat automation.
function E:HardcoreRisk(step,guide)
    if not step or not self:IsHardcoreProfile(guide) then return nil end
    local P=AetherGuide.Plain; local health=P(UnitHealth and UnitHealth("player")); local maximum=P(UnitHealthMax and UnitHealthMax("player"))
    if health and maximum and maximum>0 and health/maximum<0.5 then return L["Hardcore: low health. Recover before continuing."] end
    if step.warn or step.dungeon or (tonumber(step.groupSize) or 1)>1 then return L["Hardcore: check the danger, and whether you need a group, before going on."] end
    if step.action=="TRAVEL" or step.action=="FLY" then return L["Hardcore: check the way there and skip risky shortcuts."] end
end
E:RegisterNoteLine("hardcoreTravel",function(s,g)
    if E:IsHardcoreProfile(g) and (s.action=="TRAVEL" or s.action=="FLY") then return AetherGuide:ThemeText("|cffffcc66")..L["Hardcore: check the way there and skip risky shortcuts."].."|r" end
end,6)
function E:ConfirmHardcoreAdvance(fn)
    local step,idx,g=self:GetActiveStep()
    local risk=self:HardcoreRisk(step,g)
    if not risk or not self.ShowRouteNotice or self:GetSetting("hardcoreConfirm") == false then fn(); return end
    self:ShowRouteNotice({id="hardcoreConfirm",text=risk,buttons={{text=L["Continue"],fn=function()
        local now,n,guide=self:GetActiveStep(); if guide==g and idx==n and now==step then fn() end
    end},{text=L["Cancel"]}}})
end
E:RegisterSetting({key="hardcoreConfirm",section="safety",default=true,label="Ask before skipping a risky step (Hardcore)",tooltip="Ask before you skip past a risky hardcore step."})

-- Shared visual tokens and factories live in Theme.lua.
