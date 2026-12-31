-- AetherGuide/CampaignLoader.lua
-- Loading the campaign's routes when they're needed.
--
-- The campaign can come as one add-on (AetherGuide_Campaign with every route
-- in it), or as a small catalog add-on plus one add-on per route family:
--
--   AetherGuide_Campaign            catalog only (Manifest.lua): which guides
--                                   there are and which family holds each
--   AetherGuide_Campaign_Campaign   the 12-60 campaign routes
--   AetherGuide_Campaign_Speed      speed routes
--   AetherGuide_Campaign_Alt        alt routes
--   AetherGuide_Campaign_Hardcore   Hardcore-safe routes
--   AetherGuide_Campaign_Dungeon    dungeon quest routes
--
-- Each family add-on is load-on-demand, depends on AetherGuide and
-- AetherGuide_Campaign, and says which family it is with the TOC line
-- "## X-AetherGuide-Family: <family>". The catalog sets
-- AetherGuide.CampaignCatalog; docs/2.0-CONTRIBUTING.md has its exact shape.
--
-- At login the engine loads the catalog, then every family in the catalog's
-- order, unless "Load the campaign only when needed" (deferCampaign) is on:
-- then only the family of the guide you're on loads, and the others load
-- when you pick one of their guides or a guide leads on into one. With no
-- catalog (the one-add-on campaign) loading the catalog loads every route,
-- as before. /ag campaign loads every family; /ag campaign <family> one.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
local C_AddOns = AetherGuide.AddOns or C_AddOns -- modules count as add-ons (Modules.lua)
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

Engine.CAMPAIGN_ADDON = "AetherGuide_Campaign"

local function LoadAddon(name)
    if not (C_AddOns and C_AddOns.LoadAddOn) then return false, "LoadAddOn unavailable" end
    if C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(name) then return true end
    local ok, loaded, reason = pcall(C_AddOns.LoadAddOn, name)
    if not ok then return false, tostring(loaded) end
    if not loaded then return false, tostring(reason or "not loaded") end
    return true
end

-- The catalog, if the campaign has one and it has the expected shape.
local function Catalog()
    local c = Engine.CampaignCatalog
    if type(c) ~= "table" or type(c.families) ~= "table" or type(c.byId) ~= "table"
        or type(c.addons) ~= "table" or type(c.order) ~= "table" then
        return nil
    end
    return c
end

-- Load the catalog add-on (with the one-add-on campaign: every route).
-- Returns true when there's nothing more to do or it loaded, else false, why.
function Engine:LoadCampaignCatalog()
    if Catalog() then return true end
    return LoadAddon(self.CAMPAIGN_ADDON)
end

-- Is every guide the catalog lists for this family registered?
function Engine:IsCampaignFamilyLoaded(family)
    local c = Catalog()
    local list = c and c.families[family]
    if type(list) ~= "table" then return false end
    for _, id in ipairs(list) do
        if not self:GetGuide(id) then return false end
    end
    return true
end

function Engine:LoadCampaignFamily(family)
    local ok, err = self:LoadCampaignCatalog()
    if not ok then return false, err end
    local c = Catalog()
    local name = c and c.addons[family]
    if not name then return false, L["no such route family"] end
    if self:IsCampaignFamilyLoaded(family) then return true end
    ok, err = LoadAddon(name)
    if ok and not self:IsCampaignFamilyLoaded(family) then
        return false, L["some of its guides are missing"]
    end
    return ok, err
end

