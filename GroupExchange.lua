-- AetherGuide/GroupExchange.lua
-- 8.3 phase 12, group and social adventure tools, part 3: handing things
-- over to your group, over GroupAdventure.lua's channel. Sending is always
-- something the player types; taking in needs "Take places and drafts from
-- your group" on, and then the player is still asked before anything is kept.
--   * Shared waypoint collections (8115): /ag groupsync pins send [all|1,3,5]
--     [name] sends some of your pins (/ag pins) as a named list. Every place
--     is checked on both sides (a real map number, a spot on the map, a
--     short note with no codes in it) and at most GX.MAX_PINS go at once.
--     /ag groupsync pins accept adds them to your pins (only as many as you
--     have room for: none of yours is pushed out), decline drops them.
--   * Cooperative guide authoring (8116): /ag groupsync draft send sends the
--     route you're on as a new revision (Route studio's publishing, so it
--     carries its revision number, author and history) when it's your own
--     work. Protected routes and routes from packs are never sent, and are
--     refused if they arrive. /ag groupsync draft accept keeps a draft you
--     were sent: a newer revision of your own copy replaces it (the old one
--     stays in the route's versions, /ag studio versions); a route with the
--     id of one you didn't make comes in under a new id.
--   * Shared route conflict preview (9.0, 9255): /ag groupsync draft preview
--     compares the draft with your copy step by step. A draft that would
--     replace your copy is shown that way first, and only the second accept
--     keeps it; your copy is always kept (in the route's versions, or, when
--     that can't hold it, as its own route "<title> (your copy)").
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E or not E.GroupAdventure then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local GA = E.GroupAdventure

local GX = {}
E.GroupExchange = GX

GX.MAX_PINS = 20
GX.MAX_OFFERS = 5
GX.OFFER_EXPIRE = 30 * 60
GX.SCALE = 10000     -- places go as 0..10000 across the map

local function Say(text) E:Print(text) end
local Clean = GA.Clean

GX.offers = {}   -- { { kind = "pins"|"draft", sender, at, ... } }, newest last

local function AddOffer(offer)
    for i = #GX.offers, 1, -1 do
        local o = GX.offers[i]
        if (o.sender == offer.sender and o.kind == offer.kind) or GA.Now() - (o.at or 0) > GX.OFFER_EXPIRE then table.remove(GX.offers, i) end
    end
    offer.at = GA.Now()
    GX.offers[#GX.offers + 1] = offer
    while #GX.offers > GX.MAX_OFFERS do table.remove(GX.offers, 1) end
    return offer
end

-- The offer of a kind: from that player (a name), or the newest.
function GX:Offer(kind, who)
    who = who and who ~= "" and who:lower() or nil
    for i = #self.offers, 1, -1 do
        local o = self.offers[i]
        if o.kind == kind and (not who or o.sender:lower() == who or o.sender:lower():match("^[^%-]+") == who) then return o, i end
    end
    return nil
end

function GX:Drop(offer)
    for i, o in ipairs(self.offers) do if o == offer then table.remove(self.offers, i); return true end end
    return false
end

---------------------------------------------------------------------------
-- 8115 Shared waypoint collections
---------------------------------------------------------------------------
-- A place fit to send and keep: map number, x and y (0..1).
function GX.ValidPlace(map, x, y)
    if type(map) ~= "number" or map % 1 ~= 0 or map < 1 or map > 2147483647 then return false end
    if type(x) ~= "number" or type(y) ~= "number" or x ~= x or y ~= y or x < 0 or x > 1 or y < 0 or y > 1 then return false end
    return E:ValidateWaypoint({ zoneMapId = map, x = x * 100, y = y * 100, coordUnit = "percent" }) == true
end

-- "title~map,x,y,note;..." from { title, pins = { { mapId, x, y, note } } }. Pure.
function GX.EncodePins(title, pins)
    local parts = {}
    for _, p in ipairs(pins or {}) do
        if #parts >= GX.MAX_PINS then break end
        if GX.ValidPlace(p.mapId, p.x, p.y) then
            parts[#parts + 1] = ("%d,%d,%d,%s"):format(p.mapId, math.floor(p.x * GX.SCALE + 0.5), math.floor(p.y * GX.SCALE + 0.5), Clean(p.note, 60))
        end
    end
    if #parts == 0 then return nil end
    return Clean(title, 40) .. "~" .. table.concat(parts, ";")
end

-- title, { { mapId, x, y, note } } or nil when anything is malformed. Pure.
function GX.DecodePins(body)
    local title, rest = tostring(body or ""):match("^([^~]*)~(.+)$")
    if not title or #title > 40 or title:find("[%c|%^]") then return nil end
    local out = {}
    for rec in (rest .. ";"):gmatch("([^;]*);") do
        local map, x, y, note = rec:match("^(%d+),(%d+),(%d+),([^,;~]*)$")
        map, x, y = tonumber(map), tonumber(x), tonumber(y)
        if not map or not x or not y or x > GX.SCALE or y > GX.SCALE then return nil end
        if #note > 60 or note:find("[%c|%^]") then return nil end
        x, y = x / GX.SCALE, y / GX.SCALE
        if not GX.ValidPlace(map, x, y) then return nil end
        out[#out + 1] = { mapId = map, x = x, y = y, note = note ~= "" and note or nil }
        if #out > GX.MAX_PINS then return nil end
    end
    return title, out
end

local function MyPins()
    if type(AetherGuideDB) ~= "table" then return {} end
    if type(AetherGuideDB.myPins) ~= "table" then AetherGuideDB.myPins = {} end
    return AetherGuideDB.myPins
end

local function PinName(p)
    local MP = E.MyPins
    return MP and MP.Name and MP.Name(p) or tostring(p.note or p.zone or "?")
end

-- "all", "" or "1,3,5" -> the pins picked, in order. Pure on list.
function GX.Pick(list, which)
    which = tostring(which or ""):lower()
    if which == "" or which == "all" then
        local out = {}
        for i = 1, math.min(#list, GX.MAX_PINS) do out[#out + 1] = list[i] end
        return out
    end
    local out, seen = {}, {}
    for n in which:gmatch("%d+") do
        n = tonumber(n)
        if list[n] and not seen[n] and #out < GX.MAX_PINS then seen[n] = true; out[#out + 1] = list[n] end
    end
    return out
end

function GX:SendPins(which, title)
    local list = MyPins()
    if #list == 0 then return false, L["You have no pins to send. /ag pin <note> saves where you stand."] end
    local picked = GX.Pick(list, which)
    if #picked == 0 then return false, L["There's no pin with that number."] end
    local body = GX.EncodePins(title ~= "" and title or L["Shared places"], picked)
    if not body then return false, L["None of those pins is a place that can be sent."] end
    local ok, err = GA:Send("W", body, true)
    if not ok then return false, err end
    return true, #picked
end

GA:Handle("W", function(body, m, sender)
    local title, pins = GX.DecodePins(body)
    if not title then return false end
    if not GA.Feature("offers") then return true end
    AddOffer({ kind = "pins", sender = sender, title = title, pins = pins })
    Say((L["%s sent you %d places (%s). /ag groupsync pins accept adds them to your pins; /ag groupsync pins decline doesn't."]):format(sender, #pins, title))
    return true
end)

-- Add an offer's places to your pins. Returns added, left out (no room),
-- already there. Pure on list and max.
function GX.AddPins(list, pins, max, from)
    local added, full, dup = 0, 0, 0
    for _, p in ipairs(pins) do
        local same = false
        for _, q in ipairs(list) do
            if q.mapId == p.mapId and math.abs((q.x or 0) - p.x) < 0.002 and math.abs((q.y or 0) - p.y) < 0.002 then same = true; break end
        end
        if same then dup = dup + 1
        elseif #list >= max then full = full + 1
        else
            local zone = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(p.mapId)
            local note = p.note or from
            list[#list + 1] = { mapId = p.mapId, x = p.x, y = p.y, note = note and note:sub(1, 80) or nil,
                zone = type(zone) == "table" and E.Plain(zone.name) or nil }
            added = added + 1
        end
    end
    return added, full, dup
end

function GX:SayPins(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = word:lower()
    if word == "send" then
        local which, title = arg:match("^(%S*)%s*(.-)$")
        if which ~= "" and which:lower() ~= "all" and not which:match("^[%d,]+$") then which, title = "", arg end
        local ok, res = self:SendPins(which, title or "")
        if not ok then return Say(res) end
        return Say((L["%d places sent to your group. They're asked before anything is kept."]):format(res))
    elseif word == "accept" or word == "decline" then
        local o = self:Offer("pins", arg)
        if not o then return Say(L["Nobody has sent you places."]) end
        self:Drop(o)
        if word == "decline" then return Say((L["Places from %s dropped."]):format(o.sender)) end
        local MP = E.MyPins
        local added, full, dup = GX.AddPins(MyPins(), o.pins, MP and MP.MAX or 40, o.title)
        Say((L["%d places from %s added to your pins (/ag pins)."]):format(added, o.sender))
        if full > 0 then Say((L["%d didn't fit: you have as many pins as you can keep. Delete some (/ag pins delete <n>) and ask again."]):format(full)) end
        if dup > 0 then Say((L["%d you had already."]):format(dup)) end
        return
    end
    local o = self:Offer("pins")
    if o then
        Say((L["%s sent you %d places (%s):"]):format(o.sender, #o.pins, o.title))
        for i, p in ipairs(o.pins) do
            if i > 10 then break end
            AetherGuide.Out(("  %d. %s (%.1f, %.1f)"):format(i, p.note or o.title, p.x * 100, p.y * 100))
        end
        AetherGuide.Out("  " .. L["/ag groupsync pins accept keeps them; /ag groupsync pins decline drops them."])
        return
    end
    Say(L["/ag groupsync pins send [all or 1,3,5] [name] sends your pins to your group."])
end

---------------------------------------------------------------------------
-- 8116 Cooperative guide authoring
---------------------------------------------------------------------------
local function Own(id)
    local db = type(AetherGuideDB) == "table" and AetherGuideDB or {}
    return (type(db.importedGuides) == "table" and db.importedGuides[id] ~= nil)
        or (type(db.recordedGuides) == "table" and db.recordedGuides[id] ~= nil)
end
GX.Own = Own

-- May this route be sent? true, or false and why. Pure on guide and own.
function GX.Shareable(guide, own)
    if type(guide) ~= "table" then return false, L["Pick a route first."] end
    if guide.protected then return false, L["This route is protected and can't be shared."] end
    if guide.pack then return false, L["Routes from packs can't be shared: only routes you made."] end
    if not own and type(guide.generated) ~= "table" then return false, L["Only routes you made or saved as your own can be shared."] end
    return true
end

function GX:DraftText(guide)
    local ok, why = GX.Shareable(guide, Own(guide and guide.id))
    if not ok then return nil, why end
    local SP = E.StudioPro
    local text
    if SP and SP.Publish then
        local res, blockers = SP.Publish(guide)
        if not res then return nil, (L["Fix this first: %s"]):format(tostring(blockers and blockers[1] or "?")) end
        text = res.text
    else
        text = E:ExportGuideToString(guide)
    end
    if not text then return nil, L["The route doesn't read back."] end
    if #text > GA.MAX_BODY.G then return nil, L["This route is too long to send. Copy its share text instead (/ag share)."] end
    return text
end

function GX:SendDraft(guide)
    local text, err = self:DraftText(guide or E:GetActiveGuide())
    if not text then return false, err end
    return GA:Send("G", text, true)
end

-- What a draft that arrived means for us. mine: our route with its id.
-- Pure on its inputs: { kind = "new"|"update"|"older"|"same"|"other", c }.
function GX.DraftRelation(g, mine, own, diff)
    if not mine then return { kind = "new" } end
    if not own or mine.protected or mine.pack then return { kind = "other" } end
    local theirs = type(g.publish) == "table" and tonumber(g.publish.revision) or 0
    local ours = type(mine.publish) == "table" and tonumber(mine.publish.revision) or 0
    local c = diff and diff(mine, g) or nil
    if c and c.changed == 0 and c.added == 0 and c.gone == 0 then return { kind = "same", c = c } end
    if theirs > 0 and ours > 0 and theirs < ours then return { kind = "older", c = c, theirs = theirs, ours = ours } end
    return { kind = "update", c = c, theirs = theirs, ours = ours }
end

local function Diff(a, b)
    local GS = E.GuideStudio
    if not (GS and GS.Diff) then return nil end
    local ok, _, c = pcall(GS.Diff, a, b)
    return ok and c or nil
end

GA:Handle("G", function(body, m, sender)
    local g = E:ParseGuideString(body)
    if not g then return false end
    -- Never take in a protected route or one from a pack, whatever sent it.
    if g.protected or g.pack then return false end
    if not GA.Feature("offers") then return true end
    local mine = E:GetGuide(g.id)
    local rel = GX.DraftRelation(g, mine, Own(g.id), Diff)
    AddOffer({ kind = "draft", sender = sender, text = body, guide = g, rel = rel })
    local rev = type(g.publish) == "table" and tonumber(g.publish.revision) or nil
    Say((L["%s sent you a route draft: %s (%d steps%s). /ag groupsync draft accept keeps it; /ag groupsync draft decline doesn't."]):format(
        sender, Clean(g.title, 80), #g.steps, rev and (", " .. (L["revision %d"]):format(rev)) or ""))
    local line = GX.RelationText(rel)
    if line then AetherGuide.Out("  " .. line) end
    return true
end)

function GX.RelationText(rel)
    local c = rel.c
    if rel.kind == "update" then
        return c and (L["It updates your copy: %d steps changed, %d added, %d gone."]):format(c.changed, c.added, c.gone)
            or L["It updates your copy."]
    elseif rel.kind == "older" then
        return (L["It's older than your copy (revision %d, yours is %d)."]):format(rel.theirs, rel.ours)
    elseif rel.kind == "same" then
        return L["It's the same as your copy."]
    elseif rel.kind == "other" then
        return L["You have a route with the same name that isn't yours: this one is kept under a new name."]
    end
    return nil
end

-- 9255: what a draft would change in your copy, in lines. Pure on its
-- inputs (diffLines: GuideStudio.DiffLines, or nil).
function GX.PreviewLines(mine, theirs, rel, diffLines)
    local out = {}
    if not mine then
        out[#out + 1] = (L["You don't have this route: it comes in as a new one (%d steps)."]):format(#(theirs.steps or {}))
        return out
    end
    local line = GX.RelationText(rel or {})
    if line then out[#out + 1] = line end
    if rel and rel.kind == "other" then return out end
    out[#out + 1] = (L["Your copy: %d steps. Theirs: %d steps."]):format(#(mine.steps or {}), #(theirs.steps or {}))
    if diffLines then
        local ok, lines = pcall(diffLines, mine, theirs, false)
        if ok and type(lines) == "table" then
            for i, l in ipairs(lines) do
                if i > 1 then out[#out + 1] = l end -- the first line repeats the titles
                if #out > 40 then out[#out + 1] = L["... and more."]; break end
            end
        end
    end
    out[#out + 1] = L["Your copy stays: keeping the draft saves your copy first."]
    return out
end

-- Would keeping this offer replace a route of yours?
function GX.Replaces(offer)
    local k = offer and offer.rel and offer.rel.kind
    return k == "update" or k == "older"
end

function GX:Preview(offer)
    local GS = E.GuideStudio
    local mine = E:GetGuide(offer.guide.id)
    offer.previewed = true
    return GX.PreviewLines(mine, offer.guide, offer.rel, GS and GS.DiffLines)
end

-- Keep your route as its own copy (new id, "(your copy)" in the title).
-- Returns the new route's id or nil.
local function KeepOriginal(mine, oldText)
    local g = type(oldText) == "string" and E:ParseGuideString(oldText) or nil
    if type(g) ~= "table" then return nil end
    local Editor = E.RouteEditor
    g.id = Editor and Editor.UniqueId and Editor:UniqueId(g.id .. "_mine") or (g.id .. "_mine")
    g.title = Clean((mine.title or g.title or g.id), 70) .. " " .. L["(your copy)"]
    local text = E:ExportGuideToString(g)
    if not text then return nil end
    local ok = E:ImportGuideString(text, true)
    return ok and g.id or nil
end

function GX:AcceptDraft(offer)
    local g, text = offer.guide, offer.text
    local db = AetherGuideDB
    if type(db) ~= "table" then return false, L["Can't save routes right now."] end
    db.importedGuides = type(db.importedGuides) == "table" and db.importedGuides or {}
    db.recordedGuides = type(db.recordedGuides) == "table" and db.recordedGuides or {}
    local mine = E:GetGuide(g.id)
    if mine and Own(g.id) and not mine.protected and not mine.pack then
        -- A revision of our own copy: keep the old one as a version, then replace.
        local old = db.importedGuides[g.id] or db.recordedGuides[g.id]
        if type(old) == "table" then old = E:ExportGuideToString(old) end
        local GS = E.GuideStudio
        if GS and GS.Snapshot and type(old) == "string" then pcall(GS.Snapshot, GS, g.id, old, mine.title, #(mine.steps or {})) end
        -- 9255: the original must be kept somewhere before it's replaced.
        local kept = false
        if GS and GS.Versions and type(old) == "string" then
            local ok, list = pcall(GS.Versions, GS, g.id)
            local newest = ok and type(list) == "table" and list[#list]
            kept = type(newest) == "table" and newest.text == old
        end
        if not kept then
            offer.keptAs = KeepOriginal(mine, old)
            if not offer.keptAs then return false, L["Your copy couldn't be saved first, so the draft wasn't kept."] end
        end
        E:UnregisterGuide(g.id)
        db.recordedGuides[g.id] = nil
        local ok, res = E:ImportGuideString(text, true)
        if not ok and type(old) == "string" then E:ImportGuideString(old, true) end
        return ok, res
    elseif mine then
        local Editor = E.RouteEditor
        g = E:CopyRouteData(g)
        g.id = Editor and Editor.UniqueId and Editor:UniqueId(g.id) or (g.id .. "_shared")
        text = E:ExportGuideToString(g)
        if not text then return false, L["The route doesn't read back."] end
    end
    return E:ImportGuideString(text, true)
end

function GX:SayDraft(rest)
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    word = word:lower()
    if word == "send" then
        local ok, err = self:SendDraft()
        if not ok then return Say(tostring(err)) end
        return Say(L["Your route draft was sent to your group. They're asked before anything is kept."])
    elseif word == "preview" then
        local o = self:Offer("draft", arg)
        if not o then return Say(L["Nobody has sent you a route draft."]) end
        Say((L["%s sent you a route draft: %s (%d steps)."]):format(o.sender, Clean(o.guide.title, 80), #o.guide.steps))
        for _, line in ipairs(self:Preview(o)) do AetherGuide.Out("  " .. line) end
        AetherGuide.Out("  " .. L["/ag groupsync draft accept keeps it; /ag groupsync draft decline drops it."])
        return
    elseif word == "accept" or word == "decline" then
        local o = self:Offer("draft", arg)
        if not o then return Say(L["Nobody has sent you a route draft."]) end
        if word == "accept" and GX.Replaces(o) and not o.previewed then
            -- 9255: see what changes before your copy is replaced.
            Say(L["This draft would replace your copy. Here's what changes:"])
            for _, line in ipairs(self:Preview(o)) do AetherGuide.Out("  " .. line) end
            return AetherGuide.Out("  " .. L["Type /ag groupsync draft accept again to keep it, or /ag groupsync draft decline."])
        end
        self:Drop(o)
        if word == "decline" then return Say((L["Route draft from %s dropped."]):format(o.sender)) end
        local ok, res = self:AcceptDraft(o)
        if not ok then return Say(tostring(res)) end
        Say((L["Kept %s. Pick it from the guide list; /ag studio versions shows earlier ones."]):format(Clean(res.title, 80)))
        if o.keptAs then Say((L["Your copy is kept as its own route: %s."]):format(o.keptAs)) end
        return
    end
    local o = self:Offer("draft")
    if o then
        Say((L["%s sent you a route draft: %s (%d steps)."]):format(o.sender, Clean(o.guide.title, 80), #o.guide.steps))
        local line = GX.RelationText(o.rel or {})
        if line then AetherGuide.Out("  " .. line) end
        AetherGuide.Out("  " .. L["/ag groupsync draft preview compares it with your copy."])
        AetherGuide.Out("  " .. L["/ag groupsync draft accept keeps it; /ag groupsync draft decline drops it."])
        return
    end
    Say(L["/ag groupsync draft send sends the route you're on (one you made) to your group as a new revision."])
end

GA:AddWord("pins", function(rest) GX:SayPins(rest) end)
GA:AddWord("draft", function(rest) GX:SayDraft(rest) end)

-- Waiting offers on the home section.
local GP = E.GroupPlans
if GP and GP.homeExtras then
    GP.homeExtras[#GP.homeExtras + 1] = function()
        local out = {}
        for _, o in ipairs(GX.offers) do
            if GA.Now() - (o.at or 0) <= GX.OFFER_EXPIRE then
                local text = o.kind == "pins" and (L["%s sent %d places"]):format(o.sender, #o.pins)
                    or (L["%s sent a route draft"]):format(o.sender)
                out[#out + 1] = { text = text,
                    tip = function() return L["Sent to you"], { L["Click to see it and how to keep it."] } end,
                    click = function() if o.kind == "pins" then GX:SayPins("") else GX:SayDraft("") end end }
            end
        end
        return out
    end
end
