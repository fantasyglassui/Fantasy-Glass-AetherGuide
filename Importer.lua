-- AetherGuide/Importer.lua
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local function SanitizeField(val, replaceChar)
    local s = tostring(val or "")
    s = s:gsub("[\r\n]+", " ")
    s = s:gsub("[~|;]", replaceChar or "/")
    return s
end

function Engine:ExportGuideToString(guide)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" or #guide.steps == 0 then
        return nil, L["No valid guide steps to export."]
    end

    local header = table.concat({
        SanitizeField(guide.id, "_"),
        SanitizeField(guide.title, "/"),
        SanitizeField(guide.category or "General", "/"),
        SanitizeField(guide.faction or "Both", "/"),
        tostring(guide.minLevel or 1),
        tostring(guide.maxLevel or 60),
        SanitizeField(guide.nextGuideId or "", "_"),
    }, "~")

    local parts = { "AG1:" .. header }
    for _, step in ipairs(guide.steps) do
        local note = SanitizeField(step.note or "", ",")
        local line = table.concat({
            SanitizeField(step.action or "ACCEPT", "_"),
            tostring(step.questId or 0),
            tostring(step.zoneMapId or 0),
            tostring(step.x or 0),
            tostring(step.y or 0),
            note,
        }, ",")
        table.insert(parts, line)
    end

    return table.concat(parts, ";")
end

local function EscapeLuaString(str)
    local s = tostring(str or "")
    s = s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\r", ""):gsub("\n", " ")
    return s
end

function Engine:ExportGuideToLua(guide)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" or #guide.steps == 0 then
        return nil, L["No valid guide steps to export."]
    end

    local lines = {
        "AetherGuide:RegisterGuide({",
        ('    id = "%s",'):format(EscapeLuaString(guide.id)),
        ('    title = "%s",'):format(EscapeLuaString(guide.title)),
        ('    category = "%s",'):format(EscapeLuaString(guide.category or "General")),
        ('    faction = "%s",'):format(EscapeLuaString(guide.faction or "Both")),
        ("    minLevel = %d,"):format(tonumber(guide.minLevel) or 1),
        ("    maxLevel = %d,"):format(tonumber(guide.maxLevel) or 60),
    }

    if guide.nextGuideId and guide.nextGuideId ~= "" then
        table.insert(lines, ('    nextGuideId = "%s",'):format(EscapeLuaString(guide.nextGuideId)))
    end

    table.insert(lines, "    steps = {")
    for _, step in ipairs(guide.steps) do
        table.insert(lines, "        {")
        table.insert(lines, ('            action = "%s",'):format(EscapeLuaString(step.action or "ACCEPT")))
        table.insert(lines, ("            questId = %d,"):format(tonumber(step.questId) or 0))
        table.insert(lines, ("            zoneMapId = %d,"):format(tonumber(step.zoneMapId) or 0))
        table.insert(lines, ("            x = %.1f,"):format(tonumber(step.x) or 0))
        table.insert(lines, ("            y = %.1f,"):format(tonumber(step.y) or 0))
        if step.note and step.note ~= "" then
            table.insert(lines, ('            note = "%s",'):format(EscapeLuaString(step.note)))
        end
        -- Optional fields from newer step types and filters.
        for _, key in ipairs({ "level", "itemId", "count", "radius", "reward" }) do
            if tonumber(step[key]) then
                table.insert(lines, ("            %s = %d,"):format(key, tonumber(step[key])))
            end
        end
        for _, key in ipairs({ "hearth", "title", "objective" }) do
            if type(step[key]) == "string" and step[key] ~= "" then
                table.insert(lines, ('            %s = "%s",'):format(key, EscapeLuaString(step[key])))
            end
        end
        for _, key in ipairs({ "class", "race", "faction" }) do
            local v = step[key]
            if type(v) == "string" then
                table.insert(lines, ('            %s = "%s",'):format(key, EscapeLuaString(v)))
            elseif type(v) == "table" then
                local items = {}
                for _, s in ipairs(v) do table.insert(items, ('"%s"'):format(EscapeLuaString(s))) end
                table.insert(lines, ("            %s = { %s },"):format(key, table.concat(items, ", ")))
            end
        end
        if type(step.rewardByClass) == "table" then
            local items = {}
            for k, v in pairs(step.rewardByClass) do
                if tonumber(v) then table.insert(items, ("%s = %d"):format(k, tonumber(v))) end
            end
            table.sort(items)
            table.insert(lines, ("            rewardByClass = { %s },"):format(table.concat(items, ", ")))
        end
        if step.optional then table.insert(lines, "            optional = true,") end
        table.insert(lines, "        },")
    end
    table.insert(lines, "    },")
    table.insert(lines, "})")

    return table.concat(lines, "\n")
