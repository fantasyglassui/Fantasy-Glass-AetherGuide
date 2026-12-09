-- AetherGuide/GuideLists.lua
-- Favorite and recently used guides (roadmap, 4.0): the guide menu opens with
-- your starred guides and the last few you used at the top. Right-click a
-- guide in the menu to star it or take its star off.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local GL = {}
Engine.GuideLists = GL

GL.RECENT = 5

local function Favorites()
    if not AetherGuideDB then return {} end
    AetherGuideDB.favoriteGuides = AetherGuideDB.favoriteGuides or {}
    return AetherGuideDB.favoriteGuides
end

local function Recent()
    if not AetherGuideCharDB then return {} end
    AetherGuideCharDB.recentGuides = AetherGuideCharDB.recentGuides or {}
    return AetherGuideCharDB.recentGuides
end

function GL:IsFavorite(id) return id ~= nil and Favorites()[id] == true end

function GL:ToggleFavorite(id)
    if not id then return false end
    local f = Favorites()
    f[id] = not f[id] or nil
    return f[id] == true
end

-- Put a guide at the front of the recent list (pure on the list given).
function GL.Push(list, id, max)
    for i = #list, 1, -1 do if list[i] == id then table.remove(list, i) end end
    table.insert(list, 1, id)
    while #list > (max or GL.RECENT) do table.remove(list) end
    return list
end

function GL:NoteUsed(id)
    if id then GL.Push(Recent(), id, self.RECENT) end
end

-- A guide by id, loaded or still waiting to load (the menu lists both).
local function Find(id)
    local g = Engine:GetGuide(id)
    if g then return g end
    local unloaded = Engine.GetUnloadedGuides and Engine:GetUnloadedGuides()
    return unloaded and unloaded[id] or nil
end

-- Guides to list at the top, as tables: favorites (by title), then recent
-- ones that aren't favorites. Guides that no longer exist are left out.
function GL:Top()
    local fav, recent = {}, {}
    for id in pairs(Favorites()) do
        local g = Find(id)
        if g then fav[#fav + 1] = g end
    end
    table.sort(fav, function(a, b) return tostring(a.title) < tostring(b.title) end)
    for _, id in ipairs(Recent()) do
        local g = Find(id)
        if g and not self:IsFavorite(id) then recent[#recent + 1] = g end
    end
    return fav, recent
end

local last
Engine:RegisterCallback("STEP_CHANGED", function(guide)
    if guide and guide.id ~= last then
        last = guide.id
        GL:NoteUsed(guide.id)
    end
end)
