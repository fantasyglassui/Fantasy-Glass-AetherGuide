-- AetherGuide/ConceptACards.lua
-- Concept A: what each view and each inside page shows (ConceptA.lua has the
-- overview). Everything is read from other modules and never made up: an
-- empty card says what it's missing.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not C then return end
local U = C.U
local Safe, Plain, Str, Finite, Clamp, Setting = U.Safe, U.Plain, U.Str, U.Finite, U.Clamp, U.Setting

---------------------------------------------------------------------------
-- Card and button makers
---------------------------------------------------------------------------
local function Action(label, word, arg) return { label = label, run = function() C:Launch(word, arg) end } end
-- An activity center page, shown inside the window.
local function Page(label, key) return { label = label, run = function() C:OpenEmbedded(key, label) end } end
local function Classic(label, view, section) return { label = label, run = function() C:Classic(view, section) end } end
local function Row(label, run, tip) return { label = label, run = run, tip = tip } end
local function Card(title, lines, actions, progress, map, key, icon)
    return { title = title, lines = lines or {}, actions = actions or {}, progress = progress, map = map, key = key, icon = icon }
end
local function ToolCard(title, description, actions, icon) return Card(title, { description }, actions, nil, nil, nil, icon) end
C.Card = Card

---------------------------------------------------------------------------
-- Reading the guide
---------------------------------------------------------------------------
local function Describe(s)
    local v = Str(Safe(E.DescribeStep, E, s))
    if v ~= "" then return v end
    return Str(s and (s.note or s.action))
end
C.Describe = Describe

