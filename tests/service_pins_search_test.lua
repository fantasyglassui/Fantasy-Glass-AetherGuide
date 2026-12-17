-- The searches that feed the map's vendor and trainer marks (ServicePins.lua):
-- the Modern Glass search box, /ag know and /ag find, with the whole add-on.
-- Run from the repo root: lua5.1 tests/service_pins_search_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local E = UI.loadAddon(UI.tocFiles())
UI.login()
print("AetherGuide map marks from searches")
E.ReferenceWorld.services = { [1429] = { { 1, "Brock Stoneseeker", "trainer", "Alliance", 70, 20, "Mining Trainer" } } }
E:SetSetting("servicePins", "search")
local SP = E.ServicePins
local failed = 0
local function check(name, ok)
    print((ok and "  ok   " or "  FAIL ") .. name)
    if not ok then failed = failed + 1 end
end
E.ConceptA:OpenUnifiedSearch("mining trainer")
check("the Modern Glass search box", SP.search and SP.search.text == "mining trainer")
SP:Clear(true)
SlashCmdList["AETHERGUIDE"]("know brock")
check("/ag know", SP.search and SP.search.text == "brock")
SP:Clear(true)
SlashCmdList["AETHERGUIDE"]("find trainer")
check("/ag find", SP.search and SP.search.text == "trainer")
check("no errors", #UI.errors == 0)
for _, e in ipairs(UI.errors) do print(e) end
print(("%d passed, %d failed"):format(4 - failed, failed))
if failed > 0 then os.exit(1) end
