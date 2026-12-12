-- AetherGuide/FactionLore.lua
-- 8.3 Aether Lore and Storytelling (8203): a short background for each
-- well-known faction, in AetherGuide's own words, at the level of the
-- world's general story. No quest text is copied: each summary is two or
-- three sentences we wrote, with where its story is mostly told. What the
-- player does with a faction (standing, quests, rewards) comes from the game
-- and the packs (RepCenter.lua), never from here. Factions this list doesn't
-- know (such as WoW: Forever's own) simply have no summary.
-- Storytelling.lua shows them: /ag lore faction [name].
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local FL = {}
E.FactionLore = FL

-- [faction id] = { name, side ("Alliance", "Horde" or nil), where, text }.
FL.LIST = {
    [72] = { name = L["Stormwind"], side = "Alliance", where = L["Elwynn Forest and Stormwind City"],
        text = L["The human kingdom of Stormwind, rebuilt after the orcs burned it in the First War. With King Varian missing, Highlord Bolvar Fordragon rules as regent for the young prince Anduin."] },
    [47] = { name = L["Ironforge"], side = "Alliance", where = L["Dun Morogh and Loch Modan"],
        text = L["The Bronzebeard dwarves, ruled by King Magni from their city inside the mountain. Old friends of the humans, they dig deep into Khaz Modan and into the secrets of their own past."] },
    [54] = { name = L["Gnomeregan Exiles"], side = "Alliance", where = L["Dun Morogh"],
        text = L["Gnomes who lost their city of Gnomeregan when troggs rose from below and a desperate plan to stop them went badly wrong. Led by High Tinker Mekkatorque, they live in Ironforge and plan to take their home back."] },
    [69] = { name = L["Darnassus"], side = "Alliance", where = L["Teldrassil and Darkshore"],
        text = L["The night elves, ancient guardians of Kalimdor. After the Third War cost them their immortality, they grew a new World Tree, Teldrassil, and built Darnassus in its branches under the high priestess Tyrande Whisperwind."] },
    [471] = { name = L["Wildhammer Clan"], side = "Alliance", where = L["The Hinterlands"],
        text = L["Dwarves who ride gryphons from Aerie Peak. They split from their Ironforge cousins long ago and live closer to the wild."] },
    [76] = { name = L["Orgrimmar"], side = "Horde", where = L["Durotar and the Barrens"],
        text = L["The orcs, freed from human internment camps by the young warchief Thrall. They crossed the sea to Kalimdor and founded Orgrimmar, named for Orgrim Doomhammer, to build a life free of the demon curse that once drove them to war."] },
    [81] = { name = L["Thunder Bluff"], side = "Horde", where = L["Mulgore"],
        text = L["The tauren, people of the plains, gathered by Cairne Bloodhoof and kept safe from the centaur with the help of Thrall's Horde. Their city stands on high mesas above Mulgore."] },
    [68] = { name = L["Undercity"], side = "Horde", where = L["Tirisfal Glades and Silverpine Forest"],
        text = L["The Forsaken: undead who broke free of the Lich King and follow the banshee Sylvanas Windrunner. They live beneath the ruins of Lordaeron's capital, and their place in the Horde is one of need more than trust."] },
    [530] = { name = L["Darkspear Trolls"], side = "Horde", where = L["Durotar and the Echo Isles"],
        text = L["A small troll tribe that Thrall saved from murlocs and a sea witch. Led by Vol'jin, they joined the Horde and settled on the coast of Durotar."] },
    [21] = { name = L["Booty Bay"], where = L["Stranglethorn Vale"],
        text = L["A port of the Steamwheedle Cartel, the goblin traders who deal with everyone and take no side, as long as the coin is good."] },
    [369] = { name = L["Gadgetzan"], where = L["Tanaris"],
        text = L["The Steamwheedle Cartel's town in the desert of Tanaris, kept neutral by its goblin bruisers."] },
    [470] = { name = L["Ratchet"], where = L["The Barrens"],
        text = L["The Steamwheedle Cartel's harbour on the coast of the Barrens, where boats sail for Booty Bay."] },
    [577] = { name = L["Everlook"], where = L["Winterspring"],
        text = L["The Steamwheedle Cartel's trading post in the snows of Winterspring."] },
    [87] = { name = L["Bloodsail Buccaneers"], where = L["Stranglethorn Vale"],
        text = L["Pirates of the southern seas and the sworn enemies of the goblins of Booty Bay."] },
    [529] = { name = L["Argent Dawn"], where = L["Eastern and Western Plaguelands"],
        text = L["An order that fights the Scourge in the Plaguelands, without the blind hatred of the Scarlet Crusade. It welcomes anyone, of any race, who will stand against the undead."] },
    [609] = { name = L["Cenarion Circle"], where = L["Moonglade and Silithus"],
        text = L["Night elf and tauren druids who work together to keep nature in balance. From Moonglade they watch over the wilds, and in Silithus over the insect hives in the sand."] },
    [576] = { name = L["Timbermaw Hold"], where = L["Felwood and Winterspring"],
        text = L["The last furbolg tribe untouched by the demonic corruption that drove their kin mad. From their tunnels between Felwood and Winterspring they watch outsiders warily."] },
    [59] = { name = L["Thorium Brotherhood"], where = L["Searing Gorge and Blackrock Depths"],
        text = L["Dark Iron dwarves who broke away from the clan that serves the fire lord Ragnaros. They work their forges in the Searing Gorge and share their craft with those who prove useful."] },
    [749] = { name = L["Hydraxian Waterlords"], where = L["Azshara"],
        text = L["Servants of the water elementals and sworn enemies of Ragnaros and his fire lords. They ask brave souls to strike at the Molten Core."] },
    [270] = { name = L["Zandalar Tribe"], where = L["Stranglethorn Vale"],
        text = L["The Zandalari, the oldest of the trolls, who came to Yojamba Isle to stop the Gurubashi from waking the blood god Hakkar in Zul'Gurub."] },
    [910] = { name = L["Brood of Nozdormu"], where = L["Tanaris and Silithus"],
        text = L["The bronze dragonflight, keepers of time. Its brood watches the Caverns of Time and the old war against the Qiraji in Silithus."] },
    [92] = { name = L["Gelkis Clan Centaur"], where = L["Desolace"],
        text = L["A centaur clan of Desolace that honours the earth, at war with the Magram. Help one clan and the other remembers."] },
    [93] = { name = L["Magram Clan Centaur"], where = L["Desolace"],
        text = L["A centaur clan of Desolace that trusts strength above all, at war with the Gelkis. Help one clan and the other remembers."] },
    [349] = { name = L["Ravenholdt"], where = L["Alterac Mountains"],
        text = L["A guild of thieves and assassins hidden in the hills of Alterac, open only to those with a quiet hand."] },
    [809] = { name = L["Shen'dralar"], where = L["Feralas (Dire Maul)"],
        text = L["The last highborne night elves, hidden in Dire Maul's great library and keepers of the old empire's secrets."] },
    [589] = { name = L["Wintersaber Trainers"], side = "Alliance", where = L["Winterspring"],
        text = L["Night elves in Winterspring who raise frost sabers, and trust one only to those who earn it."] },
    [509] = { name = L["League of Arathor"], side = "Alliance", where = L["Arathi Highlands (Arathi Basin)"],
        text = L["Humans who want back the lands of Arathor, the oldest human kingdom, and fight the Defilers for them."] },
    [510] = { name = L["The Defilers"], side = "Horde", where = L["Arathi Highlands (Arathi Basin)"],
        text = L["Forsaken soldiers sent to take Arathi Basin and its riches for the Horde."] },
    [730] = { name = L["Stormpike Guard"], side = "Alliance", where = L["Alterac Valley"],
        text = L["Dwarves of the Stormpike expedition, digging in Alterac Valley and holding it against the Frostwolf orcs."] },
    [729] = { name = L["Frostwolf Clan"], side = "Horde", where = L["Alterac Valley"],
        text = L["The orc clan of Thrall's own father, who have lived in the valleys of Alterac since their exile, and fight to keep them."] },
    [890] = { name = L["Silverwing Sentinels"], side = "Alliance", where = L["Ashenvale (Warsong Gulch)"],
        text = L["Night elf sentinels who defend Ashenvale's forest against the Horde's loggers."] },
    [889] = { name = L["Warsong Outriders"], side = "Horde", where = L["Ashenvale (Warsong Gulch)"],
        text = L["The Warsong clan's riders, who cut timber in Ashenvale for the Horde and fight the night elves for it."] },
}

-- The summaries, sorted by name: { { id, name, side, where, text } }. Pure.
function FL.Sorted(list)
    local out = {}
    for id, f in pairs(list or FL.LIST) do
        out[#out + 1] = { id = id, name = f.name, side = f.side, where = f.where, text = f.text }
    end
    table.sort(out, function(a, b) return tostring(a.name) < tostring(b.name) end)
    return out
end

-- The faction a name means: exact first, then the one it's part of. Pure.
function FL.Find(text, list)
    text = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    local sorted = FL.Sorted(list)
    for _, f in ipairs(sorted) do if tostring(f.name):lower() == text then return f end end
    for _, f in ipairs(sorted) do if tostring(f.name):lower():find(text, 1, true) then return f end end
    return nil
end

function FL.Get(id) local f = FL.LIST[tonumber(id) or -1]; return f end
