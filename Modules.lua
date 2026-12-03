-- AetherGuide/Modules.lua
-- Modules: parts of AetherGuide that used to be add-on folders of their own.
--
-- AetherGuide used to come as many folders (AetherGuide_Terrain01-08,
-- AetherGuide_NPC, AetherGuide_Campaign_Speed, a folder per guide pack...).
-- Now the free add-on is one folder and everything you buy is one more,
-- AetherGuide_Content. Each former folder is a module inside one of them:
--
--   AetherGuide:RegisterModule({ name = "AetherGuide_Terrain01", title = "...",
--       loadOnDemand = true, deps = { "AetherGuide_Campaign" },
--       meta = { Version = "3.0.4", ["X-Part-Of"] = "AetherGuide", ... } })
--   AetherGuide:AddModuleChunk("AetherGuide_Terrain01", "Map1411.lua", [==[ ...source... ]==])
--
-- A load-on-demand module keeps its files as text until something loads it,
-- so logging in doesn't pay for data you don't use; loading runs them in
-- order and lets the text go. A module that isn't load-on-demand runs its
-- chunks as soon as they're added.
--
-- AetherGuide.AddOns works like the game's C_AddOns, with the modules mixed
-- in as if they were add-ons: the engine's files say
--   local C_AddOns = AetherGuide.AddOns
-- and keep calling C_AddOns.LoadAddOn("AetherGuide_Campaign_Speed") and the
-- rest as before. Names that aren't modules go to the game's C_AddOns.
local Engine = AetherGuide
if not Engine then return end

local modules, order = {}, {}
Engine.modules = modules
Engine.moduleOrder = order

local function Game() return _G.C_AddOns end

