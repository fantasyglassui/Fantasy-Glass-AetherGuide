-- Player-reported gameplay checks for authored guide steps.
local E = AetherGuide
local L = E.L
local V = {}
E.RouteValidation = V

local function ClientBuild()
    if not GetBuildInfo then return end
    local ok, version, build = pcall(GetBuildInfo)
    if ok and type(version) == "string" and version ~= "" and type(build) == "string" and build ~= "" then
        return version .. "/" .. build
    end
end

local function GuideReports(guideId, create)
    local db = AetherGuideCharDB
    if type(db)~="table" or type(guideId)~="string" then return end
    if type(db.routeVerification) ~= "table" then
        if not create then return end
        db.routeVerification = {}
    end
    if type(db.routeVerification[guideId]) ~= "table" then
        if not create then return end
        db.routeVerification[guideId] = {}
    end
    return db.routeVerification[guideId]
end

function V:Record(status, note)
    local step, index, guide = E:GetActiveStep()
    if not step or not guide or step ~= guide.steps[index] then
        return false, L["Pick a step in a guide first."]
    end
    local build = ClientBuild()
    local ok, fingerprint = pcall(E.StepContentFingerprint, E, step)
    if not build or not ok or not AetherGuideCharDB then
        return false, L["Couldn't tell which game version or step this is."]
    end
    if status ~= "pass" and status ~= "fail" then return false end
    local reports = GuideReports(guide.id, true)
    reports[index] = {
        build = build,
        fingerprint = fingerprint,
        status = status,
        note = type(note) == "string" and note:gsub("[%c|]", " "):sub(1, 240) or "",
    }
    return true
end

function V:Summary(guide)
    local counts = { pass = 0, fail = 0, stale = 0, unchecked = 0 }
    local reports = GuideReports(guide.id)
    local build = ClientBuild()
    for index, step in ipairs(guide.steps) do
        local report = reports and reports[index]
        local status = "unchecked"
        if type(report) == "table" then
            local ok, fingerprint = pcall(E.StepContentFingerprint, E, step)
            status = "stale"
            if build and ok and report.build == build and report.fingerprint == fingerprint
                and (report.status == "pass" or report.status == "fail") then
                status = report.status
            end
        end
        counts[status] = counts[status] + 1
    end
    return counts
end

E:RegisterSlash("routeverify", function(args)
    local command, note = (args or ""):match("^%s*(%S+)%s*(.-)%s*$")
    if command then
        command = command:lower()
        if command ~= "pass" and command ~= "fail" then
            AetherGuide.Out("/ag routeverify | /ag routeverify pass | /ag routeverify fail <note>")
            return
        end
        local ok, message = V:Record(command, note)
        if ok then
            AetherGuide.Out(L["Step check saved."])
        elseif message then
            AetherGuide.Out(message)
        end
        return
    end
    local step, index, guide = E:GetActiveStep()
    if not guide then AetherGuide.Out(L["Pick a step in a guide first."]) return end
    local counts = V:Summary(guide)
    AetherGuide.Out(("%s · %s"):format(guide.title or guide.id,
        L["%d work, %d don't, %d out of date, %d not checked"]:format(
            counts.pass, counts.fail, counts.stale, counts.unchecked)))
    local reports = GuideReports(guide.id)
    local report = reports and reports[index]
    if step == guide.steps[index] and step and type(report) == "table" and type(report.note) == "string" and report.note ~= "" then
        local ok, fingerprint = pcall(E.StepContentFingerprint, E, step)
        local build = ClientBuild()
        if ok and build and report.build == build and report.fingerprint == fingerprint then
            AetherGuide.Out((report.note:gsub("[%c|]", " ")))
        end
    end
end, "mark the step you're on as working or not (pass, or fail with a note)")
