-- AetherGuide/SavedData.lua
-- Smaller saved data (roadmap 4.0): when you log out, AetherGuide tidies
-- what it saves so logins and reloads stay quick. Only things that can't be
-- missed go:
--   * empty leftovers (a guide's empty skip list, "not skipped" marks);
--   * progress kept for a guide that no installed pack has any more and that
--     this character hasn't opened for half a year;
--   * characters in /ag alts that haven't logged in for a year.
-- Settings, saved and imported routes, your pins and anything else you made
-- are never touched. /ag savedata says what was tidied last time.
-- 9.0: /ag savedata sizes (9274), delete <kind> (9275), keep <days> (9276),
-- progress export|import|apply (9277), inventory (9279), schema (9273).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SD = {}
Engine.SavedData = SD

SD.GUIDE_DAYS = 180
SD.ALT_DAYS = 365
local DAY = 86400
-- Per-guide tables on the character: [guideId] = ...
SD.PER_GUIDE = { "guideProgress", "skippedSteps", "skipGroups", "routeChoices", "pathProgress", "choiceProgress", "repeatLaps", "campaignXPCheckpoints" }

local function Now() return time and time() or os.time() end

local function Empty(t) return type(t) == "table" and next(t) == nil end

-- Guides some installed pack still has (registered or listed in a catalog).
function SD.KnownGuides()
    local known = {}
    for id in pairs(Engine.GetAllGuides and Engine:GetAllGuides() or {}) do known[id] = true end
    if Engine.GetUnloadedGuides then
        local ok, list = pcall(Engine.GetUnloadedGuides, Engine)
        if ok and type(list) == "table" then for id in pairs(list) do known[id] = true end end
    end
    local c = Engine.CampaignCatalog
    if type(c) == "table" and type(c.byId) == "table" then for id in pairs(c.byId) do known[id] = true end end
    for _, cat in pairs({ Engine.AdaptiveCatalog, Engine.GuideCatalog, Engine.ExperimentalGuideIDs, Engine.EndgameCatalog }) do
        if type(cat) == "table" then for id in pairs(cat) do known[id] = true end end
    end
    return known
end

-- Note that this character has the guides it has data for today (the clock
-- for "hasn't opened for half a year" starts here).
function SD:MarkSeen(cdb, now)
    cdb = cdb or AetherGuideCharDB
    if type(cdb) ~= "table" then return end
    now = now or Now()
    cdb.guideSeen = type(cdb.guideSeen) == "table" and cdb.guideSeen or {}
    local active = cdb.activeGuideId
    if type(active) == "string" then cdb.guideSeen[active] = now end
    for _, key in ipairs(self.PER_GUIDE) do
        if type(cdb[key]) == "table" then
            for id in pairs(cdb[key]) do
                if cdb.guideSeen[id] == nil then cdb.guideSeen[id] = now end
            end
        end
    end
end

-- Tidy the saved tables. Returns counts of what went. Pure apart from the
-- tables it's given (db, cdb), so tests pass their own.
function SD:Trim(db, cdb, known, now, me)
    now = now or Now()
    local out = { empty = 0, guides = 0, alts = 0 }
    if type(cdb) == "table" then
        self:MarkSeen(cdb, now)
        local seen = cdb.guideSeen
        for _, key in ipairs(self.PER_GUIDE) do
            local t = cdb[key]
            if type(t) == "table" then
                for id, v in pairs(t) do
                    if key == "skippedSteps" and type(v) == "table" then
                        for idx, mark in pairs(v) do
                            if mark == false then v[idx] = nil; out.empty = out.empty + 1 end
                        end
                    end
                    if Empty(v) then
                        t[id] = nil; out.empty = out.empty + 1
                    elseif known and not known[id] and id ~= cdb.activeGuideId
                        and (now - (tonumber(seen[id]) or now)) > self.GUIDE_DAYS * DAY then
                        t[id] = nil; out.guides = out.guides + 1
                    end
                end
            end
        end
        for id, at in pairs(seen) do
            local still = false
            for _, key in ipairs(self.PER_GUIDE) do
                if type(cdb[key]) == "table" and cdb[key][id] ~= nil then still = true end
            end
            if not still and id ~= cdb.activeGuideId then seen[id] = nil end
        end
    end
    if type(db) == "table" and type(db.characters) == "table" then
        for key, c in pairs(db.characters) do
            local updated = type(c) == "table" and tonumber(c.updated)
            if key ~= me and updated and (now - updated) > self.ALT_DAYS * DAY then
                db.characters[key] = nil; out.alts = out.alts + 1
            end
        end
    end
    return out
end

function SD:TrimNow()
    local me = Engine.CharacterKey and Engine:CharacterKey() or nil
    local ok, res = pcall(self.Trim, self, AetherGuideDB, AetherGuideCharDB, self.KnownGuides(), Now(), me)
    if ok and AetherGuideDB then
        AetherGuideDB.lastTrim = { at = Now(), empty = res.empty, guides = res.guides, alts = res.alts }
    elseif not ok then
        Engine:ReportError("tidying saved data", res)
    end
    return ok and res or nil
end

local events = AetherGuide:EventFrame("SavedData")
AetherGuide.SafeRegister(events, "PLAYER_LOGOUT")
events:SetScript("OnEvent", function() SD:TrimNow() end)
Engine:RegisterCallback("ENGINE_READY", function() SD:MarkSeen() end)
Engine:RegisterCallback("STEP_CHANGED", function(guide)
    local cdb = AetherGuideCharDB
    if type(cdb) == "table" and type(guide) == "table" and type(guide.id) == "string" then
        cdb.guideSeen = type(cdb.guideSeen) == "table" and cdb.guideSeen or {}
        cdb.guideSeen[guide.id] = Now()
    end
end)

---------------------------------------------------------------------------
-- 9.0 personal data and portability: /ag savedata sizes, delete, keep,
-- inventory, schema and progress (HistoryBounds.lua, SettingsShare.lua,
-- PerCharacter.lua do the work).
---------------------------------------------------------------------------
function SD.Command(rest, head)
    local word, more = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = word:lower()
    local HB = Engine.HistoryBounds
    local function Out(lines) for i, line in ipairs(lines) do AetherGuide.Out((i == 1 and head or "  ") .. line) end end
    if word == "sizes" and HB then
        Out(HB:BudgetLines())
        return true
    elseif word == "inventory" and HB then
        Out(HB:InventoryLines())
        return true
    elseif word == "keep" and HB then
        local days = tonumber(more)
        if days then
            local ok = false
            for _, c in ipairs(HB.KEEP_CHOICES) do if c == days then ok = true end end
            if not ok then AetherGuide.Out(head .. (L["pick one of: %s days."]):format(table.concat(HB.KEEP_CHOICES, ", "))); return true end
            Engine:SetSetting("historyKeepDays", days)
            HB:PruneAll()
        end
        Out(HB.ExemptionLines())
        return true
    elseif word == "delete" and HB then
        local name, confirm = more:lower():match("^(%S*)%s*(%S*)")
        local cat = HB.FindCategory(name)
        if not cat then
            local ids = {}
            for _, c in ipairs(HB.CATEGORIES) do if HB.DELETABLE[c] then ids[#ids + 1] = c end end
            AetherGuide.Out(head .. (L["name a kind of history to delete: %s."]):format(table.concat(ids, ", ")))
            return true
        end
        if not HB.DELETABLE[cat] then AetherGuide.Out(head .. L["things you set up aren't deleted from here: clear them in their own feature."]); return true end
        if confirm ~= "confirm" then
            local c = (HB:Budget())[cat] or { entries = 0, bytes = 0 }
            AetherGuide.Out(head .. (L["this deletes %s: %d records, about %s. Guide progress, settings and things you made stay. Type /ag savedata delete %s confirm to go ahead."]):format(
                HB.CATEGORY_LABEL[cat], c.entries, HB.KB(c.bytes), cat))
            return true
        end
        local n = HB:DeleteCategory(cat)
        AetherGuide.Out(head .. (L["deleted %s: %d records."]):format(HB.CATEGORY_LABEL[cat], n or 0))
        return true
    elseif word == "schema" and Engine.SettingsShare then
        Out(Engine.SettingsShare.SchemaLines())
        return true
    elseif word == "progress" and Engine.PortableProgress then
        Engine.PortableProgress.Command(more)
        return true
    end
    return false
end

Engine:RegisterSlash("savedata", function(rest)
    local head = AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ")
    -- 9.0 (9126): what an upgrade would change, tried on a copy.
    if tostring(rest or ""):lower():match("^%s*preview") and Engine.Resilience then
        for _, line in ipairs(Engine.Resilience.PreviewLines()) do AetherGuide.Out(head .. line) end
        return
    end
    if SD.Command(rest, head) then return end
    local t = AetherGuideDB and AetherGuideDB.lastTrim
    if type(t) ~= "table" then
        AetherGuide.Out(head .. L["saved data is tidied each time you log out. Nothing has been tidied yet."])
        return
    end
    AetherGuide.Out(head .. (L["last tidy (%s): %d empty leftovers, %d old guides' progress, %d characters not seen for a year."])
        :format(Engine.Dates and Engine.Dates:DateTime(t.at) or tostring(t.at), t.empty or 0, t.guides or 0, t.alts or 0))
end, L["what the last tidy of saved data removed (also: sizes, inventory, keep, delete, schema, progress)"])
