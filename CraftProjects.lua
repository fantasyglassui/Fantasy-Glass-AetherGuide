-- AetherGuide/CraftProjects.lua
-- Crafting projects (6.0 #6034) and setting materials aside (#6037).
--   * A project is a few things you want to make ("a set of Mageweave
--     bags"): each with how many. It's planned as one (Workshop.lua's trees,
--     sharing what you hold), shows what to make next and what's left to
--     get, and follows you until everything is made. Your best count of each
--     is kept, so mailing a finished bag to an alt doesn't undo it.
--   * What a project takes from your bags is set aside for it, and you can
--     set more aside by hand. A reserved item says so on its tooltip, a
--     merchant reminds you what's reserved, and you're warned when you put
--     one in an auction or a letter, or sell one, that leaves you short.
--     Only warnings: nothing is ever stopped.
--   /ag project                   your projects
--   /ag project new <name>        start one (it becomes your current one)
--   /ag project add <item> [n]    add something to make to the current one
--   /ag project drop <item>       take it out
--   /ag project <n>               make project n the current one
--   /ag project done <n>          finish project n (frees what it set aside)
--   /ag project clear             remove every project
--   /ag reserve <item> <n>        set n aside by hand; /ag reserve <item> 0 frees it
--   /ag reserve                   what's set aside
-- On the dashboard's home (Crafting projects), in the side panel while
-- crafting, under craft steps and in the activity center. Kept per character.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = E.Plain
local WS = E.Workshop
if not WS then return end

local CPJ = {}
E.CraftProjects = CPJ

CPJ.MAX = 10            -- projects
CPJ.MAX_ITEMS = 12      -- things to make in one project
CPJ.MAX_RESERVES = 50   -- items set aside by hand
CPJ.CACHE = 2           -- seconds a reservation count is reused

local Say = WS.Say

E:RegisterSetting({ key = "craftProjectLine", section = "professions", default = true,
    label = L["Crafting project under profession steps"],
    tooltip = L["Under craft and skill-up steps: your crafting project, how far it is and what to make next."] })
E:RegisterSetting({ key = "reserveWarnings", section = "professions", default = true,
    label = L["Warn before selling reserved materials"],
    tooltip = L["Show reserved materials on their tooltip, remind you at a merchant, and warn when you sell, post or mail one your crafting projects need. It only warns."] })

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------

local function Store()
    if type(AetherGuideCharDB) ~= "table" then return { list = {} } end
    local s = AetherGuideCharDB.craftProjects
    if type(s) ~= "table" then s = { list = {} }; AetherGuideCharDB.craftProjects = s end
    if type(s.list) ~= "table" then s.list = {} end
    return s
end
CPJ.Store = Store

local function Reserves()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.craftReserves) ~= "table" then AetherGuideCharDB.craftReserves = {} end
    return AetherGuideCharDB.craftReserves
end
CPJ.Reserves = Reserves

local cache
local function Changed()
    cache = nil
    E:FireEvent("CRAFT_PROJECTS_CHANGED")
end
CPJ.Changed = Changed

function CPJ:Current()
    local s = Store()
    local n = tonumber(s.current)
    if n and s.list[n] then return s.list[n], n end
    for i, p in ipairs(s.list) do if not p.done then return p, i end end
    return nil
end

---------------------------------------------------------------------------
-- Changing projects (pure on the store passed in)
---------------------------------------------------------------------------

