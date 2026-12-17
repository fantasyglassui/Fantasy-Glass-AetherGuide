-- A scene for the offline preview (AG_SCENE=tools/ui_preview/timeplan_scene.lua):
-- the time plan on Today and Guides. Stands in for what a player's own
-- play leaves: a pace log of 60 timed steps, the flight paths of
-- Stormwind and Lakeshire known, standing in Goldshire with the
-- hearthstone set at Northshire Abbey. Everything else is the real guide.
local P = AG_PREVIEW
local E = P.E
AetherGuideDB.paceLog = {
    starter_alliance_elwynn_1_12 = {
        ["1429"] = { seconds = 3600, steps = 36, cat = { objective = 2880, travel = 720 }, kinds = { objective = 24, travel = 12 } },
    },
    other = { ["1436"] = { seconds = 2400, steps = 24, cat = { objective = 1920, travel = 480 }, kinds = { objective = 16, travel = 8 } } },
}
GetBindLocation = function() return "Northshire Abbey" end
GetSubZoneText = function() return "Goldshire" end
E.Settlements.Current = function()
    return { key = "1429:2", map = 1429, x = 43.77, y = 65.8, name = "Goldshire", side = "Alliance",
        services = { { kind = "inn", name = "Innkeeper Farley" } } }, 20, true
end
if E.TimePlan then E.TimePlan:Forget() end
