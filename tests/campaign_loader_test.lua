-- Loading the campaign's route families on demand (CampaignLoader.lua): the
-- campaign's catalog add-on (AetherGuide_Campaign, Manifest.lua) lists the
-- guides of each family add-on (AetherGuide_Campaign_<Family>), and the engine
-- loads a family when one of its guides is needed. Without a catalog (the
-- single-folder campaign) everything loads as before.
-- Run from the repo root: lua5.1 tests/campaign_loader_test.lua

---------------------------------------------------------------------------
-- Stand-in add-on list (C_AddOns) with a catalog and two families
---------------------------------------------------------------------------
local addons, order, loadCalls = {}, {}, {}
local function addon(def)
    def.loaded = false
    addons[def.name] = def
    order[#order + 1] = def.name
end
local function guide(id, category, nextId)
    return { id = id, title = id, category = category, faction = "Both", nextGuideId = nextId,
        steps = { { action = "TRAVEL", zoneMapId = 1429, x = 5, y = 5 }, { action = "TRAVEL", zoneMapId = 1429, x = 6, y = 6 } } }
end
local legacy = false -- the single-folder campaign: every route, no catalog
addon({ name = "AetherGuide_Campaign", lod = true, meta = { ["X-Part-Of"] = "AetherGuide", Version = "2.0.0" },
    load = function()
        local E = AetherGuide
        if legacy then
            E:RegisterGuide(guide("campaign_one", "Complete Campaign (12-60)", "campaign_two"))
            E:RegisterGuide(guide("campaign_two", "Complete Campaign (12-60)"))
            E:RegisterGuide(guide("speed_one", "Speed route (12-60)"))
            return
        end
        -- The same shape as the campaign's Manifest.lua (see docs/2.0-CONTRIBUTING.md).
        local families = { campaign = { "campaign_one", "campaign_two" }, speed = { "speed_one" } }
        local ids, byId, names = {}, {}, {}
        for family, list in pairs(families) do
            names[family] = "AetherGuide_Campaign_" .. family:sub(1, 1):upper() .. family:sub(2)
            for _, id in ipairs(list) do ids[#ids + 1] = id; byId[id] = family end
        end
        table.sort(ids)
        E.CampaignCatalog = { families = families, byId = byId, addons = names, order = { "campaign", "speed" } }
        E:RegisterPack({ id = "campaign", addon = "AetherGuide_Campaign", title = "Complete Campaign (12-60)",
            kind = "campaign", version = "2.0.0", guides = ids, families = families })
    end })
addon({ name = "AetherGuide_Campaign_Campaign", lod = true, deps = { "AetherGuide_Campaign" },
    meta = { ["X-Part-Of"] = "AetherGuide", ["X-AetherGuide-Family"] = "campaign" },
    load = function()
        AetherGuide:RegisterGuide(guide("campaign_one", "Complete Campaign (12-60)", "campaign_two"))
        AetherGuide:RegisterGuide(guide("campaign_two", "Complete Campaign (12-60)", "speed_one"))
    end })
addon({ name = "AetherGuide_Campaign_Speed", lod = true, deps = { "AetherGuide_Campaign" },
    meta = { ["X-Part-Of"] = "AetherGuide", ["X-AetherGuide-Family"] = "speed" },
    load = function() AetherGuide:RegisterGuide(guide("speed_one", "Speed route (12-60)")) end })
addon({ name = "AetherGuide_Professions", lod = true, meta = { ["X-Part-Of"] = "AetherGuide" },
    load = function() AetherGuide:RegisterGuide(guide("endgame_one", "Endgame")) end })

-- The single-folder campaign has no family add-ons installed.
local function installed(name)
    local a = addons[name]
    return a and not (legacy and a.meta["X-AetherGuide-Family"]) and a or nil
end
local function visible()
    local list = {}
    for _, name in ipairs(order) do if installed(name) then list[#list + 1] = name end end
    return list
end
local function LoadAddOn(name)
    local a = installed(name)
    if not a then return false, "MISSING" end
    if a.loaded then return true end
    for _, d in ipairs(a.deps or {}) do LoadAddOn(d) end
    a.loaded = true
    loadCalls[#loadCalls + 1] = name
    a.load()
    return true
end
C_AddOns = {
    GetNumAddOns = function() return #visible() end,
    GetAddOnInfo = function(i)
        local a = addons[type(i) == "string" and i or visible()[i]]
        if not a then return nil end
        return a.name, a.name, "", not a.lod or a.loaded, (a.lod and not a.loaded) and "DEMAND_LOADED" or nil
    end,
    GetAddOnMetadata = function(name, field) return addons[name] and addons[name].meta[field] end,
    IsAddOnLoadOnDemand = function(name) return addons[name] and addons[name].lod end,
    IsAddOnLoaded = function(name) return addons[name] and addons[name].loaded or false end,
    LoadAddOn = LoadAddOn,
}

-- Before login: closest task first off, nothing saved.
AetherGuideDB = { smartOrder = false }
AetherGuideCharDB = { activeGuideId = "speed_one", stepIndex = 1, guideProgress = {} }

local loadHarness = dofile("tests/harness.lua")
local H = loadHarness({ "CampaignLoader.lua", "Packs.lua" })
local test, eq, Engine, fire = H.test, H.eq, H.Engine, H.fire
print("AetherGuide campaign loader tests")

-- Log in again from scratch: nothing loaded, no guides, no catalog.
local function relog(opts)
    for _, name in ipairs(order) do addons[name].loaded = false end
    for id in pairs(Engine:GetAllGuides()) do Engine:UnregisterGuide(id) end
    Engine.CampaignCatalog = nil
    for k in pairs(loadCalls) do loadCalls[k] = nil end
    legacy = opts.legacy or false
    AetherGuideDB.deferCampaign = opts.defer or nil
    AetherGuideCharDB.activeGuideId = opts.active
    AetherGuideCharDB.stepIndex = 1
    fire("PLAYER_LOGIN")
end
local function loaded() return table.concat(loadCalls, ",") end

test("logging in loads the other packs, then the catalog, then every family in order", function()
    relog({ active = "speed_one" })
    eq(loaded(), "AetherGuide_Professions,AetherGuide_Campaign,AetherGuide_Campaign_Campaign,AetherGuide_Campaign_Speed", "loaded")
    assert(Engine:GetGuide("campaign_two") and Engine:GetGuide("speed_one"), "guides")
    eq((Engine:GetActiveGuide() or {}).id, "speed_one", "still on your guide")
end)

test("with 'load the campaign only when needed' on, only your guide's family loads", function()
    relog({ active = "speed_one", defer = true })
    eq(loaded(), "AetherGuide_Professions,AetherGuide_Campaign,AetherGuide_Campaign_Speed", "loaded")
    eq((Engine:GetActiveGuide() or {}).id, "speed_one", "still on your guide")
    eq(Engine:GetGuide("campaign_one"), nil, "other family not loaded")
end)

test("picking a guide whose family isn't loaded loads it first", function()
    relog({ defer = true })
    eq(Engine:GetGuide("campaign_one"), nil, "not loaded yet")
    assert(Engine:SelectGuide("campaign_one"), "selected")
    eq((Engine:GetActiveGuide() or {}).id, "campaign_one", "active")
    assert(Engine:IsCampaignFamilyLoaded("campaign"), "family loaded")
    assert(not Engine:IsCampaignFamilyLoaded("speed"), "speed still not loaded")
end)

test("finishing a guide loads the family of the next one", function()
    relog({ defer = true })
    Engine:SelectGuide("campaign_two", 2)            -- leads on into the speed family
    eq(Engine:GetGuide("speed_one"), nil, "not loaded yet")
    Engine:NextStep()
    eq((Engine:GetActiveGuide() or {}).id, "speed_one", "moved on to the next guide")
end)

test("/ag campaign loads every family; /ag campaign speed just that one", function()
    relog({ defer = true })
    Engine.slashCommands.campaign.fn("speed")
    eq(loaded(), "AetherGuide_Professions,AetherGuide_Campaign,AetherGuide_Campaign_Speed", "speed only")
    Engine.slashCommands.campaign.fn("")
    assert(Engine:IsCampaignFamilyLoaded("campaign") and Engine:IsCampaignFamilyLoaded("speed"), "all")
    local ok, err = Engine:LoadCampaignFamily("nonsense")
    eq(ok, false, "unknown family"); assert(err, "says why")
end)

test("a family add-on that doesn't register its guides is reported", function()
    relog({ defer = true })
    local real = addons.AetherGuide_Campaign_Speed.load
    addons.AetherGuide_Campaign_Speed.load = function() end
    local ok, err = Engine:LoadCampaignFamily("speed")
    addons.AetherGuide_Campaign_Speed.load = real
    eq(ok, false, "not loaded"); assert(err, "says why")
end)

test("a guide no family lists can't be loaded", function()
    relog({ defer = true })
    eq(Engine:EnsureGuideLoaded("no_such_guide"), false, "unknown")
    eq(Engine:EnsureGuideLoaded(nil), false, "nil")
end)

test("the menu lists a guide before its family loads, from the catalog's titles", function()
    relog({ defer = true })
    local c = Engine.CampaignCatalog
    c.guides = { campaign_one = { title = "Campaign one", category = "Complete Campaign (12-60)", faction = "Both", minLevel = 12, maxLevel = 20 },
                 speed_one = { title = "Speed one", category = "Speed route (12-60)", minLevel = 12, maxLevel = 20 },
                 no_family = { title = "Not in any family" } }
    local list = Engine:GetUnloadedGuides()
    assert(list.campaign_one and list.campaign_one.unloaded, "campaign_one listed as not loaded")
    eq(list.campaign_one.title, "Campaign one", "title")
    eq(list.campaign_one.addon, "AetherGuide_Campaign_Campaign", "its family's add-on")
    eq(list.no_family, nil, "a guide no family holds isn't offered")
    assert(Engine:SelectGuide("campaign_one"), "picking it loads the family")
    eq(Engine:GetUnloadedGuides().campaign_one, nil, "loaded guides aren't listed again")
    c.guides = nil
end)

test("the single-folder campaign (no catalog) loads as before", function()
    relog({ legacy = true, defer = true })
    eq(loaded(), "AetherGuide_Professions,AetherGuide_Campaign", "loaded")
    assert(Engine:GetGuide("campaign_one") and Engine:GetGuide("speed_one"), "every route")
    eq(Engine:LoadCampaign(), true, "nothing more to load")
    eq(Engine:EnsureGuideLoaded("speed_one"), true, "already there")
end)

---------------------------------------------------------------------------
-- The pack list (/ag packs)
---------------------------------------------------------------------------
local function packList()
    local byId, names = {}, {}
    for _, p in ipairs(Engine.Packs:List()) do byId[p.id] = p; names[#names + 1] = p.id end
    return byId, table.concat(names, ",")
end

test("family add-ons are part of the campaign pack, not packs of their own", function()
    relog({ defer = true, active = "speed_one" })
    local byId, names = packList()
    assert(byId.campaign, "campaign pack: " .. names)
    eq(byId.AetherGuide_Campaign_Campaign, nil, "family listed as its own pack")
    eq(byId.AetherGuide_Campaign_Speed, nil, "family listed as its own pack")
    assert(Engine.Packs.PackLine(byId.campaign):find("1 of 3 guides loaded", 1, true), "x of y guides loaded: " .. Engine.Packs.PackLine(byId.campaign))
end)

test("speed, alt, hardcore and dungeon guides belong to the campaign pack", function()
    relog({ legacy = true })
    Engine:RegisterGuide(guide("alt_one", "Alt route (12-60)"))
    Engine:RegisterGuide(guide("hc_one", "Hardcore-safe route (12-60)"))
    Engine:RegisterGuide(guide("dq_one", "Dungeon quests"))
    local byId, names = packList()
    eq(#byId.campaign.guides, 6, "campaign guides (" .. names .. ")")
end)

H.done()
