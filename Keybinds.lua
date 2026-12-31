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
BINDING_NAME_AETHERGUIDE_DASHBOARD = L["Open the dashboard to search"]
-- 5.0 #109: the two step helpers that were slash only.
BINDING_NAME_AETHERGUIDE_NOW = L["What fits in the time you have (/ag now)"]
BINDING_NAME_AETHERGUIDE_ALT = L["Arrow to the step's other spot (/ag alt)"]
-- 8.2: the next dashboard workspace (WorkspaceNav.lua), your first workflow (Workflows.lua).
BINDING_NAME_AETHERGUIDE_WORKSPACE = L["Next workspace"]
BINDING_NAME_AETHERGUIDE_FLOW = L["Run your first workflow"]
-- 10.0 (10-706): the step as one plain line, read by the game's text-to-speech (Speech.lua).
BINDING_NAME_AETHERGUIDE_SPEAK = L["Read the step aloud"]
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
    -- 4.5: the dashboard, with the cursor in its search box.
    dashboard = function() if Engine.Dashboard then Engine.Dashboard:OpenSearch() end end,
    now = function() Keys.Slash("now") end,
    alt = function() Keys.Slash("alt") end,
    workspace = function() if Engine.WorkspaceNav then Engine.WorkspaceNav:Go(1) end end,
    speak = function() if Engine.Speech then Engine.Speech:ReadNow() end end,
    flow = function()
        local WF = Engine.Workflows
        local w = WF and WF:Data().list[1]
        if w then WF:Run(w.name) end
    end,
}

-- Run an /ag word as if typed with nothing after it.
function Keys.Slash(word)
    local cmd = Engine.slashCommands and Engine.slashCommands[word]
    if not cmd then return false end
    cmd.fn("", word)
    return true
end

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

