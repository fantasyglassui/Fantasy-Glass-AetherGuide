-- AetherGuide/Packs.lua
-- Pack manager (/ag packs): the guide packs you have, their versions and
-- which guide each of your characters is on. Packs announce themselves with
-- AetherGuide:RegisterPack; the starter zones and the campaign are also found
-- by their guide categories until they do.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
local C_AddOns = AetherGuide.AddOns or C_AddOns -- modules count as add-ons (Modules.lua)
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Packs = {}
Engine.Packs = Packs

-- Packs we know by their guides' category, for versions that don't call RegisterPack yet.
Packs.KNOWN_CATEGORIES = {
    ["Starter Zones (Free)"] = { id = "starter", title = L["Starter zones (1-12)"], addon = "AetherGuide_Starter", kind = "starter" },
    ["Complete Campaign (12-60)"] = { id = "campaign", title = L["Complete campaign (12-60)"], addon = "AetherGuide_Campaign", kind = "campaign" },
}
-- The campaign's other route families are part of the same pack.
for _, category in ipairs({ "Speed route (12-60)", "Alt route (12-60)", "Hardcore-safe route (12-60)", "Dungeon quests" }) do
    Packs.KNOWN_CATEGORIES[category] = Packs.KNOWN_CATEGORIES["Complete Campaign (12-60)"]
end
Packs.OWN_CATEGORIES = { ["Imported Routes"] = true, ["Recorded Routes"] = true }

local function Now() return (time and time()) or (os and os.time and os.time()) or 0 end

local function AddOnMeta(addon, field)
    local get = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    if not (get and addon) then return nil end
    local ok, v = pcall(get, addon, field)
    if ok and v and v ~= "" then return v end
    return nil
end

-- A pack's version: what it says, or its add-on's version. The starter zones
-- ship with AetherGuide, so they share its version.
function Packs.Version(meta)
    local v = meta.version or AddOnMeta(meta.addon, "Version")
    if v and v:find("@", 1, true) then v = nil end
    if not v and meta.addon == "AetherGuide_Starter" then
        v = AddOnMeta("AetherGuide", "Version")
        if v and v:find("@", 1, true) then v = nil end
    end
    return v
end

