-- Session-only diagnostics. Only fixed categories and numbers cross the copy boundary.
local E=AetherGuide
local H={recording=false,samples={},owners={},MAX=64,AGE=300,dropped=0}
E.RuntimeHealth=H

local function finite(x) return type(x)=="number" and x>=0 and x<math.huge end
local function seconds()
    local ok,t=pcall(GetTime or time or (os and os.time))
    if ok and finite(t) then return t end
end
function H:Clock()
    if not debugprofilestop then return end
    local ok,t=pcall(debugprofilestop)
    if ok and finite(t) then return t end
end
local function elapsed(start)
    if not finite(start) then return end
    local now=H:Clock()
    if now and now>=start then return now-start end
end

-- Never use caller-supplied labels as report text or unbounded storage keys.
local labels={"Core","UI","GlassTracker","Atlas","GuideEvidence","adventureDirector","Modules",
    "Performance","CampaignLoader","Adaptive","PriceAlerts","extension","other"}
local known={}
for _,label in ipairs(labels) do known[label]=true end
local function bucket(owner)
    if known[owner] then return owner end
    if type(owner)=="string" and owner:sub(1,10)=="essential:" and known[owner:sub(11)] then return owner:sub(11) end
    if type(owner)=="string" and owner:sub(1,4)=="ext:" then return "extension" end
    return "other"
end
function H:Prune()
    local now=seconds()
    while self.samples[1] do
        local t=self.samples[1].at
        if now and now>=t and now-t<self.AGE then break end
        table.remove(self.samples,1)
    end
    if self.active and (not now or now<self.active.at or now-self.active.at>=self.AGE) then self.active=nil end
end
function H:Stop()
    self.recording,self.active=false,nil
end
function H:Clear()
    self:Stop()
    self.samples,self.owners,self.dropped,self.longest={},{},0,nil
end
function H:Start()
    self:Prune()
    self.recording=true
end
local function counters(owner)
    local tag=bucket(owner)
    local row=H.owners[tag]
    if not row then
        row={calls=0,jobs=0,failures=0,cancelled=0}
        H.owners[tag]=row
    end
    return row
end
local function maximum(row,key,ms)
    if finite(ms) then row[key]=math.max(row[key] or 0,ms) end
end
function H:Listener(owner,start)
    local row=counters(owner)
    row.calls=row.calls+1
    maximum(row,"listener",elapsed(start))
end
function H:Failure(owner)
    local row=counters(owner)
    row.failures=row.failures+1
end
function H:Cancelled(owner,n)
    local row=counters(owner)
    row.cancelled=row.cancelled+n
end
function H:Job(owner,duration,queued,before,completion,frame,budget)
    local row=counters(owner)
    row.jobs=row.jobs+1
    if not finite(duration) then return end
    maximum(row,"batch",duration)
    if duration>0.25 then row.slow=(row.slow or 0)+1 end
    if finite(frame) and finite(budget) and frame>budget then
        row.overruns=(row.overruns or 0)+1
        maximum(row,"overBy",frame-budget)
    end
    maximum(row,"completion",elapsed(completion))
    if finite(queued) and finite(before) then maximum(row,"wait",before-queued) end
end

