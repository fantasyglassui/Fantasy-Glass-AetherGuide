-- AetherGuide/TameInfo.lua
-- Hunter pet taming (roadmap, 4.0): on a hunter, a beast's tooltip says which
-- pet abilities taming it teaches ("Tame to learn: Bite 3, Dash 1"). The list
-- comes from the Dungeons and classes pack's pet guides (guide.tameables:
-- creature ID -> abilities), so it shows once one of those guides is loaded
-- (following it, or /ag tame). /ag tame names what your target teaches.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local T = {}
Engine.TameInfo = T

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function P(v) return Engine.Plain(v) end

local function IsHunter()
    return UnitClass and P(select(2, UnitClass("player"))) == "HUNTER"
end

-- Creature ID -> abilities, from every loaded guide with tameables.
local cache, rev
function T:Table()
    if cache and rev == Engine.registryRevision then return cache end
    cache, rev = {}, Engine.registryRevision
    for _, g in pairs(Engine:GetAllGuides() or {}) do
        if type(g.tameables) == "table" then
            for id, list in pairs(g.tameables) do cache[id] = list end
        end
    end
    return cache
end

function T.IdFromGUID(guid)
    guid = P(guid)
    if type(guid) ~= "string" then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    if kind == "Creature" then return tonumber(id) end
    return nil
end

function T:Line(npcId)
    local list = npcId and self:Table()[npcId]
    if type(list) ~= "table" or #list == 0 then return nil end
    return L["Tame to learn: "] .. table.concat(list, ", ")
end

local function OnUnit(tooltip, data)
    if tooltip ~= GameTooltip or not IsHunter() then return end
    local guid = P(type(data) == "table" and data.guid)
    if not guid and tooltip.GetUnit then
        local _, unit = tooltip:GetUnit()
        unit = P(unit)
        guid = unit and UnitGUID and P(UnitGUID(unit))
    end
    local line = T:Line(T.IdFromGUID(guid))
    if line then tooltip:AddLine(line, 0.4, 0.85, 1) end
end
T.OnUnit = OnUnit

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType
        and Enum.TooltipDataType.Unit then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, Engine:Guard("tame info", OnUnit))
elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetUnit", Engine:Guard("tame info", function(tt) OnUnit(tt, nil) end))
end

Engine:RegisterSlash("tame", function()
    if not next(T:Table()) then
        local faction = UnitFactionGroup and P(UnitFactionGroup("player"))
        if faction and Engine.EnsureGuideLoaded then
            Engine:EnsureGuideLoaded(("pack_dc_pets_abilities_%s"):format(faction:lower()))
        end
    end
    if not next(T:Table()) then return Say(L["the pet taming guides are in the Dungeons and classes pack."]) end
    local line = T:Line(T.IdFromGUID(UnitGUID and P(UnitGUID("target"))))
    if line then return Say(line .. ".") end
    Say(L["target a beast to see which pet abilities taming it teaches. Its tooltip says so too."])
end, L["which pet abilities taming your target teaches"])
