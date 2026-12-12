-- AetherGuide/ProfessionCooldowns.lua
-- Crafting cooldown tracker (roadmap, 4.0): transmutes, Mooncloth and any
-- other recipe with a cooldown, on every character. The cooldown is read
-- from the game when a character opens the profession window (and from
-- items with a cooldown the Professions pack lists, such as the Salt
-- Shaker), saved account-wide. /ag cooldowns lists them; when one is ready
-- on another character, you're told once when you log in.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local PD = Engine.ProfData
if not PD then return end
local call = PD.call

local CD = {}
Engine.ProfCooldowns = CD

Engine:RegisterSetting({
    key = "cooldownReminders", section = "professions", default = true,
    label = "Crafting cooldown reminders",
    tooltip = "When you log in, say which of your characters have a crafting cooldown ready (transmutes, Mooncloth and others).",
})

local function All()
    if not AetherGuideDB then return {} end
    AetherGuideDB.profCooldowns = AetherGuideDB.profCooldowns or {}
    return AetherGuideDB.profCooldowns
end

local function Mine()
    local P = Engine.Packs
    local key = P and P.CharacterKey and P.CharacterKey()
    if not key then return nil end
    local all = All()
    all[key] = all[key] or {}
    all[key].name = UnitName and UnitName("player") or key
    all[key].list = all[key].list or {}
    return all[key]
end

-- Save a cooldown: seconds left now -> when it's ready (wall clock).
function CD.Note(list, name, secondsLeft, now)
    if type(name) ~= "string" or type(secondsLeft) ~= "number" then return end
    if secondsLeft > 0 then
        list[name] = { readyAt = now + secondsLeft, seen = now }
    elseif list[name] then
        list[name].readyAt, list[name].seen = now, now
    end
end

function CD:ReadWindow(recipes)
    local me = Mine()
    if not me then return 0 end
    local now, n = PD.Now(), 0
    for _, r in ipairs(recipes or {}) do
        local left
        if r.index and GetTradeSkillCooldown and not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown) then
            left = call(GetTradeSkillCooldown, r.index) or 0
        elseif r.recipeID and C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown then
            left = call(C_TradeSkillUI.GetRecipeCooldown, r.recipeID)
        end
        if type(left) == "number" and (left > 0 or me.list[r.name]) then
            CD.Note(me.list, r.name, left, now)
            n = n + 1
        end
    end
    return n
end

function CD:ReadItems()
    local me = Mine()
    if not me then return end
    local get = C_Item and C_Item.GetItemCount or GetItemCount
    local cd = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    for _, id in ipairs(PD.data.cooldownItems or {}) do
        if get and (call(get, id, true) or 0) > 0 and cd and GetTime then
            local start, dur = call(cd, id)
            if type(start) == "number" and type(dur) == "number" then
                local left = start > 0 and (start + dur - GetTime()) or 0
                CD.Note(me.list, PD:ItemName(id), left, PD.Now())
            end
        end
    end
end

-- { {who, what, readyAt} }, soonest first.
function CD.Rows(all)
    local out = {}
    for _, c in pairs(all) do
        for what, v in pairs(c.list or {}) do out[#out + 1] = { who = c.name or "?", what = what, readyAt = v.readyAt or 0 } end
    end
    table.sort(out, function(a, b)
        if a.readyAt ~= b.readyAt then return a.readyAt < b.readyAt end
        return a.who .. a.what < b.who .. b.what
    end)
    return out
end

function CD.Text(row, now)
    if row.readyAt <= now then return (L["%s: %s is ready"]):format(row.who, row.what) end
    local M = Engine.ProfMarket
    local left = M and M.Ago(row.readyAt - now) or tostring(row.readyAt - now)
    return (L["%s: %s in %s"]):format(row.who, row.what, left)
end

function CD:Lines()
    local now, lines = PD.Now(), {}
    for _, r in ipairs(CD.Rows(All())) do lines[#lines + 1] = CD.Text(r, now) end
    return lines
end

Engine:RegisterSlash("cooldowns", function()
    CD:ReadItems()
    local say = function(t) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. t) end
    local lines = CD:Lines()
    if #lines == 0 then return say(L["no crafting cooldowns noted yet. Open the profession window on each character once."]) end
    say(L["crafting cooldowns on your characters:"])
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
end, L["crafting cooldowns (transmutes, Mooncloth and more) on all your characters"])

if Engine.RegisterCallback then
    Engine:RegisterCallback("PROFESSION_WINDOW_READ", function(recipes) CD:ReadWindow(recipes) end)
end

local told = false
local events = AetherGuide:EventFrame("ProfessionCooldowns")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_COOLDOWN" }) do AetherGuide.SafeRegister(events, e) end
events:SetScript("OnEvent", Engine:Guard("profcooldowns", function(_, event)
    CD:ReadItems()
    if event ~= "PLAYER_ENTERING_WORLD" or told or not Engine:GetSetting("cooldownReminders") then return end
    told = true
    local now, ready = PD.Now(), {}
    for _, r in ipairs(CD.Rows(All())) do
        if r.readyAt <= now then ready[#ready + 1] = ("%s (%s)"):format(r.what, r.who) end
    end
    if #ready > 0 then
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. (L["crafting cooldowns ready: %s."]):format(table.concat(ready, ", ")))
    end
end))
