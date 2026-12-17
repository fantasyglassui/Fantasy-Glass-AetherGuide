-- AetherGuide/ConceptAFactory.lua
-- Concept A (development overlay 5): more specialist pages inside the window
-- (ConceptA.lua has the overview). Each page is a face on the module that
-- owns the data; it keeps nothing of its own and saves only through that
-- module, when you press the button that says so.
--
--   Guide Factory: the guide generator's own kinds (GuideGenerator.lua's
--   KIND_ORDER and their help lines), what you type goes to the kind as its
--   arguments, the draft is previewed in memory with the generator's review
--   lines, then saved as an unreviewed draft (GuideGenerator's own draft
--   list) or thrown away. Never published, loaded or followed from here.
--   Studio: your guide rules (StudioChecks: add, turn off and on), test
--   players (StudioPublish scenarios) and the publication check (read only).
--   Professions: what an item takes to make (Workshop's tree, 1 to 100),
--   folding its parts, what to make and buy with prices seen (unknown ones
--   said plainly); crafting projects (CraftProjects: new, add, current,
--   take off after asking), within that module's own limits. Nothing is
--   crafted, bought or sold.
--   Dungeons: the instances the add-on knows (DungeonIntel), each with its
--   own rows. Collections: the entries for you, and your goals
--   (Collections' own goal list).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local C = E.ConceptA
if not (C and C.Pages) then return end
local U = C.U
local Safe, Str, Finite = U.Safe, U.Str, U.Finite
local Pages = C.Pages

C.MAX_INPUT = 200
C.MAX_TREE_COUNT = 100
C.MAX_PREVIEW_STEPS = 2000

local function AddRow(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end
local function Back(rows, key, title)
    AddRow(rows, L["Back"], function() C:OpenEmbedded(key, title or C.EMBED_TITLES[key]) end)
end
local function Lines(rows, list, max)
    if type(list) ~= "table" then return end
    for j = 1, math.min(#list, max or 500) do
        local v = list[j]
        if type(v) == "table" then v = v.text end
        local t = Str(v)
        if t ~= "" then AddRow(rows, t, nil, t) end
    end
end
local function Status(rows)
    if C.pageStatus then table.insert(rows, 1, { text = C.pageStatus }) end
end
function C:PageFail(why)
    self.pageStatus = type(why) == "string" and why ~= "" and why or L["Nothing changed."]
    self:Notify(self.pageStatus)
    self.embedRows = nil
    if self:IsShown() then self:Render() end
    return false
end

---------------------------------------------------------------------------
-- Pages with a text box (the window shows it under them)
---------------------------------------------------------------------------
-- { [page] = { label = button words, submit = fn(text), initial = fn() } }
C.INPUT_PAGES = {}

-- The box's text to the page: checked for length and escape codes first.
function C:SubmitInput(text)
    local page = C.INPUT_PAGES[self.embedded]
    if not page then return self.ApplyField and self:ApplyField(text) end
    if U.Fighting() then return self:PageFail(L["Not in a fight. Try again after it."]) end
    if text == nil and self.editorInput then text = self.editorInput:GetText() end
    if type(text) ~= "string" or #text > C.MAX_INPUT or text:find("[%c|]") then
        return self:PageFail(L["That value can't be used here."])
    end
    self.pageStatus = nil
    return page.submit((text:gsub("^%s+", ""):gsub("%s+$", "")))
end

local TITLES = {
    ["@factory"] = L["Guide Factory"], ["@generate"] = L["Guide Factory"], ["@generated"] = L["Guide Factory"],
    ["@rules"] = L["Guide rules"], ["@ruleadd"] = L["Guide rules"], ["@scenarios"] = L["Test players"],
    ["@publishcheck"] = L["Publication check"], ["@crafttree"] = L["Recipe tree"], ["@craftsummary"] = L["Recipe tree"],
    ["@projects"] = L["Crafting projects"], ["@project"] = L["Crafting projects"], ["@projectnew"] = L["Crafting projects"],
    ["@projectadd"] = L["Crafting projects"], ["@projectdrop"] = L["Crafting projects"],
    ["@instances"] = L["Instances"], ["@instance"] = L["Instances"],
    ["@collectionlist"] = L["Your collection"], ["@collectionitem"] = L["Collection goals"],
}
local NATIVE = {
    ["@factory"] = { "studio", "gen" }, ["@generate"] = { "studio", "gen" }, ["@generated"] = { "studio", "drafts" },
    ["@rules"] = { "studio", "rules" }, ["@ruleadd"] = { "studio", "rules" }, ["@scenarios"] = { "studio", "scenario" },
    ["@publishcheck"] = { "studio", "publish" },
}
for key, title in pairs(TITLES) do
    C.EMBED_TITLES[key] = title
    local n = NATIVE[key]
    if n then C.EMBED_NATIVE[key] = function() C:Launch(n[1], n[2]) end
    elseif key:find("^@craft") or key:find("^@project") then C.EMBED_NATIVE[key] = function() C:Activity("workshop") end
    elseif key:find("^@instance") then C.EMBED_NATIVE[key] = function() C:Activity("instance") end
    else C.EMBED_NATIVE[key] = function() C:Activity("collect") end end
end

---------------------------------------------------------------------------
-- Guide Factory
---------------------------------------------------------------------------
local function Kinds()
    local GEN = E.GuideGen
    local out = {}
    if not (GEN and type(GEN.KINDS) == "table" and type(GEN.KIND_ORDER) == "table") then return out end
    for _, word in ipairs(GEN.KIND_ORDER) do
        local k = GEN.KINDS[word]
        if type(k) == "table" and type(k.fn) == "function" then out[#out + 1] = { word = word, help = Str(k.help) } end
    end
    return out
end
C.FactoryKinds = Kinds

-- A route the generator made, checked before it's shown or kept.
local function CheckDraft(g)
    if type(g) ~= "table" or type(g.steps) ~= "table" or #g.steps == 0 then return false, nil end
    if #g.steps > C.MAX_PREVIEW_STEPS then return false, L["That draft is too big to keep. Try fewer levels or one zone."] end
    if E.ValidateRouteData then
        local ok, why = Safe(E.ValidateRouteData, E, g)
        if not ok then return false, (L["The draft doesn't read back: %s"]):format(Str(why)) end
    end
    return true
end

Pages["@factory"] = function(rows)
    if C.generatedPreview then
        AddRow(rows, L["The draft you made (not kept yet)"], function() C:OpenEmbedded("@generated") end)
    end
    local kinds = Kinds()
    for _, k in ipairs(kinds) do
        AddRow(rows, k.help ~= "" and k.help or k.word, function()
            if C.generatedPreview then C:OpenEmbedded("@generated"); return end
            C.genKind = k.word
            C.pageStatus = nil
            C:OpenEmbedded("@generate")
        end, k.help)
    end
    if #kinds == 0 then AddRow(rows, L["The guide generator isn't loaded."]) end
    AddRow(rows, L["Guide rules"], function() C:OpenEmbedded("@rules") end)
    AddRow(rows, L["Test players"], function() C:OpenEmbedded("@scenarios") end)
    AddRow(rows, L["Publication check"], function() C:OpenEmbedded("@publishcheck") end)
    Back(rows, "@studio", L["Studio"])
    Status(rows)
end

Pages["@generate"] = function(rows)
    local GEN = E.GuideGen
    local k = GEN and GEN.KINDS and GEN.KINDS[C.genKind]
    if not k then AddRow(rows, L["The guide generator isn't loaded."]); Back(rows, "@factory"); return end
    AddRow(rows, Str(k.help), nil, Str(k.help))
    AddRow(rows, L["Type what it asks for in the box below, then Make the draft. Nothing is kept until you save it."])
    Back(rows, "@factory")
    Status(rows)
end

C.INPUT_PAGES["@generate"] = { label = L["Make the draft"], submit = function(text)
    local GEN = E.GuideGen
    local k = GEN and GEN.KINDS and GEN.KINDS[C.genKind]
    if not k then return C:PageFail(L["The guide generator isn't loaded."]) end
    if C.generatedPreview then return C:PageFail(L["Save or throw away the draft you made first."]) end
    local ok, g, why = pcall(k.fn, text)
    if not ok then U.Report("generator " .. tostring(C.genKind), g); return C:PageFail(L["That draft couldn't be made."]) end
    local good, bad = CheckDraft(g)
    if not good then return C:PageFail(bad or (type(why) == "string" and why) or L["Nothing to put in a draft: the loaded packs don't place anything for that."]) end
    -- Kept in memory only: not saved, not loaded as a guide.
    C.generatedPreview = g
    return C:OpenEmbedded("@generated", L["Guide Factory"])
end }

Pages["@generated"] = function(rows)
    local GEN = E.GuideGen
    local g = C.generatedPreview
    if not g then AddRow(rows, L["This page has nothing to show yet."]); Back(rows, "@factory"); return end
    AddRow(rows, (L["%s · %d steps"]):format(Str(g.title), #g.steps))
    if GEN and GEN.SummaryText then AddRow(rows, Str(Safe(GEN.SummaryText, g))) end
    AddRow(rows, L["Save as an unreviewed draft"], function() C:SavePreview(g) end)
    AddRow(rows, L["Throw it away"], function()
        if C.generatedPreview == g then C.generatedPreview = nil end
        C:OpenEmbedded("@factory")
    end)
    Lines(rows, GEN and GEN.ReviewLines and Safe(GEN.ReviewLines, g, nil), 300)
    Status(rows)
end

-- The preview into the generator's own drafts, unreviewed. True when kept.
function C:SavePreview(g)
    local GEN = E.GuideGen
    if U.Fighting() or not g or self.generatedPreview ~= g then return false end
    if not (GEN and GEN.Save) then return self:PageFail(L["The guide generator isn't loaded."]) end
    local good, bad = CheckDraft(g)
    if not good then return self:PageFail(bad) end
    -- A saved draft is not a reviewed one.
    if type(g.generated) == "table" then g.generated.reviewed = false end
    local n, why = Safe(GEN.Save, g)
    if not n then return self:PageFail(why) end
    self.generatedPreview = nil
    self.studioDraft = n
    self.pageStatus = nil
    self:Notify(L["Kept in your drafts, not reviewed yet. Nothing was published or loaded."])
    return self:OpenEmbedded("@draft", Str(g.title))
end

---------------------------------------------------------------------------
-- Studio: rules, test players, publication check
---------------------------------------------------------------------------
Pages["@rules"] = function(rows)
    local SC = E.StudioChecks
    if not (SC and SC.Rules) then AddRow(rows, L["The route editor isn't loaded."]); Back(rows, "@factory"); return end
    AddRow(rows, L["Add a rule"], function() C.pageStatus = nil; C:OpenEmbedded("@ruleadd") end)
    local list = Safe(SC.Rules)
    if type(list) == "table" then
        for j = 1, math.min(#list, SC.MAX_RULES or 30) do
            local r, n = list[j], j
            if type(r) == "table" then
                local text = Str(Safe(SC.RuleText, r))
                AddRow(rows, text, function()
                    -- On or off through the studio's own command, for this rule only.
                    local now = Safe(SC.Rules)
                    if type(now) ~= "table" or now[n] ~= r or U.Fighting() then return C:PageFail(L["That rule changed. Pick it again."]) end
                    Safe(SC.RulesCommand, SC, (r.off and "on " or "off ") .. n)
                end, L["Click to turn it off or on."])
            end
        end
        if #list == 0 then AddRow(rows, L["no rules yet."]) end
    end
    Back(rows, "@factory")
    Status(rows)
end

Pages["@ruleadd"] = function(rows)
    AddRow(rows, L["Rules: vendor <steps>, elite <level>, notes, walk <length>, word <text>, levels <n>."])
    Back(rows, "@rules")
    Status(rows)
end

C.INPUT_PAGES["@ruleadd"] = { label = L["Add a rule"], submit = function(text)
    local SC = E.StudioChecks
    if not (SC and SC.ParseRule and SC.AddRule) then return C:PageFail(L["The route editor isn't loaded."]) end
    local r, why = Safe(SC.ParseRule, text)
    if type(r) ~= "table" then return C:PageFail(why) end
    local ok, err = Safe(SC.AddRule, r)
    if not ok then return C:PageFail(err) end
    return C:OpenEmbedded("@rules")
end }

-- The route a check looks at: the draft you just made, else the one you're on.
local function CheckedRoute()
    if C.generatedPreview then return C.generatedPreview end
    local _, _, g = C:Active()
    return g
end

Pages["@scenarios"] = function(rows)
    local SP = E.StudioPro
    local g = CheckedRoute()
    if not g then AddRow(rows, L["No guide is selected."]); Back(rows, "@factory"); return end
    if not (SP and SP.ScenarioLines) then AddRow(rows, L["The route can't be checked right now."]); Back(rows, "@factory"); return end
    local list = Safe(SP.Scenarios)
    if type(list) ~= "table" or #list == 0 then list = Safe(SP.DefaultScenarios, g) end
    local lines = type(list) == "table" and Safe(SP.ScenarioLines, g, list)
    if type(lines) == "table" then Lines(rows, lines, 500) else AddRow(rows, L["The route can't be checked right now."]) end
    Back(rows, "@factory")
end

-- Read only: what would stop the route being shared, and what to look at.
Pages["@publishcheck"] = function(rows)
    local SP, GEN = E.StudioPro, E.GuideGen
    local g = CheckedRoute()
    if not g then AddRow(rows, L["No guide is selected."]); Back(rows, "@factory"); return end
    local blockers, warnings = nil, nil
    if SP and SP.PublishCheck then blockers, warnings = Safe(SP.PublishCheck, g) end
    if type(blockers) ~= "table" or type(warnings) ~= "table" then
        AddRow(rows, L["The route can't be checked right now."])
    else
        -- The generator's own review rule, also when its check isn't wired in yet.
        local note = L["Made by the guide generator and not reviewed yet. Check it, then /ag studio drafts reviewed (with it open in the editor)."]
        if GEN and GEN.Unreviewed and Safe(GEN.Unreviewed, g) then
            local has = false
            for _, b in ipairs(blockers) do if b == note then has = true end end
            if not has then blockers[#blockers + 1] = note end
        end
        AddRow(rows, (L["Stops sharing: %d"]):format(#blockers))
        Lines(rows, blockers, 200)
        AddRow(rows, (L["To look at: %d"]):format(#warnings))
        Lines(rows, warnings, 200)
    end
    Back(rows, "@factory")
end

---------------------------------------------------------------------------
-- Professions: what an item takes, and crafting projects
---------------------------------------------------------------------------
-- "item count" or "item": the item id and 1..100, or nil.
function C.ParseItemCount(text, max)
    local id, n = Str(text):match("^(%d+)%s+(%d+)$")
    if not id then id, n = Str(text):match("^(%d+)$"), "1" end
    id, n = tonumber(id), tonumber(n)
    if not id or id < 1 or id > C.MAX_ITEM_ID or not n or n < 1 or n > (max or C.MAX_TREE_COUNT) then return nil end
    return id, n
end

local function BuildTree()
    local WS = E.Workshop
    local tree = WS and WS.Tree and Safe(WS.Tree, C.craftItem, C.craftCount2)
    C.craftTree = type(tree) == "table" and tree or nil
    return C.craftTree
end

Pages["@crafttree"] = function(rows)
    local WS = E.Workshop
    AddRow(rows, L["Type an item id and how many (1 to 100), like 2589 5, then Show."])
    if WS and C.craftTree then
        AddRow(rows, L["What to make and buy"], function() C:OpenEmbedded("@craftsummary") end)
        AddRow(rows, L["Count again with your bags"], function() BuildTree() end)
        local closed = C.craftClosed or {}
        for j, v in ipairs(Safe(WS.Lines, C.craftTree, closed) or {}) do
            if j > 500 then break end
            if type(v) == "table" then
                local node = v.node
                local path = type(node) == "table" and node.path
                local kids = path and node.mode == "make" and type(node.children) == "table" and #node.children > 0
                AddRow(rows, Str(v.text), kids and function()
                    C.craftClosed = C.craftClosed or {}
                    C.craftClosed[path] = (not C.craftClosed[path]) or nil
                end or nil, Str(v.text))
            end
        end
    end
    Status(rows)
end

C.INPUT_PAGES["@crafttree"] = { label = L["Show"],
    initial = function() return C.craftItem and (C.craftItem .. " " .. C.craftCount2) or "" end,
    submit = function(text)
        local id, n = C.ParseItemCount(text, C.MAX_TREE_COUNT)
        if not id then return C:PageFail(L["Type an item id and how many (1 to 100), like 2589 5, then Show."]) end
        C.craftItem, C.craftCount2, C.craftClosed = id, n, {}
        if not BuildTree() then return C:PageFail(L["The add-on knows no recipe for that."]) end
        C.embedRows = nil
        C:Render()
        return true
    end }

Pages["@craftsummary"] = function(rows)
    local WS = E.Workshop
    local sum = WS and C.craftTree and Safe(WS.Sum, C.craftTree)
    if type(sum) ~= "table" then AddRow(rows, L["This page has nothing to show yet."]); Back(rows, "@crafttree"); return end
    local function Name(id) local n = Str(Safe(WS.Name, id)); return n ~= "" and n or ("#" .. tostring(id)) end
    for _, v in ipairs(sum.crafts or {}) do AddRow(rows, (L["Make: %s × %d"]):format(Name(v.id), v.times or 0)) end
    -- 9.0: where to buy each (BuyList.lua): a vendor or the Auction House.
    local BL, places = E.BuyList, {}
    if BL and BL.Places then
        local entries = {}
        for _, v in ipairs(sum.buy or {}) do entries[#entries + 1] = { item = v.id, need = v.count or 0, have = 0 } end
        places = BL.Places(entries, "craftsummary", tostring(C.craftItem) .. ":" .. tostring(C.craftCount2), function()
            if C.embedded == "@craftsummary" and C:IsShown() and not (InCombatLockdown and InCombatLockdown()) then C.embedRows = nil; C:Render() end
        end)
    end
    for _, v in ipairs(sum.buy or {}) do
        local price = v.each and Str(Safe(WS.Money, v.each)) or L["no price seen"]
        local text = (L["Buy: %s × %d · %s each"]):format(Name(v.id), v.count or 0, price)
        local r = places[tonumber(v.id) or 0]
        if r then text = text .. " \194\183 " .. BL.PlaceText(r) end
        AddRow(rows, text)
    end
    AddRow(rows, (L["Cost from the prices seen: %s"]):format(Str(Safe(WS.Money, sum.cost or 0))))
    if (sum.unknown or 0) > 0 then AddRow(rows, (L["Prices not seen: %d. The cost leaves them out."]):format(sum.unknown)) end
    Lines(rows, WS.PlanWarnings and Safe(WS.PlanWarnings, sum), 50)
    Back(rows, "@crafttree")
end

-- The project still in the list (by table), with the list and its place.
local function Project(want)
    local CPJ = E.CraftProjects
    local store = CPJ and CPJ.Store and Safe(CPJ.Store)
    if type(AetherGuideCharDB) ~= "table" or type(store) ~= "table" or type(store.list) ~= "table" then return nil end
    for i, p in ipairs(store.list) do if p == want then return p, store, i end end
    return nil, store
end

local function ItemName(id)
    local WS = E.Workshop
    local n = WS and WS.Name and Str(Safe(WS.Name, id)) or ""
    return n ~= "" and n or ("#" .. tostring(id))
end

Pages["@projects"] = function(rows)
    local CPJ = E.CraftProjects
    local store = CPJ and CPJ.Store and Safe(CPJ.Store)
    if type(AetherGuideCharDB) ~= "table" or type(store) ~= "table" or type(store.list) ~= "table" then
        AddRow(rows, L["That tool isn't in this version."]); return
    end
    AddRow(rows, L["New project"], function() C.pageStatus = nil; C:OpenEmbedded("@projectnew") end)
    local _, cur = Safe(CPJ.Current, CPJ)
    for j = 1, math.min(#store.list, CPJ.MAX or 10) do
        local p = store.list[j]
        if type(p) == "table" then
            local text = Str(p.name) .. ((j == cur) and ("  ·  " .. L["current"]) or "")
            AddRow(rows, text, function() C.selectedProject = p; C:OpenEmbedded("@project") end)
        end
    end
    Status(rows)
end

Pages["@projectnew"] = function(rows)
    AddRow(rows, L["Type a name for the project (up to 40 letters), then Make it."])
    Back(rows, "@projects")
    Status(rows)
end

C.INPUT_PAGES["@projectnew"] = { label = L["Make it"], submit = function(text)
    local CPJ = E.CraftProjects
    local _, store = Project(nil)
    if not (CPJ and type(store) == "table") then return C:PageFail(L["That tool isn't in this version."]) end
    if text == "" or #text > 40 then return C:PageFail(L["Type a name for the project (up to 40 letters), then Make it."]) end
    local p, why = Safe(CPJ.New, store, text, (time and Safe(time)) or 0)
    if type(p) ~= "table" then return C:PageFail(why) end
    Safe(CPJ.Changed)
    C.selectedProject = p
    return C:OpenEmbedded("@project")
end }

Pages["@project"] = function(rows)
    local CPJ = E.CraftProjects
    local p, store, i = Project(C.selectedProject)
    if not p then AddRow(rows, L["That project is gone."]); Back(rows, "@projects"); return end
    local _, cur = Safe(CPJ.Current, CPJ)
    AddRow(rows, Str(p.name) .. ((i == cur) and ("  ·  " .. L["current"]) or ""))
    AddRow(rows, L["Add something to make"], function() C.pageStatus = nil; C:OpenEmbedded("@projectadd") end)
    if i ~= cur then
        AddRow(rows, L["Make it the current project"], function()
            local now, st, n = Project(p)
            if not now or U.Fighting() then return C:PageFail(L["That project is gone."]) end
            st.current = n
            Safe(CPJ.Changed)
        end)
    end
    for _, it in ipairs(type(p.items) == "table" and p.items or {}) do
        local id = it.id
        AddRow(rows, ("%s × %s"):format(ItemName(id), tostring(it.count or "?")), function()
            C.dropProject, C.dropItem = p, id
            C:OpenEmbedded("@projectdrop")
        end, L["Click to take it off the project (you'll be asked)."])
    end
    Lines(rows, CPJ.Lines and Safe(CPJ.Lines, CPJ, p), 100)
    Back(rows, "@projects")
    Status(rows)
end

Pages["@projectadd"] = function(rows)
    AddRow(rows, L["Type an item id and how many (1 to 1000), like 4245 2, then Add."])
    Back(rows, "@project")
    Status(rows)
end

C.INPUT_PAGES["@projectadd"] = { label = L["Add"], submit = function(text)
    local CPJ = E.CraftProjects
    local p = Project(C.selectedProject)
    if not (CPJ and p) then return C:PageFail(L["That project is gone."]) end
    local id, n = C.ParseItemCount(text, 1000)
    if not id then return C:PageFail(L["Type an item id and how many (1 to 1000), like 4245 2, then Add."]) end
    -- The project's own limit holds for an item already in it too.
    for _, it in ipairs(type(p.items) == "table" and p.items or {}) do
        if it.id == id and (Finite(it.count) or 0) + n > 1000 then return C:PageFail(L["Type the item and how many, up to 1000."]) end
    end
    local added, why = Safe(CPJ.AddItem, p, id, n)
    if not added then return C:PageFail(why) end
    Safe(CPJ.Changed)
    return C:OpenEmbedded("@project")
end }

Pages["@projectdrop"] = function(rows)
    local CPJ = E.CraftProjects
    local p = Project(C.dropProject)
    local id = C.dropItem
    if not (p and id) then AddRow(rows, L["That project is gone."]); Back(rows, "@projects"); return end
    AddRow(rows, (L["Take %s off this project?"]):format(ItemName(id)))
    AddRow(rows, L["Take it off"], function()
        if Project(p) and C.dropProject == p and C.dropItem == id and not U.Fighting() then
            Safe(CPJ.DropItem, p, id)
            Safe(CPJ.Changed)
        end
        C.dropProject, C.dropItem = nil, nil
        C:OpenEmbedded("@project")
    end)
    Back(rows, "@project")
end

---------------------------------------------------------------------------
-- Dungeons and collections
---------------------------------------------------------------------------
Pages["@instances"] = function(rows)
    local DI = E.DungeonIntel
    local list = DI and DI.Dungeons and Safe(DI.Dungeons, DI)
    if type(list) == "table" then
        for j = 1, math.min(#list, 500) do
            local v = list[j]
            if type(v) == "table" and type(v.guide) == "table" then
                local g = v.guide
                AddRow(rows, Str(g.title or g.dungeon), function() C.instance = g; C:OpenEmbedded("@instance", Str(g.title or g.dungeon)) end)
            end
        end
    end
    if #rows == 0 then AddRow(rows, L["No dungeon walkthroughs are loaded."]) end
end

-- One instance: DungeonIntel's own rows; their links open here.
Pages["@instance"] = function(rows)
    local DI = E.DungeonIntel
    local g = C.instance
    if DI and DI.InstanceRows and type(g) == "table" then
        Safe(DI.InstanceRows, DI, g, rows, function(key) C:OpenEmbedded(key) end)
    end
    if #rows == 0 then AddRow(rows, L["The add-on has no overview for this one."]) end
    Back(rows, "@instances")
end

Pages["@collectionlist"] = function(rows)
    local CO = E.Collections
    if CO and CO.Ensure then Safe(CO.Ensure, CO) end
    local list = CO and CO.List and Safe(CO.List, CO)
    if type(list) == "table" then
        for j = 1, math.min(#list, C.MAX_RETAINED) do
            local r = list[j]
            if type(r) == "table" and type(r.e) == "table" and type(r.e.key) == "string" then
                local key = r.e.key
                local text = Str(CO.Line and Safe(CO.Line, r) or r.e.name or key)
                AddRow(rows, text, function() C.collectionKey = key; C:OpenEmbedded("@collectionitem") end, text)
            end
        end
    end
    if #rows == 0 then AddRow(rows, L["Collection data isn't loaded."]) end
end

local function Entry(key)
    local CO = E.Collections
    for _, r in ipairs(CO and CO.List and Safe(CO.List, CO) or {}) do
        if type(r) == "table" and type(r.e) == "table" and r.e.key == key then return r end
    end
    return nil
end

Pages["@collectionitem"] = function(rows)
    local CO = E.Collections
    local key = C.collectionKey
    local r = key and Entry(key)
    if not r then AddRow(rows, L["Collection data isn't loaded."]); Back(rows, "@collectionlist"); return end
    AddRow(rows, Str(CO.Line and Safe(CO.Line, r) or r.e.name or key))
    if CO.Goals and CO.Toggle and type(AetherGuideCharDB) == "table" then
        local on = Safe(CO.IsGoal, CO, key)
        AddRow(rows, on and L["Take it off my goals"] or L["Add it to my goals"], function()
            if U.Fighting() or C.collectionKey ~= key then return end
            local goals = Safe(CO.Goals)
            if type(goals) ~= "table" then return end
            local added = Safe(CO.Toggle, goals, key)
            local name = Str(CO.Name and Safe(CO.Name, r.e) or r.e.name or key)
            if added == nil then C:PageFail(L["That's 20 goals already: take one off first."])
            else C:Notify((added and L["Added to your collection goals: %s."] or L["Taken off your collection goals: %s."]):format(name)) end
        end)
    end
    Back(rows, "@collectionlist")
    Status(rows)
end

---------------------------------------------------------------------------
-- Development overlay 6: comparing two routes, test players kept by name,
-- and the window check
---------------------------------------------------------------------------
C.MAX_COMPARE_STEPS = 4000 -- both routes together
C.MAX_COMPARE_PAIRS = 400

C.EMBED_TITLES["@compare"] = L["Compare two guides"]
C.EMBED_TITLES["@comparedone"] = L["Compare two guides"]
C.EMBED_TITLES["@scenarioadd"] = L["Test players"]
C.EMBED_TITLES["@scenario"] = L["Test players"]
C.EMBED_TITLES["@scenariodelete"] = L["Test players"]
C.EMBED_TITLES["@windowaudit"] = L["Window check"]
C.EMBED_NATIVE["@compare"] = function() C:Launch("studio", "diff") end
C.EMBED_NATIVE["@comparedone"] = C.EMBED_NATIVE["@compare"]
for _, key in ipairs({ "@scenarioadd", "@scenario", "@scenariodelete" }) do C.EMBED_NATIVE[key] = function() C:Launch("studio", "scenario") end end
C.EMBED_NATIVE["@windowaudit"] = function() C:Classic("settings") end

Pages["@compare"] = function(rows)
    AddRow(rows, L["Type two guide ids with a space between, then Compare. Nothing is changed."])
    Back(rows, "@studio", L["Studio"])
    Status(rows)
end

-- The studio's own comparison of two loaded routes (StudioPro.DiffColumns),
-- kept as text pairs while the window is open. Read only.
C.INPUT_PAGES["@compare"] = { label = L["Compare"], submit = function(text)
    local SP = E.StudioPro
    if not (SP and SP.FindRoute and SP.DiffColumns) then return C:PageFail(L["The route can't be checked right now."]) end
    local a, b = text:match("^(%S+)%s+(%S+)$")
    if not a or a == b then return C:PageFail(L["Type two guide ids with a space between, then Compare. Nothing is changed."]) end
    local ga, gb = Safe(SP.FindRoute, a, false), Safe(SP.FindRoute, b, false)
    if type(ga) ~= "table" or type(gb) ~= "table" or ga == gb or type(ga.steps) ~= "table" or type(gb.steps) ~= "table" then
        return C:PageFail(L["That route isn't loaded."])
    end
    if #ga.steps + #gb.steps > C.MAX_COMPARE_STEPS then
        return C:PageFail((L["Those two have more than %d steps together; compare them with /ag studio diff."]):format(C.MAX_COMPARE_STEPS))
    end
    local cols = Safe(SP.DiffColumns, ga, gb, nil, false)
    if type(cols) ~= "table" or type(cols[1]) ~= "table" or type(cols[2]) ~= "table" then return C:PageFail(L["The route can't be checked right now."]) end
    local left, right = {}, {}
    for j = 1, math.min(C.MAX_COMPARE_PAIRS, math.max(#cols[1], #cols[2])) do
        left[j] = Str(cols[1][j]):sub(1, C.MAX_TEXT)
        right[j] = Str(cols[2][j]):sub(1, C.MAX_TEXT)
    end
    C.compareResult = { left, right, cut = math.max(#cols[1], #cols[2]) > C.MAX_COMPARE_PAIRS }
    return C:OpenEmbedded("@comparedone")
end }

Pages["@comparedone"] = function(rows)
    local r = C.compareResult
    if type(r) ~= "table" then AddRow(rows, L["This page has nothing to show yet."]); Back(rows, "@compare"); return end
    for j = 1, math.max(#r[1], #r[2]) do
        local a, b = r[1][j] or "", r[2][j] or ""
        if a:match("%S") or b:match("%S") then
            AddRow(rows, "A: " .. a, nil, a)
            AddRow(rows, "B: " .. b, nil, b)
        end
    end
    if r.cut then AddRow(rows, (L["Only the first %d lines are shown. /ag studio diff shows them all."]):format(C.MAX_COMPARE_PAIRS)) end
    Back(rows, "@compare")
end

-- Test players: add (the studio's own grammar), look at one, delete after asking.
C.MAX_SCENARIO_DONE, C.MAX_SCENARIO_PATHS = 80, 20

local scenarios = Pages["@scenarios"]
Pages["@scenarios"] = function(rows)
    local SP = E.StudioPro
    if SP and SP.ParseScenario and SP.AddScenario and SP.Scenarios then
        AddRow(rows, L["Add a test player"], function() C.pageStatus = nil; C:OpenEmbedded("@scenarioadd") end)
        local list = Safe(SP.Scenarios)
        for j = 1, math.min(type(list) == "table" and #list or 0, SP.MAX_SCENARIOS or 20) do
            local sc = list[j]
            if type(sc) == "table" and type(sc.name) == "string" then
                AddRow(rows, Str(sc.name) .. ": " .. Str(Safe(SP.ScenarioText, sc)), function()
                    C.selectedScenario = sc
                    C:OpenEmbedded("@scenario")
                end)
            end
        end
    end
    scenarios(rows)
    Status(rows)
end

Pages["@scenarioadd"] = function(rows)
    AddRow(rows, L["/ag studio scenario add <name>: side, class, race, level <n>, done <quest ids>, path <option>"])
    AddRow(rows, L["Like: Troll mage: horde, troll, mage, level 12, done 123"])
    Back(rows, "@scenarios")
    Status(rows)
end

C.INPUT_PAGES["@scenarioadd"] = { label = L["Add"], submit = function(text)
    local SP = E.StudioPro
    if not (SP and SP.ParseScenario and SP.AddScenario and SP.Scenarios) then return C:PageFail(L["The route can't be checked right now."]) end
    local sc, why = Safe(SP.ParseScenario, text)
    if type(sc) ~= "table" or type(sc.name) ~= "string" then return C:PageFail(why) end
    if #sc.name > 80 or #(sc.done or {}) > C.MAX_SCENARIO_DONE or #(sc.paths or {}) > C.MAX_SCENARIO_PATHS then
        return C:PageFail(L["That value can't be used here."])
    end
    for _, q in ipairs(sc.done or {}) do
        if not Finite(q) or q < 1 or q > C.MAX_ITEM_ID or q % 1 ~= 0 then return C:PageFail(L["That value can't be used here."]) end
    end
    local list = Safe(SP.Scenarios)
    if type(list) ~= "table" then return C:PageFail(nil) end
    -- The studio would replace a same-named one or drop the oldest: refused here.
    for _, x in ipairs(list) do
        if type(x) == "table" and type(x.name) == "string" and x.name:lower() == sc.name:lower() then
            return C:PageFail(L["There's a test player with that name already. Delete it first."])
        end
    end
    if #list >= (SP.MAX_SCENARIOS or 20) then
        return C:PageFail((L["You have %d test players, the most kept. Delete one first."]):format(SP.MAX_SCENARIOS or 20))
    end
    if not Safe(SP.AddScenario, sc) then return C:PageFail(nil) end
    return C:OpenEmbedded("@scenarios")
end }

-- The selected test player while it's still in the list (by table), and its place.
local function Scenario()
    local SP = E.StudioPro
    local list = SP and SP.Scenarios and Safe(SP.Scenarios)
    if type(list) ~= "table" or type(C.selectedScenario) ~= "table" then return nil end
    for i, sc in ipairs(list) do if sc == C.selectedScenario then return sc, i end end
    return nil
end

Pages["@scenario"] = function(rows)
    local SP = E.StudioPro
    local sc = Scenario()
    if not sc then AddRow(rows, L["There's no scenario with that name."]); Back(rows, "@scenarios"); return end
    AddRow(rows, Str(sc.name))
    AddRow(rows, Str(Safe(SP.ScenarioText, sc)))
    AddRow(rows, L["Delete this test player"], function() C:OpenEmbedded("@scenariodelete") end)
    Back(rows, "@scenarios")
end

Pages["@scenariodelete"] = function(rows)
    local SP = E.StudioPro
    local sc = Scenario()
    if not sc then AddRow(rows, L["There's no scenario with that name."]); Back(rows, "@scenarios"); return end
    AddRow(rows, (L["Delete the test player %s?"]):format(Str(sc.name)))
    AddRow(rows, L["Delete"], function()
        -- Only the one shown: by its place, checked to be the same one.
        local now, i = Scenario()
        if now and now == sc and not U.Fighting() then Safe(SP.ScenarioCommand, SP, "delete " .. i) end
        C.selectedScenario = nil
        C:OpenEmbedded("@scenarios")
    end)
    Back(rows, "@scenario")
end

-- The window check: AetherGuide's own named windows and their look. Read only.
C.AUDIT_WORDS = { missing = L["not opened yet"], styled = L["Concept A look"], own = L["its own look"] }
Pages["@windowaudit"] = function(rows)
    if C.SkinOwnDialogs then C:SkinOwnDialogs() end
    for _, r in ipairs(C.WindowAudit and C:WindowAudit() or {}) do
        AddRow(rows, r.name .. ": " .. (C.AUDIT_WORDS[r.state] or r.state))
    end
    AddRow(rows, L["Only AetherGuide's own windows are listed; the game's and other add-ons' windows are never changed."])
    Back(rows, "@settings", L["Tracker layout"])
end
