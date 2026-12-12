-- Example: suggestions for what to do next, from another add-on's own
-- knowledge (docs/API.md, "Examples"). Copy it as a start for your own.
--
-- In your add-on's TOC:   ## OptionalDeps: AetherGuide
-- Without AetherGuide this file does nothing. It is opt-in: it says it
-- records play (recordsPlay = true), so AetherGuide keeps it off until the
-- player turns it on in /ag extensions. Its suggestions are estimates that
-- name the add-on, and it never adds more than AetherGuide allows.
local ADDON_NAME = ... or "RecommendationExample"

local AG = AetherGuide and AetherGuide.API
if not (AG and AG.VERSION and AG.VERSION >= 3) then return end

local Example = { asked = 0, steps = 0 }
_G.RecommendationExample = Example

local ext, why = AG.RegisterExtension({
    name = "RecommendationExample",
    title = "Suggestion example",
    version = "1.0.0",
    description = "Suggests a break after a long session. Off until you turn it on.",
    adds = { "recommendations", "events" },
    recordsPlay = true,
    api = 3,
    requires = { services = { "recommendationProviders", "events" } },
})
Example.ext, Example.why = ext, why
if not ext then return end

-- Counts the steps you move on to this session (kept in memory only).
Example.eventOk = ext:On("STEP_CHANGED", function() Example.steps = Example.steps + 1 end)

Example.recOk, Example.recWhy = ext:AddRecommendations("break", function(ctx)
    Example.asked = Example.asked + 1
    if Example.steps < 30 then return {} end
    return {
        { id = "stretch", title = "Take a short break", why = "You've moved through 30 steps this session.",
          kind = "rest", minutes = 5, difficulty = 1, reward = 0.3, relevance = 0.4 },
    }
end)
