-- Talent order (TalentOrder.lua): builds from the class guide, the next pick
-- from the ranks you have, talents matched to the game by name, and a spec
-- chosen per character.
-- Run from the repo root: lua5.1 tests/talent_order_test.lua
local H = dofile("tests/harness.lua")({ "Talents.lua", "PerCharacter.lua", "TalentOrder.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local TO = Engine.TalentOrder
local TT = dofile("tests/talent_fixture.lua")
print("Talent order tests")

H.player.class = "MAGE"
TT.installClient()

local said = {}
local realPrint = print
local function capture(fn) said = {}; print = function(s) said[#said + 1] = s end; fn(); print = realPrint; return said end
local function slash(rest) return capture(function() Engine.slashCommands["spec"].fn(rest or "") end) end

-- The pack loads on demand: the first call registers the class guide.
local loads = {}
Engine.AdaptiveCatalog = {
    pack_dc_class_mage_alliance = { id = "pack_dc_class_mage_alliance", kind = "class", title = "Mage: talents and class quests",
        faction = "Alliance", addon = "AetherGuide_DungeonsAndClasses", unloaded = true },
}
function Engine:LoadAdaptivePack(addon)
    loads[#loads + 1] = addon
    if addon == "AetherGuide_DungeonsAndClasses" and not Engine:GetGuide("pack_dc_class_mage_alliance") then
        Engine:RegisterGuide(TT.classGuide())
    end
    return true
end

test("the fake builds have 51 picks each", function()
    for _, b in ipairs(TT.classGuide().talentBuilds) do eq(#b.picks, 51, b.id) end
end)

test("builds come from the class guide, loading its pack when needed", function()
    eq(Engine:GetGuide("pack_dc_class_mage_alliance"), nil, "not loaded yet")
    local builds = TO:Builds()
    eq(type(builds), "table", "builds")
    eq(#builds, 2, "two builds")
    eq(loads[1], "AetherGuide_DungeonsAndClasses", "the pack was loaded")
    eq(TO:Spec().id, "frost", "the default build")
end)

test("next pick follows the build and the ranks you have", function()
    TT.ranks["Frost: Improved Frostbolt"] = 2
    local up = TO:Upcoming(3)
    eq(#up, 3, "three upcoming")
    eq(up[1].key, "Frost: Improved Frostbolt", "first")
    eq(up[1].rank, 3, "rank 3"); eq(up[1].maxRank, 5, "of 5"); eq(up[1].order, 1, "order")
    eq(up[1].tab, 1, "tab"); eq(up[1].index, 2, "index")
    eq(up[3].rank, 5, "then rank 5")
    eq(TO:NextText(), "next: Improved Frostbolt (rank 3/5)", "next line")
    TT.ranks["Frost: Improved Frostbolt"] = 5
    eq(TO:NextText(), "next: Elemental Precision (rank 1/3)", "on to the next talent")
end)

test("off-build points are ignored", function()
    TT.reset()
    TT.ranks["Fire: Improved Fireball"] = 3
    TT.ranks["Frost: Frost Warding"] = 2 -- in the build, but much later
    eq(TO:Upcoming(1)[1].key, "Frost: Improved Frostbolt", "still the first unmet pick")
    -- Points elsewhere so the next pick's tier isn't reached yet: still marked.
    TT.ranks["Frost: Improved Frostbolt"] = 5
    TT.ranks["Frost: Elemental Precision"] = 3
    TT.ranks["Frost: Ice Shards"] = 5
    eq(TO:Upcoming(1)[1].key, "Frost: Piercing Ice", "next pick even if its tier isn't open")
    -- Frost Warding comes up later, already taken: skipped.
    for _, u in ipairs(TO:Upcoming(60)) do assert(u.key ~= "Frost: Frost Warding", "already has it") end
    TT.reset()
end)

test("a talent missing in the client is skipped and reported", function()
    eq(TO:SetSpec("fire"), true, "fire")
    local map, missing = TO:Locate()
    eq(#missing, 1, "one missing")
    eq(missing[1], "Fire: Gone", "named")
    eq(map["Fire: Ignite"].tab, 2, "Ignite found")
    TT.ranks["Fire: Improved Fireball"] = 5
    eq(TO:Upcoming(1)[1].key, "Fire: Ignite", "Gone skipped")
    local talents = capture(function() Engine.slashCommands["talents"].fn("") end)
    local all = table.concat(talents, "\n")
    local _, n = all:gsub("Fire: Gone", "")
    eq(n, 1, "/ag talents names it once: " .. all)
    TT.reset()
end)

test("a build wanting more ranks than the game has skips the extra", function()
    TT.tabs[2].talents[1].maxRank = 3 -- Improved Fireball, 3 ranks on this server
    TT.ranks["Fire: Improved Fireball"] = 3
    eq(TO:Upcoming(1)[1].key, "Fire: Ignite", "the extra two ranks skipped")
    TT.tabs[2].talents[1].maxRank = 5
    TT.reset()
end)

test("spec is per character and defaults to the default build", function()
    local aria = {}
    AetherGuideCharDB = aria
    eq(TO:Spec().id, "frost", "new character: default")
    eq(TO:SetSpec("Fire"), true, "by name")
    eq(aria.talentSpec, "fire", "saved on the character")
    AetherGuideCharDB = {}
    eq(TO:Spec().id, "frost", "another character keeps the default")
    AetherGuideCharDB = aria
    eq(TO:Spec().id, "fire", "Aria's choice kept")
    eq(AetherGuideDB.talentSpec, nil, "not on the account")
    eq(TO:SetSpec("nope"), false, "unknown build")
    eq(TO:Spec().id, "fire", "unchanged")
end)

test("/ag spec lists the builds and sets one", function()
    local lines = slash("")
    local all = table.concat(lines, "\n")
    assert(all:find("Fire", 1, true) and all:find("Frost", 1, true), all)
    slash("frost")
    eq(TO:Spec().id, "frost", "set by /ag spec")
    local bad = table.concat(slash("tank"), "\n")
    assert(bad:find("tank", 1, true), bad)
end)

test("no class guide: Builds() is nil and /ag spec names the pack", function()
    H.player.class = "WARLOCK"
    eq(TO:Builds(), nil, "no builds")
    eq(TO:Spec(), nil, "no spec")
    eq(TO:NextText(), nil, "no next")
    eq(#TO:Upcoming(5), 0, "nothing upcoming")
    local all = table.concat(slash(""), "\n")
    assert(all:find("Dungeons and classes", 1, true), all)
    H.player.class = "MAGE"
end)

test("talent reminder names the next talent from the build", function()
    TT.reset()
    eq(Engine.Talents:Suggestion(10), "next: Improved Frostbolt (rank 1/5)", "from the build")
    H.player.class = "WARRIOR"
    assert(Engine.Talents:Suggestion(10):find("Arms", 1, true), "no build: the usual tree")
    H.player.class = "MAGE"
end)

test("dashboard: a summary line and the talent window", function()
    TT.reset()
    TO:SetSpec("frost")
    eq(TO:Summary(), "Frost, next: Improved Frostbolt (1/5)", "summary")
    local shown = false
    PlayerTalentFrame = { IsShown = function() return shown end }
    ToggleTalentFrame = function() shown = true end
    eq(TO:Open(), true, "opens")
    eq(shown, true, "the game's talent window")
    -- A toggle that fails quietly (another client's window): the micro button opens it.
    shown = false
    ToggleTalentFrame = function() error("not on this client") end
    local spells = false
    PlayerSpellsFrame = { IsShown = function() return spells end }
    PlayerSpellsMicroButton = { Click = function() spells = true end }
    eq(TO:Open(), true, "opens another way")
    eq(spells, true, "through the micro button")
    -- Nothing opens it: say so instead of doing nothing.
    spells = false
    PlayerSpellsMicroButton = nil
    local said = {}
    local savedPrint = print
    print = function(m) said[#said + 1] = tostring(m) end
    eq(TO:Open(), false, "says it couldn't")
    print = savedPrint
    assert(table.concat(said, " "):find("Press N", 1, true), "tells the player what to do")
    ToggleTalentFrame, PlayerTalentFrame, PlayerSpellsFrame = nil, nil, nil
    H.player.class = "WARLOCK"
    eq(TO:Summary(), nil, "no builds: no summary")
    H.player.class = "MAGE"
end)

test("WoW: Forever: the add-on never opens the talent window itself", function()
    local calls = 0
    ToggleTalentFrame = function() calls = calls + 1 end
    PlayerSpellsUtil = { OpenToClassTalentsTab = function() calls = calls + 1 end }
    PlayerSpellsMicroButton = { Click = function() calls = calls + 1 end }
    ShowUIPanel = function() calls = calls + 1 end
    PlayerSpellsFrame = { IsShown = function() return false end }
    issecretvalue = function() return false end
    local said = {}
    local savedPrint = print
    print = function(m) said[#said + 1] = tostring(m) end
    eq(TO:Open(), false, "doesn't open it")
    print = savedPrint
    issecretvalue = nil
    eq(calls, 0, "no game window function was called")
    assert(table.concat(said, " "):find("Press N", 1, true), "tells the player to press N")
    ToggleTalentFrame, PlayerSpellsUtil, PlayerSpellsMicroButton, ShowUIPanel, PlayerSpellsFrame = nil, nil, nil, nil, nil
end)

test("a build says why each talent is taken", function()
    local spec = { id = "arms", picks = { "Arms: Deep Wounds" }, why = { ["Arms: Deep Wounds"] = "Crits make the target bleed." } }
    H.eq(TO:Why("Arms: Deep Wounds", spec), "Crits make the target bleed.", "the build's line")
    H.eq(TO:Why("Arms: Impale", spec), nil, "no line, nothing made up")
    H.eq(TO:Why("Arms: Deep Wounds", { id = "x" }), nil, "a build without reasons")
end)

H.done()
