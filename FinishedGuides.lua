-- AetherGuide/FinishedGuides.lua
-- Recently finished (roadmap 4.5 #16): the guides you finished last, newest
-- first, kept per character (the newest 10). The dashboard's For you shows
-- them in a row under Favorites and recent; a click plays one again from the
-- first step. A guide that hands you on to the next one (nextGuideId) counts
-- as finished too.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local FG = {}
Engine.FinishedGuides = FG

FG.KEEP = 10      -- finished guides kept per character
FG.SHOW = 4       -- shown on For you
FG.ICON = "Interface\\RaidFrame\\ReadyCheck-Ready"
FG.Now = function() return (time and time()) or os.time() end

-- The list, newest first: { { id, title, at } }.
function FG.List()
    local c = AetherGuideCharDB
    if not c then return {} end
    if type(c.finishedGuides) ~= "table" then c.finishedGuides = {} end
    return c.finishedGuides
end

-- Note a guide as finished now (again: it moves to the front).
function FG:Note(guide)
    if type(guide) ~= "table" or type(guide.id) ~= "string" or not AetherGuideCharDB then return end
    local list = self.List()
    for i = #list, 1, -1 do
        if type(list[i]) ~= "table" or list[i].id == guide.id then table.remove(list, i) end
    end
    table.insert(list, 1, { id = guide.id, title = tostring(guide.title or guide.id), at = self.Now() })
    while #list > self.KEEP do table.remove(list) end
    if Engine.FireEvent then Engine:FireEvent("GUIDE_FINISHED_NOTED", guide) end
end

-- Every way a guide ends goes through Engine:FinishGuide (Core.lua).
local finish = Engine.FinishGuide
if type(finish) == "function" then
    function Engine:FinishGuide(guide, ...)
        local ok, err = pcall(FG.Note, FG, guide)
        if not ok and self.ReportError then self:ReportError("finished guides", err) end
        return finish(self, guide, ...)
    end
end

-- "today", "yesterday", "3 days ago".
function FG.Ago(at, now)
    at, now = tonumber(at), tonumber(now) or FG.Now()
    if not at then return nil end
    local days = math.floor(math.max(0, now - at) / 86400)
    if days <= 0 then return L["today"] end
    if days == 1 then return L["yesterday"] end
    return (L["%d days ago"]):format(days)
end

-- Play a finished guide again from its first step. True when it started.
function FG:Restart(id)
    if not id then return false end
    if not Engine:GetGuide(id) and Engine.EnsureGuideLoaded then Engine:EnsureGuideLoaded(id) end
    if not Engine:GetGuide(id) then return false end
    if Engine.StartGuideOver then return Engine:StartGuideOver(id) ~= false end
    if AetherGuideCharDB and AetherGuideCharDB.guideProgress then AetherGuideCharDB.guideProgress[id] = nil end
    return Engine:SelectGuide(id, 1) and true or false
end

-- Lines other files add to a finished guide's tooltip: fn(id) returns
-- { { text, color } } or nil (GuideRatings.lua adds your rating).
FG.tipLines = {}

-- The dashboard's row: the newest ones you have, not the one you're on.
-- entries = the dashboard's guides (D:Entries()).
function FG.Items(entries)
    local byId = {}
    for _, e in ipairs(entries or {}) do byId[e.id] = byId[e.id] or e end
    local active = AetherGuideCharDB and AetherGuideCharDB.activeGuideId
    local out = {}
    for _, f in ipairs(FG.List()) do
        local e = type(f) == "table" and byId[f.id]
        if e and e.owned and f.id ~= active and #out < FG.SHOW then
            local at = f.at
            out[#out + 1] = {
                entry = e, text = e.title, icon = FG.ICON,
                tip = function()
                    local lines = { { text = (L["Finished %s"]):format(FG.Ago(at) or "?"), color = "muted" } }
                    for _, fn in ipairs(FG.tipLines) do
                        local ok, more = pcall(fn, e.id)
                        if ok and type(more) == "table" then
                            for _, l in ipairs(more) do lines[#lines + 1] = l end
                        end
                    end
                    lines[#lines + 1] = { text = L["Click to play it again from the first step."], color = "gold" }
                    return e.title, lines
                end,
                click = function()
                    local D = Engine.Dashboard
                    if FG:Restart(e.id) then
                        if D then D:Hide() end
                    elseif D and D.Parts and D.Parts() and D.Parts().note then
                        D.Parts().note:SetText(L["That guide could not be loaded."])
                    end
                end,
            }
        end
    end
    return out
end

local D = Engine.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "finished", order = 30, head = L["Recently finished"], items = FG.Items })
end
