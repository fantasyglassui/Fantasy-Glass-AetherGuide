-- A grant applies only to one purpose and audience in this session.
-- Saved preferences can restrict it further. They cannot create a grant.
local E = AetherGuide
local policy, grants = {}, {}
E.SharingConsent = policy
local supported = {PARTY=true,RAID=true,INSTANCE_CHAT=true,GUILD=true,WHISPER=true}

local function key(kind,channel,target)
    if not supported[channel] or type(kind)~="string" or not kind:match("^%w+$") then return end
    if channel=="WHISPER" then
        if type(target)~="string" or target=="" then return end
    elseif target~=nil then return end
    return kind.."/"..channel.."/"..(target or "")
end

function policy:Check(kind,channel,target,payload)
    if not E.saveBlocked and kind=="GA" and type(payload)=="string" and payload:match("^2%^[JBNDZ]%^") then
        local p=E.ConnectedTrip and E.ConnectedTrip.partner
        if p and p.Ticket and channel=="PARTY" and target==nil then return p:Ticket(payload) end
        return
    end
    local k=key(kind,channel,target)
    if k and not E.saveBlocked then return grants[k] end
end

-- Called only after a local choice. No grants are issued by default in this preview.
function policy:Set(kind,channel,target,allow)
    local k=key(kind,channel,target)
    if not k or E.saveBlocked then return false end
    -- Distinct token per grant so re-enabling never revives an old queued send.
    grants[k]=allow==true and {} or nil
    return true
end

local function clear() grants={} end
E:OnGameEvent("GROUP_ROSTER_UPDATE","sharing consent",clear)
E:OnGameEvent("PLAYER_GUILD_UPDATE","sharing consent",clear)
E:OnGameEvent("PLAYER_LOGOUT","sharing consent",clear)
