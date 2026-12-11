-- AetherGuide/MaterialPlanner.lua
-- 8.1 Mastery, phase 07 (professions), second part: materials across your
-- characters. Built on what ProfessionAlts.lua already notes (every
-- character's bags and bank, account-wide) and your crafting projects and
-- reservations (CraftProjects.lua).
--
--   * Planning across characters (8062): each character keeps a short note
--     of what its crafting projects, reservations and crafting orders still
--     want (at most MP.MAX_NEEDS materials, with the bags and bank already
--     noted). /ag workshop alts puts them side by side: what each character
--     is short of, and who should mail what to whom from what they hold
--     beyond their own needs. Only your characters on the same realm and
--     side; counts are what the game showed the last time each logged in.
--   * Surplus materials (8068): materials you hold beyond what your plans
--     need, each with its uses side by side: recipes that still give one of
--     your characters skill points, recipes your characters know, the
--     professions that use it (to sell or trade), and what it sells for at
--     the prices you've seen. /ag workshop surplus [all].
-- Nothing is guessed: a use comes from the Professions pack's recipes or
-- your profession windows; a price only from what you've seen.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local WS, PD, PA, PMX = E.Workshop, E.ProfData, E.ProfAlts, E.ProfMastery
if not (WS and PD and PA and PMX) then return end

local MP = {}
E.MaterialPlanner = MP

MP.MAX_NEEDS = 60      -- materials a character's note keeps
MP.SHOW = 15           -- surplus materials listed
MP.USES = 4            -- uses listed per material

local Row = WS.Row

local function Chars()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.profChars) ~= "table" then AetherGuideDB.profChars = {} end
    return AetherGuideDB.profChars
end

---------------------------------------------------------------------------
-- This character's needs, kept with its bags (account-wide)
---------------------------------------------------------------------------

