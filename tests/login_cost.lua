-- What the add-on does in the frame you log in (6.0 final #28): loads every
-- TOC file like the game, then times the ADDON_LOADED, PLAYER_LOGIN and
-- PLAYER_ENTERING_WORLD events and counts the heavy pieces of work inside
-- them (step fingerprints, terrain decodes, module compiles). Then runs the
-- staged jobs and timers and says what was left for later frames.
-- Not pass/fail (tests/login_staging_test.lua checks the counts); run by hand
-- before and after a change to start-up. Offline numbers: a live client has
-- its own speed, so check /ag perf profile there too.
--
-- Usage, from the repo root: lua5.1 tests/login_cost.lua [runs]
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
UI.loadAddon(UI.tocFiles())
local E = AetherGuide
local counts = { fingerprints = 0, decodes = 0, moduleLoads = 0 }
local function wrap(tbl, name, key)
    local real = tbl[name]
    tbl[name] = function(...) counts[key] = counts[key] + 1; return real(...) end
end
wrap(E, "StepContentFingerprint", "fingerprints")
if E.ReferenceWorld then wrap(E.ReferenceWorld, "DecodeTerrain", "decodes") end
wrap(E, "LoadModule", "moduleLoads")
local function timed(f) local t0 = os.clock(); f(); return (os.clock() - t0) * 1000 end
local ms = {}
ms.addonLoaded = timed(function() UI.fire("ADDON_LOADED", "AetherGuide") end)
ms.playerLogin = timed(function() UI.fire("PLAYER_LOGIN") end)
ms.enteringWorld = timed(function() UI.fire("PLAYER_ENTERING_WORLD", true, false) end)
local atLogin = { fingerprints = counts.fingerprints, decodes = counts.decodes, moduleLoads = counts.moduleLoads }
ms.later = timed(function() UI.runTimers(5); for _ = 1, 40 do E:RunJobsOnce(0.016) end end)
io.write(("ADDON_LOADED          %7.1f ms\nPLAYER_LOGIN          %7.1f ms\nPLAYER_ENTERING_WORLD %7.1f ms\n"):format(ms.addonLoaded, ms.playerLogin, ms.enteringWorld))
io.write(("in the login frame: %d step fingerprints, %d terrain decodes, %d module loads\n"):format(atLogin.fingerprints, atLogin.decodes, atLogin.moduleLoads))
io.write(("spread over later frames: %.1f ms, %d fingerprints, %d decodes, %d module loads\n"):format(ms.later,
    counts.fingerprints - atLogin.fingerprints, counts.decodes - atLogin.decodes, counts.moduleLoads - atLogin.moduleLoads))
