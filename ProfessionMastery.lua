-- AetherGuide/ProfessionMastery.lua
-- 8.1 Mastery, phase 07 (professions), first part. Built on the recipe
-- collection (RecipeCollection.lua), where recipes come from
-- (RecipeSources.lua), the profession plan (ProfessionPlan.lua) and the
-- Professions pack's data (ProfessionData.lua). Nothing here names a
-- recipe of its own: every recipe, vendor and material comes from the pack
-- at runtime, and what you know from your own profession window.
--
--   * Mastery tree (8061): a profession as its four ranks, each with the
--     recipes in its band (known of all, how many you can learn now), where
--     you are, the specializations the pack's guides offer, and the next
--     goal. /ag workshop mastery <profession>.
--   * Profession guide (8066): how professions work, in plain words (ranks,
--     recipe colours, primary and secondary professions, where recipes come
--     from, limited stock, gathering, specializations, cooldowns), and one
--     page per profession made from the pack's data. Also in the Knowledge
--     Center search. /ag workshop guide [topic or profession]. Packs may add
--     entries: RegisterProfessionData{ knowledge = { { id, title, text, profession } } }.
--   * What it takes (8069): the prerequisites of an advanced step. For a
--     recipe: the skill (and the rank to train for it), learning it, and each
--     material, with the recipes that make the materials and the professions
--     they belong to, down a few levels; done parts are marked. For a whole
--     profession: its ranks in order, the specializations and the other
--     professions its recipes lean on. /ag workshop needs <profession> [recipe].
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local WS, PD, RC = E.Workshop, E.ProfData, E.RecipeCollection
if not (WS and PD and RC and WS.AddCommand) then return end

local PMX = {}
E.ProfMastery = PMX

PMX.DEPTH = 3          -- materials made from materials: this many levels at most
PMX.TIERS = {
    { rank = "Apprentice", from = 1, upto = 75 },
    { rank = "Journeyman", from = 75, upto = 150 },
    { rank = "Expert", from = 150, upto = 225 },
    { rank = "Artisan", from = 225, upto = 300 },
}
PD.data.knowledge = PD.data.knowledge or {}

local Row, Say = WS.Row, WS.Say
local Plain = E.Plain

---------------------------------------------------------------------------
-- Shared helpers (the other 8.1 profession files use them too)
---------------------------------------------------------------------------
function PMX.Faction() return UnitFactionGroup and Plain(UnitFactionGroup("player")) or nil end
function PMX.Level() return UnitLevel and tonumber(Plain(UnitLevel("player"))) or nil end

function PMX.Skill(prof)
    local PP = E.ProfessionPlan
    if PP and PP.Skill then
        local ok, s, cap = pcall(PP.Skill, PP, prof)
        if ok then return s, cap end
    end
    return nil
end