-- Every family, in the catalog's order. Returns true, or false and what failed.
function Engine:LoadCampaign()
    local ok, err = self:LoadCampaignCatalog()
    if not ok then return false, err end
    local c = Catalog()
    if not c then return true end -- the one-add-on campaign: already all there
    local failed = {}
    for _, family in ipairs(c.order) do
        local loaded, why = self:LoadCampaignFamily(family)
        if not loaded then failed[#failed + 1] = tostring(family) .. ": " .. tostring(why) end
    end
    if #failed > 0 then return false, table.concat(failed, "; ") end
    return true
end

-- Make sure a guide is registered, loading its family if the catalog knows it.
function Engine:EnsureGuideLoaded(id)
    if type(id) ~= "string" then return false end
    if self:GetGuide(id) then return true end
    if self.AdaptiveCatalog and self.AdaptiveCatalog[id] then self:LoadAdaptivePack(self.AdaptiveCatalog[id].addon); return self:GetGuide(id) ~= nil end
    if self.ExperimentalGuideIDs and self.ExperimentalGuideIDs[id] then return self.ReferenceWorld:LoadExperimental(id) end
    if self.EndgameCatalog and self.EndgameCatalog[id] then self:LoadEndgame(); return self:GetGuide(id) ~= nil end
    self:LoadCampaignCatalog()
    local c = Catalog()
    local family = c and c.byId[id]
    if self.Chapters and self.Chapters:Info(id) then return self:LoadChapter(id) end
    if family then self:LoadCampaignFamily(family) end
    return self:GetGuide(id) ~= nil
end

-- Plain names for the families, for the guide menu and /ag packs.
local FAMILY_NAMES = {
    campaign = "Campaign routes", speed = "Speed routes", alt = "Alt routes",
    hardcore = "Hardcore-safe routes", dungeon = "Dungeon quest routes", group = "Group routes",
    runs = "Dungeon leveling routes", nogrind = "No-grind routes", gather = "Gathering routes",
}
function Engine:CampaignFamilyName(family)
    local known = FAMILY_NAMES[family]
    if known then return L[known] end
    local name = tostring(family or "")
    return (L["%s routes"]):format(name:sub(1, 1):upper() .. name:sub(2))
end

-- The catalog's families in order, each { family, name, loaded }, or an
-- empty list without a catalog (the one-add-on campaign has nothing to load).
function Engine:GetCampaignFamilies()
    local c = Catalog()
    local list = {}
    if not c then return list end
    for _, family in ipairs(c.order) do
        if c.addons[family] then
            list[#list + 1] = { family = family, name = self:CampaignFamilyName(family),
                loaded = self:IsCampaignFamilyLoaded(family) }
        end
    end
    return list
end

-- The guide menu's category for the campaign: the category its first loaded
-- guide uses, else the campaign pack's title.
function Engine:CampaignMenuCategory()
    local c = Catalog()
    for _, family in ipairs(c and c.order or {}) do
        for _, id in ipairs(c.families[family] or {}) do
            local g = self:GetGuide(id)
            if g and g.category then return g.category end
        end
        break -- the first family is the campaign itself
    end
    for _, p in pairs(self.GetPacks and self:GetPacks() or {}) do
        if p.families and p.title then return p.title end
    end
    return L["Complete campaign (12-60)"]
end

-- A "load this family" click (guide menu, /ag packs): load it, and say so in
-- chat when it can't. Returns true when it's loaded.
function Engine:LoadCampaignFamilyByHand(family)
    local ok, err = self:LoadCampaignFamily(family)
    if not ok and self.Recovery then
        local c = Catalog()
        self.Recovery:PackFailed(c and c.addons[family], err, self:CampaignFamilyName(family))
    elseif not ok and print then
        AetherGuide.Out("|cff66d9ffAetherGuide:|r " .. L["campaign routes couldn't load:"] .. " "
            .. self:CampaignFamilyName(family) .. ": " .. tostring(err))
    end
    return ok
end

-- An add-on that's installed and can be loaded (not missing or disabled).
local function Installed(name)
    if not (C_AddOns and C_AddOns.GetAddOnInfo) then return false end
    local ok, _, _, _, loadable, reason = pcall(C_AddOns.GetAddOnInfo, name)
    if not ok then return false end
    return loadable == true or reason == "DEMAND_LOADED"
end

-- Read one destination without enumerating other families or loading content.
function Engine:CampaignDestination(id)
    if type(id) ~= "string" or id == "" then return nil end
    local guide = self:GetGuide(id)
    if guide then return guide, "loaded" end
    local c = Catalog()
    local info = c and type(c.guides) == "table" and c.guides[id]
    local addon = c and c.addons[c.byId[id]]
    if type(info) == "table" and type(addon) == "string" and Installed(addon) then
        return info, "catalog"
    end
end

-- Guides the menu lists before their add-on loads, each marked unloaded=true:
-- the campaign's (from its catalog's guide titles) and the Endgame pack's
-- (GuideCatalog.lua), only when their add-on is installed. Picking one loads
-- it (EnsureGuideLoaded).
function Engine:GetUnloadedGuides()
    local out = {}
    local c = Catalog()
    if c and type(c.guides) == "table" then
        for id, info in pairs(c.guides) do
            local family = c.byId[id]
            local addon = family and c.addons[family]
            if addon and Installed(addon) and not self:GetGuide(id) and type(info) == "table" and type(info.title) == "string" then
                out[id] = { id = id, title = info.title, category = info.category, faction = info.faction,
                    minLevel = info.minLevel, maxLevel = info.maxLevel, addon = addon, unloaded = true,
                    description = type(info.description) == "string" and info.description or nil,
                    shortTitle = type(info.shortTitle) == "string" and info.shortTitle or nil }
            end
        end
    end
    for id, g in pairs(self.GuideCatalog or {}) do
        if not self:GetGuide(id) and g.addon and Installed(g.addon) then out[id] = g end
    end
    for id,g in pairs(self.AdaptiveCatalog or {}) do if not self:GetGuide(id) and Installed(g.addon) then out[id]=g end end
    return out
