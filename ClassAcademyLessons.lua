-- AetherGuide/ClassAcademyLessons.lua
-- The Class Academy's lessons (ClassAcademy.lua): a few short pages each and
-- one question. General teaching for WoW: Forever's rules, in plain
-- words. Levels, ranks and which build plays what are not written here: the
-- lesson window adds them from the game and the Dungeons and classes pack
-- (the "spells" list names the abilities a lesson is about, in English, and
-- is matched to the pack and your spellbook).
-- Every text is shown through the translations (L[...]).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E or not E.RegisterClassLesson then return end

local CASTERS = { "MAGE", "PRIEST", "WARLOCK", "PALADIN", "SHAMAN", "HUNTER", "DRUID" }

local LESSONS = {
    -- Every class -----------------------------------------------------------
    { id = "basics_training", topic = "class", level = 2, title = "Training your class",
      pages = {
        "Your class trainer teaches new abilities, and stronger ranks of the ones you have, for a little money. Something new comes every couple of levels.",
        "Abilities you could learn but haven't aren't in your spellbook yet. Visit a trainer of your class in a big town when you level.",
        "Open your spellbook (P) to see every ability you know, and drag new ones onto your action bars.",
      },
      check = { q = "Where do you learn most new class abilities?", a = { "From your class trainer", "From any vendor", "They appear by themselves" }, right = 1 } },
    { id = "basics_talents", topic = "talents", level = 10, title = "Talent points",
      pages = {
        "From level 10 you get one talent point each level: 51 by level 60. Spend them in your class's three talent trees (N).",
        "Each row of a tree opens after 5 points in that tree. An arrow means a talent needs the one it comes from at full rank first.",
        "Points can't be moved one at a time. Your class trainer can reset all of them, for a fee that grows each time you do it.",
      },
      check = { q = "When does the second row of a tree open?", a = { "After 5 points in that tree", "At level 20", "After 10 points in any tree" }, right = 1 } },

    -- Resources (8177) --------------------------------------------------------
    { id = "res_mana", topic = "resource", class = CASTERS, power = 0, level = 1, title = "Mana",
      pages = {
        "Mana pays for spells. It comes back by itself, faster while you're not casting.",
        "After you spend mana, the part that comes from Spirit stops for five seconds. A short pause between casts lets it flow again.",
        "Drink between fights to fill up quickly. Eating and drinking stop when you stand up or move.",
      },
      check = { q = "What helps mana come back faster?", a = { "Pausing between casts", "Casting more often", "Changing zones" }, right = 1 } },
    { id = "res_rage", topic = "resource", class = { "WARRIOR", "DRUID" }, power = 1, level = 1, title = "Rage",
      spells = { "Bloodrage", "Charge", "Enrage" },
      pages = {
        "Rage fuels warriors, and druids in Bear Form. It starts empty and builds as you deal damage and take it.",
        "Out of combat, rage drains away. Warriors can start a fight with Charge or Bloodrage for rage; druids in Bear Form with Enrage.",
        "Changing stance or form throws your rage away, so spend it first. A warrior talent, Improved Tactical Mastery, keeps some of it.",
      },
      check = { q = "How do you get rage?", a = { "By dealing and taking damage", "By resting", "By drinking" }, right = 1 } },
    { id = "res_energy", topic = "resource", class = { "ROGUE", "DRUID" }, power = 3, level = 1, title = "Energy",
      pages = {
        "Energy fuels rogues, and druids in Cat Form. It fills up to 100 and refills quickly at a steady pace, in a fight or not.",
        "Energy over 100 is wasted, so don't sit at full: use an ability when you're nearly there.",
        "In long fights, plan your finishers: when energy runs out you wait a few seconds for the next ability.",
      },
      check = { q = "What happens to energy over 100?", a = { "It is wasted", "It is saved for later", "It turns into health" }, right = 1 } },
    { id = "res_combo", topic = "resource", class = { "ROGUE", "DRUID" }, level = 1, title = "Combo points",
      spells = { "Sinister Strike", "Eviscerate", "Slice and Dice", "Claw", "Rip" },
      pages = {
        "Combo points build up on your target with abilities like Sinister Strike, or Claw in Cat Form. You can have up to five.",
        "Finishing moves such as Eviscerate, Slice and Dice or Rip use them all: the more points, the stronger or longer the finish.",
        "Combo points belong to the target that took them. Start building on a new target and the old ones are gone.",
      },
      check = { q = "What happens to your combo points when you build them on a new target?", a = { "The old ones are gone", "They move with you", "They double" }, right = 1 } },
    { id = "res_focus", topic = "resource", class = "HUNTER", power = 2, level = 10, title = "Your pet's focus and happiness",
      spells = { "Mend Pet" },
      pages = {
        "Your pet's abilities use focus, a bar that refills by itself at a steady pace.",
        "Your pet uses an ability on its own when it's set to autocast: right-click the ability on the pet bar to turn that on or off.",
        "Mend Pet heals it, and feeding keeps it happy. A happy pet does more damage; an unhappy one can leave you.",
      },
      check = { q = "What keeps your pet happy?", a = { "Feeding it", "Resting at an inn", "Mend Pet" }, right = 1 } },
    { id = "res_shards", topic = "resource", class = "WARLOCK", level = 10, title = "Soul shards",
      spells = { "Drain Soul", "Create Healthstone", "Summon Voidwalker" },
      pages = {
        "Soul shards come from Drain Soul: cast it on an enemy as it dies. The enemy has to be one that gives you experience or honor.",
        "The Voidwalker, the Succubus and the Felhunter each take a shard to summon, and so do Healthstones and Soulstones. The Imp doesn't.",
        "Shards take bag space. Keep a few, not a bagful; a soul bag holds them apart from your loot.",
      },
      check = { q = "How do you get a soul shard?", a = { "Drain Soul on an enemy as it dies", "Buy one from a vendor", "Dismiss your demon" }, right = 1 } },
    { id = "res_ammo", topic = "resource", class = "HUNTER", level = 1, title = "Ammunition",
      spells = { "Auto Shot" },
      pages = {
        "Your shots use arrows for bows and crossbows, or bullets for guns. Ammunition vendors and general goods sellers have them.",
        "A quiver or an ammo pouch in a bag slot holds your ammunition and makes you shoot faster.",
        "Running out stops your shots. Check your ammunition before you leave town.",
      },
      check = { q = "What does a quiver do?", a = { "Holds arrows and makes you shoot faster", "Holds potions", "Keeps your pet happy" }, right = 1 } },
    { id = "res_forms", topic = "resource", class = "DRUID", level = 10, title = "Druid forms and their bars",
      spells = { "Bear Form", "Cat Form", "Travel Form" },
      pages = {
        "Druids use mana in their own form, rage in Bear Form and energy in Cat Form. Changing form costs mana.",
        "In a form you can't cast most of your spells. Change back to heal yourself, then change again.",
        "Changing form also frees you from slowing and rooting effects, and from Polymorph.",
      },
      check = { q = "What do druids use in Cat Form?", a = { "Energy", "Rage", "Mana" }, right = 1 } },

    -- Class mechanics (8171) ---------------------------------------------------
    { id = "warrior_stances", topic = "class", class = "WARRIOR", level = 10, title = "Warrior stances",
      spells = { "Battle Stance", "Defensive Stance", "Berserker Stance" },
      pages = {
        "Warriors fight in stances. You start in Battle Stance; class quests teach Defensive Stance and later Berserker Stance.",
        "Each stance has its own abilities. Charge and Overpower need Battle Stance; Taunt, Revenge and Shield Block need Defensive Stance.",
        "Each stance also has its own action bar, so set up each one once.",
      },
      check = { q = "Which stance does Taunt need?", a = { "Defensive Stance", "Battle Stance", "Any stance" }, right = 1 } },
    { id = "warrior_weapon", topic = "class", class = "WARRIOR", level = 1, title = "Your weapon comes first",
      spells = { "Heroic Strike" },
      pages = {
        "Most of a warrior's damage comes from the weapon. A better weapon helps more than any other piece of gear.",
        "Weapon skill rises as you hit things with that weapon type. A low skill means more misses, so try a new type on easy enemies first.",
        "Weapon masters in the big towns teach more weapon types (/ag weapons).",
      },
      check = { q = "How does your skill with a weapon type go up?", a = { "By hitting enemies with it", "By buying a new one", "At your class trainer" }, right = 1 } },
    { id = "rogue_stealth", topic = "class", class = "ROGUE", level = 1, title = "Stealth and openers",
      spells = { "Stealth", "Cheap Shot", "Garrote", "Ambush", "Sap" },
      pages = {
        "Stealth hides you while you move slowly. Enemies can still spot you if you come too close, above all from the front.",
        "Some openers only work from Stealth: Cheap Shot stuns, Garrote bleeds, and Ambush hits hard from behind with a dagger.",
        "Sap puts a humanoid to sleep before a fight starts, so you can take on the one next to it alone.",
      },
      check = { q = "Which opener needs a dagger?", a = { "Ambush", "Cheap Shot", "Garrote" }, right = 1 } },
    { id = "rogue_poisons", topic = "class", class = "ROGUE", level = 20, title = "Poisons",
      pages = {
        "Around level 20 a rogue class quest teaches poisons. A poison goes on a weapon and adds damage, or slows or weakens the target.",
        "You make poisons yourself from what poison vendors sell, and your poison skill rises as you make them.",
        "Put a poison on each weapon before you head out. They wear off after a number of hits, or after a while.",
      },
      check = { q = "Where does a poison go?", a = { "On a weapon", "On your armor", "In your quiver" }, right = 1 } },
    { id = "mage_food", topic = "class", class = "MAGE", level = 4, title = "Conjured food and water",
      spells = { "Conjure Water", "Conjure Food" },
      pages = {
        "Mages make their own water and food. Conjure some before you set out and you'll never pay for drinks.",
        "Conjured food and water vanish if you stay logged out for a while, so make fresh ones when you come back.",
        "Your group will be glad of it too: hand out water before a dungeon.",
      },
      check = { q = "What happens to conjured water if you log out for a while?", a = { "It vanishes", "It doubles", "It turns into food" }, right = 1 } },
    { id = "mage_control", topic = "class", class = "MAGE", level = 8, title = "Keeping enemies away",
      spells = { "Frost Nova", "Polymorph", "Blink" },
      pages = {
        "Frost Nova freezes enemies near you in place. Step away and keep casting while they're stuck.",
        "Polymorph turns one humanoid or beast into a sheep for a while. Any damage breaks it, so keep your other spells off it.",
        "Blink jumps you forward and frees you from stuns and roots: your way out when a fight goes wrong.",
      },
      check = { q = "What breaks Polymorph?", a = { "Any damage to the target", "Walking away", "Nothing until it ends" }, right = 1 } },
    { id = "priest_shield", topic = "class", class = "PRIEST", level = 6, title = "Shield, heal, wand",
      spells = { "Power Word: Shield", "Renew", "Lesser Heal" },
      pages = {
        "Power Word: Shield soaks up damage. After it, the same target can't be shielded again for a little while (Weakened Soul).",
        "Shield yourself before a pull, then use Renew and your healing spells only when you need them.",
        "A wand costs no mana. Use it to finish fights and keep your mana for healing.",
      },
      check = { q = "Why can't you shield the same target again right away?", a = { "Weakened Soul", "You're out of rage", "Shields last an hour" }, right = 1 } },
    { id = "priest_shadow", topic = "class", class = "PRIEST", level = 10, title = "Fighting alone as a priest",
      spells = { "Shadow Word: Pain", "Mind Blast", "Psychic Scream", "Fade" },
      pages = {
        "Shadow Word: Pain hurts over time and Mind Blast hits hard at once. Together they finish most enemies when you're alone.",
        "Psychic Scream makes enemies near you run in fear for a few seconds. Use it when too many are on you, but runners can bring friends.",
        "Fade makes enemies care less about you for a short time: a help in groups, little use alone.",
      },
      check = { q = "What does Psychic Scream do?", a = { "Makes enemies near you run in fear", "Heals you", "Silences one enemy" }, right = 1 } },
    { id = "warlock_demons", topic = "class", class = "WARLOCK", level = 1, title = "Your demons",
      spells = { "Summon Imp", "Summon Voidwalker", "Summon Succubus", "Summon Felhunter", "Health Funnel", "Life Tap" },
      pages = {
        "Warlocks fight with a demon at their side. The Imp comes first; class quests bring the Voidwalker, then the Succubus and the Felhunter.",
        "The Voidwalker takes the hits while you cast. Send it in first so enemies stay on it.",
        "Health Funnel gives your demon some of your health, and Life Tap turns your health into mana. Eat to get the health back.",
      },
      check = { q = "Which demon is best at taking hits?", a = { "The Voidwalker", "The Imp", "The Succubus" }, right = 1 } },
    { id = "warlock_dots", topic = "class", class = "WARLOCK", level = 4, title = "Damage over time",
      spells = { "Corruption", "Curse of Agony", "Immolate", "Drain Life", "Fear" },
      pages = {
        "Your damage-over-time spells keep working while you do something else. Put them on, then drain or use your wand.",
        "Drain Life heals you as it hurts the enemy, so you can take more fights without stopping.",
        "Fear sends one enemy running for a while. Damage can break it, and a running enemy can bring friends.",
      },
      check = { q = "What does Drain Life do besides damage?", a = { "Heals you", "Makes a soul shard", "Summons a demon" }, right = 1 } },
    { id = "hunter_pet", topic = "class", class = "HUNTER", level = 10, title = "Your pet",
      spells = { "Mend Pet" },
      pages = {
        "Around level 10 a class quest teaches you to tame a beast. Your pet fights at your side and takes the hits.",
        "Let your pet get the enemy's attention first, then shoot. If the enemy turns on you, give your pet a moment to win it back.",
        "Pets learn abilities from the beasts you tame and from pet trainers in the big towns.",
      },
      check = { q = "How does a pet learn new abilities?", a = { "From beasts you tame and pet trainers", "Only from your class trainer", "It never does" }, right = 1 } },
    { id = "hunter_range", topic = "class", class = "HUNTER", level = 1, title = "Range and aspects",
      spells = { "Auto Shot", "Raptor Strike", "Wing Clip", "Aspect of the Monkey", "Aspect of the Hawk", "Aspect of the Cheetah" },
      pages = {
        "Your shots need some room: right next to an enemy you can only use melee attacks like Raptor Strike and Wing Clip.",
        "Wing Clip slows an enemy so you can step back to shooting range.",
        "Aspects change how you fight: Monkey for dodging up close, Hawk for stronger shots, Cheetah for running between fights. Cheetah dazes you when you're hit.",
      },
      check = { q = "What can you use when an enemy is right next to you?", a = { "Melee attacks like Raptor Strike", "Only Auto Shot", "Nothing" }, right = 1 } },
    { id = "paladin_seals", topic = "class", class = "PALADIN", level = 4, title = "Seals, auras and blessings",
      spells = { "Seal of Righteousness", "Judgement", "Seal of the Crusader", "Devotion Aura", "Blessing of Might" },
      pages = {
        "A seal on you adds something to your weapon hits. Only one seal can be on you at a time.",
        "Judgement releases your seal on the enemy for an extra effect, and the seal is used up. Put a new one on after.",
        "Your aura helps everyone in your party near you, and a blessing lasts a few minutes. Keep one of each up.",
      },
      check = { q = "What happens to your seal when you use Judgement?", a = { "It is used up", "It doubles", "Nothing" }, right = 1 } },
    { id = "shaman_totems", topic = "class", class = "SHAMAN", level = 4, title = "Totems",
      spells = { "Stoneskin Totem", "Searing Totem", "Strength of Earth Totem", "Stoneclaw Totem" },
      pages = {
        "Totems help your party or hurt enemies near them. Each element needs its totem in your bags, given by a class quest: earth first, then fire, water and air.",
        "You can have one totem of each element down at a time. They stay where you put them, so put them down again when you move on.",
        "Enemies can break totems. Put them down where the fight will be.",
      },
      check = { q = "How many totems of one element can you have down at once?", a = { "One", "Two", "As many as you like" }, right = 1 } },
    { id = "shaman_shocks", topic = "class", class = "SHAMAN", level = 4, title = "Shocks and shields",
      spells = { "Earth Shock", "Flame Shock", "Frost Shock", "Lightning Shield" },
      pages = {
        "Earth, Flame and Frost Shock share one cooldown: use one, and the others wait too.",
        "Earth Shock also stops a spell being cast. Keep it for casters when you can.",
        "Lightning Shield hits back whenever something hits you. Keep it up while you fight.",
      },
      check = { q = "What does using Flame Shock do to Earth Shock?", a = { "It has to wait for the shared cooldown", "Nothing", "It makes it stronger" }, right = 1 } },
    { id = "druid_forms", topic = "class", class = "DRUID", level = 10, title = "Choosing a form",
      spells = { "Bear Form", "Cat Form", "Travel Form", "Healing Touch" },
      pages = {
        "Druids learn forms as they level: Bear Form from a class quest first, Cat Form and Travel Form later from your trainer.",
        "Bear Form takes hits well, Cat Form deals damage, and your own form heals and casts.",
        "After a fight, heal up in your own form and drink, rather than waiting.",
      },
      check = { q = "Which form takes hits best?", a = { "Bear Form", "Cat Form", "Travel Form" }, right = 1 } },

    -- Survival (8178) -----------------------------------------------------------
    { id = "survival_pulls", topic = "survival", level = 1, title = "One fight at a time",
      pages = {
        "Fight one enemy at a time when you can. Watch for enemies walking near you before you start.",
        "Enemies that run away at low health can bring friends back. Finish them quickly, or slow them.",
        "Enemies well above your level hit harder and are hard to hit. A red level number, or a skull, means stay away.",
      },
      check = { q = "What can an enemy that runs away do?", a = { "Bring friends back", "Heal you", "Nothing at all" }, right = 1 } },
    { id = "survival_recover", topic = "survival", level = 1, title = "Staying healthy",
      pages = {
        "Eat and drink between fights. Starting a fight already hurt is the most common way to die.",
        "First Aid bandages heal a lot quickly. After one, you wait about a minute before you can bandage again.",
        "If a fight goes wrong, run back the way you came: that path is already clear.",
      },
      check = { q = "How long do you wait between bandages?", a = { "About a minute", "Five minutes", "No wait at all" }, right = 1 } },

    -- Dungeon roles (8179) ------------------------------------------------------
    { id = "role_tank", topic = "role", role = "tank", level = 15, title = "Tanking",
      pages = {
        "The tank keeps the enemies' attention, so they hit the tank and not the healer or the damage dealers.",
        "Pull when the group is ready, and bring enemies to where the group stands. Hit every enemy a few times so they stay on you.",
        "Mark targets so everyone knows which to kill first, and which to keep asleep or trapped.",
      },
      check = { q = "Whose job is it to keep the enemies' attention?", a = { "The tank's", "The healer's", "Everyone's" }, right = 1 } },
    { id = "role_healer", topic = "role", role = "healer", level = 15, title = "Healing a group",
      pages = {
        "The healer keeps the group alive, the tank above all. Stand where you can see the tank, out of the fight.",
        "Healing angers enemies too. Let the tank hit a few times before your first big heal.",
        "Watch your mana. Tell the group when you need to drink, and drink between pulls.",
      },
      check = { q = "Why wait a moment before the first heal?", a = { "Healing draws the enemies' attention", "Heals are weaker at first", "It saves rage" }, right = 1 } },
    { id = "role_damage", topic = "role", role = "damage", level = 15, title = "Dealing damage in a group",
      pages = {
        "Damage dealers kill the enemies. Attack the tank's target, and wait a moment after the pull so it stays on the tank.",
        "If an enemy turns on you, stop hitting it for a moment, or bring it back to the tank.",
        "Use your crowd control when the group asks: Polymorph, Sap, traps and Shackle Undead keep extra enemies out of the fight.",
      },
      check = { q = "Which enemy do you attack first?", a = { "The tank's target", "The one nearest you", "The healer's target" }, right = 1 } },
}

for _, def in ipairs(LESSONS) do E:RegisterClassLesson(def) end
