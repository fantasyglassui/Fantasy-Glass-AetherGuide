-- Pure search/text helpers, independent of dashboard frames.
local Engine=AetherGuide
local H={}
Engine.DashboardText=H
function H.HasAll(text, words)
    for _, w in ipairs(words) do
        if not text:find(w, 1, true) then return false end
    end
    return true
end
function H.Words(query)
    if Engine.Search and Engine.Search.Words then return Engine.Search.Words(query) end
    local words = {}
    for w in tostring(query or ""):lower():gmatch("%S+") do words[#words + 1] = w end
    return words
end

-- A step's words, shortened to n letters.
function H.Short(text, n)
    text = tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s+", " ")
    if #text > n then text = text:sub(1, n - 3):gsub("%s+%S*$", "") .. "..." end
    return text
end
