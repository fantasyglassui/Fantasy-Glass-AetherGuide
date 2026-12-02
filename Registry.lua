-- AetherGuide/Registry.lua
local ADDON_NAME, NS = ...

AetherGuide = AetherGuide or {}
AetherGuide.API_VERSION = 1
-- Engine version as a number (1.16.2 = 11602), so route packs can check it.
AetherGuide.ENGINE_VERSION = 11602
AetherGuide.DISCORD = "https://discord.gg/qeSMwQWyPR"

---------------------------------------------------------------------------
-- Errors: each place that fails is reported to WoW's error handler once, with
-- a one-time chat line, and the rest of AetherGuide keeps running. The last few
-- go into /ag bug.
---------------------------------------------------------------------------
AetherGuide.errorLog = {}
local reportedOnce = {}
local toldPlayer = false

function AetherGuide:ReportError(where, err)
    local msg = tostring(err)
    local log = self.errorLog
    local last = log[#log]
    if last and last.where == where and last.msg == msg then
        last.count = last.count + 1
    else
        log[#log + 1] = { where = where, msg = msg, count = 1, time = time and time() or 0 }
        if #log > 5 then table.remove(log, 1) end
    end
    if reportedOnce[where] then return end
    reportedOnce[where] = true
    if geterrorhandler then geterrorhandler()(("AetherGuide (%s): %s"):format(where, msg)) end
    if not toldPlayer and print then
        toldPlayer = true
        print("|cff66d9ffAetherGuide|r hit a problem but is still running. Type |cffffd966/ag bug|r to copy a report to send us (on Discord: /ag discord).")
    end
end

-- Wrap a function so an error in it is reported (once) instead of repeating.
function AetherGuide:Guard(where, fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then AetherGuide:ReportError(where, err) end
        return ok
    end
end

local registeredGuides = {}
local listeners = {}

function AetherGuide:RegisterCallback(event, fn)
    listeners[event] = listeners[event] or {}
    table.insert(listeners[event], fn)
end

function AetherGuide:FireEvent(event, ...)
    if not listeners[event] then return end
    -- One listener failing must not stop the others (the tracker's own
    -- ENGINE_READY setup used to be skipped when an earlier listener errored).
    for _, fn in ipairs(listeners[event]) do
        local ok, err = pcall(fn, ...)
        if not ok then
            self:ReportError(event, err)
        end
    end
end

function AetherGuide:RegisterGuide(guideData)
    assert(type(guideData) == "table", "RegisterGuide expects a table")
    assert(type(guideData.id) == "string" and guideData.id ~= "", "Guide missing valid 'id'")
    assert(type(guideData.title) == "string", "Guide missing 'title'")
    assert(type(guideData.steps) == "table" and #guideData.steps > 0, "Guide has no steps")

    if registeredGuides[guideData.id] then
        geterrorhandler()(("AetherGuide: Duplicate guide ID '%s' ignored."):format(guideData.id))
        return false
    end

    guideData.faction = guideData.faction or "Both"
    guideData.category = guideData.category or "General"
    registeredGuides[guideData.id] = guideData

    self:FireEvent("GUIDE_REGISTERED", guideData)
    return true
end

function AetherGuide:UnregisterGuide(id)
    if registeredGuides[id] then
        registeredGuides[id] = nil
        self:FireEvent("GUIDE_UNREGISTERED", id)
        return true
    end
    return false
end

function AetherGuide:GetGuide(id)
    return registeredGuides[id]
end

function AetherGuide:GetAllGuides()
    return registeredGuides
end
