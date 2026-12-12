-- AetherGuide/MyPins.lua
-- Your own map pins and the world map click arrow (roadmap, 4.0).
--   /ag pin <note>     saves where you stand, with a note
--   /ag pins           lists your pins; /ag pins <n> points the arrow there
--   /ag pins clear     deletes them all; /ag pins off stops pointing
--   Ctrl-click the world map: the arrow points at that spot for a while.
-- While the arrow points at a pin, the step stays the same; reaching the pin
-- (within 15 yards) puts the arrow back on your step.
--
-- Personal location bookmarks (6.0 #6008) build on these pins:
--   /ag pin                saves where you stand named by the nearest
--                          landmark ("by the inn, Elwynn Forest")
--   /ag pins near          your pins, closest first, with how far each is
--   /ag pins rename <n> <text>, /ag pins delete <n>
-- A far pin gets the same travel advice as a step (a flight, a boat, your
-- Hearthstone) and the arrow follows the terrain path on the pin's map.
-- The dashboard's home lists them under Your places: click one to point
-- the arrow there.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local MP = {}
Engine.MyPins = MP

MP.ARRIVE = 15
MP.MAX = 40

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

local function Pins()
    if not AetherGuideDB then return {} end
    AetherGuideDB.myPins = AetherGuideDB.myPins or {}
    return AetherGuideDB.myPins
end

local function ToWorld(mapId, x, y)
    local T = Engine.Travel
    return T and T.ToWorld and T.ToWorld(mapId, x, y) or nil
end

-- Where you stand, as a map point: mapId, x, y (0-1), or nil.
function MP:Here()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
    local map = C_Map.GetBestMapForUnit("player")
    local p = map and C_Map.GetPlayerMapPosition(map, "player")
    if not p then return nil end
    local x, y = p.x, p.y
    if p.GetXY then x, y = p:GetXY() end
    if type(x) ~= "number" or type(y) ~= "number" then return nil end
    return map, x, y
end

function MP:Add(note)
    local map, x, y = self:Here()
    if not map then return nil end
    local list = Pins()
    if #list >= MP.MAX then table.remove(list, 1) end
    local zone = C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    local pin = { mapId = map, x = x, y = y, note = (note and note ~= "") and note or nil, zone = zone and zone.name or nil }
    local LM = Engine.Landmarks
    if LM and LM.SpotName then
        local ok, place = pcall(LM.SpotName, LM, map, x, y)
        if ok and place and place ~= pin.zone then pin.place = place end
        if LM.Forget then LM:Forget(map) end
    end
    list[#list + 1] = pin
    return pin
end

-- A pin's name: your note, or the landmark it was saved by, or its zone.
function MP.Name(p)
    return p.note or p.place or p.zone or "?"
end

-- Yards from you to a pin, or nil (another continent, or unknown).
function MP:Yards(p, me)
    me = me or (Engine.Travel and Engine.Travel:PlayerWorld())
    local w = ToWorld(p.mapId, p.x, p.y)
    if not (w and me) or w.cont ~= me.cont then return nil end
    return math.sqrt((w.x - me.x) ^ 2 + (w.y - me.y) ^ 2)
end

-- Pins with their number, closest first (those on other continents last). Pure on the input.
function MP.ByDistance(list, yards)
    local out = {}
    for i, p in ipairs(list) do out[#out + 1] = { n = i, pin = p, yards = yards(p) } end
    table.sort(out, function(a, b)
        if a.yards and b.yards then return a.yards < b.yards end
        if a.yards or b.yards then return a.yards ~= nil end
        return a.n < b.n
    end)
    return out
end

---------------------------------------------------------------------------
-- Pointing the arrow
---------------------------------------------------------------------------
MP.target = nil -- { world = {cont,x,y}, label }

-- opts.onArrive runs when you reach the spot (the trip planner moves on).
function MP:PointAt(mapId, x, y, label, opts)
    local world = ToWorld(mapId, x, y)
    if not world then return false end
    self.target = { world = world, label = label, map = mapId, x = x, y = y, onArrive = opts and opts.onArrive }
    if Engine.ResetTravelHint then Engine:ResetTravelHint() end
    return true
end

function MP:Stop() self.target = nil end

-- Arrived? Pure: target world point, player world point.
function MP.Arrived(t, me)
    if not (t and me) or t.cont ~= me.cont then return false end
    local dx, dy = t.x - me.x, t.y - me.y
    return math.sqrt(dx * dx + dy * dy) <= MP.ARRIVE
end

-- The arrow follows a travel hint's target (UI.lua); while a pin is set, the
-- hint is the pin.
local getHint = Engine.GetTravelHint
function Engine:GetTravelHint(step)
    local t = MP.target
    if t then
        local me = Engine.Travel and Engine.Travel:PlayerWorld()
        if MP.Arrived(t.world, me) then
            MP:Stop()
            if t.onArrive then
                local ok, err = pcall(t.onArrive)
                if not ok and Engine.ReportError then Engine:ReportError("pins", err) end
            else
                Say(L["you're at your pin. The arrow is back on your step."])
            end
            if MP.target then return getHint and getHint(self, step) end
        else
            local text = t.label and (L["Heading to your pin: %s"]):format(t.label) or L["Heading to the spot you picked on the map."]
            local hint = MP:WayTo(t, me)
            if hint then
                hint.text = ((hint.text and hint.text ~= "") and (hint.text .. " ") or "") .. text .. " " .. L["(/ag pins off goes back to the step)"]
                return hint
            end
            return { target = t.world, text = text .. " " .. L["(/ag pins off goes back to the step)"] }
        end
    end
    if getHint then return getHint(self, step) end
    return nil
end

-- The way to a far pin: a flight, boat or Hearthstone when quicker, or the
-- terrain path on the pin's map. nil means straight there.
MP.FAR = 600
function MP:WayTo(t, me)
    local T = Engine.Travel
    if not (T and me) then return nil end
    local far = t.world.cont ~= me.cont or math.sqrt((t.world.x - me.x) ^ 2 + (t.world.y - me.y) ^ 2) > MP.FAR
    if far and T.Plan and T.Context then
        local ok, plan = pcall(T.Plan, T, me, t.world, T:Context())
        local first = ok and plan and T:FirstHint(plan, me)
        if first then
            return { kind = first.kind, target = first.target, plan = plan, text = first.text }
        end
        if t.world.cont ~= me.cont then
            return { kind = "blocked", blocked = true, text = L["Your pin is on another continent: travel there first."] }
        end
    end
    local R, N = Engine.ReferenceWorld, Engine.TerrainNavigation
    if t.map and R and N and R.Enabled and R:Enabled() and R.PlayerPoint then
        local pm, px, py = R:PlayerPoint()
        if pm == t.map then
            local ok, hint = pcall(N.Hint, N, pm, px, py, t.x, t.y)
            if ok and hint then return hint end
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
Engine:RegisterSlash("pin", function(rest)
    local pin = MP:Add((rest or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    if not pin then return Say(L["can't tell where you are here."]) end
    if not pin.note and pin.place then
        return Say((L["pin %d saved here: %s. /ag pins lists them."]):format(#Pins(), pin.place))
    end
    Say((L["pin %d saved here. /ag pins lists them."]):format(#Pins()))
end, L["save where you stand as a pin, with a note (/ag pin <note>)"])

local function Forget(map)
    local LM = Engine.Landmarks
    if LM and LM.Forget then LM:Forget(map) end
end

local function Away(p)
    local yards = MP:Yards(p)
    if yards then return (L["%d yards"]):format(math.floor(yards + 0.5)) end
    return tostring(p.zone or "?")
end

-- Point the arrow at pin n: true when it could.
function MP:Go(n)
    local p = Pins()[n]
    if not p then return false end
    return self:PointAt(p.mapId, p.x, p.y, MP.Name(p))
end

Engine:RegisterSlash("pins", function(rest)
    rest = tostring(rest or "")
    local word = rest:lower():match("^%s*(%S*)")
    local list = Pins()
    if word == "clear" then
        for i = #list, 1, -1 do list[i] = nil end
        MP:Stop()
        Forget()
        return Say(L["all your pins deleted."])
    elseif word == "off" then
        MP:Stop()
        return Say(L["the arrow is back on your step."])
    elseif word == "delete" or word == "remove" then
        local n = tonumber(rest:match("^%s*%S+%s+(%d+)"))
        local p = n and list[n]
        if not p then return Say(L["there's no pin with that number."]) end
        table.remove(list, n)
        Forget(p.mapId)
        return Say((L["pin %d deleted: %s."]):format(n, MP.Name(p)))
    elseif word == "rename" then
        local n, text = rest:match("^%s*%S+%s+(%d+)%s+(.-)%s*$")
        local p = tonumber(n) and list[tonumber(n)]
        if not p then return Say(L["there's no pin with that number."]) end
        if not text or text == "" then return Say(L["Try: /ag pins rename 2 the cave with the chest."]) end
        p.note = text:sub(1, 80)
        Forget(p.mapId)
        return Say((L["pin %d is now: %s."]):format(tonumber(n), p.note))
    elseif word == "near" then
        if #list == 0 then return Say(L["no pins yet. /ag pin <note> saves where you stand."]) end
        Say(L["your pins, closest first:"])
        for _, r in ipairs(MP.ByDistance(list, function(p) return MP:Yards(p) end)) do
            AetherGuide.Out(("  %d. %s (%s)"):format(r.n, MP.Name(r.pin), Away(r.pin)))
        end
        return
    end
    local n = tonumber(word)
    if n then
        if not list[n] then return Say(L["there's no pin with that number."]) end
        if MP:Go(n) then Say((L["the arrow points at pin %d."]):format(n))
        else Say(L["can't point at that pin from here."]) end
        return
    end
    if #list == 0 then return Say(L["no pins yet. /ag pin <note> saves where you stand."]) end
    Say(L["your pins (type /ag pins <number> to point the arrow there):"])
    for i, p in ipairs(list) do
        local where = p.note and p.place and (p.note .. ", " .. p.place) or MP.Name(p)
        if p.zone and not where:find(p.zone, 1, true) then where = where .. ", " .. p.zone end
        AetherGuide.Out(("  %d. %s (%.1f, %.1f) - %s"):format(i, where, p.x * 100, p.y * 100, Away(p)))
    end
    AetherGuide.Out("  " .. L["/ag pins near sorts them by distance; rename <n> <text> and delete <n> change one."])
end, L["list your pins, point the arrow at one (/ag pins <number>), or clear them"])

-- Your places on the dashboard's home: a chip per pin, closest first.
MP.HOME = 6
function MP.Items()
    local out = {}
    for i, r in ipairs(MP.ByDistance(Pins(), function(p) return MP:Yards(p) end)) do
        if i > MP.HOME then break end
        local n, p = r.n, r.pin
        out[#out + 1] = {
            text = MP.Name(p),
            icon = "Interface\\Icons\\INV_Misc_Map_01",
            tip = function()
                return MP.Name(p), { tostring(p.zone or "?") .. (" (%.1f, %.1f)"):format(p.x * 100, p.y * 100), Away(p), L["Click to point the arrow here."] }
            end,
            click = function()
                if MP:Go(n) then Say((L["the arrow points at pin %d."]):format(n)) end
            end,
        }
    end
    return out
end
-- (Journey.lua adds the home section: the dashboard loads after this file.)

-- Ctrl-click on the world map.
local function HookMap()
    local map = WorldMapFrame
    local sc = map and map.ScrollContainer
    if not (sc and sc.HookScript and sc.GetNormalizedCursorPosition and map.GetMapID) or MP.hooked then return end
    MP.hooked = true
    sc:HookScript("OnMouseUp", function(self, button)
        if button ~= "LeftButton" or not (IsControlKeyDown and IsControlKeyDown()) then return end
        local x, y = self:GetNormalizedCursorPosition()
        local id = map:GetMapID()
        if id and x and y and MP:PointAt(id, x, y, nil) then
            Say(L["the arrow points at the spot you picked. /ag pins off goes back to the step."])
        end
    end)
end

local events = AetherGuide:EventFrame("MyPins")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", Engine:Guard("myPins", function() HookMap() end))
