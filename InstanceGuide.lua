-- Optional, short-lived click guidance for personal circles on a level floor.
-- The offer and the list of elements have no world-sized mouse region. Only an
-- explicit request can arm a pick, beneath normal UI buttons, out of combat.
local _, ns = ...
local I, T, L = ns.Instance, ns.Tracker, ns.L
local D = {}
ns.InstanceGuide = D
local s = I.state
local selected, slotStart, moved, map, level, scale, untilTime
local nextCheck, offered = 0
local lens, top, bottom, fine, adjusted, shownLine
local function safeFlag(fn)
    if not fn then return true end
    local ok, value = pcall(fn)
    return ok and not T.IsSecret(value) and not value
end

local function worldPoint()
    if GetMouseFoci then
        local regions = GetMouseFoci()
        if T.IsSecret(regions) or type(regions) ~= "table" then return false end
        for _, region in ipairs(regions) do
            if T.IsSecret(region) then return false end
            if region == D.pick then return true end
            if region ~= WorldFrame and region ~= UIParent then return false end
        end
    elseif GetMouseFocus then
        local region = GetMouseFocus()
        if T.IsSecret(region) then return false end
        return not region or region == D.pick or region == WorldFrame or region == UIParent
    end
    return true
end
function D.WorldPoint()
    local ok, usable = pcall(worldPoint)
    return ok and usable
end

function D.Cancel()
    if D.pick then
        D.pick:EnableMouseWheel(false)
        D.pick:Hide() D.panel:Hide()
    end
    lens, top, bottom, fine, adjusted, shownLine = nil, nil, nil, nil, nil, nil
    D.mode, D.slot, D.two, selected, slotStart, moved = nil, nil, nil, nil, nil, nil
    map, level, scale, untilTime = nil, nil, nil, nil
end
function D.Reset()
    D.Cancel()
    nextCheck, offered = 0, nil
end

local function ready()
    return ns.db.ground.enabled and (s.kind == "party" or s.kind == "raid") and s.source and s.source ~= "none"
        and s.moving == false and not (s.controlLost or s.looking or s.turning or s.dragging or s.pair)
        and not InCombatLockdown() and not ns.Aim.Wants() and safeFlag(SpellIsTargeting) and safeFlag(IsMouselooking)
end
local function current()
    if not D.mode or GetTime() >= untilTime or not ready() or s.map ~= map or s.level ~= level
        or scale ~= UIParent:GetEffectiveScale() then return false end
    if lens then
        local b = ns.Ground.BaseCamera()
        local h,_,body = ns.Camera.AimHeight()
        if lens.zoomRead ~= b.zoomRead or lens.zoom ~= b.zoom or lens.fovRead ~= b.fovRead
            or lens.f ~= b.f or lens.cx ~= b.cx or lens.cy ~= b.cy
            or lens.h ~= h or lens.body ~= body then return false end
    end
    if selected then
        local reg, start = I.LostTotem(D.slot)
        if reg ~= selected or start ~= slotStart or reg.moved ~= moved then return false end
    end
    return true
end
local function refresh()
    local kind = I.Kind()
    if not D.mode or kind ~= s.kind or not kind then D.Cancel() return false end
    s.at = nil
    I.Position(kind)
    if not current() then D.Cancel() return false end
    return true
end

-- The clickable margin below the rails lets a player recover from a miss
-- without losing the selected slot. Never use a clamped point to calibrate.
local function gapAtCursor()
    local ok,x,y = pcall(GetCursorPosition)
    if not ok or not T.IsNumber(x) or not T.IsNumber(y) or math.abs(x-lens.cx*scale)>32
        or y<=0 or y>=2*lens.cy*scale then return end
    local gap = lens.cy-y/scale
    if gap>=top and gap<=top+D.pick:GetHeight() then return gap end
end
local function drawLine(gap)
    if gap == shownLine then return end
    shownLine = gap
    D.line:SetShown(gap ~= nil)
    if gap then
        D.line:ClearAllPoints()
        D.line:SetPoint("CENTER",UIParent,"CENTER",0,-gap)
    end
end
local function adjust(delta)
    if not fine or not refresh() or not D.WorldPoint() or not gapAtCursor()
        or not T.IsNumber(delta) or delta==0 then return end
    -- Half-steps retain precision at long zoom. Stay just inside the
    -- lower boundary, where roundoff in the inverse would reject 5 degrees.
    local origin = adjusted or shownLine or bottom
    local gap = math.max(top,math.min(bottom,origin - delta*0.5/scale))
    if gap == origin then return end
    adjusted = math.min(gap,bottom-1e-6)
    drawLine(adjusted)
end

local function block(parent, r,g,b,a)
    local t = parent:CreateTexture(nil,"BACKGROUND")
    t:SetColorTexture(r,g,b,a)
    return t
