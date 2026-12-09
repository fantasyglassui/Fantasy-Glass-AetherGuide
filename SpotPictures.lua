-- AetherGuide/SpotPictures.lua
-- Tricky-spot pictures (roadmap #166): a small picture of a hard-to-find
-- cave mouth, door or quest object, shown next to the step that needs it.
--
-- The engine ships no pictures. Guide packs list theirs with
-- AetherGuide:RegisterRouteData({ pictures = { addon, folder, have, hints } })
-- (RouteData.lua); each picture has a key a step can match:
--   step.picture            a key the route names itself
--   object_<objectId>       a step at a game object (step.object)
--   dungeon_<name>          a dungeon's entrance (step.dungeon, lower case,
--                           spaces and marks as "_")
--   quest_<questId>_<slot>  a quest objective that is an object
-- A step with a picture gets a line under it and the picture opens beside
-- the tracker (setting "Pictures of tricky spots"). A hint without a picture
-- shows as the line alone. /ag picture opens or closes it; /ag picture key
-- prints the keys the current step would match, for whoever makes the art.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SP = {}
Engine.SpotPictures = SP

Engine:RegisterSetting({
    key = "spotPictures", section = "display", default = true,
    label = "Pictures of tricky spots",
    tooltip = "Opens a small picture beside the tracker when a step's spot is hard to find (a cave mouth, a door, a small quest object), when your guide pack has one.",
})

function SP.Slug(text)
    return (tostring(text or ""):lower():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", ""))
end

-- Every key the step could match, most specific first.
function SP.Keys(step)
    local keys = {}
    if type(step) ~= "table" then return keys end
    if type(step.picture) == "string" then keys[#keys + 1] = step.picture end
    if tonumber(step.object) then keys[#keys + 1] = "object_" .. step.object end
    if step.action == "COMPLETE" and step.objectiveType == "object" and step.questId then
        keys[#keys + 1] = ("quest_%d_%d"):format(step.questId, tonumber(step.objectiveSlot) or 1)
    end
    if type(step.dungeon) == "string" and step.dungeon ~= "" then keys[#keys + 1] = "dungeon_" .. SP.Slug(step.dungeon) end
    return keys
end

-- The picture path and hint for a step: path, hint, key (any may be nil).
function SP:For(step)
    local RD = Engine.RouteData
    if not RD then return nil end
    local hintKey
    for _, k in ipairs(SP.Keys(step)) do
        if RD.pictures[k] then return RD.pictures[k], RD.hints[k], k end
        if not hintKey and RD.hints[k] then hintKey = k end
    end
    return nil, hintKey and RD.hints[hintKey], hintKey
end

function SP:Line(step)
    local path, hint = self:For(step)
    if not path and not hint then return nil end
    local text = hint and (L["Tricky spot: "] .. hint) or L["Tricky spot."]
    if path then text = text .. " " .. L["(picture: /ag picture)"] end
    return AetherGuide:ThemeText("|cffd9b866") .. text .. "|r"
end
Engine:RegisterNoteLine("spotPictures", function(step) return SP:Line(step) end, 52)

---------------------------------------------------------------------------
-- The picture window
---------------------------------------------------------------------------
local panel
local function EnsurePanel()
    if panel or not (Engine.Panels and Engine.ApplyGlassStyle) then return panel end
    local P = Engine.Panels
    panel = P:Create({ name = "AetherGuideSpotPicture", key = "spotPicture", title = L["Tricky spot"], width = 276,
        height = 196, point = { "TOPRIGHT", UIParent, "TOPRIGHT", -320, -200 } })
    panel.art = panel:CreateTexture(nil, "ARTWORK")
    panel.art:SetPoint("TOPLEFT", 10, -30)
    panel.art:SetSize(256, 128)
    panel.hint = P:Text(panel)
    panel.hint:SetPoint("TOPLEFT", 10, -164)
    panel.hint:SetPoint("RIGHT", -10, 0)
    return panel
end

function SP:Show(step)
    local path, hint = self:For(step)
    if not path then
        if panel then panel:Hide() end
        return false
    end
    if not EnsurePanel() then return false end
    panel.art:SetTexture(path)
    panel.hint:SetText(hint or "")
    panel.shownFor = step
    panel:Show()
    return true
end

function SP:Hide() if panel then panel:Hide() end end
function SP:IsShown() return panel ~= nil and panel:IsShown() end

Engine:RegisterCallback("STEP_CHANGED", function(_, step)
    if Engine:GetSetting("spotPictures") and SP:For(step) then SP:Show(step) else SP:Hide() end
end)

local function Say(text) print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
Engine:RegisterSlash("picture", function(rest)
    local step = Engine:GetActiveStep()
    if (rest or ""):lower() == "key" then
        local keys = SP.Keys(step)
        return Say(#keys > 0 and (L["picture keys for this step: "] .. table.concat(keys, ", ")) or L["this step has no picture keys."])
    end
    if SP:IsShown() then return SP:Hide() end
    if not SP:Show(step) then Say(L["no picture for this step."]) end
end, L["Show or hide the picture of a hard-to-find spot (key: the step's picture keys)."])
