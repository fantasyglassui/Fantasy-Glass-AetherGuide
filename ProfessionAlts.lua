-- AetherGuide/ProfessionAlts.lua
-- Professions across your characters (roadmap, 4.0):
--   * every character's bags and bank are noted account-wide (the bank when
--     you open it), so the add-on knows who holds which materials;
--   * shopping list for alts (/ag mats): what the profession guide you're on
--     still needs, what you have, what your other characters can mail you,
--     and what's left to buy or gather; /ag mats all lists every trade good
--     across all characters;
--   * profession leveling for alts: under a skill-up step, the materials your
--     other characters hold for it, so you know what to mail over first.
-- Counts are what the game showed the last time each character logged in or
-- opened the bank; mail and the auction house aren't counted.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local PD = Engine.ProfData
if not PD then return end
local call = PD.call

local PA = {}
Engine.ProfAlts = PA

local BANK_BAGS = { -1, 5, 6, 7, 8, 9, 10, 11 }

local function Key()
    local P = Engine.Packs
    return P and P.CharacterKey and P.CharacterKey() or nil
end

local function Chars()
    if not AetherGuideDB then return {} end
    AetherGuideDB.profChars = AetherGuideDB.profChars or {}
    return AetherGuideDB.profChars
end

function PA:Me()
    local key = Key()
    if not key then return nil end
    local c = Chars()[key]
    if not c then
        c = {}
        Chars()[key] = c
    end
    c.name = UnitName and UnitName("player") or c.name
    c.faction = UnitFactionGroup and UnitFactionGroup("player") or c.faction
    c.realm = GetRealmName and GetRealmName() or c.realm
    return c, key
end

---------------------------------------------------------------------------
-- Reading bags
---------------------------------------------------------------------------
local function Slots(bag)
    local C = C_Container
    return (C and C.GetContainerNumSlots and call(C.GetContainerNumSlots, bag)) or call(GetContainerNumSlots, bag) or 0
end

local function SlotItem(bag, slot)
    local C = C_Container
    if C and C.GetContainerItemInfo then
        local info = call(C.GetContainerItemInfo, bag, slot)
        if type(info) == "table" and info.itemID then return info.itemID, info.stackCount or 1 end
        return nil
    end
    if GetContainerItemInfo and GetContainerItemLink then
        local _, count = call(GetContainerItemInfo, bag, slot)
        local link = call(GetContainerItemLink, bag, slot)
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id then return id, count or 1 end
    end
end

function PA.ReadBags(list)
    local out = {}
    for _, bag in ipairs(list) do
        for slot = 1, Slots(bag) do
            local id, n = SlotItem(bag, slot)
            if id then out[id] = (out[id] or 0) + (tonumber(n) or 1) end
        end
    end
    return out
end

function PA:SaveBags()
    local c = self:Me()
    if not c then return end
    c.bags, c.time = PA.ReadBags({ 0, 1, 2, 3, 4 }), PD.Now()
end

function PA:SaveBank()
    local c = self:Me()
    if not c then return end
    c.bank, c.bankTime = PA.ReadBags(BANK_BAGS), PD.Now()
end

