-- Example: a row on AetherGuide's dashboard home, and nothing else
-- (docs/API.md, "Examples"). Copy it as a start for your own add-on.
--
-- In your add-on's TOC:   ## OptionalDeps: AetherGuide
-- Without AetherGuide this file does nothing: AetherGuide is never a hard
-- dependency. It says what it needs (requires) so AetherGuide keeps it off
-- where that's missing, and it records nothing, so it is on by default; the
-- player can still turn it off in /ag extensions.
local ADDON_NAME = ... or "HomeWidgetExample"

local AG = AetherGuide and AetherGuide.API
if not (AG and AG.VERSION and AG.VERSION >= 3) then return end

local Example = { shown = 0 }
_G.HomeWidgetExample = Example

local ext, why = AG.RegisterExtension({
    name = "HomeWidgetExample",
    title = "Home row example",
    version = "1.0.0",
    description = "Shows one row on AetherGuide's home with the guide you're on.",
    adds = { "widget" },
    recordsPlay = false,
    api = 3,
    requires = { services = { "homeWidgets", "guides" }, optional = { "FantasyGlassUI" } },
})
Example.ext, Example.why = ext, why
if not ext then return end

Example.rowOk, Example.rowWhy = ext:AddHomeWidget({
    id = "now",
    title = "Example: now",
    order = 95,
    items = function()
        Example.shown = Example.shown + 1
        local g = AG.GetCurrentGuide()
        local step = AG.GetCurrentStep()
        local out = { { text = g and g.title or "No guide yet", tip = { "The guide AetherGuide is on." } } }
        if step and step.index then out[#out + 1] = { text = ("Step %d of %d"):format(step.index, step.total or 0) } end
        return out
    end,
})
