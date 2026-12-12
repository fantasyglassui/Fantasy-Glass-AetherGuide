-- Game calls that can hand back a secret value on this client must go
-- through Plain (or a file's local P/Plain) before a test or a sum.
-- Run from the repo root: lua5.1 tests/secret_calls_test.lua
local NAMES = { "UnitOnTaxi", "IsInGroup", "UnitExists", "UnitIsPlayer", "UnitIsDeadOrGhost", "UnitIsGhost",
    "UnitIsAFK", "UnitCanAttack", "IsMounted", "UnitIsEnemy", "UnitAffectingCombat", "IsResting", "IsInRaid",
    "IsFlying", "UnitHealth", "UnitHealthMax", "UnitPower", "UnitPowerMax", "UnitXP", "UnitXPMax", "UnitIsDead" }
local bad = {}
local p = io.popen("git ls-files '*.lua'")
for file in p:lines() do
    if not file:match("^tests/") and not file:match("^tools/") and not file:match("^site%-src/") and not file:match("^Locales/") then
        local n = 0
        for line in io.lines(file) do
            n = n + 1
            local code = line:gsub("%-%-.*$", "")
            for _, name in ipairs(NAMES) do
                for pre in code:gmatch("([%w_.:]?)" .. name .. "%(") do
                    if pre == "" and not (code:find("Plain(", 1, true) or code:find("P(", 1, true) or code:find("Share(", 1, true) or code:find("Num(", 1, true)) then
                        bad[#bad + 1] = file .. ":" .. n .. " " .. name
                    end
                end
            end
        end
    end
end
p:close()
if #bad > 0 then print("  FAIL unwrapped game calls:\n    " .. table.concat(bad, "\n    ")); print("0 passed, 1 failed"); os.exit(1) end
print("  ok   game calls that can be secret go through Plain")
print("1 passed, 0 failed")