function CPJ.New(store, name, now)
    name = tostring(name or ""):match("^%s*(.-)%s*$"):sub(1, 40)
    if name == "" then return nil, L["Give the project a name: /ag project new Mageweave bags"] end
    if #store.list >= CPJ.MAX then return nil, (L["You have %d projects. Finish one first: /ag project done <n>"]):format(#store.list) end
    store.list[#store.list + 1] = { name = name, items = {}, created = now }
    store.current = #store.list
    return store.list[#store.list]
end

function CPJ.AddItem(project, id, count)
    id, count = tonumber(id), tonumber(count) or 1
    if not id or count < 1 or count > 1000 then return nil, L["Type the item and how many, up to 1000."] end
    for _, it in ipairs(project.items) do
        if it.id == id then it.count = it.count + math.floor(count); project.done = nil; return it end
    end
    if #project.items >= CPJ.MAX_ITEMS then return nil, (L["A project holds up to %d things to make."]):format(CPJ.MAX_ITEMS) end
    project.items[#project.items + 1] = { id = id, count = math.floor(count), best = 0 }
    project.done = nil
    return project.items[#project.items]
end

function CPJ.DropItem(project, id)
    for i, it in ipairs(project.items) do
        if it.id == id then table.remove(project.items, i); return true end
    end
    return false
end

-- How far a project is: { items = { {id, count, got} }, got, total, left =
-- { {id, count} } still to make, done }. have(id): how many you hold now;
-- your best count is kept in it.best. Pure but for have.
function CPJ.Progress(project, have)
    local out = { items = {}, got = 0, total = 0, left = {} }
    for _, it in ipairs(project.items or {}) do
        local now = tonumber(have(it.id)) or 0
        if now > (it.best or 0) then it.best = math.min(now, it.count) end
        local got = math.min(it.best or 0, it.count)
        out.items[#out.items + 1] = { id = it.id, count = it.count, got = got }
        out.got, out.total = out.got + got, out.total + it.count
        if got < it.count then out.left[#out.left + 1] = { id = it.id, count = it.count - got } end
    end
    out.done = out.total > 0 and out.got >= out.total
    return out
end

-- What a project counts as made from what you hold now: { [id] = n }.
-- Those are the finished things, not materials for anything else. Pure.
local function Counted(prog, have)
    local out = {}
    for _, it in ipairs(prog.items) do
        local n = math.min(math.max(tonumber(have(it.id)) or 0, 0), it.got)
        if n > 0 then out[it.id] = (out[it.id] or 0) + n end
    end
    return out
end

-- The plan for what's left: Workshop's trees and their sum. What you hold
-- of the finished things already counts as made, so it isn't taken again
-- as a material (two bolts made and a pack that needs bolts: the pack's
-- bolts are still to make). Pure but for have and deps.
function CPJ.Plan(project, have, deps)
    local prog = CPJ.Progress(project, have)
    local counted = Counted(prog, have)
    local d = {}
    for k, v in pairs(deps or {}) do d[k] = v end
    d.have = function(id) return math.max((tonumber(have(id)) or 0) - (counted[id] or 0), 0) end
    local roots = WS.Forest(prog.left, d)
    return prog, roots, WS.Sum(roots), counted
end

-- Every open project planned together, in list order, sharing what you
-- hold: the first takes what it needs, the next plans from what's left
-- (and buys or makes the rest). { [project] = { prog, roots, sum, counted } }.
-- Pure but for have and deps.
-- 9.0 (N078): a material given to one project by your choice
-- (store.alloc[id] = its name) is planned for that project only; the others
-- plan to get their own.
function CPJ.PlanAll(store, have, deps)
    local left = {}
    local function Left(id)
        if left[id] == nil then left[id] = math.max(math.floor(tonumber(have(id)) or 0), 0) end
        return left[id]
    end
    local alloc = type(store) == "table" and type(store.alloc) == "table" and store.alloc or {}
    local open = {}
    for _, p in ipairs(store and store.list or {}) do if not p.done then open[p.name] = true end end
    local out = {}
    for _, p in ipairs(store and store.list or {}) do
        if not p.done then
            local prog, roots, sum, counted = CPJ.Plan(p, function(id)
                local owner = alloc[id]
                -- A choice for a project that's gone or done no longer holds.
                if owner ~= nil and open[owner] and owner ~= p.name then return 0 end
                return Left(id)
            end, deps)
            -- Best counts use what you really hold (a bag mailed away still counts).
            local real = CPJ.Progress(p, have)
            prog.got, prog.done = real.got, real.done
            for id, n in pairs(counted) do left[id] = Left(id) - n end
            for id, n in pairs(sum.stock) do left[id] = math.max(Left(id) - n, 0) end
            out[p] = { prog = prog, roots = roots, sum = sum, counted = counted }
        end
    end
    return out, left
end

-- 9.0 (N078): materials your open projects compete for. Each project is
-- planned on its own with everything you hold; where two or more want what
-- you hold of the same item and together want more than you hold, and you
-- haven't chosen who gets it, that's a conflict: { { id, held, total, wants =
-- { { name, n } }, chosen } } (chosen: the project you gave it to, then it's
-- listed for information only). Pure but for have and deps.
function CPJ.Conflicts(store, have, deps)
    local wants, order = {}, {}
    for _, p in ipairs(store and store.list or {}) do
        if not p.done then
            local _, _, sum = CPJ.Plan(p, have, deps)
            for id, n in pairs(sum.stock or {}) do
                if not wants[id] then wants[id] = {}; order[#order + 1] = id end
                table.insert(wants[id], { name = p.name, n = n })
            end
        end
    end
    local alloc = type(store) == "table" and type(store.alloc) == "table" and store.alloc or {}
    local out = {}
    table.sort(order)
    for _, id in ipairs(order) do
        local list = wants[id]
        if #list > 1 then
            local held = math.max(math.floor(tonumber(have(id)) or 0), 0)
            local total = 0
            for _, w in ipairs(list) do total = total + w.n end
            local chosen
            for _, w in ipairs(list) do if w.name == alloc[id] then chosen = w.name end end
            if total > held then out[#out + 1] = { id = id, held = held, total = total, wants = list, chosen = chosen } end
        end
    end
    return out
end

-- Give a held material to one project (by its number), or clear the choice
-- (n nil). Returns the project's name, or nil and why. Pure on the store.
CPJ.MAX_ALLOC = 50
function CPJ.Allocate(store, id, n)
    id = tonumber(id)
    if not id then return nil, L["Type the material: /ag project give <item> <project number>"] end
    store.alloc = type(store.alloc) == "table" and store.alloc or {}
    if n == nil then store.alloc[id] = nil; return true end
    local p = store.list[tonumber(n) or 0]
    if not p then return nil, L["No project with that number."] end
    local count = 0
    for _ in pairs(store.alloc) do count = count + 1 end
    if store.alloc[id] == nil and count >= CPJ.MAX_ALLOC then return nil, (L["You can choose for up to %d materials."]):format(CPJ.MAX_ALLOC) end
    store.alloc[id] = p.name
    return p.name
end

function CPJ.ConflictLines(list, name)
    name = name or WS.Name
    local out = {}
    for _, c in ipairs(list) do
        local parts = {}
        for _, w in ipairs(c.wants) do parts[#parts + 1] = ("%s %d"):format(w.name, w.n) end
        if c.chosen then
            out[#out + 1] = (L["%s: given to %s (you hold %d; %s)."]):format(name(c.id), c.chosen, c.held, table.concat(parts, ", "))
        else
            out[#out + 1] = (L["%s: you hold %d, wanted by %s. Choose who gets it: /ag project give <item> <project number>"]):format(
                name(c.id), c.held, table.concat(parts, ", "))
        end
    end
    return out
end

-- One project's plan, shared with the projects before it.
function CPJ:PlanOf(p)
    if not p.done then
        local all = CPJ.PlanAll(Store(), WS.Have)
        local x = all[p]
        if x then return x.prog, x.roots, x.sum end
    end
    return CPJ.Plan(p, WS.Have)
end

-- The next thing to do, as text. Pure but for names.
function CPJ.NextText(prog, sum, roots, name)
    name = name or WS.Name
    if prog.done then return L["Everything is made."] end
    -- The first craft you can make now from what you hold, and how many times.
    local ready, can
    WS.Walk(roots, function(node)
        if ready or node.mode ~= "make" then return end
        local n = node.times
        for _, c in ipairs(node.children or {}) do
            if c.mode == "make" then n = 0
            elseif c.need > 0 then n = math.min(n, math.floor((c.have or 0) * node.times / c.need)) end
        end
        if n >= 1 then ready, can = node, n end
    end)
    -- 9.0 (9047): a recipe the game hasn't shown you is learned first.
    if ready and ready.unconfirmed then return (L["Next: learn the recipe for %s (the game hasn't shown that you know it)."]):format(name(ready.id)) end
    if ready then return (L["Next: make %s (%d times)."]):format(name(ready.id), can) end
    local b = sum.buy[1]
    if b then
        local more = #sum.buy > 1 and (" " .. (L["and %d more materials"]):format(#sum.buy - 1)) or ""
        return (L["Next: get %d %s%s."]):format(b.count, name(b.id), more)
    end
    local c = sum.crafts[1]
    if c and c.unconfirmed then return (L["Next: learn the recipe for %s (the game hasn't shown that you know it)."]):format(name(c.id)) end
    if c then return (L["Next: make %s (%d times)."]):format(name(c.id), c.times) end
    return nil
end

---------------------------------------------------------------------------
-- What's set aside (6037)
---------------------------------------------------------------------------

-- { [id] = { n, need, why = { names } } }: what your open projects take
-- from your bags (and the finished things they hold), plus what you set
-- aside by hand. n is what's set aside of what you hold (never more than
-- you hold); need is how many they want in all (n and what's still to get),
-- so a reservation bigger than your bags is kept, and selling more of it is
-- still noticed. Projects share what you hold (CPJ.PlanAll). Pure but for
-- have and deps.
function CPJ.Reserved(store, manual, have, deps)
    local out = {}
    local function Rec(id)
        local r = out[id]
        if not r then r = { n = 0, need = 0, why = {} }; out[id] = r end
        return r
    end
    local function Why(r, why)
        for _, w in ipairs(r.why) do if w == why then return end end
        r.why[#r.why + 1] = why
    end
    local function Add(id, n, need, why)
        if (need or 0) <= 0 then return end
        local r = Rec(id)
        r.n, r.need = r.n + math.max(n, 0), r.need + need
        Why(r, why)
    end
    local plans, left = CPJ.PlanAll(store or {}, have, deps and { recipe = deps.recipe, price = deps.price } or nil)
    for _, p in ipairs(store and store.list or {}) do
        local x = plans[p]
        if x then
            for id, n in pairs(x.counted) do Add(id, n, n, p.name) end
            local buy = {}
            for _, b in ipairs(x.sum.buy) do buy[b.id] = (buy[b.id] or 0) + b.count end
            for id, n in pairs(x.sum.stock) do Add(id, n, n + (buy[id] or 0), p.name) end
            -- Raw materials you hold none of are still wanted (n = 0).
            for id, n in pairs(buy) do if not x.sum.stock[id] then Add(id, 0, n, p.name) end end
        end
    end
    for id, n in pairs(manual or {}) do
        id, n = tonumber(id), tonumber(n)
        if id and n and n > 0 then
            if left[id] == nil then left[id] = math.max(math.floor(tonumber(have(id)) or 0), 0) end
            local take = math.min(left[id], n)
            left[id] = left[id] - take
            Add(id, take, n, L["by hand"])
        end
    end
    -- Only what was set aside by hand or held is a reservation; a project's
    -- raw material you hold none of is listed only with something held.
    return out
end

function CPJ:ReservedNow()
    local now = E.Now()
    local db = AetherGuideCharDB
    -- Kept a moment, and only for the character it was worked out for.
    if cache and cache.db == db and now - cache.at < CPJ.CACHE then return cache.list end
    local list = CPJ.Reserved(Store(), Reserves(), WS.Have)
    cache = { at = now, list = list, db = db }
    return list
end

-- After giving up `count` of an item you hold `have` of: the reservation it
-- breaks into, or nil. Pure.
function CPJ.Short(reserved, id, have, count)
    local r = reserved[id]
    if not r then return nil end
    if (have or 0) - (count or 0) < math.max(r.n, r.need or 0) then return r end
    return nil
end

local function WhyText(r) return table.concat(r.why, ", ") end

function CPJ:TooltipLine(id)
    if E:GetSetting("reserveWarnings") == false then return nil end
    local r = self:ReservedNow()[tonumber(id)]
    if not r or r.n <= 0 then return nil end
    return (L["AetherGuide: %d set aside (%s)"]):format(r.n, WhyText(r))
end

---------------------------------------------------------------------------
-- Commands for the current project
---------------------------------------------------------------------------

function CPJ:Add(id, count)
    local s = Store()
    local p = self:Current()
    if not p then
        local made, why = CPJ.New(s, WS.Name(id), E.Now())
        if not made then return nil, why end
        p = made
    end
    local it, why = CPJ.AddItem(p, id, count)
    if not it then return nil, why end
    Changed()
    return it, (L["Added %d %s to %s."]):format(tonumber(count) or 1, WS.Name(id), p.name)
end

function CPJ:Lines(p)
    local prog, roots, sum = CPJ:PlanOf(p)
    local lines = {}
    local parts = {}
    for _, it in ipairs(prog.items) do parts[#parts + 1] = ("%s %d/%d"):format(WS.Name(it.id), it.got, it.count) end
    lines[#lines + 1] = #parts > 0 and table.concat(parts, ", ") or L["Nothing to make yet: /ag project add <item> [count]"]
    local nextText = CPJ.NextText(prog, sum, roots)
    if nextText then lines[#lines + 1] = nextText end
    if #sum.buy > 0 then
        local bits = {}
        for _, b in ipairs(sum.buy) do bits[#bits + 1] = ("%d %s"):format(b.count, WS.Name(b.id)) end
        local t = (L["Still to get: %s"]):format(table.concat(bits, ", "))
        if sum.cost > 0 then t = t .. (L[" (about %s at your prices)"]):format(WS.Money(sum.cost)) end
        lines[#lines + 1] = t .. "."
    end
    local n = 0
    for _ in pairs(sum.stock) do n = n + 1 end
    if n > 0 then lines[#lines + 1] = (L["%d of your materials are set aside for it."]):format(n) end
    -- 9.0 (N078): materials another project wants too, until you choose.
    local okC, conflicts = pcall(CPJ.Conflicts, Store(), WS.Have)
    for _, c in ipairs(okC and conflicts or {}) do
        if not c.chosen then
            for _, w in ipairs(c.wants) do
                if w.name == p.name then
                    lines[#lines + 1] = (CPJ.ConflictLines({ c }))[1]
                    break
                end
            end
        end
    end
    return lines, prog, sum
end

function CPJ.Share(prog) return prog.total > 0 and math.floor(prog.got / prog.total * 100) or 0 end

-- Finished projects: said once, their reservations freed.
function CPJ:Check()
    local said = false
    local available = {}
    local store=Store()
    local claims=E.ConnectedTrip and E.ConnectedTrip:Claims()
    local locks=AetherGuideCharDB and AetherGuideCharDB.craftReserves
    if claims and locks~=nil and type(locks)~="table" then return end
    for _, p in ipairs(store.list) do
        if type(p)=="table" and not p.done and type(p.items)=="table" and #p.items > 0 then
            -- A locked stack or a historical high cannot finish the active gathering job.
            local held = false
            if claims then
                for _,it in ipairs(p.items) do
                    if type(it)~="table" or type(it.id)~="number" or not (it.id>0 and it.id%1==0)
                        or type(it.count)~="number" or not (it.count>0 and it.count%1==0) then held=true;break end
                    local id=it.id
                    if not available[id] then
                        local key={}
                        available[id]=key
                        local locked=locks and (locks[id] or locks[tostring(id)]) or 0
                        local bags=E.CampaignReadiness.Carried(id)
                        if bags and type(locked)=="number" and locked>=0 and locked%1==0 then
                            for _,row in ipairs(E.ConnectedTrip:Allocation(id,bags,locked,claims)) do
                                key[row.project]=row.assigned>=row.need
                            end
                        end
                    end
                    if not available[id][p] then held=true;break end
                end
            end
            local owned = E.ConnectedTrip and AetherGuideCharDB and AetherGuideCharDB.connectedTrip and self:Current() == p
            local prog = not held and not owned and CPJ.Progress(p, WS.Have)
            if prog and prog.done then
                p.done = E.Now()
                Say((L["Project %s is done: everything is made. What it set aside is free again."]):format(p.name))
                said = true
            end
        end
    end
    if said then Changed() end
end

local function Show(n)
    local s = Store()
    local p = s.list[n]
    if not p then return end
    Say(("%d. %s%s"):format(n, p.name, p.done and (" " .. L["(done)"]) or ""))
    for _, line in ipairs((CPJ:Lines(p))) do AetherGuide.Out("  " .. line) end
end

E:RegisterSlash("project", function(rest)
    rest = tostring(rest or ""):match("^%s*(.-)%s*$")
    local word, arg = rest:match("^(%S+)%s*(.*)$")
    word = word and word:lower()
    local s = Store()
    if word == "new" then
        local p, why = CPJ.New(s, arg, E.Now())
        if not p then return Say(why) end
        Changed()
        return Say((L["Project %s started. Add what to make: /ag project add <item> [count]"]):format(p.name))
    elseif word == "add" then
        local id, count = WS.ParseItem(arg)
        if not id then return Say(L["Type /ag project add and an item you want to make (shift-click it), and how many."]) end
        local it, msg = CPJ:Add(id, count or 1)
        Say(msg)
        local known = it and WS.Known(id)
        if it and known == nil then AetherGuide.Out("  " .. L["No recipe for it is known yet: open the profession window of a character who makes it."])
        elseif known == false then AetherGuide.Out("  " .. WS.UnconfirmedText(id)) end
        return
    elseif word == "drop" then
        local p = CPJ:Current()
        local id = WS.ParseItem(arg)
        if p and id and CPJ.DropItem(p, id) then Changed(); return Say((L["%s taken out of %s."]):format(WS.Name(id), p.name)) end
        return Say(L["That isn't in your current project."])
    elseif word == "done" then
        local n = tonumber(arg) or select(2, CPJ:Current())
        if not (n and s.list[n]) then return Say(L["Type the project's number: /ag project done 1"]) end
        local p = table.remove(s.list, n)
        local cur = tonumber(s.current)
        s.current = (cur and cur > n) and cur - 1 or nil
        Changed()
        return Say((L["Project %s finished. What it set aside is free again."]):format(p.name))
    elseif word == "give" then
        -- 9.0 (N078): /ag project give <item> <n>; /ag project give <item> 0 clears the choice.
        local n = tonumber(arg:match("%s(%d+)%s*$"))
        local id = WS.ParseItem((arg:gsub("%s+%d+%s*$", "")))
        if not id or not n then
            local list = CPJ.Conflicts(s, WS.Have)
            if #list == 0 then return Say(L["None of your projects compete for what you hold."]) end
            Say(L["Materials your projects compete for:"])
            for _, line in ipairs(CPJ.ConflictLines(list)) do AetherGuide.Out("  " .. line) end
            return
        end
        if n == 0 then CPJ.Allocate(s, id, nil); Changed(); return Say((L["%s is shared in list order again."]):format(WS.Name(id))) end
        local who, why = CPJ.Allocate(s, id, n)
        if not who then return Say(why) end
        Changed()
        return Say((L["%s goes to %s first; the other projects plan to get their own."]):format(WS.Name(id), who))
    elseif word == "clear" then
        s.list, s.current, s.alloc = {}, nil, nil
        Changed()
        return Say(L["Every crafting project is gone."])
    elseif tonumber(word) then
        local n = tonumber(word)
        if not s.list[n] then return Say(L["No project with that number."]) end
        s.current = n
        Changed()
        if WS:Open("project:" .. n) then return end
        return Show(n)
    end
    if #s.list == 0 then
        return Say(L["No crafting projects. Start one: /ag project new <name>, then /ag project add <item> [count]."])
    end
    if WS:Open("project:") then return end
    local _, cur = CPJ:Current()
    for i = 1, #s.list do if i == cur then Show(i) end end
    for i, p in ipairs(s.list) do
        if i ~= cur then
            local prog = CPJ.Progress(p, WS.Have)
            AetherGuide.Out(("  %d. %s: %d%%%s"):format(i, p.name, CPJ.Share(prog), p.done and (" " .. L["(done)"]) or ""))
        end
    end
end, L["crafting projects: several things to make, planned together and followed to the end (/ag project new, add, give, done)"])

E:RegisterSlash("reserve", function(rest)
    rest = tostring(rest or ""):match("^%s*(.-)%s*$")
    local manual = Reserves()
    if rest == "" then
        local list = CPJ:ReservedNow()
        local ids = {}
        for id, r in pairs(list) do
            if r.n > 0 or tonumber(manual[id]) then ids[#ids + 1] = id end
        end
        if #ids == 0 then return Say(L["Nothing is set aside. Crafting projects set their materials aside, or type /ag reserve <item> <count>."]) end
        table.sort(ids, function(a, b) return WS.Name(a) < WS.Name(b) end)
        Say(L["Set aside (you're warned before selling these):"])
        for _, id in ipairs(ids) do
            local r = list[id]
            local count = (r.need or 0) > r.n and ("%d/%d"):format(r.n, r.need) or tostring(r.n)
            AetherGuide.Out(("  %s: %s (%s)"):format(WS.Name(id), count, WhyText(r)))
        end
        return
    end
    local id, count = WS.ParseItem(rest)
    if not id then return Say(L["Type /ag reserve and an item (shift-click it) and how many; 0 frees it."]) end
    count = tonumber(rest:match("%s(%d+)$")) or count
    if not count then return Say(L["Type how many to set aside: /ag reserve <item> 20"]) end
    if count <= 0 then
        manual[id] = nil
        Changed()
        return Say((L["%s is free again."]):format(WS.Name(id)))
    end
    local n = 0
    for _ in pairs(manual) do n = n + 1 end
    if not manual[id] and n >= CPJ.MAX_RESERVES then return Say((L["You can set aside up to %d items by hand."]):format(CPJ.MAX_RESERVES)) end
    manual[id] = math.min(count, 100000)
    Changed()
    Say((L["%d %s set aside. You're warned before you sell, post or mail them."]):format(manual[id], WS.Name(id)))
end, L["set materials aside so you don't sell them: /ag reserve <item> <count> (0 frees it)"])

---------------------------------------------------------------------------
-- The activity center, the dashboard, the side panel and the tracker
---------------------------------------------------------------------------

local Row = WS.Row

-- project:<n> (empty: the current one and the list)
WS:AddPage("project", function(arg, rows, open)
    Row(rows, L["‹ Profession workshop"], function() open("workshop") end)
    local s = Store()
    local n = tonumber(arg) or select(2, CPJ:Current())
    if #s.list == 0 then
        Row(rows, L["No crafting projects. Start one: /ag project new <name>, then /ag project add <item> [count]."])
        return
    end
    for i, p in ipairs(s.list) do
        local prog = CPJ.Progress(p, WS.Have)
        local mark = i == n and "> " or "  "
        Row(rows, ("%s%d. %s: %d%%%s"):format(mark, i, p.name, CPJ.Share(prog), p.done and (" " .. L["(done)"]) or ""),
            function() s.current = i; Changed(); open("project:" .. i) end)
        if i == n then
            local lines = CPJ:Lines(p)
            for k = 2, #lines do Row(rows, "      " .. lines[k]) end
            for _, it in ipairs(p.items) do
                local id = it.id
                local text = (L["%s: its recipe tree"]):format(WS.Name(id))
                if WS.Known(id) == false then text = text .. " " .. L["(recipe not confirmed)"] end
                Row(rows, "      " .. text, function() open("tree:" .. id .. ":" .. it.count) end)
            end
        end
    end
end)

WS:AddHomeRows(function(rows, open)
    local s = Store()
    if #s.list == 0 then
        Row(rows, L["Crafting projects: /ag project new <name>"], nil, L["Several things to make, planned together: what to make next, what to get, and the materials set aside for it."])
        return
    end
    for i, p in ipairs(s.list) do
        local prog = CPJ.Progress(p, WS.Have)
        Row(rows, (L["Project: %s, %d%%"]):format(p.name, CPJ.Share(prog)), function() open("project:" .. i) end)
    end
end)

-- The line under the tracker's profession steps.
function CPJ:StepLine(step)
    if E:GetSetting("craftProjectLine") == false or type(step) ~= "table" then return nil end
    if step.action ~= "CRAFT" and step.action ~= "SKILL_TARGET" then return nil end
    local p = self:Current()
    if not p or p.done or #p.items == 0 then return nil end
    local prog, roots, sum = CPJ:PlanOf(p)
    local text = (L["Project %s: %d%%."]):format(p.name, CPJ.Share(prog))
    local nextText = CPJ.NextText(prog, sum, roots)
    if nextText then text = text .. " " .. nextText end
    return E:ThemeText("|cff66ff99") .. text .. "|r"
end

E:RegisterNoteLine("craftProject", function(step) return CPJ:StepLine(step) end, 19)

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "projects", order = 58, head = L["Crafting projects"], items = function()
        local out = {}
        for i, p in ipairs(Store().list) do
            if not p.done then
                local n = i
                local prog = CPJ.Progress(p, WS.Have)
                local icon = p.items[1] and GetItemIcon and Plain(GetItemIcon(p.items[1].id)) or nil
                out[#out + 1] = { text = ("%s %d%%"):format(p.name, CPJ.Share(prog)), icon = icon,
                    tip = function() return p.name, (CPJ:Lines(p)) end,
                    click = function() if not WS:Open("project:" .. n) then Show(n) end end,
                    rightClick = function() Show(n) end }
            end
        end
        return out
    end })
end

-- The side panel's line while crafting.
function CPJ:PanelLine()
    local p = self:Current()
    if not p or p.done or #p.items == 0 then return nil end
    local prog = CPJ.Progress(p, WS.Have)
    return (L["Project %s: %d%%"]):format(p.name, CPJ.Share(prog))
end

---------------------------------------------------------------------------
-- Warnings: tooltip, merchant, auction, mail, selling
---------------------------------------------------------------------------

local function WarnOn() return E:GetSetting("reserveWarnings") ~= false end

local function Warn(text)
    Say(E:ThemeText("|cffff9f66") .. text .. "|r")
    if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then pcall(PlaySound, SOUNDKIT.RAID_WARNING) end
end

local function AddLine(tooltip)
    if not tooltip or not tooltip.GetItem then return end
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
    local _, link = tooltip:GetItem()
    local id = link and E.ItemIdOf(Plain(link))
    local text = id and CPJ:TooltipLine(id)
    if text then
        tooltip:AddLine(text, 1, 0.6, 0.4)
        if tooltip.Show then tooltip:Show() end
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, E:Guard("reserve tooltip", AddLine))
elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", E:Guard("reserve tooltip", AddLine))
    if ItemRefTooltip then ItemRefTooltip:HookScript("OnTooltipSetItem", E:Guard("reserve tooltip", AddLine)) end
end

-- An item's id from its name, among what's reserved (the auction and mail
-- slots only give a name on older clients). Pure but for names.
function CPJ.ByName(reserved, name, nameOf)
    if type(name) ~= "string" then return nil end
    nameOf = nameOf or WS.Name
    for id in pairs(reserved) do if nameOf(id) == name then return id end end
    return nil
end

-- Reserved items in your bags, as text, or nil. Pure but for have and names.
function CPJ.MerchantText(reserved, have, nameOf)
    nameOf = nameOf or WS.Name
    local parts = {}
    for id, r in pairs(reserved) do
        if (have(id) or 0) > 0 and r.n > 0 then parts[#parts + 1] = ("%s (%d)"):format(nameOf(id), r.n) end
    end
    if #parts == 0 then return nil end
    table.sort(parts)
    return (L["Reserved for your crafting projects, don't sell: %s."]):format(table.concat(parts, ", "))
end

CPJ.merchantOpen = false
CPJ.before = {}       -- counts of reserved items when the merchant opened
CPJ.warned = {}       -- items warned about this visit

E:OnGameEvent("MERCHANT_SHOW", "CraftProjects", function()
    CPJ.merchantOpen, CPJ.warned, CPJ.before = true, {}, {}
    if not WarnOn() then return end
    local list = CPJ:ReservedNow()
    for id, r in pairs(list) do CPJ.before[id] = { have = WS.Have(id), r = r } end
    local text = CPJ.MerchantText(list, WS.Have)
    if text then Say(text) end
end)
E:OnGameEvent("MERCHANT_CLOSED", "CraftProjects", function() CPJ.merchantOpen = false end)

-- After something left your bags at a merchant: the reservations it broke.
function CPJ:CheckSold()
    if not (self.merchantOpen and WarnOn()) then return end
    -- Against what's set aside now: crafting uses materials up (and the
    -- project needs fewer), and a removed project sets nothing aside.
    local list = self:ReservedNow()
    for id, before in pairs(self.before) do
        local now = WS.Have(id)
        local r = list[id]
        if r and now < before.have and now < math.max(r.n, r.need or 0) and not self.warned[id] then
            self.warned[id] = true
            Warn((L["You sold %s, set aside (%s). Buy it back on the merchant's Buyback tab."]):format(WS.Name(id), WhyText(r)))
        end
        before.have = now
    end
end

E:OnGameEvent("BAG_UPDATE_DELAYED", "CraftProjects", function()
    cache = nil
    if CPJ.merchantOpen then CPJ:CheckSold() end
end)

-- Something put in the auction's sell slot or a letter.
function CPJ:CheckGiving(name, count, id, where)
    if not WarnOn() then return end
    local list = self:ReservedNow()
    id = tonumber(id) or CPJ.ByName(list, name)
    if not id then return end
    local r = CPJ.Short(list, id, WS.Have(id), count or 1)
    local key = where .. ":" .. id
    if r and not self.warned[key] then
        self.warned[key] = true
        Warn((L["%s is set aside (%s): %d. Giving it up leaves you short."]):format(WS.Name(id), WhyText(r), r.n))
    end
end

E:OnGameEvent("NEW_AUCTION_UPDATE", "CraftProjects", function()
    if not GetAuctionSellItemInfo then return end
    local name, _, count = GetAuctionSellItemInfo()
    name, count = Plain(name), Plain(count)
    if name then CPJ:CheckGiving(name, count, nil, "auction") end
end)
E:OnGameEvent("AUCTION_HOUSE_SHOW", "CraftProjects", function() CPJ.warned = {} end)
E:OnGameEvent("MAIL_SHOW", "CraftProjects", function() CPJ.warned = {} end)
E:OnGameEvent("MAIL_SEND_INFO_UPDATE", "CraftProjects", function()
    if not GetSendMailItem then return end
    for i = 1, (ATTACHMENTS_MAX_SEND or 12) do
        -- name, itemID, texture, count; older clients: name, texture, count.
        local name, b, c, d = GetSendMailItem(i)
        name, b, c, d = Plain(name), Plain(b), Plain(c), Plain(d)
        local itemId, count = nil, c
        if type(b) == "number" then itemId, count = b, d end
        if name then CPJ:CheckGiving(name, tonumber(count) or 1, itemId, "mail") end
    end
end)

-- Finished projects are noticed a few seconds after your bags change.
CPJ.dirty = false
E:OnGameEvent("BAG_UPDATE", "CraftProjects", function() CPJ.dirty = true end)
E:RegisterNavigationTask("craftProjects", 5, function() return CPJ.dirty end, function()
    CPJ.dirty = false
    CPJ:Check()
end)
