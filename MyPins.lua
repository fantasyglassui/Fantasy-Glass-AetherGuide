-- AetherGuide/MyPins.lua
-- Your own map pins and the world map click arrow (roadmap, 4.0).
--   /ag pin <note>     saves where you stand, with a note
--   /ag pins           lists your pins; /ag pins <n> points the arrow there
--   /ag pins clear     deletes them all; /ag pins off stops pointing
--   Ctrl-click the world map: the arrow points at that spot for a while.
-- While the arrow points at a pin, the step stays the same; reaching the pin
-- (within 15 yards) puts the arrow back on your step.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local MP = {}
Engine.MyPins = MP

MP.ARRIVE = 15
MP.MAX = 40

local function Say(text) print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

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
    list[#list + 1] = pin
    return pin
end

---------------------------------------------------------------------------
-- Pointing the arrow
---------------------------------------------------------------------------
MP.target = nil -- { world = {cont,x,y}, label }

function MP:PointAt(mapId, x, y, label)
    local world = ToWorld(mapId, x, y)
    if not world then return false end
    self.target = { world = world, label = label }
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
            Say(L["you're at your pin. The arrow is back on your step."])
        else
            local text = t.label and (L["Heading to your pin: %s"]):format(t.label) or L["Heading to the spot you picked on the map."]
            return { target = t.world, text = text .. " " .. L["(/ag pins off goes back to the step)"] }
        end
    end
    if getHint then return getHint(self, step) end
    return nil
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
Engine:RegisterSlash("pin", function(rest)
    local pin = MP:Add((rest or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    if not pin then return Say(L["can't tell where you are here."]) end
    Say((L["pin %d saved here. /ag pins lists them."]):format(#Pins()))
end, L["save where you stand as a pin, with a note (/ag pin <note>)"])

Engine:RegisterSlash("pins", function(rest)
    local word = (rest or ""):lower():match("^%s*(%S*)")
    local list = Pins()
    if word == "clear" then
        for i = #list, 1, -1 do list[i] = nil end
        MP:Stop()
        return Say(L["all your pins deleted."])
    elseif word == "off" then
        MP:Stop()
        return Say(L["the arrow is back on your step."])
    end
    local n = tonumber(word)
    if n then
        local p = list[n]
        if not p then return Say(L["there's no pin with that number."]) end
        if MP:PointAt(p.mapId, p.x, p.y, p.note or p.zone) then Say((L["the arrow points at pin %d."]):format(n))
        else Say(L["can't point at that pin from here."]) end
        return
    end
    if #list == 0 then return Say(L["no pins yet. /ag pin <note> saves where you stand."]) end
    Say(L["your pins (type /ag pins <number> to point the arrow there):"])
    for i, p in ipairs(list) do
        print(("  %d. %s%s (%.1f, %.1f)"):format(i, p.note and (p.note .. ", ") or "", tostring(p.zone or "?"), p.x * 100, p.y * 100))
    end
end, L["list your pins, point the arrow at one (/ag pins <number>), or clear them"])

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
