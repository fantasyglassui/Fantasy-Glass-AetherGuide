-- AetherGuide/FileCheck.lua
-- Guide file check (roadmap 4.5 #98): a few seconds after login, AetherGuide
-- looks at its guide packs and says, once, if
--   * a pack is from an older version than AetherGuide itself (its guides
--     may miss fixes; the download link always gives the newest), or newer
--     (then AetherGuide wants updating);
--   * a part of an installed pack is missing or damaged (one of the
--     campaign's route folders, say), so some of its guides can't open;
--   * one of AetherGuide's own built-in data parts failed to load.
-- Packs you don't have aren't mentioned. /ag files runs the check again and
-- also says when all is well.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local FC = {}
Engine.FileCheck = FC
FC.DELAY = 10

local function Game() return C_AddOns or _G end

-- "4.5.2" -> 4, 5. nil for a version that isn't one ("@project-version@").
function FC.MajorMinor(v)
    local a, b = tostring(v or ""):match("^v?(%d+)%.(%d+)")
    if not a then return nil end
    return tonumber(a), tonumber(b)
end

-- -1 when pack is older than engine, 1 when newer, 0 when the same or unknown. Pure.
function FC.Compare(pack, engine)
    local pa, pb = FC.MajorMinor(pack)
    local ea, eb = FC.MajorMinor(engine)
    if not (pa and ea) then return 0 end
    if pa ~= ea then return pa < ea and -1 or 1 end
    if pb ~= eb then return pb < eb and -1 or 1 end
    return 0
end

local function Meta(name, field)
    local g = Game()
    local get = g.GetAddOnMetadata or _G.GetAddOnMetadata
    if not get then return nil end
    local ok, v = pcall(get, name, field)
    return ok and v ~= "" and v or nil
end

-- Installed AetherGuide packs (real add-ons, not built-in modules), with
-- their versions: { { name, title, version } }.
function FC:Packs()
    local g = Game()
    local out = {}
    local n = (g.GetNumAddOns and g.GetNumAddOns()) or 0
    for i = 1, n do
        local name, title = g.GetAddOnInfo(i)
        if type(name) == "string" and name:match("^AetherGuide_") then
            out[#out + 1] = { name = name, title = Meta(name, "Title") or title or name, version = Meta(name, "Version") }
        end
    end
    return out
end

-- Everything worth saying, as plain lines.
function FC:Problems()
    local lines = {}
    local mine = Engine.PRODUCT_VERSION
    local installed = {}
    for _, p in ipairs(self:Packs()) do
        installed[p.name] = true
        local c = FC.Compare(p.version, mine)
        local shown = tostring(p.title):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        if c < 0 then
            lines[#lines + 1] = (L["%s is version %s, older than AetherGuide %s. Its guides may miss fixes: download it again from your link to get the newest."]):format(shown, tostring(p.version), tostring(mine))
        elseif c > 0 then
            lines[#lines + 1] = (L["%s is version %s, newer than AetherGuide %s. Update AetherGuide so all of it works."]):format(shown, tostring(p.version), tostring(mine))
        end
    end
    -- Parts of an installed campaign.
    local cat = Engine.CampaignCatalog
    if installed.AetherGuide_Campaign and type(cat) == "table" and type(cat.addons) == "table" then
        local R = Engine.Recovery
        for family, addon in pairs(cat.addons) do
            local reason = R and R.Reason and R.Reason(addon)
            if not installed[addon] then reason = "MISSING" end
            if reason == "MISSING" or reason == "CORRUPT" then
                local name = Engine.CampaignFamilyName and Engine:CampaignFamilyName(family) or addon
                local what = R and R.Describe and R.Describe(reason) or reason
                lines[#lines + 1] = (L["%s (part of the campaign) can't open: %s. Install the campaign again from your link."]):format(tostring(name), tostring(what))
            end
        end
    end
    -- AetherGuide's own built-in data.
    if Engine.ModuleHealth then
        for _, m in ipairs(Engine:ModuleHealth() or {}) do
            if m.state == "failed" then
                lines[#lines + 1] = (L["AetherGuide's built-in data %s didn't load. Install AetherGuide again with your add-on manager."]):format(tostring(m.name))
            end
        end
    end
    table.sort(lines)
    return lines
end

local function Say(text) AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

function FC:Report(always)
    local lines = self:Problems()
    if #lines == 0 then
        if always then Say(L["guide files checked: every pack you have is complete and up to date."]) end
        return lines
    end
    Say(L["guide files checked:"])
    for _, l in ipairs(lines) do AetherGuide.Out("  " .. l) end
    return lines
end

Engine:RegisterSetting({
    key = "fileCheck", section = "other", default = true,
    label = "Check guide files at login",
    tooltip = "A few seconds after login, says if one of your guide packs is older or newer than AetherGuide, or has a missing or damaged part.",
})

Engine:RegisterSlash("files", function() FC:Report(true) end, L["check that your guide packs are complete and up to date"])

Engine:RegisterCallback("ENGINE_READY", function()
    if not Engine:GetSetting("fileCheck") then return end
    local run = Engine:Guard("file check", function() FC:Report(false) end)
    if C_Timer and C_Timer.After then C_Timer.After(FC.DELAY, run) else run() end
end)
