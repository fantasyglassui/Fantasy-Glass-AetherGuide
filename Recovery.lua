-- AetherGuide/Recovery.lua
-- Missing data recovery and clearer errors (roadmap 4.0):
--   * When a guide or route pack can't load, AetherGuide says which one, why
--     in plain words (turned off, not installed, out of date...) and what to
--     do. When it can fix it (a pack that's turned off), /ag fix turns it on
--     and reloads.
--   * At login, a guide you were on that can't load any more is explained
--     the same way instead of quietly vanishing.
--   * The game's own reason codes become sentences everywhere a load fails
--     (the guide menu, /ag campaign, the activity center).
-- These messages always show, even with quiet chat on.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local R = {}
Engine.Recovery = R
R.pending = nil -- { addon = name } that /ag fix would turn on

-- The game's reasons (GetAddOnInfo / LoadAddOn) as what happened and what
-- to do. fix = true when /ag fix can do it.
R.REASONS = {
    DISABLED = { what = "it's turned off in your AddOns list", todo = "Type /ag fix to turn it on and reload.", fix = true },
    DEP_DISABLED = { what = "an add-on it needs is turned off", todo = "Type /ag fix to turn it on and reload.", fix = true },
    MISSING = { what = "it isn't installed", todo = "Install it again with your add-on manager, then reload." },
    DEP_MISSING = { what = "an add-on it needs isn't installed", todo = "Install AetherGuide and its packs again with your add-on manager." },
    INTERFACE_VERSION = { what = "it's out of date for this game version", todo = "Update it, or tick \"Load out of date AddOns\" in the AddOns list." },
    INCOMPATIBLE = { what = "it's made for another game version", todo = "Update it with your add-on manager." },
    CORRUPT = { what = "its files are damaged", todo = "Delete its folder and install it again." },
    BANNED = { what = "the game blocks it", todo = "Update it with your add-on manager." },
    SECURE = { what = "the game won't load it right now", todo = "Try again outside combat." },
    NOT_DEMAND_LOADED = { what = "it can only load when you log in", todo = "Type /reload." },
}

local function Addons() return Engine.AddOns or C_AddOns end

-- What happened and what to do, for a reason code or any other text. Pure.
function R.Describe(reason)
    local key = type(reason) == "string" and reason:upper() or ""
    local r = R.REASONS[key]
    if r then return L[r.what], L[r.todo], r.fix == true end
    if reason == nil or reason == "" then
        return L["it didn't load"], L["Type /reload. If it keeps happening, /ag bug makes a report to send us."], false
    end
    return tostring(reason), L["Type /reload. If it keeps happening, /ag bug makes a report to send us."], false
end

-- Text with the game's codes in it ("speed: DISABLED") made readable, plus
-- what to do for the first code found. Pure apart from translations.
function R.Readable(text)
    text = tostring(text or "")
    local firstTodo, fixable
    text = text:gsub("%u[%u_]+%u", function(code)
        local r = R.REASONS[code]
        if not r then return nil end
        if not firstTodo then firstTodo, fixable = L[r.todo], r.fix end
        return L[r.what]
    end)
    if firstTodo then text = text .. ". " .. firstTodo end
    return text, fixable
end

-- The add-on that holds a guide, from the catalogs, or nil.
function R.AddonFor(id)
    local c = Engine.CampaignCatalog
    if type(c) == "table" and type(c.byId) == "table" and type(c.addons) == "table" then
        local family = c.byId[id]
        if family and c.addons[family] then return c.addons[family] end
    end
    local a = Engine.AdaptiveCatalog and Engine.AdaptiveCatalog[id]
    if type(a) == "table" and a.addon then return a.addon end
    local g = Engine.GuideCatalog and Engine.GuideCatalog[id]
    if type(g) == "table" and g.addon then return g.addon end
    return nil
end

-- Why an add-on can't load now: a reason code, or nil when it looks fine.
function R.Reason(addon)
    local api = Addons()
    if not (addon and api and api.GetAddOnInfo) then return nil end
    local ok, name, _, _, loadable, reason = pcall(api.GetAddOnInfo, addon)
    if not ok then return nil end
    if not name then return "MISSING" end
    if loadable or reason == "DEMAND_LOADED" then return nil end
    return reason
end

local function Title(id)
    local g = Engine:GetGuide(id)
    if g and g.title then return g.title end
    local c = Engine.CampaignCatalog
    local info = type(c) == "table" and type(c.guides) == "table" and c.guides[id]
    if type(info) == "table" and info.title then return info.title end
    for _, cat in ipairs({ Engine.AdaptiveCatalog, Engine.GuideCatalog }) do
        local e = type(cat) == "table" and cat[id]
        if type(e) == "table" and e.title then return e.title end
    end
    return tostring(id)
end

local function Say(text)
    local msg = AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text
    if Engine.QuietChat then Engine.QuietChat:Say(msg) else AetherGuide.Out(msg) end
end
R.Say = Say

-- The sentence for a load that failed. Pure apart from translations.
function R.Message(name, reason)
    local what, todo = R.Describe(reason)
    return (L["%s couldn't load: %s. %s"]):format(tostring(name), what, todo)
end

-- Say why a pack (add-on) couldn't load; remember it for /ag fix when fixable.
function R:PackFailed(addon, reason, shownName)
    reason = reason or self.Reason(addon)
    local _, _, fix = R.Describe(reason)
    self.pending = fix and addon and { addon = addon } or self.pending
    Say(R.Message(shownName or addon or L["A route pack"], reason))
    return reason
end

-- Say why a guide couldn't load, with the fix. Returns the reason code.
function R:GuideFailed(id)
    local addon = self.AddonFor(id)
    local reason = addon and self.Reason(addon)
    if not reason and Engine.ModuleHealth then
        for _, m in ipairs(Engine:ModuleHealth() or {}) do
            if m.state == "failed" and m.name == addon then reason = m.error end
        end
    end
    if not addon then reason = reason or L["its route pack isn't installed"] end
    local _, _, fix = R.Describe(reason)
    if fix then self.pending = { addon = addon } end
    Say(R.Message(Title(id), reason))
    return reason
end

-- /ag fix: turn the pending add-on (and AetherGuide's packs it needs) on, then reload.
function R:Fix()
    local p = self.pending
    local api = C_AddOns and C_AddOns.EnableAddOn and C_AddOns
        or (EnableAddOn and { EnableAddOn = EnableAddOn, GetAddOnDependencies = GetAddOnDependencies })
    if not p then Say(L["nothing to fix right now."]); return false end
    if not (api and api.EnableAddOn) then Say(L["this game client can't turn add-ons on from here. Turn it on in the AddOns list."]); return false end
    local list = { p.addon }
    if api.GetAddOnDependencies then
        local ok, deps = pcall(function() return { api.GetAddOnDependencies(p.addon) } end)
        if ok then for _, d in ipairs(deps) do if type(d) == "string" and d:match("^AetherGuide") then list[#list + 1] = d end end end
    end
    for _, name in ipairs(list) do pcall(api.EnableAddOn, name) end
    self.pending = nil
    Say((L["turned %s on. Reloading..."]):format(table.concat(list, ", ")))
    if ReloadUI then ReloadUI() end
    return true
end

Engine:RegisterSlash("fix", function() R:Fix() end, L["turn on a route pack AetherGuide couldn't load, and reload"])

-- At login: the guide you were on should still be there.
Engine:RegisterCallback("ENGINE_READY", function()
    if Engine.Startup and (Engine.Startup.waiting or Engine.reviewGuide) then return end
    local id = AetherGuideCharDB and AetherGuideCharDB.activeGuideId
    if type(id) ~= "string" or Engine:GetGuide(id) then return end
    if Engine.EnsureGuideLoaded and Engine:EnsureGuideLoaded(id) then return end
    R:GuideFailed(id)
end)

---------------------------------------------------------------------------
-- Clearer errors: the part that failed, in plain words, for ReportError's
-- one chat line (Registry.lua). nil when we can't say it plainly.
---------------------------------------------------------------------------
R.PLACES = {
    ENGINE_READY = "starting up", STEP_CHANGED = "moving to the next step", GUIDE_COMPLETED = "finishing a guide",
    GUIDE_REGISTERED = "the guide list", GUIDE_UNREGISTERED = "the guide list", GUIDES_CHANGED = "the guide list",
    SETTING_CHANGED = "a setting", SETTING_REGISTERED = "the settings window", GLASS_THEME_APPLIED = "the tracker's look",
    ["campaign loading"] = "loading the campaign routes",
}
function Engine.ErrorPlace(where)
    if type(where) ~= "string" then return nil end
    local place = R.PLACES[where]
    if place then return L[place] end
    local key = where:match("^setting (.+)$")
    if key then
        for _, def in ipairs(Engine.settingDefs or {}) do
            if def.key == key then return (L["the \"%s\" setting"]):format(L[def.label]) end
        end
        return L["a setting"]
    end
    if where:match("^note ") then return L["a line under the step"] end
    -- Guard names are already plain words ("cut scenes", "easier to see").
    if where:match("^[a-z][a-z ]+$") then return where end
    return nil
end
