-- AetherGuide/ErrorCatch.lua
-- Error report (roadmap 4.5 #95): Lua errors that come from AetherGuide's own
-- files (the engine and its route packs, every folder whose name starts with
-- AetherGuide) are saved with the step reports, so /ag report show has them
-- ready to copy and send us.
--
-- How: AetherGuide adds itself in front of the game's error handler and
-- always hands every error on to the handler that was there before (the
-- game's error window, BugSack and so on), so nothing is hidden or swallowed.
-- Errors from other add-ons are only passed on, never saved.
--   /ag report errors        the saved errors, as text to copy
--   /ag report errors clear  delete just the errors
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local EC = {}
Engine.ErrorCatch = EC
EC.MAX = 25        -- errors kept (newest), inside the step report store
EC.MAX_TEXT = 300  -- characters of each message kept

local function Now() return (time and time()) or os.time() end

-- Is this error from one of AetherGuide's files? Only the place the error
-- happened counts (the file named before the first ":<line>:"), so another
-- add-on's error that mentions us isn't taken. Also our own guarded errors,
-- which Registry.lua hands on as "AetherGuide (where): message". Pure.
function EC.IsOurs(msg)
    if type(msg) ~= "string" then return false end
    local first = msg:match("^[^\n]*") or ""
    if first:match("^AetherGuide %(") then return true end
    local where = first:match("^(.-):%d+:")
    if not where then return false end
    where = where:gsub("\\", "/")
    -- Interface/AddOns/AetherGuide/UI.lua, ...AetherGuide_Campaign/x.lua,
    -- or [string "@Interface/AddOns/AetherGuide/x.lua"].
    -- Data modules (Modules.lua) are named "@AetherGuide_NPC/Data.lua".
    if where:match("^@?AetherGuide[%w_]*/") then return true end
    return where:find("[Aa]dd[Oo]ns/AetherGuide[%w_]*/") ~= nil
end

local function Clean(s)
    local SR = Engine.StepReport
    if SR and SR.Clean then return SR.Clean(s, EC.MAX_TEXT) end
    s = tostring(s or ""):gsub("[\r\n\t|]+", " ")
    return s:sub(1, EC.MAX_TEXT)
end

-- The message without the long path in front: "UI.lua:12: attempt to ...".
function EC.Short(msg)
    local s = tostring(msg or ""):match("^[^\n]*") or ""
    s = s:gsub("^%[string \"@?([^\"]*)\"%]", "%1")
    s = s:gsub("^[^:]-[Aa]dd[Oo]ns[/\\]", "")
    return s
end

local function Store()
    local SR = Engine.StepReport
    if SR and SR.List then return SR.List() end
    return nil
end

-- The saved errors, oldest first.
function EC:List()
    local out = {}
    for _, e in ipairs(Store() or {}) do
        if e.kind == "error" then out[#out + 1] = e end
    end
    return out
end

-- Save one error (the same message again only counts up). Returns the entry.
function EC:Save(msg)
    local list = Store()
    if not list or not Engine:GetSetting("errorCatch") then return nil end
    local text = Clean(EC.Short(msg))
    if not text or text == "" then return nil end
    for i = #list, 1, -1 do
        local e = list[i]
        if e.kind == "error" and e.text == text then
            e.count = (e.count or 1) + 1
            e.last = Now()
            return e
        end
    end
    local step, idx, guide = Engine:GetActiveStep()
    local entry = {
        kind = "error", reason = "error", at = Now(), count = 1,
        version = Engine.PRODUCT_VERSION,
        guide = guide and guide.id or nil, step = idx,
        text = text,
    }
    list[#list + 1] = entry
    -- Keep the newest few errors, so they never push step reports out.
    local errors = self:List()
    local extra, i = #errors - self.MAX, 1
    while extra > 0 and i <= #list do
        if list[i].kind == "error" then table.remove(list, i); extra = extra - 1 else i = i + 1 end
    end
    local SR = Engine.StepReport
    while SR and #list > SR.MAX do table.remove(list, 1) end
    return entry
end

-- One saved error as one line for the report.
function EC.Line(e, n)
    local fmt = date or os.date
    local stamp = e.at and fmt("%Y-%m-%d %H:%M", e.at) or "?"
    local head = ("#%d %s v%s [error]"):format(n or 0, stamp, tostring(e.version or "?"))
    local parts = { head }
    if (e.count or 1) > 1 then parts[#parts + 1] = ("x%d"):format(e.count) end
    if e.guide then parts[#parts + 1] = ("%s step %s"):format(tostring(e.guide), tostring(e.step or "?")) end
    parts[#parts + 1] = tostring(e.text or "?")
    return table.concat(parts, " | ")
end

function EC:CopyText()
    local list = self:List()
    local lines = { ("AetherGuide errors (%d), v%s"):format(#list, tostring(Engine.PRODUCT_VERSION or "?")) }
    for i, e in ipairs(list) do lines[#lines + 1] = EC.Line(e, i) end
    return table.concat(lines, "\n")
end

function EC:Clear()
    local list = Store()
    if not list then return end
    for i = #list, 1, -1 do
        if list[i].kind == "error" then table.remove(list, i) end
    end
end

local told = false
local function Tell()
    if told then return end
    told = true
    local msg = Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. L["an error was saved for your report. Type /ag report errors to see it and send it to us."]
    if Engine.QuietChat then Engine.QuietChat:Say(msg) elseif print then AetherGuide.Out(msg) end
end

-- What the game calls for every Lua error. Ours are saved; every error, ours
-- or not, goes on to the handler that was there before, and its answer is
-- passed back.
function EC.Wrap(previous)
    return function(msg, ...)
        if EC.IsOurs(msg) then
            local ok, entry = pcall(EC.Save, EC, msg)
            -- Our guarded errors already told the player (Registry.lua).
            if ok and entry and entry.count == 1 and not tostring(msg):match("^AetherGuide %(") then pcall(Tell) end
        end
        if previous then return previous(msg, ...) end
    end
end

function EC:Install()
    if self.installed or not (geterrorhandler and seterrorhandler) then return false end
    local previous = geterrorhandler()
    seterrorhandler(EC.Wrap(previous))
    self.installed = true
    return true
end

Engine:RegisterSetting({
    key = "errorCatch", section = "other", default = true,
    label = "Save AetherGuide errors for reports",
    tooltip = "When one of AetherGuide's own files hits a Lua error, keep it with your step reports so /ag report errors can show it. Other add-ons' errors are never kept. Nothing is sent by itself.",
})

EC:Install()
