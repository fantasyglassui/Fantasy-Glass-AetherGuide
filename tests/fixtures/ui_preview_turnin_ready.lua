-- AG_PREVIEW_SETUP scene for tests/ui_preview_test.lua: the player at the
-- preview's step (Turn in Goldtooth, quest 87) has the quest in the log,
-- ready to hand in, as a player on that step does. v11 reads the player's
-- own quest log before it shows a route (CampaignIntelligence.lua), so
-- without this the arrow says "Route blocked" instead of a distance.
local E, C, UI = ...
local isOn, ready, complete = C_QuestLog.IsOnQuest, C_QuestLog.ReadyForTurnIn, C_QuestLog.IsComplete
C_QuestLog.IsOnQuest = function(q) if q == 87 then return true end return isOn(q) end
C_QuestLog.ReadyForTurnIn = function(q) if q == 87 then return true end return ready(q) end
C_QuestLog.IsComplete = function(q) if q == 87 then return true end return complete(q) end
E:FireEvent("STEP_CHANGED")
