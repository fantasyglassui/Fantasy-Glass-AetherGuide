-- AetherGuide/CombatReference.lua
-- 8.2 phase 05 (Aether Combat Knowledge): the reference tables the combat
-- knowledge center (CombatKnowledge.lua) reads.
--
--   * Crowd control (8045): each class's ways to hold, stop or scare an
--     enemy, which kinds of enemy each works on, and its limits.
--   * Interrupts: abilities that stop an enemy's spell.
--   * Defensive abilities (8046): each class's abilities for taking less
--     damage or getting out of a fight. The Dungeons and classes pack's
--     Hardcore escapes guide is read too; this list fills in the rest.
--   * Preparation profiles (8042): what to get ready for each kind of
--     enemy (its creature type, an elite, a caster, a group).
--   * Combat words (8050): added to the existing glossary (StepExperience),
--     so /ag explain and the Knowledge Center find them; no second glossary.
--
-- Everything here is a general rule of this game's classic combat, written
-- without numbers (no ranks, levels, durations or damage). Whether you know
-- an ability comes from your spellbook (ClassAcademy's CA.Known); levels
-- come from the Dungeons and classes pack. Abilities are named in English
-- and matched to your spellbook by name.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local CR = {}
E.CombatReference = CR

-- Creature types: the game's type IDs (C_CreatureInfo) and English names.
CR.TYPE_IDS = { [1] = "beast", [2] = "dragonkin", [3] = "demon", [4] = "elemental", [5] = "giant", [6] = "undead",
    [7] = "humanoid", [8] = "critter", [9] = "mechanical" }
CR.TYPE_NAMES = { beast = "Beast", dragonkin = "Dragonkin", demon = "Demon", elemental = "Elemental", giant = "Giant",
    undead = "Undead", humanoid = "Humanoid", critter = "Critter", mechanical = "Mechanical" }
CR.TYPE_ORDER = { "humanoid", "beast", "undead", "demon", "elemental", "dragonkin", "giant", "mechanical", "critter" }

---------------------------------------------------------------------------
-- Crowd control (8045)
---------------------------------------------------------------------------
-- name (English, matched to the spellbook), class, kind ("hold", "stun",
-- "fear", "root", "slow"), types = the creature types it works on (nil: any),
-- breaks = damage ends it early, how = how it's used, limit = what to know.
-- talent = from a talent; pet = cast by your pet.
CR.CC = {
    { name = "Polymorph", class = "MAGE", kind = "hold", types = { "humanoid", "beast", "critter" }, breaks = true,
      how = "Turns one enemy into a sheep for a while.", limit = "Only one enemy at a time. It heals while it's a sheep." },
    { name = "Frost Nova", class = "MAGE", kind = "root", breaks = true,
      how = "Freezes the enemies around you in place.", limit = "They can still cast, and hit you if you stay next to them." },
    { name = "Sap", class = "ROGUE", kind = "hold", types = { "humanoid" }, breaks = true,
      how = "From stealth, knocks out one enemy that isn't fighting yet.", limit = "Only before the fight starts, and only on humanoids." },
    { name = "Gouge", class = "ROGUE", kind = "hold", breaks = true,
      how = "Stuns the enemy in front of you for a moment.", limit = "Short. Use it to stop a cast or to bandage." },
    { name = "Blind", class = "ROGUE", kind = "hold", breaks = true,
      how = "The enemy wanders, unable to fight, for a while.", limit = "Needs Blinding Powder in your bags." },
    { name = "Kidney Shot", class = "ROGUE", kind = "stun",
      how = "A finishing move that stuns the target.", limit = "Uses your combo points." },
    { name = "Cheap Shot", class = "ROGUE", kind = "stun",
      how = "From stealth, stuns the target as you open.", limit = "Only from stealth." },
    { name = "Shackle Undead", class = "PRIEST", kind = "hold", types = { "undead" },
      how = "Holds one undead enemy so it can't move, attack or cast.", limit = "Only on undead, one at a time." },
    { name = "Psychic Scream", class = "PRIEST", kind = "fear",
      how = "Enemies close to you run away in fear.", limit = "They can run into other enemies and bring them back." },
    { name = "Mind Control", class = "PRIEST", kind = "hold", types = { "humanoid" },
      how = "You control one humanoid enemy while you channel.", limit = "You can't do anything else while it lasts." },
    { name = "Hibernate", class = "DRUID", kind = "hold", types = { "beast", "dragonkin" }, breaks = true,
      how = "Puts one beast or dragonkin to sleep.", limit = "Only on beasts and dragonkin, one at a time." },
    { name = "Entangling Roots", class = "DRUID", kind = "root",
      how = "Roots one enemy in place.", limit = "It can still cast, and hit you if you stay next to it." },
    { name = "Bash", class = "DRUID", kind = "stun",
      how = "In Bear Form, stuns the target for a moment.", limit = "Bear Form only." },
    { name = "Freezing Trap", class = "HUNTER", kind = "hold", breaks = true,
      how = "A trap on the ground that freezes the first enemy to walk in.", limit = "Set it before the enemy arrives; one trap at a time." },
    { name = "Scare Beast", class = "HUNTER", kind = "fear", types = { "beast" },
      how = "One beast runs away in fear.", limit = "Only on beasts." },
    { name = "Concussive Shot", class = "HUNTER", kind = "slow",
      how = "Slows one enemy.", limit = "It still comes, only slower." },
    { name = "Wing Clip", class = "HUNTER", kind = "slow",
      how = "Slows the enemy next to you so you can step back.", limit = "Melee range only." },
    { name = "Fear", class = "WARLOCK", kind = "fear",
      how = "One enemy runs away in fear.", limit = "It can run into other enemies and bring them back. Damage can end it." },
    { name = "Howl of Terror", class = "WARLOCK", kind = "fear",
      how = "Enemies close to you run away in fear.", limit = "They can run into other enemies and bring them back." },
    { name = "Banish", class = "WARLOCK", kind = "hold", types = { "demon", "elemental" },
      how = "Sends one demon or elemental away for a while.", limit = "Only demons and elementals. It can't be hurt while banished either." },
    { name = "Seduction", class = "WARLOCK", kind = "hold", types = { "humanoid" }, breaks = true, pet = true,
      how = "Your succubus charms one humanoid.", limit = "Needs your succubus out." },
    { name = "Enslave Demon", class = "WARLOCK", kind = "hold", types = { "demon" },
      how = "Takes control of one demon.", limit = "Only demons. It can break free and attack you." },
    { name = "Turn Undead", class = "PALADIN", kind = "fear", types = { "undead" },
      how = "One undead enemy runs away in fear.", limit = "Only on undead." },
    { name = "Hammer of Justice", class = "PALADIN", kind = "stun",
      how = "Stuns the target for a few seconds.", limit = "A long wait before you can use it again." },
    { name = "Intimidating Shout", class = "WARRIOR", kind = "fear",
      how = "Enemies around you run away in fear; your target cowers.", limit = "They can run into other enemies and bring them back." },
    { name = "Hamstring", class = "WARRIOR", kind = "slow",
      how = "Slows the enemy next to you.", limit = "Melee range only." },
    { name = "Earthbind Totem", class = "SHAMAN", kind = "slow",
      how = "A totem that slows enemies near it.", limit = "Only near the totem; enemies can hit the totem." },
    { name = "Frost Shock", class = "SHAMAN", kind = "slow",
      how = "Frost damage that slows the target.", limit = "Shares its wait with your other shocks." },
}

-- What every kind of crowd control has in common.
CR.CC_LIMITS = {
    "Bosses, and many dungeon elites, can't be held this way.",
    "Most ways of holding an enemy end early when it takes damage: don't hit it.",
    "Enemies running in fear can bring more enemies back.",
    "Some work only on certain kinds of enemy. Its kind shows when you point at it.",
}

CR.KIND_NAMES = { hold = "Holds one enemy", stun = "Stun", fear = "Fear", root = "Root", slow = "Slow" }

-- Interrupts: abilities that stop a spell being cast.
CR.INTERRUPTS = {
    { name = "Kick", class = "ROGUE" },
    { name = "Pummel", class = "WARRIOR" },
    { name = "Shield Bash", class = "WARRIOR" },
    { name = "Counterspell", class = "MAGE" },
    { name = "Earth Shock", class = "SHAMAN" },
    { name = "Silence", class = "PRIEST", talent = true },
    { name = "Spell Lock", class = "WARLOCK", pet = true },
    { name = "Hammer of Justice", class = "PALADIN" },
    { name = "Bash", class = "DRUID" },
}

---------------------------------------------------------------------------
-- Defensive abilities (8046)
---------------------------------------------------------------------------
-- kind: "shield" takes less damage, "escape" gets you out, "heal" heals
-- you, "control" stops the enemies. race = only that race's.
CR.DEFENSIVE = {
    WARRIOR = {
        { name = "Defensive Stance", kind = "shield", what = "Take less damage while you hit less hard. The stance for holding enemies." },
        { name = "Shield Block", kind = "shield", what = "Block the next hits with your shield. Needs a shield." },
        { name = "Shield Wall", kind = "shield", what = "Take far less damage for a short while. Needs a shield." },
        { name = "Last Stand", kind = "heal", talent = true, what = "Gain extra health for a while when you're about to fall." },
        { name = "Retaliation", kind = "control", what = "Enemies that hit you in melee take damage back for every swing." },
        { name = "Intimidating Shout", kind = "escape", what = "Send nearby enemies running, then walk away or bandage." },
        { name = "Berserker Rage", kind = "escape", what = "Break free of fear and stay immune to it for a moment." },
    },
    PALADIN = {
        { name = "Divine Shield", kind = "shield", what = "No damage at all for a few seconds." },
        { name = "Divine Protection", kind = "shield", what = "The early version of Divine Shield." },
        { name = "Blessing of Protection", kind = "shield", what = "Protect someone from physical hits. They can't attack while it lasts." },
        { name = "Lay on Hands", kind = "heal", what = "Heal fully, once in a long while." },
        { name = "Blessing of Freedom", kind = "escape", what = "Free someone from slows and roots for a while." },
        { name = "Hammer of Justice", kind = "control", what = "Stun one enemy to stop a cast or buy time for a heal." },
        { name = "Devotion Aura", kind = "shield", what = "More armor for you and your group." },
    },
    HUNTER = {
        { name = "Feign Death", kind = "escape", what = "Pretend to die so the enemies lose interest in you." },
        { name = "Disengage", kind = "escape", what = "Make the enemy next to you less angry with you, so your pet keeps it." },
        { name = "Deterrence", kind = "shield", talent = true, what = "Dodge and parry far more often for a short while." },
        { name = "Aspect of the Monkey", kind = "shield", what = "Dodge more often while it's on." },
        { name = "Freezing Trap", kind = "control", what = "Freeze one enemy that walks into the trap." },
        { name = "Wing Clip", kind = "escape", what = "Slow the enemy next to you, then step back and shoot." },
        { name = "Scatter Shot", kind = "control", talent = true, what = "Disorient one enemy for a moment." },
    },
    ROGUE = {
        { name = "Evasion", kind = "shield", what = "Dodge far more often for a short while." },
        { name = "Vanish", kind = "escape", what = "Drop out of the fight into stealth." },
        { name = "Sprint", kind = "escape", what = "Run much faster for a few seconds." },
        { name = "Gouge", kind = "control", what = "Stun the enemy in front of you for a moment." },
        { name = "Blind", kind = "control", what = "Take one enemy out of the fight for a while." },
        { name = "Kidney Shot", kind = "control", what = "Stun the target with your combo points." },
        { name = "Preparation", kind = "escape", talent = true, what = "Make your other abilities ready to use again." },
    },
    PRIEST = {
        { name = "Power Word: Shield", kind = "shield", what = "A shield that soaks up damage." },
        { name = "Psychic Scream", kind = "escape", what = "Send nearby enemies running." },
        { name = "Fade", kind = "escape", what = "Make enemies less angry with you for a moment, in a group." },
        { name = "Desperate Prayer", kind = "heal", race = { "Human", "Dwarf" }, what = "An instant heal on yourself." },
        { name = "Inner Fire", kind = "shield", what = "More armor while it lasts." },
        { name = "Renew", kind = "heal", what = "Heals you a little every few seconds." },
    },
    SHAMAN = {
        { name = "Stoneskin Totem", kind = "shield", what = "A totem that lowers the melee damage you take near it." },
        { name = "Earthbind Totem", kind = "escape", what = "A totem that slows enemies near it, so you can get away." },
        { name = "Grounding Totem", kind = "shield", what = "A totem that takes the next harmful spell for you." },
        { name = "Ghost Wolf", kind = "escape", what = "Run faster as a wolf." },
        { name = "Lesser Healing Wave", kind = "heal", what = "A quick heal." },
    },
    MAGE = {
        { name = "Ice Block", kind = "shield", talent = true, what = "Frozen in ice: no damage at all, but you can't act." },
        { name = "Ice Barrier", kind = "shield", talent = true, what = "A shield of ice that soaks up damage." },
        { name = "Mana Shield", kind = "shield", what = "Damage takes your mana instead of your health." },
        { name = "Frost Nova", kind = "escape", what = "Freeze the enemies around you in place, then step away." },
        { name = "Blink", kind = "escape", what = "Jump a short way forward, out of stuns and roots." },
        { name = "Frost Armor", kind = "shield", what = "More armor, and slows the enemies that hit you." },
        { name = "Polymorph", kind = "control", what = "Turn one enemy into a sheep so you fight one at a time." },
    },
    WARLOCK = {
        { name = "Fear", kind = "control", what = "Send one enemy running." },
        { name = "Howl of Terror", kind = "escape", what = "Send nearby enemies running." },
        { name = "Death Coil", kind = "control", what = "Makes the target flee, and heals you." },
        { name = "Create Healthstone", kind = "heal", what = "Make a stone you use for an instant heal." },
        { name = "Shadow Ward", kind = "shield", what = "Absorbs shadow damage." },
        { name = "Demon Skin", kind = "shield", what = "More armor, and health comes back faster." },
        { name = "Demon Armor", kind = "shield", what = "More armor, and health comes back faster." },
    },
    DRUID = {
        { name = "Bear Form", kind = "shield", what = "Much more armor and health; the form for taking hits." },
        { name = "Barkskin", kind = "shield", what = "Take less damage for a while." },
        { name = "Frenzied Regeneration", kind = "heal", what = "Turn rage into health in Bear Form." },
        { name = "Entangling Roots", kind = "escape", what = "Root one enemy in place, then step away." },
        { name = "Travel Form", kind = "escape", what = "Run faster outdoors." },
        { name = "Dash", kind = "escape", what = "Run much faster for a few seconds in Cat Form." },
        { name = "Nature's Grasp", kind = "control", talent = true, what = "The next enemy that hits you is rooted." },
    },
}
CR.DEF_KIND_NAMES = { shield = "Take less damage", escape = "Get away", heal = "Heal yourself", control = "Stop the enemy" }
CR.DEF_KIND_ORDER = { "shield", "heal", "escape", "control" }
CR.CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
CR.CLASS_NAMES = { WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
    SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid" }

---------------------------------------------------------------------------
-- Preparation profiles (8042)
---------------------------------------------------------------------------
-- id, title and a few lines of preparation. Creature-type profiles share
-- the type's id; the others are about how an enemy fights.
CR.PROFILES = {
    { id = "humanoid", title = "Humanoids", lines = {
        "Many run away at low health and bring friends back: finish them, or slow them as they turn.",
        "Casters among them can be interrupted, or pulled around a corner so they come to you.",
        "Polymorph, Sap, Mind Control and a succubus's Seduction work on them." } },
    { id = "beast", title = "Beasts", lines = {
        "Most fight in melee and some poison, bleed or slow you.",
        "Once one is on you, you usually can't outrun it: fight it, or slow it first.",
        "Polymorph, Hibernate and Scare Beast work on them." } },
    { id = "undead", title = "Undead", lines = {
        "They don't run away at low health. Some carry disease or curses: bring cures if you have them.",
        "Shackle Undead and Turn Undead work only on them." } },
    { id = "demon", title = "Demons", lines = {
        "Many use shadow or fire magic: resistance to it helps.",
        "Banish and Enslave Demon work on them." } },
    { id = "elemental", title = "Elementals", lines = {
        "Many hit with the magic of their element: resistance to it helps.",
        "Banish works on them. Most other ways of holding an enemy don't." } },
    { id = "dragonkin", title = "Dragonkin", lines = {
        "Often tougher than others of their level: start at full health and mana.",
        "Hibernate works on them." } },
    { id = "giant", title = "Giants", lines = {
        "They hit hard and some hit everything around them: fight them at full health, one at a time." } },
    { id = "mechanical", title = "Mechanical enemies", lines = {
        "Most ways of holding an enemy don't work on them: plan to fight them, not hold them.",
        "Stuns, traps and slows still help." } },
    { id = "critter", title = "Critters", lines = {
        "Harmless animals. Nothing to prepare." } },
    { id = "elite", title = "Elites", lines = {
        "Much tougher than others of their level: most need a group.",
        "Alone, only take one on well above its level, at full health, with an escape ready.",
        "/ag combat elite gives you a checklist." } },
    { id = "rare", title = "Rares", lines = {
        "Tougher than others of their level, and often alone. Check whether it's an elite too (gold or silver dragon)." } },
    { id = "boss", title = "Bosses", lines = {
        "Read the boss card first (/ag bosscard): what it does and what your role does.",
        "Crowd control doesn't work on bosses. Plan for the adds that come with it." } },
    { id = "higher", title = "Enemies above your level", lines = {
        "They hit harder and you miss them more. Three or more levels up is a hard fight; a skull means stay away.",
        "Pull one at a time and keep your escape ready." } },
    { id = "caster", title = "Casters", lines = {
        "Interrupt their spells, or step out of their sight so they walk to you.",
        "Their spells can be resisted: resistance to their magic helps." } },
    { id = "group", title = "Groups of enemies", lines = {
        "Pull one or two at a time: shoot one from range, then step back out of sight.",
        "Hold the extras with crowd control, or fight where you can see all of them." } },
}
CR.PROFILE_BY_ID = {}
for _, p in ipairs(CR.PROFILES) do CR.PROFILE_BY_ID[p.id] = p end

---------------------------------------------------------------------------
-- Combat words (8050): added to the existing glossary
---------------------------------------------------------------------------
-- quiet = the word is common in other meanings ("slow", "root"): it is
-- explained when asked for, but not picked out of step text.
CR.TERMS = {
    { id = "threat", words = { "threat" }, text = "Threat: how much an enemy wants to attack you. Damage and healing build it; the tank keeps the most." },
    { id = "tank", words = { "tank", "tanking" }, text = "Tank: the player who keeps the enemies' attention, so they hit the tank and not the others." },
    { id = "crowdcontrol", words = { "crowd control", "cc" }, text = "Crowd control: keeping an enemy out of the fight for a while, like Polymorph or Sap. Damage usually ends it." },
    { id = "interrupt", words = { "interrupt" }, text = "Interrupt: stopping an enemy's spell while it's being cast, with abilities like Kick or Counterspell." },
    { id = "stun", words = { "stun", "stunned" }, text = "Stun: can't move or act for a few seconds." },
    { id = "root", words = { "root", "rooted" }, quiet = true, text = "Root: held in place. A rooted enemy can still attack what's next to it, and cast." },
    { id = "silence", words = { "silence", "silenced" }, text = "Silence: can't cast spells for a while." },
    { id = "fear", words = { "fear", "feared" }, quiet = true, text = "Fear: running around in panic for a few seconds. A feared enemy can run into others and bring them back." },
    { id = "slow", words = { "slow", "snare" }, quiet = true, text = "Slow: moving more slowly for a while. Helps you get away, or keep an enemy at range." },
    { id = "resist", words = { "resist", "resistance", "resisted" }, text = "Resistance: lowers the damage of one kind of magic (fire, frost, nature, shadow or arcane), and how often it lands in full." },
    { id = "immune", words = { "immune" }, text = "Immune: can't be affected by that spell or effect at all." },
    { id = "dot", words = { "dot", "damage over time" }, text = "Damage over time: an effect that hurts every few seconds for a while, like a poison or a burn." },
    { id = "dispel", words = { "dispel", "cleanse" }, text = "Dispel: removing a magic effect, curse, poison or disease, with a spell or an item." },
    { id = "cooldown", words = { "cooldown" }, text = "Cooldown: the wait before you can use an ability or item again." },
    { id = "adds", words = { "adds" }, text = "Adds: extra enemies that join a fight, often a boss fight." },
    { id = "evade", words = { "evade", "leash" }, text = "Evade: an enemy chased you too far, runs back home and heals fully." },
    { id = "enrage", words = { "enrage", "enraged" }, quiet = true, text = "Enrage: an enemy hitting much harder for a while, often when its health is low." },
    { id = "runner", words = { "runner", "runners", "flee" }, text = "Runner: an enemy that runs away at low health to bring help. Slow it or finish it." },
    { id = "los", words = { "line of sight", "los" }, text = "Line of sight: spells need a clear view of the target. Stepping behind a wall makes casters walk to you." },
    { id = "killorder", words = { "kill order", "skull" }, text = "Kill order: which enemy the group kills first, often marked with the skull, then the cross." },
    { id = "wipe", words = { "wipe" }, text = "Wipe: the whole group dies in a fight." },
    { id = "melee", words = { "melee" }, text = "Melee: fighting right next to the enemy, with weapons. Ranged is from a distance." },
}
-- Glossary words that were already there and are about fighting.
CR.EXISTING_COMBAT_TERMS = { "elite", "pull", "aggro", "patrol", "aoe", "kite", "tag", "rare", "mob", "respawn", "corpse" }

-- Add the combat words to StepExperience's glossary (once). Returns how many were added.
function CR.ExtendGlossary(SX)
    SX = SX or E.StepExperience
    if not (SX and type(SX.GLOSSARY) == "table") then return 0 end
    SX.TERM_BY_ID = SX.TERM_BY_ID or {}
    local n = 0
    for _, t in ipairs(CR.TERMS) do
        if not SX.TERM_BY_ID[t.id] then
            SX.GLOSSARY[#SX.GLOSSARY + 1] = t
            SX.TERM_BY_ID[t.id] = t
            n = n + 1
        end
    end
    return n
end

-- The glossary ids about fighting, in glossary order.
function CR.CombatTermIds(SX)
    SX = SX or E.StepExperience
    local want = {}
    for _, id in ipairs(CR.EXISTING_COMBAT_TERMS) do want[id] = true end
    for _, t in ipairs(CR.TERMS) do want[t.id] = true end
    local out = {}
    for _, t in ipairs(SX and SX.GLOSSARY or {}) do if want[t.id] then out[#out + 1] = t.id end end
    return out
end

CR.ExtendGlossary()

---------------------------------------------------------------------------
-- Pure look-ups
---------------------------------------------------------------------------
local function Has(list, v)
    if not list then return true end
    for _, x in ipairs(list) do if x == v then return true end end
    return false
end
CR.Has = Has

-- Does a crowd control entry work on this creature type? true, false, or
-- nil when the type isn't known and the entry needs one. Pure.
function CR.Works(cc, typeKey)
    if not cc.types then return true end
    if not typeKey then return nil end
    return Has(cc.types, typeKey)
end

-- The crowd control of one class (or every class with nil). Pure.
function CR.CCFor(class)
    local out = {}
    for _, c in ipairs(CR.CC) do if not class or c.class == class then out[#out + 1] = c end end
    return out
end

-- The interrupts of one class. Pure.
function CR.InterruptsFor(class)
    local out = {}
    for _, i in ipairs(CR.INTERRUPTS) do if i.class == class then out[#out + 1] = i end end
    return out
end

-- The defensive abilities of one class for one race. Pure.
function CR.DefensiveFor(class, race)
    local out = {}
    for _, d in ipairs(CR.DEFENSIVE[class or ""] or {}) do
        if not d.race or Has(d.race, race) then out[#out + 1] = d end
    end
    return out
end

-- A creature type's key from the game's (localized) name. Pure apart from C_CreatureInfo.
function CR.TypeKey(name)
    if type(name) ~= "string" or name == "" then return nil end
    local low = name:lower()
    for key, english in pairs(CR.TYPE_NAMES) do
        if english:lower() == low or tostring(L[english]):lower() == low then return key end
    end
    local CI = C_CreatureInfo
    if CI and CI.GetCreatureTypeInfo then
        for id, key in pairs(CR.TYPE_IDS) do
            local ok, info = pcall(CI.GetCreatureTypeInfo, id)
            local n = ok and type(info) == "table" and E.Plain(info.name)
            if type(n) == "string" and n:lower() == low then return key end
        end
    end
    return nil
end

-- A word the player typed ("undead", "beasts", "elite") to a profile id. Pure.
function CR.ProfileId(word)
    word = tostring(word or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if word == "" then return nil end
    if CR.PROFILE_BY_ID[word] then return word end
    local single = word:gsub("s$", "")
    if CR.PROFILE_BY_ID[single] then return single end
    for _, p in ipairs(CR.PROFILES) do
        local t = L[p.title]:lower()
        if t == word or t:find(word, 1, true) == 1 then return p.id end
    end
    if word == "dragon" or word == "dragons" then return "dragonkin" end
    if word == "pack" or word == "packs" then return "group" end
    return nil
end
