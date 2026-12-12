-- AetherGuide 8.0 (Legacy), phase 15: community guides (8149,
-- CommunityGuides.lua).
--
-- Players share routes as text (/ag studio publish gives the text, /ag import
-- takes it). That text already carries the route's id and its revision
-- number. This adds what a shared library needs on top:
--   Reviewed    The community library on the website lists the routes the
--               add-on's author has checked, each by id, revision and content
--               check (CommunityLibrary.lua, made from the website's list by
--               site-src/community/build.py). A route is "reviewed" only when
--               its own content matches a listed one: a mark written into
--               the text by hand means nothing, and a reviewed route that was
--               changed afterwards is no longer reviewed.
--   Updates     Importing a newer revision of a route you already have says
--               so and /ag studio update swaps it in (your old copy is kept as
--               a saved version). /ag studio community lists your shared
--               routes, whether each is reviewed and whether the library has
--               a newer revision.
-- Nothing is sent or fetched: the library list comes with the add-on.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local SP = E.StudioPro
if not SP or not SP.ContentHash then return end
local Clean = SP.Clean
local function Say(t) return SP.Say(t) end

local CG = E.CommunityGuides or {}
E.CommunityGuides = CG
CG.WEBSITE = "aetherguide.fantasyglassui.com/community/"
CG.MAX_LIST = 60

---------------------------------------------------------------------------
-- The library list
---------------------------------------------------------------------------
-- Library entries by route id, each list sorted by revision. Bad entries are
-- left out. Rebuilt when the list table changes.
-- 9.0 (9040): an entry needs an id, a whole revision from 1 and a content
-- check in the engine's form; one id and revision listed twice keeps the
-- first. Pure.
function CG.ValidEntry(e)
    if type(e) ~= "table" or type(e.id) ~= "string" or e.id == "" or e.id:find("[%c|]") then return false end
    local r = e.revision
    if type(r) ~= "number" or r ~= r or r < 1 or r % 1 ~= 0 or r >= 2 ^ 31 then return false end
    return type(e.hash) == "string" and e.hash:match("^data:%d+:%x%x%x%x%x%x%x%x:%x%x%x%x%x%x%x%x$") ~= nil
end

function CG.Index()
    local lib = E.CommunityLibrary
    if CG.indexOf == lib and CG.index then return CG.index end
    local byId, seen = {}, {}
    for _, e in ipairs(type(lib) == "table" and lib or {}) do
        if CG.ValidEntry(e) and not seen[e.id .. "\0" .. e.revision] then
            seen[e.id .. "\0" .. e.revision] = true
            byId[e.id] = byId[e.id] or {}
            table.insert(byId[e.id], e)
        end
    end
    for _, list in pairs(byId) do table.sort(list, function(a, b) return a.revision < b.revision end) end
    CG.index, CG.indexOf = byId, lib
    return byId
end

function CG.Count()
    local n = 0
    for _, list in pairs(CG.Index()) do n = n + #list end
    return n
end

-- The saved text of a route you imported or made, if there is one.
local function SavedText(id)
    local t = type(AetherGuideDB) == "table" and type(AetherGuideDB.importedGuides) == "table" and AetherGuideDB.importedGuides[id]
    return type(t) == "string" and t or nil
end

