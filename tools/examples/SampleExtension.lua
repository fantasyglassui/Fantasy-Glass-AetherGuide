-- A sample add-on that extends AetherGuide through its public API
-- (docs/API.md). Copy it as a start for your own. It uses every Register...
-- call: facts, suggestions, a home row, a guide and an event handler, and
-- reads where the player is. tests/developer_platform_test.lua loads it
-- against AetherGuide and checks each contract.
--
-- In your add-on's TOC:   ## OptionalDeps: AetherGuide
local ADDON_NAME = ... or "SampleExtension"

local AG = AetherGuide and AetherGuide.API
if not (AG and AG.VERSION >= 2) then return end

local Sample = { steps = 0, turnedOn = true }
_G.SampleExtension = Sample

local ext = AG.RegisterExtension({
    name = "SampleExtension",
    title = "Sample extension",
    version = "1.0.0",
    author = "AetherGuide",
    description = "Shows how an add-on adds facts, suggestions, a home row and a guide.",
    adds = { "data", "recommendations", "widget", "guides", "events" },
    recordsPlay = false,
    needs = "8.0.0",
    api = 2,
})
if not ext then return end
Sample.ext = ext

-- Facts: one NPC this add-on knows about.
Sample.dataOk, Sample.dataWhy = ext:AddData("npcs", {
    kinds = { "npc" },
    trust = 0.5,
    get = function(kind, id)
        if kind == "npc" and id == 424242 then
            return { name = "Sample Fisher", map = 1429, x = 41.2, y = 66.0 }
        end
    end,
})

-- Suggestions: one idea for what to do next.
Sample.recOk, Sample.recWhy = ext:AddRecommendations("ideas", function(ctx)
    return {
        { id = "fish", title = "Fish at the lake", why = "The sample says so.", kind = "farm",
          minutes = 15, difficulty = 1, reward = 0.5, relevance = 0.5, command = "/ag fishing" },
    }
end)

-- A row on the dashboard's home.
Sample.rowOk, Sample.rowWhy = ext:AddHomeWidget({
    id = "today",
    title = "Sample today",
    order = 90,
    items = function()
        return { "Sample row", { text = "Steps seen", tip = { "Steps since login" } } }
    end,
})

-- A guide.
Sample.guideOk, Sample.guideReport = ext:AddGuide({
    id = "sample_extension_tour", title = "Sample tour", category = "Add-ons", faction = "Both",
    minLevel = 1, maxLevel = 10,
    steps = {
        { action = "TRAVEL", zoneMapId = 1429, x = 41.2, y = 66.0, note = "Walk to the lake.", stepId = "lake" },
        { action = "TRAVEL", zoneMapId = 1429, x = 42.0, y = 64.5, note = "Walk to the dock.", stepId = "dock" },
    },
})

-- Events: count the steps the player moves on to.
Sample.eventOk = ext:On("STEP_CHANGED", function(step)
    Sample.steps = Sample.steps + 1
    Sample.lastStep = step
end)

-- The player turns the extension off or on.
ext:OnToggle(function(on) Sample.turnedOn = on end)

-- Reading: what AetherGuide is and where the player is.
Sample.version = AG.GetVersion()
Sample.where = AG.GetCurrentStep()
