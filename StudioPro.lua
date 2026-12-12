-- AetherGuide/StudioPro.lua
-- Route studio, more tools (7.0 phase 09), built on the 6.0 studio
-- (GuideStudio.lua), the route editor (RouteEditor.lua), versions and the
-- step-by-step compare. Everything here works on routes you own or on the
-- editor's draft; a pack's route is only read (copy it first with /ag edit).
--   Quest chains (7081)   /ag studio chain: the draft's quests as a tree of
--                         what needs what, from the steps' own "after" and
--                         from the quest data; link, unlink, fill from the
--                         quest data, add a quest or a whole chain.
--   Batch edit (7082)     /ag studio batch: pick several of your routes and
--                         change their category, levels, side, next route or
--                         a word in their notes at once. Each route is
--                         checked before and after; a change that breaks a
--                         route is left out. Versions keep the route before.
--   Templates (7083)      /ag studio template: start a route from a shape
--                         (questing zone, dungeon run, farm, class visit,
--                         two paths) or from one you saved.
--   Merge (7084)          /ag studio merge <route> to <route>: one route from
--                         two, lined up step by step; steps both have that
--                         differ are listed as conflicts to settle.
--   Difference view (7085) /ag studio diff: two routes side by side, every
--                         change sorted into steps, places, requirements and
--                         instructions.
--   Route summary (7086)  /ag studio doc: a readable summary written from the
--                         route itself, ready to copy.
-- The rest (test scenarios, reference check, translations, publishing and
-- the /ag studio command itself) is in StudioPublish.lua.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local SP = E.StudioPro or {}
E.StudioPro = SP

SP.MAX_BATCH = 50       -- routes in one batch
SP.MAX_TEMPLATES = 20   -- your own templates kept
SP.CHAIN_DEPTH = 10     -- quest data followed this many quests back
SP.CHAIN_MAX = 25       -- quests one "chain add" may add
SP.MAX_LINES = 400      -- lines in one window

local function GS() return E.GuideStudio end
local function Editor() return E.RouteEditor end
local function Clean(s) return (tostring(s or ""):gsub("|", "/")) end
local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
SP.Clean, SP.Trim = Clean, Trim

function SP.Say(text) E:Print(text) end
local Say = SP.Say

local function List(v)
    if v == nil then return {} end
    if type(v) == "table" then return v end
    return { v }
end
SP.List = List

-- Saved data: AetherGuideDB.studioPro = { batch, templates, scenarios,
-- published, author }. Each part is capped where it is filled.
function SP.Store()
    if type(AetherGuideDB) ~= "table" then return {} end
    local s = AetherGuideDB.studioPro
    if type(s) ~= "table" then s = {}; AetherGuideDB.studioPro = s end
    return s
end

local function Now() return (time and time()) or (os and os.time and os.time()) or 0 end
SP.Now = Now

function SP.QuestName(q)
    local t = E.QuestTitle and E:QuestTitle(q)
    if type(t) == "string" and t ~= "" then return Clean(t) end
    return "#" .. tostring(q)
end

function SP.MapName(m)
    m = tonumber(m)
    if not m then return nil end
    local ok, info = pcall(function() return C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m) end)
    info = ok and info
    return type(info) == "table" and info.name and E.Plain(info.name) or nil
end

-- A step's place: map and percent x, y, or nil.
function SP.Place(s)
    local m = tonumber(s.zoneMapId) or 0
    if m <= 0 or not tonumber(s.x) or not tonumber(s.y) then return nil end
    local scale = s.coordUnit == "normalized" and 100 or 1
    return m, s.x * scale, s.y * scale
end

function SP.PlaceText(s)
    local m, x, y = SP.Place(s)
    if not m then
        if s.gameWaypoint then return L["the game's quest marker"] end
        return L["no place"]
    end
    return ("%s %.1f, %.1f"):format(SP.MapName(m) or L["Map %d"]:format(m), x, y)
end

function SP.Describe(s)
    local text = E.DescribeStep and E:DescribeStep(s)
    return Clean(text or s.note or s.action)
end

-- The route the commands mean: "draft" (or nothing, when the editor has one)
-- is the editor's draft; otherwise a route by id or part of its title.
function SP.FindRoute(text, preferDraft)
    text = Trim(text)
    local ED = Editor()
    local low = text:lower()
    if (low == "" and preferDraft ~= false) or low == "draft" then
        if ED and ED.work then return ED.work, true end
        if low == "draft" then return nil end
    end
    if low == "" then return E:GetActiveGuide() end
    if E.GetGuide and E:GetGuide(text) then return E:GetGuide(text) end
    local RC = E.RouteCompare
    return RC and RC:Find(text) or nil
end

