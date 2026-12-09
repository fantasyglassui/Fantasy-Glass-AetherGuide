-- AetherGuide/Keybinds.lua
-- Keys for the tracker in the game's Key Bindings window (under AddOns,
-- "AetherGuide"). The bindings themselves are in Bindings.xml, which the
-- game loads on its own; this file names them and runs them.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Keys = {}
Engine.Keys = Keys

BINDING_HEADER_AETHERGUIDE = "AetherGuide"
BINDING_NAME_AETHERGUIDE_NEXT = L["Next step"]
BINDING_NAME_AETHERGUIDE_PREV = L["Previous step"]
BINDING_NAME_AETHERGUIDE_SKIP = L["Skip this step"]
BINDING_NAME_AETHERGUIDE_TOGGLE = L["Show or hide the tracker"]
BINDING_NAME_AETHERGUIDE_FIND = L["Search every guide"]
BINDING_NAME_AETHERGUIDE_PACE = L["Show or hide your pace"]
BINDING_NAME_AETHERGUIDE_MENU = L["Pick a guide"]
-- Click bindings are named "BINDING_NAME_CLICK <button>:<mouse button>".
_G["BINDING_NAME_CLICK AetherGuideArrowItemButton:LeftButton"] = L["Use the step's quest item"]
_G["BINDING_NAME_CLICK AetherGuideTargetButton:LeftButton"] = L["Target a quest monster"]

Keys.actions = {
    next = function() Engine:NextStep() end,
    prev = function() Engine:PreviousStep() end,
    skip = function() Engine:SkipStep() end,
    toggle = function() if Engine.ToggleTracker then Engine.ToggleTracker() end end,
    find = function() if Engine.Search then Engine.Search:Open() end end,
    pace = function() Engine:SetSetting("pacePanel", not Engine:GetSetting("pacePanel")) end,
    menu = function() if Engine.OpenGuideMenu then Engine:OpenGuideMenu() end end,
}

-- Called from Bindings.xml.
function AetherGuide_Binding(action)
    local fn = Keys.actions[action]
    if not fn then return end
    local ok, err = pcall(fn)
    if not ok then Engine:ReportError("key " .. tostring(action), err) end
end

-- The key set for an action, for /ag keys.
function Keys:KeyFor(action)
    if not GetBindingKey then return nil end
    return GetBindingKey("AETHERGUIDE_" .. action:upper())
end

Engine:RegisterSlash("keys", function()
    print(AetherGuide:ThemeText("|cff66d9ffAetherGuide keys|r ") .. L["(set them in the game's Key Bindings, under AddOns):"])
    for _, a in ipairs({ "next", "prev", "skip", "toggle", "find", "pace", "menu" }) do
        local name = _G["BINDING_NAME_AETHERGUIDE_" .. a:upper()]
        print(("  %s: %s"):format(name, Keys:KeyFor(a) or AetherGuide:ThemeText(L["|cff99aabbnot set|r"])))
    end
end, "which keys are set")
