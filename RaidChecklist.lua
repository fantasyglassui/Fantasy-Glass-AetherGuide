-- AetherGuide/RaidChecklist.lua
-- Raid role checklists (4.5, Endgame pack). A raid walkthrough boss may carry
-- checklist = { all = { ... }, tank = { ... }, healer = { ... }, damage = { ... } }:
-- short things to do or have ready before the pull. You tick them off in the
-- list; under the walkthrough's step you see how many of your role's lines for
-- the next boss are ticked, and on a ready check the ones still open are said
-- in chat. Ticks are per character and last until the boss dies or a few
-- hours pass (the next raid night starts clean).
--   /ag raidcheck            the next boss's checklist for your role
--   /ag raidcheck reset      untick everything
-- Your role: /ag endgame role (melee and caster count as damage); with none
-- set, every role's lines are shown.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local RC = {}
Engine.RaidChecklist = RC
RC.KEEP = 6 * 3600 -- seconds a tick lasts

Engine:RegisterSetting({
    key = "raidChecklist", section = "party", default = true,
    label = "Raid role checklist",
    tooltip = "Under a raid walkthrough's step, how much of your role's checklist for the next boss you've ticked, and a reminder of the rest on a ready check (/ag raidcheck).",
})

local function On() return Engine:GetSetting("raidChecklist") ~= false end
local function Now() return (time and time()) or os.time() end
local ROLE_LABEL = { tank = "tank", healer = "healer", damage = "damage" }

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------

-- The lines for a role: { { key, text, role } }. role nil: every role's lines.
function RC.Lines(checklist, role)
    local out = {}
    if type(checklist) ~= "table" then return out end
    local function add(k)
        for i, text in ipairs(checklist[k] or {}) do
            out[#out + 1] = { key = k .. i, text = text, role = k ~= "all" and k or nil }
        end
    end
    add("all")
    if role then add(role) else add("tank"); add("healer"); add("damage") end
    return out
end

-- Ticked lines still in force: ticks is { [key] = time }.
function RC.Count(lines, ticks, now)
    local done = 0
    for _, l in ipairs(lines) do
        local at = ticks and ticks[l.key]
        if at and (now - at) < RC.KEEP then done = done + 1 end
    end
    return done, #lines
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
local function Store()
    if not AetherGuideCharDB then return {} end
    AetherGuideCharDB.raidChecklist = AetherGuideCharDB.raidChecklist or {}
    return AetherGuideCharDB.raidChecklist
end

function RC:Ticks(npcId)
    local s = Store()
    s[npcId] = s[npcId] or {}
    return s[npcId]
end

function RC:Toggle(npcId, key)
    local t = self:Ticks(npcId)
    if t[key] and Now() - t[key] < RC.KEEP then t[key] = nil else t[key] = Now() end
end

function RC:Reset()
    if AetherGuideCharDB then AetherGuideCharDB.raidChecklist = {} end
end

function RC:Role()
    return Engine.RaidTactics and Engine.RaidTactics:Role() or nil
end

-- The raid walkthrough you're on, or the one for the raid you're in.
function RC:Guide()
    local g = Engine.GetActiveGuide and Engine:GetActiveGuide()
    if g and g.kind == "walkthrough" and type(g.bosses) == "table" then return g end
    local WT = Engine.Walkthrough
    if WT and WT.CurrentInstance then
        local inside, iid, mapId = WT:CurrentInstance()
        if inside then
            local found = WT:FindFor(iid, mapId)
            if found and type(found.bosses) == "table" then return found end
        end
    end
end

function RC:NextBoss(g)
    if Engine.RaidTactics then return Engine.RaidTactics:NextBoss(g) end
    return g and g.bosses and g.bosses[1], 1
end

function RC:Status(g, boss)
    boss = boss or (g and self:NextBoss(g))
    if type(boss) ~= "table" or type(boss.checklist) ~= "table" then return nil end
    local lines = RC.Lines(boss.checklist, self:Role())
    local done, total = RC.Count(lines, self:Ticks(boss.npcId or boss.name), Now())
    return boss, lines, done, total
end

Engine:RegisterNoteLine("raidChecklist", function(step, guide)
    if not On() or type(guide) ~= "table" or guide.kind ~= "walkthrough" then return nil end
    local own = step and step.action == "BOSS" and step.bossIndex and guide.bosses and guide.bosses[step.bossIndex]
    local boss, _, done, total = RC:Status(guide, own)
    if not boss or total == 0 then return nil end
    return AetherGuide:ThemeText((L["|cffffd966Checklist for %s:|r %d of %d ticked (/ag raidcheck)"]):format(boss.name or "?", done, total))
end, 12)

function RC:Items()
    local g = self:Guide()
    local boss, lines = self:Status(g)
    if not boss then return { { text = L["No raid boss checklist here: open a raid walkthrough or go into the raid."] } } end
    local ticks = self:Ticks(boss.npcId or boss.name)
    local items = { { text = AetherGuide:ThemeText("|cffffd966") .. (L["%s: click a line to tick it."]):format(boss.name or "?") .. "|r" } }
    for _, l in ipairs(lines) do
        local on = ticks[l.key] and Now() - ticks[l.key] < RC.KEEP
        local who = l.role and ("(" .. L[ROLE_LABEL[l.role]] .. ") ") or ""
        items[#items + 1] = { text = (on and "[x] " or "[ ] ") .. who .. l.text,
            onClick = function() RC:Toggle(boss.npcId or boss.name, l.key); RC:Show() end }
    end
    if not self:Role() then items[#items + 1] = { text = L["Set your role with /ag endgame role tank, healer, melee or caster to see tactics for it."] } end
    return items
end

function RC:Show()
    local items = self:Items()
    if Engine.Social and Engine.Social.ShowList then return Engine.Social:ShowList("RaidChecklist", L["Raid role checklist"], items) end
    for _, it in ipairs(items) do AetherGuide.Out(it.text) end
end

-- On a ready check, say what's still open.
function RC:ReadyCheck()
    if not On() then return end
    local boss, lines = self:Status(self:Guide())
    if not boss then return end
    local ticks, open = self:Ticks(boss.npcId or boss.name), {}
    for _, l in ipairs(lines) do
        if not (ticks[l.key] and Now() - ticks[l.key] < RC.KEEP) then open[#open + 1] = l.text end
    end
    if #open == 0 then return end
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. (L["before %s: %s"]):format(boss.name or "?", table.concat(open, "; ")))
    return open
end

Engine:RegisterSlash("raidcheck", function(rest)
    if (rest or ""):match("^%s*reset") then RC:Reset(); return AetherGuide.Out(L["AetherGuide: raid checklist cleared."]) end
    if Engine.LoadEndgame then pcall(Engine.LoadEndgame, Engine) end
    RC:Show()
end, L["your role's checklist for the next raid boss (/ag raidcheck [reset])"])

local frame = AetherGuide:EventFrame("RaidChecklist")
RC.frame = frame
AetherGuide.SafeRegister(frame, "READY_CHECK")
frame:SetScript("OnEvent", Engine:Guard("raidChecklist", function() RC:ReadyCheck() end))
--@L "damage"
