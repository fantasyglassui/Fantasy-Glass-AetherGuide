-- 8.0 phase 15: the public API other add-ons call (AetherGuide.API), the
-- data, suggestion and home row wrappers, and the product handshake.
-- Run from the repo root: lua5.1 tests/public_api_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Ascension.lua", "DataLayer.lua",
    "RouteCodec.lua", "GuideFormat.lua", "Extensions.lua", "PublicAPI.lua" })
local test, eq, E = H.test, H.eq, H.Engine
local API, X = AetherGuide.API, E.Extensions
AetherGuideDB = AetherGuideDB or {}
AetherGuideCharDB = AetherGuideCharDB or {}
E.Print = function() end

local function guide(id, steps)
    return { id = id, title = "Guide " .. id, category = "Add-ons", faction = "Both", minLevel = 1, maxLevel = 10,
        steps = steps or { { action = "TRAVEL", zoneMapId = 1429, x = 40, y = 50, note = "Walk." },
                           { action = "ACCEPT", questId = 7, zoneMapId = 1429, x = 41, y = 51, note = "Take it." } } }
end

test("versioned, with stable names, and dot or colon calls alike", function()
    eq(API.VERSION, 1, "API version")
    local v = API.GetVersion()
    eq(v.api, 1); eq(v.addon, E.PRODUCT_VERSION)
    eq(API:GetVersion().api, 1, "colon call")
    for _, name in ipairs({ "GetCurrentGuide", "GetCurrentStep", "GetProgress", "GetGuide", "ListGuides", "RegisterGuide",
        "GetOpportunities", "Search", "Inspect", "GetEntity", "GetConfidence", "ConfidenceWords", "ValidateGuide",
        "RegisterExtension", "RegisterDataProvider", "RegisterRecommendationProvider", "RegisterHomeWidget", "OnEvent",
        "GetProduct", "Hello", "GetTheme", "GetLinkedProducts", "IsExtensionOn", "ListExtensions" }) do
        eq(type(API[name]), "function", name)
    end
end)

test("the current guide and step are copies, never AetherGuide's own tables", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 11, note = "First." }), H.at("TURNIN", { questId = 11 }) })
    E:SelectGuide(g.id, 1)
    local cg = API.GetCurrentGuide()
    eq(cg.id, g.id); eq(cg.steps, 2)
    local st = API.GetCurrentStep()
    eq(st.index, 1); eq(st.action, "ACCEPT"); eq(st.questId, 11); eq(st.guideId, g.id)
    st.action = "CHANGED"; cg.title = "changed"
    eq(g.steps[1].action, "ACCEPT", "the step is untouched")
    eq(g.title ~= "changed", true, "the guide is untouched")
    local p = API.GetProgress()
    eq(p.guideId, g.id); eq(p.steps, 2); eq(p.active, true)
    local withSteps = API.GetGuide(g.id, true)
    withSteps.stepList[1].questId = 999
    eq(g.steps[1].questId, 11, "a copy of the steps")
end)

test("bad arguments give nil and a reason instead of an error", function()
    local r, why = API.GetGuide(42)
    eq(r, nil); eq(type(why), "string")
    eq(select(1, API.GetProgress("nope")), nil)
    eq(select(1, API.GetEntity("planet", 1)), nil, "unknown kind")
    eq(select(1, API.Search(nil)), nil)
    eq(select(1, API.ConfidenceWords("x")), nil)
    eq(select(1, API.RegisterDataProvider(nil, "x", {})), false, "no owner")
    eq(select(1, API.RegisterExtension({ name = "bad|name" })), nil, "a name with a bar")
end)

test("data providers: kinds checked, fields cleaned, trust capped at 0.6", function()
    local ok, why = API.RegisterDataProvider("MapNotes", "npcs", { kinds = { "planet" }, get = function() end })
    eq(ok, false); assert(why:find("planet"), why)
    eq(API.RegisterDataProvider("MapNotes", "npcs", { kinds = {}, get = function() end }), false, "empty kinds")
    eq(API.RegisterDataProvider("MapNotes", "npcs", {
        kinds = { "npc" }, trust = 1,
        get = function(kind, id)
            if id == 5 then return { name = "Old |cffff0000Bob|r", map = 1429, x = 300, y = 20, level = "ten", sources = "x", fn = print, note = "hi" } end
        end }), true)
    local r = API.GetEntity("npc", 5)
    eq(r.name, "Old /cffff0000Bob/r", "colour codes made harmless")
    eq(r.map, 1429); eq(r.y, 20)
    eq(r.x, nil, "off the map dropped"); eq(r.level, nil, "level must be a number"); eq(r.fn, nil, "no functions")
    eq(r.note, "hi")
    eq(r.sources.name[1].trust, 0.6, "trust capped")
    eq(r.confidenceLevel, "estimated")
    eq(r.verified, false)
    local c, level = API.GetConfidence("npc", 5)
    eq(level, "estimated"); assert(c <= 0.6)
    r.name = "changed"
    eq(E:Entity("npc", 5).name, "Old /cffff0000Bob/r", "GetEntity gives a copy")
    eq(X:Get("MapNotes").provides.data, 1, "the extension was registered on first use")
end)

