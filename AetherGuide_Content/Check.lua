-- AetherGuide_Content/Check.lua: the content needs AetherGuide 5.0 or newer.
local E = AetherGuide
if not E then return end
-- Each content module checks this result before registering any chunks.
E.contentCoreCompatible = type(E.RegisterModule) == "function" and (tonumber(E.ENGINE_VERSION) or 0) >= 50000
if not E.contentCoreCompatible then
    local function say()
        print("|cff66d9ffAetherGuide:|r your campaign and packs need a newer AetherGuide. Update the free AetherGuide add-on (5.0 or newer).")
    end
    if C_Timer and C_Timer.After then C_Timer.After(5, say) else say() end
end

if E.contentCoreCompatible then E.contentBuild="@project-version@" end
if E.contentCoreCompatible and E.FileCheck and E.FileCheck.build~=E.contentBuild then print("AetherGuide_Content "..E.contentBuild.." needs the matching AetherGuide folder. Update both folders together.") end