-- The content check of a route, worked out from its text when there is one
-- (the loaded copy has the add-on's own fields on it).
local hashes = setmetatable({}, { __mode = "k" })
function CG.Hash(guide, raw)
    raw = raw or SavedText(guide.id)
    if raw then
        if CG.hashText == raw then return CG.hashValue end
        local parsed = E:ParseGuideString(raw)
        local h = parsed and SP.ContentHash(parsed) or nil
        CG.hashText, CG.hashValue = raw, h
        return h
    end
    if hashes[guide] == nil then hashes[guide] = SP.ContentHash(guide) or false end
    return hashes[guide] or nil
end

-- The id a route was shared under: a community route kept under its own id
-- (9.0, 9299, CommunityContent.lua) is listed in the library by its first.
function CG.SourceId(guide)
    local src = type(guide) == "table" and type(guide.source) == "table" and guide.source.id
    if type(src) == "string" and src ~= "" then return src end
    return type(guide) == "table" and guide.id or nil
end

-- Where a route stands against the library:
--   { revision (its own, or nil), listed (the library has this id),
--     reviewed (the library entry this copy matches), latest (the library's
--     newest entry), newer (the library has a later revision) }
function CG.Status(guide, raw)
    if type(guide) ~= "table" or type(guide.id) ~= "string" then return nil end
    local meta = type(guide.publish) == "table" and guide.publish or nil
    local st = { revision = meta and tonumber(meta.revision) or nil }
    local list = CG.Index()[CG.SourceId(guide)]
    if not list then return st end
    st.listed = true
    st.latest = list[#list]
    if st.revision then
        for _, e in ipairs(list) do
            if e.revision == st.revision then
                local h = CG.Hash(guide, raw)
                if h and h == e.hash then st.reviewed = e end
            end
        end
        st.newer = st.latest.revision > st.revision
    end
    return st
end

---------------------------------------------------------------------------
-- The library's entry for a published text (9.0, 9040)
---------------------------------------------------------------------------
-- What the library list (site-src/community/build.py, CommunityLibrary.lua)
-- holds for a route text published with /ag studio publish: { id,
-- revision, hash, title, author }. nil and why when the text isn't a route,
-- has no revision, or its content was changed after it was published. The
-- same checks build.py makes before it lists a route.
function CG.CatalogEntry(raw)
    local g, err = E:ParseGuideString(raw)
    if not g then return nil, Clean(err) end
    local meta = type(g.publish) == "table" and g.publish or nil
    local r = meta and meta.revision
    if type(r) ~= "number" or r < 1 or r % 1 ~= 0 then return nil, L["This route text has no revision: publish it with /ag studio publish."] end
    local h = SP.ContentHash(g)
    if not h or (meta.hash ~= nil and meta.hash ~= h) then return nil, L["This route text was changed after it was published: its content check doesn't match."] end
    return { id = g.id, revision = r, hash = h, title = g.title, author = type(meta.author) == "string" and meta.author or nil }
end

-- Is this text one the library knows by another content? (A listed id and
-- revision whose content check differs: the copy was changed.) Returns the
-- library entry, or nil.
function CG.LibraryConflict(g, raw)
    local meta = type(g) == "table" and type(g.publish) == "table" and g.publish or nil
    local list = meta and CG.Index()[CG.SourceId(g)]
    if not list then return nil end
    local h = SP.ContentHash(g)
    for _, e in ipairs(list) do
        if e.revision == tonumber(meta.revision) and e.hash ~= h then return e end
    end
    return nil
end

---------------------------------------------------------------------------
-- Updates
---------------------------------------------------------------------------
-- How a route text compares with the route of the same id you have:
--   { incoming, have, haveRevision, newRevision, own, sameAuthor,
--     relation = "new" | "newer" | "same" | "older" | "unknown" }
-- nil, reason when the text isn't a route.
function CG.Compare(raw)
    local g, err = E:ParseGuideString(raw)
    if not g then return nil, err end
    local c = { incoming = g, newRevision = type(g.publish) == "table" and tonumber(g.publish.revision) or nil }
    local have = E:GetGuide(g.id)
    if not have then c.relation = "new"; return c end
    c.have, c.own = have, SP.IsOwn(g.id)
    local saved = SavedText(g.id)
    local old = saved and E:ParseGuideString(saved) or have
    local meta = type(old.publish) == "table" and old.publish or nil
    c.haveRevision = meta and tonumber(meta.revision) or nil
    local a, b = meta and meta.author, type(g.publish) == "table" and g.publish.author or nil
    c.sameAuthor = a == b
    if not c.newRevision or not c.haveRevision then
        c.relation = (SP.ContentHash(old) == SP.ContentHash(g)) and "same" or "unknown"
    elseif c.newRevision > c.haveRevision then c.relation = "newer"
    elseif c.newRevision < c.haveRevision then c.relation = "older"
    else c.relation = "same" end
    return c
end

-- Swap your copy of a route for the text's. Only routes you imported or
-- made; an older revision only when asked (force). Returns true, guide or
-- false, reason. Your old copy is kept as a saved version.
-- 9.0 (9040): a text that says it is published must still be what was
-- published, and one the library lists must have the library's content;
-- otherwise it isn't used, even when asked. The copy it replaced can be put
-- back (CG.Rollback, /ag studio update undo) while it wasn't changed since.
function CG.Update(raw, force)
    local c, err = CG.Compare(raw)
    if not c then return false, Clean(err) end
    if c.relation == "new" then return false, L["You don't have this route yet: import it with /ag import."] end
    if not c.own then return false, L["Only routes you imported or made can be replaced."] end
    if c.relation == "same" then return false, L["You have this revision already."] end
    if c.newRevision then
        local entry, why = CG.CatalogEntry(raw)
        if not entry then return false, why end
        local listed = CG.LibraryConflict(c.incoming, raw)
        if listed then
            return false, L["The community library has revision %d of this route with other content, so this copy was changed. It wasn't used."]:format(listed.revision)
        end
    end
    if c.relation == "older" and not force then
        return false, L["Yours is newer (revision %d): this text is revision %d."]:format(c.haveRevision, c.newRevision)
    end
    local imported = type(AetherGuideDB) == "table" and AetherGuideDB.importedGuides or {}
    local before = imported[c.incoming.id]
    if type(before) == "table" then before = E:ExportGuideToString(before) end
    local ok, res = SP.SaveOwn(c.incoming)
    if not ok then return false, res end
    CG.lastUpdate = type(before) == "string" and { id = c.incoming.id, before = before, after = imported[c.incoming.id],
        from = c.haveRevision, to = c.newRevision } or nil
    return true, res
end

-- Put back the copy the last update replaced. Returns true, guide or
-- false, why. Nothing is put back over a copy you changed since.
function CG.Rollback()
    local u = CG.lastUpdate
    if not u then return false, L["There's no update to take back."] end
    local imported = type(AetherGuideDB) == "table" and AetherGuideDB.importedGuides or {}
    if imported[u.id] ~= u.after then
        CG.lastUpdate = nil
        return false, L["That route was changed again since the update, so it was left as it is (/ag versions has the earlier copy)."]
    end
    local g, err = E:ParseGuideString(u.before)
    if not g then return false, Clean(err) end
    local ok, res = SP.SaveOwn(g)
    if not ok then return false, res end
    CG.lastUpdate = nil
    return true, res
end

-- What to tell the player when an import meets a route they have. nil when
-- there's nothing to add. Keeps a newer revision of your own route for
-- /ag studio update.
function CG.ImportNote(raw)
    local c = CG.Compare(raw)
    if not c or not c.have then return nil end
    if not c.own then return nil end
    local who = (not c.sameAuthor) and (" " .. L["It names a different author."]) or ""
    if c.relation == "newer" then
        CG.pending = raw
        return L["You have revision %d of this route; this is revision %d. Type /ag studio update to use it."]:format(c.haveRevision, c.newRevision) .. who
    elseif c.relation == "older" then
        return L["You have a newer revision (%d) of this route; this is revision %d."]:format(c.haveRevision, c.newRevision)
    elseif c.relation == "same" then
        return L["You have this route already, as it is."]
    end
    CG.pending = raw
    return L["You have a different copy of this route. Type /ag studio update to replace yours with it."] .. who
end

do
    local import = E.ImportGuideString
    if import and not CG.importHooked then
        CG.importHooked = true
        function E:ImportGuideString(raw, persist)
            -- A route you have already: say how the two compare instead.
            if persist and type(raw) == "string" then
                local g = E:ParseGuideString(raw)
                if g and E:GetGuide(g.id) then
                    local note = CG.ImportNote(raw)
                    if note then return false, note end
                end
            end
            local ok, res = import(self, raw, persist)
            if ok and persist and type(res) == "table" then
                local st = CG.Status(res, raw)
                if st and st.reviewed then Say(L["this route is reviewed for the community library."]) end
            end
            return ok, res
        end
    end
end

-- The route summary says when a route is reviewed.
if SP.PublishLines and not CG.linesHooked then
    CG.linesHooked = true
    local lines = SP.PublishLines
    function SP.PublishLines(guide)
        local out = lines(guide)
        local st = CG.Status(guide)
        if st and st.reviewed then out[#out + 1] = L["Reviewed for the community library."] end
        if st and st.newer then out[#out + 1] = L["Revision %d is in the community library."]:format(st.latest.revision) end
        return out
    end
end

---------------------------------------------------------------------------
-- /ag studio community, /ag studio update
---------------------------------------------------------------------------
function CG.Lines()
    local out = {}
    local mine = 0
    for _, id in ipairs(SP.OwnIds()) do
        local g = E:GetGuide(id)
        local st = g and CG.Status(g)
        if st and (st.revision or st.listed) then
            mine = mine + 1
            if mine > CG.MAX_LIST then out[#out + 1] = L["...and more."]; break end
            local parts = { Clean(g.title or id) }
            parts[#parts + 1] = st.revision and L["revision %d"]:format(st.revision) or L["not published"]
            if st.reviewed then parts[#parts + 1] = L["reviewed"] end
            if st.newer then parts[#parts + 1] = L["revision %d in the library"]:format(st.latest.revision) end
            out[#out + 1] = table.concat(parts, ", ")
        end
    end
    if mine == 0 then out[#out + 1] = L["None of your routes is published or in the library yet."] end
    out[#out + 1] = ""
    out[#out + 1] = L["This version of the add-on knows %d reviewed routes. The whole library is at %s."]:format(CG.Count(), CG.WEBSITE)
    out[#out + 1] = L["To share yours: /ag studio publish, then post the text on the Discord. Reviewed routes go in the library."]
    if CG.pending then out[#out + 1] = L["A newer copy of one of your routes is waiting: /ag studio update."] end
    return out
end

function CG:Command(word, arg)
    if word == "update" and (arg or ""):lower() == "undo" then
        local ok, res = CG.Rollback()
        if not ok then return Say(res) end
        return Say(L["%s is back as it was before the update."]:format(Clean(res.title)))
    end
    if word == "update" then
        if not CG.pending then return Say(L["Paste the newer text into /ag import first: if you have that route, it tells you."]) end
        local ok, res = CG.Update(CG.pending, (arg or ""):lower() == "anyway")
        if not ok then return Say(res) end
        CG.pending = nil
        return Say(L["%s is updated. /ag studio update undo puts your old copy back; it is also in /ag versions."]:format(Clean(res.title)))
    end
    return SP.Show("AetherGuideCommunity", L["Community routes"], { CG.Lines() })
end

SP.HELP[#SP.HELP + 1] = L["/ag studio community: your shared routes and the reviewed library; update swaps in a newer one, update undo puts yours back"]

---------------------------------------------------------------------------
-- Home: your routes with a newer revision in the library
---------------------------------------------------------------------------
function CG.Items()
    local out = {}
    for _, id in ipairs(SP.OwnIds()) do
        if #out >= 3 then break end
        local g = E:GetGuide(id)
        local st = g and CG.Status(g)
        if st and st.newer then
            out[#out + 1] = { icon = SP.ICON, text = L["Newer in the library: %s"]:format(Clean(g.title or id)),
                tip = function() return Clean(g.title or id), { { text = L["Revision %d is in the community library."]:format(st.latest.revision), color = "muted" },
                    { text = CG.WEBSITE, color = "muted" } } end,
                click = function() CG:Command("community", "") end }
        end
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "communityGuides", order = 83, head = L["Community routes"], items = CG.Items })
end