-- { [id] = n } from the reservations ({ [id] = { need } }) and extra needs
-- ({ [id] = n }), the biggest kept when there are too many. Pure.
function MP.NeedsFrom(reserved, extra, max)
    local all = {}
    for id, r in pairs(reserved or {}) do
        local n = type(r) == "table" and tonumber(r.need) or tonumber(r)
        id = tonumber(id)
        if id and n and n > 0 then all[id] = (all[id] or 0) + math.floor(n) end
    end
    for id, n in pairs(extra or {}) do
        id, n = tonumber(id), tonumber(n)
        if id and n and n > 0 then all[id] = (all[id] or 0) + math.floor(n) end
    end
    local list = {}
    for id, n in pairs(all) do list[#list + 1] = { id = id, n = n } end
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.id < b.id end)
    local out = {}
    for i = 1, math.min(#list, max or MP.MAX_NEEDS) do out[list[i].id] = list[i].n end
    return out
end

-- Note what this character's plans want. extra: more needs from other
-- features (crafting orders). Returns the note.
function MP:Publish()
    local c = PA:Me()
    if not c then return nil end
    local CPJ = E.CraftProjects
    local reserved = {}
    if CPJ and CPJ.ReservedNow then
        local ok, r = pcall(CPJ.ReservedNow, CPJ)
        if ok and type(r) == "table" then reserved = r end
    end
    local extra = {}
    local CO = E.CraftOrders
    if CO and CO.Needs then
        local ok, x = pcall(CO.Needs, CO)
        if ok and type(x) == "table" then extra = x end
    end
    c.needs, c.needsAt = MP.NeedsFrom(reserved, extra), E.Now()
    if not next(c.needs) then c.needs = nil end
    return c.needs
end

E:RegisterCallback("CRAFT_PROJECTS_CHANGED", function() pcall(MP.Publish, MP) end)
E:RegisterCallback("CRAFT_ORDERS_CHANGED", function() pcall(MP.Publish, MP) end)
E:OnGameEvent("PLAYER_LOGOUT", "MaterialPlanner", function() pcall(MP.Publish, MP) end)

---------------------------------------------------------------------------
-- Who mails what to whom (8062). Pure on the saved characters.
---------------------------------------------------------------------------

local function Held(c, id) return ((c.bags or {})[id] or 0) + ((c.bank or {})[id] or 0) end

-- Your characters on the same realm and side as `me` (me included).
function MP.Team(chars, me)
    local mine = chars[me] or {}
    local out = {}
    for key, c in pairs(chars) do
        if type(c) == "table" and (key == me or ((not mine.realm or c.realm == mine.realm) and (not mine.faction or c.faction == mine.faction))) then
            out[#out + 1] = { key = key, c = c, name = c.name or key }
        end
    end
    table.sort(out, function(a, b)
        if (a.key == me) ~= (b.key == me) then return a.key == me end
        return tostring(a.name) < tostring(b.name)
    end)
    return out
end

-- { chars = { { key, name, short = { { id, need, have, short } } } },
-- mails = { { from, fromName, to, toName, id, n } } }: what each character
-- is short of, and mail from what others hold beyond their own needs, the
-- biggest holders first. have(key, id) overrides the saved count (your
-- live bags). Pure.
function MP.Coordinate(chars, me, have)
    local team = MP.Team(chars, me)
    local function Has(t, id)
        if have then
            local n = have(t.key, id)
            if n then return n end
        end
        return Held(t.c, id)
    end
    -- What each holds beyond its own needs.
    local spare = {}
    for _, t in ipairs(team) do
        spare[t.key] = {}
    end
    local function Spare(t, id)
        if spare[t.key][id] == nil then
            spare[t.key][id] = math.max(Has(t, id) - ((t.c.needs or {})[id] or 0), 0)
        end
        return spare[t.key][id]
    end
    local out = { chars = {}, mails = {} }
    for _, t in ipairs(team) do
        local row = { key = t.key, name = t.name, short = {} }
        local ids = {}
        for id in pairs(t.c.needs or {}) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local need = t.c.needs[id]
            local h = Has(t, id)
            if h < need then
                local s = { id = id, need = need, have = h, short = need - h, mailed = 0 }
                row.short[#row.short + 1] = s
                local givers = {}
                for _, o in ipairs(team) do
                    if o.key ~= t.key and Spare(o, id) > 0 then givers[#givers + 1] = o end
                end
                table.sort(givers, function(a, b)
                    if Spare(a, id) ~= Spare(b, id) then return Spare(a, id) > Spare(b, id) end
                    return tostring(a.name) < tostring(b.name)
                end)
                for _, o in ipairs(givers) do
                    local left = s.short - s.mailed
                    if left <= 0 then break end
                    local n = math.min(left, Spare(o, id))
                    spare[o.key][id] = Spare(o, id) - n
                    s.mailed = s.mailed + n
                    out.mails[#out.mails + 1] = { from = o.key, fromName = o.name, to = t.key, toName = t.name, id = id, n = n }
                end
            end
        end
        if #row.short > 0 then out.chars[#out.chars + 1] = row end
    end
    return out
end

function MP.CoordinateLines(plan, me, name)
    name = name or WS.Name
    local out = {}
    for _, row in ipairs(plan.chars) do
        local parts = {}
        for _, s in ipairs(row.short) do
            local p = ("%s %d"):format(name(s.id), s.short)
            if s.mailed >= s.short then p = p .. " " .. L["(covered by mail)"]
            elseif s.mailed > 0 then p = p .. " " .. (L["(%d by mail)"]):format(s.mailed) end
            parts[#parts + 1] = p
        end
        out[#out + 1] = (row.key == me and L["You are short of: %s"] or (row.name .. ": " .. L["short of %s"])):format(table.concat(parts, ", "))
    end
    if #plan.mails > 0 then
        out[#out + 1] = L["Mail:"]
        for _, m in ipairs(plan.mails) do
            local who = m.from == me and L["you"] or m.fromName
            local to = m.to == me and L["you"] or m.toName
            out[#out + 1] = "  " .. (L["%s to %s: %d %s"]):format(who, to, m.n, name(m.id))
        end
    elseif #plan.chars > 0 then
        out[#out + 1] = L["None of your other characters holds spare of these."]
    end
    return out
end

local function LiveHave()
    local _, me = PA:Me()
    return function(key, id)
        if key == me then return WS.Have(id) end
        return nil
    end
end

function MP:AltsRows(rows)
    MP:Publish()
    local _, me = PA:Me()
    local chars = Chars()
    local plan = MP.Coordinate(chars, me, LiveHave())
    local withNotes = 0
    for _, t in ipairs(MP.Team(chars, me)) do if t.c.needs then withNotes = withNotes + 1 end end
    Row(rows, L["Materials across your characters"])
    if withNotes == 0 then
        Row(rows, L["None of your characters has a crafting project, reservation or order yet. Start one: /ag project new <name>"])
        return
    end
    if #plan.chars == 0 then Row(rows, L["Everyone holds what their plans need."]) end
    for _, line in ipairs(MP.CoordinateLines(plan, me)) do Row(rows, line) end
    Row(rows, L["Counts are from each character's last login (and bank visit). Log in on each once so its plans are noted."])
end

---------------------------------------------------------------------------
-- Surplus materials (8068). Pure on its inputs.
---------------------------------------------------------------------------

-- Every recipe that takes an item: { [id] = { { name, prof, from, to, spell, product } } }.
-- packRecipes: the pack's recipes; learned: { [prof] = { [product] = { name, r = { [id] = n } } } }
-- (CraftProfit's recipes from your windows). Pure.
function MP.UsesIndex(packRecipes, learned)
    local out, seen = {}, {}
    local function Add(id, u)
        local key = id .. ":" .. tostring(u.prof) .. ":" .. tostring(u.name)
        if seen[key] then return end
        seen[key] = true
        out[id] = out[id] or {}
        out[id][#out[id] + 1] = u
    end
    for spell, r in pairs(packRecipes or {}) do
        if type(r) == "table" then
            for _, it in ipairs(r.reagents or {}) do
                Add(it[1], { name = r.name, prof = r.profession, from = r.from, to = r.to, spell = spell, product = r.makes })
            end
        end
    end
    for prof, list in pairs(learned or {}) do
        if type(list) == "table" then
            for product, r in pairs(list) do
                if type(r) == "table" and type(r.r) == "table" then
                    for id in pairs(r.r) do
                        Add(tonumber(id) or id, { name = r.name or WS.Name(product), prof = prof, product = product, learned = true })
                    end
                end
            end
        end
    end
    return out
end

-- What one surplus item could be used for: { { kind, text, score } },
-- best first. team: { { key, name, profs = { [prof] = skill } } }; price:
-- { auction, merchant } copper each or nil. Pure.
function MP.UsesOf(id, uses, team, price, me)
    local PP = E.ProfessionPlan
    local out = {}
    local otherProfs = {}
    for _, u in ipairs(uses[id] or {}) do
        local best
        for _, t in ipairs(team) do
            local skill = t.profs and t.profs[u.prof]
            if skill then
                local pts = (PP and u.from and PP.Points(u, skill)) or 0
                local cand
                if pts > 0 then
                    cand = { kind = "skill", score = 3 + pts, who = t,
                        text = (L["make %s: still gives %s skill at %d"]):format(tostring(u.name), L[u.prof] or u.prof, skill) }
                else
                    cand = { kind = "craft", score = 1, who = t, text = (L["make %s (%s)"]):format(tostring(u.name), L[u.prof] or u.prof) }
                end
                if t.key ~= me then
                    cand.text = cand.text .. " - " .. (L["mail it to %s"]):format(t.name)
                    cand.score = cand.score - 0.5
                end
                if not best or cand.score > best.score then best = cand end
            end
        end
        if best then out[#out + 1] = best else otherProfs[u.prof or "?"] = true end
    end
    local names = {}
    for p in pairs(otherProfs) do names[#names + 1] = L[p] or p end
    table.sort(names)
    if #names > 0 then
        out[#out + 1] = { kind = "trade", score = 0.5, text = (L["%s use it: sell it or trade it"]):format(table.concat(names, ", ")) }
    end
    if price and (price.auction or price.merchant) then
        local bits = {}
        if price.auction then bits[#bits + 1] = (L["%s each at the auction house (seen)"]):format(WS.Money(price.auction)) end
        if price.merchant then bits[#bits + 1] = (L["%s each from a merchant"]):format(WS.Money(price.merchant)) end
        out[#out + 1] = { kind = "sell", score = 0.4, text = (L["sell: %s"]):format(table.concat(bits, ", ")) }
    end
    table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.text < b.text end)
    return out
end

-- Materials held beyond needs: { { id, key, name, n } } (the holder's spare).
-- isMaterial(id): only those. onlyMe: just this character. Pure.
function MP.Surplus(chars, me, isMaterial, onlyMe, have)
    local out = {}
    for _, t in ipairs(MP.Team(chars, me)) do
        if not onlyMe or t.key == me then
            local ids = {}
            for _, part in ipairs({ t.c.bags or {}, t.c.bank or {} }) do
                for id in pairs(part) do ids[id] = true end
            end
            for id in pairs(ids) do
                if isMaterial(id) then
                    local h = (have and t.key == me and have(id)) or Held(t.c, id)
                    local n = h - ((t.c.needs or {})[id] or 0)
                    if n > 0 then out[#out + 1] = { id = id, key = t.key, name = t.name, n = n } end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if (a.key == me) ~= (b.key == me) then return a.key == me end
        if a.n ~= b.n then return a.n > b.n end
        return a.id < b.id
    end)
    return out
end

-- Your team with professions: from the alts summary (AetherGuideDB.characters).
local function TeamProfs(me)
    local out = {}
    local summary = type(AetherGuideDB) == "table" and type(AetherGuideDB.characters) == "table" and AetherGuideDB.characters or {}
    for _, t in ipairs(MP.Team(Chars(), me)) do
        local s = summary[t.key]
        local profs = {}
        for _, p in ipairs(type(s) == "table" and s.professions or {}) do
            if type(p) == "table" and p.name then profs[p.name] = tonumber(p.rank) or 0 end
        end
        if t.key == me then
            for _, p in ipairs(PMX.Mine()) do
                local skill = PMX.Skill(p)
                if skill then profs[p] = skill end
            end
        end
        out[#out + 1] = { key = t.key, name = t.name, profs = profs }
    end
    return out
end

local function SellPrice(id)
    local p = {}
    local AP = E.AuctionPrices
    if AP and AP.Price then
        local ok, v = pcall(AP.Price, AP, id)
        if ok and type(v) == "number" and v > 0 then p.auction = v end
    end
    if GetItemInfo then
        local ok, v = pcall(function() return select(11, GetItemInfo(id)) end)
        v = ok and tonumber(E.Plain(v)) or nil
        if v and v > 0 then p.merchant = v end
    end
    return p
end

function MP:SurplusRows(arg, rows)
    MP:Publish()
    local _, me = PA:Me()
    local all = tostring(arg or ""):lower():match("all") ~= nil
    local learned = type(AetherGuideDB) == "table" and type(AetherGuideDB.craftRecipes) == "table" and AetherGuideDB.craftRecipes or {}
    local uses = MP.UsesIndex(PD.data.recipes, learned)
    local list = MP.Surplus(Chars(), me, function(id) return uses[id] ~= nil end, not all, WS.Have)
    if #list == 0 then
        Row(rows, all and L["No spare materials on your characters that a recipe in the data uses."]
            or L["No spare materials in your bags and bank that a recipe in the data uses. /ag workshop surplus all looks at every character."])
        return
    end
    Row(rows, all and L["Spare materials on your characters, and what to do with them:"] or L["Spare materials you hold, and what to do with them:"])
    local team = TeamProfs(me)
    for i, s in ipairs(list) do
        if i > MP.SHOW then Row(rows, (L["and %d more"]):format(#list - MP.SHOW)); break end
        local ways = MP.UsesOf(s.id, uses, team, SellPrice(s.id), me)
        local head = ("%s x%d"):format(WS.Name(s.id), s.n)
        if s.key ~= me then head = head .. " " .. (L["(on %s)"]):format(s.name) end
        local tip = {}
        for j, w in ipairs(ways) do
            if j > MP.USES then break end
            tip[#tip + 1] = w.text
        end
        local id = s.id
        Row(rows, head .. (ways[1] and (": " .. ways[1].text) or ""), function() WS:Open("ways:" .. id) end, table.concat(tip, "\n"))
    end
end

---------------------------------------------------------------------------
-- Pages and words
---------------------------------------------------------------------------
local function Back(rows) Row(rows, L["‹ Profession workshop"], function() WS:Open("workshop") end) end

WS:AddPage("altmats", function(_, rows) Back(rows); MP:AltsRows(rows) end)
WS:AddPage("surplus", function(arg, rows) Back(rows); MP:SurplusRows(arg, rows) end)
WS:AddHomeRows(function(rows, open)
    Row(rows, L["Materials across your characters: who mails what"], function() open("altmats") end)
    Row(rows, L["Spare materials: what to do with them"], function() open("surplus:") end)
end)

WS:AddCommand("alts", function()
    PMX.Show("altmats", function(rows) MP:AltsRows(rows) end)
end, L["what each of your characters is short of for its plans, and who should mail what"])
WS:AddCommand("surplus", function(arg)
    PMX.Show("surplus:" .. arg, function(rows) MP:SurplusRows(arg, rows) end)
end, L["spare materials and their uses: surplus [all]"])