---------------------------------------------------------------------------
-- One-hand presets (roadmap 4.5 #89): every AetherGuide key on one side of
-- the keyboard, with Alt, so a hand on the mouse never has to cross over.
--   /ag keys left    Alt + keys around W A S D (mouse in your right hand)
--   /ag keys right   Alt + keys around I J K L (mouse in your left hand)
--   /ag keys clear   takes the preset's keys off again
-- A key that's already used for something else is left alone and named.
---------------------------------------------------------------------------
Keys.PRESETS = {
    left = {
        { "AETHERGUIDE_NEXT", "ALT-E" }, { "AETHERGUIDE_PREV", "ALT-Q" }, { "AETHERGUIDE_SKIP", "ALT-X" },
        { "AETHERGUIDE_TOGGLE", "ALT-C" }, { "AETHERGUIDE_FIND", "ALT-F" }, { "AETHERGUIDE_MENU", "ALT-G" },
        { "AETHERGUIDE_PACE", "ALT-V" }, { "CLICK AetherGuideArrowItemButton:LeftButton", "ALT-R" },
        { "CLICK AetherGuideTargetButton:LeftButton", "ALT-T" },
    },
    right = {
        { "AETHERGUIDE_NEXT", "ALT-O" }, { "AETHERGUIDE_PREV", "ALT-U" }, { "AETHERGUIDE_SKIP", "ALT-M" },
        { "AETHERGUIDE_TOGGLE", "ALT-K" }, { "AETHERGUIDE_FIND", "ALT-L" }, { "AETHERGUIDE_MENU", "ALT-P" },
        { "AETHERGUIDE_PACE", "ALT-I" }, { "CLICK AetherGuideArrowItemButton:LeftButton", "ALT-J" },
        { "CLICK AetherGuideTargetButton:LeftButton", "ALT-N" },
    },
}

-- Only a verified write creates ownership. The earlier format could also
-- contain a player's own keys, so treat an unmarked entry as personal.
local function editable()
    return AetherGuideDB and SetBinding and GetBindingAction and not Engine.saveBlocked
        and not (InCombatLockdown and InCombatLockdown())
end
local function scope()
    if not GetCurrentBindingSet then return end
    local ok,id=pcall(GetCurrentBindingSet)
    if ok and id==1 then return "account" end
    if ok and id==2 and Engine.Packs then
        local name=Engine.Packs.CharacterKey()
        return name and "character/"..name
    end
end
local function current(key)
    local ok,v=pcall(GetBindingAction,key)
    if ok and type(v)=="string" then return v end
end
local function change(key,command)
    local ok,result
    if command then ok,result=pcall(SetBinding,key,command) else ok,result=pcall(SetBinding,key) end
    return ok and result~=false and current(key)==(command or "")
end
local function save()
    if SaveBindings and GetCurrentBindingSet then pcall(SaveBindings,GetCurrentBindingSet()) end
end
function Keys:Preview(name)
    local preset=self.PRESETS[name]
    if not preset or not GetBindingAction then return end
    local list={}
    for _,p in ipairs(preset) do
        local command,key=p[1],p[2]
        local before=current(key)
        list[#list+1]={key=key,command=command,before=before,
            state=before=="" and "free" or before==command and "personal" or "busy"}
    end
    return list,scope()
end
local function known(k)
    if type(k)~="table" or k.version~=2 then return false end
    for _,preset in pairs(Keys.PRESETS) do
        for _,p in ipairs(preset) do
            if p[1]==k.command and p[2]==k.key then return true end
        end
    end
end
function Keys:ClearPreset(defer)
    local owner=scope()
    if not editable() or not owner then return 0 end
    local old=AetherGuideDB.keyPreset
    if type(old)~="table" then return 0 end
    local keep,n={},0
    for _,k in ipairs(old) do
        if known(k) then
            local now=current(k.key)
            if k.owner~=owner or not now then keep[#keep+1]=k
            elseif now==k.command then
                if change(k.key) then n=n+1 else keep[#keep+1]=k end
            end
        elseif type(k)=="table" then
            -- Unversioned bindings have no proof of ownership. Retain the
            -- record for migration review without changing the player's key.
            keep[#keep+1]=k
        end
    end
    AetherGuideDB.keyPreset=#keep>0 and keep or nil
    if n>0 and not defer then save() end
    return n
end
function Keys:ApplyPreset(name,preview,expected)
    if not editable() then return end
    local rows,owner=self:Preview(name)
    if not rows or not owner then return end
    if preview then
        if expected~=owner then return end
        for i,r in ipairs(rows) do
            local x=preview[i]
            if not x or x.key~=r.key or x.before~=r.before then return end
        end
    end
    local n=self:ClearPreset(true)
    local owned=AetherGuideDB.keyPreset or {}
    local set,busy={},{}
    for _,r in ipairs(rows) do
        local key,command=r.key,r.command
        local before=current(key)
        if before=="" and change(key,command) then
            local k={key=key,command=command,version=2,owner=owner}
            set[#set+1]=k
            owned[#owned+1]=k
        elseif before~=command then
            busy[#busy+1]={key=key,used=(before and before~="" and before) or "?"}
        end
    end
    AetherGuideDB.keyPreset=#owned>0 and owned or nil
    if n>0 or #set>0 then save() end
    return set,busy
end

local function KeySay(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

function Keys:Preset(word)
    if InCombatLockdown and InCombatLockdown() then KeySay(L["not in combat. Try again after the fight."]); return end
    if word == "clear" then
        KeySay((L["%d one-hand keys taken off."]):format(self:ClearPreset()))
        return
    end
    local set, busy = self:ApplyPreset(word)
    if not set then return end
    KeySay((L["%d keys set on one side of the keyboard (with Alt). /ag keys shows them, /ag keys clear takes them off."]):format(#set))
    for _, b in ipairs(busy) do
        AetherGuide.Out("  " .. (L["%s is already used for %s, so it was left alone."]):format(b.key, _G["BINDING_NAME_" .. b.used] or b.used))
    end
end

Engine:RegisterSlash("keys", function(rest)
    local word = (rest or ""):lower():match("^%s*(%S+)")
    if word == "left" or word == "right" or word == "clear" then return Keys:Preset(word) end
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide keys|r ") .. L["(set them in the game's Key Bindings, under AddOns):"])
    for _, a in ipairs({ "next", "prev", "skip", "toggle", "find", "pace", "menu", "dashboard", "now", "alt", "workspace", "flow", "speak" }) do
        local name = _G["BINDING_NAME_AETHERGUIDE_" .. a:upper()]
        AetherGuide.Out(("  %s: %s"):format(name, Keys:KeyFor(a) or AetherGuide:ThemeText(L["|cff99aabbnot set|r"])))
    end
    for _,button in ipairs({"AetherGuideTargetButton","AetherGuideArrowItemButton"}) do
        local id="CLICK "..button..":LeftButton"
        local key=GetBindingKey and GetBindingKey(id)
        AetherGuide.Out(("  %s: %s"):format(_G["BINDING_NAME_"..id] or id,key or L["|cff99aabbnot set|r"]))
    end
    AetherGuide.Out("  " .. L["One hand: /ag keys left puts them all around W A S D with Alt, /ag keys right around I J K L."])
    -- 9261: the dashboard without the mouse.
    AetherGuide.Out("  " .. L["In the dashboard: Tab and Shift-Tab move between its controls, Enter or Space uses one, Escape closes it."])
end, L["which keys are set; left or right puts them all on one side of the keyboard"])
