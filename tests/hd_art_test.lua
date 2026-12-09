-- High-resolution art (Theme.lua, Art/Round*HD.tga). Run from the repo root: lua5.1 tests/hd_art_test.lua
local H = dofile("tests/harness.lua")({})
local test, eq, Engine = H.test, H.eq, H.Engine
print("High-resolution art tests")

local function Frame()
    local f = { textures = {}, w = 200, h = 40 }
    function f:CreateTexture()
        local t = {}
        function t:SetTexture(p) self.path = p end
        function t:SetTexCoord() end
        function t:ClearAllPoints() end
        function t:SetPoint() end
        function t:SetSize() end
        function t:SetVertexColor() end
        f.textures[#f.textures + 1] = t
        return t
    end
    function f:GetWidth() return self.w end
    function f:GetHeight() return self.h end
    function f:HookScript() end
    return f
end

local function pathsFor(height)
    Engine.roundArtSuffix = nil
    GetPhysicalScreenSize = height and function() return height * 16 / 9, height end or nil
    local f = Engine.RoundGlass(Frame(), 8)
    return f.textures[1].path
end

test("1080p screens use the standard art", function()
    eq(pathsFor(1080), "Interface\\AddOns\\AetherGuide\\Art\\RoundEdge", "edge")
end)

test("1440p and 4K screens use the sharper art", function()
    eq(pathsFor(1440), "Interface\\AddOns\\AetherGuide\\Art\\RoundEdgeHD", "1440p")
    eq(pathsFor(2160), "Interface\\AddOns\\AetherGuide\\Art\\RoundEdgeHD", "4K")
end)

test("no screen size known: the standard art", function()
    eq(pathsFor(nil), "Interface\\AddOns\\AetherGuide\\Art\\RoundEdge", "unknown")
end)

test("the sharper files are there, twice the size, same layout", function()
    for _, name in ipairs({ "RoundEdge", "RoundFill" }) do
        local small = assert(io.open("Art/" .. name .. ".tga", "rb")):read("*a")
        local big = assert(io.open("Art/" .. name .. "HD.tga", "rb")):read("*a")
        eq(big:byte(3), small:byte(3), name .. " same kind of TGA")
        eq(big:byte(13) + big:byte(14) * 256, 256, name .. " width")
        eq(big:byte(17), 32, name .. " 32-bit with alpha")
        eq(#big, 18 + 256 * 256 * 4 + (#small - 18 - 128 * 128 * 4), name .. " uncompressed")
    end
end)

H.done()
