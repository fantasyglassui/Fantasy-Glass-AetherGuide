local E = AetherGuide
local L = E.L
local D = {}
E.DungeonLoot = D

-- Published equipment references. Keys are instance and NPC IDs. Item IDs
-- are from the linked item records. Each record's source is in D.sources
-- below (by dungeon, and by boss where one boss was checked elsewhere); the
-- campaign's tools/offline_checks/SOURCES.md has the full tables. These are
-- the cross-checked example drops, not whole drop tables: the Dungeons and
-- classes pack's lists (AetherGuide.DungeonLootReference) are added to them.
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
        [246016] = {273043}, -- Arcanic Enigma (encounter Mana Elemental)
    },
    [2970] = { -- The Drowned City
        [258905] = {274598}, -- Zul'Alai
        [258924] = {274601}, -- Var'Taka
        [260042] = {274603}, -- Captain Dreadrise
        [263886] = {274611}, -- Primeval Elemental
        [260274] = {274608}, -- Min'loth the Serpent
    },
    [2999] = { -- Ruins of Lordaeron
        [250483] = {271202}, -- Witherfang
        [250631] = {271207}, -- The Abandoned
        [255699] = {6642}, -- Lordaeron Captain
        [256035] = {271212}, -- Viktor the Vile
        [256097] = {271210}, -- Bjork
        [250657] = {271214}, -- Rath'mael
        [250660] = {271204}, -- The Baron (encounter The Butcher)
    },
    [3039] = { -- Krol'dok Stronghold
        [258966] = {274995}, -- Slavecrusher Grox
        [258972] = {274998}, -- Twilight Commander Zarmok
        [258964] = {275004}, -- Nar'gurk
        [259281] = {275001}, -- War Handler Ashka (encounter Handler Ashka)
        [258968] = {275009}, -- Overlord Mugg (encounter Overseer Mugg)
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
        [261993] = {280026}, -- King Op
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

-- Where each record comes from: D.sources[iid] = { url, ... } for the
-- dungeon's records, and bosses = { [npc] = { url, ... } } for a boss checked
-- elsewhere too. Every record above has one (the data check says so).
local FW, WC, OG = "https://www.foreverwiki.net/dungeons/", "https://forever.wowcoach.gg/dungeons/", "https://outof.games/realms/forever/dungeon/"
local function Three(slug, og) return { FW .. slug .. "/", WC .. slug .. "/", OG .. (og or slug) .. "/" } end
D.sources = {
    [2994] = Three("alcaz-prison"),
    [2974] = Three("blackmaw-hold"),
    [2959] = { FW .. "city-of-dalaran/", WC .. "city-of-dalaran/", OG .. "city-of-dalaran/",
        bosses = { [246016] = { "https://www.wofwforever.com/en/dungeons/city-of-dalaran/" } } },
    [2970] = { FW .. "the-drowned-city/", WC .. "the-drowned-city/", OG .. "the-drowned-city/",
        bosses = { [260274] = { "https://wowcensus.io/forever/npc/minloth-the-serpent/", "https://foreverquestlog.com/npcs/260274/" } } },
    [2999] = { FW .. "ruins-of-lordaeron/", WC .. "ruins-of-lordaeron/", OG .. "ruins-of-lordaeron/",
        bosses = { [250660] = { "https://foreverbase.org/en/db/npc/250660/", "https://forever-tavern.com/bosses/3355-the-butcher/" } } },
    [3039] = { FW .. "kroldok-stronghold/", WC .. "kroldok-stronghold/", OG .. "kroldok-stronghold/",
        bosses = { [259281] = { "https://foreverquestlog.com/npcs/259281/" },
                   [258968] = { "https://foreverquestlog.com/npcs/258968/", "https://www.wowhead.com/forever/item=275009/emblem-of-slamming" } } },
    [3001] = { FW .. "the-shapers-terrace/", WC .. "the-shapers-terrace/", OG .. "shapers-terrace/",
        bosses = { [261993] = { "https://www.foreverwiki.net/w/King_Op/" } } },
    [2998] = Three("excavation-site-wetlands"),
    [389] = { "https://www.icy-veins.com/wow-forever/ragefire-chasm-guide", "https://www.wowforeveraddon.com/dungeons/ragefire-chasm/" },
}

-- Where a boss's listed drops come from: { text, ... } (this file's sources,
-- then the pack's). Pure on the tables passed (the engine's by default).
function D.SourcesFor(iid, npc, own, pack)
    own, pack = own or references, pack == nil and E.DungeonLootReference or pack
    local out = {}
    local src = D.sources[iid]
    if own[iid] and own[iid][npc] and src then
        for _, u in ipairs(src.bosses and src.bosses[npc] or src) do out[#out + 1] = u end
    end
    if type(pack) == "table" and pack[iid] and pack[iid][npc] then
        out[#out + 1] = L["Dungeons and classes pack"]
    end
    return out
end

-- A boss's listed drops: the pack's and this file's, each once, or nil.
local function Listed(iid, boss, names)
    local out, seen = {}, {}
    local function Add(list)
        for _, id in ipairs(type(list) == "table" and list or {}) do
            if type(id) == "number" and not seen[id] then seen[id] = true; out[#out + 1] = id end
        end
    end
    Add(((E.DungeonLootReference or {})[iid] or {})[boss.npcId])
    Add((references[iid] or {})[boss.npcId])
    Add(names and names[boss.name])
    Add(boss.loot)
    return #out > 0 and out or nil
end
D.Listed = Listed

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

local function addBoss(rows, guide, key, title, listed, seen, encounter, sources)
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
        tooltip = sources and #sources > 0 and L["Listed by: %s"]:format(table.concat(sources, ", ")) or nil,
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
    local names = (E.DungeonLootByEncounterName or {})[guide.instanceId] or {}
    local observed = Observations(guide, "dungeonLootSources")
    local encounters = Observations(guide, "dungeonEncounterLoot")
    for i, boss in ipairs(guide.bosses or {}) do
        local listed = Listed(guide.instanceId, boss, names)
        addBoss(rows, guide, i, ("%d. %s"):format(i, boss.name), listed, observed and observed[boss.npcId], encounters and encounters[boss.encounterId],
            D.SourcesFor(guide.instanceId, boss.npcId))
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
 local names=(E.DungeonLootByEncounterName or {})[guide.instanceId] or {}
 local seen=Observations(guide,"dungeonLootSources") or {}
 local encounters=Observations(guide,"dungeonEncounterLoot") or {}
 local function has(t)return type(t)=="table" and next(t)~=nil end
 for _,b in ipairs(guide.bosses or {}) do
  out.bosses=out.bosses+1
  local listed=has(Listed(guide.instanceId,b,names))
  local observed=has(seen[b.npcId]) or has(encounters[b.encounterId])
  if listed then out.reference=out.reference+1 end
  if observed then out.observed=out.observed+1 end
  if not listed and not observed then out.missing=out.missing+1 end
 end
 return out
end

---------------------------------------------------------------------------
-- Checking the loot and mechanic records (6.0 final #22)
---------------------------------------------------------------------------
-- guides: { [iid] = walkthrough }; packs = { pack = DungeonLootReference,
-- byName = DungeonLootByEncounterName, extras = DungeonExtras (its role
-- cards are the bosses' mechanics), own = this file's references, sources }.
-- Pure. { summary, problems = { text }, missing = { text } }: a problem is a
-- record with no source, a boss that isn't in the walkthrough's roster, a bad
-- item ID or a card without a line; missing is a boss with no listed drop,
-- no role card (dungeons) or no tactics (raids).
local ROLES = { "tank", "healer", "damage" }

local function Push(t, fmt, ...) t[#t + 1] = fmt:format(...) end

function D.Check(guides, packs)
    packs = packs or {}
    local own, sources = packs.own or references, packs.sources or D.sources
    local pack, byName = packs.pack or {}, packs.byName or {}
    local roles = type(packs.extras) == "table" and packs.extras.roles or {}
    local out = { records = 0, bosses = 0, listed = 0, cards = 0, problems = {}, missing = {} }
    local function Roster(iid)
        local g, r = guides and guides[iid], {}
        for _, b in ipairs(g and g.bosses or {}) do if b.npcId then r[tonumber(b.npcId)] = b end end
        return g, r
    end
    local function Items(where, list)
        local seen = {}
        for _, id in ipairs(type(list) == "table" and list or {}) do
            if type(id) ~= "number" or id <= 0 or id % 1 ~= 0 then Push(out.problems, "%s: item %s isn't an item ID", where, tostring(id))
            elseif seen[id] then Push(out.problems, "%s: item %d is listed twice", where, id) end
            seen[id] = true
        end
    end
    local function Sorted(t)
        local ks = {}
        for k in pairs(t or {}) do ks[#ks + 1] = k end
        table.sort(ks, function(a, b) return tostring(a) < tostring(b) end)
        return ks
    end
    -- This file's records: each with a source, each boss in the roster.
    for _, iid in ipairs(Sorted(own)) do
        local g, roster = Roster(iid)
        local src = sources[iid]
        for _, npc in ipairs(Sorted(own[iid])) do
            out.records = out.records + 1
            local where = ("%s boss %s"):format(g and (g.dungeon or g.title) or ("#" .. tostring(iid)), tostring(npc))
            local s = src and (src.bosses and src.bosses[npc] or src)
            if not (s and #s > 0) then Push(out.problems, "%s: the record has no source", where) end
            if g and not roster[npc] then Push(out.problems, "%s: not in the walkthrough's roster", where) end
            Items(where, own[iid][npc])
        end
    end
    -- The pack's records: each boss in the roster.
    for _, iid in ipairs(Sorted(pack)) do
        local g, roster = Roster(iid)
        for _, npc in ipairs(Sorted(pack[iid])) do
            out.records = out.records + 1
            local where = ("%s boss %s (pack)"):format(g and (g.dungeon or g.title) or ("#" .. tostring(iid)), tostring(npc))
            if g and not roster[npc] then Push(out.problems, "%s: not in the walkthrough's roster", where) end
            Items(where, pack[iid][npc])
        end
    end
    -- Mechanics: role cards by boss, each with every role's line.
    for _, iid in ipairs(Sorted(roles)) do
        local g, roster = Roster(iid)
        for _, npc in ipairs(Sorted(roles[iid])) do
            local card = roles[iid][npc]
            local where = ("%s boss %s (card)"):format(g and (g.dungeon or g.title) or ("#" .. tostring(iid)), tostring(npc))
            if g and not roster[tonumber(npc)] then Push(out.problems, "%s: not in the walkthrough's roster", where) end
            for _, role in ipairs(ROLES) do
                if type(card) ~= "table" or type(card[role]) ~= "string" or card[role] == "" then
                    Push(out.problems, "%s: no %s line", where, role)
                end
            end
        end
    end
    -- Every boss: a listed drop, and a card (dungeons) or tactics (raids).
    for _, iid in ipairs(Sorted(guides)) do
        local g = guides[iid]
        local dname = g.dungeon or g.title or ("#" .. tostring(iid))
        for _, b in ipairs(g.bosses or {}) do
            out.bosses = out.bosses + 1
            local npc = tonumber(b.npcId)
            local function Has(t) return type(t) == "table" and #t > 0 end
            local listed = (npc and (Has(own[iid] and own[iid][npc]) or Has(pack[iid] and pack[iid][npc])))
                or Has(byName[iid] and byName[iid][b.name]) or Has(b.loot)
            if listed then out.listed = out.listed + 1 else Push(out.missing, "%s: %s has no listed drop", dname, tostring(b.name)) end
            if not npc then Push(out.missing, "%s: %s has no NPC ID", dname, tostring(b.name)) end
            if type(b.tactics) == "table" then
                out.cards = out.cards + 1
                if type(b.tactics.all) ~= "string" then Push(out.problems, "%s: %s's tactics have no line for everyone", dname, tostring(b.name)) end
            elseif npc and roles[iid] and roles[iid][npc] then
                out.cards = out.cards + 1
            else
                Push(out.missing, "%s: %s has no role card or tactics", dname, tostring(b.name))
            end
        end
    end
    out.summary = ("%d records, %d bosses: %d with a listed drop, %d with a card or tactics"):format(out.records, out.bosses, out.listed, out.cards)
    return out
end