-- Every pack: { id, title, version, kind, guides = { ids }, detected, loaded }
function Packs:List()
    local list, byId, byAddon, claimed = {}, {}, {}, {}
    local function Add(p)
        p.guides = p.guides or {}
        list[#list + 1] = p
        byId[p.id] = p
        if p.addon then byAddon[p.addon] = byAddon[p.addon] or p end
        return p
    end
    for id, meta in pairs(Engine:GetPacks()) do
        local p = Add({ id = id, title = meta.title or id, version = meta.version, kind = meta.kind or "pack",
            addon = meta.addon, author = meta.author, guides = {}, loaded = true,
            -- A catalog pack (the campaign's Manifest.lua) lists guides that
            -- load later; count them so the list can say how many are in.
            catalogTotal = meta.families and #(meta.guides or {}) or nil })
        for _, gid in ipairs(meta.guides or {}) do
            if Engine:GetGuide(gid) and not claimed[gid] then
                claimed[gid] = true
                p.guides[#p.guides + 1] = gid
            end
        end
    end
    -- Guides that name their pack, then guides found by category.
    local guideIds = {}
    for gid in pairs(Engine:GetAllGuides()) do guideIds[#guideIds + 1] = gid end
    table.sort(guideIds)
    for _, gid in ipairs(guideIds) do
        local g = Engine:GetGuide(gid)
        if not claimed[gid] then
            local p = g.pack and byId[g.pack]
            if not p then
                local known = self.KNOWN_CATEGORIES[g.category or ""]
                local addonPack = known and known.addon and (byAddon[known.addon] or byId[known.addon])
                if addonPack then
                    p = addonPack
                elseif known then
                    p = byId[known.id] or Add({ id = known.id, title = known.title, kind = known.kind,
                        addon = known.addon, detected = true, loaded = true })
                elseif self.OWN_CATEGORIES[g.category or ""] then
                    local cid = "own:" .. g.category
                    p = byId[cid] or Add({ id = cid, title = g.category, kind = "yours", detected = true, loaded = true })
                else
                    local cid = "category:" .. tostring(g.category or "General")
                    p = byId[cid] or Add({ id = cid, title = tostring(g.category or "General"), kind = "pack",
                        detected = true, loaded = true })
                end
            end
            claimed[gid] = true
            p.guides[#p.guides + 1] = gid
        end
    end
    -- Guide add-ons that are installed but not loaded (turned off, or not loaded yet).
    if C_AddOns and C_AddOns.GetNumAddOns and C_AddOns.GetAddOnInfo then
        local seen = {}
        for _, p in ipairs(list) do if p.addon then seen[p.addon] = true end end
        for i = 1, C_AddOns.GetNumAddOns() do
            local name, title = C_AddOns.GetAddOnInfo(i)
            -- The campaign's route family add-ons are part of the campaign pack.
            if name and not seen[name] and not byId[name] and AddOnMeta(name, "X-Part-Of") == ADDON_NAME
                and not AddOnMeta(name, "X-AetherGuide-Family") then
                local loaded = C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(name)
                if not loaded then
                    Add({ id = name, title = (title or name):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""),
                        addon = name, kind = "pack", detected = true, loaded = false })
                    local p=byAddon[name]
                    if p and Engine.IsAdaptivePack and Engine:IsAdaptivePack(name) then
                        p.adaptiveTotal=0;for gid,g in pairs(Engine.AdaptiveCatalog or {}) do if g.addon==name then p.adaptiveTotal=p.adaptiveTotal+1;p.guides[#p.guides+1]=gid end end
                    end
                end
            end
        end
    end
    for _, p in ipairs(list) do p.version = self.Version(p) end
    local order = { starter = 1, campaign = 2, pack = 3, yours = 4 }
    table.sort(list, function(a, b)
        local oa, ob = order[a.kind] or 3, order[b.kind] or 3
        if oa ~= ob then return oa < ob end
        return tostring(a.title) < tostring(b.title)
    end)
    return list
end

---------------------------------------------------------------------------
-- Characters: a short summary of each, kept account-wide.
---------------------------------------------------------------------------
function Packs.CharacterKey()
    local name = UnitName and UnitName("player")
    local realm = GetRealmName and GetRealmName()
    if not name then return nil end
    return name .. (realm and ("-" .. realm) or ""), name, realm
end

function Packs:SaveCharacter()
    if not AetherGuideDB then return nil end
    local key, name, realm = self.CharacterKey()
    if not key then return nil end
    AetherGuideDB.characters = AetherGuideDB.characters or {}
    local class = UnitClass and select(2, UnitClass("player")) or nil
    local step, idx, guide = Engine:GetActiveStep()
    local c = {
        name = name, realm = realm, class = class, faction = UnitFactionGroup and UnitFactionGroup("player"),
        level = UnitLevel and UnitLevel("player"), updated = Now(),
    }
    if guide then
        c.guideId, c.guideTitle, c.step, c.steps = guide.id, guide.title, idx, #guide.steps
        c.done = not step
    end
    AetherGuideDB.characters[key] = c
    return c
end

function Packs:Characters()
    local list = {}
    for key, c in pairs(AetherGuideDB and AetherGuideDB.characters or {}) do
        c.key = key
        list[#list + 1] = c
    end
    table.sort(list, function(a, b)
        if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
        return tostring(a.key) < tostring(b.key)
    end)
    return list
end

function Packs:Forget(name)
    if not (AetherGuideDB and AetherGuideDB.characters and name) then return 0 end
    local n, want = 0, name:lower()
    for key, c in pairs(AetherGuideDB.characters) do
        if key:lower() == want or tostring(c.name):lower() == want then
            AetherGuideDB.characters[key] = nil
            n = n + 1
        end
    end
    return n
end

function Packs.CharacterLine(c)
    local class = c.class and (c.class:sub(1, 1) .. c.class:sub(2):lower()) or ""
    local where
    if c.guideTitle then
        where = c.done and ("finished %s"):format(c.guideTitle)
            or (L["%s, step %d of %d"]):format(c.guideTitle, c.step or 1, c.steps or 1)
    else
        where = L["no guide picked"]
    end
    return ("%s (level %s %s): %s"):format(c.name or c.key, tostring(c.level or "?"), class, where)
end

-- Which characters are on one of this pack's guides.
function Packs:CharactersOn(pack)
    local inPack = {}
    for _, gid in ipairs(pack.guides) do inPack[gid] = true end
    local out = {}
    for _, c in ipairs(self:Characters()) do
        if c.guideId and inPack[c.guideId] then out[#out + 1] = c end
    end
    return out
end

function Packs.PackLine(p)
    local count = #p.guides
    local state = not p.loaded and L["|cffff9f66installed, not loaded|r"]
        or (p.catalogTotal and p.catalogTotal > count and L["%d of %d guides loaded"]:format(count, p.catalogTotal))
        or (count == 1 and "1 guide" or (count .. " guides"))
    return ("|cff66d9ff%s|r  %s  |cff99aabb%s|r"):format(p.title, p.version and ("v" .. p.version) or "", state)
end

-- One line per campaign route family (CampaignLoader.lua): { family, loaded, text }.
function Packs.FamilyLines()
    local out = {}
    for _, f in ipairs(Engine.GetCampaignFamilies and Engine:GetCampaignFamilies() or {}) do
        out[#out + 1] = { family = f.family, loaded = f.loaded, text = f.loaded
            and ("|cff99aabb" .. (L["%s: loaded"]):format(f.name) .. "|r")
            or ("|cffff9f66" .. (L["%s: not loaded, click to load"]):format(f.name) .. "|r"),
            short = (f.loaded and L["%s: loaded"] or L["%s: not loaded"]):format(f.name) }
    end
    return out
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local panel

local function Refresh()
    if not (panel and panel:IsShown()) then return end
    Packs:SaveCharacter()
    local items = {}
    items[#items + 1] = { text = L["|cffffd966Guide packs|r"] }
    for _, p in ipairs(Packs:List()) do
        local tip = {}
        for _, c in ipairs(Packs:CharactersOn(p)) do tip[#tip + 1] = Packs.CharacterLine(c) end
        if p.detected and p.loaded and p.kind ~= "yours" then
            tip[#tip + 1] = L["(Found by its guides; this version doesn't introduce itself yet.)"]
        end
        local pack=p
        items[#items + 1] = { text = "  " .. Packs.PackLine(p)..(p.adaptiveTotal and (" — "..p.adaptiveTotal.." available [load]") or ""),
            onClick = p.adaptiveTotal and function() Engine:LoadAdaptivePack(pack.addon);Refresh() end or nil,
            tooltip = #tip > 0 and (p.title .. "\n" .. table.concat(tip, "\n")) or nil }
        -- The campaign's route families: loaded or not, and a click to load.
        if p.catalogTotal then
            for _, f in ipairs(Packs.FamilyLines()) do
                local family = f.family
                items[#items + 1] = { text = "      " .. f.text, onClick = (not f.loaded) and function()
                    Engine:LoadCampaignFamilyByHand(family)
                    Refresh()
                end or nil }
            end
        end
    end
    items[#items + 1] = { text = " " }
    items[#items + 1] = { text = L["|cffffd966Your characters|r"] }
    local chars = Packs:Characters()
    for _, c in ipairs(chars) do
        items[#items + 1] = { text = "  " .. Packs.CharacterLine(c),
            tooltip = c.realm and ("Realm: " .. c.realm .. L["\nForget a character with /ag packs forget "] .. tostring(c.name)) or nil }
    end
    if #chars == 0 then items[#items + 1] = { text = L["  |cff99aabbLog in on a character to see it here.|r"] } end
    panel.list:SetItems(items)
end

local function EnsurePanel()
    if panel or not (Engine.Panels and Engine.ApplyGlassStyle) then return panel end
    local P = Engine.Panels
    panel = P:Create({ name = "AetherGuidePacksPanel", key = "packs", title = L["Guide packs"], width = 470, height = 300 })
    panel.list = P:List(panel, 14, 18)
    panel.list:SetPoint("TOPLEFT", 6, -30)
    panel.list:SetPoint("RIGHT", -6, 0)
    panel.list:SetHeight(14 * 18)
    panel:HookScript("OnShow", Refresh)
    return panel
end

function Packs:Toggle()
    if not EnsurePanel() then return false end
    if panel:IsShown() then panel:Hide() else panel:Show(); Refresh() end
    return true
end

local function Save() Packs:SaveCharacter() end
Engine:RegisterCallback("ENGINE_READY", Save)
Engine:RegisterCallback("STEP_CHANGED", function() Save(); Refresh() end)
Engine:RegisterCallback("GUIDE_COMPLETED", Save)
Engine:RegisterCallback("PACK_REGISTERED", Refresh)

local events = AetherGuide:EventFrame("Packs")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
AetherGuide.SafeRegister(events, "PLAYER_LOGOUT")
events:SetScript("OnEvent", Engine:Guard("packs", function() Save() end))

Engine:RegisterSlash("packs", function(rest)
    local forget = (rest or ""):match("^[Ff]orget%s+(%S+)")
    if forget then
        local n = Packs:Forget(forget)
        AetherGuide.Out(n > 0 and (L["|cff66d9ffAetherGuide:|r forgot %s."]):format(forget)
            or (L["|cff66d9ffAetherGuide:|r no saved character called %s."]):format(forget))
        Refresh()
        return
    end
    if not Packs:Toggle() then
        for _, p in ipairs(Packs:List()) do
            AetherGuide.Out(Packs.PackLine(p))
            if p.catalogTotal then
                local lines = Packs.FamilyLines()
                for _, f in ipairs(lines) do AetherGuide.Out("    " .. f.short) end
                if #lines > 0 then AetherGuide.Out("    " .. L["Route families: type /ag campaign <family> to load one."]) end
            end
        end
        for _, c in ipairs(Packs:Characters()) do AetherGuide.Out("  " .. Packs.CharacterLine(c)) end
    end
end, "your guide packs and where each character is")
