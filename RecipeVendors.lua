-- AetherGuide/RecipeVendors.lua
-- Recipe vendor maps and rare recipes (roadmap, 4.0):
--   * every recipe vendor the Professions pack knows, as pins on the world
--     map (your faction's and neutral ones), with what they sell for your
--     professions, the price you saw there and their limited stock;
--   * /ag recipevendors lists the vendors in the zone you're in, then the
--     world-drop recipes for your professions (the level of monsters that
--     drop them) and whether you know them.
-- Prices and stock are only what you've seen at the merchant.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local PD = Engine.ProfData
if not PD then return end

local RV = {}
Engine.RecipeVendors = RV

Engine:RegisterSetting({
    key = "recipeVendorPins", section = "professions", default = false,
    label = "Recipe vendors on the map",
    tooltip = "Show every recipe vendor for your professions on the world map (needs the Professions pack).",
})

local function MyProfessions()
    local B, out = Engine.Branches, {}
    for _, p in ipairs({ "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Leatherworking", "Tailoring", "Cooking" }) do
        local r = B and B:GetProfessionSkill(p)
        if r and r > 0 then out[p] = r end
    end
    return out
end

-- Vendors on a map for a faction and set of professions: { {npc id, npc, items} } (pure).
function RV.OnMap(data, map, faction, profs)
    local out = {}
    for nid, items in pairs(data.recipeVendors or {}) do
        local n = data.npcs[nid]
        if n and n.map == map and (n.side == "Both" or n.side == faction) then
            local mine = {}
            for _, rid in ipairs(items) do
                local r = data.recipeItems[rid]
                if r and (not profs or profs[r.profession]) then mine[#mine + 1] = rid end
            end
            if #mine > 0 then out[#out + 1] = { id = nid, npc = n, items = mine } end
        end
    end
    table.sort(out, function(a, b) return a.npc.name < b.npc.name end)
    return out
end

function RV:ItemLine(rid)
    local r = PD.data.recipeItems[rid] or {}
    local parts = { PD:ItemName(rid) }
    if r.skill and r.skill > 1 then parts[#parts + 1] = (L["%s %d"]):format(L[r.profession] or r.profession, r.skill) end
    local M = Engine.ProfMarket
    local p, kind = M and M:Price(rid)
    if p and kind == "vendor" then parts[#parts + 1] = M.Money(p) end
    local stock = M and M.StockText(M:StockFor(rid), PD.Now())
    if stock then parts[#parts + 1] = stock end
    if r.spell and Engine.Adaptive and Engine.Adaptive.KnowsRecipe and Engine.Adaptive:KnowsRecipe(r.spell) then
        parts[#parts + 1] = L["known"]
    end
    return table.concat(parts, " · ")
end

---------------------------------------------------------------------------
-- Map pins
---------------------------------------------------------------------------
local overlay, pins = nil, {}
function RV:Draw()
    for _, p in ipairs(pins) do p:Hide() end
    if not (Engine:GetSetting("recipeVendorPins") and next(PD.packs)) then return end
    if not (WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown()) then return end
    local map = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    local canvas = WorldMapFrame.ScrollContainer and (WorldMapFrame.ScrollContainer.Child or WorldMapFrame.ScrollContainer)
    if not (map and canvas) then return end
    if not overlay then
        overlay = CreateFrame("Frame", "AetherGuideRecipeVendors", canvas)
        overlay:SetAllPoints(canvas)
        overlay:SetFrameLevel((canvas.GetFrameLevel and canvas:GetFrameLevel() or 1) + 12)
    end
    local w, h = overlay:GetWidth(), overlay:GetHeight()
    if not w or w <= 0 then return end
    local profs = MyProfessions()
    if not next(profs) then profs = nil end
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    for i, v in ipairs(RV.OnMap(PD.data, map, faction, profs)) do
        local pin = pins[i]
        if not pin then
            pin = CreateFrame("Button", nil, overlay)
            pin:SetSize(14, 14)
            local bg = pin:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(0.55, 0.35, 0.85, 0.95)
            local t = pin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            t:SetPoint("CENTER")
            t:SetText("R")
            pin:SetScript("OnEnter", function(self)
                if not self.v then return end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(("%s (%s)"):format(self.v.npc.name, self.v.npc.side == "Both" and L["both factions"] or L[self.v.npc.side] or self.v.npc.side))
                for n, rid in ipairs(self.v.items) do
                    if n > 15 then GameTooltip:AddLine((L["and %d more"]):format(#self.v.items - 15)); break end
                    GameTooltip:AddLine(RV:ItemLine(rid), 0.9, 0.9, 1, true)
                end
                GameTooltip:Show()
            end)
            pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
            pins[i] = pin
        end
        pin.v = v
        pin:ClearAllPoints()
        local ms = AetherGuide.MapMarkScale and AetherGuide.MapMarkScale() or 1
        pin:SetScale(ms)
        pin:SetPoint("CENTER", overlay, "TOPLEFT", v.npc.x * w / 100 / ms, -v.npc.y * h / 100 / ms)
        pin:Show()
    end
end

local refresh = Engine.RefreshWorldMapPins
if refresh then
    function Engine:RefreshWorldMapPins(...)
        refresh(self, ...)
        pcall(RV.Draw, RV)
    end
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------
function RV:Rows()
    local rows = {}
    if not PD:Ensure() then
        rows[1] = { text = L["Recipe vendors come with the Professions pack."] }
        return rows
    end
    local profs = MyProfessions()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local map = Engine.MyPins and Engine.MyPins.Here and Engine.MyPins:Here()
    local here = map and RV.OnMap(PD.data, map, faction, next(profs) and profs or nil) or {}
    rows[#rows + 1] = { text = AetherGuide:ThemeText("|cffffd966") .. L["Recipe vendors in this zone"] .. "|r" }
    for _, v in ipairs(here) do
        rows[#rows + 1] = { text = ("%s (%.0f, %.0f)"):format(v.npc.name, v.npc.x, v.npc.y) }
        for _, rid in ipairs(v.items) do rows[#rows + 1] = { text = "   " .. RV:ItemLine(rid) } end
    end
    if #here == 0 then rows[#rows + 1] = { text = L["  none for your professions here."] } end
    rows[#rows + 1] = { text = " " }
    rows[#rows + 1] = { text = AetherGuide:ThemeText("|cffffd966") .. L["World-drop recipes for your professions"] .. "|r" }
    local drops = {}
    for rid, d in pairs(PD.data.worldDrops or {}) do
        if profs[d.profession] then drops[#drops + 1] = rid end
    end
    table.sort(drops, function(a, b)
        local x, y = PD.data.worldDrops[a], PD.data.worldDrops[b]
        if (x.skill or 0) ~= (y.skill or 0) then return (x.skill or 0) < (y.skill or 0) end
        return a < b
    end)
    for _, rid in ipairs(drops) do
        local d = PD.data.worldDrops[rid]
        rows[#rows + 1] = { text = "   " .. RV:ItemLine(rid) .. " · " .. (L["drops from level %d-%d monsters (%d kinds)"]):format(d.minLevel or 0, d.maxLevel or 0, d.monsters or 0) }
    end
    if #drops == 0 then rows[#rows + 1] = { text = L["  none (or learn a crafting profession first)."] } end
    return rows
end

Engine:RegisterSlash("recipevendors", function()
    local PA = Engine.ProfAlts
    if PA then PA:Show(RV:Rows(), L["Recipes: vendors and world drops"]) end
end, L["recipe vendors in this zone and world-drop recipes for your professions"])