---------------------------------------------------------------------------
-- Who has what (pure on the saved table)
---------------------------------------------------------------------------
-- { {key, name, n} } of the other characters on this realm and faction holding the item.
function PA.Holders(chars, me, itemId)
    local mine = chars[me] or {}
    local out = {}
    for key, c in pairs(chars) do
        if key ~= me and (not mine.realm or c.realm == mine.realm) and (not mine.faction or c.faction == mine.faction) then
            local n = ((c.bags or {})[itemId] or 0) + ((c.bank or {})[itemId] or 0)
            if n > 0 then out[#out + 1] = { key = key, name = c.name or key, n = n } end
        end
    end
    table.sort(out, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
    return out
end

function PA:HaveHere(itemId)
    local get = C_Item and C_Item.GetItemCount or GetItemCount
    local n = get and call(get, itemId, true)
    if type(n) == "number" then return n end
    local c = self:Me()
    if not c then return nil end
    return ((c.bags or {})[itemId] or 0) + ((c.bank or {})[itemId] or 0)
end

function PA:OthersText(itemId)
    local _, me = self:Me()
    local h = PA.Holders(Chars(), me, itemId)
    if #h == 0 then return nil end
    local parts = {}
    for i, v in ipairs(h) do
        if i > 3 then break end
        parts[#parts + 1] = ("%s %d"):format(v.name, v.n)
    end
    return (L["on your other characters: %s"]):format(table.concat(parts, ", "))
end

---------------------------------------------------------------------------
-- What the guide still needs
---------------------------------------------------------------------------
-- Materials for the skill-up steps from idx on: at least one craft per skill
-- point (an orange recipe gives one point each time; others may give none).
-- Returns { {id, need, order} } in the order the guide needs them.
function PA.GuideNeeds(guide, idx, skillNow, reagentsFor)
    local need, order, list = {}, {}, {}
    local from = skillNow or 0
    for i = idx or 1, #(guide and guide.steps or {}) do
        local s = guide.steps[i]
        if s.action == "SKILL_TARGET" and s.recipeId and s.skillTarget and s.skillTarget > from then
            local crafts = s.skillTarget - from
            local items = reagentsFor(s.recipeId)
            for _, v in ipairs(items or {}) do
                if not need[v.id] then order[#order + 1] = v.id end
                need[v.id] = (need[v.id] or 0) + v.count * crafts
            end
            from = s.skillTarget
        end
    end
    for _, id in ipairs(order) do list[#list + 1] = { id = id, need = need[id] } end
    return list
end

local function Reagents(spell) return (PD:Reagents(spell, nil)) end

function PA:ShoppingRows(guide, idx)
    local rows = {}
    local skill
    for i = idx or 1, #(guide and guide.steps or {}) do
        local s = guide.steps[i]
        if s.skillName then
            skill = Engine.Adaptive and Engine.Adaptive:Skill(s.skillName)
            break
        end
    end
    local _, me = self:Me()
    local needs = PA.GuideNeeds(guide, idx, skill, Reagents)
    if #needs == 0 then return rows end
    rows[#rows + 1] = { text = AetherGuide:ThemeText("|cffffd966") .. (L["%s: materials still to come (at least one craft per skill point)"]):format(guide.title) .. "|r" }
    -- 9.0: where to buy each (BuyList.lua): a vendor, or the Auction House
    -- with the last price you saw.
    local BL, places = Engine.BuyList, {}
    if BL and BL.Places then
        local entries = {}
        for _, v in ipairs(needs) do entries[#entries + 1] = { item = v.id, need = v.need, have = self:HaveHere(v.id) or 0 } end
        places = BL.Places(entries)
    end
    for _, v in ipairs(needs) do
        local have = self:HaveHere(v.id) or 0
        local short = math.max(0, v.need - have)
        local text = (L["%s: need %d, have %d"]):format(PD:ItemName(v.id), v.need, have)
        local tip
        if short > 0 then
            local h = PA.Holders(Chars(), me, v.id)
            local mail = {}
            for _, x in ipairs(h) do mail[#mail + 1] = ("%s %d"):format(x.name, x.n) end
            if #mail > 0 then text = text .. " · " .. (L["mail from %s"]):format(table.concat(mail, ", ")) end
            local src = PD:Source(v.id)
            if src then tip = src end
            local P = Engine.ProfMarket
            local price = P and P:Price(v.id)
            if price then text = text .. " · " .. (L["about %s each (seen)"]):format(P.Money(price)) end
            if places[v.id] then text = text .. " · " .. BL.PlaceText(places[v.id]) end
        else
            text = AetherGuide:ThemeText("|cff99aabb") .. text .. "|r"
        end
        rows[#rows + 1] = { text = "  " .. text, tooltip = tip }
    end
    return rows
end

-- Every trade good and reagent across your characters (realm and faction).
function PA:AllRows()
    local rows, totals, who = {}, {}, {}
    local mine = select(1, self:Me()) or {}
    for key, c in pairs(Chars()) do
        if (not mine.realm or c.realm == mine.realm) and (not mine.faction or c.faction == mine.faction) then
            for _, part in ipairs({ c.bags or {}, c.bank or {} }) do
                for id, n in pairs(part) do
                    if PD.data.sources[id] or PD.data.itemNames[id] then
                        totals[id] = (totals[id] or 0) + n
                        who[id] = who[id] or {}
                        who[id][c.name or key] = (who[id][c.name or key] or 0) + n
                    end
                end
            end
        end
    end
    local ids = {}
    for id in pairs(totals) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b) return PD:ItemName(a) < PD:ItemName(b) end)
    for _, id in ipairs(ids) do
        local parts = {}
        for name, n in pairs(who[id]) do parts[#parts + 1] = ("%s %d"):format(name, n) end
        table.sort(parts)
        rows[#rows + 1] = { text = ("%s: %d (%s)"):format(PD:ItemName(id), totals[id], table.concat(parts, ", ")) }
    end
    if #rows == 0 then rows[1] = { text = L["No materials noted yet. Log in on each character (and open the bank) once."] } end
    return rows
end

---------------------------------------------------------------------------
-- The line under a skill-up step: what to mail over first
---------------------------------------------------------------------------
function PA:AltLine(step)
    if not (step and step.action == "SKILL_TARGET" and step.recipeId) then return nil end
    local items = Reagents(step.recipeId)
    if not items then return nil end
    local _, me = self:Me()
    local parts = {}
    for _, v in ipairs(items) do
        local h = PA.Holders(Chars(), me, v.id)
        if #h > 0 then
            local n = 0
            for _, x in ipairs(h) do n = n + x.n end
            parts[#parts + 1] = ("%s %d (%s)"):format(PD:ItemName(v.id), n, h[1].name)
        end
    end
    if #parts == 0 then return nil end
    return AetherGuide:ThemeText("|cffbfe4ff") .. (L["Mail over first: %s. /ag mats has the full list."]):format(table.concat(parts, ", ")) .. "|r"
end

Engine:RegisterNoteLine("profAlts", function(step) return PA:AltLine(step) end, 15)

---------------------------------------------------------------------------
-- Window and command
---------------------------------------------------------------------------
local panel
function PA:Show(rows, title)
    local ok = Engine.Panels and Engine.ApplyGlassStyle and pcall(function()
        if not panel then
            local P = Engine.Panels
            panel = P:Create({ name = "AetherGuideProfAltsPanel", key = "profalts", title = title, width = 560, height = 360 })
            panel.list = P:List(panel, 17, 18)
            panel.list:SetPoint("TOPLEFT", 6, -30)
            panel.list:SetPoint("RIGHT", -6, 0)
            panel.list:SetHeight(17 * 18)
        end
        if panel.title and panel.title.SetText then panel.title:SetText(title) end
        panel.list:SetItems(rows)
        panel:Show()
    end)
    if not ok then
        AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. title)
        for _, r in ipairs(rows) do AetherGuide.Out("  " .. (r.text or "")) end
    end
end

Engine:RegisterSlash("mats", function(rest)
    PA:SaveBags()
    PD:Ensure()
    if (rest or ""):lower():match("^all") then
        return PA:Show(PA:AllRows(), L["Materials on all your characters"])
    end
    local _, idx, guide = Engine:GetActiveStep()
    local rows = guide and PA:ShoppingRows(guide, idx) or {}
    if #rows == 0 then
        rows[1] = { text = L["Pick a crafting guide (Professions pack) to see its shopping list. /ag mats all lists every material your characters hold."] }
    end
    PA:Show(rows, L["Shopping list"])
end, L["shopping list for your profession guide, with what your other characters can mail you (/ag mats all: every material)"])

local events = AetherGuide:EventFrame("ProfessionAlts")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "PLAYERBANKSLOTS_CHANGED", "PLAYER_LOGOUT" }) do
    AetherGuide.SafeRegister(events, e)
end
events:SetScript("OnEvent", Engine:Guard("profalts", function(_, event)
    if event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" then PA.atBank = true; PA:SaveBank() end
    PA:SaveBags()
end))