end
local function button(parent, width, fn)
    local b = CreateFrame("Button",nil,parent)
    b:SetSize(width,26)
    block(b,0.03,0.25,0.29,0.97):SetAllPoints(b)
    local hl = b:CreateTexture(nil,"HIGHLIGHT")
    hl:SetColorTexture(0.22,0.87,0.88,0.22)
    hl:SetAllPoints(b)
    b.text = b:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    b.text:SetPoint("CENTER")
    b.text:SetWidth(width-6)
    b:SetScript("OnClick",function() ns.Safe("guide",fn) end)
    return b
end
local function create()
    if D.panel then return end
    local pick = CreateFrame("Frame",nil,UIParent)
    D.pick = pick
    pick:Hide()
    pick:SetFrameStrata("BACKGROUND")
    pick:EnableMouse(true)
    pick:SetScript("OnMouseDown", function(_, key)
        if key == "RightButton" then D.Cancel()
        elseif key == "LeftButton" then ns.Safe("guide",D.Pick) end
    end)
    pick:SetScript("OnMouseWheel", function(_,delta) ns.Safe("guide",adjust,delta) end)
    pick:EnableMouseWheel(false)
    local rails = CreateFrame("Frame",nil,pick)
    D.rails = rails
    rails:SetPoint("TOP",pick,"TOP")
    for _, side in ipairs({"LEFT","RIGHT"}) do
        local line = block(rails,0.30,0.98,0.94,0.77)
        line:SetPoint("TOP"..side)
        line:SetPoint("BOTTOM"..side)
        line:SetWidth(1.5)
    end
    block(rails,0.05,0.7,0.68,0.065):SetAllPoints(rails)
    local rim = block(rails,0.30,0.98,0.94,0.8)
    rim:SetPoint("BOTTOMLEFT") rim:SetPoint("BOTTOMRIGHT") rim:SetHeight(1)
    local line = CreateFrame("Frame",nil,rails)
    D.line = line
    line:Hide()
    block(line,0,0,0,0.8):SetAllPoints(line)
    local marker = line:CreateTexture(nil,"ARTWORK")
    marker:SetColorTexture(1,0.87,0.32,1)
    marker:SetPoint("LEFT") marker:SetPoint("RIGHT") marker:SetHeight(1)

    local panel = CreateFrame("Frame",nil,UIParent)
    D.panel = panel
    panel:Hide()
    panel:SetFrameStrata("HIGH")
    panel:SetPoint("TOP",UIParent,"TOP",0,-108)
    block(panel,0.025,0.05,0.08,0.96):SetAllPoints(panel)
    local accent = block(panel,0.21,0.91,0.86,1)
    accent:SetPoint("TOPLEFT") accent:SetPoint("TOPRIGHT") accent:SetHeight(2)
    D.text = panel:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    D.text:SetPoint("TOP",panel,"TOP",-11,-9)
    D.text:SetWidth(340)
    D.text:SetJustifyH("CENTER")
    local close = button(panel,23,D.Cancel)
    close.text:SetText("×")
    close:SetPoint("TOPRIGHT",-5,-5)
    D.offer = button(panel,265,function()
        if not refresh() or D.mode ~= "offer" then return end
        if D.measured and I.ReadView(ns.Ground.BaseCamera(),scale,true) then
            D.Cancel()
            if I.RecoveryHint() then D.Begin("choose") end
        else D.Begin("feet") end
    end)
    D.offer:SetPoint("CENTER",panel,"CENTER",-12,0)
    D.slots = {}
    for i=1,4 do
        local slot = i
        D.slots[i] = button(panel,88,function()
            if not refresh() or D.mode ~= "choose" then return end
            if not I.LostTotem(slot) then D.Cancel() return end
            D.Begin(I.Camera(ns.Ground.BaseCamera()) and "base" or "feet",slot)
        end)
    end
end

local function offerText()
    D.measured = s.relative and s.survey and s.survey.pitch and true or false
    D.offer.text:SetText(D.measured and L.GUIDE_MEASURED or L.STATUS_ALIGN)
end

local function choices()
    local count = 0
    for i=1,4 do if I.LostTotem(i) then count = count+1 end end
    local x = -count*46 + 46
    for i,b in ipairs(D.slots) do
        local valid = D.mode == "choose" and I.LostTotem(i)
        b:SetShown(valid and true or false)
        if valid then
            b.text:SetText(i.."  "..L.ELEMENT[i])
            b:ClearAllPoints()
            b:SetPoint("BOTTOM",D.panel,"BOTTOM",x,7)
            x = x+92
        end
    end
    return count
end

