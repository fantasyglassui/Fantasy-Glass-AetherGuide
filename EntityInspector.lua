-- AetherGuide/EntityInspector.lua
-- 8.2 phase 14 (8132): the floating inspector. With "Floating inspector" on,
-- a small window shows what the add-on knows about the NPC under the mouse
-- (or your target when there's none): what it is, how sure the data is and
-- where the sources disagree, the quests it gives and takes, what it drops
-- or sells. Items under the mouse show where they come from and what uses
-- them. It hides in combat and comes back after. Off by default.
--   /ag know inspector [on|off]   switch it on or off
-- Everything comes from the shared records (E:Entity, E:EntityLinks).
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local EI = {}
E.EntityInspector = EI

EI.MAX_LINES = 9
EI.WIDTH = 250

E:RegisterSetting({
    key = "entityInspector", section = "display", default = false,
    label = L["Floating inspector"],
    tooltip = L["A small window that shows what AetherGuide knows about the NPC under your mouse or your target, and items you point at. /ag know inspector switches it."],
    onChange = function(on) if on then EI:HookTooltip() end; EI:Refresh(true) end,
})

local function On() return E:GetSetting("entityInspector") == true end
local function KindWord(kind)
    local DV = E.DataIntelView
    return DV and DV.KindWord and DV.KindWord(kind) or tostring(kind)
end
local function Muted(text) return E:ColorText("muted", text) end

-- Counts of each relation in a list of links. Pure.
function EI.Counts(links)
    local out = {}
    for _, l in ipairs(links or {}) do out[l.rel] = (out[l.rel] or 0) + 1 end
    return out
end

-- The first linked thing of one relation, or nil.
local function First(links, rel)
    for _, l in ipairs(links or {}) do if l.rel == rel then return l end end
end

-- The window's lines for one thing: { title, lines }. rec and links may be
-- given (tests); otherwise they come from the shared records.
function EI.Lines(kind, id, rec, links)
    if rec == nil then rec = E:Entity(kind, id) end
    if links == nil then links = E:EntityLinks(kind, id) end
    local name = (rec and type(rec.name) == "string" and rec.name ~= "" and rec.name) or E:EntityName(kind, id)
    local lines = {}
    local function Add(text) if text and #lines < EI.MAX_LINES then lines[#lines + 1] = text end end
    if rec then
        local n = 0
        for _ in pairs(rec.sources or {}) do n = n + 1 end
        local sources = {}
        local seen = {}
        for _, list in pairs(rec.sources or {}) do
            for _, s in ipairs(list) do if not seen[s.source] then seen[s.source] = true; sources[#sources + 1] = s.source end end
        end
        Add((L["How sure: %s"]):format(E:ConfidenceLabel(rec.confidence)) .. Muted(" " .. (L["(%d sources)"]):format(#sources)))
        local bad = {}
        for field in pairs(rec.conflicts or {}) do
            local DV = E.DataIntelView
            bad[#bad + 1] = DV and DV.FieldWord and DV.FieldWord(field, kind) or field
        end
        table.sort(bad)
        if #bad > 0 then Add(E:ColorText("warning", (L["Sources disagree on: %s"]):format(table.concat(bad, ", ")))) end
        local lv = tonumber(rec.level) or tonumber(rec.minLevel)
        if lv then Add((L["Level %d"]):format(lv)) end
    else
        Add(Muted(L["Not in AetherGuide's data."]))
    end
    local c = EI.Counts(links)
    if kind == "npc" then
        if (c.gives or 0) > 0 or (c.takes or 0) > 0 then Add((L["Gives %d quests, takes %d"]):format(c.gives or 0, c.takes or 0)) end
        if (c.drops or 0) > 0 then Add((L["Drops %d items you might want"]):format(c.drops)) end
        if (c.sells or 0) > 0 then Add((L["Sells %d recipes"]):format(c.sells)) end
    elseif kind == "quest" then
        local g, t = First(links, "giver"), First(links, "turnIn")
        if g then Add((L["From: %s"]):format(E:EntityName("npc", g.id))) end
        if t then Add((L["Hand in to: %s"]):format(E:EntityName("npc", t.id))) end
        if (c.after or 0) > 0 then Add((L["Comes after %d quests"]):format(c.after)) end
        if (c.reward or 0) > 0 then Add((L["%d rewards"]):format(c.reward)) end
    elseif kind == "item" then
        local r = First(links, "rewardOf")
        if r then Add((L["Reward from: %s"]):format(E:EntityName("quest", r.id))) end
        local d = First(links, "droppedBy")
        if d then Add((L["Dropped by: %s"]):format(E:EntityName("npc", d.id))) end
        if (c.usedBy or 0) > 0 then Add((L["Needed for %d quests"]):format(c.usedBy)) end
        if (c.madeBy or 0) > 0 then Add((L["Made by %d recipes"]):format(c.madeBy)) end
        if (c.soldBy or 0) > 0 then Add((L["Sold by %d vendors"]):format(c.soldBy)) end
    end
    if #links > 0 then Add(Muted(L["/ag know graph target shows how it links."])) end
    return (KindWord(kind) .. ": " .. tostring(name)), lines
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local function Window()
    if EI.win then return EI.win end
    local P = E.Panels
    if not (P and P.Create and UIParent) then return nil end
    local f = P:Create({ name = "AetherGuideEntityInspector", key = "entityInspector", title = L["Inspector"], width = EI.WIDTH, height = 70,
        point = { "TOPRIGHT", UIParent, "TOPRIGHT", -260, -220 } })
    f.body = P:Text(f)
    f.body:SetPoint("TOPLEFT", 10, -28)
    f.body:SetPoint("RIGHT", -10, 0)
    f.body:SetJustifyV("TOP")
    if f.body.SetWordWrap then f.body:SetWordWrap(true) end
    if f.closeBtn then f.closeBtn:SetScript("OnClick", function() E:SetSetting("entityInspector", false) end) end
    EI.win = f
    return f
end

function EI:ShowThing(kind, id)
    local title, lines = EI.Lines(kind, id)
    self.showing = { kind = kind, id = id }
    local f = Window()
    if not f then return title, lines end
    f.title:SetText(E:ColorText("accent", title))
    f.body:SetText(table.concat(lines, "\n"))
    local h = (f.body.GetStringHeight and f.body:GetStringHeight()) or (#lines * 13)
    f:SetHeight(math.max(48, 38 + (tonumber(h) or 0)))
    f:Show()
    return title, lines
end

function EI:Hide()
    if self.win then self.win:Hide() end
    self.showing = nil
end

local function Graph() return E.EntityGraph end

-- What to show now: the NPC under the mouse, else the target, else an item
-- you pointed at lately (EI.item). Returns kind, id.
function EI.Current()
    local G = Graph()
    local npc = G and G.UnitNpc and (G.UnitNpc("mouseover") or G.UnitNpc("target"))
    if npc then return "npc", npc end
    if EI.item then return "item", EI.item end
end

function EI:Refresh(force)
    if not On() or (InCombatLockdown and InCombatLockdown()) then self:Hide(); return end
    local kind, id = EI.Current()
    if not kind then self:Hide(); return end
    local s = self.showing
    if not force and s and s.kind == kind and s.id == id and self.win and self.win:IsShown() then return end
    self:ShowThing(kind, id)
end

-- An item under the mouse (bags, tooltips): shown until the next NPC.
function EI:SawItem(link)
    if not On() then return end
    local id = tonumber(tostring(E.Plain(link) or ""):match("item:(%d+)"))
    if not id or id == self.item then return end
    self.item = id
    if not (UnitExists and (E.Plain(UnitExists("mouseover")) or E.Plain(UnitExists("target")))) then self:Refresh(true) end
end

E:OnGameEvent("UPDATE_MOUSEOVER_UNIT", "EntityInspector", function() if On() then EI.item = nil; EI:Refresh() end end)
E:OnGameEvent("PLAYER_TARGET_CHANGED", "EntityInspector", function() if On() then EI:Refresh() end end)
E:OnGameEvent("PLAYER_REGEN_DISABLED", "EntityInspector", function() EI:Hide() end)
E:OnGameEvent("PLAYER_REGEN_ENABLED", "EntityInspector", function() if On() then EI:Refresh(true) end end)
-- When the mouse leaves an NPC there's no event: look twice a second while
-- the inspector shows one, and go back to the target.
E:RegisterNavigationTask("entityInspector", 0.5, function() return On() and EI.showing ~= nil end, function()
    local kind, id = EI.Current()
    local s = EI.showing
    if not s or kind ~= s.kind or id ~= s.id then EI:Refresh() end
end)

-- Items: the game tooltip tells us when it shows one.
function EI:HookTooltip()
    if self.hooked or not GameTooltip then return end
    self.hooked = true
    local function Seen(tt)
        if not On() then return end
        local ok, _, link = pcall(tt.GetItem, tt)
        if ok and link then EI:SawItem(link) end
    end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
        pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tt) if tt == GameTooltip then Seen(tt) end end)
    elseif GameTooltip.HookScript then
        pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", Seen)
    end
end
if On() then EI:HookTooltip() end

-- /ag know inspector [on|off]
do
    local KC = E.KnowledgeCenter
    if KC and KC.Command and not KC.inspectorWrapped then
        KC.inspectorWrapped = true
        local cmd0 = KC.Command
        function KC:Command(rest)
            local word, more = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
            if (word or ""):lower() == "inspector" then
                more = more:lower()
                local on = more == "on" or (more ~= "off" and not On())
                E:SetSetting("entityInspector", on)
                if on then EI:HookTooltip() end
                E:Print(on and L["Floating inspector on: point at an NPC or target one."] or L["Floating inspector off."])
                return
            end
            return cmd0(self, rest)
        end
    end
    if KC and KC.TOOLS then
        table.insert(KC.TOOLS, math.max(1, #KC.TOOLS), { id = "inspector", title = "Floating inspector",
            detail = "What AetherGuide knows about the NPC under your mouse or your target.",
            command = "/ag know inspector", words = "inspect mouseover target tooltip npc info" })
    end
end