end

-- Add-ons the engine loads itself through the catalog, not with the other
-- load-on-demand packs at login (Core.lua's LoadDemandModules asks).
function Engine:IsCampaignAddon(name)
    if name == self.CAMPAIGN_ADDON then return true end
    local get = C_AddOns and C_AddOns.GetAddOnMetadata
    if not get then return false end
    local ok, family = pcall(get, name, "X-AetherGuide-Family")
    return ok and family ~= nil and family ~= ""
end

-- At login (Core.lua, before ENGINE_READY): the catalog, then every family,
-- or with deferCampaign on only the family of the guide you're on.
function Engine:LoadCampaignAtLogin()
    if AetherGuideDB and AetherGuideDB.deferCampaign == true then
        self:LoadCampaignCatalog()
        local active = AetherGuideCharDB and AetherGuideCharDB.activeGuideId
        if active then self:EnsureGuideLoaded(active) end
        return
    end
    local ok, err = self:LoadCampaign()
    if not ok and Catalog() then self:ReportError("campaign loading", err) end
end

Engine:RegisterSetting({
    key = "deferCampaign", section = "other", default = true,
    label = "Load the campaign only when needed",
    tooltip = "Log in faster: load only the campaign routes for the guide you're on. The other route families load when you pick one of their guides, or from their row in the guide menu. /ag campaign loads them all.",
})

-- Recovery.lua makes the game's reason codes readable.
local function Readable(err)
    if Engine.Recovery then return (Engine.Recovery.Readable(err)) end
    return tostring(err)
end

Engine:RegisterSlash("campaign", function(rest)
    -- 9.0 (9154, 9155): /ag campaign checkpoints, bridge (CampaignContinuity.lua).
    local CC = Engine.CampaignContinuity
    local word, after = (rest or ""):lower():match("^%s*(%S+)%s*(.-)%s*$")
    if word=="stop" or (word=="resume" and Engine.JourneyState:IsStopped()) then
        local action=word=="stop" and Engine.StopCampaign or Engine.ResumeStoppedCampaign
        local _,why=action(Engine)
        local messages={
            stopped="Campaign stopped. Use /ag campaign resume to return.",
            resumed="Campaign resumed.", inactive="No active campaign.",
            combat="Resume after combat.", missing="Restore the saved chapter before resuming.",
            review="Review the saved chapter and select a step. Your place has been kept.",
            queued="Waiting for the current step to finish."
        }
        Engine:Print(messages[why] or "Campaign unchanged.")
        return
    end
    if word == "retry" and Engine.Startup then
        local _,status=Engine.Startup:Retry()
        Engine:Print("Campaign 4 / "..tostring(status))
        return
    end
    if word == "resume" then
        local ok, id, minLevel, state = Engine:ResumeCampaign()
        if state=="loading" then Engine:Print(L["Preparing your next chapter."]);return end
        if minLevel then
            Engine:Print(L["The next chapter starts at level %d. When ready, use /ag campaign resume."]:format(minLevel))
        elseif not ok then
            Engine:Print(id and (L["Campaign stopped. Check the next guide: %s"]):format(tostring(id))
                or L["No pending campaign handoff."])
        end
        return
    end
    if CC and word and CC.CampaignWords[word] then return CC.CampaignWords[word](after) end
    local family = (rest or ""):lower():match("^%s*(.-)%s*$")
    local ok, err
    if family == "" or family == "all" then
        ok, err = Engine:LoadCampaign()
    else
        ok, err = Engine:LoadCampaignFamily(family)
    end
    if print then
        AetherGuide.Out("|cff66d9ffAetherGuide:|r " .. (ok and L["campaign routes loaded."]
            or (L["campaign routes couldn't load:"] .. " " .. (Readable(err)))))
    end
end, "load the campaign's routes now (or one family: campaign, speed, alt, hardcore, dungeon); /ag campaign checkpoints, bridge, terrain, resume")