-- Modern Glass words for a step: the verb and what, with a space ("Turn in
-- Goldtooth", "Accept Find the Lost Guards") as the design has them. The
-- engine's own wording (DescribeStep, "Turn in: Goldtooth") stays for the
-- classic tracker, the dashboard and other add-ons. Pure but for the step's
-- words.
function C.GlassWording(text, action)
    if type(text) ~= "string" then return text end
    local verb = E.ACTION_WORDS and E.ACTION_WORDS[action]
    if type(verb) == "string" and verb ~= "" and text:sub(1, #verb + 2) == verb .. ": " then
        return verb .. " " .. text:sub(#verb + 3)
    end
    return text
end
function C.GlassDescribe(s)
    return C.GlassWording(Describe(s), type(s) == "table" and s.action or nil)
end

-- An NPC's name as it reads on screen: the NPC data keeps a nickname in
-- quotes ('"Auntie" Bernice Stonefield'); Modern Glass shows it without them.
function C.PlainNpcName(name)
    if type(name) ~= "string" then return name end
    return (name:gsub('"', ""):gsub("%s%s+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
end

function C:Active()
    local s, i, g = Safe(E.GetActiveStep, E)
    return s, i or 1, g
end

-- Progress through a guide: share (0..1) and "done / total", or nil.
function C:Progress(g)
    if not g then return nil end
    local a, b = Safe(E.GetApplicableProgress, E, g)
    a, b = Finite(a), Finite(b)
    if a and b and b > 0 then return Clamp(a / b, 0, 1), ("%d / %d"):format(a, b) end
    return nil
end

-- The next few steps that apply to you, from step i on.
function C:Steps(g, i, max)
    local out = {}
    if not (g and type(g.steps) == "table") then return out end
    i = math.max(1, math.floor(Finite(i) or 1))
    max = math.min(50, math.max(0, math.floor(Finite(max) or 5)))
    if max == 0 then return out end
    local stop = math.min(#g.steps, i + 250)
    for j = i, stop do
        local s = g.steps[j]
        if type(s) == "table" and Safe(E.IsStepApplicable, E, s) ~= false and not Safe(E.IsStepSkipped, E, g.id, j) then
            out[#out + 1] = { step = s, index = j }
            if #out >= max then break end
        end
    end
    return out
end

-- Up to five upcoming guide points on the first one's map: where each step
-- is, nothing in between. A picture of where, not a path to walk.
function C:RoutePoints(g, i, objective)
    local map, points, nextMap, missing, nextStep = nil, {}, nil, 0, nil
    local stops = objective and { { step = objective, index = i } } or self:Steps(g, i, 5)
    for _, r in ipairs(stops) do
        local m, x, y = Safe(E.GetStepPoint, E, r.step)
        m, x, y = Finite(m), Finite(x), Finite(y)
        if m and m > 0 and m % 1 == 0 and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            if not map then map = m end
            if m ~= map then nextMap, nextStep = m, r; break end
            points[#points + 1] = { x = x, y = y, index = r.index, step = r.step }
        else
            missing = missing + 1
        end
    end
    local info = map and C_Map and C_Map.GetMapInfo and Safe(C_Map.GetMapInfo, map)
    local name = type(info) == "table" and Str(info.name) or ""
    if name == "" then name = L["Reference locations"] end
    local player
    if objective and map and C_Map and Safe(C_Map.GetBestMapForUnit, "player") == map then
        local position = Safe(C_Map.GetPlayerMapPosition, map, "player")
        if position then
            local x, y = Finite(Plain(position.x)), Finite(Plain(position.y))
            if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then player = { x = x, y = y } end
        end
    end
    -- 10.0: the way from you to the destination, as the travel planner
    -- has it on this map (the terrain route's next points, TerrainNavigation
    -- via GetTravelHint), for the step you're on only. None: a straight line.
    local path = player and C.RoutePath(objective, map, player) or nil
    return { mapID = map, points = points, name = name, nextMapID = nextMap, nextStep = nextStep,
        missing = missing, guideID = g and g.id, focused = objective ~= nil, player = player, path = path }
end

-- The route's next points from you to the step's place on map (0-1),
-- thinned to at most C.ROUTE_PATH_POINTS, or nil. Only the active step's
-- travel hint is read (the arrow already asks for it, so it is cached).
C.ROUTE_PATH_POINTS = 13
function C.RoutePath(step, map, player)
    if not (step and map and E.GetTravelHint) then return nil end
    local active = Safe(E.GetActiveStep, E)
    if active ~= step then return nil end
    local hint = Safe(E.GetTravelHint, E, step)
    if type(hint) ~= "table" or hint.referenceMap ~= map or type(hint.referencePoints) ~= "table" then return nil end
    local all = {}
    for _, p in ipairs(hint.referencePoints) do
        local x, y = type(p) == "table" and Finite(p.x), type(p) == "table" and Finite(p.y)
        if not (x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1) then return nil end
        all[#all + 1] = { x = x, y = y }
    end
    if #all < 2 then return nil end
    local keep, out = C.ROUTE_PATH_POINTS, {}
    if #all <= keep then return all end
    for k = 0, keep - 1 do
        out[#out + 1] = all[math.floor(k * (#all - 1) / (keep - 1) + 0.5) + 1]
    end
    return out
end

---------------------------------------------------------------------------
-- Professions (Branches.lua: what the game shows)
---------------------------------------------------------------------------
C.PROFESSIONS = { "Herbalism", "Mining", "Skinning", "Alchemy", "Blacksmithing", "Enchanting", "Engineering",
    "Leatherworking", "Tailoring", "Cooking", "Fishing", "First Aid", "Jewelcrafting", "Inscription" }

local function Professions()
    local out = {}
    local b = E.Branches
    if not b then return out end
    for _, n in ipairs(C.PROFESSIONS) do
        local s = Finite(Safe(b.GetProfessionSkill, b, n))
        local cap = Finite(Safe(b.GetProfessionCap, b, n))
        if s and s > 0 then out[#out + 1] = { name = n, skill = s, cap = cap } end
    end
    return out
end

local function SkillText(p)
    return ("%d / %s"):format(p.skill, p.cap and tostring(p.cap) or "?")
end

function C:ProfessionRows()
    local out = {}
    for _, p in ipairs(Professions()) do
        local n = p.name
        local r = Row(L[n], function()
            C.prof = n
            C.profTab = "overview"
            C:Render()
        end)
        -- For the profession list: its icon, a skill meter, the one picked.
        r.icon, r.selected, r.value = n, C.prof == n, SkillText(p)
        r.progress = p.cap and p.cap > 0 and Clamp(p.skill / p.cap, 0, 1) or nil
        out[#out + 1] = r
    end
    if #out == 0 then out[1] = L["No professions seen yet. Open your profession window or skills."] end
    return out
end

---------------------------------------------------------------------------
-- The cards
---------------------------------------------------------------------------
local function SkillCard()
    local list = Professions()
    local selected
    for _, p in ipairs(list) do if p.name == C.prof then selected = p end end
    selected = selected or list[1]
    if not selected then
        return Card(L["Profession progress"], { L["No professions seen yet."] }, { Page(L["Open professions"], "professions") },
            nil, nil, "profession")
    end
    C.prof = selected.name
    local p = selected
    local share = p.cap and p.cap > 0 and Clamp(p.skill / p.cap, 0, 1) or nil
    return Card(L[p.name], { SkillText(p), L["Skill as the game shows it. A profession guide has the next checked step."] },
        { Page(L["Profession guide"], "skill:" .. p.name) }, share, nil, "profession")
end

local function GuideCard(g, s)
    if not g then
        local lines = { L["No guide is selected."] }
        if C.tab == "home" and C.RecommendedCard then
            local recommended = C:RecommendedCard()
            for _, row in ipairs(recommended.lines or {}) do
                if #lines >= C.MAX_ROWS then break end
                lines[#lines + 1] = row
            end
        end
        return Card(L["Current guide"], lines,
            { Page(L["Resume campaign"], "@campaignresume"), C.BrowseAction(L["Choose a guide"], "recommended"), C.BrowseAction(L["Browse guides"], "all") }, nil, nil, "guide")
    end
    local share, counts = C:Progress(g)
    local progressLine = counts and (L["Steps: %s"]):format(counts) or L["Progress isn't known yet."]
    local lines = { Str(g.title), progressLine, Describe(s) }
    local hero = C.tab == "home" and type(s) == "table"
    if hero then
        local note = Str(Safe(E.GetStepNote, E, s) or s.note)
        local objective = note ~= "" and note or Describe(s)
        lines[3] = { label = objective, subtitle = L["What to do now"] }
    end
    local handoff = not s and Safe(E.CampaignHandoff, E, g)
    if handoff then
        lines[3] = handoff.terminal and L["Level cap"] or L["Next chapter: %s"]:format(Str(handoff.title))
        if handoff.target then
            local label = handoff.terminal and L["Level %d of %d."] or L["Level %d of %d needed for the next chapter."]
            lines[4] = label:format(handoff.level, handoff.target)
        end
        local actions = {
            Page(L["Resume campaign"], "@campaignresume"),
            C.BrowseAction(L["Browse guides"], "all"),
        }
        if handoff.terminal then table.remove(actions, 1) end
        if handoff.target and E.CampaignContinuity and E.CampaignContinuity.SayBridge then
            table.insert(actions, 1, Action(L["Review level-gap route"], "campaign", "bridge"))
        end
        return Card(L["Current guide"], lines, actions, share, nil, "guide")
    end
    local d = Card(L["Current guide"], lines,
        { { label = L["Continue guide"], run = function() C:Hide() end }, C.BrowseAction(L["Choose a guide"], "recommended"),
            { label = L["Preview guide"], run = function() if C.GuidePreview then C:GuidePreview(g.id) end end } },
        share, nil, "guide")
    local continuity = E.CampaignContinuity
    if hero and continuity and continuity.PickupLevelGap and continuity:PickupLevelGap(s) then
        table.insert(d.actions, 1, Action(L["Review level-gap route"], "campaign", "bridge"))
    end
    if hero and continuity and continuity.StepRecovery and Safe(continuity.StepRecovery, continuity, s, g) then
        table.insert(d.actions, 1, Page(L["Recover this step"], "@steprecovery"))
    end
    if hero then d.actions[#d.actions + 1] = Page(L["Resume campaign"], "@campaignresume") end
    d.fullObjective = hero
    return d
end

local function RouteCard(g, i)
    local route = C:RoutePoints(g, i)
    local lines = { L["Where the next steps are. Not a checked walking path."] }
    if route.points[1] and i and route.points[1].index ~= i then
        lines[1]=L["Current step has no pin. Showing later locations."]
    end
    if #route.points > 0 then
        lines[#lines + 1] = route.name
        if C.tab == "routes" then
            for k, point in ipairs(route.points) do
                if #lines >= C.MAX_ROWS - (route.nextMapID and 1 or 0) - ((route.missing or 0)>0 and 1 or 0) then break end
                local n=E.TerrainNavigation
                local e=n and n.BasePointEvidence and n:BasePointEvidence(point.step,route.mapID,point.x,point.y)
                local subtitle=e and (e.base=="ground" and L["Dry base cell"] or e.alternateDryFloor and L["Alternate dry floor recorded"] or e.base=="water" and L["Water location; approach unverified"] or L["Endpoint requires review"])
                lines[#lines + 1] = { label = ("%.1f, %.1f"):format(point.x * 100, point.y * 100), subtitle=subtitle, number = point.index, selected = point.index == i }
            end
        end
    end
    if route.nextMapID and #lines < C.MAX_ROWS then
        local info = C_Map and C_Map.GetMapInfo and Safe(C_Map.GetMapInfo, route.nextMapID)
        local name = type(info) == "table" and Str(info.name) or ""
        if name == "" then name = "#" .. tostring(route.nextMapID) end
        local destination = route.nextStep
        local subtitle = destination and Str(Safe(E.GetStepNote, E, destination.step) or destination.step.note or Describe(destination.step))
        lines[#lines + 1] = {
            label = L["Next map"] .. ": " .. name,
            subtitle = subtitle ~= "" and subtitle or nil,
            number = destination and destination.index,
        }
    end
    if #route.points == 0 then
        lines[#lines + 1] = L["No reference locations available."]
    elseif route.missing > 0 and #lines < C.MAX_ROWS then
        lines[#lines + 1] = (L["Steps without locations: %d"]):format(route.missing)
    end
    local d = Card(L["Route preview"], lines,
        { Page(L["Travel itinerary"], "@travelitinerary"), Page(L["Route shape"], "routeopt") }, nil, #route.points > 0 and route or nil, "route")
    if C.tab == "home" then
        table.insert(d.actions, 1, { label = L["Routes"], run = function() C:SetTab("routes") end })
        if route.points and #route.points > 0 then
            local stops = {}
            for _, row in ipairs(C:Steps(g, i, 5)) do
                stops[#stops + 1] = { label = Describe(row.step), number = row.index, selected = row.index == i }
            end
            if #stops > 0 then d.lines, d.sideRoute = stops, true end
        end
    end
    -- The Routes view gives the map more room.
    d.mapHeight = C.tab == "routes" and 260 or 190
    return d
end

-- A side-by-side route leg directory: evidence follows the visible authored
-- coordinates, not the dotted illustration or a fabricated shortest path.
function C:CampaignBaseReviewCard(route)
    local n=E.TerrainNavigation
    local coverage=n and n.KalimdorCoverage and n:KalimdorCoverage(route.mapID)
    if not coverage or not n.BasePreviewEvidence then return nil end
    local lines,actions={},{}
    if coverage.frame=="mismatch" then
        lines[1]=L["Two map frames disagree. Live comparison is required."]
        local result=n:LiveFrameStatus(route.mapID)
        local modeled
        if result and (result.status=="native" or result.status=="reference") then
            result,modeled=n:FramePreview(route)
        end
        if result then
            local labels={native=L["Live frame matches AetherGuide native"],reference=L["Live frame matches continental reference"],neither=L["Live frame matches neither reference"],ambiguous=L["Both frames match; selection uncertain"],combat=L["Leave combat before checking a route."],unavailable=L["Live map conversion unavailable"]}
            lines[2]=labels[result.status] or L["Live map conversion unavailable"]
            if result.nativeError and result.referenceError then lines[3]=(L["Native error: %.1f yd · Reference error: %.1f yd"]):format(result.nativeError,result.referenceError) end
        end
        if modeled then
            lines[1]=L["Map coordinates checked against the client."]
            if modeled.legs>0 then
                lines[4]=L["Modeled distance for %d of %d eligible legs: %.1f yd."]:format(modeled.legs,modeled.total,modeled.yards)
            else
                lines[4]=L["No verified distance data for these steps."]
            end
            if modeled.excluded>0 then lines[5]=L["Excluded gaps, transport or dynamic locations: %d."]:format(modeled.excluded) end
        end
        actions[1]={label=L["Compare live map frames"],run=function() n:CheckLiveFrame(route.mapID);C:Render() end}
    elseif coverage.frame~="aligned" then lines[1]=L["No comparable offline map frame."]
    else
        local proof=n:BasePreviewEvidence(route)
        if proof.total>0 then
            lines[1]=(L["Dry base connections: %d of %d preview pairs."]):format(proof.connected,proof.total)
            if proof.costed and proof.costed>0 then
                lines[1]=lines[1].."\n"..(L["Modeled subtotal: %.0f yd (%d of %d legs)"]):format(proof.modeledYards,proof.costed,proof.total)
            end
            if proof.layeredCosted and proof.layeredCosted>0 then
                lines[1]=lines[1].."\n"..(L["Directed dry-layer subtotal: %.0f yd (%d of %d legs)"]):format(proof.layeredYards,proof.layeredCosted,proof.total)
            end
            for _,d in ipairs(proof.details) do
                if #lines>=C.MAX_ROWS-1 then break end
                local label=d.status=="connected" and L["Shared dry base component"] or d.status=="different" and L["Different base components; other routes unknown"] or L["Endpoint or adjacency unverified"]
                if d.modeledYards~=nil then label=label.." · "..(L["Modeled cell-center distance: %.0f yd"]):format(d.modeledYards)
                elseif d.status=="connected" then label=label.." · "..L["Distance not modeled"] end
                if d.layeredYards~=nil then
                    if d.layeredBridge then label=L["Different base components; dry-layer route modeled"] end
                    label=label.."\n"..(L["Directed dry-layer model: %.0f yd · %d floor nodes · %d arcs"]):format(d.layeredYards,d.layeredFloorNodes,d.layeredArcs)
                    if d.layeredReverseYards~=nil and d.layeredReverseYards~=d.layeredYards then
                        label=label.."\n"..(L["Forward %.2f yd · Reverse %.2f yd"]):format(d.layeredYards,d.layeredReverseYards)
                    end
                end
                if not d.layeredYards then
                    if d.searchFailure=="disconnected" then
                        label=L["No connection in the offline dry graph."]
                    elseif d.searchFailure=="limit" then
                        label=L["Offline search limit reached. Connection unknown."]
                    elseif d.endpointStatus=="floor" then
                        label=L["Check the floor or entrance at one of these points."]
                    elseif d.endpointStatus=="no_dry_base" then
                        label=L["One or both points lack a modeled dry base."]
                    end
                end
                if d.transport then label=L["Transport step. Walking distance excluded."]
                elseif type(d.from)=="number" and type(d.to)=="number" and d.to~=d.from+1 then
                    label=L["Steps omitted. No connecting path shown."]
                end
                lines[#lines+1]={label=(L["Steps %s to %s"]):format(tostring(d.from or "?"),tostring(d.to or "?")),subtitle=label}
            end
        else lines[1]=L["At least two guide points are needed for connectivity evidence."] end
        if proof.floors>0 and #lines<C.MAX_ROWS-1 then lines[#lines+1]=(L["%d preview locations have an alternate dry floor."]):format(proof.floors) end
    end
    if coverage.frame=="mismatch" then
        lines[#lines+1]=L["Dry terrain estimate only. Check the route in game."]
    else
        lines[#lines+1]=L["Base graph only; not a verified walking route."] .. "\n" .. L["Upper floors and one-way links are not included in these distances."] .. "\n" .. L["Directed dry-layer evidence is separate; no swimming or live route verification."]
    end
    if E.CampaignContinuity and E.CampaignContinuity.SayBridge then
        actions[#actions+1]={label=L["Review level-gap route"],run=function() E.CampaignContinuity:SayBridge() end}
    end
    local card=Card(L["Campaign route evidence"],lines,actions,nil,nil,"baseEvidence","route")
    card.presentation="timeline"
    return card
end

-- An integrated route-evidence panel; the preview remains a list of guide
-- locations, never a claim that the dotted line is a walking path.
function C:KalimdorReviewCard(route)
    local n=E.TerrainNavigation
    local coverage=n and n.KalimdorCoverage and n:KalimdorCoverage(route.mapID)
    if not coverage then return nil end
    local label=coverage.continent==0 and L["Eastern Kingdoms reference coverage: %d terrain tiles."] or L["Kalimdor reference coverage: %d terrain tiles."]
    local lines={label:format(coverage.tiles)}
    if coverage.frame=="mismatch" then lines[#lines+1]=L["Map frames disagree; offline point checks are withheld."]
    elseif coverage.frame=="unknown" then lines[#lines+1]=L["No comparable offline map frame."]
    else lines[#lines+1]=L["Offline map frames agree; floor and route still unverified."] end
    local flagged=0
    for _,p in ipairs(route.points or {}) do
        if n:KalimdorPointReview(p.step,route.mapID,p.x,p.y) then flagged=flagged+1 end
    end
    if flagged>0 then lines[#lines+1]=(L["%d upcoming quest locations need terrain review."]):format(flagged) end
    local status=n:KalimdorReviewStatus(route)
    if status then
        if status.directed then lines[#lines+1]=L["Model: local directed dry-layer tiles; restricted coverage."] elseif status.source=="native" and not status.preview then lines[#lines+1]=L["Model: AetherGuide native terrain graph."] end
        if status.preview and (status.status=="pending" or status.status=="modeled" or status.status=="partial") then
            lines[#lines+1]=(L["Preview: %d/%d legs modeled; %d unresolved."]):format(status.legs,status.total,status.failed)
            if status.legs>0 then lines[#lines+1]=(L["Modeled legs only: %d yd (not live-verified)."]):format(math.floor(status.yards+.5)) end
        elseif status.status=="limit" then lines[#lines+1]=L["Native search budget reached; connectivity unknown."]
        elseif status.status=="pending" then lines[#lines+1]=L["Checking the first two reference locations..."]
        elseif status.status=="modeled" then
            lines[#lines+1]=status.yards and (L["Modeled route length: %d yd (not live-verified)."]):format(math.floor(status.yards+.5)) or L["Reference route found; not live-verified."]
        elseif status.status=="combat" then lines[#lines+1]=L["Leave combat before checking a route."]
        elseif status.status=="coordinates" then lines[#lines+1]=L["Live world coordinates unavailable or mismatched."]
        elseif status.status=="not_found" then lines[#lines+1]=L["No reference route returned; this does not prove it is blocked."]
        elseif status.status=="endpoints" then lines[#lines+1]=L["Native graph endpoints unavailable or ambiguous."]
        elseif status.source=="native" then lines[#lines+1]=L["Native terrain graph unavailable."]
        else lines[#lines+1]=L["Optional Polestar navigation engine is not loaded or available."] end
    end
    local actions={}
    local firstPair=n:KalimdorLegKey(route) and n:ReviewablePair(route.points[1],route.points[2])
    if firstPair and (not status or status.status~="pending") then
        actions[1]={label=L["Check first two locations"],run=function()
            n:ReviewKalimdorLeg(route,function()
                if C.tab=="routes" and not C.embedded and C.frame and C.frame:IsShown() then C:Render() end
            end)
            C:Render()
        end}
    end
    local live=n.LiveFrameStatus and n:LiveFrameStatus(route.mapID)
    if n:KalimdorLegKey(route) and (firstPair or #route.points>2) and (coverage.frame=="aligned" or (coverage.frame=="mismatch" and live and live.status=="native")) and (not status or status.status~="pending") and E.ReferenceWorld and type(E.ReferenceWorld.Zone)=="function" then
        actions[#actions+1]={label=#route.points>2 and L["Check native preview"] or L["Check native route"],run=function()
            local review=#route.points>2 and n.ReviewNativePreview or n.ReviewNativeLeg
            review(n,route,function()
                if C.tab=="routes" and not C.embedded and C.frame and C.frame:IsShown() then C:Render() end
            end)
            C:Render()
        end}
    end
    if n.DirectedPreviewAddresses and n:DirectedPreviewAddresses(route) and (not status or status.status~="pending") then
        actions[#actions+1]={label=#route.points>2 and L["Check local multilayer preview"] or L["Check local multilayer route"],run=function()
            n:ReviewDirectedPreview(route,function() if C.tab=="routes" and not C.embedded and C.frame and C.frame:IsShown() then C:Render() end end)
            C:Render()
        end}
    end
    if status and status.status=="pending" then
        actions[1]={label=L["Cancel route check"],run=function() n:CancelKalimdorReview(); C:Render() end}
    end
    if status and status.preview and status.details then
        for _,d in ipairs(status.details) do
            if d.status~="modeled" and #lines<C.MAX_ROWS-1 then
                local reason=d.status=="limit" and L["Search budget reached"] or d.status=="endpoints" and L["Unresolved endpoints"] or L["No modeled connection"]
                lines[#lines+1]=(L["Steps %s to %s: %s"]):format(tostring(d.from or "?"),tostring(d.to or "?"),reason)
            end
        end
    end
    -- Keep warnings and the review outcome visible on a six-row card.
    while #lines>=C.MAX_ROWS and #lines>1 do table.remove(lines,1) end
    lines[#lines+1]=L["Reference evidence only; no automatic travel or waypoint changes."]
    return Card(L["Terrain evidence"],lines,actions,nil,nil,"terrain")
end

local function QuestCard(g, i)
    local lines = {}
    -- Numbered with the guide's own step numbers; the one you're on marked.
    for _, r in ipairs(C:Steps(g, i, 4)) do lines[#lines + 1] = { label = Describe(r.step), number = r.index, selected = r.index == i } end
    if #lines == 0 then lines[1] = L["No steps ahead."] end
    return Card(L["Next steps"], lines, { Page(L["Quest details"], "@quest"), Action(L["Review guide"], "review", "") },
        nil, nil, "quest")
end

C.RISK_WORDS = { high = L["High risk"], medium = L["Some risk"] }
function C:Risks(g, i, max)
    local h = E.HardcoreGuardian
    local risks = h and g and Safe(h.RiskyAhead, h, g, (i or 1) - 1, 12, max or 3)
    return type(risks) == "table" and risks or {}
end

local function RiskCard(g, i)
    local lines = {}
    for _, r in ipairs(C:Risks(g, i, 3)) do
        local word = C.RISK_WORDS[r.rating] or L["Risk"]
        lines[#lines + 1] = { label = Describe(r.step), value = word, icon = "risk",
            tone = r.rating == "high" and "danger" or "gold" }
    end
    if #lines == 0 then lines[1] = L["No recorded warnings for upcoming steps. Risk data is incomplete."] end
    local card = Card(L["Danger / Risk"], lines, { Page(L["Preparation"], "prep") }, nil, nil, "risk")
    card.presentation = "risk"
    return card
end

local function DirectorCard(decisionsOnly)
    local lines = {}
    local d = E.AdventureDirector
    if d and Setting("adventureDirector") ~= false then
        local list = Safe(d.List, d)
        if type(list) == "table" then
            for index, o in ipairs(list) do
                if index > 3 and not decisionsOnly then break end
                if type(o) == "table" and Str(o.title) ~= "" and (not decisionsOnly
                    or o.source == "blockers" or o.source == "campaign" or o.source == "continuity") then
                    local r = Row(Str(o.title), function() C:Hide(); Safe(d.Act, d, o) end)
                    -- Where the idea comes from and how long it takes, as the Director says.
                    local parts = {}
                    local from = type(d.SOURCE_NAMES) == "table" and Str(d.SOURCE_NAMES[o.source or ""]) or ""
                    if from ~= "" then parts[#parts + 1] = from end
                    local time = Finite(o.minutes) and d.MinutesText and Str(Safe(d.MinutesText, o.minutes, o.timeSure)) or ""
                    if time ~= "" then parts[#parts + 1] = time end
                    r.subtitle = table.concat(parts, "  ·  ")
                    r.icon = o.source == "training" and "professions" or o.source == "handin" and "quests" or o.source == "farm" and "gold" or "star"
                    lines[#lines + 1] = r
                    if #lines >= 3 then break end
                end
            end
        end
    end
    if #lines == 0 and not decisionsOnly and d and Setting("adventureDirector") ~= false then
        -- What fits the next hour, when there is nothing to click.
        for _, line in ipairs(Safe(d.NowLines, d, 60, 3) or {}) do
            if type(line) == "string" and line ~= "" and #lines < 3 then lines[#lines + 1] = line end
        end
    end
    if #lines == 0 and not decisionsOnly then lines[1] = L["No suggestions right now."] end
    return Card(L["What to do next"], lines, { Action(L["Adventure Director"], "next", "") }, nil, nil, "director")
end

-- Session alternatives stay in the workspace; selection is not activation.
function C:DirectorOptions(minutes, fresh)
    local d = E.AdventureDirector
    local list = d and Setting("adventureDirector") ~= false and Safe(d.List, d, minutes, fresh == true)
    local rows, unknown, seen = {}, 0, {}
    for _, o in ipairs(type(list) == "table" and list or {}) do
        if type(o) == "table" and type(o.id) == "string" and o.id ~= "" and Str(o.title) ~= "" and not seen[o.id] then
            seen[o.id] = true
            local m = Finite(o.minutes)
            if not m or m <= 0 then unknown = unknown + 1
            elseif m <= minutes then rows[#rows+1] = o end
        end
    end
    return rows, unknown
end

function C:DirectorWorkspace()
    local minutes = self.directorMinutes
    if minutes ~= 30 and minutes ~= 60 and minutes ~= 120 then minutes = 60 end
    self.directorMinutes = minutes
    local entries, unknown = self:DirectorOptions(minutes)
    local per = math.max(1, self.MAX_ROWS-1)
    local pages = math.max(1, math.ceil(#entries/per))
    local page = math.floor(Clamp(Finite(self.directorPage) or 1, 1, pages)); self.directorPage = page
    local first, last = (page-1)*per+1, math.min(page*per,#entries)
    local chosen
    for j=first,last do if entries[j].id == self.directorChoice then chosen=entries[j] end end
    chosen = chosen or entries[first]; self.directorChoice = chosen and chosen.id or nil
    local rows, actions, detail, detailActions = {}, {}, {}, {}
    local d = E.AdventureDirector
    local function estimate(o)
        local text = d and Str(Safe(d.MinutesText, o.minutes, o.timeSure)) or ""
        if text == "" then text = (L["%d min"]):format(math.floor(o.minutes+0.5)) end
        return (L["%s (estimate)"]):format(text)
    end
    for j=first,last do
        local o=entries[j]; local id=o.id
        rows[#rows+1]={label=Str(o.title),subtitle=estimate(o),icon="director",selected=id==self.directorChoice,run=function()
            if C.directorMinutes==minutes then C.directorChoice=id; C:Render() end
        end}
    end
    if pages>1 then rows[#rows+1]=Row((L["Page %d of %d"]):format(page,pages),function() C.directorPage=page%pages+1; C:Render() end) end
    if #rows==0 then rows[1]=L["No ideas with an estimate fit this time."] end
    for _, m in ipairs({30,60,120}) do
        local n=m
        actions[#actions+1]={label=(n==minutes and "* " or "")..(L["About %d minutes"]):format(n),run=function() C.directorMinutes=n; C.directorPage=1; C.directorChoice=nil; C:Render() end}
    end
    if chosen then
        local id=chosen.id
        detail={Str(chosen.title),estimate(chosen)}
        if Str(chosen.why)~="" then detail[#detail+1]=Str(chosen.why) end
        detail[#detail+1]=L["Check what it needs before you start. The time isn't promised."]
        detailActions[1]={label=L["Start this"],run=function()
            if C.tab~="director" or C.directorChoice~=id or C.directorMinutes~=minutes or U.Fighting() then return end
            for _, o in ipairs((C:DirectorOptions(minutes,true))) do
                if o.id==id then C:Hide(); Safe(d.Act,d,o); return end
            end
            C:Notify(L["That idea isn't offered any more. Look at the list again."]); C:Render()
        end}
    else detail[1]=L["No suggestions right now."] end
    detail[#detail+1]=unknown>0 and (L["%d ideas have no time estimate and aren't listed."]):format(unknown) or L["Only ideas with a time estimate are listed."]
    return Card(L["Plan a session"],rows,actions,nil,nil,nil,"director"), Card(L["What to do next"],detail,detailActions,nil,nil,nil,"director")
end

-- Mounts and pets for you (Collections.lua), had and in all, by kind.
local function CollectionCounts()
    local co = E.Collections
    if not (co and co.List) or (co.Loaded and not Safe(co.Loaded, co)) then return nil end
    local list = Safe(co.List, co)
    if type(list) ~= "table" then return nil end
    local done, kinds = 0, {}
    for _, r in ipairs(list) do
        if type(r) == "table" then
            if r.have then done = done + 1 end
            local k = type(r.e) == "table" and r.e.kind
            if k == "mount" or k == "pet" then
                local v = kinds[k] or { 0, 0 }
                v[2] = v[2] + 1
                if r.have then v[1] = v[1] + 1 end
                kinds[k] = v
            end
        end
    end
    return done, #list, kinds
end

local function CollectionCard()
    local done, total, kinds = CollectionCounts()
    local actions = { Page(L["Your collection"], "@collectionlist"), Page(L["Collection goals"], "collectgoals") }
    if C.tab == "home" then actions[1] = { label = L["Collections"], run = function() C:SetTab("collections") end } end
    if not done then
        return Card(L["Collections"], { L["Collection data isn't loaded."] }, actions, nil, nil, "collection")
    end
    local lines = { (L["%d of %d mounts and pets for you collected"]):format(done, total) }
    if kinds.mount then lines[#lines + 1] = (L["Mounts: %d of %d"]):format(kinds.mount[1], kinds.mount[2]) end
    if kinds.pet then lines[#lines + 1] = (L["Pets: %d of %d"]):format(kinds.pet[1], kinds.pet[2]) end
    local d = Card(L["Collections"], lines, actions, total > 0 and done / total or nil, nil, "collection")
    -- The rings: only kinds that have entries, counted as the collection says.
    d.metrics = {}
    if kinds.mount then d.metrics[#d.metrics + 1] = { label = L["Mounts"], done = kinds.mount[1], total = kinds.mount[2] } end
    if kinds.pet then d.metrics[#d.metrics + 1] = { label = L["Pets"], done = kinds.pet[1], total = kinds.pet[2] } end
    return d
end

-- Lines from a provider that returns a list of text (the activity log's).
local function Lines(fn, owner, max, ...)
    local raw = Safe(fn, owner, ...)
    local out = {}
    if type(raw) == "table" then
        for n = 1, math.min(max or 6, #raw) do
            if type(raw[n]) == "string" and raw[n] ~= "" then out[#out + 1] = raw[n] end
        end
    end
    if #out == 0 then out[1] = L["No activity recorded."] end
    return out
end

local function ActivityCard()
    local s = E.AdventureStats
    local events = s and Safe(s.RecentEvents, s, 5)
    local lines = {}
    local icons = { quest = "quests", level = "star", guide = "guides", dungeon = "dungeons", death = "risk" }
    for _, event in ipairs(type(events) == "table" and events or {}) do
        lines[#lines + 1] = { label = s.EventText(event), icon = icons[event.kind] or "clock",
            value = E.Dates and Safe(E.Dates.Time, E.Dates, event.at) or nil }
    end
    if #lines == 0 then lines = Lines(s and s.TimelineLines, s, 6, 1) end
    local card = Card(L["Recent activity"], lines,
        { Action(L["Activity"], "activity", ""), Action(L["Records"], "records", "") }, nil, nil, "activity")
    card.presentation = "journal"
    return card
end

-- Embedded analytics: modeled rewards are kept separate from recorded activity.
function C:ForecastCards()
    local horizon = self.forecastHorizon or 60
    if horizon ~= 30 and horizon ~= 60 and horizon ~= 120 then horizon = 60 end
    local Q = E.QuestXP
    local estimate = Q and Q.RenderEstimator and Safe(Q.RenderEstimator, Q)
    local f = Q and Safe(Q.Route, Q, horizon, estimate)
    local summary, rewards, actions = {}, {}, {}
    for _, n in ipairs({30, 60, 120}) do
        local count = n
        actions[#actions + 1] = { label = (count == horizon and "* " or "") .. tostring(count) .. " " .. L["Steps"], run = function()
            C.forecastHorizon, C.forecastPage = count, 1; C:Render()
        end }
    end
    local share
    if type(f) == "table" and type(f.rows) == "table" and #f.rows > 0 then
        local unknown = Finite(f.unknown) or #f.rows
        summary[1] = (L["The next %d hand-ins on your route: about %s XP."]):format(#f.rows, tostring(math.floor(Finite(f.total) or 0)))
        summary[2] = (L["%d from your own hand-ins, %d estimated, %d unknown."]):format(f.learned or 0, f.estimated or 0, unknown)
        if f.progressionIncomplete then
            summary[3] = L["Level forecast incomplete: missing XP rewards or level requirements."]
        elseif Finite(f.level) then
            summary[3] = L["Level"] .. ": " .. tostring(f.level)
            if Finite(f.max) and f.max > 0 and Finite(f.xp) then share = Clamp(f.xp / f.max, 0, 1) end
        end
        local size = math.max(1, C.MAX_ROWS - 1)
        local pages = math.ceil(#f.rows / size)
        local page = math.floor(Clamp(Finite(self.forecastPage) or 1, 1, pages)); self.forecastPage = page
        for i = (page-1)*size+1, math.min(page*size, #f.rows) do
            local r = f.rows[i]
            local title = Str(Safe(E.QuestTitle, E, r.quest)); if title == "" then title = "#" .. tostring(r.quest) end
            local value = Finite(r.xp)
            rewards[#rewards+1] = title .. ": " .. (value and tostring(math.floor(value)) or L["Unknown"]) .. ((r.how == "estimate" or r.how == "reference") and " " .. L["(estimate)"] or "")
        end
        rewards[#rewards+1] = Row(tostring(page) .. " / " .. tostring(pages), function() C.forecastPage = page % pages + 1; C:Render() end)
    else
        self.forecastPage = 1
        summary[1] = type(f) == "table" and L["No hand-ins in the next steps of your route."] or L["Forecast unavailable"]
        rewards[1] = L["No activity recorded."]
    end
    local chapter = Q and Q.Chapter and Safe(Q.Chapter,Q,estimate)
    if chapter and #summary<C.MAX_ROWS then
        if chapter.status=="modeled_gap" then
            local cc=E.CampaignContinuity
            if cc and cc.SayBridge and #actions<(C.MAX_ACTIONS or 4) then
                actions[#actions+1]={label=L["Review level-gap route"],run=function() cc:SayBridge() end}
            end
            summary[#summary+1]=(L["Chapter hand-ins: modeled gap to level %d: %d XP (combat excluded)."]):format(chapter.target,math.ceil(chapter.remaining))
        elseif chapter.status=="already" then
            summary[#summary+1]=L["Already at or above level %d."]:format(chapter.target)
        elseif chapter.status=="modeled_met" then
            summary[#summary+1]=(L["Chapter entry target: level %d, met or modeled to be met."]):format(chapter.target)
        else
            summary[#summary+1]=(L["Chapter entry target: level %d; forecast incomplete."]):format(chapter.target)
        end
        local cf = chapter.forecast
        if cf and #summary < C.MAX_ROWS and chapter.status ~= "already" then
            summary[#summary+1]=L["Chapter: %d recorded, %d estimated, %d unknown."]:format(cf.learned, cf.estimated, cf.unknown)
        end
        if #summary < C.MAX_ROWS then
            if chapter.source == "catalog" then
                summary[#summary+1]=L["Target from campaign catalog."]
            elseif cf and chapter.status == "unknown" and cf.unknown == 0 then
                summary[#summary+1]=L["Missing XP requirement for a level."]
            end
        end
    end
    return Card(L["Forecast"], summary, actions, share), Card(L["Quest XP"], rewards)
end

-- Pinned commands (9263): the same list as the dashboard's home and the
-- side panel, with the same word on when one won't do much now.
local function PinnedCard()
    local S = E.DashboardSettings
    local lines = {}
    local list = S and S.Palette and Safe(S.Palette) or {}
    for _, p in ipairs(type(list) == "table" and list or {}) do
        local word = p.word
        local label = Str(p.label)
        if p.hint then label = label .. "  *" end
        lines[#lines + 1] = Row(label, function()
            C:Hide()
            if S.RunCommand then S.RunCommand(word) end
        end)
    end
    if #lines == 0 then lines[1] = L["Nothing pinned. Pin commands in Settings, Commands."] end
    return Card(L["Pinned commands"], lines, { Page(L["Knowledge Center"], "knowledge"), Classic(L["Commands"], "settings", "commands") },
        nil, nil, "pinned")
end

-- The guides that fit your faction, in the usual order (at most max).
local function FittingGuides(max)
    local out = {}
    local list = Safe(E.GetOrderedGuides, E) or {}
    local faction = UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil
    for _, q in ipairs(list) do
        if type(q) == "table" and q.id and (not faction or not q.faction or q.faction == "Both" or q.faction == faction) then
            out[#out + 1] = q
            if #out >= max then break end
        end
    end
    return out
end

local function PickGuideRow(q)
    local id = q.id
    local tip = type(q.category) == "string" and q.category or nil
    -- A look first (the guide browser); switching is a separate click there.
    return Row(Str(q.title), function()
        if C.GuidePreview then C.guidePreview = nil; C:GuidePreview(id); return end
        if Safe(E.SelectGuide, E, id) then C:Hide() end
    end, tip)
end

local function GuideLibrary()
    local lines = {}
    for _, q in ipairs(FittingGuides(6)) do lines[#lines + 1] = PickGuideRow(q) end
    if #lines == 0 then lines[1] = L["No guides are loaded."] end
    return lines
end

-- Dungeons the add-on has walkthroughs for (DungeonIntel.lua); a click
-- shows its overview in the next card.
-- Keep the primary workspace usable beyond the first six entries. The final
-- row cycles pages without opening a secondary window or consuming an action.
function C:DungeonPreview(list, page)
    local valid, rows = {}, {}
    if type(list) == "table" then
        for _, r in ipairs(list) do
            if type(r) == "table" and type(r.guide) == "table" then valid[#valid + 1] = r.guide end
        end
    end
    local per = math.max(1, C.MAX_ROWS - 1)
    local pages = math.max(1, math.ceil(#valid / per))
    page = math.floor(Clamp(Finite(page) or 1, 1, pages))
    for i = (page - 1) * per + 1, math.min(page * per, #valid) do
        local g = valid[i]
        local row = Row(Str(g.title or g.dungeon), function() C.instance = g; C.dungeonBossPage = 1; C.dungeonBossSelection = nil; C:Render() end)
        row.selected = C.instance == g
        local lo, hi = Finite(g.minLevel), Finite(g.maxLevel)
        if lo and hi and lo >= 1 and hi >= lo then row.number = ("%d–%d"):format(math.floor(lo), math.floor(hi)) end
        rows[#rows + 1] = row
    end
    if pages > 1 then
        rows[#rows + 1] = Row((L["Page %d of %d"]):format(page, pages) .. " · " .. L["Next page"], function()
            C.dungeonPreviewPage = page % pages + 1; C:Render()
        end)
    end
    return rows, page, pages
end

local function DungeonCard()
    local d = E.DungeonIntel
    local rows, page = C:DungeonPreview(d and Safe(d.Dungeons, d), C.dungeonPreviewPage)
    C.dungeonPreviewPage = page
    if #rows == 0 then rows[1] = L["No dungeon walkthroughs are loaded."] end
    return Card(L["Dungeon guides"], rows,
        { Page(L["Instances"], "@instances"), Page(L["Dungeon walkthroughs"], "dungeons"), Page(L["Raid journal"], "raidj") })
end

-- Reuse the existing collection detail page from the workspace itself.
function C:CollectionPreview(list, page)
    local valid, rows = {}, {}
    if type(list) == "table" then
        for _, r in ipairs(list) do
            local e = type(r) == "table" and r.e
            if type(e) == "table" and type(e.key) == "string" and not r.have then valid[#valid + 1] = r end
        end
    end
    local per = math.max(1, C.MAX_ROWS - 1)
    local pages = math.max(1, math.ceil(#valid / per))
    page = math.floor(Clamp(Finite(page) or 1, 1, pages))
    for i = (page - 1) * per + 1, math.min(page * per, #valid) do
        local r = valid[i]
        local key = r.e.key
        local label = Str(E.Collections and Safe(E.Collections.Line, r) or r.e.name or key)
        local row = Row(label, function()
            C.collectionKey = key
            C:OpenEmbedded("@collectionitem")
        end, label)
        row.selected = C.collectionKey == key
        rows[#rows + 1] = row
    end
    if pages > 1 then
        rows[#rows + 1] = Row((L["Page %d of %d"]):format(page, pages) .. " · " .. L["Next page"], function()
            C.collectionPreviewPage = page % pages + 1; C:Render()
        end)
    end
    return rows, page, pages
end

local function CollectionPreviewCard()
    local co = E.Collections
    local rows, page = C:CollectionPreview(co and Safe(co.List, co), C.collectionPreviewPage)
    C.collectionPreviewPage = page
    if #rows == 0 then rows[1] = L["Your collection"] end
    return Card(L["Mounts and pets"], rows, { Page(L["Your collection"], "@collectionlist"), Page(L["Collection goals"], "collectgoals") })
end

-- Integrated quest-log workspace; selections are read-only until an explicit detail action.
function C:QuestWorkspace()
    local raw = self.QuestLog and Safe(self.QuestLog) or {}
    local entries, seen = {}, {}
    local filter = self.questFilter == "ready" and "ready" or "all"
    for _, q in ipairs(type(raw)=="table" and raw or {}) do
        local id = type(q)=="table" and Finite(q.id)
        if id and id>0 and id%1==0 and not seen[id] and (filter=="all" or q.complete) then
            seen[id]=true; entries[#entries+1]={id=id,title=Str(q.title),complete=q.complete==true}
        end
    end
    local per=math.max(1,self.MAX_ROWS-1)
    local pages=math.max(1,math.ceil(#entries/per))
    local page=math.floor(Clamp(Finite(self.questPage) or 1,1,pages)); self.questPage=page
    local first,last=(page-1)*per+1,math.min(page*per,#entries)
    local chosen
    for j=first,last do if entries[j].id==self.questSelection then chosen=entries[j] end end
    chosen=chosen or entries[first]; self.questSelection=chosen and chosen.id or nil
    local rows,detail={},{}
    for j=first,last do
        local q=entries[j]; local id=q.id
        rows[#rows+1]={label=q.title,subtitle=q.complete and L["Ready to turn in"] or L["In your quest log"],selected=id==self.questSelection,icon="quests",run=function() C.questSelection=id; C:Render() end}
    end
    if pages>1 then rows[#rows+1]=Row((L["Page %d of %d"]):format(page,pages),function() C.questPage=page%pages+1; C:Render() end) end
    if #rows==0 then rows[1]=L["Your quest log is empty, or the game didn't say."] end
    local actions={}
    for _, f in ipairs({{"all",L["Your quest log"]},{"ready",L["Ready to turn in"]}}) do
        local key,label=f[1],f[2]
        actions[#actions+1]={label=(filter==key and "* " or "")..label,run=function() C.questFilter=key; C.questPage=1; C.questSelection=nil; C:Render() end}
    end
    local detailActions={}
    if chosen then
        local id=chosen.id
        detail[1]=chosen.title
        detail[2]=chosen.complete and L["Ready to turn in"] or L["In your quest log"]
        local knowledge=E.QuestKnowledge
        local lines=knowledge and Safe(knowledge.Lines,knowledge,id)
        for _, line in ipairs(type(lines)=="table" and lines or {}) do
            if #detail>=self.MAX_ROWS then break end
            if type(line)=="string" and line~="" then detail[#detail+1]=Str(line) end
        end
        detailActions[1]={label=L["Quest details"],run=function() if C.questSelection==id and C.OpenQuestDetail then C:OpenQuestDetail(id) end end}
    else detail[1]=L["Your quest log is empty, or the game didn't say."] end
    return Card(L["Your quest log"],rows,actions,nil,nil,nil,"quests"),Card(L["Quest details"],detail,detailActions,nil,nil,nil,"quests")
end

function C:CollectionWorkspace()
    local co=E.Collections
    local raw=co and co.List and Safe(co.List,co)
    local entries, byKey={},{}
    local filter=self.collectionFilter or "missing"
    for _,r in ipairs(type(raw)=="table" and raw or {}) do
        local e=type(r)=="table" and r.e
        if type(e)=="table" and type(e.key)=="string" and not byKey[e.key]
            and (filter=="all" or filter=="missing" and not r.have or filter==e.kind) then
            entries[#entries+1]=r; byKey[e.key]=r
        end
    end
    local per=math.max(1,self.MAX_ROWS-1)
    local pages=math.max(1,math.ceil(#entries/per))
    local page=math.floor(Clamp(Finite(self.collectionPage) or 1,1,pages)); self.collectionPage=page
    local selected=byKey[self.collectionKey] or entries[(page-1)*per+1]
    self.collectionKey=selected and selected.e.key or nil
    local rows,detail,actions={}, {}, {}
    local filters={ {"missing",L["Not collected"]},{"all",L["Your collection"]},{"mount",L["Mounts"]},{"pet",L["Pets"]} }
    for _,f in ipairs(filters) do
        local k,label=f[1],f[2]
        actions[#actions+1]={label=(filter==k and "* " or "")..label,run=function() C.collectionFilter=k; C.collectionPage=1; C.collectionKey=nil; C:Render() end}
    end
    for j=(page-1)*per+1,math.min(page*per,#entries) do
        local r=entries[j]; local key=r.e.key
        local label=Str(co.Name and Safe(co.Name,r.e) or r.e.name or key)
        local row=Row(label,function() C.collectionKey=key; C:Render() end)
        row.selected=key==self.collectionKey; rows[#rows+1]=row
    end
    if pages>1 then rows[#rows+1]=Row((L["Page %d of %d"]):format(page,pages),function() C.collectionPage=page%pages+1; C:Render() end) end
    if #rows==0 then rows[1]=L["No matching collection entries."] end
    local itemActions={Page(L["Collection goals"],"collectgoals")}
    if selected then
        local e=selected.e; local key=e.key
        detail[1]=Str(co.Line and Safe(co.Line,selected) or e.name or key)
        if type(e.detail)=="string" and e.detail~="" then detail[#detail+1]=e.detail end
        for _,need in ipairs(type(selected.needs)=="table" and selected.needs or {}) do
            if #detail>=self.MAX_ROWS then break end
            detail[#detail+1]=Str(need)
        end
        itemActions[#itemActions+1]={label=L["Quest details"],run=function() if C.collectionKey==key then C:OpenEmbedded("@collectionitem") end end}
    else detail[1]=L["No matching collection entries."] end
    return Card(L["Mounts and pets"],rows,actions),Card(L["Selected collection item"],detail,itemActions)
end

local function DungeonDetail()
    local d = E.DungeonIntel
    local g = C.instance
    if not g then
        local _, _, active = C:Active()
        if active and active.kind == "walkthrough" then g = active end
    end
    local actions = { Action(L["Dungeon atlas"], "dungeonatlas", ""), Page(L["Boss mechanics"], "mechanics") }
    if not (d and d.Overview and g) then
        return ToolCard(L["Dungeon maps"], L["Pick a dungeon to see what the add-on knows about it."], actions)
    end
    local lines = {}
    for _, line in ipairs(Safe(d.Overview, d, g) or {}) do
        if type(line) == "string" and #lines < C.MAX_ROWS then lines[#lines + 1] = line end
    end
    if #lines == 0 then lines[1] = L["The add-on has no overview for this one."] end
    local picked = g
    table.insert(actions, 1, { label = L["Instances"], run = function() C.instance = picked; C:OpenEmbedded("@instance", Str(picked.title or picked.dungeon)) end })
    return Card(Str(g.title or g.dungeon), lines, actions)
end

-- Individual documented bosses, rather than one potentially clipped overview line.
function C:DungeonBossRows(g, page)
    local bosses, rows = {}, {}
    for _, b in ipairs(type(g) == "table" and type(g.bosses) == "table" and g.bosses or {}) do
        if type(b) == "table" and type(b.name) == "string" and b.name ~= "" then bosses[#bosses + 1] = b end
    end
    local per = math.max(1, C.MAX_ROWS - 1)
    local pages = math.max(1, math.ceil(#bosses / per))
    page = math.floor(Clamp(Finite(page) or 1, 1, pages))
    for i = (page - 1) * per + 1, math.min(page * per, #bosses) do
        local boss = bosses[i]
        local row = Row(boss.name, function()
            C.dungeonBossSelection = { guide = g, boss = boss }; C:Render()
        end)
        row.number = i
        row.selected = C.dungeonBossSelection and C.dungeonBossSelection.guide == g and C.dungeonBossSelection.boss == boss
        rows[#rows + 1] = row
    end
    if pages > 1 then
        rows[#rows + 1] = Row((L["Page %d of %d"]):format(page, pages) .. " · " .. L["Next page"], function()
            C.dungeonBossPage = page % pages + 1; C:Render()
        end)
    end
    return rows, page, pages
end

local function DungeonBossCard()
    local g = C.instance
    if not g then
        local _, _, active = C:Active()
        if active and active.kind == "walkthrough" then g = active end
    end
    local rows, page = C:DungeonBossRows(g, C.dungeonBossPage)
    C.dungeonBossPage = page
    if #rows == 0 then rows[1] = L["Pick a dungeon to see what the add-on knows about it."] end
    return Card(L["Boss mechanics"], rows, { Page(L["Boss mechanics"], "mechanics") })
end

-- Keep selected encounter information in the main workspace. Never fabricate tactics.
function C:DungeonEncounterCard(g)
    local selected = self.dungeonBossSelection
    local boss
    if type(g) == "table" and type(g.bosses) == "table" then
        for _, b in ipairs(g.bosses) do
            if type(b) == "table" and type(b.name) == "string" and b.name ~= "" then
                boss = boss or b
                if selected and selected.guide == g and selected.boss == b then boss = b; break end
            end
        end
    end
    local actions = { Page(L["Boss mechanics"], "mechanics"), Page(L["Instances"], "@instances") }
    local rows = {}
    if boss then
        local tactics = type(boss.tactics) == "table" and boss.tactics or {}
        if type(tactics.all) == "string" and tactics.all ~= "" then rows[#rows + 1] = tactics.all end
        for _, role in ipairs({ {"tank", "Tank"}, {"healer", "Healer"}, {"damage", "Damage"} }) do
            local tip = tactics[role[1]]
            if type(tip) == "string" and tip ~= "" then rows[#rows + 1] = L[role[2]] .. ": " .. tip end
        end
        if #rows == 0 then rows[1] = L["No documented tactics for this boss yet; nothing here is guessed."] end
        local di = E.DungeonIntel
        local drops = di and di.BossDrops and Safe(di.BossDrops, g, boss)
        if type(drops) == "table" then rows[#rows + 1] = L["Listed drops"] .. ": " .. #drops end
    else
        rows[1] = L["Pick a dungeon to see what the add-on knows about it."]
    end
    local card = Card(boss and boss.name or L["Boss mechanics"], rows, actions)
    card.presentation = "detail"
    return card
end

C.TABS = {
    { "home", L["Today"] }, { "guides", L["Guides"] }, { "routes", L["Routes"] }, { "quests", L["Quests"] },
    { "director", L["Adventure Director"] }, { "dungeons", L["Dungeons"] }, { "professions", L["Professions"] }, { "gold", L["Gold"] },
    { "collections", L["Collections"] }, { "tools", L["Tools"] }, { "analytics", L["Analytics"] }, { "settings", L["Settings"] },
}
C.PROF_TABS = {
    { "overview", L["Professions"] }, { "planner", L["Planner"] }, { "recipes", L["Recipes"] },
    { "materials", L["Materials"] }, { "markets", L["Markets"] }, { "custom", L["Custom routes"] },
}

-- What the profession guides say about one profession: the milestones
-- ahead of your skill (a training step that raises your cap past it, or a
-- step with a skill target above your skill), lowest first, at most four;
-- the next training and the next skill milestone; the guide points of the
-- first gathering loop (else of the training step) as a reference map;
-- and, when you picked one of this profession's recipes, what one craft
-- needs against your bags. Read from the loaded guides; never guessed.
C.MAX_MILESTONES = 4
function C:ProfessionSnapshot(p)
    local out = { steps = {}, materials = {} }
    if type(p) ~= "table" or not p.name then return out end
    local A = E.Adaptive
    local index = A and A.Index and Safe(A.Index, A)
    local faction = UnitFactionGroup and Safe(UnitFactionGroup, "player")
    local found = {}
    for _, g in ipairs(type(index) == "table" and type(index.professions) == "table" and index.professions or {}) do
        local fits = type(g) == "table" and type(g.steps) == "table"
            and (not g.faction or not faction or g.faction == faction or g.faction == "Both" or g.faction == "Neutral")
        for i = 1, fits and math.min(#g.steps, C.MAX_RETAINED) or 0 do
            local step = g.steps[i]
            if type(step) == "table" and step.skillName == p.name and Safe(E.IsStepApplicable, E, step) ~= false then
                local cap, target = Finite(step.skillCap), Finite(step.skillTarget)
                local training = step.action == "TRAIN_RANK" and cap ~= nil
                if (training and p.cap and cap > p.cap) or (not training and target and target > p.skill) then
                    found[#found + 1] = { guide = g, index = i, step = step, target = training and cap or target, training = training }
                end
            end
        end
    end
    table.sort(found, function(x, y)
        if x.target ~= y.target then return x.target < y.target end
        if x.training ~= y.training then return x.training end
        if x.guide.id ~= y.guide.id then return tostring(x.guide.id) < tostring(y.guide.id) end
        return x.index < y.index
    end)
    local seen = {}
    for _, r in ipairs(found) do
        if r.training and not out.training then out.training = r end
        if not r.training and not out.nextStep then out.nextStep = r end
        local key = tostring(r.target) .. (r.training and "t" or "s")
        if not seen[key] and #out.steps < C.MAX_MILESTONES then
            seen[key] = true
            out.steps[#out.steps + 1] = r
        end
        if not out.route and r.step.action == "GATHER_LOOP" then
            local m = self:RoutePoints(r.guide, r.index)
            if #m.points > 0 then out.route = m end
        end
    end
    if not out.route and out.training then
        local m = self:RoutePoints(out.training.guide, out.training.index)
        if #m.points > 0 then out.route, out.trainerRoute = m, true end
    end
    -- The recipe you picked, if it's from this profession's window.
    local r = self.selectedRecipe
    local from = self.selectedRecipeProfession
    if A and A.MaterialPlan and type(r) == "table" and type(r.items) == "table" and from ~= nil
        and (from == p.name or from == L[p.name]) then
        out.recipe = r
        out.crafts = math.floor(Clamp(Finite(self.craftCount) or 1, 1, self.MAX_CRAFTS))
        out.materials = Safe(A.MaterialPlan, A, out.crafts, r.items) or {}
    end
    return out
end

-- The current crafting project in one line, or nil (read only).
function C:ProjectSummary()
    local CPJ = E.CraftProjects
    if type(AetherGuideCharDB) ~= "table" or not (CPJ and CPJ.Current) then return nil end
    local p = Safe(CPJ.Current, CPJ)
    if type(p) ~= "table" or Str(p.name) == "" then return nil end
    local total = 0
    for _, it in ipairs(type(p.items) == "table" and p.items or {}) do total = total + (Finite(it.count) or 0) end
    return (L["Crafting project: %s, %d to make"]):format(Str(p.name), total)
end

-- Loads an installed guide pack (the pack loader in AdaptiveProgress.lua),
-- only on a click and not in a fight. Nothing is downloaded.
function C:LoadPack(name, done)
    if not U.NotInFight() then return false end
    if not E.LoadAdaptivePack then self:Notify(L["That tool isn't in this version."]); return false end
    local ok, why = Safe(E.LoadAdaptivePack, E, name)
    self.cardCache, self.guideCatalog, self.embedRows = nil, nil, nil
    if self:IsShown() then self:Render() end
    if ok then
        self:Notify(done)
    else
        why = Str(why)
        self:Notify(why ~= "" and why or L["That pack couldn't load. It may not be installed."])
    end
    return ok == true
end

function C:LoadProfessionGuides()
    return self:LoadPack("AetherGuide_Professions", L["Profession guides loaded."])
end

local function Milestone(r)
    local head = r.training and (L["Next training: cap %d"]):format(r.target) or (L["Next milestone: skill %d"]):format(r.target)
    return head .. "  ·  " .. Describe(r.step)
end

local function ProfessionOverview()
    local list = Professions()
    local selected
    for _, p in ipairs(list) do if p.name == C.prof then selected = p end end
    selected = selected or list[1]
    local data = C:ProfessionSnapshot(selected)
    local hero = SkillCard()
    hero.hero, hero.weight = true, 1.94
    if selected then
        hero.iconKey = selected.name
        hero.lines = { { label = L["Current skill"], value = SkillText(selected), icon = selected.name } }
        if data.training then
            hero.lines[#hero.lines + 1] = (L["Next training: cap %d"]):format(data.training.target)
        end
        if data.nextStep then
            hero.lines[#hero.lines + 1] = (L["Next milestone: skill %d"]):format(data.nextStep.target)
        end
        if not data.training and not data.nextStep then
            hero.lines[#hero.lines + 1] = L["No milestones ahead in the loaded profession guides."]
        end
    end
    local steps = {}
    for _, r in ipairs(data.steps) do
        local v = r
        steps[#steps + 1] = Row(Milestone(v), function()
            if not U.NotInFight() then return end
            if Safe(E.SelectGuide, E, v.guide.id, v.index) then C:Hide() end
        end, Describe(v.step))
    end
    if #steps == 0 then steps[1] = L["No profession guide steps for this skill. Load the profession guides first."] end
    local mats = {}
    if data.recipe then
        mats[1] = (L["%s × %d"]):format(Str(data.recipe.name), data.crafts)
        for j = 1, math.min(4, #data.materials) do
            local m = data.materials[j]
            local name = Str(Safe(E.ItemName, E, m.itemId))
            if name == "" then name = "#" .. tostring(m.itemId) end
            local have, need = Finite(m.have), Finite(m.need)
            mats[#mats + 1] = { label = name, value = ("%s / %s"):format(tostring(m.have or "?"), tostring(m.need or "?")),
                subtitle = (L["Missing: %s"]):format(tostring(m.missing or "?")), icon = "bag", progress = have and need and need > 0 and Clamp(have / need, 0, 1) or nil }
        end
    else
        mats[1] = L["Pick one of your recipes first."]
    end
    local overview = {}
    for _, p in ipairs(list) do
        overview[#overview + 1] = { label = L[p.name], value = SkillText(p), icon = p.name,
            progress = p.cap and p.cap > 0 and Clamp(p.skill / p.cap, 0, 1) or nil }
    end
    if #overview == 0 then overview[1] = L["No professions seen yet."] end
    local project = C:ProjectSummary()
    if project then overview[#overview + 1] = project end
    local advice = {}
    if data.training then advice[#advice + 1] = Describe(data.training.step) end
    if data.nextStep then advice[#advice + 1] = Describe(data.nextStep.step) end
    if #advice == 0 then advice[1] = L["No profession guide steps for this skill. Load the profession guides first."] end
    -- A reference map: where the guide's points are, not a path to walk.
    local route = Card(data.trainerRoute and L["Training reference map"] or L["Gathering reference map"],
        data.route and {} or { L["No guide points for this profession yet."] },
        { Action(L["Gathering routes"], "gatherroute", ""), Page(L["Profession guides"], "professions") },
        nil, data.route, nil, "gathering")
    route.mapHeight, route.weight = 132, 1.23
    return {
        Card(L["My professions"], C:ProfessionRows(), { Page(L["All professions"], "professions") }),
        hero,
        Card(L["Leveling plan"], steps, { { label = L["Load profession guides"], run = function() C:LoadProfessionGuides() end },
            Page(L["Skill-up planner"], "recipeplan") }),
        Card(L["Material tracker"], mats, { Page(L["Your recipes"], "@recipes"), Page(L["Materials needed"], "@materials") },
            nil, nil, nil, "materials"),
        route,
        Card(L["Profession overview"], overview, { Page(L["Crafting projects"], "@projects") }),
        Card(L["Recommendations"], advice, { Page(L["Workshop"], "workshop") }),
        ToolCard(L["Quick actions"], L["Recipe and market tools."],
            { Page(L["Your recipes"], "@recipes"), Page(L["Market"], "@market") }),
    }
end

-- Read-only recipe directory and adjacent material preview. Stable selection is
-- scoped to the currently open profession, never a recipe row index alone.
local function RecipeKey(r)
    if type(r) ~= "table" or type(r.name) ~= "string" or type(r.items) ~= "table" then return nil end
    local id = Finite(r.recipeID)
    if id and id > 0 then return "id:" .. tostring(id) end
    local parts = {}
    for _, item in ipairs(r.items) do
        if type(item) ~= "table" then return nil end
        parts[#parts+1] = tostring(item.id) .. ":" .. tostring(item.count)
    end
    table.sort(parts)
    return r.name .. "|" .. table.concat(parts, ",")
end
function C:ProfessionRecipeCards()
    local A = E.Adaptive
    local recipes, why
    if A and A.CaptureRecipes then recipes, why = Safe(A.CaptureRecipes, A) end
    local profession = A and A.recipeProfession
    local list, seen = {}, {}
    if type(recipes) == "table" and type(profession) == "string" and profession ~= "" then
        for i = 1, math.min(#recipes, self.MAX_RETAINED) do
            local r = recipes[i]
            local key = RecipeKey(r)
            if key and not seen[key] then seen[key] = true; list[#list+1] = { recipe = r, key = key } end
        end
    end
    if self.recipeDirectoryProfession ~= profession then self.recipeDirectoryPage = 1; self.recipeDirectoryProfession = profession end
    local per = math.max(1, self.MAX_ROWS - 1)
    local pages = math.max(1, math.ceil(#list / per))
    local page = math.floor(Clamp(Finite(self.recipeDirectoryPage) or 1, 1, pages))
    self.recipeDirectoryPage = page
    local selected
    local key = self.selectedRecipeProfession == profession and RecipeKey(self.selectedRecipe)
    for _, item in ipairs(list) do if item.key == key then selected = item; break end end
    if not selected then selected = list[(page-1)*per+1]; self.craftCount = 1; self.recipeMaterialPage = 1 end
    self.selectedRecipe = selected and selected.recipe or nil
    self.selectedRecipeProfession = selected and profession or nil
    local rows = {}
    for i = (page-1)*per+1, math.min(page*per, #list) do
        local item = list[i]
        local r = item.recipe
        local cap = Safe(A.RecipeCapacity, A, r)
        local row = Row((L["%s · your bags can make %s"]):format(r.name, tostring(cap or "?")), function()
            C.selectedRecipe, C.selectedRecipeProfession = r, profession
            C.craftCount, C.recipeMaterialPage = 1, 1; C:Render()
        end)
        row.selected = selected and item.key == selected.key
        rows[#rows+1] = row
    end
    if #rows == 0 then rows[1] = type(why) == "string" and why or L["Open a profession window first"] end
    if pages > 1 then rows[#rows+1] = (L["Page %d of %d"]):format(page, pages) end
    local directory = Card(L["Your recipes"], rows, {
        { label = L["Previous page"], run = function() C.recipeDirectoryPage = (page-2)%pages+1; C:Render() end },
        { label = L["Next page"], run = function() C.recipeDirectoryPage = page%pages+1; C:Render() end },
        Page(L["Recipe atlas"], "recipeatlas") })
    local detail, materials = {}, {}
    local n = math.floor(Clamp(Finite(self.craftCount) or 1, 1, self.MAX_CRAFTS))
    self.craftCount = n
    if selected then
        detail = { profession, (L["%s × %d"]):format(selected.recipe.name, n) }
        local plan = Safe(A.MaterialPlan, A, n, selected.recipe.items)
        if type(plan) ~= "table" then plan = {} end
        local mpages = math.max(1, math.ceil(#plan/per))
        local mp = math.floor(Clamp(Finite(self.recipeMaterialPage) or 1, 1, mpages))
        self.recipeMaterialPage = mp
        for i = (mp-1)*per+1, math.min(mp*per, #plan) do
            local m = plan[i]
            local name = Str(Safe(E.ItemName, E, m.itemId))
            if name == "" then name = "#" .. tostring(m.itemId) end
            local have, need = Finite(m.have), Finite(m.need)
            materials[#materials+1] = { label = (L["%s: need %d, have %s, missing %s"]):format(name, need or 0, tostring(have or "?"), tostring(m.missing or "?")), progress = have and need and need > 0 and Clamp(have/need,0,1) or nil }
        end
        if mpages > 1 then materials[#materials+1] = Row((L["Page %d of %d"]):format(mp, mpages) .. " · " .. L["Next page"], function() C.recipeMaterialPage = mp%mpages+1; C:Render() end) end
    else detail[1] = L["Pick one of your recipes first."] end
    if #materials == 0 then materials[1] = L["No material data available."] end
    return { directory, Card(selected and selected.recipe.name or L["Your recipes"], detail, {
        { label = L["One fewer"], run = function() if C.selectedRecipe then C.craftCount = math.max(1,n-1); C:Render() end end },
        { label = L["One more"], run = function() if C.selectedRecipe then C.craftCount = math.min(C.MAX_CRAFTS,n+1); C:Render() end end },
        Page(L["Recipe tree"], "@crafttree") }), Card(L["Materials needed"], materials, { Page(L["Materials needed"], "@materials"), Page(L["Shopping list"], "@recipeshopping") }) }
end

function C:ProfessionPlannerCards()
    local list = Professions()
    local selected
    for _, p in ipairs(list) do if p.name == self.prof then selected = p end end
    selected = selected or list[1]
    local rows = {}
    local per = math.max(1, self.MAX_ROWS - 1)
    local pages = math.max(1, math.ceil(#list / per))
    local page = math.floor(Clamp(Finite(self.plannerPage) or 1, 1, pages))
    self.plannerPage = page
    for i = (page-1)*per+1, math.min(page*per,#list) do
        local p = list[i]
        local row = Row(L[p.name], function()
            C.prof = p.name; C.plannerMilestone = nil; C.plannerMilestonePage = 1; C:Render()
        end)
        row.selected = selected == p; row.icon = p.name; row.value = SkillText(p)
        row.progress = p.cap and p.cap > 0 and Clamp(p.skill/p.cap,0,1) or nil
        rows[#rows+1] = row
    end
    if #rows == 0 then rows[1] = L["No professions seen yet."] end
    if pages > 1 then rows[#rows+1] = Row((L["Page %d of %d"]):format(page,pages), function() C.plannerPage = page%pages+1; C:Render() end) end
    local data = self:ProfessionSnapshot(selected)
    local milestones, detail = {}, {}
    local chosen = data.steps[1]
    for _, v in ipairs(data.steps) do
        if self.plannerMilestone == tostring(v.guide.id)..":"..v.index then chosen = v end
    end
    local mpages = math.max(1, math.ceil(#data.steps/per))
    local mp = math.floor(Clamp(Finite(self.plannerMilestonePage) or 1,1,mpages))
    self.plannerMilestonePage = mp
    for i = (mp-1)*per+1, math.min(mp*per,#data.steps) do
        local v = data.steps[i]
        local row = Row(Milestone(v), function() C.plannerMilestone = tostring(v.guide.id)..":"..v.index; C:Render() end)
        row.selected = chosen == v; milestones[#milestones+1] = row
    end
    if mpages > 1 then milestones[#milestones+1] = Row((L["Page %d of %d"]):format(mp,mpages),function() C.plannerMilestonePage = mp%mpages+1; C:Render() end) end
    if #milestones == 0 then milestones[1] = L["No profession guide steps for this skill. Load the profession guides first."] end
    if selected then detail[#detail+1] = (L["Skill %s"]):format(SkillText(selected)) end
    if chosen then detail[#detail+1] = Milestone(chosen); detail[#detail+1] = Str(chosen.guide.title) end
    local actions = { Page(L["Skill-up planner"], "recipeplan") }
    if chosen then table.insert(actions,1,{label=L["Select this guide"],run=function() if U.NotInFight() and Safe(E.SelectGuide,E,chosen.guide.id,chosen.index) then C:Hide() end end}) end
    return { Card(L["My professions"],rows), Card(L["Skill progression"],detail,actions),
        Card(L["Leveling plan"],milestones,{{label=L["Load profession guides"],run=function() C:LoadProfessionGuides() end}}),
        Card(L["Crafting projects"],{self:ProjectSummary() or L["What your crafting projects need."]},{Page(L["Crafting projects"],"@projects"),Page(L["Recipe tree"],"@crafttree")}) }
end

function C:ProfessionMaterialsCards()
    -- Reuse the live recipe directory so both tabs share selection, quantity and inventory.
    local cards = self:ProfessionRecipeCards()
    cards[#cards+1] = Card(L["Your other characters"],{L["Materials your other characters were seen with."]},
        {Page(L["Other characters"],"altmats"),Page(L["Spare materials"],"surplus")})
    return cards
end

function C:ProfessionMarketCards()
    local td, pm = E.TradingDesk, E.ProfMarket
    local store = type(AetherGuideDB) == "table" and AetherGuideDB.tradeDesk
    local ids, seen = {}, {}
    local raw = td and td.Watched and type(store)=="table" and Safe(td.Watched,store)
    for _, v in ipairs(type(raw)=="table" and raw or {}) do
        local id = Finite(v)
        if id and id>0 and id%1==0 and not seen[id] then ids[#ids+1]=id; seen[id]=true end
        if #ids >= 60 then break end
    end
    local per = math.max(1,self.MAX_ROWS-1)
    local pages = math.max(1,math.ceil(#ids/per))
    local page = math.floor(Clamp(Finite(self.marketPage) or 1,1,pages)); self.marketPage=page
    local id = seen[self.marketItem] and self.marketItem or ids[(page-1)*per+1]
    self.marketItem=id
    local rows, detail = {}, {}
    for j=(page-1)*per+1,math.min(page*per,#ids) do
        local v=ids[j]
        local name=Str(Safe(E.ItemName,E,v)); if name=="" then name="#"..v end
        local row=Row(name,function() C.marketItem=v; C:Render() end)
        row.selected=v==id; rows[#rows+1]=row
    end
    if pages>1 then rows[#rows+1]=Row((L["Page %d of %d"]):format(page,pages),function() C.marketPage=page%pages+1; C:Render() end) end
    if #rows==0 then rows[1]=L["Nothing on your watchlist."] end
    if id then
        local line=Str(Safe(td.WatchLine,td,id)); if line~="" then detail[#detail+1]=line end
        local range=td.RangeOf and Safe(td.RangeOf,td,id,nil,30)
        local lines=type(range)=="table" and td.RangeLines and Safe(td.RangeLines,range,30)
        for _, v in ipairs(type(lines)=="table" and lines or {}) do if #detail<self.MAX_ROWS then detail[#detail+1]=v end end
    end
    if #detail==0 then detail[1]=L["Prices you've seen, not promised sale prices."] end
    local costs={}
    local recipe=self.selectedRecipe
    if type(recipe)=="table" and type(recipe.items)=="table" and pm and pm.CraftCost then
        local cost=Finite(Safe(pm.CraftCost,pm,recipe.items))
        costs[1]=Str(recipe.name)
        if cost and cost>=0 then costs[2]=L["One craft"]..": "..Str(Safe(pm.Money,cost)) else costs[2]=L["No material data available."] end
    else costs[1]=L["Pick one of your recipes first."] end
    return {Card(L["Watchlist"],rows,{Page(L["Trading desk"],"@market")}),Card(L["Market"],detail),
        Card(L["Crafting costs"],costs,{{label=L["Your recipes"],run=function() C.profTab="recipes"; C:Render() end}}),
        Card(L["Farming returns"],self.FarmLines and self:FarmLines() or {},{Action(L["Route gold"],"routegold",""),Action(L["Gold goals"],"goldplan","")})}
end

function C:ProfessionCustomCards()
    local ed,why
    if self.Editor then ed,why=self:Editor() end
    local work=ed and ed.work
    local steps=type(work)=="table" and type(work.steps)=="table" and work.steps or {}
    local per=math.max(1,self.MAX_ROWS-1)
    local pages=math.max(1,math.ceil(#steps/per))
    if self.customWork~=work then self.customWork=work; self.customPage=1 end
    local page=math.floor(Clamp(Finite(self.customPage) or 1,1,pages)); self.customPage=page
    local rows, detail={},{}
    local selected=ed and Finite(ed.sel)
    if not selected or selected%1~=0 or not steps[selected] then selected=#steps>0 and 1 or nil end
    for j=(page-1)*per+1,math.min(page*per,#steps) do
        local i,step=j,steps[j]
        if type(step)=="table" then
            local row=Row(("%d. %s"):format(i,Describe(step)),function()
                local now=C:Editor(); if now and now.work==work and work.steps[i]==step then now.sel=i; C:Render() end
            end); row.selected=i==selected; rows[#rows+1]=row
        end
    end
    if pages>1 then rows[#rows+1]=Row((L["Page %d of %d"]):format(page,pages),function() C.customPage=page%pages+1; C:Render() end) end
    if #rows==0 then rows[1]=why or L["Add at least one step first."] end
    local route=work and self:RoutePoints(work,(page-1)*per+1) or nil
    local map=Card(L["Route canvas"],{},nil,nil,route); map.mapHeight=220
    if not route or #route.points==0 then map.lines={L["No guide points for this profession yet."]} end
    local selectedStep=selected and steps[selected]
    if type(selectedStep)=="table" then detail[1]=Describe(selectedStep) end
    if work then detail[#detail+1]=Str(work.title); if ed.dirty then detail[#detail+1]=L["Not saved yet"] end end
    local actions={Page(L["Route editor"],"@routeeditor")}
    if ed and type(selectedStep)=="table" then actions[#actions+1]={label=L["Edit step"],run=function() local now=C:Editor(); if now and now.work==work and work.steps[selected]==selectedStep then now.sel=selected; C:OpenEmbedded("@stepedit",L["Route editor"]) end end} end
    return {map,Card(L["Waypoint list"],rows),Card(L["Route settings"],detail,actions),
        Card(L["Save and share"],{L["Review the draft before saving."]},{Page(L["Studio"],"@studio"),Page(L["Review and save"],"@editreview")})}
end

local function ProfessionCards()
    local p = C.profTab
    if p == "overview" then return ProfessionOverview() end
    if p == "recipes" then return C:ProfessionRecipeCards() end
    if p == "planner" then return C:ProfessionPlannerCards() end
    if p == "materials" then return C:ProfessionMaterialsCards() end
    if p == "markets" then return C:ProfessionMarketCards() end
    if p == "custom" then return C:ProfessionCustomCards() end
    return ProfessionOverview()
end

local function SettingsCards()
    return {
        ToolCard(L["Appearance"], L["Window and tracker appearance."], {
            { label = L["Window size"], run = function() C:CycleScale() end },
            { label = L["See-through"], run = function() C:CycleAlpha() end },
        }),
        Card(L["Tracker behavior"], {
            (L["Window size: %d%%"]):format(math.floor(Clamp(Setting("conceptAScale") or 1, 0.70, 1.20) * 100 + 0.5)),
            (L["See-through: %d%%"]):format(math.floor(Clamp(Setting("conceptAAlpha") or 0.96, 0.70, 1) * 100 + 0.5)),
            L["Layout"] .. ": " .. C.SettingLabel("conceptALayoutPreset"),
            L["Tracker detail"] .. ": " .. C.SettingLabel("conceptATrackerDensity"),
        }, { Page(L["Tracker layout"], "@settings"), { label = L["Reset the home cards"], run = function() C:ResetLayout() end },
            Page(L["All settings"], "@allsettings"), Classic(L["Commands"], "settings", "commands") }),
        ToolCard(L["Accessibility and tracker layout"], L["Choose how much information the tracker shows."], {
            Action(L["Compact"], "tracker", "compact"), Action(L["Standard"], "tracker", "standard"),
            Action(L["Detailed"], "tracker", "detailed"), Page(L["Tracker layout"], "@settings"),
        }),
        ToolCard(L["Guide packs"], L["Find installed guides and optional packs in the library."], {
            C.BrowseAction(L["Browse guides"], "all"), Page(L["Extensions"], "extensions"),
        }),
    }
end

-- Group real step ranges without inventing chapter boundaries. Clicking a
-- range only changes the dashboard preview.
-- Shared by Today and the tracker. A transport recommendation is not
-- treated as a live vehicle or boarding-state observation.
function C:TravelContext(step)
    local travel = E.Travel
    if not step or not travel or not travel.HandoffLine then return end
    local hint = Safe(E.GetTravelHint, E, step)
    local arrival = Safe(travel.HandoffLine, travel, step, hint)
    if not arrival then return end
    local direction = hint and hint.text
    if direction == arrival then direction = nil end
    return arrival, direction
end

-- Who the step is with: the NPC that gives (Accept) or takes (Turn in) its
-- quest, from the NPC data's quest lists. load = true may load the NPC data
-- (the dashboard, out of combat); the tracker only reads what is there.
function C.StepNpc(step, load)
    if type(step) ~= "table" or not Finite(step.questId) then return nil end
    local list = step.action == "ACCEPT" and "givers" or (step.action == "TURNIN" or step.action == "HANDIN") and "enders"
    local DS = E.DataSources
    if not list or not (DS and DS.NpcData and DS.Reverse) then return nil end
    local npcs = Safe(DS.NpcData, load == true and not U.Fighting())
    if type(npcs) ~= "table" then return nil end
    local rv = Safe(DS.Reverse, DS, load == true)
    local ids = type(rv) == "table" and type(rv[list]) == "table" and rv[list][step.questId]
    if type(ids) ~= "table" or #ids ~= 1 then return nil end -- several NPCs: no single name to give
    local n = npcs[ids[1]]
    local name = C.PlainNpcName(type(n) == "table" and Str(n.name) or "")
    return name ~= "" and name or nil
end

-- Where the step is, in words: "Elwynn Forest • 34.5, 84.2" (the map's name
-- from the game; the guide's own coordinates), or nil.
function C.StepPlace(step)
    if type(step) ~= "table" then return nil end
    local map = Finite(step.zoneMapId)
    local info = map and C_Map and C_Map.GetMapInfo and Safe(C_Map.GetMapInfo, map)
    local zone = type(info) == "table" and Str(Plain(info.name)) or ""
    local x, y = Finite(step.x), Finite(step.y)
    if step.coordUnit == "normalized" and x and y then x, y = x * 100, y * 100 end
    local coords = x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 and (x ~= 0 or y ~= 0)
        and ("%.1f, %.1f"):format(x, y) or nil
    if zone ~= "" and coords then return (L["%s • %s"]):format(zone, coords) end
    if zone ~= "" then return zone end
    return coords
end

-- A guide's sections: { first, last, name } for each, and true when the
-- guide names them itself. A step with section = "<place>" starts one that
-- runs until the next such step (the steps before the first named one make
-- a section of their own, with no name); the same name on two sections in a
-- row makes one. Without any, equal runs of at most
-- C.MAX_ROWS sections (at least 12 steps each). Pure.
C.GLASS_SECTIONS = 5
function C.GuideSections(g)
    local steps = type(g) == "table" and type(g.steps) == "table" and g.steps or {}
    local count = #steps
    local out = {}
    for j = 1, count do
        local name = type(steps[j]) == "table" and steps[j].section
        if type(name) == "string" and name:match("%S") then
            if #out == 0 and j > 1 then out[1] = { first = 1 } end
            -- The same place twice in a row is one section (a repeat after
            -- another place is its own entry on the timeline).
            local prev = out[#out]
            local same = prev and prev.name and prev.name:lower():gsub("^%s+", ""):gsub("%s+$", "")
                == name:lower():gsub("^%s+", ""):gsub("%s+$", "")
            if not same then out[#out + 1] = { first = j, name = name } end
        end
    end
    if #out > 0 then
        for n, b in ipairs(out) do b.last = out[n + 1] and out[n + 1].first - 1 or count end
        return out, true
    end
    local span = math.max(12, math.ceil(math.max(1, count) / C.MAX_ROWS))
    for first = 1, math.max(1, count), span do
        out[#out + 1] = { first = first, last = math.min(math.max(1, count), first + span - 1) }
    end
    return out, false
end

-- Today (Modern Glass): the guide banner, its sections, the current
-- objective as the largest card, a route preview of the destination and
-- you, the next two steps, and a card for what you must act on (a blocker
-- or a campaign hand-off) only when there is one. One blue action: Continue
-- guide (or Pick a guide / the hand-off's own action when that is the job).
C.TODAY_NEXT = 2
function C:GlassToday(g, i, step)
    if not g then
        local hero = Card(L["No guide yet"], { L["Pick a leveling guide to see your objective here."] }, {}, nil, nil, "guide")
        hero.glassHero = true
        local pick = Card(L["Current objective"], { L["No active guide selected."] },
            { { label = L["Find a guide"], primary = true, run = function() C:SetTab("guides") end } }, nil, nil, "objective")
        return { hero, pick }
    end
    local count = #g.steps
    local share, progress = self:Progress(g)
    local done, total = Safe(E.GetApplicableProgress, E, g)
    done, total = Finite(done), Finite(total)
    local heroLine
    if done and total and total > 0 then
        heroLine = (L["%d%% • %d of %d steps"]):format(math.floor(done / total * 100 + 0.5), done, total)
        -- 9.0: the time the rest takes (TimePlan.lua), when something real says.
        local TP = E.TimePlan
        local left = TP and done < total and TP.BannerPart(Safe(TP.For, TP, g))
        if left then heroLine = heroLine .. " • " .. left end
    end
    local hero = Card(g.title, { heroLine or L["Current guide"] }, {}, nil, nil, "guide")
    hero.glassHero, hero.progress = true, share
    hero.banner = step and step.skillName and C.ART_PROFESSION or C.ART_WORLD
    if step and step.zoneMapId == 1434 then hero.glassArtwork = "GlassHarbor" end
    if not step then
        -- The guide is finished: say so, and what comes next when the campaign knows.
        local cards = { hero }
        local handoff = Safe(E.CampaignHandoff, E, g)
        local actions, lines = {}, { L["All steps in this guide module are finished."] }
        if handoff and handoff.target and handoff.level then
            lines[#lines + 1] = (L["Level %d of %d needed for the next chapter."]):format(handoff.level, handoff.target)
        end
        if handoff and handoff.id then
            lines[#lines + 1] = (L["Next chapter: %s"]):format(Str(handoff.title))
            actions[1] = { label = L["Resume campaign"], primary = true, run = function()
                if U.NotInFight() then Safe(E.ResumeCampaign, E); C:Render() end
            end }
        else
            actions[1] = { label = L["Find a guide"], primary = true, run = function() C:SetTab("guides") end }
        end
        local finished = Card(L["Route complete"], lines, actions, nil, nil, "objective")
        cards[2] = finished
        return cards
    end
    -- Sections: the guide's own (a step with section = "<place>" starts one,
    -- and it runs until the next), else equal runs of steps named after the
    -- place most of their steps are in.
    local bounds, named = C.GuideSections(g)
    local current = 1
    for n, b in ipairs(bounds) do if i >= b.first then current = n end end
    if self.sectionGuide ~= g or self.sectionAnchor ~= i then
        self.sectionGuide, self.sectionAnchor, self.sectionPreview = g, i, nil
    end
    local section = self.sectionPreview or current
    if not bounds[section] then section = current end
    local from, to = bounds[section].first, bounds[section].last
    local sections, mapNames = {}, {}
    local states = { [0] = L["Upcoming"], [1] = L["Current"], [2] = L["Completed"] }
    for n, b in ipairs(bounds) do
        local target = n
        local first, endpoint = b.first, b.last
        local range = L["Steps %d–%d"]:format(first, endpoint)
        local best = b.name or ""
        if not named then
            local names, bestCount = {}, 0
            for j = first, endpoint do
                local entry = g.steps[j]
                local map = entry and entry.zoneMapId
                if map and mapNames[map] == nil then
                    local location = C_Map and Safe(C_Map.GetMapInfo, map)
                    mapNames[map] = location and Str(Plain(location.name)) or ""
                end
                local label = entry and entry.skillName or map and mapNames[map]
                if type(label) == "string" and label ~= "" then
                    names[label] = (names[label] or 0) + 1
                    if names[label] > bestCount then best, bestCount = label, names[label] end
                end
            end
        end
        local state = n == current and 1 or n < current and 2 or 0
        sections[#sections + 1] = { label = best ~= "" and best or range, place = best, range = range,
            subtitle = (best ~= "" and not named) and (states[state] .. "  ·  " .. range) or states[state],
            selected = self.sectionPreview ~= nil and n == section, sectionState = state, tip = range .. "  ·  " .. states[state],
            run = function() C.sectionPreview = target; C:Render() end }
    end
    -- One place for every section (a guide in one zone): the step ranges
    -- tell them apart, the state goes under them.
    local places = {}
    for _, row in ipairs(sections) do places[row.place] = true end
    if not named and next(places) and not next(places, next(places)) then
        for _, row in ipairs(sections) do
            row.label, row.subtitle = row.range, states[row.sectionState]
        end
    end
    -- At most C.GLASS_SECTIONS a card: a window centred on the current
    -- section (Completed before it, Upcoming after it).
    -- (Large text: C.COMPACT_SECTIONS, 10-105.)
    local most = C.TodayCompact and C.TodayCompact() and C.COMPACT_SECTIONS or C.GLASS_SECTIONS
    if #sections > most then
        local first = math.max(1, math.min(current - math.floor(most / 2), #sections - most + 1))
        local shown = {}
        for n = first, first + most - 1 do shown[#shown + 1] = sections[n] end
        sections = shown
    end
    local list = Card(L["Guide sections"], sections, {}, nil, nil, "sections", "guide")
    list.presentation = "directory"
    -- The current objective: what to do, with whom, where. One blue action.
    local focus
    if section == current then
        local rows = {}
        local npc = C.StepNpc(step, true)
        if npc then rows[#rows + 1] = { label = npc, tone = "npc" } end
        local place = C.StepPlace(step)
        if place then rows[#rows + 1] = { label = place, tone = "muted" } end
        local note = Str(Safe(E.GetStepNote, E, step) or step.note)
        if note ~= "" and #rows < 2 then rows[#rows + 1] = note end
        for _, objective in ipairs(self.ObjectiveRows and self.ObjectiveRows(step) or {}) do
            if #rows >= self.MAX_ROWS then break end
            rows[#rows + 1] = { label = objective.label, progress = objective.progress,
                value = objective.have and objective.need and ("%d / %d"):format(objective.have, objective.need) or nil }
        end
        focus = Card(C.GlassDescribe(step), rows, { { label = L["Continue guide"], primary = true, run = function() C:Hide() end } },
            nil, nil, "objective", "quest")
        focus.kicker = L["Current objective"]
        local itemID = step.itemId or step.itemID
        focus.objectiveTexture = itemID and GetItemIcon and Safe(GetItemIcon, itemID) or nil
    else
        local rows = {}
        for _, item in ipairs(self:Steps(g, from, 5)) do
            if item.index > to then break end
            rows[#rows + 1] = { label = C.GlassDescribe(item.step), number = item.index }
        end
        if #rows == 0 then rows[1] = L["No steps ahead."] end
        focus = Card(L["Section preview"], rows, { { label = L["Back to current step"], primary = true,
            run = function() C.sectionPreview = nil; C:Render() end } }, nil, nil, "objective", "quest")
        focus.kicker = sections[section] and sections[section].label or nil
    end
    -- The route preview: the destination and you (when you are on its map).
    local route = self:RoutePoints(g, i, step)
    local routeLines = {}
    if #route.points == 0 then routeLines[1] = L["This step has no map location."]
    elseif not self:Contrast() and not C.MapArt(route.mapID, C.MAX_TILES) then
        -- 10.0: no zone art from the game for this map: say so in one line
        -- under the map (GlassDashboard draws route.note there, out of the
        -- map's height), the marks still show.
        route.note = L["No map art"]
    end
    local arrival, direction = self:TravelContext(step)
    if direction then routeLines[#routeLines + 1] = direction end
    if arrival then routeLines[#routeLines + 1] = arrival end
    -- 9.0: hearthstone and flight advice (TimePlan.lua) under it, when there is any.
    local tips = section == current and C.TravelTips(g, i, step)
    for _, row in ipairs(tips and tips.rows or {}) do routeLines[#routeLines + 1] = row end
    local context = Card(L["Route preview"], routeLines, { Page(L["Travel itinerary"], "@travelitinerary") },
        nil, #route.points > 0 and route or nil, "route")
    if tips then context.titleActions = { tips.hide } end
    -- The next two steps.
    local upcoming = {}
    local nextCount = C.TodayCompact and C.TodayCompact() and C.COMPACT_NEXT or C.TODAY_NEXT
    for _, item in ipairs(self:Steps(g, i + 1, nextCount)) do
        upcoming[#upcoming + 1] = { label = C.GlassDescribe(item.step), number = item.index }
    end
    if #upcoming == 0 then upcoming[1] = L["No steps ahead."] end
    local nextCard = Card(L["Up next"], upcoming, {}, nil, nil, "next", "quest")
    nextCard.presentation = "inline"
    -- Advice under the next steps (turn-ins here, bag space ahead).
    if section == current and self.AdviceLines then
        local advice = self.AdviceLines(step, g, i, "today")
        if #advice > 0 then nextCard.advice = advice end
    end
    local cards = { hero, list, focus, context, nextCard }
    -- A dungeon your level and quest log are ready for, offered once (DungeonNudge.lua).
    local DN = E.DungeonNudge
    local nudge = DN and DN.TodayCard and Safe(DN.TodayCard, DN, C)
    if type(nudge) == "table" then cards[#cards + 1] = nudge end
    -- Only what you must act on: a blocker on this step.
    local cc = E.CampaignContinuity
    local recovery = section == current and cc and cc.StepRecovery and Safe(cc.StepRecovery, cc, step, g)
    if recovery and recovery.action ~= "travel" and Str(recovery.text) ~= "" then
        cards[#cards + 1] = Card(L["Step needs attention"], { { label = recovery.text, tone = "danger" } },
            { Page(L["Recover this step"], "@steprecovery") }, nil, nil, "attention")
    end
    return cards
end

-- Travel tips (Today, under the route preview): TimePlan.lua's advice, one
-- line each; the small button beside the title hides them. Advice only:
-- nothing here acts for you. Returns { rows, hide } or nil.
function C.TravelTips(g, i, step)
    local TP = E.TimePlan
    if not (TP and TP.Advice) or U.Fighting() then return nil end
    local advice = Safe(TP.Advice, TP, g, i, step)
    if type(advice) ~= "table" or #advice == 0 then return nil end
    local rows = {}
    for _, a in ipairs(advice) do rows[#rows + 1] = { label = a.text, travelTip = true } end
    return { rows = rows, hide = { label = "×", tip = L["Hide these travel tips"], run = function()
        if U.NotInFight() then TP:Dismiss(advice); C:Render() end
    end } }
end

-- Tools (Modern Glass): a pinned row, then three groups by what you are
-- trying to do (Play, Plan, Review), three tools each. The tools that don't
-- fit the groups stay one row below, and your own pinned commands after it.
C.TOOL_GROUPS = {
    { L["Play"], { { L["Routes"], "routes" }, { L["Dungeons"], "dungeons" }, { L["Quests"], "quests" } } },
    { L["Plan"], { { L["Professions"], "professions" }, { L["Gold"], "gold" }, { L["Collections"], "collections" } } },
    { L["Review"], { { L["Analytics"], "analytics" }, { L["Guide Studio"], "@studio" }, { L["Settings"], "settings" } } },
}
function C:GlassTools()
    local function Open(id)
        if id:sub(1, 1) == "@" then return function() C:OpenEmbedded(id) end end
        return function() C:SetTab(id) end
    end
    local pinned = Card(L["Tools"], {}, {
        Page(L["Travel itinerary"], "@travelitinerary"),
        { label = L["Recipe planner"], run = function() C:SetTab("professions"); C:SetProfTab("planner") end },
        { label = L["Quest lookup"], run = function() C:SetTab("quests") end },
        { label = L["More"], glassMore = true, tip = L["More tools and your pinned commands"],
            run = function() C:OpenEmbedded("@moretools", L["More"]) end },
    }, nil, nil, "toolbar")
    pinned.glassHero, pinned.banner = true, C.ART_PROFESSION
    local cards = { pinned }
    for _, group in ipairs(C.TOOL_GROUPS) do
        local rows = {}
        for _, tool in ipairs(group[2]) do
            local id = tool[2]
            rows[#rows + 1] = { label = tool[1], icon = id:gsub("^@", ""), run = Open(id) }
        end
        local card = Card(group[1], rows, {}, nil, nil, "group")
        card.presentation = "directory"
        cards[#cards + 1] = card
    end
    return cards
end

-- More (Modern Glass Tools): what doesn't fit Play, Plan and Review, and
-- your own pinned commands, a page inside the window behind the pinned
-- row's More button, so the Tools page keeps only its three columns.
function C.GlassMoreCards()
    local cards = { Card(L["More tools"], {}, {
        { label = L["Adventure Director"], run = function() C:SetTab("director") end },
        { label = L["Knowledge Center"], run = function() C:OpenEmbedded("knowledge") end },
        { label = L["Workspaces"], run = function() C:OpenEmbedded("workspaces") end },
        { label = L["Extensions"], run = function() C:OpenEmbedded("extensions") end },
        -- 9.0 (feature 8): the bug report with its short summary (BugReport.lua).
        { label = L["Report a problem"], tip = L["A short summary and the full report, ready to copy and paste in a post."],
            run = function() if E.BugReport then E.BugReport.Open() elseif E.OpenBugReport then E.OpenBugReport() end end },
    }, nil, nil, "more") }
    local pins = PinnedCard()
    if E.DashboardSettings and E.DashboardSettings.Palette and pins then cards[#cards + 1] = pins end
    return cards
end

-- The cards of the view you're on.
function C:Cards()
    local s, i, g = self:Active()
    local t = self.tab
    if self.modernGlass then
        if t == "home" then return self:GlassToday(g, i, s) end
        if t == "guides" and self.GuideLibraryCards then return self:GuideLibraryCards() end
        if t == "tools" then return self:GlassTools() end
    end
    if t == "home" then
        return { GuideCard(g, s), DirectorCard(), RouteCard(g, i), QuestCard(g, i), SkillCard(), RiskCard(g, i),
            CollectionCard(), ActivityCard(), PinnedCard() }
    elseif t == "professions" then
        return ProfessionCards()
    elseif t == "gold" then
        return C.GoldCards and C:GoldCards() or {}
    elseif t == "guides" then
        local tools = {
            GuideCard(g, s),
            C.RecommendedCard and C:RecommendedCard()
                or Card(L["Loaded guides"], GuideLibrary(), { Page(L["Pick a guide"], "@guides"), Classic(L["Class guides"], "class") }),
            C.KindsCard and C:KindsCard() or ToolCard(L["Kinds of guide"], L["Browse the packs you have and the ones you can add."], {
                Classic(L["Endgame"], "endgame"), Classic(L["Exploring"], "exploring"),
                Classic(L["Battlegrounds"], "pvp"), Classic(L["World events"], "events"),
            }),
            ToolCard(L["Make a guide"], L["Write, check and share guide drafts."],
                { Page(L["Studio"], "@studio"), Page(L["Guide Factory"], "@factory"), Action(L["Review guide"], "review", "") }),
            ToolCard(L["Guide exchange"], L["Bring routes in, write them out, and pick your path."], {
                { label = L["Import"], run = function() C:ShowExchange("import", L["Import"], "") end },
                { label = L["Export"], run = function() C:OpenExport() end },
                Page(L["Your imported routes"], "@imports"), Page(L["Route choices"], "@choices"),
            }),
            ToolCard(L["Class guides"], L["Your talent window marks the next talent for the spec you pick. It never spends points for you."],
                { Page(L["Pick your spec"], "@specs") }),
        }
        if C.GuideLibraryCards and not C.Guided() then
            local cards = C:GuideLibraryCards()
            for j = 3, #tools do cards[#cards + 1] = tools[j] end
            return cards
        end
        return tools
    elseif t == "routes" then
        local cards = {
            RouteCard(g, i), QuestCard(g, i),
            ToolCard(L["Travel options"], L["Compare the travel options available for the current objective."],
                { Page(L["Travel itinerary"], "@travelitinerary"), Action(L["Route tools"], "route", ""), Page(L["Route shape"], "routeopt") }),
            ToolCard(L["Exploring"], L["Places and routes the add-on knows."],
                { Action(L["Atlas"], "atlas", ""), Action(L["Gathering routes"], "gatherroute", ""),
                    C.BrowseAction(L["Find a guide"], "all", "exploring") }),
        }
        cards[1].title = L["Route overview"]
        local rows = {}
        for _, row in ipairs(self:Steps(g, i, 5)) do
            rows[#rows + 1] = { label = Describe(row.step), number = row.index, selected = row.index == i }
        end
        if #rows == 0 then rows[1] = L["No steps ahead."] end
        local steps = Card(L["Route stops"], rows, { Page(L["Quest details"], "@quest") }, nil, nil, nil, "route")
        steps.presentation = "timeline"
        table.insert(cards, 2, steps)
        local route = self:RoutePoints(g, i)
        local base = self:CampaignBaseReviewCard(route)
        if base then table.insert(cards, 4, base) end
        local evidence = self:KalimdorReviewCard(route)
        if evidence then evidence.presentation = "detail"; cards[#cards + 1] = evidence end
        return cards
    elseif t == "quests" then
        local directory, detail = self:QuestWorkspace()
        return {
            directory, detail, QuestCard(g, i), GuideCard(g, s),
            ToolCard(L["Quest details"], L["What a quest needs and what it leads to."],
                { Page(L["Quest details"], "@quest"), Page(L["Knowledge Center"], "knowledge") }),
            RiskCard(g, i),
            ToolCard(L["Report this step"], L["What's wrong? Saved on this computer. Nothing is sent."], {
                { label = L["Report this step"], run = function() C:OpenNotes("report") end },
                { label = L["How was this step?"], run = function() C:OpenNotes("feedback") end },
            }),
        }
    elseif t == "director" then
        local directory, detail = self:DirectorWorkspace()
        return {
            directory, detail, GuideCard(g, s), RiskCard(g, i),
            ToolCard(L["Plan ahead"], L["Goals, suggestions and getting ready."],
                { Page(L["Activity center"], "home"), Page(L["Preparation"], "prep") }),
        }
    elseif t == "dungeons" then
        local list = DungeonCard()
        -- No walkthroughs loaded: load the installed pack, or find one.
        local DI = E.DungeonIntel
        local known = DI and Safe(DI.Dungeons, DI)
        if type(known) ~= "table" or #known == 0 then
            list.actions[2] = { label = L["Load dungeon guides"],
                run = function() C:LoadPack("AetherGuide_DungeonsAndClasses", L["Dungeon guides loaded."]) end }
        end
        list.actions[4] = C.BrowseAction(L["Browse dungeon guides"], "all", "dungeons")
        local picked = C.instance
        if not picked and g and g.kind == "walkthrough" then picked = g end
        if not picked and type(known) == "table" and known[1] then picked = known[1].guide; C.instance = picked end
        -- Rebuild the directory after assigning the initial preview.
        if picked and type(known) == "table" then
            list.lines, C.dungeonPreviewPage = C:DungeonPreview(known, C.dungeonPreviewPage)
        end
        return {
            list, DungeonDetail(), DungeonBossCard(), C:DungeonEncounterCard(picked),
            ToolCard(L["Getting ready and loot"], L["Gear, consumables and your role."],
                { Page(L["Role check"], "roleready"), Page(L["Loot plan"], "lootplan") }),
            ToolCard(L["Your runs"], L["How your runs went."], { Page(L["Dungeon numbers"], "dstats"), Page(L["Runs"], "runs") }),
        }
    elseif t == "collections" then
        local directory, detail = self:CollectionWorkspace()
        return {
            directory, detail, CollectionCard(),
            ToolCard(L["Mounts and pets"], L["What each one needs."],
                { Page(L["Mounts"], "collectmounts"), Page(L["Pets"], "collectpets") }),
            ToolCard(L["Reputation"], L["Your standing and its rewards."],
                { Page(L["Reputation"], "reputation"), Page(L["Collection goals"], "collectgoals") }),
            ToolCard(L["Exploring"], L["Zones to find and rare creatures."], { Page(L["Rares"], "collectrare"), Action(L["Atlas"], "atlas", "") }),
        }
    elseif t == "tools" then
        return {
            ToolCard(L["Knowledge Center"], L["Search everything the add-on knows and its tools."],
                { Page(L["Knowledge Center"], "knowledge"), Page(L["Tools"], "tools") }),
            ToolCard(L["Studio"], L["Check a guide's steps and edit guides."],
                { Page(L["Studio"], "@studio"), Page(L["Guide Factory"], "@factory"), Action(L["Review guide"], "review", "") }),
            ToolCard(L["Workspaces and extensions"], L["Your workspaces and the add-ons that extend AetherGuide."],
                { Page(L["Workspaces"], "workspaces"), Page(L["Extensions"], "extensions") }),
            ToolCard(L["Usual dashboard"], L["Every part of the usual dashboard is still there."], {
                Classic(L["Usual dashboard"], "foryou"), Classic(L["Get more guides"], "getmore"),
                Classic(L["Characters"], "characters"),
            }),
        }
    elseif t == "analytics" then
        local S = E.AdventureStats
        local forecast, rewards = self:ForecastCards()
        return {
            forecast, rewards, ActivityCard(),
            Card(L["Leveling numbers"], Lines(S and S.XPLines, S, 6),
                { Action(L["Activity"], "activity", ""), Action(L["Forecast"], "forecast", "") }),
            ToolCard(L["Gold numbers"], L["Prices and farming you've recorded."],
                { Page(L["Market"], "@market"), Action(L["Route gold"], "routegold", "") }),
            Card(L["Your records"], Lines(S and S.RecordLines, S, 6),
                { Action(L["Records"], "records", ""), Page(L["Dungeon numbers"], "dstats") }),
        }
    elseif t == "settings" then
        return SettingsCards()
    end
    return {}
end

---------------------------------------------------------------------------
-- Inside pages: rows { text, onClick, tooltip }, like the activity center's
---------------------------------------------------------------------------
local function AddRow(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end

C.EMBED_TITLES = {
    ["@guides"] = L["Pick a guide"], ["@recipes"] = L["Your recipes"], ["@materials"] = L["Materials needed"],
    ["@quest"] = L["Quest details"], ["@collections"] = L["Your collection"], ["@settings"] = L["Tracker layout"],
    ["@recipeshopping"] = L["Shopping list"], ["@allsettings"] = L["All settings"], ["@travelitinerary"] = L["Travel itinerary"],
}
-- Where "Open in its own window" goes from each of Concept A's own pages.
C.EMBED_NATIVE = {
    ["@guides"] = function() C:Classic("leveling") end,
    ["@recipes"] = function() C:Activity("recipes") end,
    ["@materials"] = function() C:Activity("recipes") end,
    ["@quest"] = function() C:Launch("quest", "") end,
    ["@collections"] = function() C:Activity("collect") end,
    ["@settings"] = function() C:Classic("settings") end,
    ["@allsettings"] = function() C:Classic("settings") end,
}

local Pages = {}
C.Pages = Pages -- ConceptAWorkspaces.lua adds the Studio and Trading desk pages

Pages["@guides"] = function(rows)
    for _, q in ipairs(FittingGuides(C.MAX_RETAINED)) do
        local r = PickGuideRow(q)
        AddRow(rows, r.label, r.run, r.tip)
    end
    if #rows == 0 then AddRow(rows, L["No guides are loaded."]) end
end

Pages["@quest"] = function(rows)
    local step = C:Active()
    local q = step and Finite(step.questId)
    local QK = E.QuestKnowledge
    if not q then AddRow(rows, L["This step has no quest."]); return end
    for _, line in ipairs(QK and Safe(QK.Lines, QK, q) or {}) do
        if type(line) == "string" and line ~= "" then AddRow(rows, line, nil, line) end
    end
    if #rows == 0 then AddRow(rows, L["The add-on knows nothing more about this quest."]) end
end

-- Recipes from your open profession window (AdaptiveProgress.lua).
Pages["@recipes"] = function(rows)
    local A = E.Adaptive
    local recipes, why
    if A and A.CaptureRecipes then recipes, why = Safe(A.CaptureRecipes, A) end
    if type(why) == "string" then AddRow(rows, why) end
    if type(recipes) ~= "table" then recipes = {} end
    for j = 1, math.min(C.MAX_RETAINED, #recipes) do
        local r = recipes[j]
        if type(r) == "table" and type(r.items) == "table" then
            local cap = Safe(A.RecipeCapacity, A, r)
            AddRow(rows, (L["%s · your bags can make %s"]):format(Str(r.name), tostring(cap or "?")), function()
                C.selectedRecipe = r
                C.selectedRecipeProfession = A.recipeProfession
                C.craftCount = 1
                C:OpenEmbedded("@materials", L["Materials needed"])
            end, L["Pick it to see what it needs, for as many as you want to make."])
        end
    end
    if #rows == 0 then AddRow(rows, L["Open a profession window first"]) end
end

-- What the picked recipe needs for n crafts, against your bags.
Pages["@materials"] = function(rows)
    local A = E.Adaptive
    local r = C.selectedRecipe
    if not (A and A.MaterialPlan and type(r) == "table" and type(r.items) == "table") then
        AddRow(rows, L["Pick one of your recipes first."], function() C:OpenEmbedded("@recipes", L["Your recipes"]) end)
        return
    end
    local n = math.floor(Clamp(C.craftCount or 1, 1, C.MAX_CRAFTS))
    C.craftCount = n
    AddRow(rows, (L["%s × %d"]):format(Str(r.name), n))
    AddRow(rows, L["One more"], function() C.craftCount = math.min(C.MAX_CRAFTS, n + 1) end)
    AddRow(rows, L["One fewer"], function() C.craftCount = math.max(1, n - 1) end)
    local plan = Safe(A.MaterialPlan, A, n, r.items) or {}
    -- 9.0: where to buy what's missing (BuyList.lua).
    local BL, places = E.BuyList, {}
    if BL and BL.Places then
        local entries = {}
        for _, m in ipairs(plan) do entries[#entries + 1] = { item = m.itemId, need = Finite(m.need) or 0, have = Finite(m.have) } end
        places = BL.Places(entries)
    end
    for _, m in ipairs(plan) do
        local name = Str(Safe(E.ItemName, E, m.itemId))
        if name == "" then name = "#" .. tostring(m.itemId) end
        local text = (L["%s: need %d, have %s, missing %s"]):format(name, m.need or 0, tostring(m.have or "?"), tostring(m.missing or "?"))
        local p = places[tonumber(m.itemId) or 0]
        if p then text = text .. " \194\183 " .. BL.PlaceText(p) end
        AddRow(rows, text)
    end
    AddRow(rows, L["Your recipes"], function() C:OpenEmbedded("@recipes", L["Your recipes"]) end)
end

-- Resolve the output before opening the project. Stage the record so a
-- rejected quantity or a full project list leaves saved projects unchanged.
function C:SaveRecipeBatch(recipe, crafts)
    local projects = E.CraftProjects
    if U.Fighting and U.Fighting() then return false end
    if type(AetherGuideCharDB) ~= "table" or not (projects and projects.Store and projects.New and projects.AddItem) then
        return false, L["That tool isn't in this version."]
    end
    local product = Finite(recipe.productID)
    local perCraft = Finite(recipe.outputPerCraft)
    local quantity = perCraft and perCraft * crafts
    if not product or product <= 0 or product % 1 ~= 0 or not perCraft or perCraft < 1
        or perCraft % 1 ~= 0 or quantity > 1000 then
        return false, L["A fixed recipe output is required to save this batch."]
    end
    local store = projects.Store()
    local staged = { list = {} }
    for index, project in ipairs(store.list) do staged.list[index] = project end
    local project, why = projects.New(staged, recipe.name, time and time() or 0)
    if not project then return false, why end
    local item, errorText = projects.AddItem(project, product, quantity)
    if not item then return false, errorText end
    store.list[#store.list + 1] = project
    store.current = #store.list
    if projects.Changed then projects.Changed() end
    self.selectedProject = project
    self:OpenEmbedded("@project")
    return true
end

-- Compute this list from the selected recipe and current bags on each refresh.
Pages["@recipeshopping"] = function(rows)
    local adaptive = E.Adaptive
    local recipe = C.selectedRecipe
    if not (adaptive and adaptive.MaterialPlan and RecipeKey(recipe)) then
        AddRow(rows, L["Pick one of your recipes first."], function()
            C:OpenEmbedded("@recipes", L["Your recipes"])
        end)
        return
    end
    local count = math.floor(Clamp(Finite(C.craftCount) or 1, 1, C.MAX_CRAFTS))
    AddRow(rows, (L["%s × %d"]):format(recipe.name, count))
    if E.CraftProjects and RecipeKey(recipe) and recipe.productID and recipe.outputPerCraft then
        AddRow(rows, L["Save batch as crafting project"], function()
            if C.selectedRecipe ~= recipe or C.craftCount ~= count then return end
            local ok, why = C:SaveRecipeBatch(recipe, count)
            if not ok and why then C:Notify(why) end
        end)
    end
    local plan = Safe(adaptive.MaterialPlan, adaptive, count, recipe.items)
    if type(plan) ~= "table" or #plan == 0 then
        AddRow(rows, L["No material data available."])
        return
    end
    -- 9.0: need, have and missing for every material, by where to buy it
    -- (BuyList.lua): a vendor, the Auction House with the last price you
    -- saw, or neither (gather, make or loot it).
    local BL = E.BuyList
    local entries = {}
    for _, material in ipairs(plan) do
        entries[#entries + 1] = { item = material.itemId, need = Finite(material.need) or 0, have = Finite(material.have) }
    end
    local list = BL and Safe(BL.FromCounts, entries, BL.ItemLook(), 100)
    if type(list) ~= "table" then
        AddRow(rows, L["No material data available."])
        return
    end
    BL:Wait("recipe", list.waiting, tostring(RecipeKey(recipe)) .. ":" .. tostring(count), function()
        if C.embedded == "@recipeshopping" and C:IsShown() and not (InCombatLockdown and InCombatLockdown()) then
            C.embedRows = nil
            C:Render()
        end
    end)
    local any = false
    for _, group in ipairs({ { list.vendor, L["Buy from a vendor"] }, { list.auction, L["Auction House"] },
        { list.other, L["Can't be bought"] } }) do
        if #group[1] > 0 then
            AddRow(rows, group[2])
            for _, r in ipairs(group[1]) do
                any = true
                local name = Str(r.name)
                if name == "" then name = "#" .. tostring(r.item) end
                local text = (L["%s: need %d, have %s, missing %s"]):format(name, r.need, tostring(r.have or 0), tostring(r.missing or r.need))
                AddRow(rows, "  " .. text .. " \194\183 " .. BL.PlaceText(r), nil, BL.PlaceText(r))
            end
        end
    end
    if not any then
        AddRow(rows, L["Your bags contain everything for this batch."])
    end
end

Pages["@collections"] = function(rows)
    local co = E.Collections
    if co and co.Ensure then Safe(co.Ensure, co) end
    local list = co and co.List and Safe(co.List, co)
    if type(list) ~= "table" or #list == 0 then AddRow(rows, L["Collection data isn't loaded."]); return end
    for j = 1, math.min(C.MAX_RETAINED, #list) do
        local r = list[j]
        if type(r) == "table" and type(r.e) == "table" then
            local line = co.Line and Safe(co.Line, r) or Str(r.e.name or r.e.key)
            AddRow(rows, Str(line), nil, Str(line))
        end
    end
end

-- The tracker's layout settings, each a click to the next choice.
C.TRACKER_SETTINGS = { "conceptALayoutPreset", "conceptATrackerDensity", "conceptAArt", "conceptAAutoRefresh", "conceptAMotion", "trackerWidth", "trackerUpcoming", "accessLargeText", "accessHighContrast",
    "conceptATrackerScale", "conceptATrackerAlpha" }

local function Def(key)
    for _, d in ipairs(E.settingDefs or {}) do if d.key == key then return d end end
    return nil
end

local function ChoiceLabel(d, v)
    if type(v) == "boolean" then return U.OnOff(v) end
    for _, c in ipairs(d.choices or {}) do if c.value == v then return L[c.label] end end
    return tostring(v)
end

-- A setting's current choice in words (its own choice label).
function C.SettingLabel(key)
    local d = Def(key)
    local v = Setting(key)
    if not d then return Str(v) end
    if v == nil then v = d.default end
    return ChoiceLabel(d, v)
end

-- Reuse the registered settings, preserving engine validation and undo.
function C.RegisteredSettingRows(keys)
    local rows, seen = {}, {}
    for _, key in ipairs(keys or {}) do
        local d = Def(key)
        if d and not seen[key] and (type(d.default) == "boolean" or (type(d.choices) == "table" and #d.choices > 0)) then
            seen[key] = true
            local v = Setting(key)
            if v == nil then v = d.default end
            AddRow(rows, L[d.label] .. ": " .. ChoiceLabel(d, v), function()
                local now = Setting(key)
                if now == nil then now = d.default end
                if type(d.default) == "boolean" and not d.choices then
                    E:SetSetting(key, now ~= true)
                elseif type(d.choices) == "table" and #d.choices > 0 then
                    local nextValue = d.choices[1].value
                    for j, c in ipairs(d.choices) do
                        if c.value == now then nextValue = d.choices[j % #d.choices + 1].value; break end
                    end
                    E:SetSetting(key, nextValue)
                end
            end, d.tooltip and L[d.tooltip] or nil)
        end
    end
    return rows
end
Pages["@settings"] = function(rows)
    for _, row in ipairs(C.RegisteredSettingRows(C.TRACKER_SETTINGS)) do rows[#rows+1]=row end
    AddRow(rows, L["Window check"], function() C:OpenEmbedded("@windowaudit") end)
end
local function SettingsCategoryRows(category)
    local keys = {}
    for _, def in ipairs(E.settingDefs or {}) do
        if type(def.key) == "string" and def.label and E:GetSettingSection(def) == category then
            keys[#keys + 1] = def.key
        end
    end
    return C.RegisteredSettingRows(keys)
end

local function RegisterSettingsPage(category)
    local id = category.id
    local key, title = "@settings/" .. id, L[category.label]
    C.EMBED_TITLES[key] = title
    C.EMBED_NATIVE[key] = function() C:Classic("settings", id) end
    Pages[key] = function(rows)
        for _, row in ipairs(SettingsCategoryRows(id)) do rows[#rows + 1] = row end
    end
    return key, title
end

function C:OpenRegisteredSettings(id)
    local key, title = "@allsettings", L["All settings"]
    if id then
        local category
        for _, item in ipairs(E.SETTING_SECTIONS or {}) do
            if item.id == id then category = item; break end
        end
        if not category or #SettingsCategoryRows(id) == 0 then return false end
        key, title = RegisterSettingsPage(category)
    end
    self:SetTab("settings")
    self:OpenEmbedded(key, title)
    return self:Show()
end

Pages["@allsettings"] = function(rows)
    for _, category in ipairs(E.SETTING_SECTIONS or {}) do
        if #SettingsCategoryRows(category.id) > 0 then
            local key, title = RegisterSettingsPage(category)
            AddRow(rows, title, function() C:OpenEmbedded(key, title) end)
        end
    end
end

C.CARD_PAGES = C.CARD_PAGES or {}
C.CARD_PAGES["@campaignresume"] = function()
    local cc = E.CampaignContinuity
    local plan = cc and cc:ResumePreview()
    local lines, actions = {}, {}
    if plan then
        lines[1] = plan.title or plan.id
        if plan.index then lines[#lines + 1] = (L["Step %d"]):format(plan.index) end
        if plan.step then lines[#lines + 1] = Describe(plan.step) end
        for _, why in ipairs(plan.why or {}) do lines[#lines + 1] = why end
        if plan.target then
            lines[#lines + 1] = (L["Target level: %d"]):format(plan.target)
            actions[1] = Action(L["Review level-gap route"], "campaign", "bridge")
        else
            actions[1] = { label = L["Resume campaign"], run = function()
                if not U.NotInFight() then return end
                if cc:ApplyResumePreview(plan) then C:Hide()
                else C:Render() end
            end }
        end
    else
        lines[1] = L["No eligible loaded campaign chapter. Browse guides to load one."]
    end
    actions[#actions + 1] = C.BrowseAction(L["Browse guides"], "all")
    actions[#actions + 1] = { label = L["Back"], run = function() C:CloseEmbedded() end }
    return { Card(L["Resume campaign"], lines, actions) }
end

C.CARD_PAGES["@steprecovery"] = function()
    local cc = E.CampaignContinuity
    local step, _, guide = C:Active()
    local recovery = cc and cc:StepRecovery(step, guide)
    local rows, actions = {}, {}
    if recovery then
        rows[1] = recovery.text
        if recovery.action == "bridge" then actions[1] = Action(L["Review level-gap route"], "campaign", "bridge") end
        if recovery.action == "travel" then actions[1] = Page(L["Travel itinerary"], "@travelitinerary") end
        for _, option in ipairs(recovery.options or {}) do
            if #rows >= C.MAX_ROWS then break end
            local index = option.held and option.turnIn or (not option.held and option.pickup)
            local title = Safe(E.QuestTitle, E, option.id) or tostring(option.id)
            if index then
                rows[#rows + 1] = Row((option.held and L["Turn in: %s"] or L["Show pickup: %s"]):format(title), function()
                    local active, _, liveGuide = C:Active()
                    if not U.NotInFight() or active ~= step or liveGuide ~= guide then return end
                    local fresh = cc:StepRecovery(active, liveGuide)
                    for _, available in ipairs(fresh and fresh.options or {}) do
                        local target = available.held and available.turnIn or (not available.held and available.pickup)
                        if available.id == option.id and target == index then
                            if E:JumpToStep(index) then C:Hide() end
                            return
                        end
                    end
                end)
            else
                rows[#rows + 1] = (L["No applicable step for %s in this chapter."]):format(title)
            end
        end
    else
        rows[1] = L["No known blocker for the current step."]
    end
    actions[#actions + 1] = { label = L["Back"], run = function() C:CloseEmbedded() end }
    return { Card(L["Recover this step"], rows, actions) }
end

Pages["@travelitinerary"] = function(rows)
    local step = C:Active()
    local travel = E.Travel
    if step and not (travel and travel.HandoffLine and travel:HandoffLine(step)) then
        AddRow(rows, Str(Safe(E.GetStepNote, E, step) or step.note or Describe(step)))
    end
    local advice = travel and travel.AdviceLines and travel:AdviceLines(step)
    for _, line in ipairs(advice or {}) do AddRow(rows, line) end
end

-- The rows of an inside page: Concept A's own, or the activity center's
-- (with the bridge so its links stay here). At most C.MAX_RETAINED.
-- Rows as the cards draw them: text (at most C.MAX_TEXT long), tooltip and
-- click only; rows with no text are dropped; at most C.MAX_RETAINED. Pure.
C.MAX_TEXT = 4096
function C.NormalizeRows(rows)
    local out = {}
    if type(rows) ~= "table" then return out end
    for j = 1, math.min(#rows, C.MAX_RETAINED) do
        local r = rows[j]
        if type(r) == "table" then
            local text = Str(r.text)
            if text ~= "" then
                out[#out + 1] = { text = text:sub(1, C.MAX_TEXT),
                    tooltip = type(r.tooltip) == "string" and r.tooltip:sub(1, C.MAX_TEXT) or nil,
                    onClick = type(r.onClick) == "function" and r.onClick or nil }
            end
        end
    end
    return out
end

function C:ReadEmbedded(key)
    local rows = {}
    -- A page that fails says so and leaves Back and the other buttons working.
    local ok, err = pcall(function()
        if Pages[key] then
            Pages[key](rows)
        else
            local A = E.Adaptive
            local got = A and A.Rows and A.Rows(A, key, C.bridge)
            if type(got) == "table" then rows = got end
        end
    end)
    if not ok then
        U.Report("page " .. tostring(key), err)
        return { { text = L["This page couldn't be read. /ag bug has the details."] } }
    end
    return C.NormalizeRows(rows)
end

-- The open inside page as cards: one with the page's name and its buttons,
-- then the rows of this page, six to a card.
-- Pages made of their own cards (the guide browser, the gold goal):
-- C.CARD_PAGES[key]() -> cards.
C.CARD_PAGES = C.CARD_PAGES or {}
C.CARD_PAGES["@moretools"] = function() return C.GlassMoreCards() end

function C:EmbeddedCards()
    local key = self.embedded
    if not key then return {} end
    local own = C.CARD_PAGES[key]
    if own then
        local ok, cards = pcall(own)
        if ok and type(cards) == "table" then return cards end
        U.Report("page " .. key, cards)
        return { Card(self.embedTitle or C.EMBED_TITLES[key] or L["Activity center"], { L["This page couldn't be read. /ag bug has the details."] },
            { { label = L["Back"], run = function() C:CloseEmbedded() end } }) }
    end
    if not self.embedRows then self.embedRows = self:ReadEmbedded(key) end
    local rows = self.embedRows
    local per = C.PAGE_SIZE
    local pages = math.max(1, math.ceil(#rows / per))
    self.embedPage = math.floor(Clamp(self.embedPage or 1, 1, pages))
    local first = (self.embedPage - 1) * per + 1
    local title = self.embedTitle or C.EMBED_TITLES[key] or L["Activity center"]
    local native = C.EMBED_NATIVE[key] or function() C:Activity(key) end
    local out = {
        Card(title, { (L["Page %d of %d"]):format(self.embedPage, pages), (L["%d rows"]):format(#rows) }, {
            { label = L["Back"], run = function() C:CloseEmbedded() end },
            { label = L["Previous page"], run = function() C:PageMove(-1) end },
            { label = L["Next page"], run = function() C:PageMove(1) end },
            { label = L["Open in its own window"], run = native },
        }, pages > 1 and self.embedPage / pages or nil),
    }
    if key == "@recipeshopping" or key == "@travelitinerary" then
        table.remove(out[1].actions, 4)
    end
    if #rows == 0 then
        out[2] = Card(title, { L["This page has nothing to show yet."] })
        return out
    end
    local last = math.min(first + per - 1, #rows)
    for i = first, last, C.MAX_ROWS do
        local lines = {}
        for j = i, math.min(i + C.MAX_ROWS - 1, last) do
            local r = rows[j]
            if type(r) == "table" then
                local fn = r.onClick
                local text = Str(r.text)
                lines[#lines + 1] = { label = text, tip = type(r.tooltip) == "string" and r.tooltip or nil,
                    run = type(fn) == "function" and function() C:EmbeddedAction(fn, text) end or nil }
            end
        end
        out[#out + 1] = Card((L["Rows %d to %d"]):format(i, math.min(i + C.MAX_ROWS - 1, last)), lines)
    end
    return out
end