end

function Engine:ParseGuideString(raw)
    if type(raw) ~= "string" then
        return nil, L["Input must be a text string."]
    end

    local trimmed = raw:gsub("^%s+", ""):gsub("%s+$", "")
    if not trimmed:match("^AG1:") then
        return nil, L["Invalid header. Guide strings must start with 'AG1:'."]
    end

    local payload = trimmed:sub(5)
    local chunks = {}
    for part in payload:gmatch("([^;]+)") do
        table.insert(chunks, part)
    end

    if #chunks < 2 then
        return nil, L["Guide string must contain metadata and at least one step."]
    end

    local sep = chunks[1]:find("~", 1, true) and "~" or "|"
    local meta = {}
    for field in (chunks[1] .. sep):gmatch("([^" .. sep .. "]*)" .. sep) do
        table.insert(meta, field)
    end

    local id, title, category, faction, minLvl, maxLvl, nextId =
        meta[1], meta[2], meta[3], meta[4], tonumber(meta[5]), tonumber(meta[6]), meta[7]

    if not id or id == "" or not title or title == "" then
        return nil, L["Missing guide ID or title in metadata."]
    end

    local steps = {}
    for i = 2, #chunks do
        local s = {}
        for field in (chunks[i] .. ","):gmatch("([^,]*),") do
            table.insert(s, field)
        end

        local action = (s[1] or ""):upper()
        local questId = tonumber(s[2])
        local zoneMapId = tonumber(s[3])
        local x = tonumber(s[4])
        local y = tonumber(s[5])
        local note = table.concat(s, ",", 6)

        if action ~= "" and questId and zoneMapId and x and y then
            table.insert(steps, {
                action = action,
                questId = questId,
                zoneMapId = zoneMapId,
                x = x,
                y = y,
                note = note ~= "" and note or nil,
            })
        else
            return nil, "Malformed AG1 step " .. tostring(i - 1)
        end
    end

    if #steps == 0 then
        return nil, L["No valid steps found in guide string."]
    end

    return {
        id = id,
        title = title,
        category = (category and category ~= "") and category or L["Imported Routes"],
        faction = (faction and faction ~= "") and faction or "Both",
        minLevel = minLvl or 1,
        maxLevel = maxLvl or 60,
        nextGuideId = (nextId and nextId ~= "") and nextId or nil,
        steps = steps,
    }
end

function Engine:ImportGuideString(raw, persist)
    local guideData, err = self:ParseGuideString(raw)
    if not guideData then
        return false, err
    end

    local d=self.StudioDesk
    if persist and d and d.author then
        local reason=d.trials.Policy(guideData)
        if reason then return false,reason end
    end
    guideData.autoSelect = false -- imported content always requires deliberate selection
    local ok = self:RegisterGuide(guideData)
    if not ok then
        return false, L["Guide ID already exists."]
    end

    if persist and AetherGuideDB then
        AetherGuideDB.importedGuides = AetherGuideDB.importedGuides or {}
        AetherGuideDB.importedGuides[guideData.id] = raw
    end

    return true, guideData
end

function Engine:DeleteSavedImport(guideId)
    if AetherGuideDB and AetherGuideDB.importedGuides and AetherGuideDB.importedGuides[guideId] then
        AetherGuideDB.importedGuides[guideId] = nil
        self:UnregisterGuide(guideId)
        return true
    end
    return false
end

function Engine:GetSavedImports()
    return (AetherGuideDB and AetherGuideDB.importedGuides) or {}
end

function Engine:LoadSavedImports()
    if AetherGuideDB and type(AetherGuideDB.importedGuides) == "table" then
        for _, raw in pairs(AetherGuideDB.importedGuides) do
            local ok,err=self:ImportGuideString(raw, false)
            if not ok then self:ReportError("saved route import",err) end
        end
    end
    if self.Recorder and self.Recorder.LoadSavedRecordings then
        self.Recorder:LoadSavedRecordings()
    end
end

function Engine:ImportBulkGuideStrings(rawBlock, persist)
    if type(rawBlock) ~= "string" then
        return 0, L["Input must be a text block."]
    end

    local loadedCount = 0
    local lastGuide = nil
    local errors = {}

    for line in rawBlock:gmatch("[^\r\n]+") do
        local trimmed = line:gsub("^%s+", ""):gsub("%s+$", "")
        if trimmed ~= "" then
            local ok, res = self:ImportGuideString(trimmed, persist)
            if ok then
                loadedCount = loadedCount + 1
                lastGuide = res
            else
                table.insert(errors, tostring(res))
            end
        end
    end

    if loadedCount == 0 then
        return 0, errors[1] or L["No valid AG1 or AG2 strings found."]
    end

    return loadedCount, lastGuide, errors
end