-- The professions you have that the pack's data knows, by name.
function PMX.Mine()
    local B, out, seen = E.Branches, {}, {}
    if not (B and B.ReadProfessions) then return out end
    local ok, list = pcall(B.ReadProfessions, B)
    if not ok or type(list) ~= "table" then return out end
    for lower in pairs(list) do
        local prof = RC.ProfName(PD.data, lower)
        if prof and not seen[prof] then seen[prof] = true; out[#out + 1] = prof end
    end
    table.sort(out)
    return out
end

-- A profession from what you type, or the only one you have.
function PMX.ProfFrom(text)
    local prof = RC.ProfName(PD.data, text)
    if prof then return prof end
    if tostring(text or ""):match("%S") then return nil end
    local mine = PMX.Mine()
    return #mine == 1 and mine[1] or nil
end

function PMX.NeedPack()
    if PD.Ensure and PD:Ensure() then return false end
    Say(L["This needs the Professions pack's recipe data."])
    return true
end

-- Show a page in the activity center, or print its rows in chat.
function PMX.Show(page, build)
    if WS:Open(page) then return end
    local rows = {}
    build(rows)
    for i, r in ipairs(rows) do
        if i == 1 then Say(r.text) else AetherGuide.Out("  " .. tostring(r.text)) end
    end
end

-- The tier (rank) a skill falls in. Pure.
function PMX.TierOf(skill)
    for i, t in ipairs(PMX.TIERS) do
        if skill < t.upto or i == #PMX.TIERS then return i, t end
    end
end

-- The rank you need for a skill: the first whose top reaches it. Pure.
function PMX.RankFor(skill)
    for _, t in ipairs(PMX.TIERS) do if skill <= t.upto then return t end end
    return PMX.TIERS[#PMX.TIERS]
end

---------------------------------------------------------------------------
-- Mastery tree (8061). Pure on its inputs.
---------------------------------------------------------------------------

-- { prof, skill, cap, tiers = { { rank, from, upto, known, total, now,
-- reached, here, nextRecipe } }, specs, seen, goal = { kind, text } }.
-- rec: what your window showed; specs: PP:Specs(prof).
function PMX.Tree(data, prof, rec, skill, cap, faction, specs)
    local c = RC.Collection(data, prof, rec, skill, faction)
    local all = RC.All(data, prof)
    local out = { prof = prof, skill = skill, cap = cap, tiers = {}, specs = specs or {}, seen = c.seen,
        known = c.known, total = c.total }
    local hereIdx = skill and PMX.TierOf(skill) or nil
    for i, t in ipairs(PMX.TIERS) do
        local tier = { rank = t.rank, from = t.from, upto = t.upto, known = 0, total = 0, now = 0 }
        for _, r in ipairs(all) do
            local s = r.skill or 1
            if s >= t.from and (s < t.upto or (i == #PMX.TIERS and s <= t.upto)) then
                tier.total = tier.total + 1
                if RC.IsKnown(rec, r) then tier.known = tier.known + 1
                elseif skill and s <= skill then
                    tier.now = tier.now + 1
                    tier.nextRecipe = tier.nextRecipe or r
                end
            end
        end
        if skill then
            tier.reached = skill >= t.upto
            tier.here = i == hereIdx and not tier.reached
            tier.trained = cap and cap >= t.upto or nil
        end
        out.tiers[#out.tiers + 1] = tier
    end
    -- The next goal: train, learn what you can, or climb.
    local now = 0
    for _, t in ipairs(out.tiers) do now = now + t.now end
    if not skill then
        out.goal = { kind = "learn", text = (L["Learn %s at a trainer to start."]):format(L[prof] or prof) }
    elseif cap and skill >= cap and cap < 300 then
        local nextRank = PMX.RankFor(cap + 1)
        out.goal = { kind = "train", text = (L["Train %s: your skill is at the most your rank allows (%d)."]):format(L[nextRank.rank] or nextRank.rank, cap) }
    elseif now > 0 then
        out.goal = { kind = "collect", text = (L["Learn the %d recipes you can learn now: /ag collection %s"]):format(now, prof:lower()) }
    elseif skill < 300 then
        local PP = E.ProfessionPlan
        local m = PP and PP.NextMilestone and PP.NextMilestone(skill) or nil
        out.goal = { kind = "climb", text = m and (L["Reach %d (%d to go): /ag nextcraft %s"]):format(m, m - skill, prof:lower()) or nil }
    else
        out.goal = { kind = "master", text = (L["You know every %s recipe in the data."]):format(L[prof] or prof) }
    end
    return out
end

-- The tree as text lines. Pure but for names.
function PMX.TreeLines(t)
    local out = {}
    local head = (L["%s mastery"]):format(L[t.prof] or t.prof)
    if t.skill then head = head .. " " .. (L["(you're at %d)"]):format(t.skill) end
    out[#out + 1] = head
    if not t.seen then out[#out + 1] = L["Open your profession window once so the recipes you know are marked."] end
    local RA = E.RecipeAtlas
    for i, tier in ipairs(t.tiers) do
        local mark = tier.reached and "[x]" or (tier.here and "[>]" or "[ ]")
        local bar = RA and RA.Bar and RA.Bar(tier.known, tier.total) or ""
        local line = ("%s %s %d-%d %s %d/%d"):format(mark, L[tier.rank] or tier.rank, tier.from, tier.upto, bar, tier.known, tier.total)
        if tier.now > 0 then line = line .. ", " .. (L["%d you can learn now"]):format(tier.now) end
        out[#out + 1] = (i > 1 and "  " or "") .. ("  "):rep(math.max(i - 2, 0)) .. (i > 1 and "`- " or "") .. line
        if tier.here and tier.nextRecipe then
            out[#out + 1] = ("  "):rep(i + 1) .. (L["next to learn: %s"]):format(RC.RecipeText(tier.nextRecipe))
        end
    end
    if #t.specs > 0 then
        out[#out + 1] = ("  "):rep(#t.tiers) .. "`- " .. L["Specializations (you can have one):"]
        for _, s in ipairs(t.specs) do
            local line = tostring(s.text)
            if s.level then line = line .. " - " .. (L["level %d"]):format(s.level) end
            out[#out + 1] = ("  "):rep(#t.tiers + 2) .. line
        end
    end
    if t.goal and t.goal.text then out[#out + 1] = (L["Next goal: %s"]):format(t.goal.text) end
    return out
end

function PMX:TreeFor(prof)
    local skill, cap = PMX.Skill(prof)
    local PP = E.ProfessionPlan
    local specs = PP and PP.Specs and PP:Specs(prof) or {}
    return PMX.Tree(PD.data, prof, RC.Known()[prof], skill, cap, PMX.Faction(), specs)
end

---------------------------------------------------------------------------
-- What it takes (8069). Pure on its inputs.
---------------------------------------------------------------------------

-- The pack's recipes by what they make: { [item] = { spell, r } }. Pure.
function PMX.MadeBy(data)
    local out = {}
    for spell, r in pairs(data.recipes or {}) do
        if type(r) == "table" and r.makes and (not out[r.makes] or spell < out[r.makes].spell) then
            out[r.makes] = { spell = spell, r = r }
        end
    end
    return out
end

-- The prerequisites of one recipe, as a tree of { text, done, children }.
-- st = { skill, cap, rec (window record), have(id), faction, gather(name) }.
function PMX.RecipeNeeds(data, spell, st, madeBy, depth, seen)
    madeBy = madeBy or PMX.MadeBy(data)
    depth, seen = depth or 0, seen or {}
    local r = data.recipes and data.recipes[spell]
    local RS = E.RecipeSources
    local sources, info = {}, nil
    if RS then sources, info = RS.Sources(data, spell, nil, st.faction) end
    local prof = (r and r.profession) or (info and info.profession) or "?"
    local need = (r and r.from) or (info and info.skill) or 1
    local name = (r and r.name) or ("#" .. tostring(spell))
    local node = { text = (L["%s (%s %d)"]):format(name, L[prof] or prof, need), children = {} }
    local mine = depth == 0 or st.profs == nil or st.profs[prof]
    -- The skill, and the rank it needs.
    local skill = depth == 0 and st.skill or (st.skillOf and st.skillOf(prof)) or nil
    local sk = { text = (L["%s skill %d"]):format(L[prof] or prof, need), done = skill ~= nil and skill >= need, children = {} }
    node.children[#node.children + 1] = sk
    if need > 1 then
        local rank = PMX.RankFor(need)
        local cap = depth == 0 and st.cap or nil
        sk.children[#sk.children + 1] = { text = (L["train %s (up to %d)"]):format(L[rank.rank] or rank.rank, rank.upto),
            done = (cap and cap >= rank.upto) or (rank.from == 1 and skill ~= nil) or nil }
    end
    -- Learning it.
    local known = depth == 0 and st.rec and RC.IsKnown(st.rec, { spell = spell, name = name }) or false
    local learn = { text = L["learn the recipe"], done = known == true, children = {} }
    if not known and RS then
        local n = 0
        for _, s in ipairs(sources) do
            if not s.other then
                n = n + 1
                if n > 2 then break end
                learn.children[#learn.children + 1] = { text = RS.Text(s) }
            end
        end
    end
    if depth == 0 or not mine then node.children[#node.children + 1] = learn end
    -- Materials, and what makes them.
    seen[spell] = true
    for _, it in ipairs(r and r.reagents or {}) do
        local id, count = it[1], it[2]
        local have = st.have and st.have(id) or 0
        local m = { text = ("%s x%d"):format(WS.Name(id), count), done = depth == 0 and have >= count or nil, children = {} }
        if depth == 0 and have > 0 and have < count then m.text = m.text .. " " .. (L["(you have %d)"]):format(have) end
        local maker = madeBy[id]
        if maker and not seen[maker.spell] and depth + 1 < PMX.DEPTH and not m.done then
            local sub = PMX.RecipeNeeds(data, maker.spell, st, madeBy, depth + 1, seen)
            sub.text = (L["made with %s"]):format(sub.text)
            m.children[#m.children + 1] = sub
            m.madeBy = maker.r.profession
        elseif not m.done then
            local gather = st.gather and st.gather(WS.Name(id))
            local src = PD.SourceText(data.sources and data.sources[id], data.npcs, st.faction)
            if gather then m.children[#m.children + 1] = { text = (L["gather: %s"]):format(gather) } end
            if src then m.children[#m.children + 1] = { text = src } end
        end
        node.children[#node.children + 1] = m
    end
    seen[spell] = nil
    return node
end

-- A tree as indented lines with [x] / [ ] marks. Pure.
function PMX.NeedLines(node, out, depth)
    out, depth = out or {}, depth or 0
    local mark = node.done == true and "[x] " or (node.done == false and "[ ] " or "")
    out[#out + 1] = ("  "):rep(depth) .. mark .. node.text
    for _, c in ipairs(node.children or {}) do PMX.NeedLines(c, out, depth + 1) end
    return out
end

-- A whole profession's graph: { ranks = { {rank, from, upto} }, specs,
-- leans = { { prof, recipes } } (other professions whose recipes make what
-- this one's recipes take), gathered = { [gatherProf] = n } }. Pure.
function PMX.ProfessionGraph(data, prof, specs, pairsCount)
    local madeBy = PMX.MadeBy(data)
    local leans, count = {}, {}
    for _, r in pairs(data.recipes or {}) do
        if type(r) == "table" and r.profession == prof then
            local seen = {}
            for _, it in ipairs(r.reagents or {}) do
                local m = madeBy[it[1]]
                local other = m and m.r.profession
                if other and other ~= prof and not seen[other] then
                    seen[other] = true
                    count[other] = (count[other] or 0) + 1
                end
            end
        end
    end
    for p, n in pairs(count) do leans[#leans + 1] = { prof = p, recipes = n } end
    table.sort(leans, function(a, b) if a.recipes ~= b.recipes then return a.recipes > b.recipes end return a.prof < b.prof end)
    return { prof = prof, ranks = PMX.TIERS, specs = specs or {}, leans = leans, gathered = pairsCount or {} }
end

function PMX.GraphLines(g, skill, cap)
    local out = { (L["What %s's advanced steps need"]):format(L[g.prof] or g.prof) }
    for i, t in ipairs(g.ranks) do
        local done = skill and skill >= t.upto
        local trained = cap and cap >= t.upto
        local line = ("%s%s %s: %s"):format(("  "):rep(i - 1), done and "[x]" or "[ ]", L[t.rank] or t.rank,
            i == 1 and (L["learn it at a trainer; skill up to %d"]):format(t.upto)
            or (L["needs skill %d and training; skill up to %d"]):format(t.from, t.upto))
        if trained and not done then line = line .. " " .. L["(trained)"] end
        out[#out + 1] = line
    end
    if #g.specs > 0 then
        out[#out + 1] = L["Specializations (choose one):"]
        for _, s in ipairs(g.specs) do
            local bits = { tostring(s.text) }
            if s.level then bits[#bits + 1] = (L["level %d"]):format(s.level) end
            local q = s.quest and E.QuestTitle and E:QuestTitle(s.quest) or nil
            if q then bits[#bits + 1] = (L["starts with %s"]):format(q) end
            out[#out + 1] = "  " .. table.concat(bits, ", ")
        end
    end
    if #g.leans > 0 then
        out[#out + 1] = L["Recipes that take things other professions make:"]
        for _, x in ipairs(g.leans) do
            out[#out + 1] = "  " .. (L["%s: %d recipes"]):format(L[x.prof] or x.prof, x.recipes)
        end
    end
    local gl = {}
    for k, n in pairs(g.gathered) do gl[#gl + 1] = (L["%s (%d recipe materials)"]):format(L[k] or k, n) end
    table.sort(gl)
    if #gl > 0 then out[#out + 1] = (L["Gathered materials come from: %s"]):format(table.concat(gl, ", ")) end
    return out
end

local function LiveState(prof)
    local skill, cap = PMX.Skill(prof)
    local mineSet = {}
    for _, p in ipairs(PMX.Mine()) do mineSet[p] = true end
    return {
        skill = skill, cap = cap, rec = RC.Known()[prof], have = WS.Have, faction = PMX.Faction(), profs = mineSet,
        skillOf = function(p) return (PMX.Skill(p)) end,
        gather = function(name) return WS.NodeFor(name, PD.data.nodes) end,
    }
end

-- "<recipe words>" within a profession: the pack recipe's spell, or nil.
function PMX.FindRecipe(data, prof, words)
    local RS = E.RecipeSources
    if not (RS and tostring(words or ""):match("%S")) then return nil end
    for _, x in ipairs(RS.Find(data, words)) do
        local r = x.spell and data.recipes and data.recipes[x.spell]
        if r and (not prof or r.profession == prof) then return x.spell end
    end
    return nil
end

function PMX:NeedsRows(arg, rows)
    local profText, words = tostring(arg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local prof = PMX.ProfFrom(profText)
    if not prof then
        -- "/ag workshop needs <recipe>" with no profession first.
        local spell = PMX.FindRecipe(PD.data, nil, arg)
        if spell then prof, words = PD.data.recipes[spell].profession, arg end
    end
    if not prof then Row(rows, L["Type a profession, and a recipe if you like: /ag workshop needs tailoring silk bag"]); return end
    if words ~= "" then
        local spell = PMX.FindRecipe(PD.data, prof, words)
        if not spell then Row(rows, (L["No %s recipe called \"%s\" in the data."]):format(L[prof] or prof, words)); return end
        local tree = PMX.RecipeNeeds(PD.data, spell, LiveState(prof))
        for i, line in ipairs(PMX.NeedLines(tree)) do Row(rows, i == 1 and (L["What %s takes:"]):format(line) or line) end
        return
    end
    local PP = E.ProfessionPlan
    local g = PMX.ProfessionGraph(PD.data, prof, PP and PP.Specs and PP:Specs(prof) or {}, PP and PP.Pairs and PP:Pairs(prof) or {})
    local skill, cap = PMX.Skill(prof)
    for _, line in ipairs(PMX.GraphLines(g, skill, cap)) do Row(rows, line) end
end

---------------------------------------------------------------------------
-- Profession guide (8066): plain words, plus pages made from the pack.
---------------------------------------------------------------------------
PMX.TOPICS = {
    { id = "ranks", title = L["Profession ranks"], words = "rank apprentice journeyman expert artisan train trainer cap 75 150 225 300",
        text = L["Each profession has four ranks: Apprentice, Journeyman, Expert and Artisan. They let your skill go up to 75, 150, 225 and 300. When your skill reaches the most your rank allows, learn the next rank (from a trainer for most professions; a few ranks come from a book or a quest instead)."] },
    { id = "colours", title = L["Recipe colours and skill points"], words = "colour color orange yellow green grey gray skill point skillup",
        text = L["A recipe's colour in your profession window says how likely it is to raise your skill: orange always does, yellow usually does, green only now and then, and grey never. As your skill rises, a recipe goes from orange to yellow to green to grey. AetherGuide's plans count a point a craft early in a recipe's range and about half a point later: an estimate."] },
    { id = "primary", title = L["Primary and secondary professions"], words = "primary secondary two cooking first aid fishing learn unlearn",
        text = L["You can have two primary professions, such as Tailoring, Mining or Alchemy. Cooking, First Aid and Fishing are secondary professions: any character can learn all three as well."] },
    { id = "sources", title = L["Where recipes come from"], words = "recipe pattern plans schematic formula source vendor drop quest trainer learn",
        text = L["Trainers teach most recipes as your skill rises. The rest come from recipe items: sold by vendors, dropped by monsters or given by quests. Using a recipe item teaches it once your skill is high enough. /ag collection and /ag recipe say where each one comes from."] },
    { id = "stock", title = L["Recipes in limited stock"], words = "limited stock restock sold out vendor rare",
        text = L["Some vendors only have a few of a recipe. When it's bought, it comes back after a while. With \"Note limited-stock recipes\" on (Settings, Professions), AetherGuide notes what you see at those vendors so you learn how often it's there: /ag workshop stock."] },
    { id = "gathering", title = L["Gathering and crafting"], words = "gather mining herbalism skinning ore herb leather cloth dust partner",
        text = L["Mining, Herbalism and Skinning gather what crafters use: Blacksmithing and Engineering take metal from Mining, Alchemy takes herbs, and Leatherworking takes leather and hides from Skinning. Tailoring uses cloth that drops from monsters, and Enchanting uses what you get from disenchanting magic items. /ag pairs <profession> says which gathering profession fits."] },
    { id = "specs", title = L["Specializations"], words = "specialization specialisation specialize choose one weaponsmith armorsmith",
        text = L["Some professions let you choose a specialization at high skill. You can only have one per profession, so read what each offers first: /ag specs <profession>."] },
    { id = "cooldowns", title = L["Crafts with a cooldown"], words = "cooldown transmute mooncloth once wait",
        text = L["Some crafts can only be made once in a while, such as alchemy transmutes and Mooncloth. /ag cooldowns shows when each of your characters can make them again."] },
    { id = "alts", title = L["Materials across your characters"], words = "alt alts mail bank character characters share",
        text = L["Your characters on the same realm and side can mail each other materials. AetherGuide counts what each one held the last time you logged in on it (and opened the bank). /ag workshop alts says who should mail what to whom."] },
}

-- Facts about one profession, from the pack's data: lines. Pure on its inputs.
function PMX.ProfessionFacts(data, prof, faction, specs, pairsCount)
    local c = RC.Collection(data, prof, nil, nil, faction)
    local out = {}
    out[#out + 1] = (L["%d recipes in the data: %s."]):format(c.total, RC.KindsText(c.kinds))
    local ranks = {}
    for _, t in ipairs(PMX.TIERS) do ranks[#ranks + 1] = ("%s %d-%d"):format(L[t.rank] or t.rank, t.from, t.upto) end
    out[#out + 1] = (L["Ranks: %s."]):format(table.concat(ranks, ", "))
    if specs and #specs > 0 then
        local names = {}
        for _, s in ipairs(specs) do names[#names + 1] = tostring(s.text) end
        out[#out + 1] = (L["Specializations (one only): %s."]):format(table.concat(names, ", "))
    end
    local gl = {}
    for k, n in pairs(pairsCount or {}) do gl[#gl + 1] = { k = k, n = n } end
    table.sort(gl, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.k < b.k end)
    if gl[1] then out[#out + 1] = (L["Works well with %s."]):format(L[gl[1].k] or gl[1].k) end
    for _, k in ipairs(data.knowledge or {}) do
        if type(k) == "table" and k.profession == prof and type(k.text) == "string" then out[#out + 1] = k.text end
    end
    return out
end

-- Every entry: { id, title, lines } for topics, pack entries and professions.
function PMX.Entries(data, faction)
    local out = {}
    for _, t in ipairs(PMX.TOPICS) do out[#out + 1] = { id = t.id, title = t.title, words = t.words, lines = { t.text } } end
    for i, k in ipairs(data.knowledge or {}) do
        if type(k) == "table" and type(k.title) == "string" and type(k.text) == "string" and not k.profession then
            out[#out + 1] = { id = "pack:" .. tostring(k.id or i), title = k.title, words = k.words, lines = { k.text } }
        end
    end
    local RA = E.RecipeAtlas
    local PP = E.ProfessionPlan
    for _, prof in ipairs(RA and RA.Professions and RA.Professions(data) or {}) do
        out[#out + 1] = { id = "prof:" .. prof, title = (L["%s, in short"]):format(L[prof] or prof), words = prof:lower(), prof = prof,
            lines = function()
                return PMX.ProfessionFacts(data, prof, faction, PP and PP.Specs and PP:Specs(prof) or {}, PP and PP.Pairs and PP:Pairs(prof) or {})
            end }
    end
    return out
end

function PMX.EntryLines(e)
    if type(e.lines) == "function" then
        local ok, lines = pcall(e.lines)
        return ok and lines or {}
    end
    return e.lines or {}
end

-- Entries matching words (title, words or text). Pure on the list.
function PMX.Search(entries, query)
    query = tostring(query or ""):lower():match("^%s*(.-)%s*$")
    local out = {}
    for _, e in ipairs(entries) do
        local hay = (tostring(e.title) .. " " .. tostring(e.words or "") .. " " .. tostring(e.id)):lower()
        if query == "" or hay:find(query, 1, true) then out[#out + 1] = e end
    end
    if #out == 0 and query ~= "" then
        for _, e in ipairs(entries) do
            if type(e.lines) == "table" and table.concat(e.lines, " "):lower():find(query, 1, true) then out[#out + 1] = e end
        end
    end
    return out
end

local function Entries() return PMX.Entries(PD.data, PMX.Faction()) end

function PMX:GuideRows(arg, rows)
    local list = Entries()
    arg = tostring(arg or ""):match("^%s*(.-)%s*$")
    local exact
    for _, e in ipairs(list) do if e.id == arg then exact = e end end
    local found = exact and { exact } or PMX.Search(list, arg)
    if arg == "" or #found > 1 then
        Row(rows, arg == "" and L["How professions work:"] or (L["Profession guide entries for \"%s\":"]):format(arg))
        for _, e in ipairs(found) do
            local id = e.id
            Row(rows, "  " .. e.title, function() WS:Open("profguide:" .. id) end, PMX.EntryLines(e)[1])
        end
        return
    end
    if #found == 0 then Row(rows, (L["Nothing in the profession guide about \"%s\"."]):format(arg)); return end
    Row(rows, found[1].title)
    for _, line in ipairs(PMX.EntryLines(found[1])) do Row(rows, line) end
end

if E.RegisterKnowledgeProvider then
    E:RegisterKnowledgeProvider("profguide", {
        search = function(query, limit)
            local out = {}
            for _, e in ipairs(PMX.Search(Entries(), query)) do
                out[#out + 1] = { id = e.id, title = e.title, detail = PMX.EntryLines(e)[1], command = "/ag workshop guide " .. e.id }
                if #out >= (limit or 20) then break end
            end
            return out
        end,
        inspect = function(id)
            for _, e in ipairs(Entries()) do
                if e.id == id then
                    local lines = { e.title }
                    for _, l in ipairs(PMX.EntryLines(e)) do lines[#lines + 1] = l end
                    return lines
                end
            end
            return nil
        end,
    })
end

---------------------------------------------------------------------------
-- Pages and words
---------------------------------------------------------------------------
local function Back(rows) Row(rows, L["‹ Profession workshop"], function() WS:Open("workshop") end) end

function PMX:MasteryRows(arg, rows)
    local prof = PMX.ProfFrom(arg)
    if not prof then
        local mine = PMX.Mine()
        if #mine == 0 then Row(rows, L["Type a profession: /ag workshop mastery tailoring"]); return end
        Row(rows, L["Your professions' mastery trees:"])
        for _, p in ipairs(mine) do
            local t = PMX:TreeFor(p)
            local name = p
            Row(rows, ("  %s: %d/%d"):format(L[p] or p, t.known, t.total) .. (t.goal and t.goal.text and (" - " .. t.goal.text) or ""),
                function() WS:Open("mastery:" .. name) end)
        end
        return
    end
    for _, line in ipairs(PMX.TreeLines(PMX:TreeFor(prof))) do Row(rows, line) end
    local name = prof
    Row(rows, L["What its advanced steps need"], function() WS:Open("profneeds:" .. name) end)
end

WS:AddPage("mastery", function(arg, rows)
    Back(rows)
    if PD:Ensure() then PMX:MasteryRows(arg, rows) else Row(rows, L["This needs the Professions pack's recipe data."]) end
end)
WS:AddPage("profneeds", function(arg, rows)
    Back(rows)
    if PD:Ensure() then PMX:NeedsRows(arg, rows) else Row(rows, L["This needs the Professions pack's recipe data."]) end
end)
WS:AddPage("profguide", function(arg, rows)
    Back(rows)
    PMX:GuideRows(arg, rows)
end)

WS:AddHomeRows(function(rows, open)
    Row(rows, L["Mastery trees: your professions rank by rank"], function() open("mastery:") end)
    Row(rows, L["How professions work"], function() open("profguide:") end)
end)
WS:AddSkillRows(function(prof, rows, open)
    if not next(PD.packs) then return end
    Row(rows, L["Mastery tree"], function() open("mastery:" .. prof) end)
    Row(rows, L["What its advanced steps need"], function() open("profneeds:" .. prof) end)
end)

WS:AddCommand("mastery", function(arg)
    if PMX.NeedPack() then return end
    PMX.Show("mastery:" .. (PMX.ProfFrom(arg) or ""), function(rows) PMX:MasteryRows(arg, rows) end)
end, L["a profession's ranks, recipes and next goal as a tree: mastery <profession>"])
WS:AddCommand("needs", function(arg)
    if PMX.NeedPack() then return end
    PMX.Show("profneeds:" .. arg, function(rows) PMX:NeedsRows(arg, rows) end)
end, L["what an advanced step takes: needs <profession> [recipe]"])
WS:AddCommand("guide", function(arg)
    PMX.Show("profguide:" .. arg, function(rows) PMX:GuideRows(arg, rows) end)
end, L["how professions work, in plain words: guide [topic or profession]"])
