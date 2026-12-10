-- PackText: pack translations win over the add-on's own and fall back to English.
package.path = "./tests/?.lua;" .. package.path
AetherGuide = {}
local E = AetherGuide
GetLocale = function() return "deDE" end
assert(loadfile("Locales.lua"))("AetherGuide", {})
E:RegisterPackText({ deDE = { ["Cheap threat."] = "Billige Bedrohung." }, frFR = { ["Cheap threat."] = "Menace bon marché." } })
assert(E:PackText("Cheap threat.") == "Billige Bedrohung.", "deDE text")
assert(E:PackText("Not translated.") == "Not translated.", "English fallback")
assert(E.packText.frFR == nil, "other languages are not kept")
assert(E:PackText(nil) == nil)
print("packtext_test: ok")
