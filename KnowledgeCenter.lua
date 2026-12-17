-- AetherGuide/KnowledgeCenter.lua
-- 7.0 phase 10: universal search (7092), the information inspector (7093)
-- and the Knowledge Center (7100).
--
--   * Providers: guides, guide steps, settings, /ag commands, recipes (with
--     the Professions pack), vendors, trainers, innkeepers and flight masters
--     (the services data), NPCs (when the NPC data is loaded) and tools.
--     Every one goes through E:RegisterKnowledgeProvider (Ascension.lua), so
--     other phases' providers show up in the same places.
--   * The dashboard's search box lists what the providers find under the
--     guides it finds (Dashboard.lua asks KC:ForDashboard).
--   * The activity center has a Knowledge Center page: search results by
--     kind, one entry in detail with a "Do it" row, the inspector, and links
--     to suggestions, getting started, notices and rules and workspaces.
--   * The inspector: /ag know target shows everything known about your
--     target (or the NPC under the mouse, or a shift-clicked item); NPC
--     tooltips get one line when the services data knows them.
--   /ag know               the Knowledge Center
--   /ag know <words>       search everything
--   /ag know target        what AetherGuide knows about your target
--   /ag know <item link>   what AetherGuide knows about an item
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local KC = {}
E.KnowledgeCenter = KC

KC.DASH_LIMIT = 8      -- extra results under the dashboard's guides
KC.PAGE_LIMIT = 60     -- results on the Knowledge Center page
KC.NPC_SCAN = 40       -- NPC matches looked at before stopping
KC.RECENT = 8          -- searches remembered this session (not saved)

KC.KIND_LABELS = {
    guide = "Guide", step = "Guide step", setting = "Setting", command = "Command", recipe = "Recipe",
    service = "Vendor or trainer", npc = "NPC", tool = "Tool", quest = "Quest", item = "Item", zone = "Zone",
}
-- The order kinds are listed in on the Knowledge Center page.
KC.KIND_ORDER = { "tool", "guide", "step", "quest", "npc", "service", "item", "recipe", "zone", "setting", "command" }

function KC.KindLabel(kind)
    local label = KC.KIND_LABELS[kind]
    if label then return L[label] end
    kind = tostring(kind or "")
    return (kind:gsub("^%l", string.upper))
end

