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

-- A shim may implement only part of C_AddOns. Resolve each operation
-- independently and try its legacy counterpart if the first call fails.
local function api(key,...)
    local modern=type(C_AddOns)=="table" and C_AddOns[key]
    local legacy=_G[key]
    if type(modern)=="function" then
        local ok,a,b=pcall(modern,...)
        if ok and a~=nil then return a,b end
    end
    if legacy~=modern and type(legacy)=="function" then
        local ok,a,b=pcall(legacy,...)
        if ok then return a,b end
    end
end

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
    local v=api("GetAddOnMetadata",name,field)
    if type(v)=="string" and v~="" then return v end
end

-- The builder supplies these from the two TOCs. Pack data revisions remain
-- independent. Never load a deferred module just to read its registration.
FC.build="@project-version@"
FC.bundled={
    "AetherGuide_Starter", "AetherGuide_Experimental", "AetherGuide_Guidance", "AetherGuide_NPC", "AetherGuide_QuestFacts", "AetherGuide_QuestNames", "AetherGuide_Rewards", "AetherGuide_Risk", "AetherGuide_Services", "AetherGuide_Terrain01", "AetherGuide_Terrain02", "AetherGuide_Terrain03", "AetherGuide_Terrain04", "AetherGuide_Terrain05", "AetherGuide_Terrain06", "AetherGuide_Terrain07", "AetherGuide_Terrain08", "AetherGuide_TerrainEvidence", "AetherGuide_Transport", "AetherGuide_VendorItems", "AetherGuide_Campaign", "AetherGuide_Campaign_Alt", "AetherGuide_Campaign_Campaign", "AetherGuide_Campaign_Dungeon", "AetherGuide_Campaign_Duo", "AetherGuide_Campaign_Gather", "AetherGuide_Campaign_Group", "AetherGuide_Campaign_Hardcore", "AetherGuide_Campaign_Hardcoreduo", "AetherGuide_Campaign_Healer", "AetherGuide_Campaign_Nogrind", "AetherGuide_Campaign_Pvp", "AetherGuide_Campaign_Quiet", "AetherGuide_Campaign_Runs", "AetherGuide_Campaign_Speed", "AetherGuide_Battlegrounds", "AetherGuide_DungeonsAndClasses", "AetherGuide_Endgame", "AetherGuide_Explorer", "AetherGuide_ForeverExtras", "AetherGuide_Gold", "AetherGuide_MountsPets", "AetherGuide_Professions", "AetherGuide_Treasure", "AetherGuide_WorldEvents"
}
function FC:BundleIssue()
    if self.build:sub(1,1)=="@" then return nil end
    local core=Meta("AetherGuide","Version")
    local content=Meta("AetherGuide_Content","Version")
    if core~=self.build or content~=self.build then
        return ("AetherGuide %s / AetherGuide_Content %s. Use both folders from %s."):format(
            tostring(core or "missing"),tostring(content or "missing"),self.build)
    end
    if not Engine.contentCoreCompatible or Engine.contentBuild~=self.build then
        return "AetherGuide_Content did not load the matching build. Check both add-ons are enabled and restart the game."
    end
    for _,name in ipairs(self.bundled) do
        local m=Engine.modules and Engine.modules[name]
        if type(m)~="table" or type(m.meta)~="table" or m.meta["X-AetherGuide-Build"]~=self.build or m.state=="failed" then
            return name.." is missing, failed or from another build. Check both folders from "..self.build.."."
        end
    end
end

-- Installed AetherGuide packs (real add-ons, not built-in modules), with
-- their versions: { { name, title, version } }.
function FC:Packs()
    local out, seen, incomplete = {}, {}, false
    local n = api("GetNumAddOns")
    if type(n)~="number" or n<0 or n%1~=0 or n>10000 then return out,true end
    for i = 1, n do
        local name, title = api("GetAddOnInfo",i)
        if type(name)=="table" then name,title=name.name,name.title end
        if type(name)~="string" or name=="" then
            incomplete=true
        elseif not seen[name] and name:match("^AetherGuide_") then
            seen[name]=true
            out[#out+1]={name=name,title=Meta(name,"Title") or (type(title)=="string" and title) or name,
                version=Meta(name,"Version")}
        end
    end
    return out,incomplete
end

-- Everything worth saying, as plain lines.
function FC:Problems()
    local lines = {}
    local issue=self:BundleIssue()
    if issue then lines[#lines+1]=issue end
    local mine = Engine.PRODUCT_VERSION
    local installed = {}
    local packs,incomplete=self:Packs()
    if incomplete and #self.bundled>0 and not issue then
        lines[#lines+1]="Both AetherGuide folders match. The client could not list every optional add-on."
    end
    for _, p in ipairs(packs) do
        installed[p.name] = true
        local c = FC.Compare(p.version, mine)
        local shown = tostring(p.title):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        if issue and p.name=="AetherGuide_Content" then
            -- The exact pair diagnostic above already identifies both builds.
        elseif c < 0 then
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
        if always then
            Say(L["guide files checked: every pack you have is complete and up to date."])
            if #self.bundled>0 then Say(L["AetherGuide + AetherGuide_Content  /  %s  /  %d bundled modules"]:format(self.build,#self.bundled)) end
        end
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
