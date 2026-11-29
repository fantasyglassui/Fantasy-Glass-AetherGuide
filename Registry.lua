-- AetherGuide/Registry.lua
local ADDON_NAME, NS = ...

AetherGuide = AetherGuide or {}
AetherGuide.API_VERSION = 1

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
            geterrorhandler()(("AetherGuide (%s): %s"):format(event, tostring(err)))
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
