-- AoE King: the radar (top-down view, centered on the character).
local ADDON, ns = ...
local R = {}
ns.Radar = R

local L = ns.L
local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local INTERVAL = 0.05 -- 20 updates per second: light enough for weak PCs

local frame, canvas, background, rim, arrow, northMark, warning, gear, legend
local areas = {}    -- [element] = { fillTexture, outline, icon }
local dots = {}   -- group members
local lines = {}   -- legend
local mask

-- access for the automated tests
R._areas, R._points, R._lines = areas, dots, lines

local function color(element, key)
    local c = ns.Tracker.ColorOf(key, element)
    return c[1], c[2], c[3], c[4] or 1
end

local function applyMask(tex)
    if mask and tex.AddMaskTexture then pcall(tex.AddMaskTexture, tex, mask) end
end

local function newArea(element)
    local a = {}
    a.fillTexture = canvas:CreateTexture(nil, "BACKGROUND", nil, 2)
    a.fillTexture:SetTexture(MEDIA .. "disc")
    a.outline = canvas:CreateTexture(nil, "BORDER")
    a.outline:SetTexture(MEDIA .. "ring")
    a.icon = canvas:CreateTexture(nil, "ARTWORK")
    a.icon:SetSize(16, 16)
    a.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    applyMask(a.fillTexture)
    applyMask(a.outline)
    applyMask(a.icon)
    areas[element] = a
    return a
end

local function newDot(i)
    local p = canvas:CreateTexture(nil, "OVERLAY")
    p:SetTexture(MEDIA .. "dot")
    p:SetSize(9, 9)
    applyMask(p)
    dots[i] = p
    return p
end

local function newLine(i)
    local l = CreateFrame("Frame", nil, legend)
    l:SetSize(200, 18)
    l.icon = l:CreateTexture(nil, "ARTWORK")
    l.icon:SetSize(16, 16)
    l.icon:SetPoint("LEFT", 0, 0)
    l.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    l.timer = CreateFrame("Cooldown", nil, l, "CooldownFrameTemplate")
    l.timer:SetAllPoints(l.icon)
    if l.timer.SetHideCountdownNumbers then l.timer:SetHideCountdownNumbers(true) end
    if l.timer.SetDrawEdge then l.timer:SetDrawEdge(false) end
    l.stripe = l:CreateTexture(nil, "BACKGROUND")
    l.stripe:SetSize(3, 16)
    l.stripe:SetPoint("RIGHT", l.icon, "LEFT", -3, 0)
    l.stripe:SetColorTexture(1, 1, 1, 1)
    l.text = l:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    l.text:SetPoint("LEFT", l.icon, "RIGHT", 5, 0)
    l.text:SetJustifyH("LEFT")
    if i == 1 then
        l:SetPoint("TOPLEFT", legend, "TOPLEFT", 6, 0)
    else
        l:SetPoint("TOPLEFT", lines[i - 1], "BOTTOMLEFT", 0, -2)
    end
    lines[i] = l
    return l
end

