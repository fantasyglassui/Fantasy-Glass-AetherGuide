-- AetherGuide/BattlegroundPlans.lua
-- Battleground plans (roadmap, 4.0; Battlegrounds pack). Packs register a
-- simple plan for each battleground, by role:
--   AetherGuide:RegisterBattlegroundPlan({ name = "Warsong Gulch", instanceId = 489,
--       roles = { { role = "Everyone", text = "..." }, { role = "Healer", text = "..." } } })
-- When you enter a battleground, AetherGuide gives its plan's first line and
-- says how to see the rest; /ag plan shows the whole plan for the battleground
-- you're in (or /ag plan <battleground>, /ag plan <role>). Add-ons with
-- "## X-AetherGuide-BattlegroundPlans: 1" in their TOC are loaded for this
-- the first time you enter a battleground.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local BP = {}
Engine.BattlegroundPlans = BP
BP.plans = {}

Engine:RegisterSetting({
    key = "bgPlans", section = "party",
    label = "Battleground plans",
    tooltip = "When you enter a battleground, give its plan's first line. /ag plan shows the whole plan, by role.",
    default = true,
})

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Plain(v) return Engine.Plain(v) end
local function Norm(s) return (tostring(s or ""):lower():gsub("[^%w]", "")) end

function Engine:RegisterBattlegroundPlan(plan)
    if type(plan) ~= "table" or type(plan.name) ~= "string" or type(plan.roles) ~= "table" then return false end
    BP.plans[Norm(plan.name)] = plan
    return true
end

-- The plan for a battleground by instance id or name (a part of the name is enough).
function BP:Find(name, instanceId)
    for _, p in pairs(self.plans) do
        if instanceId and p.instanceId == instanceId then return p end
    end
    local want = Norm(name)
    if want == "" then return nil end
    if self.plans[want] then return self.plans[want] end
    for key, p in pairs(self.plans) do
        if key:find(want, 1, true) then return p end
    end
    return nil
end

-- Load the add-ons that carry plans (once).
local loaded = false
function BP:LoadPlanAddOns()
    if loaded then return end
    loaded = true
    local A = C_AddOns
    local count = A and A.GetNumAddOns and A.GetNumAddOns() or 0
    for i = 1, count do
        local ok, flag = pcall(A.GetAddOnMetadata, i, "X-AetherGuide-BattlegroundPlans")
        if ok and flag and flag ~= "" and flag ~= "0" and A.LoadAddOn then
            local okName, name = pcall(A.GetAddOnInfo, i)
            if okName and name and not (A.IsAddOnLoaded and A.IsAddOnLoaded(name)) then pcall(A.LoadAddOn, name) end
        end
    end
end

-- The battleground you're in: name, instance id (nil outside one).
function BP.Current()
    if not (IsInInstance and GetInstanceInfo) then return nil end
    local inside, kind = IsInInstance()
    if not inside or Plain(kind) ~= "pvp" then return nil end
    local name, _, _, _, _, _, _, id = GetInstanceInfo()
    return Plain(name), Plain(id)
end

function BP:Lines(plan, role)
    local out = {}
    local want = Norm(role)
    for _, r in ipairs(plan.roles) do
        if want == "" or Norm(r.role):find(want, 1, true) then out[#out + 1] = ("%s: %s"):format(r.role, r.text) end
    end
    return out
end

local function RoleNames(plan)
    local names = {}
    for _, r in ipairs(plan.roles) do names[#names + 1] = r.role end
    return table.concat(names, ", ")
end

Engine:RegisterSlash("plan", function(rest)
    rest = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    BP:LoadPlanAddOns()
    local name, id = BP.Current()
    local plan, role = nil, rest
    if rest ~= "" then
        local other = BP:Find(rest)
        if other then plan, role = other, "" end
    end
    plan = plan or BP:Find(name, id)
    if not plan then
        local names = {}
        for _, p in pairs(BP.plans) do names[#names + 1] = p.name end
        table.sort(names)
        if #names == 0 then return Say(L["no battleground plans. They come with the Battlegrounds pack."]) end
        return Say((L["which battleground? Plans: %s (/ag plan <battleground>)."]):format(table.concat(names, ", ")))
    end
    local lines = BP:Lines(plan, role)
    if #lines == 0 then return Say((L["no plan for that role. Roles: %s."]):format(RoleNames(plan))) end
    Say((L["plan for %s:"]):format(plan.name))
    for _, line in ipairs(lines) do AetherGuide.Out("  " .. line) end
end, L["a simple plan for the battleground you're in, by role (/ag plan <role> or <battleground>)"])

function BP:Announce()
    if not Engine:GetSetting("bgPlans") then return end
    local name, id = BP.Current()
    if not name then return end
    self:LoadPlanAddOns()
    local plan = self:Find(name, id)
    if not plan or not plan.roles[1] then return end
    Say((L["%s: %s /ag plan for every role (%s)."]):format(plan.name, plan.roles[1].text, RoleNames(plan)))
end

local events = AetherGuide:EventFrame("BattlegroundPlans")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", Engine:Guard("bgPlans", function()
    if C_Timer and C_Timer.After then
        C_Timer.After(2, Engine:Guard("bgPlans", function() BP:Announce() end))
    else
        BP:Announce()
    end
end))
