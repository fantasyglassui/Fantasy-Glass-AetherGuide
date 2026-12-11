local E = AetherGuide
local L = E.L
local D = {}
E.DungeonLoot = D

-- Published equipment references. Sources for each dungeon are in DevelopmentChecks/SOURCES.md.
-- Keys are instance and NPC IDs. Item IDs are from the linked item records.
local references = {
    [2994] = { -- Alcaz Prison
        [255391] = {276734}, -- Overseer Wrex
        [255997] = {276736}, -- Tidemistress Ca'zass
        [257016] = {276740}, -- Katerina the Cleaner
        [256236] = {276742}, -- The Questioner
        [255702] = {276744}, -- Blazeroar
    },
    [2974] = { -- Blackmaw Hold
        [247195] = {280063}, -- Withermaw
        [247206] = {280057}, -- Impaan the Imprisoner
        [247209] = {280068}, -- Elder Shaman Bloodmane
        [247198] = {280059}, -- Bonesnout the Unbroken
        [247234] = {280076}, -- Varrox Bleakhoof
        [247207] = {280066}, -- Blackmaw Behemoth
        [247231] = {280072}, -- Unbound Spirit
    },
    [2959] = { -- City of Dalaran
        [245999] = {273034}, -- Arcane Anomaly
        [246003] = {273039}, -- Fel Ancient
        [246008] = {273041}, -- Mana Devourer
        [246017] = {273047}, -- Unstable Sentinel
        [247032] = {273054}, -- Lyn the Ignored
        [247126] = {273036}, -- Atrexis the Grave Knight
        [246020] = {273051}, -- Shade of the Archmage
    },
    [2970] = { -- The Drowned City
        [258905] = {274598}, -- Zul'Alai
        [258924] = {274601}, -- Var'Taka
        [260042] = {274603}, -- Captain Dreadrise
        [263886] = {274611}, -- Primeval Elemental
    },
    [2999] = { -- Ruins of Lordaeron
        [250483] = {271202}, -- Witherfang
        [250631] = {271207}, -- The Abandoned
        [255699] = {6642}, -- Lordaeron Captain
        [256035] = {271212}, -- Viktor the Vile
        [256097] = {271210}, -- Bjork
        [250657] = {271214}, -- Rath'mael
    },
    [3039] = { -- Krol'dok Stronghold
        [258966] = {274995}, -- Slavecrusher Grox
        [258972] = {274998}, -- Twilight Commander Zarmok
        [258964] = {275004}, -- Nar'gurk
    },
    [3001] = { -- The Shaper's Terrace
        [253201] = {280009}, -- Titanosaur
        [261812] = {280018}, -- Thunderhoof
        [261813] = {280015}, -- Venomridge
        [262127] = {280045}, -- Direhorn Matriarch
        [261974] = {280029}, -- Cinder
        [262297] = {280026}, -- Snowtalon
        [262081] = {280031}, -- Bolt
        [272561] = {280031}, -- Vitrix
        [261809] = {280023}, -- Nanaya
    },
    [2998] = { -- Excavation Site: Wetlands
        [260322] = {273024}, -- Saltspine
        [260325] = {273025}, -- Shadetooth
        [260326] = {273028}, -- Relic Guardian
    },
    [389] = {
        [11517] = {272999, 272996, 272998},
        [11520] = {14149, 14148, 14145},
        [11518] = {14150, 14147, 14151},
        [11519] = {273005, 273007, 273003},
    },
}

D.references = references

local function Observations(guide, key, create)
    local db = AetherGuideCharDB
    if type(db)~="table" or type(guide)~="table" or type(guide.id)~="string" then return end
    if type(db[key]) ~= "table" then
        if not create then return end
        db[key] = {}
    end
    if type(db[key][guide.id]) ~= "table" then
        if not create then return end
        db[key][guide.id] = {}
    end
    return db[key][guide.id]
end

-- Keep distinct boss/item associations. Reopening a corpse is idempotent.
function D:Capture()
    if not (GetLootSourceInfo and GetNumLootItems and GetLootSlotLink) then return end
    local inside, instanceId, mapId = E.Walkthrough:CurrentInstance()
    if not inside then return end
    local guide = E.Walkthrough:FindFor(instanceId, mapId)
    if not guide or not guide.bosses then return end
    local roster = {}
    for _, boss in ipairs(guide.bosses) do
        if type(boss) == "table" and boss.npcId then roster[boss.npcId] = true end
    end
    local ok, total = pcall(GetNumLootItems)
    if not ok or type(E.Plain(total)) ~= "number" then return end
    for slot = 1, total do
        local linked, link = pcall(GetLootSlotLink, slot)
        local item = linked and type(E.Plain(link)) == "string" and tonumber(link:match("item:(%d+)"))
        if item and item > 0 then
            local result = {pcall(GetLootSourceInfo, slot)}
            if result[1] then
                for i = 2, #result - 1, 2 do
                    local npc = E.Walkthrough.NpcIdFromGUID(E.Plain(result[i]))
                    local quantity = E.Plain(result[i + 1])
                    if roster[npc] and type(quantity) == "number" and quantity > 0 then
                        local observed = Observations(guide, "dungeonLootSources", true)
                        if observed then
                            observed[npc] = type(observed[npc])=="table" and observed[npc] or {}
                            observed[npc][item] = true
                        end
                    end
                end
            end
        end
    end
