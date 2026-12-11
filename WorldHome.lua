-- AetherGuide/WorldHome.lua
-- 7.0 world intelligence in the dashboard and the side panel.
--  * Dashboard: a "World" row on the home (a panel you can hide or move
--    under Dashboard panels): your regional completion, passport, world
--    feats, the next place worth exploring, a world event on now, the town
--    you're in and the lie of the land here. Each chip's tip says more; a
--    click runs its /ag command.
--  * Side panel: in a town, a Services here button (the settlement
--    directory); when exploring, Discover, Passport and Terrain buttons.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local WH = {}
E.WorldHome = WH

local function WI() return E.World end

function WH.Items()
    local out = {}
    local W = WI()
    if not W then return out end
    local function Chip(text, word, rest, title, lines)
        out[#out + 1] = { text = text, click = function() W.Run(word, rest) end,
            tip = function()
                local l = {}
                for _, t in ipairs(lines or {}) do l[#l + 1] = { text = t } end
                l[#l + 1] = { text = "/ag " .. word .. (rest and rest ~= "" and (" " .. rest) or ""), color = "muted" }
                return title, l
            end }
    end

    -- Regional completion (only with the NPC data in: never loads it by itself).
    local RG = E.Regions
    if RG and W.NpcData(false) then
        local ok, all = pcall(RG.Overall, RG)
        if ok and all and all.zones > 0 then
            local lines = { (L["%d of %d zones mastered."]):format(all.mastered, all.zones), RG.PartsText(all.parts) }
            local by = RG.Rollup(RG:Rows(), function(r) return r.cont end)
            local conts = {}
            for c in pairs(by) do if c ~= 0 then conts[#conts + 1] = c end end
            table.sort(conts, function(a, b) return by[a].share > by[b].share end)
            for i = 1, math.min(4, #conts) do
                lines[#lines + 1] = ("%s: %d%% %s"):format(W.ZoneName(conts[i]), RG.Pct(by[conts[i]].share, 1), RG.Bar(by[conts[i]].share))
            end
            Chip((L["World %d%%"]):format(RG.Pct(all.share, 1)), "regions", nil, L["Regional completion"], lines)
        end
    end

    -- The passport.
    local PP = E.Passport
    if PP then
        local n = #PP:Stamps()
        if PP.On() or n > 0 then
            Chip((L["Passport: %d"]):format(n), "passport", nil, L["Exploration passport"],
                { PP.On() and L["Zones, towns and world secrets are stamped as you visit them."] or L["Off: /ag passport on starts it again."] })
        end
    end

    -- World feats.
    local WF = E.WorldFeats
    if WF then
        local ok, facts = pcall(WF.Facts, WF)
        if ok then
            local progress = WF.Progress(facts, WF:Earned())
            local done = 0
            for _, p in ipairs(progress) do if p.done then done = done + 1 end end
            local close = WF.Closest(progress, 1)[1]
            local lines = { (L["%d of %d feats."]):format(done, #progress) }
            if close then lines[#lines + 1] = (L["Next: %s, %d/%d."]):format(close.feat.name, close.have, close.need) end
            Chip((L["Feats %d/%d"]):format(done, #progress), "worldfeats", nil, L["World feats"], lines)
        end
    end

    -- Where to explore next (cached for a while by WorldDiscover).
    local WD = E.WorldDiscover
    if WD then
        local ok, best = pcall(WD.Best, WD, 1)
        local r = ok and best and best[1]
        if r then
            Chip((L["Explore: %s"]):format(W.ZoneName(r.map)), "discover", nil, L["Worth exploring next"], { r.why })
        end
    end

    -- A world event on now with a guide.
    local WE = E.WorldEventIntel
    if WE then
        local ok, list = pcall(WE.List, WE)
        local cal = ok and WE:Calendar() or {}
        for _, e in ipairs(ok and list or {}) do
            local c = WE.CalendarFor(e.title, cal)
            if c and c.on then
                Chip(e.title, "events", "about " .. e.title, L["World event on now"], { WE.StatusText(c) })
                break
            end
        end
    end

    -- The town you're in.
    local ST = E.Settlements
    if ST then
        local ok, t, _, inside = pcall(ST.Current, ST)
        if ok and t and inside then
            Chip(ST.Name(t), "directory", nil, L["Settlement directory"], ST.SummaryLines(t))
        end
    end

    -- The lie of the land here.
    local EN = E.Environment
    local map = E.Discovery and E.Discovery:CurrentZone()
    if EN and map then
        local ok, line = pcall(EN.ZoneLine, EN, map)
        if ok and line then Chip(L["Terrain here"], "terrain", nil, L["Environmental intelligence"], { line }) end
    end
    return out
end

local Dash = E.Dashboard
if Dash and Dash.AddHomeSection then
    Dash:AddHomeSection({ id = "world", order = 56.5, head = L["World"], items = WH.Items })
end

local SP = E.SidePanel
if SP and SP.AddRows then
    SP:AddRows(function(context)
        local rows = {}
        if context == "exploring" then
            rows[#rows + 1] = { word = "discover", label = L["Where next"] }
            rows[#rows + 1] = { word = "terrain", label = L["Terrain here"] }
            if E.Passport and E.Passport.On() then rows[#rows + 1] = { word = "passport", label = L["Passport"] } end
        end
        if context == "questing" or context == "traveling" or context == "exploring" then
            local ST = E.Settlements
            local ok, t, _, inside = pcall(function() return ST and ST:Current() end)
            if ok and t and inside then rows[#rows + 1] = { word = "directory", label = L["Services here"] } end
        end
        return #rows > 0 and rows or nil
    end)
end
