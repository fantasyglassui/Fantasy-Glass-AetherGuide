-- Training gold forecast (TrainingCost.lua).
-- Run from the repo root: lua5.1 tests/training_cost_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Guidance.lua", "TrainingCost.lua" })
local test, eq, fire, Engine, player = H.test, H.eq, H.fire, H.Engine, H.player
local TC = Engine.TrainingCost
print("Training gold forecast")

local money = 0
GetMoney = function() return money end
local services = {}
GetNumTrainerServices = function() return #services end
GetTrainerServiceInfo = function(i) return services[i].name, "", services[i].cat end
GetTrainerServiceCost = function(i) return services[i].cost end
GetTrainerServiceLevelReq = function(i) return services[i].level end
IsTradeskillTrainer = function() return false end
local said = {}
local realPrint = print
print = function(s, ...) said[#said + 1] = tostring(s); realPrint(s, ...) end

test("opening the trainer saves each level's price", function()
    services = {
        { name = "Rend", cat = "available", cost = 100, level = 10 },
        { name = "Charge", cat = "used", cost = 50, level = 4 },
        { name = "Thunder Clap", cat = "unavailable", cost = 1000, level = 12 },
        { name = "Hamstring", cat = "unavailable", cost = 800, level = 12 },
    }
    fire("TRAINER_SHOW")
    eq(TC:Costs()[12], 1800, "level 12 adds up both spells")
    eq(TC:Costs()[10], 100, "level 10")
    eq(TC:Costs()[4], nil, "spells you know aren't counted")
end)

test("profession trainers aren't counted", function()
    IsTradeskillTrainer = function() return true end
    services = { { name = "Smelting", cat = "available", cost = 5000, level = 14 } }
    eq(TC:Record(), 0, "nothing saved")
    eq(TC:Costs()[14], nil, "no level 14")
    IsTradeskillTrainer = function() return false end
end)

test("warns a level early when you're short, not when you have it", function()
    player.level, money = 11, 1000
    local w = TC:Warning()
    assert(w and w:find("18s"), "warning: " .. tostring(w))
    money = 5000
    eq(TC:Warning(), nil, "enough gold")
    player.level, money = 9, 0
    assert(TC:Warning(), "level 10 training is one away")
    player.level = 8
    eq(TC:Warning(), nil, "two levels away is too early")
end)

test("a train step says what it costs", function()
    player.level, money = 12, 5000
    local lines = Engine:GetNoteLines(H.at("TRAIN"), nil, 1)
    local found
    for _, l in ipairs(lines) do if l:find("costs about 18s") then found = l end end
    assert(found, "cost line")
end)

test("levelling up short of gold says so", function()
    player.level, money = 12, 10
    said = {}
    fire("PLAYER_LEVEL_UP", 12)
    assert(said[1] and said[1]:find("level 12"), "told")
end)

test("the command lists what's ahead", function()
    player.level = 10; said = {}
    Engine.slashCommands.training.fn("")
    assert(#said >= 2, "lines")
end)

H.done()
