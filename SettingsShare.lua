-- AetherGuide/SettingsShare.lua
-- Settings backup and sharing (roadmap, 4.0): your settings and tracker look
-- as one line of text to keep or give to a friend.
--   /ag settings export        the text, ready to copy
--   /ag settings import <text> takes settings from a text (then /reload)
-- Only settings AetherGuide knows are taken; anything else in the text is
-- ignored, so a text can't set arbitrary saved data.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SS = {}
Engine.SettingsShare = SS

SS.PREFIX = "AGS1:"
-- Tracker look keys copied with the settings (AetherGuideDB.glass).
SS.LOOK_KEYS = { "themeKey", "bgAlpha", "bgColor", "borderColor", "scale" }

---------------------------------------------------------------------------
-- A tiny, strict text format: key=value;key=value
--   b1 / b0     true / false
--   n<number>
--   s<text>     with \ ; = escaped as \\ \; \e
--   c<r>,<g>,<b>[,<a>]  a color
---------------------------------------------------------------------------
local function Esc(t) return (t:gsub("\\", "\\\\"):gsub(";", "\\;"):gsub("=", "\\e")) end
local function Unesc(t) return (t:gsub("\\(.)", function(c) return c == "e" and "=" or c end)) end

function SS.EncodeValue(v)
    local kind = type(v)
    if kind == "boolean" then return v and "b1" or "b0" end
    if kind == "number" then return "n" .. tostring(v) end
    if kind == "string" then return "s" .. Esc(v) end
    if kind == "table" and #v >= 3 and #v <= 4 then
        local parts = {}
        for i = 1, #v do
            if type(v[i]) ~= "number" then return nil end
            parts[i] = ("%.3f"):format(v[i]):gsub("0+$", ""):gsub("%.$", "")
        end
        return "c" .. table.concat(parts, ",")
    end
    return nil
end

function SS.DecodeValue(t)
    local tag, rest = t:sub(1, 1), t:sub(2)
    if tag == "b" then if rest == "1" then return true elseif rest == "0" then return false end; return nil end
    if tag == "n" then local n=tonumber(rest); if n and n==n and math.abs(n)<math.huge then return n end; return nil end
    if tag == "s" then return Unesc(rest) end
    if tag == "c" then
        local out = {}
        if rest:find(",,",1,true) or rest:sub(1,1)=="," or rest:sub(-1)=="," then return nil end
        for n in rest:gmatch("[^,]+") do local v=tonumber(n); if not v or v~=v or v<0 or v>1 then return nil end; out[#out + 1] = v end
        if #out >= 3 and #out <= 4 then return out end
    end
    return nil
end

-- Split on unescaped ; then on the first unescaped =.
local function Split(text, sep)
    local out, cur, i = {}, {}, 1
    while i <= #text do
        local c = text:sub(i, i)
        if c == "\\" then cur[#cur + 1] = text:sub(i, i + 1); i = i + 2
        elseif c == sep then out[#out + 1] = table.concat(cur); cur = {}; i = i + 1
        else cur[#cur + 1] = c; i = i + 1 end
    end
    out[#out + 1] = table.concat(cur)
    return out
end

-- settings, look -> text. Pure.
function SS.Encode(settings, look)
    local parts = {}
    local keys = {}
    for k in pairs(settings) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local v = SS.EncodeValue(settings[k])
        if v then parts[#parts + 1] = Esc(k) .. "=" .. v end
    end
    local lk = {}
    for k in pairs(look or {}) do lk[#lk + 1] = k end
    table.sort(lk)
    for _, k in ipairs(lk) do
        local v = SS.EncodeValue(look[k])
        if v then parts[#parts + 1] = "look." .. Esc(k) .. "=" .. v end
    end
    return SS.PREFIX .. table.concat(parts, ";")
end

-- text -> settings, look (only the allowed keys), or nil and a reason. Pure.
function SS.Decode(text, allowed, lookAllowed)
    if type(text) ~= "string" then return nil, "empty" end
    if #text > 65536 then return nil, "too large" end
    allowed, lookAllowed = allowed or {}, lookAllowed or {}
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if text:sub(1, #SS.PREFIX) ~= SS.PREFIX then return nil, "prefix" end
    local settings, look, n = {}, {}, 0
    for _, pair in ipairs(Split(text:sub(#SS.PREFIX + 1), ";")) do
        local kv = Split(pair, "=")
        if #kv == 2 then
            local key, value = Unesc(kv[1]), SS.DecodeValue(kv[2])
            local lookKey = key:match("^look%.(.+)$")
            if value ~= nil then
                if lookKey and lookAllowed[lookKey] then look[lookKey] = value; n = n + 1
                elseif not lookKey and allowed[key] then settings[key] = value; n = n + 1 end
            end
        end
    end
    if n == 0 then return nil, "nothing" end
    return settings, look
end

---------------------------------------------------------------------------
-- With the add-on's own settings
---------------------------------------------------------------------------
function SS:Allowed()
    local allowed, look = {}, {}
    for _, def in ipairs(Engine.settingDefs or {}) do allowed[def.key] = true end
    for _, k in ipairs(self.LOOK_KEYS) do look[k] = true end
    return allowed, look
end

function SS:Export()
    local settings = {}
    for _, def in ipairs(Engine.settingDefs or {}) do
        local v = AetherGuideDB and AetherGuideDB[def.key]
        if v ~= nil and v ~= def.default then settings[def.key] = v end
    end
    local look = {}
    local g = AetherGuideDB and AetherGuideDB.glass
    for _, k in ipairs(self.LOOK_KEYS) do if type(g) == "table" and g[k] ~= nil then look[k] = g[k] end end
    return SS.Encode(settings, look)
end

function SS:Import(text)
    local allowed, lookAllowed = self:Allowed()
    local settings, look = SS.Decode(text, allowed, lookAllowed)
    if not settings then return false, look end
    local n = 0
    for _, def in ipairs(Engine.settingDefs or {}) do
        local v=settings[def.key]
        if v~=nil and (def.default==nil or type(v)==type(def.default)) then
            local valid=true
            if def.choices then valid=false; for _,c in ipairs(def.choices) do if c.value==v then valid=true; break end end end
            if valid then Engine:SetSetting(def.key,v); n=n+1 end
        end
    end
    if next(look) and AetherGuideDB then
        AetherGuideDB.glass = type(AetherGuideDB.glass) == "table" and AetherGuideDB.glass or {}
        for k, v in pairs(look) do
            local valid=(k=="themeKey" and type(v)=="string") or ((k=="bgColor" or k=="borderColor") and type(v)=="table") or (k=="bgAlpha" and type(v)=="number" and v>=0 and v<=1) or (k=="scale" and type(v)=="number" and v>=0.75 and v<=1.35)
            if valid then AetherGuideDB.glass[k]=v; n=n+1 end
        end
    end
    return n>0, n
end

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

-- /ag settings export | import <text>: CharacterSettings.lua's /ag settings
-- hands these two words here.
function SS:Command(word, more)
    if word == "export" then
        local text = self:Export()
        if Engine.OpenCopyText then Engine.OpenCopyText(L["Your AetherGuide settings"], text)
        else Say(text) end
        return true
    elseif word == "import" then
        local ok, n = self:Import(more)
        if ok then Say((L["took %d settings from the text. Type /reload to see them all."]):format(n))
        else Say(L["that text doesn't hold AetherGuide settings. Copy it again from /ag settings export."]) end
        return true
    end
    return false
end