---------------------------------------------------------------------------
-- Small pure helpers
---------------------------------------------------------------------------
function KC.Words(query)
    local out = {}
    for w in tostring(query or ""):lower():gmatch("%S+") do out[#out + 1] = w end
    return out
end

function KC.HasAll(text, words)
    text = tostring(text or ""):lower()
    if #words == 0 then return false end
    for _, w in ipairs(words) do
        if not text:find(w, 1, true) then return false end
    end
    return true
end

-- Text without colour codes and links: "|cff..|r", "|H..|h[name]|h".
function KC.Plain(text)
    text = tostring(text or "")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", "")
    return text
end

-- The name in a link: "|cff..|Hitem:6948::|h[Hearthstone]|h|r" -> "Hearthstone", 6948, "item".
function KC.LinkName(text)
    text = tostring(text or "")
    local kind, id = text:match("|H(%a+):(%d+)")
    local name = text:match("|h%[(.-)%]|h")
    return name, tonumber(id), kind
end

-- Results grouped by kind in KIND_ORDER (unknown kinds after, by name).
-- { { kind, label, items = { result } } }. Pure.
function KC.Group(results)
    local by, kinds = {}, {}
    for _, r in ipairs(results or {}) do
        local k = r.kind or "?"
        if not by[k] then by[k] = {}; kinds[#kinds + 1] = k end
        table.insert(by[k], r)
    end
    local rank = {}
    for i, k in ipairs(KC.KIND_ORDER) do rank[k] = i end
    table.sort(kinds, function(a, b)
        local ra, rb = rank[a] or 100, rank[b] or 100
        if ra ~= rb then return ra < rb end
        return tostring(a) < tostring(b)
    end)
    local out = {}
    for _, k in ipairs(kinds) do out[#out + 1] = { kind = k, label = KC.KindLabel(k), items = by[k] } end
    return out
end

-- How well a title matches: whole query 1, starts with it 0.8, else 0.5.
local function Score(title, query)
    local t = tostring(title or ""):lower()
    if t == query then return 1 end
    if t:sub(1, #query) == query then return 0.8 end
    return 0.5
end
KC.Score = Score

---------------------------------------------------------------------------
-- Doing what a result points to
---------------------------------------------------------------------------
-- "/ag word rest" through the add-on's own slash handler. True when run.
function KC.RunCommand(command)
    local rest = tostring(command or ""):match("^%s*/ag%s*(.-)%s*$") or tostring(command or ""):match("^%s*/aetherguide%s*(.-)%s*$")
    if not rest then return false end
    local handler = SlashCmdList and SlashCmdList["AETHERGUIDE"]
    if type(handler) ~= "function" then
        local word, more = rest:match("^(%S+)%s*(.-)$")
        local c = word and E.slashCommands and E.slashCommands[word:lower()]
        if not c then return false end
        handler = function() c.fn(more or "") end
    end
    local ok, err = pcall(handler, rest)
    if not ok then E:ReportError("knowledge command", err) end
    return ok
end

function KC.CanAct(r)
    return type(r) == "table" and (type(r.run) == "function" or type(r.command) == "string")
end

function KC:Act(r)
    if type(r) ~= "table" then return false end
    if type(r.run) == "function" then
        local ok, err = pcall(r.run, r)
        if not ok then E:ReportError("knowledge result", err) end
        return ok
    end
    if r.command then return KC.RunCommand(r.command) end
    return false
end

-- What the "Do it" row says for a result.
function KC.ActLabel(r)
    if type(r) ~= "table" then return nil end
    if r.actLabel then return r.actLabel end
    if r.command then return (L["Run %s"]):format(r.command) end
    if r.run then return L["Go there"] end
    return nil
end

---------------------------------------------------------------------------
-- Providers
---------------------------------------------------------------------------
local function Faction() return E.Plain(UnitFactionGroup and UnitFactionGroup("player")) end
local function InCombat() return InCombatLockdown and InCombatLockdown() and true or false end

local zoneCache = {}
local function ZoneName(map)
    if not map then return nil end
    if zoneCache[map] == nil then
        local name = E.Search and E.Search.ZoneName and E.Search.ZoneName(map)
        zoneCache[map] = name or false
    end
    return zoneCache[map] or nil
end
KC.ZoneName = ZoneName

-- Guides: title, kind and category.
local function GuideLevels(g)
    local lo, hi = tonumber(g.minLevel), tonumber(g.maxLevel)
    if lo and hi then return (L["Levels %d-%d"]):format(lo, hi) end
    if lo then return (L["Level %d+"]):format(lo) end
    return nil
end

E:RegisterKnowledgeProvider("guide", {
    search = function(query, limit)
        local words, out = KC.Words(query), {}
        local faction = Faction()
        for _, g in pairs(E:GetAllGuides() or {}) do
            if type(g) == "table" and (not g.experimental or E:GetSetting("experimentalRoutes")) then
                local hay = table.concat({ tostring(g.title or ""), tostring(g.category or ""), tostring(g.kind or "") }, " ")
                if KC.HasAll(hay, words) then
                    local other = faction and g.faction and g.faction ~= "Both" and g.faction ~= faction
                    local parts = {}
                    parts[#parts + 1] = GuideLevels(g)
                    if g.category then parts[#parts + 1] = tostring(g.category) end
                    if other then parts[#parts + 1] = (L["%s only"]):format(L[g.faction] or g.faction) end
                    local id = g.id
                    out[#out + 1] = { id = id, title = tostring(g.title or id), detail = table.concat(parts, " · "),
                        score = Score(g.title, query) - (other and 0.3 or 0), actLabel = L["Start this guide"],
                        run = function() E:SelectGuide(id) end }
                end
            end
        end
        table.sort(out, function(a, b) return a.score > b.score end)
        for i = #out, limit + 1, -1 do out[i] = nil end
        return out
    end,
    inspect = function(id)
        local g = E:GetGuide(id)
        if not g then return nil end
        local lines = {}
        if g.category then lines[#lines + 1] = tostring(g.category) end
        local lv = GuideLevels(g)
        if lv then lines[#lines + 1] = lv end
        lines[#lines + 1] = (L["%d steps"]):format(#(g.steps or {}))
        if g.faction and g.faction ~= "Both" then lines[#lines + 1] = (L["%s only"]):format(L[g.faction] or g.faction) end
        local active = E:GetActiveGuide()
        if active and active.id == g.id then lines[#lines + 1] = L["You're on this guide now."] end
        return lines
    end,
}, { replace = true }) -- the Studio registers a simpler "guide" search first; this one has guide levels and faction

-- Guide steps: the same search as /ag find (Search.lua).
E:RegisterKnowledgeProvider("step", {
    search = function(query, limit)
        local S = E.Search
        if not (S and S.Find) or #query < 3 then return {} end
        local out = {}
        for _, r in ipairs(S:Find(query, limit) or {}) do
            if r.idx then
                local hit = r
                out[#out + 1] = { id = tostring(r.guideId) .. "#" .. tostring(r.idx), title = KC.Plain(r.text),
                    detail = (L["%s, step %d"]):format(tostring(r.guideTitle or r.guideId), r.idx) .. (r.zone and (" · " .. r.zone) or ""),
                    score = 0.45, actLabel = L["Go to this step"], run = function() S:Go(hit) end, note = r.note }
            end
        end
        return out
    end,
    inspect = function(id)
        local gid, idx = tostring(id or ""):match("^(.*)#(%d+)$")
        local g = gid and E:GetGuide(gid)
        local s = g and g.steps and g.steps[tonumber(idx)]
        if not s then return nil end
        local lines = { (L["%s, step %d"]):format(tostring(g.title or gid), tonumber(idx)) }
        if s.note then lines[#lines + 1] = KC.Plain(s.note) end
        local zone = ZoneName(s.zoneMapId)
        if zone then lines[#lines + 1] = zone .. ((s.x and s.y) and (" %.1f, %.1f"):format(s.x, s.y) or "") end
        if s.questId then lines[#lines + 1] = (L["Quest: %s"]):format(tostring(E:QuestTitle(s.questId) or s.questId)) end
        return lines
    end,
})

-- Settings: name, explanation and key.
local function SettingValue(def)
    if def.choices then return E:SettingChoiceLabel(def) end
    local v = E:GetSetting(def.key)
    if type(v) == "boolean" then return v and L["On"] or L["Off"] end
    return tostring(v)
end

local function FindDef(key)
    for _, def in ipairs(E.settingDefs or {}) do if def.key == key then return def end end
end

local function OpenSetting(def)
    if E.ShowSettingsSection then E:ShowSettingsSection(E:GetSettingSection(def)) end
end

E:RegisterKnowledgeProvider("setting", {
    search = function(query, limit)
        local words, out = KC.Words(query), {}
        for _, def in ipairs(E.settingDefs or {}) do
            if type(def) == "table" and def.label then
                local label = L[def.label]
                if KC.HasAll(label .. " " .. (def.tooltip and L[def.tooltip] or "") .. " " .. def.key, words) then
                    local d = def
                    out[#out + 1] = { id = def.key, title = label, detail = (L["Now: %s"]):format(SettingValue(def)),
                        score = Score(label, query) - 0.05, actLabel = L["Open it in the settings"], run = function() OpenSetting(d) end }
                    if #out >= limit then break end
                end
            end
        end
        return out
    end,
    inspect = function(key)
        local def = FindDef(key)
        if not def then return nil end
        local lines = {}
        if def.tooltip then lines[#lines + 1] = L[def.tooltip] end
        lines[#lines + 1] = (L["Now: %s"]):format(SettingValue(def))
        local DS = E.DashboardSettings
        lines[#lines + 1] = (L["In the dashboard's settings, under %s."]):format(DS and DS.SectionLabel(E:GetSettingSection(def)) or E:GetSettingSection(def))
        return lines
    end,
})

-- /ag commands: the registered ones and the tracker's own.
local function CommandHelp(word)
    local c = E.slashCommands and E.slashCommands[word]
    if c and c.help then return L[c.help] end
    local H = E.SlashHelp
    local b = H and H.BUILTIN and H.BUILTIN[word]
    return b and L[b] or nil
end

E:RegisterKnowledgeProvider("command", {
    search = function(query, limit)
        local words, out, seen = KC.Words(query), {}, {}
        local function Try(word, help, hidden)
            if seen[word] or hidden then return end
            seen[word] = true
            if KC.HasAll(word .. " " .. tostring(help or ""), words) then
                out[#out + 1] = { id = word, title = "/ag " .. word, detail = help and L[help] or nil,
                    score = (word == query and 0.95) or (word:sub(1, #query) == query and 0.7) or 0.4,
                    command = "/ag " .. word }
            end
        end
        for word, c in pairs(E.slashCommands or {}) do Try(word, c.help, c.hidden) end
        local H = E.SlashHelp
        for word, help in pairs(H and H.BUILTIN or {}) do Try(word, help) end
        table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end; return a.id < b.id end)
        for i = #out, limit + 1, -1 do out[i] = nil end
        return out
    end,
    inspect = function(word)
        local help = CommandHelp(word)
        if not help then return nil end
        return { help, (L["Type /ag %s, or /ag help %s for more."]):format(word, word) }
    end,
})

-- Recipes: the Professions pack's data (RecipeSources.lua).
local function ProfData()
    local PD = E.ProfData
    return PD and PD.data
end

E:RegisterKnowledgeProvider("recipe", {
    search = function(query, limit)
        local RS, data = E.RecipeSources, ProfData()
        if not (RS and data and #query >= 3) then return {} end
        local out = {}
        local faction = Faction()
        for _, r in ipairs(RS.Find(data, query) or {}) do
            local srcs = RS.Sources(data, r.spell, r.item, faction) or {}
            local first = srcs[1] and RS.Text(srcs[1]) or nil
            out[#out + 1] = { id = tostring(r.spell or "") .. ":" .. tostring(r.item or ""), title = tostring(r.name),
                detail = first, score = Score(r.name, query), command = "/ag recipe " .. tostring(r.name) }
            if #out >= limit then break end
        end
        return out
    end,
    inspect = function(id)
        local RS, data = E.RecipeSources, ProfData()
        if not (RS and data) then return nil end
        local spell, item = tostring(id or ""):match("^(%d*):(%d*)$")
        spell, item = tonumber(spell), tonumber(item)
        local lines = {}
        for _, src in ipairs(RS.Sources(data, spell, item, Faction()) or {}) do
            lines[#lines + 1] = RS.Text(src) .. (src.sure == false and (" " .. L["(not confirmed)"]) or "")
        end
        if #lines == 0 then lines[1] = L["The profession data doesn't say where this recipe comes from."] end
        return lines
    end,
})

-- Vendors, trainers, innkeepers and flight masters: the services data.
KC.SERVICE_WORDS = { vendor = "Vendor", trainer = "Trainer", inn = "Innkeeper", flight = "Flight master" }

local function Services(load)
    local R = E.ReferenceWorld
    if not R then return nil end
    local d = rawget(R, "services")
    if not d and load and not InCombat() and R.Data then
        local ok, got = pcall(R.Data, R, "services")
        d = ok and got or nil
    end
    return d
end

-- A service row: { npcId, name, kind, side, x, y, role }.
function KC.ServiceRole(s)
    local kind = KC.SERVICE_WORDS[s[3]] and L[KC.SERVICE_WORDS[s[3]]] or tostring(s[3] or "")
    local role = s[7]
    if type(role) == "string" and role ~= "" then return kind .. " (" .. role .. ")" end
    return kind
end

local function ServiceAt(id)
    local mid, n = tostring(id or ""):match("^(%d+):(%d+)$")
    local d = Services(true)
    local s = d and d[tonumber(mid)] and d[tonumber(mid)][tonumber(n)]
    return s, tonumber(mid)
end

local function PointAt(mid, x, y, label)
    local MP = E.MyPins
    if MP and MP.PointAt and MP:PointAt(mid, x, y, label) then
        E:Print((L["The arrow points to %s."]):format(label))
        return true
    end
    E:Print((L["%s is at %.1f, %.1f."]):format(label, x * 100, y * 100))
    return false
end

E:RegisterKnowledgeProvider("service", {
    search = function(query, limit)
        if #query < 3 then return {} end
        local d = Services(true)
        if not d then return {} end
        local words, out = KC.Words(query), {}
        local faction = Faction()
        local maps = {}
        for mid in pairs(d) do maps[#maps + 1] = mid end
        table.sort(maps)
        for _, mid in ipairs(maps) do
            local zone = ZoneName(mid) or ""
            for n, s in ipairs(d[mid]) do
                local side = s[4]
                if side == "" or side == "Both" or not faction or side == faction then
                    local hay = table.concat({ tostring(s[2]), tostring(s[3]), KC.ServiceRole(s), zone }, " ")
                    if KC.HasAll(hay, words) then
                        local m, x, y, name = mid, (tonumber(s[5]) or 0) / 100, (tonumber(s[6]) or 0) / 100, tostring(s[2])
                        out[#out + 1] = { id = mid .. ":" .. n, title = name,
                            detail = KC.ServiceRole(s) .. (zone ~= "" and (" · " .. zone) or "") .. (" %.1f, %.1f"):format(x * 100, y * 100),
                            score = Score(name, query), actLabel = L["Point the arrow there"],
                            run = function() PointAt(m, x, y, name) end }
                        if #out >= limit then return out end
                    end
                end
            end
        end
        return out
    end,
    inspect = function(id)
        local s, mid = ServiceAt(id)
        if not s then return nil end
        local lines = { KC.ServiceRole(s) }
        lines[#lines + 1] = (ZoneName(mid) or ("#" .. tostring(mid))) .. (" %.1f, %.1f"):format(tonumber(s[5]) or 0, tonumber(s[6]) or 0)
        if s[4] and s[4] ~= "" and s[4] ~= "Both" then lines[#lines + 1] = (L["%s only"]):format(L[s[4]] or s[4]) end
        lines[#lines + 1] = L["From the add-on's map data. Check they're still there."]
        return lines
    end,
})

-- NPCs: only when the NPC data is already loaded (it's large).
local function NPCs()
    local R = E.ReferenceWorld
    return R and rawget(R, "npcs") or nil
end

local function NPCLevel(n)
    local lo, hi = tonumber(n.minLevel), tonumber(n.maxLevel)
    local text = (lo and hi and lo ~= hi) and (L["Level %d-%d"]):format(lo, hi) or (lo and (L["Level %d"]):format(lo)) or ""
    if n.elite then text = text .. " · " .. L["elite"] end
    if n.rare then text = text .. " · " .. L["rare"] end
    return text
end

E:RegisterKnowledgeProvider("npc", {
    search = function(query, limit)
        local d = NPCs()
        if not d or #query < 4 then return {} end
        local words, out = KC.Words(query), {}
        for id, n in pairs(d) do
            if type(n) == "table" and type(n.name) == "string" and not n.name:find("GM can see", 1, true)
                and KC.HasAll(n.name .. " " .. tostring(n.subName or ""), words) then
                out[#out + 1] = { id = id, title = n.name, detail = NPCLevel(n) .. (n.subName and (" · " .. tostring(n.subName)) or ""),
                    score = Score(n.name, query) - 0.05 }
                if #out >= math.max(limit, KC.NPC_SCAN) then break end
            end
        end
        table.sort(out, function(a, b) if a.score ~= b.score then return a.score > b.score end; return a.title < b.title end)
        for i = #out, limit + 1, -1 do out[i] = nil end
        return out
    end,
    inspect = function(id)
        local d = NPCs()
        local n = d and d[tonumber(id)]
        if not n then return nil end
        local lines = { NPCLevel(n) }
        if n.subName then lines[#lines + 1] = tostring(n.subName) end
        for _, q in ipairs(n.questStarts or {}) do
            lines[#lines + 1] = (L["Starts: %s"]):format(tostring(E:QuestTitle(q) or q))
            if #lines >= 8 then break end
        end
        for _, q in ipairs(n.questEnds or {}) do
            lines[#lines + 1] = (L["Ends: %s"]):format(tostring(E:QuestTitle(q) or q))
            if #lines >= 12 then break end
        end
        local R = E.ReferenceWorld
        local spawns = R and R.NPCSpawns and R:NPCSpawns(id) or {}
        for i = 1, math.min(3, #spawns) do
            local p = spawns[i]
            lines[#lines + 1] = (L["Seen at: %s %.1f, %.1f"]):format(ZoneName(p.mapId) or ("#" .. p.mapId), p.x, p.y)
        end
        lines[#lines + 1] = L["From the add-on's reference data, not checked in play."]
        return lines
    end,
})

-- Tools: the add-on's own pages and windows.
KC.TOOLS = {
    { id = "knowledge", title = "Knowledge Center", detail = "Search everything AetherGuide knows.", page = "knowledge", words = "search find look up" },
    { id = "activities", title = "Activity center", detail = "Professions, classes, dungeons, extras and more.", page = "home" },
    { id = "suggestions", title = "Suggestions for you", detail = "What to do next, and your say in it.", page = "suggestions", words = "recommendations next" },
    { id = "onboarding", title = "Getting started", detail = "Short tours of the main parts of AetherGuide.", page = "onboarding", words = "tour help new tutorial" },
    { id = "tutorials", title = "Tutorials", detail = "Step-by-step lessons for the route editor and other tools.", page = "tutorials", words = "learn studio editor" },
    { id = "notices", title = "Notices and rules", detail = "What AetherGuide said lately, and rules for what it says.", page = "notices", words = "alerts chat messages" },
    { id = "workspaces", title = "Workspaces and tracker profiles", detail = "Dashboard layouts and tracker setups for each activity.", page = "workspaces", words = "layout dashboard panels share" },
    { id = "workshop", title = "Profession workshop", detail = "Recipe trees, make or buy, and ways to get materials.", page = "workshop", words = "crafting professions" },
    { id = "settings", title = "Settings", detail = "Every setting, in the dashboard.", command = "/ag config", words = "options config" },
    { id = "editor", title = "Route editor", detail = "Make or change your own routes.", command = "/ag edit", words = "guide studio make route" },
}

function KC:OpenPage(page)
    local A = E.Adaptive
    if A and A.Open and E.Panels then
        local ok, err = pcall(A.Open, A, page)
        if not ok then E:ReportError("knowledge center", err) end
        return ok
    end
    return false
end

E:RegisterKnowledgeProvider("tool", {
    search = function(query, limit)
        local words, out = KC.Words(query), {}
        for _, t in ipairs(KC.TOOLS) do
            if KC.HasAll(L[t.title] .. " " .. L[t.detail] .. " " .. (t.words or "") .. " " .. t.id, words) then
                local tool = t
                out[#out + 1] = { id = t.id, title = L[t.title], detail = L[t.detail], score = Score(L[t.title], query) + 0.05,
                    command = t.command, actLabel = t.page and L["Open it"] or nil,
                    run = t.page and function() KC:OpenPage(tool.page) end or nil }
            end
        end
        return out
    end,
    inspect = function(id)
        for _, t in ipairs(KC.TOOLS) do
            if t.id == id then return { L[t.detail], t.command and ((L["Or type %s."]):format(t.command)) or nil } end
        end
    end,
})

---------------------------------------------------------------------------
-- Searching
---------------------------------------------------------------------------
KC.recent = {}

-- Searched lately (the Knowledge Center's home page lists them).
function KC:Remember(query)
    local q = tostring(query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if q == "" then return end
    for i = #self.recent, 1, -1 do if self.recent[i] == q then table.remove(self.recent, i) end end
    table.insert(self.recent, 1, q)
    while #self.recent > self.RECENT do table.remove(self.recent) end
    local O = E.Onboarding
    if O and O.Mark then O:Mark("searched") end
end

function KC:Search(query, limit, kinds)
    query = tostring(query or "")
    local results = E:KnowledgeSearch(query, limit or self.PAGE_LIMIT, kinds)
    self:Remember(query)
    return results
end

-- The extra rows under the dashboard's guides: everything but guides and
-- guide steps (the dashboard finds those itself).
function KC.DashboardKinds()
    local kinds = {}
    for _, k in ipairs(E:KnowledgeKinds()) do
        if k ~= "guide" and k ~= "step" then kinds[k] = true end
    end
    return kinds
end

function KC:ForDashboard(query)
    if #tostring(query or ""):gsub("%s", "") < 3 then return {} end
    return self:Search(query, self.DASH_LIMIT, KC.DashboardKinds())
end

-- The same, a provider a frame (9043): done(results) comes later, and a newer
-- query cancels an older one still running. A search with filters
-- (kind:, level:...) is answered at once, as before. Returns the search handle.
function KC:ForDashboardAsync(query, done)
    local SQ = E.SearchSyntax
    if #tostring(query or ""):gsub("%s", "") < 3 or not E.KnowledgeSearchAsync
        or (SQ and SQ.HasFilters and SQ.HasFilters(query)) then
        local results = self:ForDashboard(query)
        if done then done(results) end
        return nil
    end
    return E:KnowledgeSearchAsync(query, self.DASH_LIMIT, KC.DashboardKinds(), function(results)
        KC:Remember(query)
        if done then done(results) end
    end, "dashboard")
end

-- One result's lines: its detail, then its provider's inspect lines.
function KC:Lines(r)
    local lines = {}
    if type(r) ~= "table" then return lines end
    local more = E:KnowledgeInspect(r.kind, r.id)
    if type(more) == "table" and #more > 0 then
        for _, l in ipairs(more) do if l then lines[#lines + 1] = tostring(l) end end
    elseif r.detail then
        lines[1] = tostring(r.detail)
    end
    return lines
end

---------------------------------------------------------------------------
-- The inspector (7093): everything known about one name.
---------------------------------------------------------------------------
KC.ENTITY_KINDS = { npc = true, service = true, recipe = true, quest = true, item = true, zone = true }

-- Every provider's entries whose title is the name: { result } (exact
-- matches only, so "Smith" doesn't list every smith).
function KC:Entity(name)
    name = KC.Plain(name):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return {} end
    local kinds = {}
    for _, k in ipairs(E:KnowledgeKinds()) do if KC.ENTITY_KINDS[k] or (k ~= "guide" and k ~= "step" and k ~= "setting" and k ~= "command" and k ~= "tool") then kinds[k] = true end end
    local out = {}
    local low = name:lower()
    for _, r in ipairs(E:KnowledgeSearch(name, 40, kinds)) do
        if tostring(r.title):lower() == low then out[#out + 1] = r end
    end
    -- Guide steps that name it, for context.
    local S = E.Search
    if S and S.Find and #low >= 3 then
        local n = 0
        for _, f in ipairs(S:Find(name, 20) or {}) do
            if f.idx and n < 5 then
                n = n + 1
                local hit = f
                out[#out + 1] = { kind = "step", id = tostring(f.guideId) .. "#" .. tostring(f.idx), title = KC.Plain(f.text),
                    detail = (L["%s, step %d"]):format(tostring(f.guideTitle or f.guideId), f.idx), run = function() S:Go(hit) end,
                    actLabel = L["Go to this step"] }
            end
        end
    end
    return out
end

-- The name to inspect now: your target, else the unit under the mouse.
function KC.TargetName()
    for _, unit in ipairs({ "target", "mouseover" }) do
        local exists = UnitExists and E.Plain(UnitExists(unit))
        local player = UnitIsPlayer and E.Plain(UnitIsPlayer(unit))
        if exists and not player then
            local name = UnitName and E.Plain(UnitName(unit))
            if type(name) == "string" and name ~= "" then return name end
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- The Knowledge Center pages (activity center)
---------------------------------------------------------------------------
KC.cache = {}   -- results by number, for the pages (this session only)
local cacheNext = 0
local function Keep(r)
    cacheNext = cacheNext + 1
    KC.cache[cacheNext] = r
    -- Keep the last 400 only.
    KC.cache[cacheNext - 400] = nil
    return cacheNext
end

local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Head(text) return E:ThemeText("|cffffd966") .. text .. "|r" end
local function Dim(text) return "|cff99aabb" .. text .. "|r" end

local function ResultRows(rows, results, open, backPage)
    for _, g in ipairs(KC.Group(results)) do
        Row(rows, Head(("%s (%d)"):format(g.label, #g.items)))
        for _, r in ipairs(g.items) do
            local n = Keep(r)
            r.back = backPage
            -- Its evidence label stays on every row, filtered or not (9262).
            local SQ = E.SearchSyntax
            local tag = SQ and SQ.Tag and SQ.Tag(r) or ""
            Row(rows, "  " .. tostring(r.title) .. (tag ~= "" and ("  " .. Dim(tag)) or "") .. (r.detail and ("  " .. Dim(tostring(r.detail))) or ""),
                function() open("kitem:" .. n) end, r.note and KC.Plain(r.note) or r.detail)
        end
    end
end

function KC.HomeRows(rows, open)
    Row(rows, Head(L["Knowledge Center"]))
    Row(rows, L["Search: type in the dashboard's search box, or /ag know <words>"], function()
        local D = E.Dashboard
        if D and D.OpenSearch then D:OpenSearch() end
    end, L["Guides, steps, NPCs, vendors and trainers, recipes, settings and commands, all at once."])
    if #KC.recent > 0 then
        Row(rows, Head(L["Searched lately"]))
        for _, q in ipairs(KC.recent) do
            local query = q
            Row(rows, "  " .. q, function() open("know:" .. query) end)
        end
    end
    Row(rows, L["What do you know about my target?"], function() open("kentity:") end,
        L["Target an NPC first. You can also type /ag know target."])
    local kinds = {}
    for _, k in ipairs(E:KnowledgeKinds()) do kinds[#kinds + 1] = KC.KindLabel(k) end
    Row(rows, Dim((L["Looks in: %s"]):format(table.concat(kinds, ", "))))
    Row(rows, Head(L["More"]))
    for _, t in ipairs(KC.TOOLS) do
        if t.page and t.page ~= "knowledge" and t.page ~= "home" then
            local page = t.page
            Row(rows, "  " .. L[t.title] .. "  " .. Dim(L[t.detail]), function() open(page) end)
        end
    end
end

E.ActivityPages = E.ActivityPages or {}

E.ActivityPages.knowledge = function(page, rows, open)
    KC.HomeRows(rows, open)
end

E.ActivityPages.know = function(page, rows, open)
    local query = tostring(page or ""):match("^know:(.*)$") or ""
    Row(rows, L["‹ Knowledge Center"], function() open("knowledge") end)
    if not query:match("%S") then
        Row(rows, L["Type /ag know and what to look for."])
        return
    end
    local results = KC:Search(query, KC.PAGE_LIMIT)
    Row(rows, (L["%d found for \"%s\". Click one for more."]):format(#results, query))
    if #results == 0 then
        Row(rows, L["Nothing found. Try a shorter word, a zone, or a kind of vendor or trainer."])
        return
    end
    ResultRows(rows, results, open, "know:" .. query)
end

E.ActivityPages.kitem = function(page, rows, open)
    local n = tonumber(tostring(page or ""):match("^kitem:(%d+)"))
    local r = n and KC.cache[n]
    if not r then
        Row(rows, L["‹ Knowledge Center"], function() open("knowledge") end)
        Row(rows, L["That result is gone. Search again."])
        return
    end
    local back = r.back or "knowledge"
    Row(rows, L["‹ Back"], function() open(back) end)
    Row(rows, Head(tostring(r.title)) .. "  " .. Dim(KC.KindLabel(r.kind)))
    for _, l in ipairs(KC:Lines(r)) do Row(rows, "  " .. l, nil, l) end
    if KC.CanAct(r) then
        Row(rows, "> " .. tostring(KC.ActLabel(r)), function() KC:Act(r) end)
    end
    -- An NPC or a vendor: everything else known by that name.
    if r.kind == "npc" or r.kind == "service" then
        local name = tostring(r.title)
        Row(rows, (L["Everything about %s"]):format(name), function() open("kentity:" .. name) end)
    end
end

E.ActivityPages.kentity = function(page, rows, open)
    local name = tostring(page or ""):match("^kentity:(.*)$") or ""
    if name == "" then name = KC.TargetName() or "" end
    Row(rows, L["‹ Knowledge Center"], function() open("knowledge") end)
    if name == "" then
        Row(rows, L["Target an NPC, or point at one, then try again."])
        return
    end
    local found = KC:Entity(name)
    Row(rows, Head(name))
    if #found == 0 then
        Row(rows, L["AetherGuide doesn't know anything about this yet."])
        return
    end
    for _, r in ipairs(found) do
        local n = Keep(r)
        r.back = "kentity:" .. name
        Row(rows, Dim(KC.KindLabel(r.kind)) .. "  " .. tostring(r.detail or r.title), function() open("kitem:" .. n) end)
        if r.kind ~= "step" then
            local more = E:KnowledgeInspect(r.kind, r.id)
            for i = 1, math.min(4, type(more) == "table" and #more or 0) do Row(rows, "    " .. tostring(more[i])) end
        end
    end
end

-- The activity center's home gets a Knowledge Center row at the top.
do
    local A = E.Adaptive
    if A and A.Rows and not A.kcWrapped then
        A.kcWrapped = true
        local rows0 = A.Rows
        function A:Rows(page, ...)
            local rows = rows0(self, page, ...)
            if page == "home" and type(rows) == "table" then
                local O = E.Onboarding
                local extra = { { text = Head(L["Knowledge Center: search everything"]), onClick = function() A:Open("knowledge") end,
                    tooltip = L["Guides, steps, NPCs, vendors and trainers, recipes, settings and commands, all at once."] } }
                if O and O.Progress then
                    local done, total = O:Progress()
                    if done < total then
                        extra[#extra + 1] = { text = (L["Getting started: %d of %d done"]):format(done, total), onClick = function() A:Open("onboarding") end }
                    end
                end
                for i = #extra, 1, -1 do table.insert(rows, math.min(2, #rows + 1), extra[i]) end
            end
            return rows
        end
    end
end

---------------------------------------------------------------------------
-- NPC tooltips: one line when the services data knows the name.
---------------------------------------------------------------------------
E:RegisterSetting({
    key = "knowledgeTooltip", section = "other", default = true,
    label = L["Knowledge line on NPC tooltips"],
    tooltip = L["Vendors, trainers, innkeepers and flight masters get one line saying what they are. /ag know target shows the rest."],
})

local nameIndex, nameIndexFrom
function KC.ServiceByName(name)
    local d = Services(false)
    if not d or type(name) ~= "string" then return nil end
    if nameIndexFrom ~= d then
        nameIndex, nameIndexFrom = {}, d
        for _, list in pairs(d) do
            for _, s in ipairs(list) do
                if type(s[2]) == "string" and not nameIndex[s[2]] then nameIndex[s[2]] = s end
            end
        end
    end
    return nameIndex[name]
end

function KC.TooltipLine(name)
    local s = KC.ServiceByName(name)
    if not s then return nil end
    return (L["%s. /ag know target for more."]):format(KC.ServiceRole(s))
end

do
    local QT = E.QuestTooltip
    if QT and QT.Decorate and not QT.kcWrapped then
        QT.kcWrapped = true
        local decorate0 = QT.Decorate
        function QT:Decorate(tooltip, name, guid, kind, data, ...)
            decorate0(self, tooltip, name, guid, kind, data, ...)
            if kind ~= "unit" or E:GetSetting("knowledgeTooltip") == false then return end
            local line = KC.TooltipLine(name)
            if line and tooltip and tooltip.AddLine then
                tooltip:AddLine(line, 0.6, 0.85, 1.0, true)
                if tooltip.Show then tooltip:Show() end
            end
        end
    end
end

---------------------------------------------------------------------------
-- /ag know
---------------------------------------------------------------------------
function KC:Command(rest)
    local raw = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local low = raw:lower()
    if raw == "" then
        if not self:OpenPage("knowledge") then E:Print(L["Type /ag know and what to look for."]) end
        return
    end
    if low == "target" or low == "it" or low == "this" then
        local name = KC.TargetName()
        if not name then E:Print(L["Target an NPC, or point at one, then try again."]); return end
        local found = self:Entity(name)
        if not self:OpenPage("kentity:" .. name) then
            E:Print((L["%s: %d things known."]):format(name, #found))
        end
        return
    end
    local linkName = KC.LinkName(raw)
    if linkName then
        if not self:OpenPage("kentity:" .. linkName) then
            E:Print((L["%s: %d things known."]):format(linkName, #self:Entity(linkName)))
        end
        return
    end
    if E.ServicePins then pcall(E.ServicePins.FromSearch, E.ServicePins, raw) end
    if not self:OpenPage("know:" .. raw) then
        local results = self:Search(raw, 6)
        if #results == 0 then E:Print(L["Nothing found."]); return end
        for _, r in ipairs(results) do
            E:Print(("%s: %s%s"):format(KC.KindLabel(r.kind), tostring(r.title), r.detail and (" - " .. tostring(r.detail)) or ""))
        end
    end
end

E:RegisterSlash("know", function(rest) KC:Command(rest) end,
    L["the Knowledge Center: /ag know <words> searches everything, /ag know target shows what's known about your target"])