-- An accepted receipt is the only start. A stale redraw, or one for a
-- different step, cannot complete the measurement.
function H:BeginStep(start)
    self:Prune()
    local now=seconds()
    if not now then return end
    if #self.samples>=self.MAX then table.remove(self.samples,1) end
    local sample={at=now,start=start}
    self.samples[#self.samples+1]=sample
    self.active=sample
end
function H:Decision()
    local s=self.active
    if s and not s.closed then s.decision=elapsed(s.start);s.evaluating=true end
end
function H:Publish(revision)
    local s=self.active
    if not s then return end
    if s.closed then self.active=nil;return end
    if s.evaluating then
        s.revision,s.published,s.visible,s.shown=revision,elapsed(s.start),nil,nil
    end
end
function H:Tracker(guide,step,index)
    local s=self.active
    if not s or not s.revision or s.shown or not guide or not step then return end
    local p=E.JourneyState:Current()
    if p and p.revision==s.revision and p.guide==guide.id and p.index==index
        and p.quest==step.questId and p.action==step.action then
        s.shown,s.visible=true,elapsed(s.start)
        if s.closed then self.active=nil end
    end
end
function H:Dispatch(event,start,game)
    if not self.recording then return end
    local duration=elapsed(start)
    if duration then self.longest=math.max(self.longest or 0,duration) end
    if game and event=="QUEST_TURNED_IN" and self.active then
        self.active.closed=true
        if self.active.shown or not self.active.revision then self.active=nil end
    end
end

local function ms(x) return finite(x) and ("%.2fms"):format(x) or "-" end
function H:Report()
    self:Prune()
    local paused=0
    for _ in pairs(E.disabledFeatures) do paused=paused+1 end
    local j=E.jobMetrics
    local lines={
        "AetherGuide Campaign 4 · "..(self.recording and "recording" or "recording off"),
        ("Listeners %d · game %d · paused %d · suppressed %d"):format(E:ListenerCount(),E:GameListenerCount(),paused,self.dropped),
        ("Pending jobs %d · loads %d · cancellations %d · overruns %d"):format(#E:JobsPending(),E:PendingLoads(),j.cancelled,j.overruns)
    }
    lines[#lines+1]=("Peak queue %d / frame %s / timer fallbacks %d / coarse clock %d / nested updates ignored %d"):format(
        j.peakQueue or 0,ms(j.peakFrameMs),j.timerFallbacks or 0,j.clockFallbacks or 0,j.reentry or 0)
    if E.Startup and E.Startup.events then
        local r=E.FoundationRecovery
        if r then lines[#lines+1]=("Redraw retries %d · recovered %d · stale %d"):format(r.retries,r.recovered,r.discarded) end
        local t=E.Startup.events
        local function mark(k) return ms(t[k] and t[k].ms) end
        lines[#lines+1]=("Startup core %s · objective %s · tracker %s · waypoint %s · optional %s"):format(
            mark("core"),mark("objective"),mark("tracker"),mark("waypoint"),mark("optional"))
    end
    if E.Performance and E.Performance.MemorySnapshot then
        local m=E.Performance:MemorySnapshot()
        lines[#lines+1]=("Derived entries %d/%d · peak %d · builds %d · evicted %d · expired %d"):format(m.entries,m.limit,m.peak,m.builds,m.evicted,m.expired)
        lines[#lines+1]=("Pool controls %d active · %d idle · %d created · %d retired"):format(m.used,m.free,m.made,m.dropped)
        local groups={}
        for _,c in ipairs(m.byCache) do
            local tag=bucket(c.owner)
            local g=groups[tag] or {entries=0,builds=0,evictions=0}
            groups[tag]=g
            g.entries,g.builds,g.evictions=g.entries+c.size,g.builds+c.builds,g.evictions+c.evicted
        end
        for _,tag in ipairs(labels) do
            local g=groups[tag]
            if g then lines[#lines+1]=("%s cache · entries %d · builds %d · evictions %d"):format(tag,g.entries,g.builds,g.evictions) end
        end
    end
    lines[#lines+1]=("Longest dispatch %s · recent hand-ins %d"):format(ms(self.longest),#self.samples)
    local s=self.samples[#self.samples]
    if s then
        lines[#lines+1]=("Last hand-in to evaluation %s · publication %s · tracker %s"):format(ms(s.decision),ms(s.published),ms(s.visible))
    end
    for _,tag in ipairs(labels) do
        local r=self.owners[tag]
        if r then
            lines[#lines+1]=("%s · calls %d max %s · batches %d max %s · wait %s · finish %s · cancelled %d · errors %d"):format(
                tag,r.calls,ms(r.listener),r.jobs,ms(r.batch),ms(r.wait),ms(r.completion),r.cancelled,r.failures)
            if r.slow or r.overruns then
                lines[#lines+1]=("%s / over 0.25ms %d / frame overruns %d / largest excess %s"):format(
                    tag,r.slow or 0,r.overruns or 0,ms(r.overBy))
            end
        end
    end
    return table.concat(lines,"\n")
end

function H:Command(rest)
    local cmd=(rest or ""):match("^%s*(%S+)") or ""
    if cmd=="start" then self:Start()
    elseif cmd=="stop" then self:Stop()
    elseif cmd=="clear" then self:Clear()
    elseif cmd=="trim" and E.Performance then
        if E.AdventureDirector and E.AdventureDirector.Forget then E.AdventureDirector:Forget() end
        E.Performance:TrimDerived(0)
    elseif cmd=="copy" and E.OpenCopyText then
        E.OpenCopyText("AetherGuide · Performance",self:Report())
        return
    elseif cmd~="" and cmd~="preview" then
        E.Out("/ag perf start, stop, preview, copy, clear, trim")
        return
    end
    for line in self:Report():gmatch("[^\n]+") do E.Out(line) end
end
