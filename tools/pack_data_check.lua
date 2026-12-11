-- tools/pack_data_check.lua (6.0 final #21, #22, #23)
-- Runs the engine's data checks against the content packs, offline:
--   * dungeon floor routes (DungeonAtlas.CheckFloors): every floor a known map
--     of its dungeon, every path point and stop on its floor, and what's still
--     missing (bosses with no spot, floors with no drawn path, approximate routes);
--   * boss loot and mechanic records (DungeonLoot.Check): each record's source,
--     its boss in the walkthrough roster, and bosses with no listed drop or card;
--   * profession 1-300 sequences (ProfData.CheckSequences): no gaps, every
--     recipe in the data, skill caps and colour cut-offs in order.
-- Usage, from the engine repository's root:
--   lua5.1 tools/pack_data_check.lua <campaign repo> [floors|loot|professions] [-v]
-- The campaign repo is the content packs' repository (packs/ and, for the
-- crafting ledger, tools/offline_checks/CraftingSources.csv). Prints a summary
-- per check; -v lists every line. Exits 1 when a check finds a problem.
local root = arg[1]
if not root then
    io.stderr:write("usage: lua5.1 tools/pack_data_check.lua <campaign repo> [floors|loot|professions] [-v]\n")
    os.exit(2)
end
local only, verbose
for i = 2, #arg do
    if arg[i] == "-v" then verbose = true else only = arg[i] end
end

local realPrint = print
print = function() end   -- the engine's login messages
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "DungeonData.lua", "DungeonAtlas.lua",
    "DungeonLoot.lua", "ProfessionData.lua" })
print = realPrint
local E = H.Engine

-- Load pack files into a sandbox that collects what they hand over.
local guides, profData = {}, { recipes = {} }
local fake = setmetatable({ API_VERSION = 1 }, { __index = function() return function() end end })
function fake:RegisterGuide(g) guides[#guides + 1] = g; return true end
function fake:RegisterProfessionData(t)
    for k, v in pairs(t) do
        if type(v) == "table" then
            profData[k] = profData[k] or {}
            for kk, vv in pairs(v) do profData[k][kk] = vv end
        end
    end
    return true
end
local function Load(rel)
    local path = root .. "/" .. rel
    local chunk, err = loadfile(path)
    if not chunk then error("can't read " .. path .. ": " .. tostring(err)) end
    local env = setmetatable({ AetherGuide = fake }, { __index = _G })
    setfenv(chunk, env)
    chunk("AetherGuide_Pack", {})
end
local DC = "packs/AetherGuide_DungeonsAndClasses/"
local PR = "packs/AetherGuide_Professions/"

local failed = false
local function Report(name, r, lists)
    io.write(("== %s: %s\n"):format(name, r.summary))
    for _, key in ipairs(lists) do
        local list = r[key] or {}
        io.write(("   %s: %d\n"):format(key, #list))
        for i, line in ipairs(list) do
            if verbose or i <= 12 then io.write("     " .. line .. "\n") end
        end
        if not verbose and #list > 12 then io.write(("     ... and %d more (-v lists them)\n"):format(#list - 12)) end
    end
    if #(r.problems or {}) > 0 then failed = true end
end

local function Walkthroughs()
    local out = {}
    for _, g in ipairs(guides) do
        local iid = g.kind == "walkthrough" and tonumber(g.instanceId)
        if iid and (not out[iid] or g.id < out[iid].id) then out[iid] = g end
    end
    return out
end

if not only or only == "floors" or only == "loot" then
    for _, f in ipairs({ "Dungeons.lua", "Dungeons_Forever.lua", "DungeonFloorData.lua", "DungeonLootData.lua", "DungeonExtras.lua" }) do
        Load(DC .. f)
    end
    for k, v in pairs(fake) do if type(v) == "table" then E[k] = v end end
end
if not only or only == "loot" then
    -- Raid walkthroughs carry their bosses' tactics (RaidTactics.lua).
    if io.open(root .. "/packs/AetherGuide_Endgame/Raids.lua") then Load("packs/AetherGuide_Endgame/Raids.lua") end
end
if (not only or only == "floors") and E.DungeonAtlas.CheckFloors then
    local r = E.DungeonAtlas.CheckFloors(E.DungeonFloors, Walkthroughs())
    Report("Dungeon floor routes", r, { "problems", "missing" })
end
if (not only or only == "loot") and E.DungeonLoot.Check then
    local r = E.DungeonLoot.Check(Walkthroughs(), {
        pack = E.DungeonLootReference, byName = E.DungeonLootByEncounterName, extras = E.DungeonExtras })
    Report("Boss loot and mechanics", r, { "problems", "missing" })
end
if (not only or only == "professions") and E.ProfData.CheckSequences then
    guides = {}
    for _, f in ipairs({ "CraftingStarter.lua", "Professions_Alliance.lua", "Professions_Horde.lua",
                         "FishingCooking_Alliance.lua", "FishingCooking_Horde.lua", "ProfessionData.lua" }) do
        Load(PR .. f)
    end
    -- The crafting ledger: spell, stage, and its checked colour cut-offs.
    local ledger = {}
    local fh = io.open(root .. "/tools/offline_checks/CraftingSources.csv")
    if fh then
        local head
        for line in fh:lines() do
            local cells, pos = {}, 1
            while pos <= #line + 1 do
                if line:sub(pos, pos) == '"' then
                    local close = line:find('"', pos + 1, true)
                    cells[#cells + 1] = line:sub(pos + 1, close - 1)
                    pos = close + 2
                else
                    local comma = line:find(",", pos, true) or (#line + 1)
                    cells[#cells + 1] = line:sub(pos, comma - 1)
                    pos = comma + 1
                end
            end
            if not head then head = {} for i, c in ipairs(cells) do head[c] = i end
            else
                local spell = tonumber(cells[head.spell_id])
                if spell then
                    local from, to = tonumber(cells[head.from_skill]), tonumber(cells[head.target_skill])
                    local c = ledger[spell] or { source = cells[head.spell_or_usage_reference] }
                    c.from = c.from and math.min(c.from, from) or from
                    c.to = c.to and math.max(c.to, to) or to
                    c.usable = tonumber(cells[head.usable_from_for_route])
                    c.green = tonumber(cells[head.green_at])
                    c.grey = tonumber(cells[head.grey_at_or_last_documented_target])
                    ledger[spell] = c
                end
            end
        end
        fh:close()
    end
    local r = E.ProfData.CheckSequences(guides, profData.recipes, ledger)
    r.summary = ("%d guides, %d stages"):format(r.guides, r.stages)
    Report("Profession 1-300 sequences", r, { "problems", "unverified" })
end
os.exit(failed and 1 or 0)
