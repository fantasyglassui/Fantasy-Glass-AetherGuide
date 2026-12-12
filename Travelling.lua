-- AetherGuide/Travelling.lua
-- On the way (roadmap, 4.0):
--   * Flight time left: on a flight, the line under the step says roughly
--     how long is left (learned from your own flights between the same two
--     points) and what the next step is when you land.
--   * Party catch-up: when someone in your group is on an earlier step of the
--     same guide, a line says how many steps behind they are, so you can wait
--     or help them catch up (uses the group step sharing in Party.lua).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local TV = {}
Engine.Travelling = TV

TV.CATCH_UP = 3 -- steps behind before it's worth a line

local function Format(s) return Engine.Pace and Engine.Pace.FormatTime(s) or tostring(math.floor((s or 0) / 60)) .. "m" end
local raw = function() return GetTime and GetTime() or os.clock() end

---------------------------------------------------------------------------
-- Flight time left
---------------------------------------------------------------------------
TV.flight = nil -- { from, started }

local function Times()
    if not AetherGuideDB then return {} end
    AetherGuideDB.flightTimes = AetherGuideDB.flightTimes or {}
    return AetherGuideDB.flightTimes
end

-- A key for a flight between two named places. Pure.
function TV.FlightKey(from, to) return tostring(from) .. ">" .. tostring(to) end

-- Seconds left, or nil when this flight hasn't been timed yet. Pure.
function TV.Left(known, elapsed)
    if not known then return nil end
    return math.max(0, known - elapsed)
end

function TV:StartFlight(from, to)
    self.flight = { from = from, to = to, started = raw() }
end

function TV:Landed()
    local f = self.flight
    self.flight = nil
    if not (f and f.from and f.to) then return end
    local took = raw() - f.started
    if took > 10 and took < 1800 then Times()[TV.FlightKey(f.from, f.to)] = math.floor(took) end
end

function TV:FlightLine(step)
    if not (UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player"))) then return nil end
    local f = self.flight
    local parts = {}
    local left = f and TV.Left(Times()[TV.FlightKey(f.from, f.to)], raw() - f.started)
    if left then parts[#parts + 1] = (L["About %s left on this flight."]):format(Format(left)) end
    if step then
        local note = Engine.GetStepNote and Engine:GetStepNote(step) or step.note
        if type(note) == "string" and note ~= "" then parts[#parts + 1] = (L["When you land: %s"]):format(note) end
    end
    if #parts == 0 then return nil end
    return AetherGuide:ThemeText("|cff7fd1ff") .. table.concat(parts, " ") .. "|r"
end

Engine:RegisterNoteLine("flightTime", function(step) return TV:FlightLine(step) end, 2)

-- The flight master's map tells us where we leave from; TakeTaxiNode where to.
if hooksecurefunc and TakeTaxiNode then
    hooksecurefunc("TakeTaxiNode", function(slot)
        local from, to
        if NumTaxiNodes and TaxiNodeGetType and TaxiNodeName then
            for i = 1, NumTaxiNodes() do
                if TaxiNodeGetType(i) == "CURRENT" then from = TaxiNodeName(i) end
            end
            to = TaxiNodeName(slot)
        end
        TV:StartFlight(from, to)
    end)
end

local events = AetherGuide:EventFrame("Travelling")
AetherGuide.SafeRegister(events, "PLAYER_CONTROL_GAINED")
events:SetScript("OnEvent", Engine:Guard("travelling", function()
    if TV.flight and not (UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player"))) then TV:Landed() end
end))

---------------------------------------------------------------------------
-- Party catch-up
---------------------------------------------------------------------------
-- Members on the same guide who are well behind: { { name, behind } ... }. Pure.
function TV.Behind(members, guideId, myIdx)
    local out = {}
    for name, m in pairs(members or {}) do
        if m.guideId == guideId and (m.idx or 0) > 0 and myIdx - m.idx >= TV.CATCH_UP then
            out[#out + 1] = { name = name, behind = myIdx - m.idx, idx = m.idx }
        end
    end
    table.sort(out, function(a, b) return a.behind > b.behind end)
    return out
end

function TV:CatchUpLine(guide, idx)
    local Party = Engine.Party
    if not (Party and Party.members and guide and idx) then return nil end
    local behind = TV.Behind(Party.members, guide.id, idx)
    if #behind == 0 then return nil end
    local b = behind[1]
    local name = (Engine.Comms and Engine.Comms.ShortName and Engine.Comms.ShortName(b.name)) or b.name
    return AetherGuide:ThemeText("|cff7fd1ff") .. (L["%s is %d steps behind (on step %d). Wait up, or help them catch up."]):format(name, b.behind, b.idx) .. "|r"
end

Engine:RegisterNoteLine("catchUp", function(_, guide, idx) return TV:CatchUpLine(guide, idx) end, 88)
