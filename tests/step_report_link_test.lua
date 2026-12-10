-- The step reports' GitHub link (StepReport.lua): a new-issue URL with the
-- reports filled in, percent-encoded, cut to a safe length, newest kept.
-- Run from the repo root: lua5.1 tests/step_report_link_test.lua
local H = dofile("tests/harness.lua")({ "Icons.lua", "StepReport.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SR = Engine.StepReport
print("Step report link tests")
GetZoneText = function() return "Elwynn Forest" end
GetSubZoneText = function() return "Goldshire" end

local function Decode(s)
    return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end
local function Param(url, name)
    return url:match("[?&]" .. name .. "=([^&]*)")
end

local g = H.newGuide({ H.at("ACCEPT", { questId = 783, note = "Accept A Threat Within", stepId = "elw-783" }) })
Engine:SelectGuide(g.id)

test("percent-encoding keeps only unreserved characters", function()
    eq(SR.Encode("a b&c=d/e?f#g+h"), "a%20b%26c%3Dd%2Fe%3Ff%23g%2Bh", "reserved")
    eq(SR.Encode("Ab9-_.~"), "Ab9-_.~", "unreserved kept")
    eq(SR.Encode("é\n|"), "%C3%A9%0A%7C", "utf-8 bytes, newline, pipe")
    eq(Decode(SR.Encode("it's [place] | q783\n```")), "it's [place] | q783\n```", "round trip")
end)

test("a few reports: all in the link, title and body filled in", function()
    AetherGuideDB.reports = nil
    SR:Save("place", "by the barn & the well")
    SR:Save("text")
    local url, n, total = SR:IssueURL()
    eq(n, 2, "both in"); eq(total, 2, "of two")
    eq(url:sub(1, #SR.ISSUE_URL + 7), SR.ISSUE_URL .. "?title=", "the public repo's new issue page")
    eq(url:find("[^%w%-%._~%%%?&=/:]"), nil, "nothing unencoded: " .. url)
    eq(Decode(Param(url, "title")), ("Step reports (2), v%s"):format(tostring(Engine.PRODUCT_VERSION)), "title")
    local body = Decode(Param(url, "body"))
    eq(body:find(SR.Line(SR.List()[1], 1), 1, true) ~= nil, true, "first report")
    eq(body:find(SR.Line(SR.List()[2], 2), 1, true) ~= nil, true, "second report")
    eq(body:find("2 of 2 saved reports", 1, true) ~= nil, true, "how many")
    eq(body:find("note: by the barn & the well", 1, true) ~= nil, true, "the & survives")
end)

test("many reports: cut to the length cap, newest kept, count says so", function()
    AetherGuideDB.reports = nil
    for i = 1, 120 do SR:Save("other", "report number " .. i .. " with a fairly long note to fill the link up") end
    local url, n, total = SR:IssueURL()
    eq(total, 120, "all saved")
    assert(#url <= SR.MAX_URL, "within the cap: " .. #url)
    assert(n > 0 and n < total, "some, not all: " .. n)
    local body = Decode(Param(url, "body"))
    eq(body:find("report number 120 ", 1, true) ~= nil, true, "newest in")
    eq(body:find("report number 1 ", 1, true), nil, "oldest left out")
    eq(body:find(("%d of 120 saved reports"):format(n), 1, true) ~= nil, true, "says how many")
    eq(Decode(Param(url, "title")):find(("(%d)"):format(n), 1, true) ~= nil, true, "title counts the ones in it")
    -- One more report wouldn't have fit.
    local lines = {}
    for i = total - n, total do lines[#lines + 1] = SR.Line(SR.List()[i], i) end
    local longer = SR.ISSUE_URL .. "?title=" .. SR.Encode(("Step reports (%d), v%s"):format(n + 1, tostring(Engine.PRODUCT_VERSION)))
        .. "&body=" .. SR.Encode(SR.IssueBody(lines, total))
    assert(#longer > SR.MAX_URL, "as many as fit")
end)

test("/ag report show: the link line first, then the reports", function()
    local shown
    Engine.OpenCopyText = function(title, text) shown = text end
    Engine.slashCommands.report.fn("show")
    local first, second = shown:match("^([^\n]*)\n([^\n]*)\n")
    eq(first:find("Copy this link into your browser to send these reports", 1, true) ~= nil, true, first)
    local url, n, total = SR:IssueURL()
    eq(first:find(("(%d of %d in the link)"):format(n, total), 1, true) ~= nil, true, "the count")
    eq(second, url, "the link on its own line")
    eq(shown:find(SR:CopyText(), 1, true) ~= nil, true, "the reports after it")
    AetherGuideDB.reports = nil
    Engine.slashCommands.report.fn("show")
    eq(shown, SR:CopyText(), "no reports, no link")
end)

test("the issue template matches the link's body, and isn't packaged", function()
    local tpl = assert(io.open(".github/ISSUE_TEMPLATE/step_report.md")):read("*a")
    eq(tpl:find("**Step reports from AetherGuide**", 1, true) ~= nil, true, "same heading")
    eq(tpl:find("**Anything else?**", 1, true) ~= nil, true, "same closing")
    local meta = assert(io.open(".pkgmeta")):read("*a")
    eq(meta:find("%- %.github") ~= nil, true, ".pkgmeta ignores .github")
end)

H.done()
