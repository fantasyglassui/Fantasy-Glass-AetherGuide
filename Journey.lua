-- AetherGuide/Journey.lua
-- Journey preview (6.0 #6002): the next steps of your route and the zones
-- they pass, before you set off. "Coming up" (StepPreview.lua) lists the
-- next few steps; this looks further and groups them by zone: how many
-- steps and quests in each, about how much walking, and how you get from
-- one zone to the next (a flight, a boat, your Hearthstone or on foot, from
-- the same travel planner as the arrow, with the flight paths you know).
--
--   /ag journey        the next 30 steps by zone
--   /ag journey 60     look further (up to 120 steps)
-- The dashboard's home shows the zones ahead under Your journey, and the
-- side panel has a Journey button while you travel.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local J = {}
E.Journey = J

J.LOOK = 30
J.MAX = 120
J.LIMIT = 400          -- steps searched for the ones that apply to you
J.HOME = 5             -- zones shown on the dashboard

local TRAVEL = { FLY = true, TRAVEL = true, HEARTH = true, BOAT = true }

---------------------------------------------------------------------------
-- Pure: group steps into zone stretches
---------------------------------------------------------------------------
-- items = { { idx, step, zone (name), world = {cont,x,y} or nil } }.
-- Returns { { zone, first, last, steps, quests, yards, items } }.
function J.Stretches(items)
    local out, cur = {}, nil
    for _, it in ipairs(items or {}) do
        local zone = it.zone or "?"
        if not cur or cur.zone ~= zone then
            cur = { zone = zone, first = it.idx, last = it.idx, steps = 0, quests = 0, yards = 0, items = {}, seen = {} }
            out[#out + 1] = cur
        end
        cur.last = it.idx
        cur.steps = cur.steps + 1
        local q = it.step and tonumber(it.step.questId)
        if q and q > 0 and not cur.seen[q] then cur.seen[q] = true; cur.quests = cur.quests + 1 end
        local prev = cur.items[#cur.items]
        if prev and prev.world and it.world and prev.world.cont == it.world.cont then
            cur.yards = cur.yards + math.sqrt((prev.world.x - it.world.x) ^ 2 + (prev.world.y - it.world.y) ^ 2)
        end
        cur.items[#cur.items + 1] = it
    end
    for _, s in ipairs(out) do s.seen = nil end
    return out
end

-- The world spot that ends one stretch and starts the next: the last and
-- first steps with a place. Pure.
function J.Ends(a, b)
    local from, to
    for i = #a.items, 1, -1 do if a.items[i].world then from = a.items[i].world; break end end
    for _, it in ipairs(b.items) do if it.world then to = it.world; break end end
    return from, to
end

---------------------------------------------------------------------------
-- From the game
---------------------------------------------------------------------------
local function Describe(step)
    if E.DescribeStep then
        local ok, text = pcall(E.DescribeStep, E, step)
        if ok and text then return text end
    end
    return step.note or (E.QuestTitle and E:QuestTitle(step.questId)) or step.action or L["Step"]
end
J.Describe = Describe

local function FormatTime(s)
    if E.Pace and E.Pace.FormatTime then return E.Pace.FormatTime(s) end
    return ("%dm"):format(math.max(1, math.floor(s / 60 + 0.5)))
end

local function Speed() return E.Travel and E.Travel.Speed and E.Travel:Speed() or 7 end

function J:Items(guide, fromIdx, count)
    local out = {}
    for _, idx in ipairs(E:GetUpcomingSteps(guide, fromIdx, count, J.LIMIT)) do
        local step = guide.steps[idx]
        local where = E:GetStepWhere(step)
        local c, x, y = E:GetStepWorldPos(step)
        out[#out + 1] = { idx = idx, step = step, zone = where and where.zone or nil, world = x and { cont = c, x = x, y = y } or nil }
    end
    -- Steps with no place of their own belong to the zone around them.
    local last
    for _, it in ipairs(out) do if it.zone then last = it.zone elseif last then it.zone = last end end
    for i = #out, 1, -1 do if out[i].zone then last = out[i].zone elseif last then out[i].zone = last end end
    return out
end

-- How you get from one stretch to the next: text, seconds (or nil).
function J:Leg(a, b)
    for _, it in ipairs(a.items) do
        if TRAVEL[it.step.action] then
            return (L["the route says: %s"]):format(Describe(it.step)), nil
        end
    end
    local from, to = J.Ends(a, b)
    if not (from and to) then return nil end
    local T = E.Travel
    if T and T.Plan and T.Context then
        local ok, plan = pcall(T.Plan, T, from, to, T:Context())
        if ok and plan then
            local h = T:FirstHint(plan, from)
            if h and h.text then return h.text, plan.cost end
        end
    end
    if from.cont ~= to.cont then return L["another continent: a boat, zeppelin or portal"], nil end
    local d = math.sqrt((from.x - to.x) ^ 2 + (from.y - to.y) ^ 2)
    return L["on foot"], d / Speed()
end

-- Seconds a step takes you, from your pace log (nil until it knows).
local function PerStep(guide)
    local GT = E.GuideTime
    return GT and GT.YourStepSeconds and GT.YourStepSeconds(guide.id) or nil
end

-- The journey ahead: stretches with their leg to the next one. nil without
-- a guide. Kept for 10 seconds (the dashboard asks each time it draws), and
-- built again at once when the route changes (E.routeRevision: skips, route
-- choices, filters, the zone, your level, a new guide list).
local cache = {}
function J:Plan(count)
    local _, idx, guide = E:GetActiveStep()
    if not (guide and idx) then return nil end
    count = count or J.LOOK
    local now = GetTime and GetTime() or 0
    local rev = E.routeRevision or 0
    if cache.guide == guide and cache.idx == idx and cache.count == count and cache.rev == rev
        and now - (cache.at or -100) < 10 then
        return cache.stretches, guide
    end
    local stretches = J.Stretches(self:Items(guide, idx, count))
    for i = 1, #stretches - 1 do
        stretches[i].legText, stretches[i].legSeconds = self:Leg(stretches[i], stretches[i + 1])
    end
    cache.guide, cache.idx, cache.count, cache.at, cache.stretches, cache.rev = guide, idx, count, now, stretches, rev
    return stretches, guide
end

function J:Lines(count)
    local stretches, guide = self:Plan(count)
    if not stretches then return { L["Pick a guide first."] } end
    if #stretches == 0 then return { L["No steps ahead."] } end
    local steps = 0
    for _, s in ipairs(stretches) do steps = steps + s.steps end
    local out = { (#stretches == 1 and L["The next %d steps stay in %s."] or L["The next %d steps pass %d zones:"])
        :format(steps, #stretches == 1 and stretches[1].zone or #stretches) }
    local per = PerStep(guide)
    local walk, travel = 0, 0
    for i, s in ipairs(stretches) do
        local range = s.first == s.last and (L["step %d"]):format(s.first) or (L["steps %d-%d"]):format(s.first, s.last)
        local line = ("%d. %s: %s, %s"):format(i, s.zone, range, (s.quests == 1 and L["1 quest"] or L["%d quests"]):format(s.quests))
        if s.yards >= 50 then line = line .. ", " .. (L["about %d yards of walking"]):format(math.floor(s.yards / 50 + 0.5) * 50) end
        if per then line = line .. ", " .. (L["about %s at your pace"]):format(FormatTime(per * s.steps)) end
        out[#out + 1] = line
        walk = walk + s.yards
        if s.legText then
            out[#out + 1] = "   " .. (L["Then: %s"]):format(s.legText)
                .. (s.legSeconds and (" " .. (L["(about %s)"]):format(FormatTime(s.legSeconds))) or "")
            travel = travel + (s.legSeconds or 0)
        end
    end
    if travel > 0 then out[#out + 1] = (L["About %s of travel between zones."]):format(FormatTime(travel)) end
    return out
end

E:RegisterSlash("journey", function(rest)
    if E.ConnectedTrip and E.ConnectedTrip:Command(rest) then return end
    if E.CampaignEvidence and tostring(rest):lower():match("^%s*checks%s*$") then return E.CampaignJourney:Open("questChecks") end
    if E.CampaignPlaytest and tostring(rest):lower():match("^%s*playtest%s+1%s*$") then return E.CampaignPlaytest:TryOffer() end
    if E.CampaignPlaytest and tostring(rest):lower():match("^%s*playtest%s*$") then return E.CampaignPlaytest:Open() end
    if E.CampaignField and E.CampaignField:Command(rest) then return end
    if E.CampaignNavigation and tostring(rest):lower():match("^%s*navigation%s*$") then return E.CampaignJourney:Open("navigation") end
    if E.CampaignReadiness and tostring(rest):lower():match("^%s*readiness%s*$") then return E.CampaignJourney:Open("readiness") end
    if E.CampaignChains and tostring(rest):lower():match("^%s*chain%s*$") then return E.CampaignChains:Open() end
    if E.CampaignZones and E.CampaignZones:Command(rest) then return end
    if E.CampaignRouteReview and tostring(rest or ""):lower()=="routes" then return E.CampaignRouteReview:Open(E:GetActiveGuide()) end
    if E.CampaignRecovery and tostring(rest or ""):lower()=="recover" then return E.CampaignRecovery:Open() end
    if E.LevelingProfiles and E.LevelingProfiles:Command(rest) then return end
    if E.ClassProgression and tostring(rest or ""):lower()=="class" then return E.ClassProgression:Open() end
    if E.CampaignJourney and not tostring(rest or ""):match("%S") then return E.CampaignJourney:Open() end
    local n = tonumber(tostring(rest or ""):match("(%d+)"))
    if n then n = math.max(5, math.min(J.MAX, n)) end
    E:Print(L["Your journey ahead:"])
    for _, l in ipairs(J:Lines(n)) do AetherGuide.Out("  " .. l) end
end, L["the next steps of your route by zone, and how you travel between them (/ag journey 60)"])

---------------------------------------------------------------------------
-- The dashboard's home
---------------------------------------------------------------------------
local JOURNEY_ICON = "Interface\\Icons\\INV_Misc_Map02"

function J.HomeItems()
    local out = {}
    if E.CampaignJourney then
        local s,i,g=E:GetActiveStep()
        local start=not g and E.CampaignJourney:Starter()
        local text=g and (g.shortTitle or g.title) or (start and start.title)
        out[1]={text="Journey"..(text and "  /  "..text or ""),icon=JOURNEY_ICON,
            tip=function() return "Journey",{text or "Preview a starting point or resume your route."} end,
            click=function() E.CampaignJourney:Open() end}
    end
    local ok, stretches = pcall(J.Plan, J)
    if not ok or not stretches then return out end
    for i, s in ipairs(stretches) do
        if i > J.HOME then break end
        out[#out + 1] = {
            text = ("%s (%d)"):format(s.zone, s.steps),
            icon = JOURNEY_ICON,
            tip = function()
                local lines = {}
                for k, it in ipairs(s.items) do
                    if k > 8 then lines[#lines + 1] = (L["and %d more"]):format(#s.items - 8); break end
                    lines[#lines + 1] = ("%d. %s"):format(it.idx, Describe(it.step))
                end
                if s.legText then lines[#lines + 1] = (L["Then: %s"]):format(s.legText) end
                return s.zone, lines
            end,
            click = function()
                local c = E.slashCommands and E.slashCommands.journey
                if c then c.fn("") end
            end,
        }
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "journey", order = 51, head = L["Your journey"], items = J.HomeItems })
    if E.MyPins and E.MyPins.Items then
        D:AddHomeSection({ id = "places", order = 57, head = L["Your places"], items = E.MyPins.Items })
    end
end
