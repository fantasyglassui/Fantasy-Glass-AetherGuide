-- AetherGuide/DashWidgets.lua
-- 8.2 phase 14 (8134): your own dashboard widgets. Next to the home's own
-- panels (which you can already hide and order: DashboardPanels.lua), make
-- rows of your own, each from a source you pick:
--   search     what a search finds, filters too ("kind:quest level:20-30")
--   ideas      things worth doing now (the same list as "Do next")
--   goals      your goals and how far you are
--   workflows  your workflows, one click each
--   commands   AetherGuide commands you pick ("town, shoplist, trash")
-- Each is a row on the home under its own title, ordered and hidden like
-- any other panel and kept in your workspaces. Per character, at most
-- DW.MAX widgets of DW.MAX_ITEMS items.
--   /ag workspace widgets                      the editor
--   /ag workspace widget add <source> <title>[: <search or commands>]
--   /ag workspace widget delete <n> | size <n> <items>
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local DW = {}
E.DashWidgets = DW

DW.MAX = 6
DW.MAX_ITEMS = 8
DW.ITEMS = 4
DW.TITLE_MAX = 30
DW.QUERY_MAX = 80
DW.ORDER = 93      -- where they go on the home (each one a little after the one before)
DW.SOURCES = { "search", "ideas", "goals", "workflows", "commands" }
DW.SOURCE_LABELS = { search = "Search", ideas = "Ideas for now", goals = "Your goals", workflows = "Your workflows",
    commands = "Commands" }
local isSource = {}
for _, s in ipairs(DW.SOURCES) do isSource[s] = true end
DW.IsSource = isSource

local function Trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local ICON = "Interface\\Icons\\INV_Misc_Note_01"

---------------------------------------------------------------------------
-- Saved widgets: AetherGuideCharDB.dashWidgets = { { id, title, source, query, size } }
---------------------------------------------------------------------------
function DW.CleanWidget(w)
    if type(w) ~= "table" or not isSource[w.source] then return nil end
    local title = Trim(tostring(w.title or ""):gsub("[|\\]", "")):sub(1, DW.TITLE_MAX)
    if title == "" then title = L[DW.SOURCE_LABELS[w.source]] end
    local id = type(w.id) == "string" and w.id:match("^myWidget%d+$") and w.id or nil
    local size = math.floor(tonumber(w.size) or DW.ITEMS)
    size = math.max(1, math.min(DW.MAX_ITEMS, size))
    local query = type(w.query) == "string" and Trim(w.query:gsub("|", "")):sub(1, DW.QUERY_MAX) or nil
    if query == "" then query = nil end
    return { id = id, title = title, source = w.source, query = query, size = size }
end

