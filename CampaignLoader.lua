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
    if self.ExperimentalGuideIDs and self.ExperimentalGuideIDs[id] then return self.ReferenceWorld:LoadExperimental(id) end
    if self.EndgameCatalog and self.EndgameCatalog[id] then self:LoadEndgame(); return self:GetGuide(id) ~= nil end
    self:LoadCampaignCatalog()
    local c = Catalog()
    local family = c and c.byId[id]
    if family then self:LoadCampaignFamily(family) end
    return self:GetGuide(id) ~= nil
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
    key = "deferCampaign", section = "other", default = false,
    label = "Load the campaign only when needed",
    tooltip = "Log in faster: load only the campaign routes for the guide you're on, and the rest when you pick one. /ag campaign loads them all.",
})

Engine:RegisterSlash("campaign", function(rest)
    local family = (rest or ""):lower():match("^%s*(.-)%s*$")
    local ok, err
    if family == "" or family == "all" then
        ok, err = Engine:LoadCampaign()
    else
        ok, err = Engine:LoadCampaignFamily(family)
    end
    if print then
        print("|cff66d9ffAetherGuide:|r " .. (ok and L["campaign routes loaded."]
            or (L["campaign routes couldn't load:"] .. " " .. tostring(err))))
    end
end, "load the campaign's routes now (or one family: campaign, speed, alt, hardcore, dungeon)")