function Engine:RegisterModule(def)
    assert(type(def) == "table" and type(def.name) == "string", "RegisterModule expects { name = ... }")
    local m = modules[def.name]
    if not m then
        m = { chunks = {} }
        modules[def.name] = m
        order[#order + 1] = def.name
    end
    m.name = def.name
    m.title = def.title or def.name
    m.notes = def.notes
    m.meta = def.meta or {}
    m.deps = def.deps or {}
    m.loadOnDemand = def.loadOnDemand and true or false
    if not m.loadOnDemand then m.loaded = true end
    return m
end

local function Run(m, chunkName, src)
    local load = _G.loadstring or _G.load
    local fn, err = load(src, "@" .. m.name .. "/" .. chunkName)
    if not fn then return false, err end
    local ok, runErr = pcall(fn, m.name, m)
    if not ok then return false, runErr end
    return true
end

function Engine:AddModuleChunk(name, chunkName, src)
    local m = modules[name]
    if not m then error("AddModuleChunk: register " .. tostring(name) .. " first") end
    if m.loadOnDemand and not m.ran then
        m.chunks[#m.chunks + 1] = { chunkName, src }
        return
    end
    local ok, err = Run(m, chunkName, src)
    if not ok then
        m.errors = (m.errors or 0) + 1
        if self.ReportError then self:ReportError("module " .. name, err) end
    end
end

function Engine:GetModule(name) return modules[name] end

-- Load a module (its dependencies first). Returns true, or false and why.
function Engine:LoadModule(name, seen)
    local m = modules[name]
    if not m then return false, "MISSING" end
    if m.ran or not m.loadOnDemand then return true end
    seen = seen or {}
    if seen[name] then return true end
    seen[name] = true
    for _, dep in ipairs(m.deps) do
        if modules[dep] then
            local ok, why = self:LoadModule(dep, seen)
            if not ok then return false, "DEP_DEMAND_LOADED: " .. tostring(why) end
        end
    end
    m.ran, m.loaded = true, true
    local failed
    for _, c in ipairs(m.chunks) do
        local ok, err = Run(m, c[1], c[2])
        if not ok then
            failed = failed or err
            if self.ReportError then self:ReportError("module " .. name, err) end
        end
    end
    m.chunks = {}                 -- the text isn't needed any more
    if failed then m.errors = 1; return false, tostring(failed) end
    return true
end

---------------------------------------------------------------------------
-- AetherGuide.AddOns: C_AddOns with the modules mixed in.
---------------------------------------------------------------------------
local A = {}
Engine.AddOns = A

local function GameCount()
    local g = Game()
    return (g and g.GetNumAddOns and g.GetNumAddOns()) or 0
end

function A.GetNumAddOns() return GameCount() + #order end

local function ModuleInfo(m)
    if m.loaded then return m.name, m.title, m.notes or "", true, nil, "INSECURE", false end
    return m.name, m.title, m.notes or "", false, "DEMAND_LOADED", "INSECURE", false
end

function A.GetAddOnInfo(which)
    if type(which) == "string" then
        local m = modules[which]
        if m then return ModuleInfo(m) end
        local g = Game()
        if g and g.GetAddOnInfo then return g.GetAddOnInfo(which) end
        return nil
    end
    local n = GameCount()
    if type(which) == "number" and which > n then
        local m = modules[order[which - n]]
        if m then return ModuleInfo(m) end
        return nil
    end
    local g = Game()
    if g and g.GetAddOnInfo then return g.GetAddOnInfo(which) end
    return nil
end

function A.GetAddOnMetadata(name, field)
    local m = modules[name]
    if m then
        if field == "Title" then return m.title end
        if field == "Notes" then return m.notes end
        return m.meta[field]
    end
    local g = Game()
    local get = (g and g.GetAddOnMetadata) or _G.GetAddOnMetadata
    if get then return get(name, field) end
    return nil
end

function A.IsAddOnLoaded(name)
    local m = modules[name]
    if m then return m.loaded == true end
    local g = Game()
    local is = (g and g.IsAddOnLoaded) or _G.IsAddOnLoaded
    if is then return is(name) end
    return false
end

function A.IsAddOnLoadOnDemand(name)
    local m = modules[name]
    if m then return m.loadOnDemand end
    local g = Game()
    if g and g.IsAddOnLoadOnDemand then return g.IsAddOnLoadOnDemand(name) end
    return false
end

-- Returns loaded, reason (as C_AddOns.LoadAddOn does).
function A.LoadAddOn(name)
    if modules[name] then
        local ok, why = Engine:LoadModule(name)
        if ok then return true end
        return false, why
    end
    local g = Game()
    if g and g.LoadAddOn then return g.LoadAddOn(name) end
    return false, "MISSING"
end

---------------------------------------------------------------------------
-- Old folders: when a module is also installed as its own add-on folder
-- (left from before 3.1), say once which folders can go.
---------------------------------------------------------------------------
function Engine:LeftoverFolders()
    local g = Game()
    local out = {}
    if not (g and g.GetNumAddOns and g.GetAddOnInfo) then return out end
    for i = 1, g.GetNumAddOns() do
        local name = g.GetAddOnInfo(i)
        if name and modules[name] then out[#out + 1] = name end
    end
    table.sort(out)
    return out
end

-- Folders that were parts of AetherGuide before 3.1 and aren't any more
-- (packs that became part of the campaign).
Engine.RETIRED_FOLDERS = { "AetherGuide_GroupDuo", "AetherGuide_ShortSessions" }

-- At login, once a session: name the old folders that can be deleted.
function Engine:OldFolderNotice()
    local list = self:LeftoverFolders()
    local g = Game()
    for _, name in ipairs(self.RETIRED_FOLDERS) do
        if g and g.GetAddOnInfo then
            local ok, found = pcall(g.GetAddOnInfo, name)
            if ok and found then list[#list + 1] = name end
        end
    end
    -- The campaign and packs live in AetherGuide_Content now: its old folders go too.
    if g and g.GetNumAddOns and g.GetAddOnInfo and modules["AetherGuide_Campaign"] then
        for i = 1, g.GetNumAddOns() do
            local name = g.GetAddOnInfo(i)
            if name and name ~= "AetherGuide" and name ~= "AetherGuide_Content" and name:match("^AetherGuide_")
                and not modules[name] then
                local seen = false
                for _, n in ipairs(list) do if n == name then seen = true end end
                if not seen then list[#list + 1] = name end
            end
        end
    end
    if #list == 0 then return list end
    table.sort(list)
    local L = self.L or {}
    local head = (L["AetherGuide is now two folders, AetherGuide and AetherGuide_Content. You can delete these old folders from Interface\\AddOns:"]
        or "AetherGuide is now two folders, AetherGuide and AetherGuide_Content. You can delete these old folders from Interface\\AddOns:")
    if print then
        print((self.ThemeText and self:ThemeText("|cff66d9ffAetherGuide:|r ") or "AetherGuide: ") .. head .. " " .. table.concat(list, ", "))
    end
    return list
end

if Engine.RegisterCallback then
    Engine:RegisterCallback("ENGINE_READY", function() Engine:OldFolderNotice() end)
end
