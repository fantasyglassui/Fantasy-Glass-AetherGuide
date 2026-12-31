-- AetherGuide/PerCharacter.lua
-- A guide per character (roadmap #89).
--
-- What each character keeps for itself (AetherGuideCharDB, WoW's
-- SavedVariablesPerCharacter): the guide it's on (activeGuideId), its step
-- (stepIndex), its place in every guide (guideProgress), skipped steps and
-- what they dropped (skippedSteps, skipGroups), route choices (routeChoices)
-- and the place on each route path (pathProgress),
-- dismissed suggestions, travel spots and gear it turned down.
-- What the account shares (AetherGuideDB): settings, the tracker's look and
-- position, and guides you imported or recorded (the guides themselves, not
-- anyone's place in them).
--
-- This file stamps the character's data with its name and realm. When the
-- data was made by a different character (a WTF folder copied to a new alt),
-- the place in the route is someone else's: AetherGuide then offers to find
-- this character's own starting point (StartAnywhere.lua) instead of trusting it.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

-- Fields that belong to one character. Anything here must never be read from
-- or written to AetherGuideDB.
Engine.PER_CHARACTER_FIELDS = {
    "activeGuideId", "stepIndex", "guideProgress", "skippedSteps", "skipGroups",
    "routeChoices", "pathProgress", "choiceProgress", "developmentSaveSchema", "dismissedZonePrompts", "levelStopsDismissed", "startOffer",
    "travel", "gearDismissed", "walkthroughRuns", "walkthroughReturn", "repeatLaps", "ownSettingsOn", "ownSettings", "splits",
    "campaignXPCheckpoints",
    "guideSeen", -- SavedData.lua
    "talentSpec",
}

function Engine:CharacterKey()
    local name = UnitName and UnitName("player")
    if not name or name == "" then return nil end
    local realm = GetRealmName and GetRealmName() or ""
    return name .. "-" .. (realm or "")
end

-- Called when the engine is ready: notes whether this character is new to
-- AetherGuide (no guide saved) or its saved place came from another character.
Engine.charDataFresh = false
Engine.charDataFromElsewhere = false

local events = AetherGuide:EventFrame("PerCharacter")
AetherGuide.SafeRegister(events, "ADDON_LOADED")
events:SetScript("OnEvent", Engine:Guard("per character", function(_, event, name)
    if name ~= ADDON_NAME then return end
    -- Saved variables are in place now; Core may or may not have filled in
    -- defaults yet, so only look at what was saved.
    local cdb = AetherGuideCharDB
    Engine.charDataFromElsewhere = false
    Engine.charDataFresh = not (type(cdb) == "table" and cdb.activeGuideId)
end))

Engine:RegisterCallback("ENGINE_READY", function()
    local cdb = AetherGuideCharDB
    if not cdb then return end
    local me = Engine:CharacterKey()
    if not me then return end
    if cdb.owner and cdb.owner ~= me and not Engine.charDataFresh then
        Engine.charDataFromElsewhere = true
    end
    cdb.owner = me
end)

---------------------------------------------------------------------------
-- 9.0 (9277): a portable snapshot of guide progress
---------------------------------------------------------------------------
-- Each guide this character has a place in, as the guide's id, the place
-- and the stable identity of the step there (RouteCodec.lua): nothing else,
-- so no names and nothing said in chat. A snapshot is sealed with a
-- checksum (9278) and checked against the guides you have before anything
-- is used: the same step at the same place, the step moved (its place is
-- found again), the guide changed so the step is gone, or the guide isn't
-- installed. Only matching places are taken, and only when you say so.
--   /ag savedata progress export
--   /ag savedata progress import <text>, then /ag savedata progress apply
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local PC = {}
Engine.PortableProgress = PC
PC.PREFIX = "AGP1:"
PC.MAX_GUIDES = 400

local function Enc(s) return (tostring(s):gsub("[%%;|=:]", function(c) return ("%%%02X"):format(c:byte()) end)) end
local function Dec(s) return (tostring(s):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end

local function Identity(g, i)
    local s = g and g.steps and g.steps[i]
    if not s then return i and g and g.steps and i > #g.steps and "end" or nil end
    local ok, id = pcall(Engine.StableStepIdentity, Engine, s)
    return ok and type(id) == "string" and id or nil
end

PC.MAX_BYTES = 65536
PC.Identity = Identity
local function Wire(r)
    return ("%s|%d|%s"):format(Enc(r.id), r.index, Enc(r.step))
end
local function Valid(i)
    return i and i>=1 and i<10000000 and math.floor(i)==i
end

-- Budget the final sealed wire format, including separators and escaped IDs.
function PC.Collect(cdb,getGuide)
    local out, omitted, places, ids = {}, {}, {}, {}
    cdb=type(cdb)=="table" and cdb or {}
    local function add(id,i)
        if type(id)~="string" then return end
        if places[id]==nil then ids[#ids+1]=id end
        places[id]=tonumber(i) or false
    end
    for id,i in pairs(type(cdb.guideProgress)=="table" and cdb.guideProgress or {}) do add(id,i) end
    local active=cdb.activeGuideId
    add(active,cdb.stepIndex)
    table.sort(ids,function(a,b)
        if a==b or b==active then return false end
        return a==active or a<b
    end)
    local bytes=#Engine.SettingsShare.Seal(PC.PREFIX,"")
    for _,id in ipairs(ids) do
        local i=places[id]
        local g=getGuide(id)
        local r={id=id,index=i}
        local why
        if id=="" or id:find("%c") or not Valid(i) then why="invalid"
        elseif not (g and type(g.steps)=="table" and #g.steps>0) then why="unresolved"
        elseif i>#g.steps+1 then why="past end"
        else
            r.step=Identity(g,i)
            if not r.step or r.step=="" or r.step:find("%c") then why="identity"
            elseif #out>=PC.MAX_GUIDES then why="row limit"
            else
                local size=#Wire(r)+(#out>0 and 1 or 0)
                if bytes+size>PC.MAX_BYTES then why="byte limit"
                else bytes=bytes+size;out[#out+1]=r end
            end
        end
        if why then omitted[#omitted+1]={id=id,reason=why} end
    end
    table.sort(out,function(a,b)return a.id<b.id end)
    return out,omitted,bytes
end

function PC.Encode(rows)
    local parts = {}
    for _, r in ipairs(rows) do parts[#parts + 1] = Wire(r) end
    local SS = Engine.SettingsShare
    return SS.Seal(PC.PREFIX, table.concat(parts, ";"))
end

-- text -> rows, or nil and why ("prefix", "corrupt", "nothing"). Pure.
function PC.Decode(text)
    local SS = Engine.SettingsShare
    if type(text) ~= "string" or #text > PC.MAX_BYTES then return nil, "prefix" end
    local body, why = SS.Unseal(PC.PREFIX, text)
    if not body then return nil, why end
    if body:match("^;") or body:match(";$") or body:find(";;",1,true) then return nil,"corrupt" end
    local rows, seen = {}, {}
    for part in body:gmatch("[^;]+") do
        local id, idx, step = part:match("^([^|]+)|(%d+)|([^|]+)$")
        if not id then return nil, "corrupt" end
        id,idx,step=Dec(id),tonumber(idx),Dec(step)
        if #rows>=PC.MAX_GUIDES or seen[id] or not Valid(idx) or id:find("%c") or step:find("%c") then return nil,"corrupt" end
        seen[id]=true
        rows[#rows+1]={id=id,index=idx,step=step}
    end
    if #rows == 0 then return nil, "nothing" end
    return rows
end

-- AGP1 contains no layout proof. An old end is historical information.
function PC.Check(rows,getGuide)
    local counts={same=0,moved=0,changed=0,missing=0,ambiguous=0,finished=0}
    for _,r in ipairs(rows) do
        local g=getGuide(r.id)
        r.to=nil
        if not (g and type(g.steps)=="table" and #g.steps>0) then r.state="missing"
        elseif r.step=="end" then r.state="finished"; r.length=#g.steps
        else
            local found
            r.state="changed"
            for i=1,#g.steps do
                if Identity(g,i)==r.step then
                    if found then found=nil;r.state="ambiguous";break end
                    found=i
                end
            end
            if found then r.to=found;r.state=found==r.index and "same" or "moved" end
        end
        counts[r.state]=counts[r.state]+1
    end
    return counts
end

local function Guide(id) return Engine.GetGuide and Engine:GetGuide(id) or nil end

function PC:Export()
    local rows,omitted=PC.Collect(AetherGuideCharDB, Guide)
    return PC.Encode(rows),omitted
end

function PC:Plan(text)
    local rows, why = PC.Decode(text)
    if not rows then return nil, why end
    local plan = { rows = rows, counts = PC.Check(rows, Guide) }
    if self.Review then self:Review(plan,text) end
    return plan
end

-- Take the places that matched (same or moved). The active guide and step
-- aren't changed. Returns how many were taken.
function PC:Apply(plan, cdb, selection)
    if self.ApplyReview then return self:ApplyReview(plan,cdb or AetherGuideCharDB,selection) end
    cdb = cdb or AetherGuideCharDB
    if not (plan and type(cdb) == "table") then return 0 end
    cdb.guideProgress = type(cdb.guideProgress) == "table" and cdb.guideProgress or {}
    local n = 0
    for _, r in ipairs(plan.rows) do
        if (r.state == "same" or r.state == "moved") and r.to then cdb.guideProgress[r.id] = r.to; n = n + 1 end
    end
    return n
end

function PC.Command(rest)
    local word, more = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = word:lower()
    local function Say(t) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. t) end
    if PC.ReviewCommand and PC.ReviewCommand(word,more,Say) then return end
    if word == "export" then
        local text = PC:Export()
        if Engine.OpenCopyText then Engine.OpenCopyText(L["Your guide progress"], text) else Say(text) end
    elseif word == "import" then
        local plan, why = PC:Plan(more)
        if not plan then
            Say(why == "corrupt" and L["that snapshot was changed or cut on the way (its checksum doesn't match), so nothing was taken."]
                or L["that text isn't a guide progress snapshot. Copy it again from /ag savedata progress export."])
            return
        end
        PC.pending = plan
        if PC.ShowReview then return PC.ShowReview(plan,Say) end
        local c = plan.counts
        Say((L["snapshot checked: %d places match, %d found again after the guide moved them, %d gone because the guide changed, %d guides not installed. Nothing has changed yet."]):format(c.same, c.moved, c.changed, c.missing))
        if c.same + c.moved > 0 then AetherGuide.Out("  " .. L["/ag savedata progress apply takes the places that match."]) end
    elseif word == "apply" then
        if not PC.pending then Say(L["no snapshot waiting. /ag savedata progress import <text> first."]); return end
        local n = PC:Apply(PC.pending)
        PC.pending = nil
        Say((L["took the place in %d guides. Your current guide and step are as they were."]):format(n))
    else
        Say(L["/ag savedata progress export copies your place in every guide; import <text> checks one, apply takes it."])
    end
end