test("a turned-off extension's facts are gone at once", function()
    X:SetOn("MapNotes", false)
    eq(API.GetEntity("npc", 5), nil)
    X:SetOn("MapNotes", true)
    eq(API.GetEntity("npc", 5).map, 1429)
end)

test("suggestions are checked, capped and say which add-on they came from", function()
    E.AdventureDirector = { SOURCE_NAMES = {}, Forget = function() end }
    eq(API.RegisterRecommendationProvider("Fishing Buddy", "spots", "nope"), false)
    local seen
    eq(API.RegisterRecommendationProvider("Fishing Buddy", "spots", function(ctx)
        seen = ctx
        local out = { { title = "Fish at the lake", why = "Good catch", minutes = 9999, reward = 1, relevance = 1, verified = true,
                        command = "/run DoEvil()", kind = "Fishing!" },
                      { title = "" }, { why = "no title" }, "junk" }
        for i = 1, 20 do out[#out + 1] = { title = "Spot " .. i, command = "/ag fishing" } end
        return out
    end), true)
    local list = E:Opportunities({ level = 10, goals = { "secret" } })
    local mine = {}
    for _, o in ipairs(list) do if o.addon == "Fishing Buddy" then mine[#mine + 1] = o end end
    eq(#mine, API.MAX_ITEMS, "at most ten")
    local lake
    for _, o in ipairs(mine) do if o.title == "Fish at the lake" then lake = o end end
    eq(lake.minutes, 600); eq(lake.reward, API.MAX_REWARD); eq(lake.relevance, API.MAX_REWARD)
    eq(lake.verified, false, "never counted as checked data")
    eq(lake.command, nil, "only /ag commands")
    eq(lake.kind, "other")
    eq(lake.source, "ext:Fishing Buddy:spots")
    eq(E.AdventureDirector.SOURCE_NAMES[lake.source], "Fishing Buddy (another add-on)")
    eq(seen.goals, nil, "the provider sees a small copy of the context")
    eq(seen.level, 10)
end)

test("a provider that keeps failing is turned off by itself", function()
    E.disabledFeatures["ext:Broken"] = nil
    API.RegisterRecommendationProvider("Broken", "x", function() error("boom") end)
    local reported = E.ReportError
    E.ReportError = function() end
    for _ = 1, E.FEATURE_FAIL_LIMIT do E:Opportunities({}) end
    E.ReportError = reported
    eq(X:State("Broken"), "failed")
    eq(API.IsExtensionOn("Broken"), false)
    X:SetOn("Broken", true)
    eq(X:State("Broken"), "on", "turning it on clears the failure")
end)

test("home widgets: order 83-99, items cleaned, click only /ag or its own function", function()
    local added
    E.Dashboard = { AddHomeSection = function(_, def) added = def end }
    eq(API.RegisterHomeWidget("Gold Tracker", { title = "Gold" }), false, "needs items")
    eq(API.RegisterHomeWidget("Gold Tracker", { items = function() return {} end }), false, "needs a title")
    local clicked = 0
    eq(API.RegisterHomeWidget("Gold Tracker", { id = "today", title = "Gold today", order = 5, items = function()
        local out = { "12g", { text = "Click", tip = { "one", "two" }, onClick = function() clicked = clicked + 1 end },
            { text = "Bad icon", icon = "C:\\evil.tga", command = "/script x()" }, 42, {} }
        for i = 1, 10 do out[#out + 1] = "more " .. i end
        return out
    end }), true)
    eq(added.id, "ext:Gold Tracker:today"); eq(added.order, 83, "kept in 83-99"); eq(added.head, "Gold today")
    local items = added.items()
    eq(#items, API.WIDGET_ITEMS)
    eq(items[1].text, "12g"); eq(items[1].click, nil)
    items[2].click(); eq(clicked, 1)
    local title, lines = items[2].tip()
    eq(title, "Click"); eq(lines[2], "two")
    eq(items[3].icon, "Interface\\Icons\\INV_Misc_Gear_01", "only game textures")
    eq(items[3].click, nil, "not an /ag command")
    eq(items[4].text, "42")
    X:SetOn("Gold Tracker", false)
    eq(#added.items(), 0, "a turned-off widget shows nothing")
    X:SetOn("Gold Tracker", true)
    API.RegisterHomeWidget("Gold Tracker", { title = "x", order = 300, items = function() return {} end })
    eq(added.order, 99)
end)

test("guides from other add-ons are checked, copied, and follow the extension", function()
    local ok, report = API.RegisterGuide("Route Pack", { id = "bad", title = "Bad", steps = { { action = "DANCE" } } })
    eq(ok, false); eq(report.ok, false)
    local g = guide("ext_route_1")
    ok, report = API.RegisterGuide("Route Pack", g)
    eq(ok, true); eq(report.errors, 0)
    local mine = E:GetGuide("ext_route_1")
    eq(mine.extension, "Route Pack")
    eq(mine ~= g, true, "a copy")
    X:SetOn("Route Pack", false)
    eq(E:GetGuide("ext_route_1"), nil, "gone while off")
    X:SetOn("Route Pack", true)
    eq(E:GetGuide("ext_route_1").id, "ext_route_1", "back when on")
    eq(select(1, API.RegisterGuide("Someone Else", guide("ext_route_1"))), false, "an id that's taken")
end)

test("events reach handlers with copies, and only while the extension is on", function()
    local got
    eq(API.OnEvent("Watcher", "NOPE", function() end), false)
    eq(API.OnEvent("Watcher", "STEP_CHANGED", function(info) got = info end), true)
    local g = H.newGuide({ H.at("ACCEPT", { questId = 21 }), H.at("TURNIN", { questId = 21 }) })
    E:SelectGuide(g.id, 2)
    E:FireEvent("STEP_CHANGED", g, g.steps[2], 2)
    eq(got.index, 2); eq(got.questId, 21)
    got = nil
    X:SetOn("Watcher", false)
    E:FireEvent("STEP_CHANGED", g, g.steps[1], 1)
    eq(got, nil)
end)

test("the extension handle fills in its name", function()
    local h = API.RegisterExtension({ name = "Helper", version = "1.0", adds = { "data", "nonsense" } })
    eq(h.name, "Helper"); eq(h:IsOn(), true)
    eq(h:AddData("d", { kinds = { quest = true }, get = function() return { name = "Q" } end }), true)
    eq(API.GetEntity("quest", 77).name, "Q")
    local flips = {}
    h:OnToggle(function(on) flips[#flips + 1] = on end)
    X:SetOn("Helper", false); X:SetOn("Helper", true)
    eq(flips[1], false); eq(flips[2], true)
    eq(#X:Get("Helper").adds, 1, "unknown adds left out")
end)

test("knowledge search and opportunities come back as plain copies", function()
    E:RegisterKnowledgeProvider("apitest", { search = function() return { { id = { 1 }, title = "Thing", run = function() end } } end,
        inspect = function() return { "line" } end })
    local r = API.Search("thing")
    local hit
    for _, x in ipairs(r) do if x.kind == "apitest" then hit = x end end
    eq(hit.title, "Thing"); eq(hit.run, nil, "no functions handed out")
    eq(API.Inspect("apitest", 1)[1], "line")
    E.AdventureDirector = nil
    local list = API.GetOpportunities(3)
    assert(#list <= 3)
end)

test("handshake: products greet each other, Fantasy Glass UI found from its public table", function()
    local p = API.GetProduct()
    eq(p.name, "AetherGuide"); eq(p.api, 1); eq(p.capabilities.homeWidgets, true)
    eq(type(p.theme.border), "table")
    eq(select(1, API.Hello("x")), nil)
    local back = API.Hello({ name = "OtherProduct", version = "2.0", capabilities = { "maps", bad = false, ["x|y"] = true } })
    eq(back.name, "AetherGuide")
    local said
    local fg = { version = 1, addonVersion = "3.2.0", GetColor = function() end, RegisterInfoPiece = function() end,
        Hello = function(info) said = info; return { capabilities = { "chat" } } end }
    local linked = X:GreetFantasyGlass(fg)
    eq(linked.version, "3.2.0"); eq(linked.capabilities.theme, true); eq(linked.capabilities.infoBar, true)
    eq(linked.capabilities.chat, true, "what it said back")
    eq(linked.capabilities.toasts, nil)
    eq(said.name, "AetherGuide")
    local names = {}
    for _, q in ipairs(API.GetLinkedProducts()) do names[#names + 1] = q.name end
    eq(table.concat(names, ","), "FantasyGlassUI,OtherProduct")
    eq(X:GreetFantasyGlass(nil), nil, "without Fantasy Glass UI nothing happens")
    fg.Hello = function() error("broken") end
    eq(X:GreetFantasyGlass(fg).name, "FantasyGlassUI", "a broken Hello doesn't stop it")
end)

H.done()
