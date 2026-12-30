-- AoE King: short notices, one line each, in one place you can move. With nothing to say there is nothing on the
-- screen. Who speaks: the reach of your aura (Reach.lua), "before the pull" and the pet (Ready.lua).
local _, ns = ...
local N = {}
ns.Notice = N

local lines, rows = {}, {} -- lines: [key] = { key, order, icon, text }; rows: the widgets, top to bottom
local frame
local ROW, ICON = 24, 20

local function cfg()
    local db = ns.db
    if not db then return {} end
    db.notice = type(db.notice) == "table" and db.notice or {}
    return db.notice
end

local function savePoint()
    local p, _, rp, x, y = frame:GetPoint()
    cfg().point = { p or "TOP", rp or "TOP", x or 0, y or -210 }
end

local function create()
    frame = CreateFrame("Frame", "AoEKingGroupNotices", UIParent)
    frame:SetSize(320, ROW)
    frame:SetFrameStrata("MEDIUM")
    local pt = cfg().point
    frame:SetPoint(pt and pt[1] or "TOP", UIParent, pt and pt[2] or "TOP", pt and pt[3] or 0, pt and pt[4] or -210)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() savePoint() end)
    frame:EnableMouse(false)
    frame:Hide()
end

local function row(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, frame)
    r:SetSize(320, ROW)
    r:SetPoint("TOP", frame, "TOP", 0, -(i - 1) * ROW)
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    r.text:SetPoint("CENTER", ICON / 2 + 3, 0)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(ICON, ICON)
    r.icon:SetPoint("RIGHT", r.text, "LEFT", -6, 0)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    rows[i] = r
    return r
end

local function draw()
    local list = {}
    for _, l in pairs(lines) do list[#list + 1] = l end
    if #list == 0 and N.unlocked then
        list[1] = { order = 0, icon = 134400, text = ns.L.NOTICE_SAMPLE }
    end
    if #list == 0 then
        if frame then frame:Hide() end
        return
    end
    if not frame then create() end
    table.sort(list, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.key < b.key end)
    for i, l in ipairs(list) do
        local r = row(i)
        r.icon:SetTexture(l.icon or 134400)
        r.text:SetText(l.text)
        r:Show()
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    frame:SetHeight(#list * ROW)
    frame:Show()
end

-- One line per key, the lower order on top. No text: the line leaves.
function N.Set(key, order, icon, text)
    local l = lines[key]
    if not text then
        if not l then return end
        lines[key] = nil
    elseif l and l.order == order and l.icon == icon and l.text == text then
        return -- as it is on the screen already
    else
        lines[key] = { key = key, order = order or 50, icon = icon, text = text }
    end
    draw()
end
function N.Clear(key) N.Set(key) end
function N.Text(key) return lines[key] and lines[key].text end

-- Move it: a sample stays on the screen and can be dragged until it is locked again.
function N.SetUnlocked(on)
    if not frame then create() end
    N.unlocked = on and true or false
    frame:EnableMouse(N.unlocked)
    if not N.unlocked then savePoint() end
    draw()
end

N._frame = function() return frame, rows end