function R.Create()
    if frame then return frame end
    frame = CreateFrame("Frame", "AoEKingRadar", UIParent)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        if not ns.db.locked then self:StartMoving() end
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint(1)
        ns.db.pos = { point = point, relPoint = relPoint, x = x, y = y }
    end)

    canvas = CreateFrame("Frame", nil, frame)
    canvas:SetAllPoints(frame)
    if canvas.SetClipsChildren then canvas:SetClipsChildren(true) end
    if canvas.CreateMaskTexture then
        local ok, m = pcall(canvas.CreateMaskTexture, canvas)
        if ok and m then
            mask = m
            mask:SetTexture(MEDIA .. "mask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetAllPoints(canvas)
        end
    end

    background = canvas:CreateTexture(nil, "BACKGROUND", nil, 0)
    background:SetTexture(MEDIA .. "disc")
    background:SetAllPoints(canvas)

    rim = canvas:CreateTexture(nil, "OVERLAY", nil, 1)
    rim:SetTexture(MEDIA .. "border")
    rim:SetAllPoints(canvas)
    rim:SetVertexColor(0.55, 0.6, 0.7, 0.7)

    arrow = canvas:CreateTexture(nil, "OVERLAY", nil, 3)
    arrow:SetTexture(MEDIA .. "arrow")
    arrow:SetSize(18, 18)
    arrow:SetPoint("CENTER")
    arrow:SetVertexColor(1, 0.85, 0.3, 1)

    northMark = canvas:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    northMark:SetText(L.NORTH)

    warning = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    warning:SetPoint("CENTER", 0, -28)
    warning:SetText(L.NO_POSITION)
    warning:Hide()
    R._warning = warning

    gear = CreateFrame("Button", nil, frame)
    gear:SetSize(16, 16)
    gear:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -2)
    gear:SetNormalTexture(MEDIA .. "gear")
    gear:GetNormalTexture():SetVertexColor(0.8, 0.8, 0.85, 0.8)
    gear:SetHighlightTexture(MEDIA .. "gear")
    gear:SetScript("OnClick", function() ns.Config.Open() end)
    gear:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L.SETTINGS_TITLE)
        if not ns.db.locked then GameTooltip:AddLine(L.DRAG, 1, 1, 1) end
        GameTooltip:Show()
    end)
    gear:SetScript("OnLeave", function() GameTooltip:Hide() end)

    legend = CreateFrame("Frame", nil, frame)
    legend:SetPoint("TOP", frame, "BOTTOM", 0, -4)
    legend:SetSize(220, 80)

    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < INTERVAL then return end
        elapsed = 0
        ns.Safe("radar", R.Update)
    end)

    R.ApplyConfig()
    return frame
end

function R.RefreshLanguage()
    if not frame then return end
    northMark:SetText(L.NORTH)
    warning:SetText(L.NO_POSITION)
end

function R.ApplyConfig()
    if not frame then return end
    local db = ns.db
    frame:SetSize(db.size, db.size)
    frame:ClearAllPoints()
    frame:SetPoint(db.pos.point, UIParent, db.pos.relPoint, db.pos.x, db.pos.y)
    frame:EnableMouse(not db.locked)
    background:SetVertexColor(0.04, 0.05, 0.07, db.background)
    legend:SetScale(db.legendScale)
    legend:SetShown(db.legend)
    for e, a in pairs(areas) do
        local r, g, b = color(e)
        a.outline:SetVertexColor(r, g, b, 1)
        a.fillTexture:SetVertexColor(r, g, b, db.fill)
    end
    R.UpdateVisibility()
end

function R.UpdateVisibility()
    if not frame then return end
    local db = ns.db
    local display = db.enabled and (not db.onlyWithTotem or not db.locked or next(ns.Tracker.active) ~= nil)
    frame:SetShown(display and true or false)
end

local function distanceText(item, reg)
    if (reg.radius or 0) <= 0 then return L.NO_AREA end
    if not item.visible then return string.format(L.YARDS, reg.radius) end
    local state = item.inside and ("|cff66ff66" .. L.INSIDE .. "|r") or ("|cffff8866" .. L.OUTSIDE .. "|r")
    return string.format("%s · %d/" .. L.YARDS, state, math.floor(item.dist + 0.5), reg.radius)
end