-- A window from the shared list window (Guidance.lua), or chat lines when
-- there's no window (tests, or before the UI is up).
function SP.Show(name, title, columns, buttons)
    local G = E.Guidance
    local w = G and G.ListWindow and G:ListWindow(name, title, #columns)
    for _, col in ipairs(columns) do
        while #col > SP.MAX_LINES do table.remove(col) end
    end
    if not w then
        for _, line in ipairs(columns[1] or {}) do AetherGuide.Out(line) end
        return nil
    end
    w:SetColumns(columns)
    local list = {}
    for _, b in ipairs(buttons or {}) do list[#list + 1] = b end
    list[#list + 1] = { L["Close"], function() w:Hide() end }
    w:SetButtons(list)
    w:Show()
    return w
end

local function Color(code, text) return E:ThemeText("|cff" .. code) .. text .. "|r" end
SP.Color = Color

---------------------------------------------------------------------------
-- Saving a route you own (batch edits, publishing). The same steps as the
-- editor's Save: AG2 text, read back, the version before kept. Progress on
-- the route is kept unless its steps changed.
---------------------------------------------------------------------------
local function OwnStores()
    if type(AetherGuideDB) ~= "table" then return nil end
    AetherGuideDB.importedGuides = AetherGuideDB.importedGuides or {}
    AetherGuideDB.recordedGuides = AetherGuideDB.recordedGuides or {}
    return AetherGuideDB.importedGuides, AetherGuideDB.recordedGuides
end

function SP.IsOwn(id)
    local imported, recorded = OwnStores()
    return imported ~= nil and (imported[id] ~= nil or recorded[id] ~= nil)
end

function SP.OwnIds()
    local imported, recorded = OwnStores()
    local out, seen = {}, {}
    for _, t in ipairs({ imported or {}, recorded or {} }) do
        for id in pairs(t) do
            if not seen[id] and E:GetGuide(id) then seen[id] = true; out[#out + 1] = id end
        end
    end
    table.sort(out)
    return out
end

function SP.SaveOwn(guide)
    local imported, recorded = OwnStores()
    if not imported then return false, L["Nothing to save."] end
    if not SP.IsOwn(guide.id) then return false, L["Only your own routes can be changed here. Copy it first with /ag edit."] end
    local text, err = E:ExportGuideToString(guide)
    if not text then return false, err end
    local parsed, perr = E:ParseGuideString(text)
    if not parsed then return false, perr end
    local before = imported[guide.id] or recorded[guide.id]
    if type(before) == "table" then before = E:ExportGuideToString(before) end
    local old = type(before) == "string" and E:ParseGuideString(before) or E:GetGuide(guide.id)
    local G = GS()
    if G and type(before) == "string" and before ~= text and old then G:Snapshot(guide.id, before, old.title, #old.steps) end
    local db = AetherGuideCharDB
    local active = db and db.activeGuideId == guide.id
    -- Your place moves with its steps (Development.lua, 9034).
    local carry = false
    local loaded = E:GetGuide(guide.id)
    if loaded then
        carry = E.NoteRouteLayoutBeforeEdit and E:NoteRouteLayoutBeforeEdit(loaded)
        E:UnregisterGuide(guide.id)
    end
    imported[guide.id] = text
    recorded[guide.id] = nil
    E:RegisterGuide(parsed)
    if carry then E:CarryRouteProgress(parsed) end
    if active then E:SelectGuide(guide.id, db.stepIndex) end
    return true, parsed
end

-- Put a route in the editor as a new draft. Refuses when the editor holds
-- unsaved work.
function SP.OpenDraft(work, originalId)
    local ED = Editor()
    if not ED then return false, L["The route editor isn't loaded."] end
    if ED.work and ED.dirty and ED.work ~= work then
        return false, L["save or close the route you're editing first (/ag edit)."]
    end
    ED.work, ED.originalId, ED.dirty, ED.copyOf = work, originalId, true, nil
    ED.sel = #work.steps > 0 and 1 or nil
    if ED.Open then pcall(ED.Open, ED, false) end
    return true
end

---------------------------------------------------------------------------
-- 7081 Quest chains
---------------------------------------------------------------------------
-- The quests usually done before quest q, from the add-on's quest data.
function SP.RefPre(q)
    local Q = E.GuideQuality
    local r = Q and Q.Reference and Q:Reference(q)
    return r and r.pre or {}
end

function SP.RefSide(q)
    local Q = E.GuideQuality
    local r = Q and Q.Reference and Q:Reference(q)
    local side = r and r.side
    if side == "A" then return "Alliance" elseif side == "H" then return "Horde" end
end

-- Each quest of a route: { q, first, accept, complete = {}, turnin, pre = set }
-- in the order the route first names them. Pure.
function SP.QuestSteps(guide)
    local by, order = {}, {}
    for i, s in ipairs(guide.steps or {}) do
        local q = tonumber(s.questId) or 0
        if q > 0 then
            local e = by[q]
            if not e then e = { q = q, first = i, complete = {}, pre = {} }; by[q] = e; order[#order + 1] = e end
            if s.action == "ACCEPT" and not e.accept then e.accept = i end
            if s.action == "COMPLETE" then e.complete[#e.complete + 1] = i end
            if s.action == "TURNIN" and not e.turnin then e.turnin = i end
            for _, p in ipairs(type(s.pre) == "table" and s.pre or {}) do e.pre[p] = true end
        end
    end
    return by, order
end

-- The route's quest dependency chains. Returns { nodes = by quest,
-- order, edges = { { from, to, kind = "route"|"data"|"both", state } },
-- outside = { [q] = { prerequisite quests not in the route } } }.
-- state: "ok", "late" (handed in after the quest starts), "noturnin"
-- (never handed in in the route). Pure apart from the quest data.
function SP.Chains(guide)
    local by, order = SP.QuestSteps(guide)
    local edges, outside = {}, {}
    for _, e in ipairs(order) do
        local seen = {}
        local function add(p, kind)
            if p == e.q then return end
            if seen[p] then
                if seen[p].kind ~= kind then seen[p].kind = "both" end
                return
            end
            local pe = by[p]
            if not pe then
                outside[e.q] = outside[e.q] or {}
                for _, x in ipairs(outside[e.q]) do
                    if x.q == p then
                        if x.kind ~= kind then x.kind = "both" end
                        return
                    end
                end
                table.insert(outside[e.q], { q = p, kind = kind })
                return
            end
            local start = e.accept or e.first
            local state = "ok"
            if not pe.turnin then state = "noturnin"
            elseif pe.turnin > start then state = "late" end
            local edge = { from = p, to = e.q, kind = kind, state = state }
            seen[p] = edge
            edges[#edges + 1] = edge
        end
        local own = {}
        for p in pairs(e.pre) do own[#own + 1] = p end
        table.sort(own)
        for _, p in ipairs(own) do add(p, "route") end
        for _, p in ipairs(SP.RefPre(e.q)) do add(p, "data") end
    end
    return { nodes = by, order = order, edges = edges, outside = outside }
end

-- The chains as a tree: lines with each quest under the quests it needs.
-- A quest that needs two shows under both (marked "see above" the second
-- time). Pure apart from L and quest names.
function SP.ChainLines(guide)
    local c = SP.Chains(guide)
    local kids, hasParent = {}, {}
    for _, ed in ipairs(c.edges) do
        kids[ed.from] = kids[ed.from] or {}
        table.insert(kids[ed.from], ed)
        hasParent[ed.to] = true
    end
    local lines = {}
    local counts = { quests = #c.order, links = #c.edges, late = 0, missing = 0, dataOnly = 0, outside = 0 }
    for _, ed in ipairs(c.edges) do
        if ed.state ~= "ok" then counts.late = counts.late + 1 end
        if ed.kind == "data" then counts.dataOnly = counts.dataOnly + 1 end
    end
    for _, list in pairs(c.outside) do counts.outside = counts.outside + #list end
    local shown = {}
    local function nodeText(e)
        local parts = {}
        if e.accept then parts[#parts + 1] = L["take %d"]:format(e.accept) end
        if #e.complete > 0 then parts[#parts + 1] = L["do %d"]:format(e.complete[1]) end
        if e.turnin then parts[#parts + 1] = L["hand in %d"]:format(e.turnin) end
        return ("%s (%d): %s"):format(SP.QuestName(e.q), e.q, table.concat(parts, ", "))
    end
    local function walk(q, depth, via, stack)
        local e = c.nodes[q]
        local pad = string.rep("   ", depth)
        local mark = depth > 0 and "> " or ""
        local text = pad .. mark .. nodeText(e)
        local notes = {}
        if not e.accept then notes[#notes + 1] = L["no pick-up step"] end
        if not e.turnin then notes[#notes + 1] = L["no hand-in step"]; counts.missing = counts.missing + 1 end
        if via and via.kind == "data" then notes[#notes + 1] = L["link from quest data, not set in the route"] end
        if via and via.state == "late" then notes[#notes + 1] = L["the quest before is handed in later"] end
        if via and via.state == "noturnin" then notes[#notes + 1] = L["the quest before is never handed in"] end
        if #notes > 0 then text = text .. " - " .. table.concat(notes, "; ") end
        local bad = (via and via.state ~= "ok") or not e.turnin
        local color = bad and "ff7777" or (via and via.kind == "data") and "ffd966" or nil
        if shown[q] then
            lines[#lines + 1] = pad .. mark .. Color("999999", nodeText(e) .. " " .. L["(see above)"])
            return
        end
        shown[q] = true
        lines[#lines + 1] = color and Color(color, text) or text
        for _, o in ipairs(c.outside[q] or {}) do
            lines[#lines + 1] = pad .. "   " .. Color("999999", L["needs first, not in this route: %s (%d)"]:format(SP.QuestName(o.q), o.q))
        end
        if stack[q] then return end
        stack[q] = true
        for _, ed in ipairs(kids[q] or {}) do walk(ed.to, depth + 1, ed, stack) end
        stack[q] = nil
    end
    local head = {
        Color("ffd966", Clean(guide.title or guide.id)),
        L["%d quests, %d links between them; %d links need a look, %d come only from the quest data."]
            :format(counts.quests, counts.links, counts.late, counts.dataOnly),
        " ",
    }
    for _, e in ipairs(c.order) do
        if not hasParent[e.q] then walk(e.q, 0, nil, {}) end
    end
    -- Quests that only sit in a loop of links.
    for _, e in ipairs(c.order) do
        if not shown[e.q] then
            lines[#lines + 1] = Color("ff7777", nodeText(e) .. " - " .. L["waits for itself through other quests"])
            shown[e.q] = true
        end
    end
    if #c.order == 0 then lines[#lines + 1] = L["This route has no quest steps yet."] end
    for i = #head, 1, -1 do table.insert(lines, 1, head[i]) end
    return lines, counts, c
end

-- Does quest a need quest b, through the route's own links? Pure.
local function Needs(guide, a, b)
    local by = SP.QuestSteps(guide)
    local seen, stack = {}, { a }
    while #stack > 0 do
        local q = table.remove(stack)
        if q == b then return true end
        if not seen[q] then
            seen[q] = true
            local e = by[q]
            for p in pairs(e and e.pre or {}) do stack[#stack + 1] = p end
        end
    end
    return false
end

-- Quest q (in the route) needs quest p handed in first: "after p" on its
-- pick-up step (its first step when it has none). Returns true, or false
-- and why. Pure.
function SP.Link(guide, q, p)
    q, p = tonumber(q), tonumber(p)
    if not q or not p or q <= 0 or p <= 0 then return false, L["Give two quest IDs."] end
    if q == p then return false, L["A quest can't need itself."] end
    local by = SP.QuestSteps(guide)
    local e = by[q]
    if not e then return false, L["Quest %d isn't in this route."]:format(q) end
    if Needs(guide, p, q) then return false, L["Quest %d already needs quest %d, so that link would go round in a circle."]:format(p, q) end
    local s = guide.steps[e.accept or e.first]
    s.pre = type(s.pre) == "table" and s.pre or {}
    for _, x in ipairs(s.pre) do if x == p then return false, L["That link is already there."] end end
    s.pre[#s.pre + 1] = p
    if s.preNeed then s.preNeed = nil end
    return true
end

-- Take the link "q needs p" off every step of q. Returns how many went.
function SP.Unlink(guide, q, p)
    q, p = tonumber(q), tonumber(p)
    local n = 0
    for _, s in ipairs(guide.steps or {}) do
        if tonumber(s.questId) == q and type(s.pre) == "table" then
            for i = #s.pre, 1, -1 do if s.pre[i] == p then table.remove(s.pre, i); n = n + 1 end end
            if #s.pre == 0 then s.pre, s.preNeed = nil, nil
            elseif s.preNeed and s.preNeed > #s.pre then s.preNeed = #s.pre end
        end
    end
    return n
end

-- Set every link the quest data knows between quests of the route. Returns
-- how many were added.
function SP.Fill(guide)
    local c = SP.Chains(guide)
    local n = 0
    for _, ed in ipairs(c.edges) do
        if ed.kind == "data" and SP.Link(guide, ed.to, ed.from) then n = n + 1 end
    end
    return n
end

-- The steps for one quest: pick up, do, hand in. Places come from the
-- add-on's quest point data when it has them; otherwise the step uses the
-- game's own quest marker. Pure apart from the data.
function SP.QuestStepsFor(q)
    local out = {}
    for _, action in ipairs({ "ACCEPT", "COMPLETE", "TURNIN" }) do
        local s = { action = action, questId = q }
        local p = E.GuidePointReference and E.GuidePointReference[tostring(q) .. ":" .. action]
        if type(p) == "table" and tonumber(p[1]) and tonumber(p[2]) and tonumber(p[3]) then
            s.zoneMapId, s.x, s.y = p[1], p[2], p[3]
            if type(p[5]) == "string" and p[5] ~= "" and action ~= "COMPLETE" then
                s.noteTpl = action == "ACCEPT" and "accept_from" or "turnin_to"
                s.noteArgs = { npc = p[5] }
            end
        else
            s.gameWaypoint = true
        end
        out[#out + 1] = s
    end
    return out
end

-- Add quest q at the end of the route (or after step `after`). Nothing when
-- the route has it already. Returns how many steps were added, or nil and
-- why.
function SP.AddQuest(guide, q, after)
    q = tonumber(q)
    if not q or q <= 0 or q % 1 ~= 0 then return nil, L["A quest ID is a whole number."] end
    local by = SP.QuestSteps(guide)
    if by[q] then return 0 end
    local side = SP.RefSide(q)
    if side and guide.faction and guide.faction ~= "Both" and guide.faction ~= side then
        return nil, L["Quest %d is for the other side."]:format(q)
    end
    guide.steps = guide.steps or {}
    local at = math.max(0, math.min(tonumber(after) or #guide.steps, #guide.steps))
    for i, s in ipairs(SP.QuestStepsFor(q)) do table.insert(guide.steps, at + i, s) end
    return 3
end

-- Add quest q and the quests the data says come before it, earliest first,
-- each linked to the ones it needs. Returns the quests added, or nil and why.
function SP.AddChain(guide, q)
    q = tonumber(q)
    if not q or q <= 0 then return nil, L["A quest ID is a whole number."] end
    local order, seen, n = {}, {}, 0
    local function visit(x, depth)
        if seen[x] or depth > SP.CHAIN_DEPTH or n >= SP.CHAIN_MAX then return end
        seen[x] = true
        for _, p in ipairs(SP.RefPre(x)) do visit(p, depth + 1) end
        n = n + 1
        order[#order + 1] = x
    end
    visit(q, 0)
    local added = {}
    for _, x in ipairs(order) do
        local count = SP.AddQuest(guide, x)
        if count and count > 0 then added[#added + 1] = x end
    end
    local by = SP.QuestSteps(guide)
    for _, x in ipairs(order) do
        if by[x] then
            for _, p in ipairs(SP.RefPre(x)) do if by[p] then SP.Link(guide, x, p) end end
        end
    end
    return added
end

function SP:ShowChains(guide)
    local lines = SP.ChainLines(guide)
    SP.Show("AetherGuideStudioChains", L["Quest chains"], { lines }, {
        { L["Fill links"], function()
            local ED = Editor()
            if not (ED and ED.work == guide) then return Say(L["Open the route in the editor to change its chains (/ag edit)."]) end
            local n = SP.Fill(guide)
            ED.dirty = true
            if ED.Refresh then pcall(ED.Refresh) end
            Say(L["%d links added from the quest data."]:format(n))
            SP:ShowChains(guide)
        end },
    })
end

function SP:ChainCommand(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    local ED = Editor()
    if word == "" or word == "show" then
        local guide = SP.FindRoute(arg)
        if not guide then return Say(L["Open a route in the editor or pick one first."]) end
        return SP:ShowChains(guide)
    end
    local work = ED and ED.work
    if not work then return Say(L["Open a route in the editor to change its chains (/ag edit)."]) end
    local function done(text)
        ED.dirty = true
        if ED.Refresh then pcall(ED.Refresh) end
        Say(text)
    end
    if word == "link" or word == "unlink" then
        local q, p = arg:match("^(%d+)%D+(%d+)")
        if not q then return Say(L["/ag studio chain link <quest> after <quest>"]) end
        if word == "unlink" then
            local n = SP.Unlink(work, q, p)
            if n == 0 then return Say(L["That link isn't there."]) end
            return done(L["link removed."])
        end
        local ok, err = SP.Link(work, q, p)
        if not ok then return Say(err) end
        return done(L["%s now waits for %s."]:format(SP.QuestName(tonumber(q)), SP.QuestName(tonumber(p))))
    elseif word == "fill" then
        return done(L["%d links added from the quest data."]:format(SP.Fill(work)))
    elseif word == "add" then
        local q, full = arg:match("^(%d+)%s*(%a*)")
        if not q then return Say(L["/ag studio chain add <quest id> [full]"]) end
        if full and full:lower() == "full" then
            local added, err = SP.AddChain(work, q)
            if not added then return Say(err) end
            return done(L["%d quests added with their links."]:format(#added))
        end
        local n, err = SP.AddQuest(work, q)
        if not n then return Say(err) end
        if n == 0 then return Say(L["That quest is in the route already."]) end
        return done(L["%s added: pick up, do and hand in."]:format(SP.QuestName(tonumber(q))))
    end
    Say(L["/ag studio chain [show], link <quest> after <quest>, unlink, fill, add <quest> [full]"])
end

---------------------------------------------------------------------------
-- 7082 Batch edit
---------------------------------------------------------------------------
function SP.Batch()
    local s = SP.Store()
    if type(s.batch) ~= "table" then s.batch = {} end
    -- Routes that are gone or aren't yours any more drop out.
    for i = #s.batch, 1, -1 do
        local id = s.batch[i]
        if type(id) ~= "string" or not SP.IsOwn(id) then table.remove(s.batch, i) end
    end
    return s.batch
end

function SP.BatchAdd(id)
    if not SP.IsOwn(id) then return false, L["Only your own routes can be changed here. Copy it first with /ag edit."] end
    local list = SP.Batch()
    for _, x in ipairs(list) do if x == id then return true end end
    if #list >= SP.MAX_BATCH then return false, L["The batch is full (%d routes)."]:format(SP.MAX_BATCH) end
    list[#list + 1] = id
    return true
end

function SP.BatchRemove(id)
    local list = SP.Batch()
    for i = #list, 1, -1 do if list[i] == id then table.remove(list, i); return true end end
    return false
end

-- Read a change: category <text>, levels <a>-<b>, side alliance|horde|both,
-- next <route id>|none, replace <old> => <new>. Returns { kind, ... } or
-- nil and why. Pure.
function SP.ParseChange(text)
    text = Trim(text)
    local word, arg = text:match("^(%S+)%s*(.-)$")
    word = (word or ""):lower()
    if word == "category" then
        if arg == "" then return nil, L["Give the category's name."] end
        return { kind = "category", value = arg:gsub("[\r\n|]", " ") }
    elseif word == "levels" or word == "level" then
        local a, b = arg:match("^(%d+)%s*%-%s*(%d+)$")
        a, b = tonumber(a), tonumber(b)
        if not a or not b or a < 1 or b > 255 or a > b then return nil, L["Levels go like 10-20."] end
        return { kind = "levels", min = a, max = b }
    elseif word == "side" or word == "faction" then
        local v = ({ alliance = "Alliance", horde = "Horde", both = "Both" })[arg:lower()]
        if not v then return nil, L["The side is alliance, horde or both."] end
        return { kind = "faction", value = v }
    elseif word == "next" then
        if arg == "" then return nil, L["Give the next route's ID, or none."] end
        return { kind = "next", value = arg:lower() == "none" and false or arg }
    elseif word == "replace" then
        local old, new = arg:match("^(.-)%s*=>%s*(.*)$")
        if not old or old == "" then return nil, L["/ag studio batch replace <old words> => <new words>"] end
        return { kind = "replace", old = old, new = new }
    end
    return nil, L["Changes: category, levels, side, next, replace."]
end

local function PlainReplace(s, old, new)
    local out, n, i = {}, 0, 1
    while true do
        local a, b = s:find(old, i, true)
        if not a then break end
        out[#out + 1] = s:sub(i, a - 1)
        out[#out + 1] = new
        n = n + 1
        i = b + 1
    end
    out[#out + 1] = s:sub(i)
    return table.concat(out), n
end

-- Apply a change to a copy of a route. Returns the copy and how many things
-- changed. Pure.
function SP.ApplyChange(guide, change)
    local g = E:CopyRouteData(guide)
    local n = 0
    if change.kind == "category" then
        if g.category ~= change.value then g.category = change.value; n = 1 end
    elseif change.kind == "levels" then
        if g.minLevel ~= change.min or g.maxLevel ~= change.max then g.minLevel, g.maxLevel = change.min, change.max; n = 1 end
    elseif change.kind == "faction" then
        if g.faction ~= change.value then g.faction = change.value; n = 1 end
    elseif change.kind == "next" then
        local v = change.value or nil
        if g.nextGuideId ~= v then g.nextGuideId = v; n = 1 end
    elseif change.kind == "replace" then
        for _, s in ipairs(g.steps or {}) do
            if type(s.note) == "string" then
                local t, k = PlainReplace(s.note, change.old, change.new)
                if k > 0 then s.note = t ~= "" and t or nil; n = n + k end
            end
        end
        if type(g.title) == "string" then
            local t, k = PlainReplace(g.title, change.old, change.new)
            if k > 0 and t ~= "" then g.title = t; n = n + k end
        end
    end
    return g, n
end

local function IssueKeys(g)
    local G = GS()
    local set = {}
    if not (G and G.RouteIssues) then return set end
    for _, p in ipairs(G.RouteIssues(g, true)) do set[p.kind .. ":" .. tostring(p.step)] = p.text end
    return set
end

-- What a change would do to each route of the batch: { { id, title, count,
-- ok, why } }. A route is left out when the change makes it invalid, adds a
-- problem it didn't have, or has unsaved edits in the editor. Pure apart from
-- the routes it reads.
function SP.BatchPlan(ids, change)
    local rows = {}
    local ED = Editor()
    for _, id in ipairs(ids) do
        local guide = E:GetGuide(id)
        local row = { id = id, title = guide and guide.title or id, count = 0, ok = false }
        if not guide then row.why = L["That route isn't loaded."]
        elseif ED and ED.work and ED.dirty and (ED.originalId == id or ED.work.id == id) then
            row.why = L["It has unsaved changes in the editor."]
        else
            local g, n = SP.ApplyChange(guide, change)
            row.count, row.guide = n, g
            if n == 0 then row.why = L["Nothing to change."]
            else
                local valid, err = E:ValidateRouteData(g)
                if not valid then row.why = L["The change would break it: %s"]:format(Clean(err))
                else
                    local before, after = IssueKeys(guide), IssueKeys(g)
                    for k, text in pairs(after) do
                        if not before[k] then row.why = L["The change would add a problem: %s"]:format(text); break end
                    end
                    if change.kind == "next" and change.value and not E:GetGuide(change.value) then
                        row.why = L["There's no route with the ID %s."]:format(Clean(change.value))
                    end
                    local G = GS()
                    if change.kind == "next" and change.value and G and G.NextLoop and G.NextLoop(g) then
                        row.why = L["This route's next route leads back to a route already played, so it never ends."]
                    end
                    row.ok = row.why == nil
                end
            end
        end
        rows[#rows + 1] = row
    end
    return rows
end

function SP.BatchLines(rows, applied)
    local lines, ok = {}, 0
    for _, r in ipairs(rows) do
        if r.ok then
            ok = ok + 1
            lines[#lines + 1] = Color("66ff99", ("%s: %s"):format(Clean(r.title),
                applied and L["changed (%d)"]:format(r.count) or L["will change (%d)"]:format(r.count)))
        else
            lines[#lines + 1] = Color(r.count == 0 and "999999" or "ff7777", ("%s: %s"):format(Clean(r.title), r.why or "?"))
        end
    end
    table.insert(lines, 1, L["%d of %d routes."]:format(ok, #rows))
    return lines, ok
end

-- 9.0 (9033): a change across routes is shown first (preview), then made
-- (apply) with each route's text before kept, so the last one can be taken
-- back (undo) as a whole; a route changed again since is left alone. Every
-- apply and undo is written to an audit trail: when, what, which routes
-- changed and which were left out. The trail keeps the last SP.MAX_AUDIT.
SP.MAX_AUDIT = 30          -- audit entries kept
SP.MAX_AUDIT_IDS = 50      -- route ids named per entry
SP.MAX_UNDO_TEXT = 262144  -- a route bigger than this isn't kept for undo

function SP.Audit()
    local s = SP.Store()
    if type(s.audit) ~= "table" then s.audit = {} end
    return s.audit
end

function SP.AddAudit(entry)
    local list = SP.Audit()
    entry.at = entry.at or Now()
    list[#list + 1] = entry
    while #list > SP.MAX_AUDIT do table.remove(list, 1) end
    return entry
end

local function AuditIds(ids)
    local out = {}
    for i = 1, math.min(#ids, SP.MAX_AUDIT_IDS) do out[i] = ids[i] end
    return out, math.max(0, #ids - SP.MAX_AUDIT_IDS)
end

-- Save the planned rows (SP.BatchPlan) that are ok. tool: "batch" or
-- "replace"; what: the change as typed. Keeps the undo and the audit entry.
-- Returns how many routes changed.
function SP.ApplyRows(rows, what, tool)
    local imported = type(AetherGuideDB) == "table" and AetherGuideDB.importedGuides or {}
    local recorded = type(AetherGuideDB) == "table" and AetherGuideDB.recordedGuides or {}
    local undo = { at = Now(), what = Clean(what), tool = tool, routes = {} }
    local changed, left, n = {}, {}, 0
    for _, r in ipairs(rows) do
        if r.ok and r.guide then
            local before = imported[r.id] or recorded[r.id]
            if type(before) == "table" then before = E:ExportGuideToString(before) end
            local ok, err = SP.SaveOwn(r.guide)
            if ok then
                n = n + 1
                changed[#changed + 1] = r.id
                local after = imported[r.id]
                if type(before) == "string" and #before <= SP.MAX_UNDO_TEXT and type(after) == "string" then
                    undo.routes[#undo.routes + 1] = { id = r.id, before = before, after = after }
                end
            else
                r.ok, r.why = false, Clean(err)
                left[#left + 1] = r.id
            end
        elseif r.count and r.count > 0 then
            left[#left + 1] = r.id
        end
    end
    if n > 0 then SP.Store().undo = undo end
    local ids, more = AuditIds(changed)
    local skipped = AuditIds(left)
    SP.AddAudit({ action = "apply", tool = tool, what = Clean(what), routes = ids, more = more, left = skipped, count = n })
    return n
end

-- Take the last apply back. Returns restored, left (nil when there is
-- nothing to take back).
function SP.Rollback()
    local s = SP.Store()
    local undo = type(s.undo) == "table" and s.undo or nil
    if not undo then return nil end
    local imported = type(AetherGuideDB) == "table" and AetherGuideDB.importedGuides or {}
    local done, left, back, kept = 0, 0, {}, {}
    for _, r in ipairs(type(undo.routes) == "table" and undo.routes or {}) do
        local g = type(r) == "table" and imported[r.id] == r.after and E:ParseGuideString(r.before)
        if g and SP.SaveOwn(g) then done = done + 1; back[#back + 1] = r.id
        else left = left + 1; kept[#kept + 1] = type(r) == "table" and r.id or "?" end
    end
    s.undo = nil
    local ids, more = AuditIds(back)
    SP.AddAudit({ action = "undo", tool = undo.tool, what = undo.what, routes = ids, more = more, left = (AuditIds(kept)), count = done })
    return done, left
end

function SP.BatchApply(rows, what)
    return SP.ApplyRows(rows, what or "", "batch")
end

-- The audit trail as lines, newest first. Pure apart from the date.
function SP.AuditLines(max)
    local list = SP.Audit()
    local out = {}
    local G = GS()
    for i = #list, 1, -1 do
        if max and #out >= max then break end
        local e = list[i]
        if type(e) == "table" then
            local when = G and G.When and G.When(e.at) or tostring(e.at or "?")
            local tool = e.tool == "replace" and L["search and replace"] or L["batch edit"]
            local head = e.action == "undo" and L["%s: %s taken back (%s), %d routes."] or L["%s: %s applied (%s), %d routes."]
            out[#out + 1] = head:format(when, tool, Clean(e.what or ""), tonumber(e.count) or 0)
            local names = {}
            for _, id in ipairs(type(e.routes) == "table" and e.routes or {}) do names[#names + 1] = Clean(id) end
            if #names > 0 then
                out[#out + 1] = "    " .. L["Changed: %s"]:format(table.concat(names, ", ") .. ((tonumber(e.more) or 0) > 0 and (" " .. L["and %d more"]:format(e.more)) or ""))
            end
            local skipped = {}
            for _, id in ipairs(type(e.left) == "table" and e.left or {}) do skipped[#skipped + 1] = Clean(id) end
            if #skipped > 0 then out[#out + 1] = "    " .. L["Left alone: %s"]:format(table.concat(skipped, ", ")) end
        end
    end
    if #out == 0 then out[1] = L["No batch edit or search and replace was applied yet."] end
    return out
end

function SP:BatchCommand(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    if word == "add" or word == "remove" then
        local g = SP.FindRoute(arg, false)
        if not g then return Say(L["That route isn't loaded."]) end
        if word == "remove" then
            SP.BatchRemove(g.id)
            return Say(L["%s left out of the batch."]:format(Clean(g.title)))
        end
        local ok, err = SP.BatchAdd(g.id)
        if not ok then return Say(err) end
        return Say(L["%s is in the batch (%d routes)."]:format(Clean(g.title), #SP.Batch()))
    elseif word == "all" then
        local n = 0
        for _, id in ipairs(SP.OwnIds()) do if SP.BatchAdd(id) then n = n + 1 end end
        return Say(L["%d of your routes are in the batch."]:format(#SP.Batch()))
    elseif word == "clear" then
        SP.Store().batch = {}
        return Say(L["the batch is empty."])
    elseif word == "preview" or word == "apply" then
        local list = SP.Batch()
        if #list == 0 then return Say(L["the batch is empty. /ag studio batch add <route> or all."]) end
        local change, err = SP.ParseChange(arg)
        if not change then return Say(err) end
        local rows = SP.BatchPlan(list, change)
        if word == "apply" then SP.BatchApply(rows, arg) end
        local lines, ok = SP.BatchLines(rows, word == "apply")
        SP.Show("AetherGuideStudioBatch", word == "apply" and L["Batch edit: done"] or L["Batch edit: preview"], { lines })
        if word == "preview" then Say(L["%d routes would change. /ag studio batch apply %s does it."]:format(ok, arg))
        else Say(L["/ag studio batch undo takes it back; /ag studio batch log lists what was changed."]) end
        return rows
    elseif word == "undo" then
        local done, left = SP.Rollback()
        if not done then return Say(L["There's no change to take back."]) end
        Say(L["%d routes are back as they were."]:format(done))
        if left > 0 then Say(L["%d routes were changed again since, so they were left alone (/ag versions has their earlier versions)."]:format(left)) end
        return done, left
    elseif word == "log" then
        SP.Show("AetherGuideStudioAudit", L["Changes across routes"], { SP.AuditLines() })
        return SP.Audit()
    end
    local list = SP.Batch()
    if #list == 0 then
        return Say(L["the batch is empty. /ag studio batch add <route>, all, preview <change>, apply <change>, clear."])
    end
    Say(L["in the batch:"])
    for i, id in ipairs(list) do
        local g = E:GetGuide(id)
        AetherGuide.Out(("  %d. %s"):format(i, Clean(g and g.title or id)))
    end
    Say(L["changes: category <name>, levels <a>-<b>, side <alliance||horde||both>, next <route id||none>, replace <old> => <new>."])
    Say(L["batch undo takes the last change back; batch log lists every change made."])
end

---------------------------------------------------------------------------
-- 7083 Templates
---------------------------------------------------------------------------
-- Built-in shapes. Steps are placed where you stand; the notes say what to
-- put there. No quests, NPCs or places are filled in for you.
SP.TEMPLATES = {
    { id = "zone", name = L["Questing zone"], steps = {
        { action = "TRAVEL", note = L["Go to the zone's first quest hub."] },
        { action = "CHECKLIST", note = L["Add the hub's quests with /ag studio chain add <quest id>."] },
        { action = "TRAVEL", note = L["Go to the next quest hub."] },
    } },
    { id = "dungeon", name = L["Dungeon run"], steps = {
        { action = "CHECKLIST", note = L["Pick up the dungeon's quests and find a group."] },
        { action = "TRAVEL", note = L["Go to the dungeon's entrance."] },
        { action = "CHECKLIST", note = L["Clear the dungeon."] },
        { action = "TRAVEL", note = L["Hand in the dungeon's quests."] },
    } },
    { id = "farm", name = L["Farming loop"], steps = {
        { action = "TRAVEL", note = L["Go to the farming spot."] },
        { action = "CHECKLIST", note = L["Farm until your bags are full."] },
        { action = "HEARTH", note = L["Hearth back to town and sell."] },
    } },
    { id = "class", name = L["Class visit"], class = true, steps = {
        { action = "TRAVEL", note = L["Go to your class trainer."] },
        { action = "TRAIN" },
    } },
    { id = "paths", name = L["Two paths"], paths = true, steps = {
        { action = "TRAVEL", note = L["Where both paths start."] },
        { action = "TRAVEL", note = L["The first path."], choice = "first" },
        { action = "TRAVEL", note = L["The second path."], choice = "second" },
        { action = "TRAVEL", note = L["Where both paths meet again."] },
    } },
}

local function PlayerPlace()
    local mapId = C_Map and C_Map.GetBestMapForUnit and E.Plain(C_Map.GetBestMapForUnit("player"))
    if not mapId then return nil end
    local pos = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(mapId, "player")
    if not pos then return nil end
    local x, y = pos.x, pos.y
    if pos.GetXY then x, y = pos:GetXY() end
    x, y = E.Plain(x), E.Plain(y)
    if type(x) ~= "number" or type(y) ~= "number" then return nil end
    return mapId, tonumber(("%.1f"):format(x * 100)), tonumber(("%.1f"):format(y * 100))
end

function SP.UserTemplates()
    local s = SP.Store()
    if type(s.templates) ~= "table" then s.templates = {} end
    return s.templates
end

function SP.TemplateNames()
    local out = {}
    for _, t in ipairs(SP.TEMPLATES) do out[#out + 1] = { id = t.id, name = t.name, builtin = true } end
    local mine = {}
    for name, v in pairs(SP.UserTemplates()) do if type(v) == "table" and type(v.text) == "string" then mine[#mine + 1] = name end end
    table.sort(mine)
    for _, name in ipairs(mine) do out[#out + 1] = { id = name, name = name } end
    return out
end

-- A new route from template `id` (built-in id or your template's name), as
-- `who` ({ faction, class, level }) at map/x/y. Returns the route or nil and
-- why. Pure apart from the saved templates.
function SP.FromTemplate(id, who, map, x, y)
    id = Trim(id)
    who = who or {}
    local ED = Editor()
    local function newId(base)
        if ED and ED.UniqueId then return ED:UniqueId(base) end
        return base
    end
    local lvl = tonumber(who.level) or 1
    local work
    for _, t in ipairs(SP.TEMPLATES) do
        if t.id == id:lower() then
            work = { id = newId("my_" .. t.id), title = t.name, category = L["My Routes"],
                faction = who.faction or "Both", minLevel = lvl, maxLevel = math.min(60, lvl + 5), steps = {} }
            if t.paths then
                work.choices = { { group = "way", text = L["Which way?"], options = {
                    { id = "first", text = L["First path"] }, { id = "second", text = L["Second path"] } } } }
            end
            for _, shape in ipairs(t.steps) do
                local s = { action = shape.action, questId = 0, note = shape.note, choice = shape.choice }
                if map then s.zoneMapId, s.x, s.y = map, x, y end
                if t.class and who.class then s.class = who.class end
                work.steps[#work.steps + 1] = s
            end
            break
        end
    end
    if not work then
        local own = SP.UserTemplates()[id]
        if type(own) ~= "table" or type(own.text) ~= "string" then return nil, L["There's no template with that name."] end
        local g, err = E:ParseGuideString(own.text)
        if not g then return nil, L["That template is damaged and can't be opened."] end
        g.id = newId("my_" .. tostring(g.id))
        g.publish = nil
        work = g
    end
    return work
end

function SP.SaveTemplate(name, guide)
    name = Trim(name):gsub("|", "/")
    if name == "" then return false, L["Give the template a name."] end
    local copy = E:CopyRouteData(guide)
    copy.publish = nil
    local text, err = E:ExportGuideToString(copy)
    if not text then return false, Clean(err) end
    local all = SP.UserTemplates()
    if not all[name] then
        local n, oldest, oldestAt = 0, nil, nil
        for k, v in pairs(all) do
            n = n + 1
            local at = type(v) == "table" and tonumber(v.at) or 0
            if not oldestAt or at < oldestAt then oldest, oldestAt = k, at end
        end
        if n >= SP.MAX_TEMPLATES and oldest then all[oldest] = nil end
    end
    all[name] = { text = text, at = Now(), steps = #copy.steps }
    return true
end

function SP:TemplateCommand(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    if word == "use" or word == "new" then
        local map, x, y = PlayerPlace()
        local who = { faction = UnitFactionGroup and E.Plain(UnitFactionGroup("player")),
            class = UnitClass and E.Plain(select(2, UnitClass("player"))), level = UnitLevel and E.Plain(UnitLevel("player")) }
        local work, err = SP.FromTemplate(arg, who, map, x, y)
        if not work then return Say(err) end
        local ok, why = SP.OpenDraft(work, nil)
        if not ok then return Say(why) end
        return Say(L["a new route from the template is open in the editor. Nothing is saved until you press Save."])
    elseif word == "save" then
        local ED = Editor()
        local guide = ED and ED.work
        if not guide then return Say(L["Open the route to save as a template in the editor first (/ag edit)."]) end
        local ok, err = SP.SaveTemplate(arg, guide)
        if not ok then return Say(err) end
        return Say(L["saved as the template %s."]:format(Clean(Trim(arg))))
    elseif word == "delete" then
        local all = SP.UserTemplates()
        if not all[Trim(arg)] then return Say(L["There's no template with that name."]) end
        all[Trim(arg)] = nil
        return Say(L["template deleted."])
    end
    Say(L["templates (/ag studio template use <name> starts a route, save <name> keeps the draft's shape, delete <name>):"])
    for _, t in ipairs(SP.TemplateNames()) do
        AetherGuide.Out(("  %s%s"):format(t.builtin and (t.id .. ": ") or "", Clean(t.name)) .. (t.builtin and "" or (" " .. L["(yours)"])))
    end
end

---------------------------------------------------------------------------
-- 7084 Merge
---------------------------------------------------------------------------
-- Are two routes fit to merge? Returns true, or false and why, and notes.
function SP.Compatible(ga, gb)
    local notes = {}
    local fa, fb = ga.faction or "Both", gb.faction or "Both"
    if fa ~= "Both" and fb ~= "Both" and fa ~= fb then
        return false, L["One route is for the Alliance and the other for the Horde."], notes
    end
    local a1, a2 = tonumber(ga.minLevel), tonumber(ga.maxLevel)
    local b1, b2 = tonumber(gb.minLevel), tonumber(gb.maxLevel)
    if a1 and a2 and b1 and b2 and (b1 > a2 + 2 or a1 > b2 + 2) then
        notes[#notes + 1] = L["Their levels don't meet (%d-%d and %d-%d)."]:format(a1, a2, b1, b2)
    end
    return true, nil, notes
end

-- One route from two: the steps lined up as the step compare does; steps
-- both have come once, from the first route; steps only one has keep their
-- place. Returns { guide, conflicts = { { index, a, b, changes, kind } },
-- notes } or nil and why. Pure apart from the editor's ids.
function SP.Merge(ga, gb, newId)
    local G = GS()
    if not (G and G.Diff) then return nil, L["The route studio isn't loaded."] end
    local ok, why, notes = SP.Compatible(ga, gb)
    if not ok then return nil, why end
    local A, B = E:CopyRouteData(ga), E:CopyRouteData(gb)
    local rows = G.Diff(A, B)
    local out = {
        id = newId or ("merge_" .. tostring(ga.id)), title = L["%s + %s"]:format(tostring(ga.title), tostring(gb.title)),
        category = A.category, faction = ((A.faction or "Both") == "Both") and (B.faction or "Both") or A.faction,
        minLevel = math.min(tonumber(A.minLevel) or 255, tonumber(B.minLevel) or 255),
        maxLevel = math.max(tonumber(A.maxLevel) or 0, tonumber(B.maxLevel) or 0),
        nextGuideId = (A.nextGuideId == gb.id) and B.nextGuideId or A.nextGuideId or B.nextGuideId,
        steps = {},
    }
    if out.minLevel == 255 then out.minLevel = nil end
    if out.maxLevel == 0 or not out.minLevel then out.maxLevel = nil end
    if out.nextGuideId == ga.id or out.nextGuideId == gb.id then out.nextGuideId = nil end
    local conflicts = {}
    -- Paths: both routes' choices; the same question with other options
    -- keeps the first route's and says so.
    local groups = {}
    for _, c in ipairs(A.choices or {}) do
        out.choices = out.choices or {}
        out.choices[#out.choices + 1] = c
        groups[c.group] = c
    end
    for _, c in ipairs(B.choices or {}) do
        local mine = groups[c.group]
        if mine then
            local have = {}
            for _, o in ipairs(mine.options) do have[o.id] = true end
            for _, o in ipairs(c.options) do
                if not have[o.id] then
                    mine.options[#mine.options + 1] = o
                    notes[#notes + 1] = L["The option \"%s\" of the second route was added to the path \"%s\"."]:format(Clean(o.text or o.id), Clean(mine.text or mine.group))
                end
            end
        else
            out.choices = out.choices or {}
            out.choices[#out.choices + 1] = c
            groups[c.group] = c
        end
    end
    for _, r in ipairs(rows) do
        if r.kind == "added" then
            out.steps[#out.steps + 1] = B.steps[r.b]
        else
            out.steps[#out.steps + 1] = A.steps[r.a]
            if r.kind == "changed" then
                conflicts[#conflicts + 1] = { index = #out.steps, a = A.steps[r.a], b = B.steps[r.b], changes = r.changes, kind = "differs" }
            end
        end
    end
    -- The same step in both, but in another order: it comes twice now.
    local seen = {}
    for i, s in ipairs(out.steps) do
        local k = G.StepKey(s)
        if seen[k] then
            conflicts[#conflicts + 1] = { index = i, other = seen[k], kind = "twice" }
        else seen[k] = i end
    end
    -- Prerequisites the new order breaks.
    if G.RouteIssues then
        local before = {}
        for _, g in ipairs({ A, B }) do for _, p in ipairs(G.RouteIssues(g, true)) do before[p.kind .. ":" .. tostring(p.ref and G.StepKey(p.ref))] = true end end
        for _, p in ipairs(G.RouteIssues(out, true)) do
            if not before[p.kind .. ":" .. tostring(p.ref and G.StepKey(p.ref))] then
                conflicts[#conflicts + 1] = { index = p.step, kind = "order", text = p.text }
            end
        end
    end
    table.sort(conflicts, function(x, y)
        if (x.index or 0) ~= (y.index or 0) then return (x.index or 0) < (y.index or 0) end
        return x.kind < y.kind
    end)
    return { guide = out, conflicts = conflicts, notes = notes, a = ga, b = gb }
end

-- Settle conflict n of a merge: "theirs" puts the second route's step in.
function SP.Settle(merge, n, theirs)
    local c = merge and merge.conflicts[tonumber(n) or 0]
    if not c then return false, L["There's no conflict with that number."] end
    if c.kind ~= "differs" then return false, L["Fix that one in the editor: it isn't a choice between two steps."] end
    if theirs then merge.guide.steps[c.index] = E:CopyRouteData(c.b) end
    c.settled = theirs and "theirs" or "mine"
    return true
end

function SP.MergeLines(merge)
    local g = merge.guide
    local lines = {
        Color("ffd966", Clean(g.title)),
        L["%d steps; %d conflicts to check."]:format(#g.steps, #merge.conflicts),
    }
    for _, n in ipairs(merge.notes or {}) do lines[#lines + 1] = Color("ffd966", n) end
    lines[#lines + 1] = " "
    for i, c in ipairs(merge.conflicts) do
        if c.kind == "differs" then
            local tag = c.settled == "theirs" and L["using the second route's"] or c.settled == "mine" and L["using the first route's"] or L["not settled"]
            lines[#lines + 1] = Color(c.settled and "66ff99" or "ffd966", L["%d. Step %d differs (%s): %s"]:format(i, c.index, table.concat(c.changes or {}, ", "), tag))
            lines[#lines + 1] = "     " .. L["first: %s, %s"]:format(SP.Describe(c.a), SP.PlaceText(c.a))
            lines[#lines + 1] = "     " .. L["second: %s, %s"]:format(SP.Describe(c.b), SP.PlaceText(c.b))
        elseif c.kind == "twice" then
            lines[#lines + 1] = Color("ff7777", L["%d. Step %d is the same as step %d: both routes have it, in another order. Delete one."]:format(i, c.index, c.other))
        else
            lines[#lines + 1] = Color("ff7777", ("%d. %s"):format(i, c.text or ""))
        end
    end
    if #merge.conflicts == 0 then lines[#lines + 1] = L["No conflicts: the routes fit together."] end
    lines[#lines + 1] = " "
    lines[#lines + 1] = L["/ag studio merge use <n> takes the second route's step, keep <n> the first's."]
    return lines
end

function SP:ShowMerge()
    local m = SP.merge
    if not m then return Say(L["No merge open. /ag studio merge <route> to <route>"]) end
    SP.Show("AetherGuideStudioMerge", L["Merge routes"], { SP.MergeLines(m) }, {
        { L["Open in editor"], function()
            local ok, why = SP.OpenDraft(m.guide, nil)
            if not ok then Say(why) end
        end },
    })
end

-- "a to b": two routes by id or title.
function SP.TwoRoutes(arg)
    local a, b = Trim(arg):match("^(.-)%s+to%s+(.+)$")
    if not a then a, b = Trim(arg):match("^(.-)%s*;%s*(.+)$") end
    if not a then return nil, nil end
    return SP.FindRoute(a, false), SP.FindRoute(b, false)
end

function SP:MergeCommand(rest)
    local word, arg = Trim(rest):match("^(%S*)%s*(.-)$")
    local low = (word or ""):lower()
    if low == "use" or low == "keep" then
        local ok, err = SP.Settle(SP.merge, arg, low == "use")
        if not ok then return Say(err) end
        local ED = Editor()
        if ED and ED.work == SP.merge.guide then ED.dirty = true; if ED.Refresh then pcall(ED.Refresh) end end
        return SP:ShowMerge()
    elseif low == "" or low == "show" then
        return SP:ShowMerge()
    elseif low == "cancel" then
        SP.merge = nil
        return Say(L["merge closed."])
    end
    local ga, gb = SP.TwoRoutes(rest)
    if not ga or not gb then return Say(L["/ag studio merge <route> to <route>"]) end
    if ga == gb then return Say(L["Pick two different routes."]) end
    local ED = Editor()
    local id = ED and ED.UniqueId and ED:UniqueId("my_merge") or "my_merge"
    local m, err = SP.Merge(ga, gb, id)
    if not m then return Say(err) end
    m.guide.category = L["My Routes"]
    SP.merge = m
    local ok, why = SP.OpenDraft(m.guide, nil)
    if not ok then Say(why) end
    SP:ShowMerge()
end

---------------------------------------------------------------------------
-- 7085 Difference view
---------------------------------------------------------------------------
SP.AREAS = { "steps", "places", "requirements", "instructions" }
SP.AREA_NAMES = { steps = L["Steps"], places = L["Places"], requirements = L["Requirements"], instructions = L["Instructions"] }

local function ListText(v)
    local t = {}
    for _, x in ipairs(List(v)) do t[#t + 1] = tostring(x) end
    return table.concat(t, ", ")
end

local function WhoText(s, g)
    local G = GS()
    return G and G.WhoTag and G.WhoTag(s, g) or ""
end

-- Field by field, what differs between two matched steps:
-- { { area, what, from, to } }. Pure apart from map names.
function SP.FieldChanges(a, b, ga, gb)
    local out = {}
    local function add(area, what, from, to)
        from, to = tostring(from or ""), tostring(to or "")
        if from ~= to then out[#out + 1] = { area = area, what = what, from = from, to = to } end
    end
    add("steps", L["type"], a.action, b.action)
    add("steps", L["quest"], (tonumber(a.questId) or 0) > 0 and a.questId or "", (tonumber(b.questId) or 0) > 0 and b.questId or "")
    add("steps", L["objective"], a.objective or a.objectiveSlot, b.objective or b.objectiveSlot)
    local ma, xa, ya = SP.Place(a)
    local mb, xb, yb = SP.Place(b)
    if ma ~= mb or (ma and (math.abs(xa - xb) > 0.05 or math.abs(ya - yb) > 0.05)) then
        add("places", L["place"], SP.PlaceText(a), SP.PlaceText(b))
    elseif (a.gameWaypoint and true or false) ~= (b.gameWaypoint and true or false) then
        add("places", L["place"], SP.PlaceText(a), SP.PlaceText(b))
    end
    add("requirements", L["who it's for"], WhoText(a, ga), WhoText(b, gb))
    add("requirements", L["after quests"], ListText(a.pre), ListText(b.pre))
    add("requirements", L["not after quests"], ListText(a.excl), ListText(b.excl))
    add("requirements", L["level"], a.level or a.minLevel, b.level or b.minLevel)
    add("requirements", L["optional"], a.optional and L["yes"] or "", b.optional and L["yes"] or "")
    add("instructions", L["note"], a.note, b.note)
    add("instructions", L["note template"], ListText(a.noteTpl), ListText(b.noteTpl))
    add("instructions", L["warning"], a.warn, b.warn)
    return out
end

-- Route-wide differences (title, levels, side, category, next route, paths).
function SP.RouteChanges(ga, gb)
    local out = {}
    local function add(what, from, to)
        from, to = tostring(from or ""), tostring(to or "")
        if from ~= to then out[#out + 1] = { what = what, from = from, to = to } end
    end
    add(L["title"], ga.title, gb.title)
    add(L["category"], ga.category, gb.category)
    add(L["side"], ga.faction, gb.faction)
    add(L["levels"], ("%s-%s"):format(ga.minLevel or "?", ga.maxLevel or "?"), ("%s-%s"):format(gb.minLevel or "?", gb.maxLevel or "?"))
    add(L["next route"], ga.nextGuideId, gb.nextGuideId)
    local function paths(g)
        local t = {}
        for _, c in ipairs(g.choices or {}) do
            local o = {}
            for _, x in ipairs(c.options or {}) do o[#o + 1] = x.text or x.id end
            t[#t + 1] = (c.text or c.group) .. ": " .. table.concat(o, "/")
        end
        return table.concat(t, "; ")
    end
    add(L["paths"], paths(ga), paths(gb))
    return out
end

-- The two routes side by side: { left, right } columns of equal length and
-- counts by area. area = nil shows every area; showSame shows the steps
-- that are the same. Pure apart from L and names.
function SP.DiffColumns(ga, gb, area, showSame)
    local G = GS()
    local rows, c = G.Diff(ga, gb)
    local left, right = {}, {}
    local counts = { steps = 0, places = 0, requirements = 0, instructions = 0 }
    local function pair(l, r) left[#left + 1] = l or " "; right[#right + 1] = r or " " end
    local body = {}
    local sameRun = 0
    local function flushSame()
        if sameRun > 0 then body[#body + 1] = { Color("999999", L["... %d steps the same"]:format(sameRun)), Color("999999", L["... %d steps the same"]:format(sameRun)) } end
        sameRun = 0
    end
    for _, r in ipairs(rows) do
        if r.kind == "gone" then
            counts.steps = counts.steps + 1
            if not area or area == "steps" then
                flushSame()
                body[#body + 1] = { Color("ff7777", ("- %d. %s"):format(r.a, SP.Describe(ga.steps[r.a]))), Color("999999", L["(not in this route)"]) }
            end
        elseif r.kind == "added" then
            counts.steps = counts.steps + 1
            if not area or area == "steps" then
                flushSame()
                body[#body + 1] = { Color("999999", L["(not in this route)"]), Color("66ff99", ("+ %d. %s"):format(r.b, SP.Describe(gb.steps[r.b]))) }
            end
        else
            local fc = SP.FieldChanges(ga.steps[r.a], gb.steps[r.b], ga, gb)
            local shown = {}
            for _, f in ipairs(fc) do
                counts[f.area] = counts[f.area] + 1
                if not area or area == f.area then shown[#shown + 1] = f end
            end
            if #shown > 0 then
                flushSame()
                body[#body + 1] = { Color("ffd966", ("~ %d. %s"):format(r.a, SP.Describe(ga.steps[r.a]))), Color("ffd966", ("~ %d. %s"):format(r.b, SP.Describe(gb.steps[r.b]))) }
                for _, f in ipairs(shown) do
                    body[#body + 1] = { "     " .. Color("ff9999", ("%s: %s"):format(f.what, Clean(f.from ~= "" and f.from or L["(none)"]))),
                        "     " .. Color("99ff99", ("%s: %s"):format(f.what, Clean(f.to ~= "" and f.to or L["(none)"]))) }
                end
            elseif showSame then
                flushSame()
                body[#body + 1] = { ("  %d. %s"):format(r.a, SP.Describe(ga.steps[r.a])), ("  %d. %s"):format(r.b, SP.Describe(gb.steps[r.b])) }
            else
                sameRun = sameRun + 1
            end
        end
    end
    flushSame()
    pair(Color("ffd966", Clean(ga.title or ga.id)), Color("ffd966", Clean(gb.title or gb.id)))
    local parts = {}
    for _, a in ipairs(SP.AREAS) do parts[#parts + 1] = ("%s %d"):format(SP.AREA_NAMES[a], counts[a]) end
    pair(L["Changes: %s"]:format(table.concat(parts, ", ")), area and L["Showing: %s"]:format(SP.AREA_NAMES[area]) or L["Showing: everything"])
    for _, rc in ipairs(SP.RouteChanges(ga, gb)) do
        pair(Color("ff9999", ("%s: %s"):format(rc.what, Clean(rc.from))), Color("99ff99", ("%s: %s"):format(rc.what, Clean(rc.to))))
    end
    pair(" ", " ")
    for _, b in ipairs(body) do pair(b[1], b[2]) end
    if #body == 0 or (#body == 1 and not showSame and c.changed + c.gone + c.added == 0) then
        if c.changed + c.gone + c.added == 0 then pair(L["The steps are the same."], " ") end
    end
    return { left, right }, counts
end

function SP:ShowDiffView(ga, gb)
    local areaAt, showSame = 0, false
    local w
    local function refresh()
        local area = areaAt > 0 and SP.AREAS[areaAt] or nil
        local cols = SP.DiffColumns(ga, gb, area, showSame)
        if w then w:SetColumns(cols) else return cols end
    end
    local cols = refresh()
    w = SP.Show("AetherGuideStudioDiff", L["Differences"], cols, {
        { L["Next area"], function() areaAt = (areaAt + 1) % (#SP.AREAS + 1); refresh() end },
        { L["Show all steps"], function() showSame = not showSame; refresh() end },
    })
    return cols
end

-- The two routes /ag studio diff means. Returns a, b or nil and why.
function SP.DiffPair(arg)
    arg = Trim(arg)
    local G = GS()
    local ED = Editor()
    local word, rest = arg:match("^(%S*)%s*(.-)$")
    if (word or ""):lower() == "version" then
        local work = ED and ED.work
        local id = (work and (ED.originalId or work.id)) or (E:GetActiveGuide() and E:GetActiveGuide().id)
        if not id then return nil, L["pick one of your routes first."] end
        local old, err = G:VersionGuide(id, rest)
        if not old then return nil, err end
        local cur = (work and (ED.originalId == id or work.id == id) and work) or E:GetGuide(id)
        if not cur then return nil, L["That route isn't loaded."] end
        return old, cur
    end
    if arg ~= "" then
        local a, b = SP.TwoRoutes(arg)
        if a and b then return a, b end
        local one = SP.FindRoute(arg, false)
        local cur = E:GetActiveGuide()
        if one and cur and one ~= cur then return one, cur end
        return nil, L["/ag studio diff [<route> to <route>], or version <n>"]
    end
    -- The draft against what's saved, or the newest version.
    local work = ED and ED.work
    if work then
        local saved = ED.originalId and E:GetGuide(ED.originalId)
        if saved and saved ~= work then return saved, work end
        local list = G:Versions(work.id)
        if #list > 0 then return G:VersionGuide(work.id, #list), work end
    end
    local cur = E:GetActiveGuide()
    if cur and #G:Versions(cur.id) > 0 then
        local list = G:Versions(cur.id)
        return (G:VersionGuide(cur.id, #list)), cur
    end
    return nil, L["/ag studio diff [<route> to <route>], or version <n>"]
end

-- The step compare window gets a Side by side button.
do
    local G = GS()
    if G and G.ShowDiff and not G.studioProDiff then
        G.studioProDiff = true
        local show = G.ShowDiff
        function G:ShowDiff(ga, gb)
            local r = show(self, ga, gb)
            local w = E.Guidance and E.Guidance.windows and E.Guidance.windows.AetherGuideStepCompare
            if w and w.SetButtons then
                local showSame = false
                w:SetButtons({
                    { L["Side by side"], function() SP:ShowDiffView(ga, gb) end },
                    { L["Show all steps"], function()
                        showSame = not showSame
                        w:SetColumns({ (G.DiffLines(ga, gb, showSame)) })
                    end },
                    { L["Close"], function() w:Hide() end },
                })
            end
            return r
        end
    end
end

---------------------------------------------------------------------------
-- 7086 Route summary
---------------------------------------------------------------------------
-- A readable summary of a route, written only from what the route holds and
-- the add-on's own data. Plain text lines. Pure apart from names.
function SP.Document(guide)
    local G = GS()
    local lines = {}
    local function add(t) lines[#lines + 1] = t end
    local steps = guide.steps or {}
    add(Clean(guide.title or guide.id))
    add(L["Route ID: %s"]:format(Clean(guide.id)))
    local side = guide.faction or "Both"
    add(L["For: %s; levels %s to %s; category: %s."]:format(side == "Both" and L["both sides"] or (side == "Alliance" and L["Alliance"] or L["Horde"]),
        tostring(guide.minLevel or "?"), tostring(guide.maxLevel or "?"), Clean(guide.category or L["none"])))
    local counts, zones, zoneOrder, quests, items = {}, {}, {}, {}, {}
    local flights, hearths, optional, lastZone = 0, 0, 0, nil
    for _, s in ipairs(steps) do
        counts[s.action] = (counts[s.action] or 0) + 1
        if s.optional then optional = optional + 1 end
        if s.action == "FLY" then flights = flights + 1 end
        if s.action == "HEARTH" then hearths = hearths + 1 end
        local m = tonumber(s.zoneMapId)
        if m and m > 0 then
            if not zones[m] then zones[m] = 0; zoneOrder[#zoneOrder + 1] = m end
            zones[m] = zones[m] + 1
        end
        local q = tonumber(s.questId) or 0
        if q > 0 and not quests[q] then quests[q] = true; quests[#quests + 1] = q end
        local item = tonumber(s.itemId or s.item)
        if item and not items[item] then items[item] = s.count or 1; items[#items + 1] = item end
    end
    add(L["%d steps: %d to pick up quests, %d to do them, %d to hand them in, %d travel, %d optional."]:format(#steps,
        counts.ACCEPT or 0, counts.COMPLETE or 0, counts.TURNIN or 0, (counts.TRAVEL or 0) + (counts.FLY or 0) + (counts.HEARTH or 0), optional))
    if #zoneOrder > 0 then
        local names = {}
        for _, m in ipairs(zoneOrder) do names[#names + 1] = L["%s (%d steps)"]:format(SP.MapName(m) or L["Map %d"]:format(m), zones[m]) end
        add(L["Where it goes: %s."]:format(table.concat(names, ", ")))
    end
    if flights + hearths > 0 then add(L["Travel: %d flights, %d Hearthstone uses."]:format(flights, hearths)) end
    if G and G.Outline then
        local outline = G.Outline(guide)
        if #outline == 0 then add(L["Every step is for everyone."])
        else
            local t = {}
            for _, b in ipairs(outline) do t[#t + 1] = L["%s: %d steps"]:format(b.tag, b.count) end
            add(L["Only for some players: %s."]:format(table.concat(t, "; ")))
        end
    end
    for _, c in ipairs(guide.choices or {}) do
        local o = {}
        for _, x in ipairs(c.options or {}) do o[#o + 1] = Clean(x.text or x.id) end
        add(L["Players choose: %s (%s)."]:format(Clean(c.text or c.group), table.concat(o, ", ")))
    end
    if #quests > 0 then
        local names = {}
        for i = 1, math.min(#quests, 40) do names[#names + 1] = SP.QuestName(quests[i]) end
        if #quests > 40 then names[#names + 1] = L["and %d more"]:format(#quests - 40) end
        add(L["Quests (%d): %s."]:format(#quests, table.concat(names, ", ")))
        local c = SP.Chains(guide)
        local need, seen = {}, {}
        for _, list in pairs(c.outside) do
            for _, o in ipairs(list) do if not seen[o.q] then seen[o.q] = true; need[#need + 1] = o.q end end
        end
        table.sort(need)
        if #need > 0 then
            local t = {}
            for i = 1, math.min(#need, 15) do t[#t + 1] = SP.QuestName(need[i]) end
            add(L["Quests done before this route (from the steps and the quest data): %s."]:format(table.concat(t, ", ")))
        end
    end
    if #items > 0 then
        local t = {}
        for i = 1, math.min(#items, 20) do
            local id = items[i]
            local name = C_Item and C_Item.GetItemNameByID and E.Plain(C_Item.GetItemNameByID(id))
            t[#t + 1] = ("%s x%d"):format(type(name) == "string" and name or ("#" .. id), tonumber(items[id]) or 1)
        end
        add(L["Items it uses: %s."]:format(table.concat(t, ", ")))
    end
    if guide.nextGuideId then
        local nx = E:GetGuide(guide.nextGuideId)
        add(L["Then: %s."]:format(Clean(nx and nx.title or guide.nextGuideId)))
    end
    if G and G.RouteIssues then
        local issues = G.RouteIssues(guide, true)
        add(#issues == 0 and L["Route check: no broken prerequisites."] or L["Route check: %d things to look at (/ag tryroute check)."]:format(#issues))
    end
    if SP.PublishLines then for _, t in ipairs(SP.PublishLines(guide)) do add(t) end end
    return lines
end

function SP:ShowDoc(guide)
    local lines = SP.Document(guide)
    SP.Show("AetherGuideStudioDoc", L["Route summary"], { lines }, {
        { L["Copy"], function()
            if E.OpenCopyText then E.OpenCopyText(L["Route summary"], table.concat(lines, "\n")) end
        end },
    })
    return lines
end
