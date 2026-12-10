-- Writes what the website's Help pages list from the add-on itself: every
-- /ag command by topic with its help line, and every setting by section with
-- its tooltip. English only. Run from the repo root:
--   lua5.1 site-src/help/dump.lua > site-src/help/reference.json
local real_print = print
print = function() end
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())
UI.login()
print = real_print

local function plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("||", "|")) end
local function q(s)
    s = plain(s):gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\t", " ")
    return '"' .. s .. '"'
end

local out = { '{"commands": [' }
local Help = Engine.SlashHelp
local topics = Help:Topics(true)
for ti, t in ipairs(topics) do
    local cmds = {}
    for _, w in ipairs(t.words) do cmds[#cmds + 1] = '{"word": ' .. q(w) .. ', "text": ' .. q(Help:Line(w) or "") .. "}" end
    out[#out + 1] = '  {"id": ' .. q(t.id) .. ', "label": ' .. q(t.label) .. ', "commands": [' .. table.concat(cmds, ", ") .. "]}" .. (ti < #topics and "," or "")
end
out[#out + 1] = '], "settings": ['
local secs = Engine.SETTING_SECTIONS or {}
local bySec = {}
for _, def in ipairs(Engine.settingDefs) do
    if def.label and not def.hidden then
        local s = Engine:GetSettingSection(def)
        bySec[s] = bySec[s] or {}
        table.insert(bySec[s], def)
    end
end
local first = true
for _, s in ipairs(secs) do
    local defs = bySec[s.id]
    if defs and #defs > 0 then
        local items = {}
        for _, d in ipairs(defs) do
            items[#items + 1] = '{"key": ' .. q(d.key) .. ', "label": ' .. q(d.label) .. ', "text": ' .. q(d.tooltip or d.desc or "") .. "}"
        end
        out[#out + 1] = (first and "  " or "  ,") .. '{"id": ' .. q(s.id) .. ', "label": ' .. q(s.label) .. ', "settings": [' .. table.concat(items, ", ") .. "]}"
        first = false
    end
end
out[#out + 1] = "]}"
io.write(table.concat(out, "\n"), "\n")