end

function D:CaptureEncounter(guide, encounter, item, quantity)
    item, quantity = E.Plain(item), E.Plain(quantity)
    if type(item) ~= "number" or item <= 0 or item % 1 ~= 0 then return end
    if type(quantity) ~= "number" or quantity <= 0 or quantity % 1 ~= 0 then return end
    local index = E.Walkthrough:BossForEncounter(guide, encounter)
    if not index then return end
    local key = guide.bosses[index].encounterId
    local seen = Observations(guide, "dungeonEncounterLoot", true)
    if seen then
        if key==nil then return end
        seen[key] = type(seen[key])=="table" and seen[key] or {}
        seen[key][item] = true
    end
end

local openGuide, openKey

local function addBoss(rows, guide, key, title, listed, seen, encounter)
    local ids, observedCount = {}, 0
    for id in pairs(seen or {}) do ids[id] = true; observedCount = observedCount + 1 end
    for id in pairs(encounter or {}) do
        if not ids[id] then ids[id] = true; observedCount = observedCount + 1 end
    end
    for _, id in ipairs(listed or {}) do ids[id] = true end
    local n = 0
    for _ in pairs(ids) do n = n + 1 end
    local index = #rows + 1
    if n == 0 then
        rows[index] = {text = L["%s — no listed drops"]:format(title)}
        return
    end
    rows[index] = {
        text = L["%s — %d items, %d seen"]:format(title, n, observedCount),
        onClick = function()
            if openGuide == guide.id and openKey == key then
                openGuide, openKey = nil, nil
            else
                openGuide, openKey = guide.id, key
            end
            E.Adaptive:Open("lootnotes")
        end,
    }
    if openGuide ~= guide.id or openKey ~= key then return end
    local sorted = {}
    for id in pairs(ids) do sorted[#sorted+1] = id end
    table.sort(sorted)
    for _, id in ipairs(sorted) do
        local formatText = seen and seen[id] and L["Seen on the boss: %s"] or encounter and encounter[id] and L["Seen in this encounter: %s"] or L["Listed drop: %s"]
        rows[#rows+1] = {text = formatText:format(E:ItemName(id))}
    end
end

function D:AddRows(rows, guide)
    local reference = (E.DungeonLootReference or {})[guide.instanceId] or references[guide.instanceId] or {}
    local names = (E.DungeonLootByEncounterName or {})[guide.instanceId] or {}
    local observed = Observations(guide, "dungeonLootSources")
    local encounters = Observations(guide, "dungeonEncounterLoot")
    for i, boss in ipairs(guide.bosses or {}) do
        local listed = reference[boss.npcId] or names[boss.name] or (type(boss.loot) == "table" and boss.loot or nil)
        addBoss(rows, guide, i, ("%d. %s"):format(i, boss.name), listed, observed and observed[boss.npcId], encounters and encounters[boss.encounterId])
    end
    local extra = (E.DungeonLootOtherSources or {})[guide.instanceId]
    if extra and next(extra) then
        rows[#rows+1] = {text = L["Other listed sources"]}
        local sorted = {}
        for name in pairs(extra) do sorted[#sorted+1] = name end
        table.sort(sorted)
        for _, name in ipairs(sorted) do addBoss(rows, guide, name, name, extra[name]) end
    end
end

-- Coverage counts associations, never claims complete drop tables or rates.
function D:Coverage(guide)
 local out={bosses=0,reference=0,observed=0,missing=0}
 local reference=(E.DungeonLootReference or {})[guide.instanceId] or references[guide.instanceId] or {}
 local names=(E.DungeonLootByEncounterName or {})[guide.instanceId] or {}
 local seen=Observations(guide,"dungeonLootSources") or {}
 local encounters=Observations(guide,"dungeonEncounterLoot") or {}
 local function has(t)return type(t)=="table" and next(t)~=nil end
 for _,b in ipairs(guide.bosses or {}) do
  out.bosses=out.bosses+1
  local listed=has(reference[b.npcId]) or has(names[b.name]) or has(b.loot)
  local observed=has(seen[b.npcId]) or has(encounters[b.encounterId])
  if listed then out.reference=out.reference+1 end
  if observed then out.observed=out.observed+1 end
  if not listed and not observed then out.missing=out.missing+1 end
 end
 return out
end
