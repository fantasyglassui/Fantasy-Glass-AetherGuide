-- Appearance is kept outside route profiles, guide progress and bindings.
-- Sparse values allow a local text size to survive account theme changes.
local E=AetherGuide
local G=E.GlassFrame
local D={names={Glass="Fantasy Glass",Paper="Parchment",Minimal="Minimal"},
    fields={"theme","text","contrast","plain","art","mono","detail","large","tint","warnings","directions","quiet","pad"}}
E.RemasterStyle=D
local function rgb(hex)
    return {tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5,6),16)/255,1}
end
local function palette(body,secondary,accent,gold,danger)
    return {white=rgb(body),muted=rgb(secondary),quiet=rgb(secondary),accent=rgb(accent),
        label=rgb(accent),warning=rgb(danger),caution=rgb(gold)}
end
D.colors={
    Glass=palette("FCF6E8","C5D5E0","62E4FF","FFD27A","FF998F"),
    Paper=palette("302518","514126","005459","784308","8A2921"),
    Minimal=palette("F2F5F7","CAD4DD","8ADAF7","F1CF86","FFADA7"),
    Contrast=palette("FFFFFF","F6F7FA","94EEFF","FFE36C","FFFFFF")
}
local keys={pad=true,large=true,warnings=true,directions=true,quiet=true,contrast=true,plain=true,art=true,mono=true}
function D.Valid(k,v)
    if k=="tint" then
        local t=type(v)=="string" and E.GlassThemes:Find(v)
        return t and t.key==v
    end
    if k=="theme" then return D.names[v]~=nil end
    if k=="text" then return type(v)=="number" and v>=.9 and v<=1.5 end
    if k=="detail" then return v=="full" or v=="brief" end
    return keys[k] and type(v)=="boolean" or false
end
function D.Copy(src)
    local copy={}
    if type(src)=="table" then
        for _,k in ipairs(D.fields) do if D.Valid(k,src[k]) then copy[k]=src[k] end end
    end
    return copy
end
function D.Read(db)
    local s=db and db.companionDisplay
    if type(s)=="table" and s.version==1 and type(s.values)=="table" then return s end
end
function D:Value(k)
    local p=self.preview
    local account,character=D.Read(AetherGuideDB),D.Read(AetherGuideCharDB)
    local a=account and account.values
    local c=character and character.values
    if p and p.owner==AetherGuideCharDB and p.account==AetherGuideDB then
        if p.scope=="character" then c=p.values else a=p.values end
    end
    if c and self.Valid(k,c[k]) then return c[k],"character" end
    if a and self.Valid(k,a[k]) then return a[k],"account" end
    return nil,"existing settings"
end
function D:Theme()
    return self:Value("theme") or "Glass"
end
function D:Contrast()
    return self:Value("contrast")==true or (E.Access and E.Access:HighContrast())==true
end
function D:Skin()
    if self:Contrast() then return "Contrast" end
    return self:Theme()
end
function D:Tone(tone)
    local colors=self.colors[self:Skin()]
    if tone=="danger" then tone="warning" end
    if self:Value("mono") and (tone=="warning" or tone=="accent" or tone=="label" or tone=="caution") then return colors.white end
    return colors[tone] or colors.white
end
function D:Decor()
    return self:Skin()=="Glass" or self:Skin()=="Paper"
end
function D:Art()
    return self:Decor() and self:Value("art")~=false and E:GetSetting("conceptAArt")~=false
end
-- Imported color codes were chosen for a dark frame. Strip only color
-- markup for light, monochrome and contrast modes. Preserve item links.
function D:Text(s)
    if type(s)=="string" and s:find("|",1,true) and
        (self:Skin()=="Paper" or self:Contrast() or self:Value("mono")) then
        return (s:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))
    end
    return s
end
function D:HeaderFont()
    return self:Decor() and self:Value("plain")~=true and G.OwnFont() and G.GameFont() or G.FontPath("bold")
end
function D:Material()
    local key=self:Skin()
    return "Interface\\AddOns\\AetherGuide\\Art\\Skin"..key
end
function D:Chrome(frame,side)
    self:Wash(frame)
    local t=frame.companionStripe
    if not t then
        t=frame:CreateTexture(nil,"OVERLAY")
        if side=="top" then
            t:SetPoint("TOPLEFT",14,-2);t:SetPoint("TOPRIGHT",-14,-2);t:SetHeight(2)
        else
            t:SetPoint("TOPLEFT",9,3);t:SetPoint("TOPRIGHT",-9,3);t:SetHeight(1)
        end
        frame.companionStripe=t
    end
    local edge=self:Tone("accent")
    if self:Skin()=="Glass" and not self:Value("mono") then
        local g=self:Glass()
        local a=g and type(g)=="table" and g.borderColor
        if type(a)=="table" and type(a[1])=="number" and type(a[2])=="number" and type(a[3])=="number" then edge=a end
    end
    t:SetColorTexture(edge[1],edge[2],edge[3],.84)
end
function D:Ink(field)
    if field.SetTextColor then field:SetTextColor(unpack(self:Tone("white"))) end
end
-- Keep the game font's non-Latin fallback. Access presets can still make
-- text larger than a style preview, or insist on high contrast.
function D:Scale()
    local access=E.Access
    local s=access and access.TextScale and access:TextScale() or 1
    local own=self:Value("text")
    if not own then return s end
    if access and access.LargeText and access:LargeText() then return math.max(own,s) end
    return own
end
function D:Detail()
    local d=self:Value("detail")
    if d then return d end
    return (E:GetSetting("minimalMode")==true or E.ConceptA.Density()=="minimal") and "brief" or "full"
end
