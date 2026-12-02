-- Pack manager (Packs.lua). Run from the repo root: lua5.1 tests/packs_test.lua
local addons = {
    { name = "AetherGuide", title = "AetherGuide", version = "2.0.0", loaded = true },
    { name = "AetherGuide_Starter", title = "Starter", version = "@project-version@", partOf = "AetherGuide", loaded = true },
    { name = "AetherGuide_Campaign", title = "Campaign", version = "1.16.2", partOf = "AetherGuide", loaded = true },
    { name = "AetherGuide_Dungeons", title = "|cff66d9ffDungeon walkthroughs|r", version = "0.3", partOf = "AetherGuide", loaded = false },
    { name = "SomethingElse", title = "Other", version = "1", loaded = true },
}
local function find(n) for _, a in ipairs(addons) do if a.name == n then return a end end end
C_AddOns = {
    GetNumAddOns = function() return #addons end,
    GetAddOnInfo = function(i) local a = addons[i]; return a.name, a.title end,
    GetAddOnMetadata = function(n, field)
        local a = find(n)
        if not a then return nil end
        if field == "Version" then return a.version elseif field == "X-Part-Of" then return a.partOf end
    end,
    IsAddOnLoaded = function(n) local a = find(n); return a and a.loaded end,
}
local me = { name = "Aria", realm = "Forever" }
function UnitName() return me.name end
function GetRealmName() return me.realm end

local H = dofile("tests/harness.lua")({ "Packs.lua" })
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
local Packs = Engine.Packs
print("Pack manager tests")

local function guide(id, category, extra)
    local g = { id = id, title = id, category = category, steps = { at("ACCEPT", { questId = 1 }), at("ACCEPT", { questId = 2 }) } }
    for k, v in pairs(extra or {}) do g[k] = v end
    assert(Engine:RegisterGuide(g))
    return g
end
guide("st_elwynn", "Starter Zones (Free)")
guide("st_durotar", "Starter Zones (Free)")
guide("cp_westfall", "Complete Campaign (12-60)")
guide("my_import", "Imported Routes")
guide("speed_1", "Speed", { pack = "speed" })
guide("loose", "Hardcore extras")

local function byId(list)
    local t = {}
    for _, p in ipairs(list) do t[p.id] = p end
    return t
end

test("starter and campaign are found by their categories", function()
    local p = byId(Packs:List())
    eq(#p.starter.guides, 2, "starter guides")
    eq(p.starter.detected, true, "detected")
    eq(p.starter.version, "2.0.0", "starter shares AetherGuide's version")
    eq(#p.campaign.guides, 1, "campaign guides")
    eq(p.campaign.version, "1.16.2", "campaign version from its add-on")
end)

test("your own imported routes and other categories get their own rows", function()
    local p = byId(Packs:List())
    eq(p["own:Imported Routes"].kind, "yours", "imported")
    eq(#p["category:Hardcore extras"].guides, 1, "other category")
end)

test("installed but not loaded guide add-ons are listed", function()
    local p = byId(Packs:List())
    eq(p.AetherGuide_Dungeons.loaded, false, "not loaded")
    eq(p.AetherGuide_Dungeons.title, "Dungeon walkthroughs", "colour codes removed")
    eq(p.SomethingElse, nil, "not a guide pack")
    eq(Packs.PackLine(p.AetherGuide_Dungeons):find("not loaded") ~= nil, true, "says so")
end)

test("registered packs win over detection", function()
    Engine:RegisterPack({ id = "AetherGuide_Campaign", title = "Campaign", version = "2.0.0", kind = "campaign",
        guides = { "cp_westfall" } })
    Engine:RegisterPack({ id = "speed", title = "Speed route", version = "1.0" })
    local list = Packs:List()
    local p = byId(list)
    eq(p.campaign, nil, "no detected copy")
    eq(p.AetherGuide_Campaign.version, "2.0.0", "pack's own version")
    eq(#p.AetherGuide_Campaign.guides, 1, "its guide")
    eq(#p.speed.guides, 1, "guide.pack claims a guide")
    eq(list[1].kind, "starter", "starter first")
end)

test("a pack that announces itself by add-on name claims its category", function()
    Engine:RegisterPack({ id = "starter_pack", title = "Starters", addon = "AetherGuide_Starter", version = "2.0.1" })
    local p = byId(Packs:List())
    eq(p.starter, nil, "no detected copy")
    eq(#p.starter_pack.guides, 2, "claimed by category")
    Engine:GetPacks().starter_pack = nil
end)

test("each character's guide is saved account-wide", function()
    Engine:SelectGuide("cp_westfall", 2)
    local c = Packs:SaveCharacter()
    eq(c.guideId, "cp_westfall", "guide")
    eq(c.step, 2, "step")
    eq(AetherGuideDB.characters["Aria-Forever"].level, 10, "level")
    me.name = "Brann"
    H.player.level = 30
    Engine:SelectGuide("st_elwynn", 1)
    local chars = Packs:Characters()
    eq(#chars, 2, "two characters")
    eq(chars[1].name, "Brann", "highest level first")
    eq(Packs.CharacterLine(chars[1]):find("level 30 Warrior") ~= nil, true, "line")
    local on = Packs:CharactersOn(byId(Packs:List()).AetherGuide_Campaign)
    eq(#on, 1, "one on the campaign")
    eq(on[1].name, "Aria", "Aria")
end)

test("forget a character", function()
    eq(Packs:Forget("aria"), 1, "forgotten")
    eq(#Packs:Characters(), 1, "one left")
    eq(Packs:Forget("nobody"), 0, "nobody")
end)

test("/ag packs prints without the window", function()
    Engine.slashCommands.packs.fn("", "packs")
    Engine.slashCommands.packs.fn("forget Brann", "packs forget Brann")
    eq(#Packs:Characters(), 0, "forgot via slash")
end)

H.done()