function D.Begin(mode, slot, two)
    D.Cancel()
    if not ready() then return end
    if slot then
        selected, slotStart = I.LostTotem(slot)
        if not selected then return end
        moved = selected.moved
    end
    create()
    D.mode, D.slot, D.two = mode, slot, two
    map, level, scale = s.map, s.level, UIParent:GetEffectiveScale()
    if mode == "feet" or mode == "base" then
        lens = ns.Ground.BaseCamera()
        local h,_,body = ns.Camera.AimHeight()
        lens.h,lens.body = h,body
    end
    offered, untilTime, nextCheck = map, GetTime()+25, 0
    D.pick:ClearAllPoints()
    D.rails:SetShown(mode == "feet")
    D.offer:SetShown(mode == "offer")
    D.text:SetShown(mode ~= "offer")
    D.panel:SetSize(mode == "offer" and 308 or 388, mode == "offer" and 36 or mode == "choose" and 66 or 54)
    if choices() == 0 and mode == "choose" then D.Cancel() return end
    if mode == "offer" then
        offerText()
    elseif mode == "choose" then
        D.text:SetText(L.GUIDE_CHOOSE)
    elseif mode == "feet" then
        top,bottom = I.FeetBand(lens,lens.h,scale,two)
        if not top or bottom <= top then
            local hint = not lens.fovRead and L.GUIDE_FOV
                or not lens.zoomRead and L.ALIGN_RETRY or L.GUIDE_ZOOM
            D.Cancel()
            ns.Notify(hint)
            return true -- handled here, suppress the generic command hint
        end
        D.text:SetText(L.GUIDE_FEET)
        D.line:Hide()
        D.line:SetSize(80/scale,3)
        D.rails:SetSize(64/scale,bottom-top)
        D.pick:SetPoint("TOP",UIParent,"CENTER",0,-top)
        local margin = two and 0 or math.max(64/scale,lens.cy/8)
        D.pick:SetSize(64/scale,math.min(lens.cy,bottom+margin)-top)
        D.pick:Show()
    elseif mode == "base" then
        D.text:SetText(L.GUIDE_BASE:format(L.ELEMENT[slot]))
        D.pick:SetAllPoints(UIParent)
        D.pick:Show()
    end
    D.panel:Show()
    return true
end

-- Preserve one-step keybindings and green-reticle alignment. A command
-- entered over a chat box or action button cannot designate that UI as ground.
function D.Align(two)
    D.Cancel()
    local ok, reason = I.Align(two,true)
    if reason == "feet" then
        if not D.Begin("feet",nil,two) then ns.Notify(L.ALIGN_HINT) end
    elseif ok and ready() and I.RecoveryHint() then
        D.Begin("choose")
    end
    return ok
end
function D.Anchor(arg)
    D.Cancel()
    local ok, reason, slot = I.Anchor(arg,true)
    if reason and not D.Begin(reason,slot) then
        ns.Notify(reason == "choose" and L.ANCHOR_CHOOSE or reason == "feet" and L.ALIGN_HINT or L.ANCHOR_HINT)
    end
    return ok
end
function D.Pick()
    if not refresh() or not D.WorldPoint() then return end
    if D.mode == "feet" then
        local gap = gapAtCursor()
        if not gap then D.text:SetText(L.GUIDE_RETRY) return end
        if not D.two and gap > bottom and not adjusted then
            fine = true
            D.pick:EnableMouseWheel(true)
            D.text:SetText(L.GUIDE_CONFIRM)
            drawLine(bottom)
            return
        end
        local ok, reason = I.Align(D.two,true,adjusted)
        if ok and D.slot and current() then D.Begin("base",D.slot)
        elseif ok and ready() and I.RecoveryHint() then D.Begin("choose")
        elseif reason == "feet" then D.text:SetText(L.GUIDE_RETRY)
        else D.Cancel() end
    elseif D.mode == "base" then
        local ok, reason = I.Anchor(tostring(D.slot),true,selected)
        if ok and ready() and I.RecoveryHint() then D.Begin("choose")
        elseif reason == "base" then D.text:SetText(L.GUIDE_NEAR)
        elseif reason == "feet" then D.Begin("feet",D.slot)
        else D.Cancel() end
    end
end

function D.Update(mode)
    local now = GetTime()
    if D.mode and (now >= untilTime or not ready() or s.map ~= map or s.level ~= level
        or scale ~= UIParent:GetEffectiveScale()) then D.Cancel() end
    if D.mode == "feet" and not adjusted then
        local gap = gapAtCursor()
        drawLine(gap and math.min(gap,bottom) or fine and bottom or nil)
    end
    if now < nextCheck then return end
    nextCheck = now+0.2
    if D.mode then
        if not current() or D.mode == "choose" and choices() == 0
            or D.mode == "offer" and (not next(T.active) or mode ~= "noAnchor") then D.Cancel()
        elseif D.mode=="offer" then offerText() end
    elseif ready() and offered ~= s.map then
        if I.RecoveryHint() then D.Begin("choose")
        elseif mode == "noAnchor" and next(T.active) and not I.Camera(ns.Ground.BaseCamera()) then D.Begin("offer") end
    end
end