local function updateLegend(list, layout)
    local db = ns.db
    for i, reg in ipairs(list) do
        local l = lines[i] or newLine(i)
        l.icon:SetTexture(reg.icon)
        local r, g, b = color(reg.element, reg.key)
        l.stripe:SetVertexColor(r, g, b, 1)
        local name = ns.Tracker.DisplayName(reg) .. (reg.test and (" (" .. L.TEST .. ")") or "")
        l.text:SetText(name .. "  " .. distanceText(layout[i], reg))
        -- timer: GetTotemDuration returns an object the game draws even in combat.
        -- Only reapplied when the totem changes or every 2 s (avoids per-frame work).
        if not reg.test and GetTotemDuration and l.timer.SetCooldownFromDurationObject then
            local t = GetTime()
            if l.timerReg ~= reg or (t - (l.timerAt or 0)) > 2 then
                l.timerReg, l.timerAt = reg, t
                local ok, obj = pcall(GetTotemDuration, reg.element)
                if ok and obj ~= nil then
                    pcall(l.timer.SetCooldownFromDurationObject, l.timer, obj)
                    l.timer:Show()
                else
                    l.timer:Hide()
                end
            end
        else
            l.timerReg = nil
            l.timer:Hide()
        end
        l:Show()
    end
    for i = #list + 1, #lines do lines[i]:Hide() end
    legend:SetHeight(math.max(#list * 20, 1))
    legend:SetShown(db.legend and #list > 0)
end

function R.Update()
    if not frame or not frame:IsShown() then return end
    local db, T = ns.db, ns.Tracker
    local list = T.List()
    local pn, pw, map = T.PlayerPosition()
    local facing = T.Facing()
    local rotate = db.rotate and facing ~= nil

    local layout, ppy = ns.Geo.Layout(list, pn, pw, map, facing, rotate, db.size, db.range)

    -- character and north
    if rotate then
        arrow:SetRotation(0)
        local nx, ny = ns.Geo.ToScreen(1, 0, facing, true)
        local radius = db.size / 2 - 10
        northMark:ClearAllPoints()
        northMark:SetPoint("CENTER", canvas, "CENTER", nx * radius, ny * radius)
    else
        arrow:SetRotation(facing or 0)
        northMark:ClearAllPoints()
        northMark:SetPoint("TOP", canvas, "TOP", 0, -3)
    end
    warning:SetShown(pn == nil)
    arrow:SetShown(pn ~= nil)

    -- areas
    local used = {}
    for i, reg in ipairs(list) do
        local item = layout[i]
        local a = areas[reg.element] or newArea(reg.element)
        used[reg.element] = true
        if item.visible then
            local r, g, b = color(reg.element, reg.key)
            local d = item.diameter
            if d > 1 then
                a.fillTexture:SetSize(d, d)
                a.outline:SetSize(d, d)
                a.fillTexture:ClearAllPoints()
                a.fillTexture:SetPoint("CENTER", canvas, "CENTER", item.x, item.y)
                a.outline:ClearAllPoints()
                a.outline:SetPoint("CENTER", canvas, "CENTER", item.x, item.y)
                local factor = item.inside and 1 or 0.55
                a.fillTexture:SetVertexColor(r, g, b, db.fill * factor)
                a.outline:SetVertexColor(r, g, b, item.inside and 1 or 0.6)
                a.fillTexture:Show()
                a.outline:Show()
            else
                a.fillTexture:Hide()
                a.outline:Hide()
            end
            a.icon:SetTexture(reg.icon)
            a.icon:ClearAllPoints()
            a.icon:SetPoint("CENTER", canvas, "CENTER", item.x, item.y)
            a.icon:Show()
        else
            a.fillTexture:Hide()
            a.outline:Hide()
            a.icon:Hide()
        end
    end
    for e, a in pairs(areas) do
        if not used[e] then a.fillTexture:Hide(); a.outline:Hide(); a.icon:Hide() end
    end

    -- group members (open world only; UnitPosition does not work for units outside the group)
    local np = 0
    if db.group and pn and IsInGroup and IsInGroup() then
        local prefix, total = "party", 4
        if IsInRaid and IsInRaid() then prefix, total = "raid", 40 end
        for i = 1, total do
            local u = prefix .. i
            if UnitExists(u) and not UnitIsUnit(u, "player") then
                local un, uw, _, unitMap = UnitPosition(u)
                if un and not T.IsSecret(un) and not T.IsSecret(uw) and unitMap == map then
                    local sx, sy = ns.Geo.ToScreen(un - pn, uw - pw, facing, rotate)
                    np = np + 1
                    local p = dots[np] or newDot(np)
                    local _, classToken = UnitClass(u)
                    local cc = classToken and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken]
                    if cc then p:SetVertexColor(cc.r, cc.g, cc.b, 1) else p:SetVertexColor(1, 1, 1, 1) end
                    p:ClearAllPoints()
                    p:SetPoint("CENTER", canvas, "CENTER", sx * ppy, sy * ppy)
                    p:Show()
                end
            end
        end
    end
    for i = np + 1, #dots do dots[i]:Hide() end

    updateLegend(list, layout)
end

function R.Frame() return frame end
