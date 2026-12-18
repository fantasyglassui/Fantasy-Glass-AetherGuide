-- Group sync for duo and group routes (DuoSync.lua): the message, its
-- limits, the combat hold, the lines ("2 steps behind", "same step",
-- "ahead by 1"), other guides, other versions and the opt-out.
-- Run from the repo root: lua5.1 tests/duo_sync_test.lua
local now = 1000
function GetTime() return now end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
local grouped = true
function IsInGroup(cat) if cat == 2 then return false end return grouped end
local party = { "Anna", "Tengenn" }
function GetNumSubgroupMembers() return grouped and #party or 0 end
function UnitExists() return true end
function UnitName(unit)
    if unit == "player" then return "Me" end
    local i = tonumber((unit or ""):match("^party(%d)$"))
    return i and party[i] or nil
end
function Ambiguate(name) return (name:gsub("%-Realm$", "")) end
local fighting = false
function InCombatLockdown() return fighting end
function UnitAffectingCombat() return fighting end
local sent = {}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel, target)
        sent[#sent + 1] = { prefix = prefix, text = text, channel = channel, target = target }
    end,
}
local realPrint = print

local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "Comms.lua", "Party.lua", "DuoSync.lua" })
local test, eq, fire, Engine = H.test, H.eq, H.fire, H.Engine
local Comms, DS = Engine.Comms, Engine.DuoSync
realPrint("AetherGuide group sync")
local out = {}
Engine.Out = function(text) out[#out + 1] = tostring(text) end

local duo = H.newGuide({
    H.at("ACCEPT", { questId = 10 }),
    H.at("TRAVEL", {}),
    H.at("COMPLETE", { questId = 10 }),
    H.at("COMPLETE", { questId = 11 }),
    H.at("TURNIN", { questId = 10 }),
    H.at("TURNIN", { questId = 11 }),
})
duo.category = "Hardcore duo route (12-60)"
local solo = H.newGuide({ H.at("ACCEPT", { questId = 20 }), H.at("TURNIN", { questId = 20 }) })

local function dy()
    local list = {}
    for _, m in ipairs(sent) do if m.text:match("^DY:") then list[#list + 1] = m end end
    return list
end
local function reset()
    fighting = false
    grouped = true
    Engine:SetSetting("duoSyncShare", "auto")
    sent, out = {}, {}
    Comms:Reset()
    DS:Clear()
    now = now + 100
end
local function from(sender, body, channel)
    fire("CHAT_MSG_ADDON", "AetherGuide", "DY:" .. body, channel or "PARTY", sender .. "-Realm")
end
local function status(guideId, idx, count, objs, extra)
    return table.concat({ "1", extra or "s", guideId, tostring(idx), tostring(count), "", "0", objs or "", "" }, "^")
end
local function rowsText()
    local rows, hint = DS:Rows()
    local t = {}
    for _, r in ipairs(rows) do t[#t + 1] = r.text end
    return table.concat(t, " | "), hint, rows
end

Engine:SelectGuide(duo.id, 3)

test("encode and decode agree; bad messages are refused", function()
    local body = DS.Encode({ flag = "s", guideId = duo.id, idx = 3, count = 6, family = "group", questId = 10,
        objectives = { { 2, 8 }, { 1, 1 } }, title = "Duo|cffff0000 route^x" })
    local s = assert(DS.Decode(body))
    eq(s.guideId, duo.id, "guide"); eq(s.idx, 3, "step"); eq(s.count, 6, "count"); eq(s.family, "group", "family")
    eq(s.questId, 10, "quest"); eq(#s.objectives, 2, "objectives"); eq(s.objectives[1][1], 2, "have"); eq(s.objectives[1][2], 8, "need")
    assert(not s.title:find("|", 1, true) and not s.title:find("^", 1, true), s.title)
    local bad = {
        "", "1", "1^s", "1^x^g^1^2^^0^^", "1^s^g^3^2^^0^^", "1^s^g^-1^2^^0^^", "1^s^g^1e3^9999^^0^^",
        "1^s^g^nan^2^^0^^", "1^s^g^1^2^^0^^t^extra", "1^s^g h^1^2^^0^^", "1^s^g^1^2^Group^0^^",
        "1^s^g^1^2^^1.5^^", "1^s^g^1^2^^-4^^", "1^s^g^1^2^^0^1/2,x^", "1^s^g^1^2^^0^1/2/3^",
        "1^s^g^1^2^^0^1/1,1/1,1/1,1/1,1/1,1/1,1/1,1/1,1/1^", "1^s^g^1^2^^0^^a|Hlink", "1^s^^1^2^^0^^",
        "1^s^g^0^2^^0^^", ("1^s^g^1^2^^0^^" .. ("x"):rep(300)), "x^s^g^1^2^^0^^",
    }
    for _, b in ipairs(bad) do
        local r, why = DS.Decode(b)
        eq(r, nil, "refused: " .. b:sub(1, 40))
        eq(why, "bad", "why: " .. b:sub(1, 40))
    end
    eq(DS.Decode(nil), nil, "nil")
    eq(select(2, DS.Decode("2^s^g^1^2^^0^^")), "version", "newer version")
    -- No guide: step 0 of 0 is fine.
    assert(DS.Decode("1^s^^0^0^^0^^"), "no guide")
end)

test("sends to the party at most once a gap, and not again unchanged", function()
    reset()
    eq(DS:Sharing(), true, "duo route: on by itself")
    DS:Schedule("s")
    eq(#dy(), 1, "first send")
    eq(dy()[1].channel, "PARTY", "party only")
    assert(dy()[1].text:find("^DY:1%^s%^" .. duo.id .. "%^3%^6%^"), dy()[1].text)
    Engine:SelectGuide(duo.id, 4)
    DS:Schedule("s")
    eq(#dy(), 1, "inside the gap: waits")
    now = now + DS.GAP + 1
    DS:Flush()
    eq(#dy(), 2, "after the gap: the newest step")
    assert(dy()[2].text:find("%^4%^6%^"), dy()[2].text)
    now = now + DS.GAP + 1
    DS:Schedule("s")
    eq(#dy(), 2, "unchanged: not sent again")
    Engine:SelectGuide(duo.id, 3)
end)

test("in combat nothing is queued; it goes once the fight ends", function()
    reset()
    fighting = true
    DS:Schedule("s")
    eq(#dy(), 0, "held in combat")
    eq(Comms:QueueLength(), 0, "not even queued")
    eq(DS.held, true, "waiting")
    fighting = false
    fire("PLAYER_REGEN_ENABLED")
    eq(#dy(), 1, "sent after the fight")
end)

test("ahead, behind and same step", function()
    reset()
    from("Anna", status(duo.id, 1, 6))
    from("Tengenn", status(duo.id, 3, 6))
    eq((rowsText()), "Anna: 2 steps behind | Tengenn: same step", "lines")
    from("Anna", status(duo.id, 2, 6))
    from("Tengenn", status(duo.id, 4, 6))
    eq((rowsText()), "Anna: 1 step behind | Tengenn: ahead by 1", "lines")
    local _, _, rows = rowsText()
    eq(rows[2].canGo, true, "can go to their step")
    assert(rows[2].tip and rows[2].tip:find("Objective", 1, true) == nil, rows[2].tip)
    assert(rows[2].tip:find("^Their step:"), rows[2].tip)
    eq(select(2, Engine:GetActiveStep()), 3, "hearing never moves your step")
end)

test("a partner on another guide is named with it", function()
    reset()
    from("Anna", status(solo.id, 1, 2))
    from("Tengenn", table.concat({ "1", "s", "some_guide_we_lack", "5", "90", "group", "0", "", "Their Route" }, "^"))
    eq((rowsText()), "Anna: on " .. solo.title .. " | Tengenn: on Their Route", "lines")
    local _, _, rows = rowsText()
    eq(rows[1].canGo, true, "a guide we have")
    eq(rows[2].canGo, false, "a guide we don't have")
    from("Anna", status("", 0, 0))
    eq((rowsText()):match("^[^|]+"), "Anna: no guide picked ", "no guide")
end)

test("another version is ignored politely", function()
    reset()
    from("Anna", "2^s^whatever^future")
    eq((rowsText()), "Anna: another AetherGuide version", "line")
    local _, _, rows = rowsText()
    eq(rows[1].canGo, false, "nothing to go to")
    eq(rows[1].tip, nil, "no tooltip")
end)

test("only the party, only members", function()
    reset()
    from("Stranger", status(duo.id, 1, 6))
    from("Anna", status(duo.id, 1, 6), "GUILD")
    from("Anna", status(duo.id, 1, 6), "WHISPER")
    from("Anna", status(duo.id, 1, 6), "RAID")
    eq(next(DS.partners), nil, "nothing kept")
    grouped = false
    DS:Schedule("s", true)
    eq(#dy(), 0, "not grouped: nothing sent")
end)

test("wait for a partner behind on a kill step", function()
    reset()
    H.onQuest[10] = true
    H.objectives[10] = { { text = "Kobold slain: 8/8", type = "monster", numFulfilled = 8, numRequired = 8, finished = true } }
    from("Tengenn", status(duo.id, 3, 6, "5/8"))
    local _, hint = rowsText()
    eq(hint, "Wait for Tengenn", "same step, they're not done")
    local _, _, rows = rowsText()
    assert(rows[1].tip:find("Kobold slain: 5 / 8", 1, true), rows[1].tip)
    from("Tengenn", status(duo.id, 3, 6, "8/8"))
    eq(select(2, rowsText()), nil, "both done")
    from("Tengenn", status(duo.id, 2, 6))
    from("Anna", status(duo.id, 1, 6))
    eq(select(2, rowsText()), "Wait for Anna and Tengenn", "both behind")
    Engine:SelectGuide(duo.id, 2)
    eq(select(2, rowsText()), nil, "not a kill step")
    Engine:SelectGuide(duo.id, 3)
    H.objectives[10] = nil
end)

test("go to their step only on a click and out of combat", function()
    reset()
    from("Tengenn", status(duo.id, 5, 6))
    fighting = true
    eq(DS:GoTo("Tengenn"), false, "not in a fight")
    eq(select(2, Engine:GetActiveStep()), 3, "stayed")
    fighting = false
    eq(DS:GoTo("Tengenn"), true, "went")
    eq(select(2, Engine:GetActiveStep()), 5, "on their step")
    eq((rowsText()), "Tengenn: same step", "now together")
    Engine:SelectGuide(duo.id, 3)
end)

test("opt-out: Never sends nothing and shows nothing", function()
    reset()
    Engine:SetSetting("duoSyncShare", "off")
    sent = {}
    DS:Schedule("h", true)
    fire("GROUP_ROSTER_UPDATE")
    eq(#dy(), 0, "nothing sent")
    from("Anna", status(duo.id, 1, 6))
    eq((rowsText()), "", "no lines")
    -- On a solo route, auto shares nothing but still shows who shares.
    Engine:SetSetting("duoSyncShare", "auto")
    Engine:SelectGuide(solo.id, 1)
    sent = {}
    eq(DS:Sharing(), false, "solo route: off by itself")
    DS:Schedule("h", true)
    eq(#dy(), 0, "nothing sent on a solo route")
    from("Anna", status(duo.id, 1, 6))
    eq((rowsText()), "Anna: on " .. duo.title, "their line still shows")
    now = now + DS.GAP + 1
    Engine:SetSetting("duoSyncShare", "on")
    eq(#dy(), 1, "Always: sent")
    Engine:SelectGuide(duo.id, 3)
end)

test("a request for steps is answered once, and names go with the group", function()
    reset()
    from("Anna", status(duo.id, 1, 6, "", "h"))
    eq(#dy(), 1, "answered")
    assert(dy()[1].text:find("^DY:1%^s%^"), "an answer, not another request")
    from("Anna", status(duo.id, 1, 6, "", "h"))
    eq(#dy(), 1, "not twice at once")
    party = { "Tengenn" }
    fire("GROUP_ROSTER_UPDATE")
    eq(DS.partners.Anna, nil, "forgotten when she left")
    grouped = false
    fire("GROUP_ROSTER_UPDATE")
    eq(next(DS.partners), nil, "all forgotten out of the group")
    for k, v in pairs(AetherGuideDB or {}) do
        assert(not (type(v) == "table" and v.Anna), "saved under " .. tostring(k))
    end
    party = { "Anna", "Tengenn" }
end)

test("chapters of one campaign: ahead or behind by chapters, with their chapter and step (10-107)", function()
    reset()
    -- three chapters linked by nextGuideId: c1 -> c2 -> c3
    local c1 = H.newGuide({ H.at("ACCEPT", { questId = 30 }), H.at("TURNIN", { questId = 30 }) })
    local c2 = H.newGuide({ H.at("ACCEPT", { questId = 31 }), H.at("TURNIN", { questId = 31 }) })
    local c3 = H.newGuide({ H.at("ACCEPT", { questId = 32 }), H.at("TURNIN", { questId = 32 }) })
    Engine:GetGuide(c1.id).nextGuideId = c2.id
    Engine:GetGuide(c2.id).nextGuideId = c3.id
    Engine:GetGuide(c2.id).shortTitle = "Duskwood campaign"
    Engine:GetGuide(c3.id).shortTitle = "Stranglethorn campaign"
    eq(DS.ChapterDistance(c1.id, c3.id), 2, "two chapters on")
    eq(DS.ChapterDistance(c3.id, c1.id), -2, "two chapters back")
    eq(DS.ChapterDistance(c1.id, solo.id), nil, "not in the campaign")
    Engine:SelectGuide(c1.id, 1)
    from("Anna", status(c2.id, 12, 40))
    eq((rowsText()), "Anna: 1 chapter ahead (Duskwood campaign, step 12)", "one ahead")
    from("Anna", status(c3.id, 3, 40))
    eq((rowsText()), "Anna: 2 chapters ahead (Stranglethorn campaign, step 3)", "two ahead")
    Engine:SelectGuide(c3.id, 1)
    from("Anna", status(c2.id, 12, 40))
    eq((rowsText()), "Anna: 1 chapter behind (Duskwood campaign, step 12)", "one behind")
    -- No links loaded: the catalog's family, same faction, in level order.
    local catalog = Engine.CampaignCatalog
    Engine.CampaignCatalog = {
        families = { campaign = { "x_duskwood", "x_finish", "x_westfall", "y_horde" } },
        byId = { x_duskwood = "campaign", x_finish = "campaign", x_westfall = "campaign", y_horde = "campaign" },
        guides = {
            x_duskwood = { faction = "Alliance", minLevel = 20, maxLevel = 30, shortTitle = "Ashenvale campaign" },
            x_finish = { faction = "Alliance", minLevel = 55, maxLevel = 60 },
            x_westfall = { faction = "Alliance", minLevel = 12, maxLevel = 20 },
            y_horde = { faction = "Horde", minLevel = 12, maxLevel = 20 },
        },
    }
    eq(DS.ChapterDistance("x_westfall", "x_finish"), 2, "level order")
    eq(DS.ChapterDistance("x_finish", "x_duskwood"), -1)
    eq(DS.ChapterDistance("x_westfall", "y_horde"), nil, "another faction")
    eq(DS.Relation({ guideId = "x_duskwood", idx = 7, count = 90, title = "" }, { id = "x_westfall" }, 4),
        "1 chapter ahead (Ashenvale campaign, step 7)", "from the catalog")
    Engine.CampaignCatalog = catalog
    Engine:SelectGuide(duo.id, 3)
end)

H.done()
