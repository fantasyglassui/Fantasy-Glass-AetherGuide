-- One optional action. A trip, encounter or unresolved meeting always wins.
local E=AetherGuide
local T=E.ConnectedTrip
local F={}
T.focus=F

function F:Rows(row,open)
    local P,S,B=T.partner,T.safety,T.boss
    local function trip() open("trip") end
    local p=P:Check() and P.plan
    local state=p and P:Status()
    local cue=B.phase and B:Line(B.phase.g)
    if S.hold then row("Hold   /   "..S.hold,trip)
    elseif cue then row(cue,trip)
    elseif p then row(state or ("Meeting   /   "..p.label.."   /   "..p.state),trip)
    elseif T.recovery and T.recovery:Note() then row("Review interrupted run",function() open("tripRecover") end)
    elseif AetherGuideCharDB.connectedTrip then row("Return to your trip",trip)
    else row("Plan a trip",trip);return false end
    if p and S.warning and not S.hold then row("Warning   /   "..S.warning) end
    return true
end

function F:Suggestion(row,open)
    if T.atlas then
        local v,d=T.atlas:Nearby()
        if v then
            row("Optional  /  "..v.name.."   /   "..d.." yd to vendor",function()
                if not T:Available() then return end
                local current=T.atlas:Nearby()
                if current and current.key==v.key and T.atlas:Preview(v.key) then open("tripVisit") else open("journey") end
            end)
            return true
        end
    end
    local M=T.market
    if not M.pin or not M:Fresh() or not T:Available() then return false end
    local v=M:Review()
    if not v or not v.deal or v.deal.short>0 then return false end
    row("Optional  /  Compare "..T.craft.Name(v.id).." x"..v.deal.count.."   /   "..E.Workshop.Money(v.deal.cost),function()
        if not T:Available() then return end
        local a=M:Review()
        if a and a.page==v.page and a.id==v.id and a.need==v.need and a.deal
            and a.deal.short==0 and a.deal.cost==v.deal.cost then open("tripMarket")
        else open("journey") end
    end)
    return true
end