function DW:List()
    local db = type(AetherGuideCharDB) == "table" and AetherGuideCharDB or nil
    if not db then self.mem = self.mem or {}; return self.mem end
    local list = type(db.dashWidgets) == "table" and db.dashWidgets or {}
    local out, used = {}, {}
    for _, w in ipairs(list) do
        local c = DW.CleanWidget(w)
        if c and #out < DW.MAX then
            if not c.id or used[c.id] then
                local n = 1
                while used["myWidget" .. n] do n = n + 1 end
                c.id = "myWidget" .. n
            end
            used[c.id] = true
            out[#out + 1] = c
        end
    end
    -- Nothing saved until you make one.
    if type(db.dashWidgets) == "table" then db.dashWidgets = out end
    return out
end

-- Adds one; returns it or nil and why ("full", "source", "query").
function DW:Add(source, title, query)
    source = tostring(source or ""):lower()
    if source == "search" and not (query and Trim(query) ~= "") then return nil, "query" end
    if source == "commands" and not (query and Trim(query) ~= "") then return nil, "query" end
    if not isSource[source] then return nil, "source" end
    local list = self:List()
    if #list >= DW.MAX then return nil, "full" end
    list[#list + 1] = { title = title, source = source, query = query }
    if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.dashWidgets = list end
    list = self:List()
    self:Register()
    return list[#list]
end

function DW:Delete(n)
    local list = self:List()
    n = tonumber(n)
    if not (n and list[n]) then return false end
    table.remove(list, n)
    self:Register()
    return true
end

function DW:SetSize(n, size)
    local list = self:List()
    local w = list[tonumber(n) or 0]
    if not w then return false end
    w.size = math.max(1, math.min(DW.MAX_ITEMS, math.floor(tonumber(size) or DW.ITEMS)))
    return true
end

---------------------------------------------------------------------------
-- What each source shows (home section items)
---------------------------------------------------------------------------
local function Run(cmd)
    local KC = E.KnowledgeCenter
    return KC and KC.RunCommand and KC.RunCommand(cmd)
end

-- "town, shoplist trash" -> { "town", "shoplist", "trash" }: only words that
-- are AetherGuide commands. Pure but for the command list.
function DW.CommandWords(query, commands)
    local out, seen = {}, {}
    for word in tostring(query or ""):lower():gsub("/ag", " "):gmatch("[%w]+") do
        if (commands or {})[word] and not seen[word] then seen[word] = true; out[#out + 1] = word end
    end
    return out
end

DW.FILL = {}
function DW.FILL.search(w)
    local SQ, KC = E.SearchSyntax, E.KnowledgeCenter
    local results = SQ and SQ.Search(w.query, w.size) or E:KnowledgeSearch(w.query, w.size)
    local out = {}
    for _, r in ipairs(results) do
        local res = r
        out[#out + 1] = { text = tostring(r.title), icon = ICON,
            tip = function()
                local lines = { { text = KC and KC.KindLabel and KC.KindLabel(res.kind) or tostring(res.kind), color = "muted" } }
                if res.detail then lines[#lines + 1] = { text = tostring(res.detail) } end
                return tostring(res.title), lines
            end,
            click = function()
                if KC and KC.CanAct and KC.CanAct(res) then KC:Act(res)
                elseif KC then KC:OpenPage("know:" .. w.query) end
            end }
    end
    return out
end
function DW.FILL.ideas(w)
    local out = {}
    for _, o in ipairs(E.Opportunities and E:Opportunities({ limit = w.size }) or {}) do
        local opp = o
        out[#out + 1] = { text = tostring(o.title), icon = ICON,
            tip = function() return tostring(opp.title), { { text = tostring(opp.why or ""), color = "muted" } } end,
            click = function()
                if type(opp.act) == "function" then
                    local ok, err = pcall(opp.act)
                    if not ok then E:ReportError("widget", err) end
                elseif opp.why then E:Print((L["%s: %s"]):format(tostring(opp.title), tostring(opp.why))) end
            end }
    end
    return out
end
function DW.FILL.goals(w)
    local G = E.Goals
    local out = {}
    if not (G and G.Plan) then return out end
    for _, r in ipairs(G:Plan()) do
        if #out >= w.size then break end
        local row = r
        local name = G.Name and G.Name(r.goal) or tostring(r.goal.kind)
        out[#out + 1] = { text = r.goal.kind == "text" and name or ("%s %d%%"):format(name, math.floor(r.share * 100 + 0.5)), icon = ICON,
            tip = function() return name, { { text = tostring(row.next or L["done"]) } } end,
            click = function() Run("/ag goals") end }
    end
    return out
end
function DW.FILL.workflows(w)
    local WF = E.Workflows
    local out = {}
    for _, f in ipairs(WF and WF:Data().list or {}) do
        if #out >= w.size then break end
        local name = f.name
        out[#out + 1] = { text = name, icon = ICON,
            tip = function() return name, { { text = (L["%d steps. Click: run it. Right-click: change it."]):format(#f.steps), color = "muted" } } end,
            click = function() WF:Run(name) end,
            rightClick = function() local KC = E.KnowledgeCenter; if KC then KC:OpenPage("workflow:" .. name) end end }
    end
    return out
end
function DW.FILL.commands(w)
    local out = {}
    for _, word in ipairs(DW.CommandWords(w.query, E.slashCommands)) do
        if #out >= w.size then break end
        local c = E.slashCommands[word]
        out[#out + 1] = { text = "/ag " .. word, icon = ICON,
            tip = function() return "/ag " .. word, { { text = c.help and L[c.help] or "", color = "muted" } } end,
            click = function() Run("/ag " .. word) end }
    end
    return out
end

function DW.Items(w)
    local fill = DW.FILL[w.source]
    if not fill then return {} end
    local ok, items = pcall(fill, w)
    return ok and items or {}
end

---------------------------------------------------------------------------
-- On the home
---------------------------------------------------------------------------
DW.registered = {}
function DW:Register()
    local D = E.Dashboard
    if not (D and D.AddHomeSection and D.homeSections) then return end
    for id in pairs(DW.registered) do
        for i = #D.homeSections, 1, -1 do if D.homeSections[i].id == id then table.remove(D.homeSections, i) end end
    end
    DW.registered = {}
    for i, w in ipairs(self:List()) do
        local id = w.id
        DW.registered[id] = true
        D:AddHomeSection({ id = id, order = DW.ORDER + i / 100, head = w.title, items = function()
            for _, x in ipairs(DW:List()) do if x.id == id then return DW.Items(x) end end
            return {}
        end })
    end
    if D.IsShown and D:IsShown() and D.Refresh then pcall(D.Refresh, D) end
end
E:RegisterCallback("ENGINE_READY", function() DW:Register() end)
E:OnGameEvent("PLAYER_LOGIN", "DashWidgets", function() DW:Register() end)

---------------------------------------------------------------------------
-- The editor (a Knowledge Center page)
---------------------------------------------------------------------------
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Head(text) return E:ThemeText("|cffffd966") .. text .. "|r" end
local function Dim(text) return "|cff99aabb" .. text .. "|r" end

E.ActivityPages = E.ActivityPages or {}
E.ActivityPages.widgets = function(_, rows, open)
    Row(rows, L["‹ Workspaces"], function() open("workspaces") end)
    Row(rows, Head(L["Your own home rows"]), nil, L["Rows you make for the dashboard's home, each from a source you pick."])
    local list = DW:List()
    if #list == 0 then Row(rows, "  " .. Dim(L["None yet. Add one below."])) end
    for i, w in ipairs(list) do
        local n = i
        Row(rows, ("  %d. %s  %s"):format(i, w.title, Dim(L[DW.SOURCE_LABELS[w.source]] .. (w.query and (": " .. w.query) or "") .. ", " .. (L["%d items"]):format(w.size))),
            function()
                if IsControlKeyDown and IsControlKeyDown() then DW:Delete(n)
                else DW:SetSize(n, w.size % DW.MAX_ITEMS + 1) end
                DW:Register()
                open("widgets")
            end, L["Click: show more items (back to 1 after 8). Ctrl-click: delete it."])
    end
    Row(rows, Head(L["Add a row"]), nil, L["Click a source to add a row from it."])
    Row(rows, "  + " .. L["Ideas for now"], function() DW:Add("ideas", L["Ideas for now"]); open("widgets") end)
    Row(rows, "  + " .. L["Your goals"], function() DW:Add("goals", L["Your goals"]); open("widgets") end)
    Row(rows, "  + " .. L["Your workflows"], function() DW:Add("workflows", L["Your workflows"]); open("widgets") end)
    local KC = E.KnowledgeCenter
    local last = KC and KC.recent and KC.recent[1]
    if last then
        Row(rows, "  + " .. (L["Search: %s"]):format(last), function() DW:Add("search", last, last); open("widgets") end,
            L["What you searched for last, as a row that stays up to date."])
    end
    Row(rows, "  " .. Dim(L["Any search: /ag workspace widget add search Quests here: kind:quest zone:elwynn"]))
    Row(rows, "  " .. Dim(L["Commands: /ag workspace widget add commands Town: town, shoplist, trash"]))
    Row(rows, Head(L["Show, hide and order every row"]), function()
        local D = E.Dashboard
        if D and D.OpenSettings then D:OpenSettings("panels") end
    end, L["The dashboard's settings, Dashboard panels."])
end

-- /ag workspace widget(s) ...
do
    local c = E.slashCommands and E.slashCommands.workspace
    if c and not c.widgetsWrapped then
        c.widgetsWrapped = true
        local fn0 = c.fn
        local WHY = { full = "You have the most rows there can be. Delete one first.",
            source = "Sources: search, ideas, goals, workflows, commands.",
            query = "Say what to search for or which commands, after a colon." }
        c.fn = function(rest, ...)
            local word, more = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
            word = (word or ""):lower()
            if word ~= "widget" and word ~= "widgets" then return fn0(rest, ...) end
            local sub, arg = more:match("^(%S*)%s*(.-)$")
            sub = (sub or ""):lower()
            if sub == "add" then
                local source, rest2 = arg:match("^(%S+)%s*(.-)$")
                local title, query = (rest2 or ""):match("^(.-)%s*:%s*(.+)$")
                title = title or rest2
                local w, why = DW:Add(source, title, query)
                E:Print(w and (L["Added %s to the dashboard's home."]):format(w.title) or L[WHY[why] or WHY.source])
            elseif sub == "delete" then
                E:Print(DW:Delete(arg) and L["Row deleted."] or L["Which one? /ag workspace widgets lists them with numbers."])
            elseif sub == "size" then
                local n, size = arg:match("^(%d+)%s+(%d+)$")
                E:Print(n and DW:SetSize(n, size) and L["Changed."] or L["/ag workspace widget size <number> <items, 1 to 8>"])
            else
                local KC = E.KnowledgeCenter
                if not (KC and KC:OpenPage("widgets")) then
                    for i, w in ipairs(DW:List()) do AetherGuide.Out(("  %d. %s (%s)"):format(i, w.title, w.source)) end
                    E:Print(L["/ag workspace widget add <source> <title>: <search or commands>"])
                end
            end
        end
    end
    -- On the workspaces page.
    local page0 = E.ActivityPages and E.ActivityPages.workspaces
    if page0 then
        E.ActivityPages.workspaces = function(page, rows, open)
            page0(page, rows, open)
            rows[#rows + 1] = { text = E:ThemeText("|cffffd966") .. L["Your own home rows"] .. "|r", onClick = function() open("widgets") end,
                tooltip = L["Rows you make for the dashboard's home, each from a source you pick."] }
        end
    end
end
