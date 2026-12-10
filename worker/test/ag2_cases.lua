-- Writes AG2 strings made by the add-on's own RouteCodec.lua, for the JS tests.
AetherGuide = { API_VERSION = 1 }
dofile("RouteCodec.lua")
local E = AetherGuide
local guides = {}
AetherGuide.RegisterGuide = function(_, g) guides[#guides + 1] = g end
for _, f in ipairs({ "AetherGuide_Starter/Alliance_Elwynn.lua", "AetherGuide_Starter/Horde_Durotar.lua", "AetherGuide_Starter/Skyborne_ZephrasIsle.lua" }) do
  local ok, err = pcall(dofile, f); if not ok then io.stderr:write(err, "\n") end
end
local out = {}
for _, g in ipairs(guides) do
  local s, err = E:ExportGuideToString(g)
  if s then out[#out + 1] = s else io.stderr:write("export failed: ", tostring(err), "\n") end
end
-- A hand-made guide with tricky values: unicode, spaces, %, floats, negatives, nested tables.
local tricky = { id = "test_tricky", title = "Ünïcode 100% — test\tline", faction = "Both", minLevel = 1, maxLevel = 60,
  choices = { { group = "path", text = "Which way?", options = { { id = "a", text = "A" }, { id = "b", text = "B" } } } },
  steps = {
    { action = "ACCEPT", questId = 7, zoneMapId = 1429, x = 48.17, y = 41.9, note = "Talk to Marshal McBride  (two spaces)", choice = "a" },
    { action = "COMPLETE", questId = 7, zoneMapId = 1429, x = 0.1, y = 99.999999, note = "100% done?", class = { "WARRIOR", "PALADIN" }, pre = { 5, 6 } },
    { action = "GRIND", level = 5, zoneMapId = 1429, x = 1e-05, y = 33.333333333333336, optional = true, radius = 12.5 },
    { action = "TRAVEL", zoneMapId = 1429, x = 50, y = 50, rep = { factionId = 72 }, rewardByClass = { WARRIOR = 2, MAGE = 1 } },
  } }
local s, err = E:ExportGuideToString(tricky); assert(s, err); out[#out + 1] = s
local nums = { 0, 1, -1, 0.1, 1/3, 2/3, 48.17, 1e-05, 0.0001, 123456789012345678, 1e17, 1e16, 9007199254740993, -2.5e-7, 33.333333333333336, 99.999999 }
for _, n in ipairs(nums) do out[#out + 1] = "NUM " .. ("%.17g"):format(n) end
io.write(table.concat(out, "\n"), "\n")
